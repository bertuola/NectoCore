#!/bin/sh
set -eu

fail() {
    printf 'Project build error: %s\n' "$1" >&2
    exit 1
}

absolute_paths() {
    for path in "$@"; do
        case "$path" in /*) ;; *) fail "All paths must be absolute";; esac
    done
}

hash_cache_archives() (
    cd "$output"
    find "$1" -type f -name '*.tar' -print0 > "$work/cache-paths"
    test -s "$work/cache-paths" || fail "No package archives found in $1"
    LC_ALL=C sort -z "$work/cache-paths" > "$work/cache-paths-sorted"
    xargs -0 sha256sum -- < "$work/cache-paths-sorted"
)

write_cache_manifest() {
    hash_cache_archives hex-cache > "$work/cache-archives.sha256"
    hash_cache_archives rebar-cache >> "$work/cache-archives.sha256"
}

if [ "${1:-}" = --verify-cache ]; then
    test "$#" -eq 3 || fail "Expected --verify-cache, output, and work directory"
    output=$2
    work=$3
    absolute_paths "$output" "$work"
    test -d "$work" && test -z "$(ls -A "$work")" || fail "Work directory must be empty"
    write_cache_manifest
    cmp -s "$work/cache-archives.sha256" "$output/cache-archives.sha256" ||
        fail "Cache archive manifest differs from retained archives"
    exit 0
fi

test "$#" -eq 5 || fail "Expected input, work, output, OTP, and Elixir directories"
input=$1
work=$2
output=$3
otp=$4
elixir=$5
absolute_paths "$input" "$work" "$output" "$otp" "$elixir"
test -d "$work" && test -z "$(ls -A "$work")" || fail "Work directory must be empty"
test -d "$output" && test -z "$(ls -A "$output")" || fail "Output directory must be empty"

verify_inputs() {
    for value in "$PROJECT_SOURCE_SHA256" "$REBAR_SHA256" "$HEX_ARCHIVE_SHA256" "$CA_SHA256"; do
        printf '%s\n' "$value" | grep -Eq '^[0-9a-f]{64}$' || fail "Invalid input digest"
    done
    printf '%s  %s\n' "$PROJECT_SOURCE_SHA256" "$input/source.tar" | sha256sum -c -
    printf '%s  %s\n' "$REBAR_SHA256" "$input/rebar3" | sha256sum -c -
    printf '%s  %s\n' "$HEX_ARCHIVE_SHA256" "$input/hex.ez" | sha256sum -c -
    printf '%s  %s\n' "$CA_SHA256" "$input/ca.crt" | sha256sum -c -
}

hash_locks() {
    sha256sum rebar.lock apps/nf/opendsc_management/mix.lock config/tooling.lock
}

verify_inputs
export LC_ALL=C.UTF-8 TZ=UTC ERL_FLAGS='+S 1:1 +A 0'
export ERL_COMPILER_OPTIONS=deterministic SOURCE_DATE_EPOCH=1791936000
export PATH="$elixir/bin:$otp/bin:$input:/usr/sbin:/usr/bin:/sbin:/bin"
export HOME="$work/home" MIX_HOME="$work/mix" HEX_HOME="$work/hex"
export REBAR_CACHE_DIR="$work/rebar" MIX_REBAR3="$input/rebar3"
export HEX_CACERTS_PATH="$input/ca.crt" SSL_CERT_FILE="$input/ca.crt"
umask 022
mkdir "$work/project" "$HOME" "$MIX_HOME" "$HEX_HOME" "$REBAR_CACHE_DIR"
tar -xf "$input/source.tar" -C "$work/project"
cd "$work/project"
hash_locks > "$work/locks-before"
mix archive.install "$input/hex.ez" --force
for environment in prod dev test; do
    (cd "$work/project/apps/nf/opendsc_management" &&
        MIX_ENV=$environment mix deps.get --only "$environment") ||
        fail "Could not resolve Mix dependencies for $environment"
done
cd "$work/project"
"$input/rebar3" release
escript scripts/dependencies.escript native-observation \
    --release-dir "$work/project/_build/default/rel/opendsc" \
    --output "$work/native-observation.json" --build-otp current \
    > "$work/native-observation.log" 2>&1 ||
    fail "Could not observe native release and build inputs"
mix_inventory='lock = Mix.Dep.Lock.read(); packages = Enum.map(lock, fn {name, {:hex, package, version, inner, _managers, _dependencies, "hexpm", checksum}} -> %{"name" => Atom.to_string(name), "package" => Atom.to_string(package), "version" => version, "inner_checksum" => inner, "checksum" => checksum} end); IO.puts(JSON.encode!(%{"packages" => packages}))'
(cd "$work/project/apps/nf/opendsc_management" &&
    MIX_ENV=prod mix run --no-compile --no-start --no-deps-check -e "$mix_inventory") \
    > "$work/mix-inventory.json" || fail "Could not read the management Mix lock"
cd "$work/project"
escript "$work/project/scripts/reconcile_project_cache.escript" \
    "$work/project/rebar.lock" "$work/mix-inventory.json" "$work/project/config/tooling.lock" \
    "$REBAR_CACHE_DIR/hex/hexpm/packages" "$HEX_HOME/packages/hexpm" \
    > "$work/cache-reconciliation.json" || fail "Project package cache does not match its locks"
hash_locks > "$work/locks-after"
cmp "$work/locks-before" "$work/locks-after" || fail "Dependency locks changed during resolution"
verify_inputs
tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner --format=gnu \
    -C "$work/project/_build/default/rel/opendsc" -cf "$work/release-normalized.tar" .
cp "$work/locks-after" "$output/locks.sha256"
cp -a "$HEX_HOME" "$output/hex-cache"
cp -a "$REBAR_CACHE_DIR" "$output/rebar-cache"
cp "$work/cache-reconciliation.json" "$output/cache-reconciliation.json"
cp "$work/native-observation.json" "$output/native-observation.json"
write_cache_manifest
cp "$work/release-normalized.tar" "$output/.release-normalized.tar.tmp"
cp "$work/cache-archives.sha256" "$output/cache-archives.sha256"
mv "$output/.release-normalized.tar.tmp" "$output/release-normalized.tar"

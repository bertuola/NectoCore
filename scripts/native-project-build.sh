#!/bin/sh
set -eu

fail() {
    printf 'Project build error: %s\n' "$1" >&2
    exit 1
}

test "$#" -eq 5 || fail "Expected input, work, output, OTP, and Elixir directories"
input=$1
work=$2
output=$3
otp=$4
elixir=$5
for path in "$input" "$work" "$output" "$otp" "$elixir"; do
    case "$path" in /*) ;; *) fail "All paths must be absolute";; esac
done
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
sha256sum rebar.lock management/mix.lock > "$work/locks-before"
mix archive.install "$input/hex.ez" --force
cd management
MIX_ENV=prod mix deps.get --only prod
cd "$work/project"
"$input/rebar3" release
sha256sum rebar.lock management/mix.lock > "$work/locks-after"
cmp "$work/locks-before" "$work/locks-after" || fail "Dependency locks changed during resolution"
verify_inputs
tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner --format=gnu \
    -C "$work/project/_build/default/rel/opendsc" -cf "$work/release-normalized.tar" .
cp "$work/locks-after" "$output/locks.sha256"
cp -a "$HEX_HOME" "$output/hex-cache"
cp -a "$REBAR_CACHE_DIR" "$output/rebar-cache"
cp "$work/release-normalized.tar" "$output/.release-normalized.tar.tmp"
mv "$output/.release-normalized.tar.tmp" "$output/release-normalized.tar"

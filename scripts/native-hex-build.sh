#!/bin/sh
set -eu

fail() {
    printf 'Hex build error: %s\n' "$1" >&2
    exit 1
}

test "$#" -eq 5 || fail "Expected source archive, work, output, OTP, and Elixir paths"
source=$1
work=$2
output=$3
otp=$4
elixir=$5
for path in "$source" "$work" "$output" "$otp" "$elixir"; do
    case "$path" in /*) ;; *) fail "All paths must be absolute";; esac
done
test -d "$work" && test -z "$(ls -A "$work")" || fail "Work directory must be empty"
test -d "$output" && test -z "$(ls -A "$output")" || fail "Output directory must be empty"
printf '%s\n' "$HEX_SOURCE_SHA256" | grep -Eq '^[0-9a-f]{64}$' || fail "Invalid source digest"

verify_source() {
    printf '%s  %s\n' "$HEX_SOURCE_SHA256" "$source" | sha256sum -c -
}

verify_source
export LC_ALL=C.UTF-8 TZ=UTC ERL_FLAGS='+S 1:1 +A 0'
export ERL_COMPILER_OPTIONS=deterministic SOURCE_DATE_EPOCH=1791936000 MIX_ENV=prod
export PATH="$elixir/bin:$otp/bin:/usr/sbin:/usr/bin:/sbin:/bin"
export HOME="$work/home" MIX_HOME="$work/mix" HEX_HOME="$work/hex"
umask 022
mkdir "$work/source" "$HOME" "$MIX_HOME" "$HEX_HOME"
tar -xf "$source" -C "$work/source"
cd "$work/source"
mix archive.build -o "$work/hex.ez"
test -s "$work/hex.ez" || fail "Hex archive was not produced"
verify_source
cp "$work/hex.ez" "$output/.hex.ez.tmp"
mv "$output/.hex.ez.tmp" "$output/hex.ez"

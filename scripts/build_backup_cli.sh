#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 ]]; then
    printf 'Usage: %s <repository-root>\n' "$0" >&2
    exit 2
fi

repository_root=$1
cli_root="$repository_root/cli"

command -v mix >/dev/null 2>&1 || {
    printf 'Pinned Elixir/Mix 1.20.5 is required to build the backup CLI\n' >&2
    exit 1
}

mix_version=$(mix --version)
grep -Eq '^Mix 1\.20\.5 ' <<<"$mix_version" || {
    printf 'Expected Mix 1.20.5, found: %s\n' "$mix_version" >&2
    exit 1
}
grep -Eq '^Erlang/OTP 29([[:space:]]|$)' <<<"$mix_version" || {
    printf 'The backup CLI must be built with Erlang/OTP 29\n' >&2
    exit 1
}

mkdir -p "$repository_root/_build/cli"
(
    cd "$cli_root"
    mix escript.build
)

test -x "$repository_root/_build/cli/opendsc-backup"
escript "$repository_root/scripts/normalize_backup_escript.escript" \
    "$repository_root/_build/cli/opendsc-backup"

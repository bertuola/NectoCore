#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 ]]; then
    printf 'Usage: %s <repository-root>\n' "$0" >&2
    exit 2
fi

repository_root=$(cd -- "$1" && pwd -P)
build_root=${REBAR_BASE_DIR:-"$repository_root/_build"}
if [[ "$build_root" != /* ]]; then
    build_root="$repository_root/$build_root"
fi
command -v mix >/dev/null 2>&1 || {
    printf 'Pinned Elixir/Mix 1.20.5 is required to build management\n' >&2
    exit 1
}

escript "$repository_root/scripts/check_otp.escript"
mix_version=$(mix --version)
grep -Eq '^Mix 1\.20\.5 ' <<<"$mix_version" || {
    printf 'Expected Mix 1.20.5, found: %s\n' "$mix_version" >&2
    exit 1
}

mkdir -p "$build_root/management"
(
    cd "$repository_root/apps/nf/opendsc_management"
    MIX_ENV=prod \
        MIX_BUILD_PATH="$build_root/management/mix" \
        mix compile --warnings-as-errors
    MIX_ENV=prod \
        MIX_BUILD_PATH="$build_root/management/mix" \
        OPENDSC_MANAGEMENT_ESCRIPT_PATH="$build_root/management/opendsc-management" \
        mix escript.build --no-compile
)
elixir_lib=$(elixir -e 'IO.write(:code.lib_dir(:elixir))')
escript "$repository_root/scripts/stage_management_runtime.escript" \
    "$repository_root" \
    "$build_root" \
    "$build_root/management/mix/lib" \
    "$elixir_lib"
chmod 0755 -- "$build_root/management/opendsc-management"
escript "$repository_root/scripts/normalize_backup_escript.escript" \
    "$build_root/management/opendsc-management"
test -x "$build_root/management/opendsc-management"

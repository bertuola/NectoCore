#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 2 ]]; then
    printf 'Usage: %s <repository-root> <release-root>\n' "$0" >&2
    exit 2
fi

repository_root=$1
release_root=$2

# Relx omits some executables from the pinned ERTS bin directory.
sync_erts_bin() {
    local otp_root release_erts source_bin release_bin source_file target_file
    local source_mode target_mode name
    local -a release_erts_dirs source_files target_files

    if ! otp_root=$(erl -noshell -eval 'io:format("~s", [code:root_dir()]), halt().' 2>/dev/null); then
        printf 'Cannot resolve the pinned OTP root for release assembly.\n' >&2
        exit 1
    fi

    shopt -s nullglob
    release_erts_dirs=("$release_root"/erts-*)
    if [[ ${#release_erts_dirs[@]} -ne 1 ]]; then
        printf 'Expected exactly one release ERTS directory under: %s\n' "$release_root" >&2
        exit 1
    fi

    release_erts=${release_erts_dirs[0]}
    if [[ ! -d "$release_erts" || -L "$release_erts" ]]; then
        printf 'Invalid release ERTS directory: %s\n' "$release_erts" >&2
        exit 1
    fi

    source_bin="$otp_root/${release_erts##*/}/bin"
    release_bin="$release_erts/bin"
    if [[ ! -d "$source_bin" || -L "$source_bin" ||
        ! -d "$release_bin" || -L "$release_bin" ]]; then
        printf 'Invalid OTP or release ERTS bin directory.\n' >&2
        exit 1
    fi

    source_files=("$source_bin"/*)
    if [[ ${#source_files[@]} -eq 0 ]]; then
        printf 'OTP ERTS bin directory is empty: %s\n' "$source_bin" >&2
        exit 1
    fi

    for source_file in "${source_files[@]}"; do
        if [[ ! -f "$source_file" || -L "$source_file" ]]; then
            printf 'Unsupported OTP ERTS bin entry: %s\n' "$source_file" >&2
            exit 1
        fi

        name=${source_file##*/}
        target_file="$release_bin/$name"
        if [[ -e "$target_file" || -L "$target_file" ]]; then
            if [[ ! -f "$target_file" || -L "$target_file" ]]; then
                printf 'Unsupported release ERTS bin entry: %s\n' "$target_file" >&2
                exit 1
            fi
            if ! cmp -s -- "$source_file" "$target_file"; then
                printf 'Release ERTS binary differs from pinned OTP: %s\n' "$target_file" >&2
                exit 1
            fi
            source_mode=$(stat -c '%a' -- "$source_file")
            target_mode=$(stat -c '%a' -- "$target_file")
            if [[ "$source_mode" != "$target_mode" ]]; then
                printf 'Release ERTS binary mode differs from pinned OTP: %s\n' "$target_file" >&2
                exit 1
            fi
        else
            source_mode=$(stat -c '%a' -- "$source_file")
            install -m "$source_mode" -- "$source_file" "$target_file"
            if ! cmp -s -- "$source_file" "$target_file"; then
                printf 'Could not copy pinned OTP ERTS binary: %s\n' "$target_file" >&2
                exit 1
            fi
        fi
    done

    target_files=("$release_bin"/*)
    for target_file in "${target_files[@]}"; do
        name=${target_file##*/}
        if [[ ! -f "$target_file" || -L "$target_file" ||
            ! -f "$source_bin/$name" || -L "$source_bin/$name" ]]; then
            printf 'Unexpected release ERTS bin entry: %s\n' "$target_file" >&2
            exit 1
        fi
    done
    printf 'Reconciled release ERTS bin directory (%s files).\n' "${#source_files[@]}"
}

sync_erts_bin
escript "$repository_root/scripts/embed_otp_provenance.escript" "$release_root"
bash "$repository_root/scripts/normalize_release_modes.sh" "$release_root"

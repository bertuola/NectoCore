#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 ]]; then
    printf 'Usage: %s <release-root>\n' "$0" >&2
    exit 2
fi

release_root=${1%/}
releases="$release_root/releases"
if [[ ! -d "$release_root" || -L "$release_root" || ! -d "$releases" || -L "$releases" ]]; then
    printf 'Invalid release root: %s\n' "$release_root" >&2
    exit 1
fi

temporary_file=
cleanup() {
    if [[ -n "$temporary_file" ]]; then
        rm -f -- "$temporary_file"
    fi
}
trap cleanup EXIT

normalize_launcher() {
    local launcher=$1
    local assignment='export LD_LIBRARY_PATH="$ERTS_DIR/lib:$LD_LIBRARY_PATH"'
    local replacement='unset LD_LIBRARY_PATH'
    local count

    if [[ ! -f "$launcher" || -L "$launcher" ]]; then
        printf 'Expected regular release launcher: %s\n' "$launcher" >&2
        exit 1
    fi

    count=$(awk -v expected="$assignment" '$0 == expected { count++ } END { print count+0 }' "$launcher")
    if [[ "$count" != 1 ]]; then
        printf 'Expected exactly one reviewed LD_LIBRARY_PATH assignment in: %s\n' "$launcher" >&2
        exit 1
    fi

    temporary_file=$(mktemp "${launcher}.normalize.XXXXXX")
    awk -v expected="$assignment" -v replacement="$replacement" \
        '$0 == expected { print replacement; next } { print }' \
        "$launcher" > "$temporary_file"
    chmod --reference="$launcher" "$temporary_file"
    count=$(awk -v expected="$replacement" '$0 == expected { count++ } END { print count+0 }' "$temporary_file")
    if [[ "$count" != 1 ]] ||
        awk -v replacement="$replacement" \
            'index($0, "LD_LIBRARY_PATH") && $0 != replacement { found=1 } END { exit !found }' \
            "$temporary_file"; then
        printf 'Unreviewed loader environment reference remains in: %s\n' "$launcher" >&2
        exit 1
    fi
    mv -- "$temporary_file" "$launcher"
    temporary_file=
}

found_version=false
for version_dir in "$releases"/*; do
    [[ -e "$version_dir" || -L "$version_dir" ]] || continue
    if [[ -L "$version_dir" ]]; then
        printf 'Release version directory must not be a symlink: %s\n' "$version_dir" >&2
        exit 1
    fi
    [[ -d "$version_dir" ]] || continue
    found_version=true
    version=${version_dir##*/}
    normalize_launcher "$release_root/bin/opendsc-$version"

    for name in sys.config vm.args; do
        path="$version_dir/$name"
        if [[ ! -f "$path" || -L "$path" ]]; then
            printf 'Expected regular release configuration file: %s\n' "$path" >&2
            exit 1
        fi

        before=$(sha256sum -- "$path")
        before=${before%% *}
        chmod 0644 -- "$path"
        mode=$(stat -c '%a' -- "$path")
        after=$(sha256sum -- "$path")
        after=${after%% *}
        if [[ "$mode" != 644 || "$before" != "$after" ]]; then
            printf 'Could not normalize release configuration file: %s\n' "$path" >&2
            exit 1
        fi
    done
done

if [[ "$found_version" != true ]]; then
    printf 'No versioned release configuration found under: %s\n' "$releases" >&2
    exit 1
fi

normalize_launcher "$release_root/bin/opendsc"

normalize_helper() {
    local helper=$1
    local before after mode
    if [[ ! -f "$helper" || -L "$helper" ]]; then
        printf 'Expected regular release helper: %s\n' "$helper" >&2
        exit 1
    fi
    before=$(sha256sum -- "$helper")
    before=${before%% *}
    chmod 0755 -- "$helper"
    mode=$(stat -c '%a' -- "$helper")
    after=$(sha256sum -- "$helper")
    after=${after%% *}
    if [[ "$mode" != 755 || "$before" != "$after" ]]; then
        printf 'Could not normalize release helper mode: %s\n' "$helper" >&2
        exit 1
    fi
}

normalize_helper "$release_root/bin/opendsc-disk-sampler"
normalize_helper "$release_root/bin/install-opendsc-disk-sampler"
normalize_helper "$release_root/bin/opendsc-management"
normalize_helper "$release_root/bin/opendsc-backup"
printf 'Normalized release configuration and helper modes.\n'

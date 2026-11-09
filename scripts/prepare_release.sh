#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 2 ]]; then
    printf 'Usage: %s <repository-root> <release-root>\n' "$0" >&2
    exit 2
fi

repository_root=$1
release_root=$2
escript "$repository_root/scripts/embed_otp_provenance.escript" "$release_root"
bash "$repository_root/scripts/normalize_release_modes.sh" "$release_root"

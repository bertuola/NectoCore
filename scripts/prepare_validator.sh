#!/usr/bin/env bash
set -euo pipefail

base=${REBAR_BASE_DIR:-_build}
run_id=${GITHUB_RUN_ID:-local-$$}
attempt=${GITHUB_RUN_ATTEMPT:-1}
archive="$base/validator-sdk-$run_id-$attempt.tar.gz"
work="$base/validator-build-$run_id-$attempt"
inventory="$base/validator-tools-$run_id-$attempt.cdx.json"
tool="$base/tools/cyclonedx-linux-x64"

if [[ -e "$archive" || -e "$work" || -e "$inventory" ]]; then
    printf 'Refusing to overwrite existing validator build output for run %s attempt %s\n' \
        "$run_id" "$attempt" >&2
    exit 2
fi

sdk_url=$(
    python3 - config/validator-build.config <<'PY'
import pathlib
import re
import sys

text = pathlib.Path(sys.argv[1]).read_text()
matches = re.findall(
    r'"linux-x64"\s*=>\s*#\{\s*url\s*=>\s*"([^"]+)"',
    text,
)
if len(matches) != 1:
    raise SystemExit("Expected one locked Linux SDK URL")
print(matches[0])
PY
)

mkdir -p "$base/tools"
curl --fail --show-error --location --retry 3 "$sdk_url" --output "$archive"
escript scripts/build_validator.escript \
    --sdk-archive "$archive" \
    --work "$work" \
    --runtime linux-x64
install -m 755 "$work/publish/cyclonedx" "$tool"
escript scripts/dependencies.escript tools \
    --validator-work "$work" \
    --sdk-archive "$archive" \
    --output "$inventory"

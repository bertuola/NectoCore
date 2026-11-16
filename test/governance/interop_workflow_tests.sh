#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root"

python3 -B - <<'PY'
import re
from pathlib import Path

workflow = Path(".github/workflows/interop.yml").read_text(encoding="utf-8")
if re.search(r"(?m)^\s*(pull_request|push):", workflow):
    raise SystemExit("optional external interop must not run on pull requests or pushes")
if "name: F7 optional external interop" not in workflow:
    raise SystemExit("external workflow must be labeled optional")
if "workflow_dispatch:" not in workflow:
    raise SystemExit("commercial interop must be explicitly dispatched")
for required in (
    "github.event_name == 'workflow_dispatch'",
    "github.ref == 'refs/heads/main'",
    "runs-on: [self-hosted, linux, x64, opendsc-interop]",
    "permissions:\n  contents: read",
    "OPENDSC_INTEROP_ENV: ${{ secrets.OPENDSC_INTEROP_ENV }}",
    "make interop-ci",
    "scripts/interop/stage-artifacts.sh",
    "always()",
    "if-no-files-found: error",
    "retention-days: 3",
    "steps.stage.outputs.staged_dir",
):
    if required not in workflow:
        raise SystemExit("trusted interop workflow omits: " + required)
if re.search(r"uses:\s*[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+@(?![0-9a-f]{40}\b)[^\s]+", workflow):
    raise SystemExit("every workflow action must use a full commit SHA")
if re.search(r"(?m)^\s+path:\s*(?:\.\.?/|\*\*|interop-evidence/)", workflow):
    raise SystemExit("workflow artifact upload is not restricted to staged output")
upload = workflow.split("      - name: Upload staged run evidence\n", 1)[1]
upload = upload.split("\n      - name:", 1)[0]
if re.search(r"interop\.local\.env|raw.*journal|vendor.*image", upload, re.I):
    raise SystemExit("private input or unsafe evidence is referenced by the workflow")
print("Interop trusted-workflow contract checks passed")
PY

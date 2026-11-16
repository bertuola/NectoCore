#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root"

python3 -B - <<'PY'
from pathlib import Path

workflow = Path(".github/workflows/ci.yml").read_text(encoding="utf-8")
start_marker = "      - name: Check F7 interop harness contracts\n"
if workflow.count(start_marker) != 1:
    raise SystemExit("CI must contain exactly one F7 harness contract step")
section = workflow.split(start_marker, 1)[1].split("\n      - name:", 1)[0]
required = (
    "interop_foundation_tests.sh",
    "interop_render_tests.sh",
    "interop_capture_tests.sh",
    "interop_logs_tests.sh",
    "interop_results_tests.sh",
    "interop_local_tests.sh",
    "interop_ci_tests.sh",
    "interop_workflow_tests.sh",
    "interop_scenarios_tests.sh",
    "interop_log_schema_tests.py",
    "interop_capture_session_tests.py",
    "interop_startup_tests.py",
    "interop_open5gs_trigger_tests.py",
    "interop_multihoming_tests.py",
    "interop_report_tests.sh",
)
missing = [name for name in required if name not in section]
if missing:
    raise SystemExit("CI omits F7 harness checks: " + ", ".join(missing))
if any(value in section for value in ("interop.local.env", "VENDOR_HOOK", "vendor-secret")):
    raise SystemExit("ordinary CI F7 checks must not require private vendor configuration")
print("Interop harness CI wiring checks passed")
PY

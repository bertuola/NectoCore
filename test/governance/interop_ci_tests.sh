#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root"

make --no-print-directory -n interop-ci | grep -Fxq 'bash scripts/interop/lab.sh ci'

python3 -B - <<'PY'
import importlib.util
import re
import sys
from pathlib import Path

root = Path(".")
sys.path.insert(0, "scripts/interop")
lab = (root / "scripts/interop/lab.sh").read_text(encoding="utf-8")
scenarios = (root / "scripts/interop/scenarios.sh").read_text(encoding="utf-8")
common = (root / "scripts/interop/common.sh").read_text(encoding="utf-8")
makefile = (root / "Makefile").read_text(encoding="utf-8")
for requirement in (
    '[[ "$(id -u)" == 0 || "$TRANSPORT" != tcp ]]',
    "DSC_PORT < 1024",
    "HSS_PORT < 1024",
    "HSS_ALT_PORT < 1024",
    '[[ -z "$VENDOR_HOOK" ]]',
):
    if requirement not in common:
        raise SystemExit("CI preflight omits a rootless requirement: " + requirement)
match = re.search(
    r'if \[\[ "\$profile" == ci \]\]; then\s+case_ids=\(([^)]*)\)',
    lab,
)
if match is None:
    raise SystemExit("CI profile must define its required case set")
actual = set(match.group(1).split())
spec = importlib.util.spec_from_file_location("interop_results", "scripts/interop/results.py")
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
if actual != module.F7_REQUIRED_CI:
    raise SystemExit("CI profile cases do not match the evidence contract")
unsafe = re.compile(r"\bsudo\b|--privileged|--network(?:=|\s+)host|hostNetwork", re.I)
if unsafe.search("\n".join((lab, scenarios, common, makefile))):
    raise SystemExit("rootless profile contains a privileged or host-network operation")
fallback = re.compile(r"test[/\\]peer|opendsc_test_peer|project[- ]owned peer", re.I)
if fallback.search("\n".join((lab, scenarios))):
    raise SystemExit("CI must not substitute a project-owned test peer")
if "CI requires a noninteractive vendor trigger hook" not in common:
    raise SystemExit("CI must reject manual scenario triggers")
PY

if bash -c 'source scripts/interop/common.sh; interop_trigger_case ci "" I-F3-01 1 </dev/null' \
    > /dev/null 2>"${TMPDIR:-/tmp}/opendsc-interop-ci-trigger-error.$$"; then
    rm -f -- "${TMPDIR:-/tmp}/opendsc-interop-ci-trigger-error.$$"
    printf 'CI accepted a missing noninteractive vendor hook\n' >&2
    exit 1
fi
rm -f -- "${TMPDIR:-/tmp}/opendsc-interop-ci-trigger-error.$$"

evidence="$root/interop-evidence"
tmp="$(mktemp -d "$evidence/ci-contract.XXXXXXXX")"
trap 'rm -rf -- "$tmp"' EXIT
chmod 700 "$tmp"
config="$tmp/interop.local.env"
cat >"$config" <<'EOF'
LAB_PROFILE=ci
TEST_DATA=synthetic
LAB_AUTHORIZATION=operator-confirmed
EOF
chmod 600 "$config"
if INTEROP_ENV="$config" bash -c \
    'source scripts/interop/common.sh; interop_preflight "$INTEROP_ENV" ci "$EVIDENCE_DIR"' \
    >"$tmp/license.out" 2>"$tmp/license.err"; then
    printf 'CI preflight accepted a missing vendor license reference\n' >&2
    exit 1
fi
grep -q 'A vendor license reference is required' "$tmp/license.err"

python3 -B - "$evidence" "$root" <<'PY'
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile

evidence, root = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
run = pathlib.Path(tempfile.mkdtemp(prefix="F7-20261114T000000Z-", dir=evidence))
empty_path = run / "no-capture-binary"
empty_path.mkdir(mode=0o700)
env = dict(os.environ, PATH=str(empty_path))
try:
    result = subprocess.run(
        [sys.executable, "-B", str(root / "scripts/interop/capture-session.py"),
         str(run), "capture-01", "fixture", "192.0.2.10", "tcp", "3868", "3869", "3870", "2"],
        cwd=root, env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=10,
    )
    if result.returncode == 0:
        raise SystemExit("capture startup succeeded without a capture runner")
    if (run / ".capture-01.ready").exists() or (run / ".capture-01.meta.json").exists():
        raise SystemExit("missing capture runner produced ready or verified evidence")
finally:
    shutil.rmtree(run)
PY

printf 'Interop rootless CI contract checks passed\n'

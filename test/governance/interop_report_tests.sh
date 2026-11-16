#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root"

python3 - "$root/docs/interop/template.md" "$root/docs/interop/F7.md" \
    "$root/docs/interop/mme-hss.md" "$root/specs/007-interop-lab/tasks.md" <<'PY'
import hashlib
import pathlib
import re
import sys
import tempfile

template_path, f7_path, historical_path, tasks_path = map(pathlib.Path, sys.argv[1:])
template = template_path.read_text(encoding="utf-8")
required = (
    "Vendor/product/build", "Diameter stack version", "scenario", "expected",
    "observed", "status", "reason", "capture reference", "SHA-256",
    "Executor", "Reviewer", "Overall result", "Origin-Host", "Origin-Realm",
    "address and port plan", "CER and CEA", "Tc / Tw", "Alternate HSS",
)
missing = [field for field in required if field.casefold() not in template.casefold()]
if missing:
    raise SystemExit("report template is missing required fields: " + ", ".join(missing))
address = re.compile(r"(?<![A-Za-z0-9])(?:[0-9]{1,3}\.){3}[0-9]{1,3}(?![A-Za-z0-9])")
if address.search(template) or not address.search("192.0.2.10"):
    raise SystemExit("report template contains an address instead of a placeholder")

f7_report = f7_path.read_text(encoding="utf-8")
if "local synthetic/loopback tests" not in f7_report.casefold():
    raise SystemExit("F7 report does not identify local synthetic acceptance")
if "optional or historical" not in f7_report.casefold():
    raise SystemExit("F7 report does not distinguish external evidence from acceptance")
if "synthetic test results must not be presented as proof" not in f7_report.casefold():
    raise SystemExit("F7 report could misrepresent synthetic results as interoperability")
tasks = tasks_path.read_text(encoding="utf-8")
if not re.search(r"^- \[ \] T025 \[US1, optional\]", tasks, re.MULTILINE):
    raise SystemExit("T025 must remain optional external evidence, not an acceptance gate")
if "T044 depends on local synthetic tests and repository gates" not in tasks:
    raise SystemExit("F7 sign-off must not depend on external peer runs")

before = {}
for path in (f7_path, historical_path):
    before[str(path)] = hashlib.sha256(path.read_bytes()).hexdigest() if path.exists() else None
with tempfile.TemporaryDirectory(prefix="interop-report-") as directory:
    synthetic = pathlib.Path(directory) / "F99.md"
    synthetic.write_text(template.replace("<Feature>", "F99"), encoding="utf-8")
    content = synthetic.read_text(encoding="utf-8")
    if "192.0.2." in content or "PRIVATE-" in content or "SECRET-" in content:
        raise SystemExit("synthetic report contains non-placeholder private data")
    if synthetic == f7_path or synthetic == historical_path:
        raise SystemExit("synthetic report overwrote an existing feature report")
for path in (f7_path, historical_path):
    after = hashlib.sha256(path.read_bytes()).hexdigest() if path.exists() else None
    if after != before[str(path)]:
        raise SystemExit(f"report test modified existing evidence: {path.name}")
print("Interop reusable-report checks passed")
PY

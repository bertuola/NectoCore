#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root"
umask 077
mkdir -p interop-evidence
tmp="$(mktemp -d "$root/interop-evidence/results-test.XXXXXXXX")"
fixture="$tmp/fixture"
mkdir -p "$fixture/scripts/interop" "$fixture/bin"
cp scripts/interop/results.sh scripts/interop/results.py scripts/interop/oracles.py \
    scripts/interop/verify-capture.py scripts/interop/verify_capture_ng.py \
    scripts/interop/sanitize-logs.py scripts/interop/log-schema.py \
    scripts/interop/sanitize-observation.py "$fixture/scripts/interop/"
git -C "$fixture" init -q
printf 'interop-evidence/\n' >"$fixture/.gitignore"
cp .tool-versions "$fixture/.tool-versions"
cat >"$fixture/bin/escript" <<'EOF'
#!/usr/bin/env bash
[[ "${OPENDSC_OTP_MODE:-}" == strict ]]
printf 'OpenDSC OTP 29.1.2 (strict; pin 29.1.2)\n'
EOF
cat >"$fixture/bin/rebar3" <<'EOF'
#!/usr/bin/env bash
[[ "$*" == --version ]]
printf 'rebar 3.28.0 on Erlang/OTP 29\n'
EOF
cat >"$fixture/bin/tcpdump" <<'EOF'
#!/usr/bin/env bash
[[ "$*" == --version ]]
printf 'tcpdump version 4.99.5\nlibpcap version 1.0\n'
EOF
chmod 700 "$fixture/bin/escript" "$fixture/bin/rebar3" "$fixture/bin/tcpdump"
git -C "$fixture" add .gitignore .tool-versions bin scripts/interop
git -C "$fixture" -c user.name="Interop fixture" -c user.email="interop-fixture@example.invalid" \
    commit -q -m "Create interop fixture" \
    -m "Co-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>"
commit="$(git -C "$fixture" rev-parse --verify HEAD)"
export PATH="$fixture/bin:$PATH"
python_version="$(python3 -c 'import sys; print(".".join(str(item) for item in sys.version_info[:3]))')"
mkdir -m 700 "$fixture/interop-evidence"
results_script="$fixture/scripts/interop/results.sh"
run="$fixture/interop-evidence/F7-20260101T000000Z-12345678"
failed_run="$fixture/interop-evidence/F7-20260101T000001Z-87654321"
cleanup() {
    rm -f -- "$tmp/metadata.json" "$tmp/invalid.json"
    rm -rf -- "$fixture"
    rmdir "$tmp" 2>/dev/null || true
}
trap cleanup EXIT
mkdir -m 700 "$run"
python3 - "$tmp/metadata.json" "$commit" "$python_version" <<'PY'
import json
import sys

def peer(role, listener_port, remote_port):
    applications = {
        "vendor_ids": [10415],
        "auth_application_ids": [16777251],
        "accounting_application_ids": [],
        "vendor_specific_application_ids": [],
    }
    return {
        "role": role,
        "vendor": "example",
        "product": "epc",
        "product_build": "1.0",
        "diameter_stack_version": "2.0",
        "identity_observed": True,
        "origin_host": f"<{role}-Origin-Host>",
        "origin_realm": f"<{role}-Origin-Realm>",
        "address_plan": {
            "opendsc_address": "<OpenDSC-IP>",
            "opendsc_port": listener_port,
            "peer_address": f"<{role}-IP>",
            "peer_port": remote_port,
        },
        "capabilities": {"cer": applications, "cea": applications},
    }

def private_peer(role, origin_host, remote_address, listener_port, remote_port):
    return {
        "role": role,
        "observed_origin_host": origin_host,
        "observed_origin_realm": "example.test",
        "address_plan": {
            "opendsc_address": "192.0.2.10",
            "opendsc_port": listener_port,
            "peer_address": remote_address,
            "peer_port": remote_port,
        },
    }

with open(sys.argv[1], "w", encoding="utf-8") as file:
    json.dump({
        "run_id": "F7-20260101T000000Z-12345678",
        "feature": "F7",
        "started_at_utc": "2026-01-01T00:00:00Z",
        "tier": "local",
        "transport": "tcp",
        "opendsc_version": "0.1.0",
        "commit": sys.argv[2],
        "worktree_state": "clean",
        "otp_version": "29.1.2",
        "rebar3_version": "3.28.0",
        "tools": {"tcpdump": "4.99.5", "python3": sys.argv[3]},
        "timers": {"tc_ms": 10000, "tw_ms": 30000},
        "peers": [peer("MME", 3868, 3901), peer("HSS", 3869, 3902),
                  peer("HSS_ALT", 3870, 3903)],
        "private_peer_observations": {"peers": [
            private_peer("MME", "mme.example.test", "192.0.2.20", 3868, 3901),
            private_peer("HSS", "hss.example.test", "192.0.2.30", 3869, 3902),
            private_peer("HSS_ALT", "hss-alt.example.test", "192.0.2.31", 3870, 3903),
        ]},
    }, file, indent=2)
PY

python3 - "$tmp/metadata.json" "$tmp/invalid.json" <<'PY'
import json
import sys
with open(sys.argv[1]) as f:
    data = json.load(f)
data["peers"][1]["diameter_stack_version"] = ""
with open(sys.argv[2], "w") as f:
    json.dump(data, f)
PY
if bash "$results_script" init "$run" <"$tmp/invalid.json" >/dev/null 2>&1; then
    printf 'Missing HSS stack version was accepted\n' >&2
    exit 1
fi
[[ ! -e "$run/result.json" ]]
for placeholder in unknown UNKNOWN "not available" TBD unspecified \
    REPLACE_WITH_ACTUAL_VALUE record_actual_value; do
    python3 - "$tmp/metadata.json" "$tmp/invalid.json" "$placeholder" <<'PY'
import json
import sys
with open(sys.argv[1]) as f:
    data = json.load(f)
data["peers"][1]["diameter_stack_version"] = sys.argv[3]
with open(sys.argv[2], "w") as f:
    json.dump(data, f)
PY
    if bash "$results_script" init "$run" <"$tmp/invalid.json" >/dev/null 2>&1; then
        printf 'Placeholder HSS stack version was accepted: %s\n' "$placeholder" >&2
        exit 1
    fi
    [[ ! -e "$run/result.json" ]]
done
python3 - "$tmp/metadata.json" "$tmp/invalid.json" <<'PY'
import json
import sys
with open(sys.argv[1]) as f:
    data = json.load(f)
data["tools"]["tcpdump"] = "unknown"
with open(sys.argv[2], "w") as f:
    json.dump(data, f)
PY
if bash "$results_script" init "$run" <"$tmp/invalid.json" >/dev/null 2>&1; then
    printf 'Placeholder tool version was accepted\n' >&2
    exit 1
fi
[[ ! -e "$run/result.json" ]]
chmod 777 "$fixture/interop-evidence"
if bash "$results_script" init "$run" <"$tmp/metadata.json" >/dev/null 2>&1; then
    printf 'Run under a writable shared parent was accepted\n' >&2
    exit 1
fi
chmod 700 "$fixture/interop-evidence"
[[ ! -e "$run/result.json" ]]
python3 - "$tmp/metadata.json" "$tmp/invalid.json" <<'PY'
import json
import sys
with open(sys.argv[1]) as f:
    data = json.load(f)
data["peers"][0]["vendor"] = "private.example.net"
with open(sys.argv[2], "w") as f:
    json.dump(data, f)
PY
if bash "$results_script" init "$run" <"$tmp/invalid.json" >/dev/null 2>&1; then
    printf 'Network identity was accepted as peer metadata\n' >&2
    exit 1
fi
[[ ! -e "$run/result.json" ]]
python3 - "$tmp/metadata.json" "$tmp/invalid.json" <<'PY'
import json
import sys
with open(sys.argv[1]) as file:
    data = json.load(file)
data["commit"] = "0" * 40
with open(sys.argv[2], "w") as file:
    json.dump(data, file)
PY
if bash "$results_script" init "$run" <"$tmp/invalid.json" >/dev/null 2>&1; then
    printf 'Mismatched checkout commit was accepted\n' >&2
    exit 1
fi
printf 'dirty\n' >"$fixture/changed-file"
if bash "$results_script" init "$run" <"$tmp/metadata.json" >/dev/null 2>&1; then
    printf 'Mismatched checkout state was accepted\n' >&2
    exit 1
fi
rm -f -- "$fixture/changed-file"
[[ ! -e "$run/result.json" && ! -e "$fixture/interop-evidence/.used-run-ids" ]]
bash "$results_script" init "$run" <"$tmp/metadata.json"
[[ "$(stat -c '%a' "$run/result.json")" == 600 ]]
if printf '%s\n' '{"case_ids":["I-F2-01","I-F2-01"]}' |
    bash "$results_script" plan "$run" >/dev/null 2>&1; then
    printf 'Duplicate planned cases were accepted\n' >&2
    exit 1
fi
printf '%s\n' '{"case_ids":["I-F2-01","I-F4-01"]}' |
    bash "$results_script" plan "$run"
printf '%s\n' '{"case_id":"I-F2-01","status":"blocked","reason":"scenario_blocked"}' |
    bash "$results_script" record "$run"
python3 - "$run/result.json" <<'PY'
import json
import sys
with open(sys.argv[1]) as f:
    result = json.load(f)
assert result["overall_status"] == "running"
assert {peer["role"] for peer in result["peers"]} == {"MME", "HSS", "HSS_ALT"}
assert result["peers"][2]["diameter_stack_version"] == "2.0"
reference = result["peer_observations_ref"]
assert reference["path"] == ".peer-observations.json"
assert result["peer_observations_ref"]["sha256"]
assert "mme.example.test" not in json.dumps(result)
with open(sys.argv[1].replace("result.json", reference["path"]), encoding="utf-8") as file:
    observations = json.load(file)
assert observations["peers"][0]["observed_origin_host"] == "mme.example.test"
PY
if bash "$results_script" init "$run" <"$tmp/metadata.json" >/dev/null 2>&1; then
    printf 'Existing result record was overwritten\n' >&2
    exit 1
fi
printf '%s\n' '{"case_id":"I-F1-01","status":"not_run","reason":"not_reached"}' |
    bash "$results_script" record "$run"
printf '%s\n' '{"case_id":"I-F3-01","status":"blocked","reason":"vendor_unavailable"}' |
    bash "$results_script" record "$run"
printf '%s\n' '{"case_id":"I-E2E-01","status":"not_run","reason":"not_reached"}' |
    bash "$results_script" record "$run"
python3 - <<'PY' | bash scripts/interop/capture.sh filter-ng >"$run/I-F3-01.pcapng"
import struct
import sys

def frame(payload, sequence, flags):
    ethernet = b"\0" * 12 + b"\x08\x00"
    tcp = (struct.pack("!HHII", 2001, 3868, sequence, 0)
           + bytes([0x50, flags]) + struct.pack("!HHH", 4096, 0, 0) + payload)
    ip = (b"\x45\x00" + struct.pack("!HHHBBH", 20 + len(tcp), 1, 0, 64, 6, 0)
          + b"\xc0\x00\x02\x01\xc0\x00\x02\x02")
    return ethernet + ip + tcp

diameter = b"\x01\x00\x00\x14\x80\x00\x01\x3c" + struct.pack("!III", 16777251, 10, 20)
out = sys.stdout.buffer
out.write(struct.pack("<IHHIIII", 0xA1B2C3D4, 2, 4, 0, 0, 65535, 1))
for offset, packet in enumerate((frame(b"", 100, 2), frame(diameter, 101, 0x18))):
    out.write(struct.pack("<IIII", 1767225630 + offset, 0, len(packet), len(packet)))
    out.write(packet)
PY
hash="$(sha256sum "$run/I-F3-01.pcapng" | cut -d' ' -f1)"
bash scripts/interop/verify-capture.sh --transport tcp "$run/I-F3-01.pcapng"
if bash scripts/interop/verify-capture.sh --transport sctp "$run/I-F3-01.pcapng" >/dev/null 2>&1; then
    printf 'TCP capture was accepted as SCTP\n' >&2
    exit 1
fi
printf '{"case_id":"I-F3-01","artifact_id":"capture-01","path":"I-F3-01.pcapng","sha256":"%s","transport":"sctp","captured_at_utc":"2026-01-01T00:00:30Z"}\n' "$hash" >"$tmp/invalid.json"
if bash "$results_script" capture "$run" <"$tmp/invalid.json" >/dev/null 2>&1; then
    printf 'Capture with mismatched transport was accepted\n' >&2
    exit 1
fi
printf '{"case_id":"I-F3-01","artifact_id":"capture-01","path":"I-F3-01.pcapng","sha256":"%s","transport":"tcp","captured_at_utc":"2026-01-01T00:00:29Z"}\n' "$hash" >"$tmp/invalid.json"
if bash "$results_script" capture "$run" <"$tmp/invalid.json" >/dev/null 2>&1; then
    printf 'Incorrect capture timestamp was accepted\n' >&2
    exit 1
fi
printf '{"case_id":"I-F3-01","artifact_id":"capture-01","path":"I-F3-01.pcapng","sha256":"%s","transport":"tcp","captured_at_utc":"2026-01-01T00:00:30Z"}\n' "$hash" >"$tmp/invalid.json"
bash "$results_script" capture "$run" <"$tmp/invalid.json"
printf '%s\n' '{"ts":"2026-01-01T00:00:30Z","level":"info","event":"diameter.routing.forwarded","private":"subscriber"}' >"$run/opendsc.events.jsonl"
log_hash="$(sha256sum "$run/opendsc.events.jsonl" | cut -d' ' -f1)"
if printf '{"case_id":"I-F3-01","path":"opendsc.events.jsonl","sha256":"%s","line":1}\n' "$log_hash" |
    bash "$results_script" event "$run" >/dev/null 2>&1; then
    printf 'Unsanitized event was accepted\n' >&2
    exit 1
fi
printf '%s\n' '{"ts":"2026-01-01T00:00:30Z","level":"info","event":"diameter.routing.forwarded","msg":{"command_code":316}}' >"$run/opendsc.events.jsonl"
log_hash="$(sha256sum "$run/opendsc.events.jsonl" | cut -d' ' -f1)"
if printf '{"case_id":"I-F3-01","path":"opendsc.events.jsonl","sha256":"%s","line":2}\n' "$log_hash" |
    bash "$results_script" event "$run" >/dev/null 2>&1; then
    printf 'Missing event was accepted\n' >&2
    exit 1
fi
printf '{"case_id":"I-F3-01","path":"opendsc.events.jsonl","sha256":"%s","line":1}\n' "$log_hash" |
    bash "$results_script" event "$run"
if printf '{"case_id":"I-F3-01","path":"opendsc.events.jsonl","sha256":"%s","line":1}\n' "$log_hash" |
    bash "$results_script" event "$run" >/dev/null 2>&1; then
    printf 'Duplicate event was accepted\n' >&2
    exit 1
fi
if printf '%s\n' '{"status":"blocked","completed_at_utc":"2026-01-01T00:00:30Z","reason":"vendor_unavailable"}' |
    bash "$results_script" finish "$run" >/dev/null 2>&1; then
    printf 'Capture extending beyond the run was accepted\n' >&2
    exit 1
fi
if bash "$results_script" capture "$run" <"$tmp/invalid.json" >/dev/null 2>&1; then
    printf 'Duplicate capture artifact was accepted\n' >&2
    exit 1
fi
chmod 644 "$run/I-F3-01.pcapng"
if printf '%s\n' '{"status":"blocked","completed_at_utc":"2026-01-01T00:01:00Z","reason":"vendor_unavailable"}' |
    bash "$results_script" finish "$run" >/dev/null 2>&1; then
    printf 'Insecure capture permissions were accepted\n' >&2
    exit 1
fi
chmod 600 "$run/I-F3-01.pcapng"
size="$(stat -c '%s' "$run/I-F3-01.pcapng")"
printf 'x' >>"$run/I-F3-01.pcapng"
if printf '%s\n' '{"status":"blocked","completed_at_utc":"2026-01-01T00:01:00Z","reason":"vendor_unavailable"}' |
    bash "$results_script" finish "$run" >/dev/null 2>&1; then
    printf 'Modified capture was accepted\n' >&2
    exit 1
fi
truncate -s "$size" "$run/I-F3-01.pcapng"
ln -s I-F3-01.pcapng "$run/I-F3-02.pcapng"
printf '{"case_id":"I-F3-01","artifact_id":"capture-02","path":"I-F3-02.pcapng","sha256":"%s","transport":"tcp","captured_at_utc":"2026-01-01T00:00:30Z"}\n' "$hash" >"$tmp/invalid.json"
if bash "$results_script" capture "$run" <"$tmp/invalid.json" >/dev/null 2>&1; then
    printf 'Symlinked capture was accepted\n' >&2
    exit 1
fi
if printf '%s\n' '{"case_id":"I-F1-01","status":"passed","reason":"not_reached"}' |
    bash "$results_script" record "$run" >/dev/null 2>&1; then
    printf 'A scenario without evidence was accepted\n' >&2
    exit 1
fi
if printf '%s\n' '{"case_id":"I-F1-01","status":"not_run","reason":"not_reached"}' |
    bash "$results_script" record "$run" >/dev/null 2>&1; then
    printf 'A scenario record was overwritten\n' >&2
    exit 1
fi
if printf '%s\n' '{"case_id":"I-F6-01","status":"blocked","reason":"private.example.net"}' |
    bash "$results_script" record "$run" >/dev/null 2>&1; then
    printf 'Private data was accepted as a scenario reason\n' >&2
    exit 1
fi
if printf '%s\n' '{"status":"passed","completed_at_utc":"2026-01-01T00:01:00Z","reason":"scenario_blocked"}' |
    bash "$results_script" finish "$run" >/dev/null 2>&1; then
    printf 'A run without validated scenario evidence was accepted\n' >&2
    exit 1
fi
printf '%s\n' '{"status":"blocked","completed_at_utc":"2026-01-01T00:01:00Z","reason":"vendor_unavailable"}' |
    bash "$results_script" finish "$run"
python3 - "$run/result.json" <<'PY'
import json
import sys
with open(sys.argv[1]) as f:
    result = json.load(f)
assert result["overall_status"] == "blocked"
assert result["terminal_reason"] == "vendor_unavailable"
assert result["completed_at_utc"] == "2026-01-01T00:01:00Z"
assert [(case["case_id"], case["status"], case["block_reason"])
        for case in result["scenarios"]] == [
    ("I-F2-01", "blocked", "scenario_blocked"),
    ("I-F4-01", "not_run", "not_reached"),
    ("I-F1-01", "not_run", "not_reached"),
    ("I-F3-01", "blocked", "vendor_unavailable"),
    ("I-E2E-01", "not_run", "not_reached"),
]
f3 = next(case for case in result["scenarios"] if case["case_id"] == "I-F3-01")
assert f3["capture_refs"][0]["artifact_id"] == "capture-01"
assert f3["log_event_refs"][0]["line"] == 1
PY
if printf '%s\n' '{"case_id":"I-F6-01","status":"not_run","reason":"not_reached"}' |
    bash "$results_script" record "$run" >/dev/null 2>&1; then
    printf 'A terminal run accepted another scenario\n' >&2
    exit 1
fi
if printf '%s\n' '{"status":"failed","completed_at_utc":"2026-01-01T00:02:00Z","reason":"test_failed"}' |
    bash "$results_script" finish "$run" >/dev/null 2>&1; then
    printf 'A terminal run was changed\n' >&2
    exit 1
fi
mkdir -m 700 "$failed_run"
python3 - "$tmp/metadata.json" "$tmp/invalid.json" <<'PY'
import json
import sys
with open(sys.argv[1]) as f:
    data = json.load(f)
data["run_id"] = "F7-20260101T000001Z-87654321"
data["started_at_utc"] = "2026-01-01T00:00:01Z"
with open(sys.argv[2], "w") as f:
    json.dump(data, f)
PY
bash "$results_script" init "$failed_run" <"$tmp/invalid.json"
for terminal in \
    '{"status":"failed","completed_at_utc":"2026-01-01T00:01:00Z","reason":"vendor_unavailable"}' \
    '{"status":"failed","completed_at_utc":"2026-01-01T00:01:00Z","reason":"test_failed"}' \
    '{"status":"blocked","completed_at_utc":"2026-01-01T00:01:00Z","reason":"test_failed"}'; do
    if printf '%s\n' "$terminal" |
        bash "$results_script" finish "$failed_run" >/dev/null 2>&1; then
        printf 'Inconsistent terminal status and reason were accepted\n' >&2
        exit 1
    fi
done
printf '%s\n' '{"case_id":"I-F6-01","status":"failed","reason":"test_failed"}' |
    bash "$results_script" record "$failed_run"
if printf '%s\n' '{"status":"blocked","completed_at_utc":"2026-01-01T00:01:00Z","reason":"scenario_blocked"}' |
    bash "$results_script" finish "$failed_run" >/dev/null 2>&1; then
    printf 'Failed scenario was hidden by a blocked run\n' >&2
    exit 1
fi
printf '%s\n' '{"status":"failed","completed_at_utc":"2026-01-01T00:01:00Z","reason":"test_failed"}' |
    bash "$results_script" finish "$failed_run"

python3 - "$fixture/scripts/interop/results.py" "$run/result.json" "$tmp/F7.md" <<'PY'
import importlib.util
import json
import os
import sys

sys.dont_write_bytecode = True
module_path, result_path, report_path = sys.argv[1:]
sys.path.insert(0, os.path.dirname(module_path))
spec = importlib.util.spec_from_file_location("interop_results", module_path)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
with open(result_path, encoding="utf-8") as file:
    result = json.load(file)
result["overall_status"] = "running"
result["completed_at_utc"] = None
result["terminal_reason"] = None
def passing_case(case_id):
    captures = []
    if case_id == "I-F3-01":
        captures = [{
            "artifact_id": "capture-01", "path": "I-F3-01.pcapng", "sha256": "b" * 64,
            "transport": "tcp", "captured_at_utc": "2026-01-01T00:01:00Z",
        }]
    return {
        "case_id": case_id, "status": "passed", "started_at_utc": "2026-01-01T00:00:30Z",
        "completed_at_utc": "2026-01-01T00:00:31Z", "expected": "synthetic",
        "observed": {"source": "independent-mme-hss"}, "capture_refs": captures,
        "log_event_refs": [], "block_reason": None, "configuration_ref": None,
    }

result["scenarios"] = [passing_case(case_id) for case_id in sorted(module.F7_REQUIRED_LOCAL)]
with open(result_path, "w", encoding="utf-8") as file:
    json.dump(result, file, sort_keys=True, indent=2)
    file.write("\n")
module.REPORT_PATH = report_path
ci_cases = [
    {"case_id": case_id, "status": "passed"}
    for case_id in module.F7_REQUIRED_CI
]
local_cases = [
    {"case_id": case_id, "status": "passed"}
    for case_id in module.F7_REQUIRED_LOCAL
]
module.validate_required_coverage("F7", "ci", ci_cases)
module.validate_required_coverage("F7", "local", local_cases)
for feature, tier, cases in (
    ("F7", "ci", ci_cases[:-1]),
    ("F7", "local", local_cases[:-1]),
    ("F7", "ci", ci_cases[:-1] + [{"case_id": ci_cases[-1]["case_id"], "status": "blocked"}]),
):
    try:
        module.validate_required_coverage(feature, tier, cases)
    except ValueError:
        pass
    else:
        raise SystemExit("Incomplete or blocked acceptance coverage was accepted")

def publish(record):
    with open(report_path, "w", encoding="utf-8") as file:
        file.write("<!-- opendsc-interop-record-v1 -->\n")
        file.write("<!-- example: illustrative; reason: sanitized run record -->\n")
        file.write("```json\n")
        json.dump(record, file, indent=2, sort_keys=True)
        file.write("\n```\n<!-- /opendsc-interop-record-v1 -->\n")

validate_published_report = module.validate_published_report
validate_scenarios = module.validate_scenarios
validate_observation = module.OBSERVATION.validate
module.validate_scenarios = lambda *_args: None
module.OBSERVATION.validate = lambda _case_id, observation: observation
module.validate_published_report = lambda *_args: None
module.finish(
    os.path.dirname(result_path),
    {
        "status": "passed",
        "completed_at_utc": "2026-01-01T00:02:00Z",
        "reason": None,
    },
)
module.validate_scenarios = validate_scenarios
module.OBSERVATION.validate = validate_observation
module.validate_published_report = validate_published_report
with open(result_path, encoding="utf-8") as file:
    result = json.load(file)
record = {
    "run": {key: result[key] for key in module.REQUIRED},
    "scenarios": [
        {key: case[key] for key in module.REPORT_CASE_FIELDS}
        for case in result["scenarios"]
    ],
}
publish(record)
module.validate_published_report(result)

version_mismatch = json.loads(json.dumps(record))
version_mismatch["run"]["otp_version"] = "29.0.0"
publish(version_mismatch)
try:
    module.validate_published_report(result)
except ValueError:
    pass
else:
    raise SystemExit("Published report with mismatched runtime metadata was accepted")

capture_mismatch = json.loads(json.dumps(record))
case = next(item for item in capture_mismatch["scenarios"] if item["case_id"] == "I-F3-01")
case["capture_refs"][0]["sha256"] = "0" * 64
publish(capture_mismatch)
try:
    module.validate_published_report(result)
except ValueError:
    pass
else:
    raise SystemExit("Published report with mismatched capture metadata was accepted")
PY

saved_run="$tmp/saved-run"
mv -- "$run" "$saved_run"
mkdir -m 700 "$run"
if bash "$results_script" init "$run" <"$tmp/metadata.json" >/dev/null 2>&1; then
    printf 'A previously reserved run ID was reused\n' >&2
    exit 1
fi
rm -- "$run/.peer-observations.json"
rmdir -- "$run"
mv -- "$saved_run" "$run"

registry="$fixture/interop-evidence/.used-run-ids"
backup="$tmp/registry-backup"
cp -a -- "$registry" "$backup"
rm -rf -- "$registry"
recovery_run="$fixture/interop-evidence/F7-20260101T000002Z-abcdef12"
mkdir -m 700 "$recovery_run"
python3 - "$tmp/metadata.json" "$tmp/recovery.json" <<'PY'
import json
import sys
with open(sys.argv[1]) as file:
    data = json.load(file)
data["run_id"] = "F7-20260101T000002Z-abcdef12"
data["started_at_utc"] = "2026-01-01T00:00:02Z"
with open(sys.argv[2], "w") as file:
    json.dump(data, file)
PY
if bash "$results_script" init "$recovery_run" <"$tmp/recovery.json" >/dev/null 2>&1; then
    printf 'A missing registry with established history was accepted\n' >&2
    exit 1
fi
rm -- "$recovery_run/.peer-observations.json"
if printf '{"backup_directory":"%s","confirmed_trustworthy":false}\n' "$backup" |
    bash "$results_script" restore-registry "$fixture/interop-evidence" >/dev/null 2>&1; then
    printf 'Unconfirmed registry recovery was accepted\n' >&2
    exit 1
fi
rm -- "$backup/F7-20260101T000001Z-87654321"
if printf '{"backup_directory":"%s","confirmed_trustworthy":true}\n' "$backup" |
    bash "$results_script" restore-registry "$fixture/interop-evidence" >/dev/null 2>&1; then
    printf 'A registry backup missing surviving run history was accepted\n' >&2
    exit 1
fi
: >"$backup/F7-20260101T000001Z-87654321"
chmod 600 "$backup/F7-20260101T000001Z-87654321"
printf '{"backup_directory":"%s","confirmed_trustworthy":true}\n' "$backup" |
    bash "$results_script" restore-registry "$fixture/interop-evidence"
[[ -f "$fixture/interop-evidence/.registry-established" ]]
[[ -f "$registry/F7-20260101T000000Z-12345678" ]]
[[ -f "$registry/F7-20260101T000001Z-87654321" ]]
[[ ! -e "$fixture/interop-evidence/.registry-recovery-pending" ]]
bash "$results_script" init "$recovery_run" <"$tmp/recovery.json"
printf 'interrupted recovery\n' >"$fixture/interop-evidence/.registry-recovery-pending"
chmod 600 "$fixture/interop-evidence/.registry-recovery-pending"
if bash "$results_script" init "$recovery_run" <"$tmp/recovery.json" >/dev/null 2>&1; then
    printf 'A run proceeded during interrupted registry recovery\n' >&2
    exit 1
fi
printf 'Interop result metadata checks passed\n'

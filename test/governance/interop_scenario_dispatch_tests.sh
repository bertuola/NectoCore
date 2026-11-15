#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/opendsc-interop-dispatch.XXXXXXXX")"
trap 'rm -rf -- "$tmp"' EXIT

fixture="$tmp/repo"
mkdir -p "$fixture/scripts/interop" "$fixture/interop-evidence"
chmod 700 "$fixture/interop-evidence"
cp "$root/scripts/interop/common.sh" "$root/scripts/interop/scenarios.sh" \
    "$root/scripts/interop/render-config.sh" \
    "$root/scripts/interop/sanitize-observation.py" \
    "$fixture/scripts/interop/"
printf 'interop-evidence/\n' >"$fixture/.gitignore"
git -C "$fixture" init -q
git -C "$fixture" add .gitignore
git -C "$fixture" -c user.name="Interop fixture" -c user.email="interop-fixture@example.invalid" \
    commit -q -m "Create scenario-dispatch fixture"

cat >"$fixture/scripts/interop/results.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
input="$(cat)"
printf '%s\t%s\n' "$1" "$input" >>"$INTEROP_TEST_CALLS"
EOF
chmod 700 "$fixture/scripts/interop/results.sh"
cat >"$fixture/interop-evidence/interop.local.env" <<'EOF'
TRANSPORT=tcp
DSC_HOST=dra.example.net
DSC_REALM=example.net
DSC_ADDR=192.0.2.10
DSC_PORT=3868
DSC_IFACE=lab0
MME_HOST=mme.example.net
MME_REALM=example.net
MME_ADDR=192.0.2.20
HSS_HOST=hss.example.net
HSS_REALM=example.net
HSS_ADDR=192.0.2.30
HSS_PORT=3869
HSS_ALT_HOST=hss-alt.example.net
HSS_ALT_REALM=example.net
HSS_ALT_ADDR=192.0.2.31
HSS_ALT_PORT=3870
MME_REMOTE_PORT=3901
HSS_REMOTE_PORT=3902
HSS_ALT_REMOTE_PORT=3903
CLIENT_PORT=2001
DSC_UNIT=opendsc
EOF
chmod 600 "$fixture/interop-evidence/interop.local.env"

run_id=F7-20260101T000000Z-12345678
run_dir="$fixture/interop-evidence/$run_id"
mkdir -m 700 "$run_dir"
python3 -B - "$run_dir/result.json" <<'PY'
import json
import sys

case_ids = [f"I-F1-{index:02}" for index in range(1, 23)]
case_ids += ["I-F3-01", "I-F3-02", "I-F4-01", "I-F5-01"]
case_ids += [f"I-F6-{index:02}" for index in range(1, 7)]
case_ids += ["I-E2E-01"]
with open(sys.argv[1], "w", encoding="utf-8") as stream:
    json.dump({"scenarios": [{"case_id": case_id} for case_id in case_ids]}, stream)
PY

INTEROP_ENV="$fixture/interop-evidence/interop.local.env" \
    INTEROP_TEST_CALLS="$tmp/calls.tsv" \
    bash "$fixture/scripts/interop/scenarios.sh" local "$run_dir"

python3 -B - "$tmp/calls.tsv" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as stream:
    calls = [(command, json.loads(payload)) for command, payload in
             (line.rstrip("\n").split("\t", 1) for line in stream)]
records = [payload for command, payload in calls if command == "record"]
snapshots = [payload for command, payload in calls if command == "snapshot"]
assert len(records) == 66, len(records)
assert len(snapshots) == 33, len(snapshots)
by_case = {item["case_id"]: item for item in records}
assert len(by_case) == 33
supported = {
    "I-F1-01", "I-F1-02", "I-F1-03", "I-F1-05", "I-F1-06", "I-F1-07",
    "I-F1-04", "I-F1-08", "I-F1-09", "I-F1-10", "I-F1-11", "I-F1-12", "I-F1-13",
    "I-F1-14", "I-F1-15", "I-F1-16", "I-F1-17", "I-F1-18", "I-F1-19", "I-F1-20",
    "I-F1-21", "I-F1-22",
    "I-F3-01", "I-F3-02",
    "I-F4-01", "I-F5-01", "I-E2E-01",
    "I-F6-01", "I-F6-02", "I-F6-03", "I-F6-04", "I-F6-05", "I-F6-06",
}
assert all(by_case[case]["status"] == "blocked" and
           by_case[case]["reason"] == "vendor_unavailable" for case in supported)
assert all(item["reason"] == "scenario_blocked"
           for case, item in by_case.items() if case not in supported)
assert {item["case_id"] for item in snapshots} == supported
profiles = {item["case_id"]: item["profile"] for item in snapshots}
assert all(profiles[case] == "mme-outbound" for case in (
    "I-F1-08", "I-F1-11", "I-F1-12", "I-F1-21", "I-F1-22"))
assert profiles["I-F1-04"] == "mme-outbound-host-mismatch"
assert profiles["I-F1-20"] == "mme-outbound-realm-mismatch"
assert all(profiles[case] == "hss-outbound" for case in (
    "I-F1-16", "I-F1-17", "I-F1-18"))
assert profiles["I-F1-19"] == "inbound"
assert not any(command in {"capture", "events", "evaluate"} for command, _ in calls)
PY

cat >"$fixture/scripts/interop/capture-session.py" <<'PY'
#!/usr/bin/env python3
import os
import signal
import sys
import time

run_dir, capture_id = sys.argv[1:3]
with open(os.environ["INTEROP_TEST_ORDER"], "a", encoding="utf-8") as stream:
    stream.write("capture\n")
ready = os.path.join(run_dir, "." + capture_id + ".ready")
with open(ready, "w", encoding="ascii"):
    pass
os.chmod(ready, 0o600)
signal.signal(signal.SIGINT, lambda signum, frame: sys.exit(0))
while True:
    time.sleep(1)
PY
chmod 700 "$fixture/scripts/interop/capture-session.py"
cat >"$tmp/trigger-hook" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if [[ "$1" == trigger && "$2" == I-F1-22 ]]; then
    printf 'trigger\n' >>"$INTEROP_TEST_ORDER"
    printf '{"source":"independent-hss","result_code":2001,"identities_match":true,"capabilities_match":true,"host_ip_matches_local_bind":true}\n'
else
    exit 1
fi
EOF
chmod 700 "$tmp/trigger-hook"
INTEROP_ENV="$fixture/interop-evidence/interop.local.env" \
INTEROP_TEST_ORDER="$tmp/profile-order.txt" \
    bash -c '
        set -euo pipefail
        source "$1/scripts/interop/scenarios.sh"
        run_dir="$2"
        run_id="$(basename "$run_dir")"
        profile=local
        VENDOR_HOOK="$3"
        DSC_IFACE=lab0 DSC_ADDR=192.0.2.10 TRANSPORT=tcp
        DSC_PORT=3868 HSS_PORT=3869 HSS_ALT_PORT=3870
        CASE_TIMEOUT=2 READINESS_TIMEOUT=2 CLEANUP_TIMEOUT=2
        capture_pid=
        interop_switch_peer_profile() {
            printf "switch\n" >>"$INTEROP_TEST_ORDER"
        }
        interop_scenario_start_capture I-F1-22 capture-order mme-outbound
        [[ "$INTEROP_SCENARIO_OBSERVATION" == *"host_ip_matches_local_bind"* ]]
    ' bash "$fixture" "$run_dir" "$tmp/trigger-hook"
python3 -B - "$tmp/profile-order.txt" <<'PY'
import sys
with open(sys.argv[1], encoding="utf-8") as stream:
    assert stream.read().splitlines() == ["capture", "switch", "trigger"]
PY

failure_run_dir="$fixture/interop-evidence/$run_id-cleanup-failure"
mkdir -m 700 "$failure_run_dir"
python3 -B - "$failure_run_dir/result.json" <<'PY'
import json
import sys

with open(sys.argv[1], "w", encoding="utf-8") as stream:
    json.dump({"scenarios": [
        {"case_id": "I-F1-22"},
        {"case_id": "I-F3-01"},
    ]}, stream)
PY
failure_env="$fixture/interop-evidence/cleanup-failure.env"
cp "$fixture/interop-evidence/interop.local.env" "$failure_env"
printf 'VENDOR_HOOK=%s\n' "$tmp/cleanup-failure-hook" >>"$failure_env"
chmod 600 "$failure_env"
cat >"$tmp/cleanup-failure-hook" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
[[ "$1" == trigger ]] || exit 1
printf 'trigger:%s\n' "$2" >>"$INTEROP_TEST_ORDER"
case "$2" in
    I-F1-22)
        printf '{"source":"independent-hss","result_code":2001,"identities_match":true,"capabilities_match":true,"host_ip_matches_local_bind":true}\n'
        ;;
    I-F3-01)
        printf '{"source":"independent-mme-hss","result_code":2001,"request_avps_preserved":true,"answer_avps_preserved":true,"end_to_end_id":1234}\n'
        ;;
esac
EOF
chmod 700 "$tmp/cleanup-failure-hook"
: >"$tmp/cleanup-failure-order.txt"
: >"$tmp/cleanup-failure-calls.tsv"
INTEROP_ENV="$failure_env" \
INTEROP_TEST_ORDER="$tmp/cleanup-failure-order.txt" \
INTEROP_TEST_CALLS="$tmp/cleanup-failure-calls.tsv" \
    bash -c '
        set -euo pipefail
        source "$1/scripts/interop/scenarios.sh"
        run_dir="$2"
        profile=local
        CASE_TIMEOUT=2 READINESS_TIMEOUT=2 CLEANUP_TIMEOUT=2
        capture_pid=
        interop_scenario_ensure_profile() { return 0; }
        interop_switch_peer_profile() {
            printf "switch\n" >>"$INTEROP_TEST_ORDER"
        }
        interop_interrupt_process() {
            kill -TERM "$1"
            wait "$1" 2>/dev/null || true
            return 1
        }
        run_status=0
        interop_scenarios_run "$profile" "$run_dir" || run_status=$?
        if [[ "$run_status" == 0 ]]; then
            printf "Scenario dispatcher continued after owned capture cleanup failed\n" >&2
            exit 1
        fi
        if [[ -z "$capture_pid" ]]; then
            printf "Capture process handle was lost after cleanup failure\n" >&2
            exit 1
        fi
        interop_cleanup_processes
    ' bash "$fixture" "$failure_run_dir"
python3 -B - "$tmp/cleanup-failure-order.txt" "$tmp/cleanup-failure-calls.tsv" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as stream:
    assert stream.read().splitlines() == [
        "capture", "switch", "trigger:I-F1-22",
    ]
with open(sys.argv[2], encoding="utf-8") as stream:
    calls = [(command, json.loads(payload)) for command, payload in
             (line.rstrip("\n").split("\t", 1) for line in stream)]
records = [payload for command, payload in calls if command == "record"]
assert any(record["case_id"] == "I-F1-22" and
           record["status"] == "failed" and
           record["reason"] == "cleanup_failed" for record in records)
assert not any(record["case_id"] == "I-F3-01" for record in records)
PY

python3 -B - "$run_dir/opendsc.events.jsonl" <<'PY'
import json
import sys

events = [
    {"ts": "2026-01-01T00:00:29Z", "event": "diameter.peer.up"},
    {"ts": "2026-01-01T00:00:31Z", "event": "diameter.routing.selected"},
    {"ts": "2026-01-01T00:00:32Z", "event": "diameter.routing.forwarded"},
    {"ts": "2026-01-01T00:00:32Z", "event": "diameter.routing.failover"},
    {"ts": "2026-01-01T00:00:35Z", "event": "diameter.routing.selected"},
    {"ts": "2026-01-01T00:00:32Z", "event": "diameter.routing.rejected"},
    {"ts": "2026-01-01T00:00:32Z", "event": "diameter.peer.up"},
    {"ts": "2026-01-01T00:00:32Z", "event": "diameter.routing.forwarded"},
    {"ts": "2026-01-01T00:00:32Z", "event": "diameter.peer.admission_rejected"},
    {"ts": "2026-01-01T00:00:32Z", "event": "diameter.peer.down"},
    {"ts": "2026-01-01T00:00:32Z", "event": "alarm.raised"},
    {"ts": "2026-01-01T00:00:32Z", "event": "diameter.peer.up"},
    {"ts": "2026-01-01T00:00:32Z", "event": "alarm.cleared"},
    {"ts": "2026-01-01T00:00:32Z", "event": "diameter.routing.selected"},
    {"ts": "2026-01-01T00:00:32Z", "event": "diameter.routing.forwarded"},
    {"ts": "2026-01-01T00:00:32Z", "event": "diameter.routing.selected"},
    {"ts": "2026-01-01T00:00:32Z", "event": "diameter.routing.forwarded"},
    {"ts": "2026-01-01T00:00:40Z", "event": "diameter.peer.capx_timeout"},
    {"ts": "2026-01-01T00:00:40Z", "event": "diameter.peer.reconnect_scheduled"},
    {"ts": "2026-01-01T00:00:42Z", "event": "diameter.peer.watchdog"},
    {"ts": "2026-01-01T00:00:42Z", "event": "diameter.peer.watchdog"},
    {"ts": "2026-01-01T00:00:42Z", "event": "diameter.peer.reconnect_scheduled"},
    {"ts": "2026-01-01T00:00:42Z", "event": "diameter.peer.down"},
    {"ts": "2026-01-01T00:00:44Z", "event": "diameter.peer.dpr_received"},
    {"ts": "2026-01-01T00:00:44Z", "event": "diameter.peer.reconnect_scheduled"},
    {"ts": "2026-01-01T00:00:44Z", "event": "diameter.peer.down"},
    {"ts": "2026-01-01T00:00:46Z", "event": "node.shutdown_started"},
    {"ts": "2026-01-01T00:00:46Z", "event": "diameter.peer.dpr_sent"},
    {"ts": "2026-01-01T00:00:46Z", "event": "diameter.peer.dpr_sent"},
    {"ts": "2026-01-01T00:00:46Z", "event": "diameter.peer.dpa_timeout"},
    {"ts": "2026-01-01T00:00:46Z", "event": "diameter.peer.down"},
    {"ts": "2026-01-01T00:00:46Z", "event": "diameter.peer.down"},
    {"ts": "2026-01-01T00:00:48Z", "event": "diameter.peer.admission_rejected"},
    {"ts": "2026-01-01T00:00:48Z", "event": "diameter.peer.reconnect_scheduled"},
    {"ts": "2026-01-01T00:00:50Z", "event": "diameter.peer.admission_rejected"},
    {"ts": "2026-01-01T00:00:52Z", "event": "diameter.peer.connect_failed"},
    {"ts": "2026-01-01T00:00:52Z", "event": "diameter.peer.reconnect_scheduled"},
    {"ts": "2026-01-01T00:00:54Z", "event": "diameter.peer.up"},
]
with open(sys.argv[1], "w", encoding="utf-8") as stream:
    for event in events:
        stream.write(json.dumps(event) + "\n")
PY
chmod 600 "$run_dir/opendsc.events.jsonl"
: >"$tmp/finalize-calls.tsv"
INTEROP_ENV="$fixture/interop-evidence/interop.local.env" \
INTEROP_TEST_CALLS="$tmp/finalize-calls.tsv" \
    bash -c '
        set -euo pipefail
        source "$1/scripts/interop/scenarios.sh"
        INTEROP_SCENARIO_IDS=(I-F3-01)
        INTEROP_SCENARIO_STARTS=(2026-01-01T00:00:30Z)
        INTEROP_SCENARIO_ENDS=(2026-01-01T00:00:33Z)
        INTEROP_SCENARIO_OBSERVATIONS=("{\"source\":\"independent-mme-hss\",\"result_code\":2001,\"request_avps_preserved\":true,\"answer_avps_preserved\":true,\"end_to_end_id\":1234}")
        INTEROP_SCENARIO_CAPTURE_IDS=(capture-01)
        interop_scenarios_finalize "$2"
    ' bash "$fixture" "$run_dir"
python3 -B - "$tmp/finalize-calls.tsv" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as stream:
    calls = [(command, json.loads(payload)) for command, payload in
             (line.rstrip("\n").split("\t", 1) for line in stream)]
batch = next(payload for command, payload in calls if command == "events")
evaluation = next(payload for command, payload in calls if command == "evaluate")
assert [item["line"] for item in batch["references"]] == [2, 3, 8, 14, 15, 16, 17]
assert batch["case_id"] == evaluation["case_id"] == "I-F3-01"
assert evaluation["observation"]["end_to_end_id"] == 1234
PY

: >"$tmp/f6-finalize-calls.tsv"
INTEROP_ENV="$fixture/interop-evidence/interop.local.env" \
INTEROP_TEST_CALLS="$tmp/f6-finalize-calls.tsv" \
    bash -c '
        set -euo pipefail
        source "$1/scripts/interop/scenarios.sh"
        INTEROP_SCENARIO_IDS=(I-F6-02)
        INTEROP_SCENARIO_STARTS=(2026-01-01T00:00:30Z)
        INTEROP_SCENARIO_ENDS=(2026-01-01T00:00:33Z)
        INTEROP_SCENARIO_OBSERVATIONS=("{\"source\":\"independent-mme-hss\",\"result_code\":3002,\"targets_not_delivered\":true,\"end_to_end_id\":1234}")
        INTEROP_SCENARIO_CAPTURE_IDS=(capture-02)
        interop_scenarios_finalize "$2"
    ' bash "$fixture" "$run_dir"
python3 -B - "$tmp/f6-finalize-calls.tsv" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as stream:
    calls = [(command, json.loads(payload)) for command, payload in
             (line.rstrip("\n").split("\t", 1) for line in stream)]
batch = next(payload for command, payload in calls if command == "events")
evaluation = next(payload for command, payload in calls if command == "evaluate")
assert [item["line"] for item in batch["references"]] == [6]
assert batch["case_id"] == evaluation["case_id"] == "I-F6-02"
assert evaluation["observation"]["result_code"] == 3002
PY

cat >"$tmp/f4-f5-e2e-finalize.sh" <<'BASH'
#!/usr/bin/env bash
set -euo pipefail
source "$1/scripts/interop/scenarios.sh"
INTEROP_SCENARIO_IDS=(I-F4-01 I-F5-01 I-E2E-01)
INTEROP_SCENARIO_STARTS=(2026-01-01T00:00:30Z 2026-01-01T00:00:30Z 2026-01-01T00:00:30Z)
INTEROP_SCENARIO_ENDS=(2026-01-01T00:00:33Z 2026-01-01T00:00:33Z 2026-01-01T00:00:33Z)
INTEROP_SCENARIO_CAPTURE_IDS=(capture-04 capture-05 capture-06)
INTEROP_SCENARIO_OBSERVATIONS=(
    '{"source":"independent-mme-hss","capabilities":{"source":"independent-mme-hss","mme_result_code":2001,"hss_result_code":2001,"identities_match":true,"mme_s6a_advertised":true,"hss_s6a_advertised":true,"dsc_relay_advertised":true},"ulr":{"source":"independent-mme-hss","result_code":2001,"request_avps_preserved":true,"answer_avps_preserved":true,"end_to_end_id":1240},"air":{"source":"independent-mme-hss","result_code":2001,"request_avps_preserved":true,"answer_avps_preserved":true,"end_to_end_id":1241},"unknown_peer":{"source":"independent-unknown","result_code":3010,"transport_closed":true,"peer_admitted":false,"end_to_end_id":1242}}'
    '{"source":"independent-mme-hss","hss_offline":true,"hss_recovered":true,"mme_healthy":true,"hss_result_code":2001}'
    '{"capabilities":{"source":"independent-mme-hss","mme_result_code":2001,"hss_result_code":2001,"identities_match":true,"mme_s6a_advertised":true,"hss_s6a_advertised":true,"dsc_relay_advertised":true},"ulr":{"source":"independent-mme-hss","result_code":2001,"request_avps_preserved":true,"answer_avps_preserved":true,"end_to_end_id":1250},"air":{"source":"independent-mme-hss","result_code":2001,"request_avps_preserved":true,"answer_avps_preserved":true,"end_to_end_id":1251},"recovered_ulr":{"source":"independent-mme-hss","result_code":2001,"request_avps_preserved":true,"answer_avps_preserved":true,"end_to_end_id":1252},"alarm":{"source":"independent-mme-hss","hss_offline":true,"hss_recovered":true,"mme_healthy":true,"hss_result_code":2001}}'
)
interop_scenarios_finalize "$2"
BASH
chmod 700 "$tmp/f4-f5-e2e-finalize.sh"
: >"$tmp/f4-f5-e2e-finalize-calls.tsv"
INTEROP_ENV="$fixture/interop-evidence/interop.local.env" \
INTEROP_TEST_CALLS="$tmp/f4-f5-e2e-finalize-calls.tsv" \
    bash "$tmp/f4-f5-e2e-finalize.sh" "$fixture" "$run_dir"
python3 -B - "$tmp/f4-f5-e2e-finalize-calls.tsv" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as stream:
    calls = [(command, json.loads(payload)) for command, payload in
             (line.rstrip("\n").split("\t", 1) for line in stream)]
batches = [payload for command, payload in calls if command == "events"]
evaluations = [payload for command, payload in calls if command == "evaluate"]
assert [item["case_id"] for item in batches] == ["I-F4-01", "I-F5-01", "I-E2E-01"], batches
actual_lines = [[ref["line"] for ref in batch["references"]] for batch in batches]
assert actual_lines == [
    [2, 3, 7, 8, 9, 12, 14, 15, 16, 17], [7, 10, 11, 12, 13],
    [2, 3, 7, 8, 10, 11, 12, 13, 14, 15, 16, 17],
], actual_lines
assert [item["case_id"] for item in evaluations] == ["I-F4-01", "I-F5-01", "I-E2E-01"], evaluations
assert evaluations[2]["observation"]["recovered_ulr"]["end_to_end_id"] == 1252
PY

cat >"$tmp/f1-lifecycle-finalize.sh" <<'BASH'
#!/usr/bin/env bash
set -euo pipefail
source "$1/scripts/interop/scenarios.sh"
INTEROP_SCENARIO_IDS=(
    I-F1-11 I-F1-12 I-F1-16 I-F1-19 I-F1-04 I-F1-08 I-F1-20 I-F1-21 I-F1-22
)
INTEROP_SCENARIO_STARTS=(
    2026-01-01T00:00:40Z 2026-01-01T00:00:42Z
    2026-01-01T00:00:44Z 2026-01-01T00:00:46Z
    2026-01-01T00:00:48Z 2026-01-01T00:00:50Z
    2026-01-01T00:00:48Z 2026-01-01T00:00:52Z
    2026-01-01T00:00:54Z
)
INTEROP_SCENARIO_ENDS=(
    2026-01-01T00:00:41Z 2026-01-01T00:00:43Z
    2026-01-01T00:00:45Z 2026-01-01T00:00:47Z
    2026-01-01T00:00:49Z 2026-01-01T00:00:51Z
    2026-01-01T00:00:49Z 2026-01-01T00:00:53Z
    2026-01-01T00:00:55Z
)
INTEROP_SCENARIO_CAPTURE_IDS=(
    capture-11 capture-12 capture-16 capture-19 capture-04
    capture-08 capture-20 capture-21 capture-22
)
INTEROP_SCENARIO_OBSERVATIONS=(
    '{"source":"independent-hss","transport_closed":true,"no_cea_sent":true,"peer_admitted":false,"deadline_met":true,"deadline_ms":5000,"tc_ms":30000}'
    '{"source":"independent-mme-hss","no_dwa_sent":true,"transport_closed":true,"mme_healthy":true,"idle_before_dwr":true,"idle_since_us":1794672000000000,"tw_ms":30000}'
    '{"source":"independent-mme-hss","disconnect_cause":0,"result_code":2001,"transport_closed":true,"other_peer_healthy":true,"tc_ms":30000}'
    '{"source":"independent-mme-hss","mme_disconnect_cause":2,"hss_disconnect_cause":2,"hss_result_code":2001,"mme_no_dpa":true,"mme_closed":true,"hss_closed":true,"shutdown_completed":true,"only_two_connected":true,"dpa_timeout_ms":2000}'
    '{"source":"independent-hss","result_code":2001,"peer_admitted":false,"transport_closed":true,"host_matches":false,"realm_matches":true,"tc_ms":30000}'
    '{"source":"independent-mme-hss","result_code":3010,"transport_closed":true,"peer_admitted":false,"end_to_end_id":460,"host_matches":true,"realm_matches":true,"configured_direction":"outbound"}'
    '{"source":"independent-hss","result_code":2001,"peer_admitted":false,"transport_closed":true,"host_matches":true,"realm_matches":false,"tc_ms":30000}'
    '{"source":"independent-hss","transport_refused":true,"peer_admitted":false,"tc_ms":30000}'
    '{"source":"independent-hss","result_code":2001,"identities_match":true,"capabilities_match":true,"host_ip_matches_local_bind":true}'
)
interop_scenarios_finalize "$2"
BASH
chmod 700 "$tmp/f1-lifecycle-finalize.sh"
: >"$tmp/f1-lifecycle-finalize-calls.tsv"
INTEROP_ENV="$fixture/interop-evidence/interop.local.env" \
INTEROP_TEST_CALLS="$tmp/f1-lifecycle-finalize-calls.tsv" \
    bash "$tmp/f1-lifecycle-finalize.sh" "$fixture" "$run_dir"
python3 -B - "$tmp/f1-lifecycle-finalize-calls.tsv" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as stream:
    calls = [(command, json.loads(payload)) for command, payload in
             (line.rstrip("\n").split("\t", 1) for line in stream)]
batches = [payload for command, payload in calls if command == "events"]
assert [item["case_id"] for item in batches] == [
    "I-F1-11", "I-F1-12", "I-F1-16", "I-F1-19", "I-F1-04",
    "I-F1-08", "I-F1-20", "I-F1-21", "I-F1-22",
], batches
assert [[ref["line"] for ref in batch["references"]] for batch in batches] == [
    [18, 19], [20, 21, 22, 23], [24, 25, 26], [27, 28, 29, 30, 31, 32],
    [33, 34], [35], [33, 34], [36, 37], [38],
]
PY

printf 'Interop scenario dispatch checks passed; missing vendor triggers remain blocked\n'

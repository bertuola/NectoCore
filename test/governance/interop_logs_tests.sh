#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root"
umask 077
mkdir -p interop-evidence
tmp="$(mktemp -d "$root/interop-evidence/log-test.XXXXXXXX")"
cleanup() {
    rm -f -- "$tmp/config" "$tmp/bin/journalctl" \
        "$tmp/success/opendsc.raw.jsonl" "$tmp/success/opendsc.events.jsonl" \
        "$tmp/failure/opendsc.raw.jsonl" "$tmp/failure/opendsc.events.jsonl" \
        "$tmp/invalid/opendsc.raw.jsonl" "$tmp/invalid/opendsc.events.jsonl" \
        "$tmp/schema/opendsc.raw.jsonl" "$tmp/schema/opendsc.events.jsonl" \
        "$tmp/file/opendsc.console.log" "$tmp/file/opendsc.raw.jsonl" "$tmp/file/opendsc.events.jsonl" \
        "$tmp/future/opendsc.raw.jsonl" "$tmp/future/opendsc.events.jsonl" \
        "$tmp/warning/opendsc.raw.jsonl" "$tmp/warning/opendsc.events.jsonl" \
        "$tmp/success/opendsc.events.meta.json" "$tmp/failure/opendsc.events.meta.json" \
        "$tmp/invalid/opendsc.events.meta.json" \
        "$tmp/schema/opendsc.events.meta.json" "$tmp/schema/opendsc.raw.meta.json" \
        "$tmp/future/opendsc.events.meta.json" "$tmp/future/opendsc.raw.meta.json" \
        "$tmp/warning/opendsc.events.meta.json" "$tmp/warning/opendsc.raw.meta.json" \
        "$tmp/success/opendsc.raw.meta.json" "$tmp/failure/opendsc.raw.meta.json" \
        "$tmp/invalid/opendsc.raw.meta.json" \
        "$tmp/file/opendsc.events.meta.json" "$tmp/file/opendsc.raw.meta.json" \
        "$tmp/success/opendsc.journal-error" "$tmp/failure/opendsc.journal-error" \
        "$tmp/file/opendsc.journal-error" \
        "$tmp/invalid/opendsc.journal-error" "$tmp/schema/opendsc.journal-error" \
        "$tmp/future/opendsc.journal-error" "$tmp/warning/opendsc.journal-error"
    rmdir "$tmp/bin" "$tmp/success" "$tmp/failure" "$tmp/invalid" "$tmp/schema" "$tmp/file" \
        "$tmp/future" "$tmp/warning" "$tmp" 2>/dev/null || true
}
trap cleanup EXIT
mkdir -m 700 "$tmp/bin" "$tmp/success" "$tmp/failure" "$tmp/invalid" "$tmp/schema" "$tmp/file" \
    "$tmp/future" "$tmp/warning"
cp scripts/interop/interop.local.env.example "$tmp/config"
chmod 600 "$tmp/config"
cat >"$tmp/bin/journalctl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
[[ "$*" == '-u opendsc --since 2026-01-01T00:00:00Z --until 2026-01-01T00:01:00Z -o cat --no-pager' ]]
if [[ "${LOG_TEST_INVALID:-}" == 1 ]]; then
    printf 'not-json PRIVATE-AVP-SENTINEL\n'
    exit 0
fi
if [[ "${LOG_TEST_WARNING:-}" == 1 ]]; then
    printf 'Warning: incomplete journal access\n' >&2
fi
if [[ "${LOG_TEST_SCHEMA:-}" == 1 ]]; then
    python3 -B - <<'PY'
import json
import sys
sys.path.insert(0, "test/governance")
from interop_log_schema_tests import event
print(json.dumps(event("diameter.peer.up", "info")))
print(json.dumps(event("diameter.routing.selected", "debug")))
PY
    exit 0
fi
printf '%s\n' '{"ts":"2026-01-01T00:00:30Z","level":"info","event":"diameter.peer.up","peer":{"id":"external-mme","origin_host":"PRIVATE-HOST"},"msg":{"command_code":316,"payload":"PRIVATE-AVP-SENTINEL"}}'
printf '%s\n' '{"ts":"2026-01-01T00:00:31Z","level":"info","event":"diameter.routing.failover","reason":{"category":"connection_failure","detail":"PRIVATE-DETAIL"}}'
printf '%s\n' '{"ts":"2026-01-01T00:00:32Z","level":"warning","event":"alarm.raised","details":{"alarm_type":"peer_down","alarm_object_kind":"peer","alarm_object_id":"external-hss","alarm_replayed":false,"secret":"PRIVATE-DETAIL"}}'
printf '%s\n' '{"ts":"2026-01-01T00:00:33Z","level":"debug","event":"diameter.routing.selected","details":{"route_tier":"direct","priority":10,"private":"PRIVATE-DETAIL"}}'
printf '%s\n' '{"ts":"2026-01-01T00:00:34Z","level":"warning","event":"diameter.peer.admission_rejected","reason":{"category":"identity_mismatch","detail":"PRIVATE-DETAIL"}}'
printf '%s\n' '{"ts":"2026-01-01T00:00:35Z","level":"warning","event":"diameter.peer.admission_rejected","reason":{"category":"wrong_direction","detail":"PRIVATE-DETAIL"}}'
printf '%s\n' '{"ts":"2026-01-01T00:00:36Z","level":"warning","event":"diameter.peer.admission_rejected","reason":{"category":"duplicate_connection","detail":"PRIVATE-DETAIL"}}'
printf '%s\n' '{"ts":"2026-01-01T00:00:37Z","level":"warning","event":"diameter.peer.capx_timeout","peer":{"direction":"inbound","origin_host":"PRIVATE-HOST"},"reason":{"deadline_ms":5000,"detail":"PRIVATE-DETAIL"}}'
printf '%s\n' '{"ts":"2026-01-01T00:00:38Z","level":"warning","event":"diameter.peer.watchdog","peer":{"id":"external-hss"},"state":{"from":"okay","to":"suspect","secret":"PRIVATE-DETAIL"}}'
printf '%s\n' '{"ts":"2026-01-01T00:00:39Z","level":"info","event":"diameter.peer.reconnect_scheduled","peer":{"id":"external-hss"},"connection":{"timer_kind":"tc","timing_kind":"exact","delay_min_ms":30000,"delay_max_ms":30000,"private":"PRIVATE-DETAIL"}}'
printf '%s\n' '{"ts":"2026-01-01T00:00:40Z","level":"info","event":"diameter.peer.dpr_received","peer":{"id":"external-hss"},"reason":{"disconnect_cause":2,"detail":"PRIVATE-DETAIL"}}'
printf '%s\n' '{"ts":"2026-01-01T00:00:41Z","level":"info","event":"diameter.peer.dpr_received","peer":{"id":"external-hss"},"reason":{"disconnect_cause":42,"detail":"PRIVATE-DETAIL"}}'
printf '%s\n' '{"ts":"2026-01-01T00:00:42Z","level":"info","event":"node.shutdown_started","peer":{"origin_host":"PRIVATE-HOST"}}'
if [[ "${LOG_TEST_FAIL:-}" == 1 ]]; then
    exit 7
fi
EOF
chmod 700 "$tmp/bin/journalctl"
export PATH="$tmp/bin:$PATH" INTEROP_ENV="$tmp/config"
start=2026-01-01T00:00:00Z
end=2026-01-01T00:01:00Z

if bash scripts/interop/collect-logs.sh "$tmp/future" "$start" 2099-01-01T00:00:00Z >/dev/null 2>&1; then
    printf 'A future collection window was accepted\n' >&2
    exit 1
fi
[[ ! -e "$tmp/future/opendsc.raw.jsonl" && ! -e "$tmp/future/opendsc.events.meta.json" ]]

if LOG_TEST_WARNING=1 bash scripts/interop/collect-logs.sh "$tmp/warning" "$start" "$end" >/dev/null 2>&1; then
    printf 'A journal warning was accepted as complete collection\n' >&2
    exit 1
fi
[[ -s "$tmp/warning/opendsc.journal-error" && ! -e "$tmp/warning/opendsc.events.meta.json" &&
   ! -e "$tmp/warning/opendsc.raw.meta.json" ]]

bash scripts/interop/collect-logs.sh "$tmp/success" "$start" "$end"
[[ "$(stat -c '%a' "$tmp/success/opendsc.raw.jsonl")" == 600 ]]
[[ "$(stat -c '%a' "$tmp/success/opendsc.events.jsonl")" == 600 ]]
[[ "$(stat -c '%a' "$tmp/success/opendsc.events.meta.json")" == 600 ]]
[[ "$(stat -c '%a' "$tmp/success/opendsc.raw.meta.json")" == 600 ]]
grep -q 'PRIVATE-HOST' "$tmp/success/opendsc.raw.jsonl"
if grep -q 'PRIVATE-' "$tmp/success/opendsc.events.jsonl"; then
    printf 'Private data escaped into sanitized events\n' >&2
    exit 1
fi
python3 - "$tmp/success/opendsc.events.jsonl" <<'PY'
import json
import sys
with open(sys.argv[1], encoding="utf-8") as file:
    event, failover, alarm, routing, mismatch, direction, duplicate, capx, watchdog, retry, dpr, invalid_dpr, shutdown = [json.loads(line) for line in file]
assert event["event"] == "diameter.peer.up"
assert event["peer"]["id"] == "external-mme"
assert event["msg"]["command_code"] == 316
assert failover["reason"] == {"category": "connection_failure"}
assert alarm["details"] == {"alarm_type": "peer_down", "alarm_object_kind": "peer",
                            "alarm_object_id": "external-hss", "alarm_replayed": False}
assert routing["details"] == {"route_tier": "direct", "priority": 10}
assert mismatch["reason"] == {"category": "identity_mismatch"}
assert direction["reason"] == {"category": "wrong_direction"}
assert duplicate["reason"] == {"category": "duplicate_connection"}
assert capx["peer"] == {"direction": "inbound"}
assert capx["reason"] == {"deadline_ms": 5000}
assert watchdog["state"] == {"from": "okay", "to": "suspect"}
assert retry["connection"] == {"timer_kind": "tc", "timing_kind": "exact",
                               "delay_min_ms": 30000, "delay_max_ms": 30000}
assert dpr["reason"] == {"disconnect_cause": 2}
assert "reason" not in invalid_dpr
assert shutdown == {"ts": "2026-01-01T00:00:42Z", "level": "info", "event": "node.shutdown_started"}
PY
python3 - "$tmp/success/opendsc.raw.meta.json" "$tmp/success/opendsc.raw.jsonl" \
    "$tmp/success/opendsc.events.jsonl" <<'PY'
import hashlib
import json
import sys
with open(sys.argv[1]) as file:
    metadata = json.load(file)
with open(sys.argv[2], "rb") as raw, open(sys.argv[3], "rb") as safe:
    assert metadata == {"start_utc": "2026-01-01T00:00:00Z",
                        "end_utc": "2026-01-01T00:01:00Z",
                        "raw_sha256": hashlib.sha256(raw.read()).hexdigest(),
                        "events_sha256": hashlib.sha256(safe.read()).hexdigest()}
PY
python3 - "$tmp/success/opendsc.events.meta.json" "$tmp/success/opendsc.events.jsonl" <<'PY'
import hashlib
import json
import sys
with open(sys.argv[1]) as file:
    metadata = json.load(file)
with open(sys.argv[2], "rb") as file:
    assert metadata == {"start_utc": "2026-01-01T00:00:00Z",
                        "end_utc": "2026-01-01T00:01:00Z",
                        "sha256": hashlib.sha256(file.read()).hexdigest()}
PY
if LOG_TEST_FAIL=1 bash scripts/interop/collect-logs.sh "$tmp/failure" "$start" "$end"; then
    printf 'Failed journal collection reported success\n' >&2
    exit 1
fi
[[ -s "$tmp/failure/opendsc.raw.jsonl" && -s "$tmp/failure/opendsc.events.jsonl" ]]
[[ ! -e "$tmp/failure/opendsc.events.meta.json" ]]
[[ ! -e "$tmp/failure/opendsc.raw.meta.json" ]]
if LOG_TEST_INVALID=1 bash scripts/interop/collect-logs.sh "$tmp/invalid" "$start" "$end"; then
    printf 'Malformed journal data was accepted\n' >&2
    exit 1
fi
if grep -q 'PRIVATE-' "$tmp/invalid/opendsc.events.jsonl"; then
    printf 'Malformed data escaped into sanitized events\n' >&2
    exit 1
fi
if bash scripts/interop/collect-logs.sh "$tmp/success" "$start" "$end" >/dev/null 2>&1; then
    printf 'Existing log evidence was overwritten\n' >&2
    exit 1
fi
LOG_TEST_SCHEMA=1 bash scripts/interop/collect-logs.sh "$tmp/schema" "$start" "$end"
python3 -B - "$tmp/schema" <<'PY'
import datetime
import hashlib
import pathlib
import sys
sys.path.insert(0, "scripts/interop")
import results
run = pathlib.Path(sys.argv[1])
digest = hashlib.sha256((run / "opendsc.events.jsonl").read_bytes()).hexdigest()
refs = [{"path": "opendsc.events.jsonl", "sha256": digest, "line": line} for line in (1, 2)]
results.validate_log_schema_window(str(run), refs, datetime.datetime(2026, 1, 1, 0, 0, 30),
                                   datetime.datetime(2026, 1, 1, 0, 0, 31))
PY
printf '%s\n' '{"ts":"2026-01-01T00:00:30Z","level":"info","event":"diameter.peer.up","peer":{"id":"external-mme","origin_host":"PRIVATE-HOST"},"msg":{"command_code":257,"private":"PRIVATE-AVP-SENTINEL"}}' \
    >"$tmp/file/opendsc.console.log"
bash scripts/interop/collect-logs.sh "$tmp/file" "$start" "$end" \
    --file "$tmp/file/opendsc.console.log"
cmp -s "$tmp/file/opendsc.console.log" "$tmp/file/opendsc.raw.jsonl"
if grep -q 'PRIVATE-' "$tmp/file/opendsc.events.jsonl"; then
    printf 'Private process log data escaped into sanitized events\n' >&2
    exit 1
fi
printf 'Interop log collection checks passed\n'

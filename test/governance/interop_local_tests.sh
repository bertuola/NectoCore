#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/opendsc-interop-local.XXXXXXXX")"
fixture="$tmp/repo"
cleanup() {
    rm -rf -- "$tmp"
}
trap cleanup EXIT

mkdir -p "$fixture/scripts/interop" "$fixture/interop-evidence" "$fixture/bin" "$fixture/src"
chmod 700 "$fixture/interop-evidence"
cp Makefile "$fixture/Makefile"
cp scripts/interop/common.sh scripts/interop/lab.sh scripts/interop/results.sh \
    scripts/interop/profile-lifecycle.sh \
    scripts/interop/results.py scripts/interop/oracles.py scripts/interop/verify_capture_ng.py \
    scripts/interop/sanitize-logs.py scripts/interop/log-schema.py \
    scripts/interop/sanitize-observation.py "$fixture/scripts/interop/"
cp .tool-versions "$fixture/.tool-versions"
if [[ -f apps/nf/opendsc/src/opendsc.app.src ]]; then
    cp apps/nf/opendsc/src/opendsc.app.src "$fixture/src/opendsc.app.src"
else
    cp src/opendsc.app.src "$fixture/src/opendsc.app.src"
fi
printf 'interop-evidence/\n' >"$fixture/.gitignore"
git -C "$fixture" init -q

cat >"$fixture/bin/ip" <<'EOF'
#!/usr/bin/env bash
case "$*" in
    '-o -4 address show dev lab0')
        printf '2: lab0    inet 192.0.2.10/24 scope global lab0\n'
        ;;
    '-o -4 route show table all default dev lab0') ;;
    '-o -4 route get '*)
        printf '%s dev lab0 src 192.0.2.10\n' "$5"
        ;;
    *) exit 1 ;;
esac
EOF
cat >"$fixture/bin/escript" <<'EOF'
#!/usr/bin/env bash
[[ "${OPENDSC_OTP_MODE:-}" == strict ]]
printf 'OpenDSC OTP 29.1.2 (strict; pin 29.1.2)\n'
EOF
cat >"$fixture/bin/rebar3" <<'EOF'
#!/usr/bin/env bash
case "$*" in
    --version)
        printf 'rebar 3.28.0 on Erlang/OTP 29\n'
        ;;
    compile) exit 0 ;;
    shell*)
        if [[ "${INTEROP_TEST_LOG_GATE_ONLY:-}" == true ]]; then
            while (($#)); do
                if [[ "$1" == --eval ]]; then
                    prelude="${2%%receive after infinity*}"
                    break
                fi
                shift
            done
            ERL_CRASH_DUMP=/dev/null erl -noshell -pa "$INTEROP_TEST_EBIN" -eval "
                ok = necto_core_log:configure(),
                $prelude
                lists:foreach(fun(Name) ->
                    true = logger:allow(necto_log_events_compat:level(Name, #{}), necto_core_log)
                end, [<<\"diameter.routing.selected\">>, <<\"diameter.routing.forwarded\">>]),
                halt().
            "
            exit $?
        fi
        printf '{"event":"diameter.peer.up"}\n{"event":"diameter.peer.up"}\n'
        printf '%s\n' "$$" >"$INTEROP_TEST_NODE_PID"
        exec sleep 30
        ;;
    *) exit 1 ;;
esac
EOF
cat >"$fixture/bin/tcpdump" <<'EOF'
#!/usr/bin/env bash
[[ "$*" == --version ]]
printf 'tcpdump version 4.99.5\n'
EOF
chmod 700 "$fixture/bin/"*
export INTEROP_TEST_EBIN="$root/_build/default/lib/opendsc/ebin"
node_evaluation="$(sed -n "s/.*--eval '\\(.*\\)'/\\1/p" "$fixture/scripts/interop/lab.sh")"
[[ -n "$node_evaluation" ]]
INTEROP_TEST_LOG_GATE_ONLY=true "$fixture/bin/rebar3" shell --eval "$node_evaluation"
git -C "$fixture" add .gitignore .tool-versions Makefile bin scripts/interop src/opendsc.app.src
git -C "$fixture" -c user.name="Interop fixture" -c user.email="interop-fixture@example.invalid" \
    commit -q -m "Create local lab fixture"

cat >"$fixture/interop-evidence/preflight.env" <<EOF
LAB_PROFILE=local
TEST_DATA=synthetic
LAB_AUTHORIZATION=not-confirmed
VENDOR_HOOK=$tmp/vendor-hook
EOF
chmod 600 "$fixture/interop-evidence/preflight.env"
cat >"$tmp/vendor-hook" <<EOF
#!/usr/bin/env bash
printf 'called\n' >"$tmp/hook-called"
EOF
chmod 700 "$tmp/vendor-hook"

expected="$(printf 'bash scripts/interop/lab.sh local')"
actual="$(make -C "$fixture" --no-print-directory -n interop)"
[[ "$actual" == "$expected" ]] || {
    printf 'make interop does not invoke the local lab entry point\n' >&2
    exit 1
}

if INTEROP_ENV="$fixture/interop-evidence/preflight.env" \
    make -C "$fixture" --no-print-directory interop >"$tmp/output" 2>&1; then
    printf 'Local orchestration accepted unconfirmed vendor authorization\n' >&2
    exit 1
fi
[[ ! -e "$tmp/hook-called" ]] || {
    printf 'Vendor hook ran before preflight completed\n' >&2
    exit 1
}
if grep -E 'passed|complete|not-confirmed' "$tmp/output" >/dev/null; then
    printf 'Blocked local preflight produced success-shaped or private output\n' >&2
    exit 1
fi
if find "$fixture/interop-evidence" -mindepth 1 -maxdepth 1 -type d -print -quit |
    grep -q .; then
    printf 'Blocked preflight created a run directory\n' >&2
    exit 1
fi

cat >"$fixture/interop-evidence/valid.env" <<EOF
LAB_PROFILE=local
VENDOR_PROFILE=container
LAB_CIDR=192.0.2.0/24
TEST_DATA=synthetic
LAB_AUTHORIZATION=operator-confirmed
TRANSPORT=tcp
DSC_HOST=dra.example.net
DSC_REALM=example.net
DSC_ADDR=192.0.2.10
DSC_PORT=3868
DSC_IFACE=lab0
MME_HOST=mme.example.net
MME_REALM=example.net
MME_ADDR=192.0.2.20
MME_VENDOR=ExampleVendor
MME_PRODUCT=ExampleMME
MME_PRODUCT_BUILD=build-1
MME_DIAMETER_STACK_VERSION=2.0
MME_OBSERVED_ORIGIN_HOST=mme.example.net
MME_OBSERVED_ORIGIN_REALM=example.net
MME_CER_VENDOR_IDS=10415
MME_CER_AUTH_APPLICATION_IDS=16777251
MME_CER_ACCOUNTING_APPLICATION_IDS=none
MME_CER_VENDOR_SPECIFIC_APPLICATION_IDS=none
MME_CEA_VENDOR_IDS=10415
MME_CEA_AUTH_APPLICATION_IDS=16777251
MME_CEA_ACCOUNTING_APPLICATION_IDS=none
MME_CEA_VENDOR_SPECIFIC_APPLICATION_IDS=none
MME_REMOTE_PORT=3901
HSS_HOST=hss.example.net
HSS_REALM=example.net
HSS_ADDR=192.0.2.30
HSS_VENDOR=ExampleVendor
HSS_PRODUCT=ExampleHSS
HSS_PRODUCT_BUILD=build-1
HSS_DIAMETER_STACK_VERSION=2.0
HSS_OBSERVED_ORIGIN_HOST=hss.example.net
HSS_OBSERVED_ORIGIN_REALM=example.net
HSS_CER_VENDOR_IDS=10415
HSS_CER_AUTH_APPLICATION_IDS=16777251
HSS_CER_ACCOUNTING_APPLICATION_IDS=none
HSS_CER_VENDOR_SPECIFIC_APPLICATION_IDS=none
HSS_CEA_VENDOR_IDS=10415
HSS_CEA_AUTH_APPLICATION_IDS=16777251
HSS_CEA_ACCOUNTING_APPLICATION_IDS=none
HSS_CEA_VENDOR_SPECIFIC_APPLICATION_IDS=none
HSS_PORT=3869
HSS_REMOTE_PORT=3902
HSS_ALT_HOST=hss-alt.example.net
HSS_ALT_REALM=example.net
HSS_ALT_ADDR=192.0.2.31
HSS_ALT_VENDOR=ExampleVendor
HSS_ALT_PRODUCT=ExampleHSS
HSS_ALT_PRODUCT_BUILD=build-1
HSS_ALT_DIAMETER_STACK_VERSION=2.0
HSS_ALT_OBSERVED_ORIGIN_HOST=hss-alt.example.net
HSS_ALT_OBSERVED_ORIGIN_REALM=example.net
HSS_ALT_CER_VENDOR_IDS=10415
HSS_ALT_CER_AUTH_APPLICATION_IDS=16777251
HSS_ALT_CER_ACCOUNTING_APPLICATION_IDS=none
HSS_ALT_CER_VENDOR_SPECIFIC_APPLICATION_IDS=none
HSS_ALT_CEA_VENDOR_IDS=10415
HSS_ALT_CEA_AUTH_APPLICATION_IDS=16777251
HSS_ALT_CEA_ACCOUNTING_APPLICATION_IDS=none
HSS_ALT_CEA_VENDOR_SPECIFIC_APPLICATION_IDS=none
HSS_ALT_PORT=3870
HSS_ALT_REMOTE_PORT=3903
CLIENT_PORT=2001
TC_MS=10000
TW_MS=30000
VENDOR_LICENSE_REF=fixture-license-reference
READINESS_TIMEOUT=1
CASE_TIMEOUT=1
CLEANUP_TIMEOUT=1
VENDOR_HOOK=$tmp/vendor-hook
EOF
chmod 600 "$fixture/interop-evidence/valid.env"
if PATH="$fixture/bin:$PATH" INTEROP_ENV="$fixture/interop-evidence/valid.env" \
    make -C "$fixture" --no-print-directory interop >"$tmp/blocked-output" 2>&1; then
    printf 'Missing scenario driver produced a successful lab result\n' >&2
    exit 1
fi
if grep -q 'Result update failed' "$tmp/blocked-output"; then
    cat "$tmp/blocked-output" >&2
fi
[[ ! -e "$tmp/hook-called" ]] || {
    printf 'Vendor hook ran despite the missing scenario driver\n' >&2
    exit 1
}
run_dir="$(find "$fixture/interop-evidence" -mindepth 1 -maxdepth 1 -type d \
    -name 'F7-*' -print -quit)"
[[ -n "$run_dir" && -f "$run_dir/result.json" ]] || {
    printf 'Blocked execution did not preserve a run manifest\n' >&2
    cat "$tmp/blocked-output" >&2
    exit 1
}
[[ -f "$run_dir/report-review.md" ]] || {
    printf 'Blocked execution did not prepare a report review\n' >&2
    exit 1
}
grep -q '<!-- opendsc-interop-record-v1 -->' "$run_dir/report-review.md"
[[ "$(stat -c '%a' "$run_dir/report-review.md")" == 600 ]]
python3 -B - "$run_dir/result.json" "$run_dir/report-review.md" <<'PY'
import hashlib
import json
import os
import re
import sys
with open(sys.argv[1], encoding="utf-8") as file:
    result = json.load(file)
with open(sys.argv[2], encoding="utf-8") as file:
    review = file.read()
match = re.search(
    r"(?ms)^<!-- opendsc-interop-record-v1 -->\n"
    r"<!-- example: illustrative; reason: sanitized run record -->\n"
    r"```json\n(.*?)\n```\n<!-- /opendsc-interop-record-v1 -->$",
    review,
)
assert match
record = json.loads(match.group(1))
assert record["run"] == {key: result[key] for key in (
    "run_id", "feature", "started_at_utc", "tier", "transport", "opendsc_version",
    "commit", "worktree_state", "otp_version", "rebar3_version", "tools", "peers", "timers",
)}
private_ref = result["peer_observations_ref"]
private_path = os.path.join(os.path.dirname(sys.argv[1]), private_ref["path"])
with open(private_path, encoding="utf-8") as file:
    private_observations = file.read()
assert hashlib.sha256(private_observations.encode()).hexdigest() == private_ref["sha256"]
assert "mme.example.net" in private_observations and "192.0.2.20" in private_observations
assert "mme.example.net" not in json.dumps(result) and "192.0.2.20" not in json.dumps(result)
assert "mme.example.net" not in review and "192.0.2.20" not in review
assert private_ref["path"] == ".peer-observations.json"
assert os.stat(private_path).st_mode & 0o777 == 0o600
assert record["scenarios"] == [
    {key: case[key] for key in case if key != "configuration_ref"}
    for case in result["scenarios"]
]
assert "mme.example.net" not in review and "192.0.2.20" not in review
assert all("configuration_ref" not in case for case in record["scenarios"])
assert result["overall_status"] == "blocked", result["overall_status"]
assert result["terminal_reason"] == "scenario_blocked", result["terminal_reason"]
assert result["scenarios"]
assert len(result["scenarios"]) == 33
assert all(case["status"] == "not_run" and case["block_reason"] == "not_reached"
           for case in result["scenarios"])
assert len(result["scenarios"]) == len({case["case_id"] for case in result["scenarios"]})
PY

mkdir -p "$fixture/apps/nf/opendsc/src"
cp "$fixture/src/opendsc.app.src" "$fixture/apps/nf/opendsc/src/opendsc.app.src"
rm -- "$fixture/src/opendsc.app.src"
if PATH="$fixture/bin:$PATH" INTEROP_ENV="$fixture/interop-evidence/valid.env" \
    make -C "$fixture" --no-print-directory interop >"$tmp/second-output" 2>&1; then
    printf 'A second blocked local run reported success\n' >&2
    exit 1
fi
python3 -B - "$fixture/interop-evidence" <<'PY'
import json
import os
import sys

root = sys.argv[1]
runs = sorted(name for name in os.listdir(root) if name.startswith("F7-"))
assert len(runs) == 2
records = []
for run_id in runs:
    with open(os.path.join(root, run_id, "result.json"), encoding="utf-8") as file:
        records.append(json.load(file))
assert len({record["run_id"] for record in records}) == 2
assert all(record["overall_status"] == "blocked" for record in records)
PY

cp scripts/interop/scenarios.sh scripts/interop/render-config.sh \
    "$fixture/scripts/interop/"
cat >"$fixture/scripts/interop/capture-session.py" <<'PY'
#!/usr/bin/env python3
import json
import os
import signal
import sys
import time

signal.signal(signal.SIGINT, lambda signum, frame: sys.exit(0))
run_dir, capture_id = sys.argv[1:3]
with open(os.environ["INTEROP_TEST_CAPTURE_PID"], "w", encoding="ascii") as marker:
    marker.write(str(os.getpid()))
if os.environ.get("INTEROP_TEST_CAPTURE_READY") == "1":
    with open(os.path.join(run_dir, "." + capture_id + ".ready"), "w", encoding="ascii"):
        pass
    with open(os.path.join(run_dir, "." + capture_id + ".meta.json"), "w", encoding="utf-8") as metadata:
        json.dump({"path": capture_id + ".pcapng"}, metadata)
while True:
    time.sleep(1)
PY
chmod 700 "$fixture/scripts/interop/capture-session.py"
capture_pid_file="$tmp/capture-session.pid"
if PATH="$fixture/bin:$PATH" \
    INTEROP_ENV="$fixture/interop-evidence/valid.env" \
    INTEROP_TEST_CAPTURE_PID="$capture_pid_file" \
    make -C "$fixture" --no-print-directory interop >"$tmp/capture-failure-output" 2>&1; then
    printf 'Capture readiness failure produced a successful lab result\n' >&2
    exit 1
fi
[[ -s "$capture_pid_file" ]] || {
    printf 'Lifecycle did not start the capture fixture\n' >&2
    cat "$tmp/capture-failure-output" >&2
    exit 1
}
capture_pid="$(cat "$capture_pid_file")"
if kill -0 "$capture_pid" 2>/dev/null; then
    printf 'Capture readiness failure left the owned process running\n' >&2
    exit 1
fi
capture_run="$(sed -nE 's/^Sanitized report review: (.+)\/report-review\.md$/\1/p' \
    "$tmp/capture-failure-output" | tail -n 1)"
[[ -n "$capture_run" && -f "$capture_run/result.json" ]] || {
    printf 'Capture readiness failure did not preserve its run record\n' >&2
    cat "$tmp/capture-failure-output" >&2
    exit 1
}
python3 -B - "$capture_run/result.json" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as stream:
    result = json.load(stream)
assert result["overall_status"] == "failed"
assert result["terminal_reason"] == "cleanup_failed"
assert any(case["case_id"] == "I-F7-99" and case["status"] == "failed"
           for case in result["scenarios"])
PY

cat >"$fixture/scripts/interop/collect-logs.sh" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod 700 "$fixture/scripts/interop/collect-logs.sh"
cat >"$tmp/lifecycle-hook" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$1" >>"$tmp/lifecycle-hook-calls"
[[ "\$1" != up ]]
EOF
chmod 700 "$tmp/lifecycle-hook"
sed "s#^VENDOR_HOOK=.*#VENDOR_HOOK=$tmp/lifecycle-hook#" \
    "$fixture/interop-evidence/valid.env" >"$fixture/interop-evidence/lifecycle.env"
chmod 600 "$fixture/interop-evidence/lifecycle.env"
node_pid_file="$tmp/node.pid"
capture_pid_file="$tmp/ready-capture.pid"
if PATH="$fixture/bin:$PATH" \
    INTEROP_ENV="$fixture/interop-evidence/lifecycle.env" \
    INTEROP_TEST_CAPTURE_PID="$capture_pid_file" \
    INTEROP_TEST_CAPTURE_READY=1 \
    INTEROP_TEST_NODE_PID="$node_pid_file" \
    make -C "$fixture" --no-print-directory interop >"$tmp/vendor-readiness-output" 2>&1; then
    printf 'Vendor readiness failure produced a successful lab result\n' >&2
    exit 1
fi
for pid_file in "$node_pid_file" "$capture_pid_file"; do
    [[ -s "$pid_file" ]] || {
        printf 'Lifecycle did not start expected owned process %s\n' "$pid_file" >&2
        cat "$tmp/vendor-readiness-output" >&2
        exit 1
    }
    if kill -0 "$(cat "$pid_file")" 2>/dev/null; then
        printf 'Vendor readiness failure left an owned process running\n' >&2
        exit 1
    fi
done
[[ "$(paste -sd, "$tmp/lifecycle-hook-calls")" == up,down ]] || {
    printf 'Vendor lifecycle did not execute bounded startup and cleanup hooks\n' >&2
    exit 1
}
lifecycle_run="$(sed -nE 's/^Sanitized report review: (.+)\/report-review\.md$/\1/p' \
    "$tmp/vendor-readiness-output" | tail -n 1)"
python3 -B - "$lifecycle_run/result.json" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as stream:
    result = json.load(stream)
assert result["overall_status"] == "blocked"
assert result["terminal_reason"] == "scenario_blocked"
assert result["scenarios"][0]["block_reason"] == "vendor_unavailable"
PY

COMMON_PATH="$fixture/scripts/interop/common.sh" TEST_TMP="$tmp" bash -s <<'BASH'
set -euo pipefail
source "$COMMON_PATH"
umask 077
readiness="$TEST_TMP/readiness.jsonl"
printf '{"event":"diameter.peer.up"}\n' >"$readiness"
chmod 600 "$readiness"
interop_wait_for_log_event "$readiness" diameter.peer.up 1 1
touch "$TEST_TMP/ready"
chmod 600 "$TEST_TMP/ready"
interop_wait_for_file "$TEST_TMP/ready" 1
if interop_wait_for_log_event "$readiness" diameter.peer.down 1 1 2>/dev/null; then
    printf 'Local readiness accepted a missing event\n' >&2
    exit 1
fi
interop_trigger_case local "$TEST_TMP/vendor-hook" I-F1-01 2
for profile in local ci; do
    if interop_trigger_case "$profile" '' I-F1-01 1 </dev/null >/dev/null 2>&1; then
        printf 'Noninteractive manual trigger was accepted\n' >&2
        exit 1
    fi
done
owned_pid=
other_pid=
interrupt_pid=
cleanup_helpers() {
    for pid in "$owned_pid" "$other_pid" "$interrupt_pid"; do
        if [[ -n "$pid" ]]; then
            kill "$pid" 2>/dev/null || true
            wait "$pid" 2>/dev/null || true
        fi
    done
}
trap cleanup_helpers EXIT
sleep 30 &
owned_pid=$!
sleep 30 &
other_pid=$!
interop_register_process "$owned_pid"
python3 -c 'import signal,sys; signal.signal(signal.SIGINT, signal.SIG_DFL); signal.pthread_sigmask(signal.SIG_BLOCK,{signal.SIGINT}); signal.sigwait({signal.SIGINT}); sys.exit(0)' &
interrupt_pid=$!
interop_register_process "$interrupt_pid"
if interop_stop_process "$other_pid" 2>/dev/null; then
    printf 'Local cleanup accepted an unowned process\n' >&2
    exit 1
fi
interop_interrupt_process "$interrupt_pid" 2
if kill -0 "$interrupt_pid" 2>/dev/null; then
    printf 'Interrupt helper left an owned process running\n' >&2
    exit 1
fi
interop_cleanup_processes
if kill -0 "$owned_pid" 2>/dev/null; then
    printf 'Local cleanup left an owned process running\n' >&2
    exit 1
fi
kill -0 "$other_pid" 2>/dev/null || {
    printf 'Local cleanup stopped an unowned process\n' >&2
    exit 1
}
BASH

PROFILE_LIFECYCLE_PATH="$fixture/scripts/interop/profile-lifecycle.sh" \
PROFILE_TEST_DIR="$tmp/profile-lifecycle" bash -s <<'BASH'
set -euo pipefail
source "$PROFILE_LIFECYCLE_PATH"
umask 077
mkdir -m 700 "$PROFILE_TEST_DIR"
run_dir="$PROFILE_TEST_DIR"
printf '{"event":"node.ready"}\n{"event":"diameter.peer.up"}\n' \
    >"$run_dir/opendsc.console.log"
chmod 600 "$run_dir/opendsc.console.log"
calls="$PROFILE_TEST_DIR/calls"
active_peer_profile=inbound
VENDOR_HOOK=fixture-hook
CASE_TIMEOUT=5
READINESS_TIMEOUT=5
run_id=F7-fixture
node_pid=123
TEST_NODE_EVENT=diameter.peer.up
interop_call_hook() {
    printf 'configure:%s:%s\n' "$4" "$5" >>"$calls"
}
interop_scenario_ensure_profile() {
    printf 'ensure:%s\n' "$1" >>"$calls"
}
interop_stop_process() {
    printf 'stop:%s\n' "$1" >>"$calls"
}
interop_start_node() {
    printf 'start:%s\n' "$1" >>"$calls"
    printf '{"event":"node.ready"}\n' >>"$run_dir/opendsc.console.log"
    if [[ "$TEST_NODE_EVENT" == I-F1-19 ]]; then
        printf '{"event":"diameter.peer.up"}\n{"event":"diameter.peer.up"}\n' \
            >>"$run_dir/opendsc.console.log"
    else
        printf '{"event":"%s"}\n' "$TEST_NODE_EVENT" >>"$run_dir/opendsc.console.log"
    fi
}
interop_wait_for_log_event() {
    printf 'wait:%s:%s\n' "$2" "$3" >>"$calls"
}
interop_switch_peer_profile I-F1-08 mme-outbound
[[ "$active_peer_profile" == mme-outbound ]]
TEST_NODE_EVENT=diameter.peer.connect_failed
interop_switch_peer_profile I-F1-21 mme-outbound
[[ "$active_peer_profile" == mme-outbound ]]
TEST_NODE_EVENT=I-F1-19
interop_switch_peer_profile I-F1-19 inbound-reset
[[ "$active_peer_profile" == inbound ]]
python3 -B - "$calls" <<'PY'
import sys
with open(sys.argv[1], encoding="utf-8") as stream:
    calls = stream.read().splitlines()
assert calls == [
    "configure:I-F1-08:mme-outbound",
    "ensure:mme-outbound",
    "stop:123",
    "start:mme-outbound",
    "wait:node.ready:2",
    "wait:diameter.peer.up:2",
    "configure:I-F1-21:mme-outbound",
    "ensure:mme-outbound",
    "stop:123",
    "start:mme-outbound",
    "wait:node.ready:3",
    "wait:diameter.peer.connect_failed:1",
    "configure:I-F1-19:inbound",
    "stop:123",
    "start:inbound",
    "wait:node.ready:4",
    "wait:diameter.peer.up:4",
]
PY
BASH

printf 'Interop local entry-point checks passed\n'

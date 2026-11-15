#!/usr/bin/env bash
set -euo pipefail
umask 077

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

INTEROP_SCENARIO_IDS=()
INTEROP_SCENARIO_STARTS=()
INTEROP_SCENARIO_ENDS=()
INTEROP_SCENARIO_OBSERVATIONS=()
INTEROP_SCENARIO_CAPTURE_IDS=()
INTEROP_SCENARIO_OBSERVATION=

interop_scenario_supported() {
    case "$1" in
        I-F1-01 | I-F1-02 | I-F1-03 | I-F1-05 | I-F1-06 | I-F1-07 | I-F1-09 | \
            I-F1-04 | I-F1-08 | I-F1-10 | I-F1-11 | I-F1-12 | I-F1-13 | I-F1-14 | I-F1-15 | \
            I-F1-16 | I-F1-17 | I-F1-18 | I-F1-19 | I-F1-21 | I-F1-22 | \
                I-F1-20 | \
            I-F3-01 | I-F3-02 | I-F4-01 | I-F5-01 | I-F6-01 | I-F6-02 | \
            I-F6-03 | I-F6-04 | I-F6-05 | I-F6-06) return 0 ;;
        I-E2E-01) return 0 ;;
        *) return 1 ;;
    esac
}

interop_scenario_peer_profile() {
    case "$1" in
        I-F1-04) printf 'mme-outbound-host-mismatch\n' ;;
        I-F1-08 | I-F1-11 | I-F1-12 | I-F1-21 | I-F1-22) printf 'mme-outbound\n' ;;
        I-F1-20) printf 'mme-outbound-realm-mismatch\n' ;;
        I-F1-16 | I-F1-17 | I-F1-18) printf 'hss-outbound\n' ;;
        I-F1-19) printf 'inbound-reset\n' ;;
        *) printf 'inbound\n' ;;
    esac
}

interop_scenario_ensure_profile() {
    local peer_profile
    peer_profile="$1"
    case "$peer_profile" in
        inbound | inbound-reset) return 0 ;;
        mme-outbound | hss-outbound | mme-outbound-host-mismatch | \
            mme-outbound-realm-mismatch) ;;
        *) return 1 ;;
    esac
    if [[ -f "$run_dir/peers-$peer_profile.json" &&
        ! -L "$run_dir/peers-$peer_profile.json" &&
        -f "$run_dir/sys-$peer_profile.config" &&
        ! -L "$run_dir/sys-$peer_profile.config" &&
        -d "$run_dir/state-$peer_profile" &&
        ! -L "$run_dir/state-$peer_profile" &&
        "$(stat -c '%u' "$run_dir/peers-$peer_profile.json")" == "$(id -u)" &&
        "$(stat -c '%a' "$run_dir/peers-$peer_profile.json")" == 600 &&
        "$(stat -c '%u' "$run_dir/sys-$peer_profile.config")" == "$(id -u)" &&
        "$(stat -c '%a' "$run_dir/sys-$peer_profile.config")" == 600 &&
        "$(stat -c '%u' "$run_dir/state-$peer_profile")" == "$(id -u)" &&
        "$(stat -c '%a' "$run_dir/state-$peer_profile")" == 700 ]]; then
        return 0
    fi
    bash "$INTEROP_DIR/render-config.sh" "$run_dir" "$peer_profile"
}

interop_scenario_record() {
    python3 -B - "$1" "$2" "$3" <<'PY' | bash "$INTEROP_DIR/results.sh" record "$4"
import json
import sys

case_id, status, reason = sys.argv[1:4]
print(json.dumps({"case_id": case_id, "status": status, "reason": reason}))
PY
}

interop_scenario_snapshot() {
    local case_id peer_profile
    case_id="$1"
    peer_profile="$2"
    [[ "$peer_profile" == inbound-reset ]] && peer_profile=inbound
    printf '{"case_id":"%s","profile":"%s"}\n' "$case_id" "$peer_profile" |
        bash "$INTEROP_DIR/results.sh" snapshot "$3"
}

interop_scenario_start_capture() {
    local case_id capture_id observation peer_profile port
    local -a status=() capture_ports=()
    case_id="$1"
    capture_id="$2"
    peer_profile="$3"
    capture_ports=("$DSC_PORT" "$HSS_PORT" "$HSS_ALT_PORT")
    for port in "${MME_REMOTE_PORT:-}" "${HSS_REMOTE_PORT:-}" "${HSS_ALT_REMOTE_PORT:-}"; do
        [[ -n "$port" ]] && capture_ports+=("$port")
    done
    python3 -B "$INTEROP_DIR/capture-session.py" "$run_dir" "$capture_id" "$DSC_IFACE" \
        "$DSC_ADDR" "$TRANSPORT" "${capture_ports[@]}" "$CASE_TIMEOUT" \
        >"$run_dir/$capture_id-init.log" 2>&1 &
    capture_pid=$!
    interop_register_process "$capture_pid"
    if ! interop_wait_for_file "$run_dir/.$capture_id.ready" "$READINESS_TIMEOUT"; then
        if interop_interrupt_process "$capture_pid" "$CLEANUP_TIMEOUT"; then
            capture_pid=
        else
            return 5
        fi
        return 1
    fi
    if declare -F interop_switch_peer_profile >/dev/null; then
        if ! interop_switch_peer_profile "$case_id" "$peer_profile"; then
            if interop_interrupt_process "$capture_pid" "$CLEANUP_TIMEOUT"; then
                capture_pid=
            else
                return 5
            fi
            return 4
        fi
    elif [[ "$peer_profile" != inbound ]]; then
        if interop_interrupt_process "$capture_pid" "$CLEANUP_TIMEOUT"; then
            capture_pid=
        else
            return 5
        fi
        return 4
    fi
    set +e
    INTEROP_RUN_ID="$run_id" INTEROP_RUN_DIR="$run_dir" \
        interop_trigger_case "$profile" "$VENDOR_HOOK" "$case_id" "$CASE_TIMEOUT" \
        2>/dev/null |
        python3 -B "$INTEROP_DIR/sanitize-observation.py" "$case_id" \
            >"$run_dir/.$case_id.observation.json"
    status=("${PIPESTATUS[@]}")
    set -e
    observation=
    if ((status[0] == 0 && status[1] == 0)); then
        observation="$(cat "$run_dir/.$case_id.observation.json")"
    fi
    rm -f -- "$run_dir/.$case_id.observation.json"
    if ! interop_interrupt_process "$capture_pid" "$CLEANUP_TIMEOUT"; then
        return 5
    fi
    capture_pid=
    if ((${#status[@]} != 2)) || ((status[0] != 0)); then
        return 2
    fi
    if ((status[1] != 0)) || [[ -z "$observation" ]]; then
        return 3
    fi
    INTEROP_SCENARIO_OBSERVATION="$observation"
    return 0
}

interop_scenario_attach_capture() {
    local case_id capture_id capture_record
    case_id="$1"
    capture_id="$2"
    capture_record="$(python3 -B - "$run_dir" "$case_id" "$capture_id" "$TRANSPORT" <<'PY'
import hashlib
import json
import os
import stat
import sys

run, case_id, artifact, transport = sys.argv[1:]
fd = os.open(os.path.join(run, "." + artifact + ".meta.json"), os.O_RDONLY | os.O_NOFOLLOW)
with os.fdopen(fd, "rb") as stream:
    info = os.fstat(stream.fileno())
    if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or
            info.st_mode & 0o777 != 0o600 or info.st_nlink != 1):
        raise ValueError("capture metadata must be owner-only")
    metadata = json.load(stream)
capture_path = artifact + ".pcapng"
fd = os.open(os.path.join(run, capture_path), os.O_RDONLY | os.O_NOFOLLOW)
with os.fdopen(fd, "rb") as stream:
    digest = hashlib.file_digest(stream, "sha256").hexdigest()
if (metadata.get("path") != capture_path or metadata.get("sha256") != digest or
        metadata.get("transport") != transport or metadata.get("kernel_drops") != 0):
    raise ValueError("capture metadata does not match the sealed artifact")
print(json.dumps({
    "case_id": case_id, "artifact_id": artifact, "path": capture_path,
    "sha256": digest, "transport": transport,
    "captured_at_utc": metadata["start_utc"],
}))
PY
)"
    printf '%s\n' "$capture_record" | bash "$INTEROP_DIR/results.sh" capture "$run_dir"
}

interop_scenarios_run() {
    local profile run_dir run_id case_id capture_id case_index result peer_profile
    local hook_status
    local -a case_ids=()
    profile="$1"
    run_dir="$2"
    run_id="$(basename "$run_dir")"
    VENDOR_HOOK=
    interop_read_config "$ENV_FILE"
    mapfile -t case_ids < <(python3 -B - "$run_dir/result.json" <<'PY'
import json
import sys
with open(sys.argv[1], encoding="utf-8") as stream:
    for case in json.load(stream)["scenarios"]:
        print(case["case_id"])
PY
)
    case_index=0
    for case_id in "${case_ids[@]}"; do
        if ! interop_scenario_supported "$case_id"; then
            interop_scenario_record "$case_id" blocked scenario_blocked "$run_dir"
            continue
        fi
        peer_profile="$(interop_scenario_peer_profile "$case_id")"
        if ! interop_scenario_ensure_profile "$peer_profile"; then
            interop_scenario_record "$case_id" blocked scenario_blocked "$run_dir"
            continue
        fi
        interop_scenario_record "$case_id" blocked scenario_blocked "$run_dir"
        interop_scenario_snapshot "$case_id" "$peer_profile" "$run_dir"
        if [[ -z "$VENDOR_HOOK" ]]; then
            interop_scenario_record "$case_id" blocked vendor_unavailable "$run_dir"
            continue
        fi
        if [[ "$case_id" == I-F1-01 ]]; then
            capture_id=capture-99
            result=0
        else
            case_index=$((case_index + 1))
            printf -v capture_id 'capture-%02d' "$case_index"
            if interop_scenario_start_capture "$case_id" "$capture_id" "$peer_profile"; then
                result=0
            else
                result=$?
            fi
        fi
        if ((result != 0)); then
            if [[ -f "$run_dir/.$capture_id.meta.json" ]]; then
                interop_scenario_attach_capture "$case_id" "$capture_id" || true
            fi
            if ((result == 5)); then
                interop_scenario_record "$case_id" failed cleanup_failed "$run_dir"
                return 1
            elif ((result == 1)); then
                interop_scenario_record "$case_id" blocked capture_unavailable "$run_dir"
            elif ((result == 2)); then
                interop_scenario_record "$case_id" blocked vendor_unavailable "$run_dir"
            elif ((result == 4)); then
                interop_scenario_record "$case_id" blocked scenario_blocked "$run_dir"
            else
                interop_scenario_record "$case_id" failed evidence_invalid "$run_dir"
            fi
            continue
        fi
        if ! interop_scenario_attach_capture "$case_id" "$capture_id"; then
            interop_scenario_record "$case_id" failed evidence_invalid "$run_dir"
            continue
        fi
        if [[ "$case_id" == I-F1-01 ]]; then
            set +e
            INTEROP_RUN_ID="$run_id" INTEROP_RUN_DIR="$run_dir" \
                interop_trigger_case "$profile" "$VENDOR_HOOK" "$case_id" "$CASE_TIMEOUT" \
                2>/dev/null |
                python3 -B "$INTEROP_DIR/sanitize-observation.py" "$case_id" \
                    >"$run_dir/.I-F1-01.observation.json"
            hook_status=("${PIPESTATUS[@]}")
            set -e
            if ((hook_status[0] != 0)); then
                rm -f -- "$run_dir/.I-F1-01.observation.json"
                interop_scenario_record "$case_id" blocked vendor_unavailable "$run_dir"
                continue
            elif ((hook_status[1] != 0)); then
                rm -f -- "$run_dir/.I-F1-01.observation.json"
                interop_scenario_record "$case_id" failed evidence_invalid "$run_dir"
                continue
            fi
            INTEROP_SCENARIO_OBSERVATION="$(cat "$run_dir/.I-F1-01.observation.json")"
            rm -f -- "$run_dir/.I-F1-01.observation.json"
        fi
        INTEROP_SCENARIO_OBSERVATIONS+=("$INTEROP_SCENARIO_OBSERVATION")
        INTEROP_SCENARIO_IDS+=("$case_id")
        INTEROP_SCENARIO_CAPTURE_IDS+=("$capture_id")
        result="$(python3 -B - "$run_dir/.$capture_id.meta.json" <<'PY'
import json
import sys
with open(sys.argv[1], encoding="utf-8") as stream:
    metadata = json.load(stream)
print(metadata["start_utc"] + "\n" + metadata["end_utc"])
PY
)"
        INTEROP_SCENARIO_STARTS+=("${result%%$'\n'*}")
        INTEROP_SCENARIO_ENDS+=("${result#*$'\n'}")
    done
}

interop_scenarios_finalize() {
    local run_dir case_id index references observation
    run_dir="$1"
    if ((${#INTEROP_SCENARIO_IDS[@]} != ${#INTEROP_SCENARIO_OBSERVATIONS[@]} ||
         ${#INTEROP_SCENARIO_IDS[@]} != ${#INTEROP_SCENARIO_CAPTURE_IDS[@]} ||
         ${#INTEROP_SCENARIO_IDS[@]} != ${#INTEROP_SCENARIO_STARTS[@]} ||
         ${#INTEROP_SCENARIO_IDS[@]} != ${#INTEROP_SCENARIO_ENDS[@]})); then
        printf 'Scenario observation state is incomplete\n' >&2
        return 1
    fi
    for ((index = 0; index < ${#INTEROP_SCENARIO_IDS[@]}; index++)); do
        case_id="${INTEROP_SCENARIO_IDS[index]}"
        if ! references="$(python3 -B - "$run_dir" "$case_id" "${INTEROP_SCENARIO_STARTS[index]}" \
            "${INTEROP_SCENARIO_ENDS[index]}" <<'PY'
import datetime
import hashlib
import json
import os
import stat
import sys

run, case_id, start_text, end_text = sys.argv[1:]
event_names = {
    "I-F1-01": {"diameter.peer.up"},
    "I-F1-02": {"diameter.peer.up", "diameter.peer.watchdog"},
    "I-F1-03": {"diameter.peer.dpr_received", "diameter.peer.down"},
    "I-F1-04": {
        "diameter.peer.admission_rejected", "diameter.peer.reconnect_scheduled",
    },
    "I-F1-05": {"diameter.peer.admission_rejected"},
    "I-F1-06": {"diameter.peer.admission_rejected"},
    "I-F1-07": {"diameter.peer.admission_rejected"},
    "I-F1-08": {"diameter.peer.admission_rejected"},
    "I-F1-09": {
        "diameter.peer.up", "diameter.peer.watchdog", "diameter.peer.admission_rejected",
    },
    "I-F1-10": {"diameter.peer.capx_timeout"},
    "I-F1-11": {"diameter.peer.capx_timeout", "diameter.peer.reconnect_scheduled"},
    "I-F1-12": {
        "diameter.peer.watchdog", "diameter.peer.reconnect_scheduled", "diameter.peer.down",
    },
    "I-F1-13": {"diameter.peer.dpr_received", "diameter.peer.down"},
    "I-F1-14": {"diameter.peer.dpr_received", "diameter.peer.down"},
    "I-F1-15": {"diameter.peer.dpr_received", "diameter.peer.down"},
    "I-F1-16": {
        "diameter.peer.dpr_received", "diameter.peer.reconnect_scheduled", "diameter.peer.down",
    },
    "I-F1-17": {
        "diameter.peer.dpr_received", "diameter.peer.reconnect_scheduled", "diameter.peer.down",
    },
    "I-F1-18": {
        "diameter.peer.dpr_received", "diameter.peer.reconnect_scheduled", "diameter.peer.down",
    },
    "I-F1-19": {
        "node.shutdown_started", "diameter.peer.dpr_sent", "diameter.peer.dpa_timeout",
        "diameter.peer.down",
    },
    "I-F1-20": {
        "diameter.peer.admission_rejected", "diameter.peer.reconnect_scheduled",
    },
    "I-F1-21": {
        "diameter.peer.connect_failed", "diameter.peer.reconnect_scheduled",
    },
    "I-F1-22": {"diameter.peer.up"},
    "I-F4-01": {
        "diameter.peer.up", "diameter.routing.selected", "diameter.routing.forwarded",
        "diameter.peer.admission_rejected",
    },
    "I-F5-01": {
        "diameter.peer.down", "diameter.peer.up", "alarm.raised", "alarm.cleared",
    },
    "I-F3-01": {"diameter.routing.selected", "diameter.routing.forwarded"},
    "I-F3-02": {"diameter.routing.selected", "diameter.routing.forwarded"},
    "I-F6-01": {"diameter.routing.selected", "diameter.routing.forwarded"},
    "I-F6-03": {
        "diameter.routing.selected", "diameter.routing.forwarded", "diameter.routing.failover",
    },
    "I-F6-02": {"diameter.routing.rejected"},
    "I-F6-04": {
        "diameter.routing.selected", "diameter.routing.forwarded", "diameter.routing.rejected",
    },
    "I-F6-05": {"diameter.routing.selected", "diameter.routing.forwarded"},
    "I-F6-06": {
        "diameter.routing.selected", "diameter.routing.forwarded", "diameter.routing.failover",
    },
    "I-E2E-01": {
        "diameter.peer.up", "diameter.peer.down", "diameter.routing.selected",
        "diameter.routing.forwarded", "alarm.raised", "alarm.cleared",
    },
}
if case_id not in event_names:
    raise ValueError("unsupported event selection")
start = datetime.datetime.strptime(start_text, "%Y-%m-%dT%H:%M:%SZ")
end = datetime.datetime.strptime(end_text, "%Y-%m-%dT%H:%M:%SZ")
path = os.path.join(run, "opendsc.events.jsonl")
fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW)
with os.fdopen(fd, "rb") as stream:
    info = os.fstat(stream.fileno())
    if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or
            info.st_mode & 0o777 != 0o600 or info.st_nlink != 1):
        raise ValueError("sanitized event file must be owner-only")
    raw = stream.read(16777217)
if len(raw) > 16777216:
    raise ValueError("sanitized event file exceeds size limit")
digest = hashlib.sha256(raw).hexdigest()
references = []
for line_number, raw_line in enumerate(raw.splitlines(), 1):
    event = json.loads(raw_line)
    timestamp = datetime.datetime.strptime(event["ts"][:20], "%Y-%m-%dT%H:%M:%SZ")
    if start <= timestamp <= end and event.get("event") in event_names[case_id]:
        references.append({"path": "opendsc.events.jsonl", "sha256": digest, "line": line_number})
if len(references) > 100:
    raise ValueError("scenario event reference limit exceeded")
print(json.dumps({"case_id": case_id, "references": references}))
PY
)" || ! printf '%s\n' "$references" | bash "$INTEROP_DIR/results.sh" events "$run_dir"; then
            interop_scenario_record "$case_id" failed evidence_invalid "$run_dir" || true
            continue
        fi
        observation="${INTEROP_SCENARIO_OBSERVATIONS[index]}"
        if ! evaluation="$(python3 -B - "$case_id" "${INTEROP_SCENARIO_STARTS[index]}" \
            "${INTEROP_SCENARIO_ENDS[index]}" "$observation" <<'PY'
import json
import sys
case_id, started, completed, observation = sys.argv[1:]
print(json.dumps({
    "case_id": case_id, "started_at_utc": started,
    "completed_at_utc": completed, "observation": json.loads(observation),
}))
PY
)" || ! printf '%s\n' "$evaluation" | bash "$INTEROP_DIR/results.sh" evaluate "$run_dir" \
            >"$run_dir/.$case_id-evaluate.log" 2>&1; then
            if grep -q 'scenario oracle did not pass' "$run_dir/.$case_id-evaluate.log"; then
                interop_scenario_record "$case_id" failed test_failed "$run_dir" || true
            else
                interop_scenario_record "$case_id" failed evidence_invalid "$run_dir" || true
            fi
        fi
    done
    return 0
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    if (($# != 2)) || [[ "$1" != local && "$1" != ci ]]; then
        printf 'Usage: scenarios.sh local|ci RUN_DIRECTORY\n' >&2
        exit 2
    fi
    profile="$1"
    run_dir="$2"
    run_id="$(basename "$run_dir")"
    load_env
    interop_scenarios_run "$profile" "$run_dir"
fi

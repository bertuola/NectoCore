#!/usr/bin/env bash
set -euo pipefail

interop_log_event_count() {
    local event count
    event="$1"
    if [[ -L "$run_dir/opendsc.console.log" ||
        ! -f "$run_dir/opendsc.console.log" ||
        "$(stat -c '%u' "$run_dir/opendsc.console.log")" != "$(id -u)" ||
        "$(stat -c '%a' "$run_dir/opendsc.console.log")" != 600 ||
        "$(stat -c '%h' "$run_dir/opendsc.console.log")" != 1 ]]; then
        printf 'OpenDSC lifecycle log is not a private regular file\n' >&2
        return 1
    fi
    count="$(grep -F -c -- "\"event\":\"$event\"" "$run_dir/opendsc.console.log" || true)"
    [[ "$count" =~ ^[0-9]+$ ]] || return 1
    printf '%s\n' "$count"
}

interop_switch_peer_profile() {
    local case_id requested_profile desired_profile force_restart ready_before
    local event event_before expected
    case_id="$1"
    requested_profile="$2"
    desired_profile="$requested_profile"
    force_restart=false
    if [[ "$requested_profile" == inbound-reset ]]; then
        desired_profile=inbound
        force_restart=true
    elif [[ "$requested_profile" != inbound ]]; then
        force_restart=true
    fi
    if [[ "$active_peer_profile" == "$desired_profile" && "$force_restart" != true ]]; then
        return 0
    fi
    if [[ -n "$VENDOR_HOOK" ]]; then
        if ! INTEROP_RUN_ID="$run_id" INTEROP_RUN_DIR="$run_dir" \
            interop_call_hook "$VENDOR_HOOK" "$CASE_TIMEOUT" configure \
                "$case_id" "$desired_profile" >/dev/null 2>&1; then
            return 1
        fi
    else
        return 1
    fi
    if [[ "$desired_profile" != inbound ]]; then
        if ! interop_scenario_ensure_profile "$desired_profile"; then
            return 1
        fi
    fi
    if [[ -n "$node_pid" ]]; then
        if ! interop_stop_process "$node_pid"; then
            return 1
        fi
    fi
    ready_before="$(interop_log_event_count node.ready)" || return 1
    case "$case_id" in
        I-F1-11) event=diameter.peer.capx_timeout ;;
        I-F1-21) event=diameter.peer.connect_failed ;;
        I-F1-04 | I-F1-20) event=diameter.peer.reconnect_scheduled ;;
        *) event=diameter.peer.up ;;
    esac
    event_before="$(interop_log_event_count "$event")" || return 1
    interop_start_node "$desired_profile" || return 1
    expected=$((ready_before + 1))
    if ! interop_wait_for_log_event "$run_dir/opendsc.console.log" node.ready "$expected" \
        "$READINESS_TIMEOUT"; then
        return 1
    fi
    active_peer_profile="$desired_profile"
    case "$case_id" in
        I-F1-11 | I-F1-21) expected=$((event_before + 1)) ;;
        I-F1-19) expected=$((event_before + 2)) ;;
        *) expected=$((event_before + 1)) ;;
    esac
    interop_wait_for_log_event "$run_dir/opendsc.console.log" "$event" "$expected" \
        "$CASE_TIMEOUT"
}

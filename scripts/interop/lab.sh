#!/usr/bin/env bash
set -euo pipefail
umask 077

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

usage() {
    printf 'Usage: lab.sh local|ci\n' >&2
}

if (($# != 1)); then
    usage
    exit 2
fi

profile="$1"
if [[ "$profile" != local && "$profile" != ci ]]; then
    usage
    exit 2
fi

interop_preflight "$ENV_FILE" "$profile" "$EVIDENCE_DIR" || exit 1

VENDOR_HOOK=
interop_read_config "$ENV_FILE"

run_timestamp="$(date -u +%Y%m%dT%H%M%SZ)"
started_at="${run_timestamp:0:4}-${run_timestamp:4:2}-${run_timestamp:6:2}T${run_timestamp:9:2}:${run_timestamp:11:2}:${run_timestamp:13:2}Z"
run_id="F7-$run_timestamp-$(python3 -B -c 'import secrets; print(secrets.token_hex(4))')"
run_dir="$EVIDENCE_DIR/$run_id"
commit="$(git --no-optional-locks -c core.fsmonitor=false -C "$REPO_ROOT" \
    rev-parse --verify 'HEAD^{commit}')"
if [[ -n "$(git --no-optional-locks -c core.fsmonitor=false -C "$REPO_ROOT" \
    status --porcelain=v1 -z --untracked-files=normal --ignore-submodules=none)" ]]; then
    worktree_state=dirty
else
    worktree_state=clean
fi

otp_output="$(OPENDSC_OTP_MODE=strict escript "$REPO_ROOT/scripts/check_otp.escript")"
if [[ ! "$otp_output" =~ ^OpenDSC[[:space:]]OTP[[:space:]]([0-9]+\.[0-9]+\.[0-9]+)[[:space:]] ]]; then
    printf 'Cannot record the pinned OTP version\n' >&2
    exit 1
fi
otp_version="${BASH_REMATCH[1]}"
rebar_output="$(rebar3 --version)"
if [[ ! "$rebar_output" =~ ^rebar[[:space:]]+([0-9]+\.[0-9]+\.[0-9]+)([[:space:]]|$) ]]; then
    printf 'Cannot record the rebar3 version\n' >&2
    exit 1
fi
rebar3_version="${BASH_REMATCH[1]}"
tcpdump_output="$(tcpdump --version 2>/dev/null)"
if [[ ! "$tcpdump_output" =~ ^tcpdump[[:space:]]version[[:space:]]([A-Za-z0-9._+-]+) ]]; then
    printf 'Cannot record the tcpdump version\n' >&2
    exit 1
fi
tcpdump_version="${BASH_REMATCH[1]}"
app_manifest="$REPO_ROOT/apps/nf/opendsc/src/opendsc.app.src"
if [[ ! -e "$app_manifest" && ! -L "$app_manifest" ]]; then
    app_manifest="$REPO_ROOT/src/opendsc.app.src"
fi
opendsc_version="$(sed -nE 's/^[[:space:]]*\{vsn, "([A-Za-z0-9._+-]+)"\},$/\1/p' \
    "$app_manifest")"
if [[ ! "$opendsc_version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    printf 'Cannot record the OpenDSC application version\n' >&2
    exit 1
fi
interop_create_run "$run_dir"

if [[ "$profile" == ci ]]; then
    case_ids=(I-F1-01 I-F1-05 I-F3-01 I-F3-02 I-F6-01 I-F6-03)
else
    case_ids=()
    for index in $(seq 1 22); do
        printf -v case_number '%02d' "$index"
        case_ids+=("I-F1-$case_number")
    done
    case_ids+=(I-F3-01 I-F3-02 I-F4-01 I-F5-01)
    for index in $(seq 1 6); do
        printf -v case_number '%02d' "$index"
        case_ids+=("I-F6-$case_number")
    done
    case_ids+=(I-E2E-01)
fi

MME_OBSERVED_ORIGIN_HOST="$MME_OBSERVED_ORIGIN_HOST" \
MME_OBSERVED_ORIGIN_REALM="$MME_OBSERVED_ORIGIN_REALM" \
HSS_OBSERVED_ORIGIN_HOST="$HSS_OBSERVED_ORIGIN_HOST" \
HSS_OBSERVED_ORIGIN_REALM="$HSS_OBSERVED_ORIGIN_REALM" \
HSS_ALT_OBSERVED_ORIGIN_HOST="$HSS_ALT_OBSERVED_ORIGIN_HOST" \
HSS_ALT_OBSERVED_ORIGIN_REALM="$HSS_ALT_OBSERVED_ORIGIN_REALM" \
DSC_ADDR="$DSC_ADDR" MME_ADDR="$MME_ADDR" HSS_ADDR="$HSS_ADDR" HSS_ALT_ADDR="$HSS_ALT_ADDR" \
python3 -B - "$run_id" "$started_at" "$profile" "$TRANSPORT" "$opendsc_version" \
    "$commit" "$worktree_state" "$otp_version" "$rebar3_version" "$tcpdump_version" \
    "$MME_VENDOR" "$MME_PRODUCT" "$MME_PRODUCT_BUILD" "$MME_DIAMETER_STACK_VERSION" \
    "$HSS_VENDOR" "$HSS_PRODUCT" "$HSS_PRODUCT_BUILD" "$HSS_DIAMETER_STACK_VERSION" \
    "$HSS_ALT_VENDOR" "$HSS_ALT_PRODUCT" "$HSS_ALT_PRODUCT_BUILD" "$HSS_ALT_DIAMETER_STACK_VERSION" \
    "$DSC_PORT" "$HSS_PORT" "$HSS_ALT_PORT" \
    "$MME_REMOTE_PORT" "$HSS_REMOTE_PORT" "$HSS_ALT_REMOTE_PORT" \
    "$MME_CER_VENDOR_IDS" "$MME_CER_AUTH_APPLICATION_IDS" "$MME_CER_ACCOUNTING_APPLICATION_IDS" \
    "$MME_CER_VENDOR_SPECIFIC_APPLICATION_IDS" "$MME_CEA_VENDOR_IDS" \
    "$MME_CEA_AUTH_APPLICATION_IDS" "$MME_CEA_ACCOUNTING_APPLICATION_IDS" \
    "$MME_CEA_VENDOR_SPECIFIC_APPLICATION_IDS" \
    "$HSS_CER_VENDOR_IDS" "$HSS_CER_AUTH_APPLICATION_IDS" "$HSS_CER_ACCOUNTING_APPLICATION_IDS" \
    "$HSS_CER_VENDOR_SPECIFIC_APPLICATION_IDS" "$HSS_CEA_VENDOR_IDS" \
    "$HSS_CEA_AUTH_APPLICATION_IDS" "$HSS_CEA_ACCOUNTING_APPLICATION_IDS" \
    "$HSS_CEA_VENDOR_SPECIFIC_APPLICATION_IDS" \
    "$HSS_ALT_CER_VENDOR_IDS" "$HSS_ALT_CER_AUTH_APPLICATION_IDS" \
    "$HSS_ALT_CER_ACCOUNTING_APPLICATION_IDS" "$HSS_ALT_CER_VENDOR_SPECIFIC_APPLICATION_IDS" \
    "$HSS_ALT_CEA_VENDOR_IDS" "$HSS_ALT_CEA_AUTH_APPLICATION_IDS" \
    "$HSS_ALT_CEA_ACCOUNTING_APPLICATION_IDS" "$HSS_ALT_CEA_VENDOR_SPECIFIC_APPLICATION_IDS" \
    "$TC_MS" "$TW_MS" \
    <<'PY' | bash "$INTEROP_DIR/results.sh" init "$run_dir"
import json
import os
import sys

(run_id, started, tier, transport, opendsc, commit, worktree, otp, rebar3, tcpdump,
 mme_vendor, mme_product, mme_build, mme_stack, hss_vendor, hss_product, hss_build, hss_stack,
 alt_vendor, alt_product, alt_build, alt_stack, dsc_listener_port, hss_listener_port,
 alt_listener_port, mme_port, hss_port, alt_port,
 mme_cer_vendor_ids, mme_cer_auth_ids, mme_cer_acct_ids, mme_cer_vsa_ids,
 mme_cea_vendor_ids, mme_cea_auth_ids, mme_cea_acct_ids, mme_cea_vsa_ids,
 hss_cer_vendor_ids, hss_cer_auth_ids, hss_cer_acct_ids, hss_cer_vsa_ids,
 hss_cea_vendor_ids, hss_cea_auth_ids, hss_cea_acct_ids, hss_cea_vsa_ids,
 alt_cer_vendor_ids, alt_cer_auth_ids, alt_cer_acct_ids, alt_cer_vsa_ids,
 alt_cea_vendor_ids, alt_cea_auth_ids, alt_cea_acct_ids, alt_cea_vsa_ids,
 tc_ms, tw_ms) = sys.argv[1:]

def identifiers(value):
    return [] if value == "none" else [int(item) for item in value.split(",")]

def peer(role, vendor, product, build, stack, port, cer, cea, listener_port):
    def capabilities(vendor_ids, auth_ids, accounting_ids, vendor_specific_ids):
        return {
            "vendor_ids": identifiers(vendor_ids),
            "auth_application_ids": identifiers(auth_ids),
            "accounting_application_ids": identifiers(accounting_ids),
            "vendor_specific_application_ids": identifiers(vendor_specific_ids),
        }
    return {
        "role": role,
        "vendor": vendor,
        "product": product,
        "product_build": build,
        "diameter_stack_version": stack,
        "identity_observed": True,
        "origin_host": f"<{role}-Origin-Host>",
        "origin_realm": f"<{role}-Origin-Realm>",
        "address_plan": {
            "opendsc_address": "<OpenDSC-IP>",
            "opendsc_port": int(listener_port),
            "peer_address": f"<{role}-IP>",
            "peer_port": int(port),
        },
        "capabilities": {
            "cer": capabilities(*cer),
            "cea": capabilities(*cea),
        },
    }

def private_peer(role, host_key, realm_key, address_key, peer_port, listener_port):
    return {
        "role": role,
        "observed_origin_host": os.environ[host_key],
        "observed_origin_realm": os.environ[realm_key],
        "address_plan": {
            "opendsc_address": os.environ["DSC_ADDR"],
            "opendsc_port": int(listener_port),
            "peer_address": os.environ[address_key],
            "peer_port": int(peer_port),
        },
    }

print(json.dumps({
    "run_id": run_id,
    "feature": "F7",
    "started_at_utc": started,
    "tier": tier,
    "transport": transport,
    "opendsc_version": opendsc,
    "commit": commit,
    "worktree_state": worktree,
    "otp_version": otp,
    "rebar3_version": rebar3,
    "tools": {"tcpdump": tcpdump, "python3": ".".join(str(item) for item in sys.version_info[:3])},
    "timers": {"tc_ms": int(tc_ms), "tw_ms": int(tw_ms)},
    "peers": [
        peer("MME", mme_vendor, mme_product, mme_build, mme_stack, mme_port,
             (mme_cer_vendor_ids, mme_cer_auth_ids, mme_cer_acct_ids, mme_cer_vsa_ids),
             (mme_cea_vendor_ids, mme_cea_auth_ids, mme_cea_acct_ids, mme_cea_vsa_ids),
             dsc_listener_port),
        peer("HSS", hss_vendor, hss_product, hss_build, hss_stack, hss_port,
             (hss_cer_vendor_ids, hss_cer_auth_ids, hss_cer_acct_ids, hss_cer_vsa_ids),
             (hss_cea_vendor_ids, hss_cea_auth_ids, hss_cea_acct_ids, hss_cea_vsa_ids),
             hss_listener_port),
        peer("HSS_ALT", alt_vendor, alt_product, alt_build, alt_stack, alt_port,
             (alt_cer_vendor_ids, alt_cer_auth_ids, alt_cer_acct_ids, alt_cer_vsa_ids),
             (alt_cea_vendor_ids, alt_cea_auth_ids, alt_cea_acct_ids, alt_cea_vsa_ids),
             alt_listener_port),
    ],
    "private_peer_observations": {"peers": [
        private_peer("MME", "MME_OBSERVED_ORIGIN_HOST", "MME_OBSERVED_ORIGIN_REALM",
                     "MME_ADDR", mme_port, dsc_listener_port),
        private_peer("HSS", "HSS_OBSERVED_ORIGIN_HOST", "HSS_OBSERVED_ORIGIN_REALM",
                     "HSS_ADDR", hss_port, hss_listener_port),
        private_peer("HSS_ALT", "HSS_ALT_OBSERVED_ORIGIN_HOST",
                     "HSS_ALT_OBSERVED_ORIGIN_REALM", "HSS_ALT_ADDR", alt_port,
                     alt_listener_port),
    ]},
}))
PY

printf '%s\n' "$(python3 -B -c 'import json; import sys; print(json.dumps({"case_ids": sys.argv[1:]}))' \
    "${case_ids[@]}")" | bash "$INTEROP_DIR/results.sh" plan "$run_dir"

if [[ ! -x "$INTEROP_DIR/scenarios.sh" ]]; then
    completed_at="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    printf '{"status":"blocked","completed_at_utc":"%s","reason":"scenario_blocked"}\n' \
        "$completed_at" | bash "$INTEROP_DIR/results.sh" finish "$run_dir" || exit 1
    printf '{}\n' | bash "$INTEROP_DIR/results.sh" review "$run_dir" || exit 1
    printf 'Sanitized report review: %s/report-review.md\n' "$run_dir"
    exit 1
fi

lifecycle_reason=scenario_blocked
vendor_started=false
node_pid=
capture_pid=
active_peer_profile=inbound
cleanup_failed=false
run_status=1

record_lifecycle_case() {
    local case_id status reason
    case_id="$1"
    status="$2"
    reason="$3"
    python3 -B - "$case_id" "$status" "$reason" <<'PY' | \
        bash "$INTEROP_DIR/results.sh" record "$run_dir"
import json
import sys
case_id, status, reason = sys.argv[1:]
print(json.dumps({"case_id": case_id, "status": status, "reason": reason}))
PY
}

finish_result() {
    local summary status reason completed_at
    summary="$(python3 -B - "$run_dir/result.json" <<'PY'
import json
import sys
with open(sys.argv[1], encoding="utf-8") as file:
    result = json.load(file)
cases = result["scenarios"]
failed = [case for case in cases if case["status"] == "failed"]
blocked = [case for case in cases if case["status"] == "blocked"]
if failed:
    reason = "cleanup_failed" if any(case["block_reason"] == "cleanup_failed" for case in failed) \
        else "evidence_invalid" if any(case["block_reason"] == "evidence_invalid" for case in failed) \
        else "test_failed"
    print("failed " + reason)
elif blocked or any(case["status"] == "not_run" for case in cases):
    print("blocked scenario_blocked")
else:
    print("blocked independent_run_provenance")
PY
)"
    read -r status reason <<<"$summary"
    completed_at="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    printf '{"status":"%s","completed_at_utc":"%s","reason":"%s"}\n' \
        "$status" "$completed_at" "$reason" | bash "$INTEROP_DIR/results.sh" finish "$run_dir"
}

interop_start_node() {
    local peer_profile sys_config
    peer_profile="$1"
    case "$peer_profile" in
        inbound) sys_config=sys.config ;;
        mme-outbound | hss-outbound | mme-outbound-host-mismatch | \
            mme-outbound-realm-mismatch) sys_config="sys-$peer_profile.config" ;;
        *) printf 'Invalid OpenDSC peer profile\n' >&2; return 1 ;;
    esac
    (
        cd "$REPO_ROOT"
        exec rebar3 shell --config "$run_dir/$sys_config" --apps opendsc \
            --eval 'ok = logger:set_primary_config(level, debug), receive after infinity -> ok end.'
    ) >>"$run_dir/opendsc.console.log" 2>>"$run_dir/opendsc.launch.stderr" </dev/null &
    node_pid=$!
    interop_register_process "$node_pid"
}

source "$INTEROP_DIR/profile-lifecycle.sh"
source "$INTEROP_DIR/scenarios.sh"

cleanup_lifecycle() {
    local exit_status completed_at
    exit_status=$?
    trap - EXIT INT TERM
    set +e
    if [[ -n "$capture_pid" ]]; then
        if ! interop_interrupt_process "$capture_pid" "$CLEANUP_TIMEOUT" ||
            [[ ! -f "$run_dir/.capture-99.meta.json" ]]; then
            cleanup_failed=true
        fi
        capture_pid=
    fi
    if [[ -n "$node_pid" ]]; then
        if ! interop_stop_process "$node_pid"; then
            cleanup_failed=true
        fi
        node_pid=
    fi
    if ! interop_cleanup_processes; then
        cleanup_failed=true
    fi
    if [[ "$vendor_started" == true ]]; then
        if ! INTEROP_RUN_ID="$run_id" INTEROP_RUN_DIR="$run_dir" \
            interop_call_hook "$VENDOR_HOOK" "$CLEANUP_TIMEOUT" down "$run_id" >/dev/null 2>&1; then
            cleanup_failed=true
        fi
        vendor_started=false
    fi
    if [[ -f "$run_dir/opendsc.console.log" ]]; then
        completed_at="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
        if ! bash "$INTEROP_DIR/collect-logs.sh" "$run_dir" "$started_at" "$completed_at" \
            --file "$run_dir/opendsc.console.log"; then
            cleanup_failed=true
        fi
    fi
    if ! interop_scenarios_finalize "$run_dir"; then
        cleanup_failed=true
    fi
    if [[ "$cleanup_failed" == true ]]; then
        record_lifecycle_case I-F7-99 failed cleanup_failed || true
    elif [[ "$(python3 -B -c 'import json,sys; print(json.load(open(sys.argv[1]))["overall_status"])' \
        "$run_dir/result.json")" == running ]] &&
        [[ "$(python3 -B -c 'import json,sys; print(json.load(open(sys.argv[1]))["scenarios"][0]["status"])' \
        "$run_dir/result.json")" == not_run ]]; then
        record_lifecycle_case I-F1-01 blocked "$lifecycle_reason" || cleanup_failed=true
    fi
    if [[ "$(python3 -B -c 'import json,sys; print(json.load(open(sys.argv[1]))["overall_status"])' \
        "$run_dir/result.json")" == running ]]; then
        finish_result || cleanup_failed=true
    fi
    if ! printf '{}\n' | bash "$INTEROP_DIR/results.sh" review "$run_dir"; then
        printf 'Could not prepare the sanitized report review\n' >&2
        cleanup_failed=true
    fi
    printf 'Sanitized report review: %s/report-review.md\n' "$run_dir"
    if [[ "$cleanup_failed" == true ]]; then
        exit_status=1
    fi
    if [[ "$(python3 -B -c 'import json,sys; print(json.load(open(sys.argv[1]))["overall_status"])' \
        "$run_dir/result.json")" != passed ]]; then
        exit_status=1
    fi
    if ((exit_status != 0)); then
        printf 'Interop run did not pass; private evidence: %s/result.json\n' "$run_dir" >&2
    fi
    exit "$exit_status"
}

trap cleanup_lifecycle EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

if ! bash "$INTEROP_DIR/render-config.sh" "$run_dir"; then
    lifecycle_reason=preflight_failed
    exit 1
fi
if ! timeout --signal=TERM --kill-after=5s 600s rebar3 compile \
    >"$run_dir/build.log" 2>&1; then
    record_lifecycle_case I-F1-01 failed test_failed || true
    lifecycle_reason=test_failed
    exit 1
fi

python3 -B "$INTEROP_DIR/capture-session.py" "$run_dir" capture-99 "$DSC_IFACE" \
    "$DSC_ADDR" "$TRANSPORT" "$DSC_PORT" "$HSS_PORT" "$HSS_ALT_PORT" "$READINESS_TIMEOUT" \
    >"$run_dir/capture-init.log" 2>&1 &
capture_pid=$!
interop_register_process "$capture_pid"
if ! interop_wait_for_file "$run_dir/.capture-99.ready" "$READINESS_TIMEOUT"; then
    lifecycle_reason=capture_unavailable
    exit 1
fi

interop_start_node inbound
sleep 1
if ! kill -0 "$node_pid" 2>/dev/null; then
    record_lifecycle_case I-F1-01 failed test_failed || true
    lifecycle_reason=test_failed
    exit 1
fi

if [[ -n "$VENDOR_HOOK" ]]; then
    vendor_started=true
    if ! INTEROP_RUN_ID="$run_id" INTEROP_RUN_DIR="$run_dir" \
        interop_call_hook "$VENDOR_HOOK" "$READINESS_TIMEOUT" up "$run_id" >/dev/null 2>&1; then
        lifecycle_reason=vendor_unavailable
        exit 1
    fi
    if ! INTEROP_RUN_ID="$run_id" INTEROP_RUN_DIR="$run_dir" \
        interop_call_hook "$VENDOR_HOOK" "$READINESS_TIMEOUT" ready "$run_id" >/dev/null 2>&1; then
        lifecycle_reason=vendor_unavailable
        exit 1
    fi
elif [[ "$profile" == local && -t 0 ]]; then
    printf 'Ensure both commercial links are disconnected. Configure the MME/HSS, then press Enter to connect: ' >&2
    if ! IFS= read -r -t "$READINESS_TIMEOUT"; then
        lifecycle_reason=vendor_unavailable
        exit 1
    fi
else
    lifecycle_reason=vendor_unavailable
    exit 1
fi

if ! interop_wait_for_log_event "$run_dir/opendsc.console.log" diameter.peer.up 2 \
    "$READINESS_TIMEOUT"; then
    lifecycle_reason=vendor_unavailable
    exit 1
fi
if ! interop_interrupt_process "$capture_pid" "$CLEANUP_TIMEOUT"; then
    lifecycle_reason=capture_unavailable
    capture_pid=
    exit 1
fi
capture_pid=
if ! python3 -B "$INTEROP_DIR/verify_startup.py" "$run_dir/capture-99.pcapng" \
    "$TRANSPORT" "$DSC_ADDR" "$MME_ADDR" "$HSS_ADDR"; then
    record_lifecycle_case I-F1-01 failed test_failed || true
    lifecycle_reason=test_failed
    exit 1
fi

interop_scenarios_run "$profile" "$run_dir" || run_status=$?
exit "$run_status"

#!/usr/bin/env bash
# Optional independent-peer run; its evidence never replaces baseline F7 runs.
set -euo pipefail
umask 077
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

if (($# != 0)); then
    printf 'Usage: multihoming.sh (configuration through INTEROP_ENV)\n' >&2
    exit 2
fi
export INTEROP_MULTIHOMING_REQUESTED=1
interop_preflight "$ENV_FILE" local "$EVIDENCE_DIR"
SCTP_MULTIHOMING=disabled
interop_read_config "$ENV_FILE"
if [[ "$SCTP_MULTIHOMING" != enabled ]]; then
    printf 'Optional multihoming testing requires SCTP_MULTIHOMING=enabled\n' >&2
    exit 1
fi
run_id="F7-MH-$(date -u +%Y%m%dT%H%M%SZ)-$(python3 -B -c 'import secrets; print(secrets.token_hex(4))')"
run_dir="$EVIDENCE_DIR/$run_id"
created="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
interop_create_run "$run_dir"
bash "$INTEROP_DIR/render-config.sh" "$run_dir"
attempted=false
finished=false
reason=vendor_unavailable

cleanup() {
    local status=$?
    trap - EXIT INT TERM
    if [[ "$attempted" == true && "$finished" != true ]]; then
        if ! INTEROP_RUN_ID="$run_id" INTEROP_RUN_DIR="$run_dir" \
            interop_call_hook "$VENDOR_HOOK" "$CLEANUP_TIMEOUT" \
                multihoming-down "$run_id" >/dev/null 2>&1; then
            reason=cleanup_failed
        fi
    fi
    if ((status != 0)); then
        python3 -B "$INTEROP_DIR/multihoming.py" blocked "$run_dir" "$reason" || status=1
        printf 'Optional multihoming run did not pass; private evidence: %s\n' "$run_dir" >&2
    fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
attempted=true
INTEROP_RUN_ID="$run_id" INTEROP_RUN_DIR="$run_dir" \
    interop_call_hook "$VENDOR_HOOK" "$READINESS_TIMEOUT" multihoming-up "$run_id" >/dev/null 2>&1
INTEROP_RUN_ID="$run_id" INTEROP_RUN_DIR="$run_dir" \
    interop_call_hook "$VENDOR_HOOK" "$READINESS_TIMEOUT" multihoming-ready "$run_id" >/dev/null 2>&1
reason=evidence_invalid
INTEROP_RUN_ID="$run_id" INTEROP_RUN_DIR="$run_dir" \
    interop_call_hook "$VENDOR_HOOK" "$CASE_TIMEOUT" multihoming-trigger "$run_id" \
        2>/dev/null | python3 -B "$INTEROP_DIR/multihoming.py" record "$run_dir"
reason=cleanup_failed
INTEROP_RUN_ID="$run_id" INTEROP_RUN_DIR="$run_dir" \
    interop_call_hook "$VENDOR_HOOK" "$CLEANUP_TIMEOUT" multihoming-down "$run_id" >/dev/null 2>&1
finished=true
reason=evidence_invalid
python3 -B "$INTEROP_DIR/multihoming.py" validate "$run_dir" \
    "$DSC_ADDR" "$DSC_SECONDARY_ADDR" "$MME_ADDR" "$MME_SECONDARY_ADDR" \
    "$HSS_ADDR" "$HSS_SECONDARY_ADDR" "$HSS_ALT_ADDR" "$HSS_ALT_SECONDARY_ADDR" "$created"
printf 'Supplementary multihoming/path-failover evidence passed; not F7 acceptance: %s\n' "$run_dir"

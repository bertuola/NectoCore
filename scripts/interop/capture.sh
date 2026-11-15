#!/usr/bin/env bash
# Write filtered pcap to stdout; raw capture remains in the pipe only.
set -euo pipefail
ulimit -c 0
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

case "${1:-}" in
    filter)
        (($# == 1)) || { printf 'Usage: capture.sh filter\n' >&2; exit 2; }
        exec python3 "$INTEROP_DIR/filter-capture.py"
        ;;
    filter-ng)
        (($# == 1)) || { printf 'Usage: capture.sh filter-ng\n' >&2; exit 2; }
        exec python3 "$INTEROP_DIR/filter-pcapng.py"
        ;;
    live|record)
        operation="$1"
        if { [[ "$operation" == live ]] && (($# != 2)); } ||
            { [[ "$operation" == record ]] && (($# != 3)); } ||
            [[ ! -d "$2" || -L "$2" ]]; then
            printf 'Usage: capture.sh live RUN_DIRECTORY | record RUN_DIRECTORY CAPTURE_ID\n' >&2
            exit 2
        fi
        run="$(realpath -e -- "$2")"
        if ! git -C "$REPO_ROOT" check-ignore -q -- "$run/" ||
            [[ "$(stat -c '%u' -- "$run")" != "$(id -u)" ||
               "$(stat -c '%a' -- "$run")" != 700 ]]; then
            printf 'Capture run directory must be ignored and owner-only\n' >&2
            exit 1
        fi
        LAB_PROFILE= TRANSPORT= DSC_IFACE= DSC_ADDR= DSC_PORT= HSS_PORT= HSS_ALT_PORT=
        MME_REMOTE_PORT= HSS_REMOTE_PORT= HSS_ALT_REMOTE_PORT=
        interop_read_config "$ENV_FILE"
        interop_preflight "$ENV_FILE" "$LAB_PROFILE" "$(dirname -- "$run")"
        command -v tcpdump >/dev/null || { printf 'tcpdump is required\n' >&2; exit 1; }
        capture_ports=("$DSC_PORT" "$HSS_PORT" "$HSS_ALT_PORT")
        for port in "$MME_REMOTE_PORT" "$HSS_REMOTE_PORT" "$HSS_ALT_REMOTE_PORT"; do
            [[ -n "$port" ]] && capture_ports+=("$port")
        done
        port_filter=
        for port in "${capture_ports[@]}"; do
            if [[ -n "$port_filter" ]]; then
                port_filter+=" or "
            fi
            port_filter+="port $port"
        done
        if [[ "$operation" == record ]]; then
            exec python3 -B "$INTEROP_DIR/capture-session.py" "$run" "$3" "$DSC_IFACE" \
                "$DSC_ADDR" "$TRANSPORT" "${capture_ports[@]}" "$CASE_TIMEOUT"
        else
            tcpdump -n -i "$DSC_IFACE" -s 0 -U -w - \
                "$TRANSPORT and host $DSC_ADDR and ($port_filter)" |
                python3 "$INTEROP_DIR/filter-pcapng.py"
        fi
        ;;
    *)
        printf 'Usage: capture.sh filter | filter-ng | live RUN_DIRECTORY | record RUN_DIRECTORY CAPTURE_ID\n' >&2
        exit 2
        ;;
esac

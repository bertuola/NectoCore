#!/usr/bin/env bash
# Shared helpers for the F7 interop scripts (source this file).

INTEROP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$INTEROP_DIR/../.." && pwd)"
EVIDENCE_DIR="$REPO_ROOT/interop-evidence"
ENV_FILE="${INTEROP_ENV:-$INTEROP_DIR/interop.local.env}"

interop_require_private_file() {
    local path resolved parent owner mode
    path="$1"
    if [[ ! -f "$path" || -L "$path" ]]; then
        printf 'Private configuration file is missing or is a symlink\n' >&2
        return 1
    fi
    resolved="$(realpath -e -- "$path")" || return 1
    if ! git -C "$REPO_ROOT" check-ignore -q -- "$resolved"; then
        printf 'Private configuration file is not ignored\n' >&2
        return 1
    fi
    owner="$(stat -c '%u' -- "$resolved")" || return 1
    mode="$(stat -c '%a' -- "$resolved")" || return 1
    if [[ "$owner" != "$(id -u)" || ! "$mode" =~ ^[0-7]{3,4}$ ]] ||
        (( (8#$mode & 077) != 0 )); then
        printf 'Private configuration file has unsafe ownership or permissions\n' >&2
        return 1
    fi
    parent="$(dirname -- "$resolved")"
    owner="$(stat -c '%u' -- "$parent")" || return 1
    mode="$(stat -c '%a' -- "$parent")" || return 1
    if [[ "$owner" != "$(id -u)" || ! "$mode" =~ ^[0-7]{3,4}$ ]] ||
        (( (8#$mode & 022) != 0 )); then
        printf 'Private configuration directory has unsafe ownership or permissions\n' >&2
        return 1
    fi
}

interop_create_run() {
    local path parent name owner mode
    path="$1"
    parent="$(realpath -e -- "$(dirname -- "$path")")" || return 1
    name="$(basename -- "$path")"
    if [[ "$name" == . || "$name" == .. || "$name" == / ]] ||
        ! git -C "$REPO_ROOT" check-ignore -q -- "$parent/$name/"; then
        printf 'Run directory is not ignored\n' >&2
        return 1
    fi
    owner="$(stat -c '%u' -- "$parent")" || return 1
    mode="$(stat -c '%a' -- "$parent")" || return 1
    if [[ "$owner" != "$(id -u)" || ! "$mode" =~ ^[0-7]{3,4}$ ]] ||
        (( (8#$mode & 022) != 0 )); then
        printf 'Run directory parent has unsafe ownership or permissions\n' >&2
        return 1
    fi
    if ! mkdir -m 700 -- "$parent/$name"; then
        printf 'Could not create fresh run directory\n' >&2
        return 1
    fi
}

interop_validate_timeout() {
    local value
    value="$1"
    if [[ ! "$value" =~ ^[1-9][0-9]{0,3}$ ]] || (( value > 3600 )); then
        printf 'Timeout must be between 1 and 3600 seconds\n' >&2
        return 1
    fi
}

interop_wait_for_log_event() {
    local path event expected timeout_seconds owner mode links count start_time
    if (($# != 4)); then
        printf 'Readiness check requires a log, event, count and timeout\n' >&2
        return 1
    fi
    path="$1"
    event="$2"
    expected="$3"
    timeout_seconds="$4"
    if [[ ! "$event" =~ ^[a-z][a-z0-9._]{0,127}$ ||
          ! "$expected" =~ ^[1-9][0-9]{0,2}$ ]] || ((expected > 100)); then
        printf 'Invalid readiness event or count\n' >&2
        return 1
    fi
    interop_validate_timeout "$timeout_seconds" || return 1
    start_time=$SECONDS
    while ((SECONDS - start_time < timeout_seconds)); do
        if [[ -L "$path" ]]; then
            printf 'Readiness log must not be a symlink\n' >&2
            return 1
        fi
        if [[ -f "$path" ]]; then
            owner="$(stat -c '%u' -- "$path")" || return 1
            mode="$(stat -c '%a' -- "$path")" || return 1
            links="$(stat -c '%h' -- "$path")" || return 1
            if [[ "$owner" != "$(id -u)" || "$mode" != 600 || "$links" != 1 ]]; then
                printf 'Readiness log must be an owner-only regular file\n' >&2
                return 1
            fi
            count="$(grep -F -c -- "\"event\":\"$event\"" "$path" 2>/dev/null || true)"
            if [[ "$count" =~ ^[0-9]+$ ]] && ((count >= expected)); then
                return 0
            fi
        fi
        sleep 0.1
    done
    printf 'Timed out waiting for OpenDSC readiness event\n' >&2
    return 1
}

interop_wait_for_file() {
    local path timeout_seconds start_time owner mode links
    if (($# != 2)); then
        printf 'Readiness check requires a file and timeout\n' >&2
        return 1
    fi
    path="$1"
    timeout_seconds="$2"
    interop_validate_timeout "$timeout_seconds" || return 1
    start_time=$SECONDS
    while ((SECONDS - start_time < timeout_seconds)); do
        if [[ -L "$path" ]]; then
            printf 'Readiness file must not be a symlink\n' >&2
            return 1
        fi
        if [[ -f "$path" ]]; then
            owner="$(stat -c '%u' -- "$path")" || return 1
            mode="$(stat -c '%a' -- "$path")" || return 1
            links="$(stat -c '%h' -- "$path")" || return 1
            if [[ "$owner" != "$(id -u)" || "$mode" != 600 || "$links" != 1 ]]; then
                printf 'Readiness file must be an owner-only regular file\n' >&2
                return 1
            fi
            return 0
        fi
        sleep 0.1
    done
    printf 'Timed out waiting for capture readiness\n' >&2
    return 1
}

interop_parse_ipv4() {
    local address part a b c d
    address="$1"
    if [[ ! "$address" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then
        printf 'Expected an IPv4 address\n' >&2
        return 1
    fi
    IFS=. read -r a b c d <<<"$address"
    for part in "$a" "$b" "$c" "$d"; do
        if (( 10#$part > 255 )); then
            printf 'Invalid IPv4 address\n' >&2
            return 1
        fi
    done
    INTEROP_IPV4_VALUE=$(( (10#$a << 24) | (10#$b << 16) | (10#$c << 8) | 10#$d ))
}

interop_validate_network() {
    local interface cidr local_address network prefix mask network_value
    local address value existing local_addresses defaults route index found
    local -a addresses=() values=() route_fields=()
    if (($# != 6)); then
        printf 'Network validation requires the local and three peer addresses\n' >&2
        return 1
    fi
    interface="$1"
    cidr="$2"
    local_address="$3"
    shift 2
    addresses=("$@")
    if [[ ! "$interface" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]{0,14}$ ||
        ! "$cidr" =~ ^([^/]+)/([0-9]{1,2})$ ]]; then
        printf 'Invalid test interface or CIDR\n' >&2
        return 1
    fi
    network="${BASH_REMATCH[1]}"
    prefix="${BASH_REMATCH[2]}"
    if [[ ! "$prefix" =~ ^([1-9]|[12][0-9]|3[0-2])$ ]]; then
        printf 'Invalid test CIDR prefix\n' >&2
        return 1
    fi
    interop_parse_ipv4 "$network" || return 1
    network_value="$INTEROP_IPV4_VALUE"
    mask=$(( (0xffffffff << (32 - prefix)) & 0xffffffff ))
    if (( (network_value & mask) != network_value )); then
        printf 'Test CIDR must use its network address\n' >&2
        return 1
    fi
    for address in "${addresses[@]}"; do
        interop_parse_ipv4 "$address" || return 1
        value="$INTEROP_IPV4_VALUE"
        if (( (value & mask) != network_value )); then
            printf 'A configured address is outside the test CIDR\n' >&2
            return 1
        fi
        if (( prefix <= 30 )) &&
            (( value == network_value || value == (network_value | (~mask & 0xffffffff)) )); then
            printf 'A configured address is a network or broadcast address\n' >&2
            return 1
        fi
        for existing in "${values[@]}"; do
            if (( value == existing )); then
                printf 'Configured test addresses must be distinct\n' >&2
                return 1
            fi
        done
        values+=("$value")
    done
    if ! local_addresses="$(timeout --signal=TERM --kill-after=1s 5s \
        ip -o -4 address show dev "$interface" 2>/dev/null)"; then
        printf 'Cannot inspect the dedicated test interface\n' >&2
        return 1
    fi
    if ! printf '%s\n' "$local_addresses" | awk -v expected="$local_address" \
        '$3 == "inet" { split($4, address, "/"); if (address[1] == expected) found = 1 }
         END { if (!found) exit 1 }'; then
        printf 'Local test address is not assigned to the dedicated interface\n' >&2
        return 1
    fi
    if ! defaults="$(timeout --signal=TERM --kill-after=1s 5s \
        ip -o -4 route show table all default dev "$interface" 2>/dev/null)"; then
        printf 'Cannot inspect default routes on the test interface\n' >&2
        return 1
    fi
    if [[ -n "$defaults" ]]; then
        printf 'Dedicated test interface has a default route\n' >&2
        return 1
    fi
    for address in "${addresses[@]:1}"; do
        if ! route="$(timeout --signal=TERM --kill-after=1s 5s \
            ip -o -4 route get "$address" 2>/dev/null)"; then
            printf 'Cannot inspect a peer route\n' >&2
            return 1
        fi
        read -r -a route_fields <<<"$route"
        found=false
        for ((index = 0; index < ${#route_fields[@]}; index++)); do
            if [[ "${route_fields[index]}" == via || "${route_fields[index]}" == local ]]; then
                printf 'Peer route is not directly isolated\n' >&2
                return 1
            fi
            if [[ "${route_fields[index]}" == dev ]] &&
                ((index + 1 < ${#route_fields[@]})) &&
                [[ "${route_fields[index + 1]}" == "$interface" ]]; then
                found=true
            fi
        done
        if [[ "$found" != true ]]; then
            printf 'Peer route does not use the dedicated test interface\n' >&2
            return 1
        fi
    done
}

interop_validate_runtime() {
    local expected actual
    if ! timeout --signal=TERM --kill-after=1s 10s \
        env OPENDSC_OTP_MODE=strict escript "$REPO_ROOT/scripts/check_otp.escript" \
        >/dev/null 2>&1; then
        printf 'Pinned OTP runtime check failed\n' >&2
        return 1
    fi
    expected="$(awk '$1 == "rebar" { print $2 }' "$REPO_ROOT/.tool-versions")" || return 1
    if ! actual="$(timeout --signal=TERM --kill-after=1s 10s rebar3 --version 2>/dev/null)"; then
        printf 'Cannot inspect rebar3 version\n' >&2
        return 1
    fi
    if [[ ! "$actual" =~ ^rebar[[:space:]]+([0-9]+\.[0-9]+\.[0-9]+)([[:space:]]|$) ]] ||
        [[ "${BASH_REMATCH[1]}" != "$expected" ]]; then
        printf 'rebar3 version does not match the project pin\n' >&2
        return 1
    fi
}

interop_read_config() {
    local config line key value seen_keys
    config="$1"
    interop_require_private_file "$config" || return 1
    seen_keys=' '
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line%$'\r'}"
        if [[ "$line" =~ ^[[:space:]]*$ || "$line" =~ ^[[:space:]]*# ]]; then
            continue
        fi
        if [[ ! "$line" =~ ^([A-Z][A-Z0-9_]*)=(.*)$ ]]; then
            printf 'Invalid private configuration syntax\n' >&2
            return 1
        fi
        key="${BASH_REMATCH[1]}"
        value="${BASH_REMATCH[2]}"
        if [[ "$seen_keys" == *" $key "* ]]; then
            printf 'Duplicate private configuration key\n' >&2
            return 1
        fi
        seen_keys+="$key "
        if [[ "$value" == *'$'* || "$value" == *'`'* || "$value" == *'\'* ]]; then
            printf 'Shell expansion is not allowed in private configuration\n' >&2
            return 1
        fi
        if [[ ${#value} -ge 2 && ( "$value" == \"*\" || "$value" == \'*\' ) ]]; then
            value="${value:1:${#value}-2}"
        elif [[ "$value" == *\"* || "$value" == *\'* ]]; then
            printf 'Invalid private configuration quoting\n' >&2
            return 1
        fi
        case "$key" in
            LAB_PROFILE) LAB_PROFILE="$value" ;;
            VENDOR_PROFILE) VENDOR_PROFILE="$value" ;;
            LAB_CIDR) LAB_CIDR="$value" ;;
            TEST_DATA) TEST_DATA="$value" ;;
            LAB_AUTHORIZATION) LAB_AUTHORIZATION="$value" ;;
            TRANSPORT) TRANSPORT="$value" ;;
            SCTP_MULTIHOMING) SCTP_MULTIHOMING="$value" ;;
            LAB_SECONDARY_CIDR) LAB_SECONDARY_CIDR="$value" ;;
            DSC_SECONDARY_IFACE) DSC_SECONDARY_IFACE="$value" ;;
            DSC_SECONDARY_ADDR) DSC_SECONDARY_ADDR="$value" ;;
            MME_SECONDARY_ADDR) MME_SECONDARY_ADDR="$value" ;;
            HSS_SECONDARY_ADDR) HSS_SECONDARY_ADDR="$value" ;;
            HSS_ALT_SECONDARY_ADDR) HSS_ALT_SECONDARY_ADDR="$value" ;;
            DSC_HOST) DSC_HOST="$value" ;;
            DSC_REALM) DSC_REALM="$value" ;;
            DSC_ADDR) DSC_ADDR="$value" ;;
            DSC_PORT) DSC_PORT="$value" ;;
            DSC_IFACE) DSC_IFACE="$value" ;;
            MME_HOST) MME_HOST="$value" ;;
            MME_REALM) MME_REALM="$value" ;;
            MME_ADDR) MME_ADDR="$value" ;;
            MME_VENDOR) MME_VENDOR="$value" ;;
            MME_PRODUCT) MME_PRODUCT="$value" ;;
            MME_PRODUCT_BUILD) MME_PRODUCT_BUILD="$value" ;;
            MME_DIAMETER_STACK_VERSION) MME_DIAMETER_STACK_VERSION="$value" ;;
            MME_OBSERVED_ORIGIN_HOST) MME_OBSERVED_ORIGIN_HOST="$value" ;;
            MME_OBSERVED_ORIGIN_REALM) MME_OBSERVED_ORIGIN_REALM="$value" ;;
            MME_CER_VENDOR_IDS) MME_CER_VENDOR_IDS="$value" ;;
            MME_CER_AUTH_APPLICATION_IDS) MME_CER_AUTH_APPLICATION_IDS="$value" ;;
            MME_CER_ACCOUNTING_APPLICATION_IDS) MME_CER_ACCOUNTING_APPLICATION_IDS="$value" ;;
            MME_CER_VENDOR_SPECIFIC_APPLICATION_IDS) MME_CER_VENDOR_SPECIFIC_APPLICATION_IDS="$value" ;;
            MME_CEA_VENDOR_IDS) MME_CEA_VENDOR_IDS="$value" ;;
            MME_CEA_AUTH_APPLICATION_IDS) MME_CEA_AUTH_APPLICATION_IDS="$value" ;;
            MME_CEA_ACCOUNTING_APPLICATION_IDS) MME_CEA_ACCOUNTING_APPLICATION_IDS="$value" ;;
            MME_CEA_VENDOR_SPECIFIC_APPLICATION_IDS) MME_CEA_VENDOR_SPECIFIC_APPLICATION_IDS="$value" ;;
            HSS_HOST) HSS_HOST="$value" ;;
            HSS_REALM) HSS_REALM="$value" ;;
            HSS_ADDR) HSS_ADDR="$value" ;;
            HSS_VENDOR) HSS_VENDOR="$value" ;;
            HSS_PRODUCT) HSS_PRODUCT="$value" ;;
            HSS_PRODUCT_BUILD) HSS_PRODUCT_BUILD="$value" ;;
            HSS_DIAMETER_STACK_VERSION) HSS_DIAMETER_STACK_VERSION="$value" ;;
            HSS_OBSERVED_ORIGIN_HOST) HSS_OBSERVED_ORIGIN_HOST="$value" ;;
            HSS_OBSERVED_ORIGIN_REALM) HSS_OBSERVED_ORIGIN_REALM="$value" ;;
            HSS_CER_VENDOR_IDS) HSS_CER_VENDOR_IDS="$value" ;;
            HSS_CER_AUTH_APPLICATION_IDS) HSS_CER_AUTH_APPLICATION_IDS="$value" ;;
            HSS_CER_ACCOUNTING_APPLICATION_IDS) HSS_CER_ACCOUNTING_APPLICATION_IDS="$value" ;;
            HSS_CER_VENDOR_SPECIFIC_APPLICATION_IDS) HSS_CER_VENDOR_SPECIFIC_APPLICATION_IDS="$value" ;;
            HSS_CEA_VENDOR_IDS) HSS_CEA_VENDOR_IDS="$value" ;;
            HSS_CEA_AUTH_APPLICATION_IDS) HSS_CEA_AUTH_APPLICATION_IDS="$value" ;;
            HSS_CEA_ACCOUNTING_APPLICATION_IDS) HSS_CEA_ACCOUNTING_APPLICATION_IDS="$value" ;;
            HSS_CEA_VENDOR_SPECIFIC_APPLICATION_IDS) HSS_CEA_VENDOR_SPECIFIC_APPLICATION_IDS="$value" ;;
            HSS_PORT) HSS_PORT="$value" ;;
            HSS_ALT_HOST) HSS_ALT_HOST="$value" ;;
            HSS_ALT_REALM) HSS_ALT_REALM="$value" ;;
            HSS_ALT_ADDR) HSS_ALT_ADDR="$value" ;;
            HSS_ALT_VENDOR) HSS_ALT_VENDOR="$value" ;;
            HSS_ALT_PRODUCT) HSS_ALT_PRODUCT="$value" ;;
            HSS_ALT_PRODUCT_BUILD) HSS_ALT_PRODUCT_BUILD="$value" ;;
            HSS_ALT_DIAMETER_STACK_VERSION) HSS_ALT_DIAMETER_STACK_VERSION="$value" ;;
            HSS_ALT_OBSERVED_ORIGIN_HOST) HSS_ALT_OBSERVED_ORIGIN_HOST="$value" ;;
            HSS_ALT_OBSERVED_ORIGIN_REALM) HSS_ALT_OBSERVED_ORIGIN_REALM="$value" ;;
            HSS_ALT_CER_VENDOR_IDS) HSS_ALT_CER_VENDOR_IDS="$value" ;;
            HSS_ALT_CER_AUTH_APPLICATION_IDS) HSS_ALT_CER_AUTH_APPLICATION_IDS="$value" ;;
            HSS_ALT_CER_ACCOUNTING_APPLICATION_IDS) HSS_ALT_CER_ACCOUNTING_APPLICATION_IDS="$value" ;;
            HSS_ALT_CER_VENDOR_SPECIFIC_APPLICATION_IDS) HSS_ALT_CER_VENDOR_SPECIFIC_APPLICATION_IDS="$value" ;;
            HSS_ALT_CEA_VENDOR_IDS) HSS_ALT_CEA_VENDOR_IDS="$value" ;;
            HSS_ALT_CEA_AUTH_APPLICATION_IDS) HSS_ALT_CEA_AUTH_APPLICATION_IDS="$value" ;;
            HSS_ALT_CEA_ACCOUNTING_APPLICATION_IDS) HSS_ALT_CEA_ACCOUNTING_APPLICATION_IDS="$value" ;;
            HSS_ALT_CEA_VENDOR_SPECIFIC_APPLICATION_IDS) HSS_ALT_CEA_VENDOR_SPECIFIC_APPLICATION_IDS="$value" ;;
            HSS_ALT_PORT) HSS_ALT_PORT="$value" ;;
            MME_REMOTE_PORT) MME_REMOTE_PORT="$value" ;;
            HSS_REMOTE_PORT) HSS_REMOTE_PORT="$value" ;;
            HSS_ALT_REMOTE_PORT) HSS_ALT_REMOTE_PORT="$value" ;;
            CLIENT_PORT) CLIENT_PORT="$value" ;;
            DSC_EXTRA_PORTS) DSC_EXTRA_PORTS="$value" ;;
            ALARM_HISTORY_PATH) ALARM_HISTORY_PATH="$value" ;;
            DSC_UNIT) DSC_UNIT="$value" ;;
            READINESS_TIMEOUT) READINESS_TIMEOUT="$value" ;;
            CASE_TIMEOUT) CASE_TIMEOUT="$value" ;;
            CLEANUP_TIMEOUT) CLEANUP_TIMEOUT="$value" ;;
            TC_MS) TC_MS="$value" ;;
            TW_MS) TW_MS="$value" ;;
            VENDOR_HOOK) VENDOR_HOOK="$value" ;;
            VENDOR_LICENSE_REF) VENDOR_LICENSE_REF="$value" ;;
            *) printf 'Unknown private configuration key\n' >&2; return 1 ;;
        esac
    done <"$config"
}

interop_validate_id_list() {
    local value identifier existing
    local -a identifiers=() seen=()
    value="$1"
    if [[ "$value" == none ]]; then
        return 0
    fi
    if [[ ! "$value" =~ ^(0|[1-9][0-9]{0,9})(,(0|[1-9][0-9]{0,9}))*$ ]]; then
        printf 'Observed Diameter capability identifiers are missing or invalid\n' >&2
        return 1
    fi
    IFS=, read -r -a identifiers <<<"$value"
    for identifier in "${identifiers[@]}"; do
        if (( 10#$identifier > 4294967295 )); then
            printf 'Observed Diameter capability identifier is out of range\n' >&2
            return 1
        fi
        for existing in "${seen[@]}"; do
            if [[ "$identifier" == "$existing" ]]; then
                printf 'Observed Diameter capability identifiers must be unique\n' >&2
                return 1
            fi
        done
        seen+=("$identifier")
    done
}

interop_validate_multihoming_addresses() {
    local address previous
    local -a values=()
    case "${SCTP_MULTIHOMING:-disabled}" in
        disabled) return 0 ;;
        enabled) ;;
        *) printf 'SCTP_MULTIHOMING must be disabled or enabled\n' >&2; return 1 ;;
    esac
    if [[ "$TRANSPORT" != sctp ]]; then
        printf 'Multihoming requires SCTP\n' >&2
        return 1
    fi
    for address in "$DSC_ADDR" "$MME_ADDR" "$HSS_ADDR" "$HSS_ALT_ADDR" \
        "${DSC_SECONDARY_ADDR:-}" "${MME_SECONDARY_ADDR:-}" \
        "${HSS_SECONDARY_ADDR:-}" "${HSS_ALT_SECONDARY_ADDR:-}"; do
        interop_parse_ipv4 "$address" || return 1
        for previous in "${values[@]}"; do
            if ((INTEROP_IPV4_VALUE == previous)); then
                printf 'Multihoming addresses must be distinct\n' >&2
                return 1
            fi
        done
        values+=("$INTEROP_IPV4_VALUE")
    done
}

interop_validate_disjoint_networks() {
    if ! python3 -B - "$1" "$2" <<'PY'
import ipaddress
import sys
sys.exit(1 if ipaddress.ip_network(sys.argv[1]).overlaps(ipaddress.ip_network(sys.argv[2])) else 0)
PY
    then
        printf 'Optional multihoming requires two valid non-overlapping CIDRs\n' >&2
        return 1
    fi
}

interop_preflight() {
    local config profile evidence_parent resolved owner mode identity host previous port
    local peer_metadata normalized observed_identity timer_value
    local -a seen_hosts=()
    local LAB_PROFILE= VENDOR_PROFILE= LAB_CIDR= TEST_DATA= LAB_AUTHORIZATION= TRANSPORT=
    local DSC_HOST= DSC_REALM= DSC_ADDR= DSC_PORT= DSC_IFACE=
    local MME_HOST= MME_REALM= MME_ADDR= HSS_HOST= HSS_REALM= HSS_ADDR= HSS_PORT=
    local MME_VENDOR= MME_PRODUCT= MME_PRODUCT_BUILD= MME_DIAMETER_STACK_VERSION=
    local HSS_VENDOR= HSS_PRODUCT= HSS_PRODUCT_BUILD= HSS_DIAMETER_STACK_VERSION=
    local HSS_ALT_VENDOR= HSS_ALT_PRODUCT= HSS_ALT_PRODUCT_BUILD= HSS_ALT_DIAMETER_STACK_VERSION=
    local MME_OBSERVED_ORIGIN_HOST= MME_OBSERVED_ORIGIN_REALM=
    local HSS_OBSERVED_ORIGIN_HOST= HSS_OBSERVED_ORIGIN_REALM=
    local HSS_ALT_OBSERVED_ORIGIN_HOST= HSS_ALT_OBSERVED_ORIGIN_REALM=
    local MME_CER_VENDOR_IDS= MME_CER_AUTH_APPLICATION_IDS= MME_CER_ACCOUNTING_APPLICATION_IDS=
    local MME_CER_VENDOR_SPECIFIC_APPLICATION_IDS= MME_CEA_VENDOR_IDS=
    local MME_CEA_AUTH_APPLICATION_IDS= MME_CEA_ACCOUNTING_APPLICATION_IDS=
    local MME_CEA_VENDOR_SPECIFIC_APPLICATION_IDS=
    local HSS_CER_VENDOR_IDS= HSS_CER_AUTH_APPLICATION_IDS= HSS_CER_ACCOUNTING_APPLICATION_IDS=
    local HSS_CER_VENDOR_SPECIFIC_APPLICATION_IDS= HSS_CEA_VENDOR_IDS=
    local HSS_CEA_AUTH_APPLICATION_IDS= HSS_CEA_ACCOUNTING_APPLICATION_IDS=
    local HSS_CEA_VENDOR_SPECIFIC_APPLICATION_IDS=
    local HSS_ALT_CER_VENDOR_IDS= HSS_ALT_CER_AUTH_APPLICATION_IDS=
    local HSS_ALT_CER_ACCOUNTING_APPLICATION_IDS= HSS_ALT_CER_VENDOR_SPECIFIC_APPLICATION_IDS=
    local HSS_ALT_CEA_VENDOR_IDS= HSS_ALT_CEA_AUTH_APPLICATION_IDS=
    local HSS_ALT_CEA_ACCOUNTING_APPLICATION_IDS= HSS_ALT_CEA_VENDOR_SPECIFIC_APPLICATION_IDS=
    local HSS_ALT_HOST= HSS_ALT_REALM= HSS_ALT_ADDR= HSS_ALT_PORT= CLIENT_PORT= DSC_EXTRA_PORTS=
    local ALARM_HISTORY_PATH= DSC_UNIT= VENDOR_LICENSE_REF=
    local MME_REMOTE_PORT= HSS_REMOTE_PORT= HSS_ALT_REMOTE_PORT= TC_MS= TW_MS=
    local READINESS_TIMEOUT= CASE_TIMEOUT= CLEANUP_TIMEOUT= VENDOR_HOOK=
    local SCTP_MULTIHOMING=disabled LAB_SECONDARY_CIDR= DSC_SECONDARY_IFACE=
    local DSC_SECONDARY_ADDR= MME_SECONDARY_ADDR= HSS_SECONDARY_ADDR= HSS_ALT_SECONDARY_ADDR=
    config="$1"
    profile="$2"
    evidence_parent="$3"
    case "$profile" in
        local | ci) ;;
        *) printf 'Invalid lab profile\n' >&2; return 1 ;;
    esac
    interop_read_config "$config" || return 1
    if [[ "$LAB_PROFILE" != "$profile" || "$TEST_DATA" != synthetic ||
        "$LAB_AUTHORIZATION" != operator-confirmed ]]; then
        printf 'Lab profile, synthetic data or vendor authorization is not confirmed\n' >&2
        return 1
    fi
    normalized="${VENDOR_LICENSE_REF,,}"
    if [[ -z "$VENDOR_LICENSE_REF" || "$normalized" == unknown || "$normalized" == none ||
          "$normalized" == tbd || "$normalized" == replace_with_actual_value ||
          "$normalized" == "replace with actual value" ]]; then
        printf 'A vendor license reference is required\n' >&2
        return 1
    fi
    for identity in "$DSC_HOST" "$DSC_REALM" "$MME_HOST" "$MME_REALM" \
        "$HSS_HOST" "$HSS_REALM" "$HSS_ALT_HOST" "$HSS_ALT_REALM"; do
        if [[ ! "$identity" =~ ^[A-Za-z0-9][A-Za-z0-9.-]{0,252}$ ]]; then
            printf 'A Diameter identity is missing or invalid\n' >&2
            return 1
        fi
    done
    for peer_metadata in "$MME_VENDOR" "$MME_PRODUCT" "$MME_PRODUCT_BUILD" \
        "$MME_DIAMETER_STACK_VERSION" "$HSS_VENDOR" "$HSS_PRODUCT" \
        "$HSS_PRODUCT_BUILD" "$HSS_DIAMETER_STACK_VERSION" "$HSS_ALT_VENDOR" \
        "$HSS_ALT_PRODUCT" "$HSS_ALT_PRODUCT_BUILD" "$HSS_ALT_DIAMETER_STACK_VERSION"; do
        normalized="${peer_metadata,,}"
        if ! LC_ALL=C grep -Eq '^[A-Za-z0-9][A-Za-z0-9 _+.-]{0,127}$' \
            <<<"$peer_metadata" ||
            [[ "$normalized" == unknown || "$normalized" == "not available" ||
              "$normalized" == "not applicable" || "$normalized" == tbd ||
              "$normalized" == unspecified || "$normalized" == none ||
              "$normalized" == replace_with_actual_value ||
              "$normalized" == "replace with actual value" ||
              "$normalized" == record_actual_value ||
              "$normalized" =~ (^|[^a-z0-9])[a-z][a-z0-9-]*\.[a-z][a-z0-9.-]*([^a-z0-9]|$) ]]; then
            printf 'Actual MME, primary HSS and alternate HSS product and Diameter versions are required\n' >&2
            return 1
        fi
        if [[ "$normalized" =~ (^|[^a-z0-9])([0-9]{1,3}\.){3}[0-9]{1,3}([^a-z0-9]|$) ]]; then
            printf 'Peer metadata must not contain IPv4-shaped values, including four-component versions\n' >&2
            return 1
        fi
    done
    for observed_identity in "$MME_OBSERVED_ORIGIN_HOST" "$MME_OBSERVED_ORIGIN_REALM" \
        "$HSS_OBSERVED_ORIGIN_HOST" "$HSS_OBSERVED_ORIGIN_REALM" \
        "$HSS_ALT_OBSERVED_ORIGIN_HOST" "$HSS_ALT_OBSERVED_ORIGIN_REALM"; do
        normalized="${observed_identity,,}"
        if [[ ! "$observed_identity" =~ ^[A-Za-z0-9][A-Za-z0-9.-]{0,252}$ ||
              "$normalized" == unknown || "$normalized" == "not available" ||
              "$normalized" == "not applicable" || "$normalized" == tbd ||
              "$normalized" == unspecified || "$normalized" == none ||
              "$normalized" == replace_with_actual_value ||
              "$normalized" == replace_with_observed_value ||
              "$normalized" == record_actual_value || "$normalized" == *replace_with* ]]; then
            printf 'Observed peer Origin-Host and Origin-Realm values are required\n' >&2
            return 1
        fi
    done
    for peer_metadata in "$MME_CER_VENDOR_IDS" "$MME_CER_AUTH_APPLICATION_IDS" \
        "$MME_CER_ACCOUNTING_APPLICATION_IDS" "$MME_CER_VENDOR_SPECIFIC_APPLICATION_IDS" \
        "$MME_CEA_VENDOR_IDS" "$MME_CEA_AUTH_APPLICATION_IDS" \
        "$MME_CEA_ACCOUNTING_APPLICATION_IDS" "$MME_CEA_VENDOR_SPECIFIC_APPLICATION_IDS" \
        "$HSS_CER_VENDOR_IDS" "$HSS_CER_AUTH_APPLICATION_IDS" \
        "$HSS_CER_ACCOUNTING_APPLICATION_IDS" "$HSS_CER_VENDOR_SPECIFIC_APPLICATION_IDS" \
        "$HSS_CEA_VENDOR_IDS" "$HSS_CEA_AUTH_APPLICATION_IDS" \
        "$HSS_CEA_ACCOUNTING_APPLICATION_IDS" "$HSS_CEA_VENDOR_SPECIFIC_APPLICATION_IDS" \
        "$HSS_ALT_CER_VENDOR_IDS" "$HSS_ALT_CER_AUTH_APPLICATION_IDS" \
        "$HSS_ALT_CER_ACCOUNTING_APPLICATION_IDS" "$HSS_ALT_CER_VENDOR_SPECIFIC_APPLICATION_IDS" \
        "$HSS_ALT_CEA_VENDOR_IDS" "$HSS_ALT_CEA_AUTH_APPLICATION_IDS" \
        "$HSS_ALT_CEA_ACCOUNTING_APPLICATION_IDS" "$HSS_ALT_CEA_VENDOR_SPECIFIC_APPLICATION_IDS"; do
        interop_validate_id_list "$peer_metadata" || return 1
    done
    for timer_value in "$TC_MS" "$TW_MS"; do
        if [[ ! "$timer_value" =~ ^[1-9][0-9]{0,6}$ ]] || (( timer_value > 3600000 )); then
            printf 'Explicit positive Tc and Tw timer values are required\n' >&2
            return 1
        fi
    done
    for host in "$DSC_HOST" "$MME_HOST" "$HSS_HOST" "$HSS_ALT_HOST"; do
        host="${host,,}"
        for previous in "${seen_hosts[@]}"; do
            if [[ "$host" == "$previous" ]]; then
                printf 'Diameter host identities must be distinct\n' >&2
                return 1
            fi
        done
        seen_hosts+=("$host")
    done
    if [[ "$TRANSPORT" != tcp && "$TRANSPORT" != sctp ]]; then
        printf 'Invalid lab transport\n' >&2
        return 1
    fi
    for port in "$DSC_PORT" "$HSS_PORT" "$HSS_ALT_PORT"; do
        if [[ ! "$port" =~ ^[1-9][0-9]{0,4}$ ]] || (( port > 65535 )); then
            printf 'Invalid lab listener port\n' >&2
            return 1
        fi
    done
    for port in "$MME_REMOTE_PORT" "$HSS_REMOTE_PORT" "$HSS_ALT_REMOTE_PORT"; do
        if [[ ! "$port" =~ ^[1-9][0-9]{0,4}$ ]] || (( port > 65535 )); then
            printf 'Observed remote Diameter listener ports are required\n' >&2
            return 1
        fi
    done
    if (( DSC_PORT == HSS_PORT || DSC_PORT == HSS_ALT_PORT || HSS_PORT == HSS_ALT_PORT )); then
        printf 'Each inbound peer requires a distinct listener port\n' >&2
        return 1
    fi
    if [[ "$profile" == ci ]]; then
        if [[ "$(id -u)" == 0 || "$TRANSPORT" != tcp ]] ||
            (( DSC_PORT < 1024 || HSS_PORT < 1024 || HSS_ALT_PORT < 1024 )) ||
            [[ -z "$VENDOR_HOOK" ]]; then
            printf 'CI requires non-root TCP, an unprivileged port and a vendor hook\n' >&2
            return 1
        fi
    fi
    if [[ -n "$VENDOR_HOOK" && ( ! -f "$VENDOR_HOOK" || ! -x "$VENDOR_HOOK" ) ]]; then
        printf 'Vendor hook is missing or not executable\n' >&2
        return 1
    fi
    interop_validate_timeout "$READINESS_TIMEOUT" || return 1
    interop_validate_timeout "$CASE_TIMEOUT" || return 1
    interop_validate_timeout "$CLEANUP_TIMEOUT" || return 1
    if [[ ! -d "$evidence_parent" || -L "$evidence_parent" ]]; then
        printf 'Evidence parent directory is missing or is a symlink\n' >&2
        return 1
    fi
    resolved="$(realpath -e -- "$evidence_parent")" || return 1
    if ! git -C "$REPO_ROOT" check-ignore -q -- "$resolved/"; then
        printf 'Evidence parent directory is not ignored\n' >&2
        return 1
    fi
    owner="$(stat -c '%u' -- "$resolved")" || return 1
    mode="$(stat -c '%a' -- "$resolved")" || return 1
    if [[ "$owner" != "$(id -u)" || ! "$mode" =~ ^[0-7]{3,4}$ ]] ||
        (( (8#$mode & 077) != 0 )); then
        printf 'Evidence parent has unsafe ownership or permissions\n' >&2
        return 1
    fi
    interop_validate_network "$DSC_IFACE" "$LAB_CIDR" "$DSC_ADDR" "$MME_ADDR" \
        "$HSS_ADDR" "$HSS_ALT_ADDR" || return 1
    interop_validate_multihoming_addresses || return 1
    if [[ "$SCTP_MULTIHOMING" == enabled ]]; then
        if [[ "$profile" != local || "${INTEROP_MULTIHOMING_REQUESTED:-}" != 1 ||
            -z "$VENDOR_HOOK" || "$DSC_SECONDARY_IFACE" == "$DSC_IFACE" ||
            "$LAB_SECONDARY_CIDR" == "$LAB_CIDR" ]]; then
            printf 'Use the optional local multihoming target with two isolated interfaces and a peer hook\n' >&2
            return 1
        fi
        interop_validate_network "$DSC_SECONDARY_IFACE" "$LAB_SECONDARY_CIDR" \
            "$DSC_SECONDARY_ADDR" "$MME_SECONDARY_ADDR" "$HSS_SECONDARY_ADDR" \
            "$HSS_ALT_SECONDARY_ADDR" || return 1
        interop_validate_disjoint_networks "$LAB_CIDR" "$LAB_SECONDARY_CIDR" || return 1
    fi
    interop_validate_runtime || return 1
}

interop_call_hook() {
    local hook seconds
    hook="$1"
    seconds="$2"
    shift 2
    interop_validate_timeout "$seconds" || return 1
    if [[ ! -f "$hook" || ! -x "$hook" ]]; then
        printf 'Vendor hook is missing or not executable\n' >&2
        return 1
    fi
    timeout --signal=TERM --kill-after=1s "${seconds}s" "$hook" "$@"
}

interop_trigger_case() {
    local profile hook case_id timeout_seconds confirmation
    if (($# != 4)); then
        printf 'Case trigger requires a profile, hook, case ID and timeout\n' >&2
        return 1
    fi
    profile="$1"
    hook="$2"
    case_id="$3"
    timeout_seconds="$4"
    if [[ "$profile" != local && "$profile" != ci ]] ||
        [[ ! "$case_id" =~ ^I-(F[1-9][0-9]*|E2E)-[0-9]{2,3}$ ]]; then
        printf 'Invalid lab profile or case identifier\n' >&2
        return 1
    fi
    interop_validate_timeout "$timeout_seconds" || return 1
    if [[ -n "$hook" ]]; then
        if interop_call_hook "$hook" "$timeout_seconds" trigger "$case_id"; then
            return 0
        else
            return $?
        fi
    fi
    if [[ "$profile" == ci ]]; then
        printf 'CI requires a noninteractive vendor trigger hook\n' >&2
        return 1
    fi
    if [[ ! -t 0 ]]; then
        printf 'Manual case trigger requires an interactive terminal\n' >&2
        return 1
    fi
    printf 'Perform the external trigger for %s, then enter "triggered": ' "$case_id" >&2
    if ! IFS= read -r -t "$timeout_seconds" confirmation; then
        printf 'Manual case trigger timed out or input ended\n' >&2
        return 1
    fi
    if [[ "$confirmation" != triggered ]]; then
        printf 'Manual case trigger was not confirmed\n' >&2
        return 1
    fi
    printf 'manual\n'
}

INTEROP_OWNED_PROCESSES=()
INTEROP_OWNED_START_TIMES=()

interop_process_start_time() {
    local pid stat_line
    local -a fields
    pid="$1"
    IFS= read -r stat_line <"/proc/$pid/stat" || return 1
    stat_line="${stat_line##*) }"
    read -r -a fields <<<"$stat_line"
    if ((${#fields[@]} < 20)) || [[ ! "${fields[19]}" =~ ^[0-9]+$ ]]; then
        printf 'Unable to identify process\n' >&2
        return 1
    fi
    printf '%s\n' "${fields[19]}"
}

interop_register_process() {
    local pid parent start_time
    pid="$1"
    if [[ ! "$pid" =~ ^[1-9][0-9]*$ ]]; then
        printf 'Invalid process ID\n' >&2
        return 1
    fi
    parent="$(ps -o ppid= -p "$pid")" || return 1
    parent="${parent//[[:space:]]/}"
    if [[ "$parent" != "$$" ]]; then
        printf 'Process is not a child of this run\n' >&2
        return 1
    fi
    start_time="$(interop_process_start_time "$pid")" || return 1
    INTEROP_OWNED_PROCESSES+=("$pid")
    INTEROP_OWNED_START_TIMES+=("$start_time")
}

interop_stop_process() {
    local pid owned parent state attempt index start_time
    pid="$1"
    owned=false
    for ((index = 0; index < ${#INTEROP_OWNED_PROCESSES[@]}; index++)); do
        if [[ "$pid" == "${INTEROP_OWNED_PROCESSES[index]}" ]]; then
            owned=true
            break
        fi
    done
    if [[ "$owned" != true ]]; then
        printf 'Refusing to stop an unowned process\n' >&2
        return 1
    fi
    if ! kill -0 "$pid" 2>/dev/null; then
        wait "$pid" 2>/dev/null || true
        return 0
    fi
    parent="$(ps -o ppid= -p "$pid")" || return 1
    parent="${parent//[[:space:]]/}"
    if [[ "$parent" != "$$" ]]; then
        printf 'Owned process identity changed\n' >&2
        return 1
    fi
    start_time="$(interop_process_start_time "$pid")" || return 1
    if [[ "$start_time" != "${INTEROP_OWNED_START_TIMES[index]}" ]]; then
        printf 'Owned process identity changed\n' >&2
        return 1
    fi
    kill -TERM "$pid" || return 1
    for ((attempt = 0; attempt < 50; attempt++)); do
        state="$(ps -o stat= -p "$pid" 2>/dev/null)" || state=
        if [[ -z "$state" || "$state" == *Z* ]]; then
            wait "$pid" 2>/dev/null || true
            return 0
        fi
        sleep 0.1
    done
    parent="$(ps -o ppid= -p "$pid")" || return 1
    parent="${parent//[[:space:]]/}"
    start_time="$(interop_process_start_time "$pid")" || return 1
    if [[ "$parent" != "$$" ||
        "$start_time" != "${INTEROP_OWNED_START_TIMES[index]}" ]]; then
        printf 'Owned process identity changed\n' >&2
        return 1
    fi
    kill -KILL "$pid" 2>/dev/null || return 1
    wait "$pid" 2>/dev/null || true
    printf 'Owned process exceeded cleanup deadline\n' >&2
    return 1
}

interop_interrupt_process() {
    local pid timeout_seconds index owned parent state attempt start_time
    pid="$1"
    timeout_seconds="${2:-5}"
    interop_validate_timeout "$timeout_seconds" || return 1
    owned=false
    for ((index = 0; index < ${#INTEROP_OWNED_PROCESSES[@]}; index++)); do
        if [[ "$pid" == "${INTEROP_OWNED_PROCESSES[index]}" ]]; then
            owned=true
            break
        fi
    done
    if [[ "$owned" != true ]]; then
        printf 'Refusing to interrupt an unowned process\n' >&2
        return 1
    fi
    if ! kill -0 "$pid" 2>/dev/null; then
        wait "$pid" 2>/dev/null || true
        return 0
    fi
    parent="$(ps -o ppid= -p "$pid")" || return 1
    parent="${parent//[[:space:]]/}"
    start_time="$(interop_process_start_time "$pid")" || return 1
    if [[ "$parent" != "$$" || "$start_time" != "${INTEROP_OWNED_START_TIMES[index]}" ]]; then
        printf 'Owned process identity changed\n' >&2
        return 1
    fi
    kill -INT "$pid" || return 1
    for ((attempt = 0; attempt < timeout_seconds * 10; attempt++)); do
        state="$(ps -o stat= -p "$pid" 2>/dev/null)" || state=
        if [[ -z "$state" || "$state" == *Z* ]]; then
            wait "$pid" 2>/dev/null || true
            return 0
        fi
        sleep 0.1
    done
    parent="$(ps -o ppid= -p "$pid")" || return 1
    parent="${parent//[[:space:]]/}"
    start_time="$(interop_process_start_time "$pid")" || return 1
    if [[ "$parent" != "$$" || "$start_time" != "${INTEROP_OWNED_START_TIMES[index]}" ]]; then
        printf 'Owned process identity changed\n' >&2
        return 1
    fi
    kill -KILL "$pid" 2>/dev/null || return 1
    wait "$pid" 2>/dev/null || true
    printf 'Owned process exceeded interrupt deadline\n' >&2
    return 1
}

interop_cleanup_processes() {
    local pid index result=0
    local -a remaining=() remaining_start_times=()
    for ((index = 0; index < ${#INTEROP_OWNED_PROCESSES[@]}; index++)); do
        pid="${INTEROP_OWNED_PROCESSES[index]}"
        if ! interop_stop_process "$pid"; then
            result=1
            remaining+=("$pid")
            remaining_start_times+=("${INTEROP_OWNED_START_TIMES[index]}")
        fi
    done
    INTEROP_OWNED_PROCESSES=("${remaining[@]}")
    INTEROP_OWNED_START_TIMES=("${remaining_start_times[@]}")
    return "$result"
}

load_env() {
    if ! interop_read_config "$ENV_FILE"; then
        printf 'Cannot load private lab configuration\n' >&2
        exit 1
    fi
    if [[ -z "${TRANSPORT:-}" || -z "${DSC_HOST:-}" || -z "${DSC_REALM:-}" ||
        -z "${DSC_ADDR:-}" || -z "${DSC_PORT:-}" || -z "${DSC_IFACE:-}" ||
        -z "${MME_HOST:-}" || -z "${MME_REALM:-}" || -z "${MME_ADDR:-}" ||
        -z "${HSS_HOST:-}" || -z "${HSS_REALM:-}" || -z "${HSS_ADDR:-}" ||
        -z "${CLIENT_PORT:-}" || -z "${DSC_UNIT:-}" ]]; then
        printf 'Required lab configuration is incomplete\n' >&2
        exit 1
    fi
    case "$TRANSPORT" in
        tcp | sctp) ;;
        *)
            printf 'TRANSPORT must be tcp or sctp\n' >&2
            exit 1
            ;;
    esac
    mkdir -p "$EVIDENCE_DIR"
}

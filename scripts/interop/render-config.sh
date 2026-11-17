#!/usr/bin/env bash
# Render a private F10 configuration into an existing fresh run directory.
set -euo pipefail
umask 077
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

if (($# < 1 || $# > 2)) || [[ ! -d "$1" || -L "$1" ]]; then
    printf 'An existing private run directory and optional peer direction are required\n' >&2
    exit 1
fi
out="$(realpath -e -- "$1")"
if [[ ! "$out" =~ ^/[A-Za-z0-9_./-]+$ ]] ||
    ! git -C "$REPO_ROOT" check-ignore -q -- "$out/" ||
    [[ "$(stat -c '%u' -- "$out")" != "$(id -u)" ||
       "$(stat -c '%a' -- "$out")" != 700 ]]; then
    printf 'Run directory must be ignored, owner-only and have a safe absolute path\n' >&2
    exit 1
fi
profile="${2:-inbound}"
case "$profile" in
    inbound)
        peers_path="$out/peers.json"
        sys_path="$out/sys.config"
        state_path="$out/state"
        ;;
    mme-outbound | hss-outbound | mme-outbound-host-mismatch | mme-outbound-realm-mismatch)
        peers_path="$out/peers-$profile.json"
        sys_path="$out/sys-$profile.config"
        state_path="$out/state-$profile"
        ;;
    *)
        printf 'Unsupported peer direction profile\n' >&2
        exit 1
        ;;
esac
if [[ -e "$peers_path" || -L "$peers_path" ||
      -e "$sys_path" || -L "$sys_path" ||
      -e "$state_path" || -L "$state_path" ]]; then
    printf 'Refusing to overwrite an existing run configuration\n' >&2
    exit 1
fi

TRANSPORT= DSC_HOST= DSC_REALM= DSC_ADDR= DSC_PORT=
SCTP_MULTIHOMING=disabled DSC_SECONDARY_ADDR= MME_SECONDARY_ADDR=
HSS_SECONDARY_ADDR= HSS_ALT_SECONDARY_ADDR=
MME_HOST= MME_REALM= MME_ADDR= HSS_HOST= HSS_REALM= HSS_ADDR= HSS_PORT=
HSS_ALT_HOST= HSS_ALT_REALM= HSS_ALT_ADDR= HSS_ALT_PORT=
MME_REMOTE_PORT= HSS_REMOTE_PORT= HSS_ALT_REMOTE_PORT=
interop_read_config "$ENV_FILE"
interop_validate_multihoming_addresses
if [[ "$TRANSPORT" != tcp && "$TRANSPORT" != sctp ]]; then
    printf 'Invalid lab transport\n' >&2
    exit 1
fi
for identity in "$DSC_HOST" "$DSC_REALM" "$MME_HOST" "$MME_REALM" \
    "$HSS_HOST" "$HSS_REALM" "$HSS_ALT_HOST" "$HSS_ALT_REALM"; do
    if [[ ! "$identity" =~ ^[A-Za-z0-9][A-Za-z0-9.-]{0,252}$ ]]; then
        printf 'A Diameter identity is missing or invalid\n' >&2
        exit 1
    fi
done
if [[ "${HSS_REALM,,}" != "${HSS_ALT_REALM,,}" ]]; then
    printf 'The primary and alternate HSS must share a realm\n' >&2
    exit 1
fi
hosts=("${DSC_HOST,,}" "${MME_HOST,,}" "${HSS_HOST,,}" "${HSS_ALT_HOST,,}")
for ((i = 0; i < ${#hosts[@]}; i++)); do
    for ((j = i + 1; j < ${#hosts[@]}; j++)); do
        if [[ "${hosts[i]}" == "${hosts[j]}" ]]; then
            printf 'Diameter host identities must be distinct\n' >&2
            exit 1
        fi
    done
done
addresses=()
for address in "$DSC_ADDR" "$MME_ADDR" "$HSS_ADDR" "$HSS_ALT_ADDR"; do
    interop_parse_ipv4 "$address"
    for previous in "${addresses[@]}"; do
        if (( INTEROP_IPV4_VALUE == previous )); then
            printf 'Lab addresses must be distinct\n' >&2
            exit 1
        fi
    done
    addresses+=("$INTEROP_IPV4_VALUE")
done
for port in "$DSC_PORT" "$HSS_PORT" "$HSS_ALT_PORT"; do
    if [[ ! "$port" =~ ^[1-9][0-9]{0,4}$ ]] || (( port > 65535 )); then
        printf 'Invalid lab listener port\n' >&2
        exit 1
    fi
done
if (( DSC_PORT == HSS_PORT || DSC_PORT == HSS_ALT_PORT || HSS_PORT == HSS_ALT_PORT )); then
    printf 'Each inbound peer requires a distinct listener port\n' >&2
    exit 1
fi
if [[ "$profile" == mme-outbound* && ! "$MME_REMOTE_PORT" =~ ^[1-9][0-9]{0,4}$ ]] ||
    [[ "$profile" == hss-outbound &&
       ( ! "$HSS_REMOTE_PORT" =~ ^[1-9][0-9]{0,4}$ ||
         ! "$HSS_ALT_REMOTE_PORT" =~ ^[1-9][0-9]{0,4}$ ) ]]; then
    printf 'The selected outbound profile requires its configured remote port or ports\n' >&2
    exit 1
fi
for port in "$MME_REMOTE_PORT" "$HSS_REMOTE_PORT" "$HSS_ALT_REMOTE_PORT"; do
    if [[ -n "$port" && ( ! "$port" =~ ^[1-9][0-9]{0,4}$ || "$port" -gt 65535 ) ]]; then
        printf 'Invalid outbound peer port\n' >&2
        exit 1
    fi
done
tcp_listeners='[]'
sctp_listeners='[]'
if [[ "$TRANSPORT" == tcp ]]; then
    mme_listener=tcp-primary
    hss_listener=tcp-hss
    alternate_listener=tcp-hss-alt
    tcp_listeners="[#{id => <<\"tcp-hss\">>, addresses => [<<\"$DSC_ADDR\">>], port => $HSS_PORT}, #{id => <<\"tcp-hss-alt\">>, addresses => [<<\"$DSC_ADDR\">>], port => $HSS_ALT_PORT}]"
else
    mme_listener=sctp-mme
    hss_listener=sctp-hss
    alternate_listener=sctp-hss-alt
    sctp_listeners="[#{id => <<\"sctp-mme\">>, addresses => [<<\"$DSC_ADDR\">>], port => $DSC_PORT}, #{id => <<\"sctp-hss\">>, addresses => [<<\"$DSC_ADDR\">>], port => $HSS_PORT}, #{id => <<\"sctp-hss-alt\">>, addresses => [<<\"$DSC_ADDR\">>], port => $HSS_ALT_PORT}]"
    if [[ "$SCTP_MULTIHOMING" == enabled ]]; then
        sctp_listeners="[#{id => <<\"sctp-mme\">>, addresses => [<<\"$DSC_ADDR\">>, <<\"$DSC_SECONDARY_ADDR\">>], port => $DSC_PORT}, #{id => <<\"sctp-hss\">>, addresses => [<<\"$DSC_ADDR\">>, <<\"$DSC_SECONDARY_ADDR\">>], port => $HSS_PORT}, #{id => <<\"sctp-hss-alt\">>, addresses => [<<\"$DSC_ADDR\">>, <<\"$DSC_SECONDARY_ADDR\">>], port => $HSS_ALT_PORT}]"
    fi
fi

mme_peer="{\"id\": \"external-mme\", \"origin_host\": \"$MME_HOST\", \"origin_realm\": \"$MME_REALM\",
     \"direction\": \"inbound\", \"address\": \"$MME_ADDR\", \"local_address\": \"$DSC_ADDR\",
     \"transport\": \"$TRANSPORT\", \"listener_id\": \"$mme_listener\"}"
hss_peer="{\"id\": \"external-hss\", \"origin_host\": \"$HSS_HOST\", \"origin_realm\": \"$HSS_REALM\",
     \"direction\": \"inbound\", \"address\": \"$HSS_ADDR\", \"local_address\": \"$DSC_ADDR\",
     \"transport\": \"$TRANSPORT\", \"listener_id\": \"$hss_listener\"}"
alternate_peer="{\"id\": \"external-hss-alt\", \"origin_host\": \"$HSS_ALT_HOST\", \"origin_realm\": \"$HSS_ALT_REALM\",
     \"direction\": \"inbound\", \"address\": \"$HSS_ALT_ADDR\", \"local_address\": \"$DSC_ADDR\",
     \"transport\": \"$TRANSPORT\", \"listener_id\": \"$alternate_listener\"}"
case "$profile" in
    mme-outbound)
        mme_peer="{\"id\": \"external-mme\", \"origin_host\": \"$MME_HOST\", \"origin_realm\": \"$MME_REALM\",
     \"direction\": \"outbound\", \"address\": \"$MME_ADDR\", \"local_address\": \"$DSC_ADDR\",
     \"transport\": \"$TRANSPORT\", \"port\": $MME_REMOTE_PORT}"
        ;;
    mme-outbound-host-mismatch)
        expected_host="wrong-$MME_HOST"
        if [[ ! "$expected_host" =~ ^[A-Za-z0-9][A-Za-z0-9.-]{0,252}$ ]]; then
            printf 'MME host-mismatch profile cannot form a valid expected identity\n' >&2
            exit 1
        fi
        mme_peer="{\"id\": \"external-mme\", \"origin_host\": \"$expected_host\", \"origin_realm\": \"$MME_REALM\",
     \"direction\": \"outbound\", \"address\": \"$MME_ADDR\", \"local_address\": \"$DSC_ADDR\",
     \"transport\": \"$TRANSPORT\", \"port\": $MME_REMOTE_PORT}"
        ;;
    mme-outbound-realm-mismatch)
        expected_realm="wrong-$MME_REALM"
        if [[ ! "$expected_realm" =~ ^[A-Za-z0-9][A-Za-z0-9.-]{0,252}$ ]]; then
            printf 'MME realm-mismatch profile cannot form a valid expected identity\n' >&2
            exit 1
        fi
        mme_peer="{\"id\": \"external-mme\", \"origin_host\": \"$MME_HOST\", \"origin_realm\": \"$expected_realm\",
     \"direction\": \"outbound\", \"address\": \"$MME_ADDR\", \"local_address\": \"$DSC_ADDR\",
     \"transport\": \"$TRANSPORT\", \"port\": $MME_REMOTE_PORT}"
        ;;
    hss-outbound)
        hss_peer="{\"id\": \"external-hss\", \"origin_host\": \"$HSS_HOST\", \"origin_realm\": \"$HSS_REALM\",
     \"direction\": \"outbound\", \"address\": \"$HSS_ADDR\", \"local_address\": \"$DSC_ADDR\",
     \"transport\": \"$TRANSPORT\", \"port\": $HSS_REMOTE_PORT}"
        alternate_peer="{\"id\": \"external-hss-alt\", \"origin_host\": \"$HSS_ALT_HOST\", \"origin_realm\": \"$HSS_ALT_REALM\",
     \"direction\": \"outbound\", \"address\": \"$HSS_ALT_ADDR\", \"local_address\": \"$DSC_ADDR\",
     \"transport\": \"$TRANSPORT\", \"port\": $HSS_ALT_REMOTE_PORT}"
        ;;
esac

if [[ "$SCTP_MULTIHOMING" == enabled ]]; then
    multihomed_peer() {
        python3 -B - "$1" "$2" "$DSC_SECONDARY_ADDR" <<'PY'
import json
import sys
peer = json.loads(sys.argv[1])
peer["addresses"] = [peer.pop("address"), sys.argv[2]]
peer["local_addresses"] = [peer.pop("local_address"), sys.argv[3]]
print(json.dumps(peer))
PY
    }
    mme_peer="$(multihomed_peer "$mme_peer" "$MME_SECONDARY_ADDR")"
    hss_peer="$(multihomed_peer "$hss_peer" "$HSS_SECONDARY_ADDR")"
    alternate_peer="$(multihomed_peer "$alternate_peer" "$HSS_ALT_SECONDARY_ADDR")"
fi

mkdir -m 700 -- "$state_path"
set -o noclobber
cat >"$peers_path" <<EOF
{
  "schema_version": 4,
  "backends": [],
  "roles": [],
  "peers": [
    $mme_peer,
    $hss_peer,
    $alternate_peer
  ],
  "partners": [
    {"id": "external-mme", "peer_ids": ["external-mme"],
     "inbound_origin_realms": ["$MME_REALM"], "outbound_destination_realms": ["$MME_REALM"],
     "applications": [16777251], "commands": [316, 318],
     "on_reject": {"action": "answer", "result_code": 5003}},
    {"id": "external-hss", "peer_ids": ["external-hss"],
     "inbound_origin_realms": ["$HSS_REALM"], "outbound_destination_realms": ["$HSS_REALM"],
     "applications": [16777251], "commands": [316, 318],
     "on_reject": {"action": "answer", "result_code": 5003}},
    {"id": "external-hss-alt", "peer_ids": ["external-hss-alt"],
     "inbound_origin_realms": ["$HSS_ALT_REALM"], "outbound_destination_realms": ["$HSS_ALT_REALM"],
     "applications": [16777251], "commands": [316, 318],
     "on_reject": {"action": "answer", "result_code": 5003}}
  ],
  "routes": [{
    "realm": "$HSS_REALM", "application_id": 16777251, "action": "relay",
    "failover": {"on_timeout": true, "result_codes": [3002]},
    "peers": [{"peer_id": "external-hss", "priority": 10},
              {"peer_id": "external-hss-alt", "priority": 5}]
  }]
}
EOF
cat >"$sys_path" <<EOF
[{kernel, [{logger_level, info},
           {logger, [{handler, default, logger_std_h,
                      #{formatter => {opendsc_json_formatter, #{}}}}]}]},
 {opendsc, [{origin_host, <<"$DSC_HOST">>},
            {origin_realm, <<"$DSC_REALM">>},
            {listen_address, <<"$DSC_ADDR">>},
            {listen_port, $DSC_PORT},
            {tcp_listeners, $tcp_listeners},
            {sctp_listeners, $sctp_listeners},
            {vendor_id, 10415},
            {peers_file, "$peers_path"},
            {config_state_dir, "$state_path"},
            {alarm_history_path, "$state_path/alarm-history.bin"}]}].
EOF
chmod 600 -- "$peers_path" "$sys_path"
printf 'Rendered private %s configuration for %s\n' "$profile" "$TRANSPORT"

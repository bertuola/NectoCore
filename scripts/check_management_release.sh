#!/usr/bin/env bash
# Run the packaged HTTPS CLI and native audit path in the isolated systemd image.
set -euo pipefail

if [[ $# != 1 ]]; then
    printf 'Usage: bash %s <packaged-release-directory>\n' "$0" >&2
    exit 2
fi

root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
release="$(realpath -e -- "$1")"
image="${OPENDSC_AUDIT_PROOF_IMAGE:-}"
if [[ ! "$image" =~ ^sha256:[0-9a-f]{64}$ ]]; then
    printf 'Packaged management proof requires OPENDSC_AUDIT_PROOF_IMAGE with the exact built image ID.\n' >&2
    exit 1
fi
if [[ ! -x "$release/bin/opendsc" || ! -x "$release/bin/opendsc-management" ]]; then
    printf 'Release must include both executable node and management launchers.\n' >&2
    exit 1
fi
if [[ "$(podman info --format '{{.Host.Security.Rootless}}')" != true ]]; then
    printf 'Packaged management proof requires rootless Podman.\n' >&2
    exit 1
fi
podman image exists "$image" || {
    printf 'Build and identify the isolated systemd image with scripts/check_audit_namespace.sh first.\n' >&2
    exit 1
}

umask 077
work="$(mktemp -d "$root/_build/f15-management-proof.XXXXXX")"
container=
cleanup() {
    local result=$?
    trap - EXIT
    if [[ -n "$container" ]]; then
        if (( result != 0 )); then
            timeout 10s podman exec "$container" journalctl --no-pager \
                -u opendsc.service -u user@1000.service -u user-runtime-dir@1000.service -n 40 >&2 || true
        fi
        podman rm --force --time 5 "$container" >/dev/null || result=1
    fi
    rm -f -- "$work/ca.pem" "$work/ca.key" "$work/server.csr" "$work/server.pem" \
        "$work/key.pem" "$work/diameter.json" \
        "$work/sys.config" "$work/admin.token" "$work/viewer.token" "$work/backup.key" || result=1
    rmdir "$work" || result=1
    exit "$result"
}
trap cleanup EXIT

openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -noenc \
    -days 1 -subj '/CN=OpenDSC release proof CA' -addext 'basicConstraints=critical,CA:TRUE' \
    -addext 'keyUsage=critical,keyCertSign,cRLSign' -keyout "$work/ca.key" -out "$work/ca.pem" 2>/dev/null
openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -noenc \
    -subj '/CN=OpenDSC release proof' -addext 'subjectAltName=IP:127.0.0.1' \
    -addext 'extendedKeyUsage=serverAuth' -out "$work/server.csr" \
    -keyout "$work/key.pem" 2>/dev/null
openssl x509 -req -days 1 -set_serial 1 -copy_extensions copy \
    -in "$work/server.csr" -CA "$work/ca.pem" -CAkey "$work/ca.key" \
    -out "$work/server.pem" 2>/dev/null
for role in admin viewer; do
    openssl rand -base64 32 | tr '+/' '-_' | tr -d '=\n' > "$work/$role.token"
done
openssl rand -out "$work/backup.key" 32
admin_digest="$(sha256sum < "$work/admin.token" | cut -d ' ' -f 1)"
viewer_digest="$(sha256sum < "$work/viewer.token" | cut -d ' ' -f 1)"
cat > "$work/diameter.json" <<EOF
{"schema_version":1,"global":{"origin_host":"opendsc.example.net","origin_realm":"example.net","vendor_id":10415,"tc_ms":30000,"tw_ms":30000,"capx_timeout_ms":5000,"dpa_timeout_ms":2000},"peers":[],"routes":[],"backends":[],"roles":[],"partners":[],"sctp_parameter_sets":{},"management_users":[{"user_id":"proof-admin","role":"administrator","enabled":true,"tokens":[{"token_id":"proof-admin-token","token_digest":"$admin_digest","created_at":0}]},{"user_id":"proof-viewer","role":"viewer","enabled":true,"tokens":[{"token_id":"proof-viewer-token","token_digest":"$viewer_digest","created_at":0}]}]}
EOF
cat > "$work/sys.config" <<'EOF'
[{systemd, [{auto_formatter, false},
            {watchdog_check, {opendsc_lifecycle, watchdog_healthy, []}}]},
 {opendsc, [{diameter_file, "/var/lib/opendsc/diameter.json"},
            {config_state_dir, "/var/lib/opendsc/config"},
            {capture_directory, "/var/lib/opendsc/captures"},
            {capture_storage_quota_bytes, 1073741824},
            {alarm_history_path, "/var/lib/opendsc/alarm-history.bin"}]},
 {opendsc_management, [{enabled, true}, {port, 8443},
                       {certfile, <<"/etc/opendsc/server.pem">>},
                       {keyfile, <<"/etc/opendsc/key.pem">>}]}].
EOF

name="opendsc-f15-management-${work##*.}"
podman run --detach --name "$name" --network none --systemd always --cgroupns private \
    --cap-add SYS_ADMIN --memory 768m --pids-limit 256 --stop-timeout 5 \
    --tmpfs /run --tmpfs /tmp \
    --volume "$release:/opt/opendsc/current:ro" \
    --volume "$work:/opt/opendsc-fixture:ro" \
    --volume "$root/releases/dra/systemd/opendsc.service:/etc/systemd/system/opendsc.service:ro" \
    "$image" >/dev/null
container="$name"
inside() {
    timeout --signal=KILL 20s podman exec "$container" "$@"
}
inside sh -ec '
    while [ ! -S /run/systemd/private ]; do sleep 0.1; done
    install -d -m 0755 /etc/systemd/system/opendsc.service.d \
        /etc/systemd/system/user@1000.service.d
    printf "%s\n" "[Service]" "PAMName=" "Environment=XDG_RUNTIME_DIR=/run/user/1000" \
        "Environment=HOME=/var/lib/opendsc" "Environment=\"ERL_AFLAGS=+S 2:2\"" \
        > /etc/systemd/system/user@1000.service.d/proof.conf
    printf "%s\n" "[Service]" "User=1000" \
        "Environment=RELX_CONFIG_PATH=/etc/opendsc/sys.config" \
        "Environment=HOME=/var/lib/opendsc" "Environment=\"ERL_AFLAGS=+S 2:2\"" \
        "Environment=XDG_RUNTIME_DIR=/run/user/1000" \
        "Environment=ERL_CRASH_DUMP=/tmp/opendsc-proof.dump" \
        > /etc/systemd/system/opendsc.service.d/proof.conf
    if account="$(getent passwd 1000 | cut -d: -f1)" && [ -n "$account" ]; then
        usermod --gid opendsc --home /var/lib/opendsc "$account"
    else
        useradd --uid 1000 --gid opendsc --home-dir /var/lib/opendsc opendsc
    fi
    install -d -m 0750 -o 1000 -g opendsc /etc/opendsc
    install -d -m 0700 -o 1000 -g opendsc /var/lib/opendsc /var/lib/opendsc/config /var/lib/opendsc/backups /var/lib/opendsc/captures
    install -m 0600 -o 1000 -g opendsc /opt/opendsc-fixture/diameter.json /var/lib/opendsc/
    install -m 0600 -o 1000 -g opendsc /opt/opendsc-fixture/backup.key /var/lib/opendsc/
    for file in ca.pem server.pem key.pem sys.config admin.token viewer.token; do
        install -m 0600 -o 1000 -g opendsc "/opt/opendsc-fixture/$file" /etc/opendsc/
    done
    install -D -m 0644 /opt/opendsc-fixture/ca.pem /etc/ssl/certs/ca-certificates.crt
    systemctl daemon-reload
    systemctl start user@1000.service
'
timeout --signal=KILL 20s podman exec --user 1000:2000 "$container" \
    env HOME=/var/lib/opendsc XDG_RUNTIME_DIR=/run/user/1000 ERL_AFLAGS="+S 2:2" \
    /opt/opendsc/current/bin/install-opendsc-disk-sampler /var/lib/opendsc/alarm-history.bin
inside sh -ec 'while [ ! -S /var/lib/opendsc/.opendsc-disk-sample.sock ]; do sleep 0.1; done'
inside systemctl start opendsc.service
inside systemctl is-active --quiet opendsc.service

cli() {
    local role=$1
    shift
    timeout --signal=KILL 20s podman exec --interactive --user 1000:2000 "$container" sh -ec '
        role="$1"; host="$2"; shift 2
        cd /opt/opendsc/current
        export ERL_AFLAGS="+S 2:2" LANG=C.UTF-8
        exec ./erts-*/bin/escript ./bin/opendsc-management \
            --base-url "https://$host:8443" --ca-cert /etc/opendsc/ca.pem \
            --token-file "/etc/opendsc/$role.token" --format json "$@"
    ' cli "$role" "${OPENDSC_PROOF_TLS_HOST:-127.0.0.1}" "$@"
}

json_result() {
    # This minimal container does not install libsctp; ERTS can print a warning before JSON.
    cli "$@" | grep '^{'
}

native_eval() {
    timeout --signal=KILL 20s podman exec --user 1000:2000 "$container" \
        env HOME=/var/lib/opendsc RELX_CONFIG_PATH=/etc/opendsc/sys.config ERL_AFLAGS="+S 2:2" \
        /opt/opendsc/current/bin/opendsc eval "$1"
}

cli viewer health live
issued="$(json_result admin --expected-version 1 --token-output /var/lib/opendsc/issued.token \
    tokens create proof-operator operator)"
operation="$(python3 -c '
import json
import sys
result = json.load(sys.stdin)
assert result["outcome"] == "applied" and result["persisted"] is True and result["version"] == 2, result
print(result["operation_id"])
' <<<"$issued")"
if denied="$(cli viewer audit history 2>&1)"; then
    printf 'Viewer unexpectedly read administrator audit history.\n' >&2
    exit 1
fi
grep -Fq '"status":403' <<<"$denied"
history="$(json_result admin audit history)"
assert_audit() {
    python3 -c '
import json
import sys

events = [event for event in json.load(sys.stdin)["items"]
          if event["operation_id"] == sys.argv[1]]
assert len(events) == 2, events
by_stage = {event["stage"]: event for event in events}
intent, outcome = by_stage["intent"], by_stage["outcome"]
assert all(event["actor_id"] == "proof-admin" and event["role"] == "administrator"
           and event["operation"] == "createToken" for event in events), events
assert (intent["result"], intent["configuration_version"]) == ("pending", 1), intent
assert (outcome["result"], outcome["configuration_version"]) == ("success", 2), outcome
assert intent["timestamp"] <= outcome["timestamp"], events
' "$operation"
}
assert_audit <<<"$history"
native_export="$(native_eval "$(cat <<'ERLANG'
    {ok, Page} = opendsc:audit_history(#{limit => 50}),
    {ok, TokenFile} = file:read_file("/etc/opendsc/admin.token"),
    Token = string:trim(TokenFile),
    Request = 'Elixir.Plug.Test':conn(get, <<"https://127.0.0.1/v1/audit">>),
    Authenticated = 'Elixir.Plug.Conn':put_req_header(
        Request, <<"authorization">>, <<"Bearer ", Token/binary>>
    ),
    Router = 'Elixir.OpenDSC.Management.Router',
    Options = Router:init([{provider, 'Elixir.OpenDSC.Management.Core.Erlang'}]),
    #{status := 200, resp_body := Body} = Router:call(Authenticated, Options),
    Proof = #{native => Page, rest => json:decode(iolist_to_binary(Body))},
    file:write_file("/var/lib/opendsc/native-audit-proof.json", json:encode(Proof), [exclusive]).
ERLANG
)")"
if ! grep -Fxq ok <<<"$native_export"; then
    printf 'Native or REST audit query failed.\n' >&2
    exit 1
fi
audit_proof="$(inside cat /var/lib/opendsc/native-audit-proof.json)"
inside rm /var/lib/opendsc/native-audit-proof.json
python3 -c '
import json
import sys

def matching_events(page):
    return sorted(
        (event for event in page["items"] if event["operation_id"] == sys.argv[1]),
        key=lambda event: event["event_id"],
    )

proof, cli_page = map(json.loads, sys.argv[2:])
native, rest, cli = map(matching_events, [proof["native"], proof["rest"], cli_page])
assert native == rest == cli, (native, rest, cli)
' "$operation" "$audit_proof" "$history"

plaintext="$(inside sh -ec 'printf "GET /v1/health/live HTTP/1.1\r\nHost: localhost\r\n\r\n" |
    nc -N -w 2 127.0.0.1 8443')"
[[ "$plaintext" != HTTP/* ]]
if invalid_cert="$(OPENDSC_PROOF_TLS_HOST=localhost cli viewer health live 2>&1)"; then
    printf 'CLI accepted a certificate issued only for a different identity.\n' >&2
    exit 1
fi
grep -Fq 'hostname_check_failed' <<<"$invalid_cert"

writer=/run/systemd/journal.opendsc-audit/socket
writer_mode="$(inside stat -c '%a' "$writer")"
inside chmod 0600 "$writer"
status=0
unwritten="$(cli admin --expected-version 2 --token-output /var/lib/opendsc/unwritten.token \
    tokens create proof-unwritten viewer 2>&1)" || status=$?
inside chmod "$writer_mode" "$writer"
[[ "$status" == 1 ]]
grep -Fq '"code":"audit_unavailable"' <<<"$unwritten"
cli admin audit history >/dev/null

inside sh -ec 'chmod 0600 "/var/log/journal/$(cat /etc/machine-id).opendsc-audit/system.journal"'
status=0
unreadable="$(cli admin --timeout-ms 12000 audit history 2>&1)" || status=$?
inside sh -ec 'chmod 0640 "/var/log/journal/$(cat /etc/machine-id).opendsc-audit/system.journal"'
[[ "$status" == 1 || "$status" == 3 ]]
grep -Eq '"code":"(audit_unavailable|operation_uncertain)"' <<<"$unreadable"
cli admin audit history >/dev/null

inside systemctl kill --signal=STOP --kill-whom=main systemd-journald@opendsc-audit.service
status=0
blocked="$(cli admin --timeout-ms 12000 --expected-version 2 \
    --token-output /var/lib/opendsc/blocked.token tokens create proof-blocked viewer 2>&1)" || status=$?
inside systemctl kill --signal=CONT --kill-whom=main systemd-journald@opendsc-audit.service
[[ "$status" == 1 || "$status" == 3 ]]
grep -Eq '"code":"(audit_unavailable|operation_uncertain)"' <<<"$blocked"
cli admin audit history >/dev/null

inside chmod 0600 /run/opendsc-audit-sync.sock
status=0
unsynced="$(cli admin --expected-version 2 --token-output /var/lib/opendsc/unsynced.token \
    tokens create proof-unsynced viewer 2>&1)" || status=$?
inside chmod 0660 /run/opendsc-audit-sync.sock
[[ "$status" == 1 ]]
pending_operation="$(grep '^{' <<<"$unsynced" | python3 -c '
import json
import sys
result = json.load(sys.stdin)
assert result["code"] == "audit_unavailable", result
print(result["operation_id"])
')"
inside journalctl --namespace=opendsc-audit --quiet --no-pager --output=cat \
    "OPENDSC_AUDIT_OPERATION_ID=$pending_operation" | grep -F '"audit.intent"' >/dev/null

inside systemctl restart opendsc.service
history="$(json_result admin audit history)"
assert_audit <<<"$history"
python3 -c '
import json
import sys
events = [event for event in json.load(sys.stdin)["items"]
          if event["operation_id"] == sys.argv[1]]
assert sorted((event["stage"], event["result"]) for event in events) == [
    ("intent", "pending"), ("reconciliation", "uncertain")
], events
' "$pending_operation" <<<"$history"
users="$(cli admin users list)"
grep -Fq '"proof-operator"' <<<"$users"
if grep -Eq '"proof-(blocked|unsynced|unwritten)"' <<<"$users"; then
    printf 'An unsynchronized mutation was replayed or applied.\n' >&2
    exit 1
fi
printf 'Packaged TLS CLI and real journal history survived node restart.\n'

expect_problem() {
    local expected_status=$1 expected_code=$2 response status=0
    shift 2
    response="$(cli "$@" 2>&1)" || status=$?
    if [[ "$status" != 1 ]]; then
        printf 'Expected CLI rejection %s/%s; got exit %s.\n' \
            "$expected_status" "$expected_code" "$status" >&2
        return 1
    fi
    grep '^{' <<<"$response" | python3 -c '
import json
import sys
result = json.load(sys.stdin)
assert (result["status"], result["code"]) == (int(sys.argv[1]), sys.argv[2]), result
' "$expected_status" "$expected_code"
}

assert_applied() {
    python3 -c '
import json
import sys
result = json.load(sys.stdin)
assert result["outcome"] == "applied" and result["persisted"] is True, result
assert result["version"] == int(sys.argv[1]), result
' "$1"
}

inside install -m 0600 -o 1000 -g opendsc /var/lib/opendsc/issued.token /etc/opendsc/operator.token
cli operator health ready >/dev/null
expect_problem 403 authorization_denied viewer capture start
expect_problem 503 unsupported_capability operator capture start
expect_problem 403 authorization_denied operator keys list
expect_problem 503 unsupported_capability admin keys list
expect_problem 403 authorization_denied operator --expected-version 2 config rollback 1
expect_problem 412 stale_configuration_version admin --expected-version 1 config rollback 1
expect_problem 422 invalid_input admin --expected-version 2 screening replace <<'EOF'
{"partners":false,"roles":[]}
EOF
expect_problem 409 restart_required admin --expected-version 2 backends replace <<'EOF'
{"backends":[{"id":"hss","module":"opendsc_app","local_identity":"hss.example.net","applications":[16777251]}]}
EOF
json_result viewer config versions | python3 -c '
import json
import sys
result = json.load(sys.stdin)
assert result["active_version"] == 2, result
'
json_result viewer backends show | python3 -c '
import json
import sys
assert json.load(sys.stdin) == {"backends": []}
'

expect_problem 403 authorization_denied operator --expected-version 2 backup create
backup_id="$(json_result admin backup create | python3 -c '
import json
import re
import sys
backup = json.load(sys.stdin)["backup"]
assert backup["configuration_version"] == 2 and backup["verified"] is True, backup
backup_id = backup["backup_id"]
assert re.fullmatch(r"[a-f0-9]{32}", backup_id), backup_id
print(backup_id)
')"
json_result viewer backup list | python3 -c '
import json
import sys
assert any(item["backup_id"] == sys.argv[1] for item in json.load(sys.stdin)["items"])
' "$backup_id"
json_result viewer backup view "$backup_id" | python3 -c '
import json
import sys
assert json.load(sys.stdin)["backup_id"] == sys.argv[1]
' "$backup_id"
expect_problem 409 incompatible_state admin --expected-version 2 backup restore "$backup_id"

token_id="$(python3 -c 'import json, sys; print(json.load(sys.stdin)["token_id"])' <<<"$issued")"
json_result admin --expected-version 2 tokens revoke "$token_id" | assert_applied 3
expect_problem 401 authentication_failed operator health ready

inside systemctl stop opendsc.service
timeout --signal=KILL 20s podman exec --user 1000:2000 "$container" sh -ec '
    cd /opt/opendsc/current
    export ERL_AFLAGS="+S 2:2" LANG=C.UTF-8
    exec ./erts-*/bin/escript ./bin/opendsc-backup restore \
        --input "/var/lib/opendsc/backups/$1.odsc" --key-file /var/lib/opendsc/backup.key \
        --bootstrap-file /etc/opendsc/sys.config --diameter-file /var/lib/opendsc/diameter.json \
        --config-state-dir /var/lib/opendsc/config
' restore "$backup_id"
inside systemctl start opendsc.service
cli operator health ready >/dev/null
json_result viewer config versions | python3 -c '
import json
import sys
result = json.load(sys.stdin)
assert result["active_version"] == 2, result
'

json_result admin --expected-version 2 users set-role proof-operator viewer | assert_applied 4
expect_problem 403 authorization_denied operator capture start
json_result admin --expected-version 4 config rollback 2 | assert_applied 5
expect_problem 503 unsupported_capability operator capture start
printf 'Packaged role, absent-provider, version fence, cold-change, revocation, offline restore and role rollback checks passed.\n'

expect_problem 403 authorization_denied operator capture stop proof-capture
expect_problem 503 unsupported_capability admin capture stop proof-capture
expect_problem 403 authorization_denied operator --expected-version 5 keys rotate
expect_problem 503 unsupported_capability admin --expected-version 5 keys rotate
expect_problem 503 unsupported_capability viewer topology show
expect_problem 403 authorization_denied operator --expected-version 5 topology replace
expect_problem 503 unsupported_capability admin --expected-version 5 topology replace

peer='{"id":"proof-peer","diameter_host":"proof-peer.example.net","diameter_realm":"example.net","direction":"outbound","address":"127.0.0.2","local_address":"127.0.0.1","port":3869}'
expect_problem 403 authorization_denied operator --expected-version 5 peers add <<<"$peer"
json_result admin --expected-version 5 peers add <<<"$peer" | assert_applied 6
assert_peer_state() {
    json_result viewer peers list | python3 -c '
import json
import sys
result = json.load(sys.stdin)
assert result["version"] == int(sys.argv[1]), result
items = result["items"]
if sys.argv[2] == "absent":
    assert items == [], items
else:
    assert len(items) == 1, items
    assert items[0]["configured"]["id"] == "proof-peer", items
    assert items[0]["administrative_state"] == sys.argv[2], items
' "$1" "$2"
}
assert_peer_state 6 enabled
expect_problem 403 authorization_denied viewer --expected-version 6 peers disable proof-peer
json_result admin --expected-version 6 peers disable proof-peer | assert_applied 7
inside systemctl restart opendsc.service
assert_peer_state 7 disabled
expect_problem 403 authorization_denied operator --expected-version 7 peers enable proof-peer
json_result admin --expected-version 7 peers enable proof-peer | assert_applied 8
assert_peer_state 8 enabled
routes='{"routes":[{"realm":"proof.example.net","peer_id":"proof-peer"}]}'
expect_problem 403 authorization_denied operator --expected-version 8 routes replace <<<"$routes"
json_result admin --expected-version 8 routes replace <<<"$routes" | assert_applied 9
json_result viewer routes show | python3 -c '
import json
import sys
routes = json.load(sys.stdin)["routes"]
assert len(routes) == 1 and routes[0]["realm"] == "proof.example.net", routes
'
json_result admin --expected-version 9 routes replace <<<'{"routes":[]}' | assert_applied 10
expect_problem 403 authorization_denied viewer --expected-version 10 peers remove proof-peer
json_result admin --expected-version 10 peers remove proof-peer | assert_applied 11
assert_peer_state 11 absent
printf 'Packaged peer administration and remaining absent-provider checks passed.\n'

screening='{"partners":[],"roles":[]}'
expect_problem 403 authorization_denied operator --expected-version 11 screening replace <<<"$screening"
json_result admin --expected-version 11 screening replace <<<"$screening" | assert_applied 12
json_result viewer screening show | python3 -c '
import json
import sys
assert json.load(sys.stdin) == {"partners": [], "roles": []}
'
json_result viewer config view 12 | python3 -c '
import json
import sys
result = json.load(sys.stdin)
assert result["version"] == 12 and result["configuration"]["peers"] == [], result
assert "management_users" not in result["configuration"], result
'

rotation_output=/var/lib/opendsc/rotated.token
expect_problem 403 authorization_denied operator --expected-version 12 \
    --token-output "$rotation_output" tokens rotate "$token_id"
inside test ! -e "$rotation_output"
json_result admin --expected-version 12 --token-output "$rotation_output" \
    tokens rotate "$token_id" | assert_applied 13
expect_problem 401 authentication_failed operator health ready
inside install -m 0600 -o 1000 -g opendsc "$rotation_output" /etc/opendsc/operator.token
cli operator health ready >/dev/null

# Seed a synthetic alarm through the packaged node's native API, not an HTTPS provider substitute.
alarm_start="$(date +%s%6N)"
raised="$(native_eval \
    'necto_alarm:raise(backend_failing, {backend, <<"proof-backend">>}, major, #{}).')"
if ! grep -Fxq ok <<<"$raised"; then
    printf 'Native alarm seed failed: %s\n' "$raised" >&2
    exit 1
fi
alarm_id="$(json_result viewer alarms active | python3 -c '
import json
import sys
alarms = [item for item in json.load(sys.stdin)["items"] if item["alarm_type"] == "backend_failing"]
assert len(alarms) == 1 and alarms[0]["acknowledged"] is False, alarms
print(alarms[0]["alarm_id"])
')"
expect_problem 403 authorization_denied viewer alarms acknowledge -- "$alarm_id"
json_result operator alarms acknowledge -- "$alarm_id" | python3 -c '
import json
import sys
assert json.load(sys.stdin)["outcome"] == "completed"
'
json_result viewer alarms active | python3 -c '
import json
import sys
alarm = next(item for item in json.load(sys.stdin)["items"] if item["alarm_id"] == sys.argv[1])
assert alarm["acknowledged"] and alarm["acknowledged_by"] == "proof-operator", alarm
' "$alarm_id"
json_result viewer alarms history --from "$alarm_start" --until "$(date +%s%6N)" | python3 -c '
import json
import sys
items = json.load(sys.stdin)["items"]
transitions = [item["transition"] for item in items if item["alarm"]["alarm_id"] == sys.argv[1]]
assert sorted(transitions) == ["acknowledged", "raised"], items
' "$alarm_id"
printf 'Packaged configuration, token rotation and alarm acknowledgement/history checks passed.\n'

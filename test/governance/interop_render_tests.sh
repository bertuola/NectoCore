#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root"
umask 077
mkdir -p interop-evidence
tmp="$(mktemp -d "$root/interop-evidence/render-test.XXXXXXXX")"
cleanup() {
    rm -f -- "$tmp/config" "$tmp/bad-config" \
        "$tmp/tcp/diameter.json" "$tmp/tcp/sys.config" \
        "$tmp/sctp/diameter.json" "$tmp/sctp/sys.config" \
        "$tmp/mh-config" "$tmp/mh/diameter.json" "$tmp/mh/sys.config" \
        "$tmp/mh/peers-mme-outbound.json" "$tmp/mh/sys-mme-outbound.config" \
        "$tmp/mh/peers-hss-outbound.json" "$tmp/mh/sys-hss-outbound.config" \
        "$tmp/tcp/peers-mme-outbound.json" "$tmp/tcp/sys-mme-outbound.config" \
        "$tmp/tcp/peers-hss-outbound.json" "$tmp/tcp/sys-hss-outbound.config" \
        "$tmp/tcp/peers-mme-outbound-host-mismatch.json" \
        "$tmp/tcp/sys-mme-outbound-host-mismatch.config" \
        "$tmp/tcp/peers-mme-outbound-realm-mismatch.json" \
        "$tmp/tcp/sys-mme-outbound-realm-mismatch.config"
    rmdir "$tmp/tcp/state/captures" "$tmp/tcp/state-mme-outbound/captures" \
        "$tmp/tcp/state-hss-outbound/captures" "$tmp/tcp/state-mme-outbound-host-mismatch/captures" \
        "$tmp/tcp/state-mme-outbound-realm-mismatch/captures" \
        "$tmp/sctp/state/captures" "$tmp/mh/state/captures" \
        "$tmp/mh/state-mme-outbound/captures" "$tmp/mh/state-hss-outbound/captures" \
        2>/dev/null || true
    rmdir "$tmp/tcp/state" "$tmp/tcp/state-mme-outbound" \
        "$tmp/tcp/state-hss-outbound" "$tmp/tcp/state-mme-outbound-host-mismatch" \
        "$tmp/tcp/state-mme-outbound-realm-mismatch" "$tmp/tcp" \
        "$tmp/sctp/state" "$tmp/sctp" "$tmp/mh/state" \
        "$tmp/mh/state-mme-outbound" "$tmp/mh/state-hss-outbound" "$tmp/mh" "$tmp" \
        2>/dev/null || true
}
trap cleanup EXIT

cat >"$tmp/config" <<'EOF'
TRANSPORT=tcp
DSC_HOST=dra.example.net
DSC_REALM=example.net
DSC_ADDR=192.0.2.10
DSC_PORT=3868
DSC_IFACE=lab0
MME_HOST=mme.example.net
MME_REALM=example.net
MME_ADDR=192.0.2.20
HSS_HOST=hss.example.net
HSS_REALM=home.example.net
HSS_ADDR=192.0.2.30
HSS_PORT=3869
HSS_ALT_HOST=hss-alt.example.net
HSS_ALT_REALM=home.example.net
HSS_ALT_ADDR=192.0.2.31
HSS_ALT_PORT=3870
MME_REMOTE_PORT=3901
HSS_REMOTE_PORT=3902
HSS_ALT_REMOTE_PORT=3903
CLIENT_PORT=2001
ALARM_HISTORY_PATH=/tmp/synthetic-alarm-history
DSC_UNIT=opendsc
EOF
mkdir -m 700 "$tmp/tcp" "$tmp/sctp"
export INTEROP_ENV="$tmp/config"

for transport in tcp sctp; do
    sed "s/^TRANSPORT=.*/TRANSPORT=$transport/" "$tmp/config" >"$tmp/bad-config"
    INTEROP_ENV="$tmp/bad-config" bash scripts/interop/render-config.sh "$tmp/$transport"
    [[ "$(stat -c '%a' "$tmp/$transport/diameter.json")" == 600 ]]
    [[ "$(stat -c '%a' "$tmp/$transport/sys.config")" == 600 ]]
    [[ "$(stat -c '%a' "$tmp/$transport/state")" == 700 ]]
    erl -noshell -pa _build/default/lib/opendsc/ebin -eval '
        [Dir, Transport] = init:get_plain_arguments(),
        {ok, [Settings]} = file:consult(filename:join(Dir, "sys.config")),
        Bootstrap = maps:from_list(proplists:get_value(opendsc, Settings)),
        {ok, Data} = file:read_file(filename:join(Dir, "diameter.json")),
        Global = maps:get(<<"global">>, json:decode(Data)),
        {ok, Validated} = opendsc_config_schema:bootstrap_global(Bootstrap, Global),
        Context = (maps:with([listener_catalogue, legacy_inbound_listener_map], Validated))#{
            source => seed
        },
        #{<<"schema_version">> := 1, <<"backends">> := []} = json:decode(Data),
        ok = opendsc_config_store:verify(json:decode(Data), seed),
        {ok, Doc, _} = opendsc_config_schema:decode(Data, Context),
        #{peers := Peers, routes := [Route]} = Doc,
        #{schema_version := 1, backends := [],
          partners := [MMEPolicy, HSSPolicy, AlternatePolicy]} = Doc,
        [<<"external-mme">>, <<"external-hss">>, <<"external-hss-alt">>] =
            [maps:get(id, Policy) || Policy <- [MMEPolicy, HSSPolicy, AlternatePolicy]],
        lists:foreach(fun(Policy) ->
            Id = maps:get(id, Policy),
            [Id] = maps:get(peer_ids, Policy),
            [16777251] = maps:get(applications, Policy),
            [316, 318] = maps:get(commands, Policy),
            #{action := answer, result_code := 5003} = maps:get(on_reject, Policy)
        end, [MMEPolicy, HSSPolicy, AlternatePolicy]),
        [<<"example.net">>] = maps:get(inbound_origin_realms, MMEPolicy),
        [<<"example.net">>] = maps:get(outbound_destination_realms, MMEPolicy),
        lists:foreach(fun(Policy) ->
            [<<"home.example.net">>] = maps:get(inbound_origin_realms, Policy),
            [<<"home.example.net">>] = maps:get(outbound_destination_realms, Policy)
        end, [HSSPolicy, AlternatePolicy]),
        3 = length(Peers),
        [MME, HSS, Alternate] = Peers,
        [<<"external-mme">>, <<"external-hss">>, <<"external-hss-alt">>] =
            [maps:get(id, Peer) || Peer <- Peers],
        [<<"192.0.2.20">>, <<"192.0.2.30">>, <<"192.0.2.31">>] =
            [list_to_binary(inet:ntoa(maps:get(address, Peer))) || Peer <- Peers],
        [3868, 3869, 3870] = [maps:get(local_port, P) || P <- [MME, HSS, Alternate]],
        [false, false, false] = [maps:is_key(listener_id, P) || P <- Peers],
        false = maps:is_key(<<"listen_address">>, Global),
        false = maps:is_key(<<"listen_port">>, Global),
        false = maps:is_key(<<"sctp_listeners">>, Global),
        TransportAtom = list_to_existing_atom(Transport),
        [TransportAtom, TransportAtom, TransportAtom] =
            [maps:get(transport, P) || P <- Peers],
        #{peers := [#{peer_id := <<"external-hss">>, priority := 10},
                    #{peer_id := <<"external-hss-alt">>, priority := 5}],
          failover := #{on_timeout := true}} = Route,
        true = maps:get(config_state_dir, Bootstrap) =:= filename:join(Dir, "state"),
        true = maps:get(alarm_history_path, Bootstrap) =:=
            filename:join([Dir, "state", "alarm-history.bin"]),
        halt(0).
    ' -extra "$tmp/$transport" "$transport"
done

sed 's/^TRANSPORT=.*/TRANSPORT=sctp/' "$tmp/config" >"$tmp/mh-config"
cat >>"$tmp/mh-config" <<'EOF'
SCTP_MULTIHOMING=enabled
DSC_SECONDARY_ADDR=198.51.100.10
MME_SECONDARY_ADDR=198.51.100.20
HSS_SECONDARY_ADDR=198.51.100.30
HSS_ALT_SECONDARY_ADDR=198.51.100.31
EOF
mkdir -m 700 "$tmp/mh"
for direction in inbound mme-outbound hss-outbound; do
    INTEROP_ENV="$tmp/mh-config" bash scripts/interop/render-config.sh "$tmp/mh" "$direction"
    erl -noshell -pa _build/default/lib/opendsc/ebin -eval '
        [Dir, Direction] = init:get_plain_arguments(),
        Suffix = case Direction of "inbound" -> ""; _ -> "-" ++ Direction end,
        {ok, [Settings]} = file:consult(filename:join(Dir, "sys" ++ Suffix ++ ".config")),
        Name = case Direction of "inbound" -> "diameter.json"; _ -> "peers" ++ Suffix ++ ".json" end,
        {ok, Raw} = file:read_file(filename:join(Dir, Name)),
        {ok, Bootstrap} = opendsc_config_schema:bootstrap_global(
            maps:from_list(proplists:get_value(opendsc, Settings)),
            maps:get(<<"global">>, json:decode(Raw))),
        {ok, #{peers := Peers}, _} = opendsc_config_schema:decode(
            Raw, (maps:with([listener_catalogue, legacy_inbound_listener_map], Bootstrap))#{
                source => seed}),
        [[{192,0,2,20}, {198,51,100,20}], [{192,0,2,30}, {198,51,100,30}],
         [{192,0,2,31}, {198,51,100,31}]] = [maps:get(addresses, P) || P <- Peers],
        [[{192,0,2,10}, {198,51,100,10}], [{192,0,2,10}, {198,51,100,10}],
         [{192,0,2,10}, {198,51,100,10}]] = [maps:get(local_addresses, P) || P <- Peers],
        halt(0).
    ' -extra "$tmp/mh" "$direction"
done

for direction in mme-outbound hss-outbound mme-outbound-host-mismatch \
    mme-outbound-realm-mismatch; do
    INTEROP_ENV="$tmp/config" bash scripts/interop/render-config.sh "$tmp/tcp" "$direction"
done
for direction in mme-outbound hss-outbound mme-outbound-host-mismatch \
    mme-outbound-realm-mismatch; do
    erl -noshell -pa _build/default/lib/opendsc/ebin -eval '
        [Dir, Direction] = init:get_plain_arguments(),
        Name = "peers-" ++ Direction ++ ".json",
        {ok, [Settings]} = file:consult(filename:join(Dir, "sys-" ++ Direction ++ ".config")),
        Bootstrap = maps:from_list(proplists:get_value(opendsc, Settings)),
        {ok, Data} = file:read_file(filename:join(Dir, Name)),
        Context = (maps:with([listener_catalogue, legacy_inbound_listener_map],
            case opendsc_config_schema:bootstrap_global(
                Bootstrap, maps:get(<<"global">>, json:decode(Data))) of
                {ok, Validated} -> Validated;
                {error, Reason} -> error(Reason)
            end))#{source => seed},
        {ok, #{peers := Peers}, _} = opendsc_config_schema:decode(Data, Context),
        [MME, HSS, Alternate] = Peers,
        case Direction of
            "mme-outbound" ->
                outbound = maps:get(direction, MME),
                3901 = maps:get(port, MME),
                0 = maps:get(local_port, MME),
                false = maps:is_key(listener_id, MME),
                inbound = maps:get(direction, HSS),
                inbound = maps:get(direction, Alternate);
            "mme-outbound-host-mismatch" ->
                outbound = maps:get(direction, MME),
                3901 = maps:get(port, MME),
                <<"wrong-mme.example.net">> = maps:get(origin_host, MME),
                <<"example.net">> = maps:get(origin_realm, MME);
            "mme-outbound-realm-mismatch" ->
                outbound = maps:get(direction, MME),
                3901 = maps:get(port, MME),
                <<"mme.example.net">> = maps:get(origin_host, MME),
                <<"wrong-example.net">> = maps:get(origin_realm, MME);
            "hss-outbound" ->
                inbound = maps:get(direction, MME),
                outbound = maps:get(direction, HSS),
                outbound = maps:get(direction, Alternate),
                [3902, 3903] = [maps:get(port, P) || P <- [HSS, Alternate]],
                [0, 0] = [maps:get(local_port, P) || P <- [HSS, Alternate]],
                false = maps:is_key(listener_id, HSS),
                false = maps:is_key(listener_id, Alternate)
        end,
        halt(0).
    ' -extra "$tmp/tcp" "$direction"
done
[[ "$(stat -c '%a' "$tmp/tcp/peers-mme-outbound.json")" == 600 ]]
[[ "$(stat -c '%a' "$tmp/tcp/sys-mme-outbound.config")" == 600 ]]
[[ "$(stat -c '%a' "$tmp/tcp/state-mme-outbound")" == 700 ]]
[[ "$(stat -c '%a' "$tmp/tcp/peers-mme-outbound-host-mismatch.json")" == 600 ]]
[[ "$(stat -c '%a' "$tmp/tcp/state-mme-outbound-realm-mismatch")" == 700 ]]

if INTEROP_ENV="$tmp/config" bash scripts/interop/render-config.sh "$tmp/tcp" >/dev/null 2>&1; then
    printf 'Renderer reused an existing configuration\n' >&2
    exit 1
fi
sed 's/^HSS_ALT_PORT=.*/HSS_ALT_PORT=3869/' "$tmp/config" >"$tmp/bad-config"
mkdir -m 700 "$tmp/invalid"
for mutation in 's/^TRANSPORT=.*/TRANSPORT=tcp/' \
    '/^HSS_SECONDARY_ADDR=/d' 's/^HSS_SECONDARY_ADDR=.*/HSS_SECONDARY_ADDR=192.0.2.30/'; do
    sed "$mutation" "$tmp/mh-config" >"$tmp/bad-config"
    if INTEROP_ENV="$tmp/bad-config" bash scripts/interop/render-config.sh "$tmp/invalid" \
        >/dev/null 2>&1; then
        printf 'Renderer accepted invalid multihoming configuration\n' >&2
        exit 1
    fi
done
sed 's/^HSS_ALT_PORT=.*/HSS_ALT_PORT=3869/' "$tmp/config" >"$tmp/bad-config"
if INTEROP_ENV="$tmp/bad-config" bash scripts/interop/render-config.sh "$tmp/invalid" >/dev/null 2>&1; then
    printf 'Renderer accepted duplicate listener ports\n' >&2
    exit 1
fi
sed 's/^HSS_ALT_REALM=.*/HSS_ALT_REALM=other.example.net/' "$tmp/config" >"$tmp/bad-config"
if INTEROP_ENV="$tmp/bad-config" bash scripts/interop/render-config.sh "$tmp/invalid" >/dev/null 2>&1; then
    printf 'Renderer accepted an alternate HSS in another realm\n' >&2
    exit 1
fi
sed '/^MME_REMOTE_PORT=/d' "$tmp/config" >"$tmp/bad-config"
if INTEROP_ENV="$tmp/bad-config" \
    bash scripts/interop/render-config.sh "$tmp/invalid" mme-outbound >/dev/null 2>&1; then
    printf 'Renderer accepted an outbound profile without its remote port\n' >&2
    exit 1
fi
rmdir "$tmp/invalid"
printf 'Interop renderer checks passed\n'

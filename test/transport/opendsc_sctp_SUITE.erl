-module(opendsc_sctp_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").
-include_lib("kernel/include/inet_sctp.hrl").
-export([all/0, init_per_suite/1, end_per_suite/1, init_per_testcase/2, end_per_testcase/2]).
-export([inbound_cer/1, outbound_cer/1, multihomed_inbound/1, wrong_remote_rejected/1, sctp_relay/1]).

-define(LOCAL, <<"127.0.0.1">>).
-define(REMOTE, <<"127.0.0.2">>).

all() -> [inbound_cer, outbound_cer, multihomed_inbound, wrong_remote_rejected, sctp_relay].

init_per_suite(Config) ->
    case {os:type(), opendsc_sctp_params:available()} of
        {{unix, linux}, true} -> Config;
        _ -> {skip, "SCTP is not available on this host"}
    end.
end_per_suite(_) -> ok.

init_per_testcase(_, C) ->
    Context = opendsc_alarm_disk_test_support:start_ct_service(),
    [{ct_service, Context} | C].
end_per_testcase(_, C) ->
    opendsc:stop(),
    opendsc_alarm_disk_test_support:stop_ct_service(proplists:get_value(ct_service, C)).

inbound_cer(Config) ->
    Port = start_opendsc(Config, [inbound_peer([?REMOTE], [?LOCAL])], [?LOCAL]),
    {ok, S} = gen_sctp:open([{ip, {127, 0, 0, 2}}, {active, false}, binary]),
    {ok, Assoc} = gen_sctp:connect(S, {127, 0, 0, 1}, Port, [{active, false}]),
    ok = gen_sctp:send(S, Assoc, 0, cer()),
    ?assertEqual(2001, result_code(recv(S))),
    gen_sctp:close(S).

multihomed_inbound(Config) ->
    Port = start_opendsc(
        Config, [inbound_peer([?REMOTE, <<"127.0.0.3">>], [?LOCAL, <<"127.0.0.4">>])], [
            ?LOCAL, <<"127.0.0.4">>
        ]
    ),
    {ok, S} = gen_sctp:open([{ip, {127, 0, 0, 2}}, {ip, {127, 0, 0, 3}}, {active, false}, binary]),
    {ok, Assoc} = gen_sctp:connect(S, {127, 0, 0, 1}, Port, [{active, false}]),
    ok = gen_sctp:send(S, Assoc, 0, cer()),
    ?assertEqual(2001, result_code(recv(S))),
    gen_sctp:close(S).

wrong_remote_rejected(Config) ->
    Port = start_opendsc(Config, [inbound_peer([<<"127.0.0.9">>], [?LOCAL])], [?LOCAL]),
    {ok, S} = gen_sctp:open([{ip, {127, 0, 0, 2}}, {active, false}, binary]),
    {ok, Assoc} = gen_sctp:connect(S, {127, 0, 0, 1}, Port, [{active, false}]),
    ok = gen_sctp:send(S, Assoc, 0, cer()),
    ?assertEqual(3010, result_code(recv(S))),
    gen_sctp:close(S).

sctp_relay(Config) ->
    Mme = (inbound_peer([?REMOTE], [?LOCAL]))#{
        <<"id">> => <<"mme">>, <<"origin_host">> => <<"mme.example.net">>
    },
    Hss = (inbound_peer([<<"127.0.0.3">>], [?LOCAL]))#{
        <<"id">> => <<"hss">>, <<"origin_host">> => <<"hss.example.net">>
    },
    Route = #{<<"realm">> => <<"home.example.net">>, <<"peer_id">> => <<"hss">>},
    Port = start_opendsc(Config, [Mme, Hss], [?LOCAL], [Route]),
    {SM, AM} = client({127, 0, 0, 2}, Port, <<"mme.example.net">>),
    {SH, AH} = client({127, 0, 0, 3}, Port, <<"hss.example.net">>),
    ok = gen_sctp:send(SM, AM, 0, relay_request(123, 456)),
    {ok, #diameter_packet{header = FH} = Forward} = recv_on(SH, AH),
    ?assertNotEqual(123, FH#diameter_header.hop_by_hop_id),
    ?assertEqual(456, FH#diameter_header.end_to_end_id),
    Answer = Forward#diameter_packet{
        header = FH#diameter_header{is_request = false},
        avps = Forward#diameter_packet.avps ++ [avp(268, <<2001:32>>)]
    },
    ok = gen_sctp:send(SH, AH, 0, encode(Answer)),
    {ok, #diameter_packet{header = RH}} = recv_on(SM, AM),
    ?assertEqual(123, RH#diameter_header.hop_by_hop_id),
    ?assertEqual(456, RH#diameter_header.end_to_end_id),
    ?assertEqual(false, RH#diameter_header.is_request),
    gen_sctp:close(SH),
    timer:sleep(500),
    ok = gen_sctp:send(SM, AM, 0, relay_request(124, 457)),
    {ok, #diameter_packet{header = EH, msg = Msg}} = recv_on(SM, AM),
    ?assertEqual(124, EH#diameter_header.hop_by_hop_id),
    ?assertEqual(true, EH#diameter_header.is_error),
    ?assert(lists:member(result_code(Msg), [3002, 3003])),
    gen_sctp:close(SM).

client(Ip, Port, Host) ->
    {ok, S} = gen_sctp:open([{ip, Ip}, {active, false}, binary]),
    {ok, Assoc} = gen_sctp:connect(S, {127, 0, 0, 1}, Port, [{active, false}]),
    CER = [
        'CER',
        {'Origin-Host', Host},
        {'Origin-Realm', <<"example.net">>},
        {'Host-IP-Address', [Ip]},
        {'Vendor-Id', 10415},
        {'Product-Name', <<"test">>},
        {'Auth-Application-Id', [16777251]}
    ],
    ok = gen_sctp:send(S, Assoc, 0, opendsc_test_peer:packet(CER)),
    ?assertEqual(2001, result_code(recv(S))),
    {S, Assoc#sctp_assoc_change.assoc_id}.

relay_request(Hop, End) ->
    encode(#diameter_packet{
        header = #diameter_header{
            version = 1,
            cmd_code = 316,
            application_id = 16777251,
            hop_by_hop_id = Hop,
            end_to_end_id = End,
            is_request = true,
            is_proxiable = true,
            is_error = false,
            is_retransmitted = false
        },
        avps = [
            avp(263, <<"synthetic-session">>),
            avp(264, <<"origin.example.net">>),
            avp(296, <<"example.net">>),
            avp(283, <<"home.example.net">>)
        ]
    }).

avp(Code, Data) -> #diameter_avp{code = Code, data = Data, is_mandatory = true}.

encode(#diameter_packet{header = H, avps = As}) ->
    #diameter_packet{bin = Bin} = diameter_codec:encode(diameter_gen_relay, [H | As]),
    Bin.

outbound_cer(Config) ->
    {ok, L} = gen_sctp:open([{ip, {127, 0, 0, 2}}, {port, 0}, {active, false}, binary]),
    ok = gen_sctp:listen(L, true),
    {ok, Port} = inet:port(L),
    Peer = outbound_peer(Port),
    start_opendsc(Config, [Peer], []),
    {ok, Assoc} = accept(L),
    {ok, #diameter_packet{header = H}} = recv_on(L, Assoc),
    ok = gen_sctp:send(L, Assoc, 0, cea(H)),
    gen_sctp:close(L).

start_opendsc(Config, Peers, Listeners) ->
    start_opendsc(Config, Peers, Listeners, []).

start_opendsc(Config, Peers, Listeners, Routes) ->
    _ = application:load(opendsc),
    File = filename:join(?config(priv_dir, Config), "peers.json"),
    ok = file:write_file(File, json:encode(#{<<"peers">> => Peers, <<"routes">> => Routes})),
    {ok, Probe} = gen_sctp:open([{ip, {127, 0, 0, 1}}, {port, 0}]),
    {ok, Port} = inet:port(Probe),
    ok = gen_sctp:close(Probe),
    lists:foreach(
        fun({K, V}) -> ok = application:set_env(opendsc, K, V) end,
        [
            {origin_host, <<"opendsc.example.net">>},
            {origin_realm, <<"example.net">>},
            {listen_address, <<"127.0.0.1">>},
            {listen_port, Port + 1},
            {sctp_listeners, [#{addresses => Listeners, port => Port} || Listeners =/= []]},
            {peers_file, File},
            {vendor_id, 10415},
            {tw_ms, 6000},
            {tc_ms, 1000},
            {capx_timeout_ms, 1000},
            {dpa_timeout_ms, 200}
        ]
    ),
    ?assertEqual(ok, opendsc:start()),
    Port.

inbound_peer(Remote, Local) ->
    #{
        <<"id">> => <<"in">>,
        <<"origin_host">> => <<"in.example.net">>,
        <<"origin_realm">> => <<"example.net">>,
        <<"direction">> => <<"inbound">>,
        <<"transport">> => <<"sctp">>,
        <<"addresses">> => Remote,
        <<"local_addresses">> => Local
    }.

outbound_peer(Port) ->
    #{
        <<"id">> => <<"out">>,
        <<"origin_host">> => <<"out.example.net">>,
        <<"origin_realm">> => <<"example.net">>,
        <<"direction">> => <<"outbound">>,
        <<"transport">> => <<"sctp">>,
        <<"addresses">> => [?REMOTE],
        <<"local_addresses">> => [?LOCAL],
        <<"port">> => Port
    }.

cer() ->
    opendsc_test_peer:cer(<<"in.example.net">>, <<"example.net">>, {127, 0, 0, 2}).

cea(H) ->
    opendsc_test_peer:answer(
        H,
        'CEA',
        [
            {'Result-Code', 2001},
            {'Origin-Host', <<"out.example.net">>},
            {'Origin-Realm', <<"example.net">>},
            {'Host-IP-Address', [{127, 0, 0, 2}]},
            {'Vendor-Id', 10415},
            {'Product-Name', <<"test">>},
            {'Auth-Application-Id', [16#FFFFFFFF]}
        ]
    ).

accept(L) ->
    case gen_sctp:recv(L, 5000) of
        {ok, {_, _, _, #sctp_assoc_change{state = comm_up, assoc_id = Id}}} -> {ok, Id};
        {ok, _} -> accept(L);
        Error -> Error
    end.

recv_on(S, Assoc) ->
    case gen_sctp:recv(S, 5000) of
        {ok, {_, _, _, Data}} when is_binary(Data) ->
            {ok, diameter_codec:decode(diameter_gen_base_rfc6733, Data)};
        {ok, _} ->
            recv_on(S, Assoc);
        Error ->
            Error
    end.

recv(S) ->
    {ok, #diameter_packet{msg = Msg}} = recv_on(S, undefined),
    Msg.

result_code(Msg) -> diameter_gen_base_rfc6733:'#get-'('Result-Code', Msg).

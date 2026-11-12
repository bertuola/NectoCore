-module(opendsc_sctp_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").
-include_lib("kernel/include/inet_sctp.hrl").
-export([all/0, init_per_suite/1, end_per_suite/1, init_per_testcase/2, end_per_testcase/2]).
-export([
    inbound_cer/1,
    wildcard_inbound/1,
    outbound_cer/1,
    multihomed_inbound/1,
    wrong_remote_rejected/1,
    sctp_relay/1,
    runtime_multihomed_peers/1,
    parameter_alarm_candidate_isolation/1,
    parameter_alarm_added_and_removed/1,
    parameter_alarm_transport_change/1,
    parameter_alarm_at_startup/1,
    parameter_alarm_delivery_retry/1,
    parameter_alarm_store_restart/1
]).

-define(LOCAL, <<"127.0.0.1">>).
-define(REMOTE, <<"127.0.0.2">>).

all() ->
    [
        inbound_cer,
        wildcard_inbound,
        outbound_cer,
        multihomed_inbound,
        wrong_remote_rejected,
        sctp_relay,
        runtime_multihomed_peers,
        parameter_alarm_candidate_isolation,
        parameter_alarm_added_and_removed,
        parameter_alarm_transport_change,
        parameter_alarm_at_startup,
        parameter_alarm_delivery_retry,
        parameter_alarm_store_restart
    ].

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
    ok = opendsc_config:test_hook(undefined),
    opendsc:stop(),
    case erase(sctp_state_root) of
        undefined ->
            ok;
        Root ->
            _ = file:del_dir_r(Root),
            ok
    end,
    opendsc_alarm_disk_test_support:stop_ct_service(proplists:get_value(ct_service, C)).

parameter_alarm_candidate_isolation(Config) ->
    In = inbound_peer([?REMOTE], [?LOCAL]),
    start_opendsc(Config, [In], [?LOCAL]),
    {ok, #{version := Before}} = opendsc_config:snapshot(),
    Bad = inconsistent_document(In),
    ?assertNot(parameter_alarm(<<"in">>)),
    ?assertMatch(
        {error, #{outcome := rolled_back, version := Before}},
        held_alarm_apply(Before, Bad, {error, injected_failure}, false)
    ),
    ?assertNot(parameter_alarm(<<"in">>)),
    {ok, #{version := BadVersion}} = held_alarm_apply(Before, Bad, continue, false),
    ?assert(parameter_alarm(<<"in">>)),
    Good = sctp_document([In]),
    ?assertMatch(
        {error, #{outcome := rolled_back, version := BadVersion}},
        held_alarm_apply(BadVersion, Good, {error, injected_failure}, true)
    ),
    ?assert(parameter_alarm(<<"in">>)),
    {ok, _} = held_alarm_apply(BadVersion, Good, continue, true),
    ?assertNot(parameter_alarm(<<"in">>)).

parameter_alarm_added_and_removed(Config) ->
    Port = start_opendsc(Config, [], [?LOCAL]),
    In = inbound_peer([?REMOTE], [?LOCAL]),
    Bad = inconsistent_document(In),
    {ok, #{version := Before}} = opendsc_config:snapshot(),
    {ok, Occupied} = gen_sctp:open([
        {ip, {127, 0, 0, 1}}, {port, Port}, {active, false}, binary
    ]),
    try
        ok = gen_sctp:listen(Occupied, true),
        ?assertMatch(
            {error, #{outcome := rolled_back, version := Before}},
            opendsc_config:apply(Before, Bad)
        ),
        ?assertNot(parameter_alarm(<<"in">>))
    after
        ok = gen_sctp:close(Occupied)
    end,
    {ok, #{version := Added}} = opendsc_config:apply(Before, Bad),
    ?assert(parameter_alarm(<<"in">>)),
    {ok, _} = opendsc_config:apply(Added, sctp_document([])),
    ?assertNot(parameter_alarm(<<"in">>)),
    ?assertEqual(
        {error, invalid_alarm},
        opendsc_alarm:raise(
            sctp_parameters_inconsistent, {peer, <<"in">>}, warning,
            #{reason => sctp_parameters_inconsistent}
        )
    ).

parameter_alarm_transport_change(Config) ->
    In = inbound_peer([?REMOTE], [?LOCAL]),
    start_opendsc(Config, [In], [?LOCAL]),
    {ok, #{version := Before}} = opendsc_config:snapshot(),
    {ok, #{version := BadVersion}} = opendsc_config:apply(Before, inconsistent_document(In)),
    ?assert(parameter_alarm(<<"in">>)),
    Tcp = #{
        <<"id">> => <<"in">>,
        <<"origin_host">> => <<"in.example.net">>,
        <<"origin_realm">> => <<"example.net">>,
        <<"direction">> => <<"outbound">>,
        <<"transport">> => <<"tcp">>,
        <<"address">> => ?REMOTE,
        <<"local_address">> => ?LOCAL,
        <<"port">> => 9
    },
    {ok, _} = opendsc_config:apply(BadVersion, sctp_document([Tcp])),
    ?assertNot(parameter_alarm(<<"in">>)).

parameter_alarm_at_startup(Config) ->
    In = (inbound_peer([?REMOTE], [?LOCAL]))#{<<"sctp_parameters">> => <<"inconsistent">>},
    start_opendsc(Config, [In], [?LOCAL], [], inconsistent_sets()),
    ?assert(parameter_alarm(<<"in">>)).

parameter_alarm_delivery_retry(Config) ->
    _ = application:load(opendsc),
    Previous = application:get_env(opendsc, config_persist_retry_ms),
    ok = application:set_env(opendsc, config_persist_retry_ms, 50),
    try
        In = inbound_peer([?REMOTE], [?LOCAL]),
        start_opendsc(Config, [In], [?LOCAL]),
        {ok, #{version := Before}} = opendsc_config:snapshot(),
        Bad = inconsistent_document(In),
        Good = sctp_document([In]),
        {ok, #{version := BadVersion}} = without_alarm(fun() ->
            opendsc_config:apply(Before, Bad)
        end),
        await_parameter_alarm(true, erlang:monotonic_time(millisecond) + 5000),
        {ok, #{version := GoodVersion}} = without_alarm(fun() ->
            opendsc_config:apply(BadVersion, Good)
        end),
        await_parameter_alarm(false, erlang:monotonic_time(millisecond) + 5000),
        {ok, #{version := LatestGood}} = without_alarm(fun() ->
            {ok, #{version := NextBad}} = opendsc_config:apply(GoodVersion, Bad),
            ?assertMatch(
                #{action := raise},
                maps:get(
                    {sctp_parameters_inconsistent, <<"in">>},
                    maps:get(alarm_pending, sys:get_state(opendsc_config))
                )
            ),
            Result = opendsc_config:apply(NextBad, Good),
            ?assertMatch(
                #{action := clear},
                maps:get(
                    {sctp_parameters_inconsistent, <<"in">>},
                    maps:get(alarm_pending, sys:get_state(opendsc_config))
                )
            ),
            Result
        end),
        await_parameter_delivery(erlang:monotonic_time(millisecond) + 5000),
        ?assertNot(parameter_alarm(<<"in">>)),
        without_alarm(fun() ->
            {ok, #{version := NextBad}} = opendsc_config:apply(LatestGood, Bad),
            {ok, _} = opendsc_config:apply(NextBad, sctp_document([])),
            ?assertMatch(
                #{action := clear},
                maps:get(
                    {sctp_parameters_inconsistent, <<"in">>},
                    maps:get(alarm_pending, sys:get_state(opendsc_config))
                )
            )
        end),
        await_parameter_delivery(erlang:monotonic_time(millisecond) + 5000),
        ?assertNot(parameter_alarm(<<"in">>))
    after
        case Previous of
            {ok, Value} -> ok = application:set_env(opendsc, config_persist_retry_ms, Value);
            undefined -> ok = application:unset_env(opendsc, config_persist_retry_ms)
        end
    end.

parameter_alarm_store_restart(Config) ->
    _ = application:load(opendsc),
    Previous = application:get_env(opendsc, config_persist_retry_ms),
    ok = application:set_env(opendsc, config_persist_retry_ms, 50),
    try
        In = inbound_peer([?REMOTE], [?LOCAL]),
        start_opendsc(Config, [In], [?LOCAL]),
        {ok, #{version := Before}} = opendsc_config:snapshot(),
        {ok, _} = opendsc_config:apply(Before, inconsistent_document(In)),
        ?assert(parameter_alarm(<<"in">>)),
        Store = whereis(opendsc_alarm_store),
        Monitor = monitor(process, Store),
        exit(Store, kill),
        receive
            {'DOWN', Monitor, process, Store, killed} -> ok
        after 5000 -> error(alarm_store_stop_timeout)
        end,
        await_parameter_alarm(true, erlang:monotonic_time(millisecond) + 5000)
    after
        case Previous of
            {ok, Value} -> ok = application:set_env(opendsc, config_persist_retry_ms, Value);
            undefined -> ok = application:unset_env(opendsc, config_persist_retry_ms)
        end
    end.

without_alarm(Fun) ->
    Pid = whereis(opendsc_alarm),
    ?assert(is_pid(Pid)),
    true = unregister(opendsc_alarm),
    try
        Fun()
    after
        true = register(opendsc_alarm, Pid)
    end.

await_parameter_alarm(Expected, Deadline) ->
    case parameter_alarm(<<"in">>) of
        Expected ->
            ok;
        Actual ->
            case erlang:monotonic_time(millisecond) < Deadline of
                true ->
                    timer:sleep(20),
                    await_parameter_alarm(Expected, Deadline);
                false ->
                    error({parameter_alarm_timeout, Expected, Actual})
            end
    end.

await_parameter_delivery(Deadline) ->
    Pending = maps:get(alarm_pending, sys:get_state(opendsc_config)),
    case maps:is_key({sctp_parameters_inconsistent, <<"in">>}, Pending) of
        false ->
            ok;
        true ->
            case erlang:monotonic_time(millisecond) < Deadline of
                true ->
                    timer:sleep(20),
                    await_parameter_delivery(Deadline);
                false ->
                    error(parameter_alarm_delivery_timeout)
            end
    end.

inconsistent_document(Peer) ->
    (sctp_document([Peer#{<<"sctp_parameters">> => <<"inconsistent">>}]))#{
        <<"sctp_parameter_sets">> => inconsistent_sets()
    }.

inconsistent_sets() ->
    #{<<"inconsistent">> => #{<<"path_max_retrans">> => 3, <<"assoc_max_retrans">> => 10}}.

parameter_alarm(Id) ->
    case opendsc_alarm:active() of
        {error, unavailable} ->
            unavailable;
        Alarms ->
            lists:any(
                fun
                    (#{key := {sctp_parameters_inconsistent, {peer, Id0}}, severity := warning}) ->
                        Id0 =:= Id;
                    (_) ->
                        false
                end,
                Alarms
            )
    end.

held_alarm_apply(Version, Document, Decision, ExpectedAlarm) ->
    Parent = self(),
    Token = make_ref(),
    ok = opendsc_config:test_hook(fun
        (before_commit, _) ->
            Parent ! {parameter_alarm_gate, Token, self()},
            receive
                {parameter_alarm_release, Token} -> Decision
            after 10000 -> error(parameter_alarm_gate_timeout)
            end;
        (_, _) ->
            continue
    end),
    Worker = spawn(fun() ->
        Parent ! {parameter_alarm_applied, Token, self(), opendsc_config:apply(Version, Document)}
    end),
    Gate =
        receive
            {parameter_alarm_gate, Token, Pid} -> Pid
        after 10000 -> error(parameter_alarm_gate_not_reached)
        end,
    try
        ?assertEqual(ExpectedAlarm, parameter_alarm(<<"in">>))
    after
        Gate ! {parameter_alarm_release, Token},
        ok = opendsc_config:test_hook(undefined)
    end,
    receive
        {parameter_alarm_applied, Token, Worker, Result} -> Result
    after 10000 -> error(parameter_alarm_apply_timeout)
    end.

inbound_cer(Config) ->
    Port = start_opendsc(Config, [inbound_peer([?REMOTE], [?LOCAL])], [?LOCAL]),
    {ok, S} = gen_sctp:open([{ip, {127, 0, 0, 2}}, {active, false}, binary]),
    {ok, Assoc} = gen_sctp:connect(S, {127, 0, 0, 1}, Port, [{active, false}]),
    ok = gen_sctp:send(S, Assoc, 0, cer()),
    ?assertEqual(2001, result_code(recv(S))),
    gen_sctp:close(S).

wildcard_inbound(Config) ->
    Port = start_opendsc(
        Config, [inbound_peer([?REMOTE], [<<"0.0.0.0">>])], [<<"0.0.0.0">>]
    ),
    {ok, S} = gen_sctp:open([{ip, {127, 0, 0, 2}}, {active, false}, binary]),
    try
        {ok, Assoc} = gen_sctp:connect(S, {127, 0, 0, 1}, Port, [{active, false}]),
        ok = gen_sctp:send(S, Assoc, 0, cer()),
        ?assertEqual(2001, result_code(recv(S)))
    after
        ok = gen_sctp:close(S)
    end.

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

runtime_multihomed_peers(Config) ->
    Local = [?LOCAL, <<"127.0.0.4">>],
    In = inbound_peer([?REMOTE, <<"127.0.0.5">>], Local),
    Other = (inbound_peer([<<"127.0.0.3">>, <<"127.0.0.6">>], Local))#{
        <<"id">> => <<"other">>,
        <<"origin_host">> => <<"other.example.net">>,
        <<"listener_id">> => <<"sctp2">>
    },
    Port = start_opendsc(Config, [In, Other], Local),
    {SI, AI} = multihomed_client(
        [{127, 0, 0, 2}, {127, 0, 0, 5}], Port, <<"in.example.net">>
    ),
    try
        {SO, AO} = multihomed_client(
            [{127, 0, 0, 3}, {127, 0, 0, 6}], Port + 2, <<"other.example.net">>
        ),
        try
            await_live_connections(2, erlang:monotonic_time(millisecond) + 5000),
            Stable = sctp_listener(Port + 2),
            {ok, #{version := Before}} = opendsc_config:snapshot(),
            Parent = self(),
            spawn_link(fun() ->
                Parent ! {sctp_removed, opendsc_config:apply(Before, sctp_document([Other]))}
            end),
            {ok, #diameter_packet{header = DH, msg = DPR}} = recv_on(SI, AI),
            ?assertEqual(282, DH#diameter_header.cmd_code),
            ?assertEqual(2, diameter_gen_base_rfc6733:'#get-'('Disconnect-Cause', DPR)),
            ok = gen_sctp:send(
                SI,
                AI,
                0,
                opendsc_test_peer:answer(DH, 'DPA', [
                    {'Result-Code', 2001},
                    {'Origin-Host', <<"in.example.net">>},
                    {'Origin-Realm', <<"example.net">>}
                ])
            ),
            Removed =
                receive
                    {sctp_removed, {ok, #{version := Version}}} -> Version
                after 5000 -> ct:fail(sctp_removal_timeout)
                end,
            ?assertEqual(Stable, sctp_listener(Port + 2)),
            watchdog(SO, AO, <<"other.example.net">>),
            Replacement = In#{
                <<"id">> => <<"replacement">>,
                <<"origin_host">> => <<"replacement.example.net">>,
                <<"sctp_parameters">> => <<"tuned">>
            },
            Candidate = (sctp_document([Replacement, Other]))#{
                <<"sctp_parameter_sets">> => #{
                    <<"tuned">> => #{<<"heartbeat_ms">> => 5000}
                }
            },
            {ok, Occupied} = gen_sctp:open([
                {ip, {127, 0, 0, 1}},
                {ip, {127, 0, 0, 4}},
                {port, Port},
                {active, false},
                binary
            ]),
            try
                ok = gen_sctp:listen(Occupied, true),
                ?assertMatch(
                    {error, #{outcome := rolled_back, version := Removed}},
                    opendsc_config:apply(Removed, Candidate)
                ),
                ?assertEqual(Stable, sctp_listener(Port + 2)),
                watchdog(SO, AO, <<"other.example.net">>)
            after
                gen_sctp:close(Occupied)
            end,
            ?assertMatch({ok, #{outcome := applied}}, opendsc_config:apply(Removed, Candidate)),
            ?assertEqual(Stable, sctp_listener(Port + 2)),
            {_, ReplacementOptions} = sctp_listener(Port),
            {_, OtherOptions} = Stable,
            ?assertMatch(
                #sctp_paddrparams{hbinterval = 5000},
                proplists:get_value(sctp_peer_addr_params, ReplacementOptions)
            ),
            ?assertMatch(
                #sctp_paddrparams{hbinterval = 30000},
                proplists:get_value(sctp_peer_addr_params, OtherOptions)
            ),
            ?assertEqual(
                [{127, 0, 0, 1}, {127, 0, 0, 4}],
                proplists:get_all_values(ip, ReplacementOptions)
            ),
            {SR, AR} = multihomed_client(
                [{127, 0, 0, 2}, {127, 0, 0, 5}], Port, <<"replacement.example.net">>
            ),
            try
                watchdog(SR, AR, <<"replacement.example.net">>),
                [Owner] = opendsc_registry:routing_owners(<<"replacement">>),
                Context = opendsc_registry:routing_context(Owner),
                ?assertEqual(
                    lists:sort([{127, 0, 0, 1}, {127, 0, 0, 4}]),
                    lists:sort(maps:get(sctp_local_addresses, Context))
                ),
                ?assertEqual(
                    lists:sort([{127, 0, 0, 2}, {127, 0, 0, 5}]),
                    lists:sort(maps:get(sctp_remote_addresses, Context))
                ),
                watchdog(SO, AO, <<"other.example.net">>)
            after
                gen_sctp:close(SR)
            end
        after
            gen_sctp:close(SO)
        end
    after
        gen_sctp:close(SI)
    end.

sctp_document(Peers) ->
    #{<<"schema_version">> => 2, <<"peers">> => Peers, <<"routes">> => []}.

sctp_listener(Port) ->
    [Listener] = [
        {proplists:get_value(ref, Transport), Options}
     || Transport <- diameter:service_info(opendsc, transport),
        proplists:get_value(type, Transport) =:= listen,
        Options <- [
            proplists:get_value(
                transport_config, proplists:get_value(options, Transport)
            )
        ],
        proplists:get_value(port, Options) =:= Port
    ],
    Listener.

watchdog(Socket, Assoc, Host) ->
    ok = gen_sctp:send(
        Socket,
        Assoc,
        0,
        opendsc_test_peer:packet([
            'DWR', {'Origin-Host', Host}, {'Origin-Realm', <<"example.net">>}
        ])
    ),
    {ok, #diameter_packet{header = Header, msg = Answer}} = recv_on(Socket, Assoc),
    ?assertEqual(280, Header#diameter_header.cmd_code),
    ?assertEqual(false, Header#diameter_header.is_request),
    ?assertEqual(2001, result_code(Answer)).

multihomed_client(Addresses, Port, Host) ->
    {ok, Socket} = gen_sctp:open(
        [{ip, Ip} || Ip <- Addresses] ++ [{active, false}, binary]
    ),
    {ok, Assoc} = gen_sctp:connect(Socket, {127, 0, 0, 1}, Port, [{active, false}]),
    ok = gen_sctp:send(
        Socket,
        Assoc,
        0,
        opendsc_test_peer:packet([
            'CER',
            {'Origin-Host', Host},
            {'Origin-Realm', <<"example.net">>},
            {'Host-IP-Address', Addresses},
            {'Vendor-Id', 10415},
            {'Product-Name', <<"test">>},
            {'Auth-Application-Id', [16777251]}
        ])
    ),
    ?assertEqual(2001, result_code(recv(Socket))),
    {Socket, Assoc#sctp_assoc_change.assoc_id}.

sctp_relay(Config) ->
    Mme = (inbound_peer([?REMOTE], [?LOCAL]))#{
        <<"id">> => <<"mme">>, <<"origin_host">> => <<"mme.example.net">>
    },
    Hss = (inbound_peer([<<"127.0.0.3">>], [?LOCAL]))#{
        <<"id">> => <<"hss">>,
        <<"origin_host">> => <<"hss.example.net">>,
        <<"listener_id">> => <<"sctp2">>
    },
    Route = #{<<"realm">> => <<"home.example.net">>, <<"peer_id">> => <<"hss">>},
    Port = start_opendsc(Config, [Mme, Hss], [?LOCAL], [Route]),
    {SM, AM} = client({127, 0, 0, 2}, Port, <<"mme.example.net">>),
    {SH, AH} = client({127, 0, 0, 3}, Port + 2, <<"hss.example.net">>),
    await_live_connections(2, erlang:monotonic_time(millisecond) + 5000),
    await_dispatch_ready(erlang:monotonic_time(millisecond) + 5000),
    ok = gen_sctp:send(SM, AM, 0, relay_request(123, 456)),
    {ok, #diameter_packet{header = FH} = Forward} = recv_relay_request(SH, AH),
    ?assertEqual(316, FH#diameter_header.cmd_code),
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
    start_opendsc(Config, Peers, Listeners, Routes, #{}).

start_opendsc(_Config, Peers, Listeners, Routes, ParameterSets) ->
    _ = application:load(opendsc),
    StateRoot = "/tmp/opendsc-sctp-state-" ++ integer_to_list(erlang:unique_integer([positive])),
    ok = file:make_dir(StateRoot),
    ok = file:change_mode(StateRoot, 8#700),
    StateDir = filename:join(StateRoot, "state"),
    ok = file:make_dir(StateDir),
    ok = file:change_mode(StateDir, 8#700),
    put(sctp_state_root, StateRoot),
    File = filename:join(StateRoot, "peers.json"),
    ok = file:write_file(
        File,
        json:encode(#{
            <<"schema_version">> => 2,
            <<"peers">> => Peers,
            <<"routes">> => Routes,
            <<"sctp_parameter_sets">> => ParameterSets
        })
    ),
    ok = file:change_mode(File, 8#600),
    ListenerIds = [maps:get(<<"listener_id">>, P, <<>>) || P <- Peers],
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
            {sctp_listeners,
                [#{id => <<"sctp1">>, addresses => Listeners, port => Port} || Listeners =/= []] ++
                    [
                        #{id => <<"sctp2">>, addresses => Listeners, port => Port + 2}
                     || Listeners =/= [], lists:member(<<"sctp2">>, ListenerIds)
                    ]},
            {peers_file, File},
            {config_state_dir, StateDir},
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
        <<"local_addresses">> => Local,
        <<"listener_id">> => <<"sctp1">>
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

await_live_connections(Count, Deadline) ->
    Connections =
        case diameter:service_info(opendsc, connections) of
            undefined -> [];
            Current -> Current
        end,
    Live = [
        Connection
     || Connection <- Connections,
        {_, _, okay} <- [proplists:get_value(watchdog, Connection, {undefined, undefined, down})]
    ],
    case length(Live) >= Count of
        true ->
            ok;
        false ->
            case Deadline - erlang:monotonic_time(millisecond) of
                Remaining when Remaining > 0 ->
                    timer:sleep(min(20, Remaining)),
                    await_live_connections(Count, Deadline);
                _ ->
                    ct:fail({live_connections_not_ready, length(Live), Count})
            end
    end.

await_dispatch_ready(Deadline) ->
    case opendsc_config_guard:dispatch_allowed() of
        true ->
            ok;
        false ->
            case Deadline - erlang:monotonic_time(millisecond) of
                Remaining when Remaining > 0 ->
                    timer:sleep(min(20, Remaining)),
                    await_dispatch_ready(Deadline);
                _ ->
                    ct:fail(dispatch_not_ready)
            end
    end.

recv_relay_request(S, Assoc) ->
    case recv_on(S, Assoc) of
        {ok,
            #diameter_packet{
                header = #diameter_header{is_request = true, cmd_code = 316}
            } = Packet} ->
            {ok, Packet};
        {ok, #diameter_packet{
            header = #diameter_header{is_request = true, cmd_code = 280} = Header
        }} ->
            Dwa = #diameter_packet{
                header = Header#diameter_header{is_request = false},
                avps = [
                    avp(264, <<"hss.example.net">>),
                    avp(296, <<"example.net">>),
                    avp(268, <<2001:32>>)
                ]
            },
            ok = gen_sctp:send(S, Assoc, 0, encode(Dwa)),
            recv_relay_request(S, Assoc);
        {ok, #diameter_packet{header = Header}} ->
            ct:fail({unexpected_diameter_packet, Header#diameter_header.cmd_code});
        Error ->
            Error
    end.

result_code(Msg) -> diameter_gen_base_rfc6733:'#get-'('Result-Code', Msg).

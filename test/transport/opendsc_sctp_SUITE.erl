-module(opendsc_sctp_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").
-include_lib("kernel/include/inet_sctp.hrl").
-export([
    all/0,
    groups/0,
    init_per_suite/1,
    end_per_suite/1,
    init_per_group/2,
    end_per_group/2,
    init_per_testcase/2,
    end_per_testcase/2
]).
-export([
    inbound_cer/1,
    missing_bind_device/1,
    wildcard_inbound/1,
    outbound_cer/1,
    multihomed_inbound/1,
    wrong_remote_rejected/1,
    extra_remote_rejected/1,
    sctp_relay/1,
    sctp_hot_apply_routes/1,
    sctp_unsupported_application/1,
    sctp_destination_host_selection/1,
    sctp_concurrent_relay/1,
    mixed_tcp_to_sctp_relay/1,
    mixed_sctp_to_tcp_relay/1,
    sctp_timeout_failover/1,
    sctp_connection_failover/1,
    sctp_result_code_failover/1,
    runtime_multihomed_peers/1,
    parameter_alarm_candidate_isolation/1,
    parameter_alarm_added_and_removed/1,
    parameter_alarm_transport_change/1,
    parameter_alarm_at_startup/1,
    parameter_alarm_delivery_retry/1,
    parameter_alarm_store_restart/1,
    tcp_inbound_cer/1,
    tcp_outbound_cer/1,
    tcp_wrong_remote_rejected/1,
    tcp_missing_bind_device/1,
    netns_path_down_up/1,
    netns_vrf_bindings/1,
    netns_vrf_inbound_admission/1,
    netns_missing_bind_device/1
]).

-define(LOCAL, <<"127.0.0.1">>).
-define(REMOTE, <<"127.0.0.2">>).

all() ->
    Groups = [{group, tcp}, {group, sctp}],
    case os:getenv("OPENDSC_RUN_NETNS") of
        "1" -> Groups ++ [{group, netns}];
        _ -> Groups
    end.

groups() ->
    [
        {tcp, [], [
            tcp_inbound_cer,
            tcp_outbound_cer,
            tcp_wrong_remote_rejected,
            tcp_missing_bind_device
        ]},
        {sctp, [], [
            inbound_cer,
            missing_bind_device,
            wildcard_inbound,
            outbound_cer,
            multihomed_inbound,
            wrong_remote_rejected,
            extra_remote_rejected,
            sctp_relay,
            sctp_hot_apply_routes,
            sctp_unsupported_application,
            sctp_destination_host_selection,
            sctp_concurrent_relay,
            mixed_tcp_to_sctp_relay,
            mixed_sctp_to_tcp_relay,
            sctp_timeout_failover,
            sctp_connection_failover,
            sctp_result_code_failover,
            runtime_multihomed_peers,
            parameter_alarm_candidate_isolation,
            parameter_alarm_added_and_removed,
            parameter_alarm_transport_change,
            parameter_alarm_at_startup,
            parameter_alarm_delivery_retry,
            parameter_alarm_store_restart
        ]},
        {netns, [], [
            netns_path_down_up,
            netns_vrf_bindings,
            netns_vrf_inbound_admission,
            netns_missing_bind_device
        ]}
    ].

init_per_suite(Config) ->
    Config.
end_per_suite(_) -> ok.

init_per_group(sctp, Config) ->
    case {os:type(), opendsc_sctp_params:available()} of
        {{unix, linux}, true} -> Config;
        _ -> {skip, "SCTP is not available on this host"}
    end;
init_per_group(netns, Config) ->
    case {os:type(), opendsc_sctp_params:available()} of
        {{unix, linux}, true} ->
            case {os:getenv("OPENDSC_RUN_NETNS"), os:cmd("id -u"), os:find_executable("ip")} of
                {"1", "0\n", IpPath} when is_list(IpPath) ->
                    setup_netns(IpPath, Config);
                {"1", _, _} ->
                    {skip, "the netns group requires root"};
                _ ->
                    {skip, "set OPENDSC_RUN_NETNS=1 to enable the netns group"}
            end;
        _ ->
            {skip, "SCTP is not available on this host"}
    end;
init_per_group(_, Config) ->
    Config.

end_per_group(netns, Config) ->
    cleanup_netns(Config);
end_per_group(_, _) ->
    ok.

setup_netns(IpPath, Config) ->
    Suffix = integer_to_list(erlang:unique_integer([positive]), 16),
    Netns = "opendsc-f8-" ++ Suffix,
    LocalVrf = "f8vl" ++ Suffix,
    LocalVrf2 = "f8v2" ++ Suffix,
    RemoteVrf = "f8vr" ++ Suffix,
    RemoteVrf2 = "f8r2" ++ Suffix,
    LocalIf0 = "f8l0" ++ Suffix,
    LocalIf1 = "f8l1" ++ Suffix,
    LocalIf2 = "f8l2" ++ Suffix,
    RemoteIf0 = "f8r0" ++ Suffix,
    RemoteIf1 = "f8r1" ++ Suffix,
    RemoteIf2 = "f8r2" ++ Suffix,
    Table = integer_to_list(10000 + erlang:unique_integer([positive]) rem 40000),
    Table2 = integer_to_list(50000 + erlang:unique_integer([positive]) rem 10000),
    NetnsConfig = [
        {netns_ip, IpPath},
        {netns_name, Netns},
        {netns_local_vrf, LocalVrf},
        {netns_local_vrf2, LocalVrf2},
        {netns_remote_vrf, RemoteVrf},
        {netns_remote_vrf2, RemoteVrf2},
        {netns_local_if0, LocalIf0},
        {netns_local_if1, LocalIf1},
        {netns_local_if2, LocalIf2},
        {netns_remote_addresses, [<<"198.18.0.2">>, <<"198.18.0.6">>]},
        {netns_local_addresses, [<<"198.18.0.1">>, <<"198.18.0.5">>]}
    ],
    Commands = [
        ["netns", "add", Netns],
        ["link", "add", LocalIf0, "type", "veth", "peer", "name", RemoteIf0],
        ["link", "set", RemoteIf0, "netns", Netns],
        ["link", "add", LocalIf1, "type", "veth", "peer", "name", RemoteIf1],
        ["link", "set", RemoteIf1, "netns", Netns],
        ["link", "add", LocalIf2, "type", "veth", "peer", "name", RemoteIf2],
        ["link", "set", RemoteIf2, "netns", Netns],
        ["link", "add", LocalVrf, "type", "vrf", "table", Table],
        ["link", "set", LocalVrf, "up"],
        ["link", "add", LocalVrf2, "type", "vrf", "table", Table2],
        ["link", "set", LocalVrf2, "up"],
        netns_ip(IpPath, Netns, ["link", "add", RemoteVrf, "type", "vrf", "table", Table]),
        netns_ip(IpPath, Netns, ["link", "set", RemoteVrf, "up"]),
        netns_ip(
            IpPath, Netns, ["link", "add", RemoteVrf2, "type", "vrf", "table", Table2]
        ),
        netns_ip(IpPath, Netns, ["link", "set", RemoteVrf2, "up"]),
        ["link", "set", LocalIf0, "master", LocalVrf],
        ["link", "set", LocalIf1, "master", LocalVrf],
        ["link", "set", LocalIf2, "master", LocalVrf2],
        netns_ip(IpPath, Netns, ["link", "set", RemoteIf0, "master", RemoteVrf]),
        netns_ip(IpPath, Netns, ["link", "set", RemoteIf1, "master", RemoteVrf]),
        netns_ip(IpPath, Netns, ["link", "set", RemoteIf2, "master", RemoteVrf2]),
        ["addr", "add", "198.18.0.1/30", "dev", LocalIf0],
        ["addr", "add", "198.18.0.5/30", "dev", LocalIf1],
        ["addr", "add", "198.18.0.1/30", "dev", LocalIf2],
        netns_ip(IpPath, Netns, ["addr", "add", "198.18.0.2/30", "dev", RemoteIf0]),
        netns_ip(IpPath, Netns, ["addr", "add", "198.18.0.6/30", "dev", RemoteIf1]),
        netns_ip(IpPath, Netns, ["addr", "add", "198.18.0.2/30", "dev", RemoteIf2]),
        ["link", "set", LocalIf0, "up"],
        ["link", "set", LocalIf1, "up"],
        ["link", "set", LocalIf2, "up"],
        netns_ip(IpPath, Netns, ["link", "set", RemoteIf0, "up"]),
        netns_ip(IpPath, Netns, ["link", "set", RemoteIf1, "up"]),
        netns_ip(IpPath, Netns, ["link", "set", RemoteIf2, "up"])
    ],
    case run_ip_commands(IpPath, Commands) of
        ok ->
            NetnsConfig ++ Config;
        {error, Reason} ->
            cleanup_netns(NetnsConfig),
            ct:fail({netns_setup_failed, Reason})
    end.

netns_ip(IpPath, Netns, Args) ->
    ["netns", "exec", Netns, IpPath | Args].

run_ip_commands(_, []) ->
    ok;
run_ip_commands(IpPath, [Args | Rest]) ->
    case run_ip(IpPath, Args) of
        ok -> run_ip_commands(IpPath, Rest);
        Error -> Error
    end.

run_ip(IpPath, Args) ->
    Port = open_port(
        {spawn_executable, IpPath},
        [binary, exit_status, stderr_to_stdout, use_stdio, {args, Args}]
    ),
    collect_ip_result(Port, <<>>).

collect_ip_result(Port, Output) ->
    receive
        {Port, {data, Data}} ->
            collect_ip_result(Port, <<Output/binary, Data/binary>>);
        {Port, {exit_status, 0}} ->
            ok;
        {Port, {exit_status, Status}} ->
            {error, {ip_failed, Status, Output}}
    after 10000 ->
        port_close(Port),
        {error, {ip_timeout, Output}}
    end.

cleanup_netns(Config) ->
    case proplists:get_value(netns_ip, Config) of
        undefined ->
            ok;
        IpPath ->
            cleanup_netns_commands(IpPath, [
                ["netns", "del", proplists:get_value(netns_name, Config)],
                ["link", "del", proplists:get_value(netns_local_if0, Config)],
                ["link", "del", proplists:get_value(netns_local_if1, Config)],
                ["link", "del", proplists:get_value(netns_local_if2, Config)],
                ["link", "del", proplists:get_value(netns_local_vrf, Config)],
                ["link", "del", proplists:get_value(netns_local_vrf2, Config)]
            ])
    end.

cleanup_netns_commands(_, []) ->
    ok;
cleanup_netns_commands(IpPath, [Command | Rest]) ->
    case run_ip(IpPath, Command) of
        ok ->
            cleanup_netns_commands(IpPath, Rest);
        Error ->
            ct:fail({netns_cleanup_failed, Command, Error})
    end.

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

tcp_inbound_cer(Config) ->
    Peer = #{
        <<"id">> => <<"in">>,
        <<"origin_host">> => <<"in.example.net">>,
        <<"origin_realm">> => <<"example.net">>,
        <<"direction">> => <<"inbound">>,
        <<"transport">> => <<"tcp">>,
        <<"listener_id">> => <<"tcp-primary">>,
        <<"address">> => ?REMOTE,
        <<"local_address">> => ?LOCAL
    },
    Port = start_opendsc(Config, [Peer], []),
    {ok, Socket} = gen_tcp:connect(
        {127, 0, 0, 1},
        Port + 1,
        [binary, {active, false}, {ip, {127, 0, 0, 2}}],
        5000
    ),
    try
        ok = gen_tcp:send(Socket, cer()),
        {ok, #diameter_packet{msg = Answer}} = opendsc_test_peer:recv(Socket, 5000),
        ?assertEqual(2001, result_code(Answer)),
        Dwr = opendsc_test_peer:packet([
            'DWR',
            {'Origin-Host', <<"in.example.net">>},
            {'Origin-Realm', <<"example.net">>}
        ]),
        ok = gen_tcp:send(Socket, Dwr),
        {ok, #diameter_packet{header = DwaHeader, msg = Dwa}} =
            opendsc_test_peer:recv(Socket, 5000),
        ?assertEqual(280, DwaHeader#diameter_header.cmd_code),
        ?assertEqual(false, DwaHeader#diameter_header.is_request),
        ?assertEqual(2001, result_code(Dwa)),
        Dpr = opendsc_test_peer:packet([
            'DPR',
            {'Origin-Host', <<"in.example.net">>},
            {'Origin-Realm', <<"example.net">>},
            {'Disconnect-Cause', 2}
        ]),
        ok = gen_tcp:send(Socket, Dpr),
        {ok, #diameter_packet{header = DpaHeader, msg = Dpa}} =
            opendsc_test_peer:recv(Socket, 5000),
        ?assertEqual(282, DpaHeader#diameter_header.cmd_code),
        ?assertEqual(false, DpaHeader#diameter_header.is_request),
        ?assertEqual(2001, result_code(Dpa))
    after
        ok = gen_tcp:close(Socket)
    end.

tcp_outbound_cer(Config) ->
    {ok, Listener} = gen_tcp:listen(0, [{ip, {127, 0, 0, 2}}, {active, false}, binary]),
    {ok, {_, Port}} = inet:sockname(Listener),
    Peer = #{
        <<"id">> => <<"out">>,
        <<"origin_host">> => <<"out.example.net">>,
        <<"origin_realm">> => <<"example.net">>,
        <<"direction">> => <<"outbound">>,
        <<"transport">> => <<"tcp">>,
        <<"address">> => ?REMOTE,
        <<"local_address">> => ?LOCAL,
        <<"port">> => Port
    },
    try
        _ = start_opendsc(Config, [Peer], []),
        {ok, Socket} = gen_tcp:accept(Listener, 5000),
        try
            {ok, #diameter_packet{header = Header}} = opendsc_test_peer:recv(Socket, 5000),
            ?assertEqual(257, Header#diameter_header.cmd_code),
            ok = gen_tcp:send(Socket, cea(Header)),
            await_live_connections(1, erlang:monotonic_time(millisecond) + 5000)
        after
            ok = gen_tcp:close(Socket)
        end
    after
        ok = gen_tcp:close(Listener)
    end.

tcp_wrong_remote_rejected(Config) ->
    Peer = #{
        <<"id">> => <<"in">>,
        <<"origin_host">> => <<"in.example.net">>,
        <<"origin_realm">> => <<"example.net">>,
        <<"direction">> => <<"inbound">>,
        <<"transport">> => <<"tcp">>,
        <<"listener_id">> => <<"tcp-primary">>,
        <<"address">> => <<"127.0.0.9">>,
        <<"local_address">> => ?LOCAL
    },
    Port = start_opendsc(Config, [Peer], []),
    {ok, Socket} = gen_tcp:connect(
        {127, 0, 0, 1},
        Port + 1,
        [binary, {active, false}, {ip, {127, 0, 0, 2}}],
        5000
    ),
    try
        ok = gen_tcp:send(Socket, cer()),
        {ok, #diameter_packet{msg = Answer}} = opendsc_test_peer:recv(Socket, 5000),
        ?assertEqual(3010, result_code(Answer))
    after
        ok = gen_tcp:close(Socket)
    end.

tcp_missing_bind_device(Config) ->
    missing_bind_device(Config, tcp).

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

extra_remote_rejected(Config) ->
    Port = start_opendsc(Config, [inbound_peer([?REMOTE], [?LOCAL])], [?LOCAL]),
    {ok, Socket} = gen_sctp:open([
        {ip, {127, 0, 0, 2}},
        {ip, {127, 0, 0, 3}},
        {active, false},
        binary
    ]),
    try
        {ok, Assoc} = gen_sctp:connect(Socket, {127, 0, 0, 1}, Port, [{active, false}]),
        ok = gen_sctp:send(
            Socket,
            Assoc,
            0,
            opendsc_test_peer:packet([
                'CER',
                {'Origin-Host', <<"in.example.net">>},
                {'Origin-Realm', <<"example.net">>},
                {'Host-IP-Address', [{127, 0, 0, 2}, {127, 0, 0, 3}]},
                {'Vendor-Id', 10415},
                {'Product-Name', <<"test">>},
                {'Auth-Application-Id', [16777251]}
            ])
        ),
        ?assertEqual(3010, result_code(recv(Socket)))
    after
        ok = gen_sctp:close(Socket)
    end.

missing_bind_device(Config) ->
    missing_bind_device(Config, sctp).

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
    Route = #{
        <<"realm">> => <<"home.example.net">>,
        <<"application_id">> => 16777251,
        <<"peer_id">> => <<"hss">>
    },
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

sctp_hot_apply_routes(Config) ->
    Mme = (inbound_peer([?REMOTE], [?LOCAL]))#{
        <<"id">> => <<"mme">>,
        <<"origin_host">> => <<"mme.example.net">>
    },
    Hss = (inbound_peer([<<"127.0.0.3">>], [?LOCAL]))#{
        <<"id">> => <<"hss">>,
        <<"origin_host">> => <<"hss.example.net">>,
        <<"listener_id">> => <<"sctp2">>
    },
    Route = #{<<"realm">> => <<"home.example.net">>, <<"peer_id">> => <<"hss">>},
    Port = start_opendsc(Config, [Mme, Hss], [?LOCAL]),
    {SM, AM} = client({127, 0, 0, 2}, Port, <<"mme.example.net">>),
    {SH, AH} = client({127, 0, 0, 3}, Port + 2, <<"hss.example.net">>),
    try
        await_live_connections(2, erlang:monotonic_time(millisecond) + 5000),
        await_dispatch_ready(erlang:monotonic_time(millisecond) + 5000),
        ok = gen_sctp:send(SM, AM, 0, relay_request(565, 676)),
        {ok, #diameter_packet{header = NoRouteHeader, msg = NoRouteAnswer}} = recv_on(SM, AM),
        ?assertEqual(true, NoRouteHeader#diameter_header.is_error),
        ?assertEqual(3003, result_code(NoRouteAnswer)),
        ?assertEqual({error, timeout}, gen_sctp:recv(SH, 100)),
        {ok, #{version := Version}} = opendsc_config:snapshot(),
        Document = #{
            <<"schema_version">> => 2,
            <<"peers">> => [Mme, Hss],
            <<"routes">> => [Route]
        },
        {ok, _} = opendsc_config:apply(Version, Document),
        await_dispatch_ready(erlang:monotonic_time(millisecond) + 5000),
        ok = gen_sctp:send(SM, AM, 0, relay_request(567, 678)),
        {ok, #diameter_packet{header = ForwardHeader} = Forward} = recv_relay_request(SH, AH),
        ?assertEqual(316, ForwardHeader#diameter_header.cmd_code),
        Answer = Forward#diameter_packet{
            header = ForwardHeader#diameter_header{is_request = false},
            avps = Forward#diameter_packet.avps ++ [avp(268, <<2001:32>>)]
        },
        ok = gen_sctp:send(SH, AH, 0, encode(Answer)),
        {ok, #diameter_packet{header = ReplyHeader}} = recv_on(SM, AM),
        ?assertEqual(567, ReplyHeader#diameter_header.hop_by_hop_id),
        ?assertEqual(678, ReplyHeader#diameter_header.end_to_end_id),
        ?assertEqual(false, ReplyHeader#diameter_header.is_request)
    after
        ok = gen_sctp:close(SM),
        ok = gen_sctp:close(SH)
    end.

sctp_unsupported_application(Config) ->
    Mme = (inbound_peer([?REMOTE], [?LOCAL]))#{
        <<"id">> => <<"mme">>,
        <<"origin_host">> => <<"mme.example.net">>
    },
    Hss = (inbound_peer([<<"127.0.0.3">>], [?LOCAL]))#{
        <<"id">> => <<"hss">>,
        <<"origin_host">> => <<"hss.example.net">>,
        <<"listener_id">> => <<"sctp2">>
    },
    Route = #{<<"realm">> => <<"home.example.net">>, <<"peer_id">> => <<"hss">>},
    Port = start_opendsc(Config, [Mme, Hss], [?LOCAL], [Route]),
    {SM, AM} = client({127, 0, 0, 2}, Port, <<"mme.example.net">>),
    {SH, _AH} = client({127, 0, 0, 3}, Port + 2, <<"hss.example.net">>),
    try
        await_live_connections(2, erlang:monotonic_time(millisecond) + 5000),
        await_dispatch_ready(erlang:monotonic_time(millisecond) + 5000),
        ok = gen_sctp:send(SM, AM, 0, relay_request(999, 124, 458)),
        {ok, #diameter_packet{header = Header, msg = Answer}} = recv_on(SM, AM),
        ?assertEqual(124, Header#diameter_header.hop_by_hop_id),
        ?assertEqual(true, Header#diameter_header.is_error),
        ?assertEqual(3002, result_code(Answer)),
        ?assertEqual({error, timeout}, gen_sctp:recv(SH, 100))
    after
        ok = gen_sctp:close(SM),
        ok = gen_sctp:close(SH)
    end.

sctp_destination_host_selection(Config) ->
    Mme = (inbound_peer([?REMOTE], [?LOCAL]))#{
        <<"id">> => <<"mme">>,
        <<"origin_host">> => <<"mme.example.net">>
    },
    Hss = (inbound_peer([<<"127.0.0.3">>], [?LOCAL]))#{
        <<"id">> => <<"hss">>,
        <<"origin_host">> => <<"hss.example.net">>,
        <<"listener_id">> => <<"sctp2">>
    },
    Port = start_opendsc(Config, [Mme, Hss], [?LOCAL]),
    {SM, AM} = client({127, 0, 0, 2}, Port, <<"mme.example.net">>),
    {SH, AH} = client({127, 0, 0, 3}, Port + 2, <<"hss.example.net">>),
    try
        await_live_connections(2, erlang:monotonic_time(millisecond) + 5000),
        await_dispatch_ready(erlang:monotonic_time(millisecond) + 5000),
        Request = encode(#diameter_packet{
            header = #diameter_header{
                version = 1,
                cmd_code = 316,
                application_id = 16777251,
                hop_by_hop_id = 321,
                end_to_end_id = 654,
                is_request = true,
                is_proxiable = true
            },
            avps = [
                avp(263, <<"synthetic-session">>),
                avp(264, <<"origin.example.net">>),
                avp(296, <<"example.net">>),
                avp(283, <<"home.example.net">>),
                avp(293, <<"hss.example.net">>)
            ]
        }),
        ok = gen_sctp:send(SM, AM, 0, Request),
        {ok, #diameter_packet{header = FH} = Forward} = recv_relay_request(SH, AH),
        ?assertEqual(654, FH#diameter_header.end_to_end_id),
        Answer = Forward#diameter_packet{
            header = FH#diameter_header{is_request = false},
            avps = Forward#diameter_packet.avps ++ [avp(268, <<2001:32>>)]
        },
        ok = gen_sctp:send(SH, AH, 0, encode(Answer)),
        {ok, #diameter_packet{header = RH}} = recv_on(SM, AM),
        ?assertEqual(321, RH#diameter_header.hop_by_hop_id),
        ?assertEqual(654, RH#diameter_header.end_to_end_id),
        ?assertEqual(false, RH#diameter_header.is_request)
    after
        ok = gen_sctp:close(SM),
        ok = gen_sctp:close(SH)
    end.

sctp_concurrent_relay(Config) ->
    Mme = (inbound_peer([?REMOTE], [?LOCAL]))#{
        <<"id">> => <<"mme">>,
        <<"origin_host">> => <<"mme.example.net">>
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
    try
        await_live_connections(2, erlang:monotonic_time(millisecond) + 5000),
        await_dispatch_ready(erlang:monotonic_time(millisecond) + 5000),
        ok = gen_sctp:send(SM, AM, 0, relay_request(1001, 2001)),
        ok = gen_sctp:send(SM, AM, 0, relay_request(1002, 2002)),
        {ok, Forward1} = recv_relay_request(SH, AH),
        {ok, Forward2} = recv_relay_request(SH, AH),
        ?assertEqual([2001, 2002], lists:sort([
            (Forward1#diameter_packet.header)#diameter_header.end_to_end_id,
            (Forward2#diameter_packet.header)#diameter_header.end_to_end_id
        ])),
        Answer = fun(Forward) ->
            Header = Forward#diameter_packet.header,
            Forward#diameter_packet{
                header = Header#diameter_header{is_request = false},
                avps = Forward#diameter_packet.avps ++ [avp(268, <<2001:32>>)]
            }
        end,
        ok = gen_sctp:send(SH, AH, 0, encode(Answer(Forward2))),
        ok = gen_sctp:send(SH, AH, 0, encode(Answer(Forward1))),
        {ok, Reply1} = recv_on(SM, AM),
        {ok, Reply2} = recv_on(SM, AM),
        Replies = lists:sort([
            {(Reply1#diameter_packet.header)#diameter_header.hop_by_hop_id,
                (Reply1#diameter_packet.header)#diameter_header.end_to_end_id},
            {(Reply2#diameter_packet.header)#diameter_header.hop_by_hop_id,
                (Reply2#diameter_packet.header)#diameter_header.end_to_end_id}
        ]),
        ?assertEqual([{1001, 2001}, {1002, 2002}], Replies)
    after
        ok = gen_sctp:close(SM),
        ok = gen_sctp:close(SH)
    end.

mixed_tcp_to_sctp_relay(Config) ->
    Mme = #{
        <<"id">> => <<"mme">>,
        <<"origin_host">> => <<"mme.example.net">>,
        <<"origin_realm">> => <<"example.net">>,
        <<"direction">> => <<"inbound">>,
        <<"transport">> => <<"tcp">>,
        <<"listener_id">> => <<"tcp-primary">>,
        <<"address">> => ?REMOTE,
        <<"local_address">> => ?LOCAL
    },
    Hss = (inbound_peer([<<"127.0.0.3">>], [?LOCAL]))#{
        <<"id">> => <<"hss">>,
        <<"origin_host">> => <<"hss.example.net">>,
        <<"listener_id">> => <<"sctp2">>
    },
    Route = #{<<"realm">> => <<"home.example.net">>, <<"peer_id">> => <<"hss">>},
    Port = start_opendsc(Config, [Mme, Hss], [?LOCAL], [Route]),
    {ok, SM} = gen_tcp:connect(
        {127, 0, 0, 1},
        Port + 1,
        [binary, {active, false}, {ip, {127, 0, 0, 2}}],
        5000
    ),
    {SH, AH} = client({127, 0, 0, 3}, Port + 2, <<"hss.example.net">>),
    try
        ok = gen_tcp:send(
            SM,
            opendsc_test_peer:cer(
                <<"mme.example.net">>, <<"example.net">>, {127, 0, 0, 2}
            )
        ),
        {ok, #diameter_packet{msg = CEA}} = opendsc_test_peer:recv(SM, 2000),
        ?assertEqual(2001, result_code(CEA)),
        await_live_connections(2, erlang:monotonic_time(millisecond) + 5000),
        await_dispatch_ready(erlang:monotonic_time(millisecond) + 5000),
        ok = gen_tcp:send(SM, relay_request(123, 456)),
        {ok, #diameter_packet{header = FH} = Forward} = recv_relay_request(SH, AH),
        ?assertEqual(316, FH#diameter_header.cmd_code),
        ?assertEqual(456, FH#diameter_header.end_to_end_id),
        Answer = Forward#diameter_packet{
            header = FH#diameter_header{is_request = false},
            avps = Forward#diameter_packet.avps ++ [avp(268, <<2001:32>>)]
        },
        ok = gen_sctp:send(SH, AH, 0, encode(Answer)),
        {ok, #diameter_packet{header = RH, avps = ReplyAvps}} =
            opendsc_test_peer:recv(SM, 2000),
        ?assertEqual(123, RH#diameter_header.hop_by_hop_id),
        ?assertEqual(456, RH#diameter_header.end_to_end_id),
        ?assertEqual(false, RH#diameter_header.is_request),
        ?assert(
            lists:any(
                fun(#diameter_avp{code = 268, data = <<2001:32>>}) -> true; (_) -> false end,
                ReplyAvps
            )
        )
    after
        ok = gen_tcp:close(SM),
        ok = gen_sctp:close(SH)
    end.

mixed_sctp_to_tcp_relay(Config) ->
    Mme = (inbound_peer([?REMOTE], [?LOCAL]))#{
        <<"id">> => <<"mme">>,
        <<"origin_host">> => <<"mme.example.net">>
    },
    Hss = #{
        <<"id">> => <<"hss">>,
        <<"origin_host">> => <<"hss.example.net">>,
        <<"origin_realm">> => <<"example.net">>,
        <<"direction">> => <<"inbound">>,
        <<"transport">> => <<"tcp">>,
        <<"listener_id">> => <<"tcp-primary">>,
        <<"address">> => <<"127.0.0.3">>,
        <<"local_address">> => ?LOCAL
    },
    Route = #{<<"realm">> => <<"home.example.net">>, <<"peer_id">> => <<"hss">>},
    Port = start_opendsc(Config, [Mme, Hss], [?LOCAL], [Route]),
    {SM, AM} = client({127, 0, 0, 2}, Port, <<"mme.example.net">>),
    {ok, SH} = tcp_client({127, 0, 0, 3}, Port + 1, <<"hss.example.net">>),
    try
        await_live_connections(2, erlang:monotonic_time(millisecond) + 5000),
        await_dispatch_ready(erlang:monotonic_time(millisecond) + 5000),
        ok = gen_sctp:send(SM, AM, 0, relay_request(123, 456)),
        {ok, #diameter_packet{header = FH} = Forward} = opendsc_test_peer:recv(SH, 2000),
        ?assertEqual(316, FH#diameter_header.cmd_code),
        Answer = Forward#diameter_packet{
            header = FH#diameter_header{is_request = false},
            avps = Forward#diameter_packet.avps ++ [avp(268, <<2001:32>>)]
        },
        ok = gen_tcp:send(SH, encode(Answer)),
        {ok, #diameter_packet{header = RH, avps = ReplyAvps}} = recv_on(SM, AM),
        ?assertEqual(123, RH#diameter_header.hop_by_hop_id),
        ?assertEqual(456, RH#diameter_header.end_to_end_id),
        ?assert(
            lists:any(
                fun(#diameter_avp{code = 268, data = <<2001:32>>}) -> true; (_) -> false end,
                ReplyAvps
            )
        )
    after
        ok = gen_tcp:close(SH),
        ok = gen_sctp:close(SM)
    end.

sctp_timeout_failover(Config) ->
    Mme = #{
        <<"id">> => <<"mme">>,
        <<"origin_host">> => <<"mme.example.net">>,
        <<"origin_realm">> => <<"example.net">>,
        <<"direction">> => <<"inbound">>,
        <<"transport">> => <<"tcp">>,
        <<"listener_id">> => <<"tcp-primary">>,
        <<"address">> => <<"127.0.0.3">>,
        <<"local_address">> => ?LOCAL
    },
    Backup = Mme#{
        <<"id">> => <<"backup">>,
        <<"origin_host">> => <<"backup.example.net">>,
        <<"listener_id">> => <<"tcp-backup">>,
        <<"address">> => <<"127.0.0.4">>
    },
    Primary = (inbound_peer([<<"127.0.0.5">>], [?LOCAL]))#{
        <<"id">> => <<"primary">>,
        <<"origin_host">> => <<"primary.example.net">>
    },
    Route = #{
        <<"realm">> => <<"home.example.net">>,
        <<"peers">> => [
            #{<<"peer_id">> => <<"primary">>, <<"priority">> => 100, <<"weight">> => 1},
            #{<<"peer_id">> => <<"backup">>, <<"priority">> => 99, <<"weight">> => 1}
        ],
        <<"timeout_ms">> => 250,
        <<"failover">> => #{<<"on_timeout">> => true, <<"result_codes">> => []}
    },
    Port = start_opendsc(Config, [Mme, Backup, Primary], [?LOCAL], [Route]),
    {SH, AH} = client({127, 0, 0, 5}, Port, <<"primary.example.net">>),
    {ok, MME} = tcp_client({127, 0, 0, 3}, Port + 1, <<"mme.example.net">>),
    {ok, Fallback} = tcp_client({127, 0, 0, 4}, Port + 3, <<"backup.example.net">>),
    try
        await_live_connections(3, erlang:monotonic_time(millisecond) + 5000),
        await_dispatch_ready(erlang:monotonic_time(millisecond) + 5000),
        ok = gen_tcp:send(MME, relay_request(123, 456)),
        {ok, #diameter_packet{header = FirstHeader}} = recv_relay_request(SH, AH),
        ?assertEqual(316, FirstHeader#diameter_header.cmd_code),
        {ok, #diameter_packet{header = RetryHeader} = Retry} =
            opendsc_test_peer:recv(Fallback, 2000),
        ?assertEqual(316, RetryHeader#diameter_header.cmd_code),
        ?assert(RetryHeader#diameter_header.is_retransmitted),
        Answer = Retry#diameter_packet{
            header = RetryHeader#diameter_header{is_request = false},
            avps = Retry#diameter_packet.avps ++ [avp(268, <<2001:32>>)]
        },
        ok = gen_tcp:send(Fallback, encode(Answer)),
        {ok, #diameter_packet{header = ReplyHeader, avps = ReplyAvps}} =
            opendsc_test_peer:recv(MME, 2000),
        ?assertEqual(123, ReplyHeader#diameter_header.hop_by_hop_id),
        ?assertEqual(456, ReplyHeader#diameter_header.end_to_end_id),
        ?assert(
            lists:any(
                fun(#diameter_avp{code = 268, data = <<2001:32>>}) ->
                    true;
                   (_) ->
                    false
                end,
                ReplyAvps
            )
        )
    after
        ok = gen_tcp:close(MME),
        ok = gen_tcp:close(Fallback),
        ok = gen_sctp:close(SH)
    end.

sctp_connection_failover(Config) ->
    Mme = #{
        <<"id">> => <<"mme">>,
        <<"origin_host">> => <<"mme.example.net">>,
        <<"origin_realm">> => <<"example.net">>,
        <<"direction">> => <<"inbound">>,
        <<"transport">> => <<"tcp">>,
        <<"listener_id">> => <<"tcp-primary">>,
        <<"address">> => <<"127.0.0.4">>,
        <<"local_address">> => ?LOCAL
    },
    Primary = (inbound_peer([?REMOTE], [?LOCAL]))#{
        <<"id">> => <<"primary">>,
        <<"origin_host">> => <<"primary.example.net">>
    },
    Backup = (inbound_peer([<<"127.0.0.3">>], [?LOCAL]))#{
        <<"id">> => <<"backup">>,
        <<"origin_host">> => <<"backup.example.net">>,
        <<"listener_id">> => <<"sctp2">>
    },
    Route = #{
        <<"realm">> => <<"home.example.net">>,
        <<"peers">> => [
            #{<<"peer_id">> => <<"primary">>, <<"priority">> => 100, <<"weight">> => 1},
            #{<<"peer_id">> => <<"backup">>, <<"priority">> => 99, <<"weight">> => 1}
        ]
    },
    Port = start_opendsc(Config, [Mme, Primary, Backup], [?LOCAL], [Route]),
    {ok, MME} = tcp_client({127, 0, 0, 4}, Port + 1, <<"mme.example.net">>),
    {SH, AH} = client({127, 0, 0, 2}, Port, <<"primary.example.net">>),
    {SS, AS} = client({127, 0, 0, 3}, Port + 2, <<"backup.example.net">>),
    try
        await_live_connections(3, erlang:monotonic_time(millisecond) + 5000),
        await_dispatch_ready(erlang:monotonic_time(millisecond) + 5000),
        ok = gen_tcp:send(MME, relay_request(789, 987)),
        {ok, #diameter_packet{header = FirstHeader}} = recv_relay_request(SH, AH),
        ?assertEqual(316, FirstHeader#diameter_header.cmd_code),
        ok = gen_sctp:close(SH),
        {ok, #diameter_packet{header = RetryHeader} = Retry} =
            recv_relay_request(SS, AS),
        ?assertEqual(316, RetryHeader#diameter_header.cmd_code),
        ?assert(RetryHeader#diameter_header.is_retransmitted),
        Answer = Retry#diameter_packet{
            header = RetryHeader#diameter_header{is_request = false},
            avps = Retry#diameter_packet.avps ++ [avp(268, <<2001:32>>)]
        },
        ok = gen_sctp:send(SS, AS, 0, encode(Answer)),
        {ok, #diameter_packet{header = ReplyHeader, avps = ReplyAvps}} =
            opendsc_test_peer:recv(MME, 2000),
        ?assertEqual(789, ReplyHeader#diameter_header.hop_by_hop_id),
        ?assertEqual(987, ReplyHeader#diameter_header.end_to_end_id),
        ?assert(
            lists:any(
                fun(#diameter_avp{code = 268, data = <<2001:32>>}) -> true; (_) -> false end,
                ReplyAvps
            )
        )
    after
        ok = gen_tcp:close(MME),
        ok = gen_sctp:close(SH),
        ok = gen_sctp:close(SS)
    end.

sctp_result_code_failover(Config) ->
    Mme = #{
        <<"id">> => <<"mme">>,
        <<"origin_host">> => <<"mme.example.net">>,
        <<"origin_realm">> => <<"example.net">>,
        <<"direction">> => <<"inbound">>,
        <<"transport">> => <<"tcp">>,
        <<"listener_id">> => <<"tcp-primary">>,
        <<"address">> => <<"127.0.0.4">>,
        <<"local_address">> => ?LOCAL
    },
    Hss = (inbound_peer([?REMOTE], [?LOCAL]))#{
        <<"id">> => <<"hss">>,
        <<"origin_host">> => <<"hss.example.net">>
    },
    Sgsn = (inbound_peer([<<"127.0.0.3">>], [?LOCAL]))#{
        <<"id">> => <<"sgsn">>,
        <<"origin_host">> => <<"sgsn.example.net">>,
        <<"listener_id">> => <<"sctp2">>
    },
    Route = #{
        <<"realm">> => <<"home.example.net">>,
        <<"peers">> => [
            #{<<"peer_id">> => <<"hss">>, <<"priority">> => 100, <<"weight">> => 1},
            #{<<"peer_id">> => <<"sgsn">>, <<"priority">> => 99, <<"weight">> => 1}
        ],
        <<"timeout_ms">> => 1000,
        <<"failover">> => #{<<"on_timeout">> => true, <<"result_codes">> => [3004]}
    },
    Port = start_opendsc(Config, [Mme, Hss, Sgsn], [?LOCAL], [Route]),
    {ok, MME} = tcp_client({127, 0, 0, 4}, Port + 1, <<"mme.example.net">>),
    {SH, AH} = client({127, 0, 0, 2}, Port, <<"hss.example.net">>),
    {SS, AS} = client({127, 0, 0, 3}, Port + 2, <<"sgsn.example.net">>),
    try
        await_live_connections(3, erlang:monotonic_time(millisecond) + 5000),
        await_dispatch_ready(erlang:monotonic_time(millisecond) + 5000),
        ok = gen_tcp:send(MME, relay_request(321, 654)),
        {ok, #diameter_packet{header = FirstHeader} = First} = recv_relay_request(SH, AH),
        ?assertEqual(316, FirstHeader#diameter_header.cmd_code),
        ErrorAnswer = First#diameter_packet{
            header = FirstHeader#diameter_header{is_request = false, is_error = true},
            avps = First#diameter_packet.avps ++ [avp(268, <<3004:32>>)]
        },
        ok = gen_sctp:send(SH, AH, 0, encode(ErrorAnswer)),
        {ok, #diameter_packet{header = RetryHeader} = Retry} = recv_relay_request(SS, AS),
        ?assertEqual(316, RetryHeader#diameter_header.cmd_code),
        ?assert(RetryHeader#diameter_header.is_retransmitted),
        Answer = Retry#diameter_packet{
            header = RetryHeader#diameter_header{is_request = false},
            avps = Retry#diameter_packet.avps ++ [avp(268, <<2001:32>>)]
        },
        ok = gen_sctp:send(SS, AS, 0, encode(Answer)),
        {ok, #diameter_packet{header = ReplyHeader, avps = ReplyAvps}} =
            opendsc_test_peer:recv(MME, 2000),
        ?assertEqual(321, ReplyHeader#diameter_header.hop_by_hop_id),
        ?assertEqual(654, ReplyHeader#diameter_header.end_to_end_id),
        ?assert(
            lists:any(
                fun(#diameter_avp{code = 268, data = <<2001:32>>}) -> true; (_) -> false end,
                ReplyAvps
            )
        )
    after
        ok = gen_tcp:close(MME),
        ok = gen_sctp:close(SH),
        ok = gen_sctp:close(SS)
    end.

tcp_client(Ip, Port, Host) ->
    {ok, Socket} = gen_tcp:connect(
        {127, 0, 0, 1},
        Port,
        [binary, {active, false}, {ip, Ip}],
        5000
    ),
    ok = gen_tcp:send(Socket, opendsc_test_peer:cer(Host, <<"example.net">>, Ip)),
    case opendsc_test_peer:recv(Socket, 5000) of
        {ok, #diameter_packet{msg = Answer}} ->
            case result_code(Answer) of
                2001 -> {ok, Socket};
                Code -> gen_tcp:close(Socket), {error, {cea_result_code, Code}}
            end;
        Error ->
            gen_tcp:close(Socket),
            Error
    end.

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
    relay_request(16777251, Hop, End).

relay_request(ApplicationId, Hop, End) ->
    encode(#diameter_packet{
        header = #diameter_header{
            version = 1,
            cmd_code = 316,
            application_id = ApplicationId,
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

netns_path_down_up(Config) ->
    Netns = proplists:get_value(netns_name, Config),
    LocalVrf = proplists:get_value(netns_local_vrf, Config),
    RemoteVrf = proplists:get_value(netns_remote_vrf, Config),
    [Local1, Local2] = proplists:get_value(netns_local_addresses, Config),
    [Remote1, Remote2] = proplists:get_value(netns_remote_addresses, Config),
    PeerOpts = #{
        <<"id">> => <<"netns">>,
        <<"origin_host">> => <<"out.example.net">>,
        <<"origin_realm">> => <<"example.net">>,
        <<"direction">> => <<"outbound">>,
        <<"transport">> => <<"sctp">>,
        <<"addresses">> => [Remote1, Remote2],
        <<"local_addresses">> => [Local1, Local2],
        <<"bind_device">> => list_to_binary(LocalVrf),
        <<"sctp_parameters">> => <<"fast">>
    },
    Fast = #{
        <<"heartbeat_ms">> => 100,
        <<"path_max_retrans">> => 1,
        <<"assoc_max_retrans">> => 2,
        <<"rto_initial_ms">> => 100,
        <<"rto_min_ms">> => 100,
        <<"rto_max_ms">> => 200
    },
    PeerErl = filename:join([code:root_dir(), "bin", "erl"]),
    PeerTestDir = filename:dirname(code:which(opendsc_sctp_netns_peer)),
    {ok, RemotePeer, _} = start_netns_peer(
        sctp_netns_peer, Netns, PeerErl, PeerTestDir
    ),
    Old = logger:get_primary_config(),
    IpPath = proplists:get_value(netns_ip, Config),
    LocalIf0 = proplists:get_value(netns_local_if0, Config),
    LocalIf1 = proplists:get_value(netns_local_if1, Config),
    try
        ok = logger:set_primary_config(level, all),
        ok = logger:add_handler(
            opendsc_sctp_path_capture,
            opendsc_capture_handler,
            #{level => all, config => #{owner => self()}}
        ),
        {ok, Port} = peer:call(
            RemotePeer, opendsc_sctp_netns_peer, start, [
                [{198, 18, 0, 2}, {198, 18, 0, 6}],
                list_to_binary(RemoteVrf)
            ]
        ),
        ok = run_ip(IpPath, ["link", "set", "dev", LocalIf1, "down"]),
        start_opendsc(Config, [PeerOpts#{<<"port">> => Port}], [], [], #{<<"fast">> => Fast}),
        await_live_connections(1, erlang:monotonic_time(millisecond) + 5000),
        await_netns_probe(RemotePeer, erlang:monotonic_time(millisecond) + 5000),
        ?assertNot(path_alarm(<<"netns/198.18.0.2">>)),
        await_path_alarm(<<"netns/198.18.0.6">>, true, 3000),
        ?assert(lists:member(<<"diameter.sctp.path_down">>, flush_events())),
        ?assertEqual(ok, peer:call(RemotePeer, opendsc_sctp_netns_peer, probe, [])),
        ok = run_ip(IpPath, ["link", "set", "dev", LocalIf1, "up"]),
        await_path_alarm(<<"netns/198.18.0.6">>, false, 8000),
        ?assert(lists:member(<<"diameter.sctp.path_up">>, flush_events())),
        _ = flush_events(),
        ok = run_ip(IpPath, ["link", "set", "dev", LocalIf1, "down"]),
        try
            await_path_alarm(<<"netns/198.18.0.6">>, true, 3000),
            ?assert(lists:member(<<"diameter.sctp.path_down">>, flush_events())),
            ?assertEqual(ok, peer:call(RemotePeer, opendsc_sctp_netns_peer, probe, []))
        after
            ok = run_ip(IpPath, ["link", "set", "dev", LocalIf1, "up"])
        end,
        await_path_alarm(<<"netns/198.18.0.6">>, false, 8000),
        ?assert(lists:member(<<"diameter.sctp.path_up">>, flush_events())),
        ?assertEqual(ok, peer:call(RemotePeer, opendsc_sctp_netns_peer, probe, [])),
        ok = run_ip(IpPath, ["link", "set", "dev", LocalIf0, "down"]),
        ok = run_ip(IpPath, ["link", "set", "dev", LocalIf1, "down"]),
        await_path_alarm(<<"netns/198.18.0.2">>, true, 3000),
        await_path_alarm(<<"netns/198.18.0.6">>, true, 3000),
        ?assertEqual(ok, peer:call(RemotePeer, opendsc_sctp_netns_peer, stop, [])),
        await_path_alarm(<<"netns/198.18.0.2">>, false, 8000),
        await_path_alarm(<<"netns/198.18.0.6">>, false, 8000)
    after
        _ = run_ip(IpPath, ["link", "set", "dev", LocalIf0, "up"]),
        _ = run_ip(IpPath, ["link", "set", "dev", LocalIf1, "up"]),
        _ = peer:call(RemotePeer, opendsc_sctp_netns_peer, stop, []),
        peer:stop(RemotePeer),
        _ = logger:remove_handler(opendsc_sctp_path_capture),
        ok = logger:set_primary_config(level, maps:get(level, Old))
    end.

netns_vrf_bindings(Config) ->
    Netns = proplists:get_value(netns_name, Config),
    LocalVrf = list_to_binary(proplists:get_value(netns_local_vrf, Config)),
    LocalVrf2 = list_to_binary(proplists:get_value(netns_local_vrf2, Config)),
    RemoteVrf = list_to_binary(proplists:get_value(netns_remote_vrf, Config)),
    RemoteVrf2 = list_to_binary(proplists:get_value(netns_remote_vrf2, Config)),
    PeerErl = filename:join([code:root_dir(), "bin", "erl"]),
    PeerTestDir = filename:dirname(code:which(opendsc_sctp_netns_peer)),
    {ok, SctpPeerNode, _} = start_netns_peer(
        sctp_vrf_peer, Netns, PeerErl, PeerTestDir
    ),
    {ok, TcpPeerNode, _} = start_netns_peer(
        tcp_vrf_peer, Netns, PeerErl, PeerTestDir
    ),
    try
        {ok, SctpPort} = peer:call(
            SctpPeerNode,
            opendsc_sctp_netns_peer,
            start,
            [[{198, 18, 0, 2}], RemoteVrf, <<"sctp-vrf.example.net">>]
        ),
        {ok, TcpPort} = peer:call(
            TcpPeerNode,
            opendsc_sctp_netns_peer,
            start_tcp,
            [{198, 18, 0, 2}, RemoteVrf2, <<"tcp-vrf.example.net">>]
        ),
        SctpPeer = #{
            <<"id">> => <<"sctp-vrf">>,
            <<"origin_host">> => <<"sctp-vrf.example.net">>,
            <<"origin_realm">> => <<"example.net">>,
            <<"direction">> => <<"outbound">>,
            <<"transport">> => <<"sctp">>,
            <<"addresses">> => [<<"198.18.0.2">>],
            <<"local_addresses">> => [<<"198.18.0.1">>],
            <<"port">> => SctpPort,
            <<"bind_device">> => LocalVrf
        },
        TcpPeer = #{
            <<"id">> => <<"tcp-vrf">>,
            <<"origin_host">> => <<"tcp-vrf.example.net">>,
            <<"origin_realm">> => <<"example.net">>,
            <<"direction">> => <<"outbound">>,
            <<"transport">> => <<"tcp">>,
            <<"address">> => <<"198.18.0.2">>,
            <<"local_address">> => <<"198.18.0.1">>,
            <<"port">> => TcpPort,
            <<"bind_device">> => LocalVrf2
        },
        _ = start_opendsc(Config, [SctpPeer, TcpPeer], []),
        await_live_connections(2, erlang:monotonic_time(millisecond) + 5000),
        await_netns_probe(SctpPeerNode, erlang:monotonic_time(millisecond) + 5000),
        await_netns_probe(TcpPeerNode, erlang:monotonic_time(millisecond) + 5000),
        [SctpOwner] = opendsc_registry:routing_owners(<<"sctp-vrf">>),
        [TcpOwner] = opendsc_registry:routing_owners(<<"tcp-vrf">>),
        ?assertEqual(
            LocalVrf, maps:get(bound_device, opendsc_registry:routing_context(SctpOwner))
        ),
        ?assertEqual(
            LocalVrf2, maps:get(bound_device, opendsc_registry:routing_context(TcpOwner))
        )
    after
        _ = peer:call(SctpPeerNode, opendsc_sctp_netns_peer, stop, []),
        _ = peer:call(TcpPeerNode, opendsc_sctp_netns_peer, stop, []),
        peer:stop(SctpPeerNode),
        peer:stop(TcpPeerNode)
    end.

netns_vrf_inbound_admission(Config) ->
    Netns = proplists:get_value(netns_name, Config),
    LocalVrf = list_to_binary(proplists:get_value(netns_local_vrf, Config)),
    RemoteVrf = list_to_binary(proplists:get_value(netns_remote_vrf, Config)),
    PeerErl = filename:join([code:root_dir(), "bin", "erl"]),
    PeerTestDir = filename:dirname(code:which(opendsc_sctp_netns_peer)),
    {ok, RemotePeerNode, _} = start_netns_peer(
        sctp_inbound_vrf_peer, Netns, PeerErl, PeerTestDir
    ),
    Peer = #{
        <<"id">> => <<"vrf-inbound">>,
        <<"origin_host">> => <<"vrf-inbound.example.net">>,
        <<"origin_realm">> => <<"example.net">>,
        <<"direction">> => <<"inbound">>,
        <<"transport">> => <<"sctp">>,
        <<"address">> => <<"198.18.0.2">>,
        <<"local_address">> => <<"198.18.0.1">>,
        <<"bind_device">> => LocalVrf,
        <<"listener_id">> => <<"sctp-vrf-in">>
    },
    try
        Port = start_opendsc(
            Config,
            [Peer],
            [<<"198.18.0.1">>],
            [],
            #{},
            [{<<"sctp-vrf-in">>, LocalVrf}]
        ),
        ok = peer:call(
            RemotePeerNode,
            opendsc_sctp_netns_peer,
            connect_inbound,
            [
                {198, 18, 0, 2},
                RemoteVrf,
                {198, 18, 0, 1},
                Port,
                <<"vrf-inbound.example.net">>
            ]
        ),
        await_live_connections(1, erlang:monotonic_time(millisecond) + 5000),
        [Owner] = opendsc_registry:routing_owners(<<"vrf-inbound">>),
        Context = opendsc_registry:routing_context(Owner),
        ?assertEqual(sctp, maps:get(protocol, Context)),
        ?assertEqual(LocalVrf, maps:get(bound_device, Context))
    after
        _ = peer:call(RemotePeerNode, opendsc_sctp_netns_peer, stop, []),
        peer:stop(RemotePeerNode)
    end.

netns_missing_bind_device(Config) ->
    missing_bind_device(Config, tcp),
    ok = opendsc:stop(),
    missing_bind_device(Config, sctp).

start_netns_peer(Name, Netns, PeerErl, PeerTestDir) ->
    peer:start_link(#{
        name => Name,
        connection => standard_io,
        exec => os:find_executable("ip"),
        post_process_args => fun(["-sname", PeerName | Args]) ->
            ["netns", "exec", Netns, PeerErl, "-sname", PeerName, "-pa", PeerTestDir | Args]
        end
    }).

await_netns_probe(Peer, Deadline) ->
    case peer:call(Peer, opendsc_sctp_netns_peer, probe, []) of
        ok ->
            ok;
        {error, not_connected} ->
            case Deadline - erlang:monotonic_time(millisecond) of
                Remaining when Remaining > 0 ->
                    timer:sleep(min(100, Remaining)),
                    await_netns_probe(Peer, Deadline);
                _ ->
                    ct:fail(netns_peer_connection_timeout)
            end;
        Other ->
            ct:fail({netns_peer_probe_failed, Other})
    end.

missing_bind_device(Config, Transport) ->
    Device = <<"f8-no-device">>,
    Port = reserve_test_port(Transport =:= sctp),
    AddressFields =
            case Transport of
                tcp ->
                    #{<<"address">> => ?REMOTE, <<"local_address">> => ?LOCAL};
                sctp ->
                    #{<<"addresses">> => [?REMOTE], <<"local_addresses">> => [?LOCAL]}
            end,
    ExpectedReason =
            case Transport of
                tcp -> <<"badarg">>;
                sctp -> <<"sctp_connect_start_failed">>
            end,
    Peer = maps:merge(#{
            <<"id">> => <<"missing-device">>,
            <<"origin_host">> => <<"missing-device.example.net">>,
            <<"origin_realm">> => <<"example.net">>,
            <<"direction">> => <<"outbound">>,
            <<"transport">> => atom_to_binary(Transport),
            <<"port">> => Port,
            <<"bind_device">> => Device
    }, AddressFields),
    Handler = opendsc_sctp_missing_device_capture,
    PreviousLogger = logger:get_primary_config(),
    ok = logger:set_primary_config(level, all),
    ok = logger:add_handler(
            Handler,
            opendsc_capture_handler,
            #{level => all, config => #{owner => self()}}
    ),
    try
            _ = start_opendsc(Config, [Peer], []),
            Failure = await_json_event(
                <<"diameter.peer.connect_failed">>, erlang:monotonic_time(millisecond) + 5000
            ),
            ?assertEqual(
                <<"missing-device">>, opendsc_log_test_helpers:field(Failure, <<"peer_id">>)
            ),
            ?assertEqual(ExpectedReason, opendsc_log_test_helpers:field(Failure, <<"reason">>)),
            ?assertEqual(Device, opendsc_log_test_helpers:field(Failure, <<"bound_device">>)),
            _ = await_json_event(
                <<"diameter.peer.reconnect_scheduled">>, erlang:monotonic_time(millisecond) + 5000
            ),
            {ok, #{operational := #{peers := [#{id := <<"missing-device">>}]}}} =
                opendsc_config:snapshot()
    after
            ok = logger:remove_handler(Handler),
            ok = logger:set_primary_config(level, maps:get(level, PreviousLogger))
    end.

await_json_event(Event, Deadline) ->
    Remaining = Deadline - erlang:monotonic_time(millisecond),
    if
            Remaining =< 0 ->
                ct:fail({missing_log_event, Event});
            true ->
                receive
                    {json_log, Bin} ->
                        Log = json:decode(Bin),
                        case maps:get(<<"event">>, Log) of
                            Event -> Log;
                            _ -> await_json_event(Event, Deadline)
                        end
                after Remaining ->
                    ct:fail({missing_log_event, Event})
                end
    end.

path_alarm(Object) ->
    case opendsc_alarm:active() of
        Alarms when is_list(Alarms) ->
            lists:any(
                fun
                    (#{key := {sctp_path_down, {peer, O}}, severity := minor}) -> O =:= Object;
                    (_) -> false
                end,
                Alarms
            );
        _ ->
            false
    end.

await_path_alarm(Object, Expected, Timeout) ->
    await_path_alarm(
        Object, Expected, erlang:monotonic_time(millisecond) + Timeout, Timeout
    ).

await_path_alarm(Object, Expected, Deadline, Timeout) ->
    case path_alarm(Object) of
        Expected ->
            ok;
        _ ->
            case erlang:monotonic_time(millisecond) < Deadline of
                true ->
                    timer:sleep(50),
                    await_path_alarm(Object, Expected, Deadline, Timeout);
                false ->
                    ct:fail({path_alarm_timeout, Object, Expected, Timeout})
            end
    end.

flush_events() ->
    receive
        {json_log, Bin} ->
            [maps:get(<<"event">>, json:decode(Bin)) | flush_events()]
    after 0 -> []
    end.

start_opendsc(Config, Peers, Listeners) ->
    start_opendsc(Config, Peers, Listeners, []).

start_opendsc(Config, Peers, Listeners, Routes) ->
    start_opendsc(Config, Peers, Listeners, Routes, #{}).

start_opendsc(_Config, Peers, Listeners, Routes, ParameterSets) ->
    start_opendsc(_Config, Peers, Listeners, Routes, ParameterSets, []).

start_opendsc(_Config, Peers, Listeners, Routes, ParameterSets, SctpListenerDevices) ->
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
    SctpRequired =
        Listeners =/= [] orelse
            lists:any(fun(Peer) -> maps:get(<<"transport">>, Peer) =:= <<"sctp">> end, Peers),
    Port = reserve_test_port(SctpRequired),
    SctpListeners =
        case SctpListenerDevices of
            [] ->
                [#{id => <<"sctp1">>, addresses => Listeners, port => Port} || Listeners =/= []] ++
                    [
                        #{id => <<"sctp2">>, addresses => Listeners, port => Port + 2}
                     || Listeners =/= [], lists:member(<<"sctp2">>, ListenerIds)
                    ];
            Devices ->
                [
                    #{
                        id => Id,
                        addresses => Listeners,
                        port => Port + 2 * Index,
                        device => Device
                    }
                 || {{Id, Device}, Index} <- lists:zip(Devices, lists:seq(0, length(Devices) - 1))
                ]
        end,
    lists:foreach(
        fun({K, V}) -> ok = application:set_env(opendsc, K, V) end,
        [
            {origin_host, <<"opendsc.example.net">>},
            {origin_realm, <<"example.net">>},
            {listen_address, <<"127.0.0.1">>},
            {listen_port, Port + 1},
            {sctp_listeners, SctpListeners},
            {tcp_listeners,
                [
                    #{id => <<"tcp-backup">>, addresses => [?LOCAL], port => Port + 3}
                 || lists:member(<<"tcp-backup">>, ListenerIds)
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

reserve_test_port(true) ->
    {ok, Probe} = gen_sctp:open([{ip, {127, 0, 0, 1}}, {port, 0}]),
    {ok, Port} = inet:port(Probe),
    ok = gen_sctp:close(Probe),
    Port;
reserve_test_port(false) ->
    {ok, Probe} = gen_tcp:listen(0, [{ip, {127, 0, 0, 1}}, {reuseaddr, true}]),
    {ok, {_, Port}} = inet:sockname(Probe),
    ok = gen_tcp:close(Probe),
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

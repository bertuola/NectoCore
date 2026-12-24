-module(opendsc_sctp_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").
-include_lib("kernel/include/inet_sctp.hrl").
-export([
    all/0,
    suite/0,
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
    outbound_fixed_source_port/1,
    multihomed_inbound/1,
    wrong_remote_rejected/1,
    extra_remote_rejected/1,
    sctp_relay/1,
    sctp_incoming_maxlen/1,
    sctp_oversized_cea/1,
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
    parameter_values_readback/1,
    lifecycle_admission/1,
    rejected_outbound_identity/1,
    concurrent_sctp_stop/1,
    concurrent_duplicate_admission/1,
    capabilities_deadlines/1,
    immediate_close_before_endpoint_registration/1,
    watchdog_suspect_recovery/1,
    watchdog_failure_reopen/1,
    outbound_dpr_reconnect/1,
    inbound_dpr_disconnect/1,
    rejected_local_address/1,
    netns_fixture_application_relay/1,
    tcp_netns_fixture_inbound/1,
    netns_wrong_sctp_listener/1,
    netns_wrong_tcp_listener/1,
    parameter_alarm_delivery_retry/1,
    parameter_alarm_store_restart/1,
    tcp_inbound_cer/1,
    tcp_outbound_cer/1,
    tcp_wrong_remote_rejected/1,
    tcp_missing_bind_device/1,
    sctp_peer_fixture/1,
    netns_path_down_up/1,
    netns_vrf_bindings/1,
    netns_vrf_inbound_admission/1,
    netns_missing_bind_device/1
]).

-define(LOCAL, <<"127.0.0.1">>).
-define(REMOTE, <<"127.0.0.2">>).

all() ->
    Groups = [{group, tcp}, {group, sctp}, {group, sctp_ipv6}],
    case os:getenv("OPENDSC_RUN_NETNS") of
        "1" -> Groups ++ [{group, netns}];
        _ -> Groups
    end.

suite() -> [{timetrap, {seconds, 90}}].

groups() ->
    [
        {tcp, [], [
            tcp_inbound_cer,
            tcp_outbound_cer,
            tcp_netns_fixture_inbound,
            tcp_wrong_remote_rejected,
            tcp_missing_bind_device
        ]},
        {sctp, [], [
            sctp_peer_fixture,
            inbound_cer,
            missing_bind_device,
            wildcard_inbound,
            outbound_cer,
            outbound_fixed_source_port,
            multihomed_inbound,
            wrong_remote_rejected,
            extra_remote_rejected,
            sctp_relay,
            sctp_incoming_maxlen,
            sctp_oversized_cea,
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
            parameter_values_readback,
            lifecycle_admission,
            rejected_outbound_identity,
            concurrent_sctp_stop,
            concurrent_duplicate_admission,
            capabilities_deadlines,
            immediate_close_before_endpoint_registration,
            watchdog_suspect_recovery,
            watchdog_failure_reopen,
            outbound_dpr_reconnect,
            inbound_dpr_disconnect,
            rejected_local_address,
            netns_fixture_application_relay,
            parameter_alarm_delivery_retry,
            parameter_alarm_store_restart
        ]},
        {sctp_ipv6, [], [
            inbound_cer,
            outbound_cer,
            sctp_incoming_maxlen,
            capabilities_deadlines,
            watchdog_suspect_recovery,
            watchdog_failure_reopen,
            outbound_dpr_reconnect,
            inbound_dpr_disconnect
        ]},
        {netns, [], [
            netns_path_down_up,
            netns_vrf_bindings,
            netns_vrf_inbound_admission,
            netns_wrong_sctp_listener,
            netns_wrong_tcp_listener,
            netns_missing_bind_device
        ]}
    ].

init_per_suite(Config) ->
    Config.
end_per_suite(_) -> ok.

init_per_group(sctp, Config) ->
    case {os:type(), necto_diameter_sctp_params:available()} of
        {{unix, linux}, true} -> Config;
        _ -> {skip, "SCTP is not available on this host"}
    end;
init_per_group(sctp_ipv6, Config) ->
    case init_per_group(sctp, Config) of
        {skip, _} = Skip -> Skip;
        Ready -> [{ip_family, inet6} | Ready]
    end;
init_per_group(netns, Config) ->
    case {os:type(), necto_diameter_sctp_params:available()} of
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
    case cleanup_netns(Config) of
        ok -> ok;
        {error, Errors} -> ct:fail({netns_cleanup_failed, Errors})
    end;
end_per_group(_, _) ->
    ok.

setup_netns(IpPath, Config) ->
    Suffix = integer_to_list(erlang:system_time(microsecond), 36),
    Netns = "opendsc-f8-" ++ Suffix,
    LocalVrf = "f8vl" ++ Suffix,
    LocalVrf2 = "f8v2" ++ Suffix,
    RemoteVrf = "f8vr" ++ Suffix,
    RemoteVrf2 = "f8v2r" ++ Suffix,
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
        netns_ip(IpPath, Netns, ["link", "set", "lo", "up"]),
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
        {error, {Command, Reason}} ->
            case cleanup_netns(NetnsConfig) of
                ok ->
                    ct:fail({netns_setup_failed, Command, Reason});
                {error, CleanupErrors} ->
                    ct:fail(
                        {netns_setup_failed, Command, Reason, {cleanup_failed, CleanupErrors}}
                    )
            end
    end.

netns_ip(IpPath, Netns, Args) ->
    ["netns", "exec", Netns, IpPath | Args].

run_ip_commands(_, []) ->
    ok;
run_ip_commands(IpPath, [Args | Rest]) ->
    case run_ip(IpPath, Args) of
        ok -> run_ip_commands(IpPath, Rest);
        {error, Reason} -> {error, {Args, Reason}}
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
            cleanup_netns_commands(
                IpPath,
                [
                    ["netns", "del", proplists:get_value(netns_name, Config)],
                    ["link", "del", proplists:get_value(netns_local_if0, Config)],
                    ["link", "del", proplists:get_value(netns_local_if1, Config)],
                    ["link", "del", proplists:get_value(netns_local_if2, Config)],
                    ["link", "del", proplists:get_value(netns_local_vrf, Config)],
                    ["link", "del", proplists:get_value(netns_local_vrf2, Config)]
                ],
                []
            )
    end.

cleanup_netns_commands(_, [], []) ->
    ok;
cleanup_netns_commands(_, [], Errors) ->
    {error, lists:reverse(Errors)};
cleanup_netns_commands(IpPath, [Command | Rest], Errors) ->
    case cleanup_ip(IpPath, Command) of
        ok ->
            cleanup_netns_commands(IpPath, Rest, Errors);
        {error, Error} ->
            cleanup_netns_commands(IpPath, Rest, [{Command, Error} | Errors])
    end.

cleanup_ip(IpPath, ["link", "del", _] = Command) ->
    case run_ip(IpPath, Command) of
        ok ->
            ok;
        {error, {ip_failed, 1, Output}} = Error ->
            case binary:match(Output, <<"Cannot find device">>) of
                nomatch -> {error, Error};
                _ -> ok
            end;
        Error ->
            {error, Error}
    end;
cleanup_ip(IpPath, ["netns", "del", _] = Command) ->
    case run_ip(IpPath, Command) of
        ok ->
            ok;
        {error, {ip_failed, 1, Output}} = Error ->
            case binary:match(Output, <<"No such file or directory">>) of
                nomatch -> {error, Error};
                _ -> ok
            end;
        Error ->
            {error, Error}
    end.

init_per_testcase(_, C) ->
    Context = opendsc_alarm_disk_test_support:start_ct_service(),
    [{ct_service, Context} | C].
end_per_testcase(_, C) ->
    ok = opendsc_config:test_hook(undefined),
    opendsc:stop(),
    cleanup_state_fixture(),
    opendsc_alarm_disk_test_support:stop_ct_service(proplists:get_value(ct_service, C)).

cleanup_state_fixture() ->
    case erase(sctp_state_root) of
        undefined ->
            ok;
        Root ->
            _ = file:del_dir_r(Root),
            ok
    end.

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
    Port = start_opendsc([{schema1_fixture, true} | Config], [Peer], []),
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
        _ = start_opendsc([{schema1_fixture, true} | Config], [Peer], []),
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
    Port = start_opendsc([{schema1_fixture, true} | Config], [Peer], []),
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
    {Token, Users} = seeded_administrator(),
    Port = start_opendsc([{management_users, Users} | Config], [In], [?LOCAL]),
    start_test_audit_owner(),
    {ok, #{version := Before}} = opendsc_config:snapshot(),
    Bad = inconsistent_document(In, Port, Users),
    ?assertNot(parameter_alarm(<<"in">>)),
    ?assertMatch(
        {error, #{reason := #{outcome := rolled_back, version := Before}}},
        held_alarm_apply(Token, Before, Bad, {error, injected_failure}, false)
    ),
    ?assertNot(parameter_alarm(<<"in">>)),
    {ok, #{version := BadVersion}} = held_alarm_apply(Token, Before, Bad, continue, false),
    ?assert(parameter_alarm(<<"in">>)),
    Good = sctp_document([In], Port, Users),
    ?assertMatch(
        {error, #{reason := #{outcome := rolled_back, version := BadVersion}}},
        held_alarm_apply(Token, BadVersion, Good, {error, injected_failure}, true)
    ),
    ?assert(parameter_alarm(<<"in">>)),
    {ok, _} = held_alarm_apply(Token, BadVersion, Good, continue, true),
    ?assertNot(parameter_alarm(<<"in">>)).

parameter_alarm_added_and_removed(Config) ->
    {Token, Users} = seeded_administrator(),
    Port = start_opendsc([{management_users, Users} | Config], [], [?LOCAL]),
    start_test_audit_owner(),
    In = inbound_peer([?REMOTE], [?LOCAL]),
    Bad = inconsistent_document(In, Port, Users),
    {ok, #{version := Before}} = opendsc_config:snapshot(),
    {ok, Occupied} = gen_sctp:open([
        {ip, {127, 0, 0, 1}}, {port, Port}, {active, false}, binary
    ]),
    try
        ok = gen_sctp:listen(Occupied, true),
        ?assertMatch(
            {error, #{reason := #{outcome := rolled_back, version := Before}}},
            opendsc_config:command(Token, {apply, Before, Bad})
        ),
        ?assertNot(parameter_alarm(<<"in">>))
    after
        ok = gen_sctp:close(Occupied)
    end,
    {ok, #{version := Added}} = opendsc_config:command(Token, {apply, Before, Bad}),
    ?assert(parameter_alarm(<<"in">>)),
    {ok, _} = opendsc_config:command(Token, {apply, Added, sctp_document([], Port, Users)}),
    ?assertNot(parameter_alarm(<<"in">>)),
    ?assertEqual(
        {error, invalid_alarm},
        necto_alarm:raise(
            sctp_parameters_inconsistent,
            {peer, <<"in">>},
            warning,
            #{reason => sctp_parameters_inconsistent}
        )
    ).

parameter_alarm_transport_change(Config) ->
    In = inbound_peer([?REMOTE], [?LOCAL]),
    {Token, Users} = seeded_administrator(),
    Port = start_opendsc([{management_users, Users} | Config], [In], [?LOCAL]),
    start_test_audit_owner(),
    {ok, #{version := Before}} = opendsc_config:snapshot(),
    {ok, #{version := BadVersion}} = opendsc_config:command(
        Token, {apply, Before, inconsistent_document(In, Port, Users)}
    ),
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
    {ok, _} = opendsc_config:command(Token, {apply, BadVersion, sctp_document([Tcp], Port, Users)}),
    ?assertNot(parameter_alarm(<<"in">>)).

parameter_alarm_at_startup(Config) ->
    In = (inbound_peer([?REMOTE], [?LOCAL]))#{<<"sctp_parameters">> => <<"inconsistent">>},
    ok = logger:add_handler(
        opendsc_sctp_parameters_capture,
        opendsc_capture_handler,
        #{level => all, config => #{owner => self()}}
    ),
    try
        start_opendsc(
            [{schema1_fixture, true} | Config], [In], [?LOCAL], [], inconsistent_sets()
        ),
        ?assert(parameter_alarm(<<"in">>)),
        Event = await_json_event(
            <<"diameter.sctp.parameters_inconsistent">>,
            erlang:monotonic_time(millisecond) + 2000
        ),
        PeerContext = maps:get(<<"peer">>, Event),
        ?assertEqual(<<"in.example.net">>, maps:get(<<"configured_origin_host">>, PeerContext)),
        ?assertEqual(<<"inbound">>, maps:get(<<"direction">>, PeerContext)),
        Details = maps:get(<<"details">>, Event),
        ?assertEqual(<<"inconsistent">>, maps:get(<<"sctp_parameter_set">>, Details)),
        ?assertEqual(10, maps:get(<<"assoc_max_retrans">>, Details)),
        ?assertEqual(3, maps:get(<<"path_max_retrans">>, Details)),
        ?assertEqual(1, maps:get(<<"path_count">>, Details))
    after
        ok = logger:remove_handler(opendsc_sctp_parameters_capture)
    end.

parameter_alarm_delivery_retry(Config) ->
    _ = application:load(opendsc),
    Previous = application:get_env(opendsc, config_persist_retry_ms),
    ok = application:set_env(opendsc, config_persist_retry_ms, 50),
    try
        In = inbound_peer([?REMOTE], [?LOCAL]),
        {Token, Users} = seeded_administrator(),
        Port = start_opendsc([{management_users, Users} | Config], [In], [?LOCAL]),
        start_test_audit_owner(),
        {ok, #{version := Before}} = opendsc_config:snapshot(),
        Bad = inconsistent_document(In, Port, Users),
        Good = sctp_document([In], Port, Users),
        {ok, #{version := BadVersion}} = without_alarm(fun() ->
            opendsc_config:command(Token, {apply, Before, Bad})
        end),
        await_parameter_alarm(true, erlang:monotonic_time(millisecond) + 5000),
        {ok, #{version := GoodVersion}} = without_alarm(fun() ->
            opendsc_config:command(Token, {apply, BadVersion, Good})
        end),
        await_parameter_alarm(false, erlang:monotonic_time(millisecond) + 5000),
        {ok, #{version := LatestGood}} = without_alarm(fun() ->
            {ok, #{version := NextBad}} = opendsc_config:command(
                Token, {apply, GoodVersion, Bad}
            ),
            ?assertMatch(
                #{action := raise},
                maps:get(
                    {sctp_parameters_inconsistent, <<"in">>},
                    maps:get(alarm_pending, sys:get_state(opendsc_config))
                )
            ),
            Result = opendsc_config:command(Token, {apply, NextBad, Good}),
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
            {ok, #{version := NextBad}} = opendsc_config:command(
                Token, {apply, LatestGood, Bad}
            ),
            {ok, _} = opendsc_config:command(
                Token, {apply, NextBad, sctp_document([], Port, Users)}
            ),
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
        {Token, Users} = seeded_administrator(),
        Port = start_opendsc([{management_users, Users} | Config], [In], [?LOCAL]),
        start_test_audit_owner(),
        {ok, #{version := Before}} = opendsc_config:snapshot(),
        {ok, _} = opendsc_config:command(
            Token, {apply, Before, inconsistent_document(In, Port, Users)}
        ),
        ?assert(parameter_alarm(<<"in">>)),
        Store = whereis(necto_alarm_store),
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
    Pid = whereis(necto_alarm),
    ?assert(is_pid(Pid)),
    true = unregister(necto_alarm),
    try
        Fun()
    after
        true = register(necto_alarm, Pid)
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

inconsistent_document(Peer, Port, Users) ->
    schema1_sctp_document(
        [Peer#{<<"sctp_parameters">> => <<"inconsistent">>}],
        Port,
        Users,
        inconsistent_sets()
    ).

inconsistent_sets() ->
    #{<<"inconsistent">> => #{<<"path_max_retrans">> => 3, <<"assoc_max_retrans">> => 10}}.

parameter_alarm(Id) ->
    case necto_alarm:active() of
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

held_alarm_apply(Token, Version, Document, Decision, ExpectedAlarm) ->
    Parent = self(),
    GateToken = make_ref(),
    ok = opendsc_config:test_hook(fun
        (before_commit, _) ->
            Parent ! {parameter_alarm_gate, GateToken, self()},
            receive
                {parameter_alarm_release, GateToken} -> Decision
            after 10000 -> error(parameter_alarm_gate_timeout)
            end;
        (_, _) ->
            continue
    end),
    Worker = spawn(fun() ->
        Parent ! {
            parameter_alarm_applied,
            GateToken,
            self(),
            opendsc_config:command(Token, {apply, Version, Document})
        }
    end),
    Gate =
        receive
            {parameter_alarm_gate, GateToken, Pid} -> Pid
        after 10000 -> error(parameter_alarm_gate_not_reached)
        end,
    try
        ?assertEqual(ExpectedAlarm, parameter_alarm(<<"in">>))
    after
        Gate ! {parameter_alarm_release, GateToken},
        ok = opendsc_config:test_hook(undefined)
    end,
    receive
        {parameter_alarm_applied, GateToken, Worker, Result} -> Result
    after 10000 -> error(parameter_alarm_apply_timeout)
    end.

inbound_cer(Config) ->
    {Local, Remote, _} = protocol_endpoints(Config),
    Port = start_opendsc(
        [{schema1_fixture, true} | Config],
        [inbound_peer([ip_text(Remote)], [ip_text(Local)])],
        [ip_text(Local)]
    ),
    {Socket, _} = client(Remote, Local, Port, <<"in.example.net">>),
    gen_sctp:close(Socket).

wildcard_inbound(Config) ->
    Port = start_opendsc(
        [{schema1_fixture, true} | Config],
        [inbound_peer([?REMOTE], [<<"0.0.0.0">>])],
        [<<"0.0.0.0">>]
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
        [{schema1_fixture, true} | Config],
        [inbound_peer([?REMOTE, <<"127.0.0.3">>], [?LOCAL, <<"127.0.0.4">>])], [
            ?LOCAL, <<"127.0.0.4">>
        ]
    ),
    {ok, S} = gen_sctp:open([{ip, {127, 0, 0, 2}}, {ip, {127, 0, 0, 3}}, {active, false}, binary]),
    {ok, Assoc} = gen_sctp:connect(S, {127, 0, 0, 1}, Port, [{active, false}]),
    ok = gen_sctp:send(S, Assoc, 0, cer()),
    ?assertEqual(2001, result_code(recv(S))),
    gen_sctp:close(S).

wrong_remote_rejected(Config) ->
    with_admission_capture(fun() ->
        Port = start_opendsc(
            [{schema1_fixture, true} | Config],
            [inbound_peer([<<"127.0.0.9">>], [?LOCAL])],
            [?LOCAL]
        ),
        {ok, S} = gen_sctp:open([
            {ip, {127, 0, 0, 2}},
            {ip, {127, 0, 0, 3}},
            {active, false},
            binary
        ]),
        try
            {ok, Assoc} = gen_sctp:connect(S, {127, 0, 0, 1}, Port, [{active, false}]),
            ok = gen_sctp:send(
                S,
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
            ?assertEqual(3010, result_code(recv(S))),
            Rejected = await_json_event(
                <<"diameter.peer.admission_rejected">>,
                erlang:monotonic_time(millisecond) + 2000
            ),
            ?assertEqual(
                <<"sctp_remote_address_mismatch">>,
                opendsc_log_test_helpers:field(Rejected, <<"reason">>)
            ),
            ?assertEqual(
                lists:sort([<<"127.0.0.2">>, <<"127.0.0.3">>]),
                lists:sort(
                    opendsc_log_test_helpers:field(Rejected, <<"offending_remote_addresses">>)
                )
            )
        after
            gen_sctp:close(S)
        end
    end).

extra_remote_rejected(Config) ->
    with_admission_capture(fun() ->
        Port = start_opendsc(
            [{schema1_fixture, true} | Config], [inbound_peer([?REMOTE], [?LOCAL])], [?LOCAL]
        ),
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
            ?assertEqual(3010, result_code(recv(Socket))),
            Rejected = await_json_event(
                <<"diameter.peer.admission_rejected">>,
                erlang:monotonic_time(millisecond) + 2000
            ),
            ?assertEqual(
                <<"sctp_remote_address_mismatch">>,
                opendsc_log_test_helpers:field(Rejected, <<"reason">>)
            ),
            ?assertEqual(
                [<<"127.0.0.3">>],
                opendsc_log_test_helpers:field(Rejected, <<"offending_remote_addresses">>)
            )
        after
            ok = gen_sctp:close(Socket)
        end
    end).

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
    {Token, Users} = seeded_administrator(),
    Port = start_opendsc(
        [{schema1_fixture, true}, {management_users, Users} | Config], [In, Other], Local
    ),
    start_test_audit_owner(),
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
                Parent !
                    {sctp_removed,
                        opendsc_config:command(
                            Token,
                            {apply, Before, schema1_sctp_document([Other], Port, Users)}
                        )}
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
                    {sctp_removed, {ok, #{outcome := applied, version := Version}}} -> Version
                after 5000 -> ct:fail(sctp_removal_timeout)
                end,
            ?assertEqual(Stable, sctp_listener(Port + 2)),
            watchdog(SO, AO, <<"other.example.net">>),
            Replacement = In#{
                <<"id">> => <<"replacement">>,
                <<"origin_host">> => <<"replacement.example.net">>,
                <<"sctp_parameters">> => <<"tuned">>
            },
            Candidate = schema1_sctp_document(
                [Replacement, Other],
                Port,
                Users,
                #{<<"tuned">> => #{<<"heartbeat_ms">> => 5000}}
            ),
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
                    {error, #{
                        reason := #{outcome := rolled_back, version := Removed},
                        operation_id := OperationId
                    }} when is_binary(OperationId),
                    opendsc_config:command(Token, {apply, Removed, Candidate})
                ),
                ?assertEqual(Stable, sctp_listener(Port + 2)),
                watchdog(SO, AO, <<"other.example.net">>)
            after
                gen_sctp:close(Occupied)
            end,
            ?assertMatch(
                {ok, #{outcome := applied}},
                opendsc_config:command(Token, {apply, Removed, Candidate})
            ),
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

sctp_document(Peers, Port, Users) ->
    schema1_sctp_document(Peers, Port, Users).

schema1_sctp_document(Peers, Port, Users) ->
    schema1_sctp_document(Peers, Port, Users, #{}).

schema1_sctp_document(Peers, Port, Users, ParameterSets) ->
    #{
        <<"schema_version">> => 1,
        <<"peers">> => [schema1_fixture_peer(Peer, Port) || Peer <- Peers],
        <<"routes">> => [],
        <<"partners">> => test_partners(Peers),
        <<"roles">> => [],
        <<"management_users">> => Users,
        <<"sctp_parameter_sets">> => ParameterSets
    }.

seeded_administrator() ->
    Token = base64:encode(crypto:strong_rand_bytes(32), #{mode => urlsafe, padding => false}),
    Digest = binary:encode_hex(crypto:hash(sha256, Token), lowercase),
    User = #{
        <<"user_id">> => <<"admin">>,
        <<"role">> => <<"administrator">>,
        <<"enabled">> => true,
        <<"tokens">> => [
            #{<<"token_id">> => <<"seed">>, <<"token_digest">> => Digest, <<"created_at">> => 1}
        ]
    },
    {Token, [User]}.

start_test_audit_owner() ->
    Child = #{
        id => audit,
        start =>
            {necto_audit, start_link, [
                #{
                    write => fun(_, _, _) -> ok end,
                    recover => fun(_) -> {ok, []} end,
                    sequence => necto_audit:sequence_test()
                }
            ]},
        restart => temporary,
        type => worker,
        modules => [necto_audit]
    },
    {ok, _} = supervisor:start_child(necto_audit_sup, Child),
    ok.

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

sctp_incoming_maxlen(Config) ->
    Previous = application:get_env(opendsc, incoming_maxlen),
    ok = application:set_env(opendsc, incoming_maxlen, 512),
    try
        {Local, Remote, _Family} = protocol_endpoints(Config),
        LocalText = ip_text(Local),
        RemoteText = ip_text(Remote),
        Mme = (inbound_peer([RemoteText], [LocalText]))#{
            <<"id">> => <<"mme">>, <<"origin_host">> => <<"mme.example.net">>
        },
        Hss = (inbound_peer([RemoteText], [LocalText]))#{
            <<"id">> => <<"hss">>,
            <<"origin_host">> => <<"hss.example.net">>,
            <<"listener_id">> => <<"sctp2">>
        },
        Route = #{
            <<"realm">> => <<"home.example.net">>,
            <<"application_id">> => 16777251,
            <<"peer_id">> => <<"hss">>
        },
        Port = start_opendsc([{schema1_fixture, true} | Config], [Mme, Hss], [LocalText], [Route]),
        {SM, AM} = client(Remote, Local, Port, <<"mme.example.net">>),
        try
            {SH, AH} = client(Remote, Local, Port + 2, <<"hss.example.net">>),
            try
                await_live_connections(2, erlang:monotonic_time(millisecond) + 5000),
                await_dispatch_ready(erlang:monotonic_time(millisecond) + 5000),
                lists:foreach(
                    fun(Connection) ->
                        Caps = proplists:get_value(caps, Connection),
                        {_, Host} = proplists:get_value(origin_host, Caps),
                        {_, Realm} = proplists:get_value(origin_realm, Caps),
                        {_, Product} = proplists:get_value(product_name, Caps),
                        ?assert(is_binary(Host) andalso is_binary(Realm) andalso is_binary(Product))
                    end,
                    diameter:service_info(opendsc, connections)
                ),
                ok = gen_sctp:send(SM, AM, 0, sized_relay_request(516, 123, 456)),
                ?assertEqual({error, timeout}, recv_on(SH, AH, erlang:monotonic_time(millisecond) + 500)),
                ?assertEqual({error, timeout}, recv_on(SM, AM, erlang:monotonic_time(millisecond) + 200)),
                ok = gen_sctp:send(SM, AM, 0, sized_relay_request(512, 124, 457)),
                {ok, #diameter_packet{header = Header}} = recv_relay_request(SH, AH),
                ?assertEqual(457, Header#diameter_header.end_to_end_id)
            after
                ok = gen_sctp:close(SH)
            end
        after
            ok = gen_sctp:close(SM)
        end
    after
        case Previous of
            {ok, Value} -> application:set_env(opendsc, incoming_maxlen, Value);
            undefined -> application:unset_env(opendsc, incoming_maxlen)
        end
    end.

sized_relay_request(Size, Hop, End) ->
    sized_packet(relay_request(Hop, End), Size).

sized_packet(<<1, _Length:24, Body/binary>>, Size) ->
    ExtraSize = Size - 4 - byte_size(Body),
    true = ExtraSize >= 8 andalso ExtraSize rem 4 =:= 0,
    DataSize = ExtraSize - 8,
    <<1, Size:24, Body/binary, 9999:32, 0:8, ExtraSize:24, 0:(DataSize * 8)>>.

sctp_oversized_cea(Config) ->
    Previous = application:get_env(opendsc, incoming_maxlen),
    ok = application:set_env(opendsc, incoming_maxlen, 512),
    try
        {Local, Remote, Family} = protocol_endpoints(Config),
        {ok, Listener} = gen_sctp:open([
            Family, {ip, Remote}, {port, 0}, {active, false}, binary
        ]),
        try
            ok = gen_sctp:listen(Listener, true),
            {ok, Port} = inet:port(Listener),
            Peer = (outbound_peer(Port))#{
                <<"addresses">> => [ip_text(Remote)],
                <<"local_addresses">> => [ip_text(Local)]
            },
            start_opendsc([{schema1_fixture, true} | Config], [Peer], []),
            {ok, First} = accept(Listener),
            {ok, #diameter_packet{header = FirstHeader}} = recv_on(Listener, First),
            ok = gen_sctp:send(
                Listener, First, 0, sized_packet(cea(FirstHeader, <<"out.example.net">>, Remote), 516)
            ),
            await_sctp_closed(Listener, First, erlang:monotonic_time(millisecond) + 3000),
            ?assertEqual([], opendsc_registry:routing_owners(<<"out">>)),
            {ok, Second} = accept(Listener),
            {ok, #diameter_packet{header = SecondHeader}} = recv_on(Listener, Second),
            ok = gen_sctp:send(
                Listener, Second, 0, sized_packet(cea(SecondHeader, <<"out.example.net">>, Remote), 512)
            ),
            await_live_connections(1, erlang:monotonic_time(millisecond) + 5000),
            ?assertMatch([_], opendsc_registry:routing_owners(<<"out">>))
        after
            gen_sctp:close(Listener)
        end
    after
        case Previous of
            {ok, Value} -> application:set_env(opendsc, incoming_maxlen, Value);
            undefined -> application:unset_env(opendsc, incoming_maxlen)
        end
    end.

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
    Port = start_opendsc([{schema1_fixture, true} | Config], [Mme, Hss], [?LOCAL], [Route]),
    {SM, AM} = client({127, 0, 0, 2}, Port, <<"mme.example.net">>),
    {SH, AH} = client({127, 0, 0, 3}, Port + 2, <<"hss.example.net">>),
    await_live_connections(2, erlang:monotonic_time(millisecond) + 5000),
    await_dispatch_ready(erlang:monotonic_time(millisecond) + 5000),
    ok = gen_sctp:send(SM, AM, 0, relay_request(123, 456)),
    {ok, #diameter_packet{header = FH} = Forward} = recv_relay_request(SH, AH),
    ?assertEqual(316, FH#diameter_header.cmd_code),
    ?assertNotEqual(123, FH#diameter_header.hop_by_hop_id),
    ?assertEqual(456, FH#diameter_header.end_to_end_id),
    ok = gen_sctp:send(
        SH, AH, 0, opendsc_s6a_peer:encode(opendsc_s6a_peer:answer(Forward))
    ),
    {ok, #diameter_packet{header = RH}} = recv_on(SM, AM),
    ?assertEqual(123, RH#diameter_header.hop_by_hop_id),
    ?assertEqual(456, RH#diameter_header.end_to_end_id),
    ?assertEqual(false, RH#diameter_header.is_request),
    gen_sctp:close(SH),
    await_live_connections(1, erlang:monotonic_time(millisecond) + 5000),
    await_routing_owners(<<"hss">>, [], erlang:monotonic_time(millisecond) + 5000),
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
    {Token, Users} = seeded_administrator(),
    Port = start_opendsc([{management_users, Users} | Config], [Mme, Hss], [?LOCAL]),
    start_test_audit_owner(),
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
        Document = (schema1_sctp_document([Mme, Hss], Port, Users))#{
            <<"routes">> => [Route]
        },
        {ok, _} = opendsc_config:command(Token, {apply, Version, Document}),
        await_dispatch_ready(erlang:monotonic_time(millisecond) + 5000),
        ok = gen_sctp:send(SM, AM, 0, relay_request(567, 678)),
        {ok, #diameter_packet{header = ForwardHeader} = Forward} = recv_relay_request(SH, AH),
        ?assertEqual(316, ForwardHeader#diameter_header.cmd_code),
        ok = gen_sctp:send(
            SH,
            AH,
            0,
            opendsc_s6a_peer:encode(opendsc_s6a_peer:answer(Forward))
        ),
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
    Port = start_opendsc([{schema1_fixture, true} | Config], [Mme, Hss], [?LOCAL], [Route]),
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
    Port = start_opendsc([{schema1_fixture, true} | Config], [Mme, Hss], [?LOCAL]),
    {SM, AM} = client({127, 0, 0, 2}, Port, <<"mme.example.net">>),
    {SH, AH} = client({127, 0, 0, 3}, Port + 2, <<"hss.example.net">>),
    try
        await_live_connections(2, erlang:monotonic_time(millisecond) + 5000),
        await_dispatch_ready(erlang:monotonic_time(millisecond) + 5000),
        Request = opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 321, 654, false),
        DirectRequest = Request#diameter_packet{
            avps = Request#diameter_packet.avps ++ [avp(293, <<"hss.example.net">>)]
        },
        ok = gen_sctp:send(SM, AM, 0, opendsc_s6a_peer:encode(DirectRequest)),
        {ok, #diameter_packet{header = FH} = Forward} = recv_relay_request(SH, AH),
        ?assertEqual(654, FH#diameter_header.end_to_end_id),
        ok = gen_sctp:send(
            SH, AH, 0, opendsc_s6a_peer:encode(opendsc_s6a_peer:answer(Forward))
        ),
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
    Port = start_opendsc([{schema1_fixture, true} | Config], [Mme, Hss], [?LOCAL], [Route]),
    {SM, AM} = client({127, 0, 0, 2}, Port, <<"mme.example.net">>),
    {SH, AH} = client({127, 0, 0, 3}, Port + 2, <<"hss.example.net">>),
    try
        await_live_connections(2, erlang:monotonic_time(millisecond) + 5000),
        await_dispatch_ready(erlang:monotonic_time(millisecond) + 5000),
        ok = gen_sctp:send(SM, AM, 0, relay_request(1001, 2001)),
        ok = gen_sctp:send(SM, AM, 0, relay_request(1002, 2002)),
        {ok, Forward1} = recv_relay_request(SH, AH),
        {ok, Forward2} = recv_relay_request(SH, AH),
        ?assertEqual(
            [2001, 2002],
            lists:sort([
                (Forward1#diameter_packet.header)#diameter_header.end_to_end_id,
                (Forward2#diameter_packet.header)#diameter_header.end_to_end_id
            ])
        ),
        ok = gen_sctp:send(
            SH, AH, 0, opendsc_s6a_peer:encode(opendsc_s6a_peer:answer(Forward2))
        ),
        ok = gen_sctp:send(
            SH, AH, 0, opendsc_s6a_peer:encode(opendsc_s6a_peer:answer(Forward1))
        ),
        {ok, Reply1} = recv_on(SM, AM),
        {ok, Reply2} = recv_on(SM, AM),
        Replies = lists:sort([
            {
                (Reply1#diameter_packet.header)#diameter_header.hop_by_hop_id,
                (Reply1#diameter_packet.header)#diameter_header.end_to_end_id
            },
            {
                (Reply2#diameter_packet.header)#diameter_header.hop_by_hop_id,
                (Reply2#diameter_packet.header)#diameter_header.end_to_end_id
            }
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
    Port = start_opendsc([{schema1_fixture, true} | Config], [Mme, Hss], [?LOCAL], [Route]),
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
            s6a_cer(<<"mme.example.net">>, <<"example.net">>, {127, 0, 0, 2})
        ),
        {ok, #diameter_packet{msg = CEA}} = opendsc_test_peer:recv(SM, 2000),
        ?assertEqual(2001, result_code(CEA)),
        await_live_connections(2, erlang:monotonic_time(millisecond) + 5000),
        await_dispatch_ready(erlang:monotonic_time(millisecond) + 5000),
        ok = gen_tcp:send(SM, relay_request(123, 456)),
        {ok, #diameter_packet{header = FH} = Forward} = recv_relay_request(SH, AH),
        ?assertEqual(316, FH#diameter_header.cmd_code),
        ?assertEqual(456, FH#diameter_header.end_to_end_id),
        ok = gen_sctp:send(
            SH, AH, 0, opendsc_s6a_peer:encode(opendsc_s6a_peer:answer(Forward))
        ),
        {ok, #diameter_packet{header = RH, avps = ReplyAvps}} =
            opendsc_test_peer:recv(SM, 2000),
        ?assertEqual(123, RH#diameter_header.hop_by_hop_id),
        ?assertEqual(456, RH#diameter_header.end_to_end_id),
        ?assertEqual(false, RH#diameter_header.is_request),
        ?assert(
            lists:any(
                fun
                    (#diameter_avp{code = 268, data = <<2001:32>>}) -> true;
                    (_) -> false
                end,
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
    Port = start_opendsc([{schema1_fixture, true} | Config], [Mme, Hss], [?LOCAL], [Route]),
    {SM, AM} = client({127, 0, 0, 2}, Port, <<"mme.example.net">>),
    {ok, SH} = tcp_client({127, 0, 0, 3}, Port + 1, <<"hss.example.net">>),
    try
        await_live_connections(2, erlang:monotonic_time(millisecond) + 5000),
        await_dispatch_ready(erlang:monotonic_time(millisecond) + 5000),
        ok = gen_sctp:send(SM, AM, 0, relay_request(123, 456)),
        {ok, #diameter_packet{header = FH} = Forward} = opendsc_test_peer:recv(SH, 2000),
        ?assertEqual(316, FH#diameter_header.cmd_code),
        ok = gen_tcp:send(SH, opendsc_s6a_peer:encode(opendsc_s6a_peer:answer(Forward))),
        {ok, #diameter_packet{header = RH, avps = ReplyAvps}} = recv_on(SM, AM),
        ?assertEqual(123, RH#diameter_header.hop_by_hop_id),
        ?assertEqual(456, RH#diameter_header.end_to_end_id),
        ?assert(
            lists:any(
                fun
                    (#diameter_avp{code = 268, data = <<2001:32>>}) -> true;
                    (_) -> false
                end,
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
    Port = start_opendsc(
        [{schema1_fixture, true} | Config], [Mme, Backup, Primary], [?LOCAL], [Route]
    ),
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
        ok = gen_tcp:send(
            Fallback, opendsc_s6a_peer:encode(opendsc_s6a_peer:answer(Retry))
        ),
        {ok, #diameter_packet{header = ReplyHeader, avps = ReplyAvps}} =
            opendsc_test_peer:recv(MME, 2000),
        ?assertEqual(123, ReplyHeader#diameter_header.hop_by_hop_id),
        ?assertEqual(456, ReplyHeader#diameter_header.end_to_end_id),
        ?assert(
            lists:any(
                fun
                    (#diameter_avp{code = 268, data = <<2001:32>>}) ->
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
    Port = start_opendsc(
        [{schema1_fixture, true} | Config], [Mme, Primary, Backup], [?LOCAL], [Route]
    ),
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
        ok = gen_sctp:send(
            SS, AS, 0, opendsc_s6a_peer:encode(opendsc_s6a_peer:answer(Retry))
        ),
        {ok, #diameter_packet{header = ReplyHeader, avps = ReplyAvps}} =
            opendsc_test_peer:recv(MME, 2000),
        ?assertEqual(789, ReplyHeader#diameter_header.hop_by_hop_id),
        ?assertEqual(987, ReplyHeader#diameter_header.end_to_end_id),
        ?assert(
            lists:any(
                fun
                    (#diameter_avp{code = 268, data = <<2001:32>>}) -> true;
                    (_) -> false
                end,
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
    Port = start_opendsc([{schema1_fixture, true} | Config], [Mme, Hss, Sgsn], [?LOCAL], [Route]),
    {ok, MME} = tcp_client({127, 0, 0, 4}, Port + 1, <<"mme.example.net">>),
    {SH, AH} = client({127, 0, 0, 2}, Port, <<"hss.example.net">>),
    {SS, AS} = client({127, 0, 0, 3}, Port + 2, <<"sgsn.example.net">>),
    try
        await_live_connections(3, erlang:monotonic_time(millisecond) + 5000),
        await_dispatch_ready(erlang:monotonic_time(millisecond) + 5000),
        ok = gen_tcp:send(MME, relay_request(321, 654)),
        {ok, #diameter_packet{header = FirstHeader} = First} = recv_relay_request(SH, AH),
        ?assertEqual(316, FirstHeader#diameter_header.cmd_code),
        ErrorAnswer = opendsc_s6a_peer:answer(First, 3004),
        ok = gen_sctp:send(SH, AH, 0, opendsc_s6a_peer:encode(ErrorAnswer)),
        {ok, #diameter_packet{header = RetryHeader} = Retry} = recv_relay_request(SS, AS),
        ?assertEqual(316, RetryHeader#diameter_header.cmd_code),
        ?assert(RetryHeader#diameter_header.is_retransmitted),
        ok = gen_sctp:send(
            SS, AS, 0, opendsc_s6a_peer:encode(opendsc_s6a_peer:answer(Retry))
        ),
        {ok, #diameter_packet{header = ReplyHeader, avps = ReplyAvps}} =
            opendsc_test_peer:recv(MME, 2000),
        ?assertEqual(321, ReplyHeader#diameter_header.hop_by_hop_id),
        ?assertEqual(654, ReplyHeader#diameter_header.end_to_end_id),
        ?assert(
            lists:any(
                fun
                    (#diameter_avp{code = 268, data = <<2001:32>>}) -> true;
                    (_) -> false
                end,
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
    ok = gen_tcp:send(Socket, s6a_cer(Host, <<"example.net">>, Ip)),
    case opendsc_test_peer:recv(Socket, 5000) of
        {ok, #diameter_packet{msg = Answer}} ->
            case result_code(Answer) of
                2001 ->
                    {ok, Socket};
                Code ->
                    gen_tcp:close(Socket),
                    {error, {cea_result_code, Code}}
            end;
        Error ->
            gen_tcp:close(Socket),
            Error
    end.

s6a_cer(Host, Realm, Address) ->
    opendsc_test_peer:packet([
        'CER',
        {'Origin-Host', Host},
        {'Origin-Realm', Realm},
        {'Host-IP-Address', [Address]},
        {'Vendor-Id', 10415},
        {'Product-Name', <<"test">>},
        {'Auth-Application-Id', [16777251]}
    ]).

client(Ip, Port, Host) ->
    client(Ip, {127, 0, 0, 1}, Port, Host).

client(Ip, Target, Port, Host) ->
    {ok, S} = gen_sctp:open([ip_family(Ip), {ip, Ip}, {active, false}, binary]),
    {ok, Assoc} = gen_sctp:connect(S, Target, Port, [{active, false}]),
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

relay_request(16777251, Hop, End) ->
    opendsc_s6a_peer:encode(
        opendsc_s6a_peer:request(316, Hop, End, false)
    );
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
    {Local, Remote, Family} = protocol_endpoints(Config),
    {ok, L} = gen_sctp:open([Family, {ip, Remote}, {port, 0}, {active, false}, binary]),
    ok = gen_sctp:listen(L, true),
    {ok, Port} = inet:port(L),
    Peer = (outbound_peer(Port))#{
        <<"addresses">> => [ip_text(Remote)],
        <<"local_addresses">> => [ip_text(Local)]
    },
    start_opendsc([{schema1_fixture, true} | Config], [Peer], []),
    {ok, Assoc} = accept(L),
    {ok, Addresses} = inet:peernames(L, Assoc),
    ?assert(
        lists:any(fun({Address, SourcePort}) -> Address =:= Local andalso SourcePort > 0 end, Addresses)
    ),
    {ok, #diameter_packet{header = H}} = recv_on(L, Assoc),
    ok = gen_sctp:send(L, Assoc, 0, cea(H, <<"out.example.net">>, Remote)),
    await_live_connections(1, erlang:monotonic_time(millisecond) + 5000),
    [Owner] = opendsc_registry:routing_owners(maps:get(<<"id">>, Peer)),
    Context = opendsc_registry:routing_context(Owner),
    ?assertEqual([Local], maps:get(sctp_local_addresses, Context)),
    ?assertEqual([Remote], maps:get(sctp_remote_addresses, Context)),
    gen_sctp:close(L).

outbound_fixed_source_port(Config) ->
    Remote = {127, 0, 0, 2},
    {ok, Listener} = gen_sctp:open([{ip, Remote}, {port, 0}, {active, false}, binary]),
    try
        ok = gen_sctp:listen(Listener, true),
        {ok, RemotePort} = inet:port(Listener),
        LocalPort = reserve_test_port(true),
        Peer = (outbound_peer(RemotePort))#{<<"local_port">> => LocalPort},
        start_opendsc([{schema1_fixture, true} | Config], [Peer], []),
        {ok, Assoc} = accept(Listener),
        {ok, Addresses} = inet:peernames(Listener, Assoc),
        ?assert(lists:member({{127, 0, 0, 1}, LocalPort}, Addresses)),
        {ok, #diameter_packet{header = Header}} = recv_on(Listener, Assoc),
        ok = gen_sctp:send(Listener, Assoc, 0, cea(Header, <<"out.example.net">>, Remote)),
        await_live_connections(1, erlang:monotonic_time(millisecond) + 5000)
    after
        ok = gen_sctp:close(Listener)
    end.

capabilities_deadlines(Config) ->
    {Local, Remote, Family} = protocol_endpoints(Config),
    with_admission_capture(fun() ->
        Port = start_opendsc(
            [{schema1_fixture, true} | Config],
            [inbound_peer([ip_text(Remote)], [ip_text(Local)])],
            [ip_text(Local)]
        ),
        {ok, Socket} = gen_sctp:open([Family, {ip, Remote}, {active, false}, binary]),
        try
            {ok, Assoc} = gen_sctp:connect(Socket, Local, Port, []),
            Start = erlang:monotonic_time(millisecond),
            await_sctp_closed(Socket, Assoc#sctp_assoc_change.assoc_id, Start + 4000),
            Elapsed = erlang:monotonic_time(millisecond) - Start,
            ?assert(Elapsed >= 900 andalso Elapsed < 4000),
            Events = await_capabilities_events(
                [
                    <<"diameter.peer.capx_timeout">>,
                    <<"diameter.sctp.association_up">>,
                    <<"diameter.sctp.association_down">>
                ],
                erlang:monotonic_time(millisecond) + 5000,
                #{}
            ),
            Timeout = maps:get(<<"diameter.peer.capx_timeout">>, Events),
            opendsc_peer_SUITE:assert_capx_context(Timeout, <<"inbound">>, Local, Remote),
            ?assertEqual(null, opendsc_log_test_helpers:field(Timeout, <<"peer_id">>)),
            ?assertEqual(null, opendsc_log_test_helpers:field(Timeout, <<"peer_origin_host">>)),
            Up = maps:get(<<"diameter.sctp.association_up">>, Events),
            Down = maps:get(<<"diameter.sctp.association_down">>, Events),
            assert_anonymous_association(Up),
            assert_anonymous_association(Down),
            await_live_connections(0, erlang:monotonic_time(millisecond) + 2000),
            ?assertEqual([], opendsc_registry:routing_owners(<<"in">>))
        after
            gen_sctp:close(Socket)
        end
    end),
    cleanup_state_fixture(),
    with_admission_capture(fun() ->
        {ok, Listener} = gen_sctp:open([Family, {ip, Remote}, {active, false}, binary]),
        try
            ok = gen_sctp:listen(Listener, true),
            {ok, RemotePort} = inet:port(Listener),
            Peer = (outbound_peer(RemotePort))#{
                <<"addresses">> => [ip_text(Remote)],
                <<"local_addresses">> => [ip_text(Local)]
            },
            start_opendsc([{schema1_fixture, true} | Config], [Peer], []),
            {ok, Assoc} = accept(Listener),
            Start = erlang:monotonic_time(millisecond),
            {ok, #diameter_packet{header = #diameter_header{cmd_code = 257}}} =
                recv_on(Listener, Assoc),
            await_sctp_closed(Listener, Assoc, Start + 2500),
            ?assert(erlang:monotonic_time(millisecond) - Start >= 900),
            Timeout = await_json_event(<<"diameter.peer.capx_timeout">>, Start + 3000),
            opendsc_peer_SUITE:assert_capx_context(Timeout, <<"outbound">>, Local, Remote),
            ?assertEqual(<<"out">>, opendsc_log_test_helpers:field(Timeout, <<"peer_id">>)),
            ?assertEqual(
                <<"configuration">>, opendsc_log_test_helpers:field(Timeout, <<"identity_source">>)
            ),
            await_live_connections(0, erlang:monotonic_time(millisecond) + 2000),
            ?assertEqual([], opendsc_registry:routing_owners(<<"out">>))
        after
            gen_sctp:close(Listener)
        end
    end).

await_capabilities_events([], _Deadline, Events) ->
    Events;
await_capabilities_events(Pending, Deadline, Events) ->
    Remaining = Deadline - erlang:monotonic_time(millisecond),
    if
        Remaining =< 0 ->
            ct:fail({missing_log_events, Pending});
        true ->
            receive
                {json_log, Bin} ->
                    Log = json:decode(Bin),
                    Event = maps:get(<<"event">>, Log),
                    case lists:member(Event, Pending) of
                        true ->
                            await_capabilities_events(
                                lists:delete(Event, Pending), Deadline, Events#{Event => Log}
                            );
                        false ->
                            await_capabilities_events(Pending, Deadline, Events)
                    end
            after Remaining ->
                ct:fail({missing_log_events, Pending})
            end
    end.

concurrent_duplicate_admission(Config) ->
    with_admission_capture(fun() ->
        Port = start_opendsc(
            [{schema1_fixture, true} | Config], [inbound_peer([?REMOTE], [?LOCAL])], [?LOCAL]
        ),
        {WinnerSocket, WinnerAssoc} = client({127, 0, 0, 2}, Port, <<"in.example.net">>),
        Clients = [
            begin
                {ok, Socket} = gen_sctp:open([{ip, {127, 0, 0, 2}}, {active, false}, binary]),
                {ok, Assoc} = gen_sctp:connect(Socket, {127, 0, 0, 1}, Port, []),
                {Socket, Assoc}
            end
         || _ <- lists:seq(1, 7)
        ],
        try
            SendResults = [
                gen_sctp:send(Socket, Assoc, 0, cer())
             || {Socket, Assoc} <- Clients
            ],
            ?assertEqual(lists:duplicate(7, ok), SendResults),
            Rejections = [
                await_json_event(
                    <<"diameter.peer.admission_rejected">>,
                    erlang:monotonic_time(millisecond) + 2000
                )
             || _ <- lists:seq(1, 7)
            ],
            ?assertEqual(
                lists:duplicate(7, <<"duplicate_connection">>),
                [
                    opendsc_log_test_helpers:field(Rejected, <<"reason">>)
                 || Rejected <- Rejections
                ]
            ),
            await_live_connections(1, erlang:monotonic_time(millisecond) + 2000),
            ?assertEqual(1, length(diameter:service_info(opendsc, connections))),
            ?assertEqual(1, length(opendsc_registry:routing_owners(<<"in">>))),
            await_duplicate_alarm(erlang:monotonic_time(millisecond) + 2000),
            ok = gen_sctp:send(
                WinnerSocket,
                WinnerAssoc,
                0,
                opendsc_test_peer:packet([
                    'DWR',
                    {'Origin-Host', <<"in.example.net">>},
                    {'Origin-Realm', <<"example.net">>}
                ])
            ),
            ?assertEqual(2001, result_code(recv(WinnerSocket)))
        after
            lists:foreach(fun({Socket, _}) -> gen_sctp:close(Socket) end, Clients),
            ok = gen_sctp:close(WinnerSocket)
        end
    end).

immediate_close_before_endpoint_registration(Config) ->
    with_admission_capture(fun() ->
        {Local, Remote, _Family} = protocol_endpoints(Config),
        Port = start_opendsc(
            [{schema1_fixture, true} | Config],
            [inbound_peer([ip_text(Remote)], [ip_text(Local)])],
            [ip_text(Local)]
        ),
        {ok, Socket} = gen_sctp:open([{ip, Remote}, {active, false}, binary]),
        Token = make_ref(),
        Parent = self(),
        ok = opendsc_sctp_transport:test_endpoint_observer(fun(Transport) ->
            Parent ! {endpoint_observer_paused, Token, Transport, self()},
            receive
                {endpoint_observer_continue, Token} -> ok
            after 5000 ->
                error(endpoint_observer_timeout)
            end
        end),
        try
            {ok, _Assoc} = gen_sctp:connect(Socket, Local, Port, []),
            {Transport, Observer} = receive
                {endpoint_observer_paused, Token, Pid, ObserverPid} -> {Pid, ObserverPid}
            after 3000 ->
                ct:fail(sctp_endpoint_observer_not_reached)
            end,
            Monitor = erlang:monitor(process, Transport),
            ok = gen_sctp:close(Socket),
            receive
                {'DOWN', Monitor, process, Transport, _} -> ok
            after 3000 ->
                ct:fail(sctp_transport_did_not_close)
            end,
            Observer ! {endpoint_observer_continue, Token},
            Deadline = erlang:monotonic_time(millisecond) + 3000,
            Up = await_json_event(<<"diameter.sctp.association_up">>, Deadline),
            Down = await_json_event(<<"diameter.sctp.association_down">>, Deadline),
            assert_anonymous_association(Up),
            assert_anonymous_association(Down),
            ?assertEqual(<<"sctp">>, opendsc_log_test_helpers:field(Up, <<"transport_protocol">>)),
            ?assertEqual(
                <<"sctp">>, opendsc_log_test_helpers:field(Down, <<"transport_protocol">>)
            ),
            ?assertEqual(null, opendsc_log_test_helpers:field(Up, <<"local_address">>)),
            ?assertEqual(null, opendsc_log_test_helpers:field(Up, <<"remote_address">>)),
            ?assertEqual(null, opendsc_log_test_helpers:field(Down, <<"local_address">>)),
            ?assertEqual(null, opendsc_log_test_helpers:field(Down, <<"remote_address">>)),
            ?assertEqual(null, opendsc_log_test_helpers:field(Up, <<"sctp_local_addresses">>)),
            ?assertEqual(null, opendsc_log_test_helpers:field(Up, <<"sctp_remote_addresses">>)),
            ?assertEqual(null, opendsc_log_test_helpers:field(Down, <<"sctp_local_addresses">>)),
            ?assertEqual(null, opendsc_log_test_helpers:field(Down, <<"sctp_remote_addresses">>))
        after
            ok = opendsc_sctp_transport:test_endpoint_observer(undefined),
            _ = gen_sctp:close(Socket),
            cleanup_state_fixture()
        end
    end).

watchdog_suspect_recovery(Config) ->
    {Local, Remote, _} = protocol_endpoints(Config),
    with_admission_capture(fun() ->
        Port = start_opendsc(
            [{schema1_fixture, true} | Config],
            [inbound_peer([ip_text(Remote)], [ip_text(Local)])],
            [ip_text(Local)]
        ),
        {Socket, Assoc} = client(Remote, Local, Port, <<"in.example.net">>),
        try
            Up = await_json_event(
                <<"diameter.peer.up">>, erlang:monotonic_time(millisecond) + 2000
            ),
            {Header, DwrAt} = protocol_watchdog(Socket, Assoc),
            opendsc_peer_SUITE:watchdog_interval(
                DwrAt - opendsc_log_test_helpers:timestamp_us(Up) div 1000
            ),
            Suspect = protocol_watchdog_event(<<"suspect">>),
            ?assertEqual(
                <<"okay">>, opendsc_log_test_helpers:field(Suspect, <<"previous_state">>)
            ),
            opendsc_peer_SUITE:watchdog_interval(
                opendsc_log_test_helpers:timestamp_us(Suspect) div 1000 - DwrAt
            ),
            [Owner] = opendsc_registry:routing_owners(<<"in">>),
            ?assertMatch(
                {ignore, path_peer_not_up, _}, opendsc_registry:path_context(Owner, Remote)
            ),
            answer_protocol_watchdog(Socket, Assoc, Header, <<"in.example.net">>),
            RecoveryUp = await_json_event(
                <<"diameter.peer.up">>, erlang:monotonic_time(millisecond) + 2000
            ),
            ?assertEqual(
                <<"suspect">>, opendsc_log_test_helpers:field(RecoveryUp, <<"previous_state">>)
            ),
            Recovered = protocol_watchdog_event(<<"okay">>),
            ?assertEqual(
                <<"suspect">>, opendsc_log_test_helpers:field(Recovered, <<"previous_state">>)
            ),
            ?assertMatch({ok, _}, opendsc_registry:path_context(Owner, Remote)),
            watchdog(Socket, Assoc, <<"in.example.net">>),
            ?assertNot(lists:member(<<"diameter.peer.down">>, flush_events())),
            ?assertNot(path_alarm(<<"in/", (ip_text(Remote))/binary>>))
        after
            gen_sctp:close(Socket)
        end
    end).

watchdog_failure_reopen(Config) ->
    with_protocol_outbound(Config, fun(Socket, Assoc, Remote) ->
        Up = await_json_event(
            <<"diameter.peer.up">>, erlang:monotonic_time(millisecond) + 2000
        ),
        {_, DwrAt} = protocol_watchdog(Socket, Assoc),
        opendsc_peer_SUITE:watchdog_interval(
            DwrAt - opendsc_log_test_helpers:timestamp_us(Up) div 1000
        ),
        Suspect = protocol_watchdog_event(<<"suspect">>),
        ?assertEqual(<<"okay">>, opendsc_log_test_helpers:field(Suspect, <<"previous_state">>)),
        SuspectAt = opendsc_log_test_helpers:timestamp_us(Suspect) div 1000,
        opendsc_peer_SUITE:watchdog_interval(SuspectAt - DwrAt),
        DownState = protocol_watchdog_event(<<"down">>),
        ?assertEqual(
            <<"suspect">>, opendsc_log_test_helpers:field(DownState, <<"previous_state">>)
        ),
        opendsc_peer_SUITE:watchdog_interval(
            opendsc_log_test_helpers:timestamp_us(DownState) div 1000 - SuspectAt
        ),
        await_sctp_closed(Socket, Assoc, erlang:monotonic_time(millisecond) + 1000),
        Retry = await_json_event(
            <<"diameter.peer.reconnect_scheduled">>, erlang:monotonic_time(millisecond) + 1000
        ),
        ?assertEqual(<<"tw">>, opendsc_log_test_helpers:field(Retry, <<"timer_kind">>)),
        ?assertEqual(4000, opendsc_log_test_helpers:field(Retry, <<"delay_min_ms">>)),
        ?assertEqual(8000, opendsc_log_test_helpers:field(Retry, <<"delay_max_ms">>)),
        Down = await_json_event(
            <<"diameter.peer.down">>, erlang:monotonic_time(millisecond) + 1000
        ),
        opendsc_peer_SUITE:assert_silent_down([Down], <<"out">>),
        await_protocol_alarms(true, erlang:monotonic_time(millisecond) + 2000),
        Start = opendsc_log_test_helpers:field(Retry, <<"observed_at_ms">>),
        {ok, Again} = accept(Socket, erlang:monotonic_time(millisecond) + 10000),
        opendsc_peer_SUITE:watchdog_interval(erlang:monotonic_time(millisecond) - Start),
        {ok, #diameter_packet{header = Header}} = recv_on(Socket, Again),
        ok = gen_sctp:send(Socket, Again, 0, cea(Header, <<"out.example.net">>, Remote)),
        Reopen = protocol_watchdog_event(<<"reopen">>),
        ?assertEqual(<<"down">>, opendsc_log_test_helpers:field(Reopen, <<"previous_state">>)),
        ?assertEqual(2, opendsc_log_test_helpers:field(Reopen, <<"attempt">>)),
        lists:foreach(
            fun(_) ->
                {Watchdog, _} = protocol_watchdog(Socket, Again),
                answer_protocol_watchdog(Socket, Again, Watchdog, <<"out.example.net">>),
                ?assertNot(lists:member(<<"diameter.peer.up">>, flush_events()))
            end,
            [1, 2]
        ),
        {Last, _} = protocol_watchdog(Socket, Again),
        answer_protocol_watchdog(Socket, Again, Last, <<"out.example.net">>),
        Recovered = await_json_event(
            <<"diameter.peer.up">>, erlang:monotonic_time(millisecond) + 2000
        ),
        ?assertEqual(<<"reopen">>, opendsc_log_test_helpers:field(Recovered, <<"previous_state">>)),
        [Owner] = opendsc_registry:routing_owners(<<"out">>),
        ?assertMatch({ok, _}, opendsc_registry:path_context(Owner, Remote)),
        await_protocol_alarms(false, erlang:monotonic_time(millisecond) + 5000),
        History = necto_alarm:history(100),
        ?assert(is_list(History)),
        lists:foreach(
            fun(Key) ->
                Transitions = [
                    Transition
                 || #{transition := Transition, alarm := #{key := K}} <- History, K =:= Key
                ],
                ?assert(lists:suffix([raised, cleared], Transitions))
            end,
            [{peer_down, {peer, <<"out">>}}, {realm_unreachable, {realm, <<"example.net">>}}]
        )
    end).

await_protocol_alarms(Expected, Deadline) ->
    Alarms = necto_alarm:active(),
    ?assert(is_list(Alarms)),
    Keys = [{peer_down, {peer, <<"out">>}}, {realm_unreachable, {realm, <<"example.net">>}}],
    Matches = lists:all(
        fun(Key) ->
            lists:any(fun(#{key := K}) -> K =:= Key end, Alarms) =:= Expected
        end,
        Keys
    ),
    case {Matches, erlang:monotonic_time(millisecond) < Deadline} of
        {true, _} -> ok;
        {false, true} ->
            timer:sleep(50),
            await_protocol_alarms(Expected, Deadline);
        {false, false} -> ct:fail({protocol_alarm_timeout, Expected, Alarms})
    end.

inbound_dpr_disconnect(Config) ->
    {Local, Remote, _} = protocol_endpoints(Config),
    lists:foreach(
        fun(Cause) ->
            with_admission_capture(fun() ->
                Port = start_opendsc(
                    [{schema1_fixture, true} | Config],
                    [inbound_peer([ip_text(Remote)], [ip_text(Local)])],
                    [ip_text(Local)]
                ),
                {Socket, Assoc} = client(Remote, Local, Port, <<"in.example.net">>),
                try
                    ok = gen_sctp:send(Socket, Assoc, 0, opendsc_test_peer:packet([
                        'DPR',
                        {'Origin-Host', <<"in.example.net">>},
                        {'Origin-Realm', <<"example.net">>},
                        {'Disconnect-Cause', Cause}
                    ])),
                    {ok, #diameter_packet{msg = DPA}} = recv_on(Socket, Assoc),
                    ?assertEqual(2001, result_code(DPA)),
                    ok = gen_sctp:eof(Socket, #sctp_assoc_change{assoc_id = Assoc}),
                    await_sctp_closed(Socket, Assoc, erlang:monotonic_time(millisecond) + 6000),
                    Received = await_json_event(
                        <<"diameter.peer.dpr_received">>, erlang:monotonic_time(millisecond) + 1000
                    ),
                    ?assertEqual(
                        Cause, opendsc_log_test_helpers:field(Received, <<"disconnect_cause">>)
                    ),
                    Events = flush_events(),
                    ?assertNot(lists:member(<<"diameter.peer.dpa_timeout">>, Events)),
                    ?assertNot(lists:member(<<"diameter.peer.reconnect_scheduled">>, Events))
                after
                    gen_sctp:close(Socket)
                end
            end),
            cleanup_state_fixture()
        end,
        [0, 1, 2]
    ).

outbound_dpr_reconnect(Config) ->
    lists:foreach(
        fun(Cause) ->
            with_protocol_outbound(Config, fun(Socket, Assoc, Remote) ->
                ok = gen_sctp:send(
                    Socket, Assoc, 0,
                    opendsc_test_peer:packet([
                        'DPR',
                        {'Origin-Host', <<"out.example.net">>},
                        {'Origin-Realm', <<"example.net">>},
                        {'Disconnect-Cause', Cause}
                    ])
                ),
                {ok, #diameter_packet{msg = DPA}} = recv_on(Socket, Assoc),
                ?assertEqual(2001, result_code(DPA)),
                ok = gen_sctp:eof(Socket, #sctp_assoc_change{assoc_id = Assoc}),
                await_sctp_closed(Socket, Assoc, erlang:monotonic_time(millisecond) + 2000),
                Received = await_json_event(
                    <<"diameter.peer.dpr_received">>, erlang:monotonic_time(millisecond) + 1000
                ),
                ?assertEqual(Cause, opendsc_log_test_helpers:field(Received, <<"disconnect_cause">>)),
                Retry = await_json_event(
                    <<"diameter.peer.reconnect_scheduled">>, erlang:monotonic_time(millisecond) + 1000
                ),
                ?assertEqual(<<"tc">>, opendsc_log_test_helpers:field(Retry, <<"timer_kind">>)),
                Start = opendsc_log_test_helpers:field(Retry, <<"observed_at_ms">>),
                {ok, Again} = accept(Socket, Start + 4000),
                Elapsed = erlang:monotonic_time(millisecond) - Start,
                ?assert(Elapsed >= 800 andalso Elapsed < 4000),
                {ok, #diameter_packet{header = Header}} = recv_on(Socket, Again),
                ok = gen_sctp:send(Socket, Again, 0, cea(Header, <<"out.example.net">>, Remote)),
                await_live_connections(1, erlang:monotonic_time(millisecond) + 2000),
                ?assertNot(lists:member(<<"diameter.peer.dpa_timeout">>, flush_events()))
            end),
            cleanup_state_fixture()
        end,
        [0, 1, 2]
    ).

with_protocol_outbound(Config, Fun) ->
    {Local, Remote, Family} = protocol_endpoints(Config),
    with_admission_capture(fun() ->
        {ok, Socket} = gen_sctp:open([Family, {ip, Remote}, {active, false}, binary]),
        try
            ok = gen_sctp:listen(Socket, true),
            {ok, Port} = inet:port(Socket),
            Peer = (outbound_peer(Port))#{
                <<"addresses">> => [ip_text(Remote)],
                <<"local_addresses">> => [ip_text(Local)]
            },
            Route = #{<<"realm">> => <<"example.net">>, <<"peer_id">> => <<"out">>},
            start_opendsc([{schema1_fixture, true} | Config], [Peer], [], [Route]),
            {ok, Assoc} = accept(Socket),
            {ok, #diameter_packet{header = Header}} = recv_on(Socket, Assoc),
            ok = gen_sctp:send(Socket, Assoc, 0, cea(Header, <<"out.example.net">>, Remote)),
            await_live_connections(1, erlang:monotonic_time(millisecond) + 2000),
            Fun(Socket, Assoc, Remote)
        after
            gen_sctp:close(Socket)
        end
    end).

protocol_endpoints(Config) ->
    case proplists:get_value(ip_family, Config, inet) of
        inet6 -> {{0, 0, 0, 0, 0, 0, 0, 1}, {0, 0, 0, 0, 0, 0, 0, 1}, inet6};
        inet -> {{127, 0, 0, 1}, {127, 0, 0, 2}, inet}
    end.

ip_family(Address) when tuple_size(Address) =:= 8 -> inet6;
ip_family(Address) when tuple_size(Address) =:= 4 -> inet.

ip_text(Address) -> list_to_binary(inet:ntoa(Address)).

protocol_watchdog(Socket, Assoc) ->
    {ok, #diameter_packet{header = Header}} = recv_on(
        Socket, Assoc, erlang:monotonic_time(millisecond) + 9000
    ),
    ?assertEqual(280, Header#diameter_header.cmd_code),
    ?assertEqual(true, Header#diameter_header.is_request),
    {Header, erlang:system_time(millisecond)}.

answer_protocol_watchdog(Socket, Assoc, Header, Host) ->
    ok = gen_sctp:send(
        Socket, Assoc, 0,
        opendsc_test_peer:answer(Header, 'DWA', [
            {'Result-Code', 2001}, {'Origin-Host', Host}, {'Origin-Realm', <<"example.net">>}
        ])
    ).

protocol_watchdog_event(State) ->
    protocol_watchdog_event(State, erlang:monotonic_time(millisecond) + 10000).

protocol_watchdog_event(State, Deadline) ->
    Log = await_json_event(<<"diameter.peer.watchdog">>, Deadline),
    case opendsc_log_test_helpers:field(Log, <<"new_state">>) of
        State -> Log;
        _ -> protocol_watchdog_event(State, Deadline)
    end.

sctp_peer_fixture(_) ->
    {ok, _} = application:ensure_all_started(diameter),
    {ok, Peer, _} = peer:start_link(#{
        connection => standard_io,
        args => test_peer_args(filename:dirname(code:which(opendsc_sctp_netns_peer)))
    }),
    {ok, Socket} = gen_sctp:open([{ip, {127, 0, 0, 1}}, {active, false}, binary]),
    try
        {ok, _} = peer:call(Peer, application, ensure_all_started, [diameter]),
        {ok, Port} = peer:call(
            Peer, opendsc_sctp_netns_peer, start, [[{127, 0, 0, 2}], <<>>]
        ),
        {ok, #sctp_assoc_change{assoc_id = Assoc}} =
            gen_sctp:connect(Socket, {127, 0, 0, 2}, Port, []),
        ok = gen_sctp:send(Socket, Assoc, 0, cer()),
        {ok, #diameter_packet{header = Header, msg = Answer}} = recv_on(Socket, Assoc),
        ?assertEqual(257, Header#diameter_header.cmd_code),
        ?assertEqual(false, Header#diameter_header.is_request),
        ?assertEqual(2001, result_code(Answer)),
        ok = gen_sctp:send(
            Socket,
            Assoc,
            0,
            opendsc_test_peer:packet([
                'DWR',
                {'Origin-Host', <<"in.example.net">>},
                {'Origin-Realm', <<"example.net">>}
            ])
        ),
        {ok, #diameter_packet{header = WatchdogHeader, msg = WatchdogAnswer}} =
            recv_on(Socket, Assoc),
        ?assertEqual(280, WatchdogHeader#diameter_header.cmd_code),
        ?assertEqual(false, WatchdogHeader#diameter_header.is_request),
        ?assertEqual(2001, result_code(WatchdogAnswer)),
        netns_relay_batch(Socket, Assoc, 1000)
    after
        gen_sctp:close(Socket),
        peer:stop(Peer)
    end.

parameter_values_readback(Config) ->
    Params = (necto_diameter_sctp_params:default())#{
        heartbeat_ms => 1000,
        path_max_retrans => 3,
        assoc_max_retrans => 3,
        rto_initial_ms => 500,
        rto_min_ms => 100,
        rto_max_ms => 1000,
        sack_delay_ms => 100
    },
    Sets = #{
        <<"tuned">> => maps:from_list([
            {atom_to_binary(Key), Value}
         || {Key, Value} <- maps:to_list(Params)
        ])
    },
    ok = logger:add_handler(
        opendsc_sctp_readback_capture,
        opendsc_capture_handler,
        #{level => all, config => #{owner => self()}}
    ),
    try
        lists:foreach(
            fun({Direction, Name, Expected}) ->
                parameter_readback_trial(Config, Direction, Name, Sets, Expected)
            end,
            [
                {Direction, Name, Expected}
             || Direction <- [inbound, outbound],
                {Name, Expected} <- [
                    {<<"default">>, necto_diameter_sctp_params:default()}, {<<"tuned">>, Params}
                ]
            ]
        )
    after
        ok = logger:remove_handler(opendsc_sctp_readback_capture)
    end.

lifecycle_admission(Config) ->
    with_admission_capture(fun() ->
        Port = start_opendsc(
            [{schema1_fixture, true} | Config], [inbound_peer([?REMOTE], [?LOCAL])], [?LOCAL]
        ),
        {Winner, WinnerAssoc} = client({127, 0, 0, 2}, Port, <<"in.example.net">>),
        Up = await_json_event(
            <<"diameter.sctp.association_up">>, erlang:monotonic_time(millisecond) + 2000
        ),
        ?assertEqual(<<"in">>, opendsc_log_test_helpers:field(Up, <<"peer_id">>)),
        ?assertEqual(
            <<"in.example.net">>, opendsc_log_test_helpers:field(Up, <<"peer_origin_host">>)
        ),
        ?assertEqual(<<"cer">>, opendsc_log_test_helpers:field(Up, <<"identity_source">>)),
        await_live_connections(1, erlang:monotonic_time(millisecond) + 2000),
        Owners = opendsc_registry:routing_owners(<<"in">>),
        try
            {ok, Other} = gen_sctp:open([{ip, {127, 0, 0, 2}}, {active, false}, binary]),
            try
                {ok, Assoc} = gen_sctp:connect(Other, {127, 0, 0, 1}, Port, []),
                ok = gen_sctp:send(Other, Assoc, 0, cer()),
                await_sctp_closed(
                    Other,
                    Assoc#sctp_assoc_change.assoc_id,
                    erlang:monotonic_time(millisecond) + 2000
                ),
                Rejected = await_json_event(
                    <<"diameter.peer.admission_rejected">>,
                    erlang:monotonic_time(millisecond) + 2000
                ),
                ?assertEqual(
                    <<"duplicate_connection">>,
                    opendsc_log_test_helpers:field(Rejected, <<"reason">>)
                ),
                DuplicateUp = await_json_event(
                    <<"diameter.sctp.association_up">>,
                    erlang:monotonic_time(millisecond) + 2000
                ),
                assert_anonymous_association(DuplicateUp),
                await_duplicate_alarm(erlang:monotonic_time(millisecond) + 2000)
            after
                gen_sctp:close(Other)
            end,
            {ok, Wrong} = gen_sctp:open([{ip, {127, 0, 0, 2}}, {active, false}, binary]),
            try
                {ok, WrongAssoc} = gen_sctp:connect(Wrong, {127, 0, 0, 1}, Port, []),
                ok = gen_sctp:send(
                    Wrong,
                    WrongAssoc,
                    0,
                    opendsc_test_peer:cer(
                        <<"wrong.example.net">>, <<"example.net">>, {127, 0, 0, 2}
                    )
                ),
                ?assertEqual(3010, result_code(recv(Wrong))),
                Rejection = await_json_event(
                    <<"diameter.peer.admission_rejected">>,
                    erlang:monotonic_time(millisecond) + 2000
                ),
                ?assertEqual(
                    <<"identity_mismatch">>,
                    opendsc_log_test_helpers:field(Rejection, <<"reason">>)
                ),
                WrongUp = await_json_event(
                    <<"diameter.sctp.association_up">>,
                    erlang:monotonic_time(millisecond) + 2000
                ),
                assert_anonymous_association(WrongUp)
            after
                gen_sctp:close(Wrong)
            end,
            ?assertEqual(Owners, opendsc_registry:routing_owners(<<"in">>)),
            await_live_connections(1, erlang:monotonic_time(millisecond) + 2000),
            watchdog(Winner, WinnerAssoc, <<"in.example.net">>)
        after
            gen_sctp:close(Winner)
        end
    end).

assert_anonymous_association(Event) ->
    ?assertEqual(null, opendsc_log_test_helpers:field(Event, <<"peer_id">>)),
    ?assertEqual(null, opendsc_log_test_helpers:field(Event, <<"peer_origin_host">>)),
    ?assertEqual(null, opendsc_log_test_helpers:field(Event, <<"identity_source">>)).

rejected_outbound_identity(Config) ->
    with_admission_capture(fun() ->
        {ok, Socket} = gen_sctp:open([{ip, {127, 0, 0, 2}}, {active, false}, binary]),
        try
            ok = gen_sctp:listen(Socket, true),
            {ok, Port} = inet:port(Socket),
            start_opendsc([{schema1_fixture, true} | Config], [outbound_peer(Port)], []),
            {ok, Assoc} = accept(Socket),
            {ok, #diameter_packet{header = Header}} = recv_on(Socket, Assoc),
            ok = gen_sctp:send(Socket, Assoc, 0, cea(Header, <<"wrong.example.net">>)),
            Rejected = await_json_event(
                <<"diameter.peer.admission_rejected">>,
                erlang:monotonic_time(millisecond) + 2000
            ),
            ?assertEqual(
                <<"identity_mismatch">>,
                opendsc_log_test_helpers:field(Rejected, <<"reason">>)
            ),
            await_sctp_closed(Socket, Assoc, erlang:monotonic_time(millisecond) + 2000),
            await_live_connections(0, erlang:monotonic_time(millisecond) + 2000),
            ?assertEqual([], opendsc_registry:routing_owners(<<"out">>))
        after
            gen_sctp:close(Socket)
        end
    end).

concurrent_sctp_stop(Config) ->
    Peer = inbound_peer([?REMOTE], [?LOCAL]),
    Second = Peer#{
        <<"id">> => <<"second">>,
        <<"origin_host">> => <<"second.example.net">>,
        <<"listener_id">> => <<"sctp2">>
    },
    Port = start_opendsc(
        [{schema1_fixture, true}, {dpa_timeout_ms, 1000} | Config], [Peer, Second], [?LOCAL]
    ),
    {FirstSocket, FirstAssoc} = client({127, 0, 0, 2}, Port, <<"in.example.net">>),
    {SecondSocket, SecondAssoc} = client(
        {127, 0, 0, 2}, Port + 2, <<"second.example.net">>
    ),
    try
        await_live_connections(2, erlang:monotonic_time(millisecond) + 2000),
        Parent = self(),
        Ref = make_ref(),
        Start = erlang:monotonic_time(millisecond),
        [spawn(fun() -> Parent ! {Ref, opendsc:stop()} end) || _ <- lists:seq(1, 5)],
        {ok, #diameter_packet{header = Header, msg = FirstDpr}} =
            recv_on(FirstSocket, FirstAssoc),
        {ok, #diameter_packet{msg = SecondDpr}} = recv_on(SecondSocket, SecondAssoc),
        ?assert(erlang:monotonic_time(millisecond) < Start + 1000),
        ?assertEqual(2, diameter_gen_base_rfc6733:'#get-'('Disconnect-Cause', FirstDpr)),
        ?assertEqual(2, diameter_gen_base_rfc6733:'#get-'('Disconnect-Cause', SecondDpr)),
        ok = gen_sctp:send(
            FirstSocket,
            FirstAssoc,
            0,
            opendsc_test_peer:answer(
                Header, 'DPA', [
                    {'Result-Code', 2001},
                    {'Origin-Host', <<"in.example.net">>},
                    {'Origin-Realm', <<"example.net">>}
                ]
            )
        ),
        lists:foreach(
            fun(_) ->
                Remaining = max(0, Start + 4000 - erlang:monotonic_time(millisecond)),
                receive
                    {Ref, Result} -> ?assertEqual(ok, Result)
                after Remaining -> ct:fail(concurrent_sctp_stop_timeout)
                end
            end,
            lists:seq(1, 5)
        ),
        ?assert(erlang:monotonic_time(millisecond) >= Start + 1000),
        await_live_connections(0, Start + 4000)
    after
        gen_sctp:close(FirstSocket),
        gen_sctp:close(SecondSocket)
    end.

rejected_local_address(Config) ->
    with_admission_capture(fun() ->
        Extra = [
            {extra_sctp_listener, #{
                id => <<"unassigned">>,
                addresses => [<<"127.0.0.3">>],
                port_offset => 2
            }}
            | Config
        ],
        Peer = inbound_peer([?REMOTE], [?LOCAL]),
        OtherPeer = (inbound_peer([?REMOTE], [<<"127.0.0.3">>]))#{
            <<"id">> => <<"other">>,
            <<"origin_host">> => <<"other.example.net">>,
            <<"listener_id">> => <<"unassigned">>
        },
        Port = start_opendsc([{schema1_fixture, true} | Extra], [Peer, OtherPeer], [?LOCAL]),
        {Winner, WinnerAssoc} = client({127, 0, 0, 2}, Port, <<"in.example.net">>),
        try
            await_live_connections(1, erlang:monotonic_time(millisecond) + 2000),
            Owners = opendsc_registry:routing_owners(<<"in">>),
            {ok, Wrong} = gen_sctp:open([{ip, {127, 0, 0, 2}}, {active, false}, binary]),
            try
                {ok, Assoc} = gen_sctp:connect(Wrong, {127, 0, 0, 3}, Port + 2, []),
                ok = gen_sctp:send(Wrong, Assoc, 0, cer()),
                ?assertEqual(3010, result_code(recv(Wrong))),
                Rejected = await_json_event(
                    <<"diameter.peer.admission_rejected">>,
                    erlang:monotonic_time(millisecond) + 2000
                ),
                ?assertEqual(
                    <<"127.0.0.3">>,
                    opendsc_log_test_helpers:field(Rejected, <<"local_address">>)
                ),
                ?assertEqual(
                    <<"identity_mismatch">>,
                    opendsc_log_test_helpers:field(Rejected, <<"reason">>)
                ),
                ?assertEqual(Owners, opendsc_registry:routing_owners(<<"in">>)),
                await_live_connections(1, erlang:monotonic_time(millisecond) + 2000),
                watchdog(Winner, WinnerAssoc, <<"in.example.net">>)
            after
                gen_sctp:close(Wrong)
            end
        after
            gen_sctp:close(Winner)
        end
    end).

with_admission_capture(Fun) ->
    Timers = [
        {alarm_startup_grace_ms, 0},
        {alarm_raise_debounce_ms, 0},
        {alarm_clear_debounce_ms, 100}
    ],
    Keys = [Key || {Key, _} <- Timers],
    Previous = [{Key, application:get_env(opendsc, Key)} || Key <- Keys],
    lists:foreach(fun({Key, Value}) -> ok = application:set_env(opendsc, Key, Value) end, Timers),
    ok = logger:add_handler(
        opendsc_sctp_admission_capture,
        opendsc_capture_handler,
        #{level => all, config => #{owner => self()}}
    ),
    try
        Fun()
    after
        opendsc:stop(),
        ok = logger:remove_handler(opendsc_sctp_admission_capture),
        lists:foreach(
            fun
                ({Key, {ok, Value}}) -> ok = application:set_env(opendsc, Key, Value);
                ({Key, undefined}) -> ok = application:unset_env(opendsc, Key)
            end,
            Previous
        )
    end.

await_duplicate_alarm(Deadline) ->
    case
        lists:any(
            fun
                (#{key := {duplicate_peer_connection, {peer, <<"in">>}}, severity := minor}) ->
                    true;
                (_) ->
                    false
            end,
            necto_alarm:active()
        )
    of
        true ->
            ok;
        false ->
            case Deadline - erlang:monotonic_time(millisecond) of
                Remaining when Remaining > 0 ->
                    timer:sleep(min(20, Remaining)),
                    await_duplicate_alarm(Deadline);
                _ ->
                    ct:fail(duplicate_sctp_alarm_missing)
            end
    end.

await_sctp_closed(Socket, Assoc, Deadline) ->
    Remaining = Deadline - erlang:monotonic_time(millisecond),
    if
        Remaining =< 0 ->
            ct:fail(sctp_association_not_closed);
        true ->
            case gen_sctp:recv(Socket, Remaining) of
                {ok, {_, _, _, #sctp_shutdown_event{assoc_id = Assoc}}} ->
                    ok;
                {ok, {_, _, _, #sctp_assoc_change{assoc_id = Assoc, state = State}}} when
                    State =:= comm_lost; State =:= shutdown_comp
                ->
                    ok;
                {ok, {_, _, _, Data}} when is_binary(Data) ->
                    ct:fail(unexpected_packet_on_rejected_association);
                {ok, _} ->
                    await_sctp_closed(Socket, Assoc, Deadline);
                {error, Reason} when Reason =:= closed; Reason =:= econnreset -> ok;
                Error ->
                    ct:fail({sctp_close_failed, Error})
            end
    end.

parameter_readback_trial(Config, Direction, Name, Sets, Expected) ->
    {ok, Socket} = gen_sctp:open([{ip, {127, 0, 0, 2}}, {active, false}, binary]),
    try
        Id =
            case Direction of
                inbound ->
                    Peer = (inbound_peer([?REMOTE], [?LOCAL]))#{<<"sctp_parameters">> => Name},
                    Port = start_opendsc([{schema1_fixture, true} | Config], [Peer], [?LOCAL], [], Sets),
                    {ok, Assoc} = gen_sctp:connect(Socket, {127, 0, 0, 1}, Port, []),
                    ok = gen_sctp:send(Socket, Assoc, 0, cer()),
                    ?assertEqual(2001, result_code(recv(Socket))),
                    <<"in">>;
                outbound ->
                    ok = gen_sctp:listen(Socket, true),
                    {ok, Port} = inet:port(Socket),
                    Peer = (outbound_peer(Port))#{<<"sctp_parameters">> => Name},
                    start_opendsc([{schema1_fixture, true} | Config], [Peer], [], [], Sets),
                    {ok, Assoc} = accept(Socket),
                    {ok, #diameter_packet{header = Header}} = recv_on(Socket, Assoc),
                    ok = gen_sctp:send(Socket, Assoc, 0, cea(Header)),
                    <<"out">>
            end,
        await_live_connections(1, erlang:monotonic_time(millisecond) + 5000),
        [Owner] = opendsc_registry:routing_owners(Id),
        {ServerSocket, ServerAssoc} = association_socket(Owner),
        ?assertEqual(Expected, readback_parameters(ServerSocket, ServerAssoc)),
        Event = await_json_event(
            <<"diameter.sctp.association_up">>, erlang:monotonic_time(millisecond) + 2000
        ),
        Details = maps:get(<<"details">>, Event),
        ExpectedFields = maps:from_list([
            {atom_to_binary(Key), Value}
         || {Key, Value} <- maps:to_list(
                Expected#{sctp_parameter_set => Name, path_count => 1}
            )
        ]),
        ?assertEqual(ExpectedFields, maps:with(maps:keys(ExpectedFields), Details))
    after
        gen_sctp:close(Socket),
        opendsc:stop(),
        cleanup_state_fixture()
    end.

association_socket(Owner) ->
    {dictionary, OwnerInfo} = process_info(Owner, dictionary),
    {_, {Transport, _}} = lists:keyfind({diameter_peer_fsm, start}, 1, OwnerInfo),
    {dictionary, TransportInfo} = process_info(Transport, dictionary),
    {_, {Socket, Assoc}} = lists:keyfind(opendsc_sctp_endpoints, 1, TransportInfo),
    {Socket, Assoc}.

readback_parameters(Socket, Assoc) ->
    {ok, [{_, Rto}]} = inet:getopts(Socket, [
        {sctp_rtoinfo, #sctp_rtoinfo{assoc_id = Assoc}}
    ]),
    {ok, [{_, Association}]} = inet:getopts(Socket, [
        {sctp_associnfo, #sctp_assocparams{assoc_id = Assoc}}
    ]),
    {ok, [Remote | _]} = inet:peernames(Socket, Assoc),
    {ok, [{_, Path}]} = inet:getopts(Socket, [
        {sctp_peer_addr_params, #sctp_paddrparams{assoc_id = Assoc, address = Remote}}
    ]),
    #{
        heartbeat_ms => Path#sctp_paddrparams.hbinterval,
        path_max_retrans => Path#sctp_paddrparams.pathmaxrxt,
        assoc_max_retrans => Association#sctp_assocparams.asocmaxrxt,
        rto_initial_ms => Rto#sctp_rtoinfo.initial,
        rto_min_ms => Rto#sctp_rtoinfo.min,
        rto_max_ms => Rto#sctp_rtoinfo.max,
        sack_delay_ms => Path#sctp_paddrparams.sackdelay
    }.

netns_fixture_application_relay(Config) ->
    {ok, Expected} = necto_diameter_sctp_params:validate(netns_fast_parameters()),
    {ok, RemotePort} = opendsc_sctp_netns_peer:start(
        [{127, 0, 0, 2}],
        undefined,
        <<"out.example.net">>,
        netns_peer_options(Expected)
    ),
    try
        Route = #{<<"realm">> => <<"home.example.net">>, <<"peer_id">> => <<"out">>},
        Port = start_opendsc(
            Config,
            [inbound_peer([?REMOTE], [?LOCAL]), outbound_peer(RemotePort)],
            [?LOCAL],
            [Route]
        ),
        {Socket, Assoc} = client({127, 0, 0, 2}, Port, <<"in.example.net">>),
        try
            await_live_connections(2, erlang:monotonic_time(millisecond) + 5000),
            netns_relay_batch(Socket, Assoc, 1000),
            #{socket := RemoteSocket, association := RemoteAssoc, relayed_requests := 10} =
                opendsc_sctp_netns_peer:status(),
            ?assertEqual(Expected, readback_parameters(RemoteSocket, RemoteAssoc))
        after
            gen_sctp:close(Socket)
        end
    after
        opendsc_sctp_netns_peer:stop()
    end.

tcp_netns_fixture_inbound(Config) ->
    Peer = #{
        <<"id">> => <<"in">>,
        <<"origin_host">> => <<"in.example.net">>,
        <<"origin_realm">> => <<"example.net">>,
        <<"direction">> => <<"inbound">>,
        <<"transport">> => <<"tcp">>,
        <<"address">> => ?REMOTE,
        <<"local_address">> => ?LOCAL,
        <<"listener_id">> => <<"tcp-primary">>
    },
    WrongPeer = Peer#{
        <<"id">> => <<"wrong">>,
        <<"origin_host">> => <<"wrong.example.net">>,
        <<"listener_id">> => <<"tcp-wrong">>
    },
    Extra = [
        {extra_tcp_listener, #{
            id => <<"tcp-wrong">>,
            addresses => [?LOCAL],
            port_offset => 4
        }}
        | Config
    ],
    Port = start_opendsc(Extra, [Peer, WrongPeer], []),
    try
        ?assertEqual(
            ok,
            opendsc_sctp_netns_peer:connect_tcp_inbound(
                {127, 0, 0, 2}, undefined, {127, 0, 0, 1}, Port + 1, <<"in.example.net">>
            )
        ),
        await_live_connections(1, erlang:monotonic_time(millisecond) + 2000),
        Owners = opendsc_registry:routing_owners(<<"in">>),
        {ok, WrongSocket} = gen_tcp:connect(
            {127, 0, 0, 1}, Port + 4, [binary, {active, false}, {ip, {127, 0, 0, 2}}], 2000
        ),
        try
            ok = gen_tcp:send(
                WrongSocket,
                opendsc_test_peer:cer(<<"in.example.net">>, <<"example.net">>, {127, 0, 0, 2})
            ),
            {ok, #diameter_packet{msg = WrongCea}} = opendsc_test_peer:recv(WrongSocket, 2000),
            ?assertEqual(3010, result_code(WrongCea)),
            ?assertEqual(Owners, opendsc_registry:routing_owners(<<"in">>)),
            ?assertEqual([], opendsc_registry:routing_owners(<<"wrong">>))
        after
            gen_tcp:close(WrongSocket)
        end,
        ?assertEqual(ok, opendsc_sctp_netns_peer:probe())
    after
        opendsc_sctp_netns_peer:stop()
    end.

netns_relay_batch(Socket, Assoc, Base) ->
    Expected = [{Hop, Hop + 10000} || Hop <- lists:seq(Base, Base + 9)],
    lists:foreach(
        fun({Hop, End}) ->
            ok = gen_sctp:send(Socket, Assoc, 0, relay_request(Hop, End))
        end,
        Expected
    ),
    Deadline = erlang:monotonic_time(millisecond) + 5000,
    Received = [netns_relay_answer(Socket, Assoc, Deadline) || _ <- Expected],
    ?assert(erlang:monotonic_time(millisecond) < Deadline),
    ?assertEqual(Expected, lists:sort(Received)).

netns_relay_answer(Socket, Assoc, Deadline) ->
    ?assert(erlang:monotonic_time(millisecond) < Deadline),
    {ok, #diameter_packet{header = Header, avps = Avps}} = recv_on(Socket, Assoc),
    case {Header#diameter_header.cmd_code, Header#diameter_header.is_request} of
        {316, false} ->
            ?assertEqual(false, Header#diameter_header.is_error),
            ?assertEqual(16777251, Header#diameter_header.application_id),
            ?assert(
                lists:any(
                    fun
                        (#diameter_avp{code = 268, data = <<2001:32>>}) -> true;
                        (_) -> false
                    end,
                    Avps
                )
            ),
            {Header#diameter_header.hop_by_hop_id, Header#diameter_header.end_to_end_id};
        {280, true} ->
            ok = gen_sctp:send(
                Socket,
                Assoc,
                0,
                opendsc_test_peer:answer(
                    Header, 'DWA', [
                        {'Result-Code', 2001},
                        {'Origin-Host', <<"in.example.net">>},
                        {'Origin-Realm', <<"example.net">>}
                    ]
                )
            ),
            netns_relay_answer(Socket, Assoc, Deadline);
        Other ->
            ct:fail({unexpected_relay_packet, Other})
    end.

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
    Fast = netns_fast_parameters(),
    {ok, RemoteParams} = necto_diameter_sctp_params:validate(Fast),
    PeerErl = filename:join([code:root_dir(), "bin", "erl"]),
    PeerTestDir = filename:dirname(code:which(opendsc_sctp_netns_peer)),
    {ok, RemotePeer, _} = start_netns_peer(
        sctp_netns_peer, Netns, PeerErl, PeerTestDir
    ),
    Old = logger:get_primary_config(),
    IpPath = proplists:get_value(netns_ip, Config),
    LocalIf0 = proplists:get_value(netns_local_if0, Config),
    LocalIf1 = proplists:get_value(netns_local_if1, Config),
    {ok, RootSocket} = gen_sctp:open([{ip, {127, 0, 0, 2}}, {active, false}, binary]),
    Collector = spawn_link(fun() -> collect_path_events([]) end),
    try
        ok = logger:set_primary_config(level, all),
        ok = logger:add_handler(
            opendsc_sctp_path_capture,
            opendsc_capture_handler,
            #{level => all, config => #{owner => self()}}
        ),
        ok = logger:add_handler(
            opendsc_sctp_path_all_capture,
            opendsc_capture_handler,
            #{level => all, config => #{owner => Collector}}
        ),
        {ok, Port} = peer:call(
            RemotePeer, opendsc_sctp_netns_peer, start, [
                [{198, 18, 0, 2}, {198, 18, 0, 6}],
                list_to_binary(RemoteVrf),
                <<"out.example.net">>,
                netns_peer_options(RemoteParams)
            ]
        ),
        InitialFailure = erlang:monotonic_time(millisecond),
        ok = run_ip(IpPath, ["link", "set", "dev", LocalIf1, "down"]),
        Route = #{<<"realm">> => <<"home.example.net">>, <<"peer_id">> => <<"netns">>},
        RootPort = start_opendsc(
            Config,
            [PeerOpts#{<<"port">> => Port}, inbound_peer([?REMOTE], [?LOCAL])],
            [?LOCAL],
            [Route],
            #{<<"fast">> => Fast}
        ),
        {ok, RootChange} = gen_sctp:connect(RootSocket, {127, 0, 0, 1}, RootPort, []),
        RootAssoc = RootChange#sctp_assoc_change.assoc_id,
        ok = gen_sctp:send(
            RootSocket,
            RootAssoc,
            0,
            s6a_cer(<<"in.example.net">>, <<"example.net">>, {127, 0, 0, 2})
        ),
        ?assertEqual(2001, result_code(recv(RootSocket))),
        await_live_connections(2, erlang:monotonic_time(millisecond) + 5000),
        [OriginalOwner] = opendsc_registry:routing_owners(<<"netns">>),
        OriginalSocket = association_socket(OriginalOwner),
        {ServerSocket, ServerAssoc} = OriginalSocket,
        await_netns_probe(RemotePeer, erlang:monotonic_time(millisecond) + 5000),
        #{association := RemoteAssoc} = peer:call(
            RemotePeer, opendsc_sctp_netns_peer, status, []
        ),
        ?assertNot(path_alarm(<<"netns/198.18.0.2">>)),
        await_kernel_transition(
            ServerSocket, ServerAssoc, {{198, 18, 0, 6}, Port}, unconfirmed, InitialFailure
        ),
        netns_relay_batch(RootSocket, RootAssoc, 1000),
        assert_no_peer_failure_alarms(),
        ?assertEqual(ok, peer:call(RemotePeer, opendsc_sctp_netns_peer, probe, [])),
        Recovery = erlang:monotonic_time(millisecond),
        ok = run_ip(IpPath, ["link", "set", "dev", LocalIf1, "up"]),
        await_kernel_transition(
            ServerSocket, ServerAssoc, {{198, 18, 0, 6}, Port}, active, Recovery
        ),
        netns_relay_batch(RootSocket, RootAssoc, 2000),
        _ = flush_events(),
        Failure = erlang:monotonic_time(millisecond),
        ok = run_ip(IpPath, ["link", "set", "dev", LocalIf1, "down"]),
        await_kernel_transition(
            ServerSocket, ServerAssoc, {{198, 18, 0, 6}, Port}, inactive, Failure
        ),
        netns_relay_batch(RootSocket, RootAssoc, 3000),
        assert_no_peer_failure_alarms(),
        ?assertEqual(ok, peer:call(RemotePeer, opendsc_sctp_netns_peer, probe, [])),
        SecondRecovery = erlang:monotonic_time(millisecond),
        ok = run_ip(IpPath, ["link", "set", "dev", LocalIf1, "up"]),
        await_kernel_transition(
            ServerSocket,
            ServerAssoc,
            {{198, 18, 0, 6}, Port},
            active,
            SecondRecovery
        ),
        netns_relay_batch(RootSocket, RootAssoc, 4000),
        {ok, [{_, #sctp_status{primary = #sctp_paddrinfo{address = Primary}}}]} =
            inet:getopts(ServerSocket, [{sctp_status, #sctp_status{assoc_id = ServerAssoc}}]),
        PrimaryIf =
            case Primary of
                {{198, 18, 0, 2}, _} -> LocalIf0;
                {{198, 18, 0, 6}, _} -> LocalIf1
            end,
        PrimaryFailure = erlang:monotonic_time(millisecond),
        ok = run_ip(IpPath, ["link", "set", "dev", PrimaryIf, "down"]),
        await_kernel_transition(ServerSocket, ServerAssoc, Primary, inactive, PrimaryFailure),
        netns_relay_batch(RootSocket, RootAssoc, 5000),
        assert_no_peer_failure_alarms(),
        PrimaryRecovery = erlang:monotonic_time(millisecond),
        ok = run_ip(IpPath, ["link", "set", "dev", PrimaryIf, "up"]),
        await_kernel_transition(
            ServerSocket, ServerAssoc, Primary, active, PrimaryRecovery
        ),
        netns_relay_batch(RootSocket, RootAssoc, 6000),
        ?assertEqual([OriginalOwner], opendsc_registry:routing_owners(<<"netns">>)),
        ?assertEqual(OriginalSocket, association_socket(OriginalOwner)),
        ?assertMatch(
            #{association := RemoteAssoc, relayed_requests := 60},
            peer:call(RemotePeer, opendsc_sctp_netns_peer, status, [])
        ),
        assert_no_peer_failure_alarms(),
        Events = path_events(Collector),
        ?assertEqual([], [
            E
         || E <- Events,
            lists:member(E, [
                <<"diameter.peer.down">>,
                <<"diameter.sctp.association_down">>,
                <<"diameter.peer.reconnect_scheduled">>
            ])
        ]),
        ?assertEqual(2, length([E || E <- Events, E =:= <<"diameter.sctp.association_up">>])),
        ?assertEqual(3, length([E || E <- Events, E =:= <<"diameter.sctp.path_down">>])),
        ?assertEqual(3, length([E || E <- Events, E =:= <<"diameter.sctp.path_up">>])),
        ?assertEqual(ok, peer:call(RemotePeer, opendsc_sctp_netns_peer, probe, [])),
        ok = run_ip(IpPath, ["link", "set", "dev", LocalIf0, "down"]),
        ok = run_ip(IpPath, ["link", "set", "dev", LocalIf1, "down"]),
        LossDeadline = erlang:monotonic_time(millisecond) + 8000,
        await_live_connections(1, LossDeadline),
        await_routing_owners(<<"netns">>, [], LossDeadline),
        ?assertEqual([], opendsc_registry:routing_owners(<<"netns">>)),
        _ = await_json_event(
            <<"diameter.sctp.association_down">>, erlang:monotonic_time(millisecond) + 3000
        ),
        await_path_alarm(<<"netns/198.18.0.2">>, false, 8000),
        await_path_alarm(<<"netns/198.18.0.6">>, false, 8000),
        await_path_history(<<"netns/198.18.0.6">>, erlang:monotonic_time(millisecond) + 5000)
    after
        gen_sctp:close(RootSocket),
        Collector ! stop,
        _ = run_ip(IpPath, ["link", "set", "dev", LocalIf0, "up"]),
        _ = run_ip(IpPath, ["link", "set", "dev", LocalIf1, "up"]),
        _ = peer:call(RemotePeer, opendsc_sctp_netns_peer, stop, []),
        peer:stop(RemotePeer),
        _ = logger:remove_handler(opendsc_sctp_path_capture),
        _ = logger:remove_handler(opendsc_sctp_path_all_capture),
        ok = logger:set_primary_config(level, maps:get(level, Old))
    end.

assert_no_peer_failure_alarms() ->
    ?assertNot(
        lists:any(
            fun
                (#{key := {Type, _}}) when Type =:= peer_down; Type =:= realm_unreachable ->
                    true;
                (_) ->
                    false
            end,
            necto_alarm:active()
        )
    ).

await_kernel_transition(Socket, Assoc, {Address, _} = Remote, State, PhysicalStart) ->
    Active = State =:= active,
    KernelAt = await_kernel_path(
        Socket, Assoc, Remote, State, PhysicalStart + 10000
    ),
    ct:pal(
        "SCTP path ~p state=~p: physical-to-kernel detection ~p ms",
        [Address, State, KernelAt - PhysicalStart]
    ),
    Deadline = KernelAt + 2000,
    Object = <<"netns/", (list_to_binary(inet:ntoa(Address)))/binary>>,
    await_path_alarm(Object, not Active, Deadline, 2000),
    Event =
        case Active of
            true -> <<"diameter.sctp.path_up">>;
            false -> <<"diameter.sctp.path_down">>
        end,
    Log = await_json_event(Event, Deadline),
    ?assertEqual(
        list_to_binary(inet:ntoa(Address)),
        opendsc_log_test_helpers:field(Log, <<"remote_address">>)
    ),
    ?assert(erlang:monotonic_time(millisecond) < Deadline).

await_kernel_path(Socket, Assoc, Remote, Expected, Deadline) ->
    {ok, [{_, #sctp_paddrinfo{state = State}}]} = inet:getopts(Socket, [
        {sctp_get_peer_addr_info, #sctp_paddrinfo{assoc_id = Assoc, address = Remote}}
    ]),
    Now = erlang:monotonic_time(millisecond),
    case State of
        Expected ->
            Now;
        _ when Now < Deadline ->
            timer:sleep(min(20, Deadline - Now)),
            await_kernel_path(Socket, Assoc, Remote, Expected, Deadline);
        _ ->
            ct:fail({kernel_path_state_timeout, Remote, State, Expected})
    end.

netns_fast_parameters() ->
    #{
        <<"heartbeat_ms">> => 100,
        <<"rto_initial_ms">> => 100,
        <<"rto_min_ms">> => 100,
        <<"rto_max_ms">> => 200
    }.

netns_peer_options(Params) ->
    %% unordered is handled by diameter_sctp, not gen_sctp:open/1.
    lists:keydelete(unordered, 1, necto_diameter_sctp_params:socket_options(Params, undefined)).

await_bound_listeners(Protocol, Expected, Deadline) ->
    Driver =
        case Protocol of
            tcp -> "tcp_inet";
            sctp -> "sctp_inet"
        end,
    Actual = [
        {Port, observed_listener_device(Socket)}
     || Socket <- erlang:ports(),
        erlang:port_info(Socket, name) =:= {name, Driver},
        #{states := States} <- [inet:info(Socket)],
        lists:member(listen, States),
        {ok, {{198, 18, 0, 1}, Port}} <- [inet:sockname(Socket)]
    ],
    Now = erlang:monotonic_time(millisecond),
    case ordsets:is_subset(lists:usort(Expected), lists:usort(Actual)) of
        true ->
            ok;
        false when Now < Deadline ->
            timer:sleep(min(20, Deadline - Now)),
            await_bound_listeners(Protocol, Expected, Deadline);
        false ->
            ct:fail({listener_binding_timeout, Protocol, Expected, Actual})
    end.

observed_listener_device(Socket) ->
    {ok, [{bind_to_device, Device}]} = inet:getopts(Socket, [bind_to_device]),
    Device.

await_routing_owners(Id, Expected, Deadline) ->
    Owners = opendsc_registry:routing_owners(Id),
    Now = erlang:monotonic_time(millisecond),
    case Owners of
        Expected ->
            ok;
        _ when Now < Deadline ->
            timer:sleep(min(20, Deadline - Now)),
            await_routing_owners(Id, Expected, Deadline);
        _ ->
            ct:fail({routing_owners_timeout, Id, Expected, Owners})
    end.

collect_path_events(Events) ->
    receive
        {json_log, Bin} ->
            collect_path_events([maps:get(<<"event">>, json:decode(Bin)) | Events]);
        {read, From, Ref} ->
            From ! {Ref, Events},
            collect_path_events(Events);
        stop ->
            ok
    end.

path_events(Collector) ->
    Ref = make_ref(),
    Collector ! {read, self(), Ref},
    receive
        {Ref, Events} -> Events
    after 1000 -> ct:fail(path_event_capture_timeout)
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
        ?assertEqual([{198, 18, 0, 1}], maps:get(sctp_local_addresses, Context)),
        ?assertEqual([{198, 18, 0, 2}], maps:get(sctp_remote_addresses, Context)),
        ?assertEqual(LocalVrf, maps:get(bound_device, Context))
    after
        _ = peer:call(RemotePeerNode, opendsc_sctp_netns_peer, stop, []),
        peer:stop(RemotePeerNode)
    end.

netns_missing_bind_device(Config) ->
    missing_bind_device(Config, tcp),
    ok = opendsc:stop(),
    missing_bind_device(Config, sctp).

netns_wrong_sctp_listener(Config) ->
    netns_wrong_listener(Config, sctp).

netns_wrong_tcp_listener(Config) ->
    netns_wrong_listener(Config, tcp).

netns_wrong_listener(Config, Protocol) ->
    with_admission_capture(fun() ->
        Netns = proplists:get_value(netns_name, Config),
        LocalVrf = list_to_binary(proplists:get_value(netns_local_vrf, Config)),
        WrongLocalVrf = list_to_binary(proplists:get_value(netns_local_vrf2, Config)),
        RemoteVrf = list_to_binary(proplists:get_value(netns_remote_vrf, Config)),
        WrongRemoteVrf = list_to_binary(proplists:get_value(netns_remote_vrf2, Config)),
        PeerErl = filename:join([code:root_dir(), "bin", "erl"]),
        PeerTestDir = filename:dirname(code:which(opendsc_sctp_netns_peer)),
        {ok, GoodNode, _} = start_netns_peer(
            vrf_listener_good, Netns, PeerErl, PeerTestDir
        ),
        {ok, WrongNode, _} = start_netns_peer(
            vrf_listener_wrong, Netns, PeerErl, PeerTestDir
        ),
        Transport = atom_to_binary(Protocol),
        MakePeer = fun(Id, Host, Device) ->
            #{
                <<"id">> => Id,
                <<"origin_host">> => Host,
                <<"origin_realm">> => <<"example.net">>,
                <<"direction">> => <<"inbound">>,
                <<"transport">> => Transport,
                <<"address">> => <<"198.18.0.2">>,
                <<"local_address">> => <<"198.18.0.1">>,
                <<"bind_device">> => Device,
                <<"listener_id">> => Id
            }
        end,
        %% Only assigned listeners start; the placeholder owns the forbidden endpoint.
        Peers = [
            MakePeer(<<"right">>, <<"right.example.net">>, LocalVrf),
            MakePeer(<<"wrong">>, <<"wrong.example.net">>, WrongLocalVrf)
        ],
        try
            {GoodPort, WrongPort, Connect} =
                case Protocol of
                    sctp ->
                        Port = start_opendsc(
                            Config,
                            Peers,
                            [<<"198.18.0.1">>],
                            [],
                            #{},
                            [{<<"right">>, LocalVrf}, {<<"wrong">>, WrongLocalVrf}]
                        ),
                        {Port, Port + 2, connect_inbound};
                    tcp ->
                        Extra = [
                            {extra_tcp_listener, #{
                                id => <<"right">>,
                                addresses => [<<"198.18.0.1">>],
                                port_offset => 2,
                                device => LocalVrf
                            }},
                            {extra_tcp_listener, #{
                                id => <<"wrong">>,
                                addresses => [<<"198.18.0.1">>],
                                port_offset => 4,
                                device => WrongLocalVrf
                            }}
                            | Config
                        ],
                        Port = start_opendsc(Extra, Peers, []),
                        {Port + 2, Port + 4, connect_tcp_inbound}
                end,
            await_bound_listeners(
                Protocol,
                [{GoodPort, LocalVrf}, {WrongPort, WrongLocalVrf}],
                erlang:monotonic_time(millisecond) + 3000
            ),
            ?assertEqual(
                ok,
                peer:call(
                    GoodNode,
                    opendsc_sctp_netns_peer,
                    Connect,
                    [
                        {198, 18, 0, 2},
                        RemoteVrf,
                        {198, 18, 0, 1},
                        GoodPort,
                        <<"right.example.net">>
                    ],
                    15000
                )
            ),
            await_live_connections(1, erlang:monotonic_time(millisecond) + 5000),
            Owners = opendsc_registry:routing_owners(<<"right">>),
            ?assertMatch([_], Owners),
            await_bound_listeners(
                Protocol,
                [{GoodPort, LocalVrf}, {WrongPort, WrongLocalVrf}],
                erlang:monotonic_time(millisecond) + 3000
            ),
            ?assertEqual(
                {error, {cea_result_code, 3010}},
                peer:call(
                    WrongNode,
                    opendsc_sctp_netns_peer,
                    Connect,
                    [
                        {198, 18, 0, 2},
                        WrongRemoteVrf,
                        {198, 18, 0, 1},
                        WrongPort,
                        <<"right.example.net">>
                    ],
                    15000
                )
            ),
            Rejected = await_json_event(
                <<"diameter.peer.admission_rejected">>,
                erlang:monotonic_time(millisecond) + 2000
            ),
            ?assertEqual(
                <<"identity_mismatch">>,
                opendsc_log_test_helpers:field(Rejected, <<"reason">>)
            ),
            ?assertEqual(
                <<"right.example.net">>,
                opendsc_log_test_helpers:field(Rejected, <<"peer_origin_host">>)
            ),
            ?assertEqual(
                <<"example.net">>,
                opendsc_log_test_helpers:field(Rejected, <<"peer_origin_realm">>)
            ),
            ?assertEqual(
                <<"cer">>,
                opendsc_log_test_helpers:field(Rejected, <<"identity_source">>)
            ),
            ?assertEqual(
                Transport,
                opendsc_log_test_helpers:field(Rejected, <<"transport_protocol">>)
            ),
            ?assertEqual(
                WrongLocalVrf,
                opendsc_log_test_helpers:field(Rejected, <<"bound_device">>)
            ),
            ?assertEqual(
                <<"198.18.0.1">>,
                opendsc_log_test_helpers:field(Rejected, <<"local_address">>)
            ),
            ?assertEqual(
                <<"198.18.0.2">>,
                opendsc_log_test_helpers:field(Rejected, <<"remote_address">>)
            ),
            ?assertEqual(Owners, opendsc_registry:routing_owners(<<"right">>)),
            ?assertEqual([], opendsc_registry:routing_owners(<<"wrong">>)),
            await_live_connections(1, erlang:monotonic_time(millisecond) + 2000),
            ?assertEqual(ok, peer:call(GoodNode, opendsc_sctp_netns_peer, probe, []))
        after
            peer:call(GoodNode, opendsc_sctp_netns_peer, stop, []),
            peer:call(WrongNode, opendsc_sctp_netns_peer, stop, []),
            peer:stop(GoodNode),
            peer:stop(WrongNode)
        end
    end).

start_netns_peer(Name, Netns, PeerErl, PeerTestDir) ->
    {ok, Peer, _} =
        Result = peer:start_link(#{
            name => Name,
            connection => standard_io,
            exec => os:find_executable("ip"),
            post_process_args => fun(["-sname", PeerName | Args]) ->
                ["netns", "exec", Netns, PeerErl, "-sname", PeerName] ++
                    test_peer_args(PeerTestDir) ++ Args
            end
        }),
    {ok, _} = peer:call(Peer, application, ensure_all_started, [diameter]),
    Result.

test_peer_args(PeerTestDir) ->
    [
        "-pa",
        PeerTestDir,
        filename:dirname(code:which(opendsc_test_peer)),
        filename:join(code:lib_dir(opendsc), "ebin"),
        filename:dirname(code:which(opendsc_s6a))
    ].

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
    Peer = maps:merge(
        #{
            <<"id">> => <<"missing-device">>,
            <<"origin_host">> => <<"missing-device.example.net">>,
            <<"origin_realm">> => <<"example.net">>,
            <<"direction">> => <<"outbound">>,
            <<"transport">> => atom_to_binary(Transport),
            <<"port">> => Port,
            <<"bind_device">> => Device
        },
        AddressFields
    ),
    Handler = opendsc_sctp_missing_device_capture,
    PreviousLogger = logger:get_primary_config(),
    ok = logger:set_primary_config(level, all),
    ok = logger:add_handler(
        Handler,
        opendsc_capture_handler,
        #{level => all, config => #{owner => self()}}
    ),
    try
        _ = start_opendsc([{schema1_fixture, true} | Config], [Peer], []),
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
    case necto_alarm:active() of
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

await_path_history(Object, Deadline) ->
    Result = necto_alarm:history_query(#{
        from => 0,
        until => 16#7FFFFFFFFFFFFFFF,
        limit => 100,
        filters => #{type => sctp_path_down}
    }),
    Complete =
        case Result of
            {ok, #{items := Items}} ->
                Transitions = [
                    Transition
                 || #{transition := Transition, alarm := #{key := {sctp_path_down, {peer, Id}}}} <-
                        Items,
                    Id =:= Object
                ],
                lists:member(raised, Transitions) andalso lists:member(cleared, Transitions);
            {error, history_unavailable} ->
                false;
            Other ->
                ct:fail({path_history_query_failed, Other})
        end,
    case Complete of
        true ->
            ok;
        false ->
            case erlang:monotonic_time(millisecond) < Deadline of
                true ->
                    timer:sleep(50),
                    await_path_history(Object, Deadline);
                false ->
                    ct:fail({path_history_not_durable, Object, Result})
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

start_opendsc(Config, Peers, Listeners, Routes, ParameterSets, SctpListenerDevices) ->
    _ = application:load(opendsc),
    StateRoot =
        "/tmp/opendsc-sctp-state-" ++
            binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16))),
    ok = file:make_dir(StateRoot),
    ok = file:change_mode(StateRoot, 8#700),
    StateDir = filename:join(StateRoot, "state"),
    ok = file:make_dir(StateDir),
    ok = file:change_mode(StateDir, 8#700),
    CaptureDir = filename:join(StateRoot, "capture"),
    ok = file:make_dir(CaptureDir),
    ok = file:change_mode(CaptureDir, 8#700),
    put(sctp_state_root, StateRoot),
    File = filename:join(StateRoot, "diameter.json"),
    SctpRequired =
        Listeners =/= [] orelse
            lists:any(fun(Peer) -> maps:get(<<"transport">>, Peer) =:= <<"sctp">> end, Peers),
    Port =
        case SctpRequired of
            true -> reserve_test_port(true);
            false -> reserve_test_port(false) - 1
        end,
    Schema1 = proplists:get_value(schema1_fixture, Config, true),
    DocumentPeers =
        case Schema1 of
            true -> [schema1_fixture_peer(Peer, Port) || Peer <- Peers];
            false -> Peers
        end,
    SchemaVersion = case Schema1 of true -> 1; false -> 3 end,
    Document0 = #{
            <<"schema_version">> => SchemaVersion,
            <<"peers">> => DocumentPeers,
            <<"routes">> => Routes,
            <<"partners">> => test_partners(Peers),
            <<"roles">> => [],
            <<"sctp_parameter_sets">> => ParameterSets
        },
    Document =
        case proplists:get_value(management_users, Config, undefined) of
            undefined -> Document0;
            Users -> Document0#{<<"management_users">> => Users}
        end,
    ok = file:write_file(File, json:encode(Document)),
    ok = file:change_mode(File, 8#600),
    ListenerIds = [maps:get(<<"listener_id">>, P, <<>>) || P <- Peers],
    SctpListeners0 =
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
    SctpListeners = SctpListeners0 ++ extra_listeners(Config, extra_sctp_listener, Port),
    opendsc_config_test_support:install_environment([
            {origin_host, <<"opendsc.example.net">>},
            {origin_realm, <<"example.net">>},
            {listen_address, <<"127.0.0.1">>},
            {listen_port, Port + 1},
            {sctp_listeners, SctpListeners},
            {tcp_listeners,
                [
                    #{id => <<"tcp-backup">>, addresses => [?LOCAL], port => Port + 3}
                 || lists:member(<<"tcp-backup">>, ListenerIds)
                ] ++ extra_listeners(Config, extra_tcp_listener, Port)},
            {diameter_file, File},
            {config_state_dir, StateDir},
            {capture_directory, CaptureDir},
            {capture_storage_quota_bytes, 1048576},
            {vendor_id, 10415},
            {tw_ms, 6000},
            {tc_ms, 1000},
            {capx_timeout_ms, 1000},
            {dpa_timeout_ms, proplists:get_value(dpa_timeout_ms, Config, 200)}
        ]
    ),
    ?assertEqual(ok, opendsc:start()),
    Port.

schema1_fixture_peer(Peer, Port) ->
    LocalPort =
        case maps:get(<<"direction">>, Peer) of
            <<"inbound">> ->
                case maps:get(<<"listener_id">>, Peer) of
                    <<"sctp1">> -> Port;
                    <<"sctp2">> -> Port + 2;
                    <<"unassigned">> -> Port + 2;
                    <<"tcp-primary">> -> Port + 1;
                    <<"tcp-backup">> -> Port + 3;
                    <<"tcp-wrong">> -> Port + 4
                end;
            <<"outbound">> -> maps:get(<<"local_port">>, Peer, 0)
        end,
    (maps:without([<<"origin_host">>, <<"origin_realm">>, <<"listener_id">>], Peer))#{
        <<"diameter_host">> => maps:get(<<"origin_host">>, Peer),
        <<"diameter_realm">> => maps:get(<<"origin_realm">>, Peer),
        <<"local_port">> => LocalPort
    }.

test_partners(Peers) ->
    [
        #{
            <<"id">> => PeerId,
            <<"peer_ids">> => [PeerId],
            <<"inbound_origin_realms">> => [<<"example.net">>],
            <<"outbound_destination_realms">> => [<<"home.example.net">>],
            <<"applications">> => [16777251, 999],
            <<"commands">> => [316],
            <<"on_reject">> => #{<<"action">> => <<"answer">>, <<"result_code">> => 3002}
        }
     || Peer <- Peers,
        PeerId <- [maps:get(<<"id">>, Peer)]
    ].

extra_listeners(Config, Key, Port) ->
    [
        (maps:remove(port_offset, Extra))#{port => Port + maps:get(port_offset, Extra)}
     || {K, Extra} <- Config, K =:= Key
    ].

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
    cea(H, <<"out.example.net">>).

cea(H, Host) ->
    cea(H, Host, {127, 0, 0, 2}).

cea(H, Host, Address) ->
    opendsc_test_peer:answer(
        H,
        'CEA',
        [
            {'Result-Code', 2001},
            {'Origin-Host', Host},
            {'Origin-Realm', <<"example.net">>},
            {'Host-IP-Address', [Address]},
            {'Vendor-Id', 10415},
            {'Product-Name', <<"test">>},
            {'Auth-Application-Id', [16#FFFFFFFF]}
        ]
    ).

accept(L) ->
    accept(L, erlang:monotonic_time(millisecond) + 5000).

accept(L, Deadline) ->
    case gen_sctp:recv(L, max(0, Deadline - erlang:monotonic_time(millisecond))) of
        {ok, {_, _, _, #sctp_assoc_change{state = comm_up, assoc_id = Id}}} -> {ok, Id};
        {ok, _} -> accept(L, Deadline);
        Error -> Error
    end.

recv_on(S, Assoc) ->
    recv_on(S, Assoc, erlang:monotonic_time(millisecond) + 5000).

recv_on(S, Assoc, Deadline) ->
    case gen_sctp:recv(S, max(0, Deadline - erlang:monotonic_time(millisecond))) of
        {ok, {_, _, _, Data}} when is_binary(Data) ->
            {ok, diameter_codec:decode(diameter_gen_base_rfc6733, Data)};
        {ok, _} ->
            recv_on(S, Assoc, Deadline);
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
    case length(Live) =:= Count of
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
    case necto_config_guard:dispatch_allowed() of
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

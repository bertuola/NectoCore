-module(opendsc_peer_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").
-export([
    all/0,
    init_per_suite/1,
    end_per_suite/1,
    start_missing/1,
    windows_f5_disabled/1,
    invalid_bootstrap/1,
    configured_inbound/1,
    management_peer_views/1,
    disabled_outbound_peer/1,
    silent_stop/1,
    long_silent_stop/1,
    application_request/1,
    init_per_testcase/2,
    end_per_testcase/2,
    capabilities_timeout/1,
    watchdog_failure/1,
    registry_restart/1,
    direct_teardown/1,
    configuration_files/1,
    unreachable_outbound/1,
    occupied_listener/1,
    production_capabilities/1,
    proxy_capabilities/1,
    inbound_proxy_capabilities/1,
    admission_matrix/1,
    outbound_mismatch/1,
    outbound_capx_timeout/1,
    remote_disconnect/1,
    responding_stop/1,
    healthy_watchdog/1,
    configuration_snapshot/1,
    outbound_dpr_retries/1,
    outbound_tw_recovery/1,
    pending_stop/1,
    concurrent_duplicates/1,
    concurrent_stop/1,
    default_stop/1,
    mixed_stop/1,
    suspect_stop/1,
    escaped_identity/1,
    delayed_retry_observation/1,
    recovery_attempt_failure/1,
    rapid_restart_guard/1,
    pending_outbound_stop/1,
    pending_retry_stop/1,
    shutdown_budget_failure/1,
    shutdown_worker_failure/1,
    forged_host_ip/1,
    outbound_reopen/1,
    direct_budget_failure/1,
    direct_default_teardown/1,
    outbound_watchdog_failure/1
]).
-export([groups/0, init_per_group/2, end_per_group/2]).
-export([child_case/2]).
-export([assert_capx_context/4, watchdog_interval/1, assert_silent_down/2]).

all() ->
    [
        start_missing,
        windows_f5_disabled,
        invalid_bootstrap,
        configured_inbound,
        disabled_outbound_peer,
        silent_stop,
        long_silent_stop,
        capabilities_timeout,
        watchdog_failure,
        registry_restart,
        direct_teardown,
        configuration_files,
        unreachable_outbound,
        occupied_listener,
        production_capabilities,
        proxy_capabilities,
        inbound_proxy_capabilities,
        admission_matrix,
        outbound_mismatch,
        outbound_capx_timeout,
        remote_disconnect,
        responding_stop,
        healthy_watchdog,
        configuration_snapshot,
        outbound_dpr_retries,
        outbound_tw_recovery,
        pending_stop,
        concurrent_duplicates,
        concurrent_stop,
        default_stop,
        mixed_stop,
        suspect_stop,
        escaped_identity,
        delayed_retry_observation,
        recovery_attempt_failure,
        rapid_restart_guard,
        pending_outbound_stop,
        pending_retry_stop,
        shutdown_budget_failure,
        shutdown_worker_failure,
        forged_host_ip,
        outbound_reopen,
        direct_budget_failure,
        direct_default_teardown,
        outbound_watchdog_failure,
        {group, ipv6_lifecycle}
    ].
groups() ->
    [
        {ipv6_lifecycle, [], [
            configured_inbound,
            disabled_outbound_peer,
            unreachable_outbound,
            occupied_listener,
            capabilities_timeout,
            outbound_capx_timeout,
            outbound_mismatch,
            watchdog_failure,
            healthy_watchdog,
            outbound_dpr_retries,
            outbound_tw_recovery,
            remote_disconnect,
            default_stop,
            long_silent_stop,
            direct_teardown,
            responding_stop,
            mixed_stop,
            suspect_stop,
            pending_stop,
            concurrent_stop,
            application_request,
            escaped_identity,
            start_missing,
            configuration_snapshot,
            delayed_retry_observation,
            recovery_attempt_failure,
            rapid_restart_guard,
            pending_outbound_stop,
            pending_retry_stop,
            shutdown_budget_failure,
            shutdown_worker_failure,
            forged_host_ip,
            outbound_reopen,
            direct_budget_failure,
            direct_default_teardown,
            outbound_watchdog_failure
        ]}
    ].
init_per_group(ipv6_lifecycle, C) ->
    _ = opendsc:stop(),
    persistent_term:erase({?MODULE, peer_ports}),
    [{ip_family, inet6} | C].
end_per_group(ipv6_lifecycle, _C) ->
    _ = opendsc:stop(),
    persistent_term:erase({?MODULE, peer_ports}),
    ok;
end_per_group(_, _) ->
    ok.
init_per_suite(C) ->
    C.
end_per_suite(_) -> ok.
init_per_testcase(windows_f5_disabled, C) ->
    case os:type() of
        {win32, _} -> init_per_testcase(testcase, C);
        _ -> {skip, "Windows platform gate"}
    end;
init_per_testcase(_, C) ->
    Context =
        case os:type() of
            {unix, linux} -> opendsc_alarm_disk_test_support:start_ct_service();
            _ -> undefined
        end,
    ok = logger:add_handler(
        opendsc_ct_capture,
        opendsc_capture_handler,
        #{level => all, config => #{owner => self()}}
    ),
    [{f5_ct_service, Context} | C].
end_per_testcase(_, C) ->
    opendsc:stop(),
    remove_state_dir(),
    ok = logger:remove_handler(opendsc_ct_capture),
    case proplists:get_value(f5_ct_service, C) of
        undefined -> ok;
        Context -> opendsc_alarm_disk_test_support:stop_ct_service(Context)
    end.
start_missing(Config) ->
    %% F10: with neither a primary nor a last-known-good source, startup is
    %% refused instead of running with an empty peer list.
    setup(Config, []),
    Port = persistent_term:get({?MODULE, primary_port}),
    ok = application:set_env(
        opendsc,
        diameter_file,
        filename:join(private_root(), "missing.json")
    ),
    ?assertMatch({error, _}, opendsc:start()),
    ?assertMatch({error, _}, opendsc:start()),
    ?assertEqual(undefined, whereis(opendsc_service)),
    ?assertEqual({error, not_ready}, opendsc_config:snapshot()),
    {Address, Family} = endpoint(Config),
    ?assertEqual(
        {error, econnrefused},
        gen_tcp:connect(Address, Port, [Family, binary, {active, false}], 1000)
    ),
    Logs = collect_logs([]),
    ?assertEqual([], [L || #{<<"event">> := <<"diameter.peer.up">>} = L <- Logs]),
    {ok, #{filters := Filters}} = logger:get_handler_config(default),
    ?assertNot(lists:keymember(opendsc_safety, 1, Filters)),
    ?assertEqual(ok, opendsc:stop()),
    ?assertEqual(ok, opendsc:stop()).
windows_f5_disabled(Config) ->
    case os:type() of
        {win32, _} ->
            setup(Config, []),
            {ok, _} = application:ensure_all_started(os_mon),
            BeforeEnv = lists:sort(application:get_all_env(os_mon)),
            BeforeHandlers = lists:sort(gen_event:which_handlers(alarm_handler)),
            ?assertEqual(ok, opendsc:start()),
            ?assert(is_pid(whereis(opendsc_service))),
            ?assertEqual(undefined, whereis(opendsc_alarm_sup)),
            ?assertEqual(undefined, whereis(opendsc_alarm_store)),
            ?assertEqual(undefined, whereis(opendsc_alarm)),
            ?assertEqual(undefined, whereis(opendsc_alarm_adapter)),
            ?assertEqual(BeforeHandlers, lists:sort(gen_event:which_handlers(alarm_handler))),
            ?assertEqual(BeforeEnv, lists:sort(application:get_all_env(os_mon))),
            Logs = collect_logs([]),
            Disabled = [L || #{<<"event">> := <<"alarm.disabled">>} = L <- Logs],
            ?assertMatch(
                [#{<<"reason">> := #{<<"category">> := <<"unsupported_platform">>}}],
                Disabled
            );
        _ ->
            {skip, "Windows platform gate"}
    end.
invalid_bootstrap(Config) ->
    setup(Config, []),
    ok = opendsc_config_test_support:set_global(tw_ms, 1),
    ?assertMatch({error, _}, opendsc:start()).
silent_stop(Config) -> stop_case(Config, 200).
long_silent_stop(Config) -> stop_case(Config, 6000).
default_stop(Config) -> stop_case(Config, 2000).
direct_teardown(Config) ->
    direct_stop_case(Config, 6000).
direct_default_teardown(Config) ->
    direct_stop_case(Config, 2000).

%% F10: stopping opendsc_sup outside application stop is lost guard lifetime,
%% which fences traffic and stops the node. The direct-stop cases therefore
%% run OpenDSC in an owned node; peers and assertions stay in this node, and
%% the node must end with the guard's fatal stop after the DPR/DPA exchange.
direct_stop_case(Config, D) ->
    {Address, Family} = endpoint(Config),
    {ok, L} = gen_tcp:listen(0, [Family, binary, {ip, Address}, {active, false}]),
    {ok, {_, OutPort}} = inet:sockname(L),
    try
        setup(Config, [
            outbound_peer(Address, OutPort),
            peer(<<"in.example.net">>, Config),
            peer(<<"reply.example.net">>, Config)
        ]),
        ok = opendsc_config_test_support:set_global(dpa_timeout_ms, D),
        Node = start_direct_node(#{stop_timeout => D + 4000}),
        {ok, Out} = gen_tcp:accept(L, 10000),
        try
            {ok, #diameter_packet{header = CerH}} = opendsc_test_peer:recv(Out, 1000),
            ok = send_cea(Out, CerH, <<"out.example.net">>, <<"example.net">>, Address),
            Port = persistent_term:get({?MODULE, primary_port}),
            In = connect(Port, <<"in.example.net">>),
            try
                Reply = connect(Port, <<"reply.example.net">>),
                try
                    Mark = await_node_events(Node, <<"diameter.peer.up">>, 3),
                    ok = release_direct_node(Node),
                    lists:foreach(
                        fun(S) ->
                            {ok, #diameter_packet{msg = DPR}} = opendsc_test_peer:recv(S, 1000),
                            ?assertEqual(
                                2, diameter_gen_base_rfc6733:'#get-'('Disconnect-Cause', DPR)
                            )
                        end,
                        [In, Out]
                    ),
                    {ok, #diameter_packet{header = H, msg = ReplyDPR}} =
                        opendsc_test_peer:recv(Reply, 1000),
                    ?assertEqual(
                        2, diameter_gen_base_rfc6733:'#get-'('Disconnect-Cause', ReplyDPR)
                    ),
                    ok = gen_tcp:send(
                        Reply,
                        opendsc_test_peer:answer(H, 'DPA', [
                            {'Result-Code', 2001},
                            {'Origin-Host', <<"reply.example.net">>},
                            {'Origin-Realm', <<"example.net">>}
                        ])
                    ),
                    ?assertEqual({error, closed}, gen_tcp:recv(Reply, 0, 1000)),
                    Stop = await_direct_node(Node, D + 15000),
                    ?assertMatch(
                        #{result := ok, registry := undefined, transports := undefined}, Stop
                    ),
                    ?assert(lists:member(maps:get(dependencies, Stop), [true, terminating])),
                    Elapsed = maps:get(elapsed, Stop),
                    ?assert(Elapsed >= D andalso Elapsed < D + 2000),
                    lists:foreach(
                        fun(S) ->
                            ?assertEqual({error, closed}, gen_tcp:recv(S, 0, 1000))
                        end,
                        [In, Out]
                    ),
                    ?assertEqual({error, timeout}, gen_tcp:accept(L, 100)),
                    Logs = lists:nthtail(Mark, node_logs(Node)),
                    assert_disconnect_deadlines(Logs, D, 3, 2),
                    ?assertEqual(
                        3, length([E || #{<<"event">> := <<"diameter.peer.down">>} = E <- Logs])
                    ),
                    ?assertEqual([], [
                        E
                     || #{<<"event">> := Event} = E <- Logs,
                        Event =:= <<"diameter.peer.up">> orelse
                            Event =:= <<"diameter.peer.connecting">>
                    ])
                after
                    gen_tcp:close(Reply)
                end
            after
                gen_tcp:close(In)
            end
        after
            gen_tcp:close(Out)
        end
    after
        gen_tcp:close(L)
    end.

start_direct_node(Options) ->
    %% The peers in this node still need the Diameter codec's sequence table.
    {ok, _} = application:ensure_all_started(diameter),
    Root = private_root(),
    CaptureDirectory = filename:join(Root, "captures"),
    ok = file:make_dir(CaptureDirectory),
    ok = file:change_mode(CaptureDirectory, 8#700),
    Fixture = Options#{
        directory => Root,
        environment => lists:keystore(
            capture_directory,
            1,
            lists:keystore(
                capture_storage_quota_bytes,
                1,
                application:get_all_env(opendsc),
                {capture_storage_quota_bytes, 1048576}
            ),
            {capture_directory, CaptureDirectory}
        )
    },
    Parent = self(),
    Runner = spawn(fun() ->
        Result =
            try
                opendsc_config_node:run_case(?MODULE, direct_stop, Fixture)
            catch
                Class:Reason -> {Class, Reason}
            end,
        Parent ! {direct_node, self(), Result}
    end),
    Node = #{root => Root, runner => Runner},
    await_node(Node, fun() -> filelib:is_regular(filename:join(Root, "ready")) end, 30000),
    Node.

release_direct_node(#{root := Root}) ->
    file:write_file(filename:join(Root, "go"), <<>>).

%% The owned node must report its stop observation and then be stopped by the
%% F10 guard: a zero or assertion-failure (74) exit is not a fatal-stop proof.
await_direct_node(#{runner := Runner}, Timeout) ->
    receive
        {direct_node, Runner, #{exit_status := Status, output := Output} = Result} ->
            ?assert(Status =/= 0, Result),
            ?assert(Status =/= 74, Result),
            ?assertNotEqual(nomatch, binary:match(Output, <<"f10_fatal">>), Result),
            {match, [R, Elapsed, Registry, Transports, Dependencies]} = re:run(
                Output,
                <<"\\{direct_stop,(\\w+),(\\d+),(\\w+),(\\w+),(\\w+)\\}">>,
                [{capture, all_but_first, binary}]
            ),
            #{
                result => binary_to_atom(R),
                elapsed => binary_to_integer(Elapsed),
                registry => binary_to_atom(Registry),
                transports => binary_to_atom(Transports),
                dependencies => binary_to_atom(Dependencies)
            };
        {direct_node, Runner, Other} ->
            ct:fail({direct_node_failed, Other})
    after Timeout -> ct:fail(direct_node_timeout)
    end.

node_logs(#{root := Root}) ->
    case file:read_file(filename:join(Root, "events.jsonl")) of
        {ok, Bin} -> [json:decode(Line) || Line <- binary:split(Bin, <<"\n">>, [global, trim_all])];
        {error, enoent} -> []
    end.

%% Wait until the node has logged Count events of Name; return the log length.
await_node_events(Node, Name, Count) ->
    await_node(
        Node,
        fun() ->
            length([L || #{<<"event">> := E} = L <- node_logs(Node), E =:= Name]) >= Count
        end,
        5000
    ),
    length(node_logs(Node)).

await_node(#{runner := Runner} = Node, Ready, Timeout) ->
    case Ready() of
        true ->
            ok;
        false when Timeout =< 0 ->
            ct:fail(direct_node_not_ready);
        false ->
            receive
                {direct_node, Runner, Early} -> ct:fail({direct_node_exited, Early})
            after 20 -> await_node(Node, Ready, Timeout - 20)
            end
    end.

%% Owned-node side of the direct-stop cases; never returns, because the guard
%% stops the node once the supervisor is gone.
child_case(direct_stop, #{directory := Root, environment := Environment} = Fixture) ->
    Events = filename:join(Root, "events.jsonl"),
    Writer = spawn(fun() -> event_writer(Events) end),
    ok = logger:add_handler(
        opendsc_direct_capture,
        opendsc_capture_handler,
        #{level => all, config => #{owner => Writer}}
    ),
    _ = application:load(opendsc),
    ok = opendsc_config_test_support:install_environment(Environment),
    ok = opendsc:start(),
    ok = file:write_file(filename:join(Root, "ready"), <<>>),
    await_go(filename:join(Root, "go"), 30000),
    case maps:get(expire_budget, Fixture, false) of
        true ->
            _ = sys:replace_state(opendsc_service, fun(State) ->
                State#{deadline => erlang:monotonic_time(millisecond) + 100}
            end),
            ok;
        false ->
            ok
    end,
    Sup = whereis(opendsc_sup),
    Start = erlang:monotonic_time(millisecond),
    Result = gen_server:stop(Sup, normal, maps:get(stop_timeout, Fixture)),
    %% The fatal guard may already have started application shutdown.
    Dependencies =
        try application:which_applications() of
            Apps -> lists:all(fun(App) -> lists:keymember(App, 1, Apps) end, [diameter, sasl, os_mon])
        catch
            exit:terminating -> terminating
        end,
    erlang:display(
        {direct_stop, Result, erlang:monotonic_time(millisecond) - Start, whereis(opendsc_registry),
            diameter:service_info(opendsc, transport),
            Dependencies}
    ),
    timer:sleep(infinity).

event_writer(File) ->
    receive
        {json_log, Bin} ->
            ok = file:write_file(File, [Bin, $\n], [append]),
            event_writer(File)
    end.

await_go(File, Timeout) when Timeout > 0 ->
    case filelib:is_regular(File) of
        true ->
            ok;
        false ->
            timer:sleep(20),
            await_go(File, Timeout - 20)
    end.

registry_restart(Config) ->
    setup(Config, []),
    ok = opendsc:start(),
    OldService = whereis(opendsc_service),
    OldRegistry = whereis(opendsc_registry),
    exit(OldRegistry, kill),
    wait_restart(OldService, 100),
    ?assertNotEqual(OldRegistry, whereis(opendsc_registry)).
wait_restart(_, 0) ->
    ct:fail(service_not_restarted);
wait_restart(Old, N) ->
    case whereis(opendsc_service) of
        P when is_pid(P), P =/= Old -> ok;
        _ ->
            timer:sleep(20),
            wait_restart(Old, N - 1)
    end.
configuration_files(Config) ->
    setup(Config, []),
    {ok, File} = application:get_env(opendsc, diameter_file),
    lists:foreach(
        fun(Bin) ->
            ok = file:write_file(File, Bin),
            ?assertMatch({error, _}, opendsc:start())
        end,
        [<<"{">>, <<"[]">>, <<"{}">>, <<"{\"peers\":true}">>]
    ),
    %% An unprotected primary location is a bounded bootstrap failure that
    %% restores the logger, so a corrected configuration can start afterwards.
    ok = file:write_file(File, json:encode(#{<<"schema_version">> => 1, <<"peers">> => []})),
    Shared = filename:join(private_root(), "shared"),
    ok = file:make_dir(Shared),
    ok = file:change_mode(Shared, 8#777),
    {ok, _} = file:copy(File, filename:join(Shared, "diameter.json")),
    ok = application:set_env(opendsc, diameter_file, filename:join(Shared, "diameter.json")),
    _ = collect_logs([]),
    ?assertMatch(
        {error,
            {opendsc, {#{event := <<"config.bootstrap_invalid">>, setting := diameter_file}, _}}},
        opendsc:start()
    ),
    ?assertMatch(
        [#{<<"event">> := <<"config.bootstrap_invalid">>}],
        [L || #{<<"event">> := <<"config.bootstrap_invalid">>} = L <- collect_logs([])]
    ),
    {ok, #{filters := Filters}} = logger:get_handler_config(default),
    ?assertNot(lists:keymember(opendsc_safety, 1, Filters)),
    ok = application:set_env(opendsc, diameter_file, private_root()),
    ?assertMatch({error, _}, opendsc:start()).
unreachable_outbound(Config) ->
    {Address, Family} = endpoint(Config),
    {ok, L} = gen_tcp:listen(0, [Family, {ip, Address}, {active, false}]),
    {ok, {_, UnavailablePort}} = inet:sockname(L),
    ok = gen_tcp:close(L),
    P = (peer(<<"out.example.net">>, Config))#{
        <<"direction">> => <<"outbound">>,
        <<"port">> => UnavailablePort
    },
    setup(Config, [P]),
    ok = opendsc:start(),
    _ = wait_event(<<"diameter.peer.connect_failed">>, erlang:monotonic_time(millisecond) + 10000),
    Retry = wait_event(
        <<"diameter.peer.reconnect_scheduled">>,
        erlang:monotonic_time(millisecond) + 2000
    ),
    ?assertEqual(1, opendsc_log_test_helpers:field(Retry, <<"attempt">>)),
    Next = wait_event(<<"diameter.peer.connecting">>, erlang:monotonic_time(millisecond) + 2500),
    ?assertEqual(2, opendsc_log_test_helpers:field(Next, <<"attempt">>)),
    ?assertEqual(<<"tc">>, opendsc_log_test_helpers:field(Retry, <<"timer_kind">>)),
    ?assertEqual(
        proplists:get_value(tc_ms, Config, 1000),
        opendsc_log_test_helpers:field(Retry, <<"delay_min_ms">>)
    ),
    ?assert(
        opendsc_log_test_helpers:timestamp_us(Next) - opendsc_log_test_helpers:timestamp_us(Retry) >=
            800000
    ),
    ok.
rapid_restart_guard(Config) ->
    {Address, Family} = endpoint(Config),
    {ok, L} = gen_tcp:listen(0, [Family, binary, {ip, Address}, {active, false}]),
    {ok, {_, Port}} = inet:sockname(L),
    setup([{tc_ms, 100} | Config], [outbound_peer(Address, Port)]),
    ok = opendsc_config_test_support:set_global(capx_timeout_ms, 100),
    try
        ok = opendsc:start(),
        {ok, S} = gen_tcp:accept(L, 1000),
        try
            {ok, _} = opendsc_test_peer:recv(S, 1000),
            ?assertEqual({error, closed}, gen_tcp:recv(S, 0, 1000)),
            Retry = wait_event(
                <<"diameter.peer.reconnect_scheduled">>,
                erlang:monotonic_time(millisecond) + 1000
            ),
            ?assertEqual(100, opendsc_log_test_helpers:field(Retry, <<"delay_min_ms">>)),
            ?assertEqual(1000, opendsc_log_test_helpers:field(Retry, <<"delay_max_ms">>)),
            Next = wait_event(
                <<"diameter.peer.connecting">>,
                erlang:monotonic_time(millisecond) + 2000
            ),
            ?assert(
                opendsc_log_test_helpers:timestamp_us(Next) -
                    opendsc_log_test_helpers:timestamp_us(Retry) >= 800000
            ),
            {ok, Again} = gen_tcp:accept(L, 1000),
            gen_tcp:close(Again)
        after
            gen_tcp:close(S)
        end
    after
        gen_tcp:close(L),
        opendsc:stop()
    end.
pending_outbound_stop(Config) ->
    {Address, Family} = endpoint(Config),
    {ok, L} = gen_tcp:listen(0, [Family, binary, {ip, Address}, {active, false}]),
    {ok, {_, Port}} = inet:sockname(L),
    setup(Config, [outbound_peer(Address, Port)]),
    try
        ok = opendsc:start(),
        {ok, S} = gen_tcp:accept(L, 1000),
        try
            {ok, _} = opendsc_test_peer:recv(S, 1000),
            ok = opendsc:stop(),
            ?assertEqual({error, closed}, gen_tcp:recv(S, 0, 1000)),
            ?assertEqual({error, timeout}, gen_tcp:accept(L, 1200)),
            Logs = collect_logs([]),
            ?assertEqual([], [
                Log
             || #{<<"event">> := E} = Log <- Logs,
                E =:= <<"diameter.peer.dpr_sent">> orelse
                    E =:= <<"diameter.peer.reconnect_scheduled">>
            ])
        after
            gen_tcp:close(S)
        end
    after
        gen_tcp:close(L),
        opendsc:stop()
    end.
pending_retry_stop(Config) ->
    {Address, Family} = endpoint(Config),
    {ok, L} = gen_tcp:listen(0, [Family, {ip, Address}, {active, false}]),
    {ok, {_, Port}} = inet:sockname(L),
    ok = gen_tcp:close(L),
    setup(Config, [outbound_peer(Address, Port)]),
    ok = opendsc:start(),
    _ = wait_event(
        <<"diameter.peer.reconnect_scheduled">>,
        erlang:monotonic_time(millisecond) + 3000
    ),
    ok = opendsc:stop(),
    timer:sleep(1200),
    Logs = collect_logs([]),
    ?assertEqual([], [
        Log
     || #{<<"event">> := E} = Log <- Logs,
        E =:= <<"diameter.peer.connecting">> orelse
            E =:= <<"diameter.peer.reconnect_scheduled">>
    ]).
shutdown_budget_failure(Config) ->
    shutdown_failure(Config, budget).
shutdown_worker_failure(Config) ->
    shutdown_failure(Config, worker).
direct_budget_failure(Config) ->
    setup(Config, [peer(<<"in.example.net">>, Config)]),
    ok = opendsc_config_test_support:set_global(dpa_timeout_ms, 6000),
    Node = start_direct_node(#{stop_timeout => 2000, expire_budget => true}),
    Port = persistent_term:get({?MODULE, primary_port}),
    S = connect(Port, <<"in.example.net">>),
    try
        Mark = await_node_events(Node, <<"diameter.peer.up">>, 1),
        ok = release_direct_node(Node),
        {ok, _} = opendsc_test_peer:recv(S, 1000),
        Stop = await_direct_node(Node, 15000),
        ?assertMatch(#{result := ok}, Stop),
        ?assert(maps:get(elapsed, Stop) < 1500),
        ?assertEqual({error, closed}, gen_tcp:recv(S, 0, 1000)),
        Logs = lists:nthtail(Mark, node_logs(Node)),
        ?assert(
            lists:any(
                fun(L) ->
                    opendsc_log_test_helpers:field(L, <<"reason">>, null) =:=
                        <<"shutdown_budget_exhausted">>
                end,
                Logs
            )
        ),
        ?assertEqual([], [L || #{<<"event">> := <<"diameter.peer.dpa_timeout">>} = L <- Logs])
        %% A restart in the same node is no longer possible after a direct
        %% stop; restart after a public stop is covered by shutdown_failure/2.
    after
        gen_tcp:close(S)
    end.
shutdown_failure(Config, Mode) ->
    setup(Config, [peer(<<"in.example.net">>, Config)]),
    ok = opendsc_config_test_support:set_global(dpa_timeout_ms, 6000),
    ok = opendsc:start(),
    Port = persistent_term:get({?MODULE, primary_port}),
    S = connect(Port, <<"in.example.net">>),
    Parent = self(),
    try
        case Mode of
            budget ->
                _ = sys:replace_state(opendsc_service, fun(State) ->
                    State#{deadline => erlang:monotonic_time(millisecond) + 100}
                end);
            worker ->
                ok
        end,
        spawn(fun() -> Parent ! {failed_stop, opendsc_service:stop()} end),
        {ok, _} = opendsc_test_peer:recv(S, 1000),
        case Mode of
            worker ->
                #{worker := {Pid, _}} = sys:get_state(opendsc_service),
                exit(Pid, kill);
            budget ->
                ok
        end,
        Result =
            receive
                {failed_stop, R} -> R
            after 2000 -> ct:fail(failure_stop_timeout)
            end,
        ?assertMatch({error, _}, Result),
        ?assertEqual(Result, opendsc_service:stop()),
        ?assertEqual({error, closed}, gen_tcp:recv(S, 0, 1000)),
        ok = application:stop(opendsc),
        ?assertEqual(undefined, diameter:service_info(opendsc, transport)),
        Logs = collect_logs([]),
        ?assertEqual([], [L || #{<<"event">> := <<"diameter.peer.dpa_timeout">>} = L <- Logs]),
        ?assert(
            lists:any(
                fun(#{<<"event">> := E}) ->
                    E =:= <<"diameter.integration.error">>
                end,
                Logs
            )
        ),
        ok = opendsc:start(),
        Transports = diameter:service_info(opendsc, transport),
        ?assertEqual(1, length([T || T <- Transports, proplists:get_value(type, T) =:= listen])),
        ok = opendsc:stop()
    after
        gen_tcp:close(S),
        diameter:stop_service(opendsc),
        diameter:remove_transport(opendsc, true),
        application:stop(opendsc)
    end.
occupied_listener(Config) ->
    setup(Config, []),
    {Address, Family} = endpoint(Config),
    Port = persistent_term:get({?MODULE, primary_port}),
    {ok, L} = gen_tcp:listen(Port, [Family, {ip, Address}, {active, false}]),
    try
        ?assertMatch({error, _}, opendsc:start()),
        ?assertEqual(undefined, whereis(opendsc_service))
    after
        gen_tcp:close(L)
    end,
    ?assertEqual(ok, opendsc:start()).
wait_event(Name, Deadline) ->
    Remaining = max(0, Deadline - erlang:monotonic_time(millisecond)),
    receive
        {json_log, Bin} ->
            Log = json:decode(Bin),
            case maps:get(<<"event">>, Log) of
                Name -> Log;
                _ -> wait_event(Name, Deadline)
            end
    after Remaining -> ct:fail({missing_event, Name})
    end.
stop_case(Config, D) ->
    shutdown_matrix(Config, D, public).
shutdown_matrix(Config, D, Mode) ->
    {Address, Family} = endpoint(Config),
    {ok, L} = gen_tcp:listen(0, [Family, binary, {ip, Address}, {active, false}]),
    {ok, {_, OutPort}} = inet:sockname(L),
    try
        setup(Config, [
            outbound_peer(Address, OutPort),
            peer(<<"in.example.net">>, Config),
            peer(<<"reply.example.net">>, Config)
        ]),
        ok = opendsc_config_test_support:set_global(dpa_timeout_ms, D),
        ok = opendsc:start(),
        {ok, Out} = gen_tcp:accept(L, 2000),
        try
            {ok, #diameter_packet{header = CerH}} = opendsc_test_peer:recv(Out, 1000),
            ok = send_cea(Out, CerH, <<"out.example.net">>, <<"example.net">>, Address),
            _ = wait_event(<<"diameter.peer.up">>, erlang:monotonic_time(millisecond) + 1000),
            Port = persistent_term:get({?MODULE, primary_port}),
            In = connect(Port, <<"in.example.net">>),
            try
                _ = wait_event(<<"diameter.peer.up">>, erlang:monotonic_time(millisecond) + 1000),
                Reply = connect(Port, <<"reply.example.net">>),
                try
                    _ = wait_event(
                        <<"diameter.peer.up">>, erlang:monotonic_time(millisecond) + 1000
                    ),
                    _ = collect_logs([]),
                    Parent = self(),
                    Sup = whereis(opendsc_sup),
                    Start = erlang:monotonic_time(millisecond),
                    spawn(fun() ->
                        Result =
                            case Mode of
                                public -> opendsc:stop();
                                direct -> gen_server:stop(Sup, normal, D + 4000)
                            end,
                        Parent ! {matrix_stopped, Result}
                    end),
                    lists:foreach(
                        fun(S) ->
                            {ok, #diameter_packet{msg = DPR}} = opendsc_test_peer:recv(S, 1000),
                            ?assertEqual(
                                2, diameter_gen_base_rfc6733:'#get-'('Disconnect-Cause', DPR)
                            )
                        end,
                        [In, Out]
                    ),
                    {ok, #diameter_packet{header = H, msg = ReplyDPR}} =
                        opendsc_test_peer:recv(Reply, 1000),
                    ?assertEqual(
                        2, diameter_gen_base_rfc6733:'#get-'('Disconnect-Cause', ReplyDPR)
                    ),
                    ok = gen_tcp:send(
                        Reply,
                        opendsc_test_peer:answer(H, 'DPA', [
                            {'Result-Code', 2001},
                            {'Origin-Host', <<"reply.example.net">>},
                            {'Origin-Realm', <<"example.net">>}
                        ])
                    ),
                    ?assertEqual({error, closed}, gen_tcp:recv(Reply, 0, 1000)),
                    receive
                        {matrix_stopped, R} -> ?assertEqual(ok, R)
                    after D + 3000 -> ct:fail(shutdown_matrix_timeout)
                    end,
                    Elapsed = erlang:monotonic_time(millisecond) - Start,
                    ?assert(Elapsed >= D andalso Elapsed < D + 2000),
                    lists:foreach(
                        fun(S) ->
                            ?assertEqual({error, closed}, gen_tcp:recv(S, 0, 1000))
                        end,
                        [In, Out]
                    ),
                    ?assertEqual(undefined, whereis(opendsc_registry)),
                    ?assertEqual(undefined, diameter:service_info(opendsc, transport)),
                    ?assertEqual({error, timeout}, gen_tcp:accept(L, 100)),
                    Logs = collect_logs([]),
                    assert_disconnect_deadlines(Logs, D, 3, 2),
                    ?assertEqual(
                        3, length([E || #{<<"event">> := <<"diameter.peer.down">>} = E <- Logs])
                    ),
                    ?assertEqual([], [
                        E
                     || #{<<"event">> := Event} = E <- Logs,
                        Event =:= <<"diameter.peer.up">> orelse
                            Event =:= <<"diameter.peer.connecting">>
                    ]),
                    assert_shared_dependencies()
                after
                    gen_tcp:close(Reply)
                end
            after
                gen_tcp:close(In)
            end
        after
            gen_tcp:close(Out)
        end
    after
        gen_tcp:close(L),
        opendsc:stop(),
        application:stop(opendsc)
    end.
assert_disconnect_deadlines(Logs, D, SentCount, TimeoutCount) ->
    Sent = [L || #{<<"event">> := <<"diameter.peer.dpr_sent">>} = L <- Logs],
    Timeouts = [L || #{<<"event">> := <<"diameter.peer.dpa_timeout">>} = L <- Logs],
    ?assertEqual(SentCount, length(Sent)),
    ?assertEqual(TimeoutCount, length(Timeouts)),
    lists:foreach(
        fun(T) ->
            Id = opendsc_log_test_helpers:field(T, <<"peer_id">>),
            [Send] = [
                L
             || #{<<"peer">> := #{<<"id">> := P}} = L <- Sent,
                P =:= Id
            ],
            Elapsed =
                (opendsc_log_test_helpers:timestamp_us(T) -
                    opendsc_log_test_helpers:timestamp_us(Send)) div 1000,
            ?assert(Elapsed >= D - 20 andalso Elapsed < D + 1500)
        end,
        Timeouts
    ),
    Times = [opendsc_log_test_helpers:timestamp_us(L) || L <- Sent],
    ?assert(lists:max(Times) - lists:min(Times) < 1000000),
    ?assertEqual([], [L || #{<<"event">> := <<"diameter.peer.reconnect_scheduled">>} = L <- Logs]).
assert_shared_dependencies() ->
    Apps = application:which_applications(),
    lists:foreach(fun(App) -> ?assert(lists:keymember(App, 1, Apps)) end, [diameter, sasl, os_mon]).
application_request(Config) ->
    _ = opendsc:stop(),
    persistent_term:erase({?MODULE, peer_ports}),
    setup(Config, [peer(<<"in.example.net">>, Config)]),
    ok = opendsc:start(),
    Port = persistent_term:get({?MODULE, primary_port}),
    S = connect(Port, <<"in.example.net">>),
    try
        Payload = <<"synthetic-sensitive-session">>,
        Padding = ((4 - ((8 + byte_size(Payload)) rem 4)) rem 4) * 8,
        Avp = <<263:32, 16#40:8, (8 + byte_size(Payload)):24, Payload/binary, 0:Padding>>,
        ProxyHost = <<"proxy.example.net">>,
        ProxyHostPad = ((4 - ((8 + byte_size(ProxyHost)) rem 4)) rem 4) * 8,
        Group =
            <<280:32, 16#40:8, (8 + byte_size(ProxyHost)):24, ProxyHost/binary, 0:ProxyHostPad,
                33:32, 16#40:8, (8 + byte_size(Payload)):24, Payload/binary, 0:Padding>>,
        Proxy = <<284:32, 16#40:8, (8 + byte_size(Group)):24, Group/binary>>,
        ValidRequest = opendsc_s6a_peer:request(<<"in.example.net">>, 316, 123, 456, false),
        ValidAvps = [
            case opendsc_routing:header(Entry) of
                #diameter_avp{code = 263} = SessionId -> SessionId#diameter_avp{data = Payload};
                AvpHeader -> AvpHeader
            end
         || Entry <- ValidRequest#diameter_packet.avps,
            not lists:member((opendsc_routing:header(Entry))#diameter_avp.code, [284, 9999])
        ],
        <<_:20/binary, ValidBody/binary>> = opendsc_s6a_peer:encode(
            ValidRequest#diameter_packet{avps = ValidAvps}
        ),
        lists:foreach(
            fun(ProxyBytes) ->
                lists:foreach(
                    fun({Version, Flags, Result}) ->
                        Body =
                            case Result of
                                3008 -> ValidBody;
                                5011 -> ValidBody;
                                _ -> Avp
                            end,
                        Request =
                            <<Version:8, (20 + byte_size(Body) + byte_size(ProxyBytes)):24, Flags:8,
                                316:24, 16777251:32, 123:32, 456:32, Body/binary,
                                ProxyBytes/binary>>,
                        ok = gen_tcp:send(S, Request),
                        {ok, #diameter_packet{header = H, avps = AnswerAvps}} =
                            opendsc_test_peer:recv(S, 5000, diameter_gen_relay),
                        ?assertEqual(
                            [<<Result:32>>],
                            [A#diameter_avp.data || A <- opendsc_routing:values(268, AnswerAvps)]
                        ),
                        ?assertEqual(
                            {Version, Flags, Result >= 3000 andalso Result < 4000},
                            {Version, Flags, H#diameter_header.is_error}
                        ),
                        ?assertEqual(false, H#diameter_header.is_request),
                        ?assertEqual(false, H#diameter_header.is_retransmitted),
                        ?assertEqual(123, H#diameter_header.hop_by_hop_id),
                        ?assertEqual(456, H#diameter_header.end_to_end_id),
                        ?assertEqual(
                            [Payload],
                            [A#diameter_avp.data || A <- opendsc_routing:values(263, AnswerAvps)]
                        ),
                        case ProxyBytes of
                            <<>> ->
                                ?assertEqual([], opendsc_routing:values(284, AnswerAvps));
                            _ ->
                                [ProxyInfo] = opendsc_routing:values(284, AnswerAvps),
                                ?assertEqual(Group, ProxyInfo#diameter_avp.data)
                        end
                    end,
                    [
                        {1, 16#C0, 5005},
                        {1, 16#80, 3008},
                        {1, 16#D0, 5005},
                        {1, 16#E0, 3008},
                        {1, 16#A0, 3008},
                        {2, 16#C0, 5011}
                    ]
                )
            end,
            [<<>>, Proxy]
        ),
        Logs = collect_logs([]),
        Rejected = [L || #{<<"event">> := <<"diameter.routing.rejected">>} = L <- Logs],
        Invalid = [L || #{<<"event">> := <<"diameter.request.invalid">>} = L <- Logs],
        ?assertEqual(0, length(Rejected)),
        ?assertEqual(
            [3008, 5011, 3008, 5011],
            [opendsc_log_test_helpers:field(L, <<"result_code">>) || L <- Invalid]
        ),
        lists:foreach(
            fun(L) ->
                ?assertEqual(
                    <<"in.example.net">>, opendsc_log_test_helpers:field(L, <<"peer_id">>)
                ),
                ?assertEqual(316, opendsc_log_test_helpers:field(L, <<"command_code">>)),
                ?assertEqual(16777251, opendsc_log_test_helpers:field(L, <<"application_id">>)),
                ?assertEqual(<<"warning">>, maps:get(<<"level">>, L))
            end,
            Rejected ++ Invalid
        ),
        ?assertEqual(nomatch, binary:match(iolist_to_binary(json:encode(Logs)), Payload))
    after
        gen_tcp:close(S),
        opendsc:stop()
    end.

production_capabilities(Config) ->
    lists:foreach(
        fun({Address, Family, Bind, Vendor}) ->
            {ok, L} = gen_tcp:listen(0, [Family, binary, {ip, Address}, {active, false}]),
            {ok, {_, Port}} = inet:sockname(L),
            P0 = outbound_peer(Address, Port),
            P =
                case Bind of
                    true -> P0#{<<"local_address">> => list_to_binary(inet:ntoa(Address))};
                    false -> P0
                end,
            setup(Config, [P]),
            ok = opendsc_config_test_support:set_global(vendor_id, Vendor),
            try
                ok = opendsc:start(),
                {ok, S} = gen_tcp:accept(L, 2000),
                try
                    {ok, #diameter_packet{header = H, msg = CER}} = opendsc_test_peer:recv(S, 2000),
                    check_capabilities(CER, Address, Vendor),
                    ok = send_cea(S, H, <<"out.example.net">>, <<"example.net">>, Address),
                    Up = wait_event(
                        <<"diameter.peer.up">>, erlang:monotonic_time(millisecond) + 2000
                    ),
                    ?assertEqual(
                        list_to_binary(inet:ntoa(Address)),
                        opendsc_log_test_helpers:field(Up, <<"local_address">>)
                    ),
                    ?assertEqual(
                        <<"out.example.net">>, opendsc_log_test_helpers:field(Up, <<"peer_id">>)
                    ),
                    ?assertEqual(
                        <<"cea">>, opendsc_log_test_helpers:field(Up, <<"identity_source">>)
                    )
                after
                    gen_tcp:close(S)
                end
            after
                opendsc:stop(),
                gen_tcp:close(L)
            end
        end,
        [
            {{127, 0, 0, 1}, inet, false, 10415},
            {{127, 0, 0, 1}, inet, true, 70000},
            {{0, 0, 0, 0, 0, 0, 0, 1}, inet6, false, 10415},
            {{0, 0, 0, 0, 0, 0, 0, 1}, inet6, true, 70000}
        ]
    ).

outbound_dpr_retries(Config) ->
    lists:foreach(
        fun(Cause) ->
            outbound_established(Config, fun(S, L) ->
                ok = gen_tcp:send(
                    S,
                    opendsc_test_peer:packet(
                        [
                            'DPR',
                            {'Origin-Host', <<"out.example.net">>},
                            {'Origin-Realm', <<"example.net">>},
                            {'Disconnect-Cause', Cause}
                        ]
                    )
                ),
                {ok, #diameter_packet{msg = DPA}} = opendsc_test_peer:recv(S, 2000),
                ?assertEqual(2001, diameter_gen_base_rfc6733:'#get-'('Result-Code', DPA)),
                gen_tcp:close(S),
                Retry = wait_event(
                    <<"diameter.peer.reconnect_scheduled">>,
                    erlang:monotonic_time(millisecond) + 2000
                ),
                ?assertEqual(<<"tc">>, opendsc_log_test_helpers:field(Retry, <<"timer_kind">>)),
                Start = erlang:monotonic_time(millisecond),
                {ok, Again} = gen_tcp:accept(L, 2500),
                Elapsed = erlang:monotonic_time(millisecond) - Start,
                ?assert(Elapsed >= 800 andalso Elapsed < 2000),
                gen_tcp:close(Again)
            end)
        end,
        [0, 1, 2]
    ).
outbound_tw_recovery(Config) ->
    outbound_established(Config, fun(S, L) ->
        gen_tcp:close(S),
        Retry = wait_event(
            <<"diameter.peer.reconnect_scheduled">>,
            erlang:monotonic_time(millisecond) + 2000
        ),
        ?assertEqual(<<"tw">>, opendsc_log_test_helpers:field(Retry, <<"timer_kind">>)),
        ?assertEqual(4000, opendsc_log_test_helpers:field(Retry, <<"delay_min_ms">>)),
        ?assertEqual(8000, opendsc_log_test_helpers:field(Retry, <<"delay_max_ms">>)),
        ?assertEqual(null, opendsc_log_test_helpers:field(Retry, <<"scheduling_anchor">>)),
        Start = opendsc_log_test_helpers:field(Retry, <<"observed_at_ms">>),
        {ok, Again} = gen_tcp:accept(L, 10000),
        Elapsed = erlang:monotonic_time(millisecond) - Start,
        ?assert(Elapsed >= 3800 andalso Elapsed < 9000),
        gen_tcp:close(Again)
    end).
delayed_retry_observation(Config) ->
    outbound_established(Config, fun(S, L) ->
        Registry = whereis(opendsc_registry),
        ok = sys:suspend(Registry),
        Start = erlang:monotonic_time(millisecond),
        try
            gen_tcp:close(S),
            timer:sleep(2200)
        after
            ok = sys:resume(Registry)
        end,
        Retry = wait_event(
            <<"diameter.peer.reconnect_scheduled">>,
            erlang:monotonic_time(millisecond) + 1000
        ),
        ?assertEqual(<<"tw">>, opendsc_log_test_helpers:field(Retry, <<"timer_kind">>)),
        ?assertEqual(null, opendsc_log_test_helpers:field(Retry, <<"scheduling_anchor">>)),
        ?assert(opendsc_log_test_helpers:field(Retry, <<"observed_at_ms">>) - Start >= 2200),
        {ok, Again} = gen_tcp:accept(L, 9000),
        Elapsed = erlang:monotonic_time(millisecond) - Start,
        ?assert(Elapsed >= 3800 andalso Elapsed < 9000),
        gen_tcp:close(Again)
    end).
recovery_attempt_failure(Config) ->
    outbound_established(Config, fun(S, L) ->
        gen_tcp:close(S),
        _ = wait_event(
            <<"diameter.peer.reconnect_scheduled">>,
            erlang:monotonic_time(millisecond) + 1000
        ),
        {ok, Failed} = gen_tcp:accept(L, 10000),
        try
            {ok, _} = opendsc_test_peer:recv(Failed, 1000),
            ?assertEqual({error, closed}, gen_tcp:recv(Failed, 0, 2000)),
            Retry = wait_event(
                <<"diameter.peer.reconnect_scheduled">>,
                erlang:monotonic_time(millisecond) + 1000
            ),
            ?assertEqual(<<"tw">>, opendsc_log_test_helpers:field(Retry, <<"timer_kind">>)),
            ?assertEqual(2, opendsc_log_test_helpers:field(Retry, <<"attempt">>)),
            {ok, Again} = gen_tcp:accept(L, 10000),
            gen_tcp:close(Again)
        after
            gen_tcp:close(Failed)
        end
    end).
outbound_reopen(Config) ->
    outbound_established(Config, fun(S, L) ->
        gen_tcp:close(S),
        _ = wait_event(
            <<"diameter.peer.reconnect_scheduled">>,
            erlang:monotonic_time(millisecond) + 1000
        ),
        {ok, Again} = gen_tcp:accept(L, 10000),
        {Address, _} = endpoint(Config),
        try
            {ok, #diameter_packet{header = H}} = opendsc_test_peer:recv(Again, 1000),
            ok = send_cea(Again, H, <<"out.example.net">>, <<"example.net">>, Address),
            lists:foreach(
                fun(_) ->
                    answer_watchdog(Again),
                    Logs = collect_logs([]),
                    ?assertEqual([], [
                        Log
                     || #{
                            <<"event">> := <<"diameter.peer.up">>,
                            <<"attempt">> := 2
                        } = Log <- Logs
                    ]),
                    ?assertEqual([], [
                        Log
                     || #{
                            <<"new_state">> := <<"okay">>,
                            <<"attempt">> := 2
                        } = Log <- Logs
                    ])
                end,
                lists:seq(1, 2)
            ),
            answer_watchdog(Again),
            Up = wait_event(<<"diameter.peer.up">>, erlang:monotonic_time(millisecond) + 1000),
            ?assertEqual(2, opendsc_log_test_helpers:field(Up, <<"attempt">>)),
            ?assertEqual(<<"reopen">>, opendsc_log_test_helpers:field(Up, <<"previous_state">>)),
            ?assertEqual(<<"okay">>, opendsc_log_test_helpers:field(Up, <<"new_state">>)),
            ?assertEqual(<<"out.example.net">>, opendsc_log_test_helpers:field(Up, <<"peer_id">>)),
            ok = gen_tcp:send(
                Again,
                opendsc_test_peer:packet(
                    [
                        'DWR',
                        {'Origin-Host', <<"out.example.net">>},
                        {'Origin-Realm', <<"example.net">>}
                    ]
                )
            ),
            {ok, #diameter_packet{msg = DWA}} = opendsc_test_peer:recv(Again, 1000),
            ?assertEqual(2001, diameter_gen_base_rfc6733:'#get-'('Result-Code', DWA))
        after
            gen_tcp:close(Again)
        end
    end).
answer_watchdog(S) ->
    {ok, #diameter_packet{header = H}} = opendsc_test_peer:recv(S, 10000),
    ?assertEqual(280, H#diameter_header.cmd_code),
    ?assertEqual(true, H#diameter_header.is_request),
    ok = gen_tcp:send(
        S,
        opendsc_test_peer:answer(
            H,
            'DWA',
            [
                {'Result-Code', 2001},
                {'Origin-Host', <<"out.example.net">>},
                {'Origin-Realm', <<"example.net">>}
            ]
        )
    ).
outbound_established(Config, Fun) ->
    {Address, Family} = endpoint(Config),
    {ok, L} = gen_tcp:listen(0, [Family, binary, {ip, Address}, {active, false}]),
    {ok, {_, Port}} = inet:sockname(L),
    setup(Config, [outbound_peer(Address, Port)]),
    try
        ok = opendsc:start(),
        {ok, S} = gen_tcp:accept(L, 2000),
        try
            {ok, #diameter_packet{header = H}} = opendsc_test_peer:recv(S, 2000),
            ok = send_cea(S, H, <<"out.example.net">>, <<"example.net">>, Address),
            _ = wait_event(<<"diameter.peer.up">>, erlang:monotonic_time(millisecond) + 2000),
            Fun(S, L)
        after
            gen_tcp:close(S)
        end
    after
        opendsc:stop(),
        gen_tcp:close(L)
    end.
pending_stop(Config) ->
    setup(Config, []),
    ok = opendsc:start(),
    Port = persistent_term:get({?MODULE, primary_port}),
    {ok, S} = client_socket(Port),
    try
        ok = opendsc:stop(),
        ?assertEqual({error, closed}, gen_tcp:recv(S, 0, 1000))
    after
        gen_tcp:close(S)
    end.

concurrent_duplicates(Config) ->
    lists:foreach(
        fun({Address, Family}) ->
            P = (peer(<<"in.example.net">>))#{
                <<"address">> => list_to_binary(inet:ntoa(Address)),
                <<"local_address">> => list_to_binary(inet:ntoa(Address))
            },
            setup([{ip_family, Family} | Config], [P]),
            ok = opendsc:start(),
            Port = persistent_term:get({?MODULE, primary_port}),
            Sockets = [
                begin
                    {ok, S} = gen_tcp:connect(
                        Address, Port, [binary, Family, {active, false}], 1000
                    ),
                    S
                end
             || _ <- lists:seq(1, 8)
            ],
            try
                CER = opendsc_test_peer:cer(<<"in.example.net">>, <<"example.net">>, Address),
                lists:foreach(fun(S) -> ok = gen_tcp:send(S, CER) end, Sockets),
                Outcomes = [{S, opendsc_test_peer:recv(S, 2000)} || S <- Sockets],
                Winners = [
                    S
                 || {S, {ok, #diameter_packet{msg = CEA}}} <- Outcomes,
                    diameter_gen_base_rfc6733:'#get-'('Result-Code', CEA) =:= 2001
                ],
                ?assertEqual(1, length(Winners)),
                ?assertEqual(7, length([S || {S, {error, closed}} <- Outcomes])),
                [Winner] = Winners,
                ok = gen_tcp:send(
                    Winner,
                    opendsc_test_peer:packet(
                        [
                            'DWR',
                            {'Origin-Host', <<"in.example.net">>},
                            {'Origin-Realm', <<"example.net">>}
                        ]
                    )
                ),
                {ok, #diameter_packet{msg = DWA}} = opendsc_test_peer:recv(Winner, 1000),
                ?assertEqual(2001, diameter_gen_base_rfc6733:'#get-'('Result-Code', DWA)),
                Logs = collect_logs([]),
                ?assertEqual(
                    7,
                    length([
                        L
                     || L <- Logs,
                        opendsc_log_test_helpers:field(L, <<"reason">>) =:=
                            <<"duplicate_connection">>
                    ])
                ),
                ?assertEqual([], [
                    L
                 || #{
                        <<"event">> := <<"diameter.peer.down">>,
                        <<"local_port">> := CurrentPort
                    } = L <- Logs,
                    CurrentPort =:= Port
                ])
            after
                lists:foreach(fun gen_tcp:close/1, Sockets),
                opendsc:stop()
            end
        end,
        [{{127, 0, 0, 1}, inet}, {{0, 0, 0, 0, 0, 0, 0, 1}, inet6}]
    ).

concurrent_stop(Config) ->
    setup(Config, [peer(<<"in.example.net">>, Config)]),
    ok = opendsc:start(),
    Port = persistent_term:get({?MODULE, primary_port}),
    S = connect(Port, <<"in.example.net">>),
    Parent = self(),
    try
        [spawn(fun() -> Parent ! {stop_return, opendsc:stop()} end) || _ <- lists:seq(1, 5)],
        {ok, #diameter_packet{msg = DPR}} = opendsc_test_peer:recv(S, 1000),
        ?assertEqual(2, diameter_gen_base_rfc6733:'#get-'('Disconnect-Cause', DPR)),
        lists:foreach(
            fun(_) ->
                receive
                    {stop_return, Result} -> ?assertEqual(ok, Result)
                after 3000 -> ct:fail(concurrent_stop_timeout)
                end
            end,
            lists:seq(1, 5)
        ),
        ?assertEqual(ok, opendsc:stop()),
        Logs = collect_logs([]),
        ?assertEqual(1, length([L || #{<<"event">> := <<"diameter.peer.dpr_sent">>} = L <- Logs])),
        ?assertEqual(
            1, length([L || #{<<"event">> := <<"diameter.peer.dpa_timeout">>} = L <- Logs])
        )
    after
        gen_tcp:close(S)
    end.

mixed_stop(Config) ->
    setup(Config, [peer(<<"in.example.net">>, Config), peer(<<"other.example.net">>, Config)]),
    ok = opendsc_config_test_support:set_global(dpa_timeout_ms, 6000),
    ok = opendsc:start(),
    Port = persistent_term:get({?MODULE, primary_port}),
    S1 = connect(Port, <<"in.example.net">>),
    S2 = connect(Port, <<"other.example.net">>),
    Parent = self(),
    Start = erlang:monotonic_time(millisecond),
    spawn(fun() -> Parent ! {mixed_stopped, opendsc:stop()} end),
    try
        {ok, #diameter_packet{header = H}} = opendsc_test_peer:recv(S1, 1000),
        {ok, _} = opendsc_test_peer:recv(S2, 1000),
        ok = gen_tcp:send(
            S1,
            opendsc_test_peer:answer(
                H,
                'DPA',
                [
                    {'Result-Code', 2001},
                    {'Origin-Host', <<"in.example.net">>},
                    {'Origin-Realm', <<"example.net">>}
                ]
            )
        ),
        ?assertEqual({error, closed}, gen_tcp:recv(S1, 0, 1000)),
        receive
            {mixed_stopped, R} -> ?assertEqual(ok, R)
        after 8000 -> ct:fail(mixed_stop_timeout)
        end,
        ?assert(erlang:monotonic_time(millisecond) - Start < 8000),
        Logs = collect_logs([]),
        ?assertEqual(
            1, length([L || #{<<"event">> := <<"diameter.peer.dpa_timeout">>} = L <- Logs])
        )
    after
        gen_tcp:close(S1),
        gen_tcp:close(S2)
    end.
suspect_stop(Config) ->
    setup(Config, [peer(<<"in.example.net">>, Config)]),
    ok = opendsc:start(),
    Port = persistent_term:get({?MODULE, primary_port}),
    S = connect(Port, <<"in.example.net">>),
    Parent = self(),
    try
        {ok, _} = opendsc_test_peer:recv(S, 9000),
        wait_suspect(erlang:monotonic_time(millisecond) + 10000),
        spawn(fun() -> Parent ! {suspect_stopped, opendsc:stop()} end),
        {ok, #diameter_packet{msg = DPR}} = opendsc_test_peer:recv(S, 1000),
        ?assertEqual(2, diameter_gen_base_rfc6733:'#get-'('Disconnect-Cause', DPR)),
        receive
            {suspect_stopped, R} -> ?assertEqual(ok, R)
        after 2000 -> ct:fail(suspect_stop_timeout)
        end
    after
        gen_tcp:close(S)
    end.
wait_suspect(Deadline) ->
    Log = wait_event(<<"diameter.peer.watchdog">>, Deadline),
    case opendsc_log_test_helpers:field(Log, <<"new_state">>) of
        <<"suspect">> -> ok;
        _ -> wait_suspect(Deadline)
    end.
escaped_identity(Config) ->
    setup(Config, []),
    ok = opendsc:start(),
    Port = persistent_term:get({?MODULE, primary_port}),
    {Address, _} = endpoint(Config),
    {ok, S} = client_socket(Port),
    Host = <<"a\"b\\c\n">>,
    try
        ok = gen_tcp:send(S, opendsc_test_peer:cer(Host, <<"example.net">>, Address)),
        {ok, #diameter_packet{msg = CEA}} = opendsc_test_peer:recv(S, 1000),
        ?assertEqual(3010, diameter_gen_base_rfc6733:'#get-'('Result-Code', CEA)),
        Log = wait_event(
            <<"diameter.peer.admission_rejected">>,
            erlang:monotonic_time(millisecond) + 1000
        ),
        ?assertEqual(Host, opendsc_log_test_helpers:field(Log, <<"peer_origin_host">>)),
        ?assertEqual(null, opendsc_log_test_helpers:field(Log, <<"peer_id">>)),
        ?assertEqual(
            list_to_binary(inet:ntoa(Address)),
            opendsc_log_test_helpers:field(Log, <<"remote_address">>)
        )
    after
        gen_tcp:close(S)
    end.
forged_host_ip(Config) ->
    {Actual, _} = endpoint(Config),
    Claimed =
        case tuple_size(Actual) of
            4 -> {127, 0, 0, 2};
            8 -> {0, 0, 0, 0, 0, 0, 0, 2}
        end,
    P = (peer(<<"in.example.net">>, Config))#{
        <<"address">> => list_to_binary(inet:ntoa(Claimed))
    },
    setup(Config, [P]),
    ok = opendsc:start(),
    Port = persistent_term:get({?MODULE, primary_port}),
    {ok, S} = client_socket(Port),
    try
        ok = gen_tcp:send(
            S,
            opendsc_test_peer:cer(
                <<"in.example.net">>, <<"example.net">>, Claimed
            )
        ),
        {ok, #diameter_packet{msg = CEA}} = opendsc_test_peer:recv(S, 1000),
        ?assertEqual(3010, diameter_gen_base_rfc6733:'#get-'('Result-Code', CEA)),
        ?assertEqual({error, closed}, gen_tcp:recv(S, 0, 1000)),
        Log = wait_event(
            <<"diameter.peer.admission_rejected">>,
            erlang:monotonic_time(millisecond) + 1000
        ),
        ?assertEqual(<<"unknown_address">>, opendsc_log_test_helpers:field(Log, <<"reason">>)),
        ?assertEqual(
            list_to_binary(inet:ntoa(Actual)),
            opendsc_log_test_helpers:field(Log, <<"remote_address">>)
        ),
        ?assertEqual(null, opendsc_log_test_helpers:field(Log, <<"peer_id">>)),
        ?assertEqual(
            <<"in.example.net">>, opendsc_log_test_helpers:field(Log, <<"peer_origin_host">>)
        )
    after
        gen_tcp:close(S)
    end.

%% A proxy peer advertises exactly its configured applications instead of Relay;
%% an application without a dictionary binding fails startup explicitly.
inbound_proxy_capabilities(Config) ->
    setup(Config, [
        (peer(<<"in.example.net">>, Config))#{<<"advertised_applications">> => [16777251]}
    ]),
    ok = opendsc:start(),
    Port = persistent_term:get({?MODULE, primary_port}),
    try
        {Socket, CEA} = connect_with_cea(Port, <<"in.example.net">>, [16777251, 16777216]),
        try
            _ = wait_event(<<"diameter.peer.up">>, erlang:monotonic_time(millisecond) + 2000),
            ?assertEqual(
                [16777251],
                diameter_gen_base_rfc6733:'#get-'('Auth-Application-Id', CEA)
            )
        after
            gen_tcp:close(Socket)
        end
    after
        opendsc:stop()
    end.

proxy_capabilities(Config) ->
    Address = {127, 0, 0, 1},
    {ok, L} = gen_tcp:listen(0, [inet, binary, {ip, Address}, {active, false}]),
    {ok, {_, Port}} = inet:sockname(L),
    try
        setup(Config, [
            (outbound_peer(Address, Port))#{<<"advertised_applications">> => [16777216]}
        ]),
        ?assertMatch({error, _}, opendsc:start()),
        opendsc:stop(),
        setup(Config, [
            (outbound_peer(Address, Port))#{<<"advertised_applications">> => [16777251]}
        ]),
        ok = opendsc:start(),
        {ok, S} = gen_tcp:accept(L, 2000),
        try
            {ok, #diameter_packet{header = H, msg = CER}} = opendsc_test_peer:recv(S, 2000),
            ?assertEqual(
                [16777251],
                diameter_gen_base_rfc6733:'#get-'('Auth-Application-Id', CER)
            ),
            ok = send_cea(
                S, H, <<"out.example.net">>, <<"example.net">>, Address, [16777251, 16777216]
            ),
            _ = wait_event(<<"diameter.peer.up">>, erlang:monotonic_time(millisecond) + 2000)
        after
            gen_tcp:close(S)
        end
    after
        opendsc:stop(),
        gen_tcp:close(L)
    end.

check_capabilities(Msg, Address, Vendor) ->
    Get = fun(Key) -> diameter_gen_base_rfc6733:'#get-'(Key, Msg) end,
    ?assertEqual("opendsc.example.net", Get('Origin-Host')),
    ?assertEqual("example.net", Get('Origin-Realm')),
    ?assertEqual([Address], Get('Host-IP-Address')),
    ?assertEqual(Vendor, Get('Vendor-Id')),
    ?assertEqual([10415], Get('Supported-Vendor-Id')),
    ?assertEqual("OpenDSC", Get('Product-Name')),
    %% RFC 6733 section 2.4 and F1 FR-6: the relay advertises only Relay.
    ?assertEqual([16#FFFFFFFF], Get('Auth-Application-Id')),
    lists:foreach(
        fun(Key) -> ?assertEqual([], Get(Key)) end,
        [
            'Acct-Application-Id',
            'Vendor-Specific-Application-Id',
            'Firmware-Revision',
            'Origin-State-Id'
        ]
    ).

outbound_peer(Address, Port) ->
    (peer(<<"out.example.net">>))#{
        <<"direction">> => <<"outbound">>,
        <<"port">> => Port,
        <<"address">> => list_to_binary(inet:ntoa(Address)),
        <<"local_address">> => list_to_binary(inet:ntoa(Address))
    }.
send_cea(S, H, Host, Realm, Address) ->
    send_cea(S, H, Host, Realm, Address, [16#FFFFFFFF]).

send_cea(S, H, Host, Realm, Address, Applications) ->
    gen_tcp:send(
        S,
        opendsc_test_peer:answer(
            H,
            'CEA',
            [
                {'Result-Code', 2001},
                {'Origin-Host', Host},
                {'Origin-Realm', Realm},
                {'Host-IP-Address', [Address]},
                {'Vendor-Id', 10415},
                {'Product-Name', <<"test">>},
                {'Auth-Application-Id', Applications}
            ]
        )
    ).

admission_matrix(Config) ->
    lists:foreach(
        fun({Address, Family}) ->
            In = (peer(<<"in.example.net">>))#{
                <<"address">> => list_to_binary(inet:ntoa(Address)),
                <<"local_address">> => list_to_binary(inet:ntoa(Address))
            },
            Out = outbound_peer(Address, 1),
            lists:foreach(
                fun(Peers) ->
                    setup([{ip_family, Family} | Config], Peers),
                    ok = opendsc:start(),
                    Port = persistent_term:get({?MODULE, primary_port}),
                    try
                        lists:foreach(
                            fun({Host, Realm, Reason}) ->
                                {ok, S} = gen_tcp:connect(
                                    Address, Port, [Family, binary, {active, false}], 1000
                                ),
                                try
                                    ok = gen_tcp:send(
                                        S, opendsc_test_peer:cer(Host, Realm, Address)
                                    ),
                                    {ok, #diameter_packet{msg = CEA}} = opendsc_test_peer:recv(
                                        S, 2000
                                    ),
                                    ?assertEqual(
                                        3010, diameter_gen_base_rfc6733:'#get-'('Result-Code', CEA)
                                    ),
                                    ?assertEqual({error, closed}, gen_tcp:recv(S, 0, 2000)),
                                    Rejected = wait_event(
                                        <<"diameter.peer.admission_rejected">>,
                                        erlang:monotonic_time(millisecond) + 1000
                                    ),
                                    ?assertEqual(
                                        Reason,
                                        opendsc_log_test_helpers:field(Rejected, <<"reason">>)
                                    ),
                                    ?assertEqual(
                                        list_to_binary(inet:ntoa(Address)),
                                        opendsc_log_test_helpers:field(
                                            Rejected, <<"remote_address">>
                                        )
                                    )
                                after
                                    gen_tcp:close(S)
                                end
                            end,
                            [
                                {<<"wrong.example.net">>, <<"example.net">>,
                                    <<"identity_mismatch">>},
                                {<<"in.example.net">>, <<"wrong.net">>, <<"identity_mismatch">>},
                                %% F10: a dedicated endpoint admits only its assigned
                                %% peer, so an outbound-only identity is a mismatch
                                %% there, no longer a direction error.
                                {<<"out.example.net">>, <<"example.net">>, <<"identity_mismatch">>}
                            ]
                        ),
                        {ok, S1} = gen_tcp:connect(
                            Address, Port, [Family, binary, {active, false}], 1000
                        ),
                        try
                            ok = gen_tcp:send(
                                S1,
                                opendsc_test_peer:cer(
                                    <<"IN.EXAMPLE.NET">>, <<"EXAMPLE.NET">>, Address
                                )
                            ),
                            {ok, #diameter_packet{msg = CEA1}} = opendsc_test_peer:recv(S1, 2000),
                            check_capabilities(CEA1, Address, 10415),
                            _ = wait_event(
                                <<"diameter.peer.up">>, erlang:monotonic_time(millisecond) + 1000
                            ),
                            {ok, S2} = gen_tcp:connect(
                                Address, Port, [Family, binary, {active, false}], 1000
                            ),
                            try
                                ok = gen_tcp:send(
                                    S2,
                                    opendsc_test_peer:cer(
                                        <<"in.example.net">>, <<"example.net">>, Address
                                    )
                                ),
                                ?assertEqual({error, closed}, gen_tcp:recv(S2, 0, 2000)),
                                Duplicate = wait_event(
                                    <<"diameter.peer.admission_rejected">>,
                                    erlang:monotonic_time(millisecond) + 1000
                                ),
                                ?assertEqual(
                                    <<"duplicate_connection">>,
                                    opendsc_log_test_helpers:field(Duplicate, <<"reason">>)
                                ),
                                ok = gen_tcp:send(
                                    S1,
                                    opendsc_test_peer:packet(
                                        [
                                            'DWR',
                                            {'Origin-Host', <<"in.example.net">>},
                                            {'Origin-Realm', <<"example.net">>}
                                        ]
                                    )
                                ),
                                {ok, #diameter_packet{msg = DWA}} = opendsc_test_peer:recv(
                                    S1, 2000
                                ),
                                ?assertEqual(
                                    2001, diameter_gen_base_rfc6733:'#get-'('Result-Code', DWA)
                                )
                            after
                                gen_tcp:close(S2)
                            end
                        after
                            gen_tcp:close(S1)
                        end
                    after
                        opendsc:stop()
                    end
                end,
                [[In, Out], [Out, In]]
            )
        end,
        [{{127, 0, 0, 1}, inet}, {{0, 0, 0, 0, 0, 0, 0, 1}, inet6}]
    ).

outbound_mismatch(Config) ->
    {Address, Family} = endpoint(Config),
    lists:foreach(
        fun({Host, Realm}) ->
            {ok, L} = gen_tcp:listen(0, [Family, binary, {ip, Address}, {active, false}]),
            {ok, {_, Port}} = inet:sockname(L),
            setup(Config, [outbound_peer(Address, Port)]),
            try
                ok = opendsc:start(),
                {ok, S} = gen_tcp:accept(L, 2000),
                try
                    {ok, #diameter_packet{header = H}} = opendsc_test_peer:recv(S, 2000),
                    ok = send_cea(S, H, Host, Realm, Address),
                    ?assertEqual({error, closed}, gen_tcp:recv(S, 0, 2000)),
                    Rejected = wait_event(
                        <<"diameter.peer.admission_rejected">>,
                        erlang:monotonic_time(millisecond) + 1000
                    ),
                    ?assertEqual(
                        <<"identity_mismatch">>,
                        opendsc_log_test_helpers:field(Rejected, <<"reason">>)
                    ),
                    Retry = wait_event(
                        <<"diameter.peer.reconnect_scheduled">>,
                        erlang:monotonic_time(millisecond) + 1000
                    ),
                    ?assertEqual(<<"tc">>, opendsc_log_test_helpers:field(Retry, <<"timer_kind">>)),
                    {ok, Again} = gen_tcp:accept(L, 2500),
                    gen_tcp:close(Again)
                after
                    gen_tcp:close(S)
                end
            after
                opendsc:stop(),
                gen_tcp:close(L)
            end
        end,
        [
            {<<"wrong.example.net">>, <<"example.net">>},
            {<<"out.example.net">>, <<"wrong.net">>}
        ]
    ).

outbound_capx_timeout(Config) ->
    {Address, Family} = endpoint(Config),
    {ok, L} = gen_tcp:listen(0, [Family, binary, {ip, Address}, {active, false}]),
    {ok, {_, Port}} = inet:sockname(L),
    setup(Config, [outbound_peer(Address, Port)]),
    Parent = self(),
    Ref = make_ref(),
    {Acceptor, Monitor} = spawn_monitor(fun() ->
        {ok, Socket} = gen_tcp:accept(L, 5000),
        AcceptedAt = erlang:monotonic_time(millisecond),
        ok = gen_tcp:controlling_process(Socket, Parent),
        Parent ! {Ref, Socket, AcceptedAt}
    end),
    try
        ok = opendsc:start(),
        {S, Start} =
            receive
                {Ref, Socket, AcceptedAt} ->
                    {Socket, AcceptedAt};
                {'DOWN', Monitor, process, Acceptor, Reason} ->
                    ct:fail({accept_failed, Reason})
            after 5000 ->
                ct:fail(accept_timeout)
            end,
        try
            {ok, _} = opendsc_test_peer:recv(S, 2000),
            ?assertEqual({error, closed}, gen_tcp:recv(S, 0, 2500)),
            ?assert(erlang:monotonic_time(millisecond) - Start >= 900),
            Timeout = wait_event(
                <<"diameter.peer.capx_timeout">>,
                erlang:monotonic_time(millisecond) + 1000
            ),
            assert_capx_context(Timeout, <<"outbound">>, Address),
            ?assertEqual(
                <<"out.example.net">>, opendsc_log_test_helpers:field(Timeout, <<"peer_id">>)
            ),
            ?assertEqual(
                <<"configuration">>, opendsc_log_test_helpers:field(Timeout, <<"identity_source">>)
            )
        after
            gen_tcp:close(S)
        end
    after
        opendsc:stop(),
        gen_tcp:close(L),
        erlang:demonitor(Monitor, [flush])
    end.

remote_disconnect(Config) ->
    lists:foreach(
        fun(Cause) ->
            setup(Config, [peer(<<"in.example.net">>, Config)]),
            ok = opendsc:start(),
            Port = persistent_term:get({?MODULE, primary_port}),
            S = connect(Port, <<"in.example.net">>),
            try
                ok = gen_tcp:send(
                    S,
                    opendsc_test_peer:packet(
                        [
                            'DPR',
                            {'Origin-Host', <<"in.example.net">>},
                            {'Origin-Realm', <<"example.net">>},
                            {'Disconnect-Cause', Cause}
                        ]
                    )
                ),
                {ok, #diameter_packet{msg = DPA}} = opendsc_test_peer:recv(S, 2000),
                ?assertEqual(2001, diameter_gen_base_rfc6733:'#get-'('Result-Code', DPA)),
                ?assertEqual({error, closed}, gen_tcp:recv(S, 0, 6000)),
                Received = wait_event(
                    <<"diameter.peer.dpr_received">>,
                    erlang:monotonic_time(millisecond) + 1000
                ),
                ?assertEqual(
                    Cause, opendsc_log_test_helpers:field(Received, <<"disconnect_cause">>)
                ),
                Logs = collect_logs([]),
                ?assertEqual([], [
                    L
                 || #{<<"event">> := <<"diameter.peer.dpa_timeout">>} = L <- Logs
                ])
            after
                gen_tcp:close(S),
                opendsc:stop()
            end
        end,
        [0, 1, 2]
    ).

responding_stop(Config) ->
    setup(Config, [peer(<<"in.example.net">>, Config)]),
    ok = opendsc_config_test_support:set_global(dpa_timeout_ms, 6000),
    ok = opendsc:start(),
    Port = persistent_term:get({?MODULE, primary_port}),
    S = connect(Port, <<"in.example.net">>),
    Parent = self(),
    Start = erlang:monotonic_time(millisecond),
    spawn(fun() -> Parent ! {stopped, opendsc:stop()} end),
    try
        {ok, #diameter_packet{header = H}} = opendsc_test_peer:recv(S, 2000),
        ok = gen_tcp:send(
            S,
            opendsc_test_peer:answer(
                H,
                'DPA',
                [
                    {'Result-Code', 2001},
                    {'Origin-Host', <<"in.example.net">>},
                    {'Origin-Realm', <<"example.net">>}
                ]
            )
        ),
        receive
            {stopped, R} -> ?assertEqual(ok, R)
        after 2000 -> ct:fail(responding_stop_timeout)
        end,
        ?assert(erlang:monotonic_time(millisecond) - Start < 2000),
        Logs = collect_logs([]),
        ?assertEqual([], [L || #{<<"event">> := <<"diameter.peer.dpa_timeout">>} = L <- Logs])
    after
        gen_tcp:close(S),
        opendsc:stop()
    end.

healthy_watchdog(Config) ->
    setup(Config, [peer(<<"in.example.net">>, Config)]),
    ok = opendsc:start(),
    Port = persistent_term:get({?MODULE, primary_port}),
    S = connect(Port, <<"in.example.net">>),
    try
        lists:foreach(
            fun(_) ->
                {ok, #diameter_packet{header = H}} = opendsc_test_peer:recv(S, 9000),
                ?assertEqual(280, H#diameter_header.cmd_code),
                ok = gen_tcp:send(
                    S,
                    opendsc_test_peer:answer(
                        H,
                        'DWA',
                        [
                            {'Result-Code', 2001},
                            {'Origin-Host', <<"in.example.net">>},
                            {'Origin-Realm', <<"example.net">>}
                        ]
                    )
                )
            end,
            [1, 2]
        ),
        Logs = collect_logs([]),
        ?assertEqual([], [
            L
         || #{<<"event">> := Event} = L <- Logs,
            Event =:= <<"diameter.peer.down">> orelse
                Event =:= <<"diameter.peer.reconnect_scheduled">>
        ])
    after
        gen_tcp:close(S),
        opendsc:stop()
    end.

configuration_snapshot(Config) ->
    %% F10: one invalid entry rejects the whole document; nothing is skipped
    %% and no value from the rejected entry reaches a diagnostic.
    Invalid = (peer(<<"invalid.example.net">>, Config))#{
        <<"secret">> => <<"synthetic-invalid-secret">>
    },
    setup(Config, [Invalid, peer(<<"in.example.net">>, Config)]),
    _ = collect_logs([]),
    ?assertMatch({error, _}, opendsc:start()),
    ?assertEqual(undefined, whereis(opendsc_service)),
    Rejected = collect_logs([]),
    ?assertEqual([], [
        L
     || #{<<"event">> := E} = L <- Rejected,
        E =:= <<"config.peers_loaded">> orelse E =:= <<"diameter.peer.up">>
    ]),
    ?assertEqual(
        nomatch,
        binary:match(iolist_to_binary(json:encode(Rejected)), <<"synthetic-invalid-secret">>)
    ),
    %% The started snapshot is not reread from a later primary rewrite.
    setup(Config, [peer(<<"in.example.net">>, Config)]),
    ok = opendsc:start(),
    Port = persistent_term:get({?MODULE, primary_port}),
    {ok, File} = application:get_env(opendsc, diameter_file),
    try
        {ok, #{version := Version}} = opendsc_config:snapshot(),
        _ = collect_logs([]),
        ok = file:write_file(File, <<"{\"schema_version\":2,\"peers\":[]}">>),
        S = connect(Port, <<"in.example.net">>),
        gen_tcp:close(S),
        ?assertMatch({ok, #{version := Version}}, opendsc_config:snapshot()),
        Later = collect_logs([]),
        ?assertEqual([], [
            L
         || #{<<"event">> := E} = L <- Later,
            E =:= <<"config.peers_loaded">> orelse
                E =:= <<"config.peer_invalid">>
        ])
    after
        opendsc:stop()
    end.

peer(Host) ->
    #{
        <<"id">> => Host,
        <<"diameter_host">> => Host,
        <<"diameter_realm">> => <<"example.net">>,
        <<"direction">> => <<"inbound">>,
        <<"address">> => <<"127.0.0.1">>,
        <<"local_address">> => <<"127.0.0.1">>
    }.
peer(Host, Config) ->
    {Address, _} = endpoint(Config),
    (peer(Host))#{
        <<"address">> => list_to_binary(inet:ntoa(Address)),
        <<"local_address">> => list_to_binary(inet:ntoa(Address))
    }.
endpoint(Config) ->
    case proplists:get_value(ip_family, Config, inet) of
        inet -> {{127, 0, 0, 1}, inet};
        inet6 -> {{0, 0, 0, 0, 0, 0, 0, 1}, inet6}
    end.
client_socket(Port) ->
    Address = persistent_term:get({?MODULE, client_address}),
    Family =
        case tuple_size(Address) of
            4 -> inet;
            8 -> inet6
        end,
    gen_tcp:connect(Address, Port, [Family, binary, {active, false}], 1000).
connect(Port, Host) ->
    connect(Port, Host, [16#FFFFFFFF]).

connect(Port, Host, Applications) ->
    {Socket, _CEA} = connect_with_cea(Port, Host, Applications),
    Socket.

connect_with_cea(Port, Host, Applications) ->
    {ok, S} = client_socket(peer_port(Host, Port)),
    {ok, {Address, _}} = inet:sockname(S),
    ok = gen_tcp:send(
        S,
        opendsc_test_peer:packet(
            [
                'CER',
                {'Origin-Host', Host},
                {'Origin-Realm', <<"example.net">>},
                {'Host-IP-Address', [Address]},
                {'Vendor-Id', 10415},
                {'Product-Name', <<"test">>},
                {'Auth-Application-Id', Applications}
            ]
        )
    ),
    {ok, #diameter_packet{msg = CEA}} = opendsc_test_peer:recv(S, 2000),
    ?assertEqual(2001, diameter_gen_base_rfc6733:'#get-'('Result-Code', CEA)),
    {S, CEA}.
capabilities_timeout(Config) ->
    setup(Config, []),
    ok = opendsc:start(),
    Port = persistent_term:get({?MODULE, primary_port}),
    {ok, S} = client_socket(Port),
    Start = erlang:monotonic_time(millisecond),
    try
        ?assertEqual({error, closed}, gen_tcp:recv(S, 0, 2500)),
        Elapsed = erlang:monotonic_time(millisecond) - Start,
        ?assert(Elapsed >= 900 andalso Elapsed < 2000),
        Logs = collect_logs([]),
        [Timeout] = [L || #{<<"event">> := <<"diameter.peer.capx_timeout">>} = L <- Logs],
        {Address, _} = endpoint(Config),
        assert_capx_context(Timeout, <<"inbound">>, Address),
        ?assertEqual(null, opendsc_log_test_helpers:field(Timeout, <<"peer_id">>)),
        ?assertEqual(null, opendsc_log_test_helpers:field(Timeout, <<"peer_origin_host">>))
    after
        gen_tcp:close(S),
        opendsc:stop()
    end.
assert_capx_context(Timeout, Direction, Address) ->
    assert_capx_context(Timeout, Direction, Address, Address).
assert_capx_context(Timeout, Direction, Local, Remote) ->
    ?assertEqual(Direction, opendsc_log_test_helpers:field(Timeout, <<"direction">>)),
    ?assertEqual(1000, opendsc_log_test_helpers:field(Timeout, <<"deadline_ms">>)),
    ?assertEqual(<<"warning">>, maps:get(<<"level">>, Timeout)),
    ?assertEqual(
        <<"opendsc.example.net">>, opendsc_log_test_helpers:field(Timeout, <<"origin_host">>)
    ),
    ?assertEqual(<<"example.net">>, opendsc_log_test_helpers:field(Timeout, <<"origin_realm">>)),
    ?assertEqual(
        list_to_binary(inet:ntoa(Local)),
        opendsc_log_test_helpers:field(Timeout, <<"local_address">>)
    ),
    ?assertEqual(
        list_to_binary(inet:ntoa(Remote)),
        opendsc_log_test_helpers:field(Timeout, <<"remote_address">>)
    ),
    ?assert(is_integer(opendsc_log_test_helpers:field(Timeout, <<"local_port">>))),
    ?assert(is_integer(opendsc_log_test_helpers:field(Timeout, <<"remote_port">>))).
watchdog_failure(Config) ->
    setup(Config, [peer(<<"in.example.net">>, Config)]),
    ok = opendsc:start(),
    Port = persistent_term:get({?MODULE, primary_port}),
    S = connect(Port, <<"in.example.net">>),
    try
        Up = wait_event(<<"diameter.peer.up">>, erlang:monotonic_time(millisecond) + 1000),
        silent_watchdog(
            S, opendsc_log_test_helpers:timestamp_us(Up) div 1000, <<"in.example.net">>
        ),
        Logs = collect_logs([]),
        assert_silent_down(Logs, <<"in.example.net">>),
        ?assertEqual([], [
            L
         || #{<<"event">> := <<"diameter.peer.reconnect_scheduled">>} = L <- Logs
        ])
    after
        gen_tcp:close(S),
        opendsc:stop()
    end.
outbound_watchdog_failure(Config) ->
    outbound_established(Config, fun(S, L) ->
        silent_watchdog(S, erlang:system_time(millisecond), <<"out.example.net">>),
        ClosedAt = erlang:monotonic_time(millisecond),
        Retry = wait_event(
            <<"diameter.peer.reconnect_scheduled">>,
            erlang:monotonic_time(millisecond) + 1000
        ),
        ?assertEqual(<<"tw">>, opendsc_log_test_helpers:field(Retry, <<"timer_kind">>)),
        ?assertEqual(4000, opendsc_log_test_helpers:field(Retry, <<"delay_min_ms">>)),
        ?assertEqual(8000, opendsc_log_test_helpers:field(Retry, <<"delay_max_ms">>)),
        assert_silent_down(collect_logs([]), <<"out.example.net">>),
        {ok, Again} = gen_tcp:accept(L, 10000),
        ?assert(erlang:monotonic_time(millisecond) - ClosedAt >= 3800),
        ?assert(erlang:monotonic_time(millisecond) - ClosedAt < 9000),
        try
            {Address, _} = endpoint(Config),
            {ok, #diameter_packet{header = H}} = opendsc_test_peer:recv(Again, 1000),
            ok = send_cea(Again, H, <<"out.example.net">>, <<"example.net">>, Address),
            Reopen = watchdog_log(<<"reopen">>),
            ?assertEqual(<<"down">>, opendsc_log_test_helpers:field(Reopen, <<"previous_state">>)),
            ?assertEqual(2, opendsc_log_test_helpers:field(Reopen, <<"attempt">>)),
            lists:foreach(
                fun(_) ->
                    answer_watchdog(Again),
                    Logs = collect_logs([]),
                    ?assertEqual([], [E || #{<<"event">> := <<"diameter.peer.up">>} = E <- Logs])
                end,
                [1, 2]
            ),
            answer_watchdog(Again),
            Up = wait_event(<<"diameter.peer.up">>, erlang:monotonic_time(millisecond) + 1000),
            ?assertEqual(<<"reopen">>, opendsc_log_test_helpers:field(Up, <<"previous_state">>))
        after
            gen_tcp:close(Again)
        end
    end).
silent_watchdog(S, Start, PeerId) ->
    {ok, #diameter_packet{header = H}} = opendsc_test_peer:recv(S, 10000),
    ?assertEqual(280, H#diameter_header.cmd_code),
    ?assertEqual(true, H#diameter_header.is_request),
    DwrAt = erlang:system_time(millisecond),
    watchdog_interval(DwrAt - Start),
    Suspect = watchdog_log(<<"suspect">>),
    ?assertEqual(<<"okay">>, opendsc_log_test_helpers:field(Suspect, <<"previous_state">>)),
    SuspectAt = opendsc_log_test_helpers:timestamp_us(Suspect) div 1000,
    watchdog_interval(SuspectAt - DwrAt),
    Down = watchdog_log(<<"down">>),
    ?assertEqual(<<"suspect">>, opendsc_log_test_helpers:field(Down, <<"previous_state">>)),
    DownAt = opendsc_log_test_helpers:timestamp_us(Down) div 1000,
    watchdog_interval(DownAt - SuspectAt),
    ?assertEqual({error, closed}, gen_tcp:recv(S, 0, 1000)),
    ClosedAt = erlang:system_time(millisecond),
    ?assert(ClosedAt - DownAt >= -200 andalso ClosedAt - DownAt < 1000),
    lists:foreach(
        fun(E) ->
            ?assertEqual(PeerId, opendsc_log_test_helpers:field(E, <<"peer_id">>)),
            ?assertNotEqual(null, opendsc_log_test_helpers:field(E, <<"local_address">>)),
            ?assertNotEqual(null, opendsc_log_test_helpers:field(E, <<"remote_address">>))
        end,
        [Suspect, Down]
    ).
watchdog_log(State) ->
    watchdog_log(State, erlang:monotonic_time(millisecond) + 10000).
watchdog_log(State, Deadline) ->
    Log = wait_event(<<"diameter.peer.watchdog">>, Deadline),
    case opendsc_log_test_helpers:field(Log, <<"new_state">>) of
        State -> Log;
        _ -> watchdog_log(State, Deadline)
    end.
watchdog_interval(Elapsed) -> ?assert(Elapsed >= 3800 andalso Elapsed < 9000).
assert_silent_down(Logs, PeerId) ->
    [Down] = [E || #{<<"event">> := <<"diameter.peer.down">>} = E <- Logs],
    ?assertEqual(PeerId, opendsc_log_test_helpers:field(Down, <<"peer_id">>)),
    ?assertEqual(<<"suspect">>, opendsc_log_test_helpers:field(Down, <<"previous_state">>)),
    ?assertEqual(<<"down">>, opendsc_log_test_helpers:field(Down, <<"new_state">>)),
    ?assert(opendsc_log_test_helpers:field(Down, <<"uptime_ms">>) >= 11400).
collect_logs(Acc) ->
    receive
        {json_log, Bin} -> collect_logs([json:decode(Bin) | Acc])
    after 100 -> lists:reverse(Acc)
    end.
management_peer_views(Config) ->
    AdminToken =
        base64:encode(crypto:strong_rand_bytes(32), #{mode => urlsafe, padding => false}),
    AdminDigest = binary:encode_hex(crypto:hash(sha256, AdminToken), lowercase),
    Admin = #{
        <<"user_id">> => <<"peer-admin">>,
        <<"role">> => <<"administrator">>,
        <<"enabled">> => true,
        <<"tokens">> => [
            #{
                <<"token_id">> => <<"seed">>,
                <<"token_digest">> => AdminDigest,
                <<"created_at">> => 1
            }
        ]
    },
    setup(Config, [peer(<<"in.example.net">>, Config)], #{<<"management_users">> => [Admin]}),
    ?assertEqual({error, not_started}, opendsc:peers()),
    ok = opendsc:start(),
    {ok, Audit} = opendsc_audit:start_link(#{
        write => fun(_, _, _) -> ok end,
        recover => fun(_) -> {ok, []} end,
        sequence => opendsc_audit:sequence_test()
    }),
    unlink(Audit),
    Port = persistent_term:get({?MODULE, primary_port}),
    try
        {ok, #{
            version := Version,
            items := [
                #{
                    configured := Configured,
                    administrative_state := enabled,
                    state := disconnected
                } = Disconnected
            ]
        }} = opendsc:peers(),
        ?assertNot(maps:is_key(negotiated_applications, Disconnected)),
        ?assertEqual(<<"in.example.net">>, maps:get(id, Configured)),
        Socket = connect(
            Port,
            <<"in.example.net">>,
            [16#FFFFFFFF, 16777216, 16777217, 16777251, 16777252, 999999]
        ),
        try
            await_peer_view(connected),
            {ok, #{items := [Connected]}} = opendsc:peers(),
            ?assertEqual(
                #{
                    local => [<<"relay">>],
                    remote => [
                        999999,
                        <<"cx">>,
                        <<"sh">>,
                        <<"s6a">>,
                        <<"s13">>,
                        <<"relay">>
                    ],
                    common => [
                        999999,
                        <<"cx">>,
                        <<"sh">>,
                        <<"s6a">>,
                        <<"s13">>,
                        <<"relay">>
                    ]
                },
                maps:get(negotiated_applications, Connected)
            ),
            {ok, #{version := DisabledVersion}} = opendsc_config:command(
                AdminToken,
                {update, Version, {set_peer_enabled, <<"in.example.net">>, false}}
            ),
            await_peer_administrative_state(disabled),
            assert_peer_enabled_in_export(DisabledVersion, false),
            {ok, #diameter_packet{header = DprHeader, msg = Dpr}} =
                opendsc_test_peer:recv(Socket, 2000),
            ?assertEqual(2, diameter_gen_base_rfc6733:'#get-'('Disconnect-Cause', Dpr)),
            ok = gen_tcp:send(
                Socket,
                opendsc_test_peer:answer(DprHeader, 'DPA', [
                    {'Result-Code', 2001},
                    {'Origin-Host', <<"in.example.net">>},
                    {'Origin-Realm', <<"example.net">>}
                ])
            ),
            ?assertEqual({error, closed}, gen_tcp:recv(Socket, 0, 1000)),
            {ok, #{version := EnabledVersion}} = opendsc_config:command(
                AdminToken,
                {update, DisabledVersion, {set_peer_enabled, <<"in.example.net">>, true}}
            ),
            await_peer_administrative_state(enabled),
            assert_peer_enabled_in_export(EnabledVersion, true),
            ReconnectedSocket = connect(Port, <<"in.example.net">>),
            try
                await_peer_view(connected)
            after
                gen_tcp:close(ReconnectedSocket)
            end,
            Service = whereis(opendsc_service),
            Parent = self(),
            Permit = make_ref(),
            Gate = fun
                (armed, {in, {'$gen_call', {Caller, _}, peer_connections}}, _) ->
                    Parent ! {peer_query_ready, self(), Caller},
                    receive
                        {continue_peer_query, Permit} -> done
                    after 5000 -> done
                    end;
                (State, _, _) ->
                    State
            end,
            ok = sys:install(Service, {Gate, armed}),
            {Query, Monitor} = spawn_monitor(fun() ->
                Parent ! {peer_query, self(), opendsc:peers()}
            end),
            try
                receive
                    {peer_query_ready, Service, Query} -> ok
                after 2000 -> ct:fail(peer_query_not_observed)
                end,
                ?assertMatch(
                    {ok, #{version := V}} when V =:= EnabledVersion + 1,
                    opendsc_config:command(
                        AdminToken,
                        {update, EnabledVersion,
                            {replace, #{
                                <<"routes">> => [
                                    #{
                                        <<"realm">> => <<"example.net">>,
                                        <<"peer_id">> => <<"in.example.net">>
                                    }
                                ]
                            }}}
                    )
                ),
                Service ! {continue_peer_query, Permit},
                receive
                    {peer_query, Query, Result} ->
                        ?assertEqual({error, configuration_changed}, Result)
                after 5000 -> ct:fail(peer_query_did_not_return)
                end,
                receive
                    {'DOWN', Monitor, process, Query, normal} -> ok
                after 1000 -> ct:fail(peer_query_did_not_stop)
                end
            after
                Service ! {continue_peer_query, Permit},
                ok = sys:remove(Service, Gate),
                demonitor(Monitor, [flush]),
                exit(Query, kill)
            end,
            {ok, #{version := NewVersion}} = opendsc:peers(),
            ?assertEqual(EnabledVersion + 1, NewVersion),
            {ok, #{version := RollbackVersion, persisted := true}} =
                opendsc_config:command(
                    AdminToken, {rollback, NewVersion, DisabledVersion}
                ),
            await_peer_administrative_state(disabled),
            assert_peer_enabled_in_export(RollbackVersion, false),
            {ok, #{version := RollbackVersion}} = opendsc:peers()
        after
            gen_tcp:close(Socket)
        end,
        await_peer_view(disconnected),
        Sup = whereis(opendsc_sup),
        ok = sys:suspend(Sup),
        try
            RegistryPid = whereis(opendsc_registry),
            RegistryMonitor = monitor(process, RegistryPid),
            exit(RegistryPid, kill),
            receive
                {'DOWN', RegistryMonitor, process, RegistryPid, killed} -> ok
            after 1000 -> ct:fail(registry_did_not_stop)
            end,
            ?assertEqual({error, unavailable}, opendsc:peers())
        after
            ok = sys:resume(Sup)
        end,
        await_peer_view(disconnected),
        ok = diameter:stop_service(opendsc),
        ?assertEqual({error, unavailable}, opendsc:peers())
    after
        opendsc:stop(),
        ok = gen_server:stop(Audit)
    end.

await_peer_view(State) ->
    await_peer_view(State, erlang:monotonic_time(millisecond) + 5000).

await_peer_view(State, Deadline) ->
    case opendsc:peers() of
        {ok, #{items := [#{state := State}]}} ->
            ok;
        Other ->
            case Deadline > erlang:monotonic_time(millisecond) of
                true ->
                    timer:sleep(10),
                    await_peer_view(State, Deadline);
                false ->
                    ct:fail({peer_view_not_observed, State, Other})
            end
    end.
disabled_outbound_peer(Config) ->
    {Address, Family} = endpoint(Config),
    {ok, Listener} = gen_tcp:listen(0, [Family, {ip, Address}, {active, false}]),
    {ok, {_, Port}} = inet:sockname(Listener),
    Peer = (outbound_peer(Address, Port))#{<<"enabled">> => false},
    try
        setup(Config, [Peer]),
        ok = opendsc:start(),
        ?assertEqual({error, timeout}, gen_tcp:accept(Listener, 1000)),
        {ok, #{items := Items}} = opendsc:peers(),
        ?assertMatch(
            [#{administrative_state := disabled, state := disconnected}],
            [
                Item
             || #{configured := #{id := <<"out.example.net">>}} = Item <- Items
            ]
        )
    after
        gen_tcp:close(Listener)
    end.

await_peer_administrative_state(State) ->
    await_peer_administrative_state(State, erlang:monotonic_time(millisecond) + 5000).

await_peer_administrative_state(State, Deadline) ->
    case opendsc:peers() of
        {ok, #{items := [#{administrative_state := State}]}} ->
            ok;
        Other ->
            case Deadline > erlang:monotonic_time(millisecond) of
                true ->
                    timer:sleep(10),
                    await_peer_administrative_state(State, Deadline);
                false ->
                    ct:fail({peer_administrative_state_not_observed, State, Other})
            end
    end.
assert_peer_enabled_in_export(Version, Enabled) ->
    {ok, Export} = opendsc_config:export(Version),
    Document = json:decode(Export),
    [Peer] = maps:get(<<"peers">>, Document),
    ?assertEqual(Enabled, maps:get(<<"enabled">>, Peer)).

configured_inbound(Config) ->
    Peer = #{
        <<"id">> => <<"in">>,
        <<"diameter_host">> => <<"in.example.net">>,
        <<"diameter_realm">> => <<"example.net">>,
        <<"direction">> => <<"inbound">>,
        <<"address">> => maps:get(<<"address">>, peer(<<"in.example.net">>, Config)),
        <<"local_address">> => maps:get(<<"local_address">>, peer(<<"in.example.net">>, Config))
    },
    setup(Config, [Peer]),
    ?assertEqual(ok, opendsc:start()),
    Port = persistent_term:get({?MODULE, primary_port}),
    try
        {Address, _} = endpoint(Config),
        {ok, S} = client_socket(Port),
        try
            ok = gen_tcp:send(
                S,
                opendsc_test_peer:packet(
                    [
                        'CER',
                        {'Origin-Host', <<"in.example.net">>},
                        {'Origin-Realm', <<"example.net">>},
                        {'Host-IP-Address', [Address]},
                        {'Vendor-Id', 10415},
                        {'Product-Name', <<"test">>},
                        {'Auth-Application-Id', [16#FFFFFFFF]}
                    ]
                )
            ),
            {ok, #diameter_packet{msg = CEA}} = opendsc_test_peer:recv(S, 2000),
            ?assertEqual(2001, diameter_gen_base_rfc6733:'#get-'('Result-Code', CEA)),
            ?assertEqual([], diameter_gen_base_rfc6733:'#get-'('Firmware-Revision', CEA)),
            ?assertEqual([], diameter_gen_base_rfc6733:'#get-'('Origin-State-Id', CEA))
        after
            gen_tcp:close(S)
        end
    after
        opendsc:stop()
    end.

setup(Config, Peers) ->
    setup(Config, Peers, #{}).

setup(Config, Peers, ExtraDocument) ->
    _ = application:load(opendsc),
    StateDir = state_dir(),
    File = filename:join(filename:dirname(StateDir), "diameter.json"),
    CaptureDir = filename:join(filename:dirname(StateDir), "capture"),
    ok = file:make_dir(CaptureDir),
    ok = file:change_mode(CaptureDir, 8#700),
    {Address, Family} = endpoint(Config),
    AddressText = list_to_binary(inet:ntoa(Address)),
    Port = free_port(Address, Family),
    %% F10 opens one dedicated listener per inbound peer.
    %% The first inbound peer keeps the primary endpoint; every further inbound peer gets its own
    %% endpoint, resolved by connect/2 through peer_port/2. A case without an
    %% inbound peer gets a synthetic one so the primary endpoint still accepts
    %% connections for unknown-peer and timeout assertions.
    Configured =
        case [P || #{<<"direction">> := <<"inbound">>} = P <- Peers] of
            [] -> Peers ++ [placeholder_peer(Config)];
            _ -> Peers
        end,
    {Assigned, Listeners, Ports} = lists:foldl(
        fun
            (#{<<"direction">> := <<"inbound">>} = P, {Ps, Ls, Map}) ->
                Host = maps:get(<<"diameter_host">>, P, undefined),
                case maps:size(Map) of
                    0 ->
                        {[P#{<<"local_port">> => Port} | Ps], Ls, Map#{Host => Port}};
                    N ->
                        Id = <<"peer-", (integer_to_binary(N))/binary>>,
                        Extra = free_port(Address, Family),
                        {
                            [P#{<<"local_port">> => Extra} | Ps],
                            [#{id => Id, addresses => [AddressText], port => Extra} | Ls],
                            Map#{Host => Extra}
                        }
                end;
            (#{<<"direction">> := <<"outbound">>} = P, {Ps, Ls, Map}) ->
                {[P#{<<"local_port">> => 0} | Ps], Ls, Map};
            (P, {Ps, Ls, Map}) ->
                {[P | Ps], Ls, Map}
        end,
        {[], [], #{}},
        Configured
    ),
    persistent_term:put({?MODULE, peer_ports}, Ports),
    persistent_term:put({?MODULE, client_address}, Address),
    persistent_term:put({?MODULE, primary_port}, Port),
    Document = maps:merge(
        #{<<"schema_version">> => 1, <<"peers">> => lists:reverse(Assigned)},
        ExtraDocument
    ),
    ok = file:write_file(File, json:encode(Document)),
    ok = file:change_mode(File, 8#600),
    opendsc_config_test_support:install_environment([
        {origin_host, <<"opendsc.example.net">>},
        {origin_realm, <<"example.net">>},
        {tcp_listeners, lists:reverse(Listeners)},
        {diameter_file, File},
        {config_state_dir, StateDir},
        {capture_directory, CaptureDir},
        {capture_storage_quota_bytes, 1048576},
        {vendor_id, 10415},
        {tw_ms, 6000},
        {tc_ms, proplists:get_value(tc_ms, Config, 1000)},
        {capx_timeout_ms, 1000},
        {dpa_timeout_ms, 200}
    ]).

%% The synthetic peer's remote address is a documentation address, so no
%% loopback connection is ever attributed to it.
placeholder_peer(Config) ->
    Remote =
        case endpoint(Config) of
            {_, inet} -> <<"192.0.2.1">>;
            {_, inet6} -> <<"2001:db8::1">>
        end,
    (peer(<<"placeholder.example.net">>, Config))#{<<"address">> => Remote}.

free_port(Address, Family) ->
    {ok, L} = gen_tcp:listen(0, [Family, {ip, Address}, {active, false}]),
    {ok, {_, Port}} = inet:sockname(L),
    ok = gen_tcp:close(L),
    Port.

%% Dedicated endpoint of a configured inbound peer; unknown hosts use Default.
peer_port(Host, Default) ->
    maps:get(Host, persistent_term:get({?MODULE, peer_ports}, #{}), Default).

%% F10 requires a private state directory; each case owns a fresh one.
state_dir() ->
    remove_state_dir(),
    Root =
        "/tmp/opendsc-peer-state-" ++
            binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(8))),
    ok = file:make_dir(Root),
    ok = file:change_mode(Root, 8#700),
    StateDir = filename:join(Root, "state"),
    ok = file:make_dir(StateDir),
    ok = file:change_mode(StateDir, 8#700),
    StateDir.

private_root() ->
    {ok, StateDir} = application:get_env(opendsc, config_state_dir),
    filename:dirname(StateDir).

remove_state_dir() ->
    persistent_term:erase({?MODULE, client_address}),
    persistent_term:erase({?MODULE, primary_port}),
    case application:get_env(opendsc, config_state_dir) of
        {ok, "/tmp/opendsc-peer-state-" ++ _ = StateDir} ->
            _ = file:del_dir_r(filename:dirname(StateDir)),
            ok = application:unset_env(opendsc, config_state_dir);
        _ ->
            ok
    end.

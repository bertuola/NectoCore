-module(opendsc_alarm_sup_tests).
-include_lib("eunit/include/eunit.hrl").

production_supervisor_rejects_missing_history_test() ->
    ?assertEqual(
        {error, invalid_history_configuration},
        opendsc_alarm_sup:start_link(#{alarm_history_limit => 10, routes => []}, [])
    ),
    ?assertEqual(undefined, whereis(opendsc_alarm_sup)),
    ?assertEqual(undefined, whereis(opendsc_alarm_store)).

production_supervisor_rejects_invalid_history_test() ->
    opendsc_alarm_disk_test_support:with_application(fun() ->
        Config = #{
            alarm_history_limit => 10,
            alarm_history_disk_limit => 10,
            alarm_history_path => "relative",
            alarm_history_release_root => "relative"
        },
        Reason =
            case os:type() of
                {unix, linux} -> invalid_path;
                _ -> unsupported_platform
            end,
        ?assertMatch(
            {error, #{event := <<"config.bootstrap_invalid">>, reason := Reason}},
            opendsc_alarm_sup:start_link(Config, [])
        ),
        ?assertMatch(
            {error, #{event := <<"config.bootstrap_invalid">>, reason := Reason}},
            opendsc_alarm_sup:start_link(Config#{alarm_history_path => 42}, [])
        ),
        ?assertEqual(undefined, whereis(opendsc_alarm_sup)),
        ?assertEqual(undefined, whereis(opendsc_alarm_store))
    end).

linux_supervisor_rejects_unavailable_sampler_test_() ->
    case os:type() of
        {unix, linux} -> {timeout, 15, fun supervisor_rejects_unavailable_sampler/0};
        _ -> []
    end.

supervisor_rejects_unavailable_sampler() ->
    opendsc_alarm_disk_test_support:with_lock(fun({History, _Release}) ->
        Config = #{
            alarm_history_limit => 10,
            alarm_history_disk_limit => 10,
            alarm_history_path => History
        },
        ?assertEqual(
            {error, {disk_supervision_unavailable, service_unavailable}},
            opendsc_alarm_sup:start_link(Config, [])
        ),
        ?assertEqual(undefined, whereis(opendsc_alarm_sup)),
        ?assertEqual(undefined, whereis(opendsc_alarm_store)),
        ?assertEqual(undefined, whereis(opendsc_alarm_adapter)),
        ?assertEqual(undefined, whereis(opendsc_alarm)),
        ?assertNot(filelib:is_file(History))
    end).

linux_supervisor_recovers_interrupted_creation_test_() ->
    case os:type() of
        {unix, linux} -> {timeout, 30, fun supervisor_recovers_interrupted_creation/0};
        _ -> []
    end.

supervisor_recovers_interrupted_creation() ->
    opendsc_alarm_disk_test_support:with_application(fun() ->
        Context = opendsc_alarm_disk_test_support:start_ct_service(),
        History = maps:get(history, Context),
        Release = code:root_dir(),
        try
            {ok, _} = application:ensure_all_started(sasl),
            Parent = self(),
            {Pid, Ref} = spawn_monitor(fun() ->
                Hook = fun
                    (before_directory_sync) ->
                        Parent ! {history_link_created, self()},
                        receive
                            continue -> ok
                        end;
                    (_) ->
                        ok
                end,
                opendsc_alarm_history_file:initialize_test(History, Release, Hook)
            end),
            receive
                {history_link_created, Pid} -> ok;
                {'DOWN', Ref, process, Pid, Reason} -> error({history_worker_failed, Reason})
            after 2000 ->
                error(history_link_stage_timeout)
            end,
            exit(Pid, kill),
            receive
                {'DOWN', Ref, process, Pid, killed} -> ok
            after 5000 ->
                error(history_worker_kill_timeout)
            end,
            ?assertEqual(
                {error, hardlink_path},
                opendsc_alarm_history_path:validate(History, Release)
            ),
            Config = #{
                alarm_history_limit => 10,
                alarm_history_disk_limit => 100,
                alarm_history_path => History,
                routes => []
            },
            {ok, Sup} = opendsc_alarm_sup:start_link(Config, []),
            try
                ?assertEqual(ok, opendsc_alarm_history_path:validate(History, Release)),
                ?assertNot(
                    filelib:is_file(opendsc_alarm_history_names:artifact(History, ".create"))
                )
            after
                unlink(Sup),
                exit(Sup, shutdown),
                wait_for_shutdown(Sup)
            end
        after
            opendsc_alarm_disk_test_support:stop_ct_service(Context)
        end
    end).

manager_restart_retains_acknowledgement_test() ->
    {ok, _} = application:ensure_all_started(sasl),
    Config = #{alarm_history_limit => 10, routes => []},
    Peers = [#{id => <<"peer-1">>}],
    {ok, Sup} = opendsc_alarm_sup:start_test_link(Config, Peers),
    try
        Key = {peer_down, {peer, <<"peer-1">>}},
        ok = opendsc_alarm:raise(peer_down, {peer, <<"peer-1">>}, major, #{}),
        wait_for_active(100),
        ok = opendsc_alarm:ack(Key, <<"operator">>),
        Old = whereis(opendsc_alarm),
        exit(Old, kill),
        wait_for_manager(Old, 100),
        [Alarm] = opendsc_alarm:active(),
        ?assertEqual(true, maps:get(acknowledged, Alarm)),
        ?assertEqual(<<"operator">>, maps:get(operator, Alarm)),
        ?assertEqual(2, length(opendsc_alarm:history(10))),
        ok = opendsc_alarm:clear(peer_down, {peer, <<"peer-1">>})
    after
        unlink(Sup),
        exit(Sup, shutdown),
        wait_for_shutdown(Sup)
    end.

default_handler_poll_ignores_stale_timer_messages_test() ->
    {ok, _} = application:ensure_all_started(sasl),
    {ok, Sup} = opendsc_alarm_sup:start_test_link(
        #{alarm_history_limit => 10, routes => []}, []
    ),
    try
        {adapter, Adapter, worker, _} = lists:keyfind(adapter, 1, supervisor:which_children(Sup)),
        #{default_timer := Timer} = sys:get_state(Adapter),
        ?assert(is_reference(Timer)),
        Adapter ! {timeout, make_ref(), check_default_handler},
        Adapter ! check_default_handler,
        #{default_timer := Timer} = sys:get_state(Adapter),
        NextTimer = wait_for_next_timer(Adapter, Timer, 200),
        ?assert(is_reference(NextTimer)),
        ?assertEqual(false, erlang:read_timer(Timer)),
        ?assert(is_integer(erlang:read_timer(NextTimer))),
        Adapter ! {timeout, Timer, check_default_handler},
        #{default_timer := NextTimer} = sys:get_state(Adapter)
    after
        unlink(Sup),
        exit(Sup, shutdown),
        wait_for_shutdown(Sup)
    end.

owner_restart_reconstructs_native_alarm_test() ->
    {ok, _} = application:ensure_all_started(sasl),
    {ok, Sup} = opendsc_alarm_sup:start_test_link(
        #{alarm_history_limit => 10, routes => []}, []
    ),
    try
        ok = gen_event:sync_notify(
            alarm_handler, {set_alarm, {system_memory_high_watermark, []}}
        ),
        wait_for_active(100),
        OldStore = whereis(opendsc_alarm_store),
        exit(OldStore, kill),
        wait_for_store(OldStore, 200),
        wait_for_manager_restart(200),
        wait_for_active(200),
        [#{key := {memory_high, {node, Node}}}] = opendsc_alarm:active(),
        ?assertEqual(node(), Node)
    after
        unlink(Sup),
        exit(Sup, shutdown),
        wait_for_shutdown(Sup),
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, system_memory_high_watermark}),
        ok = gen_event:sync_notify(
            alarm_handler, {clear_alarm, {opendsc_alarm, memory_high, {node, node()}}}
        )
    end.

owner_restart_rediscovers_missing_environmental_alarm_test() ->
    {ok, _} = application:ensure_all_started(sasl),
    Parent = self(),
    MemoryMode = atomics:new(1, []),
    DiskMode = atomics:new(1, []),
    Sampler = fun
        ({memory_discovery, _}, _) ->
            Parent ! memory_discovery_sampled,
            case atomics:get(MemoryMode, 1) of
                0 -> normal;
                1 -> raise
            end;
        ({disk_discovery, _}, _) ->
            Parent ! disk_discovery_sampled,
            case atomics:get(DiskMode, 1) of
                0 -> {ok, []};
                1 -> {ok, [<<"/f5-recovered">>]}
            end;
        (_, _) ->
            retain
    end,
    Config = #{
        alarm_history_limit => 10,
        routes => [],
        environment_discovery => true,
        environment_disk_discovery => true,
        environment_sampler => Sampler
    },
    {ok, Sup} = opendsc_alarm_sup:start_test_link(Config, []),
    try
        await_initial_discovery(false, false, 100),
        ?assertEqual([], opendsc_alarm:active()),
        atomics:put(MemoryMode, 1, 1),
        atomics:put(DiskMode, 1, 1),
        OldStore = whereis(opendsc_alarm_store),
        exit(OldStore, kill),
        wait_for_store(OldStore, 200),
        wait_for_recovered_environment(200),
        Active = opendsc_alarm:active(),
        ?assert(
            lists:member(
                {memory_high, {node, node()}},
                [maps:get(key, Alarm) || Alarm <- Active]
            )
        ),
        ?assert(
            lists:member(
                {disk_almost_full, {disk, <<"/f5-recovered">>}},
                [maps:get(key, Alarm) || Alarm <- Active]
            )
        )
    after
        unlink(Sup),
        exit(Sup, shutdown),
        wait_for_shutdown(Sup),
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, system_memory_high_watermark}),
        ok = gen_event:sync_notify(
            alarm_handler, {clear_alarm, {opendsc_alarm, memory_high, {node, node()}}}
        ),
        ok = gen_event:sync_notify(
            alarm_handler, {clear_alarm, {disk_almost_full, "/f5-recovered"}}
        ),
        ok = gen_event:sync_notify(
            alarm_handler,
            {clear_alarm, {opendsc_alarm, disk_almost_full, {disk, <<"/f5-recovered">>}}}
        )
    end.

await_initial_discovery(true, true, _) ->
    ok;
await_initial_discovery(Memory, Disk, Attempts) when Attempts > 0 ->
    receive
        memory_discovery_sampled ->
            await_initial_discovery(true, Disk, Attempts - 1);
        disk_discovery_sampled ->
            await_initial_discovery(Memory, true, Attempts - 1)
    after 1000 ->
        error({initial_discovery_timeout, Memory, Disk})
    end;
await_initial_discovery(Memory, Disk, 0) ->
    error({initial_discovery_timeout, Memory, Disk}).

wait_for_recovered_environment(Attempts) when Attempts > 0 ->
    Keys = [maps:get(key, Alarm) || Alarm <- opendsc_alarm:active()],
    case
        lists:member({memory_high, {node, node()}}, Keys) andalso
            lists:member({disk_almost_full, {disk, <<"/f5-recovered">>}}, Keys)
    of
        true ->
            ok;
        false ->
            timer:sleep(10),
            wait_for_recovered_environment(Attempts - 1)
    end;
wait_for_recovered_environment(0) ->
    error(environmental_rediscovery_timeout).

wait_for_store(Old, Attempts) when Attempts > 0 ->
    case whereis(opendsc_alarm_store) of
        Pid when is_pid(Pid), Pid =/= Old -> ok;
        _ ->
            timer:sleep(10),
            wait_for_store(Old, Attempts - 1)
    end;
wait_for_store(_, 0) ->
    error(store_restart_timeout).

wait_for_manager_restart(Attempts) when Attempts > 0 ->
    case whereis(opendsc_alarm) of
        Pid when is_pid(Pid) -> ok;
        _ ->
            timer:sleep(10),
            wait_for_manager_restart(Attempts - 1)
    end;
wait_for_manager_restart(0) ->
    error(manager_restart_timeout).

wait_for_active(Attempts) when Attempts > 0 ->
    case opendsc_alarm:active() of
        [_] ->
            ok;
        _ ->
            timer:sleep(10),
            wait_for_active(Attempts - 1)
    end;
wait_for_active(0) ->
    error(alarm_timeout).

wait_for_manager(Old, Attempts) when Attempts > 0 ->
    case whereis(opendsc_alarm) of
        Pid when is_pid(Pid), Pid =/= Old -> ok;
        _ ->
            timer:sleep(10),
            wait_for_manager(Old, Attempts - 1)
    end;
wait_for_manager(_, 0) ->
    error(manager_restart_timeout).

wait_for_next_timer(Adapter, Old, Attempts) when Attempts > 0 ->
    case sys:get_state(Adapter) of
        #{default_timer := Timer} when Timer =/= Old -> Timer;
        _ ->
            timer:sleep(10),
            wait_for_next_timer(Adapter, Old, Attempts - 1)
    end;
wait_for_next_timer(_, _, 0) ->
    error(default_handler_timer_timeout).

wait_for_shutdown(Pid) ->
    Ref = erlang:monitor(process, Pid),
    receive
        {'DOWN', Ref, process, Pid, _} -> ok
    after 1000 -> error(supervisor_shutdown_timeout)
    end.

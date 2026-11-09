-module(opendsc_alarm_disk_discovery_tests).
-include_lib("eunit/include/eunit.hrl").

reconciliation_reconstructs_separate_high_mounts_test() ->
    Sampler = fun({disk_discovery, _}, _) -> {ok, [<<"/f5-a">>, <<"/f5-b">>]} end,
    with_owner(Sampler, fun(Store) ->
        ok = gen_server:call(Store, reconcile_markers),
        await_active(Store, 2),
        Keys = lists:sort([Key || #{key := Key} <- opendsc_alarm_store:active()]),
        ?assertEqual(
            [
                {disk_almost_full, {disk, <<"/f5-a">>}},
                {disk_almost_full, {disk, <<"/f5-b">>}}
            ],
            Keys
        )
    end).

failed_discovery_retries_without_raising_test() ->
    Parent = self(),
    Counter = atomics:new(1, []),
    Sampler = fun({disk_discovery, _}, _) ->
        Attempt = atomics:add_get(Counter, 1, 1),
        Parent ! {attempt, Attempt},
        case Attempt of
            1 -> {error, command_timeout};
            _ -> {ok, [<<"/f5-a">>]}
        end
    end,
    with_owner(Sampler, fun(Store) ->
        ok = gen_server:call(Store, reconcile_markers),
        receive
            {attempt, 1} -> ok
        after 3000 -> error(no_sample)
        end,
        ?assertEqual([], opendsc_alarm_store:active()),
        receive
            {attempt, 2} -> ok
        after 3000 -> error(no_retry)
        end,
        await_active(Store, 1)
    end).

native_clear_invalidates_whole_disk_snapshot_test() ->
    Parent = self(),
    Counter = atomics:new(1, []),
    Sampler = fun({disk_discovery, _}, _) ->
        Attempt = atomics:add_get(Counter, 1, 1),
        Parent ! {attempt, Attempt, self()},
        case Attempt of
            1 ->
                receive
                    release -> {ok, [<<"/f5-a">>]}
                end;
            _ ->
                {ok, []}
        end
    end,
    with_owner(Sampler, fun(Store) ->
        ok = gen_server:call(Store, reconcile_markers),
        Worker =
            receive
                {attempt, 1, Pid} -> Pid
            after 3000 -> error(no_sample)
            end,
        #{environment := Environment} = sys:get_state(Store),
        #{generation := Generation} = maps:get({disk_discovery, {node, node()}}, Environment),
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, {disk_almost_full, "/f5-a"}}),
        await_worker_stopped(Worker, 100),
        gen_server:cast(Store, {
            environment_sample, whereis(alarm_handler), Worker, Generation, {ok, [<<"/f5-a">>]}
        }),
        receive
            {attempt, 2, _} -> ok
        after 3000 -> error(no_retry)
        end,
        await_discovery_done(Store, 100),
        ?assertEqual([], opendsc_alarm_store:active())
    end).

event_manager_restart_discards_old_disk_snapshot_test() ->
    Parent = self(),
    Counter = atomics:new(1, []),
    Sampler = fun({disk_discovery, _}, _) ->
        Attempt = atomics:add_get(Counter, 1, 1),
        Parent ! {attempt, Attempt, self()},
        case Attempt of
            1 ->
                receive
                    release -> {ok, [<<"/f5-a">>]}
                end;
            _ ->
                {ok, []}
        end
    end,
    with_owner(Sampler, fun(Store) ->
        ok = gen_server:call(Store, reconcile_markers),
        Worker =
            receive
                {attempt, 1, Pid} -> Pid
            after 3000 -> error(no_sample)
            end,
        Old = whereis(alarm_handler),
        exit(Old, kill),
        New = await_manager(Old, 100),
        ok = gen_event:add_handler(New, opendsc_alarm_handler, {mirror, Store}),
        Worker ! release,
        receive
            {attempt, 2, _} -> ok
        after 3000 -> error(no_retry)
        end,
        await_discovery_done(Store, 100),
        ?assertEqual([], opendsc_alarm_store:active())
    end).

pinned_linux_native_dedup_reconstruction_test_() ->
    case os:type() of
        {unix, linux} -> {timeout, 20, fun pinned_linux_native_dedup_reconstruction/0};
        _ -> []
    end.

pinned_linux_native_dedup_reconstruction() ->
    {ok, _} = application:ensure_all_started(sasl),
    {ok, Started} = application:ensure_all_started(os_mon),
    Original = disksup:get_almost_full_threshold(),
    try
        ok = disksup:set_almost_full_threshold(0.01),
        whereis(disksup) ! timeout,
        Data = disksup:get_disk_data(),
        [{Mount, _, _} | _] = [Entry || Entry = {_, _, Capacity} <- Data, Capacity >= 1],
        true = is_list(Mount),
        NativeId = {disk_almost_full, Mount},
        ?assert(lists:keymember(NativeId, 1, alarm_handler:get_alarms())),
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, NativeId}),
        whereis(disksup) ! timeout,
        _ = disksup:get_disk_data(),
        ?assertNot(lists:keymember(NativeId, 1, alarm_handler:get_alarms())),
        opendsc_alarm_disk_test_support:with_service(fun(Context) ->
            {ok, Mounts} = opendsc_alarm_disk_snapshot:sample(5000, Context),
            ?assert(lists:member(unicode:characters_to_binary(Mount), Mounts)),
            {ok, Store} = opendsc_alarm_store:start_link(#{
                alarm_history_limit => 100,
                alarm_disk_clear_threshold => 0.0,
                environment_disk_lock_context => Context,
                environment_disk_discovery => true,
                environment_retry_ms => 50
            }),
            ok = gen_event:add_handler(alarm_handler, opendsc_alarm_handler, {mirror, Store}),
            try
                ok = gen_server:call(Store, reconcile_markers),
                await_key({disk_almost_full, {disk, unicode:characters_to_binary(Mount)}}, 300)
            after
                gen_server:stop(Store),
                ok = gen_event:delete_handler(alarm_handler, opendsc_alarm_handler, []),
                clear_test_markers()
            end
        end)
    after
        ok = disksup:set_almost_full_threshold(Original / 100),
        case lists:member(os_mon, Started) of
            true -> ok = application:stop(os_mon);
            false -> ok
        end
    end.

clear_test_markers() ->
    lists:foreach(
        fun
            ({{opendsc_alarm, _, _} = Id, _}) ->
                ok = gen_event:sync_notify(alarm_handler, {clear_alarm, Id});
            (_) ->
                ok
        end,
        alarm_handler:get_alarms()
    ).

await_key(_, 0) ->
    error(disk_not_reconstructed);
await_key(Key, N) ->
    case lists:any(fun(#{key := K}) -> K =:= Key end, opendsc_alarm_store:active()) of
        true ->
            ok;
        false ->
            timer:sleep(10),
            await_key(Key, N - 1)
    end.

await_manager(_, 0) ->
    error(manager_not_restarted);
await_manager(Old, N) ->
    case whereis(alarm_handler) of
        New when is_pid(New), New =/= Old -> New;
        _ ->
            timer:sleep(10),
            await_manager(Old, N - 1)
    end.

with_owner(Sampler, Fun) ->
    {ok, _} = application:ensure_all_started(sasl),
    {ok, Store} = opendsc_alarm_store:start_link(#{
        alarm_history_limit => 10,
        environment_sampler => Sampler,
        environment_disk_discovery => true,
        environment_retry_ms => 50
    }),
    ok = gen_event:add_handler(alarm_handler, opendsc_alarm_handler, {mirror, Store}),
    try
        Fun(Store)
    after
        gen_server:stop(Store),
        ok = gen_event:delete_handler(alarm_handler, opendsc_alarm_handler, []),
        lists:foreach(
            fun(Mount) ->
                ok = gen_event:sync_notify(alarm_handler, {clear_alarm, {disk_almost_full, Mount}}),
                ok = gen_event:sync_notify(alarm_handler, {
                    clear_alarm, {opendsc_alarm, disk_almost_full, {disk, list_to_binary(Mount)}}
                })
            end,
            ["/f5-a", "/f5-b"]
        )
    end.

await_active(Store, Count) -> await_active(Store, Count, 100).
await_active(_, _, 0) ->
    error(active_timeout);
await_active(Store, Count, N) ->
    case length(opendsc_alarm_store:active()) of
        Count ->
            ok;
        _ ->
            timer:sleep(10),
            await_active(Store, Count, N - 1)
    end.

await_worker_stopped(_, 0) ->
    error(worker_not_stopped);
await_worker_stopped(Worker, N) ->
    case is_process_alive(Worker) of
        false ->
            ok;
        true ->
            timer:sleep(5),
            await_worker_stopped(Worker, N - 1)
    end.

await_discovery_done(_, 0) ->
    error(discovery_timeout);
await_discovery_done(Store, N) ->
    #{environment := Environment} = sys:get_state(Store),
    case maps:is_key({disk_discovery, {node, node()}}, Environment) of
        false ->
            ok;
        true ->
            timer:sleep(10),
            await_discovery_done(Store, N - 1)
    end.

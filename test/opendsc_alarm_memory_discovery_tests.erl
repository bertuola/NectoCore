-module(opendsc_alarm_memory_discovery_tests).
-include_lib("eunit/include/eunit.hrl").

reconciliation_reconstructs_absent_high_memory_test() ->
    Sampler = fun
        ({memory_discovery, _}, _) -> raise;
        ({memory_high, _}, _) -> retain
    end,
    with_owner(Sampler, fun(Store) ->
        ok = gen_server:call(Store, reconcile_markers),
        await_active(Store, 1)
    end).

normal_memory_does_not_raise_test() ->
    Parent = self(),
    Sampler = fun({memory_discovery, _}, _) ->
        Parent ! sampled,
        normal
    end,
    with_owner(Sampler, fun(Store) ->
        ok = gen_server:call(Store, reconcile_markers),
        receive
            sampled -> ok
        after 3000 -> error(no_sample)
        end,
        wait_for_discovery(Store, 100),
        ?assertEqual([], opendsc_alarm_store:active())
    end).

failed_discovery_retries_test() ->
    Parent = self(),
    Attempts = atomics:new(1, []),
    Sampler = fun({memory_discovery, _}, _) ->
        Attempt = atomics:add_get(Attempts, 1, 1),
        Parent ! {attempt, Attempt},
        case Attempt of
            1 -> {error, monitor_busy};
            _ -> raise
        end
    end,
    with_owner(Sampler, fun(Store) ->
        ok = gen_server:call(Store, reconcile_markers),
        receive
            {attempt, 1} -> ok
        after 3000 -> error(no_first_attempt)
        end,
        receive
            {attempt, 2} -> ok
        after 3000 -> error(no_retry)
        end,
        await_active(Store, 1)
    end).

native_clear_invalidates_inflight_discovery_test() ->
    Parent = self(),
    Attempts = atomics:new(1, []),
    Sampler = fun({memory_discovery, _}, _) ->
        Attempt = atomics:add_get(Attempts, 1, 1),
        Parent ! {attempt, Attempt, self()},
        case Attempt of
            1 ->
                receive
                    release -> raise
                end;
            _ ->
                normal
        end
    end,
    with_owner(Sampler, fun(Store) ->
        ok = gen_server:call(Store, reconcile_markers),
        Worker =
            receive
                {attempt, 1, Pid} -> Pid
            after 3000 -> error(no_first_attempt)
            end,
        #{environment := Environment} = sys:get_state(Store),
        #{generation := Generation} = maps:get({memory_discovery, {node, node()}}, Environment),
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, system_memory_high_watermark}),
        await_worker_stopped(Worker, 100),
        gen_server:cast(
            Store, {environment_sample, whereis(alarm_handler), Worker, Generation, raise}
        ),
        receive
            {attempt, 2, _} -> ok
        after 3000 -> error(no_retry)
        end,
        wait_for_discovery(Store, 100),
        ?assertEqual([], opendsc_alarm_store:active())
    end).

event_manager_restart_invalidates_inflight_discovery_test_() ->
    {timeout, 20, fun event_manager_restart_invalidates_inflight_discovery/0}.

event_manager_restart_invalidates_inflight_discovery() ->
    reset_sasl(),
    Parent = self(),
    Attempts = atomics:new(1, []),
    Sampler = fun({memory_discovery, _}, _) ->
        Attempt = atomics:add_get(Attempts, 1, 1),
        Parent ! {attempt, Attempt, self()},
        case Attempt of
            1 ->
                receive
                    release -> raise
                end;
            _ ->
                normal
        end
    end,
    with_owner(Sampler, fun(Store) ->
        ok = gen_server:call(Store, reconcile_markers),
        Worker =
            receive
                {attempt, 1, Pid} -> Pid
            after 3000 -> error(no_first_attempt)
            end,
        Old = whereis(alarm_handler),
        exit(Old, kill),
        New = await_manager(Old, 500),
        ok = gen_event:add_handler(New, opendsc_alarm_handler, {mirror, Store}),
        Worker ! release,
        receive
            {attempt, 2, _} -> ok
        after 3000 -> error(no_retry)
        end,
        wait_for_discovery(Store, 100),
        ?assertEqual([], opendsc_alarm_store:active())
    end).

reset_sasl() ->
    case application:stop(sasl) of
        ok -> ok;
        {error, {not_started, sasl}} -> ok;
        Error -> error({sasl_stop_failed, Error})
    end,
    {ok, _} = application:ensure_all_started(sasl),
    ok.

measured_clear_invalidates_older_discovery_test() ->
    Parent = self(),
    Attempts = atomics:new(1, []),
    Sampler = fun
        ({memory_discovery, _}, _) ->
            Attempt = atomics:add_get(Attempts, 1, 1),
            Parent ! {discovery, Attempt, self()},
            case Attempt of
                1 ->
                    receive
                        release -> raise
                    end;
                _ ->
                    normal
            end;
        ({memory_high, _}, _) ->
            Parent ! {clear_sample, self()},
            receive
                release -> clear
            end
    end,
    with_owner(Sampler, fun(Store) ->
        ok = gen_event:sync_notify(alarm_handler, {set_alarm, {system_memory_high_watermark, []}}),
        await_active(Store, 1),
        ok = gen_server:call(Store, reconcile_markers),
        ClearWorker =
            receive
                {clear_sample, Pid} -> Pid
            after 3000 -> error(no_clear)
            end,
        DiscoveryWorker =
            receive
                {discovery, 1, Pid2} -> Pid2
            after 3000 -> error(no_discovery)
            end,
        #{environment := Environment} = sys:get_state(Store),
        #{generation := Generation} =
            maps:get({memory_discovery, {node, node()}}, Environment),
        ClearWorker ! release,
        await_worker_stopped(DiscoveryWorker, 100),
        gen_server:cast(
            Store, {environment_sample, whereis(alarm_handler), DiscoveryWorker, Generation, raise}
        ),
        await_active(Store, 0),
        receive
            {discovery, 2, _} -> ok
        after 3000 -> error(no_retry)
        end,
        wait_for_discovery(Store, 100),
        ?assertEqual([], opendsc_alarm_store:active())
    end).

busy_discovery_does_not_retry_while_condition_is_active_test() ->
    Parent = self(),
    Sampler = fun
        ({memory_discovery, _}, _) ->
            Parent ! discovery_attempt,
            {error, monitor_busy};
        ({memory_high, _}, _) ->
            retain
    end,
    with_owner(Sampler, fun(Store) ->
        ok = gen_event:sync_notify(alarm_handler, {set_alarm, {system_memory_high_watermark, []}}),
        await_active(Store, 1),
        ok = gen_server:call(Store, reconcile_markers),
        receive
            discovery_attempt -> ok
        after 3000 -> error(no_discovery)
        end,
        receive
            discovery_attempt -> error(unneeded_retry)
        after 250 -> ok
        end,
        ?assertEqual(1, length(opendsc_alarm_store:active()))
    end).

pinned_linux_native_dedup_reconstruction_test_() ->
    case os:type() of
        {unix, linux} -> {timeout, 20, fun pinned_linux_native_dedup_reconstruction/0};
        _ -> []
    end.

pinned_linux_native_dedup_reconstruction() ->
    {ok, _} = application:ensure_all_started(sasl),
    {ok, Started} = application:ensure_all_started(os_mon),
    {ok, Original} = opendsc_alarm_memory:state_watermark(sys:get_state(memsup)),
    try
        ok = memsup:set_sysmem_high_watermark(0.0),
        whereis(memsup) ! time_to_collect,
        await_native_memory(true, 500),
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, system_memory_high_watermark}),
        whereis(memsup) ! time_to_collect,
        _ = memsup:get_memory_data(),
        await_native_memory(false, 100),
        {ok, Store} = opendsc_alarm_store:start_link(#{
            alarm_history_limit => 10,
            environment_discovery => true,
            environment_retry_ms => 50
        }),
        ok = gen_event:add_handler(alarm_handler, opendsc_alarm_handler, {mirror, Store}),
        try
            ok = gen_server:call(Store, reconcile_markers),
            await_memory_key(300)
        after
            gen_server:stop(Store),
            ok = gen_event:delete_handler(alarm_handler, opendsc_alarm_handler, []),
            clear_test_markers()
        end
    after
        ok = memsup:set_sysmem_high_watermark(Original),
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, system_memory_high_watermark}),
        case lists:member(os_mon, Started) of
            true -> ok = application:stop(os_mon);
            false -> ok
        end
    end.

await_native_memory(_, 0) ->
    error(native_memory_timeout);
await_native_memory(Expected, Remaining) ->
    Alarms = gen_event:call(alarm_handler, alarm_handler, get_alarms),
    case lists:keymember(system_memory_high_watermark, 1, Alarms) of
        Expected ->
            ok;
        _ ->
            timer:sleep(10),
            await_native_memory(Expected, Remaining - 1)
    end.

await_memory_key(0) ->
    error(memory_not_reconstructed);
await_memory_key(Remaining) ->
    Key = {memory_high, {node, node()}},
    case lists:any(fun(#{key := K}) -> K =:= Key end, opendsc_alarm_store:active()) of
        true ->
            ok;
        false ->
            timer:sleep(10),
            await_memory_key(Remaining - 1)
    end.

clear_test_markers() ->
    Alarms = gen_event:call(alarm_handler, alarm_handler, get_alarms),
    lists:foreach(
        fun
            ({{opendsc_alarm, _, _} = Id, _}) ->
                ok = gen_event:sync_notify(alarm_handler, {clear_alarm, Id});
            (_) ->
                ok
        end,
        Alarms
    ).

with_owner(Sampler, Fun) ->
    {ok, _} = application:ensure_all_started(sasl),
    {ok, Store} = opendsc_alarm_store:start_link(#{
        alarm_history_limit => 10,
        environment_sampler => Sampler,
        environment_discovery => true,
        environment_retry_ms => 50
    }),
    ok = gen_event:add_handler(alarm_handler, opendsc_alarm_handler, {mirror, Store}),
    try
        Fun(Store)
    after
        gen_server:stop(Store),
        case whereis(alarm_handler) of
            undefined ->
                ok;
            _Manager ->
                ok = gen_event:delete_handler(alarm_handler, opendsc_alarm_handler, []),
                ok = gen_event:sync_notify(
                    alarm_handler, {clear_alarm, system_memory_high_watermark}
                ),
                ok = gen_event:sync_notify(
                    alarm_handler, {clear_alarm, {opendsc_alarm, memory_high, {node, node()}}}
                )
        end
    end.

await_active(_, _, 0) ->
    error(active_timeout);
await_active(Store, Count, Remaining) ->
    case length(opendsc_alarm_store:active()) of
        Count ->
            ok;
        _ ->
            timer:sleep(10),
            await_active(Store, Count, Remaining - 1)
    end.
await_active(Store, Count) -> await_active(Store, Count, 100).

wait_for_discovery(_, 0) ->
    error(discovery_timeout);
wait_for_discovery(Store, Remaining) ->
    #{environment := Environment} = sys:get_state(Store),
    case maps:is_key({memory_discovery, {node, node()}}, Environment) of
        false ->
            ok;
        true ->
            timer:sleep(10),
            wait_for_discovery(Store, Remaining - 1)
    end.

await_worker_stopped(_, 0) ->
    error(worker_not_stopped);
await_worker_stopped(Worker, Remaining) ->
    case is_process_alive(Worker) of
        false ->
            ok;
        true ->
            timer:sleep(5),
            await_worker_stopped(Worker, Remaining - 1)
    end.

await_manager(_, 0) ->
    error(manager_not_restarted);
await_manager(Old, Remaining) ->
    case whereis(alarm_handler) of
        New when is_pid(New), New =/= Old -> New;
        _ ->
            timer:sleep(10),
            await_manager(Old, Remaining - 1)
    end.

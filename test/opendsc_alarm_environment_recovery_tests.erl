-module(opendsc_alarm_environment_recovery_tests).
-include_lib("eunit/include/eunit.hrl").

sample_failure_retries_without_clearing_test() ->
    Parent = self(),
    Counter = atomics:new(1, []),
    Sampler = fun(_, _) ->
        Attempt = atomics:add_get(Counter, 1, 1),
        Parent ! {sample_attempt, Attempt},
        case Attempt of
            1 -> {error, helper_failed};
            2 -> retain;
            _ -> clear
        end
    end,
    with_owner(Sampler, fun(Store) ->
        native_set(),
        await_active(Store, 1),
        native_clear(),
        receive
            {sample_attempt, 1} -> ok
        after 3000 -> error(no_sample)
        end,
        receive
            {sample_attempt, 2} -> ok
        after 3000 -> error(no_retry)
        end,
        ?assertEqual(1, length(opendsc_alarm_store:active())),
        receive
            {sample_attempt, 3} -> ok
        after 3000 -> error(no_second_retry)
        end,
        await_active(Store, 0)
    end).

new_set_invalidates_stale_sample_test() ->
    Parent = self(),
    Counter = atomics:new(1, []),
    Sampler = fun(_, _) ->
        Attempt = atomics:add_get(Counter, 1, 1),
        Parent ! {sample_attempt, Attempt, self()},
        case Attempt of
            1 ->
                receive
                    release -> clear
                end;
            _ ->
                retain
        end
    end,
    with_owner(Sampler, fun(Store) ->
        native_set(),
        await_active(Store, 1),
        native_clear(),
        receive
            {sample_attempt, 1, _} -> ok
        after 3000 -> error(no_sample)
        end,
        #{environment := Environment} = sys:get_state(Store),
        #{generation := OldGeneration, worker := OldPid} =
            maps:get({memory_high, {node, node()}}, Environment),
        native_set(),
        receive
            {sample_attempt, 2, _} -> ok
        after 3000 -> error(no_retry)
        end,
        gen_server:cast(
            Store, {environment_sample, whereis(alarm_handler), OldPid, OldGeneration, clear}
        ),
        ?assertEqual(1, length(opendsc_alarm_store:active()))
    end).

queued_set_precedes_sample_barrier_test() ->
    Parent = self(),
    Counter = atomics:new(1, []),
    Sampler = fun(_, _) ->
        case atomics:add_get(Counter, 1, 1) of
            1 ->
                Parent ! {blocked_sample, self()},
                receive
                    release -> clear
                end;
            _ ->
                retain
        end
    end,
    with_owner(Sampler, fun(Store) ->
        native_set(),
        await_active(Store, 1),
        native_clear(),
        Worker =
            receive
                {blocked_sample, Pid} -> Pid
            after 3000 -> error(no_sample)
            end,
        ok = sys:suspend(Store),
        try
            native_set(),
            Worker ! release,
            await_barrier(Store, Worker, 300),
            ok = sys:resume(Store),
            timer:sleep(200),
            ?assertEqual(1, length(opendsc_alarm_store:active())),
            Events = [maps:get(transition, Item) || Item <- opendsc_alarm_store:history(10)],
            ?assertNot(lists:member(cleared, Events))
        after
            sys:resume(Store)
        end
    end).

missing_mirror_cannot_clear_test() ->
    Parent = self(),
    Counter = atomics:new(1, []),
    Sampler = fun(_, _) ->
        Attempt = atomics:add_get(Counter, 1, 1),
        Parent ! {barrier_attempt, Attempt, self()},
        case Attempt of
            1 ->
                receive
                    release -> clear
                end;
            _ ->
                clear
        end
    end,
    with_owner(Sampler, fun(Store) ->
        native_set(),
        await_active(Store, 1),
        native_clear(),
        Worker =
            receive
                {barrier_attempt, 1, Pid} -> Pid
            after 3000 -> error(no_sample)
            end,
        ok = gen_event:delete_handler(alarm_handler, opendsc_alarm_handler, []),
        Worker ! release,
        try
            receive
                {barrier_attempt, 2, _} -> ok
            after 3000 -> error(no_retry)
            end,
            ?assertEqual(1, length(opendsc_alarm_store:active()))
        after
            ok = gen_event:add_handler(alarm_handler, opendsc_alarm_handler, {mirror, Store})
        end,
        await_active(Store, 0)
    end).

stale_manager_sample_is_ignored_test() ->
    Parent = self(),
    Sampler = fun(_, _) ->
        Parent ! {blocked_sample, self()},
        receive
            release -> retain
        end
    end,
    with_owner(Sampler, fun(Store) ->
        native_set(),
        await_active(Store, 1),
        native_clear(),
        Worker =
            receive
                {blocked_sample, Pid} -> Pid
            after 3000 -> error(no_sample)
            end,
        #{environment := Environment} = sys:get_state(Store),
        #{generation := Generation} = maps:get({memory_high, {node, node()}}, Environment),
        gen_server:cast(Store, {environment_sample, self(), Worker, Generation, clear}),
        ?assertEqual(1, length(opendsc_alarm_store:active())),
        Worker ! release
    end).

reinstallation_resamples_active_condition_test() ->
    Sampler = fun(_, _) -> clear end,
    with_owner(Sampler, fun(Store) ->
        native_set(),
        await_active(Store, 1),
        ok = gen_event:delete_handler(alarm_handler, opendsc_alarm_handler, []),
        native_clear(),
        ok = gen_event:add_handler(alarm_handler, opendsc_alarm_handler, {mirror, Store}),
        ok = gen_server:call(Store, reconcile_markers),
        await_active(Store, 0)
    end).

disk_recovery_is_per_mount_test() ->
    Sampler = fun
        ({disk_almost_full, {disk, <<"/f5-a">>}}, _) -> clear;
        ({disk_almost_full, {disk, <<"/f5-b">>}}, _) -> retain
    end,
    with_owner(Sampler, fun(Store) ->
        native_disk_set("/f5-a"),
        native_disk_set("/f5-b"),
        await_active(Store, 2),
        native_disk_clear("/f5-a"),
        native_disk_clear("/f5-b"),
        await_active(Store, 1),
        [#{key := {disk_almost_full, {disk, <<"/f5-b">>}}}] =
            opendsc_alarm_store:active()
    end).

disk_service_failure_retains_alarm_until_fresh_retry_test() ->
    Parent = self(),
    Counter = atomics:new(1, []),
    Sampler = fun({disk_almost_full, {disk, <<"/f5-a">>}}, _) ->
        case atomics:add_get(Counter, 1, 1) of
            1 ->
                Parent ! failed_attempt,
                {error, service_unavailable};
            2 ->
                Parent ! {retry_attempt, self()},
                receive
                    release -> clear
                end
        end
    end,
    with_owner(Sampler, fun(Store) ->
        native_disk_set("/f5-a"),
        await_active(Store, 1),
        native_disk_clear("/f5-a"),
        receive
            failed_attempt -> ok
        after 3000 -> error(no_failure)
        end,
        Worker =
            receive
                {retry_attempt, Pid} -> Pid
            after 3000 -> error(no_retry)
            end,
        [#{key := {disk_almost_full, {disk, <<"/f5-a">>}}}] =
            opendsc_alarm_store:active(),
        Worker ! release,
        await_active(Store, 0)
    end).

timed_out_sample_is_killed_and_retried_test() ->
    Parent = self(),
    Counter = atomics:new(1, []),
    Sampler = fun(_, _) ->
        case atomics:add_get(Counter, 1, 1) of
            1 ->
                Parent ! {blocked_sample, self()},
                receive
                    release -> clear
                end;
            _ ->
                clear
        end
    end,
    with_owner(Sampler, fun(Store) ->
        native_set(),
        await_active(Store, 1),
        native_clear(),
        Pid =
            receive
                {blocked_sample, Worker} -> Worker
            after 3000 -> error(no_sample)
            end,
        Monitor = monitor(process, Pid),
        ?assertEqual(1, length(opendsc_alarm_store:active())),
        receive
            {'DOWN', Monitor, process, Pid, killed} -> ok
        after 4000 -> error(sample_not_killed)
        end,
        await_active(Store, 0)
    end).

with_owner(Sampler, Fun) ->
    {ok, _} = application:ensure_all_started(sasl),
    {ok, Store} = opendsc_alarm_store:start_link(#{
        alarm_history_limit => 10,
        alarm_memory_clear_threshold => 0.6,
        alarm_disk_clear_threshold => 0.7,
        environment_sampler => Sampler,
        environment_retry_ms => 100
    }),
    ok = gen_event:add_handler(alarm_handler, opendsc_alarm_handler, {mirror, Store}),
    try
        Fun(Store)
    after
        gen_server:stop(Store),
        ok = gen_event:delete_handler(alarm_handler, opendsc_alarm_handler, []),
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, system_memory_high_watermark}),
        ok = gen_event:sync_notify(
            alarm_handler, {clear_alarm, {opendsc_alarm, memory_high, {node, node()}}}
        ),
        lists:foreach(
            fun(Mount) ->
                ok = gen_event:sync_notify(alarm_handler, {clear_alarm, {disk_almost_full, Mount}}),
                ok = gen_event:sync_notify(
                    alarm_handler,
                    {clear_alarm, {opendsc_alarm, disk_almost_full, {disk, list_to_binary(Mount)}}}
                )
            end,
            ["/f5-a", "/f5-b"]
        )
    end.

native_set() ->
    ok = gen_event:sync_notify(alarm_handler, {set_alarm, {system_memory_high_watermark, []}}).

native_clear() ->
    ok = gen_event:sync_notify(alarm_handler, {clear_alarm, system_memory_high_watermark}).

native_disk_set(Mount) ->
    ok = gen_event:sync_notify(alarm_handler, {set_alarm, {{disk_almost_full, Mount}, []}}).

native_disk_clear(Mount) ->
    ok = gen_event:sync_notify(alarm_handler, {clear_alarm, {disk_almost_full, Mount}}).

await_active(Store, Count) ->
    await_active(Store, Count, 100).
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

await_barrier(_, _, 0) ->
    error(barrier_timeout);
await_barrier(Store, Worker, Remaining) ->
    {messages, Messages} = process_info(Store, messages),
    case
        lists:any(
            fun
                ({'$gen_cast', {environment_sample, _, Pid, _, _}}) when Pid =:= Worker -> true;
                (_) -> false
            end,
            Messages
        )
    of
        true ->
            ok;
        false ->
            timer:sleep(10),
            await_barrier(Store, Worker, Remaining - 1)
    end.

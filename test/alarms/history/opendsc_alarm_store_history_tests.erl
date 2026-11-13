-module(opendsc_alarm_store_history_tests).
-include_lib("eunit/include/eunit.hrl").
-export([node_history_probe/1, node_replay_probe/1]).

platform_test_() ->
    case os:type() of
        {unix, linux} ->
            [
                fun partial_persistence_config_is_rejected/0,
                {timeout, 30, fun durable_history_owner_restart/0},
                {timeout, 30, fun supervised_history_restarts/0},
                {timeout, 30, fun supervised_owner_dies_during_sync/0},
                {timeout, 30, fun writer_busy_owner_retries_after_previous_writer_exits/0},
                {timeout, 30, fun restart_replay_preserves_id_and_reports_output_failure/0},
                {timeout, 60, fun separate_node_history_restart/0},
                {timeout, 60, fun separate_node_crash_replay/0},
                {timeout, 60, fun separate_node_after_log_replay/0},
                {timeout, 30, fun outage_retries_with_bounded_gap/0},
                {timeout, 30, fun transition_log_waits_for_sync/0},
                {timeout, 30, fun slow_storage_deadlines_preserve_transition/0},
                {timeout, 30, fun timed_out_write_logs_once_and_recovers/0},
                {timeout, 30, fun open_sync_failure_recovers/0},
                {timeout, 30, fun corrupt_history_remains_intact/0},
                {timeout, 30, fun shutdown_logs_pending_transition/0},
                {timeout, 600, fun default_disk_capacity_is_queryable/0},
                {timeout, 600, fun max_disk_capacity_is_queryable/0}
            ];
        _ ->
            []
    end.

partial_persistence_config_is_rejected() ->
    Previous = process_flag(trap_exit, true),
    try
        Result = opendsc_alarm_store:start_link(#{
            alarm_history_limit => 2,
            alarm_history_path => "/private/history"
        }),
        case Result of
            {ok, Pid} -> gen_server:stop(Pid);
            _ -> ok
        end,
        ?assertMatch({error, invalid_history_configuration}, Result),
        ?assertEqual(undefined, whereis(opendsc_alarm_store))
    after
        receive
            {'EXIT', _, invalid_history_configuration} -> ok
        after 1000 -> ok
        end,
        process_flag(trap_exit, Previous)
    end.

durable_history_owner_restart() ->
    with_directory(fun(Path, Release) ->
        Config = #{
            alarm_history_limit => 2,
            alarm_history_disk_limit => 3,
            alarm_history_path => Path,
            alarm_history_release_root => Release,
            alarm_peers => [<<"peer-1">>]
        },
        {ok, Store} = opendsc_alarm_store:start_link(Config),
        {ok, Manager} = opendsc_alarm:start_link(),
        try
            await_query(100, 0),
            gen_server:cast(
                Store,
                {alarm_event,
                    {set_alarm,
                        {
                            {opendsc_alarm, peer_down, {peer, <<"peer-1">>}},
                            #{severity => major, details => #{}}
                        }}}
            ),
            [_] = await_query(100, 1),
            ?assertMatch(
                {ok, #{items := [_]}},
                opendsc_alarm:history_query(
                    #{from => 0, until => 16#7FFFFFFFFFFFFFFF, limit => 10}
                )
            ),
            ok = opendsc_alarm:ack({peer_down, {peer, <<"peer-1">>}}, <<"private-operator">>),
            [_, _] = await_query(100, 2),
            Options = #{
                from => 0,
                until => 16#7FFFFFFFFFFFFFFF,
                limit => 1,
                filters => #{type => peer_down}
            },
            {ok, #{items := [First], next_cursor := Cursor}} =
                opendsc_alarm:history_query(Options),
            ?assertEqual(raised, maps:get(transition, First)),
            {ok, #{items := [Second], next_cursor := undefined}} =
                opendsc_alarm:history_query(Options#{cursor => Cursor}),
            ?assertEqual(acknowledged, maps:get(transition, Second)),
            ?assertNot(maps:is_key(operator, maps:get(alarm, Second))),
            ?assertNot(maps:is_key(acknowledged, maps:get(alarm, Second)))
        after
            gen_server:stop(Manager),
            gen_server:stop(Store)
        end,
        {ok, Restarted} = opendsc_alarm_store:start_link(Config),
        try
            [_, _] = await_query(100, 2),
            [#{transition := raised}, #{transition := acknowledged, alarm := Alarm}] =
                opendsc_alarm_store:history(2),
            ?assertNot(maps:is_key(operator, Alarm)),
            ?assertNot(maps:is_key(acknowledged, Alarm)),
            ?assertEqual([], opendsc_alarm_store:active())
        after
            gen_server:stop(Restarted)
        end
    end).

supervised_history_restarts() ->
    {ok, _} = application:ensure_all_started(sasl),
    with_directory(fun(Path, Release) ->
        Config = #{
            alarm_history_limit => 2,
            alarm_history_disk_limit => 3,
            alarm_history_path => Path,
            alarm_history_release_root => Release,
            routes => []
        },
        {ok, Sup} = opendsc_alarm_sup:start_test_link(Config, [#{id => <<"peer-1">>}]),
        try
            [] = await_query(100, 0),
            Key = {peer_down, {peer, <<"peer-1">>}},
            ok = opendsc_alarm:raise(peer_down, {peer, <<"peer-1">>}, major, #{}),
            ok = opendsc_alarm:ack(Key, <<"operator">>),
            [_, _] = await_query(100, 2),
            OldManager = whereis(opendsc_alarm),
            exit(OldManager, kill),
            _ = await_replacement(opendsc_alarm, OldManager, 200),
            [#{acknowledged := true, operator := <<"operator">>}] = opendsc_alarm:active(),
            OldStore = whereis(opendsc_alarm_store),
            OldManager2 = whereis(opendsc_alarm),
            exit(OldStore, kill),
            _ = await_replacement(opendsc_alarm_store, OldStore, 200),
            _ = await_replacement(opendsc_alarm, OldManager2, 200),
            [_, _] = await_query(200, 2),
            ?assertEqual([], opendsc_alarm:active()),
            [_, #{transition := acknowledged, alarm := HistoricAlarm}] =
                opendsc_alarm:history(2),
            ?assertNot(maps:is_key(operator, HistoricAlarm)),
            ?assertNot(maps:is_key(acknowledged, HistoricAlarm))
        after
            unlink(Sup),
            Monitor = monitor(process, Sup),
            exit(Sup, shutdown),
            receive
                {'DOWN', Monitor, process, Sup, _} -> ok
            after 3000 -> error(shutdown_timeout)
            end,
            ok = gen_event:sync_notify(
                alarm_handler, {clear_alarm, {opendsc_alarm, peer_down, {peer, <<"peer-1">>}}}
            )
        end
    end).

supervised_owner_dies_during_sync() ->
    {ok, _} = application:ensure_all_started(sasl),
    with_logging(fun() ->
        with_directory(fun(Path, Release) ->
            Parent = self(),
            Hook = fun
                (before_sync) ->
                    Parent ! {blocked_sync, self()},
                    receive
                        continue -> ok
                    end;
                (_) ->
                    ok
            end,
            ReplaySink = fun(Bytes) ->
                Parent ! {json_log, iolist_to_binary(Bytes)},
                ok
            end,
            Config = (config(Path, Release, Hook))#{
                routes => [], history_replay_sink => ReplaySink
            },
            {ok, Sup} = opendsc_alarm_sup:start_test_link(Config, [#{id => <<"peer-1">>}]),
            try
                [] = await_query(100, 0),
                ok = opendsc_alarm:raise(peer_down, {peer, <<"peer-1">>}, major, #{}),
                Worker =
                    receive
                        {blocked_sync, Pid} -> Pid
                    after 3000 -> error(no_sync)
                    end,
                WorkerMonitor = monitor(process, Worker),
                OldStore = whereis(opendsc_alarm_store),
                OldManager = whereis(opendsc_alarm),
                exit(OldStore, kill),
                receive
                    {'DOWN', WorkerMonitor, process, Worker, killed} -> ok
                after 3000 -> error(worker_survived_owner)
                end,
                _ = await_replacement(opendsc_alarm_store, OldStore, 200),
                _ = await_replacement(opendsc_alarm, OldManager, 200),
                [#{transition := raised, transition_id := Id}] = await_query(300, 1),
                ?assertEqual([], opendsc_alarm:active()),
                Log = receive_alarm_log_transition(Id, 3000),
                ?assertEqual(<<"alarm.raised">>, maps:get(<<"event">>, Log)),
                Details = maps:get(<<"details">>, Log),
                ?assertEqual(
                    binary:encode_hex(Id, lowercase), maps:get(<<"alarm_transition_id">>, Details)
                ),
                ?assertEqual(true, maps:get(<<"alarm_replayed">>, Details)),
                ?assertEqual(null, maps:get(<<"alarm_acknowledged">>, Details)),
                ?assertNot(maps:is_key(<<"operator">>, Details))
            after
                unlink(Sup),
                Monitor = monitor(process, Sup),
                exit(Sup, shutdown),
                receive
                    {'DOWN', Monitor, process, Sup, _} -> ok
                after 3000 -> error(shutdown_timeout)
                end,
                ok = gen_event:sync_notify(
                    alarm_handler, {clear_alarm, {opendsc_alarm, peer_down, {peer, <<"peer-1">>}}}
                )
            end
        end)
    end).

writer_busy_owner_retries_after_previous_writer_exits() ->
    {ok, _} = application:ensure_all_started(sasl),
    with_logging(fun() ->
        with_directory(fun(Path, Release) ->
            Parent = self(),
            Opens = atomics:new(1, []),
            Hook = fun
                (before_open_sync) ->
                    case atomics:add_get(Opens, 1, 1) of
                        1 ->
                            Parent ! {blocked_open_sync, self()},
                            receive
                                continue -> ok
                            end;
                        _ ->
                            ok
                    end;
                (_) ->
                    ok
            end,
            {PriorWriter, PriorMonitor} =
                opendsc_alarm_history_worker:start_test(Path, Release, 2, 3, Hook),
            try
                receive
                    {blocked_open_sync, PriorWriter} -> ok
                after 3000 ->
                    error(no_blocked_writer)
                end,
                {ok, Store} = opendsc_alarm_store:start_link(config(Path, Release, Hook)),
                try
                    set_peer(Store, major),
                    await_history_busy(Store, 300),
                    ?assertEqual(
                        {error, history_unavailable},
                        opendsc_alarm_store:history_query(
                            #{from => 0, until => 10, limit => 1}
                        )
                    ),
                    ok = receive_history_writer_busy(
                        erlang:monotonic_time(millisecond) + 3000
                    ),
                    PriorWriter ! continue,
                    receive
                        {history_worker, PriorWriter, {ready, _}} -> ok
                    after 3000 ->
                        error(prior_writer_not_ready)
                    end,
                    StopRef = make_ref(),
                    ok = opendsc_alarm_history_worker:request(PriorWriter, StopRef, stop),
                    receive
                        {history_worker, PriorWriter, StopRef, ok} -> ok
                    after 3000 ->
                        error(prior_writer_not_stopped)
                    end,
                    receive
                        {'DOWN', PriorMonitor, process, PriorWriter, _} -> ok
                    after 3000 ->
                        error(prior_writer_not_reaped)
                    end,
                    [#{transition := raised}] = await_query(300, 1),
                    ?assertEqual(1, length(opendsc_alarm_store:active()))
                after
                    gen_server:stop(Store)
                end
            after
                case is_process_alive(PriorWriter) of
                    true -> exit(PriorWriter, kill);
                    false -> ok
                end,
                receive
                    {'DOWN', PriorMonitor, process, PriorWriter, _} -> ok
                after 1000 ->
                    ok
                end
            end
        end)
    end).

restart_replay_preserves_id_and_reports_output_failure() ->
    with_logging(fun() ->
        with_directory(fun(Path, Release) ->
            Parent = self(),
            Attempts = atomics:new(1, []),
            Sink = fun(Bytes) ->
                Number = atomics:add_get(Attempts, 1, 1),
                Parent ! {replay_attempt, Number, iolist_to_binary(Bytes)},
                case Number of
                    1 -> {error, eio};
                    _ -> ok
                end
            end,
            Config = (config(Path, Release, fun(_) -> ok end))#{history_replay_sink => Sink},
            {ok, Store} = opendsc_alarm_store:start_link(Config),
            try
                [] = await_query(100, 0),
                set_peer(Store, major),
                [#{transition_id := Id}] = await_query(100, 1),
                Original = receive_alarm_log_transition(Id, 3000),
                ?assertEqual(
                    binary:encode_hex(Id, lowercase),
                    maps:get(<<"alarm_transition_id">>, maps:get(<<"details">>, Original))
                )
            after
                gen_server:stop(Store)
            end,
            {ok, Restarted} = opendsc_alarm_store:start_link(Config),
            try
                First = receive_replay_attempt(1),
                ok = receive_replay_diagnostic(3000),
                Second = receive_replay_attempt(2),
                D1 = maps:get(<<"details">>, First),
                D2 = maps:get(<<"details">>, Second),
                ?assertEqual(
                    maps:get(<<"alarm_transition_id">>, D1),
                    maps:get(<<"alarm_transition_id">>, D2)
                ),
                ?assertEqual(true, maps:get(<<"alarm_replayed">>, D2)),
                ?assertEqual(null, maps:get(<<"alarm_acknowledged">>, D2)),
                ?assertEqual(2, atomics:get(Attempts, 1)),
                ?assertEqual([], opendsc_alarm_store:active())
            after
                gen_server:stop(Restarted)
            end
        end)
    end).

receive_replay_attempt(Count) ->
    receive
        {replay_attempt, Count, Bytes} -> json:decode(Bytes)
    after 4000 -> error({replay_attempt_timeout, Count})
    end.

receive_replay_diagnostic(Timeout) ->
    receive_replay_diagnostic_until(erlang:monotonic_time(millisecond) + Timeout).

receive_replay_diagnostic_until(Deadline) ->
    receive
        {json_log, Bytes} ->
            case json:decode(Bytes) of
                #{
                    <<"event">> := <<"diameter.integration.error">>,
                    <<"reason">> := #{<<"category">> := <<"alarm_history_replay_unavailable">>}
                } ->
                    ok;
                _ ->
                    receive_replay_diagnostic_until(Deadline)
            end
    after max(0, Deadline - erlang:monotonic_time(millisecond)) ->
        error(no_replay_diagnostic)
    end.

await_replacement(Name, Old, Attempts) when Attempts > 0 ->
    case whereis(Name) of
        Pid when is_pid(Pid), Pid =/= Old -> Pid;
        _ ->
            timer:sleep(10),
            await_replacement(Name, Old, Attempts - 1)
    end;
await_replacement(_, _, 0) ->
    error(restart_timeout).

separate_node_history_restart() ->
    with_directory(fun(Path, Release) ->
        run_history_node("write", Path, Release),
        run_history_node("verify", Path, Release)
    end).

separate_node_crash_replay() ->
    with_directory(fun(Path, Release) ->
        run_replay_node("crash", Path, Release, 23),
        run_replay_node("recover", Path, Release, 0)
    end).

separate_node_after_log_replay() ->
    with_directory(fun(Path, Release) ->
        Original = run_replay_node("crash_after_log", Path, Release, 23),
        Replayed = run_replay_node("recover", Path, Release, 0),
        ?assertEqual(string:trim(Original), string:trim(Replayed))
    end).

run_replay_node(Mode, Path, Release, Expected) ->
    Erl = os:find_executable("erl"),
    CodePaths = lists:append([["-pa", filename:absname(Dir)] || Dir <- code:get_path()]),
    Port = open_port({spawn_executable, Erl}, [
        binary,
        exit_status,
        stderr_to_stdout,
        {env, [{"F5_TEST_HISTORY", Path}, {"F5_TEST_RELEASE", Release}]},
        {args,
            ["-noshell"] ++ CodePaths ++
                [
                    "-s", atom_to_list(?MODULE), "node_replay_probe", Mode
                ]}
    ]),
    receive_replay_node(Port, <<>>, Expected).

receive_replay_node(Port, Output, Expected) ->
    receive
        {Port, {data, Data}} ->
            receive_replay_node(Port, <<Output/binary, Data/binary>>, Expected);
        {Port, {exit_status, Expected}} ->
            Output;
        {Port, {exit_status, Status}} ->
            error({replay_node_failed, Status, Output})
    after 45000 ->
        port_close(Port),
        error(replay_node_timeout)
    end.

node_replay_probe([Mode]) ->
    try
        logger:set_handler_config(default, level, emergency),
        {ok, _} = application:ensure_all_started(crypto),
        Path = os:getenv("F5_TEST_HISTORY"),
        Release = os:getenv("F5_TEST_RELEASE"),
        Parent = self(),
        Hook = fun
            (before_sync) when Mode =:= crash -> erlang:halt(23);
            (_) -> ok
        end,
        Sink = fun(Bytes) ->
            Parent ! {node_replay, iolist_to_binary(Bytes)},
            ok
        end,
        Config = (config(Path, Release, Hook))#{history_replay_sink => Sink},
        {ok, Store} = opendsc_alarm_store:start_link(Config),
        case Mode of
            crash ->
                [] = await_query(500, 0),
                set_peer(Store, major),
                receive
                after 10000 -> erlang:halt(1)
                end;
            crash_after_log ->
                ok = logger:set_primary_config(level, all),
                ok = logger:add_handler(opendsc_node_capture, opendsc_capture_handler, #{
                    level => all, config => #{owner => self()}
                }),
                [] = await_query(500, 0),
                set_peer(Store, major),
                [#{transition_id := OriginalId}] = await_query(500, 1),
                Original = receive_alarm_log_transition(OriginalId, 5000),
                OriginalEncoded = binary:encode_hex(OriginalId, lowercase),
                OriginalEncoded = maps:get(
                    <<"alarm_transition_id">>, maps:get(<<"details">>, Original)
                ),
                io:format("~s~n", [OriginalEncoded]),
                erlang:halt(23);
            recover ->
                [#{transition_id := Id}] = await_query(500, 1),
                receive
                    {node_replay, Bytes} ->
                        #{<<"details">> := Details} = json:decode(Bytes),
                        true = maps:get(<<"alarm_replayed">>, Details),
                        null = maps:get(<<"alarm_acknowledged">>, Details),
                        Encoded = binary:encode_hex(Id, lowercase),
                        Encoded = maps:get(<<"alarm_transition_id">>, Details),
                        io:format("~s~n", [Encoded])
                after 5000 -> error(no_replay)
                end,
                [] = opendsc_alarm_store:active(),
                ok = gen_server:stop(Store),
                erlang:halt(0)
        end
    catch
        Class:Reason:Stack ->
            io:format(standard_error, "~p:~p ~p~n", [Class, Reason, Stack]),
            erlang:halt(1)
    end.

run_history_node(Mode, Path, Release) ->
    Erl = os:find_executable("erl"),
    CodePaths = lists:append([["-pa", filename:absname(Dir)] || Dir <- code:get_path()]),
    Port = open_port({spawn_executable, Erl}, [
        binary,
        exit_status,
        stderr_to_stdout,
        {env, [{"F5_TEST_HISTORY", Path}, {"F5_TEST_RELEASE", Release}]},
        {args,
            ["-noshell"] ++ CodePaths ++
                [
                    "-s", atom_to_list(?MODULE), "node_history_probe", Mode
                ]}
    ]),
    receive_history_node(Port, <<>>).

receive_history_node(Port, Output) ->
    receive
        {Port, {data, Data}} ->
            receive_history_node(Port, <<Output/binary, Data/binary>>);
        {Port, {exit_status, 0}} ->
            ok;
        {Port, {exit_status, Status}} ->
            error({history_node_failed, Status, Output})
    after 45000 ->
        port_close(Port),
        error(history_node_timeout)
    end.

node_history_probe([Mode]) ->
    try
        logger:set_handler_config(default, level, emergency),
        {ok, _} = application:ensure_all_started(crypto),
        Config = #{
            alarm_history_limit => 2,
            alarm_history_disk_limit => 3,
            alarm_history_path => os:getenv("F5_TEST_HISTORY"),
            alarm_history_release_root => os:getenv("F5_TEST_RELEASE")
        },
        {ok, Store} = opendsc_alarm_store:start_link(Config),
        case Mode of
            write ->
                [] = await_query(500, 0),
                Object = {node, node()},
                gen_server:cast(
                    Store,
                    {alarm_event,
                        {set_alarm,
                            {{opendsc_alarm, memory_high, Object}, #{
                                severity => major, details => #{}
                            }}}}
                ),
                [_] = await_query(500, 1),
                ok = opendsc_alarm_store:ack({memory_high, Object}, <<"operator">>),
                [_, _] = await_query(500, 2);
            verify ->
                [_, #{transition := acknowledged, alarm := HistoricAlarm}] = await_query(500, 2),
                {memory_high, {node, NodeBinary}} = maps:get(key, HistoricAlarm),
                true = is_binary(NodeBinary),
                false = maps:is_key(operator, HistoricAlarm),
                false = maps:is_key(acknowledged, HistoricAlarm),
                [] = opendsc_alarm_store:active()
        end,
        ok = gen_server:stop(Store),
        halt(0)
    catch
        Class:Reason:Stack ->
            io:format(standard_error, "~p:~p ~p~n", [Class, Reason, Stack]),
            halt(1)
    end.

default_disk_capacity_is_queryable() ->
    disk_capacity_is_queryable(100000).

max_disk_capacity_is_queryable() ->
    disk_capacity_is_queryable(1000000).

disk_capacity_is_queryable(Count) ->
    with_directory(fun(Path, Release) ->
        {ok, File} = file:open(Path, [write, raw, binary, exclusive]),
        ok = file:change_mode(Path, 8#600),
        ok = file:write(File, <<"OpenDSC alarm history", 0, 1, 7:128>>),
        ok = write_records(File, 1, Count),
        ok = file:close(File),
        Replayed = atomics:new(1, []),
        Config = #{
            alarm_history_limit => 2,
            alarm_history_disk_limit => Count,
            alarm_history_path => Path,
            alarm_history_release_root => Release,
            history_replay_sink => fun(_) ->
                atomics:add(Replayed, 1, 1),
                ok
            end
        },
        {ok, Store} = opendsc_alarm_store:start_link(Config),
        try
            {ok, #{items := [#{alarm := #{last_changed := Count}}]}} =
                await_large_query(5000, #{
                    from => Count, until => Count + 1, limit => 1
                }),
            ?assertEqual(2, length(opendsc_alarm_store:history(2))),
            ?assert(atomics:get(Replayed, 1) > 0),
            #{persistence := #{replay := Replay}} = sys:get_state(Store),
            case Replay of
                none ->
                    ?assertEqual(Count, atomics:get(Replayed, 1));
                Pid ->
                    case process_info(Pid, memory) of
                        {memory, Bytes} -> ?assert(Bytes < 10 * 1024 * 1024);
                        undefined -> ?assertEqual(Count, atomics:get(Replayed, 1))
                    end
            end
        after
            gen_server:stop(Store)
        end
    end).

write_records(_, Sequence, Limit) when Sequence > Limit ->
    ok;
write_records(File, Sequence, Limit) ->
    Record = #{
        transition => raised,
        alarm => #{
            key => {peer_down, {peer, <<"peer-1">>}},
            severity => major,
            event_type => communicationsAlarm,
            probable_cause => peer_unavailable,
            specific_problem => <<"Peer down">>,
            details => #{},
            first_raised => Sequence,
            last_changed => Sequence,
            cleared_at => undefined
        }
    },
    {ok, Payload} = opendsc_alarm_history_codec:encode(Sequence, Record),
    {ok, Frame} = opendsc_alarm_history_frame:encode(Payload),
    ok = file:write(File, Frame),
    write_records(File, Sequence + 1, Limit).

await_large_query(Attempts, Options) when Attempts > 0 ->
    case opendsc_alarm_store:history_query(Options) of
        {ok, _} = Result ->
            Result;
        {error, history_unavailable} ->
            timer:sleep(100),
            await_large_query(Attempts - 1, Options)
    end;
await_large_query(0, _) ->
    error(large_history_timeout).

corrupt_history_remains_intact() ->
    with_directory(fun(Path, Release) ->
        ok = file:write_file(Path, <<"damaged-history">>),
        ok = file:change_mode(Path, 8#600),
        {ok, Store} = opendsc_alarm_store:start_link(config(Path, Release, fun(_) -> ok end)),
        try
            await_worker_down(Store, 100),
            ?assertEqual(
                {error, history_unavailable},
                opendsc_alarm_store:history_query(
                    #{from => 0, until => 10, limit => 1}
                )
            ),
            set_peer(Store, major),
            ?assertEqual(1, length(opendsc_alarm_store:active())),
            ?assertEqual({ok, <<"damaged-history">>}, file:read_file(Path))
        after
            gen_server:stop(Store)
        end
    end).

open_sync_failure_recovers() ->
    with_logging(fun() ->
        with_directory(fun(Path, Release) ->
            {ok, _} = opendsc_alarm_history_file:initialize(Path, Release),
            {ok, Original} = file:read_file(Path),
            Counter = atomics:new(1, []),
            Hook = fun
                (before_open_sync) ->
                    case atomics:add_get(Counter, 1, 1) of
                        1 -> {error, injected};
                        _ -> ok
                    end;
                (_) ->
                    ok
            end,
            {ok, Store} = opendsc_alarm_store:start_link(config(Path, Release, Hook)),
            try
                await_worker_down(Store, 100),
                ?assertEqual(
                    {error, history_unavailable},
                    opendsc_alarm_store:history_query(#{from => 0, until => 10, limit => 1})
                ),
                ?assertEqual(
                    ok, receive_history_unavailable(erlang:monotonic_time(millisecond) + 3000)
                ),
                ?assertEqual({ok, Original}, file:read_file(Path)),
                [] = await_query(300, 0)
            after
                gen_server:stop(Store)
            end
        end)
    end).

receive_history_unavailable(Deadline) ->
    receive
        {json_log, Bytes} ->
            case json:decode(Bytes) of
                #{
                    <<"event">> := <<"diameter.integration.error">>,
                    <<"reason">> := #{<<"category">> := <<"alarm_history_unavailable">>}
                } ->
                    ok;
                _ ->
                    receive_history_unavailable(Deadline)
            end
    after max(0, Deadline - erlang:monotonic_time(millisecond)) ->
        error(missing_history_diagnostic)
    end.

receive_history_writer_busy(Deadline) ->
    receive
        {json_log, Bytes} ->
            case json:decode(Bytes) of
                #{
                    <<"event">> := <<"diameter.integration.error">>,
                    <<"reason">> :=
                        #{
                            <<"category">> := <<"alarm_history_unavailable">>,
                            <<"detail">> := <<"history_writer_busy">>
                        }
                } ->
                    ok;
                _ ->
                    receive_history_writer_busy(Deadline)
            end
    after max(0, Deadline - erlang:monotonic_time(millisecond)) ->
        error(missing_history_writer_busy_diagnostic)
    end.

await_history_busy(_, 0) ->
    error(history_writer_busy_timeout);
await_history_busy(Store, Attempts) ->
    case sys:get_state(Store) of
        #{persistence := #{worker := undefined, retry_timer := Ref}} when is_reference(Ref) ->
            ok;
        _ ->
            timer:sleep(10),
            await_history_busy(Store, Attempts - 1)
    end.

shutdown_logs_pending_transition() ->
    with_logging(fun() ->
        with_directory(fun(Path, Release) ->
            Parent = self(),
            Hook = fun
                (before_sync) ->
                    Parent ! {blocked_sync, self()},
                    receive
                        continue -> ok
                    end;
                (_) ->
                    ok
            end,
            {ok, Store} = opendsc_alarm_store:start_link(config(Path, Release, Hook)),
            [] = await_query(100, 0),
            set_peer(Store, major),
            [#{transition_id := Id}] = opendsc_alarm_store:history(1),
            receive
                {blocked_sync, _} -> ok
            after 3000 -> error(no_sync)
            end,
            ok = gen_server:stop(Store),
            ?assertEqual(<<"alarm.raised">>, receive_alarm_log_transition_event(Id, 2000)),
            ?assertEqual(none, receive_alarm_log_transition_event(Id, 100))
        end)
    end).

transition_log_waits_for_sync() ->
    with_logging(fun() ->
        with_directory(fun(Path, Release) ->
            Parent = self(),
            Hook = fun
                (before_sync) ->
                    Parent ! {blocked_sync, self()},
                    receive
                        continue -> ok
                    end;
                (_) ->
                    ok
            end,
            {ok, Store} = opendsc_alarm_store:start_link(config(Path, Release, Hook)),
            try
                [] = await_query(100, 0),
                set_peer(Store, major),
                [#{transition_id := Id}] = opendsc_alarm_store:history(1),
                Worker =
                    receive
                        {blocked_sync, Pid} -> Pid
                    after 3000 -> error(no_sync)
                    end,
                ?assertEqual(none, receive_alarm_log_transition_event(Id, 200)),
                Worker ! continue,
                Log = receive_alarm_log_transition(Id, 2000),
                ?assertEqual(<<"alarm.raised">>, maps:get(<<"event">>, Log)),
                Details = maps:get(<<"details">>, Log),
                ?assertEqual(
                    binary:encode_hex(Id, lowercase),
                    maps:get(<<"alarm_transition_id">>, Details)
                ),
                ?assertEqual(false, maps:get(<<"alarm_replayed">>, Details)),
                ?assertEqual(none, receive_alarm_log_transition_event(Id, 100))
            after
                gen_server:stop(Store)
            end
        end)
    end).

slow_storage_deadlines_preserve_transition() ->
    with_logging(fun() ->
        with_directory(fun(Path, Release) ->
            Parent = self(),
            Count = atomics:new(1, []),
            Hook = fun
                (before_sync) ->
                    case atomics:add_get(Count, 1, 1) of
                        1 ->
                            Parent ! {slow_sync_started, self()},
                            receive
                                continue ->
                                    Parent ! {slow_sync_completed, self()},
                                    ok
                            end;
                        _ ->
                            ok
                    end;
                (_) ->
                    ok
            end,
            Config = (maps:remove(io_timeout, config(Path, Release, Hook)))#{
                alarm_history_disk_limit => 1000000
            },
            {ok, Store} = opendsc_alarm_store:start_link(Config),
            try
                [] = await_query(100, 0),
                atomics:put(Count, 1, 0),
                Started = erlang:monotonic_time(millisecond),
                set_peer(Store, major),
                [#{transition_id := Id}] = opendsc_alarm_store:history(1),
                Worker =
                    receive
                        {slow_sync_started, Pid} -> Pid
                    after 3000 ->
                        error(no_slow_sync)
                    end,
                Log = receive_alarm_log_transition(Id, 5000),
                LogDelay = erlang:monotonic_time(millisecond) - Started,
                ?assertMatch(#{<<"event">> := <<"alarm.raised">>}, Log),
                ?assert(LogDelay >= 800 andalso LogDelay < 4500),
                ?assert(is_process_alive(Worker)),
                #{persistence := #{io_timeout := 300000}} = sys:get_state(Store),
                Worker ! continue,
                receive
                    {slow_sync_completed, Worker} -> ok
                after 3000 ->
                    error(slow_sync_did_not_recover)
                end,
                [#{transition_id := Id}] = await_query(300, 1),
                ?assertEqual(none, receive_alarm_log_transition_event(Id, 200))
            after
                gen_server:stop(Store)
            end
        end)
    end).

timed_out_write_logs_once_and_recovers() ->
    with_logging(fun() ->
        with_directory(fun(Path, Release) ->
            Parent = self(),
            Count = atomics:new(1, []),
            Hook = fun
                (before_sync) ->
                    case atomics:add_get(Count, 1, 1) of
                        1 ->
                            Parent ! {blocked_sync, self()},
                            receive
                                continue -> ok
                            end;
                        _ ->
                            ok
                    end;
                (_) ->
                    ok
            end,
            {ok, Store} = opendsc_alarm_store:start_link(config(Path, Release, Hook)),
            try
                [] = await_query(100, 0),
                set_peer(Store, major),
                [#{transition_id := Id}] = opendsc_alarm_store:history(1),
                receive
                    {blocked_sync, _} -> ok
                after 3000 -> error(no_sync)
                end,
                ?assertEqual(<<"alarm.raised">>, receive_alarm_log_transition_event(Id, 3000)),
                [_] = await_query(300, 1),
                ?assertEqual(none, receive_alarm_log_transition_event(Id, 200))
            after
                gen_server:stop(Store)
            end
        end)
    end).

config(Path, Release, Hook) ->
    #{
        alarm_history_limit => 2,
        alarm_history_disk_limit => 3,
        alarm_history_path => Path,
        alarm_history_release_root => Release,
        alarm_peers => [<<"peer-1">>],
        history_worker_hook => Hook,
        io_timeout => 1000
    }.

with_logging(Fun) ->
    Previous = logger:get_primary_config(),
    ok = logger:set_primary_config(level, all),
    ok = logger:add_handler(opendsc_history_capture, opendsc_capture_handler, #{
        level => all, config => #{owner => self()}
    }),
    try
        Fun()
    after
        ok = logger:remove_handler(opendsc_history_capture),
        ok = logger:set_primary_config(level, maps:get(level, Previous))
    end.

receive_alarm_log_transition(TransitionId, Timeout) ->
    Deadline = erlang:monotonic_time(millisecond) + Timeout,
    receive_alarm_log_transition_until(TransitionId, Deadline).

receive_alarm_log_transition_event(TransitionId, Timeout) ->
    case receive_alarm_log_transition(TransitionId, Timeout) of
        none -> none;
        Record -> maps:get(<<"event">>, Record)
    end.

receive_alarm_log_transition_until(TransitionId, Deadline) ->
    EncodedId = binary:encode_hex(TransitionId, lowercase),
    receive
        {json_log, Bytes} ->
            Record = json:decode(Bytes),
            case maps:get(<<"details">>, Record, #{}) of
                #{<<"alarm_transition_id">> := EncodedId} ->
                    Record;
                _ ->
                    receive_alarm_log_transition_until(TransitionId, Deadline)
            end
    after max(0, Deadline - erlang:monotonic_time(millisecond)) ->
        none
    end.

outage_retries_with_bounded_gap() ->
    with_directory(fun(Path, Release) ->
        Config = #{
            alarm_history_limit => 2,
            alarm_history_disk_limit => 4,
            alarm_history_path => Path,
            alarm_history_release_root => Release,
            alarm_peers => [<<"peer-1">>]
        },
        {ok, Store} = opendsc_alarm_store:start_link(Config),
        try
            [] = await_query(100, 0),
            Key = {peer_down, {peer, <<"peer-1">>}},
            set_peer(Store, major),
            [_] = await_query(100, 1),
            #{persistence := #{worker := Worker}} = sys:get_state(Store),
            exit(Worker, kill),
            await_worker_down(Store, 100),
            ok = opendsc_alarm_store:ack(Key, <<"operator">>),
            set_peer(Store, critical),
            gen_server:cast(
                Store,
                {alarm_event, {clear_alarm, {opendsc_alarm, peer_down, {peer, <<"peer-1">>}}}}
            ),
            ?assertEqual(
                {error, history_unavailable},
                opendsc_alarm_store:history_query(
                    #{from => 0, until => 16#7FFFFFFFFFFFFFFF, limit => 10}
                )
            ),
            [_, _, _] = await_query(300, 3),
            {ok, Page} = opendsc_alarm_store:history_query(
                #{from => 0, until => 16#7FFFFFFFFFFFFFFF, limit => 10}
            ),
            ?assertEqual(true, maps:get(history_incomplete, Page)),
            ?assertEqual([{2, 2}], maps:get(gaps, Page)),
            ?assertEqual(
                [changed, cleared],
                [maps:get(transition, Item) || Item <- opendsc_alarm_store:history(2)]
            )
        after
            gen_server:stop(Store)
        end
    end).

set_peer(Store, Severity) ->
    gen_server:cast(
        Store,
        {alarm_event,
            {set_alarm,
                {
                    {opendsc_alarm, peer_down, {peer, <<"peer-1">>}},
                    #{severity => Severity, details => #{}}
                }}}
    ),
    _ = opendsc_alarm_store:active(),
    ok.

await_worker_down(Store, Attempts) when Attempts > 0 ->
    case sys:get_state(Store) of
        #{persistence := #{worker := undefined}} ->
            ok;
        _ ->
            timer:sleep(10),
            await_worker_down(Store, Attempts - 1)
    end;
await_worker_down(_, 0) ->
    error(worker_shutdown_timeout).

await_query(Attempts, Count) when Attempts > 0 ->
    case
        opendsc_alarm_store:history_query(#{from => 0, until => 16#7FFFFFFFFFFFFFFF, limit => 10})
    of
        {ok, #{items := Items}} when length(Items) =:= Count -> Items;
        _ ->
            timer:sleep(20),
            await_query(Attempts - 1, Count)
    end;
await_query(0, _) ->
    error(history_query_timeout).

with_directory(Fun) ->
    Base = filename:join(
        "/tmp", "history-owner-" ++ binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16)))
    ),
    Release = filename:join(Base, "release"),
    Directory = filename:join(Base, "private"),
    Path = filename:join(Directory, "history"),
    ok = file:make_dir(Base),
    ok = file:change_mode(Base, 8#700),
    ok = file:make_dir(Release),
    ok = file:make_dir(Directory),
    ok = file:change_mode(Directory, 8#700),
    try
        Fun(Path, Release)
    after
        {ok, Names} = file:list_dir(Directory),
        lists:foreach(fun(Name) -> ok = file:delete(filename:join(Directory, Name)) end, Names),
        ok = file:del_dir(Directory),
        ok = file:del_dir(Release),
        ok = file:del_dir(Base)
    end.

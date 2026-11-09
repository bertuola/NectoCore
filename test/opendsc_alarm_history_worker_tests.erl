-module(opendsc_alarm_history_worker_tests).
-include_lib("eunit/include/eunit.hrl").

platform_test_() ->
    case os:type() of
        {unix, linux} ->
            [
                fun serialized_worker_reopens_history/0,
                fun replay_snapshot_is_started_on_reopen/0,
                fun blocked_replay_does_not_block_writer_and_stops_cleanly/0,
                fun compaction_releases_evicted_snapshot/0,
                fun killed_writer_is_reconciled/0,
                fun invalid_request_does_not_stop_writer/0,
                fun competing_writer_is_rejected/0,
                fun corrupt_history_is_preserved/0,
                fun owner_death_stops_writer/0,
                fun blocked_writer_is_killed_after_owner_death/0,
                fun retry_state_reconciles_killed_writer/0,
                fun retry_state_reconciles_killed_gap_writer/0
            ];
        _ ->
            [fun unsupported_platform_is_explicit/0]
    end.

replay_snapshot_is_started_on_reopen() ->
    with_directory(fun(Path, Release) ->
        {Pid, Monitor} = opendsc_alarm_history_worker:start(Path, Release, 2, 2),
        ?assertMatch({ready, _}, receive_ready(Pid)),
        ?assertMatch({ok, 1}, request(Pid, {append, record(1)})),
        ?assertEqual(ok, request(Pid, stop)),
        wait_down(Pid, Monitor),
        Parent = self(),
        Sink = fun(Bytes) ->
            Parent ! {replay_output, iolist_to_binary(Bytes)},
            ok
        end,
        {ReplayWriter, ReplayMonitor} = opendsc_alarm_history_worker:start_replaying_test(
            Path, Release, 2, 2, fun(_) -> ok end, Sink
        ),
        ?assertMatch({ready, #{replay := _}}, receive_ready(ReplayWriter)),
        receive
            {replay_output, Bytes} ->
                #{<<"details">> := Details} = json:decode(Bytes),
                ?assertEqual(true, maps:get(<<"alarm_replayed">>, Details))
        after 3000 -> error(no_replay)
        end,
        ?assertEqual(ok, request(ReplayWriter, stop)),
        wait_down(ReplayWriter, ReplayMonitor)
    end).

blocked_replay_does_not_block_writer_and_stops_cleanly() ->
    with_directory(fun(Path, Release) ->
        {Pid, Monitor} = opendsc_alarm_history_worker:start(Path, Release, 2, 3),
        ?assertMatch({ready, _}, receive_ready(Pid)),
        ?assertMatch({ok, 1}, request(Pid, {append, record(1)})),
        ?assertEqual(ok, request(Pid, stop)),
        wait_down(Pid, Monitor),
        Parent = self(),
        Sink = fun(_) ->
            Parent ! {replay_blocked, self()},
            receive
                release -> ok
            end
        end,
        {Writer, WriterMonitor} = opendsc_alarm_history_worker:start_replaying_test(
            Path, Release, 2, 3, fun(_) -> ok end, Sink
        ),
        {ready, #{replay := Replay}} = receive_ready(Writer),
        receive
            {replay_blocked, Replay} -> ok
        after 3000 -> error(no_replay)
        end,
        ReplayMonitor = monitor(process, Replay),
        ?assertEqual({ok, 2}, request(Writer, {append, record(2)})),
        ?assertMatch(
            {ok, #{items := [_, _]}},
            request(Writer, {query, #{from => 0, until => 10, limit => 10}, <<42:256>>})
        ),
        ?assertEqual(ok, request(Writer, stop)),
        wait_down(Writer, WriterMonitor),
        receive
            {'DOWN', ReplayMonitor, process, Replay, _} -> ok
        after 3000 -> error(replay_leaked)
        end
    end).

compaction_releases_evicted_snapshot() ->
    with_directory(fun(Path, Release) ->
        {Pid, Monitor} = opendsc_alarm_history_worker:start(Path, Release, 1, 1),
        ?assertMatch({ready, _}, receive_ready(Pid)),
        ?assertEqual({ok, 1}, request(Pid, {append, record(1)})),
        ?assertEqual(ok, request(Pid, stop)),
        wait_down(Pid, Monitor),
        Parent = self(),
        Calls = atomics:new(1, []),
        Sink = fun(Bytes) ->
            case atomics:add_get(Calls, 1, 1) of
                1 ->
                    Parent ! {replay_blocked, self()},
                    receive
                        release -> ok
                    end;
                _ ->
                    Parent ! {replay_output, iolist_to_binary(Bytes)},
                    ok
            end
        end,
        {Writer, WriterMonitor} = opendsc_alarm_history_worker:start_replaying_test(
            Path, Release, 1, 1, fun(_) -> ok end, Sink
        ),
        {ready, #{replay := OldReplay}} = receive_ready(Writer),
        receive
            {replay_blocked, OldReplay} -> ok
        after 3000 -> error(no_replay)
        end,
        OldMonitor = monitor(process, OldReplay),
        ?assertEqual({ok, 2}, request(Writer, {append, (record(2))#{transition_id => <<2:128>>}})),
        receive
            {'DOWN', OldMonitor, process, OldReplay, _} -> ok
        after 3000 -> error(old_snapshot_retained)
        end,
        receive
            {replay_output, Bytes} ->
                #{<<"details">> := Details} = json:decode(Bytes),
                ?assertEqual(
                    <<"00000000000000000000000000000002">>,
                    maps:get(<<"alarm_transition_id">>, Details)
                )
        after 3000 -> error(no_retained_replay)
        end,
        ?assertEqual(ok, request(Writer, stop)),
        wait_down(Writer, WriterMonitor)
    end).

unsupported_platform_is_explicit() ->
    {Pid, Monitor} = opendsc_alarm_history_worker:start("history", "release", 2, 2),
    ?assertEqual({error, unsupported_platform}, receive_ready(Pid)),
    wait_down(Pid, Monitor).

serialized_worker_reopens_history() ->
    with_directory(fun(Path, Release) ->
        {Pid, Monitor} = opendsc_alarm_history_worker:start(Path, Release, 2, 2),
        ?assertMatch({ready, #{last_sequence := undefined}}, receive_ready(Pid)),
        ?assertMatch({ok, 1}, request(Pid, {append, record(1)})),
        ?assertEqual(ok, request(Pid, {gap, 2, 4})),
        ?assertMatch({ok, 5}, request(Pid, {append, record(5)})),
        ?assertMatch(
            {ok, #{history_incomplete := true, gaps := [{2, 4}]}},
            request(Pid, {query, #{from => 0, until => 10, limit => 10}, <<42:256>>})
        ),
        ?assertEqual(ok, request(Pid, stop)),
        wait_down(Pid, Monitor),
        {Reopened, NextMonitor} = opendsc_alarm_history_worker:start(Path, Release, 2, 2),
        ?assertMatch(
            {ready, #{last_sequence := 5, history := [_, _]}},
            receive_ready(Reopened)
        ),
        ?assertEqual(ok, request(Reopened, stop)),
        wait_down(Reopened, NextMonitor)
    end).

killed_writer_is_reconciled() ->
    with_directory(fun(Path, Release) ->
        Parent = self(),
        Hook = fun
            (before_sync) ->
                Parent ! {blocked, self()},
                receive
                    continue -> ok
                end;
            (_) ->
                ok
        end,
        {Pid, Monitor} = opendsc_alarm_history_worker:start_test(Path, Release, 2, 2, Hook),
        ?assertMatch({ready, _}, receive_ready(Pid)),
        opendsc_alarm_history_worker:request(Pid, make_ref(), {append, record(1)}),
        receive
            {blocked, Pid} -> ok
        after 5000 -> error(worker_timeout)
        end,
        exit(Pid, kill),
        wait_down(Pid, Monitor),
        {Reopened, NextMonitor} = opendsc_alarm_history_worker:start(Path, Release, 2, 2),
        ?assertMatch({ready, #{last_sequence := 1}}, receive_ready(Reopened)),
        ?assertEqual(
            {ok, already_durable},
            request(Reopened, {reconcile_append, 1, record(1)})
        ),
        ?assertMatch({ok, 2}, request(Reopened, {append, record(2)})),
        ?assertEqual(ok, request(Reopened, stop)),
        wait_down(Reopened, NextMonitor)
    end).

invalid_request_does_not_stop_writer() ->
    with_directory(fun(Path, Release) ->
        {Pid, Monitor} = opendsc_alarm_history_worker:start(Path, Release, 2, 2),
        ?assertMatch({ready, _}, receive_ready(Pid)),
        ?assertEqual({error, invalid_record}, request(Pid, {append, #{}})),
        ?assertEqual({error, invalid_request}, request(Pid, unknown)),
        ?assertEqual({error, invalid_query}, request(Pid, {query, #{}, <<42:256>>})),
        ?assertMatch({ok, 1}, request(Pid, {append, record(1)})),
        ?assertEqual(ok, request(Pid, stop)),
        wait_down(Pid, Monitor)
    end).

competing_writer_is_rejected() ->
    with_directory(fun(Path, Release) ->
        {Pid, Monitor} = opendsc_alarm_history_worker:start(Path, Release, 2, 2),
        ?assertMatch({ready, _}, receive_ready(Pid)),
        {Competitor, CompetitorMonitor} =
            opendsc_alarm_history_worker:start(Path, Release, 2, 2),
        ?assertEqual({error, history_writer_busy}, receive_ready(Competitor)),
        wait_down(Competitor, CompetitorMonitor),
        ?assertEqual({ok, 1}, request(Pid, {append, record(1)})),
        ?assertEqual(ok, request(Pid, stop)),
        wait_down(Pid, Monitor)
    end).

corrupt_history_is_preserved() ->
    with_directory(fun(Path, Release) ->
        ok = file:write_file(Path, <<"damaged">>),
        ok = file:change_mode(Path, 8#600),
        {Pid, Monitor} = opendsc_alarm_history_worker:start(Path, Release, 2, 2),
        ?assertMatch({error, {history_unavailable, _}}, receive_ready(Pid)),
        wait_down(Pid, Monitor),
        ?assertEqual({ok, <<"damaged">>}, file:read_file(Path))
    end).

owner_death_stops_writer() ->
    with_directory(fun(Path, Release) ->
        Parent = self(),
        Owner = spawn(fun() ->
            {Pid, _} = opendsc_alarm_history_worker:start(Path, Release, 2, 2),
            ?assertMatch({ready, _}, receive_ready(Pid)),
            Parent ! {started, Pid},
            receive
                stop -> ok
            end
        end),
        Pid =
            receive
                {started, Worker} -> Worker
            after 5000 -> error(worker_timeout)
            end,
        Monitor = monitor(process, Pid),
        Owner ! stop,
        wait_down(Pid, Monitor)
    end).

blocked_writer_is_killed_after_owner_death() ->
    with_directory(fun(Path, Release) ->
        Parent = self(),
        Hook = fun
            (before_sync) ->
                Parent ! {blocked, self()},
                receive
                    continue -> ok
                end;
            (_) ->
                ok
        end,
        Owner = spawn(fun() ->
            {Pid, _} = opendsc_alarm_history_worker:start_test(Path, Release, 2, 2, Hook),
            ?assertMatch({ready, _}, receive_ready(Pid)),
            opendsc_alarm_history_worker:request(Pid, make_ref(), {append, record(1)}),
            receive
                stop -> ok
            end
        end),
        Pid =
            receive
                {blocked, Worker} -> Worker
            after 5000 -> error(worker_timeout)
            end,
        Monitor = monitor(process, Pid),
        OwnerMonitor = monitor(process, Owner),
        exit(Owner, kill),
        wait_down(Owner, OwnerMonitor),
        wait_down(Pid, Monitor),
        {Reopened, NextMonitor} = opendsc_alarm_history_worker:start(Path, Release, 2, 2),
        ?assertMatch({ready, #{last_sequence := 1}}, receive_ready(Reopened)),
        ?assertEqual(
            {ok, already_durable},
            request(Reopened, {reconcile_append, 1, record(1)})
        ),
        ?assertEqual(ok, request(Reopened, stop)),
        wait_down(Reopened, NextMonitor)
    end).

retry_state_reconciles_killed_writer() ->
    with_directory(fun(Path, Release) ->
        Parent = self(),
        Hook = fun
            (before_sync) ->
                Parent ! {blocked_retry, self()},
                receive
                    continue -> ok
                end;
            (_) ->
                ok
        end,
        {Pid, Monitor} = opendsc_alarm_history_worker:start_test(Path, Release, 1, 3, Hook),
        ?assertMatch({ready, #{last_sequence := undefined}}, receive_ready(Pid)),
        {ok, S0} = opendsc_alarm_history_retry:new(1, undefined),
        {ok, S1, none} = opendsc_alarm_history_retry:enqueue(S0, record(1)),
        {Command, S2} = opendsc_alarm_history_retry:next(S1),
        opendsc_alarm_history_worker:request(Pid, make_ref(), Command),
        receive
            {blocked_retry, Pid} -> ok
        after 5000 -> error(worker_timeout)
        end,
        {ok, S3, none} = opendsc_alarm_history_retry:enqueue(S2, record(2)),
        {ok, S4, {dropped, Dropped}} = opendsc_alarm_history_retry:enqueue(S3, record(3)),
        ?assertEqual(record(2), Dropped),
        exit(Pid, kill),
        wait_down(Pid, Monitor),
        {NextPid, NextMonitor} = opendsc_alarm_history_worker:start(Path, Release, 1, 3),
        ?assertMatch({ready, #{last_sequence := 1}}, receive_ready(NextPid)),
        {Reconcile, S5} = opendsc_alarm_history_retry:next(
            opendsc_alarm_history_retry:uncertain(S4)
        ),
        {ok, S6} = opendsc_alarm_history_retry:resolve(S5, request(NextPid, Reconcile)),
        {Gap, S7} = opendsc_alarm_history_retry:next(S6),
        {ok, S8} = opendsc_alarm_history_retry:resolve(S7, request(NextPid, Gap)),
        {Append, S9} = opendsc_alarm_history_retry:next(S8),
        {ok, S10} = opendsc_alarm_history_retry:resolve(S9, request(NextPid, Append)),
        ?assertEqual(empty, opendsc_alarm_history_retry:next(S10)),
        ?assertMatch(
            {ok, #{history_incomplete := true, gaps := [{2, 2}], items := [_, _]}},
            request(NextPid, {query, #{from => 0, until => 10, limit => 10}, <<42:256>>})
        ),
        ?assertEqual(ok, request(NextPid, stop)),
        wait_down(NextPid, NextMonitor)
    end).

retry_state_reconciles_killed_gap_writer() ->
    with_directory(fun(Path, Release) ->
        {Initial, InitialMonitor} = opendsc_alarm_history_worker:start(Path, Release, 1, 3),
        ?assertMatch({ready, _}, receive_ready(Initial)),
        ?assertEqual({ok, 1}, request(Initial, {append, record(1)})),
        ?assertEqual(ok, request(Initial, stop)),
        wait_down(Initial, InitialMonitor),
        Parent = self(),
        Hook = fun
            (before_sync) ->
                Parent ! {blocked_gap, self()},
                receive
                    continue -> ok
                end;
            (_) ->
                ok
        end,
        {Pid, Monitor} = opendsc_alarm_history_worker:start_test(Path, Release, 1, 3, Hook),
        ?assertMatch({ready, #{last_sequence := 1}}, receive_ready(Pid)),
        {ok, S0} = opendsc_alarm_history_retry:new(1, 1),
        {ok, S1, none} = opendsc_alarm_history_retry:enqueue(S0, record(2)),
        {ok, S2, {dropped, _}} = opendsc_alarm_history_retry:enqueue(S1, record(3)),
        {Gap, S3} = opendsc_alarm_history_retry:next(S2),
        opendsc_alarm_history_worker:request(Pid, make_ref(), Gap),
        receive
            {blocked_gap, Pid} -> ok
        after 5000 -> error(worker_timeout)
        end,
        exit(Pid, kill),
        wait_down(Pid, Monitor),
        {NextPid, NextMonitor} = opendsc_alarm_history_worker:start(Path, Release, 1, 3),
        ?assertMatch({ready, #{last_sequence := 2}}, receive_ready(NextPid)),
        {Reconcile, S4} = opendsc_alarm_history_retry:next(
            opendsc_alarm_history_retry:uncertain(S3)
        ),
        {ok, S5} = opendsc_alarm_history_retry:resolve(S4, request(NextPid, Reconcile)),
        {Append, S6} = opendsc_alarm_history_retry:next(S5),
        {ok, S7} = opendsc_alarm_history_retry:resolve(S6, request(NextPid, Append)),
        ?assertEqual(empty, opendsc_alarm_history_retry:next(S7)),
        ?assertMatch(
            {ok, #{history_incomplete := true, gaps := [{2, 2}], items := [_, _]}},
            request(NextPid, {query, #{from => 0, until => 10, limit => 10}, <<42:256>>})
        ),
        ?assertEqual(ok, request(NextPid, stop)),
        wait_down(NextPid, NextMonitor)
    end).

receive_ready(Pid) ->
    receive
        {history_worker, Pid, Result} -> Result
    after 5000 -> error(worker_timeout)
    end.

request(Pid, Command) ->
    Ref = make_ref(),
    opendsc_alarm_history_worker:request(Pid, Ref, Command),
    receive
        {history_worker, Pid, Ref, Result} -> Result
    after 5000 -> error(worker_timeout)
    end.

wait_down(Pid, Monitor) ->
    receive
        {'DOWN', Monitor, process, Pid, _} -> ok
    after 5000 -> error(worker_timeout)
    end.

record(Time) ->
    #{
        transition => raised,
        alarm => #{
            key => {peer_down, {peer, <<"peer-1">>}},
            severity => major,
            event_type => communicationsAlarm,
            probable_cause => peer_unavailable,
            specific_problem => <<"Peer down">>,
            details => #{},
            first_raised => Time,
            last_changed => Time,
            cleared_at => undefined
        }
    }.

with_directory(Fun) ->
    Base = filename:join(
        "/tmp", "history-worker-" ++ binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16)))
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

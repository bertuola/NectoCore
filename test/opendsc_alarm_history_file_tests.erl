-module(opendsc_alarm_history_file_tests).
-include_lib("eunit/include/eunit.hrl").

platform_test_() ->
    case os:type() of
        {unix, linux} ->
            [
                fun initialize_and_reopen/0,
                fun existing_file_is_preserved/0,
                fun create_failures_do_not_replace_history/0,
                fun creation_link_crash_is_reconciled/0,
                fun bounded_append_survives_reopen/0,
                fun invalid_limits_and_corrupt_history_fail_safely/0,
                fun uncertain_append_is_explicit/0,
                fun reopening_requires_sync/0,
                fun uncertain_append_reconciles_without_duplication/0,
                fun outage_gap_survives_reopen_and_expires/0,
                fun uncertain_gap_reconciles_without_duplication/0,
                fun adjacent_gaps_remain_bounded/0,
                fun reconciliation_requires_sync/0,
                fun torn_uncertain_append_is_preserved/0,
                fun reconciles_gap_coalesced_by_lower_limit/0
            ];
        _ ->
            [
                ?_assertEqual(
                    {error, unsupported_platform},
                    opendsc_alarm_history_file:initialize("history", "release")
                )
            ]
    end.

initialize_and_reopen() ->
    with_directory(fun(Path, Release, _) ->
        {ok, Incarnation} = opendsc_alarm_history_file:initialize(Path, Release),
        ?assertEqual(16, byte_size(Incarnation)),
        {ok, File} = file:open(Path, [read, raw, binary]),
        try
            {ok, State} = opendsc_alarm_history_scan:scan(File, 1),
            ?assertEqual(Incarnation, maps:get(incarnation, State)),
            ?assertEqual(0, maps:get(count, State))
        after
            ok = file:close(File)
        end,
        ?assertEqual(ok, opendsc_alarm_history_path:validate(Path, Release))
    end).

existing_file_is_preserved() ->
    with_directory(fun(Path, Release, _) ->
        ok = file:write_file(Path, <<"existing private history">>),
        ok = file:change_mode(Path, 8#600),
        ?assertEqual({error, eexist}, opendsc_alarm_history_file:initialize(Path, Release)),
        ?assertEqual({ok, <<"existing private history">>}, file:read_file(Path))
    end).

create_failures_do_not_replace_history() ->
    lists:foreach(
        fun(Stage) ->
            with_directory(fun(Path, Release, _) ->
                Hook = fun
                    (Current) when Current =:= Stage -> {error, injected};
                    (_) -> ok
                end,
                ?assertMatch(
                    {error, _},
                    opendsc_alarm_history_file:initialize_test(Path, Release, Hook)
                ),
                ?assertEqual({error, enoent}, file:read_file(Path))
            end)
        end,
        [before_write, before_file_sync, before_link]
    ),
    with_directory(fun(Path, Release, _) ->
        Hook = fun
            (before_link) ->
                ok = file:write_file(Path, <<"concurrent file">>),
                ok = file:change_mode(Path, 8#600),
                ok;
            (_) ->
                ok
        end,
        ?assertMatch({error, _}, opendsc_alarm_history_file:initialize_test(Path, Release, Hook)),
        ?assertEqual({ok, <<"concurrent file">>}, file:read_file(Path))
    end).

creation_link_crash_is_reconciled() ->
    with_directory(fun(Path, Release, Directory) ->
        Parent = self(),
        {Pid, Ref} = spawn_monitor(fun() ->
            Hook = fun
                (before_directory_sync) ->
                    Parent ! {reached, self()},
                    receive
                        continue -> ok
                    end;
                (_) ->
                    ok
            end,
            opendsc_alarm_history_file:initialize_test(Path, Release, Hook)
        end),
        receive
            {reached, Pid} -> ok;
            {'DOWN', Ref, process, Pid, Reason} -> error({worker_failed, Reason})
        after 2000 -> error(stage_timeout)
        end,
        exit(Pid, kill),
        receive
            {'DOWN', Ref, process, Pid, killed} -> ok
        after 5000 -> error(kill_timeout)
        end,
        ?assertEqual({ok, recovered}, opendsc_alarm_history_file:recover_create(Path, Release)),
        ?assertEqual(ok, opendsc_alarm_history_path:validate(Path, Release)),
        {ok, Names} = file:list_dir(Directory),
        ?assertEqual(["history"], Names)
    end).

bounded_append_survives_reopen() ->
    with_directory(fun(Path, Release, _) ->
        {ok, Initial} = opendsc_alarm_history_file:open(Path, Release, 2, 2),
        {ok, One} = opendsc_alarm_history_file:append(Initial, record(1)),
        {ok, Two} = opendsc_alarm_history_file:append(One, record(2)),
        {ok, Three} = opendsc_alarm_history_file:append(Two, record(3)),
        ok = opendsc_alarm_history_file:close(Three),
        {ok, Reopened} = opendsc_alarm_history_file:open(Path, Release, 2, 2),
        try
            {ok, Page} = opendsc_alarm_history_file:query(
                Reopened, #{from => 0, until => 10, limit => 10}, <<42:256>>
            ),
            Items = maps:get(items, Page),
            ?assertEqual([2, 3], [maps:get(last_changed, maps:get(alarm, I)) || I <- Items]),
            ?assertEqual(false, maps:get(history_incomplete, Page)),
            lists:foreach(
                fun(#{alarm := Alarm}) ->
                    ?assertNot(maps:is_key(operator, Alarm)),
                    ?assertNot(maps:is_key(acknowledged, Alarm))
                end,
                Items
            )
        after
            ok = opendsc_alarm_history_file:close(Reopened)
        end
    end).

invalid_limits_and_corrupt_history_fail_safely() ->
    with_directory(fun(Path, Release, _) ->
        ?assertEqual({error, invalid_limit}, opendsc_alarm_history_file:open(Path, Release, 3, 2)),
        ok = file:write_file(Path, <<"truncated">>),
        ok = file:change_mode(Path, 8#600),
        ?assertMatch({error, _}, opendsc_alarm_history_file:open(Path, Release, 2, 2)),
        ?assertEqual({ok, <<"truncated">>}, file:read_file(Path))
    end).

uncertain_append_is_explicit() ->
    with_directory(fun(Path, Release, _) ->
        {ok, State} = opendsc_alarm_history_file:open(Path, Release, 2, 2),
        Hook = fun
            (before_sync) -> {error, injected};
            (_) -> ok
        end,
        ?assertEqual(
            {error, {uncertain_append, 1, injected}},
            opendsc_alarm_history_file:append_test(State, record(1), Hook)
        ),
        {ok, Reopened} = opendsc_alarm_history_file:open(Path, Release, 2, 2),
        try
            {ok, Page} = opendsc_alarm_history_file:query(
                Reopened, #{from => 0, until => 10, limit => 10}, <<42:256>>
            ),
            ?assertEqual(1, length(maps:get(items, Page)))
        after
            ok = opendsc_alarm_history_file:close(Reopened)
        end
    end).

reopening_requires_sync() ->
    with_directory(fun(Path, Release, _) ->
        {ok, State} = opendsc_alarm_history_file:open(Path, Release, 2, 2),
        ?assertMatch(
            {error, {uncertain_append, 1, injected}},
            opendsc_alarm_history_file:append_test(State, record(1), fun
                (before_sync) -> {error, injected};
                (_) -> ok
            end)
        ),
        {ok, Original} = file:read_file(Path),
        ?assertMatch(
            {error, {history_sync, injected}},
            opendsc_alarm_history_file:open_test(Path, Release, 2, 2, fun
                (before_open_sync) -> {error, injected};
                (_) -> ok
            end)
        ),
        ?assertEqual({ok, Original}, file:read_file(Path)),
        Parent = self(),
        {ok, Reopened} = opendsc_alarm_history_file:open_test(Path, Release, 2, 2, fun
            (before_open_sync) ->
                Parent ! open_sync,
                ok;
            (_) ->
                ok
        end),
        receive
            open_sync -> ok
        after 1000 -> error(no_open_sync)
        end,
        ?assertEqual(1, length(opendsc_alarm_history_file:loaded(Reopened))),
        ok = opendsc_alarm_history_file:close(Reopened)
    end).

uncertain_append_reconciles_without_duplication() ->
    with_directory(fun(Path, Release, _) ->
        {ok, State} = opendsc_alarm_history_file:open(Path, Release, 2, 2),
        Hook = fun
            (before_sync) -> {error, injected};
            (_) -> ok
        end,
        ?assertMatch(
            {error, {uncertain_append, 1, _}},
            opendsc_alarm_history_file:append_test(State, record(1), Hook)
        ),
        {ok, Reopened} = opendsc_alarm_history_file:open(Path, Release, 2, 2),
        ?assertEqual(
            {ok, already_durable},
            opendsc_alarm_history_file:reconcile_append(Reopened, 1, record(1))
        ),
        ?assertEqual(
            {error, sequence_conflict},
            opendsc_alarm_history_file:reconcile_append(Reopened, 1, record(2))
        ),
        ?assertEqual(
            {ok, not_written},
            opendsc_alarm_history_file:reconcile_append(Reopened, 2, record(2))
        ),
        ?assertEqual(
            {error, invalid_record},
            opendsc_alarm_history_file:reconcile_append(Reopened, 2, record(1 bsl 64))
        ),
        {ok, Next} = opendsc_alarm_history_file:append(Reopened, record(2)),
        {ok, Page} = opendsc_alarm_history_file:query(
            Next, #{from => 0, until => 10, limit => 10}, <<42:256>>
        ),
        ?assertEqual(2, length(maps:get(items, Page))),
        ok = opendsc_alarm_history_file:close(Next)
    end).

outage_gap_survives_reopen_and_expires() ->
    with_directory(fun(Path, Release, _) ->
        {ok, State} = opendsc_alarm_history_file:open(Path, Release, 2, 2),
        {ok, One} = opendsc_alarm_history_file:append(State, record(1)),
        ?assertEqual({error, invalid_gap}, opendsc_alarm_history_file:append_gap(One, 3, 4)),
        {ok, Gapped} = opendsc_alarm_history_file:append_gap(One, 2, 4),
        ok = opendsc_alarm_history_file:close(Gapped),
        {ok, Reopened} = opendsc_alarm_history_file:open(Path, Release, 2, 2),
        {ok, Five} = opendsc_alarm_history_file:append(Reopened, record(5)),
        {ok, Page} = opendsc_alarm_history_file:query(
            Five, #{from => 100, until => 200, limit => 1}, <<42:256>>
        ),
        ?assertEqual(true, maps:get(history_incomplete, Page)),
        ?assertEqual([{2, 4}], maps:get(gaps, Page)),
        {ok, Six} = opendsc_alarm_history_file:append(Five, record(6)),
        {ok, AfterRetention} = opendsc_alarm_history_file:query(
            Six, #{from => 0, until => 10, limit => 10}, <<42:256>>
        ),
        ?assertEqual(false, maps:get(history_incomplete, AfterRetention)),
        ?assertEqual([], maps:get(gaps, AfterRetention)),
        ok = opendsc_alarm_history_file:close(Six)
    end).

uncertain_gap_reconciles_without_duplication() ->
    with_directory(fun(Path, Release, _) ->
        {ok, State} = opendsc_alarm_history_file:open(Path, Release, 2, 2),
        {ok, One} = opendsc_alarm_history_file:append(State, record(1)),
        Hook = fun
            (before_sync) -> {error, injected};
            (_) -> ok
        end,
        ?assertMatch(
            {error, {uncertain_gap, 2, 4, _}},
            opendsc_alarm_history_file:append_gap_test(One, 2, 4, Hook)
        ),
        {ok, Reopened} = opendsc_alarm_history_file:open(Path, Release, 2, 2),
        ?assertEqual(
            {ok, already_durable},
            opendsc_alarm_history_file:reconcile_gap(Reopened, 2, 4)
        ),
        ?assertEqual(
            {error, sequence_conflict},
            opendsc_alarm_history_file:reconcile_gap(Reopened, 2, 3)
        ),
        ?assertEqual(
            {ok, not_written},
            opendsc_alarm_history_file:reconcile_gap(Reopened, 5, 6)
        ),
        ?assertEqual(
            {error, invalid_gap},
            opendsc_alarm_history_file:reconcile_gap(Reopened, 5, 1 bsl 64)
        ),
        ok = opendsc_alarm_history_file:close(Reopened)
    end).

adjacent_gaps_remain_bounded() ->
    with_directory(fun(Path, Release, _) ->
        {ok, State} = opendsc_alarm_history_file:open(Path, Release, 2, 2),
        {ok, One} = opendsc_alarm_history_file:append(State, record(1)),
        Final = lists:foldl(
            fun(N, Current) ->
                {ok, Next} = opendsc_alarm_history_file:append_gap(Current, N, N),
                Next
            end,
            One,
            lists:seq(2, 20)
        ),
        {ok, Page} = opendsc_alarm_history_file:query(
            Final, #{from => 0, until => 10, limit => 10}, <<42:256>>
        ),
        ?assertEqual([{2, 20}], maps:get(gaps, Page)),
        {ok, Bytes} = file:read_file(Path),
        ?assert(byte_size(Bytes) < 1024),
        ok = opendsc_alarm_history_file:close(Final)
    end).

reconciliation_requires_sync() ->
    with_directory(fun(Path, Release, _) ->
        {ok, State} = opendsc_alarm_history_file:open(Path, Release, 2, 2),
        {ok, One} = opendsc_alarm_history_file:append(State, record(1)),
        {ok, Gapped} = opendsc_alarm_history_file:append_gap(One, 2, 3),
        ok = opendsc_alarm_history_file:close(Gapped),
        ?assertMatch(
            {error, {history_sync, _}},
            opendsc_alarm_history_file:reconcile_append(One, 1, record(1))
        ),
        ?assertMatch(
            {error, {history_sync, _}},
            opendsc_alarm_history_file:reconcile_gap(Gapped, 2, 3)
        )
    end).

torn_uncertain_append_is_preserved() ->
    with_directory(fun(Path, Release, _) ->
        {ok, State} = opendsc_alarm_history_file:open(Path, Release, 2, 2),
        Hook = fun
            (before_sync) ->
                {ok, File} = file:open(Path, [read, write, raw, binary]),
                {ok, _} = file:position(File, {eof, -2}),
                ok = file:truncate(File),
                ok = file:close(File),
                {error, injected};
            (_) ->
                ok
        end,
        ?assertMatch(
            {error, {uncertain_append, 1, _}},
            opendsc_alarm_history_file:append_test(State, record(1), Hook)
        ),
        {ok, Damaged} = file:read_file(Path),
        ?assertMatch(
            {error, {history_unavailable, _}},
            opendsc_alarm_history_file:open(Path, Release, 2, 2)
        ),
        ?assertEqual({ok, Damaged}, file:read_file(Path))
    end).

reconciles_gap_coalesced_by_lower_limit() ->
    with_directory(fun(Path, Release, _) ->
        {ok, Initial} = opendsc_alarm_history_file:open(Path, Release, 1, 3),
        {ok, One} = opendsc_alarm_history_file:append(Initial, record(1)),
        {ok, Two} = opendsc_alarm_history_file:append(One, record(2)),
        {ok, Three} = opendsc_alarm_history_file:append(Two, record(3)),
        {ok, Gap} = opendsc_alarm_history_file:append_gap(Three, 4, 4),
        Hook = fun
            (before_sync) -> {error, injected};
            (_) -> ok
        end,
        ?assertMatch(
            {error, {uncertain_gap, 5, 5, _}},
            opendsc_alarm_history_file:append_gap_test(Gap, 5, 5, Hook)
        ),
        {ok, Reopened} = opendsc_alarm_history_file:open(Path, Release, 1, 2),
        ?assertEqual(
            {ok, already_durable},
            opendsc_alarm_history_file:reconcile_gap(Reopened, 5, 5)
        ),
        ok = opendsc_alarm_history_file:close(Reopened)
    end).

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
            cleared_at => undefined,
            acknowledged => true,
            operator => <<"operator-private">>
        }
    }.

with_directory(Fun) ->
    Base = filename:join(
        "/tmp", "history-file-" ++ binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16)))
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
        Fun(Path, Release, Directory)
    after
        {ok, Names} = file:list_dir(Directory),
        lists:foreach(fun(Name) -> ok = file:delete(filename:join(Directory, Name)) end, Names),
        ok = file:del_dir(Directory),
        ok = file:del_dir(Release),
        ok = file:del_dir(Base)
    end.

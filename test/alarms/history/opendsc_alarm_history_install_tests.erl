-module(opendsc_alarm_history_install_tests).
-include_lib("eunit/include/eunit.hrl").

platform_test_() ->
    case os:type() of
        {unix, linux} ->
            [
                fun successful_replacement/0,
                fun failures_before_rename_preserve_original/0,
                fun uncertain_directory_sync_preserves_backup/0,
                fun interrupted_replacement_is_reconciled/0,
                fun uncommitted_temp_and_hardlink_are_reconciled/0,
                fun uncommitted_temp_without_backup_is_reconciled/0,
                fun worker_crash_windows_are_reconciled/0,
                fun damaged_current_is_not_overwritten_during_recovery/0,
                fun incompatible_current_is_not_overwritten_during_recovery/0,
                fun changed_target_is_not_overwritten/0,
                fun corrupt_input_is_not_overwritten/0
            ];
        _ ->
            [
                ?_assertEqual(
                    {error, unsupported_platform},
                    opendsc_alarm_history_install:replace("history", "release", 1)
                )
            ]
    end.

successful_replacement() ->
    with_history([frame(1), frame(2), frame(3)], fun(Path, Release, Directory) ->
        ?assertEqual({ok, 2}, opendsc_alarm_history_install:replace(Path, Release, 2)),
        {ok, File} = file:open(Path, [read, raw, binary]),
        try
            {ok, State} = opendsc_alarm_history_scan:scan(File, 2),
            ?assertEqual([2, 3], [Seq || {Seq, _} <- maps:get(window, State)])
        after
            ok = file:close(File)
        end,
        ?assertEqual(["history"], files(Directory))
    end).

failures_before_rename_preserve_original() ->
    lists:foreach(
        fun(Stage) ->
            with_history([frame(1), frame(2)], fun(Path, Release, Directory) ->
                {ok, Before} = file:read_file(Path),
                Hook = fun
                    (Current) when Current =:= Stage -> {error, injected};
                    (_) -> ok
                end,
                ?assertMatch(
                    {error, _},
                    opendsc_alarm_history_install:replace_test(Path, Release, 1, Hook)
                ),
                ?assertEqual({ok, Before}, file:read_file(Path)),
                ?assertEqual(["history"], files(Directory))
            end)
        end,
        [
            before_copy,
            before_validate,
            before_file_sync,
            before_backup_link,
            before_backup_sync,
            before_rename
        ]
    ).

uncertain_directory_sync_preserves_backup() ->
    with_history([frame(1), frame(2)], fun(Path, Release, Directory) ->
        {ok, Before} = file:read_file(Path),
        Hook = fun
            (before_install_sync) -> {error, injected};
            (_) -> ok
        end,
        {error, {durability_unknown, injected, Backup}} =
            opendsc_alarm_history_install:replace_test(Path, Release, 1, Hook),
        ?assertEqual({ok, Before}, file:read_file(Backup)),
        ?assertEqual(2, length(files(Directory)))
    end).

interrupted_replacement_is_reconciled() ->
    with_history([frame(1), frame(2)], fun(Path, Release, Directory) ->
        {ok, Before} = file:read_file(Path),
        Hook = fun
            (before_install_sync) -> {error, injected};
            (_) -> ok
        end,
        {error, {durability_unknown, injected, _}} =
            opendsc_alarm_history_install:replace_test(Path, Release, 1, Hook),
        ?assertEqual({ok, recovered}, opendsc_alarm_history_install:recover(Path, Release)),
        ?assertEqual({ok, Before}, file:read_file(Path)),
        ?assertEqual(["history"], files(Directory)),
        ?assertEqual({ok, clean}, opendsc_alarm_history_install:recover(Path, Release))
    end).

uncommitted_temp_and_hardlink_are_reconciled() ->
    with_history([frame(1), frame(2)], fun(Path, Release, Directory) ->
        {Temp, Backup} = opendsc_alarm_history_install:artifact_paths_test(Path),
        {ok, Before} = file:read_file(Path),
        ok = file:write_file(Temp, <<"incomplete temporary">>),
        ok = file:change_mode(Temp, 8#600),
        ok = file:make_link(Path, Backup),
        ?assertEqual({ok, recovered}, opendsc_alarm_history_install:recover(Path, Release)),
        ?assertEqual({ok, Before}, file:read_file(Path)),
        ?assertEqual(["history"], files(Directory))
    end).

uncommitted_temp_without_backup_is_reconciled() ->
    with_history([frame(1)], fun(Path, Release, Directory) ->
        {Temp, _} = opendsc_alarm_history_install:artifact_paths_test(Path),
        {ok, Before} = file:read_file(Path),
        ok = file:write_file(Temp, <<"incomplete temporary">>),
        ok = file:change_mode(Temp, 8#600),
        ?assertEqual({ok, recovered}, opendsc_alarm_history_install:recover(Path, Release)),
        ?assertEqual({ok, Before}, file:read_file(Path)),
        ?assertEqual(["history"], files(Directory))
    end).

worker_crash_windows_are_reconciled() ->
    lists:foreach(
        fun(Stage) ->
            with_history([frame(1), frame(2)], fun(Path, Release, Directory) ->
                {ok, Before} = file:read_file(Path),
                Parent = self(),
                {Pid, Ref} = spawn_monitor(fun() ->
                    Hook = fun
                        (Current) when Current =:= Stage ->
                            Parent ! {reached, self()},
                            receive
                                continue -> ok
                            end;
                        (_) ->
                            ok
                    end,
                    opendsc_alarm_history_install:replace_test(Path, Release, 1, Hook)
                end),
                receive
                    {reached, Pid} -> ok
                after 5000 -> error({stage_timeout, Stage})
                end,
                exit(Pid, kill),
                receive
                    {'DOWN', Ref, process, Pid, killed} -> ok
                after 5000 -> error({kill_timeout, Stage})
                end,
                ?assertEqual({ok, recovered}, opendsc_alarm_history_install:recover(Path, Release)),
                ?assertEqual({ok, Before}, file:read_file(Path)),
                ?assertEqual(["history"], files(Directory))
            end)
        end,
        [before_copy, before_rename, before_install_sync]
    ).

damaged_current_is_not_overwritten_during_recovery() ->
    with_history([frame(1), frame(2)], fun(Path, Release, _Directory) ->
        Hook = fun
            (before_install_sync) -> {error, injected};
            (_) -> ok
        end,
        {error, {durability_unknown, injected, Backup}} =
            opendsc_alarm_history_install:replace_test(Path, Release, 1, Hook),
        {ok, Original} = file:read_file(Backup),
        ok = file:write_file(Path, <<"damaged">>),
        ?assertMatch({error, _}, opendsc_alarm_history_install:recover(Path, Release)),
        ?assertEqual({ok, <<"damaged">>}, file:read_file(Path)),
        ?assertEqual({ok, Original}, file:read_file(Backup))
    end).

incompatible_current_is_not_overwritten_during_recovery() ->
    with_history([frame(1), frame(2)], fun(Path, Release, _Directory) ->
        Hook = fun
            (before_install_sync) -> {error, injected};
            (_) -> ok
        end,
        {error, {durability_unknown, injected, Backup}} =
            opendsc_alarm_history_install:replace_test(Path, Release, 1, Hook),
        {ok, Original} = file:read_file(Backup),
        Changed = [<<"OpenDSC alarm history", 0, 1, 7:128>>, frame(2, 500)],
        ok = file:write_file(Path, Changed),
        ?assertEqual(
            {error, incompatible_recovery_history},
            opendsc_alarm_history_install:recover(Path, Release)
        ),
        ?assertEqual({ok, iolist_to_binary(Changed)}, file:read_file(Path)),
        ?assertEqual({ok, Original}, file:read_file(Backup))
    end).

changed_target_is_not_overwritten() ->
    with_history([frame(1), frame(2)], fun(Path, Release, Directory) ->
        Hook = fun
            (before_rename) ->
                ok = file:rename(Path, Path ++ ".displaced"),
                ok = file:write_file(Path, <<"new-owner-data">>),
                ok = file:change_mode(Path, 8#600),
                ok;
            (_) ->
                ok
        end,
        ?assertEqual(
            {error, target_changed},
            opendsc_alarm_history_install:replace_test(Path, Release, 1, Hook)
        ),
        ?assertEqual({ok, <<"new-owner-data">>}, file:read_file(Path)),
        ?assertEqual(true, lists:member("history.displaced", files(Directory)))
    end).

corrupt_input_is_not_overwritten() ->
    with_history([frame(1), <<0, 0>>], fun(Path, Release, Directory) ->
        {ok, Before} = file:read_file(Path),
        ?assertMatch({error, _}, opendsc_alarm_history_install:replace(Path, Release, 1)),
        ?assertEqual({ok, Before}, file:read_file(Path)),
        ?assertEqual(["history"], files(Directory))
    end).

files(Directory) ->
    {ok, Names} = file:list_dir(Directory),
    lists:sort(Names).

frame(Sequence) ->
    frame(Sequence, Sequence).

frame(Sequence, Time) ->
    Alarm = #{
        key => {peer_down, {peer, <<"peer-1">>}},
        severity => major,
        event_type => communicationsAlarm,
        probable_cause => peer_unavailable,
        specific_problem => <<"Peer down">>,
        details => #{},
        first_raised => Time,
        last_changed => Time,
        cleared_at => undefined
    },
    {ok, Json} = opendsc_alarm_history_codec:encode(
        Sequence, #{transition => raised, alarm => Alarm}
    ),
    {ok, Bytes} = opendsc_alarm_history_frame:encode(Json),
    Bytes.

with_history(Frames, Fun) ->
    Base = filename:join(
        "/tmp",
        "history-install-" ++ binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16)))
    ),
    Release = filename:join(Base, "release"),
    Directory = filename:join(Base, "private"),
    Path = filename:join(Directory, "history"),
    ok = file:make_dir(Base),
    ok = file:change_mode(Base, 8#700),
    ok = file:make_dir(Release),
    ok = file:make_dir(Directory),
    ok = file:change_mode(Directory, 8#700),
    ok = file:write_file(Path, [<<"OpenDSC alarm history", 0, 1, 7:128>> | Frames]),
    ok = file:change_mode(Path, 8#600),
    try
        Fun(Path, Release, Directory)
    after
        lists:foreach(
            fun(Name) -> ok = file:delete(filename:join(Directory, Name)) end, files(Directory)
        ),
        ok = file:del_dir(Directory),
        ok = file:del_dir(Release),
        ok = file:del_dir(Base)
    end.

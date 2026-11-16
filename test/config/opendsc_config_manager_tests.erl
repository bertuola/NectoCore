-module(opendsc_config_manager_tests).
-include_lib("eunit/include/eunit.hrl").

format_status_redacts_attempt_content_test() ->
    Marker = <<"synthetic-config-status-marker">>,
    Status = #{
        state => #{
            active_version => 7,
            phase => warming,
            candidate => #{document => Marker},
            previous => #{operational => Marker},
            last_message => Marker
        },
        message => {apply, 7, Marker},
        reason => Marker,
        log => [Marker]
    },
    Formatted = opendsc_config:format_status(Status),
    Output = iolist_to_binary(io_lib:format("~tp", [Formatted])),
    ?assertEqual(nomatch, binary:match(Output, Marker)),
    ?assertEqual(7, maps:get(active_version, maps:get(state, Formatted))),
    ?assertEqual(warming, maps:get(phase, maps:get(state, Formatted))).

registered_manager_uses_redacted_status_callback_test() ->
    Marker = <<"synthetic-manager-store-marker">>,
    {ok, Pid} = opendsc_config:start_link(#{
        bootstrap => #{},
        store => #{candidate => Marker},
        boot_snapshot => undefined,
        source => primary,
        known_versions => #{4 => binary:copy(<<"a">>, 64), 9 => binary:copy(<<"b">>, 64)}
    }),
    try
        ?assertEqual({error, not_ready}, opendsc_config:snapshot()),
        Status = sys:get_status(Pid),
        Output = iolist_to_binary(io_lib:format("~tp", [Status])),
        ?assertEqual(nomatch, binary:match(Output, Marker)),
        ?assertNotEqual(nomatch, binary:match(Output, <<"high_water_version">>)),
        ?assertNotEqual(nomatch, binary:match(Output, <<"9">>))
    after
        ok = gen_server:stop(Pid)
    end.

manager_rejects_version_content_alias_test() ->
    Operational = #{
        schema_version => 3,
        peers => [],
        routes => [],
        partners => [],
        roles => [],
        sctp_parameter_sets => #{}
    },
    {ok, Snapshot} = opendsc_config:prepare_snapshot(9, Operational, #{}, undefined),
    PreviousTrap = process_flag(trap_exit, true),
    try
        ?assertEqual(
            {error, {invalid_manager_initial_state, version_content_alias}},
            opendsc_config:start_link(#{
                bootstrap => #{},
                store => #{},
                boot_snapshot => Snapshot,
                source => primary,
                known_versions => #{9 => binary:copy(<<"a">>, 64)}
            })
        )
    after
        process_flag(trap_exit, PreviousTrap),
        receive
            {'EXIT', _Pid, _Reason} -> ok
        after 0 -> ok
        end
    end.

manager_accepts_matching_version_content_test() ->
    Operational = #{
        schema_version => 3,
        peers => [],
        routes => [],
        partners => [],
        roles => [],
        sctp_parameter_sets => #{}
    },
    {ok, Snapshot} = opendsc_config:prepare_snapshot(9, Operational, #{}, undefined),
    {ok, Document} = opendsc_config_store:document(9, Operational),
    Digest = maps:get(<<"sha256">>, Document),
    {ok, Pid} = opendsc_config:start_link(#{
        bootstrap => #{},
        store => #{},
        boot_snapshot => Snapshot,
        source => primary,
        known_versions => #{9 => Digest}
    }),
    try
        Status = sys:get_status(Pid),
        Output = iolist_to_binary(io_lib:format("~tp", [Status])),
        ?assertNotEqual(nomatch, binary:match(Output, <<"high_water_version">>))
    after
        ok = gen_server:stop(Pid)
    end.

manager_high_water_includes_known_history_test() ->
    Operational = #{
        schema_version => 3,
        peers => [],
        routes => [],
        partners => [],
        roles => [],
        sctp_parameter_sets => #{}
    },
    {ok, Snapshot} = opendsc_config:prepare_snapshot(5, Operational, #{}, undefined),
    {ok, Document} = opendsc_config_store:document(5, Operational),
    SnapshotDigest = maps:get(<<"sha256">>, Document),
    {ok, Pid} = opendsc_config:start_link(#{
        bootstrap => #{},
        store => #{},
        boot_snapshot => Snapshot,
        source => primary,
        known_versions => #{
            5 => SnapshotDigest,
            9 => binary:copy(<<"a">>, 64)
        }
    }),
    try
        Status = sys:get_status(Pid),
        Output = iolist_to_binary(io_lib:format("~tp", [Status])),
        ?assertNotEqual(nomatch, binary:match(Output, <<"high_water_version">>)),
        ?assertNotEqual(nomatch, binary:match(Output, <<"9">>))
    after
        ok = gen_server:stop(Pid)
    end.

manager_rejects_invalid_known_version_digest_test() ->
    PreviousTrap = process_flag(trap_exit, true),
    try
        ?assertEqual(
            {error, {invalid_manager_initial_state, invalid_recovery_context}},
            opendsc_config:start_link(#{
                bootstrap => #{},
                store => #{},
                boot_snapshot => undefined,
                source => primary,
                known_versions => #{3 => <<"not-a-digest">>}
            })
        )
    after
        process_flag(trap_exit, PreviousTrap),
        receive
            {'EXIT', _Pid, _Reason} -> ok
        after 0 -> ok
        end
    end.

backup_snapshot_pins_one_durable_generation_test() ->
    with_backup_manager(fun(_Fixture) ->
        {ok, Before} = opendsc_config:backup_snapshot(),
        ?assertEqual(1, maps:get(generation, Before)),
        ?assertMatch(
            {ok, #{outcome := applied, version := 2, persisted := true}},
            opendsc_config:apply(1, backup_document())
        ),
        {ok, Captured} = opendsc_config:backup_snapshot(),
        ?assertEqual(2, maps:get(generation, Captured)),
        Primary = json:decode(maps:get(primary, Captured)),
        ?assertEqual(2, maps:get(<<"version">>, Primary)),
        HistoryVersions = [
            maps:get(<<"version">>, json:decode(Document))
         || Document <- maps:get(history, Captured)
        ],
        ?assertEqual([1, 2], lists:sort(HistoryVersions)),
        ?assertEqual(1, maps:get(generation, Before)),
        ?assertNotEqual(maps:get(primary, Before), maps:get(primary, Captured))
    end).

backup_snapshot_waits_for_pending_persistence_test() ->
    with_backup_manager(fun(_Fixture) ->
        Flag = atomics:new(1, []),
        atomics:put(Flag, 1, 1),
        Hook = fun
            ({primary, sync}, _) ->
                case atomics:get(Flag, 1) of
                    1 -> {return, {error, eio}};
                    _ -> continue
                end;
            (_, _) ->
                continue
        end,
        opendsc_config_store:with_io_test_hook(Hook, fun() ->
            ?assertMatch(
                {ok, #{outcome := applied, version := 2, persisted := false}},
                opendsc_config:apply(1, backup_document())
            ),
            Parent = self(),
            Worker = spawn(fun() ->
                Parent ! {backup_snapshot, self(), opendsc_config:backup_snapshot()}
            end),
            receive
                {backup_snapshot, Worker, _Result} -> error(snapshot_returned_before_persistence)
            after 40 ->
                ok
            end,
            atomics:put(Flag, 1, 0),
            receive
                {backup_snapshot, Worker, {ok, #{generation := 2}}} -> ok;
                {backup_snapshot, Worker, Other} -> error({unexpected_backup_snapshot, Other})
            after 1000 ->
                error(backup_snapshot_did_not_resume_after_persistence)
            end
        end)
    end).

backup_snapshot_timeout_returns_no_artifact_test() ->
    with_backup_manager(fun(#{directory := Directory}) ->
        Flag = atomics:new(1, []),
        atomics:put(Flag, 1, 1),
        Hook = fun
            ({primary, sync}, _) ->
                case atomics:get(Flag, 1) of
                    1 -> {return, {error, eio}};
                    _ -> continue
                end;
            (_, _) ->
                continue
        end,
        opendsc_config_store:with_io_test_hook(Hook, fun() ->
            ?assertMatch(
                {ok, #{outcome := applied, version := 2, persisted := false}},
                opendsc_config:apply(1, backup_document())
            ),
            ?assertEqual([], backup_artifacts(Directory)),
            ?assertEqual(
                {error, persistence_timeout},
                opendsc_config:backup_snapshot_test(30)
            ),
            ?assertEqual([], backup_artifacts(Directory))
        end)
    end).

with_backup_manager(Fun) ->
    opendsc_config_test_support:with_alarm_stub(fun() ->
        opendsc_config_test_support:with_fixture("/tmp", fun(#{directory := Directory} = Fixture) ->
            Primary = maps:get(peers_file, Fixture),
            StateDir = maps:get(config_state_dir, Fixture),
            ReleaseRoot = filename:join(Directory, "release"),
            ok = file:make_dir(ReleaseRoot),
            ok = opendsc_config_test_support:write_document(Fixture, backup_document()),
            {ok, Bootstrap} = opendsc_config:bootstrap(#{
                origin_host => <<"opendsc.example.net">>,
                origin_realm => <<"example.net">>,
                listen_address => <<"127.0.0.1">>,
                peers_file => Primary,
                config_state_dir => StateDir,
                config_persist_retry_ms => 20
            }),
            {ok, Store} = opendsc_config_store:prepare(#{
                peers_file => Primary,
                config_state_dir => StateDir,
                release_root => ReleaseRoot
            }),
            {ok, Pid} = opendsc_config:start_link(#{bootstrap => Bootstrap, store => Store}),
            try
                ok = opendsc_config:commit_boot(),
                {ok, _} = opendsc_config:confirm_start(),
                Fun(Fixture)
            after
                ok = gen_server:stop(Pid)
            end
        end)
    end).

backup_document() ->
    #{<<"schema_version">> => 2, <<"peers">> => [], <<"routes">> => []}.

file_names(Directory) ->
    {ok, Names} = file:list_dir(Directory),
    Names.

backup_artifacts(Directory) ->
    [
        Name
     || Name <- file_names(Directory),
        filename:extension(Name) =:= ".bak"
    ].

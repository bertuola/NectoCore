-module(opendsc_backup_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("kernel/include/file.hrl").

supported_source_inventory_fits_test() ->
    Limits = opendsc_backup:limits(),
    SourceBytes = maps:get(source_bytes, Limits),
    SourceCounts = maps:get(source_counts, Limits),
    Sources = lists:append([
        lists:duplicate(Count, {Kind, maps:get(Kind, SourceBytes)})
     || {Kind, Count} <- maps:to_list(SourceCounts)
    ]),
    ?assertEqual(ok, opendsc_backup:validate_sources(Sources)).

offline_snapshot_reads_one_durable_generation_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Options = Fixture#{release_root => code:lib_dir(opendsc)},
        prepare_durable_snapshot(Options),
        {ok, Snapshot} = opendsc_backup:offline_snapshot(Options),
        ?assertEqual(1, maps:get(generation, Snapshot)),
        ?assertMatch(#{<<"version">> := 1}, json:decode(maps:get(primary, Snapshot))),
        ?assertMatch([#{<<"version">> := 1}], [
            json:decode(History)
         || History <- maps:get(history, Snapshot)
        ]),
        ?assertMatch(
            #{<<"version">> := 1},
            json:decode(maps:get(last_known_good, Snapshot))
        )
    end).

offline_listener_global_repair_preserves_history_and_audits_test() ->
    with_global_migration(fun(Options, Global) ->
        {PrimaryBytes, VersionBytes} = install_legacy_listener_globals(Options, Global),
        Legacy = json:decode(PrimaryBytes),
        ?assertEqual(ok, opendsc_config_store:verify(Legacy, stored)),
        ?assertMatch({error, _}, opendsc_config_schema:decode(Legacy, #{require_global => true})),
        ?assertMatch(
            {error, _},
            opendsc_config_store:verify(
                maps:without(
                    [<<"sha256">>, <<"version">>, <<"history">>], Legacy
                ),
                seed
            )
        ),
        Parent = self(),
        Output = maps:get(output, Options),
        Write = fun(Name, Fields, _) ->
            case Name of
                <<"audit.intent">> -> ?assertNot(filelib:is_dir(Output));
                <<"audit.outcome">> -> ?assert(filelib:is_dir(Output))
            end,
            Parent ! {repair_audit, Name, Fields},
            ok
        end,
        Repair = maps:remove(global_file, Options#{repair_listener_globals => true}),
        {ok, #{
            version := 2,
            diameter_file := Primary,
            config_state_dir := State,
            bootstrap_file := Bootstrap
        }} = migrate_globals(Repair, Write),
        ?assertEqual(PrimaryBytes, read_private(maps:get(diameter_file, Options))),
        ?assertEqual(
            VersionBytes,
            read_private(filename:join([State, "versions", "1.json"]))
        ),
        ?assertEqual(VersionBytes, read_private(filename:join(State, "last-known-good.json"))),
        {ok, Store} = opendsc_config_store:prepare_read_only(Options#{
            diameter_file => Primary, config_state_dir => State
        }),
        {ok, Document, History} = opendsc_config_store:load_primary(Store),
        ?assertEqual(Global, maps:get(<<"global">>, Document)),
        ?assertEqual(
            lists:sort(maps:get(<<"management_users">>, Legacy)),
            lists:sort(maps:get(<<"management_users">>, Document))
        ),
        [RepairedPeer] = maps:get(<<"peers">>, Document),
        ?assertEqual(3868, maps:get(<<"local_port">>, RepairedPeer)),
        ?assertEqual(<<"127.0.0.1">>, maps:get(<<"local_address">>, RepairedPeer)),
        ?assertEqual([2, 1], [maps:get(<<"version">>, D) || D <- History]),
        ?assertMatch({ok, _, _}, opendsc_config_schema:decode(Document, #{require_global => true})),
        {ok, [Applications]} = file:consult(Bootstrap),
        Environment = maps:from_list(proplists:get_value(opendsc, Applications)),
        {ok, Effective} = opendsc_config:prepare_bootstrap(
            Environment, Store#{bootstrap_environment => Environment}
        ),
        opendsc_config_test_support:with_alarm_stub(fun() ->
            {ok, Manager} = opendsc_config:start_link(#{bootstrap => Effective, store => Store}),
            try
                ok = opendsc_config:commit_boot(),
                {ok, _} = opendsc_config:confirm_start(),
                ?assertMatch(
                    {ok, #{role := administrator}},
                    opendsc_config:authenticate(maps:get(token, Options))
                ),
                ?assertMatch(
                    {ok, #{versions := [#{version := 2}, #{version := 1}]}},
                    opendsc_config:history()
                )
            after
                ok = gen_server:stop(Manager)
            end
        end),
        receive
            {repair_audit, <<"audit.intent">>, #{operation := <<"migrateDiameterGlobals">>}} ->
                ok
        after 1000 -> ?assert(false)
        end,
        receive
            {repair_audit, <<"audit.outcome">>, #{result := success}} -> ok
        after 1000 -> ?assert(false)
        end
    end).

offline_listener_global_repair_rejects_tampered_source_test() ->
    with_global_migration(fun(Options, Global) ->
        {PrimaryBytes, _} = install_legacy_listener_globals(Options, Global),
        Primary = json:decode(PrimaryBytes),
        OldGlobal = maps:get(<<"global">>, Primary),
        Tampered = Primary#{<<"global">> => OldGlobal#{<<"listen_port">> => 9999}},
        ok = file:write_file(maps:get(diameter_file, Options), json:encode(Tampered)),
        Repair = maps:remove(global_file, Options#{repair_listener_globals => true}),
        ?assertMatch({error, _}, migrate_globals(Repair)),
        ?assertNot(filelib:is_dir(maps:get(output, Options)))
    end).

offline_listener_global_repair_fails_closed_test() ->
    with_global_migration(fun(Options, Global) ->
        {PrimaryBytes, _} = install_legacy_listener_globals(Options, Global),
        Repair = maps:remove(global_file, Options#{repair_listener_globals => true}),
        ?assertMatch({error, _}, migrate_globals(Repair#{token => <<"invalid">>})),
        ?assertMatch(
            {error, _}, migrate_globals(Repair, fun(_, _, _) -> {error, audit_failure} end)
        ),
        ?assertNot(filelib:is_dir(maps:get(output, Options))),
        ?assertEqual(PrimaryBytes, read_private(maps:get(diameter_file, Options)))
    end).

offline_fresh_reset_discards_configuration_and_retains_authority_test() ->
    with_global_migration(fun(Options, Global) ->
        LegacyGlobal = Global#{
            <<"sctp_listeners">> => [
                #{<<"addresses">> => [<<"127.0.0.1">>], <<"port">> => 3868}
            ]
        },
        {PrimaryBytes, _} = install_legacy_listener_globals(Options, LegacyGlobal),
        Reset = maps:remove(global_file, Options#{fresh_reset => true}),
        Output = maps:get(output, Options),
        Parent = self(),
        Write = fun(Name, Fields, _) ->
            case Name of
                <<"audit.intent">> -> ?assertNot(filelib:is_dir(Output));
                <<"audit.outcome">> -> ?assert(filelib:is_dir(Output))
            end,
            Parent ! {reset_audit, Name, Fields},
            ok
        end,
        {ok, #{
            version := 2,
            diameter_file := Primary,
            config_state_dir := State,
            bootstrap_file := Bootstrap
        }} = migrate_globals(Reset, Write),
        ?assertEqual(PrimaryBytes, read_private(maps:get(diameter_file, Options))),
        {ok, Store} = opendsc_config_store:prepare_read_only(Options#{
            diameter_file => Primary, config_state_dir => State
        }),
        {ok, Document, History} = opendsc_config_store:load_primary(Store),
        ?assertEqual(Global, maps:get(<<"global">>, Document)),
        ?assertEqual([], maps:get(<<"peers">>, Document)),
        ?assertEqual([], maps:get(<<"routes">>, Document)),
        ?assertEqual([2], [maps:get(<<"version">>, D) || D <- History]),
        ?assertEqual(
            lists:sort(maps:get(<<"management_users">>, json:decode(PrimaryBytes))),
            lists:sort(maps:get(<<"management_users">>, Document))
        ),
        ?assertMatch({error, _}, opendsc_config_store:load_last_known_good(Store)),
        ?assertMatch(
            {ok, 2, _}, opendsc_config_store:open_audit_sequence(State, code:lib_dir(opendsc), 2)
        ),
        {ok, [Applications]} = file:consult(Bootstrap),
        Environment = maps:from_list(proplists:get_value(opendsc, Applications)),
        {ok, Effective} = opendsc_config:prepare_bootstrap(
            Environment, Store#{bootstrap_environment => Environment}
        ),
        opendsc_config_test_support:with_alarm_stub(fun() ->
            {ok, Manager} = opendsc_config:start_link(#{bootstrap => Effective, store => Store}),
            try
                ok = opendsc_config:commit_boot(),
                {ok, _} = opendsc_config:confirm_start(),
                ?assertMatch(
                    {ok, #{role := administrator}},
                    opendsc_config:authenticate(maps:get(token, Options))
                ),
                ?assertMatch({ok, #{versions := [#{version := 2}]}}, opendsc_config:history())
            after
                ok = gen_server:stop(Manager)
            end
        end),
        receive
            {reset_audit, <<"audit.intent">>, #{operation := <<"resetConfiguration">>}} -> ok
        after 1000 -> ?assert(false)
        end,
        receive
            {reset_audit, <<"audit.outcome">>, #{result := success}} -> ok
        after 1000 -> ?assert(false)
        end
    end).

offline_fresh_reset_fails_closed_test() ->
    with_global_migration(fun(Options, Global) ->
        {PrimaryBytes, _} = install_legacy_listener_globals(
            Options, Global#{<<"sctp_listeners">> => []}
        ),
        Reset = maps:remove(global_file, Options#{fresh_reset => true}),
        ?assertMatch(
            {error, #{reason := authentication_failed}},
            migrate_globals(Reset#{token => <<"invalid">>})
        ),
        ?assertMatch(
            {error, #{reason := authorization_denied}},
            migrate_globals(Reset#{token => maps:get(operator_token, Options)})
        ),
        ?assertMatch(
            {error, #{reason := audit_failure}},
            migrate_globals(Reset, fun(_, _, _) -> {error, audit_failure} end)
        ),
        ?assertNot(filelib:is_dir(maps:get(output, Options))),
        ?assertEqual(PrimaryBytes, read_private(maps:get(diameter_file, Options)))
    end).

offline_fresh_reset_rejects_changed_source_and_uncertain_outcome_test() ->
    with_global_migration(fun(Options, Global) ->
        {PrimaryBytes, _} = install_legacy_listener_globals(
            Options, Global#{<<"sctp_listeners">> => []}
        ),
        Reset = maps:remove(global_file, Options#{fresh_reset => true}),
        Primary = maps:get(diameter_file, Options),
        ChangeSource = fun
            (<<"audit.intent">>, _, _) -> file:write_file(Primary, <<"changed">>);
            (<<"audit.outcome">>, _, _) -> ok
        end,
        try
            ?assertMatch({error, #{reason := _}}, migrate_globals(Reset, ChangeSource)),
            ?assertNot(filelib:is_dir(maps:get(output, Options)))
        after
            ok = file:write_file(Primary, PrimaryBytes)
        end,
        FailOutcome = fun
            (<<"audit.intent">>, _, _) -> ok;
            (<<"audit.outcome">>, _, _) -> {error, audit_failure}
        end,
        ?assertMatch({error, #{reason := uncertain}}, migrate_globals(Reset, FailOutcome)),
        ?assert(filelib:is_dir(maps:get(output, Options))),
        ?assertEqual(PrimaryBytes, read_private(Primary))
    end).

offline_fresh_reset_validates_legacy_sctp_shape_test() ->
    with_global_migration(fun(Options, Global) ->
        Invalid = Global#{<<"sctp_listeners">> => [#{<<"port">> => 3868}]},
        {PrimaryBytes, _} = install_legacy_listener_globals(Options, Invalid),
        ?assertMatch({error, _}, opendsc_config_store:verify(json:decode(PrimaryBytes), stored)),
        Reset = maps:remove(global_file, Options#{fresh_reset => true}),
        ?assertMatch({error, #{reason := invalid_primary}}, migrate_globals(Reset)),
        ?assertNot(filelib:is_dir(maps:get(output, Options)))
    end).

install_legacy_listener_globals(Options, Global) ->
    State = maps:get(config_state_dir, Options),
    VersionPath = filename:join([State, "versions", "1.json"]),
    Version0 = json:decode(read_private(VersionPath)),
    OldGlobal = Global#{<<"listen_address">> => <<"127.0.0.1">>, <<"listen_port">> => 3868},
    Peer = #{
        <<"id">> => <<"peer">>,
        <<"diameter_host">> => <<"peer.example.net">>,
        <<"diameter_realm">> => <<"example.net">>,
        <<"direction">> => <<"inbound">>,
        <<"address">> => <<"127.0.0.2">>,
        <<"local_address">> => <<"127.0.0.1">>,
        <<"local_port">> => 3868
    },
    Content = (maps:without([<<"sha256">>, <<"history">>], Version0))#{
        <<"global">> => OldGlobal, <<"peers">> => [Peer]
    },
    Digest = binary:encode_hex(
        crypto:hash(sha256, opendsc_config_store:canonical(Content)), lowercase
    ),
    Version = Content#{<<"sha256">> => Digest},
    Primary = Version#{
        <<"history">> => [#{<<"version">> => 1, <<"sha256">> => Digest}]
    },
    VersionBytes = opendsc_config_store:canonical(Version),
    PrimaryBytes = opendsc_config_store:canonical(Primary),
    ok = file:write_file(VersionPath, VersionBytes),
    ok = file:write_file(filename:join(State, "last-known-good.json"), VersionBytes),
    ok = file:write_file(maps:get(diameter_file, Options), PrimaryBytes),
    {PrimaryBytes, VersionBytes}.

offline_global_migration_preserves_sources_and_prepares_verified_state_test() ->
    with_global_migration(fun(Options, Global) ->
        {ok, Original} = opendsc_backup:offline_snapshot(Options),
        {ok, #{
            version := 2,
            bootstrap_file := Bootstrap,
            diameter_file := Primary,
            config_state_dir := State
        }} = migrate_globals(Options),
        ?assertEqual({ok, Original}, opendsc_backup:offline_snapshot(Options)),
        {ok, Store} = opendsc_config_store:prepare_read_only(Options#{
            diameter_file => Primary, config_state_dir => State
        }),
        {ok, Document, History} = opendsc_config_store:load_primary(Store),
        ?assertEqual(Global, maps:get(<<"global">>, Document)),
        ?assertEqual([2, 1], [maps:get(<<"version">>, D) || D <- History]),
        ?assertEqual(ok, opendsc_config_store:verify(Document, stored)),
        ?assertEqual(
            maps:get(last_known_good, Original),
            read_private(filename:join(State, "last-known-good.json"))
        ),
        {ok, [Applications]} = file:consult(Bootstrap),
        Environment = maps:from_list(proplists:get_value(opendsc, Applications)),
        ?assertEqual(
            [],
            maps:keys(Environment) --
                maps:keys(
                    maps:without(
                        opendsc_config_schema:global_settings(), Environment
                    )
                )
        ),
        ?assertEqual(Primary, maps:get(diameter_file, Environment)),
        ?assertEqual(State, maps:get(config_state_dir, Environment)),
        ?assertMatch(
            {ok, _},
            opendsc_config:prepare_bootstrap(
                Environment, Store#{bootstrap_environment => Environment}
            )
        ),
        ?assertMatch({error, _}, migrate_globals(Options))
    end).

offline_global_migration_keeps_orphan_versions_and_audit_high_water_test() ->
    with_global_migration(fun(Options, _Global) ->
        {ok, Store} = opendsc_config_store:prepare_read_only(Options),
        {ok, One} = opendsc_config_store:load_version(Store, 1),
        {ok, Operational, _} = opendsc_config_schema:decode(One, #{source => stored}),
        {ok, Four} = opendsc_config_store:document(4, Operational),
        FourBytes = opendsc_config_store:canonical(Four),
        State = maps:get(config_state_dir, Options),
        ok = write_private(filename:join([State, "versions", "4.json"]), FourBytes),
        Release = maps:get(release_root, Options),
        {ok, 0, Sequence} = opendsc_config_store:open_audit_sequence(State, Release, 0),
        lists:foldl(
            fun(N, S) ->
                {ok, Next} = opendsc_config_store:reserve_audit_sequence(S, N),
                Next
            end,
            Sequence,
            [1, 2, 3]
        ),
        {ok, #{version := 5, config_state_dir := NewState}} =
            migrate_globals(Options),
        ?assertEqual(FourBytes, read_private(filename:join([NewState, "versions", "4.json"]))),
        ?assertMatch({ok, 5, _}, opendsc_config_store:open_audit_sequence(NewState, Release, 5)),
        ?assertMatch({ok, 5, _}, opendsc_config_store:open_audit_sequence(State, Release, 5))
    end).

offline_global_migration_rejects_bad_globals_without_creating_output_test() ->
    with_global_migration(fun(Options, Global) ->
        Bad = maps:remove(<<"vendor_id">>, Global),
        ok = file:write_file(maps:get(global_file, Options), json:encode(Bad)),
        {ok, Before} = opendsc_backup:offline_snapshot(Options),
        ?assertMatch({error, _}, migrate_globals(Options)),
        ?assertNot(filelib:is_dir(maps:get(output, Options))),
        ?assertEqual({ok, Before}, opendsc_backup:offline_snapshot(Options))
    end).

offline_global_migration_rejects_incomplete_options_and_malformed_bootstrap_test() ->
    ?assertEqual({error, invalid_options}, migrate_globals(#{})),
    with_global_migration(fun(Options, _Global) ->
        ?assertEqual(
            {error, invalid_options},
            migrate_globals(maps:remove(diameter_file, Options))
        ),
        ?assertEqual(
            {error, invalid_options},
            migrate_globals(Options#{output => 42})
        ),
        lists:foreach(
            fun(Path) ->
                ?assertEqual(
                    {error, invalid_options},
                    migrate_globals(Options#{global_file => Path})
                )
            end,
            [[bad], <<255>>, <<"bad", 0, "path">>]
        ),
        ok = file:write_file(maps:get(bootstrap_file, Options), <<"[invalid_application].">>),
        ?assertEqual({error, invalid_bootstrap}, migrate_globals(Options)),
        ?assertNot(filelib:is_dir(maps:get(output, Options)))
    end).

offline_global_migration_requires_authenticated_audit_before_output_test() ->
    with_global_migration(fun(Options, _Global) ->
        ?assertEqual({error, audit_unavailable}, opendsc_config_migration:prepare(Options)),
        Parent = self(),
        Output = maps:get(output, Options),
        Write = fun(Name, Fields, _) ->
            case Name of
                <<"audit.intent">> -> ?assertNot(filelib:is_dir(Output));
                <<"audit.outcome">> -> ?assert(filelib:is_dir(Output))
            end,
            Parent ! {migration_audit, Name, Fields},
            ok
        end,
        {ok, #{operation_id := Id, config_state_dir := NewState}} =
            migrate_globals(Options, Write),
        receive
            {migration_audit, <<"audit.intent">>, Intent} ->
                ?assertMatch(
                    #{
                        operation_id := Id,
                        actor_id := <<"migration-admin">>,
                        actor_role := administrator,
                        operation := <<"migrateDiameterGlobals">>,
                        source := <<"local">>,
                        target := <<"configuration">>,
                        sequence := 1
                    },
                    Intent
                )
        after 1000 -> ?assert(false)
        end,
        receive
            {migration_audit, <<"audit.outcome">>, Outcome} ->
                ?assertMatch(#{operation_id := Id, result := success, sequence := 2}, Outcome)
        after 1000 -> ?assert(false)
        end,
        ?assertMatch(
            {ok, 2, _},
            opendsc_config_store:open_audit_sequence(
                NewState, maps:get(release_root, Options), 2
            )
        ),
        ?assertEqual(undefined, persistent_term:get({opendsc, config}, undefined)),
        ?assertEqual(undefined, whereis(opendsc_config)),
        ?assertEqual(undefined, whereis(opendsc_service))
    end).

offline_global_migration_denial_and_audit_failure_leave_no_output_test() ->
    with_global_migration(fun(Options, _Global) ->
        {ok, Before} = opendsc_backup:offline_snapshot(Options),
        ?assertMatch({error, _}, migrate_globals(Options#{token => <<"invalid">>})),
        ?assertNot(filelib:is_dir(maps:get(output, Options))),
        ?assertMatch(
            {error, _},
            migrate_globals(Options, fun(_, _, _) -> {error, audit_failure} end)
        ),
        ?assertNot(filelib:is_dir(maps:get(output, Options))),
        ?assertEqual({ok, Before}, opendsc_backup:offline_snapshot(Options))
    end).

offline_global_migration_reports_uncertain_outcome_without_replay_test() ->
    with_global_migration(fun(Options, _Global) ->
        Write = fun
            (<<"audit.intent">>, _, _) -> ok;
            (<<"audit.outcome">>, _, _) -> {error, audit_failure}
        end,
        ?assertMatch(
            {error, #{reason := uncertain, operation_id := _}},
            migrate_globals(Options, Write)
        ),
        ?assert(filelib:is_dir(maps:get(output, Options))),
        ?assertMatch({error, _}, migrate_globals(Options))
    end).

offline_global_migration_rejects_operator_and_changed_authority_test() ->
    with_global_migration(fun(Options, _Global) ->
        ?assertMatch(
            {error, #{reason := authorization_denied}},
            migrate_globals(Options#{token => maps:get(operator_token, Options)})
        ),
        ?assertNot(filelib:is_dir(maps:get(output, Options))),
        Primary = maps:get(diameter_file, Options),
        Original = read_private(Primary),
        Write = fun(Name, _, _) ->
            case Name of
                <<"audit.intent">> -> file:write_file(Primary, <<"changed source">>);
                <<"audit.outcome">> -> ok
            end
        end,
        try
            ?assertMatch({error, _}, migrate_globals(Options, Write)),
            ?assertNot(filelib:is_dir(maps:get(output, Options)))
        after
            ok = file:write_file(Primary, Original)
        end
    end).

offline_global_migration_reads_only_protected_token_files_test() ->
    with_global_migration(fun(Options, _Global) ->
        Path = filename:join(maps:get(directory, Options), "migration.token"),
        Token = maps:get(token, Options),
        ok = write_private(Path, <<Token/binary, "\n">>),
        ?assertEqual({ok, Token}, opendsc_config_credentials:read_token_file(Path)),
        ok = file:change_mode(Path, 8#644),
        ?assertEqual(
            {error, invalid_credentials}, opendsc_config_credentials:read_token_file(Path)
        ),
        ok = file:change_mode(Path, 8#600),
        Link = Path ++ ".link",
        ok = file:make_symlink(Path, Link),
        ?assertEqual(
            {error, invalid_credentials}, opendsc_config_credentials:read_token_file(Link)
        ),
        ok = file:write_file(Path, <<Token/binary, "\n\n">>),
        ?assertEqual({error, invalid_credentials}, opendsc_config_credentials:read_token_file(Path))
    end).

offline_global_migration_rejects_duplicate_global_members_test() ->
    with_global_migration(fun(Options, Global) ->
        {ok, Before} = opendsc_backup:offline_snapshot(Options),
        Encoded = iolist_to_binary(json:encode(Global)),
        <<"{", Members/binary>> = Encoded,
        DuplicateGlobal = <<"{\"vendor_id\":1,", Members/binary>>,
        lists:foreach(
            fun(Bytes) ->
                ok = file:write_file(maps:get(global_file, Options), Bytes),
                ?assertMatch({error, #{reason := duplicate_key}}, migrate_globals(Options)),
                ?assertNot(filelib:is_dir(maps:get(output, Options))),
                ?assertEqual({ok, Before}, opendsc_backup:offline_snapshot(Options))
            end,
            [DuplicateGlobal]
        )
    end).

offline_global_migration_copies_verified_noncanonical_history_and_lkg_bytes_test() ->
    with_global_migration(fun(Options, _Global) ->
        SourceState = maps:get(config_state_dir, Options),
        OnePath = filename:join([SourceState, "versions", "1.json"]),
        LkgPath = filename:join(SourceState, "last-known-good.json"),
        OneBytes = <<"\n ", (read_private(OnePath))/binary, "\t\n">>,
        LkgBytes = <<"\t", (read_private(LkgPath))/binary, "\n\n">>,
        ok = file:write_file(OnePath, OneBytes),
        ok = file:write_file(LkgPath, LkgBytes),
        {ok, Operational, _} = opendsc_config_schema:decode(OneBytes, #{source => stored}),
        {ok, Orphan} = opendsc_config_store:document(7, Operational),
        OrphanBytes = <<"\n\n", (opendsc_config_store:canonical(Orphan))/binary, " \n">>,
        OrphanPath = filename:join([SourceState, "versions", "7.json"]),
        ok = write_private(OrphanPath, OrphanBytes),
        {ok, #{version := 8, config_state_dir := NewState}} = migrate_globals(Options),
        lists:foreach(
            fun({Source, Destination, Expected}) ->
                ?assertEqual(Expected, read_private(Source)),
                ?assertEqual(Expected, read_private(Destination))
            end,
            [
                {OnePath, filename:join([NewState, "versions", "1.json"]), OneBytes},
                {OrphanPath, filename:join([NewState, "versions", "7.json"]), OrphanBytes},
                {LkgPath, filename:join(NewState, "last-known-good.json"), LkgBytes}
            ]
        )
    end).

migrate_globals(Options) ->
    migrate_globals(Options, fun(_, _, _) -> ok end).

migrate_globals(Options, Write) ->
    opendsc_config_migration:prepare_test(
        maps:get(token, Options, <<>>), maps:without([token, operator_token], Options), Write
    ).

with_global_migration(Fun) ->
    opendsc_config_test_support:with_fixture("/tmp", fun(#{directory := Directory} = Fixture) ->
        Release = code:lib_dir(opendsc),
        Options0 = Fixture#{release_root => Release},
        {ok, Users, #{token := Token}} = opendsc_config_credentials:mutate(
            {create_token, <<"migration-admin">>, administrator}, []
        ),
        {ok, Authority, #{token := OperatorToken}} = opendsc_config_credentials:mutate(
            {create_token, <<"migration-operator">>, operator}, Users
        ),
        {ok, Operational, _} = opendsc_config_schema:decode(
            #{<<"schema_version">> => 1, <<"peers">> => []}, #{}
        ),
        prepare_operational_snapshot(Options0, Operational#{management_users => Authority}),
        ok = opendsc_config_store:provision_audit_sequence(
            maps:get(config_state_dir, Options0), Release
        ),
        Capture = filename:join(Directory, "captures"),
        ok = file:make_dir(Capture),
        ok = file:change_mode(Capture, 8#700),
        Global = #{
            <<"origin_host">> => <<"opendsc.example.net">>,
            <<"origin_realm">> => <<"example.net">>,
            <<"vendor_id">> => 10415,
            <<"tc_ms">> => 30000,
            <<"tw_ms">> => 30000,
            <<"capx_timeout_ms">> => 5000,
            <<"dpa_timeout_ms">> => 2000
        },
        Environment = (opendsc_config_test_support:global_environment(Global))#{
            diameter_file => maps:get(diameter_file, Fixture),
            config_state_dir => maps:get(config_state_dir, Fixture),
            capture_directory => Capture,
            capture_storage_quota_bytes => 1048576
        },
        Bootstrap = filename:join(Directory, "sys.config"),
        Globals = filename:join(Directory, "global.json"),
        ok = write_private(
            Bootstrap,
            io_lib:format("~tp.~n", [
                [
                    {opendsc, maps:to_list(Environment)}, {opendsc_management, [{enabled, false}]}
                ]
            ])
        ),
        ok = write_private(Globals, json:encode(Global)),
        Fun(
            Options0#{
                token => Token,
                operator_token => OperatorToken,
                bootstrap_file => Bootstrap,
                global_file => Globals,
                output => filename:join(Directory, "migrated")
            },
            Global
        )
    end).

schema3_backup_rejects_without_modifying_configuration_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Options = Fixture#{release_root => code:lib_dir(opendsc)},
        {ok, _Store} = opendsc_config_store:prepare(Options),
        Content = #{
            <<"schema_version">> => 3,
            <<"version">> => 1,
            <<"peers">> => [],
            <<"routes">> => [],
            <<"partners">> => [],
            <<"roles">> => []
        },
        Digest = binary:encode_hex(
            crypto:hash(sha256, opendsc_config_store:canonical(Content)), lowercase
        ),
        Versioned = Content#{<<"sha256">> => Digest},
        Primary = Versioned#{
            <<"history">> => [#{<<"version">> => 1, <<"sha256">> => Digest}]
        },
        PrimaryBytes = opendsc_config_store:canonical(Primary),
        VersionBytes = opendsc_config_store:canonical(Versioned),
        LkgBytes = opendsc_config_store:canonical(Versioned),
        ok = file:write_file(maps:get(diameter_file, Fixture), PrimaryBytes),
        Versions = filename:join([maps:get(config_state_dir, Fixture), "versions", "1.json"]),
        Lkg = maps:get(last_known_good, Fixture),
        ok = write_private(Versions, VersionBytes),
        ok = write_private(Lkg, LkgBytes),
        ?assertMatch({error, _}, opendsc_backup:offline_snapshot(Options)),
        ?assertEqual(PrimaryBytes, read_private(maps:get(diameter_file, Fixture))),
        ?assertEqual(VersionBytes, read_private(Versions)),
        ?assertEqual(LkgBytes, read_private(Lkg))
    end).

schema1_encrypted_restore_preserves_credential_authority_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Options = Fixture#{release_root => code:lib_dir(opendsc)},
        {ok, Operational, _} = opendsc_config_schema:decode(
            #{<<"schema_version">> => 1, <<"peers">> => []}, #{}
        ),
        {ok, Users, #{token := Secret}} = opendsc_config_credentials:mutate(
            {create_token, <<"admin">>, administrator}, []
        ),
        Authority = Operational#{management_users => Users},
        prepare_operational_snapshot(Options, Authority),
        Bootstrap = filename:join(maps:get(directory, Fixture), "sys.config"),
        KeyFile = filename:join(maps:get(directory, Fixture), "backup.key"),
        Output = filename:join(maps:get(directory, Fixture), "management.odsc"),
        ok = file:write_file(Bootstrap, <<"{opendsc,[]}.\n">>, [exclusive]),
        ok = write_private(KeyFile, crypto:strong_rand_bytes(32)),
        BackupOptions = Options#{
            mode => offline,
            bootstrap_file => Bootstrap,
            key_file => KeyFile,
            output => Output,
            external_files => []
        },
        {ok, Expected} = opendsc_backup:offline_snapshot(Options),
        {ok, _} = opendsc_backup:create(BackupOptions),
        {ok, Metadata} = opendsc_backup:verify(#{input => Output, key_file => KeyFile}),
        Digest = binary:encode_hex(crypto:hash(sha256, Secret), lowercase),
        lists:foreach(
            fun(Bytes) ->
                ?assertEqual(nomatch, binary:match(Bytes, Secret)),
                ?assertEqual(nomatch, binary:match(Bytes, Digest))
            end,
            [read_private(Output), term_to_binary(Metadata)]
        ),
        ok = file:write_file(maps:get(diameter_file, Fixture), <<"corrupt destination">>),
        ?assertMatch({ok, _}, opendsc_backup:restore(BackupOptions#{input => Output})),
        Restored = read_private(maps:get(diameter_file, Fixture)),
        ?assertEqual(maps:get(primary, Expected), Restored),
        {ok, #{management_users := RestoredUsers}, _} = opendsc_config_schema:decode(
            Restored, #{source => stored}
        ),
        ?assertEqual(Users, RestoredUsers),
        ?assertMatch(
            {ok, #{user_id := <<"admin">>, role := administrator}},
            opendsc_config_credentials:authenticate(Secret, RestoredUsers)
        )
    end).

restore_cannot_replace_audit_sequence_via_external_destination_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(#{directory := Directory} = Fixture) ->
        Release = code:lib_dir(opendsc),
        State = maps:get(config_state_dir, Fixture),
        Options = Fixture#{release_root => Release},
        prepare_durable_snapshot(Options),
        ok = opendsc_config_store:provision_audit_sequence(State, Release),
        {ok, 0, Store} = opendsc_config_store:open_audit_sequence(State, Release, 0),
        {ok, _} = opendsc_config_store:reserve_audit_sequence(Store, 1),
        Sequence = filename:join(State, "audit-sequence.json"),
        Original = read_private(Sequence),
        Bootstrap = filename:join(Directory, "sys.config"),
        KeyFile = filename:join(Directory, "backup.key"),
        External = filename:join(Directory, "external"),
        Output = filename:join(Directory, "backup.odsc"),
        ok = write_private(Bootstrap, <<"bootstrap">>),
        ok = write_private(KeyFile, crypto:strong_rand_bytes(32)),
        ok = write_private(External, <<"old counter">>),
        Relative = <<"external/test">>,
        Backup = Options#{
            mode => offline,
            bootstrap_file => Bootstrap,
            key_file => KeyFile,
            output => Output,
            external_files => [#{relative_path => Relative, path => External}]
        },
        {ok, _} = opendsc_backup:create(Backup),
        Alias = filename:join([State, "..", "state", "audit-sequence.json"]),
        lists:foreach(
            fun(Destination) ->
                Restore = Backup#{
                    input => Output,
                    external_files => [#{relative_path => Relative, path => Destination}]
                },
                ?assertMatch({error, _}, opendsc_backup:restore(Restore)),
                ?assertEqual(Original, read_private(Sequence))
            end,
            [Sequence, Alias]
        )
    end).

restore_recovery_rejects_journal_targeting_audit_sequence_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(#{config_state_dir := State} = Fixture) ->
        Release = code:lib_dir(opendsc),
        ok = opendsc_config_store:provision_audit_sequence(State, Release),
        Sequence = filename:join(State, "audit-sequence.json"),
        Original = read_private(Sequence),
        Journal = filename:join(State, ".restore-journal.json"),
        Id = <<"test">>,
        Stage = filename:join(State, ".opendsc-restore-test-1"),
        Enc = fun(Path) -> base64:encode(list_to_binary(Path)) end,
        Entry = #{
            <<"destination">> => Enc(Sequence),
            <<"stage_directory">> => Enc(Stage),
            <<"staged">> => Enc(filename:join(Stage, "new")),
            <<"prior">> => Enc(filename:join(Stage, "prior")),
            <<"displaced">> => Enc(filename:join(Stage, "displaced")),
            <<"rollback">> => Enc(filename:join(Stage, "rollback")),
            <<"relative_path">> => <<"external/test">>,
            <<"had_prior">> => false,
            <<"mode">> => 8#600,
            <<"prior_mode">> => 0,
            <<"prior_size">> => 0,
            <<"prior_sha256">> => <<>>
        },
        Document = #{
            <<"version">> => 1,
            <<"restore_id">> => Id,
            <<"phase">> => <<"committed">>,
            <<"entries">> => [Entry]
        },
        SafeEntry = Entry#{<<"destination">> => Enc(filename:join(State, "ordinary.json"))},
        ok = write_private(Journal, json:encode(Document#{<<"entries">> => [SafeEntry]})),
        ?assertEqual(ok, opendsc_backup:recover_restore(Fixture)),
        ok = write_private(Journal, json:encode(Document)),
        ?assertEqual({error, invalid_restore_journal}, opendsc_backup:recover_restore(Fixture)),
        ?assertEqual(Original, read_private(Sequence))
    end).

restore_rejects_authenticated_unsupported_configuration_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(#{directory := Directory} = Fixture) ->
        Options = Fixture#{release_root => code:lib_dir(opendsc)},
        {ok, Operational, _} = opendsc_config_schema:decode(
            #{<<"schema_version">> => 1, <<"peers">> => []}, #{}
        ),
        prepare_operational_snapshot(Options, Operational),
        Bootstrap = filename:join(Directory, "sys.config"),
        KeyFile = filename:join(Directory, "backup.key"),
        Source = filename:join(Directory, "source.odsc"),
        Input = filename:join(Directory, "unsupported.odsc"),
        Tar = filename:join(Directory, "payload.tar"),
        Key = crypto:strong_rand_bytes(32),
        ok = write_private(KeyFile, Key),
        ok = write_private(Bootstrap, <<"original bootstrap">>),
        Backup = Options#{bootstrap_file => Bootstrap, key_file => KeyFile, external_files => []},
        {ok, _} = opendsc_backup:create(Backup#{mode => offline, output => Source}),
        Plaintext = opendsc_backup:decrypt_payload(read_private(Source), Key),
        {ok, Members} = erl_tar:extract({binary, Plaintext}, [memory]),
        Manifest = json:decode(proplists:get_value("manifest.json", Members)),
        Files = lists:keydelete("manifest.json", 1, Members),
        Primary = json:decode(proplists:get_value("config/peers.json", Files)),
        OldPeer = #{
            <<"id">> => <<"old">>,
            <<"origin_host">> => <<"old.example.net">>,
            <<"origin_realm">> => <<"example.net">>,
            <<"direction">> => <<"inbound">>,
            <<"listener_id">> => <<"old">>,
            <<"address">> => <<"127.0.0.1">>,
            <<"local_address">> => <<"127.0.0.1">>
        },
        OldContent = (maps:without([<<"history">>, <<"sha256">>], Primary))#{
            <<"peers">> => [OldPeer]
        },
        OldDigest = binary:encode_hex(
            crypto:hash(sha256, opendsc_config_store:canonical(OldContent)), lowercase
        ),
        OldVersion = OldContent#{<<"sha256">> => OldDigest},
        OldVersionBytes = opendsc_config_store:canonical(OldVersion),
        InvalidPrimary = opendsc_config_store:canonical(
            OldVersion#{
                <<"history">> => [#{<<"version">> => 1, <<"sha256">> => OldDigest}]
            }
        ),
        OldManifest = Manifest#{<<"schema_version">> => 6},
        InvalidFiles0 = lists:keyreplace("config/peers.json", 1, Files, {
            "config/peers.json", InvalidPrimary
        }),
        InvalidFiles1 = lists:keyreplace("config/history/1.json", 1, InvalidFiles0, {
            "config/history/1.json", OldVersionBytes
        }),
        InvalidFiles = lists:keyreplace("config/last-known-good.json", 1, InvalidFiles1, {
            "config/last-known-good.json", OldVersionBytes
        }),
        InvalidManifest0 = replace_manifest_file(Manifest, <<"config/peers.json">>, InvalidPrimary),
        InvalidManifest1 = replace_manifest_file(
            InvalidManifest0, <<"config/history/1.json">>, OldVersionBytes
        ),
        InvalidManifest = replace_manifest_file(
            InvalidManifest1, <<"config/last-known-good.json">>, OldVersionBytes
        ),
        MissingHistory = opendsc_config_store:canonical(maps:remove(<<"history">>, Primary)),
        MissingHistoryFiles = lists:keyreplace("config/peers.json", 1, Files, {
            "config/peers.json", MissingHistory
        }),
        MissingHistoryManifest = replace_manifest_file(
            Manifest, <<"config/peers.json">>, MissingHistory
        ),
        ValidPeer = #{
            <<"id">> => <<"alternate">>,
            <<"diameter_host">> => <<"alternate.example.net">>,
            <<"diameter_realm">> => <<"example.net">>,
            <<"direction">> => <<"inbound">>,
            <<"address">> => <<"127.0.0.1">>,
            <<"local_address">> => <<"127.0.0.1">>,
            <<"local_port">> => 3868
        },
        {ok, Alternate, _} = opendsc_config_schema:decode(
            #{<<"schema_version">> => 1, <<"peers">> => [ValidPeer]}, #{}
        ),
        {ok, ConflictingLkg} = opendsc_config_store:document(1, Alternate),
        ConflictingLkgBytes = opendsc_config_store:canonical(ConflictingLkg),
        ConflictingFiles = lists:keyreplace("config/last-known-good.json", 1, Files, {
            "config/last-known-good.json", ConflictingLkgBytes
        }),
        ConflictingManifest = replace_manifest_file(
            Manifest, <<"config/last-known-good.json">>, ConflictingLkgBytes
        ),
        Archives = [
            {unsupported_schema_version, OldManifest, Files},
            {invalid_snapshot, InvalidManifest, InvalidFiles},
            {invalid_snapshot, MissingHistoryManifest, MissingHistoryFiles},
            {invalid_snapshot, ConflictingManifest, ConflictingFiles}
        ],
        ok = write_private(Input, <<>>),
        Paths = [
            Bootstrap,
            maps:get(diameter_file, Fixture),
            filename:join([maps:get(config_state_dir, Fixture), "versions", "1.json"]),
            maps:get(last_known_good, Fixture)
        ],
        Before = [read_private(Path) || Path <- Paths],
        lists:foreach(
            fun({Expected, ArchiveManifest, ArchiveFiles}) ->
                Archive = [
                    {"manifest.json", iolist_to_binary(json:encode(ArchiveManifest))}
                    | ArchiveFiles
                ],
                ok = erl_tar:create(Tar, Archive, []),
                {ok, Encrypted} = opendsc_backup:encrypt_payload(read_private(Tar), Key),
                ok = file:write_file(Input, Encrypted),
                ?assertEqual({error, Expected}, opendsc_backup:restore(Backup#{input => Input})),
                ?assertEqual(Before, [read_private(Path) || Path <- Paths])
            end,
            Archives
        )
    end).

replace_manifest_file(Manifest, Path, Bytes) ->
    Files = [
        case Entry of
            #{<<"relative_path">> := Path} ->
                Entry#{
                    <<"size">> => byte_size(Bytes),
                    <<"sha256">> =>
                        binary:encode_hex(crypto:hash(sha256, Bytes), lowercase)
                };
            _ ->
                Entry
        end
     || Entry <- maps:get(<<"files">>, Manifest)
    ],
    Manifest#{<<"files">> => Files}.

offline_snapshot_surfaces_injected_store_read_failure_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Options = Fixture#{release_root => code:lib_dir(opendsc)},
        prepare_durable_snapshot(Options),
        Hook = fun
            ({primary, read}, _Version) -> {return, {error, eio}};
            (_, _) -> continue
        end,
        Result = opendsc_config_store:with_io_test_hook(Hook, fun() ->
            opendsc_backup:offline_snapshot(Options)
        end),
        ?assertMatch({error, {primary_unavailable, _}}, Result)
    end).

offline_backup_publishes_private_encrypted_artifact_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Options = Fixture#{release_root => code:lib_dir(opendsc)},
        prepare_durable_snapshot(Options),
        Bootstrap = filename:join(maps:get(directory, Fixture), "sys.config"),
        KeyFile = filename:join(maps:get(directory, Fixture), "backup.key"),
        Output = filename:join(maps:get(directory, Fixture), "backup.odsc"),
        ok = file:write_file(Bootstrap, <<"{opendsc,[]}.\n">>, [exclusive]),
        ok = write_private(KeyFile, crypto:strong_rand_bytes(32)),
        {ok, #{path := Output, generation := 1}} = opendsc_backup:create(
            Options#{
                mode => offline,
                bootstrap_file => Bootstrap,
                key_file => KeyFile,
                output => Output,
                external_files => []
            }
        ),
        {ok, Artifact} = file:read_file(Output),
        {ok, Info} = file:read_link_info(Output),
        ?assertEqual(8#600, Info#file_info.mode band 8#777),
        ?assertEqual(1, Info#file_info.links),
        ?assertMatch(<<"ODSCBKUP", _/binary>>, Artifact),
        ?assertMatch(
            {ok, #{backup_id := _, config_generation := 1, file_count := 4}},
            opendsc_backup:verify(#{input => Output, key_file => KeyFile})
        ),
        Plaintext = opendsc_backup:decrypt_payload(Artifact, read_private(KeyFile)),
        {ok, ArchiveFiles} = erl_tar:extract({binary, Plaintext}, [memory]),
        {_, ManifestBytes} = lists:keyfind("manifest.json", 1, ArchiveFiles),
        Manifest = json:decode(ManifestBytes),
        ?assertEqual(1, maps:get(<<"format_version">>, Manifest)),
        ?assertEqual(1, maps:get(<<"config_generation">>, Manifest)),
        ExpectedPaths = [
            <<"bootstrap/sys.config">>,
            <<"config/history/1.json">>,
            <<"config/last-known-good.json">>,
            <<"config/peers.json">>
        ],
        ManifestFiles = maps:get(<<"files">>, Manifest),
        ?assertEqual(
            ExpectedPaths,
            lists:sort([maps:get(<<"relative_path">>, File) || File <- ManifestFiles])
        ),
        lists:foreach(
            fun(File) ->
                Name = binary_to_list(maps:get(<<"relative_path">>, File)),
                {_, Contents} = lists:keyfind(Name, 1, ArchiveFiles),
                ?assertEqual(byte_size(Contents), maps:get(<<"size">>, File)),
                ?assertEqual(
                    binary:encode_hex(crypto:hash(sha256, Contents), lowercase),
                    maps:get(<<"sha256">>, File)
                )
            end,
            ManifestFiles
        ),
        UnsafeDirectory = filename:join(
            code:lib_dir(opendsc),
            ".backup-test-" ++ binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(8)))
        ),
        ok = file:make_dir(UnsafeDirectory),
        ok = file:change_mode(UnsafeDirectory, 8#700),
        try
            UnsafeOutput = filename:join(UnsafeDirectory, "inside-release.odsc"),
            ?assertEqual(
                {error, invalid_output_path},
                opendsc_backup:create(
                    Options#{
                        mode => offline,
                        bootstrap_file => Bootstrap,
                        key_file => KeyFile,
                        output => UnsafeOutput,
                        external_files => []
                    }
                )
            )
        after
            ok = file:del_dir(UnsafeDirectory)
        end,
        OversizedBootstrap = filename:join(maps:get(directory, Fixture), "oversized.sys.config"),
        OversizedOutput = filename:join(maps:get(directory, Fixture), "oversized.odsc"),
        ok = file:write_file(OversizedBootstrap, binary:copy(<<"x">>, 1048577), [exclusive]),
        ?assertEqual(
            {error, source_too_large},
            opendsc_backup:create(
                Options#{
                    mode => offline,
                    bootstrap_file => OversizedBootstrap,
                    key_file => KeyFile,
                    output => OversizedOutput,
                    external_files => []
                }
            )
        ),
        ?assertEqual({error, enoent}, file:read_link_info(OversizedOutput)),
        BadOutput = filename:join(maps:get(directory, Fixture), "bad-key.odsc"),
        ok = file:change_mode(KeyFile, 8#644),
        ?assertEqual(
            {error, invalid_key_file},
            opendsc_backup:create(
                Options#{
                    mode => offline,
                    bootstrap_file => Bootstrap,
                    key_file => KeyFile,
                    output => BadOutput,
                    external_files => []
                }
            )
        ),
        ?assertEqual({error, enoent}, file:read_link_info(BadOutput))
    end).

artifact_write_failure_is_visible_and_unpublished_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Options = Fixture#{release_root => code:lib_dir(opendsc)},
        prepare_durable_snapshot(Options),
        Bootstrap = filename:join(maps:get(directory, Fixture), "sys.config"),
        KeyFile = filename:join(maps:get(directory, Fixture), "backup.key"),
        Output = filename:join(maps:get(directory, Fixture), "backup.odsc"),
        ok = file:write_file(Bootstrap, <<"{opendsc,[]}.\n">>, [exclusive]),
        ok = write_private(KeyFile, crypto:strong_rand_bytes(32)),
        Hook = fun
            (artifact_write, _Path) -> {error, eio};
            (_, _) -> continue
        end,
        Result = opendsc_backup:with_io_test_hook(Hook, fun() ->
            opendsc_backup:create(
                Options#{
                    mode => offline,
                    bootstrap_file => Bootstrap,
                    key_file => KeyFile,
                    output => Output,
                    external_files => []
                }
            )
        end),
        ?assertEqual({error, {artifact_write_failed, eio}}, Result),
        ?assertEqual({error, enoent}, file:read_link_info(Output)),
        {ok, Entries} = file:list_dir(maps:get(directory, Fixture)),
        ?assertEqual(
            ["backup.key", "current.json", "state", "sys.config"],
            lists:sort(Entries)
        )
    end).

source_mutation_during_capture_prevents_publication_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Options = Fixture#{release_root => code:lib_dir(opendsc)},
        prepare_durable_snapshot(Options),
        Bootstrap = filename:join(maps:get(directory, Fixture), "sys.config"),
        KeyFile = filename:join(maps:get(directory, Fixture), "backup.key"),
        Output = filename:join(maps:get(directory, Fixture), "backup.odsc"),
        ok = file:write_file(Bootstrap, <<"{opendsc,[]}.\n">>, [exclusive]),
        ok = write_private(KeyFile, crypto:strong_rand_bytes(32)),
        Hook = fun
            (source_revalidation, SourcePath) when SourcePath =:= Bootstrap ->
                ok = file:write_file(SourcePath, <<"changed">>),
                continue;
            (_, _) ->
                continue
        end,
        Result = opendsc_backup:with_io_test_hook(Hook, fun() ->
            opendsc_backup:create(
                Options#{
                    mode => offline,
                    bootstrap_file => Bootstrap,
                    key_file => KeyFile,
                    output => Output,
                    external_files => []
                }
            )
        end),
        ?assertEqual({error, source_changed}, Result),
        ?assertEqual({error, enoent}, file:read_link_info(Output))
    end).

management_backup_listing_and_metadata_are_bounded_and_scoped_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Options = Fixture#{release_root => code:lib_dir(opendsc)},
        prepare_durable_snapshot(Options),
        Directory = filename:join(maps:get(directory, Fixture), "backups"),
        ok = file:make_dir(Directory),
        ok = file:change_mode(Directory, 8#700),
        Bootstrap = filename:join(maps:get(directory, Fixture), "sys.config"),
        KeyFile = filename:join(maps:get(directory, Fixture), "backup.key"),
        ok = file:write_file(Bootstrap, <<"{opendsc,[]}.\n">>, [exclusive]),
        ok = write_private(KeyFile, crypto:strong_rand_bytes(32)),
        BaseOptions = Options#{
            mode => offline,
            bootstrap_file => Bootstrap,
            key_file => KeyFile,
            external_files => []
        },
        {BackupIds, ExpectedMetadata} =
            lists:mapfoldl(
                fun(Index, Acc) ->
                    Output = filename:join(Directory, "artifact-" ++ integer_to_list(Index)),
                    {ok, #{backup_id := BackupId, generation := Generation}} =
                        opendsc_backup:create(BaseOptions#{output => Output}),
                    ScopedPath = filename:join(Directory, binary_to_list(BackupId) ++ ".odsc"),
                    ok = file:rename(Output, ScopedPath),
                    {BackupId, [{BackupId, Generation} | Acc]}
                end,
                [],
                [1, 2]
            ),
        with_backup_view_environment(Directory, KeyFile, fun() ->
            {ok, FirstPage} = opendsc_backup:list(#{limit => 1}),
            [First] = maps:get(items, FirstPage),
            Cursor = maps:get(next_cursor, FirstPage),
            ?assert(is_binary(Cursor)),
            {ok, SecondPage} = opendsc_backup:list(#{limit => 1, cursor => Cursor}),
            [Second] = maps:get(items, SecondPage),
            ?assertEqual(
                lists:sort(BackupIds),
                lists:sort([maps:get(backup_id, First), maps:get(backup_id, Second)])
            ),
            ?assertEqual(
                lists:sort(BackupIds),
                lists:sort([
                    maps:get(backup_id, Item)
                 || Item <- maps:get(
                        items,
                        element(
                            2,
                            opendsc_backup:list(#{limit => 2})
                        )
                    )
                ])
            ),
            lists:foreach(
                fun(#{backup_id := BackupId, configuration_version := Generation}) ->
                    ?assert(lists:member({BackupId, Generation}, ExpectedMetadata)),
                    ?assertMatch(
                        {ok, #{backup_id := BackupId, verified := true}},
                        opendsc_backup:metadata(BackupId)
                    )
                end,
                [First, Second]
            )
        end)
    end).

management_backup_metadata_rejects_untrusted_identifiers_and_files_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Directory = filename:join(maps:get(directory, Fixture), "backups"),
        ok = file:make_dir(Directory),
        ok = file:change_mode(Directory, 8#700),
        KeyFile = filename:join(maps:get(directory, Fixture), "backup.key"),
        ok = write_private(KeyFile, crypto:strong_rand_bytes(32)),
        with_backup_view_environment(Directory, KeyFile, fun() ->
            ?assertEqual({error, invalid_backup_id}, opendsc_backup:metadata(<<"../secret">>)),
            ?assertEqual(
                {error, not_found},
                opendsc_backup:metadata(<<"0123456789abcdef0123456789abcdef">>)
            ),
            LinkId = <<"0123456789abcdef0123456789abcdef">>,
            Link = filename:join(Directory, binary_to_list(LinkId) ++ ".odsc"),
            Target = filename:join(maps:get(directory, Fixture), "outside.odsc"),
            ok = file:write_file(Target, <<"not a backup">>, [exclusive]),
            ok = file:make_symlink(Target, Link),
            ?assertMatch({error, _}, opendsc_backup:metadata(LinkId)),
            ok = file:delete(Link),
            ok = file:change_mode(Directory, 8#755),
            ?assertEqual({error, invalid_backup_directory}, opendsc_backup:list(#{limit => 1}))
        end)
    end).

management_backup_create_and_restore_use_server_paths_test() ->
    with_live_backup_manager(fun(#{backup_directory := Directory, backup_key_file := KeyFile}) ->
        with_backup_view_environment(Directory, KeyFile, fun() ->
            ?assert(erlang:function_exported(opendsc_backup, create, 1)),
            ?assert(erlang:function_exported(opendsc_backup, verify, 1)),
            ?assert(erlang:function_exported(opendsc_backup, restore, 1)),
            {ok, #{backup_id := BackupId, generation := 1}} = opendsc_backup:create_managed(),
            ?assertMatch(
                {ok, #{backup_id := BackupId, verified := true}},
                opendsc_backup:metadata(BackupId)
            ),
            ?assertEqual(
                {error, {version_conflict, 1}}, opendsc_backup:restore_managed(BackupId, 2)
            ),
            ?assertEqual({error, node_running}, opendsc_backup:restore_managed(BackupId, 1)),
            Artifact = filename:join(Directory, binary_to_list(BackupId) ++ ".odsc"),
            {ok, Bytes} = file:read_file(Artifact),
            ok = file:write_file(Artifact, flip_byte(Bytes, byte_size(Bytes) - 1)),
            ?assertEqual(
                {error, invalid_authentication},
                opendsc_backup:metadata(BackupId)
            ),
            ?assertEqual({error, invalid_authentication}, opendsc_backup:list(#{})),
            ?assertEqual(
                {error, invalid_authentication},
                opendsc_backup:restore_managed(BackupId, 1)
            )
        end)
    end).

managed_backup_restores_after_manager_shutdown_test() ->
    with_live_backup_manager(fun(#{manager_pid := ManagerPid} = Settings) ->
        Directory = maps:get(backup_directory, Settings),
        Bootstrap = maps:get(backup_bootstrap_file, Settings),
        KeyFiles = maps:get(pseudonym_key_files, Settings),
        Mappings = maps:get(pseudonym_store_file, Settings),
        with_pseudonym_store_path(Mappings, fun() ->
            {ok, StorePid} = opendsc_state_store_ets:start_link(),
            PreviousRing = persistent_term:get({opendsc, pseudonym_key_ring}, undefined),
            try
                ok = file:delete(Mappings),
                Key1 = read_private(maps:get(<<"k1">>, KeyFiles)),
                Key2 = read_private(maps:get(<<"k2">>, KeyFiles)),
                Ring1 = #{active_key_id => <<"k1">>, keys => #{<<"k1">> => Key1}},
                {ok, BeforeRotation} = opendsc_pseudonym:issue(
                    <<"partner-a">>,
                    <<"mme-before.internal.example">>,
                    <<"partner.example">>,
                    Ring1,
                    30
                ),
                {ok, Ring2} = opendsc_pseudonym_keys:rotate(
                    Ring1#{keys => #{<<"k1">> => Key1, <<"k2">> => Key2}},
                    <<"k2">>
                ),
                {ok, AfterRotation} = opendsc_pseudonym:issue(
                    <<"partner-a">>,
                    <<"mme-after.internal.example">>,
                    <<"partner.example">>,
                    Ring2,
                    30
                ),
                ok = gen_server:stop(StorePid),
                with_backup_view_environment(
                    Directory, maps:get(backup_key_file, Settings), fun() ->
                        {ok, #{backup_id := BackupId}} = opendsc_backup:create_managed(),
                        OriginalBootstrap = read_private(Bootstrap),
                        OriginalKeys = maps:map(
                            fun(_KeyId, Path) -> read_private(Path) end, KeyFiles
                        ),
                        OriginalMappings = read_private(Mappings),
                        ok = file:write_file(Bootstrap, <<"changed bootstrap">>),
                        ok = file:write_file(Mappings, <<"changed mappings">>),
                        maps:foreach(
                            fun(_KeyId, Path) ->
                                ok = file:write_file(Path, <<"changed pseudonym key">>)
                            end,
                            KeyFiles
                        ),
                        ok = gen_server:stop(ManagerPid),
                        with_offline_backup_environment(Settings, fun() ->
                            {ok, #{backup_id := BackupId}} =
                                opendsc_backup:restore_managed(BackupId, 1),
                            ?assertEqual(OriginalBootstrap, read_private(Bootstrap)),
                            ?assertEqual(
                                OriginalKeys,
                                maps:map(
                                    fun(_KeyId, Path) -> read_private(Path) end, KeyFiles
                                )
                            ),
                            ?assertEqual(OriginalMappings, read_private(Mappings)),
                            {ok, RestoredStorePid} = opendsc_state_store_ets:start_link(),
                            try
                                BootstrapSettings = #{
                                    pseudonym_active_key_id => <<"k2">>,
                                    pseudonym_key_file => maps:get(<<"k2">>, KeyFiles),
                                    pseudonym_key_files => KeyFiles
                                },
                                {ok, #{ring := RestoredRing}} =
                                    opendsc_pseudonym_keys:init(BootstrapSettings),
                                ?assertEqual(
                                    {ok, <<"mme-before.internal.example">>},
                                    opendsc_pseudonym:resolve(
                                        <<"partner-a">>,
                                        BeforeRotation,
                                        <<"partner.example">>,
                                        RestoredRing
                                    )
                                ),
                                ?assertEqual(
                                    {ok, <<"mme-after.internal.example">>},
                                    opendsc_pseudonym:resolve(
                                        <<"partner-a">>,
                                        AfterRotation,
                                        <<"partner.example">>,
                                        RestoredRing
                                    )
                                )
                            after
                                ok = gen_server:stop(RestoredStorePid)
                            end
                        end)
                    end
                )
            after
                case PreviousRing of
                    undefined -> persistent_term:erase({opendsc, pseudonym_key_ring});
                    _ -> persistent_term:put({opendsc, pseudonym_key_ring}, PreviousRing)
                end,
                case is_process_alive(StorePid) of
                    true -> ok = gen_server:stop(StorePid);
                    false -> ok
                end
            end
        end)
    end).

offline_restore_replaces_complete_configuration_set_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Options = Fixture#{release_root => code:lib_dir(opendsc)},
        prepare_durable_snapshot(Options),
        Bootstrap = filename:join(maps:get(directory, Fixture), "sys.config"),
        KeyFile = filename:join(maps:get(directory, Fixture), "backup.key"),
        Output = filename:join(maps:get(directory, Fixture), "backup.odsc"),
        ok = file:write_file(Bootstrap, <<"{opendsc,[]}.\n">>, [exclusive]),
        ok = write_private(KeyFile, crypto:strong_rand_bytes(32)),
        BackupOptions = Options#{
            bootstrap_file => Bootstrap,
            key_file => KeyFile,
            output => Output,
            external_files => []
        },
        {ok, Expected} = opendsc_backup:offline_snapshot(Options),
        {ok, #{backup_id := BackupId}} = opendsc_backup:create(
            BackupOptions#{mode => offline}
        ),
        ok = file:write_file(Bootstrap, <<"changed bootstrap">>),
        ok = file:write_file(maps:get(diameter_file, Fixture), <<"changed primary">>),
        ok = file:write_file(
            filename:join([maps:get(config_state_dir, Fixture), "versions", "1.json"]),
            <<"changed history">>
        ),
        ok = file:write_file(maps:get(last_known_good, Fixture), <<"changed lkg">>),
        ?assertEqual(
            {ok, #{backup_id => BackupId}},
            opendsc_backup:restore(BackupOptions#{input => Output})
        ),
        ?assertEqual(maps:get(primary, Expected), read_private(maps:get(diameter_file, Fixture))),
        ?assertEqual(
            maps:get(last_known_good, Expected),
            read_private(maps:get(last_known_good, Fixture))
        ),
        ?assertEqual(
            hd(maps:get(history, Expected)),
            read_private(
                filename:join([maps:get(config_state_dir, Fixture), "versions", "1.json"])
            )
        ),
        ?assertEqual(<<"{opendsc,[]}.\n">>, read_private(Bootstrap)),
        ?assertEqual(
            {error, enoent},
            file:read_link_info(
                filename:join(maps:get(config_state_dir, Fixture), ".restore-journal.json")
            )
        )
    end).

restore_rejects_tampered_archive_without_changing_destinations_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Options = Fixture#{release_root => code:lib_dir(opendsc)},
        prepare_durable_snapshot(Options),
        Bootstrap = filename:join(maps:get(directory, Fixture), "sys.config"),
        KeyFile = filename:join(maps:get(directory, Fixture), "backup.key"),
        Output = filename:join(maps:get(directory, Fixture), "backup.odsc"),
        ok = file:write_file(Bootstrap, <<"{opendsc,[]}.\n">>, [exclusive]),
        ok = write_private(KeyFile, crypto:strong_rand_bytes(32)),
        {ok, _} = opendsc_backup:create(
            Options#{
                mode => offline,
                bootstrap_file => Bootstrap,
                key_file => KeyFile,
                output => Output,
                external_files => []
            }
        ),
        Original = read_private(maps:get(diameter_file, Fixture)),
        {ok, Artifact} = file:read_file(Output),
        ok = file:write_file(Output, flip_byte(Artifact, byte_size(Artifact) - 1)),
        ?assertMatch(
            {error, invalid_authentication},
            opendsc_backup:restore(
                Options#{
                    input => Output,
                    key_file => KeyFile,
                    bootstrap_file => Bootstrap,
                    external_files => []
                }
            )
        ),
        ?assertEqual(Original, read_private(maps:get(diameter_file, Fixture)))
    end).

authenticated_inconsistent_backups_are_never_restored_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(#{directory := Directory} = Fixture) ->
        Options = Fixture#{release_root => code:lib_dir(opendsc)},
        prepare_durable_snapshot(Options),
        Bootstrap = filename:join(Directory, "sys.config"),
        KeyFile = filename:join(Directory, "backup.key"),
        Source = filename:join(Directory, "original.odsc"),
        Input = filename:join(Directory, "damaged.odsc"),
        Tar = filename:join(Directory, "payload.tar"),
        Key = crypto:strong_rand_bytes(32),
        ok = write_private(KeyFile, Key),
        ok = write_private(Bootstrap, <<"original bootstrap">>),
        Backup = Options#{bootstrap_file => Bootstrap, key_file => KeyFile, external_files => []},
        {ok, _} = opendsc_backup:create(Backup#{mode => offline, output => Source}),
        Plaintext = opendsc_backup:decrypt_payload(read_private(Source), Key),
        {ok, Members} = erl_tar:extract({binary, Plaintext}, [memory]),
        Files = lists:keydelete("manifest.json", 1, Members),
        Manifest = json:decode(proplists:get_value("manifest.json", Members)),
        [Entry | OtherEntries] = maps:get(<<"files">>, Manifest),
        WithManifest = fun(Document) ->
            [{"manifest.json", iolist_to_binary(json:encode(Document))} | Files]
        end,
        ok = write_private(Input, <<>>),
        ok = file:write_file(Bootstrap, <<"current bootstrap">>),
        Peers = maps:get(diameter_file, Fixture),
        OriginalPeers = read_private(Peers),
        lists:foreach(
            fun({Expected, Archive}) ->
                Payload =
                    case is_binary(Archive) of
                        true ->
                            Archive;
                        false ->
                            ok = erl_tar:create(Tar, Archive, []),
                            read_private(Tar)
                    end,
                {ok, Encrypted} = opendsc_backup:encrypt_payload(Payload, Key),
                ok = file:write_file(Input, Encrypted),
                ?assertEqual({error, Expected}, opendsc_backup:verify(Backup#{input => Input})),
                ?assertEqual({error, Expected}, opendsc_backup:restore(Backup#{input => Input})),
                ?assertEqual(<<"current bootstrap">>, read_private(Bootstrap)),
                ?assertEqual(OriginalPeers, read_private(Peers))
            end,
            [
                {invalid_archive, <<"not a tar archive">>},
                {invalid_archive, Files},
                {invalid_manifest, [{"manifest.json", <<"{">>} | Files]},
                {invalid_manifest, [{"manifest.json", <<"{}">>} | Files]},
                {invalid_manifest, WithManifest(Manifest#{<<"files">> => [null]})},
                {invalid_manifest, WithManifest(Manifest#{<<"files">> => #{}})},
                {invalid_manifest,
                    WithManifest(Manifest#{
                        <<"files">> => [
                            Entry#{<<"sha256">> => binary:copy(<<"g">>, 64)} | OtherEntries
                        ]
                    })},
                {invalid_manifest, WithManifest(Manifest#{<<"schema_version">> => -1})},
                {invalid_archive, lists:keydelete("config/peers.json", 1, Members)},
                {invalid_archive,
                    lists:keyreplace("config/peers.json", 1, Members, {
                        "config/peers.json", <<"file does not match the manifest">>
                    })}
            ]
        )
    end).

interrupted_restore_is_rolled_back_before_startup_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Options = Fixture#{release_root => code:lib_dir(opendsc)},
        prepare_durable_snapshot(Options),
        Bootstrap = filename:join(maps:get(directory, Fixture), "sys.config"),
        KeyFile = filename:join(maps:get(directory, Fixture), "backup.key"),
        Output = filename:join(maps:get(directory, Fixture), "backup.odsc"),
        ok = file:write_file(Bootstrap, <<"{opendsc,[]}.\n">>, [exclusive]),
        ok = write_private(KeyFile, crypto:strong_rand_bytes(32)),
        BackupOptions = Options#{
            mode => offline,
            bootstrap_file => Bootstrap,
            key_file => KeyFile,
            output => Output,
            external_files => []
        },
        {ok, _} = opendsc_backup:create(BackupOptions),
        ok = file:write_file(Bootstrap, <<"old bootstrap">>),
        ok = file:write_file(maps:get(diameter_file, Fixture), <<"old primary">>),
        ok = file:write_file(
            filename:join([maps:get(config_state_dir, Fixture), "versions", "1.json"]),
            <<"old history">>
        ),
        ok = file:write_file(maps:get(last_known_good, Fixture), <<"old lkg">>),
        OriginalFiles = [
            Bootstrap,
            maps:get(diameter_file, Fixture),
            maps:get(last_known_good, Fixture),
            filename:join([maps:get(config_state_dir, Fixture), "versions", "1.json"])
        ],
        Original = [{Path, read_private(Path)} || Path <- OriginalFiles],
        Parent = self(),
        Hook = fun
            (restore_after_publish, _Path) -> exit(kill);
            (_, _) -> continue
        end,
        {Worker, Monitor} = spawn_monitor(fun() ->
            Parent !
                {restore_result, self(),
                    opendsc_backup:with_io_test_hook(Hook, fun() ->
                        opendsc_backup:restore(BackupOptions#{input => Output})
                    end)}
        end),
        receive
            {restore_result, Worker, Result} -> error({restore_returned, Result});
            {'DOWN', Monitor, process, Worker, kill} -> ok;
            {'DOWN', Monitor, process, Worker, Reason} -> error({restore_worker_failed, Reason})
        after 5000 ->
            error(restore_worker_timeout)
        end,
        ?assertEqual(ok, opendsc_backup:recover_restore(Options)),
        ?assertEqual(
            Original,
            [{Path, read_private(Path)} || Path <- OriginalFiles]
        ),
        ?assertEqual(
            {error, enoent},
            file:read_link_info(
                filename:join(maps:get(config_state_dir, Fixture), ".restore-journal.json")
            )
        )
    end).

failed_restore_removes_new_external_destination_and_preserves_prior_config_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(#{directory := Directory} = Fixture) ->
        Options = Fixture#{release_root => code:lib_dir(opendsc)},
        prepare_durable_snapshot(Options),
        Bootstrap = filename:join(Directory, "sys.config"),
        KeyFile = filename:join(Directory, "backup.key"),
        Artifact = filename:join(Directory, "backup.odsc"),
        Certificate = filename:join(Directory, "original.pem"),
        Destination = filename:join(Directory, "restored.pem"),
        ExternalPath = <<"external/server.pem">>,
        ok = write_private(Bootstrap, <<"archived bootstrap">>),
        ok = write_private(KeyFile, crypto:strong_rand_bytes(32)),
        ok = write_private(Certificate, <<"archived certificate">>),
        Common = Options#{bootstrap_file => Bootstrap, key_file => KeyFile},
        {ok, #{backup_id := BackupId}} = opendsc_backup:create(Common#{
            mode => offline,
            output => Artifact,
            external_files => [#{relative_path => ExternalPath, path => Certificate}]
        }),
        ok = file:write_file(Bootstrap, <<"current bootstrap">>),
        Restore = Common#{
            input => Artifact,
            external_files => [#{relative_path => ExternalPath, path => Destination}]
        },
        Hook = fun
            (restore_after_publish, Path) when Path =:= Destination -> {error, eio};
            (_, _) -> continue
        end,
        ?assertEqual(
            {error, {restore_interrupted, eio}},
            opendsc_backup:with_io_test_hook(Hook, fun() -> opendsc_backup:restore(Restore) end)
        ),
        ?assertEqual({error, enoent}, file:read_link_info(Destination)),
        ?assertEqual(<<"current bootstrap">>, read_private(Bootstrap)),
        ?assertEqual(
            {error, enoent},
            file:read_link_info(
                filename:join(maps:get(config_state_dir, Fixture), ".restore-journal.json")
            )
        ),
        ?assertEqual({ok, #{backup_id => BackupId}}, opendsc_backup:restore(Restore)),
        ?assertEqual(<<"archived certificate">>, read_private(Destination)),
        ?assertEqual(<<"archived bootstrap">>, read_private(Bootstrap))
    end).

restore_recovery_rejects_malformed_journal_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Journal = filename:join(maps:get(config_state_dir, Fixture), ".restore-journal.json"),
        ok = file:write_file(Journal, <<"{}">>, [exclusive]),
        ok = file:change_mode(Journal, 8#600),
        ?assertEqual(
            {error, invalid_restore_journal},
            opendsc_backup:recover_restore(Fixture)
        ),
        ?assertEqual(<<"{}">>, read_private(Journal))
    end).

prepare_durable_snapshot(Options) ->
    {ok, Operational, _} = opendsc_config_schema:decode(
        #{<<"schema_version">> => 1, <<"peers">> => []}, #{}
    ),
    prepare_operational_snapshot(Options, Operational).

prepare_operational_snapshot(Options, Operational) ->
    {ok, Store0} = opendsc_config_store:prepare(Options),
    {ok, Document} = opendsc_config_store:document(1, Operational),
    {ok, Store1} = opendsc_config_store:publish(Store0, Document, [Document]),
    {ok, _Store2} = opendsc_config_store:promote(Store1, Document).

write_private(Path, Bytes) ->
    {ok, File} = file:open(Path, [write, raw, binary, exclusive]),
    try
        ok = file:change_mode(Path, 8#600),
        ok = file:write(File, Bytes)
    after
        ok = file:close(File)
    end.

write_pseudonym_mappings(Path) ->
    {ok, Table} = dets:open_file(opendsc_backup_test_mapping_table, [
        {file, Path}, {type, set}
    ]),
    Token = <<"aaaaaaaaaaaaaaaaaaaaaaaaaa">>,
    Record = #{
        format_version => 1,
        partner_id => <<"partner-a">>,
        canonical_host => <<"mme.internal.example">>,
        original_host => <<"MME.internal.example">>,
        key_id => <<"k1">>,
        token => Token,
        pseudonym => <<"k1.", Token/binary, ".partner.example">>,
        issued_at => 1,
        expires_at => 2592001
    },
    ok = dets:insert(Table, {
        {pseudonym_forward, <<"partner-a">>, <<"mme.internal.example">>},
        Record
    }),
    ok = dets:insert(Table, {
        {pseudonym_reverse, <<"partner-a">>, <<"k1">>, Token},
        Record
    }),
    ok = dets:close(Table),
    ok = file:change_mode(Path, 8#600).

read_private(Path) ->
    {ok, Bytes} = file:read_file(Path),
    Bytes.

with_pseudonym_store_path(Path, Fun) ->
    Previous = application:get_env(opendsc, pseudonym_store_file),
    ok = application:set_env(opendsc, pseudonym_store_file, Path),
    try
        Fun()
    after
        case Previous of
            {ok, Value} -> ok = application:set_env(opendsc, pseudonym_store_file, Value);
            undefined -> ok = application:unset_env(opendsc, pseudonym_store_file)
        end
    end.

with_backup_view_environment(Directory, KeyFile, Fun) ->
    Previous = [
        {backup_directory, application:get_env(opendsc, backup_directory)},
        {backup_key_file, application:get_env(opendsc, backup_key_file)}
    ],
    ok = application:set_env(opendsc, backup_directory, Directory),
    ok = application:set_env(opendsc, backup_key_file, KeyFile),
    try
        Fun()
    after
        lists:foreach(
            fun
                ({Key, {ok, Value}}) -> ok = application:set_env(opendsc, Key, Value);
                ({Key, undefined}) -> ok = application:unset_env(opendsc, Key)
            end,
            Previous
        )
    end.

with_offline_backup_environment(Settings, Fun) ->
    Environment =
        (maps:with(
            [
                backup_directory,
                backup_key_file,
                backup_bootstrap_file,
                diameter_file,
                config_state_dir,
                pseudonym_key_file,
                pseudonym_key_files
            ],
            Settings
        ))#{
            pseudonym_store_file =>
                filename:join(maps:get(config_state_dir, Settings), "pseudonym-mappings.dets")
        },
    Previous = [{Key, application:get_env(opendsc, Key)} || Key <- maps:keys(Environment)],
    maps:foreach(
        fun(Key, Value) -> ok = application:set_env(opendsc, Key, Value) end,
        Environment
    ),
    try
        Fun()
    after
        lists:foreach(
            fun
                ({Key, {ok, Value}}) -> ok = application:set_env(opendsc, Key, Value);
                ({Key, undefined}) -> ok = application:unset_env(opendsc, Key)
            end,
            Previous
        )
    end.

with_live_backup_manager(Fun) ->
    opendsc_config_test_support:with_alarm_stub(fun() ->
        opendsc_config_test_support:with_fixture("/tmp", fun(#{directory := Directory} = Fixture) ->
            Options = Fixture#{release_root => code:lib_dir(opendsc)},
            prepare_durable_snapshot(Options),
            BackupDirectory = filename:join(Directory, "backups"),
            ok = file:make_dir(BackupDirectory),
            ok = file:change_mode(BackupDirectory, 8#700),
            BackupKeyFile = filename:join(Directory, "backup.key"),
            ok = write_private(BackupKeyFile, crypto:strong_rand_bytes(32)),
            BootstrapFile = filename:join(Directory, "sys.config"),
            PseudonymActiveKey = filename:join(Directory, "pseudonym-active.key"),
            PseudonymRetainedKey = filename:join(Directory, "pseudonym-retained.key"),
            PseudonymMappings = filename:join(
                maps:get(config_state_dir, Fixture), "pseudonym-mappings.dets"
            ),
            ok = file:write_file(BootstrapFile, <<"{opendsc,[]}.\n">>, [exclusive]),
            ok = write_private(PseudonymActiveKey, crypto:strong_rand_bytes(32)),
            ok = write_private(PseudonymRetainedKey, crypto:strong_rand_bytes(32)),
            ok = write_pseudonym_mappings(PseudonymMappings),
            {ok, Bootstrap} = opendsc_config:bootstrap(#{
                origin_host => <<"opendsc.example.net">>,
                origin_realm => <<"example.net">>,
                diameter_file => maps:get(diameter_file, Fixture),
                config_state_dir => maps:get(config_state_dir, Fixture),
                capture_directory => filename:join(Directory, "capture"),
                capture_storage_quota_bytes => 1048576,
                backup_directory => BackupDirectory,
                backup_key_file => BackupKeyFile,
                backup_bootstrap_file => BootstrapFile,
                pseudonym_key_file => PseudonymActiveKey,
                pseudonym_active_key_id => <<"k2">>,
                pseudonym_key_files => #{
                    <<"k1">> => PseudonymRetainedKey,
                    <<"k2">> => PseudonymActiveKey
                }
            }),
            {ok, Store} = opendsc_config_store:prepare(Options),
            {ok, Pid} = opendsc_config:start_link(#{bootstrap => Bootstrap, store => Store}),
            try
                ok = opendsc_config:commit_boot(),
                {ok, _} = opendsc_config:confirm_start(),
                Fun(#{
                    backup_directory => BackupDirectory,
                    backup_key_file => BackupKeyFile,
                    backup_bootstrap_file => BootstrapFile,
                    diameter_file => maps:get(diameter_file, Fixture),
                    config_state_dir => maps:get(config_state_dir, Fixture),
                    pseudonym_key_file => maps:get(pseudonym_key_file, Bootstrap),
                    pseudonym_key_files => maps:get(pseudonym_key_files, Bootstrap),
                    pseudonym_store_file => PseudonymMappings,
                    manager_pid => Pid
                })
            after
                case is_process_alive(Pid) of
                    true -> ok = gen_server:stop(Pid);
                    false -> ok
                end
            end
        end)
    end).

per_source_limits_are_inclusive_test() ->
    Limits = opendsc_backup:limits(),
    SourceBytes = maps:get(source_bytes, Limits),
    maps:foreach(
        fun(Kind, MaxBytes) ->
            ?assertEqual(ok, opendsc_backup:validate_sources([{Kind, MaxBytes}])),
            ?assertEqual(
                {error, {source_too_large, Kind}},
                opendsc_backup:validate_sources([{Kind, MaxBytes + 1}])
            )
        end,
        SourceBytes
    ).

source_count_limits_are_inclusive_test() ->
    Limits = opendsc_backup:limits(),
    SourceCounts = maps:get(source_counts, Limits),
    maps:foreach(
        fun(Kind, MaxCount) ->
            AtLimit = lists:duplicate(MaxCount, {Kind, 0}),
            ?assertEqual(ok, opendsc_backup:validate_sources(AtLimit)),
            ?assertMatch(
                {error, {source_count_exceeded, Kind}},
                opendsc_backup:validate_sources([{Kind, 0} | AtLimit])
            )
        end,
        SourceCounts
    ).

plaintext_and_chunk_limits_are_inclusive_test() ->
    #{chunk_bytes := ChunkBytes, max_chunks := MaxChunks, max_plaintext_bytes := MaxBytes} =
        opendsc_backup:limits(),
    ?assertEqual(MaxChunks, MaxBytes div ChunkBytes),
    ?assertEqual(MaxChunks, opendsc_backup:chunk_count(MaxBytes)),
    ?assertEqual({error, archive_too_large}, opendsc_backup:chunk_count(MaxBytes + 1)),
    ?assertEqual(0, opendsc_backup:chunk_count(0)).

archive_member_limit_is_inclusive_test() ->
    #{max_members := MaxMembers} = opendsc_backup:limits(),
    ?assertEqual(ok, opendsc_backup:validate_member_count(MaxMembers)),
    ?assertEqual(
        {error, too_many_members},
        opendsc_backup:validate_member_count(MaxMembers + 1)
    ).

encrypted_artifact_limit_is_inclusive_test() ->
    #{max_archive_bytes := MaxBytes} = opendsc_backup:limits(),
    ?assertEqual(ok, opendsc_backup:validate_archive_size(MaxBytes)),
    ?assertEqual(
        {error, archive_too_large},
        opendsc_backup:validate_archive_size(MaxBytes + 1)
    ).

encrypted_chunks_roundtrip_and_bind_order_test() ->
    Key = crypto:strong_rand_bytes(32),
    Plaintext = binary:copy(<<"p">>, 1048576 + 17),
    {ok, Artifact} = opendsc_backup:encrypt_payload(Plaintext, Key),
    ?assertEqual(Plaintext, opendsc_backup:decrypt_payload(Artifact, Key)),
    <<_:10/binary, NoncePrefix:4/binary, _/binary>> = Artifact,
    Nonces = [
        opendsc_backup:chunk_nonce_test(NoncePrefix, Index)
     || Index <- lists:seq(0, 63)
    ],
    ?assertEqual(64, length(lists:usort(Nonces))),
    ?assertEqual(
        {error, invalid_authentication},
        opendsc_backup:decrypt_payload(Artifact, crypto:strong_rand_bytes(32))
    ),
    ?assertEqual(
        {error, invalid_authentication},
        opendsc_backup:decrypt_payload(flip_byte(Artifact, byte_size(Artifact) - 1), Key)
    ),
    ?assertEqual(
        {error, invalid_authentication},
        opendsc_backup:decrypt_payload(flip_byte(Artifact, 86), Key)
    ),
    ?assertEqual(
        {error, invalid_authentication},
        opendsc_backup:decrypt_payload(swap_first_two_chunks(Artifact), Key)
    ),
    ?assertEqual({error, invalid_credential}, opendsc_backup:encrypt_payload(Plaintext, <<0>>)),
    ?assertEqual({error, invalid_credential}, opendsc_backup:decrypt_payload(Artifact, <<0>>)).

encrypted_header_is_authenticated_test() ->
    Key = crypto:strong_rand_bytes(32),
    {ok, Artifact} = opendsc_backup:encrypt_payload(<<"payload">>, Key),
    ?assertEqual(
        {error, invalid_authentication},
        opendsc_backup:decrypt_payload(flip_byte(Artifact, 10), Key)
    ),
    ?assertEqual(
        {error, invalid_authentication},
        opendsc_backup:decrypt_payload(flip_byte(Artifact, 66), Key)
    ).

encrypted_container_rejects_truncation_trailing_data_and_final_marker_tampering_test() ->
    Key = crypto:strong_rand_bytes(32),
    {ok, Artifact} = opendsc_backup:encrypt_payload(binary:copy(<<"x">>, 1048576), Key),
    ?assertEqual(
        {error, invalid_format},
        opendsc_backup:decrypt_payload(binary:part(Artifact, 0, byte_size(Artifact) - 1), Key)
    ),
    ?assertEqual(
        {error, invalid_format},
        opendsc_backup:decrypt_payload(<<Artifact/binary, 0>>, Key)
    ),
    ?assertEqual(
        {error, invalid_authentication},
        opendsc_backup:decrypt_payload(flip_byte(Artifact, 86), Key)
    ).

encrypted_container_rejects_invalid_chunk_framing_test() ->
    Key = crypto:strong_rand_bytes(32),
    {ok, Artifact} = opendsc_backup:encrypt_payload(<<"payload">>, Key),
    ?assertEqual(
        {error, invalid_format},
        opendsc_backup:decrypt_payload(set_byte(Artifact, 85, 0), Key)
    ),
    ?assertEqual(
        {error, invalid_format},
        opendsc_backup:decrypt_payload(set_byte(Artifact, 86, 2), Key)
    ).

encrypted_containers_use_fresh_wrapped_data_keys_test() ->
    Credential = crypto:strong_rand_bytes(32),
    {ok, First} = opendsc_backup:encrypt_payload(<<"same payload">>, Credential),
    {ok, Second} = opendsc_backup:encrypt_payload(<<"same payload">>, Credential),
    ?assertNotEqual(First, Second),
    ?assertEqual(<<"same payload">>, opendsc_backup:decrypt_payload(First, Credential)),
    ?assertEqual(<<"same payload">>, opendsc_backup:decrypt_payload(Second, Credential)).

manifest_rejects_unsafe_paths_and_modes_test() ->
    Manifest = valid_manifest(),
    ?assertEqual(ok, opendsc_backup:validate_manifest(Manifest)),
    Files = maps:get(files, Manifest),
    File = hd(Files),
    ?assertEqual(
        {error, invalid_manifest},
        opendsc_backup:validate_manifest(Manifest#{
            files => [File#{relative_path => <<"../secret">>}]
        })
    ),
    ?assertEqual(
        {error, invalid_manifest},
        opendsc_backup:validate_manifest(Manifest#{files => [File#{mode => 8#4755}]})
    ),
    ?assertEqual(
        {error, invalid_manifest},
        opendsc_backup:validate_manifest(Manifest#{
            files => [File, File#{mode => 8#600} | tl(Files)]
        })
    ),
    ?assertEqual(
        {error, invalid_manifest},
        opendsc_backup:validate_manifest(Manifest#{
            files => [File#{relative_path => <<"/etc/passwd">>}]
        })
    ),
    ?assertEqual(
        {error, invalid_manifest},
        opendsc_backup:validate_manifest(Manifest#{
            files => [File#{relative_path => <<"C:/secret">>}]
        })
    ),
    ?assertEqual(
        {error, invalid_manifest},
        opendsc_backup:validate_manifest(Manifest#{
            files => [File#{size => -1}]
        })
    ),
    ?assertEqual(
        {error, invalid_manifest},
        opendsc_backup:validate_manifest(Manifest#{
            files => [File#{sha256 => <<0:248>>}]
        })
    ),
    ?assertEqual(
        {error, invalid_manifest},
        opendsc_backup:validate_manifest(Manifest#{format_version => 2})
    ),
    ?assertEqual(
        {error, invalid_manifest},
        opendsc_backup:validate_manifest(Manifest#{schema_version => 7})
    ).

manifest_requires_complete_allowlisted_file_set_test() ->
    Manifest = valid_manifest(),
    Files = maps:get(files, Manifest),
    ?assertEqual(
        {error, invalid_manifest},
        opendsc_backup:validate_manifest(Manifest#{files => tl(Files)})
    ),
    [Bootstrap | Rest] = Files,
    ?assertEqual(
        {error, invalid_manifest},
        opendsc_backup:validate_manifest(Manifest#{
            files => [Bootstrap#{relative_path => <<"config/unexpected.json">>} | Rest]
        })
    ),
    ?assertEqual(
        {error, invalid_manifest},
        opendsc_backup:validate_manifest(Manifest#{config_generation => 2})
    ).

manifest_enforces_source_byte_and_count_limits_test() ->
    Manifest = valid_manifest(),
    Files = maps:get(files, Manifest),
    ExternalFile = lists:last(Files),
    ?assertEqual(
        {error, invalid_manifest},
        opendsc_backup:validate_manifest(Manifest#{
            files => lists:sublist(Files, length(Files) - 1) ++
                [ExternalFile#{size => 1048577}]
        })
    ),
    AdditionalExternalFiles = [
        ExternalFile#{
            relative_path => <<"external/file-", (integer_to_binary(Index))/binary>>,
            size => 1
        }
     || Index <- lists:seq(1, 12)
    ],
    ?assertEqual(
        {error, invalid_manifest},
        opendsc_backup:validate_manifest(Manifest#{
            files => Files ++ AdditionalExternalFiles
        })
    ).

valid_manifest() ->
    #{
        format_version => 1,
        backup_id => <<"0123456789abcdef">>,
        created_at => <<"2026-01-02T03:04:05Z">>,
        release_version => <<"0.1.0">>,
        schema_version => 2,
        config_generation => 1,
        files => [
            manifest_file(<<"bootstrap/sys.config">>),
            manifest_file(<<"config/peers.json">>),
            manifest_file(<<"config/last-known-good.json">>),
            manifest_file(<<"config/history/1.json">>),
            manifest_file(<<"external/server.pem">>)
        ]
    }.

manifest_file(Path) ->
    #{
        relative_path => Path,
        mode => 8#600,
        size => 7,
        sha256 => <<0:256>>
    }.

flip_byte(Binary, Offset) ->
    <<Before:Offset/binary, Byte, After/binary>> = Binary,
    <<Before/binary, (Byte bxor 1), After/binary>>.

set_byte(Binary, Offset, Value) ->
    <<Before:Offset/binary, _Byte, After/binary>> = Binary,
    <<Before/binary, Value, After/binary>>.

swap_first_two_chunks(<<Header:82/binary, Body/binary>>) ->
    {First, AfterFirst} = split_frame(Body),
    {Second, Rest} = split_frame(AfterFirst),
    <<Header/binary, Second/binary, First/binary, Rest/binary>>.

split_frame(<<Length:32, _Final:8, _Rest/binary>> = Frame) ->
    FrameBytes = 5 + Length + 16,
    <<Chunk:FrameBytes/binary, Tail/binary>> = Frame,
    {Chunk, Tail}.

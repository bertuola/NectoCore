-module(opendsc_config_manager_tests).
-include_lib("eunit/include/eunit.hrl").

management_startup_status_is_authoritative_and_credential_free_test() ->
    with_manager(backup_document(), fun(Fixture) ->
        ?assertEqual(
            {ok, #{version => 1, provisioned => false}}, opendsc_config:management_status()
        ),
        {ok, Snapshot} = opendsc_config:snapshot(),
        Before = file_bytes(maps:get(peers_file, Fixture)),
        ?assertMatch({error, _}, opendsc_config:provision_administrator(1, <<"admin">>)),
        ?assertEqual(
            {ok, #{version => 1, provisioned => false}}, opendsc_config:management_status()
        ),
        ?assertEqual({ok, Snapshot}, opendsc_config:snapshot()),
        ?assertEqual(Before, file_bytes(maps:get(peers_file, Fixture)))
    end),
    ?assertEqual({error, not_ready}, opendsc_config:management_status()).

observability_settings_are_validated_and_not_ready_before_commit_test() ->
    ?assertEqual({error, not_ready}, opendsc_config:observability_settings()),
    with_manager(backup_document(), fun(_Fixture) ->
        {ok, Settings} = opendsc_config:observability_settings(),
        ?assertEqual(86400000, maps:get(capture_retention_ms, Settings)),
        ?assertNot(maps:is_key(otlp_authorization_secret, Settings))
    end).

capture_service_initializes_after_configuration_commit_test() ->
    with_manager(backup_document(), fun(_Fixture) ->
        {ok, Pid} = opendsc_capture:start_link(),
        unlink(Pid),
        try
            ?assertEqual({ok, none}, opendsc_capture:status()),
            ?assertEqual(ok, opendsc_capture:configure()),
            ?assertEqual({ok, none}, opendsc_capture:status())
        after
            ok = gen_server:stop(Pid)
        end
    end).

peer_administrative_update_is_admin_authorized_and_validated_test() ->
    with_audited_backup_manager(fun(_Fixture, AdminToken, _Seed) ->
        {ok, #{role := administrator}} = opendsc_config:authenticate(AdminToken),
        {ok, #{token := ViewerToken}} = opendsc_config:command(
            AdminToken, {update, 1, {create_token, <<"viewer">>, viewer}}
        ),
        {ok, #{role := viewer}} = opendsc_config:authenticate(ViewerToken),
        ?assertEqual(
            {error, authorization_denied},
            command_error(
                opendsc_config:command(
                    ViewerToken, {update, 2, {set_peer_enabled, <<"missing">>, false}}
                )
            )
        ),
        ?assertMatch(
            {error, #{reasons := [#{field := peer, reason := unknown_peer}]}},
            command_error(
                opendsc_config:command(
                    AdminToken, {update, 2, {set_peer_enabled, <<"missing">>, false}}
                )
            )
        ),
        ?assertMatch(
            {error, #{reasons := [#{field := peer, reason := invalid_type}]}},
            command_error(
                opendsc_config:command(
                    AdminToken, {update, 2, {set_peer_enabled, <<"missing">>, disabled}}
                )
            )
        ),
        ?assertMatch(
            {error, {version_conflict, 2}},
            command_error(
                opendsc_config:command(
                    AdminToken, {update, 1, {set_peer_enabled, <<"missing">>, true}}
                )
            )
        )
    end).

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

legacy_manager_state_upgrade_preserves_readiness_test() ->
    {ok, Pid} = opendsc_config:start_link(#{
        bootstrap => #{},
        store => #{},
        boot_snapshot => undefined,
        source => primary,
        known_versions => #{}
    }),
    try
        Before = opendsc_config:snapshot(),
        BeforeState = maps:remove(state_version, sys:get_state(Pid)),
        _ = sys:replace_state(Pid, fun(State) -> maps:remove(state_version, State) end),
        ok = sys:suspend(Pid),
        try
            ok = sys:change_code(Pid, opendsc_config, legacy, [])
        after
            ok = sys:resume(Pid)
        end,
        AfterState = sys:get_state(Pid),
        ?assertMatch(#{state_version := 3}, AfterState),
        ?assertEqual(BeforeState, maps:remove(state_version, AfterState)),
        ?assertEqual(Before, opendsc_config:snapshot())
    after
        ok = gen_server:stop(Pid)
    end.

manager_state_v2_upgrade_removes_recovery_migration_field_test() ->
    Legacy = #{
        state_version => 2,
        audit_permits => #{},
        recovery_source_version => 1
    },
    ?assertEqual(
        {ok, #{state_version => 3, audit_permits => #{}}},
        opendsc_config:code_change(old, Legacy, [])
    ).

manager_rejects_version_content_alias_test() ->
    Operational = #{
        schema_version => 1,
        backends => [],
        peers => [],
        routes => [],
        partners => [],
        roles => [],
        sctp_parameter_sets => #{}
    },
    {ok, Snapshot} = opendsc_config:prepare_snapshot(
        9, Operational, default_bootstrap(), undefined
    ),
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
        schema_version => 1,
        backends => [],
        peers => [],
        routes => [],
        partners => [],
        roles => [],
        sctp_parameter_sets => #{}
    },
    {ok, Snapshot} = opendsc_config:prepare_snapshot(
        9, Operational, default_bootstrap(), undefined
    ),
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

unsupported_schema_startup_preserves_artifacts_test() ->
    opendsc_config_test_support:with_alarm_stub(fun() ->
        opendsc_config_test_support:with_fixture("/tmp", fun(#{directory := Directory} = Fixture) ->
            PrimaryPath = maps:get(peers_file, Fixture),
            StateDir = maps:get(config_state_dir, Fixture),
            VersionsDir = filename:join(StateDir, "versions"),
            ok = file:make_dir(VersionsDir),
            ok = file:change_mode(VersionsDir, 8#700),
            Content = #{
                <<"schema_version">> => 3,
                <<"version">> => 1,
                <<"peers">> => [],
                <<"routes">> => [],
                <<"partners">> => [],
                <<"roles">> => []
            },
            ?assertMatch(
                {error, #{reasons := [#{field := schema_version, reason := unsupported_schema}]}},
                opendsc_config_schema:decode(Content, #{})
            ),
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
            CaptureDir = filename:join(Directory, "captures"),
            ok = file:make_dir(CaptureDir),
            ok = file:change_mode(CaptureDir, 8#700),
            ok = file:write_file(PrimaryPath, PrimaryBytes),
            ok = file:change_mode(PrimaryPath, 8#600),
            ok = write_private(filename:join(VersionsDir, "1.json"), VersionBytes),
            ok = write_private(maps:get(last_known_good, Fixture), LkgBytes),
            ReleaseRoot = filename:join(Directory, "release"),
            ok = file:make_dir(ReleaseRoot),
            {ok, Bootstrap} = opendsc_config:bootstrap(#{
                origin_host => <<"opendsc.example.net">>,
                origin_realm => <<"example.net">>,
                listen_address => <<"127.0.0.1">>,
                peers_file => PrimaryPath,
                config_state_dir => StateDir,
                capture_directory => CaptureDir,
                capture_storage_quota_bytes => 1048576,
                alarm_history_path => filename:join(StateDir, "alarm-history.bin")
            }),
            {ok, Store} = opendsc_config_store:prepare(#{
                peers_file => PrimaryPath,
                config_state_dir => StateDir,
                release_root => ReleaseRoot
            }),
            PreviousTrap = process_flag(trap_exit, true),
            try
                ?assertMatch(
                    {error,
                        {invalid_manager_initial_state,
                            {no_valid_configuration_source, #{reason := invalid_primary}, #{
                                reason := invalid_last_known_good
                            }}}},
                    opendsc_config:start_link(#{bootstrap => Bootstrap, store => Store})
                ),
                ?assertEqual(PrimaryBytes, file_bytes(PrimaryPath)),
                ?assertEqual(VersionBytes, file_bytes(filename:join(VersionsDir, "1.json"))),
                ?assertEqual(LkgBytes, file_bytes(maps:get(last_known_good, Fixture)))
            after
                process_flag(trap_exit, PreviousTrap),
                receive
                    {'EXIT', _Pid, _Reason} -> ok
                after 0 -> ok
                end
            end
        end)
    end).

manager_high_water_includes_known_history_test() ->
    Operational = #{
        schema_version => 1,
        backends => [],
        peers => [],
        routes => [],
        partners => [],
        roles => [],
        sctp_parameter_sets => #{}
    },
    {ok, Snapshot} = opendsc_config:prepare_snapshot(
        5, Operational, default_bootstrap(), undefined
    ),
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
    with_audited_backup_manager(fun(_Fixture, Token, Seed) ->
        {ok, Before} = opendsc_config:backup_snapshot(),
        ?assertEqual(1, maps:get(generation, Before)),
        ?assertMatch(
            {ok, #{outcome := applied, version := 2, persisted := true}},
            opendsc_config:command(Token, {apply, 1, Seed})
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

backup_settings_return_only_server_owned_paths_test() ->
    with_backup_manager(fun(_Fixture) ->
        {ok, Settings} = opendsc_config:backup_settings(),
        ?assertEqual(
            [
                backup_bootstrap_file,
                backup_directory,
                backup_key_file,
                config_state_dir,
                peers_file,
                pseudonym_key_file,
                pseudonym_store_file
            ],
            lists:sort(maps:keys(Settings))
        ),
        ?assertEqual(<<"/var/lib/opendsc/backups">>, maps:get(backup_directory, Settings)),
        ?assertEqual(<<"/var/lib/opendsc/backup.key">>, maps:get(backup_key_file, Settings)),
        ?assertEqual(
            <<"/var/lib/opendsc/pseudonym.key">>,
            maps:get(pseudonym_key_file, Settings)
        ),
        ?assertEqual(
            filename:join(maps:get(config_state_dir, Settings), "pseudonym-mappings.dets"),
            maps:get(pseudonym_store_file, Settings)
        )
    end).

peer_identity_change_is_cold_test() ->
    with_audited_manager(initial_identity_document(), fun(_Fixture, Token, _Seed) ->
        Candidate = identity_document(<<"hss.example.net">>),
        ?assertMatch(
            {error, #{reasons := [#{reason := cold_identity_change}]}},
            command_error(
                opendsc_config:command(
                    Token,
                    {update, 1,
                        {replace, #{
                            <<"backends">> => maps:get(<<"backends">>, Candidate),
                            <<"peers">> => maps:get(<<"peers">>, Candidate)
                        }}}
                )
            )
        )
    end).

identity_candidates_use_supported_peer_local_format_test() ->
    Context = #{source => seed, primary_identity => <<"opendsc.example.net">>},
    lists:foreach(
        fun(Document) ->
            ?assertMatch({ok, _, _}, opendsc_config_schema:decode(Document, Context))
        end,
        [
            initial_identity_document(),
            identity_document(<<"opendsc.example.net">>),
            identity_document(<<"hss.example.net">>)
        ]
    ).

backend_service_binding_change_is_cold_test() ->
    Initial = identity_document(<<"opendsc.example.net">>),
    with_audited_manager(Initial, fun(_Fixture, Token, _Seed) ->
        [Backend] = maps:get(<<"backends">>, Initial),
        Candidate = Initial#{
            <<"backends">> => [
                Backend#{<<"local_identity">> => <<"alternate-hss.example.net">>}
            ]
        },
        ?assertMatch(
            {error, #{reasons := [#{reason := cold_backend_change}]}},
            command_error(
                opendsc_config:command(Token, {
                    update, 1, {replace, #{<<"backends">> => maps:get(<<"backends">>, Candidate)}}
                })
            )
        )
    end).

backend_alarm_threshold_change_is_hot_test() ->
    Initial = identity_document(<<"opendsc.example.net">>),
    with_audited_manager(Initial, fun(_Fixture, Token, _Seed) ->
        [Backend] = maps:get(<<"backends">>, Initial),
        Candidate = Initial#{
            <<"backends">> => [
                Backend#{
                    <<"alarm_raise_count">> => 8,
                    <<"alarm_clear_count">> => 3,
                    <<"alarm_window_ms">> => 30000
                }
            ]
        },
        ?assertMatch(
            {ok, #{outcome := applied, version := 2}},
            opendsc_config:command(Token, {
                update, 1, {replace, #{<<"backends">> => maps:get(<<"backends">>, Candidate)}}
            })
        ),
        {ok, Snapshot} = opendsc_config:snapshot(),
        [AppliedBackend] = maps:get(backends, maps:get(operational, Snapshot)),
        ?assertEqual(8, maps:get(alarm_raise_count, AppliedBackend)),
        ?assertEqual(3, maps:get(alarm_clear_count, AppliedBackend)),
        ?assertEqual(30000, maps:get(alarm_window_ms, AppliedBackend))
    end).

service_start_rejects_backend_without_behavior_test() ->
    ?assertMatch(
        {ok, _, _},
        opendsc_config_schema:decode(backend_document(opendsc_config), #{
            listener_catalogue => #{},
            legacy_inbound_listener_map => #{},
            primary_identity => <<"opendsc.example.net">>,
            source => seed
        })
    ),
    with_manager(backend_document(opendsc_config), fun(_Fixture) ->
        ?assertEqual(
            {error, {invalid_backend, <<"hss">>, missing_backend_behaviour}},
            opendsc_service:start_link()
        )
    end).

backup_snapshot_waits_for_pending_persistence_test() ->
    with_audited_backup_manager(fun(_Fixture, Token, Seed) ->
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
                opendsc_config:command(Token, {apply, 1, Seed})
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
    with_audited_backup_manager(fun(#{directory := Directory}, Token, Seed) ->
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
                opendsc_config:command(Token, {apply, 1, Seed})
            ),
            ?assertEqual([], backup_artifacts(Directory)),
            ?assertEqual(
                {error, persistence_timeout},
                opendsc_config:backup_snapshot_test(30)
            ),
            ?assertEqual([], backup_artifacts(Directory))
        end)
    end).

management_credentials_lifecycle_test() ->
    with_audited_backup_manager(fun(_Fixture, Secret, Seed) ->
        ?assertMatch(
            {error, audit_unavailable},
            opendsc_config:provision_administrator(1, <<"admin">>)
        ),
        ?assertMatch({ok, #{version := 1}}, opendsc_config:snapshot()),
        ?assertEqual(43, byte_size(Secret)),
        {ok, Admin} = opendsc_config:authenticate(Secret),
        TokenId = <<"seed">>,
        ?assertMatch(#{user_id := <<"admin">>, role := administrator, token_id := TokenId}, Admin),
        ?assertEqual(
            {error, audit_unavailable}, opendsc_config:provision_administrator(2, <<"x">>)
        ),
        ?assertEqual({error, authentication_failed}, opendsc_config:authenticate(<<"bad">>)),
        lists:foreach(
            fun(Operation) ->
                ?assertMatch(
                    {error, #{reasons := [#{reason := administrator_required}]}},
                    command_error(opendsc_config:command(Secret, {update, 1, Operation}))
                )
            end,
            [{set_role, <<"admin">>, viewer}, {set_enabled, <<"admin">>, false}]
        ),
        ?assertMatch(
            {error, #{reasons := [#{reason := administrator_required}]}},
            command_error(opendsc_config:command(Secret, {update, 1, {revoke_token, TokenId}}))
        ),
        ?assertMatch(
            {error, #{reasons := [#{reason := administrator_required}]}},
            command_error(opendsc_config:command(Secret, {apply, 1, backup_document()}))
        ),
        {ok, Rotated} =
            opendsc_config:command(Secret, {update, 1, {rotate_token, TokenId}}),
        ?assertMatch(#{version := 2, persisted := true}, Rotated),
        NewSecret = maps:get(token, Rotated),
        ?assertNotEqual(Secret, NewSecret),
        ?assertEqual({error, authentication_failed}, opendsc_config:authenticate(Secret)),
        {ok, #{role := administrator}} = opendsc_config:authenticate(NewSecret),
        ?assertMatch(
            {error, #{reasons := [#{reason := invalid_resource}]}},
            command_error(
                opendsc_config:command(NewSecret, {
                    update, 2, {replace, #{<<"management_users">> => []}}
                })
            )
        ),
        ?assertEqual(
            {error, authentication_failed},
            command_error(
                opendsc_config:command(Secret, {update, 2, {create_token, <<"viewer">>, viewer}})
            )
        ),
        {ok, ViewerToken} = opendsc_config:command(
            NewSecret, {update, 2, {create_token, <<"viewer">>, viewer}}
        ),
        {ok, #{role := viewer}} = opendsc_config:authenticate(maps:get(token, ViewerToken)),
        ?assertEqual(
            {error, authorization_denied},
            command_error(
                opendsc_config:command(maps:get(token, ViewerToken), {
                    update, 3, {set_role, <<"viewer">>, administrator}
                })
            )
        ),
        ?assertEqual(
            {error, authorization_denied},
            command_error(
                opendsc_config:command(maps:get(token, ViewerToken), {apply, 3, Seed})
            )
        ),
        {ok, #{version := 4}} = opendsc_config:command(
            NewSecret, {update, 3, {set_enabled, <<"viewer">>, false}}
        ),
        ?assertEqual(
            {error, authentication_failed},
            opendsc_config:authenticate(maps:get(token, ViewerToken))
        ),
        {ok, #{version := 5}} = opendsc_config:command(
            NewSecret, {update, 4, {replace, management_resource_change()}}
        ),
        ?assertMatch({ok, #{role := administrator}}, opendsc_config:authenticate(NewSecret)),
        ?assertMatch(
            {error, {version_conflict, 5}},
            command_error(
                opendsc_config:command(NewSecret, {
                    update, 4, {create_token, <<"late">>, viewer}
                })
            )
        ),
        {ok, Users} = opendsc_config:management_users(),
        ?assertMatch(#{version := 5, users := [#{user_id := <<"admin">>}, _]}, Users),
        {ok, Export} = opendsc_config:export(5),
        Digest = binary:encode_hex(crypto:hash(sha256, NewSecret), lowercase),
        {ok, Snapshot} = opendsc_config:snapshot(),
        {ok, Config, Operational, _} = opendsc_config:runtime_config(),
        Diagnostic = term_to_binary({
            Users,
            sys:get_status(opendsc_config),
            Snapshot,
            Config,
            Operational,
            gen_server:call(opendsc_config, snapshot)
        }),
        lists:foreach(
            fun(Bytes) ->
                ?assertEqual(nomatch, binary:match(Bytes, NewSecret)),
                ?assertEqual(nomatch, binary:match(Bytes, Digest))
            end,
            [Export, Diagnostic]
        ),
        {ok, #{version := 6}} = opendsc_config:command(
            NewSecret, {update, 5, {revoke_token, maps:get(token_id, ViewerToken)}}
        ),
        {ok, #{version := 7}} = opendsc_config:command(
            NewSecret, {update, 6, {set_enabled, <<"viewer">>, true}}
        ),
        ?assertEqual(
            {error, authentication_failed},
            opendsc_config:authenticate(maps:get(token, ViewerToken))
        )
    end).

management_rollback_authority_is_current_and_atomic_test() ->
    with_audited_backup_manager(fun(_, Secret, _Seed) ->
        {ok, #{role := administrator}} = opendsc_config:authenticate(Secret),
        {ok, #{token := OperatorSecret}} = opendsc_config:command(
            Secret, {update, 1, {create_token, <<"operator">>, operator}}
        ),
        {ok, #{role := operator}} = opendsc_config:authenticate(OperatorSecret),
        {ok, #{version := 3}} = opendsc_config:command(
            Secret, {update, 2, {replace, management_resource_change()}}
        ),
        ?assertMatch(
            {ok, #{version := 4}},
            opendsc_config:command(
                OperatorSecret, {rollback, 3, 2}
            )
        ),
        ?assertEqual(
            {error, authorization_denied},
            command_error(opendsc_config:command(OperatorSecret, {rollback, 4, 1}))
        ),
        ?assertMatch({ok, #{version := 5}}, opendsc_config:command(Secret, {rollback, 4, 1})),
        ?assertEqual({error, authentication_failed}, opendsc_config:authenticate(OperatorSecret)),
        ?assertMatch({ok, #{version := 6}}, opendsc_config:command(Secret, {rollback, 5, 2})),
        ?assertMatch({ok, #{role := operator}}, opendsc_config:authenticate(OperatorSecret)),
        {ok, #{version := 7}} = opendsc_config:command(
            Secret, {update, 6, {set_role, <<"operator">>, viewer}}
        ),
        ?assertMatch({ok, #{role := viewer}}, opendsc_config:authenticate(OperatorSecret)),
        ?assertEqual(
            {error, authorization_denied},
            command_error(opendsc_config:command(OperatorSecret, {rollback, 7, 2}))
        )
    end).

schema1_rollback_preserves_peer_local_endpoints_and_source_test() ->
    Peer = #{
        <<"id">> => <<"out">>,
        <<"diameter_host">> => <<"out.example.net">>,
        <<"diameter_realm">> => <<"example.net">>,
        <<"direction">> => <<"outbound">>,
        <<"address">> => <<"127.0.0.2">>,
        <<"local_address">> => <<"127.0.0.1">>,
        <<"local_port">> => 0,
        <<"port">> => 3869
    },
    Seed = #{<<"schema_version">> => 1, <<"peers">> => [Peer], <<"routes">> => []},
    with_audited_manager(Seed, fun(_, Secret, AuthenticatedSeed) ->
        Candidate = AuthenticatedSeed#{
            <<"routes">> => [#{<<"realm">> => <<"target.example.net">>, <<"peer_id">> => <<"out">>}]
        },
        {ok, #{version := 2}} = opendsc_config:command(Secret, {apply, 1, Candidate}),
        ?assertMatch(
            {ok, #{version := 3, rollback_source := 1}},
            opendsc_config:command(Secret, {rollback, 2, 1})
        ),
        {ok, #{version := 3, operational := #{peers := [RestoredPeer]}}} =
            opendsc_config:snapshot(),
        ?assertEqual(<<"out">>, maps:get(id, RestoredPeer)),
        ?assertEqual({127, 0, 0, 1}, maps:get(local_address, RestoredPeer)),
        ?assertEqual(0, maps:get(local_port, RestoredPeer)),
        ?assertEqual({127, 0, 0, 2}, maps:get(address, RestoredPeer))
    end).

management_concurrent_mutations_use_one_expected_version_test() ->
    with_audited_backup_manager(fun(_, Secret, _Seed) ->
        {ok, #{role := administrator}} = opendsc_config:authenticate(Secret),
        Parent = self(),
        lists:foreach(
            fun(UserId) ->
                spawn(fun() ->
                    Result = opendsc_config:command(
                        Secret, {update, 1, {create_token, UserId, viewer}}
                    ),
                    Safe =
                        case Result of
                            {ok, Created} -> {ok, maps:without([token], Created)};
                            Error -> command_error(Error)
                        end,
                    Parent ! {created, Safe}
                end)
            end,
            [<<"first">>, <<"second">>]
        ),
        Results = [
            receive
                {created, Result} -> Result
            after 2000 -> error(mutation_timeout)
            end
         || _ <- [1, 2]
        ],
        ?assertEqual(1, length([ok || {ok, #{version := 2}} <- Results])),
        ?assertEqual(1, length([conflict || {error, {version_conflict, 2}} <- Results])),
        {ok, #{users := Users}} = opendsc_config:management_users(),
        ?assertEqual(2, length(Users))
    end).

management_authentication_timeout_redacts_bearer_test_() ->
    {timeout, 15, fun() ->
        with_backup_manager(fun(_) ->
            Pid = whereis(opendsc_config),
            Marker = binary:copy(<<"s">>, 43),
            Parent = self(),
            ok = sys:suspend(Pid),
            Worker = spawn(fun() ->
                Result =
                    try
                        opendsc_config:authenticate(Marker)
                    catch
                        exit:Reason -> {exit, Reason}
                    end,
                Parent ! {authentication_result, self(), Result}
            end),
            try
                receive
                    {authentication_result, Worker, Result} ->
                        ?assertEqual(nomatch, binary:match(term_to_binary(Result), Marker)),
                        ?assertEqual({error, not_ready}, Result)
                after 7000 ->
                    error(authentication_timeout_not_bounded)
                end
            after
                ok = sys:resume(Pid)
            end
        end)
    end}.

invalid_command_credential_is_audited_and_has_no_effect_test() ->
    Token = base64:encode(crypto:strong_rand_bytes(32), #{mode => urlsafe, padding => false}),
    Invalid = base64:encode(crypto:strong_rand_bytes(32), #{mode => urlsafe, padding => false}),
    Digest = binary:encode_hex(crypto:hash(sha256, Token), lowercase),
    Seed = (backup_document())#{
        <<"management_users">> => [
            #{
                <<"user_id">> => <<"admin">>,
                <<"role">> => <<"administrator">>,
                <<"enabled">> => true,
                <<"tokens">> => [
                    #{
                        <<"token_id">> => <<"seed">>,
                        <<"token_digest">> => Digest,
                        <<"created_at">> => 1
                    }
                ]
            }
        ]
    },
    with_manager(Seed, fun(Fixture) ->
        Parent = self(),
        {ok, Audit} = opendsc_audit:start_link(#{
            write => fun(Name, Fields, _) ->
                Parent ! {audit_invalid_command, Name, Fields},
                ok
            end,
            recover => fun(_) -> {ok, []} end,
            sequence => opendsc_audit:sequence_test()
        }),
        try
            Before = opendsc_config:snapshot(),
            Primary = file_bytes(maps:get(peers_file, Fixture)),
            ?assertEqual(
                {error, authentication_failed},
                command_error(opendsc_config:command(Invalid, {apply, 1, Seed}))
            ),
            receive
                {audit_invalid_command, <<"audit.intent">>, _Intent} -> ok
            after 1000 -> error(missing_invalid_intent)
            end,
            receive
                {audit_invalid_command, <<"audit.outcome">>, Outcome} ->
                    ?assertEqual(denied, maps:get(result, Outcome))
            after 1000 -> error(missing_invalid_outcome)
            end,
            ?assertEqual(Before, opendsc_config:snapshot()),
            ?assertEqual(Primary, file_bytes(maps:get(peers_file, Fixture)))
        after
            gen_server:stop(Audit)
        end
    end).

direct_mutations_and_forged_command_effect_are_rejected_test() ->
    Token = base64:encode(crypto:strong_rand_bytes(32), #{mode => urlsafe, padding => false}),
    Digest = binary:encode_hex(crypto:hash(sha256, Token), lowercase),
    Seed = (backup_document())#{
        <<"management_users">> => [
            #{
                <<"user_id">> => <<"admin">>,
                <<"role">> => <<"administrator">>,
                <<"enabled">> => true,
                <<"tokens">> => [
                    #{
                        <<"token_id">> => <<"seed">>,
                        <<"token_digest">> => Digest,
                        <<"created_at">> => 1
                    }
                ]
            }
        ]
    },
    with_manager(Seed, fun(Fixture) ->
        {ok, Actor} = opendsc_config:authenticate(Token),
        {ok, Audit} = opendsc_audit:start_link(#{
            write => fun(_, _, _) -> ok end,
            recover => fun(_) -> {ok, []} end,
            sequence => opendsc_audit:sequence_test()
        }),
        try
            ?assertMatch(
                {ok, #{outcome := applied, version := 2}},
                opendsc_config:command(Token, {apply, 1, Seed})
            ),
            Before = opendsc_config:snapshot(),
            Primary = file_bytes(maps:get(peers_file, Fixture)),
            Request = {apply, 2, Seed},
            Effect = {
                command_effect,
                <<"forged-operation">>,
                Token,
                Request,
                Actor
            },
            ?assertEqual({error, audit_unavailable}, gen_server:call(opendsc_config, Effect)),
            ?assertEqual({error, audit_unavailable}, gen_server:call(opendsc_config, Effect)),
            ?assertEqual(
                {error, audit_unavailable},
                opendsc_config:update(1, {revoke_token, <<"seed">>}, Actor)
            ),
            ?assertEqual({error, audit_unavailable}, opendsc_config:rollback(1, 1, Actor)),
            Context = #{
                actor_id => <<"admin">>,
                actor_role => administrator,
                operation => <<"replaceConfiguration">>,
                target => <<"configuration">>,
                source => <<"local">>,
                version => 2,
                request_digest =>
                    binary:encode_hex(
                        crypto:hash(sha256, term_to_binary(Request, [deterministic]))
                    )
            },
            ?assertMatch(
                {audited, {error, audit_unavailable}, _},
                opendsc_audit:execute(
                    Context,
                    fun(OperationId) ->
                        Result = gen_server:call(
                            opendsc_config,
                            {command_effect, OperationId, Token, Request, Actor}
                        ),
                        {Result, denied, 2}
                    end,
                    5000
                )
            ),
            ok = gen_server:stop(Audit),
            ?assertEqual({error, audit_unavailable}, gen_server:call(opendsc_config, Effect)),
            ?assertEqual(Before, opendsc_config:snapshot()),
            ?assertEqual(Primary, file_bytes(maps:get(peers_file, Fixture)))
        after
            case is_process_alive(Audit) of
                true -> gen_server:stop(Audit);
                false -> ok
            end
        end
    end).

audit_permit_registration_requires_the_audit_owner_test() ->
    Token = base64:encode(crypto:strong_rand_bytes(32), #{mode => urlsafe, padding => false}),
    Digest = binary:encode_hex(crypto:hash(sha256, Token), lowercase),
    Seed = (backup_document())#{
        <<"management_users">> => [
            #{
                <<"user_id">> => <<"admin">>,
                <<"role">> => <<"administrator">>,
                <<"enabled">> => true,
                <<"tokens">> => [
                    #{
                        <<"token_id">> => <<"seed">>,
                        <<"token_digest">> => Digest,
                        <<"created_at">> => 1
                    }
                ]
            }
        ]
    },
    with_manager(Seed, fun(Fixture) ->
        {ok, Audit} = opendsc_audit:start_link(#{
            write => fun(_, _, _) -> ok end,
            recover => fun(_) -> {ok, []} end,
            sequence => opendsc_audit:sequence_test()
        }),
        try
            Request = {apply, 1, Seed},
            Permit = #{
                operation_id => <<"forged-operation">>,
                request_digest =>
                    binary:encode_hex(
                        crypto:hash(sha256, term_to_binary(Request, [deterministic]))
                    ),
                actor_id => <<"admin">>,
                actor_role => administrator,
                action => <<"replaceConfiguration">>,
                expected_version => 1,
                owner => Audit
            },
            Before = opendsc_config:snapshot(),
            Primary = file_bytes(maps:get(peers_file, Fixture)),
            ?assertEqual(
                {error, audit_unavailable}, opendsc_config:register_audit_permit(Permit, 1000)
            ),
            ?assertEqual(
                {error, audit_unavailable},
                gen_server:call(opendsc_config, {register_audit_permit, not_a_map})
            ),
            ?assertEqual(
                {error, audit_unavailable},
                gen_server:call(
                    opendsc_config,
                    {command_effect, <<"forged-operation">>, Token, Request, #{
                        user_id => <<"admin">>, role => administrator
                    }}
                )
            ),
            ?assertEqual(
                {error, audit_unavailable},
                gen_server:call(
                    opendsc_config,
                    {command_effect, <<"forged-operation">>, Token, Request, #{}}
                )
            ),
            ?assertEqual(Before, opendsc_config:snapshot()),
            ?assertEqual(Primary, file_bytes(maps:get(peers_file, Fixture)))
        after
            gen_server:stop(Audit)
        end
    end).

expired_audit_permit_registration_is_refused_test() ->
    Parent = self(),
    Write = fun
        (<<"audit.intent">>, _, _) ->
            Parent ! {audit_intent_blocked, self()},
            receive
                release_intent -> ok
            after 1000 ->
                {error, audit_failure}
            end;
        (_, _, _) ->
            ok
    end,
    with_audited_manager(
        backup_document(),
        #{audit_timeout_ms => 100, write => Write},
        fun(Fixture, Token, Seed) ->
            Before = opendsc_config:snapshot(),
            Primary = file_bytes(maps:get(peers_file, Fixture)),
            {Caller, Monitor} = spawn_monitor(fun() ->
                Parent ! {expired_command, self(), opendsc_config:command(Token, {apply, 1, Seed})}
            end),
            Writer =
                receive
                    {audit_intent_blocked, Pid} -> Pid
                after 1000 ->
                    error(intent_write_not_reached)
                end,
            Manager = whereis(opendsc_config),
            ok = sys:suspend(Manager),
            Writer ! release_intent,
            try
                receive
                    {expired_command, Caller, {error, #{reason := audit_failure}}} -> ok;
                    {expired_command, Caller, Other} -> error({unexpected_expired_command, Other})
                after 2000 ->
                    error(expired_command_did_not_return)
                end
            after
                ok = sys:resume(Manager)
            end,
            receive
                {'DOWN', Monitor, process, Caller, normal} -> ok;
                {'DOWN', Monitor, process, Caller, Reason} -> error({command_crashed, Reason})
            after 1000 ->
                error(command_worker_not_stopped)
            end,
            ?assertEqual(Before, opendsc_config:snapshot()),
            ?assertEqual(Primary, file_bytes(maps:get(peers_file, Fixture)))
        end
    ).

audit_owner_loss_before_permit_registration_refuses_effect_test() ->
    Parent = self(),
    Write = fun
        (<<"audit.intent">>, _, _) ->
            Parent ! {audit_intent_blocked, self()},
            receive
                release_intent -> ok
            after 1000 ->
                {error, audit_failure}
            end;
        (_, _, _) ->
            ok
    end,
    with_audited_manager(
        backup_document(),
        #{audit_timeout_ms => 1000, write => Write},
        fun(Fixture, Token, Seed) ->
            Before = opendsc_config:snapshot(),
            Primary = file_bytes(maps:get(peers_file, Fixture)),
            {Caller, Monitor} = spawn_monitor(fun() ->
                Parent !
                    {owner_loss_command, self(), opendsc_config:command(Token, {apply, 1, Seed})}
            end),
            Writer =
                receive
                    {audit_intent_blocked, Pid} -> Pid
                after 1000 ->
                    error(intent_write_not_reached)
                end,
            exit(whereis(opendsc_audit), kill),
            Writer ! release_intent,
            receive
                {owner_loss_command, Caller, {error, #{reason := uncertain}}} -> ok;
                {owner_loss_command, Caller, Other} -> error({unexpected_owner_loss_result, Other})
            after 2000 ->
                error(owner_loss_command_did_not_return)
            end,
            receive
                {'DOWN', Monitor, process, Caller, normal} -> ok;
                {'DOWN', Monitor, process, Caller, Reason} -> error({command_crashed, Reason})
            after 1000 ->
                error(command_worker_not_stopped)
            end,
            ?assertEqual(Before, opendsc_config:snapshot()),
            ?assertEqual(Primary, file_bytes(maps:get(peers_file, Fixture)))
        end
    ).

revoked_authority_after_intent_is_rechecked_before_effect_test() ->
    Parent = self(),
    Write = fun
        (<<"audit.intent">>, _, _) ->
            Parent ! {audit_intent_blocked, self()},
            receive
                release_intent -> ok
            after 1000 ->
                {error, audit_failure}
            end;
        (_, _, _) ->
            ok
    end,
    with_audited_manager(
        backup_document(),
        #{audit_timeout_ms => 1000, write => Write},
        fun(Fixture, Token, Seed) ->
            Before = opendsc_config:snapshot(),
            Primary = file_bytes(maps:get(peers_file, Fixture)),
            {Caller, Monitor} = spawn_monitor(fun() ->
                Parent ! {revoked_command, self(), opendsc_config:command(Token, {apply, 1, Seed})}
            end),
            Writer =
                receive
                    {audit_intent_blocked, Pid} -> Pid
                after 1000 ->
                    error(intent_write_not_reached)
                end,
            Manager = whereis(opendsc_config),
            _ = sys:replace_state(Manager, fun(State) ->
                Snapshot = maps:get(active_snapshot, State),
                Operational = maps:get(operational, Snapshot),
                State#{
                    active_snapshot := Snapshot#{
                        operational := Operational#{management_users := []}
                    }
                }
            end),
            Writer ! release_intent,
            receive
                {revoked_command, Caller, Result} ->
                    ?assertEqual({error, authorization_denied}, command_error(Result))
            after 2000 ->
                error(revoked_command_did_not_return)
            end,
            receive
                {'DOWN', Monitor, process, Caller, normal} -> ok;
                {'DOWN', Monitor, process, Caller, Reason} -> error({command_crashed, Reason})
            after 1000 ->
                error(command_worker_not_stopped)
            end,
            ?assertEqual(Before, opendsc_config:snapshot()),
            ?assertEqual(Primary, file_bytes(maps:get(peers_file, Fixture)))
        end
    ).

command_applies_seeded_document_after_audit_intent_test() ->
    Token = base64:encode(crypto:strong_rand_bytes(32), #{mode => urlsafe, padding => false}),
    Digest = binary:encode_hex(crypto:hash(sha256, Token), lowercase),
    Seed = (backup_document())#{
        <<"management_users">> => [
            #{
                <<"user_id">> => <<"admin">>,
                <<"role">> => <<"administrator">>,
                <<"enabled">> => true,
                <<"tokens">> => [
                    #{
                        <<"token_id">> => <<"seed">>,
                        <<"token_digest">> => Digest,
                        <<"created_at">> => 1
                    }
                ]
            }
        ]
    },
    with_manager(Seed, fun(_Fixture) ->
        Parent = self(),
        {ok, Actor} = opendsc_config:authenticate(Token),
        {ok, Audit} = opendsc_audit:start_link(#{
            write => fun(Name, Fields, _) ->
                Parent ! {audit_command, Name, Fields},
                ok
            end,
            recover => fun(_) -> {ok, []} end,
            sequence => opendsc_audit:sequence_test()
        }),
        try
            {ok, #{outcome := applied, version := 2, operation_id := OperationId}} =
                opendsc_config:command(Token, {apply, 1, Seed}),
            Intent =
                receive
                    {audit_command, <<"audit.intent">>, IntentFields} -> IntentFields
                after 1000 -> error(missing_command_intent)
                end,
            Outcome =
                receive
                    {audit_command, <<"audit.outcome">>, OutcomeFields} -> OutcomeFields
                after 1000 -> error(missing_command_outcome)
                end,
            ?assertMatch(
                #{
                    actor_id := <<"admin">>,
                    actor_role := administrator,
                    operation := <<"replaceConfiguration">>,
                    target := <<"configuration">>,
                    source := <<"local">>
                },
                Intent
            ),
            ?assert(is_integer(maps:get(sequence, Intent)) andalso maps:get(sequence, Intent) > 0),
            ?assertEqual(maps:get(actor_id, Intent), maps:get(actor_id, Outcome)),
            ?assertEqual(maps:get(operation, Intent), maps:get(operation, Outcome)),
            ?assertEqual(maps:get(operation_id, Intent), maps:get(operation_id, Outcome)),
            ?assert(maps:get(sequence, Outcome) > maps:get(sequence, Intent)),
            ?assertEqual(nomatch, binary:match(term_to_binary([Intent, Outcome]), Token)),
            ?assertEqual(
                {error, audit_unavailable},
                gen_server:call(opendsc_config, {
                    command_effect, OperationId, Token, {apply, 1, Seed}, Actor
                })
            ),
            ?assertMatch({ok, #{version := 2}}, opendsc_config:snapshot())
        after
            gen_server:stop(Audit)
        end
    end).

management_credentials_survive_restart_and_backup_test() ->
    Secret = base64:encode(crypto:strong_rand_bytes(32), #{mode => urlsafe, padding => false}),
    Digest = binary:encode_hex(crypto:hash(sha256, Secret), lowercase),
    Seed = (backup_document())#{
        <<"management_users">> => [
            #{
                <<"user_id">> => <<"admin">>,
                <<"role">> => <<"administrator">>,
                <<"enabled">> => true,
                <<"tokens">> => [
                    #{
                        <<"token_id">> => <<"seed">>,
                        <<"token_digest">> => Digest,
                        <<"created_at">> => 1
                    }
                ]
            }
        ]
    },
    with_manager(Seed, fun(#{manager_bootstrap := Bootstrap} = Fixture) ->
        ?assertMatch({ok, #{role := administrator}}, opendsc_config:authenticate(Secret)),
        {ok, Backup} = opendsc_config:backup_snapshot(),
        Primary = json:decode(maps:get(primary, Backup)),
        ?assertMatch(#{<<"schema_version">> := 1, <<"management_users">> := [_]}, Primary),
        ?assertEqual(nomatch, binary:match(term_to_binary(Backup), Secret)),
        ok = gen_server:stop(opendsc_config),
        {ok, Store} = opendsc_config_store:prepare(#{
            peers_file => maps:get(peers_file, Fixture),
            config_state_dir => maps:get(config_state_dir, Fixture),
            release_root => filename:join(maps:get(directory, Fixture), "release")
        }),
        {ok, Pid} = opendsc_config:start_link(#{bootstrap => Bootstrap, store => Store}),
        try
            ok = opendsc_config:commit_boot(),
            {ok, _} = opendsc_config:confirm_start(),
            ?assertMatch({ok, #{role := administrator}}, opendsc_config:authenticate(Secret))
        after
            ok = gen_server:stop(Pid)
        end,
        ok = file:write_file(maps:get(peers_file, Fixture), <<"corrupt primary">>),
        {ok, RecoveryStore} = opendsc_config_store:prepare(#{
            peers_file => maps:get(peers_file, Fixture),
            config_state_dir => maps:get(config_state_dir, Fixture),
            release_root => filename:join(maps:get(directory, Fixture), "release")
        }),
        {ok, RecoveryPid} = opendsc_config:start_link(#{
            bootstrap => Bootstrap, store => RecoveryStore
        }),
        try
            ok = opendsc_config:commit_boot(),
            {ok, _} = opendsc_config:confirm_start(),
            ?assertMatch({ok, #{role := administrator}}, opendsc_config:authenticate(Secret))
        after
            ok = gen_server:stop(RecoveryPid)
        end
    end).

management_resource_change() ->
    #{
        <<"roles">> => [
            #{
                <<"realm">> => <<"example.net">>,
                <<"application_id">> => 16777251,
                <<"role">> => <<"relay">>
            }
        ]
    }.

command_error({error, #{reason := Reason, operation_id := Id}}) when is_binary(Id) ->
    {error, Reason};
command_error(Result) ->
    Result.

with_backup_manager(Fun) ->
    with_manager(backup_document(), Fun).

with_audited_backup_manager(Fun) ->
    with_audited_manager(backup_document(), Fun).

with_audited_manager(Document, Fun) ->
    with_audited_manager(Document, #{}, Fun).

with_audited_manager(Document, AuditOptions, Fun) ->
    Token = base64:encode(crypto:strong_rand_bytes(32), #{mode => urlsafe, padding => false}),
    Digest = binary:encode_hex(crypto:hash(sha256, Token), lowercase),
    Seed = Document#{
        <<"management_users">> => [
            #{
                <<"user_id">> => <<"admin">>,
                <<"role">> => <<"administrator">>,
                <<"enabled">> => true,
                <<"tokens">> => [
                    #{
                        <<"token_id">> => <<"seed">>,
                        <<"token_digest">> => Digest,
                        <<"created_at">> => 1
                    }
                ]
            }
        ]
    },
    with_manager(Seed, fun(Fixture) ->
        AuditConfiguration = maps:merge(
            #{
                write => fun(_, _, _) -> ok end,
                recover => fun(_) -> {ok, []} end,
                sequence => opendsc_audit:sequence_test()
            },
            AuditOptions
        ),
        {ok, Audit} = opendsc_audit:start_link(AuditConfiguration),
        unlink(Audit),
        try
            Fun(Fixture, Token, Seed)
        after
            case is_process_alive(Audit) of
                true -> ok = gen_server:stop(Audit);
                false -> ok
            end
        end
    end).

with_manager(Document, Fun) ->
    opendsc_config_test_support:with_alarm_stub(fun() ->
        opendsc_config_test_support:with_fixture("/tmp", fun(#{directory := Directory} = Fixture) ->
            Primary = maps:get(peers_file, Fixture),
            StateDir = maps:get(config_state_dir, Fixture),
            ReleaseRoot = filename:join(Directory, "release"),
            CaptureDir = filename:join(Directory, "captures"),
            ok = file:make_dir(ReleaseRoot),
            ok = file:make_dir(CaptureDir),
            ok = file:change_mode(CaptureDir, 8#700),
            ok = opendsc_config_test_support:write_document(Fixture, Document),
            {ok, Bootstrap} = opendsc_config:bootstrap(#{
                origin_host => <<"opendsc.example.net">>,
                origin_realm => <<"example.net">>,
                listen_address => <<"127.0.0.1">>,
                peers_file => Primary,
                config_state_dir => StateDir,
                capture_directory => CaptureDir,
                capture_storage_quota_bytes => 1048576,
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
                Fun(Fixture#{manager_bootstrap => Bootstrap})
            after
                case is_process_alive(Pid) of
                    true -> ok = gen_server:stop(Pid);
                    false -> ok
                end
            end
        end)
    end).

identity_document(PeerIdentity) ->
    #{
        <<"schema_version">> => 1,
        <<"backends">> => [
            #{
                <<"id">> => <<"hss">>,
                <<"module">> => <<"opendsc_app">>,
                <<"local_identity">> => <<"hss.example.net">>,
                <<"applications">> => [16777251]
            }
        ],
        <<"peers">> => [identity_peer(PeerIdentity)],
        <<"routes">> => [],
        <<"partners">> => [],
        <<"roles">> => []
    }.

identity_peer(PeerIdentity) ->
    #{
        <<"id">> => <<"out">>,
        <<"diameter_host">> => <<"mme.example.net">>,
        <<"diameter_realm">> => <<"example.net">>,
        <<"direction">> => <<"outbound">>,
        <<"address">> => <<"127.0.0.2">>,
        <<"port">> => 3868,
        <<"local_address">> => <<"127.0.0.1">>,
        <<"local_port">> => 0,
        <<"local_identity">> => PeerIdentity
    }.

backend_document(Module) ->
    #{
        <<"schema_version">> => 1,
        <<"backends">> => [
            #{
                <<"id">> => <<"hss">>,
                <<"module">> => atom_to_binary(Module),
                <<"local_identity">> => <<"hss.example.net">>,
                <<"applications">> => [16777251]
            }
        ],
        <<"peers">> => [],
        <<"routes">> => [],
        <<"partners">> => [],
        <<"roles">> => []
    }.

initial_identity_document() ->
    #{
        <<"schema_version">> => 1,
        <<"peers">> => [
            maps:remove(
                <<"local_identity">>,
                identity_peer(
                    <<"opendsc.example.net">>
                )
            )
        ],
        <<"routes">> => []
    }.

backup_document() ->
    #{<<"schema_version">> => 1, <<"peers">> => [], <<"routes">> => []}.

file_names(Directory) ->
    {ok, Names} = file:list_dir(Directory),
    Names.

backup_artifacts(Directory) ->
    [
        Name
     || Name <- file_names(Directory),
        filename:extension(Name) =:= ".bak"
    ].

write_private(Path, Bytes) ->
    {ok, File} = file:open(Path, [write, raw, binary, exclusive]),
    try
        ok = file:change_mode(Path, 8#600),
        ok = file:write(File, Bytes)
    after
        ok = file:close(File)
    end.

file_bytes(Path) ->
    {ok, Bytes} = file:read_file(Path),
    Bytes.

default_bootstrap() ->
    #{
        application_modules => #{
            16777251 => #{alias => s6a, dictionary => opendsc_s6a_r19}
        }
    }.

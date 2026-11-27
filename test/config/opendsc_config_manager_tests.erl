-module(opendsc_config_manager_tests).
-include_lib("eunit/include/eunit.hrl").

management_startup_status_is_authoritative_and_credential_free_test() ->
    with_manager(backup_document(), fun(Fixture) ->
        ?assertEqual(
            {ok, #{version => 1, provisioned => false}}, opendsc_config:management_status()
        ),
        {ok, Snapshot} = opendsc_config:snapshot(),
        Before = file_bytes(maps:get(diameter_file, Fixture)),
        ?assertMatch({error, _}, opendsc_config:provision_administrator(1, <<"admin">>)),
        ?assertEqual(
            {ok, #{version => 1, provisioned => false}}, opendsc_config:management_status()
        ),
        ?assertEqual({ok, Snapshot}, opendsc_config:snapshot()),
        ?assertEqual(Before, file_bytes(maps:get(diameter_file, Fixture)))
    end),
    ?assertEqual({error, not_ready}, opendsc_config:management_status()).

observability_settings_are_validated_and_not_ready_before_commit_test() ->
    ?assertEqual({error, not_ready}, opendsc_config:observability_settings()),
    with_manager(backup_document(), fun(_Fixture) ->
        {ok, Settings} = opendsc_config:observability_settings(),
        ?assertEqual(86400000, maps:get(capture_retention_ms, Settings)),
        ?assertNot(maps:is_key(otlp_authorization_secret, Settings))
    end).

startup_globals_follow_the_verified_primary_and_recovery_document_test() ->
    Global = diameter_global(),
    with_manager((backup_document())#{<<"global">> => Global}, fun(Fixture) ->
        Environment = maps:without(
            opendsc_config_schema:global_settings(), maps:get(manager_bootstrap, Fixture)
        ),
        Store = (maps:get(store, sys:get_state(opendsc_config)))#{
            bootstrap_environment => Environment
        },
        {ok, Effective} = opendsc_config:prepare_bootstrap(Environment, Store),
        ?assertEqual(<<"new-dra.example.net">>, maps:get(origin_host, Effective)),
        ?assertEqual(45000, maps:get(tc_ms, Effective)),
        {ok, Runtime, Operational, _} = opendsc_config:runtime_config(),
        ?assertEqual(
            maps:get(global, Operational),
            maps:with(
                opendsc_config_schema:global_settings(), Runtime
            )
        ),
        ok = file:write_file(maps:get(diameter_file, Fixture), <<"invalid JSON">>),
        ?assertEqual({ok, Effective}, opendsc_config:prepare_bootstrap(Environment, Store)),
        ?assertEqual(<<"invalid JSON">>, file_bytes(maps:get(diameter_file, Fixture)))
    end).

startup_without_json_globals_does_not_invent_effective_settings_test() ->
    with_manager(backup_document(), fun(Fixture) ->
        Environment = maps:without(
            opendsc_config_schema:global_settings(), maps:get(manager_bootstrap, Fixture)
        ),
        Store = (maps:get(store, sys:get_state(opendsc_config)))#{
            bootstrap_environment => Environment
        },
        ?assertMatch({error, _}, opendsc_config:prepare_bootstrap(Environment, Store))
    end).

global_changes_require_current_and_resulting_peers_disabled_test() ->
    lists:foreach(
        fun({StoredEnabled, RequestedEnabled}) ->
            Peer = (identity_peer(<<"new-dra.example.net">>))#{
                <<"enabled">> => StoredEnabled
            },
            Document = (backup_document())#{
                <<"global">> => diameter_global(), <<"peers">> => [Peer]
            },
            with_audited_manager(Document, fun(Fixture, Token, Seed) ->
                Before = file_bytes(maps:get(diameter_file, Fixture)),
                RequestedGlobal = (diameter_global())#{<<"vendor_id">> => 0},
                Candidate = Seed#{
                    <<"global">> => RequestedGlobal,
                    <<"peers">> => [Peer#{<<"enabled">> => RequestedEnabled}]
                },
                ?assertMatch(
                    {error, #{
                        reasons := [
                            #{
                                field := global,
                                reason := peers_not_disabled,
                                enabled_peers := [<<"out">>]
                            }
                        ]
                    }},
                    command_error(opendsc_config:command(Token, {apply, 1, Candidate}))
                ),
                ?assertMatch(
                    {error, #{
                        reasons := [
                            #{
                                field := global,
                                reason := peers_not_disabled,
                                enabled_peers := [<<"out">>]
                            }
                        ]
                    }},
                    command_error(
                        opendsc_config:command(
                            Token,
                            {update, 1,
                                {audit, replace_configuration,
                                    {replace_configuration,
                                        maps:remove(<<"management_users">>, Candidate)}}}
                        )
                    )
                ),
                ?assertMatch({ok, #{version := 1}}, opendsc_config:snapshot()),
                ?assertEqual(Before, file_bytes(maps:get(diameter_file, Fixture)))
            end)
        end,
        [{true, false}, {false, true}, {true, true}]
    ).

global_rejection_reports_distinct_current_and_candidate_enabled_peers_test() ->
    Peer = identity_peer(<<"new-dra.example.net">>),
    ActiveOnly = Peer#{<<"id">> => <<"active">>, <<"diameter_host">> => <<"active.example.net">>},
    CandidateOnly = Peer#{
        <<"id">> => <<"candidate">>, <<"diameter_host">> => <<"candidate.example.net">>
    },
    Document = (backup_document())#{
        <<"global">> => diameter_global(), <<"peers">> => [Peer, ActiveOnly]
    },
    with_audited_manager(Document, fun(Fixture, Token, Seed) ->
        Before = file_bytes(maps:get(diameter_file, Fixture)),
        Candidate = Seed#{
            <<"global">> => (diameter_global())#{<<"vendor_id">> => 0},
            <<"peers">> => [Peer, CandidateOnly]
        },
        ?assertMatch(
            {error, #{
                reasons := [
                    #{
                        field := global,
                        reason := peers_not_disabled,
                        enabled_peers := [<<"active">>, <<"candidate">>, <<"out">>]
                    }
                ]
            }},
            command_error(opendsc_config:command(Token, {apply, 1, Candidate}))
        ),
        ?assertMatch({ok, #{version := 1}}, opendsc_config:snapshot()),
        ?assertEqual(Before, file_bytes(maps:get(diameter_file, Fixture)))
    end).

omitted_runtime_globals_are_preserved_but_cannot_be_cleared_test() ->
    with_audited_manager(
        (backup_document())#{<<"global">> => diameter_global()},
        fun(_Fixture, Token, Seed) ->
            ?assertMatch(
                {ok, #{version := 2}},
                command_error(
                    opendsc_config:command(Token, {apply, 1, maps:remove(<<"global">>, Seed)})
                )
            ),
            {ok, _, Operational, _} = opendsc_config:runtime_config(),
            ?assert(maps:is_key(global, Operational)),
            ?assertMatch(
                {error, _},
                command_error(
                    opendsc_config:command(Token, {apply, 2, Seed#{<<"global">> => null}})
                )
            ),
            lists:foreach(
                fun(Mode) ->
                    ?assertMatch(
                        {error, #{reasons := [#{field := global, reason := missing_required}]}},
                        command_error(
                            opendsc_config:command(
                                Token, {update, 2, {audit, Mode, {Mode, #{<<"global">> => null}}}}
                            )
                        )
                    )
                end,
                [replace_configuration, patch_configuration]
            ),
            ?assertMatch({ok, #{version := 2}}, opendsc_config:snapshot())
        end
    ).

referenced_profile_only_edit_requires_service_test() ->
    Peer = (identity_peer(<<"opendsc.example.net">>))#{
        <<"diameter_timer_set">> => <<"edge">>
    },
    Seed0 = (backup_document())#{
        <<"peers">> => [Peer],
        <<"diameter_timer_sets">> => #{<<"edge">> => #{<<"tc_ms">> => 30000}}
    },
    with_audited_manager(Seed0, fun(Fixture, Token, Seed) ->
        ?assertEqual(undefined, whereis(opendsc_service)),
        Before = opendsc_config:snapshot(),
        Primary = file_bytes(maps:get(diameter_file, Fixture)),
        Candidate = Seed#{
            <<"diameter_timer_sets">> => #{<<"edge">> => #{<<"tc_ms">> => 45000}}
        },
        ?assertMatch(
            {error, #{outcome := rejected, reasons := [#{field := peers}]}},
            command_error(opendsc_config:command(Token, {apply, 1, Candidate}))
        ),
        ?assertEqual(Before, opendsc_config:snapshot()),
        ?assertEqual(Primary, file_bytes(maps:get(diameter_file, Fixture)))
    end).

unreferenced_and_equivalent_profile_edits_stay_hot_test() ->
    Peer = (identity_peer(<<"opendsc.example.net">>))#{
        <<"diameter_timer_set">> => <<"edge">>
    },
    Seed0 = (backup_document())#{
        <<"peers">> => [Peer],
        <<"diameter_timer_sets">> => #{<<"edge">> => #{<<"tc_ms">> => 30000}}
    },
    with_audited_manager(Seed0, fun(_Fixture, Token, Seed) ->
        {ok, Before} = opendsc_config:snapshot(),
        Profiles = maps:get(<<"diameter_timer_sets">>, Seed),
        lists:foldl(
            fun(UpdatedProfiles, Version) ->
                ?assertMatch(
                    {ok, #{version := New}} when New =:= Version + 1,
                    command_error(
                        opendsc_config:command(
                            Token,
                            {apply, Version, Seed#{<<"diameter_timer_sets">> => UpdatedProfiles}}
                        )
                    )
                ),
                {ok, After} = opendsc_config:snapshot(),
                ?assertEqual(maps:get(peer_revisions, Before), maps:get(peer_revisions, After)),
                Version + 1
            end,
            1,
            [
                Profiles#{<<"unused">> => #{<<"tc_ms">> => 45000}},
                #{<<"edge">> => #{<<"tc_ms">> => 30000, <<"tw_ms">> => 30000}},
                Profiles
            ]
        )
    end).

diameter_global() ->
    #{
        <<"origin_host">> => <<"new-dra.example.net">>,
        <<"origin_realm">> => <<"example.net">>,
        <<"vendor_id">> => 10415,
        <<"tc_ms">> => 45000,
        <<"tw_ms">> => 30000,
        <<"capx_timeout_ms">> => 5000,
        <<"dpa_timeout_ms">> => 2000
    }.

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

native_update_operations_are_audited_test() ->
    Parent = self(),
    Write = fun(Name, Fields, _) ->
        Parent ! {native_update_write, Name, Fields},
        ok
    end,
    with_audited_manager(native_update_document(), #{write => Write}, fun(_Fixture, Token, _Seed) ->
        ?assertMatch(
            {ok, #{version := 2, persisted := true}},
            opendsc_config:command(
                Token,
                {update, 1,
                    {update_peer, <<"out">>, #{<<"diameter_host">> => <<"mme.example.net">>}}}
            )
        ),
        {ok, #{operational := Updated}} = opendsc_config:snapshot(),
        ?assertMatch([#{id := <<"out">>, enabled := false}], maps:get(peers, Updated)),
        ?assert(maps:is_key(default_route, Updated)),
        ?assertMatch(
            {ok, #{version := 3, persisted := true}},
            opendsc_config:command(
                Token, {update, 2, {remove_default_route, #{<<"routes">> => []}}}
            )
        ),
        {ok, #{operational := Removed}} = opendsc_config:snapshot(),
        ?assertNot(maps:is_key(default_route, Removed)),
        ?assertMatch({ok, #{role := administrator}}, opendsc_config:authenticate(Token)),
        lists:foreach(
            fun({Name, Action, Result, Version}) ->
                receive
                    {native_update_write, Name, Fields} ->
                        ?assertMatch(
                            #{
                                actor_id := <<"admin">>,
                                actor_role := administrator,
                                operation := Action,
                                target := <<"configuration">>,
                                source := <<"local">>,
                                result := Result,
                                version := Version
                            },
                            Fields
                        ),
                        ?assertMatch({ok, _, _}, opendsc_audit_codec:encode(Name, Fields, 0))
                after 1000 -> error({missing_native_update_audit, Name, Action})
                end
            end,
            [
                {<<"audit.intent">>, <<"updatePeer">>, pending, 1},
                {<<"audit.outcome">>, <<"updatePeer">>, success, 2},
                {<<"audit.intent">>, <<"replaceRoutes">>, pending, 2},
                {<<"audit.outcome">>, <<"replaceRoutes">>, success, 3}
            ]
        )
    end).

native_update_operations_preserve_admission_checks_test() ->
    with_audited_manager(native_update_document(), fun(Fixture, Admin, _Seed) ->
        {ok, #{token := Viewer, version := 2}} = opendsc_config:command(
            Admin, {update, 1, {create_token, <<"viewer">>, viewer}}
        ),
        Before = opendsc_config:snapshot(),
        Primary = file_bytes(maps:get(diameter_file, Fixture)),
        Operations = [
            {update_peer, <<"out">>, #{<<"diameter_host">> => <<"mme.example.net">>}},
            {remove_default_route, #{<<"routes">> => []}}
        ],
        lists:foreach(
            fun(Operation) ->
                ?assertEqual(
                    {error, authorization_denied},
                    command_error(opendsc_config:command(Viewer, {update, 2, Operation}))
                ),
                ?assertEqual(
                    {error, {version_conflict, 2}},
                    command_error(opendsc_config:command(Admin, {update, 1, Operation}))
                )
            end,
            Operations
        ),
        lists:foreach(
            fun(Operation) ->
                ?assertEqual(
                    {error, invalid_request},
                    command_error(opendsc_config:command(Admin, {update, 2, Operation}))
                )
            end,
            [
                {update_peer, <<"out">>, #{<<"unsupported">> => true}},
                {remove_default_route, #{<<"routes">> => [], <<"unsupported">> => true}}
            ]
        ),
        ?assertEqual(Before, opendsc_config:snapshot()),
        ?assertEqual(Primary, file_bytes(maps:get(diameter_file, Fixture))),
        ?assertEqual(undefined, whereis(opendsc_service))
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
        ?assertMatch(#{state_version := 6, offline_migration := none}, AfterState),
        ?assertEqual(
            maps:remove(bootstrap, BeforeState),
            maps:without([state_version, bootstrap], AfterState)
        ),
        ?assertMatch(
            #{local_capacity_reference := undefined, local_high_watermark_percent := 80},
            maps:get(bootstrap, AfterState)
        ),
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
        {ok, #{state_version => 6, offline_migration => none, audit_permits => #{}}},
        opendsc_config:code_change(old, Legacy, [])
    ).

manager_state_v3_upgrade_renames_operational_file_contexts_test() ->
    Path = <<"/private/diameter.json">>,
    Legacy = #{
        state_version => 3,
        bootstrap => #{peers_file => Path, origin_host => <<"dra.example.net">>},
        store => #{peers_file => Path, primary => Path},
        audit_permits => #{},
        active_version => 7
    },
    Expected = Legacy#{
        state_version => 6,
        offline_migration => none,
        bootstrap => #{
            diameter_file => Path,
            origin_host => <<"dra.example.net">>,
            local_capacity_reference => undefined,
            local_high_watermark_percent => 80,
            local_clear_watermark_percent => 60,
            local_reduction_percent => 25,
            local_report_validity_seconds => 30
        },
        store => #{diameter_file => Path, primary => Path}
    },
    ?assertEqual({ok, Expected}, opendsc_config:code_change(old, Legacy, [])),
    ?assertEqual({ok, Expected}, opendsc_config:code_change(old, Expected, [])).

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
            PrimaryPath = maps:get(diameter_file, Fixture),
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
                diameter_file => PrimaryPath,
                config_state_dir => StateDir,
                capture_directory => CaptureDir,
                capture_storage_quota_bytes => 1048576,
                alarm_history_path => filename:join(StateDir, "alarm-history.bin")
            }),
            {ok, Store} = opendsc_config_store:prepare(#{
                diameter_file => PrimaryPath,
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
                diameter_file,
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

backend_reads_are_narrow_bounded_and_version_bound_test() ->
    ?assertEqual({error, not_ready}, opendsc_config:management_backends(2, undefined)),
    ?assertEqual({error, not_ready}, opendsc_config:management_backend(<<"hss">>)),
    Document = backend_document(opendsc_app),
    [Backend] = maps:get(<<"backends">>, Document),
    Backends = [
        Backend#{
            <<"id">> => Id,
            <<"local_identity">> => <<Id/binary, ".example.net">>
        }
     || Id <- [<<"one">>, <<"two">>, <<"three">>]
    ],
    with_audited_manager(Document#{<<"backends">> => Backends}, fun(_, Token, _) ->
        {ok, #{version := 1, items := [First, Second], next_offset := 2}} =
            opendsc_config:management_backends(2, undefined),
        ?assertEqual(<<"one">>, maps:get(<<"id">>, First)),
        ?assertEqual(<<"two">>, maps:get(<<"id">>, Second)),
        ?assertEqual(
            {ok, #{version => 1, item => Second}},
            opendsc_config:management_backend(<<"two">>)
        ),
        ?assertMatch(
            {ok, #{items := [#{<<"id">> := <<"three">>}], next_offset := undefined}},
            opendsc_config:management_backends(2, {1, 2})
        ),
        ?assertEqual({error, not_found}, opendsc_config:management_backend(<<"missing">>)),
        ?assertEqual({error, invalid_request}, opendsc_config:management_backend(<<"hss", 0>>)),
        ?assertEqual(
            {error, invalid_request},
            opendsc_config:management_screening_items(backends, 2, undefined)
        ),
        ?assertEqual({error, invalid_request}, opendsc_config:management_backends(0, undefined)),
        ?assertEqual({error, invalid_request}, opendsc_config:management_backends(101, undefined)),
        ?assertEqual({error, invalid_request}, opendsc_config:management_backends(2, {1, 3})),
        ?assertMatch(
            {ok, #{version := 2}},
            opendsc_config:command(
                Token,
                {update, 1,
                    {audit, patch_backend,
                        {patch_item, backends, <<"one">>, #{<<"answer_timeout_ms">> => 1500}}}}
            )
        ),
        ?assertEqual(
            {error, {version_conflict, 2}}, opendsc_config:management_backends(2, {1, 2})
        )
    end).

backend_runtime_patch_preserves_settings_and_rejects_invalid_changes_atomically_test() ->
    Document = backend_document(opendsc_app),
    [Backend] = maps:get(<<"backends">>, Document),
    with_audited_manager(
        Document#{<<"backends">> => [Backend#{<<"answer_timeout_ms">> => 2000}]},
        fun(Fixture, Token, _) ->
            ?assertMatch(
                {ok, #{version := 2}},
                opendsc_config:command(
                    Token,
                    {update, 1,
                        {audit, patch_backend,
                            {patch_item, backends, <<"hss">>, #{
                                <<"alarm_raise_count">> => 8, <<"alarm_clear_count">> => 3
                            }}}}
                )
            ),
            {ok, #{item := Applied}} = opendsc_config:management_backend(<<"hss">>),
            ?assertEqual(2000, maps:get(<<"answer_timeout_ms">>, Applied)),
            ?assertEqual(8, maps:get(<<"alarm_raise_count">>, Applied)),
            Before = file_bytes(maps:get(diameter_file, Fixture)),
            lists:foreach(
                fun(Fields) ->
                    ?assertMatch(
                        {error, _},
                        command_error(
                            opendsc_config:command(
                                Token,
                                {update, 2,
                                    {audit, patch_backend,
                                        {patch_item, backends, <<"hss">>, Fields}}}
                            )
                        )
                    ),
                    ?assertEqual(Before, file_bytes(maps:get(diameter_file, Fixture))),
                    ?assertEqual(
                        {ok, #{version => 2, item => Applied}},
                        opendsc_config:management_backend(<<"hss">>)
                    )
                end,
                [
                    #{},
                    #{<<"id">> => <<"other">>},
                    #{<<"module">> => <<"opendsc_config">>},
                    #{<<"local_identity">> => <<"other.example.net">>},
                    #{<<"applications">> => [16777251]},
                    #{<<"unknown">> => true},
                    #{<<"alarm_clear_count">> => 8},
                    #{<<"answer_timeout_ms">> => 99}
                ]
            ),
            ?assertMatch(
                {error, _},
                command_error(
                    opendsc_config:command(
                        Token,
                        {update, 1,
                            {audit, patch_backend,
                                {patch_item, backends, <<"hss">>, #{
                                    <<"answer_timeout_ms">> => 1500
                                }}}}
                    )
                )
            ),
            ?assertMatch(
                {ok, #{version := 3}},
                opendsc_config:command(
                    Token,
                    {update, 2,
                        {audit, patch_backend,
                            {patch_item, backends, <<"hss">>, #{
                                <<"answer_timeout_ms">> => null
                            }}}}
                )
            ),
            {ok, #{item := Reset}} = opendsc_config:management_backend(<<"hss">>),
            ?assertEqual(1000, maps:get(<<"answer_timeout_ms">>, Reset)),
            ?assertEqual(8, maps:get(<<"alarm_raise_count">>, Reset))
        end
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

invalid_authenticated_command_retains_audit_actor_test() ->
    Parent = self(),
    Write = fun(Name, Fields, _) ->
        Parent ! {invalid_authenticated_command, Name, Fields},
        ok
    end,
    with_audited_manager(backup_document(), #{write => Write}, fun(Fixture, Token, _Seed) ->
        Before = opendsc_config:snapshot(),
        Primary = file_bytes(maps:get(diameter_file, Fixture)),
        ?assertEqual(
            {error, invalid_request},
            command_error(
                opendsc_config:command(
                    Token,
                    {update, 1,
                        {audit, update_peer,
                            {update_peer, <<"out">>, #{<<"unsupported">> => true}}}}
                )
            )
        ),
        lists:foreach(
            fun(Name) ->
                receive
                    {invalid_authenticated_command, Name, Fields} ->
                        ?assertEqual(<<"admin">>, maps:get(actor_id, Fields)),
                        ?assertEqual(administrator, maps:get(actor_role, Fields)),
                        case Name of
                            <<"audit.outcome">> -> ?assertEqual(denied, maps:get(result, Fields));
                            _ -> ok
                        end
                after 1000 -> error({missing_authenticated_denial, Name})
                end
            end,
            [<<"audit.intent">>, <<"audit.outcome">>]
        ),
        ?assertEqual(Before, opendsc_config:snapshot()),
        ?assertEqual(Primary, file_bytes(maps:get(diameter_file, Fixture)))
    end).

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
            Primary = file_bytes(maps:get(diameter_file, Fixture)),
            ?assertEqual(
                {error, authentication_failed},
                command_error(opendsc_config:command(Invalid, {apply, 1, Seed}))
            ),
            receive
                {audit_invalid_command, <<"audit.intent">>, Intent} ->
                    ?assertEqual(null, maps:get(actor_id, Intent)),
                    ?assertEqual(null, maps:get(actor_role, Intent))
            after 1000 -> error(missing_invalid_intent)
            end,
            receive
                {audit_invalid_command, <<"audit.outcome">>, Outcome} ->
                    ?assertEqual(null, maps:get(actor_id, Outcome)),
                    ?assertEqual(null, maps:get(actor_role, Outcome)),
                    ?assertEqual(denied, maps:get(result, Outcome))
            after 1000 -> error(missing_invalid_outcome)
            end,
            ?assertEqual(Before, opendsc_config:snapshot()),
            ?assertEqual(Primary, file_bytes(maps:get(diameter_file, Fixture)))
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
            Primary = file_bytes(maps:get(diameter_file, Fixture)),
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
            ?assertEqual(Primary, file_bytes(maps:get(diameter_file, Fixture)))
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
            Primary = file_bytes(maps:get(diameter_file, Fixture)),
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
            ?assertEqual(Primary, file_bytes(maps:get(diameter_file, Fixture)))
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
            Primary = file_bytes(maps:get(diameter_file, Fixture)),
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
            ?assertEqual(Primary, file_bytes(maps:get(diameter_file, Fixture)))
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
            Primary = file_bytes(maps:get(diameter_file, Fixture)),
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
            ?assertEqual(Primary, file_bytes(maps:get(diameter_file, Fixture)))
        end
    ).

offline_authentication_denial_is_audited_test_() ->
    [
        {atom_to_list(Mode), fun() -> offline_authentication_denial(Mode) end}
     || Mode <- [success, intent_failure, outcome_failure]
    ].

offline_authentication_denial(Mode) ->
    Parent = self(),
    Write = fun(Name, Fields, _) ->
        Result =
            case {Mode, Name} of
                {intent_failure, <<"audit.intent">>} -> {error, audit_failure};
                {outcome_failure, <<"audit.outcome">>} -> {error, audit_failure};
                _ -> ok
            end,
        Parent ! {queued_denial_write, Name, Fields, Result},
        Result
    end,
    with_audited_manager(backup_document(), #{write => Write}, fun(Fixture, Token, _Seed) ->
        Bootstrap = maps:get(manager_bootstrap, Fixture),
        Primary = maps:get(diameter_file, Fixture),
        {ok, Operational, _} = opendsc_config_schema:decode(file_bytes(Primary), #{
            source => stored,
            primary_identity => maps:get(origin_host, Bootstrap),
            application_modules => maps:get(application_modules, Bootstrap)
        }),
        ok = gen_server:stop(opendsc_config),
        {ok, Store} = opendsc_config_store:prepare_read_only(#{
            diameter_file => Primary,
            config_state_dir => maps:get(config_state_dir, Fixture),
            release_root => filename:join(maps:get(directory, Fixture), "release")
        }),
        Plan = #{
            source_version => 1, config => Bootstrap, operational => Operational, store => Store
        },
        {ok, Offline} = opendsc_config:start_link(#{offline_migration => Plan}),
        try
            ?assertEqual({error, maintenance_only}, opendsc_config:snapshot()),
            Before = opendsc_config:runtime_config(),
            {ok, Versions} = file:list_dir(maps:get(versions_dir, Store)),
            Paths =
                [Primary, maps:get(lkg, Store)] ++
                    [
                        filename:join(maps:get(versions_dir, Store), Name)
                     || Name <- Versions
                    ],
            Contents = [{Path, file_bytes(Path)} || Path <- Paths],
            Output = filename:join(maps:get(directory, Fixture), "prepared"),
            Invalid = <<"invalid-offline-credential">>,
            Source = <<"127.0.0.1">>,
            Audit = whereis(opendsc_audit),
            Reply = opendsc_audit:execute_config_command(
                Invalid, {migrate_globals, 1, #{output_directory => Output}}, Source, 1000
            ),
            {Reason, Id} =
                case Reply of
                    {audited, {error, Denied}, OperationId} ->
                        {Denied, OperationId};
                    {error, #{reason := Failure, operation_id := OperationId}} ->
                        {Failure, OperationId}
                end,
            ?assert(is_process_alive(Audit)),
            ?assertEqual(
                case Mode of
                    success -> authentication_failed;
                    intent_failure -> audit_failure;
                    outcome_failure -> uncertain
                end,
                Reason
            ),
            Writes = queued_denial_writes([]),
            ?assertEqual(
                case Mode of
                    intent_failure -> [<<"audit.intent">>];
                    _ -> [<<"audit.intent">>, <<"audit.outcome">>]
                end,
                [Name || {Name, _, _} <- Writes]
            ),
            lists:foreach(
                fun({Name, Fields, _}) ->
                    ?assertMatch(
                        #{
                            operation_id := Id,
                            actor_id := null,
                            actor_role := null,
                            operation := unknown_operation,
                            target := <<"configuration">>,
                            source := Source,
                            version := null
                        },
                        Fields
                    ),
                    ?assertMatch({ok, _, _}, opendsc_audit_codec:encode(Name, Fields, 0)),
                    ?assertEqual(
                        case Name of
                            <<"audit.intent">> -> pending;
                            <<"audit.outcome">> -> denied
                        end,
                        maps:get(result, Fields)
                    )
                end,
                Writes
            ),
            Sequences = [maps:get(sequence, Fields) || {_, Fields, _} <- Writes],
            ?assertEqual(lists:usort(Sequences), Sequences),
            Pending = opendsc_audit:pending_test(Audit),
            case Mode of
                success -> ?assertEqual([], Pending);
                _ -> ?assertMatch([#{operation_id := Id}], Pending)
            end,
            Encoded = term_to_binary({Writes, Pending}),
            lists:foreach(
                fun(Secret) -> ?assertEqual(nomatch, binary:match(Encoded, Secret)) end,
                [Token, Invalid, list_to_binary(Output)]
            ),
            ?assertEqual(Before, opendsc_config:runtime_config()),
            ?assertEqual(Contents, [{Path, file_bytes(Path)} || Path <- Paths]),
            ?assertEqual(false, filelib:is_dir(Output)),
            ?assertEqual(#{}, maps:get(audit_permits, sys:get_state(Offline))),
            ?assertEqual(undefined, whereis(opendsc_service))
        after
            gen_server:stop(Offline)
        end
    end).

queued_revoked_command_is_audited_test_() ->
    [
        {atom_to_list(Mode), {timeout, 15, fun() -> queued_revoked_command(Mode) end}}
     || Mode <- [success, intent_failure, outcome_failure]
    ].

queued_revoked_command(Mode) ->
    Parent = self(),
    Write = fun(Name, Fields, _) ->
        case {Name, maps:get(operation, Fields)} of
            {<<"audit.intent">>, <<"revokeToken">>} ->
                Parent ! {queued_revocation_gate, self()},
                receive
                    release_revocation -> ok
                after 3000 -> error(revocation_gate_timeout)
                end;
            _ ->
                ok
        end,
        Result =
            case {Mode, Name, maps:get(operation, Fields)} of
                {intent_failure, <<"audit.intent">>, unknown_operation} -> {error, audit_failure};
                {outcome_failure, <<"audit.outcome">>, unknown_operation} -> {error, audit_failure};
                _ -> ok
            end,
        Parent ! {queued_denial_write, Name, Fields, Result},
        Result
    end,
    Seed0 = (backup_document())#{<<"peers">> => [identity_peer(<<"opendsc.example.net">>)]},
    with_audited_manager(Seed0, #{write => Write}, fun(Fixture, Controller, Seed) ->
        {ok, #{token := Victim, token_id := TokenId, version := Version}} =
            opendsc_config:command(
                Controller, {update, 1, {create_token, <<"victim">>, administrator}}
            ),
        InitialWrites = queued_denial_writes([]),
        spawn_link(fun() ->
            Parent !
                {queued_revocation_reply,
                    opendsc_config:command(Controller, {update, Version, {revoke_token, TokenId}})}
        end),
        Writer =
            receive
                {queued_revocation_gate, Pid} -> Pid
            after 1000 -> error(revocation_not_started)
            end,
        Marker = <<"private-queued-candidate-marker">>,
        Source = <<"127.0.0.1">>,
        spawn_link(fun() ->
            Parent !
                {queued_denied_reply,
                    opendsc_config:command(
                        Victim, {apply, Version, Seed#{<<"private_candidate">> => Marker}}, Source
                    )}
        end),
        Audit = whereis(opendsc_audit),
        await_queued_config_command(Audit, 100),
        Writer ! release_revocation,
        CommittedVersion = Version + 1,
        receive
            {queued_revocation_reply, {ok, #{version := CommittedVersion}}} -> ok
        after 3000 -> error(revocation_not_committed)
        end,
        {ok, #{version := CommittedVersion}} = Before = opendsc_config:snapshot(),
        Primary = file_bytes(maps:get(diameter_file, Fixture)),
        Reply =
            receive
                {queued_denied_reply, Result} -> Result
            after 3000 -> error(queued_denial_not_returned)
            end,
        Writes = queued_denial_writes([]),
        DenialWrites = [
            {Name, Fields, Result}
         || {Name, #{operation := unknown_operation} = Fields, Result} <- Writes
        ],
        ExpectedCount =
            case Mode of
                intent_failure -> 1;
                _ -> 2
            end,
        ?assertEqual(ExpectedCount, length(DenialWrites)),
        {error, #{operation_id := Id, reason := Reason}} = Reply,
        ExpectedReason =
            case Mode of
                success -> authentication_failed;
                intent_failure -> audit_failure;
                outcome_failure -> uncertain
            end,
        ?assertEqual(ExpectedReason, Reason),
        [{<<"audit.intent">>, Intent, _} | _] = DenialWrites,
        ?assertEqual(pending, maps:get(result, Intent)),
        lists:foreach(
            fun({Name, Fields, _}) ->
                ?assertMatch(
                    #{
                        operation_id := Id,
                        actor_id := null,
                        actor_role := null,
                        target := <<"configuration">>,
                        source := Source,
                        version := CommittedVersion
                    },
                    Fields
                ),
                ?assertMatch({ok, _, _}, opendsc_audit_codec:encode(Name, Fields, 0)),
                case Name of
                    <<"audit.outcome">> -> ?assertEqual(denied, maps:get(result, Fields));
                    _ -> ok
                end
            end,
            DenialWrites
        ),
        Sequences = [maps:get(sequence, Fields) || {_, Fields, _} <- InitialWrites ++ Writes],
        ?assertEqual(lists:usort(Sequences), Sequences),
        Pending = opendsc_audit:pending_test(Audit),
        case Mode of
            success -> ?assertEqual([], Pending);
            _ -> ?assertMatch([#{operation_id := Id}], Pending)
        end,
        Encoded = term_to_binary({InitialWrites, Writes, Pending}),
        lists:foreach(
            fun(Secret) -> ?assertEqual(nomatch, binary:match(Encoded, Secret)) end,
            [Controller, Victim, Marker]
        ),
        ?assertEqual(Before, opendsc_config:snapshot()),
        ?assertEqual(Primary, file_bytes(maps:get(diameter_file, Fixture))),
        ?assertEqual(undefined, whereis(opendsc_service))
    end).

await_queued_config_command(_Audit, 0) ->
    error(command_not_queued);
await_queued_config_command(Audit, Remaining) ->
    {messages, Messages} = process_info(Audit, messages),
    case
        lists:any(
            fun
                ({'$gen_call', _, {execute_config_command, _, _, _, _, _}}) -> true;
                (_) -> false
            end,
            Messages
        )
    of
        true ->
            ok;
        false ->
            timer:sleep(10),
            await_queued_config_command(Audit, Remaining - 1)
    end.

queued_denial_writes(Acc) ->
    receive
        {queued_denial_write, Name, Fields, Result} ->
            queued_denial_writes([{Name, Fields, Result} | Acc])
    after 0 ->
        lists:reverse(Acc)
    end.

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
            Primary = file_bytes(maps:get(diameter_file, Fixture)),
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
            ?assertEqual(Primary, file_bytes(maps:get(diameter_file, Fixture)))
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
            diameter_file => maps:get(diameter_file, Fixture),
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
        ok = file:write_file(maps:get(diameter_file, Fixture), <<"corrupt primary">>),
        {ok, RecoveryStore} = opendsc_config_store:prepare(#{
            diameter_file => maps:get(diameter_file, Fixture),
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
            Primary = maps:get(diameter_file, Fixture),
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
                diameter_file => Primary,
                config_state_dir => StateDir,
                capture_directory => CaptureDir,
                capture_storage_quota_bytes => 1048576,
                config_persist_retry_ms => 20
            }),
            {ok, Store} = opendsc_config_store:prepare(#{
                diameter_file => Primary,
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

native_update_document() ->
    (backup_document())#{
        <<"peers">> => [
            (identity_peer(<<"opendsc.example.net">>))#{<<"enabled">> => false}
        ],
        <<"default_route">> => #{
            <<"action">> => <<"relay">>,
            <<"peers">> => [#{<<"peer_id">> => <<"out">>}]
        }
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

-module(opendsc_backup_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("kernel/include/file.hrl").

-export([
    suite/0,
    all/0,
    offline_restore_preserves_modes_and_excludes_runtime/1,
    schema1_backup_round_trip/1,
    schema1_backup_rejects_old_inputs/1,
    legacy_schema2_backup_is_rejected/1,
    offline_backup_rejects_unsafe_inputs/1,
    tampered_restore_is_atomic/1,
    backup_rejects_unsafe_permissions_and_repository_destinations/1,
    source_mutation_prevents_artifact_publication/1,
    source_replacement_prevents_artifact_publication/1,
    managed_backup_selects_pseudonym_sources/1,
    pseudonym_backup_members_restore_atomically/1,
    management_backup_queries_are_scoped/1,
    online_backup_uses_authenticated_loopback_rpc_without_sending_key_bytes/1
]).

suite() -> [{timetrap, {seconds, 60}}].

all() ->
    [
        offline_restore_preserves_modes_and_excludes_runtime,
        schema1_backup_round_trip,
        schema1_backup_rejects_old_inputs,
        legacy_schema2_backup_is_rejected,
        offline_backup_rejects_unsafe_inputs,
        tampered_restore_is_atomic,
        backup_rejects_unsafe_permissions_and_repository_destinations,
        source_mutation_prevents_artifact_publication,
        source_replacement_prevents_artifact_publication,
        managed_backup_selects_pseudonym_sources,
        pseudonym_backup_members_restore_atomically,
        management_backup_queries_are_scoped,
        online_backup_uses_authenticated_loopback_rpc_without_sending_key_bytes
    ].

schema1_backup_round_trip(_Config) ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Options = Fixture#{release_root => code:lib_dir(opendsc)},
        prepare_schema1_snapshot(Options),
        Directory = maps:get(directory, Fixture),
        Bootstrap = filename:join(Directory, "sys.config"),
        KeyFile = filename:join(Directory, "backup.key"),
        Output = filename:join(Directory, "schema1.odsc"),
        ok = file:write_file(Bootstrap, <<"{opendsc,[]}.\n">>, [exclusive]),
        ok = write_private(KeyFile, crypto:strong_rand_bytes(32)),
        BackupOptions = Options#{
            mode => offline,
            bootstrap_file => Bootstrap,
            key_file => KeyFile,
            output => Output,
            external_files => []
        },
        Paths = [
            maps:get(diameter_file, Fixture),
            version_path(Fixture, 1),
            version_path(Fixture, 2),
            maps:get(last_known_good, Fixture)
        ],
        Before = [read_file(Path) || Path <- Paths],
        {ok, _} = opendsc_backup:create(BackupOptions),
        Plaintext = opendsc_backup:decrypt_payload(read_file(Output), read_file(KeyFile)),
        {ok, Archive} = erl_tar:extract({binary, Plaintext}, [memory]),
        Manifest = json:decode(proplists:get_value("manifest.json", Archive)),
        ?assertEqual(1, maps:get(<<"schema_version">>, Manifest)),
        lists:foreach(fun(Path) -> ok = file:write_file(Path, <<"changed">>) end, Paths),
        {ok, _} = opendsc_backup:restore(BackupOptions#{input => Output}),
        ?assertEqual(Before, [read_file(Path) || Path <- Paths])
    end).

schema1_backup_rejects_old_inputs(_Config) ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Options = Fixture#{release_root => code:lib_dir(opendsc)},
        prepare_schema1_snapshot(Options),
        Directory = maps:get(directory, Fixture),
        Bootstrap = filename:join(Directory, "sys.config"),
        KeyFile = filename:join(Directory, "backup.key"),
        Output = filename:join(Directory, "invalid.odsc"),
        ok = file:write_file(Bootstrap, <<"{opendsc,[]}.\n">>, [exclusive]),
        ok = write_private(KeyFile, crypto:strong_rand_bytes(32)),
        BackupOptions = Options#{
            mode => offline,
            bootstrap_file => Bootstrap,
            key_file => KeyFile,
            output => Output,
            external_files => []
        },
        PrimaryPath = maps:get(diameter_file, Fixture),
        Primary = json:decode(read_file(PrimaryPath)),
        [First | Rest] = maps:get(<<"peers">>, Primary),
        OldPeer = (maps:without(
            [<<"diameter_host">>, <<"diameter_realm">>, <<"local_port">>], First
        ))#{
            <<"origin_host">> => <<"in.example.net">>,
            <<"origin_realm">> => <<"example.net">>,
            <<"listener_id">> => <<"old">>
        },
        Invalid = [
            maps:remove(<<"schema_version">>, Primary),
            Primary#{<<"schema_version">> => 6},
            Primary#{<<"peers">> => [OldPeer | Rest]}
        ],
        lists:foreach(
            fun(Document) ->
                Content = maps:without([<<"history">>, <<"sha256">>], Document),
                Digest = binary:encode_hex(
                    crypto:hash(sha256, opendsc_config_store:canonical(Content)), lowercase
                ),
                Stored = Content#{<<"sha256">> => Digest},
                [_ | Older] = maps:get(<<"history">>, Document),
                Bad = opendsc_config_store:canonical(
                    Stored#{<<"history">> => [history_entry(Stored) | Older]}
                ),
                BadVersion = opendsc_config_store:canonical(Stored),
                VersionPath = version_path(Fixture, 2),
                ok = file:write_file(VersionPath, BadVersion),
                ok = file:write_file(PrimaryPath, Bad),
                ?assertMatch({error, _}, opendsc_backup:create(BackupOptions)),
                ?assertEqual(Bad, read_file(PrimaryPath)),
                ?assertEqual(BadVersion, read_file(VersionPath)),
                ?assertEqual({error, enoent}, file:read_link_info(Output))
            end,
            Invalid
        )
    end).

offline_restore_preserves_modes_and_excludes_runtime(_Config) ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Options = Fixture#{release_root => code:lib_dir(opendsc)},
        prepare_durable_snapshot(Options),
        Directory = maps:get(directory, Fixture),
        Bootstrap = filename:join(Directory, "sys.config"),
        KeyFile = filename:join(Directory, "backup.key"),
        Output = filename:join(Directory, "backup.odsc"),
        Certificate = filename:join(Directory, "server.pem"),
        RuntimeState = filename:join(Directory, "runtime-state.json"),
        ok = file:write_file(Bootstrap, <<"{opendsc,[]}.\n">>, [exclusive]),
        ok = file:change_mode(Bootstrap, 8#640),
        ok = write_private(KeyFile, crypto:strong_rand_bytes(32)),
        ok = file:write_file(Certificate, <<"certificate">>, [exclusive]),
        ok = file:change_mode(Certificate, 8#640),
        ok = file:write_file(RuntimeState, <<"transient">>, [exclusive]),
        External = [#{path => Certificate, relative_path => <<"external/server.pem">>}],
        BackupOptions = Options#{
            mode => offline,
            bootstrap_file => Bootstrap,
            key_file => KeyFile,
            output => Output,
            external_files => External
        },
        {ok, #{backup_id := BackupId}} = opendsc_backup:create(BackupOptions),
        {ok, ArtifactInfo} = file:read_link_info(Output),
        ?assertEqual(8#600, ArtifactInfo#file_info.mode band 8#777),
        ?assertEqual(1, ArtifactInfo#file_info.links),
        {ok, KeyInfo} = file:read_link_info(KeyFile),
        {ok, DirectoryInfo} = file:read_link_info(Directory),
        ?assertEqual(8#600, KeyInfo#file_info.mode band 8#777),
        ?assertEqual(8#700, DirectoryInfo#file_info.mode band 8#777),
        ?assertEqual(KeyInfo#file_info.uid, ArtifactInfo#file_info.uid),
        ?assertEqual(KeyInfo#file_info.uid, DirectoryInfo#file_info.uid),
        Artifact = read_file(Output),
        Plaintext = opendsc_backup:decrypt_payload(Artifact, read_file(KeyFile)),
        {ok, Archive} = erl_tar:extract({binary, Plaintext}, [memory]),
        Manifest = json:decode(proplists:get_value("manifest.json", Archive)),
        ?assertEqual(1, maps:get(<<"schema_version">>, Manifest)),
        Primary = json:decode(proplists:get_value("config/peers.json", Archive)),
        ?assertEqual(1, maps:get(<<"schema_version">>, Primary)),
        ?assertEqual([], maps:get(<<"backends">>, Primary)),
        ?assert(maps:is_key(<<"partners">>, Primary)),
        ?assert(maps:is_key(<<"roles">>, Primary)),
        ?assertEqual(false, lists:keymember("runtime-state.json", 1, Archive)),
        ?assertEqual(true, lists:keymember("external/server.pem", 1, Archive)),
        ok = file:write_file(Bootstrap, <<"changed">>),
        ok = file:write_file(Certificate, <<"changed">>),
        {ok, #{backup_id := BackupId}} = opendsc_backup:restore(
            BackupOptions#{input => Output}
        ),
        ?assertEqual(<<"{opendsc,[]}.\n">>, read_file(Bootstrap)),
        ?assertEqual(<<"certificate">>, read_file(Certificate)),
        {ok, BootstrapInfo} = file:read_link_info(Bootstrap),
        {ok, CertificateInfo} = file:read_link_info(Certificate),
        ?assertEqual(8#640, BootstrapInfo#file_info.mode band 8#777),
        ?assertEqual(8#640, CertificateInfo#file_info.mode band 8#777)
    end).

legacy_schema2_backup_is_rejected(_Config) ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Options = Fixture#{release_root => code:lib_dir(opendsc)},
        prepare_durable_snapshot(Options),
        Directory = maps:get(directory, Fixture),
        Bootstrap = filename:join(Directory, "sys.config"),
        KeyFile = filename:join(Directory, "backup.key"),
        Output = filename:join(Directory, "legacy.odsc"),
        Primary = schema2_document(1),
        PrimaryBytes = opendsc_config_store:canonical(
            Primary#{<<"history">> => [history_entry(Primary)]}
        ),
        VersionBytes = opendsc_config_store:canonical(Primary),
        LkgBytes = VersionBytes,
        ok = file:write_file(maps:get(diameter_file, Fixture), PrimaryBytes),
        ok = file:write_file(version_path(Fixture, 1), VersionBytes),
        ok = file:write_file(maps:get(last_known_good, Fixture), LkgBytes),
        ok = file:write_file(Bootstrap, <<"{opendsc,[]}.\n">>, [exclusive]),
        ok = write_private(KeyFile, crypto:strong_rand_bytes(32)),
        BackupOptions = Options#{
            mode => offline,
            bootstrap_file => Bootstrap,
            key_file => KeyFile,
            output => Output,
            external_files => []
        },
        ?assertMatch({error, _}, opendsc_backup:create(BackupOptions)),
        ?assertEqual({error, enoent}, file:read_link_info(Output)),
        ?assertEqual(PrimaryBytes, read_file(maps:get(diameter_file, Fixture))),
        ?assertEqual(VersionBytes, read_file(version_path(Fixture, 1))),
        ?assertEqual(LkgBytes, read_file(maps:get(last_known_good, Fixture)))
    end).

offline_backup_rejects_unsafe_inputs(_Config) ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Options = Fixture#{release_root => code:lib_dir(opendsc)},
        prepare_durable_snapshot(Options),
        Directory = maps:get(directory, Fixture),
        Bootstrap = filename:join(Directory, "sys.config"),
        KeyFile = filename:join(Directory, "backup.key"),
        Output = filename:join(Directory, "backup.odsc"),
        Certificate = filename:join(Directory, "oversized.pem"),
        ok = file:write_file(Bootstrap, <<"{opendsc,[]}.\n">>, [exclusive]),
        ok = write_private(KeyFile, crypto:strong_rand_bytes(31)),
        BaseOptions = Options#{
            mode => offline,
            bootstrap_file => Bootstrap,
            key_file => KeyFile,
            output => Output,
            external_files => []
        },
        ?assertEqual({error, invalid_key_file}, opendsc_backup:create(BaseOptions)),
        ?assertEqual({error, enoent}, file:read_link_info(Output)),
        ok = file:delete(KeyFile),
        ok = write_private(KeyFile, crypto:strong_rand_bytes(33)),
        ?assertEqual({error, source_too_large}, opendsc_backup:create(BaseOptions)),
        ?assertEqual({error, enoent}, file:read_link_info(Output)),
        ok = file:delete(KeyFile),
        ok = write_private(KeyFile, crypto:strong_rand_bytes(32)),
        ok = file:write_file(Certificate, binary:copy(<<"x">>, 1048577), [exclusive]),
        ?assertEqual(
            {error, source_too_large},
            opendsc_backup:create(BaseOptions#{
                external_files => [
                    #{path => Certificate, relative_path => <<"external/oversized.pem">>}
                ]
            })
        ),
        ?assertEqual({error, enoent}, file:read_link_info(Output)),
        OversizedBootstrap = filename:join(Directory, "oversized.sys.config"),
        ok = file:write_file(OversizedBootstrap, binary:copy(<<"x">>, 1048577), [exclusive]),
        ?assertEqual(
            {error, source_too_large},
            opendsc_backup:create(BaseOptions#{
                bootstrap_file => OversizedBootstrap,
                external_files => []
            })
        ),
        ?assertEqual({error, enoent}, file:read_link_info(Output)),
        UnsafeDirectory = filename:join(
            code:lib_dir(opendsc),
            ".backup-test-" ++ binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(8)))
        ),
        ok = file:make_dir(UnsafeDirectory),
        ok = file:change_mode(UnsafeDirectory, 8#700),
        try
            ReleaseOutput = filename:join(UnsafeDirectory, "backup.odsc"),
            ?assertEqual(
                {error, invalid_output_path},
                opendsc_backup:create(BaseOptions#{output => ReleaseOutput})
            )
        after
            ok = file:del_dir(UnsafeDirectory)
        end
    end).

tampered_restore_is_atomic(_Config) ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Options = Fixture#{release_root => code:lib_dir(opendsc)},
        prepare_schema1_snapshot(Options),
        Directory = maps:get(directory, Fixture),
        Bootstrap = filename:join(Directory, "sys.config"),
        KeyFile = filename:join(Directory, "backup.key"),
        Output = filename:join(Directory, "backup.odsc"),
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
        ok = file:write_file(maps:get(diameter_file, Fixture), <<"preserve this">>),
        Paths = [
            maps:get(diameter_file, Fixture),
            version_path(Fixture, 1),
            version_path(Fixture, 2),
            maps:get(last_known_good, Fixture)
        ],
        BeforeRestore = [read_file(Path) || Path <- Paths],
        {ok, Artifact} = file:read_file(Output),
        ok = file:write_file(Output, flip_byte(Artifact, byte_size(Artifact) - 1)),
        ?assertMatch(
            {error, invalid_authentication},
            opendsc_backup:restore(BackupOptions#{input => Output})
        ),
        ?assertEqual(BeforeRestore, [read_file(Path) || Path <- Paths])
    end).

backup_rejects_unsafe_permissions_and_repository_destinations(_Config) ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Options = Fixture#{release_root => code:lib_dir(opendsc)},
        prepare_durable_snapshot(Options),
        Directory = maps:get(directory, Fixture),
        Bootstrap = filename:join(Directory, "sys.config"),
        KeyFile = filename:join(Directory, "backup.key"),
        ok = file:write_file(Bootstrap, <<"{opendsc,[]}.\n">>, [exclusive]),
        ok = write_private(KeyFile, crypto:strong_rand_bytes(32)),
        BaseOptions = Options#{
            mode => offline,
            bootstrap_file => Bootstrap,
            key_file => KeyFile,
            external_files => []
        },
        BadKeyModeOutput = filename:join(Directory, "bad-key-mode.odsc"),
        ok = file:change_mode(KeyFile, 8#640),
        ?assertEqual(
            {error, invalid_key_file},
            opendsc_backup:create(BaseOptions#{output => BadKeyModeOutput})
        ),
        ok = file:change_mode(KeyFile, 8#600),
        BadOutputDirectory = filename:join(Directory, "bad-output-mode"),
        ok = file:make_dir(BadOutputDirectory),
        ok = file:change_mode(BadOutputDirectory, 8#750),
        ?assertEqual(
            {error, invalid_output_directory},
            opendsc_backup:create(BaseOptions#{
                output => filename:join(BadOutputDirectory, "backup.odsc")
            })
        ),
        RepositoryRoot = opendsc_config_test_support:repository_root(),
        RepositoryDirectory = filename:join(
            RepositoryRoot,
            ".backup-test-" ++ binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(8)))
        ),
        ok = file:make_dir(RepositoryDirectory),
        ok = file:change_mode(RepositoryDirectory, 8#700),
        try
            ?assertEqual(
                {error, invalid_output_path},
                opendsc_backup:create(BaseOptions#{
                    output => filename:join(RepositoryDirectory, "backup.odsc")
                })
            )
        after
            ok = file:del_dir(RepositoryDirectory)
        end
    end).

source_mutation_prevents_artifact_publication(_Config) ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Options = Fixture#{release_root => code:lib_dir(opendsc)},
        prepare_durable_snapshot(Options),
        Directory = maps:get(directory, Fixture),
        Bootstrap = filename:join(Directory, "sys.config"),
        KeyFile = filename:join(Directory, "backup.key"),
        Output = filename:join(Directory, "backup.odsc"),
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

source_replacement_prevents_artifact_publication(_Config) ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Options = Fixture#{release_root => code:lib_dir(opendsc)},
        prepare_durable_snapshot(Options),
        Directory = maps:get(directory, Fixture),
        Bootstrap = filename:join(Directory, "sys.config"),
        Replacement = filename:join(Directory, "replacement.sys.config"),
        KeyFile = filename:join(Directory, "backup.key"),
        Output = filename:join(Directory, "backup.odsc"),
        ok = file:write_file(Bootstrap, <<"{opendsc,[]}.\n">>, [exclusive]),
        ok = write_private(KeyFile, crypto:strong_rand_bytes(32)),
        Hook = fun
            (source_revalidation, SourcePath) when SourcePath =:= Bootstrap ->
                {ok, OriginalInfo} = file:read_link_info(SourcePath),
                ok = file:write_file(Replacement, read_file(SourcePath), [exclusive]),
                ok = file:change_mode(Replacement, OriginalInfo#file_info.mode band 8#777),
                ok = file:delete(SourcePath),
                ok = file:rename(Replacement, SourcePath),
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

online_backup_uses_authenticated_loopback_rpc_without_sending_key_bytes(_Config) ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Directory = maps:get(directory, Fixture),
        Home = filename:join(Directory, "home"),
        ReleaseRoot = filename:join(Directory, "release"),
        Bootstrap = filename:join(Directory, "sys.config"),
        Peers = filename:join(Directory, "diameter.json"),
        State = filename:join(Directory, "config-state"),
        KeyFile = filename:join(Directory, "backup.key"),
        Output = filename:join(Directory, "backup.odsc"),
        CookieFile = filename:join(Home, ".erlang.cookie"),
        CliPath = filename:join([build_root(), "cli", "opendsc-backup"]),
        StubPath = filename:join([
            repository_root(), "test", "fixtures", "f11", "online_rpc", "opendsc_backup.erl"
        ]),
        Secret = <<"F11-KEY-BYTES-MUST-STAY-LOCAL!!!">>,
        Cookie = binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16))),
        ok = file:make_dir(Home),
        ok = filelib:ensure_dir(
            filename:join([ReleaseRoot, "lib", "opendsc", "ebin", "placeholder"])
        ),
        ok = file:write_file(Bootstrap, <<"{opendsc,[]}.\n">>, [exclusive]),
        ok = file:write_file(Peers, <<"{}">>, [exclusive]),
        ok = write_private(KeyFile, Secret),
        ok = file:write_file(CookieFile, Cookie, [exclusive]),
        ok = file:change_mode(CookieFile, 8#400),
        {ok, KeyInfo} = file:read_link_info(KeyFile),
        {ok, DirectoryInfo} = file:read_link_info(Directory),
        ?assertEqual(8#600, KeyInfo#file_info.mode band 8#777),
        ?assertEqual(8#700, DirectoryInfo#file_info.mode band 8#777),
        ?assertEqual(KeyInfo#file_info.uid, DirectoryInfo#file_info.uid),
        {ok, opendsc_backup, StubBeam} = compile:file(StubPath, [binary, report_errors]),
        PeerName = list_to_atom(
            "opendsc_backup_" ++ integer_to_list(erlang:unique_integer([positive]))
        ),
        PeerNode = atom_to_list(PeerName) ++ "@127.0.0.1",
        {ok, Peer, _Node} = peer:start_link(#{
            name => PeerName,
            host => "127.0.0.1",
            longnames => true,
            connection => standard_io,
            args => ["-setcookie", Cookie]
        }),
        try
            ?assertEqual(
                {module, opendsc_backup},
                peer:call(Peer, code, load_binary, [opendsc_backup, StubPath, StubBeam])
            ),
            {0, _OutputText} = run_online_cli(
                CliPath, Home, ReleaseRoot, Bootstrap, Peers, State, KeyFile, Output, PeerNode
            ),
            Options = peer:call(Peer, opendsc_backup, last_options, []),
            ?assertEqual(KeyFile, maps:get(key_file, Options)),
            ?assertEqual(
                lists:sort([
                    bootstrap_file,
                    config_state_dir,
                    external_files,
                    key_file,
                    mode,
                    output,
                    diameter_file,
                    release_root
                ]),
                lists:sort(maps:keys(Options))
            ),
            ?assertEqual(nomatch, binary:match(term_to_binary(Options), Secret)),
            WrongCookieHome = filename:join(Directory, "wrong-cookie-home"),
            ok = file:make_dir(WrongCookieHome),
            ok = file:write_file(filename:join(WrongCookieHome, ".erlang.cookie"), "incorrect"),
            ok = file:change_mode(filename:join(WrongCookieHome, ".erlang.cookie"), 8#400),
            {Status, _FailureText} = run_online_cli(
                CliPath,
                WrongCookieHome,
                ReleaseRoot,
                Bootstrap,
                Peers,
                State,
                KeyFile,
                filename:join(Directory, "must-not-exist.odsc"),
                PeerNode
            ),
            ?assertNotEqual(0, Status),
            ?assertMatch(
                {2, _},
                run_online_cli(
                    CliPath,
                    Home,
                    ReleaseRoot,
                    Bootstrap,
                    Peers,
                    State,
                    KeyFile,
                    filename:join(Directory, "non-loopback.odsc"),
                    "opendsc@example.com"
                )
            )
        after
            ok = peer:stop(Peer)
        end
    end).

managed_backup_selects_pseudonym_sources(_Config) ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Directory = maps:get(directory, Fixture),
        KeyFile = filename:join(Directory, "pseudonym.key"),
        MappingFile = filename:join(Directory, "pseudonym-mappings.dets"),
        ok = write_private(KeyFile, crypto:strong_rand_bytes(32)),
        ok = write_pseudonym_dets(MappingFile),
        Settings = #{
            pseudonym_key_file => KeyFile,
            pseudonym_store_file => MappingFile,
            pseudonym_active_key_id => <<"k1">>
        },
        {ok, Sources} = opendsc_backup:test_managed_pseudonym_sources(Settings),
        ?assertEqual(
            [
                <<"external/f14-pseudonym-key.bin">>,
                <<"external/f14-pseudonym-mappings.dets">>
            ],
            [maps:get(relative_path, Source) || Source <- Sources]
        ),
        ?assertEqual(
            {error, pseudonym_key_id_unavailable},
            opendsc_backup:test_managed_pseudonym_sources(
                maps:remove(pseudonym_active_key_id, Settings)
            )
        ),
        RetainedKeyFile = filename:join(Directory, "pseudonym-retained.key"),
        ok = write_private(RetainedKeyFile, crypto:strong_rand_bytes(32)),
        RingSettings = Settings#{
            pseudonym_active_key_id => <<"k2">>,
            pseudonym_key_files => #{
                <<"k1">> => RetainedKeyFile,
                <<"k2">> => KeyFile
            }
        },
        {ok, RingSources} = opendsc_backup:test_managed_pseudonym_sources(RingSettings),
        ?assertEqual(
            [
                <<"external/f14-pseudonym-key-k1.bin">>,
                <<"external/f14-pseudonym-key-k2.bin">>,
                <<"external/f14-pseudonym-mappings.dets">>
            ],
            lists:sort([maps:get(relative_path, Source) || Source <- RingSources])
        ),
        ?assertEqual(
            {error, invalid_pseudonym_key_reference},
            opendsc_backup:test_managed_pseudonym_sources(
                RingSettings#{pseudonym_key_files => #{<<"k2">> => KeyFile}}
            )
        ),
        ok = file:change_mode(KeyFile, 8#644),
        ?assertEqual(
            {error, {pseudonym_key_unavailable, unsafe_key_permissions}},
            opendsc_backup:test_managed_pseudonym_sources(Settings)
        )
    end).

pseudonym_backup_members_restore_atomically(_Config) ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Options = Fixture#{release_root => code:lib_dir(opendsc)},
        prepare_durable_snapshot(Options),
        Directory = maps:get(directory, Fixture),
        Bootstrap = filename:join(Directory, "sys.config"),
        BackupKey = filename:join(Directory, "backup.key"),
        Output = filename:join(Directory, "f14-backup.odsc"),
        PseudonymKey = filename:join(Directory, "pseudonym.key"),
        Mappings = filename:join(Directory, "pseudonym-mappings.dets"),
        ok = file:write_file(Bootstrap, <<"{opendsc,[]}.\n">>, [exclusive]),
        ok = write_private(BackupKey, crypto:strong_rand_bytes(32)),
        ok = write_private(PseudonymKey, crypto:strong_rand_bytes(32)),
        ok = write_pseudonym_dets(Mappings),
        External = [
            #{
                path => PseudonymKey,
                relative_path => <<"external/f14-pseudonym-key.bin">>
            },
            #{
                path => Mappings,
                relative_path => <<"external/f14-pseudonym-mappings.dets">>
            }
        ],
        BackupOptions = Options#{
            mode => offline,
            bootstrap_file => Bootstrap,
            key_file => BackupKey,
            output => Output,
            external_files => External
        },
        KeyBefore = read_file(PseudonymKey),
        MappingsBefore = read_file(Mappings),
        {ok, _} = opendsc_backup:create(BackupOptions),
        ok = file:write_file(PseudonymKey, <<"changed-key">>),
        ok = file:write_file(Mappings, <<"changed-mappings">>),
        {ok, _} = opendsc_backup:restore(BackupOptions#{input => Output}),
        ?assertEqual(KeyBefore, read_file(PseudonymKey)),
        ?assertEqual(MappingsBefore, read_file(Mappings)),

        IncompleteOutput = filename:join(Directory, "incomplete-f14-backup.odsc"),
        IncompleteOptions = BackupOptions#{
            output => IncompleteOutput,
            external_files => [
                #{
                    path => Mappings,
                    relative_path => <<"external/f14-pseudonym-mappings.dets">>
                }
            ]
        },
        {ok, _} = opendsc_backup:create(IncompleteOptions),
        ?assertEqual(
            {error, invalid_pseudonym_backup},
            opendsc_backup:restore(IncompleteOptions#{input => IncompleteOutput})
        ),
        ?assertEqual(MappingsBefore, read_file(Mappings)),

        CorruptMappings = filename:join(Directory, "corrupt-mappings.dets"),
        CorruptOutput = filename:join(Directory, "corrupt-f14-backup.odsc"),
        ok = write_private(CorruptMappings, <<"not-a-dets-table">>),
        CorruptOptions = BackupOptions#{
            output => CorruptOutput,
            external_files => [
                #{
                    path => PseudonymKey,
                    relative_path => <<"external/f14-pseudonym-key.bin">>
                },
                #{
                    path => CorruptMappings,
                    relative_path => <<"external/f14-pseudonym-mappings.dets">>
                }
            ]
        },
        {ok, _} = opendsc_backup:create(CorruptOptions),
        ?assertMatch(
            {error, {invalid_pseudonym_mapping_backup, _}},
            opendsc_backup:restore(CorruptOptions#{input => CorruptOutput})
        ),
        ?assertEqual(<<"not-a-dets-table">>, read_file(CorruptMappings)),

        WrongKeyOutput = filename:join(Directory, "wrong-key-f14-backup.odsc"),
        WrongKey = filename:join(Directory, "wrong-key.key"),
        ok = write_private(WrongKey, crypto:strong_rand_bytes(32)),
        WrongKeyOptions = BackupOptions#{
            output => WrongKeyOutput,
            external_files => [
                #{
                    path => WrongKey,
                    relative_path => <<"external/f14-pseudonym-key-k2.bin">>
                },
                #{
                    path => Mappings,
                    relative_path => <<"external/f14-pseudonym-mappings.dets">>
                }
            ]
        },
        {ok, _} = opendsc_backup:create(WrongKeyOptions),
        ?assertEqual(
            {error, invalid_pseudonym_key_reference},
            opendsc_backup:restore(WrongKeyOptions#{input => WrongKeyOutput})
        ),

        UnsafeKey = filename:join(Directory, "unsafe-pseudonym.key"),
        UnsafeOutput = filename:join(Directory, "unsafe-f14-backup.odsc"),
        ok = write_private(UnsafeKey, crypto:strong_rand_bytes(32)),
        ok = file:change_mode(UnsafeKey, 8#644),
        UnsafeOptions = BackupOptions#{
            output => UnsafeOutput,
            external_files => [
                #{
                    path => UnsafeKey,
                    relative_path => <<"external/f14-pseudonym-key.bin">>
                }
            ]
        },
        {ok, _} = opendsc_backup:create(UnsafeOptions),
        ?assertEqual(
            {error, invalid_pseudonym_key_backup},
            opendsc_backup:restore(UnsafeOptions#{input => UnsafeOutput})
        )
    end).

management_backup_queries_are_scoped(_Config) ->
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
        {ok, #{backup_id := BackupId}} = opendsc_backup:create(
            BaseOptions#{output => filename:join(Directory, "temporary.odsc")}
        ),
        BackupPath = filename:join(Directory, binary_to_list(BackupId) ++ ".odsc"),
        ok = file:rename(filename:join(Directory, "temporary.odsc"), BackupPath),
        with_backup_view_environment(Directory, KeyFile, fun() ->
            ?assertMatch(
                {ok, #{
                    items := [#{backup_id := BackupId, verified := true}],
                    next_cursor := undefined
                }},
                opendsc_backup:list(#{limit => 1})
            ),
            ?assertMatch(
                {ok, #{backup_id := BackupId, configuration_version := 1}},
                opendsc_backup:metadata(BackupId)
            ),
            ?assertEqual({error, invalid_backup_id}, opendsc_backup:metadata(<<"../outside">>)),
            ok = file:delete(BackupPath),
            ok = file:make_symlink(
                filename:join(maps:get(directory, Fixture), "outside.odsc"), BackupPath
            ),
            ?assertMatch({error, _}, opendsc_backup:metadata(BackupId))
        end)
    end).

prepare_durable_snapshot(Options) ->
    {ok, Store0} = opendsc_config_store:prepare(Options),
    {ok, Operational, _} = opendsc_config_schema:decode(
        #{<<"schema_version">> => 1, <<"peers">> => []}, #{}
    ),
    {ok, Document} = opendsc_config_store:document(1, Operational),
    {ok, Store1} = opendsc_config_store:publish(Store0, Document, [Document]),
    {ok, _Store2} = opendsc_config_store:promote(Store1, Document).

prepare_schema1_snapshot(Options) ->
    Inbound = #{
        <<"id">> => <<"in">>,
        <<"diameter_host">> => <<"in.example.net">>,
        <<"diameter_realm">> => <<"example.net">>,
        <<"direction">> => <<"inbound">>,
        <<"address">> => <<"127.0.0.1">>,
        <<"local_address">> => <<"127.0.0.1">>,
        <<"local_port">> => 3868
    },
    Outbound = Inbound#{
        <<"id">> => <<"out">>,
        <<"diameter_host">> => <<"out.example.net">>,
        <<"direction">> => <<"outbound">>,
        <<"port">> => 3869,
        <<"local_port">> => 0
    },
    Fixed = Outbound#{
        <<"id">> => <<"fixed">>,
        <<"diameter_host">> => <<"fixed.example.net">>,
        <<"local_port">> => 3870
    },
    {ok, Operational, _} = opendsc_config_schema:decode(
        #{<<"schema_version">> => 1, <<"peers">> => [Inbound, Outbound, Fixed]}, #{}
    ),
    {ok, One} = opendsc_config_store:document(1, Operational),
    {ok, Two} = opendsc_config_store:document(2, Operational),
    {ok, Store0} = opendsc_config_store:prepare(Options),
    {ok, Store1} = opendsc_config_store:publish(Store0, Two, [Two, One]),
    {ok, _Store2} = opendsc_config_store:promote(Store1, One).

schema2_document(Version) ->
    Content = #{
        <<"schema_version">> => 2,
        <<"version">> => Version,
        <<"peers">> => [],
        <<"routes">> => []
    },
    Digest = binary:encode_hex(
        crypto:hash(sha256, opendsc_config_store:canonical(Content)), lowercase
    ),
    Content#{<<"sha256">> => Digest}.

history_entry(#{<<"version">> := Version, <<"sha256">> := Digest}) ->
    #{<<"version">> => Version, <<"sha256">> => Digest}.

version_path(#{config_state_dir := State}, Version) ->
    filename:join([State, "versions", integer_to_list(Version) ++ ".json"]).

write_private(Path, Bytes) ->
    {ok, Handle} = file:open(Path, [write, raw, binary, exclusive]),
    try
        ok = file:change_mode(Path, 8#600),
        ok = file:write(Handle, Bytes)
    after
        ok = file:close(Handle)
    end.

write_pseudonym_dets(Path) ->
    {ok, Table} = dets:open_file(f14_backup_fixture, [{file, Path}, {type, set}]),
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

read_file(Path) ->
    {ok, Bytes} = file:read_file(Path),
    Bytes.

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

flip_byte(Binary, Offset) ->
    <<Before:Offset/binary, Byte, After/binary>> = Binary,
    <<Before/binary, (Byte bxor 1), After/binary>>.

repository_root() ->
    opendsc_config_test_support:repository_root().

build_root() ->
    case os:getenv("REBAR_BASE_DIR") of
        false -> filename:join(repository_root(), "_build");
        Base -> filename:absname(Base, repository_root())
    end.

run_online_cli(CliPath, Home, ReleaseRoot, Bootstrap, Peers, State, KeyFile, Output, Node) ->
    Args = [
        "create",
        "--mode",
        "online",
        "--node",
        Node,
        "--output",
        Output,
        "--key-file",
        KeyFile,
        "--release-root",
        ReleaseRoot,
        "--bootstrap-file",
        Bootstrap,
        "--diameter-file",
        Peers,
        "--config-state-dir",
        State
    ],
    Port = open_port({spawn_executable, CliPath}, [
        binary,
        exit_status,
        use_stdio,
        stderr_to_stdout,
        {args, Args},
        {env, [{"HOME", Home}]}
    ]),
    collect_port(Port, <<>>).

collect_port(Port, Output) ->
    receive
        {Port, {data, Data}} ->
            collect_port(Port, <<Output/binary, Data/binary>>);
        {Port, {exit_status, Status}} ->
            {Status, Output}
    after 30000 ->
        true = erlang:port_close(Port),
        {timeout, Output}
    end.

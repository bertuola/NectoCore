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

schema3_backup_preserves_original_configuration_bytes_test() ->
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
        ok = file:write_file(maps:get(peers_file, Fixture), PrimaryBytes),
        Versions = filename:join([maps:get(config_state_dir, Fixture), "versions", "1.json"]),
        Lkg = maps:get(last_known_good, Fixture),
        ok = write_private(Versions, VersionBytes),
        ok = write_private(Lkg, LkgBytes),
        {ok, _Snapshot} = opendsc_backup:offline_snapshot(Options),
        ?assertEqual(PrimaryBytes, read_private(maps:get(peers_file, Fixture))),
        ?assertEqual(VersionBytes, read_private(Versions)),
        ?assertEqual(LkgBytes, read_private(Lkg))
    end).

schema5_encrypted_restore_preserves_credential_authority_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Options = Fixture#{release_root => code:lib_dir(opendsc)},
        {ok, Operational, []} = opendsc_config:decode_operational(
            json:encode(opendsc_config_test_support:document([]))
        ),
        {ok, Users, #{token := Secret}} = opendsc_config_credentials:mutate(
            {create_token, <<"admin">>, administrator}, []
        ),
        Authority = Operational#{schema_version => 6, management_users => Users},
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
        ok = file:write_file(maps:get(peers_file, Fixture), <<"corrupt destination">>),
        ?assertMatch({ok, _}, opendsc_backup:restore(BackupOptions#{input => Output})),
        Restored = read_private(maps:get(peers_file, Fixture)),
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
        ok = file:write_file(maps:get(peers_file, Fixture), <<"changed primary">>),
        ok = file:write_file(
            filename:join([maps:get(config_state_dir, Fixture), "versions", "1.json"]),
            <<"changed history">>
        ),
        ok = file:write_file(maps:get(last_known_good, Fixture), <<"changed lkg">>),
        ?assertEqual(
            {ok, #{backup_id => BackupId}},
            opendsc_backup:restore(BackupOptions#{input => Output})
        ),
        ?assertEqual(maps:get(primary, Expected), read_private(maps:get(peers_file, Fixture))),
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
        Original = read_private(maps:get(peers_file, Fixture)),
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
        ?assertEqual(Original, read_private(maps:get(peers_file, Fixture)))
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
        ok = file:write_file(maps:get(peers_file, Fixture), <<"old primary">>),
        ok = file:write_file(
            filename:join([maps:get(config_state_dir, Fixture), "versions", "1.json"]),
            <<"old history">>
        ),
        ok = file:write_file(maps:get(last_known_good, Fixture), <<"old lkg">>),
        OriginalFiles = [
            Bootstrap,
            maps:get(peers_file, Fixture),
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
    {ok, Operational, []} = opendsc_config:decode_operational(
        json:encode(opendsc_config_test_support:document([]))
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

read_private(Path) ->
    {ok, Bytes} = file:read_file(Path),
    Bytes.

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

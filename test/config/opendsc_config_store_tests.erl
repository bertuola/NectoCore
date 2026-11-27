-module(opendsc_config_store_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("kernel/include/file.hrl").

canonical_bytes_and_digest_test() ->
    Object = #{<<"z">> => [#{<<"b">> => 2, <<"a">> => 1}], <<"a">> => true},
    ?assertEqual(
        <<"{\"a\":true,\"z\":[{\"a\":1,\"b\":2}]}">>,
        opendsc_config_store:canonical(Object)
    ),
    Document = document(1),
    Content = maps:without([<<"history">>, <<"sha256">>], Document),
    Expected = binary:encode_hex(
        crypto:hash(sha256, opendsc_config_store:canonical(Content)), lowercase
    ),
    ?assertEqual(Expected, maps:get(<<"sha256">>, Document)),
    ?assertEqual(ok, opendsc_config_store:verify(Document, stored)),
    WithManifest = Document#{<<"history">> => [entry(Document)]},
    ?assertEqual(ok, opendsc_config_store:verify(WithManifest, stored)),
    ?assertNot(maps:is_key(<<"history">>, Document)),
    ?assertMatch(
        {error, _},
        opendsc_config_store:verify(Document#{<<"version">> => 2}, stored)
    ).

canonical_normalized_addresses_test() ->
    Peer = outbound(),
    Documents = [
        document(1, [
            Peer#{<<"address">> => Address, <<"local_address">> => Address}
        ])
     || Address <- [<<"::1">>, <<"0:0:0:0:0:0:0:1">>]
    ],
    [Compressed, Expanded] = Documents,
    ?assertEqual(Compressed, Expanded).

schema5_seed_persists_as_schema1_snapshot_test() ->
    Seed = #{
        <<"schema_version">> => 5,
        <<"peers">> => [],
        <<"topology_hiding">> => #{
            <<"retention_days">> => 30,
            <<"partners">> => #{}
        }
    },
    Context = #{source => seed, primary_identity => <<"opendsc.example.net">>},
    {ok, Operational, #{source_schema := 5}} = opendsc_config_schema:decode(Seed, Context),
    {ok, Document} = opendsc_config_store:document(1, Operational),
    ?assertEqual(1, maps:get(<<"schema_version">>, Document)),
    ?assertEqual(ok, opendsc_config_store:verify(Document, stored)),
    ?assertMatch(
        {ok, #{schema_version := 1, topology_hiding := #{retention_days := 30}}, _},
        opendsc_config_schema:decode(
            opendsc_config_store:canonical(Document), Context#{source => stored}
        )
    ).

schema1_canonical_roundtrip_preserves_sections_test() ->
    Seed = schema1_seed(),
    Context = #{source => seed, primary_identity => <<"opendsc.example.net">>},
    {ok, Operational, #{source_schema := 1, migrated := false}} =
        opendsc_config_schema:decode(Seed, Context),
    {ok, Document} = opendsc_config_store:document(7, Operational),
    ?assertEqual(ok, opendsc_config_store:verify(Document, stored)),
    ?assertMatch(
        #{
            <<"schema_version">> := 1,
            <<"peers">> := [
                #{<<"local_port">> := 3868},
                #{<<"port">> := 3869, <<"local_port">> := 0}
            ],
            <<"routes">> := [_],
            <<"partners">> := [_],
            <<"roles">> := [_],
            <<"backends">> := [_],
            <<"management_users">> := [_]
        },
        Document
    ),
    ?assertMatch(
        {ok,
            #{
                schema_version := 1,
                peers := [_, _],
                routes := [_],
                partners := [_],
                roles := [_],
                backends := [_],
                management_users := [_]
            },
            #{source_schema := 1, migrated := false}},
        opendsc_config_schema:decode(
            opendsc_config_store:canonical(Document), Context#{source => stored}
        )
    ),
    Content = maps:without([<<"history">>, <<"sha256">>], Document),
    ?assertEqual(digest(Content), maps:get(<<"sha256">>, Document)).

schema1_history_lkg_and_immutable_version_test() ->
    Seed = schema1_seed(),
    Context = #{source => seed, primary_identity => <<"opendsc.example.net">>},
    {ok, Operational, _} = opendsc_config_schema:decode(Seed, Context),
    {ok, One} = opendsc_config_store:document(1, Operational),
    {ok, Two} = opendsc_config_store:document(2, Operational),
    fixture(fun(Fixture, Store0) ->
        {ok, Store1} = opendsc_config_store:publish(Store0, One, [One]),
        {ok, Store2} = opendsc_config_store:promote(Store1, One),
        {ok, Store3} = opendsc_config_store:publish(Store2, Two, [Two, One]),
        {ok, Primary, [Two, One]} = opendsc_config_store:load_primary(Store3),
        ?assertEqual([entry(Two), entry(One)], maps:get(<<"history">>, Primary)),
        ?assertEqual({ok, One}, opendsc_config_store:load_last_known_good(Store3)),
        ?assertEqual({ok, One}, opendsc_config_store:load_version(Store3, 1)),
        BeforePrimary = bytes(maps:get(diameter_file, Fixture)),
        BeforeVersion = bytes(version_path(Fixture, 1)),
        [First, Second] = maps:get(peers, Operational),
        Changed = Operational#{peers => [First#{local_port => 9999}, Second]},
        {ok, Conflict} = opendsc_config_store:document(1, Changed),
        ?assertMatch(
            {error, #{reason := version_content_conflict}, _},
            opendsc_config_store:publish(Store3, Two, [Two, Conflict])
        ),
        ?assertEqual(BeforePrimary, bytes(maps:get(diameter_file, Fixture))),
        ?assertEqual(BeforeVersion, bytes(version_path(Fixture, 1)))
    end).

schema1_canonical_addresses_and_ports_test() ->
    Seed = schema1_seed(),
    [Inbound, Outbound] = maps:get(<<"peers">>, Seed),
    Context = #{source => seed, primary_identity => <<"opendsc.example.net">>},
    Encode = fun(Address) ->
        Peers = [
            Peer#{<<"address">> => Address, <<"local_address">> => Address}
         || Peer <- [Inbound, Outbound]
        ],
        {ok, Operational, _} = opendsc_config_schema:decode(Seed#{<<"peers">> => Peers}, Context),
        {ok, Document} = opendsc_config_store:document(1, Operational),
        Document
    end,
    ?assertEqual(Encode(<<"::1">>), Encode(<<"0:0:0:0:0:0:0:1">>)).

schema1_bad_recovery_documents_are_not_modified_test() ->
    Seed = schema1_seed(),
    Context = #{source => seed, primary_identity => <<"opendsc.example.net">>},
    {ok, Operational, _} = opendsc_config_schema:decode(Seed, Context),
    {ok, Document} = opendsc_config_store:document(1, Operational),
    Content = maps:remove(<<"sha256">>, Document),
    [First | Rest] = maps:get(<<"peers">>, Content),
    OldPeer = (maps:without(
        [<<"diameter_host">>, <<"diameter_realm">>, <<"local_port">>], First
    ))#{
        <<"origin_host">> => <<"in.example.net">>,
        <<"origin_realm">> => <<"example.net">>,
        <<"listener_id">> => <<"old">>
    },
    OldContent = Content#{<<"peers">> => [OldPeer | Rest]},
    UnsupportedContent = Content#{<<"schema_version">> => 6},
    InvalidPortContent = Content#{<<"peers">> => [First#{<<"local_port">> => 0} | Rest]},
    InvalidIdentityContent = Content#{
        <<"peers">> => [First#{<<"local_identity">> => <<"invalid identity">>} | Rest]
    },
    Invalid = [
        Document#{<<"sha256">> => binary:copy(<<"0">>, 64)},
        OldContent#{<<"sha256">> => digest(OldContent)},
        UnsupportedContent#{<<"sha256">> => digest(UnsupportedContent)},
        InvalidPortContent#{<<"sha256">> => digest(InvalidPortContent)},
        InvalidIdentityContent#{<<"sha256">> => digest(InvalidIdentityContent)}
    ],
    fixture(fun(Fixture, _Store) ->
        Path = maps:get(last_known_good, Fixture),
        ok = write_private(Path, <<>>),
        lists:foreach(
            fun(Bad) ->
                BadBytes = opendsc_config_store:canonical(Bad),
                ok = file:write_file(Path, BadBytes),
                {ok, Store} = opendsc_config_store:prepare(options(Fixture)),
                ?assertMatch({error, _}, opendsc_config_store:load_last_known_good(Store)),
                ?assertEqual(BadBytes, bytes(Path))
            end,
            Invalid
        )
    end).

schema1_seed() ->
    Inbound = #{
        <<"id">> => <<"in">>,
        <<"diameter_host">> => <<"in.example.net">>,
        <<"diameter_realm">> => <<"example.net">>,
        <<"direction">> => <<"inbound">>,
        <<"address">> => <<"127.0.0.2">>,
        <<"local_address">> => <<"127.0.0.1">>,
        <<"local_port">> => 3868,
        <<"local_identity">> => <<"hss.example.net">>
    },
    Outbound = Inbound#{
        <<"id">> => <<"out">>,
        <<"diameter_host">> => <<"out.example.net">>,
        <<"direction">> => <<"outbound">>,
        <<"port">> => 3869,
        <<"local_port">> => 0
    },
    #{
        <<"schema_version">> => 1,
        <<"peers">> => [Inbound, Outbound],
        <<"routes">> => [#{<<"realm">> => <<"home.example.net">>, <<"peer_id">> => <<"in">>}],
        <<"backends">> => [
            #{
                <<"id">> => <<"hss">>,
                <<"module">> => <<"opendsc_app">>,
                <<"local_identity">> => <<"hss.example.net">>,
                <<"applications">> => [16777251]
            }
        ],
        <<"partners">> => [
            #{
                <<"id">> => <<"partner-a">>,
                <<"peer_ids">> => [<<"in">>],
                <<"inbound_origin_realms">> => [<<"partner.example">>],
                <<"outbound_destination_realms">> => [<<"home.example.net">>],
                <<"applications">> => [16777251],
                <<"commands">> => [316],
                <<"on_reject">> => #{<<"action">> => <<"answer">>, <<"result_code">> => 5003},
                <<"remove_avps">> => []
            }
        ],
        <<"roles">> => [
            #{
                <<"realm">> => <<"home.example.net">>,
                <<"application_id">> => 16777251,
                <<"role">> => <<"proxy">>
            }
        ],
        <<"management_users">> => [
            #{
                <<"user_id">> => <<"admin">>,
                <<"role">> => <<"administrator">>,
                <<"enabled">> => true,
                <<"tokens">> => [
                    #{
                        <<"token_id">> => <<"first">>,
                        <<"token_digest">> => binary:copy(<<"a">>, 64),
                        <<"created_at">> => 0
                    }
                ]
            }
        ]
    }.

seed_and_stored_metadata_are_distinct_test() ->
    Seed = #{<<"schema_version">> => 1, <<"peers">> => []},
    ?assertEqual(ok, opendsc_config_store:verify(Seed, seed)),
    ?assertMatch({error, _}, opendsc_config_store:verify(Seed, stored)),
    Document = document(1),
    lists:foreach(
        fun(Bad) ->
            ?assertMatch({error, _}, opendsc_config_store:verify(Bad, stored))
        end,
        [
            maps:remove(<<"sha256">>, Document),
            Document#{<<"sha256">> => <<"invalid">>},
            Document#{<<"version">> => 0},
            Document#{<<"schema_version">> => 2},
            Document#{<<"peers">> => [null]}
        ]
    ).

external_seed_load_does_not_modify_primary_test() ->
    fixture(fun(Fixture, Store) ->
        Primary = bytes(maps:get(diameter_file, Fixture)),
        {ok, Seed} = opendsc_config_store:load_seed(Store),
        ?assertEqual(ok, opendsc_config_store:verify(Seed, seed)),
        ?assertEqual(Primary, bytes(maps:get(diameter_file, Fixture)))
    end).

read_only_prepare_does_not_create_versions_directory_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Versions = filename:join(maps:get(config_state_dir, Fixture), "versions"),
        ?assertMatch(
            {error, _},
            opendsc_config_store:prepare_read_only(options(Fixture))
        ),
        ?assertEqual({error, enoent}, file:read_link_info(Versions))
    end).

read_only_prepare_leaves_existing_store_unchanged_test() ->
    fixture(fun(Fixture, _Store) ->
        Versions = filename:join(maps:get(config_state_dir, Fixture), "versions"),
        BeforePrimary = bytes(maps:get(diameter_file, Fixture)),
        {ok, BeforeEntries} = file:list_dir(Versions),
        {ok, BeforeInfo} = file:read_link_info(Versions),
        ?assertMatch(
            {ok, _},
            opendsc_config_store:prepare_read_only(options(Fixture))
        ),
        ?assertEqual(BeforePrimary, bytes(maps:get(diameter_file, Fixture))),
        ?assertEqual({ok, BeforeEntries}, file:list_dir(Versions)),
        {ok, AfterInfo} = file:read_link_info(Versions),
        ?assertEqual(BeforeInfo#file_info.mode, AfterInfo#file_info.mode),
        ?assertEqual(BeforeInfo#file_info.mtime, AfterInfo#file_info.mtime)
    end).

last_known_good_requires_supported_schema_and_original_digest_test() ->
    fixture(fun(Fixture, _Store) ->
        Path = maps:get(last_known_good, Fixture),
        Legacy = legacy_document(5, true),
        LegacyBytes = opendsc_config_store:canonical(Legacy),
        ok = write_private(Path, LegacyBytes),
        {ok, Store} = opendsc_config_store:prepare(options(Fixture)),
        ?assertEqual({ok, Legacy}, opendsc_config_store:load_last_known_good(Store)),
        ?assertEqual(LegacyBytes, bytes(Path)),
        ?assertEqual(ok, opendsc_config_store:verify(Legacy, stored)),
        UnversionedSchema = legacy_document(5, false),
        ok = file:write_file(Path, opendsc_config_store:canonical(UnversionedSchema)),
        {ok, UnversionedStore} = opendsc_config_store:prepare(options(Fixture)),
        ?assertMatch({error, _}, opendsc_config_store:load_last_known_good(UnversionedStore)),
        Bad = [
            Legacy#{<<"sha256">> => binary:copy(<<"0">>, 64)},
            Legacy#{<<"peers">> => [outbound()]},
            Legacy#{<<"history">> => [entry(Legacy)]},
            Legacy#{<<"schema_version">> => 3},
            maps:remove(<<"version">>, Legacy),
            maps:remove(<<"sha256">>, Legacy)
        ],
        lists:foreach(
            fun(Document) ->
                ok = file:write_file(Path, opendsc_config_store:canonical(Document)),
                {ok, ChangedStore} = opendsc_config_store:prepare(options(Fixture)),
                ?assertMatch({error, _}, opendsc_config_store:load_last_known_good(ChangedStore))
            end,
            Bad
        )
    end).

schema2_history_and_last_known_good_are_rejected_without_modification_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        {ok, _InitialStore} = opendsc_config_store:prepare(options(Fixture)),
        Current = schema2_document(2),
        Older = legacy_document(1, true),
        Manifest = [entry(Current), entry(Older)],
        Primary = Current#{<<"history">> => Manifest},
        PrimaryBytes = opendsc_config_store:canonical(Primary),
        CurrentBytes = opendsc_config_store:canonical(Current),
        OlderBytes = opendsc_config_store:canonical(Older),
        ok = file:write_file(maps:get(diameter_file, Fixture), PrimaryBytes),
        Versions = filename:join(maps:get(config_state_dir, Fixture), "versions"),
        ok = write_private(version_path(Fixture, 2), CurrentBytes),
        ok = write_private(version_path(Fixture, 1), OlderBytes),
        Lkg = schema2_document(2),
        LkgBytes = opendsc_config_store:canonical(Lkg),
        ok = write_private(maps:get(last_known_good, Fixture), LkgBytes),
        {ok, Store} = opendsc_config_store:prepare(options(Fixture)),
        ?assertMatch({error, _}, opendsc_config_store:load_primary(Store)),
        ?assertMatch({error, _}, opendsc_config_store:load_last_known_good(Store)),
        ?assertEqual(PrimaryBytes, bytes(maps:get(diameter_file, Fixture))),
        ?assertEqual(CurrentBytes, bytes(filename:join(Versions, "2.json"))),
        ?assertEqual(OlderBytes, bytes(filename:join(Versions, "1.json"))),
        ?assertEqual(LkgBytes, bytes(maps:get(last_known_good, Fixture)))
    end).

publication_and_independent_lkg_test() ->
    fixture(fun(Fixture, Store0) ->
        One = document(1),
        Two = document(2),
        {ok, Store1} = opendsc_config_store:publish(Store0, One, [One]),
        {ok, Store2} = opendsc_config_store:promote(Store1, One),
        Lkg = bytes(maps:get(last_known_good, Fixture)),
        {ok, Store3} = opendsc_config_store:publish(Store2, Two, [Two, One]),
        {ok, Primary, History} = opendsc_config_store:load_primary(Store3),
        ?assertEqual(2, maps:get(<<"version">>, Primary)),
        ?assertEqual([entry(Two), entry(One)], maps:get(<<"history">>, Primary)),
        ?assertEqual([Two, One], History),
        ?assertEqual(Lkg, bytes(maps:get(last_known_good, Fixture))),
        {ok, Store4} = opendsc_config_store:publish(Store3, Primary, History),
        ?assertEqual({ok, Primary, History}, opendsc_config_store:load_primary(Store4)),
        lists:foreach(
            fun(Path) ->
                {ok, Info} = file:read_link_info(Path),
                ?assertEqual(regular, Info#file_info.type),
                ?assertEqual(1, Info#file_info.links),
                ?assertEqual(8#600, Info#file_info.mode band 8#7777),
                {ok, Parent} = file:read_link_info(filename:dirname(Path)),
                ?assertEqual(Info#file_info.uid, Parent#file_info.uid),
                ?assertEqual(8#700, Parent#file_info.mode band 8#7777)
            end,
            [
                maps:get(diameter_file, Fixture),
                maps:get(last_known_good, Fixture),
                version_path(Fixture, 1),
                version_path(Fixture, 2)
            ]
        ),
        ?assertNot(maps:is_key(<<"history">>, json:decode(Lkg)))
    end).

immutable_version_conflict_test() ->
    fixture(fun(Fixture, Store0) ->
        One = document(1),
        Two = document(2),
        {ok, Store1} = opendsc_config_store:publish(Store0, One, [One]),
        Before = bytes(maps:get(diameter_file, Fixture)),
        Conflict = document(1, [outbound()]),
        ?assertNotEqual(maps:get(<<"sha256">>, One), maps:get(<<"sha256">>, Conflict)),
        ?assertMatch(
            {error, #{reason := version_content_conflict}, _},
            opendsc_config_store:publish(Store1, Two, [Two, Conflict])
        ),
        ?assertEqual(Before, bytes(maps:get(diameter_file, Fixture))),
        ?assertEqual(One, json:decode(bytes(version_path(Fixture, 1))))
    end).

inconsistent_publication_is_rejected_before_io_test_() ->
    [
        {atom_to_list(Variant), fun() ->
            fixture(fun(Fixture, Store0) ->
                One = document(1),
                Two = document(2),
                OtherTwo = document(2, [outbound()]),
                {ok, Store1} = opendsc_config_store:publish(Store0, One, [One]),
                {ok, Store2} = opendsc_config_store:promote(Store1, One),
                PrimaryBefore = bytes(maps:get(diameter_file, Fixture)),
                VersionBefore = bytes(version_path(Fixture, 1)),
                RecoveryBefore = bytes(maps:get(last_known_good, Fixture)),
                History =
                    case Variant of
                        conflicting_active ->
                            [OtherTwo, One];
                        active_with_manifest ->
                            [Two#{<<"history">> => [entry(Two)]}, One];
                        retained_with_manifest ->
                            [Two, One#{<<"history">> => [entry(One)]}];
                        non_document ->
                            [Two, invalid]
                    end,
                Tag = make_ref(),
                Parent = self(),
                Hook = fun(Point, Version) ->
                    Parent ! {Tag, {Point, Version}},
                    continue
                end,
                Result = opendsc_config_store:with_io_test_hook(
                    Hook, fun() -> opendsc_config_store:publish(Store2, Two, History) end
                ),
                ?assertMatch(
                    {error, #{reason := invalid_publication, publication_stage := history}, Store2},
                    Result
                ),
                ?assertEqual([], trace(Tag, [])),
                ?assertEqual(PrimaryBefore, bytes(maps:get(diameter_file, Fixture))),
                ?assertEqual(VersionBefore, bytes(version_path(Fixture, 1))),
                ?assertEqual(RecoveryBefore, bytes(maps:get(last_known_good, Fixture))),
                ?assertEqual({error, enoent}, file:read_file(version_path(Fixture, 2))),
                {ok, _, [One]} = opendsc_config_store:load_primary(Store2)
            end)
        end}
     || Variant <- [
            conflicting_active, active_with_manifest, retained_with_manifest, non_document
        ]
    ].

orphan_is_not_active_and_referenced_history_is_required_test() ->
    fixture(fun(Fixture, Store0) ->
        One = document(1),
        {ok, Store1} = opendsc_config_store:publish(Store0, One, [One]),
        write_private(version_path(Fixture, 99), opendsc_config_store:canonical(document(99))),
        {ok, Primary, [One]} = opendsc_config_store:load_primary(Store1),
        ?assertEqual(1, maps:get(<<"version">>, Primary)),
        ok = file:delete(version_path(Fixture, 1)),
        ?assertMatch({error, _}, opendsc_config_store:load_primary(Store1))
    end).

manifest_integrity_test_() ->
    [
        {atom_to_list(Attack), fun() ->
            fixture(fun(Fixture, Store0) ->
                One = document(1),
                Two = document(2),
                {ok, Store1} = opendsc_config_store:publish(Store0, Two, [Two, One]),
                {ok, Primary, [Two, One]} = opendsc_config_store:load_primary(Store1),
                Bad =
                    case Attack of
                        missing_active ->
                            Primary#{<<"history">> => [entry(One)]};
                        duplicate ->
                            Primary#{<<"history">> => [entry(Two), entry(Two), entry(One)]};
                        ascending ->
                            Primary#{<<"history">> => [entry(One), entry(Two)]};
                        wrong_digest ->
                            Wrong = (entry(One))#{<<"sha256">> => maps:get(<<"sha256">>, Two)},
                            Primary#{<<"history">> => [entry(Two), Wrong]};
                        corrupt_numbered ->
                            ok = file:write_file(version_path(Fixture, 1), <<"broken">>),
                            Primary;
                        aliased_version ->
                            ok = file:write_file(
                                version_path(Fixture, 1), opendsc_config_store:canonical(Two)
                            ),
                            Primary
                    end,
                ok = file:write_file(
                    maps:get(diameter_file, Fixture), opendsc_config_store:canonical(Bad)
                ),
                ?assertMatch({error, _}, opendsc_config_store:load_primary(Store1))
            end)
        end}
     || Attack <- [
            missing_active, duplicate, ascending, wrong_digest, corrupt_numbered, aliased_version
        ]
    ].

stored_artifact_aliases_test_() ->
    [
        {lists:flatten(io_lib:format("~p/~p", [Kind, Alias])), fun() ->
            fixture(fun(Fixture, Store0) ->
                One = document(1),
                {ok, Store1} = opendsc_config_store:publish(Store0, One, [One]),
                {ok, Store2} = opendsc_config_store:promote(Store1, One),
                {ok, One} = opendsc_config_store:load_last_known_good(Store2),
                Path =
                    case Kind of
                        version -> version_path(Fixture, 1);
                        lkg -> maps:get(last_known_good, Fixture)
                    end,
                Saved = Path ++ ".saved",
                case Alias of
                    symlink ->
                        ok = file:rename(Path, Saved),
                        ok = file:make_symlink(Saved, Path);
                    hardlink ->
                        ok = file:make_link(Path, Saved)
                end,
                case Kind of
                    version ->
                        ?assertMatch({error, _}, opendsc_config_store:load_primary(Store2));
                    lkg ->
                        ?assertMatch(
                            {error, _}, opendsc_config_store:load_last_known_good(Store2)
                        )
                end,
                ?assertEqual(One, json:decode(bytes(Saved)))
            end)
        end}
     || Kind <- [version, lkg], Alias <- [symlink, hardlink]
    ].

pruning_preserves_standalone_lkg_and_unmanaged_files_test() ->
    fixture(fun(Fixture, Store0) ->
        One = document(1),
        Two = document(2),
        Three = document(3),
        {ok, Store1} = opendsc_config_store:publish(Store0, One, [One]),
        {ok, Store2} = opendsc_config_store:promote(Store1, One),
        Recovery = bytes(maps:get(last_known_good, Fixture)),
        Unmanaged = filename:join(filename:dirname(version_path(Fixture, 1)), "operator-note"),
        write_private(Unmanaged, <<"owned synthetic note">>),
        {ok, Store3} = opendsc_config_store:publish(Store2, Two, [Two, One]),
        {ok, Store4} = opendsc_config_store:publish(Store3, Three, [Three, Two]),
        ?assertEqual({error, enoent}, file:read_file(version_path(Fixture, 1))),
        ?assertEqual(Two, json:decode(bytes(version_path(Fixture, 2)))),
        ?assertEqual(Three, json:decode(bytes(version_path(Fixture, 3)))),
        ?assertEqual(Recovery, bytes(maps:get(last_known_good, Fixture))),
        ?assertEqual(<<"owned synthetic note">>, bytes(Unmanaged)),
        {ok, Primary, [Three, Two]} = opendsc_config_store:load_primary(Store4),
        ?assertEqual([entry(Three), entry(Two)], maps:get(<<"history">>, Primary))
    end).

publication_and_cleanup_order_test() ->
    fixture(fun(_Fixture, Store0) ->
        One = document(1),
        Two = document(2),
        {ok, Store1} = opendsc_config_store:publish(Store0, One, [One]),
        Tag = make_ref(),
        Parent = self(),
        Hook = fun(Point, Version) ->
            Parent ! {Tag, {Point, Version}},
            continue
        end,
        {ok, Store2} = opendsc_config_store:with_io_test_hook(
            Hook, fun() -> opendsc_config_store:publish(Store1, Two, [Two]) end
        ),
        Trace = trace(Tag, []),
        Ordered = [
            {{version, temporary_open}, 2},
            {{version, temporary_permissions}, 2},
            {{version, write}, 2},
            {{version, sync}, 2},
            {{version, close}, 2},
            {{version, rename}, 2},
            {{version, directory_sync}, 2},
            {{version, directory_close}, 2},
            {{primary, temporary_open}, 2},
            {{primary, temporary_permissions}, 2},
            {{primary, write}, 2},
            {{primary, sync}, 2},
            {{primary, close}, 2},
            {{primary, rename}, 2},
            {{primary, directory_sync}, 2},
            {{primary, directory_close}, 2},
            {{cleanup, delete}, 1},
            {{cleanup, directory_sync}, 1}
        ],
        Positions = [position(Point, Trace) || Point <- Ordered],
        ?assertEqual(lists:sort(Positions), Positions),
        {ok, Store3} = opendsc_config_store:with_io_test_hook(
            Hook, fun() -> opendsc_config_store:promote(Store2, One) end
        ),
        RecoveryTrace = trace(Tag, []),
        RecoveryPositions = [
            position({{lkg, Operation}, 1}, RecoveryTrace)
         || Operation <- [
                temporary_open,
                temporary_permissions,
                write,
                sync,
                close,
                rename,
                directory_sync,
                directory_close
            ]
        ],
        ?assertEqual(lists:sort(RecoveryPositions), RecoveryPositions),
        {ok, Active, [Two]} = opendsc_config_store:load_primary(Store3),
        ?assertEqual(2, maps:get(<<"version">>, Active)),
        ?assertEqual({ok, One}, opendsc_config_store:load_last_known_good(Store3))
    end).

io_failures_test_() ->
    [
        {lists:flatten(io_lib:format("~p/~p failure", [Kind, Operation])), fun() ->
            io_failure(Kind, Operation)
        end}
     || Kind <- [version, primary, lkg],
        Operation <- [
            temporary_open,
            temporary_permissions,
            write,
            sync,
            close,
            rename,
            directory_open,
            directory_sync,
            directory_close
        ]
    ].

io_failure(Kind, Operation) ->
    fixture(fun(Fixture, Store0) ->
        One = document(1),
        Two = document(2),
        {ok, Store1} = opendsc_config_store:publish(Store0, One, [One]),
        {ok, Store2} = opendsc_config_store:promote(Store1, One),
        Primary = bytes(maps:get(diameter_file, Fixture)),
        Recovery = bytes(maps:get(last_known_good, Fixture)),
        Run = fun() ->
            case Kind of
                lkg -> opendsc_config_store:promote(Store2, Two);
                _ -> opendsc_config_store:publish(Store2, Two, [Two, One])
            end
        end,
        {error, #{reason := eio} = Reason, Store3} = fail({Kind, Operation}, Run),
        AfterRename = lists:member(Operation, [directory_sync, directory_close]),
        case {Kind, AfterRename, Operation} of
            {primary, _, directory_open} ->
                {ok, Complete, _} = opendsc_config_store:load_primary(Store3),
                ?assert(lists:member(maps:get(<<"version">>, Complete), [1, 2]));
            {primary, true, _} ->
                ?assertEqual(
                    2, maps:get(<<"version">>, json:decode(bytes(maps:get(diameter_file, Fixture))))
                );
            _ ->
                ?assertEqual(Primary, bytes(maps:get(diameter_file, Fixture)))
        end,
        case {Kind, AfterRename, Operation} of
            {lkg, _, directory_open} ->
                {ok, CompleteRecovery} = opendsc_config_store:load_last_known_good(Store3),
                ?assert(lists:member(CompleteRecovery, [One, Two]));
            {lkg, true, _} ->
                ?assertEqual(
                    2,
                    maps:get(<<"version">>, json:decode(bytes(maps:get(last_known_good, Fixture))))
                );
            _ ->
                ?assertEqual(Recovery, bytes(maps:get(last_known_good, Fixture)))
        end,
        case Operation of
            directory_sync ->
                ?assertMatch(#{durability := unknown}, Reason);
            _ ->
                ok
        end,
        ?assertEqual(One, json:decode(bytes(version_path(Fixture, 1)))),
        ?assertEqual([], unexpected_artifacts(Fixture)),
        case Kind of
            lkg ->
                {ok, _} = opendsc_config_store:promote(Store3, Two);
            _ ->
                {ok, _} = opendsc_config_store:publish(Store3, Two, [Two, One])
        end
    end).

read_failures_are_explicit_test_() ->
    [
        {atom_to_list(Kind), fun() ->
            fixture(fun(Fixture, Store0) ->
                One = document(1),
                {ok, Store1} = opendsc_config_store:publish(Store0, One, [One]),
                {ok, Store2} = opendsc_config_store:promote(Store1, One),
                Before = bytes(maps:get(diameter_file, Fixture)),
                ?assertMatch(
                    {error, #{reason := eio}},
                    fail({Kind, read}, fun() ->
                        case Kind of
                            lkg -> opendsc_config_store:load_last_known_good(Store2);
                            _ -> opendsc_config_store:load_primary(Store2)
                        end
                    end)
                ),
                ?assertEqual(Before, bytes(maps:get(diameter_file, Fixture)))
            end)
        end}
     || Kind <- [version, primary, lkg]
    ].

existing_version_after_failed_sync_still_requires_durability_test() ->
    fixture(fun(Fixture, Store0) ->
        One = document(1),
        Two = document(2),
        {ok, Store1} = opendsc_config_store:publish(Store0, One, [One]),
        Before = bytes(maps:get(diameter_file, Fixture)),
        {error, _, Store2} = fail({version, directory_sync}, 2, fun() ->
            opendsc_config_store:publish(Store1, Two, [Two, One])
        end),
        ?assertEqual(Two, json:decode(bytes(version_path(Fixture, 2)))),
        {error, _, Store3} = fail({version, directory_sync}, 2, fun() ->
            opendsc_config_store:publish(Store2, Two, [Two, One])
        end),
        ?assertEqual(Before, bytes(maps:get(diameter_file, Fixture))),
        {ok, _} = opendsc_config_store:publish(Store3, Two, [Two, One])
    end).

cleanup_failure_is_pending_without_destroying_manifest_test_() ->
    [
        {atom_to_list(Operation), fun() ->
            fixture(fun(Fixture, Store0) ->
                One = document(1),
                Two = document(2),
                {ok, Store1} = opendsc_config_store:publish(Store0, One, [One]),
                {ok, Store2} = opendsc_config_store:promote(Store1, One),
                Recovery = bytes(maps:get(last_known_good, Fixture)),
                {error, #{reason := eio}, Store3} = fail({cleanup, Operation}, fun() ->
                    opendsc_config_store:publish(Store2, Two, [Two])
                end),
                {ok, Primary, [Two]} = opendsc_config_store:load_primary(Store3),
                ?assertEqual([entry(Two)], maps:get(<<"history">>, Primary)),
                ?assertEqual(Recovery, bytes(maps:get(last_known_good, Fixture))),
                {ok, _} = opendsc_config_store:publish(Store3, Two, [Two]),
                ?assertEqual({error, enoent}, file:read_file(version_path(Fixture, 1)))
            end)
        end}
     || Operation <- [delete, directory_open, directory_sync, directory_close]
    ].

protected_paths_test_() ->
    [
        {atom_to_list(Attack), fun() ->
            opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
                Options = attack(Attack, Fixture),
                ?assertMatch({error, _}, opendsc_config_store:prepare(Options))
            end)
        end}
     || Attack <- [
            primary_mode,
            state_mode,
            primary_symlink,
            state_symlink,
            primary_hardlink,
            path_escape,
            inside_release
        ]
    ].

prepare_names_the_unprotected_setting_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Options = Fixture#{release_root => code:lib_dir(opendsc)},
        Root = maps:get(directory, Fixture),
        try
            Shared = filename:join(Root, "shared"),
            ok = file:make_dir(Shared),
            ok = file:change_mode(Shared, 8#777),
            ?assertMatch(
                {error, #{setting := diameter_file, reason := _}},
                opendsc_config_store:prepare(Options#{
                    diameter_file => filename:join(Shared, "current.json")
                })
            ),
            SharedState = filename:join(Shared, "state"),
            ok = file:make_dir(SharedState),
            ok = file:change_mode(SharedState, 8#700),
            ?assertMatch(
                {error, #{setting := config_state_dir, reason := _}},
                opendsc_config_store:prepare(Options#{config_state_dir => SharedState})
            )
        after
            ok = file:change_mode(Root, 8#700)
        end
    end).

target_replacement_is_not_overwritten_test() ->
    fixture(fun(Fixture, Store0) ->
        Primary = maps:get(diameter_file, Fixture),
        Saved = Primary ++ ".saved",
        Marker = <<"synthetic external replacement">>,
        Hook = fun
            ({primary, check_identity}, _) ->
                ok = file:rename(Primary, Saved),
                write_private(Primary, Marker),
                continue;
            (_, _) ->
                continue
        end,
        One = document(1),
        ?assertMatch(
            {error, _, _},
            opendsc_config_store:with_io_test_hook(
                Hook, fun() -> opendsc_config_store:publish(Store0, One, [One]) end
            )
        ),
        ?assertEqual(Marker, bytes(Primary)),
        ?assertEqual(
            #{<<"schema_version">> => 1, <<"peers">> => []}, json:decode(bytes(Saved))
        )
    end).

changed_owner_is_rejected_without_chown_test() ->
    fixture(fun(Fixture, Store0) ->
        Primary = maps:get(diameter_file, Fixture),
        Before = bytes(Primary),
        {ok, Info} = file:read_link_info(Primary),
        Hook = fun
            ({primary, target_info}, _) ->
                {return, {ok, Info#file_info{uid = Info#file_info.uid + 1}}};
            (_, _) ->
                continue
        end,
        One = document(1),
        ?assertMatch(
            {error, _, _},
            opendsc_config_store:with_io_test_hook(
                Hook, fun() -> opendsc_config_store:publish(Store0, One, [One]) end
            )
        ),
        ?assertEqual(Before, bytes(Primary))
    end).

replaced_parent_is_not_followed_test() ->
    fixture(fun(Fixture, Store0) ->
        Versions = filename:dirname(version_path(Fixture, 1)),
        Before = bytes(maps:get(diameter_file, Fixture)),
        ok = file:rename(Versions, Versions ++ ".saved"),
        ok = file:make_dir(Versions),
        ok = file:change_mode(Versions, 8#700),
        One = document(1),
        ?assertMatch(
            {error, _, _},
            opendsc_config_store:publish(Store0, One, [One])
        ),
        ?assertEqual(Before, bytes(maps:get(diameter_file, Fixture))),
        ?assertEqual({ok, []}, file:list_dir(Versions))
    end).

audit_sequence_reservation_survives_reopen_test() ->
    fixture(fun(#{config_state_dir := Directory}, _) ->
        Release = code:lib_dir(opendsc),
        ?assertMatch(
            {error, _}, opendsc_config_store:open_audit_sequence(Directory, Release, 0)
        ),
        ok = opendsc_config_store:provision_audit_sequence(Directory, Release),
        ?assertMatch({error, _}, opendsc_config_store:provision_audit_sequence(Directory, Release)),
        {ok, 0, First} = opendsc_config_store:open_audit_sequence(Directory, Release, 0),
        {ok, Second} = opendsc_config_store:reserve_audit_sequence(First, 1),
        ?assertMatch({error, _}, opendsc_config_store:reserve_audit_sequence(Second, 1)),
        {ok, 1, Reopened} = opendsc_config_store:open_audit_sequence(Directory, Release, 0),
        {ok, _} = opendsc_config_store:reserve_audit_sequence(Reopened, 2),
        ?assertMatch({ok, 2, _}, opendsc_config_store:open_audit_sequence(Directory, Release, 1)),
        ?assertMatch({error, _}, opendsc_config_store:open_audit_sequence(Directory, Release, 3))
    end).

audit_sequence_corruption_is_not_reinitialized_test() ->
    fixture(fun(#{config_state_dir := Directory}, _) ->
        Path = filename:join(Directory, "audit-sequence.json"),
        ok = write_private(Path, <<"corrupt">>),
        Release = code:lib_dir(opendsc),
        ?assertMatch({error, _}, opendsc_config_store:open_audit_sequence(Directory, Release, 0)),
        ?assertMatch({error, _}, opendsc_config_store:provision_audit_sequence(Directory, Release)),
        ?assertEqual(<<"corrupt">>, bytes(Path))
    end).

audit_sequence_oversized_state_is_rejected_test() ->
    fixture(fun(#{config_state_dir := Directory}, _) ->
        Path = filename:join(Directory, "audit-sequence.json"),
        ok = write_private(Path, binary:copy(<<"0">>, 1025)),
        ?assertMatch(
            {error, #{reason := invalid_audit_sequence}},
            opendsc_config_store:open_audit_sequence(Directory, code:lib_dir(opendsc), 0)
        )
    end).

audit_sequence_failed_sync_never_confirms_reservation_test() ->
    fixture(fun(#{config_state_dir := Directory}, _) ->
        Release = code:lib_dir(opendsc),
        ok = opendsc_config_store:provision_audit_sequence(Directory, Release),
        {ok, 0, Store} = opendsc_config_store:open_audit_sequence(Directory, Release, 0),
        ?assertMatch(
            {error, _},
            fail({audit_sequence, sync}, 1, fun() ->
                opendsc_config_store:reserve_audit_sequence(Store, 1)
            end)
        ),
        ?assertMatch({ok, 0, _}, opendsc_config_store:open_audit_sequence(Directory, Release, 0))
    end).

audit_sequence_directory_sync_failure_requires_reopen_test() ->
    fixture(fun(#{config_state_dir := Directory}, _) ->
        Release = code:lib_dir(opendsc),
        ok = opendsc_config_store:provision_audit_sequence(Directory, Release),
        {ok, 0, Store} = opendsc_config_store:open_audit_sequence(Directory, Release, 0),
        ?assertMatch(
            {error, #{durability := unknown}},
            fail({audit_sequence, directory_sync}, 1, fun() ->
                opendsc_config_store:reserve_audit_sequence(Store, 1)
            end)
        ),
        ?assertMatch({error, _}, opendsc_config_store:reserve_audit_sequence(Store, 1)),
        ?assertMatch({ok, 1, _}, opendsc_config_store:open_audit_sequence(Directory, Release, 0))
    end).

doic_sequence_provision_requires_valid_explicit_evidence_test() ->
    fixture(fun(#{config_state_dir := Directory}, _) ->
        Release = code:lib_dir(opendsc),
        Identity = <<"dra.example.net">>,
        Owner = binary:copy(<<"0">>, 64),
        Evidence = #{generation => 1, owner => Owner, marks => []},
        Path = filename:join(Directory, "doic-sequence.etf"),
        ?assertEqual(
            {error, #{reason => invalid_doic_sequence}},
            opendsc_config_store:provision_doic_sequence(
                Directory, Release, Identity, fresh, Evidence#{owner => <<"not-a-fingerprint">>}
            )
        ),
        ?assertEqual({error, enoent}, file:read_file_info(Path)),
        Marks = [#{application_id => 1, report_type => peer, sequence => 0}],
        ?assertEqual(
            {error, #{reason => invalid_doic_sequence}},
            opendsc_config_store:provision_doic_sequence(
                Directory, Release, Identity, fresh, Evidence#{marks => Marks}
            )
        ),
        {ok, Ledger, _} = opendsc_config_store:provision_doic_sequence(
            Directory, Release, Identity, fresh, Evidence
        ),
        ?assertMatch(#{identity := Identity, generation := 1, owner := Owner, marks := []}, Ledger),
        ?assertMatch(
            {ok, Ledger, _}, opendsc_config_store:open_doic_sequence(Directory, Release)
        ),
        Before = bytes(Path),
        ?assertEqual(
            {error, #{reason => doic_sequence_exists}},
            opendsc_config_store:provision_doic_sequence(
                Directory, Release, Identity, recover, Evidence#{generation => 2, marks => Marks}
            )
        ),
        ?assertEqual(Before, bytes(Path))
    end).

doic_sequence_recovery_provisions_complete_vector_without_replacing_races_test() ->
    fixture(fun(#{config_state_dir := Directory}, _) ->
        Release = code:lib_dir(opendsc),
        Identity = <<"dra.example.net">>,
        Marks = [#{application_id => 1, report_type => peer, sequence => 7}],
        Evidence = #{generation => 8, owner => binary:copy(<<"0">>, 64), marks => Marks},
        Path = filename:join(Directory, "doic-sequence.etf"),
        Hook = fun
            ({doic_sequence, link}, 8) ->
                ok = write_private(Path, <<"concurrent-state">>),
                continue;
            (_, _) ->
                continue
        end,
        ?assertMatch(
            {error, _},
            opendsc_config_store:with_io_test_hook(Hook, fun() ->
                opendsc_config_store:provision_doic_sequence(
                    Directory, Release, Identity, recover, Evidence
                )
            end)
        ),
        ?assertEqual(<<"concurrent-state">>, bytes(Path)),
        ok = file:delete(Path),
        ?assertMatch(
            {ok, #{generation := 8, marks := Marks}, _},
            opendsc_config_store:provision_doic_sequence(
                Directory, Release, Identity, recover, Evidence
            )
        ),
        ?assertMatch(
            {ok, #{generation := 8, marks := Marks}, _},
            opendsc_config_store:open_doic_sequence(Directory, Release)
        )
    end).

doic_sequence_provision_sync_failures_do_not_report_success_test() ->
    fixture(fun(#{config_state_dir := Directory}, _) ->
        Release = code:lib_dir(opendsc),
        Identity = <<"dra.example.net">>,
        Evidence = #{generation => 1, owner => binary:copy(<<"0">>, 64), marks => []},
        Path = filename:join(Directory, "doic-sequence.etf"),
        ?assertMatch(
            {error, _},
            fail({doic_sequence, sync}, 1, fun() ->
                opendsc_config_store:provision_doic_sequence(
                    Directory, Release, Identity, fresh, Evidence
                )
            end)
        ),
        ?assertEqual({error, enoent}, file:read_file_info(Path)),
        ?assertMatch(
            {error, #{durability := unknown}},
            fail({doic_sequence, directory_sync}, 1, fun() ->
                opendsc_config_store:provision_doic_sequence(
                    Directory, Release, Identity, recover, Evidence
                )
            end)
        ),
        ?assertMatch(
            {ok, #{generation := 1, marks := []}, _},
            opendsc_config_store:open_doic_sequence(Directory, Release)
        )
    end).

doic_sequence_provision_link_cleanup_failure_is_uncertain_test() ->
    fixture(fun(#{config_state_dir := Directory}, _) ->
        Release = code:lib_dir(opendsc),
        Identity = <<"dra.example.net">>,
        Evidence = #{generation => 1, owner => binary:copy(<<"0">>, 64), marks => []},
        Path = filename:join(Directory, "doic-sequence.etf"),
        ?assertMatch(
            {error, #{durability := unknown}},
            fail({doic_sequence, temporary_unlink}, 1, fun() ->
                opendsc_config_store:provision_doic_sequence(
                    Directory, Release, Identity, fresh, Evidence
                )
            end)
        ),
        ?assertMatch({error, _}, opendsc_config_store:open_doic_sequence(Directory, Release)),
        ?assertMatch({ok, #file_info{links = 2}}, file:read_link_info(Path)),
        ?assertMatch(
            {error, _},
            opendsc_config_store:provision_doic_sequence(
                Directory, Release, Identity, recover, Evidence
            )
        ),
        ?assertMatch(
            {error, _},
            opendsc_config_store:reconcile_doic_provisioning(
                Directory, Release, Identity, Evidence#{generation => 2}
            )
        ),
        ?assertMatch({ok, #file_info{links = 2}}, file:read_link_info(Path)),
        ?assertMatch(
            {ok, #{generation := 1, marks := []}, _},
            opendsc_config_store:reconcile_doic_provisioning(
                Directory, Release, Identity, Evidence
            )
        ),
        ?assertMatch({ok, #file_info{links = 1}}, file:read_link_info(Path))
    end).

doic_sequence_provision_rejects_file_changed_during_install_test() ->
    fixture(fun(#{config_state_dir := Directory}, _) ->
        Release = code:lib_dir(opendsc),
        Identity = <<"dra.example.net">>,
        Evidence = #{generation => 1, owner => binary:copy(<<"0">>, 64), marks => []},
        Path = filename:join(Directory, "doic-sequence.etf"),
        Hook = fun
            ({doic_sequence, temporary_unlink}, 1) ->
                {ok, Bytes} = file:read_file(Path),
                ok = file:write_file(Path, binary:copy(<<"x">>, byte_size(Bytes))),
                continue;
            (_, _) ->
                continue
        end,
        ?assertMatch(
            {error, _},
            opendsc_config_store:with_io_test_hook(Hook, fun() ->
                opendsc_config_store:provision_doic_sequence(
                    Directory, Release, Identity, fresh, Evidence
                )
            end)
        ),
        ?assertEqual(
            {error, #{reason => invalid_doic_sequence}},
            opendsc_config_store:open_doic_sequence(Directory, Release)
        )
    end).

doic_sequence_reconcile_rejects_unrelated_hardlink_test() ->
    fixture(fun(#{config_state_dir := Directory}, _) ->
        Release = code:lib_dir(opendsc),
        Identity = <<"dra.example.net">>,
        Evidence = #{generation => 1, owner => binary:copy(<<"0">>, 64), marks => []},
        {ok, Bytes} = opendsc_doic_sequence_store:encode_ledger(#{
            format_version => 1,
            identity => Identity,
            generation => 1,
            owner => maps:get(owner, Evidence),
            marks => []
        }),
        Other = filename:join(Directory, "unrelated.etf"),
        Path = filename:join(Directory, "doic-sequence.etf"),
        ok = write_private(Other, Bytes),
        ok = file:make_link(Other, Path),
        ?assertEqual(
            {error, #{reason => invalid_doic_provisioning_link}},
            opendsc_config_store:reconcile_doic_provisioning(
                Directory, Release, Identity, Evidence
            )
        ),
        ?assertMatch({ok, #file_info{links = 2}}, file:read_link_info(Path)),
        ?assertEqual(Bytes, bytes(Other))
    end).

doic_sequence_reconcile_detects_change_during_unlink_test() ->
    fixture(fun(#{config_state_dir := Directory}, _) ->
        Release = code:lib_dir(opendsc),
        Identity = <<"dra.example.net">>,
        Evidence = #{generation => 1, owner => binary:copy(<<"0">>, 64), marks => []},
        Path = filename:join(Directory, "doic-sequence.etf"),
        ?assertMatch(
            {error, #{durability := unknown}},
            fail({doic_sequence, temporary_unlink}, 1, fun() ->
                opendsc_config_store:provision_doic_sequence(
                    Directory, Release, Identity, fresh, Evidence
                )
            end)
        ),
        Hook = fun
            ({doic_sequence, temporary_unlink}, 1) ->
                {ok, Bytes} = file:read_file(Path),
                ok = file:write_file(Path, binary:copy(<<"x">>, byte_size(Bytes))),
                continue;
            (_, _) ->
                continue
        end,
        ?assertMatch(
            {error, #{durability := unknown}},
            opendsc_config_store:with_io_test_hook(Hook, fun() ->
                opendsc_config_store:reconcile_doic_provisioning(
                    Directory, Release, Identity, Evidence
                )
            end)
        )
    end).

doic_sequence_reservation_survives_reopen_test() ->
    fixture(fun(#{config_state_dir := Directory}, _) ->
        Release = code:lib_dir(opendsc),
        Path = filename:join(Directory, "doic-sequence.etf"),
        ?assertEqual(
            {error, #{reason => doic_sequence_missing}},
            opendsc_config_store:open_doic_sequence(Directory, Release)
        ),
        Ledger = doic_ledger(),
        {ok, Bytes} = opendsc_doic_sequence_store:encode_ledger(Ledger),
        ok = write_private(Path, Bytes),
        {ok, Ledger, Store} = opendsc_config_store:open_doic_sequence(Directory, Release),
        Marks = [#{application_id => 1, report_type => peer, sequence => 0}],
        Evidence = #{generation => 2, owner => binary:copy(<<"0">>, 64), marks => Marks},
        {ok, Updated} = opendsc_config_store:reserve_doic_sequence(Store, 1, 0, Evidence),
        ?assertMatch(
            {error, _}, opendsc_config_store:reserve_doic_sequence(Store, 1, 0, Evidence)
        ),
        ?assertMatch(
            {ok, #{generation := 2, marks := Marks}, _},
            opendsc_config_store:open_doic_sequence(Directory, Release)
        ),
        ?assertMatch(
            {error, #{reason := reservation_mismatch}},
            opendsc_config_store:reserve_doic_sequence(Updated, 1, 1, Evidence)
        )
    end).

doic_sequence_write_failures_require_reopen_test() ->
    fixture(fun(#{config_state_dir := Directory}, _) ->
        Release = code:lib_dir(opendsc),
        Path = filename:join(Directory, "doic-sequence.etf"),
        Ledger = doic_ledger(),
        {ok, Bytes} = opendsc_doic_sequence_store:encode_ledger(Ledger),
        ok = write_private(Path, Bytes),
        {ok, Ledger, Store} = opendsc_config_store:open_doic_sequence(Directory, Release),
        Marks = [#{application_id => 1, report_type => peer, sequence => 0}],
        Evidence = #{generation => 2, owner => binary:copy(<<"0">>, 64), marks => Marks},
        ?assertMatch(
            {error, _},
            fail({doic_sequence, sync}, 2, fun() ->
                opendsc_config_store:reserve_doic_sequence(Store, 1, 0, Evidence)
            end)
        ),
        ?assertMatch({ok, Ledger, _}, opendsc_config_store:open_doic_sequence(Directory, Release)),
        ?assertMatch(
            {error, #{durability := unknown}},
            fail({doic_sequence, directory_sync}, 2, fun() ->
                opendsc_config_store:reserve_doic_sequence(Store, 1, 0, Evidence)
            end)
        ),
        ?assertMatch(
            {error, _}, opendsc_config_store:reserve_doic_sequence(Store, 1, 0, Evidence)
        ),
        ?assertMatch(
            {ok, #{generation := 2, marks := Marks}, _},
            opendsc_config_store:open_doic_sequence(Directory, Release)
        )
    end).

doic_sequence_reservation_detects_changed_file_before_success_test() ->
    fixture(fun(#{config_state_dir := Directory}, _) ->
        Release = code:lib_dir(opendsc),
        Path = filename:join(Directory, "doic-sequence.etf"),
        Ledger = doic_ledger(),
        {ok, Bytes} = opendsc_doic_sequence_store:encode_ledger(Ledger),
        ok = write_private(Path, Bytes),
        {ok, Ledger, Store} = opendsc_config_store:open_doic_sequence(Directory, Release),
        Evidence = #{
            generation => 2,
            owner => binary:copy(<<"0">>, 64),
            marks => [#{application_id => 1, report_type => peer, sequence => 0}]
        },
        Hook = fun
            ({doic_sequence, directory_sync}, 2) ->
                {ok, Published} = file:read_file(Path),
                ok = file:write_file(Path, binary:copy(<<"x">>, byte_size(Published))),
                continue;
            (_, _) ->
                continue
        end,
        ?assertMatch(
            {error, #{durability := unknown}},
            opendsc_config_store:with_io_test_hook(Hook, fun() ->
                opendsc_config_store:reserve_doic_sequence(Store, 1, 0, Evidence)
            end)
        )
    end).

doic_sequence_recovery_publishes_only_nonregressing_same_owner_test() ->
    fixture(fun(#{config_state_dir := Directory}, _) ->
        Release = code:lib_dir(opendsc),
        Path = filename:join(Directory, "doic-sequence.etf"),
        Ledger = doic_ledger(),
        {ok, Bytes} = opendsc_doic_sequence_store:encode_ledger(Ledger),
        ok = write_private(Path, Bytes),
        {ok, Ledger, Store} = opendsc_config_store:open_doic_sequence(Directory, Release),
        Marks = [#{application_id => 1, report_type => peer, sequence => 1}],
        Evidence = #{generation => 3, owner => binary:copy(<<"0">>, 64), marks => Marks},
        ?assertEqual(
            {error, #{reason => owner_changed}},
            opendsc_config_store:recover_doic_sequence(
                Store, Evidence#{owner => binary:copy(<<"1">>, 64)}
            )
        ),
        ?assertEqual(
            {error, #{reason => conflict}},
            opendsc_config_store:recover_doic_sequence(Store, Evidence#{generation => 2})
        ),
        ?assertEqual(
            {error, #{reason => ledger_already_current}},
            opendsc_config_store:recover_doic_sequence(
                Store, #{generation => 1, owner => binary:copy(<<"0">>, 64), marks => []}
            )
        ),
        ManyMarks = [
            #{application_id => App, report_type => peer, sequence => 0}
         || App <- lists:seq(1, 2000)
        ],
        ?assertEqual(
            {error, #{reason => ledger_too_large}},
            opendsc_config_store:recover_doic_sequence(
                Store, Evidence#{generation => 2001, marks => ManyMarks}
            )
        ),
        ?assertEqual(Bytes, bytes(Path)),
        {ok, _} = opendsc_config_store:recover_doic_sequence(Store, Evidence),
        ?assertMatch(
            {ok, #{generation := 3, marks := Marks}, _},
            opendsc_config_store:open_doic_sequence(Directory, Release)
        ),
        ?assertMatch(
            {error, #{reason := target_changed}},
            opendsc_config_store:recover_doic_sequence(Store, Evidence)
        )
    end).

doic_sequence_recovery_uncertain_durability_requires_reopen_test() ->
    fixture(fun(#{config_state_dir := Directory}, _) ->
        Release = code:lib_dir(opendsc),
        Path = filename:join(Directory, "doic-sequence.etf"),
        Ledger = doic_ledger(),
        {ok, Bytes} = opendsc_doic_sequence_store:encode_ledger(Ledger),
        ok = write_private(Path, Bytes),
        {ok, Ledger, Store} = opendsc_config_store:open_doic_sequence(Directory, Release),
        Marks = [#{application_id => 1, report_type => peer, sequence => 0}],
        Evidence = #{generation => 2, owner => binary:copy(<<"0">>, 64), marks => Marks},
        ?assertMatch(
            {error, #{durability := unknown}},
            fail({doic_sequence, directory_sync}, 2, fun() ->
                opendsc_config_store:recover_doic_sequence(Store, Evidence)
            end)
        ),
        ?assertMatch(
            {ok, #{generation := 2, marks := Marks}, _},
            opendsc_config_store:open_doic_sequence(Directory, Release)
        )
    end).

doic_sequence_owner_transfer_requires_nonregressing_complete_vector_test() ->
    fixture(fun(#{config_state_dir := Directory}, _) ->
        Release = code:lib_dir(opendsc),
        Path = filename:join(Directory, "doic-sequence.etf"),
        Ledger = (doic_ledger())#{
            marks => [#{application_id => 1, report_type => peer, sequence => 2}],
            generation => 4
        },
        {ok, Bytes} = opendsc_doic_sequence_store:encode_ledger(Ledger),
        ok = write_private(Path, Bytes),
        {ok, Ledger, Store} = opendsc_config_store:open_doic_sequence(Directory, Release),
        NewOwner = binary:copy(<<"1">>, 64),
        Evidence = #{generation => 4, owner => NewOwner, marks => maps:get(marks, Ledger)},
        ?assertEqual(
            {error, #{reason => owner_unchanged}},
            opendsc_config_store:recover_transferred_doic_sequence(
                Store, Evidence#{owner => maps:get(owner, Ledger)}
            )
        ),
        ?assertEqual(
            {error, #{reason => conflict}},
            opendsc_config_store:recover_transferred_doic_sequence(Store, Evidence#{marks => []})
        ),
        ?assertEqual(
            {error, #{reason => conflict}},
            opendsc_config_store:recover_transferred_doic_sequence(
                Store, Evidence#{
                    marks => [#{application_id => 1, report_type => peer, sequence => 3}]
                }
            )
        ),
        ?assertEqual(
            {error, #{reason => invalid_evidence}},
            opendsc_config_store:recover_transferred_doic_sequence(
                Store, Evidence#{owner => <<"invalid">>}
            )
        ),
        ?assertEqual(Bytes, bytes(Path)),
        {ok, Updated} = opendsc_config_store:recover_transferred_doic_sequence(Store, Evidence),
        ?assertMatch(
            {ok, #{owner := NewOwner, generation := 4, marks := [_]}, _},
            opendsc_config_store:open_doic_sequence(Directory, Release)
        ),
        ?assertMatch(
            {error, #{reason := target_changed}},
            opendsc_config_store:recover_transferred_doic_sequence(Store, Evidence)
        ),
        ?assertEqual(
            {error, #{reason => owner_unchanged}},
            opendsc_config_store:recover_transferred_doic_sequence(Updated, Evidence)
        )
    end).

doic_sequence_owner_transfer_advanced_vector_and_uncertain_commit_test() ->
    fixture(fun(#{config_state_dir := Directory}, _) ->
        Release = code:lib_dir(opendsc),
        Path = filename:join(Directory, "doic-sequence.etf"),
        Ledger = doic_ledger(),
        {ok, Bytes} = opendsc_doic_sequence_store:encode_ledger(Ledger),
        ok = write_private(Path, Bytes),
        {ok, Ledger, Store} = opendsc_config_store:open_doic_sequence(Directory, Release),
        Owner = binary:copy(<<"1">>, 64),
        Marks = [#{application_id => 1, report_type => peer, sequence => 1}],
        Evidence = #{generation => 3, owner => Owner, marks => Marks},
        ?assertMatch(
            {error, #{durability := unknown}},
            fail({doic_sequence, directory_sync}, 3, fun() ->
                opendsc_config_store:recover_transferred_doic_sequence(Store, Evidence)
            end)
        ),
        ?assertMatch(
            {error, #{reason := target_changed}},
            opendsc_config_store:recover_transferred_doic_sequence(Store, Evidence)
        ),
        ?assertMatch(
            {ok, #{owner := Owner, generation := 3, marks := Marks}, _},
            opendsc_config_store:open_doic_sequence(Directory, Release)
        )
    end).

doic_sequence_recovery_detects_changed_file_before_success_test() ->
    fixture(fun(#{config_state_dir := Directory}, _) ->
        Release = code:lib_dir(opendsc),
        Path = filename:join(Directory, "doic-sequence.etf"),
        Ledger = doic_ledger(),
        {ok, Bytes} = opendsc_doic_sequence_store:encode_ledger(Ledger),
        ok = write_private(Path, Bytes),
        {ok, Ledger, Store} = opendsc_config_store:open_doic_sequence(Directory, Release),
        Evidence = #{
            generation => 2,
            owner => binary:copy(<<"0">>, 64),
            marks => [#{application_id => 1, report_type => peer, sequence => 0}]
        },
        Hook = fun
            ({doic_sequence, directory_sync}, 2) ->
                {ok, Published} = file:read_file(Path),
                ok = file:write_file(Path, binary:copy(<<"x">>, byte_size(Published))),
                continue;
            (_, _) ->
                continue
        end,
        ?assertMatch(
            {error, #{durability := unknown}},
            opendsc_config_store:with_io_test_hook(Hook, fun() ->
                opendsc_config_store:recover_doic_sequence(Store, Evidence)
            end)
        )
    end).

doic_sequence_invalid_file_is_not_reinitialized_test() ->
    fixture(fun(#{config_state_dir := Directory}, _) ->
        Path = filename:join(Directory, "doic-sequence.etf"),
        ok = write_private(Path, <<"invalid">>),
        ?assertEqual(
            {error, #{reason => invalid_doic_sequence}},
            opendsc_config_store:open_doic_sequence(Directory, code:lib_dir(opendsc))
        ),
        ?assertEqual(<<"invalid">>, bytes(Path)),
        ok = file:write_file(Path, binary:copy(<<"0">>, 65537)),
        ?assertEqual(
            {error, #{reason => invalid_doic_sequence}},
            opendsc_config_store:open_doic_sequence(Directory, code:lib_dir(opendsc))
        )
    end).

doic_sequence_replaced_target_is_not_overwritten_test() ->
    fixture(fun(#{config_state_dir := Directory}, _) ->
        Path = filename:join(Directory, "doic-sequence.etf"),
        {ok, Bytes} = opendsc_doic_sequence_store:encode_ledger(doic_ledger()),
        ok = write_private(Path, Bytes),
        {ok, _, Store} = opendsc_config_store:open_doic_sequence(
            Directory, code:lib_dir(opendsc)
        ),
        ok = file:rename(Path, Path ++ ".old"),
        ok = write_private(Path, <<"replacement">>),
        Evidence = #{
            generation => 2,
            owner => binary:copy(<<"0">>, 64),
            marks => [#{application_id => 1, report_type => peer, sequence => 0}]
        },
        ?assertMatch(
            {error, #{reason := target_changed}},
            opendsc_config_store:reserve_doic_sequence(Store, 1, 0, Evidence)
        ),
        ?assertEqual(<<"replacement">>, bytes(Path))
    end).

doic_sequence_symlink_is_rejected_test() ->
    fixture(fun(#{config_state_dir := Directory}, _) ->
        Path = filename:join(Directory, "doic-sequence.etf"),
        Target = filename:join(Directory, "other.etf"),
        {ok, Bytes} = opendsc_doic_sequence_store:encode_ledger(doic_ledger()),
        ok = write_private(Target, Bytes),
        ok = file:make_symlink(Target, Path),
        ?assertMatch(
            {error, #{reason := symlink_path}},
            opendsc_config_store:open_doic_sequence(Directory, code:lib_dir(opendsc))
        ),
        ?assertEqual(Bytes, bytes(Target))
    end).

doic_ledger() ->
    #{
        format_version => 1,
        identity => <<"dra.example.net">>,
        generation => 1,
        owner => binary:copy(<<"0">>, 64),
        marks => []
    }.

fixture(Fun) ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        ok = opendsc_config_test_support:write_document(
            Fixture, #{<<"schema_version">> => 1, <<"peers">> => []}
        ),
        {ok, Store} = opendsc_config_store:prepare(options(Fixture)),
        Fun(Fixture, Store)
    end).

options(Fixture) ->
    Fixture#{release_root => code:lib_dir(opendsc)}.

document(Version) ->
    document(Version, []).

document(Version, Peers) ->
    {ok, Operational, _} = opendsc_config_schema:decode(
        #{<<"schema_version">> => 1, <<"peers">> => Peers}, #{}
    ),
    {ok, Document} = opendsc_config_store:document(Version, Operational),
    Document.

schema2_document(Version) ->
    Content = #{
        <<"schema_version">> => 2,
        <<"version">> => Version,
        <<"peers">> => [],
        <<"routes">> => []
    },
    Content#{<<"sha256">> => digest(Content)}.

legacy_document(Version, ExplicitSchema) ->
    Base = #{<<"version">> => Version, <<"peers">> => [], <<"routes">> => []},
    Content =
        case ExplicitSchema of
            true -> Base#{<<"schema_version">> => 1};
            false -> Base
        end,
    Digest = binary:encode_hex(
        crypto:hash(sha256, opendsc_config_store:canonical(Content)), lowercase
    ),
    Content#{<<"sha256">> => Digest}.

digest(Content) ->
    binary:encode_hex(
        crypto:hash(sha256, opendsc_config_store:canonical(Content)), lowercase
    ).

outbound() ->
    #{
        <<"id">> => <<"out">>,
        <<"diameter_host">> => <<"out.example.net">>,
        <<"diameter_realm">> => <<"example.net">>,
        <<"direction">> => <<"outbound">>,
        <<"address">> => <<"127.0.0.1">>,
        <<"local_address">> => <<"127.0.0.1">>,
        <<"port">> => 3869,
        <<"local_port">> => 0
    }.

entry(#{<<"version">> := Version, <<"sha256">> := Digest}) ->
    #{<<"version">> => Version, <<"sha256">> => Digest}.

version_path(#{config_state_dir := State}, Version) ->
    filename:join([State, "versions", integer_to_list(Version) ++ ".json"]).

bytes(Path) ->
    {ok, Bytes} = file:read_file(Path),
    Bytes.

write_private(Path, Bytes) ->
    {ok, File} = file:open(Path, [write, binary, exclusive]),
    try
        ok = file:change_mode(Path, 8#600),
        ok = file:write(File, Bytes)
    after
        ok = file:close(File)
    end.

fail(Point, Fun) ->
    fail(Point, any, Fun).

fail(Point, Version, Fun) ->
    Hook = fun
        (At, V) when At =:= Point, (Version =:= any orelse Version =:= V) ->
            {return, {error, eio}};
        (_, _) ->
            continue
    end,
    opendsc_config_store:with_io_test_hook(Hook, Fun).

trace(Tag, Acc) ->
    receive
        {Tag, Event} -> trace(Tag, [Event | Acc])
    after 0 -> lists:reverse(Acc)
    end.

position(Point, Trace) ->
    {Before, [Point | _]} = lists:splitwith(fun(Item) -> Item =/= Point end, Trace),
    length(Before).

unexpected_artifacts(#{directory := Directory, config_state_dir := State}) ->
    lists:append([
        begin
            {ok, Names} = file:list_dir(Parent),
            [
                filename:join(Parent, Name)
             || Name <- Names, not lists:member(Name, Allowed)
            ]
        end
     || {Parent, Allowed} <- [
            {Directory, ["current.json", "state"]},
            {State, ["last-known-good.json", "versions"]},
            {filename:join(State, "versions"), ["1.json", "2.json"]}
        ]
    ]).

attack(primary_mode, #{diameter_file := Primary} = Fixture) ->
    ok = file:change_mode(Primary, 8#644),
    options(Fixture);
attack(state_mode, #{config_state_dir := State} = Fixture) ->
    ok = file:change_mode(State, 8#755),
    options(Fixture);
attack(primary_symlink, #{diameter_file := Primary} = Fixture) ->
    Saved = Primary ++ ".saved",
    ok = file:rename(Primary, Saved),
    ok = file:make_symlink(Saved, Primary),
    options(Fixture);
attack(state_symlink, #{config_state_dir := State} = Fixture) ->
    Saved = State ++ ".saved",
    ok = file:rename(State, Saved),
    ok = file:make_symlink(Saved, State),
    options(Fixture);
attack(primary_hardlink, #{diameter_file := Primary} = Fixture) ->
    ok = file:make_link(Primary, Primary ++ ".alias"),
    options(Fixture);
attack(path_escape, #{config_state_dir := State} = Fixture) ->
    (options(Fixture))#{diameter_file => filename:join([State, "..", "current.json"])};
attack(inside_release, #{directory := Directory} = Fixture) ->
    (options(Fixture))#{release_root => Directory}.

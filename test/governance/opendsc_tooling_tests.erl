-module(opendsc_tooling_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("kernel/include/file.hrl").
-export([fixture_isolation_probe/3]).

toolchain_test_() ->
    {timeout, 600, fun toolchain/0}.

toolchain() ->
    Actual = actual_otp(),
    Valid = <<"erlang ", Actual/binary, "\nrebar 3.28.0\nelixir 1.20.5-otp-29\n">>,
    with_file(Valid, fun(Path) ->
        ?assertMatch({0, _}, guard(Path, strict)),
        ?assertMatch({0, _}, guard(Path, compatibility))
    end),
    Invalid = [
        <<>>,
        <<"erlang 29.1.2\n">>,
        <<"rebar 3.28.0\n">>,
        <<Valid/binary, "erlang 29.1.2\n">>,
        <<Valid/binary, "rebar 3.28.0\n">>,
        <<"erlang latest\nrebar 3.28.0\nelixir 1.20.5-otp-29\n">>,
        <<"erlang 29.1\nrebar 3.28.0\nelixir 1.20.5-otp-29\n">>,
        <<"erlang 29.1.2-rc1\nrebar 3.28.0\nelixir 1.20.5-otp-29\n">>,
        <<"erlang 30.0.0\nrebar 3.28.0\nelixir 1.20.5-otp-29\n">>,
        <<"erlang 29.1.2\nrebar 4.0.0\nelixir 1.20.5-otp-29\n">>,
        <<"erlang 29.1.2\nrebar latest\nelixir 1.20.5-otp-29\n">>,
        <<"erlang 29.1.2\nrebar 3.28.0\nelixir 1.19.9-otp-29\n">>,
        <<Valid/binary, "unexpected value\n">>
    ],
    lists:foreach(
        fun(Bin) ->
            with_file(Bin, fun(Path) ->
                ?assertMatch({1, _}, guard(Path, strict))
            end)
        end,
        Invalid
    ),
    with_file(<<"erlang 29.0.0\nrebar 3.28.0\nelixir 1.20.5-otp-29\n">>, fun(Path) ->
        ?assertMatch({1, _}, guard(Path, strict)),
        ?assertMatch({0, _}, guard(Path, compatibility))
    end),
    with_file(<<"erlang 29.999999.0\nrebar 3.28.0\nelixir 1.20.5-otp-29\n">>, fun(Path) ->
        ?assertMatch({1, _}, guard(Path, strict)),
        ?assertMatch({1, _}, guard(Path, compatibility))
    end),
    ?assertMatch({1, _}, guard("missing-toolchain-fixture", strict)),
    with_file(Valid, fun(Path) ->
        ?assertMatch(
            {1, _},
            run(
                "scripts/check_otp.escript",
                ["--pin-file", Path],
                [{"OPENDSC_OTP_MODE", "invalid"}]
            )
        )
    end),
    {ok, Committed} = file:read_file(".tool-versions"),
    {match, [Pin]} = re:run(
        Committed,
        "(?m)^erlang ([0-9.]+)",
        [{capture, [1], binary}]
    ),
    Strict =
        case Actual =:= Pin of
            true -> 0;
            false -> 1
        end,
    ?assertMatch({Strict, _}, guard(".tool-versions", strict)),
    ?assertMatch({0, _}, guard(".tool-versions", compatibility)).

actual_otp() ->
    Path = filename:join([
        code:root_dir(),
        "releases",
        erlang:system_info(otp_release),
        "OTP_VERSION"
    ]),
    {ok, Version} = file:read_file(Path),
    string:trim(Version).

resolution_config_test_() ->
    fun resolution_config/0.

resolution_config() ->
    Script = filename:absname("rebar.config.script"),
    RuntimeOverride = {override, runtime_fixture, [{deps, [{jsone, "1.8.0"}]}]},
    {ok, [Lock]} = file:consult("config/tooling.lock"),
    RuntimeDeps = [
        {maps:get(name, P), maps:get(version, P)}
     || P <- maps:get(runtime_dependencies, Lock, [])
    ],
    Config = [{deps, RuntimeDeps}, {overrides, [RuntimeOverride]}],
    {ok, Result} = file:script(Script, [{'CONFIG', Config}, {'SCRIPT', Script}]),
    ?assertEqual([RuntimeOverride], proplists:get_value(overrides, Result)),
    ?assertEqual(RuntimeDeps, proplists:get_value(deps, Result)),
    ?assertMatch(
        {error, _},
        file:script(Script, [
            {'CONFIG', lists:keystore(deps, 1, Config, {deps, [{telemetry, "0.0.0"}]})},
            {'SCRIPT', Script}
        ])
    ),
    ?assertEqual(
        "0.8.0",
        proplists:get_value(
            rebar3_sbom,
            proplists:get_value(project_plugins, Result)
        )
    ),
    ?assertEqual(
        [{proper, "1.5.0"}],
        proplists:get_value(
            deps,
            proplists:get_value(test, proplists:get_value(profiles, Result))
        )
    ),
    Packages = maps:get(packages, Lock),
    lists:foreach(
        fun(#{name := Name, kind := Kind, dependencies := Dependencies}) ->
            Base =
                case os:getenv("REBAR_BASE_DIR") of
                    false -> "_build";
                    B -> B
                end,
            Dir =
                case Kind of
                    test -> filename:join([Base, "test", "lib", atom_to_list(Name)]);
                    test_transitive -> filename:join([Base, "test", "lib", atom_to_list(Name)]);
                    _ -> filename:join([Base, "default", "plugins", atom_to_list(Name)])
                end,
            {ok, Terms} = file:consult(filename:join(Dir, "rebar.config")),
            Prod = proplists:get_value(prod, proplists:get_value(profiles, Terms, []), []),
            Declarations =
                proplists:get_value(deps, Terms, []) ++ proplists:get_value(deps, Prod, []),
            Expected = [
                {D,
                    maps:get(
                        version,
                        hd([
                            P
                         || #{name := N, kind := K} = P <- Packages,
                            N =:= D,
                            lists:member(K, [test, test_transitive]) =:=
                                lists:member(Kind, [test, test_transitive])
                        ])
                    )}
             || D <- Dependencies
            ],
            ?assertEqual({Name, lists:sort(Expected)}, {Name, lists:sort(Declarations)})
        end,
        Packages
    ).

inventory_test_() ->
    {timeout, 600, fun inventory/0}.

tooling_context_test_() ->
    {timeout, 900, fun tooling_context/0}.

test_transitive_test_() ->
    {timeout, 900, fun test_transitive/0}.

test_transitive() ->
    {ok, [Lock]} = file:consult("config/tooling.lock"),
    [TestPackage] = [P || #{kind := test} = P <- maps:get(packages, Lock)],
    lists:foreach(
        fun(Dependencies) ->
            Orphan = TestPackage#{kind => test_transitive, dependencies => Dependencies},
            with_inventory_root(Lock#{packages => [Orphan]}, [], fun(Root) ->
                Script = filename:absname("rebar.config.script"),
                ?assertMatch(
                    {error, _},
                    file:script(Script, [
                        {'CONFIG', []}, {'SCRIPT', filename:join(Root, "rebar.config.script")}
                    ])
                ),
                assert_dependency_error(
                    Root, ["check"], <<"Invalid unreachable test-transitive package">>
                )
            end)
        end,
        [[], [maps:get(name, TestPackage)]]
    ),
    tooling_context(true).

tooling_context() ->
    tooling_context(false).

tooling_context(Transitive) ->
    {ok, [Lock]} = file:consult("config/tooling.lock"),
    Packages = maps:get(packages, Lock),
    [TestPackage] = [P || #{kind := test} = P <- Packages],
    Base = filename:absname(
        case os:getenv("REBAR_BASE_DIR") of
            false -> "_build";
            B -> B
        end
    ),
    Snapshot = tooling_snapshot(Base, Lock, TestPackage),
    lists:foreach(
        fun({TestVersion, TestDependencies, Status, Diagnostic}) ->
            PluginDependencies =
                case TestDependencies of
                    [] -> [];
                    _ -> [jsone]
                end,
            {Plugin, PluginFiles} = context_package_fixture("1.0.0", PluginDependencies),
            {Test0, GeneratedTestFiles} = context_package_fixture(TestVersion, TestDependencies),
            PluginDir = filename:join(["build", "default", "plugins", "runtime_fixture"]),
            TestDir = filename:join(["build", "test", "lib", "runtime_fixture"]),
            TestFiles = [
                {lists:flatten(string:replace(Path, PluginDir, TestDir, all)), Bytes}
             || {Path, Bytes} <- GeneratedTestFiles,
                TestVersion =/= "1.0.0" orelse filename:extension(Path) =/= ".tar"
            ],
            Test = Test0#{
                kind => test,
                groups => [test],
                checksum =>
                    case TestVersion of
                        "1.0.0" -> maps:get(checksum, Plugin);
                        _ -> maps:get(checksum, Test0)
                    end
            },
            ContextPackages = [
                case {Transitive, maps:get(kind, P)} of
                    {true, test} -> P#{kind => test_transitive};
                    _ -> P
                end
             || P <- Packages
            ],
            ContextLock = Lock#{
                runtime_dependencies => [],
                runtime_packages => [],
                packages => [Plugin, Test | ContextPackages]
            },
            {_, OriginalXML} = lists:keyfind("test.xml", 1, Snapshot),
            XML0 = add_native_fixture(OriginalXML, list_to_binary(maps:get(checksum, Test))),
            XML1 = binary:replace(
                XML0, <<"1.0.0">>, list_to_binary(TestVersion), [global]
            ),
            Edges = iolist_to_binary([
                ["<dependency ref=\"", atom_to_list(D), "\"/>"]
             || D <- TestDependencies
            ]),
            XML = binary:replace(
                XML1,
                <<"<dependency ref=\"runtime_fixture\"/>">>,
                <<"<dependency ref=\"runtime_fixture\">", Edges/binary, "</dependency>">>
            ),
            Files =
                [F || {Path, _} = F <- Snapshot, Path =/= "test.xml"] ++
                    PluginFiles ++ TestFiles ++ [{"test.xml", XML}],
            with_inventory_root(ContextLock, Files, fun(Root) ->
                Script = filename:absname("rebar.config.script"),
                ConfigResult = file:script(Script, [
                    {'CONFIG', []}, {'SCRIPT', filename:join(Root, "rebar.config.script")}
                ]),
                case Diagnostic of
                    <<"Invalid locked dependency references">> ->
                        ?assertMatch({error, _}, ConfigResult);
                    _ ->
                        {ok, Config} = ConfigResult,
                        ?assertEqual(
                            "1.0.0",
                            proplists:get_value(
                                runtime_fixture, proplists:get_value(project_plugins, Config)
                            )
                        ),
                        ?assertEqual(
                            TestVersion,
                            proplists:get_value(
                                runtime_fixture,
                                proplists:get_value(
                                    deps,
                                    proplists:get_value(
                                        test, proplists:get_value(profiles, Config)
                                    )
                                )
                            )
                        ),
                        case Transitive of
                            true ->
                                ?assertEqual(
                                    [{runtime_fixture, TestVersion}],
                                    proplists:get_value(
                                        deps,
                                        proplists:get_value(
                                            test, proplists:get_value(profiles, Config)
                                        )
                                    )
                                );
                            false ->
                                ok
                        end
                end,
                Check = fun(ExpectedStatus, ExpectedDiagnostic) ->
                    lists:foreach(
                        fun(Profile) ->
                            {Code, Output} = run(
                                filename:absname("scripts/dependencies.escript"),
                                [
                                    "check",
                                    "--profile",
                                    Profile,
                                    "--native-runtime",
                                    "runtime.xml",
                                    "--native-test",
                                    "test.xml"
                                ],
                                [
                                    {"REBAR_BASE_DIR", filename:join(Root, "build")},
                                    {"REBAR_CACHE_DIR", filename:join(Root, "cache")}
                                ],
                                [{cd, Root}]
                            ),
                            ?assertEqual(
                                {ExpectedStatus, ExpectedDiagnostic, true},
                                {Code, ExpectedDiagnostic,
                                    binary:match(Output, ExpectedDiagnostic) =/= nomatch}
                            ),
                            ?assertEqual(nomatch, binary:match(Output, <<"escript: exception">>)),
                            ?assertEqual(
                                {ok, <<"preserve requested output">>},
                                file:read_file(filename:join(Root, "requested-output.json"))
                            )
                        end,
                        ["default", "test"]
                    )
                end,
                Check(Status, Diagnostic),
                case {Status, Diagnostic} of
                    {2, <<"Complete release/tool inventory requires --release-dir">>} ->
                        lists:foreach(
                            fun({Dir, SourceName}) ->
                                with_preserved_file(
                                    filename:join([Root, Dir, "src", SourceName]),
                                    <<"context source drift">>,
                                    fun() ->
                                        Check(1, <<"Resolved package file differs from archive">>)
                                    end
                                )
                            end,
                            [{PluginDir, "runtime_fixture.erl"}, {TestDir, "runtime_fixture.erl"}] ++
                                case Transitive of
                                    true ->
                                        [
                                            {
                                                filename:join(["build", "test", "lib", "proper"]),
                                                "proper.erl"
                                            }
                                        ];
                                    false ->
                                        []
                                end
                        ),
                        case Transitive of
                            true ->
                                with_preserved_file(
                                    filename:join(Root, "test.xml"),
                                    XML1,
                                    fun() -> Check(1, <<"Native dependency edges differ">>) end
                                ),
                                with_preserved_file(
                                    filename:join([Root, "config", "tooling.lock"]),
                                    terms_bytes([
                                        ContextLock#{
                                            packages => [
                                                P
                                             || P <- maps:get(packages, ContextLock),
                                                maps:get(kind, P) =/= test_transitive
                                            ]
                                        }
                                    ]),
                                    fun() ->
                                        Check(2, <<"Invalid locked dependency references">>)
                                    end
                                );
                            false ->
                                ok
                        end,
                        Check(Status, Diagnostic);
                    _ ->
                        ok
                end
            end)
        end,
        case Transitive of
            true ->
                [
                    {"2.0.0", [proper], 2,
                        <<"Complete release/tool inventory requires --release-dir">>}
                ];
            false ->
                [
                    {"1.0.0", [], 2, <<"Complete release/tool inventory requires --release-dir">>},
                    {"2.0.0", [proper], 2,
                        <<"Complete release/tool inventory requires --release-dir">>},
                    {"1.0.0", [proper], 1, <<"Incompatible metadata across resolution contexts">>},
                    {"2.0.0", [jsone], 2, <<"Invalid locked dependency references">>}
                ]
        end
    ).

inventory() ->
    {ok, [Valid]} =
        file:consult("test/fixtures/tooling/inventory.config"),
    [First, Second, Bundled] = maps:get(components, Valid),
    Replace = fun(Component) ->
        Valid#{components => [Component, Second, Bundled]}
    end,
    Invalid = [
        {unresolved_edge,
            Replace(First#{
                dependencies =>
                    [{hex, <<"missing">>, <<"1.0.0">>}]
            })},
        {plugin_transitive_drift, Valid#{
            components =>
                [
                    First#{version => <<"1.1.0">>},
                    Second#{dependencies => [{hex, <<"fixture">>, <<"1.1.0">>}]},
                    Bundled
                ]
        }},
        {missing_integrity, Replace(maps:remove(integrity, First))},
        {malformed_integrity, Replace(First#{integrity => <<"sha256:111">>})},
        {incompatible_identity_metadata,
            Replace(First#{
                integrity =>
                    <<"sha256:", (binary:copy(<<"f">>, 64))/binary>>
            })},
        {missing_component, Valid#{components => [First, Second]}},
        {extra_component, Valid#{
            components =>
                [First, Second, Bundled, First#{name => <<"unexpected">>}]
        }},
        {same_identity_conflict, Valid#{
            components =>
                [First, Second, Bundled, First#{groups => [runtime]}]
        }},
        {stale_profile, Valid#{profile => default}},
        {invalid_groups, Replace(First#{groups => []})},
        {incorrect_shipping, Replace(First#{shipped => true})},
        {stale_artifact_evidence, Replace(First#{evidence => <<"stale/artifact">>})},
        {bundled_asset_digest_drift, Valid#{
            components =>
                [
                    First,
                    Second,
                    Bundled#{
                        integrity =>
                            <<"sha256:", (binary:copy(<<"f">>, 64))/binary>>
                    }
                ]
        }}
    ],
    with_terms(Valid, fun(Lock) ->
        with_terms(Valid, fun(Resolved) ->
            {0, Output} = inventory_check(Lock, Resolved, "test"),
            ?assertNotEqual(
                nomatch, binary:match(Output, <<"Fixture dependency inventory structurally valid">>)
            ),
            ?assertNotEqual(
                nomatch, binary:match(Output, <<"not a complete release/tool inventory">>)
            )
        end),
        lists:foreach(
            fun({Name, Resolved}) ->
                with_terms(Resolved, fun(Path) ->
                    case Name of
                        plugin_transitive_drift ->
                            ?assertMatch({0, _}, inventory_check(Path, Path, "test"));
                        missing_component ->
                            ?assertMatch({0, _}, inventory_check(Path, Path, "test"));
                        _ ->
                            ok
                    end,
                    {Status, Output} = inventory_check(Lock, Path, "test"),
                    case Name of
                        plugin_transitive_drift ->
                            ?assertNotEqual(
                                nomatch,
                                binary:match(
                                    Output,
                                    <<"differs from approved lock/context">>
                                )
                            );
                        missing_component ->
                            ?assertNotEqual(
                                nomatch,
                                binary:match(
                                    Output,
                                    <<"differs from approved lock/context">>
                                )
                            );
                        _ ->
                            ok
                    end,
                    ?assertEqual(
                        {Name, rejected},
                        {Name,
                            case Status of
                                1 -> rejected;
                                _ -> {unexpected, Status, Output}
                            end}
                    )
                end)
            end,
            Invalid
        )
    end),
    with_terms(Valid, fun(Path) ->
        ?assertMatch({2, _}, inventory_check("missing-lock-fixture", Path, "test")),
        ?assertMatch({2, _}, inventory_check(Path, "missing-resolved-fixture", "test")),
        ?assertMatch({2, _}, inventory_check(Path, Path, "unknown"))
    end),
    lists:foreach(
        fun(Profiles) ->
            with_terms(Valid#{native_profiles => Profiles}, fun(Path) ->
                {Status, Details} = inventory_check(Path, Path, "test"),
                ?assertEqual(2, Status),
                ?assertNotEqual(
                    nomatch, binary:match(Details, <<"Reserved native profile metadata">>)
                ),
                ?assertEqual(nomatch, binary:match(Details, <<"escript: exception">>))
            end)
        end,
        [invalid, #{default => [], test => []}]
    ),
    lists:foreach(
        fun(Artifacts) ->
            with_terms(Valid#{artifacts => Artifacts}, fun(Path) ->
                {Status, Details} = inventory_check(Path, Path, "test"),
                ?assertEqual(2, Status),
                ?assertNotEqual(
                    nomatch, binary:match(Details, <<"Artifact evidence must be a list">>)
                )
            end)
        end,
        [invalid, #{}, [valid | invalid]]
    ),
    lists:foreach(
        fun({Graph, Diagnostic}) ->
            with_terms(Graph, fun(Path) ->
                {Status, Details} = inventory_check(Path, Path, "test"),
                ?assertEqual(2, Status),
                ?assertNotEqual(nomatch, binary:match(Details, Diagnostic))
            end)
        end,
        [
            {Valid#{components => [First | invalid]}, <<"Inventory components must be a list">>},
            {
                Replace(First#{groups => [build | invalid]}),
                <<"Component groups and dependencies must be lists">>
            },
            {
                Replace(First#{dependencies => [identity | invalid]}),
                <<"Component groups and dependencies must be lists">>
            }
        ]
    ),
    with_file(<<"locked executable">>, fun(Asset) ->
        Digest = hex(crypto:hash(sha256, <<"locked executable">>)),
        Graph = Valid#{
            artifacts => [
                #{
                    path => list_to_binary(Asset),
                    sha256 => Digest
                }
            ]
        },
        with_terms(Graph, fun(Path) ->
            ?assertMatch({0, _}, inventory_check(Path, Path, "test")),
            ok = file:write_file(Asset, <<"tampered executable">>),
            ?assertMatch({1, _}, inventory_check(Path, Path, "test"))
        end)
    end).

hex(Bin) -> string:lowercase(binary:encode_hex(Bin)).

options_test_() ->
    {timeout, 900, fun invalid_options/0}.

metadata_test_() ->
    [
        {timeout, 900, fun metadata/0},
        {timeout, 240, fun artifact_metadata/0},
        {timeout, 120, fun bundle_metadata/0}
    ].

metadata() ->
    {ok, [Lock]} = file:consult("config/tooling.lock"),
    [Package | _] = maps:get(packages, Lock),
    Doc = maps:get(documentation, Lock),
    Validator = maps:get(validator, Lock),
    CycloneDXSpec = maps:get(cyclonedx_specification, Lock),
    Cases = [
        {invalid, <<"Invalid tooling lock">>},
        {maps:remove(packages, Lock), <<"Invalid tooling lock">>},
        {Lock#{packages => [Package | invalid]}, <<"Invalid tooling packages">>},
        {Lock#{packages => [Package#{version => invalid}]}, <<"Invalid locked package">>},
        {
            Lock#{packages => [Package#{dependencies => [missing]}]},
            <<"Invalid locked dependency references">>
        },
        {Lock#{packages => [Package, Package]}, <<"Invalid duplicate locked package names">>},
        {
            Lock#{packages => [Package, Package#{kind => transitive}]},
            <<"Invalid duplicate locked package names">>
        },
        {
            Lock#{packages => [Package#{kind => test}, Package#{kind => test}]},
            <<"Invalid duplicate locked package names">>
        },
        {
            Lock#{packages => [Package#{kind => test}, Package#{kind => test_transitive}]},
            <<"Invalid duplicate locked package names">>
        },
        {
            Lock#{packages => [Package#{kind => test_transitive}]},
            <<"Invalid unreachable test-transitive package">>
        },
        {
            Lock#{packages => [Package#{kind => test_transitive, dependencies => [erlfmt]}]},
            <<"Invalid unreachable test-transitive package">>
        },
        {
            Lock#{
                packages => [
                    Package#{dependencies => [proper]},
                    hd([P || #{kind := test} = P <- maps:get(packages, Lock)])
                ]
            },
            <<"Invalid locked dependency references">>
        },
        {Lock#{documentation => Doc#{assets => invalid}}, <<"Invalid documentation assets">>},
        {Lock#{documentation => Doc#{components => [#{}]}}, <<"Invalid bundled definition">>},
        {Lock#{documentation => Doc#{assets => [#{}]}}, <<"Invalid documentation asset">>},
        {
            Lock#{
                cyclonedx_specification => CycloneDXSpec#{validator_input => "v1_4"}
            },
            <<"CycloneDX validator input differs from BOM version">>
        },
        {Lock#{validator => Validator#{assets => []}}, <<"Invalid validator assets">>},
        {Lock#{validator => Validator#{assets => [#{}]}}, <<"Invalid validator asset">>},
        {
            Lock#{
                validator => Validator#{
                    assets => lists:duplicate(2, hd(maps:get(assets, Validator)))
                }
            },
            <<"Invalid validator asset platforms">>
        },
        {Lock#{scanner => invalid}, <<"Invalid scanner lock">>}
    ],
    lists:foreach(
        fun({Input, Diagnostic}) ->
            with_inventory_root(Input, [], fun(Root) ->
                assert_dependency_error(Root, ["check"], Diagnostic)
            end)
        end,
        Cases
    ).

artifact_metadata() ->
    {ok, [OriginalLock]} = file:consult("config/tooling.lock"),
    Lock = OriginalLock#{runtime_packages => []},
    [Package | _] = maps:get(packages, Lock),
    Metadata = [
        {<<"name">>, atom_to_binary(maps:get(name, Package))},
        {<<"version">>, list_to_binary(maps:get(version, Package))},
        {<<"requirements">>, []}
    ],
    Prefix = "build/default/plugins/erlfmt/",
    lists:foreach(
        fun({Meta, App, Diagnostic}) ->
            Files = [
                {Prefix ++ "hex_metadata.config", terms_bytes(Meta)},
                {Prefix ++ "ebin/erlfmt.app", terms_bytes([App])}
            ],
            with_inventory_root(Lock#{packages => [Package]}, Files, fun(Root) ->
                assert_dependency_error(Root, ["check"], Diagnostic)
            end)
        end,
        [
            {[invalid], {application, erlfmt, []}, <<"Invalid package metadata">>},
            {Metadata ++ [{<<"name">>, <<"duplicate">>}], invalid, <<"Invalid package metadata">>},
            {
                lists:keyreplace(<<"requirements">>, 1, Metadata, {<<"requirements">>, invalid}),
                {application, erlfmt, []},
                <<"Invalid package requirements">>
            },
            {
                lists:keyreplace(
                    <<"requirements">>,
                    1,
                    Metadata,
                    {<<"requirements">>, [{<<"dep">>, [{<<"optional">>, invalid}]}]}
                ),
                invalid,
                <<"Invalid package requirement optional flag">>
            },
            {Metadata, invalid, <<"Invalid application metadata">>},
            {Metadata, {application, erlfmt, [{vsn, invalid}]}, <<"Invalid application metadata">>},
            {Metadata, {application, erlfmt, [{vsn, "1.8.0"}, {applications, invalid}]},
                <<"Invalid application metadata">>},
            {Metadata, {application, erlfmt, [{vsn, "1.8.0"} | invalid]},
                <<"Invalid application metadata">>}
        ]
    ),
    with_inventory_root(
        Lock#{packages => [Package]},
        [
            {Prefix ++ "hex_metadata.config", terms_bytes(Metadata)},
            {Prefix ++ "ebin/erlfmt.app", terms_bytes([{application, erlfmt, [{vsn, "9.0.0"}]}])}
        ],
        fun(Root) ->
            assert_dependency_result(
                Root, ["check"], 1, <<"Stale compiled application identity/version">>
            )
        end
    ).

bundle_metadata() ->
    {ok, [OriginalLock]} = file:consult("config/tooling.lock"),
    Lock = OriginalLock#{runtime_packages => []},
    Validator = maps:get(validator, Lock),
    lists:foreach(
        fun({AppBytes, Diagnostic}) ->
            with_file(<<>>, fun(Bundle) ->
                {ok, {_, Archive}} = zip:create(
                    "fixture.zip", [{"fixture/ebin/fixture.app", AppBytes}], [memory]
                ),
                ok = escript:create(Bundle, [shebang, {archive, Archive}]),
                {ok, Bytes} = file:read_file(Bundle),
                BundleDoc = #{
                    selected_asset => "fixture",
                    assets => [
                        #{
                            path => "fixture",
                            sha256 => binary_to_list(hex(crypto:hash(sha256, Bytes))),
                            version_overrides => #{}
                        }
                    ],
                    components => [
                        #{
                            name => fixture,
                            version => "1.0.0",
                            ecosystem => hex,
                            dependencies => []
                        }
                    ]
                },
                with_inventory_root(
                    Lock#{packages => [], documentation => BundleDoc},
                    [
                        {"build/test/lib/opendsc/keep", <<>>},
                        {"build/default/plugins/rebar3_ex_doc/fixture", Bytes}
                    ],
                    fun(Root) ->
                        assert_dependency_error(Root, ["check"], Diagnostic)
                    end
                )
            end)
        end,
        [
            {<<"invalid.">>, <<"Invalid application metadata">>},
            {<<255>>, <<"Invalid UTF-8 term">>}
        ]
    ),
    EmptyXML = <<
        "<bom version=\"1\" xmlns=\"http://cyclonedx.org/schema/bom/1.4\">"
        "<components/><dependencies/></bom>"
    >>,
    Fake = <<"not an executable">>,
    BadAssets = [
        A#{sha256 => binary_to_list(hex(crypto:hash(sha256, Fake)))}
     || A <- maps:get(assets, Validator)
    ],
    with_inventory_root(
        Lock#{validator => Validator#{assets => BadAssets}},
        [
            {"graph.config", terms_bytes([#{profile => test, components => []}])},
            {"runtime.xml", EmptyXML},
            {"test.xml", EmptyXML},
            {"invalid-tool.exe", Fake},
            {"output.json", <<"preserve output">>}
        ],
        fun(Root) ->
            Args = [
                "sbom",
                "--lock",
                "graph.config",
                "--resolved",
                "graph.config",
                "--native-runtime",
                "runtime.xml",
                "--native-test",
                "test.xml",
                "--validator",
                "invalid-tool.exe",
                "--output",
                "output.json"
            ],
            assert_dependency_error(Root, Args, <<"Cannot start dependency tool">>),
            ?assertEqual(
                {ok, <<"preserve output">>}, file:read_file(filename:join(Root, "output.json"))
            ),
            ?assertEqual(
                [], filelib:wildcard(filename:join([Root, "build", "inventory-validation", "*"]))
            )
        end
    ).

terms_bytes(Terms) ->
    iolist_to_binary([io_lib:format("~tp.~n", [Term]) || Term <- Terms]).

assert_dependency_error(Root, Args, Diagnostic) ->
    assert_dependency_result(Root, Args, 2, Diagnostic).

assert_dependency_result(Root, Args, ExpectedStatus, Diagnostic) ->
    Script = filename:absname("scripts/dependencies.escript"),
    ActualArgs =
        case Args of
            ["check"] -> ["sbom", "--output", "requested-output.json"];
            _ -> Args
        end,
    {Status, Details} = run(
        Script, ActualArgs, [{"REBAR_BASE_DIR", filename:join(Root, "build")}], [{cd, Root}]
    ),
    ?assertEqual({Diagnostic, ExpectedStatus}, {Diagnostic, Status}),
    ?assertNotEqual({Diagnostic, nomatch}, {Diagnostic, binary:match(Details, Diagnostic)}),
    ?assertEqual(nomatch, binary:match(Details, <<"escript: exception">>)),
    ?assertEqual(
        {ok, <<"preserve requested output">>},
        file:read_file(filename:join(Root, "requested-output.json"))
    ).

with_inventory_root(Lock, Files, Fun) ->
    with_file(<<>>, fun(Owner) ->
        Root = Owner ++ ".d",
        ok = file:make_dir(Root),
        Inputs = [
            {"config/tooling.lock", terms_bytes([Lock])},
            {"rebar.lock", <<"[].">>},
            {"requested-output.json", <<"preserve requested output">>}
            | Files
        ],
        ToolInputs = inventory_tool_inputs(),
        Paths = [filename:join(Root, P) || {P, _} <- Inputs ++ ToolInputs],
        Dirs = lists:usort(
            lists:flatmap(fun(P) -> fixture_parents(filename:dirname(P), Root) end, Paths)
        ),
        try
            lists:foreach(
                fun({P, Bytes}) ->
                    Path = filename:join(Root, P),
                    ok = filelib:ensure_dir(Path),
                    ok = file:write_file(Path, Bytes)
                end,
                Inputs
            ),
            lists:foreach(
                fun({P, Source}) ->
                    Path = filename:join(Root, P),
                    ok = filelib:ensure_dir(Path),
                    {ok, _} = file:copy(Source, Path),
                    {ok, Info} = file:read_file_info(Source),
                    ok = file:change_mode(Path, Info#file_info.mode)
                end,
                ToolInputs
            ),
            Fun(Root)
        after
            lists:foreach(
                fun remove_inventory_fixture/1,
                Paths
            ),
            Extra = filename:join([Root, "build", "inventory-validation"]),
            case file:del_dir(Extra) of
                ok -> ok;
                {error, enoent} -> ok
            end,
            AllDirs = lists:usort(Dirs ++ fixture_parents(filename:dirname(Extra), Root)),
            lists:foreach(
                fun(D) ->
                    case file:del_dir(D) of
                        ok -> ok;
                        {error, enoent} -> ok
                    end
                end,
                lists:sort(
                    fun(A, B) -> length(filename:split(A)) > length(filename:split(B)) end, AllDirs
                )
            )
        end
    end).

remove_inventory_fixture(Path) ->
    case file:delete(Path) of
        ok ->
            ok;
        {error, enoent} ->
            ok;
        {error, DeleteReason} ->
            case file:change_mode(Path, 8#666) of
                ok ->
                    case file:delete(Path) of
                        ok -> ok;
                        {error, Reason} -> error({cannot_remove_inventory_fixture, Path, Reason})
                    end;
                {error, ChangeReason} ->
                    error({
                        cannot_remove_inventory_fixture,
                        Path,
                        {delete, DeleteReason},
                        {change_mode, ChangeReason}
                    })
            end
    end.

inventory_tool_inputs() ->
    Base =
        case os:getenv("REBAR_BASE_DIR") of
            false -> "_build";
            Value -> Value
        end,
    {ok, [Lock]} = file:consult("config/tooling.lock"),
    Platform =
        case os:type() of
            {win32, _} -> windows_amd64;
            {unix, linux} -> linux_amd64
        end,
    [Asset] = [
        A
     || A <- maps:get(assets, maps:get(validator, Lock)),
        maps:get(platform, A) =:= Platform
    ],
    Name = maps:get(filename, Asset),
    [
        {".tool-versions", ".tool-versions"},
        {filename:join(["build", "tools", Name]), filename:join([Base, "tools", Name])}
        | [
            {filename:join("config", N), filename:join("config", N)}
         || N <- [
                "validator-build.config",
                "validator-win-x64.packages.lock.json",
                "validator-linux-x64.packages.lock.json"
            ]
        ]
    ].

fixture_parents(Root, Root) -> [Root];
fixture_parents(Path, Root) -> [Path | fixture_parents(filename:dirname(Path), Root)].

invalid_options() ->
    Cases = [
        {["check", "--profile", "test", "--profile", "default"], <<"Duplicate option --profile">>},
        {["check", "--lock", "missing"], <<"--lock and --resolved must be supplied together">>},
        {["check", "--resolved", "missing"], <<"--lock and --resolved must be supplied together">>},
        {["check", "--native-runtime", "missing"], <<"Both --native-runtime and --native-test">>},
        {["check", "--native-test", "missing"], <<"Both --native-runtime and --native-test">>},
        {["sbom"], <<"Missing required option/field output">>},
        {["check", "--profile"], <<"Incomplete options">>},
        {["check", "--profile", "--output"], <<"Missing value for --profile">>},
        {["check", "--output"], <<"Incomplete options">>},
        {["check", "--lock", "one", "--lock", "two"], <<"Duplicate option --lock">>}
    ],
    lists:foreach(
        fun({Args, Diagnostic}) ->
            {Status, Details} = run(
                "scripts/dependencies.escript",
                Args,
                [{"REBAR_BASE_DIR", "missing-options-test-base"}]
            ),
            ?assertEqual({Args, 2}, {Args, Status}),
            ?assertEqual(
                {Args, found},
                {Args,
                    case binary:match(Details, Diagnostic) of
                        nomatch -> {missing_diagnostic, Details};
                        _ -> found
                    end}
            ),
            ?assertEqual(nomatch, binary:match(Details, <<"escript: exception">>))
        end,
        Cases
    ).

sbom_test_() ->
    {timeout, 600, fun sbom/0}.

native_alias_reconciliation_test_() ->
    {timeout, 30, fun native_alias_reconciliation/0}.

native_alias_reconciliation() ->
    Hash = binary:copy(<<"1">>, 64),
    Alias = #{
        source => hex,
        name => <<"alias">>,
        hex_package => <<"actual_package">>,
        version => <<"1.0.0">>,
        integrity => <<"sha256:", Hash/binary>>,
        groups => [test],
        shipped => false,
        dependencies => [],
        evidence => <<"fixture">>
    },
    Parent = Alias#{
        name => <<"parent">>,
        hex_package => <<"parent">>,
        dependencies => [{hex, <<"alias">>, <<"1.0.0">>}]
    },
    Graph = #{profile => test, components => [Alias, Parent]},
    Empty = <<
        "<bom version=\"1\" xmlns=\"http://cyclonedx.org/schema/bom/1.4\">"
        "<components/><dependencies/></bom>"
    >>,
    XML = <<
        "<bom version=\"1\" xmlns=\"http://cyclonedx.org/schema/bom/1.4\">"
        "<components><component type=\"library\" bom-ref=\"ref_component_actual_package\">"
        "<name>actual_package</name><version>1.0.0</version>"
        "<purl>pkg:hex/actual_package@1.0.0</purl><hashes><hash alg=\"SHA-256\">",
        Hash/binary,
        "</hash></hashes></component>"
        "<component type=\"library\" bom-ref=\"ref_component_parent\">"
        "<name>parent</name><version>1.0.0</version>"
        "<purl>pkg:hex/parent@1.0.0</purl><hashes><hash alg=\"SHA-256\">",
        Hash/binary,
        "</hash></hashes></component></components><dependencies>"
        "<dependency ref=\"ref_component_actual_package\"/>"
        "<dependency ref=\"ref_component_parent\"><dependency ref=\"ref_component_alias\"/>"
        "</dependency></dependencies></bom>"
    >>,
    with_dependencies_subject(fun(Subject) ->
        with_file(Empty, fun(Runtime) ->
            with_file(XML, fun(Test) ->
                #{native := Native} = Subject:reconcile_native(Graph, Runtime, Test),
                ?assertMatch(
                    #{dependencies := [<<"pkg:hex/actual_package@1.0.0">>]},
                    maps:get(<<"pkg:hex/parent@1.0.0">>, Native)
                ),
                ?assertMatch(
                    {
                        #{
                            <<"name">> := <<"actual_package">>,
                            <<"purl">> := <<"pkg:hex/actual_package@1.0.0">>
                        },
                        _
                    },
                    Subject:audit_mapping(Alias)
                ),
                ?assertMatch(
                    #{
                        <<"name">> := <<"actual_package">>,
                        <<"purl">> := <<"pkg:hex/actual_package@1.0.0">>
                    },
                    Subject:bom_component(Alias, Native)
                ),
                ?assertThrow(
                    {dependency_error, 1, _},
                    Subject:reconcile_native(
                        Graph#{components => [Alias#{hex_package => <<"wrong">>}, Parent]},
                        Runtime,
                        Test
                    )
                ),
                Bad = binary:replace(XML, <<"ref_component_alias\"/>">>, <<"missing\"/>">>),
                with_file(Bad, fun(Invalid) ->
                    ?assertThrow(
                        {dependency_error, 1, _}, Subject:reconcile_native(Graph, Runtime, Invalid)
                    )
                end)
            end)
        end)
    end).

sbom() ->
    {ok, [Graph]} = file:consult("test/fixtures/tooling/inventory.config"),
    Empty = <<
        "<?xml version=\"1.0\"?><bom version=\"1\" "
        "xmlns=\"http://cyclonedx.org/schema/bom/1.4\">"
        "<components/><dependencies/></bom>"
    >>,
    Hash = binary:copy(<<"1">>, 64),
    XML = <<
        "<bom version=\"1\" xmlns=\"http://cyclonedx.org/schema/bom/1.4\">"
        "<components><component type=\"library\" bom-ref=\"ref_component_fixture\">"
        "<name>fixture</name><version>1.0.0</version>"
        "<purl>pkg:hex/fixture@1.0.0</purl><hashes><hash alg=\"SHA-256\">",
        Hash/binary,
        "</hash></hashes></component></components>"
        "<dependencies><dependency ref=\"ref_component_fixture\"/></dependencies></bom>"
    >>,
    with_terms(Graph, fun(Lock) ->
        with_file(Empty, fun(Runtime) ->
            with_file(<<>>, fun(Output) ->
                with_file(XML, fun(Test) ->
                    {0, FixtureMessage} = sbom_run(Lock, Runtime, Test, Output),
                    ?assertNotEqual(
                        nomatch,
                        binary:match(FixtureMessage, <<"Fixture CycloneDX inventory written">>)
                    ),
                    ?assertNotEqual(
                        nomatch,
                        binary:match(FixtureMessage, <<"not a complete release/tool inventory">>)
                    ),
                    {ok, Encoded} = file:read_file(Output),
                    Bom = json:decode(Encoded),
                    ?assertEqual(<<"CycloneDX">>, maps:get(<<"bomFormat">>, Bom)),
                    ?assertEqual(<<"1.7">>, maps:get(<<"specVersion">>, Bom)),
                    MetadataProperties = maps:from_list([
                        {maps:get(<<"name">>, P), maps:get(<<"value">>, P)}
                     || P <- maps:get(<<"properties">>, maps:get(<<"metadata">>, Bom))
                    ]),
                    ?assertEqual(
                        <<"resolved-fixture">>,
                        maps:get(<<"opendsc:inventory-scope">>, MetadataProperties)
                    ),
                    ?assertEqual(
                        <<"false">>,
                        maps:get(<<"opendsc:complete-release">>, MetadataProperties)
                    ),
                    ?assertEqual(3, length(maps:get(<<"components">>, Bom))),
                    ?assertEqual(3, length(maps:get(<<"dependencies">>, Bom))),
                    concurrent_sbom(Lock, Runtime, Test, Output)
                end),
                LatestXML = binary:replace(
                    XML,
                    <<"schema/bom/1.4">>,
                    <<"schema/bom/1.7">>
                ),
                with_file(LatestXML, fun(Test) ->
                    ?assertMatch({0, _}, sbom_run(Lock, Runtime, Test, Output))
                end),
                Licensed = binary:replace(
                    XML,
                    <<"</component>">>,
                    <<"<licenses><license><id>MIT</id></license></licenses></component>">>
                ),
                with_file(Licensed, fun(Test) ->
                    ?assertMatch({0, _}, sbom_run(Lock, Runtime, Test, Output)),
                    {ok, LicensedBytes} = file:read_file(Output),
                    LicensedBom = json:decode(LicensedBytes),
                    [Licenses] = [
                        L
                     || #{<<"licenses">> := L} <-
                            maps:get(<<"components">>, LicensedBom)
                    ],
                    ?assertEqual([#{<<"license">> => #{<<"id">> => <<"MIT">>}}], Licenses)
                end),
                Invalid = [
                    binary:replace(XML, <<"<hashes>">>, <<"<hashes unexpected=\"yes\">">>),
                    binary:replace(
                        XML, <<"alg=\"SHA-256\"">>, <<"alg=\"SHA-256\" unexpected=\"yes\"">>
                    ),
                    binary:replace(XML, <<"<hashes><hash">>, <<"<hashes><other">>),
                    binary:replace(
                        XML,
                        <<"</hash></hashes>">>,
                        <<"</hash><hash alg=\"SHA-256\">", Hash/binary, "</hash></hashes>">>
                    ),
                    binary:replace(
                        XML,
                        <<"<hashes><hash alg=\"SHA-256\">", Hash/binary, "</hash></hashes>">>,
                        <<"<hashes/>">>
                    ),
                    binary:replace(
                        XML,
                        <<"</component>">>,
                        <<"<licenses unexpected=\"yes\"><license><id>MIT</id></license></licenses></component>">>
                    ),
                    binary:replace(
                        XML,
                        <<"</component>">>,
                        <<"<licenses><license unexpected=\"yes\"><id>MIT</id></license></licenses></component>">>
                    ),
                    binary:replace(
                        XML,
                        <<"</component>">>,
                        <<"<licenses><license/></licenses></component>">>
                    ),
                    binary:replace(
                        XML,
                        <<"</component>">>,
                        <<"<licenses><license><id>MIT</id><name>MIT</name></license></licenses></component>">>
                    ),
                    binary:replace(
                        XML,
                        <<"<components>">>,
                        <<
                            "<metadata><timestamp>2026-11-02T00:00:00Z</timestamp>"
                            "<tools unexpected=\"yes\"><tool><name>rebar3_sbom</name></tool></tools>"
                            "</metadata><components>"
                        >>
                    ),
                    binary:replace(
                        XML,
                        <<"<components>">>,
                        <<
                            "<metadata><timestamp>2026-11-02T00:00:00Z</timestamp>"
                            "<tools><tool unexpected=\"yes\"><name>rebar3_sbom</name></tool></tools>"
                            "</metadata><components>"
                        >>
                    ),
                    binary:replace(XML, <<"<version>1.0.0">>, <<"<version>1.1.0">>),
                    binary:replace(XML, <<"pkg:hex/fixture@1.0.0">>, <<"pkg:hex/wrong@1.0.0">>),
                    binary:replace(XML, <<"<hashes>">>, <<"<unexpected/><hashes>">>),
                    binary:replace(
                        XML,
                        <<"ref=\"ref_component_fixture\"/>">>,
                        <<"ref=\"ref_component_fixture\"><dependency ref=\"missing\"/></dependency>">>
                    ),
                    Empty,
                    <<"<!DOCTYPE bom [<!ENTITY example \"expanded\">]>", XML/binary>>,
                    <<"<!DOCTYPE bom SYSTEM \"file:///not-allowed\">", XML/binary>>,
                    binary:replace(XML, <<">fixture<">>, <<">&example;<">>),
                    binary:replace(XML, <<"schema/bom/1.4">>, <<"schema/bom/9.9">>),
                    binary:replace(
                        XML,
                        <<"</component>">>,
                        <<
                            "<licenses><license><id>not-a-valid-spdx-id</id>"
                            "</license></licenses></component>"
                        >>
                    )
                ],
                SchemaInvalid = lists:last(Invalid),
                lists:foreach(
                    fun(Bad) ->
                        with_file(Bad, fun(Test) ->
                            Existing = <<"existing output">>,
                            ok = file:write_file(Output, Existing),
                            {Status, Details} = sbom_run(Lock, Runtime, Test, Output),
                            ?assertEqual(1, Status),
                            ?assertNotEqual(
                                nomatch, binary:match(Details, <<"Dependency error:">>)
                            ),
                            ?assertEqual(nomatch, binary:match(Details, <<"escript: exception">>)),
                            ?assertEqual({ok, Existing}, file:read_file(Output))
                        end)
                    end,
                    [hd(Invalid), SchemaInvalid]
                ),
                with_dependencies_subject(fun(Subject) ->
                    lists:foreach(
                        fun(Bad) ->
                            with_file(Bad, fun(Test) ->
                                ?assertThrow(
                                    {dependency_error, 1, _},
                                    Subject:reconcile_native(Graph, Runtime, Test)
                                )
                            end)
                        end,
                        lists:sublist(Invalid, length(Invalid) - 1)
                    )
                end)
            end)
        end)
    end).

concurrent_sbom(Lock, Runtime, Test, Output) ->
    CandidateDir = filename:join(filename:dirname(Lock), "inventory-validation"),
    Sentinel = filename:join(CandidateDir, "1.cdx.json"),
    ok = filelib:ensure_dir(Sentinel),
    {ok, Device} = file:open(Sentinel, [write, binary, exclusive]),
    ok = file:write(Device, <<"another invocation owns this file">>),
    ok = file:close(Device),
    Before = lists:sort(filelib:wildcard(filename:join(CandidateDir, "*"))),
    {ok, ExpectedOutput} = file:read_file(Output),
    {ok, [Graph]} = file:consult(Lock),
    OtherGraph = Graph#{
        components =>
            [C#{evidence => <<"parallel-isolation-fixture">>} || C <- maps:get(components, Graph)]
    },
    try
        with_file(<<>>, fun(OtherOutput) ->
            with_terms(OtherGraph, fun(OtherLock) ->
                Results = parallel_commands(
                    [
                        fun() -> sbom_run(Lock, Runtime, Test, Output) end,
                        fun() -> sbom_run(OtherLock, Runtime, Test, OtherOutput) end
                    ],
                    120000
                ),
                lists:foreach(fun(Result) -> ?assertMatch({0, _}, Result) end, Results),
                ?assertEqual({ok, ExpectedOutput}, file:read_file(Output)),
                {ok, OtherBytes} = file:read_file(OtherOutput),
                OtherBom = json:decode(OtherBytes),
                Evidence = [
                    maps:get(<<"value">>, P)
                 || C <- maps:get(<<"components">>, OtherBom),
                    P <- maps:get(<<"properties">>, C),
                    maps:get(<<"name">>, P) =:= <<"opendsc:evidence">>
                ],
                ?assertEqual(lists:duplicate(3, <<"parallel-isolation-fixture">>), Evidence)
            end)
        end),
        ?assertEqual({ok, <<"another invocation owns this file">>}, file:read_file(Sentinel)),
        ?assertEqual(Before, lists:sort(filelib:wildcard(filename:join(CandidateDir, "*"))))
    after
        case file:delete(Sentinel) of
            ok -> ok;
            {error, enoent} -> ok
        end
    end.

parallel_commands(Commands) ->
    parallel_commands(Commands, 30000).

parallel_commands(Commands, Timeout) ->
    Parent = self(),
    Workers = [
        spawn_monitor(fun() -> Parent ! {self(), Command()} end)
     || Command <- Commands
    ],
    try
        [
            receive
                {Pid, Result} ->
                    receive
                        {'DOWN', Ref, process, Pid, normal} -> Result
                    after 1000 -> error(worker_exit_timeout)
                    end;
                {'DOWN', Ref, process, Pid, WorkerReason} ->
                    error({worker_failed, WorkerReason})
            after Timeout -> error(parallel_command_timeout)
            end
         || {Pid, Ref} <- Workers
        ]
    catch
        Class:ErrorReason:Stack ->
            stop_parallel_workers(Workers),
            erlang:raise(Class, ErrorReason, Stack)
    end.

stop_parallel_workers(Workers) ->
    lists:foreach(
        fun({Pid, Ref}) ->
            case is_process_alive(Pid) of
                true ->
                    exit(Pid, kill),
                    receive
                        {'DOWN', Ref, process, Pid, _} -> ok
                    after 5000 ->
                        error({worker_cleanup_timeout, Pid})
                    end;
                false ->
                    ok
            end,
            erlang:demonitor(Ref, [flush])
        end,
        Workers
    ).

parallel_commands_timeout_cleanup_test_() ->
    {timeout, 30, fun parallel_commands_timeout_cleanup/0}.

parallel_commands_timeout_cleanup() ->
    Parent = self(),
    ?assertError(
        parallel_command_timeout,
        parallel_commands(
            [
                fun() ->
                    Parent ! {blocked_worker, self()},
                    receive
                        stop -> ok
                    end
                end
            ],
            1000
        )
    ),
    receive
        {blocked_worker, Pid} -> ?assertNot(is_process_alive(Pid))
    after 1000 ->
        error(worker_start_timeout)
    end.

native_isolation_test_() ->
    {timeout, 240, fun native_isolation/0}.

profiles_test_() ->
    {timeout, 1800, fun profiles/0}.

native_lock_test_() ->
    {timeout, 1800, fun native_lock/0}.

native_lock() ->
    {ok, [Lock]} = file:consult("config/tooling.lock"),
    Hash = binary:copy(<<"1">>, 64),
    Entry = {<<"runtime_fixture">>, {pkg, <<"runtime_fixture">>, <<"1.0.0">>}, 0},
    Attrs = [
        {pkg_hash, [{<<"runtime_fixture">>, Hash}]},
        {pkg_hash_ext, [{<<"runtime_fixture">>, Hash}]}
    ],
    Cases = [
        {
            [
                {"1.2.0", [
                    {binary:copy(<<"a">>, 256), {pkg, binary:copy(<<"a">>, 256), <<"1.0.0">>}, 0}
                ]},
                []
            ],
            <<"Invalid native package name">>
        },
        {
            [
                {"1.2.0", [
                    {binary:copy(<<"a">>, 255), {pkg, binary:copy(<<"a">>, 255), <<"1.0.0">>}, 0}
                ]},
                []
            ],
            <<"Missing native package checksum">>
        },
        {[{"9.0.0", [Entry]}, Attrs], <<"Unsupported native lock format">>},
        {[{"1.2.0", [Entry, Entry]}, Attrs], <<"Invalid duplicate native package names">>},
        {[{"1.2.0", [Entry]}, []], <<"Missing native package checksum">>},
        {
            [{"1.2.0", [{<<"x">>, {git, <<"url">>, {ref, <<"revision">>}}, 0}]}, []],
            <<"Unsupported native package source">>
        },
        {
            [
                {"1.2.0", [Entry]},
                [
                    {pkg_hash, [{<<"runtime_fixture">>, Hash}]},
                    {pkg_hash_ext, [{<<"runtime_fixture">>, <<"invalid">>}]}
                ]
            ],
            <<"Invalid native package checksum">>
        },
        {
            [
                {"1.2.0", [Entry]},
                [
                    {pkg_hash, [{<<"runtime_fixture">>, Hash}]},
                    {pkg_hash_ext, [{<<"runtime_fixture">>, <<255>>}]}
                ]
            ],
            <<"Invalid native package checksum">>
        },
        {
            [
                {"1.2.0", [Entry]},
                [
                    {pkg_hash, [{<<"runtime_fixture">>, Hash}]},
                    {pkg_hash_ext, [{<<255>>, Hash}]}
                ]
            ],
            <<"Invalid native package checksum identity">>
        },
        {
            [
                {"1.2.0", [Entry]},
                [
                    {pkg_hash, [
                        {<<"runtime_fixture">>, Hash},
                        {<<"runtime_fixture">>, Hash}
                    ]}
                ]
            ],
            <<"Invalid native package checksums">>
        },
        {[{"1.2.0", [Entry | invalid]}, Attrs], <<"Invalid native package entries">>},
        {[{"1.2.0", [Entry]}, [{unknown, []}]], <<"Invalid native lock attributes">>}
    ],
    lists:foreach(
        fun({Native, Diagnostic}) ->
            with_inventory_root(Lock, [], fun(Root) ->
                Bytes = iolist_to_binary([io_lib:format("~w.~n", [Term]) || Term <- Native]),
                with_preserved_file(filename:join(Root, "rebar.lock"), Bytes, fun() ->
                    assert_dependency_error(Root, ["check"], Diagnostic)
                end)
            end)
        end,
        Cases
    ),
    with_file(<<>>, fun(ArchivePath) ->
        with_file(<<>>, fun(ContentsPath) ->
            Source = <<"synthetic native-lock package; never executed">>,
            ok = erl_tar:create(ContentsPath, [{"src/runtime_fixture.erl", Source}], [compressed]),
            {ok, Contents} = file:read_file(ContentsPath),
            ok = erl_tar:create(
                ArchivePath, [{"contents.tar.gz", Contents}, {"CHECKSUM", Hash}], []
            ),
            {ok, Archive} = file:read_file(ArchivePath),
            Digest = hex(crypto:hash(sha256, Archive)),
            Native = [
                {"1.2.0", [Entry]},
                [
                    {pkg_hash, [{<<"runtime_fixture">>, Hash}]},
                    {pkg_hash_ext, [{<<"runtime_fixture">>, string:uppercase(Digest)}]}
                ]
            ],
            [TestPackage] = [P || #{kind := test} = P <- maps:get(packages, Lock)],
            Base = filename:absname(
                case os:getenv("REBAR_BASE_DIR") of
                    false -> "_build";
                    B -> B
                end
            ),
            Snapshot = tooling_snapshot(Base, Lock, TestPackage),
            {ok, [_, JsoneAttributes]} = file:consult(
                filename:join([Base, "default", "plugins", "rebar3_sbom", "rebar.lock"])
            ),
            {_, JsoneArchive} = lists:keyfind(
                filename:join(["cache", "hex", "hexpm", "packages", "jsone-1.8.1.tar"]), 1, Snapshot
            ),
            {ok, JsoneFiles} = erl_tar:extract({binary, JsoneArchive}, [memory]),
            ?assertEqual(
                {<<"jsone">>, element(2, lists:keyfind("CHECKSUM", 1, JsoneFiles))},
                lists:keyfind(<<"jsone">>, 1, proplists:get_value(pkg_hash, JsoneAttributes))
            ),
            {_, TestXML} = lists:keyfind("test.xml", 1, Snapshot),
            Files =
                [
                    {"cache/hex/hexpm/packages/runtime_fixture-1.0.0.tar", Archive},
                    {"runtime.xml", native_fixture_xml(Digest)},
                    {"test.xml", add_native_fixture(TestXML, Digest)}
                ] ++
                    lists:flatmap(
                        fun(Profile) ->
                            Dir = filename:join(["build", Profile, "lib", "runtime_fixture"]),
                            [
                                {
                                    filename:join(Dir, "hex_metadata.config"),
                                    terms_bytes([
                                        {<<"name">>, <<"runtime_fixture">>},
                                        {<<"version">>, <<"1.0.0">>},
                                        {<<"requirements">>, []}
                                    ])
                                },
                                {
                                    filename:join([Dir, "ebin", "runtime_fixture.app"]),
                                    <<"{application,runtime_fixture,[{vsn,\"1.0.0\"}]}.">>
                                },
                                {filename:join([Dir, "src", "runtime_fixture.erl"]), Source}
                            ]
                        end,
                        ["default", "test"]
                    ) ++
                    [
                        F
                     || {Path, _} = F <- Snapshot,
                        Path =/= "runtime.xml",
                        Path =/= "test.xml"
                    ],
            NativeLock = Lock#{
                runtime_packages => [
                    #{
                        name => runtime_fixture,
                        version => "1.0.0",
                        checksum => binary_to_list(Digest)
                    }
                ]
            },
            native_test_context_checks(NativeLock, Files, Native),
            native_context_checks(NativeLock, Files, Native),
            native_snapshot_checks(NativeLock, Files, Native)
        end)
    end).

native_snapshot_checks(Lock, Files, Native) ->
    with_inventory_root(Lock, Files, fun(Root) ->
        LockPath = filename:join(Root, "rebar.lock"),
        with_preserved_file(LockPath, terms_bytes(Native), fun() ->
            Check = fun(ExpectedStatus, Diagnostic) ->
                lists:foreach(
                    fun(Profile) ->
                        {Status, Output} = run(
                            filename:join(repository_root(), "scripts/dependencies.escript"),
                            [
                                "check",
                                "--profile",
                                Profile,
                                "--native-runtime",
                                "runtime.xml",
                                "--native-test",
                                "test.xml"
                            ],
                            [
                                {"REBAR_BASE_DIR", filename:join(Root, "build")},
                                {"REBAR_CACHE_DIR", filename:join(Root, "cache")}
                            ],
                            [{cd, Root}]
                        ),
                        ?assertEqual(
                            {ExpectedStatus, Diagnostic, matched},
                            {Status, Diagnostic,
                                case binary:match(Output, Diagnostic) of
                                    nomatch -> Output;
                                    _ -> matched
                                end}
                        ),
                        ?assertEqual(nomatch, binary:match(Output, <<"escript: exception">>)),
                        ?assertEqual(
                            {ok, <<"preserve requested output">>},
                            file:read_file(filename:join(Root, "requested-output.json"))
                        )
                    end,
                    ["default", "test"]
                )
            end,
            Ready = <<"Complete release/tool inventory requires --release-dir">>,
            Check(2, Ready),
            lists:foreach(
                fun(Profile) ->
                    Dir = filename:join([Root, "build", Profile, "lib", "runtime_fixture"]),
                    SourcePath = filename:join([Dir, "src", "runtime_fixture.erl"]),
                    with_preserved_file(SourcePath, <<"mutated">>, fun() ->
                        Check(1, unicode:characters_to_binary(SourcePath))
                    end),
                    with_preserved_file(
                        filename:join([Dir, "ebin", "runtime_fixture.app"]),
                        <<"{application,runtime_fixture,[{vsn,\"9.0.0\"}]}.">>,
                        fun() ->
                            Check(1, <<"Stale compiled application">>)
                        end
                    )
                end,
                ["default", "test"]
            ),
            [{Version, Entries}, Attributes] = Native,
            lists:foreach(
                fun({Key, Diagnostic}) ->
                    Original = proplists:get_value(Key, Attributes),
                    Changed = [{N, binary:copy(<<"0">>, 64)} || {N, _} <- Original],
                    Drift = [
                        {Version, Entries}, lists:keyreplace(Key, 1, Attributes, {Key, Changed})
                    ],
                    with_preserved_file(LockPath, terms_bytes(Drift), fun() ->
                        Check(1, Diagnostic)
                    end)
                end,
                [
                    {pkg_hash, <<"Package inner checksum differs">>},
                    {pkg_hash_ext, <<"Runtime dependency pins differ from native rebar lock">>}
                ]
            ),
            ArchivePath = filename:join([
                Root, "cache", "hex", "hexpm", "packages", "runtime_fixture-1.0.0.tar"
            ]),
            with_preserved_file(ArchivePath, <<"corrupted archive">>, fun() ->
                Check(1, <<"Package archive checksum mismatch">>)
            end),
            MetadataPath = filename:join(
                [Root, "build", "default", "lib", "runtime_fixture", "hex_metadata.config"]
            ),
            lists:foreach(
                fun(Dependency) ->
                    MissingDependency = terms_bytes([
                        {<<"name">>, <<"runtime_fixture">>},
                        {<<"version">>, <<"1.0.0">>},
                        {<<"requirements">>, [{Dependency, []}]}
                    ]),
                    with_preserved_file(MetadataPath, MissingDependency, fun() ->
                        Check(1, <<"Unresolved native dependency">>)
                    end)
                end,
                [<<"missing">>, <<"jsone">>]
            ),
            OptionalDependency = terms_bytes([
                {<<"name">>, <<"runtime_fixture">>},
                {<<"version">>, <<"1.0.0">>},
                {<<"requirements">>, [{<<"missing">>, [{<<"optional">>, true}]}]}
            ]),
            with_preserved_file(MetadataPath, OptionalDependency, fun() -> Check(2, Ready) end),
            SelectedOptional = terms_bytes([
                {<<"name">>, <<"runtime_fixture">>},
                {<<"version">>, <<"1.0.0">>},
                {<<"requirements">>, [{<<"proper">>, [{<<"optional">>, true}]}]}
            ]),
            with_preserved_file(MetadataPath, SelectedOptional, fun() ->
                with_preserved_file(
                    filename:join([
                        Root, "build", "test", "lib", "runtime_fixture", "hex_metadata.config"
                    ]),
                    SelectedOptional,
                    fun() ->
                        Check(1, <<"Incompatible metadata across resolution contexts">>)
                    end
                )
            end),
            lists:foreach(
                fun({Profile, Optional}) ->
                    OversizedDependency = terms_bytes([
                        {<<"name">>, <<"runtime_fixture">>},
                        {<<"version">>, <<"1.0.0">>},
                        {<<"requirements">>, [
                            {binary:copy(<<"a">>, 256), [{<<"optional">>, Optional}]}
                        ]}
                    ]),
                    Path = filename:join(
                        [Root, "build", Profile, "lib", "runtime_fixture", "hex_metadata.config"]
                    ),
                    with_preserved_file(Path, OversizedDependency, fun() ->
                        Check(2, <<"Invalid package requirement identity">>)
                    end)
                end,
                [{Profile, Optional} || Profile <- ["default", "test"], Optional <- [false, true]]
            ),
            {_, RuntimeXML} = lists:keyfind("runtime.xml", 1, Files),
            [_, OriginalHash] = binary:split(RuntimeXML, <<"<hash alg=\"SHA-256\">">>),
            [Digest, _] = binary:split(OriginalHash, <<"</hash>">>),
            with_preserved_file(
                filename:join(Root, "runtime.xml"),
                binary:replace(RuntimeXML, Digest, binary:copy(<<"0">>, 64)),
                fun() ->
                    Check(1, <<"Native checksum differs">>)
                end
            ),
            Check(2, Ready)
        end)
    end).

native_test_context_checks(Lock, Files, Native) ->
    lists:foreach(
        fun({Version, Dependencies, Status, Diagnostic}) ->
            {Generated, GeneratedFiles} = context_package_fixture(Version, Dependencies),
            ArchivePath = filename:join([
                "cache", "hex", "hexpm", "packages", "runtime_fixture-" ++ Version ++ ".tar"
            ]),
            {Package, ExtraFiles} =
                case Version of
                    "1.0.0" ->
                        {_, Archive} = lists:keyfind(ArchivePath, 1, Files),
                        {
                            Generated#{
                                checksum => binary_to_list(hex(crypto:hash(sha256, Archive)))
                            },
                            [F || {Path, _} = F <- GeneratedFiles, Path =/= ArchivePath]
                        };
                    _ ->
                        {Generated, GeneratedFiles}
                end,
            PluginDir = filename:join(["build", "default", "plugins", "runtime_fixture"]),
            TestDir = filename:join(["build", "test", "lib", "runtime_fixture"]),
            TestFiles = [
                {lists:flatten(string:replace(Path, PluginDir, TestDir, all)), Bytes}
             || {Path, Bytes} <- ExtraFiles
            ],
            {_, OldTestXML} = lists:keyfind("test.xml", 1, Files),
            Digest = list_to_binary(maps:get(checksum, Package)),
            {_, RuntimeXML} = lists:keyfind("runtime.xml", 1, Files),
            {match, [OldComponent]} = re:run(RuntimeXML, "(<component type=.*</component>)", [
                {capture, [1], binary}
            ]),
            NewRuntimeXML = binary:replace(
                native_fixture_xml(Digest), <<"1.0.0">>, list_to_binary(Version), [global]
            ),
            {match, [NewComponent]} = re:run(NewRuntimeXML, "(<component type=.*</component>)", [
                {capture, [1], binary}
            ]),
            TestXML1 = binary:replace(OldTestXML, OldComponent, NewComponent),
            Edges = iolist_to_binary([
                ["<dependency ref=\"", atom_to_list(D), "\"/>"]
             || D <- Dependencies
            ]),
            TestXML = binary:replace(
                TestXML1,
                <<"<dependency ref=\"runtime_fixture\"/>">>,
                <<"<dependency ref=\"runtime_fixture\">", Edges/binary, "</dependency>">>
            ),
            Inputs =
                [
                    F
                 || {Path, _} = F <- Files,
                    Path =/= "test.xml",
                    Path =/= TestDir,
                    not lists:prefix(TestDir ++ "/", Path),
                    not lists:prefix(TestDir ++ "\\", Path)
                ] ++ TestFiles ++ [{"test.xml", TestXML}],
            ContextLock = Lock#{
                packages => [
                    Package#{kind => test, groups => [test]} | maps:get(packages, Lock)
                ]
            },
            with_inventory_root(ContextLock, Inputs, fun(Root) ->
                with_preserved_file(filename:join(Root, "rebar.lock"), terms_bytes(Native), fun() ->
                    Check = fun(ExpectedStatus, ExpectedDiagnostic) ->
                        lists:foreach(
                            fun(Profile) ->
                                {Code, Output} = run(
                                    filename:absname("scripts/dependencies.escript"),
                                    [
                                        "check",
                                        "--profile",
                                        Profile,
                                        "--native-runtime",
                                        "runtime.xml",
                                        "--native-test",
                                        "test.xml"
                                    ],
                                    [
                                        {"REBAR_BASE_DIR", filename:join(Root, "build")},
                                        {"REBAR_CACHE_DIR", filename:join(Root, "cache")}
                                    ],
                                    [{cd, Root}]
                                ),
                                ?assertEqual(
                                    {ExpectedStatus, ExpectedDiagnostic, true},
                                    {Code, ExpectedDiagnostic,
                                        binary:match(Output, ExpectedDiagnostic) =/= nomatch}
                                ),
                                ?assertEqual(
                                    nomatch, binary:match(Output, <<"escript: exception">>)
                                ),
                                ?assertEqual(
                                    {ok, <<"preserve requested output">>},
                                    file:read_file(filename:join(Root, "requested-output.json"))
                                )
                            end,
                            ["default", "test"]
                        )
                    end,
                    Check(Status, Diagnostic),
                    case {Status, Diagnostic} of
                        {2, <<"Complete release/tool inventory requires --release-dir">>} ->
                            with_preserved_file(
                                filename:join(Root, "test.xml"),
                                OldTestXML,
                                fun() ->
                                    case Version of
                                        "2.0.0" ->
                                            Check(
                                                1, <<"Native inventory package identities differ">>
                                            );
                                        _ ->
                                            Check(Status, Diagnostic)
                                    end
                                end
                            ),
                            with_preserved_file(
                                filename:join([Root, TestDir, "src", "runtime_fixture.erl"]),
                                <<"test-profile source drift">>,
                                fun() ->
                                    Check(1, <<"Resolved package file differs from archive">>)
                                end
                            ),
                            case Dependencies of
                                [] ->
                                    ok;
                                _ ->
                                    with_preserved_file(
                                        filename:join(Root, "test.xml"),
                                        binary:replace(
                                            TestXML,
                                            <<"<dependency ref=\"runtime_fixture\">", Edges/binary,
                                                "</dependency>">>,
                                            <<"<dependency ref=\"runtime_fixture\"/>">>
                                        ),
                                        fun() -> Check(1, <<"Native dependency edges differ">>) end
                                    )
                            end,
                            Check(Status, Diagnostic);
                        _ ->
                            ok
                    end
                end)
            end)
        end,
        [
            {"1.0.0", [], 2, <<"Complete release/tool inventory requires --release-dir">>},
            {"2.0.0", [proper], 2, <<"Complete release/tool inventory requires --release-dir">>},
            {"1.0.0", [proper], 1, <<"Incompatible metadata across resolution contexts">>},
            {"2.0.0", [jsone], 2, <<"Invalid locked dependency references">>}
        ]
    ).

with_dependencies_subject(Fun) ->
    Base =
        case os:getenv("REBAR_BASE_DIR") of
            false -> "_build";
            Value -> Value
        end,
    Root = filename:join([
        Base, "tooling-fixtures", "sbom-subject-" ++ os:getpid()
    ]),
    Source = filename:join(Root, "opendsc_dependencies_subject.erl"),
    ok = filelib:ensure_dir(Source),
    {ok, Script} = file:read_file("scripts/dependencies.escript"),
    [_Header, Body] = binary:split(Script, <<"\n">>),
    Subject = binary:replace(
        Body,
        <<"-mode(compile).">>,
        <<"-module(opendsc_dependencies_subject).\n-export([reconcile_native/3,audit_mapping/1,bom_component/2]).">>
    ),
    ok = file:write_file(Source, Subject),
    {ok, Module, Beam} = compile:file(Source, [binary, return_errors, nowarn_unused_function]),
    {module, Module} = code:load_binary(Module, Source, Beam),
    try
        Fun(Module)
    after
        code:delete(Module),
        code:purge(Module),
        ok = file:delete(Source),
        ok = file:del_dir(Root)
    end.

native_context_checks(Lock, Files, Native) ->
    lists:foreach(
        fun({Version, Dependencies, Status, Diagnostic}) ->
            {GeneratedPlugin, GeneratedFiles} = context_package_fixture(Version, Dependencies),
            {Plugin, PluginFiles} =
                case Version of
                    "1.0.0" ->
                        ArchivePath = filename:join([
                            "cache",
                            "hex",
                            "hexpm",
                            "packages",
                            "runtime_fixture-1.0.0.tar"
                        ]),
                        {_, Archive} = lists:keyfind(ArchivePath, 1, Files),
                        {
                            GeneratedPlugin#{
                                checksum => binary_to_list(hex(crypto:hash(sha256, Archive)))
                            },
                            [F || {Path, _} = F <- GeneratedFiles, Path =/= ArchivePath]
                        };
                    _ ->
                        {GeneratedPlugin, GeneratedFiles}
                end,
            ContextLock = Lock#{packages => [Plugin | maps:get(packages, Lock)]},
            with_inventory_root(ContextLock, Files ++ PluginFiles, fun(Root) ->
                with_preserved_file(filename:join(Root, "rebar.lock"), terms_bytes(Native), fun() ->
                    Check = fun(ExpectedStatus, ExpectedDiagnostic) ->
                        lists:foreach(
                            fun(Profile) ->
                                {Code, Output} = run(
                                    filename:absname("scripts/dependencies.escript"),
                                    [
                                        "check",
                                        "--profile",
                                        Profile,
                                        "--native-runtime",
                                        "runtime.xml",
                                        "--native-test",
                                        "test.xml"
                                    ],
                                    [
                                        {"REBAR_BASE_DIR", filename:join(Root, "build")},
                                        {"REBAR_CACHE_DIR", filename:join(Root, "cache")}
                                    ],
                                    [{cd, Root}]
                                ),
                                ?assertEqual(
                                    {ExpectedStatus, ExpectedDiagnostic, true},
                                    {Code, ExpectedDiagnostic,
                                        binary:match(Output, ExpectedDiagnostic) =/= nomatch}
                                ),
                                ?assertEqual(
                                    nomatch, binary:match(Output, <<"escript: exception">>)
                                ),
                                ?assertEqual(
                                    {ok, <<"preserve requested output">>},
                                    file:read_file(filename:join(Root, "requested-output.json"))
                                )
                            end,
                            ["default", "test"]
                        )
                    end,
                    Check(Status, Diagnostic),
                    case Status of
                        2 ->
                            ConfigPath = filename:join(
                                [
                                    Root,
                                    "build",
                                    "default",
                                    "plugins",
                                    "runtime_fixture",
                                    "rebar.config"
                                ]
                            ),
                            with_preserved_file(
                                ConfigPath,
                                terms_bytes([{deps, [{jsone, ">= 1.8.1"}]}]),
                                fun() ->
                                    Check(1, <<"Tooling dependency declarations differ">>)
                                end
                            ),
                            Check(Status, Diagnostic);
                        _ ->
                            ok
                    end
                end)
            end)
        end,
        [
            {"1.0.0", [], 2, <<"Complete release/tool inventory requires --release-dir">>},
            {"2.0.0", [jsone], 2, <<"Complete release/tool inventory requires --release-dir">>},
            {"1.0.0", [jsone], 1, <<"Incompatible metadata across resolution contexts">>}
        ]
    ).

context_package_fixture(Version, Dependencies) ->
    with_file(<<>>, fun(ArchivePath) ->
        with_file(<<>>, fun(ContentsPath) ->
            Source = <<"synthetic native-lock package; never executed">>,
            ok = erl_tar:create(ContentsPath, [{"src/runtime_fixture.erl", Source}], [compressed]),
            {ok, Contents} = file:read_file(ContentsPath),
            ok = erl_tar:create(
                ArchivePath,
                [
                    {"contents.tar.gz", Contents},
                    {"CHECKSUM", binary:copy(<<"1">>, 64)}
                ],
                []
            ),
            {ok, Archive} = file:read_file(ArchivePath),
            Digest = hex(crypto:hash(sha256, Archive)),
            Package = #{
                name => runtime_fixture,
                version => Version,
                kind => plugin,
                groups => [build],
                dependencies => Dependencies,
                checksum => binary_to_list(Digest)
            },
            Dir = filename:join(["build", "default", "plugins", "runtime_fixture"]),
            {Package, [
                {
                    filename:join([
                        "cache",
                        "hex",
                        "hexpm",
                        "packages",
                        "runtime_fixture-" ++ Version ++ ".tar"
                    ]),
                    Archive
                },
                {
                    filename:join(Dir, "hex_metadata.config"),
                    terms_bytes([
                        {<<"name">>, <<"runtime_fixture">>},
                        {<<"version">>, list_to_binary(Version)},
                        {<<"requirements">>, [{atom_to_binary(D), []} || D <- Dependencies]}
                    ])
                },
                {
                    filename:join([Dir, "ebin", "runtime_fixture.app"]),
                    terms_bytes([
                        {application, runtime_fixture, [{vsn, Version}]}
                    ])
                },
                {
                    filename:join(Dir, "rebar.config"),
                    terms_bytes([
                        {deps, [
                            {D,
                                case D of
                                    proper -> "1.5.0";
                                    jsone -> "1.8.1"
                                end}
                         || D <- Dependencies
                        ]}
                    ])
                },
                {filename:join([Dir, "src", "runtime_fixture.erl"]), Source}
            ]}
        end)
    end).

native_fixture_xml(Digest) ->
    <<
        "<bom version=\"1\" xmlns=\"http://cyclonedx.org/schema/bom/1.4\">"
        "<components><component type=\"library\" bom-ref=\"runtime_fixture\">"
        "<name>runtime_fixture</name><version>1.0.0</version>"
        "<purl>pkg:hex/runtime_fixture@1.0.0</purl><hashes><hash alg=\"SHA-256\">",
        Digest/binary,
        "</hash></hashes></component></components>"
        "<dependencies><dependency ref=\"runtime_fixture\"/></dependencies></bom>"
    >>.

add_native_fixture(XML, Digest) ->
    Runtime = native_fixture_xml(Digest),
    {match, [Component]} = re:run(Runtime, "(<component type=.*</component>)", [
        {capture, [1], binary}
    ]),
    WithComponent = binary:replace(XML, <<"</components>">>, <<Component/binary, "</components>">>),
    binary:replace(
        WithComponent,
        <<"</dependencies>">>,
        <<"<dependency ref=\"runtime_fixture\"/></dependencies>">>
    ).

profiles() ->
    Base = filename:absname(
        case os:getenv("REBAR_BASE_DIR") of
            false -> "_build";
            Value -> Value
        end
    ),
    {2, Details} = native_check(Base, [], ["--profile", "default"]),
    ?assertNotEqual(
        nomatch,
        binary:match(Details, <<"Complete release/tool inventory requires --release-dir">>)
    ),
    ?assertNotEqual(
        nomatch,
        binary:match(
            Details, unicode:characters_to_binary(filename:join([Base, "default", "inventory"]))
        )
    ),
    {ok, [OriginalLock]} = file:consult("config/tooling.lock"),
    Lock = OriginalLock#{runtime_packages => []},
    [TestPackage] = [P || #{kind := test} = P <- maps:get(packages, Lock)],
    Name = maps:get(name, TestPackage),
    Metadata = terms_bytes([
        {<<"name">>, atom_to_binary(Name)},
        {<<"version">>, list_to_binary(maps:get(version, TestPackage))},
        {<<"requirements">>, []}
    ]),
    TestPath = filename:join(["build", "test", "lib", atom_to_list(Name)]),
    DefaultPath = filename:join(["build", "default", "lib", atom_to_list(Name)]),
    Files = [
        {filename:join(TestPath, "hex_metadata.config"), Metadata},
        {filename:join([TestPath, "ebin", atom_to_list(Name) ++ ".app"]), <<"invalid.">>},
        {filename:join(DefaultPath, "hex_metadata.config"), <<"invalid.">>}
    ],
    with_inventory_root(Lock#{packages => [TestPackage]}, Files, fun(Root) ->
        lists:foreach(
            fun(Profile) ->
                assert_dependency_error(
                    Root,
                    ["sbom", "--profile", Profile, "--output", "requested-output.json"],
                    <<"Invalid application metadata">>
                )
            end,
            ["default", "test"]
        )
    end),
    with_inventory_root(
        Lock#{packages => [TestPackage]},
        [
            {filename:join(DefaultPath, "hex_metadata.config"), Metadata}
        ],
        fun(Root) ->
            assert_dependency_error(
                Root,
                ["sbom", "--profile", "default", "--output", "requested-output.json"],
                unicode:characters_to_binary(filename:join([Root, TestPath, "hex_metadata.config"]))
            )
        end
    ),
    profile_snapshot(Base, Lock, TestPackage).

profile_snapshot(Base, Lock, TestPackage) ->
    Files = tooling_snapshot(Base, Lock, TestPackage),
    profile_snapshot_checks(Lock, Files).

tooling_snapshot(Base, Lock, TestPackage) ->
    Cache =
        case os:getenv("REBAR_CACHE_DIR") of
            false ->
                Home =
                    case os:getenv("HOME") of
                        false -> os:getenv("USERPROFILE");
                        H -> H
                    end,
                filename:join([Home, ".cache", "rebar3"]);
            Value ->
                Value
        end,
    PackageFiles = lists:flatmap(
        fun(#{name := N, kind := Kind}) ->
            Dir =
                case Kind of
                    test -> filename:join(["test", "lib", atom_to_list(N)]);
                    test_transitive -> filename:join(["test", "lib", atom_to_list(N)]);
                    _ -> filename:join(["default", "plugins", atom_to_list(N)])
                end,
            Source = filename:join(Base, Dir),
            filelib:fold_files(
                Source,
                ".*",
                true,
                fun(Path, Acc) ->
                    Relative = filename:join(
                        lists:nthtail(length(filename:split(Base)), filename:split(Path))
                    ),
                    {ok, Bytes} = file:read_file(Path),
                    [{filename:join("build", Relative), Bytes} | Acc]
                end,
                []
            )
        end,
        maps:get(packages, Lock)
    ),
    Archives = lists:map(
        fun(#{name := N, version := V}) ->
            Relative = filename:join([
                "hex", "hexpm", "packages", atom_to_list(N) ++ "-" ++ V ++ ".tar"
            ]),
            {ok, Bytes} = file:read_file(filename:join(Cache, Relative)),
            {filename:join("cache", Relative), Bytes}
        end,
        maps:get(packages, Lock)
    ),
    Checksum = list_to_binary(maps:get(checksum, TestPackage)),
    Version = list_to_binary(maps:get(version, TestPackage)),
    TestXML = <<
        "<bom version=\"1\" xmlns=\"http://cyclonedx.org/schema/bom/1.4\">"
        "<components><component type=\"library\" bom-ref=\"proper\">"
        "<name>proper</name><version>",
        Version/binary,
        "</version>"
        "<purl>pkg:hex/proper@",
        Version/binary,
        "</purl>"
        "<hashes><hash alg=\"SHA-256\">",
        Checksum/binary,
        "</hash></hashes></component></components>"
        "<dependencies><dependency ref=\"proper\"/></dependencies></bom>"
    >>,
    RuntimeXML = <<
        "<bom version=\"1\" xmlns=\"http://cyclonedx.org/schema/bom/1.4\">"
        "<components/><dependencies/></bom>"
    >>,
    [
        {"build/default/lib/opendsc/keep", <<>>},
        {"build/test/lib/opendsc/keep", <<>>},
        {"runtime.xml", RuntimeXML},
        {"test.xml", TestXML}
        | PackageFiles ++ Archives
    ].

profile_snapshot_checks(Lock, Files) ->
    with_inventory_root(Lock, Files, fun(Root) ->
        Check = fun(Profile, Status, Diagnostic) ->
            Args = [
                "check",
                "--profile",
                Profile,
                "--native-runtime",
                "runtime.xml",
                "--native-test",
                "test.xml"
            ],
            {Exit, Output} = run(
                filename:absname("scripts/dependencies.escript"),
                Args,
                [
                    {"REBAR_BASE_DIR", filename:join(Root, "build")},
                    {"REBAR_CACHE_DIR", filename:join(Root, "cache")}
                ],
                [{cd, Root}]
            ),
            ?assertEqual({Profile, Status}, {Profile, Exit}),
            ?assertEqual(
                {Profile, Diagnostic, found},
                {Profile, Diagnostic,
                    case binary:match(Output, Diagnostic) of
                        nomatch -> {missing, Output};
                        _ -> found
                    end}
            ),
            ?assertEqual(nomatch, binary:match(Output, <<"escript: exception">>)),
            Output
        end,
        lists:foreach(
            fun(Profile) ->
                Check(Profile, 2, <<"Complete release/tool inventory requires --release-dir">>)
            end,
            ["default", "test"]
        ),
        lists:foreach(
            fun(DriftProfile) ->
                Extra = filename:join([Root, "build", DriftProfile, "lib", "unexpected"]),
                ok = file:make_dir(Extra),
                try
                    lists:foreach(
                        fun(Profile) ->
                            Check(Profile, 1, <<"Resolved package directory inventory differs">>)
                        end,
                        ["default", "test"]
                    )
                after
                    ok = file:del_dir(Extra)
                end
            end,
            ["default", "test"]
        ),
        App = filename:join([Root, "build", "test", "lib", "proper", "ebin", "proper.app"]),
        with_preserved_file(App, terms_bytes([{application, proper, [{vsn, "9.0.0"}]}]), fun() ->
            lists:foreach(
                fun(Profile) ->
                    Check(Profile, 1, <<"Stale compiled application identity/version">>)
                end,
                ["default", "test"]
            )
        end),
        Mutations = [
            {
                filename:join(["default", "plugins", "erlfmt", "src", "erlfmt.erl"]),
                <<"Resolved package file differs from archive">>
            },
            {
                filename:join(["default", "plugins", "jsone", "src", "jsone.erl"]),
                <<"Resolved package file differs from archive">>
            },
            {
                filename:join([
                    "default",
                    "plugins",
                    "rebar3_ex_doc",
                    "priv",
                    maps:get(selected_asset, maps:get(documentation, Lock))
                ]),
                <<"Resolved package file differs from archive">>
            }
        ],
        lists:foreach(
            fun({Relative, Diagnostic}) ->
                Path = filename:join([Root, "build", Relative]),
                with_preserved_file(Path, <<"tampered isolated artifact">>, fun() ->
                    lists:foreach(
                        fun(Profile) ->
                            Output = Check(Profile, 1, Diagnostic),
                            ?assertNotEqual(
                                nomatch, binary:match(Output, unicode:characters_to_binary(Path))
                            )
                        end,
                        [
                            "default", "test"
                        ]
                    )
                end)
            end,
            Mutations
        ),
        lists:foreach(
            fun(Profile) ->
                Check(Profile, 2, <<"Complete release/tool inventory requires --release-dir">>)
            end,
            ["default", "test"]
        )
    end).

native_isolation() ->
    Base = filename:absname(
        case os:getenv("REBAR_BASE_DIR") of
            false -> "_build";
            Value -> Value
        end
    ),
    Dir = filename:join([Base, "test", "inventory"]),
    Runtime = filename:join(Dir, "runtime.xml"),
    Test = filename:join(Dir, "test.xml"),
    with_preserved_file(Runtime, <<"another invocation's runtime XML">>, fun() ->
        with_preserved_file(Test, <<"another invocation's test XML">>, fun() ->
            Before = lists:sort(filelib:wildcard(filename:join(Dir, "*"))),
            Results = parallel_commands(
                [
                    fun() -> native_check(Base, []) end,
                    fun() -> native_check(Base, []) end
                ],
                180000
            ),
            ?assertEqual({ok, <<"another invocation's runtime XML">>}, file:read_file(Runtime)),
            ?assertEqual({ok, <<"another invocation's test XML">>}, file:read_file(Test)),
            Paths = [
                begin
                    ?assertEqual(2, Status),
                    ?assertNotEqual(
                        nomatch,
                        binary:match(
                            Details,
                            <<"Complete release/tool inventory requires --release-dir">>
                        )
                    ),
                    {match, [Workspace]} = re:run(
                        Details,
                        "Native SBOM workspace: ([^\\r\\n]+)",
                        [{capture, [1], binary}]
                    ),
                    Workspace
                end
             || {Status, Details} <- Results
            ],
            ?assertEqual(2, length(lists:usort(Paths))),
            lists:foreach(
                fun(Path) ->
                    ?assertEqual(Dir, filename:dirname(unicode:characters_to_list(Path))),
                    ?assertNot(filelib:is_dir(Path))
                end,
                Paths
            ),
            ?assertEqual(Before, lists:sort(filelib:wildcard(filename:join(Dir, "*")))),
            ErlBin = filename:dirname(os:find_executable("escript")),
            {2, Failure} = native_check(Base, [
                {"PATH", ErlBin}, {"ERL_ROOTDIR", code:root_dir()}
            ]),
            ?assertNotEqual(
                nomatch,
                binary:match(
                    Failure,
                    <<"rebar3 is not available on PATH">>
                )
            ),
            ?assertEqual(Before, lists:sort(filelib:wildcard(filename:join(Dir, "*"))))
        end)
    end).

native_check(Base, Env) ->
    native_check(Base, Env, []).

native_check(Base, Env, Args) ->
    run(
        filename:join(repository_root(), "scripts/dependencies.escript"),
        ["check" | Args],
        [{"REBAR_BASE_DIR", Base} | Env]
    ).

repository_root() ->
    find_repository_root(filename:dirname(code:which(?MODULE))).

find_repository_root(Directory) ->
    case filelib:is_regular(filename:join([Directory, "scripts", "dependencies.escript"])) of
        true ->
            Directory;
        false ->
            Parent = filename:dirname(Directory),
            case Parent =:= Directory of
                true -> error(repository_root_not_found);
                false -> find_repository_root(Parent)
            end
    end.

with_preserved_file(Path, Content, Fun) ->
    Original =
        case file:read_file(Path) of
            {ok, Bytes} -> {restore, Bytes};
            {error, enoent} -> remove;
            Error -> error({cannot_preserve_fixture, Path, Error})
        end,
    ok = filelib:ensure_dir(Path),
    ok = file:write_file(Path, Content),
    try
        Fun()
    after
        case Original of
            {restore, Bytes0} -> ok = file:write_file(Path, Bytes0);
            remove -> ok = file:delete(Path)
        end
    end.

fixture_isolation_test_() ->
    {timeout, 60, fun fixture_isolation/0}.

fixture_isolation() ->
    with_file(<<>>, fun(Ready1) ->
        with_file(<<>>, fun(Ready2) ->
            with_file(<<>>, fun(Gate) ->
                Parent = self(),
                {Worker, Monitor} = spawn_monitor(fun() ->
                    Results = parallel_commands([
                        fun() -> fixture_vm(Ready1, Gate, <<"first VM">>) end,
                        fun() -> fixture_vm(Ready2, Gate, <<"second VM">>) end
                    ]),
                    Parent ! {self(), Results}
                end),
                try
                    Path1 = await_ready(Ready1, 100),
                    Path2 = await_ready(Ready2, 100),
                    ok = file:write_file(Gate, <<"go">>),
                    Results =
                        receive
                            {Worker, Values} ->
                                Values;
                            {'DOWN', Monitor, process, Worker, Reason} ->
                                error({fixture_worker_failed, Reason})
                        after 30000 -> error(fixture_vm_timeout)
                        end,
                    receive
                        {'DOWN', Monitor, process, Worker, normal} -> ok
                    after 1000 -> error(fixture_worker_exit_timeout)
                    end,
                    ?assertNotEqual(Path1, Path2),
                    lists:foreach(fun(Result) -> ?assertMatch({0, _}, Result) end, Results),
                    ?assertNot(filelib:is_regular(Path1)),
                    ?assertNot(filelib:is_regular(Path2))
                after
                    ok = file:write_file(Gate, <<"go">>)
                end
            end)
        end)
    end).

fixture_vm(Ready, Gate, Content) ->
    BeamDir = filename:dirname(code:which(?MODULE)),
    Eval = lists:flatten(
        io_lib:format(
            "opendsc_tooling_tests:fixture_isolation_probe(~tp,~tp,~tp),halt().",
            [Ready, Gate, Content]
        )
    ),
    Port = open_port(
        {spawn_executable, os:find_executable("erl")},
        [
            binary,
            exit_status,
            stderr_to_stdout,
            use_stdio,
            {args, ["+S", "2:2", "+A", "1", "-noshell", "-pa", BeamDir, "-eval", Eval]}
        ]
    ),
    collect(Port, []).

fixture_isolation_probe(Ready, Gate, Content) ->
    with_file(Content, fun(Path) ->
        ok = file:write_file(Ready, unicode:characters_to_binary(Path)),
        await_ready(Gate, 100),
        ?assertEqual({ok, Content}, file:read_file(Path))
    end).

await_ready(Path, Attempts) when Attempts > 0 ->
    case file:read_file(Path) of
        {ok, <<>>} ->
            receive
            after 50 -> await_ready(Path, Attempts - 1)
            end;
        {ok, Value} ->
            unicode:characters_to_list(Value);
        Other ->
            error({fixture_read_failed, Path, Other})
    end;
await_ready(Path, 0) ->
    error({fixture_ready_timeout, Path}).

sbom_run(Lock, Runtime, Test, Output) ->
    Base =
        case os:getenv("REBAR_BASE_DIR") of
            false -> "_build";
            V -> V
        end,
    ValidatorName =
        case os:type() of
            {win32, _} -> "cyclonedx-win-x64.exe";
            {unix, linux} -> "cyclonedx-linux-x64"
        end,
    Validator =
        case os:getenv("OPENDSC_CYCLONEDX") of
            false -> filename:absname(filename:join([Base, "tools", ValidatorName]));
            Path -> Path
        end,
    run(
        "scripts/dependencies.escript",
        [
            "sbom",
            "--lock",
            Lock,
            "--resolved",
            Lock,
            "--profile",
            "test",
            "--native-runtime",
            Runtime,
            "--native-test",
            Test,
            "--output",
            Output,
            "--validator",
            Validator
        ],
        [{"REBAR_BASE_DIR", filename:dirname(Lock)}]
    ).

inventory_check(Lock, Resolved, Profile) ->
    run(
        "scripts/dependencies.escript",
        ["check", "--lock", Lock, "--resolved", Resolved, "--profile", Profile],
        [{"REBAR_BASE_DIR", filename:dirname(Resolved)}]
    ).

guard(Path, Mode) ->
    run(
        "scripts/check_otp.escript",
        ["--pin-file", Path],
        [{"OPENDSC_OTP_MODE", atom_to_list(Mode)}]
    ).

run(Script, Args, Env) ->
    run(Script, Args, Env, []).

run(Script, Args, Env, Options) ->
    Timeout =
        case filename:basename(Script) of
            "dependencies.escript" -> 600000;
            "check_otp.escript" -> 180000;
            _ -> 60000
        end,
    Executable = os:find_executable("escript"),
    ?assertNotEqual(false, Executable),
    run_attempt(Executable, Script, Args, Env, Options, Timeout, 2).

run_attempt(Executable, Script, Args, Env, Options, Timeout, Retries) ->
    Port = open_port(
        {spawn_executable, Executable},
        [
            binary,
            exit_status,
            stderr_to_stdout,
            use_stdio,
            {args, [Script | Args]},
            {env, [{"ERL_FLAGS", "+S 1:1 +A 0"} | Env]}
        ] ++ Options
    ),
    try collect(Port, [], erlang:monotonic_time(millisecond) + Timeout) of
        Result ->
            case {os:type(), Result, Retries} of
                {{win32, _}, {-1073741502, _}, Remaining} when Remaining > 0 ->
                    io:format(
                        standard_error,
                        "Retrying ~ts after Windows child VM initialization failure (~B retries remain)~n",
                        [Script, Remaining]
                    ),
                    timer:sleep(1000),
                    run_attempt(Executable, Script, Args, Env, Options, Timeout, Remaining - 1);
                _ ->
                    Result
            end
    catch
        error:{tooling_command_timeout, Output} ->
            error({tooling_command_timeout, Script, Args, Output})
    end.

collect(Port, Acc) ->
    collect(Port, Acc, erlang:monotonic_time(millisecond) + 10000).

collect(Port, Acc, Deadline) ->
    Remaining = max(0, Deadline - erlang:monotonic_time(millisecond)),
    receive
        {Port, {data, Data}} -> collect(Port, [Data | Acc], Deadline);
        {Port, {exit_status, Status}} -> {Status, iolist_to_binary(lists:reverse(Acc))}
    after Remaining ->
        port_close(Port),
        error({tooling_command_timeout, iolist_to_binary(lists:reverse(Acc))})
    end.

with_terms(Term, Fun) ->
    with_file(iolist_to_binary(io_lib:format("~tp.~n", [Term])), Fun).

with_file(Content, Fun) ->
    Base =
        case os:getenv("REBAR_BASE_DIR") of
            false -> "_build";
            Value -> Value
        end,
    Path = fixture_file(Base, Content, 3),
    try
        Fun(filename:absname(Path))
    after
        ok = file:delete(Path)
    end.

fixture_file(Base, Content, Attempts) when Attempts > 0 ->
    Name = os:getpid() ++ "-" ++ binary_to_list(hex(crypto:strong_rand_bytes(16))),
    Path = filename:join([Base, "tooling-fixtures", Name ++ ".config"]),
    ok = filelib:ensure_dir(Path),
    case file:write_file(Path, Content, [exclusive]) of
        ok -> Path;
        {error, eexist} -> fixture_file(Base, Content, Attempts - 1);
        {error, Reason} -> error({fixture_create_failed, Path, Reason})
    end;
fixture_file(_, _, 0) ->
    error(fixture_reservation_failed).

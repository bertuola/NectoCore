-module(opendsc_tool_inventory_tests).
-include_lib("eunit/include/eunit.hrl").

embedded_inventory_test_() ->
    {timeout, 300, fun embedded_inventory/0}.

management_bootstrap_lock_test() ->
    inventory_subject(fun(_) ->
        {ok, [Lock]} = file:consult("config/tooling.lock"),
        Management = maps:get(management, Lock),
        ?assertEqual(ok, opendsc_inventory_subject:management_lock(Management)),
        Bootstrap = maps:get(hex_bootstrap, Management),
        ?assertThrow(
            {dependency_error, 2, _},
            opendsc_inventory_subject:management_lock(
                Management#{hex_bootstrap => Bootstrap#{source_revision => "invalid"}}
            )
        )
    end).

package_alias_resolution_test() ->
    inventory_subject(fun(Root) ->
        Alias = opendsc_inventory_subject:native_package(
            {<<"hpack">>, {pkg, <<"hpack_erl">>, <<"0.3.0">>}, 3}
        ),
        ?assertMatch(#{name := hpack, package_name := <<"hpack_erl">>, version := "0.3.0"}, Alias),
        Metadata = filename:join(Root, "hex_metadata.config"),
        ok = file:write_file(Metadata, [
            "{<<\"name\">>,<<\"ts_chatterbox\">>}.\n",
            "{<<\"version\">>,<<\"0.16.0\">>}.\n",
            "{<<\"requirements\">>,[{<<\"hpack_erl\">>,",
            "[{<<\"optional\">>,false}]}]}.\n"
        ]),
        try
            ?assertEqual(
                [hpack],
                opendsc_inventory_subject:package_dependencies(
                    Root, [Alias]
                )
            )
        after
            ok = file:delete(Metadata)
        end,
        Management = #{
            packages => [
                #{
                    name => hpack,
                    version => "0.3.0",
                    checksum => lists:duplicate(64, $a),
                    scope => runtime
                },
                #{
                    name => chatterbox,
                    version => "0.16.0",
                    checksum => lists:duplicate(64, $b),
                    scope => runtime
                }
            ]
        },
        Rows = [
            #{
                <<"name">> => <<"hpack">>,
                <<"package">> => <<"hpack_erl">>,
                <<"version">> => <<"0.3.0">>,
                <<"dependencies">> => []
            },
            #{
                <<"name">> => <<"chatterbox">>,
                <<"package">> => <<"ts_chatterbox">>,
                <<"version">> => <<"0.16.0">>,
                <<"dependencies">> => [<<"hpack">>]
            }
        ],
        Components = opendsc_inventory_subject:management_components(
            Management, #{<<"packages">> => Rows}
        ),
        [Chatterbox] = [C || C = #{name := <<"chatterbox">>} <- Components],
        ?assertEqual(<<"ts_chatterbox">>, maps:get(hex_package, Chatterbox)),
        ?assertEqual([{hex, <<"hpack">>, <<"0.3.0">>}], maps:get(dependencies, Chatterbox)),
        ?assertEqual(
            {"17.1.1", [{opentelemetry, "1.7.0"}, {opendsc, "0.1.0"}]},
            opendsc_inventory_subject:release_manifest(
                {release, {"opendsc", "0.1.0"}, {erts, "17.1.1"}, [
                    {opentelemetry, "1.7.0", temporary}, {opendsc, "0.1.0"}
                ]},
                "0.1.0"
            )
        ),
        ?assertThrow(
            {dependency_error, 2, _},
            opendsc_inventory_subject:release_manifest(
                {release, {"opendsc", "0.1.0"}, {erts, "17.1.1"}, [
                    {opentelemetry, "1.7.0", invalid}
                ]},
                "0.1.0"
            )
        )
    end).

validator_source_test_() ->
    {timeout, 120, fun() -> inventory_subject(fun validator_source_contract/1) end}.

validator_recipe_test_() ->
    {timeout, 120, fun() -> inventory_subject(fun validator_recipe_contract/1) end}.

recipe_cli_test_() ->
    [
        {
            atom_to_list(Case),
            {timeout, 300, fun() ->
                inventory_subject(fun(Root) ->
                    Output = filename:join(Root, "existing.json"),
                    Before = <<"preserve existing output">>,
                    ok = file:write_file(Output, Before),
                    try
                        cli_recipe_contract(Root, Output, Before, Case)
                    after
                        delete_optional(Output)
                    end
                end)
            end}
        }
     || Case <- [recipe_drift, native_lock_drift, missing_native_lock]
    ].

rebar_inventory_test_() ->
    {timeout, 120, fun() ->
        inventory_subject(fun(Root) ->
            rebar_contract(Root),
            actual_rebar_contract()
        end)
    end}.

resolved_graph_test_() ->
    {timeout, 120, fun() ->
        inventory_subject(fun(_) ->
            {ok, [Lock]} = file:consult("config/tooling.lock"),
            resolved_graph_contract(
                opendsc_inventory_subject:tool_inventories(Lock, base_dir())
            )
        end)
    end}.

native_alias_reconciliation_test_() ->
    {timeout, 120, fun() ->
        inventory_subject(fun(Root) ->
            Path = filename:join(Root, "alias.xml"),
            Hash = binary:copy(<<"1">>, 64),
            Component = fun(Name) ->
                [
                    "<component type=\"library\" bom-ref=\"ref_component_",
                    Name,
                    "\"><name>",
                    Name,
                    "</name><version>1.0.0</version><purl>pkg:hex/",
                    Name,
                    "@1.0.0</purl><hashes><hash alg=\"SHA-256\">",
                    Hash,
                    "</hash></hashes></component>"
                ]
            end,
            Xml = fun(Components, Child) ->
                iolist_to_binary([
                    "<bom version=\"1\" xmlns=\"http://cyclonedx.org/schema/bom/1.4\"><components>",
                    [Component(Name) || Name <- Components],
                    "</components><dependencies>",
                    [
                        [
                            "<dependency ref=\"ref_component_",
                            Name,
                            "\">",
                            case Name of
                                <<"parent">> -> ["<dependency ref=\"ref_component_", Child, "\"/>"];
                                _ -> []
                            end,
                            "</dependency>"
                        ]
                     || Name <- Components
                    ],
                    "</dependencies></bom>"
                ])
            end,
            Alias = #{
                source => hex,
                name => <<"application">>,
                hex_package => <<"package">>,
                version => <<"1.0.0">>,
                integrity => <<"sha256:", Hash/binary>>,
                groups => [runtime],
                dependencies => []
            },
            Parent = #{
                source => hex,
                name => <<"parent">>,
                version => <<"1.0.0">>,
                integrity => <<"sha256:", Hash/binary>>,
                groups => [runtime],
                dependencies => [{hex, <<"application">>, <<"1.0.0">>}]
            },
            Graph = fun(Cs) ->
                #{
                    components => Cs,
                    native_profiles => #{
                        default => [component_id(C) || C <- Cs],
                        test => [component_id(C) || C <- Cs]
                    }
                }
            end,
            ?assertThrow(
                {dependency_error, 1, _},
                opendsc_inventory_subject:native_reference(
                    <<"ref_component_application">>,
                    [
                        #{
                            ref => <<"ref_component_application">>,
                            purl => <<"pkg:hex/application@1.0.0">>
                        },
                        #{
                            ref => <<"ref_component_package">>,
                            purl => <<"pkg:hex/package@1.0.0">>
                        }
                    ],
                    [Alias]
                )
            ),
            try
                ok = file:write_file(Path, Xml([<<"package">>, <<"parent">>], <<"application">>)),
                Native = opendsc_inventory_subject:reconcile_native(
                    Graph([Alias, Parent]), Path, Path
                ),
                ?assertEqual(2, map_size(maps:get(native, Native))),
                ?assertThrow(
                    {dependency_error, 1, _},
                    opendsc_inventory_subject:reconcile_native(Graph([Parent]), Path, Path)
                ),
                ?assertThrow(
                    {dependency_error, 1, _},
                    opendsc_inventory_subject:reconcile_native(
                        Graph([Alias, Parent#{dependencies => []}]), Path, Path
                    )
                ),
                Conflicting = Alias#{hex_package => <<"application">>},
                ok = file:write_file(
                    Path,
                    Xml(
                        [<<"package">>, <<"application">>, <<"parent">>], <<"application">>
                    )
                ),
                ?assertThrow(
                    {dependency_error, 1, _},
                    opendsc_inventory_subject:reconcile_native(
                        Graph([Alias, Conflicting, Parent]), Path, Path
                    )
                )
            after
                ok = file:delete(Path)
            end
        end)
    end}.

rebar_cli_test_() ->
    [
        {
            atom_to_list(Case),
            {timeout, 300, fun() ->
                inventory_subject(fun(Root) -> rebar_cli_contract(Root, Case) end)
            end}
        }
     || Case <- [executable_drift, missing_lock, missing_pins]
    ].

rebar_cli_contract(Root, Case) ->
    Config = filename:join(Root, "config"),
    ok = file:make_dir(Config),
    LockFile = filename:join(Config, "tooling.lock"),
    PinsFile = filename:join(Root, ".tool-versions"),
    Output = filename:join(Root, "existing.json"),
    Audit = filename:join(Root, "audit.json"),
    Git = filename:join(Root, ".git"),
    GitMetadata = filename:join(Root, "git-metadata"),
    {ok, [Lock]} = file:consult("config/tooling.lock"),
    Rebar = maps:get(rebar, Lock),
    Save = fun(L) -> file:write_file(LockFile, io_lib:format("~tp.~n", [L])) end,
    try
        {ok, _} = file:copy(".tool-versions", PinsFile),
        git_fixture(Root, GitMetadata),
        ok = file:write_file(Output, <<"preserve existing output">>),
        case Case of
            executable_drift ->
                ok = Save(Lock#{rebar => Rebar#{sha256 => binary_to_list(binary:copy(<<"0">>, 64))}}),
                shared_cli_failure(Root, Output, Audit, [], 1, <<"Rebar3 executable digest">>);
            missing_lock ->
                ok = Save(maps:remove(rebar, Lock)),
                shared_cli_failure(
                    Root,
                    Output,
                    Audit,
                    [],
                    2,
                    <<"Missing required option/field rebar">>
                );
            missing_pins ->
                ok = Save(Lock),
                ok = file:delete(PinsFile),
                shared_cli_failure(Root, Output, Audit, [], 2, <<"Cannot read">>)
        end
    after
        lists:foreach(fun delete_optional/1, [LockFile, PinsFile, Output, Audit]),
        delete_optional(Git),
        remove_tree(GitMetadata),
        ok = file:del_dir(Config)
    end.

embedded_inventory() ->
    inventory_subject(fun(Root) ->
        dotnet_contract(),
        actual_tools(Root)
    end).

inventory_subject(Contract) ->
    Root = filename:absname(
        filename:join([
            base_dir(),
            "tool-inventory-tests",
            os:getpid() ++ "-" ++
                binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16), lowercase))
        ])
    ),
    Source = filename:join(Root, "opendsc_inventory_subject.erl"),
    ok = filelib:ensure_dir(filename:join(filename:dirname(Root), "owner")),
    ok = file:make_dir(Root),
    try
        {ok, Script} = file:read_file("scripts/dependencies.escript"),
        [_Header, Body] = binary:split(Script, <<"\n">>),
        Subject = binary:replace(
            Body,
            <<"-mode(compile).">>,
            <<
                "-module(opendsc_inventory_subject).\n"
                "-export([tool_inventories/2, dotnet_manifest/1, validate_graph/2, tool_lock/2, "
                "validator_recipe/3, reconcile_validator/2, resolved_inventory/1, bom/2, "
                "rebar_inventory/2, rebar_lock/1, validator_source_files/3, file_digests/1, "
                "capture_tool/2, options/1, validator_build_graph/3, native_package/1, "
                "package_dependencies/2, management_components/2, management_lock/1, release_manifest/2, "
                "management_mix_inventory/0, reconcile_native/3, native_reference/3])."
            >>
        ),
        ok = file:write_file(Source, Subject),
        {ok, Module, Beam} = compile:file(Source, [binary, return_errors, nowarn_unused_function]),
        {module, Module} = code:load_binary(Module, Source, Beam),
        try
            Contract(Root)
        after
            code:delete(Module),
            code:purge(Module)
        end
    after
        ok = file:delete(Source),
        ok = file:del_dir(Root)
    end.

validator_source_contract(Root) ->
    Source = filename:join(Root, "source"),
    Project = filename:join([Source, "src", "cyclonedx", "cyclonedx.csproj"]),
    Code = filename:join(Source, "example.cs"),
    Archive = filename:join(Root, "sdk.archive"),
    ok = filelib:ensure_dir(Project),
    Original =
        <<"<PackageReference Include=\"System.Security.Cryptography.Xml\" Version=\"10.0.10\" />\n">>,
    Patched = binary:replace(Original, <<"10.0.10">>, <<"10.0.14">>),
    ok = file:write_file(Project, Original),
    ok = file:write_file(Code, <<"class Example {}\n">>),
    Git = fun(Args) ->
        {0, Output} = opendsc_inventory_subject:capture_tool(os:find_executable("git"), [
            "-c",
            "user.name=OpenDSC test",
            "-c",
            "user.email=test@example.invalid",
            "-c",
            "core.autocrlf=false",
            "-c",
            "commit.gpgsign=false",
            "-c",
            "core.hooksPath=" ++ filename:join(Root, "no-hooks"),
            "-C",
            Source
            | Args
        ]),
        string:trim(Output)
    end,
    try
        _ = Git(["init"]),
        _ = Git(["add", "--", "."]),
        _ = Git([
            "commit",
            "-m",
            "fixture source\n\nCo-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>"
        ]),
        Revision = Git(["rev-parse", "HEAD"]),
        Run = fun() ->
            opendsc_inventory_subject:validator_source_files(Source, Revision, "10.0.14")
        end,
        ?assertThrow({dependency_error, 1, _}, Run()),
        ok = file:write_file(Project, Patched),
        Files = Run(),
        ?assertEqual(2, length(Files)),
        ok = file:write_file(Code, <<"class Changed {}\n">>),
        ?assertThrow({dependency_error, 1, _}, Run()),
        ok = file:write_file(Code, <<"class Example {}\n">>),
        Extra = filename:join(Source, "injected.cs"),
        ok = file:write_file(Extra, <<"class Injected {}\n">>),
        ?assertThrow({dependency_error, 1, _}, Run()),
        ok = file:delete(Extra),
        ?assertEqual(Files, Run()),
        NestedExtra = filename:join([
            Source, "src", "cyclonedx", "nested", "obj", "injected.cs"
        ]),
        ok = filelib:ensure_dir(NestedExtra),
        ok = file:write_file(NestedExtra, <<"class Injected {}\n">>),
        ?assertThrow({dependency_error, 1, _}, Run()),
        ok = file:delete(NestedExtra),
        ?assertEqual(Files, Run()),
        Bytes = binary:copy(<<"SDK archive streaming digest fixture">>, 50000),
        ok = file:write_file(Archive, Bytes),
        ?assertEqual(
            {
                binary:encode_hex(crypto:hash(sha256, Bytes), lowercase),
                binary:encode_hex(crypto:hash(sha512, Bytes), lowercase),
                byte_size(Bytes)
            },
            opendsc_inventory_subject:file_digests(Archive)
        ),
        validator_retained_contract(Root, Source, Revision, Archive, Patched),
        {tools, Options} = opendsc_inventory_subject:options([
            "tools", "--output", "out", "--validator-work", Source, "--sdk-archive", Archive
        ]),
        ?assertEqual(Source, maps:get(validator_work, Options)),
        lists:foreach(
            fun(Args) ->
                ?assertThrow({dependency_error, 2, _}, opendsc_inventory_subject:options(Args))
            end,
            [
                ["tools", "--output", "out", "--validator-work", Source],
                ["tools", "--output", "out", "--sdk-archive", Archive],
                [
                    "check",
                    "--lock",
                    "a",
                    "--resolved",
                    "b",
                    "--validator-work",
                    Source,
                    "--sdk-archive",
                    Archive
                ]
            ]
        )
    after
        delete_optional(Archive),
        lists:foreach(fun delete_optional/1, [
            filename:join(Root, N)
         || N <- [
                "recipe.config", "packages.lock.json", "build-provenance.json"
            ]
        ]),
        case filelib:is_dir(filename:join(Root, "publish")) of
            true -> ok = file:del_dir_r(filename:join(Root, "publish"));
            false -> ok
        end,
        ok = filelib:fold_files(
            filename:join(Source, ".git"),
            ".*",
            true,
            fun(Path, ok) -> file:change_mode(Path, 8#644) end,
            ok
        ),
        ok = file:del_dir_r(Source)
    end.

validator_retained_contract(Root, Source, Revision, Archive, ProjectBytes) ->
    {Platform, Target, Name} =
        case os:type() of
            {win32, _} -> {windows_amd64, "win-x64", "cyclonedx.exe"};
            {unix, linux} -> {linux_amd64, "linux-x64", "cyclonedx"}
        end,
    Hash = fun(B) -> binary:encode_hex(crypto:hash(sha256, B), lowercase) end,
    {_, Sha512, _} = opendsc_inventory_subject:file_digests(Archive),
    NativePath = filename:join(Root, "packages.lock.json"),
    NativeBytes = iolist_to_binary(
        json:encode(#{
            <<"version">> => 1,
            <<"dependencies">> => #{
                <<"net10.0">> => #{}, list_to_binary("net10.0/" ++ Target) => #{}
            }
        })
    ),
    ok = file:write_file(NativePath, NativeBytes),
    Url = "https://example.invalid/sdk",
    Config = #{
        format => 1,
        repository => "https://example.invalid/source.git",
        revision => binary_to_list(Revision),
        version => "0.33.1",
        sdk => "10.0.403",
        sdk_source_repository => "https://github.com/example/sdk.git",
        sdk_source_revision => "5a2162bea6845eabc1fc721624a43568c65db3b1",
        sdk_source_ref => "v10.0.403",
        runtime_version => "10.0.14",
        cryptography_xml => "10.0.14",
        package_source => "https://example.invalid/nuget",
        locks => #{
            Target => #{path => "packages.lock.json", sha256 => binary_to_list(Hash(NativeBytes))}
        },
        sdks => #{Target => #{url => Url, sha512 => binary_to_list(Sha512)}}
    },
    ConfigBytes = iolist_to_binary(io_lib:format("~tp.~n", [Config])),
    RecipePath = filename:join(Root, "recipe.config"),
    ok = file:write_file(RecipePath, ConfigBytes),
    Binary = filename:join([Root, "publish", Name]),
    ok = filelib:ensure_dir(Binary),
    AssetBytes = <<"synthetic validator asset">>,
    ok = file:write_file(Binary, AssetBytes),
    GeneratedObject = filename:join([Source, "src", "cyclonedx", "obj", "project.assets.json"]),
    GeneratedBinary = filename:join([
        Source, "src", "cyclonedx", "bin", "Release", Target, "cyclonedx.dll"
    ]),
    GeneratedObjectBytes = <<"{\"version\":3}\n">>,
    GeneratedBinaryBytes = <<"synthetic generated output">>,
    ok = filelib:ensure_dir(GeneratedObject),
    ok = filelib:ensure_dir(GeneratedBinary),
    ok = file:write_file(GeneratedObject, GeneratedObjectBytes),
    ok = file:write_file(GeneratedBinary, GeneratedBinaryBytes),
    GeneratedManifest = lists:sort([
        #{
            <<"path">> => list_to_binary(
                string:join(
                    ["obj", "project.assets.json"], "/"
                )
            ),
            <<"sha256">> => Hash(GeneratedObjectBytes)
        },
        #{
            <<"path">> => list_to_binary(
                string:join(
                    ["bin", "Release", Target, "cyclonedx.dll"], "/"
                )
            ),
            <<"sha256">> => Hash(GeneratedBinaryBytes)
        }
    ]),
    Tool = #{
        version => "0.33.1",
        source_revision => binary_to_list(Revision),
        recipe => RecipePath,
        recipe_sha256 => binary_to_list(Hash(ConfigBytes)),
        nonembedded_packages => [],
        assets => [#{platform => Platform, sha256 => binary_to_list(Hash(AssetBytes))}]
    },
    {ok, BuilderBytes} = file:read_file("scripts/build_validator.escript"),
    {0, Patch} = opendsc_inventory_subject:capture_tool(os:find_executable("git"), [
        "--no-replace-objects", "-C", Source, "diff", "--", "src/cyclonedx/cyclonedx.csproj"
    ]),
    Receipt = #{
        <<"scope">> => <<"validator-candidate-not-complete-release">>,
        <<"source_repository">> => list_to_binary(maps:get(repository, Config)),
        <<"source_revision">> => Revision,
        <<"recipe_digest">> => Hash(ConfigBytes),
        <<"builder_digest">> => Hash(BuilderBytes),
        <<"package_lock_digest">> => Hash(NativeBytes),
        <<"sdk_version">> => <<"10.0.403">>,
        <<"sdk_archive_digest">> => Sha512,
        <<"sdk_archive_url">> => list_to_binary(Url),
        <<"sdk_host">> => list_to_binary(Target),
        <<"target">> => list_to_binary(Target),
        <<"runtime_version">> => <<"10.0.14">>,
        <<"asset_digest">> => Hash(AssetBytes),
        <<"asset_path">> => list_to_binary(Binary),
        <<"generated_output_manifest">> => GeneratedManifest,
        <<"source_project_digest">> => Hash(ProjectBytes),
        <<"source_patch">> => Patch
    },
    ReceiptPath = filename:join(Root, "build-provenance.json"),
    Save = fun(R) -> file:write_file(ReceiptPath, json:encode(R)) end,
    ok = Save(Receipt),
    RootC = #{
        source => {bundled, <<"validator:", (atom_to_binary(Platform))/binary>>},
        name => <<"cyclonedx">>,
        version => <<"0.33.1">>,
        integrity => <<"sha256:", (Hash(AssetBytes))/binary>>,
        groups => [build],
        shipped => false,
        dependencies => [],
        evidence => <<"fixture">>
    },
    Graph = #{profile => test, components => [RootC], native => #{}},
    Run = fun() ->
        opendsc_inventory_subject:validator_build_graph(
            Graph,
            #{validator_work => Root, sdk_archive => Archive},
            Tool
        )
    end,
    Result = Run(),
    ?assertEqual(3, length(maps:get(components, Result))),
    [RootResult] = [C || C <- maps:get(components, Result), maps:get(name, C) =:= <<"cyclonedx">>],
    ?assertEqual(2, length(maps:get(dependencies, RootResult))),
    [SdkResult] = [
        C
     || C <- maps:get(components, Result), maps:get(name, C) =:= <<"dotnet-sdk">>
    ],
    ?assertEqual(
        <<"https://github.com/example/sdk.git">>,
        maps:get(source_repository, SdkResult)
    ),
    ?assertEqual(
        <<"5a2162bea6845eabc1fc721624a43568c65db3b1">>,
        maps:get(source_revision, SdkResult)
    ),
    ?assertEqual(<<"v10.0.403">>, maps:get(source_ref, SdkResult)),
    ?assert(
        lists:all(
            fun(C) ->
                case maps:get(source, C) of
                    {bundled, <<"validator-build:", Context/binary>>} ->
                        binary:match(Context, Revision) =/= nomatch;
                    _ ->
                        C =:= RootResult
                end
            end,
            maps:get(components, Result)
        )
    ),
    [SourceResult] = [
        C
     || C <- maps:get(components, Result), maps:get(name, C) =:= <<"cyclonedx-cli-source">>
    ],
    ?assertEqual(<<"2">>, maps:get(generated_build_file_count, SourceResult)),
    ?assertEqual(
        <<"retained-receipt-file-consistency-not-attested-build-provenance">>,
        maps:get(generated_build_files_scope, SourceResult)
    ),
    ?assertEqual(
        iolist_to_binary(json:encode(GeneratedManifest)),
        maps:get(generated_build_manifest, SourceResult)
    ),
    ?assert(
        lists:all(
            fun(C) -> maps:get(shipped, C) =:= false end,
            maps:get(components, Result)
        )
    ),
    Bom = opendsc_inventory_subject:bom(Result, #{}),
    ?assertEqual(3, length(maps:get(<<"components">>, Bom))),
    [BomSdk] = [
        C
     || C <- maps:get(<<"components">>, Bom),
        maps:get(<<"name">>, C) =:= <<"dotnet-sdk">>
    ],
    SdkProperties = maps:get(<<"properties">>, BomSdk),
    lists:foreach(
        fun({PropertyName, Value}) ->
            ?assert(
                lists:member(
                    #{<<"name">> => PropertyName, <<"value">> => Value}, SdkProperties
                )
            )
        end,
        [
            {<<"opendsc:source_repository">>, <<"https://github.com/example/sdk.git">>},
            {<<"opendsc:source_ref">>, <<"v10.0.403">>},
            {<<"opendsc:source_revision">>, <<"5a2162bea6845eabc1fc721624a43568c65db3b1">>}
        ]
    ),
    [BomSource] = [
        C
     || C <- maps:get(<<"components">>, Bom),
        maps:get(<<"name">>, C) =:= <<"cyclonedx-cli-source">>
    ],
    BomProperties = maps:get(<<"properties">>, BomSource),
    ?assert(
        lists:member(
            #{
                <<"name">> => <<"opendsc:generated_build_file_count">>,
                <<"value">> => <<"2">>
            },
            BomProperties
        )
    ),
    ?assert(
        lists:member(
            #{
                <<"name">> => <<"opendsc:generated_build_manifest">>,
                <<"value">> => iolist_to_binary(json:encode(GeneratedManifest))
            },
            BomProperties
        )
    ),
    ?assert(
        lists:member(
            #{
                <<"name">> => <<"opendsc:generated_build_files_scope">>,
                <<"value">> =>
                    <<"retained-receipt-file-consistency-not-attested-build-provenance">>
            },
            BomProperties
        )
    ),
    lists:foreach(
        fun(Key) ->
            Drift =
                case Key of
                    <<"source_patch">> -> <<"drift">>;
                    <<"asset_path">> -> list_to_binary(filename:join(Root, "wrong-asset"));
                    <<"sdk_archive_digest">> -> binary:copy(<<"0">>, 128);
                    _ -> binary:copy(<<"0">>, 64)
                end,
            ok = Save(Receipt#{Key => Drift}),
            ?assertThrow({dependency_error, 1, _}, Run())
        end,
        [
            <<"builder_digest">>,
            <<"source_patch">>,
            <<"source_project_digest">>,
            <<"sdk_archive_digest">>,
            <<"asset_path">>
        ]
    ),
    lists:foreach(
        fun(Bad) ->
            ok = Save(Bad),
            ?assertThrow({dependency_error, 2, _}, Run())
        end,
        [
            maps:remove(<<"builder_digest">>, Receipt),
            Receipt#{<<"builder_digest">> => <<"invalid">>},
            Receipt#{<<"source_patch">> => []},
            Receipt#{<<"asset_digest">> => false},
            Receipt#{<<"asset_path">> => <<"relative-asset">>},
            maps:remove(<<"generated_output_manifest">>, Receipt),
            Receipt#{<<"generated_output_manifest">> => [#{<<"path">> => <<"../escape">>}]}
        ]
    ),
    ok = Save(Receipt),
    ok = file:write_file(GeneratedObject, <<"changed generated object">>),
    ?assertThrow({dependency_error, 1, _}, Run()),
    ok = file:write_file(GeneratedObject, GeneratedObjectBytes),
    AddedOutput = filename:join([Source, "src", "cyclonedx", "obj", "extra.cache"]),
    ok = file:write_file(AddedOutput, <<"unreceipted generated output">>),
    ?assertThrow({dependency_error, 1, _}, Run()),
    ok = file:delete(AddedOutput),
    {ok, OriginalArchive} = file:read_file(Archive),
    ok = file:write_file(Archive, <<"archive drift">>),
    ?assertThrow({dependency_error, 1, _}, Run()),
    ok = file:write_file(Archive, OriginalArchive),
    ok = file:write_file(Binary, <<"binary drift">>),
    ?assertThrow({dependency_error, 1, _}, Run()),
    ok = file:write_file(Binary, AssetBytes),
    ok = file:delete(ReceiptPath),
    ?assertThrow({dependency_error, 2, _}, Run()),
    ok = Save(Receipt),
    ?assertEqual(Result, Run()).

rebar_contract(Root) ->
    Script = filename:join(Root, "rebar3"),
    Launcher = Script ++ ".cmd",
    Apps = [
        {rebar, "3.28.0", [kernel, stdlib, helper, crypto]},
        {helper, "1.0.0", [kernel, stdlib]}
    ],
    Entries = [
        {
            atom_to_list(N) ++ "/ebin/" ++ atom_to_list(N) ++ ".app",
            iolist_to_binary(
                io_lib:format(
                    "~tp.~n",
                    [{application, N, [{vsn, V}, {applications, Ds}]}]
                )
            )
        }
     || {N, V, Ds} <- Apps
    ],
    {ok, {_, Archive}} = zip:create("rebar.zip", Entries, [memory]),
    ok = escript:create(Script, [shebang, {archive, Archive}]),
    {ok, Bytes} = file:read_file(Script),
    Wrapper = <<
        "@echo off\r\nsetlocal\r\nset rebarscript=%~f0\r\n"
        "escript.exe \"%rebarscript:.cmd=%\" %*\r\n"
    >>,
    Lock = #{
        version => "3.28.0",
        sha256 => digest_bytes(Bytes),
        windows_launcher_sha256 => digest_bytes(Wrapper),
        source_repository => "https://github.com/erlang/rebar3.git",
        source_ref => "3.28.0",
        source_revision => "183065cc3f7ec5a9d9d4936f7e1df6246178df40",
        otp_applications => [kernel, stdlib, crypto],
        components => [
            #{name => N, version => V, dependencies => Ds}
         || {N, V, Ds} <- Apps
        ]
    },
    Run = fun() -> opendsc_inventory_subject:rebar_inventory(Lock, Script) end,
    try
        Cs = Run(),
        ?assertEqual(2, length(Cs)),
        ?assertEqual(
            ok,
            opendsc_inventory_subject:validate_graph(
                #{profile => test, components => Cs}, test
            )
        ),
        [Rebar] = [C || C <- Cs, maps:get(name, C) =:= <<"rebar">>],
        ?assertEqual(1, length(maps:get(dependencies, Rebar))),
        ?assertEqual(<<"crypto,kernel,stdlib">>, maps:get(external_otp_applications, Rebar)),
        ?assert(
            lists:all(
                fun(C) ->
                    maps:get(shipped, C) =:= false andalso
                        lists:sort(maps:get(groups, C)) =:= [build, documentation, test]
                end,
                Cs
            )
        ),
        ok = file:write_file(Launcher, Wrapper),
        ?assertEqual(Cs, opendsc_inventory_subject:rebar_inventory(Lock, Launcher)),
        ok = file:write_file(Launcher, <<"unreviewed wrapper">>),
        ?assertThrow(
            {dependency_error, 1, _},
            opendsc_inventory_subject:rebar_inventory(Lock, Launcher)
        ),
        ok = file:write_file(Script, <<Bytes/binary, "changed">>),
        ?assertThrow({dependency_error, 1, _}, Run()),
        ok = file:write_file(Script, Bytes),
        [First, Last] = maps:get(components, Lock),
        ?assertThrow(
            {dependency_error, 1, _},
            opendsc_inventory_subject:rebar_inventory(
                Lock#{
                    version => "3.27.0",
                    source_ref => "3.27.0",
                    components =>
                        [First#{version => "3.27.0"}, Last]
                },
                Script
            )
        ),
        ?assertThrow(
            {dependency_error, 1, _},
            opendsc_inventory_subject:rebar_inventory(
                Lock#{components => [First#{dependencies => [kernel, helper, crypto]}, Last]},
                Script
            )
        ),
        lists:foreach(
            fun(Bad) ->
                ?assertThrow(
                    {dependency_error, 2, _},
                    opendsc_inventory_subject:rebar_lock(Bad)
                )
            end,
            [
                maps:remove(sha256, Lock),
                Lock#{components => [First, First]},
                Lock#{components => [First#{dependencies => [unresolved]}, Last]},
                Lock#{sha256 => "bad"},
                Lock#{source_repository => "https://example.invalid/rebar3.git"},
                Lock#{source_ref => "3.27.0"},
                Lock#{source_revision => "bad"},
                Lock#{components => [First#{version => "latest"}, Last]}
            ]
        ),
        ok = file:delete(Script),
        ?assertThrow({dependency_error, 2, _}, Run())
    after
        delete_optional(Script),
        delete_optional(Launcher)
    end.

digest_bytes(Bytes) ->
    binary_to_list(binary:encode_hex(crypto:hash(sha256, Bytes), lowercase)).

actual_rebar_contract() ->
    {ok, [Lock]} = file:consult("config/tooling.lock"),
    Cs = opendsc_inventory_subject:rebar_inventory(
        maps:get(rebar, Lock), os:find_executable("rebar3")
    ),
    ?assertEqual(10, length(Cs)),
    ?assert(
        lists:all(
            fun(C) ->
                maps:get(source, C) =:= {bundled, <<"toolchain:rebar3">>} andalso
                    maps:get(shipped, C) =:= false andalso
                    maps:get(source_repository, C) =:=
                        <<"https://github.com/erlang/rebar3.git">> andalso
                    maps:get(source_revision, C) =:=
                        <<"183065cc3f7ec5a9d9d4936f7e1df6246178df40">> andalso
                    maps:get(attribution_scope, C) =:=
                        <<"reviewed-escript-bundle-and-source-tag-association-not-build-attestation">>
            end,
            Cs
        )
    ),
    ?assertEqual(
        ok,
        opendsc_inventory_subject:validate_graph(
            #{profile => test, components => Cs}, test
        )
    ),
    Bom = opendsc_inventory_subject:bom(
        #{profile => test, components => Cs, native => #{}}, #{resolved => fixture}
    ),
    ?assert(
        lists:all(
            fun(C) -> not maps:is_key(<<"purl">>, C) end,
            maps:get(<<"components">>, Bom)
        )
    ),
    [Rebar] = [
        C
     || C <- maps:get(<<"components">>, Bom),
        maps:get(<<"name">>, C) =:= <<"rebar">>
    ],
    Properties = maps:from_list([
        {maps:get(<<"name">>, P), maps:get(<<"value">>, P)}
     || P <- maps:get(<<"properties">>, Rebar)
    ]),
    ?assertEqual(<<"escript-archive">>, maps:get(<<"opendsc:integrity_scope">>, Properties)),
    ?assertEqual(
        <<"https://github.com/erlang/rebar3.git">>,
        maps:get(<<"opendsc:source_repository">>, Properties)
    ),
    ?assertEqual(
        <<"183065cc3f7ec5a9d9d4936f7e1df6246178df40">>,
        maps:get(<<"opendsc:source_revision">>, Properties)
    ),
    ?assertEqual(
        <<"reviewed-escript-bundle-and-source-tag-association-not-build-attestation">>,
        maps:get(<<"opendsc:attribution_scope">>, Properties)
    ),
    ?assertEqual(
        <<
            "common_test,compiler,crypto,dialyzer,edoc,eunit,inets,kernel,parsetools,"
            "public_key,sasl,snmp,ssh,stdlib,syntax_tools,tools"
        >>,
        maps:get(<<"opendsc:external_otp_applications">>, Properties)
    ).

dotnet_contract() ->
    Bin = dotnet_binary(),
    Parsed = opendsc_inventory_subject:dotnet_manifest(Bin),
    ?assertEqual(2, length(maps:get(files, Parsed))),
    ?assertEqual(
        <<"net10.0">>,
        maps:get(<<"tfm">>, maps:get(<<"runtimeOptions">>, maps:get(runtime, Parsed)))
    ),
    rejected(fun() -> opendsc_inventory_subject:dotnet_manifest(<<>>) end),
    rejected(fun() -> opendsc_inventory_subject:dotnet_manifest(<<Bin/binary, Bin/binary>>) end),
    rejected(fun() ->
        opendsc_inventory_subject:dotnet_manifest(binary:part(Bin, 0, byte_size(Bin) - 1))
    end),
    <<_:64, Rest/binary>> = Bin,
    rejected(fun() ->
        opendsc_inventory_subject:dotnet_manifest(<<16#ffffffffffffffff:64/little, Rest/binary>>)
    end),
    <<Header:64/little, _/binary>> = Bin,
    lists:foreach(
        fun({Offset, Value}) ->
            rejected(fun() ->
                opendsc_inventory_subject:dotnet_manifest(patch(Bin, Offset, Value))
            end)
        end,
        [
            {Header, <<9:32/little>>},
            {Header + 8, <<10001:32/little>>},
            {Header + 16, <<0:64>>}
        ]
    ),
    Compressed = opendsc_inventory_subject:dotnet_manifest(dotnet_binary(true)),
    ?assertEqual(maps:get(deps, Parsed), maps:get(deps, Compressed)),
    ?assertEqual(maps:get(runtime, Parsed), maps:get(runtime, Compressed)).

patch(Bytes, Offset, Value) ->
    Size = byte_size(Value),
    <<Head:Offset/binary, _:Size/binary, Tail/binary>> = Bytes,
    <<Head/binary, Value/binary, Tail/binary>>.

dotnet_binary() ->
    dotnet_binary(false).

dotnet_binary(Compress) ->
    Deps = iolist_to_binary(
        json:encode(#{
            <<"runtimeTarget">> => #{<<"name">> => <<"net10.0/win-x64">>},
            <<"libraries">> => #{},
            <<"targets">> => #{<<"net10.0/win-x64">> => #{}}
        })
    ),
    Runtime = iolist_to_binary(
        json:encode(#{<<"runtimeOptions">> => #{<<"tfm">> => <<"net10.0">>}})
    ),
    Stored =
        case Compress of
            false ->
                Deps;
            true ->
                Z = zlib:open(),
                try
                    ok = zlib:deflateInit(Z, default, deflated, -15, 8, default),
                    Data = iolist_to_binary(zlib:deflate(Z, Deps, finish)),
                    ok = zlib:deflateEnd(Z),
                    Data
                after
                    zlib:close(Z)
                end
        end,
    CompressedSize =
        case Compress of
            false -> 0;
            true -> byte_size(Stored)
        end,
    DOffset = 40,
    ROffset = DOffset + byte_size(Stored),
    HeaderOffset = ROffset + byte_size(Runtime),
    <<HeaderOffset:64/little, (signature())/binary, Stored/binary, Runtime/binary, 6:32/little,
        0:32/little, 2:32/little, 3, "id1", DOffset:64/little, (byte_size(Deps)):64/little,
        ROffset:64/little, (byte_size(Runtime)):64/little, 0:64, DOffset:64/little,
        (byte_size(Deps)):64/little, CompressedSize:64/little, 3, 14, "tool.deps.json",
        ROffset:64/little, (byte_size(Runtime)):64/little, 0:64, 4, 23, "tool.runtimeconfig.json">>.

signature() ->
    binary:decode_hex(<<"8b1202b96a612038727b930214d7a03213f5b9e6efae3318ee3b2dce24b36aae">>).

validator_recipe_contract(Root) ->
    {ok, [Lock]} = file:consult("config/tooling.lock"),
    Tool = maps:get(validator, Lock),
    lists:foreach(
        fun(Platform) ->
            Recipe = opendsc_inventory_subject:validator_recipe(
                Tool, Platform, maps:get(recipe, Tool)
            ),
            ?assertEqual(18, map_size(maps:get(packages, Recipe))),
            Properties = maps:get(properties, Recipe),
            ?assertEqual(<<"10.0.403">>, maps:get(sdk_version, Properties)),
            ?assertEqual(
                <<"https://github.com/dotnet/dotnet.git">>,
                maps:get(sdk_source_repository, Properties)
            ),
            ?assertEqual(
                <<"5a2162bea6845eabc1fc721624a43568c65db3b1">>,
                maps:get(sdk_source_revision, Properties)
            ),
            ?assertEqual(<<"v10.0.403">>, maps:get(sdk_source_ref, Properties))
        end,
        [windows_amd64, linux_amd64]
    ),
    RecipePath = filename:join(Root, "recipe.config"),
    LockPath = filename:join(Root, "packages.lock.json"),
    {ok, [Config]} = file:consult(maps:get(recipe, Tool)),
    {ok, Native} = file:read_file("config/validator-linux-x64.packages.lock.json"),
    NativePin = maps:get("linux-x64", maps:get(locks, Config)),
    Fixture = Config#{
        locks => #{"linux-x64" => NativePin#{path => "packages.lock.json"}}
    },
    Save = fun(C, Bytes) ->
        ok = file:write_file(RecipePath, io_lib:format("~tp.~n", [C])),
        ok = file:write_file(LockPath, Bytes)
    end,
    FixtureTool = fun() ->
        {ok, Bytes} = file:read_file(RecipePath),
        Tool#{
            recipe_sha256 => binary_to_list(
                binary:encode_hex(crypto:hash(sha256, Bytes), lowercase)
            )
        }
    end,
    try
        Save(Fixture, Native),
        ?assertThrow(
            {dependency_error, 1, _},
            opendsc_inventory_subject:validator_recipe(Tool, linux_amd64, RecipePath)
        ),
        Recipe = opendsc_inventory_subject:validator_recipe(FixtureTool(), linux_amd64, RecipePath),
        lists:foreach(
            fun(Changed) ->
                Save(Changed, Native),
                ?assertThrow(
                    {dependency_error, 1, _},
                    opendsc_inventory_subject:validator_recipe(
                        FixtureTool(), linux_amd64, RecipePath
                    )
                )
            end,
            [Fixture#{revision => lists:duplicate(40, $a)}, Fixture#{version => "0.33.2"}]
        ),
        lists:foreach(
            fun(Changed) ->
                Save(Changed, Native),
                ?assertThrow(
                    {dependency_error, 2, _},
                    opendsc_inventory_subject:validator_recipe(
                        FixtureTool(), linux_amd64, RecipePath
                    )
                )
            end,
            [
                Fixture#{sdk_source_repository => "https://example.invalid/dotnet/dotnet.git"},
                Fixture#{sdk_source_ref => "v10.0.404"},
                Fixture#{sdk_source_revision => "not-a-commit"}
            ]
        ),
        Save(Fixture, <<"tampered">>),
        ?assertThrow(
            {dependency_error, 1, _},
            opendsc_inventory_subject:validator_recipe(FixtureTool(), linux_amd64, RecipePath)
        ),
        lists:foreach(
            fun(Bad) ->
                Pin = NativePin#{
                    path => "packages.lock.json",
                    sha256 => binary_to_list(binary:encode_hex(crypto:hash(sha256, Bad), lowercase))
                },
                Save(Fixture#{locks => #{"linux-x64" => Pin}}, Bad),
                ?assertThrow(
                    {dependency_error, 2, _},
                    opendsc_inventory_subject:validator_recipe(
                        FixtureTool(), linux_amd64, RecipePath
                    )
                )
            end,
            [<<"{\"version\":1,\"version\":1,\"dependencies\":{}}">>, <<"{} trailing">>]
        ),
        ?assertEqual(18, map_size(maps:get(packages, Recipe)))
    after
        ok = file:delete(RecipePath),
        ok = file:delete(LockPath)
    end.

actual_tools(Root) ->
    {ok, [Lock]} = file:consult("config/tooling.lock"),
    Validator = maps:get(validator, Lock),
    [First | _] = maps:get(assets, Validator),
    lists:foreach(
        fun(Invalid) ->
            ?assertThrow(
                {dependency_error, 2, _},
                opendsc_inventory_subject:tool_lock(Invalid, "validator")
            )
        end,
        [
            maps:remove(source_revision, Validator),
            maps:remove(recipe_sha256, Validator),
            Validator#{recipe_sha256 => "invalid"},
            Validator#{nonembedded_packages => ["Duplicate", "Duplicate"]},
            Validator#{source_revision => "main"},
            Validator#{assets => [First#{filename => "../outside"}]},
            Validator#{assets => [First#{url => "https://example.invalid/official-binary"}]}
        ]
    ),
    Cs = opendsc_inventory_subject:tool_inventories(Lock, base_dir()),
    Host =
        case os:type() of
            {win32, _} -> windows_amd64;
            {unix, linux} -> linux_amd64
        end,
    HostRecipe = opendsc_inventory_subject:validator_recipe(
        Validator, Host, maps:get(recipe, Validator)
    ),
    ?assertEqual(Cs, opendsc_inventory_subject:reconcile_validator(Cs, HostRecipe)),
    [Package | _] = [
        C
     || C <- Cs, maps:get(name, C) =:= <<"System.Security.Cryptography.Xml">>
    ],
    Replace = fun(C) -> [C | lists:delete(Package, Cs)] end,
    lists:foreach(
        fun(BadCs) ->
            ?assertThrow(
                {dependency_error, 1, _},
                opendsc_inventory_subject:reconcile_validator(BadCs, HostRecipe)
            )
        end,
        [
            lists:delete(Package, Cs),
            Replace(Package#{version => <<"10.0.10">>}),
            Replace(Package#{dependencies => []}),
            Replace(Package#{name => <<"Unknown.Package">>}),
            [
                case maps:get(name, C) =:= maps:get(runtime_name, HostRecipe) of
                    true -> C#{version => <<"10.0.13">>};
                    false -> C
                end
             || C <- Cs
            ]
        ]
    ),
    ?assertThrow(
        {dependency_error, 1, _},
        opendsc_inventory_subject:reconcile_validator(Cs, HostRecipe#{nonembedded => []})
    ),
    ?assertEqual(19, length(Cs)),
    [Project] = [C || C <- Cs, maps:get(name, C) =:= <<"cyclonedx">>],
    ?assertEqual(
        list_to_binary(maps:get(source_revision, Validator)), maps:get(source_revision, Project)
    ),
    ?assertEqual(<<"locked-build-recipe">>, maps:get(attribution_scope, Project)),
    ?assertEqual(17, length([C || C <- Cs, maps:is_key(nuget_content_hash, C)])),
    ?assertEqual(
        ok, opendsc_inventory_subject:validate_graph(#{profile => test, components => Cs}, test)
    ),
    ?assert(
        lists:all(
            fun(C) ->
                maps:get(shipped, C) =:= false andalso maps:get(groups, C) =:= [build]
            end,
            Cs
        )
    ),
    ?assert(
        lists:any(
            fun(C) ->
                maps:get(name, C) =:= <<"System.CommandLine">> andalso
                    maps:get(version, C) =:= <<"2.0.0-beta4.22272.1">>
            end,
            Cs
        )
    ),
    OutputPath = filename:join(Root, "tools.cdx.json"),
    ToolsDir = filename:join(Root, "tools"),
    ok = file:make_dir(ToolsDir),
    ?assertEqual(source_build, maps:get(acquisition, Validator)),
    ?assert(lists:all(fun(A) -> not maps:is_key(url, A) end, maps:get(assets, Validator))),
    Platform =
        case os:type() of
            {win32, _} -> windows_amd64;
            {unix, linux} -> linux_amd64
        end,
    [Asset] = [A || A <- maps:get(assets, Validator), maps:get(platform, A) =:= Platform],
    BadAsset = filename:join(ToolsDir, maps:get(filename, Asset)),
    try
        {Code, Details} = run(["tools", "--output", OutputPath], []),
        ?assertEqual({0, Details}, {Code, Details}),
        {ok, Encoded} = file:read_file(OutputPath),
        Bom = json:decode(Encoded),
        ?assertEqual(length(Cs), length(maps:get(<<"components">>, Bom))),
        [BomProject] = [
            C
         || C <- maps:get(<<"components">>, Bom),
            maps:get(<<"name">>, C) =:= <<"cyclonedx">>
        ],
        Props = maps:from_list([
            {maps:get(<<"name">>, P), maps:get(<<"value">>, P)}
         || P <- maps:get(<<"properties">>, BomProject)
        ]),
        ?assertEqual(
            maps:get(recipe_digest, Project), maps:get(<<"opendsc:recipe_digest">>, Props)
        ),
        ?assertEqual(<<"10.0.403">>, maps:get(<<"opendsc:sdk_version">>, Props)),
        [Nonembedded] = json:decode(maps:get(<<"opendsc:nonembedded_lock_packages">>, Props)),
        ?assertEqual(<<"system.io.filesystem.accesscontrol">>, maps:get(<<"name">>, Nonembedded)),
        ?assertEqual(<<"5.0.0">>, maps:get(<<"version">>, Nonembedded)),
        Metadata = maps:get(<<"metadata">>, Bom),
        ?assert(
            lists:member(
                #{
                    <<"name">> => <<"opendsc:complete-release">>,
                    <<"value">> => <<"false">>
                },
                maps:get(<<"properties">>, Metadata)
            )
        ),
        ?assertEqual(
            18,
            length([
                C
             || C <- maps:get(<<"components">>, Bom),
                maps:is_key(<<"purl">>, C)
            ])
        ),
        ok = file:write_file(BadAsset, <<"tampered asset">>),
        {1, BadOutput} = run(
            ["tools", "--output", OutputPath],
            [{"REBAR_BASE_DIR", Root}]
        ),
        ?assertNotEqual(nomatch, binary:match(BadOutput, <<"digest mismatch">>)),
        ?assertEqual({ok, Encoded}, file:read_file(OutputPath)),
        {2, _} = run(["tools", "--output", OutputPath, "--scanner", BadAsset], []),
        ?assertEqual({ok, Encoded}, file:read_file(OutputPath))
    after
        lists:foreach(fun delete_optional/1, [OutputPath, BadAsset]),
        ok = file:del_dir(ToolsDir)
    end.

resolved_graph_contract(Tools) ->
    ToolIds = lists:sort([component_id(C) || C <- Tools]),
    {ok, [Lock]} = file:consult("config/tooling.lock"),
    Runtime = [
        {hex, atom_to_binary(maps:get(package_name, P, maps:get(name, P))),
            list_to_binary(maps:get(version, P))}
     || P <- maps:get(runtime_packages, Lock, [])
    ],
    Inventory = opendsc_inventory_subject:management_mix_inventory(),
    ExpectedManagement = lists:sort([
        {hex, maps:get(<<"name">>, P), maps:get(<<"version">>, P)}
     || P <- maps:get(<<"packages">>, Inventory)
    ]),
    lists:foreach(
        fun(Profile) ->
            Graph = opendsc_inventory_subject:resolved_inventory(Profile),
            Components = maps:get(components, Graph),
            ResolvedTools = [C || C <- Components, lists:member(component_id(C), ToolIds)],
            ?assertEqual(lists:sort(Tools), lists:sort(ResolvedTools)),
            ResolvedManagement = lists:sort([
                component_id(C)
             || C <- Components,
                lists:member(component_id(C), ExpectedManagement)
            ]),
            ?assertEqual(ExpectedManagement, ResolvedManagement),
            Rebar = [
                C
             || C <- Components,
                maps:get(source, C) =:= {bundled, <<"toolchain:rebar3">>}
            ],
            ?assertEqual(10, length(Rebar)),
            ?assertEqual(ok, opendsc_inventory_subject:validate_graph(Graph, Profile)),
            Native = maps:get(native_profiles, Graph),
            ?assertEqual(lists:sort(Runtime), lists:sort(maps:get(default, Native))),
            ?assertEqual(
                lists:sort([{hex, <<"proper">>, <<"1.5.0">>} | Runtime]),
                lists:sort(maps:get(test, Native))
            ),
            ?assert(
                lists:all(
                    fun(Id) ->
                        not lists:member(Id, maps:get(default, Native) ++ maps:get(test, Native))
                    end,
                    ToolIds ++ [component_id(C) || C <- Rebar]
                )
            ),
            Bom = opendsc_inventory_subject:bom(Graph#{native => #{}}, #{}),
            ?assertEqual(length(Components), length(maps:get(<<"components">>, Bom))),
            [Project] = [
                C
             || C <- maps:get(<<"components">>, Bom),
                maps:get(<<"name">>, C) =:= <<"cyclonedx">>
            ],
            Properties = maps:from_list([
                {maps:get(<<"name">>, P), maps:get(<<"value">>, P)}
             || P <- maps:get(<<"properties">>, Project)
            ]),
            ?assertEqual(
                <<"locked-build-recipe">>, maps:get(<<"opendsc:attribution_scope">>, Properties)
            )
        end,
        [default, test]
    ).

component_id(C) ->
    {maps:get(source, C), maps:get(name, C), maps:get(version, C)}.

delete_optional(Path) ->
    case file:delete(Path) of
        ok -> ok;
        {error, enoent} -> ok;
        Error -> error({cannot_delete_fixture, Path, Error})
    end.

cli_recipe_contract(Root, Output, Encoded, Case) ->
    ConfigDir = filename:join(Root, "config"),
    ok = file:make_dir(ConfigDir),
    Files = [
        filename:join(ConfigDir, Name)
     || Name <- [
            "tooling.lock",
            "validator-build.config",
            "validator-win-x64.packages.lock.json",
            "validator-linux-x64.packages.lock.json"
        ]
    ],
    [_, Recipe, WindowsLock, LinuxLock] = Files,
    NativeAppLock = filename:join(Root, "rebar.lock"),
    AuditOutput = filename:join(Root, "audit.json"),
    Git = filename:join(Root, ".git"),
    GitMetadata = filename:join(Root, "git-metadata"),
    PinFile = filename:join(Root, ".tool-versions"),
    NativeLock =
        case os:type() of
            {win32, _} -> WindowsLock;
            {unix, linux} -> LinuxLock
        end,
    Env = [{"REBAR_BASE_DIR", filename:absname(base_dir())}],
    try
        git_fixture(Root, GitMetadata),
        {ok, _} = file:copy(".tool-versions", PinFile),
        {ok, _} = file:copy("rebar.lock", NativeAppLock),
        lists:foreach(
            fun(Path) ->
                {ok, _} = file:copy(filename:join("config", filename:basename(Path)), Path)
            end,
            Files
        ),
        case Case of
            missing_native_lock ->
                ok = file:delete(NativeLock),
                {2, _} = run(["tools", "--output", Output], Env, Root),
                ?assertEqual({ok, Encoded}, file:read_file(Output)),
                shared_cli_failure(Root, Output, AuditOutput, Env, 2, <<"Cannot read">>);
            _ ->
                Path =
                    case Case of
                        recipe_drift -> Recipe;
                        native_lock_drift -> NativeLock
                    end,
                ok = file:write_file(Path, <<"tampered">>),
                {1, Details} = run(["tools", "--output", Output], Env, Root),
                ?assertNotEqual(nomatch, binary:match(Details, <<"digest mismatch">>)),
                ?assertEqual({ok, Encoded}, file:read_file(Output)),
                shared_cli_failure(Root, Output, AuditOutput, Env, 1, <<"digest mismatch">>)
        end
    after
        lists:foreach(
            fun delete_optional/1, Files ++ [NativeAppLock, AuditOutput, PinFile]
        ),
        delete_optional(Git),
        remove_tree(GitMetadata),
        ok = file:del_dir(ConfigDir)
    end.

git_fixture(Root, GitMetadata) ->
    Git = os:find_executable("git"),
    ?assertNotEqual(false, Git),
    {0, _} = git_command(Git, Root, [
        "init", "--object-format=sha1", "--separate-git-dir", GitMetadata
    ]),
    {0, _} = git_command(Git, Root, [
        "remote", "add", "origin", "https://github.com/example/inventory-fixture.git"
    ]),
    ok = file:write_file(filename:join([GitMetadata, "info", "exclude"]), <<"*\n">>),
    {0, _} = git_command(Git, Root, [
        "-c",
        "user.name=OpenDSC test",
        "-c",
        "user.email=test@example.invalid",
        "-c",
        "commit.gpgsign=false",
        "commit",
        "--allow-empty",
        "-m",
        "dependency inventory fixture"
    ]).

git_command(Git, Root, Args) ->
    Port = open_port({spawn_executable, Git}, [
        binary,
        exit_status,
        stderr_to_stdout,
        use_stdio,
        {cd, Root},
        {args, ["-C", Root | Args]}
    ]),
    collect(Port, <<>>, erlang:monotonic_time(millisecond) + 60000).

remove_tree(Path) ->
    {ok, Names} = file:list_dir(Path),
    lists:foreach(
        fun(Name) ->
            Child = filename:join(Path, Name),
            case filelib:is_dir(Child) of
                true ->
                    remove_tree(Child);
                false ->
                    ok = file:change_mode(Child, 8#666),
                    ok = file:delete(Child)
            end
        end,
        Names
    ),
    ok = file:del_dir(Path).

shared_cli_failure(Root, Output, AuditOutput, Env, ExpectedStatus, Diagnostic) ->
    {ok, Before} = file:read_file(Output),
    lists:foreach(
        fun(Args) ->
            {Status, Details} = run(Args, Env, Root),
            ?assertEqual({ExpectedStatus, Details}, {Status, Details}),
            ?assertNotEqual(nomatch, binary:match(Details, Diagnostic)),
            ?assertEqual(nomatch, binary:match(Details, <<"escript: exception">>)),
            ?assertEqual({ok, Before}, file:read_file(Output))
        end,
        [
            ["check"],
            ["sbom", "--output", Output],
            ["audit", "--output", AuditOutput]
        ]
    ),
    {ok, Bytes} = file:read_file(AuditOutput),
    Report = json:decode(Bytes),
    ?assertEqual(<<"error">>, maps:get(<<"outcome">>, Report)),
    ?assertEqual(false, maps:get(<<"fixture">>, Report)),
    ?assertNotEqual(nomatch, binary:match(maps:get(<<"error">>, Report), Diagnostic)),
    ?assertEqual([], maps:get(<<"checked_packages">>, Report)).

run(Args, Env) ->
    run(Args, Env, filename:absname(".")).

run(Args, Env, Cwd) ->
    Executable = os:find_executable("escript"),
    ?assertNotEqual(false, Executable),
    run_attempt(Executable, Args, Env, Cwd, 2).

run_attempt(Executable, Args, Env, Cwd, Retries) ->
    Port = open_port({spawn_executable, Executable}, [
        binary,
        exit_status,
        stderr_to_stdout,
        use_stdio,
        {cd, Cwd},
        {args, [filename:absname("scripts/dependencies.escript") | Args]},
        {env, [{"ERL_FLAGS", "+S 1:1 +A 0"} | Env]}
    ]),
    Result = collect(Port, <<>>, erlang:monotonic_time(millisecond) + 60000),
    case {os:type(), Result, Retries} of
        {{win32, _}, {-1073741502, _}, Remaining} when Remaining > 0 ->
            io:format(
                standard_error,
                "Retrying dependencies.escript after Windows child VM initialization failure (~B retries remain)~n",
                [Remaining]
            ),
            timer:sleep(1000),
            run_attempt(Executable, Args, Env, Cwd, Remaining - 1);
        _ ->
            Result
    end.

base_dir() ->
    case os:getenv("REBAR_BASE_DIR") of
        false -> "_build";
        Base -> Base
    end.

collect(Port, Output, Deadline) ->
    receive
        {Port, {data, Data}} -> collect(Port, <<Output/binary, Data/binary>>, Deadline);
        {Port, {exit_status, Status}} -> {Status, Output}
    after max(0, Deadline - erlang:monotonic_time(millisecond)) ->
        port_close(Port),
        error({tool_inventory_timeout, Output})
    end.

rejected(Fun) ->
    try Fun() of
        Value -> error({accepted_invalid_inventory, Value})
    catch
        throw:{dependency_error, Status, Message} ->
            ?assert(Status =:= 1 orelse Status =:= 2),
            ?assert(byte_size(iolist_to_binary(Message)) > 0)
    end.

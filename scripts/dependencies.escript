#!/usr/bin/env escript
-mode(compile).
-include_lib("kernel/include/file.hrl").

main(Args) ->
    try
        {Command, Options} = options(Args),
        execute(Command, Options)
    catch
        throw:{dependency_error, Status, Message} ->
            io:format(standard_error, "Dependency error: ~ts~n", [Message]),
            halt(Status)
    end.

execute(audit, Options) ->
    audit(Options);
execute(source_snapshot, Options) ->
    Output = required(output, Options),
    native_observation_output_path(".", Output),
    {RootStatus, RootOutput} = capture_tool(executable("git"), [
        "rev-parse", "--show-toplevel"
    ]),
    input(RootStatus =:= 0, "project source root"),
    {0, CurrentRoot} = canonical_directory("."),
    {0, GitRoot} = canonical_directory(binary_to_list(string:trim(RootOutput))),
    input(CurrentRoot =:= GitRoot, "source snapshot must run from project root"),
    Source = project_source("."),
    Revision = maps:get(source_revision, Source),
    {Status, Archive} = capture_tool(executable("git"), [
        "-C", ".", "-c", "tar.umask=0002", "archive", "--format=tar",
        binary_to_list(Revision)
    ], 268435456),
    input(Status =:= 0 andalso byte_size(Archive) > 0, "project source archive"),
    verify_source_snapshot(Revision, Archive),
    source_snapshot_write(Output, Archive, Source),
    io:format("~ts~n", [json:encode(#{
        <<"scope">> => <<"git-archive-snapshot-only">>,
        <<"source_repository">> => maps:get(source_repository, Source),
        <<"source_revision">> => Revision,
        <<"archive_sha256">> => hash(Archive),
        <<"complete_inventory">> => false,
        <<"independent_provenance">> => false
    })]);
execute(management_pins, _Options) ->
    Paths = ["config/tooling.lock", "apps/nf/opendsc_management/mix.lock", "apps/nf/opendsc_management/mix.exs"],
    Before = [{Path, read(Path)} || Path <- Paths],
    Inventory = management_lock_inventory(tooling_lock()),
    ensure(
        Before =:= [{Path, read(Path)} || Path <- Paths],
        "Management inventory inputs changed during reconciliation",
        []
    ),
    io:format("~ts~n", [json:encode(#{
        <<"packages">> => maps:get(<<"packages">>, Inventory),
        <<"tooling_lock_sha256">> => hash(proplists:get_value("config/tooling.lock", Before)),
        <<"mix_lock_sha256">> => hash(proplists:get_value("apps/nf/opendsc_management/mix.lock", Before)),
        <<"mix_exs_sha256">> => hash(proplists:get_value("apps/nf/opendsc_management/mix.exs", Before))
    })]);
execute(native_observation, Options) ->
    Release = required(release_dir, Options),
    Output = required(output, Options),
    Build = maps:get(build_otp, Options, undefined),
    Comparison = maps:get(compare_release, Options, undefined),
    ComparisonOtp = maps:get(compare_build_otp, Options, undefined),
    native_observation_output_path(Release, Output),
    case Build of
        current -> native_observation_output_path(code:root_dir(), Output);
        undefined -> ok
    end,
    case Comparison of
        undefined -> ok;
        _ -> native_observation_output_path(Comparison, Output)
    end,
    case ComparisonOtp of
        undefined -> ok;
        _ -> native_observation_output_path(ComparisonOtp, Output)
    end,
    Manifests = comparison_release_manifests(Release, Comparison),
    BuildManifests = comparison_build_manifests(ComparisonOtp),
    verify_comparison_release_otp(Release, Comparison, ComparisonOtp, Manifests),
    Observation = native_release_observation(Release, Build),
    ensure(
        comparison_observation_matches(Observation, BuildManifests),
        "Current build OTP observation differs from compared artifacts",
        []
    ),
    ensure(
        Observation =:= native_release_observation(Release, Build) andalso
            Manifests =:= comparison_release_manifests(Release, Comparison) andalso
            BuildManifests =:= comparison_build_manifests(ComparisonOtp),
        "Native release observation changed during inspection",
        []
    ),
    verify_comparison_release_otp(Release, Comparison, ComparisonOtp, Manifests),
    Report = case Manifests of
        undefined -> Observation;
        _ -> Observation#{
            <<"comparison_manifests">> => Manifests,
            <<"comparison_build_runtime">> => BuildManifests
        }
    end,
    atomic_observation_write(Output, [json:encode(Report), $\n]),
    io:format("Native release observation written; not a complete inventory or audit.~n");
execute(release, Options) ->
    Graph0 = inspected_release(Options),
    Graph = Graph0#{profile => maps:get(profile, Options)},
    Bom0 = bom(Graph, Options),
    Metadata = maps:get(<<"metadata">>, Bom0),
    Bom = Bom0#{
        <<"metadata">> => Metadata#{
            <<"properties">> => [
                property(<<"opendsc:inventory-scope">>, <<"linux-release-components">>),
                property(<<"opendsc:complete-release">>, <<"false">>)
            ]
        }
    },
    validate_schema(Bom, Options),
    ensure(
        Graph0 =:= inspected_release(Options),
        "Release attribution inputs changed during validation",
        []
    ),
    ok = write(required(output, Options), [json:encode(Bom), $\n]),
    io:format(
        "Linux release component inventory written (~p components); "
        "not a complete release/tool inventory or clean audit.~n",
        [length(maps:get(components, Graph))]
    );
execute(tools, Options) ->
    Base = build_base(),
    Lock = tooling_lock(),
    Cs = tool_inventories(Lock, Base),
    Graph0 = #{profile => maps:get(profile, Options), components => Cs, native => #{}},
    Graph = validator_build_graph(Graph0, Options),
    validate_graph(Graph, maps:get(profile, Options)),
    Bom0 = bom(Graph, Options),
    Metadata = maps:get(<<"metadata">>, Bom0),
    Bom = Bom0#{
        <<"metadata">> => Metadata#{
            <<"properties">> => [
                property(
                    <<"opendsc:inventory-scope">>,
                    case maps:is_key(validator_work, Options) of
                        true -> <<"tool-assets-and-reviewed-build-inputs">>;
                        false -> <<"tool-assets">>
                    end
                ),
                property(<<"opendsc:complete-release">>, <<"false">>)
            ]
        }
    },
    validate_schema(Bom, Options),
    ensure(
        Lock =:= tooling_lock() andalso Cs =:= tool_inventories(Lock, Base) andalso
            Graph =:= validator_build_graph(Graph0, Options),
        "Tool attribution inputs changed during validation",
        []
    ),
    ok = write(required(output, Options), [json:encode(Bom), $\n]),
    io:format(
        "Tool-asset inventory written (~p components); not a complete release inventory.~n",
        [length(maps:get(components, Graph))]
    );
execute(Command, Options) ->
    Graph0 = inventory(Options),
    Graph = native_inventory(Graph0, Options, Command),
    case Command of
        check ->
            require_complete_inventory(Graph, Options),
            case maps:is_key(resolved, Options) of
                true ->
                    io:format(
                        "Fixture dependency inventory structurally valid: ~p components "
                        "(~s profile); not a complete release/tool inventory.~n",
                        [length(maps:get(components, Graph)), maps:get(profile, Graph)]
                    );
                false ->
                    io:format(
                        "Complete release/tool inventory valid: ~p components (~s profile)~n",
                        [length(maps:get(components, Graph)), maps:get(profile, Graph)]
                    )
            end;
        sbom ->
            Output = required(output, Options),
            Bom0 = bom(Graph, Options),
            require_complete_inventory(Graph, Options),
            Bom = complete_release_bom(Bom0, Options),
            validate_schema(Bom, Options),
            ok = write(Output, [json:encode(Bom), $\n]),
            case maps:is_key(resolved, Options) of
                true ->
                    io:format(
                        "Fixture CycloneDX inventory written to ~ts; "
                        "not a complete release/tool inventory.~n",
                        [Output]
                    );
                false ->
                    io:format("CycloneDX inventory written to ~ts~n", [Output])
            end
    end.

native_observation_output_path(Release, Output) ->
    {0, ReleaseBytes} = canonical_directory(Release),
    {0, ParentBytes} = canonical_directory(filename:dirname(Output)),
    ReleasePath = binary_to_list(ReleaseBytes),
    OutputPath = filename:join(binary_to_list(ParentBytes), filename:basename(Output)),
    input(
        OutputPath =/= ReleasePath andalso
            not lists:prefix(ReleasePath ++ "/", OutputPath),
        "native observation output must be outside release directory"
    ).

comparison_release_manifests(_, undefined) ->
    undefined;
comparison_release_manifests(Release, Comparison) ->
    Otp = required(otp_release, tooling_lock()),
    release_lock(Otp),
    release_reconciled_manifests(Release, Comparison, required(erts, Otp)).

verify_comparison_release_otp(_, undefined, _, undefined) ->
    ok;
verify_comparison_release_otp(First, Second, SecondOtp, Manifests) ->
    Otp = required(otp_release, tooling_lock()),
    Erts = required(erts, Otp),
    Files = [binary_to_list(P) || P <- maps:get(<<"erts_files">>, Manifests)],
    lists:foreach(
        fun({Release, OtpRoot}) ->
            Manifest = release_files(filename:join(Release, "erts-" ++ Erts), false),
            verify_release_erts(Manifest, OtpRoot, Erts, Files),
            verify_release_otp_applications(Release, OtpRoot, required(applications, Otp))
        end,
        [{First, code:root_dir()}, {Second, SecondOtp}]
    ).

verify_release_otp_applications(Release, OtpRoot, Applications) ->
    lists:foreach(
        fun({Name, Version}) ->
            Dir = atom_to_list(Name) ++ "-" ++ Version,
            Shipped = filename:join([Release, "lib", Dir]),
            Resolved = filename:join([OtpRoot, "lib", Dir]),
            ExtraParts = case Name of asn1 -> ["c_src"]; _ -> [] end,
            ensure(
                release_files(Shipped, false) =:= resolved_release_files(Resolved, ExtraParts),
                "Release files differ from resolved component: ~p",
                [Name]
            )
        end,
        Applications
    ).

release_reconciled_manifests(First0, Second0, Erts) ->
    input(exact_version(Erts), "release comparison ERTS version"),
    {First, Second} = distinct_comparison_directories(First0, Second0),
    ErtsDir = "erts-" ++ Erts,
    Layout = lists:sort(["bin", "config", "lib", "releases", ErtsDir]),
    lists:foreach(
        fun(Root) ->
            ensure(
                directory_names(Root) =:= Layout,
                "Release comparison root membership differs from supported layout",
                []
            )
        end,
        [First, Second]
    ),
    Files = release_files(First, false),
    ensure(
        Files =:= release_files(Second, false),
        "Compared release artifacts differ",
        []
    ),
    RootFiles = lists:sort(lists:append([
        release_files(First, [Part], false, 0) || Part <- ["bin", "config", "releases"]
    ])),
    input(RootFiles =/= [], "release comparison root manifest"),
    ErtsFiles = release_files(filename:join(First, ErtsDir), false),
    Names = [binary_to_list(Name) || {<<"bin/", Name/binary>>, _, _} <- ErtsFiles],
    input(length(Names) =:= length(ErtsFiles), "release comparison ERTS layout"),
    validate_erts_files(Names),
    #{
        <<"scope">> => <<"artifact-comparison-only">>,
        <<"independent_provenance">> => false,
        <<"root_manifest">> => #{
            <<"files">> => [Path || {Path, _, _} <- RootFiles],
            <<"sha256">> => hash(term_to_binary(RootFiles))
        },
        <<"erts_files">> => [list_to_binary(Name) || Name <- Names],
        <<"release_manifest_sha256">> => hash(term_to_binary(Files))
    }.

distinct_comparison_directories(First0, Second0) ->
    {0, FirstPath} = canonical_directory(First0),
    {0, SecondPath} = canonical_directory(Second0),
    First = binary_to_list(FirstPath),
    Second = binary_to_list(SecondPath),
    FirstIdentity = release_directory_identity(First),
    SecondIdentity = release_directory_identity(Second),
    input(
        First =/= Second andalso not lists:prefix(First ++ "/", Second) andalso
            not lists:prefix(Second ++ "/", First) andalso FirstIdentity =/= SecondIdentity,
        "artifact comparison requires distinct non-overlapping directories"
    ),
    {First, Second}.

release_directory_identity(Path) ->
    case file:read_file_info(Path) of
        {ok, #file_info{type = directory, major_device = Device, inode = Inode}} ->
            {Device, Inode};
        {ok, _} ->
            fail(2, "Release comparison input is not a directory: ~ts", [Path]);
        {error, Reason} ->
            fail(2, "Cannot inspect release comparison directory ~ts: ~ts", [
                Path, file:format_error(Reason)
            ])
    end.

canonical_directory(Path) ->
    case file:read_file_info(Path) of
        {ok, #file_info{type = directory}} -> ok;
        _ -> fail(2, "Invalid native observation directory: ~ts", [Path])
    end,
    case capture_tool(executable("readlink"), ["-e", Path]) of
        {0, Bytes} -> {0, string:trim(Bytes)};
        {Status, _} -> fail(2, "Cannot resolve directory ~ts (exit ~B)", [Path, Status])
    end.

native_release_observation(Release, BuildMode) ->
    input(os:type() =:= {unix, linux}, "native observation requires Linux"),
    native_loader_environment(),
    OsRelease = read("/etc/os-release"),
    Platform = native_system_identity(OsRelease),
    Files = release_files(Release, false),
    Manifest = release_native_observation(Release, Files, observe),
    input(Manifest =/= [], "native release ELF observation"),
    Build = native_current_otp_observation(BuildMode),
    BuildManifest = case Build of
        undefined -> [];
        _ ->
            maps:get(<<"elf">>, maps:get(<<"erts">>, Build)) ++ lists:append([
                maps:get(<<"elf">>, App) || App <- maps:get(<<"applications">>, Build)
            ])
    end,
    AllManifest = Manifest ++ BuildManifest,
    lists:foreach(
        fun(E) ->
            input(
                lists:member(maps:get(<<"interpreter">>, E), [
                    <<>>, <<"/lib64/ld-linux-x86-64.so.2">>
                ]),
                "native release ELF interpreter"
            )
        end,
        AllManifest
    ),
    Roots = lists:usort(lists:append([native_elf_roots(E) || E <- AllManifest])),
    {CacheStatus, Cache} = capture_tool(executable("ldconfig"), ["-p"]),
    input(CacheStatus =:= 0, "native loader cache inspection"),
    Libraries = native_observed_closure(Roots, Cache),
    lists:foreach(fun(E) -> native_runpath_resolution(E, Libraries) end, AllManifest),
    Packages = lists:usort([
        native_package_observation(Name)
     || Name <- lists:usort([maps:get(package, Library) || Library <- Libraries])
    ]),
    lists:foreach(fun verify_native_package/1, Packages),
    ensure(Files =:= release_files(Release, false), "Release changed during observation", []),
    Report = #{
        <<"scope">> => <<"native-release-observation">>,
        <<"complete_inventory">> => false,
        <<"audit_performed">> => false,
        <<"source_revision">> => null,
        <<"platform">> => native_system_platform_label(Platform),
        <<"os_release_sha256">> => hash(OsRelease),
        <<"loader_cache_sha256">> => hash(Cache),
        <<"release_manifest_sha256">> => hash(term_to_binary(Files)),
        <<"release_files">> => [
            #{<<"path">> => Path, <<"sha256">> => Digest, <<"executable_bits">> => Mode}
         || {Path, Digest, Mode} <- Files
        ],
        <<"elf">> => Manifest,
        <<"libraries">> => [
            #{
                <<"name">> => list_to_binary(maps:get(name, L)),
                <<"path">> => list_to_binary(maps:get(path, L)),
                <<"package">> => list_to_binary(maps:get(package, L)),
                <<"sha256">> => list_to_binary(maps:get(sha256, L)),
                <<"needed">> => [list_to_binary(N) || N <- maps:get(needed, L)]
            }
         || L <- Libraries
        ],
        <<"packages">> => [
            maps:from_list([
                {atom_to_binary(K), list_to_binary(V)} || {K, V} <- maps:to_list(P)
            ])
         || P <- Packages
        ]
    },
    case Build of
        undefined -> Report;
        _ ->
            System = native_system_observation(Manifest, BuildManifest),
            Report#{
                <<"build_otp">> => Build,
                <<"native_system_inputs">> => native_system_observation_json(System)
            }
    end.

native_system_observation(RuntimeManifest, BuildManifest) ->
    Platform = native_system_identity(read("/etc/os-release")),
    Provider0 = native_observed_file(
        "legacy.so", "/usr/lib/x86_64-linux-gnu/ossl-modules/legacy.so"
    ),
    Provider = Provider0#{
        configuration_sha256 => binary_to_list(hash(read("/etc/ssl/openssl.cnf")))
    },
    _ = native_openssl_provider(Provider),
    Nss0 = #{configuration_sha256 => binary_to_list(hash(read("/etc/nsswitch.conf")))},
    NssManifest = native_nss_manifest(Nss0),
    [NssEntry] = NssManifest,
    Nss = Nss0#{
        built_in_backends => maps:get(<<"built_in_backends">>, NssEntry),
        external_backends => maps:get(<<"external_backends">>, NssEntry)
    },
    Commands = [
        begin
            Alias = case Name of "sh" -> "/bin/sh"; _ -> executable(Name) end,
            {Status, Resolved} = capture_tool(executable("readlink"), ["-e", Alias]),
            input(Status =:= 0, "native launcher observation path"),
            Path = binary_to_list(string:trim(Resolved)),
            input(native_launcher_path(Path), "native launcher observation path"),
            native_observed_file(Name, Path)
        end
     || Name <- native_launcher_names()
    ],
    _ = native_launcher_commands(Commands),
    Extra = NssManifest ++ [
        #{
            <<"path">> => list_to_binary(maps:get(path, Entry)),
            <<"interpreter">> => <<>>,
            <<"needed">> => [list_to_binary(N) || N <- maps:get(needed, Entry)]
        }
     || Entry <- [Provider | Commands]
    ],
    Manifest = RuntimeManifest ++ BuildManifest ++ Extra,
    Roots = lists:usort(lists:append([native_elf_roots(E) || E <- Manifest])),
    {CacheStatus, Cache} = capture_tool(executable("ldconfig"), ["-p"]),
    input(CacheStatus =:= 0, "native loader cache inspection"),
    Libraries = native_observed_closure(Roots, Cache),
    Packages = [
        native_package_observation(Name)
     || Name <- lists:usort([maps:get(package, E) || E <- Libraries ++ [Provider | Commands]])
    ],
    System = maps:merge(Platform, #{
        packages => Packages, libraries => Libraries,
        openssl_provider => Provider, nss => Nss, launcher_commands => Commands
    }),
    Native = #{
        native_requirements_manifest => iolist_to_binary(json:encode(RuntimeManifest)),
        build_components => [
            #{native_requirements_manifest => iolist_to_binary(json:encode(BuildManifest))}
        ]
    },
    _ = native_system_inventory(System, Native),
    System.

native_system_observation_json(System) ->
    #{
        <<"distribution">> => list_to_binary(maps:get(distribution, System)),
        <<"release">> => list_to_binary(maps:get(release, System)),
        <<"architecture">> => list_to_binary(maps:get(architecture, System)),
        <<"packages">> => [native_observation_entry(P) || P <- maps:get(packages, System)],
        <<"libraries">> => [native_observation_entry(L) || L <- maps:get(libraries, System)],
        <<"openssl_provider">> => native_observation_entry(maps:get(openssl_provider, System)),
        <<"nss">> => native_observation_entry(maps:get(nss, System)),
        <<"launcher_commands">> => [
            native_observation_entry(C) || C <- maps:get(launcher_commands, System)
        ]
    }.

native_observation_entry(Entry) ->
    maps:from_list([
        {
            atom_to_binary(Key),
            case Key of
                needed -> [list_to_binary(N) || N <- Value];
                built_in_backends -> Value;
                external_backends -> Value;
                _ -> list_to_binary(Value)
            end
        }
     || {Key, Value} <- maps:to_list(Entry)
    ]).

native_current_otp_observation(undefined) ->
    undefined;
native_current_otp_observation(current) ->
    LockBytes = read("config/tooling.lock"),
    Lock = tooling_lock(),
    Otp = required(otp_release, Lock),
    release_lock(Otp),
    Erts = required(erts, Otp),
    ensure(
        erlang:system_info(version) =:= Erts,
        "Current ERTS version differs from tooling pin",
        []
    ),
    Roots = lists:usort(
        required(otp_applications, required(rebar, Lock)) ++
            [Name || {Name, _} <- required(applications, Otp)]
    ),
    Build = build_otp_observation(code:root_dir(), required(version, Otp), Erts, Roots),
    ensure(LockBytes =:= read("config/tooling.lock"), "Tooling lock changed during observation", []),
    Build#{<<"tooling_lock_sha256">> => hash(LockBytes)}.

comparison_build_manifests(undefined) ->
    undefined;
comparison_build_manifests(OtherRoot) ->
    LockBytes = read("config/tooling.lock"),
    Lock = tooling_lock(),
    Otp = required(otp_release, Lock),
    release_lock(Otp),
    Roots = lists:usort(
        required(otp_applications, required(rebar, Lock)) ++
            [Name || {Name, _} <- required(applications, Otp)]
    ),
    FirstRoot = code:root_dir(),
    Result = build_otp_reconciled_manifests(
        FirstRoot, OtherRoot, required(version, Otp), required(erts, Otp), Roots
    ),
    Pins = #{
        applications => [
            {
                binary_to_existing_atom(maps:get(<<"name">>, A)),
                binary_to_list(maps:get(<<"version">>, A)),
                binary_to_list(maps:get(<<"files_sha256">>, A))
            }
         || A <- maps:get(<<"applications">>, Result)
        ],
        erts_sha256 => binary_to_list(maps:get(<<"erts_sha256">>, Result)),
        runpaths => [
            {binary_to_list(Path), binary_to_list(Value)}
         || #{<<"path">> := Path, <<"value">> := Value} <- maps:get(<<"runpaths">>, Result)
        ]
    },
    _ = build_otp_inventory(Otp#{build_runtime => Pins}, Roots, FirstRoot, undefined),
    _ = build_otp_inventory(Otp#{build_runtime => Pins}, Roots, OtherRoot, undefined),
    ensure(LockBytes =:= read("config/tooling.lock"), "Tooling lock changed during comparison", []),
    Result.

comparison_observation_matches(_, undefined) ->
    true;
comparison_observation_matches(Observation, Compared) ->
    Build = required(<<"build_otp">>, Observation),
    maps:get(<<"applications">>, Build) =:= maps:get(<<"applications">>, Compared) andalso
        maps:get(<<"files_sha256">>, maps:get(<<"erts">>, Build)) =:=
            maps:get(<<"erts_sha256">>, Compared) andalso
        build_observation_runpaths(Build) =:= maps:get(<<"runpaths">>, Compared).

build_otp_reconciled_manifests(First0, Second0, Version, Erts, Roots) ->
    {First, Second} = distinct_comparison_directories(First0, Second0),
    Observation = build_otp_observation(First, Version, Erts, Roots),
    ensure(
        Observation =:= build_otp_observation(Second, Version, Erts, Roots),
        "Compared build OTP artifacts differ",
        []
    ),
    Applications = maps:get(<<"applications">>, Observation),
    Runtime = maps:get(<<"erts">>, Observation),
    #{
        <<"scope">> => <<"artifact-comparison-only">>,
        <<"independent_provenance">> => false,
        <<"applications">> => Applications,
        <<"erts_sha256">> => maps:get(<<"files_sha256">>, Runtime),
        <<"runpaths">> => build_observation_runpaths(Observation)
    }.

build_observation_runpaths(Observation) ->
    Elf = maps:get(<<"elf">>, maps:get(<<"erts">>, Observation)) ++ lists:append([
        maps:get(<<"elf">>, App) || App <- maps:get(<<"applications">>, Observation)
    ]),
    lists:sort([
        #{<<"path">> => Path, <<"value">> => Value}
     || #{<<"path">> := Path, <<"runpath">> := Value} <- Elf
    ]).

atomic_observation_write(Path, Data) ->
    Temporary = filename:join(
        filename:dirname(Path),
        ".native-observation-" ++ binary_to_list(hash(crypto:strong_rand_bytes(16))) ++ ".tmp"
    ),
    File = case file:open(Temporary, [write, binary, exclusive]) of
        {ok, Device} -> Device;
        {error, OpenReason} ->
            fail(2, "Cannot create native observation: ~ts", [file:format_error(OpenReason)])
    end,
    Write = file:write(File, Data),
    Close = file:close(File),
    case {Write, Close} of
        {ok, ok} ->
            case file:rename(Temporary, Path) of
                ok -> ok;
                {error, RenameReason} ->
                    remove_observation_temporary(Temporary),
                    fail(2, "Cannot publish native observation: ~ts", [file:format_error(RenameReason)])
            end;
        {{error, WriteReason}, _} ->
            remove_observation_temporary(Temporary),
            fail(2, "Cannot write native observation: ~ts", [file:format_error(WriteReason)]);
        {ok, {error, CloseReason}} ->
            remove_observation_temporary(Temporary),
            fail(2, "Cannot close native observation: ~ts", [file:format_error(CloseReason)])
    end.

source_snapshot_write(Path, Data, Source) ->
    Temporary = filename:join(
        filename:dirname(Path),
        ".source-snapshot-" ++ binary_to_list(hash(crypto:strong_rand_bytes(16))) ++ ".tmp"
    ),
    File = case file:open(Temporary, [write, binary, exclusive]) of
        {ok, Device} -> Device;
        {error, OpenReason} ->
            fail(2, "Cannot create source snapshot: ~ts", [file:format_error(OpenReason)])
    end,
    try
        Write = file:write(File, Data),
        Sync = file:sync(File),
        Close = file:close(File),
        case {Write, Sync, Close} of
            {ok, ok, ok} -> ok;
            Other -> fail(2, "Cannot write source snapshot: ~tp", [Other])
        end,
        ensure(Source =:= project_source("."), "Project source changed during snapshot", []),
        case file:make_link(Temporary, Path) of
            ok -> ok;
            {error, Reason} ->
                fail(2, "Cannot publish source snapshot: ~ts", [file:format_error(Reason)])
        end
    after
        remove_observation_temporary(Temporary)
    end.

verify_source_snapshot(Revision, Archive) ->
    {Status, Tree} = capture_tool(executable("git"), [
        "ls-tree", "-r", "-z", "--full-tree", binary_to_list(Revision)
    ]),
    input(Status =:= 0, "project source tree"),
    Expected = [
        source_tree_entry(Entry)
     || Entry <- binary:split(Tree, <<0>>, [global, trim_all])
    ],
    input(Expected =/= [], "project source tree membership"),
    Table = case erl_tar:table({binary, Archive}, [verbose]) of
        {ok, Entries} -> Entries;
        Other -> fail(2, "Cannot inspect source snapshot: ~tp", [Other])
    end,
    FileTable = case Table of
        [{"pax_global_header", unknown, _, _, _, _, _} | Rest] -> Rest;
        _ -> Table
    end,
    input(
        lists:all(fun
            ({_, Type, _, _, _, _, _}) -> Type =:= regular orelse Type =:= directory;
            (_) -> false
        end, FileTable),
        "source snapshot file types"
    ),
    Modes = [
        {source_snapshot_path(Name), Mode band 8#111}
     || {Name, regular, _, _, Mode, _, _} <- FileTable
    ],
    input(length(Modes) =:= map_size(maps:from_list(Modes)), "duplicate source snapshot entries"),
    ModeMap = maps:from_list(Modes),
    Files = case erl_tar:extract({binary, Archive}, [memory]) of
        {ok, Extracted} -> Extracted;
        Error -> fail(2, "Cannot read source snapshot: ~tp", [Error])
    end,
    Actual = [
        begin
            Path = source_snapshot_path(Name),
            Blob = crypto:hash(sha, [
                <<"blob ">>, integer_to_binary(byte_size(Bytes)), <<0>>, Bytes
            ]),
            {Path, binary:encode_hex(Blob, lowercase), required(Path, ModeMap)}
        end
     || {Name, Bytes} <- Files
    ],
    input(
        length(Files) =:= length(Modes) andalso lists:sort(Actual) =:= lists:sort(Expected),
        "source snapshot differs from committed Git tree"
    ).

source_tree_entry(Entry) ->
    case binary:split(Entry, <<"\t">>) of
        [<<"100644 blob ", Digest:40/binary>>, Path] when byte_size(Path) > 0 ->
            {Path, Digest, 0};
        [<<"100755 blob ", Digest:40/binary>>, Path] when byte_size(Path) > 0 ->
            {Path, Digest, 8#111};
        _ ->
            fail(2, "Unsupported project source tree entry", [])
    end.

source_snapshot_path(Path) ->
    case unicode:characters_to_binary(Path) of
        Value when is_binary(Value) -> Value;
        _ -> fail(2, "Invalid source snapshot path", [])
    end.

remove_observation_temporary(Path) ->
    case file:delete(Path) of
        ok -> ok;
        {error, Reason} ->
            fail(2, "Cannot remove native observation temporary file: ~ts", [
                file:format_error(Reason)
            ])
    end.

inspected_release(Options) ->
    input(os:type() =:= {unix, linux}, "release inventory requires native Linux"),
    Guard = filename:join(filename:dirname(escript:script_name()), "check_otp.escript"),
    Port = start_tool(executable("escript"), [
        binary,
        exit_status,
        stderr_to_stdout,
        use_stdio,
        {args, [Guard]},
        {env, [{"OPENDSC_OTP_MODE", "strict"}]}
    ]),
    input(
        child_status(Port, erlang:monotonic_time(millisecond) + 30000) =:= 0,
        "strict release toolchain"
    ),
    Lock = tooling_lock(),
    Otp = required(otp_release, Lock),
    release_lock(Otp),
    ProjectSource = project_source("."),
    _ = management_lock_inventory(Lock),
    validate_management_release_runtime(Lock),
    Base = build_base(),
    AppRoot = filename:join([Base, "default", "lib", "opendsc"]),
    RuntimePackages = runtime_packages(Base),
    RuntimePins = maps:get(runtime_packages, Lock, []),
    ensure(
        lists:sort([
            {maps:get(name, P), maps:get(version, P), maps:get(checksum, P)}
         || P <- RuntimePackages
        ]) =:=
            lists:sort([
                {maps:get(name, P), maps:get(version, P), maps:get(checksum, P)}
             || P <- RuntimePins
            ]),
        "Runtime dependency pins differ from native rebar lock",
        []
    ),
    RuntimeComponents = [package(P, RuntimePackages, Base) || P <- RuntimePackages],
    ManagementComponents = management_release_components(Base, Lock, ProjectSource),
    Graph = release_inventory(
        required(release_dir, Options),
        maps:get(otp_source, Options, undefined),
        Otp,
        code:root_dir(),
        AppRoot,
        RuntimeComponents ++ ManagementComponents,
        ProjectSource
    ),
    release_configuration(AppRoot, maps:get(application_dependencies, Graph)),
    {_, Version, _} = application_metadata(
        term(filename:join([AppRoot, "ebin", "opendsc.app"])), AppRoot
    ),
    Root0 = release_root(
        required(release_dir, Options),
        Version,
        maps:get(root_manifest, Otp, undefined),
        maps:get(components, Graph),
        ProjectSource
    ),
    Native = release_native_requirements(
        required(release_dir, Options),
        maps:get(native_requirements, Otp, undefined),
        maps:get(runpaths, maps:get(build_runtime, Otp, #{}), [])
    ),
    Build0 = build_otp_inventory(
        Otp,
        required(otp_applications, required(rebar, Lock)),
        code:root_dir(),
        maps:get(otp_source, Options, undefined)
    ),
    RuntimeManifest = decode_json(
        maps:get(native_requirements_manifest, Native), "native ELF manifest"
    ),
    BuildManifest = lists:append([
        decode_json(maps:get(native_requirements_manifest, Component), "build ELF manifest")
     || Component <- Build0
    ]),
    SystemLock = native_system_observation(RuntimeManifest, BuildManifest),
    System = native_system_inventory(SystemLock, Native#{build_components => Build0}),
    ByPackage = maps:from_list([{maps:get(name, C), identity(C)} || C <- System]),
    ByLibrary = maps:from_list([
        {maps:get(name, L), required(list_to_binary(maps:get(package, L)), ByPackage)}
     || L <- required(libraries, SystemLock)
    ]),
    Build = [
        C#{
            dependencies => lists:usort(
                maps:get(dependencies, C) ++
                    [
                        required(N, ByLibrary)
                     || E <- decode_json(
                            maps:get(native_requirements_manifest, C), "build ELF manifest"
                        ),
                        N <- native_elf_roots(E)
                    ]
            )
        }
     || C <- Build0
    ],
    Root = (maps:merge(Root0, Native))#{
        dependencies => maps:get(dependencies, Root0) ++
            [identity(C) || C <- System, lists:member(runtime, maps:get(groups, C))],
        evidence => <<
            (maps:get(evidence, Root0))/binary,
            "\nobserved release native requirements"
        >>
    },
    release_configuration_inputs(required(release_dir, Options), Version, "."),
    Result = Graph#{components => maps:get(components, Graph) ++ [Root] ++ System ++ Build},
    validate_graph(Result, maps:get(profile, Graph)),
    Result.

native_library_closure(Roots, Libraries) ->
    input_list(Roots, "native library roots"),
    input_list(Libraries, "native libraries"),
    lists:foreach(
        fun
            (#{name := N, needed := Ds}) ->
                input(
                    nonempty_string(N) andalso proper_list(Ds) andalso
                        lists:all(fun nonempty_string/1, Ds),
                    "native library declaration"
                );
            (_) ->
                fail(2, "Invalid native library declaration", [])
        end,
        Libraries
    ),
    Names = [maps:get(name, L) || L <- Libraries],
    input(length(Names) =:= length(lists:usort(Names)), "duplicate native library declarations"),
    Map = maps:from_list([{maps:get(name, L), L} || L <- Libraries]),
    Visited = native_library_names(lists:usort(Roots), Map, []),
    ensure(
        lists:sort(Visited) =:= lists:sort(Names),
        "Native library lock contains unused or unresolved dependencies",
        []
    ),
    [maps:get(N, Map) || N <- lists:sort(Visited)].

native_library_names([], _, Seen) ->
    Seen;
native_library_names([N | Rest], Map, Seen) ->
    case lists:member(N, Seen) of
        true ->
            native_library_names(Rest, Map, Seen);
        false ->
            L =
                case maps:find(N, Map) of
                    {ok, Definition} -> Definition;
                    error -> fail(1, "Unresolved native library requirement: ~ts", [N])
                end,
            native_library_names(Rest ++ maps:get(needed, L), Map, [N | Seen])
    end.

native_system_inventory(
    #{
        distribution := "ubuntu",
        release := Release,
        architecture := "amd64",
        packages := Packages,
        libraries := Libraries
    } = SystemLock,
    Native
) when Release =:= "26.04" ->
    input(os:type() =:= {unix, linux}, "native system inventory requires Linux"),
    native_loader_environment(),
    native_system_platform(SystemLock, read("/etc/os-release")),
    native_system_architecture(),
    input_list(Packages, "native system packages"),
    input(Packages =/= [], "native system packages"),
    lists:foreach(
        fun
            (#{name := N, version := V, source_package := S, source_version := SV}) ->
                input(
                    native_package_name(N) andalso native_package_name(S) andalso
                        native_package_version(V) andalso native_package_version(SV),
                    "native system package identity"
                );
            (_) ->
                fail(2, "Invalid native system package identity", [])
        end,
        Packages
    ),
    PackageNames = [maps:get(name, P) || P <- Packages],
    input(length(PackageNames) =:= length(lists:usort(PackageNames)), "duplicate native packages"),
    input_list(Libraries, "native system libraries"),
    lists:foreach(
        fun
            (#{name := N, path := P, package := Owner, sha256 := H, needed := Ds}) ->
                input(
                    nonempty_string(N) andalso
                        re:run(N, "^[A-Za-z0-9._+-]+$", [{capture, none}]) =:= match andalso
                        nonempty_string(P) andalso lists:prefix("/usr/lib/x86_64-linux-gnu/", P) andalso
                        filename:basename(P) =/= ".." andalso
                        not lists:member("..", string:split(P, "/", all)) andalso
                        digest_string(H) andalso lists:member(Owner, PackageNames) andalso
                        proper_list(Ds) andalso lists:all(fun nonempty_string/1, Ds),
                    "native system library input"
                );
            (_) ->
                fail(2, "Invalid native system library input", [])
        end,
        Libraries
    ),
    RuntimeManifest = decode_json(
        required(native_requirements_manifest, Native), "native ELF manifest"
    ),
    input(proper_list(RuntimeManifest) andalso RuntimeManifest =/= [], "native ELF manifest"),
    lists:foreach(
        fun
            (#{<<"path">> := P, <<"interpreter">> := I, <<"needed">> := Ns}) ->
                input(
                    is_binary(P) andalso byte_size(P) > 0 andalso
                        lists:member(I, [<<>>, <<"/lib64/ld-linux-x86-64.so.2">>]) andalso
                        proper_list(Ns) andalso
                        lists:all(fun(N) -> is_binary(N) andalso byte_size(N) > 0 end, Ns),
                    "native ELF manifest entry"
                );
            (_) ->
                fail(2, "Invalid native ELF manifest entry", [])
        end,
        RuntimeManifest
    ),
    Build = maps:get(build_components, Native, []),
    input_list(Build, "build native components"),
    BuildManifest = lists:append([
        begin
            Entries = decode_json(required(native_requirements_manifest, C), "build ELF manifest"),
            input_list(Entries, "build ELF manifest"),
            Entries
        end
     || C <- Build
    ]),
    lists:foreach(
        fun
            (#{<<"path">> := P, <<"interpreter">> := I, <<"needed">> := Ns}) ->
                input(
                    is_binary(P) andalso byte_size(P) > 0 andalso
                        lists:member(I, [<<>>, <<"/lib64/ld-linux-x86-64.so.2">>]) andalso
                        proper_list(Ns) andalso
                        lists:all(
                            fun(N) ->
                                is_binary(N) andalso byte_size(N) > 0
                            end,
                            Ns
                        ),
                    "build ELF manifest entry"
                );
            (_) ->
                fail(2, "Invalid build ELF manifest entry", [])
        end,
        BuildManifest
    ),
    Provider = native_openssl_provider(maps:get(openssl_provider, SystemLock, undefined)),
    ProviderManifest = [
        #{
            <<"path">> => list_to_binary(maps:get(path, L)),
            <<"interpreter">> => <<>>,
            <<"needed">> => [list_to_binary(N) || N <- maps:get(needed, L)]
        }
     || L <- Provider
    ],
    Nss = maps:get(nss, SystemLock, undefined),
    NssManifest = native_nss_manifest(Nss),
    Commands = native_launcher_commands(maps:get(launcher_commands, SystemLock, undefined)),
    CommandManifest = [
        #{
            <<"path">> => list_to_binary(maps:get(path, C)),
            <<"interpreter">> => <<"/lib64/ld-linux-x86-64.so.2">>,
            <<"needed">> => [list_to_binary(N) || N <- maps:get(needed, C)]
        }
     || C <- Commands
    ],
    Manifest =
        RuntimeManifest ++ BuildManifest ++ ProviderManifest ++ NssManifest ++
            CommandManifest,
    Roots = lists:usort(lists:append([native_elf_roots(E) || E <- Manifest])),
    Closure = native_library_closure(Roots, Libraries),
    LibraryMap = maps:from_list([{maps:get(name, L), L} || L <- Closure]),
    Groups0 = lists:foldl(
        fun({E, Gs}, Acc) ->
            Names = native_library_names(native_elf_roots(E), LibraryMap, []),
            lists:foldl(
                fun(N, A) ->
                    A#{N => lists:usort(Gs ++ maps:get(N, A, []))}
                end,
                Acc,
                Names
            )
        end,
        #{},
        [{E, [runtime]} || E <- RuntimeManifest ++ NssManifest ++ CommandManifest] ++
            [
                {E, [build, documentation, test]}
             || E <- BuildManifest ++ ProviderManifest ++ NssManifest
            ]
    ),
    ProviderGroups = lists:foldl(
        fun(L, Acc) ->
            Acc#{maps:get(name, L) => [build, documentation, test]}
        end,
        Groups0,
        Provider
    ),
    Groups = lists:foldl(
        fun(C, Acc) -> Acc#{maps:get(name, C) => [runtime]} end,
        ProviderGroups,
        Commands
    ),
    FilesInputs = Closure ++ Provider ++ Commands,
    ensure(
        lists:sort(PackageNames) =:= lists:usort([maps:get(package, L) || L <- FilesInputs]),
        "Native package lock contains unused dependencies",
        []
    ),
    {CacheStatus, Cache} = capture_tool(executable("ldconfig"), ["-p"]),
    input(CacheStatus =:= 0, "native loader cache inspection"),
    lists:foreach(fun(L) -> verify_native_library(L, Cache) end, Closure),
    ExpectedClosure = lists:sort([
        (maps:with([name, path, package, sha256, needed], L))#{
            needed => lists:sort(maps:get(needed, L))
        }
     || L <- Closure
    ]),
    ensure(
        native_observed_closure(Roots, Cache) =:= ExpectedClosure,
        "Observed native library closure differs from lock",
        []
    ),
    lists:foreach(fun(E) -> native_runpath_resolution(E, Closure) end, Manifest),
    lists:foreach(fun verify_native_package/1, Packages),
    ReleaseBin = list_to_binary(Release),
    Source = {bundled, <<"system:ubuntu:", ReleaseBin/binary, ":amd64">>},
    Versions = maps:from_list([{maps:get(name, P), maps:get(version, P)} || P <- Packages]),
    ByLibrary = maps:from_list([{maps:get(name, L), maps:get(package, L)} || L <- Closure]),
    NssOwners = lists:usort([
        required(binary_to_list(Library), ByLibrary)
     || Entry <- NssManifest, Library <- maps:get(<<"needed">>, Entry)
    ]),
    [
        begin
            Name = maps:get(name, P),
            V = maps:get(version, P),
            Files = lists:sort([
                {list_to_binary(maps:get(path, L)), list_to_binary(maps:get(sha256, L))}
             || L <- FilesInputs, maps:get(package, L) =:= Name
            ]),
            CommandFiles = [C || C <- Commands, maps:get(package, C) =:= Name],
            Deps = lists:usort([
                maps:get(D, ByLibrary)
             || L <- FilesInputs,
                maps:get(package, L) =:= Name,
                D <- maps:get(needed, L)
            ]),
            Component = #{
                source => Source,
                name => list_to_binary(Name),
                version => list_to_binary(V),
                ecosystem => deb,
                purl => native_package_purl(Name, V, ReleaseBin),
                groups => lists:usort(
                    lists:append([
                        maps:get(maps:get(name, L), Groups)
                     || L <- FilesInputs, maps:get(package, L) =:= Name
                    ])
                ),
                shipped => false,
                integrity => <<"sha256:", (hash(term_to_binary(Files)))/binary>>,
                integrity_scope =>
                    case CommandFiles of
                        [] -> <<"required-system-library-files">>;
                        _ -> <<"required-system-files">>
                    end,
                attribution_scope => <<"installed-dpkg-source-association">>,
                source_package => list_to_binary(maps:get(source_package, P)),
                source_version => list_to_binary(maps:get(source_version, P)),
                system_library_manifest => iolist_to_binary(
                    json:encode([
                        #{<<"path">> => Path, <<"sha256">> => Digest}
                     || L <- Closure ++ Provider,
                        maps:get(package, L) =:= Name,
                        Path <- [list_to_binary(maps:get(path, L))],
                        Digest <- [list_to_binary(maps:get(sha256, L))]
                    ])
                ),
                dependencies => [
                    {Source, list_to_binary(D), list_to_binary(maps:get(D, Versions))}
                 || D <- Deps, D =/= Name
                ],
                evidence => iolist_to_binary([
                    "/etc/os-release\n/var/lib/dpkg/status\n/etc/ld.so.cache\n",
                    case Build of
                        [] -> [];
                        _ -> "installed OTP build ELF manifests\n"
                    end,
                    case Commands of
                        [] -> [];
                        _ -> "observed native launcher commands\n"
                    end,
                    lists:join("\n", [binary_to_list(Path) || {Path, _} <- Files])
                ])
            },
            WithCommands =
                case CommandFiles of
                    [] ->
                        Component;
                    _ ->
                        Component#{
                            system_command_manifest => iolist_to_binary(
                                json:encode([
                                    #{
                                        <<"command">> => list_to_binary(maps:get(name, C)),
                                        <<"path">> => list_to_binary(maps:get(path, C)),
                                        <<"sha256">> => list_to_binary(maps:get(sha256, C)),
                                        <<"interpreter">> => <<"/lib64/ld-linux-x86-64.so.2">>,
                                        <<"needed">> => [
                                            list_to_binary(N)
                                         || N <- maps:get(needed, C)
                                        ]
                                    }
                                 || C <- CommandFiles
                                ])
                            )
                        }
                end,
            WithNss =
                case
                    Nss =/= undefined andalso
                        lists:member(Name, NssOwners)
                of
                    false ->
                        WithCommands;
                    true ->
                        [NssEntry] = NssManifest,
                        WithCommands#{
                            native_nss_manifest => iolist_to_binary(
                                json:encode(#{
                                    <<"scope">> => <<"reviewed-nss-user-host-lookups">>,
                                    <<"configuration">> => <<"/etc/nsswitch.conf">>,
                                    <<"configuration_sha256">> =>
                                        list_to_binary(required(configuration_sha256, Nss)),
                                    <<"built_in_backends">> => maps:get(
                                        <<"built_in_backends">>, NssEntry
                                    ),
                                    <<"external_backends">> => maps:get(
                                        <<"external_backends">>, NssEntry
                                    )
                                })
                            )
                        }
                end,
            case [L || L <- Provider, maps:get(package, L) =:= Name] of
                [] ->
                    WithNss;
                [L] ->
                    WithNss#{
                        native_loading_manifest =>
                            iolist_to_binary(
                                json:encode(#{
                                    <<"scope">> => <<"reviewed-openssl-legacy-provider">>,
                                    <<"provider">> => list_to_binary(maps:get(path, L)),
                                    <<"configuration">> => <<"/etc/ssl/openssl.cnf">>,
                                    <<"configuration_sha256">> =>
                                        list_to_binary(maps:get(configuration_sha256, L))
                                })
                            )
                    }
            end
        end
     || P <- Packages
    ];
native_system_inventory(_, _) ->
    fail(2, "Invalid/unsupported native system inventory lock", []).

native_loader_environment() ->
    lists:foreach(
        fun(Name) ->
            input(
                lists:member(os:getenv(Name), [false, ""]),
                "native loader environment override " ++ Name
            )
        end,
        ["LD_LIBRARY_PATH", "LD_PRELOAD", "LD_AUDIT", "LD_HWCAP_MASK", "GLIBC_TUNABLES"]
    ),
    case file:read_file("/etc/ld.so.preload") of
        {error, enoent} -> ok;
        {ok, Bytes} -> input(string:trim(Bytes) =:= <<>>, "native loader preload configuration");
        {error, Reason} -> fail(2, "Cannot inspect native loader preload: ~tp", [Reason])
    end.

native_system_platform(
    #{distribution := "ubuntu", release := Release, architecture := "amd64"},
    OsRelease
) when Release =:= "26.04", is_binary(OsRelease) ->
    Lines = binary:split(OsRelease, <<"\n">>, [global]),
    Ids = [Value || <<"ID=", Value/binary>> <- Lines],
    Versions = [Value || <<"VERSION_ID=", Value/binary>> <- Lines],
    Version = list_to_binary(Release),
    input(
        Ids =:= [<<"ubuntu">>] andalso
            (Versions =:= [Version] orelse Versions =:= [<<"\"", Version/binary, "\"">>]),
        "native distribution differs from selected native platform"
    );
native_system_platform(_, _) ->
    fail(2, "Invalid/unsupported native system platform", []).

native_system_identity(OsRelease) ->
    Lines = binary:split(OsRelease, <<"\n">>, [global]),
    Ids = [Value || <<"ID=", Value/binary>> <- Lines],
    Versions = [Value || <<"VERSION_ID=", Value/binary>> <- Lines],
    input(length(Ids) =:= 1 andalso length(Versions) =:= 1, "native distribution identity"),
    [Id] = Ids,
    [Version0] = Versions,
    Version = case Version0 of
        <<$", _/binary>> when byte_size(Version0) >= 2 ->
            case binary:last(Version0) of
                $" -> binary:part(Version0, 1, byte_size(Version0) - 2);
                _ -> Version0
            end;
        _ -> Version0
    end,
    Architecture = native_system_architecture_name(),
    Platform = #{
        distribution => binary_to_list(Id),
        release => binary_to_list(Version),
        architecture => Architecture
    },
    native_system_platform(Platform, OsRelease),
    Platform.

native_system_platform_label(Platform) ->
    list_to_binary(lists:join(":", [
        maps:get(distribution, Platform),
        maps:get(release, Platform),
        maps:get(architecture, Platform)
    ])).

native_system_architecture() ->
    _ = native_system_architecture_name(),
    ok.

native_system_architecture_name() ->
    {ArchStatus, Arch} = capture_tool(executable("dpkg"), ["--print-architecture"]),
    {MachineStatus, Machine} = capture_tool(executable("uname"), ["-m"]),
    input(
        ArchStatus =:= 0 andalso string:trim(Arch) =:= <<"amd64">> andalso
            MachineStatus =:= 0 andalso string:trim(Machine) =:= <<"x86_64">>,
        "native system host architecture"
    ),
    "amd64".

native_openssl_provider(undefined) ->
    [];
native_openssl_provider(
    #{
        name := "legacy.so",
        path := "/usr/lib/x86_64-linux-gnu/ossl-modules/legacy.so",
        package := Owner,
        sha256 := Digest,
        needed := Needed,
        configuration_sha256 := ConfigDigest
    } = Pin
) ->
    input(
        digest_string(Digest) andalso digest_string(ConfigDigest) andalso
            native_package_name(Owner) andalso proper_list(Needed) andalso
            lists:all(fun nonempty_string/1, Needed),
        "OpenSSL provider evidence"
    ),
    lists:foreach(
        fun(Name) ->
            input(lists:member(os:getenv(Name), [false, ""]), "OpenSSL loading override " ++ Name)
        end,
        ["OPENSSL_CONF", "OPENSSL_CONF_INCLUDE", "OPENSSL_MODULES", "OPENSSL_ENGINES"]
    ),
    ensure(
        hash(read("/etc/ssl/openssl.cnf")) =:= list_to_binary(ConfigDigest),
        "OpenSSL loading configuration differs from lock",
        []
    ),
    {Status, ConfigPath} = capture_tool(executable("readlink"), ["-e", "/usr/lib/ssl/openssl.cnf"]),
    input(Status =:= 0, "OpenSSL default configuration resolution"),
    ensure(
        string:trim(ConfigPath) =:= <<"/etc/ssl/openssl.cnf">>,
        "OpenSSL default configuration resolution differs",
        []
    ),
    ensure(
        directory_names("/usr/lib/x86_64-linux-gnu/ossl-modules") =:= ["legacy.so"],
        "OpenSSL provider directory membership differs from lock",
        []
    ),
    verify_native_library_file(Pin),
    [Pin];
native_openssl_provider(_) ->
    fail(2, "Invalid/unsupported OpenSSL provider lock", []).

native_nss_manifest(undefined) ->
    [];
native_nss_manifest(#{configuration_sha256 := Digest}) ->
    input(digest_string(Digest), "NSS configuration pin"),
    Bytes = read("/etc/nsswitch.conf"),
    ensure(
        hash(Bytes) =:= list_to_binary(Digest),
        "NSS loading configuration differs from lock",
        []
    ),
    Backends = native_nss_backends(Bytes),
    [
        #{
            <<"path">> => <<"/etc/nsswitch.conf">>,
            <<"interpreter">> => <<>>,
            <<"needed">> => maps:get(needed, Backends),
            <<"built_in_backends">> => maps:get(built_in, Backends),
            <<"external_backends">> => maps:get(external, Backends)
        }
    ];
native_nss_manifest(_) ->
    fail(2, "Invalid/unsupported NSS loading lock", []).

native_nss_backends(Bytes) ->
    Rows = [
        {string:trim(Key), string:lexemes(Backends, " \t\r")}
     || Line <- binary:split(Bytes, <<"\n">>, [global]),
        [Key, Backends] <- [binary:split(hd(binary:split(Line, <<"#">>)), <<":">>)],
        lists:member(string:trim(Key), [<<"passwd">>, <<"group">>, <<"hosts">>])
    ],
    case lists:sort(Rows) of
        [{<<"group">>, Group}, {<<"hosts">>, Hosts}, {<<"passwd">>, Passwd}] ->
            input(
                lists:member(Group, [[<<"files">>], [<<"files">>, <<"systemd">>]]) andalso
                    lists:member(Passwd, [[<<"files">>], [<<"files">>, <<"systemd">>]]) andalso
                    lists:member(Hosts, [[<<"files">>], [<<"files">>, <<"dns">>]]),
                "unsupported/duplicate/missing NSS user/host backend declarations"
            ),
            External = case lists:member(<<"systemd">>, Group ++ Passwd) of
                true -> [<<"systemd">>];
                false -> []
            end,
            #{
                built_in => case lists:member(<<"dns">>, Hosts) of
                    true -> [<<"files">>, <<"dns">>];
                    false -> [<<"files">>]
                end,
                external => External,
                needed => case External of
                    [] -> [<<"libc.so.6">>];
                    _ -> [<<"libc.so.6">>, <<"libnss_systemd.so.2">>]
                end
            };
        _ ->
            fail(2, "Invalid unsupported/duplicate/missing NSS user/host backend declarations", [])
    end.

native_launcher_commands(undefined) ->
    [];
native_launcher_commands(Commands) ->
    input_list(Commands, "release launcher host commands"),
    Expected = native_launcher_names(),
    lists:foreach(
        fun
            (#{name := N, path := P, package := Owner, sha256 := H, needed := Ds}) ->
                input(
                    lists:member(N, Expected) andalso nonempty_string(P) andalso
                        native_launcher_path(P) andalso
                        native_package_name(Owner) andalso digest_string(H) andalso
                        proper_list(Ds) andalso lists:all(fun nonempty_string/1, Ds),
                    "release launcher host command"
                );
            (_) ->
                fail(2, "Invalid release launcher host command", [])
        end,
        Commands
    ),
    input(
        lists:sort([maps:get(name, C) || C <- Commands]) =:= Expected,
        "release launcher host command membership"
    ),
    [Readlink] = [C || C <- Commands, maps:get(name, C) =:= "readlink"],
    Resolver = maps:get(path, Readlink),
    ensure(
        hash(read(Resolver)) =:= list_to_binary(maps:get(sha256, Readlink)),
        "Release launcher path resolver digest differs from lock",
        []
    ),
    lists:foreach(
        fun(C) ->
            Name = maps:get(name, C),
            Alias =
                case Name of
                    "sh" -> "/bin/sh";
                    _ -> executable(Name)
                end,
            {Status, Resolved} = capture_tool(Resolver, ["-e", Alias]),
            input(Status =:= 0, "release launcher host command resolution"),
            Path = maps:get(path, C),
            ensure(
                string:trim(Resolved) =:= list_to_binary(Path),
                "Release launcher host command resolution differs from lock: ~ts",
                [Name]
            )
        end,
        Commands
    ),
    [
        begin
            Path = maps:get(path, C),
            verify_native_library_file(C),
            case file:read_file_info(Path) of
                {ok, #file_info{type = regular, mode = Mode}} ->
                    input(Mode band 8#111 =/= 0, "release launcher host command executable mode");
                Other ->
                    fail(2, "Cannot inspect release launcher host command: ~ts: ~tp", [Path, Other])
            end,
            input(
                maps:get(interpreter, elf_requirements(read(Path))) =:=
                    <<"/lib64/ld-linux-x86-64.so.2">>,
                "release launcher host interpreter"
            ),
            C
        end
     || C <- Commands
    ].

native_launcher_names() ->
    lists:sort([
        "sh",
        "readlink",
        "dirname",
        "basename",
        "sed",
        "sort",
        "head",
        "dd",
        "od",
        "awk",
        "grep",
        "cat",
        "cut",
        "mkdir",
        "sleep",
        "cp",
        "logger"
    ]).

native_launcher_path(Path) ->
    re:run(
        Path,
        "^/usr/(?:bin/[A-Za-z0-9._+-]+|lib/cargo/bin/coreutils/[A-Za-z0-9._+-]+)$",
        [{capture, none}]
    ) =:= match andalso not lists:member(filename:basename(Path), [".", ".."]).

native_elf_roots(Entry) ->
    [binary_to_list(N) || N <- maps:get(<<"needed">>, Entry)] ++
        case maps:get(<<"interpreter">>, Entry) of
            <<>> -> [];
            I -> [filename:basename(binary_to_list(I))]
        end.

native_runpath_resolution(#{<<"runpath">> := Value, <<"needed">> := Needed}, Libraries) ->
    input(elf_absolute_runpath(Value), "native resolution RUNPATH"),
    Paths = [binary_to_list(P) || P <- binary:split(Value, <<":">>, [global])],
    ByName = maps:from_list([{maps:get(name, L), maps:get(path, L)} || L <- Libraries]),
    lists:foreach(
        fun(N) ->
            Name = binary_to_list(N),
            case native_runpath_candidate(Paths, Name) of
                none ->
                    ok;
                Candidate ->
                    {Status, Resolved} = capture_tool(executable("readlink"), ["-e", Candidate]),
                    input(Status =:= 0, "native RUNPATH candidate resolution"),
                    ensure(
                        string:trim(Resolved) =:= list_to_binary(required(Name, ByName)),
                        "Native RUNPATH resolution differs from lock: ~ts",
                        [N]
                    )
            end
        end,
        Needed
    );
native_runpath_resolution(_, _) ->
    ok.

native_runpath_candidate([], _) ->
    none;
native_runpath_candidate([Dir | Rest], Name) ->
    case file:list_dir(filename:join(Dir, "glibc-hwcaps")) of
        {error, enoent} -> ok;
        {ok, []} -> ok;
        {ok, _} -> fail(2, "Unreviewed native RUNPATH hardware-capability search: ~ts", [Dir]);
        {error, Reason} -> fail(2, "Cannot inspect native RUNPATH search: ~ts: ~tp", [Dir, Reason])
    end,
    Path = filename:join(Dir, Name),
    case file:read_link_info(Path) of
        {error, enoent} -> native_runpath_candidate(Rest, Name);
        {ok, #file_info{type = Type}} when Type =:= regular; Type =:= symlink -> Path;
        Other -> fail(2, "Unsupported native RUNPATH candidate: ~ts: ~tp", [Path, Other])
    end.

verify_native_library(L, Cache) ->
    Name = list_to_binary(maps:get(name, L)),
    Alias = native_loader_alias(Name, Cache),
    {LinkStatus, Resolved} = capture_tool(executable("readlink"), ["-e", Alias]),
    input(LinkStatus =:= 0, "native library path resolution"),
    Path = maps:get(path, L),
    ensure(
        string:trim(Resolved) =:= list_to_binary(Path),
        "Native library resolution differs from lock: ~ts",
        [Name]
    ),
    verify_native_library_file(L).

native_loader_alias(Name, Cache) ->
    Candidates = [
        binary_to_list(Path)
     || Line <- binary:split(Cache, <<"\n">>, [global]),
        {match, [N, Path]} <- [
            re:run(
                Line,
                "^\\s*(\\S+) \\([^)]*x86-64[^)]*\\) => (\\S+)\\s*$",
                [{capture, [1, 2], binary}]
            )
        ],
        N =:= Name
    ],
    input(length(Candidates) =:= 1, "ambiguous/missing native loader cache entry"),
    [Alias] = Candidates,
    Alias.

native_observed_closure(Roots, Cache) when is_binary(Cache) ->
    input_list(Roots, "native observation roots"),
    input(Roots =/= [], "native observation roots"),
    native_observed_closure(Roots, Cache, #{});
native_observed_closure(_, _) ->
    fail(2, "Invalid native observation inputs", []).

native_observed_closure([], _, Seen) ->
    lists:sort(maps:values(Seen));
native_observed_closure([Name | Rest], Cache, Seen) ->
    input(
        nonempty_string(Name) andalso
            re:run(Name, "^[A-Za-z0-9._+-]+$", [{capture, none}]) =:= match,
        "native observation library name"
    ),
    case maps:is_key(Name, Seen) of
        true ->
            native_observed_closure(Rest, Cache, Seen);
        false ->
            input(map_size(Seen) < 4096, "native observation library limit"),
            Library = native_observed_library(Name, Cache),
            native_observed_closure(
                maps:get(needed, Library) ++ Rest, Cache, Seen#{Name => Library}
            )
    end.

native_observed_library(Name, Cache) ->
    Alias = native_loader_alias(list_to_binary(Name), Cache),
    {LinkStatus, Resolved} = capture_tool(executable("readlink"), ["-e", Alias]),
    input(LinkStatus =:= 0, "native library path resolution"),
    Path = binary_to_list(string:trim(Resolved)),
    input(
        lists:prefix("/usr/lib/x86_64-linux-gnu/", Path) andalso
            not lists:member("..", string:split(Path, "/", all)),
        "native observation canonical library path"
    ),
    Library = native_observed_file(Name, Path),
    verify_native_library(Library, Cache),
    Library.

native_observed_file(Name, Path) ->
    {OwnerStatus, OwnerBytes} = capture_tool(executable("dpkg-query"), ["-S", Path]),
    input(OwnerStatus =:= 0, "native library package ownership"),
    Owner = case binary:split(string:trim(OwnerBytes), <<": ">>, [global]) of
        [Package, PathBytes] ->
            input(PathBytes =:= list_to_binary(Path), "native library owner path"),
            case binary:split(Package, <<":">>, [global]) of
                [Plain] -> binary_to_list(Plain);
                [Plain, <<"amd64">>] -> binary_to_list(Plain);
                _ -> fail(2, "Invalid native library package architecture", [])
            end;
        _ ->
            fail(2, "Invalid native library package ownership", [])
    end,
    input(native_package_name(Owner), "native library package name"),
    Bytes = read(Path),
    Req = elf_requirements(Bytes),
    File = #{
        name => Name,
        path => Path,
        package => Owner,
        sha256 => binary_to_list(hash(Bytes)),
        needed => [binary_to_list(N) || N <- maps:get(needed, Req)]
    },
    verify_native_library_file(File),
    File.

verify_native_library_file(L) ->
    Name = list_to_binary(maps:get(name, L)),
    Path = maps:get(path, L),
    {ResolveStatus, Resolved} = capture_tool(executable("readlink"), ["-e", Path]),
    input(ResolveStatus =:= 0, "native library canonical path"),
    ensure(
        string:trim(Resolved) =:= list_to_binary(Path),
        "Native library canonical path differs from lock: ~ts",
        [Path]
    ),
    {OwnerStatus, Owner} = capture_tool(executable("dpkg-query"), ["-S", Path]),
    input(OwnerStatus =:= 0, "native library package ownership"),
    ensure(
        lists:member(string:trim(Owner), [
            iolist_to_binary([maps:get(package, L), ":amd64: ", Path]),
            iolist_to_binary([maps:get(package, L), ": ", Path])
        ]),
        "Native library owner differs from lock: ~ts",
        [Path]
    ),
    Bytes = read(Path),
    ensure(
        hash(Bytes) =:= list_to_binary(maps:get(sha256, L)),
        "Native library file digest differs from lock: ~ts",
        [Path]
    ),
    Req = elf_requirements(Bytes),
    ensure(
        maps:get(needed, Req) =:= lists:sort([list_to_binary(N) || N <- maps:get(needed, L)]),
        "Native library recursive requirements differ from lock: ~ts",
        [Path]
    ),
    input(
        lists:member(maps:get(interpreter, Req), [<<>>, <<"/lib64/ld-linux-x86-64.so.2">>]),
        "native system library interpreter"
    ),
    case Name of
        <<"ld-linux-x86-64.so.2">> ->
            {Status, Interpreter} = capture_tool(
                executable("readlink"),
                ["-e", "/lib64/ld-linux-x86-64.so.2"]
            ),
            input(Status =:= 0, "native interpreter resolution"),
            ensure(
                string:trim(Interpreter) =:= list_to_binary(Path),
                "Native interpreter differs from lock",
                []
            );
        _ ->
            ok
    end.

verify_native_package(P) ->
    Name = maps:get(name, P),
    Bytes = native_package_metadata_bytes(Name),
    Expected = iolist_to_binary(
        lists:join("\t", [
            Name,
            maps:get(version, P),
            maps:get(source_package, P),
            maps:get(source_version, P),
            "amd64",
            "ii"
        ])
    ),
    ensure(
        string:trim(Bytes) =:= Expected,
        "Native binary/source package metadata differs from lock: ~ts",
        [Name]
    ),
    Observed = native_package_metadata(Name, Bytes),
    ensure(
        Observed =:= native_package_observation(Name),
        "Native binary/source package metadata changed during inspection: ~ts",
        [Name]
    ),
    ok.

native_package_observation(Name) ->
    native_package_metadata(Name, native_package_metadata_bytes(Name)).

native_package_metadata_bytes(Name) ->
    input(native_package_name(Name), "native system package name"),
    {Status, Bytes} = capture_tool(executable("dpkg-query"), [
        "-W",
        "-f=${Package}\t${Version}\t${source:Package}\t${source:Version}\t"
        "${Architecture}\t${db:Status-Abbrev}\n",
        Name ++ ":amd64"
    ]),
    input(Status =:= 0, "native system package metadata"),
    Bytes.

native_package_metadata(Name, Bytes) when is_binary(Bytes) ->
    input(native_package_name(Name), "native system package name"),
    case binary:split(string:trim(Bytes), <<"\t">>, [global]) of
        [BinaryName, Version, Source, SourceVersion, <<"amd64">>, <<"ii">>] ->
            Package = #{
                name => binary_to_list(BinaryName),
                version => binary_to_list(Version),
                source_package => binary_to_list(Source),
                source_version => binary_to_list(SourceVersion)
            },
            input(
                maps:get(name, Package) =:= Name andalso
                    native_package_version(maps:get(version, Package)) andalso
                    native_package_name(maps:get(source_package, Package)) andalso
                    native_package_version(maps:get(source_version, Package)),
                "native system package metadata identity"
            ),
            Package;
        _ ->
            fail(2, "Invalid native system package metadata", [])
    end;
native_package_metadata(_, _) ->
    fail(2, "Invalid native system package metadata", []).

native_package_name(N) ->
    nonempty_string(N) andalso
        re:run(N, "^[a-z0-9][a-z0-9+.-]+$", [{capture, none}]) =:= match.

native_package_version(V) ->
    nonempty_string(V) andalso
        re:run(V, "^[0-9][A-Za-z0-9.+:~_-]*$", [{capture, none}]) =:= match.

native_package_purl(N, V, Release) ->
    <<"pkg:deb/ubuntu/", (list_to_binary(N))/binary, "@",
        (uri_string:quote(list_to_binary(V)))/binary, "?arch=amd64&distro=ubuntu-",
        Release/binary>>.

build_otp_observation(Root, Version, Erts, Roots) ->
    input(
        otp_component_version(Version) andalso otp_component_version(Erts) andalso
            atom_list(Roots) andalso Roots =/= [],
        "build OTP observation inputs"
    ),
    ensure(
        string:trim(read(filename:join([Root, "releases", "29", "OTP_VERSION"]))) =:=
            list_to_binary(Version),
        "Build OTP version differs from expected version",
        []
    ),
    Infos = observed_otp_applications(Roots, Root, #{}),
    Applications = [
        begin
            {V, Dependencies} = maps:get(Name, Infos),
            Prefix = "lib/" ++ atom_to_list(Name) ++ "-" ++ V,
            Files = build_otp_files(Root, Prefix),
            #{
                <<"name">> => atom_to_binary(Name),
                <<"version">> => list_to_binary(V),
                <<"dependencies">> => [atom_to_binary(D) || D <- lists:sort(Dependencies)],
                <<"file_count">> => length(Files),
                <<"files_sha256">> => hash(term_to_binary(Files)),
                <<"elf">> => lists:sort(build_otp_native(Root, Files, observe))
            }
        end
     || Name <- lists:sort(maps:keys(Infos))
    ],
    RuntimePrefix = "erts-" ++ Erts,
    PreloadedPrefix = "lib/erts-" ++ Erts,
    ErtsMeta = filename:join([Root, PreloadedPrefix, "ebin", "erts.app"]),
    ensure(
        release_application_metadata(term(ErtsMeta), ErtsMeta) =:= {erts, Erts, []},
        "Build preloaded ERTS metadata differs from expected version",
        []
    ),
    RuntimeFiles = lists:sort(
        build_otp_files(Root, RuntimePrefix) ++ build_otp_files(Root, PreloadedPrefix)
    ),
    #{
        <<"attribution">> => <<"current-runtime-only">>,
        <<"otp_version">> => list_to_binary(Version),
        <<"erts_version">> => list_to_binary(Erts),
        <<"applications">> => Applications,
        <<"erts">> => #{
            <<"file_count">> => length(RuntimeFiles),
            <<"files_sha256">> => hash(term_to_binary(RuntimeFiles)),
            <<"elf">> => lists:sort(build_otp_native(Root, RuntimeFiles, observe))
        }
    }.

observed_otp_applications([], _, Seen) ->
    Seen;
observed_otp_applications([Name | Rest], Root, Seen) ->
    input(is_atom(Name) andalso package_name(atom_to_binary(Name)), "build OTP application name"),
    case maps:is_key(Name, Seen) of
        true ->
            observed_otp_applications(Rest, Root, Seen);
        false ->
            Prefix = atom_to_list(Name) ++ "-",
            Matches = [
                Directory
             || Directory <- directory_names(filename:join(Root, "lib")),
                lists:prefix(Prefix, Directory)
            ],
            ensure(length(Matches) =:= 1, "Build OTP application directory is ambiguous: ~p", [Name]),
            [Directory] = Matches,
            Version = lists:nthtail(length(Prefix), Directory),
            input(otp_component_version(Version), "build OTP application version"),
            Path = filename:join([Root, "lib", Directory, "ebin", atom_to_list(Name) ++ ".app"]),
            {ActualName, ActualVersion, Dependencies} = release_application_metadata(term(Path), Path),
            ensure(
                ActualName =:= Name andalso ActualVersion =:= Version,
                "Build OTP application metadata differs: ~p",
                [Name]
            ),
            observed_otp_applications(
                Dependencies ++ Rest, Root, Seen#{Name => {Version, Dependencies}}
            )
    end.

build_otp_inventory(Otp, Roots, Root, Archive) ->
    case maps:is_key(build_runtime, Otp) of
        true -> build_otp_inventory_locked(Otp, Roots, Root, Archive);
        false -> build_otp_inventory_observed(Otp, Roots, Root, Archive)
    end.

build_otp_inventory_locked(Otp, Roots, Root, Archive) ->
    release_lock(Otp),
    input(
        proper_list(Roots) andalso lists:all(fun is_atom/1, Roots),
        "build OTP root applications"
    ),
    Build = required(build_runtime, Otp),
    Applications = required(applications, Build),
    input_list(Applications, "build OTP application pins"),
    input(Applications =/= [], "build OTP application pins"),
    lists:foreach(
        fun
            ({N, V, H}) ->
                input(
                    is_atom(N) andalso N =/= erts andalso package_name(atom_to_binary(N)) andalso
                        otp_component_version(V) andalso digest_string(H),
                    "build OTP application pin"
                );
            (_) ->
                fail(2, "Invalid build OTP application pin", [])
        end,
        Applications
    ),
    Names = [N || {N, _, _} <- Applications],
    input(length(Names) =:= length(lists:usort(Names)), "duplicate build OTP application pins"),
    BuildRelocations = maps:get(source_relocations, Build, []),
    input_list(BuildRelocations, "build OTP source relocations"),
    Relocations = maps:get(source_relocations, Otp, []) ++ BuildRelocations,
    otp_source_relocations(Relocations, Applications),
    ErtsHash = required(erts_sha256, Build),
    input(digest_string(ErtsHash), "build ERTS file digest"),
    Runpaths0 = maps:get(runpaths, Build, []),
    input_list(Runpaths0, "build OTP RUNPATH pins"),
    lists:foreach(
        fun
            ({Path, Value}) ->
                input(
                    nonempty_string(Path) andalso
                        re:run(
                            Path,
                            "^(?:lib|erts-[0-9.]+)/[A-Za-z0-9_][A-Za-z0-9_./+-]*$",
                            [{capture, none}]
                        ) =:= match andalso
                        not lists:any(
                            fun(P) -> lists:member(P, ["", ".", ".."]) end,
                            string:split(Path, "/", all)
                        ) andalso
                        nonempty_string(Value) andalso elf_absolute_runpath(list_to_binary(Value)),
                    "build OTP RUNPATH pin"
                );
            (_) ->
                fail(2, "Invalid build OTP RUNPATH pin", [])
        end,
        Runpaths0
    ),
    input(
        length(Runpaths0) =:= length(lists:usort([P || {P, _} <- Runpaths0])),
        "duplicate build OTP RUNPATH pins"
    ),
    Runpaths = maps:from_list([{P, list_to_binary(V)} || {P, V} <- Runpaths0]),
    Version = maps:get(version, Otp),
    SourceDigest = list_to_binary(maps:get(source_sha256, Otp)),
    ArchiveBytes =
        case Archive of
            undefined ->
                undefined;
            _ ->
                ArchiveContents = read(Archive),
                ensure(
                    hash(ArchiveContents) =:= SourceDigest,
                    "Build OTP source archive digest differs",
                    []
                ),
                ArchiveContents
        end,
    ensure(
        string:trim(read(filename:join([Root, "releases", "29", "OTP_VERSION"]))) =:=
            list_to_binary(Version),
        "Build OTP version differs from lock",
        []
    ),
    Pins = maps:from_list([{N, {V, H}} || {N, V, H} <- Applications]),
    Infos = build_otp_closure(
        lists:usort(Roots ++ [N || {N, _} <- maps:get(applications, Otp)]),
        Pins,
        Root,
        #{}
    ),
    ensure(
        lists:sort(maps:keys(Infos)) =:= lists:sort(Names),
        "Build OTP lock contains unused applications",
        []
    ),
    Source = {bundled, list_to_binary("toolchain:otp:linux-amd64:" ++ Version)},
    Erts = maps:get(erts, Otp),
    ErtsId = {Source, <<"erts">>, list_to_binary(Erts)},
    Ids = maps:from_list([
        {N, {Source, atom_to_binary(N), list_to_binary(V)}}
     || {N, V, _} <- Applications
    ]),
    Common = #{
        source => Source,
        source_repository => list_to_binary(maps:get(source_repository, Otp)),
        source_revision => list_to_binary(maps:get(source_revision, Otp)),
        source_version => list_to_binary(Version),
        source_digest => SourceDigest,
        source_files_scope => <<"installed-build-runtime-files">>,
        groups => [build, documentation, test],
        shipped => false,
        integrity_scope => <<"installed-build-runtime-files">>
    },
    Components = [
        begin
            {V, Expected} = maps:get(N, Pins),
            Prefix = "lib/" ++ atom_to_list(N) ++ "-" ++ V,
            Files = build_otp_files(Root, Prefix),
            ensure(
                hash(term_to_binary(Files)) =:= list_to_binary(Expected),
                "Build OTP files differ from lock: ~p",
                [N]
            ),
            Native = build_otp_native(Root, Files, Runpaths),
            Common#{
                name => atom_to_binary(N),
                version => list_to_binary(V),
                integrity => <<"sha256:", (hash(term_to_binary(Files)))/binary>>,
                artifact_file_count => integer_to_binary(length(Files)),
                dependencies => lists:usort([ErtsId | [maps:get(D, Ids) || D <- maps:get(N, Infos)]]),
                native_requirements_scope => <<"build-elf-dynamic-declarations">>,
                native_requirements_manifest => iolist_to_binary(json:encode(Native)),
                evidence => iolist_to_binary([
                    Root,
                    "/",
                    Prefix,
                    "\n",
                    case Archive of
                        undefined -> "config/tooling.lock:otp_release.build_runtime";
                        _ -> [Archive, "\nconfig/tooling.lock:otp_release.build_runtime"]
                    end
                ])
            }
        end
     || N <- lists:sort(Names)
    ],
    RuntimePrefix = "erts-" ++ Erts,
    PreloadedPrefix = "lib/erts-" ++ Erts,
    ErtsMeta = filename:join([Root, PreloadedPrefix, "ebin", "erts.app"]),
    ensure(
        release_application_metadata(term(ErtsMeta), ErtsMeta) =:= {erts, Erts, []},
        "Build preloaded ERTS metadata differs from lock",
        []
    ),
    RuntimeFiles = lists:sort(
        build_otp_files(Root, RuntimePrefix) ++
            build_otp_files(Root, PreloadedPrefix)
    ),
    ensure(
        hash(term_to_binary(RuntimeFiles)) =:= list_to_binary(ErtsHash),
        "Build OTP files differ from lock: erts",
        []
    ),
    RuntimeNative = build_otp_native(Root, RuntimeFiles, Runpaths),
    Runtime = Common#{
        name => <<"erts">>,
        version => list_to_binary(Erts),
        integrity => <<"sha256:", (hash(term_to_binary(RuntimeFiles)))/binary>>,
        artifact_file_count => integer_to_binary(length(RuntimeFiles)),
        dependencies => [],
        native_requirements_scope => <<"build-elf-dynamic-declarations">>,
        native_requirements_manifest => iolist_to_binary(json:encode(RuntimeNative)),
        evidence => iolist_to_binary([
            Root,
            "/",
            RuntimePrefix,
            "\n",
            Root,
            "/",
            PreloadedPrefix,
            case Archive of
                undefined -> [];
                _ -> ["\n", Archive]
            end,
            "\nconfig/tooling.lock:otp_release.build_runtime"
        ])
    },
    UsedRunpaths = lists:usort([
        binary_to_list(maps:get(<<"path">>, R))
     || C <- Components ++ [Runtime],
        R <- decode_json(maps:get(native_requirements_manifest, C), "build ELF manifest"),
        maps:is_key(<<"runpath">>, R)
    ]),
    ensure(
        UsedRunpaths =:= lists:sort(maps:keys(Runpaths)),
        "Build OTP RUNPATH lock contains unused entries",
        []
    ),
    Attributed =
        case ArchiveBytes of
            undefined ->
                Components;
            _ ->
                release_source_attribution(
                    Components, Root, ArchiveBytes, Otp#{source_relocations => Relocations}
                )
        end,
    Result = Attributed ++ [Runtime],
    validate_graph(#{profile => test, components => Result}, test),
    Result.

build_otp_inventory_observed(Otp, Roots, Root, Archive) ->
    release_lock(Otp),
    input(
        proper_list(Roots) andalso lists:all(fun is_atom/1, Roots),
        "build OTP root applications"
    ),
    OtpApplications = maps:get(applications, Otp),
    otp_source_relocations(maps:get(source_relocations, Otp, []), OtpApplications),
    Version = maps:get(version, Otp),
    Erts = maps:get(erts, Otp),
    Observed = build_otp_observation(
        Root,
        Version,
        Erts,
        lists:usort(Roots ++ [Name || {Name, _} <- OtpApplications])
    ),
    Applications = maps:get(<<"applications">>, Observed),
    ApplicationMap = maps:from_list([
        {maps:get(<<"name">>, App), App} || App <- Applications
    ]),
    lists:foreach(
        fun({Name, PinnedVersion}) ->
            App = maps:get(atom_to_binary(Name), ApplicationMap, undefined),
            input(
                is_map(App) andalso
                    maps:get(<<"version">>, App, undefined) =:= list_to_binary(PinnedVersion),
                "observed OTP application differs from pinned release identity"
            )
        end,
        OtpApplications
    ),
    Source = {bundled, list_to_binary("toolchain:otp:linux-amd64:" ++ Version)},
    SourceDigest = list_to_binary(maps:get(source_sha256, Otp)),
    ErtsId = {Source, <<"erts">>, list_to_binary(Erts)},
    Ids = maps:from_list([
        {maps:get(<<"name">>, App), {Source, maps:get(<<"name">>, App), maps:get(<<"version">>, App)}}
     || App <- Applications
    ]),
    Common = #{
        source => Source,
        source_repository => list_to_binary(maps:get(source_repository, Otp)),
        source_revision => list_to_binary(maps:get(source_revision, Otp)),
        source_version => list_to_binary(Version),
        source_digest => SourceDigest,
        source_files_scope => <<"observed-build-runtime-files">>,
        groups => [build, documentation, test],
        shipped => false,
        integrity_scope => <<"observed-build-runtime-files">>
    },
    Components = [
        begin
            Name = maps:get(<<"name">>, App),
            AppVersion = maps:get(<<"version">>, App),
            Prefix = "lib/" ++ binary_to_list(Name) ++ "-" ++ binary_to_list(AppVersion),
            Files = build_otp_files(Root, Prefix),
            ensure(
                hash(term_to_binary(Files)) =:= maps:get(<<"files_sha256">>, App) andalso
                    length(Files) =:= maps:get(<<"file_count">>, App),
                "Observed build OTP application changed during inventory: ~ts",
                [Name]
            ),
            Native = lists:sort(build_otp_native(Root, Files, observe)),
            ensure(
                Native =:= maps:get(<<"elf">>, App),
                "Observed build OTP native manifest changed during inventory: ~ts",
                [Name]
            ),
            Dependencies = [
                maps:get(Dependency, Ids)
             || Dependency <- maps:get(<<"dependencies">>, App)
            ],
            Common#{
                name => Name,
                version => AppVersion,
                integrity => <<"sha256:", (hash(term_to_binary(Files)))/binary>>,
                artifact_file_count => integer_to_binary(length(Files)),
                dependencies => lists:usort([ErtsId | Dependencies]),
                native_requirements_scope => <<"build-elf-dynamic-declarations">>,
                native_requirements_manifest => iolist_to_binary(json:encode(Native)),
                evidence => list_to_binary(filename:join(Root, Prefix))
            }
        end
     || App <- Applications
    ],
    RuntimePrefix = "erts-" ++ Erts,
    PreloadedPrefix = "lib/erts-" ++ Erts,
    RuntimeFiles = lists:sort(
        build_otp_files(Root, RuntimePrefix) ++ build_otp_files(Root, PreloadedPrefix)
    ),
    RuntimeObservation = maps:get(<<"erts">>, Observed),
    ensure(
        hash(term_to_binary(RuntimeFiles)) =:= maps:get(<<"files_sha256">>, RuntimeObservation),
        "Observed build ERTS files changed during inventory",
        []
    ),
    RuntimeNative = lists:sort(build_otp_native(Root, RuntimeFiles, observe)),
    ensure(
        RuntimeNative =:= maps:get(<<"elf">>, RuntimeObservation),
        "Observed build ERTS native manifest changed during inventory",
        []
    ),
    Runtime = Common#{
        name => <<"erts">>,
        version => list_to_binary(Erts),
        integrity => <<"sha256:", (maps:get(<<"files_sha256">>, RuntimeObservation))/binary>>,
        artifact_file_count => integer_to_binary(maps:get(<<"file_count">>, RuntimeObservation)),
        dependencies => [],
        native_requirements_scope => <<"build-elf-dynamic-declarations">>,
        native_requirements_manifest => iolist_to_binary(json:encode(RuntimeNative)),
        evidence => iolist_to_binary([
            Root, "/", RuntimePrefix, "\n", Root, "/", PreloadedPrefix
        ])
    },
    ArchiveBytes = case Archive of
        undefined -> undefined;
        _ ->
            Bytes = read(Archive),
            ensure(
                hash(Bytes) =:= SourceDigest,
                "Build OTP source archive digest differs",
                []
            ),
            Bytes
    end,
    Attributed = case ArchiveBytes of
        undefined -> Components;
        _ -> release_source_attribution(Components, Root, ArchiveBytes, Otp)
    end,
    Result = Attributed ++ [Runtime],
    validate_graph(#{profile => test, components => Result}, test),
    Result.

build_otp_closure([], _, _, Infos) ->
    Infos;
build_otp_closure([N | Rest], Pins, Root, Infos) ->
    case maps:is_key(N, Infos) of
        true ->
            build_otp_closure(Rest, Pins, Root, Infos);
        false ->
            {V, _} =
                case maps:find(N, Pins) of
                    {ok, Pin} -> Pin;
                    error -> fail(1, "Unreviewed build OTP application: ~p", [N])
                end,
            Prefix = atom_to_list(N) ++ "-",
            ensure(
                [
                    D
                 || D <- directory_names(filename:join(Root, "lib")),
                    lists:prefix(Prefix, D)
                ] =:= [Prefix ++ V],
                "Build OTP application directory membership differs: ~p",
                [N]
            ),
            Path = filename:join([Root, "lib", Prefix ++ V, "ebin", atom_to_list(N) ++ ".app"]),
            {Name, Version, Deps} = release_application_metadata(term(Path), Path),
            ensure(
                Name =:= N andalso Version =:= V,
                "Build OTP application metadata differs: ~p",
                [N]
            ),
            build_otp_closure(Rest ++ Deps, Pins, Root, Infos#{N => Deps})
    end.

build_otp_files(Root, Prefix) ->
    [
        {iolist_to_binary([Prefix, "/", P]), H, M}
     || {P, H, M} <- release_files(filename:join(Root, Prefix), true)
    ].

build_otp_native(Root, Files, Runpaths) ->
    native_file_requirements(Root, Files, Runpaths, "Build OTP").

release_native_observation(Root, Files, Runpaths) ->
    lists:sort(native_file_requirements(Root, Files, Runpaths, "Release")).

native_file_requirements(Root, Files, Runpaths, Scope) ->
    lists:append([
        begin
            Bytes = read(filename:join(Root, binary_to_list(P))),
            ensure(hash(Bytes) =:= H, "~ts file changed during inspection: ~ts", [Scope, P]),
            case Bytes of
                <<16#7f, "ELF", _/binary>> ->
                    Policy = case Runpaths of
                        observe -> observe;
                        _ -> maps:get(binary_to_list(P), Runpaths, undefined)
                    end,
                    Req = elf_requirements(Bytes, Policy),
                    [
                        maps:from_list([
                            {<<"path">>, P}
                            | [{atom_to_binary(K), V} || {K, V} <- maps:to_list(Req)]
                        ])
                    ];
                _ ->
                    []
            end
        end
     || {P, H, _} <- Files
    ]).

release_native_requirements(Release, undefined, _Runpaths) ->
    Files = release_files(Release, false),
    Actual = release_native_observation(Release, Files, observe),
    input(Actual =/= [], "native ELF file observation"),
    ensure(
        Files =:= release_files(Release, false),
        "Release changed during native ELF observation",
        []
    ),
    #{
        native_requirements_scope => <<"observed-elf-dynamic-declarations">>,
        native_requirements_manifest => iolist_to_binary(json:encode(Actual)),
        native_requirements_digest => hash(term_to_binary(Actual))
    };
release_native_requirements(
    Release,
    #{interpreter := Interpreter, files := Expected} = Pin,
    Runpaths
) ->
    Interpreterless = maps:get(interpreterless, Pin, []),
    input(
        nonempty_string(Interpreter) andalso
            re:run(
                Interpreter,
                "^/[A-Za-z0-9._+-]+(?:/[A-Za-z0-9._+-]+)*$",
                [{capture, none}]
            ) =:= match andalso
            not lists:any(
                fun(P) -> P =:= "." orelse P =:= ".." end,
                string:split(Interpreter, "/", all)
            ),
        "native ELF interpreter lock"
    ),
    input_list(Expected, "native ELF file lock"),
    input_list(Runpaths, "native ELF RUNPATH lock"),
    input_list(Interpreterless, "interpreterless native ELF file lock"),
    input(Expected =/= [], "native ELF file lock"),
    lists:foreach(
        fun
            ({Path, Libraries}) ->
                input(
                    nonempty_string(Path) andalso
                        re:run(
                            Path,
                            "^[A-Za-z0-9._+-]+(?:/[A-Za-z0-9._+-]+)+$",
                            [{capture, none}]
                        ) =:= match andalso
                        not lists:any(
                            fun(P) -> P =:= "." orelse P =:= ".." end,
                            string:split(Path, "/", all)
                        ),
                    "native ELF path lock"
                ),
                input_list(Libraries, "native ELF library lock"),
                input(
                    Libraries =/= [] andalso
                        length(Libraries) =:= length(lists:usort(Libraries)) andalso
                        lists:all(
                            fun(N) ->
                                nonempty_string(N) andalso
                                    re:run(N, "^[A-Za-z0-9._+-]+$", [{capture, none}]) =:= match
                            end,
                            Libraries
                        ),
                    "native ELF library lock"
                );
            (_) ->
                fail(2, "Invalid native ELF file lock", [])
        end,
        Expected
    ),
    input(
        length(Expected) =:= length(lists:usort([P || {P, _} <- Expected])),
        "duplicate native ELF path lock"
    ),
    input(
        length(Interpreterless) =:= length(lists:usort(Interpreterless)) andalso
            lists:all(fun(P) -> lists:keymember(P, 1, Expected) end, Interpreterless),
        "interpreterless native ELF file lock"
    ),
    input(
        lists:all(
            fun
                ({Path, Runpath}) ->
                    nonempty_string(Path) andalso is_list(Runpath) andalso
                        elf_absolute_runpath(list_to_binary(Runpath));
                (_) ->
                    false
            end,
            Runpaths
        ),
        "native ELF RUNPATH lock"
    ),
    RunpathMap = maps:from_list([
        {list_to_binary(Path), list_to_binary(Runpath)}
     || {Path, Runpath} <- Runpaths
    ]),
    input(
        map_size(RunpathMap) =:= length(Runpaths) andalso
            lists:all(
                fun(Path) -> lists:keymember(binary_to_list(Path), 1, Expected) end,
                maps:keys(RunpathMap)
            ),
        "native ELF RUNPATH lock paths"
    ),
    Actual = release_native_observation(
        Release,
        release_files(Release, false),
        maps:from_list([{binary_to_list(P), R} || {P, R} <- maps:to_list(RunpathMap)])
    ),
    Locked = lists:sort([
        begin
            Base = #{
                <<"path">> => list_to_binary(P),
                <<"interpreter">> =>
                    case lists:member(P, Interpreterless) of
                        true -> <<>>;
                        false -> list_to_binary(Interpreter)
                    end,
                <<"needed">> => lists:sort([list_to_binary(N) || N <- Ns])
            },
            case maps:find(list_to_binary(P), RunpathMap) of
                {ok, Value} -> Base#{<<"runpath">> => Value};
                error -> Base
            end
        end
     || {P, Ns} <- Expected
    ]),
    ensure(Actual =:= Locked, "Release native ELF requirements differ from lock", []),
    #{
        native_requirements_scope => <<"elf-dynamic-declarations">>,
        native_requirements_manifest => iolist_to_binary(json:encode(Actual)),
        native_requirements_digest => hash(term_to_binary(Actual))
    };
release_native_requirements(_, _, _) ->
    fail(2, "Invalid native ELF requirements lock", []).

elf_requirements(Bytes) ->
    elf_requirements(Bytes, undefined).

elf_requirements(
    <<16#7f, "ELF", 2, 1, 1, _:72, Type:16/little, 62:16/little, 1:32/little, _:64,
        Offset:64/little, _:64, _:32, 64:16/little, 56:16/little, Count:16/little, _:48,
        _/binary>> = Bytes,
    ExpectedRunpath
) ->
    input(
        ExpectedRunpath =:= undefined orelse ExpectedRunpath =:= observe orelse
            elf_absolute_runpath(ExpectedRunpath),
        "reviewed absolute ELF RUNPATH"
    ),
    input(
        (Type =:= 2 orelse Type =:= 3) andalso Offset >= 64 andalso
            Count > 0 andalso Count =< 1024,
        "supported ELF64 x86-64 executable/shared object"
    ),
    Table = elf_slice(Bytes, Offset, Count * 56),
    Segments = [
        #{type => T, offset => O, address => A, size => S, memory => M}
     || <<T:32/little, _:32, O:64/little, A:64/little, _:64, S:64/little, M:64/little, _:64>> <=
            Table
    ],
    lists:foreach(
        fun(S) ->
            _ = elf_slice(Bytes, maps:get(offset, S), maps:get(size, S)),
            input(
                maps:get(type, S) =/= 1 orelse maps:get(size, S) =< maps:get(memory, S),
                "ELF load segment size"
            )
        end,
        Segments
    ),
    Interps = [S || S <- Segments, maps:get(type, S) =:= 3],
    input(length(Interps) =< 1, "duplicate ELF interpreter"),
    Interpreter =
        case Interps of
            [] ->
                <<>>;
            [S] ->
                input(maps:get(size, S) =< 4096, "ELF interpreter size"),
                I = elf_cstring(elf_slice(Bytes, maps:get(offset, S), maps:get(size, S)), 0),
                input(
                    byte_size(I) > 0 andalso binary:at(I, 0) =:= $/,
                    "ELF interpreter path"
                ),
                I
        end,
    [Dynamic] =
        case [S || S <- Segments, maps:get(type, S) =:= 2] of
            [D] -> [D];
            _ -> fail(2, "Expected one ELF dynamic segment", [])
        end,
    Entries = elf_dynamic(elf_slice(Bytes, maps:get(offset, Dynamic), maps:get(size, Dynamic))),
    input(
        not lists:any(
            fun({Tag, _}) ->
                (Tag =:= 29 andalso ExpectedRunpath =:= undefined) orelse
                    lists:member(Tag, [
                        15, 16#7fffffff, 16#7ffffffd, 16#6ffffefc, 16#6ffffefb, 16#6ffffefa
                    ])
            end,
            Entries
        ),
        "ELF search-path/filter/audit loading is unsupported"
    ),
    Address = elf_dynamic_value(5, Entries),
    Size = elf_dynamic_value(10, Entries),
    input(Size > 0 andalso Size =< 16777216, "ELF dynamic string table size"),
    Locations = [
        maps:get(offset, S) + Address - maps:get(address, S)
     || S <- Segments,
        maps:get(type, S) =:= 1,
        Address >= maps:get(address, S),
        Address - maps:get(address, S) + Size =< maps:get(size, S)
    ],
    StringOffset =
        case Locations of
            [L] -> L;
            _ -> fail(2, "ELF dynamic string table is not uniquely file-backed", [])
        end,
    Strings = elf_slice(Bytes, StringOffset, Size),
    Needed = [elf_cstring(Strings, N) || {1, N} <- Entries],
    input(
        length(Needed) =:= length(lists:usort(Needed)) andalso
            lists:all(
                fun(N) ->
                    re:run(N, "^[A-Za-z0-9._+-]+$", [{capture, none}]) =:= match
                end,
                Needed
            ),
        "ELF needed library names"
    ),
    maps:merge(
        #{interpreter => Interpreter, needed => lists:sort(Needed)},
        elf_runpath(Entries, Strings, ExpectedRunpath)
    );
elf_requirements(_, _) ->
    fail(2, "Invalid/unsupported ELF header; expected ELF64 little-endian x86-64", []).

elf_absolute_runpath(Value) when
    is_binary(Value),
    byte_size(Value) > 0,
    byte_size(Value) =< 4096
->
    Paths = binary:split(Value, <<":">>, [global]),
    length(Paths) =< 128 andalso length(Paths) =:= length(lists:usort(Paths)) andalso
        lists:all(
            fun(Path) ->
                re:run(Path, "^/[A-Za-z0-9._+/-]+$", [{capture, none}]) =:= match andalso
                    not lists:any(
                        fun(P) -> lists:member(P, [<<>>, <<".">>, <<"..">>]) end,
                        tl(binary:split(Path, <<"/">>, [global]))
                    )
            end,
            Paths
        );
elf_absolute_runpath(_) ->
    false.

elf_runpath(Entries, Strings, Expected) ->
    case {[Offset || {29, Offset} <- Entries], Expected} of
        {[], undefined} ->
            #{};
        {[], observe} ->
            #{};
        {[], _} ->
            fail(1, "ELF RUNPATH differs from lock: absent", []);
        {[_], undefined} ->
            fail(2, "ELF RUNPATH requires an explicit reviewed policy", []);
        {[Offset], observe} ->
            Value = elf_cstring(Strings, Offset),
            input(elf_absolute_runpath(Value), "absolute ELF RUNPATH"),
            #{runpath => Value};
        {[Offset], _} ->
            Value = elf_cstring(Strings, Offset),
            input(elf_absolute_runpath(Value), "absolute ELF RUNPATH"),
            ensure(Value =:= Expected, "ELF RUNPATH differs from lock", []),
            #{runpath => Value};
        _ ->
            fail(2, "Duplicate ELF RUNPATH declaration", [])
    end.

elf_slice(Bytes, Offset, Size) ->
    input(
        Offset =< byte_size(Bytes) andalso Size =< byte_size(Bytes) - Offset,
        "ELF file range"
    ),
    binary:part(Bytes, Offset, Size).

elf_dynamic(Bytes) ->
    input(
        byte_size(Bytes) > 0 andalso byte_size(Bytes) rem 16 =:= 0 andalso
            byte_size(Bytes) =< 65536,
        "ELF dynamic segment size"
    ),
    elf_dynamic_entries(Bytes, []).

elf_dynamic_entries(<<0:64/little, _:64, _/binary>>, Acc) ->
    lists:reverse(Acc);
elf_dynamic_entries(<<Tag:64/little, Value:64/little, Rest/binary>>, Acc) ->
    elf_dynamic_entries(Rest, [{Tag, Value} | Acc]);
elf_dynamic_entries(_, _) ->
    fail(2, "Unterminated ELF dynamic segment", []).

elf_dynamic_value(Tag, Entries) ->
    case [V || {T, V} <- Entries, T =:= Tag] of
        [V] -> V;
        _ -> fail(2, "Missing/duplicate ELF dynamic tag ~p", [Tag])
    end.

elf_cstring(Bytes, Offset) ->
    input(Offset < byte_size(Bytes), "ELF string offset"),
    Tail = binary:part(Bytes, Offset, byte_size(Bytes) - Offset),
    case binary:match(Tail, <<0>>) of
        {Size, 1} ->
            Value = binary:part(Tail, 0, Size),
            input(
                Size > 0 andalso Size =< 4096 andalso
                    lists:all(fun(C) -> C >= 32 andalso C =< 126 end, binary_to_list(Value)),
                "ELF string value"
            ),
            Value;
        nomatch ->
            fail(2, "Unterminated ELF string", [])
    end.

release_configuration_inputs(Release, Version, Repository) ->
    ensure(
        term(filename:join([Release, "releases", Version, "sys.config"])) =:=
            term(filename:join([Repository, "releases", "dra", "sys.config"])),
        "Release sys.config differs from repository input",
        []
    ),
    ensure(
        read(filename:join([Release, "releases", Version, "vm.args"])) =:=
            read(filename:join([Repository, "releases", "dra", "vm.args"])),
        "Release vm.args differs from repository input",
        []
    ),
    ensure(
        read(filename:join([Release, "config", "diameter.json"])) =:=
            read(filename:join([Repository, "releases", "dra", "diameter.json"])),
        "Release diameter.json differs from repository input",
        []
    ).

release_root(Release, Version, Pin, Components, ProjectSource) ->
    validate_project_source(ProjectSource),
    ErtsDirs = lists:usort([
        "erts-" ++ binary_to_list(maps:get(version, C))
     || C <- Components, maps:get(name, C) =:= <<"erts">>
    ]),
    Files = lists:sort(
        lists:append([
            release_files(Release, [Part], false, 0)
         || Part <- ["bin", "config", "releases"]
        ])
    ),
    ObservedPaths = [binary_to_list(P) || {P, _, _} <- Files],
    ObservedDigest = hash(term_to_binary(Files)),
    {Paths, Digest} = case Pin of
        undefined -> {ObservedPaths, binary_to_list(ObservedDigest)};
        _ -> {required(files, Pin), required(sha256, Pin)}
    end,
    input_list(Paths, "release root file lock"),
    input(
        digest_string(Digest) andalso Paths =/= [] andalso
            length(Paths) =:= length(lists:usort(Paths)) andalso
            lists:all(
                fun(P) ->
                    nonempty_string(P) andalso
                        re:run(P, "^(bin|config|releases)/[A-Za-z0-9._/-]+$", [{capture, none}]) =:=
                            match andalso
                        not lists:member("..", string:split(P, "/", all)) andalso
                        not lists:member(".", string:split(P, "/", all))
                end,
                Paths
            ),
        "release root file lock"
    ),
    ensure(
        directory_names(Release) =:= lists:sort(["bin", "config", "lib", "releases"] ++ ErtsDirs),
        "Release root directory membership differs from supported layout",
        []
    ),
    ensure(
        lists:sort([P || {P, _, _} <- Files]) =:=
            lists:sort([list_to_binary(P) || P <- Paths]),
        "Release root file membership differs from lock",
        []
    ),
    Actual = ObservedDigest,
    ensure(
        Actual =:= list_to_binary(Digest),
        "Release root file digest differs from lock (expected ~ts, found ~ts)",
        [Digest, Actual]
    ),
    #{
        source => {bundled, <<"release:opendsc">>},
        name => <<"release-root-files">>,
        version => list_to_binary(Version),
        source_repository => maps:get(source_repository, ProjectSource),
        source_revision => maps:get(source_revision, ProjectSource),
        integrity => <<"sha256:", Actual/binary>>,
        integrity_scope => <<"release-files">>,
        attribution_scope => <<"reviewed-generated-files">>,
        artifact_file_count => integer_to_binary(length(Files)),
        groups => [runtime],
        shipped => true,
        dependencies => [identity(C) || C <- Components],
        evidence => iolist_to_binary([
            filename:absname(Release),
            case Pin of
                undefined -> "\nobserved release root files";
                _ -> "\nconfig/tooling.lock:otp_release.root_manifest"
            end
        ])
    }.

options([Command | Args]) when
    Command =:= "check";
    Command =:= "sbom";
    Command =:= "audit";
    Command =:= "tools";
    Command =:= "release";
    Command =:= "native-observation";
    Command =:= "source-snapshot";
    Command =:= "management-pins"
->
    Parsed = options(Args, #{}),
    paired_options(lock, resolved, "--lock and --resolved must be supplied together", Parsed),
    paired_options(
        native_runtime,
        native_test,
        "Both --native-runtime and --native-test are required together",
        Parsed
    ),
    input(
        not maps:is_key(otp_source, Parsed) orelse maps:is_key(release_dir, Parsed),
        "--otp-source requires --release-dir"
    ),
    paired_options(
        validator_work,
        sdk_archive,
        "--validator-work and --sdk-archive must be supplied together",
        Parsed
    ),
    paired_options(
        compare_release,
        compare_build_otp,
        "--compare-release and --compare-build-otp must be supplied together",
        Parsed
    ),
    input(
        not maps:is_key(validator_work, Parsed) orelse
            not maps:is_key(resolved, Parsed),
        "validator build attribution requires non-fixture inputs"
    ),
    input(
        not maps:is_key(release_dir, Parsed) orelse
            (Command =/= "tools" andalso not maps:is_key(resolved, Parsed)),
        "release attribution requires an actual non-fixture inventory"
    ),
    input(
        not maps:is_key(build_otp, Parsed) orelse Command =:= "native-observation",
        "--build-otp is only supported for native observation"
    ),
    input(
        not maps:is_key(compare_release, Parsed) orelse
            (Command =:= "native-observation" andalso maps:get(build_otp, Parsed, undefined) =:= current),
        "--compare-release requires native observation with --build-otp current"
    ),
    case Command of
        "management-pins" ->
            input(map_size(Parsed) =:= 0, "unsupported option for management pins");
        "source-snapshot" ->
            input(
                lists:sort(maps:keys(Parsed)) =:= [output],
                "source snapshot requires only --output"
            );
        "native-observation" ->
            input(
                lists:all(
                    fun(K) -> lists:member(
                        K, [output, release_dir, build_otp, compare_release, compare_build_otp]
                    ) end,
                    maps:keys(Parsed)
                ),
                "unsupported option for native observation"
            ),
            required(release_dir, Parsed),
            required(output, Parsed);
        "release" ->
            input(
                lists:all(
                    fun(K) -> lists:member(K, [output, profile, release_dir, otp_source]) end,
                    maps:keys(Parsed)
                ),
                "unsupported option for release component inventory"
            ),
            required(release_dir, Parsed),
            required(output, Parsed);
        "sbom" ->
            required(output, Parsed);
        "audit" ->
            required(output, Parsed);
        "tools" ->
            input(
                lists:all(
                    fun(K) ->
                        lists:member(K, [output, profile, validator_work, sdk_archive])
                    end,
                    maps:keys(Parsed)
                ),
                "unsupported option for tool-asset inventory"
            ),
            required(output, Parsed);
        _ ->
            ok
    end,
    CommandAtom = case Command of
        "management-pins" -> management_pins;
        "native-observation" -> native_observation;
        "source-snapshot" -> source_snapshot;
        _ -> list_to_atom(Command)
    end,
    {CommandAtom, maps:merge(#{profile => test}, Parsed)};
options(_) ->
    fail(
        2,
        "Usage: dependencies.escript check|sbom|audit|tools|release|native-observation|source-snapshot|management-pins [--profile default|test] "
        "[--lock <file> --resolved <file>] [--output <file>] "
        "[--release-dir <directory> [--otp-source <archive>]] "
        "[--build-otp current [--compare-release <directory> --compare-build-otp <directory>]] "
        "[--validator-work <directory> --sdk-archive <archive>]",
        []
    ).

options([], Acc) ->
    Acc;
options([Flag, Value | Rest], Acc) ->
    Key =
        case Flag of
            "--lock" -> lock;
            "--resolved" -> resolved;
            "--output" -> output;
            "--native-runtime" -> native_runtime;
            "--native-test" -> native_test;
            "--validator" -> validator;
            "--profile" -> profile;
            "--release-dir" -> release_dir;
            "--build-otp" -> build_otp;
            "--compare-release" -> compare_release;
            "--compare-build-otp" -> compare_build_otp;
            "--otp-source" -> otp_source;
            "--validator-work" -> validator_work;
            "--sdk-archive" -> sdk_archive;
            _ -> fail(2, "Unknown option ~ts", [Flag])
        end,
    case maps:is_key(Key, Acc) of
        true -> fail(2, "Duplicate option ~ts", [Flag]);
        false -> ok
    end,
    case Value of
        [] -> fail(2, "Empty value for ~ts", [Flag]);
        [$-, $- | _] -> fail(2, "Missing value for ~ts", [Flag]);
        _ -> ok
    end,
    Parsed =
        case {Key, Value} of
            {profile, "test"} -> test;
            {profile, "default"} -> default;
            {profile, _} -> fail(2, "Unsupported profile ~ts", [Value]);
            {build_otp, "current"} -> current;
            {build_otp, _} -> fail(2, "Unsupported build OTP observation ~ts", [Value]);
            _ -> Value
        end,
    options(Rest, Acc#{Key => Parsed});
options(Args, _) ->
    fail(2, "Incomplete options: ~tp", [Args]).

paired_options(First, Second, Message, Options) ->
    case maps:is_key(First, Options) =:= maps:is_key(Second, Options) of
        true -> ok;
        false -> fail(2, "~s", [Message])
    end.

required(Key, Map) when is_map(Map) ->
    case maps:find(Key, Map) of
        {ok, Value} -> Value;
        error -> fail(2, "Missing required option/field ~p", [Key])
    end;
required(Key, _) ->
    fail(2, "Invalid object for required option/field ~p", [Key]).

project_source(RepositoryRoot) ->
    Root = filename:absname(RepositoryRoot),
    Git = executable("git"),
    {RemoteStatus, RemoteOutput} = capture_tool(Git, [
        "-C", Root, "remote", "get-url", "origin"
    ]),
    input(RemoteStatus =:= 0, "project source origin"),
    Repository =
        case canonical_github_repository(string:trim(RemoteOutput)) of
            {ok, Canonical} -> Canonical;
            error -> fail(2, "Project source origin is not a supported GitHub repository", [])
        end,
    {RevisionStatus, RevisionOutput} = capture_tool(Git, [
        "-C", Root, "rev-parse", "--verify", "HEAD"
    ]),
    input(RevisionStatus =:= 0, "project source revision"),
    Revision = string:trim(RevisionOutput),
    {IndexStatus, IndexOutput} = capture_tool(Git, [
        "-C", Root, "ls-files", "-v", "-z"
    ]),
    input(IndexStatus =:= 0, "project source index status"),
    IndexEntries = binary:split(IndexOutput, <<0>>, [global, trim_all]),
    input(
        lists:all(fun
            (<<"H ", Path/binary>>) -> byte_size(Path) > 0;
            (_) -> false
        end, IndexEntries),
        "project source index must not hide tracked files"
    ),
    {TreeStatus, TreeOutput} = capture_tool(Git, [
        "-C", Root, "status", "--porcelain", "--untracked-files=all"
    ]),
    input(TreeStatus =:= 0, "project source worktree status"),
    input(TreeOutput =:= <<>>, "project source worktree must be clean"),
    Source = #{
        source_repository => Repository,
        source_revision => Revision
    },
    validate_project_source(Source),
    Source.

validate_project_source(
    #{
        source_repository := Repository,
        source_revision := Revision
    }
) when is_binary(Repository), is_binary(Revision) ->
    input(
        valid_github_repository(Repository) andalso
            re:run(Revision, "^[0-9a-f]{40}$", [{capture, none}]) =:= match,
        "OpenDSC source identity"
    );
validate_project_source(_) ->
    fail(2, "Invalid OpenDSC source identity", []).

inventory(#{lock := Lock, resolved := Resolved, profile := Profile}) ->
    Expected = term(Lock),
    Actual = term(Resolved),
    validate_graph(Expected, Profile),
    validate_graph(Actual, Profile),
    case maps:is_key(native_profiles, Expected) orelse maps:is_key(native_profiles, Actual) of
        true -> fail(2, "Reserved native profile metadata in fixture inventory", []);
        false -> ok
    end,
    ensure(
        normalize(Expected) =:= normalize(Actual),
        "Resolved inventory differs from approved lock/context",
        []
    ),
    verify_artifacts(Actual),
    Actual;
inventory(Options) ->
    case maps:is_key(lock, Options) orelse maps:is_key(resolved, Options) of
        true ->
            fail(2, "--lock and --resolved must be supplied together", []);
        false ->
            Graph = validator_build_graph(resolved_inventory(maps:get(profile, Options)), Options),
            case maps:is_key(release_dir, Options) of
                true -> join_release(Graph, inspected_release(Options));
                false -> Graph
            end
    end.

join_release(Graph, Release) ->
    Components = merge_release_components(
        maps:get(components, Graph), maps:get(components, Release)
    ),
    BuildIds = [
        {maps:get(name, C), identity(C)}
     || C = #{source := {bundled, <<"toolchain:otp:linux-amd64:", _/binary>>}} <- Components
    ],
    input(
        length(BuildIds) =:= map_size(maps:from_list(BuildIds)),
        "ambiguous build OTP application identities"
    ),
    Joined = Graph#{
        components => [join_tool_otp_dependencies(C, maps:from_list(BuildIds)) || C <- Components]
    },
    validate_graph(Joined, maps:get(profile, Graph)),
    io:format(
        "Shared inventory: ~p components (~p shipped); completeness remains unproven.~n",
        [
            length(maps:get(components, Joined)),
            length([C || C <- maps:get(components, Joined), maps:get(shipped, C)])
        ]
    ),
    Joined.

merge_release_components(Base, Release) ->
    BaseIds = [identity(C) || C <- Base],
    input(length(BaseIds) =:= length(lists:usort(BaseIds)), "duplicate base inventory identities"),
    Merged = lists:foldl(
        fun(Component, Acc) ->
            Id = identity(Component),
            case {maps:find(Id, Acc), maps:get(source, Component), maps:get(shipped, Component)} of
                {error, hex, true} ->
                    fail(1, "Shipped runtime package is absent from resolved inventory: ~tp", [Id]);
                {error, _, _} ->
                    Acc#{Id => Component};
                {{ok, Existing}, _, _} ->
                    Acc#{Id => merge_shipped_package(Existing, Component)}
            end
        end,
        maps:from_list([{identity(C), C} || C <- Base]),
        Release
    ),
    lists:sort(maps:values(Merged)).

merge_shipped_package(Existing, Release) ->
    ensure(
        maps:get(source, Existing) =:= hex andalso maps:get(source, Release) =:= hex andalso
            maps:get(shipped, Existing) =:= false andalso maps:get(shipped, Release) =:= true,
        "Incompatible release component identity",
        []
    ),
    ensure(
        maps:get(integrity, Existing) =:= maps:get(integrity, Release) andalso
            lists:member(runtime, maps:get(groups, Release)) andalso
            lists:all(
                fun(Group) -> lists:member(Group, maps:get(groups, Existing)) end,
                maps:get(groups, Release)
            ),
        "Released package differs from locked source identity",
        []
    ),
    Evidence = lists:usort(
        binary:split(maps:get(evidence, Existing), <<"\n">>, [global]) ++
            binary:split(maps:get(evidence, Release), <<"\n">>, [global])
    ),
    Existing#{
        shipped => true,
        dependencies => lists:usort(
            maps:get(dependencies, Existing) ++ maps:get(dependencies, Release)
        ),
        evidence => iolist_to_binary(lists:join(<<"\n">>, Evidence)),
        artifact_file_count => maps:get(artifact_file_count, Release),
        artifact_manifest_digest => maps:get(artifact_manifest_digest, Release)
    }.

join_tool_otp_dependencies(#{source := {bundled, <<"toolchain:rebar3">>}} = C, BuildIds) ->
    Csv = required(external_otp_applications, C),
    input(is_binary(Csv), "rebar OTP application metadata"),
    Names =
        case Csv of
            <<>> -> [];
            _ -> binary:split(Csv, <<",">>, [global])
        end,
    input(
        lists:all(fun package_name/1, Names) andalso
            length(Names) =:= length(lists:usort(Names)),
        "rebar OTP application metadata"
    ),
    Deps = [
        case maps:find(N, BuildIds) of
            {ok, Id} -> Id;
            error -> fail(1, "Unresolved rebar OTP application: ~ts", [N])
        end
     || N <- Names
    ],
    C#{dependencies => lists:usort(maps:get(dependencies, C) ++ Deps)};
join_tool_otp_dependencies(C, _) ->
    C.

validate_graph(#{profile := Profile, components := Components} = Graph, Profile) when
    is_list(Components)
->
    Artifacts = maps:get(artifacts, Graph, []),
    case proper_list(Artifacts) of
        true -> ok;
        false -> fail(2, "Artifact evidence must be a list", [])
    end,
    case proper_list(Components) of
        true -> ok;
        false -> fail(2, "Inventory components must be a list", [])
    end,
    lists:foreach(fun validate_component/1, Components),
    Ids = [identity(C) || C <- Components],
    ensure(
        length(Ids) =:= length(lists:usort(Ids)),
        "Duplicate component identities",
        []
    ),
    lists:foreach(
        fun(C) ->
            lists:foreach(
                fun(Id) ->
                    ensure(lists:member(Id, Ids), "Unresolved dependency ~tp", [Id])
                end,
                maps:get(dependencies, C)
            )
        end,
        Components
    ),
    lists:foreach(
        fun
            (#{path := Path, sha256 := Hash}) when is_binary(Path) ->
                ensure(valid_hash(Hash), "Invalid artifact digest for ~ts", [Path]);
            (Bad) ->
                fail(1, "Invalid artifact evidence ~tp", [Bad])
        end,
        Artifacts
    );
validate_graph(_, Profile) ->
    fail(1, "Inventory must contain components for selected profile ~p", [Profile]).

validate_component(
    #{
        source := Source,
        name := Name,
        version := Version,
        integrity := Integrity,
        groups := Groups,
        shipped := Shipped,
        dependencies := Dependencies,
        evidence := Evidence
    } = Component
) when
    is_binary(Name),
    byte_size(Name) > 0,
    is_binary(Version),
    byte_size(Version) > 0,
    is_list(Groups),
    is_boolean(Shipped),
    is_list(Dependencies),
    is_binary(Evidence),
    byte_size(Evidence) > 0
->
    case proper_list(Groups) andalso proper_list(Dependencies) of
        true -> ok;
        false -> fail(2, "Component groups and dependencies must be lists: ~ts", [Name])
    end,
    ensure(
        valid_source(Source),
        "Unsupported component source ~p",
        [Source]
    ),
    ensure(valid_integrity(Integrity), "Missing/invalid integrity for ~ts", [Name]),
    ensure(
        Groups =/= [] andalso length(Groups) =:= length(lists:usort(Groups)) andalso
            lists:all(
                fun(G) ->
                    lists:member(G, [runtime, build, documentation, test])
                end,
                Groups
            ),
        "Invalid groups for ~ts",
        [Name]
    ),
    ensure(
        not Shipped orelse lists:member(runtime, Groups),
        "Shipped component lacks runtime attribution: ~ts",
        [Name]
    ),
    ensure(
        length(Dependencies) =:= length(lists:usort(Dependencies)),
        "Duplicate dependency edges for ~ts",
        [Name]
    ),
    ensure(
        component_version(Component),
        "Non-exact version for ~ts: ~ts",
        [Name, Version]
    ),
    ensure(
        case maps:find(hex_package, Component) of
            error -> true;
            {ok, HexPackage} -> Source =:= hex andalso package_name(HexPackage)
        end,
        "Invalid Hex package identity for ~ts",
        [Name]
    );
validate_component(Bad) ->
    fail(1, "Incomplete/invalid component metadata: ~tp", [Bad]).

component_version(#{
    source := {bundled, <<"system:ubuntu:", Release:5/binary, ":amd64">>},
    ecosystem := deb,
    name := Name,
    version := Version,
    purl := Purl
}) when Release =:= <<"24.04">>; Release =:= <<"26.04">> ->
    native_package_name(binary_to_list(Name)) andalso
        native_package_version(binary_to_list(Version)) andalso
        Purl =:= native_package_purl(binary_to_list(Name), binary_to_list(Version), Release);
component_version(#{source := {bundled, <<"otp:", Otp/binary>>}, version := Version} = C) ->
    otp_component_metadata(Otp, Version, C);
component_version(
    #{
        source := {bundled, <<"toolchain:otp:linux-amd64:", Otp/binary>>},
        version := Version
    } = C
) ->
    otp_component_metadata(Otp, Version, C);
component_version(
    #{
        source := {bundled, <<"release:opendsc">>},
        version := Version,
        source_repository := Repository,
        source_revision := Revision
    } = C
) ->
    re:run(Version, "^[0-9]+\\.[0-9]+\\.[0-9]+(?:\\.[0-9]+)?$", [{capture, none}]) =:=
        match andalso
        valid_github_repository(Repository) andalso
        re:run(Revision, "^[0-9a-f]{40}$", [{capture, none}]) =:= match andalso
        not maps:is_key(purl, C) andalso not maps:is_key(ecosystem, C);
component_version(#{
    source := {bundled, <<"release:management">>},
    version := Version,
    source_repository := Repository,
    source_revision := Revision
}) ->
    re:run(Version, "^[0-9]+\\.[0-9]+\\.[0-9]+(?:\\.[0-9]+)?$", [{capture, none}]) =:=
        match andalso
        valid_github_repository(Repository) andalso
        re:run(Revision, "^[0-9a-f]{40}$", [{capture, none}]) =:= match;
component_version(#{
    source := {bundled, _},
    ecosystem := Ecosystem,
    name := Name,
    version := Version,
    purl := Purl
}) ->
    lists:member(Ecosystem, [golang, hex, nuget]) andalso
        Purl =:= package_purl(Ecosystem, Name, Version) andalso
        re:run(
            Version,
            case Ecosystem of
                hex ->
                    "^[0-9]+\\.[0-9]+\\.[0-9]+(?:\\.[0-9]+)?$";
                golang ->
                    "^v[0-9]+\\.[0-9]+\\.[0-9]+(?:-[0-9A-Za-z.-]+)?(?:\\+incompatible)?$";
                nuget ->
                    "^[0-9]+\\.[0-9]+\\.[0-9]+(?:\\.[0-9]+)?(?:-[0-9A-Za-z.-]+)?(?:\\+[0-9A-Za-z.-]+)?$"
            end,
            [{capture, none}]
        ) =:= match;
component_version(#{version := Version} = C) ->
    not maps:is_key(purl, C) andalso not maps:is_key(ecosystem, C) andalso
        re:run(
            Version,
            "^[0-9]+\\.[0-9]+\\.[0-9]+(?:\\.[0-9]+)?$",
            [{capture, none}]
        ) =:= match.

otp_component_metadata(Otp, Version, C) ->
    exact_version(binary_to_list(Otp)) andalso otp_component_version(binary_to_list(Version)) andalso
        maps:get(source_version, C, undefined) =:= Otp andalso
        valid_hash(maps:get(source_digest, C, undefined)) andalso
        not maps:is_key(purl, C) andalso not maps:is_key(ecosystem, C).

identity(#{source := Source, name := Name, version := Version}) ->
    {Source, Name, Version}.

proper_list([]) -> true;
proper_list([_ | Rest]) -> proper_list(Rest);
proper_list(_) -> false.

valid_source({bundled, Asset}) when is_binary(Asset), byte_size(Asset) > 0 -> true;
valid_source(Source) -> lists:member(Source, [hex, bundled, toolchain]).

normalize(Graph) ->
    Graph#{
        components => lists:sort([
            C#{
                groups => lists:sort(maps:get(groups, C)),
                dependencies => lists:sort(maps:get(dependencies, C))
            }
         || C <- maps:get(components, Graph)
        ]),
        artifacts => lists:sort(maps:get(artifacts, Graph, []))
    }.

verify_artifacts(Graph) ->
    lists:foreach(
        fun(#{path := Path, sha256 := Expected}) ->
            ensure(hash(read(Path)) =:= Expected, "Artifact digest mismatch: ~ts", [Path])
        end,
        maps:get(artifacts, Graph, [])
    ).

valid_integrity(<<"sha256:", Hash/binary>>) -> valid_hash(Hash);
valid_integrity(_) -> false.

valid_hash(Hash) when is_binary(Hash) ->
    re:run(Hash, "^[0-9a-f]{64}$", [{capture, none}]) =:= match;
valid_hash(_) ->
    false.

resolved_inventory(Profile) ->
    Lock = tooling_lock(),
    Rebar = rebar_inventory(required(rebar, Lock), rebar_path()),
    ManagementInventory = management_lock_inventory(Lock),
    Base = build_base(),
    Packages = maps:get(packages, Lock),
    Runtime = runtime_packages(Base),
    RuntimePins = maps:get(runtime_packages, Lock, []),
    ensure(
        lists:sort([
            {maps:get(name, P), maps:get(version, P), maps:get(checksum, P)}
         || P <- Runtime
        ]) =:=
            lists:sort([
                {maps:get(name, P), maps:get(version, P), maps:get(checksum, P)}
             || P <- RuntimePins
            ]),
        "Runtime dependency pins differ from native rebar lock",
        []
    ),
    Plugins = [P || P <- Packages, tooling_context(P) =:= plugin],
    Tests = [P || P <- Packages, tooling_context(P) =:= test],
    TestNames = [maps:get(name, P) || P <- Tests],
    TestContextPackages = Runtime ++ [
        #{name => Name, package_name => atom_to_binary(Name)}
     || Name <- TestNames,
        not lists:member(Name, [maps:get(name, P) || P <- Runtime])
    ],
    TestRuntime = [
        P#{
            kind => runtime_test,
            groups => lists:usort([test | maps:get(groups, P)]),
            dependencies => package_dependencies(
                filename:join([Base, "test", "lib", atom_to_list(maps:get(name, P))]),
                TestContextPackages
            )
        }
     || P <- Runtime, not lists:member(maps:get(name, P), TestNames)
    ],
    TestContext = TestRuntime ++ Tests,
    RuntimeComponents = [package(P, Runtime, Base) || P <- Runtime],
    PluginComponents = [package(P, Plugins, Base) || P <- Plugins],
    TestComponents = [package(P, TestContext, Base) || P <- TestContext],
    Management = maps:get(management, Lock),
    ManagementComponents = management_components(Management, ManagementInventory),
    Components = merge_components(
        RuntimeComponents ++ PluginComponents ++ TestComponents ++ ManagementComponents
    ),
    Bundled = bundles(maps:get(documentation, Lock), Base),
    verify_directories(Base, Runtime, Packages),
    Tools = tool_inventories(Lock, Base),
    Graph = #{
        profile => Profile,
        components => Components ++ Bundled ++ Tools ++ Rebar,
        management_core => maps:get(core_dependency, Management),
        management_application => maps:get(application, Management),
        management_elixir_runtime => maps:get(elixir_runtime, Management),
        management_runtime => [
            identity(C)
         || C <- ManagementComponents,
            lists:member(runtime, maps:get(groups, C))
        ],
        native_profiles => #{
            default => [identity(C) || C <- RuntimeComponents],
            test => [identity(C) || C <- TestComponents]
        }
    },
    validate_graph(Graph, Profile),
    Graph.

management_components(Management, #{<<"packages">> := Rows}) ->
    RowsByName = maps:from_list([
        {maps:get(<<"name">>, Row), Row}
     || Row <- Rows
    ]),
    [
        begin
            Name = atom_to_binary(maps:get(name, Package)),
            Row = maps:get(Name, RowsByName),
            HexPackage = maps:get(<<"package">>, Row, Name),
            Version = list_to_binary(maps:get(version, Package)),
            Checksum = list_to_binary(maps:get(checksum, Package)),
            Dependencies = [
                begin
                    Dependency = maps:get(DependencyName, RowsByName),
                    {hex, DependencyName, maps:get(<<"version">>, Dependency)}
                end
             || DependencyName <- maps:get(<<"dependencies">>, Row)
            ],
            #{
                source => hex,
                name => Name,
                hex_package => HexPackage,
                version => Version,
                integrity => <<"sha256:", Checksum/binary>>,
                groups => [management_scope_group(maps:get(scope, Package))],
                shipped => false,
                dependencies => lists:usort(Dependencies),
                evidence => <<"apps/nf/opendsc_management/mix.lock; config/tooling.lock">>
            }
        end
     || Package <- maps:get(packages, Management)
    ].

management_scope_group(runtime) -> runtime;
management_scope_group(type_checking) -> build;
management_scope_group(documentation) -> documentation;
management_scope_group(audit) -> build;
management_scope_group(test) -> test.

management_release_components(Base, Lock, ProjectSource) ->
    Management = maps:get(management, Lock),
    Inventory = get(management_mix_inventory),
    Stage = filename:join(Base, "management-runtime"),
    NativeNames = [maps:get(name, P) || P <- maps:get(runtime_packages, Lock, [])],
    MixComponents = [
        C#{evidence => list_to_binary(StagePath)}
     || C <- management_components(Management, Inventory),
        lists:member(runtime, maps:get(groups, C)),
        not lists:member(binary_to_atom(maps:get(name, C)), NativeNames),
        StagePath <- [
            filename:join([
                Stage,
                binary_to_list(
                    <<(maps:get(name, C))/binary, "-", (maps:get(version, C))/binary>>
                )
            ])
        ]
    ],
    Application = maps:get(application, Management),
    Elixir = maps:get(elixir_runtime, Management),
    ElixirVersion = maps:get(version, Elixir),
    Source = {bundled, list_to_binary("toolchain:elixir:" ++ ElixirVersion)},
    Apps = [
        {
            maps:get(name, Application),
            maps:get(version, Application),
            {bundled, <<"release:management">>},
            maps:get(source_repository, ProjectSource),
            maps:get(source_revision, ProjectSource)
        }
        | [
            {Name, ElixirVersion, Source, maps:get(source_repository, Elixir),
                maps:get(source_revision, Elixir)}
         || Name <- [elixir, eex, logger]
        ]
    ],
    AppComponents = [
        stage_release_component(Stage, Name, Version, AppSource, Repository, Revision)
     || {Name, Version, AppSource, Repository, Revision} <- Apps
    ],
    Components = MixComponents ++ AppComponents,
    Expected = lists:sort([
        filename:basename(binary_to_list(maps:get(evidence, C)))
     || C <- Components
    ]),
    ensure(
        directory_names(Stage) =:= Expected,
        "Staged management runtime application inventory differs from lock",
        []
    ),
    lists:foreach(
        fun(C) ->
            Name = binary_to_atom(maps:get(name, C)),
            Version = binary_to_list(maps:get(version, C)),
            AppFile = filename:join([
                binary_to_list(maps:get(evidence, C)),
                "ebin",
                atom_to_list(Name) ++ ".app"
            ]),
            {ActualName, ActualVersion, _} = application_metadata(term(AppFile), AppFile),
            ensure(
                {ActualName, ActualVersion} =:= {Name, Version},
                "Staged management application identity differs from lock: ~p",
                [Name]
            )
        end,
        Components
    ),
    Components.

stage_release_component(Stage, Name, Version, Source, Repository, Revision) ->
    Directory = filename:join([Stage, atom_to_list(Name) ++ "-" ++ Version]),
    Manifest = release_files(Directory, false),
    #{
        source => Source,
        name => atom_to_binary(Name),
        version => list_to_binary(Version),
        source_repository => iolist_to_binary(Repository),
        source_revision => iolist_to_binary(Revision),
        integrity => <<"sha256:", (hash(term_to_binary(Manifest)))/binary>>,
        groups => [runtime],
        shipped => false,
        dependencies => [],
        evidence => list_to_binary(Directory)
    }.

merge_components(Components) ->
    maps:values(
        lists:foldl(
            fun(C, Acc) ->
                Id = identity(C),
                case maps:find(Id, Acc) of
                    error ->
                        Acc#{Id => C};
                    {ok, Existing} ->
                        ensure(
                            maps:get(integrity, Existing) =:= maps:get(integrity, C) andalso
                                hex_name(Existing) =:= hex_name(C) andalso
                                lists:sort(maps:get(dependencies, Existing)) =:=
                                    lists:sort(maps:get(dependencies, C)),
                            "Incompatible metadata across resolution contexts: ~tp",
                            [Id]
                        ),
                        Evidence = lists:usort(
                            binary:split(
                                maps:get(evidence, Existing),
                                <<"\n">>,
                                [global]
                            ) ++ [maps:get(evidence, C)]
                        ),
                        Acc#{
                            Id => Existing#{
                                groups => lists:usort(
                                    maps:get(groups, Existing) ++ maps:get(groups, C)
                                ),
                                evidence => iolist_to_binary(lists:join(<<"\n">>, Evidence))
                            }
                        }
                end
            end,
            #{},
            Components
        )
    ).

tooling_lock() ->
    Lock = term("config/tooling.lock"),
    case Lock of
        #{
            format := 1,
            packages := Packages,
            management := Management,
            documentation := Doc,
            validator := Validator,
            cyclonedx_specification := CycloneDXSpec,
            scanner := Scanner
        } ->
            input_list(Packages, "tooling packages"),
            lists:foreach(fun locked_package/1, Packages),
            Keys = [{tooling_context(P), maps:get(name, P)} || P <- Packages],
            input(length(Keys) =:= length(lists:usort(Keys)), "duplicate locked package names"),
            lists:foreach(
                fun(P) ->
                    Names = [
                        maps:get(name, Other)
                     || Other <- Packages, tooling_context(Other) =:= tooling_context(P)
                    ],
                    input(
                        lists:all(fun(D) -> lists:member(D, Names) end, maps:get(dependencies, P)),
                        "locked dependency references"
                    )
                end,
                Packages
            ),
            Reachable = reachable_packages(
                [maps:get(name, P) || P <- Packages, maps:get(kind, P) =:= test],
                [P || P <- Packages, tooling_context(P) =:= test],
                []
            ),
            input(
                lists:all(
                    fun(P) ->
                        maps:get(kind, P) =/= test_transitive orelse
                            lists:member(maps:get(name, P), Reachable)
                    end,
                    Packages
                ),
                "unreachable test-transitive package"
            ),
            management_lock(Management),
            documentation_lock(Doc),
            tool_lock(Validator, "validator"),
            cyclonedx_specification_lock(CycloneDXSpec),
            scanner_lock(Scanner),
            Lock;
        _ ->
            fail(
                2,
                "Invalid tooling lock: expected format, packages, management, documentation, validator, CycloneDX specification and scanner",
                []
            )
    end.

cyclonedx_specification_lock(
    #{
        release := Release,
        bom_version := BomVersion,
        validator_input := ValidatorInput
    } = Specification
) when
    map_size(Specification) =:= 3,
    is_list(Release),
    is_list(BomVersion),
    is_list(ValidatorInput)
->
    input(
        re:run(Release, "^[0-9]+\\.[0-9]+\\.[0-9]+$", [{capture, none}]) =:= match,
        "invalid CycloneDX specification release"
    ),
    input(
        re:run(BomVersion, "^[0-9]+\\.[0-9]+$", [{capture, none}]) =:= match,
        "invalid CycloneDX BOM version"
    ),
    ExpectedInput = lists:flatten("v" ++ string:replace(BomVersion, ".", "_", all)),
    input(ValidatorInput =:= ExpectedInput, "CycloneDX validator input differs from BOM version");
cyclonedx_specification_lock(_) ->
    fail(2, "invalid CycloneDX specification lock", []).

management_lock(
    #{
        lockfile := "apps/nf/opendsc_management/mix.lock",
        core_dependency := #{name := opendsc, path := "../opendsc", manager := rebar3},
        application := #{name := opendsc_management, version := "0.1.0"},
        elixir_runtime := #{
            version := "1.20.5",
            source_repository := "https://github.com/elixir-lang/elixir.git",
            source_ref := "v1.20.5",
            source_revision := "4a28692668bef879029291b7ff329a84a1f933bb"
        },
        hex_bootstrap := #{
            version := "2.7.0",
            source_repository := "https://github.com/hexpm/hex.git",
            source_ref := "v2.7.0",
            source_revision := "92cb6a1b10c9b008ccb6fa229f5d9916840dc09d"
        },
        packages := Packages
    } = Management
) when map_size(Management) =:= 6 ->
    input_list(Packages, "management tooling packages"),
    lists:foreach(
        fun
            (
                #{name := Name, version := Version, scope := Scope, checksum := Checksum} = Package
            ) when
                map_size(Package) =:= 4
            ->
                input(
                    is_atom(Name) andalso package_name(atom_to_binary(Name)) andalso
                        exact_version(Version) andalso
                        lists:member(
                            Scope,
                            [runtime, type_checking, documentation, audit, test]
                        ) andalso digest_string(Checksum),
                    "management tooling package"
                );
            (_) ->
                fail(2, "Invalid management tooling package metadata", [])
        end,
        Packages
    ),
    Names = [maps:get(name, P) || P <- Packages],
    input(length(Names) =:= length(lists:usort(Names)), "duplicate management tooling packages"),
    ok;
management_lock(_) ->
    fail(2, "Invalid management tooling lock metadata", []).

management_lock_inventory(Lock) ->
    Inventory = management_mix_inventory(),
    case Inventory of
        #{
            <<"packages">> := Rows,
            <<"application">> :=
                #{<<"name">> := <<"opendsc_management">>, <<"version">> := <<"0.1.0">>},
            <<"elixir_version">> := <<"1.20.5">>,
            <<"otp_release">> := <<"29">>,
            <<"core_dependency">> :=
                #{
                    <<"name">> := <<"opendsc">>,
                    <<"path">> := <<"../opendsc">>,
                    <<"manager">> := <<"rebar3">>
                }
        } ->
            Management = maps:get(management, Lock),
            Expected = maps:from_list([
                {
                    atom_to_binary(maps:get(name, P)),
                    {list_to_binary(maps:get(version, P)), list_to_binary(maps:get(checksum, P))}
                }
             || P <- maps:get(packages, Management)
            ]),
            Actual = maps:from_list([
                begin
                    Name = maps:get(<<"name">>, Row),
                    PackageName = maps:get(<<"package">>, Row, undefined),
                    Version = maps:get(<<"version">>, Row),
                    Checksum = maps:get(<<"checksum">>, Row),
                    input(
                        package_name(Name) andalso package_name(PackageName) andalso
                            exact_version(binary_to_list(Version)) andalso
                            digest_string(binary_to_list(Checksum)),
                        "management Mix lock identity"
                    ),
                    {Name, {Version, Checksum}}
                end
             || Row <- Rows
            ]),
            ensure(
                map_size(Actual) =:= length(Rows) andalso Expected =:= Actual,
                "Management Mix lock differs from config/tooling.lock",
                []
            ),
            lists:foreach(
                fun(Row) ->
                    Dependencies = maps:get(<<"dependencies">>, Row),
                    ensure(
                        lists:all(
                            fun(Name) -> maps:is_key(Name, Actual) end,
                            Dependencies
                        ),
                        "Management Mix lock has an unresolved dependency",
                        []
                    )
                end,
                Rows
            ),
            put(management_mix_inventory, Inventory#{expected => Expected}),
            Inventory;
        _ ->
            fail(2, "Management project core dependency identity differs from tooling lock", [])
    end.

validate_management_release_runtime(Lock) ->
    Management = maps:get(management, Lock),
    Runtime = [
        {maps:get(name, P), maps:get(version, P), maps:get(checksum, P)}
     || P <- maps:get(packages, Management), maps:get(scope, P) =:= runtime
    ],
    ensure(
        lists:all(
            fun(#{name := Name, version := Version, checksum := Checksum}) ->
                lists:member({Name, Version, Checksum}, Runtime)
            end,
            maps:get(runtime_packages, Lock, [])
        ),
        "Native runtime package is absent from management runtime scope",
        []
    ).

management_mix_inventory() ->
    Expression =
        "config = Mix.Project.config(); lock = Mix.Dep.Lock.read(); packages = Enum.map(lock, fn {name, {:hex, package, version, _inner, _managers, dependencies, \"hexpm\", checksum}} -> %{\"name\" => Atom.to_string(name), \"package\" => Atom.to_string(package), \"version\" => version, \"checksum\" => checksum, \"dependencies\" => Enum.map(Enum.filter(dependencies, fn {dependency, _, options} -> not Keyword.get(options, :optional, false) or Map.has_key?(lock, dependency) end), fn {dependency, _, _} -> Atom.to_string(dependency) end)} end); core = case Enum.filter(config[:deps], fn dependency -> elem(dependency, 0) == :opendsc end) do [{:opendsc, options}] -> %{\"name\" => \"opendsc\", \"path\" => Keyword.get(options, :path), \"manager\" => Atom.to_string(Keyword.fetch!(options, :manager))}; _ -> %{} end; application = %{\"name\" => Atom.to_string(config[:app]), \"version\" => config[:version]}; IO.puts(JSON.encode!(%{\"packages\" => packages, \"core_dependency\" => core, \"application\" => application, \"elixir_version\" => System.version(), \"otp_release\" => System.otp_release()}))",
    Root = repository_root(),
    ManagementDir = filename:join([Root, "apps", "nf", "opendsc_management"]),
    Port = start_tool(executable("mix"), [
        binary,
        exit_status,
        use_stdio,
        {args, ["run", "--no-compile", "--no-start", "--no-deps-check", "-e", Expression]},
        {cd, ManagementDir}
    ]),
    case capture_tool(Port, [], 0, 16777216, erlang:monotonic_time(millisecond) + 120000) of
        {0, Output} ->
            Decoded = decode_json(string:trim(Output), "management Mix inventory"),
            case is_map(Decoded) of
                true -> Decoded;
                false -> fail(2, "Invalid management Mix inventory output", [])
            end;
        {Status, _} ->
            fail(2, "Management Mix inventory command failed (exit ~p)", [Status])
    end.

repository_root() ->
    ScriptRoot = filename:dirname(filename:dirname(filename:absname(escript:script_name()))),
    BuildRoots =
        case os:getenv("REBAR_BASE_DIR") of
            false -> [];
            Base -> [filename:absname(Base)]
        end,
    CurrentRoot =
        case file:get_cwd() of
            {ok, CurrentDirectory} -> [CurrentDirectory];
            {error, Reason} -> fail(2, "Cannot locate repository root: ~p", [Reason])
        end,
    case find_repository_root([ScriptRoot | BuildRoots ++ CurrentRoot]) of
        {ok, Root} -> Root;
        error -> fail(2, "Cannot locate repository root from script or build directories", [])
    end.

find_repository_root([]) ->
    error;
find_repository_root([Directory | Rest]) ->
    case find_repository_root_from(Directory) of
        {ok, Root} -> {ok, Root};
        error -> find_repository_root(Rest)
    end.

find_repository_root_from(Directory) ->
    case filelib:is_regular(filename:join([Directory, "apps", "nf", "opendsc_management", "mix.exs"])) of
        true ->
            {ok, Directory};
        false ->
            Parent = filename:dirname(Directory),
            case Parent =:= Directory of
                true -> error;
                false -> find_repository_root_from(Parent)
            end
    end.

scanner_lock(
    #{
        provider := otp_osv_api,
        version := "v1",
        url := "https://api.osv.dev/v1/query"
    } = Scanner
) when map_size(Scanner) =:= 3 ->
    ok;
scanner_lock(_) ->
    fail(2, "Invalid scanner lock", []).

tooling_context(#{kind := test}) -> test;
tooling_context(#{kind := test_transitive}) -> test;
tooling_context(_) -> plugin.

reachable_packages([], _, Seen) ->
    Seen;
reachable_packages([Name | Rest], Packages, Seen) ->
    case lists:member(Name, Seen) of
        true ->
            reachable_packages(Rest, Packages, Seen);
        false ->
            Dependencies = lists:append([
                maps:get(dependencies, P)
             || P <- Packages, maps:get(name, P) =:= Name
            ]),
            reachable_packages(Dependencies ++ Rest, Packages, [Name | Seen])
    end.

locked_package(#{
    name := Name,
    version := Version,
    checksum := Digest,
    kind := Kind,
    groups := Groups,
    dependencies := Deps
}) ->
    input(
        is_atom(Name) andalso exact_version(Version) andalso digest_string(Digest) andalso
            lists:member(Kind, [plugin, test, transitive, test_transitive]) andalso
            valid_groups(Groups) andalso
            atom_list(Deps),
        "locked package"
    );
locked_package(_) ->
    fail(2, "Invalid locked package metadata", []).

documentation_lock(#{assets := Assets, components := Definitions, selected_asset := Selected}) ->
    input_list(Assets, "documentation assets"),
    input(Assets =/= [] andalso nonempty_string(Selected), "documentation assets"),
    input_list(Definitions, "bundled definitions"),
    lists:foreach(
        fun
            (#{name := N, version := V, dependencies := Ds}) ->
                input(
                    is_atom(N) andalso exact_version(V) andalso atom_list(Ds), "bundled definition"
                );
            (_) ->
                fail(2, "Invalid bundled definition", [])
        end,
        Definitions
    ),
    Names = [maps:get(name, C) || C <- Definitions],
    input(length(Names) =:= length(lists:usort(Names)), "duplicate bundled definitions"),
    lists:foreach(
        fun(C) ->
            input(
                lists:all(fun(D) -> lists:member(D, Names) end, maps:get(dependencies, C)),
                "bundled dependency references"
            )
        end,
        Definitions
    ),
    lists:foreach(
        fun
            (#{path := Path, sha256 := Hash, version_overrides := Overrides}) ->
                input(
                    nonempty_string(Path) andalso filename:pathtype(Path) =:= relative andalso
                        not lists:member("..", filename:split(Path)) andalso digest_string(Hash) andalso
                        is_map(Overrides),
                    "documentation asset"
                ),
                input(
                    lists:all(
                        fun({N, V}) -> lists:member(N, Names) andalso exact_version(V) end,
                        maps:to_list(Overrides)
                    ),
                    "bundled version overrides"
                );
            (_) ->
                fail(2, "Invalid documentation asset", [])
        end,
        Assets
    ),
    lists:foreach(
        fun(Definition = #{name := Name, version := Version}) ->
            Versions = lists:usort(
                [Version] ++
                    [
                        maps:get(Name, Overrides)
                     || #{version_overrides := Overrides} <- Assets,
                        maps:is_key(Name, Overrides)
                    ]
            ),
            input(
                lists:all(
                    fun(V) -> documentation_audit_identity(Definition, V) end,
                    Versions
                ),
                "bundled audit identity"
            )
        end,
        Definitions
    ),
    Paths = [maps:get(path, A) || A <- Assets],
    input(
        length(Paths) =:= length(lists:usort(Paths)) andalso
            lists:member(Selected, [filename:basename(P) || P <- Paths]),
        "documentation asset selection"
    );
documentation_lock(_) ->
    fail(2, "Invalid documentation lock", []).

tool_lock(
    #{
        version := Version,
        acquisition := source_build,
        recipe := Recipe,
        recipe_sha256 := RecipeDigest,
        source_revision := Revision,
        nonembedded_packages := Nonembedded,
        assets := Assets
    },
    Name
) ->
    input(exact_version(Version), Name ++ " lock"),
    input(
        Recipe =:= "config/validator-build.config" andalso digest_string(RecipeDigest) andalso
            nonempty_string(Revision) andalso
            re:run(Revision, "^[0-9a-f]{40}$", [{capture, none}]) =:= match,
        Name ++ " source build"
    ),
    input(
        proper_list(Nonembedded) andalso lists:all(fun nonempty_string/1, Nonembedded) andalso
            length(Nonembedded) =:= length(lists:usort(Nonembedded)),
        Name ++ " nonembedded package accounting"
    ),
    input_list(Assets, Name ++ " assets"),
    input(Assets =/= [], Name ++ " assets"),
    lists:foreach(
        fun
            (#{platform := P, filename := Filename, sha256 := Digest} = Asset) ->
                input(
                    lists:member(P, [windows_amd64, linux_amd64]) andalso
                        nonempty_string(Filename) andalso
                        re:run(Filename, "^[A-Za-z0-9][A-Za-z0-9._-]+$", [{capture, none}]) =:=
                            match andalso
                        not maps:is_key(url, Asset) andalso digest_string(Digest),
                    Name ++ " asset"
                );
            (_) ->
                fail(2, "Invalid ~s asset", [Name])
        end,
        Assets
    ),
    Platforms = [maps:get(platform, A) || A <- Assets],
    input(length(Platforms) =:= length(lists:usort(Platforms)), Name ++ " asset platforms");
tool_lock(_, Name) ->
    fail(2, "Invalid ~s lock", [Name]).

input(true, _) -> ok;
input(false, Context) -> fail(2, "Invalid ~ts", [Context]).

input_list(Value, Context) -> input(proper_list(Value), Context).

nonempty_string(Value) ->
    proper_list(Value) andalso Value =/= [] andalso
        lists:all(fun(C) -> is_integer(C) andalso C >= 32 andalso C =< 16#10FFFF end, Value).

exact_version(Value) ->
    nonempty_string(Value) andalso
        re:run(Value, "^[0-9]+\\.[0-9]+\\.[0-9]+(?:\\.[0-9]+)?$", [{capture, none}]) =:= match.

digest_string(Value) ->
    nonempty_string(Value) andalso re:run(Value, "^[0-9a-f]{64}$", [{capture, none}]) =:= match.

atom_list(Value) ->
    proper_list(Value) andalso lists:all(fun is_atom/1, Value) andalso
        length(Value) =:= length(lists:usort(Value)).

valid_groups(Value) ->
    atom_list(Value) andalso Value =/= [] andalso
        lists:all(fun(G) -> lists:member(G, [runtime, build, documentation, test]) end, Value).

properties(Value, Context) ->
    input(
        proper_list(Value) andalso
            lists:all(
                fun
                    ({_, _}) -> true;
                    (_) -> false
                end,
                Value
            ),
        Context
    ),
    Keys = [K || {K, _} <- Value],
    input(length(Keys) =:= length(lists:usort(Keys)), Context),
    Value.

application_metadata({application, Name, Props}, Path) when is_atom(Name) ->
    properties(Props, "application metadata in " ++ Path),
    Version = proplists:get_value(vsn, Props),
    Apps = proplists:get_value(applications, Props, []),
    input(exact_version(Version) andalso atom_list(Apps), "application metadata in " ++ Path),
    {Name, Version, Apps};
application_metadata(_, Path) ->
    fail(2, "Invalid application metadata in ~ts", [Path]).

runtime_packages(Base) ->
    case file:consult("rebar.lock") of
        {ok, [[]]} ->
            [];
        {ok, [{"1.2.0", Entries}, Attributes]} ->
            input_list(Entries, "native package entries"),
            Packages = [native_package(E) || E <- Entries],
            Names = [maps:get(name, P) || P <- Packages],
            input(length(Names) =:= length(lists:usort(Names)), "duplicate native package names"),
            properties(Attributes, "native lock attributes"),
            input(
                lists:all(
                    fun({K, _}) -> lists:member(K, [pkg_hash, pkg_hash_ext]) end,
                    Attributes
                ),
                "native lock attributes"
            ),
            Hashes = native_hashes(pkg_hash, Attributes, Names),
            External = native_hashes(pkg_hash_ext, Attributes, Names),
            [
                begin
                    Name = maps:get(name, P),
                    Dir = filename:join([Base, "default", "lib", atom_to_list(Name)]),
                    Deps = package_dependencies(Dir, Packages),
                    ensure(
                        lists:all(fun(D) -> lists:member(D, Names) end, Deps),
                        "Unresolved native dependency for ~p",
                        [Name]
                    ),
                    P#{
                        checksum => binary_to_list(maps:get(Name, External)),
                        inner_checksum => maps:get(Name, Hashes),
                        dependencies => Deps
                    }
                end
             || P <- Packages
            ];
        {ok, _} ->
            fail(2, "Unsupported native lock format; expected rebar lock 1.2.0", []);
        {error, Reason} ->
            fail(2, "Cannot read rebar.lock: ~ts", [file:format_error(Reason)])
    end.

package_dependencies(Dir, Packages) ->
    {_, Requirements} = package_metadata(Dir),
    PackageAliases = [
        {maps:get(package_name, Package), maps:get(name, Package)}
     || Package <- Packages
    ],
    [
        case lists:keyfind(N, 1, PackageAliases) of
           {_, Alias} -> Alias;
           false -> binary_to_atom(N)
        end
     || {N, Props} <- Requirements,
        not proplists:get_value(<<"optional">>, Props, false) orelse
            lists:keymember(N, 1, PackageAliases)
    ].

native_package({Name, {pkg, PackageName, Version}, Level}) when
    is_binary(Name), is_binary(PackageName), is_binary(Version), is_integer(Level), Level >= 0
->
    input(
        package_name(Name) andalso package_name(PackageName),
        "native package name"
    ),
    V = binary_to_list(Version),
    input(exact_version(V), "native package version"),
    #{
        name => binary_to_atom(Name),
        package_name => PackageName,
        version => V,
        kind => runtime,
        groups => [runtime]
    };
native_package(_) ->
    fail(2, "Unsupported native package source or entry", []).

package_name(Name) ->
    is_binary(Name) andalso byte_size(Name) =< 255 andalso
        re:run(Name, "^[a-z][a-z0-9_]*$", [{capture, none}]) =:= match.

native_hashes(Key, Attributes, Names) ->
    Entries = properties(proplists:get_value(Key, Attributes, []), "native package checksums"),
    Hashes = maps:from_list([
        begin
            input(
                is_binary(N) andalso lists:member(N, [atom_to_binary(Name) || Name <- Names]),
                "native package checksum identity"
            ),
            input(
                is_binary(H) andalso
                    re:run(H, "^[0-9a-fA-F]{64}$", [{capture, none}]) =:= match,
                "native package checksum"
            ),
            Lower = string:lowercase(H),
            input(valid_hash(Lower), "native package checksum"),
            {binary_to_atom(N), Lower}
        end
     || {N, H} <- Entries
    ]),
    case lists:sort(maps:keys(Hashes)) =:= lists:sort(Names) of
        true -> Hashes;
        false -> fail(2, "Missing native package checksum: ~p", [Key])
    end.

package(
    #{
        name := Name,
        version := Version,
        checksum := Checksum,
        kind := Kind,
        groups := Groups,
        dependencies := Deps
    } = Package,
    All,
    Base
) ->
    Dir =
        case Kind of
            test -> filename:join([Base, "test", "lib", atom_to_list(Name)]);
            test_transitive -> filename:join([Base, "test", "lib", atom_to_list(Name)]);
            runtime -> filename:join([Base, "default", "lib", atom_to_list(Name)]);
            runtime_test -> filename:join([Base, "test", "lib", atom_to_list(Name)]);
            _ -> filename:join([Base, "default", "plugins", atom_to_list(Name)])
        end,
    {Metadata, Requirements} = package_metadata(Dir),
    PackageName = maps:get(package_name, Package, atom_to_binary(Name)),
    ensure(
        proplists:get_value(<<"name">>, Metadata) =:= PackageName andalso
            proplists:get_value(<<"version">>, Metadata) =:= list_to_binary(Version),
        "Resolved metadata disagrees with lock: ~p",
        [Name]
    ),
    AppPath = filename:join([Dir, "ebin", atom_to_list(Name) ++ ".app"]),
    {AppName, AppVersion, _} = application_metadata(term(AppPath), AppPath),
    ensure(
        AppName =:= Name andalso AppVersion =:= Version,
        "Stale compiled application identity/version: ~p",
        [Name]
    ),
    Archive = archive(binary_to_atom(PackageName), Version),
    ensure(
        hash(read(Archive)) =:= list_to_binary(Checksum),
        "Package archive checksum mismatch: ~p",
        [Name]
    ),
    case maps:find(inner_checksum, Package) of
        {ok, Inner} ->
            ensure(
                lists:keyfind("CHECKSUM", 1, tar(Archive, [memory])) =:=
                    {"CHECKSUM", string:uppercase(Inner)},
                "Package inner checksum differs from native lock: ~p",
                [Name]
            );
        error ->
            ok
    end,
    verify_package_files(Archive, Dir),
    PackageAliases = [
        {maps:get(package_name, P, atom_to_binary(maps:get(name, P))), maps:get(name, P)}
     || P <- All
    ],
    ActualDeps = lists:sort([
        atom_to_binary(
            case lists:keyfind(N, 1, PackageAliases) of
                {_, Alias} -> Alias;
                false -> binary_to_atom(N)
            end
        )
     || {N, Props} <- Requirements,
        proplists:get_value(<<"optional">>, Props, false) =:= false orelse
            lists:keymember(N, 1, PackageAliases)
    ]),
    ensure(
        ActualDeps =:= lists:sort([atom_to_binary(D) || D <- Deps]),
        "Package dependency closure differs from lock: ~p",
        [Name]
    ),
    case Kind of
        runtime -> ok;
        runtime_test -> ok;
        _ -> verify_tooling_declarations(Dir, Deps, All)
    end,
    #{
        source => hex,
        name => atom_to_binary(Name),
        hex_package => PackageName,
        version => list_to_binary(Version),
        integrity => <<"sha256:", (list_to_binary(Checksum))/binary>>,
        groups => Groups,
        shipped => false,
        dependencies => [package_id(D, All) || D <- Deps],
        evidence => list_to_binary(filename:absname(Dir))
    }.

verify_tooling_declarations(Dir, Dependencies, Packages) ->
    ensure(
        not filelib:is_regular(filename:join(Dir, "rebar.config.script")),
        "Scripted tooling dependency declarations are unsupported: ~ts",
        [Dir]
    ),
    Config = properties(terms(filename:join(Dir, "rebar.config")), "tooling configuration"),
    Profiles = properties(proplists:get_value(profiles, Config, []), "tooling profiles"),
    Prod = properties(proplists:get_value(prod, Profiles, []), "tooling prod profile"),
    DefaultDeps = proplists:get_value(deps, Config, []),
    ProdDeps = proplists:get_value(deps, Prod, []),
    input_list(DefaultDeps, "tooling dependency declarations"),
    input_list(ProdDeps, "tooling dependency declarations"),
    Expected = [{D, binary_to_list(element(3, package_id(D, Packages)))} || D <- Dependencies],
    ensure(
        lists:sort(DefaultDeps ++ ProdDeps) =:= lists:sort(Expected),
        "Tooling dependency declarations differ from exact locked context: ~ts",
        [Dir]
    ).

package_metadata(Dir) ->
    MetadataPath = filename:join(Dir, "hex_metadata.config"),
    Metadata = properties(terms(MetadataPath), "package metadata in " ++ MetadataPath),
    input(
        is_binary(proplists:get_value(<<"name">>, Metadata)) andalso
            is_binary(proplists:get_value(<<"version">>, Metadata)),
        "package metadata in " ++ MetadataPath
    ),
    Requirements = proplists:get_value(<<"requirements">>, Metadata, []),
    properties(Requirements, "package requirements in " ++ MetadataPath),
    lists:foreach(
        fun({N, Props}) ->
            input(
                package_name(N),
                "package requirement identity"
            ),
            properties(Props, "package requirement properties"),
            input(
                is_boolean(proplists:get_value(<<"optional">>, Props, false)),
                "package requirement optional flag"
            )
        end,
        Requirements
    ),
    {Metadata, Requirements}.

package_id(Name, Packages) ->
    case [P || #{name := N} = P <- Packages, N =:= Name] of
        [#{version := Version}] -> {hex, atom_to_binary(Name), list_to_binary(Version)};
        _ -> fail(1, "Unresolved locked dependency ~p", [Name])
    end.

archive(Name, Version) ->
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
    filename:join([
        Cache,
        "hex",
        "hexpm",
        "packages",
        atom_to_list(Name) ++ "-" ++ Version ++ ".tar"
    ]).

verify_package_files(Archive, Dir) ->
    Outer = tar(Archive, [memory]),
    Contents =
        case lists:keyfind("contents.tar.gz", 1, Outer) of
            {_, Bin} -> Bin;
            false -> fail(2, "Missing contents.tar.gz in ~ts", [Archive])
        end,
    lists:foreach(
        fun({Path, Expected}) ->
            ensure(
                filename:pathtype(Path) =/= absolute andalso
                    not lists:member("..", filename:split(Path)),
                "Unsafe archive member ~ts",
                [Path]
            ),
            Actual = read(filename:join(Dir, Path)),
            ensure(
                Actual =:= Expected,
                "Resolved package file differs from archive: ~ts",
                [filename:join(Dir, Path)]
            )
        end,
        tar({binary, Contents}, [memory, compressed])
    ).

tar(Input, Options) ->
    case erl_tar:extract(Input, Options) of
        {ok, Files} -> Files;
        {error, Reason} -> fail(2, "Invalid package archive: ~tp", [Reason])
    end.

verify_directories(Base, Runtime, Packages) ->
    ExpectedPlugins = [
        atom_to_list(maps:get(name, P))
     || P <- Packages,
        tooling_context(P) =:= plugin
    ],
    RuntimeLib =
        ["opendsc"] ++
            [
                atom_to_list(maps:get(name, P))
             || P <- Runtime
            ],
    TestLib = lists:usort(
        RuntimeLib ++
            [
                atom_to_list(maps:get(name, P))
             || P <- Packages, tooling_context(P) =:= test
            ]
    ),
    check_directories(filename:join([Base, "default", "plugins"]), ExpectedPlugins),
    check_directories(filename:join([Base, "default", "lib"]), RuntimeLib),
    check_directories(filename:join([Base, "test", "lib"]), TestLib).

check_directories(Path, Expected) ->
    Actual = [
        filename:basename(D)
     || D <- filelib:wildcard(filename:join(Path, "*")),
        filelib:is_dir(D),
        not lists:prefix(".", filename:basename(D))
    ],
    ensure(
        lists:sort(Actual) =:= lists:sort(Expected),
        "Resolved package directory inventory differs at ~ts: expected ~tp, found ~tp",
        [Path, Expected, Actual]
    ).

bundles(#{assets := Assets, components := Definitions}, Base) ->
    DefinitionsByName = maps:from_list([
        {maps:get(name, Definition), Definition}
     || Definition <- Definitions
    ]),
    lists:flatmap(
        fun(
            #{
                path := Relative,
                sha256 := Digest,
                version_overrides := Overrides
            }
        ) ->
            Path = filename:join([Base, "default", "plugins", "rebar3_ex_doc", Relative]),
            ensure(
                hash(read(Path)) =:= list_to_binary(Digest),
                "Bundled executable checksum mismatch: ~ts",
                [Path]
            ),
            Apps = bundled_apps(Path),
            Expected = lists:sort([
                {
                    maps:get(name, C),
                    maps:get(maps:get(name, C), Overrides, maps:get(version, C)),
                    lists:sort(maps:get(dependencies, C))
                }
             || C <- Definitions
            ]),
            ensure(Apps =:= Expected, "Bundled application metadata differs: ~ts", [Path]),
            Source = {bundled, list_to_binary(Relative)},
            [
                maps:merge(
                    #{
                        source => Source,
                        name => atom_to_binary(N),
                        version => list_to_binary(V),
                        integrity => <<"sha256:", (list_to_binary(Digest))/binary>>,
                        groups => [documentation],
                        shipped => false,
                        dependencies => [
                            {Source, atom_to_binary(D),
                                list_to_binary(
                                    element(2, lists:keyfind(D, 1, Apps))
                                )}
                         || D <- Ds
                        ],
                        evidence => list_to_binary(filename:absname(Path))
                    },
                    bundled_audit_metadata(maps:get(N, DefinitionsByName), V)
                )
             || {N, V, Ds} <- Apps
            ]
        end,
        Assets
    ).

documentation_audit_identity(#{name := Name, ecosystem := hex} = Definition, Version) ->
    package_name(atom_to_binary(Name)) andalso
        exact_version(Version) andalso
        not maps:is_key(source_repository, Definition) andalso
        not maps:is_key(source_revisions, Definition);
documentation_audit_identity(
    #{name := Name, source_repository := Repository, source_revisions := Revisions} = Definition,
    Version
) ->
    is_atom(Name) andalso
        nonempty_string(Repository) andalso
        lists:all(fun(C) -> C =< 127 end, Repository) andalso
        valid_github_repository(list_to_binary(Repository)) andalso
        is_map(Revisions) andalso
        maps:is_key(Version, Revisions) andalso
        lists:all(
            fun({RevisionVersion, Revision}) ->
                exact_version(RevisionVersion) andalso
                    nonempty_string(Revision) andalso
                    lists:all(fun(C) -> C =< 127 end, Revision) andalso
                    re:run(Revision, "^[0-9a-f]{40}$", [{capture, none}]) =:= match
            end,
            maps:to_list(Revisions)
        ) andalso
        not maps:is_key(ecosystem, Definition);
documentation_audit_identity(_, _) ->
    false.

bundled_audit_metadata(#{name := Name, ecosystem := hex}, Version) ->
    NameBinary = atom_to_binary(Name),
    VersionBinary = list_to_binary(Version),
    #{
        ecosystem => hex,
        purl => package_purl(hex, NameBinary, VersionBinary)
    };
bundled_audit_metadata(
    #{source_repository := Repository, source_revisions := Revisions},
    Version
) ->
    Revision = maps:get(Version, Revisions),
    #{
        source_repository => list_to_binary(Repository),
        source_revision => list_to_binary(Revision)
    }.

bundled_apps(Path) ->
    [
        {N, V, lists:sort([D || D <- Ds, not lists:member(D, [kernel, stdlib, compiler])])}
     || {N, V, Ds} <- bundled_application_metadata(Path)
    ].

bundled_application_metadata(Path) ->
    Sections =
        case escript:extract(Path, []) of
            {ok, S} -> S;
            {error, Reason} -> fail(2, "Cannot inspect bundled executable: ~tp", [Reason])
        end,
    Archive = proplists:get_value(archive, Sections),
    input(is_binary(Archive), "bundled executable archive in " ++ Path),
    Files =
        case zip:extract(Archive, [memory]) of
            {ok, F} -> F;
            {error, Reason2} -> fail(2, "Cannot inspect bundled applications: ~tp", [Reason2])
        end,
    lists:sort([
        begin
            {N, Version, Applications} = application_metadata(parse_term(Bin, Path), Path),
            {N, Version, lists:sort(Applications)}
        end
     || {Name, Bin} <- Files, filename:extension(Name) =:= ".app"
    ]).

rebar_lock(#{
    version := Version,
    sha256 := Digest,
    windows_launcher_sha256 := LauncherDigest,
    source_repository := Repository,
    source_ref := Reference,
    source_revision := Revision,
    components := Definitions,
    otp_applications := Otp
}) ->
    input(
        exact_version(Version) andalso lists:prefix("3.", Version) andalso
            digest_string(Digest) andalso digest_string(LauncherDigest) andalso
            Repository =:= "https://github.com/erlang/rebar3.git" andalso
            Reference =:= Version andalso is_list(Revision) andalso
            re:run(Revision, "^[0-9a-f]{40}$", [{capture, none}]) =:= match,
        "rebar3 executable lock"
    ),
    input_list(Definitions, "rebar3 bundled definitions"),
    input(Definitions =/= [] andalso atom_list(Otp), "rebar3 bundled definitions"),
    lists:foreach(
        fun
            (#{name := N, version := V, dependencies := Ds}) ->
                input(
                    is_atom(N) andalso package_name(atom_to_binary(N)) andalso
                        exact_version(V) andalso atom_list(Ds),
                    "rebar3 bundled definition"
                );
            (_) ->
                fail(2, "Invalid rebar3 bundled definition", [])
        end,
        Definitions
    ),
    Names = [maps:get(name, D) || D <- Definitions],
    input(
        atom_list(Names) andalso not lists:any(fun(N) -> lists:member(N, Otp) end, Names),
        "duplicate/overlapping rebar3 bundled definitions"
    ),
    input(
        lists:all(
            fun(D) ->
                lists:all(fun(N) -> lists:member(N, Names ++ Otp) end, maps:get(dependencies, D))
            end,
            Definitions
        ),
        "rebar3 bundled dependency references"
    ),
    input(
        lists:sort(Otp) =:=
            lists:usort([
                N
             || D <- Definitions, N <- maps:get(dependencies, D), lists:member(N, Otp)
            ]),
        "unused rebar3 OTP dependency classifications"
    ),
    input(
        [maps:get(version, D) || D <- Definitions, maps:get(name, D) =:= rebar] =:=
            [Version],
        "rebar3 root version"
    );
rebar_lock(_) ->
    fail(2, "Invalid rebar3 executable lock", []).

rebar_inventory(Lock, Launcher) ->
    rebar_lock(Lock),
    Version = maps:get(version, Lock),
    Pins = [
        string:lexemes(string:trim(hd(binary:split(Line, <<"#">>))), " \t\r")
     || Line <- binary:split(read(".tool-versions"), <<"\n">>, [global])
    ],
    ensure(
        [P || P <- Pins, P =/= [], hd(P) =:= <<"rebar">>] =:=
            [[<<"rebar">>, list_to_binary(Version)]],
        "Rebar3 executable lock differs from toolchain pin",
        []
    ),
    Path =
        case string:lowercase(filename:extension(Launcher)) of
            ".cmd" ->
                ensure(
                    hash(read(Launcher)) =:=
                        list_to_binary(maps:get(windows_launcher_sha256, Lock)),
                    "Rebar3 launcher digest differs from lock: ~ts",
                    [Launcher]
                ),
                filename:rootname(Launcher);
            ".bat" ->
                fail(2, "Unsupported rebar3 launcher: ~ts", [Launcher]);
            _ ->
                Launcher
        end,
    Digest = list_to_binary(maps:get(sha256, Lock)),
    ensure(hash(read(Path)) =:= Digest, "Rebar3 executable digest differs from lock: ~ts", [Path]),
    Apps = bundled_application_metadata(Path),
    Expected = lists:sort([
        {maps:get(name, D), maps:get(version, D), lists:sort(maps:get(dependencies, D))}
     || D <- maps:get(components, Lock)
    ]),
    ensure(Apps =:= Expected, "Rebar3 bundled application metadata differs: ~ts", [Path]),
    Source = {bundled, <<"toolchain:rebar3">>},
    Otp = maps:get(otp_applications, Lock),
    [
        #{
            source => Source,
            name => atom_to_binary(N),
            version => list_to_binary(V),
            integrity => <<"sha256:", Digest/binary>>,
            integrity_scope => <<"escript-archive">>,
            attribution_scope =>
                <<"reviewed-escript-bundle-and-source-tag-association-not-build-attestation">>,
            groups => [build, documentation, test],
            shipped => false,
            source_repository => list_to_binary(maps:get(source_repository, Lock)),
            source_revision => list_to_binary(maps:get(source_revision, Lock)),
            dependencies => [
                {Source, atom_to_binary(D), list_to_binary(element(2, lists:keyfind(D, 1, Apps)))}
             || D <- Ds, not lists:member(D, Otp)
            ],
            external_otp_applications => iolist_to_binary(
                lists:join(
                    ",",
                    [atom_to_binary(D) || D <- Ds, lists:member(D, Otp)]
                )
            ),
            evidence => iolist_to_binary([
                filename:absname(Path),
                "\nconfig/tooling.lock:rebar\n.tool-versions"
            ])
        }
     || {N, V, Ds} <- Apps
    ].

build_base() ->
    case os:getenv("REBAR_BASE_DIR") of
        false -> "_build";
        Base -> Base
    end.

release_lock(
    #{
        version := Version,
        erts := Erts,
        source_root := SourceRoot,
        source_repository := Repository,
        source_ref := Reference,
        source_revision := Revision,
        source_sha256 := Digest,
        applications := Apps
    } = Otp
) ->
    input(
        exact_version(Version) andalso lists:prefix("29.", Version) andalso
            exact_version(Erts) andalso digest_string(Digest) andalso
            Repository =:= "https://github.com/erlang/otp.git" andalso
            Reference =:= "OTP-" ++ Version andalso is_list(Revision) andalso
            re:run(Revision, "^[0-9a-f]{40}$", [{capture, none}]) =:= match andalso
            SourceRoot =:= "otp_src_" ++ Version,
        "OTP release source lock"
    ),
    input_list(Apps, "OTP release application lock"),
    input(Apps =/= [], "OTP release application lock"),
    lists:foreach(
        fun
            ({N, V}) ->
                input(
                    is_atom(N) andalso package_name(atom_to_binary(N)) andalso
                        otp_component_version(V),
                    "OTP release application lock"
                );
            (_) ->
                fail(2, "Invalid OTP release application lock", [])
        end,
        Apps
    ),
    input(atom_list([N || {N, _} <- Apps]), "duplicate OTP release applications"),
    otp_source_relocations(maps:get(source_relocations, Otp, []), Apps),
    case maps:find(erts_files, Otp) of
        {ok, Files} -> validate_erts_files(Files);
        error -> ok
    end;
release_lock(_) ->
    fail(2, "Invalid OTP release source lock", []).

validate_erts_files(Files) ->
    input_list(Files, "ERTS release files"),
    input(
        Files =/= [] andalso length(Files) =:= length(lists:usort(Files)) andalso
            lists:all(
                fun(F) ->
                    nonempty_string(F) andalso
                        re:run(F, "^[A-Za-z0-9][A-Za-z0-9._-]*$", [{capture, none}]) =:= match
                end,
                Files
            ),
        "ERTS release files"
    ).

otp_source_relocations(Relocations, Apps) ->
    input_list(Relocations, "OTP source relocations"),
    lists:foreach(
        fun
            ({N, From, To}) ->
                input(
                    lists:keymember(N, 1, Apps) andalso otp_source_path(From) andalso
                        otp_source_path(To) andalso From =/= To,
                    "OTP source relocation"
                );
            (_) ->
                fail(2, "Invalid OTP source relocation", [])
        end,
        Relocations
    ),
    Keys = [{N, From} || {N, From, _} <- Relocations],
    input(length(Keys) =:= length(lists:usort(Keys)), "duplicate OTP source relocations").

otp_source_path(Path) ->
    nonempty_string(Path) andalso
        re:run(
            Path,
            "^(?:src|include|ebin|c_src)/[A-Za-z0-9_][A-Za-z0-9_./+-]*$",
            [{capture, none}]
        ) =:= match andalso
        not lists:any(
            fun(P) -> lists:member(P, ["", ".", ".."]) end,
            string:split(Path, "/", all)
        ).

release_configuration(AppRoot, Applications) ->
    Manifest = application_manifest_path("."),
    Expected = application_metadata(term(Manifest), Manifest),
    AppPath = filename:join([AppRoot, "ebin", "opendsc.app"]),
    ensure(
        Expected =:= application_metadata(term(AppPath), AppPath),
        "Resolved release application differs from project metadata",
        []
    ),
    {Project, Version, Dependencies} = Expected,
    input(Project =:= opendsc, "release project application"),
    Config = properties(terms("rebar.config"), "release build configuration"),
    RelxConfig = proplists:get_value(relx, Config, []),
    input_list(RelxConfig, "relx configuration"),
    Relx = properties(
        [
            case Entry of
                {release, Identity, Roots0} -> {release, {Identity, Roots0}};
                {Key, Value} -> {Key, Value};
                _ -> fail(2, "Invalid relx configuration entry: ~tp", [Entry])
            end
         || Entry <- RelxConfig
        ],
        "relx configuration"
    ),
    case proplists:get_value(release, Relx) of
        {{opendsc, Version}, Roots0} ->
            Roots = release_root_applications(Roots0),
            input(atom_list(Roots) andalso lists:member(opendsc, Roots), "release roots"),
            release_configuration_applications(
                Dependencies, Roots, maps:remove(Project, Applications)
            );
        _ ->
            fail(1, "Configured release identity differs from project metadata", [])
    end,
    input(
        proplists:get_value(include_erts, Relx) =:= true andalso
            proplists:get_value(dev_mode, Relx) =:= false andalso
            proplists:get_value(include_src, Relx, true) =:= true,
        "release requires included ERTS/source and dev_mode=false"
    ).

release_root_applications(Roots) ->
    input_list(Roots, "release roots"),
    lists:map(
        fun
            (Name) when is_atom(Name) ->
                Name;
            ({Name, Type}) when
                is_atom(Name),
                (Type =:= permanent orelse Type =:= transient orelse Type =:= temporary orelse
                    Type =:= load orelse Type =:= none)
            ->
                Name;
            (_) ->
                fail(2, "Invalid release roots", [])
        end,
        Roots
    ).

release_configuration_applications(Dependencies, Roots, Applications) ->
    Reached = release_application_closure(
        Dependencies ++ Roots, Applications, #{opendsc => true}
    ),
    Unreachable = lists:sort(maps:keys(maps:without(maps:keys(Reached), Applications))),
    ensure(
        Unreachable =:= [],
        "Locked release applications are not reachable from configured roots: ~tp",
        [Unreachable]
    ).

release_application_closure([], _, Reached) ->
    Reached;
release_application_closure([Name | Rest], Applications, Reached) ->
    case maps:is_key(Name, Reached) of
        true ->
            release_application_closure(Rest, Applications, Reached);
        false ->
            case maps:find(Name, Applications) of
                {ok, Dependencies} ->
                    release_application_closure(
                        Dependencies ++ Rest, Applications, Reached#{Name => true}
                    );
                error ->
                    fail(1, "Release application lacks lock attribution: ~p", [Name])
            end
    end.

release_inventory(Release0, Archive0, Otp, OtpRoot, AppRoot, RuntimeComponents, ProjectSource) ->
    release_lock(Otp),
    validate_project_source(ProjectSource),
    input_list(RuntimeComponents, "resolved runtime components"),
    lists:foreach(fun validate_component/1, RuntimeComponents),
    Release = filename:absname(Release0),
    Archive =
        case Archive0 of
            undefined -> undefined;
            _ -> filename:absname(Archive0)
        end,
    Version = maps:get(version, Otp),
    SourceDigest = list_to_binary(maps:get(source_sha256, Otp)),
    ArchiveBytes =
        case Archive of
            undefined ->
                undefined;
            _ ->
                ArchiveContents = read(Archive),
                ensure(
                    hash(ArchiveContents) =:= SourceDigest,
                    "OTP source archive digest mismatch: ~ts",
                    [Archive]
                ),
                ArchiveContents
        end,
    SourceVersion =
        case ArchiveBytes of
            undefined ->
                list_to_binary(Version);
            _ ->
                SourceFile = maps:get(source_root, Otp) ++ "/OTP_VERSION",
                case
                    erl_tar:extract(
                        {binary, ArchiveBytes}, [compressed, memory, {files, [SourceFile]}]
                    )
                of
                    {ok, [{SourceFile, SourceFileBytes}]} -> string:trim(SourceFileBytes);
                    Other -> fail(2, "Cannot inspect OTP source archive version: ~tp", [Other])
                end
        end,
    InstalledVersion = string:trim(read(filename:join([OtpRoot, "releases", "29", "OTP_VERSION"]))),
    ensure(
        SourceVersion =:= list_to_binary(Version) andalso InstalledVersion =:= SourceVersion,
        "Source/installed OTP version differs from release pin",
        []
    ),
    AppPath = filename:join([AppRoot, "ebin", "opendsc.app"]),
    {AppName, AppVersion, _} = application_metadata(term(AppPath), AppPath),
    input(AppName =:= opendsc, "release project application"),
    RelPath = filename:join([Release, "releases", AppVersion, "opendsc.rel"]),
    {Erts, Entries} = release_manifest(term(RelPath), AppVersion),
    ensure(Erts =:= maps:get(erts, Otp), "Release ERTS version differs from lock", []),
    ensure(
        [N || N <- directory_names(Release), lists:prefix("erts-", N)] =:= ["erts-" ++ Erts],
        "Actual ERTS directory membership differs from manifest",
        []
    ),
    RuntimeApplications = [
        {binary_to_atom(maps:get(name, C)), binary_to_list(maps:get(version, C))}
     || C <- RuntimeComponents
    ],
    RuntimeByName = maps:from_list([
        {binary_to_atom(maps:get(name, C)), C}
     || C <- RuntimeComponents
    ]),
    input(
        length(RuntimeApplications) =:= length(lists:usort([N || {N, _} <- RuntimeApplications])),
        "duplicate resolved runtime applications"
    ),
    Expected = maps:get(applications, Otp) ++ RuntimeApplications ++ [{opendsc, AppVersion}],
    ensure(
        lists:sort(Entries) =:= lists:sort(Expected),
        "Actual release application identities differ from lock",
        []
    ),
    Library = filename:join(Release, "lib"),
    ensure(
        lists:sort(directory_names(Library)) =:=
            lists:sort([atom_to_list(N) ++ "-" ++ V || {N, V} <- Entries]),
        "Actual release library directories differ from manifest",
        []
    ),
    Source = {bundled, list_to_binary("otp:" ++ Version)},
    ErtsId = {Source, <<"erts">>, list_to_binary(Erts)},
    OtpIds = maps:from_list([
        {N, {
            case N of
                opendsc -> {bundled, <<"release:opendsc">>};
                _ -> Source
            end,
            atom_to_binary(N),
            list_to_binary(V)
        }}
     || {N, V} <- Entries
    ]),
    Ids = maps:merge(
        OtpIds,
        maps:from_list([
            {binary_to_atom(maps:get(name, C)), identity(C)}
         || C <- RuntimeComponents
        ])
    ),
    Common = #{
        groups => [runtime], shipped => true, integrity_scope => <<"release-files">>
    },
    OtpEvidence = Common#{
        source => Source,
        source_repository => list_to_binary(maps:get(source_repository, Otp)),
        source_revision => list_to_binary(maps:get(source_revision, Otp)),
        source_digest => SourceDigest,
        source_version => list_to_binary(Version),
        source_files_scope => <<"release-files-only">>
    },
    ResolvedApplications = [
        begin
            DirName = atom_to_list(N) ++ "-" ++ V,
            Shipped = filename:join(Library, DirName),
            Resolved =
                case maps:find(N, RuntimeByName) of
                    {ok, ResolvedRuntimeComponent} ->
                        binary_to_list(maps:get(evidence, ResolvedRuntimeComponent));
                    error ->
                        case N of
                            opendsc -> AppRoot;
                            _ -> filename:join([OtpRoot, "lib", DirName])
                        end
                end,
            AppFile = filename:join([Shipped, "ebin", atom_to_list(N) ++ ".app"]),
            ResolvedApp = filename:join([Resolved, "ebin", atom_to_list(N) ++ ".app"]),
            Metadata = release_application_declaration(term(ResolvedApp), ResolvedApp),
            ensure(
                Metadata =:= release_application_declaration(term(AppFile), AppFile),
                "Release application metadata differs from resolved artifact: ~p",
                [N]
            ),
            {ResolvedName, ResolvedVersion, DeclaredDeps, OptionalDeps} = Metadata,
            Deps = [
                D
             || D <- DeclaredDeps,
                not lists:member(D, OptionalDeps) orelse maps:is_key(D, Ids)
            ],
            ensure(
                ResolvedName =:= N andalso ResolvedVersion =:= V,
                "Installed release application identity differs from lock: ~p",
                [N]
            ),
            ensure(
                lists:all(fun(D) -> maps:is_key(D, Ids) end, Deps),
                "Release application has unresolved dependencies: ~p",
                [N]
            ),
            Manifest = release_files(Shipped, false),
            ExtraParts =
                case {N, maps:find(N, RuntimeByName)} of
                    {asn1, error} -> ["c_src"];
                    {_, {ok, _}} -> ["lib"];
                    _ -> []
                end,
            ensure(
                Manifest =:= resolved_release_files(Resolved, ExtraParts),
                "Release files differ from resolved component: ~p",
                [N]
            ),
            ReleaseDependencies = lists:usort([ErtsId | [maps:get(D, Ids) || D <- Deps]]),
            Evidence = iolist_to_binary([
                RelPath,
                "\n",
                Shipped,
                "\n",
                Resolved,
                case {N, Archive} of
                    {opendsc, _} -> [];
                    {_, undefined} -> [];
                    {_, _} -> ["\n", Archive]
                end
            ]),
            Component =
                case maps:find(N, RuntimeByName) of
                    {ok, RuntimeReleaseComponent} ->
                        RuntimeReleaseComponent#{
                            shipped => true,
                            artifact_file_count => integer_to_binary(length(Manifest)),
                            artifact_manifest_digest => hash(term_to_binary(Manifest)),
                            dependencies => lists:usort(
                                maps:get(dependencies, RuntimeReleaseComponent) ++
                                    ReleaseDependencies
                            ),
                            evidence => Evidence
                        };
                    error ->
                        Definition =
                            case N of
                                opendsc ->
                                    Common#{
                                        source => {bundled, <<"release:opendsc">>},
                                        source_repository =>
                                            maps:get(source_repository, ProjectSource),
                                        source_revision => maps:get(source_revision, ProjectSource)
                                    };
                                _ ->
                                    OtpEvidence
                            end,
                        Definition#{
                            name => atom_to_binary(N),
                            version => list_to_binary(V),
                            integrity => <<"sha256:", (hash(term_to_binary(Manifest)))/binary>>,
                            artifact_file_count => integer_to_binary(length(Manifest)),
                            dependencies => ReleaseDependencies,
                            evidence => Evidence
                        }
                end,
            {N, Deps, Component}
        end
     || {N, V} <- Entries
    ],
    ErtsDir = filename:join(Release, "erts-" ++ Erts),
    ErtsManifest = release_files(ErtsDir, false),
    ErtsFiles = observed_erts_files(OtpRoot, Erts),
    verify_release_erts(ErtsManifest, OtpRoot, Erts, ErtsFiles),
    Runtime = OtpEvidence#{
        name => <<"erts">>,
        version => list_to_binary(Erts),
        integrity => <<"sha256:", (hash(term_to_binary(ErtsManifest)))/binary>>,
        artifact_file_count => integer_to_binary(length(ErtsManifest)),
        dependencies => [],
        evidence => iolist_to_binary([
            RelPath,
            "\n",
            ErtsDir,
            "\n",
            OtpRoot,
            case Archive of
                undefined -> [];
                _ -> ["\n", Archive]
            end
        ])
    },
    Cs = [C || {_, _, C} <- ResolvedApplications],
    Attributed =
        case ArchiveBytes of
            undefined -> Cs;
            _ -> release_source_attribution(Cs, Release, ArchiveBytes, Otp)
        end,
    Graph = #{
        profile => test,
        components => Attributed ++ [Runtime],
        native => #{},
        application_dependencies => maps:from_list([
            {N, Deps}
         || {N, Deps, _} <- ResolvedApplications
        ])
    },
    validate_graph(Graph, test),
    Graph.

verify_release_erts(ErtsManifest, OtpRoot, Erts, ErtsFiles) ->
    ExpectedErts = [list_to_binary("bin/" ++ F) || F <- ErtsFiles],
    ensure(
        lists:sort([P || {P, _, _} <- ErtsManifest]) =:= lists:sort(ExpectedErts),
        "Actual ERTS file membership differs from lock",
        []
    ),
    InstalledErts = lists:sort(
        lists:append([
            release_files(filename:join(OtpRoot, "erts-" ++ Erts), ["bin", F], true, 0)
         || F <- ErtsFiles
        ])
    ),
    ensure(
        ErtsManifest =:= InstalledErts,
        "Release files differ from installed ERTS",
        []
    ),
    ok.

observed_erts_files(OtpRoot, Erts) ->
    Files = release_files(filename:join(OtpRoot, "erts-" ++ Erts), ["bin"], true, 0),
    Names = [
        binary_to_list(Name)
     || {<<"bin/", Name/binary>>, _, _} <- Files,
        binary:match(Name, <<"/">>) =:= nomatch
    ],
    ensure(
        Names =/= [] andalso length(Names) =:= length(Files),
        "Observed ERTS bin directory contains unsupported entries",
        []
    ),
    validate_erts_files(Names),
    Names.

release_source_attribution(Components, Release, ArchiveBytes, Otp) ->
    Sources = [
        {bundled, list_to_binary(Prefix ++ maps:get(version, Otp))}
     || Prefix <- ["otp:", "toolchain:otp:linux-amd64:"]
    ],
    Relocations = maps:from_list([
        {{atom_to_binary(N), list_to_binary(From)}, list_to_binary(To)}
     || {N, From, To} <- maps:get(source_relocations, Otp, [])
    ]),
    Inputs = [
        begin
            Name = maps:get(name, C),
            Directory = filename:join([
                Release,
                "lib",
                binary_to_list(<<Name/binary, "-", (maps:get(version, C))/binary>>)
            ]),
            Files = [
                {Path, Digest,
                    iolist_to_binary([
                        maps:get(source_root, Otp),
                        "/lib/",
                        Name,
                        "/",
                        maps:get({Name, Path}, Relocations, Path)
                    ])}
             || {Path, Digest, _} <- release_files(Directory, false),
                lists:member(
                    hd(binary:split(Path, <<"/">>)),
                    [<<"src">>, <<"ebin">>, <<"include">>]
                )
            ],
            input(Files =/= [], "OTP archive source/BEAM/include files"),
            {identity(C), Name, Files}
        end
     || C <- Components, lists:member(maps:get(source, C), Sources)
    ],
    Used = lists:usort([
        {Name, Path}
     || {_, Name, Files} <- Inputs,
        {Path, _, _} <- Files,
        maps:is_key({Name, Path}, Relocations)
    ]),
    ensure(
        Used =:= lists:sort(maps:keys(Relocations)),
        "OTP source relocation membership differs from release",
        []
    ),
    Paths = lists:usort([
        binary_to_list(Origin)
     || {_, _, Files} <- Inputs,
        {_, _, Origin} <- Files
    ]),
    Extracted =
        case erl_tar:extract({binary, ArchiveBytes}, [compressed, memory, {files, Paths}]) of
            {ok, Entries} -> Entries;
            Other -> fail(2, "Cannot inspect OTP source archive files: ~tp", [Other])
        end,
    input(
        length(Extracted) =:= length(lists:usort([P || {P, _} <- Extracted])),
        "duplicate OTP source archive files"
    ),
    Contents = maps:from_list([{list_to_binary(P), hash(Bytes)} || {P, Bytes} <- Extracted]),
    Properties = maps:from_list([
        begin
            Manifest = [
                begin
                    ensure(
                        maps:is_key(Origin, Contents),
                        "Missing OTP source archive file: ~ts",
                        [Origin]
                    ),
                    ensure(
                        maps:get(Origin, Contents) =:= Digest,
                        "Source archive file differs from shipped OTP file: ~ts",
                        [Path]
                    ),
                    #{<<"path">> => Path, <<"origin">> => Origin, <<"sha256">> => Digest}
                end
             || {Path, Digest, Origin} <- Files
            ],
            {Id, #{
                source_files_scope => <<"source-beam-include-archive-files">>,
                source_file_count => integer_to_binary(length(Manifest)),
                source_file_manifest => iolist_to_binary(json:encode(Manifest))
            }}
        end
     || {Id, _, Files} <- Inputs
    ]),
    [maps:merge(C, maps:get(identity(C), Properties, #{})) || C <- Components].

release_manifest({release, {"opendsc", Version}, {erts, Erts}, Entries}, Version) ->
    input(exact_version(Erts), "release ERTS version"),
    input_list(Entries, "release applications"),
    Applications = lists:map(
        fun
            ({N, V}) ->
                validate_release_application(N, V),
                {N, V};
            ({N, V, Type}) when
                Type =:= permanent;
                Type =:= transient;
                Type =:= temporary;
                Type =:= load;
                Type =:= none
            ->
                validate_release_application(N, V),
                {N, V};
            (_) ->
                fail(2, "Unsupported release applications", [])
        end,
        Entries
    ),
    input(atom_list([N || {N, _} <- Applications]), "duplicate release applications"),
    {Erts, Applications};
release_manifest(_, _) ->
    fail(2, "Invalid or unsupported release manifest", []).

validate_release_application(Name, Version) ->
    input(
        is_atom(Name) andalso package_name(atom_to_binary(Name)) andalso
            otp_component_version(Version),
        "release applications"
    ).

otp_component_version(Version) ->
    nonempty_string(Version) andalso
        re:run(Version, "^[0-9]+\\.[0-9]+(?:\\.[0-9]+){0,2}$", [{capture, none}]) =:= match.

release_application_metadata(Term, Path) ->
    {Name, Version, Apps, Optional} = release_application_declaration(Term, Path),
    input(Optional =:= [], "no optional OTP build applications in " ++ Path),
    {Name, Version, Apps}.

release_application_declaration({application, Name, Props}, Path) when is_atom(Name) ->
    properties(Props, "release application metadata in " ++ Path),
    Version = proplists:get_value(vsn, Props),
    Apps = proplists:get_value(applications, Props, []),
    Optional = proplists:get_value(optional_applications, Props, []),
    input(
        otp_component_version(Version) andalso atom_list(Apps) andalso atom_list(Optional) andalso
            lists:all(fun(App) -> lists:member(App, Apps) end, Optional) andalso
            proplists:get_value(included_applications, Props, []) =:= [],
        "supported release application metadata in " ++ Path
    ),
    {Name, Version, Apps, Optional};
release_application_declaration(_, Path) ->
    fail(2, "Invalid release application metadata in ~ts", [Path]).

directory_names(Path) ->
    case file:list_dir(Path) of
        {ok, Names} ->
            lists:sort(Names);
        {error, Reason} ->
            fail(2, "Cannot inspect release directory ~ts: ~ts", [Path, file:format_error(Reason)])
    end.

resolved_release_files(Root, ExtraParts) ->
    lists:sort(
        lists:append([
            case file:read_file_info(filename:join(Root, Part)) of
                {ok, #file_info{type = directory}} ->
                    release_files(Root, [Part], true, 0);
                {error, enoent} when Part =/= "ebin" ->
                    [];
                {error, Reason} ->
                    fail(
                        2,
                        "Cannot inspect resolved release directory ~ts/~ts: ~ts",
                        [Root, Part, file:format_error(Reason)]
                    );
                {ok, _} ->
                    fail(2, "Resolved release input is not a directory: ~ts/~ts", [Root, Part])
            end
         || Part <- ["ebin", "include", "priv", "src" | ExtraParts]
        ])
    ).

release_files(Root, FollowLinks) ->
    Files = release_files(Root, [], FollowLinks, 0),
    ensure(Files =/= [], "Empty release component: ~ts", [Root]),
    lists:sort(Files).

release_files(Root, Parts, FollowLinks, Depth) ->
    input(Depth =< 32, "release component directory depth"),
    Path = filename:join([Root | Parts]),
    Result =
        case FollowLinks of
            true -> file:read_file_info(Path);
            false -> file:read_link_info(Path)
        end,
    case Result of
        {ok, #file_info{type = directory}} ->
            lists:append([
                release_files(Root, Parts ++ [Name], FollowLinks, Depth + 1)
             || Name <- directory_names(Path)
            ]);
        {ok, #file_info{type = regular, mode = Mode}} ->
            [{iolist_to_binary(lists:join("/", Parts)), hash(read(Path)), Mode band 8#111}];
        {ok, #file_info{type = Type}} ->
            fail(2, "Unsupported release component file type ~p: ~ts", [Type, Path]);
        {error, Reason} ->
            fail(2, "Cannot inspect release component ~ts: ~ts", [Path, file:format_error(Reason)])
    end.

tool_platform() ->
    case os:type() of
        {win32, _} -> windows_amd64;
        {unix, linux} -> linux_amd64;
        Other -> fail(2, "Unsupported embedded-tool platform ~tp", [Other])
    end.

tool_inventories(Lock, Base) ->
    Platform = tool_platform(),
    lists:append([
        tool_inventory(Kind, maps:get(Kind, Lock), Platform, Base)
     || Kind <- [validator]
    ]).

tool_inventory(Kind, Tool, Platform, Base) ->
    Assets = [A || A <- maps:get(assets, Tool), maps:get(platform, A) =:= Platform],
    input(length(Assets) =:= 1, "embedded tool platform asset"),
    [Asset] = Assets,
    Path = filename:absname(
        filename:join([
            Base,
            "tools",
            maps:get(filename, Asset)
        ])
    ),
    Bytes = read(Path),
    input(byte_size(Bytes) =< 134217728, "tool asset size limit"),
    Digest = hash(Bytes),
    ensure(
        Digest =:= list_to_binary(maps:get(sha256, Asset)),
        "Embedded tool asset digest mismatch: ~ts",
        [Path]
    ),
    Source = {bundled, iolist_to_binary([atom_to_binary(Kind), ":", atom_to_binary(Platform)])},
    Common = #{
        source => Source,
        integrity => <<"sha256:", Digest/binary>>,
        groups => [build],
        shipped => false,
        dependencies => [],
        evidence => list_to_binary(Path),
        integrity_scope => <<"containing-asset">>
    },
    Cs = dotnet_components(dotnet_manifest(Bytes), Tool, Platform, Common),
    reconcile_validator(Cs, validator_recipe(Tool, Platform, maps:get(recipe, Tool))).

validator_build_graph(Graph, #{validator_work := Work0, sdk_archive := Archive0}) ->
    validator_build_graph(
        Graph,
        #{validator_work => Work0, sdk_archive => Archive0},
        required(validator, tooling_lock())
    );
validator_build_graph(Graph, Options) ->
    input(
        not maps:is_key(validator_work, Options) andalso not maps:is_key(sdk_archive, Options),
        "paired validator build inputs"
    ),
    Graph.

validator_build_graph(Graph, #{validator_work := Work0, sdk_archive := Archive0}, Tool) ->
    Platform = tool_platform(),
    Recipe = validator_recipe(Tool, Platform, maps:get(recipe, Tool)),
    Config = term(maps:get(recipe, Tool)),
    Work = filename:absname(Work0),
    Archive = filename:absname(Archive0),
    ReceiptPath = filename:join(Work, "build-provenance.json"),
    ReceiptBytes = read(ReceiptPath),
    Receipt = decode_inventory_json(ReceiptBytes),
    input(is_map(Receipt), "validator build receipt"),
    lists:foreach(
        fun(Key) ->
            Value = required(Key, Receipt),
            input(is_binary(Value) andalso byte_size(Value) > 0, "validator receipt string")
        end,
        [
            <<"scope">>,
            <<"source_repository">>,
            <<"source_revision">>,
            <<"source_patch">>,
            <<"source_project_digest">>,
            <<"recipe_digest">>,
            <<"builder_digest">>,
            <<"package_lock_digest">>,
            <<"sdk_version">>,
            <<"sdk_archive_digest">>,
            <<"sdk_archive_url">>,
            <<"sdk_host">>,
            <<"runtime_version">>,
            <<"target">>,
            <<"asset_digest">>,
            <<"asset_path">>
        ]
    ),
    lists:foreach(
        fun(Key) -> input(valid_hash(maps:get(Key, Receipt)), "validator receipt SHA-256") end,
        [
            <<"source_project_digest">>,
            <<"recipe_digest">>,
            <<"builder_digest">>,
            <<"package_lock_digest">>,
            <<"asset_digest">>
        ]
    ),
    input(
        re:run(
            maps:get(<<"sdk_archive_digest">>, Receipt),
            "^[0-9a-f]{128}$",
            [{capture, none}]
        ) =:= match,
        "validator receipt SDK SHA-512"
    ),
    input(
        re:run(
            maps:get(<<"source_revision">>, Receipt),
            "^[0-9a-f]{40}$",
            [{capture, none}]
        ) =:= match,
        "validator receipt source revision"
    ),
    Props = maps:get(properties, Recipe),
    RID = maps:get(runtime_name, Recipe),
    <<"Microsoft.NETCore.App.Runtime.", Target/binary>> = RID,
    SDK = required(binary_to_list(Target), required(sdks, Config)),
    {Digest, Sha512, _} = file_digests(Archive),
    ensure(
        Sha512 =:= list_to_binary(required(sha512, SDK)),
        "Validator retained SDK archive digest mismatch",
        []
    ),
    Name =
        case Platform of
            windows_amd64 -> "cyclonedx.exe";
            linux_amd64 -> "cyclonedx"
        end,
    Binary = filename:join([Work, "publish", Name]),
    AssetDigest = hash(read(Binary)),
    [Asset] = [A || A <- maps:get(assets, Tool), maps:get(platform, A) =:= Platform],
    Expected = #{
        <<"scope">> => <<"validator-candidate-not-complete-release">>,
        <<"source_repository">> => maps:get(source_repository, Props),
        <<"source_revision">> => maps:get(source_revision, Props),
        <<"recipe_digest">> => maps:get(recipe_digest, Props),
        <<"builder_digest">> => hash(read("scripts/build_validator.escript")),
        <<"package_lock_digest">> => maps:get(package_lock_digest, Props),
        <<"sdk_version">> => maps:get(sdk_version, Props),
        <<"sdk_archive_digest">> => Sha512,
        <<"sdk_archive_url">> => list_to_binary(maps:get(url, SDK)),
        <<"sdk_host">> => Target,
        <<"target">> => Target,
        <<"runtime_version">> => maps:get(runtime_version, Props),
        <<"asset_digest">> => list_to_binary(maps:get(sha256, Asset))
    },
    ensure(
        maps:with(maps:keys(Expected), Receipt) =:= Expected andalso
            AssetDigest =:= maps:get(<<"asset_digest">>, Expected),
        "Validator retained build inputs/receipt differ from reviewed recipe/asset",
        []
    ),
    RecordedPath = required(<<"asset_path">>, Receipt),
    input(
        filename:pathtype(binary_to_list(RecordedPath)) =:= absolute,
        "validator receipt absolute asset path"
    ),
    Paths = [filename:absname(P) || P <- [Binary, binary_to_list(RecordedPath)]],
    [Current, Recorded] =
        case os:type() of
            {win32, _} -> [string:casefold(P) || P <- Paths];
            _ -> Paths
        end,
    ensure(Current =:= Recorded, "Validator receipt asset path differs from retained work", []),
    Source = filename:join(Work, "source"),
    Revision = maps:get(source_revision, Props),
    Files = validator_source_files(Source, Revision, maps:get(cryptography_xml, Config)),
    Project = filename:join([Source, "src", "cyclonedx", "cyclonedx.csproj"]),
    ensure(
        hash(read(Project)) =:= required(<<"source_project_digest">>, Receipt),
        "Validator receipt source project digest differs from retained source",
        []
    ),
    GeneratedManifest = required(<<"generated_output_manifest">>, Receipt),
    input_list(GeneratedManifest, "validator generated-output manifest"),
    lists:foreach(fun validate_validator_generated_entry/1, GeneratedManifest),
    ensure(
        GeneratedManifest =:= validator_generated_files(filename:dirname(Project)),
        "Validator generated build files differ from retained receipt",
        []
    ),
    Patch = validator_git(Source, ["diff", "--", "src/cyclonedx/cyclonedx.csproj"]),
    ensure(
        Patch =:= required(<<"source_patch">>, Receipt),
        "Validator receipt patch differs from retained source",
        []
    ),
    SourceContext = <<"validator-build:", (atom_to_binary(Platform))/binary, ":", Revision/binary>>,
    Common = #{
        source => {bundled, SourceContext},
        groups => [build],
        shipped => false,
        dependencies => [],
        build_receipt_scope => <<"local-receipt-consistency-not-attestation">>,
        build_receipt_digest => hash(ReceiptBytes)
    },
    SourceC = Common#{
        name => <<"cyclonedx-cli-source">>,
        version => list_to_binary(maps:get(version, Config)),
        source_repository => maps:get(source_repository, Props),
        source_revision => Revision,
        integrity => <<"sha256:", (hash(term_to_binary(Files)))/binary>>,
        integrity_scope => <<"reviewed-patched-git-tracked-files">>,
        source_files_scope => <<"git-tracked-bytes-and-declared-modes-not-generated-outputs">>,
        source_file_count => integer_to_binary(length(Files)),
        source_file_manifest => iolist_to_binary(
            json:encode([
                #{<<"path">> => P, <<"sha256">> => H, <<"git_mode">> => Mode}
             || {P, H, Mode} <- Files
            ])
        ),
        generated_build_file_count => integer_to_binary(length(GeneratedManifest)),
        generated_build_manifest => iolist_to_binary(json:encode(GeneratedManifest)),
        generated_build_files_scope =>
            <<"retained-receipt-file-consistency-not-attested-build-provenance">>,
        evidence => iolist_to_binary([Source, "\n", ReceiptPath])
    },
    SdkC = Common#{
        name => <<"dotnet-sdk">>,
        version => maps:get(sdk_version, Props),
        source_repository => maps:get(sdk_source_repository, Props),
        source_ref => maps:get(sdk_source_ref, Props),
        source_revision => maps:get(sdk_source_revision, Props),
        integrity => <<"sha256:", Digest/binary>>,
        integrity_scope => <<"verified-sdk-distribution-archive">>,
        sdk_archive_sha512 => Sha512,
        sdk_archive_url => list_to_binary(maps:get(url, SDK)),
        evidence => iolist_to_binary([Archive, "\n", maps:get(recipe, Tool), "\n", ReceiptPath])
    },
    RootSource = {bundled, <<"validator:", (atom_to_binary(Platform))/binary>>},
    Roots = [
        C
     || C <- maps:get(components, Graph),
        maps:get(source, C) =:= RootSource,
        not maps:is_key(purl, C)
    ],
    input(length(Roots) =:= 1, "validator build graph root"),
    [Root] = Roots,
    ensure(
        maps:get(integrity, Root) =:= <<"sha256:", AssetDigest/binary>>,
        "Validator retained publish asset differs from inventory asset",
        []
    ),
    RootId = identity(Root),
    Result = Graph#{
        components => [
            case identity(C) =:= RootId of
                true ->
                    C#{
                        dependencies => maps:get(dependencies, C) ++
                            [identity(SourceC), identity(SdkC)]
                    };
                false ->
                    C
            end
         || C <- maps:get(components, Graph)
        ] ++ [SourceC, SdkC]
    },
    validate_graph(Result, maps:get(profile, Graph)),
    Result.

validate_validator_generated_entry(#{<<"path">> := Path, <<"sha256">> := Digest} = Entry) ->
    input(is_binary(Path) andalso is_binary(Digest), "validator generated-output manifest entry"),
    Parts = binary:split(Path, <<"/">>, [global]),
    input(
        map_size(Entry) =:= 2 andalso is_binary(Path) andalso
            binary:match(Path, <<"\\">>) =:= nomatch andalso
            length(Parts) >= 2 andalso lists:member(hd(Parts), [<<"bin">>, <<"obj">>]) andalso
            lists:all(
                fun(Part) ->
                    Part =/= <<>> andalso Part =/= <<".">> andalso Part =/= <<"..">>
                end,
                Parts
            ) andalso valid_hash(Digest),
        "validator generated-output manifest entry"
    );
validate_validator_generated_entry(_) ->
    fail(2, "Invalid validator generated-output manifest entry", []).

validator_generated_files(Project) ->
    lists:sort(
        lists:append([
            validator_generated_tree(Project, Directory)
         || Directory <- ["bin", "obj"]
        ])
    ).

validator_generated_tree(Project, Relative) ->
    Path = filename:join(Project, Relative),
    case file:read_link_info(Path) of
        {ok, #file_info{type = directory}} ->
            validator_generated_children(Project, Relative, Path);
        {error, enoent} ->
            [];
        {ok, _} ->
            fail(1, "Retained validator output root is not a directory: ~ts", [Path]);
        {error, Reason} ->
            fail(1, "Cannot inspect retained validator output ~ts: ~tp", [Path, Reason])
    end.

validator_generated_entry(Project, Relative) ->
    Path = filename:join(Project, Relative),
    case file:read_link_info(Path) of
        {ok, #file_info{type = directory}} ->
            validator_generated_children(Project, Relative, Path);
        {ok, #file_info{type = regular}} ->
            [
                #{
                    <<"path">> => binary:replace(
                        list_to_binary(Relative), <<"\\">>, <<"/">>, [global]
                    ),
                    <<"sha256">> => hash(read(Path))
                }
            ];
        {ok, _} ->
            fail(1, "Retained validator output contains a non-regular file: ~ts", [Path]);
        {error, Reason} ->
            fail(1, "Cannot inspect retained validator output ~ts: ~tp", [Path, Reason])
    end.

validator_generated_children(Project, Relative, Path) ->
    case file:list_dir(Path) of
        {ok, Names} ->
            lists:append([
                validator_generated_entry(Project, filename:join(Relative, Name))
             || Name <- Names
            ]);
        {error, Reason} ->
            fail(1, "Cannot list retained validator output ~ts: ~tp", [Path, Reason])
    end.

validator_git(Source, Args) ->
    {Status, Output} = capture_tool(executable("git"), [
        "--no-replace-objects", "-C", Source | Args
    ]),
    case Status of
        0 -> ok;
        _ -> fail(2, "Cannot inspect retained validator Git source: ~ts", [Output])
    end,
    Output.

validator_source_files(Source, Revision, XmlVersion) ->
    input(
        is_binary(Revision) andalso
            re:run(
                Revision,
                "^[0-9a-f]{40}$",
                [{capture, none}]
            ) =:= match,
        "validator source revision"
    ),
    ensure(
        string:trim(validator_git(Source, ["rev-parse", "HEAD"])) =:= Revision,
        "Validator retained Git revision differs from recipe",
        []
    ),
    ProjectPath = <<"src/cyclonedx/cyclonedx.csproj">>,
    Tree = validator_git(Source, ["ls-tree", "-r", "-z", binary_to_list(Revision)]),
    Rows = [Row || Row <- binary:split(Tree, <<0>>, [global]), Row =/= <<>>],
    input(Rows =/= [], "validator tracked source files"),
    ProjectBlobs = [
        Blob
     || Row <- Rows,
        [Meta, TreePath] <- [binary:split(Row, <<"\t">>)],
        TreePath =:= ProjectPath,
        [Mode, <<"blob">>, Blob] <- [binary:split(Meta, <<" ">>, [global])],
        lists:member(Mode, [<<"100644">>, <<"100755">>])
    ],
    input(length(ProjectBlobs) =:= 1, "validator tracked project file"),
    [ProjectBlob] = ProjectBlobs,
    Original = validator_git(Source, ["cat-file", "blob", binary_to_list(ProjectBlob)]),
    Before =
        <<"<PackageReference Include=\"System.Security.Cryptography.Xml\" Version=\"10.0.10\" />">>,
    input(length(binary:matches(Original, Before)) =:= 1, "reviewed validator XML package patch"),
    After = iolist_to_binary([
        "<PackageReference Include=\"System.Security.Cryptography.Xml\" Version=\"",
        XmlVersion,
        "\" />"
    ]),
    Patched = binary:replace(Original, Before, After),
    Files = [
        begin
            [Meta, Path] =
                case binary:split(Row, <<"\t">>) of
                    [_, _] = Pair -> Pair;
                    _ -> fail(2, "Invalid validator Git tree entry", [])
                end,
            [Mode, Type, Blob] =
                case binary:split(Meta, <<" ">>, [global]) of
                    [_, _, _] = Fields -> Fields;
                    _ -> fail(2, "Invalid validator Git tree metadata", [])
                end,
            Parts = binary:split(Path, <<"/">>, [global]),
            input(
                Type =:= <<"blob">> andalso lists:member(Mode, [<<"100644">>, <<"100755">>]) andalso
                    lists:all(
                        fun(P) ->
                            P =/= <<>> andalso P =/= <<".">> andalso P =/= <<"..">> andalso
                                P =/= <<".git">> andalso binary:match(P, <<":">>) =:= nomatch andalso
                                binary:match(P, <<"\\">>) =:= nomatch
                        end,
                        Parts
                    ),
                "supported validator tracked file/path"
            ),
            File = filename:join([Source | [binary_to_list(P) || P <- Parts]]),
            case file:read_link_info(File) of
                {ok, #file_info{type = regular}} -> ok;
                Other -> fail(2, "Cannot inspect validator tracked source: ~ts: ~tp", [File, Other])
            end,
            Bytes = read(File),
            case Path of
                ProjectPath ->
                    ensure(Bytes =:= Patched, "Validator source patch differs from recipe", []);
                _ ->
                    Actual = binary:encode_hex(
                        crypto:hash(
                            sha,
                            [<<"blob ">>, integer_to_binary(byte_size(Bytes)), <<0>>, Bytes]
                        ),
                        lowercase
                    ),
                    ensure(Actual =:= Blob, "Validator tracked source differs from Git tree: ~ts", [
                        Path
                    ])
            end,
            {Path, hash(Bytes), Mode}
        end
     || Row <- Rows
    ],
    Others = validator_git(Source, ["ls-files", "--others", "-z"]),
    ensure(
        lists:all(fun validator_generated_path/1, [
            P
         || P <- binary:split(Others, <<0>>, [global]), P =/= <<>>
        ]),
        "Untracked validator source input outside generated bin/obj directories",
        []
    ),
    lists:sort(Files).

validator_generated_path(Path) ->
    case binary:split(Path, <<"/">>, [global]) of
        [<<"src">>, <<"cyclonedx">>, Directory | _] ->
            lists:member(Directory, [<<"bin">>, <<"obj">>]);
        _ ->
            false
    end.

file_digests(Path) ->
    case file:open(Path, [read, binary, raw]) of
        {ok, File} ->
            try
                file_digests(File, crypto:hash_init(sha256), crypto:hash_init(sha512), 0)
            after
                file:close(File)
            end;
        {error, Reason} ->
            fail(2, "Cannot hash input ~ts: ~ts", [Path, file:format_error(Reason)])
    end.

file_digests(File, Sha256, Sha512, Size) ->
    case file:read(File, 1048576) of
        eof ->
            {
                binary:encode_hex(crypto:hash_final(Sha256), lowercase),
                binary:encode_hex(crypto:hash_final(Sha512), lowercase),
                Size
            };
        {ok, Bytes} ->
            input(Size + byte_size(Bytes) =< 1073741824, "SDK archive size limit"),
            file_digests(
                File,
                crypto:hash_update(Sha256, Bytes),
                crypto:hash_update(Sha512, Bytes),
                Size + byte_size(Bytes)
            );
        {error, Reason} ->
            fail(
                2,
                "Cannot read SDK archive for hashing: ~ts",
                [file:format_error(Reason)]
            )
    end.

validator_recipe(Tool, Platform, Path) ->
    Bytes = read(Path),
    ensure(
        hash(Bytes) =:= list_to_binary(required(recipe_sha256, Tool)),
        "Validator build recipe digest mismatch: ~ts",
        [Path]
    ),
    Config = term(Path),
    input(is_map(Config), "validator build recipe"),
    input(required(format, Config) =:= 1, "validator build recipe format"),
    ensure(
        required(version, Config) =:= maps:get(version, Tool) andalso
            required(revision, Config) =:= maps:get(source_revision, Tool),
        "Validator recipe source identity differs from tooling lock",
        []
    ),
    SdkVersion = required(sdk, Config),
    SdkSourceRepository = required(sdk_source_repository, Config),
    SdkSourceRef = required(sdk_source_ref, Config),
    SdkSourceRevision = required(sdk_source_revision, Config),
    input(
        nonempty_string(SdkSourceRepository) andalso
            re:run(
                SdkSourceRepository,
                "^https://github\\.com/[A-Za-z0-9][A-Za-z0-9_.-]*/[A-Za-z0-9][A-Za-z0-9_.-]*\\.git$",
                [{capture, none}]
            ) =:= match andalso
            re:run(SdkSourceRevision, "^[0-9a-f]{40}$", [{capture, none}]) =:= match andalso
            SdkSourceRef =:= "v" ++ SdkVersion,
        "validator SDK source identity"
    ),
    RID =
        case Platform of
            windows_amd64 -> "win-x64";
            linux_amd64 -> "linux-x64"
        end,
    Native = required(RID, required(locks, Config)),
    Relative = required(path, Native),
    input(
        nonempty_string(Relative) andalso filename:pathtype(Relative) =:= relative andalso
            not lists:member("..", filename:split(Relative)),
        "validator native lock path"
    ),
    LockPath = filename:join(filename:dirname(Path), Relative),
    LockBytes = read(LockPath),
    input(digest_string(required(sha256, Native)), "validator native lock digest"),
    ensure(
        hash(LockBytes) =:= list_to_binary(maps:get(sha256, Native)),
        "Validator native package lock digest mismatch: ~ts",
        [LockPath]
    ),
    Lock = decode_inventory_json(LockBytes),
    input(is_map(Lock), "validator native package lock"),
    input(required(<<"version">>, Lock) =:= 1, "validator native package lock version"),
    Contexts = required(<<"dependencies">>, Lock),
    input(is_map(Contexts), "validator native lock contexts"),
    Target = <<"net10.0/", (list_to_binary(RID))/binary>>,
    input(
        lists:sort(maps:keys(Contexts)) =:= lists:sort([<<"net10.0">>, Target]),
        "validator native lock target accounting"
    ),
    Packages = maps:merge(
        validator_packages(maps:get(<<"net10.0">>, Contexts)),
        validator_packages(maps:get(Target, Contexts))
    ),
    SDK = required(RID, required(sdks, Config)),
    Properties = #{
        attribution_scope => <<"locked-build-recipe">>,
        source_repository => list_to_binary(required(repository, Config)),
        source_revision => list_to_binary(maps:get(revision, Config)),
        recipe_digest => hash(Bytes),
        package_lock_digest => hash(LockBytes),
        sdk_version => list_to_binary(SdkVersion),
        sdk_source_repository => list_to_binary(SdkSourceRepository),
        sdk_source_ref => list_to_binary(SdkSourceRef),
        sdk_source_revision => list_to_binary(SdkSourceRevision),
        sdk_archive_sha512 => list_to_binary(required(sha512, SDK)),
        sdk_archive_url => list_to_binary(required(url, SDK)),
        runtime_version => list_to_binary(required(runtime_version, Config)),
        package_source => list_to_binary(required(package_source, Config))
    },
    #{
        packages => Packages,
        properties => Properties,
        nonembedded => lists:sort([
            string:lowercase(list_to_binary(N))
         || N <- maps:get(nonembedded_packages, Tool)
        ]),
        runtime_name => <<"Microsoft.NETCore.App.Runtime.", (list_to_binary(RID))/binary>>,
        runtime_version => maps:get(runtime_version, Properties),
        cryptography_xml => list_to_binary(required(cryptography_xml, Config))
    }.

validator_packages(Packages) ->
    input(is_map(Packages), "validator native packages"),
    Entries = [
        begin
            input(is_binary(Name) andalso is_map(P), "validator native package entry"),
            input(
                lists:member(required(<<"type">>, P), [<<"Direct">>, <<"Transitive">>]),
                "validator native package type"
            ),
            Version = required(<<"resolved">>, P),
            input(is_binary(Version), "validator native package version"),
            _ = embedded_component(nuget, Name, Version, #{
                source => {bundled, <<"validator-lock">>}
            }),
            ContentHash = required(<<"contentHash">>, P),
            input(is_binary(ContentHash), "validator NuGet content hash"),
            try
                input(byte_size(base64:decode(ContentHash)) =:= 64, "validator NuGet SHA-512")
            catch
                error:_ -> fail(2, "Invalid validator NuGet content hash", [])
            end,
            Ds = maps:get(<<"dependencies">>, P, #{}),
            input(is_map(Ds), "validator native package dependencies"),
            input(
                lists:all(fun({N, V}) -> is_binary(N) andalso is_binary(V) end, maps:to_list(Ds)),
                "validator native dependency identities"
            ),
            {string:lowercase(Name), #{
                version => Version,
                content_hash => ContentHash,
                type => maps:get(<<"type">>, P),
                dependencies => lists:sort([string:lowercase(N) || N <- maps:keys(Ds)])
            }}
        end
     || {Name, P} <- maps:to_list(Packages)
    ],
    Result = maps:from_list(Entries),
    input(map_size(Result) =:= length(Entries), "duplicate canonical NuGet lock identities"),
    Result.

reconcile_validator(Cs, Recipe) ->
    Packages = maps:get(packages, Recipe),
    RuntimeName = maps:get(runtime_name, Recipe),
    PackageCs = [C || C <- Cs, maps:is_key(purl, C), maps:get(name, C) =/= RuntimeName],
    ByName = maps:from_list([{string:lowercase(maps:get(name, C)), C} || C <- PackageCs]),
    Nonembedded = maps:get(nonembedded, Recipe),
    ensure(
        map_size(ByName) =:= length(PackageCs) andalso
            lists:sort(maps:keys(Packages) -- maps:keys(ByName)) =:= Nonembedded andalso
            maps:keys(ByName) -- maps:keys(Packages) =:= [],
        "Validator embedded/native package membership differs (absent=~tp, extra=~tp)",
        [maps:keys(Packages) -- maps:keys(ByName), maps:keys(ByName) -- maps:keys(Packages)]
    ),
    [Root] = [C || C <- Cs, not maps:is_key(purl, C)],
    [Runtime] = [C || C <- Cs, maps:get(name, C) =:= RuntimeName],
    ensure(
        maps:get(version, Runtime) =:= maps:get(runtime_version, Recipe),
        "Validator embedded runtime differs from build recipe",
        []
    ),
    Direct = [
        identity(maps:get(N, ByName))
     || {N, P} <- maps:to_list(Packages),
        maps:get(type, P) =:= <<"Direct">>
    ],
    ensure(
        lists:sort(maps:get(dependencies, Root)) =:= lists:sort([identity(Runtime) | Direct]),
        "Validator embedded project dependencies differ from native lock",
        []
    ),
    Xml = required(<<"system.security.cryptography.xml">>, Packages),
    ensure(
        maps:get(version, Xml) =:= maps:get(cryptography_xml, Recipe),
        "Validator XML package differs from patched build recipe",
        []
    ),
    NonembeddedEvidence = iolist_to_binary(
        json:encode([
            #{
                <<"name">> => N,
                <<"version">> => maps:get(version, maps:get(N, Packages)),
                <<"contentHash">> => maps:get(content_hash, maps:get(N, Packages))
            }
         || N <- Nonembedded
        ])
    ),
    [
        case maps:is_key(purl, C) of
            false ->
                (maps:merge(C, maps:get(properties, Recipe)))#{
                    nonembedded_lock_packages => NonembeddedEvidence
                };
            true when map_get(name, C) =:= RuntimeName -> C;
            true ->
                P = maps:get(string:lowercase(maps:get(name, C)), Packages),
                Deps = [
                    identity(required(N, ByName))
                 || N <- maps:get(dependencies, P),
                    not lists:member(N, Nonembedded)
                ],
                ensure(
                    maps:get(version, C) =:= maps:get(version, P) andalso
                        lists:sort(maps:get(dependencies, C)) =:= lists:sort(Deps),
                    "Validator embedded package version/edges differ from native lock: ~ts",
                    [maps:get(name, C)]
                ),
                C#{nuget_content_hash => maps:get(content_hash, P)}
        end
     || C <- Cs
    ].

decode_inventory_json(Bytes) ->
    decode_json(Bytes, "inventory").

decode_json(Bytes, Context) ->
    try
        {Value, ok, Rest} = json:decode(Bytes, ok, #{
            object_finish => fun(Pairs, Acc) ->
                Map = maps:from_list(Pairs),
                input(map_size(Map) =:= length(Pairs), "duplicate " ++ Context ++ " JSON keys"),
                {Map, Acc}
            end
        }),
        input(string:trim(Rest, both, " \t\r\n") =:= <<>>, Context ++ " trailing JSON"),
        Value
    catch
        error:Reason -> fail(2, "Invalid ~ts JSON: ~tp", [Context, Reason])
    end.

package_purl(Ecosystem, Name, Version) ->
    Pattern =
        case Ecosystem of
            hex -> "^[a-z][a-z0-9_]*$";
            golang -> "^[A-Za-z0-9][A-Za-z0-9._~/-]*$";
            nuget -> "^[A-Za-z0-9][A-Za-z0-9._-]*$"
        end,
    input(
        re:run(Name, Pattern, [{capture, none}]) =:= match andalso
            (Ecosystem =:= hex orelse
                not lists:member(<<"..">>, binary:split(Name, <<"/">>, [global]))),
        "embedded package name"
    ),
    CanonicalName =
        case Ecosystem of
            nuget -> string:lowercase(Name);
            golang -> Name;
            hex -> Name
        end,
    EncodedVersion = binary:replace(Version, <<"+">>, <<"%2B">>, [global]),
    <<"pkg:", (atom_to_binary(Ecosystem))/binary, "/", CanonicalName/binary, "@",
        EncodedVersion/binary>>.

embedded_component(Ecosystem, Name, Version, Common) ->
    C = Common#{
        name => Name,
        version => Version,
        ecosystem => Ecosystem,
        purl => package_purl(Ecosystem, Name, Version)
    },
    input(component_version(C), "embedded package version"),
    C.

unique_marker(Bytes, Marker, Context) ->
    case binary:matches(Bytes, Marker) of
        [{Offset, _}] -> Offset;
        _ -> fail(2, "Missing/ambiguous ~ts marker", [Context])
    end.

slice_tail(Bytes, Offset, Minimum, Context) ->
    input(Offset >= 0 andalso Offset + Minimum =< byte_size(Bytes), Context),
    Bytes.

length_string(Bytes, Limit) ->
    {Size, Rest} = varint(Bytes, 0, 0),
    input(Size =< Limit andalso Size =< byte_size(Rest), "embedded string bounds"),
    <<Text:Size/binary, Tail/binary>> = Rest,
    {Text, Tail}.

varint(<<Byte, Rest/binary>>, Shift, Acc) when Shift < 35 ->
    Value = Acc bor ((Byte band 127) bsl Shift),
    case Byte band 128 of
        0 -> {Value, Rest};
        _ -> varint(Rest, Shift + 7, Value)
    end;
varint(_, _, _) ->
    fail(2, "Invalid embedded string length", []).

dotnet_manifest(Bytes) ->
    Signature = binary:decode_hex(
        <<"8b1202b96a612038727b930214d7a03213f5b9e6efae3318ee3b2dce24b36aae">>
    ),
    Marker = unique_marker(Bytes, Signature, ".NET bundle"),
    input(Marker >= 8, ".NET bundle pointer"),
    <<Header:64/little>> = binary:part(Bytes, Marker - 8, 8),
    _ = slice_tail(Bytes, Header, 12, ".NET bundle header"),
    <<_:Header/binary, Major:32/little, Minor:32/little, Count:32/little, Tail/binary>> = Bytes,
    input(
        Major =:= 6 andalso Minor =:= 0 andalso Count > 0 andalso Count =< 10000,
        ".NET bundle format/file count"
    ),
    {BundleId, HeaderData} = length_string(Tail, 1024),
    input(byte_size(BundleId) > 0 andalso byte_size(HeaderData) >= 40, ".NET bundle id/header"),
    <<DepsOffset:64/little, DepsSize:64/little, RuntimeOffset:64/little, RuntimeSize:64/little,
        Flags:64/little, Entries/binary>> = HeaderData,
    input(Flags =:= 0, ".NET bundle flags"),
    {Files, _} = dotnet_files(Count, Entries, Bytes, Header, []),
    Names = [maps:get(path, F) || F <- Files],
    input(length(Names) =:= length(lists:usort(Names)), "duplicate .NET bundle paths"),
    Intervals = lists:sort([
        {
            maps:get(offset, F),
            maps:get(offset, F) +
                file_storage_size(F)
        }
     || F <- Files
    ]),
    nonoverlapping(Intervals),
    Deps = dotnet_json(3, DepsOffset, DepsSize, Files, Bytes),
    Runtime = dotnet_json(4, RuntimeOffset, RuntimeSize, Files, Bytes),
    #{files => Files, deps => Deps, runtime => Runtime, bundle_id => BundleId}.

dotnet_files(0, Rest, _, _, Acc) ->
    {lists:reverse(Acc), Rest};
dotnet_files(Count, Data, Bytes, Header, Acc) ->
    input(byte_size(Data) >= 25, ".NET file entry"),
    <<Offset:64/little, Size:64/little, Compressed:64/little, Type, Rest/binary>> = Data,
    {Path, Tail} = length_string(Rest, 4096),
    input(
        byte_size(Path) > 0 andalso
            not lists:member(
                <<"..">>,
                binary:split(binary:replace(Path, <<"\\">>, <<"/">>, [global]), <<"/">>, [global])
            ),
        ".NET embedded path"
    ),
    input(
        Type =< 5 andalso Size > 0 andalso Offset >= 40 andalso
            Offset +
                case Compressed of
                    0 -> Size;
                    _ -> Compressed
                end =< Header,
        ".NET file bounds/type"
    ),
    F = #{
        path => Path, offset => Offset, size => Size, compressed_size => Compressed, type => Type
    },
    dotnet_files(Count - 1, Tail, Bytes, Header, [F | Acc]).

file_storage_size(#{compressed_size := 0, size := Size}) -> Size;
file_storage_size(#{compressed_size := Size}) -> Size.

nonoverlapping([{_, End}, {Start, _} = Next | Rest]) ->
    input(End =< Start, "overlapping .NET embedded files"),
    nonoverlapping([Next | Rest]);
nonoverlapping(_) ->
    ok.

dotnet_json(Type, Offset, Size, Files, Bytes) ->
    Matches = [F || F <- Files, maps:get(type, F) =:= Type],
    input(length(Matches) =:= 1, ".NET manifest file count"),
    [File] = Matches,
    input(
        maps:get(offset, File) =:= Offset andalso maps:get(size, File) =:= Size andalso
            Size =< 16777216,
        ".NET manifest header reconciliation"
    ),
    Raw = binary:part(Bytes, Offset, file_storage_size(File)),
    Data =
        case maps:get(compressed_size, File) of
            0 -> Raw;
            _ -> inflate_manifest(Raw, Size)
        end,
    input(byte_size(Data) =:= Size, ".NET manifest size"),
    Map = decode_inventory_json(Data),
    input(is_map(Map), ".NET JSON manifest"),
    Map.

inflate_manifest(Raw, Size) ->
    Z = zlib:open(),
    try
        ok = zlib:inflateInit(Z, -15),
        Data = inflate_manifest(Z, Raw, Size, [], 0),
        ok = zlib:inflateEnd(Z),
        Data
    catch
        error:Reason -> fail(2, "Invalid compressed .NET manifest: ~tp", [Reason])
    after
        zlib:close(Z)
    end.

inflate_manifest(Z, Input, Size, Acc, Total) ->
    {State, Chunk} = zlib:safeInflate(Z, Input),
    Length = iolist_size(Chunk),
    input(Total + Length =< Size, ".NET decompression size limit"),
    case State of
        finished -> iolist_to_binary(lists:reverse([Chunk | Acc]));
        continue -> inflate_manifest(Z, <<>>, Size, [Chunk | Acc], Total + Length)
    end.

dotnet_components(Manifest, Tool, Platform, Common) ->
    Deps = maps:get(deps, Manifest),
    Libraries = required(<<"libraries">>, Deps),
    Targets = required(<<"targets">>, Deps),
    TargetName = required(<<"name">>, required(<<"runtimeTarget">>, Deps)),
    input(
        is_map(Libraries) andalso is_map(Targets) andalso map_size(Libraries) > 0,
        ".NET dependency libraries/targets"
    ),
    Target = required(TargetName, Targets),
    input(
        is_map(Target) andalso lists:sort(maps:keys(Target)) =:= lists:sort(maps:keys(Libraries)),
        ".NET target/library accounting"
    ),
    RID =
        case Platform of
            windows_amd64 -> <<"win-x64">>;
            linux_amd64 -> <<"linux-x64">>
        end,
    input(
        is_binary(TargetName) andalso binary:match(TargetName, <<"/", RID/binary>>) =/= nomatch,
        ".NET target platform"
    ),
    RuntimeOptions = required(<<"runtimeOptions">>, maps:get(runtime, Manifest)),
    Frameworks = required(<<"includedFrameworks">>, RuntimeOptions),
    input(proper_list(Frameworks) andalso length(Frameworks) =:= 1, ".NET included frameworks"),
    [Framework] = Frameworks,
    input(required(<<"name">>, Framework) =:= <<"Microsoft.NETCore.App">>, ".NET runtime identity"),
    RuntimeVersion = required(<<"version">>, Framework),
    input(is_binary(RuntimeVersion), ".NET runtime version"),
    Entries = [
        dotnet_library(Key, Value, Tool, RID, RuntimeVersion, Common)
     || {Key, Value} <- lists:sort(maps:to_list(Libraries))
    ],
    ByKey = maps:from_list(Entries),
    Projects = [
        C
     || {Key, C} <- Entries,
        required(<<"type">>, maps:get(Key, Libraries)) =:= <<"project">>
    ],
    input(length(Projects) =:= 1, ".NET project identity count"),
    RuntimePacks = [
        C
     || {Key, C} <- Entries,
        required(<<"type">>, maps:get(Key, Libraries)) =:= <<"runtimepack">>
    ],
    input(length(RuntimePacks) =:= 1, ".NET runtime pack count"),
    Cs = [
        begin
            Attributes = maps:get(Key, Target),
            input(is_map(Attributes), ".NET target entry"),
            Ds = maps:get(<<"dependencies">>, Attributes, #{}),
            input(is_map(Ds), ".NET dependency edges"),
            Edges = [
                begin
                    input(is_binary(Version), ".NET dependency version"),
                    identity(required(<<Name/binary, "/", Version/binary>>, ByKey))
                end
             || {Name, Version} <- maps:to_list(Ds)
            ],
            Extra =
                case lists:member(C, Projects) of
                    true -> [identity(R) || R <- RuntimePacks];
                    false -> []
                end,
            C#{dependencies => lists:usort(Edges ++ Extra)}
        end
     || {Key, C} <- Entries
    ],
    [Root] = Projects,
    Reachable = reachable_component_ids([identity(Root)], Cs, []),
    input(length(Reachable) =:= length(Cs), "unreachable .NET dependency inventory"),
    FileInventory = [
        {
            maps:get(path, F),
            maps:get(type, F),
            maps:get(offset, F),
            maps:get(size, F),
            maps:get(compressed_size, F)
        }
     || F <- maps:get(files, Manifest)
    ],
    [
        case identity(C) =:= identity(Root) of
            true ->
                C#{
                    bundle_file_count => integer_to_binary(length(FileInventory)),
                    bundle_manifest_digest => hash(term_to_binary(lists:sort(FileInventory)))
                };
            false ->
                C
        end
     || C <- Cs
    ].

reachable_component_ids([], _, Seen) ->
    Seen;
reachable_component_ids([Id | Rest], Cs, Seen) ->
    case lists:member(Id, Seen) of
        true ->
            reachable_component_ids(Rest, Cs, Seen);
        false ->
            [C] = [C || C <- Cs, identity(C) =:= Id],
            reachable_component_ids(maps:get(dependencies, C) ++ Rest, Cs, [Id | Seen])
    end.

dotnet_library(Key, Metadata, Tool, RID, RuntimeVersion, Common) ->
    input(is_map(Metadata), ".NET library metadata"),
    [Name, Version] =
        case binary:split(Key, <<"/">>, [global]) of
            [N, V] -> [N, V];
            _ -> fail(2, "Invalid .NET library identity: ~tp", [Key])
        end,
    C =
        case required(<<"type">>, Metadata) of
            <<"package">> ->
                embedded_component(nuget, Name, Version, Common);
            <<"runtimepack">> ->
                input(
                    Name =:= <<"runtimepack.Microsoft.NETCore.App.Runtime.", RID/binary>> andalso
                        Version =:= RuntimeVersion,
                    ".NET runtime-pack reconciliation"
                ),
                embedded_component(
                    nuget, <<"Microsoft.NETCore.App.Runtime.", RID/binary>>, Version, Common
                );
            <<"project">> ->
                input(
                    Name =:= <<"cyclonedx">> andalso
                        Version =:= list_to_binary(maps:get(version, Tool)),
                    "validator embedded project version"
                ),
                Common#{name => Name, version => Version};
            Other ->
                fail(2, "Unsupported .NET dependency type ~tp", [Other])
        end,
    {Key, C}.

native_inventory(Graph, #{native_runtime := Runtime, native_test := Test}, _) ->
    reconcile_native(Graph, Runtime, Test);
native_inventory(Graph, Options, Command) ->
    ensure(
        not maps:is_key(native_runtime, Options) andalso
            not maps:is_key(native_test, Options),
        "Both --native-runtime and --native-test are required together",
        []
    ),
    case {maps:is_key(resolved, Options), Command} of
        {true, check} ->
            Graph;
        {true, Kind} when Kind =:= sbom; Kind =:= audit ->
            fail(2, "Fixture SBOM requires --native-runtime and --native-test", []);
        {false, _} ->
            Base =
                case os:getenv("REBAR_BASE_DIR") of
                    false -> "_build";
                    V -> V
                end,
            Parent = filename:join([Base, atom_to_list(maps:get(profile, Graph)), "inventory"]),
            Dir = native_workspace(Parent, 3),
            Runtime = filename:absname(filename:join(Dir, "runtime.xml")),
            Test = filename:absname(filename:join(Dir, "test.xml")),
            io:format("Native SBOM workspace: ~ts~n", [Dir]),
            try
                rebar(["sbom", "-f", "-o", Runtime]),
                rebar(["as", "test", "sbom", "-f", "-o", Test]),
                reconcile_native(Graph, Runtime, Test)
            after
                remove_native_workspace(Dir, [Runtime, Test])
            end
    end.

native_workspace(Parent, Attempts) when Attempts > 0 ->
    Name = os:getpid() ++ "-" ++ binary_to_list(hash(crypto:strong_rand_bytes(16))),
    Dir = filename:absname(filename:join(Parent, Name)),
    make_parent(Dir),
    case file:make_dir(Dir) of
        ok ->
            Dir;
        {error, eexist} ->
            native_workspace(Parent, Attempts - 1);
        {error, Reason} ->
            fail(
                2,
                "Cannot reserve native SBOM workspace ~ts: ~ts",
                [Dir, file:format_error(Reason)]
            )
    end;
native_workspace(_, 0) ->
    fail(2, "Cannot reserve a unique native SBOM workspace after three attempts", []).

remove_native_workspace(Dir, Files) ->
    Errors = [
        {Path, Reason}
     || Path <- Files,
        {error, Reason} <- [file:delete(Path)],
        Reason =/= enoent
    ],
    DirectoryErrors =
        case file:del_dir(Dir) of
            ok -> [];
            {error, Reason} -> [{Dir, Reason}]
        end,
    case Errors ++ DirectoryErrors of
        [] -> ok;
        Failures -> fail(2, "Cannot clean native SBOM workspace ~ts: ~tp", [Dir, Failures])
    end.

rebar_path() ->
    case os:find_executable("rebar3") of
        false -> fail(2, "rebar3 is not available on PATH", []);
        Found -> Found
    end.

rebar(Args) ->
    Path = rebar_path(),
    {Exe, Prefix} =
        case filename:extension(Path) of
            ".cmd" -> {executable("escript"), [filename:rootname(Path)]};
            _ -> {Path, []}
        end,
    Port = start_tool(
        Exe,
        [binary, exit_status, stderr_to_stdout, use_stdio, {args, Prefix ++ Args}]
    ),
    case child_status(Port, erlang:monotonic_time(millisecond) + 120000) of
        0 -> ok;
        Status -> fail(2, "Native SBOM generator failed (exit ~p)", [Status])
    end.

child_status(Port, Deadline) ->
    Remaining = max(0, Deadline - erlang:monotonic_time(millisecond)),
    receive
        {Port, {data, Data}} ->
            io:put_chars(Data),
            child_status(Port, Deadline);
        {Port, {exit_status, Status}} ->
            Status
    after Remaining ->
        port_close(Port),
        fail(2, "Dependency tool exceeded its execution deadline", [])
    end.

executable(Name) ->
    case os:find_executable(Name) of
        false -> fail(2, "Required executable not found: ~ts", [Name]);
        Path -> Path
    end.

start_tool(Path, Options) ->
    try
        open_port({spawn_executable, Path}, Options)
    catch
        error:Reason when
            Reason =:= enoent;
            Reason =:= eacces;
            Reason =:= enoexec;
            Reason =:= einval;
            Reason =:= enomem;
            Reason =:= eagain;
            Reason =:= system_limit
        ->
            fail(2, "Cannot start dependency tool ~ts: ~tp", [Path, Reason])
    end.

reconcile_native(Graph, Runtime, Test) ->
    Cs = maps:get(components, Graph),
    {RuntimeComponents, TestComponents} = native_profile_components(Graph, Cs),
    R = native_xml(Runtime, RuntimeComponents),
    T = native_xml(Test, TestComponents),
    reconcile_profile(R, RuntimeComponents),
    reconcile_profile(T, TestComponents),
    Graph#{native => maps:from_list([{maps:get(purl, C), C} || C <- R ++ T])}.

native_profile_components(
    #{native_profiles := #{default := DefaultIds, test := TestIds}, profile := Profile},
    _
) ->
    Components = maps:get(components, resolved_inventory(Profile)),
    {
        profile_components(DefaultIds, Components),
        profile_components(TestIds, Components)
    };
native_profile_components(_, Components) ->
    {
        [C || C <- Components, lists:member(runtime, maps:get(groups, C))],
        [
            C
         || C <- Components,
            maps:get(source, C) =:= hex,
            lists:any(fun(G) -> lists:member(G, maps:get(groups, C)) end, [runtime, test])
        ]
    }.

profile_components(Ids, Components) ->
    [C || C <- Components, lists:member(identity(C), Ids)].

reconcile_profile(Native, Expected) ->
    ensure(
        lists:sort([maps:get(purl, C) || C <- Native]) =:=
            lists:sort([purl(C) || C <- Expected]),
        "Native inventory package identities differ from resolved profile",
        []
    ),
    lists:foreach(
        fun(C) ->
            [E] = [E || E <- Expected, purl(E) =:= maps:get(purl, C)],
            ensure(
                maps:get(integrity, E) =:= maps:get(integrity, C),
                "Native checksum differs for ~ts",
                [maps:get(name, C)]
            ),
            ensure(
                lists:sort(maps:get(dependencies, C)) =:=
                    lists:sort([
                        expected_package_purl(Id, Expected)
                     || Id = {hex, _, _} <- maps:get(dependencies, E)
                    ]),
                "Native dependency edges differ for ~ts",
                [maps:get(name, C)]
            )
        end,
        Native
    ).

expected_package_purl(Id, Expected) ->
    case [C || C <- Expected, identity(C) =:= Id] of
        [Component] -> purl(Component);
        _ -> fail(1, "Unresolved expected native dependency ~tp", [Id])
    end.

native_xml(Path, Expected) ->
    Bin = read(Path),
    ensure(byte_size(Bin) =< 8388608, "Native XML exceeds 8 MiB: ~ts", [Path]),
    ensure(
        binary:match(Bin, <<"<!">>) =:= nomatch,
        "DTD/entity/CDATA/comment declarations are unsupported: ~ts",
        [Path]
    ),
    Result = xmerl_sax_parser:stream(
        Bin,
        [{event_fun, fun xml_event/3}, {event_state, []}]
    ),
    Root =
        case Result of
            {ok, [Node], Rest} ->
                ensure(string:trim(Rest) =:= <<>>, "Trailing XML input: ~ts", [Path]),
                Node;
            Other ->
                fail(1, "Invalid native XML ~ts: ~tp", [Path, Other])
        end,
    {"bom", Attrs, Content} = node(Root, "bom"),
    allowed_attrs(Attrs, ["xmlns", "version", "serialNumber"]),
    ensure(
        lists:member(attr("xmlns", Attrs), [
            <<"http://cyclonedx.org/schema/bom/1.4">>,
            <<"http://cyclonedx.org/schema/bom/1.7">>
        ]),
        "Unsupported native CycloneDX schema in ~ts",
        [Path]
    ),
    ensure(
        attr("version", Attrs) =:= <<"1">> orelse
            re:run(attr("version", Attrs), "^[1-9][0-9]*$", [{capture, none}]) =:= match,
        "Invalid native BOM version",
        []
    ),
    Children = elements(Content),
    allowed_children(Children, ["metadata", "components", "dependencies"]),
    lists:foreach(fun validate_metadata/1, named("metadata", Children)),
    Components = one("components", Children),
    Deps = one("dependencies", Children),
    allowed_attrs(element(2, Components), []),
    allowed_attrs(element(2, Deps), []),
    Cs = [native_component(C) || C <- elements(element(3, Components))],
    Refs = [maps:get(ref, C) || C <- Cs],
    ensure(
        length(Refs) =:= length(lists:usort(Refs)),
        "Duplicate native component references",
        []
    ),
    Edges = [native_edge(D) || D <- elements(element(3, Deps))],
    ensure(
        lists:sort([Ref || {Ref, _} <- Edges]) =:= lists:sort(Refs),
        "Native graph does not account for every component exactly once",
        []
    ),
    [
        C#{
            dependencies => [
                native_reference(Ref, Cs, Expected)
             || Ref <- proplists:get_value(maps:get(ref, C), Edges)
            ]
        }
     || C <- Cs
    ].

native_reference(Ref, Components, Expected) ->
    Direct = [maps:get(purl, C) || C <- Components, maps:get(ref, C) =:= Ref],
    Aliases = [
        purl(C)
     || C = #{source := hex, name := Name} <- Expected,
        Ref =:= <<"ref_component_", Name/binary>>,
        hex_name(C) =/= Name,
        lists:any(fun(Native) -> maps:get(purl, Native) =:= purl(C) end, Components)
    ],
    case lists:usort(Direct ++ Aliases) of
        [Purl] -> Purl;
        [] -> fail(1, "Unresolved native graph reference ~ts", [Ref]);
        _ -> fail(1, "Ambiguous native graph reference ~ts", [Ref])
    end.

xml_event(startDocument, _, State) ->
    State;
xml_event(endDocument, _, State) ->
    State;
xml_event({startElement, _, Name, _, Attributes}, _, Stack) ->
    Attrs = [
        {
            case Local of
                "xmlns" -> "xmlns";
                _ -> Local
            end,
            unicode:characters_to_binary(Value)
        }
     || {_, _, Local, Value} <- Attributes
    ],
    [{Name, Attrs, []} | Stack];
xml_event({startPrefixMapping, [], Uri}, _, State) ->
    [{namespace, unicode:characters_to_binary(Uri)} | State];
xml_event({endPrefixMapping, []}, _, State) ->
    State;
xml_event({endElement, _, Name, _}, _, [{Name, Attrs, Cs} | Stack]) ->
    Node = {Name, Attrs, lists:reverse(Cs)},
    case Stack of
        [{namespace, Uri}] -> [{Name, [{"xmlns", Uri} | Attrs], lists:reverse(Cs)}];
        [] -> [Node];
        [{Parent, PA, PC} | Tail] -> [{Parent, PA, [Node | PC]} | Tail]
    end;
xml_event({characters, Text}, _, [{Name, A, Cs} | Stack]) ->
    [{Name, A, [{text, unicode:characters_to_binary(Text)} | Cs]} | Stack];
xml_event({ignorableWhitespace, _}, _, State) ->
    State;
xml_event(Event, _, _) ->
    fail(1, "Unsupported XML event ~tp", [Event]).

node({Name, _, _} = Node, Name) -> Node;
node(Node, Name) -> fail(1, "Expected XML element ~ts, found ~tp", [Name, Node]).

elements(Content) ->
    lists:filter(
        fun
            ({text, Text}) ->
                ensure(string:trim(Text) =:= <<>>, "Unexpected XML text", []),
                false;
            ({_, _, _}) ->
                true
        end,
        Content
    ).

named(Name, Children) -> [C || {N, _, _} = C <- Children, N =:= Name].

one(Name, Children) ->
    case named(Name, Children) of
        [Node] -> Node;
        _ -> fail(1, "Missing/duplicate XML element ~ts", [Name])
    end.

allowed_children(Children, Names) ->
    Found = [Name || {Name, _, _} <- Children],
    ensure(
        length(Found) =:= length(lists:usort(Found)),
        "Duplicate XML fields",
        []
    ),
    lists:foreach(
        fun({Name, _, _}) ->
            ensure(lists:member(Name, Names), "Unsupported XML element ~ts", [Name])
        end,
        Children
    ).

allowed_attrs(Attrs, Names) ->
    ensure(
        length(Attrs) =:= length(lists:ukeysort(1, Attrs)),
        "Duplicate XML attributes",
        []
    ),
    lists:foreach(
        fun({Name, _}) ->
            ensure(lists:member(Name, Names), "Unsupported XML attribute ~ts", [Name])
        end,
        Attrs
    ).

attr(Name, Attrs) ->
    case proplists:get_value(Name, Attrs) of
        undefined -> fail(1, "Missing XML attribute ~ts", [Name]);
        Value -> Value
    end.

text({_, Attrs, Content}) ->
    allowed_attrs(Attrs, []),
    ensure(
        lists:all(
            fun
                ({text, _}) -> true;
                (_) -> false
            end,
            Content
        ),
        "Expected simple XML text",
        []
    ),
    iolist_to_binary([T || {text, T} <- Content]).

validate_metadata({"metadata", Attrs, Content}) ->
    allowed_attrs(Attrs, []),
    Children = elements(Content),
    allowed_children(Children, ["timestamp", "tools"]),
    _ = text(one("timestamp", Children)),
    Tools = plain_content(one("tools", Children)),
    lists:foreach(
        fun(Tool) ->
            ToolContent = plain_content(node(Tool, "tool")),
            Names = elements(ToolContent),
            allowed_children(Names, ["name"]),
            ensure(
                text(one("name", Names)) =:= <<"rebar3_sbom">>,
                "Unsupported native metadata tool",
                []
            )
        end,
        elements(Tools)
    ).

native_component(Node) ->
    {"component", Attrs, Content} = node(Node, "component"),
    allowed_attrs(Attrs, ["type", "bom-ref"]),
    ensure(attr("type", Attrs) =:= <<"library">>, "Unsupported native component type", []),
    Children = elements(Content),
    allowed_children(Children, [
        "name",
        "version",
        "purl",
        "hashes",
        "author",
        "description",
        "licenses"
    ]),
    Name = text(one("name", Children)),
    Version = text(one("version", Children)),
    Purl = text(one("purl", Children)),
    ensure(
        Purl =:= <<"pkg:hex/", Name/binary, "@", Version/binary>>,
        "Native purl does not match package identity",
        []
    ),
    Hashes = plain_content(one("hashes", Children)),
    {"hash", HashAttrs, HashContent} = node(single_element(Hashes, "hashes"), "hash"),
    allowed_attrs(HashAttrs, ["alg"]),
    ensure(attr("alg", HashAttrs) =:= <<"SHA-256">>, "Unsupported native hash", []),
    Hash = text({"hash", [], HashContent}),
    ensure(valid_hash(Hash), "Invalid native checksum", []),
    Optional = lists:foldl(
        fun(Key, Acc) ->
            case named(Key, Children) of
                [] ->
                    Acc;
                [N] ->
                    Acc#{
                        list_to_binary(Key) =>
                            case Key of
                                "licenses" -> native_licenses(N);
                                _ -> text(N)
                            end
                    };
                _ ->
                    fail(1, "Duplicate native component field ~ts", [Key])
            end
        end,
        #{},
        ["author", "description", "licenses"]
    ),
    #{
        name => Name,
        version => Version,
        ref => attr("bom-ref", Attrs),
        purl => Purl,
        integrity => <<"sha256:", Hash/binary>>,
        optional => Optional
    }.

plain_content({_, Attrs, Content}) ->
    allowed_attrs(Attrs, []),
    Content.

single_element(Content, Parent) ->
    case elements(Content) of
        [Value] -> Value;
        _ -> fail(1, "Expected exactly one XML child in ~ts", [Parent])
    end.

native_licenses(Node) ->
    Content = plain_content(node(Node, "licenses")),
    [
        begin
            L = plain_content(node(N, "license")),
            Value = single_element(L, "license"),
            {Key, _, _} = Value,
            ensure(lists:member(Key, ["id", "name"]), "Unsupported native license field", []),
            #{<<"license">> => #{list_to_binary(Key) => text(Value)}}
        end
     || N <- elements(Content)
    ].

native_edge(Node) ->
    {"dependency", Attrs, Content} = node(Node, "dependency"),
    allowed_attrs(Attrs, ["ref"]),
    {attr("ref", Attrs), [
        begin
            {"dependency", A, C} = node(N, "dependency"),
            allowed_attrs(A, ["ref"]),
            ensure(elements(C) =:= [], "Nested native dependency edge", []),
            attr("ref", A)
        end
     || N <- elements(Content)
    ]}.

bom(Graph, Options) ->
    Cs = maps:get(components, Graph),
    Native = maps:get(native, Graph),
    CycloneDXSpec = maps:get(cyclonedx_specification, tooling_lock()),
    Components = [bom_component(C, Native) || C <- lists:sort(Cs)],
    Edges = [
        #{
            <<"ref">> => ref(identity(C)),
            <<"dependsOn">> =>
                lists:sort([ref(Id) || Id <- maps:get(dependencies, C)])
        }
     || C <- lists:sort(Cs)
    ],
    Project =
        case maps:is_key(resolved, Options) of
            true ->
                #{
                    <<"type">> => <<"application">>,
                    <<"name">> => <<"inventory-fixture">>,
                    <<"version">> => <<"0.0.0">>
                };
            false ->
                {application, opendsc, App} = term(application_manifest_path(".")),
                #{
                    <<"type">> => <<"application">>,
                    <<"name">> => <<"opendsc">>,
                    <<"version">> => list_to_binary(proplists:get_value(vsn, App))
                }
        end,
    Metadata =
        case maps:is_key(resolved, Options) of
            true ->
                #{
                    <<"component">> => Project,
                    <<"properties">> => [
                        property(<<"opendsc:inventory-scope">>, <<"resolved-fixture">>),
                        property(<<"opendsc:complete-release">>, <<"false">>)
                    ]
                };
            false ->
                #{<<"component">> => Project}
        end,
    Bom = #{
        <<"bomFormat">> => <<"CycloneDX">>,
        <<"specVersion">> => list_to_binary(maps:get(bom_version, CycloneDXSpec)),
        <<"version">> => 1,
        <<"metadata">> => Metadata,
        <<"components">> => Components,
        <<"dependencies">> => Edges
    },
    validate_bom(Bom),
    Bom.

bom_component(C, Native) ->
    <<"sha256:", Hash/binary>> = maps:get(integrity, C),
    ArtifactProperties = [
        property(<<"opendsc:", (atom_to_binary(Key))/binary>>, Value)
     || Key <- [artifact_file_count, artifact_manifest_digest],
        {ok, Value} <- [maps:find(Key, C)]
    ],
    Base = #{
        <<"type">> => <<"library">>,
        <<"bom-ref">> => ref(identity(C)),
        <<"name">> => hex_name(C),
        <<"version">> => maps:get(version, C),
        <<"hashes">> => [#{<<"alg">> => <<"SHA-256">>, <<"content">> => Hash}],
        <<"properties">> => [
            property(<<"opendsc:source">>, source_name(maps:get(source, C))),
            property(
                <<"opendsc:groups">>,
                iolist_to_binary(
                    lists:join(
                        $,,
                        [atom_to_binary(G) || G <- lists:sort(maps:get(groups, C))]
                    )
                )
            ),
            property(<<"opendsc:shipped">>, atom_to_binary(maps:get(shipped, C))),
            property(<<"opendsc:evidence">>, maps:get(evidence, C))
        ]
    },
    case maps:get(source, C) of
        hex ->
            Purl = purl(C),
            Extra = maps:get(optional, maps:get(Purl, Native, #{}), #{}),
            maps:merge(
                Base#{
                    <<"purl">> => Purl,
                    <<"properties">> =>
                        maps:get(<<"properties">>, Base) ++ ArtifactProperties
                },
                Extra
            );
        _ ->
            ExtraProperties = [
                property(<<"opendsc:", (atom_to_binary(Key))/binary>>, Value)
             || Key <- [
                    integrity_scope,
                    module_checksum,
                    bundle_file_count,
                    bundle_manifest_digest,
                    source_digest,
                    source_version,
                    artifact_file_count,
                    artifact_manifest_digest,
                    attribution_scope,
                    external_otp_applications,
                    native_requirements_scope,
                    native_requirements_manifest,
                    native_requirements_digest,
                    native_loading_manifest,
                    native_nss_manifest,
                    source_package,
                    system_library_manifest,
                    system_command_manifest,
                    source_files_scope,
                    source_file_count,
                    source_file_manifest,
                    generated_build_file_count,
                    generated_build_manifest,
                    generated_build_files_scope,
                    source_repository,
                    source_ref,
                    source_revision,
                    recipe_digest,
                    package_lock_digest,
                    sdk_version,
                    sdk_archive_sha512,
                    sdk_archive_url,
                    runtime_version,
                    package_source,
                    nuget_content_hash,
                    nonembedded_lock_packages,
                    build_receipt_scope,
                    build_receipt_digest
                ],
                {ok, Value} <- [maps:find(Key, C)]
            ],
            WithProperties = Base#{
                <<"properties">> =>
                    maps:get(<<"properties">>, Base) ++ ExtraProperties
            },
            case maps:find(purl, C) of
                {ok, Purl} -> WithProperties#{<<"purl">> => Purl};
                error -> WithProperties
            end
    end.

property(Name, Value) -> #{<<"name">> => Name, <<"value">> => Value}.

source_name({bundled, Asset}) -> <<"bundled:", Asset/binary>>;
source_name(Source) -> atom_to_binary(Source).

ref({Source, Name, Version}) ->
    <<"urn:opendsc:", (source_name(Source))/binary, ":", Name/binary, ":", Version/binary>>.

hex_name(C) -> maps:get(hex_package, C, maps:get(name, C)).

purl(#{source := hex, version := Version} = C) ->
    purl_id({hex, hex_name(C), Version}).
purl_id({hex, Name, Version}) -> <<"pkg:hex/", Name/binary, "@", Version/binary>>;
purl_id(Id) -> fail(1, "Native edge does not reference a Hex package: ~tp", [Id]).

validate_bom(#{<<"components">> := Cs, <<"dependencies">> := Edges}) ->
    Refs = [maps:get(<<"bom-ref">>, C) || C <- Cs],
    ensure(length(Refs) =:= length(lists:usort(Refs)), "Duplicate BOM reference", []),
    ensure(
        lists:sort(Refs) =:= lists:sort([maps:get(<<"ref">>, E) || E <- Edges]),
        "BOM graph/component inventory differs",
        []
    ),
    ensure(
        lists:all(
            fun(E) ->
                lists:all(fun(R) -> lists:member(R, Refs) end, maps:get(<<"dependsOn">>, E))
            end,
            Edges
        ),
        "BOM graph contains unresolved edges",
        []
    ),
    lists:foreach(
        fun(C) ->
            ensure(
                maps:get(<<"type">>, C) =:= <<"library">> andalso
                    is_binary(maps:get(<<"name">>, C)) andalso
                    is_binary(maps:get(<<"version">>, C)),
                "Invalid CycloneDX component shape",
                []
            )
        end,
        Cs
    ).

validate_schema(Bom, Options) ->
    Lock = tooling_lock(),
    Validator = maps:get(validator, Lock),
    CycloneDXSpec = maps:get(cyclonedx_specification, Lock),
    Platform =
        case {os:type(), erlang:system_info(system_architecture)} of
            {{win32, _}, "win32"} ->
                windows_amd64;
            {{win32, _}, "win32-x86_64"} ->
                windows_amd64;
            {{win32, _}, Arch} ->
                ensure(lists:prefix("x86_64", Arch), "Unsupported validator architecture ~ts", [
                    Arch
                ]),
                windows_amd64;
            {{unix, linux}, Arch} ->
                ensure(lists:prefix("x86_64", Arch), "Unsupported validator architecture ~ts", [
                    Arch
                ]),
                linux_amd64;
            Other ->
                fail(2, "Unsupported validator platform ~tp", [Other])
        end,
    Asset =
        case [A || #{platform := P} = A <- maps:get(assets, Validator), P =:= Platform] of
            [Selected] -> Selected;
            _ -> fail(2, "No locked CycloneDX validator asset for ~p", [Platform])
        end,
    Base =
        case os:getenv("REBAR_BASE_DIR") of
            false -> "_build";
            V -> V
        end,
    Name = maps:get(filename, Asset),
    Path = filename:absname(maps:get(validator, Options, filename:join([Base, "tools", Name]))),
    ensure(
        hash(read(Path)) =:= list_to_binary(maps:get(sha256, Asset)),
        "CycloneDX validator digest mismatch: ~ts",
        [Path]
    ),
    Candidate = validation_candidate(Base, [json:encode(Bom), $\n], 3),
    try
        Port = start_tool(
            Path,
            [
                binary,
                exit_status,
                stderr_to_stdout,
                use_stdio,
                {args, [
                    "validate",
                    "--input-file",
                    filename:absname(Candidate),
                    "--input-format",
                    "json",
                    "--input-version",
                    maps:get(validator_input, CycloneDXSpec),
                    "--fail-on-errors"
                ]}
            ]
        ),
        case child_status(Port, erlang:monotonic_time(millisecond) + 30000) of
            0 -> ok;
            1 -> fail(1, "CycloneDX schema validation failed", []);
            Status -> fail(2, "CycloneDX validator tool failed (exit ~p)", [Status])
        end
    after
        case file:delete(Candidate) of
            ok ->
                ok;
            {error, Reason} ->
                fail(
                    2,
                    "Cannot remove validation candidate ~ts: ~ts",
                    [Candidate, file:format_error(Reason)]
                )
        end
    end.

audit(Options) ->
    Output = required(output, Options),
    Fixture = maps:is_key(resolved, Options),
    Initial = #{
        <<"outcome">> => <<"error">>,
        <<"fixture">> => Fixture,
        <<"source_revision">> => null,
        <<"inventory_digest">> => null,
        <<"checked_packages">> => [],
        <<"groups">> => [],
        <<"scanner_status">> => <<"not completed">>
    },
    {Status, Report} = audit_revision(Options, Initial),
    ok = write(Output, [json:encode(Report), $\n]),
    io:format("Dependency audit ~ts; report: ~ts~n", [maps:get(<<"outcome">>, Report), Output]),
    case Status of
        0 ->
            ok;
        _ ->
            case maps:find(<<"error">>, Report) of
                {ok, Error} ->
                    io:format(standard_error, "Dependency audit error: ~ts~n", [Error]);
                error ->
                    ok
            end,
            halt(Status)
    end.

audit_revision(Options, Initial) ->
    try
        case maps:get(<<"fixture">>, Initial) of
            true ->
                audit_inventory(Options, Initial#{<<"source_revision">> => <<"fixture">>});
            false ->
                Source = project_source("."),
                Revision = maps:get(source_revision, Source),
                {Status0, Report} = audit_inventory(
                    Options, Initial#{<<"source_revision">> => Revision}
                ),
                audit_revision_recheck(Source, Status0, Report, ".")
        end
    catch
        throw:{dependency_error, Status, Message} ->
            {Status, Initial#{<<"error">> => Message}}
    end.

audit_revision_recheck(Source, Status, Report, RepositoryRoot) ->
    try
        input(project_source(RepositoryRoot) =:= Source, "project source changed during audit"),
        {Status, Report}
    catch
        throw:{dependency_error, ErrorStatus, Message} ->
            {ErrorStatus, Report#{
                <<"outcome">> => <<"error">>,
                <<"source_revision">> => null,
                <<"input_status">> => ErrorStatus,
                <<"error">> => Message
            }}
    end.

audit_inventory(Options, Initial) ->
    try
        Graph0 = inventory(Options),
        Graph = native_inventory(Graph0, Options, audit),
        require_complete_inventory(Graph, Options),
        lists:foreach(fun audit_mapping/1, maps:get(components, Graph)),
        Bom = complete_release_bom(bom(Graph, Options), Options),
        validate_schema(Bom, Options),
        audit_scan(Graph, Bom, Options, Initial)
    catch
        throw:{dependency_error, Status0, Message0} ->
            {Status0, Initial#{<<"error">> => Message0, <<"input_status">> => Status0}}
    end.

audit_scan(Graph, Bom, _Options, Initial) ->
    Cs = maps:get(components, Graph),
    Mappings = [{C, audit_mapping(C)} || C <- Cs],
    Expected = lists:sort([maps:get(<<"purl">>, P) || {_, {P, _}} <- Mappings]),
    input(Expected =/= [], "empty audit inventory"),
    Context = Initial#{
        <<"inventory_digest">> => hash(json:encode(Bom)),
        <<"groups">> => lists:usort([atom_to_binary(G) || C <- Cs, G <- maps:get(groups, C)]),
        <<"expected_packages">> => Expected,
        <<"group_packages">> => maps:from_list([
            {
                atom_to_binary(G),
                lists:sort([
                    maps:get(<<"purl">>, P)
                 || {C, {P, _}} <- Mappings, lists:member(G, maps:get(groups, C))
                ])
            }
         || G <- [runtime, build, documentation, test]
        ])
    },
    try
        Scanner = maps:get(scanner, tooling_lock()),
        lists:foreach(
            fun(App) ->
                case application:ensure_all_started(App) of
                    {ok, _} ->
                        ok;
                    {error, Reason} ->
                        fail(2, "Cannot start audit transport ~p: ~tp", [App, Reason])
                end
            end,
            [inets, ssl]
        ),
        Deadline = erlang:monotonic_time(millisecond) + 120000,
        ScanContext = Context#{
            <<"scanner_provider">> => <<"otp-osv-api">>,
            <<"scanner_version">> => list_to_binary(maps:get(version, Scanner)),
            <<"scanner_source_digest">> => hash(read(escript:script_name())),
            <<"advisory_service">> => list_to_binary(maps:get(url, Scanner))
        },
        audit_package_results(Cs, ScanContext, fun(Query) ->
            osv_request(maps:get(url, Scanner), Query, Deadline)
        end)
    catch
        throw:{dependency_error, _, Message} ->
            {2, Context#{
                <<"outcome">> => <<"error">>,
                <<"checked_packages">> => [],
                <<"error">> => Message,
                <<"scanner_status">> => <<"error">>
            }}
    end.

audit_package_results(Cs, Context, Fetch) ->
    try
        input(Cs =/= [], "empty audit inventory"),
        Mappings = [{C, audit_mapping(C)} || C <- Cs],
        Refs = [ref(identity(C)) || C <- Cs],
        input(length(Refs) =:= length(lists:usort(Refs)), "duplicate audit inventory identities"),
        Packages = [
            begin
                Vulnerabilities = osv_pages(Query, Fetch),
                #{
                    <<"package">> => Package,
                    <<"inventory_ref">> => ref(identity(C)),
                    <<"advisory_query">> => Query,
                    <<"vulnerabilities">> => Vulnerabilities
                }
            end
         || {C, {Package, Query}} <- Mappings
        ],
        Exit =
            case
                lists:any(
                    fun(P) ->
                        lists:any(
                            fun(V) -> not osv_withdrawn(V) end,
                            maps:get(<<"vulnerabilities">>, P)
                        )
                    end,
                    Packages
                )
            of
                true -> 1;
                false -> 0
            end,
        audit_result(Exit, Packages, Cs, Context)
    catch
        throw:{dependency_error, _, Message} ->
            {2, Context#{
                <<"outcome">> => <<"error">>,
                <<"checked_packages">> => [],
                <<"error">> => Message,
                <<"scanner_status">> => <<"error">>
            }}
    end.

audit_mapping(#{source := hex, name := Name, version := Version} = C) when
    is_binary(Name), is_binary(Version)
->
    PackageName = hex_name(C),
    input(
        package_name(Name) andalso package_name(PackageName) andalso
            exact_version(binary_to_list(Version)),
        "Hex audit identity"
    ),
    Package = #{
        <<"name">> => PackageName,
        <<"version">> => Version,
        <<"purl">> => purl(C),
        <<"ecosystem">> => <<"Hex">>
    },
    {Package, #{<<"package">> => #{<<"purl">> => purl(C)}}};
audit_mapping(
    #{
        source := {bundled, _},
        ecosystem := Ecosystem,
        name := Name,
        version := Version,
        purl := Purl
    } = C
) when
    (Ecosystem =:= hex orelse Ecosystem =:= nuget orelse Ecosystem =:= golang),
    is_binary(Name),
    byte_size(Name) > 0,
    is_binary(Version),
    is_binary(Purl)
->
    input(component_version(C), "bundled package audit identity"),
    Package = #{
        <<"name">> => Name,
        <<"version">> => Version,
        <<"purl">> => Purl,
        <<"ecosystem">> =>
            case Ecosystem of
                hex -> <<"Hex">>;
                nuget -> <<"NuGet">>;
                golang -> <<"Go">>
            end
    },
    {Package, #{<<"package">> => #{<<"purl">> => Purl}}};
audit_mapping(
    #{
        source := {bundled, _},
        source_repository := Repository,
        source_revision := Revision
    }
) when is_binary(Repository), is_binary(Revision) ->
    input(
        re:run(Revision, "^[0-9a-f]{40}$", [{capture, none}]) =:= match,
        "Git source audit revision"
    ),
    {Owner, Name} = github_source(Repository),
    Purl = iolist_to_binary([
        "pkg:github/",
        string:lowercase(binary_to_list(Owner)),
        "/",
        string:lowercase(binary_to_list(Name)),
        "@",
        Revision
    ]),
    Package = #{
        <<"name">> => Repository,
        <<"version">> => Revision,
        <<"purl">> => Purl,
        <<"ecosystem">> => <<"GIT">>
    },
    {Package, #{<<"commit">> => Revision}};
audit_mapping(
    #{
        source := {bundled, <<"system:ubuntu:", Release:5/binary, ":amd64">>},
        ecosystem := deb,
        name := Name,
        version := Version,
        purl := Purl
    } = C
) when
    (Release =:= <<"24.04">> orelse Release =:= <<"26.04">>),
    is_binary(Name), is_binary(Version), is_binary(Purl)
->
    Source = required(source_package, C),
    SourceVersion = required(source_version, C),
    input(is_binary(Source) andalso is_binary(SourceVersion), "Ubuntu source audit identity"),
    input(
        component_version(C) andalso native_package_name(binary_to_list(Source)) andalso
            native_package_version(binary_to_list(SourceVersion)),
        "Ubuntu source audit identity"
    ),
    Ecosystem = <<"Ubuntu:", Release/binary>>,
    Package = #{
        <<"name">> => Name,
        <<"version">> => Version,
        <<"purl">> => Purl,
        <<"ecosystem">> => Ecosystem
    },
    {Package, #{
        <<"package">> => #{<<"name">> => Source, <<"ecosystem">> => Ecosystem},
        <<"version">> => SourceVersion
    }};
audit_mapping(C) ->
    fail(2, "Unsupported audit component identity: ~tp", [C]).

github_source(<<"https://github.com/", Path/binary>>) ->
    case binary:split(Path, <<"/">>, [global]) of
        [Owner, Name0] ->
            Name = strip_git_suffix(Name0),
            ValidSegment =
                fun(Segment) ->
                    re:run(Segment, "^[A-Za-z0-9][A-Za-z0-9_.-]*$", [{capture, none}]) =:=
                        match
                end,
            input(ValidSegment(Owner) andalso ValidSegment(Name), "GitHub source repository"),
            {Owner, Name};
        _ ->
            fail(2, "Unsupported Git source repository for audit: ~ts", [Path])
    end;
github_source(Repository) ->
    fail(2, "Unsupported Git source repository for audit: ~ts", [Repository]).

canonical_github_repository(<<"https://github.com/", Path/binary>>) ->
    canonical_github_path(Path);
canonical_github_repository(<<"git@github.com:", Path/binary>>) ->
    canonical_github_path(Path);
canonical_github_repository(_) ->
    error.

canonical_github_path(Path0) ->
    Path =
        case
            byte_size(Path0) >= 4 andalso
                binary:part(Path0, byte_size(Path0) - 4, 4) =:= <<".git">>
        of
            true -> binary:part(Path0, 0, byte_size(Path0) - 4);
            false -> Path0
        end,
    case binary:split(Path, <<"/">>, [global]) of
        [Owner, Name] ->
            ValidSegment =
                fun(Segment) ->
                    re:run(Segment, "^[A-Za-z0-9][A-Za-z0-9_.-]*$", [{capture, none}]) =:=
                        match
                end,
            case ValidSegment(Owner) andalso ValidSegment(Name) of
                true ->
                    {ok, <<"https://github.com/", Owner/binary, "/", Name/binary, ".git">>};
                false ->
                    error
            end;
        _ ->
            error
    end.

valid_github_repository(Repository) when is_binary(Repository) ->
    canonical_github_repository(Repository) =:= {ok, Repository};
valid_github_repository(_) ->
    false.

strip_git_suffix(Name) when byte_size(Name) > 4 ->
    case binary:part(Name, byte_size(Name) - 4, 4) of
        <<".git">> ->
            binary:part(Name, 0, byte_size(Name) - 4);
        _ ->
            Name
    end;
strip_git_suffix(Name) ->
    Name.

osv_request(URL, Query, Deadline) ->
    Remaining = Deadline - erlang:monotonic_time(millisecond),
    input(Remaining > 0, "OSV audit deadline"),
    TLS = [
        {verify, verify_peer},
        {cacerts, osv_cacerts()},
        {customize_hostname_check, [
            {match_fun, public_key:pkix_verify_hostname_match_fun(https)}
        ]}
    ],
    case
        httpc:request(
            post,
            {URL, [{"accept", "application/json"}], "application/json", json:encode(Query)},
            [
                {ssl, TLS},
                {timeout, min(Remaining, 30000)},
                {connect_timeout, min(Remaining, 10000)},
                {autoredirect, false}
            ],
            [{body_format, binary}, {max_header_size, 65536}, {max_body_size, 33554432}]
        )
    of
        {ok, {{_, 200, _}, _, Bytes}} ->
            Bytes;
        {ok, {{_, Status, _}, _, _}} ->
            fail(2, "OSV service HTTP status ~p", [Status]);
        {error, Reason} ->
            fail(2, "OSV service request failed: ~tp", [Reason])
    end.

osv_cacerts() ->
    try public_key:cacerts_get() of
        Certs when is_list(Certs), Certs =/= [] -> Certs;
        Other -> fail(2, "Invalid OSV CA trust store: ~tp", [Other])
    catch
        error:Reason -> fail(2, "Cannot load OSV CA trust store: ~tp", [Reason])
    end.

osv_pages(Query, Fetch) ->
    osv_pages(Query, Fetch, [], #{}).

osv_pages(Query, Fetch, Tokens, Seen) ->
    Page = decode_scanner(Fetch(Query)),
    input(is_map(Page), "OSV response object"),
    input(
        lists:all(
            fun(K) ->
                lists:member(K, [<<"vulns">>, <<"next_page_token">>])
            end,
            maps:keys(Page)
        ),
        "OSV response fields"
    ),
    Vs = maps:get(<<"vulns">>, Page, []),
    input(proper_list(Vs), "OSV vulnerabilities"),
    NextSeen = lists:foldl(
        fun(V, Acc) ->
            input(is_map(V), "OSV advisory"),
            ID = maps:get(<<"id">>, V, invalid),
            input(is_binary(ID) andalso byte_size(ID) > 0, "OSV advisory id"),
            Affected = maps:get(<<"affected">>, V, invalid),
            input(
                proper_list(Affected) andalso Affected =/= [] andalso
                    lists:all(fun osv_affected/1, Affected),
                "OSV affected versions"
            ),
            validate_osv_withdrawn(V),
            input(not maps:is_key(ID, Acc), "duplicate OSV advisory"),
            Acc#{ID => true}
        end,
        Seen,
        Vs
    ),
    input(map_size(NextSeen) =< 10000, "OSV advisory count limit"),
    case maps:get(<<"next_page_token">>, Page, <<>>) of
        <<>> ->
            Vs;
        Token when is_binary(Token) ->
            input(
                byte_size(Token) =< 65536 andalso not lists:member(Token, Tokens) andalso
                    length(Tokens) < 100,
                "OSV pagination token/limit"
            ),
            Vs ++ osv_pages(Query#{<<"page_token">> => Token}, Fetch, [Token | Tokens], NextSeen);
        _ ->
            fail(2, "Invalid OSV pagination token", [])
    end.

osv_affected(#{<<"package">> := #{<<"name">> := Name, <<"ecosystem">> := Ecosystem}}) ->
    is_binary(Name) andalso byte_size(Name) > 0 andalso
        is_binary(Ecosystem) andalso byte_size(Ecosystem) > 0;
osv_affected(#{<<"ranges">> := Ranges} = Affected) ->
    not maps:is_key(<<"package">>, Affected) andalso proper_list(Ranges) andalso
        Ranges =/= [] andalso lists:all(fun osv_git_range/1, Ranges);
osv_affected(_) ->
    false.

validate_osv_withdrawn(V) ->
    case maps:find(<<"withdrawn">>, V) of
        {ok, Timestamp} ->
            input(valid_osv_timestamp(Timestamp), "OSV withdrawn timestamp");
        error ->
            ok
    end.

valid_osv_timestamp(Timestamp) when is_binary(Timestamp) ->
    case
        re:run(
            Timestamp,
            "^([0-9]{4})-([0-9]{2})-([0-9]{2})T([0-9]{2}):([0-9]{2}):([0-9]{2})(?:\\.[0-9]+)?(?:Z|[+-][0-9]{2}:[0-9]{2})\\z",
            [{capture, [1, 2, 3, 4, 5, 6], binary}]
        )
    of
        {match, [Year0, Month0, Day0, Hour0, Minute0, Second0]} ->
            Year = binary_to_integer(Year0),
            Month = binary_to_integer(Month0),
            Day = binary_to_integer(Day0),
            Hour = binary_to_integer(Hour0),
            Minute = binary_to_integer(Minute0),
            Second = binary_to_integer(Second0),
            calendar:valid_date({Year, Month, Day}) andalso Year > 0 andalso
                Hour < 24 andalso Minute < 60 andalso Second =< 60 andalso
                valid_osv_timezone(Timestamp);
        nomatch ->
            false
    end;
valid_osv_timestamp(_) ->
    false.

valid_osv_timezone(Timestamp) ->
    case
        re:run(Timestamp, "[+-]([0-9]{2}):([0-9]{2})\\z", [
            {capture, [1, 2], binary}
        ])
    of
        {match, [Hours0, Minutes0]} ->
            binary_to_integer(Hours0) < 24 andalso binary_to_integer(Minutes0) < 60;
        nomatch ->
            true
    end.

osv_withdrawn(V) ->
    maps:is_key(<<"withdrawn">>, V).

osv_git_range(#{<<"type">> := <<"GIT">>, <<"repo">> := Repo, <<"events">> := Events}) ->
    is_binary(Repo) andalso byte_size(Repo) > 0 andalso
        proper_list(Events) andalso Events =/= [] andalso
        lists:all(
            fun(Event) ->
                is_map(Event) andalso map_size(Event) =:= 1 andalso
                    lists:all(
                        fun({Key, Value}) ->
                            lists:member(Key, [
                                <<"introduced">>, <<"fixed">>, <<"last_affected">>, <<"limit">>
                            ]) andalso
                                is_binary(Value) andalso byte_size(Value) > 0
                        end,
                        maps:to_list(Event)
                    )
            end,
            Events
        );
osv_git_range(_) ->
    false.

audit_result(Exit, RawPackages, Cs, Context) ->
    try
        input(Exit =:= 0 orelse Exit =:= 1, "scanner service/tool status"),
        Packages = scanner_packages(#{<<"results">> => [#{<<"packages">> => RawPackages}]}),
        ByRef = maps:from_list([{ref(identity(C)), C} || C <- Cs]),
        Actual = lists:sort([required(<<"inventory_ref">>, P) || P <- Packages]),
        input(Actual =:= lists:sort(maps:keys(ByRef)), "scanner package coverage"),
        Findings = lists:append([maps:get(<<"vulnerabilities">>, P, []) || P <- Packages]),
        ActiveFindings = [V || V <- Findings, not osv_withdrawn(V)],
        input((Exit =:= 1) =:= (ActiveFindings =/= []), "scanner outcome consistency"),
        Checked = [
            begin
                C = maps:get(maps:get(<<"inventory_ref">>, P), ByRef),
                {Package, Query} = audit_mapping(C),
                input(
                    maps:get(<<"package">>, P) =:= Package andalso
                        required(<<"advisory_query">>, P) =:= Query,
                    "scanner package/query identity"
                ),
                P#{
                    <<"inventory_groups">> => lists:sort([
                        atom_to_binary(G)
                     || G <- maps:get(groups, C)
                    ]),
                    <<"shipped">> => maps:get(shipped, C)
                }
            end
         || P <- Packages
        ],
        Outcome =
            case Exit of
                0 -> <<"clean">>;
                1 -> <<"vulnerable">>
            end,
        {Exit, Context#{
            <<"outcome">> => Outcome,
            <<"scanner_status">> => <<"success">>,
            <<"checked_packages">> => Checked
        }}
    catch
        throw:{dependency_error, _, Message} ->
            {2, Context#{
                <<"outcome">> => <<"error">>,
                <<"checked_packages">> => [],
                <<"error">> => Message,
                <<"scanner_status">> => <<"error">>
            }}
    end.

scanner_packages(#{<<"results">> := Results}) ->
    input(proper_list(Results), "scanner results"),
    lists:flatmap(
        fun(Result) ->
            input(is_map(Result), "scanner result"),
            Packages = maps:get(<<"packages">>, Result, invalid),
            input(proper_list(Packages), "scanner packages"),
            lists:foreach(
                fun(P) ->
                    input(is_map(P), "scanner package entry"),
                    Identity = maps:get(<<"package">>, P, invalid),
                    input(is_map(Identity), "scanner package identity"),
                    input(
                        lists:all(
                            fun(K) ->
                                V = maps:get(K, Identity, invalid),
                                is_binary(V) andalso byte_size(V) > 0
                            end,
                            [<<"name">>, <<"version">>, <<"purl">>, <<"ecosystem">>]
                        ),
                        "scanner package identity"
                    ),
                    Vs = maps:get(<<"vulnerabilities">>, P, []),
                    input(proper_list(Vs), "scanner vulnerabilities"),
                    lists:foreach(
                        fun(V) ->
                            input(is_map(V), "scanner advisory"),
                            Id = maps:get(<<"id">>, V, invalid),
                            input(is_binary(Id) andalso byte_size(Id) > 0, "scanner advisory id"),
                            Affected = maps:get(<<"affected">>, V, invalid),
                            input(
                                proper_list(Affected) andalso Affected =/= [],
                                "scanner affected versions"
                            ),
                            validate_osv_withdrawn(V)
                        end,
                        Vs
                    )
                end,
                Packages
            ),
            Packages
        end,
        Results
    );
scanner_packages(_) ->
    fail(2, "Invalid scanner results", []).

decode_scanner(Bytes) ->
    decode_json(Bytes, "OSV").

capture_tool(Path, Args) ->
    capture_tool(Path, Args, 16777216).

capture_tool(Path, Args, Limit) ->
    Port = start_tool(Path, [binary, exit_status, stderr_to_stdout, use_stdio, {args, Args}]),
    capture_tool(Port, [], 0, Limit, erlang:monotonic_time(millisecond) + 120000).

capture_tool(Port, Chunks, Size, Limit, Deadline) ->
    receive
        {Port, {data, Data}} ->
            case Size + byte_size(Data) =< Limit of
                true ->
                    capture_tool(Port, [Data | Chunks], Size + byte_size(Data), Limit, Deadline);
                false ->
                    port_close(Port),
                    fail(2, "Dependency tool output exceeded ~B bytes", [Limit])
            end;
        {Port, {exit_status, Status}} ->
            {Status, iolist_to_binary(lists:reverse(Chunks))}
    after max(0, Deadline - erlang:monotonic_time(millisecond)) ->
        port_close(Port),
        fail(2, "Dependency tool exceeded its execution deadline", [])
    end.

validation_candidate(Base, Data, Attempts) ->
    tool_candidate(Base, Data, ".cdx.json", Attempts).

tool_candidate(Base, Data, Extension, Attempts) when Attempts > 0 ->
    Name = os:getpid() ++ "-" ++ binary_to_list(hash(crypto:strong_rand_bytes(16))),
    Path = filename:join([Base, "inventory-validation", Name ++ Extension]),
    make_parent(Path),
    case file:write_file(Path, Data, [exclusive]) of
        ok ->
            Path;
        {error, eexist} ->
            tool_candidate(Base, Data, Extension, Attempts - 1);
        {error, Reason} ->
            fail(
                2,
                "Cannot create validation candidate ~ts: ~ts",
                [Path, file:format_error(Reason)]
            )
    end;
tool_candidate(_, _, _, 0) ->
    fail(2, "Cannot reserve a unique validation candidate after three attempts", []).

require_complete_inventory(Graph, Options) ->
    case maps:is_key(resolved, Options) of
        true ->
            ok;
        false ->
            input(
                maps:is_key(release_dir, Options),
                "Complete release/tool inventory requires --release-dir"
            ),
            validate_complete_inventory(Graph, maps:get(profile, Options))
    end.

validate_complete_inventory(Graph, Profile) ->
    validate_graph(Graph, Profile),
    Components = maps:get(components, Graph),
    Identities = [identity(C) || C <- Components],
    Names = [maps:get(name, C) || C <- Components],
    ensure(
        maps:get(management_core, Graph, undefined) =:=
            #{name => opendsc, path => "../opendsc", manager => rebar3},
        "Complete release inventory is missing the management path-core identity",
        []
    ),
    ManagementRuntime = maps:get(management_runtime, Graph, []),
    ensure(
        ManagementRuntime =/= [] andalso
            lists:all(
                fun(Id) ->
                    case [C || C <- Components, identity(C) =:= Id] of
                        [#{shipped := true, groups := Groups}] ->
                            lists:member(runtime, Groups);
                        _ ->
                            false
                    end
                end,
                ManagementRuntime
            ),
        "Complete release inventory is missing shipped management runtime packages",
        []
    ),
    lists:foreach(
        fun(Name) ->
            ensure(
                lists:member(Name, Names),
                "Complete release inventory is missing component ~ts",
                [Name]
            )
        end,
        [<<"opendsc">>, <<"erts">>, <<"release-root-files">>]
    ),
    Groups = lists:usort([Group || C <- Components, Group <- maps:get(groups, C)]),
    lists:foreach(
        fun(Group) ->
            ensure(
                lists:member(Group, Groups),
                "Complete release inventory is missing dependency group ~p",
                [Group]
            )
        end,
        [runtime, build, documentation, test]
    ),
    NativeProfiles = maps:get(native_profiles, Graph, #{}),
    lists:foreach(
        fun(ProfileName) ->
            ProfileIds = maps:get(ProfileName, NativeProfiles, []),
            ensure(
                ProfileIds =/= [] andalso
                    lists:all(fun(Id) -> lists:member(Id, Identities) end, ProfileIds),
                "Complete release inventory is missing reconciled ~p profile components",
                [ProfileName]
            )
        end,
        [default, test]
    ),
    Native = maps:get(native, Graph, #{}),
    ensure(
        is_map(Native) andalso map_size(Native) > 0,
        "Complete release inventory is missing native package reconciliation",
        []
    ),
    SystemSources = lists:usort([
        Source
     || #{source := {bundled, <<"system:", _/binary>> = Source}} <- Components
    ]),
    ensure(
        SystemSources =/= [],
        "Complete release inventory is missing native-system components",
        []
    ),
    ensure(
        SystemSources =:= [<<"system:ubuntu:26.04:amd64">>],
        "Unsupported or mixed native-system platforms",
        []
    ),
    {Project, Root} =
        case
            {
                [
                    C
                 || C <- Components,
                    maps:get(name, C) =:= <<"opendsc">>,
                    maps:get(source, C) =:= {bundled, <<"release:opendsc">>},
                    maps:get(shipped, C)
                ],
                [
                    C
                 || C <- Components,
                    maps:get(name, C) =:= <<"release-root-files">>,
                    maps:get(source, C) =:= {bundled, <<"release:opendsc">>},
                    maps:get(shipped, C)
                ]
            }
        of
            {[ProjectComponent], [RootComponent]} ->
                {ProjectComponent, RootComponent};
            _ ->
                fail(
                    1,
                    "Complete release inventory is missing shipped source-attributed components",
                    []
                )
        end,
    ensure(
        maps:get(source_repository, Project) =:= maps:get(source_repository, Root) andalso
            maps:get(source_revision, Project) =:= maps:get(source_revision, Root),
        "Project and release-root source attribution differs",
        []
    ),
    ManagementAppVersion =
        maps:get(version, maps:get(management_application, Graph)),
    ManagementApps = [
        C
     || C <- Components,
        maps:get(name, C) =:= <<"opendsc_management">>,
        maps:get(source, C) =:= {bundled, <<"release:management">>},
        maps:get(version, C) =:= list_to_binary(ManagementAppVersion),
        maps:get(shipped, C)
    ],
    ensure(
        case ManagementApps of
            [ManagementApp] ->
                maps:get(source_repository, ManagementApp) =:=
                    maps:get(source_repository, Project) andalso
                    maps:get(source_revision, ManagementApp) =:=
                        maps:get(source_revision, Project);
            _ ->
                false
        end,
        "Complete release inventory is missing source-attributed management application",
        []
    ),
    ElixirRuntime = maps:get(management_elixir_runtime, Graph),
    ElixirVersion = list_to_binary(maps:get(version, ElixirRuntime)),
    ElixirSource = {bundled, <<"toolchain:elixir:", ElixirVersion/binary>>},
    lists:foreach(
        fun(Name) ->
            Matches = [
                C
             || C <- Components,
                maps:get(name, C) =:= atom_to_binary(Name),
                maps:get(source, C) =:= ElixirSource,
                maps:get(version, C) =:= ElixirVersion,
                maps:get(shipped, C)
            ],
            ensure(
                case Matches of
                    [C] ->
                        maps:get(source_repository, C) =:=
                            list_to_binary(maps:get(source_repository, ElixirRuntime)) andalso
                            maps:get(source_revision, C) =:=
                                list_to_binary(maps:get(source_revision, ElixirRuntime));
                    _ ->
                        false
                end,
                "Complete release inventory is missing pinned Elixir application: ~p",
                [Name]
            )
        end,
        [elixir, eex, logger]
    ),
    ensure(
        lists:any(
            fun
                (#{name := <<"erts">>, source := {bundled, <<"otp:", _/binary>>}, shipped := true}) ->
                    true;
                (_) ->
                    false
            end,
            Components
        ),
        "Complete release inventory is missing shipped OTP ERTS",
        []
    ).

complete_release_bom(Bom, Options) ->
    case maps:is_key(resolved, Options) of
        true ->
            Bom;
        false ->
            Metadata = maps:get(<<"metadata">>, Bom),
            Bom#{
                <<"metadata">> => Metadata#{
                    <<"properties">> => [
                        property(<<"opendsc:inventory-scope">>, <<"complete-release-tool">>),
                        property(<<"opendsc:complete-release">>, <<"true">>)
                    ]
                }
            }
    end.

make_parent(Path) ->
    case filelib:ensure_dir(Path) of
        ok ->
            ok;
        {error, Reason} ->
            fail(
                2,
                "Cannot create output directory: ~ts",
                [file:format_error(Reason)]
            )
    end.

terms(Path) ->
    case file:consult(Path) of
        {ok, Values} -> Values;
        {error, Reason} -> fail(2, "Cannot read terms from ~ts: ~tp", [Path, Reason])
    end.

application_manifest_path(Root) ->
    Relocated = filename:join([Root, "apps", "nf", "opendsc", "src", "opendsc.app.src"]),
    case file:read_file_info(Relocated) of
        {ok, #file_info{type = regular}} -> Relocated;
        {error, enoent} -> filename:join([Root, "src", "opendsc.app.src"]);
        Error -> fail(2, "Cannot inspect application metadata in ~ts: ~tp", [Relocated, Error])
    end.

term(Path) ->
    case terms(Path) of
        [Value] -> Value;
        _ -> fail(2, "Expected exactly one term in ~ts", [Path])
    end.

parse_term(Bin, Path) ->
    Text =
        case unicode:characters_to_list(Bin) of
            Characters when is_list(Characters) -> Characters;
            _ -> fail(2, "Invalid UTF-8 term in ~ts", [Path])
        end,
    case erl_scan:string(Text) of
        {ok, Tokens, _} ->
            case erl_parse:parse_term(Tokens) of
                {ok, Value} -> Value;
                {error, Reason} -> fail(2, "Invalid term in ~ts: ~tp", [Path, Reason])
            end;
        Error ->
            fail(2, "Invalid term tokens in ~ts: ~tp", [Path, Error])
    end.

read(Path) ->
    case file:read_file(Path) of
        {ok, Bin} -> Bin;
        {error, Reason} -> fail(2, "Cannot read ~ts: ~ts", [Path, file:format_error(Reason)])
    end.

write(Path, Data) ->
    case file:write_file(Path, Data) of
        ok -> ok;
        {error, Reason} -> fail(2, "Cannot write ~ts: ~ts", [Path, file:format_error(Reason)])
    end.

hash(Bin) -> string:lowercase(binary:encode_hex(crypto:hash(sha256, Bin))).

ensure(true, _, _) -> ok;
ensure(false, Format, Args) -> fail(1, Format, Args).

fail(Status, Format, Args) ->
    throw({dependency_error, Status, unicode:characters_to_binary(io_lib:format(Format, Args))}).

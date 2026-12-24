-module(opendsc_release_inventory_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("kernel/include/file.hrl").

release_inventory_test_() ->
    {timeout, 120, fun release_inventory/0}.

elf_requirements_test_() ->
    {timeout, 120, fun() -> release_subject(fun elf_contract/1) end}.

actual_release_native_observation_test_() ->
    case os:getenv("OPENDSC_TEST_RELEASE_DIR") of
        false -> [];
        Release -> {timeout, 180, fun() -> release_subject(fun(_) ->
            actual_release_native_observation_contract(Release)
        end) end}
    end.

actual_native_system_reconciliation_test_() ->
    case os:getenv("OPENDSC_TEST_RELEASE_DIR") of
        false -> [];
        Release -> {timeout, 240, fun() -> release_subject(fun(_) ->
            actual_native_system_reconciliation_contract(Release)
        end) end}
    end.

native_system_observation_test_() ->
    case {os:type(), file:read_file("/etc/os-release")} of
        {{unix, linux}, {ok, OsRelease}} ->
            case supported_ubuntu_26_amd64(OsRelease) of
                true ->
                    {timeout, 120, fun() ->
                        release_subject(fun native_system_observation_contract/1)
                    end};
                false ->
                    []
            end;
        _ ->
            []
    end.

native_observation_cli_test_() ->
    {timeout, 120, fun() -> release_subject(fun native_observation_cli_contract/1) end}.

build_otp_observation_test_() ->
    {timeout, 120, fun() -> release_subject(fun build_otp_observation_contract/1) end}.

native_closure_test_() ->
    {timeout, 120, fun() -> release_subject(fun native_closure_contract/1) end}.

native_package_observation_test_() ->
    {timeout, 30, fun() -> release_subject(fun native_package_observation_contract/1) end}.

native_library_observation_test_() ->
    {timeout, 60, fun() -> release_subject(fun native_library_observation_contract/1) end}.

ubuntu_26_provider_and_launcher_test_() ->
    case os:getenv("OPENDSC_TEST_RELEASE_DIR") of
        false -> [];
        _ -> {timeout, 120, fun() ->
            release_subject(fun ubuntu_26_provider_and_launcher_contract/1)
        end}
    end.

native_launcher_path_test_() ->
    {timeout, 30, fun() -> release_subject(fun native_launcher_path_contract/1) end}.

release_reconciled_manifests_test_() ->
    {timeout, 30, fun() -> release_subject(fun release_reconciled_manifests_contract/1) end}.

build_otp_reconciled_manifests_test_() ->
    {timeout, 30, fun() -> release_subject(fun build_otp_reconciled_manifests_contract/1) end}.

native_system_architecture_test_() ->
    {timeout, 30, fun() -> release_subject(fun native_system_architecture_contract/1) end}.

native_system_platform_test_() ->
    {timeout, 30, fun() -> release_subject(fun native_system_platform_contract/1) end}.

release_configuration_modes_test_() ->
    case os:type() of
        {unix, linux} ->
            {timeout, 120, fun() ->
                release_subject(fun release_configuration_modes_contract/1)
            end};
        _ ->
            []
    end.

backup_escript_normalization_test_() ->
    case os:type() of
        {unix, linux} ->
            {timeout, 30, fun backup_escript_normalization_contract/0};
        _ ->
            []
    end.

release_configuration_applications_test_() ->
    fun release_configuration_applications_contract/0.

management_release_layout_test_() ->
    fun management_release_layout_contract/0.

management_release_artifact_test_() ->
    case os:getenv("OPENDSC_REQUIRE_RELEASE_INVENTORY") of
        "1" ->
            [
                {timeout, 120, fun management_release_artifact_contract/0},
                {timeout, 120, fun() -> release_subject(fun management_root_manifest_contract/1) end}
            ];
        _ -> []
    end.

management_stage_components_test_() ->
    {timeout, 30, fun() -> release_subject(fun management_stage_components_contract/1) end}.

management_release_layout_contract() ->
    {ok, Terms} = file:consult("rebar.config"),
    Relx = proplists:get_value(relx, Terms),
    {release, {opendsc, _Version}, Applications} = lists:keyfind(release, 1, Relx),
    Positions = maps:from_list(lists:zip(Applications, lists:seq(1, length(Applications)))),
    ?assertEqual(length(Applications), map_size(Positions)),
    ?assert(maps:get(opendsc, Positions) < maps:get(opendsc_management, Positions)),
    {lib_dirs, LibDirs} = lists:keyfind(lib_dirs, 1, Relx),
    ?assert(lists:member("_build/management-runtime", LibDirs)),
    {overlay, Overlay} = lists:keyfind(overlay, 1, Relx),
    ?assert(
        lists:member(
            {copy, "_build/management/opendsc-management", "bin/opendsc-management"},
            Overlay
        )
    ),
    ?assert(
        lists:member(
            {copy, "_build/cli/opendsc-backup", "bin/opendsc-backup"},
            Overlay
        )
    ).

management_release_artifact_contract() ->
    BuildRoot = release_build_root(),
    ReleaseRoot = filename:join([BuildRoot, "default", "rel", "opendsc"]),
    {ok, Terms} = file:consult("rebar.config"),
    Relx = proplists:get_value(relx, Terms),
    {release, {opendsc, ReleaseVersion}, _} = lists:keyfind(release, 1, Relx),
    RelFile = filename:join([ReleaseRoot, "releases", ReleaseVersion, "opendsc.rel"]),
    {ok, [{release, {"opendsc", CoreVersion}, {erts, _}, Applications}]} = file:consult(RelFile),
    ApplicationIdentities = [release_application_identity(Application) || Application <- Applications],
    Names = [Name || {Name, _} <- ApplicationIdentities],
    ?assertEqual(length(Names), length(lists:usort(Names))),
    ?assertEqual(1, length([Name || Name <- Names, Name =:= opendsc])),
    {CoreBefore, [opendsc | AfterCore]} = lists:splitwith(
        fun(Name) -> Name =/= opendsc end, Names
    ),
    ?assertNot(lists:member(opendsc_management, CoreBefore)),
    ?assert(lists:member(opendsc_management, AfterCore)),
    {ok, [Tooling]} = file:consult("config/tooling.lock"),
    #{applications := OtpApps} = maps:get(otp_release, Tooling),
    #{
        application := #{version := ManagementVersion},
        elixir_runtime := #{version := ElixirVersion},
        packages := Packages
    } = maps:get(management, Tooling),
    RuntimePackages = [Package || Package = #{scope := runtime} <- Packages],
    NativePackages = maps:get(runtime_packages, Tooling),
    ManagementApps = [{opendsc_management, ManagementVersion} | [
        {App, ElixirVersion} || App <- [elixir, eex, logger]
    ]],
    ExpectedApplications = OtpApps ++ [
        {maps:get(name, Package), maps:get(version, Package)}
     || Package <- RuntimePackages ++ NativePackages
    ] ++ [{opendsc, CoreVersion} | ManagementApps],
    ?assertEqual(
        lists:usort(ExpectedApplications),
        lists:sort(ApplicationIdentities)
    ),
    ?assert(lists:member({opentelemetry, "1.7.0", temporary}, Applications)),
    NativeNames = [maps:get(name, Package) || Package <- NativePackages],
    lists:foreach(
        fun(#{name := Name, version := Version}) ->
            ?assert(lists:member({Name, Version}, ApplicationIdentities)),
            AppFile = filename:join([
                ReleaseRoot,
                "lib",
                atom_to_list(Name) ++ "-" ++ Version,
                "ebin",
                atom_to_list(Name) ++ ".app"
            ]),
            ?assert(filelib:is_regular(AppFile))
        end,
        RuntimePackages
    ),
    StageRoot = filename:join(BuildRoot, "management-runtime"),
    {ok, StagedApps} = file:list_dir(StageRoot),
    ExpectedStagedApps = lists:sort(
        [
            atom_to_list(maps:get(name, Package)) ++ "-" ++ maps:get(version, Package)
         || Package <- RuntimePackages,
            not lists:member(maps:get(name, Package), NativeNames)
        ] ++ [atom_to_list(Name) ++ "-" ++ Version || {Name, Version} <- ManagementApps]
    ),
    ?assertEqual(ExpectedStagedApps, lists:sort(StagedApps)),
    lists:foreach(
        fun({Executable, SourcePath}) ->
            Path = filename:join([ReleaseRoot, "bin", Executable]),
            {ok, #file_info{type = regular, mode = Mode}} = file:read_file_info(Path),
            ?assertEqual(8#755, Mode band 8#777),
            ?assertEqual(file:read_file(SourcePath), file:read_file(Path))
        end,
        [
            {"opendsc-management", filename:join([BuildRoot, "management", "opendsc-management"])},
            {"opendsc-backup", filename:join([BuildRoot, "cli", "opendsc-backup"])}
        ]
    ),
    {0, ManagementHelp} = run_release_cli(
        filename:join([ReleaseRoot, "bin", "opendsc-management"])
    ),
    ?assertNotEqual(nomatch, binary:match(ManagementHelp, <<"peers list">>)),
    {0, BackupHelp} = run_release_cli(filename:join([ReleaseRoot, "bin", "opendsc-backup"])),
    ?assertNotEqual(nomatch, binary:match(BackupHelp, <<"opendsc-backup restore">>)).

release_application_identity({Name, Version}) ->
    {Name, Version};
release_application_identity({Name, Version, _Mode}) ->
    {Name, Version}.

management_root_manifest_contract(_Root) ->
    BuildRoot = release_build_root(),
    ReleaseRoot = filename:join([BuildRoot, "default", "rel", "opendsc"]),
    {ok, [Tooling]} = file:consult("config/tooling.lock"),
    Otp = maps:get(otp_release, Tooling),
    case maps:is_key(root_manifest, Otp) of
        true -> ok;
        false -> error(verified_per_build_native_evidence_unavailable)
    end,
    #{
        erts := Erts,
        root_manifest := Manifest,
        native_requirements := NativeRequirements,
        build_runtime := #{runpaths := Runpaths}
    } = Otp,
    ErtsComponent = #{name => <<"erts">>, version => list_to_binary(Erts), source => toolchain},
    Project = #{
        source_repository => <<"https://github.com/bertuola/OpenDSC.git">>,
        source_revision => binary:copy(<<"a">>, 40)
    },
    Subject = opendsc_release_inventory_subject,
    _ = Subject:management_lock_inventory(Tooling),
    Packages = Subject:runtime_packages(BuildRoot),
    Components = [Subject:package(Package, Packages, BuildRoot) || Package <- Packages] ++
        Subject:management_release_components(BuildRoot, Tooling, Project),
    AppRoot = filename:join([BuildRoot, "default", "lib", "opendsc"]),
    #{application_dependencies := Applications} = Subject:release_inventory(
        ReleaseRoot, undefined, Otp, code:root_dir(), AppRoot, Components, Project
    ),
    ?assertEqual(ok, Subject:release_configuration(AppRoot, Applications)),
    ?assertMatch(
        #{integrity_scope := <<"release-files">>, shipped := true},
        opendsc_release_inventory_subject:release_root(
            ReleaseRoot, "0.1.0", Manifest, [ErtsComponent], Project
        )
    ),
    ?assertMatch(
        #{native_requirements_scope := <<"elf-dynamic-declarations">>},
        opendsc_release_inventory_subject:release_native_requirements(
            ReleaseRoot, NativeRequirements, Runpaths
        )
    ).

management_stage_components_contract(Root) ->
    {ok, [Tooling]} = file:consult("config/tooling.lock"),
    Management = maps:get(management, Tooling),
    NativePackages = maps:get(runtime_packages, Tooling),
    Rows = [
        #{
            <<"name">> => atom_to_binary(maps:get(name, Package)),
            <<"package">> => atom_to_binary(
                case lists:search(
                    fun(Native) -> maps:get(name, Native) =:= maps:get(name, Package) end,
                    NativePackages
                ) of
                    {value, Native} -> maps:get(package_name, Native, maps:get(name, Native));
                    false -> maps:get(name, Package)
                end
            ),
            <<"version">> => list_to_binary(maps:get(version, Package)),
            <<"checksum">> => list_to_binary(maps:get(checksum, Package)),
            <<"dependencies">> => []
        }
     || Package <- maps:get(packages, Management)
    ],
    put(management_mix_inventory, #{<<"packages">> => Rows}),
    Base = filename:join(Root, "build"),
    Stage = filename:join(Base, "management-runtime"),
    NativeNames = [maps:get(name, Package) || Package <- maps:get(runtime_packages, Tooling)],
    RuntimePackages = [
        Package
     || Package = #{scope := runtime} <- maps:get(packages, Management),
        not lists:member(maps:get(name, Package), NativeNames)
    ],
    lists:foreach(
        fun(#{name := Name, version := Version}) ->
            write_staged_application(Stage, Name, Version)
        end,
        RuntimePackages
    ),
    Application = maps:get(application, Management),
    ElixirRuntime = maps:get(elixir_runtime, Management),
    ElixirVersion = maps:get(version, ElixirRuntime),
    lists:foreach(
        fun({Name, Version}) -> write_staged_application(Stage, Name, Version) end,
        [
            {maps:get(name, Application), maps:get(version, Application)},
            {elixir, ElixirVersion},
            {eex, ElixirVersion},
            {logger, ElixirVersion}
        ]
    ),
    ProjectSource = #{
        source_repository => <<"https://github.com/bertuola/OpenDSC.git">>,
        source_revision => list_to_binary(lists:duplicate(40, $a))
    },
    Components = opendsc_release_inventory_subject:management_release_components(
        Base,
        Tooling,
        ProjectSource
    ),
    ExpectedNames = [
        atom_to_binary(Name)
     || Name <-
            [maps:get(name, Application), elixir, eex, logger] ++
                [maps:get(name, Package) || Package <- RuntimePackages]
    ],
    ?assertEqual(lists:sort(ExpectedNames), lists:sort([maps:get(name, C) || C <- Components])),
    ?assert(lists:member(
        <<"opendsc_management">>,
        [maps:get(name, C) || C <- Components]
    )),
    ?assertEqual(
        lists:sort([<<"elixir">>, <<"eex">>, <<"logger">>]),
        lists:sort([
            maps:get(name, C)
         || C <- Components,
            maps:get(source, C) =:= {bundled, <<"toolchain:elixir:1.20.5">>}
        ])
    ),
    Extra = filename:join(Stage, "unlocked-1.0.0"),
    ok = file:make_dir(Extra),
    ?assertThrow(
        {dependency_error, 1, _},
        opendsc_release_inventory_subject:management_release_components(
            Base,
            Tooling,
            ProjectSource
        )
    ),
    ok = file:del_dir(Extra),
    Missing = filename:join(Stage, "bandit-1.15.0"),
    ok = file:del_dir_r(Missing),
    ?assertThrow(
        {dependency_error, 1, _},
        opendsc_release_inventory_subject:management_release_components(
            Base,
            Tooling,
            ProjectSource
        )
    ).

write_staged_application(Stage, Name, Version) ->
    ApplicationFile = filename:join([
        Stage,
        atom_to_list(Name) ++ "-" ++ Version,
        "ebin",
        atom_to_list(Name) ++ ".app"
    ]),
    write(
        filename:dirname(filename:dirname(filename:dirname(ApplicationFile))),
        filename:join([
            atom_to_list(Name) ++ "-" ++ Version,
            "ebin",
            atom_to_list(Name) ++ ".app"
        ]),
        app(Name, Version, [kernel, stdlib])
    ).

run_release_cli(Path) ->
    Port = open_port(
        {spawn_executable, Path},
        [binary, exit_status, use_stdio, stderr_to_stdout, {args, ["--help"]}]
    ),
    collect_mode_normalizer(Port, <<>>).

release_build_root() ->
    case os:getenv("REBAR_BASE_DIR") of
        false ->
            filename:absname("_build");
        Base ->
            filename:absname(Base)
    end.

backup_escript_normalization_contract() ->
    Root = filename:absname(
        filename:join([
            "/tmp",
            "backup-escript-tests",
            os:getpid() ++ "-" ++ integer_to_list(erlang:unique_integer([positive]))
        ])
    ),
    First = filename:join(Root, "first.escript"),
    Second = filename:join(Root, "second.escript"),
    try
        ok = filelib:ensure_dir(First),
        write_backup_escript(First, {{2025, 1, 2}, {3, 4, 6}}),
        write_backup_escript(Second, {{2026, 6, 7}, {8, 9, 10}}),
        {ok, OriginalFirst} = file:read_file(First),
        {ok, OriginalSecond} = file:read_file(Second),
        ?assertNotEqual(OriginalFirst, OriginalSecond),
        Script = filename:absname("scripts/normalize_backup_escript.escript"),
        Escript = os:find_executable("escript"),
        lists:foreach(
            fun(Path) ->
                Port = open_port(
                    {spawn_executable, Escript},
                    [binary, exit_status, use_stdio, stderr_to_stdout, {args, [Script, Path]}]
                ),
                ?assertMatch({0, _}, collect_mode_normalizer(Port, <<>>))
            end,
            [First, Second]
        ),
        {ok, NormalizedFirst} = file:read_file(First),
        ?assertEqual({ok, NormalizedFirst}, file:read_file(Second)),
        {ok, Sections} = escript:extract(First, []),
        {archive, Archive} = lists:keyfind(archive, 1, Sections),
        ?assertEqual(
            {ok, [{"opendsc_backup_cli/ebin/example.beam", <<"deterministic backup module">>}]},
            zip:extract(Archive, [memory])
        ),
        {ok, #file_info{mode = FirstMode}} = file:read_file_info(First),
        {ok, #file_info{mode = SecondMode}} = file:read_file_info(Second),
        ?assertEqual(8#755, FirstMode band 8#777),
        ?assertEqual(8#755, SecondMode band 8#777)
    after
        remove_owned(Root)
    end.

write_backup_escript(Path, Timestamp) ->
    Content = <<"deterministic backup module">>,
    Info = #file_info{
        size = byte_size(Content),
        type = regular,
        mode = 8#100644,
        mtime = Timestamp,
        atime = Timestamp,
        ctime = Timestamp
    },
    {ok, Bytes} = escript:create(binary, [
        shebang,
        {archive, [{"opendsc_backup_cli/ebin/example.beam", Content, Info}], [memory]}
    ]),
    ok = file:write_file(Path, Bytes),
    ok = file:change_mode(Path, 8#755).

release_configuration_applications_contract() ->
    Applications = #{
        kernel => [],
        crypto => [kernel],
        ssl => [crypto],
        systemd => [kernel],
        opendsc_management => [opendsc, ssl]
    },
    Dependencies = [kernel, systemd],
    Roots = [opendsc, opendsc_management],
    release_subject(fun(_) ->
        ?assertEqual(
            ok,
            opendsc_release_inventory_subject:release_configuration_applications(
                Dependencies, Roots, Applications
            )
        ),
        ?assertThrow(
            {dependency_error, 1, _},
            opendsc_release_inventory_subject:release_configuration_applications(
                Dependencies, Roots, maps:remove(crypto, Applications)
            )
        ),
        ?assertThrow(
            {dependency_error, 1, _},
            opendsc_release_inventory_subject:release_configuration_applications(
                Dependencies, Roots, Applications#{eunit => [kernel]}
            )
        ),
        ?assertThrow(
            {dependency_error, 1, _},
            opendsc_release_inventory_subject:release_configuration_applications(
                Dependencies, [opendsc, unsupported], Applications
            )
        )
    end).

release_otp_provenance_test_() ->
    case os:type() of
        {unix, linux} ->
            {timeout, 120, fun() -> release_subject(fun release_otp_provenance_contract/1) end};
        _ ->
            []
    end.

project_source_test_() ->
    {timeout, 30, fun() -> release_subject(fun project_source_contract/1) end}.

complete_inventory_test_() ->
    {timeout, 30, fun() -> release_subject(fun complete_inventory_contract/1) end}.

project_source_contract(Root) ->
    Source = filename:join(Root, "project-source"),
    ok = file:make_dir(Source),
    Git = fun(Args) ->
        {0, Output} = opendsc_release_inventory_subject:capture_tool(
            os:find_executable("git"),
            [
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
            ]
        ),
        string:trim(Output)
    end,
    _ = Git(["init"]),
    _ = Git(["remote", "add", "origin", "git@github.com:bertuola/OpenDSC.git"]),
    write(Source, "source.txt", <<"committed source">>),
    _ = Git(["add", "--", "source.txt"]),
    _ = Git(["commit", "-m", "fixture source"]),
    Revision = Git(["rev-parse", "HEAD"]),
    Expected = #{
        source_repository => <<"https://github.com/bertuola/OpenDSC.git">>,
        source_revision => Revision
    },
    AuditOutput = filename:join(Root, "audit-source.json"),
    Script = filename:absname("scripts/dependencies.escript"),
    Audit = fun() ->
        Port = open_port({spawn_executable, os:find_executable("escript")}, [
            binary, exit_status, stderr_to_stdout, use_stdio,
            {cd, Source},
            {args, [Script, "audit", "--output", AuditOutput]},
            {env, [{"ERL_FLAGS", "+S 1:1 +A 0"}]}
        ]),
        {2, _} = collect_mode_normalizer(Port, <<>>),
        {ok, Bytes} = file:read_file(AuditOutput),
        Report = json:decode(Bytes),
        ?assertEqual(<<"error">>, maps:get(<<"outcome">>, Report)),
        Report
    end,
    ?assertEqual(Expected, opendsc_release_inventory_subject:project_source(Source)),
    SnapshotPath = filename:join(Root, "project-source.tar"),
    SnapshotAt = fun(Directory, Path) ->
        Port = open_port({spawn_executable, os:find_executable("escript")}, [
            binary, exit_status, stderr_to_stdout, use_stdio,
            {cd, Directory},
            {args, [Script, "source-snapshot", "--output", Path]},
            {env, [{"ERL_FLAGS", "+S 1:1 +A 0"}]}
        ]),
        collect_mode_normalizer(Port, <<>>)
    end,
    Snapshot = fun(Path) -> SnapshotAt(Source, Path) end,
    {0, SnapshotOutput} = Snapshot(SnapshotPath),
    SnapshotReport = json:decode(string:trim(SnapshotOutput)),
    {ok, Archive} = file:read_file(SnapshotPath),
    ?assertEqual(Revision, maps:get(<<"source_revision">>, SnapshotReport)),
    ?assertEqual(
        binary:encode_hex(crypto:hash(sha256, Archive), lowercase),
        maps:get(<<"archive_sha256">>, SnapshotReport)
    ),
    ?assertMatch(
        {ok, [{"source.txt", <<"committed source">>}]},
        erl_tar:extract({binary, Archive}, [memory])
    ),
    {2, _} = Snapshot(SnapshotPath),
    ?assertEqual({ok, Archive}, file:read_file(SnapshotPath)),
    {2, _} = Snapshot(filename:join(Source, "snapshot.tar")),
    Subdirectory = filename:join(Source, "empty-subdirectory"),
    ok = file:make_dir(Subdirectory),
    {2, _} = SnapshotAt(Subdirectory, filename:join(Root, "subdirectory-source.tar")),
    ok = file:del_dir(Subdirectory),
    _ = Git(["update-index", "--assume-unchanged", "source.txt"]),
    write(Source, "source.txt", <<"hidden modified source">>),
    ?assertThrow(
        {dependency_error, 2, _},
        opendsc_release_inventory_subject:project_source(Source)
    ),
    MissingSnapshot = filename:join(Root, "dirty-source.tar"),
    {2, _} = Snapshot(MissingSnapshot),
    ?assertEqual({error, enoent}, file:read_file(MissingSnapshot)),
    _ = Git(["update-index", "--no-assume-unchanged", "source.txt"]),
    write(Source, "source.txt", <<"committed source">>),
    _ = Git(["update-index", "--skip-worktree", "source.txt"]),
    write(Source, "source.txt", <<"hidden modified source">>),
    ?assertThrow(
        {dependency_error, 2, _},
        opendsc_release_inventory_subject:project_source(Source)
    ),
    _ = Git(["update-index", "--no-skip-worktree", "source.txt"]),
    write(Source, "source.txt", <<"committed source">>),
    ?assertEqual(Expected, opendsc_release_inventory_subject:project_source(Source)),
    ?assertEqual(Revision, maps:get(<<"source_revision">>, Audit())),
    CleanReport = #{<<"outcome">> => <<"clean">>, <<"source_revision">> => Revision},
    ?assertEqual(
        {0, CleanReport},
        opendsc_release_inventory_subject:audit_revision_recheck(Expected, 0, CleanReport, Source)
    ),
    write(Source, "source.txt", <<"modified source">>),
    ?assertThrow(
        {dependency_error, 2, _},
        opendsc_release_inventory_subject:project_source(Source)
    ),
    DirtyReport = Audit(),
    ?assertEqual(null, maps:get(<<"source_revision">>, DirtyReport)),
    ?assertNotEqual(nomatch, binary:match(maps:get(<<"error">>, DirtyReport), <<"worktree must be clean">>)),
    {2, ChangedReport} =
        opendsc_release_inventory_subject:audit_revision_recheck(Expected, 0, CleanReport, Source),
    ?assertEqual(<<"error">>, maps:get(<<"outcome">>, ChangedReport)),
    ?assertEqual(null, maps:get(<<"source_revision">>, ChangedReport)),
    VulnerableReport = CleanReport#{
        <<"outcome">> => <<"vulnerable">>, <<"checked_packages">> => [<<"finding">>]
    },
    {2, ChangedVulnerableReport} =
        opendsc_release_inventory_subject:audit_revision_recheck(
            Expected, 1, VulnerableReport, Source
        ),
    ?assertEqual(<<"error">>, maps:get(<<"outcome">>, ChangedVulnerableReport)),
    ?assertEqual([<<"finding">>], maps:get(<<"checked_packages">>, ChangedVulnerableReport)),
    _ = Git(["checkout", "--", "source.txt"]),
    write(Source, "untracked.txt", <<"untracked source">>),
    ?assertThrow(
        {dependency_error, 2, _},
        opendsc_release_inventory_subject:project_source(Source)
    ),
    ?assertEqual(null, maps:get(<<"source_revision">>, Audit())),
    ok = file:delete(filename:join(Source, "untracked.txt")),
    ?assertEqual(Expected, opendsc_release_inventory_subject:project_source(Source)),
    write(Source, "source.txt", <<"new committed source">>),
    _ = Git(["add", "--", "source.txt"]),
    _ = Git(["commit", "-m", "new fixture source"]),
    {2, RevisionChangedReport} =
        opendsc_release_inventory_subject:audit_revision_recheck(Expected, 0, CleanReport, Source),
    ?assertEqual(<<"error">>, maps:get(<<"outcome">>, RevisionChangedReport)),
    ?assertEqual(null, maps:get(<<"source_revision">>, RevisionChangedReport)),
    ?assertNotEqual(
        nomatch,
        binary:match(maps:get(<<"error">>, RevisionChangedReport), <<"changed during audit">>)
    ),
    write(Source, ".gitattributes", <<"source.txt export-ignore\n">>),
    _ = Git(["add", "--", ".gitattributes"]),
    _ = Git(["commit", "-m", "ignore source in archive"]),
    IgnoredSnapshot = filename:join(Root, "ignored-source.tar"),
    {2, _} = Snapshot(IgnoredSnapshot),
    ?assertEqual({error, enoent}, file:read_file(IgnoredSnapshot)),
    write(Source, ".gitattributes", <<"source.txt export-subst\n">>),
    write(Source, "source.txt", <<"$Format:%H$\n">>),
    _ = Git(["add", "--", ".gitattributes", "source.txt"]),
    _ = Git(["commit", "-m", "substitute source in archive"]),
    SubstitutedSnapshot = filename:join(Root, "substituted-source.tar"),
    {2, _} = Snapshot(SubstitutedSnapshot),
    ?assertEqual({error, enoent}, file:read_file(SubstitutedSnapshot)),
    _ = Git(["remote", "set-url", "origin", "https://example.invalid/OpenDSC.git"]),
    ?assertThrow(
        {dependency_error, 2, _},
        opendsc_release_inventory_subject:project_source(Source)
    ).

complete_inventory_contract(_Root) ->
    Graph = complete_inventory_graph(),
    Options = #{
        profile => test,
        release_dir => "/fixture/release",
        otp_source => "/fixture/otp.tar.gz"
    },
    ?assertEqual(
        ok,
        opendsc_release_inventory_subject:require_complete_inventory(Graph, Options)
    ),
    ?assertEqual(
        ok,
        opendsc_release_inventory_subject:require_complete_inventory(
            Graph,
            maps:remove(otp_source, Options)
        )
    ),
    Components = maps:get(components, Graph),
    Native26 = find_component(<<"libc6">>, Components),
    Native24 = Native26#{
        source => {bundled, <<"system:ubuntu:24.04:amd64">>},
        version => <<"2.39-0ubuntu8.4">>,
        purl => opendsc_release_inventory_subject:native_package_purl(
            "libc6", "2.39-0ubuntu8.4", <<"24.04">>
        )
    },
    WithoutNative = [C || C <- Components, C =/= Native26],
    lists:foreach(
        fun(NativeComponents) ->
            ?assertThrow(
                {dependency_error, 1, <<"Unsupported or mixed native-system platforms">>},
                opendsc_release_inventory_subject:require_complete_inventory(
                    Graph#{components => WithoutNative ++ NativeComponents},
                    Options
                )
            )
        end,
        [[Native24], [Native26, Native24]]
    ),
    ?assertThrow(
        {dependency_error, 1, _},
        opendsc_release_inventory_subject:require_complete_inventory(
            Graph#{components => [
                C
             || C <- maps:get(components, Graph),
                maps:get(name, C) =/= <<"release-root-files">>
            ]},
            Options
        )
    ),
    ?assertThrow(
        {dependency_error, 1, _},
        opendsc_release_inventory_subject:require_complete_inventory(
            Graph#{native_profiles => #{}},
            Options
        )
    ),
    ?assertEqual(
        ok,
        opendsc_release_inventory_subject:require_complete_inventory(
            #{},
            #{resolved => fixture}
        )
    ),
    Bom = opendsc_release_inventory_subject:complete_release_bom(
        #{<<"metadata">> => #{<<"component">> => #{<<"name">> => <<"opendsc">>}}},
        Options
    ),
    Properties = maps:get(<<"properties">>, maps:get(<<"metadata">>, Bom)),
    ?assert(lists:member(
        #{
            <<"name">> => <<"opendsc:complete-release">>,
            <<"value">> => <<"true">>
        },
        Properties
    )),
    FixtureBom = opendsc_release_inventory_subject:complete_release_bom(
        #{
            <<"metadata">> => #{
                <<"properties">> => [
                    #{
                        <<"name">> => <<"opendsc:complete-release">>,
                        <<"value">> => <<"false">>
                    }
                ]
            }
        },
        #{resolved => fixture}
    ),
    ?assert(lists:member(
        #{
            <<"name">> => <<"opendsc:complete-release">>,
            <<"value">> => <<"false">>
        },
        maps:get(<<"properties">>, maps:get(<<"metadata">>, FixtureBom))
    )).

complete_inventory_graph() ->
    Components = [
        project_component(<<"opendsc">>),
        project_component(<<"release-root-files">>),
        management_project_component(),
        elixir_project_component(<<"elixir">>),
        elixir_project_component(<<"eex">>),
        elixir_project_component(<<"logger">>),
        #{
            source => {bundled, <<"otp:29.1.2">>},
            name => <<"erts">>,
            version => <<"17.1.1">>,
            source_version => <<"29.1.2">>,
            source_digest => list_to_binary(lists:duplicate(64, $b)),
            integrity => test_integrity(),
            groups => [runtime],
            shipped => true,
            dependencies => [],
            evidence => <<"fixture">>
        },
        #{
            source => {bundled, <<"system:ubuntu:26.04:amd64">>},
            ecosystem => deb,
            name => <<"libc6">>,
            version => <<"2.43-2ubuntu2.7">>,
            purl => opendsc_release_inventory_subject:native_package_purl(
                "libc6",
                "2.43-2ubuntu2.7",
                <<"26.04">>
            ),
            integrity => test_integrity(),
            groups => [runtime],
            shipped => true,
            dependencies => [],
            evidence => <<"fixture">>
        },
        (hex_component(<<"runtime-lib">>, runtime))#{shipped => true},
        hex_component(<<"build-tool">>, build),
        hex_component(<<"documentation-tool">>, documentation),
        hex_component(<<"test-lib">>, test)
    ],
    Runtime = find_component(<<"runtime-lib">>, Components),
    Test = find_component(<<"test-lib">>, Components),
    #{
        profile => test,
        components => Components,
        management_core => #{name => opendsc, path => "../opendsc", manager => rebar3},
        management_application => #{name => opendsc_management, version => "0.1.0"},
        management_elixir_runtime => #{
            version => "1.20.5",
            source_repository => "https://github.com/elixir-lang/elixir.git",
            source_ref => "v1.20.5",
            source_revision => "4a28692668bef879029291b7ff329a84a1f933bb"
        },
        management_runtime => [
            opendsc_release_inventory_subject:identity(Runtime)
        ],
        native => #{<<"pkg:deb/ubuntu/libc6@2.43-2ubuntu2.7">> => #{}},
        native_profiles => #{
            default => [opendsc_release_inventory_subject:identity(Runtime)],
            test => [opendsc_release_inventory_subject:identity(Test)]
        }
    }.

management_project_component() ->
    #{
        source => {bundled, <<"release:management">>},
        name => <<"opendsc_management">>,
        version => <<"0.1.0">>,
        source_repository => <<"https://github.com/bertuola/OpenDSC.git">>,
        source_revision => list_to_binary(lists:duplicate(40, $a)),
        integrity => test_integrity(),
        groups => [runtime],
        shipped => true,
        dependencies => [],
        evidence => <<"fixture">>
    }.

elixir_project_component(Name) ->
    #{
        source => {bundled, <<"toolchain:elixir:1.20.5">>},
        name => Name,
        version => <<"1.20.5">>,
        source_repository => <<"https://github.com/elixir-lang/elixir.git">>,
        source_revision => <<"4a28692668bef879029291b7ff329a84a1f933bb">>,
        integrity => test_integrity(),
        groups => [runtime],
        shipped => true,
        dependencies => [],
        evidence => <<"fixture">>
    }.

project_component(Name) ->
    #{
        source => {bundled, <<"release:opendsc">>},
        name => Name,
        version => <<"0.1.0">>,
        source_repository => <<"https://github.com/bertuola/OpenDSC.git">>,
        source_revision => list_to_binary(lists:duplicate(40, $a)),
        integrity => test_integrity(),
        groups => [runtime],
        shipped => true,
        dependencies => [],
        evidence => <<"fixture">>
    }.

hex_component(Name, Group) ->
    #{
        source => hex,
        name => Name,
        version => <<"1.0.0">>,
        integrity => test_integrity(),
        groups => [Group],
        shipped => false,
        dependencies => [],
        evidence => <<"fixture">>
    }.

test_integrity() ->
    <<"sha256:", (list_to_binary(lists:duplicate(64, $a)))/binary>>.

find_component(Name, Components) ->
    [Component] = [C || C <- Components, maps:get(name, C) =:= Name],
    Component.

release_otp_provenance_contract(Root) ->
    Release = filename:join(Root, "provenance-release"),
    FixtureRepo = filename:join(Root, "provenance-repo"),
    Script = filename:join([FixtureRepo, "scripts", "embed_otp_provenance.escript"]),
    VersionFile = filename:join([Release, "config", "otp-version"]),
    Erts = erlang:system_info(version),
    Runtime = code:root_dir(),
    OsMon = code:lib_dir(os_mon),
    BeamRelative = filename:join(["erts-" ++ Erts, "bin", "beam.smp"]),
    HelperRelative = filename:join(["lib", filename:basename(OsMon), "priv", "bin", "memsup"]),
    {ok, ScriptBytes} = file:read_file("scripts/embed_otp_provenance.escript"),
    {ok, Pin} = file:read_file(".tool-versions"),
    {ok, Beam} = file:read_file(filename:join(Runtime, BeamRelative)),
    {ok, Helper} = file:read_file(filename:join([OsMon, "priv", "bin", "memsup"])),
    write(FixtureRepo, "scripts/embed_otp_provenance.escript", ScriptBytes),
    write(FixtureRepo, ".tool-versions", Pin),
    write(Release, "releases/start_erl.data", list_to_binary(Erts ++ " 0.1.0")),
    write(Release, BeamRelative, Beam),
    write(Release, HelperRelative, Helper),
    ok = filelib:ensure_dir(VersionFile),
    Run = fun() ->
        Port = open_port(
            {spawn_executable, os:find_executable("escript")},
            [binary, exit_status, use_stdio, stderr_to_stdout, {args, [Script, Release]}]
        ),
        collect_mode_normalizer(Port, <<>>)
    end,
    RunCompatibility = fun() ->
        Port = open_port(
            {spawn_executable, os:find_executable("escript")},
            [
                binary,
                exit_status,
                use_stdio,
                stderr_to_stdout,
                {args, [Script, Release]},
                {env, [{"OPENDSC_OTP_MODE", "compatibility"}]}
            ]
        ),
        collect_mode_normalizer(Port, <<>>)
    end,
    ?assertMatch({0, _}, Run()),
    ?assertEqual({ok, <<"29.1.2\n">>}, file:read_file(VersionFile)),
    write(FixtureRepo, ".tool-versions", <<"erlang 29.1.3\nrebar 3.28.0\n">>),
    ?assertMatch({1, _}, Run()),
    ?assertMatch({1, _}, RunCompatibility()),
    write(FixtureRepo, ".tool-versions", <<>>),
    ?assertMatch({1, _}, Run()),
    write(FixtureRepo, ".tool-versions", Pin),
    write(Release, HelperRelative, <<"wrong helper">>),
    ?assertMatch({1, _}, Run()),
    write(Release, HelperRelative, Helper),
    write(Release, BeamRelative, <<"wrong runtime">>),
    ?assertMatch({1, _}, Run()),
    write(Release, BeamRelative, Beam),
    write(Release, "releases/start_erl.data", <<"0 0.1.0">>),
    ?assertMatch({1, _}, Run()).

release_inventory() ->
    release_subject(fun(Root) ->
        contracts(Root),
        actual_otp_lock_contract()
    end).

actual_otp_lock_contract() ->
    {ok, [Lock]} = file:consult("config/tooling.lock"),
    Otp = maps:get(otp_release, Lock),
    ?assertEqual(ok, opendsc_release_inventory_subject:release_lock(Otp)),
    lists:foreach(
        fun(Key) -> ?assertNot(maps:is_key(Key, Otp)) end,
        [build_runtime, launcher, nss, native_system, native_requirements, root_manifest, erts_files]
    ),
    ?assertEqual("https://github.com/erlang/otp.git", maps:get(source_repository, Otp)),
    ?assertEqual("OTP-29.1.2", maps:get(source_ref, Otp)),
    ?assertEqual(
        "d199a49a01a2079afb6f2c5c9ae047cd4555e68d",
        maps:get(source_revision, Otp)
    ).

release_subject(Contract) ->
    Root = filename:absname(
        filename:join([
            "/tmp",
            "release-inventory-tests",
            os:getpid() ++ "-" ++ integer_to_list(erlang:unique_integer([positive]))
        ])
    ),
    Source = filename:join(Root, "opendsc_release_inventory_subject.erl"),
    ok = filelib:ensure_dir(Source),
    try
        {ok, Script} = file:read_file("scripts/dependencies.escript"),
        [_Header, Body] = binary:split(Script, <<"\n">>),
        Subject = binary:replace(Body, <<"-mode(compile).">>, <<
            "-module(opendsc_release_inventory_subject).\n"
            "-export([release_lock/1, options/1, bom/2, validate_graph/2, "
            "release_inventory/7, management_release_components/3, "
            "release_configuration/2, release_configuration_applications/3, "
            "management_lock_inventory/1, runtime_packages/1, package/3, "
            "join_release/2, release_root/5, project_source/1, audit_revision_recheck/4, "
            "release_files/2, release_configuration_inputs/3, "
            "require_complete_inventory/2, complete_release_bom/2, identity/1, "
            "native_package_purl/3, native_package_metadata/2, native_package_observation/1, "
            "verify_native_package/1, "
            "native_observed_closure/2, verify_native_library/2, native_elf_roots/1, "
            "native_system_platform/2, native_system_architecture/0, "
            "native_system_observation/2, "
            "elf_requirements/1, elf_requirements/2, release_native_requirements/3, "
            "release_native_observation/3, capture_tool/2, "
            "native_library_closure/2, native_system_inventory/2, reconcile_profile/2, "
            "build_otp_inventory/4, build_otp_observation/4, "
            "native_runpath_resolution/2, native_nss_backends/1, native_launcher_commands/1, "
            "native_openssl_provider/1, native_launcher_path/1, native_nss_manifest/1, "
            "release_reconciled_manifests/3, build_otp_reconciled_manifests/5, "
            "comparison_observation_matches/2, verify_release_erts/4, "
            "verify_release_otp_applications/3])."
        >>),
        ok = file:write_file(Source, Subject),
        case compile:file(Source, [binary, return_errors, nowarn_unused_function]) of
            {ok, Module, Beam} ->
                {module, Module} = code:load_binary(Module, Source, Beam),
                try
                    Contract(Root)
                after
                    code:delete(Module),
                    code:purge(Module)
                end;
            Error ->
                error({release_inventory_subject_compile, Error})
        end
    after
        remove_owned(Root)
    end.

native_system_architecture_contract(Root) ->
    Dir = filename:join(Root, "architecture-tools"),
    Dpkg = filename:join(Dir, "dpkg"),
    Uname = filename:join(Dir, "uname"),
    write(Dir, "dpkg", <<"#!/bin/sh\nprintf 'amd64\\n'\n">>),
    write(Dir, "uname", <<"#!/bin/sh\nprintf 'x86_64\\n'\n">>),
    ok = file:change_mode(Dpkg, 8#755),
    ok = file:change_mode(Uname, 8#755),
    Previous = os:getenv("PATH"),
    try
        true = os:putenv("PATH", Dir),
        ?assertEqual(ok, opendsc_release_inventory_subject:native_system_architecture()),
        write(Dir, "dpkg", <<"#!/bin/sh\nprintf 'arm64\\n'\n">>),
        ?assertThrow(
            {dependency_error, 2, _},
            opendsc_release_inventory_subject:native_system_architecture()
        ),
        case file:read_file("/etc/os-release") of
            {ok, OsRelease} ->
                case supported_ubuntu_26_amd64(OsRelease) of
                    true ->
                        System = #{
                            distribution => "ubuntu", release => "26.04", architecture => "amd64",
                            packages => [], libraries => []
                        },
                        ?assertThrow(
                            {dependency_error, 2, <<"Invalid native system host architecture">>},
                            opendsc_release_inventory_subject:native_system_inventory(System, #{})
                        );
                    false -> ok
                end;
            _ -> ok
        end,
        write(Dir, "dpkg", <<"#!/bin/sh\nprintf 'amd64\\n'\n">>),
        write(Dir, "uname", <<"#!/bin/sh\nprintf 'aarch64\\n'\n">>),
        ?assertThrow(
            {dependency_error, 2, _},
            opendsc_release_inventory_subject:native_system_architecture()
        ),
        write(Dir, "uname", <<"#!/bin/sh\nexit 1\n">>),
        ?assertThrow(
            {dependency_error, 2, _},
            opendsc_release_inventory_subject:native_system_architecture()
        )
    after
        case Previous of
            false -> os:unsetenv("PATH");
            _ -> os:putenv("PATH", Previous)
        end
    end.

native_system_platform_contract(_Root) ->
    Subject = opendsc_release_inventory_subject,
    Platform = #{distribution => "ubuntu", release => "26.04", architecture => "amd64"},
    ?assertEqual(ok, Subject:native_system_platform(Platform, <<
        "ID=ubuntu\nVERSION_ID=26.04\n"
    >>)),
    ?assertEqual(ok, Subject:native_system_platform(Platform, <<
        "ID=ubuntu\nVERSION_ID=\"26.04\"\n"
    >>)),
    UnsupportedPlatforms = [
        {Platform#{release => "24.04"}, <<"ID=ubuntu\nVERSION_ID=24.04\n">>},
        {Platform#{distribution => "debian"}, <<"ID=debian\nVERSION_ID=26.04\n">>},
        {Platform#{architecture => "arm64"}, <<"ID=ubuntu\nVERSION_ID=26.04\n">>},
        {Platform, <<"ID=ubuntu\nID=debian\nVERSION_ID=26.04\n">>},
        {Platform, <<"ID=ubuntu\nVERSION_ID=26.04\nVERSION_ID=24.04\n">>},
        {Platform, <<"ID=ubuntu\n">>}
    ],
    lists:foreach(
        fun({CandidatePlatform, OsRelease}) ->
            ?assertThrow(
                {dependency_error, 2, _},
                Subject:native_system_platform(CandidatePlatform, OsRelease)
            )
        end,
        UnsupportedPlatforms
    ).

native_system_observation_contract(_Root) ->
    Subject = opendsc_release_inventory_subject,
    {ok, [Lock]} = file:consult("config/tooling.lock"),
    Otp = maps:get(otp_release, Lock),
    Roots = lists:usort(
        maps:get(otp_applications, maps:get(rebar, Lock)) ++
            [Name || {Name, _} <- maps:get(applications, Otp)]
    ),
    Build = Subject:build_otp_observation(
        code:root_dir(), maps:get(version, Otp), maps:get(erts, Otp), Roots
    ),
    BuildManifest = maps:get(<<"elf">>, maps:get(<<"erts">>, Build)) ++ lists:append([
        maps:get(<<"elf">>, App) || App <- maps:get(<<"applications">>, Build)
    ]),
    System = Subject:native_system_observation(BuildManifest, BuildManifest),
    ?assertEqual("ubuntu", maps:get(distribution, System)),
    ?assertEqual("26.04", maps:get(release, System)),
    ?assertEqual("amd64", maps:get(architecture, System)),
    ?assertNotEqual([], maps:get(packages, System)),
    ?assertNotEqual([], maps:get(libraries, System)),
    ?assert(lists:all(
        fun(Package) ->
            maps:get(name, Package) =/= "" andalso
                maps:get(version, Package) =/= "" andalso
                maps:get(source_package, Package) =/= "" andalso
                maps:get(source_version, Package) =/= ""
        end,
        maps:get(packages, System)
    )),
    ?assert(maps:get(openssl_provider, System) =/= #{}),
    ?assert(maps:get(launcher_commands, System) =/= []).

build_otp_observation_contract(Root) ->
    Subject = opendsc_release_inventory_subject,
    Otp = filename:join(Root, "otp"),
    write(Otp, "releases/29/OTP_VERSION", <<"29.1.2\n">>),
    write(Otp, "erts-17.1.1/bin/beam.smp", elf_fixture()),
    write(Otp, "lib/erts-17.1.1/ebin/erts.app", <<
        "{application,erts,[{vsn,\"17.1.1\"},{applications,[]}]}.\n"
    >>),
    write(Otp, "lib/kernel-1.0/ebin/kernel.app", <<
        "{application,kernel,[{vsn,\"1.0\"},{applications,[stdlib]}]}.\n"
    >>),
    write(Otp, "lib/stdlib-1.0/ebin/stdlib.app", <<
        "{application,stdlib,[{vsn,\"1.0\"},{applications,[]}]}.\n"
    >>),
    Observation = Subject:build_otp_observation(Otp, "29.1.2", "17.1.1", [kernel]),
    ?assertEqual(<<"29.1.2">>, maps:get(<<"otp_version">>, Observation)),
    ?assertEqual(<<"current-runtime-only">>, maps:get(<<"attribution">>, Observation)),
    Apps = maps:get(<<"applications">>, Observation),
    ?assertEqual([<<"kernel">>, <<"stdlib">>], [maps:get(<<"name">>, A) || A <- Apps]),
    [Kernel] = [A || A <- Apps, maps:get(<<"name">>, A) =:= <<"kernel">>],
    ?assertEqual([<<"stdlib">>], maps:get(<<"dependencies">>, Kernel)),
    [Elf] = maps:get(<<"elf">>, maps:get(<<"erts">>, Observation)),
    ?assertEqual(<<"erts-17.1.1/bin/beam.smp">>, maps:get(<<"path">>, Elf)),
    OtpLock = #{
        version => "29.1.2",
        erts => "17.1.1",
        source_root => "otp_src_29.1.2",
        source_repository => "https://github.com/erlang/otp.git",
        source_ref => "OTP-29.1.2",
        source_revision => lists:duplicate(40, $a),
        source_sha256 => lists:duplicate(64, $b),
        applications => [{kernel, "1.0"}, {stdlib, "1.0"}]
    },
    Inventory = Subject:build_otp_inventory(OtpLock, [kernel], Otp, undefined),
    ?assertEqual([<<"erts">>, <<"kernel">>, <<"stdlib">>], lists:sort([
        maps:get(name, Component) || Component <- Inventory
    ])),
    ?assert(lists:all(
        fun(Component) ->
            maps:get(artifact_file_count, Component) =/= undefined andalso
                maps:get(native_requirements_manifest, Component) =/= undefined
        end,
        Inventory
    )),
    ?assertThrow(
        {dependency_error, 1, _},
        Subject:build_otp_observation(Otp, "29.1.3", "17.1.1", [kernel])
    ),
    ?assertThrow(
        {dependency_error, 2, _},
        Subject:build_otp_observation(Otp, "29.1.2", "17.1.1", [])
    ),
    write(Otp, "lib/kernel-2.0/ebin/kernel.app", <<
        "{application,kernel,[{vsn,\"2.0\"},{applications,[]}]}.\n"
    >>),
    ?assertThrow(
        {dependency_error, 1, _},
        Subject:build_otp_observation(Otp, "29.1.2", "17.1.1", [kernel])
    ).

native_observation_cli_contract(Root) ->
    Release = filename:join(Root, "release"),
    Output = filename:join(Root, "observation.json"),
    write(Release, "lib/fixture/priv/library.so", elf_fixture()),
    Native = opendsc_release_inventory_subject:release_native_requirements(
        Release, undefined, []
    ),
    ?assertEqual(<<"observed-elf-dynamic-declarations">>, maps:get(native_requirements_scope, Native)),
    [NativeEntry] = json:decode(maps:get(native_requirements_manifest, Native)),
    ?assertEqual(
        <<"lib/fixture/priv/library.so">>,
        maps:get(<<"path">>, NativeEntry)
    ),
    ok = file:write_file(Output, <<"previous">>),
    Run = fun(ReleaseDir, OutputPath, Extra) ->
        Port = open_port({spawn_executable, os:find_executable("escript")}, [
            binary, exit_status, stderr_to_stdout, use_stdio,
            {args, [
                "scripts/dependencies.escript", "native-observation",
                "--release-dir", ReleaseDir, "--output", OutputPath
            ] ++ Extra}
        ]),
        collect_mode_normalizer(Port, <<>>, 90000)
    end,
    {MissingStatus, _} = Run(filename:join(Root, "missing"), Output, []),
    ?assertNotEqual(0, MissingStatus),
    ?assertEqual({ok, <<"previous">>}, file:read_file(Output)),
    case {os:type(), file:read_file("/etc/os-release")} of
        {{unix, linux}, {ok, OsRelease}} ->
            case supported_ubuntu_26_amd64(OsRelease) of
                false -> ok;
                true ->
                    {0, _} = Run(Release, Output, []),
                    {ok, ReportBytes} = file:read_file(Output),
                    Report = json:decode(ReportBytes),
                    ?assertEqual(<<"native-release-observation">>, maps:get(<<"scope">>, Report)),
                    ?assertEqual(false, maps:get(<<"complete_inventory">>, Report)),
                    ?assertEqual(false, maps:get(<<"audit_performed">>, Report)),
                    ?assertEqual(null, maps:get(<<"source_revision">>, Report)),
                    ?assertNotEqual([], maps:get(<<"libraries">>, Report)),
                    ?assertNotEqual([], maps:get(<<"packages">>, Report)),
                    ?assertEqual(<<"ubuntu:26.04:amd64">>, maps:get(<<"platform">>, Report)),
                    write(Release, "lib/fixture/priv/library.so", <<"not an ELF">>),
                    {InvalidStatus, _} = Run(Release, Output, []),
                    ?assertNotEqual(0, InvalidStatus),
                    ?assertEqual({ok, ReportBytes}, file:read_file(Output)),
                    write(Release, "lib/fixture/priv/library.so", elf_fixture()),
                    NestedOutput = filename:join(Release, "nested.json"),
                    {NestedStatus, _} = Run(Release, NestedOutput, []),
                    ?assertNotEqual(0, NestedStatus),
                    ?assertEqual({error, enoent}, file:read_file(NestedOutput)),
                    {InvalidBuildStatus, _} = Run(Release, Output, ["--build-otp", "other"]),
                    ?assertNotEqual(0, InvalidBuildStatus),
                    ?assertEqual({ok, ReportBytes}, file:read_file(Output)),
                    {MissingBuildStatus, _} = Run(Release, Output, ["--compare-release", Release]),
                    ?assertNotEqual(0, MissingBuildStatus),
                    ?assertEqual({ok, ReportBytes}, file:read_file(Output)),
                    {SameReleaseStatus, _} = Run(Release, Output, [
                        "--build-otp", "current", "--compare-release", Release,
                        "--compare-build-otp", code:root_dir()
                    ]),
                    ?assertNotEqual(0, SameReleaseStatus),
                    ?assertEqual({ok, ReportBytes}, file:read_file(Output)),
                    {0, _} = Run(Release, Output, ["--build-otp", "current"]),
                    {ok, BuildReportBytes} = file:read_file(Output),
                    BuildReport = json:decode(BuildReportBytes),
                    BuildOtp = maps:get(<<"build_otp">>, BuildReport),
                    ?assertEqual(<<"current-runtime-only">>, maps:get(<<"attribution">>, BuildOtp)),
                    ?assertNotEqual([], maps:get(<<"applications">>, BuildOtp)),
                    NativeSystem = maps:get(<<"native_system_inputs">>, BuildReport),
                    ?assertEqual(<<"ubuntu">>, maps:get(<<"distribution">>, NativeSystem)),
                    ?assertEqual(<<"26.04">>, maps:get(<<"release">>, NativeSystem)),
                    ?assertEqual(<<"amd64">>, maps:get(<<"architecture">>, NativeSystem)),
                    ?assertNotEqual([], maps:get(<<"packages">>, NativeSystem)),
                    ?assertNotEqual([], maps:get(<<"libraries">>, NativeSystem)),
                    ?assertEqual(17, length(maps:get(<<"launcher_commands">>, NativeSystem))),
                    ?assertNotEqual(<<>>, maps:get(<<"package">>, maps:get(<<"openssl_provider">>, NativeSystem))),
                    ?assertEqual(64, byte_size(maps:get(<<"configuration_sha256">>, maps:get(<<"nss">>, NativeSystem)))),
                    {ok, NssBytes} = file:read_file("/etc/nsswitch.conf"),
                    Backends = opendsc_release_inventory_subject:native_nss_backends(NssBytes),
                    ?assertEqual(
                        maps:get(built_in, Backends),
                        maps:get(<<"built_in_backends">>, maps:get(<<"nss">>, NativeSystem))
                    ),
                    ?assertEqual(
                        maps:get(external, Backends),
                        maps:get(<<"external_backends">>, maps:get(<<"nss">>, NativeSystem))
                    ),
                    ?assertEqual(false, maps:get(<<"complete_inventory">>, BuildReport)),
                    ?assertEqual(null, maps:get(<<"source_revision">>, BuildReport)),
                    OriginalModules = os:getenv("OPENSSL_MODULES"),
                    try
                        true = os:putenv("OPENSSL_MODULES", "/unreviewed/provider"),
                        {ProviderStatus, _} = Run(Release, Output, ["--build-otp", "current"]),
                        ?assertNotEqual(0, ProviderStatus),
                        ?assertEqual({ok, BuildReportBytes}, file:read_file(Output))
                    after
                        case OriginalModules of
                            false -> os:unsetenv("OPENSSL_MODULES");
                            Value -> os:putenv("OPENSSL_MODULES", Value)
                        end
                    end,
                    OtpOutput = filename:join(
                        code:root_dir(),
                        "native-observation-test-" ++ integer_to_list(erlang:unique_integer([positive]))
                    ),
                    ?assertEqual({error, enoent}, file:read_file_info(OtpOutput)),
                    {OtpOutputStatus, _} = Run(Release, OtpOutput, ["--build-otp", "current"]),
                    ?assertNotEqual(0, OtpOutputStatus),
                    ?assertEqual({error, enoent}, file:read_file_info(OtpOutput))
            end;
        _ -> ok
    end.

actual_release_native_observation_contract(Release) ->
    Subject = opendsc_release_inventory_subject,
    {ok, OsRelease} = file:read_file("/etc/os-release"),
    ?assertEqual(
        ok,
        Subject:native_system_platform(
            #{distribution => "ubuntu", release => "26.04", architecture => "amd64"},
            OsRelease
        )
    ),
    Snapshot = Subject:release_files(Release, false),
    Manifest = Subject:release_native_observation(Release, Snapshot, observe),
    ?assertNotEqual([], Manifest),
    {ok, [Lock]} = file:consult("config/tooling.lock"),
    Otp = maps:get(otp_release, Lock),
    Rebar = maps:get(rebar, Lock),
    OtpRoots = lists:usort(
        maps:get(otp_applications, Rebar) ++ [N || {N, _} <- maps:get(applications, Otp)]
    ),
    Build = Subject:build_otp_observation(
        code:root_dir(), maps:get(version, Otp), maps:get(erts, Otp), OtpRoots
    ),
    BuildElf = maps:get(<<"elf">>, maps:get(<<"erts">>, Build)) ++ lists:append([
        maps:get(<<"elf">>, App) || App <- maps:get(<<"applications">>, Build)
    ]),
    ?assertNotEqual([], BuildElf),
    AllElf = Manifest ++ BuildElf,
    Roots = lists:usort(lists:append([Subject:native_elf_roots(E) || E <- AllElf])),
    ?assertNotEqual([], Roots),
    {0, Cache} = Subject:capture_tool(os:find_executable("ldconfig"), ["-p"]),
    Libraries = Subject:native_observed_closure(Roots, Cache),
    lists:foreach(fun(E) -> Subject:native_runpath_resolution(E, Libraries) end, AllElf),
    Packages = lists:usort([
        Subject:native_package_observation(maps:get(package, Library))
     || Library <- Libraries
    ]),
    lists:foreach(fun Subject:verify_native_package/1, Packages),
    ?assertEqual(Snapshot, Subject:release_files(Release, false)),
    ?assertEqual(Manifest, Subject:release_native_observation(Release, Snapshot, observe)),
    ?assertEqual(Libraries, Subject:native_observed_closure(Roots, Cache)).

actual_native_system_reconciliation_contract(Release) ->
    Subject = opendsc_release_inventory_subject,
    Files = Subject:release_files(Release, false),
    RuntimeManifest = Subject:release_native_observation(Release, Files, observe),
    {ok, [Lock]} = file:consult("config/tooling.lock"),
    Otp = maps:get(otp_release, Lock),
    ?assertEqual(
        ok,
        Subject:verify_release_otp_applications(Release, code:root_dir(), maps:get(applications, Otp))
    ),
    Roots = lists:usort(
        maps:get(otp_applications, maps:get(rebar, Lock)) ++
            [N || {N, _} <- maps:get(applications, Otp)]
    ),
    Build = Subject:build_otp_observation(
        code:root_dir(), maps:get(version, Otp), maps:get(erts, Otp), Roots
    ),
    BuildManifest = maps:get(<<"elf">>, maps:get(<<"erts">>, Build)) ++ lists:append([
        maps:get(<<"elf">>, App) || App <- maps:get(<<"applications">>, Build)
    ]),
    Provider = native_provider_fixture(),
    Commands = native_launcher_fixture(),
    {ok, NssBytes} = file:read_file("/etc/nsswitch.conf"),
    Nss = #{
        configuration_sha256 => binary_to_list(
            binary:encode_hex(crypto:hash(sha256, NssBytes), lowercase)
        )
    },
    Extra = Subject:native_nss_manifest(Nss) ++ [
        #{
            <<"path">> => list_to_binary(maps:get(path, C)),
            <<"interpreter">> => <<>>,
            <<"needed">> => [list_to_binary(N) || N <- maps:get(needed, C)]
        }
     || C <- [Provider | Commands]
    ],
    NativeRoots = lists:usort(lists:append([
        Subject:native_elf_roots(E) || E <- RuntimeManifest ++ BuildManifest ++ Extra
    ])),
    {0, Cache} = Subject:capture_tool(os:find_executable("ldconfig"), ["-p"]),
    Libraries = Subject:native_observed_closure(NativeRoots, Cache),
    PackageNames = lists:usort([
        maps:get(package, Entry) || Entry <- Libraries ++ [Provider | Commands]
    ]),
    Packages = [Subject:native_package_observation(Name) || Name <- PackageNames],
    System = #{
        distribution => "ubuntu", release => "26.04", architecture => "amd64",
        libraries => Libraries, packages => Packages, openssl_provider => Provider,
        nss => Nss, launcher_commands => Commands
    },
    Inputs = #{
        native_requirements_manifest => iolist_to_binary(json:encode(RuntimeManifest)),
        build_components => [
            #{native_requirements_manifest => iolist_to_binary(json:encode(BuildManifest))}
        ]
    },
    Components = Subject:native_system_inventory(System, Inputs),
    ?assertEqual(
        [list_to_binary(N) || N <- PackageNames],
        lists:sort([maps:get(name, C) || C <- Components])
    ),
    ?assert(lists:any(fun(C) -> maps:is_key(native_loading_manifest, C) end, Components)),
    ?assert(lists:any(fun(C) -> maps:is_key(system_command_manifest, C) end, Components)),
    ?assert(lists:any(fun(C) -> maps:is_key(native_nss_manifest, C) end, Components)),
    ?assertEqual(Files, Subject:release_files(Release, false)).

native_launcher_path_contract(_Root) ->
    Subject = opendsc_release_inventory_subject,
    ?assert(Subject:native_launcher_path("/usr/bin/dash")),
    ?assert(Subject:native_launcher_path("/usr/lib/cargo/bin/coreutils/readlink")),
    lists:foreach(
        fun(Path) -> ?assertNot(Subject:native_launcher_path(Path)) end,
        [
            "/tmp/sh", "/usr/bin/..", "/usr/bin/.", "/usr/bin/../tmp/sh", "/usr/bin/nested/sh",
            "/usr/lib/cargo/bin/coreutils/../readlink", "/usr/lib/cargo/bin/other/readlink"
        ]
    ).

release_reconciled_manifests_contract(Root) ->
    Subject = opendsc_release_inventory_subject,
    First = filename:join(Root, "first-release"),
    Second = filename:join(Root, "second-release"),
    lists:foreach(
        fun(Release) ->
            write(Release, "bin/opendsc", <<"launcher">>),
            write(Release, "config/diameter.json", <<"config">>),
            write(Release, "releases/0.1.0/opendsc.rel", <<"release">>),
            write(Release, "lib/app-1/ebin/app.beam", <<"beam">>),
            write(Release, "erts-17.1.1/bin/erl", <<"erl">>),
            write(Release, "erts-17.1.1/bin/beam.smp", <<"runtime">>)
        end,
        [First, Second]
    ),
    Result = Subject:release_reconciled_manifests(First, Second, "17.1.1"),
    ?assertEqual(<<"artifact-comparison-only">>, maps:get(<<"scope">>, Result)),
    ?assertEqual(false, maps:get(<<"independent_provenance">>, Result)),
    ?assertEqual(
        [<<"beam.smp">>, <<"erl">>],
        maps:get(<<"erts_files">>, Result)
    ),
    RootManifest = maps:get(<<"root_manifest">>, Result),
    ?assertEqual(
        [<<"bin/opendsc">>, <<"config/diameter.json">>, <<"releases/0.1.0/opendsc.rel">>],
        maps:get(<<"files">>, RootManifest)
    ),
    ?assertEqual(64, byte_size(maps:get(<<"sha256">>, RootManifest))),
    Otp = filename:join(Root, "installed-otp"),
    write(Otp, "erts-17.1.1/bin/erl", <<"erl">>),
    write(Otp, "erts-17.1.1/bin/beam.smp", <<"runtime">>),
    ErtsManifest = Subject:release_files(filename:join(First, "erts-17.1.1"), false),
    ?assertEqual(
        ok,
        Subject:verify_release_erts(ErtsManifest, Otp, "17.1.1", ["beam.smp", "erl"])
    ),
    write(Otp, "erts-17.1.1/bin/erl", <<"different installed runtime">>),
    ?assertThrow(
        {dependency_error, 1, _},
        Subject:verify_release_erts(ErtsManifest, Otp, "17.1.1", ["beam.smp", "erl"])
    ),
    write(Otp, "erts-17.1.1/bin/erl", <<"erl">>),
    ?assertThrow(
        {dependency_error, 1, _},
        Subject:verify_release_erts(ErtsManifest, Otp, "17.1.1", ["beam.smp"])
    ),
    AppRelease = filename:join(Root, "application-release"),
    Applications = [{kernel, "1.0"}, {asn1, "1.0"}],
    lists:foreach(
        fun({Name, Version}) ->
            Dir = atom_to_list(Name) ++ "-" ++ Version,
            write(AppRelease, filename:join(["lib", Dir, "ebin", atom_to_list(Name) ++ ".app"]), <<"app">>),
            write(Otp, filename:join(["lib", Dir, "ebin", atom_to_list(Name) ++ ".app"]), <<"app">>)
        end,
        Applications
    ),
    write(AppRelease, "lib/asn1-1.0/c_src/codec.c", <<"source">>),
    write(Otp, "lib/asn1-1.0/c_src/codec.c", <<"source">>),
    ?assertEqual(ok, Subject:verify_release_otp_applications(AppRelease, Otp, Applications)),
    write(Otp, "lib/asn1-1.0/c_src/codec.c", <<"different">>),
    ?assertThrow(
        {dependency_error, 1, _},
        Subject:verify_release_otp_applications(AppRelease, Otp, Applications)
    ),
    write(Otp, "lib/asn1-1.0/c_src/codec.c", <<"source">>),
    ok = file:delete(filename:join(AppRelease, "lib/kernel-1.0/ebin/kernel.app")),
    ?assertThrow(
        {dependency_error, 1, _},
        Subject:verify_release_otp_applications(AppRelease, Otp, Applications)
    ),
    Pin = #{
        files => [binary_to_list(P) || P <- maps:get(<<"files">>, RootManifest)],
        sha256 => binary_to_list(maps:get(<<"sha256">>, RootManifest))
    },
    Runtime = #{
        source => {bundled, <<"otp:29.1.2">>}, name => <<"erts">>, version => <<"17.1.1">>
    },
    Project = #{
        source_repository => <<"https://github.com/example/project.git">>,
        source_revision => <<"0123456789abcdef0123456789abcdef01234567">>
    },
    lists:foreach(
        fun(Release) ->
            Component = Subject:release_root(Release, "0.1.0", Pin, [Runtime], Project),
            ?assertEqual(
                <<"sha256:", (maps:get(<<"sha256">>, RootManifest))/binary>>,
                maps:get(integrity, Component)
            )
        end,
        [First, Second]
    ),
    ?assertThrow({dependency_error, 2, _}, Subject:release_reconciled_manifests(First, First, "17.1.1")),
    lists:foreach(
        fun({Path, Good}) ->
            write(Second, Path, <<"mismatch">>),
            ?assertThrow(
                {dependency_error, 1, _},
                Subject:release_reconciled_manifests(First, Second, "17.1.1")
            ),
            write(Second, Path, Good)
        end,
        [
            {"bin/opendsc", <<"launcher">>},
            {"erts-17.1.1/bin/erl", <<"erl">>},
            {"lib/app-1/ebin/app.beam", <<"beam">>}
        ]
    ),
    ok = file:delete(filename:join(Second, "erts-17.1.1/bin/erl")),
    ?assertThrow({dependency_error, 1, _}, Subject:release_reconciled_manifests(First, Second, "17.1.1")),
    write(Second, "erts-17.1.1/bin/erl", <<"erl">>),
    write(Second, "config/extra.json", <<"extra">>),
    ?assertThrow({dependency_error, 1, _}, Subject:release_reconciled_manifests(First, Second, "17.1.1")),
    ok = file:delete(filename:join(Second, "config/extra.json")),
    {ok, #file_info{mode = Mode}} = file:read_file_info(filename:join(Second, "bin/opendsc")),
    ok = file:change_mode(filename:join(Second, "bin/opendsc"), Mode bxor 8#100),
    ?assertThrow({dependency_error, 1, _}, Subject:release_reconciled_manifests(First, Second, "17.1.1")),
    ok = file:change_mode(filename:join(Second, "bin/opendsc"), Mode),
    Alias = filename:join(Root, "first-alias"),
    ok = file:make_symlink(First, Alias),
    try
        ?assertThrow(
            {dependency_error, 2, _}, Subject:release_reconciled_manifests(First, Alias, "17.1.1")
        )
    after
        ok = file:delete(Alias)
    end,
    ?assertEqual(Result, Subject:release_reconciled_manifests(First, Second, "17.1.1")).

build_otp_reconciled_manifests_contract(Root) ->
    Subject = opendsc_release_inventory_subject,
    First = filename:join(Root, "first-otp"),
    Second = filename:join(Root, "second-otp"),
    lists:foreach(
        fun(Otp) ->
            write(Otp, "releases/29/OTP_VERSION", <<"29.1.2\n">>),
            write(Otp, "erts-17.1.1/bin/beam.smp", elf_fixture()),
            write(Otp, "lib/erts-17.1.1/ebin/erts.app", <<
                "{application,erts,[{vsn,\"17.1.1\"},{applications,[]}]}.\n"
            >>),
            write(Otp, "lib/kernel-1.0/ebin/kernel.app", <<
                "{application,kernel,[{vsn,\"1.0\"},{applications,[stdlib]}]}.\n"
            >>),
            write(Otp, "lib/stdlib-1.0/ebin/stdlib.app", <<
                "{application,stdlib,[{vsn,\"1.0\"},{applications,[]}]}.\n"
            >>)
        end,
        [First, Second]
    ),
    Run = fun(A, B) ->
        Subject:build_otp_reconciled_manifests(A, B, "29.1.2", "17.1.1", [kernel])
    end,
    Result = Run(First, Second),
    Observation = Subject:build_otp_observation(First, "29.1.2", "17.1.1", [kernel]),
    ?assert(Subject:comparison_observation_matches(#{<<"build_otp">> => Observation}, Result)),
    ?assertNot(Subject:comparison_observation_matches(
        #{<<"build_otp">> => Observation},
        Result#{<<"erts_sha256">> => binary:copy(<<"0">>, 64)}
    )),
    ?assertNot(Subject:comparison_observation_matches(
        #{<<"build_otp">> => Observation},
        Result#{<<"runpaths">> => [#{<<"path">> => <<"different">>, <<"value">> => <<"/tmp">>}]}
    )),
    ?assertEqual(<<"artifact-comparison-only">>, maps:get(<<"scope">>, Result)),
    ?assertEqual(false, maps:get(<<"independent_provenance">>, Result)),
    ?assertEqual(
        [<<"kernel">>, <<"stdlib">>],
        [maps:get(<<"name">>, A) || A <- maps:get(<<"applications">>, Result)]
    ),
    ?assertEqual(64, byte_size(maps:get(<<"erts_sha256">>, Result))),
    ?assertThrow({dependency_error, 2, _}, Run(First, First)),
    write(Second, "lib/kernel-1.0/ebin/kernel.app", <<
        "{application,kernel,[{vsn,\"1.0\"},{applications,[]}]}.\n"
    >>),
    ?assertThrow({dependency_error, 1, _}, Run(First, Second)),
    write(Second, "lib/kernel-1.0/ebin/kernel.app", <<
        "{application,kernel,[{vsn,\"1.0\"},{applications,[stdlib]}]}.\n"
    >>),
    write(Second, "erts-17.1.1/bin/beam.smp", <<"different">>),
    ?assertThrow({dependency_error, 1, _}, Run(First, Second)),
    write(Second, "erts-17.1.1/bin/beam.smp", elf_fixture()),
    ?assertEqual(Result, Run(First, Second)).

ubuntu_26_provider_and_launcher_contract(_Root) ->
    case {os:type(), file:read_file("/etc/os-release")} of
        {{unix, linux}, {ok, OsRelease}} ->
            case supported_ubuntu_26_amd64(OsRelease) of
                false ->
                    ok;
                true ->
                    Subject = opendsc_release_inventory_subject,
                    Provider = native_provider_fixture(),
                    ?assertEqual([Provider], Subject:native_openssl_provider(Provider)),
                    ?assertThrow(
                        {dependency_error, 1, _},
                        Subject:native_openssl_provider(Provider#{package => "incorrect-owner"})
                    ),
                    ?assertThrow(
                        {dependency_error, 1, _},
                        Subject:native_openssl_provider(Provider#{needed => []})
                    ),
                    Commands = native_launcher_fixture(),
                    ?assertEqual(Commands, Subject:native_launcher_commands(Commands)),
                    [First | Rest] = Commands,
                    ?assertThrow(
                        {dependency_error, 1, _},
                        Subject:native_launcher_commands([First#{package => "incorrect-owner"} | Rest])
                    ),
                    ?assertThrow(
                        {dependency_error, 2, _},
                        Subject:native_launcher_commands([First#{path => "/tmp/sh"} | Rest])
                    )
            end;
        _ ->
            ok
    end.

native_provider_fixture() ->
    Path = "/usr/lib/x86_64-linux-gnu/ossl-modules/legacy.so",
    Provider = native_command_fixture("legacy.so", Path),
    {ok, Configuration} = file:read_file("/etc/ssl/openssl.cnf"),
    Provider#{
        configuration_sha256 => binary_to_list(
            binary:encode_hex(crypto:hash(sha256, Configuration), lowercase)
        )
    }.

native_launcher_fixture() ->
    Names = [
        "sh", "readlink", "dirname", "basename", "sed", "sort", "head",
        "dd", "od", "awk", "grep", "cat", "cut", "mkdir", "sleep", "cp", "logger"
    ],
    [
        native_command_fixture(
            Name,
            case Name of
                "sh" -> "/bin/sh";
                _ -> os:find_executable(Name)
            end
        )
     || Name <- Names
    ].

native_command_fixture(Name, Alias) ->
    Subject = opendsc_release_inventory_subject,
    {0, Resolved} = Subject:capture_tool(os:find_executable("readlink"), ["-e", Alias]),
    Path = binary_to_list(string:trim(Resolved)),
    {0, Ownership} = Subject:capture_tool(os:find_executable("dpkg-query"), ["-S", Path]),
    [Owner0, PathBytes] = binary:split(string:trim(Ownership), <<": ">>, [global]),
    ?assertEqual(list_to_binary(Path), PathBytes),
    [Owner | _] = binary:split(Owner0, <<":">>, [global]),
    {ok, Bytes} = file:read_file(Path),
    Requirements = Subject:elf_requirements(Bytes),
    #{
        name => Name,
        path => Path,
        package => binary_to_list(Owner),
        sha256 => binary_to_list(binary:encode_hex(crypto:hash(sha256, Bytes), lowercase)),
        needed => [binary_to_list(N) || N <- maps:get(needed, Requirements)]
    }.

native_library_observation_contract(Root) ->
    Subject = opendsc_release_inventory_subject,
    ?assertThrow({dependency_error, 2, _}, Subject:native_observed_closure([], <<>>)),
    ?assertThrow({dependency_error, 2, _}, Subject:native_observed_closure(["../libc.so.6"], <<>>)),
    ?assertThrow({dependency_error, 2, _}, Subject:native_observed_closure(["libc.so.6"], <<>>)),
    Duplicate = <<
        "libc.so.6 (libc6,x86-64) => /usr/lib/x86_64-linux-gnu/libc.so.6\n",
        "libc.so.6 (libc6,x86-64) => /usr/lib/x86_64-linux-gnu/libc.so.6\n"
    >>,
    ?assertThrow({dependency_error, 2, _}, Subject:native_observed_closure(["libc.so.6"], Duplicate)),
    case {os:type(), file:read_file("/etc/os-release"), os:find_executable("ldconfig")} of
        {{unix, linux}, {ok, OsRelease}, Ldconfig} when Ldconfig =/= false ->
            case supported_ubuntu_26_amd64(OsRelease) of
                false -> ok;
                true ->
                    {0, Cache} = Subject:capture_tool(Ldconfig, ["-p"]),
                    Libraries = Subject:native_observed_closure(["libc.so.6"], Cache),
                    Names = [maps:get(name, L) || L <- Libraries],
                    ?assert(lists:member("libc.so.6", Names)),
                    ?assertEqual(length(Names), length(lists:usort(Names))),
                    lists:foreach(
                        fun(Library) ->
                            ?assert(lists:all(
                                fun(Name) -> lists:member(Name, Names) end,
                                maps:get(needed, Library)
                            )),
                            ?assertEqual(ok, Subject:verify_native_library(Library, Cache))
                        end,
                        Libraries
                    ),
                    [Libc] = [L || L <- Libraries, maps:get(name, L) =:= "libc.so.6"],
                    ?assertEqual("libc6", maps:get(package, Libc)),
                    {ok, LibcBytes} = file:read_file(maps:get(path, Libc)),
                    ?assertEqual(
                        binary_to_list(string:lowercase(binary:encode_hex(
                            crypto:hash(sha256, LibcBytes)
                        ))),
                        maps:get(sha256, Libc)
                    ),
                    System = #{
                        distribution => "ubuntu", release => "26.04", architecture => "amd64",
                        packages => lists:usort([
                            Subject:native_package_observation(maps:get(package, L))
                         || L <- Libraries
                        ]),
                        libraries => Libraries
                    },
                    Native = #{native_requirements_manifest => iolist_to_binary(json:encode([
                        #{
                            <<"path">> => <<"fixture.so">>, <<"interpreter">> => <<>>,
                            <<"needed">> => [<<"libc.so.6">>]
                        }
                    ]))},
                    Components = Subject:native_system_inventory(System, Native),
                    [Component] = [C || C <- Components, maps:get(name, C) =:= <<"libc6">>],
                    ?assertEqual(<<"libc6">>, maps:get(name, Component)),
                    ?assertEqual(<<"glibc">>, maps:get(source_package, Component)),
                    ?assertEqual(
                        {bundled, <<"system:ubuntu:26.04:amd64">>},
                        maps:get(source, Component)
                    ),
                    ?assertThrow(
                        {dependency_error, 1, _},
                        Subject:native_system_inventory(
                            System#{libraries => [
                                case maps:get(name, L) of
                                    "libc.so.6" -> L#{sha256 => lists:duplicate(64, $0)};
                                    _ -> L
                                end
                             || L <- Libraries
                            ]},
                            Native
                        )
                    ),
                    Fake = filename:join(Root, "dpkg-query"),
                    ok = file:write_file(Fake, [
                        "#!/bin/sh\n",
                        "printf 'libc6:arm64: /usr/lib/x86_64-linux-gnu/libc.so.6\\n'\n"
                    ]),
                    ok = file:change_mode(Fake, 8#755),
                    OriginalPath = os:getenv("PATH"),
                    Path = case OriginalPath of false -> Root; _ -> Root ++ ":" ++ OriginalPath end,
                    true = os:putenv("PATH", Path),
                    try
                        ?assertThrow(
                            {dependency_error, 2, _},
                            Subject:native_observed_closure(["libc.so.6"], Cache)
                        )
                    after
                        case OriginalPath of
                            false -> true = os:unsetenv("PATH");
                            _ -> true = os:putenv("PATH", OriginalPath)
                        end
                    end
            end;
        _ -> ok
    end.

native_package_observation_contract(Root) ->
    Subject = opendsc_release_inventory_subject,
    Expected = #{
        name => "libc6", version => "2.43-2ubuntu2.7",
        source_package => "glibc", source_version => "2.43-2ubuntu2.7"
    },
    Row = <<"libc6\t2.43-2ubuntu2.7\tglibc\t2.43-2ubuntu2.7\tamd64\tii \n">>,
    ?assertEqual(Expected, Subject:native_package_metadata("libc6", Row)),
    lists:foreach(
        fun(Invalid) ->
            ?assertThrow({dependency_error, 2, _}, Subject:native_package_metadata("libc6", Invalid))
        end,
        [
            <<>>,
            <<Row/binary, Row/binary>>,
            <<"libc6\t2.43\tglibc\t2.43\tarm64\tii \n">>,
            <<"libc6\t2.43\tglibc\t2.43\tamd64\trc \n">>,
            <<"other\t2.43\tglibc\t2.43\tamd64\tii \n">>,
            <<"libc6\t2.43\t\t2.43\tamd64\tii \n">>,
            <<"libc6\t2.43\tglibc\tbad version\tamd64\tii \n">>,
            <<"libc6\t2.43\tglibc\t2.43\tamd64\tii\textra\n">>
        ]
    ),
    ?assertThrow({dependency_error, 2, _}, Subject:native_package_metadata("../libc6", Row)),
    case os:type() of
        {unix, linux} ->
            Fake = filename:join(Root, "dpkg-query"),
            Seen = filename:join(Root, "package-seen"),
            ok = file:write_file(Fake, [
                "#!/bin/sh\nif test -f '", Seen, "'; then\n",
                "printf 'libc6\\t2.43-2ubuntu2.7\\tglibc\\t2.43-2ubuntu2.8\\tamd64\\tii \\n'\n",
                "else\n: > '", Seen, "'\n",
                "printf 'libc6\\t2.43-2ubuntu2.7\\tglibc\\t2.43-2ubuntu2.7\\tamd64\\tii \\n'\n",
                "fi\n"
            ]),
            ok = file:change_mode(Fake, 8#755),
            OriginalPath = os:getenv("PATH"),
            Path = case OriginalPath of false -> Root; _ -> Root ++ ":" ++ OriginalPath end,
            true = os:putenv("PATH", Path),
            try
                ?assertThrow({dependency_error, 1, _}, Subject:verify_native_package(Expected))
            after
                case OriginalPath of
                    false -> true = os:unsetenv("PATH");
                    _ -> true = os:putenv("PATH", OriginalPath)
                end
            end;
        _ -> ok
    end,
    case {os:type(), file:read_file("/etc/os-release"), os:find_executable("dpkg-query")} of
        {{unix, linux}, {ok, OsRelease}, Dpkg} when Dpkg =/= false ->
            case supported_ubuntu_26_amd64(OsRelease) of
                false -> ok;
                true ->
                    Installed = Subject:native_package_observation("libc6"),
                    ?assertEqual("libc6", maps:get(name, Installed)),
                    ?assertEqual("glibc", maps:get(source_package, Installed)),
                    ?assertEqual(ok, Subject:verify_native_package(Installed)),
                    ?assertThrow(
                        {dependency_error, 1, _},
                        Subject:verify_native_package(Installed#{source_version => "0.0"})
                    ),
                    ?assert(Subject:native_package_metadata(
                        "libc6",
                        iolist_to_binary([
                            "libc6\t", maps:get(version, Installed), "\tglibc\t",
                            maps:get(source_version, Installed), "\tamd64\tii \n"
                        ])
                    ) =:= Installed)
            end;
        _ -> ok
    end.

supported_ubuntu_26_amd64(OsRelease) ->
    binary:match(OsRelease, <<"ID=ubuntu\n">>) =/= nomatch andalso
        binary:match(OsRelease, <<"VERSION_ID=\"26.04\"">>) =/= nomatch andalso
        string:prefix(erlang:system_info(system_architecture), "x86_64") =/= nomatch.

native_closure_contract(Root) ->
    ?assertEqual([], opendsc_release_inventory_subject:native_launcher_commands(undefined)),
    ?assertThrow(
        {dependency_error, 2, _},
        opendsc_release_inventory_subject:native_launcher_commands([])
    ),
    NssConfig = <<"passwd: files systemd\ngroup: files systemd\nhosts: files dns # reviewed\n">>,
    ContainerNss = <<"passwd: files\ngroup: files\nhosts: files dns\n">>,
    ?assertEqual(
        #{built_in => [<<"files">>, <<"dns">>], external => [], needed => [<<"libc.so.6">>]},
        opendsc_release_inventory_subject:native_nss_backends(ContainerNss)
    ),
    ?assertEqual(
        #{
            built_in => [<<"files">>, <<"dns">>],
            external => [<<"systemd">>],
            needed => [<<"libc.so.6">>, <<"libnss_systemd.so.2">>]
        },
        opendsc_release_inventory_subject:native_nss_backends(NssConfig)
    ),
    ?assertEqual(
        #{built_in => [<<"files">>], external => [], needed => [<<"libc.so.6">>]},
        opendsc_release_inventory_subject:native_nss_backends(
            <<"passwd: files\ngroup: files\nhosts: files\n">>
        )
    ),
    lists:foreach(
        fun(Bytes) ->
            ?assertThrow(
                {dependency_error, 2, _},
                opendsc_release_inventory_subject:native_nss_backends(Bytes)
            )
        end,
        [
            <<>>,
            <<NssConfig/binary, "hosts: files dns\n">>,
            <<"passwd: files systemd\ngroup: files systemd\nhosts: files resolve dns\n">>,
            <<"passwd: compat\ngroup: files systemd\nhosts: files dns\n">>,
            <<"passwd: files systemd\ngroup: files systemd\nhosts: dns files\n">>,
            <<"passwd: files [SUCCESS=return] systemd\ngroup: files\nhosts: files dns\n">>,
            <<"passwd: files\ngroup: files\nhosts: files dns systemd\n">>
        ]
    ),
    Libraries = [
        #{
            name => "liba.so.1",
            package => "liba",
            path => "/usr/lib/liba.so.1",
            sha256 => lists:duplicate(64, $1),
            needed => ["libb.so.1"]
        },
        #{
            name => "libb.so.1",
            package => "libb",
            path => "/usr/lib/libb.so.1",
            sha256 => lists:duplicate(64, $2),
            needed => ["liba.so.1"]
        }
    ],
    ?assertEqual(
        lists:sort(Libraries),
        lists:sort(
            opendsc_release_inventory_subject:native_library_closure(["liba.so.1"], Libraries)
        )
    ),
    ?assertThrow(
        {dependency_error, 1, _},
        opendsc_release_inventory_subject:native_library_closure(["liba.so.1"], tl(Libraries))
    ),
    ?assertThrow(
        {dependency_error, 2, _},
        opendsc_release_inventory_subject:native_library_closure(
            ["liba.so.1"], Libraries ++ [hd(Libraries)]
        )
    ),
    ?assertThrow(
        {dependency_error, 1, _},
        opendsc_release_inventory_subject:native_library_closure(
            ["liba.so.1"], [hd(Libraries)]
        )
    ),
    ?assertThrow(
        {dependency_error, 1, _},
        opendsc_release_inventory_subject:native_library_closure(
            ["libb.so.1"], [(hd(Libraries))#{needed => []}, (lists:last(Libraries))#{needed => []}]
        )
    ),
    case os:type() of
        {unix, linux} ->
            runpath_resolution_contract(Root),
            {ok, [Lock]} = file:consult("config/tooling.lock"),
            Otp = maps:get(otp_release, Lock),
            case maps:is_key(native_requirements, Otp) of
                false ->
                    ?assertNot(maps:is_key(native_system, Otp));
                true ->
            Requirements = maps:get(native_requirements, Otp),
            Inputs = #{
                native_requirements_manifest => iolist_to_binary(
                    json:encode([
                        #{
                            <<"path">> => list_to_binary(P),
                            <<"interpreter">> => list_to_binary(
                                maps:get(interpreter, Requirements)
                            ),
                            <<"needed">> => [list_to_binary(N) || N <- Ns]
                        }
                     || {P, Ns} <- maps:get(files, Requirements)
                    ])
                )
            },
            RuntimeSystem = maps:get(native_system, Otp),
            BuildSystem = maps:get(native_system, maps:get(build_runtime, Otp)),
            CombinedSystem = RuntimeSystem#{
                packages => maps:get(packages, RuntimeSystem) ++ maps:get(packages, BuildSystem),
                libraries => maps:get(libraries, RuntimeSystem) ++ maps:get(libraries, BuildSystem)
            },
            Cs = opendsc_release_inventory_subject:native_system_inventory(
                CombinedSystem, Inputs
            ),
            ?assertEqual(6, length(Cs)),
            BuildNative = #{
                native_requirements_manifest => iolist_to_binary(
                    json:encode([
                        #{
                            <<"path">> => <<"lib/fixture/priv/nif.so">>,
                            <<"interpreter">> => <<>>,
                            <<"needed">> => [<<"libc.so.6">>]
                        }
                    ])
                )
            },
            Shared = opendsc_release_inventory_subject:native_system_inventory(
                CombinedSystem, Inputs#{build_components => [BuildNative]}
            ),
            [Libc] = [C || C <- Shared, maps:get(name, C) =:= <<"libc6">>],
            ?assertEqual([build, documentation, runtime, test], maps:get(groups, Libc)),
            ?assert(
                lists:all(
                    fun(C) ->
                        maps:get(groups, C) =:= [runtime]
                    end,
                    [C || C <- Shared, maps:get(name, C) =/= <<"libc6">>]
                )
            ),
            BuildLock = maps:get(build_runtime, Otp),
            Extra = maps:get(native_system, BuildLock),
            RuntimeLock = maps:get(native_system, Otp),
            Combined = RuntimeLock#{
                packages => maps:get(packages, RuntimeLock) ++ maps:get(packages, Extra),
                libraries => maps:get(libraries, RuntimeLock) ++ maps:get(libraries, Extra)
            },
            [{CryptoPath, CryptoRunpath} | _] = maps:get(runpaths, BuildLock),
            CryptoNative = #{
                native_requirements_manifest => iolist_to_binary(
                    json:encode([
                        #{
                            <<"path">> => list_to_binary(CryptoPath),
                            <<"interpreter">> => <<>>,
                            <<"needed">> => [<<"libcrypto.so.3">>, <<"libc.so.6">>],
                            <<"runpath">> => list_to_binary(CryptoRunpath)
                        }
                    ])
                )
            },
            AllSystem = opendsc_release_inventory_subject:native_system_inventory(
                Combined, Inputs#{build_components => [CryptoNative]}
            ),
            ?assertEqual(6, length(AllSystem)),
            [OpenSSL] = [C || C <- AllSystem, maps:get(name, C) =:= <<"libssl3t64">>],
            ?assertEqual([build, documentation, runtime, test], maps:get(groups, OpenSSL)),
            ?assertEqual(
                [
                    {
                        {bundled, <<"system:ubuntu:24.04:amd64">>},
                        <<"libc6">>,
                        <<"2.39-0ubuntu8.12">>
                    }
                ],
                maps:get(dependencies, OpenSSL)
            ),
            provider_contract(Combined, Inputs#{build_components => [CryptoNative]}),
            nss_contract(Otp, Combined, Inputs#{build_components => [CryptoNative]}),
            launcher_contract(Otp, Combined, Inputs#{build_components => [CryptoNative]}, Root),
            ?assertEqual(
                ok,
                opendsc_release_inventory_subject:validate_graph(
                    #{profile => test, components => Cs}, test
                )
            ),
            ?assert(
                lists:all(
                    fun(C) ->
                        maps:get(shipped, C) =:= false andalso maps:get(groups, C) =:= [runtime] andalso
                            maps:get(ecosystem, C) =:= deb
                    end,
                    Cs
                )
            ),
            ?assert(lists:all(fun(C) -> maps:is_key(purl, C) end, Cs)),
            Bom = opendsc_release_inventory_subject:bom(
                #{profile => test, components => Cs, native => #{}}, #{}
            ),
            ?assertEqual(6, length(maps:get(<<"components">>, Bom))),
            ?assertEqual(
                [
                    <<"pkg:deb/ubuntu/zlib1g@1%3A1.3.dfsg-3.1ubuntu2.3?arch=amd64&distro=ubuntu-24.04">>
                ],
                [maps:get(purl, C) || C <- Cs, maps:get(name, C) =:= <<"zlib1g">>]
            ),
            lists:foreach(
                fun(C) ->
                    Props = maps:from_list([
                        {maps:get(<<"name">>, P), maps:get(<<"value">>, P)}
                     || P <- maps:get(<<"properties">>, C)
                    ]),
                    ?assert(maps:is_key(<<"opendsc:source_package">>, Props)),
                    ?assert(maps:is_key(<<"opendsc:source_version">>, Props)),
                    ?assert(maps:is_key(<<"opendsc:system_library_manifest">>, Props))
                end,
                maps:get(<<"components">>, Bom)
            ),
            System = CombinedSystem,
            [First | Rest] = maps:get(libraries, System),
            [Package | OtherPackages] = maps:get(packages, System),
            lists:foreach(
                fun(Bad) ->
                    ?assertThrow(
                        {dependency_error, 1, _},
                        opendsc_release_inventory_subject:native_system_inventory(Bad, Inputs)
                    )
                end,
                [
                    System#{libraries => [First#{sha256 => lists:duplicate(64, $0)} | Rest]},
                    System#{
                        libraries => [First#{path => "/usr/lib/x86_64-linux-gnu/absent.so"} | Rest]
                    },
                    System#{libraries => [First#{package => "zlib1g"} | Rest]},
                    System#{libraries => [First#{needed => []} | Rest]},
                    System#{packages => [Package#{version => "0.0"} | OtherPackages]},
                    System#{packages => [Package#{source_version => "0.0"} | OtherPackages]}
                ]
            ),
            lists:foreach(
                fun(Bad) ->
                    ?assertThrow(
                        {dependency_error, 2, _},
                        opendsc_release_inventory_subject:native_system_inventory(Bad, Inputs)
                    )
                end,
                [
                    System#{release => "22.04"},
                    System#{architecture => "arm64"},
                    System#{libraries => [First#{name => "../libc.so.6"} | Rest]},
                    System#{
                        libraries => [
                            First#{path => "/usr/lib/x86_64-linux-gnu/../libc.so.6"} | Rest
                        ]
                    },
                    System#{packages => [Package#{version => "not a version"} | OtherPackages]},
                    System#{packages => [Package | maps:get(packages, System)]}
                ]
            ),
            ?assertThrow(
                {dependency_error, 2, _},
                opendsc_release_inventory_subject:native_system_inventory(
                    System, #{native_requirements_manifest => <<"[]">>}
                )
            ),
            lists:foreach(
                fun(Name) ->
                    Original = os:getenv(Name),
                    try
                        true = os:putenv(Name, "/not/a/reviewed/loader/input"),
                        ?assertThrow(
                            {dependency_error, 2, _},
                            opendsc_release_inventory_subject:native_system_inventory(
                                System, Inputs
                            )
                        )
                    after
                        case Original of
                            false -> os:unsetenv(Name);
                            Value -> os:putenv(Name, Value)
                        end
                    end
                end,
                ["LD_LIBRARY_PATH", "LD_PRELOAD", "LD_AUDIT", "LD_HWCAP_MASK", "GLIBC_TUNABLES"]
            ),
            BinDir = filename:join(Root, "bin"),
            ok = file:make_dir(BinDir),
            FakeLoader = filename:join(BinDir, "ldconfig"),
            OriginalPath = os:getenv("PATH"),
            try
                true = os:putenv("PATH", BinDir),
                lists:foreach(
                    fun(Body) ->
                        ok = file:write_file(FakeLoader, ["#!/bin/sh\n", Body]),
                        ok = file:change_mode(FakeLoader, 8#700),
                        ?assertThrow(
                            {dependency_error, 2, _},
                            opendsc_release_inventory_subject:native_system_inventory(
                                System, Inputs
                            )
                        )
                    end,
                    [
                        "exit 3\n",
                        "printf '0 libs found in cache\\n'\n",
                        "printf 'ld-linux-x86-64.so.2 (libc6,x86-64) => /one\\n"
                        "ld-linux-x86-64.so.2 (libc6,x86-64) => /two\\n'\n"
                    ]
                )
            after
                case OriginalPath of
                    false -> os:unsetenv("PATH");
                    Value -> os:putenv("PATH", Value)
                end
            end
            end;
        _ ->
            ok
    end.

provider_contract(System, Inputs) ->
    Pin = #{
        name => "legacy.so",
        path => "/usr/lib/x86_64-linux-gnu/ossl-modules/legacy.so",
        package => "libssl3t64",
        sha256 => "e639c7121825222dc720bd38aa1fca3ddcedd7d1213dc72ce006b8ccf541b547",
        needed => ["libc.so.6", "libcrypto.so.3"],
        configuration_sha256 => "529815b0dd4bd6608bafeeb3d410b0683374e61aef792b3e3f38b3767d26f747"
    },
    Run = fun(P) ->
        opendsc_release_inventory_subject:native_system_inventory(
            System#{openssl_provider => P}, Inputs
        )
    end,
    Cs = Run(Pin),
    [OpenSSL] = [C || C <- Cs, maps:get(name, C) =:= <<"libssl3t64">>],
    Files = json:decode(maps:get(system_library_manifest, OpenSSL)),
    ?assertEqual(2, length(Files)),
    ?assert(
        lists:any(
            fun(F) ->
                maps:get(<<"path">>, F) =:= list_to_binary(maps:get(path, Pin))
            end,
            Files
        )
    ),
    ?assertEqual([build, documentation, runtime, test], maps:get(groups, OpenSSL)),
    Loading = json:decode(maps:get(native_loading_manifest, OpenSSL)),
    ?assertEqual(<<"/etc/ssl/openssl.cnf">>, maps:get(<<"configuration">>, Loading)),
    ?assertEqual(<<"reviewed-openssl-legacy-provider">>, maps:get(<<"scope">>, Loading)),
    lists:foreach(
        fun(Bad) ->
            ?assertThrow({dependency_error, 1, _}, Run(Bad))
        end,
        [
            Pin#{sha256 => lists:duplicate(64, $0)},
            Pin#{configuration_sha256 => lists:duplicate(64, $0)}
        ]
    ),
    ?assertThrow({dependency_error, 2, _}, Run(Pin#{path => "/tmp/legacy.so"})),
    ?assertThrow({dependency_error, 2, _}, Run(maps:remove(sha256, Pin))),
    lists:foreach(
        fun(Name) ->
            Original = os:getenv(Name),
            try
                true = os:putenv(Name, "/unreviewed/openssl"),
                ?assertThrow({dependency_error, 2, _}, Run(Pin))
            after
                case Original of
                    false -> os:unsetenv(Name);
                    _ -> os:putenv(Name, Original)
                end
            end
        end,
        ["OPENSSL_CONF", "OPENSSL_CONF_INCLUDE", "OPENSSL_MODULES", "OPENSSL_ENGINES"]
    ).

launcher_contract(Otp, System, Inputs, Root) ->
    Nss = maps:get(nss, Otp),
    Launcher = maps:get(launcher, Otp),
    Commands = maps:get(commands, Launcher),
    Combined = System#{
        packages => maps:get(packages, System) ++ maps:get(packages, Nss) ++
            maps:get(packages, Launcher),
        libraries => maps:get(libraries, System) ++ maps:get(libraries, Nss) ++
            maps:get(libraries, Launcher),
        openssl_provider => maps:get(
            openssl_provider,
            maps:get(native_system, maps:get(build_runtime, Otp))
        ),
        nss => Nss,
        launcher_commands => Commands
    },
    Cs = opendsc_release_inventory_subject:native_system_inventory(Combined, Inputs),
    ?assertEqual(28, length(Cs)),
    ?assertEqual(
        42,
        lists:sum([
            length(json:decode(maps:get(system_library_manifest, C))) +
                length(json:decode(maps:get(system_command_manifest, C, <<"[]">>)))
         || C <- Cs
        ])
    ),
    [OpenSSL] = [C || C <- Cs, maps:get(name, C) =:= <<"libssl3t64">>],
    ?assertEqual([build, documentation, runtime, test], maps:get(groups, OpenSSL)),
    [Coreutils] = [C || C <- Cs, maps:get(name, C) =:= <<"coreutils">>],
    ?assertEqual([runtime], maps:get(groups, Coreutils)),
    ?assert(
        lists:all(
            fun(C) ->
                maps:get(<<"interpreter">>, C) =:= <<"/lib64/ld-linux-x86-64.so.2">>
            end,
            json:decode(maps:get(system_command_manifest, Coreutils))
        )
    ),
    ?assertEqual(false, maps:get(shipped, Coreutils)),
    ?assertEqual(
        ok,
        opendsc_release_inventory_subject:validate_graph(
            #{profile => test, components => Cs}, test
        )
    ),
    Bom = opendsc_release_inventory_subject:bom(
        #{profile => test, components => Cs, native => #{}}, #{}
    ),
    [CoreBom] = [
        C
     || C <- maps:get(<<"components">>, Bom),
        maps:get(<<"name">>, C) =:= <<"coreutils">>
    ],
    ?assert(
        lists:any(
            fun(P) ->
                maps:get(<<"name">>, P) =:=
                    <<"opendsc:system_command_manifest">>
            end,
            maps:get(<<"properties">>, CoreBom)
        )
    ),
    Run = fun(L) -> opendsc_release_inventory_subject:native_launcher_commands(L) end,
    [First | Rest] = Commands,
    ?assertThrow({dependency_error, 2, _}, Run(Rest)),
    ?assertThrow({dependency_error, 2, _}, Run([First | Commands])),
    ?assertThrow({dependency_error, 2, _}, Run([First#{path => "/tmp/sh"} | Rest])),
    ?assertThrow(
        {dependency_error, 1, _},
        Run([First#{sha256 => lists:duplicate(64, $0)} | Rest])
    ),
    ?assertThrow(
        {dependency_error, 1, _},
        Run([First#{needed => []} | Rest])
    ),
    ?assertThrow(
        {dependency_error, 1, _},
        Run([First#{package => "coreutils"} | Rest])
    ),
    ShadowDir = filename:join(Root, "shadow-bin"),
    Original = os:getenv("PATH"),
    lists:foreach(
        fun(Name) ->
            Shadow = filename:join(ShadowDir, Name),
            write(ShadowDir, Name, <<"#!/bin/sh\nexit 1\n">>),
            ok = file:change_mode(Shadow, 8#755),
            try
                true = os:putenv("PATH", ShadowDir ++ ":" ++ Original),
                ?assertThrow({dependency_error, 1, _}, Run(Commands))
            after
                true = os:putenv("PATH", Original),
                ok = file:delete(Shadow),
                ok = file:del_dir(ShadowDir)
            end
        end,
        ["cat", "readlink"]
    ).

nss_contract(Otp, System, Inputs) ->
    Nss = maps:get(nss, Otp),
    Combined = System#{
        packages => maps:get(packages, System) ++ maps:get(packages, Nss),
        libraries => maps:get(libraries, System) ++ maps:get(libraries, Nss),
        nss => Nss
    },
    Run = fun(L) -> opendsc_release_inventory_subject:native_system_inventory(L, Inputs) end,
    Cs = Run(Combined),
    ?assertEqual(8, length(Cs)),
    lists:foreach(
        fun(Name) ->
            [C] = [C || C <- Cs, maps:get(name, C) =:= Name],
            ?assertEqual([build, documentation, runtime, test], maps:get(groups, C))
        end,
        [<<"libnss-systemd">>, <<"libcap2">>]
    ),
    [NssComponent] = [C || C <- Cs, maps:get(name, C) =:= <<"libnss-systemd">>],
    ?assertEqual(
        <<"/etc/nsswitch.conf">>,
        maps:get(<<"configuration">>, json:decode(maps:get(native_nss_manifest, NssComponent)))
    ),
    ?assertThrow(
        {dependency_error, 1, _},
        Run(Combined#{nss => Nss#{configuration_sha256 => lists:duplicate(64, $0)}})
    ),
    ?assertThrow({dependency_error, 2, _}, Run(Combined#{nss => #{}})),
    ?assertThrow(
        {dependency_error, 1, _},
        Run(Combined#{libraries => maps:get(libraries, System)})
    ).

runpath_resolution_contract(Root) ->
    Early = filename:join(Root, "runpath-early"),
    Later = filename:join(Root, "runpath-later"),
    Name = "libfixture.so.1",
    write(Later, Name, <<"later candidate">>),
    Entry = #{
        <<"needed">> => [list_to_binary(Name)],
        <<"runpath">> => iolist_to_binary([Early, ":", Later])
    },
    Libraries = [#{name => Name, path => filename:join(Later, Name)}],
    ?assertEqual(ok, opendsc_release_inventory_subject:native_runpath_resolution(Entry, Libraries)),
    write(Early, Name, <<"unexpected earlier candidate">>),
    ?assertThrow(
        {dependency_error, 1, _},
        opendsc_release_inventory_subject:native_runpath_resolution(Entry, Libraries)
    ),
    ok = file:delete(filename:join(Early, Name)),
    ?assertThrow(
        {dependency_error, 2, _},
        opendsc_release_inventory_subject:native_runpath_resolution(
            Entry#{<<"runpath">> => <<"/tmp:">>}, Libraries
        )
    ),
    ?assertEqual(
        ok,
        opendsc_release_inventory_subject:native_runpath_resolution(
            Entry#{<<"runpath">> => list_to_binary(Early)}, Libraries
        )
    ),
    write(Later, "glibc-hwcaps/x86-64-v3/" ++ Name, <<"unreviewed hwcaps candidate">>),
    ?assertThrow(
        {dependency_error, 2, _},
        opendsc_release_inventory_subject:native_runpath_resolution(Entry, Libraries)
    ).

elf_contract(Root) ->
    Bin = elf_fixture(),
    Dynamic = byte_size(Bin) - 11 - 64,
    Expected = #{
        interpreter => <<"/lib64/ld-linux-x86-64.so.2">>,
        needed => [<<"libc.so.6">>]
    },
    Runpath = <<"/lib64/xx">>,
    RunpathElf = elf_patch(
        elf_patch(Bin, Dynamic, <<29:64/little, 1:64/little>>),
        byte_size(Bin) - 10,
        Runpath
    ),
    ?assertThrow(
        {dependency_error, 2, _},
        opendsc_release_inventory_subject:elf_requirements(RunpathElf)
    ),
    ?assertEqual(
        Expected#{needed => [], runpath => Runpath},
        opendsc_release_inventory_subject:elf_requirements(RunpathElf, Runpath)
    ),
    ?assertEqual(
        Expected#{needed => [], runpath => Runpath},
        opendsc_release_inventory_subject:elf_requirements(RunpathElf, observe)
    ),
    ?assertEqual(Expected, opendsc_release_inventory_subject:elf_requirements(Bin, observe)),
    ?assertThrow(
        {dependency_error, 1, _},
        opendsc_release_inventory_subject:elf_requirements(RunpathElf, <<"/another">>)
    ),
    ?assertThrow(
        {dependency_error, 1, _},
        opendsc_release_inventory_subject:elf_requirements(Bin, Runpath)
    ),
    lists:foreach(
        fun(Unsafe) ->
            UnsafeElf = elf_patch(RunpathElf, byte_size(Bin) - 10, Unsafe),
            ?assertThrow(
                {dependency_error, 2, _},
                opendsc_release_inventory_subject:elf_requirements(
                    UnsafeElf, Unsafe
                )
            ),
            ?assertThrow(
                {dependency_error, 2, _},
                opendsc_release_inventory_subject:elf_requirements(UnsafeElf, observe)
            )
        end,
        [<<"$ORIGIN/x">>, <<"/../libxx">>, <<"/lib::foo">>]
    ),
    ?assertEqual(Expected, opendsc_release_inventory_subject:elf_requirements(Bin)),
    ?assertEqual(
        Expected,
        opendsc_release_inventory_subject:elf_requirements(
            elf_patch(Bin, 16, <<2:16/little>>)
        )
    ),
    ?assertEqual(
        Expected#{interpreter => <<>>},
        opendsc_release_inventory_subject:elf_requirements(
            elf_patch(Bin, 120, <<4:32/little>>)
        )
    ),
    lists:foreach(
        fun(Bad) ->
            ?assertThrow(
                {dependency_error, 2, _},
                opendsc_release_inventory_subject:elf_requirements(Bad)
            )
        end,
        [
            <<>>,
            <<"not ELF">>,
            binary:part(Bin, 0, 63),
            elf_patch(Bin, 4, <<1>>),
            elf_patch(Bin, 5, <<2>>),
            elf_patch(Bin, 18, <<183:16/little>>),
            elf_patch(Bin, 32, <<16#ffffffffffffffff:64/little>>),
            elf_patch(Bin, 54, <<55:16/little>>),
            elf_patch(Bin, 56, <<65535:16/little>>),
            elf_patch(Bin, 72, <<16#ffffffffffffffff:64/little>>),
            elf_patch(Bin, 184, <<16#ffffffffffffffff:64/little>>),
            elf_patch(Bin, 176, <<3:32/little>>),
            elf_patch(Bin, Dynamic + 8, <<16#ffffffffffffffff:64/little>>),
            elf_patch(Bin, Dynamic + 24, <<16#ffffffffffffffff:64/little>>),
            elf_patch(Bin, Dynamic + 32, <<15:64/little>>),
            elf_patch(Bin, Dynamic + 48, <<1:64/little, 1:64/little>>),
            elf_patch(Bin, Dynamic + 16, <<10:64/little>>),
            elf_patch(Bin, 176, <<4:32/little>>),
            elf_patch(Bin, 54, <<0:16/little>>),
            binary:part(Bin, 0, byte_size(Bin) - 1)
        ]
    ),
    lists:foreach(
        fun(Tag) ->
            ?assertThrow(
                {dependency_error, 2, _},
                opendsc_release_inventory_subject:elf_requirements(
                    elf_patch(Bin, Dynamic, <<Tag:64/little>>)
                )
            )
        end,
        [29, 16#7fffffff, 16#7ffffffd, 16#6ffffefc, 16#6ffffefb, 16#6ffffefa]
    ),
    Release = filename:join(Root, "native"),
    File = "lib/fixture-1.0.0/priv/driver.so",
    write(Release, File, Bin),
    write(Release, "bin/launcher", <<"#!/bin/sh\nexit 1\n">>),
    Pin = #{
        interpreter => "/lib64/ld-linux-x86-64.so.2",
        files => [{File, ["libc.so.6"]}]
    },
    Run = fun() ->
        opendsc_release_inventory_subject:release_native_requirements(Release, Pin, [])
    end,
    Props = Run(),
    ?assertEqual(<<"elf-dynamic-declarations">>, maps:get(native_requirements_scope, Props)),
    [Entry] = json:decode(maps:get(native_requirements_manifest, Props)),
    ?assertEqual(list_to_binary(File), maps:get(<<"path">>, Entry)),
    ?assertEqual([<<"libc.so.6">>], maps:get(<<"needed">>, Entry)),
    ?assertEqual(64, byte_size(maps:get(native_requirements_digest, Props))),
    Snapshot = opendsc_release_inventory_subject:release_files(Release, false),
    ?assertEqual(
        [Entry],
        opendsc_release_inventory_subject:release_native_observation(Release, Snapshot, #{})
    ),
    ?assertEqual(
        [Entry],
        opendsc_release_inventory_subject:release_native_observation(Release, Snapshot, observe)
    ),
    write(Release, File, RunpathElf),
    RunpathSnapshot = opendsc_release_inventory_subject:release_files(Release, false),
    [ObservedRunpath] = opendsc_release_inventory_subject:release_native_observation(
        Release, RunpathSnapshot, observe
    ),
    ?assertEqual(Runpath, maps:get(<<"runpath">>, ObservedRunpath)),
    ?assertThrow(
        {dependency_error, 2, _},
        opendsc_release_inventory_subject:release_native_observation(Release, RunpathSnapshot, #{})
    ),
    ok = file:write_file(filename:join(Release, File), Bin),
    FilePath = filename:join(Release, File),
    ok = file:write_file(FilePath, <<Bin/binary, 0>>),
    try
        ?assertThrow(
            {dependency_error, 1, _},
            opendsc_release_inventory_subject:release_native_observation(Release, Snapshot, #{})
        )
    after
        ok = file:write_file(FilePath, Bin)
    end,
    Launcher = filename:join(Release, "bin/launcher"),
    ok = file:write_file(Launcher, <<"changed">>),
    try
        ?assertThrow(
            {dependency_error, 1, _},
            opendsc_release_inventory_subject:release_native_observation(Release, Snapshot, #{})
        )
    after
        ok = file:write_file(Launcher, <<"#!/bin/sh\nexit 1\n">>)
    end,
    Component = maps:merge(
        #{
            source => {bundled, <<"release:fixture">>},
            name => <<"native-fixture">>,
            version => <<"1.0.0">>,
            integrity => <<"sha256:", (binary:copy(<<"0">>, 64))/binary>>,
            groups => [runtime],
            shipped => true,
            dependencies => [],
            evidence => <<"fixture">>
        },
        Props
    ),
    Bom = opendsc_release_inventory_subject:bom(
        #{profile => test, components => [Component], native => #{}}, #{resolved => fixture}
    ),
    [BomComponent] = maps:get(<<"components">>, Bom),
    BomProps = maps:from_list([
        {maps:get(<<"name">>, P), maps:get(<<"value">>, P)}
     || P <- maps:get(<<"properties">>, BomComponent)
    ]),
    ?assertEqual(
        maps:get(native_requirements_manifest, Props),
        maps:get(<<"opendsc:native_requirements_manifest">>, BomProps)
    ),
    mutate(
        filename:join(Release, File),
        <<"not ELF">>,
        1,
        <<"native ELF requirements differ">>,
        Run
    ),
    Extra = filename:join(Release, "bin/extra"),
    ok = file:write_file(Extra, Bin),
    try
        rejected(1, <<"native ELF requirements differ">>, Run)
    after
        ok = file:delete(Extra)
    end,
    ?assertThrow(
        {dependency_error, 2, _},
        opendsc_release_inventory_subject:release_native_requirements(
            Release, Pin#{files => [{"../escape", ["libc.so.6"]}]}, []
        )
    ),
    lists:foreach(
        fun(Bad) ->
            ?assertThrow(
                {dependency_error, 2, _},
                opendsc_release_inventory_subject:release_native_requirements(Release, Bad, [])
            )
        end,
        [
            #{},
            Pin#{files => []},
            Pin#{files => invalid},
            Pin#{interpreter => "relative/loader"},
            Pin#{files => [{File, ["../libc.so.6"]}]},
            Pin#{files => [{File, ["libc.so.6", "libc.so.6"]}]}
        ]
    ),
    ?assertThrow(
        {dependency_error, 2, _},
        opendsc_release_inventory_subject:release_native_requirements(
            Release, Pin#{files => [{File, ["libc.so.6"]}, {File, ["libc.so.6"]}]}, []
        )
    ),
    ?assertEqual(Props, Run()),
    case os:type() of
        {unix, linux} -> native_elf_reference_contract();
        _ -> ok
    end.

native_elf_reference_contract() ->
    Tool = os:find_executable("readelf"),
    ?assert(is_list(Tool)),
    File = filename:join([code:root_dir(), "erts-" ++ erlang:system_info(version), "bin", "beam.smp"]),
    {ok, Bytes} = file:read_file(File),
    Parsed = opendsc_release_inventory_subject:elf_requirements(Bytes),
    {0, Output} = opendsc_release_inventory_subject:capture_tool(Tool, ["-W", "-d", "-l", File]),
    {match, Libraries} = re:run(Output, "\\(NEEDED\\)[^\\r\\n]*\\[([^\\]]+)\\]",
        [global, {capture, [1], binary}]),
    {match, [Interpreter]} = re:run(Output, "Requesting program interpreter: ([^\\]]+)\\]",
        [{capture, [1], binary}]),
    ?assertEqual(lists:sort([N || [N] <- Libraries]), maps:get(needed, Parsed)),
    ?assertEqual(Interpreter, maps:get(interpreter, Parsed)).

elf_patch(Bin, Offset, Value) ->
    Size = byte_size(Value),
    <<Head:Offset/binary, _:Size/binary, Tail/binary>> = Bin,
    <<Head/binary, Value/binary, Tail/binary>>.

elf_fixture() ->
    Interpreter = <<"/lib64/ld-linux-x86-64.so.2", 0>>,
    Strings = <<0, "libc.so.6", 0>>,
    DynamicOffset = 232 + byte_size(Interpreter),
    StringsOffset = DynamicOffset + 64,
    Size = StringsOffset + byte_size(Strings),
    Header =
        <<16#7f, "ELF", 2, 1, 1, 0, 0, 0:56, 3:16/little, 62:16/little, 1:32/little, 0:64,
            64:64/little, 0:64, 0:32, 64:16/little, 56:16/little, 3:16/little, 0:48>>,
    Load =
        <<1:32/little, 4:32/little, 0:64, 16#400000:64/little, 0:64, Size:64/little, Size:64/little,
            4096:64/little>>,
    Interp =
        <<3:32/little, 4:32/little, 232:64/little, 0:64, 0:64, (byte_size(Interpreter)):64/little,
            (byte_size(Interpreter)):64/little, 1:64/little>>,
    Dynamic =
        <<2:32/little, 4:32/little, DynamicOffset:64/little, 0:64, 0:64, 64:64/little, 64:64/little,
            8:64/little>>,
    <<Header/binary, Load/binary, Interp/binary, Dynamic/binary, Interpreter/binary, 1:64/little,
        1:64/little, 5:64/little, (16#400000 + StringsOffset):64/little, 10:64/little,
        (byte_size(Strings)):64/little, 0:128, Strings/binary>>.

build_runtime_contract(Otp, Archive, Lock) ->
    Erts = maps:get(erts, Lock),
    Preloaded = "lib/erts-" ++ Erts,
    Native = "erts-" ++ Erts,
    write(Otp, Preloaded ++ "/ebin/erts.app", app(erts, Erts, [])),
    write(Otp, Preloaded ++ "/ebin/erts.beam", <<"preloaded runtime artifact">>),
    Files = fun(Prefix) ->
        [
            {iolist_to_binary([Prefix, "/", P]), H, M}
         || {P, H, M} <- opendsc_release_inventory_subject:release_files(
                filename:join(Otp, Prefix), true
            )
        ]
    end,
    Pins = [
        {N, V, digest(term_to_binary(Files("lib/" ++ atom_to_list(N) ++ "-" ++ V)))}
     || {N, V} <- maps:get(applications, Lock)
    ],
    RuntimeFiles = lists:sort(Files(Preloaded) ++ Files(Native)),
    Build = #{
        applications => Pins,
        erts_sha256 => digest(term_to_binary(RuntimeFiles)),
        runpaths => []
    },
    Input = Lock#{build_runtime => Build},
    Run = fun(L) ->
        opendsc_release_inventory_subject:build_otp_inventory(L, [kernel], Otp, Archive)
    end,
    Components = Run(Input),
    ComponentsWithoutArchive = opendsc_release_inventory_subject:build_otp_inventory(
        Input, [kernel], Otp, undefined
    ),
    ?assert(
        lists:all(
            fun(C) ->
                maps:get(source_files_scope, C) =:= <<"installed-build-runtime-files">> andalso
                    not maps:is_key(source_file_manifest, C)
            end,
            ComponentsWithoutArchive
        )
    ),
    ?assertEqual(3, length(Components)),
    ?assertEqual(
        ok,
        opendsc_release_inventory_subject:validate_graph(
            #{profile => test, components => Components}, test
        )
    ),
    ?assert(
        lists:all(
            fun(C) ->
                maps:get(groups, C) =:= [build, documentation, test] andalso
                    maps:get(shipped, C) =:= false andalso not maps:is_key(purl, C) andalso
                    maps:get(source, C) =:= {bundled, <<"toolchain:otp:linux-amd64:29.1.2">>} andalso
                    maps:get(source_repository, C) =:=
                        <<"https://github.com/erlang/otp.git">> andalso
                    maps:get(source_revision, C) =:=
                        <<"d199a49a01a2079afb6f2c5c9ae047cd4555e68d">>
            end,
            Components
        )
    ),
    [Kernel] = [C || C <- Components, maps:get(name, C) =:= <<"kernel">>],
    ?assertEqual(<<"3">>, maps:get(source_file_count, Kernel)),
    ?assertEqual(2, length(maps:get(dependencies, Kernel))),
    [Runtime] = [C || C <- Components, maps:get(name, C) =:= <<"erts">>],
    ?assertEqual(<<"4">>, maps:get(artifact_file_count, Runtime)),
    ObservedComponents = Run(maps:remove(build_runtime, Input)),
    ?assertEqual(3, length(ObservedComponents)),
    ?assertEqual(
        ok,
        opendsc_release_inventory_subject:validate_graph(
            #{profile => test, components => ObservedComponents}, test
        )
    ),
    lists:foreach(
        fun(Relocations) ->
            ?assertThrow(
                {dependency_error, 2, _},
                Run(Input#{build_runtime => Build#{source_relocations => Relocations}})
            )
        end,
        [
            invalid,
            [{kernel, "src/kernel.erl", "../escape.erl"}],
            [{unknown, "src/kernel.erl", "src/renamed.erl"}],
            [
                {kernel, "src/kernel.erl", "src/renamed.erl"},
                {kernel, "src/kernel.erl", "include/renamed.hrl"}
            ]
        ]
    ),
    ?assertThrow(
        {dependency_error, 1, _},
        Run(Input#{
            build_runtime => Build#{
                source_relocations =>
                    [{kernel, "src/unused.erl", "src/renamed.erl"}]
            }
        })
    ),
    ?assertThrow(
        {dependency_error, 2, _},
        Run(Input#{build_runtime => Build#{applications => Pins ++ [hd(Pins)]}})
    ),
    ?assertThrow(
        {dependency_error, 1, _},
        Run(Input#{
            build_runtime => Build#{
                applications =>
                    Pins ++ [{unused, "1.0", lists:duplicate(64, $0)}]
            }
        })
    ),
    ?assertThrow(
        {dependency_error, 1, _},
        opendsc_release_inventory_subject:build_otp_inventory(
            Input, [kernel, unknown], Otp, Archive
        )
    ),
    mutate(
        filename:join([Otp, Native, "bin", "beam.smp"]),
        <<"changed build runtime">>,
        1,
        <<"Build OTP files differ">>,
        fun() -> Run(Input) end
    ).

contracts(Root) ->
    Release = filename:join(Root, "release"),
    Otp = filename:join(Root, "otp"),
    App = filename:join(Root, "app"),
    Archive = filename:join(Root, "otp.tar.gz"),
    ok = erl_tar:create(
        Archive,
        [
            {"otp_src_29.1.2/OTP_VERSION", <<"29.1.2\n">>},
            {"otp_src_29.1.2/lib/kernel/ebin/kernel.app", app(kernel, "11.0.4", [stdlib])},
            {"otp_src_29.1.2/lib/stdlib/ebin/stdlib.app", app(stdlib, "8.1", [kernel])},
            {"otp_src_29.1.2/lib/kernel/ebin/kernel.beam", <<"native OTP artifact">>},
            {"otp_src_29.1.2/lib/stdlib/ebin/stdlib.beam", <<"native OTP artifact">>},
            {"otp_src_29.1.2/lib/kernel/src/kernel.erl", <<"source marker">>}
        ],
        [compressed]
    ),
    {ok, ArchiveBytes} = file:read_file(Archive),
    Lock = #{
        version => "29.1.2",
        erts => "17.1.1",
        source_root => "otp_src_29.1.2",
        source_repository => "https://github.com/erlang/otp.git",
        source_ref => "OTP-29.1.2",
        source_revision => "d199a49a01a2079afb6f2c5c9ae047cd4555e68d",
        source_sha256 => digest(ArchiveBytes),
        applications => [{kernel, "11.0.4"}, {stdlib, "8.1"}],
        erts_files => ["beam.smp", "erl"]
    },
    ?assertEqual(ok, opendsc_release_inventory_subject:release_lock(Lock)),
    lists:foreach(
        fun(Fields) ->
            ?assertThrow(
                {dependency_error, 2, _},
                opendsc_release_inventory_subject:release_lock(maps:merge(Lock, Fields))
            )
        end,
        [
            #{source_repository => "https://example.invalid/otp.git"},
            #{source_ref => "OTP-29.1.1"},
            #{source_revision => "bad"}
        ]
    ),
    lists:foreach(
        fun(Relocations) ->
            ?assertThrow(
                {dependency_error, 2, _},
                opendsc_release_inventory_subject:release_lock(
                    Lock#{source_relocations => Relocations}
                )
            )
        end,
        [
            [{kernel, "src/kernel.erl", "src/../escape.erl"}],
            [{not_installed, "src/kernel.erl", "src/renamed.erl"}],
            [{kernel, "src/kernel.erl", "src/kernel.erl"}],
            [
                {kernel, "src/kernel.erl", "src/renamed.erl"},
                {kernel, "src/kernel.erl", "include/renamed.hrl"}
            ]
        ]
    ),
    ?assertThrow(
        {dependency_error, 2, _},
        opendsc_release_inventory_subject:release_lock(maps:remove(source_sha256, Lock))
    ),
    ?assertThrow(
        {dependency_error, 2, _},
        opendsc_release_inventory_subject:release_lock(Lock#{erts_files => ["../beam.smp"]})
    ),
    ?assertThrow(
        {dependency_error, 2, _},
        opendsc_release_inventory_subject:release_lock(
            Lock#{applications => [{kernel, "11.0.4"}, {kernel, "11.0.4"}]}
        )
    ),
    write(Otp, "releases/29/OTP_VERSION", <<"29.1.2\n">>),
    lists:foreach(
        fun({Name, Version}) ->
            Path = "lib/" ++ atom_to_list(Name) ++ "-" ++ Version ++ "/ebin/",
            Apps =
                case Name of
                    kernel -> [stdlib];
                    stdlib -> [kernel]
                end,
            Bytes = app(Name, Version, Apps),
            write(Otp, Path ++ atom_to_list(Name) ++ ".app", Bytes),
            write(Release, Path ++ atom_to_list(Name) ++ ".app", Bytes),
            write(Otp, Path ++ atom_to_list(Name) ++ ".beam", <<"native OTP artifact">>),
            write(Release, Path ++ atom_to_list(Name) ++ ".beam", <<"native OTP artifact">>)
        end,
        maps:get(applications, Lock)
    ),
    AppBytes = app(opendsc, "0.1.0", [kernel, stdlib]),
    InstalledSource = filename:join(Otp, "lib/kernel-11.0.4/src/kernel.erl"),
    ShippedSource = filename:join(Release, "lib/kernel-11.0.4/src/kernel.erl"),
    write(Otp, "lib/kernel-11.0.4/src/kernel.erl", <<"source marker">>),
    write(Release, "lib/kernel-11.0.4/src/kernel.erl", <<"source marker">>),
    write(App, "ebin/opendsc.app", AppBytes),
    write(Release, "lib/opendsc-0.1.0/ebin/opendsc.app", AppBytes),
    lists:foreach(
        fun(Name) ->
            write(Otp, "erts-17.1.1/bin/" ++ Name, <<"native ERTS artifact">>),
            write(Release, "erts-17.1.1/bin/" ++ Name, <<"native ERTS artifact">>)
        end,
        maps:get(erts_files, Lock)
    ),
    Rel = filename:join(Release, "releases/0.1.0/opendsc.rel"),
    Entries = [{kernel, "11.0.4"}, {stdlib, "8.1"}, {opendsc, "0.1.0"}],
    RelBytes = rel("17.1.1", Entries),
    ok = filelib:ensure_dir(Rel),
    ok = file:write_file(Rel, RelBytes),
    ProjectSource = #{
        source_repository => <<"https://github.com/bertuola/OpenDSC.git">>,
        source_revision => binary:copy(<<"a">>, 40)
    },
    Run = fun() ->
        opendsc_release_inventory_subject:release_inventory(
            Release, Archive, Lock, Otp, App, [], ProjectSource
        )
    end,
    RunWithoutArchive = fun() ->
        opendsc_release_inventory_subject:release_inventory(
            Release, undefined, Lock, Otp, App, [], ProjectSource
        )
    end,
    Graph = Run(),
    GraphWithoutArchive = RunWithoutArchive(),
    [KernelWithoutArchive] = [
        C
     || C <- maps:get(components, GraphWithoutArchive),
        maps:get(name, C) =:= <<"kernel">>
    ],
    ?assertEqual(<<"release-files-only">>, maps:get(source_files_scope, KernelWithoutArchive)),
    ?assertNot(maps:is_key(source_file_manifest, KernelWithoutArchive)),
    lists:foreach(
        fun(Relocations) ->
            ?assertThrow(
                {dependency_error, 1, _},
                opendsc_release_inventory_subject:release_inventory(
                    Release,
                    Archive,
                    Lock#{source_relocations => Relocations},
                    Otp,
                    App,
                    [],
                    ProjectSource
                )
            )
        end,
        [
            [{kernel, "src/kernel.erl", "src/absent.erl"}],
            [{kernel, "src/not_shipped.erl", "src/kernel.erl"}]
        ]
    ),
    root_configuration_contract(Release, Root),
    root_contract(Release, Graph),
    join_contract(Graph),
    Cs = maps:get(components, Graph),
    ?assertEqual(4, length(Cs)),
    ?assert(
        lists:all(
            fun(C) ->
                maps:get(shipped, C) andalso maps:get(groups, C) =:= [runtime] andalso
                    not maps:is_key(purl, C)
            end,
            Cs
        )
    ),
    ?assertEqual(
        [<<"erts">>, <<"kernel">>, <<"opendsc">>, <<"stdlib">>],
        lists:sort([maps:get(name, C) || C <- Cs])
    ),
    [OpenDSC] = [C || C <- Cs, maps:get(name, C) =:= <<"opendsc">>],
    ?assertEqual(
        <<"https://github.com/bertuola/OpenDSC.git">>,
        maps:get(source_repository, OpenDSC)
    ),
    ?assertEqual(binary:copy(<<"a">>, 40), maps:get(source_revision, OpenDSC)),
    [Kernel] = [C || C <- Cs, maps:get(name, C) =:= <<"kernel">>],
    ?assertEqual(2, length(maps:get(dependencies, Kernel))),
    ?assertEqual(list_to_binary(digest(ArchiveBytes)), maps:get(source_digest, Kernel)),
    ?assertEqual(
        <<"https://github.com/erlang/otp.git">>,
        maps:get(source_repository, Kernel)
    ),
    ?assertEqual(
        <<"d199a49a01a2079afb6f2c5c9ae047cd4555e68d">>,
        maps:get(source_revision, Kernel)
    ),
    ?assertEqual(<<"release-files">>, maps:get(integrity_scope, Kernel)),
    ?assertEqual(<<"3">>, maps:get(source_file_count, Kernel)),
    ?assertEqual(<<"source-beam-include-archive-files">>, maps:get(source_files_scope, Kernel)),
    ?assertEqual(3, length(json:decode(maps:get(source_file_manifest, Kernel)))),
    Bom = opendsc_release_inventory_subject:bom(
        #{profile => test, components => Cs, native => #{}}, #{resolved => fixture}
    ),
    [KernelBom] = [
        C
     || C <- maps:get(<<"components">>, Bom),
        maps:get(<<"name">>, C) =:= <<"kernel">>
    ],
    Properties = maps:from_list([
        {maps:get(<<"name">>, P), maps:get(<<"value">>, P)}
     || P <- maps:get(<<"properties">>, KernelBom)
    ]),
    ?assertEqual(
        <<"https://github.com/erlang/otp.git">>,
        maps:get(<<"opendsc:source_repository">>, Properties)
    ),
    ?assertEqual(
        <<"d199a49a01a2079afb6f2c5c9ae047cd4555e68d">>,
        maps:get(<<"opendsc:source_revision">>, Properties)
    ),
    build_runtime_contract(Otp, Archive, Lock),
    try
        ok = file:write_file(InstalledSource, <<"same forged installed/shipped source">>),
        ok = file:write_file(ShippedSource, <<"same forged installed/shipped source">>),
        rejected(1, <<"Source archive file differs">>, Run)
    after
        ok = file:write_file(InstalledSource, <<"source marker">>),
        ok = file:write_file(ShippedSource, <<"source marker">>)
    end,
    ?assertThrow(
        {dependency_error, 1, _},
        opendsc_release_inventory_subject:validate_graph(
            #{
                profile => test,
                components => [
                    Kernel#{source => hex, version => <<"4.4">>, dependencies => []}
                ]
            },
            test
        )
    ),
    Bom = opendsc_release_inventory_subject:bom(Graph, #{resolved => fixture}),
    ?assertEqual(4, length(maps:get(<<"components">>, Bom))),
    [BomKernel] = [
        C
     || C <- maps:get(<<"components">>, Bom),
        maps:get(<<"name">>, C) =:= <<"kernel">>
    ],
    KernelProperties = maps:from_list([
        {maps:get(<<"name">>, P), maps:get(<<"value">>, P)}
     || P <- maps:get(<<"properties">>, BomKernel)
    ]),
    ?assertEqual(<<"3">>, maps:get(<<"opendsc:source_file_count">>, KernelProperties)),
    ?assertEqual(
        maps:get(source_file_manifest, Kernel),
        maps:get(<<"opendsc:source_file_manifest">>, KernelProperties)
    ),
    ?assert(
        lists:all(
            fun(C) -> not maps:is_key(<<"purl">>, C) end,
            maps:get(<<"components">>, Bom)
        )
    ),
    write(Otp, "lib/kernel-11.0.4/bin/build-only-command", <<"not shipped by relx">>),
    ?assertEqual(Graph, Run()),
    mutate(Rel, rel("17.1.2", Entries), 1, <<"ERTS version">>, Run),
    mutate(Rel, rel("17.1.1", tl(Entries)), 1, <<"release application identities">>, Run),
    mutate(Rel, rel("17.1.1", Entries ++ [hd(Entries)]), 2, <<"release applications">>, Run),
    mutate(Rel, <<"invalid.\n">>, 2, <<"release manifest">>, Run),
    mutate(
        filename:join(Release, "lib/kernel-11.0.4/ebin/kernel.beam"),
        <<"tampered beam">>,
        1,
        <<"Release files differ">>,
        Run
    ),
    mutate(
        filename:join(Release, "lib/kernel-11.0.4/ebin/kernel.app"),
        app(kernel, "11.0.4", []),
        1,
        <<"Release application metadata">>,
        Run
    ),
    mutate(
        filename:join(Release, "erts-17.1.1/bin/beam.smp"),
        <<"tampered runtime">>,
        1,
        <<"Release files differ">>,
        Run
    ),
    mutate(
        filename:join(Otp, "releases/29/OTP_VERSION"),
        <<"29.1.3\n">>,
        1,
        <<"OTP version">>,
        Run
    ),
    mutate(Archive, <<"wrong source archive">>, 1, <<"OTP source archive digest">>, Run),
    missing(
        filename:join(Release, "lib/kernel-11.0.4/ebin/kernel.beam"),
        1,
        <<"Release files differ">>,
        Run
    ),
    missing(
        filename:join(Release, "erts-17.1.1/bin/erl"),
        1,
        <<"ERTS file membership">>,
        Run
    ),
    Extra = filename:join(Release, "lib/untracked-1.0.0"),
    ok = file:make_dir(Extra),
    try
        rejected(1, <<"release library directories">>, Run)
    after
        ok = file:del_dir(Extra)
    end,
    ExtraBinary = filename:join(Release, "erts-17.1.1/bin/erl.exe"),
    ok = file:write_file(ExtraBinary, <<"wrong platform">>),
    try
        rejected(1, <<"ERTS file membership">>, Run)
    after
        ok = file:delete(ExtraBinary)
    end,
    ExtraErts = filename:join(Release, "erts-99.0.0"),
    ok = file:make_dir(ExtraErts),
    try
        rejected(1, <<"ERTS directory membership">>, Run)
    after
        ok = file:del_dir(ExtraErts)
    end,
    case os:type() of
        {unix, linux} -> native_file_contract(Release, Run);
        _ -> ok
    end,
    ?assertEqual(Graph, Run()),
    options_contract(Release, Archive, Root).

native_file_contract(Release, Run) ->
    Beam = filename:join(Release, "lib/kernel-11.0.4/ebin/kernel.beam"),
    {ok, Bytes} = file:read_file(Beam),
    {ok, #file_info{mode = Mode}} = file:read_file_info(Beam),
    try
        ok = file:change_mode(Beam, Mode bxor 8#100),
        rejected(1, <<"Release files differ">>, Run)
    after
        ok = file:change_mode(Beam, Mode)
    end,
    try
        ok = file:delete(Beam),
        ok = file:make_symlink("kernel.app", Beam),
        rejected(2, <<"Unsupported release component file type">>, Run)
    after
        ok = file:delete(Beam),
        ok = file:write_file(Beam, Bytes)
    end.

join_contract(Release) ->
    Source = {bundled, <<"synthetic-tool">>},
    Tool = #{
        source => Source,
        name => <<"fixture">>,
        version => <<"1.0.0">>,
        integrity => <<"sha256:", (binary:copy(<<"1">>, 64))/binary>>,
        groups => [build, documentation, test],
        shipped => false,
        dependencies => [],
        evidence => <<"synthetic tool fixture">>
    },
    Native = #{default => [], test => []},
    Base = #{profile => default, components => [Tool], native_profiles => Native},
    Joined = opendsc_release_inventory_subject:join_release(Base, Release),
    ?assertEqual(default, maps:get(profile, Joined)),
    ?assertEqual(Native, maps:get(native_profiles, Joined)),
    ?assertEqual(
        lists:sort([Tool | maps:get(components, Release)]),
        lists:sort(maps:get(components, Joined))
    ),
    ?assertEqual(4, length([C || C <- maps:get(components, Joined), maps:get(shipped, C)])),
    ?assertEqual(ok, opendsc_release_inventory_subject:validate_graph(Joined, default)),
    [Kernel] = [C || C <- maps:get(components, Release), maps:get(name, C) =:= <<"kernel">>],
    KernelId = {maps:get(source, Kernel), maps:get(name, Kernel), maps:get(version, Kernel)},
    Runtime = #{
        source => hex,
        name => <<"telemetry">>,
        version => <<"1.4.2">>,
        integrity => <<"sha256:", (binary:copy(<<"a">>, 64))/binary>>,
        groups => [runtime, test],
        shipped => false,
        dependencies => [],
        evidence => <<"resolved telemetry artifact">>
    },
    ShippedRuntime = Runtime#{
        groups => [runtime],
        shipped => true,
        dependencies => [KernelId],
        artifact_file_count => <<"2">>,
        artifact_manifest_digest => binary:copy(<<"b">>, 64),
        evidence => <<"release telemetry artifact">>
    },
    ReleaseWithRuntime = Release#{
        components => maps:get(components, Release) ++ [ShippedRuntime]
    },
    RuntimeBase = Base#{components => [Tool, Runtime]},
    MergedRuntime = opendsc_release_inventory_subject:join_release(
        RuntimeBase, ReleaseWithRuntime
    ),
    [MergedTelemetry] = [
        C
     || C <- maps:get(components, MergedRuntime),
        maps:get(source, C) =:= hex
    ],
    ?assertEqual(true, maps:get(shipped, MergedTelemetry)),
    ?assertEqual([runtime, test], maps:get(groups, MergedTelemetry)),
    ?assertEqual([KernelId], maps:get(dependencies, MergedTelemetry)),
    ?assertEqual(<<"2">>, maps:get(artifact_file_count, MergedTelemetry)),
    HexDependency = {hex, <<"enough">>, <<"0.1.0">>},
    OtpDependency = {
        {bundled, <<"otp:29.1.2">>},
        <<"erts">>,
        <<"17.1.1">>
    },
    Enough = Runtime#{
        name => <<"enough">>,
        version => <<"0.1.0">>,
        dependencies => []
    },
    ?assertEqual(
        ok,
        opendsc_release_inventory_subject:reconcile_profile(
            [
                #{
                    name => <<"telemetry">>,
                    purl => <<"pkg:hex/telemetry@1.4.2">>,
                    integrity => maps:get(integrity, Runtime),
                    dependencies => [<<"pkg:hex/enough@0.1.0">>]
                },
                #{
                    name => <<"enough">>,
                    purl => <<"pkg:hex/enough@0.1.0">>,
                    integrity => maps:get(integrity, Enough),
                    dependencies => []
                }
            ],
            [Runtime#{dependencies => [HexDependency, OtpDependency]}, Enough]
        )
    ),
    Bom = opendsc_release_inventory_subject:bom(
        MergedRuntime#{native => #{}}, #{resolved => fixture}
    ),
    [BomTelemetry] = [
        C
     || C <- maps:get(<<"components">>, Bom),
        maps:get(<<"name">>, C) =:= <<"telemetry">>
    ],
    TelemetryProperties = maps:from_list([
        {maps:get(<<"name">>, P), maps:get(<<"value">>, P)}
     || P <- maps:get(<<"properties">>, BomTelemetry)
    ]),
    ?assertEqual(
        maps:get(artifact_manifest_digest, MergedTelemetry),
        maps:get(<<"opendsc:artifact_manifest_digest">>, TelemetryProperties)
    ),
    ?assertThrow(
        {dependency_error, 1, _},
        opendsc_release_inventory_subject:join_release(Base, ReleaseWithRuntime)
    ),
    ?assertThrow(
        {dependency_error, 1, _},
        opendsc_release_inventory_subject:join_release(
            RuntimeBase,
            ReleaseWithRuntime#{
                components => [
                    ShippedRuntime#{groups => [runtime, documentation]}
                    | tl(maps:get(components, ReleaseWithRuntime))
                ]
            }
        )
    ),
    BuildKernel = Kernel#{
        source => {bundled, <<"toolchain:otp:linux-amd64:29.1.2">>},
        groups => [build, documentation, test],
        shipped => false,
        dependencies => []
    },
    Rebar = Tool#{
        source => {bundled, <<"toolchain:rebar3">>},
        external_otp_applications => <<"kernel">>
    },
    WithBuild = Release#{components => maps:get(components, Release) ++ [BuildKernel]},
    Resolved = opendsc_release_inventory_subject:join_release(
        Base#{components => [Rebar]}, WithBuild
    ),
    [ResolvedRebar] = [
        C
     || C <- maps:get(components, Resolved),
        maps:get(source, C) =:= {bundled, <<"toolchain:rebar3">>}
    ],
    ?assertEqual(
        [{maps:get(source, BuildKernel), <<"kernel">>, maps:get(version, BuildKernel)}],
        maps:get(dependencies, ResolvedRebar)
    ),
    ?assertThrow(
        {dependency_error, 1, _},
        opendsc_release_inventory_subject:join_release(Base#{components => [Rebar]}, Release)
    ),
    ?assertThrow(
        {dependency_error, 1, _},
        opendsc_release_inventory_subject:join_release(
            Base#{components => [Rebar#{external_otp_applications => <<"unknown">>}]},
            WithBuild
        )
    ),
    [First | _] = maps:get(components, Release),
    ?assertThrow(
        {dependency_error, 1, _},
        opendsc_release_inventory_subject:join_release(Base#{components => [First]}, Release)
    ).

root_configuration_contract(Release, Root) ->
    Inputs = filename:join(Root, "inputs"),
    Run = fun() ->
        opendsc_release_inventory_subject:release_configuration_inputs(
            Release, "0.1.0", Inputs
        )
    end,
    write(Inputs, "releases/dra/sys.config", <<"[].\n">>),
    write(Release, "releases/0.1.0/sys.config", <<"[].\n">>),
    write(Inputs, "releases/dra/vm.args", <<"-name opendsc\n">>),
    write(Release, "releases/0.1.0/vm.args", <<"-name opendsc\n">>),
    write(Inputs, "releases/dra/diameter.json", <<"[]\n">>),
    write(Release, "config/diameter.json", <<"[]\n">>),
    ?assertEqual(ok, Run()),
    lists:foreach(
        fun({Path, Changed}) ->
            mutate(
                filename:join(Inputs, Path),
                Changed,
                1,
                <<"differs from repository input">>,
                Run
            ),
            missing(filename:join(Inputs, Path), 2, <<"Cannot read">>, Run)
        end,
        [
            {"releases/dra/sys.config", <<"[{opendsc, []}].\n">>},
            {"releases/dra/vm.args", <<"-name changed\n">>},
            {"releases/dra/diameter.json", <<"[{}]\n">>}
        ]
    ),
    ?assertEqual(ok, Run()).

root_contract(Release, Graph) ->
    write(Release, "bin/opendsc", <<"synthetic launcher">>),
    write(Release, "config/diameter.json", <<"[]\n">>),
    Files = lists:sort(
        lists:append([
            [
                setelement(1, F, <<(list_to_binary(Part))/binary, "/", (element(1, F))/binary>>)
             || F <- opendsc_release_inventory_subject:release_files(
                    filename:join(Release, Part), false
                )
            ]
         || Part <- ["bin", "config", "releases"]
        ])
    ),
    Pin = #{
        files => [binary_to_list(P) || {P, _, _} <- Files],
        sha256 => digest(term_to_binary(Files))
    },
    [Project] = [
        C || C <- maps:get(components, Graph), maps:get(name, C) =:= <<"opendsc">>
    ],
    ProjectSource = maps:with([source_repository, source_revision], Project),
    Run = fun() ->
        opendsc_release_inventory_subject:release_root(
            Release, "0.1.0", Pin, maps:get(components, Graph), ProjectSource
        )
    end,
    C = Run(),
    ?assertEqual(<<"release-root-files">>, maps:get(name, C)),
    ?assertEqual(<<"reviewed-generated-files">>, maps:get(attribution_scope, C)),
    ?assertEqual(maps:get(source_repository, Project), maps:get(source_repository, C)),
    ?assertEqual(maps:get(source_revision, Project), maps:get(source_revision, C)),
    ?assertEqual(true, maps:get(shipped, C)),
    ?assertEqual(4, length(maps:get(dependencies, C))),
    ?assertEqual(integer_to_binary(length(Files)), maps:get(artifact_file_count, C)),
    ObservedRoot = opendsc_release_inventory_subject:release_root(
        Release, "0.1.0", undefined, maps:get(components, Graph), ProjectSource
    ),
    ?assertEqual(maps:get(integrity, C), maps:get(integrity, ObservedRoot)),
    ?assertEqual(
        maps:get(artifact_file_count, C),
        maps:get(artifact_file_count, ObservedRoot)
    ),
    Joined = Graph#{components => maps:get(components, Graph) ++ [C]},
    ?assertEqual(ok, opendsc_release_inventory_subject:validate_graph(Joined, test)),
    Bom = opendsc_release_inventory_subject:bom(Joined, #{resolved => fixture}),
    [RootBom] = [
        B
     || B <- maps:get(<<"components">>, Bom),
        maps:get(<<"name">>, B) =:= <<"release-root-files">>
    ],
    [OpenDSCBom] = [
        B
     || B <- maps:get(<<"components">>, Bom),
        maps:get(<<"name">>, B) =:= <<"opendsc">>
    ],
    ?assertNot(maps:is_key(<<"purl">>, RootBom)),
    ?assertEqual(
        maps:get(source_repository, Project),
        proplists:get_value(
            <<"opendsc:source_repository">>,
            [
                {maps:get(<<"name">>, P), maps:get(<<"value">>, P)}
             || P <- maps:get(<<"properties">>, OpenDSCBom)
            ]
        )
    ),
    ?assertEqual(
        maps:get(source_revision, Project),
        proplists:get_value(
            <<"opendsc:source_revision">>,
            [
                {maps:get(<<"name">>, P), maps:get(<<"value">>, P)}
             || P <- maps:get(<<"properties">>, OpenDSCBom)
            ]
        )
    ),
    ?assertEqual(
        <<"reviewed-generated-files">>,
        proplists:get_value(
            <<"opendsc:attribution_scope">>,
            [
                {maps:get(<<"name">>, P), maps:get(<<"value">>, P)}
             || P <- maps:get(<<"properties">>, RootBom)
            ]
        )
    ),
    ?assertEqual(
        maps:get(source_repository, C),
        proplists:get_value(
            <<"opendsc:source_repository">>,
            [
                {maps:get(<<"name">>, P), maps:get(<<"value">>, P)}
             || P <- maps:get(<<"properties">>, RootBom)
            ]
        )
    ),
    ?assertEqual(
        maps:get(source_revision, C),
        proplists:get_value(
            <<"opendsc:source_revision">>,
            [
                {maps:get(<<"name">>, P), maps:get(<<"value">>, P)}
             || P <- maps:get(<<"properties">>, RootBom)
            ]
        )
    ),
    mutate(
        filename:join(Release, "bin/opendsc"),
        <<"changed launcher">>,
        1,
        <<"Release root file digest">>,
        Run
    ),
    missing(filename:join(Release, "bin/opendsc"), 1, <<"root file membership">>, Run),
    Extra = filename:join(Release, "untracked.txt"),
    ok = file:write_file(Extra, <<"extra root">>),
    try
        rejected(1, <<"root directory membership">>, Run)
    after
        ok = file:delete(Extra)
    end,
    ExtraNested = filename:join(Release, "config/extra"),
    ok = file:write_file(ExtraNested, <<"extra config">>),
    try
        rejected(1, <<"root file membership">>, Run)
    after
        ok = file:delete(ExtraNested)
    end,
    ?assertThrow(
        {dependency_error, 2, _},
        opendsc_release_inventory_subject:release_root(
            Release, "0.1.0", Pin#{files => ["../escape"]}, [], ProjectSource
        )
    ),
    ?assertThrow(
        {dependency_error, 2, _},
        opendsc_release_inventory_subject:release_root(
            Release, "0.1.0", #{}, [], ProjectSource
        )
    ),
    ?assertThrow(
        {dependency_error, 2, _},
        opendsc_release_inventory_subject:release_root(
            Release, "0.1.0", Pin, [], ProjectSource#{source_revision => <<"bad">>}
        )
    ),
    ?assertEqual(C, Run()),
    case os:type() of
        {unix, linux} ->
            Launcher = filename:join(Release, "bin/opendsc"),
            {ok, #file_info{mode = Mode}} = file:read_file_info(Launcher),
            try
                ok = file:change_mode(Launcher, Mode bxor 8#100),
                rejected(1, <<"Release root file digest">>, Run)
            after
                ok = file:change_mode(Launcher, Mode)
            end,
            {ok, LauncherBytes} = file:read_file(Launcher),
            try
                ok = file:delete(Launcher),
                ok = file:make_symlink("../config/diameter.json", Launcher),
                rejected(2, <<"Unsupported release component file type">>, Run)
            after
                ok = file:delete(Launcher),
                ok = file:write_file(Launcher, LauncherBytes),
                ok = file:change_mode(Launcher, Mode)
            end;
        _ ->
            ok
    end,
    ok.

options_contract(Release, Archive, Root) ->
    Args = [
        "release",
        "--release-dir",
        Release,
        "--otp-source",
        Archive,
        "--output",
        filename:join(Root, "release.cdx.json")
    ],
    {release, Options} = opendsc_release_inventory_subject:options(Args),
    ?assertEqual(Release, maps:get(release_dir, Options)),
    {release, WithoutArchive} = opendsc_release_inventory_subject:options([
        "release", "--release-dir", Release, "--output", filename:join(Root, "release-no-archive.cdx.json")
    ]),
    ?assertNot(maps:is_key(otp_source, WithoutArchive)),
    lists:foreach(
        fun(Command) ->
            {_, Shared} = opendsc_release_inventory_subject:options([
                Command, "--release-dir", Release, "--otp-source", Archive, "--output", "out"
            ]),
            ?assertEqual(Archive, maps:get(otp_source, Shared)),
            {_, SharedWithoutArchive} = opendsc_release_inventory_subject:options([
                Command, "--release-dir", Release, "--output", "out"
            ]),
            ?assertNot(maps:is_key(otp_source, SharedWithoutArchive))
        end,
        ["check", "sbom", "audit"]
    ),
    lists:foreach(
        fun(Invalid) ->
            ?assertThrow(
                {dependency_error, 2, _},
                opendsc_release_inventory_subject:options(Invalid)
            )
        end,
        [
            ["release", "--output", "out"],
            Args ++ ["--lock", "graph", "--resolved", "graph"],
            Args ++ ["--validator", "override"],
            ["check", "--otp-source", Archive],
            [
                "check",
                "--release-dir",
                Release,
                "--otp-source",
                Archive,
                "--lock",
                "graph",
                "--resolved",
                "graph"
            ],
            ["tools", "--output", "out", "--otp-source", Archive]
        ]
    ).

app(Name, Version, Apps) ->
    iolist_to_binary(
        io_lib:format("~tp.~n", [
            {application, Name, [{vsn, Version}, {applications, Apps}, {modules, []}]}
        ])
    ).

rel(Erts, Entries) ->
    iolist_to_binary(
        io_lib:format("~tp.~n", [
            {release, {"opendsc", "0.1.0"}, {erts, Erts}, Entries}
        ])
    ).

write(Root, Relative, Bytes) ->
    Path = filename:join(Root, Relative),
    ok = filelib:ensure_dir(Path),
    ok = file:write_file(Path, Bytes).

mutate(Path, Bytes, Status, Message, Run) ->
    {ok, Original} = file:read_file(Path),
    try
        ok = file:write_file(Path, Bytes),
        rejected(Status, Message, Run)
    after
        ok = file:write_file(Path, Original)
    end.

release_configuration_modes_contract(Root) ->
    Release = filename:join(Root, "release"),
    filelib:ensure_dir(filename:join([Release, "bin", "opendsc"])),
    filelib:ensure_dir(filename:join([Release, "config", "diameter.json"])),
    filelib:ensure_dir(filename:join([Release, "lib", "unused"])),
    filelib:ensure_dir(filename:join([Release, "releases", "0.1.0", "sys.config"])),
    write(Release, "bin/opendsc", <<"launcher">>),
    LauncherBytes = <<
        "#!/bin/sh\n",
        "export ROOTDIR=/release\n",
        "export LD_LIBRARY_PATH=\"$ERTS_DIR/lib:$LD_LIBRARY_PATH\"\n",
        "exec erl\n"
    >>,
    Launcher = filename:join([Release, "bin", "opendsc"]),
    VersionLauncher = filename:join([Release, "bin", "opendsc-0.1.0"]),
    Sampler = filename:join([Release, "bin", "opendsc-disk-sampler"]),
    SamplerInstaller = filename:join([Release, "bin", "install-opendsc-disk-sampler"]),
    ManagementCli = filename:join([Release, "bin", "opendsc-management"]),
    BackupCli = filename:join([Release, "bin", "opendsc-backup"]),
    ok = file:write_file(Launcher, LauncherBytes),
    ok = file:write_file(VersionLauncher, LauncherBytes),
    write(Release, "bin/opendsc-disk-sampler", <<"sampler helper">>),
    write(Release, "bin/install-opendsc-disk-sampler", <<"sampler installer">>),
    write(Release, "bin/opendsc-management", <<"management CLI">>),
    write(Release, "bin/opendsc-backup", <<"backup CLI">>),
    ok = file:change_mode(Launcher, 8#755),
    ok = file:change_mode(VersionLauncher, 8#755),
    ok = file:change_mode(Sampler, 8#644),
    ok = file:change_mode(SamplerInstaller, 8#644),
    ok = file:change_mode(ManagementCli, 8#644),
    ok = file:change_mode(BackupCli, 8#644),
    write(Release, "config/diameter.json", <<"[]\n">>),
    SysConfig = filename:join([Release, "releases", "0.1.0", "sys.config"]),
    VmArgs = filename:join([Release, "releases", "0.1.0", "vm.args"]),
    write(Release, "releases/0.1.0/sys.config", <<"[].\n">>),
    write(Release, "releases/0.1.0/vm.args", <<"-name opendsc\n">>),
    ok = file:change_mode(SysConfig, 8#777),
    ok = file:change_mode(VmArgs, 8#777),
    Peers = filename:join([Release, "config", "diameter.json"]),
    ok = file:change_mode(Peers, 8#600),
    Script = filename:absname("scripts/normalize_release_modes.sh"),
    Bash = os:find_executable("bash"),
    Port = open_port(
        {spawn_executable, Bash},
        [binary, exit_status, use_stdio, stderr_to_stdout, {args, [Script, Release]}]
    ),
    {Status, Output} = collect_mode_normalizer(Port, <<>>),
    ?assertEqual(0, Status),
    ExpectedOutput = <<"Normalized release configuration and helper modes.">>,
    ?assertNotEqual(
        nomatch,
        binary:match(Output, ExpectedOutput)
    ),
    ExpectedLauncher = <<"#!/bin/sh\nexport ROOTDIR=/release\nunset LD_LIBRARY_PATH\nexec erl\n">>,
    {ok, NormalizedLauncher} = file:read_file(Launcher),
    {ok, NormalizedVersionLauncher} = file:read_file(VersionLauncher),
    ?assertEqual(ExpectedLauncher, NormalizedLauncher),
    ?assertEqual(ExpectedLauncher, NormalizedVersionLauncher),
    ?assertEqual(8#755, file_mode(Launcher)),
    ?assertEqual(8#755, file_mode(VersionLauncher)),
    ?assertEqual(8#755, file_mode(Sampler)),
    ?assertEqual(8#755, file_mode(SamplerInstaller)),
    ?assertEqual(8#755, file_mode(ManagementCli)),
    ?assertEqual(8#755, file_mode(BackupCli)),
    UnreviewedLauncher = <<
        "#!/bin/sh\n",
        "export ROOTDIR=/release\n",
        "export LD_LIBRARY_PATH=\"$ERTS_DIR/lib:$LD_LIBRARY_PATH\"\n",
        "LD_LIBRARY_PATH=/unreviewed\n",
        "exec erl\n"
    >>,
    ok = file:write_file(VersionLauncher, UnreviewedLauncher),
    RejectPort = open_port(
        {spawn_executable, Bash},
        [binary, exit_status, use_stdio, stderr_to_stdout, {args, [Script, Release]}]
    ),
    {RejectStatus, RejectOutput} = collect_mode_normalizer(RejectPort, <<>>),
    ?assertNotEqual(0, RejectStatus),
    ?assertNotEqual(
        nomatch,
        binary:match(RejectOutput, <<"Unreviewed loader environment reference remains">>)
    ),
    {ok, PreservedLauncher} = file:read_file(VersionLauncher),
    ?assertEqual(UnreviewedLauncher, PreservedLauncher),
    {ok, SysBytes} = file:read_file(SysConfig),
    {ok, VmBytes} = file:read_file(VmArgs),
    ?assertEqual(<<"[].\n">>, SysBytes),
    ?assertEqual(<<"-name opendsc\n">>, VmBytes),
    ?assertEqual(8#644, file_mode(SysConfig)),
    ?assertEqual(8#644, file_mode(VmArgs)),
    ?assertEqual(8#600, file_mode(Peers)),
    Files = lists:sort(
        lists:append([
            [
                setelement(1, F, <<(list_to_binary(Part))/binary, "/", (element(1, F))/binary>>)
             || F <- opendsc_release_inventory_subject:release_files(
                    filename:join(Release, Part), false
                )
            ]
         || Part <- ["bin", "config", "releases"]
        ])
    ),
    Pin = #{
        files => [binary_to_list(P) || {P, _, _} <- Files],
        sha256 => digest(term_to_binary(Files))
    },
    ProjectSource = #{
        source_repository => <<"https://github.com/bertuola/OpenDSC.git">>,
        source_revision => binary:copy(<<"a">>, 40)
    },
    Run = fun() ->
        opendsc_release_inventory_subject:release_root(
            Release, "0.1.0", Pin, [], ProjectSource
        )
    end,
    Component = Run(),
    ?assertEqual(<<"release-root-files">>, maps:get(name, Component)),
    try
        ok = file:change_mode(SysConfig, 8#744),
        rejected(1, <<"Release root file digest">>, Run)
    after
        ok = file:change_mode(SysConfig, 8#644)
    end.

collect_mode_normalizer(Port, Acc) ->
    collect_mode_normalizer(Port, Acc, 30000).

collect_mode_normalizer(Port, Acc, Timeout) ->
    receive
        {Port, {data, Data}} ->
            collect_mode_normalizer(Port, <<Acc/binary, Data/binary>>, Timeout);
        {Port, {exit_status, Status}} ->
            {Status, Acc}
    after Timeout ->
        port_close(Port),
        error(release_mode_normalizer_timeout)
    end.

file_mode(Path) ->
    {ok, #file_info{mode = Mode}} = file:read_file_info(Path),
    Mode band 8#777.

missing(Path, Status, Message, Run) ->
    {ok, Bytes} = file:read_file(Path),
    try
        ok = file:delete(Path),
        rejected(Status, Message, Run)
    after
        ok = file:write_file(Path, Bytes)
    end.

rejected(Status, Message, Run) ->
    try Run() of
        Value -> error({accepted_invalid_release, Value})
    catch
        throw:{dependency_error, Code, Details} ->
            ?assertEqual(Status, Code),
            ?assertNotEqual(nomatch, binary:match(Details, Message))
    end.

digest(Bytes) ->
    binary_to_list(string:lowercase(binary:encode_hex(crypto:hash(sha256, Bytes)))).

remove_owned(Path) ->
    case file:read_link_info(Path) of
        {ok, #file_info{type = directory}} ->
            {ok, Names} = file:list_dir(Path),
            lists:foreach(fun(Name) -> remove_owned(filename:join(Path, Name)) end, Names),
            ok = file:del_dir(Path);
        {ok, #file_info{type = regular}} ->
            ok = file:delete(Path)
    end.

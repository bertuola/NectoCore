-module(opendsc_dependency_tests).
-include_lib("eunit/include/eunit.hrl").

runtime_pin_test() ->
    {ok, [Tooling]} = file:consult("config/tooling.lock"),
    {ok, Config} = file:consult("rebar.config"),
    Pins = maps:get(runtime_packages, Tooling),
    DirectPins = maps:get(runtime_dependencies, Tooling),
    ExpectedDeps = [{maps:get(name, Pin), maps:get(version, Pin)} || Pin <- DirectPins],
    ?assertEqual(ExpectedDeps, proplists:get_value(deps, Config)),
    {ok, [{"1.2.0", Entries}, Attributes]} = file:consult("rebar.lock"),
    ExpectedPackages = [
        {atom_to_binary(Name), list_to_binary(Version)}
     || #{name := Name, version := Version} <- Pins
    ],
    ActualPackages = [
        {Name, Version}
     || {Name, {pkg, PackageName, Version}, Depth} <- Entries,
        is_binary(PackageName),
        is_integer(Depth),
        Depth >= 0
    ],
    ?assertEqual(length(Entries), length(ActualPackages)),
    ?assertEqual(lists:sort(ExpectedPackages), lists:sort(ActualPackages)),
    DirectPackages = [{Name, Version} || {Name, {pkg, _, Version}, 0} <- Entries],
    ExpectedDirectPackages = [
        {atom_to_binary(Name), list_to_binary(Version)}
     || {Name, Version} <- ExpectedDeps
    ],
    ?assertEqual(
        lists:sort(ExpectedDirectPackages),
        lists:sort(DirectPackages)
    ),
    Hashes = maps:from_list(proplists:get_value(pkg_hash_ext, Attributes)),
    ExpectedHashes = [
        {Name, Version, maps:get(checksum, Pin)}
     || Pin = #{name := Name, version := Version} <- Pins
    ],
    ActualHashes = [
        {Name, Version, binary_to_list(string:lowercase(maps:get(atom_to_binary(Name), Hashes)))}
     || #{name := Name, version := Version} <- Pins
    ],
    ?assertEqual(lists:sort(ExpectedHashes), lists:sort(ActualHashes)),
    {ok, [{application, opendsc, App}]} =
        file:consult(opendsc_config_test_support:application_manifest(".")),
    Apps = proplists:get_value(applications, App),
    ?assert(lists:member(crypto, Apps)),
    ?assert(lists:member(telemetry, Apps)),
    ?assert(lists:member(systemd, Apps)),
    ManagementRuntime = [
        {maps:get(name, Package), maps:get(version, Package)}
     || Package = #{scope := runtime} <- maps:get(packages, maps:get(management, Tooling))
    ],
    ?assert(lists:all(fun(Pin) ->
        lists:member({maps:get(name, Pin), maps:get(version, Pin)}, ManagementRuntime)
    end, Pins)).

audit_test_() ->
    {timeout, 360, fun audit/0}.

audit() ->
    Root = filename:absname(
        filename:join([
            "_build",
            "audit-tests",
            os:getpid() ++ "-" ++ integer_to_list(erlang:unique_integer([positive]))
        ])
    ),
    ok = filelib:ensure_dir(filename:join(Root, "owner")),
    Paths = [
        filename:join(Root, N)
     || N <- ["graph.config", "runtime.xml", "test.xml", "report.json"]
    ],
    [GraphPath, RuntimePath, TestPath, ReportPath] = Paths,
    try
        ok = file:write_file(RuntimePath, xml([])),
        Cases = [
            {"hackney", "1.20.1", [runtime, build, documentation, test], 1, <<"vulnerable">>},
            {"proper", "1.5.0", [build, documentation, test], 0, <<"clean">>}
        ],
        lists:foreach(
            fun({Name, Version, Groups, Status, Outcome}) ->
                C = component(Name, Version, Groups),
                write_graph(GraphPath, C),
                ok = file:write_file(
                    RuntimePath,
                    xml(
                        case lists:member(runtime, Groups) of
                            true -> [C];
                            false -> []
                        end
                    )
                ),
                ok = file:write_file(TestPath, xml([C])),
                {Code, Output} = run(args(GraphPath, RuntimePath, TestPath, ReportPath)),
                ?assertEqual({Status, Output}, {Code, Output}),
                {ok, Bytes} = file:read_file(ReportPath),
                Report = json:decode(Bytes),
                ?assertEqual(Outcome, maps:get(<<"outcome">>, Report)),
                ?assertEqual(true, maps:get(<<"fixture">>, Report)),
                ?assertEqual(1, length(maps:get(<<"checked_packages">>, Report))),
                [Checked] = maps:get(<<"checked_packages">>, Report),
                ?assertEqual(
                    lists:sort([atom_to_binary(G) || G <- Groups]),
                    maps:get(<<"inventory_groups">>, Checked)
                ),
                ?assertEqual(<<"success">>, maps:get(<<"scanner_status">>, Report)),
                ?assertEqual(<<"otp-osv-api">>, maps:get(<<"scanner_provider">>, Report)),
                ?assertEqual(<<"v1">>, maps:get(<<"scanner_version">>, Report)),
                ?assertEqual(<<"fixture">>, maps:get(<<"source_revision">>, Report)),
                ?assertEqual(64, byte_size(maps:get(<<"inventory_digest">>, Report))),
                GroupPackages = maps:get(<<"group_packages">>, Report),
                ?assertEqual(4, map_size(GroupPackages)),
                ?assertEqual(
                    case lists:member(runtime, Groups) of
                        true -> 1;
                        false -> 0
                    end,
                    length(maps:get(<<"runtime">>, GroupPackages))
                ),
                ?assertEqual(
                    lists:sort([atom_to_binary(G) || G <- Groups]), maps:get(<<"groups">>, Report)
                ),
                case Outcome of
                    <<"vulnerable">> ->
                        ?assertNotEqual(nomatch, binary:match(Bytes, <<"GHSA-vq52-99r9-h5pw">>)),
                        ambient_config(
                            Root,
                            args(GraphPath, RuntimePath, TestPath, ReportPath),
                            ReportPath
                        );
                    _ ->
                        ok
                end
            end,
            Cases
        ),
        Args = args(GraphPath, RuntimePath, TestPath, ReportPath),
        Lz4 = #{
            source => {bundled, <<"system:ubuntu:24.04:amd64">>},
            ecosystem => deb,
            name => <<"liblz4-1">>,
            version => <<"1.9.4-1build1.1">>,
            purl =>
                <<"pkg:deb/ubuntu/liblz4-1@1.9.4-1build1.1?arch=amd64&distro=ubuntu-24.04">>,
            source_package => <<"lz4">>,
            source_version => <<"1.9.4-1build1.1">>,
            integrity => <<"sha256:", (binary:copy(<<"1">>, 64))/binary>>,
            groups => [build],
            shipped => false,
            dependencies => [],
            evidence => <<"withdrawn OSV advisory regression">>
        },
        write_graph(GraphPath, Lz4),
        ok = file:write_file(RuntimePath, xml([])),
        ok = file:write_file(TestPath, xml([])),
        {Lz4Status, _} = run(Args),
        ?assertEqual(0, Lz4Status),
        {ok, Lz4Bytes} = file:read_file(ReportPath),
        Lz4Report = json:decode(Lz4Bytes),
        ?assertEqual(<<"clean">>, maps:get(<<"outcome">>, Lz4Report)),
        [Lz4Checked] = maps:get(<<"checked_packages">>, Lz4Report),
        Lz4Advisories = maps:get(<<"vulnerabilities">>, Lz4Checked),
        ?assertEqual(
            [],
            [V || V <- Lz4Advisories, not maps:is_key(<<"withdrawn">>, V)]
        ),
        GitSource = #{
            source => {bundled, <<"otp:29.1.2">>},
            name => <<"otp-source">>,
            version => <<"29.1.2">>,
            source_version => <<"29.1.2">>,
            source_digest => binary:copy(<<"1">>, 64),
            source_repository => <<"https://github.com/erlang/otp.git">>,
            source_revision => <<"d199a49a01a2079afb6f2c5c9ae047cd4555e68d">>,
            integrity => <<"sha256:", (binary:copy(<<"1">>, 64))/binary>>,
            groups => [build],
            shipped => false,
            dependencies => [],
            evidence => <<"pinned OTP source commit">>
        },
        write_graph(GraphPath, GitSource),
        ok = file:write_file(RuntimePath, xml([])),
        ok = file:write_file(TestPath, xml([])),
        {GitStatus, _} = run(Args),
        ?assert(lists:member(GitStatus, [0, 1])),
        {ok, GitReportBytes} = file:read_file(ReportPath),
        GitReport = json:decode(GitReportBytes),
        [GitChecked] = maps:get(<<"checked_packages">>, GitReport),
        GitRevision = maps:get(source_revision, GitSource),
        ?assertEqual(
            <<"pkg:github/erlang/otp@", GitRevision/binary>>,
            maps:get(<<"purl">>, maps:get(<<"package">>, GitChecked))
        ),
        ?assertEqual(
            #{<<"commit">> => GitRevision},
            maps:get(<<"advisory_query">>, GitChecked)
        ),
        ?assertEqual(<<"success">>, maps:get(<<"scanner_status">>, GitReport)),
        BundledHexPurl = <<"pkg:hex/ex_doc@0.40.3">>,
        BundledHex = (component("ex_doc", "0.40.3", [documentation]))#{
            source => {bundled, <<"priv/ex_doc_otp_28">>},
            ecosystem => hex,
            purl => BundledHexPurl
        },
        write_graph(GraphPath, BundledHex),
        {BundledHexStatus, _} = run(Args),
        ?assert(lists:member(BundledHexStatus, [0, 1])),
        {ok, BundledHexBytes} = file:read_file(ReportPath),
        BundledHexReport = json:decode(BundledHexBytes),
        [BundledHexChecked] = maps:get(<<"checked_packages">>, BundledHexReport),
        ?assertEqual(
            BundledHexPurl,
            maps:get(<<"purl">>, maps:get(<<"package">>, BundledHexChecked))
        ),
        ?assertEqual(
            #{<<"package">> => #{<<"purl">> => BundledHexPurl}},
            maps:get(<<"advisory_query">>, BundledHexChecked)
        ),
        write_graph(GraphPath, BundledHex#{purl => <<"pkg:hex/other@0.40.3">>}),
        {1, _} = run(Args),
        assert_error(ReportPath),
        DotnetRevision = <<"5a2162bea6845eabc1fc721624a43568c65db3b1">>,
        DotnetSdk = (component("dotnet-sdk", "10.0.403", [build]))#{
            source => {bundled, <<"validator-build:linux_amd64">>},
            source_repository => <<"https://github.com/dotnet/dotnet.git">>,
            source_revision => DotnetRevision,
            source_ref => <<"v10.0.403">>,
            sdk_archive_url =>
                <<"https://builds.dotnet.microsoft.com/dotnet/Sdk/10.0.403/">>,
            sdk_archive_sha512 => binary:copy(<<"a">>, 128)
        },
        write_graph(GraphPath, DotnetSdk),
        {DotnetStatus, _} = run(Args),
        ?assert(lists:member(DotnetStatus, [0, 1])),
        {ok, DotnetReportBytes} = file:read_file(ReportPath),
        DotnetReport = json:decode(DotnetReportBytes),
        [DotnetChecked] = maps:get(<<"checked_packages">>, DotnetReport),
        ?assertEqual(
            <<"pkg:github/dotnet/dotnet@", DotnetRevision/binary>>,
            maps:get(<<"purl">>, maps:get(<<"package">>, DotnetChecked))
        ),
        ?assertEqual(
            #{<<"commit">> => DotnetRevision},
            maps:get(<<"advisory_query">>, DotnetChecked)
        ),
        ?assertEqual(<<"success">>, maps:get(<<"scanner_status">>, DotnetReport)),
        write_graph(
            GraphPath,
            GitSource#{source_repository => <<"https://example.com/erlang/otp.git">>}
        ),
        {2, _} = run(Args),
        assert_error(ReportPath),
        write_graph(
            GraphPath,
            GitSource#{source_revision => <<"not-a-commit">>}
        ),
        {2, _} = run(Args),
        assert_error(ReportPath),
        {ok, PreviousReport} = file:read_file(ReportPath),
        {2, LegacyOutput} = run(Args ++ ["--scanner", GraphPath]),
        ?assertNotEqual(nomatch, binary:match(LegacyOutput, <<"Unknown option --scanner">>)),
        ?assertEqual({ok, PreviousReport}, file:read_file(ReportPath)),
        Proper = component("proper", "1.5.0", [build, documentation, test]),
        write_graph(GraphPath, Proper),
        ok = file:write_file(TestPath, xml([Proper])),
        ok = file:write_file(RuntimePath, xml([component("proper", "1.5.0", [runtime])])),
        {1, _} = run(Args),
        assert_error(ReportPath),
        ok = file:write_file(RuntimePath, xml([])),
        ok = file:write_file(TestPath, xml([])),
        write_graph(GraphPath, (component("unsupported", "1.0.0", [build]))#{source => toolchain}),
        {2, _} = run(Args),
        assert_error(ReportPath),
        lists:foreach(
            fun({Name, C}) ->
                write_graph(GraphPath, C),
                {2, _} = run(Args),
                assert_error(ReportPath),
                {ok, UnsupportedBytes} = file:read_file(ReportPath),
                UnsupportedReport = json:decode(UnsupportedBytes),
                ?assertNotEqual(
                    nomatch,
                    binary:match(maps:get(<<"error">>, UnsupportedReport), Name)
                )
            end,
            [
                {
                    <<"opendsc">>,
                    (component("opendsc", "0.1.0", [build]))#{
                        source => {bundled, <<"release:opendsc">>}
                    }
                },
                {
                    <<"release-root-files">>,
                    (component("release-root-files", "0.1.0", [build]))#{
                        source => {bundled, <<"release:opendsc">>}
                    }
                }
            ]
        ),
        {2, _} = run(["audit", "--output", ReportPath, "--lock", "missing", "--resolved", "missing"]),
        assert_error(ReportPath),
        {2, ReadinessOutput} = run(["audit", "--output", ReportPath]),
        assert_error(ReportPath),
        {ok, ReadinessBytes} = file:read_file(ReportPath),
        Readiness = json:decode(ReadinessBytes),
        ?assertEqual(false, maps:get(<<"fixture">>, Readiness)),
        case maps:get(<<"source_revision">>, Readiness) of
            null ->
                ?assertNotEqual(nomatch, binary:match(ReadinessOutput, <<"source">>));
            Revision ->
                ?assertEqual(40, byte_size(Revision)),
                ?assertNotEqual(
                    nomatch,
                    binary:match(
                        ReadinessOutput,
                        <<"Complete release/tool inventory requires --release-dir">>
                    )
                )
        end
    after
        lists:foreach(
            fun(P) ->
                case file:delete(P) of
                    ok -> ok;
                    {error, enoent} -> ok
                end
            end,
            Paths
        ),
        ok = file:del_dir(Root),
        ?assertNot(filelib:is_dir(Root))
    end.

assert_error(Path) ->
    {ok, Bytes} = file:read_file(Path),
    Report = json:decode(Bytes),
    ?assertEqual(<<"error">>, maps:get(<<"outcome">>, Report)),
    ?assert(is_binary(maps:get(<<"error">>, Report))),
    ?assert(byte_size(maps:get(<<"error">>, Report)) > 0).

ambient_config(Root, Args, ReportPath) ->
    ConfigDir = filename:join(Root, "config"),
    ok = file:make_dir(ConfigDir),
    LockPath = filename:join(ConfigDir, "tooling.lock"),
    IgnorePath = filename:join(Root, "osv-scanner.toml"),
    try
        {ok, _} = file:copy("config/tooling.lock", LockPath),
        ok = file:write_file(
            IgnorePath,
            <<"[[IgnoredVulns]]\nid = \"GHSA-vq52-99r9-h5pw\"\nreason = \"Inert test only\"\n">>
        ),
        {Status, Output} = run(Args, [
            {cd, Root},
            {env, [{"REBAR_BASE_DIR", filename:absname(os:getenv("REBAR_BASE_DIR", "_build"))}]}
        ]),
        ?assertEqual({1, Output}, {Status, Output}),
        {ok, Bytes} = file:read_file(ReportPath),
        ?assertNotEqual(nomatch, binary:match(Bytes, <<"GHSA-vq52-99r9-h5pw">>))
    after
        lists:foreach(fun(P) -> ok = file:delete(P) end, [LockPath, IgnorePath]),
        ok = file:del_dir(ConfigDir),
        ?assertNot(filelib:is_dir(ConfigDir))
    end.

component(Name, Version, Groups) ->
    #{
        source => hex,
        name => list_to_binary(Name),
        version => list_to_binary(Version),
        integrity => <<"sha256:", (binary:copy(<<"1">>, 64))/binary>>,
        groups => Groups,
        shipped => false,
        dependencies => [],
        evidence => <<"inert audit test inventory">>
    }.

write_graph(Path, C) ->
    file:write_file(Path, io_lib:format("~tp.~n", [#{profile => test, components => [C]}])).

args(Graph, Runtime, Test, Report) ->
    [
        "audit",
        "--lock",
        Graph,
        "--resolved",
        Graph,
        "--native-runtime",
        Runtime,
        "--native-test",
        Test,
        "--output",
        Report
    ].

xml(Cs) ->
    iolist_to_binary([
        "<bom version=\"1\" xmlns=\"http://cyclonedx.org/schema/bom/1.4\"><components>",
        [
            begin
                N = maps:get(name, C),
                V = maps:get(version, C),
                [
                    "<component type=\"library\" bom-ref=\"",
                    N,
                    "\"><name>",
                    N,
                    "</name><version>",
                    V,
                    "</version><purl>pkg:hex/",
                    N,
                    "@",
                    V,
                    "</purl><hashes><hash alg=\"SHA-256\">",
                    binary:copy(<<"1">>, 64),
                    "</hash></hashes></component>"
                ]
            end
         || C <- Cs
        ],
        "</components><dependencies>",
        [["<dependency ref=\"", maps:get(name, C), "\"/>"] || C <- Cs],
        "</dependencies></bom>"
    ]).

run(Args) ->
    run(Args, []).

run(Args, Options) ->
    Exe = os:find_executable("escript"),
    Env = proplists:get_value(env, Options, []),
    Port = open_port({spawn_executable, Exe}, [
        binary,
        exit_status,
        stderr_to_stdout,
        use_stdio,
        {args, [filename:absname("scripts/dependencies.escript") | Args]},
        {env, [{"ERL_FLAGS", "+S 1:1 +A 0"} | Env]}
        | proplists:delete(env, Options)
    ]),
    collect(Port, <<>>, erlang:monotonic_time(millisecond) + 150000).

collect(Port, Output, Deadline) ->
    receive
        {Port, {data, Data}} -> collect(Port, <<Output/binary, Data/binary>>, Deadline);
        {Port, {exit_status, Status}} -> {Status, Output}
    after max(0, Deadline - erlang:monotonic_time(millisecond)) ->
        port_close(Port),
        error({audit_test_timeout, Output})
    end.

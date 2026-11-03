-module(opendsc_dependency_tests).
-include_lib("eunit/include/eunit.hrl").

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
        {ok, PreviousReport} = file:read_file(ReportPath),
        {2, LegacyOutput} = run(Args ++ ["--scanner", GraphPath]),
        ?assertNotEqual(nomatch, binary:match(LegacyOutput, <<"Unknown option --scanner">>)),
        ?assertEqual({ok, PreviousReport}, file:read_file(ReportPath)),
        ok = file:write_file(RuntimePath, xml([component("proper", "1.5.0", [runtime])])),
        {1, _} = run(Args),
        assert_error(ReportPath),
        write_graph(GraphPath, (component("unsupported", "1.0.0", [build]))#{source => toolchain}),
        {2, _} = run(Args),
        assert_error(ReportPath),
        {2, _} = run(["audit", "--output", ReportPath, "--lock", "missing", "--resolved", "missing"]),
        assert_error(ReportPath),
        {2, ReadinessOutput} = run(["audit", "--output", ReportPath]),
        assert_error(ReportPath),
        ?assertNotEqual(
            nomatch, binary:match(ReadinessOutput, <<"complete release/tool inventory">>)
        ),
        {ok, ReadinessBytes} = file:read_file(ReportPath),
        Readiness = json:decode(ReadinessBytes),
        ?assertEqual(false, maps:get(<<"fixture">>, Readiness)),
        ?assertEqual(40, byte_size(maps:get(<<"source_revision">>, Readiness)))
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
        ok = file:del_dir(Root)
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
            {cd, Root}, {env, [{"REBAR_BASE_DIR", filename:absname("_build")}]}
        ]),
        ?assertEqual({1, Output}, {Status, Output}),
        {ok, Bytes} = file:read_file(ReportPath),
        ?assertNotEqual(nomatch, binary:match(Bytes, <<"GHSA-vq52-99r9-h5pw">>))
    after
        lists:foreach(fun(P) -> ok = file:delete(P) end, [LockPath, IgnorePath]),
        ok = file:del_dir(ConfigDir)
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
        {env, [{"ERL_FLAGS", "+S 2:2 +A 1"} | Env]}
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

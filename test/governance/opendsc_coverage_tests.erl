-module(opendsc_coverage_tests).
-include_lib("eunit/include/eunit.hrl").

coverage_contracts_test_() ->
    {timeout, 180, fun coverage_contracts/0}.

coverage_source_layout_test() ->
    opendsc_config_test_support:with_fixture([], fun(Fixture) ->
        Root = maps:get(directory, Fixture),
        Script = filename:absname("scripts/check_coverage.escript"),
        Source = filename:join(Root, "opendsc_coverage_subject.erl"),
        {ok, Content} = file:read_file(Script),
        [_Header, Body] = binary:split(Content, <<"\n">>),
        SubjectSource = binary:replace(Body, <<"-mode(compile).">>, <<
            "-module(opendsc_coverage_subject).\n"
            "-export([source_modules/1, coverage_beam/2])."
        >>),
        ok = file:write_file(Source, SubjectSource),
        {ok, Subject, Beam} = compile:file(Source, [binary, return_errors, nowarn_unused_function]),
        {module, Subject} = code:load_binary(Subject, Source, Beam),
        try
            Config = filename:join(Root, "rebar.config"),
            ok = file:write_file(Config, <<"{cover_excl_mods, [excluded]}.\n">>),
            write_source(Root, "src", "legacy"),
            ?assertEqual({ok, [legacy]}, Subject:source_modules(Root)),
            write_source(Root, "apps/nf/opendsc/src", "platform"),
            write_source(Root, "apps/nf/opendsc_diameter/src", "diameter"),
            write_source(Root, "apps/nf/opendsc/src", "excluded"),
            Manifest = filename:join([Root, "apps", "nf", "opendsc", "src", "opendsc.app.src"]),
            ok = file:write_file(Manifest, <<>>),
            ?assertEqual({ok, [diameter, platform]}, Subject:source_modules(Root)),
            PlatformBeam = filename:join([
                Root, "test", "lib", "opendsc", "ebin", "platform.beam"
            ]),
            DiameterBeam = filename:join([
                Root, "test", "lib", "opendsc_diameter", "ebin", "diameter.beam"
            ]),
            ok = filelib:ensure_dir(PlatformBeam),
            ok = filelib:ensure_dir(DiameterBeam),
            ok = file:write_file(PlatformBeam, <<>>),
            ok = file:write_file(DiameterBeam, <<>>),
            ?assertEqual({ok, PlatformBeam}, Subject:coverage_beam(Root, platform)),
            ?assertEqual({ok, DiameterBeam}, Subject:coverage_beam(Root, diameter)),
            ?assertMatch({error, _}, Subject:coverage_beam(Root, absent)),
            Duplicate = filename:join([
                Root, "test", "lib", "opendsc_diameter", "ebin", "platform.beam"
            ]),
            ok = file:write_file(Duplicate, <<>>),
            ?assertMatch({error, _}, Subject:coverage_beam(Root, platform))
        after
            code:delete(Subject),
            code:purge(Subject)
        end
    end).

write_source(Root, Directory, Module) ->
    Path = filename:join([Root, Directory, Module ++ ".erl"]),
    ok = filelib:ensure_dir(Path),
    file:write_file(Path, <<>>).

coverage_contracts() ->
    {0, ExactOutput} = run_fixture("exact-80.term"),
    ?assertNotEqual(nomatch, binary:match(ExactOutput, <<"80.00%">>)),
    {1, BelowOutput} = run_fixture("below-80.term"),
    ?assertNotEqual(nomatch, binary:match(BelowOutput, <<"below 80%">>)),
    {1, MissingEunitOutput} = run_fixture("missing-eunit-export.term"),
    ?assertNotEqual(nomatch, binary:match(MissingEunitOutput, <<"EUnit">>)),
    {1, MissingCtOutput} = run_fixture("missing-ct-export.term"),
    ?assertNotEqual(nomatch, binary:match(MissingCtOutput, <<"Common Test">>)),
    {1, MissingModuleOutput} = run_fixture("missing-module-instrumentation.term"),
    ?assertNotEqual(nomatch, binary:match(MissingModuleOutput, <<"not instrumented">>)),
    fresh_export_contracts().

run_fixture(Name) ->
    Fixture = filename:absname(filename:join(["test", "fixtures", "coverage", Name])),
    run_script(["--fixture", Fixture], undefined).

fresh_export_contracts() ->
    MissingEunitRoot = temporary_root("missing-eunit"),
    try
        {0, _} = run_script(["begin"], MissingEunitRoot),
        {1, MissingEunit} = run_script(["check"], MissingEunitRoot),
        ?assertNotEqual(nomatch, binary:match(MissingEunit, <<"missing_coverage_export,eunit">>))
    after
        remove_tree(MissingEunitRoot),
        ?assertNot(filelib:is_dir(MissingEunitRoot))
    end,
    MissingCtRoot = temporary_root("missing-ct"),
    try
        {0, _} = run_script(["begin"], MissingCtRoot),
        write_export(MissingCtRoot, "eunit.coverdata"),
        {1, MissingCt} = run_script(["check"], MissingCtRoot),
        ?assertNotEqual(
            nomatch, binary:match(MissingCt, <<"missing_coverage_export,common_test">>)
        )
    after
        remove_tree(MissingCtRoot),
        ?assertNot(filelib:is_dir(MissingCtRoot))
    end,
    StaleRoot = temporary_root("stale-exports"),
    try
        write_export(StaleRoot, "eunit.coverdata"),
        write_export(StaleRoot, "ct.coverdata"),
        {0, _} = run_script(["begin"], StaleRoot),
        ?assertNot(filelib:is_file(filename:join([StaleRoot, "test", "cover", "eunit.coverdata"]))),
        ?assertNot(filelib:is_file(filename:join([StaleRoot, "test", "cover", "ct.coverdata"]))),
        {1, Stale} = run_script(["check"], StaleRoot),
        ?assertNotEqual(nomatch, binary:match(Stale, <<"missing_coverage_export,eunit">>))
    after
        remove_tree(StaleRoot),
        ?assertNot(filelib:is_dir(StaleRoot))
    end,
    EmptyRoot = temporary_root("empty-export"),
    try
        {0, _} = run_script(["begin"], EmptyRoot),
        EmptyExport = filename:join([EmptyRoot, "test", "cover", "eunit.coverdata"]),
        ok = file:write_file(EmptyExport, <<>>),
        {1, EmptyOutput} = run_script(["check"], EmptyRoot),
        ?assertNotEqual(nomatch, binary:match(EmptyOutput, <<"invalid_coverage_export,eunit">>))
    after
        remove_tree(EmptyRoot),
        ?assertNot(filelib:is_dir(EmptyRoot))
    end.

run_script(Args, BaseDir) ->
    Executable = os:find_executable("escript"),
    Script = filename:absname("scripts/check_coverage.escript"),
    BaseEnv =
        case BaseDir of
            undefined -> [];
            _ -> [{"REBAR_BASE_DIR", filename:absname(BaseDir)}]
        end,
    Env = [{"ERL_FLAGS", "+S 1:1 +A 0"} | BaseEnv],
    Port = open_port({spawn_executable, Executable}, [
        binary,
        exit_status,
        stderr_to_stdout,
        use_stdio,
        {args, [Script | Args]},
        {env, Env}
    ]),
    collect(Port, <<>>, erlang:monotonic_time(millisecond) + 60000).

write_export(BaseDir, Name) ->
    Path = filename:join([BaseDir, "test", "cover", Name]),
    ok = filelib:ensure_dir(Path),
    ok = file:write_file(Path, <<"fixture coverage data">>).

temporary_root(Suffix) ->
    filename:absname(
        filename:join([
            "_build",
            "coverage-contracts",
            Suffix ++ "-" ++ os:getpid() ++ "-" ++
                integer_to_list(erlang:unique_integer([positive]))
        ])
    ).

remove_tree(Path) ->
    case file:list_dir(Path) of
        {ok, Names} ->
            lists:foreach(
                fun(Name) ->
                    Child = filename:join(Path, Name),
                    case filelib:is_dir(Child) of
                        true -> remove_tree(Child);
                        false -> ok = file:delete(Child)
                    end
                end,
                Names
            ),
            ok = file:del_dir(Path);
        {error, enoent} ->
            ok
    end.

collect(Port, Output, Deadline) ->
    receive
        {Port, {data, Data}} ->
            collect(Port, <<Output/binary, Data/binary>>, Deadline);
        {Port, {exit_status, Status}} ->
            {Status, Output}
    after max(0, Deadline - erlang:monotonic_time(millisecond)) ->
        port_close(Port),
        error({coverage_test_timeout, Output})
    end.

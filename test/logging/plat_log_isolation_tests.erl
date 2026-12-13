-module(plat_log_isolation_tests).
-include_lib("eunit/include/eunit.hrl").

isolated_owner_test_() ->
    {timeout, 120, fun isolated_owner/0}.

isolated_owner() ->
    Repo = opendsc_config_test_support:repository_root(),
    Fixture = filename:join([Repo, "test_apps", "plat_log_synthetic"]),
    Config = filename:join(Fixture, "rebar.config"),
    ?assert(filelib:is_regular(Config)),
    Base =
        case os:getenv("REBAR_BASE_DIR") of
            false -> filename:join(Repo, "_build");
            Path -> filename:absname(Path, Repo)
        end,
    FixtureBuild = filename:join(Base, "plat-log-synthetic"),
    Env = [
        {"REBAR_BASE_DIR", FixtureBuild},
        {"ERL_LIBS", false},
        {"ERL_AFLAGS", false},
        {"ERL_ZFLAGS", false}
    ],
    Rebar = os:find_executable("rebar3"),
    ?assert(is_list(Rebar)),
    {BuildStatus, BuildOutput} = run(Rebar, ["release"], Fixture, Env),
    ?assertEqual({0, <<>>}, {BuildStatus, failure_output(BuildStatus, BuildOutput)}),
    Release = filename:join([FixtureBuild, "default", "rel", "plat_log_synthetic"]),
    ?assertEqual([], filelib:wildcard(filename:join([Release, "lib", "opendsc*"]))),
    ?assertEqual([], filelib:wildcard(filename:join([Release, "lib", "diameter-*"]))),
    [Erl] = filelib:wildcard(filename:join([Release, "erts-*", "bin", "erl"])),
    Boot = filename:join([Release, "releases", "1.0.0", "start"]),
    {Status, Output} = run(
        Erl,
        ["-boot", Boot, "-noshell", "-eval", "plat_log_synthetic:run(), halt(0)."],
        Release,
        Env
    ),
    ?assertEqual({0, <<>>}, {Status, failure_output(Status, Output)}),
    ?assertMatch(
        #{
            <<"owner">> := <<"orchard">>,
            <<"event">> := #{
                <<"event">> := <<"orchard.harvest">>,
                <<"visible">> := <<"synthetic">>,
                <<"secret">> := <<"98xxxxxxx">>
            },
            <<"invalid">> := true,
            <<"conflict">> := true,
            <<"isolated">> := true
        },
        json:decode(string:trim(Output))
    ),
    ?assertEqual(nomatch, binary:match(Output, <<"987654321">>)).

failure_output(0, _) -> <<>>;
failure_output(_, Output) -> Output.

run(Executable, Arguments, Directory, Env) ->
    Port = open_port({spawn_executable, Executable}, [
        binary,
        exit_status,
        use_stdio,
        stderr_to_stdout,
        {cd, Directory},
        {env, Env},
        {args, Arguments}
    ]),
    collect(Port, <<>>).

collect(Port, Acc) ->
    receive
        {Port, {data, Data}} -> collect(Port, <<Acc/binary, Data/binary>>);
        {Port, {exit_status, Status}} -> {Status, Acc}
    after 100000 ->
        port_close(Port),
        error({isolated_runtime_timeout, Acc})
    end.

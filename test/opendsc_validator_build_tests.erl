-module(opendsc_validator_build_tests).
-include_lib("eunit/include/eunit.hrl").

recipe_test_() ->
    {timeout, 30, fun recipe/0}.

recipe() ->
    Base =
        case os:getenv("REBAR_BASE_DIR") of
            false -> "_build";
            Value -> Value
        end,
    Root = filename:join(Base, "validator-recipe-" ++ os:getpid()),
    Source = filename:join(Root, "opendsc_validator_recipe.erl"),
    ok = filelib:ensure_dir(Source),
    try
        {ok, Script} = file:read_file("scripts/build_validator.escript"),
        [_, Body] = binary:split(Script, <<"\n">>),
        ModuleBody = binary:replace(Body, <<"-mode(compile).">>, <<
            "-module(opendsc_validator_recipe).\n"
            "-export([options/1,recipe_file/0,build/1,restore_args/4,publish_args/4,run/4])."
        >>),
        Subject = binary:replace(
            ModuleBody,
            <<"escript:script_name()">>,
            <<"filename:absname(\"scripts/build_validator.escript\")">>,
            [global]
        ),
        ok = file:write_file(Source, Subject),
        {ok, M, Beam} = compile:file(Source, [binary, return_errors, nowarn_unused_function]),
        {module, M} = code:load_binary(M, Source, Beam),
        try
            {Config, _} = M:recipe_file(),
            ?assertEqual(
                "b3cfa4b0edc356dad07e0b6e7ab6da0a94af0246",
                maps:get(revision, Config)
            ),
            ?assertEqual("10.0.403", maps:get(sdk, Config)),
            {ok, [Tooling]} = file:consult("config/tooling.lock"),
            Validator = maps:get(validator, Tooling),
            ?assertEqual(maps:get(revision, Config), maps:get(source_revision, Validator)),
            ?assertEqual(maps:get(version, Config), maps:get(version, Validator)),
            lists:foreach(
                fun(Runtime) ->
                    Options = M:options([
                        "--sdk-archive", "sdk.archive", "--work", Root, "--runtime", Runtime
                    ]),
                    ?assertEqual(Runtime, maps:get(runtime, Options)),
                    Lock = maps:get(Runtime, maps:get(locks, Config)),
                    {ok, LockBytes} = file:read_file(filename:join("config", maps:get(path, Lock))),
                    ?assertEqual(
                        list_to_binary(maps:get(sha256, Lock)),
                        binary:encode_hex(crypto:hash(sha256, LockBytes), lowercase)
                    ),
                    Restore = M:restore_args(
                        "project.csproj", Runtime, "packages.lock.json", Config
                    ),
                    ?assert(lists:member("-p:RestoreLockedMode=true", Restore)),
                    ?assert(lists:member("--source", Restore)),
                    ?assert(lists:member("https://api.nuget.org/v3/index.json", Restore)),
                    Publish = M:publish_args("project.csproj", Runtime, Root, Config),
                    ?assert(lists:member("--no-restore", Publish)),
                    ?assert(lists:member("-p:Deterministic=true", Publish)),
                    ?assert(lists:member("-p:ContinuousIntegrationBuild=true", Publish)),
                    ?assert(lists:member("-p:UseSharedCompilation=false", Publish)),
                    ?assert(lists:member("-p:RuntimeFrameworkVersion=10.0.14", Publish))
                end,
                ["win-x64", "linux-x64"]
            ),
            HostRuntime =
                case os:type() of
                    {win32, _} -> "win-x64";
                    {unix, linux} -> "linux-x64"
                end,
            BadArchive = M:options([
                "--sdk-archive",
                Source,
                "--work",
                filename:join(Root, "not-created"),
                "--runtime",
                HostRuntime
            ]),
            ?assertThrow(
                {validator_build_error, <<"Validator SDK archive digest mismatch">>},
                M:build(BadArchive)
            ),
            ?assertNot(filelib:is_dir(filename:join(Root, "not-created"))),
            ?assertThrow(
                {validator_build_error, <<"Validator work directory must not already exist">>},
                M:build(BadArchive#{work => Root})
            ),
            Erl = os:find_executable("erl"),
            ?assertNotEqual(false, Erl),
            ?assertEqual(
                <<"port-ok">>,
                M:run(Erl, ["-noshell", "-eval", "io:put_chars(\"port-ok\"),halt()."], Root, [])
            ),
            ?assertThrow(
                {validator_build_error, _},
                M:run(
                    Erl, ["-noshell", "-eval", "io:put_chars(\"failed-child\"),halt(7)."], Root, []
                )
            ),
            lists:foreach(
                fun(Args) ->
                    ?assertThrow({validator_build_error, _}, M:options(Args))
                end,
                [
                    [],
                    ["--sdk-archive", "sdk.archive"],
                    ["--unknown", "value"],
                    [
                        "--sdk-archive",
                        "a",
                        "--sdk-archive",
                        "b",
                        "--runtime",
                        "linux-x64",
                        "--work",
                        Root
                    ],
                    ["--sdk-archive", "a", "--runtime", "linux-arm64", "--work", Root],
                    ["--sdk", "dotnet", "--runtime", "win-x64", "--work", Root]
                ]
            )
        after
            code:delete(M),
            code:purge(M)
        end
    after
        case file:delete(Source) of
            ok -> ok;
            {error, enoent} -> ok
        end,
        ok = file:del_dir(Root)
    end.

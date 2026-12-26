-module(opendsc_catalogue_tests).
-include_lib("eunit/include/eunit.hrl").

catalogue_unavailable_formatter_baseline_test() ->
    {ok, #{staging := Staging, events := Events}} = necto_core_log:registered_snapshot(),
    ?assert(necto_core_log:registered()),
    ?assert(lists:member(reason, necto_core_log:allowed_fields())),
    ?assertEqual(warning, necto_core_log:level(<<"diameter.peer.down">>, #{})),
    ?assertEqual(info, necto_core_log:level(<<"unknown.synthetic">>, #{})),
    try
        ok = necto_core_log:clear_table(),
        ?assertNot(necto_core_log:registered()),
        ?assertEqual({error, not_registered}, necto_core_log:registered_snapshot()),
        ?assertError(catalogue_not_registered, necto_core_log:allowed_fields()),
        Secret = <<"synthetic-private-report">>,
        Bytes = iolist_to_binary(
            necto_json_formatter:format(
                #{
                    level => error,
                    msg => {report, #{event => <<"unsafe">>, payload => Secret}},
                    meta => #{time => 123456}
                },
                #{}
            )
        ),
        Parsed = json:decode(Bytes),
        ?assertEqual(<<"1970-01-01T00:00:00.123456Z">>, maps:get(<<"ts">>, Parsed)),
        ?assertEqual(<<"runtime.report">>, maps:get(<<"event">>, Parsed)),
        ?assertEqual(
            <<"catalogue_unavailable">>,
            maps:get(<<"category">>, maps:get(<<"reason">>, Parsed))
        ),
        ?assertEqual(nomatch, binary:match(Bytes, Secret))
    after
        ok = necto_core_log:publish_table(Staging, Events)
    end.

manifest_provider_fallback_warning_test_() ->
    {timeout, 30, fun manifest_provider_fallback_warning/0}.

test_manifest_provider_replacement_test() ->
    necto_test_manifest_provider:with_provider(fun() ->
        ?assertEqual(
            necto_test_config_provider,
            necto_config_provider:configured_provider()
        )
    end),
    Erl = os:find_executable("erl"),
    ?assert(Erl =/= false),
    CoreEbin = filename:dirname(code:which(necto_config_provider)),
    SupportEbin = filename:dirname(code:which(necto_test_manifest_provider)),
    Eval =
        "application:set_env(necto_core, test_manifest_provider, necto_test_manifest_provider),"
        "necto_test_manifest_provider:assert_dra_modules_unloaded(), halt(0).",
    {0, _} = run(
        Erl,
        ["-noshell", "-pa", CoreEbin, "-pa", SupportEbin, "-eval", Eval]
    ).

manifest_provider_fallback_warning() ->
    Application = opendsc_manifest_missing_test_app,
    HandlerId = necto_manifest_provider_fallback_test,
    ok = logger:add_handler(HandlerId, necto_test_log_handler, #{owner => self()}),
    try
        with_application_env(
            Application,
            config_provider,
            legacy_config_provider,
            fun() ->
                ?assertEqual(
                    legacy_config_provider,
                    necto_manifest_provider:provider(
                        Application,
                        <<"config_provider">>,
                        config_provider,
                        default_config_provider
                    )
                ),
                receive
                    {necto_test_log_event, #{level := warning, meta := Metadata}} ->
                        ?assertEqual(Application, maps:get(application, Metadata)),
                        ?assertEqual(config_provider, maps:get(environment_key, Metadata)),
                        ?assertEqual(
                            legacy_application_environment,
                            maps:get(reason, Metadata)
                        )
                after 1000 ->
                    ?assert(false)
                end
            end
        )
    after
        ok = logger:remove_handler(HandlerId)
    end.

configuration_catalogue_contract_test_() ->
    {timeout, 120, fun() ->
        Escripter = os:find_executable("escript"),
        Script = filename:absname("scripts/gen_catalogues.escript"),
        {0, Events} = run(Escripter, [Script, "--print"]),
        {0, Alarms} = run(Escripter, [Script, "--alarms", "--print"]),
        lists:foreach(
            fun(Name) -> ?assertNotEqual(nomatch, binary:match(Events, Name), Name) end,
            [
                <<"backend.answered">>,
                <<"backend.deadline_exceeded">>,
                <<"backend.duplicate.evicted">>,
                <<"backend.duplicate.joined">>,
                <<"backend.duplicate.replayed">>,
                <<"backend.duplicate.store_full">>,
                <<"backend.failed">>,
                <<"backend.request.delivered">>,
                <<"backend.request.sent">>,
                <<"config.applied">>,
                <<"config.rejected">>,
                <<"config.apply_failed">>,
                <<"config.persisted">>,
                <<"config.persistence_failed">>,
                <<"config.loaded_last_known_good">>,
                <<"config.migrated">>
            ]
        ),
        lists:foreach(
            fun(Type) -> ?assertNotEqual(nomatch, binary:match(Alarms, Type), Type) end,
            [
                <<"backend_failing">>,
                <<"configuration_persistence_failed">>,
                <<"configuration_last_known_good">>
            ]
        )
    end}.

readme_repository_root_test_() ->
    {timeout, 30, fun() ->
        with_readme_fixture(fun(Root, _ReadmePath) ->
            Script = filename:absname("scripts/check_readme.escript"),
            NestedScript = filename:join([Root, "tools", "scripts", "check_readme.escript"]),
            ok = copy_file(Script, NestedScript),
            Elsewhere = filename:join(Root, "unrelated"),
            ok = file:make_dir(Elsewhere),
            {0, Output} = run_at(
                os:find_executable("escript"), [NestedScript, "--check"], Elsewhere
            ),
            ?assertMatch({_, _}, binary:match(Output, <<"relative links are valid">>))
        end)
    end}.

readme_structure_test() ->
    {ok, Readme} = file:read_file("README.md"),
    Headings = [
        <<"## Layout">>,
        <<"## Build and test">>,
        <<"## First network function">>,
        <<"## Documentation">>,
        <<"## Contributing, security and license">>
    ],
    ?assertEqual(Headings, section_headings(Readme)),
    ?assertMatch({_, _}, binary:match(Readme, <<"**CI:**">>)),
    ?assertMatch({_, _}, binary:match(Readme, <<"# NectoCore\n">>)),
    ?assertMatch({_, _}, binary:match(Readme, <<"actions/workflows/fast.yml/badge.svg">>)),
    ?assertMatch({_, _}, binary:match(Readme, <<"](docs/design.md)">>)),
    ?assertMatch({_, _}, binary:match(Readme, <<"](docs/start-plan.md)">>)).

readme_explicit_root_test_() ->
    {timeout, 30, fun() ->
        with_readme_fixture(fun(Root, _ReadmePath) ->
            Script = filename:absname("scripts/check_readme.escript"),
            Escripter = os:find_executable("escript"),
            Elsewhere = filename:join(Root, "unrelated"),
            ok = file:make_dir(Elsewhere),
            {0, _} = run_at(Escripter, [Script, "--check", "--root", Root], Elsewhere),
            ok = file:delete(filename:join([Root, "docs", "design.md"])),
            {1, Output} = run_at(Escripter, [Script, "--check", "--root", Root], Elsewhere),
            ?assertMatch(
                {_, _},
                binary:match(Output, <<"Relative link does not point to a file: docs/design.md">>)
            )
        end)
    end}.

readme_check_contract_test_() ->
    {timeout, 180, fun readme_check_contract/0}.

readme_check_contract() ->
    Escripter = os:find_executable("escript"),
    ?assert(Escripter =/= false),
    Script = filename:absname(filename:join(["scripts", "check_readme.escript"])),
    with_readme_fixture(fun(Root, ReadmePath) ->
        {0, _} = run(Escripter, [Script, "--check", "--root", Root]),
        lists:foreach(
            fun({Search, Replacement, Expected}) ->
                ok = copy_file("README.md", ReadmePath),
                mutate_file(ReadmePath, Search, Replacement),
                {1, Output} = run(Escripter, [Script, "--check", "--root", Root]),
                ?assertMatch({_, _}, binary:match(Output, Expected))
            end,
            [
                {<<"# NectoCore">>, <<"# Other">>, <<"title">>},
                {<<"fast.yml/badge.svg">>, <<"other.yml/badge.svg">>, <<"CI badge">>},
                {<<"## Contributing, security and license">>, <<"## Contributing">>,
                    <<"licence section">>},
                {<<"](docs/design.md)">>, <<"](docs/missing.md)">>, <<"Relative link">>},
                {<<"](docs/design.md)">>, <<"][design]\n\n[design]: docs/missing.md">>,
                    <<"Relative link">>},
                {<<"](docs/design.md)">>, <<"] <a href=\"docs/missing.md\">design</a>">>,
                    <<"Relative link">>},
                {<<"](docs/design.md)">>, <<"] <img src='docs/missing.md'>">>, <<"Relative link">>}
            ]
        ),
        ok = copy_file("README.md", ReadmePath),
        mutate_file(
            ReadmePath,
            <<"](docs/design.md)">>,
            <<
                "](docs/design.md?view=1#overview)\n\n"
                "[encoded](docs/design%20copy.md)\n"
                "[reference][design]\n\n[design]: docs/design.md\n"
                "<a href=\"docs/design.md\">design</a>\n"
                "<img src='docs/design.md'>\n"
                "<!-- [ignored](missing-comment.md) -->\n"
                "`[ignored](missing-inline.md)`\n"
                "```\n[ignored](missing-fence.md)\n```\n"
            >>
        ),
        {0, _} = run(Escripter, [Script, "--check", "--root", Root])
    end).

with_readme_fixture(Test) ->
    Base =
        case os:getenv("REBAR_BASE_DIR") of
            false -> "_build";
            Value -> Value
        end,
    Root = filename:absname(
        filename:join([
            Base,
            "readme-contract",
            os:getpid() ++ "-" ++ integer_to_list(erlang:unique_integer([positive]))
        ])
    ),
    ReadmePath = filename:join(Root, "README.md"),
    ok = filelib:ensure_dir(ReadmePath),
    try
        ok = copy_file("README.md", ReadmePath),
        ok = file:write_file(filename:join(Root, "rebar.config"), <<>>),
        lists:foreach(
            fun(Relative) ->
                ok = copy_file(Relative, filename:join(Root, Relative))
            end,
            [
                "docs/installation.md",
                "docs/design.md",
                "docs/start-plan.md",
                "docs/ledger.md",
                ".specify/memory/constitution.md",
                "LICENSE",
                "CONTRIBUTING.md",
                "CODE_OF_CONDUCT.md",
                "SECURITY.md",
                "CHANGELOG.md"
            ]
        ),
        ok = copy_file("docs/design.md", filename:join([Root, "docs", "design copy.md"])),
        Test(Root, ReadmePath)
    after
        remove_tree(Root),
        ?assertNot(filelib:is_dir(Root))
    end.

generated_catalogue_contract_test_() ->
    {timeout, 600, fun generated_catalogue_contract/0}.

alarm_catalogue_contract_test_() ->
    {timeout, 600, fun alarm_catalogue_contract/0}.

alarm_catalogue_contract() ->
    Escripter = os:find_executable("escript"),
    Git = os:find_executable("git"),
    Script = filename:absname(filename:join(["scripts", "gen_catalogues.escript"])),
    {0, Expected} = run(Escripter, [Script, "--alarms", "--print"]),
    Base =
        case os:getenv("REBAR_BASE_DIR") of
            false -> "_build";
            Value -> Value
        end,
    Root = filename:absname(
        filename:join([
            Base,
            "alarm-catalogue-contract",
            os:getpid() ++ "-" ++ integer_to_list(erlang:unique_integer([positive]))
        ])
    ),
    Output = filename:join([Root, "docs", "operations", "alarms.md"]),
    ok = filelib:ensure_dir(Output),
    try
        {0, _} = run(Git, ["-C", Root, "init", "--quiet"]),
        {0, _} = run(Escripter, [Script, "--alarms", "--root", Root]),
        {ok, Expected} = file:read_file(Output),
        {1, _} = run(Escripter, [Script, "--alarms", "--check", "--root", Root]),
        {0, _} = run(Git, ["-C", Root, "add", "docs/operations/alarms.md"]),
        {0, _} = run(Escripter, [Script, "--alarms", "--check", "--root", Root]),
        ok = file:write_file(Output, <<Expected/binary, "stale\n">>),
        {1, _} = run(Escripter, [Script, "--alarms", "--check", "--root", Root]),
        ok = file:delete(Output),
        {1, _} = run(Escripter, [Script, "--alarms", "--check", "--root", Root])
    after
        remove_tree(Root),
        ?assertNot(filelib:is_dir(Root))
    end.

generated_catalogue_contract() ->
    Escripter = os:find_executable("escript"),
    Git = os:find_executable("git"),
    ?assert(Escripter =/= false),
    ?assert(Git =/= false),
    Script = filename:absname(filename:join(["scripts", "gen_catalogues.escript"])),
    {0, Expected} = run(Escripter, [Script, "--print"]),
    {0, Expected} = run(Escripter, [Script, "--print"]),
    Base =
        case os:getenv("REBAR_BASE_DIR") of
            false -> "_build";
            Value -> Value
        end,
    Root = filename:absname(
        filename:join([
            Base,
            "catalogue-contract",
            os:getpid() ++ "-" ++ integer_to_list(erlang:unique_integer([positive]))
        ])
    ),
    Output = filename:join([Root, "docs", "operations", "log-events.md"]),
    ok = filelib:ensure_dir(Output),
    try
        {0, _} = run(Git, ["-C", Root, "init", "--quiet"]),
        {0, _} = run(Escripter, [Script, "--root", Root]),
        {ok, Expected} = file:read_file(Output),
        {1, _} = run(Escripter, [Script, "--check", "--root", Root]),
        {0, _} = run(Git, ["-C", Root, "add", "docs/operations/log-events.md"]),
        {0, _} = run(Escripter, [Script, "--check", "--root", Root]),
        Stale = <<Expected/binary, "stale\n">>,
        ok = file:write_file(Output, Stale),
        {1, _} = run(Escripter, [Script, "--check", "--root", Root]),
        {ok, Stale} = file:read_file(Output),
        {0, _} = run(Escripter, [Script, "--root", Root]),
        {0, _} = run(Escripter, [Script, "--check", "--root", Root]),
        ok = file:delete(Output),
        {1, _} = run(Escripter, [Script, "--check", "--root", Root]),
        ?assertNot(filelib:is_file(Output)),
        {0, _} = run(Escripter, [Script, "--root", Root]),
        {0, _} = run(Git, ["-C", Root, "rm", "--cached", "--quiet", "docs/operations/log-events.md"]),
        {1, _} = run(Escripter, [Script, "--check", "--root", Root])
    after
        remove_tree(Root),
        ?assertNot(filelib:is_dir(Root))
    end.

missing_row_test() ->
    ?assertEqual(
        [{<<"F1">>, <<"Planned">>}, {<<"F3">>, <<"Planned">>}],
        parse_feature_table(
            <<"## Status\n| F1 | Peer connectivity | Planned |\n",
                "| F3 | Routing | Planned |\n## Other\n">>,
            <<"## Status">>,
            3
        )
    ).

duplicate_row_test() ->
    ?assertError(
        {duplicate_feature_ids, [<<"F1">>]},
        unique_feature_rows([{<<"F1">>, <<"Planned">>}, {<<"F1">>, <<"Done">>}])
    ).

malformed_row_test() ->
    ?assertError(
        {malformed_feature_row, _},
        parse_feature_table(
            <<"## Status\n| F1 | Missing status |\n">>,
            <<"## Status">>,
            3
        )
    ),
    ?assertError(
        {malformed_feature_row, _},
        parse_feature_table(
            <<"## Status\n| F0 | Invalid identifier | Planned |\n">>,
            <<"## Status">>,
            3
        )
    ).

parse_feature_table(Content, Heading, ColumnCount) ->
    Sections = binary:split(Content, Heading, [global]),
    case Sections of
        [_Before, Section0 | _] ->
            Section =
                case binary:split(Section0, <<"\n## ">>) of
                    [Body, _Next] -> Body;
                    [Body] -> Body
                end,
            Lines = binary:split(Section, <<"\n">>, [global]),
            Rows = [
                parse_feature_row(Line, ColumnCount)
             || Line <- Lines,
                re:run(Line, <<"^\\s*\\|\\s*F">>) =/= nomatch
            ],
            unique_feature_rows(Rows);
        _ ->
            error({missing_feature_table, Heading})
    end.

section_headings(Content) ->
    [
        string:trim(Line)
     || Line <- binary:split(Content, <<"\n">>, [global]),
        re:run(Line, <<"^##\\s+">>) =/= nomatch
    ].

parse_feature_row(Line, ColumnCount) ->
    case binary:split(Line, <<"|">>, [global]) of
        [<<>> | Fields0] when length(Fields0) =:= ColumnCount + 1 ->
            Fields = lists:sublist(Fields0, ColumnCount),
            [Id0 | Tail] = Fields,
            Status0 = lists:last(Tail),
            Id = string:trim(Id0),
            Status = string:trim(Status0),
            NonEmpty = lists:all(fun(Field) -> string:trim(Field) =/= <<>> end, Tail),
            case
                re:run(Id, <<"^F[1-9][0-9]*$">>) =/= nomatch andalso
                    NonEmpty andalso Status =/= <<>>
            of
                true -> {Id, Status};
                false -> error({malformed_feature_row, Line})
            end;
        _ ->
            error({malformed_feature_row, Line})
    end.

unique_feature_rows(Rows) ->
    Ids = [Id || {Id, _Status} <- Rows],
    case length(Ids) =:= length(lists:usort(Ids)) of
        true ->
            Rows;
        false ->
            Duplicates = [Id || Id <- lists:usort(Ids), count(Id, Ids) > 1],
            error({duplicate_feature_ids, Duplicates})
    end.

copy_file(Source, Destination) ->
    {ok, Bytes} = file:read_file(Source),
    ok = filelib:ensure_dir(Destination),
    file:write_file(Destination, Bytes).

mutate_file(Path, Search, Replacement) ->
    {ok, Bytes} = file:read_file(Path),
    true = binary:match(Bytes, Search) =/= nomatch,
    file:write_file(Path, binary:replace(Bytes, Search, Replacement)).

count(Value, Values) ->
    length([ok || Item <- Values, Item =:= Value]).

run(Executable, Arguments) ->
    {ok, Directory} = file:get_cwd(),
    run_at(Executable, Arguments, Directory).

run_at(Executable, Arguments, Directory) ->
    run_attempt(Executable, Arguments, Directory, 2).

run_attempt(Executable, Arguments, Directory, Retries) ->
    Port = open_port({spawn_executable, Executable}, [
        binary,
        exit_status,
        use_stdio,
        stderr_to_stdout,
        {cd, Directory},
        {env, [{"ERL_FLAGS", "+S 1:1 +A 0"}]},
        {args, Arguments}
    ]),
    Result = collect(Port, []),
    case {os:type(), Result, Retries} of
        {{win32, _}, {-1073741502, _}, Remaining} when Remaining > 0 ->
            io:format(
                standard_error,
                "Retrying catalogue command after Windows process initialization failure (~B retries remain)~n",
                [Remaining]
            ),
            timer:sleep(1000),
            run_attempt(Executable, Arguments, Directory, Remaining - 1);
        _ ->
            Result
    end.

collect(Port, Acc) ->
    receive
        {Port, {data, Data}} ->
            collect(Port, [Data | Acc]);
        {Port, {exit_status, Status}} ->
            {Status, iolist_to_binary(lists:reverse(Acc))}
    after 300000 ->
        port_close(Port),
        error(command_timeout)
    end.

remove_tree(Path) ->
    case file:list_dir(Path) of
        {ok, Names} ->
            lists:foreach(
                fun(Name) ->
                    Child = filename:join(Path, Name),
                    case filelib:is_dir(Child) of
                        true -> remove_tree(Child);
                        false -> delete_test_file(Child)
                    end
                end,
                Names
            ),
            ok = file:del_dir(Path);
        {error, enoent} ->
            ok
    end.

delete_test_file(Path) ->
    case file:delete(Path) of
        ok ->
            ok;
        {error, eacces} ->
            ok = file:change_mode(Path, 8#666),
            ok = file:delete(Path);
        {error, Reason} ->
            error({test_cleanup_failed, Path, Reason})
    end.

with_application_env(Application, Key, Value, Fun) ->
    Previous = application:get_env(Application, Key),
    ok = application:set_env(Application, Key, Value),
    try
        Fun()
    after
        case Previous of
            {ok, PreviousValue} -> ok = application:set_env(Application, Key, PreviousValue);
            undefined -> ok = application:unset_env(Application, Key)
        end
    end.

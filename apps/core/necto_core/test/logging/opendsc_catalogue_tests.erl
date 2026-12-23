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
        Bytes = iolist_to_binary(necto_json_formatter:format(
            #{
                level => error,
                msg => {report, #{event => <<"unsafe">>, payload => Secret}},
                meta => #{time => 123456}
            },
            #{}
        )),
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

roadmap_coverage_test() ->
    {ok, Readme} = file:read_file("README.md"),
    {ok, Plan} = file:read_file("docs/project-plan.md"),
    ReadmeRows = parse_feature_table(Readme, <<"## Status">>, 3),
    PlanRows = parse_feature_table(Plan, <<"## 7. Roadmap">>, 5),
    Expected = [list_to_binary("F" ++ integer_to_list(N)) || N <- lists:seq(1, 26)],
    ?assertEqual(Expected, [Id || {Id, _Status} <- ReadmeRows]),
    ?assertEqual(Expected, [Id || {Id, _Status} <- PlanRows]),
    ?assertEqual(PlanRows, ReadmeRows).

readme_structure_test() ->
    {ok, Readme} = file:read_file("README.md"),
    Headings = [
        <<"## What OpenDSC is">>,
        <<"## Status">>,
        <<"## Capabilities">>,
        <<"## Requirements">>,
        <<"## Quick start">>,
        <<"## Configuration">>,
        <<"## Documentation">>,
        <<"## Standards">>,
        <<"## Project layout">>,
        <<"## Contributing, security and license">>
    ],
    ?assertEqual(Headings, section_headings(Readme)),
    ?assertMatch({_, _}, binary:match(Readme, <<"**CI:**">>)),
    ?assertMatch({_, _}, binary:match(Readme, <<"**Combined core coverage:**">>)),
    ?assertMatch({_, _}, binary:match(Readme, <<"**Learning project.**">>)),
    ?assertMatch({_, _}, binary:match(Readme, <<"T051">>)),
    ?assertMatch({_, _}, binary:match(Readme, <<"Nothing is released yet.">>)).

current_increment_status_test() ->
    {ok, Readme} = file:read_file("README.md"),
    Rows = parse_feature_table(Readme, <<"## Status">>, 3),
    ?assertEqual(
        <<"Implemented locally; local acceptance and external TCP F1 cases passed">>,
        proplists:get_value(<<"F1">>, Rows)
    ),
    ?assertEqual(<<"In progress; acceptance gates open">>, proplists:get_value(<<"F2">>, Rows)),
    ?assertEqual(
        <<"Implemented locally; F3 acceptance verified">>,
        proplists:get_value(<<"F3">>, Rows)
    ),
    ?assertMatch(
        {_, _}, binary:match(Readme, <<"local acceptance, including T051, passed on Linux">>)
    ),
    ?assertMatch({_, _}, binary:match(Readme, <<"does not establish">>)),
    ?assertMatch({_, _}, binary:match(Readme, <<"production deployment acceptance">>)).

readme_check_contract_test_() ->
    {timeout, 180, fun readme_check_contract/0}.

readme_check_contract() ->
    Escripter = os:find_executable("escript"),
    ?assert(Escripter =/= false),
    Script = filename:absname(filename:join(["scripts", "check_readme.escript"])),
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
    PlanPath = filename:join([Root, "docs", "project-plan.md"]),
    ChangelogPath = filename:join(Root, "CHANGELOG.md"),
    ok = filelib:ensure_dir(PlanPath),
    try
        ok = copy_file("README.md", ReadmePath),
        ok = copy_file(filename:join(["docs", "project-plan.md"]), PlanPath),
        ok = copy_file("CHANGELOG.md", ChangelogPath),
        lists:foreach(
            fun(Relative) ->
                ok = copy_file(Relative, filename:join(Root, Relative))
            end,
            [
                filename:join(["docs", "installation.md"]),
                filename:join(["docs", "architecture.md"]),
                filename:join(["docs", "backends.md"]),
                filename:join(["docs", "operations", "lifecycle.md"]),
                filename:join(["docs", "operations", "troubleshooting.md"]),
                filename:join(["docs", "operations", "log-events.md"]),
                filename:join(["docs", "operations", "alarms.md"]),
                filename:join(["docs", "operations", "monitoring.md"]),
                filename:join(["docs", "api", "README.md"]),
                filename:join(["docs", "interop", "README.md"]),
                filename:join(["docs", "development", "architecture.md"]),
                filename:join(["docs", "development", "coding-guidelines.md"]),
                filename:join(["docs", "development", "module-design.md"]),
                filename:join(["docs", "development", "behaviours.md"]),
                filename:join(["docs", "development", "backend-development.md"]),
                filename:join(["docs", "development", "event-processing.md"]),
                filename:join(["docs", "development", "testing.md"])
            ]
        ),
        {0, _} = run(Escripter, [Script, "--check", "--root", Root]),
        mutate_feature_row(
            PlanPath,
            <<"F2">>,
            <<>>
        ),
        {1, MissingOutput} = run(Escripter, [Script, "--check", "--root", Root]),
        ?assertMatch({_, _}, binary:match(MissingOutput, <<"feature IDs">>)),
        ok = copy_file(filename:join(["docs", "project-plan.md"]), PlanPath),
        mutate_feature_row(
            PlanPath,
            <<"F3">>,
            <<"| F1 | Duplicate test | specs | — | Planned |">>
        ),
        {1, DuplicateOutput} = run(Escripter, [Script, "--check", "--root", Root]),
        ?assertMatch({_, _}, binary:match(DuplicateOutput, <<"duplicate">>)),
        ok = copy_file(filename:join(["docs", "project-plan.md"]), PlanPath),
        mutate_feature_row(
            PlanPath,
            <<"F1">>,
            <<"| F1 | Missing status |">>
        ),
        {1, MalformedOutput} = run(Escripter, [Script, "--check", "--root", Root]),
        ?assertMatch({_, _}, binary:match(MalformedOutput, <<"malformed">>)),
        ok = copy_file(filename:join(["docs", "project-plan.md"]), PlanPath),
        ok = copy_file("README.md", ReadmePath),
        mutate_feature_row(ReadmePath, <<"F3">>, <<"| F3 | Realm relay routing | Planned |">>),
        {1, StatusOutput} = run(Escripter, [Script, "--check", "--root", Root]),
        ?assertMatch({_, _}, binary:match(StatusOutput, <<"status">>)),
        ok = copy_file("README.md", ReadmePath),
        mutate_file(
            ReadmePath,
            <<"local acceptance, including T051, passed on Linux">>,
            <<"local acceptance, including T051, remains unverified">>
        ),
        {1, T051Output} = run(Escripter, [Script, "--check", "--root", Root]),
        ?assertMatch({_, _}, binary:match(T051Output, <<"T051">>)),
        ok = copy_file("README.md", ReadmePath),
        mutate_file(ReadmePath, <<"## Standards">>, <<"## Unexpected section\n\n## Standards">>),
        {1, StructureOutput} = run(Escripter, [Script, "--check", "--root", Root]),
        ?assertMatch({_, _}, binary:match(StructureOutput, <<"eleven-section">>)),
        ok = copy_file("README.md", ReadmePath),
        mutate_file(ChangelogPath, <<"## [Unreleased]">>, <<"## [0.1.0]\n\n## [Unreleased]">>),
        {1, ReleaseOutput} = run(Escripter, [Script, "--check", "--root", Root]),
        ?assertMatch({_, _}, binary:match(ReleaseOutput, <<"release">>))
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

mutate_feature_row(Path, Id, Replacement) ->
    {ok, Bytes} = file:read_file(Path),
    Pattern = <<"(?m)^[ \\t]*\\|[ \\t]*", Id/binary, "[ \\t]*\\|[^\\r\\n]*\\r?$">>,
    Mutated = re:replace(Bytes, Pattern, Replacement, [{return, binary}]),
    ?assertNotEqual(Bytes, Mutated),
    file:write_file(Path, Mutated).

count(Value, Values) ->
    length([ok || Item <- Values, Item =:= Value]).

run(Executable, Arguments) ->
    run_attempt(Executable, Arguments, 2).

run_attempt(Executable, Arguments, Retries) ->
    Port = open_port({spawn_executable, Executable}, [
        binary,
        exit_status,
        use_stdio,
        stderr_to_stdout,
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
            run_attempt(Executable, Arguments, Remaining - 1);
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

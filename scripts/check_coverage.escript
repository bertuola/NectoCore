#!/usr/bin/env escript

-mode(compile).
-include_lib("kernel/include/file.hrl").

main(["--fixture", Path]) ->
    case read_snapshot(Path) of
        {ok, Snapshot} -> exit_status(check_snapshot(Snapshot));
        {error, Reason} -> fail(2, io_lib:format("Invalid coverage fixture: ~tp~n", [Reason]))
    end;
main(["begin"]) ->
    begin_run();
main(["check"]) ->
    check_current_run();
main(_) ->
    fail(2, "Usage: escript scripts/check_coverage.escript begin|check\n").

begin_run() ->
    CoverDir = cover_dir(),
    Marker = filename:join(CoverDir, ".coverage-run"),
    case filelib:ensure_dir(Marker) of
        ok ->
            case remove_exports(export_paths(CoverDir)) of
                ok ->
                    Start = calendar:datetime_to_gregorian_seconds(calendar:local_time()),
                    case
                        file:write_file(Marker, io_lib:format("~tp.~n", [{coverage_run, Start}]))
                    of
                        ok ->
                            io:format("Started fresh coverage run marker: ~ts~n", [Marker]),
                            halt(0);
                        {error, Reason} ->
                            fail(
                                2,
                                io_lib:format("Cannot write coverage run marker: ~tp~n", [
                                    Reason
                                ])
                            )
                    end;
                {error, Reason} ->
                    fail(2, format_reason(Reason))
            end;
        {error, Reason} ->
            fail(2, io_lib:format("Cannot create coverage directory: ~tp~n", [Reason]))
    end.

check_current_run() ->
    CoverDir = cover_dir(),
    Marker = filename:join(CoverDir, ".coverage-run"),
    case read_marker(Marker) of
        {ok, _Started} ->
            case fresh_exports(export_paths(CoverDir)) of
                {ok, Paths} ->
                    case source_modules() of
                        {ok, Required} ->
                            case coverage_snapshot(Paths, Required) of
                                {ok, Modules, Instrumented} ->
                                    check_snapshot(#{
                                        threshold => 80,
                                        modules => Modules,
                                        required_modules => Required,
                                        instrumented_modules => Instrumented,
                                        suite_exports => [eunit, common_test]
                                    });
                                {error, Reason} ->
                                    fail(1, format_reason(Reason))
                            end;
                        {error, Reason} ->
                            fail(1, format_reason(Reason))
                    end;
                {error, Reason} ->
                    fail(1, format_reason(Reason))
            end;
        {error, Reason} ->
            fail(1, format_reason(Reason))
    end.

read_marker(Path) ->
    case file:consult(Path) of
        {ok, [{coverage_run, Started}]} when is_integer(Started), Started > 0 ->
            {ok, Started};
        {ok, Other} ->
            {error, {invalid_coverage_run_marker, Path, Other}};
        {error, Reason} ->
            {error, {missing_coverage_run_marker, Path, Reason}}
    end.

remove_exports([]) ->
    ok;
remove_exports([{Name, Path} | Rest]) ->
    case file:delete(Path) of
        ok ->
            remove_exports(Rest);
        {error, enoent} ->
            remove_exports(Rest);
        {error, Reason} ->
            {error, {cannot_remove_previous_coverage_export, Name, Path, Reason}}
    end.

fresh_exports(Exports) ->
    lists:foldl(
        fun
            (_, {error, _} = Error) ->
                Error;
            ({Name, Path}, {ok, Paths}) ->
                case file:read_file_info(Path) of
                    {ok, #file_info{type = regular, size = Size}} when Size > 0 ->
                        {ok, [Path | Paths]};
                    {ok, _} ->
                        {error, {invalid_coverage_export, Name, Path}};
                    {error, enoent} ->
                        {error, {missing_coverage_export, Name, Path}};
                    {error, Reason} ->
                        {error, {cannot_read_coverage_export, Name, Path, Reason}}
                end
        end,
        {ok, []},
        Exports
    ).

export_paths(CoverDir) ->
    [
        {eunit, filename:join(CoverDir, "eunit.coverdata")},
        {common_test, filename:join(CoverDir, "ct.coverdata")}
    ].

coverage_snapshot(Paths, Modules) ->
    case cover:start() of
        {ok, _Pid} ->
            try
                case compile_modules(Modules) of
                    ok ->
                        case import_all(Paths) of
                            ok ->
                                Instrumented = cover:modules(),
                                case line_data(Modules) of
                                    {ok, LineData} -> {ok, LineData, Instrumented};
                                    {error, _} = Error -> Error
                                end;
                            {error, _} = Error ->
                                Error
                        end;
                    {error, _} = Error ->
                        Error
                end
            after
                _ = cover:stop()
            end;
        {error, Reason} ->
            {error, {cannot_start_cover, Reason}}
    end.

import_all([]) ->
    ok;
import_all([Path | Rest]) ->
    case cover:import(Path) of
        ok -> import_all(Rest);
        {error, Reason} -> {error, {cannot_import_coverage_export, Path, Reason}}
    end.

compile_modules([]) ->
    ok;
compile_modules([Module | Rest]) ->
    case coverage_beam(base_dir(), Module) of
        {ok, Path} ->
            case cover:compile_beam(Path) of
                {ok, Module} -> compile_modules(Rest);
                Other -> {error, {cannot_instrument_module, Module, Path, Other}}
            end;
        {error, _} = Error ->
            Error
    end.

coverage_beam(BaseDir, Module) ->
    Paths = [
        filename:join([BaseDir, "test", "lib", App, "ebin", atom_to_list(Module) ++ ".beam"])
     || App <- ["opendsc", "opendsc_diameter"]
    ],
    case coverage_beams(Paths, []) of
        {ok, [Path]} -> {ok, Path};
        {ok, []} -> {error, {missing_coverage_beam, Module}};
        {ok, Matches} -> {error, {duplicate_coverage_beam, Module, Matches}};
        {error, _} = Error -> Error
    end.

coverage_beams([], Acc) ->
    {ok, lists:reverse(Acc)};
coverage_beams([Path | Rest], Acc) ->
    case file:read_file_info(Path) of
        {ok, #file_info{type = regular}} -> coverage_beams(Rest, [Path | Acc]);
        {ok, _} -> {error, {invalid_coverage_beam, Path}};
        {error, enoent} -> coverage_beams(Rest, Acc);
        {error, Reason} -> {error, {cannot_inspect_coverage_beam, Path, Reason}}
    end.

source_modules() ->
    source_modules(".").

source_modules(Root) ->
    case file:consult(filename:join(Root, "rebar.config")) of
        {ok, Config} ->
            Excluded =
                case lists:keyfind(cover_excl_mods, 1, Config) of
                    {cover_excl_mods, ExcludedModules} when is_list(ExcludedModules) ->
                        ExcludedModules;
                    _ ->
                        []
                end,
            case source_directories(Root) of
                {ok, Directories} ->
                    Sources = lists:append([source_files(Dir) || Dir <- Directories]),
                    SourceModules = [
                        list_to_atom(filename:basename(Source, ".erl"))
                     || Source <- Sources
                    ],
                    case lists:subtract(SourceModules, Excluded) of
                        [] -> {error, no_handwritten_modules};
                        Required -> {ok, lists:sort(Required)}
                    end;
                {error, _} = Error ->
                    Error
            end;
        {error, Reason} ->
            {error, {cannot_read_rebar_config, Reason}}
    end.

source_directories(Root) ->
    Manifest = filename:join([Root, "apps", "nf", "opendsc", "src", "opendsc.app.src"]),
    case file:read_file_info(Manifest) of
        {ok, #file_info{type = regular}} ->
            {ok, [
                filename:join([Root, "apps", "nf", "opendsc", "src"]),
                filename:join([Root, "apps", "nf", "opendsc_diameter", "src"])
            ]};
        {error, enoent} ->
            {ok, [filename:join(Root, "src")]};
        {ok, _} ->
            {error, {invalid_application_manifest, Manifest}};
        {error, Reason} ->
            {error, {cannot_inspect_application_manifest, Manifest, Reason}}
    end.

source_files(Directory) ->
    lists:sort(filelib:fold_files(
        Directory,
        ".*\\.erl$",
        true,
        fun(Path, Acc) -> [Path | Acc] end,
        []
    )).

line_data(Modules) ->
    lists:foldl(
        fun
            (_, {error, _} = Error) ->
                Error;
            (Module, {ok, Acc}) ->
                case cover:analyse(Module, coverage, line) of
                    {ok, Lines} when is_list(Lines) ->
                        case line_hits(Module, Lines) of
                            {ok, Hits} -> {ok, [{Module, Hits} | Acc]};
                            {error, _} = Error -> Error
                        end;
                    {error, {not_cover_compiled, Module}} ->
                        {error, {module_not_instrumented, Module}};
                    Other ->
                        {error, {coverage_analysis_failed, Module, Other}}
                end
        end,
        {ok, []},
        Modules
    ).

line_hits(Module, Lines) ->
    lists:foldl(
        fun
            (_, {error, _} = Error) ->
                Error;
            ({{DataModule, _Line}, {Covered, _Uncovered}}, {ok, Hits}) when
                is_integer(Covered), Covered >= 0
            ->
                case DataModule =:= Module of
                    true -> {ok, [Covered | Hits]};
                    false -> {error, {unexpected_coverage_module, Module, DataModule}}
                end;
            (Entry, {ok, _}) ->
                {error, {invalid_line_coverage, Module, Entry}}
        end,
        {ok, []},
        Lines
    ).

read_snapshot(Path) ->
    case file:consult(Path) of
        {ok, [{coverage_snapshot, Properties}]} when is_list(Properties) ->
            try
                {ok, #{
                    threshold => proplists:get_value(threshold, Properties),
                    modules => proplists:get_value(modules, Properties),
                    required_modules => proplists:get_value(required_modules, Properties),
                    instrumented_modules => proplists:get_value(instrumented_modules, Properties),
                    suite_exports => proplists:get_value(suite_exports, Properties)
                }}
            catch
                error:Reason -> {error, Reason}
            end;
        {ok, Other} ->
            {error, {invalid_snapshot, Other}};
        {error, Reason} ->
            {error, Reason}
    end.

check_snapshot(#{threshold := Threshold, modules := Modules} = Snapshot) when
    is_integer(Threshold), Threshold >= 1, Threshold =< 100, is_list(Modules)
->
    Required = maps:get(required_modules, Snapshot, []),
    Instrumented = maps:get(instrumented_modules, Snapshot, []),
    Exports = maps:get(suite_exports, Snapshot, []),
    case missing_exports(Exports) of
        [] ->
            case lists:subtract(Required, Instrumented) of
                [] ->
                    case validate_lines(Modules) of
                        {ok, Covered, Total} ->
                            report_coverage(Covered, Total, Threshold);
                        {error, Reason} ->
                            fail(1, format_reason(Reason))
                    end;
                Missing ->
                    fail(
                        1,
                        io_lib:format("Required handwritten module(s) not instrumented: ~tp~n", [
                            Missing
                        ])
                    )
            end;
        MissingExports ->
            lists:foreach(
                fun(Name) ->
                    io:format("Missing fresh ~ts coverage export~n", [export_name(Name)])
                end,
                MissingExports
            ),
            halt(1)
    end;
check_snapshot(Snapshot) ->
    fail(2, io_lib:format("Malformed coverage snapshot: ~tp~n", [Snapshot])).

missing_exports(Exports) ->
    [Name || Name <- [eunit, common_test], not lists:member(Name, Exports)].

export_name(eunit) -> "EUnit";
export_name(common_test) -> "Common Test".

validate_lines(Modules) ->
    case valid_module_lines(Modules) of
        {ok, Counts} ->
            {Covered, Total} = lists:foldl(
                fun({C, T}, {CoveredAcc, TotalAcc}) ->
                    {CoveredAcc + C, TotalAcc + T}
                end,
                {0, 0},
                Counts
            ),
            case Total > 0 of
                true -> {ok, Covered, Total};
                false -> {error, empty_coverage_denominator}
            end;
        {error, _} = Error ->
            Error
    end.

valid_module_lines(Modules) ->
    lists:foldl(
        fun
            (_, {error, _} = Error) ->
                Error;
            ({Module, Hits}, {ok, Acc}) when is_atom(Module), is_list(Hits), Hits =/= [] ->
                case lists:all(fun(Hit) -> is_integer(Hit) andalso Hit >= 0 end, Hits) of
                    true ->
                        Covered = length([Hit || Hit <- Hits, Hit > 0]),
                        {ok, [{Covered, length(Hits)} | Acc]};
                    false ->
                        {error, {invalid_line_hits, Module, Hits}}
                end;
            (Entry, {ok, _}) ->
                {error, {invalid_module_coverage, Entry}}
        end,
        {ok, []},
        Modules
    ).

report_coverage(Covered, Total, Threshold) ->
    Percent = Covered * 100 / Total,
    io:format(
        "Combined handwritten core coverage: ~.2f% (~B/~B executable lines)~n",
        [Percent, Covered, Total]
    ),
    case Covered * 100 >= Total * Threshold of
        true -> halt(0);
        false -> fail(1, io_lib:format("Combined coverage is below ~B%~n", [Threshold]))
    end.

cover_dir() ->
    filename:join([base_dir(), "test", "cover"]).

base_dir() ->
    case os:getenv("REBAR_BASE_DIR") of
        false -> "_build";
        Value -> Value
    end.

format_reason(Reason) ->
    io_lib:format("Coverage validation failed: ~tp~n", [Reason]).

fail(Status, Message) ->
    io:put_chars(standard_error, Message),
    halt(Status).

exit_status(Status) ->
    halt(Status).

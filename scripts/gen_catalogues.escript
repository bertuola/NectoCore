#!/usr/bin/env escript
-mode(compile).

main(Args) ->
    try
        ScriptRoot = filename:absname(
            filename:join(filename:dirname(escript:script_name()), "..")
        ),
        {Mode, Root, Kind} = arguments(Args, ScriptRoot),
        load_registry(ScriptRoot, Kind),
        Bytes = render(Kind),
        execute(Mode, Root, Kind, Bytes)
    catch
        throw:{catalogue_error, Status, Message} ->
            io:format(standard_error, "Catalogue error: ~ts~n", [Message]),
            halt(Status)
    end.

arguments(Args, ScriptRoot) ->
    arguments(Args, write, ScriptRoot, events).

arguments([], Mode, Root, Kind) ->
    {Mode, Root, Kind};
arguments(["--check" | Rest], write, Root, Kind) ->
    arguments(Rest, check, Root, Kind);
arguments(["--print" | Rest], write, Root, Kind) ->
    arguments(Rest, print, Root, Kind);
arguments(["--alarms" | Rest], Mode, Root, events) ->
    arguments(Rest, Mode, Root, alarms);
arguments(["--root", Path | Rest], Mode, _Root, Kind) when Path =/= [] ->
    arguments(Rest, Mode, filename:absname(Path), Kind);
arguments(_, _, _, _) ->
    fail(2, "Usage: gen_catalogues.escript [--alarms] [--check | --print] [--root DIRECTORY]", []).

load_registry(Root, Kind) ->
    Module =
        case Kind of
            events -> opendsc_log_events;
            alarms -> opendsc_alarm_defs
        end,
    Source = source_path(Root, Module),
    case compile:file(Source, [binary, return_errors, return_warnings]) of
        {ok, Module, Beam} ->
            load_registry_binary(Module, Source, Beam);
        {ok, Module, Beam, []} ->
            load_registry_binary(Module, Source, Beam);
        {ok, Module, _Beam, Warnings} ->
            fail(2, "Registry compilation warnings: ~tp", [Warnings]);
        Error ->
            fail(2, "Cannot compile registry ~ts: ~tp", [Source, Error])
    end.

source_path(Root, Module) ->
    SourceRoot = filename:join(Root, "src"),
    Matches = [
        Path
     || Path <- filelib:fold_files(
            SourceRoot,
            ".*\\.erl$",
            true,
            fun(Path, Acc) -> [Path | Acc] end,
            []
        ),
        filename:basename(Path, ".erl") =:= atom_to_list(Module)
    ],
    case Matches of
        [Source] ->
            Source;
        _ ->
            fail(2, "Expected one source file for ~p under ~ts; found ~tp", [
                Module, SourceRoot, Matches
            ])
    end.

load_registry_binary(Module, Source, Beam) ->
    case code:load_binary(Module, Source, Beam) of
        {module, Module} -> ok;
        Error -> fail(2, "Cannot load registry: ~tp", [Error])
    end.

execute(print, _Root, _Kind, Bytes) ->
    ok = file:write(standard_io, Bytes);
execute(write, Root, Kind, Bytes) ->
    Path = output_path(Root, Kind),
    ok = filelib:ensure_dir(Path),
    write_output(Path, Bytes);
execute(check, Root, Kind, Bytes) ->
    Relative = relative_output_path(Kind),
    Path = output_path(Root, Kind),
    case tracked_output(Root, Relative) of
        true -> ok;
        false -> fail(1, "Generated output is missing from Git or untracked: ~ts", [Relative])
    end,
    case file:read_file(Path) of
        {ok, Bytes} ->
            ok;
        {ok, _Other} ->
            fail(1, "Generated output is stale: ~ts", [Path]);
        {error, enoent} ->
            fail(1, "Generated output is missing: ~ts", [Path]);
        {error, Reason} ->
            fail(2, "Cannot read ~ts: ~ts", [Path, file:format_error(Reason)])
    end.

output_path(Root, Kind) ->
    filename:join(Root, relative_output_path(Kind)).

relative_output_path(events) ->
    filename:join(["docs", "operations", "log-events.md"]);
relative_output_path(alarms) ->
    filename:join(["docs", "operations", "alarms.md"]).

write_output(Path, Bytes) ->
    case file:write_file(Path, Bytes) of
        ok -> ok;
        {error, Reason} -> fail(2, "Cannot write ~ts: ~ts", [Path, file:format_error(Reason)])
    end.

tracked_output(Root, Relative) ->
    Git =
        case os:find_executable("git") of
            false -> fail(2, "git is not available for generated-output tracking checks", []);
            Path -> Path
        end,
    case run(Git, ["-C", Root, "ls-files", "--error-unmatch", "--", Relative]) of
        {0, _} -> true;
        _ -> false
    end.

render(events) ->
    FieldRows = [
        field_row(Field, Path, Meaning, Sensitivity)
     || {Field, Path, Meaning, Sensitivity} <- opendsc_log_events:field_definitions()
    ],
    EventDocs = [
        render_event(Event)
     || Event <- opendsc_log_events:events()
    ],
    iolist_to_binary([
        "# Log event catalogue\n\n",
        "Generated from `opendsc_log_events`; do not edit by hand. ",
        "Values unavailable for an event are `null`. Configured and exchanged identities retain separate provenance.\n\n",
        "## Field schema\n\n",
        table_header(),
        FieldRows,
        "\n## Events\n\n",
        EventDocs
    ]);
render(alarms) ->
    iolist_to_binary([
        "# Alarms\n\n",
        "**Status:** Alarm management is implemented locally; F5 acceptance gates remain open.\n\n",
        "Generated from `opendsc_alarm_defs`; do not edit by hand. ",
        "Alarm conditions are distinct from structured log events. Peer and realm ",
        "alarms are suppressed during startup grace.\n\n",
        "| Alarm | Object | Severity | Raised when | Cleared when | Operator action |\n",
        "| --- | --- | --- | --- | --- | --- |\n",
        [alarm_row(Entry) || Entry <- opendsc_alarm_defs:catalogue()]
    ]).

alarm_row(Entry) ->
    [
        "| `",
        atom_to_binary(maps:get(type, Entry), utf8),
        "` | ",
        maps:get(object, Entry),
        " | `",
        atom_to_binary(maps:get(severity, Entry), utf8),
        "` | ",
        maps:get(raised_when, Entry),
        " | ",
        maps:get(cleared_when, Entry),
        " | ",
        maps:get(operator_action, Entry),
        " |\n"
    ].

render_event(
    #{
        name := Name,
        description := Description,
        trigger := Trigger,
        level := Level,
        fields := Fields
    }
) ->
    FieldRows = [
        field_row(
            Field,
            opendsc_log_events:field_path(Field),
            Meaning,
            opendsc_log_events:sensitivity(Field)
        )
     || {Field, Meaning} <- lists:keysort(1, Fields)
    ],
    [
        "### `",
        Name,
        "`\n\n",
        Description,
        "\n\n**Trigger:** ",
        Trigger,
        "\n\n**Level:** ",
        level_text(Level),
        "\n\n",
        case FieldRows of
            [] ->
                "No event-specific fields.\n\n";
            _ ->
                [table_header(), FieldRows, "\n"]
        end
    ].

table_header() ->
    "| Field | JSON path | Meaning | Sensitivity |\n| --- | --- | --- | --- |\n".

field_row(Field, Path, Meaning, Sensitivity) ->
    [
        "| `",
        atom_to_binary(Field, utf8),
        "` | `",
        Path,
        "` | ",
        Meaning,
        " | `",
        atom_to_binary(Sensitivity, utf8),
        "` |\n"
    ].

level_text(error) -> "`error`";
level_text(warning) -> "`warning`";
level_text(info) -> "`info`";
level_text(debug) -> "`debug`";
level_text(conditional) -> "`info` when `new_state=okay`; `warning` otherwise".

run(Executable, Arguments) ->
    Port = open_port({spawn_executable, Executable}, [
        binary,
        exit_status,
        use_stdio,
        stderr_to_stdout,
        {args, Arguments}
    ]),
    collect(Port, []).

collect(Port, Acc) ->
    receive
        {Port, {data, Data}} ->
            collect(Port, [Data | Acc]);
        {Port, {exit_status, Status}} ->
            {Status, iolist_to_binary(lists:reverse(Acc))}
    after 10000 ->
        port_close(Port),
        fail(2, "Timed out checking generated catalogue tracking", [])
    end.

fail(Status, Format, Args) ->
    throw({catalogue_error, Status, lists:flatten(io_lib:format(Format, Args))}).

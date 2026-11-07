#!/usr/bin/env escript
-mode(compile).

main(Args) ->
    try
        ScriptRoot = filename:absname(
            filename:join(filename:dirname(escript:script_name()), "..")
        ),
        {Mode, Root} = arguments(Args, ScriptRoot),
        load_event_registry(ScriptRoot),
        Bytes = render(),
        execute(Mode, Root, Bytes)
    catch
        throw:{catalogue_error, Status, Message} ->
            io:format(standard_error, "Catalogue error: ~ts~n", [Message]),
            halt(Status)
    end.

arguments(Args, ScriptRoot) ->
    arguments(Args, write, ScriptRoot).

arguments([], Mode, Root) ->
    {Mode, Root};
arguments(["--check" | Rest], write, Root) ->
    arguments(Rest, check, Root);
arguments(["--print" | Rest], write, Root) ->
    arguments(Rest, print, Root);
arguments(["--root", Path | Rest], Mode, _Root) when Path =/= [] ->
    arguments(Rest, Mode, filename:absname(Path));
arguments(_, _, _) ->
    fail(2, "Usage: gen_catalogues.escript [--check | --print] [--root DIRECTORY]", []).

load_event_registry(Root) ->
    Source = filename:join([Root, "src", "opendsc_log_events.erl"]),
    case compile:file(Source, [binary, return_errors, return_warnings]) of
        {ok, opendsc_log_events, Beam} ->
            load_event_binary(Source, Beam);
        {ok, opendsc_log_events, Beam, []} ->
            load_event_binary(Source, Beam);
        {ok, opendsc_log_events, _Beam, Warnings} ->
            fail(2, "Event registry compilation warnings: ~tp", [Warnings]);
        Error ->
            fail(2, "Cannot compile event registry ~ts: ~tp", [Source, Error])
    end.

load_event_binary(Source, Beam) ->
    case code:load_binary(opendsc_log_events, Source, Beam) of
        {module, opendsc_log_events} -> ok;
        Error -> fail(2, "Cannot load event registry: ~tp", [Error])
    end.

execute(print, _Root, Bytes) ->
    ok = file:write(standard_io, Bytes);
execute(write, Root, Bytes) ->
    Path = output_path(Root),
    ok = filelib:ensure_dir(Path),
    write_output(Path, Bytes);
execute(check, Root, Bytes) ->
    Path = output_path(Root),
    Relative = filename:join(["docs", "operations", "log-events.md"]),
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

output_path(Root) ->
    filename:join([Root, "docs", "operations", "log-events.md"]).

write_output(Path, Bytes) ->
    case file:write_file(Path, Bytes) of
        ok -> ok;
        {error, Reason} -> fail(2, "Cannot write ~ts: ~ts", [Path, file:format_error(Reason)])
    end.

tracked_output(Root, Relative) ->
    Git = case os:find_executable("git") of
        false -> fail(2, "git is not available for generated-output tracking checks", []);
        Path -> Path
    end,
    case run(Git, ["-C", Root, "ls-files", "--error-unmatch", "--", Relative]) of
        {0, _} -> true;
        _ -> false
    end.

render() ->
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
    ]).

render_event(
    #{name := Name, description := Description, trigger := Trigger, level := Level, fields := Fields}
) ->
    FieldRows = [
        field_row(Field, opendsc_log_events:field_path(Field), Meaning,
            opendsc_log_events:sensitivity(Field))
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

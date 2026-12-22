#!/usr/bin/env escript
-mode(compile).

main(Args) ->
    try
        ScriptRoot = filename:absname(
            filename:join(filename:dirname(escript:script_name()), "..")
        ),
        {Mode, Root, Kind} = arguments(Args, ScriptRoot),
        load_registries(ScriptRoot),
        Data = catalogue_data(ScriptRoot),
        Bytes = render(Kind, Data),
        execute(Mode, Root, Kind, Bytes),
        case Mode of
            write -> write_compat(ScriptRoot, Root, Data);
            _ -> ok
        end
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

load_registries(Root) ->
    lists:foreach(
        fun(Module) -> load_registry(Root, Module) end,
        [
            necto_log_events, necto_alarm_defs, necto_catalogue_staging, necto_log_catalogue,
            necto_catalogue_loader, necto_log_events_compat, necto_alarm_defs_compat,
            opendsc_diameter_events, opendsc_diameter_alarms, necto_core_log
        ]
    ).

load_registry(Root, Module) ->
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
    SourceRoots = [
        filename:join([Root, "apps", "nf", "opendsc", "src"]),
        filename:join([Root, "apps", "nf", "opendsc_diameter", "src"]),
        filename:join([Root, "apps", "core", "necto_core", "src"]),
        filename:join([Root, "apps", "core", "necto_log", "src"])
    ],
    Matches = [
        Path
     || SourceRoot <- SourceRoots,
        Path <- filelib:fold_files(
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
            fail(2, "Expected one source file for ~p under ~tp; found ~tp", [
                Module, SourceRoots, Matches
            ])
    end.

catalogue_data(Root) ->
    Platform = load_owner(Root, opendsc, platform),
    Diameter = load_owner(Root, opendsc_diameter, diameter),
    {ok, S1} = necto_catalogue_staging:submit(
        necto_catalogue_staging:new(), platform, Platform
    ),
    {ok, S2} = necto_catalogue_staging:submit(S1, diameter, Diameter),
    Stage =
        case necto_catalogue_staging:seal(S2) of
            {ok, S} -> S;
            {error, Reason} -> fail(2, "Invalid alarm catalogue: ~tp", [Reason])
        end,
    Table =
        case necto_core_log:build_table(Stage) of
            {ok, T} -> T;
            {error, Reason2} -> fail(2, "Invalid event catalogue: ~tp", [Reason2])
        end,
    Providers = maps:get(events, Platform) ++ maps:get(events, Diameter),
    EventOrder = lists:foldl(
        fun(Provider, Acc) ->
            Names = [maps:get(name, Event) || Event <- maps:get(events, Provider)],
            maps:merge(Acc, maps:with(Names, maps:get(event_order, Provider)))
        end,
        #{},
        Providers
    ),
    Events = maps:values(maps:get(events, Table)),
    SortedEvents = lists:sort(fun(A, B) ->
        NameA = maps:get(name, A),
        NameB = maps:get(name, B),
        {maps:get(NameA, EventOrder), NameA} < {maps:get(NameB, EventOrder), NameB}
    end, Events),
    Fields = lists:sort([
        {Name, Path, Meaning, Sensitivity}
     || {Name, {Path, Meaning, Sensitivity}} <- maps:to_list(maps:get(fields, Table))
    ]),
    AlarmPairs = [
        {Owner, Alarm}
     || {Owner, Contribution} <- [{platform, Platform}, {diameter, Diameter}],
        Provider <- maps:get(alarms, Contribution),
        Alarm <- Provider
    ],
    SortedAlarms = lists:sort(
        fun({_, A}, {_, B}) ->
            {maps:get(legacy_order, A), maps:get(type, A)} <
                {maps:get(legacy_order, B), maps:get(type, B)}
        end,
        AlarmPairs
    ),
    #{
        events => SortedEvents,
        fields => Fields,
        common_fields => maps:get(common_field_meanings, Table),
        allowed_fields => maps:get(allowed_fields, Table),
        policies => maps:get(level_policies, Table),
        alarms => [Alarm || {_, Alarm} <- SortedAlarms],
        event_owners => maps:get(event_owners, Table),
        alarm_owners => maps:from_list([
            {maps:get(type, Alarm), Owner} || {Owner, Alarm} <- SortedAlarms
        ])
    }.

load_owner(Root, App, Owner) ->
    Path = filename:join([Root, "apps", "nf", atom_to_list(App), "src", atom_to_list(App) ++ ".app.src"]),
    case file:consult(Path) of
        {ok, [{application, App, Properties}]} ->
            Env = proplists:get_value(env, Properties, []),
            case necto_catalogue_loader:load(
                Owner, owner_env(owner, Env),
                owner_env(event_providers, Env),
                owner_env(alarm_providers, Env)
            ) of
                {ok, Contribution} -> Contribution;
                {error, Reason} -> fail(2, "Invalid provider registration: ~tp", [Reason])
            end;
        Other ->
            fail(2, "Cannot read application manifest ~ts: ~tp", [Path, Other])
    end.

owner_env(Key, Env) ->
    case proplists:lookup(Key, Env) of
        {Key, Value} -> {ok, Value};
        none -> undefined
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

write_compat(ScriptRoot, Root, Data) ->
    Base =
        case os:getenv("REBAR_BASE_DIR") of
            false -> filename:join(ScriptRoot, "_build");
            Value -> filename:absname(Value)
        end,
    Formatter = filename:join([Base, "default", "plugins", "erlfmt", "ebin"]),
    case code:add_patha(Formatter) of
        true -> ok;
        {error, _} -> fail(2, "Cannot load erlfmt from ~ts; prepare the locked build tools", [Formatter])
    end,
    Source = io_lib:format(
        "-module(opendsc_catalogue_compat).~n"
        "-moduledoc \"Generated immutable compatibility catalogue; do not edit by hand.\".~n"
        "-export([snapshot/0]).~n"
        "-doc \"Return the generated merged owner catalogue. Introduced in 0.1.0. Unreleased P1 addition.\".~n"
        "-spec snapshot() -> map().~n"
        "snapshot() ->~n    ~tp.~n",
        [maps:without([event_owners, alarm_owners], Data)]
    ),
    Formatted =
        case erlfmt:format_string(lists:flatten(Source), []) of
            {ok, Text, []} -> unicode:characters_to_binary(Text);
            Error -> fail(2, "Cannot format compatibility catalogue: ~tp", [Error])
        end,
    Path = filename:join([Root, "apps", "nf", "opendsc", "src", "platform", "opendsc_catalogue_compat.erl"]),
    ok = filelib:ensure_dir(Path),
    write_output(Path, Formatted).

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

render(events, Data) ->
    FieldRows = [
        field_row(Field, Path, Meaning, Sensitivity)
     || {Field, Path, Meaning, Sensitivity} <- maps:get(fields, Data)
    ],
    EventDocs = [
        render_event(Event, maps:get(maps:get(name, Event), maps:get(event_owners, Data)), Data)
     || Event <- maps:get(events, Data)
    ],
    iolist_to_binary([
        "# Log event catalogue\n\n",
        "Generated from application-owned event providers; do not edit by hand. ",
        "Values unavailable for an event are `null`. Configured and exchanged identities retain separate provenance.\n\n",
        "## Field schema\n\n",
        table_header(),
        FieldRows,
        "\n## Events\n\n",
        EventDocs
    ]);
render(alarms, Data) ->
    iolist_to_binary([
        "# Alarms\n\n",
        "**Status:** Alarm management is implemented locally; F5 acceptance gates remain open.\n\n",
        "Generated from application-owned alarm providers; do not edit by hand. ",
        "Alarm conditions are distinct from structured log events. Peer and realm ",
        "alarms are suppressed during startup grace.\n\n",
        "| Alarm | Owner | Object | Severity | Raised when | Cleared when | Operator action |\n",
        "| --- | --- | --- | --- | --- | --- | --- |\n",
        [alarm_row(Entry, maps:get(maps:get(type, Entry), maps:get(alarm_owners, Data))) ||
            Entry <- maps:get(alarms, Data)]
    ]).

alarm_row(Entry, Owner) ->
    [
        "| `",
        atom_to_binary(maps:get(type, Entry), utf8),
        "` | `",
        atom_to_binary(Owner, utf8),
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
    },
    Owner,
    Data
) ->
    FieldRows = [
        field_row(
            Field,
            field_path(Field, Data),
            Meaning,
            field_sensitivity(Field, Data)
        )
     || {Field, Meaning} <- lists:keysort(1, Fields)
    ],
    [
        "### `",
        Name,
        "`\n\n",
        Description,
        "\n\n**Owner:** `",
        atom_to_binary(Owner, utf8),
        "`\n\n**Trigger:** ",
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

field_path(Field, Data) ->
    case lists:keyfind(Field, 1, maps:get(fields, Data)) of
        {_, Path, _, _} -> Path;
        false -> <<"details.", (atom_to_binary(Field, utf8))/binary>>
    end.

field_sensitivity(Field, Data) ->
    case lists:keyfind(Field, 1, maps:get(fields, Data)) of
        {_, _, _, Sensitivity} -> Sensitivity;
        false -> operational
    end.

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

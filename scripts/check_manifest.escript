#!/usr/bin/env escript
%%! -noshell
-mode(compile).

main(Args) ->
    Roots = case Args of
        [] -> [<<"apps">>];
        [Root | _] -> [unicode:characters_to_binary(Root)]
    end,
    Errors = lists:foldl(
        fun(Root, Acc) -> validate_root(unicode:characters_to_list(Root), Acc) end,
        [], Roots),
    case lists:reverse(Errors) of
        [] ->
            io:format("Manifest check passed.~n"),
            halt(0);
        All ->
            [io:format("Manifest check: ~ts~n", [Error]) || Error <- All],
            halt(1)
    end.

validate_root(<<"apps">>, Acc) ->
    validate_root("apps", Acc);
validate_root(Root, Acc) ->
    Apps = application_dirs(Root),
    lists:foldl(fun(App, E) -> validate_app(App, Root, E) end, Acc, Apps).

application_dirs("apps") ->
    lists:sort([
        Path
     || Path <- filelib:wildcard("apps/*/*"),
        filelib:is_dir(Path),
        filelib:is_file(filename:join([Path, "src", filename:basename(Path) ++ ".app.src"])) orelse
            filelib:is_file(filename:join(Path, "mix.exs"))
    ]);
application_dirs(Root) ->
    case filelib:is_dir(Root) of
        false -> [Root];
        true ->
            Children = filelib:wildcard(filename:join(Root, "*")),
            Direct = [P || P <- Children, filelib:is_dir(P)],
            case Direct of
                [] -> [Root];
                _ -> lists:sort(Direct)
            end
    end.

validate_app(AppDir, Root, Acc) ->
    AppName = manifest_app_name(AppDir),
    ManifestPath = case filelib:is_file(filename:join([AppDir, "priv", "necto.manifest.json"])) of
        true -> filename:join([AppDir, "priv", "necto.manifest.json"]);
        false -> filename:join(AppDir, "necto.manifest.json")
    end,
    case file:read_file(ManifestPath) of
        {error, enoent} ->
            [format(AppName, <<"missing_manifest">>, <<"priv/necto.manifest.json">>) | Acc];
        {error, Reason} ->
            [format(AppName, <<"manifest_read_error">>, term_text(Reason)) | Acc];
        {ok, Bytes} ->
            try json:decode(Bytes) of
                Map when is_map(Map) ->
                    case structural_errors(AppName, Map) of
                        [] ->
                            validate_declarations(AppName, AppDir, Root, Map, Acc);
                        Errors ->
                            lists:foldl(fun(E, A) -> [E | A] end, Acc, Errors)
                    end;
                _ ->
                    [format(AppName, <<"manifest">>, <<"root must be an object">>) | Acc]
            catch
                error:{badmatch, _} -> [format(AppName, <<"manifest">>, <<"malformed JSON">>) | Acc];
                error:_ -> [format(AppName, <<"manifest">>, <<"malformed JSON">>) | Acc]
            end
    end.

manifest_app_name(AppDir) ->
    Base = filename:basename(AppDir),
    case filelib:is_file(filename:join([AppDir, "priv", "necto.manifest.json"])) of
        true ->
            case file:read_file(filename:join([AppDir, "priv", "necto.manifest.json"])) of
                {ok, Bytes} ->
                    try json:decode(Bytes) of
                        #{<<"name">> := Name} -> Name;
                        _ -> Base
                    catch _:_ -> Base
                    end;
                _ -> Base
            end;
        false -> Base
    end.

structural_errors(AppName, M) ->
    Required = [<<"name">>, <<"kind">>, <<"version">>, <<"redundancy">>,
                <<"providers">>, <<"events">>, <<"alarms">>, <<"metrics">>,
                <<"tables">>, <<"management">>],
    Missing = [K || K <- Required, not maps:is_key(K, M)],
    Base = [format(AppName, <<"manifest">>, <<"missing required field ", (term_text(K))/binary>>) ||
            K <- Missing],
    Base ++ kind_errors(AppName, M) ++ redundancy_errors(AppName, M) ++
        provider_errors(AppName, M) ++ list_errors(AppName, M) ++
        function_errors(AppName, M).

kind_errors(AppName, M) ->
    case maps:get(<<"kind">>, M, undefined) of
        <<"core">> -> [];
        <<"stack">> -> [];
        <<"nf">> -> [];
        undefined -> [];
        Value -> [format(AppName, <<"kind">>, <<"unsupported kind ", (term_text(Value))/binary>>)]
    end.

redundancy_errors(AppName, M) ->
    case maps:get(<<"redundancy">>, M, undefined) of
        R when is_map(R) ->
            Modes = maps:get(<<"modes">>, R, []),
            Default = maps:get(<<"default">>, R, undefined),
            Errors1 = case is_list(Modes) andalso
                           lists:all(fun(V) -> lists:member(V, [<<"A">>, <<"B">>, <<"C">>]) end, Modes) of
                true -> [];
                false -> [format(AppName, <<"redundancy.modes">>, <<"must contain only A, B or C">>)]
            end,
            Errors2 = case is_binary(Default) andalso lists:member(Default, Modes) of
                true -> [];
                false -> [format(AppName, <<"redundancy.default">>, <<"must be present in redundancy.modes">>)]
            end,
            Errors1 ++ Errors2;
        undefined -> [];
        _ -> [format(AppName, <<"redundancy">>, <<"must be an object">>)]
    end.

provider_errors(AppName, M) ->
    case maps:get(<<"providers">>, M, undefined) of
        P when is_map(P) ->
            Required = [<<"config_provider">>, <<"catalogue_compat">>, <<"event_providers">>,
                        <<"alarm_providers">>, <<"backup_items">>],
            [format(AppName, <<"providers.", K/binary>>, <<"missing or invalid provider field">>)
             || K <- Required,
                not valid_provider_field(K, maps:get(K, P, undefined))];
        undefined -> [];
        _ -> [format(AppName, <<"providers">>, <<"must be an object">>)]
    end.

valid_provider_field(K, V) when K =:= <<"config_provider">>; K =:= <<"catalogue_compat">> ->
    is_binary(V) andalso byte_size(V) > 0;
valid_provider_field(_, V) ->
    is_list(V) andalso lists:all(fun(X) -> is_binary(X) andalso byte_size(X) > 0 end, V).

list_errors(AppName, M) ->
    [format(AppName, Field, <<"must be a unique string array">>)
     || Field <- [<<"events">>, <<"alarms">>, <<"metrics">>],
        not valid_string_array(maps:get(Field, M, undefined))] ++
    tables_errors(AppName, maps:get(<<"tables">>, M, undefined)) ++
    management_errors(AppName, maps:get(<<"management">>, M, undefined)).

valid_string_array(V) when is_list(V) ->
    lists:all(fun is_binary/1, V) andalso length(lists:usort(V)) =:= length(V);
valid_string_array(_) -> false.

tables_errors(AppName, Tables) when is_list(Tables) ->
    lists:foldl(
        fun(Table, E) ->
            case Table of
                #{<<"name">> := Name, <<"class">> := Class} ->
                    case is_binary(Name) andalso
                         lists:member(Class, [<<"replicated">>, <<"rebuildable">>, <<"local">>]) of
                        true -> E;
                        false -> [format(AppName, <<"tables">>, <<"invalid table name or ownership class">>) | E]
                    end;
                _ -> [format(AppName, <<"tables">>, <<"table entry requires name and class">>) | E]
            end
        end, [], Tables);
tables_errors(AppName, _) ->
    [format(AppName, <<"tables">>, <<"must be an array">>)].

management_errors(AppName, Resources) when is_list(Resources) ->
    lists:foldl(
        fun(#{<<"method">> := Method, <<"path_prefix">> := Path}, E) ->
            case is_binary(Method) andalso is_binary(Path) andalso
                 (byte_size(Method) > 0) andalso (byte_size(Path) > 0) andalso
                 (binary:first(Path) =:= $/) of
                true -> E;
                false -> [format(AppName, <<"management">>, <<"invalid method or path_prefix">>) | E]
            end;
           (_, E) -> [format(AppName, <<"management">>, <<"resource requires method and path_prefix">>) | E]
        end, [], Resources);
management_errors(AppName, _) ->
    [format(AppName, <<"management">>, <<"must be an array">>)].

function_errors(AppName, #{<<"kind">> := <<"nf">>} = M) ->
    case maps:get(<<"function">>, M, undefined) of
        Function when is_binary(Function), byte_size(Function) > 0 -> [];
        _ -> [format(AppName, <<"function">>, <<"NF manifest requires function">>)]
    end;
function_errors(AppName, #{<<"kind">> := Kind} = M) when Kind =:= <<"core">>; Kind =:= <<"stack">> ->
    case maps:is_key(<<"function">>, M) of
        true -> [format(AppName, <<"function">>, <<"function is forbidden for core and stack manifests">>)];
        false -> []
    end;
function_errors(_, _) -> [].

validate_declarations(AppName, AppDir, Root, M, Acc) ->
    DeclaredTables = [maps:get(<<"name">>, T) || T <- maps:get(<<"tables">>, M, [])],
    DiscoveredTables = source_stores(AppDir),
    TableErrors = [format(AppName, <<"tables">>, <<"undeclared store ", (T)/binary>>) ||
                   T <- lists:sort(DiscoveredTables -- DeclaredTables)],
    DeclaredMetrics = maps:get(<<"metrics">>, M, []),
    MetricErrors = [
        format(AppName, <<"metrics">>, <<"undeclared metric ", (Metric)/binary>>)
     || Metric <- lists:sort(source_metrics(AppDir) -- DeclaredMetrics)
    ],
    DeclaredManagement = maps:get(<<"management">>, M, []),
    ManagementErrors = [
        format(AppName, <<"management">>,
               <<"undeclared management resource ", Method/binary, " ", Path/binary>>)
     || {Method, Path} <- source_management(AppDir),
        not lists:any(fun(Resource) -> covers_resource(Resource, Method, Path) end,
                      DeclaredManagement)
    ],
    DeclaredEvents = root_manifest_declarations(Root, <<"events">>),
    DeclaredAlarms = root_manifest_declarations(Root, <<"alarms">>),
    EventEmissionErrors = [
        format(AppName, <<"events">>, <<"undeclared event ", (Event)/binary>>)
     || Event <- source_event_emissions(AppDir),
        not lists:member(Event, DeclaredEvents)
    ],
    AlarmEmissionErrors = [
        format(AppName, <<"alarms">>, <<"undeclared alarm ", (Alarm)/binary>>)
     || Alarm <- source_alarm_emissions(AppDir),
        not lists:member(Alarm, DeclaredAlarms)
    ],
    ProviderErrors = provider_declaration_errors(AppName, Root, AppDir, M),
    lists:foldl(
        fun(E, A) -> [E | A] end,
        Acc,
        TableErrors ++ MetricErrors ++ ManagementErrors ++
            EventEmissionErrors ++ AlarmEmissionErrors ++ ProviderErrors
    ).

%% Event producers can use catalogue names owned by another application.
root_manifest_declarations(Root, Field) ->
    lists:usort(lists:flatten([
        app_manifest_declarations(AppDir, Field)
     || AppDir <- application_dirs(Root)
    ])).

app_manifest_declarations(AppDir, Field) ->
    Path = case filelib:is_file(filename:join([AppDir, "priv", "necto.manifest.json"])) of
        true -> filename:join([AppDir, "priv", "necto.manifest.json"]);
        false -> filename:join(AppDir, "necto.manifest.json")
    end,
    case file:read_file(Path) of
        {ok, Bytes} ->
            try json:decode(Bytes) of
                #{Field := Names} when is_list(Names) ->
                    [Name || Name <- Names, is_binary(Name)];
                _ ->
                    []
            catch
                error:_ -> []
            end;
        _ ->
            []
    end.

source_event_emissions(AppDir) ->
    source_emissions(AppDir, event).

source_alarm_emissions(AppDir) ->
    source_emissions(AppDir, alarm).

source_emissions(AppDir, Kind) ->
    Files = source_files(AppDir, "src", "erl"),
    lists:usort(lists:flatten([
        emission_names(unicode:characters_to_list(Bytes), Kind)
     || File <- Files,
        not excluded_source_path(AppDir, File),
        {ok, Bytes} <- [file:read_file(File)]
    ])).

emission_names(Text, event) ->
    lists:flatten([
        string_matches(Text, "necto_core_log:(?:event|emit)\\(\\s*<<\"([^\"]+)\""),
        string_matches(
            Text,
            "opendsc_registry:(?:routing_event|doic_routing_event)\\(\\s*[^,]+,\\s*<<\"([^\"]+)\""
        ),
        string_matches(
            Text,
            "emit_(?:backend|attempt|screening)_event\\(\\s*[^,]+,\\s*<<\"([^\"]+)\""
        )
    ]);
emission_names(Text, alarm) ->
    string_matches(Text, "necto_alarm:(?:raise|clear)\\(\\s*([a-z][a-zA-Z0-9_@]*)").

source_stores(AppDir) ->
    Files = source_files(AppDir, "src", "erl"),
    lists:usort(lists:flatten([scan_stores(F) || F <- Files,
                                                not excluded_source_path(AppDir, F)])).

scan_stores(File) ->
    case file:read_file(File) of
        {ok, Bytes} ->
            Text = unicode:characters_to_list(Bytes),
            Module = source_module(Text),
            ets_names(Text, Module) ++ dets_names(Text, Module);
        _ -> []
    end.

ets_names(Text, Module) ->
    re_names(Text, "ets:new\\(([^,\\)]+)", Module).

dets_names(Text, Module) ->
    re_names(Text, "dets:open_file\\(([^,\\)]+)", Module).

re_names(Text, Pattern, Module) ->
    case re:run(Text, Pattern, [{capture, [1], list}, global]) of
        {match, Matches} ->
            [normalize_name(string:trim(X), Module) ||
             [X] <- Matches,
             not lists:any(fun(C) -> C =:= $[ end, X),
             string:trim(X) =/= ""];
        nomatch -> []
    end.

normalize_name("?MODULE", Module) when is_binary(Module), byte_size(Module) > 0 ->
    Module;
normalize_name(Name, _Module) ->
    unicode:characters_to_binary(string:trim(Name)).

source_module(Text) ->
    case re:run(Text, "-module\\(\\s*([a-zA-Z0-9_@]+)\\s*\\)", [{capture, [1], list}]) of
        {match, [Name]} -> unicode:characters_to_binary(Name);
        nomatch -> <<>>
    end.

source_files(AppDir, SourceDir, Extension) ->
    Base = filename:join(AppDir, SourceDir),
    Pattern = "*." ++ Extension,
    NestedPattern = "**/*." ++ Extension,
    lists:usort(
        filelib:wildcard(filename:join(Base, Pattern)) ++
            filelib:wildcard(filename:join(Base, NestedPattern))
    ).

excluded_source_path(AppDir, File) ->
    AppParts = filename:split(filename:absname(AppDir)),
    FileParts = filename:split(filename:absname(File)),
    RelativeParts = lists:nthtail(length(AppParts), FileParts),
    lists:any(
        fun(Part) -> lists:member(Part, ["_build", "test", "deps", "tmp"]) end,
        RelativeParts
    ).

source_metrics(AppDir) ->
    Files = source_files(AppDir, "src", "erl") ++ source_files(AppDir, "lib", "ex"),
    lists:usort(lists:flatten([
        metric_names(unicode:characters_to_list(Bytes))
     || File <- Files,
        not excluded_source_path(AppDir, File),
        {ok, Bytes} <- [file:read_file(File)]
    ])).

metric_names(Text) ->
    string_matches(Text, "Metric\\.[a-zA-Z0-9_]+\\(\\s*\"([^\"]+)\"") ++
        string_matches(Text, "metric_gauge\\(\\s*\"([^\"]+)\"").

source_management(AppDir) ->
    Files = source_files(AppDir, "lib", "ex"),
    lists:usort(lists:flatten([
        management_routes(unicode:characters_to_list(Bytes))
     || File <- Files,
        not excluded_source_path(AppDir, File),
        {ok, Bytes} <- [file:read_file(File)]
    ])).

management_routes(Text) ->
    case re:run(
        Text,
        "[ \\t]*(get|post|put|patch|delete)[ \\t]+\"([^\"]+)\"[ \\t]+do",
        [{capture, [1, 2], binary}, global, multiline]
    ) of
        {match, Matches} ->
            lists:usort([
                {unicode:characters_to_binary(string:uppercase(binary_to_list(Method))), Path}
             || [Method, Path] <- Matches
            ]);
        nomatch ->
            []
    end.

covers_resource(#{<<"method">> := Method, <<"path_prefix">> := Prefix}, Method, Path) ->
    path_has_prefix(Path, Prefix);
covers_resource(_, _, _) ->
    false.

path_has_prefix(Path, Prefix) when byte_size(Path) >= byte_size(Prefix) ->
    case binary:part(Path, 0, byte_size(Prefix)) of
        Prefix when byte_size(Path) =:= byte_size(Prefix) ->
            true;
        Prefix ->
            binary:at(Path, byte_size(Prefix)) =:= $/;
        _ ->
            false
    end;
path_has_prefix(_, _) ->
    false.

string_matches(Text, Pattern) ->
    case re:run(Text, Pattern, [{capture, [1], binary}, global]) of
        {match, Matches} -> [Value || [Value] <- Matches];
        nomatch -> []
    end.

provider_declaration_errors(AppName, Root, AppDir, M) ->
    Providers = maps:get(<<"providers">>, M, #{}),
    EventDeclared = maps:get(<<"events">>, M, []),
    AlarmDeclared = maps:get(<<"alarms">>, M, []),
    EventModules = maps:get(<<"event_providers">>, Providers, []),
    AlarmModules = maps:get(<<"alarm_providers">>, Providers, []),
    EventEntries = provider_entries(Root, AppDir, EventModules, event),
    AlarmEntries = provider_entries(Root, AppDir, AlarmModules, alarm),
    EventCatalog = lists:usort([Name || {Name, _Module} <- EventEntries]),
    AlarmCatalog = lists:usort([Name || {Name, _Module} <- AlarmEntries]),
    MissingEventSources = provider_source_errors(AppName, Root, AppDir, EventModules, <<"event_providers">>),
    MissingAlarmSources = provider_source_errors(AppName, Root, AppDir, AlarmModules, <<"alarm_providers">>),
    EventConflicts = catalogue_conflicts(AppName, <<"events">>, <<"event">>, EventEntries),
    AlarmConflicts = catalogue_conflicts(AppName, <<"alarms">>, <<"alarm">>, AlarmEntries),
    MissingEventSources ++ MissingAlarmSources ++ EventConflicts ++ AlarmConflicts ++
    [format(AppName, <<"events">>, <<"undeclared event ", (E)/binary>>) ||
     E <- EventCatalog -- EventDeclared] ++
    [format(AppName, <<"events">>, <<"missing catalogue entry ", (E)/binary>>) ||
     E <- EventDeclared -- EventCatalog] ++
    [format(AppName, <<"alarms">>, <<"undeclared alarm ", (E)/binary>>) ||
     E <- AlarmCatalog -- AlarmDeclared] ++
    [format(AppName, <<"alarms">>, <<"missing catalogue entry ", (E)/binary>>) ||
     E <- AlarmDeclared -- AlarmCatalog].

provider_entries(Root, AppDir, Modules, Kind) ->
    lists:flatten([
        [{Name, Module} || Name <- provider_source_names(Paths, Kind)]
     || Module <- Modules,
        Paths <- [provider_source_paths(Root, AppDir, Module)],
        Paths =/= []
    ]).

provider_source_errors(AppName, Root, AppDir, Modules, Field) ->
    [
        format(AppName, <<"providers.", Field/binary>>,
               <<"provider source missing ", Module/binary>>)
     || Module <- Modules,
        provider_source_paths(Root, AppDir, Module) =:= []
    ].

provider_source_paths(Root, AppDir, Module) ->
    ModuleName = unicode:characters_to_list(Module),
    Files = source_files(AppDir, "src", "erl") ++
        lists:append([
            source_files(Application, "src", "erl")
         || Application <- application_dirs(Root)
        ]),
    lists:usort([
        File
     || File <- Files,
        filename:basename(File, ".erl") =:= ModuleName,
        not excluded_source_path(filename:dirname(filename:dirname(File)), File)
    ]).

provider_source_names(Paths, event) ->
    lists:usort(lists:flatten([provider_names(File, "name[ \\t]*=>[ \\t]*<<\"([^\"]+)\"") || File <- Paths]));
provider_source_names(Paths, alarm) ->
    lists:usort(lists:flatten([provider_names(File, "\\btype[ \\t]*=>[ \\t]*([a-zA-Z][a-zA-Z0-9_@]*)") || File <- Paths])).

provider_names(File, Pattern) ->
    case file:read_file(File) of
        {ok, Bytes} -> string_matches(unicode:characters_to_list(Bytes), Pattern);
        _ -> []
    end.

catalogue_conflicts(AppName, Field, Kind, Entries) ->
    ByName = lists:foldl(
        fun({Name, Module}, Acc) ->
            maps:update_with(Name, fun(Modules) -> lists:usort([Module | Modules]) end, [Module], Acc)
        end,
        #{},
        Entries
    ),
    [
        format(AppName, Field,
               <<"conflicting ", Kind/binary, " provider ", Name/binary>>)
     || {Name, Modules} <- maps:to_list(ByName),
        length(Modules) > 1
    ].

format(AppName, Field, Detail) ->
    iolist_to_binary(io_lib:format("~ts: ~ts: ~ts",
                                   [text(AppName), text(Field), text(Detail)])).

text(V) when is_binary(V) -> V;
text(V) when is_atom(V) -> atom_to_binary(V, utf8);
text(V) -> unicode:characters_to_binary(io_lib:format("~tp", [V])).

term_text(V) -> unicode:characters_to_binary(io_lib:format("~tp", [V])).

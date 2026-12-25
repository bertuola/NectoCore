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
    lists:foldl(fun(App, E) -> validate_app(App, E) end, Acc, Apps).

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

validate_app(AppDir, Acc) ->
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
                            validate_declarations(AppName, AppDir, Map, Acc);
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
                 (byte_size(Path) > 0) andalso (binary:first(Path) =:= $/) of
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

validate_declarations(AppName, AppDir, M, Acc) ->
    DeclaredTables = [maps:get(<<"name">>, T) || T <- maps:get(<<"tables">>, M, [])],
    DiscoveredTables = source_stores(AppDir),
    TableErrors = [format(AppName, <<"tables">>, <<"undeclared store ", (T)/binary>>) ||
                   T <- lists:sort(DiscoveredTables -- DeclaredTables)],
    ProviderErrors = provider_declaration_errors(AppName, M),
    lists:foldl(fun(E, A) -> [E | A] end, Acc, TableErrors ++ ProviderErrors).

source_stores(AppDir) ->
    Files = filelib:wildcard(filename:join(AppDir, "src/**/*.erl")) ++
            filelib:wildcard(filename:join(AppDir, "src/*.erl")),
    lists:usort(lists:flatten([scan_stores(F) || F <- Files,
                                                not lists:member("_build", filename:split(F)),
                                                not lists:member("test", filename:split(F))])).

scan_stores(File) ->
    case file:read_file(File) of
        {ok, Bytes} ->
            Text = unicode:characters_to_list(Bytes),
            ets_names(Text) ++ dets_names(Text);
        _ -> []
    end.

ets_names(Text) ->
    re_names(Text, "ets:new\\(([^,\\)]+)", 1).

dets_names(Text) ->
    re_names(Text, "dets:open_file\\(([^,\\)]+)", 1).

re_names(Text, Pattern, Index) ->
    case re:run(Text, Pattern, [{capture, [Index], list}, global]) of
        {match, Matches} ->
            [normalize_name(string:trim(X)) ||
             [X] <- Matches,
             not lists:any(fun(C) -> C =:= $[ end, X),
             X =/= "?MODULE"];
        nomatch -> []
    end.

normalize_name("?MODULE") -> <<>>;
normalize_name(Name) ->
    try list_to_atom(string:trim(Name)) of
        Atom -> atom_to_binary(Atom, utf8)
    catch _:_ -> unicode:characters_to_binary(string:trim(Name))
    end.

provider_declaration_errors(AppName, M) ->
    Providers = maps:get(<<"providers">>, M, #{}),
    EventDeclared = maps:get(<<"events">>, M, []),
    AlarmDeclared = maps:get(<<"alarms">>, M, []),
    EventModules = maps:get(<<"event_providers">>, Providers, []),
    AlarmModules = maps:get(<<"alarm_providers">>, Providers, []),
    EventCatalog = lists:usort(lists:flatten([provider_events(binary_to_atom_safe(Module)) ||
                                               Module <- EventModules,
                                               Module =/= <<>>])),
    AlarmCatalog = lists:usort(lists:flatten([provider_alarms(binary_to_atom_safe(Module)) ||
                                              Module <- AlarmModules,
                                              Module =/= <<>>])),
    [format(AppName, <<"events">>, <<"undeclared event ", (E)/binary>>) ||
     E <- []] ++
    [format(AppName, <<"events">>, <<"missing catalogue entry ", (E)/binary>>) ||
     E <- EventDeclared -- EventCatalog, EventCatalog =/= []] ++
    [format(AppName, <<"alarms">>, <<"missing catalogue entry ", (atom_text(E))/binary>>) ||
     E <- AlarmDeclared -- lists:map(fun atom_text/1, AlarmCatalog), AlarmCatalog =/= []].

provider_events(Module) ->
    case code:ensure_loaded(Module) of
        {module, Module} ->
            case erlang:function_exported(Module, definitions, 0) of
                true ->
                    try Module:definitions() of
                        #{events := Events} -> [maps:get(name, E, maps:get(<<"name">>, E, <<>>)) || E <- Events];
                        _ -> []
                    catch _:_ -> []
                    end;
                false -> []
            end;
        _ -> []
    end.

provider_alarms(Module) ->
    case code:ensure_loaded(Module) of
        {module, Module} ->
            case erlang:function_exported(Module, definitions, 0) of
                true ->
                    try Module:definitions() of
                        Alarms when is_list(Alarms) -> [maps:get(type, A, undefined) || A <- Alarms];
                        _ -> []
                    catch _:_ -> []
                    end;
                false -> []
            end;
        _ -> []
    end.

binary_to_atom_safe(Binary) ->
    try binary_to_atom(Binary, utf8) catch _:_ -> undefined end.

format(AppName, Field, Detail) ->
    iolist_to_binary(io_lib:format("~ts: ~ts: ~ts",
                                   [text(AppName), text(Field), text(Detail)])).

text(V) when is_binary(V) -> V;
text(V) when is_atom(V) -> atom_to_binary(V, utf8);
text(V) -> unicode:characters_to_binary(io_lib:format("~tp", [V])).

term_text(V) -> unicode:characters_to_binary(io_lib:format("~tp", [V])).
atom_text(V) when is_atom(V) -> atom_to_binary(V, utf8);
atom_text(V) -> term_text(V).

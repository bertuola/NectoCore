#!/usr/bin/env escript
%%! -noshell
%% NectoCore layer check (constitution principles I and II).
%% Applications under apps/core may call only core; apps/stacks may call
%% stacks and core; apps/nf may call stacks and core, never another nf.
%% Applications outside apps/{core,stacks,nf} are ignored (pre-M2 layout).
%% Run after `rebar3 compile` (needs debug_info, set in erl_opts).
-mode(compile).

main(_) ->
    [io:format("Layer exception: ~s -> ~s (~s)~n", [From, To, Reason])
     || {From, To, Reason} <- exceptions()],
    Layers = layers(),
    case maps:size(Layers) of
        0 ->
            io:format("Layer check: no applications under apps/{core,stacks,nf} yet.~n");
        _ ->
            check(Layers)
    end.

layers() ->
    maps:from_list(
        [{list_to_atom(filename:basename(Dir)), list_to_atom(Layer)}
         || Layer <- ["core", "stacks", "nf"],
            Dir <- filelib:wildcard(filename:join(["apps", Layer, "*"])),
            filelib:is_dir(filename:join(Dir, "src"))]).

check(Layers) ->
    {ok, _} = xref:start(necto_layers),
    ok = xref:set_default(necto_layers, [{warnings, false}, {verbose, false}]),
    maps:foreach(
        fun(App, _) ->
            Lib = filename:join(["_build", "default", "lib", atom_to_list(App)]),
            case filelib:is_dir(filename:join(Lib, "ebin")) of
                true -> {ok, _} = xref:add_application(necto_layers, Lib);
                false -> io:format("Layer check: ~s not compiled, skipped.~n", [App])
            end
        end,
        Layers),
    {ok, Edges} = xref:q(necto_layers, "AE"),
    {ok, ModuleEdges} = xref:q(necto_layers, "ME"),
    Modules = application_modules(Layers),
    Bad = [{From, To} || {From, To} <- Edges, From =/= To,
                           not allowed(Layers, From, To),
                           not excepted(From, To, ModuleEdges, Modules)],
    xref:stop(necto_layers),
    case Bad of
        [] ->
            io:format("Layer check passed (~b applications).~n", [maps:size(Layers)]);
        _ ->
            [io:format("Layer violation: ~s (~s) calls ~s (~s)~n",
                       [F, maps:get(F, Layers), T, maps:get(T, Layers)])
             || {F, T} <- Bad],
            halt(1)
    end.

exceptions() ->
    [{opendsc_config_schema, opendsc_roles, "removed by C2"},
     {opendsc_config_schema, opendsc_sctp_params, "removed by C2"},
     {opendsc_config_store, opendsc_doic_sequence_store, "removed by C2"}].

application_modules(Layers) ->
    maps:fold(
        fun(App, _, Modules) ->
            Pattern = filename:join(["_build", "default", "lib", atom_to_list(App),
                                     "ebin", "*.beam"]),
            lists:foldl(
                fun(Path, Acc) ->
                    Acc#{list_to_atom(filename:basename(Path, ".beam")) => App}
                end,
                Modules, filelib:wildcard(Pattern))
        end,
        #{}, Layers).

excepted(From, To, ModuleEdges, Modules) ->
    Calls = [{Caller, Callee} || {Caller, Callee} <- ModuleEdges,
                                maps:get(Caller, Modules, undefined) =:= From,
                                maps:get(Callee, Modules, undefined) =:= To],
    Allowed = [{Caller, Callee} || {Caller, Callee, _} <- exceptions()],
    Calls =/= [] andalso lists:all(fun(Edge) -> lists:member(Edge, Allowed) end, Calls).

allowed(Layers, From, To) ->
    case {maps:find(From, Layers), maps:find(To, Layers)} of
        {{ok, core}, {ok, core}} -> true;
        {{ok, core}, {ok, _}} -> false;
        {{ok, stacks}, {ok, nf}} -> false;
        {{ok, stacks}, {ok, _}} -> true;
        {{ok, nf}, {ok, nf}} -> false;
        {{ok, nf}, {ok, _}} -> true;
        _ -> true
    end.

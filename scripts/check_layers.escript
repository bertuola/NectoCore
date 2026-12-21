#!/usr/bin/env escript
%%! -noshell
%% NectoCore layer check (constitution principles I and II).
%% Applications under apps/core may call only core; apps/stacks may call
%% stacks and core; apps/nf may call stacks and core, never another nf.
%% Applications outside apps/{core,stacks,nf} are ignored (pre-M2 layout).
%% Run after `rebar3 compile` (needs debug_info, set in erl_opts).
-mode(compile).

main(_) ->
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
    Bad = [{From, To} || {From, To} <- Edges, From =/= To, not allowed(Layers, From, To)],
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

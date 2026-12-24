#!/usr/bin/env escript
%%! -noshell
%% NectoCore layer check (constitution principles I and II).
%% Applications under apps/core may call only core; apps/stacks may call
%% stacks and core; apps/nf may call stacks, core and applications in the same NF.
%% Run after `rebar3 compile` (needs debug_info, set in erl_opts).
-mode(compile).

main(_) ->
    report_mix_projects(),
    Apps = applications(),
    case maps:size(Apps) of
        0 ->
            io:format("Layer check: no applications under apps yet.~n");
        _ ->
            check(Apps)
    end.

report_mix_projects() ->
    Projects = [filename:dirname(Path) || Path <- filelib:wildcard("apps/*/*/mix.exs")],
    [io:format("Mix project, not checked until C1: ~s~n", [filename:basename(Dir)])
     || Dir <- Projects, filelib:wildcard(filename:join([Dir, "src", "*.app.src"])) =:= []],
    ok.

applications() ->
    maps:from_list(
        [{list_to_atom(filename:basename(Path, ".app.src")), layer(Path)}
         || Path <- filelib:wildcard("apps/**/src/*.app.src"),
            not lists:any(fun(Part) -> lists:member(Part, ["_build", "deps", "tmp"]) end,
                          filename:split(Path))]).

layer(Path) ->
    case filename:split(Path) of
        ["apps", "core" | _] -> core;
        ["apps", "stacks" | _] -> stacks;
        ["apps", "nf" | _] -> nf;
        _ -> error({unclassified_application, Path})
    end.

check(Apps) ->
    Missing = [App || App <- maps:keys(Apps),
                      not filelib:is_dir(ebin(App))],
    case Missing of
        [] -> ok;
        _ ->
            [io:format("Layer check: ~s not compiled (missing ebin).~n", [App])
             || App <- Missing],
            halt(1)
    end,
    {ok, _} = xref:start(necto_layers),
    ok = xref:set_default(necto_layers, [{warnings, false}, {verbose, false}]),
    maps:foreach(
        fun(App, _) ->
            Lib = filename:join(["_build", "default", "lib", atom_to_list(App)]),
            {ok, _} = xref:add_application(necto_layers, Lib)
        end,
        Apps),
    {ok, ModuleEdges} = xref:q(necto_layers, "ME"),
    Modules = application_modules(Apps),
    Bad = [{From, To, FromApp, ToApp}
           || {From, To} <- ModuleEdges,
              {ok, FromApp} <- [maps:find(From, Modules)],
              {ok, ToApp} <- [maps:find(To, Modules)],
              FromApp =/= ToApp,
              not allowed(Apps, FromApp, ToApp)],
    xref:stop(necto_layers),
    case Bad of
        [] ->
            io:format("Layer check passed (~b applications).~n", [maps:size(Apps)]);
        _ ->
            [io:format("Layer violation: ~s (~s, ~s) calls ~s (~s, ~s)~n",
                       [F, FA, maps:get(FA, Apps, external),
                        T, TA, maps:get(TA, Apps, external)])
             || {F, T, FA, TA} <- Bad],
            halt(1)
    end.

ebin(App) ->
    filename:join(["_build", "default", "lib", atom_to_list(App), "ebin"]).

application_modules(Apps) ->
    {ok, [{_, Locked} | _]} = file:consult("rebar.lock"),
    Hex = [binary_to_atom(Name, utf8) || {Name, {pkg, _, _}, _} <- Locked],
    Otp = [list_to_atom(filename:basename(Path, ".app"))
           || Path <- filelib:wildcard(filename:join([code:lib_dir(), "*", "ebin", "*.app"]))],
    External = [list_to_atom(filename:basename(Path, ".app"))
                || Path <- filelib:wildcard("_build/default/lib/*/ebin/*.app"),
                   not lists:member(list_to_atom(filename:basename(Path, ".app")), Hex ++ Otp)],
    Ordered = lists:usort(External -- maps:keys(Apps)) ++ maps:keys(Apps),
    lists:foldl(
        fun(App, Modules) ->
            lists:foldl(
                fun(Path, Acc) ->
                    Acc#{list_to_atom(filename:basename(Path, ".beam")) => App}
                end,
                Modules, filelib:wildcard(filename:join(ebin(App), "*.beam")))
        end,
        #{}, Ordered).

nf_group(App) ->
    maps:get(App, #{opendsc => dra, opendsc_diameter => dra}, {application, App}).

allowed(Apps, From, To) ->
    case {maps:find(From, Apps), maps:find(To, Apps)} of
        {{ok, core}, {ok, core}} -> true;
        {{ok, core}, _} -> false;
        {{ok, stacks}, {ok, core}} -> true;
        {{ok, stacks}, {ok, stacks}} -> true;
        {{ok, stacks}, _} -> false;
        {{ok, nf}, {ok, nf}} -> nf_group(From) =:= nf_group(To);
        {{ok, nf}, {ok, _}} -> true;
        _ -> true
    end.

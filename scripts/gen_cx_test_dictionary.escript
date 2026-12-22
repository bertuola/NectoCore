#!/usr/bin/env escript
-mode(compile).

main([]) ->
    {ok, Started} = application:ensure_all_started(diameter),
    Out = filename:join(["test", "fixtures", "cx", "generated"]),
    ok = filelib:ensure_dir(filename:join(Out, "owner")),
    try
        lists:foreach(fun(Name) -> load_inherited(Name, Out) end, [
            "rfc7683_oc", "rfc7944", "etsi"
        ]),
        generate("ts29229_cx", Out, [indirect_inherits])
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

load_inherited(Name, Out) ->
    generate(Name, Out, []),
    Erl = filename:join(Out, Name ++ ".erl"),
    {ok, Module, Beam} = compile:file(Erl, [binary]),
    {module, Module} = code:load_binary(Module, Erl, Beam),
    ok = file:delete(Erl),
    ok = file:delete(filename:join(Out, Name ++ ".hrl")).

generate(Name, Out, Options) ->
    case
        diameter_make:codec(filename:join(["apps", "stacks", "necto_diameter", "dia", Name ++ ".dia"]), [
            {outdir, Out} | Options
        ])
    of
        ok ->
            ok;
        Error ->
            io:format(standard_error, "Cx test dictionary generation failed (~ts): ~tp~n", [
                Name, Error
            ]),
            halt(1)
    end.

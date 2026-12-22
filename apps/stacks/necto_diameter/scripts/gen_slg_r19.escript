#!/usr/bin/env escript
-mode(compile).

-define(DIA, "apps/stacks/necto_diameter/dia").
-define(GENERATED, "apps/stacks/necto_diameter/src/generated").

main([]) ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Out = filename:join([?GENERATED, "slg_r19"]),
        Temp = filename:join([?GENERATED, ".slg_inherited"]),
        ok = filelib:ensure_dir(filename:join(Out, "owner")),
        ok = filelib:ensure_dir(filename:join(Temp, "owner")),
        load_inherited_dictionary(filename:join(?DIA, "rfc7944.dia"), Temp),
        case diameter_make:codec(
            filename:join([?DIA, "ts29172_slg_r19.dia"]),
            [
                {outdir, Out},
                {name, "opendsc_slg_r19"},
                {prefix, "opendsc_slg_r19"},
                indirect_inherits
            ]
        ) of
            ok ->
                load_generated_dictionary("opendsc_slg_r19", Out);
            Error ->
                io:format(standard_error, "SLg dictionary generation failed: ~tp~n", [Error]),
                halt(1)
        end
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

load_inherited_dictionary(File, Out) ->
    case diameter_make:codec(File, [{outdir, Out}, indirect_inherits]) of
        ok ->
            ModuleName = filename:basename(File, ".dia"),
            load_generated_dictionary(ModuleName, Out);
        Error ->
            io:format(standard_error, "SLg inherited dictionary failed (~ts): ~tp~n", [
                File, Error
            ]),
            halt(1)
    end.

load_generated_dictionary(ModuleName, Out) ->
    Module = list_to_atom(ModuleName),
    ErlPath = filename:join(Out, ModuleName ++ ".erl"),
    case compile:file(ErlPath, [binary]) of
        {ok, Module, Binary} ->
            case code:load_binary(Module, ErlPath, Binary) of
                {module, Module} ->
                    ok;
                Error ->
                    io:format(standard_error, "SLg inherited load failed (~ts): ~tp~n", [
                        ModuleName, Error
                    ]),
                    halt(1)
            end;
        Error ->
            io:format(standard_error, "SLg inherited compile failed (~ts): ~tp~n", [
                ModuleName, Error
            ]),
            halt(1)
    end.

#!/usr/bin/env escript
-mode(compile).

-define(DIA, "apps/stacks/necto_diameter/dia").
-define(GENERATED, "apps/stacks/necto_diameter/src/generated").

main([]) ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Out = filename:join([?GENERATED, "s6a_r19"]),
        ok = filelib:ensure_dir(filename:join(Out, "owner")),
        load_inherited_dictionaries(Out),
        case diameter_make:codec(
            filename:join([?DIA, "ts29272_s6a_s13_r19.dia"]),
            [{outdir, Out}]
        ) of
            ok ->
                load_generated_dictionary("opendsc_s6a_r19.dia", Out),
                generate_s13_dictionary(),
                generate_cx_dictionary();
            Error ->
                io:format(standard_error, "S6a/S6d dictionary generation failed: ~tp~n", [
                    Error
                ]),
                halt(1)
        end
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

generate_s13_dictionary() ->
    Out = filename:join([?GENERATED, "s13_r19"]),
    ok = filelib:ensure_dir(filename:join(Out, "owner")),
    case diameter_make:codec(
        filename:join([?DIA, "ts29272_s13_r19.dia"]),
        [{outdir, Out}, indirect_inherits]
    ) of
        ok ->
            ok;
        Error ->
            io:format(standard_error, "S13/S13' dictionary generation failed: ~tp~n", [
                Error
            ]),
            halt(1)
    end.

generate_cx_dictionary() ->
    Out = filename:join([?GENERATED, "cx_r19"]),
    ok = filelib:ensure_dir(filename:join(Out, "owner")),
    case diameter_make:codec(
        filename:join([?DIA, "ts29229_cx.dia"]),
        [{outdir, Out}, {name, "opendsc_cx_r19"}, {prefix, "opendsc_cx_r19"}, indirect_inherits]
    ) of
        ok ->
            ok;
        Error ->
            io:format(standard_error, "Cx dictionary generation failed: ~tp~n", [Error]),
            halt(1)
    end.

load_inherited_dictionaries(Out) ->
    Files = [
        filename:join(?DIA, "rfc7683_oc.dia"),
        filename:join(?DIA, "rfc8583.dia"),
        filename:join(?DIA, "rfc4004_mip.dia"),
        filename:join(?DIA, "rfc7944.dia"),
        filename:join(?DIA, "etsi.dia")
    ],
    lists:foreach(
        fun(File) ->
            case diameter_make:codec(File, [{outdir, Out}]) of
                ok ->
                    load_generated_dictionary(File, Out);
                Error ->
                    io:format(standard_error, "Inherited dictionary generation failed (~ts): ~tp~n", [
                        File, Error
                    ]),
                    halt(1)
            end
        end,
        Files
    ).

load_generated_dictionary(File, Out) ->
    ModuleName = filename:basename(File, ".dia"),
    load_generated_module(ModuleName, Out).

load_generated_module(ModuleName, Out) ->
    Module = list_to_atom(ModuleName),
    ErlPath = filename:join(Out, ModuleName ++ ".erl"),
    case compile:file(ErlPath, [binary]) of
        {ok, Module, Binary} ->
            case code:load_binary(Module, ErlPath, Binary) of
                {module, Module} ->
                    ok;
                Error ->
                    io:format(standard_error, "Inherited dictionary load failed (~ts): ~tp~n", [
                        ModuleName, Error
                    ]),
                    halt(1)
            end;
        Error ->
            io:format(standard_error, "Inherited dictionary compile failed (~ts): ~tp~n", [
                ModuleName, Error
            ]),
            halt(1)
    end.

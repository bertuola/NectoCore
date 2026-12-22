#!/usr/bin/env escript
-mode(compile).

-define(DIA, "apps/stacks/necto_diameter/dia").
-define(GENERATED, "apps/stacks/necto_diameter/src/generated").

main([]) ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Out = filename:join([?GENERATED, "sh_r19"]),
        Temp = filename:join([?GENERATED, ".sh_inherited"]),
        CxOut = filename:join([?GENERATED, "cx_r19"]),
        ok = filelib:ensure_dir(filename:join(Out, "owner")),
        ok = filelib:ensure_dir(filename:join(Temp, "owner")),
        ok = filelib:ensure_dir(filename:join(CxOut, "owner")),
        load_inherited_dictionaries(Temp, CxOut),
        case diameter_make:codec(
            filename:join([?DIA, "ts29329_sh.dia"]),
            [{outdir, Out}, {name, "opendsc_sh_r19"}, {prefix, "opendsc_sh_r19"}]
        ) of
            ok ->
                ok;
            Error ->
                io:format(standard_error, "Sh dictionary generation failed: ~tp~n", [Error]),
                halt(1)
        end
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

load_inherited_dictionaries(Temp, CxOut) ->
    Files = [
        filename:join(?DIA, "rfc7683_oc.dia"),
        filename:join(?DIA, "rfc7944.dia"),
        filename:join(?DIA, "rfc8583.dia"),
        filename:join(?DIA, "etsi.dia"),
        filename:join(?DIA, "ts29229_cx.dia")
    ],
    lists:foreach(
        fun(File) ->
            OutputDir =
                case filename:basename(File) of
                    "ts29229_cx.dia" -> CxOut;
                    _ -> Temp
                end,
            case diameter_make:codec(File, [{outdir, OutputDir}, indirect_inherits]) of
                ok ->
                    ModuleName =
                        case filename:basename(File) of
                            "ts29229_cx.dia" -> "ts29229_cx";
                            _ -> filename:basename(File, ".dia")
                        end,
                    load_generated_dictionary(ModuleName, OutputDir);
                Error ->
                    io:format(standard_error, "Sh inherited dictionary failed (~ts): ~tp~n",
                              [File, Error]),
                    halt(1)
            end
        end,
        Files
    ).

load_generated_dictionary(ModuleName, Out) ->
    Module = list_to_atom(ModuleName),
    ErlPath = filename:join(Out, ModuleName ++ ".erl"),
    case compile:file(ErlPath, [binary]) of
        {ok, Module, Binary} ->
            case code:load_binary(Module, ErlPath, Binary) of
                {module, Module} -> ok;
                Error -> io:format(standard_error, "Sh inherited load failed (~ts): ~tp~n",
                                   [ModuleName, Error]), halt(1)
            end;
        Error ->
            io:format(standard_error, "Sh inherited compile failed (~ts): ~tp~n",
                      [ModuleName, Error]),
            halt(1)
    end.

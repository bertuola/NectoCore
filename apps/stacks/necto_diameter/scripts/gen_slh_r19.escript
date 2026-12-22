#!/usr/bin/env escript
-mode(compile).

-define(DIA, "apps/stacks/necto_diameter/dia").
-define(GENERATED, "apps/stacks/necto_diameter/src/generated").

main([]) ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Out = filename:join([?GENERATED, "slh_r19"]),
        ok = filelib:ensure_dir(filename:join(Out, "owner")),
        load_s6a_dictionary(),
        case diameter_make:codec(
            filename:join([?DIA, "ts29173_slh_r19.dia"]),
            [{outdir, Out}, {name, "opendsc_slh_r19"}, {prefix, "opendsc_slh_r19"},
                indirect_inherits]
        ) of
            ok ->
                load_generated_dictionary("opendsc_slh_r19", Out);
            Error ->
                io:format(standard_error, "SLh dictionary generation failed: ~tp~n", [Error]),
                halt(1)
        end
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

load_s6a_dictionary() ->
    Out = filename:join([?GENERATED, "s6a_r19"]),
    lists:foreach(
        fun(ModuleName) ->
            load_generated_dictionary(ModuleName, Out)
        end,
        ["rfc7683_oc", "rfc8583", "rfc4004_mip", "rfc7944", "etsi"]
    ),
    load_generated_dictionary("opendsc_s6a_r19", Out).

load_generated_dictionary(ModuleName, Out) ->
    Module = list_to_atom(ModuleName),
    ErlPath = filename:join(Out, ModuleName ++ ".erl"),
    case compile:file(ErlPath, [binary]) of
        {ok, Module, Binary} ->
            case code:load_binary(Module, ErlPath, Binary) of
                {module, Module} ->
                    ok;
                Error ->
                    io:format(standard_error, "SLh dictionary load failed (~ts): ~tp~n", [
                        ModuleName, Error
                    ]),
                    halt(1)
            end;
        Error ->
            io:format(standard_error, "SLh dictionary compile failed (~ts): ~tp~n", [
                ModuleName, Error
            ]),
            halt(1)
    end.

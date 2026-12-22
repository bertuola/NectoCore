#!/usr/bin/env escript
-mode(compile).

-define(DIA, "apps/stacks/necto_diameter/dia").
-define(GENERATED, "apps/stacks/necto_diameter/src/generated").

main([]) ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Out = filename:join([?GENERATED, "doic_rfc8581"]),
        ok = filelib:ensure_dir(filename:join(Out, "owner")),
        case diameter_make:codec(
            filename:join([?DIA, "opendsc_doic_rfc8581.dia"]),
            [{outdir, Out}]
        ) of
            ok ->
                ok;
            Error ->
                io:format(standard_error, "RFC 8581 dictionary generation failed: ~tp~n", [Error]),
                halt(1)
        end
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

#!/usr/bin/env escript
-mode(compile).

main([]) ->
    Out = filename:join(["test", "fixtures", "s6a", "generated"]),
    ok = filelib:ensure_dir(filename:join(Out, "owner")),
    case diameter_make:codec(filename:join(["test", "fixtures", "s6a", "opendsc_s6a.dia"]),
            [{outdir, Out}]) of
        ok -> ok;
        Error -> io:format(standard_error, "S6a test dictionary generation failed: ~tp~n", [Error]),
            halt(1)
    end.

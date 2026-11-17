#!/usr/bin/env escript
-mode(compile).

main([]) ->
    Out = filename:join(["test", "fixtures", "backend", "generated"]),
    ok = filelib:ensure_dir(filename:join(Out, "owner")),
    case diameter_make:codec(
        filename:join(["test", "fixtures", "backend", "opendsc_backend_test.dia"]),
        [{outdir, Out}]
    ) of
        ok ->
            ok;
        Error ->
            io:format(standard_error, "Synthetic backend dictionary generation failed: ~tp~n", [
                Error
            ]),
            halt(1)
    end.

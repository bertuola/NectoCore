-module(opendsc_trace_test_exporter).
-export([init/1, export/3, shutdown/1]).

init(disabled) ->
    ignore;
init({Mode, Pid}) ->
    {ok, {Mode, Pid}}.

export(Spans, _Resource, {capture, Pid}) ->
    ets:foldl(
        fun(Span, ok) ->
            Pid ! {exported_span, Span},
            ok
        end,
        ok,
        Spans
    );
export(_Spans, _Resource, {fail, Pid}) ->
    Pid ! export_failed,
    failed_not_retryable.

shutdown(_) ->
    ok.

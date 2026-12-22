-module(necto_trace_exporter).
-moduledoc """
OTLP trace exporter with payload-free failure diagnostics.

## Configuration

This module reads no configuration. The tracing provider supplies OTLP
exporter options at startup.
""".
-behaviour(otel_exporter_traces).
-export([init/1, export/3, shutdown/1]).

-doc "Initialize the OTLP exporter and report failures without exposing configuration. Introduced in 0.1.0.".
init(Options) ->
    try opentelemetry_exporter:init(Options) of
        {ok, _} = Result ->
            Result
    catch
        Class:Reason:Stack ->
            report_failure(export_setup_failed),
            erlang:raise(Class, Reason, Stack)
    end.

-doc "Export a batch and report failure without exposing collector or trace data. Introduced in 0.1.0.".
export(Spans, Resource, State) ->
    try opentelemetry_exporter:export(Spans, Resource, State) of
        ok ->
            ok;
        _Failure ->
            report_failure(export_failed),
            failed_retryable
    catch
        Class:Reason:Stack ->
            report_failure(export_failed),
            erlang:raise(Class, Reason, Stack)
    end.

-doc "Shut down the OTLP exporter. Introduced in 0.1.0.".
shutdown(State) ->
    opentelemetry_exporter:shutdown(State).

report_failure(Reason) ->
    necto_core_log:emit(<<"diameter.integration.error">>, #{reason => Reason}).

-module(opendsc).
-moduledoc <<
    "Public lifecycle API. Peer state is available only through structured logs.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration.\n"
>>.
-export([start/0, stop/0, status/0]).
-export_type([readiness_reason/0]).

-doc "Finite readiness reason codes exposed by `status/0`; values never contain operator paths or payloads. Introduced in 0.1.0.".
-type readiness_reason() :: startup_in_progress | shutting_down | startup_failed.

-doc "Start OpenDSC and its OTP dependencies, returning only after configuration startup enables dispatch; repeated start is idempotent. Introduced in 0.1.0.".
-spec start() -> ok | {error, term()}.
start() ->
    case application:ensure_all_started(opendsc) of
        {ok, _} ->
            await_dispatch_ready(erlang:monotonic_time(millisecond) + 30000);
        {error, Reason} ->
            opendsc_log:emit(<<"diameter.integration.error">>, #{reason => startup_failed}),
            {error, Reason}
    end.

await_dispatch_ready(Deadline) ->
    case whereis(opendsc_config_guard) of
        undefined ->
            wait_for_dispatch(Deadline);
        _ ->
            case guard_dispatch_allowed() of
                true ->
                    ok;
                false ->
                    wait_for_dispatch(Deadline)
            end
    end.

guard_dispatch_allowed() ->
    try opendsc_config_guard:dispatch_allowed() of
        Allowed -> Allowed
    catch
        exit:{noproc, _} -> false;
        exit:{normal, _} -> false;
        exit:{timeout, _} -> false
    end.

wait_for_dispatch(Deadline) ->
    case Deadline - erlang:monotonic_time(millisecond) of
        Remaining when Remaining > 0 ->
            timer:sleep(min(10, Remaining)),
            await_dispatch_ready(Deadline);
        _ ->
            opendsc_log:emit(<<"diameter.integration.error">>, #{
                reason => startup_confirmation_failed
            }),
            {error, startup_confirmation_timeout}
    end.

-doc "Disconnect peers and stop only OpenDSC, preserving shared dependencies. Introduced in 0.1.0.".
-spec stop() -> ok | {error, term()}.
stop() ->
    case whereis(opendsc_service) of
        undefined ->
            stop_application();
        _ ->
            case opendsc_service:stop() of
                ok -> stop_application();
                {error, _} = Error -> Error
            end
    end.

stop_application() ->
    case application:stop(opendsc) of
        {error, {not_started, opendsc}} ->
            ok;
        {error, _} = Error ->
            opendsc_log:emit(<<"diameter.integration.error">>, #{reason => application_stop_failed}),
            Error;
        ok ->
            ok
    end.

-doc "Return the local liveness, readiness, lifecycle phase, and bounded readiness reason codes. Returns `{error, not_started}` when the lifecycle owner is unavailable. Introduced in 0.1.0.".
-spec status() ->
    {ok, #{
        liveness := alive,
        readiness := ready | not_ready,
        phase := starting | ready | stopping | stopped,
        reasons := [readiness_reason()]
    }}
    | {error, not_started}.
status() ->
    case opendsc_lifecycle:status() of
        {error, not_started} ->
            {error, not_started};
        Status ->
            {ok, maps:with([liveness, readiness, phase, reasons], Status)}
    end.

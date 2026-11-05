-module(opendsc).
-moduledoc <<
    "Public lifecycle API. Peer state is available only through structured logs.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration.\n"
>>.
-export([start/0, stop/0]).

-doc "Start OpenDSC and its OTP dependencies; repeated start is idempotent. Introduced in 0.1.0.".
-spec start() -> ok | {error, term()}.
start() ->
    case application:ensure_all_started(opendsc) of
        {ok, _} ->
            ok;
        {error, Reason} ->
            opendsc_log:emit(<<"diameter.integration.error">>, #{reason => startup_failed}),
            {error, Reason}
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

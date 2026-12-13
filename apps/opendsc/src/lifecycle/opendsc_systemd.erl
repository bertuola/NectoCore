-module(opendsc_systemd).
-moduledoc """
Isolate OpenDSC's systemd notification and watchdog calls from lifecycle state.

The pinned `systemd` application must be started by OTP before these functions
are called. With no systemd notify socket, the package safely ignores
notifications.

## Configuration

This module reads no configuration.
""".

-export([starting/0, ready/0, stopping/0, status/1, watchdog/0]).

-type status_phase() :: starting | ready | stopping | draining.

-doc "Send a non-ready startup status to systemd. Returns `ok` after the package handles the notification. Introduced in 0.1.0.".
-spec starting() -> ok.
starting() ->
    status(starting).

-doc "Send STATUS=Ready and READY=1 after local readiness is established. Returns `ok` after notification. Introduced in 0.1.0.".
-spec ready() -> ok.
ready() ->
    ok = status(ready),
    systemd:notify(ready).

-doc "Send STATUS=Stopping and STOPPING=1 before managed shutdown work begins. Returns `ok` after notification. Introduced in 0.1.0.".
-spec stopping() -> ok.
stopping() ->
    ok = status(stopping),
    systemd:notify(stopping).

-doc "Send a bounded operator-facing lifecycle status to systemd. Returns `ok`; arbitrary text is not accepted. Introduced in 0.1.0.".
-spec status(status_phase()) -> ok.
status(starting) ->
    systemd:notify({status, "Starting"});
status(ready) ->
    systemd:notify({status, "Ready"});
status(stopping) ->
    systemd:notify({status, "Stopping"});
status(draining) ->
    systemd:notify({status, "Draining"}).

-doc "Trigger a watchdog notification through the pinned systemd package. Returns `ok`. Introduced in 0.1.0.".
-spec watchdog() -> ok.
watchdog() ->
    systemd:watchdog(ping).

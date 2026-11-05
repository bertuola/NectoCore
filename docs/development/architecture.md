# Internal architecture

This page describes the F1 implementation, not a future multi-node or
production deployment architecture.

## Supervision tree

<!-- example: illustrative; reason: explanatory supervision diagram, not executable input -->
```text
opendsc_app
└── opendsc_sup (rest_for_one; intensity 3 in 10 seconds)
    ├── opendsc_registry (gen_server; owns private ETS)
    └── opendsc_service (gen_server; owns Diameter service)
        └── OTP diameter peer FSMs and TCP transports
```

`opendsc_app` saves the current default logger formatter and primary level,
installs the OpenDSC formatter, validates bootstrap configuration, decodes the
startup peer file, and starts the supervisor. The registry starts first so
transport startup and callbacks can synchronously record state. A registry
failure restarts the following service child under `rest_for_one`; a service
failure does not restart the registry.

## Process and state ownership

- `opendsc_service` starts the OTP Diameter service, configures the listener
  and outbound transports, subscribes to Diameter events, and coordinates
  bounded shutdown.
- `opendsc_registry` serializes connection ownership, endpoint observations,
  inbound peer reservations, admission, lifecycle events, and terminal-event
  joins. Its private ETS table is owned by the registry process; callers use
  synchronous messages rather than reading the table directly.
- OTP Diameter owns each peer state machine, capabilities exchange, watchdog,
  reconnect timers, framing, and protocol codec.
- `opendsc_transport` and `opendsc_socket` adapt OTP transport startup and
  observe actual local/remote socket endpoints without taking over TCP
  ownership or framing.
- `opendsc_app` owns logger formatter/level restoration around application
  start and stop. The registry does not own logger configuration.

The registry's connection records distinguish configured peer identity from
CER/CEA-observed identity and actual socket endpoints. Missing values remain
null in event context; the ETS state is not a supported management API.

## Failure and teardown boundaries

Bootstrap validation, whole-file peer JSON failures, listener bind failures,
and integration failures are returned or logged explicitly. Invalid individual
peer entries are skipped with a reason-bearing, payload-free event. Application
requests are not routed in F1; see [event processing](event-processing.md).

Shutdown is coordinated by `opendsc_service` and the registry rather than by
sequential peer waits. The outer application callback restores the previous
logger state. See the [F1 lifecycle guide](../operations/lifecycle.md) for
deadlines and failure behavior.

## Deferred design

F3 introduces routing state; F5 adds an alarm process; F10 adds a runtime
configuration manager; F11 adds readiness and operational lifecycle support;
F13 adds backend processes; F15 adds management APIs. No such process, table,
or API is present in the F1 architecture.

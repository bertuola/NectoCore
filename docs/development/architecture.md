# Internal architecture

This page describes F1 ownership, F3 realm relaying, and the F6 routing model
in progress, not an accepted multi-node or production deployment architecture.

## Source layout

The project is one OTP application. Keep `opendsc.app.src`, the public
`opendsc` entry point, application/bootstrap modules and top-level supervisor
at the root of `src/`. Group implementation modules by responsibility:
alarm management in `src/alarms/` (`disk/` and `history/` for those
subsystems), structured logging in `src/logging/`, Diameter service/callback
modules in `src/diameter/`, peer state in `src/peer/`, route helpers in
`src/routing/`, and transport adapters in `src/transport/`. Directory
organization does not change Erlang module names or create additional OTP
applications.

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
startup peer/route file once, and starts the supervisor. The registry starts first so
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
- `opendsc_routing` is a pure envelope/route helper. It compiles retained peer
  ids and Origin-Hosts into immutable realm/Application-Id routes and holds no
  live peer state. Ordered AVP rules compile against Application-Id dictionaries;
  unsupported or ambiguous selectors skip only their route without exposing
  literals.
- `opendsc_diameter_cb` owns request-local relay context and the narrow public
  `diameter:call/4` adapter. Explicit candidate owners are constrained by the
  registry admission view, public Diameter connection watchdog state and
  exchanged AppIds at selection time. OTP still owns encoding, peer FSMs,
  transaction correlation and each attempt's timer. The callback's immutable
  context drives one public call per distinct peer attempt, not a new process
  or transaction store. Route timeouts default to 1000 ms (100..5000) per
  attempt; there is no total deadline. Connection retries are always enabled,
  while timeout and E-bit/exact-base-Result-Code retries are route opt-ins.

The registry's connection records distinguish configured peer identity from
CER/CEA-observed identity and actual socket endpoints. Missing values remain
null in event context; the ETS state is not a supported management API.

## Failure and teardown boundaries

Bootstrap validation, whole-file peer JSON failures, listener bind failures,
and integration failures are returned or logged explicitly. Invalid individual
peer/route entries are skipped with a reason-bearing, payload-free event.
F1 base callbacks retain rejection behavior. The relay callback applies F6
Destination-Host, ordered exact/AVP, wildcard/default, priority and weight
rules. A matched ineligible pool stops with 3002. Direct connection failures
may enter the selected named/default pool; direct timeout/error answers do not
retry. OTP owns individual transactions; the callback owns bounded retry policy.
See [event processing](event-processing.md).

Shutdown is coordinated by `opendsc_service` and the registry rather than by
sequential peer waits. The outer application callback restores the previous
logger state. See the [F1 lifecycle guide](../operations/lifecycle.md) for
deadlines and failure behavior.

## Deferred design

F3 and F6 introduce immutable route configuration and per-request context, not
a new process, ETS table, custom codec or transaction store. F5 adds an alarm
process; F10 adds a runtime
configuration manager; F11 adds readiness and operational lifecycle support;
F13 adds backend processes; F15 adds management APIs. No such process, table,
or API is implied by current relay support.

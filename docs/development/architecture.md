# Internal architecture

This page describes the current single-node implementation, including F10
runtime-configuration, F17 observability and F18 S13 work in progress.
F10/F17/F18 acceptance, independent interoperability and production
deployment remain open.

## Source layout

The project is one OTP application. Keep `opendsc.app.src`, the public
`opendsc` entry point, application/bootstrap modules and top-level supervisor
at the root of `src/`. Group implementation modules by responsibility:
configuration schema, store and guard in `src/config/`; alarm management in
`src/alarms/` (`disk/` and `history/` for those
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
    ├── opendsc_config_guard (lifecycle guard)
    ├── opendsc_config (single configuration writer)
    ├── opendsc_state_store_ets
    ├── opendsc_backend_store
    ├── opendsc_registry (gen_server; owns private ETS)
    ├── opendsc_alarm_sup (Linux)
    ├── opendsc_backend_health (Linux)
    ├── opendsc_runtime_sup (Linux; coordinated restart)
    │   ├── opendsc_audit_sup
    │   └── opendsc_service (owns Diameter peer FSMs and transports)
    └── opendsc_capture (final Linux child; failure cannot restart Diameter)
```

`opendsc_app` saves the current default logger formatter and primary level,
installs the OpenDSC formatter, validates bootstrap and protected storage, and
starts the supervisor. The configuration authority selects and prepares a
valid primary, seed or last-known-good document before the registry and service
start. After resources succeed, the application commits the boot snapshot.
Dispatch remains fenced until public application-start confirmation; the
`opendsc:start/0` wrapper waits for it, with a bounded confirmation timeout.
Outbound connectivity is independent of local startup readiness.

The guard also starts an independently monitored enforcer outside this tree.
Its deadline survives guard or application teardown. Registry failure restarts
the following children under `rest_for_one`; they obtain the latest desired
configuration rather than a captured startup peer list. An unexpected
operational authority or guard loss follows the fatal fence path, not an
ordinary stale-configuration recovery.
On Linux, loss of the audit owner or service restarts the coordinated runtime
and capture, while capture failure alone does not restart Diameter. The
F26 authority and not-ready service gate remain unimplemented.

## Process and state ownership

- `opendsc_service` starts the OTP Diameter service, configures the listener
  and outbound transports, owns dedicated listener/connect Ref inventory,
  subscribes to Diameter events, and coordinates targeted and global shutdown.
- `opendsc_config` serializes version-checked updates, warm action records,
  compensation, history and persistence obligations. It publishes only a
  complete committed immutable snapshot; live sockets and peer state are not
  part of that snapshot. `opendsc_config_schema` validates complete documents,
  and `opendsc_config_store` protects and publishes the durable artifacts.
- `opendsc_config_guard` and its independent enforcer monitor lifecycle and
  uncertain effects. They do not own configuration writes. Failed restoration
  or uncertain action completion fences dispatch and initiates bounded fatal
  node shutdown.
- `opendsc_registry` serializes connection ownership, endpoint observations,
  inbound peer reservations, admission, lifecycle events, and terminal-event
  joins. Its private ETS table is owned by the registry process; callers use
  synchronous messages rather than reading the table directly.
- OTP Diameter owns each peer state machine, capabilities exchange, watchdog,
  reconnect timers, framing, and protocol codec.
- `opendsc_transport`, `opendsc_socket` and SCTP adapters observe actual
  local/remote socket endpoints without taking over transport framing.
- `opendsc_app` owns logger formatter/level restoration around application
  start and stop. The registry does not own logger configuration.
- `opendsc_routing` is a pure envelope/route helper. It compiles retained peer
  ids and Origin-Hosts into immutable realm/Application-Id routes and holds no
  live peer state. Ordered AVP rules compile against Application-Id dictionaries;
  under F10, validation or compiler diagnostics reject the complete candidate
  without exposing configured literals.
- `opendsc_diameter_cb` owns request-local relay context and the narrow public
  `diameter:call/4` adapter. Explicit candidate owners are constrained by the
  registry admission view, public Diameter connection watchdog state and
  exchanged AppIds at selection time. OTP still owns encoding, peer FSMs,
  transaction correlation and each attempt's timer. The callback's immutable
  context pins the captured snapshot's routes and peer revisions across
  retries. It drives one public call per distinct peer attempt, not a new
  transaction store. Route timeouts default to 1000 ms (100..5000) per
  attempt; there is no total deadline. Connection retries are always enabled,
  while timeout and E-bit/exact-base-Result-Code retries are route opt-ins.
- `opendsc_trace` uses a dedicated always-on OpenTelemetry provider, bounded
  asynchronous OTLP/HTTP export, and explicit context attach/detach across
  relay and backend workers. Only configured peer/application/command values,
  fixed outcomes and a SHA-256 Session-Id hash are eligible span attributes.
  The exporter endpoint and authorization secret reference come from the
  validated bootstrap snapshot; the secret value is read from the deployment
  environment and is never logged or exported as telemetry. `opendsc_log`
  adds canonical trace/span IDs only while a valid span is active.
- The F18 S13 dictionary uses Application-Id 16777252 and a distinct OTP
  alias; it inherits reviewed common S6a definitions without merging the
  application dictionaries. ECR validation, relay/proxy decisions and local
  EIR delivery stay within the callback, F10 snapshot, F12 policy and F13
  backend boundaries. `opendsc_capture_redactor` force-masks ECR equipment
  identifiers in both capture modes and rejects unsafe packets before
  persistence. See [ADR-0020](../adr/0020-f18-s13-dictionary-privacy.md).

The registry's connection records distinguish configured peer identity from
CER/CEA-observed identity and actual socket endpoints. Missing values remain
null in event context; the ETS state is not a supported management API.

## Failure and teardown boundaries

Bootstrap validation, whole-file peer JSON failures, listener bind failures,
and integration failures are returned or logged explicitly. F10 rejects a
whole operational candidate when any peer or route is invalid. If the primary
is unusable, startup may use a validated last-known-good copy without
automatically repairing the primary; neither usable source means startup fails.
Source selection checks SCTP availability, but an actual listener bind failure
after selection still fails startup without trying the recovery source.
F1 base callbacks retain rejection behavior. The relay callback applies F6
Destination-Host, ordered exact/AVP, wildcard/default, priority and weight
rules. A matched ineligible pool stops with 3002. Direct connection failures
may enter the selected named/default pool; direct timeout/error answers do not
retry. OTP owns individual transactions; the callback owns bounded retry policy.
See [event processing](event-processing.md).

Shutdown is coordinated by `opendsc_service` and the registry rather than by
sequential peer waits. The outer application callback restores the previous
logger state. See the [F1 lifecycle guide](../operations/lifecycle.md) for
deadlines and failure behavior. Warm removal uses the same OTP disconnect
callback with cause 2 (RFC 6733 sections 5.4.2-5.4.5), while leaving
unchanged dedicated peer Refs in place. Warm actions are compensated in reverse
on known failure; incomplete or uncertain restoration is fail-closed.

## In-node backends and deferred design

F3 and F6 introduce per-request routing context, not a custom codec or
transaction store. F10's core Erlang configuration API is in progress, not
a REST or CLI interface. F11 adds readiness and operational lifecycle support.
F13 implements in-node backend behavior and hosted-identity services in part;
its alarm, event, documentation and ordered local-acceptance gates remain
open. Independent-stack interoperability is optional. F15 adds management
APIs. F9 TLS implementation is deferred while the T004
certificate/session-to-Diameter-owner handoff blocker remains unresolved.

# Architecture

**Status:** F1 is a locally implemented TCP peer-connectivity foundation; F3
realm relay routing is in progress with acceptance gates open. This is not a
production-ready routing agent; no F1/F2 formal closure or release is claimed.

## Current process and ownership model

`opendsc:start/0` starts the OTP application. The application callback preserves
the current default logger configuration, installs the payload-free JSON
formatter, validates bootstrap settings, reads peers and routes once, and starts
the supervisor. Invalid bootstrap configuration or an unreadable/malformed peer
file fails startup; an absent file warns and starts with empty peers and routes.

The supervisor uses `rest_for_one` ordering:

1. `opendsc_registry` owns serialized connection associations, inbound admission
   reservations, terminal-event joins, and a private ETS table containing live
   connection context.
2. `opendsc_service` owns the OTP Diameter service, listener, outbound
   transports, subscription, and bounded shutdown coordination.

The service relies on OTP `diameter` for the Diameter peer state machines,
protocol encoding, capabilities exchange, watchdog timers, and retry behavior.
`opendsc_transport` associates each Diameter peer process with its transport;
`opendsc_socket` delegates to `gen_tcp` while recording the actual socket
endpoints before the connection proceeds. The registry combines those observed
endpoints with configured peer entries and exchanged CER/CEA identities. It
does not expose the ETS table as a public status API.

<!-- example: illustrative; reason: component ownership diagram, not executable input -->
```mermaid
flowchart TD
    API["opendsc:start / opendsc:stop"] --> APP["OTP application and configuration"]
    APP --> SUP["rest_for_one supervisor"]
    SUP --> REG["Registry and private connection table"]
    SUP --> SVC["Diameter service and transports"]
    SVC --> TCP["diameter_tcp through observed gen_tcp sockets"]
    TCP --> REG
    SVC --> CB["Capabilities, disconnect, and request callbacks"]
    CB --> REG
    CB --> ROUTE["Pure immutable realm-route and envelope helper"]
    CB --> CALL["Public diameter:call transaction adapter"]
    CALL --> SVC
    REG --> LOG["Allowlisted structured JSON events"]
```

## Delivered protocol boundary

F1 admits inbound connections only when the received Origin-Host, Origin-Realm,
and actual TCP source address match one configured inbound peer. Outbound CEA
identity is checked against its configured peer. Rejected inbound peers receive
CEA 3010; duplicate inbound connections close without displacing the existing
connection.

The F1 base path retains its non-routing 3002 boundary. F3's relay path validates
only the minimum base routing envelope and matches Destination-Realm to one
configured peer. Application commands and payload remain opaque; the test-only
S6a/S6d ULR/AIR dictionary is not a production payload decoder.

The immutable route map contains configuration, never live connectivity.
The registry remains the admission/association owner. Each send rechecks the
exact target against admitted ownership, the public Diameter connections view's
`watchdog=okay` state, exchanged application capabilities, and ingress/visited
exclusions. Explicit `{peer, Owner}` candidates alone do not ensure eligibility.
There is no alternate target, failover, session affinity or duplicate cache.

The approved public `diameter:call/4` adapter uses the existing base alias with
tagged per-request callback context; OTP's public call refuses the relay alias.
OTP owns encoding, outgoing hop generation, transaction matching and the 5000ms
answer timeout. The adapter appends the immediate exchanged sender's Origin-Host
as Route-Record and restores the incoming answer hop in the raw header/AVP
response. It does not own a codec, hop table or new process.
Local errors preserve ordered Proxy-Info, which the pinned OTP relay wrapper
otherwise drops on late generated errors. See [ADR 0007](adr/0007-realm-relay-routing.md).

Own loops yield 3005 before unknown realm (3003). Local destination, unusable/
ineligible/source/visited target and delivery/timeout failures yield 3002.
Mandatory protocol errors retain precedence. Error answers from the target
are passed through. Safe routing events hash Session-Id, never payload;
bounded telemetry is send intent, not successful delivery.
The supported runtime transport remains TCP over IPv4 or IPv6.

## Current and future architecture

- F6 adds full routing precedence, selection and failover; F3 is realm-only.
- F5 includes a supervised alarm manager, SASL alarm adapter, environmental
  recovery and persistent transition history. Linux starts F5 only after
  history-path and independently supervised sampler preflight; Windows keeps
  normal application startup with F5 disabled. Feature acceptance remains open.
- F8 and F9 add SCTP and TLS respectively.
- F10 adds runtime configuration; F1 configuration is read at startup.
- F11 adds readiness integration, request draining, backup, and upgrade
  lifecycle.
- F13 and F16 add in-node and REST backends; neither exists in F1.
- F15 and F17 add operator APIs and observability interfaces.

These are roadmap items, not components or guarantees of the current release.

## Source layout

The repository remains one OTP application. Root `src/` contains the
application resource, public entry point, bootstrap configuration and
supervisor. Implementation modules are grouped by responsibility:
`src/alarms/` contains alarm management, with disk sampling under `disk/` and
persistent history under `history/`; `src/logging/` contains structured
logging; and `src/diameter/`, `src/peer/`, `src/routing/` and `src/transport/`
contain their corresponding protocol and connectivity modules. Erlang module
names and public APIs do not encode these directory paths.

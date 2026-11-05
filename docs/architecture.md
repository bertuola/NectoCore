# Architecture

**Status:** F1 is a locally implemented TCP peer-connectivity foundation. It is
not a production-ready routing agent, and no F2 acceptance or release is claimed.

## Current process and ownership model

`opendsc:start/0` starts the OTP application. The application callback preserves
the current default logger configuration, installs the payload-free JSON
formatter, validates bootstrap settings, reads the startup peer file, and starts
the supervisor. Invalid bootstrap configuration or an unreadable/malformed peer
file fails startup; an absent peer file warns and starts with an empty peer set.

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
    REG --> LOG["Allowlisted structured JSON events"]
```

## Delivered protocol boundary

F1 admits inbound connections only when the received Origin-Host, Origin-Realm,
and actual TCP source address match one configured inbound peer. Outbound CEA
identity is checked against its configured peer. Rejected inbound peers receive
CEA 3010; duplicate inbound connections close without displacing the existing
connection.

F1 does not route application requests. Valid requests receive a correlated
DIAMETER_UNABLE_TO_DELIVER (3002) response; mandatory protocol validation
errors retain their protocol result. Rejection events contain command,
application, result, and safe connection context, not AVP values or application
payload. The supported runtime transport is TCP over IPv4 or IPv6.

## Explicitly future architecture

- F3 adds request routing; F1's request-rejection behavior remains until then.
- F5 adds an alarm manager; current conditions are structured log events only.
- F8 and F9 add SCTP and TLS respectively.
- F10 adds runtime configuration; F1 configuration is read at startup.
- F11 adds readiness integration, request draining, backup, and upgrade
  lifecycle.
- F13 and F16 add in-node and REST backends; neither exists in F1.
- F15 and F17 add operator APIs and observability interfaces.

These are roadmap items, not components or guarantees of the current release.

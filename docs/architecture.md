# Architecture

**Status:** F1 is a locally implemented TCP peer-connectivity foundation; F3
relay routing is locally accepted and F6 runtime integration has focused
OTP 29.1.2 verification with
acceptance gates open. F10 runtime configuration is implemented in part and
under verification, not accepted or deployable. This is not a production-ready
routing agent; no F1/F2 formal closure or release is claimed.

## Current process and ownership model

`opendsc:start/0` starts the OTP application. The application callback preserves
the current default logger configuration, installs the payload-free JSON
formatter, validates bootstrap and protected storage, and starts the supervisor.
The configuration owner selects a validated primary, seed or last-known-good
source. Invalid entries reject the complete source; no usable source fails
startup rather than starting with empty peers. Source selection checks SCTP
capability, but an actual listener bind failure after selection still fails
startup without retrying another source.

The supervisor uses `rest_for_one` ordering:

1. `opendsc_config_guard` monitors the configuration authority and arms an
   independent fail-closed enforcer for uncertain changes.
2. `opendsc_config` owns serialized writes, prepared snapshots, history and
   persistence obligations.
3. `opendsc_registry` owns serialized connection associations, inbound admission
   reservations, terminal-event joins, and a private ETS table containing live
   connection context.
4. `opendsc_alarm_sup` supervises the Linux alarm subsystem.
5. `opendsc_service` owns the OTP Diameter service, dedicated listeners, outbound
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
    SUP --> GUARD["Configuration guard"]
    GUARD --> ENF["Independent fatal-deadline enforcer"]
    SUP --> CFG["Single configuration authority"]
    CFG --> STORE["Protected primary, history and recovery store"]
    CFG --> SNAP["Committed immutable snapshot"]
    SUP --> REG["Registry and private connection table"]
    SUP --> SVC["Diameter service and transports"]
    SUP --> ALARM["Alarm supervisor on Linux"]
    SVC --> TRANSPORT["OTP TCP/SCTP with observed socket endpoints"]
    TRANSPORT --> REG
    SVC --> CB["Capabilities, disconnect, and request callbacks"]
    SNAP --> CB
    CB --> REG
    CB --> ROUTE["Pure immutable realm/Application-Id routing helper"]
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
only the minimum base routing envelope; F6 extends route matching with
Destination-Host, Destination-Realm and Application-Id precedence, default
routing, ordered typed AVP predicates, priority and weighted peer selection.
Payload AVPs remain opaque unless a rule decodes a selected dictionary path;
matching never rewrites the original AVPs. F6 adds no production 3GPP dictionary;
the S6a/S6d and synthetic application dictionaries are test fixtures.

The immutable snapshot contains prepared route and peer configuration, never
live connectivity. Each request captures one snapshot and retains its peer
definition revisions for selection and retries across a later commit.
The registry remains the admission/association owner. Candidate selection
rechecks configured identity, admitted ownership, the public Diameter
connections view's `watchdog=okay` state, exchanged application capabilities,
and ingress/visited exclusions. Explicit `{peer, Owner}` candidates alone do
not ensure eligibility. F6 selects the highest-priority eligible peer and
weights ties; pending requests may fail over to an alternate eligible peer.
There is no session-affinity or duplicate cache.

The approved public `diameter:call/4` adapter uses the existing base alias with
tagged per-request callback context; OTP's public call refuses the relay alias.
OTP owns encoding, outgoing hop generation, transaction matching and each
attempt's timer. The callback keeps immutable request-local retry state and
makes a separate public call per distinct peer attempt; it does not delegate
Result-Code retry policy to OTP's transport failover callback. Route timeouts
default to 1000 ms (100..5000), including legacy routes; there is no separate
total request deadline. The adapter appends the immediate exchanged sender's Origin-Host
as Route-Record and restores the incoming answer hop in the raw header/AVP
response. It does not own a codec, hop table or new process.
Local errors preserve ordered Proxy-Info, which the pinned OTP relay wrapper
otherwise drops on late generated errors. See [ADR 0007](adr/0007-realm-relay-routing.md).

Own loops yield 3005 before unknown realm (3003). Local destination, unusable/
ineligible/source/visited target and delivery/timeout failures yield 3002.
Mandatory protocol errors retain precedence. Error answers from the target
are passed through unless the matched route opts into exact base Result-Code
retry with E set. Connection failure always permits a distinct alternate;
timeout retries require `on_timeout`. Direct-host attempts retry only on
connection failure into a matching named/default pool. Initial Result-Code
exhaustion preserves its first triggering answer; other exhaustion yields 3002.
Every alternate sets T. Safe routing events hash Session-Id, never payload
or configured predicate literals;
bounded telemetry is send intent, not successful delivery.
TCP and SCTP use OTP transport ownership; F8 and interoperability acceptance
remain open. F9 TLS implementation is deferred while the T004 handoff blocker
remains unresolved, and F9 must not be enabled as part of F10.

## Current and future architecture

- F6 implements routing precedence, typed AVP matching, selection and failover;
  focused runtime tests pass, but full acceptance is pending. See the
  [routing reference](operations/routing.md) and
  [verification record](https://github.com/bertuola/OpenDSC/blob/main/specs/006-routing-model/quickstart.md).
  F3 remains the one-peer-per-realm compatibility subset with F6's new timeout.
- F5 includes a supervised alarm manager, SASL alarm adapter, environmental
  recovery and persistent transition history. Linux starts F5 only after
  history-path and independently supervised sampler preflight. The legacy
  Windows compatibility path keeps application startup with F5 disabled;
  Windows is not a supported target. Feature acceptance remains open.
- F8 SCTP is in progress; F9 TLS implementation is deferred while the T004
  certificate/session-to-Diameter-owner handoff blocker remains unresolved.
- F10 implements a local version-checked core configuration API, dedicated
  listener ownership, compensation, persistence and recovery with focused
  evidence. Its complete acceptance gates remain open.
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

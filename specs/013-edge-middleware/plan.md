# Implementation Plan: Edge Middleware with In-Node Backends

**Branch**: `013-edge-middleware` | **Date**: 2026-11-16 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `/specs/013-edge-middleware/spec.md`

## Summary

Add local Diameter delivery as a middleware routing outcome. Bind backend
modules to hosted local identities and applications, advertise those
applications to peers, and deliver requests only after the existing common
edge pipeline. Run backend callbacks under monitoring and a configured
deadline; construct validated protocol answers centrally. Backend-originated
requests use `diameter:call/4` and the existing routing/eligibility logic.
Middleware requests use a bounded, volatile, storage-behavior-backed duplicate
store; relay and proxy paths retain their existing forwarding behavior.

## Technical Context

**Language/Version**: Erlang/OTP 29.1.2; rebar3 3.28.0.

**Primary Dependencies**: OTP `diameter` 2.7.2, existing `opendsc` application,
F10 configuration authority, F12 screening/validation, F6 routing, SASL alarm
manager, and the existing JSON/event catalogue tooling. Backend implementations
are separate OTP applications in the release. No new dependency.

**Storage**: Versioned F10 JSON operational configuration and immutable
snapshot; volatile duplicate state behind one storage behavior with an
ETS-backed implementation. No duplicate or application session state is
persisted.

**Testing**: EUnit and PropEr for contract/schema/store properties; Common Test
with synthetic loopback Diameter peers for capabilities, local delivery,
answers, backend-originated CLR, duplicate races, deadlines and shutdown.
Pinned OTP only counts as required evidence; maintain the combined 80%
handwritten-core coverage gate.

**Target Platform**: Linux on pinned OTP 29.1.2. Preserve existing behavior
for supported transports; do not claim independent F7 interoperability as
passed by the F13 loopback tests.

**Project Type**: Erlang/OTP Diameter controller with release-level backend
applications.

**Performance Goals**: No throughput target. Enforce the documented global
10,000-record duplicate-store bound and per-request deadline.

**Constraints**: Keep OTP Diameter as owner of codec, peer FSM, transport,
transaction correlation and per-attempt timers. Configure
`decode_format = map` and strict arity checking; the public backend message
contract is OTP's `[MessageName | AvpMap]` form, with grouped AVPs in the same
form. Preserve F6 precedence and failover, F11 drain/exactly-once completion,
F12 edge admission/screening/validation, privacy-safe event allowlists, F10
atomic configuration publication, and relay/proxy duplicate forwarding.
Resolve configured backend modules only from existing atoms, verify their
behavior at startup, and fail the associated service visibly on invalid
modules. Do not compile the core against backend modules. F13 does not use
`diameter_dist:route_session/2`; if that API is introduced later, the runtime
baseline must retain Diameter 2.7.2 or later (OTP 29.0.4+).

**Scale/Scope**: In-node backends in separate OTP applications in the same
release; configured hosted identities and Application-Ids; 10,000 in-flight
plus completed duplicate records globally. REST is F16; topology hiding is
F14; session affinity and durable application state are later features.

## Constitution Check

**Pre-research assessment: PASS.** No principle exception is proposed.

| Principles | Required evidence |
|---|---|
| I, II | Verify RFC 6733 local-delivery, answer and capability behavior; use public OTP Diameter APIs only. |
| III, IV, V | Keep backend modules out of core compile dependencies; use a single edge pipeline and documented role behavior; expose the public Erlang request API. |
| VI, VII | Separate transactions, volatile duplicate records and app/session state; place duplicate state behind the common storage behavior; extend F10 schema and rollback rules. |
| VIII, IX, XVI | Add allowlisted events and the backend-failing major alarm; exclude application payloads and identifiers; log all alarm transitions. |
| X, XI, XII, XIII | Use the refined F13 increment and spec; test failure/race paths first; add an ADR for one service per hosted identity and release-level backend applications; maintain catalogues, public docs, threat model, README and changelog. |
| XIV, XVII, XVIII, XIX | Use pinned runtime, preserve lifecycle behavior, build and run on Linux, and record independent interop as pending unless separately completed. |

**Post-design gate: PASS with acceptance prerequisites.** Pinned OTP
documentation confirms the callback and service capabilities used by the
design. F10/F12 are still under acceptance; F13 must preserve their contracts
and cannot claim those earlier increments accepted. The full F13 test,
coverage, documentation and ordered acceptance sequence remain required.

## Project Structure

### Documentation (this feature)

```text
specs/013-edge-middleware/
├── spec.md
├── plan.md
├── research.md
├── data-model.md
├── contracts/
│   ├── backend-behaviour.md
│   ├── configuration.md
│   └── protocol.md
├── quickstart.md
└── tasks.md
```

### Source and tests (repository root)

```text
src/
├── opendsc.erl                         # public request API
├── opendsc_sup.erl                     # storage/backend supervision
├── opendsc_config.erl                  # snapshot and hot-setting access
├── config/opendsc_config_schema.erl    # schema 4 and migrations
├── diameter/
│   ├── opendsc_service.erl              # hosted service/transport ownership
│   ├── opendsc_diameter_cb.erl          # shared edge, local dispatch, egress
│   ├── opendsc_backend.erl              # behavior callbacks/types
│   ├── opendsc_backend_dispatch.erl     # monitored invocation/deadline/answer
│   └── opendsc_backend_store.erl        # duplicate API over storage behavior
├── state/
│   ├── opendsc_state_store.erl          # shared storage behavior
│   └── opendsc_state_store_ets.erl      # volatile ETS implementation
├── alarms/opendsc_alarm_defs.erl        # backend-failing alarm
└── logging/opendsc_log_events.erl       # backend event allowlist

test/
├── diameter/                            # unit/property/loopback CT coverage
├── support/                             # shared test helpers
└── apps/opendsc_test_hss/               # test-only OTP backend application
    ├── src/                             # synthetic backend, not production HSS
    └── test/                            # application startup and contract fixtures
```

**Structure Decision**: Extend the existing OTP application and current
diameter/config/state/logging boundaries. Keep test suites in existing
registered test directories; register the synthetic backend as an individual,
non-overlapping test OTP application. The common service owner manages one
OTP Diameter service per hosted local identity, with an identity-qualified
transport inventory; callbacks still use the same common edge and routing
modules. Backend OTP applications are separate release applications; F13's
synthetic HSS is a test-only application. At startup, the core resolves the
configured backend module without creating atoms, checks that the module
implements `opendsc_backend`, and refuses to start its associated service if
the check fails. Runtime changes to hosted identity, applications or backend
module are cold (restart-required); validated deadline, duplicate and alarm
threshold changes are hot in the F10 snapshot.

## Design Decisions

1. **One OTP Diameter service per hosted identity.** This matches the project
   design reference and keeps each backend's advertised Origin-Host,
   Application-Ids and outbound request identity unambiguous. The service
   owner holds independent service and transport references. Inbound listener
   use is tied to a single local identity; configuration cannot assign one
   listener to conflicting identities. Outbound peer connections are
   identity-qualified and route candidates must match the request identity.
2. **Use a monitored per-request backend worker.** The Diameter callback
   itself is request-specific in OTP when it does not mutate shared callback
   state. A separate monitored worker keeps backend code out of the peer FSM,
   allows the core to enforce the configured deadline, and makes crash and
   timeout races explicit. Backend modules are supplied by separate OTP
   applications in the release. Startup resolves module names only to
   existing atoms, verifies the behavior callback, and fails the associated
   service if the module is missing or invalid.
3. **Use a single global duplicate store.** A behavior-backed store performs
   atomic lookup/claim/complete/expiry operations. It stores in-flight
   waiters and completed answers, is capped at 10,000 total records, evicts
   only the oldest completed entry, and returns 3004 if the store has no
   completed entry to evict. It never evicts an in-flight claim or survives
   restart.
4. **Backend errors are centrally constructed.** A worker returns a
   normalized outcome; the core validates/encodes it with the application's
   dictionary. Use 5012 for backend failure and 3004 for a missed backend
   deadline. Use an explicit Experimental-Result for vendor errors such as
   3GPP 5001/10415; do not rely on OTP's base Result-Code convenience path for
   vendor results.
5. **Schema 4 extends F10.** Migrate schemas 1-3 by adding an empty backend
   list. Existing history, last-known-good, rollback and F11 backup validation
   must migrate through the same validator without rewriting historical bytes
   or digests. Hosted identity/service composition, application ownership and
   backend binding are cold; safe runtime settings are snapshot-hot. Adding
   or removing a peer on an existing identity is warm, while changing an
   existing peer's identity is cold.

## Phase 0: Research

See [research.md](research.md). Research verified the installed pinned
Diameter 2.7.2 public callback/API documentation, including the exact map
message and Grouped-AVP representation, selected the schema and state
boundaries, and defined the failure/duplicate outcomes. No unresolved
standards or OTP API question remains for implementation; any discovered
constraint must be recorded before choosing a fallback.

## Phase 1: Data Model and Contracts

- [data-model.md](data-model.md) defines backend bindings, identity-qualified
  services/peers, duplicate-store states, alarm state and schema migration.
- [contracts/backend-behaviour.md](contracts/backend-behaviour.md) defines the
  public in-node callback and outgoing request API.
- [contracts/configuration.md](contracts/configuration.md) defines schema 4,
  config ownership, defaults, validation and change classes.
- [contracts/protocol.md](contracts/protocol.md) specifies shared-edge
  ordering, answer construction, duplicate semantics and role boundaries.
- [quickstart.md](quickstart.md) defines runnable validation scenarios.
- `docs/adr/` records the service-per-hosted-identity and release-level
  backend-application decision before implementation.

## Implementation Sequence and Gates

Tasks are generated in `tasks.md`, ordered test-first: schema/state contracts;
backend and store unit/property tests; configuration and storage code;
monitored dispatch and error answers; identity-scoped Diameter services and
outbound request routing; separate backend-application startup validation;
synthetic HSS loopback integration; alarms/events; the hosted-identity ADR;
documentation and ordered acceptance.

The implementation must preserve F10 compensation guarantees. If the current
configuration owner cannot safely change hosted identity or service
membership at runtime, classify those fields cold and reject runtime edits
with `restart_required`; do not partially start/stop services. Ensure timeout
and crash both atomically complete the request once and fan the same outcome
to every in-flight duplicate. If local listener setup or service startup fails,
fail startup visibly and clean up all service/transport references.

Acceptance requires focused EUnit/PropEr and Common Test, fresh combined
coverage at or above 80%, `rebar3 fmt --check`, compile with warnings as
errors, xref and Dialyzer, generated catalogue checks, strict ExDoc and the
ordered acceptance sequence in `docs/development/testing.md`. Independent
peer interoperability must be recorded separately and cannot be inferred
from synthetic loopback peers.

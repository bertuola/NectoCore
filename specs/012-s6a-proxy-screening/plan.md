# Implementation Plan: S6a/S6d Proxy, Screening and Validation

**Branch**: `main` | **Date**: 2026-11-13 | **Spec**: [spec.md](spec.md)

**Status**: Draft design; standards and OTP integration gates remain open.
No implementation or acceptance is implied by this plan.

## Summary

Extend the common Diameter edge with default-deny partner screening for all
application requests, and a complete reviewed S6a/S6d validator and optional
proxy role selected independently by destination realm and Application-Id.
Each request captures one F10 configuration generation and follows
decode, validate, admit, screen, route and act stages. Prove permitted
removals before publication, revalidate modifications, preserve protocol
fields, and validate correlated answers without retrying malformed answers.
Use OTP's public proxy/resend facilities only after a pinned-runtime spike
proves they preserve the existing F6 and F11 contracts.

## Technical Context

**Language/Version**: Erlang/OTP 29.1.2; rebar3 3.28.0.

**Primary Dependencies**: OTP `diameter` 2.7.2, existing locked dependencies
and PropEr; a reviewed generated TS 29.272 Release 19 dictionary. Do not
silently replace the test-only S6a fixture with a production dependency.

**Storage**: F10 versioned JSON operational configuration, LKG and history;
one immutable `persistent_term` generation; registry-owned private ETS for
live peer state. F11 backup/restore preserves configuration artifacts.

**Testing**: EUnit, PropEr and Common Test on pinned OTP, synthetic loopback
peers, whole-message audits, local synthetic F7 tests and combined
handwritten-core coverage of at least 80%.

**Target Platform**: Linux only, using TCP/TLS and SCTP where supported.
Preserve defensive behavior for unsupported platforms and document any
unavailable Linux transport evidence rather than treating it as passing.

**Project Type**: Single Erlang/OTP Diameter controller.

**Performance Goals**: No throughput or latency goal; correctness and bounded
resource use take precedence. `incoming_maxlen` defaults to 4 MiB as a
configurable planning assumption, not a standards requirement.

**Constraints**: Preserve F6 routing precedence and retry semantics, F11
draining and exactly-once completion, peer revision checks, OTP ownership of
protocol/transaction mechanics, structured privacy-safe events, and the
existing alarm set. Never forward unauthorized or malformed traffic.

**Scale/Scope**: All Release 19 S6a/S6d request/answer commands and their
standard extensions; partner authorization applies to all application
requests. F14 topology hiding, policy-driven AVP additions/replacements and
other proxy applications are outside F12.

## Constitution Check

**Pre-research design assessment:** No intentional principle exception is
proposed. The following gates are requirements on implementation and
acceptance, not claims that the current project already meets them.

| Principles | Required evidence |
|---|---|
| I, II | Clause-traced and line-reviewed complete Release 19 dictionary; OTP owns codec, FSMs and correlation; unresolved standards questions recorded, never assumed. |
| III, IV, V, VI | Erlang core stays independent of management layers; one common edge screens every application request; F6 precedence and one role-behavior table remain authoritative; no session cache or duplicate suppression. |
| VII, XV | F10 single-authority, atomic schema-3 publication and fail-closed partner authorization in both directions, including old configuration migration and each alternate peer. |
| VIII, IX, XVI | Allowlisted structured events with peer context and no payload values, including exception paths; no new alarms; no sensitive captures. |
| X, XI, XII, XIII | Refined increment and specification; test-first unit, property, fuzz and loopback tests; combined coverage; documentation, threat model, ADR, catalogue and changelog updates. |
| XIV, XVII, XVIII | Pinned runtime/release, recorded local synthetic F7 tests, F11 drain/backup/restore/upgrade regression evidence. |

**Post-design gate: PARTIALLY PASSED.** The complete Release 19 dictionary
inventory and deterministic generation are reviewed in
[research.md](research.md); proxy/resend integration, semantic enum value
domains, and error-answer details remain explicit verification gates. F7
local synthetic protocol verification, F10 acceptance and the complete feature
test/coverage sequence are also acceptance prerequisites. No known violation
is waived.

## Project Structure

### Documentation (this feature)

```text
specs/012-s6a-proxy-screening/
├── spec.md
├── plan.md
├── research.md
├── s6a-avp-traceability.csv
├── data-model.md
├── contracts/
│   ├── configuration.md
│   └── protocol.md
├── quickstart.md
└── tasks.md                 # generated later by /speckit-tasks
```

### Source and tests (repository root)

```text
src/
├── opendsc_config.erl                 # compile/publish coherent generation
├── config/                            # schema, proof, store and migration
├── diameter/                          # service, callbacks, staged pipeline
├── routing/                           # existing route selection/eligibility
├── peer/                              # existing admitted owner/revision boundary
└── logging/                           # allowlisted event definitions
dia/                                   # reviewed production dictionary source
scripts/                               # deterministic dictionary/catalogue generation
test/
├── config/                            # migration, transaction and snapshot cases
├── diameter/                          # proxy/relay and wire-audit loopback suite
├── routing/                           # precedence, egress and failover regressions
├── peer/ and transport/               # admission and hardening regressions
├── governance/                        # generated malformed-input properties
├── fixtures/s6a/                      # independent test-only endpoint subset
└── lifecycle/                         # F11 drain and backup/restore regressions
docs/                                  # configuration, role table, ADR, threat model,
                                       # generated events and interop evidence
```

**Structure Decision**: Extend existing application and test directories;
add narrowly scoped pure pipeline, policy compiler and validation modules
where appropriate. Reuse F10, registry and F6 boundaries rather than
introducing a second config or peer authority. Register any new test
directories individually, and register new public docs in both ExDoc extras
and the documentation inventory.

## Phased Design

### 0. Verify standards and integration assumptions

1. Establish the reviewed Release 19 dictionary, including inherited AVPs,
   command cardinalities, flags, types, extension grammar and conditional
   constraints; cross-check every command and AVP against cited clauses.
   The existing F3 fixture covers only ULR/AIR and the `dia/` draft is not
   verified. Record source provenance and deterministic generation.
2. Spike `{proxy, Opts}` / `{resend, Opts}` on OTP 29.1.2 with
   `answer_errors=callback`, before choosing the integration. Prove candidate
   policy enforcement, bounded distinct attempts, retained F6 failure
   semantics, F11 drain, E2E/T and ordered Proxy-Info, raw unknown AVPs,
   configurable modification, and malformed-answer no-retry behavior. Resolve
   any mismatch using documented public APIs and reconcile the requested
   callback architecture before proceeding.
3. Apply the RFC 6733 local-error rules recorded in [research.md](research.md#r3-validation-local-errors-and-preservation):
   use specific 5001/5004/5005 failures with Failed-AVP as required, use 5003
   for authorization rejection, and use 5012 as the documented local policy
   for a malformed correlated downstream answer (not an RFC-mandated mapping).
   Preserve the E-bit rules and never answer a received answer. Because OTP's
   `{answer_message, Code}` supports only 3xxx/5xxx, configured answer actions
   must reject unsupported 4xxx values rather than imply they can be emitted.
4. Prove `incoming_maxlen` and binary `string_decode=false` integration for
   supported transports and capabilities exchange. The configurable 4 MiB
   default is a compatibility-sensitive assumption; operators can increase
   it up to 16777215 bytes.

### 1. Test-first configuration and pure pipeline

1. Add negative and generative tests first for partner associations, exact
   realm matching, both authorization directions, actions, role mapping,
   malformed messages and rule combination proofs. Include non-S6a/S6d
   relay requests in screening. Use OTP 29 `is_integer/3` guards for
   applicable AVP and result-code range checks.
2. Extend F10's strict schema to version 3 and compile roles, partner policies
   and safe removal proofs in the single immutable generation. Preserve
   all-or-nothing publication, request snapshot pinning, live peer revision
   checks, older-version digest integrity, rollback, LKG and F11 backups.
   Upgrade and rollback paths must not grant implicit authorization.
3. Build testable decode/validate/admit/screen/route/act stages, with typed
   request-local metadata and ordered original AVPs. Distinguish invalid
   input and service failure from legitimate empty routing, and sanitize
   diagnostic metadata before logging.

### 2. Edge integration and failure paths

1. Register the reviewed application alongside existing Diameter
   capabilities and the relay dictionary; verify CER/CEA negotiation,
   non-S6a relay behavior and both selected roles. Use the proven public
   callback approach, not private Diameter implementation internals.
2. Apply policy to ingress and to every actual egress candidate, preserving
   F6 direct-host/realm/default precedence and peer eligibility. Apply only
   provably safe proxy removals, log each at debug level, then validate again.
3. Implement ordered Proxy-Info handling and RFC error answers from original
   requests. Validate correlated answers in both roles; discard malformed or
   late answers without answering them, retrying malformed responses or
   completing more than once. Exercise peer churn and F11 drain races.
4. Configure size and binary handling, test oversized messages without
   assuming an error response, and verify TCP/SCTP/TLS and IPv4/IPv6 paths
   when available. Log safe structured failure categories, with configured
   peer context, and regenerate catalogues without adding alarms.

### 3. Documentation and acceptance

1. Reconcile project-plan §9.5 route examples with the separate role mapping
   and update §9.6's single behavior table to distinguish S6a inspection from
   relay modifications. Update configuration, architecture, threat model,
   ADR, event catalogue, README and changelog; keep public API docs strict.
2. Run focused EUnit/PropEr and local synthetic-peer Common Test, complete
   the F7 local synthetic acceptance report, then run the full ordered checks
   in `docs/development/testing.md` with a shared clean coverage marker.
   Record tool versions, F10/F7 readiness and any blocked scanner or transport;
   optional external evidence must be separately labeled and unavailable
   evidence must not be described as passing.

## Complexity Tracking

No constitutional exception is proposed. Unresolved research and acceptance
gates above must be resolved rather than waived.

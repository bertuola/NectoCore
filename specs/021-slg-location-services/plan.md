# Implementation Plan: SLg Location Services Interface

**Branch**: `021-slg-location-services` | **Date**: 2026-11-20 | **Spec**: [spec.md](./spec.md)

**Input**: Feature specification and clarifications from `/speckit-clarify`.

**Status**: Phase 0 research and Phase 1 design complete. This plan is not
implementation or acceptance evidence.

## Summary

Add PLR/PLA and LRR/LRA support for 3GPP SLg in relay, proxy, and
middleware roles. Use a reviewed TS 29.172 Release 19 dictionary, existing
F6 routing and F12 authorization, and F13 backend handling. Named MME/GMLC
destinations are fixed: F21 does not route through an intermediate peer.
OpenDSC retains no location or subscriber-location state.

## Technical Context

**Language/Version**: Erlang/OTP 29.1.2 and rebar3 3.28.0.

**Primary Dependencies**: OTP `diameter`; TS 29.172 V19.0.0 and TS 23.271
Release 19; existing F6 routing, F10 configuration, F12 screening/validation,
F13 middleware, F17 privacy/capture and F20 application-interface patterns.

**Storage**: No F21 persistent location or subscriber-location state.
Only OTP transaction state and existing F10/F13 request-local state are used.

**Testing**: EUnit for dictionary and validation; Common Test with synthetic
OTP GMLC/MME peers and an in-node GMLC/MME backend; denied-target,
malformed, unavailable, privacy and backend-failure cases.

**Target Platform**: Linux release on pinned OTP 29.1.2.

**Project Type**: Existing single Erlang/OTP Diameter controller.

**Performance Goals**: No new throughput or latency target.

**Constraints**: OTP owns peer state, codec and transaction correlation.
No fixed-destination fallback through an intermediary. Location data remains
redacted in all node-managed captures. IMSI/MSISDN/IMEI are subscriber
identifiers. No SLg-specific event, alarm or state owner.

**Scale/Scope**: One SLg application, two request/answer pairs, three roles,
and synthetic test peers/backends.

## Constitution Check

### Pre-research gate

**PASS with standards verification gates**:

| Principles | Assessment |
|---|---|
| I, II | Pin TS 29.172 V19.0.0 and TS 23.271; review all command/AVP metadata and retain OTP Diameter ownership. |
| III-VII | Extend Erlang core only; reuse F6 routing, F12 edge policy and F13 backend boundaries; add no state owner or external contract. |
| VIII-X, XV-XVI | Reuse allowlisted events and privacy fail-closed behavior; deny unauthorized and fixed-destination misses. |
| XI-XIII | Test-first synthetic peers/backends; Full lane because a new dictionary and privacy/trust boundary are introduced. |
| XIV, XVIII-XIX | Pinned toolchain, Linux target, existing lifecycle and Build-phase gates. |

### Post-design gate

**PASS**: No constitution exception is proposed. Implementation is blocked
until the standards dictionary, OTP compiler checks and privacy/capture
integration pass. F12/F13/F17 dependency acceptance remains separate.

## Project Structure

### Documentation (this feature)

```text
specs/021-slg-location-services/
├── spec.md
├── plan.md
├── research.md
├── data-model.md
├── contracts/slg-diameter.md
├── quickstart.md
└── tasks.md
```

### Source and tests

```text
dia/
└── ts29172_slg_r19.dia
scripts/
└── gen_slg_r19.escript
generated/
└── slg_r19/
src/
├── diameter/
├── capture/
└── routing/
test/
├── diameter/
├── fixtures/
└── support/
test_apps/
└── slg-location-backend/
```

**Structure Decision**: Reuse existing ownership boundaries. Register
test directories individually in `rebar.config`; do not add overlapping
test roots. F21 needs no new persistent module or supervision child.

## Design Decisions

1. Generate a separate SLg dictionary for Application-Id `16777255`.
   Use `indirect_inherits` only for explicit, standards-compatible 3GPP
   shared AVPs. Test inherited metadata, because inheritance is not
   conformance evidence by itself.
2. Add PLR/PLA and LRR/LRA dispatch to the common Diameter edge path.
   Apply admission, authorization, validation and F6 routing before any
   peer or backend outcome.
3. Fixed destinations are never reassigned: no intermediate peer may carry
   PLR or LRR. A direct-path miss follows existing routing/base-protocol
   failure handling.
4. Middleware backends may answer and originate both procedure pairs through
   F13. The backend owns location decisions; OpenDSC owns neither location
   state nor duplicate/location-affinity state.
5. The capture redactor and sensitivity inventory classify Location-Estimate,
   Velocity-Estimate, ECGI and other reviewed cell/area AVPs as `location`.
   IMSI, MSISDN and IMEI remain `subscriber_identifier`.
6. Keep location data redacted in every capture mode and emit no location
   values or application payloads in events, metrics or traces.

## Complexity Tracking

No constitution violation or exception is proposed.

## Phase Gate Check (active phase: Build)

**Lane**: **Full** — F21 adds a reviewed new dictionary/application,
backend-originated behavior and a privacy/trust-sensitive redaction boundary.

| Build gate | How this feature meets it | Status |
|---|---|---|
| fmt, compile with warnings as errors, xref | Use existing Erlang build and dedicated generated module exclusion | Planned |
| EUnit/CT synthetic protocol tests | PLR/PLA, LRR/LRA, relay/proxy/middleware and failure cases | Planned |
| Standards traceability | TS 29.172 V19.0.0 and TS 23.271 clause matrix; RFC 6733 base behavior | Planned |
| Constitution invariants | OTP reuse, fixed destinations, no state owner, privacy and authorization | Planned |
| ADR | No architectural element beyond the established dictionary/backend pattern; no ADR required | PASS |
| README status and CHANGELOG | Update only if implementation behavior is delivered | Planned |

**Not planned in this phase**: coverage targets, Harden/Operate gates,
strict documentation staleness, dependency/SBOM/release gates or CI-file
tests.

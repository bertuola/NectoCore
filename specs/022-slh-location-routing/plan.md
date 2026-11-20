# Implementation Plan: SLh Location Routing Interface

**Branch**: `022-slh-location-routing` | **Date**: 2026-11-20 | **Spec**: [spec.md](./spec.md)

**Input**: F22 feature specification and clarifications.

**Status**: Phase 0 research and Phase 1 design complete. This plan is not
implementation or acceptance evidence.

## Summary

Add RIR/RIA support for 3GPP SLh in relay, proxy and middleware roles.
Use a reviewed TS 29.173 Release 19 dictionary, existing F6 routing and
F12 authorization, and F13 backend handling. RIA supplies request-local
serving-MME information; the GMLC sends a separate F21 PLR and OpenDSC
stores no subscriber routing affinity or RIA cache.

## Technical Context

**Language/Version**: Erlang/OTP 29.1.2 and rebar3 3.28.0.

**Primary Dependencies**: OTP `diameter`; TS 29.173 V19.0.0 and TS 23.271
Release 19; existing F6 routing, F10 configuration, F12 screening/validation,
F13 middleware, F17 privacy/capture and F21 SLg routing.

**Storage**: No F22 persistent subscriber, serving-node or RIA state.
Existing OTP transaction state and request-local middleware state only.

**Testing**: EUnit for dictionary/validation; Common Test with synthetic OTP
GMLC/HSS/MME peers and an in-node HSS backend; relay/proxy, denied-target,
failure, privacy and RIR/RIA → PLR/PLA end-to-end cases.

**Target Platform**: Linux release on pinned OTP 29.1.2.

**Project Type**: Existing single Erlang/OTP Diameter controller.

**Performance Goals**: No new throughput or latency target.

**Constraints**: OTP owns peer state, codec and transaction correlation.
SLh is stateless; RIA does not create affinity or durable routing state.
Serving-node topology and subscriber identifiers are redacted. F22 accepts
MME results only. No SLh-specific event, alarm or node-owned routing store.

**Scale/Scope**: One SLh application, one RIR/RIA command pair and four
P1 stories; no SGSN, SLg implementation, external REST or new capture service.

## Constitution Check

### Pre-research gate

**PASS with standards verification gates**:

| Principles | Assessment |
|---|---|
| I, II | Pin TS 29.173 V19.0.0 and TS 23.271; review command/AVP metadata and retain OTP Diameter ownership. |
| III-VII | Erlang core only; reuse F6/F12/F13 and F21 routing; add no state owner or external contract. |
| VIII-X, XV-XVI | Reuse allowlisted events, deny unauthorized traffic and protect IMSI/MSISDN plus serving-node topology. |
| XI-XIII | Test-first local synthetic peers; Full lane because a new dictionary and privacy boundary are introduced. |
| XIV, XVIII-XIX | Pinned toolchain, Linux target and existing Build-phase gates. |

### Post-design gate

**PASS**: No constitution exception is proposed. Implementation remains
blocked until the standards trace, OTP dictionary and privacy/capture
integration pass. F21, F12, F13, F17 and F10 acceptance remain independent.

## Project Structure

### Documentation

```text
specs/022-slh-location-routing/
├── spec.md
├── plan.md
├── research.md
├── data-model.md
├── contracts/slh-diameter.md
├── quickstart.md
└── tasks.md
```

### Source and tests

```text
dia/
└── ts29173_slh_r19.dia
scripts/
└── gen_slh_r19.escript
generated/
└── slh_r19/
src/
├── diameter/
├── capture/
└── routing/
test/
├── diameter/
├── fixtures/
└── support/
test_apps/
└── slh-hss-backend/
```

**Structure Decision**: Reuse existing application, routing, backend and
privacy owners. Register test directories individually in `rebar.config`;
do not add overlapping roots or a persistent RIA store.

## Design Decisions

1. Generate a separate SLh dictionary for Application-Id `16777291`.
   Use `indirect_inherits` only for explicit, standards-compatible shared
   3GPP AVPs. RIR/RIA use command code `8388622`.
2. Dispatch RIR/RIA through the common Diameter edge path; validate before
   HSS routing or local backend delivery.
3. Keep RIA serving-node data request-local and never cache or bind it to a
   subscriber. The GMLC sends a separate F21 PLR; F21 performs authorization,
   eligibility and direct named-MME routing.
4. Accept MME serving-node results only. A missing, unknown, unauthorized or
   non-MME result never produces a substitute SLg target.
5. Middleware answers RIR only; F22 defines no backend-originated RIR/RIA
   behavior.
6. Classify IMSI/MSISDN as `subscriber_identifier` and serving-node/MME
   identities as `topology`. Never emit or capture topology values.

## Complexity Tracking

No constitution violation or exception is proposed.

## Phase Gate Check (active phase: Build)

**Lane**: **Full** — F22 adds a new reviewed application/dictionary,
end-to-end routing dependency and topology privacy boundary.

| Build gate | How this feature meets it | Status |
|---|---|---|
| fmt, compile with warnings as errors, xref | Existing Erlang build and generated-module exclusions | Planned |
| EUnit/CT synthetic protocol tests | RIR/RIA, relay/proxy/middleware and F21 end-to-end failure cases | Planned |
| Standards traceability | TS 29.173 V19.0.0 and TS 23.271 clause matrix; RFC 6733 | Planned |
| Constitution invariants | OTP reuse, no RIA state, MME-only routing, privacy and authorization | Planned |
| ADR | No architectural element outside existing patterns; no ADR required | PASS |
| README status and CHANGELOG | Update only after delivered and verified behavior | Planned |

**Not planned**: coverage thresholds, Harden/Operate gates, strict
documentation/catalogue staleness, SBOM/release checks or CI-file tests.

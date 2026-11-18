# Implementation Plan: S13/S13' Equipment Identity Check

**Branch**: `main` (setup resolved feature label `018-s13-equipment-check`) |
**Date**: 2026-11-18 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification and the user's dictionary, sensitivity and
synthetic-peer planning instructions.

## Summary

Add a distinct S13 application dictionary inheriting reviewed F3/F12 TS
29.272 definitions; use `indirect_inherits` for multi-level inheritance.
Apply F6 routing and the common F12 edge checks to both relay and proxy
traffic, and the F13 backend path to local EIR delivery. Extend F17's
dictionary-aware sensitivity policy so F18 equipment and subscriber values
remain redacted even in its general unmasked mode. Verify with synthetic OTP
MME, SGSN, EIR and an in-node EIR backend; no real identity data is used.
The [research](research.md), [data model](data-model.md),
[contracts](contracts/protocol-and-operations.md) and
[quickstart](quickstart.md) define the design and acceptance gates.

Clarification was attempted but blocked by CRLF in the prerequisite script;
this plan relies on the existing spec and the user's explicit planning input.
Unconfirmed protocol details are implementation gates, not assumptions.

## Technical Context

**Language/Version**: Erlang/OTP 29.1.2, rebar3 3.28.0; Elixir 1.20.5 for
F17 management integration where needed.

**Primary Dependencies**: OTP Diameter 2.7.2; F6 routing, F10 configuration,
F12 screening/validation and S6a dictionary, F13 middleware, F17 capture and
tracing, existing alarms and allowlisted events. F12/F13 are in progress and
F17 is not started; this plan does not establish their acceptance.

**Storage**: F10 versioned operational configuration and immutable request
snapshot; F13 bounded volatile duplicate records and F17 protected capture
artifacts. No equipment database, affinity, or durable decision state.

**Testing**: EUnit and PropEr as applicable; Common Test loopback synthetic
OTP peers, in-node backend and failure tests; fuzzing of validation and
redaction; combined handwritten-core coverage at least 80%. Tests and the
full ordered acceptance run use the pinned toolchain and Linux.

**Target Platform**: Linux release. Windows remains a contributor environment,
not an accepted deployment target.

**Project Type**: Erlang/OTP Diameter controller with an Elixir management
and observability layer.

**Performance Goals**: Correctness and bounded existing deadlines; no new
throughput or latency claim.

**Constraints**: TS 29.272 V19.6.0; RFC 6733; single edge and configuration
authority; no raw identity values in diagnostics or persisted F18 captures;
OTP owns transport, codec and transaction correlation. The full inherited
AVP closure and S13-specific rules require review before enablement.

**Scale/Scope**: One command pair, both interfaces, three roles; existing F6
peer/failover and F13 duplicate limits. No independent-stack interoperability,
equipment policy engine, new session store, or new listener is required.

## Constitution Check

### Pre-research gate

| Principles | Assessment and required evidence |
|---|---|
| I, II | PASS conditionally: pin Release 19, review every reachable dictionary definition and protocol rule, and use public OTP Diameter APIs. |
| III-VII | PASS: retain separate backend ownership, common edge, F6 routing, F10 atomic snapshot and F13 duplicate store; no session affinity. |
| VIII-X, XV-XVI | PASS: deny unauthorized requests, reuse existing routing/backend events and alarms, and enforce the stricter F18 masking rule in every capture mode. |
| XI-XIII, XVII | PASS: test synthetic peers and negative paths, fuzz validation/redaction, meet coverage, and deliver documentation and generated catalogues where changed. |
| XIV, XVIII-XIX | PASS: exact toolchain, Linux release, existing lifecycle and ordered CI/acceptance; do not claim independent interop or unfinished dependencies accepted. |

### Post-design gate

**Design PASS; acceptance pending.** No constitutional exception is sought.
Full standards traceability, F12/F13/F17 dependency readiness, real
capture-path verification and all tests remain release-blocking evidence.
If any inherited dictionary semantics or requested protocol behavior cannot
be reconciled with the standard, stop and resolve the discrepancy before
implementation acceptance; do not treat the draft dictionary as evidence.

## Project Structure

### Documentation (this feature)

```text
specs/018-s13-equipment-check/
  spec.md
  plan.md
  research.md
  data-model.md
  contracts/protocol-and-operations.md
  quickstart.md
```

### Source and tests (repository root)

```text
dia/                         # separate S13 dictionary, reviewed F12 inheritance
scripts/                     # deterministic dictionary generation
src/diameter/                # common edge, S13 validator and backend dispatch
src/config/                  # application mapping and atomic validation
src/routing/                 # existing F6 precedence and eligibility
src/logging/                 # existing safe event definitions
test/diameter/               # dictionary, validation and loopback tests
test/fixtures/               # synthetic S13 markers and test dictionaries
test_apps/                   # in-node synthetic EIR backend application
```

F17's capture/redaction implementation and its test location are not yet
present; integrate at its eventual reviewed ownership boundary, not a second
capture facility. Register new test directories individually if required.
Update operator/configuration, backend, privacy/threat-model and release docs,
the README and changelog, and generated catalogues only where behavior changes.
Register any new public documentation with ExDoc and the documentation
inventory; update OpenAPI only if a management contract actually changes.

## Design and Delivery

1. Generate a separate S13 dictionary with Application-Id 16777252, using
   `@inherits` of the reviewed S6a definitions and OTP
   `indirect_inherits`; keep S6a's Application-Id 16777251 unchanged.
   Verify S13-specific flag overrides, grouped closure and generation order
   against the pinned standard; never embed both application IDs in one
   dictionary. Add a reviewed line-by-line traceability matrix.
2. Register the S13 application and dictionary through the existing
   `application_modules` and peer/backend controls. Extend validation and
   dispatch at existing S6a-specific gates: syntax alone is insufficient for
   IMEI, successful status and conditional result validation. Apply admission
   and screening before any route or backend selection.
3. Use F6 host/realm/application precedence, eligible peers and bounded retry;
   preserve role-specific RFC changes and OTP correlation. A correlated
   malformed ECA is discarded and resolved with a protocol-valid failure when
   possible, without retry. Middleware uses F13's deadline, validated answer,
   duplicate and backend health paths.
4. Classify `Terminal-Information`, IMEI and Software-Version as subscriber
   identifiers as requested; also classify reachable MEID and `User-Name`.
   Recursively protect all ECR equipment/subscriber values in both F17 capture
   modes. Preserve protocol bytes on the live path; unknown or unclassifiable
   capture content must fail closed rather than be persisted raw.
5. Add synthetic OTP MME/SGSN/EIR and in-node EIR fixtures. Cover all three
   statuses, unknown equipment, negative paths, forbidden-target counters,
   duplicate races and privacy markers. Execute the full F18 acceptance only
   after the F17 capture/tracing provider exists.

## Complexity Tracking

No constitutional violation or exception is proposed.

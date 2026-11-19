# Implementation Plan: Cx IMS Interface

**Branch**: `main` | **Date**: 2026-11-19 | **Spec**: [spec.md](./spec.md)

**Input**: The Cx-only feature specification and the user's planning input.

**Status**: Draft; standards research and specification-quality gates are
open. This plan is not authorization to implement or evidence of acceptance.

## Summary

Support the six Cx command pairs in relay and proxy, and the CSCF-facing
requests and HSS-originated requests through an in-node middleware backend.
Reuse F6 routing, F10 configuration, F12 screening, F13 backend handling and
F17 privacy controls. A named S-CSCF or an explicitly classified,
authorized intermediate is the only permitted next hop for RTR/PPR.
Implement neither Dx-specific functionality nor a production HSS.

## Technical Context

**Language/Version**: Erlang/OTP 29.1.2, rebar3 3.28.0; Elixir 1.20.5
for existing management/observability integration where applicable.

**Primary Dependencies**: OTP `diameter`; existing F6, F10, F12, F13 and F17
contracts. Cx Application-Id 16777216, Vendor-Id 10415. Select
TS 29.229 19.1.0, TS 29.228 19.2.0 and TS 23.228 19.8.0 as Release 19
baselines; see [research.md](./research.md). Local outcomes and retry
header rules are selected. Pinned 3GPP/Digest metadata, enum/flag domains
and procedure tables were checked. An independent Diameter dissector
confirmed the Framed-IPv6-Prefix layout on synthetic vectors; the
referenced normative encoding and final wire-key/path binding remain
**NEEDS CLARIFICATION**.

**Storage**: F10 configuration and existing F13 state only; no new
subscriber database, request cache, session store or persistent Cx data.
F17 owns node-managed capture artifacts.

**Testing**: EUnit and Common Test with synthetic I-CSCF, S-CSCF and HSS,
an in-node test HSS backend, negative-target and privacy assertions, plus
existing fuzz/property, coverage and release gates. Cx conformance
acceptance uses SCTP as required by TS 29.229 section 5.4; TCP-only
tests are supplementary and cannot establish this acceptance.

**Target Platform**: Supported Linux OTP release. Windows development results
do not replace Linux acceptance.

**Project Type**: Existing single Erlang/OTP protocol application, with the
existing management/observability layer and separate test backend.

**Performance Goals**: No new throughput or latency target. Preserve F6
bounded per-attempt timers and F13 deadlines.

**Constraints**: OTP owns peer state, codec, correlation and timers. Never
log or persist clear authentication material; never send RTR/PPR to a
different S-CSCF. F17 capture and trace evidence is mandatory, not mocked.
Preserve strict configuration publication, rollback and payload-free events.

**Scale/Scope**: One immutable F10 configuration generation per request;
F6 candidate and retry bounds; F13's bounded, volatile duplicate policy.
Dx and production subscriber storage are excluded.

## Constitution Check

### Pre-design gate

- **I, II, IV, XV - standards, OTP ownership and edge security: BLOCKED.**
  The local outcomes and alternate-path policy are selected. The
  authentication table conditions are recorded; the referenced prefix
  encoding and dependent production wire-key/path sign-off remain open.
- **V, VI, VII - backend, state and configuration: CONDITIONAL.** Use the
  F13 behavior and request API, existing state ownership and F10 atomic
  configuration. Verify that peer transit classification can be published
  and retired coherently without weakening existing peer admission.
- **VIII, IX, X, XVI - diagnostics and privacy: CONDITIONAL.** Both modes
  are classified for the comparison profile. Final wire-key and path
  binding depends on the reviewed dictionary. Real F17 captures and traces
  remain an acceptance dependency. Reuse existing safe routing, screening
  and backend events and alarms.
- **XI, XII, XVII - tests and documentation: CONDITIONAL.** Synthetic peers,
  privacy/failure tests, generated documentation, coverage and Linux release
  evidence are required; missing F12/F13/F17 acceptance remains a blocker.
- **III, XIV, XVIII, XIX - architecture and operations: CONDITIONAL.** Keep
  core independence, pinned toolchains and existing lifecycle and CI gates.

The [requirements checklist](./checklists/requirements.md) remains 14/16:
testability and acceptance clarity are open. Resolve these before declaring
the specification ready for planning or implementation.

### Post-design gate

Not evaluated: Phase 1 must not be presented as complete while the
pre-design and specification-quality gates remain open.

### Work needed to close the planning gate

These are planning and standards-review activities; they do not depend on
F17 implementation. The separate acceptance gate still requires F17's
actual captures and traces.

1. Complete a reviewed command and AVP traceability matrix for the F19
   supported Cx profile against the pinned standards and referenced
   dictionaries. The follow-up in [research.md](./research.md) confirmed
   the six answer grammars' single optional Failed-AVP and normalized the
   malformed RTR-Flags token in the comparison dictionary, but neither
   establishes runtime cardinality or a formal source correction. The user
   selected exactly one echoed Session-Id in RTA; record this as the F19
   behavior while retaining the duplicated Release 19 grammar entry as a
   source discrepancy, not as proof of formal conformance. Complete
   provenance, flags, cardinalities, conditional rules and enum domains for
   in-scope AVPs, including the TS 29.229 M-bit rule and OTP's observed
   strict_mbit behavior. The updated draft compiles on OTP 29.1.2 with
   `indirect_inherits` and passes focused arity assertions. Explicit imports
   fix the observed nested overload-group codec failure; the supported
   overload groups and nested digest group now round-trip in synthetic MAA
   bytes. The reachable named group arities were cross-checked; the
   pinned metadata and enum/flag domains have been compared. The
   procedural review covers the six command pairs' selected flows,
   including the PPR table/prose reconciliation and minimum
   payload and the independent TS 29.228 basis for required RTR
   Destination-Host and optional RTR-Flags. Complete the remaining
   conditional cases and separate edge validation from endpoint decisions.
   Optional extensions explicitly deferred in the [specification](./spec.md#deferred-postponed-cx-avp-extensions)
   are not F19 implementation deliverables, but must not be silently stripped
   where a role forwards them and remain subject to privacy protections.
2. Bind the comparison-profile capture policy in [research.md](./research.md)
   to the reviewed wire identities and group paths. This includes base
   Session-Id, inherited groups, deferred arrivals and `Failed-AVP`;
   unknown and unsafe contents drop the capture record.
3. Use the local outcome and failover matrix in [research.md](./research.md).
   Hostless/duplicate RTR, malformed correlated answers, backend errors
   and alternate transit are specified at planning level. Verify live
   construction and capture redaction during acceptance; synthetic 5005,
   5009 and E-bit 3002 codec evidence is not edge evidence.
4. Recheck the two open specification checklist items after the standards
   and privacy review. The Stage-2 acceptance flow is scoped to the pinned
   TS 29.228 Figure A.4.1.1 example and TS 23.228 context; TS 33.203's
   pending-state mapping is explicitly not claimed or required unless F19
   scope is expanded.

Only after these gates pass should the workflow generate the Phase 1 data
model, contracts and quickstart and re-evaluate the constitution.

## Project Structure

### Documentation (this feature)

- `specs/019-cx-ims-interface/spec.md` and `plan.md`
- `research.md`, `data-model.md`, `contracts/` and `quickstart.md` only as
  supported by completed research and design
- `tasks.md` is produced by `/speckit-tasks`, not this command
- `docs/increments/F19.md` and affected configuration, privacy, event,
  alarm and operator documentation

### Source Code (repository root)

- `src/diameter/`: existing callback, screening, validation, backend
  dispatch and service integration
- `src/routing/`: existing role and F6 route compilation/selection
- `src/config/`: existing schema, publication and peer configuration
- `src/logging/`: existing event definitions and safe logging
- `dia/`: reviewed dictionary inputs, subject to a standards traceability gate
- `test/diameter/`, `test/routing/`, `test/config/`, `test/support/`:
  focused tests and synthetic peers
- `test_apps/`: separate synthetic backend, without a core dependency

**Structure Decision**: Extend existing owners and test roots. Do not
introduce a second routing, backend, configuration or capture authority.
The existing S6a-specific role and validation dispatch require an explicit
Cx extension; generic dictionary encoding alone is not proof of Cx
validation.

## Design Directions Subject to Gate Closure

1. Establish a reviewed, clause-traceable Cx dictionary for the supported
   F19 profile; use
   `indirect_inherits` only as required by shared AVP definitions and
   verified OTP compiler behavior. Keep the existing draft dictionary a
   comparison aid until the in-scope entries and command grammars are
   reviewed. Its single optional Failed-AVP declaration and editorial
   `[ RTR-Flags ]` normalization are not yet production conformance evidence;
   RTA uses one echoed Session-Id per FR-002, with the published grammar
   discrepancy documented and wire verification still pending. Document
   deferred optional extensions and preserve generic Diameter
   forwarding/error rules for them.
2. Extend role selection and request/answer validation for Cx without
   weakening S6a behavior. Validate backend-generated and proxied/relayed
   answers, including generic protocol-error answers, against the applicable
   rules. Extend the hosted `opendsc:request/5` validation path as well as
   inbound callbacks; its current application-specific validation covers
   S6a only. A malformed correlated answer must terminate the original
   request once, without retry or an answer to the answer. Enforce the Cx
   SCTP and application-session requirements without changing other
   applications' permitted transports or the generic error-answer grammar.
3. Add an explicit per-peer Boolean Cx transit designation, default false.
   Publish it with the peer definition through F10's existing warm change,
   revision and rollback machinery; validate older configuration documents
   with the default. For HSS-originated RTR/PPR, preserve `Destination-Host`,
   filter every F6 attempt to the named S-CSCF or a designated authorized
   transit agent, and apply the same filter to F13-originated requests.
   An RTR without `Destination-Host` fails closed; TS 29.229 section 5.5
   requires it even though section 6.1.9 omits it from the RTR grammar.
   Declare Destination-Host required in the RTR dictionary to implement
   section 5.5, documenting its omission from section 6.1.9. A minimal OTP
   probe supports this choice, but production dictionary, backend-originated
   encoding, malformed/duplicate handling and wire-level Failed-AVP answers
   still require verification. Do not silently relax strict M-bit checking.
   RFC 6733 section 5.5.4 requires 3002 when no alternate path to the
   fixed destination is possible after transport failure. A classified
   transit agent still needs a configured onward route and live admission
   and authorization. Follow FR-004 for T on transport retransmissions
   and valid error-triggered retries; do not inherit unconditional
   F6 retry marking.
   Authorization remains independent of the transit designation. F6
   no-route, no-eligible-peer and error-triggered exhaustion outcomes must
   remain distinct; FR-004 requires 3002 for a recognized-realm route miss
   and 3003 for an unrecognized realm with no route, a Cx-only exception to
   F6's generic no-match rule.
   A configured transit agent is trusted for onward forwarding; the node
   cannot control an independent peer after delivery.
4. Classify subscriber identities, profiles and authentication material
   against the complete reviewed Cx inventory. In both capture modes
   recursively zero every leaf of grouped authentication material without
   altering headers or lengths; unknown or unsafe content fails closed.
   F17 owns the capture controls and auditable exception.
5. Test connected registration, LIR, RTR/PPR and correlated answers in
   relay and proxy, then repeat applicable middleware flows including
   backend-originated RTR/PPR. Verify no forbidden target receives traffic,
   and inspect actual persistent captures, traces, metrics and logs.
6. Implement the user-selected Cx-only exception to F13 deadline and
   duplicate-store saturation outcomes: 3004 for a request naming the
   local server, base 5012 for a realm-only request. Verify both answer
   grammars and flags, and leave other applications unchanged.

## Complexity Tracking

No constitution deviation is proposed. Unresolved gate failures are not
waivers and must be resolved rather than justified away.

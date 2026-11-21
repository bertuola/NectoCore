# Implementation Plan: Cx IMS Interface

**Branch**: `main` | **Date**: 2026-11-19 | **Spec**: [spec.md](./spec.md)

**Input**: The Cx-only feature specification and the user's planning input.

**Status**: Phase 1 design recorded; implementation and F19 acceptance
remain incomplete.
The decisions below are not evidence of protocol conformance or acceptance.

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
and procedure tables were checked. RFC 3162 §2.3 and RFC 8044 §3.10
establish the referenced prefix encoding, corroborated by synthetic
dissector vectors. A compiled comparison-profile wire-key/path inventory
and focused capture tests are recorded. Production dictionary sign-off and
end-to-end Cx acceptance remain implementation and verification work, not
evidence available from the comparison dictionary alone.

**Storage**: F10 configuration and existing F13 state only; no new
subscriber database, request cache, session store or persistent Cx data.
F17 owns node-managed capture artifacts.

**Testing**: EUnit and Common Test with synthetic I-CSCF, S-CSCF and HSS,
an in-node test HSS backend, negative-target and privacy assertions.
Fuzz/property and coverage checks follow the active phase's nightly tier.
Cx conformance acceptance uses SCTP as required by TS 29.229 section 5.4;
TCP-only tests are supplementary and cannot establish this acceptance.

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

- **I, II, IV, XV - standards, OTP ownership and edge security: CONDITIONAL.**
  The local outcomes and alternate-path policy are selected. The
  authentication table conditions and prefix encoding are recorded.
  The comparison dictionary now resolves the required Proxy-Info children;
  production dictionary sign-off and role-level validation remain open.
- **V, VI, VII - backend, state and configuration: CONDITIONAL.** Use the
  F13 behavior and request API, existing state ownership and F10 atomic
  configuration. Verify that peer transit classification can be published
  and retired coherently without weakening existing peer admission.
- **VIII, IX, X, XVI - diagnostics and privacy: CONDITIONAL.** Both modes
  are classified for the comparison profile. Final wire-key and path
  binding depends on the reviewed production dictionary. The Cx capture
  policy handles the mandatory Vendor-Specific-Application-Id group and
  focused persisted-capture tests pass. Full flow and trace evidence remain
  acceptance dependencies. Reuse existing safe routing, screening and
  backend events and alarms.
- **XI, XII, XVII - tests and documentation: CONDITIONAL.** Synthetic peers,
  privacy/failure tests and required documentation are planned; Build-phase
  gates and feature acceptance are distinct. Missing F12/F13/F17 capability
  or evidence needed by an F19 scenario blocks that scenario, not research.
- **III, XIV, XVIII, XIX - architecture and operations: CONDITIONAL.** Keep
  core independence, pinned toolchains and existing lifecycle and CI gates.

The [requirements checklist](./checklists/requirements.md) records 16/16
items checked. That assessment does not establish protocol conformance or
close the independent standards and privacy research gates below.

### Post-design gate

**Conditional:** The [data model](data-model.md),
[protocol and operations contract](contracts/protocol-and-operations.md)
and [quickstart](quickstart.md) define existing ownership, the warm peer
designation, backend and privacy boundaries, and pinned Build-phase checks.
The introduction of Cx capability/dictionary is a rolling-restart upgrade;
state-shape changes require same-change version conversions and tests.
No new subscriber/session owner or audit bypass is planned. Production
dictionary review, SCTP flows, actual capture/trace evidence and the fast
tier remain open implementation and acceptance gates.

### Upgrade and rollout classification

The F19 release change is a **rolling restart**: all nodes that serve the Cx
application must be upgraded with the Cx dictionary and capability binding
before Cx traffic is enabled. The per-peer `cx_transit` designation is a
warm F10 configuration change; it defaults to `false` when absent from
older operational documents. A designation update publishes a new peer
revision, and rollback restores the complete prior operational snapshot.
The pinned Cx configuration Common Test verifies warm publication,
revocation across a retry, and rollback.

The implementation adds no gen_server state or ETS-record shape. No state
conversion or `code_change/3` change is therefore required for this feature.
The configuration schema remains backward compatible through the false
default. No new architectural authority or dependency was introduced, so no
new ADR is required.

### Remaining research and implementation verification

The selected project behaviors permit design to continue. Source anomalies
remain documented as such; they are not formal standards corrections.
The following verification work belongs to implementation and acceptance,
including actual F17 captures and traces for the complete flows.

1. Apply the source-comparison [AVP matrix](cx-avp-traceability.csv) to the
   production Cx dictionary and verify its supported profile against the
   pinned standards and referenced dictionaries. The follow-up in [research.md](./research.md) confirmed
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
2. The inherited `Proxy-Host` and `Proxy-State` definitions and Cx-specific
   capture policy have focused synthetic regression coverage. Bind and
   verify that policy against the eventual reviewed production dictionary
   and full F19 flow; unknown and unsafe contents drop the capture record.
3. Use the local outcome and failover matrix in [research.md](./research.md).
   Hostless/duplicate RTR, malformed correlated answers, backend errors
   and alternate transit are specified at planning level. Verify live
   construction and capture redaction during acceptance; synthetic 5005,
   5009 and E-bit 3002 codec evidence is not edge evidence.
4. Preserve the completed specification-quality checklist separately from
   the standards and privacy review. The Stage-2 acceptance flow is scoped
   to the pinned TS 29.228 Figure A.4.1.1 example and TS 23.228 context; TS 33.203's
   pending-state mapping is explicitly not claimed or required unless F19
   scope is expanded.

Phase 1 may proceed with these items carried forward explicitly; design
artifacts do not substitute for production dictionary or flow acceptance.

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
   F17 owns the capture controls and auditable exception. Focused Cx
   redactor and persistence tests cover nested identity, `Failed-AVP`,
   `Session-Id` and `Proxy-State` without changing non-Cx handling; see the
   [integration boundary](./research.md#current-f17-integration-boundary).
   Verify these controls with the eventual production dictionary and flows.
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

## Phase Gate Check (active phase: Build)

**Lane: Full.** F19 proposes a new peer-configuration trust designation
and Cx protocol contract, so it is not merely an unchanged established
pattern. The Full lane requires research, design and contract artifacts.

| Build gate | Planned evidence | Status |
|---|---|---|
| Format, compile with warnings as errors, xref | Fast-tier repository commands on the pinned toolchain | Pending implementation |
| Synthetic peer EUnit/CT, including failures | Cx command pairs, backend, routing, rejected targets and error paths | Pending implementation |
| Clause-level protocol traceability | Pinned Cx and base specifications, reviewed dictionary and behavior | Blocked: research incomplete |
| Part A invariants | OTP ownership, F10/F12/F13 boundaries and fail-closed privacy | Conditional on review and tests |
| ADR if new architectural element is introduced | Assess during design; do not introduce a second authority | Pending design |
| README status and CHANGELOG | Update when implementation status is verified | Pending implementation |

Coverage thresholds, strict documentation checks, dependency audits and
other nightly or release gates do not block Build-phase merges. They do
not replace the feature-specific SCTP and real-capture acceptance criteria.

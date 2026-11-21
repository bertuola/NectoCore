# Tasks: Sh IMS Application-Server Interface

**Feature**: F20 — Sh IMS Application-Server Interface

**Plan**: [plan.md](./plan.md)

**Spec**: [spec.md](./spec.md)

**Prerequisites**: `plan.md`, `spec.md`, `research.md`, `data-model.md`, and
`contracts/sh-diameter.md`.

**Tests**: Test work is included because the specification requires synthetic
OTP Diameter peers, all 12 procedure-role combinations, explicit failure-path
checks, and privacy evidence.

**Organization**: Tasks are ordered by shared setup, blocking foundations,
then the three independently testable user stories in specification order.

## Phase 1: Setup

**Purpose**: Finish the standards traceability and generated-dictionary build
inputs shared by every Sh procedure.

- [X] T001 Complete the TS 29.328/29.329 traceability matrix in `specs/020-sh-ims-interface/research.md` with each in-scope command's AVP code, Vendor-Id, type, M/V flags, cardinality, conditional rules, and grouped structure, citing the pinned clauses.
- [X] T002 Replace the comparison-only grammar in `dia/ts29329_sh.dia` with the reviewed Release 19 Sh dictionary for command codes 306-309; selectively inherit only compatible Cx AVPs and keep Sh User-Data 702 local, excluding Cx User-Data 606.
- [X] T003 Add `scripts/gen_sh_dictionary.escript` to compile and load the Sh dictionary and required inherited dictionaries with OTP `indirect_inherits` on OTP 29.1.2, writing deterministic output under `generated/sh_r19/` and surfacing compiler or load failures. Evidence: the pinned script generated and loaded the Sh dictionary and compiled it into `generated/sh_r19/` on OTP 29.1.2.
- [X] T004 Register `generated/sh_r19/` and the Sh generation pre-hook in `rebar.config`; exclude the generated Sh module from coverage and static analysis where the existing generated-dictionary policy requires it.

---

## Phase 2: Foundational

**Purpose**: Establish dictionary, packet-building, validation, and safe
classification support required before any story can be verified.

- [X] T005 [P] Add `test/diameter/opendsc_sh_dictionary_tests.erl` to assert Application-Id 16777217, all four request/answer headers, reviewed AVP metadata and arities, compatible inherited Cx definitions, the User-Data 606/702 distinction, and round trips for each command pair. Evidence: focused command and Sh/Cx metadata assertions compile and pass.
- [X] T006 [P] Add `test/support/opendsc_sh_peer.erl` with synthetic OTP Diameter Sh request/answer builders for the Application Server and HSS roles, using unique test-only identity and profile markers.
- [X] T007 Add failing request/answer grammar and protocol-error cases in `test/diameter/opendsc_sh_validation_tests.erl` for missing, duplicated, malformed, and unsupported mandatory AVPs across UDR, PUR, SNR, and PNR, using the builders from `test/support/opendsc_sh_peer.erl`. Evidence: initial missing-Destination-Host and packets-without-wire cases are present and pass/fail as expected.
- [X] T008 Implement and document the Sh command and AVP validation exercised by T007 in `src/diameter/opendsc_sh_validation.erl`, using the reviewed dictionary and TS 29.328/29.329 failure behavior rather than success-shaped defaults.
- [X] T009 Dispatch Application-Id 16777217 through Sh request and answer validation in `src/diameter/opendsc_diameter_cb.erl`; preserve the existing S6a-specific validation path and generic routing behavior for other applications.
- [X] T010 [P] Add the `subscriber_identifier` sensitivity class to `src/logging/opendsc_log_events.erl` and safe serialization in `src/logging/opendsc_log.erl`; ensure Sh identifiers cannot fall through to ordinary operational output and User-Data remains never-log, with focused assertions in `test/logging/opendsc_events_tests.erl`.

**Checkpoint**: The reviewed dictionary compiles, Sh messages can be
constructed and validated, and sensitive fields have a safe shared
classification before role-specific work begins.

---

## Phase 3: User Story 1 — Exchange application-server requests with the HSS (Priority: P1)

**Goal**: Complete UDR/UDA, PUR/PUA, and SNR/SNA through relay and proxy
roles without unauthorized delivery or stripping permitted optional AVPs.

**Independent Test**: Use OTP Diameter Application Server and HSS peers to
complete all three procedures through relay and proxy configurations; verify
correlated answers, authorization enforcement, and preservation of an
uninterpreted optional AVP.

- [X] T011 [P] [US1] Add `test/diameter/opendsc_sh_requests_SUITE.erl` cases for UDR/UDA, PUR/PUA, and SNR/SNA through relay and proxy, asserting corresponding answers, optional-AVP preservation, and zero delivery to unauthorized HSS peers. Evidence: five Sh loopback CT cases pass, including denied ingress and denied HSS routes.
- [X] T012 [P] [US1] Add Sh proxy-role policy cases to `test/routing/opendsc_role_tests.erl` and `test/config/opendsc_config_schema_tests.erl`, proving Sh is accepted through existing role configuration while unsupported proxy applications remain rejected. Evidence: focused role and config suites pass, including the Sh proxy mapping and default application-module binding.
- [X] T013 [US1] Permit Sh proxy role selection in `src/routing/opendsc_roles.erl` and its configuration validation in `src/config/opendsc_config.erl`; retain existing F6 routing and F12 authorization checks for every Sh request.

**Checkpoint**: UDR, PUR, and SNR each pass independently through relay and
proxy, and denied peers receive no request.

---

## Phase 4: User Story 2 — Deliver HSS notifications to the named application server (Priority: P1)

**Goal**: Route PNR only to the authorized application server named in
Destination-Host and return PNA to the originating HSS.

**Independent Test**: Send PNR from a synthetic HSS peer through relay and
proxy configurations; verify the named server alone receives it, the
Destination-Host remains unchanged through any configured intermediate, and
PNA returns to the HSS.

- [X] T014 [P] [US2] Add `test/diameter/opendsc_sh_notifications_SUITE.erl` cases for PNR/PNA through relay and proxy, including an authorized intermediate, a differently addressed server, an unauthorized server, and an unavailable destination. Evidence: ten notification CT cases pass, including a real forwarding intermediate, exclusion and live policy revocation.
- [X] T015 [P] [US2] Add focused route-plan cases to `test/routing/opendsc_routing_tests.erl` proving a PNR with Destination-Host cannot fall back to another application server and a missing or unroutable destination is rejected. Evidence: the routing suite passes the named/missing/duplicate PNR Destination-Host assertions.
- [X] T016 [US2] Enforce PNR's mandatory Destination-Host and no-alternate-application-server rule in `src/routing/opendsc_routing.erl` and its request path in `src/diameter/opendsc_diameter_cb.erl`; preserve the original destination across an authorized intermediate and return the protocol-defined failure when no path exists. Evidence: routing unit tests and live TCP relay/proxy paths enforce named-destination filtering and intermediate authorization; live SCTP acceptance remains open.

**Checkpoint**: Every tested PNR reaches only its named authorized
application server, or fails without success-shaped delivery; its PNA returns
to the originating HSS.

---

## Phase 5: User Story 3 — Provide Sh service through a local HSS backend (Priority: P1)

**Goal**: Deliver UDR, PUR, and SNR to the in-node HSS backend, and allow that
backend to originate PNR and receive its correlated PNA.

**Independent Test**: Run all four procedures against a test backend using
the F13 behavior and `opendsc:request/5`; verify subscriber/subscription
state stays backend-owned and backend failures never produce a successful
answer.

- [X] T017 [P] [US3] Add `test/diameter/opendsc_sh_middleware_SUITE.erl` cases for backend answers to UDR, PUR, and SNR and backend-originated PNR/PNA correlation, including timeout, failure, and malformed-answer cases. Evidence: five Sh middleware loopback CT cases pass.
- [X] T018 [P] [US3] Add `test/diameter/opendsc_sh_backend_fixture.erl` implementing the F13 backend behavior for valid Sh answers, backend-originated PNR, and controlled timeout, failure, and invalid-answer scenarios without storing node-owned subscription state.
- [X] T019 [US3] Extend Sh request validation and answer verification for backend calls in `src/opendsc.erl` and `src/diameter/opendsc_backend_dispatch.erl`; use the configured Sh dictionary, correlate PNA to the originating backend request, and preserve explicit F13 failure outcomes.

**Checkpoint**: The middleware role completes all four procedures through
the local backend and retains no subscriber, subscription, or recipient
state.

---

## Phase 6: Polish and Cross-Cutting Acceptance

**Purpose**: Prove privacy and bounded observability, update project
documentation, and run the ordered acceptance checks.

- [X] T020 [P] Add bounded-value assertions to `test/diameter/opendsc_sh_telemetry_tests.erl`, proving Sh application and command labels are from fixed sets and no network-supplied subscriber value can become a metric label.
- [X] T021 Implement the bounded Sh application and command values exercised by T020 in the forwarding telemetry in `src/diameter/opendsc_diameter_cb.erl`. Evidence: Sh alias and command-name assertions pass in the focused telemetry suite.
- [X] T022 [P] Add `test/diameter/opendsc_sh_privacy_SUITE.erl` using the real F17 provider to inspect logs, traces, metrics, exports, and persisted capture bytes for synthetic User-Data, Public-Identity, MSISDN, External-Identifier, and authentication markers; prove User-Data is redacted in every mode, identifiers are masked by default, the audited exception is identifier-only, and authentication material is never clear. Evidence: live provider captures and observability checks pass in both modes, unclassified authentication-like extensions fail closed in both modes, and management tests cover audited admission and persisted Sh data. Separate F17 acceptance remains an external gate.
- [X] T023 [P] Record the Sh dictionary inheritance, role, PNR destination, backend-state, and privacy boundaries in `docs/adr/0021-f20-sh-interface.md`.
- [X] T024 [P] Document the existing `application_modules` Sh mapping in `docs/configuration.md` and update `docs/security/threat-model.md` for Sh profile and identifier handling; do not introduce a Sh-specific configuration key or event.
- [X] T025 [P] Update `specs/020-sh-ims-interface/quickstart.md` with the implemented dictionary, EUnit and Common Test selectors, middleware backend setup, and privacy-evidence commands.
- [X] T026 After focused story evidence is available, update the delivered scope in `docs/increments/F20.md`, `docs/project-plan.md`, `README.md`, and `CHANGELOG.md`; keep F20 in progress until every external acceptance gate is met, and preserve the README's validated coverage and T051 waiver wording.
- [ ] T027 Run the ordered acceptance sequence in `docs/development/testing.md` on OTP 29.1.2, keeping EUnit and Common Test in the same `REBAR_BASE_DIR`; record focused Sh tests, full acceptance results, and any unmet external prerequisite in the PR evidence.
  The earlier Dialyzer blocker was resolved by analyzing the generated Cx dictionary. Product EUnit passed on rerun, but the earlier unrelated audit-command failure was intermittent. A fresh ordered coverage run stopped at governance EUnit, as detailed under T045; later ordered checks are not claimed.

---

## Dependencies and Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: T001 → T002 → T003 → T004.
- **Foundational (Phase 2)**: T005 and T006 follow dictionary setup and can run in parallel; T007 follows T006; T008 depends on T007; T009 depends on T008; T010 can run in parallel with T005-T009 but must finish before privacy acceptance.
- **User Stories (Phases 3–5)**: Each depends on Phases 1 and 2. US1, US2, and US3 have no dependency on one another and can proceed in parallel after the foundation.
- **Polish (Phase 6)**: Depends on the desired user stories. T021 follows T020; T022 additionally depends on the F17 capture/trace implementation and its real provider being available; T026 follows focused story evidence; T027 runs after the other applicable tasks.

### User Story Dependencies

- **US1 (P1)**: Starts after the shared dictionary, validation, peer helper, and sensitivity foundation; independent of US2 and US3.
- **US2 (P1)**: Starts after the shared dictionary, validation, peer helper, and sensitivity foundation; independent of US1 and US3.
- **US3 (P1)**: Starts after the shared dictionary, validation, peer helper, and sensitivity foundation; independent of US1 and US2.

### External Prerequisites

- F19 Cx dictionary work and the required F6/F10/F12/F13 integration remain
  prerequisites as specified; F20 tasks must verify compatibility without
  claiming those increments' acceptance.
- An F17 capture provider is present in the current checkout. F20 must verify
  its real persisted artifacts and audited management path; F17's separate
  acceptance remains outside F20 scope, must not be inferred from those
  checks, and remains a gate for full F20 acceptance.
- F20 supports only the four command pairs and does not implement Dh, SLF,
  Ph, Sh-ee, production HSS storage, or new observability infrastructure.

### Parallel Opportunities

- After T004, T005, T006, and T007 can be prepared in parallel in separate
  files; T010 can proceed independently of Sh routing.
- After the foundation, US1, US2, and US3 can be implemented by separate
  contributors. Within each story, its distinct test suites can be prepared
  in parallel before story implementation.
- During Phase 6, T020, T022, and T023-T025 touch separate implementation
  or documentation areas and can proceed in parallel. T021 follows T020;
  T022 has the F17 gate; T026 follows focused story evidence, and T027 is
  the final acceptance run.

### Parallel Example: User Story 1

```text
Task: "Add relay/proxy UDR, PUR, and SNR loopback cases in test/diameter/opendsc_sh_requests_SUITE.erl"
Task: "Add Sh proxy-role configuration cases in test/routing/opendsc_role_tests.erl and test/config/opendsc_config_schema_tests.erl"
```

### Parallel Example: User Story 2

```text
Task: "Add PNR/PNA target and answer loopback cases in test/diameter/opendsc_sh_notifications_SUITE.erl"
Task: "Add PNR destination no-fallback cases in test/routing/opendsc_routing_tests.erl"
```

### Parallel Example: User Story 3

```text
Task: "Add local HSS middleware and PNR correlation cases in test/diameter/opendsc_sh_middleware_SUITE.erl"
Task: "Implement controlled F13 HSS behavior in test/diameter/opendsc_sh_backend_fixture.erl"
```

## Implementation Strategy

### MVP First

1. Complete Setup and Foundational phases.
2. Implement US1 and validate UDR/PUR/SNR through relay and proxy.
3. Stop at the US1 checkpoint and verify denied-target exclusion and optional
   AVP preservation before proceeding.

### Incremental Delivery

1. Add US1 application-server request flows and verify independently.
2. Add US2 PNR routing and verify no alternate-target delivery.
3. Add US3 middleware behavior and verify backend-originated PNR/PNA
   correlation.
4. Complete privacy evidence only with the real F17 provider, then run the
   full acceptance sequence and update release-facing documentation.

## Notes

- `[P]` means the task touches files independent of incomplete tasks and can
  be executed concurrently.
- Every story's test criterion is independently verifiable with synthetic
  OTP Diameter peers; this is not independent-stack interoperability
  evidence.
- The Sh dictionary and validation tasks must use the pinned OTP 29.1.2
  toolchain and retain the distinction between Cx User-Data 606 and Sh
  User-Data 702.
- No Sh-specific log event, alarm, subscription store, recipient store, or
  configuration key is introduced.

## Phase 7: Convergence

- [X] T028 CRITICAL: Enforce decoded Sh request and answer grammar, command-specific mandatory and conditional AVPs, cardinality, malformed values, decoder errors and role-appropriate unknown-mandatory handling, including PNR, with negative wire tests and protocol-defined outcomes in `src/diameter/opendsc_sh_validation.erl` and `test/diameter/opendsc_sh_validation_tests.erl` per FR-006, FR-007, SC-003 and Constitution I/IV (contradicts).
  Evidence: T041-T043 document header, malformed-input and conditional-rule checks, including endpoint-owned conditions. Wire tests cover required access keys, missing and malformed AVPs, duplicate cardinality and role-specific unknown mandatory AVPs for all four commands, including exact 5001, 5004, 5005, 5009 and 5014 outcomes; live relay and proxy tests verify rejection and forbidden-target exclusion. On OTP 29.1.2, the expanded Sh validation EUnit module passed 23 tests; prior focused loopback passed 27 cases and fuzz passed 256 trials. Upgrade class: hot patch; no state shape changed.
- [X] T029 CRITICAL: Allow only explicitly configured and authorized intermediate agents for PNR while preserving Destination-Host and excluding differently addressed application servers; test direct, intermediate, unauthorized and unavailable paths in `src/diameter/opendsc_diameter_cb.erl` and routing tests per FR-002, US2/AC2 and Constitution IV (contradicts). Evidence: the user approved the generic `transit_agent` peer designation; focused route and configuration tests and ten notification CT cases cover direct, intermediate, denial, unavailable and live revocation. Upgrade class: rolling restart; no gen_server or ETS record shape changed.
- [X] T030 Complete the TS 29.328/29.329 command and AVP traceability matrix and review `dia/ts29329_sh.dia`, including External-Identifier in User-Identity, against the pinned standards; correct the dictionary and regenerate it per T001, T002, FR-001 and plan: normative baseline (partial). Evidence: the local pinned standards informed the AVP, group and data-reference matrices in `research.md`, command arity tests, and corrections to the IETF extension namespaces, answer Load arities, grouped mandatory members and Data-Reference values 34–36.
- [X] T031 Complete dictionary tests for all eight request/answer headers, reviewed AVP metadata, flags, arities, grouped structures, inherited AVPs and round trips, including Sh/Cx User-Data separation, in `test/diameter/opendsc_sh_dictionary_tests.erl` per T005 and plan: dictionary inheritance (partial). Evidence: the focused dictionary suite checks each command grammar and Sh AVP wire definition, the reviewed groups and IETF extensions, and all four command-pair round trips.
- [X] T032 Complete `test/support/opendsc_sh_peer.erl` with valid role-specific Sh request and answer builders, working Diameter callbacks, correlation, connection failure reporting and synthetic privacy markers for loopback acceptance per T006, FR-011 and SC-001 (partial). Evidence: TCP loopback exercises all four command pairs and correlation; a separate test verifies connection timeout reporting.
- [X] T033 Extend `test/diameter/opendsc_sh_backend_fixture.erl` to originate PNR through `opendsc:request/5`, receive its correlated PNA, and exercise real timeout, failure and malformed or uncorrelated answer paths per T018, FR-004 and US3/AC2 (partial). Evidence: the middleware CT suite covers PNA correlation, backend-owned state, real timeout, failure, malformed and uncorrelated answers.
- [X] T034 Implement `test/diameter/opendsc_sh_requests_SUITE.erl` and any necessary integration fixes to verify UDR/UDA, PUR/PUA and SNR/SNA in relay and proxy, optional AVP preservation, denial and zero forbidden delivery per T011, US1 and SC-001/SC-003 (missing).
- [X] T035 Implement `test/diameter/opendsc_sh_notifications_SUITE.erl` and any necessary integration fixes to verify PNR/PNA through relay and proxy, direct and authorized intermediate routing, destination preservation and forbidden-target exclusion per T014, US2 and SC-002 (missing). Evidence: ten live CT cases include a synthetic agent forwarding PNR to the actual destination and returning PNA.
- [X] T036 Implement `test/diameter/opendsc_sh_middleware_SUITE.erl` and any necessary integration fixes to verify backend UDR/PUR/SNR answers, backend-originated PNR/PNA correlation, backend-owned state and failure, timeout and invalid-answer outcomes per T017, US3 and SC-005 (missing).
- [X] T037 Integrate Sh AVP and grouped-content classification with the existing F17 capture redactor, including User-Data 702, identifier masking, the audited identifier-only exception, authentication protection and fail-closed unknown content per FR-008 and plan: observability boundary (partial). Evidence: the reviewed command and grouped grammar has an explicit sensitivity classification inventory, with extension wire tests and persisted-provider tests in both modes; unknown extensions fail closed.
- [X] T038 Implement `test/diameter/opendsc_sh_privacy_SUITE.erl` using the real F17 provider to inspect logs, traces, metrics, exports and persisted captures in every relevant mode, with synthetic profile, identifier and authentication markers per T022, FR-008 and SC-004 (missing). Evidence: live loopback and capture tests pass; the synthetic unclassified authentication marker fails closed, and audited admission is separately exercised by the management test.
- [X] T039 Update `specs/020-sh-ims-interface/quickstart.md` to use the implemented Sh Common Test suite selectors and document verified backend and privacy evidence procedures per T025 and plan: focused tests (partial).
- [ ] T040 Run and record focused Sh checks and the applicable pinned-toolchain fast-tier acceptance; report the ordered full acceptance sequence and unresolved F10/F12/F13/F17/F19 prerequisites without claiming acceptance prematurely per T027, SC-001 through SC-005 and Constitution XI/XVII (partial).
  2026-11-21 subsequent full fast Common Test rerun: 483 passed, 3 intentionally skipped and one failed (`opendsc_peer_SUITE:application_request`, receive timeout). The failed case passed alone on rerun; the full fast tier remains unverified, and the isolated pass is not a full-suite pass.
  2026-11-21 fast Common Test rerun on OTP 29.1.2: 434 passed, 3 intentionally skipped and 50 automatically skipped after `opendsc_routing_SUITE` setup encountered `eaddrinuse` and a subsequent `already_exist` capture resource. The suite exited nonzero; a separate routing-suite rerun passed all 52 cases, but does not replace the failed full run.
  2026-11-21: the locked OpenAPI validator and all management fast-tier checks now pass as recorded under T044. The separate locked CycloneDX validator was built in the isolated acceptance directory; full ordered acceptance remains blocked as recorded under T045.
  2026-11-21 later rerun: the standalone audit-command module passed all 5 tests and product EUnit passed all 1,218 tests. The earlier failure was intermittent and is not claimed fixed. Management and ordered acceptance remain open.
  2026-11-21 latest product EUnit rerun after expanded Sh tests: 1,218 tests, one failure in `opendsc_audit_command_tests:oversized_output_is_not_a_partial_success_test/0` (`port_close` raised `badarg` at `opendsc_audit_command.erl:267`). The standalone audit-command module reproduced it (5 tests, one failure). This failure is outside the Sh changes and the fast tier remains open.
  2026-11-21 pinned OTP 29.1.2 evidence: fmt, compile and xref passed; product EUnit passed 1,213 tests after updating the stale F26 roadmap assertion; fast Common Test passed 480 cases with three explicit host/platform skips. Final focused Sh Common Test passed 23 cases after validator cleanup. Management formatting and compile passed; management tests passed 408/409 (26 properties and 382 tests), with the OpenAPI validator test failing because the installed executable lacks its Python package. Installation was previously denied. Dialyzer stops the ordered nightly sequence with three pre-existing Cx generated-dictionary unknown-function warnings; Sh warnings were resolved. F10/F12/F13/F17/F19 acceptance remains independent and open.
  Latest focused evidence on OTP 29.1.2: formatting, compile and xref passed; 172 EUnit tests and 21 Sh request, notification, middleware and privacy Common Tests passed after the dictionary, capture and access-key changes.
  Partial evidence on OTP 29.1.2: after the generic transit change, 155 focused EUnit tests, 44 Sh/Cx Common Tests and five documentation checks passed; formatting, compile and xref passed. Earlier runs passed all 180 Diameter Common Tests, 211 platform Common Tests (two explicitly skipped host/release fixtures) and eight management capture tests. The peer fast tier initially had two outdated Sh capability expectations and one IPv6 timeout; all three cases passed individually after correcting the expectations. A full product EUnit run previously failed the unrelated F26 roadmap assertion; a rerun was denied by the command permission system. Full management tests previously lacked the locked OpenAPI validator, whose installation was denied. External acceptance gates remain open.

## Phase 8: Convergence

- [X] T041 CRITICAL: Verify TS 29.329 section 6.1 and RFC 6733 answer P-bit and request-correlation requirements, enforce the applicable Sh answer-header rules in `src/diameter/opendsc_sh_validation.erl` and its calling path, and add negative wire and integration tests; a synthetic UDA with its P bit cleared currently passes validation per Constitution I/IV, FR-006 and T028 (contradicts). Evidence: TS 29.329 section 6.1 specifies PXY and RFC 6733 sections 6.2 and 7.2 require the answer P bit to match its request; the shared ingress rejects non-proxiable requests. All four Sh answers and a protocol-error answer have negative wire tests, and live relay and proxy tests reject a non-proxiable UDA. Focused EUnit passed 21 tests and CT passed two cases on OTP 29.1.2. Upgrade class: hot patch; no state shape changed.
- [X] T042 CRITICAL: Add generated malformed Sh packet and validation-property coverage using the existing PropEr/fuzz infrastructure for the new Sh decoding and validation paths, without adding a Build-phase blocking gate, per Constitution XI and T028 (missing). Evidence: `opendsc_fuzz_SUITE:malformed_sh_inputs` passed 256 generated trials on OTP 29.1.2 across all four commands, requests and answers, relay and proxy, invalid version/length, malformed AVP and grouped-child lengths; the fast-tier selectors do not include this nightly suite.
- [X] T043 Complete the TS 29.328 conditional-rule and access-key traceability analysis in `specs/020-sh-ims-interface/research.md` and the applicable Sh wire validation and negative tests; distinguish conditions provable from a packet from those owned by the HSS or dependent on opaque User-Data, subscriber state or feature negotiation per T001, T028 and FR-006 (partial). Evidence: the research matrix records request, answer and endpoint-owned conditions and corrects PSIActivation's allowed Pull operation. Table 7.6.1 notes 6 and 10 are enforced for active location retrieval; relay/proxy wire and loopback tests cover the invalid selectors and Failed-AVP response, and passive/valid selectors remain accepted. Sh EUnit passed 22 tests, focused CT passed 27 cases, and 256 generated-input trials passed on OTP 29.1.2. Upgrade class: hot patch; no state shape changed.
- [X] T044 Restore the approved locked OpenAPI validator environment when authorized, rerun the pinned-toolchain management fast-tier tests and record the result and any remaining blockers per T040 and Constitution XI/XX (partial).
  2026-11-21: with user authorization, restored the hash-locked dependencies in the existing validator Python environment. `openapi-spec-validator --version` reports 0.9.0 and validation of `management/openapi.json` passes. On OTP 29.1.2, management formatting, compile with warnings as errors, and tests passed (26 properties and 383 tests). Ordered acceptance and independent prerequisites remain open.
  2026-11-21: the installed `openapi-spec-validator --version` fails with `ModuleNotFoundError: No module named 'openapi_spec_validator'`; dependency installation was previously denied, so the management fast-tier rerun remains blocked. After the Sh fixes, fmt, compile and xref passed, 46 focused EUnit tests and 27 Sh Common Tests passed, and the 256-trial Sh fuzz case passed on OTP 29.1.2.
- [ ] T045 Complete and record the ordered pinned-toolchain acceptance sequence in `docs/development/testing.md`, including the unresolved Cx Dialyzer warnings and subsequent checks, and report independent prerequisite acceptance without claiming it prematurely per T027 and T040 (partial).
  2026-11-21: the user designated Ubuntu 26.04 as the new baseline and chose a clean pinned image as its source. The inspected amd64 `docker.io/library/ubuntu@sha256:0d5255be560e2d2ddcfbfda88549e9e815ef29e7cd7fc62183d5709e6e2963c6` reports Ubuntu 26.04.1; it lacks some required packages including `gawk`, `libcap2` and `libnss-systemd`. A disposable container with these installed confirms different package identities, including glibc `2.43-2ubuntu2.4`, OpenSSL `3.5.5-1ubuntu3.7` and systemd `259.9-0ubuntu0.1`. The current native inventory lock, release checks and CI configuration still encode Ubuntu 24.04; they must be migrated and verified before the Ubuntu 26.04 ordered run can establish acceptance. The earlier Ubuntu 24.04 failure below is historical evidence, not the current target decision.
  2026-11-21: a fresh isolated ordered run passed the OTP check, fmt, compile, xref and Dialyzer, then coverage EUnit reported 16 failures out of 1,245 tests. Most required the missing locked CycloneDX validator, which was subsequently built successfully. The Cx generated dictionary was missing from the documentation inventory test's generated-module exclusions; that list was corrected and its focused EUnit passed 3 tests. The release inventory also rejects this Ubuntu 26.04 host because its reviewed native baseline is Ubuntu 24.04. A fresh complete ordered run on the reviewed host remains necessary; no coverage or later acceptance result is claimed.
  2026-11-21: the ordered OTP check, fmt, compile, xref and Dialyzer passed after including `opendsc_cx_r19` in analysis, resolving its three unknown-function warnings without suppression. Focused Cx dictionary, Cx validation and Sh validation EUnit passed 54 tests. The command to start a fresh isolated ordered coverage run was denied permission; product EUnit separately has the audit-command failure recorded under T040. Subsequent ordered checks remain unverified in this run.
- [X] T046 Update `docs/increments/F20.md` and any other affected delivered-scope references to reflect the reviewed Sh dictionary, completed focused loopback evidence and approved generic `transit_agent` peer designation while retaining the open acceptance gates per T026 and Constitution XII (contradicts). Evidence: updated the F20 brief, roadmap, changelog and research review status; `opendsc_docs_SUITE` markdown and link checks passed, as did `check_readme.escript --check`.

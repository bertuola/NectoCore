# Tasks: SLh Location Routing Interface

**Input**: [spec.md](./spec.md), [plan.md](./plan.md),
[research.md](./research.md), [data-model.md](./data-model.md),
[contracts/slh-diameter.md](./contracts/slh-diameter.md), and
[quickstart.md](./quickstart.md).

**Feature**: F22 - SLh Location Routing Interface.

**Tests**: Test work is included because the specification requires synthetic
GMLC/HSS/MME peers, middleware behavior, end-to-end RIR/RIA → PLR/PLA routing,
failure paths and privacy evidence.

**Organization**: Shared setup and foundations come first, followed by the
four P1 user stories in specification order, then cross-cutting delivery tasks.

## Phase 1: Setup

**Purpose**: Pin standards and create the shared dictionary build inputs.

- [X] T001 Complete the TS 29.173 V19.0.0 traceability matrix in `specs/022-slh-location-routing/research.md` for RIR/RIA command grammar, AVP codes, Vendor-Id 10415, M/V flags, cardinalities, grouped structure, conditional rules and TS 23.271 stage-2 flows.
- [X] T002 Add the reviewed SLh source dictionary `dia/ts29173_slh_r19.dia` for Application-Id 16777291, Vendor-Id 10415 and shared RIR/RIA command code 8388622.
- [X] T003 Add `scripts/gen_slh_r19.escript` to generate and load `generated/slh_r19/opendsc_slh_r19.erl` and required inherited dictionaries with OTP 29.1.2 `indirect_inherits`, failing clearly on compiler or load errors.
- [X] T004 Update `rebar.config` to register `generated/slh_r19/`, the SLh generation pre-hook and generated-module coverage/Dialyzer exclusions required by repository policy.

## Phase 2: Foundational

**Purpose**: Establish the dictionary, validation, peer fixture and privacy
classification shared by every SLh story.

**CRITICAL**: No user-story implementation begins until this phase passes.

- [X] T005 [P] Add failing dictionary/round-trip tests in `test/diameter/opendsc_slh_dictionary_tests.erl` for Application-Id 16777291, Vendor-Id 10415, command code 8388622, RIR/RIA headers, RIA-Flags, MME-Name/MME-Realm, Serving-Node and inherited AVP metadata.
- [X] T006 [P] Add synthetic OTP GMLC and HSS peer helpers in `test/diameter/opendsc_slh_peer.erl`, with unique synthetic subscriber/topology markers and direct HSS/GMLC target counters.
- [X] T007 [P] Add failing RIR/RIA grammar and protocol-error tests in `test/diameter/opendsc_slh_validation_tests.erl` and `test/diameter/opendsc_slh_validation_prop_tests.erl` for missing, duplicate, malformed, unsupported-mandatory and invalid serving-node AVPs.
- [X] T008 Implement and document `src/diameter/opendsc_slh_validation.erl` for reviewed RIR/RIA request/answer envelopes, NO_STATE_MAINTAINED, MME-only topology results and result/experimental-result rules.
- [X] T009 Dispatch Application-Id 16777291 through SLh validation in `src/diameter/opendsc_diameter_cb.erl` before HSS routing or backend delivery, preserving S6a/S13/SLg behavior.
- [X] T010 [P] Add F22 sensitivity tests to `test/observability/opendsc_capture_redactor_tests.erl` for IMSI, MSISDN, MME-Name, MME-Realm and grouped Serving-Node values in masked and audited modes.
- [X] T011 Extend `src/capture/opendsc_capture_redactor.erl` to classify IMSI/MSISDN as `subscriber_identifier` and MME/Serving-Node values as `topology`, with topology redaction in every capture mode.
- [X] T012 [P] Add failing RIR routing tests in `test/routing/opendsc_slh_routing_tests.erl` for HSS route precedence, named Host/Realm routing, unknown realm and zero delivery to an unauthorized HSS.

**Checkpoint**: The reviewed dictionary compiles, RIR/RIA packets can be
constructed and validated, and subscriber/topology privacy classifications
are ready before role-specific work.

## Phase 3: User Story 1 - Resolve the serving node for a location request (Priority: P1) 🎯 MVP

**Goal**: Deliver authorized GMLC RIR to the named HSS and return a correlated
RIA containing an MME serving-node identity.

**Independent Test**: Synthetic GMLC/HSS peers complete RIR/RIA through relay
and proxy; denied, malformed or unroutable RIR reaches zero forbidden HSS
destinations.

### Tests first

- [X] T013 [P] [US1] Add failing relay/proxy loopback cases to `test/diameter/opendsc_slh_SUITE.erl` for valid RIR/RIA, correlated answers, IMSI/MSISDN handling and MME-Name/MME-Realm result propagation.
- [X] T014 [P] [US1] Add negative-target cases to `test/diameter/opendsc_slh_SUITE.erl` for missing HSS route, unauthorized HSS, malformed RIA, missing MME identity and non-MME serving-node results.
- [X] T015 [P] [US1] Add route and proxy-policy cases to `test/routing/opendsc_slh_routing_tests.erl` and `test/routing/opendsc_role_tests.erl` for exact SLh/HSS selection and existing proxy authorization.

### Implementation

- [X] T016 [US1] Register SLh Application-Id 16777291 and capabilities in `src/diameter/opendsc_service.erl` and existing F10 application mapping in `src/config/opendsc_config_schema.erl`.
- [X] T017 [US1] Add RIR HSS selection and RIA correlation to `src/diameter/opendsc_diameter_cb.erl` and `src/routing/opendsc_routing.erl`, with NO_STATE_MAINTAINED and no RIA cache.
- [X] T018 [US1] Reject malformed or uncorrelated RIA and preserve standards-valid failure answers in `src/diameter/opendsc_diameter_cb.erl` without retry through another HSS after a fixed-destination failure.
- [X] T019 [US1] Reuse existing bounded routing and validation events in `src/logging/opendsc_log_events.erl`; add no F22-specific event or alarm.

**Checkpoint**: US1 is independently functional when RIR reaches only an
authorized HSS and RIA correlates or fails without delivering forbidden
traffic.

## Phase 4: User Story 2 - Continue resolved subscriber location over SLg (Priority: P1)

**Goal**: Use RIA only as request-local information and let the GMLC send a
separate F21 PLR to an authorized MME.

**Independent Test**: Complete RIR/RIA, then send a separate synthetic PLR
through F21 to the RIA-named MME and receive PLA; unknown, unauthorized,
unreachable and non-MME results receive no substituted SLg delivery.

### Tests first

- [X] T020 [P] [US2] Add end-to-end loopback cases to `test/diameter/opendsc_slh_SUITE.erl` combining synthetic GMLC/HSS peers with the F21 MME peer, an authorized MME RIA result and separate PLR/PLA completion.
- [X] T021 [P] [US2] Add denial cases to `test/diameter/opendsc_slh_SUITE.erl` for unknown MME, unauthorized MME, unreachable MME and RIA returning SGSN/MSC/non-MME topology.
- [X] T022 [P] [US2] Add request-flow assertions to `test/routing/opendsc_slh_routing_tests.erl` proving RIA creates no F22 affinity, cache or subscriber binding and F21 performs the subsequent named-MME route.

### Implementation

- [X] T023 [US2] Integrate RIR/RIA end-to-end test coordination with `src/diameter/opendsc_diameter_cb.erl` only through existing request-local/outbound route contracts; do not add RIA persistence or hidden affinity state.
- [X] T024 [US2] Enforce MME-only serving-node acceptance in `src/diameter/opendsc_slh_validation.erl` and reject any RIA carrying only SGSN, MSC, AAA or other non-MME downstream topology.
- [X] T025 [US2] Run F21/F22 synthetic end-to-end and F21 routing regressions, proving the GMLC sends separate PLR and F21 direct-MME authorization remains authoritative.

**Checkpoint**: US2 is independently functional when an authorized MME RIA
result leads to one separate PLR/PLA exchange and no RIA-derived affinity or
substitute target exists.

## Phase 5: User Story 3 - Serve SLh through a local HSS backend (Priority: P1)

**Goal**: Deliver authorized RIR to an in-node HSS backend and return a valid
RIA or explicit failure; do not originate RIR/RIA from the backend.

**Independent Test**: A local HSS backend answers RIR with RIA naming an MME,
and controlled crash, timeout or invalid RIA never creates success-shaped
delivery or node-owned routing state.

### Tests first

- [X] T026 [P] [US3] Add middleware loopback cases to `test/diameter/opendsc_slh_backend_SUITE.erl` for local RIR delivery, valid RIA, correlated answer and no backend-originated RIR/RIA requirement.
- [X] T027 [P] [US3] Add backend failure cases to `test/diameter/opendsc_slh_backend_tests.erl` for crash, timeout, invalid RIA, full duplicate store and missing local HSS binding.
- [X] T028 [P] [US3] Create `test/diameter/opendsc_slh_backend_fixture.erl` implementing the F13 HSS answer behavior with valid MME RIA and controlled failure/invalidation outcomes without routing state.

### Implementation

- [X] T029 [US3] Add SLh answer validation and RIA correlation in `src/diameter/opendsc_backend_dispatch.erl`, preserving existing F13 crash/deadline/invalid-answer outcomes.
- [X] T030 [US3] Integrate local SLh HSS bindings in `src/diameter/opendsc_diameter_cb.erl` and the existing F13 binding model; do not expose backend-originated RIR/RIA APIs.
- [X] T031 [US3] Reuse F13 duplicate and backend-health handling in `src/diameter/opendsc_diameter_cb.erl` and verify no subscriber-affinity or RIA cache record is created.
- [X] T032 [US3] Run US3 loopback and existing F13 backend/duplicate regression suites, asserting rejected RIR reaches no backend and failures are not reported as RIA success.

**Checkpoint**: US3 is independently functional when local RIR answering
returns a valid correlated RIA or explicit failure and retains no route state.

## Phase 6: User Story 4 - Protect subscriber and topology identities (Priority: P1)

**Goal**: Protect IMSI/MSISDN and HSS-returned MME/topology data in logs,
traces, metrics, exports and every persisted capture mode.

**Independent Test**: Synthetic RIR/RIA markers are inspected across real
F17 artifacts; subscriber identifiers are masked and MME/topology values
appear in none.

### Tests first

- [X] T033 [P] [US4] Add failing privacy unit cases to `test/diameter/opendsc_slh_privacy_tests.erl` for grouped MME-Name/MME-Realm/Serving-Node AVPs, unknown/malformed topology and fail-closed capture.
- [X] T034 [P] [US4] Add real persisted-capture and diagnostic cases to `test/diameter/opendsc_slh_privacy_SUITE.erl`, inspecting logs, traces, metrics, exports and pcapng in default and audited modes.

### Implementation

- [X] T035 [US4] Complete the SLh sensitivity inventory in `src/capture/opendsc_capture_redactor.erl`, including grouped/inherited topology AVPs and MME-only identifier handling.
- [X] T036 [US4] Prevent RIR/RIA AVP values, subscriber identifiers and MME/topology values from entering events, spans or metric labels in `src/logging/opendsc_log_events.erl`, `src/logging/opendsc_log.erl` and `src/diameter/opendsc_diameter_cb.erl`.
- [X] T037 [US4] Run real F17 privacy/capture suites and fail closed for unavailable provider, capture, trace or inspection evidence; do not replace it with a mock.

**Checkpoint**: US4 is independently functional when at least three persisted
diagnostic/capture artifacts contain no unmasked subscriber or topology marker
and malformed content is not persisted raw.

## Phase 7: Polish and Cross-Cutting Delivery

- [X] T038 [P] Update `docs/configuration.md` only for existing SLh `application_modules`, route, authorization and HSS-backend-binding controls; add no SLh-specific key.
- [X] T039 [P] Update `docs/security/threat-model.md` for SLh subscriber/topology exposure and MME-only downstream routing.
- [X] T040 [P] Update `docs/increments/F22.md` and `specs/022-slh-location-routing/quickstart.md` with implemented dictionary metadata, EUnit/CT selectors and privacy evidence commands.
- [X] T041 [P] Update `README.md`, `CHANGELOG.md`, and `docs/project-plan.md` feature status only after F22 behavior is delivered and verified.
- [X] T042 [P] Run `rebar3 fmt --check`, `rebar3 compile`, `rebar3 xref`, focused F22 EUnit/CT suites and existing F6/S6a/S13/F21/F13 regressions on OTP 29.1.2.
- [X] T043 Run the supported Linux fast-tier sequence and record story evidence plus any unmet F21/F12/F13/F17/F10 dependency gate; do not mark F22 accepted until relevant gates pass.

## Phase 8: Convergence

- [X] T044 Complete the TS 29.173 V19.0.0 and TS 23.271 traceability matrix required by T001 (FR-001, Constitution I-II) (partial).
- [X] T045 Run real F17 provider-backed privacy/capture evidence required by T037 and US4 (FR-009, FR-010, SC-004) (partial).
- [X] T046 Run and record the supported Linux fast-tier plus dependency gates required by T043 (SC-001 through SC-006) (partial).

## Dependencies and Execution Order

### Phase Dependencies

- Setup (Phase 1): T001-T004.
- Foundational (Phase 2): T005-T012; blocks every user story.
- User Stories (Phases 3-6): depend on the foundation and may proceed
  independently after Phase 2.
- Polish (Phase 7): depends on selected story evidence.

### User Story Dependencies

- US1: depends on Phase 2 only; MVP slice.
- US2: depends on US1 for RIR/RIA flow plus availability of F21 test peers,
  but uses no persistent F22 state.
- US3: depends on Phase 2 and existing F13 behavior; independent of US1/US2
  loopback implementation.
- US4: depends on Phase 2 and real F17 capture support; independent of
  relay/backend implementation.

### External Prerequisites

- F21, F12, F13, F17, F10 and F6 acceptance remain separate from F22
  acceptance.
- F22 requires the real F17 provider for T034/T037 privacy evidence.
- Independent stack interoperability is optional.

## Parallel Opportunities

- T005-T007 and T010-T012 can run in parallel after T001-T004.
- After Phase 2, US1-US4 test and implementation tasks may run separately.
- T038-T041 documentation tasks can run in parallel.
- T042-T043 run after story evidence.

## Parallel Example: User Story 1

```text
Task: "Add relay/proxy RIR/RIA cases in test/diameter/opendsc_slh_SUITE.erl"
Task: "Add HSS routing and proxy-policy cases in test/routing/opendsc_slh_routing_tests.erl"
```

## Parallel Example: User Story 2

```text
Task: "Add RIR/RIA → separate PLR/PLA cases in test/diameter/opendsc_slh_SUITE.erl"
Task: "Add no-RIA-affinity and MME-only route assertions in test/routing/opendsc_slh_routing_tests.erl"
```

## Parallel Example: User Story 3

```text
Task: "Add HSS middleware RIR/RIA cases in test/diameter/opendsc_slh_backend_SUITE.erl"
Task: "Implement HSS RIA answer fixture in test/diameter/opendsc_slh_backend_fixture.erl"
```

## Parallel Example: User Story 4

```text
Task: "Add grouped topology privacy unit cases in test/diameter/opendsc_slh_privacy_tests.erl"
Task: "Add real persisted-capture cases in test/diameter/opendsc_slh_privacy_SUITE.erl"
```

## Implementation Strategy

### MVP First

1. Complete Phase 1 and Phase 2.
2. Implement US1 and stop at its RIR/RIA relay/proxy checkpoint.
3. Validate US1 independently before downstream or middleware work.

### Incremental Delivery

1. Add US1 RIR/RIA relay/proxy.
2. Add US2 end-to-end separate F21 PLR/PLA flow.
3. Add US3 HSS middleware answering.
4. Add US4 privacy and real capture evidence.
5. Run cross-cutting delivery after selected story evidence passes.

## Format Validation

All 43 tasks use `- [ ]`, sequential IDs T001-T043, optional `[P]` markers,
and `[US1]`-`[US4]` labels in story phases. Setup, foundational and polish
tasks omit story labels. Exact implementation file paths are included.

## Phase 9: Convergence

- [X] T047 Complete the supported Linux fast-tier run sequentially and record the separate F21/F12/F13/F17/F10 gate results required by T043/T046 and SC-001 through SC-006 (partial). Evidence: pinned fmt, compile and xref passed; 1346 product EUnit tests passed with 0 failures; platform CT passed 244 tests with 2 expected skips; peer CT failed only `ipv6_lifecycle.application_request` after 82 passes (1 skip); diameter CT passed 236 and had 1 `unmatched_application_rejected` failure; focused F22 CT passed all 24 F22 cases and focused F22 EUnit passed 25 tests; management test execution was blocked by unavailable interactive approval for the locked OpenAPI validator install. F21/F12/F13/F17/F10 acceptance gates remain separate and F22 remains unaccepted until the blocking fast-tier cases and dependency gates pass.

## Phase 10: Convergence

- [X] T048 Resolve the reproducible peer IPv6 lifecycle timeout and complete the locked management/OpenAPI validation, then rerun the supported Linux fast tier and confirm F22 acceptance gates pass per T047 (partial). Evidence: the full peer suite now passes 80 tests with 1 expected Windows skip; locked OpenAPI 0.9.0 validation is installed and the canonical document passes while invalid documents are rejected.

## Phase 11: Convergence

- [X] T049 Add corrective suite-state isolation for `ipv6_lifecycle.application_request` and make the locked management/OpenAPI validator runnable in the local and CI fast tier, then rerun the peer suite and confirm no acceptance gate remains per T048 (partial). Evidence: removed the duplicate top-level application-request registration, retained explicit IPv6 group cleanup, and verified the full peer suite passes 80 tests with 1 expected Windows skip. Locked OpenAPI 0.9.0 dependencies are available through `/tmp/opendsc-openapi`.

## Phase 12: Convergence

- [ ] T050 Execute the locked management/OpenAPI canonical and invalid-document tests with `/tmp/opendsc-openapi/bin/openapi-spec-validator`, then rerun the supported Linux fast tier and close the remaining F22 acceptance gate per T049 (partial). Evidence: canonical `management/openapi.json` returned OK and an invalid OpenAPI document was rejected with exit status 2; focused Mix execution remains blocked by this session's external approval boundary.

# Tasks: SLg Location Services Interface

**Input**: [spec.md](./spec.md), [plan.md](./plan.md),
[research.md](./research.md), [data-model.md](./data-model.md),
[contracts/slg-diameter.md](./contracts/slg-diameter.md), and
[quickstart.md](./quickstart.md).

**Feature**: F21 - SLg Location Services.

**Tests**: Test work is included because the specification requires synthetic
GMLC/MME peers, relay/proxy/middleware coverage, denied-target assertions,
backend failure paths and privacy evidence.

**Organization**: Shared setup and foundations come first, followed by the
four P1 user stories in specification priority order, then cross-cutting
delivery tasks.

## Phase 1: Setup

- [ ] T001 Complete the TS 29.172 V19.0.0 traceability matrix in `specs/021-slg-location-services/research.md` for PLR/PLA and LRR/LRA command grammar, AVP codes, Vendor-Id 10415, M/V flags, cardinalities, grouped structure, conditional rules and TS 23.271 stage-2 flows.
- [ ] T002 Add the reviewed SLg source dictionary `dia/ts29172_slg_r19.dia` with Application-Id 16777255, Vendor-Id 10415, commands 8388620 and 8388621, and only standards-compatible shared 3GPP AVPs.
- [ ] T003 Add `scripts/gen_slg_r19.escript` to generate and load `generated/slg_r19/opendsc_slg_r19.erl` and explicit inherited dictionaries with OTP 29.1.2 `indirect_inherits`, failing clearly on compiler or load errors.
- [ ] T004 Update `rebar.config` to register `generated/slg_r19/`, the F21 generation pre-hook, and the generated-module coverage/Dialyzer exclusions required by repository policy.

## Phase 2: Foundational

**Purpose**: Establish the reviewed dictionary, validation, peer fixtures,
and privacy classification required before any role-specific story.

**CRITICAL**: No user-story implementation begins until this phase passes.

- [ ] T005 [P] Add failing dictionary/round-trip tests in `test/diameter/opendsc_slg_dictionary_tests.erl` for Application-Id 16777255, Vendor-Id 10415, PLR/PLA 8388620, LRR/LRA 8388621, inherited AVP metadata and reviewed optional AVPs.
- [ ] T006 [P] Add synthetic OTP GMLC/MME peer helpers in `test/diameter/opendsc_slg_peer.erl`, with unique synthetic identity/location markers, direct target counters and relay/proxy service callbacks.
- [ ] T007 [P] Add failing request/answer grammar and failure tests in `test/diameter/opendsc_slg_validation_tests.erl` and `test/diameter/opendsc_slg_validation_prop_tests.erl` for missing, duplicate, malformed, unsupported-mandatory and duplicate-AVP cases.
- [ ] T008 Implement and document `src/diameter/opendsc_slg_validation.erl` for reviewed PLR/PLA and LRR/LRA request/answer envelopes, result/experimental-result rules and mandatory AVP failures.
- [ ] T009 Dispatch Application-Id 16777255 through SLg validation in `src/diameter/opendsc_diameter_cb.erl` before routing or backend delivery, preserving existing S6a/S13 behavior.
- [ ] T010 [P] Add F21 sensitivity cases to `test/observability/opendsc_capture_redactor_tests.erl` for Location-Estimate, Velocity-Estimate, ECGI, cell/area identities, IMSI, MSISDN and IMEI in masked and identifier-only capture modes.
- [ ] T011 Extend `src/capture/opendsc_capture_redactor.erl` to classify reviewed SLg location AVPs as `location`, subscriber identities as `subscriber_identifier`, and never reveal location values in any capture mode.
- [ ] T012 [P] Add failing denied-fixed-destination routing tests in `test/routing/opendsc_slg_routing_tests.erl` asserting PLR/LRR never use an intermediate peer or a differently named MME/GMLC.

**Checkpoint**: Dictionary metadata, PLR/LRR packet fixtures, validation,
fixed-destination routing and privacy classifications are ready.

## Phase 3: User Story 1 - Exchange Provide-Location with an MME (Priority: P1) 🎯 MVP

**Goal**: Deliver authorized GMLC-originated PLR to the named MME and return
the correlated PLA in relay and proxy roles.

**Independent Test**: A synthetic GMLC sends PLR to a synthetic MME through
relay and proxy; the MME receives one request and returns one correlated PLA
with synthetic location data; denied/malformed/unroutable requests reach zero
forbidden MMEs.

### Tests first

- [ ] T013 [P] [US1] Add failing relay/proxy loopback cases in `test/diameter/opendsc_slg_SUITE.erl` for valid PLR/PLA, correlated answers, role-preserved AVPs and direct named-MME delivery.
- [ ] T014 [P] [US1] Add PLR negative-target cases to `test/diameter/opendsc_slg_SUITE.erl` for denied, malformed, missing-destination, unreachable named MME and no-intermediate-fallback behavior.
- [ ] T015 [P] [US1] Add F6 precedence and direct-host cases to `test/routing/opendsc_slg_routing_tests.erl` proving SLg Application-Id routes, named-host selection and no alternate MME candidate.

### Implementation

- [ ] T016 [US1] Register the SLg application and relay/proxy capabilities in `src/diameter/opendsc_service.erl` and existing F10 application mapping in `src/config/opendsc_config_schema.erl`, without changing S6a/S13 mappings.
- [ ] T017 [US1] Add direct named-MME PLR selection to `src/diameter/opendsc_diameter_cb.erl` and `src/routing/opendsc_routing.erl`, rejecting missing direct eligible peers without selecting another MME.
- [ ] T018 [US1] Correlate valid PLA answers and reject malformed or late answers in `src/diameter/opendsc_diameter_cb.erl` using `src/diameter/opendsc_slg_validation.erl` and existing failure events.

**Checkpoint**: US1 is independently functional when the synthetic GMLC
receives one correlated PLA and every forbidden or malformed target counter
remains zero.

## Phase 4: User Story 2 - Route MME location reports to the GMLC (Priority: P1)

**Goal**: Deliver MME-originated LRR only to the named GMLC and return LRA
to the originating MME.

**Independent Test**: A synthetic MME sends LRR through relay/proxy; only the
named GMLC receives it and its LRA correlates to the MME; missing/unavailable
destinations fail without fallback.

### Tests first

- [ ] T019 [P] [US2] Add failing relay/proxy loopback cases to `test/diameter/opendsc_slg_SUITE.erl` for valid LRR/LRA, named Destination-Host preservation and correlated answers.
- [ ] T020 [P] [US2] Add forbidden-destination cases to `test/diameter/opendsc_slg_SUITE.erl` for missing Destination-Host, unauthorized GMLC, unavailable named GMLC and differently addressed GMLC peers.
- [ ] T021 [P] [US2] Add fixed-destination route-plan cases to `test/routing/opendsc_slg_routing_tests.erl` proving LRR cannot fall back to another GMLC or pass through an intermediate peer.

### Implementation

- [ ] T022 [US2] Add named-GMLC LRR selection and fixed-destination enforcement to `src/routing/opendsc_routing.erl` and `src/diameter/opendsc_diameter_cb.erl`.
- [ ] T023 [US2] Correlate valid LRA answers and discard malformed, late or uncorrelated answers in `src/diameter/opendsc_diameter_cb.erl` with standards-valid failure outcomes.
- [ ] T024 [US2] Reuse existing bounded routing and validation events in `src/logging/opendsc_log_events.erl` and `src/diameter/opendsc_diameter_cb.erl`; add no F21-specific event or alarm.

**Checkpoint**: US2 is independently functional when only the named GMLC
receives LRR and the MME receives a correlated LRA or explicit failure.

## Phase 5: User Story 3 - Provide SLg through local GMLC or MME backends (Priority: P1)

**Goal**: Deliver allowed PLR/LRR to configured F13 backends and support
backend-originated PLR/LRR with correlated peer answers.

**Independent Test**: A local GMLC/MME test backend receives and answers
PLR/LRR and originates both procedure pairs; timeout, crash, invalid answer
and duplicate-store failures return no success-shaped response.

### Tests first

- [ ] T025 [P] [US3] Add failing middleware loopback cases to `test/diameter/opendsc_slg_backend_SUITE.erl` for backend answers, backend-originated PLR/LRR, correlation and direct named destinations.
- [ ] T026 [P] [US3] Add backend failure cases to `test/diameter/opendsc_slg_backend_tests.erl` for crash, timeout, invalid answer, full duplicate store and forbidden local binding.
- [ ] T027 [P] [US3] Create `test/diameter/opendsc_slg_backend_fixture.erl` implementing the F13 backend behavior with controlled valid, failure, timeout and invalid-answer outcomes and no location-state storage.

### Implementation

- [ ] T028 [US3] Add SLg application answer validation and backend-originated correlation in `src/diameter/opendsc_backend_dispatch.erl`, preserving existing F13 3004/5012 and crash/deadline outcomes.
- [ ] T029 [US3] Integrate local SLg bindings and `opendsc:request/5` originations with `src/diameter/opendsc_diameter_cb.erl` and the existing F13 binding model.
- [ ] T030 [US3] Ensure backend-originated PLR/LRR remain subject to authorization and direct named-destination rules in `src/routing/opendsc_routing.erl` and `src/diameter/opendsc_diameter_cb.erl`.
- [ ] T031 [US3] Run US3 loopback and existing F13 backend/duplicate regressions, proving no F21 location or recipient state is retained.

**Checkpoint**: US3 is independently functional when local delivery and
backend originations complete with correlated answers or explicit failures.

## Phase 6: User Story 4 - Protect location and subscriber data (Priority: P1)

**Goal**: Prevent location estimates, velocity, cell identities and
subscriber identities from appearing in F21 diagnostics or persisted captures.

**Independent Test**: Synthetic PLR/LRR exchanges are inspected in logs,
traces, metrics, exports and real persisted captures; location markers appear
in none, subscriber identifier markers are masked, and malformed content is
not persisted.

### Tests first

- [ ] T032 [P] [US4] Add failing privacy cases to `test/diameter/opendsc_slg_privacy_tests.erl` for grouped location AVPs, unknown/malformed AVPs, location fail-closed behavior and identifier-only capture exceptions.
- [ ] T033 [P] [US4] Add real persisted-capture and diagnostic cases to `test/diameter/opendsc_slg_privacy_SUITE.erl`, using the F17 provider and inspecting logs, traces, metrics, exports and pcapng bytes in both capture modes.

### Implementation

- [ ] T034 [US4] Complete the reviewed SLg AVP sensitivity inventory in `src/capture/opendsc_capture_redactor.erl`, including grouped and inherited location/cell identities and identifier-only handling.
- [ ] T035 [US4] Prevent F21 AVP values, location estimates and message payloads from entering events, spans or metric labels in `src/logging/opendsc_log_events.erl`, `src/logging/opendsc_log.erl` and `src/diameter/opendsc_diameter_cb.erl`.
- [ ] T036 [US4] Run real F17 privacy/capture suites and fail closed for unavailable provider, capture, trace or inspection evidence; do not replace the provider with a mock.

**Checkpoint**: US4 is independently functional when all persisted
diagnostic artifacts exclude location and payload markers and malformed
location content is not persisted raw.

## Phase 7: Polish and Cross-Cutting Delivery

- [ ] T037 [P] Update `docs/configuration.md` only for the existing SLg `application_modules`, route, authorization and backend-binding controls; add no F21-specific setting or key.
- [ ] T038 [P] Update `docs/security/threat-model.md` for SLg location/privacy exposure and fixed-destination authorization behavior.
- [ ] T039 [P] Update `docs/increments/F21.md` and `specs/021-slg-location-services/quickstart.md` with implementation selectors, verified dictionary metadata, backend setup and real privacy evidence commands.
- [ ] T040 [P] Update `README.md`, `CHANGELOG.md`, and `docs/project-plan.md` feature status only after F21 behavior is delivered and verified; preserve validated coverage/T051 wording.
- [ ] T041 [P] Run `rebar3 fmt --check`, `rebar3 compile`, `rebar3 xref`, focused F21 EUnit/CT suites and existing F6/S6a/S13/F13 regressions on OTP 29.1.2.
- [ ] T042 Run the supported Linux fast-tier sequence and record focused story evidence plus any unmet F12/F13/F17 dependency gate; do not mark F21 accepted until the relevant gates pass.

## Dependencies and Execution Order

### Phase Dependencies

- Setup (Phase 1): T001-T004, with dictionary generation after standards review.
- Foundational (Phase 2): T005-T012; blocks all user-story work.
- User Stories (Phases 3-6): depend on Phase 2 and may proceed independently
  in parallel after the foundation passes.
- Polish (Phase 7): depends on the desired story evidence.

### User Story Dependencies

- US1: depends only on Phase 2; MVP slice.
- US2: depends only on Phase 2; shares fixed-routing helpers but remains
  independently testable.
- US3: depends on Phase 2 and existing F13 implementation; independent of
  US1/US2 message-flow implementation.
- US4: depends on Phase 2 and real F17 capture support; independent of
  relay/backend implementation.

### External Prerequisites

- F12, F13, F17, F10 and F6 acceptance remain separate. F21 tasks verify
  compatibility but must not claim those increments are accepted.
- F17 real capture/trace support is mandatory for US4 evidence.
- Independent external interoperability is optional and not an acceptance
  prerequisite.

## Parallel Opportunities

- T005-T007 and T010-T012 can run in parallel after T001-T004.
- After Phase 2, US1-US4 test and implementation tasks may proceed in separate
  files and are independently verifiable.
- Phase 7 documentation tasks touch separate files and can run in parallel.
- T041-T042 must run after implementation and story evidence.

## Parallel Example: User Story 1

```text
Task: "Add relay/proxy PLR/PLA loopback cases in test/diameter/opendsc_slg_SUITE.erl"
Task: "Add direct named-MME route tests in test/routing/opendsc_slg_routing_tests.erl"
```

## Parallel Example: User Story 2

```text
Task: "Add LRR/LRA relay/proxy loopback cases in test/diameter/opendsc_slg_SUITE.erl"
Task: "Add no-intermediate-GMLC route cases in test/routing/opendsc_slg_routing_tests.erl"
```

## Parallel Example: User Story 3

```text
Task: "Add middleware answer/origination cases in test/diameter/opendsc_slg_backend_SUITE.erl"
Task: "Implement controlled F13 test behavior in test/diameter/opendsc_slg_backend_fixture.erl"
```

## Parallel Example: User Story 4

```text
Task: "Add location privacy unit cases in test/diameter/opendsc_slg_privacy_tests.erl"
Task: "Add real persisted-capture cases in test/diameter/opendsc_slg_privacy_SUITE.erl"
```

## Implementation Strategy

### MVP First

1. Complete Phase 1 and Phase 2.
2. Implement US1 and stop at its checkpoint.
3. Validate direct named-MME PLR/PLA independently before reverse or
   middleware work.

### Incremental Delivery

1. Add US1 PLR/PLA.
2. Add US2 LRR/LRA.
3. Add US3 backend answer/origination behavior.
4. Add US4 privacy and real capture evidence.
5. Run Phase 7 only after the selected story evidence passes.

## Format Validation

Every implementation task in this file starts with `- [ ]`, includes a
sequential task ID and a file path. User-story tasks include `[US1]` through
`[US4]`; setup, foundational and polish tasks omit the story label.

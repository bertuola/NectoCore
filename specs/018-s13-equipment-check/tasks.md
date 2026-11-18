# Tasks: S13/S13' Equipment Identity Check

**Input**: [spec.md](spec.md), [plan.md](plan.md), [research.md](research.md),
[data-model.md](data-model.md), [protocol contract](contracts/protocol-and-operations.md)
and [quickstart.md](quickstart.md).

**Format**: `[P]` identifies tasks that can run concurrently after their
prerequisites and touch different files; `[USn]` identifies a user story.
Tests are required by the specification and constitution: write each test
before its corresponding implementation and demonstrate the relevant failure.
Use only synthetic identifiers. Do not mark F18 accepted, enable it for real
traffic, or deploy the MVP until all privacy and dependency gates pass.

## Phase 1: Setup

- [ ] T001 Check Linux and the pinned OTP 29.1.2/rebar3 3.28.0 toolchain, plus F6/F10/F12/F13/F17 readiness; record exact blockers and evidence in `specs/018-s13-equipment-check/research.md` without treating in-progress dependencies as accepted.
- [ ] T002 Review TS 29.272 V19.6.0 clauses 6.2.1, 7.1.4, 7.2.2, 7.2.19-7.2.20 and 7.3/7.4 against `specs/018-s13-equipment-check/contracts/protocol-and-operations.md`; document digit, conditional result and command-versus-capability Vendor-Specific-Application-Id rules with clause references, and stop for resolution if they conflict with the spec.
- [ ] T003 Produce and review `specs/018-s13-equipment-check/s13-avp-traceability.csv` covering both command grammars and every reachable grouped/inherited AVP, source clause, code, vendor, type, flags, cardinality, enumerations and conditional rules, including S13-specific overrides; do not enable F18 on a name-only or compilation-only review.

## Phase 2: Foundational Prerequisites

**Purpose**: Shared dictionary, S13 validation and synthetic peers used by all
stories. T001-T003 are prerequisites; no story implementation begins until
T004-T011 are complete. F17 capture availability remains a separate US3 gate.

- [ ] T004 Write failing dictionary and decoded-wire tests in `test/diameter/opendsc_s13_dictionary_tests.erl` for Application-Id 16777252, Vendor-Id 10415, Command-Code 324, ECR/ECA flags, inherited grouped AVPs, reviewed flags/cardinalities and Equipment-Status values 0, 1 and 2; retain S6a 16777251 regression checks.
- [ ] T005 Implement the separately named 16777252 S13 source in `dia/ts29272_s13_r19.dia`, inheriting the reviewed shared F12 definitions and applying the T003 S13-specific overrides without changing S6a wire behavior.
- [ ] T006 Extend `scripts/gen_s6a_s13_r19.escript` and `rebar.config` to generate and compile S13 after its inherited dictionaries with `indirect_inherits`, register its generated source and justify generated-module coverage/xref/dialyzer exclusions where needed; keep existing S6a generation deterministic.
- [ ] T007 Write failing S13 request/answer validation and malformed-input property tests in `test/diameter/opendsc_s13_validation_tests.erl` and `test/diameter/opendsc_s13_validation_prop_tests.erl` for reviewed CCF/conditions, missing IMEI, malformed grouped AVPs, unsupported mandatory AVPs, `Auth-Session-State`, conditional status and the T002 Vendor-Specific-Application-Id rule.
- [ ] T008 Implement documented S13-specific request and answer validation in `src/diameter/opendsc_s13_validation.erl`, applying T003's reviewed rules including S13's required IMEI, optional Software-Version, `PERMITTEDLISTED (0)`, `PROHIBITEDLISTED (1)` and `TRACKINGLISTED (2)` and no fabricated status.
- [ ] T009 Extend the common application validation selection in `src/diameter/opendsc_diameter_cb.erl` to invoke S13 validation before either F6 routing or F13 backend delivery, preserving existing admission, screening, safe failure events and S6a behavior.
- [ ] T010 Create synthetic OTP MME, SGSN and EIR loopback peer helpers in `test/diameter/opendsc_s13_peer.erl`, with unique synthetic terminal markers and per-target request counters; restore all modified configuration and stop all peers after tests.
- [ ] T011 Run the dictionary and validator tests plus existing S6a dictionary/validation regressions identified in `specs/018-s13-equipment-check/quickstart.md`; fix any regressions before proceeding and record failures explicitly.

## Phase 3: User Story 1 - Check equipment through an EIR (P1, MVP)

**Goal**: Route authorized S13/S13' ECRs through relay and proxy roles and
return correlated answers under existing F6 and OTP ownership.

**Independent test**: For each MME/SGSN and relay/proxy combination, a
synthetic EIR alone receives the valid ECR and its ECA returns to the correct
origin; denied, invalid and unroutable requests reach no EIR.

### Tests first

- [ ] T012 [P] [US1] Write failing loopback cases in `test/diameter/opendsc_s13_SUITE.erl` for MME and SGSN across relay and proxy, correlated answers, valid field preservation, implicit session termination and no application affinity.
- [ ] T013 [P] [US1] Write failing focused route and answer cases in `test/diameter/opendsc_s13_routing_tests.erl` for F6 precedence, candidate eligibility/failover, denied or malformed requests reaching no forbidden EIR, and malformed, late or uncorrelated ECAs.

### Implementation

- [ ] T014 [US1] Register the S13 application and its service capabilities in `src/diameter/opendsc_service.erl` and `src/config/opendsc_config_schema.erl`, keeping application 16777251 and capability-exchange behavior unchanged.
- [ ] T015 [US1] Extend `src/diameter/opendsc_diameter_cb.erl` to route valid S13 exchanges through existing F6 selection and role behavior, preserving OTP transaction correlation, eligible-peer failover and permitted relay/proxy AVP changes.
- [ ] T016 [US1] Extend correlated answer handling in `src/diameter/opendsc_diameter_cb.erl` so a malformed correlated ECA is discarded and resolved by a standards-valid error when possible without retry; discard late or uncorrelated malformed ECAs without answering an answer.
- [ ] T017 [US1] Reuse existing bounded routing and validation events in `src/logging/opendsc_log_events.erl` and `src/diameter/opendsc_diameter_cb.erl`, asserting diagnostics contain no AVP values or payload and introduce no F18-specific alarm.
- [ ] T018 [US1] Run the US1 loopback and route tests plus existing F6/S6a regressions using `specs/018-s13-equipment-check/quickstart.md`; verify all forbidden-target counters remain zero.

## Phase 4: User Story 2 - Serve a check with an EIR backend (P1)

**Goal**: Deliver an authorized ECR to an in-node EIR backend and return its
validated decision or explicit error using F13 controls.

**Independent test**: A local EIR backend returns each of the three statuses
and unknown-equipment error; crash, timeout and invalid answer never invent
an equipment decision.

### Tests first

- [ ] T019 [P] [US2] Write failing backend-dispatch tests in `test/diameter/opendsc_s13_backend_tests.erl` for correlated ECA answers, the three statuses, 3GPP vendor 10415 error 5422, missing/out-of-range status, result-only success, crash and deadline.
- [ ] T020 [P] [US2] Write failing loopback middleware cases in `test/diameter/opendsc_s13_backend_SUITE.erl` for authorization before invocation, duplicate join/replay and single completion, 5012 failures, 3004 timeout, existing safe events and backend alarm raise/clear thresholds.

### Implementation

- [ ] T021 [US2] Create the separate synthetic in-node EIR backend OTP application in `test_apps/opendsc_test_eir/src/opendsc_test_eir.erl` and `test_apps/opendsc_test_eir/src/opendsc_test_eir.app.src`, implementing `opendsc_backend` with deterministic test decisions, explicit unknown-equipment error and injected failure/deadline modes.
- [ ] T022 [US2] Register the synthetic backend build and test-only code path in `scripts/build_test_eir.sh` and `rebar.config`, following the existing HSS fixture without adding the test backend to the production release.
- [ ] T023 [US2] Extend `src/diameter/opendsc_backend_dispatch.erl` to validate S13 answer correlation and conditional result/status semantics, emit valid implicit-session answers, map crashes or invalid answers to 5012 and deadlines to 3004, and never turn result-only success into a fabricated Equipment-Status.
- [ ] T024 [US2] Integrate the S13 binding with F13 local delivery and existing duplicate/health handling in `src/diameter/opendsc_diameter_cb.erl`; keep backend identity, monitored deadlines and one-completion ownership unchanged.
- [ ] T025 [US2] Run the new backend tests and existing F13 backend/duplicate regression suites listed by `specs/018-s13-equipment-check/quickstart.md`, verifying no backend receives rejected requests and no F18-specific alarm is added.

## Phase 5: User Story 3 - Protect equipment and subscriber data (P1)

**Goal**: Protect sensitive ECR identifiers in logs, traces, metrics and
persisted captures, including general unmasked-capture mode.

**Independent test**: Capture real synthetic ECR traffic in both modes and
inspect artifacts and traces for unique IMEI, software-version, MEID and
subscriber markers; none may appear unmasked, even on malformed inputs.

**Dependency**: F17's actual capture and trace provider must exist. Do not
replace its production capture path with a mock or silently skip this gate.

### Tests first

- [ ] T026 [P] [US3] Write failing recursive classification/redaction tests in `test/diameter/opendsc_s13_privacy_tests.erl` for Terminal-Information, IMEI, Software-Version, MEID, User-Name, nested/unknown/malformed AVPs and fail-closed redaction or re-encoding errors.
- [ ] T027 [P] [US3] Write failing persisted-capture and tracing cases in `test/diameter/opendsc_s13_privacy_SUITE.erl` that inspect actual F17 pcapng, logs, traces and metric labels in masked and authorized generally-unmasked modes, assert unique markers are absent and verify the live request remains unchanged.

### Implementation

- [ ] T028 [US3] Extend the F17 sensitivity classification at the production owner identified by `specs/017-metrics-pcap-tracing/contracts/capture.md` to declare Terminal-Information, IMEI and Software-Version subscriber identifiers and conservatively protect MEID and subscriber identities.
- [ ] T029 [US3] Extend the actual F17 capture/redaction implementation identified by `specs/017-metrics-pcap-tracing/contracts/capture.md` with an ECR-specific mandatory-redaction rule in both modes, recursive group handling and explicit fail-closed behavior before persistence.
- [ ] T030 [US3] Integrate S13-safe logs, trace attributes and bounded metrics using `src/logging/opendsc_log_events.erl` and the F17 tracing owner specified in `specs/017-metrics-pcap-tracing/contracts/tracing.md`; never emit identifiers, AVP values or raw payloads.
- [ ] T031 [US3] Run `test/diameter/opendsc_s13_privacy_tests.erl` and `test/diameter/opendsc_s13_privacy_SUITE.erl` against the real F17 provider; treat unavailable provider, capture, collector or inspection tools as blockers rather than passes.

## Phase 6: User Story 4 - Configure the in-home route safely (P2)

**Goal**: Configure S13 role, routes, peer authorization and backend bindings
through F10 without partial publication or unintended access.

**Independent test**: Commit valid distinct-realm routes and bindings, then
submit invalid, stale and incomplete changes and observe unchanged effective
configuration and correctly routed in-flight traffic.

### Tests first

- [ ] T032 [P] [US4] Write failing schema/atomicity tests in `test/config/opendsc_s13_config_tests.erl` for a unique S13 alias, existing backend binding, denied application/command/realm, invalid or stale changes, and unchanged snapshots after rejection.
- [ ] T033 [P] [US4] Write failing loopback cases in `test/diameter/opendsc_s13_config_SUITE.erl` for different realm destinations, role selection, forbidden-target counters, a request spanning a configuration commit, and cold-change rejection.

### Implementation

- [ ] T034 [US4] Extend existing F10 validation and application mapping in `src/config/opendsc_config_schema.erl` and `src/diameter/opendsc_service.erl` only as needed for the S13 dictionary, unique alias and eligible backend bindings; reject invalid changes atomically and retain existing change classes.
- [ ] T035 [US4] Preserve one committed routing/policy snapshot for each S13 exchange in `src/diameter/opendsc_diameter_cb.erl` and the existing F10 authority `src/opendsc_config.erl`; do not introduce a separate configuration source.
- [ ] T036 [US4] Run `test/config/opendsc_s13_config_tests.erl` and `test/diameter/opendsc_s13_config_SUITE.erl` plus existing F10/F6 regressions; verify previous configuration is preserved on every rejected candidate.

## Phase 7: Polish and Cross-Cutting Acceptance

- [ ] T037 [P] Update `docs/configuration.md`, `docs/backends.md` and `docs/operations/routing.md` with the delivered S13 application mapping, peer/route/role policy, backend contract, errors and existing safe events; update documentation inventory for shifted examples.
- [ ] T038 [P] Update `docs/security/threat-model.md` and `docs/operations/monitoring.md` with the ECR sensitivity classes, mandatory masking in both capture modes, fail-closed behavior, existing backend alarm and operator verification.
- [ ] T039 Update `docs/development/architecture.md` and add `docs/adr/0017-f18-s13-dictionary-privacy.md` documenting separate application dictionaries, inheritance and ownership; register the ADR in `rebar.config` and `test/fixtures/documentation-inventory.config` after T037.
- [ ] T040 Update `docs/increments/F18.md`, `docs/project-plan.md`, `README.md` and `CHANGELOG.md` to describe only delivered behavior and truthful dependency/acceptance status; preserve the F1 T051 waiver and validated README coverage/status wording.
- [ ] T041 Regenerate and check `docs/operations/log-events.md` and `docs/operations/alarms.md` through `scripts/gen_catalogues.escript` if their definitions changed; update `management/openapi.json` and `docs/api/management.openapi.json` only if an actual REST contract changes.
- [ ] T042 Execute every synthetic scenario and operator exercise in `specs/018-s13-equipment-check/quickstart.md`, including MME/SGSN x relay/proxy, backend, both capture modes, unknown/malformed traffic, denied targets and concurrent configuration; record actual evidence and unresolved blockers.
- [ ] T043 Run the complete ordered acceptance sequence in `docs/development/testing.md` on pinned Linux, including formatter, compile, xref, Dialyzer, EUnit and CT in the same `REBAR_BASE_DIR`, combined handwritten-core coverage at least 80%, strict docs, catalogue/readme checks and dependency audit; report unavailable tools or failing dependencies explicitly.

## Dependencies and Execution Order

- **Setup -> Foundation -> Stories**: T001-T003 precede T004-T011.
  T004 precedes T005-T006; T007 precedes T008-T009. T010 is needed before
  loopback suites; T011 confirms the foundation.
- **US1**: T012/T013 precede T014-T017; T018 verifies the independent flow.
- **US2**: T019/T020 precede T021-T024; T022 follows T021 and T025 follows
  T021-T024. The shared S13 registration T014 and existing F13 are required,
  but US1's route tests are not; coordinate callback edits with T015-T016.
- **US3**: T026/T027 precede T028-T030; T029 and T031 require the actual F17
  provider. T031 validates the complete persisted-capture path. Test fixture
  traffic uses T010 and T014, not completion of US1 or US2.
- **US4**: T032/T033 precede T034-T035. T034 builds on shared S13
  registration T014; coordinate the common callback with T015/T024.
  T036 verifies.
- **Polish**: T037-T038 may be drafted concurrently against stable story
  interfaces; T039 follows T037 because both touch the inventory.
  T040-T043 follow the implemented stories. F12/F13/F17 dependency readiness,
  T003 traceability and T031 actual privacy evidence block F18 acceptance.

## Parallel Examples

- **US1**: After T011, T012 and T013 can be written concurrently in their
  separate test files; serialize T015-T016 on the callback.
- **US2**: After T011, T019 and T020 can be written concurrently; T021 must
  precede T022, and T024 must be coordinated with US1's callback edits.
- **US3**: After T011, T026 and T027 can be written concurrently; F17
  availability gates production integration and actual capture tests.
- **US4**: After T011, T032 and T033 can be written concurrently; serialize
  T034 against T014 and T035 against other callback edits.

## Implementation Strategy

Start with setup and shared standards/dictionary/validation work, then US1
as an isolated synthetic-loopback MVP. US2, US3 and US4 are separately
testable after the foundation, subject to the dependencies above. The US1
MVP is **not** a deployable or accepted F18 release: complete mandatory
privacy protection, middleware, configuration, dependency acceptance and the
full cross-cutting checks before enabling real traffic.

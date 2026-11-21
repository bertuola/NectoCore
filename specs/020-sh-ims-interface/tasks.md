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

- [ ] T011 [P] [US1] Add `test/diameter/opendsc_sh_requests_SUITE.erl` cases for UDR/UDA, PUR/PUA, and SNR/SNA through relay and proxy, asserting corresponding answers, optional-AVP preservation, and zero delivery to unauthorized HSS peers.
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

- [ ] T014 [P] [US2] Add `test/diameter/opendsc_sh_notifications_SUITE.erl` cases for PNR/PNA through relay and proxy, including an authorized intermediate, a differently addressed server, an unauthorized server, and an unavailable destination.
- [X] T015 [P] [US2] Add focused route-plan cases to `test/routing/opendsc_routing_tests.erl` proving a PNR with Destination-Host cannot fall back to another application server and a missing or unroutable destination is rejected. Evidence: the routing suite passes the named/missing/duplicate PNR Destination-Host assertions.
- [X] T016 [US2] Enforce PNR's mandatory Destination-Host and no-alternate-application-server rule in `src/routing/opendsc_routing.erl` and its request path in `src/diameter/opendsc_diameter_cb.erl`; preserve the original destination across an authorized intermediate and return the protocol-defined failure when no path exists. Evidence: routing unit tests and both callback attempt paths enforce named-destination filtering; live SCTP and intermediate authorization acceptance remain open.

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

- [ ] T017 [P] [US3] Add `test/diameter/opendsc_sh_middleware_SUITE.erl` cases for backend answers to UDR, PUR, and SNR and backend-originated PNR/PNA correlation, including timeout, failure, and malformed-answer cases.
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
- [ ] T022 [P] Add `test/diameter/opendsc_sh_privacy_SUITE.erl` using the real F17 provider to inspect logs, traces, metrics, exports, and persisted capture bytes for synthetic User-Data, Public-Identity, MSISDN, External-Identifier, and authentication markers; prove User-Data is redacted in every mode, identifiers are masked by default, the audited exception is identifier-only, and authentication material is never clear.
- [X] T023 [P] Record the Sh dictionary inheritance, role, PNR destination, backend-state, and privacy boundaries in `docs/adr/0021-f20-sh-interface.md`.
- [X] T024 [P] Document the existing `application_modules` Sh mapping in `docs/configuration.md` and update `docs/security/threat-model.md` for Sh profile and identifier handling; do not introduce a Sh-specific configuration key or event.
- [X] T025 [P] Update `specs/020-sh-ims-interface/quickstart.md` with the implemented dictionary, EUnit and Common Test selectors, middleware backend setup, and privacy-evidence commands.
- [X] T026 After focused story evidence is available, update the delivered scope in `docs/increments/F20.md`, `docs/project-plan.md`, `README.md`, and `CHANGELOG.md`; keep F20 in progress until every external acceptance gate is met, and preserve the README's validated coverage and T051 waiver wording.
- [ ] T027 Run the ordered acceptance sequence in `docs/development/testing.md` on OTP 29.1.2, keeping EUnit and Common Test in the same `REBAR_BASE_DIR`; record focused Sh tests, full acceptance results, and any unmet external prerequisite in the PR evidence.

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
- F17 is **specified and planned, not implemented** in the current checkout.
  T021 cannot provide real persisted-capture evidence until the F17 provider
  is implemented and accepted. F17 implementation is outside F20 scope, and
  F20 must not claim full acceptance before this gate is met.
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

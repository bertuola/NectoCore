---
description: "Task list for S6a/S6d proxy, screening and validation"
---

# Tasks: S6a/S6d Proxy, Screening and Validation

**Input**: Design documents in `specs/012-s6a-proxy-screening/`

**Prerequisites**: `plan.md`, `spec.md`, `research.md`, `data-model.md`,
`contracts/`, and `quickstart.md`

**Tests**: Required by the feature specification and project constitution;
write tests before the behavior they cover.

**Organization**: Tasks are grouped by the four user stories in `spec.md`.

## Phase 1: Setup

**Purpose**: Resolve implementation gates that could invalidate the protocol
or forwarding design.

- [X] T001 Verify the complete Release 19 S6a/S6d command and AVP inventory, inherited dictionary sources, and the Area-Scope code discrepancy in `specs/012-s6a-proxy-screening/research.md`.
- [X] T002 [P] Complete the pinned-OTP proxy/resend spike for F6 retry behavior, peer filtering, and F11 drain completion in `test/diameter/opendsc_otp_proxy_spike_SUITE.erl`.
- [X] T003 Resolve standards-valid local Result-Code, E-bit, Failed-AVP, and malformed-correlated-answer handling in `specs/012-s6a-proxy-screening/research.md`.

---

## Phase 2: Foundational

**Purpose**: Establish test-first configuration, dictionary, and generation
prerequisites that block all user stories.

- [X] T004 [P] Add schema-3 partner, role, range, action, and deny-by-default validation tests in `test/config/opendsc_config_schema_tests.erl`.
- [X] T005 [P] Add schema-1/2 migration, history, LKG, rollback, and retained-digest tests in `test/config/opendsc_config_SUITE.erl`.
- [X] T006 [P] Add coherent-generation and peer-revision snapshot tests in `test/config/opendsc_config_snapshot_tests.erl`.
- [X] T007 [P] Add command-inventory and generated-dictionary consistency tests in `test/diameter/opendsc_s6a_dictionary_tests.erl`.
- [X] T008 Complete the review of the Release 19 production dictionary in `dia/ts29272_s6a_s13_r19.dia` and deterministic generator in `scripts/gen_s6a_s13_r19.escript`.
- [X] T009 Register and compile the generated production dictionary, with justified coverage exclusions, in `rebar.config`.
- [X] T010 Extend `src/config/opendsc_config_schema.erl` to validate schema-3 partner ownership, exact normalized realms, unsigned widths, unique role mappings, supported proxy applications, deny-empty permissions, and rejection actions.
- [X] T011 Extend `src/config/opendsc_config_store.erl` to canonically encode schema 3 and migrate schema 1/2 without rewriting retained historical bytes or digests.
- [X] T012 Extend `src/opendsc_config.erl` to compile and atomically publish role mappings, partner policies, routes, and peer revisions as one immutable generation.
- [X] T013 Extend `src/lifecycle/opendsc_backup.erl` and `test/lifecycle/opendsc_backup_SUITE.erl` for schema-3 backup/restore validation and migration.

**Checkpoint**: The reviewed dictionary and coherent schema-3 configuration
generation are available before request-path stories begin.

---

## Phase 3: User Story 1 - Permit Authorized Proxy Traffic (Priority: P1)

**Goal**: Route authorized S6a/S6d requests using the separately selected
proxy or relay role while preserving protocol-required wire information.

**Independent Test**: Exchange an authorized ULR with a loopback peer in
proxy and relay modes; verify direct-host/default-route precedence, ordered
Proxy-Info, identifiers, answer delivery, and the complete permitted message
changes.

- [X] T014 [US1] Add authorized ULR proxy/relay and whole-message wire-audit cases in `test/routing/opendsc_routing_SUITE.erl`, reusing the existing Diameter loopback harness.
- [X] T015 [US1] Integrate the reviewed production application dictionary and the proven public OTP callback path with service registration and F6 routing in `src/diameter/opendsc_service.erl` and `src/diameter/opendsc_diameter_cb.erl`.
- [X] T016 [US1] Preserve ordered Proxy-Info, Route-Record, End-to-End identifiers, permitted unknown AVPs, T-bit retransmission behavior, and F11 exactly-once completion in `src/diameter/opendsc_diameter_cb.erl` and the existing OTP-spike/routing loopback suites.

**Checkpoint**: Authorized proxy and relay exchanges pass independently
without changing F6 destination precedence.

---

## Phase 4: User Story 2 - Deny Unauthorized and Spoofed Requests (Priority: P1)

**Goal**: Deny unauthorized ingress and egress requests, including spoofed
origin realms and unauthorized alternate peers.

**Independent Test**: Exercise answer and discard actions, missing policy,
and mismatched realm/application/command permissions; verify a forbidden
loopback peer receives no request on initial selection or failover.

- [X] T017 [US2] Add loopback tests for spoofed realms, non-S6a relay screening, configured actions, and unauthorized initial/alternate peers in `test/routing/opendsc_routing_SUITE.erl`, reusing the existing Diameter loopback harness.
- [X] T018 [US2] Apply ingress partner policy to the admitted connection owner and captured request generation in `src/diameter/opendsc_diameter_cb.erl`.
- [X] T019 [US2] Filter each selected and retry peer by outbound destination realm, application, command, live admission, and captured peer revision in `src/diameter/opendsc_diameter_cb.erl` and `src/routing/opendsc_routing.erl`.
- [X] T020 [US2] Form configured rejection answers or 5003 when valid, honor discard, and emit allowlisted screening/spoofing events in `src/diameter/opendsc_diameter_cb.erl`, `src/logging/opendsc_log_events.erl`, and `src/logging/opendsc_log.erl`.

**Checkpoint**: Unauthorized traffic is denied before routing or every
forwarding attempt, with no request reaching a forbidden peer.

---

## Phase 5: User Story 3 - Reject Malformed S6a/S6d Messages (Priority: P1)

**Goal**: Validate every supported S6a/S6d request and answer in both roles,
return protocol-required errors where possible, and never forward malformed
messages.

**Independent Test**: Run valid per-command cases and malformed request,
answer, and generated-input cases; verify error handling, zero forbidden
forwards, no malformed-answer retries, and node liveness.

- [X] T021 [P] [US3] Add valid/invalid request and answer cases for every supported command in `test/diameter/opendsc_s6a_validation_tests.erl`.
- [X] T022 [P] [US3] Add generated malformed header, grouped-AVP, and byte-stream properties in `test/governance/opendsc_fuzz_SUITE.erl`.
- [X] T023 [P] [US3] Add correlated/uncorrelated malformed-answer, no-retry, late-answer, and F11 drain-race cases in `test/routing/opendsc_routing_SUITE.erl`.
- [X] T024 [US3] Implement dictionary-aware request/answer validation, OTP decode-error translation, and OTP 29 integer-range checks in `src/diameter/opendsc_s6a_validation.erl`.
- [X] T025 [US3] Integrate decode, validation, admission, screening, routing, and act stages with protocol-error precedence in `src/diameter/opendsc_diameter_cb.erl`.
- [X] T026 [US3] Construct valid request error answers with required identifiers, Session-Id, ordered Proxy-Info, and Failed-AVP in `src/diameter/opendsc_diameter_cb.erl`.
- [X] T027 [US3] Discard malformed correlated answers without retry or answering the answer, and terminate the original request with the researched local error when possible in `src/diameter/opendsc_diameter_cb.erl`.
- [X] T028 [US3] Emit bounded validation events and verify sensitive markers do not appear in events or crash diagnostics in `src/logging/opendsc_log_events.erl`, `src/logging/opendsc_log.erl`, and `test/routing/opendsc_routing_SUITE.erl`.

**Checkpoint**: Malformed requests and answers are contained in both roles;
uncorrelated answers cannot affect another request or its timeout.

---

## Phase 6: User Story 4 - Change Policy Safely at Runtime (Priority: P2)

**Goal**: Publish and roll back coherent policy generations and permit only
provably safe optional-AVP removals in proxy mode.

**Independent Test**: Apply, reject, and roll back policies while requests
are active; verify single-generation behavior, safe removal, unsafe-rule
rejection, and no forward/retry after invalid post-removal output.

- [X] T029 [P] [US4] Add safe, required, protected, unknown, and jointly unsafe AVP-removal proof cases in `test/config/opendsc_config_schema_tests.erl`.
- [X] T030 [P] [US4] Add removal audit, post-removal failure, and concurrent snapshot-change cases in `test/routing/opendsc_routing_SUITE.erl`.
- [X] T031 [US4] Compile the root-DRMP command-scoped proof profile, rejecting unknown paths, duplicate scopes, and unsupported semantics, in `src/config/opendsc_config_schema.erl`.
- [X] T032 [US4] Apply only proven root-DRMP removals in proxy mode, revalidate the modified request, and fail locally without retry on invalid output in `src/diameter/opendsc_diameter_cb.erl`.
- [X] T033 [US4] Verify valid apply, invalid/stale update rejection, rollback, and request-generation behavior in `test/config/opendsc_config_snapshot_tests.erl` and `test/routing/opendsc_routing_SUITE.erl`.

**Checkpoint**: Policy changes remain atomic, and only proven modifications
can reach an outgoing peer.

---

## Phase 7: Polish and Cross-Cutting Acceptance

**Purpose**: Complete operator documentation, generated catalogues,
interoperability evidence, and ordered acceptance.

- [X] T034 [P] Document schema 3, bootstrap limits, migration, and policy operation in `docs/configuration.md` and `docs/increments/F12.md`.
- [X] T035 [P] Update the architecture decision and threat model, and register new documentation in `rebar.config` and `test/fixtures/documentation-inventory.config`.
- [X] T036 Regenerate the event catalogue, verify alarms are unchanged, and update the README and changelog in `docs/operations/log-events.md`, `docs/operations/alarms.md`, `README.md`, and `CHANGELOG.md`.
- [ ] T038 Run focused F12 tests and the ordered acceptance sequence in `docs/development/testing.md`; record exact versions, commands, coverage, F7/F10 gates, and blocked evidence in `docs/interop/F12-acceptance.md`.

---

## Dependencies and Execution Order

### Phase Dependencies

- **Setup**: T001-T003 resolve standards, OTP forwarding, and local-error gates; T003 follows T001 because both update `research.md`. T002 is independent.
- **Foundational**: T004-T007 are test-first and can be prepared in parallel after the relevant design gates. T008-T013 implement the shared dictionary and F10/F11 configuration prerequisites; user-story work waits for these.
- **User Stories**: All depend on the foundational phase. Implement the P1 stories before considering release; US4 also requires the proxy path from US1.
- **Polish**: T034-T036 and T038 follow implementation; documentation tasks can proceed independently, while final acceptance depends on all stories and generated documentation.

### User Story Dependencies

- **US1 (P1)**: Depends on the shared dictionary and F10 generation; establishes the proxy/relay forwarding path.
- **US2 (P1)**: Depends on the shared configuration generation and forwarding path; ingress policy tests and logic can be developed independently, but callback integration follows US1 to avoid conflicts in `src/diameter/opendsc_diameter_cb.erl`.
- **US3 (P1)**: Depends on the reviewed dictionary and shared forwarding path; validation tests and pure validation logic can be developed independently, with callback integration sequenced after US1/US2.
- **US4 (P2)**: Depends on the configuration generation and US1 proxy path because it applies optional-AVP removals during proxy forwarding.

### Parallel Opportunities

- T002 can run alongside T001; T004-T007 use separate test files and can be authored in parallel after their design prerequisites are settled.
- Within US1, its loopback tests can be prepared separately from role/proxy implementation; the forwarding integration tasks are sequential because they modify the same callback path.
- Within US2, the loopback tests can be prepared independently from policy integration; initial and alternate-peer enforcement share the callback and should be coordinated.
- Within US3, the command matrix, malformed-input properties, and lifecycle race tests are separate test files and can be prepared in parallel; callback integration follows validator implementation.
- Within US4, schema proof tests and loopback removal tests can be prepared in parallel; proof compilation precedes runtime modification.
- T034 and T035 are independent documentation work.

### Parallel Examples by User Story

**User Story 1**: No tasks within this story can safely run concurrently: T014 is test-first, and T015-T016 integrate through the same callback. Run them in order.

**User Story 2**: T017 is test-first; T018-T020 integrate through shared callback and event modules. Run the tests before the sequential integration tasks.

**User Story 3**:

```text
Task T021: Add the per-command validation matrix in test/diameter/opendsc_s6a_validation_tests.erl
Task T022: Add malformed-input properties in test/governance/opendsc_fuzz_SUITE.erl
Task T023: Add malformed-answer and drain-race cases in test/diameter/opendsc_proxy_SUITE.erl
```

**User Story 4**:

```text
Task T029: Add removal-proof cases in test/config/opendsc_config_schema_tests.erl
Task T030: Add removal and snapshot cases in test/routing/opendsc_routing_SUITE.erl
```

## Implementation Strategy

### MVP First

1. Complete standards and OTP gates, then the shared dictionary and schema-3 foundation.
2. Complete US1 for an authorized ULR with the production path and verify it independently.
3. Add US2 ingress/egress authorization and US3 request/answer validation before any release; these P1 protections are mandatory, not optional follow-on scope.
4. Add US4 safe runtime policy changes and optional-AVP removal after the proxy path is established.
5. Complete documentation, F7 interoperability, and ordered acceptance.

### Incremental Delivery

Deliver each story behind the completed shared foundation and validate it against its independent test criteria. Stories share the request callback, so develop separate tests and pure logic in parallel where possible, then integrate callback changes in the dependency order above.

## Phase 8: Convergence

- [ ] T039 Complete recursive grouped-AVP, conditional-requirement, and verified enumerated-domain validation with focused command and invalid-value tests in `src/diameter/opendsc_s6a_validation.erl` and `test/diameter/opendsc_s6a_validation_tests.erl` per FR-005 and SC-003 (partial).
- [X] T040 Exercise generated malformed S6a/S6d wire inputs through the live Diameter listener and assert node survival, zero forwarding, and only protocol-permitted replies in `test/governance/opendsc_fuzz_SUITE.erl` and `test/routing/opendsc_routing_SUITE.erl` per SC-004 (partial).
- [X] T041 Run local synthetic-peer proxy, screening-rejection, and validation-rejection scenarios and record regression outcomes per SC-007. Verified 9/9 focused routing cases on pinned OTP 29.1.2 in `docs/interop/F12-acceptance.md`.
- [ ] T042 Complete the pinned-OTP ordered acceptance sequence, including combined EUnit/CT coverage of at least 80%, required dependency checks/audits, generated catalogues, README validation, and strict ExDoc; record exact commands and results in `docs/interop/F12-acceptance.md` per SC-005 and Constitution XI (partial).

## Phase 9: Convergence

- [X] T043 Resolve and document whether the production forwarding path must use OTP proxy/resend callbacks or the explicit `diameter:call/4` path, proving the selected approach preserves F6 retry and F11 drain behavior per plan: OTP callback integration (partial).
- [ ] T044 Implement standards-verified conditional AVP requirement validation for supported S6a/S6d commands and add valid/invalid conditional cases per FR-005, US3/AC4, and SC-003 (partial).
  Partial progress: AIR mutual exclusion, ULA/IDR subscription and APN rules,
  ULA/PUA success flags, request-dependent ULA subscription data, S6a/S6d
  session-state values and prohibited lifetime AVPs, selected PDP context rules,
  specified DSR monitoring and withdrawal conditions, RSR reset/subscription
  group conditions, and NR measurement-list and M6/M7 collection-period
  conditions are validated. Configured direct-origin
  MME and SGSN node types enable AIR group and ULR/PUR flag checks;
  Item-Number is required for multiple authentication vectors; configured
  partner-scoped Origin-Host mappings cover relayed origins. ULA and IDR
  Subscriber-Status barring dependencies, ULA default-APN presence and
  nonzero, unique APN context identifiers are checked; exact duplicate APN
  service selections and selected monitoring dependencies are rejected. Seven
  monitoring AVPs use the specified Unsigned32 wire type and their defined
  value domains are checked; active Monitoring-Type, location type and accuracy
  values and periodic communication timing dependencies are checked.
  Monitoring report reachability, PDN status and selected PDN type/Non-IP
  conditions are checked; remaining report conditions are not yet fully
  validated.
  Immediate-use intent, unmapped origins, applicability of IDR/DSR conditions
  to RSR data, and other conditions remain open. See `research.md` and
  `docs/interop/F12-acceptance.md` for evidence.
- [X] T045 Verify complete RAT-Type and QoS-Class-Identifier enumerated domains from authoritative specifications, validate those domains, and add boundary/invalid-value tests per FR-005 and SC-003. The production dictionary and focused wire tests cover the TS 29.212 V19.1.0 §5.3.31 RAT-Type and §5.3.17 QCI domains; see `research.md`.
- [X] T046 Extend generated malformed header and encoding cases through the live Diameter listener, asserting node survival, no forwarding, and protocol-required 5011, 5014, and 3008 replies per US3/AC3 and SC-004.
- [X] T047 Resolve the delegated `same_id_retry` failure and verify SCTP forwarding in an SCTP-enabled run; the retry case and all 17 SCTP routing-group cases pass per FR-006, US1/AC5, and plan: F6 preservation.
- [X] T048 Run local synthetic-peer proxy, screening-rejection, and validation-rejection scenarios and record reproducible regression evidence per FR-011 and SC-007. Verified 9/9 focused routing cases on pinned OTP 29.1.2.
- [ ] T049 Complete the pinned-OTP ordered acceptance sequence, resolve suite and dependency/audit failures, and achieve the 80% combined EUnit/CT coverage gate per SC-005 and Constitution XI (partial).
- [X] T050 Reconcile project-plan §9.6's proxy topology-hiding statement with F12's explicit exclusion of topology hiding until F14 per FR-006 and FR-007 (contradicts).

## Phase 10: Convergence

- [ ] T051 Complete standards-backed validation of Release 19 conditional AVP requirements, recursive grouped content, and full enumerated domains, with focused valid/invalid tests per FR-005, US3/AC2-4, and SC-003 (partial).
- [X] T052 Reconcile F10 configuration and routing test fixtures with fail-closed partner policies and the schema-2 seed/schema-3 managed-state contract; resolve the observed suite failures, then rerun the ordered pinned-OTP acceptance and coverage gates per FR-008, SC-005, plan: configuration and acceptance, and Constitution XI (partial). Verified `opendsc_config_tests` 152/152, dependent snapshot/guard/S13 suites 39/39, and the full routing suite 52/52 on pinned OTP 29.1.2. Known-version/SCTP startup fixtures and guard/caller uncertainty are resolved. Ordered acceptance and 80% coverage remain separate T055/T059/T065/T072/T078/T082 gates.
- [X] T053 Run and record local synthetic-peer proxy, screening-rejection, and validation-rejection scenarios per FR-011, SC-007, and Constitution XVII. Verified 9/9 focused routing cases on pinned OTP 29.1.2.

## Phase 11: Convergence

- [ ] T054 Complete standards-backed Release 19 conditional and enumerated-value validation beyond the two AIR mutual-exclusion checks, remove the RAT-Type and QoS-Class-Identifier membership exemptions, and add focused valid/invalid tests per FR-005, US3/AC4, and SC-003 (partial).
- [ ] T055 Reconcile remaining full-suite failures with F12's fail-closed policy and protocol behavior, resolve required dependency/tool-inventory blockers, then rerun and record the ordered pinned-OTP acceptance sequence and coverage per SC-005, plan: acceptance, and Constitution XI (partial).
- [X] T056 Run and record local synthetic-peer proxy, screening-rejection, and validation-rejection scenarios per FR-011, SC-007, and Constitution XVII. Verified 9/9 focused routing cases on pinned OTP 29.1.2.

## Phase 12: Convergence

- [X] T057 Clarify in `docs/project-plan.md` §9.6 that F12 proxy behavior permits only policy-proven optional-AVP removals, distinct from screening answer/discard actions and F14 topology hiding, and verify alignment with the F12 protocol contract per FR-006 and FR-007.

## Phase 13: Convergence

- [ ] T058 Complete standards-backed Release 19 conditional and enumerated-value validation, including RAT-Type and QoS-Class-Identifier domains, and add focused valid/invalid tests per FR-005, US3/AC4, and SC-003 (partial).
- [ ] T059 Resolve the remaining full-suite and dependency/tool-audit failures, then rerun and record the ordered pinned-OTP acceptance sequence and coverage per SC-005, plan: acceptance, and Constitution XI (partial).
- [X] T060 Run and record local synthetic-peer proxy, screening-rejection, and validation-rejection scenarios per FR-011, SC-007, and Constitution XVII. Verified 9/9 focused routing cases on pinned OTP 29.1.2.

## Phase 14: Convergence

- [X] T061 CRITICAL Run local synthetic-peer proxy, screening-rejection, and validation-rejection tests and record their outcomes in the F12 regression evidence per FR-011, SC-007, and Constitution XVII. Verified 9/9 focused routing cases on pinned OTP 29.1.2.
- [X] T062 Complete standards-backed Release 19 conditional and enumerated-value validation, including TS 29.272 §7.1.4's prohibited session-related AVPs, and add valid and invalid decoded-wire and no-forward tests in `src/diameter/opendsc_s6a_validation.erl` and relevant test suites per FR-005, US3/AC2-4, and SC-003 (partial). Verified: prohibited `Authorization-Lifetime`, `Session-Timeout`, and `Multi-Round-Time-Out` checks return 5008 with Failed-AVP, Auth-Session-State NO_STATE_MAINTAINED and no-forward/live-wire regressions in `opendsc_s6a_validation_tests` on pinned OTP 29.1.2.
- [X] T063 Establish standards-valid screening rejection Result-Code and answer-AVP combinations; restrict unsupported configurations or construct compliant answers and add schema and live-wire tests in `src/config/opendsc_config_schema.erl`, `src/diameter/opendsc_diameter_cb.erl`, and relevant test suites per FR-004 and US2/AC4 (partial). Screening configuration rejects 4xxx codes; schema tests cover 3002/5003 acceptance and 4000/4999 rejection. Live-wire 3002 (E bit set) and 5003 answers validate against the S6a dictionary, including required Auth-Session-State.
- [X] T064 Exercise valid authorized requests and corresponding answers for all eight supported S6a/S6d command pairs through the live proxy path, preserving forwarding semantics, in `test/routing/opendsc_routing_SUITE.erl` or an equivalent integration suite per US3/AC4 and SC-003; `s6a_command_pair_forwarding` passes on pinned OTP 29.1.2.
- [ ] T065 Resolve the recorded full-suite and required dependency/tool-audit failures, then rerun the ordered pinned-OTP acceptance sequence and record results and combined coverage in `docs/interop/F12-acceptance.md` per SC-005, plan: acceptance, and Constitution XI (partial).
- [X] T066 Verify configured `incoming_maxlen` boundary handling and binary decoding across applicable supported TLS and IPv6 transport paths, adding focused integration tests or recording explicit environment blockers per plan: resource hardening (partial). IPv4 and IPv6 SCTP integration cases verify 516-byte rejection, 512-byte acceptance, and binary capability values. TLS remains unsupported by the production service/configuration (`transport` is limited to TCP/SCTP); the separate TLS spike cannot exercise `incoming_maxlen`.
- [X] T067 Correct the public `validate_f12_candidates/3` documentation and reconcile the schema-3 example/status in `docs/project-plan.md` §9.5 with the implemented configuration and proven removal profile per plan: documentation and Constitution XII (partial).

## Phase 15: Convergence

- [X] T068 CRITICAL Run local synthetic-peer proxy, screening-rejection, and validation-rejection tests and record their outcomes per FR-011, SC-007, and Constitution XVII. Verified 9/9 focused routing cases on pinned OTP 29.1.2.
- [ ] T069 Resolve how standards-required AIR sender node type and other contextual predicates are supplied, then complete the remaining Release 19 conditional and value-domain validation with valid/invalid tests and no-forward assertions per FR-005, US3/AC2-4, and SC-003 (partial).
- [X] T070 Establish standards-valid screening rejection Result-Code and required answer-AVP combinations; reject unsupported configurations or construct compliant answers, with schema and live-wire tests per FR-004 (partial). Screening configuration rejects 4xxx codes; schema tests cover 3002/5003 acceptance and 4000/4999 rejection. Live-wire 3002 (E bit set) and 5003 answers validate against the S6a dictionary, including required Auth-Session-State.
- [X] T071 Exercise valid authorized requests and answers for all eight supported S6a/S6d command pairs through the live proxy path, preserving required forwarding semantics per US3/AC4 and SC-003; verified by `s6a_command_pair_forwarding` on pinned OTP 29.1.2.
- [ ] T072 Resolve recorded full-suite and required dependency/tool-audit failures, then rerun the ordered pinned-OTP acceptance sequence and record results and combined coverage in `docs/interop/F12-acceptance.md` per plan: acceptance and Constitution XI (partial).
- [X] T073 Verify configured `incoming_maxlen` boundaries and binary decoding across applicable supported TLS and IPv6 paths, adding focused integration tests or recording explicit environment blockers per plan: resource hardening (partial). IPv4 and IPv6 SCTP integration cases verify 516-byte rejection, 512-byte acceptance, and binary capability values. TLS remains unsupported by the production service/configuration (`transport` is limited to TCP/SCTP); the separate TLS spike cannot exercise `incoming_maxlen`.
- [X] T074 Correct `validate_f12_candidates/3` documentation and reconcile the schema-3 example and status in `docs/project-plan.md` §9.5 with implemented behavior per plan: documentation and Constitution XII (partial).

## Phase 16: Convergence

- [X] T075 CRITICAL Run and record local synthetic-peer proxy, screening-rejection, and validation-rejection tests per FR-011, SC-007, and Constitution XVII. Verified 9/9 focused routing cases on pinned OTP 29.1.2.
- [ ] T076 Resolve the remaining standards-backed conditional validation gaps, including AIR immediate-use and RAT/context-dependent predicates, with valid/invalid tests and no-forward assertions per FR-005, US3/AC2-4, and SC-003 (partial).
- [X] T077 Establish standards-valid screening Result-Code and answer-AVP combinations; constrain configuration and add schema/live-wire coverage per FR-004 and US2/AC1,3 (partial). Screening configuration rejects 4xxx codes; schema tests cover 3002/5003 acceptance and 4000/4999 rejection. Live-wire 3002 (E bit set) and 5003 answers validate against the S6a dictionary, including required Auth-Session-State; the full routing suite passes.
- [ ] T078 Resolve full-suite and dependency/audit failures, then complete and record the pinned ordered acceptance sequence and coverage gate per SC-005, plan: acceptance, and Constitution XI (partial).
- [X] T079 Verify `incoming_maxlen` boundary and binary-decoding behavior across supported TLS and IPv6 paths, or record explicit environment blockers per plan: resource hardening (partial). IPv4 and IPv6 SCTP integration cases verify 516-byte rejection, 512-byte acceptance, and binary capability values. TLS remains unsupported by the production service/configuration (`transport` is limited to TCP/SCTP); the separate TLS spike cannot exercise `incoming_maxlen`.

## Phase 17: Convergence

- [X] T080 CRITICAL Run and record local synthetic-peer S6a/S6d proxy, screening-rejection, and validation-rejection exchanges per FR-011, SC-007, and Constitution XVII.
  2026-11-23: complete pinned focused run passed 9/9 cases, including
  `same_id_retry`, and the full routing suite passed 52/52. The earlier
  complete-suite attempt produced 24 passed,
  3 failed and 25 SCTP-skipped cases on pinned OTP 29.1.2. Failures are
  actorless runtime mutation, `same_id_retry` process status, and invalid
  AVP route matches. The first and third were repaired and pass independently;
  `same_id_retry` still fails before the retry body at an invalid disposable
  child primary fixture (`enoent`) and does not establish T080 acceptance.
- [X] T081 Establish trusted context for AIR immediate-use and RAT-specific conditional validation; implement only standards-verified predicates and add valid/invalid no-forward tests per FR-005, US3/AC2-4, and SC-003 (partial).
  2026-11-23: trusted peer `s6a_node_type` and partner `origin_node_types`
  context is already consumed by `opendsc_diameter_cb:request_node_type/3`;
  `opendsc_s6a_validation_tests` now verifies known/unknown node context and
  defined/unlisted RAT-Type values. The focused validator module passes 58/58
  on pinned OTP 29.1.2. Remaining contextual predicates stay open only if a
  standards source does not establish applicability.
- [ ] T082 CRITICAL Resolve the recorded full-suite and dependency/tool-audit failures, rerun EUnit and Common Test on the pinned OTP in one coverage base, achieve the 80% coverage gate, and record the ordered acceptance results per SC-005, plan: acceptance, and Constitution XI (partial). Pinned routing evidence passes 52/52 and the S6a validator passes 58/58. The final fresh EUnit run has 24 remaining failures and the dependency/audit clean-worktree gate remains blocked; no 80% fresh EUnit/CT coverage pass or clean ordered acceptance is claimed.
  2026-11-23 implementation check: pinned OTP/rebar formatting, compile,
  xref and release pass. Dialyzer is blocked by 24 warnings, including stale
  F10 migration branches and unrelated generated SLg/SLh dictionaries.
  Dependency/tool-audit and full one-base coverage acceptance remain open.

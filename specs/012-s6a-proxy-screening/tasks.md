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

**Current closure rules (2026-11-24)**: The execution/alias map at the end
supersedes older repeated full-acceptance gate wording. Constitution Part B's
Build fast tier blocks completion; coverage/audit/Dialyzer are nightly reports.
Historical task evidence is retained, not converted into current passes.

**F10 format alignment (2026-11-24)**: F10's current accepted deployment
contract is fresh provisioning with explicitly versioned schema 1; unsupported
pre-release formats are rejected without migration or rewrite. F12 adds its
policy fields to that initial supported format. Completed T004/T005/T010-T013
and T034 entries preserve earlier development evidence and do not authorize
schema-3 migration. Active F12 tasks must preserve the F10 rejection contract;
T092/T095 must not close until the F10 T128 fixture reconciliation confirms it.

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
loopback peer receives no request on initial selection or failover. Verify
named values appear in native export and the existing version-view REST/CLI
reads while stored snapshots retain numeric identities.

- [X] T017 [US2] Add loopback tests for spoofed realms, non-S6a relay screening, configured actions, and unauthorized initial/alternate peers in `test/routing/opendsc_routing_SUITE.erl`, reusing the existing Diameter loopback harness.
- [X] T018 [US2] Apply ingress partner policy to the admitted connection owner and captured request generation in `src/diameter/opendsc_diameter_cb.erl`.
- [X] T019 [US2] Filter each selected and retry peer by outbound destination realm, application, command, live admission, and captured peer revision in `src/diameter/opendsc_diameter_cb.erl` and `src/routing/opendsc_routing.erl`.
- [X] T020 [US2] Form configured rejection answers or 5003 when valid, honor discard, and emit allowlisted screening/spoofing events in `src/diameter/opendsc_diameter_cb.erl`, `src/logging/opendsc_log_events.erl`, and `src/logging/opendsc_log.erl`.

**Checkpoint**: Unauthorized traffic is denied before routing or every
forwarding attempt, with no request reaching a forbidden peer.

---

## Phase 5: User Story 3 - Validate S6a/S6d by Peer Policy (Priority: P1)

**Goal**: Validate every supported S6a/S6d request and answer in both roles;
strict mode (the default) rejects validator findings, while peer-scoped
non-strict mode may tolerate safely decoded findings without relaxing
independent protocol and authorization guards.

**Independent Test**: Run valid per-command cases and strict/non-strict
request and answer cases; verify strict error handling, safe-decoding denial,
non-strict warnings and forwarding, per-peer isolation, no malformed-answer
retries, and node liveness.

- [X] T021 [P] [US3] Add valid/invalid strict-mode request and answer cases for every supported command in `test/diameter/opendsc_s6a_validation_tests.erl`.
- [X] T022 [P] [US3] Add generated malformed-header, grouped-AVP, and byte-stream properties in `test/governance/opendsc_fuzz_SUITE.erl`; assert undecodable input is never forwarded in either validation mode.
- [X] T023 [P] [US3] Add strict-mode correlated/uncorrelated malformed-answer, no-retry, late-answer, and F11 drain-race cases in `test/routing/opendsc_routing_SUITE.erl`.
- [X] T024 [US3] Implement dictionary-aware request/answer validation, strict-mode OTP decode-error translation, and OTP 29 integer-range checks in `src/diameter/opendsc_s6a_validation.erl`.
- [X] T025 [US3] Integrate decode, validation, admission, screening, routing, and act stages with protocol-error precedence in `src/diameter/opendsc_diameter_cb.erl`.
- [X] T026 [US3] Construct valid request error answers with required identifiers, Session-Id, ordered Proxy-Info, and Failed-AVP in `src/diameter/opendsc_diameter_cb.erl`.
- [X] T027 [US3] In strict mode, discard malformed correlated answers without retry or answering the answer, and terminate the original request with the researched local error when possible in `src/diameter/opendsc_diameter_cb.erl`.
- [X] T028 [US3] Emit bounded validation events and verify sensitive markers do not appear in events or crash diagnostics in `src/logging/opendsc_log_events.erl`, `src/logging/opendsc_log.erl`, and `test/routing/opendsc_routing_SUITE.erl`.

**Checkpoint**: Strict-mode validator findings and all unsafe decode cases
are contained in both roles; Uncorrelated answers cannot affect another
request or its timeout. T090-T093 add the non-strict compatibility path, T094
documents it, and T095 verifies the extension.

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

## Phase 7: Polish and Cross-Cutting Documentation

**Purpose**: Complete operator documentation and generated catalogues.
Historical acceptance work is retained as a reference; current Build and
nightly evidence are tracked separately.

- [X] T034 [P] Document schema 3, bootstrap limits, migration, and policy operation in `docs/configuration.md` and `docs/increments/F12.md`.
- [X] T035 [P] Update the architecture decision and threat model, and register new documentation in `rebar.config` and `test/fixtures/documentation-inventory.config`.
- [X] T036 Regenerate the event catalogue, verify alarms are unchanged, and update the README and changelog in `docs/operations/log-events.md`, `docs/operations/alarms.md`, `README.md`, and `CHANGELOG.md`.
> Historical alias T038 (superseded by T082; not a current task): Run focused F12 tests and the ordered acceptance sequence in `docs/development/testing.md`; record exact versions, commands, coverage, F7/F10 gates, and blocked evidence in `docs/interop/F12-acceptance.md`.

---

## Dependencies and Execution Order

### Phase Dependencies

- **Setup**: T001-T003 resolve standards, OTP forwarding, and local-error gates; T003 follows T001 because both update `research.md`. T002 is independent.
- **Foundational**: T004-T007 are test-first and can be prepared in parallel after the relevant design gates. T008-T013 implement the shared dictionary and F10/F11 configuration prerequisites; user-story work waits for these.
- **User Stories**: All depend on the foundational phase. Implement the P1 stories before considering release; US4 also requires the proxy path from US1.
- **Polish and final verification**: T034-T036 and T099 follow implementation; documentation tasks can proceed independently, while the final Build gate depends on T087-T098 and generated documentation. T082 is a separate report-only nightly task.

### User Story Dependencies

- **US1 (P1)**: Depends on the shared dictionary and F10 generation; establishes the proxy/relay forwarding path.
- **US2 (P1)**: Depends on the shared configuration generation and forwarding path; ingress policy tests and logic can be developed independently, but callback integration follows US1 to avoid conflicts in `src/diameter/opendsc_diameter_cb.erl`. T087 normalizes dictionary-context names; T096 clarifies F12/F15 ownership; T097 adds presentation regressions; T098 completes native-export and existing REST/CLI read presentation without adding management endpoints or writers.
- **US3 (P1)**: Depends on the reviewed dictionary and shared forwarding path; validation tests and pure validation logic can be developed independently, with callback integration sequenced after US1/US2. T090/T091 write configuration and wire tests in parallel; T092 follows T090; T093 follows T091/T092.
- **US4 (P2)**: Depends on the configuration generation and US1 proxy path because it applies optional-AVP removals during proxy forwarding.

### Parallel Opportunities

- T002 can run alongside T001; T004-T007 use separate test files and can be authored in parallel after their design prerequisites are settled.
- Within US1, its loopback tests can be prepared separately from role/proxy implementation; the forwarding integration tasks are sequential because they modify the same callback path.
- Within US2, the loopback tests can be prepared independently from policy integration; initial and alternate-peer enforcement share the callback and should be coordinated.
- Within US2, T087, T096 and T097 touch separate files and can proceed in parallel; T098 follows all three.
- Within US3, the command matrix, malformed-input properties, lifecycle race tests, and the T090/T091 configuration-versus-wire mode tests are separate files and can be prepared in parallel; callback integration follows validator implementation and mode schema work.
- Within US4, schema proof tests and loopback removal tests can be prepared in parallel; proof compilation precedes runtime modification.
- T034 and T035 are independent documentation work.
- T099 is the final Build gate and follows all remaining implementation, documentation and focused-regression tasks; T082 is report-only and does not gate Build.

### Parallel Examples by User Story

**User Story 1**: No tasks within this story can safely run concurrently: T014 is test-first, and T015-T016 integrate through the same callback. Run them in order.

**User Story 2**: T017 is test-first; T018-T020 integrate through shared callback and event modules. T087, T096 and T097 can be developed in parallel; T098 follows their completion.

```text
Task T087: Normalize dictionary-context names in src/config/opendsc_config_schema.erl
Task T096: Reconcile F12/F15 read-presentation ownership in the specification and contracts
Task T097: Add native-export and existing REST/CLI read presentation tests
```

**User Story 3**:

```text
Task T021: Add the per-command validation matrix in test/diameter/opendsc_s6a_validation_tests.erl
Task T022: Add malformed-input properties in test/governance/opendsc_fuzz_SUITE.erl
Task T023: Add malformed-answer and drain-race cases in test/diameter/opendsc_proxy_SUITE.erl
Task T090: Add peer-mode schema, persistence, snapshot, apply and rollback tests in test/config/
Task T091: Add peer-mode request/answer loopback and event-safety tests in test/routing/ and test/logging/
```

**User Story 4**:

```text
Task T029: Add removal-proof cases in test/config/opendsc_config_schema_tests.erl
Task T030: Add removal and snapshot cases in test/routing/opendsc_routing_SUITE.erl
```

## Implementation Strategy

### MVP First

1. Complete standards and OTP gates, then the shared dictionary and schema-1 fresh-format foundation, without legacy migration.
2. Complete US1 for an authorized ULR with the production path and verify it independently.
3. Add US2 ingress/egress authorization and US3 request/answer validation before any release; these P1 protections are mandatory, not optional follow-on scope.
4. Add US4 safe runtime policy changes and optional-AVP removal after the proxy path is established.
5. Complete documentation, F7 local synthetic regressions and Build fast-tier
   verification; record optional interoperability and nightly evidence separately.

### Incremental Delivery

Deliver each story behind the completed shared foundation and validate it against its independent test criteria. Stories share the request callback, so develop separate tests and pure logic in parallel where possible, then integrate callback changes in the dependency order above. For the peer validation mode, run T090 and T091 in parallel, implement the schema before request-path integration, and finish with T094.

## Phase 8: Convergence

> Historical alias T039 (superseded by T088; not a current task): Complete recursive grouped-AVP, conditional-requirement, and verified enumerated-domain validation with focused command and invalid-value tests in `src/diameter/opendsc_s6a_validation.erl` and `test/diameter/opendsc_s6a_validation_tests.erl` per FR-005 and SC-003 (partial).
- [X] T040 Exercise generated malformed S6a/S6d wire inputs through the live Diameter listener and assert node survival, zero forwarding, and only protocol-permitted replies in `test/governance/opendsc_fuzz_SUITE.erl` and `test/routing/opendsc_routing_SUITE.erl` per SC-004 (partial).
- [X] T041 Run local synthetic-peer proxy, screening-rejection, and validation-rejection scenarios and record regression outcomes per SC-007. Verified 9/9 focused routing cases on pinned OTP 29.1.2 in `docs/interop/F12-acceptance.md`.
> Historical alias T042 (superseded by T082; not a current task): Complete the pinned-OTP ordered acceptance sequence, including combined EUnit/CT coverage of at least 80%, required dependency checks/audits, generated catalogues, README validation, and strict ExDoc; record exact commands and results in `docs/interop/F12-acceptance.md` per SC-005 and Constitution XI (partial).

## Phase 9: Convergence

- [X] T043 Resolve and document the production forwarding path in `specs/012-s6a-proxy-screening/research.md` and `src/diameter/opendsc_diameter_cb.erl`: use public `diameter:call/4` rather than OTP proxy/resend callbacks, preserving F6 retry and F11 drain behavior (partial).
> Historical alias T044 (superseded by T088; not a current task): Implement standards-verified conditional AVP requirement validation for supported S6a/S6d commands and add valid/invalid conditional cases in `src/diameter/opendsc_s6a_validation.erl` and `test/diameter/opendsc_s6a_validation_tests.erl`; record clause coverage in `specs/012-s6a-proxy-screening/research.md` per FR-005, US3/AC4, and SC-003 (partial).

Historical T044 partial progress: AIR mutual exclusion, ULA/IDR subscription and APN rules,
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
- [X] T046 Extend generated malformed header and encoding cases through the live Diameter listener in `test/governance/opendsc_fuzz_SUITE.erl` and `test/routing/opendsc_routing_SUITE.erl`, asserting node survival, no forwarding, and protocol-required 5011, 5014, and 3008 replies per US3/AC3 and SC-004.
- [X] T047 Resolve the delegated `same_id_retry` failure and verify SCTP forwarding in `test/routing/opendsc_routing_SUITE.erl` in an SCTP-enabled run; the retry case and all 17 SCTP routing-group cases pass per FR-006, US1/AC5, and plan: F6 preservation.
- [X] T048 Run local synthetic-peer proxy, screening-rejection, and validation-rejection scenarios in `test/routing/opendsc_routing_SUITE.erl` and record reproducible regression evidence in `docs/interop/F12-acceptance.md` per FR-011 and SC-007. Verified 9/9 focused routing cases on pinned OTP 29.1.2.
> Historical alias T049 (superseded by T082; not a current task): Complete the pinned-OTP ordered acceptance sequence from `docs/development/testing.md`, resolve suite and dependency/audit failures, and achieve the 80% combined EUnit/CT coverage target; record results in `docs/interop/F12-acceptance.md` per SC-005 and Constitution XI (partial).
- [X] T050 Reconcile `docs/project-plan.md` §9.6's proxy topology-hiding statement with F12's explicit exclusion of topology hiding until F14 in `specs/012-s6a-proxy-screening/spec.md` per FR-006 and FR-007 (contradicts).

## Phase 10: Convergence

> Historical alias T051 (superseded by T088; not a current task): Complete standards-backed validation of Release 19 conditional AVP requirements, recursive grouped content, and full enumerated domains in `src/diameter/opendsc_s6a_validation.erl`, with focused valid/invalid tests in `test/diameter/opendsc_s6a_validation_tests.erl` and clause updates in `specs/012-s6a-proxy-screening/research.md` per FR-005, US3/AC2-4, and SC-003 (partial).
- [X] T052 Reconcile F10 fixtures in `test/config/opendsc_config_tests.erl`, `test/config/opendsc_config_snapshot_tests.erl` and `test/routing/opendsc_routing_SUITE.erl` with fail-closed partner policies and the schema-2 seed/schema-3 managed-state contract; resolve the observed suite failures and rerun affected focused regressions per FR-008, SC-005 and Constitution XI. Verified `opendsc_config_tests` 152/152, dependent snapshot/guard/S13 suites 39/39, and the full routing suite 52/52 on pinned OTP 29.1.2. Known-version/SCTP startup fixtures and guard/caller uncertainty are resolved. The report-only nightly run and 80% target are tracked only by T082.
- [X] T053 Run local synthetic-peer proxy, screening-rejection, and validation-rejection scenarios in `test/routing/opendsc_routing_SUITE.erl` and record outcomes in `docs/interop/F12-acceptance.md` per FR-011, SC-007, and Constitution XVII. Verified 9/9 focused routing cases on pinned OTP 29.1.2.

## Phase 11: Convergence

> Historical alias T054 (superseded by T088; not a current task): Complete standards-backed Release 19 conditional and enumerated-value validation beyond the two AIR mutual-exclusion checks in `src/diameter/opendsc_s6a_validation.erl`, remove the RAT-Type and QoS-Class-Identifier membership exemptions, and add focused tests in `test/diameter/opendsc_s6a_validation_tests.erl` per FR-005, US3/AC4, and SC-003 (partial).
> Historical alias T055 (superseded by T082; not a current task): Reconcile remaining full-suite failures with F12's fail-closed policy and protocol behavior, resolve required dependency/tool-inventory blockers, then rerun the ordered pinned-OTP acceptance sequence from `docs/development/testing.md` and record evidence in `docs/interop/F12-acceptance.md` per SC-005, plan: acceptance, and Constitution XI (partial).
- [X] T056 Run local synthetic-peer proxy, screening-rejection, and validation-rejection scenarios in `test/routing/opendsc_routing_SUITE.erl` and record outcomes in `docs/interop/F12-acceptance.md` per FR-011, SC-007, and Constitution XVII. Verified 9/9 focused routing cases on pinned OTP 29.1.2.

## Phase 12: Convergence

- [X] T057 Clarify in `docs/project-plan.md` §9.6 that F12 proxy behavior permits only policy-proven optional-AVP removals, distinct from screening answer/discard actions and F14 topology hiding, and verify alignment with the F12 protocol contract per FR-006 and FR-007.

## Phase 13: Convergence

> Historical alias T058 (superseded by T088; not a current task): Complete standards-backed Release 19 conditional and enumerated-value validation, including RAT-Type and QoS-Class-Identifier domains, in `src/diameter/opendsc_s6a_validation.erl`; add focused valid/invalid tests in `test/diameter/opendsc_s6a_validation_tests.erl` per FR-005, US3/AC4, and SC-003 (partial).
> Historical alias T059 (superseded by T082; not a current task): Resolve the remaining full-suite and dependency/tool-audit failures, then rerun the ordered pinned-OTP acceptance sequence from `docs/development/testing.md` and record results in `docs/interop/F12-acceptance.md` per SC-005, plan: acceptance, and Constitution XI (partial).
- [X] T060 Run local synthetic-peer proxy, screening-rejection, and validation-rejection scenarios in `test/routing/opendsc_routing_SUITE.erl` and record outcomes in `docs/interop/F12-acceptance.md` per FR-011, SC-007, and Constitution XVII. Verified 9/9 focused routing cases on pinned OTP 29.1.2.

## Phase 14: Convergence

- [X] T061 CRITICAL Run local synthetic-peer proxy, screening-rejection, and validation-rejection tests in `test/routing/opendsc_routing_SUITE.erl` and record outcomes in `docs/interop/F12-acceptance.md` per FR-011, SC-007, and Constitution XVII. Verified 9/9 focused routing cases on pinned OTP 29.1.2.
- [X] T062 Complete standards-backed Release 19 conditional and enumerated-value validation, including TS 29.272 §7.1.4's prohibited session-related AVPs, and add valid and invalid decoded-wire and no-forward tests in `src/diameter/opendsc_s6a_validation.erl` and relevant test suites per FR-005, US3/AC2-4, and SC-003 (partial). Verified: prohibited `Authorization-Lifetime`, `Session-Timeout`, and `Multi-Round-Time-Out` checks return 5008 with Failed-AVP, Auth-Session-State NO_STATE_MAINTAINED and no-forward/live-wire regressions in `opendsc_s6a_validation_tests` on pinned OTP 29.1.2.
- [X] T063 Establish standards-valid screening rejection Result-Code and answer-AVP combinations; restrict unsupported configurations or construct compliant answers and add schema and live-wire tests in `src/config/opendsc_config_schema.erl`, `src/diameter/opendsc_diameter_cb.erl`, and relevant test suites per FR-004 and US2/AC4 (partial). Screening configuration rejects 4xxx codes; schema tests cover 3002/5003 acceptance and 4000/4999 rejection. Live-wire 3002 (E bit set) and 5003 answers validate against the S6a dictionary, including required Auth-Session-State.
- [X] T064 Exercise valid authorized requests and corresponding answers for all eight supported S6a/S6d command pairs through the live proxy path in `test/routing/opendsc_routing_SUITE.erl`, preserving forwarding semantics per US3/AC4 and SC-003; `s6a_command_pair_forwarding` passes on pinned OTP 29.1.2.
> Historical alias T065 (superseded by T082; not a current task): Resolve the recorded full-suite and required dependency/tool-audit failures, then rerun the ordered pinned-OTP acceptance sequence in `docs/development/testing.md` and record results and combined coverage in `docs/interop/F12-acceptance.md` per SC-005, plan: acceptance, and Constitution XI (partial).
- [X] T066 Verify configured `incoming_maxlen` boundary handling and binary decoding in `test/transport/opendsc_service_listener_SUITE.erl` and `test/transport/opendsc_sctp_transport_tests.erl` across applicable supported TLS and IPv6 paths, or record explicit environment blockers per plan: resource hardening (partial). IPv4 and IPv6 SCTP integration cases verify 516-byte rejection, 512-byte acceptance, and binary capability values. TLS remains unsupported by the production service/configuration (`transport` is limited to TCP/SCTP); the separate TLS spike cannot exercise `incoming_maxlen`.
- [X] T067 Correct the public `validate_f12_candidates/3` documentation and reconcile the schema-3 example/status in `docs/project-plan.md` §9.5 with the implemented configuration and proven removal profile per plan: documentation and Constitution XII (partial).

## Phase 15: Convergence

- [X] T068 CRITICAL Run local synthetic-peer proxy, screening-rejection, and validation-rejection tests in `test/routing/opendsc_routing_SUITE.erl` and record outcomes in `docs/interop/F12-acceptance.md` per FR-011, SC-007, and Constitution XVII. Verified 9/9 focused routing cases on pinned OTP 29.1.2.
> Historical alias T069 (superseded by T088; not a current task): Resolve how standards-required AIR sender node type and other contextual predicates are supplied, then complete Release 19 conditional and value-domain validation in `src/diameter/opendsc_s6a_validation.erl` with valid/invalid no-forward tests in `test/diameter/opendsc_s6a_validation_tests.erl` per FR-005, US3/AC2-4, and SC-003 (partial).
- [X] T070 Establish standards-valid screening rejection Result-Code and required answer-AVP combinations in `src/config/opendsc_config_schema.erl` and `src/diameter/opendsc_diameter_cb.erl`; verify schema and live-wire behavior in `test/config/opendsc_config_schema_tests.erl` and `test/routing/opendsc_routing_SUITE.erl` per FR-004 (partial). Screening configuration rejects 4xxx codes; schema tests cover 3002/5003 acceptance and 4000/4999 rejection. Live-wire 3002 (E bit set) and 5003 answers validate against the S6a dictionary, including required Auth-Session-State.
- [X] T071 Exercise valid authorized requests and answers for all eight supported S6a/S6d command pairs through the live proxy path in `test/routing/opendsc_routing_SUITE.erl`, preserving required forwarding semantics per US3/AC4 and SC-003; verified by `s6a_command_pair_forwarding` on pinned OTP 29.1.2.
> Historical alias T072 (superseded by T082; not a current task): Resolve recorded full-suite and required dependency/tool-audit failures, then rerun the ordered pinned-OTP acceptance sequence from `docs/development/testing.md` and record results and combined coverage in `docs/interop/F12-acceptance.md` per plan: acceptance and Constitution XI (partial).
- [X] T073 Verify configured `incoming_maxlen` boundaries and binary decoding in `test/transport/opendsc_service_listener_SUITE.erl` and `test/transport/opendsc_sctp_transport_tests.erl` across applicable supported TLS and IPv6 paths, or record explicit environment blockers per plan: resource hardening (partial). IPv4 and IPv6 SCTP integration cases verify 516-byte rejection, 512-byte acceptance, and binary capability values. TLS remains unsupported by the production service/configuration (`transport` is limited to TCP/SCTP); the separate TLS spike cannot exercise `incoming_maxlen`.
- [X] T074 Correct `validate_f12_candidates/3` documentation and reconcile the schema-3 example and status in `docs/project-plan.md` §9.5 with implemented behavior per plan: documentation and Constitution XII (partial).

## Phase 16: Convergence

- [X] T075 CRITICAL Run local synthetic-peer proxy, screening-rejection, and validation-rejection tests in `test/routing/opendsc_routing_SUITE.erl` and record outcomes in `docs/interop/F12-acceptance.md` per FR-011, SC-007, and Constitution XVII. Verified 9/9 focused routing cases on pinned OTP 29.1.2.
> Historical alias T076 (superseded by T088; not a current task): Resolve the remaining standards-backed conditional validation gaps, including AIR immediate-use and RAT/context-dependent predicates, in `src/diameter/opendsc_s6a_validation.erl` with valid/invalid no-forward tests in `test/diameter/opendsc_s6a_validation_tests.erl` per FR-005, US3/AC2-4, and SC-003 (partial).
- [X] T077 Establish standards-valid screening Result-Code and answer-AVP combinations in `src/config/opendsc_config_schema.erl` and `src/diameter/opendsc_diameter_cb.erl`; constrain configuration and add schema/live-wire tests in `test/config/opendsc_config_schema_tests.erl` and `test/routing/opendsc_routing_SUITE.erl` per FR-004 and US2/AC1,3 (partial). Screening configuration rejects 4xxx codes; schema tests cover 3002/5003 acceptance and 4000/4999 rejection. Live-wire 3002 (E bit set) and 5003 answers validate against the S6a dictionary, including required Auth-Session-State; the full routing suite passes.
> Historical alias T078 (superseded by T082; not a current task): Resolve full-suite and dependency/audit failures, then complete the pinned ordered acceptance sequence in `docs/development/testing.md` and record its evidence in `docs/interop/F12-acceptance.md` per SC-005, plan: acceptance, and Constitution XI (partial).
- [X] T079 Verify `incoming_maxlen` boundary and binary-decoding behavior in `test/transport/opendsc_service_listener_SUITE.erl` and `test/transport/opendsc_sctp_transport_tests.erl` across supported TLS and IPv6 paths, or record explicit environment blockers per plan: resource hardening (partial). IPv4 and IPv6 SCTP integration cases verify 516-byte rejection, 512-byte acceptance, and binary capability values. TLS remains unsupported by the production service/configuration (`transport` is limited to TCP/SCTP); the separate TLS spike cannot exercise `incoming_maxlen`.

## Phase 17: Convergence

- [X] T080 CRITICAL Run local synthetic-peer S6a/S6d proxy, screening-rejection, and validation-rejection exchanges in `test/routing/opendsc_routing_SUITE.erl` and record results in `docs/interop/F12-acceptance.md` per FR-011, SC-007, and Constitution XVII.
  2026-11-23: complete pinned focused run passed 9/9 cases, including
  `same_id_retry`, and the full routing suite passed 52/52. The earlier
  complete-suite attempt produced 24 passed,
  3 failed and 25 SCTP-skipped cases on pinned OTP 29.1.2. Failures are
  actorless runtime mutation, `same_id_retry` process status, and invalid
  AVP route matches. The first and third were repaired and pass independently;
  `same_id_retry` still fails before the retry body at an invalid disposable
  child primary fixture (`enoent`) and does not establish T080 acceptance.
- [X] T081 Establish trusted context for AIR immediate-use and RAT-specific conditional validation in `src/diameter/opendsc_diameter_cb.erl` and `specs/012-s6a-proxy-screening/research.md`; implement only standards-verified predicates in `src/diameter/opendsc_s6a_validation.erl` and add valid/invalid no-forward tests in `test/diameter/opendsc_s6a_validation_tests.erl` per FR-005, US3/AC2-4, and SC-003 (partial).
  2026-11-23: trusted peer `s6a_node_type` and partner `origin_node_types`
  context is already consumed by `opendsc_diameter_cb:request_node_type/3`;
  `opendsc_s6a_validation_tests` now verifies known/unknown node context and
  defined/unlisted RAT-Type values. The focused validator module passes 58/58
  on pinned OTP 29.1.2. Remaining contextual predicates stay open only if a
  standards source does not establish applicability.
- [ ] T082 Run and record the ordered pinned-OTP nightly report from `docs/development/testing.md`, including `rebar3 eunit --cover` and `rebar3 ct --cover` in one `REBAR_BASE_DIR`, the observed combined coverage against the 80% nightly target, and all dependency/tool-audit outcomes in `docs/interop/F12-acceptance.md` per SC-005 and Constitution XI. Keep failures and blocked steps explicit; this report-only task does not block Build completion. Pinned routing evidence passes 52/52 and the S6a validator passes 58/58. The final fresh EUnit run has 24 remaining failures and the dependency/audit clean-worktree prerequisite remains blocked; no 80% pass or clean ordered acceptance is claimed.
  2026-11-23 implementation check: pinned OTP/rebar formatting, compile,
  xref and release pass. Dialyzer is blocked by 24 warnings, including stale
  F10 migration branches and unrelated generated SLg/SLh dictionaries.
  Dependency/tool-audit and full one-base coverage acceptance remain open.

## Current execution and closure map (2026-11-24)

Finalizing F12 includes remaining scoped-default/name/semantic work, product
regressions, documentation reconciliation and evidence recording. It does not
include F14 topology hiding, a new TLS transport, a throughput target or new
CI enforcement. The immediate symmetric-default implementation request is
limited to T084-T086; the other tasks remain separately owned open work.

| Existing tasks | Current closure criterion and owner |
|---|---|
| T039/T044/T051/T054/T058/T069/T076 | Alias the remaining semantics under T088. The standards reviewer must resolve or explicitly retain each verification-register row; the implementation author supplies applicable valid/invalid/wire proof. No alias closes from a neighboring test. |
| T045 | Completed RAT-Type/QCI membership evidence; do not require its removed exemptions again in T054/T058. RAT applicability is separate V003/V010 work. |
| T062/T081 | Completed narrow session/context cases only; neither closes the full conditional audit or AIR immediate-use V002. |
| T064/T071 | Eight command-pair proxy forwarding evidence; not all predicate/relay coverage. T088 closes remaining affected command/role cases. |
| T038/T042/T049/T055/T059/T065/T072/T078/T082 | T038/T042/T049/T055/T059/T065/T072/T078 are non-actionable historical aliases; T082 is the sole canonical nightly report. Record the fresh ordered report and one-base coverage outcome there; a failed/blocked report remains visible but does not block Build merging. |
| T040/T046 and T041/T048/T053/T056/T060/T061/T068/T075/T080 | Preserve dated malformed-input/local synthetic checkpoints. New behavior still needs its own current no-forward/liveness regression evidence. |
| T066/T073/T079 | Recorded TCP/SCTP/IPv6 boundary evidence and explicit unsupported production TLS status; never interpret a skip or TLS prototype as production verification. |

The implementation author records case selectors and outcomes, the standards
reviewer signs clause/applicability decisions, the acceptance runner records
each phase checkpoint, and the maintainer reviews phase disposition.
Record identities when work occurs. At each convergence checkpoint, state
which narrow criteria passed and which aliases/standards/transport/report
items remain open. The 2026-11-16 81.58% checkpoint cannot close a fresh
2026-11-24 full-run task.

### Requirements reconciliation and remaining work

- [X] T083 Review the 40 custom requirements-quality criteria in `specs/012-s6a-proxy-screening/checklists/open-tasks.md`; reconcile `spec.md`, `plan.md`, `data-model.md`, `contracts/`, `quickstart.md`, `research.md` and `docs/interop/F12-acceptance.md`. Record the maintainer's route-target definition and distinguish checked requirements from unfinished implementation/nightly work. No runtime or acceptance pass is claimed.
- [X] T084 Add test-first screening/default and snapshot cases in `test/diameter/opendsc_screening_tests.erl` and `test/config/opendsc_config_snapshot_tests.erl`: empty-partner equal finite sets, inbound-connected route targets, disabled/missing targets, unequal/empty sets, any default route, mixed-case exact/suffix mismatch, nonempty-partner isolation, inferred/explicit allow-all and explicit `enforce`.
- [X] T085 After T084, implement FR-012 topology-default and `screening_mode` validation/compilation in `src/config/opendsc_config_schema.erl`, `src/diameter/opendsc_screening.erl` and `src/opendsc_config.erl`. Compile from one peers/routes generation; count enabled route targets regardless of connection direction, bound both realm scopes, preserve explicit enforcement and reject invalid/empty allow-all scopes. Include any required snapshot/state conversion and upgrade-class declaration.
- [X] T086 After T085, integrate the default with ingress, initial selection and every retry in `src/diameter/opendsc_diameter_cb.erl`; add real loopback cases in `test/routing/opendsc_routing_SUITE.erl`. Prove same-realm AIR/ULR relay via inbound-connected targets, no forwarding for forbidden candidates or malformed input, no bypass of capabilities/loops, current-authority failure denial, and coherent apply/rollback/LKG behavior. Record a focused checkpoint; do not complete wider F12 acceptance aliases.
  2026-11-24: Copilot implemented T084-T086 after reproducing seven missing
  default/mode regressions. The final focused EUnit run passes 96/97; the
  remaining shipped-config test reads the preserved malformed user JSON.
  The screening property covers 1,000 generated checks across inferred,
  enforce and allow-all modes. Routing passes 58/58, including all three
  new cases over TCP and SCTP; 14 Cx/Sh/S13 denial/revocation regressions
  pass after restrictive fixtures explicitly select `enforce`. Audited
  apply/rollback/export/LKG and REST/native/CLI mode persistence pass.
  Upgrade class is rolling restart; no gen_server/ETS state keys or durable
  schema version change. `docs/interop/F12-acceptance.md` records the scoped
  code identity and all broad-run failures/skips. T089, T099 and the wider
  historical aliases remain open; no complete Build/nightly acceptance is
  claimed.
### User Story 2 follow-up: named policy values

- [X] T087 [US2] Implement FR-013 Application-Id/command-code normalization in `src/config/opendsc_config_schema.erl`: accept unsigned numbers, decimal strings and case-insensitive registered application/dictionary command names; bound name and decimal-string inputs to 1024 bytes; resolve commands uniquely in application context; preserve numeric code-only meaning; reject unknown or ambiguous names. Test Release 19 ULR=316, CLR=317, AIR=318, IDR=319, DSR=320, PUR=321, RSR=322 and NOR=323 (request and answer share the code), plus boundary/resolution/rejection cases in `test/config/opendsc_config_schema_tests.erl`. This is separate from T084-T086. Verified schema/snapshot EUnit: 89/89 passed; the added 1024/1025-byte boundary cases pass in the schema module (72/72).

### User Story 3 follow-up: standards validation

- [ ] T088 [US3] Complete the current research verification register's conditional audit in `specs/012-s6a-proxy-screening/research.md` and affected command/role tests in `src/diameter/opendsc_s6a_validation.erl`, `test/diameter/opendsc_s6a_validation_tests.erl` and `test/routing/opendsc_routing_SUITE.erl` under FR-005. For each predicate record source clause/release, grouped path, trusted/observable inputs, all permitted/prohibited alternatives, exact result/Failed-AVP rules and decoded/live-wire no-forward/no-retry evidence. Keep unresolved applicability visibly open; do not infer AIR intent, RAT or subscriber history. Review the whole reachable closure, not only listed representative gaps.

### Cross-cutting focused checkpoint before peer-mode extension

- [ ] T089 After T087 and T088, run focused configuration-schema, conditional-validation and routing regressions; record selectors, versions and outcomes in `docs/interop/F12-acceptance.md`. This is an interim F12 checkpoint, not final Build completion; T099 runs the pinned fast tier after all remaining implementation tasks.

## Phase 18: User Story 3 - Peer-Scoped Validation Mode (Priority: P1)

**Goal**: Preserve strict validation by default while allowing a peer-scoped
non-strict interoperability exception for safely decoded S6a/S6d application
validator findings, without bypassing other safety controls.

**Independent Test**: From two synthetic peers with different modes, send the
same validator-rejected request and correlated answer; verify strict rejection
versus warning-and-forward, peer isolation, undecodable-message denial,
screening/admission/routing enforcement, no retry and exactly-once completion.

- [X] T090 [P] [US3] Add peer `validation_mode` configuration tests in `test/config/opendsc_config_schema_tests.erl`, `test/config/opendsc_config_SUITE.erl` and `test/config/opendsc_config_snapshot_tests.erl`: the allowed values are exactly `"strict"` and `"non_strict"`; omission means `"strict"`. Cover invalid values, persistence, snapshot, apply and rollback; omitted mode and explicit `strict` must compile identically. Do not add migration cases for unsupported pre-release formats. Verified on pinned OTP 29.1.2: `rebar3 eunit --module=opendsc_config_schema_tests,opendsc_config_snapshot_tests` (92/92) and `rebar3 ct --suite=test/config/opendsc_config_SUITE --case=peer_validation_mode_apply_rollback` plus `--case=schema1_fresh_restart` (1/1 each).
- [X] T091 [P] [US3] Add loopback request/answer disposition, per-peer isolation, malformed-decode denial, no-retry, event-safety and exactly-once regressions for both modes in `test/routing/opendsc_routing_SUITE.erl` and `test/logging/opendsc_log_tests.erl`. Assert non-strict only tolerates safely decoded application-validator findings and never bypasses admission, screening, routing or loop checks. Verified: `rebar3 ct --suite=test/routing/opendsc_routing_SUITE --case=malformed_s6a_live_inputs,malformed_s6a_answer_no_retry,validation_mode_non_strict_request,validation_mode_non_strict_answer` (4/4) and the event/config EUnit selection (121/121).
- [X] T092 [US3] After T090 and in accordance with F10 T128's unsupported-format rejection, implement peer-level `validation_mode` validation and compilation in `src/config/opendsc_config_schema.erl` and `src/opendsc_config.erl`: allowed values are exactly `"strict"` and `"non_strict"`; omission means `"strict"`. Retain the warm classification for peer-mode changes; update `src/config/opendsc_config_store.erl` only for persistence/canonicalization required by the supported F12 document format. Do not migrate or rewrite unsupported pre-release formats. Preserve atomic publication, rollback, in-flight generation pinning and upgrade safety. Verified: mode changes produce a new peer revision and warm remove/add plan; config apply/export/rollback/restart CT cases pass. Existing generic config publication and store projection already carry the peer field, so no extra state conversion or store special case is required.
- [X] T093 [US3] After T091 and T092, apply the captured ingress peer's mode to decoded S6a/S6d request and correlated-answer validation in `src/diameter/opendsc_diameter_cb.erl`; add an allowlisted `diameter.validation.tolerated` event in `src/logging/opendsc_log_events.erl`. Keep decode failures, uncorrelated/late answers and all non-validation guards unchanged; emit only safe peer, direction/stage and AVP identifiers, never AVP values or payload. Verified by strict/non-strict request and answer loopbacks, undecodable-message rejection, peer-isolation assertions, event privacy tests, and generated catalogue check.

## Phase 19: Polish and Cross-Cutting Verification

- [X] T094 After T093, update the implementation status and add the peer validation-mode release note in `README.md` and `CHANGELOG.md`; reconcile the implemented warm configuration behavior in `docs/configuration.md` and record the actual upgrade class without claiming full F12 acceptance. Aligned the README/project-plan status; `escript scripts/check_readme.escript --check` passes.
- [X] T095 After T090-T094, rerun focused schema, validation, routing and logging tests; record selectors and outcomes in `docs/interop/F12-acceptance.md` without converting planned work into a pass or changing unrelated evidence. Verified 179/179 selected EUnit tests, 4/4 routing CT cases and 2/2 configuration CT cases on pinned OTP 29.1.2/rebar3 3.28.0; T099 remains the final pinned Build fast tier.

### User Story 2 follow-up: native and management name presentation

- [X] T096 [P] [US2] Reconcile FR-013 and the F15 boundary in `specs/012-s6a-proxy-screening/spec.md`, `specs/012-s6a-proxy-screening/plan.md`, `specs/012-s6a-proxy-screening/contracts/configuration.md`, `specs/012-s6a-proxy-screening/data-model.md`, `docs/increments/F12.md`, `specs/015-management-api-cli/contracts/operations.md` and `specs/015-management-api-cli/contracts/cli.md`: F12 owns numeric normalization and name presentation, while F15 retains existing endpoint, authentication, authorization and audit ownership; add no endpoint or writer.
- [X] T097 [P] [US2] Add regressions in `test/config/opendsc_config_snapshot_tests.erl` and `management/test/native_configuration_resources_test.exs` proving native export and existing `GET /v1/configuration/versions/{version}` / `config view VERSION` reads present unambiguous registered application aliases and scoped dictionary command names, keep colliding aliases numeric, preserve unknown IDs and legacy unscoped numeric commands, round-trip to unchanged numeric snapshot/history identities, and do not rewrite stored history or digests. Verified snapshot EUnit 21/21 and the two tagged management REST/CLI tests; evidence recorded in `docs/interop/F12-acceptance.md`.
- [X] T098 [US2] After T087, T096 and T097, complete FR-013 presentation through `opendsc_config_schema:present_names/2` and `opendsc_config:export/1` in `src/config/opendsc_config_schema.erl` and `src/opendsc_config.erl`; keep `management/lib/opendsc_management/configuration.ex` and the existing CLI as consumers of the same native export, preserving F15's current API/RBAC/audit path and presentation-only digest semantics. Existing native export presentation was verified end-to-end through REST and `config view VERSION`; no management writer or endpoint changes were needed.

### Final Build verification

- [ ] T099 After T087-T098, run and record the pinned Build fast tier from `docs/development/testing.md`, including product EUnit/CT and management format/compile/test checks. Require affected F7/F10 regressions to pass, preserve unrelated work and report required transport evidence that could not be exercised. This is the final Build merge gate, not a claim that the report-only T082 nightly task or F10-wide acceptance passed.

T082 remains the canonical report-only nightly full-run task during Build. Its
runner uses the existing ordered sequence and checkpoint format in plan.md:
exact commands, versions, release path/digest/inventory, one fresh coverage
base and numerator/denominator, generated-only exclusions, explicit failures,
skips and not-reached steps. Clean-source tooling prerequisites use a reviewed
isolated candidate or remain blocked; do not clean unrelated dirty work.
No new scanner, CI job or future-phase enforcement is introduced here.

T090-T095 define the selected peer-level validation-mode extension. T090 and
T091 are independent test-first tasks; T092 follows configuration tests and
T093 follows the wire tests and configuration implementation. T094 is the
documentation follow-up; T095 is focused verification. T089 is an interim
focused checkpoint, and T099 is the final pinned Build fast-tier gate after
the name-presentation tasks.

## Phase 20: Convergence

- [ ] T100 Obtain and record standards-reviewer dispositions for every open V001-V010 predicate in `specs/012-s6a-proxy-screening/research.md`; complete the remaining reachable conditional/value-rule audit and affected command/role decoded and live-wire evidence only where sources establish applicability. Preserve unresolved trusted-context inputs and owners without inferring AIR intent, RAT context or subscriber history per FR-005, US3/AC4 and SC-003 (partial). Reviewer direction recorded 2026-11-25: when an open predicate's applicability cannot be established from the request and trusted context, accept and log a payload-free exception; do not infer missing context. V001 unknown sender type is specifically accept-and-log. Obtain reviewer direction before adding a rejection solely for an open point.
- [ ] T101 After T100, run focused schema, conditional-validation and routing regressions; record selectors, versions and outcomes in `docs/interop/F12-acceptance.md` per T089 and SC-003 (missing).
- [ ] T102 After T100-T101, complete and record the pinned Build fast tier, including product EUnit/CT, management format/compile/test and affected F7/F10 regressions. Resolve failures or report them without claiming completion per SC-008 and Constitution XI (partial).
- [ ] T103 Resume the ordered, report-only nightly sequence in one fresh coverage base; record coverage and every release, dependency/audit, catalogue, README and ExDoc outcome or blocked stage in `docs/interop/F12-acceptance.md` per the plan evidence contract and Constitution XI (partial).

## Phase 21: Convergence

- [ ] T104 Resolve the remaining standards-reviewer dispositions and conditional/value-rule closure carried forward from T088 and T100: classify every V001-V010 predicate with its source clause, trusted context, disposition for unavailable inputs, and affected command/role evidence; implement only substantiated rules per FR-005, US3/AC4 and SC-003 (partial).
- [ ] T105 After T104, run focused schema, conditional-validation and routing regressions and record selectors, versions and outcomes in `docs/interop/F12-acceptance.md` per T089, T101 and SC-003 (missing).
- [ ] T106 After T104-T105, complete and record the pinned Build fast tier, including product EUnit/CT, management format/compile/test and affected F7/F10 regressions per T099, T102, SC-008 and Constitution XI (partial).
- [ ] T107 Complete the report-only nightly sequence in one fresh coverage base, recording the coverage result and each release, dependency/audit, catalogue, README and ExDoc outcome or blocker in `docs/interop/F12-acceptance.md` per T082, T103 and the plan evidence contract (partial).

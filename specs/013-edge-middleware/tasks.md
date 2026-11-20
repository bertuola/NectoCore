# Tasks: Edge Middleware with In-Node Backends

**Input**: Design documents from `/specs/013-edge-middleware/`

**Prerequisites**: `plan.md`, `spec.md`, `research.md`, `data-model.md`,
`contracts/`, and `quickstart.md`.

**Tests**: Test-first implementation is required by the F13 specification and
OpenDSC constitution. Write each focused test before its behavior and confirm
it fails for the expected reason.

**Organization**: Tasks are grouped by user story after shared schema and
storage foundations. Story dependencies are explicit below.

## Phase 1: Setup

**Purpose**: Verify the pinned project toolchain and test registration.

- [X] T001 Verify OTP 29.1.2 and rebar3 3.28.0 pins in `.tool-versions` and `config/tooling.lock`, and preserve non-overlapping test source and Common Test directory registration in `rebar.config`.

---

## Phase 2: Foundational Configuration and State

**Purpose**: Extend F10 configuration and establish the state boundary used
by all backend stories.

- [X] T002 [P] Add schema-4 migration and validation tests in `test/config/opendsc_config_schema_tests.erl` and backup compatibility tests in `test/lifecycle/opendsc_backup_tests.erl`; schemas 1-3 must migrate with an empty backend list, legacy peers must default to the primary local identity, history bytes/digests must remain unchanged, and invalid backend or peer-identity conflicts must reject the whole candidate.
- [X] T003 [P] Add storage behavior and ETS implementation tests in `test/diameter/opendsc_state_store_tests.erl`; verify atomic create/read/update/delete, concurrent claims, restart volatility, and that callers cannot access a table identifier.
- [X] T004 Implement the synchronous shared storage behavior and owner-controlled ETS implementation in `src/state/opendsc_state_store.erl` and `src/state/opendsc_state_store_ets.erl`; expose no ETS table identifiers.
- [X] T005 Implement schema-4 backend and peer-identity validation in `src/config/opendsc_config_schema.erl`, `src/opendsc_config.erl`, `src/config/opendsc_config_store.erl`, and `src/lifecycle/opendsc_backup.erl`; resolve module names only to existing atoms, default omitted legacy peer identities to the primary identity, reject conflicting identity/Application-Id ownership atomically, keep backend module/identity/application changes cold and deadline/duplicate/alarm settings hot, and test warm peer changes versus cold identity changes.
- [X] T006 Supervise and initialize the storage owner in `src/opendsc_sup.erl`; verify restart ordering and lifecycle shutdown in `test/governance/opendsc_sup_tests.erl`.

**Checkpoint**: Schemas 1-3 migrate without rewriting historical bytes,
invalid schema-4 candidates are rejected atomically, and shared storage
operations are covered.

---

## Phase 3: User Story 1 - Serve Hosted Applications (Priority: P1)

**Goal**: Advertise configured applications under a hosted identity and
deliver permitted local requests through the shared edge pipeline.

**Independent Test**: A loopback MME observes the hosted Application-Id in
capabilities exchange; an allowed ULR reaches only its configured backend
after admission, screening and validation. If F26 overload control is
available, local delivery honors its decision. An unknown IMSI receives
Experimental-Result 5001/Vendor-Id 10415, and rejected traffic never reaches
a backend.

- [X] T007 [P] [US1] Add loopback tests for hosted capabilities, local-identity selection, admission/screening/validation ordering, unmatched-application rejection, ULR/AIR delivery, and the unknown-IMSI Experimental-Result 5001/Vendor-Id 10415 response in `test/diameter/opendsc_backend_SUITE.erl`; verify F26 overload decisions only when that feature is present, without implementing overload control in F13.
- [X] T008 [P] [US1] Add startup validation tests for an available behavior module, an unknown configured module, a module missing `handle_request/3`, and a module that does not declare `opendsc_backend` in `test/diameter/opendsc_backend_tests.erl`.
- [X] T009 [US1] Define and document the `opendsc_backend` behavior and result types in `src/diameter/opendsc_backend.erl`; specify OTP map-format messages as `[MessageName | AvpMap]`, grouped AVPs in the same form, and no compile-time dependency on backend applications.
- [X] T010 [US1] Create the synthetic HSS as a separate test-only OTP application in `test_apps/opendsc_test_hss/src/` with its own `rebar.config`; keep it outside the root `test/` tree so its app metadata is not copied into the root test build; add `scripts/build_test_hss.sh` to compile it separately from the root application, invoke that script from the test-profile Common Test pre-hook in `rebar.config`, and have suite setup add the compiled application to the code path and start/stop it. Do not add its source directory to core `extra_src_dirs`. Implement ULR/AIR/CLR behavior and return `{experimental_result, 10415, 5001}` for unknown IMSI without real subscriber data.
- [X] T011 [US1] Implement one Diameter service per hosted identity, identity-qualified listener/peer ownership, and startup-time module/application/behavior validation in `src/diameter/opendsc_service.erl`; advertise only configured applications and fail visibly with cleanup when setup or backend validation fails.
- [X] T012 [US1] Route locally addressed requests to the configured identity/Application-Id backend only after the existing common edge pipeline in `src/diameter/opendsc_diameter_cb.erl`; preserve existing relay and proxy paths unchanged.

**Checkpoint**: The synthetic HSS runs as a separate OTP application; hosted
applications are advertised under the right identity, and only permitted
requests reach their configured backend.

---

## Phase 4: User Story 2 - Return Backend Answers and Errors (Priority: P1)

**Goal**: Construct valid answers for backend outcomes and safely handle
backend crashes, invalid results, and deadlines.

**Independent Test**: Verify complete-message, base Result-Code, and
Experimental-Result answers plus 5012 crash and 3004 timeout outcomes; no
request is completed more than once.

- [X] T013 [P] [US2] Add tests for complete answers, base Result-Code, Experimental-Result 5001/Vendor-Id 10415, malformed or mismatched answers, backend crash, deadline expiry, late results, and crash/timeout races in `test/diameter/opendsc_backend_tests.erl` and `test/diameter/opendsc_backend_SUITE.erl`.
- [X] T014 [US2] Implement monitored backend invocation, configured-deadline enforcement, dictionary answer validation, Result-Code and Experimental-Result construction, 5012/3004 mapping, and exactly-once completion in `src/diameter/opendsc_backend_dispatch.erl`.
- [X] T015 [US2] Integrate dispatch completion and late-result rejection into `src/diameter/opendsc_diameter_cb.erl`; return OTP-supported reply forms while leaving codec, peer FSM, transport, and transaction correlation to OTP Diameter.

**Checkpoint**: Backend results cannot emit a success-shaped fallback; crash
and deadline failures produce the specified answer exactly once.

---

## Phase 5: User Story 4 - Handle Duplicates in Middleware (Priority: P1)

**Goal**: Coalesce in-flight and completed duplicates only for middleware
bindings while bounding memory and preserving relay/proxy behavior.

**Independent Test**: Matching requests invoke the backend once and share the
same outcome; expiry, eviction, all-in-flight capacity, disabled policy, and
restart behave as specified without suppressing relay/proxy duplicates.

- [X] T016 [P] [US4] Add atomic-claim, in-flight join, completed-answer, expiry, oldest-completed eviction, 10,000-record global capacity, and all-in-flight rejection tests in `test/diameter/opendsc_backend_store_tests.erl`.
- [X] T017 [P] [US4] Add wire-level tests in `test/diameter/opendsc_backend_SUITE.erl` for either T-flag value, disabled middleware handling, and restart-as-new; send two concurrent test-HSS ULRs with the same Origin-Host and End-to-End Identifier and assert exactly one backend invocation and identical answers. Verify relay duplicates in `test/routing/opendsc_routing_SUITE.erl` `concurrent/1` and proxy duplicates in `proxy_optional_drmp_removal/1`.
- [X] T018 [US4] Implement the volatile duplicate-store API over `opendsc_state_store` in `src/diameter/opendsc_backend_store.erl`; count in-flight and completed records against the 10,000 global limit, evict only the oldest completed record, and return store-full if all records are in flight.
- [X] T019 [US4] Integrate atomic duplicate claims, waiter fan-out, answer caching, and expiry with backend dispatch in `src/diameter/opendsc_diameter_cb.erl`; do not deduplicate relay/proxy requests or evict an in-flight key.

**Checkpoint**: Middleware duplicates are bounded and exactly-once; relay
and proxy behavior remains forwarding-only.

---

## Phase 6: User Story 3 - Originate Network Requests (Priority: P2)

**Goal**: Let a backend originate requests with the hosted local identity and
use existing route, peer eligibility, failover, and answer handling.

**Independent Test**: The test HSS originates CLR to the test MME using the
hosted identity and receives its answer; an ineligible or missing route
returns an explicit error.

- [X] T020 [P] [US3] Add public request API tests for identity/application/command validation, successful CLR, same-identity peer selection, and no-route/timeout errors in `test/diameter/opendsc_backend_SUITE.erl`.
- [X] T021 [US3] Implement documented `opendsc:request/5` argument/result types and explicit validation failures in `src/opendsc.erl`; select the hosted Diameter service by local identity and reject unsupported application aliases or commands.
- [X] T022 [US3] Route backend-originated requests through `diameter:call/4` and existing route/eligibility logic in `src/diameter/opendsc_diameter_cb.erl`; filter candidates to the same local identity and preserve configured retry semantics.

**Checkpoint**: Backend-originated requests use the same routing path without
claiming success when no eligible peer completes the call.

---

## Phase 7: Polish and Cross-Cutting Acceptance

**Purpose**: Deliver alarm/event observability, architecture records,
documentation, and feature-wide validation.

- [X] T023 [P] Add tests for the per-backend rolling 60-second failure/timeout window, raise at 5, clear below 2, repeated threshold crossings, alarm-transition logging, and payload-free fields in `test/alarms/core/opendsc_backend_health_tests.erl` and `test/alarms/core/opendsc_alarm_defs_tests.erl`.
- [X] T024 [P] Add runtime event tests for delivery, answer, failure, timeout, in-flight join, stored replay, eviction, store-full rejection, and outbound request in `test/diameter/opendsc_backend_SUITE.erl`, `test/diameter/opendsc_backend_store_tests.erl`, and `test/logging/opendsc_catalogue_tests.erl`; assert subscriber values, AVPs, and payloads are absent.
- [X] T025 Implement the supervised per-backend rolling failure-rate monitor and `backend_failing` alarm transitions in `src/diameter/opendsc_backend_health.erl`, `src/alarms/opendsc_alarm_defs.erl`, `src/opendsc_sup.erl`, `src/diameter/opendsc_diameter_cb.erl`, and `src/config/opendsc_config_schema.erl`; use hot per-backend raise/clear/window settings defaulting to 5/2/60000 ms.
- [X] T026 Add allowlisted backend event definitions and emit them from delivery, answer/failure/deadline, duplicate, store-capacity, and outbound-request paths in `src/logging/opendsc_log_events.erl`, `src/diameter/opendsc_diameter_cb.erl`, `src/diameter/opendsc_backend_store.erl`, and `src/opendsc.erl`; include only bounded configured identifiers and outcome categories.
- [X] T027 [P] Record the one-service-per-hosted-identity and release-level backend-application decision in `docs/adr/0015-f13-hosted-identities.md`, including identity-qualified transports, startup validation, and rejected alternatives.
- [X] T028 [P] Update public backend/API/configuration docs, architecture, threat model, README capabilities/status, increment status, and changelog in `docs/backends.md`, `docs/development/behaviours.md`, `docs/configuration.md`, `docs/development/architecture.md`, `docs/security/threat-model.md`, `docs/project-plan.md`, `docs/increments/F13.md`, `README.md`, and `CHANGELOG.md`; do not claim F13 accepted before its gates pass.
- [X] T029 Register new public docs and examples in `rebar.config` and `test/fixtures/documentation-inventory.config`; regenerate event/alarm catalogues with `scripts/gen_catalogues.escript` and verify `--check`.
- [X] T030 Verify F13 with local synthetic/loopback Diameter peers; run targeted EUnit/CT, formatting, compile, xref, Dialyzer, and the ordered acceptance sequence in `docs/development/testing.md`, then record exact local outcomes in `specs/013-edge-middleware/quickstart.md` (verification complete: targeted F13 EUnit and backend loopback CT pass; full-suite and dependency-audit blockers are recorded, not claimed as acceptance).

---

## Dependencies and Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: Confirms pinned toolchain and test registration; no
  implementation dependency.
- **Foundational (Phase 2)**: Blocks all user stories because they depend on
  schema-4 backend configuration and the storage ownership boundary.
- **User Story 1 (Phase 3)**: Starts after Phase 2; establishes hosted
  identities, backend validation, and local delivery.
- **User Story 2 (Phase 4)**: Depends on US1's backend behavior and dispatch.
- **User Story 4 (Phase 5)**: Depends on US2's exactly-once completion and
  Phase 2 storage foundation.
- **User Story 3 (Phase 6)**: Depends on US1's identity-scoped service and the
  existing routing path; follows the P1 middleware stories.
- **Polish (Phase 7)**: Depends on all four stories.

### Parallel Opportunities

- T002 and T003 can run in parallel because they edit different test modules.
- T004 and T005 can run in parallel after their tests pass because storage and
  configuration code touch separate modules.
- T007 and T008 can run in parallel because they cover loopback behavior and
  module validation in different test files.
- T016 and T017 can run in parallel because they cover store and wire behavior
  in different test files.
- T023 and T024 can run in parallel because alarm and event tests use separate
  modules.
- T027 and T028 can run in parallel because the ADR is independent of the
  public documentation updates.
- Tasks touching `src/diameter/opendsc_diameter_cb.erl`,
  `test/diameter/opendsc_backend_SUITE.erl`, configuration schema, alarm
  definitions, or event catalogues are sequential where their phases overlap.

### User Story Dependencies

- **US1 (P1)**: Starts after foundational configuration/storage. It has no
  dependency on later stories.
- **US2 (P1)**: Depends on US1's callback and local-dispatch contract.
- **US4 (P1)**: Depends on US2's single-completion outcomes and shared storage.
- **US3 (P2)**: Depends on US1's hosted service and identity-qualified routing;
  it follows the P1 middleware stories.

## Independent Test Criteria

| Story | Independent evidence |
|---|---|
| US1 | Hosted identity advertises configured apps; permitted ULR/AIR reaches only its backend after the shared edge; unknown IMSI returns Experimental-Result 5001/Vendor-Id 10415; rejected requests never reach a backend. |
| US2 | Complete-message, Result-Code, and Experimental-Result answers validate; crash/deadline map to 5012/3004 exactly once; malformed or late answers cannot complete the request. |
| US4 | Same-key requests join/cache across either T-flag; expiry, restart, eviction, full-store rejection, and disabled policy work; relay/proxy duplicates remain unsuppressed. |
| US3 | Backend-originated CLR uses its configured identity and normal routing; answer returns; missing route and timeout return errors. |

## Implementation Strategy

### MVP First

Complete Phase 1 and 2, then US1: hosted identity/application advertisement
and the separate test HSS backend. Validate an allowed request reaches the
right backend, the unknown-IMSI error is encoded correctly, and rejected
traffic does not reach a backend. Continue with US2 and US4 before US3
because answer and duplicate correctness guard inbound service behavior.

### Incremental Delivery

Complete each story's tests before its implementation and validate its
checkpoint before moving on. Keep existing F6 relay/proxy integration tests
green after every callback change. Finish with local synthetic/loopback
verification and the ordered acceptance sequence; independent-stack
interoperability is optional.

## Notes

- Every task uses the required checkbox, sequential ID, optional parallel
  marker, user-story label where applicable, and exact file path(s).
- `[P]` marks only tasks that can proceed independently without editing the
  same files or depending on incomplete work.
- New test application sources must be registered separately without
  overlapping existing `extra_src_dirs`.
- OTP Diameter owns base protocol framing, peer FSMs, codec, correlation, and
  per-attempt timers; F13 must not reimplement those responsibilities.

## Phase 8: Convergence

- [X] T031 Generalize configured application support across startup validation, hosted service capabilities, answer validation and `opendsc:request/5`; add a synthetic non-S6a application test per FR-001–FR-005 and the backend/API contract (partial).
- [X] T032 Rerun full EUnit and CT after the schema-4 migration fix, correct the in-scope migration expectations, and record verified pre-existing full-suite blockers with evidence in `quickstart.md` per plan: ordered acceptance sequence (complete; F13 config, diameter, routing and transport suites pass; unrelated peer shutdown, alarm cleanup and dependency-inventory blockers remain).
- [X] T033 Add focused tests for uncovered handwritten-core paths until combined coverage meets 80%, preserving coverage exclusions and recording the result per plan: coverage gate (latest `rebar3 cover --min_coverage=80` passes at 81% rounded; prior exact result 81.44%, 9217/11318 executable lines).
- [ ] T034 Determine the provenance of `_build/default/lib/src` without deleting unverified artifacts and make dependency checks/audits pass per plan: dependency audit gate (partial). The OTP source archive is optional and available; its SHA-256 matches `config/tooling.lock`. A default dependency check retried with the archive failed early because `_build/default/lib/src` is an unexpected package directory containing an inaccessible file owned by UID 100000.

## Phase 9: Convergence

- [X] T035 Restore the expected malformed S6a answer failure response in `src/diameter/opendsc_diameter_cb.erl` and verify `malformed_s6a_answer_no_retry` returns 5012 rather than the downstream 3004 per plan: preserve relay/error behavior (partial).
- [X] T036 Resolve the `avp_selection`, timeout, result-code, and connection failover failures in `test/routing/opendsc_routing_SUITE.erl`, including SCTP variants, and verify the full routing suite per plan: preserve F6 routing/failover (partial).
- [ ] T037 Resolve the `_build/default/lib/src` inventory; pass dependency checks/audits and record exact results in `specs/013-edge-middleware/quickstart.md` per plan: ordered acceptance sequence (partial). The optional OTP source archive is available and hash-verified; it is no longer an acceptance blocker.

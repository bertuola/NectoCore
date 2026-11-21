# Tasks: Gy/Ro Online Charging

**Input**: [specification](spec.md), [plan](plan.md), [research](research.md),
[data model](data-model.md), [protocol contract](contracts/protocol-and-operations.md)
and [quickstart](quickstart.md).

**Status: Draft, blocked for implementation.** The post-design gate in
[plan.md](plan.md#constitution-check) has not passed. The STR destination
policy remains provisional and the outstanding standards question is not
waived. Do not start product implementation or claim F23 readiness until
T001 is complete and the plan's gate is re-evaluated. The tasks below are
planning preparation, not authorization to assume an RFC interpretation.

Tasks marked [P] can run in parallel only after their prerequisites are
complete and when they touch distinct files. Write the specified tests first;
demonstrate the relevant failure before implementing the behavior. All
synthetic identities and charging data must remain non-sensitive.

## Phase 1: Setup

- [ ] T001 Resolve the open Session-Binding applicability and RFC 6733 STR destination interpretation through authoritative clarification, reconcile the selected policy in `specs/023-gy-ro-online-charging/research.md` and `specs/023-gy-ro-online-charging/contracts/protocol-and-operations.md`, and re-evaluate the post-design constitution gate in `specs/023-gy-ro-online-charging/plan.md`; do not mark this complete solely from synthetic tests.
- [ ] T002 Review CCR/CCA, RAR/RAA and STR/STA commands and all required AVP codes, flags, types, vendor IDs, grouped paths, cardinalities and conditions against RFC 8506 and TS 32.299 V19.0.0; record compatibility and remaining questions in `specs/023-gy-ro-online-charging/research.md`.
- [ ] T003 Verify FR-023's 3002 result for refused named alternate OCS requests against RFC 6733, RFC 8506 and the Gy/Ro profile in `specs/023-gy-ro-online-charging/research.md`; reconcile `specs/023-gy-ro-online-charging/spec.md` and `specs/023-gy-ro-online-charging/contracts/protocol-and-operations.md` with the verified result, and re-evaluate the plan's constitution gate without assuming an unresolved interpretation.

## Phase 2: Foundational prerequisites

**Gate**: T001, T002 and T003 must be complete and the post-design gate must
pass before this phase or any story implementation begins. The tests in each
test/implementation pair precede their corresponding code.

- [ ] T004 [P] Add dictionary encoding and decoding tests for CCR/CCA, event CCR, RAR/RAA, STR/STA, invalid AVPs, inherited grouped paths and effective vendor IDs in `test/diameter/opendsc_charging_dictionary_tests.erl`.
- [ ] T005 Define reviewed Gy/Ro commands and compatible inherited or replacement AVPs in `dia/ts32299_gy_ro_r19.dia`; generate application-4 dictionary modules using `scripts/gen_gy_ro_r19.escript` and integrate generation in `rebar.config` without a runtime dependency on OTP example files.
- [ ] T006 Add synthetic Gy/Ro client, two distinguishable OCS peers and backend fixtures with controllable valid, invalid, delayed and failed responses in `test/diameter/opendsc_charging_peer.erl` and `test/diameter/opendsc_backend_charging_fixture.erl`.
- [ ] T007 [P] Add failing configuration tests in `test/config/opendsc_config_schema_tests.erl` for `charging_affinity_idle_timeout_ms`: “Cold bootstrap integer, default `86400000`, valid `1..604800000` ms”; `charging_affinity_max_sessions`: “Cold bootstrap integer, default `100000`, valid `1..1000000`”; and final OCS host: “Optional DiameterIdentity, default absent; valid nonempty host identity with ASCII labels and at most 255 bytes”. For each affinity setting, test changed values require a cold restart and take effect only after restart in `test/config/opendsc_config_SUITE.erl`.
- [ ] T008 Validate the cold affinity settings and optional case-insensitive `final_ocs_host` declarations in `src/config/opendsc_config_schema.erl`, retaining existing validation and authorization semantics.
- [ ] T009 Add schema coexistence and rollback tests in `test/config/opendsc_config_manager_tests.erl` and `test/config/opendsc_config_store_tests.erl` covering schema-6 primary, LKG, exports, history, digests and version identities; activation, old-node startup, downgrade recovery and publication failure. In `management/test/privileged_actions_test.exs`, test activation and recovery through the shared management command path, audit-before-effect ordering and refusal without state change when audit writing fails.
- [ ] T010 Separate internal schema normalization from durable schema-7 activation in `src/opendsc_config.erl`, `src/config/opendsc_config_schema.erl` and `src/config/opendsc_config_store.erl`; preserve schema-6 authority while old nodes participate, and route operator-controlled activation and recovery through the shared audit-before-effect boundary in `management/lib/opendsc_management/operations.ex`, refusing either action if audit admission fails.
- [ ] T011 [P] Add unit and restart tests for serialized capacity, generation, idle refresh and expiry, request-number ordering, successful termination after a higher-numbered update, version conversion, namespace isolation and store/owner failure in `test/diameter/opendsc_charging_affinity_tests.erl`.
- [ ] T012 Implement a supervised serialized affinity owner in `src/state/opendsc_charging_affinity.erl` and `src/opendsc_sup.erl` using `src/state/opendsc_state_store.erl`; serialize capacity, idle refresh and expiry, request-number ordering and valid successful termination before the US1 checkpoint. Place it after the store and before downstream owners, clear only its namespace on restart, version process state and stored records, and provide `code_change/3` conversion.

**Checkpoint**: Reviewed application profile, safe configuration coexistence,
synthetic fixtures and versioned affinity ownership are available.

## Phase 3: User Story 1 — Maintain a credit-control session (P1)

**Goal**: Keep each proxy or middleware session on its selected final OCS.

**Independent test**: For Gy and Ro, send initial, update and termination
through two synthetic OCS peers; only the selected peer receives the session
and correlated answers return. Separately verify relay remains transparent.

### Tests

- [ ] T013 [P] [US1] Test direct and intermediary affinity, concurrent provisional initials, initial reuse, missing or mismatched final-OCS declarations, authorization denial and zero forbidden delivery in `test/diameter/opendsc_charging_SUITE.erl`; when an unnamed initial request has no directly selectable eligible OCS, assert rejection before forwarding and zero intermediary deliveries.
- [ ] T014 [P] [US1] Test termination, expiry, immediate Session-Id reuse, old-generation answers and success after a higher-numbered update in `test/diameter/opendsc_charging_affinity_tests.erl`.
- [ ] T015 [P] [US1] Test transparent relay preserves charging AVPs and uses generic routes without affinity, and rejects charging-specific relay route matches in `test/routing/opendsc_charging_relay_tests.erl`.
- [ ] T016 [US1] Add bounded PropEr properties for Gy/Ro routing, final-OCS authorization, affinity and validation failures in `test/diameter/opendsc_charging_property_tests.erl`; assert forbidden targets receive no traffic and malformed inputs never fabricate success.
- [ ] T017 [US1] Add generated malformed CCR/CCA and Gy/Ro AVP input coverage in `test/fuzz/opendsc_fuzz_SUITE.erl`, including nested, truncated and invalid values; assert role-appropriate safe rejection or fail-closed behavior without a node crash or forbidden forwarding, while preserving transparent relay semantics.

### Implementation

- [ ] T018 [US1] Add provisional and established transitions to `src/state/opendsc_charging_affinity.erl`: “Generation | Fresh opaque token for this lifetime of the Session-Id”, “State | Provisional or established”, “OCS | Final Diameter host identity, or configured local OCS identity; never an intermediary identity”, and “Initial attempts | Bounded in-flight attempt references for a provisional entry”.
- [ ] T019 [US1] Route initial, update and termination CCRs through affinity with existing admission and edge checks in `src/diameter/opendsc_diameter_cb.erl` and `src/routing/opendsc_routing.erl`; require a directly selectable eligible OCS, including an eligible local backend, for an unnamed initial request and reject before forwarding if none exists. Enforce final-OCS declarations without inserting Destination-Host on a destination-less intermediary route.
- [ ] T020 [US1] Enforce transparent charging relay and reject incompatible application-specific route matches in `src/diameter/opendsc_roles.erl` and `src/config/opendsc_config_schema.erl`; retain generic routing and unchanged application AVPs.

## Phase 4: User Story 2 — Apply client-directed failover (P1)

**Goal**: Honor failover permission and preserve client retransmission flags.

**Independent test**: Send T-marked requests to a second OCS with supported,
unsupported and omitted failover indications; assert target, T flag, 3002 and
zero forbidden deliveries.

### Tests

- [ ] T021 [US2] Test supported and refused named alternates, destination-less alternate selection, missing indication, unmarked requests, failed alternate answers and timeout in `test/diameter/opendsc_charging_SUITE.erl`.
- [ ] T022 [US2] Test one-time charging events and server-initiated RAR/RAA in transparent relay and proxy using `test/diameter/opendsc_charging_SUITE.erl`; verify each request and answer reaches its intended endpoint, one-time events consume no affinity capacity, and forbidden endpoints receive nothing.
- [ ] T023 [US2] Test same-number send-intent ordering in both answer orders, owner death, registration timeout races, retransmission, stale tokens, diagnostics and zero unintended sends in `test/diameter/opendsc_charging_affinity_tests.erl` and `test/diameter/opendsc_charging_SUITE.erl`; inject synthetic sensitive markers and inspect OTP crash reports and emitted diagnostics for cleartext leakage.
- [ ] T024 [US2] Test invalid successful and failure CCAs, including 5012, Error-Reporting-Host, removal of invalid indication, unchanged received failure, STR header and AVPs, binding cases, route refusal, timeout and error answer in `test/diameter/opendsc_charging_SUITE.erl`; use the contract after T001, not the provisional policy as proof of compliance.

### Implementation

- [ ] T025 [US2] Learn valid `CC-Session-Failover`, default an omitted indication to unsupported, and commit only allowed successful alternates in `src/state/opendsc_charging_affinity.erl`; “Failover | Supported or not supported, learned from the latest applicable valid answer”.
- [ ] T026 [US2] Apply named and destination-less failover eligibility and T-flag rules in `src/diameter/opendsc_diameter_cb.erl`, preserving OTP transaction ownership and the existing generic transparent-relay path; route one-time events without affinity allocation and support server-initiated RAR/RAA in relay and proxy.
- [ ] T027 [US2] Implement bounded unique attempt tokens, monotonic registration deadlines and serialized encoded send-intent sequencing in `src/state/opendsc_charging_affinity.erl` and `src/diameter/opendsc_diameter_cb.erl`; prevent transmission on registration failure and do not retry `{error, encode}` as transport failover.
- [ ] T028 [US2] Implement role-specific invalid-answer handling and the T001-resolved STR contract in `src/diameter/opendsc_diameter_cb.erl`; emit `str_delivery_failed` for construction, routing or delivery failure, never invent a termination CCR or OCS cleanup.

## Phase 5: User Story 3 — Deliver to local OCS backends (P1)

**Goal**: Deliver permitted requests to an in-node backend without replacing
its charging sequence or duplicate decisions.

**Independent test**: Send a session and duplicates to the synthetic backend;
verify correlation, backend sequence decisions, cached termination replay and
failure behavior.

### Tests

- [ ] T029 [US3] Test local Gy/Ro backend initial/update/termination, one-time event, RAR, denied delivery, invalid answer, backend timeout and failure in `test/diameter/opendsc_charging_backend_SUITE.erl`.
- [ ] T030 [US3] Test transaction duplicates, out-of-sequence CC-Request-Number, post-termination cached replay without a backend call or new affinity, and preserved relay/proxy T flags in `test/diameter/opendsc_charging_backend_SUITE.erl`.

### Implementation

- [ ] T031 [US3] Integrate the reviewed application profile and eligible local OCS selection with existing backend binding and edge checks in `src/diameter/opendsc_backend_dispatch.erl` and `src/diameter/opendsc_diameter_cb.erl`.
- [ ] T032 [US3] Integrate local backend answers and duplicate replay with affinity lifecycle in `src/diameter/opendsc_backend_store.erl` and `src/state/opendsc_charging_affinity.erl`; preserve existing backend ownership of charging sequence and failure decisions.

## Phase 6: User Story 4 — Operate charging state safely (P1)

**Goal**: Bound, expire and observe affinity without exposing session data.

**Independent test**: Fill capacity, refresh and expire sessions, terminate
successfully and unsuccessfully, restart owners and inspect bounded events.

### Tests

- [ ] T033 [US4] Test capacity including provisional entries, 5012 with zero forwarding and no eviction, event requests at capacity, timeout refresh rules, expiry and restart in `test/diameter/opendsc_charging_affinity_tests.erl` and `test/diameter/opendsc_charging_SUITE.erl`.
- [ ] T034 [P] [US4] Test exactly the specified charging routing/failover event types, payload-free bounded fields, STR failure reason and existing backend alarm behavior in `test/logging/opendsc_charging_log_tests.erl`; for each peer-related event assert local identity, peer Origin-Host and Origin-Realm with source, configured peer ID, transport, local and remote addresses and ports, and connection role.

### Implementation

- [ ] T035 [US4] Integrate the owner's serialized capacity and activity decisions into `src/diameter/opendsc_diameter_cb.erl` and `src/state/opendsc_charging_affinity.erl`; return 5012 before forwarding new named or realm-only sessions at capacity without eviction, retain affinity after failed termination and preserve one-time-event handling.
- [ ] T036 [US4] Define and emit only `charging.session.routed`, `charging.client_failover.routed` and `charging.failover.refused` in `src/logging/opendsc_log_events.erl` and `src/diameter/opendsc_diameter_cb.erl`; include the constitution's full peer context where the event concerns a peer, reuse the existing backend alarm and payload-free `diameter.routing.rejected` failure event, and regenerate `docs/operations/log-events.md` from event definitions.
- [ ] T037 [US4] Document cold affinity settings, bounds, defaults, route declarations, schema coexistence, activation and downgrade recovery in `docs/configuration.md`.
- [ ] T038 [US4] Record the new affinity-owner architecture and rolling-restart upgrade class in `docs/adr/0021-f23-charging-affinity.md`, including volatile state and middleware duplicate-owner restart ordering.
- [ ] T039 [US4] Update the consolidated protocol-role and AVP behavior table in `docs/project-plan.md` to document F23 transparent relay, proxy CCA conversion and STR behavior, middleware handling, and their permitted identifier and AVP changes against the resolved contract.

## Phase 7: User Story 5 — Protect charging information (P1)

**Goal**: Prevent clear charging, subscriber, session and authentication data
in all node-managed outputs, including otherwise-unmasked capture modes.

**Independent test**: Exercise all roles with distinct synthetic sensitive
markers and inspect actual logs, traces, metrics, exports and capture files.

### Tests

- [ ] T040 [US5] Test normal, nested, unknown and malformed Gy/Ro AVPs in both capture modes using at least three persisted diagnostic or capture artifacts in `test/observability/opendsc_charging_capture_tests.erl` and `test/diameter/opendsc_charging_privacy_SUITE.erl`.
- [ ] T041 [US5] Test logs, traces, metrics and exports contain no synthetic session, subscriber, charging, usage or authentication markers and use only bounded metric labels in `test/diameter/opendsc_charging_privacy_SUITE.erl`.

### Implementation

- [ ] T042 [US5] Add application-specific fail-closed charging capture classification in `src/capture/opendsc_capture_redactor.erl` and `src/capture/opendsc_capture_charging.erl`; handle nested, unknown and malformed content without changing forwarded packets.
- [ ] T043 [US5] Ensure charging diagnostics and observability use only bounded, payload-free fields in `src/logging/opendsc_log_events.erl`, `src/observability/opendsc_metrics.erl` and `src/observability/opendsc_trace.erl`.

## Phase 8: Cross-cutting validation

- [ ] T044 Run the focused Gy/Ro dictionary, affinity, routing, backend and privacy suites described in `specs/023-gy-ro-online-charging/quickstart.md` on pinned Linux; correct selectors to match the implemented tests.
- [ ] T045 Run the existing Build-phase fast tier in `.github/workflows/fast.yml`, including format, compile, xref, product EUnit and Common Test, and management format, compile and tests; record failures explicitly and keep EUnit and CT in the same build directory.
- [ ] T046 Update the F23 status in `README.md` and the entry in `CHANGELOG.md` only after verified implementation, recording the rolling-restart upgrade class and not claiming real OCS interoperability.

## Dependencies and execution order

- T001, T002 and T003 block all implementation; the post-design gate must
  also pass. T001 is currently blocked on an external standards
  interpretation. A local fixture cannot close it.
- T004 precedes T005; T005 precedes T006 and application-dependent tests.
  T007 precedes T008; T009 precedes T010; T011 precedes T012.
- US1 depends on the foundation; US2 and US3 depend on US1 affinity and
  routing. US4 depends on the affinity owner and routing events; US5 depends
  on the reviewed application dictionary and fixtures. All acceptance depends
  on privacy, even though its tests can be developed separately.
- Within each story, complete the listed failing tests before the corresponding
  implementation; then run the story's independent tests. Tasks touching the
  same module must not be edited concurrently.
- T044–T046 follow all required story work; the optional independent OCS
  evidence is not a substitute for local acceptance or RFC interpretation.

## Parallel examples

- After T001, T002 and T003 and a passing gate, dictionary tests T004,
  configuration tests T007 and affinity-owner tests T011 touch different
  files and can be prepared in parallel. Implementation waits for its own
  failing tests.
- US1: T013 and T014 use different files and can run in parallel after the
  shared fixtures; T015 has a separate routing test file.
- US2: T021–T024 share `test/diameter/opendsc_charging_SUITE.erl` and must
  be serialized.
- US3: T029 and T030 share a suite and must be serialized; backend fixture
  work can run independently from unrelated story tests.
- US4: T034 can be prepared independently from T033.
- US5: T040 and T041 share a privacy suite and must be serialized; capture
  classifier work must follow its failing tests.

## Implementation strategy

After the gate and foundation pass, use US1 as the MVP, verify it with local
synthetic peers, then add failover and middleware and verify lifecycle and
privacy across all roles. F23 is complete only after every required story and
the fast tier pass on the pinned Linux toolchain. A synthetic STR exchange
does not prove an actual OCS accepts it or releases credit.

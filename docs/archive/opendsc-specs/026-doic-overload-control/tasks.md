---

description: "Implementation tasks for F26 DOIC overload control"

---

# Tasks: F26 DOIC Overload Control

**Input**: Design documents from `specs/026-doic-overload-control/`

**Prerequisites**: `plan.md`, `spec.md`, `research.md`, `data-model.md`,
`contracts/diameter-doic.md`, and `quickstart.md`.

**Organization**: Tasks are grouped by user story. Protocol behavior has
failure-path tests before implementation, as required by the active Build
phase.

## Phase 1: Setup

**Purpose**: Author the dictionary contract tests first, then add the minimal
RFC 8581 dictionary and integrate it with the existing Erlang build.

- [X] T001 Add dictionary EUnit coverage in `test/diameter/opendsc_doic_dictionary_tests.erl` for RFC 8581 AVP codes, types, flags and Vendor-Id against the RFC, plus coexistence with OTP's RFC 7683 dictionary; author the tests before the dictionary and generator, then run them once generation is available.
- [X] T002 Define only RFC 8581 `OC-Peer-Algo` (code 648, Unsigned64) and `SourceID` (code 649, DiameterIdentity) in `dia/opendsc_doic_rfc8581.dia`; RFC 8581 section 7.4 requires the V bit unset and no Vendor-Id; do not duplicate RFC 7683 definitions.
- [X] T003 Add the dictionary generator in `scripts/gen_doic_rfc8581.escript` and register its compile hook and `generated/doic_rfc8581` source directory in `rebar.config`; run T001 after generation.

## Phase 2: Foundational

**Purpose**: Provide dictionary and versioned registry foundations required by
all user stories.

- [X] T004 [P] Add registry contract and `code_change/3` conversion tests in `test/peer/opendsc_doic_registry_tests.erl` for versioned OCS records, synchronous access, rejection of unsupported state versions and the config/association publication barrier, including unavailable and uncertain outcomes.
- [X] T005 Implement versioned OCS record storage, synchronous read/update/cleanup APIs, registry-state versioning, and `code_change/3` conversion in `src/peer/opendsc_registry.erl`; keep its ETS table private. The F12 answer-time boundary is not presently available: implement the generation/association barrier specified in `specs/026-doic-overload-control/plan.md` with `src/opendsc_config.erl` and `src/diameter/opendsc_diameter_cb.erl` before accepting reports.

**Checkpoint**: The supplement compiles, and registry callers have a tested
versioned state boundary before story work begins.

## Phase 3: User Story 1 - Reduce traffic to an overloaded peer (Priority: P1)

**Goal**: Honor authorized Host, Realm and Peer OLRs and reduce or divert the
requested share without sending selected requests to forbidden peers.

**Independent Test**: With a synthetic HSS and negotiated 25% Host OLR, send
20,000 matching requests and verify 23%-27% fewer reach that HSS. Verify
eligible diversion, the RFC 7683 error when no eligible alternate exists,
return to baseline after expiry or withdrawal, and the controlled 30-second
recovery following expiry of a 100% report.

### Tests for User Story 1

- [X] T006 [P] [US1] Add EUnit cases in `test/diameter/opendsc_doic_tests.erl` for report scope/application validation, authorized source and Peer `SourceID` matching, unsupported algorithms, malformed values, sequence duplicates/staleness/rollover, validity expiry, and zero-duration withdrawal. Verify received validity absent and 86,401 seconds use the 30-second default, zero withdraws, and 86,400 remains 86,400; distinguish these from invalid local configuration. Verify the 100%-expiry recovery deadline, newer accepted report supersession, stale/duplicate rejection, withdrawal, peer cleanup and restart. Add generated malformed DOIC decoding cases to `test/fuzz/opendsc_fuzz_SUITE.erl` and PropEr validation properties in `test/fuzz/opendsc_doic_validation_properties_SUITE.erl` covering valid and invalid boundaries, identity/authorization, stale sequences and rejection without state replacement or payload disclosure; keep them in the existing report-only fuzz tier.
- [X] T007 [P] [US1] Add loss-policy EUnit tests in `test/routing/opendsc_doic_routing_tests.erl` and PropEr routing-property tests in `test/fuzz/opendsc_doic_properties_SUITE.erl` for 0%, 100%, requested-percent sampling, overlapping Host/Realm then Peer treatment, preserving the already-throttled share, and never selecting unauthorized or excluded targets. With a controlled monotonic clock and deterministic draws, verify the 100%-expiry ramp permits 1% at expiry, 50.5% at 15 seconds and 100% at 30 seconds; verify diversion/error handling and overlapping active reports during recovery. Keep the property suite in the existing report-only fuzz tier.
- [ ] T008 [P] [US1] Add synthetic-peer acceptance cases in `test/routing/opendsc_doic_SUITE.erl` for multi-application dictionary decoding, the 20,000-request 25% Host OLR, authorized alternate selection, forbidden-target exclusion, no-route error selection, answer-time authorization denial, policy-only change, peer replacement and disconnect races on both sides of the publication barrier, post-expiry baseline routing, 100% Host and Peer expiry with controlled recovery and eventual baseline, replacement by a newer report during recovery, peer disconnect cleanup, and loss of active state on restart. Verify unavailable/uncertain barrier fails closed without changing the application answer merely because DOIC was rejected. For relayed answers, verify downstream `SourceID` and Peer OLR removal, local identity and Peer-Report capabilities for a supporting upstream peer, and no local Peer OLR for an unsupported or identity-mismatched peer. When the original upstream request lacks `OC-Supported-Features`, verify an authorized downstream Host or Realm report affects subsequent routing locally before all recognized DOIC AVPs are removed from the relayed answer, with unchanged application result and unrelated AVPs; verify locally generated backend and error answers have no DOIC AVPs. Separately verify a DOIC-capable upstream peer without Peer-Report support retains permitted base capability and Host/Realm reports but receives no local Peer OLR.

  Partial evidence: on OTP 29.1.2, the test-gated synthetic Host case forwarded
  14,907 of 20,000 requests with a 25% report. A separate live publication
  barrier case, a committed policy-only denial, peer replacement, and
  disconnect during publication preserved the application answer and rejected
  the report. Synthetic Host reports were also decoded and applied for S6a and
  an additional application. A suspended-registry EUnit race verifies that an
  expired queued report does not apply after the caller times out or dies; a
  timeout or caller death after an update begins can still be uncertain.
  Backend loopback tests verify that a local answer strips backend-provided
  DOIC capabilities for an unsupported request, preserves the application
  result, and retains them for a supporting request. Five additional
  test-gated routing cases pass for Host and Peer recovery, newer-report
  supersession, disconnect cleanup, and restart cleanup. Ten wire cases
  also pass for capability negotiation, identity mismatch, malformed
  reports, and Host, Realm and Peer answer processing. An invalid S6a
  success answer with an otherwise valid report now verifies that
  application validation rejects the answer before the report can mutate
  overload state. Ten wire regressions additionally verify that unsupported
  upstream peers receive no recognized DOIC AVPs in relayed or locally
  generated error answers, including standalone RFC 8581 extension AVPs;
  supported base-only and identity-mismatched peers receive no Peer OLR.
  Focused tests also verify that an unavailable or uncertain registry
  preserves a validated application answer; overload-diagnostic delivery
  is bounded and fails visibly when the registry cannot accept it.
  These tests do not establish production activation or complete T008.

### Implementation for User Story 1

- [X] T009 [US1] Implement report validation, supported-scope matching, serial-number rollover comparison, RFC 7683 section 7.5 received validity defaults, monotonic expiry and 100%-expiry recovery decisions, and stateless loss sampling in `src/diameter/opendsc_doic.erl`; use the 1%-to-100% linear 30-second ramp in the plan.
- [ ] T010 [P] [US1] Add service-level `avp_dictionaries` integration in `src/diameter/opendsc_service.erl` and outgoing loss/Peer-Report capabilities plus agent `SourceID` rewriting in `src/diameter/opendsc_diameter_cb.erl`. On relayed answers, after processing authorized downstream reports, remove recognized DOIC AVPs if the original upstream request lacked `OC-Supported-Features`; otherwise remove downstream `SourceID` and Peer OLRs and advertise OpenDSC's own `SourceID`, Peer-Report bit and `OC-Peer-Algo` to supporting upstream peers. Preserve application results and unrelated AVPs.
- [ ] T011 [US1] Apply each authorized received OLR through `src/diameter/opendsc_diameter_cb.erl` and `src/peer/opendsc_registry.erl` using T005's serialized config/association boundary: check the actual connected source, captured/current revisions and current F12 policies at answer receipt, failing closed when unavailable; store per-Application-ID/report-target OCS, retain inactive received-sequence tombstones for the peer association, and retain separate versioned transient 100%-expiry recovery through its 30-second deadline. A newer accepted report supersedes recovery; withdrawal, peer cleanup or restart removes it. Never replace state with a malformed, unauthorized, stale, duplicate, or unsupported report.
- [ ] T012 [US1] Consult matching OCS and recovery before weighted selection in `src/diameter/opendsc_diameter_cb.erl`; apply Host/Realm before Peer-Report loss treatment and preserve other active conditions during recovery. Divert selected requests only to authorized eligible peers, and return `DIAMETER_TOO_BUSY` or `DIAMETER_UNABLE_TO_COMPLY` according to RFC 7683 section 8 when diversion is unavailable.

## Phase 4: User Story 2 - Protect OpenDSC from local overload (Priority: P2)

**Goal**: Report node-wide overload only to supporting peers, refresh the
report, and withdraw it after pressure clears without changing admission.

**Independent Test**: Configure the local capacity reference, drive
node-wide in-flight occupancy across 80% and 60%, and verify eligible answers
carry the 25%/30-second Peer OLR, a newer-sequence validity refresh during
sustained pressure, and its withdrawal. Verify unsupported peers receive no
Peer OLR and no request is rejected solely due to the signal.

### Tests for User Story 2

- [ ] T013 [P] [US2] Add bootstrap validation tests in `test/config/opendsc_doic_config_tests.erl` for the authority endpoint, trust root, client credential and timeouts in `specs/026-doic-overload-control/plan.md`, and for these exact constraints: `local_capacity_reference`: `undefined` or integer 1 through 2,147,483,647; unset disables new active reports, permits retained withdrawals and never blocks admission. `local_high_watermark_percent`: Integer 1 through 100; activate local pressure at or above this occupancy. `local_clear_watermark_percent`: Integer 0 through 99 and less than the high watermark; clear local pressure at or below this occupancy. `local_reduction_percent`: Integer 1 through 100; requested local loss reduction. `local_report_validity_seconds`: Integer 1 through 86,400; local Peer OLR validity. Also verify defaults `undefined`, 80, 60, 25 and 30; add generated malformed bootstrap input to `test/fuzz/opendsc_doic_bootstrap_fuzz_SUITE.erl` in the report-only fuzz tier.

  Partial evidence: OTP 29.1.2 passed 9 bootstrap EUnit tests and all 3
  generated-input CT cases. Wholly absent authority settings remain not
  ready; retained-withdrawal behavior and startup enforcement remain open.
- [ ] T014 [P] [US2] Add sequence-ledger EUnit tests in `test/peer/opendsc_doic_sequence_store_tests.erl` for explicit audited fresh provisioning, refusal to initialize on absence alone, verified non-regressing recovery, authority reservation before local commit, idempotent retry and timeout reconciliation, owner transfer only after verified fencing, nonce/identity mismatch, rejection of missing/untrusted/stale evidence and valid-but-stale ledger contents, initial sequence zero for a genuinely new key, higher values after OCS changes/restarts and validity-extending refreshes, unchanged retransmission sequence reuse, atomic persistence, read/write/format failure, Unsigned64 maximum and failed increment without wrap/reuse, supported format upgrade, and rollback/re-upgrade without regression or ledger deletion. Add generated malformed ledger decoding and validation cases to `test/fuzz/opendsc_doic_ledger_fuzz_SUITE.erl` in the report-only fuzz tier.
- [X] T015 [P] [US2] Add in-flight count transition tests in `test/lifecycle/opendsc_lifecycle_doic_tests.erl` for admission, completion, concurrent requests, and unchanged request-admission outcomes.
- [ ] T016 [P] [US2] Add synthetic-peer local-report cases in `test/routing/opendsc_doic_SUITE.erl` for default and non-default thresholds; sustained pressure beyond one validity period with staggered peers, duplicate retransmissions that do not extend expiry, newer-sequence refreshes received before expiry and commit failure preventing refresh emission; zero-validity withdrawal to multiple peers with staggered report times through the last possible expiry; withdrawal superseded by a new active condition; restart reconstruction for 86,400 seconds without active-state restoration; repeated restart; persistence failure before reconstructed emission; unsupported-peer gating; unset capacity suppressing active reports but sending retained/reconstructed withdrawals; sequence exhaustion stopping application admission while connected peers still receive bounded DPR/DPA shutdown; and eligible local-backend and error answers without changing their result.
- [ ] T017 [P] [US2] Add management authorization and audit tests in `management/test/operations_test.exs` for the fixed ledger provisioning/recovery operation: deny unauthorized and unaudited effects, require live authority evidence and verified fencing, synchronize audit admission before mutation, preserve errors and revalidate before enabling Diameter. Add generated malformed authority-response decoding and validation to `test/fuzz/opendsc_doic_evidence_fuzz_SUITE.erl` in the report-only fuzz tier.

  Partial evidence: the fixed operation has an administrator-only audited
  policy; the bounded HTTPS route accepts only fresh or recover mode and
  explicitly returns unsupported without ledger effects. Management tests
  verify viewer/operator denial, audit intent before
  an effect, no effect when audit is unavailable even if a native-command
  shortcut is requested, and an uncertain result when the effect completes
  but the audit outcome cannot be recorded. Authority/fencing validation,
  ledger effects and outcome-controlled enablement
  remain unimplemented. The generated malformed-authority response CT case passes
  on OTP 29.1.2.
- [ ] T018 [P] [US2] Add core startup tests in `test/lifecycle/opendsc_doic_startup_SUITE.erl` for missing, invalid and valid-but-stale ledgers, not-ready reason, sequence exhaustion, unavailable authority, unverified fencing, interrupted reserve/local commit, reconciliation, coordinated service/audit restarts, bounded shutdown, and no silent reset. Add end-to-end HTTPS management/core startup integration in `management/test/core_services_integration_test.exs` for no Diameter listeners, authentication/authorization, audit admission/outcome, fresh and recovery evidence, successful provisioning and revalidation, failed/unavailable prerequisites, uncertain outcomes and restart; restore all fixtures.

  Partial evidence: lifecycle tests cover gate-controlled readiness, admission,
  gate death and replacement, including an admission queued before gate death.
  Authority tests also cover an exact live ledger-vector comparison, absence,
  mismatched identity or writer, stale state and a concurrent ledger change.
  This comparison alone does not establish client binding or verified fencing.
  The service gate and management/core startup integration are not yet wired.

### Implementation for User Story 2

- [X] T019 [US2] Resolve and document in `specs/026-doic-overload-control/plan.md` the independent online authority, trust root, identity binding, wire schema, verified fencing, crash-consistent ordering, reconciliation and fail-closed behavior; define the `src/opendsc_sup.erl` and management not-ready startup integration. A compliant deployed authority and the implemented, tested integration remain prerequisites, not completed by this design.
- [ ] T020 [US2] Add validated cold bootstrap settings in `src/config/opendsc_config_schema.erl` and `src/opendsc_config.erl`, including the fixed authority HTTPS endpoint, pinned server CA/identity, machine-specific protected client credential and bounded timeouts from `specs/026-doic-overload-control/plan.md`, with the exact local constraints: `local_capacity_reference`: `undefined` or integer 1 through 2,147,483,647; unset disables new active reports, permits retained withdrawals and never blocks admission. `local_high_watermark_percent`: Integer 1 through 100; activate local pressure at or above this occupancy. `local_clear_watermark_percent`: Integer 0 through 99 and less than the high watermark; clear local pressure at or below this occupancy. `local_reduction_percent`: Integer 1 through 100; requested local loss reduction. `local_report_validity_seconds`: Integer 1 through 86,400; local Peer OLR validity. Preserve defaults `undefined`, 80, 60, 25 and 30, respectively.
- [X] T021 [P] [US2] Expose a documented in-flight count API and update pressure observation on admission/completion in `src/lifecycle/opendsc_lifecycle.erl`, `src/diameter/opendsc_diameter_cb.erl`, and `src/opendsc.erl`; do not read lifecycle-owned state directly or add an admission cap.
- [ ] T022 [US2] Implement the T019 authority protocol client and versioned encoding, validation, and atomic publication of the reporting sequence high-water file in `src/diameter/opendsc_doic_sequence_store.erl`; reserve with the independent authority before local durable publication, never initialize on absence alone, use zero for a genuinely new key in a valid provisioned ledger, commit higher values for changes and validity-extending refreshes before emission, and reuse the sequence only for unchanged retransmissions. When a new value is needed at Unsigned64 maximum, fail visibly without wrap or reuse and stop admitting Diameter application traffic until safe resolution and revalidation, while preserving bounded DPR/DPA shutdown exchanges.

  Partial evidence: the authority-first reservation helper preserves the
  operation ID for retries and distinguishes uncertain authority and local
  commit outcomes. A versioned owner now serializes reservations under the
  local lock, allows only same-operation retries after authority uncertainty,
  and blocks after local-commit uncertainty or loss of the caller. It still
  requires independently verified fencing and is not connected to reporting.
  No-replace publication supports fresh or recovery vectors for a missing ledger
  and reconciliation of an interrupted temporary link; neither establishes
  evidence nor performs audit.
  An isolated storage primitive now also publishes non-regressing
  changed-owner vectors and rejects stale opened stores, with uncertain
  durability requiring reopening. It does not verify fencing or audit and is
  not connected to a production transfer operation.
- [ ] T023 [US2] Integrate the T019 authority client and fixed administrator `provisionDoicSequenceLedger` HTTPS operation at `POST /v1/doic/sequence-ledger/provision` through `management/lib/opendsc_management/router.ex`, `management/lib/opendsc_management/operations.ex`, the shared audit command path, core ledger owner and `src/opendsc_sup.erl`; verify live authority non-regression evidence and writer fencing on every startup/restore, including valid-but-stale ledgers. Integrate `src/opendsc_app.erl` and `src/lifecycle/opendsc_lifecycle.erl` for explicit not-ready startup with audit/management available but no Diameter traffic, then revalidate before enabling service. Preserve coordinated restarts and bounded shutdown. Denied, unaudited or unverifiable operations must not mutate the ledger; an uncertain outcome must not enable service until reconciled. A test double does not establish a production authority.

  Partial evidence: `opendsc_doic_lock` holds a monitored Linux advisory lock on
  the protected state directory, rejects concurrent local writers, and checks
  directory replacement and helper loss. A synthetic authority test replaces
  the directory during a reservation and verifies that neither ledger is
  changed and further reservations require reconciliation. The preliminary
  sequence owner holds the lock. A nested runtime supervisor now starts audit
  before Diameter and restarts the runtime and capture after audit-owner,
  audit-supervisor or service failure; synthetic-peer tests verify recovery and that capture
  failure alone leaves Diameter running. Registry publication is synchronized
  after listener preparation so service restart does not remain stuck in
  the registry's stopping state. Neither owner nor lock is supervised by a
  service gate yet; the lock does not establish remote fencing or authorize
  service.
- [ ] T024 [US2] Add shared local reporting OCS and serialized sequence allocation in `src/peer/opendsc_registry.erl`, then insert/refresh/withdraw Peer OLRs at the common answer boundary in `src/diameter/opendsc_diameter_cb.erl`. Retransmit unchanged sequences until half the validity has elapsed from first emission, then durably commit a higher sequence before the next eligible answer extends validity; use a monotonic clock and suppress the update on commit failure. Retain withdrawals through the latest possible advertised expiry and send to every eligible peer; after restart reconstruct only inactive withdrawals for 86,400 seconds, committing a higher sequence before emission. A new condition supersedes withdrawal with a higher committed sequence; serialize transitions against sends; unset capacity suppresses new active reports but not retained withdrawals. Preserve result semantics and transaction capability gating.

  Partial implementation: a pure encoder validates and constructs local
  Peer OLRs and zero-validity withdrawals; wire round trips cover boundaries.
  A pure, versioned transition helper covers half-validity refresh,
  staggered-recipient retention, withdrawal, reactivation and conservative
  restart reconstruction. Neither helper reserves sequences, serializes
  callers, authorizes transactions or emits reports.

## Phase 5: User Story 3 - Operate and audit overload behavior (Priority: P3)

**Goal**: Emit the four allowlisted overload events and maintain major peer
and local alarms with privacy-safe fields and condition-correct clearing.

**Independent Test**: With synthetic peers, exercise received/applied/ended
peer reports and local raise/clear transitions; assert all four events, both
alarm lifecycles, and absence of raw OC-* values, sequence numbers, subscriber
data, and application payload.

### Tests for User Story 3

- [X] T025 [P] [US3] Add event allowlist and privacy tests in `test/logging/opendsc_doic_events_tests.erl` for all four event names, full peer context including local identity, peer Origin-Host/Realm and their CER/CEA or configuration sources, configured peer ID, transport, local/remote addresses and ports, and connection role, plus rejection of OC-* values, sequence numbers, subscriber data, and payload fields.
- [X] T026 [P] [US3] Add major-alarm lifecycle tests in `test/alarms/core/opendsc_doic_alarm_tests.erl` for `peer_overloaded` and `local_overload`, including scope-aware clearing when multiple conditions overlap.

  Existing alarm, lifecycle and routing test files cover both definitions,
  fenced raise/clear, local-pressure hysteresis, overlapping scopes, automatic
  expiry, peer removal, upgrades and alarm-store restart; durable history
  codec tests round-trip both alarm types.
- [ ] T027 [P] [US3] Add synthetic-peer observability cases in `test/routing/opendsc_doic_SUITE.erl` for peer/local transitions and privacy-safe event/alarm emission, including condition expiry and alarm clearing before 100%-expiry recovery completes and `abatement_applied` for recovery treatment.

  Partial evidence: live routing cases check accepted, unauthorized, and
  malformed report diagnostics, and ensure invalid application answers do
  not emit an accepted report. Live cases also check diversion and throttling
  diagnostics, including throttling during 100%-expiry recovery. A live
  scope-overlap case checks withdrawal, automatic expiry, peer cleanup,
  privacy-safe abatement-end events, registry version-4 upgrade
  reconciliation and alarm-store restart replay. Other transition and
  alarm cases remain.

### Implementation for User Story 3

- [ ] T028 [P] [US3] Define and emit `overload_report_received`, `overload_report_sent`, `abatement_applied`, and `abatement_ended` through `src/logging/opendsc_log_events.erl`, `src/diameter/opendsc_doic.erl`, and `src/diameter/opendsc_diameter_cb.erl`; use full established peer context required by Principle VIII and bounded classifications without protocol values or payloads.

  Partial implementation: correlated, validated answers emit
  `overload_report_received` with established peer context and bounded
  accepted/rejected classifications. Routing emits `abatement_applied` for
  diversion and throttling, including recovery. The registry emits
  `abatement_ended` on expiry, withdrawal, peer removal or authorization loss.
  Sent transitions remain.

- [X] T029 [P] [US3] Define major overload alarms and scope-aware raise/clear transitions in `src/alarms/opendsc_alarm_defs.erl`, `src/peer/opendsc_registry.erl`, and `src/lifecycle/opendsc_lifecycle.erl`; clear a peer alarm only when no matching active condition remains.

  The registry tracks active reports by peer across
  application and scope, schedules expiry, and reconciles alarm delivery after
  store restart and registry upgrade. Invalid records retain existing alarms
  and emit an integration error. Local pressure observations are serialized
  by the lifecycle owner and delivered asynchronously to the registry; the
  latest condition is reconciled on registry upgrade and alarm-store restart.
  OTP 29.1.2 focused validation passed 148 EUnit tests and 8 routing CT
  cases, plus formatting, compile and xref checks.

## Phase 6: Polish & Cross-Cutting Concerns

**Purpose**: Complete Build-phase documentation, regenerate catalogues, and
run the acceptance commands.

- [ ] T030 [P] Add public module/function docs and configuration sections in `src/diameter/opendsc_doic.erl`, `src/diameter/opendsc_doic_sequence_store.erl`, `src/peer/opendsc_registry.erl`, and `src/lifecycle/opendsc_lifecycle.erl`; document cold settings, audited provisioning/recovery and operational fail-closed behavior in `docs/installation.md`, the final REST request/response/error contract in `management/openapi.json` and its synchronized copies `docs/api/management.openapi.json` and `specs/015-management-api-cli/contracts/management.openapi.json`, and align `docs/adr/0022-f26-doic-overload-control.md`.
- [ ] T031 [P] Update the F26 capability/status text in `README.md` without editing validated coverage lines.
- [ ] T032 [P] Add the F26 implementation entry to `CHANGELOG.md`.
- [ ] T033 Regenerate the event and alarm catalogues from their source definitions with `scripts/gen_catalogues.escript`, updating `docs/operations/log-events.md` and `docs/operations/alarms.md`.
- [ ] T034 Run the focused commands in `specs/026-doic-overload-control/quickstart.md` and the Build fast-tier sequence in `docs/development/testing.md`; resolve failures and record exact results before implementation acceptance. Verify full F12 acceptance and a compliant authority with verified fencing; do not treat a synthetic authority as deployment evidence.

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: Author T001 first, then T002-T003; run T001 after
  dictionary generation is available. The constitution review is complete in
  version 5.0.1 and recorded in research.md.
- **Foundational (Phase 2)**: T005 depends on T004. All story work waits for
  this phase.
- **User Story 1 (Phase 3)**: T006-T008 can run in parallel. T009-T010 can
  proceed in parallel after tests; T011 depends on both, and T012 depends on
  T011. F12 report-source authorization must be available; otherwise T011
  and feature acceptance are blocked rather than bypassing policy.
- **User Story 2 (Phase 4)**: T019 resolved the evidence and startup design
  before evidence-specific T014, T017 and T018 tests and before T023; it is
  design work, not implementation. Other T013-T018 tests can be authored in
  parallel after US1 because local reporting uses its negotiated transaction
  capability. Provisioning and F26 acceptance remain blocked until a compliant
  authority and tested integration exist. T020-T022 follow their tests;
  T023 follows T017-T020 and T022. T024 follows T016, T020-T023, and the US1
  capability path.
- **User Story 3 (Phase 5)**: Depends on US1 and US2 for peer/local behavior.
  T025-T027 can run in parallel; T028 and T029 can run in parallel after the
  tests.
- **Polish (Phase 6)**: T030-T032 can run in parallel after all stories.
  T033 follows T028-T029. T034 follows all implementation and documentation
  tasks.

### User Story Dependencies

- **US1 (P1)**: Depends on Setup, Foundational and the F12 authorization
  boundary; report acceptance remains blocked until that boundary is
  implemented and tested. Full F12 acceptance is required for F26 acceptance.
- **US2 (P2)**: Depends on US1's per-transaction Peer-Report negotiation and
  the shared OCS registry boundary. Trusted provisioning evidence and a
  management-available not-ready startup path must be established.
- **US3 (P3)**: Depends on US1 and US2 so both peer and local condition
  transitions can be observed and tested.

### Parallel Opportunities

- The dictionary test (T001) is authored before T002-T003; registry tests
  (T004) are independent of dictionary implementation.
- US1's parser/policy tests, routing tests, and synthetic-peer suite
  (T006-T008) use separate files and can be authored in parallel.
- US2's configuration, ledger, lifecycle, synthetic-peer, management and
  startup tests (T013-T018) use separate files; evidence-specific cases
  follow the T019 design and can then be authored in parallel.
- US3's event, alarm and synthetic-peer tests (T025-T027) use separate files
  and can be authored in parallel.
- Documentation tasks T030-T032 can run in parallel; catalogue generation
  must follow the event/alarm source changes.

## Implementation Strategy

1. Complete Setup and Foundational work, including dictionary and registry
   contract tests.
2. Deliver **MVP: US1** and validate the 20,000-request loss acceptance,
   forbidden-target exclusion, no-route errors, and expiry.
3. Add **US2** using the negotiated capability path from US1; establish
   audited provisioning and trustworthy evidence, then validate local
   thresholds, multi-peer/restart withdrawal and no hard admission cap.
4. Add **US3** and validate all event/alarm lifecycles and diagnostic privacy.
5. Complete documentation, regenerate catalogues, and run the focused and
   Build-phase acceptance commands.

## Validation and Task Format

- Every task uses the required checkbox, sequential ID, optional `[P]`,
  story label for story phases, and at least one exact repository path.
- Story test tasks precede their implementation tasks and cover malformed,
  unauthorized, stale, expiry, no-route, and persistence-failure paths.
- Build validation is limited to the active fast tier; no Harden/Operate
  gates, CI-file tests, coverage thresholds, or documentation inventory
  checkers are added.

## Phase 7: Convergence

- [ ] T035 CRITICAL: Preserve full established peer context for peer-related DOIC integration errors in `src/diameter/opendsc_diameter_cb.erl`, including registry diagnostic unavailability, without exposing protocol values or changing the application answer; add focused failure-path tests in `test/peer/opendsc_doic_registry_tests.erl` per Constitution VIII and US3/AC4 (contradicts).
- [ ] T036 CRITICAL: Integrate per-transaction DOIC negotiation, downstream report authorization and application, capability rewriting, and authorized loss-based routing into the production paths in `src/diameter/opendsc_service.erl`, `src/diameter/opendsc_diameter_cb.erl`, and `src/peer/opendsc_registry.erl`, after the required tests and F12 answer-time boundary; remove reliance on test-only context injection per FR-001–006 and US1 (missing).
- [ ] T037 Complete production-path synthetic-peer acceptance in `test/routing/opendsc_doic_SUITE.erl`, including the 20,000-request reduction, forbidden-target exclusion, no-route errors, capability rewriting, authorization/publication races, expiry, recovery, cleanup and unchanged answers on DOIC rejection per US1, SC-001–003 and T008 (partial).
- [ ] T038 Add the supervised DOIC readiness/service gate in `src/opendsc_runtime_sup.erl`, `src/opendsc_app.erl`, and `src/lifecycle/opendsc_lifecycle.erl`: keep audit and management available without Diameter listeners until prerequisites are independently verified, withdraw readiness and admission on owner or lock loss or uncertain outcomes, and preserve coordinated restart and bounded shutdown per US2/AC8–9 and plan: audited provisioning and startup dependency (contradicts).
- [ ] T039 Complete the authority-first sequence lifecycle across `src/diameter/opendsc_doic_sequence_owner.erl`, `src/diameter/opendsc_doic_sequence_store.erl`, and `src/config/opendsc_config_store.erl`: serialize reservations, reconcile uncertain operations without assuming non-reservation, publish durably before emission, and fence admission on failure or exhaustion without wrap or reuse per FR-011, US2/AC9–10 and T022 (partial).
- [ ] T040 Establish and document deployment evidence for a separately operated, linearizable, rollback-resistant authority and independently verified infrastructure fencing as required by `specs/026-doic-overload-control/plan.md`; integrate only verifiable prerequisites and remain not ready when unavailable, without treating TLS, a fingerprint, a mock, a boolean or an operator assertion as proof or inventing an unspecified attestation per FR-011 and plan: independent sequence authority contract (missing).
- [ ] T041 Implement authorized and audited fresh provisioning and recovery through `management/lib/opendsc_management/resources/doic.ex`, the shared command path and the core ledger owner, with live evidence, verified fencing, no mutation on denial or failed audit, uncertain-outcome reconciliation and readiness revalidation per US2/AC8, Constitution XXI and T023 (partial).
- [ ] T042 Integrate shared local Peer OCS and serialized sequence allocation in `src/peer/opendsc_registry.erl` and eligible answer emission in `src/diameter/opendsc_diameter_cb.erl`, using `src/diameter/opendsc_doic_local.erl` for durable refreshes, retained multi-peer withdrawals, restart reconstruction, capability gating and unchanged admission and answer semantics per FR-007–008, SC-004 and T024 (missing).
- [ ] T043 Complete the local configuration, ledger, startup, management and synthetic-peer tests in `test/config/opendsc_doic_config_tests.erl`, `test/peer/opendsc_doic_sequence_store_tests.erl`, `test/lifecycle/opendsc_doic_startup_SUITE.erl`, `test/routing/opendsc_doic_SUITE.erl`, `management/test/operations_test.exs`, and `management/test/core_services_integration_test.exs`, including the specified malformed-input fuzz cases, uncertainty, fencing, restart, exhaustion and withdrawal scenarios per US2/AC1–10 and T013–018 (partial).
- [ ] T044 Complete all four privacy-safe overload event emission paths and end-to-end peer/local event and alarm lifecycle tests in `src/diameter/opendsc_diameter_cb.erl`, `src/peer/opendsc_registry.erl`, and `test/routing/opendsc_doic_SUITE.erl`, including expiry before recovery ends and recovery abatement per FR-009–010, US3 and SC-005 (partial).
- [ ] T045 Run the focused commands in `specs/026-doic-overload-control/quickstart.md` and the Build fast tier in `docs/development/testing.md`, resolve failures and record exact results; verify full F12 acceptance and real authority/fencing evidence before declaring F26 accepted per SC-001–005, plan: validation and T034 (partial).
- [X] T046 Validate complete versioned DOIC record shapes before expiry and alarm reconciliation in `src/peer/opendsc_registry.erl`, explicitly handling malformed records without crashing the registry; add a focused regression via an owner-mediated fixture rather than direct ETS access per FR-003, FR-009, T004 and T029 (partial).

  Evidence: alarm reconciliation validates reports and recovery records before
  expiry and retains alarm state for malformed records. Regression fixtures
  include expired incomplete reports and owner-mediated malformed recovery
  cleanup. OTP 29.1.2 passed 40 registry/lifecycle EUnit tests and six synthetic
  routing cases covering alarms, recovery, cleanup and restart; fmt, compile
  and xref passed.
- [ ] T047 Complete public and operational documentation in `docs/installation.md`, `docs/adr/0022-f26-doic-overload-control.md`, `README.md`, `CHANGELOG.md`, `management/openapi.json` and its synchronized copies, and regenerate `docs/operations/log-events.md` and `docs/operations/alarms.md` from definitions after implementation per plan: documentation and ADR and T030–033 (partial).

## Phase 8: Convergence

- [ ] T048 CRITICAL: Preserve full established peer context in peer-related DOIC integration errors in `src/diameter/opendsc_diameter_cb.erl`, including unavailable registry diagnostics, while preserving the application answer and excluding sensitive protocol values; add failure-path tests per Constitution VIII, US3/AC4 and T035 (contradicts).
- [ ] T049 CRITICAL: Integrate per-transaction DOIC capability negotiation, authorized report processing and loss-based routing into the production paths in `src/diameter/opendsc_service.erl`, `src/diameter/opendsc_diameter_cb.erl`, and `src/peer/opendsc_registry.erl` after their required tests and the F12 answer-time boundary, without relying on test-only context injection per FR-001–006, US1 and T036 (missing).
- [ ] T050 Complete production-path synthetic-peer tests in `test/routing/opendsc_doic_SUITE.erl` for the 20,000-request reduction, forbidden-target exclusion, no-route errors, capability rewriting, authorization and publication races, expiry, recovery, cleanup and answer preservation per US1, SC-001–003 and T037 (partial).
- [ ] T051 Add the supervised readiness and service gate in `src/opendsc_runtime_sup.erl`, `src/opendsc_app.erl`, and `src/lifecycle/opendsc_lifecycle.erl`, keeping management and audit available without Diameter listeners until prerequisites are independently verified and withdrawing readiness and admission on owner loss, lock loss or uncertainty per US2/AC8–9, plan: audited provisioning and startup dependency, and T038 (contradicts).
- [ ] T052 Complete the authority-first sequence lifecycle across `src/diameter/opendsc_doic_sequence_owner.erl`, `src/diameter/opendsc_doic_sequence_store.erl`, and `src/config/opendsc_config_store.erl`, including serialized reservations, uncertain-operation reconciliation, durable publication before emission and admission fencing on exhaustion without sequence wrap or reuse per FR-011, US2/AC9–10 and T039 (partial).
- [ ] T053 Establish and document deployment evidence for the separately operated, linearizable, rollback-resistant sequence authority and independently verified infrastructure fencing required by `specs/026-doic-overload-control/plan.md`; keep Diameter not ready when evidence is unavailable and do not treat TLS, a fingerprint, a mock, a boolean or an operator assertion as proof or invent an unspecified attestation per FR-011, plan: independent sequence authority contract, and T040 (missing).
- [ ] T054 Complete authorized and audited fresh provisioning and recovery through `management/lib/opendsc_management/resources/doic.ex`, the shared command path and the core ledger owner, with live evidence, verified fencing, no mutation on denial or failed audit, uncertain-outcome reconciliation and readiness revalidation per US2/AC8, Constitution XXI and T041 (partial).
- [ ] T055 Integrate shared local Peer OCS and serialized sequence allocation in `src/peer/opendsc_registry.erl` and eligible answer emission in `src/diameter/opendsc_diameter_cb.erl`, including durable refreshes, multi-peer withdrawals, restart reconstruction, capability gating and unchanged admission and answer semantics per FR-007–008, SC-004 and T042 (missing).
- [ ] T056 Complete the configuration, ledger, startup, management and synthetic-peer tests in `test/config/opendsc_doic_config_tests.erl`, `test/peer/opendsc_doic_sequence_store_tests.erl`, `test/lifecycle/opendsc_doic_startup_SUITE.erl`, `test/routing/opendsc_doic_SUITE.erl`, and `management/test/core_services_integration_test.exs`, covering malformed inputs, uncertainty, fencing, restart, exhaustion and withdrawal per US2/AC1–10 and T043 (partial).
- [ ] T057 Complete all four privacy-safe overload event emission paths and end-to-end peer/local event and alarm lifecycle tests in `src/diameter/opendsc_diameter_cb.erl`, `src/peer/opendsc_registry.erl`, and `test/routing/opendsc_doic_SUITE.erl`, including expiry before recovery ends and recovery abatement per FR-009–010, US3, SC-005 and T044 (partial).
- [ ] T058 Run the focused verification in `specs/026-doic-overload-control/quickstart.md` and the Build fast tier in `docs/development/testing.md`, resolve failures and record actual results; verify full F12 acceptance and real authority/fencing evidence before F26 acceptance per SC-001–005, plan: validation and T045 (partial).
- [X] T059 Extend complete versioned DOIC record validation beyond alarm reconciliation to upgrade, lookup, update and cleanup paths in `src/peer/opendsc_registry.erl`, reject malformed records explicitly without crashing or silently clearing alarms, and add focused owner-mediated regression tests per FR-003, FR-009 and T046 (partial).
- [ ] T060 Complete public and operational documentation in `docs/installation.md`, `docs/adr/0022-f26-doic-overload-control.md`, `README.md`, `CHANGELOG.md`, `management/openapi.json` and its synchronized copies, then regenerate the event and alarm catalogues from their definitions per plan: documentation and ADR and T047 (partial).

## Phase 9: Convergence

- [ ] T061 CRITICAL: Preserve full established peer context for peer-related DOIC integration errors, including unavailable registry diagnostics, in `src/diameter/opendsc_diameter_cb.erl` without disclosing protocol values or changing the application answer; add focused failure-path tests in `test/peer/opendsc_doic_registry_tests.erl` per Constitution VIII, US3/AC4 and T048 (contradicts).

  Partial evidence: selected DOIC attempts capture allowlisted context with the
  selected owner and peer ID in the registry's selection transaction. Correlated
  answer and advertisement integration errors retain that context even if
  registry diagnostic delivery fails; a different callback owner is not
  attributed to the selected peer. OTP 29.1.2 passed 50 focused EUnit tests,
  four routing CT cases, fmt, compile and xref. Local-backend and other
  failure paths without a selected-peer snapshot remain open.
- [ ] T062 CRITICAL: Integrate per-transaction DOIC negotiation, authorized report processing and loss-based routing into the production request and answer paths in `src/diameter/opendsc_service.erl`, `src/diameter/opendsc_diameter_cb.erl`, and `src/peer/opendsc_registry.erl` after the required tests and F12 answer-time boundary, without test-only context injection per Constitution IV, FR-001–006 and T049 (missing).
- [ ] T063 Add the supervised readiness and service gate in `src/opendsc_runtime_sup.erl`, `src/opendsc_app.erl`, and `src/lifecycle/opendsc_lifecycle.erl`, keeping management and audit available without Diameter listeners until prerequisites are independently verified and withdrawing readiness and admission on owner loss, lock loss or uncertainty per FR-011, US2/AC8–9, plan: audited provisioning and startup dependency, and T051 (contradicts).
- [X] T064 Reject non-local source-owner PIDs and other invalid ownership in versioned DOIC records before upgrade, lookup, expiry and cleanup in `src/peer/opendsc_registry.erl`; add owner-mediated regressions proving a remote PID cannot cause `is_process_alive/1` to crash the registry or clear alarms per FR-003, FR-009, T046 and T059 (partial).

  OTP 29.1.2 evidence: 42 registry/lifecycle EUnit tests, six synthetic
  routing cases, fmt, compile and xref passed. Remote source, recovery and
  ingress owners are rejected while the registry and existing alarms remain.
  An additional authorization-path regression covers remote routing and ingress
  PIDs before record creation; the same 50 EUnit tests and four routing CT
  cases noted above passed after the fix.
- [ ] T065 Bound transaction-derived Host/Realm OCS and retained sequence tombstone state in `src/peer/opendsc_registry.erl` in accordance with the plan's configured-peer and active-report bounds, without permitting stale reports to reactivate retained associations; exercise distinct-target growth, expiry and cleanup in focused tests per plan: bounded state, FR-003 and T011 (partial).
- [ ] T066 Complete the authority-first sequence lifecycle across `src/diameter/opendsc_doic_sequence_owner.erl`, `src/diameter/opendsc_doic_sequence_store.erl`, and `src/config/opendsc_config_store.erl`, including serialized reservations, uncertain-operation reconciliation, durable publication before emission and admission fencing on exhaustion without sequence wrap or reuse per FR-011, US2/AC9–10 and T052 (partial).
- [ ] T067 Establish and document deployment evidence for the separately operated, linearizable, rollback-resistant sequence authority and independently verified infrastructure fencing required by `specs/026-doic-overload-control/plan.md`; keep Diameter not ready when evidence is unavailable and do not treat TLS, a fingerprint, a mock, a boolean or an operator assertion as proof or invent an unspecified attestation per FR-011, plan: independent sequence authority contract, and T053 (missing).
- [ ] T068 Complete authorized and audited fresh provisioning and recovery through `management/lib/opendsc_management/resources/doic.ex`, the shared command path and the core ledger owner, with live evidence, verified fencing, no mutation on denial or failed audit, uncertain-outcome reconciliation and readiness revalidation per US2/AC8, Constitution XXI and T054 (partial).
- [ ] T069 Integrate shared local Peer OCS and serialized sequence allocation in `src/peer/opendsc_registry.erl` and eligible answer emission in `src/diameter/opendsc_diameter_cb.erl`, including durable refreshes, multi-peer withdrawals, restart reconstruction, capability gating and unchanged admission and answer semantics per FR-007–008, SC-004 and T055 (missing).
- [ ] T070 Complete production-path synthetic-peer tests in `test/routing/opendsc_doic_SUITE.erl` for the 20,000-request reduction, forbidden-target exclusion, no-route errors, capability rewriting, authorization and publication races, expiry, recovery, cleanup and answer preservation per US1, SC-001–003 and T050 (partial).
- [ ] T071 Complete configuration, ledger, startup, management and synthetic-peer tests in `test/config/opendsc_doic_config_tests.erl`, `test/peer/opendsc_doic_sequence_store_tests.erl`, `test/lifecycle/opendsc_doic_startup_SUITE.erl`, `test/routing/opendsc_doic_SUITE.erl`, and `management/test/core_services_integration_test.exs`, covering malformed inputs, uncertainty, fencing, restart, exhaustion and withdrawal per US2/AC1–10 and T056 (partial).
- [ ] T072 Complete all four privacy-safe overload event emission paths and end-to-end peer/local event and alarm lifecycle tests in `src/diameter/opendsc_diameter_cb.erl`, `src/peer/opendsc_registry.erl`, and `test/routing/opendsc_doic_SUITE.erl`, including expiry before recovery ends and recovery abatement per FR-009–010, US3, SC-005 and T057 (partial).
- [ ] T073 Complete public and operational documentation in `docs/installation.md`, `docs/adr/0022-f26-doic-overload-control.md`, `README.md`, `CHANGELOG.md`, `management/openapi.json` and its synchronized copies, then regenerate the event and alarm catalogues from their definitions per Constitution XII, plan: documentation and ADR, and T060 (partial).
- [ ] T074 Run focused verification in `specs/026-doic-overload-control/quickstart.md` and the Build fast tier in `docs/development/testing.md`, resolve failures and record actual results; verify full F12 acceptance and real authority/fencing evidence before F26 acceptance per SC-001–005, plan: validation and T058 (partial).

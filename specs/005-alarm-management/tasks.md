# Tasks: F5 Alarm Management

**Input:** [specification](spec.md), [plan](plan.md),
[research](research.md), [increment](../../docs/increments/F5.md).
Test-first and serialized acceptance are mandatory.

**Wiring status:** Linux F5 application wiring is present, and T025's local
Linux persistence, privacy, capacity, sampler-service, restart, slow-storage
and fault checks passed on pinned OTP 29.1.2. See the acceptance evidence in
[quickstart.md](quickstart.md). This records local feature acceptance, not
production deployment or release acceptance. Production startup continues to
fail closed when history, lock or sampler prerequisites are missing or unsafe.

**Platform scope update (2026-11-12):** Linux is the only supported deployment
target. Completed Windows tasks/results below remain historical compatibility
evidence, not required deployment gates. Their checkboxes are unchanged; this
scope change does not complete T025 or any Linux/release gate. See the
[platform policy](../../docs/installation.md#supported-platform-policy).

## Phase 1: Setup

- [x] T001 Verify local OTP patch and SASL/os_mon contracts, measurement freshness and Windows availability, and record results and pending Linux verification in `specs/005-alarm-management/research.md`.
- [x] T002 Complete definition of ready, operator actions, event fields, API validation and consistency analysis in `docs/increments/F5.md` and `specs/005-alarm-management/`; update for the new persistent-history requirement.

## Phase 2: Foundational contracts

- [x] T003 Write failing alarm configuration validation tests in `test/governance/opendsc_config_tests.erl` for grace, debounce, quiet interval and history capacity.
- [x] T004 Implement validated cold settings in `src/opendsc_config.erl` and `config/sys.config`.
- [x] T005 Write and pass pre-wiring marker lifecycle risk tests on Windows and pinned Linux OTP: concurrent updates/clears, collision, exclusive F5 namespace violations, nonempty unrelated state, handler and event-manager loss, restart reconciliation, bounded state and fault windows. Preserve the default handler and unrelated identities; detect and diagnose namespace violations.
- [x] T006 Implement supervised alarm state ownership, SASL adapter and lifecycle in `src/opendsc_sup.erl`, `src/opendsc_app.erl` and new alarm modules.
- [x] T007 Test and implement F4-compliant transition events and sensitivity definitions in `test/logging/opendsc_events_tests.erl`, `test/logging/opendsc_log_tests.erl`, `src/logging/opendsc_log_events.erl` and `src/logging/opendsc_log.erl`.
- [x] T022 Finalize the selected explicit absolute, release-external history path, versioned schema, privacy projection, durability/log ordering, permissions and failure recovery in the F5 specification, plan, data model, contract and increment.
- [x] T023 Write failing tests for validated history path and independent persistent capacity (default 100000, at least the memory limit); bounded oldest-first compaction/load; durability and log ordering; bounded failure buffering, retries and diagnosed gaps; corruption, truncation, unreadable files and diagnostic behavior; and manager, owner and node restarts.
- [x] T024 Implement the validated settings and OTP-only persistent history with bounded disk records and bounded loading, private storage, explicit durability and diagnosed recovery; never restore active alarms or acknowledgements.
- [x] T025 Verify Linux persistence and privacy on pinned OTP, including file-limit boundaries, persistent sampler service/system restart, slow-storage and fault cases, before accepting F5 application wiring. Local Linux acceptance passed on 2026-11-13; see [quickstart.md](quickstart.md). Windows deployment acceptance is no longer required; retain existing compatibility tests and diagnostics.
- [x] T026 Write failing persistent-history query tests for exact filters, UTC range boundaries, deterministic sequence ordering, bounded pagination, invalid options and cursors, storage outages, recovery gaps on all filtered pages, bounded and explicitly truncated gap metadata, retention eviction and bounded-memory access.
- [x] T027 Implement the documented `history_query/1` in-node API against persistent history while preserving `history(N)` compatibility.
- [x] T028 Add bounded generated malformed-input tests for the history header, frame, JSON record and query decoders, including oversized, truncated and corrupt input, as required by Constitution XI.
- [x] T029 Write Windows application-startup tests proving F5 is explicitly disabled with a diagnostic and no F5 handlers, timers or environmental policy, while existing application behavior remains available.
- [x] T030 Implement the legacy Windows F5-disabled compatibility behavior and diagnostic; retain required persistent history on Linux and do not silently fall back to volatile history.
- [x] T031 Define and test stable transition IDs, versioned record compatibility and privacy-safe replay fields, including records from the existing version-one format.
- [x] T032 Implement bounded, diagnosed replay of recovered retained transition events with stable IDs and at-least-once semantics; verify owner and node crash windows, duplicate IDs, retention and storage failures before wiring.

## Phase 3: User Story 1 - Observe sustained outages

**Independent test:** loopback outage, recovery, flapping and grace produce
only the specified peer/realm transitions.

- [x] T008 [US1] Write failing grace, debounce, timer race and recovery tests in `test/alarms/core/opendsc_alarm_tests.erl` and `test/peer/opendsc_registry_tests.erl`.
- [x] T009 [US1] Implement configured peer and realm state observations and timers in `src/peer/opendsc_registry.erl` and `src/alarms/opendsc_alarm.erl`.
- [x] T010 [US1] Add test-HSS outage and recovery Common Test cases in `test/routing/opendsc_routing_SUITE.erl`.

## Phase 4: User Story 2 - Manage alarm conditions

**Independent test:** repeated raise, escalation, acknowledgement, clear,
history eviction and manager restart preserve the specified occurrence state.

- [x] T011 [US2] Write failing model, API, acknowledgement, history and restart cases in `test/alarms/core/opendsc_alarm_tests.erl`.
- [x] T012 [US2] Implement documented typed API and bounded history in `src/alarms/opendsc_alarm.erl` and its supervised state owner.

## Phase 5: User Story 3 - Diagnose admission and resource issues

**Independent test:** F1 duplicate rejection, capabilities failure and
multiple os_mon disk events produce independently identified alarms.

- [x] T013 [US3] Write failing duplicate quiet-time and capabilities attribution tests in `test/peer/opendsc_registry_tests.erl` and `test/peer/opendsc_peer_SUITE.erl`.
- [x] T014 [US3] Implement duplicate and capabilities condition wiring in `src/peer/opendsc_registry.erl` and alarm modules.
- [x] T015 [US3] Write failing actual SASL environmental set/clear and multiple-disk tests in `test/alarms/core/opendsc_alarm_environment_tests.erl`, `test/alarms/core/opendsc_alarm_environment_recovery_tests.erl` and `test/alarms/disk/opendsc_alarm_disk_discovery_tests.erl`.
- [x] T016 [US3] Implement os_mon mapping, reconciliation and approved hysteresis in alarm modules.

## Phase 6: Documentation and acceptance

- [x] T017 Generate alarm catalogue and add staleness tests in `scripts/gen_catalogues.escript`, `docs/operations/alarms.md` and `test/logging/opendsc_catalogue_tests.erl`.
- [x] T018 Update configuration, API, architecture, ADR, threat model, README, changelog and documentation inventory under `docs/`, `README.md`, `CHANGELOG.md` and `test/fixtures/documentation-inventory.config`.
- [x] T019 Run focused tests, format, compile, xref and Dialyzer; record evidence in `specs/005-alarm-management/quickstart.md`.
- [x] T020 Run serial full EUnit, Common Test and fresh combined coverage; record counts and coverage in `specs/005-alarm-management/quickstart.md`.
- [x] T021 Run documentation and catalogue checks and Spec Kit convergence; record remaining F1/F2/Linux/hosted/release gates in `specs/005-alarm-management/quickstart.md`.

## Dependencies and execution

T001-T002 block implementation; T003 precedes T004; T005 precedes T006;
T022 precedes T023, T023 precedes T024, and T024 precedes T025. T024 and T026
precede T027; T028 precedes T025. The updated T002, T025 and T027 are prerequisites for wiring F5
into the application; T031 precedes T032 and both are also prerequisites for wiring.
T029 precedes T030 as completed compatibility work; neither is a current
Windows deployment acceptance gate.
T007 and the foundation precede the three story phases. Each story's tests
precede its implementation. T017-T018 follow implementation, and T019-T021
run sequentially after documentation. Independent story tests can be authored
in parallel only when files do not overlap; do not run heavy suites concurrently.
The first independently testable slice is US1 after the foundation.

## Phase 7: Convergence

- [x] T033 Classify the remaining full Common Test failures against a controlled baseline and fix any F5-caused compatibility or peer lifecycle regressions without weakening assertions per SC-004 (partial). All 11 failures reproduce on committed baseline `e49cd4d`; no F5-caused regression was found.

## Phase 8: Convergence

- [x] T034 Run the peer, routing and structured-logging regression suites on a clean pinned Linux build; resolve current failures without weakening assertions and record a green result per SC-004 (partial). Peer 77/78 passed with one expected legacy Windows-only F5 compatibility skip; routing 13/13 and logging/event EUnit 17/17 passed. The broader catalogue module's three cross-feature README/roadmap contract failures are recorded in `quickstart.md`.
- [x] T035 Add Linux release-level acceptance using the bundled persistent sampler-unit installer and actual OpenDSC application startup; verify the F5 supervisor and authenticated sampler integration, record the result in `quickstart.md`, and reconcile the open integration status in `plan.md` per plan: persistent sampler application startup (partial). Local package startup passed; production deployment and hosted/release acceptance remain open.

## Phase 9: Convergence

- [X] T036 Reconcile current F5 acceptance and platform summaries in `spec.md`, `plan.md` and `quickstart.md` with FR-015 and the verified T025/T035 results; remove or date-label stale claims that T025 gates remain open or that no persistent unit/application startup was verified, and make the superseded Windows secondary-platform decision unmistakably historical. Preserve dated evidence and keep production-deployment, hosted and release acceptance open per T018/T021 and FR-015. Local T025/T035 acceptance is current; production-deployment, hosted and release acceptance remain open.
- [X] T037 Resolve the three cross-feature README/roadmap catalogue-contract failures recorded by T034: align the exact F1 expectation in `test/logging/opendsc_catalogue_tests.erl` with the authoritative README status, reconcile the F10 status in `README.md` and `docs/project-plan.md` from canonical F10 artifacts, then pass `opendsc_catalogue_tests` and `scripts/check_readme.escript --check` without weakening assertions or disturbing existing F2 work per SC-004, T021 and Constitution XII. The catalogue suite and README/roadmap check passed.

## Phase 10: Convergence

- [X] T038 Reconcile residual F5 progress and acceptance prose in `plan.md` and `quickstart.md` with current T025/T035 evidence and FR-015: date or mark superseded statements that environmental recovery, application/bootstrap wiring, replay, packaged startup or overall acceptance remain incomplete, while preserving production-deployment, hosted and release acceptance as open gates per Constitution XII. Historical checkpoint notes are explicitly scoped; local T025/T035 acceptance is current, while production-deployment, hosted and release acceptance remain open.

## Phase 11: Convergence

- [x] T039 [CRITICAL] Emit standalone disk-sampler operational diagnostics, including launcher failures, as F4-compatible allowlisted JSON events per Constitution VIII; configure and test the `start_clean` service path for stable event fields, privacy filtering and journald-only output. Linux service/logging tests passed; the transient service directs stdout/stderr to journald. See [quickstart.md](quickstart.md).
- [x] T040 Keep durable history encoding and decoding aligned with every alarm type and reason accepted by `opendsc_alarm_defs`; add round-trip and store-level tests so accepted transitions remain durable and do not degrade the history writer per FR-003. The accepted type/reason matrix and both configuration alarms passed codec/store tests; see [quickstart.md](quickstart.md).

## Phase 12: Convergence

- [x] T041 Verify the capacity-scaled history I/O and transition-log deadlines under representative slow Linux storage, including live-transition continuity, bounded retry behavior and recovery; record the test method and measured results in `quickstart.md` per plan: slow-storage acceptance (partial). Controlled sync-latency acceptance passed 18/18 on pinned Ubuntu-24.04 WSL/OTP 29.1.2 with ext4; see [quickstart.md](quickstart.md). This is not a physical storage benchmark.

## Phase 13: Convergence

- [x] T042 Verify the history I/O and transition-log deadlines with a reproducible representative slow-storage profile, not only a test-hook stall; measure latency and verify live-state continuity, bounded retries/gap recovery and durable reload, then record the environment and results in `quickstart.md` per plan: slow-storage acceptance (partial). The four-worker ext4 contention run and history suite passed 18/18 on pinned Ubuntu 24.04 WSL; see [quickstart.md](quickstart.md). This is not physical-storage or production-hardware qualification.

## Phase 14: Convergence

- [x] T043 Record the external blocker for remaining Linux production-deployment, hosted, and release acceptance of F5 persistent history and sampler integration per plan: Linux release/deployment acceptance (partial). No authorized production or hosted target or release deployment access was provided; see [quickstart.md](quickstart.md). These gates remain open.

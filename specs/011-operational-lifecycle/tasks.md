---
description: "Implementation tasks for the F11 operational lifecycle"
---

# Tasks: Operational Lifecycle

F7 external-peer evidence is optional. Historical F7 interoperability tasks
below do not block F11; local synthetic-peer tests are the required protocol
verification basis.

**Input**: Design documents from `specs/011-operational-lifecycle/`

**Prerequisites**: `plan.md`, `spec.md`, `research.md`, `data-model.md`,
`contracts/operations.md`, and `quickstart.md`

**Tests**: Included because the specification requires separate startup,
shutdown, backup/restore, and local synthetic-peer verification.

**Organization**: Tasks are grouped by the four prioritized user stories.

**Governance baseline**: `docs/increments/F11.md` was re-refined before this
spec/plan/task reconciliation. This task list supersedes its earlier draft and
must preserve the increment's readiness and local synthetic-peer verification
requirements; external interoperability evidence is optional.

## Format

- **[P]**: Can run in parallel because it changes a different file and has no
  dependency on incomplete tasks.
- **[USn]**: User-story traceability label; setup, foundational, and polish
  tasks have no story label.
- Test tasks precede implementation tasks within each user story.

## Phase 1: Setup

**Purpose**: Pin the lifecycle integration, prepare the Elixir CLI toolchain,
and register the isolated test root.

- [X] T001 Select an Erlang `systemd` Hex release, smoke-test notify/watchdog behavior on OTP 29.1.2 with logger integration disabled, then pin the exact version and runtime application dependency in `rebar.config`, `rebar.lock`, `config/tooling.lock`, and `src/opendsc.app.src`.
- [X] T002 Add `test/lifecycle` exactly once to the test profile's `extra_src_dirs` and Common Test `ct_opts.dir` in `rebar.config`; keep test roots non-overlapping.
- [X] T002a Pin an exact Elixir 1.20.x patch in `.tool-versions`, lock any external Mix dependencies, and add the minimal `cli/` project/build configuration for the release-local backup CLI. Verify the pinned CLI builds as an escript; keep the Erlang application independent of Elixir.

## Phase 2: Foundational

**Purpose**: Add the shared lifecycle event vocabulary before story-specific
events are emitted.

- [X] T003 Add event-catalogue assertions for all ten required `node.*` event names and payload-free bounded fields in `test/logging/opendsc_events_tests.erl`.
- [X] T004 Define the ten lifecycle events and their allowed fields in `src/logging/opendsc_log_events.erl`; enforce enumerated lifecycle phase/outcome and cause-2 disconnect fields in `src/logging/opendsc_log.erl`; then regenerate and verify `docs/operations/log-events.md` with `scripts/gen_catalogues.escript`.

**Checkpoint**: Shared event names and test roots are ready for story work.

## Phase 3: User Story 1 - Start only when ready (Priority: P1)

**Goal**: Expose truthful local liveness/readiness and make systemd readiness
follow successful configuration and local service startup.

**Independent Test**: Delay or fail a required local startup dependency in a
disposable instance. Verify the core API and systemd never report ready early
or after startup failure, and report ready only after all local requirements
are operational.

### Tests for User Story 1

- [X] T005 [P] [US1] Add EUnit coverage for lifecycle phase transitions, liveness, readiness reasons, and startup-failure behavior in `test/lifecycle/opendsc_lifecycle_tests.erl`.
- [X] T006 [P] [US1] Add loopback Common Test cases for delayed configuration/listener startup and failed startup in `test/lifecycle/opendsc_lifecycle_SUITE.erl`.
- [X] T007 [P] [US1] Add an isolated `Type=notify` readiness and watchdog smoke scenario in `test/lifecycle/opendsc_systemd_SUITE.erl`.

### Implementation for User Story 1

- [X] T008 [US1] Implement explicit READY, STOPPING, STATUS, and watchdog calls through the pinned package in `src/lifecycle/opendsc_systemd.erl`; do not enable its logger integration.
- [X] T009 [US1] Implement the lifecycle status owner in `src/lifecycle/opendsc_lifecycle.erl` with these data-model constraints verbatim: `phase` is a "Monotonic transition; readiness is false except in `ready`"; `liveness` "Reports whether the core lifecycle API can answer"; `readiness_reasons` are "Empty only when configuration is committed and required local services/listeners are operational"; `started_at` "Used only for in-process timing"; `watchdog_state` means "Heartbeat is conditional on core health and shutdown progress".
- [X] T010 [US1] Add the documented local `opendsc:status/0` API with bounded readiness reason codes in `src/opendsc.erl`.
- [X] T011 [US1] Integrate startup and failure transitions in `src/opendsc_app.erl` and `src/opendsc_sup.erl`; emit `node.starting`, and send `READY=1` plus `node.ready` only after committed configuration and required local Diameter services/listeners are confirmed.
- [X] T012 [US1] Add `config/systemd/opendsc.service` with `Type=notify`, `NotifyAccess=main`, watchdog configuration, and a stop timeout that operators can set above the configured drain and peer teardown budgets.

**Checkpoint**: The API and systemd agree on readiness; remote peer
reachability does not gate readiness.

## Phase 4: User Story 2 - Stop with bounded request draining (Priority: P1)

**Goal**: Refuse new work, complete in-flight work within a finite deadline,
fail only deadline-pending requests with 3002, and then disconnect peers.

**Independent Test**: Use connected loopback peers with prompt and delayed
answers. Stop the node and verify new work is rejected, pre-deadline answers
are preserved, pending requests receive 3002, each connected peer receives
cause-2 DPR, and shutdown stays within the configured aggregate bound.

### Tests for User Story 2

- [X] T013 [P] [US2] Add bootstrap-schema tests for `drain_timeout_ms`'s 30000 ms default and inclusive 1000..300000 ms range in `test/config/opendsc_config_schema_tests.erl`; assert it is not mutable operational JSON.
- [X] T014 [P] [US2] Add EUnit tests for drain admission, request accounting, deadline races, terminal outcomes, and priority-alias delivery/queue ordering for lifecycle-control messages when ordinary messages are queued in `test/lifecycle/opendsc_lifecycle_tests.erl`; do not assert that priority messages preempt running work.
- [X] T015 [P] [US2] Add loopback Common Test cases for refusing new connections/requests, answer preservation, 3002 at deadline, cause-2 DPR/DPA timeout, and bounded stop across `test/routing/opendsc_routing_SUITE.erl` and `test/lifecycle/opendsc_systemd_SUITE.erl`; verify real `Type=notify` stop behavior with DPA and no-DPA peers.

### Implementation for User Story 2

- [X] T016 [US2] Add `drain_timeout_ms` as a cold bootstrap application setting with default `30000` and valid range `1000..300000` in `src/config/opendsc_config_schema.erl` and `config/sys.config`; document its source/consumer in the module Configuration table and keep it outside F10's mutable operational JSON.
- [X] T017 [US2] Extend `src/lifecycle/opendsc_lifecycle.erl` with bounded drain state and request accounting, including deadline outcomes and peer disconnect observations.
- [X] T018 [US2] Track each admitted application request through one terminal answer/error, reject new requests once quiescing begins, and cap every public `diameter:call/4` attempt at the remaining monotonic drain time in `src/diameter/opendsc_diameter_cb.erl`; test delayed answers without logging request or AVP contents.
- [X] T019 [US2] Reorder managed shutdown to mark unready and refuse new connections/requests, emit bounded lifecycle events, drain to the monotonic deadline, return 3002 for deadline-pending requests, then stop Diameter transports and join cause-2 DPR/DPA teardown. Use OTP priority aliases only for bounded lifecycle-control messages.

**Checkpoint**: The node reports whether draining completed or forced pending
requests to fail, and does not lose answers completed before the deadline.

## Phase 5: User Story 3 - Back up and restore node state (Priority: P2)

**Goal**: Create online/offline protected backups and recover the complete
configuration/key set without restoring runtime state or publishing partial
restores.

**Independent Test**: With the F10 snapshot boundary available, create online
and offline backups, exercise a pending-persistence timeout, restore a valid
backup, and reject tampered, wrong-key, incomplete, or unsafe archives without
partial publication.

### Tests for User Story 3

- [X] T020 [P] [US3] Add F10 manager tests for one-generation backup snapshots, the fixed non-configurable 30-second persistence wait, and timeout without a published artifact in `test/config/opendsc_config_manager_tests.erl`.
- [X] T021a [P] [US3] Define and record fixed positive bounds for each allowlisted source, including external certificate/key files, plus the 65 MiB encrypted-artifact limit and 64-chunk ceiling in `research.md`, `data-model.md`, and `contracts/operations.md`; derive them from the supported source inventory and AES-GCM chunk framing.
- [X] T021b [P] [US3] Add EUnit boundary and security cases for source/aggregate limits, 1 MiB AES-256-GCM chunk framing, 32-byte credential/data-key wrapping, nonce uniqueness/indexing, authenticated header/chunk/final marker, wrong-key/tamper rejection, manifest/path/mode validation, injected I/O errors, and interrupted restore recovery in `test/lifecycle/opendsc_backup_tests.erl`.
- [X] T022 [P] [US3] Add Common Test scenarios for online/offline backup, successful restore, preserved file modes, excluded runtime state, rejection of artifact destinations inside release/repository roots, service-account ownership/modes (`0700` directory, `0600` artifact and key file), rejection of key files not exactly 32 bytes, rejection of source files exceeding their supported size bounds, source-file identity/metadata mutation during capture with no artifact publication, loopback-only authenticated online RPC, no transmission of key bytes, and failed restore atomicity in `test/lifecycle/opendsc_backup_SUITE.erl`. Common Test passes 7/7 including 31/33-byte key rejection, both oversized source classes, replacement identity, non-loopback rejection, and cookie-authenticated RPC.

### Implementation for User Story 3

- [X] T023 [US3] Add an F10-owned snapshot API and corresponding contract in `src/opendsc_config.erl` and `docs/increments/F10.md`; pin one durable generation, use the fixed non-configurable 30-second persistence wait, and fail without a final artifact on timeout.
- [X] T024 [US3] Implement backup-set creation in `src/lifecycle/opendsc_backup.erl` with the researched versioned 1 MiB AES-256-GCM chunk container, fresh 32-byte per-archive data key wrapped by the exactly 32-byte operator key-file credential, unique 96-bit nonces, authenticated header/chunk-index/final-marker metadata, and the fixed limits established by T021a; reject over-limit backups before publishing. Also enforce these data-model constraints verbatim: `format_version` is positive and "Unsupported versions reject before restore"; `backup_id` is "Unique per artifact"; `created_at` contains "No secret or user-provided text"; `release_version` "Identifies the release that created the backup"; `schema_version` "Identifies the operational configuration schema"; `config_generation` is "One durable generation and its required history/LKG"; `files` are "Only allowlisted bootstrap, operational, history, LKG, certificate and key files"; `files[].relative_path` permits "No absolute paths, traversal, links, or paths outside approved roots"; `files[].mode` must "Preserve regular-file/directory modes; reject setuid/setgid"; `files[].size` "Must match authenticated archive contents"; `files[].sha256` "Detects manifest/content mismatch after decryption"; `encryption` is "Versioned and authenticated; credential material is never serialized". Check bootstrap/certificate/key source identity and metadata before and after capture and publish nothing if they change; publish artifacts only outside release/repository roots.
- [X] T025 [US3] Implement full authentication, safe staging, publication, and recovery-journal restore behavior in `src/lifecycle/opendsc_backup.erl` with these constraints verbatim: `restore_id` is a "Unique transaction identity"; `source_backup_id` "References the validated manifest"; `phase` obeys "A phase transition is journaled before effects"; `staging_root` is on the "Same filesystem as each destination being published"; `prior_files` are "Needed to reverse partial publication"; `journal` is a "Versioned durable record"; `result` has "No success outcome until all required destinations are verified".
- [X] T026 [US3] Implement `create` and `restore` as a release-local Elixir CLI, invoking only documented Erlang core APIs. For online snapshots, use authenticated loopback-only Erlang distribution RPC to the F10 manager; pass the key-file path and have the core open and validate it locally. For offline backup and stopped-node restore, invoke the packaged Erlang backup API locally. Require a service-account-owned key file with mode `0600` and exactly 32 bytes, a service-account-owned `0700` output directory outside release/repository roots, and publish artifacts with mode `0600`; emit `node.backup_created` only after publication and `node.restore_completed` only after verified commit. Package the Elixir CLI/runtime in the release overlay. Never put key contents in argv, environment, logs, or events.

**Checkpoint**: A complete authenticated backup is published only on success;
restore either verifies the complete set or visibly fails and recovers prior
files.

## Phase 6: User Story 4 - Upgrade and roll back a release (Priority: P2)

**Goal**: Install immutable releases side-by-side, migrate configuration,
verify readiness, and restore the exact prior release/configuration on rollback.

**Local synthetic test**: Using local peers, upgrade a disposable
node through a supported schema migration, verify readiness, then roll back
and compare the release identity and canonical configuration digest to the
pre-upgrade values.

### Tests for User Story 4

- [X] T027 [P] [US4] Add release-state and event-order tests for migration failure, startup failure, successful upgrade, and exact rollback comparison in `test/lifecycle/opendsc_release_SUITE.erl`.

### Implementation for User Story 4

- [X] T028 [US4] Add a local bounded release-event handoff in `src/lifecycle/opendsc_lifecycle.erl` for `node.upgrade_started`, `node.upgrade_completed`, and `node.rollback_performed`; accept only bounded phase/outcome/version data and no secrets or payloads.
- [X] T029 [US4] Implement the operator upgrade/rollback workflow in `scripts/interop/f11-lifecycle.sh` and document it in `docs/development/releasing.md`; enforce these release-state constraints verbatim: `current_release` is "Stable active path points to one immutable version directory"; `previous_release` is "Retained until upgrade acceptance completes"; `pre_upgrade_backup` is a "Verified configuration/bootstrap/key set for rollback"; `migration_result` means "Configuration schema migration is explicit"; `readiness_result` means "Upgrade succeeds only after readiness"; `rollback_result` means "Success requires exact pre-upgrade release and configuration comparison". Create and verify the pre-upgrade backup, install immutable versioned releases, switch the active path, migrate schema, check readiness before success, and restore the matching release/configuration on rollback.

**Checkpoint**: Upgrade and rollback events follow actual outcomes; required
protocol acceptance uses local synthetic-peer tests.

## Phase 7: Local synthetic-peer regression tests

**Purpose**: Verify the changed shutdown behavior and release migration path
with local synthetic Diameter peers. External interoperability is optional.

- [ ] T030 [US2] Run local synthetic-peer shutdown tests; verify drain-before-DPR ordering, preservation of pre-deadline answers, 3002 for deadline-pending requests, cause-2 DPR/DPA handling, and bounded teardown, then record the test result.
- [ ] T031 [US4] Run local synthetic-peer upgrade and rollback tests; verify exact pre-upgrade release/configuration identity and record the procedure and result.

## Phase 8: Polish and cross-cutting concerns

**Purpose**: Complete operational documentation, generated inventories, and
the repository acceptance gates.

- [X] T032 Update `docs/operations/lifecycle.md`, `docs/deployment.md`, `docs/configuration.md`, and `docs/security/threat-model.md`, and create `docs/adr/0012-f11-operational-lifecycle.md` with API semantics, systemd setup, bootstrap drain-timeout configuration, backup/restore security, operator recovery procedures, and the F11 lifecycle design decisions.
- [X] T033 Register F11 public documentation and executable examples in `rebar.config` and `test/fixtures/documentation-inventory.config`; ensure public module docs, annotated examples, and generated event catalogue agree with the implementation.
- [ ] T034 Update F11 capabilities and links in `README.md`, add the feature entry to `CHANGELOG.md`, and update F11 status in `docs/project-plan.md` only after all required gates pass; preserve unrelated worktree changes and existing waiver wording.
- [X] T035 Run the ordered acceptance sequence in `docs/development/testing.md`, including pinned-OTP check, format, compile, xref, Dialyzer, same-`REBAR_BASE_DIR` EUnit and Common Test coverage, `rebar3 cover --min_coverage=80`, dependency checks/audit, generated catalogue and README checks, and strict ExDoc; explicitly run `rebar3 eunit --module=opendsc_alarm_defs_tests` to preserve the no-new-alarm gate. Record failures and evidence without claiming blocked F10/F7 gates passed. Results and unresolved gates are recorded in `quickstart.md`.

## Dependencies and execution order

### Phase dependencies

- **Setup (Phase 1)**: No prerequisite; pin the notification dependency before
  application code uses it.
- **Foundational (Phase 2)**: Depends on Setup; event definitions precede every
  lifecycle event emission.
- **US1 (Phase 3)**: Depends on the shared event vocabulary and test profile.
- **US2 (Phase 4)**: Depends on US1 lifecycle state/API and the foundational
  event definitions; final local synthetic-peer validation is T030.
- **US3 (Phase 5)**: Depends on the event vocabulary and F10's manager-owned
  snapshot contract. T020 tests that contract; T023 adds the API before
  T024-T026. T024 depends on T021a bounds, T021b security tests, and T023;
  T025 depends on T024; T026 depends on T024-T025 and T002a. F10's broader
  required local acceptance and ordered repository gates remain dependencies;
  its external interoperability evidence is optional.
- **US4 (Phase 6)**: Depends on US1 readiness and US3 backup/restore; final
  local synthetic-peer validation is T031.
- **F11 acceptance (Phase 7)**: Depends on the shutdown implementation (T019)
  and release workflow (T029); local synthetic results from T030 and T031
  must be recorded before feature acceptance. External interoperability is
  optional evidence.
- **Polish (Phase 8)**: Depends on implementation and the applicable
  acceptance gates; documentation status must not imply unverified acceptance.

### User-story dependencies

- **US1 (P1)**: Starts after Setup and Foundational; no dependency on another
  user story.
- **US2 (P1)**: Starts after US1 because shutdown shares lifecycle readiness,
  status, and systemd control. Local synthetic-peer shutdown tests are
  completed at T030.
- **US3 (P2)**: Can be developed after Foundational. T023 supplies the
  F10-owned snapshot boundary needed by T024-T026; F10's required local
  acceptance remains a dependency before F11 acceptance.
- **US4 (P2)**: Release procedure can be developed after US1 and US3; local
  synthetic-peer upgrade/rollback tests are recorded at T031.

### Parallel opportunities

- T001 and T002 are sequential because they both update `rebar.config`; T002a
  can run independently because it changes the CLI toolchain/project only.
- In US1, T005-T007 can run in parallel; the tests modify separate files.
- In US2, T013-T015 can run in parallel; schema, EUnit, and CT tests are
  separate files.
- In US3, T020-T022 can run in parallel; manager, unit, and integration tests
  are separate files. Implementation follows those tests.
- In US4, T027 can run independently of documentation preparation, but lab
  execution waits for the workflow and required F7 environment.
- Different stories are not wholly independent: US2 uses US1 lifecycle state;
  US4 uses US1 readiness and US3 backup/restore.

## Parallel examples

### User Story 1

```text
T005 lifecycle state EUnit tests: test/lifecycle/opendsc_lifecycle_tests.erl
T006 startup Common Test: test/lifecycle/opendsc_lifecycle_SUITE.erl
T007 systemd smoke suite: test/lifecycle/opendsc_systemd_SUITE.erl
```

### User Story 2

```text
T013 drain schema tests: test/config/opendsc_config_schema_tests.erl
T014 drain state EUnit tests: test/lifecycle/opendsc_lifecycle_tests.erl
T015 loopback drain Common Test: test/routing/opendsc_routing_SUITE.erl and
test/lifecycle/opendsc_systemd_SUITE.erl
```

### User Story 3

```text
T020 F10 snapshot tests: test/config/opendsc_config_manager_tests.erl
T021b backup/restore EUnit tests: test/lifecycle/opendsc_backup_tests.erl
T022 backup/restore Common Test: test/lifecycle/opendsc_backup_SUITE.erl
```

### User Story 4

```text
T027 release and rollback Common Test: test/lifecycle/opendsc_release_SUITE.erl
```

## Implementation strategy

### MVP

Deliver **User Story 1** first: explicit lifecycle state, truthful local
status, startup gating, and systemd `READY=1` only after local readiness.
Validate it independently before moving on. User Story 2 is the next P1
increment; F10 and F7 remain explicit gates for the P2 backup and upgrade
acceptance paths.

### Incremental delivery

1. Complete dependency/test setup and shared event definitions.
2. Deliver and independently validate US1 startup readiness.
3. Deliver and independently validate US2 bounded shutdown.
4. Deliver US3 after the F10 snapshot boundary is available.
5. Deliver US4, then record local synthetic-peer shutdown and
   upgrade/rollback tests.
6. Run Polish tasks and mark feature acceptance only when all required gates
   pass.

## Phase 9: Convergence

- [X] T036 Correct the F11 status in `README.md` and `docs/project-plan.md` to reflect implementation in progress with acceptance gates open, without claiming feature acceptance, per Constitution XII (contradicts).
- [X] T037 Keep the systemd watchdog healthy while bounded drain and peer teardown are progressing; add coverage for a drain lasting longer than the 5-second progress grace and for the configured maximum drain, per SC-003 and the plan's watchdog-health decision (partial).
- [X] T038 Add an online backup Common Test that exercises authenticated loopback distribution RPC, confirms key bytes are never transmitted, and asserts service-account ownership and exact directory/artifact/key modes, per FR-008/FR-009 and US3/AC1 (partial).
- [ ] T039 Run and record a real systemd-host `Type=notify` smoke test for readiness ordering and bounded stop with and without DPA, per SC-001 and plan validation gate 4 (missing). A systemd 255 user manager is present, but `opendsc.service` is not installed; an isolated transient release did not reach READY because the required F5 disk-sampler service was unavailable. A 2026-11-13 recheck found both system and user managers running but no OpenDSC or disk-sampler unit; inspection of user-level systemd paths was denied and not retried. No readiness or stop result is claimed.
- [ ] T040 Run local synthetic-peer shutdown tests and record drain-before-DPR ordering, answer preservation, 3002 handling, cause-2 DPR/DPA, and bounded teardown, per FR-005/FR-006 and SC-002.
- [ ] T041 Run local synthetic-peer upgrade and rollback tests; record the procedure and exact pre-upgrade release/configuration comparison, per FR-011/FR-012 and SC-005.
- [ ] T042 Complete and record the required local F10 acceptance evidence for the manager-owned durable snapshot boundary, including pending-persistence success and timeout behavior, before accepting F11 online backup, per FR-008 and the plan's F10 gate (partial). `rebar3 eunit --module=opendsc_config_manager_tests` passes 9/9, including the pending-persistence wait and timeout/no-artifact cases; F10 acceptance remains open per its local synthetic and ordered repository-acceptance gates. External interoperability evidence is optional.
- [ ] T043 Resolve the failing governance/coverage checks, rerun the ordered acceptance sequence including the alarm-definition gate, and persist test and coverage outcomes without claiming blocked F10/F7 gates passed, per Constitution XI and T035 (partial). The latest isolated run passes format, compile, xref, Dialyzer with a project-local PLT, and release assembly; full EUnit passes 857/857, Common Test passes 267 tests with one platform skip, and fresh-marker coverage passes at 80.60% (7516/9325). The explicit alarm-definition gate passes 5/5, and catalogue, README, and strict ExDoc checks pass. A temporary unpublished clean source snapshot and the explicitly selected pinned OTP root allowed complete dependency checks to pass for both default and test profiles (128 components, 12 shipped); `config/tooling.lock`'s release-root digest was reconciled to the assembled release. Both OSV audits completed for 128 components but returned vulnerable, with the same 11 component identities and 26 advisory references in each profile; see `quickstart.md`. Thus T010 remains open. A validator rebuild attempt exhausted filesystem space during NuGet restore; the previously digest-verified validator binary was reused for the passing inventory checks. A focused EUnit/CT rerun in `REBAR_BASE_DIR=_build/f11-isolated` passed and exported coverage successfully, but does not replace the ordered acceptance sequence. Runtime authorization denied filesystem-space and user-level systemd-path inspection; neither was retried. T039 systemd-host, T040/T041 local synthetic F7 test runs, and T042 broader F10 gates remain open. External interoperability remains optional. See `quickstart.md`.
- [X] T044 **CRITICAL** Correct the stale F11 status in `README.md` and `docs/project-plan.md` to reflect implementation in progress with acceptance gates open, without claiming feature acceptance, per Constitution XII (contradicts).

## Phase 10: Convergence

- [X] T045 Align the backup CLI `parse/1` return type and invalid-command diagnostic with the supported `verify` action, and add an ExUnit regression, per `contracts/operations.md` backup and restore commands (partial).

## Phase 11: Convergence

- [X] T046 **CRITICAL** Correct the README's stale claims that managed F11 lifecycle support is planned and add an accurate F11 Unreleased changelog entry describing implementation without claiming the open systemd, F7, or F10 acceptance gates, per Constitution XII (contradicts).
- [X] T047 Confirm that the existing `contracts/operations.md` defines the lifecycle API, systemd notifications/readiness, shutdown ordering, backup/restore commands, rollback workflow, and event contract specified by plan Phase 1; no new contract was needed.

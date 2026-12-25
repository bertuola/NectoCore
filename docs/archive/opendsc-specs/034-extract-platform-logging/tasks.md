# Tasks: Reusable Platform Logging

**Input**: [spec.md](spec.md), [plan.md](plan.md), [research.md](research.md),
[data-model.md](data-model.md), [logging contract](contracts/logging-composition.md)
and [quickstart.md](quickstart.md).

**Format**: `[P]` marks independent edits to different files with no unfinished
prerequisites. `[US1]`, `[US2]` and `[US3]` map to the three equally P1
stories. All tasks are required. Tests use synthetic data; execute tests that
modify global Logger state serially. Do not mix OTP versions in a build
directory or change unrelated work.

## Phase 1: Setup

- [X] T001 Verify OTP 29.1.2, rebar3 3.28.0 and Elixir/Mix 1.20.5, P1 availability, the shared worktree and the isolated `REBAR_BASE_DIR`; record the exact environment and commands in `specs/034-extract-platform-logging/quickstart.md` without changing tool pins.

## Phase 2: Foundational — baseline, generic mechanisms and publication

**Purpose**: Establish pre-extraction evidence and the shared components
required by every story. Complete the baseline before changing product code.

- [X] T002 [P] Add representative baseline assertions in `test/logging/opendsc_log_tests.erl` for existing API results, levels, permitted and unknown fields, event-specific validation, masking, forged `'$opendsc_normalized'` markers and authorized session hashes using synthetic data.
- [X] T003 [P] Add pre-start catalogue, public catalogue API and explicitly reported `catalogue_unavailable` formatter baseline assertions in `test/logging/opendsc_catalogue_tests.erl`, including representative RFC 3339 UTC microsecond JSON output and normalization only of inherently variable values.
- [X] T004 [P] Add baseline cases in `test/diameter/opendsc_catalogue_registration_SUITE.erl` for identical/conflicting duplicates, missing/malformed providers, concurrent readers seeing only complete paired snapshots, failed replacement and actual owner restart; also assert `publish_table/2` retains a caller-supplied sealed event table that differs from one built from staging, including its existing invalid-input failures.
- [X] T005 [P] Add logger lifecycle baseline cases in `test/lifecycle/opendsc_lifecycle_SUITE.erl` for normal stop, restart and failed startup after partial preparation, including saved formatter, filter identity/order, primary level, audit-handler ownership and explicit restoration errors.
- [X] T006 Run the T002–T005 baseline tests on the unextracted implementation using `specs/034-extract-platform-logging/quickstart.md`; record representative inputs, expected outputs, errors, exact commands and results before product changes, and resolve failures caused by those tests.
- [X] T007 Add test-first owner-neutral catalogue, allowlist, validation, masking and JSON cases in `test/logging/plat_log_tests.erl`: accept synthetic owners other than `platform` and `diameter`; explicitly reject invalid, duplicate and conflicting event contributions without partial success; never allow event data to choose a policy callback.
- [X] T008 Run `test/logging/plat_log_tests.erl` before the new application exists and record the expected missing-implementation failure in `specs/034-extract-platform-logging/quickstart.md`; do not mistake unrelated compilation or environment failures for a valid red test.
- [X] T009 Create `apps/plat_log/src/plat_log.app.src` as a standalone OTP application with only its necessary OTP dependencies and no OpenDSC, Diameter or alarm dependency; add formatter globs for `apps/plat_log/src/` and `apps/opendsc/src/logging/` in `rebar.config`.
- [X] T010 Implement owner-neutral plain-data event-table compilation in `apps/plat_log/src/plat_log_catalogue.erl`: accept an explicit owner set, validate metadata and duplicates/conflicts before returning a sealed table, and preserve explicit errors without storing funs.
- [X] T011 Implement reusable allowlisting, value validation and masking in `apps/plat_log/src/plat_log_event.erl`, taking trusted owner policy and context explicitly rather than hardcoding OpenDSC identity, trace data or owner names.
- [X] T012 Implement reusable JSON value encoding and RFC 3339 UTC microsecond timestamp mechanics in `apps/plat_log/src/plat_log_json_formatter.erl`, leaving OpenDSC runtime-report classification and catalogue-unavailable policy to its adapter.
- [X] T013 Run the new `test/logging/plat_log_tests.erl` and existing catalogue/logging tests, confirming the generic red cases now pass and the unchanged OpenDSC baseline remains intact; record results in `specs/034-extract-platform-logging/quickstart.md`.
- [X] T014 [P] Add a management integration test in `management/test/core_services_integration_test.exs` that checks `plat_log` is loadable from a clean Mix runtime and an existing management operation uses the registered catalogue, without relying on the umbrella development code path.
- [X] T015 [P] Add a self-contained test in `test/lifecycle/opendsc_release_SUITE.erl` that assembles a temporary minimal runtime from the compiled `opendsc` application's declared dependency closure, including included applications, without adding `plat_log` by hand; launch an isolated VM and assert `plat_log` is present and loadable from the fixture, not the umbrella code path. Do not require Mix, a prebuilt production release or new CI setup.
- [X] T016 Run the T014/T015 tests before wiring dependencies using isolated build paths and record the expected missing-application failures in `specs/034-extract-platform-logging/quickstart.md`; do not treat unrelated build or environment failures as valid red tests.
- [X] T017 Wire `plat_log` into `apps/opendsc/src/opendsc.app.src`, `apps/opendsc/rebar.config.script` and `management/mix.exs`, preserving the included Diameter application's startup semantics and existing dependency pins.
- [X] T018 Integrate the application into the existing relx and management runtime staging paths in `rebar.config` and `scripts/stage_management_runtime.escript` where needed, without adding operator settings.
- [X] T019 Re-run T014/T015 from a clean Mix runtime and the temporary minimal runtime fixture, verifying `plat_log` is present and loadable without the umbrella development code path; record commands and results in `specs/034-extract-platform-logging/quickstart.md`.
- [X] T020 Move P1 coordination into `apps/opendsc/src/assembly/opendsc_catalogue_coordinator.erl`: for startup and owner replacement build event and alarm tables from the same sealed staging, then publish one complete `#{staging, events, alarms}` snapshot in one atomic `persistent_term` write; retain the old snapshot on failed replacement.
- [X] T021 Forward publication, snapshot, replacement and clearing APIs in `apps/opendsc/src/logging/opendsc_log.erl` to the coordinator; for legacy `publish_table/2`, publish the supplied sealed event table unchanged with alarms from staging, preserving the existing guards, errors and atomic snapshot even when the table differs from staging.
- [X] T022 Integrate the coordinator with `apps/opendsc/src/assembly/opendsc_assembly_app.erl`, `apps/opendsc/src/platform/nexgen_alarm_catalogue.erl` and `apps/opendsc/src/alarms/opendsc_alarm_store.erl` so readers project from the same snapshot, startup/cleanup ordering is unchanged and no platform code calls Diameter.
- [X] T023 Re-run `test/diameter/opendsc_catalogue_registration_SUITE.erl` and focused lifecycle cases in `test/lifecycle/opendsc_lifecycle_SUITE.erl`; record concurrent complete snapshots, legacy supplied-table parity, failed replacement retention, actual owner restart and failed-start cleanup in `specs/034-extract-platform-logging/quickstart.md`.

**Checkpoint**: Baseline and coordinator are verified; generic mechanisms and
the app are available without changing OpenDSC's observed behavior.

## Phase 3: User Story 1 — Preserve operational logging (P1; MVP)

**Goal**: Preserve existing OpenDSC APIs, logs and privacy while using the
extracted mechanisms.

**Independent test**: Run the T002/T003 baseline cases and existing logging
suites before and after the extraction; compare results, levels, structured
fields, timestamp format, pre-start access and failure diagnostics.

- [X] T024 [US1] Add any missing compatibility regression cases in `test/logging/opendsc_events_tests.erl` for unknown events, malformed metadata, event-specific levels and payload-free errors; run them against the current OpenDSC implementation before changing its event path.
- [X] T025 [US1] Extract OpenDSC-specific identity, trace context, validators, event-specific level and masking policy into `apps/opendsc/src/logging/opendsc_log_policy.erl`, delegating reusable mechanics to `plat_log` without broadening the existing allowlist.
- [X] T026 [US1] Update `apps/opendsc/src/logging/opendsc_log.erl` to use the generic event table and OpenDSC policy while preserving every exported function, fallback, private normalization token, sensitive-key filter and trusted session-hash behavior.
- [X] T027 [US1] Update `apps/opendsc/src/logging/opendsc_json_formatter.erl` to delegate generic formatting while preserving `format/2`, its module identity, nested output, timestamp handling, runtime-report classification and explicit `catalogue_unavailable` report.
- [X] T028 [US1] Verify existing formatter/filter identity and logging integration with `apps/opendsc/src/alarms/opendsc_alarm_log.erl` and `apps/opendsc/src/logging/opendsc_audit_handler.erl`; change these callers only if strictly necessary to preserve their existing behavior.
- [X] T029 [US1] Run `rebar3 eunit --dir=test/logging` and compare the preserved baseline in `test/logging/opendsc_log_tests.erl`, `test/logging/opendsc_catalogue_tests.erl` and `test/logging/opendsc_events_tests.erl`; record exact results and meaningful differences in `specs/034-extract-platform-logging/quickstart.md`.
- [X] T030 [US1] Rebuild the release using `rebar.config` and management runtime using `scripts/build_management.sh`; exercise the extracted OpenDSC logging path from the built runtime without the umbrella development code path and record the command and result in `specs/034-extract-platform-logging/quickstart.md`.

**Checkpoint**: Existing callers and privacy behavior work without migration.
This is the suggested MVP checkpoint, not completion of P2.

## Phase 4: User Story 2 — Reuse logging independently (P1)

**Goal**: Prove a non-Diameter owner can use the logging application without
OpenDSC, Diameter or alarm implementation.

**Independent test**: Run the synthetic owner in a minimal isolated release
that contains only the required OTP applications, `plat_log` and the fixture;
verify registration, emitted JSON, owner-specific privacy and failure cases.

- [X] T031 [US2] Add an isolation acceptance test in `test/logging/plat_log_isolation_tests.erl` that launches `test_apps/plat_log_synthetic`, checks its runtime and code paths contain neither OpenDSC, Diameter nor the OpenDSC alarm implementation, and checks successful logging, masked sensitive input and invalid/conflicting registration errors.
- [X] T032 [US2] Run the new isolation test before creating its fixture and record the expected missing-fixture failure in `specs/034-extract-platform-logging/quickstart.md`; distinguish it from toolchain or dependency failures.
- [X] T033 [US2] Create the minimal fixture application and release configuration in `test_apps/plat_log_synthetic/rebar.config` and `test_apps/plat_log_synthetic/src/plat_log_synthetic.app.src`; package only the required OTP applications, `plat_log` and the fixture, excluding Diameter and OpenDSC code from the runtime.
- [X] T034 [US2] Implement the synthetic provider and trusted policy in `test_apps/plat_log_synthetic/src/plat_log_synthetic.erl`, including distinct owner identity, permitted and sensitive fields, a successful event and invalid/conflicting registrations without partial success.
- [X] T035 [US2] Run `test/logging/plat_log_isolation_tests.erl` against the minimal release and record the runnable command, runtime absence checks, emitted event, privacy and explicit failure outcomes in `specs/034-extract-platform-logging/quickstart.md`.

**Checkpoint**: Independent reuse is proven without relying on an installed
but merely unstarted OpenDSC or Diameter application.

## Phase 5: User Story 3 — Preserve coordinated lifecycle (P1)

**Goal**: Preserve registration, logger restoration, management and release
behavior across startup, stop, failures and owner restart.

**Independent test**: Exercise both owners, invalid registration, actual owner
restart and logger restoration; build and run the existing management and
release integration using the packaged `plat_log` application.

- [X] T036 [US3] Update `management/test/test_helper.exs` and `management/test/support/catalogue_bootstrap.exs` only as required for `plat_log` availability while preserving owner registration, teardown and prior started-application state; run `management/test/catalogue_bootstrap_test.exs` and the T014 integration test.
- [X] T037 [US3] Re-run `test/lifecycle/opendsc_lifecycle_SUITE.erl`, `test/diameter/opendsc_catalogue_registration_SUITE.erl` and `test/logging/opendsc_audit_handler_tests.erl`; verify logger restoration, explicit failure paths, complete snapshot consistency and actual owner restart using `specs/034-extract-platform-logging/quickstart.md`.
- [X] T038 [US3] Run `management/test/core_services_integration_test.exs` and the self-contained runtime fixture in `test/lifecycle/opendsc_release_SUITE.erl` after the US1 event-path extraction; confirm the management operation and application dependency closure still work, recording results in `specs/034-extract-platform-logging/quickstart.md`.

**Checkpoint**: The composed node, management and packaging retain existing
lifecycle behavior with coordinated publication.

## Phase 6: Polish and cross-cutting validation

- [X] T039 [P] Document public modules, functions, types, callbacks, policy ownership and compatibility in `apps/plat_log/src/plat_log_catalogue.erl`, `apps/plat_log/src/plat_log_event.erl`, `apps/plat_log/src/plat_log_json_formatter.erl`, `apps/opendsc/src/logging/opendsc_log_policy.erl` and `apps/opendsc/src/assembly/opendsc_catalogue_coordinator.erl`, including the coordinator's exported functions.
- [X] T040 [P] Write `docs/adr/0025-platform-logging.md` describing the `plat_log` boundary, trusted policy, compatibility facade, legacy publication and coordinated snapshot; register the ADR in existing `rebar.config` ExDoc extras and `test/fixtures/documentation-inventory.config` as required by repository conventions.
- [X] T041 [P] Record the extraction, unchanged logging/privacy behavior and **rolling restart** upgrade class in `CHANGELOG.md`; update the existing platform-track status prose in `README.md` without adding a P2 row to the F1–F26 status table.
- [X] T042 Run the existing management build and release/staging checks from `scripts/build_management.sh` and `rebar.config`; inspect the resulting artifacts and exercise an existing management workflow to prove `plat_log` is present and loadable, recording commands and results in `specs/034-extract-platform-logging/quickstart.md`.
- [X] T043 Run the exact Build fast tier in `.github/workflows/fast.yml` on pinned OTP 29.1.2, rebar3 3.28.0 and Elixir/Mix 1.20.5: formatter, compile, xref, product EUnit and CT groups, and management format/compile/test; use one `REBAR_BASE_DIR` for Erlang tests and record outcomes in `specs/034-extract-platform-logging/quickstart.md`.
- [X] T044 Review the completed work against `specs/034-extract-platform-logging/spec.md` and `specs/034-extract-platform-logging/contracts/logging-composition.md`: confirm parity evidence, isolated runtime, no new events/settings/protocol or durable formats, no platform-to-Diameter call or `plat_log` alarm/OpenDSC dependency, and no funs in project-owned ETS, `persistent_term` or replicated state.
- [ ] T045 At merge, obtain the approved feature tag name and authorization, verify the exact merged commit and create the P2 tag under project policy; record the commit and tag in `specs/034-extract-platform-logging/quickstart.md`. Do not create, move or overwrite a tag before merge or without authorization.

## Dependencies and execution order

- Phase 1 → Phase 2. T002–T005 can be edited in parallel; T006 must finish
  before any product change. T007–T008 establish generic red tests before
  T009–T012, then T013. T014/T015 can be prepared in parallel; T016 verifies
  their red results before dependency wiring T017/T018, followed by T019.
  T004's legacy and concurrent-reader tests run before T020–T022; T023 reruns
  them after the coordinator changes.
- Phase 3 depends on Phase 2. T024 precedes the OpenDSC event-path changes;
  T025 → T026 → T027 → T028 → T029 → T030. The MVP checkpoint requires both
  baseline parity and the clean packaged-runtime proof at T030.
- Phase 4 follows Phase 3: T031 → T032 → T033 → T034 → T035. No production
  app or alarm code may be present in its isolated runtime.
- Phase 5 follows the US1/US2 checkpoints: T036 → T037 → T038. Its management
  and minimal-runtime tests were introduced before dependency wiring in T014/T015;
  its lifecycle and concurrency tests ran before T020–T022 in T004/T005.
- Phase 6 follows all three stories. T039–T041 touch separate files and can
  be prepared in parallel; T042 precedes the fast-tier evidence in T043 and
  the requirement review T044. T045 is strictly post-merge and authorized;
  it does not permit premature tagging. Do not add or extend CI jobs,
  coverage thresholds, inventory checkers or release-verification gates.

## Parallel examples

- **US1**: Prepare baseline tests T002 and T003 in parallel; serialize their
  execution in T006. T024–T030 then follow their listed order.
- **US2**: Fixture tasks T031–T035 are sequential. After Phase 2, the
  isolated fixture can be prepared alongside US1 work in separate files,
  provided its acceptance run waits for the US1 checkpoint.
- **US3**: Prepare shared management and minimal-runtime tests T014/T015 in parallel;
  serialize executions that modify shared runtime or Logger state. US3
  integration T036–T038 follows the earlier dependency wiring.

## Implementation strategy

1. Establish the baseline and shared, tested composition boundary.
2. Complete and independently validate **US1** as the MVP checkpoint.
3. Complete isolated **US2**, then lifecycle and packaging **US3**.
4. Finish cross-cutting documentation, packaging evidence and the Build fast
   tier. P2 is one independently buildable increment; an MVP checkpoint alone
   is not feature acceptance. The deployment upgrade class is rolling restart.

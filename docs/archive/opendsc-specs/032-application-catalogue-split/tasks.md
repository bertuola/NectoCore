---
description: "Implementation tasks for application catalogue ownership"
---

# Tasks: Application Catalogue Split

**Input**: `specs/032-application-catalogue-split/` (spec, plan, research, data model, registration contract, quickstart)

**Format**: `[P]` marks independent tasks that can run concurrently in the same group; `[USn]` identifies the user story. Existing logging and alarm suite sources remain unchanged.

## Phase 1: Setup

- [X] T001 Capture the pre-split complete event and alarm inventories, field metadata and conditional-level outcomes from `src/logging/opendsc_log_events.erl` and `src/alarms/opendsc_alarm_defs.erl` as test data in `test/fixtures/catalogue/`; preserve the baseline for independent parity comparison rather than deriving expected values from the new providers.

## Phase 2: Foundational contracts and test-first coverage

- [X] T002 [P] Create and document `apps/opendsc/src/platform/nexgen_log_events.erl` with the `definitions/0` behavior callback: `events` is a "List of existing event definitions", `fields` a "List of unique field identifiers, paths, meanings, and sensitivity", and `common_fields` an "Ordered list of field identifiers"; preserve each non-empty stable event name and conditional level policy as data.
- [X] T003 [P] Create and document `apps/opendsc/src/platform/nexgen_alarm_defs.erl` with the data-only `definitions/0` behavior callback: `type` is an "Existing atom/type identifier", `severity` is "`critical`, `major`, `minor`, or `warning`", `event_type` is an "Existing X.733 event category", `probable_cause` an "Existing bounded identifier", `specific_problem` and `operator_action` "Existing bounded text", `object_rule` a "Data-only object kind, size bounds, and local-node rule", `raise_condition` and `clear_condition` "Existing bounded text/rule", and `detail_rule` an "Empty map or one allowed reason category".
- [X] T004 Write the single `test/diameter/opendsc_catalogue_registration_SUITE.erl` and synthetic providers under `test/support/` before changing definitions or startup: cover unique ownership and readiness; compare all event and alarm metadata against `test/fixtures/catalogue/`, including conditional levels, 14 alarm types and representative emissions and raise/clear transitions; cover duplicate events and alarms in both orders, missing/empty lists, missing modules/callbacks, invalid results, matching and conflicting shared metadata, and no bootstrap event, readiness or service work on duplicate alarm failure on Linux and the non-Linux compatibility branch. Exercise direct `application:ensure_all_started(opendsc)`, `application:stop(opendsc)`, `opendsc:start/0` failure before event-table publication, repeated start/stop, failed-start cleanup, logger restoration, prerequisite and registration-owner restart ordering, and the non-Linux disabled-alarm branch; verify `opendsc:start/0` returns the original registration error. Test development-root protection with both the legacy and relocated application manifest markers. Before implementation, add generated malformed provider-result and metadata cases for the new registration validation paths to `test/fuzz/opendsc_fuzz_SUITE.erl`, asserting explicit rejection without partial publication or definition-payload leakage. Confirm baseline assertions against original data and new-registration cases fail before implementation.

## Phase 3: User Story 1 — Register definitions by application (P1, MVP)

**Goal**: Each owner contributes its own definitions, with no new platform-to-Diameter call.

**Independent test**: Run the successful-registration cases in `test/diameter/opendsc_catalogue_registration_SUITE.erl`; verify both owners contribute only their own definitions, the node starts and generated catalogues identify every owner.

- [X] T005 [US1] Move the current `src/` tree, preserving subdirectories and module names, to `apps/opendsc/src/`; create `apps/opendsc_diameter/src/opendsc_diameter.app.src` and `apps/opendsc_diameter/src/opendsc_diameter_sup.erl`, and update `rebar.config` and affected build inputs to preserve `include/`, `priv/`, test discovery, dependencies and tool pins. Update `apps/opendsc/src/alarms/opendsc_alarm_roots.erl` to recognize the relocated manifest while retaining legacy project-marker support and protected-root behavior, without modifying existing alarm suites. Update manifest-path consumers including `scripts/dependencies.escript`, `scripts/verify_release.escript`, `scripts/gen_platform_baseline.escript` and `scripts/interop/lab.sh`, and their affected non-alarm tests or fixtures. Preserve baseline generation against both the legacy `src/opendsc.app.src` and relocated `apps/opendsc/src/opendsc.app.src` candidate layouts; retain the legacy-tree case and add a relocated-layout case in `test/fixtures/platform_baseline/run.sh`. All pre-existing runtime modules remain owned by `opendsc`; only the new Diameter supervisor and providers belong to `opendsc_diameter`. Ensure normal clean builds compile provider behaviors without cyclic application dependencies or warnings.
- [X] T006 [P] [US1] Split existing event definitions and metadata into `apps/opendsc/src/logging/opendsc_log_events.erl` and `apps/opendsc_diameter/src/opendsc_diameter_events.erl`; implement `definitions/0`, assign event families in spec FR-002 including the four unprefixed overload events, and preserve names, triggers, fields, sensitivities and levels.
- [X] T007 [P] [US1] Split existing alarm definitions and validation metadata into `apps/opendsc/src/alarms/opendsc_alarm_defs.erl` and `apps/opendsc_diameter/src/opendsc_diameter_alarms.erl`; implement `definitions/0` with exactly the four and ten types in spec FR-005/FR-006 and preserve identity, severity, cause, action and raise/clear rules.
- [X] T008 [US1] Set fixed owner-local lists in `apps/opendsc/src/opendsc.app.src` and `apps/opendsc_diameter/src/opendsc_diameter.app.src`: `event_providers` and `alarm_providers` are each a "Non-empty list of modules in that app's environment", and `owner` is "`platform` or `diameter`"; never expose these lists as product settings.
- [X] T009 [US1] Implement owner-local provider loading in `apps/opendsc/src/opendsc_app.erl` and `apps/opendsc_diameter/src/opendsc_diameter_sup.erl`, and a platform-owned versioned plain-data handoff in `apps/opendsc/src/platform/nexgen_catalogue_staging.erl`; invoke only each owner's listed callbacks, submit both contributions and validate duplicate alarm types before sealing and before bootstrap on Linux and non-Linux, and store no provider functions. Complete duplicate rejection under T022.
- [X] T010 [US1] Build the event table in `apps/opendsc/src/logging/opendsc_log.erl` from submitted owner data as an atomic snapshot with a "positive schema `version`", owner-keyed registration map and `sealed` status; publish platform definitions before `node.starting` and complete the table before Diameter event producers run.
- [X] T011 [US1] Build the alarm table in `apps/opendsc/src/alarms/opendsc_alarm_store.erl` from sealed staging data, version the state and implement `code_change/3` conversion from the old state shape; retain existing alarm state and history and store no functions.
- [X] T012 [US1] Create the composition-only callback and supervisor in `apps/opendsc/src/assembly/opendsc_assembly_app.erl` and `apps/opendsc/src/assembly/opendsc_assembly_sup.erl`, and refactor `apps/opendsc/src/opendsc_app.erl` and `apps/opendsc/src/opendsc_sup.erl` to provide platform bootstrap/child specifications without invoking assembly or Diameter code. Prepare both owners' data before bootstrap; supervise the Diameter registration owner before all existing children under one `rest_for_one` order, preserving those children's relative order. On non-Linux validate alarm data without starting an alarm store.
- [X] T013 [US1] Declare `opendsc_diameter` as an included application in `apps/opendsc/src/opendsc.app.src` and update `rebar.config` release wiring: OTP starts and stops only the primary `opendsc` tree, not the included application separately. Preserve direct `application:ensure_all_started(opendsc)`, `application:stop(opendsc)`, `opendsc:start/0`, bounded shutdown, logger restoration, cleanup and restart behavior; on owner restart replace its prior contribution and revalidate before dependent children restart.
- [X] T014 [US1] Update `scripts/gen_catalogues.escript` to consume owner-local providers and deterministically generate `apps/opendsc/src/platform/opendsc_catalogue_compat.erl`, `docs/operations/log-events.md` and `docs/operations/alarms.md`, identifying owners without changing definition meaning or extending the existing staleness checker.

## Phase 4: User Story 2 — Preserve operational meaning (P1)

**Goal**: Preserve all public catalogue and runtime behavior across the ownership split.

**Independent test**: Run T004's prewritten parity cases against the registered inventories and exercise representative emissions and alarm transitions; run unchanged existing logging and alarm suites.

- [X] T015 [US2] Preserve pre-start merged `events/0`, `lookup/1`, field/sensitivity and `level/2` views in `apps/opendsc/src/logging/opendsc_log_events.erl` using `apps/opendsc/src/platform/opendsc_catalogue_compat.erl`; retain unknown-event behavior without loading or invoking Diameter providers.
- [X] T016 [US2] Preserve pre-start merged `catalogue/0`, `lookup/1`, `valid/3` and `valid_details/1` views in `apps/opendsc/src/alarms/opendsc_alarm_defs.erl` using `apps/opendsc/src/platform/opendsc_catalogue_compat.erl`; retain unknown-alarm and invalid-object behavior without invoking Diameter providers.
- [X] T017 [US2] Route runtime event, field and sensitivity lookups through the registered table in `apps/opendsc/src/logging/opendsc_log.erl` and affected logging callers; preserve emitted fields, privacy rules, common fields and conditional levels instead of consulting the compatibility snapshot.
- [X] T018 [US2] Route runtime alarm lookups and validation through the registered alarm table in `apps/opendsc/src/alarms/opendsc_alarm_store.erl` and affected alarm callers, including history, environment and query paths; preserve existing transitions, managed-object rules and safe detail validation.
- [X] T019 [US2] Add a test-profile-only isolated bootstrap under `test/support/` and integrate it with the existing EUnit/CT selection in `rebar.config` so unchanged standalone logging and alarm suites receive owner-registered tables without starting the complete node, including independent Erlang VMs spawned by those suites such as `test/alarms/core/opendsc_alarm_log_tests.erl`; ensure their code paths can load both owners, without contaminating captured output. Restore registrations, processes and environment afterward, do not interfere with lifecycle/startup tests, and add no production fallback.
- [X] T020 [US2] Run the unchanged logging and alarm EUnit/CT suites identified in `specs/032-application-catalogue-split/quickstart.md`, including the spawned-VM stdout probe in `test/alarms/core/opendsc_alarm_log_tests.erl`, and run the parity cases in `test/diameter/opendsc_catalogue_registration_SUITE.erl`; fix regressions without modifying existing suite sources.

## Phase 5: User Story 3 — Reject conflicting registrations (P1)

**Goal**: Fail visibly before readiness on duplicate, conflicting or missing registrations.

**Independent test**: Run T004's failure cases for identical/conflicting duplicate event names and alarm types, shared metadata conflicts and each missing/invalid provider case; assert explicit payload-free failure before service work or readiness.

- [X] T021 [US3] Validate owner-local lists, provider modules, behavior callbacks and returned data in `apps/opendsc/src/opendsc_app.erl` and `apps/opendsc_diameter/src/opendsc_diameter_sup.erl`; propagate explicit errors and prevent empty or partial success.
- [X] T022 [US3] Reject every repeated event name in `apps/opendsc/src/logging/opendsc_log.erl` and every repeated alarm type in `apps/opendsc/src/platform/nexgen_catalogue_staging.erl` before sealing and before bootstrap on Linux and non-Linux, even for identical definitions or one owner registering twice; return kind, identifier and both owners without definition payload, and avoid partial publication. `apps/opendsc/src/alarms/opendsc_alarm_store.erl` consumes only the sealed, validated alarm contributions.
- [X] T023 [US3] Validate shared event metadata in `apps/opendsc/src/logging/opendsc_log.erl`: accept repeated field identifiers only when path, meaning and sensitivity are identical, and require identical ordered common-field lists and meanings; reject any conflict before publication rather than selecting a weaker sensitivity.
- [X] T024 [US3] Propagate registration failures through startup and readiness in `apps/opendsc/src/assembly/opendsc_assembly_app.erl`, `apps/opendsc/src/assembly/opendsc_assembly_sup.erl` and `apps/opendsc_diameter/src/opendsc_diameter_sup.erl`; roll back partial registration and prevent service work or readiness. In `apps/opendsc/src/opendsc.erl`, preserve the original `{error, Reason}` from `opendsc:start/0` when registration fails before an event table exists, without consulting an absent table or using the compatibility snapshot as a runtime fallback; preserve privacy, failure visibility and logger restoration.
- [X] T025 [US3] Run `rebar3 ct --suite=test/diameter/opendsc_catalogue_registration_SUITE` and verify all success, parity, duplicate, metadata-conflict and missing-registration cases pass without changing existing logging or alarm suites.

## Phase 6: Polish and cross-cutting validation

- [X] T026 [P] Document public provider behaviors, included-application lifecycle and the rolling-restart upgrade class in module docs under `apps/opendsc/src/platform/`, `apps/opendsc/src/assembly/`, `apps/opendsc/src/logging/`, `apps/opendsc/src/alarms/` and `apps/opendsc_diameter/src/`; record the composition-only boundary and registration ownership in `docs/adr/0024-catalogue-registration.md` linked to ADR 0023.
- [X] T027 [P] Add a P1 platform-track status outside the validated F1–F26 status table in `README.md` and describe the catalogue split and rolling-restart upgrade class in `CHANGELOG.md` only when implementation is ready; preserve validated status and waiver wording.
- [X] T028 Save the existing `apps/opendsc/src/platform/opendsc_catalogue_compat.erl` outside the source tree, regenerate using `scripts/gen_catalogues.escript`, and compare saved versus regenerated bytes to detect staleness; compare two regenerations for determinism and run the existing documentation check without extending the checker. Preserve and restore pre-existing worktree edits.
- [X] T029 Run the Build fast tier in `.github/workflows/fast.yml`: validator preparation, `rebar3 fmt --check`, compile, xref, product EUnit and all three CT directory groups, plus management format, warnings-as-errors compile and tests; use pinned OTP/rebar and the same `REBAR_BASE_DIR` for EUnit and CT. Run `rebar3 ct --suite=test/fuzz/opendsc_fuzz_SUITE` as nightly report-only evidence, review and record the result, and do not introduce a new blocking fuzz gate.
- [X] T030 At merge, tag the exact merged commit for this feature in accordance with `.specify/memory/constitution.md` Principle XIII, after confirming the tag name and authorization; do not move an existing tag. Tag `p1-application-catalogue-split` points to merge commit `dd35d5aa1385aa904ed4b0adc7917de39de93e31`.

## Dependencies and execution order

- T001 precedes every definition change. T002 and T003 can run in parallel after T001; complete T004's baseline and failing registration tests before T005–T014 or any startup/table behavior changes.
- US1 depends on the foundation. After T005 establishes paths, T006 and T007 can run in parallel. T008–T014 integrate providers, tables, staged startup and generation; run the US1 independent test after integration.
- US2 uses T004's prewritten tests and depends on US1's providers and tables. Complete T015–T019 before T020; the compatibility snapshot is generated output, not a runtime registration source.
- US3 uses T004's prewritten failure cases and depends on US1 registration and startup integration. Coordinate T021–T024 with US2 because both touch table builders and startup paths; finish T025 after both.
- T026 and T027 can run in parallel after behavior stabilizes. T028 follows generation, T029 follows all implementation and documentation work, and T030 occurs only at merge after the required checks pass.

### Parallel examples

- **US1**: After T005, T006 and T007 modify separate event and alarm provider files.
- **US2**: After T004 and provider integration, prepare event tasks T015/T017 and alarm tasks T016/T018 separately; serialize integration and T020.
- **US3**: T004 covers duplicate-event and duplicate-alarm scenarios in one suite; their implementations can be developed separately only when edits to shared startup paths are coordinated.

## Implementation strategy

Complete setup, contracts, test-first coverage and US1 as the MVP demonstration, then deliver parity (US2) and fail-closed validation (US3). All three stories are P1: do not treat the MVP as release-ready until US2, US3 and the fast tier pass.

## Phase 7: Convergence

- [X] T031 CRITICAL: In `apps/opendsc/src/platform/nexgen_catalogue_loader.erl` and `apps/opendsc/src/logging/opendsc_log.erl`, reject incomplete registered field metadata before publication so an allowed field cannot fall back to `operational` after its sensitivity is omitted; add malformed-provider coverage proving sensitive values remain protected and startup fails without partial publication per Constitution XVI and FR-010/FR-012 (partial).
- [X] T032 Reject a second unsealed submission by the same owner in `apps/opendsc/src/platform/nexgen_catalogue_staging.erl` rather than silently replacing its contributions; preserve the explicit sealed-owner restart replacement path and cover repeated owner registration and restart per T022 (contradicts).
- [X] T033 Allow owner-specific event allowlists to be combined safely without requiring identical `allowed_fields` in every provider; preserve privacy classifications and exact checks for genuinely shared metadata, and test an independently added owner field per FR-001/FR-015 (contradicts).
- [X] T034 Ensure exceptions during platform bootstrap, including logger-configuration failure after catalogue publication, restore prior logger state and clear registered snapshots; test failed direct application start and successful retry per FR-017 and T012–T013 (partial).
- [X] T035 Complete and record the management format, warnings-as-errors compile, and tests required by the Build fast tier under the currently required toolchain, and report any unavailable prerequisites explicitly per T029 (partial).

## Phase 8: Convergence

- [X] T036 CRITICAL: Validate complete event-field sensitivity metadata for every owner contribution accepted by `opendsc_log:replace_owner/2` and table building, including direct plain-data handoffs; reject malformed replacement without publishing or altering the previous snapshot, and test that sensitive fields cannot fall back to `operational` per Constitution XVI and T031 (partial).
- [X] T037 Restore saved logger state and clean up any started supervisor when `opendsc_assembly_app:start/2` encounters an exception after `begin_boot/0` succeeds, including supervisor startup and `complete_boot/2`; test failure cleanup and retry without suppressing the original error per FR-017 and T034 (partial).
- [X] T038 Complete and record the required-toolchain management format, warnings-as-errors compile and tests, obtaining interactive execution approval where required per T029 and T035 (partial).

## Phase 9: Convergence

- [X] T039 Validate complete alarm definitions in plain-data staging and owner replacement before sealing or publication, including direct handoffs that bypass provider loaders; reject malformed contributions explicitly without changing the existing snapshot, and add initial-registration and replacement regression cases proving runtime alarm validation remains usable per FR-012 and plan: validated plain-data handoff (partial).

# Tasks: C1a Manifest and Build Validation

**Input**: Design documents from `/specs/037-c1a-manifest-validation/`

**Prerequisites**: [plan.md](./plan.md), [spec.md](./spec.md), [research.md](./research.md), [data-model.md](./data-model.md), [contracts/necto.manifest.schema.json](./contracts/necto.manifest.schema.json), [quickstart.md](./quickstart.md)

**Tests**: Tests are required because the specification defines negative build and compatibility acceptance scenarios.

**Organization**: Tasks are grouped by user story so each story can be implemented and validated independently.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependencies)
- **[Story]**: Which user story this task belongs to (e.g., US1, US2, US3)
- Include exact file paths in descriptions

## Phase 1: Setup (Shared Infrastructure)

**Purpose**: Establish the feature contract and test fixture structure

- [X] T001 Create the C1a fixture directories for valid and invalid application manifests under `test/governance/fixtures/manifest/`
- [X] T002 [P] Copy the platform-owned manifest contract into `apps/core/necto_core/priv/necto.manifest.schema.json` from `specs/037-c1a-manifest-validation/contracts/necto.manifest.schema.json`
- [X] T003 [P] Add the manifest validation entry point to `scripts/check.sh` so quick and full modes execute it after the OTP version check

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: Core infrastructure that MUST be complete before any user story can be implemented

**CRITICAL**: No user story work can begin until this phase is complete

- [X] T004 Implement application enumeration and manifest loading in `scripts/check_manifest.escript`
- [X] T005 Implement OTP-native structural validation in `scripts/check_manifest.escript`, including required fields, redundancy modes and default, provider fields, store ownership classes, and NF-only `function`
- [X] T006 Implement provider module resolution and application-environment fallback warning in `apps/core/necto_core/src/necto_manifest_provider.erl`
- [X] T007 Implement test provider replacement in `apps/core/necto_core/test/support/necto_test_manifest_provider.erl` for core tests
- [X] T008 Replace path-based application classification in `scripts/check_layers.escript` with manifest `kind` and NF `function` values while preserving core/stack/NF call rules
- [X] T009 Add source-store discovery that excludes `test/`, `_build/`, `deps/`, and `tmp/` paths in `scripts/check_manifest.escript`
- [X] T010 Add catalogue and source declaration indexing for events, alarms, metrics, ETS tables, DETS stores, and management resources in `scripts/check_manifest.escript`

**Checkpoint**: Foundation ready; manifest loading, provider resolution, layer classification, and declaration indexing can support all stories

---

## Phase 3: User Story 1 - Validate Every Application Manifest (Priority: P1) 🎯 MVP

**Goal**: Every application under `apps/` has a present, schema-valid manifest and invalid manifests stop quick builds with application-specific diagnostics

**Independent Test**: Run `scripts/check_manifest.escript test/governance/fixtures/manifest/valid` and `scripts/check_manifest.escript test/governance/fixtures/manifest/invalid`, proving valid manifests pass and missing or malformed manifests fail with the application and affected field

### Tests for User Story 1

> **NOTE: Write these tests FIRST, ensure they FAIL before implementation**

- [X] T011 [P] [US1] Add valid-manifest and missing-manifest fixture tests in `test/governance/opendsc_manifest_validation_tests.erl`
- [X] T012 [P] [US1] Add malformed-field fixture tests for `kind`, `redundancy.default`, and NF-only `function` in `test/governance/opendsc_manifest_validation_tests.erl`
- [ ] T013 [P] [US1] Add build integration assertions that quick mode includes manifest failures in `test/governance/opendsc_governance_tests.erl`

### Implementation for User Story 1

- [X] T014 [P] [US1] Create `apps/core/necto_core/priv/necto.manifest.json` with core kind, redundancy, providers, declarations, and no NF `function`
- [X] T015 [P] [US1] Create `apps/core/necto_log/priv/necto.manifest.json` with core kind, redundancy, providers, declarations, and no NF `function`
- [X] T016 [P] [US1] Create `apps/stacks/necto_diameter/priv/necto.manifest.json` with stack kind, redundancy, providers, and declarations
- [X] T017 [P] [US1] Create `apps/nf/opendsc/priv/necto.manifest.json` with NF kind, function group `dra`, redundancy mode A default, and providers
- [X] T018 [P] [US1] Create `apps/nf/opendsc_diameter/priv/necto.manifest.json` with NF kind, function group `dra`, redundancy mode A default, and providers
- [X] T019 [P] [US1] Create `apps/nf/opendsc_management/priv/necto.manifest.json` with NF kind, function group `dra`, redundancy, providers, metrics, and management declarations
- [X] T020 [P] [US1] Create `apps/nf/opendsc_backup_cli/priv/necto.manifest.json` with NF kind, function group `dra`, redundancy, providers, and management declarations
- [X] T021 [US1] Add application-name and affected-field diagnostics for missing, malformed, and inconsistent manifests in `scripts/check_manifest.escript`
- [X] T022 [US1] Verify the quick build and `scripts/check.sh quick` report every application manifest under `apps/`

**Checkpoint**: User Story 1 is complete; valid manifests pass and missing or malformed manifests fail every build

---

## Phase 4: User Story 2 - Prevent Undeclared Observable Contracts (Priority: P1)

**Goal**: Events, alarms, metrics, stores, and management resources cannot be emitted or created without matching manifest ownership

**Independent Test**: Run fixture and source checks where an event, alarm, metric, named ETS/DETS store, or management resource is absent from or conflicts with the manifest, proving each change fails with the undeclared name or invalid ownership class

### Tests for User Story 2

> **NOTE: Write these tests FIRST, ensure they FAIL before implementation**

- [ ] T023 [P] [US2] Add undeclared-event and undeclared-alarm fixture tests in `test/governance/opendsc_manifest_validation_tests.erl`
- [ ] T024 [P] [US2] Add manifest-entry-missing-catalogue fixture tests in `test/governance/opendsc_manifest_validation_tests.erl`
- [ ] T025 [P] [US2] Add undeclared-store and invalid-store-class fixture tests in `test/governance/opendsc_manifest_validation_tests.erl`
- [ ] T026 [P] [US2] Add metric and management-resource declaration fixture tests in `test/governance/opendsc_manifest_validation_tests.erl`
- [ ] T027 [P] [US2] Add conflicting catalogue-provider fixture tests in `test/governance/opendsc_manifest_validation_tests.erl`

### Implementation for User Story 2

- [ ] T028 [P] [US2] Populate event and alarm declarations in the seven manifest files under `apps/**/priv/necto.manifest.json` from existing catalogue providers
- [ ] T029 [P] [US2] Populate metric declarations in `apps/core/necto_core/priv/necto.manifest.json`, `apps/nf/opendsc/priv/necto.manifest.json`, and `apps/nf/opendsc_management/priv/necto.manifest.json`
- [ ] T030 [P] [US2] Populate owned ETS and DETS stores with `replicated`, `rebuildable`, or `local` classes in the owning application manifests
- [ ] T031 [P] [US2] Populate HTTP method and leading-slash path-prefix declarations in `apps/nf/opendsc_management/priv/necto.manifest.json` without changing existing route registration
- [X] T032 [US2] Implement event/alarm bidirectional catalogue checks in `scripts/check_manifest.escript`
- [X] T033 [US2] Implement metric, named-store, ownership-class, and management-resource checks in `scripts/check_manifest.escript`
- [X] T034 [US2] Add deterministic application-name and declaration-name diagnostics for every inconsistent declaration in `scripts/check_manifest.escript`

**Checkpoint**: User Story 2 is complete; undeclared or conflicting observable and storage contracts fail validation

---

## Phase 5: User Story 3 - Preserve Existing Runtime Behaviour (Priority: P1)

**Goal**: Static manifests supplement rather than replace existing runtime provider behavior, and core tests remain independent of DRA modules

**Independent Test**: Compare existing startup, catalogue, backup, configuration, route, and test outcomes before and after manifest adoption; verify legacy environment fallback warns and core tests pass without DRA code

### Tests for User Story 3

> **NOTE: Write these tests FIRST, ensure they FAIL before implementation**

- [ ] T035 [P] [US3] Add provider precedence and legacy fallback tests in `test/governance/opendsc_manifest_validation_tests.erl`
- [ ] T036 [P] [US3] Add compatibility warning tests in `apps/core/necto_core/test/logging/opendsc_catalogue_tests.erl`
- [ ] T037 [P] [US3] Add core test support assertions that DRA modules are absent from the loaded code path in `apps/core/necto_core/test/support/`
- [ ] T038 [P] [US3] Add regression assertions for existing startup, catalogue, backup, configuration, and route behavior in `test/governance/opendsc_governance_tests.erl`

### Implementation for User Story 3

- [X] T039 [US3] Resolve manifest providers before legacy `application:get_env/3` keys in `apps/core/necto_core/src/necto_config_provider.erl`
- [X] T040 [US3] Add fallback warning emission while preserving existing provider behavior in `apps/core/necto_core/src/necto_manifest_provider.erl`
- [X] T041 [US3] Wire the test provider replacement seam into core test startup in `apps/core/necto_core/test/support/`
- [X] T042 [US3] Preserve existing provider registrations and runtime outcomes for configuration, catalogue compatibility, events, alarms, and backup items
- [ ] T043 [US3] Run existing startup, catalogue, backup, configuration, route, EUnit, Common Test, and Elixir test outcomes without changing their behavior

**Checkpoint**: User Story 3 is complete; existing runtime behavior remains unchanged and core tests run with DRA modules absent

---

## Phase 6: Polish & Cross-Cutting Concerns

**Purpose**: Final documentation, traceability, and repository validation

- [X] T044 [P] Document the manifest provider and test replacement configuration in `apps/core/necto_core/src/necto_config_provider.erl` module documentation
- [X] T045 [P] Update `docs/adr/0023-platform-boundary.md` or add a focused ADR for the manifest as the platform metadata contract
- [X] T046 [P] Update the C1a feature-status row in `README.md` and add the required `CHANGELOG.md` entry
- [X] T047 Run `scripts/check.sh quick` and fix manifest or layer-validation failures
- [ ] T048 Run `scripts/check.sh` and confirm existing EUnit, Common Test, and focused manifest-validation outcomes
- [ ] T049 Run `scripts/check.sh full` and confirm Elixir management tests, build validation, and no DRA module dependency in core test support
- [ ] T050 Execute `specs/037-c1a-manifest-validation/quickstart.md` validation scenarios, including missing, malformed, undeclared, conflicting, and compatibility cases

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: No dependencies; starts immediately
- **Foundational (Phase 2)**: Depends on Setup completion; BLOCKS every user story
- **User Stories (Phases 3-5)**: Depend on Foundational completion
  - Work may proceed in parallel after the foundation is complete
  - Recommended delivery order is P1 US1, P1 US2, P1 US3
- **Polish (Phase 6)**: Depends on all three user stories being complete

### User Story Dependencies

- **User Story 1 (P1)**: Can start after Phase 2; no dependency on US2 or US3
- **User Story 2 (P1)**: Can start after Phase 2; uses manifests and catalogue providers from US1 but remains independently testable
- **User Story 3 (P1)**: Can start after Phase 2; uses provider APIs established by the foundation and does not require C1b lifecycle behavior

### Within Each User Story

- Tests are written and seen to fail before implementation
- Manifest contract and source discovery precede declaration population
- Providers and catalogue data precede bidirectional declaration checks
- Core implementation before compatibility and regression integration
- Story checkpoint before moving to the next priority

---

## Parallel Opportunities

- T002 and T003 can run in parallel with fixture setup
- T006-T010 can proceed independently across provider, layer, store, and catalogue implementation files
- T011-T013, T023-T027, and T035-T038 are independent test additions within their respective story
- T014-T020 can run in parallel because they create separate application manifest files
- T028-T031 can run in parallel across separate manifest declarations and management resources
- T044-T046 can run in parallel for documentation and operator-facing updates

---

## Parallel Example: User Story 1

```text
T011 Valid and missing fixture tests
T012 Malformed-field fixture tests
T013 Quick-build integration assertions

T014 necto_core manifest
T015 necto_log manifest
T016 necto_diameter manifest
T017 opendsc manifest
T018 opendsc_diameter manifest
T019 opendsc_management manifest
T020 opendsc_backup_cli manifest
```

---

## Parallel Example: User Story 2

```text
T023 Undeclared event/alarm tests
T024 Missing catalogue-entry tests
T025 Store declaration tests
T026 Metric and management tests
T027 Conflicting catalogue-provider tests

T028 Event/alarm declarations
T029 Metric declarations
T030 Store declarations
T031 Management declarations
```

---

## Parallel Example: User Story 3

```text
T035 Provider precedence tests
T036 Compatibility warning tests
T037 DRA-absent core test support
T038 Startup/catalogue/backup/configuration/route regression assertions
```

---

## Implementation Strategy

### MVP First (User Story 1 Only)

1. Complete Phase 1: Setup
2. Complete Phase 2: Foundational
3. Complete Phase 3: User Story 1
4. **STOP and VALIDATE**: Run all US1 tests and `scripts/check.sh quick`
5. Deploy only if every application manifest is present and schema-valid

### Incremental Delivery

1. Setup + Foundational → Manifest tooling and provider seams ready
2. Add User Story 1 → Validate present, schema-valid application manifests
3. Add User Story 2 → Reject undeclared or conflicting observable/store contracts
4. Add User Story 3 → Preserve fallback behavior and core test independence
5. Complete polish → Document and run the repository fast tier

### Team Strategy

- Developer A: Manifest schema, fixture tests, and application manifests
- Developer B: Build escript source discovery, declarations, and diagnostics
- Developer C: Provider compatibility, test provider seam, and runtime regressions

---

## Notes

- [P] tasks = different files, no dependencies
- [US1]/[US2]/[US3] labels map tasks to their specification user story
- Every protocol-behavior task preserves existing behavior and cites no new wire protocol change
- Commit after each task or logical group
- Stop at each checkpoint to validate the story independently
- Avoid vague tasks, cross-story dependencies, or tasks outside the C1a/C1b boundary

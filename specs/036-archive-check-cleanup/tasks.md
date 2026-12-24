# Tasks: Archive Check Cleanup

**Input**: `specs/036-archive-check-cleanup/spec.md` and `plan.md`

## Phase 1: Setup

- [X] T001 Confirm historical fixture sources and existing live readers in `test/fixtures/documentation-design/` and `test/governance/`.

## Phase 2: User Story 1 - Separate historical documents (P1)

**Independent test**: The five live design paths remain checked, while all 42
historical files are unchanged in the archive and absent from the fixture.

- [X] T002 [US1] Update the existing live-design assertion in `test/governance/opendsc_examples_tests.erl` first and observe it fail against the old inventory.
- [X] T003 [US1] Preserve the 42 fixture documents in `docs/archive/opendsc-specs/` and remove their duplicate paths from `test/fixtures/documentation-design/`.
- [X] T004 [US1] Remove only the historical paths from `test/fixtures/documentation-inventory.config`.
- [X] T005 [US1] Record the removed checks and requested line in `docs/ledger.md`.

## Phase 3: User Story 2 - Preserve live contracts (P1)

**Independent test**: The existing management, Spec Kit and interop readers
continue using the same fixtures and assertions.

- [X] T006 [US2] Verify retained readers in `apps/nf/opendsc_management/test/openapi_test.exs`, `test/governance/specify_paths_tests.sh` and `test/governance/interop_report_tests.sh`.

## Phase 4: Validation

- [X] T007 Run focused governance validation and verify preserved bytes in `docs/archive/opendsc-specs/` (live-design assertion passes; the full inventory check has a pre-existing README example mismatch).
- [X] T008 Run `scripts/check.sh full` in the isolated checkout and report results.

## Dependencies & Execution Order

T001 precedes both stories. T002 must fail before T003 and T004. T005 can
proceed independently of T003 and T004. T006 is independent of T002–T005.
T007 and T008 follow both stories.

## Parallel Opportunities

After T001, inspect the live readers (T006) while preparing the ledger (T005).
Complete US1 first as the minimal independently verifiable cleanup.

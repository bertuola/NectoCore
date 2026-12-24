# Tasks: Alarm Project Roots

**Input**: [spec.md](spec.md), [plan.md](plan.md)

## Phase 1: Setup

- [x] T001 Review existing root validation and fixtures in `apps/core/necto_core/src/alarms/necto_alarm_roots.erl` and `test/alarms/core/opendsc_alarm_roots_tests.erl`.

## Phase 2: Foundational

No new shared infrastructure is required.

## Phase 3: User Story 1 - Protect the development project

**Goal**: Discover and protect project roots without a DRA-specific marker.
**Independent test**: Run the root EUnit suite with isolated project fixtures.

- [x] T002 [US1] Change fixtures and add failing marker, type and ancestor tests in `test/alarms/core/opendsc_alarm_roots_tests.erl`; run the focused suite and verify failure.
- [x] T003 [US1] Replace the DRA-specific root marker in `apps/core/necto_core/src/alarms/necto_alarm_roots.erl` while preserving traversal and fail-closed behaviour.
- [x] T004 [US1] Update the root fixture in `test/diameter/opendsc_catalogue_registration_SUITE.erl` and run it alongside `test/alarms/core/opendsc_alarm_roots_tests.erl`.

## Phase 4: Polish

- [x] T005 Update `docs/installation.md` with development-root recognition and legacy-layout implications.
- [x] T006 Run `scripts/check.sh full` for the item.

## Dependencies and Execution Order

T001 → T002 → T003 → T004 → T005 → T006. Tests must fail before T003.
This single-story change has no useful parallel implementation opportunity.
The MVP is the complete user story; no additional story is required.

---

description: "Tasks for the platform parity baseline"
---

# Tasks: Platform Parity Baseline

**Input**: `specs/031-platform-parity-baseline/{spec,plan,research,data-model,quickstart}.md` and `docs/increments/P0.md`

**Tests**: P0 explicitly requires test-first, fixture-driven checks of the generator and its failure paths. Do not add a CT suite or alter suite/case declarations or counts. A test-only harness correction is allowed only when needed to collect evidence and must be included in the measured candidate revision.

**Organization**: Tasks are grouped by user story; selecting the measured candidate is a shared prerequisite. Constitution 9.0.0 is adopted; a local tag is a candidate only, and the only authorized `src/` change is application version metadata. Retargeting a local tag requires explicit user authorization; remote pushes require separate authorization.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run concurrently with other marked tasks after their prerequisites, without shared-file edits or conflicting side effects.
- **[US1]**, **[US2]**, **[US3]**: Trace tasks to the corresponding specification story.
- All paths are relative to the repository root unless identified as session artifacts.

## Phase 1: Setup

**Purpose**: Preserve existing work and establish what can safely be frozen.

- [X] T001 Inspect `git status --short --branch`, staged and unstaged changes, untracked files, the current branch, and `specs/031-platform-parity-baseline/`; identify the feature artifacts and any unrelated user work without modifying or discarding it.
- [X] T002 Check local and remote `v1.0.0` references and the `main` revision; record the results in `specs/031-platform-parity-baseline/quickstart.md`. The initial local-tag mismatch was reported; a later explicit authorization permitted retargeting the local tag only. No remote tag was pushed.

## Phase 2: Foundational

**Purpose**: Select the immutable candidate revision before creating the generator, ADR, and report.

- [X] T003 Preserve all pending work: commit the baseline/ADR/spec artifacts, shelf the unrelated generated `test_apps/opendsc_test_eir/rebar.lock`, and verify `main` is clean without discarding unrelated work.
- [X] T004 Select the clean candidate `main` commit `4e2403834fd18ff47af87c6c81a4cb1a7b3dc586` for provisional measurement and record its full SHA and unresolved blockers in `specs/031-platform-parity-baseline/quickstart.md` in the feature worktree, without dirtying the candidate checkout; verify the candidate contains the authorized `1.0.0` application/relx metadata. Do not push `v1.0.0` without separate authorization.
- [X] T005 Prepare an isolated checkout of the exact candidate commit and a fresh `REBAR_BASE_DIR` for provisional evidence; keep the later generator outside that checkout, verify all measured source, test, build and configuration inputs match the candidate, and preserve shared workspace data. Do not mutate or delete a pre-existing worktree or broad `_build` directory.

**Checkpoint**: The candidate commit is fixed and its measured checkout contains no later inputs that affect measurement. The local tag mismatch was later resolved with explicit user authorization, and the validated report is finalized for that revision.

## Phase 3: User Story 1 - Capture a Reproducible Baseline (Priority: P1)

**Goal**: Produce a revision-specific JSON report with declared Common Test inventory, combined line coverage, command outcomes, and interop evidence.

**Independent Test**: Against the candidate checkout, validate provisional evidence's revision, all configured CT directory counts, every required module's line data, independent EUnit/CT/coverage outcomes, and interop status; exercise missing or invalid evidence without publishing a successful report.

### Tests for User Story 1

- [X] T006 [US1] Add fixture-driven checks in `test/fixtures/platform_baseline/` for directory inventories with direct, nested and repeated group references, unused groups, environment-dependent declarations including `OPENDSC_RUN_NETNS`, empty directories, malformed declarations, and duplicate suite names; assert explicit expected counts: `all = [a,b]`, `a = [x,c]`, `b = [x]`, `c = [y]` and unreachable `unused = [z]` yield 3 case references, while `all = [a,a,b]` yields 5. Treat `a`, `b`, `c`, and `unused` as group references and `x`, `y`, `z` as cases; runtime repetition does not multiply counts. Verify failures before implementation.
- [X] T007 [US1] Add fixture-driven checks in `test/fixtures/platform_baseline/` for coverage aggregation with overlapping covered lines, missing/stale EUnit or CT exports, missing instrumentation, invalid or zero executable-line totals, and generated-module exclusions; verify failures before implementing coverage extraction.
- [X] T008 [US1] Add fixture-driven checks in `test/fixtures/platform_baseline/` for verified, failed, unavailable and unverifiable interop evidence, mismatched SHA/workflow/conclusion, checkout HEAD mismatch, modified tracked or unexpected untracked/ignored measurement inputs before collection, input mutation during collection, failed or unrun test/coverage commands, malformed JSON, unwritable output/diagnostic, and synthetic secret/payload inputs. Also test verified candidate-generated inputs and successful parity finalization without release verification, requiring the `not_established` marker. Require explicit unavailable interop where appropriate, nonzero exit and diagnostics without a successful report for incomplete runs, no leaks, and failures before implementation.

### Implementation for User Story 1

- [X] T009 [US1] Create `scripts/gen_platform_baseline.escript` with the `--repo-root`, `--revision`, `--provisional`, `--output`, `--diagnostic`, `--interop-evidence`, and `--finalize` inputs documented in `specs/031-platform-parity-baseline/quickstart.md`, so it runs against the isolated candidate checkout without copying later changes into the measured tree. Before and after collection verify checkout HEAD and all tracked or additional source, test, build and configuration inputs that could affect measurement; reject mismatches or unexpected inputs with nonzero exit and no successful report. Permit generated inputs only when generated and verified from the candidate as part of the run; use direct executable invocation, OTP native JSON, explicit diagnostics, and unchanged dependency pins.
- [X] T010 [US1] Implement CT inventory in `scripts/gen_platform_baseline.escript` using the candidate checkout's `rebar.config` test-profile `ct_opts` and compiled suite `all/0`/`groups/0`; include every configured directory, count each case reference reachable through nested groups per occurrence, including repeated group references, exclude unreachable groups, and do not multiply counts for runtime repetition. Unset `OPENDSC_RUN_NETNS` for inventory and CT execution, and record other non-secret discovery-affecting settings consistently. Reject malformed, ambiguous or incomplete inventories rather than guessing.
- [X] T011 [US1] Implement fresh combined coverage collection in `scripts/gen_platform_baseline.escript`: run `escript scripts/check_otp.escript`, `rebar3 eunit --cover`, `rebar3 ct --cover`, and `rebar3 cover` with the same fresh `REBAR_BASE_DIR`; use the existing `scripts/check_coverage.escript` export/instrumentation pattern, configured `cover_excl_mods`, and OTP line analysis. Preserve each command's outcome, exit status, and diagnostics; do not enforce a new coverage threshold.
- [X] T012 [US1] Implement the `specs/031-platform-parity-baseline/data-model.md` record in `scripts/gen_platform_baseline.escript`: `schema_version` is a required string; `generated_at` is a required UTC timestamp; `baseline` identifies the measured commit and `provisional` or `final` status, with `release_verification` exactly `not_established`; final output requires the local `v1.0.0` target to match; `toolchain` versions match repository pins; `eunit`, `common_test`, and `coverage` each preserve their own outcome and exit status; each CT `directory` is a configured repository-relative path with nonnegative `suite_count` and `declared_case_count`.
- [X] T013 [US1] Implement module and interop validation in `scripts/gen_platform_baseline.escript`: each coverage `module` is unique, `covered_lines` is nonnegative, `executable_lines` is positive, and `percent` is derived in the range 0–100; `interop.status` is exactly `success`, `failure`, or `unavailable`; success requires run identifier/URL, tested commit, operator verification source/time and matching authoritative metadata, failure also requires a reason, unavailable requires a reason, and every supplied run SHA must equal the measured commit. Validate consistency without claiming that offline input proves authenticity; exclude secrets and payloads.
- [X] T014 [US1] Implement provisional output, finalization and atomic publication in `scripts/gen_platform_baseline.escript`: provisional evidence stays at an explicit non-final path; finalization verifies complete evidence and the `v1.0.0` target before writing `docs/baseline/v1.0.0.json`. On incomplete runs, exit nonzero and write a separate diagnostic with per-command passed/failed/not_run status, exit code or null, and cause; never replace a valid report, and print available outcomes plus the error to standard error if diagnostic writing fails.
- [X] T015 [US1] Run the fixture checks in `test/fixtures/platform_baseline/` against `scripts/gen_platform_baseline.escript`; independently verify group counts, combined line arithmetic, and each required negative path, recording commands and outcomes in `specs/031-platform-parity-baseline/quickstart.md`.
- [X] T016 [US1] Record the pinned candidate collection and unavailable interop result in `quickstart.md`: compile exited 0, EUnit 1, Common Test 1, and `rebar3 cover` 0. Common Test completed all 668 cases (652 passed, 13 failed, 3 skipped) and produced `ct.coverdata`; the generator wrote provisional evidence for candidate `4e2403834fd18ff47af87c6c81a4cb1a7b3dc586`. Do not dispatch the workflow or read lab secrets.
- [X] T017 [US1] Independently verify the provisional report's nine configured directory inventories (45 suites, 668 declared cases) and combined per-module line coverage (106 modules; 15,638/19,616 lines, 79.72%). Keep the failed test outcomes and unavailable interop explicit; the report remains provisional.

**Checkpoint**: Candidate evidence remains provisional until local tag alignment and T023 finalization. Unavailable interop is explicit, and completed test/coverage failures remain visible; a completed failing command is never presented as passing.

## Phase 4: User Story 2 - Establish the Platform Boundary (Priority: P2)

**Goal**: Record the platform/Diameter ownership boundary and all 19 traceable platform-to-Diameter pairs without source refactoring.

**Independent Test**: Inspect the candidate source tree and ADR 0023 to confirm every in-scope source directory is classified, all 19 platform-to-Diameter pair endpoints are verifiable, and every pair is identified as violation/debt.

### Implementation for User Story 2

- [X] T018 [P] [US2] Inspect the candidate `src/` tree and `docs/development/architecture.md`; classify every in-scope directory and shared top-level module, and inventory all 19 platform-to-Diameter source-module/target-module pairs, grouping repeated compile-time remote type and runtime call references while excluding comments and documentation-only mentions.
- [X] T019 [US2] Complete `docs/adr/0023-platform-boundary.md` with context, decision, consequences and alternatives; provide 19 independently traceable entries with source module/directory, target module/directory, direction, evidence and rule status. State that platform code must not call or depend on Diameter code immediately and classify all current pairs as violation/debt, not exceptions.
- [X] T020 [US2] Register `docs/adr/0023-platform-boundary.md` in the existing ExDoc extras and group in `rebar.config` and the existing document entry inventory in `test/fixtures/documentation-inventory.config`, following the required new-document conventions without introducing new documentation gates or tests.
- [X] T021 [US2] Review `docs/adr/0023-platform-boundary.md` against the candidate checkout, independently confirm all 19 module-pair dependencies and complete directory classification, and record the review result in `specs/031-platform-parity-baseline/quickstart.md`.

**Checkpoint**: ADR 0023 can be reviewed independently of the generator; no existing coupling has been refactored.

## Phase 5: User Story 3 - Freeze the Baseline Revision (Priority: P3)

**Goal**: Preserve work and leave `main` clean; bind the report to the requested local tag after it matches the candidate, with explicit authorization required for any local retarget.

**Independent Test**: Verify the local tag resolves to the final report's measured SHA, the report preserves all command outcomes, no remote tag was pushed, all prior work is preserved, and `main` is clean.

### Implementation for User Story 3

- [X] T022 Retarget the local `v1.0.0` tag from `ef1e36c223a50f7fc7e4832d6fd5c85cb3c28b42` to measured candidate `4e2403834fd18ff47af87c6c81a4cb1a7b3dc586` after the user's explicit authorization on 2026-12-12. Do not push a remote tag.
- [X] T023 [US3] Finalize the complete candidate report with `scripts/gen_platform_baseline.escript`; verify the final report identifies the matching local tag and revision, retains failed EUnit/CT outcomes and unavailable interop, and states `release_verification: not_established`.
- [X] T024 [US3] Commit the final baseline and evidence updates, then verify `main` is clean, the local tag matches the report, no `src/` behavior changed, and no remote tag was pushed.

**Checkpoint**: The explicitly authorized local `v1.0.0` tag matches the measured candidate and the canonical report is finalized. Failed test outcomes, unavailable interop, and the absence of release verification remain explicit; remote publication is separate.

## Phase 6: Polish & Cross-Cutting Concerns

**Purpose**: Complete documentation and Build-phase validation, then record finalization without changing source behavior.

- [X] T025 [P] Add a concise P0 entry to `CHANGELOG.md` covering baseline evidence tooling and ADR 0023 without altering F1–F26 README status or claiming production/interoperability acceptance.
- [X] T026 Validate `docs/adr/0023-platform-boundary.md` registration and `specs/031-platform-parity-baseline/quickstart.md` external-generator invocation, provisional evidence, interop provenance and explicit tag-gate blocker, including annotated documentation examples where required; record any unavailable check explicitly.
- [X] T027 Record the latest pinned validation in `quickstart.md`: the complete Build fast tier passes (format, compile, xref, 1,659 EUnit tests, all three CT groups, management format/compile, and 600 management tests). The full baseline collection remains distinct and records its nonzero EUnit/CT outcomes, combined coverage, and unavailable interop; do not treat the fast-tier subset as final baseline evidence.
- [X] T028 Record that `docs/baseline/v1.0.0.json` is finalized for the explicitly authorized local tag target, while preserving failed full-collection outcomes, unavailable interop, and `release_verification: not_established`. No dependency pins or source behavior changed; do not claim release acceptance.

## Dependencies & Execution Order

### Phase Dependencies

- **Setup → Foundation**: T001 → T002 → T003 → T004 → T005. T003 preserves work; T004 selects the candidate, not a tag; T005 prevents later tooling from changing measured inputs.
- **US1 and US2**: Both start after T005. T006 → T010, T007 → T011, and T008 → T009 and T013–T014 require fixture checks before the corresponding implementation. T009 precedes T010–T014; T015 follows those implementations; T016 follows T015 and produces the evidence for T017.
- **US2**: T018 → T019 → T020 → T021. A discrepancy from the clarified 19-pair inventory is a stop condition, not permission to fabricate entries.
- **Polish before freeze**: T025 can run independently after T005; T026 follows T019–T020 and T016, T027 follows the generator and ADR changes, and T028 follows T022, T025, T026 and T027.
- **US3 finalization**: T022 follows T017, T021 and T027; explicit user authorization is required for the local retarget and release verification is not required. T023 follows T022. T028 records the final evidence after T023 and T025–T027. T024 commits the resulting artifacts and verifies the clean worktree. T003–T005 select the candidate before finalization.

### User Story Dependencies

- **US1 (P1)**: Depends on the shared candidate checkout (T005), not on US2. Candidate evidence remains provisional until tag alignment and T023 finalization.
- **US2 (P2)**: Depends on T005 for the same source revision, not on US1; its ADR can be reviewed independently.
- **US3 (P3)**: Its final parity report, commit and clean-worktree check depend on US1, US2 and Build validation, not release acceptance.

### Parallel Opportunities

- After T005, T018 (ADR research/draft) and T006–T008 (generator fixtures) operate on separate files and can proceed independently; coordinate T018/T019 before editing the same ADR.
- T025 (`CHANGELOG.md`) can proceed independently of generator and ADR work. Do not run full test or coverage jobs concurrently in the same `REBAR_BASE_DIR`.
- T010–T014 all edit `scripts/gen_platform_baseline.escript` and must be serialized or explicitly coordinated; T016 must not run while measured inputs or the tag are changing.

## Parallel Examples

### User Story 1

While T006–T008 prepare `test/fixtures/platform_baseline/`, the independent T018 ADR inventory can proceed against the frozen `src/` tree; do not parallel-edit the same fixture or generator files.

### User Story 2

T018 drafts `docs/adr/0023-platform-boundary.md` while T025 updates `CHANGELOG.md`; T019 and T020 wait for ADR classification to be settled.

### User Story 3

No mutation is parallel-safe during T023–T024: complete independent evidence review before committing, then verify the clean worktree and tag serially.

## Implementation Strategy

### MVP First

Complete Setup and Foundation, then US1 through T017. Validate provisional evidence against the candidate checkout before finalization; an unavailable interop workflow is explicitly recorded, not called a pass. Retarget the local tag only after explicit user authorization; remote publication remains separately gated.

### Incremental Delivery

1. Select the clean candidate revision without losing work; retain tag conflicts as blockers unless the user explicitly authorizes a local retarget.
2. Deliver and validate US1's generator and revision-bound evidence.
3. Deliver and review US2's boundary ADR against the same revision.
4. Run cross-cutting validation. Finalize only after the local tag matches the
   candidate, either as-is or after explicit user authorization to retarget it.
   For this run, the user authorized a local retarget and the canonical report
   was finalized. Release publication remains separately gated.

## Phase Rules (active phase: Build)

- Run the existing fast tier; do not add CI jobs, coverage thresholds, dependency/tool inventory gates, release-verification gates, or tests of workflow content, pins, or documentation line numbers.
- Register the specifically requested ADR in the existing ExDoc and documentation inventory as required by repository documentation conventions; do not add or extend an inventory enforcement mechanism.
- Do not push the requested tag without separate authorization. A local candidate tag and parity report are not release-gate evidence.
- Stop and report failed or unavailable checks; no success-shaped fallbacks.

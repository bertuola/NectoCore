---

description: "Tasks for the platform parity baseline"
---

# Tasks: Platform Parity Baseline

**Input**: `specs/031-platform-parity-baseline/{spec,plan,research,data-model,quickstart}.md` and `docs/increments/P0.md`

**Tests**: P0 explicitly requires test-first, fixture-driven checks of the generator and its failure paths. Do not add a CT suite or change test source files, which would change the measured inventory.

**Organization**: Tasks are grouped by user story; selecting the measured candidate is a shared prerequisite. Constitution 9.0.0 is adopted; a local tag is a candidate only, and the only authorized `src/` change is application version metadata.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run concurrently with other marked tasks after their prerequisites, without shared-file edits or conflicting side effects.
- **[US1]**, **[US2]**, **[US3]**: Trace tasks to the corresponding specification story.
- All paths are relative to the repository root unless identified as session artifacts.

## Phase 1: Setup

**Purpose**: Preserve existing work and establish what can safely be frozen.

- [X] T001 Inspect `git status --short --branch`, staged and unstaged changes, untracked files, the current branch, and `specs/031-platform-parity-baseline/`; identify the feature artifacts and any unrelated user work without modifying or discarding it.
- [X] T002 Check local and remote `v1.0.0` references and the `main` revision; record the results in `specs/031-platform-parity-baseline/quickstart.md`. If remote status is unavailable or an existing tag points elsewhere, stop and report the blocker; never move, overwrite, or push a tag.

## Phase 2: Foundational

**Purpose**: Select the immutable candidate revision before creating the generator, ADR, and report.

- [X] T003 Preserve all pending work by deliberate commit or shelf, including the P0 planning artifacts in `docs/increments/P0.md`, `docs/project-plan.md`, and `specs/031-platform-parity-baseline/`; verify `main` is clean and do not silently discard or include unrelated user changes.
- [ ] T004 Select the clean candidate `main` commit for provisional measurement and record its full SHA and unresolved blockers in `specs/031-platform-parity-baseline/quickstart.md` in the feature worktree, without dirtying the candidate checkout; verify the candidate contains the authorized `1.0.0` application/relx metadata. Do not push `v1.0.0` without separate authorization.
- [ ] T005 Prepare an isolated checkout of the exact candidate commit and a fresh `REBAR_BASE_DIR` for provisional evidence; keep the later generator outside that checkout, verify all measured source, test, build and configuration inputs match the candidate, and preserve shared workspace data. Do not mutate or delete a pre-existing worktree or broad `_build` directory.

**Checkpoint**: The candidate commit is fixed; the checkout contains no later tracked or untracked inputs that affect measurement. Local candidate tagging and parity finalization are permitted, but do not imply release acceptance.

## Phase 3: User Story 1 - Capture a Reproducible Baseline (Priority: P1)

**Goal**: Produce a revision-specific JSON report with declared Common Test inventory, combined line coverage, command outcomes, and interop evidence.

**Independent Test**: Against the candidate checkout, validate provisional evidence's revision, all configured CT directory counts, every required module's line data, independent EUnit/CT/coverage outcomes, and interop status; exercise missing or invalid evidence without publishing a successful report.

### Tests for User Story 1

- [ ] T006 [US1] Add fixture-driven checks in `test/fixtures/platform_baseline/` for directory inventories with direct, nested and repeated group references, unused groups, environment-dependent declarations including `OPENDSC_RUN_NETNS`, empty directories, malformed declarations, and duplicate suite names; assert explicit expected counts: `all = [a,b]`, `a = [x,c]`, `b = [x]`, `c = [y]` and unreachable `unused = [z]` yield 3 case references, while `all = [a,a,b]` yields 5. Treat `a`, `b`, `c`, and `unused` as group references and `x`, `y`, `z` as cases; runtime repetition does not multiply counts. Verify failures before implementation.
- [ ] T007 [US1] Add fixture-driven checks in `test/fixtures/platform_baseline/` for coverage aggregation with overlapping covered lines, missing/stale EUnit or CT exports, missing instrumentation, invalid or zero executable-line totals, and generated-module exclusions; verify failures before implementing coverage extraction.
- [ ] T008 [US1] Add fixture-driven checks in `test/fixtures/platform_baseline/` for verified, failed, unavailable and unverifiable interop evidence, mismatched SHA/workflow/conclusion, checkout HEAD mismatch, modified tracked or unexpected untracked/ignored measurement inputs before collection, input mutation during collection, failed or unrun test/coverage commands, malformed JSON, unwritable output/diagnostic, and synthetic secret/payload inputs. Also test verified candidate-generated inputs and successful parity finalization without release verification, requiring the `not_established` marker. Require explicit unavailable interop where appropriate, nonzero exit and diagnostics without a successful report for incomplete runs, no leaks, and failures before implementation.

### Implementation for User Story 1

- [ ] T009 [US1] Create `scripts/gen_platform_baseline.escript` with the `--repo-root`, `--revision`, `--provisional`, `--output`, `--diagnostic`, `--interop-evidence`, and `--finalize` inputs documented in `specs/031-platform-parity-baseline/quickstart.md`, so it runs against the isolated candidate checkout without copying later changes into the measured tree. Before and after collection verify checkout HEAD and all tracked or additional source, test, build and configuration inputs that could affect measurement; reject mismatches or unexpected inputs with nonzero exit and no successful report. Permit generated inputs only when generated and verified from the candidate as part of the run; use direct executable invocation, OTP native JSON, explicit diagnostics, and unchanged dependency pins.
- [ ] T010 [US1] Implement CT inventory in `scripts/gen_platform_baseline.escript` using the candidate checkout's `rebar.config` test-profile `ct_opts` and compiled suite `all/0`/`groups/0`; include every configured directory, count each case reference reachable through nested groups per occurrence, including repeated group references, exclude unreachable groups, and do not multiply counts for runtime repetition. Unset `OPENDSC_RUN_NETNS` for inventory and CT execution, and record other non-secret discovery-affecting settings consistently. Reject malformed, ambiguous or incomplete inventories rather than guessing.
- [ ] T011 [US1] Implement fresh combined coverage collection in `scripts/gen_platform_baseline.escript`: run `escript scripts/check_otp.escript`, `rebar3 eunit --cover`, `rebar3 ct --cover`, and `rebar3 cover` with the same fresh `REBAR_BASE_DIR`; use the existing `scripts/check_coverage.escript` export/instrumentation pattern, configured `cover_excl_mods`, and OTP line analysis. Preserve each command's outcome, exit status, and diagnostics; do not enforce a new coverage threshold.
- [ ] T012 [US1] Implement the `specs/031-platform-parity-baseline/data-model.md` record in `scripts/gen_platform_baseline.escript`: `schema_version` is a required string; `generated_at` is a required UTC timestamp; `baseline` identifies the measured commit and `provisional` or `final` status, with `release_verification` exactly `not_established`; final output requires the local `v1.0.0` target to match; `toolchain` versions match repository pins; `eunit`, `common_test`, and `coverage` each preserve their own outcome and exit status; each CT `directory` is a configured repository-relative path with nonnegative `suite_count` and `declared_case_count`.
- [ ] T013 [US1] Implement module and interop validation in `scripts/gen_platform_baseline.escript`: each coverage `module` is unique, `covered_lines` is nonnegative, `executable_lines` is positive, and `percent` is derived in the range 0–100; `interop.status` is exactly `success`, `failure`, or `unavailable`; success requires run identifier/URL, tested commit, operator verification source/time and matching authoritative metadata, failure also requires a reason, unavailable requires a reason, and every supplied run SHA must equal the measured commit. Validate consistency without claiming that offline input proves authenticity; exclude secrets and payloads.
- [ ] T014 [US1] Implement provisional output, finalization and atomic publication in `scripts/gen_platform_baseline.escript`: provisional evidence stays at an explicit non-final path; finalization verifies complete evidence and the `v1.0.0` target before writing `docs/baseline/v1.0.0.json`. On incomplete runs, exit nonzero and write a separate diagnostic with per-command passed/failed/not_run status, exit code or null, and cause; never replace a valid report, and print available outcomes plus the error to standard error if diagnostic writing fails.
- [ ] T015 [US1] Run the fixture checks in `test/fixtures/platform_baseline/` against `scripts/gen_platform_baseline.escript`; independently verify group counts, combined line arithmetic, and each required negative path, recording commands and outcomes in `specs/031-platform-parity-baseline/quickstart.md`.
- [ ] T016 [US1] Independently check the interop workflow result against authoritative GitHub Actions API metadata for repository, workflow path, event, branch, completed conclusion, run URL and candidate SHA; record verification source/time or an explicit unavailable reason, without dispatching a workflow or reading lab secrets. Run `scripts/gen_platform_baseline.escript` against the isolated candidate checkout to a session-scoped provisional report; record command outcomes and blockers in `specs/031-platform-parity-baseline/quickstart.md`.
- [ ] T017 [US1] Independently compare the provisional report from `scripts/gen_platform_baseline.escript` against the candidate checkout's configured CT directories, declared cases and discovery environment, combined coverage exports, candidate SHA and verified interop evidence; verify 100% of in-scope handwritten modules are represented, the JSON parses, and outcomes do not imply skipped or failed tests passed.

**Checkpoint**: US1 evidence remains provisional until T022; unavailable interop is explicit, and test/coverage failures remain visible and block a complete-baseline claim.

## Phase 4: User Story 2 - Establish the Platform Boundary (Priority: P2)

**Goal**: Record the platform/Diameter ownership boundary and the nine traceable current couplings without source refactoring.

**Independent Test**: Inspect the candidate source tree and ADR 0023 to confirm every in-scope source directory is classified, all nine coupling endpoints/directions are verifiable, and every platform-to-Diameter dependency is identified as violation/debt.

### Implementation for User Story 2

- [ ] T018 [P] [US2] Inspect the candidate `src/` tree and `docs/development/architecture.md`; classify every in-scope directory and shared top-level module, and inventory each distinct directed source-module/target-module dependency pair, grouping its compile-time and runtime references, in `docs/adr/0023-platform-boundary.md`. If the inventory is not exactly nine, record the discrepancy and stop rather than inventing or omitting couplings.
- [ ] T019 [US2] Complete `docs/adr/0023-platform-boundary.md` with context, decision, consequences and alternatives; provide nine independently traceable entries with source module/directory, target module/directory, direction, evidence and rule status. State that platform code must not call or depend on Diameter code immediately and classify current contrary dependencies as violation/debt, not exceptions.
- [ ] T020 [US2] Register `docs/adr/0023-platform-boundary.md` in the existing ExDoc extras and group in `rebar.config` and the existing document entry inventory in `test/fixtures/documentation-inventory.config`, following the required new-document conventions without introducing new documentation gates or tests.
- [ ] T021 [US2] Review `docs/adr/0023-platform-boundary.md` against the candidate checkout, independently confirm its nine module-pair dependencies and complete directory classification, and record the review result or discrepancy in `specs/031-platform-parity-baseline/quickstart.md`.

**Checkpoint**: ADR 0023 can be reviewed independently of the generator; no existing coupling has been refactored.

## Phase 5: User Story 3 - Freeze the Baseline Revision (Priority: P3)

**Goal**: Preserve work and leave a clean `main` with the requested local tag bound to the measured revision.

**Independent Test**: Verify the tag resolves to the report's measured SHA, all prior work remains committed or shelved, no `src/` file changed except authorized application version metadata, and `main` has no uncommitted changes after the evidence commit.

### Implementation for User Story 3

- [ ] T022 [US3] Verify constitution 9.0.0 adoption, candidate ancestry from `main`, and that the candidate's application and relx versions are both `1.0.0`, then create or reuse local `v1.0.0` at that SHA without moving or pushing any tag. Finalize complete provisional parity evidence to `docs/baseline/v1.0.0.json` with `release_verification` set to `not_established`, and verify tag and report match. Record in `specs/031-platform-parity-baseline/quickstart.md` that this is not release acceptance; release publication remains blocked until its own gates succeed. Otherwise stop and record the blocker.
- [ ] T023 [US3] Commit the reviewed generator, fixture data, ADR, documentation registrations, changelog, generated report, and feature evidence on `main` as a follow-up to the tagged measurement commit, preserving unrelated work and using the required DCO sign-off and Copilot co-author trailer.
- [ ] T024 [US3] Verify `git status --short --branch` reports clean `main`, all pre-existing work remains committed or shelved, and `git diff` between the measured tag and final commit shows no changes under `src/`; record verification without introducing a new uncommitted edit.

**Checkpoint**: `v1.0.0` remains on the measured source revision; the evidence is in a later commit, avoiding a self-referential commit hash.

## Phase 6: Polish & Cross-Cutting Concerns

**Purpose**: Complete documentation and the Build-phase validation before the US3 follow-up commit.

- [ ] T025 [P] Add a concise P0 entry to `CHANGELOG.md` covering baseline evidence tooling and ADR 0023 without altering F1–F26 README status or claiming production/interoperability acceptance.
- [ ] T026 Validate `docs/adr/0023-platform-boundary.md` registration and `specs/031-platform-parity-baseline/quickstart.md` external-generator invocation, provisional evidence, interop provenance and explicit tag-gate blocker, including annotated documentation examples where required; record any unavailable check explicitly.
- [ ] T027 Run the existing fast-tier sequence from `docs/development/testing.md` and `.github/workflows/fast.yml`: `rebar3 fmt --check`, `rebar3 compile`, `rebar3 xref`, product EUnit and CT selectors, and management format/compile/test. Record exact commands, pinned versions, exit statuses and failures in `specs/031-platform-parity-baseline/quickstart.md`; do not treat unavailable tools or failing checks as passes.
- [ ] T028 After T022, verify `docs/baseline/v1.0.0.json`, `docs/adr/0023-platform-boundary.md`, `scripts/gen_platform_baseline.escript`, `rebar.config`, `test/fixtures/documentation-inventory.config`, and `CHANGELOG.md` are the intended changes; confirm no dependency pin or unauthorized `src/` changes and no release-gate weakening, and complete T026–T027 before T023.

## Dependencies & Execution Order

### Phase Dependencies

- **Setup → Foundation**: T001 → T002 → T003 → T004 → T005. T003 preserves work; T004 selects the candidate, not a tag; T005 prevents later tooling from changing measured inputs.
- **US1 and US2**: Both start after T005. T006 → T010, T007 → T011, and T008 → T009 and T013–T014 require fixture checks before the corresponding implementation. T009 precedes T010–T014; T015 follows those implementations; T016 follows T015 and produces the evidence for T017.
- **US2**: T018 → T019 → T020 → T021. The nine-coupling discrepancy is a stop condition, not permission to fabricate entries.
- **Polish before freeze**: T025 can run independently after T005; T026 follows T019–T020 and T016, T027 follows the generator and ADR changes, and T028 follows T022, T025, T026 and T027.
- **US3 finalization**: T022 follows T017, T021 and T027; it does not require successful release verification. T023 follows T022 and T025–T028; T024 follows T023. T003–T005 select a provisional candidate before other stories generate artifacts, not a tag.

### User Story Dependencies

- **US1 (P1)**: Depends on the shared candidate checkout (T005), not on US2. Its evidence is provisional until T022.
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

Complete Setup and Foundation, then US1 through T017. Validate provisional evidence against the candidate checkout before finalization; an unavailable interop workflow is explicitly recorded, not called a pass.

### Incremental Delivery

1. Select the clean candidate revision without losing work or moving an existing tag.
2. Deliver and validate US1's generator and revision-bound evidence.
3. Deliver and review US2's boundary ADR against the same revision.
4. Run cross-cutting validation. After amendment adoption, create the local candidate tag, finalize the parity report and complete US3's follow-up commit and clean-`main` verification. Release publication remains separately gated.

## Phase Rules (active phase: Build)

- Run the existing fast tier; do not add CI jobs, coverage thresholds, dependency/tool inventory gates, release-verification gates, or tests of workflow content, pins, or documentation line numbers.
- Register the specifically requested ADR in the existing ExDoc and documentation inventory as required by repository documentation conventions; do not add or extend an inventory enforcement mechanism.
- Do not push the requested tag without separate authorization. A local candidate tag and parity report are not release-gate evidence.
- Stop and report failed or unavailable checks; no success-shaped fallbacks.

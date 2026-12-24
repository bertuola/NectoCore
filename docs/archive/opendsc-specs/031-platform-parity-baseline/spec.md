# Feature Specification: Platform Parity Baseline

**Feature Branch**: `031-platform-parity-baseline`

**Created**: 2026-12-11

**Status**: Draft

**Input**: User description: "Freeze OpenDSC as the parity baseline for the platform split. Commit or shelve all uncommitted work so main is clean, tag v1.0.0, and record a baseline file with the number of Common Test suites and cases per directory, line coverage per module, and the interop workflow result. Write ADR 0023 describing the platform boundary: which directories are platform, which are Diameter, the nine current couplings, and the rule that platform code must not call Diameter code. No source behaviour changes."

## Clarifications

### Session 2026-12-11 - Coupling inventory correction

- The initially stated count of nine does not match the agreed directory
  ownership and source dependency inventory. The user authorized correcting
  the inventory to 17 platform-to-Diameter module pairs. A subsequent source
  audit found two additional executable dependencies omitted from that
  inventory: `opendsc_sup` to `opendsc_pseudonym_keys`, and
  `opendsc_runtime_sup` to `opendsc_service`. The corrected complete inventory
  is therefore 19 pairs. The root `opendsc` facade and `src/routing/` are
  platform; only `src/diameter/` is Diameter. Count compile-time remote type
  references and runtime module calls, group repeated references by
  source/target pair, and exclude comments and documentation-only mentions.
  The documentation-only service reference in `opendsc_registry` is not a
  dependency.

### Session 2026-12-11

- Q: Should the platform-to-Diameter prohibition apply immediately to existing code, or only after the platform split? → A: Adopt the rule immediately; record any existing reverse dependencies as violations/debt, with no source refactoring in this baseline.
- Q: Should the per-directory Common Test case count represent cases declared by the suites, or cases actually executed in the run? → A: Count declared cases from suite/group definitions and report the CT run outcome separately.
- Q: How are repeated case references and groups unreachable from `all/0` counted? → A: Count each reference reached through `all/0`, including repeated references to a case or group; exclude unreachable groups. Runtime repetition does not multiply the declared count.
- Q: May the application and relx release versions be aligned for `v1.0.0`? → A: Yes; changing `src/opendsc.app.src` version metadata and the relx version is explicitly authorized. Protocol and product logic remain unchanged. The existing release workflow may be investigated and revised without bypassing its checks or pushing a tag.
- Q: Must the parity report await release verification? → A: No; once its own evidence is complete and the local tag matches, the parity report may be final. It MUST state that release verification is not established; it is not a release artifact or release-acceptance evidence.

### Session 2026-12-12 - Existing tag conflict

- Initially, local `v1.0.0` pointed to `ef1e36c223a50f7fc7e4832d6fd5c85cb3c28b42`, while the corrected measurement candidate was `4e2403834fd18ff47af87c6c81a4cb1a7b3dc586`. The report was kept provisional pending a decision.

### Session 2026-12-12 - Local tag retarget authorization

- After the mismatch and consequences were explained, the user explicitly authorized moving the **local** `v1.0.0` tag to `4e2403834fd18ff47af87c6c81a4cb1a7b3dc586` and finalizing the report. This authorization does not include pushing or changing any remote tag. Failed test outcomes and unavailable interop remain recorded; finalization does not establish release verification.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Capture a Reproducible Baseline (Priority: P1)

As a maintainer preparing the platform split, I need a recorded, revision-specific test and interoperability baseline so later changes can be compared against the same starting point.

**Why this priority**: Without an attributable baseline, parity and regressions cannot be assessed consistently.

**Independent Test**: Review the baseline record and verify its commit identity, Common Test suite and case counts grouped by test directory, line coverage for every measured module, and interop workflow outcome.

**Acceptance Scenarios**:

1. **Given** a selected baseline revision, **When** its baseline record is reviewed, **Then** every Common Test suite and case is counted under its directory and every measured module has a line-coverage value.
2. **Given** an interop workflow run for the baseline revision, **When** its result is recorded, **Then** the workflow status and run reference identify the measured revision; if the run cannot be performed, the record says so and gives the reason rather than implying success.

### User Story 2 - Establish the Platform Boundary (Priority: P2)

As a maintainer splitting the platform from Diameter responsibilities, I need one architecture decision record that makes the current boundary and allowed dependency direction explicit.

**Why this priority**: The split needs an agreed map of existing ownership and dependencies before code is moved.

**Independent Test**: Review ADR 0023 and verify it classifies the relevant directories, lists all 19 observed platform-to-Diameter pairs with their endpoints and evidence, and states the platform-to-Diameter prohibition.

**Acceptance Scenarios**:

1. **Given** the current source layout, **When** ADR 0023 is reviewed, **Then** platform and Diameter directories are explicitly distinguished and all 19 current platform-to-Diameter pairs are individually traceable to their source and target.
2. **Given** the stated boundary rule, **When** a dependency is classified, **Then** the prohibition applies immediately; any pre-existing platform-to-Diameter dependency is explicitly identified as a violation/debt, not presented as compliant or temporarily permitted.

### User Story 3 - Freeze the Baseline Revision (Priority: P3)

As a maintainer, I need pending work preserved and `main` clean; if an existing tag conflicts with the selected candidate, the conflict must be reported and any local retarget requires my explicit authorization.

**Why this priority**: A stable reference makes the captured results usable by future platform work.

**Independent Test**: Verify that `main` has no uncommitted changes, existing work was committed or shelved, and the final report's revision matches the local `v1.0.0` tag. If the tag initially conflicts, verify that it remains provisional unless explicit local-retarget authorization is given.

**Acceptance Scenarios**:

1. **Given** pending work on the working tree, **When** the baseline is frozen, **Then** that work is preserved and `main` is clean; no work is silently discarded.
2. **Given** the requested `v1.0.0` tag already points to the selected revision, **When** finalization completes, **Then** the report and tag identify that revision.
3. **Given** the existing `v1.0.0` tag points elsewhere, **When** the conflict is reported, **Then** the candidate report remains provisional unless the user explicitly authorizes retargeting the local tag; after authorization, finalization may publish the canonical report for the matching revision.

### Edge Cases

- If an existing `v1.0.0` tag points to a different revision, report the conflict and keep evidence provisional unless the user explicitly authorizes retargeting the local tag. A local retarget does not authorize a remote push.
- If tests or coverage collection cannot complete, preserve their outcomes and causes in a separate incomplete-run diagnostic; never replace an existing valid baseline with incomplete evidence.
- A completed test command that exits nonzero is measured evidence, not a collection-incomplete condition, when required inventory and coverage artifacts are valid. Record its `failed` outcome and exit status; never convert it to `passed`.
- If interop evidence is unavailable or cannot be verified against its workflow run, record it as unavailable with the reason; never claim an unverified result.
- If the source inventory differs from 19 platform-to-Diameter module pairs under the clarified ownership and dependency rule, report the discrepancy and reconcile it before publishing ADR 0023.
- If pending work cannot be safely committed or shelved, preserve it and do not claim that `main` is clean or the baseline is frozen.
- Constitution 9.0.0 was adopted in PR #14. An unverified local tag is a candidate, not an accepted release; a remote tag push still requires separate authorization.
- If the measured checkout's HEAD or measurement inputs do not match the selected revision before or after collection, reject the run rather than attributing its results to that revision.
- The candidate's application and relx versions must both be `1.0.0` for the existing release verifier. Working-tree changes are not evidence that the measured candidate contains them.
- Documentation and version-control metadata changes must not alter application behavior.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The baseline work MUST NOT change protocol or product logic; the authorized application version metadata change is permitted and is observable as release metadata.
- **FR-002**: The baseline record MUST identify the exact source revision it measures and explicitly state that release verification is not established by the parity report.
- **FR-003**: The baseline record MUST report the number of Common Test suites and declared test case references reachable from each suite's `all/0` through nested groups for each configured Common Test directory, including directories with zero discovered suites. Count each reachable reference, including repeated case and group references; exclude groups unreachable from `all/0` and do not multiply counts for runtime repetition. Execution outcome MUST be reported separately. Inventory and CT execution MUST use the same recorded environment, with `OPENDSC_RUN_NETNS` unset.
- **FR-004**: The baseline record MUST report line coverage for each measured module and identify the coverage run used to produce those values.
- **FR-005**: The baseline record MUST report the interop workflow result verified against authoritative workflow-run metadata, its run reference, and the revision tested; an unavailable, unverifiable, or failed run MUST be reported as such with its reason.
- **FR-006**: ADR 0023 MUST classify the directories belonging to the platform boundary and those belonging to Diameter responsibilities.
- **FR-007**: ADR 0023 MUST list all 19 current platform-to-Diameter module dependency pairs under the stated directory ownership. Each pair is one directed source-module/target-module dependency, grouping repeated compile-time remote type references and runtime calls; comments and documentation-only mentions are excluded. Include supporting references and enough source, target, and direction information to verify every pair. If a source audit differs from 19, report and reconcile the discrepancy rather than choosing entries arbitrarily.
- **FR-008**: ADR 0023 MUST adopt the rule that platform code MUST NOT call or otherwise depend on Diameter code as effective immediately, and MUST identify any existing platform-to-Diameter dependency as a violation/debt rather than an exception.
- **FR-009**: The freeze MUST preserve all existing uncommitted work by committing or shelving it; it MUST NOT silently discard user work.
- **FR-010**: The freeze MUST leave `main` clean and may associate `v1.0.0` with the declared baseline revision when the local tag already resolves to that revision or after explicit user authorization to retarget the local tag. Without that authorization, a mismatch MUST be reported, evidence MUST remain provisional, and the canonical report MUST NOT be written. Local retarget authorization does not authorize a remote tag push.
- **FR-011**: The baseline record, ADR, and generator MUST be committed without changing `src/` except the authorized application version metadata; existing boundary violations are documented, not refactored in this baseline.
- **FR-012**: A new repository script MUST run EUnit and Common Test with coverage in the same build directory and run the coverage report. It MUST write complete candidate evidence to an explicit non-final path; it may write `docs/baseline/v1.0.0.json` only after verifying that the local tag identifies the measured revision, whether unchanged or retargeted with explicit user authorization.
- **FR-013**: The baseline record MUST preserve the EUnit, Common Test, and coverage command outcomes and exit statuses independently.
- **FR-014**: A collection is incomplete if a required command was not run, candidate identity/input verification fails, or suite inventory or coverage data cannot be validated. An incomplete collection MUST write a separate diagnostic recording each command as passed, failed, or not run, its exit status when run, and the cause; it MUST exit nonzero and MUST NOT replace a valid baseline. A completed EUnit, Common Test, compile, or coverage command that exits nonzero MUST remain recorded as `failed` with its exit status when the required inventory and coverage data are otherwise valid; it MUST NOT be relabeled as passed. If the diagnostic cannot be written, the generator MUST report the write failure and available outcomes to standard error.
- **FR-015**: The generator MUST verify before and after collection that the measured checkout's HEAD equals the requested revision and its source, test, build and configuration inputs match that revision. It MUST reject modified or additional inputs that could affect the measurement unless generated and verified from that revision as part of the run. It MUST report identity or input verification failures explicitly and publish no successful report.

### Configuration, Events, Alarms, Security and Privacy

- **Configuration**: No product configuration is introduced. The generator's repository-root, output, interop-evidence and diagnostic paths are explicit operator-supplied inputs; the CT inventory environment is recorded and `OPENDSC_RUN_NETNS` is unset.
- **Events and alarms**: No application log events or alarms are introduced; the utility reports failures to the caller.
- **Security and privacy**: The report and diagnostics MUST exclude credentials, private lab configuration, subscriber data and application payloads. Interop success or failure MUST be checked against authoritative workflow metadata for this repository and measured revision; unavailable verification MUST never be presented as a verified result.
- **Acceptance**: Exercise missing or malformed paths, unavailable or mismatched workflow evidence, wrong checkout SHA, modified or extra measurement inputs before collection and an input modified during collection, a failed command, an unwritable diagnostic, and synthetic secret/payload inputs; verify visible failure or explicit unavailable status and that neither report nor diagnostic discloses the synthetic sensitive values.

### Key Entities

- **Baseline record**: A revision-bound report of Common Test suite/case counts by directory, per-module line coverage, and the interop workflow outcome.
- **Platform boundary decision**: ADR 0023's classification of directory ownership, observed cross-boundary dependencies, and permitted dependency direction.
- **Baseline revision**: The source snapshot identified by commit and version tag against which the recorded verification evidence applies.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Complete candidate evidence contains counts for every configured Common Test directory and its discovered suites/cases, plus line-coverage values for 100% of modules included in the coverage report. The canonical `docs/baseline/v1.0.0.json` is written only when the existing tag matches the measured revision.
- **SC-002**: The baseline record includes one explicit interop outcome (success, failure, or unavailable); verified runs include a reference and the exact tested revision, while unavailable results include a reason without inventing a tested revision.
- **SC-003**: ADR 0023 classifies every in-scope source directory, accounts for all 19 individually traceable platform-to-Diameter pairs, states the immediate prohibition, and identifies every current pair as debt.
- **SC-004**: A final baseline is identifiable by commit and the local `v1.0.0` tag, with `main` clean. If that tag initially conflicts with the candidate, it remains provisional unless explicitly authorized for local retargeting; no remote push is implied.
- **SC-005**: No protocol or product logic changes; `src/opendsc.app.src` changes only in its authorized application version metadata.

## Assumptions

- A finalized report lives at `docs/baseline/v1.0.0.json` only when the local tag matches the measured revision. A mismatched tag requires explicit user authorization before local retargeting; without it, evidence remains at a candidate-specific provisional path. ADR 0023 lives at `docs/adr/0023-platform-boundary.md`.
- The generator is a repository utility under `scripts/`; it runs local test and coverage commands and does not change application sources under `src/`.
- Common Test case counts represent reachable declared case references, not unique function names or runtime execution totals; test execution success/failure is reported separately.
- A coupling is a directed source-module/target-module pair; repeated references for the same pair are evidence for one coupling, not additional entries. Both compile-time and runtime dependencies are in scope.
- The recorded counts and coverage are evidence from the exact declared revision and pinned project toolchain; they are not estimated from historical summaries.
- A failed or unavailable external interop run is still a valid recorded outcome, but it does not count as a successful interoperability result.
- Interop is an externally dispatched workflow; the operator verifies its metadata against the GitHub Actions API, while the generator validates the supplied evidence structurally and does not dispatch the workflow or require GitHub credentials.
- Preserve existing user work by committing or shelving it before selecting the candidate. Do not rewrite commit history. Retargeting a local tag requires explicit user authorization; remote pushes require separate authorization.
- This is a preparatory documentation and release-baseline increment; the later platform extraction is outside its scope.

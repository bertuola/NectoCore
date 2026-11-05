# F2 implementation closeout plan

## Purpose and current evidence boundary

This is the finite closeout route for the remaining canonical F2 tasks. It is
an execution plan, not a declaration that F2 is accepted. `tasks.md` remains
the only task checklist; its 58 checked and 18 unchecked items are unchanged.
The requirement checklist being fully checked is not implementation or
acceptance evidence.

The current worktree is `bertuola-f2-implementation` at
`329f1b594a724627856d58c4a77ceda527ae81c1`, with recovered F2 changes and
additional uncommitted work. The accepted F1 base is
`5548432` (`origin/main`/`origin/master`); it is an ancestor of the F2
recovery commit. The primary checkout is not part of this plan and must remain
untouched.

Evidence already on record is scoped to its exact historical snapshot:

* Full Windows coverage run: EUnit 110/0 in 3,383.120 seconds, CT 113 cases,
  combined handwritten-core coverage 676/739 (91.47%; 80% floor passed),
  compile/xref/Dialyzer passed. The same run failed repository-wide formatting
  and dependency/audit checks; it is not T069 acceptance.
* Supplemental negative controls: commit `329f1b5...`, dirty snapshot
  SHA-256 `03288f2ed23f7bbd52d2fabe568e139d7e140a7ba47f793704c89d9c6f2069fb`,
  OTP 29.1.2 / ERTS 17.1.1 / rebar3 3.28.0. Focused N1-N12 controls passed
  their assertions, but raw workflow artifacts and per-subcase cleanup/status
  evidence were incomplete.
* The eight-file formatter failure was repaired in this worktree; following
  `rebar3 fmt -w -- <files>`, `rebar3 fmt --check` passed. This does not create
  the isolated formatting-only history required by FR-014.
* T010's 2026-11-05 direct OSV recheck returned seven Ubuntu 24.04 matches for
  the locked `glibc`/`libc6` version `2.39-0ubuntu8.9`; all seven records have
  no Noble `fixed` event. Canonical tracker dispositions differ (`Ignored`,
  `Vulnerable`, and `Needs evaluation`), and one tracker request timed out;
  no authoritative fixed Noble package version was found. The selected policy
  does not permit treating those differences as a suppression or applicability
  waiver. Keep the pin and raw findings unchanged.
* Scope reconciliation: latest quickstart evidence supersedes older notes
  that optional OpenSSL/NSS loading, launcher host commands, shipped OTP files,
  build OTP files, and validator source/SDK inputs were uninspected. These are
  represented in the joined Linux graph. The exact acceptance requirement is
  the T007 graph contract and FR-012/FR-026 inventory coverage, not an
  authenticated original-compiler/template attestation; F2 explicitly places
  signed provenance attestations out of scope. Preserve the required source,
  lock, artifact, integrity, group, dependency-edge, and shipped evidence.
* The latest recorded native Linux joined graph contains 126 components/eight
  shipped and passes CycloneDX schema validation, but production `check`,
  `sbom`, and `audit` still exit 2 at `require_complete_inventory/1`. This
  proves graph/schema construction, not that every required dependency is
  represented or audited. The guard must remain until that distinction is
  resolved with exact component-level evidence; fixture `--resolved` success
  is not production acceptance.

## Work completed while preparing closeout

* The eight-file formatter failure in the current dirty F2 worktree is repaired
  and `rebar3 fmt --check` passes. A separate F1-only formatter patch is
  prepared at `specs/002-governance-ci/format-only-f1.patch`; it modifies the
  six unformatted files from accepted F1 base `5548432`, applies cleanly, and
  passes formatter validation on an isolated copy. The two other files that
  failed in the dirty F2 tree are already formatted in F1 and are excluded from
  the isolated patch. Lexical Erlang token streams are identical before and
  after formatting for all eight candidate files. Patch SHA-256:
  `8856aa47ca0af4d8be22498bfffbfe89b60d76b70fce32c5a75794359cdefc85`.
* Current source fingerprint for focused checks:
  `cf9f1fd7850f6aef03297688aa36dd8314bc53c6f71af6051a44999ccb7889fa`
  (sorted file paths and per-file SHA-256 over tracked and non-ignored
  untracked `src/`, `test/`, `scripts/`, `config/`, plus tool pins/manifests).
  Local logs are retained at
  `specs/002-governance-ci/evidence/t068-local-negative-controls.log` and
  `specs/002-governance-ci/evidence/post-format-focused-verification.log`.
* Serialized post-format validation passed: 38 focused EUnit tests with zero
  failures across the negative-control, Pages-metadata, update-planner, and
  timeout-cleanup selectors; 9 documentation Common Test cases passed;
  repository formatter and whitespace checks passed. This does not include
  full EUnit/CT, full T068 cleanup/workflow-artifact evidence, T007/T010 audit,
  or T069 acceptance. The 56-minute EUnit baseline was not repeated.
* No canonical task checkbox was changed. T016 remains open until its isolated
  F1 validation and real history/merge; T068 remains open until every
  subcase's exact exit/restoration evidence and CI artifact retention are
  complete.

### Exact audit-identity reconciliation after Git-source support

Static reconciliation of the recorded 126-component Linux graph against every
`audit_mapping/1` clause now identifies two remaining component identities
that the current T010 implementation cannot query:

* The shipped OpenDSC application component (`source = bundled:release:opendsc`)
  has no exact repository revision corresponding to its files. The worktree is
  dirty, so the current HEAD cannot truthfully identify the built bytes.
* The shipped `release-root-files` component uses the same bundled release
  source and has a reviewed manifest digest, but no exact source revision
  tying those generated files to a repository tree.

The retained validator-build input `dotnet-sdk` 10.0.403 now records the
official source-build tag `v10.0.403`, exact `dotnet/dotnet` commit
`5a2162bea6845eabc1fc721624a43568c65db3b1`, distribution URL and archive
integrity. Its exact commit query is supported by the GitHub OSV mapping and
returned no advisory IDs in the focused integration test. The other identities
in the graph are covered by the existing Hex, NuGet, Go, Ubuntu 24.04
source-package, or exact GitHub-commit mappings, including OTP, rebar3,
validator source, and the SDK source. This is a static inventory/code
reconciliation, not an observed production audit result: production commands
still stop earlier at `require_complete_inventory/1`. These two are the finite
known identity gaps for that graph snapshot, not a claim that future graph
revisions cannot introduce more. Do not omit the shipped components, invent a
source commit, or treat the SDK archive hash alone as an advisory query.
T007/T010 remain fail-closed until supported identities and a complete
production graph are established; the seven glibc findings remain unchanged.

The latest focused recheck passed the validator recipe generator (1/0), SDK
CycloneDX source-property generator (1/0), live dependency-source audit
generator (1/0), `rebar3 fmt --check`, whitespace check, and recipe-lock digest
comparison. See the dated SDK source-attribution recheck in `quickstart.md`.
No canonical checkbox was changed: these checks confirm the SDK mapping only
and do not resolve either remaining first-party identity or any glibc finding.

## Limitations unresolved at this implementation stage

These are concrete evidence or permission boundaries, not reasons to weaken an
F2 requirement. The canonical task checkboxes remain open until their stated
acceptance evidence exists.

| Limitation | Related tasks | Current evidence and why it cannot be resolved locally now | Measurable unblock condition |
|---|---|---|---|
| Complete production inventory and audit are not yet truthful. | T007, T010, T055, T060, T075 | The recorded Linux graph has 126 components and validates as CycloneDX, but production `check`/`sbom`/`audit` still stop at the completeness guard. Two known first-party identities (`opendsc` and `release-root-files`) do not have an immutable source revision that identifies the built bytes; the worktree is dirty, so its HEAD cannot be attributed to those bytes. The pinned Noble `glibc`/`libc6` 2.39-0ubuntu8.9 has seven OSV matches with no Noble `fixed` event in the 2026-11-05 check. No advisory is suppressed, filtered, or waived. | Provide a clean, accepted source revision and reproducible release/root artifacts that identify both first-party components, then reconcile every required component and edge. For T010, obtain authoritative supported advisory outcomes for the unchanged Noble pin (including fixed-version evidence if fixed); rerun the complete audit and preserve any real findings. Keep the readiness guard until complete production `check` and schema-valid SBOM pass. |
| Some package/tool updates cannot be regenerated safely from release metadata alone. | T055, T060 | The update planner reads all three pin sources and deduplicates stable proposals. `rebar3 upgrade` does not regenerate the supplemental version/checksum/native or embedded closure. OTP release tags alone do not provide the source archive, shipped/build-runtime manifests, native declarations, and generated root manifest required to update both locks. The updater intentionally blocks those candidates rather than writing partial locks. | Use the normal resolver and verified package/source/release inputs to regenerate both locks and the dependency inventory atomically; prove exact checksums, graph reconciliation, and failure behavior before proposing. Run a real reviewed proposal only after T007/T010 prerequisites and explicit hosted authorization. |
| The required isolated formatting-only history does not exist yet. | T016, T017 | `format-only-f1.patch` is prepared and validated against accepted F1, but there is no dedicated merged formatting commit. No merge hash exists for `.git-blame-ignore-revs`; creating one locally would be fabricated history and would violate the separation requirement. | A maintainer authorizes and merges the dedicated formatting-only PR after its required F1 validation. Record the actual resulting main hash, verify it contains only formatting, then update the ignore-revs file and F2 branch. |
| Newer-runtime/fork and retained workflow-artifact evidence requires hosted execution. | T023, T068 | The local host has no newer stable OTP 29 runtime or fork context. Focused N1-N12 negative assertions and cleanup checks exist, but local logs are not GitHub-retained workflow artifacts; the real blocked smoke PR has not run. | Run the compatibility job on the actual latest OTP 29 and fork contexts. Run the workflow at a stable candidate, inspect its retained raw logs and per-subcase statuses/cleanup, then exercise and close the defective smoke PR unmerged under the approved disposable protection setup. |
| A fresh complete baseline is gated by audit closure and candidate stability. | T069 | The previous serialized Windows run passed EUnit 110/0, CT 113/113, and 91.47% combined coverage, but its formatter and audit checks failed and it predates later changes. EUnit took 56m23s. Repeating it before the complete inventory/audit and final candidate are ready would be expensive and still could not satisfy T069. | After T007/T010 and remaining candidate changes are stable, run one fresh serialized baseline on the exact candidate; require all quickstart commands, fresh EUnit/CT exports, at least 80% combined coverage, strict docs, and valid audit outcome. Measure actual Ubuntu job duration on the hosted runner rather than inferring it from Windows. |
| Accepted-revision documentation metadata and live publication do not exist yet. | T048, T052, T071, T074 | Local strict ExDoc and metadata validators are implemented, but no accepted main revision has a fresh pinned coverage run from which truthful publication metadata can be generated. No live Pages deployment or stale-deployment observation exists. | After the fresh accepted revision and coverage evidence, generate and validate metadata for that exact SHA; a maintainer then verifies protected check registration/Pages environment and observes the live site, exact embedded revision/coverage, stale-deploy rejection, and visible failure behavior. |
| Repository governance, private reporting, and release lifecycle require maintainer-controlled GitHub actions. | T031, T060, T071-T076 | This session has no independently verified live private-reporting route, hosted branch-protection/check-source configuration, disposable protected-branch/smoke-PR result, accepted F2 merge, Pages deployment, immutable v0.1.0 release, or post-release evidence PR. Earlier repository/settings REST reads returned 404 and are not proof of disabled settings. No commits, PRs, settings changes, merge, tag, or release were authorized. | A maintainer with repository access verifies private reporting and configures the exact agreed protection/check settings; explicitly authorizes the format/F2 PR and hosted sequence; observes required checks and smoke-PR behavior; merges through protected flow; publishes only after audit and release gates; then records the live site, immutable release asset, and follow-up evidence PR. |

## F3 sequencing disposition

The user has directed that F3 may proceed before F2 is closed. All 18 currently
open F2 tasks—T007, T010, T016, T017, T023, T031, T048, T052, T055, T060,
T068, T069, and T071-T076—are therefore nonblocking for F3 refinement and
isolated implementation. This is not permission to mark any F2 task done or
to bypass F2's formal criteria. In particular:

* T007/T010 remain hard F2 inventory, audit, and release-readiness gates.
  Their unsupported first-party identities and unresolved Ubuntu Noble
  findings remain fail-closed.
* T016/T017, T023, T068/T069, and the hosted T071-T076 acceptance work remain
  open for F2. F3 changes still require available focused validation and
  cannot be treated as accepted based on the F2 historical test runs.
* F2 remains the roadmap prerequisite for integration to protected `main`;
  isolated F3 development is allowed, but main integration/release waits for
  F2 acceptance and its maintainer-controlled gates.

The canonical checkbox state remains 58/76 checked; the explicit task-level
sequencing note is in `tasks.md`, and the roadmap's F3 dependency now states
this limited exception.

## Canonical open-task execution map

| Task | Exact remaining requirement and current evidence | Dependency / concrete action | Verification and pass criterion | Owner |
|---|---|---|---|---|
| **T007** | The latest quickstart records optional OpenSSL/provider configuration, NSS `files systemd`/`files dns`, 17 launcher host commands, 613 shipped OTP files, 1,822 build OTP files, rebar3 imports, native packages, validator recipe/source/SDK inputs, and a 126-component/eight-shipped Linux joined graph. The .NET SDK 10.0.403 component now has its official source-build tag/commit joined to the verified archive URL and digest. Actual `check`/`sbom`/`audit` still fail at the explicit completeness guard after reconciliation/schema validation. The two exact known identity gaps are the OpenDSC release component and `release-root-files`; their evidence limits are enumerated above. Do not infer additional gaps from superseded notes. | Reconcile the exact production graph against every T007/data-model field and FR-012/FR-026 group/package requirement, including all component identities/edges and explicit unresolved items. Obtain truthful source/artifact associations for the two remaining identities, retain fail-closed output behavior, and remove/replace the guard only when complete production `check` and schema-valid SBOM are independently demonstrated. Signed attestations and original compiler/template authentication are not acceptance requirements; exact source/artifact/integrity evidence remains required. | Fresh actual default/test inventory and Linux release/tool join account for every required component and edge; every component has exact version, supported source, required integrity, group/shipped status and evidence; CycloneDX validation and independent reconciliation pass; production `check` exits 0 and `sbom` publishes the validated output. No fixture override or unsupported component is omitted. | Agent-local for code/evidence; maintainer/accepted source revision for the dirty first-party release bytes; upstream/vendor only where a required package identity cannot be obtained. |
| **T010** | Native OTP OSV v1, pagination/error validation, and vulnerable-Hex/service/unsupported-input controls exist. Exact GitHub-backed source revisions use OSV commit queries for OTP, rebar3, validator source, and now the SDK's official `dotnet/dotnet` commit; the SDK query returned no advisory IDs. Static reconciliation leaves two unsupported identities in the recorded graph: shipped `opendsc` and `release-root-files`; a fresh dependency-selector run verifies both still return exit 2/error, never clean (1 test, 0 failures, 186.597 seconds). Production commands still stop earlier at the completeness guard. Locked Ubuntu 24.04 `glibc`/`libc6` 2.39-0ubuntu8.9 has seven unfiltered affected advisories with no fixed event in the checked records. | Preserve every finding and pin. Resolve the two remaining identity gaps only through supported exact source/package identities; do not omit a component or use the dirty HEAD as source for release bytes. Recheck Canonical/OSV only when authoritative records change; do not substitute another Ubuntu release or waive applicability. | Run the actual all-group audit only against a complete schema-valid graph. All identities and pages must be accounted for; exit 1 for any real advisory, 2 for unsupported identity/service/tool error, and 0 only for a complete clean inventory. T010 and F2 acceptance remain open while any supported finding, including the seven glibc findings, persists. | Agent-local for supported source mapping and report/tests; accepted source revision for first-party release identity; Ubuntu/OSV/vendor upstream for fixed package evidence; maintainer only for any external release decision. |
| **T016** | The six F1-base formatting changes are isolated in `specs/002-governance-ci/format-only-f1.patch`, apply cleanly to `5548432`, passed formatter/token-equivalence validation in a clean copy, and now also have isolated F1 compile/xref/Dialyzer/EUnit/CT/combined-coverage evidence: 41 EUnit tests, 99 CT cases, 90% total coverage. The T051 shell waiver remains waived. A direct formatter invocation in the isolated F1 checkout reports `Command fmt not found` because the separately required formatter prerequisite is absent from F1; the current F2 formatter check passes. No format-only history/merge exists. | Deliver the locked formatter prerequisite independently of unfinished F2, then submit and merge the dedicated behavior-preserving format-only change through the required protected process; retain the F1 results and waiver. Do not commit or open a PR here without authorization. | Confirm isolated F1 formatter check with its prerequisite; maintainer verifies bootstrap/review, then a dedicated format-only commit/PR is merged and its actual surviving hash is available for T017. | Agent-local validation complete except prerequisite-bound formatter recheck; maintainer for PR/merge. |
| **T017** | No dedicated formatting-only merge or surviving main hash exists; no ignore-revs entry is authorized or supportable yet. | After the format-only PR is merged, record the actual resulting main commit in `.git-blame-ignore-revs`, document use in `docs/development/coding-guidelines.md`, and update the F2 branch from accepted main. | Confirm the hash exists on main, the commit contains only formatting, ignore-revs syntax resolves it, and branch ancestry includes it. Never substitute the F2 recovery SHA. | Maintainer supplies merge/hash; agent-local documentation/branch reconciliation after authorization. |
| **T023** | Pinned OTP 29.1.2 loopback IPv4/IPv6 compatibility and focused quality selectors passed locally. This host has no newer stable OTP 29; no fork-runner evidence exists. | Run the compatibility job on the actual latest stable OTP 29 and fork contexts once the candidate is eligible. Keep the strict shipping runtime guard and required pinned lane unchanged. | Exact workflow revision logs show compilation/tests passed on the newer runtime and fork IPv4 plus IPv6 cases actually executed; unavailable family, skip, cancellation, or missing permission is not success. | Hosted runner/maintainer; no code change currently needed. |
| **T031** | Security policy, README link, and governance tests are present. Quickstart contains a maintainer report that private reporting is enabled, but this session did not independently inspect the live setting/route. Read-only GitHub REST attempts from this session returned 404 for repository/settings endpoints; this is not evidence that reporting is disabled. | A maintainer with repository access verifies the live private-reporting setting and working route, then records the observed setting/URL without submitting a fabricated report. | Live repository setting and route are inspectable and documented; no public issue or privacy exposure. | Maintainer/hosted. |
| **T048** | Complete extras/inventory, strict warning-fatal ExDoc site and local-link checks pass. CI metadata is wired to fresh coverage and exact `GITHUB_SHA`; no accepted revision with fresh pinned coverage exists. | Keep site content and metadata wiring stable. After accepted main and a fresh required coverage run, generate the site and attach exact revision plus measured coverage. | Strict ExDoc completes with zero warnings; site contains all inventoried pages/API links; metadata validator accepts only the exact accepted SHA and that run's coverage summary. | Agent-local site checks; maintainer/CI for accepted revision and coverage evidence. |
| **T052** | Pages setup/local-to-hosted validation instructions and shared metadata validator/negative controls exist. No real artifact was generated because this branch has no fresh accepted-main coverage/revision. | Do not fabricate metadata. Once the candidate has its fresh coverage result, run the exact workflow artifact-generation/validation path locally or in CI. Keep live deployment/staleness proof in T074. | `doc/build-metadata.txt` contains the exact accepted full SHA and exact fresh combined-coverage summary; `scripts/verify_pages_metadata.sh` accepts that pair and rejects malformed, mismatched, stale, or incomplete metadata. | Agent-local after T069 prerequisites; hosted acceptance remains T074. |
| **T055** | `check_updates.escript` reads all three pin sources, plans/deduplicates proposals and reports metadata/permission failures. It safely permits eligible ordinary Hex proposals, but deliberately blocks OTP updates and supplemental Hex updates because it cannot regenerate `otp_release` or the supplemental lock/native/package closure. Its 12 focused EUnit tests pass; no proposal execution is authorized here. | Finish exact lock regeneration for OTP and supplemental-package updates using the normal resolver and verified source/release/native outputs. Preserve the clean-main guard and manual-review boundary; do not run the commit/push/PR path. If current metadata offers no candidate, record that as test-data availability, not implementation completion. | Focused update tests pass and safe eligible candidates produce mutually reconciled `.tool-versions`, `rebar.lock`, and `config/tooling.lock`; OTP candidates additionally regenerate and validate release/build-runtime/native/root metadata. Network/permission/resolution errors remain explicit; no direct-main update or auto-merge. | Agent-local implementation where the required Linux release/tool inputs are available; upstream/runner for unavailable OTP artifacts; hosted proposal remains T060. |
| **T060** | Local planner/release contracts and vulnerable-Hex controls exist. No real reviewed proposal, complete supported audit, or hosted URL exists; T007/T010 are prerequisites. | After T007/T010 are satisfied and explicit hosted authorization is granted, run update workflow, inspect one deduplicated proposal and its exact inventory groups, then recheck N9/N12 with the locked scanner. | Record workflow/PR URLs, exact run revision, lock diff, deduplication, manual-review/no-auto-merge behavior, complete N9/N12 results, and group reconciliation. | Maintainer/hosted, with agent-local evidence reconciliation. |
| **T068** | The original N1-N12 matrix remains at its documented snapshot, with N11 mutation/replay evidence separate. Updated cleanup assertions now cover quality, identifier, coverage, catalogue, dependency, example, and documentation fixtures; focused reruns passed (13 EUnit/0 failures in 513.932 seconds; 9 CT/0 failures) on fingerprint `8936e3edb5a404a6e1f49d542d5fb7136c0d5f2b4c8ca0ab9fe457de6f75dd8a`; raw outputs are in ignored `t068-cleanup-assertions-eunit.log` and `t068-cleanup-assertions-ct.log`. N5 is now reconciled to its formal static-type requirement: a fresh focused run on `329f1b5...` (OTP 29.1.2 / ERTS 17.1.1 / rebar3 3.28.0; input fingerprint `52dd9f24511f76242ea90508dc1c37e6bee4d06e5761e454fb0e55cddde48e0f`) passed one EUnit test and asserted Dialyzer `warn_contract_types` / `invalid_contract` for both peer-id/realm-to-host confusions; temporary fixture cleanup passed. `ci.yml` captures EUnit/CT output and configures a run-scoped artifact with `always()` and 14-day retention; the YAML contract passed locally, but no hosted artifact exists yet. | Reconcile each N subcase to its real command/fixture and record exact child status/restoration; capture a refreshed all-subcase matrix without rerunning expensive successful suites unnecessarily. Observe the actual CI artifact after an authorized run. Keep vulnerable/unsupported cases recorded as expected errors/findings. | Every N1-N12 subcase has scenario ID, exact tested revision/runtime, controlled defect, expected result, actual child result/exit, reproducible command/data, and cleanup/restoration confirmation; each negative assertion passes because the test observed the expected failure. The run-scoped raw test-log artifact is actually available. | Agent-local for focused logs/matrix; maintainer/CI for retained workflow artifacts and T072 hosted red PR. |
| **T069** | A prior fresh Windows EUnit+CT+coverage run passed at 91.47%, but it preceded the timeout-cleanup regression and failed formatter and T007/T010 checks; the cleanup regression and Git-source audit mapping have separate focused checks. The 56m23s Windows EUnit exceeds the 45m Ubuntu quality-job budget, but platform difference means this is not proof of CI failure. | Do not repeat the expensive EUnit now. Once the candidate and audit prerequisites are stable, run one fresh serialized exact pinned baseline as the user authorized; capture actual Ubuntu runner timings rather than extrapolating Windows. | One fresh scoped run passes all documented core/dependency/docs/fuzz/F1 checks, fresh EUnit+CT exports cover every handwritten core module, combined coverage >=80%, strict docs have zero warnings, inventory/audit outcome is valid (vulnerable findings remain failures), and evidence is tied to the exact candidate revision. Preserve T051 as waived. | Agent-local after T007/T010 prerequisites; hosted CI owner for Ubuntu measurements. |
| **T071** | Workflow names/jobs and local configuration checks are implemented; hosted check source IDs, branch protection, Pages environment, and live reporting configuration are not verified. Repository/settings REST reads returned 404 in this session and provide no acceptance evidence. | After the full F2 PR exists and required checks have run, a maintainer with access registers exact stable checks and applies/inspects the agreed settings; keep Pages/reporting separately scoped. | Record exact check names/source identities and observed settings: PR-only, both required checks, strict freshness, zero reviews at current solo stage, allowed merge methods, no direct/force/delete/routine-admin bypass, Pages environment and private reporting. | Maintainer/hosted. |
| **T072** | Local contract checks exist; no disposable protected-branch controls or real defective smoke PR have been run. | On a disposable equivalently protected branch or through confirmed pre-mutation refusal, demonstrate stale-base freshness and push/force/delete rejection. Open one intentionally defective smoke PR only after authorization; observe required check fail and merge blocked; close it unmerged. Never mutate `main`. | Record disposable branch/settings, exact revisions, refusal/check output, PR/check URLs, failed required status, blocked merge, and unmerged closure. | Maintainer/hosted. |
| **T073** | No accepted F2 PR/main revision exists. Local CI and status docs remain in-progress/truthful. | After T071-T072 and T069 gates, update the valid F2 PR to latest main; review exact-revision checks, separate advisory results, and DCO manually; merge only via protected PR flow, then update README/roadmap/CHANGELOG consistently. | Fresh required checks succeed on exact merge candidate, DCO reviewed, PR is up to date, protected merge observed, and status changes are tied to the accepted revision. | Maintainer/hosted, with agent-local docs after merge. |
| **T074** | Main-only Pages workflow and metadata/stale-deploy controls are locally tested; no accepted live deployment/site exists. | After T073 and T052, observe main jobs and live Pages deployment. Verify exact artifact revision, API/guides/coverage, stale-deploy rejection, and visible failure path; record URLs. | Successful live site and run URL match accepted main SHA and fresh coverage; an older revision is demonstrably refused; failures remain visible. | Maintainer/hosted. |
| **T075** | Release verifier/workflow and local malformed/retry controls exist. No accepted main, clean complete T007 inventory, live Pages, tag, or release exists; T010 findings are unresolved. | After T073-T074 and authoritative T007/T010 closure, reconcile existing 0.1.0 metadata truthfully through protected PRs. With explicit maintainer authorization, create immutable `v0.1.0`, download its CycloneDX and reconcile every shipped/runtime/build/docs/test transitive and toolchain source reference. | Exact tag is main-reachable and matches application/relx metadata; release asset is downloadable and complete/schema-valid; actual shipped/source references reconcile with generated inventory; preserve immutable retry behavior and record URLs/digests. | Maintainer/hosted and upstream for missing source inventory/fixed advisories. |
| **T076** | No accepted tag/release or post-tag evidence PR exists. | After T075, create the follow-up evidence/docs PR; update README/project plan/CHANGELOG with real accepted/tag/site links only. Do not move the release tag. | Fresh green checks and live site on the follow-up; all required acceptance items have measured evidence; release tag remains unchanged. | Maintainer/hosted, with agent-local documentation after authorization. |

## Requirement and success-criteria closure map

The canonical crosswalk in `tasks.md` remains normative. The currently unmet
acceptance is concentrated as follows:

| Requirement / criterion | Owning open task(s) | Remaining acceptance |
|---|---|---|
| FR-006, FR-007, FR-008; SC-001, SC-003 | T023, T071-T073 | Actual newer-runtime/fork evidence, active protection/settings, fresh exact-revision required checks, safe stale/red-PR behavior, protected merge. |
| FR-009, FR-010, FR-011, FR-016, FR-028, FR-029; SC-002, SC-004, SC-007, SC-008 | T016, T023, T068-T069, T072 | Isolated formatter history and F1 validation; complete N1-N12 evidence; one fresh full baseline with >=80% combined coverage; real hosted blocked smoke PR; preserved explicit F1 waiver. |
| FR-012, FR-026-FR-027; SC-006 | T007, T010, T055, T060, T075 | Complete component/group/edge/source/integrity/shipped evidence; supported all-group audit with no unresolved affected pins; exact update-lock proposal; accepted immutable release/BOM/source references. Signed attestations are not an F2 requirement. |
| FR-013 | T055, T060 | Safe exact resolver output and observed deduplicated reviewed proposal; no direct-main write or auto-merge. |
| FR-014 | T016-T017 | Dedicated behavior-preserving formatter change merged separately and its actual surviving main hash recorded. |
| FR-017 | T073, T076 | Status and release claims reconciled after accepted main/tag, never in anticipation. |
| FR-018-FR-025 | T048, T069 | Local API/schema/examples/ADR/threat-model implementation is present; fresh full docs/site acceptance and accepted-revision publication remain. |
| FR-023, FR-027; SC-005 | T048, T052, T071, T074 | Exact accepted revision/coverage artifact and live Pages/environment/stale-deploy evidence. |
| FR-001-FR-005 | T031, T073, T075 | Local policies are implemented; private-reporting route inspection and actual accepted/released version are still external. |

## Ordered execution and stop conditions

1. Finish local, reversible preparation: retain the passing current formatter
   check, prepare the standalone F1 formatting-only patch and its focused
   validation, and complete any T068 per-subcase local logs/status/cleanup
   evidence that does not require the hosted run. Do not run full EUnit/CT in
   parallel; do not repeat the 56-minute EUnit baseline.
2. Reconcile T007 against the formal graph contract and latest Linux evidence.
   Keep the completeness barrier active until all required package identities,
   sources, groups, edges and shipped artifacts are accounted for; do not add
   original-compiler or signed-attestation gates that the F2 spec excludes.
3. Resolve T010 only after T007 is complete and Ubuntu publishes an
   authoritative fixed package (or the selected exact source is otherwise
   genuinely clean). The current user decision forbids suppressions and
   applicability waivers; if the vendor has not fixed the locked glibc
   findings, this is a real upstream blocker and acceptance stops here.
4. Once the audit is truthful and stable, complete T055's exact resolver path
   without executing external proposal creation. Then perform one serialized
   final T069 baseline, including the final test changes and fresh outputs.
   Record measured Ubuntu job duration; do not change timeouts based only on
   Windows CPU/runtime.
5. A maintainer must authorize and perform the isolated format PR/merge,
   provide the surviving T017 hash, and authorize the F2 PR and hosted sequence.
   After that, execute T071-T076 in dependency order. Do not create hosted
   artifacts, PRs, commits, settings changes, merge, tag, or release without
   explicit authorization.

No step may close an open checkbox based on code presence, a focused test, a
stale run, or an external action that has not been observed. T007/T010 and
T069 remain hard acceptance gates; T051 remains explicitly waived.

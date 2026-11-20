# Feature Specification: Project Governance and CI

**Feature Branch**: Not created; no branch hook is configured. Current branch: `master`.

**Created**: 2026-11-02

**Status**: Draft

**Input**: Establish project governance and continuous integration after F1: license and contribution policies, protected main branch, mandatory quality checks, dependency monitoring, release SBOMs, F1 documentation backfill, and published documentation.

Supporting sources: [F2 refinement](../../docs/increments/F2.md), [project plan](../../docs/project-plan.md), [constitution](../../.specify/memory/constitution.md), and [F1 acceptance record](../../docs/increments/F1.md).

## Clarifications

### Session 2026-11-02

- Q: Must a pull request be tested against the latest main-branch changes before it can merge? → A: Require the PR branch to be up to date with main and its required checks green; update and rerun required checks whenever main advances.
- Q: Which dependency groups must the vulnerability audit and release bill of materials cover? → A: Audit runtime, build, documentation, and test package dependencies, including transitive packages; inventory shipped components and separately identify build/test-only dependencies in the release inventory.

### Session 2026-11-19: native-platform independence

- Q: How should builds avoid a fixed Ubuntu 24.04 host baseline? → A: Build on supported native Linux distributions and independently verify and audit the native package and release evidence for each build. The initial target is Ubuntu 26.04 amd64; other platforms require verified support and fail explicitly until then. Historical Ubuntu 24.04 evidence is not proof for 26.04.
- Q: Must F2 add a committed Ubuntu 26.04 lock or migrate CI to Ubuntu 26.04? → A: No. Preserve the existing CI runner; retain revision-bound, platform-specific per-build inventory and audit evidence without requiring a 26.04 lock or CI migration.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Merge Only Verified Changes (Priority: P1)

As a maintainer, I want every proposed change checked before it can enter the main branch so that later increments cannot silently weaken the accepted quality of F1.

**Why this priority**: An enforceable quality baseline is the central prerequisite for further feature development.

**Independent Test**: Submit a valid change and a deliberately invalid change, observe their check results, and verify that only the valid change is eligible to merge.

**Acceptance Scenarios**:

1. **Given** a pull request, including one from a fork, **When** validation runs, **Then** all mandatory checks execute without requiring contributor access to repository secrets.
2. **Given** an otherwise valid change, **When** it introduces a formatting violation, compiler warning, undefined/deprecated/unsafe/undocumented call, or static type error, **Then** the relevant required check fails and merge is blocked.
3. **Given** a test failure or combined core coverage below 80%, **When** validation completes, **Then** merge is blocked; exactly 80% satisfies the coverage threshold if all other checks pass.
4. **Given** a missing, pending, cancelled, or failed required check, or a PR branch behind main, **When** merge is attempted, **Then** the pull request cannot merge; updating the branch requires fresh successful checks.
5. **Given** an attempt to push directly to, force-push, or delete the protected main branch, **When** the repository evaluates the operation, **Then** it rejects the operation.
6. **Given** changes accepted on main, **When** their post-merge validation runs, **Then** the same mandatory quality gates execute and any failure remains visible.

---

### User Story 2 - Understand Participation and Reporting Rules (Priority: P1)

As a prospective contributor or user, I want clear licensing, contribution, conduct, support, and reporting policies so that I can participate responsibly and report sensitive problems privately.

**Why this priority**: The repository needs a clear legal and governance foundation before accepting further contributions.

**Independent Test**: From the repository entry page, locate the license, contribution instructions, conduct reporting contact, supported versions, private vulnerability reporting route, and change history.

**Acceptance Scenarios**:

1. **Given** a new visitor, **When** they read the repository policies, **Then** they find the Apache-2.0 license, a PR-based contribution workflow, and the DCO 1.1 sign-off requirement.
2. **Given** a solo-maintainer pull request with green required checks, **When** it is considered for merge, **Then** zero approving reviews are required, any configured merge method is permitted, and sign-off is reviewed manually rather than by a blocking automated check.
3. **Given** a conduct concern, **When** the reporter consults the conduct policy, **Then** they find Contributor Covenant v2.1 and the agreed private enforcement contact.
4. **Given** a suspected vulnerability, **When** the reporter follows the security policy, **Then** they can submit a private report and see supported versions and best-effort response expectations without opening a public issue.
5. **Given** the F1 and F2 work, **When** a visitor reads the change history, **Then** both features are described and unreleased changes are distinguished from released changes.

---

### User Story 3 - Read Complete, Trustworthy Documentation (Priority: P1)

As an operator or developer, I want documentation that matches the delivered system so that I can configure, operate, and extend F1 without relying on undocumented knowledge.

**Why this priority**: F1 deliberately deferred the full documentation set; this backfill must be complete before further behavior is added.

**Independent Test**: Build the documentation from a clean checkout, inspect every required page, execute its runnable examples, and introduce controlled documentation drift to verify rejection.

**Acceptance Scenarios**:

1. **Given** the F1 implementation, **When** the documentation is built, **Then** every public module and public function/type/callback has documentation and all required user/developer pages exist.
2. **Given** a module that reads configuration, **When** its documented parameter list is compared with the authoritative configuration definitions, **Then** the sets and parameter properties agree; modules reading none explicitly state that fact.
3. **Given** a missing module description, missing or extra configuration parameter, missing public API description, or failing executable example in a module or Markdown guide, **When** documentation validation runs, **Then** it fails.
4. **Given** an event definition change without catalogue regeneration, or a README feature status inconsistent with the roadmap, **When** validation runs, **Then** it fails.
5. **Given** a successful merge to main, **When** publication completes, **Then** the public documentation site contains the API reference and guides for that accepted revision.
6. **Given** a page about a future capability, **When** a reader opens it, **Then** it clearly states that the capability is not implemented and names the increment that will complete the page.

---

### User Story 4 - Keep Dependencies and Releases Accountable (Priority: P2)

As a maintainer or release consumer, I want pinned dependencies, actionable vulnerability findings, and a release inventory so that I can identify what a release contains and respond to known risks.

**Why this priority**: Reproducible dependency selection and release transparency make the governance baseline useful beyond a single successful build.

**Independent Test**: Validate a controlled vulnerable-dependency fixture, inspect an automated update proposal, and inspect the first release's attached bill of materials.

**Acceptance Scenarios**:

1. **Given** a dependency with a known vulnerability, **When** the dependency audit runs, **Then** it identifies the affected package/version and fails the required check.
2. **Given** a dependency inventory with no findings, including an empty runtime inventory, **When** a successful audit completes, **Then** its result explicitly accounts for runtime, build, documentation, and test packages and their transitive dependencies; an unsupported inventory or unavailable advisory service cannot be reported as a clean audit.
3. **Given** a newer supported runtime patch, **When** scheduled update detection runs, **Then** it proposes a reviewed version update rather than changing the protected branch directly.
4. **Given** the accepted F1+F2 revision, **When** version `v0.1.0` is released, **Then** its release page includes a downloadable CycloneDX bill of materials and references to the toolchain's published source inventories.
5. **Given** a newer supported OTP patch, changed packages for a supported native distribution, or a new distribution release, **When** the update process evaluates it, **Then** it identifies the candidate and regenerates the affected dependency evidence in isolated native candidate workspaces; a new platform is not adopted without review.
6. **Given** a complete candidate inventory, **When** security checks run, **Then** they audit the candidate's actual dependencies, retain the result and supporting evidence for review, and block merge and release on a finding or an audit error.
7. **Given** incomplete or inconsistent candidate inputs, **When** regeneration or independent verification fails, **Then** the failure is visible and no partial lock update or successful candidate result is published.

---

### User Story 5 - Exercise F1's Untrusted Input Boundaries (Priority: P2)

As a maintainer, I want the existing input boundaries documented and exercised with generated malformed input so that governance adoption also closes the security-testing work deferred by F1.

**Why this priority**: The constitution explicitly requires F2 to backfill F1's fuzzing and threat model.

**Independent Test**: Run bounded generated-input tests for both input paths, reproduce an injected failing case, and check the threat model against the actual F1 scope.

**Acceptance Scenarios**:

1. **Given** generated malformed peer-file input, **When** F1 validates it, **Then** it follows the documented whole-file failure or per-entry rejection policy and emits the required structured diagnostic.
2. **Given** generated capabilities-exchange identity/address combinations, **When** admission is evaluated, **Then** only complete configured matches are admitted and invalid combinations follow the existing rejection policy without disrupting unrelated established peers.
3. **Given** a generated failing case, **When** the test reports failure, **Then** it records enough reproduction information to rerun that case.
4. **Given** the F1 attack surface, **When** a contributor reads the threat model, **Then** it explains trust boundaries, threats, current mitigations, residual risks, and the later increments addressing deferred protections.

### Edge Cases

- Validation of forked pull requests must not depend on privileged publication credentials.
- A latest-runtime compatibility failure must remain visible but must not block a change whose exact-baseline checks pass; required checks must not become ambiguous between the two runs.
- Missing audit input, unsupported dependency formats, advisory-service failures, and interrupted scans are errors, not evidence of no vulnerabilities.
- Both newly generated untracked catalogue output and changes to existing generated output must be detected.
- Non-executable JSON, configuration, shell-session output, and future-feature placeholders must not be interpreted as executable examples; runnable examples require an explicit, documented classification.
- Internal exports needed by the runtime are distinguishable from the supported public API; legitimate callback exports must not be misclassified as public undocumented functions or used to hide accidental cross-module calls.
- Configuration documentation must cover both bootstrap settings and peer-file fields, including modules reading no configuration.
- Fuzzing may trigger documented startup failures or rejected connections; these are not failures unless they violate the specified failure policy, event contract, or isolation of other peers.
- A formatting-only change must preserve behavior and remain separately identifiable in history; its ignore-history record is added after its commit hash exists.
- A documentation publication or release-attachment failure must be visible and must not be reported as successful publication.
- Repository settings requiring elevated permissions remain unverified until applied and inspected; committed workflow files alone do not prove protection or private reporting is active.
- F1 T051 shell validation is complete on the recorded local Linux environment; its production-deployment limitation remains explicit and must not be overstated by F2.
- A new distribution or release is a platform-migration candidate, not an automatic change to supported platforms; F11 lifecycle compatibility must be assessed before adoption where applicable. Native package identities and advisory queries must match the actual selected platform.
- A candidate with vulnerabilities may be presented for remediation review with its failing audit evidence, but it must not bypass required checks or be represented as clean.

## Requirements *(mandatory)*

### Functional Requirements

#### Governance and participation

- **FR-001**: The repository MUST adopt Apache-2.0, include its complete root license file, identify the license in the entry documentation and application metadata, and record the choice in ADR-0001. Per-file license headers are not required.
- **FR-002**: Contribution guidelines MUST describe proposing changes, local validation, pull requests, DCO 1.1 sign-off using `Signed-off-by:`, and manual sign-off review; a blocking automated sign-off check and a CLA are outside scope.
- **FR-003**: The conduct policy MUST adopt Contributor Covenant v2.1 and identify `stefano.bertuola@gmail.com` as its enforcement contact.
- **FR-004**: The security policy MUST direct vulnerabilities to enabled GitHub private vulnerability reporting, support only the latest 0.x minor release before 1.0, and state best-effort acknowledgement within 7 days and a status update within 30 days, with coordinated disclosure after a fix. These expectations MUST NOT be presented as a guaranteed service-level agreement.
- **FR-005**: The change history MUST use Keep a Changelog with an Unreleased section and entries for F1 and F2; release versions MUST follow SemVer, starting with `v0.1.0` for F1+F2 and a minor increase per subsequent released increment during 0.x.
- **FR-006**: The protected main branch MUST accept changes only through pull requests with successful required checks, reject direct pushes, force-pushes, and deletion, and require zero approving reviews at the current single-maintainer stage. A PR branch MUST be up to date with main before merging; advancing main invalidates merge eligibility until the PR branch is updated and required checks pass again. A merge queue is not required. Any merge method is allowed; the policy MUST call for one approving review when a second maintainer joins.

#### Automated verification and updates

- **FR-007**: Every pull request and push to main MUST receive the quality checks in FR-009 through FR-016. Required checks MUST use the exact accepted runtime baseline, initially OTP 29.1.2; latest OTP 29.x compatibility MUST also run, report its result separately, and remain advisory. Missing, cancelled, failed, or stale required checks MUST be rerun as needed and pass for the current eligible revision; pending checks do not permit merging.
- **FR-008**: Third-party workflow actions MUST be fixed to full commit identities; dependencies MUST resolve from committed lock information. Pull-request verification, including fork verification, MUST work without publication secrets or publication write privileges and MUST NOT run untrusted pull-request code with those privileges. Documentation publication is restricted to verified accepted main-branch revisions and release publication to authorized version-tag events; automated update proposals use only the separately scoped privileges needed to propose changes.
- **FR-009**: Required verification MUST reject inconsistent formatting, compiler warnings, undefined/deprecated/unsafe/undocumented function calls, and static type errors. Adoption MUST preserve F1 behavior, retain OTP 29's warning coverage, and remove reliance on obsolete guards removed in OTP 30.
- **FR-010**: Unit and integration tests MUST pass, and combined handwritten core coverage MUST be at least 80%. Only generated dictionary modules may be excluded, with each exclusion justified; configuration, error, timeout, and rejection paths MUST remain tested.
- **FR-011**: Required verification MUST reject missing public API documentation, configuration-documentation mismatches, failed executable documentation examples, documentation-build warnings/errors, stale generated event catalogues, and README/roadmap feature-status mismatches.
- **FR-012**: Required verification MUST audit pinned runtime, build, documentation, and test package dependencies, including transitive packages, against known vulnerability advisories and fail on a finding. An empty runtime inventory MUST NOT skip the other dependency groups. Audit tooling MUST account for every dependency in these groups or report an explicit failure. A clean result requires a complete successful scan with no findings; findings MUST be distinguished from errors, and errors MUST identify unavailable services, interrupted scans, unsupported input, or incomplete inventory as applicable. None may be reported as a successful clean result. After remediation or service recovery, verification MUST be rerun and pass before merge or release. Workflow actions remain separately pinned and monitored under FR-008 and FR-013.
- **FR-013**: Dependency and workflow-action updates MUST be monitored and proposed for review, including the package groups in FR-012 and the runtime and platform candidates in FR-030. Scheduled or manually initiated checks MUST propose eligible updates; a scheduled check MUST propose an update when a newer supported OTP 29.x patch is available. Repeated runs MUST NOT create duplicate open proposals for the same update. Proposals MUST NOT directly update main or auto-merge; unsupported platform migrations remain subject to FR-031 review and approval.
- **FR-014**: The repository MUST adopt a consistent formatter and perform the initial F1 source/test reformat in a dedicated behavior-preserving commit, followed by a history-ignore record of that commit. There are no handwritten-source formatting exclusions.
- **FR-015**: Static analysis MUST distinguish identifiers that must not be interchanged: peer identity, realm, peer id, and session id wherever present. A controlled type-confusion example MUST demonstrate rejection without introducing new runtime identifier semantics.
- **FR-016**: Bounded generated-malformed-input tests MUST run as part of normal verification for peer-file decoding/validation and capabilities-exchange admission, assert the existing result and structured-event contracts, preserve unrelated peers, and report a reproducible failing case. Both paths MUST be exercised on every required run.

#### Documentation and traceability

- **FR-017**: The repository entry page MUST follow the project plan's eleven-section order, including CI/coverage indicators, learning-project notice, current capabilities and limits, prerequisites, quick start, configuration, documentation links, standards, layout, and contribution/security/license links. Its feature table MUST match the roadmap and its release claims MUST agree with the change history.
- **FR-018**: Every public module, function, exported type, and callback MUST document its supported purpose/contract, parameters, results, and error conditions where applicable. Public functions MUST identify their introducing release; internal runtime-required exports MUST be explicitly distinguished from supported API.
- **FR-019**: Every module's documentation MUST contain a Configuration section. Readers of configuration MUST list their exact bootstrap/peer-file parameters with source, type/unit, default or required status, valid values, change class, and invalid-value effect; non-readers MUST explicitly state they read none. The user configuration reference MUST cover the same complete parameter set.
- **FR-020**: Executable examples in both module documentation and Markdown guides MUST be checked. Illustrative/non-executable snippets MUST be identified by a documented convention rather than silently treated as successfully executed.
- **FR-021**: All F1 event definitions MUST have a generated catalogue describing their names, levels, fields, and meanings. Required verification MUST detect catalogue drift; F2 MUST NOT introduce new runtime event names or alter existing event contracts merely to document them.
- **FR-022**: The complete documentation structure prescribed by project-plan section 4 MUST exist. Content for delivered F1 behavior MUST be substantive; pages for future capabilities MUST name the completing feature and clearly state their placeholder status. The established user-documentation paths and `development` directory are retained.
- **FR-023**: The public documentation site MUST include the generated API reference and user/developer guides, publish only accepted main-branch revisions after successful required verification, and expose publication failures. A failed publication MUST NOT be reported as successful; a retry MUST publish only an eligible verified revision. Generated site output MUST NOT be committed.
- **FR-024**: Six initial decision records MUST use the MADR context/decision/consequences/status structure: 0001 license; 0002 runtime/language/standards baseline; 0003 Vendor-Id 10415; 0004 stop disconnect cause; 0005 startup-only JSON peers until F10; and 0006 governance/merge/sign-off policy.
- **FR-025**: A substantive F1 threat model MUST document the trusted-network assumption, unauthenticated TCP listener, identity/source-address limitations, peer-file parsing, untrusted logging input, and resource exhaustion. It MUST relate these to GSMA FS.19 threat categories, identify mitigations and residual risks, and name later-feature boundaries without claiming their protections already exist.

#### Releases and acceptance evidence

- **FR-026**: Version tags MUST produce a downloadable CycloneDX software bill of materials attached to the corresponding release, identifying the project revision/version and all shipped components, including transitive runtime packages. The release inventory MUST also identify build, documentation, and test-only package dependencies, including transitive packages, separately from shipped components so consumers can distinguish their roles. Release notes MUST reference the runtime toolchain's published source inventories; missing generation or attachment MUST fail visibly.
- **FR-027**: F2 completion MUST include the actual `v0.1.0` release covering accepted F1+F2, with its bill of materials attached, a live documentation site, and inspected active branch protection/private reporting settings. Workflow definitions alone are insufficient evidence.
- **FR-028**: Acceptance evidence MUST include local negative demonstrations of each failure class listed below, plus at least one real red smoke-test pull request closed unmerged. Deliberately broken fixtures MUST NOT enter the accepted main branch.
- **FR-029**: Existing F1 acceptance behavior and the verified T051 result and limitation MUST remain accurately represented. F2 introduces no routing, forwarding, new bootstrap/peer-file settings, runtime configuration reload, alarms, or management interface.
- **FR-030**: Scheduled or manually initiated update evaluation MUST identify newer supported OTP patches, changes to packages used by each supported native build or release, and new distribution releases. Ubuntu 26.04 amd64 is the initial target; a developer host is not required to use Ubuntu 24.04. Each supported platform MUST have distinct verified native package and release evidence, and unsupported platforms MUST fail explicitly. Evaluation MUST distinguish package updates on an approved platform from platform-migration candidates; detection MUST NOT automatically change supported platforms.
- **FR-031**: For an eligible candidate, automation MUST derive a complete candidate set of affected language/toolchain pins and locks, dependency identities, integrity evidence, native and release manifests, and release inventory from verified source and resolved artifacts in an isolated, reproducible environment. Native system evidence is recorded per build and does not require a committed Ubuntu 26.04 lock. It MUST independently reproduce and reconcile those inputs and inventories, or fail explicitly without publishing partial changes. A platform migration MUST include compatibility assessment and explicit maintainer approval, including F11 lifecycle compatibility where applicable.
- **FR-032**: Candidate validation MUST audit the complete candidate inventory across runtime, build, documentation and test groups, including transitives, retain revision-bound results for review, and execute applicable required checks. Findings, unsupported inputs, missing evidence, drift, scanner errors, and unavailable services MUST remain distinct visible failures; none may be reported as clean or bypass the merge/release gates. A vulnerable candidate MAY be presented for remediation review with its failed result. Before merge and release, the audit MUST run again against the exact candidate revision; required checks and manual review remain mandatory.

### Acceptance Evidence Matrix

Each negative demonstration records the tested revision, controlled change, command/check or run identifier, expected and actual failure, and restoration of the valid baseline. The real defective pull request additionally records its hosted check result and closed-unmerged state. Hosted protection, private-reporting, site and release criteria require inspection of their actual active state and revision, not merely local configuration or workflow definitions.

| Class | Controlled defect | Required outcome | Requirements |
|---|---|---|---|
| N1 | Compiler warning | Required build check fails | FR-009 |
| N2 | Undefined, deprecated, unsafe, or undocumented call; exercise each category | Required call analysis fails for each category | FR-009 |
| N3 | Incorrect executable example, separately in module docs and a Markdown guide | Documentation example checks fail for both | FR-011, FR-020 |
| N4 | Missing public documentation; missing configuration parameter; extra configuration parameter | Documentation completeness checks fail for each defect | FR-018, FR-019 |
| N5 | Static type error, including confused identifier types | Required static analysis fails | FR-009, FR-015 |
| N6 | Combined coverage below 80% | Coverage gate fails; separate boundary check accepts 80% | FR-010 |
| N7 | Changed event definition without updated catalogue | Catalogue consistency check fails | FR-021 |
| N8 | README feature status differs from roadmap | Status consistency check fails | FR-017 |
| N9 | Controlled known-vulnerable dependency inventory | Audit identifies the package/version and fails | FR-012 |
| N10 | Inconsistently formatted source | Format check fails | FR-014 |
| N11 | Injected invalid-input regression, separately for both F1 input boundaries | Generated-input checks fail and report reproducible cases | FR-016 |
| N12 | Unavailable advisory service; unsupported audit inventory | Audit reports an error, not a clean result, for each defect | FR-012 |
| N13 | Candidate input, lock, manifest, or independent-resolution mismatch | Regeneration fails visibly without publishing partial changes | FR-031 |
| N14 | Candidate audit finding; advisory-service error | Candidate remains blocked and retains the distinct finding or error result for each case | FR-032 |

### Key Entities *(include if feature involves data)*

- **Contribution**: Proposed revision, contributor sign-off, required check results, review state, and merge eligibility.
- **Quality gate**: Named required/advisory verification, target revision/runtime baseline, terminal result, and diagnostic evidence.
- **Configuration parameter definition**: Parameter name/path, source, reader modules, type/unit, default, valid values, change class, and validation effect; shared authority for completeness comparisons.
- **Event definition**: Existing event name, level, fields, and meaning, with its generated operator catalogue entry.
- **Documentation inventory**: Required pages and public API entries, delivered/placeholder state, completing feature, and example classification.
- **Release**: Version, accepted source revision, change history, bill of materials distinguishing shipped components from build/documentation/test-only dependencies, and publication result.
- **Acceptance evidence**: Scenario, controlled defect or positive operation, expected/observed result, revision, and reproduction details.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: All mandatory checks pass for the accepted F2 revision, every N1-N14 negative demonstration produces its expected failure, and at least one real defective pull request is demonstrably blocked and closed unmerged.
- **SC-002**: Combined handwritten-core coverage is at least 80%; a below-threshold result is rejected and the threshold boundary is accepted.
- **SC-003**: Every required governance document and all six initial decision records exist and contain the agreed policies; private vulnerability reporting and main-branch protection are verified active.
- **SC-004**: Documentation covers 100% of public modules/API entries, configuration parameters, and existing event names; all required pages exist, all executable examples pass, and zero documentation build warnings or stale catalogue/status mismatches remain.
- **SC-005**: After the accepted main-branch publication completes, the public documentation site serves both guides and API reference for that revision; no missing required guide is concealed by a broken link.
- **SC-006**: Release `v0.1.0` is available with a downloadable bill of materials matching its revision and version, accounting for 100% of runtime/build/documentation/test package dependencies including transitive packages, and distinguishing shipped components from development-only dependencies.
- **SC-007**: Both deferred F1 malformed-input boundaries run in mandatory validation, an injected regression is detected in each, and every detected failure provides reproduction information.
- **SC-008**: Existing F1 regression tests continue to pass without protocol behavior changes; T051's local pass and its production-deployment limitation remain accurately labeled.
- **SC-009**: Controlled supported OTP-patch and native-package candidates each demonstrate detection and successful isolated regeneration with two independent resolutions reconciling the complete inventory on the selected supported platform; both profiles and the all-group audit are checked. A controlled distribution-release candidate demonstrates detection and either approved candidate verification or an explicit unsupported/error result without changing platform support. Changed inputs, an active finding, and an unavailable audit service each prevent a successful merge/release result. Evidence identifies the candidate revision and platform and supports maintainer review.

## Assumptions

- The current invocation and constitution take precedence over conflicting draft language. Specifically, the F2 increment draft's Markdown-doctest deferral to F4 is superseded by FR-020; executable Markdown examples are in F2 scope. No constitutional waiver is assumed.
- Previously agreed governance choices remain applicable: Apache-2.0, manual DCO review, zero required approvals initially, any merge method, the agreed conduct contact and security response expectations, and the six decision records.
- `main` is the intended protected integration branch. The current checkout is on `master`; establishing the actual default/protected branch is an implementation prerequisite, not a branch rename performed by this specification command.
- A maintainer can provide the repository permissions needed for protection, private reporting, publishing, and release setup. Missing permissions are reported as blockers rather than accepted as completed configuration.
- Runtime compatibility exploration is advisory; the exact baseline remains authoritative until an update proposal is accepted.
- Particular formatter, scanner, dependency updater, documentation runner, SBOM generator, cache layout, and workflow architecture belong to planning. Proposed tools in the increment draft must be verified to support the actual repository formats; inability to support them does not waive the required outcomes.
- F1 remains the accepted behavior baseline, including the later-verified T051 local pass. This does not claim production deployment acceptance beyond the recorded local validation.
- User/developer documentation follows the established project-plan structure rather than introducing a second competing directory layout.
- Elixir tooling begins in F15, independent interoperability validation in F7, runtime reconfiguration in F10, and service-manager integration in F11. Long-running external fuzzing, signed-release attestations, and future-feature page completion are not part of F2.
- F2 adds no operational settings, log event names, or alarms. Existing F1 event/security/privacy contracts still apply to generated-input testing and documentation examples; no secrets or real subscriber data are needed in fixtures.
- Candidate regeneration covers dependencies of the selected build and release, not arbitrary tools on a contributor's workstation. A newly detected distribution release does not itself establish support or require an immediate migration. Ubuntu 24.04 artifacts and audit observations are not interchangeable with Ubuntu 26.04 evidence.

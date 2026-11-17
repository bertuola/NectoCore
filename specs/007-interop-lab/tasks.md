# Tasks: F7 Interoperability Lab

**Input**: `specs/007-interop-lab/{spec,plan,research,data-model,quickstart}.md` and `specs/007-interop-lab/contracts/`

**Policy update**: Required F7 acceptance is local synthetic/loopback tests
plus repository governance checks. The external-peer tasks and outcomes below
are optional or historical; their unchecked status does not block F7 or CI.
Synthetic results must not be described as independent interoperability.
The results script's external-run `passed` status and provenance checks apply
only to optional external reports; they do not define F7 acceptance.

The previous checklist described a manual-only lab and different stories.
Existing scripts, documents and historical results are inputs, not evidence
that these revised tasks are complete. Preserve prior evidence and unrelated
work. External prerequisites are not assumed available: record blockers
without marking a task complete or a scenario passed.

The 2026-11-15 independent-simulator decision and subsequent policy update
supersede external-stack acceptance language in historical tasks. Their prior
fixture and external evidence is preserved as historical; Phase 11 is optional
external-evaluation work, not an acceptance prerequisite.

**Format**: `[P]` denotes independent work in different files after its
prerequisites; `[USn]` identifies the story. Tests below verify the explicitly
requested independent scenarios and harness/evidence contracts. Write
focused automated checks before the corresponding implementation.

## Phase 1: Setup

- [X] T001 Verify and update `.gitignore` for private `scripts/interop/interop.local.env`, `interop-evidence/`, `.pcap` and `.pcapng` files; verify existing F7 scripts and reports without deleting or overwriting private data.
- [X] T002 [P] Update `scripts/interop/interop.local.env.example` with placeholder-only local/CI profiles, stable MME and primary/alternate HSS endpoints, isolated network, transport, vendor executable hook paths and license references; document argument-vector invocation rather than shell evaluation.
- [X] T003 [P] Reconcile `docs/increments/F7.md` with `specs/007-interop-lab/spec.md` and the external-peer plan, retaining honest local acceptance status and labeling external prerequisites optional.

## Phase 2: Foundational contracts

**Purpose**: Shared, fail-closed lab configuration, evidence model and
capture safety required by both execution profiles.

- [X] T004 Add focused checks in `test/governance/interop_foundation_tests.sh` for ignored private paths, unique owner-only run directories, invalid/missing configuration, bounded timeouts, argument-vector hooks, cleanup ownership and nonzero blocked outcomes; run them against the existing scripts before implementation.
- [X] T005 Add privacy checks in `test/governance/interop_capture_tests.sh` using synthetic TCP and SCTP fixtures, variable link/IP/transport headers, segmented or coalesced Diameter traffic, malformed/truncated frames and AVP sentinel bytes; require refusal of any capture that cannot be proven free of AVP bytes.
- [X] T006 Implement shared preflight and safe hook execution in `scripts/interop/common.sh`: validate ignored private configuration, distinct stable endpoints, a dedicated interface and test-only IPv4 CIDR with direct routes, synthetic data, owner-only fresh run directory, finite deadlines, pinned runtime and authorized vendor access; reject unsafe or unprovable setup explicitly. The operator verifies physical isolation.
- [X] T007 Update `scripts/interop/render-config.sh` to render private OpenDSC configuration under the run directory for both transports and the distinct primary/alternate HSS routes, using the current F10 schema, a dedicated listener port per inbound peer, F8 transport settings and actual source-address admission; verify it with `test/governance/interop_render_tests.sh`.
- [X] T008 Replace the existing full-payload/sudo capture flow in `scripts/interop/capture.sh` with pre-persistence filtering, and implement an independent fail-closed verifier in `scripts/interop/verify-capture.sh`: never persist AVP bytes, track TCP stream and SCTP chunk boundaries, validate variable link/IP/transport framing, and reject unsupported or ambiguous traffic rather than relying on a fixed snap length.
- [X] T009 Update `scripts/interop/collect-logs.sh` to collect the current run's events on success and failure into owner-only private storage, and produce only allowlisted sanitized log observations for publication; verify it with `test/governance/interop_logs_tests.sh`.
- [X] T010 Implement run and peer metadata validation in `scripts/interop/results.sh` and its checks in `test/governance/interop_results_tests.sh`: “Record MME and HSS separately for every external run. Do not infer version/build. An external run cannot be reported as passed until actual versions are recorded in its report.” “`run_id` is unique and never reused. `overall_status` is `running`, `passed`, `failed`, or `blocked`. Required tools and peer versions are captured before cases begin.” Initialization verifies the recorded Git commit and worktree state, publishes only after syncing its data, failed/blocked terminal consistency is checked, and an owner-only persistent run-ID registry and authority sentinel reject reuse and missing-registry history; updates require the original reservation. An explicitly confirmed complete backup can restore a lost or legacy registry, with interrupted recovery blocking all use. Required local/CI synthetic-case coverage and exact published-report metadata/capture matching are checked; passing an optional external report remains disabled until its independent-run provenance and full scenario evidence validate. This external-report rule does not gate F7's local synthetic acceptance. Verified by `interop_results_tests.sh`, including reservation reuse, missing-history rejection, confirmed backup recovery, interrupted-recovery blocking, required local/CI coverage, exact report/capture binding, and the external-report acceptance gate.
- [X] T011 Implement scenario and capture manifest validation in `scripts/interop/results.sh` and its checks in `test/governance/interop_foundation_tests.sh`: “Status is `passed`, `failed`, `blocked`, or `not_run`. A pass requires the contract's wire and OpenDSC evidence. A blocked or not-run case has a nonempty reason and cannot contribute to acceptance as passed.” “Contains transport metadata and the Diameter common header only; contains no AVP payload. A failed/missing privacy check prevents use or upload. Local artifacts remain ignored; CI artifacts use synthetic identities and short retention.” Enforce capture ownership, SHA-256, timestamps and nonempty references. Initial F1, F3, F5 and F6 cases use verified wire, sanitized logs and local synthetic endpoint observations, including inbound and outbound identity/direction and duplicate rejections, outbound connection refusal and Tc retry, inbound and outbound TCP and single-homed SCTP capabilities timeout, outbound watchdog failure and Tw retry, peer-initiated disconnect for each defined cause and direction, concurrent shutdown with one unanswered DPA, unavailable pools and direct-host no-failover and connection-failure exception cases. End-to-end evidence correlates ordered peer setup, S6a exchanges, HSS alarm and recovery, resumed relay, and the original and recovered connections. `I-F4-01` ties peer-up, ULR/AIR route events, and unknown-peer rejection to the complete verified capture; each selected raw event must match the complete hash-bound sanitized stream and scenario interval, and unreferenced in-window F4 events fail. The selected event schema rejects unknown/never-log fields and unbounded reason details, and the full F4 raw window rejects catalogued never-log field names even on unselected events. The sanitized event writer enforces its complete output schema and limits published strings to fixed allowlists; this does not prove that private raw journals are free of sensitive values or complete. Negative wire assertions require a sealed zero-drop capture window; per-case private configuration snapshots support differently configured cases. `I-F2-01` remains a repository-level gate, not a peer scenario. Verified by `interop_results_oracle_tests.py`, `interop_oracle_tests.py`, and `interop_scenarios_tests.sh`; external-run provenance applies only to optional external reports and does not gate local F7 acceptance.
- [X] T012 Finish the shared results/private-configuration boundary in `scripts/interop/results.sh` and `scripts/interop/common.sh`: “Resides only in operator-owned ignored configuration or CI secrets. Never copy values into tracked reports, manifests, or logs.” Validate permitted fields, redact identities and preserve `running` → terminal state and unreached `not_run` reasons without success-shaped defaults.
- [X] T013 Run the foundation checks in `test/governance/interop_foundation_tests.sh` and `test/governance/interop_capture_tests.sh` and fix failures before starting either execution profile; verify no AVP bytes are ever persisted even on capture/verifier failure.

## Phase 3: User Story 1 — Run required local synthetic verification (P1, MVP)

**Goal**: Required local synthetic/loopback tests exercise F1, F3, F6 and
end-to-end behavior; optional external tooling records separate evidence.

**Required test**: Run the focused synthetic/loopback suites and repository
governance checks. External-peer results are optional and cannot replace or
augment local test results as proof of independent interoperability.

- [X] T014 [P] [US1] Add local lifecycle and failure-path checks in `test/governance/interop_local_tests.sh` for one-command Make dispatch, bounded event readiness, explicit local/CI manual-trigger behavior, blocked failure evidence, unique run IDs and stopping only resources owned by the invocation. Verified against a fixture repository without vendor access.
- [X] T015 [P] [US1] Add scenario-oracle checks in `test/governance/interop_scenarios_tests.sh` for unknown-peer 3010/no admission, ULR/ULA, AIR/AIA, host/realm precedence, forbidden targets, all-unavailable 3002, direct-host trigger distinctions and failover T flag/End-to-End correlation; fixture assertions are governance checks, not protocol execution or external interoperability evidence.
- [X] T016 [US1] Implement local lifecycle in `scripts/interop/lab.sh`: preflight, invoke operator-provided vendor start/readiness/stop hooks with finite deadlines, start capture before peer traffic, render/start OpenDSC, wait for peer-up evidence, collect failure evidence, and clean up only run-owned resources. Fixtures cover capture-startup timeout and startup through capture readiness, node startup, and peer-up events followed by a vendor-start failure; they verify owned-process teardown, bounded down-hook cleanup, and preserved evidence. External execution is outside local acceptance.
- [X] T017 [US1] Complete `make interop` in `Makefile` as the supported local profile, propagating failures and producing a run manifest and reviewable sanitized report update. Make dispatch, unique private run manifests, blocked outcomes, and validated `report-review.md` generation are implemented and covered by `interop_local_tests.sh`; unsupported scenarios remain explicitly blocked until their drivers are complete.
- [X] T018 [US1] Implement the F1 peer-based mapped case drivers in `scripts/interop/scenarios.sh`: capabilities/admission, identity/source/direction/duplicate cases, watchdog, disconnect and unknown-source 3010 with no admission; record header capture plus sanitized CEA and OpenDSC event evidence. The full F1 matrix dispatches through strict observations and existing wire/event oracles. Validated inbound, MME-outbound, HSS-outbound, and intentional MME host/realm-mismatch profiles are rendered per case and hash-bound in the private result snapshot. Direction changes start capture first, include configured remote ports in the capture filter, call `configure CASE_ID PEER_PROFILE`, restart only the owned OpenDSC process, and wait for bounded node/peer evidence. Focused coverage passes in `interop_render_tests.sh`, `interop_scenario_dispatch_tests.sh`, `interop_local_tests.sh`, `interop_results_oracle_tests.py`, and `interop_capture_session_tests.py`. Independent-peer execution remains outside local acceptance.
- [X] T019 [US1] Implement F3 ULR/ULA and AIR/AIA drivers in `scripts/interop/scenarios.sh` with independent MME/HSS triggers, matching identifiers, sanitized endpoint AVP/result assertions and absence of persisted subscriber/authentication payload. Both cases use independent trigger output, strict allowlisted observations, verified header capture, sanitized event references, and the existing correlation oracles; covered by `interop_observation_tests.py`, `interop_results_oracle_tests.py`, and `interop_scenario_dispatch_tests.sh`.
- [X] T020 [US1] Implement F6 realm/host precedence, ineligible targets and two-HSS failover in `scripts/interop/scenarios.sh`; assert first T clear, alternate retry T set and preserved End-to-End, allow Hop-by-Hop changes, and verify F6 FR-003's direct-host connection-failure exception and its no-failover timeout/Result-Code cases; cite RFC 6733 §5.5.4. All six F6 cases now dispatch through strict sanitized observations and the existing wire/event oracles, including ineligible-pool, direct-host no-failover, and connection-failure exception paths. Covered by observation-schema, scenario-dispatch, and scenario-oracle tests; commercial execution remains blocked pending authorized peers.
- [X] T021 [US1] Implement the mapped F4 structured logging, F5 raise/clear and F1–F6 end-to-end checks in `scripts/interop/scenarios.sh`; correlate event, alarm, routing and header evidence and distinguish external blockers from product failures. Keep F2 governance as repository-level checks in T041/T043, not as a peer scenario. The F4, F5, and E2E triggers now use strict nested observation schemas and select the required ordered peer/routing/alarm event references for the existing complete-window wire/log oracles. Covered by sanitizer, scenario dispatch, and oracle suites; independent-peer execution is not required for acceptance.
- [X] T022 [US1] Update `docs/interop/runbook.md` with one-command Linux execution, explicit vendor hook/manual trigger contract, prerequisites and bounded cleanup; map each F1–F6 case and end-to-end case to its originating acceptance criteria with steps, expected wire/log/alarm/routing outcomes and pass/fail fields, separate TCP/SCTP and deferred multihoming/TLS. Replaced stale single-listener/manual instructions with the current three-listener Make workflow and added traceability for all result-manifest cases, including explicit blocked behavior and transport/deferred boundaries.
- [X] T023 [US1] Create `docs/interop/F7.md` as the canonical placeholder-only report, linking `docs/interop/mme-hss.md` as historical evidence without reclassifying it; include FR-002 metadata, each case and transport, sanitized capture references, deferred scope, blockers and executor/reviewer/date/overall sign-off fields.
- [X] T024 [US1] Run the focused local and scenario checks in `test/governance/interop_local_tests.sh` and `test/governance/interop_scenarios_tests.sh`; exercise blocked preflight and owned-process teardown without vendor access and fix regressions before the commercial run. Both suites passed.
## Phase 4: User Story 2 — External workflow governance

**Goal**: A manually dispatched, isolated external workflow may collect
additional interoperability evidence; ordinary CI remains synthetic/local.

**Optional external test**: On a provisioned trusted runner, `make interop-ci`
may run external scenarios. This workflow is not part of required acceptance.

- [X] T027 [P] [US2] Add rootless profile and failure-path checks in `test/governance/interop_ci_tests.sh` for noninteractive operation, no sudo/privileged containers or host-network changes, mandatory cases, missing license/runner/capture blockers and no alternate peer fallback. Tests assert the exact CI case set, rootless/unprivileged preflight, no manual trigger or project-peer fallback, missing license rejection, and fail-closed capture startup without a runner.
- [X] T028 [P] [US2] Add workflow security and artifact checks in `test/governance/interop_workflow_tests.sh` for trusted-revision gating, isolated runner selection, pinned actions, upload on failure, current-run allowlisting, short retention and exclusion of unsafe or missing captures. The suite validates main-only manual dispatch, custom non-root runner labels, full-SHA action pins, staged-directory-only upload with three-day retention, and always-run upload/cleanup.
- [X] T029 [US2] Implement the noninteractive rootless profile in `scripts/interop/lab.sh` and add `make interop-ci` in `Makefile`, reusing the F1/F3/F6 case drivers while requiring the same licensed commercial peers, synthetic data, unprivileged ports and explicit nonzero blockers. The target uses the six-case mandatory subset, has no manual or test-peer fallback, and blocks preflight on an absent license reference; dispatch is operator-controlled and non-gating.
- [X] T030 [US2] Add current-run-only artifact staging in `scripts/interop/stage-artifacts.sh`: allowlist sanitized manifest/logs and privacy-verified header captures, enforce hashes and required evidence, exclude private inputs and stale runs, and preserve safe failure diagnostics without uploading unsafe files. Implemented with a current-run allowlist, result/registry and capture validation, staged-file hashes, private-input exclusion, and sanitized-only failure fallback; covered by blocked-run, hash binding, invalid-capture exclusion, and incomplete-log tests in `interop_results_oracle_tests.py`.
- [X] T031 [US2] Add the commercial interop job in `.github/workflows/ci.yml` or a dedicated `.github/workflows/interop.yml` using a dedicated isolated non-root runner and repository-pinned actions; gate execution to trusted revisions, never grant vendor/lab access to untrusted PR code, and upload staged evidence even when scenarios fail. Added a manual-main-only workflow on the `opendsc-interop` self-hosted runner, environment-scoped private configuration, pinned actions, and always-run current-run staging/upload. Runner/environment provisioning is an operational prerequisite for dispatch only.
## Phase 5: User Story 3 — Reuse independent result records (P2)

**Goal**: Later features can add independently reviewable evidence without
overwriting F7 or historical results.

**Independent test**: Create a synthetic later-feature report from the
template, confirm required peer/build, scenario, outcome, capture, privacy
and sign-off fields, and verify existing feature reports remain unchanged.

- [X] T033 [P] [US3] Add a reusable-report check in `test/governance/interop_report_tests.sh` covering required version, scenario, status/reason, capture reference and sign-off fields, placeholder-only publication and preservation of existing feature reports.
- [X] T034 [US3] Update `docs/interop/template.md` with reusable `docs/interop/<feature>.md` result and case sections, sanitized manifest/capture references, peer and runtime metadata, transport, deferred/blocked status and sign-off; do not amend the constitution.
- [X] T035 [US3] Update `docs/interop/README.md` to link the canonical F7 report, historical report, runbook and reusable template, and explain how later features add separate records without replacing prior evidence.
- [X] T036 [US3] Run `test/governance/interop_report_tests.sh` against a synthetic later-feature record and verify `docs/interop/F7.md` and `docs/interop/mme-hss.md` are unchanged by that exercise.

## Phase 6: Polish and cross-cutting acceptance

- [X] T037 Register `docs/interop/F7.md`, `docs/interop/runbook.md`, `docs/interop/template.md` and the completed `docs/interop/README.md` in `test/fixtures/documentation-inventory.config` and `rebar.config`; set `introduced_release => undefined`, update shifted example line numbers and any affected documentation tests.
- [X] T038 Update `README.md`, `CHANGELOG.md`, `docs/project-plan.md` and `docs/increments/F7.md` to describe the actual delivered lab and consistent acceptance status; preserve the F1 T051 waiver and validated README coverage wording.
- [X] T039 Review `docs/security/threat-model.md` for the vendor hooks, trusted runner, credentials and evidence-publication boundary, and update it if the implementation changes the documented attack surface.
- [X] T040 Add `docs/adr/0014-f7-interop-evidence.md` documenting the chosen pre-persistence capture/filtering design, supported framing, fail-closed limits, trusted-runner boundary and alternatives; register it in `rebar.config` and `test/fixtures/documentation-inventory.config` as required.
- [X] T041 Wire the fixture-based checks in `test/governance/interop_foundation_tests.sh`, `test/governance/interop_render_tests.sh`, `test/governance/interop_capture_tests.sh`, `test/governance/interop_logs_tests.sh`, `test/governance/interop_results_tests.sh`, `test/governance/interop_local_tests.sh`, `test/governance/interop_scenarios_tests.sh`, `test/governance/interop_ci_tests.sh`, `test/governance/interop_workflow_tests.sh` and `test/governance/interop_report_tests.sh` into the ordinary PR/main pipeline in `.github/workflows/ci.yml`, without vendor credentials or commercial lab access; ensure failures fail the required check. The CI contract step runs all listed fixture suites and the supporting schema, capture-session, startup, and harness-wiring checks; the workflow contract test confirms the commercial job remains separate from ordinary PR CI.
- [X] T042 Verify tracked files and sanitized outputs contain no private configuration, real network identifiers, credentials, raw journals or pcaps using `git ls-files`, `git check-ignore` and the privacy checks in `test/governance/interop_capture_tests.sh` and `test/governance/interop_report_tests.sh`.
- [ ] T043 Run the ordered repository acceptance sequence in `docs/development/testing.md` with pinned OTP/rebar and record exact commands and outcomes in `docs/interop/F7.md`. Fresh 2026-11-17 run: strict OTP, formatting, compile, xref, Dialyzer, release, catalogue, README and strict ExDoc checks passed; EUnit ran 983 tests and failed 8 (one alarm-disk `noproc`, seven dependency-tool inventory failures caused by `_build/default/lib/src`). A targeted alarm-disk EUnit rerun passed; focused EUnit of `opendsc_tooling_tests` still failed 2 inventory assertions. Full Common Test and coverage gates were therefore not reached; focused routing CT (50 tests) and docs CT (9 tests) passed. Default/test dependency checks and audits remain blocked by the dirty shared worktree; see the T060 provenance note. Keep T043 open until the complete sequence passes from an authorized clean source state.
- [ ] T044 Verify the local synthetic/loopback commands and repository governance evidence in `specs/007-interop-lab/quickstart.md`; after T043 and required local tests pass, obtain owner sign-off and record the actual F7 status.

## Dependencies and execution order

- Setup T001–T003 precedes foundation T004–T013. T004/T005 are written before implementation; T006–T012 follow their relevant tests and T013 verifies the foundation.
- US1 follows the foundation. T014/T015 precede local synthetic verification; T017–T024 describe the optional external harness.
- US2 follows the foundation. T027/T028/T041 check local workflow governance; T029–T031 implement the optional external workflow. Runner access and external peers are not F7 gates.
- US3 follows the shared data/evidence contracts. T033 precedes T034–T036. It does not depend on an independent run; T036 preserves the existing F7 and historical reports.
- T037–T044 follow the relevant story artifacts. T041 depends on fixture-based governance checks and must precede T043. T040 must be registered before documentation gates in T043. T044 depends on local synthetic tests and repository gates; it does not depend on external peers.
- T060 and T043 cover the repository acceptance gates; T044 records the resulting local status and owner sign-off. The multihoming profile is opt-in and does not replace or gate baseline local acceptance.

## Parallel opportunities

- Setup: T002 and T003 can run together; both are independent of T001's file changes.
- US1: T014 and T015 can run together before their implementation; lifecycle and scenario work must coordinate shared files.
- US2: T027 and T028 can run together before CI implementation; artifact staging T030 can proceed independently of T029 after its contract tests.
- US3: T033 can proceed independently of local/CI story implementation after the foundation; report/template changes must not collide with US1's report.
- US2 and US3 can proceed in parallel once their stated prerequisites are met; serialize updates to `docs/interop/F7.md` and other shared files.

## Implementation strategy

1. Deliver setup and fail-closed shared configuration, results and capture safety.
2. Verify required protocol behavior with local synthetic/loopback tests.
3. Keep the external-peer workflow and reusable external report as optional supplements; synthetic tests do not establish independent interoperability.
4. Complete documentation inventory and ordered repository gates. Keep failed or unavailable external cases visibly blocked until they are actually rerun and signed off.

## Phase 7: Convergence

- [X] T045 Implement a fail-closed positive provenance path for the optional external-run report in `scripts/interop/results.py`: after T046 supplies the per-peer metadata, allow an external report to say `passed` only when current-run independent-peer provenance, complete external scenario coverage, wire/log evidence, capture hashes, and the canonical report all validate. Replace the unconditional `independent run provenance validation is not yet available` rejection without weakening blocked/failed handling; add tests for a valid complete external pass and for mismatched or tampered provenance/evidence. This report-validation rule does not determine or block local synthetic F7 acceptance. Per SC-001, SC-008, FR-001 and AS-09 (missing).
- [X] T046 Complete the FR-002 run metadata and public report schema in `scripts/interop/common.sh`, `scripts/interop/lab.sh`, `scripts/interop/results.py`, `docs/interop/F7.md`, and focused governance tests. Record MME, primary HSS, and alternate HSS separately, including each implementation/build/stack version, observed Origin-Host/Origin-Realm, placeholder-safe IP/port plan, advertised CER/CEA capabilities and applications, and Tc/Tw. Reject missing or inferred per-peer values; preserve FR-003 by keeping real identifiers in ignored/private storage and using placeholders in committed reports. Per FR-002, FR-003, SC-002 and SC-007 (partial).

## Phase 8: Convergence

- [X] T047 Snapshot the actually observed Origin-Host/Origin-Realm and real peer address plan in an owner-only, gitignored per-run sidecar; bind its hash to the run manifest and validate it on pass, while excluding raw values from the canonical report and CI artifacts. Add missing, mismatch, and tampering tests. Per FR-002, FR-003 and SC-002 (partial).

## Phase 9: Convergence

- [X] T048 Enforce an exact top-level run-result schema in `scripts/interop/stage_artifacts.py` before staging; reject unknown/private fields and add a test proving injected real identities or endpoint values cannot appear in staged CI artifacts. Per FR-011, FR-020, SC-003 and T047 (partial).

## Phase 10: Convergence

- [X] T049 Fail-stop scenario dispatch when an owned capture cannot be interrupted; ensure no later case overwrites its process handle, clean up all still-owned processes before terminalizing the run, and add failure-path tests proving no subsequent trigger starts and cleanup failure remains visible. Per T016, FR-001, FR-012 and FR-021 (partial).

## Phase 11: Multihoming profile implementation

- [X] T054 Implement `make interop-sctp-multihoming`, private dual-address configuration rendering, two-network preflight and a bounded independent operator-hook lifecycle in `scripts/interop/`; preserve the default baseline and always attempt cleanup after attempted startup. Per FR-022 and the approved optional path-failover scope.
- [X] T055 Add focused rendering, isolation, hook-output privacy, cleanup, same-association and sealed-evidence tests; wire them into ordinary CI and document the optional hook/evidence contract. Validate supplementary results without treating fixtures as independent interoperability. Per FR-021, FR-022 and plan: optional local profile.

## Phase 12: Convergence

- [X] T057 Update the canonical F7 report's scenario reasons and status summary to distinguish optional independent-peer evaluation from required local acceptance, identify Open5GS probes as evaluation-only, and retain optional scenarios as not_run until evidence is recorded per FR-001 (partial).

## Phase 13: Convergence

- [ ] T060 HIGH Complete the default/test dependency inventory checks and audits from an authorized clean source worktree, then record the full ordered pinned acceptance sequence per SC-006, plan: acceptance and Constitution XI/XIX. The 2026-11-17 EUnit run confirmed `_build/default/lib/src` is an unexpected package directory containing only an empty, executable `opendsc.app.src`; its owner is reported as `UNKNOWN`, and opening it returned EACCES. Provenance is not established, so it was not removed. The OTP source archive is optional and its SHA-256 (`c79966661e35fe4aff8ec003db63682e3b33b10b672220d51bf93c0a9244b049`) matches the lock. A default dependency check retried with the archive failed early because `_build/default/lib/src` adds an unexpected package directory. The shared source worktree is dirty; complete checks and audits remain outstanding. Resume from an authorized clean source state and resolve the artifact provenance.

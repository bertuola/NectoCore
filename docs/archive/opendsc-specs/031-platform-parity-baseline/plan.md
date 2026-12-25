# Implementation Plan: Platform Parity Baseline

**Branch**: `031-platform-parity-baseline` | **Date**: 2026-12-11 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `/specs/031-platform-parity-baseline/spec.md`

## Summary

Establish P0 as a reproducible source baseline for the platform split. Generate
a candidate-specific provisional JSON report using a new repository escript that runs EUnit,
Common Test, and `rebar3 cover` with fresh exports, while counting declared CT
suites and cases by configured directory. Record the measured tag/revision,
per-module combined line coverage, and explicit interop evidence or an
unavailable reason. Add ADR 0023 with directory ownership and all 19 current
platform-to-Diameter dependency pairs. The application version metadata change
in `src/opendsc.app.src`
is explicitly authorized; do not modify product logic. Document existing
platform-to-Diameter dependencies as violations/debt without refactoring them.

The `v1.0.0` tag may identify the measured source revision when its target
matches or after explicit user authorization to retarget the local tag. The
user authorized that local-only retarget on 2026-12-12 from
`ef1e36c223a50f7fc7e4832d6fd5c85cb3c28b42` to candidate
`4e2403834fd18ff47af87c6c81a4cb1a7b3dc586`; no remote tag was pushed. The
generator finalized the complete report at `docs/baseline/v1.0.0.json`, while
preserving the candidate-specific provisional report. The new generator, ADR,
and reports are documentation/tooling changes committed after the measured
candidate; both reports identify its candidate SHA.
Constitution 9.0.0 was adopted in PR #14. Once evidence is complete, a matching
local tag permits final parity evidence; an explicit user authorization is
required if the local tag must be retargeted. Completed failed commands remain
marked failed. A local parity report does not establish release verification,
and Build-gate failures still block merging. A remote tag push requires
separate authorization and may trigger automated release publication.

## Technical Context

**Language/Version**: Erlang escript on Erlang/OTP 29.1.2; rebar3 3.28.0.

**Primary Dependencies**: Rebar3 `eunit`, `ct`, and `cover` tasks; OTP `cover`
and built-in `json` modules. No new package dependencies.

**Storage**: A generated, versioned candidate report at an explicit
non-final path; publish `docs/baseline/v1.0.0.json` only when the local tag
matches, after explicit user authorization if a retarget is needed. Temporary
build and coverage exports remain under one `REBAR_BASE_DIR`.

**Testing**: EUnit and Common Test with coverage, then `rebar3 cover`;
fixture-driven generator validation for report parsing and failure paths;
repository Build fast-tier checks.

**Target Platform**: Linux development/CI environment with the pinned
toolchain and the repository's Common Test prerequisites. External interop
uses the existing self-hosted lab workflow and is not dispatched by the
generator.

**Project Type**: Repository maintenance utility and architecture/evidence
documentation; no runtime application feature.

**Performance Goals**: No product runtime performance impact. Generator
completion time is bounded by the existing full test and coverage run.

**Constraints**: No changes under `src/` except the authorized application
version metadata, no product-logic changes, no dependency or toolchain pin
changes, no release-gate weakening, no tag retarget without explicit user
authorization, and no success-shaped report when evidence is missing or stale.
Remote tag pushes require separate authorization. Changes to the existing
release workflow are authorized for investigation, not bypass of checks.
EUnit and CT exports must come from the same fresh `REBAR_BASE_DIR`.

**Scale/Scope**: One versioned baseline, all configured CT directories,
all handwritten application modules not excluded by the current coverage
configuration, and all 19 verified platform-to-Diameter dependency pairs.

## Constitution Check

| Principle or gate | Assessment |
|---|---|
| I–II: correctness and OTP Diameter ownership | Pass. No protocol behavior or Diameter ownership is changed; coverage uses OTP's `cover` APIs. |
| III: hybrid architecture | Pass. The utility is repository tooling and adds no dependency from the Erlang core to management code. |
| VI, XVIII: explicit state and upgrade safety | Pass for design. No runtime process, ETS record, persisted format or dependency changes; the authorized release-version metadata change is classified as a rolling restart. |
| XI: test-first and coverage | Pass. The generator runs EUnit and CT coverage in one fresh build directory; focused tests cover malformed/missing evidence and command failures. |
| XII: documentation with code | Pass when ADR 0023 is registered in `rebar.config` ExDoc extras and `test/fixtures/documentation-inventory.config`, and a changelog entry is added. No README product-status row is added because P0 is not an F1–F26 product feature. |
| XIII: refined increments | Pass after recovery. The missed ordering is recorded in `docs/increments/P0.md`; maintainer Stefano Bertuola accepted that recovery on 2026-12-11. That approval does not cover subsequent amendment or evidence-contract changes. |
| X, XV–XVI: specification, security and privacy | Pass when the spec's configuration/event/alarm and security/privacy acceptance cases are implemented and checked. JSON and diagnostics must exclude secrets and payloads. |
| XX: phase discipline | Pass. No new CI enforcement, workflow-file tests, tool-pin tests, Harden/Operate gates, or coverage threshold is added. |
| Source scope | Application version metadata is the only authorized `src/` change; no product logic or existing reverse coupling is changed. |
| Part B: Build release publication | **Adopted, checks still outstanding.** Constitution 9.0.0 permits an unverified candidate tag; the release workflow's verification job and required inventory/SBOM must succeed for that exact tag and SHA before its publication job creates a draft or publishes artifacts. A local parity report is not release acceptance; a remote push needs separate authorization. The measured candidate contains the authorized version metadata; release verification remains unpassed. |

**Gate status**: The governance amendment is adopted. The current Build fast
tier passes on the pinned toolchain, including EUnit, the three fast CT groups,
and management tests. The separate full baseline collection records nonzero
EUnit/CT outcomes, and release inventory/audit evidence is not complete. After
explicit user authorization, the local `v1.0.0` tag was retargeted to the
measured candidate and the report was finalized. Its failed test outcomes and
`release_verification: not_established` remain explicit; do not claim release
readiness.

## Project Structure

### Documentation and tooling

```text
docs/
├── adr/0023-platform-boundary.md
├── baseline/candidate-4e240383.provisional.json
├── baseline/v1.0.0.json
├── increments/P0.md
└── project-plan.md

scripts/
└── gen_platform_baseline.escript

specs/031-platform-parity-baseline/
├── plan.md
├── research.md
├── data-model.md
└── quickstart.md

rebar.config
test/fixtures/documentation-inventory.config
CHANGELOG.md
```

Only the authorized application version metadata in `src/opendsc.app.src` is
within scope under `src/`.

**Structure Decision**: Keep the generator alongside existing repository
escripts. Use the existing test-profile `ct_opts` directory list as the
inventory root, existing `cover_excl_mods` as the sole generated-module
exclusion source, and the project's existing documentation registrations for
ADR 0023. The baseline JSON is a repository evidence artifact, not an
application API or ExDoc page. No separate `contracts/` directory is needed.

## Design and Execution

1. Verify and preserve pending work; establish a clean candidate `main` source
   revision containing the authorized `1.0.0` metadata and reachable from
   `main`. Report any existing `v1.0.0` mismatch and retain evidence
   provisionally unless the user explicitly authorizes a local retarget. A
   local retarget does not authorize a remote push.
2. Implement `scripts/gen_platform_baseline.escript`. It verifies the pinned
   OTP, clears only prior coverage exports using the established fresh-run
   pattern, runs EUnit and CT with coverage, runs `rebar3 cover`, and analyzes
   line coverage per handwritten module. Commands use direct executable
   invocation, preserve exit statuses, and share the same `REBAR_BASE_DIR`.
   Before and after collection, verify that checkout HEAD equals the
   requested revision and that tracked and additional source, test, build,
   and configuration inputs capable of affecting measurement match it.
   Keep build outputs outside those inputs or independently verify generated
   measurement inputs and their candidate-bound provenance; reject uncertain
   or altered inputs and emit an incomplete diagnostic, not a report.
   The external generator's provisional and finalization invocations and
   explicit CLI inputs are defined in [quickstart.md](quickstart.md).
3. Inventory the `ct_opts` directories and `*_SUITE.erl` modules without
   changing suite/case declarations or the measured case inventory. If an
   existing test harness defect prevents collection, a test-only correction
   may be included in the measured candidate only when the declared inventory
   remains unchanged and the candidate SHA records that correction. Count
   declared case references reachable from `all/0` through nested groups,
   counting repeated case and group references per occurrence and excluding
   unreachable groups; runtime repetition does not multiply the count. Report CT
   execution status separately. Run inventory and CT with
   `OPENDSC_RUN_NETNS` unset and record all other non-secret settings that
   affect suite discovery. Include configured directories with zero
   suites. Reject malformed or incomplete declarations rather than publishing
   partial success. Exercise input/report failures using fixture mode, following
   the existing `check_coverage.escript --fixture` pattern rather than adding
   a suite that would change the baseline's own case count.
4. Require interop metadata independently checked by the operator against the
   GitHub Actions API for this repository, workflow path, event, branch, run
   completion, conclusion and measured SHA. Record the check's source and
   time. The offline generator validates structure and consistency, not
   authenticity. Unverifiable evidence is unavailable with a reason; never
   dispatch the external workflow or read its secrets.
5. Write provisional JSON to an explicit non-final output with candidate SHA,
   pinned toolchain, CT
   inventory, EUnit/CT/coverage outcomes, EUnit+CT per-module line counts,
   coverage provenance, and interop status. Command failures remain visible
   with their exit statuses; a completed failing command is not an incomplete
   collection when identity, inventory, and coverage are valid. Missing or
   invalid evidence requires a separate diagnostic and nonzero exit; missing
   coverage is unavailable/failure, never 0%. Never overwrite a valid final
   baseline with a partial report. When the local `v1.0.0` tag resolves to the
   same SHA (unchanged or retargeted with explicit authorization), validate
   the provisional evidence and atomically finalize
   `docs/baseline/v1.0.0.json` with `baseline.release_verification` set to
   `not_established`. For this candidate, the complete report was finalized
   after explicit local-retarget authorization; its failed commands remain
   marked failed. This is a parity report, not release evidence; it does not
   wait for release checks.
6. Research current directory ownership and trace all 19 platform-to-Diameter
   dependencies. A coupling is a directed source-module/target-module pair,
   grouping compile-time remote type references and runtime calls for that
   pair while excluding comments and documentation-only mentions. Write ADR
   0023 with one row per pair, the immediate platform-to-Diameter prohibition,
   and any contrary references as debt. Stop on a count discrepancy.
7. Register ADR 0023 in ExDoc extras and the documentation inventory, add the
   changelog entry, run documentation and Build checks, and commit the
   artifacts without further `src/` changes. Leave `main` clean. The local
   baseline tag was retargeted with explicit authorization; a remote tag push
   still requires separate authorization. If later separately authorized, a remote tag push
   triggers the existing release workflow; its verification job, inventory
   and SBOM must succeed for that exact tag and SHA before its publication job
   creates a draft or publishes release artifacts. Do not treat local parity
   evidence as satisfying these checks.

## Complexity Tracking

No constitution exception or additional runtime complexity is introduced.

## Phase Gate Check (active phase: Build)

**Lane**: Full. This introduces a repeatable evidence generator, a versioned
machine-readable baseline artifact, and a new architecture boundary decision;
these are related deliverables but not a single small established product
feature pattern. The accepted P0 recovery and the design artifacts support
review before implementation.

| Build gate | How this feature meets it | Status |
|---|---|---|
| fmt, compile with warnings as errors, xref clean | Run repository checks; the new escript is formatted and must compile/execute without warnings or shell-based command construction. The only `src/` change is authorized application version metadata. | Required |
| Protocol behavior tested with EUnit/CT and synthetic peers, failure paths included | No protocol behavior changes; exercise utility success, command failure, stale/missing exports, malformed interop metadata, and output-write failure via fixture mode. Existing protocol suites remain part of the full check. | N/A for new protocol behavior; utility paths required |
| Every protocol behavior cites RFC 6733 / 3GPP TS / IR.88 | No protocol behavior is introduced. | N/A |
| Part A invariants respected (OTP diameter reuse, state ownership, admission, privacy masking) | No runtime modules, state ownership, or admission behavior change; report excludes secrets and payloads. | Pass |
| ADR written only if a new architectural element is introduced | ADR 0023 is explicitly requested to record the platform boundary and current couplings. | Required |
| README feature-status row and CHANGELOG entry updated | P0 is added to the platform/operations roadmap; do not add a false F1–F26 status row. Add the changelog entry. | Pass |

**Not planned in this phase**: automated GitHub dispatch, new dependencies or
pins, an application-side boundary enforcement test, coverage thresholds, or
tests that inspect workflow files, pins, or documentation line numbers.
Investigation of the existing release workflow is authorized, but cannot
weaken the existing release gates.

## Post-design Constitution Check

The design uses only existing test/coverage infrastructure and the pinned
runtime's JSON support. It adds no runtime state, dependency, public service
API, or product-logic changes; application release metadata is updated.
The release upgrade class is rolling restart. The accepted Principle XIII
recovery is recorded in P0, and the ADR/report integration follows the
established ExDoc and documentation-inventory mechanisms. The release
procedure follows adopted constitution 9.0.0; required release verification
remains unpassed. No Harden or Operate gate is introduced.

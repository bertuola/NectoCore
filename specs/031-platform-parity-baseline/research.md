# Research: Platform Parity Baseline

## Decisions

### Test inventory and coverage collection

- **Decision**: The generator runs the pinned OTP check, EUnit with coverage,
  Common Test with coverage, and `rebar3 cover`, all under one
  `REBAR_BASE_DIR`. Suite and declared-case inventory is grouped by the
  Common Test directories configured in the `test` profile. The run outcome
  is recorded separately from those inventory counts. Unset
  `OPENDSC_RUN_NETNS` for both discovery and execution; record all other
  non-secret settings affecting discovery and hold them constant. Count each
  case reference reachable from `all/0` through nested groups, including
  repeated case/group references; exclude unreachable groups and do not
  multiply declared counts for runtime repetitions.
- **Rationale**: `rebar.config` is the authoritative list of Common Test
  directories. Common Test suites declare cases through `all/0` and may
  define grouped cases through `groups/0`; counting only direct entries in
  `all/0` would undercount grouped suites. A stable inventory count is not
  conflated with pass/fail/skip execution totals.
- **Alternatives considered**: Parsing console output or HTML reports was
  rejected because these are presentation formats, not stable data
  interfaces. OTP Common Test's event handler reports execution statistics,
  but per-directory attribution would require another handler and wiring;
  that is not needed for declared inventory counts.
- **Evidence**: `rebar.config` test-profile `ct_opts` and
  `docs/development/testing.md` describe the configured directories.
  Common Test suite/group declarations are present in
  `test/routing/opendsc_routing_SUITE.erl` and other `*_SUITE.erl` files.
  OTP's [Common Test Event Handling documentation](https://www.erlang.org/doc/apps/common_test/event_handler_chapter.html)
  documents `start_info` and `tc_done` as execution events, including the
  limitation that repeat groups can make the initial case count unknown.

### Fresh, combined line coverage

- **Decision**: Report covered and executable line counts and percentage for
  every handwritten application module using the fresh EUnit and Common Test
  exports, then run `rebar3 cover` for the standard repository report.
- **Rationale**: Constitution Principle XI requires coverage across both test
  suites. `scripts/check_coverage.escript` already establishes the supported
  pattern: remove previous exports, require fresh nonempty EUnit and CT
  exports, instrument required modules, import exports, and use
  `cover:analyse(Module, coverage, line)`. Generated dictionaries are
  excluded through the existing `cover_excl_mods` configuration.
- **Alternatives considered**: Parsing aggregate percentages from terminal or
  HTML output was rejected because it cannot reliably attribute covered lines
  to every module. Reusing an existing `_build` export without freshness
  checks was rejected because stale data could produce a false baseline.
- **Evidence**: `scripts/check_coverage.escript`,
  `test/governance/opendsc_coverage_tests.erl`, and
  `docs/development/testing.md` document the current export paths and
  freshness requirements.

### JSON format and repository tooling

- **Decision**: Use OTP 29's built-in `json` encoder for the generated
  baseline, and place the generator in `scripts/` without adding a dependency.
- **Rationale**: Existing repository escripts already encode JSON with
  `json:encode/1`; the pinned runtime and exact dependency locks remain
  unchanged. The JSON is a repository evidence artifact, not a runtime API.
- **Alternatives considered**: Adding a JSON package or exposing the report
  through the application was rejected as unnecessary scope.
- **Evidence**: `scripts/dependencies.escript`, `scripts/check_updates.escript`,
  and other scripts use OTP's native JSON module.

### Interoperability evidence

- **Decision**: The generator accepts explicit interop-result metadata for
  the measured revision, or an explicit unavailable result with a reason. It
  does not dispatch a workflow or access GitHub credentials. An operator
  checks the reported repository, workflow path, event, branch, completed
  conclusion and commit against the GitHub Actions API and records the
  verification source and time; the generator's offline checks cannot prove
  the authenticity of supplied evidence. Failed verification is unavailable,
  not a claimed workflow result.
- **Rationale**: `.github/workflows/interop.yml` is a manually dispatched,
  `main`-only workflow using a self-hosted lab runner and private lab
  configuration. A local report generator should not trigger remote jobs or
  handle those secrets.
- **Alternatives considered**: Querying GitHub Actions for the latest run was
  rejected because “latest” may refer to another revision and would introduce
  credentials/network dependence. Automatically dispatching the workflow was
  rejected because it changes the execution environment and requires secrets.
- **Evidence**: `.github/workflows/interop.yml` and
  `docs/adr/0014-f7-interop-evidence.md`.

### Tag and measured revision

- **Decision**: `v1.0.0` identifies the clean source revision being measured.
  The report, generator, and ADR are added in a follow-up documentation and
  tooling commit and record the measured tag's commit SHA. The generator
  validates the tag/revision relationship and never creates, moves, or
  overwrites tags. Candidate measurement may precede the tag only as
  explicitly provisional evidence, stored outside the final report path.
  With the constitution amendment adopted and the local tag
  matches the candidate, complete parity evidence may be finalized without
  release verification; it must state `release_verification` is
  `not_established`.
- **Decision**: Constitution 9.0.0 was adopted in PR #14. Release publication
  still requires the existing verification job, dependency inventories and
  SBOM to succeed for that exact tag and commit.
  A local candidate tag may support parity-only finalization and does not
  establish release acceptance.
  A remote tag push needs separate authorization and may automatically publish
  a release if checks pass. The application and relx versions were `0.1.0`;
  both have been changed to `1.0.0` in the working tree by explicit
  authorization. The candidate must contain and validate those changes.
- **Rationale**: The JSON cannot contain the SHA of the commit that contains
  that same JSON without a self-referential commit hash. Measuring the tagged
  source revision and committing the evidence afterward preserves an exact,
  verifiable source baseline while keeping the main branch clean.
- **Alternatives considered**: Updating the report repeatedly to encode its
  containing commit was rejected as self-referential. Moving an existing tag
  was rejected by the specification.

### Checkout identity and generated inputs

- **Decision**: Before and after collection, verify that checkout HEAD is the
  requested revision and that source, test, build and configuration inputs
  that can affect measurement match it. Reject unexpected tracked,
  untracked or ignored inputs; generated inputs are permitted only when
  generated and verified from the candidate as part of the run. Reject any
  mismatch with an incomplete diagnostic rather than a successful report.
- **Evidence**: The compile hooks in `rebar.config` generate dictionary
  sources under `generated/` from candidate-controlled scripts and `dia/`
  inputs, so these necessary build products cannot simply be treated as
  arbitrary pre-existing checkout contents.

### Boundary and documentation artifacts

- **Decision**: ADR 0023 records the existing directory ownership map and all
  19 current platform-to-Diameter coupling entries. Each coupling is a distinct
  directed source-module/target-module pair with compile-time remote type
  references and runtime calls grouped as evidence; comments and
  documentation-only mentions are excluded. A different source-audit count is
  reported and reconciled, not forced.
  The immediate platform-to-Diameter rule is stated as policy; any observed
  contrary dependency is listed as debt, not silently reclassified or changed.
- **Rationale**: The maintainer clarified that the prohibition applies now,
  and only application-version metadata may change under `src/`.
- **Alternatives considered**: Refactoring existing dependencies in this
  baseline was rejected because the approved P0 scope is documentation and
  evidence only.
- **Evidence**: `docs/development/architecture.md`, the `src/` layout, and
  the reviewed P0 increment specification.

### Failed or incomplete runs

- **Decision**: An incomplete run exits nonzero and writes a separate
  operator-specified diagnostic with the revision, cause and passed/failed/
  not-run status and exit code for each test/coverage command. If the
  diagnostic cannot be written, report that failure and available outcomes
  on standard error; never replace a valid report with partial evidence.
- **Decision**: A test or coverage command that completed with a nonzero exit
  status is still reportable evidence when required inventory and coverage
  artifacts validate. Preserve its failed outcome and exit status; do not
  call the test run successful or discard its measurements as incomplete.
- **Rationale**: Recording failures and retaining a valid baseline are both
  required; separate artifacts avoid conflating them.

## Unresolved research

Pinned-toolchain candidate validation and release inventory/audit evidence
remain outstanding. Candidate tag creation and parity-only finalization may
proceed after a clean candidate and complete test evidence; release
publication remains separately blocked until its own required checks succeed.
The 19 coupling endpoints and exact directory classifications are documented
in ADR 0023; the ADR review must verify those references against the candidate.

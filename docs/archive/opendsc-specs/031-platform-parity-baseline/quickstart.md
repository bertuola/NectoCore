# Quickstart: Platform Parity Baseline

This guide documents generation and validation of the baseline. Retargeting a
local Git tag requires explicit user authorization; remote tag pushes require
separate authorization.

## Prerequisites

- Linux with the pinned Erlang/OTP 29.1.2 and rebar3 3.28.0.
- Repository test prerequisites, including `tshark` for the capture suite.
- Select a clean `main` candidate revision and create an isolated checkout of
  that exact commit. Do not copy the later generator into the checkout.
- **Tag status**: Constitution 9.0.0 was adopted in PR #14. A matching local
  tag is an unverified candidate, not an accepted release. Never retarget an
  existing tag without explicit authorization.
- A remote tag push requires separate authorization and can trigger the
  existing workflow's release-publication job. The verification job and
  required inventory and SBOM must succeed for that exact tag and commit
  before that job creates a draft or publishes release artifacts. The local
  parity report is not evidence that these gates passed.
- **Version metadata**: The authorized working-tree application and relx
  versions are now `1.0.0`, matching the version required by the existing
  verifier. The selected candidate must contain and validate those changes;
  their presence in the working tree is not release-gate evidence.
- An interop result record for that commit, or a written reason the external
  workflow is unavailable.

## Candidate selection record

Checked 2026-12-11: `v1.0.0` is absent from both local and remote tag
references. Adopted remote `main` was at
`ad62048052a93ff737a6c41e8265b64b5774863a`, which contains the adopted
constitution amendment. Existing work was preserved in commit
`ef1e36c223a50f7fc7e4832d6fd5c85cb3c28b42` on local `main`; the candidate
contains the authorized application and relx `1.0.0` metadata and is clean.
The detached candidate worktree and a private `REBAR_BASE_DIR` were prepared
for measurement. OTP 29.1.2 was built and installed in session-local storage;
the rebar3 3.28.0 binary was downloaded and matched against the SHA-256 in
`config/tooling.lock`. `scripts/check_otp.escript` and `rebar3 version` both
confirmed the pinned versions.

## Implementation attempt status

On 2026-12-11, the pinned-toolchain generator attempts did not produce a
baseline. A first run exposed an inventory source/beam ordering defect, which
was corrected. A direct EUnit run with `REBAR_BASE_DIR` outside the candidate
compiled 251 tests but failed 10 tests and cancelled 6 because runtime
application-root discovery cannot resolve the external build path. The
generator was changed to use a fresh candidate-local `_build` tree and to run
the normal EUnit/CT commands without an extra `rebar3 as test compile`; these
changes still require a complete pinned-toolchain rerun. No Common Test,
coverage, or interop outcome is asserted as passing.

A preliminary scan classified `src/routing/` as Diameter and did not
reconcile its result with the ADR.
Under the ADR ownership (`src/diameter/` alone is Diameter; the root `opendsc`
facade and `src/routing/` are platform),
and counting compile-time remote type references plus runtime module calls
while excluding comments and documentation-only mentions, the complete
inventory is 19 platform-to-Diameter pairs. The earlier 17-pair audit omitted
two executable supervisor dependencies: `opendsc_sup` to
`opendsc_pseudonym_keys` and `opendsc_runtime_sup` to `opendsc_service`.
ADR 0023 records all 19 pairs.

At the time of this initial failed run, no final baseline JSON or release
verification had been produced. ADR 0023 and the later local-tag state are
recorded below; no remote tag was pushed.

Checked 2026-12-11: the fixture generator and finalization fixture suite
passed. The implementation also passed `rebar3 fmt --check`. ADR 0023 was
added and registered in the ExDoc and documentation inventory. Its corrected
coupling inventory records 19 platform-to-Diameter pairs. Interoperability remains
unavailable until authoritative workflow-run metadata can be verified.

## Earlier collection blocker

Checked 2026-12-11: the pinned OTP 29.1.2/rebar3 3.28.0 collection exited
incomplete. Compile and `rebar3 cover` passed, while EUnit and Common Test
failed. Post-run candidate verification also found a generated lock file,
generated dictionaries and `_build/` under the isolated candidate. The
generator at that point treated nonzero test commands as incomplete and
rejected the run as `candidate_inputs_changed`; it wrote no provisional or
final baseline report. No interop result was verified.
The local `v1.0.0` tag still matches candidate commit
`ef1e36c223a50f7fc7e4832d6fd5c85cb3c28b42`, but the parity freeze remains
blocked until complete test evidence is obtained and the candidate is clean.

## Fresh pinned collection attempt

On 2026-12-11, a fresh detached worktree at
`ef1e36c223a50f7fc7e4832d6fd5c85cb3c28b42` was measured with OTP 29.1.2 and
rebar3 3.28.0, using its new candidate-local `_build/`. Compile exited 0;
EUnit exited 1; Common Test exited 1; and `rebar3 cover` exited 0. The
generator completed post-run input verification and wrote a session-scoped
incomplete diagnostic with cause `eunit_command_failed`; it did not write a
provisional or final baseline JSON.

The CT log reported 248 passing, 88 failing, and 332 skipped cases across the
configured directories. The 80 `test.config` failures and one `test.routing`
failure could not start the required systemd user service because
`DBUS_SESSION_BUS_ADDRESS` and `XDG_RUNTIME_DIR` were unavailable. Two
`test.observability` cases failed because `tshark` is not installed. Two
`test.fuzz` cases failed on PropEr counterexamples, and three
`test.governance` cases failed documentation/configuration contracts.
Interop is unavailable: the GitHub Actions API reports no `workflow_dispatch`
runs for `main`, so no tested-commit result can be verified.

The first attempt's post-run input verification succeeded, and the report
omitted by the earlier generator policy is being collected again with the
failed command outcomes retained. A completed nonzero test command is not
reclassified as a pass; incomplete identity, inventory, or coverage evidence
still blocks report publication.

The subsequent clean candidate run preserved the user D-Bus environment.
Compile exited 0, EUnit exited 1, Common Test exited 127, and `rebar3 cover`
exited 0. The Common Test log recorded failures before terminating during
`opendsc_f15_management_SUITE` after its `f10_fatal` marker; running that suite
alone reproduced exit 127. The runner emitted logger-handler errors and then
failed while rebar3 attempted crash-dump handling (`file_server_2` was absent).
No `ct.coverdata` was produced; only the EUnit export was present, so combined
per-module line coverage is unavailable and no provisional baseline can be
written. The generator's diagnostic destination already existed from an
earlier attempt, so it correctly refused to overwrite it and reported that
the diagnostic write failed. The complete command outcomes and observed
coverage-export blocker are preserved in a separate session-scoped diagnostic.
The host still lacks `tshark`, and the partial CT logs also record fuzz and
documentation-contract failures; the run has no complete CT totals.

## Focused guard-blocker recheck (2026-12-12)

The fatal Common Test shutdown was caused by `management_peer_views/1` pausing
`opendsc_registry` while a synchronous route update needed that same registry
to begin DOIC publication. The test gate's 5-second timeout matched the warm
guard deadline, so the guard correctly stopped the node before the testcase
could release the registry. The test now pauses `opendsc_service` while
`peer_connections` is in flight instead; the route publication can complete
and the peer query then verifies `configuration_changed`. The focused
`opendsc_f15_management_SUITE` passed both cases with OTP 29.1.2 and rebar3
3.28.1. This is a test-only adjustment; `src/` behavior is unchanged.

A full `rebar3 ct --cover` in that modified development worktree completed
with 652 passed, 13 failed and 3 skipped of 668 cases, and produced
`_build/test/cover/ct.coverdata`. It no longer terminated the CT host VM.
`rebar3 cover` exited 0 and reported 52% from that CT export alone; no EUnit
export was present, so this is not combined baseline coverage.
This is not candidate evidence: the measured worktree included the test-only
change and used rebar3 3.28.1 rather than the pinned 3.28.0. The tagged
candidate still points to `ef1e36c223a50f7fc7e4832d6fd5c85cb3c28b42`, whose
test source does not contain this correction; no baseline JSON was written
and the tag was not moved.

## Corrected provisional candidate (2026-12-12)

The test-only correction was committed as
`4e2403834fd18ff47af87c6c81a4cb1a7b3dc586` on `main`. The local `v1.0.0`
tag remains on `ef1e36c223a50f7fc7e4832d6fd5c85cb3c28b42`; it was not moved.
A clean detached worktree at the correction commit is the new provisional
measurement candidate. OTP 29.1.2 and rebar3 3.28.0 are available, and the
rebar3 binary matches the SHA-256 recorded in `config/tooling.lock`. This
candidate does not match `v1.0.0`, so its output remains provisional and
cannot be finalized as `docs/baseline/v1.0.0.json`.

## Fast-tier validation status

On 2026-12-12, the complete fast tier passed with Erlang/OTP 29.1.2,
rebar3 3.28.0, and Elixir 1.20.5 in the same fresh repository-local
`REBAR_BASE_DIR`:

| Check | Result |
|---|---|
| `rebar3 fmt --check` | Passed |
| `rebar3 compile` | Passed |
| `rebar3 xref` | Passed |
| Product EUnit directories | 1,659 passed, 0 failed |
| CT `test/peer` | 82 passed, 1 platform skip |
| CT `test/diameter` | 253 passed |
| CT platform directories | 298 passed, 2 environment skips |
| Management format and compile | Passed |
| Management tests | 600 passed (573 tests and 27 properties) |

`tshark` was absent on the host. To exercise the same workflow prerequisite
without installing system packages, its locked Ubuntu packages were extracted
under the ignored validation build directory and TShark 4.6.4 was used for the
Diameter and platform CT groups. CI installs this prerequisite through the
workflow. The hash-locked OpenAPI validator was available in session-local
storage. `mix deps.get --check-locked` resolved the existing lock and printed
security advisories for the locked `hpax` and `yaml_elixir` versions.

These are passing Build fast-tier results for the current `main` revision;
they do not replace the complete baseline collection recorded above. That
collection still records nonzero EUnit/CT outcomes across all configured
directories. The canonical baseline is now finalized against the matching
local `v1.0.0` tag; the failed full-collection outcomes and unavailable
interop remain explicit. No remote tag was pushed.

## Pinned EUnit blocker

Checked 2026-12-11 with OTP 29.1.2, rebar3 3.28.0 and Elixir 1.20.5:
the full candidate EUnit run executed 1866 tests and reported 23 failures.
The failures included missing native release/tool inventory artifacts,
missing locked audit tooling, update-plan timeout behavior, and the
README/release-claim contract. This run does not establish a passing
platform parity baseline. No complete or successful baseline report was
published.

## Completed pinned candidate collection (2026-12-12)

A fresh detached checkout of candidate
`4e2403834fd18ff47af87c6c81a4cb1a7b3dc586` was collected with OTP 29.1.2
and rebar3 3.28.0. The generator completed and wrote a session-scoped
provisional report; its byte-identical copy is preserved at
`docs/baseline/candidate-4e240383.provisional.json`, outside the candidate
checkout. Compile exited 0, EUnit exited 1, Common Test exited 1, and
`rebar3 cover` exited 0. The failed EUnit/CT outcomes are preserved as
failures, not passes.

The report includes all nine configured Common Test directories, 45 suites
and 668 declared case references:

| Directory | Suites | Declared cases |
|---|---:|---:|
| `test/config` | 1 | 80 |
| `test/diameter` | 24 | 253 |
| `test/fuzz` | 6 | 23 |
| `test/governance` | 1 | 9 |
| `test/lifecycle` | 5 | 27 |
| `test/peer` | 2 | 83 |
| `test/observability` | 1 | 14 |
| `test/routing` | 1 | 91 |
| `test/transport` | 4 | 88 |
| **Total** | **45** | **668** |

Common Test completed 652 cases, failed 13 and skipped 3. Failures were in
`test/diameter` (1), `test/fuzz` (6), `test/governance` (3),
`test/observability` (2) and `test/peer` (1); all configured suites produced
the CT coverage export. Combined per-module coverage is present for 106
modules: 15,638 of 19,616 executable lines (79.72%). The report marks interop
`unavailable` because no verified workflow result was available.

At collection time, this evidence remained provisional. The local
`v1.0.0` tag then pointed to
`ef1e36c223a50f7fc7e4832d6fd5c85cb3c28b42`, not the measured candidate SHA;
no final `docs/baseline/v1.0.0.json` had been written. The initial decision
recorded 2026-12-12 was to keep the tag immutable. That decision was later
superseded by explicit authorization to retarget the local tag, as recorded
below.

## Finalized baseline (2026-12-12)

After the tag mismatch and consequences were explained, the user explicitly
authorized moving the local `v1.0.0` tag from
`ef1e36c223a50f7fc7e4832d6fd5c85cb3c28b42` to candidate
`4e2403834fd18ff47af87c6c81a4cb1a7b3dc586`. This authorization was local
only; no remote tag was pushed.

The generator finalized the validated provisional report and wrote
`docs/baseline/v1.0.0.json`. The final report matches both the candidate and
local tag, records 45 suites and 668 declared cases across nine directories,
and includes line coverage for 106 modules (15,638/19,616 executable lines,
79.72%). It preserves EUnit and Common Test outcomes as failed (exit status 1
each), coverage as passed (exit status 0), and interop as unavailable with a
reason. `release_verification` remains `not_established`; local parity
finalization is not release acceptance. The candidate-specific provisional
report is preserved unchanged.

## Run the baseline generator

For a completed workflow, the operator obtains and checks authoritative GitHub
Actions API metadata: repository `bertuola/OpenDSC`, workflow path
`.github/workflows/interop.yml`, event `workflow_dispatch`, branch `main`,
completed run status, conclusion, run URL and measured commit SHA. Record the
verification source and time in the interop evidence. The offline generator
validates consistency, not authenticity. If the run or its verification is
unavailable, supply `status: "unavailable"` and a nonempty `reason`; when no
run exists, use null for its reference and tested revision.

Run the generator from the feature worktree, pointing it at the
unmodified candidate checkout and session-scoped outputs. Set the following
variables to absolute paths and the full candidate SHA before running:
`GENERATOR`, `CANDIDATE_ROOT`, `CANDIDATE_SHA`, `REBAR_BASE_DIR`,
`PROVISIONAL_REPORT`, `DIAGNOSTIC`, and `INTEROP_EVIDENCE`. Use a fresh,
candidate-local `$CANDIDATE_ROOT/_build` for `REBAR_BASE_DIR`; the isolated
checkout must have no existing build tree. Reports, diagnostics and
interoperability evidence remain outside the candidate.

<!-- example: manual; reason: requires an isolated candidate checkout, private local evidence paths, and the pinned toolchain -->
```sh
escript "$GENERATOR" --repo-root "$CANDIDATE_ROOT" \
  --revision "$CANDIDATE_SHA" --rebar-base-dir "$REBAR_BASE_DIR" --provisional \
  --output "$PROVISIONAL_REPORT" --diagnostic "$DIAGNOSTIC" \
  --interop-evidence "$INTEROP_EVIDENCE"
```

The generator checks the pinned OTP, compiles the application (required by
the test HSS compile hook), then runs EUnit and Common Test with coverage in
the same fresh `REBAR_BASE_DIR`, followed by `rebar3 cover`. Inventory and CT
execution run with `OPENDSC_RUN_NETNS` unset and record other non-secret
discovery-affecting settings. It verifies checkout HEAD and relevant
measurement inputs before and after collection, rejecting unexpected or
changed inputs; generated inputs are allowed only if generated and verified
from the candidate during that run. It writes provisional evidence to the explicit
path, not `docs/baseline/v1.0.0.json`. The report contains declared CT suite
and case counts grouped by configured test directory, EUnit/CT/coverage
command outcomes, combined per-module line counts and percentages,
toolchain/revision identity, and interop evidence.

Count each case reference reachable from a suite's `all/0`, including repeated
case and group references; exclude unreachable groups and do not multiply the
inventory for runtime repetition.

If a test or coverage command completes nonzero while fresh inventory and
coverage data remain valid, the provisional report records its failed outcome
and exit status; collection does not turn a failed test run into a pass. If a
required command cannot run, identity verification fails, or inventory or
coverage cannot be validated, the generator exits nonzero and writes a
separate incomplete-run diagnostic with outcomes and exit statuses, using
`not_run` and a null exit status for commands not executed. If that path is
unwritable, it reports the write error and available outcomes on standard
error. It never replaces a valid baseline with incomplete evidence.

After local `v1.0.0` is validly created at the same candidate SHA, finalize
complete provisional parity evidence into the feature worktree. Confirm the
local tag is visible from `CANDIDATE_ROOT`; linked worktrees share local tags,
but a separate clone does not. No remote tag or successful release workflow
is required for parity finalization. `FINAL_REPORT` is the absolute path to
`docs/baseline/v1.0.0.json` in the feature worktree, outside the candidate.

<!-- example: manual; reason: requires an adopted amendment, a matching local tag, and previously generated evidence -->
```sh
escript "$GENERATOR" --repo-root "$CANDIDATE_ROOT" \
  --revision "$CANDIDATE_SHA" --finalize "$PROVISIONAL_REPORT" \
  --output "$FINAL_REPORT" --diagnostic "$DIAGNOSTIC"
```

Finalization validates the local tag target, provisional report completeness
and revision before atomic publication; it does not rerun or relabel failed
tests. The final report records `baseline.release_verification` as
`not_established`; it does not attest release readiness.

## Verify the result

1. Validate the JSON syntax and check every configured CT directory is
   represented, including zero-suite directories.
2. Confirm per-module coverage includes every handwritten application module
   except the existing documented generated-dictionary exclusions.
3. Before finalization, confirm the measured SHA equals the candidate. After
   local tagging, confirm it also equals the
   `v1.0.0` tag target and any verified interop SHA.
4. Confirm failure and unavailable states carry explicit diagnostics and are
   not presented as success.
5. Inspect source changes and confirm the only change under `src/` is the
   authorized application version metadata:

   <!-- example: manual; reason: verifies contributor-controlled Git changes -->
   ```sh
   git diff -- src/
   ```

6. Validate the ADR documentation entry and run the relevant Build checks:

   <!-- example: manual; reason: runs contributor-operated validation commands -->
   ```sh
   rebar3 fmt --check
   rebar3 compile
   rebar3 xref
   rebar3 eunit
   rebar3 ct
   rebar3 ex_doc --ex_doc scripts/ex_doc_strict.escript
   ```

The exact full fast-tier commands and shared-build coverage requirements are
in [Testing and verification](../../docs/development/testing.md). Keep EUnit
and Common Test in the same `REBAR_BASE_DIR`; do not combine stale or
cross-version coverage exports.

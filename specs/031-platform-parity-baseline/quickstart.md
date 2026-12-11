# Quickstart: Platform Parity Baseline

This guide validates the generator and its evidence. It does not create,
move, or overwrite Git tags.

## Prerequisites

- Linux with the pinned Erlang/OTP 29.1.2 and rebar3 3.28.0.
- Repository test prerequisites, including `tshark` for the capture suite.
- Select a clean `main` candidate revision and create an isolated checkout of
  that exact commit. Do not copy the later generator into the checkout.
- **Tag status**: Constitution 9.0.0 was adopted in PR #14. A matching local
  tag is an unverified candidate, not an accepted release. Never move an
  existing tag.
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
references. Remote `main` is at
`ad62048052a93ff737a6c41e8265b64b5774863a`, which contains the adopted
constitution amendment. The local worktree has uncommitted changes, so no
measurement candidate is selected yet. Preserve these changes before
selecting and verifying a clean candidate containing the authorized
application and relx `1.0.0` metadata.

## Run the baseline generator

For a completed workflow, the operator obtains and checks authoritative GitHub
Actions API metadata: repository `bertuola/OpenDSC`, workflow path
`.github/workflows/interop.yml`, event `workflow_dispatch`, branch `main`,
completed run status, conclusion, run URL and measured commit SHA. Record the
verification source and time in the interop evidence. The offline generator
validates consistency, not authenticity. If the run or its verification is
unavailable, supply `status: "unavailable"` and a nonempty `reason`; when no
run exists, use null for its reference and tested revision.

Run the later generator from the feature worktree, pointing it at the
unmodified candidate checkout and session-scoped outputs. Set the following
variables to absolute paths and the full candidate SHA before running:
`GENERATOR`, `CANDIDATE_ROOT`, `CANDIDATE_SHA`, `PROVISIONAL_REPORT`,
`DIAGNOSTIC`, and `INTEROP_EVIDENCE`.

<!-- example: manual; reason: requires an isolated candidate checkout, private local evidence paths, and the pinned toolchain -->
```sh
escript "$GENERATOR" --repo-root "$CANDIDATE_ROOT" \
  --revision "$CANDIDATE_SHA" --provisional \
  --output "$PROVISIONAL_REPORT" --diagnostic "$DIAGNOSTIC" \
  --interop-evidence "$INTEROP_EVIDENCE"
```

The generator runs EUnit and Common Test with coverage in the same
fresh `REBAR_BASE_DIR`, then runs `rebar3 cover`. Inventory and CT execution
run with `OPENDSC_RUN_NETNS` unset and record other non-secret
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

On failure, the generator exits nonzero and writes a separate incomplete-run
diagnostic with outcomes and exit statuses, using `not_run` and a null exit
status for commands not executed. If that path is unwritable, it reports the
write error and available outcomes on standard error. It never replaces a
valid baseline with incomplete evidence.

After local `v1.0.0` is validly created at the same candidate SHA, finalize
complete provisional parity
evidence into the feature worktree. Confirm the local tag is visible from
`CANDIDATE_ROOT`; a separate clone does not automatically share tags. No
remote tag or successful release workflow is required for parity finalization.
`FINAL_REPORT` is the absolute path to `docs/baseline/v1.0.0.json` there.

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

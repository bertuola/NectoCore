# Testing and verification

Use the repository-pinned OTP 29.1.2 and rebar3 3.28.0. Run the required local
checks from the repository root in this order:

<!-- example: manual; reason: full acceptance sequence is contributor-operated and currently has fail-closed gates -->
```sh
scripts/check_otp.escript
rebar3 fmt --check
rebar3 compile
rebar3 xref
rebar3 dialyzer
escript scripts/check_coverage.escript begin
rebar3 eunit --cover
rebar3 ct --cover
escript scripts/check_coverage.escript check
rebar3 cover --min_coverage=80
escript scripts/dependencies.escript check
escript scripts/dependencies.escript audit
escript scripts/gen_catalogues.escript --check
escript scripts/check_readme.escript --check
rebar3 ex_doc --ex_doc scripts/ex_doc_strict.escript
```

For coverage evidence, run EUnit and Common Test in the same newly resolved
`REBAR_BASE_DIR`. Start the coverage marker before either suite; the checker
rejects missing or pre-existing EUnit/Common Test exports and missing
handwritten-module instrumentation before the rebar threshold is applied.
Do not delete a broad `_build` tree or combine results from different OTP
versions. Combined handwritten-core coverage must be at least 80%; the exact
80% boundary passes. Only generated dictionary modules may be excluded, with
each exclusion justified.

The pinned OTP 29.1.2 run is required. Latest-stable OTP 29 compatibility is a
separate advisory result: record it independently, and never let it replace,
cancel, or turn a failure in the pinned required run into success. F1's
explicit T051 interactive shell-validation waiver remains a waiver; it is not
a passing test result. Preserve the F1 protocol and privacy assertions.

For peer-lifecycle changes, keep OTP Diameter state-machine ownership and
exercise admission with the actual TCP source endpoint as well as exchanged
identities. Request tests must distinguish valid-request 3002 rejection from
mandatory protocol-error results, and assert that rejected requests are never
forwarded. Shutdown tests should retain the concurrent cause-2/DPA deadline,
terminal-event join, and bounded failure contracts; use synthetic loopback
peers and verify unrelated live peers remain usable.

The registry's ETS table is private implementation state. Tests should exercise
its serialized module boundary rather than reading the table directly or
treating internal exports as a supported operator API.

These are required verification commands, not a claim that the current
worktree has passed them all. Record the exact revision, runtime, commands,
exit status, coverage counts, and any external-service result in the [F2
evidence log](https://github.com/bertuola/OpenDSC/blob/main/specs/002-governance-ci/quickstart.md).

Dependency inventories must include runtime, build, documentation, and test
groups; unsupported identities, incomplete inventories, scanner failures, and
unavailable advisory services are errors, not clean results.

## Documentation site and Pages publication

Build and inspect the complete ExDoc site locally after the required
documentation checks:

<!-- example: manual; reason: site artifact and hosted Pages validation require contributor inspection -->
```bash
escript scripts/gen_catalogues.escript --check
escript scripts/check_readme.escript --check
rebar3 ex_doc --ex_doc scripts/ex_doc_strict.escript
```

Confirm `doc/index.html` exists and inspect its API reference and guide
navigation. The ExDoc output is generated under `doc/`; it is not itself proof
of a hosted deployment. For publication, the main-branch quality job adds
`doc/build-metadata.txt` only after the fresh EUnit/Common Test coverage
checker succeeds. That file contains the exact workflow commit SHA and the
checker’s complete coverage summary, and is validated before artifact upload
and again before deployment. Do not copy stale coverage or substitute a local
working-tree revision to create accepted-main evidence.

The Pages artifact and deploy jobs run only for a push to `main`, and only
after both required jobs (`F2 / quality-pinned` and `F2 / dependencies`)
succeed; the compatibility job remains advisory. PR validation never receives
Pages write or OIDC permissions. The deployment is serialized, has a
10-minute timeout, checks the artifact metadata and current `main` SHA
immediately before deploying, and is bound to the `github-pages` environment.
Artifact, metadata, stale-revision, and deployment errors fail visibly.

Before the first hosted deployment, a repository administrator must enable
GitHub Pages with “GitHub Actions” as the build/deployment source and create or
inspect the `github-pages` environment. Restrict its deployment branches to
`main` and apply the repository’s required environment protections. These are
hosted settings; a successful local site build does not configure or verify
them. After deployment, inspect the run and live site, compare the embedded
revision and coverage summary, and verify that an older revision is rejected.
Record hosted URLs and observations in the F2 evidence log; do not claim
publication from a successful local build or artifact upload alone.

The shared `scripts/verify_pages_metadata.sh` check validates the exact
two-line metadata format and full expected revision at site creation,
artifact packaging, and immediately before deployment. The creation step also
compares the value against the fresh coverage summary from the required
checker. The packaging job checks out the same workflow revision before
running the validator, so it uses the checked-in script corresponding to the
site artifact. The deployment job re-reads `main` immediately before deploy,
rejects a stale workflow SHA, and keeps Pages write/OIDC permissions scoped to
that serialized main-only job. Use the script's local fixture controls for format/revision
regressions; synthetic metadata is not evidence of an accepted build or live
publication.

F2 is not yet accepted. T007 remains open for complete shipped/tool/source
inventory evidence, and T010 remains fail-closed while authoritative fixes for
the observed Ubuntu glibc advisories are unavailable. The full CI workflow,
coverage freshness contracts, hosted settings, and release gates are also
pending. Consult the [F2 evidence log](https://github.com/bertuola/OpenDSC/blob/main/specs/002-governance-ci/quickstart.md)
before interpreting a focused local test as full acceptance.

## Bounded F1 input fuzzing

The required Common Test stage runs `opendsc_fuzz_SUITE` alongside the existing
F1 peer and compatibility suites. It checks deterministic rejection-policy
rows and bounded PropEr properties: 1,000 peer-file trials, then 100 admission
trials for each of IPv4 and IPv6. Generators cap peer counts, nesting depth,
identity sizes, and shared-address decoys; they use synthetic identities and
loopback sockets only. Missing IPv4 or IPv6 support is a failure, not a skipped
family.

Peer-file assertions compare the exact decode/read result and structured
diagnostic fields for whole-file startup failures versus per-entry rejection.
Synthetic private markers must not appear in formatted JSON logs. Admission
assertions cover the configured host, realm, source-address, and direction
match, rejection/duplicate outcomes, and continued DWR responsiveness of an
unrelated established peer. The suite bounds socket and CT execution, stops
the application, restores logger/application state, and removes its uniquely
named temporary peer file even after a testcase failure.

When a generated property fails, retain the minimized safe parameter tuple and
the printed replay helper. The exact `proper:check/3` entrypoints and bounded
fixture policy are documented in `test/fixtures/fuzz/README.md`; replay only
with the application stopped and the writable isolated fixture directory
specified there. Do not copy production peer data or sensitive identities into
a counterexample. See the [F1 threat model](../security/threat-model.md) for
the current trust boundaries and residual risks.

Passing generated trials alone does not close N11. Before claiming that gate,
inject one regression at a time into peer-file validation and admission in
separate isolated worktrees, demonstrate detection and minimized replay for
each, restore the production code, and record the clean trial counts, runtime,
coverage, and threat-model evidence in the F2 quickstart. The F1 T051 shell
validation remains explicitly waived.

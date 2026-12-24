# Testing and verification

Test modules are grouped under `test/` by responsibility. Alarm tests live in
`alarms/core/`, `alarms/disk/` and `alarms/history/`; Diameter, peer, routing,
logging and governance tests are in their matching directories. Reusable test
modules are in `support/`, while persistent test data and scripts remain under
`fixtures/`. The test profile lists these non-overlapping source roots
explicitly; adding a parent and its nested directories together makes Rebar
compile nested test modules more than once. Module names remain stable, so
EUnit `--module` selectors are module based; Common Test selectors use the
suite path within `test/`.

Deployment and release acceptance require Linux evidence only, under the
[supported platform policy](../installation.md#supported-platform-policy).
Earlier Windows/secondary-platform acceptance requirements are superseded,
not marked passed. Retain dated Windows results and existing compatibility
tests/diagnostics as historical or defensive evidence only; they are not
target-platform acceptance and cannot replace Linux evidence. All other
feature and release gates remain unchanged.

## Test tiers

Constitution Part B decides which checks block a merge in the active phase (Build).

| Tier | Runs | Blocks | Contents |
|---|---|---|---|
| Fast | every push and pull request (`.github/workflows/fast.yml`) | yes | fmt, compile with warnings as errors, xref, product EUnit and Common Test suites, management format, compile and tests |
| Nightly | schedule and on demand (`.github/workflows/ci.yml`) | no, report only | the full ordered sequence below: Dialyzer, coverage, fuzz suites, dependency checks and audits, catalogues, README check, documentation build |
| Release | tags (`.github/workflows/release.yml`) | yes, for publication in Build | release verification, inventories, SBOM |

Local equivalent of the fast tier:

<!-- example: manual; reason: contributor-operated local check -->
```sh
rebar3 fmt --check && rebar3 compile && rebar3 xref
rebar3 eunit --dir=test/alarms/core,test/alarms/disk,test/alarms/history,test/config,test/diameter,test/lifecycle,test/logging,test/observability,test/peer,test/routing,test/support,test/transport
rebar3 ct --dir=test/config,test/diameter,test/lifecycle,test/peer,test/observability,test/routing,test/transport
(cd apps/nf/opendsc_management && mix format --check-formatted && mix compile --warnings-as-errors && mix test)
```

Use the repository-pinned OTP 29.1.2 and rebar3 3.28.0. Install `tshark` and
make it available on `PATH` before running Common Test: the F17 capture suite
requires it to verify native TCP and SCTP Diameter decoding, and fails rather
than skips the test when it is missing. Run the required local checks from the
repository root in this order:

<!-- example: manual; reason: full acceptance sequence is contributor-operated and currently has fail-closed gates -->
```sh
escript scripts/check_otp.escript
rebar3 fmt --check
rebar3 compile
rebar3 xref
rebar3 dialyzer --base-plt-location "${REBAR_BASE_DIR:-_build}/isolated-plt"
escript scripts/check_coverage.escript begin
rebar3 eunit --cover --dir test/alarms/core,test/alarms/disk,test/alarms/history,test/config,test/diameter,test/governance,test/lifecycle,test/logging,test/peer,test/routing,test/support,test/transport
rebar3 ct --cover
escript scripts/check_coverage.escript check
rebar3 cover --min_coverage=80
rebar3 release
release_dir="${REBAR_BASE_DIR:-_build}/default/rel/opendsc"
escript scripts/dependencies.escript check --profile default \
  --release-dir "$release_dir"
escript scripts/dependencies.escript check --profile test \
  --release-dir "$release_dir"
escript scripts/dependencies.escript audit --profile default \
  --release-dir "$release_dir" \
  --output _build/dependency-audit-default.json
escript scripts/dependencies.escript audit --profile test \
  --release-dir "$release_dir" \
  --output _build/dependency-audit-test.json
escript scripts/gen_catalogues.escript --check
escript scripts/check_readme.escript --check
rebar3 ex_doc --ex_doc scripts/ex_doc_strict.escript
```

The complete dependency checks and audits require the Linux release and verify
its installed OTP version and release-file inventory against the pinned lock.
The pinned OTP source archive is optional and, when supplied with
`--otp-source`, adds source-file attribution checks; its absence does not make
the inventory incomplete. The separate `release` command emits only a partial
release diagnostic and is not a substitute for these checks.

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
identities. Request tests must distinguish F1 base-path 3002 rejection from F3
relay decisions and mandatory protocol errors, and assert that rejected
requests never reach a forbidden target. Shutdown tests retain the concurrent cause-2/DPA deadline,
terminal-event join, and bounded failure contracts; use synthetic loopback
peers and verify unrelated live peers remain usable.

The registry's ETS table is private implementation state. Tests should exercise
its serialized module boundary rather than reading the table directly or
treating internal exports as a supported operator API.

## F15 isolated audit fixture

The `isolated_systemd_acceptance` case in `opendsc_audit_SUITE` is skipped by
default. To run the component-level proof, use Linux with rootless Podman,
the pinned OTP/rebar toolchain, and the explicit image digest and package
versions described in [ADR-0016](../adr/0016-f15-management.md):

<!-- example: manual; reason: runs a disposable rootless systemd container and requires image/package access -->
```sh
OPENDSC_AUDIT_HOST_ACCEPTANCE=true OPENDSC_REPO_ROOT="$PWD" \
  rebar3 ct --suite=test/lifecycle/opendsc_audit_SUITE
```

The test calls `scripts/check_audit_namespace.sh`, which removes only its
uniquely named container and private temporary directory. It does not install
units or change permissions on the host. This proves native audit transport,
retention, failure and owner-recovery components in an isolated systemd
fixture; it is not acceptance of the packaged management node. The
packaged-node HTTPS/CLI audit path and full-node restart recovery remain a
separate F15 gate.

These are required verification commands, not a claim that the current
worktree has passed them all. Record the exact revision, runtime, commands,
exit status, coverage counts, and any external-service result in the [F2
evidence log](https://github.com/bertuola/OpenDSC/blob/main/specs/002-governance-ci/quickstart.md).

Dependency inventories must include runtime, build, documentation, and test
groups; unsupported identities, incomplete inventories, scanner failures, and
unavailable advisory services are errors, not clean results.

## Dependency candidate validation

Candidate updates use the existing `rebar.lock`, `config/tooling.lock`,
`.tool-versions`, native/build/release manifests and both Rebar profiles.
Run the focused candidate contracts with:

<!-- example: manual; reason: focused candidate validation is contributor-operated -->
```sh
rebar3 eunit --module=opendsc_update_tests
```

The suite exercises exact candidate revision, OTP/Ubuntu/new-release
observation, unsupported and mismatched inputs, partial-output preservation,
candidate audit/BOM reconciliation and no direct-main/auto-merge behavior.
Passing it proves test and command contracts only; it does not prove a real
candidate, hosted proposal or publication.

Before a candidate can be proposed, verify the exact candidate revision is
clean, assemble a release in the run-specific `REBAR_BASE_DIR`, generate
default/test inventories and BOMs, run both audits, and retain the reports and
BOM evidence. A vulnerable, errored or inconsistent audit prevents push and
proposal publication. Pending findings with no official patch remain documented
and visible; they do not become clean merely to permit publication.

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

F2 is not yet accepted. T007's complete inventory proof is recorded in the
[F2 evidence log](https://github.com/bertuola/OpenDSC/blob/main/specs/002-governance-ci/quickstart.md);
T010 remains fail-closed because the latest complete all-group audit reports
unresolved active advisories. The full CI workflow, coverage freshness
contracts, hosted settings, and release gates are also pending. Consult the F2
evidence log before interpreting a focused local test as full acceptance.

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

## F3 realm-relay verification

F3 local acceptance is verified. Run resource-heavy suites serially, never alongside
another suite in the shared checkout. The focused sequence below does not
replace F3's compile/xref/Dialyzer, passing full EUnit/full CT, fresh serial
combined core coverage >=80%, dependency reconciliation or documentation
requirements. Under the user's 2026-11-06 scoped decoupling, unfinished complete
F2 inventory/provenance/audit work is an external inherited limitation, not a
F3 feature-acceptance prerequisite. All F2 fail-closed tooling and CI security
checks remain unchanged; release, Linux runtime and hosted acceptance remain
separate. F3's native-lock fixture now independently verifies pin drift and
archive corruption; neither protection was waived by this boundary.

<!-- example: manual; reason: focused routing verification runs network fixtures and is serialized by the contributor -->
```sh
rebar3 eunit --module=opendsc_config_tests,opendsc_routing_tests,opendsc_events_tests,opendsc_catalogue_tests
rebar3 ct --suite=test/routing/opendsc_routing_SUITE
rebar3 ct --suite=test/governance/opendsc_docs_SUITE
escript scripts/gen_catalogues.escript --check
escript scripts/check_readme.escript --check
```

The test profile generates only the reviewed minimal S6a/S6d dictionary from
`test/fixtures/s6a/opendsc_s6a.dia`; production retains `diameter_gen_relay`
and never decodes subscriber payload. TS 29.272 V19.6.0 source/provenance
and implemented messages belong to the fixture's reviewed matrix, not an
assumption that every draft dictionary under `dia` is correct.

Required evidence includes S6a/S6d ULR/AIR and opaque other application/command
forwarding, unknown/grouped AVPs and ordered Proxy-Info, End-to-End/flags, new
outgoing and restored incoming hop ids, colliding hops, concurrent/duplicate
transactions and target error answers. Negative cases cover P-cleared/local
destination, own-loop precedence, missing route, source/visited targets,
admission/watchdog/application eligibility, disconnect and 5000ms answer timeout,
plus 5005/5009/5004 minimum-envelope errors and ordered Proxy-Info on late errors.
No forbidden peer may receive traffic and no alternate target may be tried.

Configuration checks cover one-read decoding, missing versus malformed files,
optional `routes=[]`, required realm/peer_id, first-valid canonical duplicate
and exact retained-peer reference policy, wrappers and restart behavior.
Keep at least 1,000 bounded generated configuration/envelope/routing trials as
required by the approved plan; deterministic cases alone are not this evidence.

Privacy checks use synthetic private markers in Session-Id, subscriber,
authentication, profile, location and unknown AVPs. Neither raw values nor
packet bytes may reach logs/telemetry. Verify lowercase SHA-256 correlation,
exact-once local rejection, debug send intent (not success), and telemetry's
exact bounded three-key metadata. Tests enabling debug must restore logger,
application and transport state, remove fixtures and leave unrelated peers usable.

Keep the exact command, runtime, exits and remaining gaps in the
[F3 evidence log](https://github.com/bertuola/OpenDSC/blob/main/specs/003-s6a-relay-routing/quickstart.md).
Windows loopback results are not Linux acceptance. F1 has 57 completed tasks
and one waived T051, not formal closure. F2 remains 58/76 with integration and
release blocked; isolated approved F3 work does not close those gates.

## F15 management verification

The separately built management project uses the pinned Elixir/Mix 1.20.5.
From `apps/nf/opendsc_management/`, run `mix format --check-formatted`,
`mix compile --warnings-as-errors`, `mix test --cover --warnings-as-errors`,
`mix dialyzer --force-check`, `mix docs --warnings-as-errors`,
`mix deps.audit`, and `mix hex.audit`. The Mix test profile enforces its own
80% coverage floor. The release-artifact tests verify the HTTPS CLI, locked
runtime-app staging, the independent F11 backup CLI, and nondefault
`REBAR_BASE_DIR` outputs; they do not prove a successful deployed release or
host-level audit acceptance. CI runs these management gates separately from
the ordered native acceptance sequence above.

## CycloneDX version freshness

`config/tooling.lock` pins the CycloneDX CLI at 0.33.1 and the specification
release at 1.7.2, whose BOM `specVersion` is 1.7. The weekly dependency-update
workflow checks the official latest stable CLI and specification releases
against these exact pins. It fails visibly on drift; it does not resolve a
floating validator during builds. A version update must review the source-build
recipe and asset digests together with the generated BOM schema, validator
input version, release verifier and fixtures.

## Host-independent local development

The `.devcontainer/` configuration provides a pinned Linux development image
for Docker or Podman-based Dev Containers. Its base image and Elixir asset are
fixed in `devcontainer.lock.json`; rebar3 follows `config/tooling.lock`.
Downloaded binaries are checksum-verified during image construction. On first
creation, the container checks the repository's OTP, rebar3 and Elixir pins,
then runs the existing pinned validator preparation script.
`REBAR_BASE_DIR` is isolated at `_build/devcontainer`, keeping these builds
separate from host-generated artifacts.

The container standardizes user-space tools, not the host kernel: SCTP support
still depends on the Linux kernel and module, and privileged network-namespace
tests still require host capabilities. Ubuntu 24.04 system-package audits
remain covered by the canonical CI environment.

# F2 Validation Quickstart

This is the planned acceptance guide, not a record that F2 has passed. New scripts/workflows below are implemented by subsequent tasks.

Development and local validation use a Windows laptop, while Linux is the intended
application runtime and Ubuntu is the CI environment. Windows tooling results below
are not evidence of Linux application runtime validation; build Linux release
artifacts on Linux for the server's architecture.

## Implementation setup evidence (2026-11-02)

T001 baseline inspection, before F2 code/tooling changes:

| Item | Observed result |
|---|---|
| Revision | `5548432582630b86177b36a83ab06299e559a632` |
| Local branch | `master` |
| Remote default | Authenticated `git ls-remote --symref origin HEAD` reports `refs/heads/master` at the same revision |
| Installed toolchain | OTP `29.1.2` from installed `OTP_VERSION`; rebar3 `3.28.0`, ERTS `17.1.1` from `rebar3 version` |
| Application/release version | Both already `0.1.0` in application and relx metadata; no tag/release inferred |
| Source inventory | Eleven handwritten production modules; generated dictionary excluded separately |
| Test inventory | Two CT suites (`opendsc_peer_SUITE`, `opendsc_compat_SUITE`), three EUnit modules (config/log/registry), capture-handler and test-peer helpers |
| Existing quality config | Warnings as errors; undefined/local xref checks; Dialyzer; combined coverage with only generated `opendsc_s6a` excluded |
| Dependencies | Native application lock empty; existing ExDoc project plugin unversioned; no claim of complete tooling locking |
| Historical F1 results | F1 records 41 EUnit tests, 99 CT cases and 91% combined coverage; these were not rerun by setup inspection |
| F1 waiver | F1 T051 shell checks remain explicitly waived by the user, not passed |
| Worktree at entry | Existing modification to project plan plus untracked F2 increment/feature artifacts preserved |
| Ignore verification | Existing ignore rules cover build output, generated `doc`, logs, local environment and editor artifacts; no new ignore file needed for this Erlang-only setup |

T003 hosted bootstrap is **blocked**, not complete. Both unauthenticated GitHub
REST repository lookup and the configured GitHub MCP commit lookup returned
`404 Not Found`; the GitHub CLI is not installed. Git transport can read the
remote, but this does not establish repository-administration API access.
Protection, private reporting, Pages, repository permissions and the hosted
default-branch change have not been applied or verified.

Resumption at 11:52 local time: GitKraken authorization now successfully reads
the hosted `master` branch's `rebar.config`. The separate GitHub MCP integration
still returns 404. GitKraken's exposed tools and CLI (`gk repo --help`) do not
provide repository administration/default-branch operations; repository read
access does not prove administrator access. Git transport still reports
`master` as the remote default at the baseline revision. T003 remains blocked
on maintainer inspection and establishment of `main`, not on GitKraken sign-in.

The maintainer selected the manual rename/inspection path, but supplied no
settings observations. The immediate remote verification still returned
`refs/heads/master` at the baseline revision; the rename is not yet verified.
No local branch rename, upstream change, or hosted-setting mutation was made.

Maintainer bootstrap/resumption:

1. Provide a repository-authorized GitHub API integration or perform the hosted
   administration steps directly. Do not paste credentials into chat or files.
2. Inspect administrator access and existing default/protection/reporting/Pages
   settings before mutation; preserve accepted history when establishing `main`.
3. Coordinate local branch/upstream and workflow references after the hosted
   rename. Do not force-push, delete accepted history or bypass protection.
4. Resume the tooling foundation only after T003 is complete. Formatter
   prerequisites and the early formatting-only PR must remain isolated from
   unfinished/red F2 work and receive the required local F1 validation.
5. Register actual required checks and activate/inspect final strict protection
   at T071 before the final F2 acceptance merge. This document is not evidence
   that those settings are already active.

T003 completed at the 11:59 resumption:

- Remote `HEAD` now resolves to `refs/heads/main` at unchanged revision
  `5548432582630b86177b36a83ab06299e559a632`.
- Local branch was already renamed to `main` by the maintainer; the attempted
  `master` rename failed without mutation. Fetch, setting upstream to
  `origin/main`, and refreshing `origin/HEAD` succeeded. Existing worktree
  changes remain intact.
- Maintainer confirms repository administrator Settings access, no existing
  branch protection/rulesets, and private vulnerability reporting enabled.
  These settings observations are maintainer-reported, not API-inspected.
- Pages status is unknown and remains an explicit T051/T071 prerequisite;
  neither Pages nor strict required-check protection is claimed configured.
- The GitHub MCP administration-access limitation remains, but manual
  maintainer administration and successful branch coordination satisfy the
  setup bootstrap. Final applied-setting verification remains T071.

## Prerequisites

- Read [specification](spec.md), [plan](plan.md), [automation contract](contracts/automation.md), and [documentation contract](contracts/documentation.md).
- Install the exact OTP/rebar versions in the committed `.tool-versions`; initial baseline is OTP 29.1.2/rebar3 3.28.0.
- Apply the F2 dependency-manifest changes before restoring new build/test packages; resolve all native/tooling locks.
- Have GitHub repository administration access for default branch, protection, private reporting, Actions/Pages and releases. Do not treat unavailable permissions as successful acceptance.
- Use an isolated worktree/build directory for intentionally broken examples. Keep synthetic vulnerable inventories as data; do not download or execute an affected dependency merely to demonstrate a finding.

## Foundation progress and toolchain guard

- T004: `rebar3 eunit --module opendsc_tooling_tests` initially failed both
  contract groups as intended: the old guard ignored invalid fixture pins,
  and `scripts/dependencies.escript` did not exist. Inventory contracts remain
  intentionally red until T007; do not claim the full suite is green.
- T005: `.tool-versions` now owns OTP `29.1.2` and rebar `3.28.0`.
  `scripts/check_otp.escript` validates both pin entries and checks the actual
  running OTP. Rebar installation/version matching belongs to CI setup;
  the guard does not recursively launch rebar from its compile pre-hook.
- `OPENDSC_OTP_MODE` defaults to `strict`; explicit `strict` requires the exact
  OTP pin. Only advisory builds select `compatibility`, permitting stable OTP
  29.x at or above the pin. Invalid modes/versions, unknown/duplicate/missing
  entries and file-read errors fail nonzero. No production setting was added.
- `--pin-file <path>` selects a toolchain file for isolated fixture validation;
  default invocation locates the committed file relative to the script,
  independent of the current working directory. Required/release lanes must
  invoke the default file with explicit strict mode.
- `rebar3 eunit --generator opendsc_tooling_tests:toolchain_test_` passed
  (one generator, all assertions, approximately 90 seconds on this Windows
  host). Child fixture VMs use two schedulers to bound resource usage.
  An earlier invalid EUnit selector caused a rebar crash report, which was
  inspected and removed; a subsequent child startup timeout was resolved by
  bounded schedulers, not by weakening pin assertions.
- T006 is **complete**. Exact
  package pins/checksums and pre-resolution overrides are working-tree
  changes in `config/tooling.lock`/`rebar.config.script`. Added packages were
  restored only after those manifest changes. `rebar3 as test compile`
  succeeded with erlfmt 1.8.0, rebar3_sbom 0.8.0/jsone 1.8.1 and PropEr 1.5.0;
  the existing ExDoc plugin is pinned to 0.3.0. PropEr emits upstream OTP29
  deprecated-catch and ambiguous-is_record warnings; no warning suppression
  was added, and no claim of warning-free dependency compilation is made.
- Installed ExDoc's selected OTP28 executable contains ExDoc 0.40.3 and
  bundled Elixir 1.19.5 plus its documentation packages. These are build-only
  components, not an Elixir application/runtime dependency of OpenDSC.
  Asset digests/embedded metadata were inspected across all three variants:
  OTP26 embeds Elixir/eex/logger 1.16.2; OTP27/28 embed 1.19.5. Other
  application versions and edges match. The lock explicitly records the
  OTP26 overrides. Independent clean resolutions are now recorded under
  T008 below.
- Actual `rebar3 help sbom` for stable 0.8.0 exposes XML output only (`-o`,
  `-f`, `-V`); it does not implement the planned `-F json`. Upstream main
  source implements JSON, and Hex offers 0.9.0-beta.1 with jsone 1.9.0.
  This is an implementation-discovered correction to the planning research.
  The maintainer chose **stable 0.8.0 XML-to-JSON normalization**. Research,
  plan, automation contract and T007 now reflect that choice; final audit and
  release output remains CycloneDX JSON.
- `rebar3 sbom -o _build/f2-native-runtime.xml` and
  `rebar3 as test sbom -o _build/f2-native-test.xml` both succeeded. Runtime
  components are empty; test output contains PropEr 1.5.0, its expected
  `pkg:hex/proper@1.5.0` identity, checksum and leaf dependency edge.
  Native output does not account for tooling and is not audit proof.
- SHA-256 of all five restored Hex archives matches `config/tooling.lock`.
  The Windows OSV-Scanner 2.7.0 asset was downloaded after manifest changes,
  matched its locked digest before execution, and reported version 2.7.0
  (commit `bfe2f84abd2f09fe0b83ba7f6dad40d296762f40`). A successful
  version query is not proof of the SBOM scan/real Hex lookup (T009-T010).
- Reconciliation of each bundled executable's digest and all 11 embedded
  application versions/dependency lists passed after recording the OTP26
  version difference. A fresh `rebar3 as test compile` passed afterward.
  The root `rebar.lock` correctly remains `[].` because F1 has no external
  runtime packages; exact tooling/test closure is supplemental, not
  fabricated as runtime lock entries. T007 must turn the inspected
  evidence into a repeatable fail-closed check; the independent clean
  resolution proof is recorded under T008 below.

### T007 / convergence T093 resumption

- T007 remains **in progress**. `scripts/dependencies.escript` now validates
  normalized graph identities, exact versions, nonempty valid groups,
  shipping consistency, full SHA256 integrity, resolved edges, complete
  expected/actual sets and optional real artifact digests. Fixture inputs
  and actual package resolution are explicitly different evidence paths.
- Actual resolution verifies all five Hex archive digests, every distributed
  package file against its checksummed archive, compiled application versions,
  package metadata/required dependency closure, directory inventories and all
  three ExDoc assets' embedded application identities/edges/digests.
  This produced 38 package/bundled-application components: five Hex packages
  plus 11 applications in each of three separately identified assets.
- A first actual check exposed a path-guard precedence bug, which was fixed.
  The next check exposed the same-version/different-Elixir-edge issue across
  bundles. Asset-specific sources now retain all contexts rather than merging
  conflicting edges or excluding a bundle.
- The narrow native XML adapter uses OTP's SAX parser, rejects DTD/entity/
  CDATA/comment declarations, unsupported elements/attributes/namespaces and
  unresolved/duplicate edges, enforces an 8 MiB input bound, and reconciles exact
  Hex identities/checksums/profile membership. Native author/description/
  license data is normalized; generated timestamps are not release evidence.
- The maintainer approved the official CycloneDX CLI validator. Version 0.33.1
  Windows/Linux asset digests were added to `config/tooling.lock` before
  downloading the Windows executable; its SHA256 and reported version matched.
  Actual CycloneDX 1.4 schema validation succeeded, and an invalid SPDX identifier
  was rejected. The schema validator is invoked locally with safe argv,
  bounded execution and mandatory failure propagation, never as a replacement
  SBOM generator. Tests verify failed generation preserves existing output.
- Toolchain fixtures now derive the matching OTP version from the executing
  installation, while independently checking the committed shipping pin in
  strict/advisory mode. Inventory fixtures retain the entire valid graph while
  changing one defect per negative case; checksums are full-length and real
  file tampering is tested. This advances T093, but actual newer-29 execution
  still belongs to T023; T093 is not yet complete.
- Test-first evidence: strengthened inventory contracts initially failed
  because the adapter did not exist; XML/SBOM contracts then failed because
  the native fixture interface was not implemented. After implementation,
  `rebar3 eunit --module opendsc_tooling_tests` passed all three generators
  (0 failures, 122.218 seconds on this Windows host). This is focused tooling
  validation, not a fresh full F1 regression/coverage run.
- **Remaining T007 gate:** complete shipped OTP/rebar/source-revision
  attribution and scanner/validator embedded dependency coverage, add
  nonempty native-lock resolution support, and cover error/negative paths
  against actual resolved artifacts. The official validator's tagged source
  tree/release assets provided no transitive dependency lock/SBOM; its project
  file lists direct NuGet dependencies but is not a full inventory.
  Current actual commands deliberately fail with exit2 and no release output
  rather than claiming that a schema-valid package-only candidate is complete.
  At this recorded milestone, T008 and later nonparallel foundation tasks had
  not started; see the later T008/T009 resumption below.
- Final actual `sbom --output _build/f2-complete-inventory.cdx.json` execution
  regenerated/reconciled both native profiles and passed the official schema
  validator, then correctly exited 2 at the completeness barrier without
  writing the requested release file. The earlier package-only scratch
  candidate was removed. Whitespace validation passed; extension hooks remain
  absent. T007/T093 checkboxes remain unchecked.

### T008/T009 Linux and audit resumption (2026-11-03)

- Ubuntu WSL already had kerl OTP 29.1.2 and rebar3 3.28.0; no Erlang or OS
  packages were installed. Two isolated `REBAR_BASE_DIR`/`REBAR_CACHE_DIR`
  resolutions each passed `rebar3 compile` and `rebar3 as test compile`.
- Each resolution passed the real dependency/package/bundle reconciliation
  and native default/test SBOM generation. `dependencies.escript check`
  deliberately exited 2 only at the existing complete-release barrier for
  missing OTP/rebar shipping attribution and complete tool/source integration.
- Independent native CycloneDX graphs match: the default profile contains
  zero external package components; the test profile contains PropEr 1.5.0
  with its locked Hex purl, checksum and dependency record. The normalized
  graph comparison excludes generator timestamps and serial UUIDs.
- The two runs' sorted manifests match byte-for-byte across the resolved
  application metadata, all three ExDoc assets, and all five locked Hex
  archives. The manifest SHA-256 is
  `386CD7C914BF2C901BE20607BE84E38BBCDB26C8D07AB1D486DA9DBB0FCD237D`.
  The real `opendsc_tooling_tests:inventory_test_` generator passed (one test,
  zero failures), including plugin-transitive drift and bundled-asset digest
  rejection. This completes T008's independent-resolution and mutation proof;
  it does not satisfy T007's release/tool completeness barrier.
- The locked Linux validator build entrypoint ran natively with the kerl
  runtime and produced SHA-256
  `d6787a10464b32c2c6a7d02ce0242b3505c8af6ba05cd91457b6640d9a1b7274`,
  matching the reviewed Linux asset. That rebuilt validator accepted the
  actual Linux tool-only CycloneDX JSON inventory. A Linux release also
  assembled successfully; its `.rel` records ERTS 17.1.1 and kernel 11.0.4,
  stdlib 8.1.1, diameter 2.7.2, sasl 4.4, os_mon 2.12 and opendsc 0.1.0.
  Kerl's cached OTP 29.1.2 source archive SHA-256 is
  `c79966661e35fe4aff8ec003db63682e3b33b10b672220d51bf93c0a9244b049`.
  This is source/build evidence, not yet integrated into the release BOM.
- `rebar3 eunit --module opendsc_dependency_tests,opendsc_osv_tests` passed
  on the Windows host (two tests, zero failures, 58.855 seconds), including
  the real affected Hex lookup, clean tooling-only fixture, empty-runtime
  group accounting, unsupported-identity/error reports and TLS rejection.
  This completes T009's audit-contract tests, not a clean complete-release
  audit.
- The same real-service audit test under Linux failed closed because the
  WSL system trust store rejected the OSV endpoint's certificate chain;
  Windows' native trust path succeeded. No TLS verification was disabled.
  The official OSV ecosystem list includes Hex but not Erlang, and a live
  OSV v1 query with ecosystem `Erlang` returned HTTP 400 `invalid ecosystem`.
  OTP applications therefore cannot be assigned invented `pkg:hex` identities.
  The maintainer subsequently selected the strict fail-closed policy below.
  T007/T010 remain open for complete inventory integration and supported
  advisory coverage of shipped identities.

### T007 partial native Linux release attribution (2026-11-03)

- Added the Linux-only `dependencies.escript release` diagnostic using the
  existing component graph, CycloneDX writer and pinned official validator.
  It reads the actual `.rel`, library/ERTS membership and resolved artifacts
  from the active build base and kerl installation, without starting OpenDSC.
  The new `otp_release` lock records the reviewed source archive digest,
  exact OTP/application/ERTS versions and the 19 shipped Linux ERTS files.
- A fresh native `rebar3 release` in the independent A build succeeded.
  The diagnostic reconciled seven runtime/shipped components:

  | Component | Version | Reconciled files |
  |---|---|---:|
  | OpenDSC | 0.1.0 | 24 |
  | ERTS | 17.1.1 | 19 |
  | kernel | 11.0.4 | 231 |
  | stdlib | 8.1.1 | 210 |
  | diameter | 2.7.2 | 114 |
  | sasl | 4.4 | 37 |
  | os_mon | 2.12 | 23 |

- Each component carries deterministic shipped-file integrity, executable
  mode bits, dependency edges and artifact evidence. OTP components also
  carry the verified cached source archive's SHA-256/version association.
  This is not a reproducible OTP source-to-binary proof. Relx's application
  inputs are `ebin/include/priv/src`; installed build-only `bin` tools, such
  as `diameterc`, are not silently reclassified as shipped files.
- Real validation exposed two-part OTP application versions (SASL 4.4 and
  os_mon 2.12). They are supported only in the OTP source namespace; ordinary
  Hex version checks remain strict. No OTP/ERTS Hex identities were invented.
- The schema-validated output at
  `_build/f2-independent-proof/linux-release-components.cdx.json` has SHA-256
  `dd8f0ddd24e3b5c4f048a98c59e058676c531522ee79aa2ea1757cd38cdeb8d5`.
  Metadata explicitly states `inventory-scope=linux-release-components` and
  `complete-release=false`. A real CLI source-digest mismatch returned exit 1
  and preserved the existing output byte-for-byte.
- Test-first contracts reproduced missing release-attribution functions before
  implementation. The combined Windows release/tool-inventory/options/
  inventory/SBOM run passed five generators, zero failures, 402.399 seconds.
  Expanded release contracts then passed independently on Windows and native
  Linux (one generator each, zero failures, 1.676/0.858 seconds), including
  Linux executable-mode and symbolic-link rejection.
  These are focused tooling results, not full F1 regression/coverage or a
  Linux server runtime acceptance test.
- The actual full `check` still generates/reconciles both native profiles and
  exits 2 at the complete-release barrier. T007 remains open for rebar/tool/
  source integration and native-library/distribution completeness; T010
  remains blocked under the strict advisory policy. No package installation,
  trust-store change, commit, tag or hosted operation was performed.

Reproduction from a Linux checkout with kerl OTP 29.1.2 activated, resolved
default/test artifacts and the pinned validator under the active build base:

```bash
rebar3 release
escript scripts/dependencies.escript release \
  --release-dir "${REBAR_BASE_DIR:-_build}/default/rel/opendsc" \
  --otp-source "$HOME/.kerl/archives/OTP-29.1.2.tar.gz" \
  --output "${REBAR_BASE_DIR:-_build}/linux-release-components.cdx.json"
rebar3 eunit --module opendsc_release_inventory_tests
```

The archive path is the observed kerl cache location, not a requirement to
download another copy. Use the actual cached archive if kerl is configured
elsewhere. The diagnostic does not assemble, download or restore inputs.

### T007 validator recipe attribution (2026-11-03)

- The existing `tools` diagnostic now verifies the tooling-lock recipe
  SHA-256 and selected native NuGet lock before reconciling embedded project/
  package identities, direct/transitive edges, the patched XML dependency
  and self-contained runtime. The root records source revision/repository,
  recipe/native-lock digests and SDK/archive/runtime/package-source inputs
  under `attribution_scope=locked-build-recipe`.
- Each native lock resolves 18 NuGet packages, but both verified binaries'
  dependency manifests contain 17. The exact reviewed nonembedded entry,
  System.IO.FileSystem.AccessControl 5.0.0, is recorded with its native-lock
  content hash in root metadata. Any additional omission or extra embedded
  package is rejected. Embedded packages separately retain NuGet content
  hashes; primary integrity remains the containing binary's SHA-256.
  The output still has 19 components and 18 supported package URLs, including
  the runtime pack. No project purl was invented.
- The test-first run failed because the new reconciliation functions did not
  exist. Expanded contracts cover recipe/source/lock drift, duplicate/trailing
  JSON, package membership/version/edge/runtime drift, exact nonembedded
  accounting and emitted metadata. Actual CLI probes from an owned isolated
  configuration directory return exit 1 for recipe/native-lock drift and
  exit 2 for a missing lock, preserving the existing output in every case.
- Windows release/tool-inventory/builder/options/inventory/SBOM regressions
  passed six generators, zero failures, 408.854 seconds. After reusing the
  strict JSON decoder across native locks, embedded manifests and OSV,
  final tool-inventory/builder/release/OSV protocol contracts passed on
  Windows (four generators, zero failures, 53.205 seconds) and native Linux
  with kerl OTP 29.1.2 (four generators, zero failures, 29.473 seconds).
  TLS unknown-CA notices in those protocol tests are expected negative cases,
  not successful real-service corporate-proxy validation.
- Both actual native diagnostics passed the pinned official CycloneDX schema
  validator. The Windows output
  `_build/f2-independent-proof/windows-validator-recipe.cdx.json` has SHA-256
  `ae83ae93346d1b30eb8f869738fc1918c58c77c32738510caa832580c994b108`;
  the Linux output
  `_build/f2-independent-proof/linux-validator-recipe.cdx.json` has SHA-256
  `0978b7b4384ab492122f39913d1bc9546ad4ab6f24f9de16eba2027ff5c71b82`.
  Platform-specific locks, asset hashes and evidence paths differ intentionally.
- Git's Windows checkout conversion was an additional portability risk:
  the reviewed recipe/Windows lock contain CRLF, while the Linux lock uses
  LF. Targeted `-text` Git attributes now preserve those exact pinned bytes,
  rather than normalizing files and invalidating existing build evidence.
  A separately owned Git fixture with `core.autocrlf=true` staged the three
  inputs, removed the copied working files, then checked them out again.
  All three SHA-256 values matched their originals; the fixture was removed.
- Rechecked actual repository `check`: both native profile intermediates
  reconcile, then exit 2 at the unchanged complete-inventory barrier.
  Inputs are rechecked after schema validation before diagnostic output
  replacement. These results prove reviewed recipe consistency, not
  authenticated builder execution, patched-source contents, actual SDK
  installation or complete build dependency provenance.
  T007/T010 remain open. No packages, trusted CAs, hosted settings, commits
  or tags were added; no full F1 regression/coverage or Linux server runtime
  acceptance is claimed.

From the Windows development checkout:

```powershell
escript scripts\dependencies.escript tools --output _build\tools\validator-recipe.cdx.json
rebar3 eunit --module opendsc_tool_inventory_tests,opendsc_validator_build_tests,opendsc_release_inventory_tests,opendsc_osv_tests
```

From a Linux checkout with the kerl runtime activated and the locked native
validator already under the active build base:

```bash
escript scripts/dependencies.escript tools \
  --output "${REBAR_BASE_DIR:-_build}/tools/validator-recipe.cdx.json"
rebar3 eunit --module opendsc_tool_inventory_tests,opendsc_validator_build_tests,opendsc_release_inventory_tests,opendsc_osv_tests
```

These commands do not download or rebuild the validator. Existing
`build-provenance.json` receipts are not accepted as authoritative
attestations by this diagnostic.

### T011 warning-fatal ExDoc wrapper (2026-11-03)

- Implemented `scripts/ex_doc_strict.escript` through the installed
  `rebar3_ex_doc` 0.3.0 provider's supported `--ex_doc` override. The wrapper
  reads the repository lock relative to itself and selects only the active
  build base's reviewed `priv/ex_doc_otp_28` asset, verified by SHA-256.
  It does not search another build tree, download or install anything.
- The wrapper forwards a separate executable/argument vector to escript,
  appends `--warnings-as-errors`, relays output and preserves child exit
  status. Provider-valued options, quiet mode, repeated paths and repeated
  `-f`/`--formatter` are supported. Unknown/missing/duplicate singleton
  options and caller-supplied warning-policy flags are rejected.
  Launch/input/deadline/output-limit failures report explicit exit 2.
- Tests first failed because the wrapper did not exist. Malformed-lock
  expansion then exposed an unchecked selected-asset match, corrected with
  explicit metadata validation. A direct child fixture proves literal
  spaces/quotes/shell metacharacters survive argv forwarding, status 7
  remains 7, status 0 remains 0, and missing executables/deadlines fail.
- Actual locked ExDoc generated a clean documented fixture, then returned
  nonzero for an unresolved `strict_doc_fixture:absent/0` Markdown reference.
  An isolated actual rebar provider project likewise passes a clean guide,
  fails for that unresolved reference, and passes after restoration on both
  Windows and native Linux. It copies only the already-resolved plugin into
  its owned build tree; no dependency/tool installation was needed.
  Direct CLI fixtures also verify paths with spaces, missing active-base
  assets and unsupported flags; asset contracts verify changed locked bytes.
- Native Linux testing exposed the Windows CRLF shebang: the provider's direct
  execution could not locate `escript\r`. The new wrapper is now LF-only
  with targeted Git attributes and an executable Git mode. A contract rejects
  CRLF reintroduction. Windows cleanup separately exposed rebar's directory
  junctions; fixture cleanup removes links without following their targets.
  The exact failed fixture was removed and subsequent fixtures cleaned up.
- Final strict-doc/tool-inventory/validator-builder/release EUnit validation
  passed on Windows OTP 29.1.2 (four generators, zero failures, 100.520 seconds)
  and native Linux using existing kerl OTP 29.1.2 (four generators, zero
  failures, 44.640 seconds). Both include the actual clean/failing/restored
  provider controls; these are not full F1 regression/coverage or whole-site
  documentation acceptance.
- Provider 0.3.0 itself concatenates a shell command before invoking the
  wrapper. Its fixture uses ordinary project/build paths; arbitrary spaces
  or shell metacharacters are not claimed safe at that upstream boundary.
  Safe literal argv is proven from the wrapper to its child and through
  direct escript invocation, not for arguments already split by upstream.
- T011 and T012 native module/file doctest proof are complete; broader
  documentation/extras/public-API completion and T007/T010 remain open.
  No trust-store changes, new runtime dependencies, commits, tags or hosted
  operations were performed.

Focused validation on either platform, with the locked plugin already
resolved in the active build base:

```powershell
rebar3 eunit --module opendsc_ex_doc_tests
```

Warning-fatal provider invocation from the Windows development checkout:

```powershell
rebar3 ex_doc --ex_doc scripts\ex_doc_strict.escript
```

Native Linux counterpart (the tracked script must retain executable mode):

```bash
rebar3 ex_doc --ex_doc scripts/ex_doc_strict.escript
```

The whole-project commands are the intended strict interface, not a claim
that the current incomplete guide/public-documentation inventory passes.
Use the isolated EUnit controls for the completed T011 proof.

### T012 native module/file doctest proof (2026-11-03)

- Added [native API contracts](../../test/opendsc_doctest_tests.erl) and
  [synthetic fixtures](../../test/fixtures/doctest): four EEP-48 module
  templates and eight Markdown files. The first test failed with `enoent`
  before fixtures existed. Persisting compiled BEAMs at their actual load
  path corrected the subsequent native `{error, missing}` result.
- All three module arities execute both a module and a public-function
  example; all three file arities execute a two-expression transcript,
  including an expected exception. Fresh process-dictionary witnesses
  prove execution on every arity. Binding contracts pass per-entry module
  maps and direct file maps; omitting the binding independently fails.
- Missing doctests return `{comment, "1 functions lack tests"}` by default.
  Explicit expected missing functions pass; missing/stale/invalid lists
  are asserted exactly. An explicitly skipped module entry does not
  execute, while the function example does. A nonexistent skip entry
  raises `{skipped_tests_mismatch, Entry}`.
- Wrong module output, wrong file output, invalid prompt numbering and
  unbound examples each raise `{1, errors}`; absent files return
  `{error, enoent}`. Native diagnostics identify the failing expression.
  One illustrative Erlang block and one comment-only block each count
  as exactly one skip. Unexpected counts fail. An empty file returns `ok`
  with zero skips but no execution witness: success alone is not coverage.
- A monitored negative example sends an execution acknowledgement before
  blocking. The test allows one second to start and 100 ms to demonstrate
  noncompletion, then terminates the owned worker and clears its monitor.
  The generator has a 60-second deadline. Fixture source/BEAMs, loaded
  modules and witness keys are cleaned up; both native owned fixture trees
  were empty after validation. No application/logger state is modified.
- Combined native doctest/strict ExDoc validation passed on Windows
  (two generators, zero failures, 60.587 seconds) and native Linux using
  existing kerl OTP 29.1.2 (two generators, zero failures, 23.204 seconds).
  Final strengthened exact missing/skip contracts separately passed on
  Windows (one generator, zero failures, 0.442 seconds) and Linux
  (one generator, zero failures, 0.324 seconds). T011's actual
  clean/failing/restored provider controls remain part of the combined run.
- This completes T012 only: no custom Markdown interpreter or additional
  dependency was added. T033/T044/T045's general documentation
  inventory/runner, whole-site extras/public documentation, F1 regression/
  coverage and T007/T010 foundation closure remain open. No trust-store
  changes, installations, commits, tags or hosted operations were performed.

Focused reproduction from the Windows development checkout:

```powershell
$env:ERL_FLAGS = "+S 2:2 +A 1"
rebar3 eunit --module opendsc_doctest_tests,opendsc_ex_doc_tests
```

Native Linux reproduction uses the existing kerl installation and previously
resolved native build/cache, not Windows-generated validation artifacts:

```bash
source /home/bertuola/.local/erlang/29.1.2/activate
export PATH=/home/bertuola/.local/erlang/29.1.2/bin:/home/bertuola/.local/bin:/usr/local/bin:/usr/bin:/bin
export ERL_FLAGS="+S 2:2 +A 1"
export REBAR_BASE_DIR=/home/bertuola/.cache/opendsc-f2-resolution-a/build
export REBAR_CACHE_DIR=/home/bertuola/.cache/opendsc-f2-resolution-a/cache
rebar3 eunit --module opendsc_doctest_tests,opendsc_ex_doc_tests
```

### T007 shared validator graph integration (2026-11-03)

- [The shared adapter](../../scripts/dependencies.escript) now includes
  the same 19 host-platform validator components used by `tools` in its
  non-fixture resolved inventory. Current membership is 57 components:
  five resolved Hex packages, 33 packaged documentation components and
  19 validator components. No package is newly installed or repinned.
- [Contracts](../../test/opendsc_tool_inventory_tests.erl) first failed
  because the shared graph contained none of the 19 expected tool identities
  (2.021 seconds). They now compare exact components/properties in both
  default/test contexts and preserve build-only/nonshipped classification.
  Native XML membership remains default `[]`, test
  `pkg:hex/proper@1.5.0`; validator identities do not masquerade as native
  runtime/test application packages.
- Isolated recipe/native-lock drift and missing-lock controls exercise
  `check`, `sbom` and `audit`, not just `tools`. Drift returns 1; missing
  input returns 2. Existing BOM output stays unchanged, while audit writes
  an explicit error with no checked packages. Native fixture roots outside
  the checkout use a temporary gitfile for read-only actual-HEAD lookup;
  these controls do not fabricate a successful repository audit.
- Coupled tooling fixtures copy reviewed recipe/native-lock/validator
  inputs into their owned build roots and preserve native executable mode.
  Tool fixture roots now use exclusive, randomly named directories.
  Missing optional fixture-file cleanup is explicit and no longer masks
  an earlier assertion with a nonempty-directory error.
- The broad Linux attempt reported 15 tests, two failures (1053.892 seconds).
  The restricted-PATH negative probe exposed OTP's kerl shell launcher
  looping on missing `dirname`; supplying `ERL_ROOTDIR` lets the runtime
  start while rebar3 remains unavailable. That native-isolation generator
  subsequently passed. The other failure masked an isolated fixture's
  unavailable source revision; real Git metadata and cleanup corrections
  resolved it. Final Linux graph/CLI contracts passed (one generator,
  zero failures, 77.991 seconds), using existing kerl OTP 29.1.2.
- Broad Windows runs encountered inventory/native-lock generator deadline
  cancellations; they are not accepted suite results. The final isolated
  inventory/validator command passed (two generators, zero failures,
  312.640 seconds). The isolated metadata batch also passed (three
  generators, zero failures, 267.337 seconds), and native-isolation passed
  before the earlier validator-generator deadline. The expanded validator
  proof has a finite 300-second generator deadline and retains its
  60-second per-child deadline; no production/tool deadline was relaxed.
  A fully green broad Windows tooling suite is not claimed.
- Actual non-fixture `sbom` commands on both platforms generated/reconciled
  native default/test XML and reported `BOM validated successfully` for the
  combined graph. Both then exited 2 at the strict completeness barrier;
  neither requested BOM was published. Owned native/schema intermediate
  workspaces were removed. This verifies the combined schema path, not just
  a JSON projection or validator-only BOM.
- Timed-out invocation-owned fixture files/directories were inspected and
  removed without deleting pre-existing fixture/cache contents. The
  restricted-PATH probe's surviving Linux helpers were stopped by the
  maintainer; subsequent process inspection confirmed their absence.
- T007/T010 remain open for full Linux shipped/native-library integration,
  complete toolchain/source attribution, supported OTP/ERTS advisory
  coverage and a successful actual all-group audit. Later story work remains
  foundation-gated. No CA changes, installations, commits, tags or hosted
  operations were performed.

Focused reproduction on either platform, using its already-resolved native
build/cache and the strict OTP 29.1.2 installation:

```powershell
rebar3 eunit --generator opendsc_tool_inventory_tests:embedded_inventory_test_
rebar3 eunit --generator opendsc_tooling_tests:native_isolation_test_
```

The Windows baseline/graph command used for the final green run:

```powershell
rebar3 eunit --generator opendsc_tooling_tests:inventory_test_,opendsc_tool_inventory_tests:embedded_inventory_test_
```

To reproduce the actual combined schema path without claiming publication:

```powershell
escript scripts\dependencies.escript sbom --output _build\f2-independent-proof\windows-shared-graph.cdx.json
```

```bash
escript scripts/dependencies.escript sbom --output /home/bertuola/.cache/opendsc-f2-resolution-a/linux-shared-graph.cdx.json
```

Both currently exit 2 **after** schema validation. Do not treat this expected
readiness refusal as a clean audit or successful release-SBOM command.

### T007 Linux release join and T010 critical-path investigation (2026-11-03)

- Implemented explicit paired `--release-dir`/`--otp-source` inputs for
  actual `check`, `sbom` and `audit`. These reuse the release inspector
  rather than rebuilding a second shipped inventory. Joining retains the
  selected profile, native package-context sets, exact component identities,
  file/source properties and dependency edges. Duplicate identities fail;
  fixture inventories and `tools` cannot substitute release inputs.
- Tests first failed because `join_release/2` was absent (0.134 seconds).
  Composition/option contracts then passed on Windows and native Linux.
  Final release/CLI regression command passed two generators, zero failures
  on Windows OTP29.1.2 (74.572 seconds) and native kerl Linux OTP29.1.2
  (23.318 seconds). No full Windows/F1 regression claim is made.
- Actual native `sbom` reconciled **64 components, seven shipped**,
  generated native default/test XML and reported `BOM validated successfully`.
  The completeness barrier then returned 2 without publishing the requested
  joined BOM. Actual joined `audit` also returned 2 with `fixture=false`,
  `outcome=error`, `checked_packages=[]` and the real source revision.
  A missing OTP archive independently returned 2 with an explicit read error
  report; it did not proceed with an empty or invented shipped inventory.
- The refactored standalone `release` command still passes strict pin/
  schema/reinspection checks and writes its original seven-component,
  explicitly incomplete diagnostic. Native/schema fixture workspaces were
  removed; original package/tool-only commands retain their scope.
- Authoritative advisory discovery found the upstream
  [OpenVEX feed and signed-bundle instructions](https://erlang.org/download/vex/).
  Direct TLS-verified inspection of OTP29 document version115, last updated
  2026-10-21, found 114 statements. Only three name exact
  `pkg:github/erlang/otp@OTP-29.1.2` (CVE-2026-70405,
  CVE-2026-48856 and CVE-2026-42789), all `fixed`; none directly name
  `pkg:otp/erts@17.1.1`. No signature verification or exhaustive release/
  component mapping has been implemented. These counts are evidence of a
  possible authoritative source, **not** proof that absent entries are clean.
- OSV's [EEF-CVE-2026-54890](https://api.osv.dev/v1/vulns/EEF-CVE-2026-54890)
  supplies EEF-attributed Git introduced/fixed ranges for an ERTS defect.
  This corrects any blanket assumption that upstream OTP advisories are
  absent from OSV. It does not prove that the current versioned-purl query
  covers OTP/ERTS; commit/source mapping and complete coverage still require
  implementation. Unsupported identities remain errors.
- Native ERTS linkage is now concretely identified: `beam.smp` uses libtinfo,
  zlib, libstdc++, libm, libgcc, libc and the dynamic loader on
  Ubuntu24.04.5. Installed package identities observed:
  `libc6`2.39-0ubuntu8.9,
  `libgcc-s1`/`libstdc++6`14.2.0-4ubuntu2~24.04.1,
  `libtinfo6`6.4+20240113-1ubuntu2.2,
  `zlib1g`1:1.3.dfsg-3.1ubuntu2.3.
  This is linkage/package discovery, not a full native closure/digest graph.
  Upstream OTP VEX explicitly excludes externally linked NIF/driver libraries
  from its embedded-code evaluations; they need separate distribution
  attribution and advisory coverage.
- Current native HTTPS probing still returns curl60 (untrusted issuer).
  The maintainer confirms the IT-approved corporate CA is **not available
  yet**. No root was imported, no intercepted leaf certificate was trusted
  and TLS verification was not disabled. CA availability is an external
  blocker, separate from the remaining implementation work.
- T007/T010 stay unchecked. Remaining critical path: release-root scripts,
  complete external native-library/toolchain/source attribution,
  authoritative exhaustive advisory identity/range mapping, approved Linux
  trust and a successful real all-group audit. Phase3 remains gated; no
  package/runtime installation, commit, tag or hosted operation occurred.

Reproduce the joined native schema path using the existing kerl activation
and native build/cache environment recorded above:

```bash
escript scripts/dependencies.escript sbom \
  --release-dir /home/bertuola/.cache/opendsc-f2-resolution-a/build/default/rel/opendsc \
  --otp-source /home/bertuola/.kerl/archives/OTP-29.1.2.tar.gz \
  --output /home/bertuola/.cache/opendsc-f2-resolution-a/linux-joined-release.cdx.json
```

Expected current result: 64 components/seven shipped, successful schema
validation, then exit2 and **no published BOM**. Substitute `audit` and an
audit JSON output path to reproduce the explicit non-fixture error report.

### WSL corporate TLS inspection evidence (2026-11-03)

Verified TLS probes confirmed that WSL receives a Zscaler-issued certificate
chain for `api.osv.dev`, rather than the public endpoint's ordinary chain.
`openssl s_client` with `-verify_return_error` reported issuer-trust error 20;
`curl` returned certificate error 60. This supports the company HTTPS-proxy
explanation for the earlier OSV trust failure. Windows' successful native
trust path does not establish that WSL has the same approved roots.

No certificate was imported and verification was not disabled. Obtain the
correct corporate CA/chain and fingerprint through IT's approved channel,
then configure WSL trust according to company policy and rerun the real OSV
tests. Do not trust a certificate solely because the intercepted connection
presented it. This transport issue is separate from unsupported OTP/ERTS
advisory identities and does not relax the audit gate.

### T115 isolation correction / partial T111 evidence

- T115 is complete. Both validation candidates and tooling fixtures now use
  PID/random filenames, exclusive file creation and at most three collision
  attempts. Cleanup remains scoped to the file created by that invocation;
  tool execution deadlines and explicit I/O errors are retained.
- Test-first isolation regressions failed before the correction: separate
  Erlang VMs interfered with fixture cleanup, and simultaneous validator
  invocations shared/deleted `inventory-validation/1.cdx.json`, producing
  exit2 rather than successful independent validation.
- The corrected concurrency tests run two SBOM escripts sharing a base with
  distinct evidence metadata. Both pass the pinned official schema validator,
  produce their respective expected metadata, preserve a pre-existing file at
  the old candidate path, and leave the directory's previous file set intact.
  Two separate Erlang VMs also hold fixtures concurrently, verify different
  paths and original contents, and remove only their own files.
- The T111 version-drift case now updates the dependent edge, and its
  missing-component case removes a leaf. Each changed graph first passes
  self-reconciliation, then fails against the original lock with the intended
  `differs from approved lock/context` diagnostic. T111 remains unchecked:
  actual isolated package/bundle mutations and a newer OTP29 runtime still
  need execution.
- After formatting the two tooling files with the pinned formatter,
  `rebar3 eunit --module opendsc_tooling_tests` passed all four generators
  (zero failures, 166.283 seconds). This remains focused tooling evidence, not
  a full F1 regression, coverage result, actual complete release inventory or
  hosted CI verification. T007, T111, T113 and T114 remain open; the actual
  inventory readiness barrier has not been relaxed.

### T136 actual native-generator isolation

- T136 is complete. Native runtime/test XML intermediates now live in a
  PID/random workspace atomically reserved with exclusive directory creation
  under the selected base/profile inventory directory. Each invocation reports
  its workspace, reconciles both generated files there, and removes only those
  two files and its own directory in an `after` cleanup. Reservation retries
  are bounded to three; cleanup errors are explicit, with no recursive removal.
- The new regression invokes the real installed pinned rebar3 SBOM provider
  twice concurrently, using actual locked packages and bundled assets. Before
  implementation it failed because generation overwrote the pre-existing
  parent `runtime.xml` sentinel with a generated BOM. The test restores any
  original parent-file bytes in all cases.
- After correction, both real commands report different workspaces, reconcile
  generated default/test inventories and reach the expected exit2 completeness
  barrier. The original parent-file sentinels and directory inventory remain
  unchanged, and both invocation workspaces are removed. A missing-rebar PATH
  case also returns the intended tool-error diagnostic and leaves no workspace.
  No synthetic native-XML override is used by this regression.
- Formatted tooling suite:
  `rebar3 eunit --module opendsc_tooling_tests` passed five generators,
  zero failures, 137.499 seconds on this Windows OTP29.1.2 host.
  The shared test subprocess collector now uses an absolute deadline, so child
  output cannot extend a test's execution indefinitely; real generator tests
  receive a finite, longer deadline than short fixture commands.
- T007 remains in progress. This proves native-intermediate isolation, not
  complete inventory, independent clean resolution, audit, full F1 regression
  coverage or hosted acceptance. T008/T113/T114 and their applicable closure
  tasks remain open, and the incomplete-inventory barrier is unchanged.

### T113 / T155 input-boundary progress

- T007 and T113/T134/T155 remain **in progress**, not completed. Option
  preflight now rejects repeated flags including `--profile`, incomplete
  lock/resolved or native-runtime/native-test pairs, missing values, and a
  missing SBOM output before inventory resolution or child execution.
  These command-input errors return exit2 with the intended diagnostic.
- Test-first CLI contracts failed because duplicate profiles reached actual
  resolution instead of reporting the duplicate. Malformed hash/license/tool
  XML containers initially escaped as escript exceptions rather than tagged
  dependency errors. A malformed artifact-list fixture separately reproduced
  exit127. Corrections validate container attributes and child cardinality,
  and check proper artifact/component/group/dependency lists before traversal.
  No broad exception catch was added.
- XML/schema rejection retains exit1 and leaves existing requested output
  unchanged. Tests now cover malformed or multiple hash children, empty or
  multiple license values and unexpected container/tool/license attributes.
  A valid MIT license still passes the pinned official validator and is
  preserved in normalized JSON; the implementation does not reject all
  license data merely to make negative tests pass.
- Windows drops empty command-line arguments before escript receives them;
  the portable subprocess test therefore asserts a missing-value diagnostic
  for a trailing output flag, not an empty argv value that never arrives.
  The parser also rejects empty values if received.
- After pinned formatting,
  `rebar3 eunit --module opendsc_tooling_tests` passed six generators,
  zero failures, 242.452 seconds on this Windows OTP29.1.2 host.
  This includes the existing real native-generation/concurrent schema checks,
  but is not a full F1 regression or coverage run.
- Remaining T113 work includes validation of actual tooling-lock/application
  metadata boundaries and narrow executable-spawn failure normalization with
  independent regressions. T114's actual native-lock/profile contexts and the
  complete shipped/tool embedded inventory remain unfinished. The release
  readiness barrier is unchanged, and no new task is marked complete.

### T113 / T134 / T155 / T175 boundary closure

- T113 and its matching closure tasks T134, T155 and T175 are complete.
  T007 and T114 remain open; this is not complete inventory/audit or release
  acceptance. The earlier input-boundary progress section is historical.
- Test-first isolated subprocess fixtures reproduced malformed actual
  tooling-lock metadata escaping as exit127. A bundled `.app` with invalid
  UTF-8 independently reproduced exit127 before UTF-8 validation was added.
  Fixtures use their own working root, build tree and lock; no working
  dependency cache or production module was changed.
- The adapter now validates tooling packages and dependency references,
  documentation definitions/assets/overrides/selection, scanner/validator
  assets/platform uniqueness, package metadata/requirements, and compiled or
  bundled application properties before traversal. Invalid metadata returns
  contextual exit2. Valid-but-stale compiled application identity/version
  still returns exit1 rather than being misclassified as malformed input.
- Both child launch sites share narrow handling for expected OS launch
  errors. A digest-matching but non-executable validator fixture returns
  contextual exit2, preserves requested output and removes its candidate.
  The sole top-level tagged-error handler remains; no broad exception
  swallowing was introduced. Earlier option/XML/proper-list fixes and the
  official validator's successful MIT-license case remain covered.
- After pinned formatting, the full
  `rebar3 eunit --module opendsc_tooling_tests` run passed seven generators,
  zero failures, 453.961 seconds on this Windows OTP29.1.2 host.
  An intermediate full run exposed an unsafe variable binding in the new
  UTF-8 parser; it was corrected before this successful rerun.
- A final additional real application-version drift regression then passed
  with `rebar3 eunit --generator opendsc_tooling_tests:metadata_test_`:
  one generator, zero failures, 65.226 seconds. All metadata failure cases
  assert output preservation and absence of escaped escript exceptions.
  Existing actual native-generator concurrency still reaches the intentional
  exit2 readiness barrier, not a clean-inventory result.
- No fresh full F1 EUnit/CT/coverage run or hosted operation was performed.
  Next work remains T114's native-lock/profile contexts, then complete
  shipped/tool embedded inventories and independent resolution/audit proof.
  F1 T051 remains waived, not relabeled passed.

### T114 profile-location progress and isolated artifact evidence

- T007 and T114, including their matching convergence closures, remain open.
  This slice fixes default/test artifact locations and directory accounting;
  it does not implement nonempty native locks or separately approved
  multiple-version package contexts, and no new task is marked complete.
- Test-first `profiles_test_` failed because `check --profile default` tried
  to read `_build/default/lib/proper/hex_metadata.config` and returned
  `enoent`, rather than reconciling the installed test package. The adapter
  now reads test-only packages from the test-profile library for both
  supported selections, preserving full test/tool audit scope. It checks
  both default and test library directory inventories, not only the selected
  one. Native workspaces still belong to the selected profile.
- A real default-profile check now executes the native default/test generators,
  reconciles their inventories and reaches the intentional exit2 readiness
  barrier. Isolated-root negatives prove both selections use test metadata,
  ignore misleading default-profile test-package metadata and fail when the
  real test-profile input is absent instead of falling back to the checkout.
- A separately owned snapshot copies the actual resolved package trees and
  Hex archives into isolated build/cache directories. With explicit native
  XML inputs, both profile selections reconcile this snapshot and reach the
  same readiness barrier. This is artifact-reconciliation evidence, not two
  independent clean dependency resolutions or completed native-lock support.
- In that snapshot, both selections reject extra library directories in
  either profile and a stale PropEr application version. Separate mutations
  of erlfmt source, transitive jsone source and the selected bundled ExDoc
  executable each return exit1 and identify the changed file. The bundled
  mutation is rejected by package/archive comparison before the later
  bundled-digest check; the test asserts that actual diagnostic, not an
  unreachable later one. All mutations are restored, then both profile
  baselines are reconciled again. No working dependency cache is modified.
- After pinned formatting,
  `rebar3 eunit --module opendsc_tooling_tests` passed eight generators,
  zero failures, 456.935 seconds on this Windows OTP29.1.2 host.
  The final added artifact-mutation/path/restoration assertions then passed
  `rebar3 eunit --generator opendsc_tooling_tests:profiles_test_`:
  one generator, zero failures, 99.047 seconds.
- The incomplete shipped OTP/rebar/scanner/validator inventory barrier is
  unchanged. No clean audit, release-ready SBOM, newer-runtime proof,
  full F1 EUnit/CT/coverage run or hosted acceptance is claimed. F1 T051
  remains explicitly waived.

### T114 native Hex-lock progress

- T007/T114/T214 remain open. The adapter now accepts native Hex lock format
  `1.2.0` for distinct package names instead of rejecting every nonempty lock.
  The first native-lock regression failed on the old blanket rejection before
  implementation. Unsupported formats/sources, duplicate entries/checksums,
  improper lists, unknown attributes and malformed/non-UTF-8 checksum binaries
  now receive explicit exit2 diagnostics without escaped escript exceptions.
- Native inner/outer checksum semantics are checked against the installed
  rebar3_sbom jsone lock and actual cached archive: `pkg_hash` matches the
  archive's `CHECKSUM`; `pkg_hash_ext` matches archive bytes. A separate
  synthetic, never-executed runtime package and native XML fixtures are added
  to the isolated actual-tooling snapshot. Both profile selections reconcile
  its default/test runtime artifacts and reach the intentional readiness
  barrier, not a clean-inventory result.
- Both selections reject each runtime profile's mutated source and stale
  application version, inner/outer checksum drift, absent required native
  dependencies, an attempted plugin-only replacement for a required runtime
  dependency, native/tooling name conflicts and native XML checksum drift.
  Absent optional dependencies are accepted. Mutations are restored, both
  baselines are rechecked and existing requested output is preserved.
- An initial full-suite attempt exposed a transient directory-cleanup
  `eacces` in the existing profile snapshot and exhausted the expanded native
  generator's 180-second budget. A focused rerun passed the profile suite but
  exceeded the native snapshot command helper's ten-second budget. The new
  matrix now has a bounded 600-second generator budget. A subsequent full run
  completed nine generators in 694.627 seconds with two failures: existing
  SBOM/profile dependency commands also exceeded the helper's ten-second
  deadline. The helper now gives dependency commands a bounded 30-second
  deadline; other commands and production generator/validator deadlines are
  unchanged. This adjusts test orchestration, not inventory acceptance.
  The earlier focused run with the native-command-specific deadline passed
  `rebar3 eunit --generator opendsc_tooling_tests:native_lock_test_`:
  one generator, zero failures, 208.491 seconds.
- With the final dependency-command deadline, the full
  `rebar3 eunit --module opendsc_tooling_tests` run passed nine generators,
  zero failures, 944.547 seconds on this Windows OTP29.1.2 host.
  The earlier focused profile rerun also passed before its native companion
  timed out. No retry or exception suppression was added to fixture cleanup;
  failed-run leftovers were inspected and removed only by their exact owned
  paths.
- Final pinned formatter and whitespace checks passed. No owned fixture
  entries, validation candidates or native workspaces remained; no
  implementation extension hooks were registered.
- The new runtime package is synthetic; this does not prove a real independent
  clean native dependency resolution. Multiple-version/source contexts,
  global override reconciliation, shipped OTP/tool inventories, real audit,
  newer-runtime execution and hosted acceptance remain unfinished. No full
  F1 EUnit/CT/coverage run or hosted operation is claimed. F1 T051 stays waived.

### T233 native identity bounds

- The new CLI regression reproduced exit127 rather than exit2 for a native
  entry containing a 256-byte ASCII package name. The adapter now shares a
  bounded ASCII name predicate for native entries and package requirements,
  before atom conversion; no broad exception handler was added.
- Tests distinguish the representable 255-byte boundary (which advances to
  checksum validation) from the rejected 256-byte entry. Oversized required
  and optional requirements are rejected in default and test artifact trees
  under both profile selections, with contextual exit2, no escaped escript
  exception and unchanged requested output. Restored valid native baselines
  continue to reach the intentional incomplete-inventory barrier.
- `rebar3 eunit --generator opendsc_tooling_tests:native_lock_test_+metadata_test_`
  passed two generators, zero failures, 290.656 seconds on Windows OTP29.1.2.
  This focused run covers the changed native parser and shared package
  metadata path; it is not full F1 regression/coverage or release acceptance.

### T114 runtime/plugin resolution-context progress

- The user approved isolated build-only tooling resolution without adding a
  production application. Inspection of pinned rebar3 source showed that its
  native plugin/application resolver contexts already separate these graphs;
  the generated global overrides in our configuration were crossing that
  boundary. Reuse native separation instead of adding a global installation,
  command wrapper or another project.
- A new `resolution_config_test_` first failed because the tooling script
  replaced an existing runtime override and injected overrides for every
  tooling package. The script now preserves runtime dependencies and overrides
  and only supplies exact plugin/test roots. The selected immutable package
  configurations already declare their exact default/prod dependencies; tests
  compare each actual installed declaration with the supplemental lock.
  Inventory validation rejects mismatched/floating declarations and scripted
  tooling configurations explicitly. This is not support for arbitrary future
  tooling configurations.
- New native context regressions first failed on blanket runtime/tooling name
  rejection. Resolution now uses separate runtime and plugin lookup pools,
  with test dependencies resolved against the runtime/test pool. Different
  approved versions retain their own edges. Matching identities merge groups
  and newline-separated evidence paths only when integrity and dependency
  identities agree; a conflict fails rather than silently unioning edges.
- The isolated actual-tooling snapshot now also exercises synthetic
  runtime_fixture 1.0.0 as runtime plus 2.0.0 as a plugin depending on jsone.
  Its native runtime XML remains dependency-free, proving the plugin edge
  does not bleed into runtime reconciliation. The identical 1.0.0 component
  with matching metadata merges successfully; changing only its contextual
  edges fails. Both profile selections reject floating tooling declarations,
  preserve requested output, and reconcile restored baselines to the
  intentional incomplete-inventory barrier.
- Focused configuration/native/profile/metadata validation passed four
  generators, zero failures, 416.465 seconds. After adding declaration-drift
  assertions and correcting a test syntax error caught by formatting, the
  full `rebar3 eunit --module opendsc_tooling_tests` run passed ten generators,
  zero failures, 791.437 seconds on Windows OTP29.1.2.
- Final `rebar3 as test tree` successfully resolved the actual test graph.
  Targeted pinned formatting and `git diff --check` passed. Invocation-owned
  fixtures, schema candidates and native workspaces were absent after cleanup;
  no post-implementation extension hooks were registered.
- T007/T114/T253 remain open: runtime/test shared-library conflicts, repeated
  tooling names in separately approved contexts and more general sources are
  not implemented. Synthetic context packages and copied caches are not real
  independent clean resolutions. Complete shipped/tool embedded inventories,
  real audit, actual newer-runtime proof, full F1 regression/coverage and
  hosted acceptance remain outstanding; the readiness barrier and F1 T051
  waiver are unchanged.

### T114 runtime/test shared-name reconciliation

- The new CLI regression first failed with exit1 at blanket runtime/test name
  rejection instead of reaching the retained exit2 completeness barrier
  (one generator, one failure, 54.135 seconds). The initial correction passed
  the native-lock generator with zero failures in 282.007 seconds.
- The adapter now validates an explicit test selection in the test library
  instead of also requiring that name's default version there. Inherited
  runtime packages still receive complete test-artifact validation and now
  contribute test group/provenance. Their dependency names are derived from
  test-context metadata, including optional packages selected in that context.
  Matching identities still require identical integrity and dependency
  identities; divergent contextual edges fail rather than being unioned.
- Actual native XML reconciliation uses separate default/test component
  identity sets. This prevents a default-only version from being required in
  test XML just because its merged inventory group is runtime.
- Isolated copied-tooling/synthetic-runtime fixtures exercise shared 1.0.0
  identity, runtime 1.0.0 alongside selected test 2.0.0 depending on PropEr,
  conflicting same-identity edges, and rejection of a test dependency supplied
  only by the plugin pool. Both profile selections reject test-source drift,
  stale test XML identities and lost test edges, then reconcile restored
  baselines to the barrier. A selected optional test-only dependency on a
  shared identity also triggers the intended incompatible-edge rejection.
  Requested output and exception-boundary assertions remain covered.
- After pinned formatting,
  `rebar3 eunit --generator opendsc_tooling_tests:native_lock_test_+metadata_test_+profiles_test_`
  passed three generators, zero failures, 672.312 seconds on Windows OTP29.1.2.
- The remaining seven generators then passed with zero failures in 429.699
  seconds using
  `rebar3 eunit --generator opendsc_tooling_tests:toolchain_test_+resolution_config_test_+inventory_test_+options_test_+sbom_test_+native_isolation_test_+fixture_isolation_test_`.
  Together these two runs cover all ten tooling generators without repeating
  the longer native/profile/metadata cases.
- A final boundary regression reproduced fixture input accepting the new
  private `native_profiles` key as a clean check (exit0 rather than exit2;
  one generator, one failure, 78.214 seconds). Fixture inventories now reject
  that reserved key explicitly, before native reconciliation. Both malformed
  and well-shaped injected indexes are covered. After the correction,
  `rebar3 eunit --generator opendsc_tooling_tests:inventory_test_` passed one
  generator, zero failures, 134.006 seconds; the other nine generators passed
  before this fixture-only guard was added.
- A separately owned real rebar3 fixture declared PropEr1.5.0 in both default
  and test dependencies. Both native `tree` commands succeeded and fetched
  that exact version into the corresponding library trees. Changing only the
  test declaration to1.4.0 still resolved1.5.0: the existing default native
  lock retained precedence. Both actual metadata files and the unchanged
  default lock confirmed1.5.0. The adapter does not pretend a conflicting
  test declaration was honored; mismatching approved artifacts/locks remain
  explicit drift. The fixture was inspected for links and removed only within
  its invocation-owned directory.
- Final targeted formatting and `git diff --check` passed. Owned fixture
  entries, validation candidates and native workspaces were all absent;
  no post-implementation extension hooks were registered.
- T007/T114/T272 remain open. Synthetic different-version test artifacts are
  not proof of actual differing-version native resolution. Repeated tooling
  names, broader sources/resolver contexts, complete shipped/tool embedded
  inventories, independent clean-resolution proof and real audit remain
  unfinished. F1 behavior, its T051 waiver and the readiness barrier remain
  unchanged; no full F1 coverage or hosted acceptance is claimed.

### T114 plugin/test repeated tooling names

- The new `tooling_context_test_` first reproduced configuration-time rejection
  of a name approved separately as a plugin and test package (one generator,
  one failure, 1.688 seconds). The configuration script and inventory lock
  validator now enforce `(context, name)` uniqueness rather than global name
  uniqueness. Plugin roots/transitives share a namespace; test roots use a
  separate namespace. Both reject references satisfied only by the other
  tooling namespace before resolution.
- The new owned snapshots test compatible same-version identity merging,
  plugin1.0.0 depending on jsone alongside test2.0.0 depending on PropEr,
  incompatible same-identity edges, invalid cross-context dependency
  references and source drift in either artifact tree. Both selected profiles
  preserve requested output and reach the retained completeness barrier only
  on valid input. Configuration evaluation independently checks that the two
  exact root versions survive rather than one overwriting the other.
- Metadata regressions retain duplicate-plugin rejection and add duplicate
  test and plugin/transitive-name rejection plus the inverse invalid edge
  from a plugin to a test-only name. A test dependency available only as a
  plugin is now rejected as invalid lock input (exit2), not deferred until
  artifact lookup. Its native regression was updated to distinguish that
  diagnostic from the unrelated exit2 readiness barrier.
- A formatting-detected syntax error in the new test closure was corrected
  before validation. An intermediate four-generator run then had three passes
  and one native-test failure: its runner incorrectly ran readiness-only
  mutations after the new invalid-lock exit2. After distinguishing the
  diagnostic, `rebar3 eunit --generator opendsc_tooling_tests:native_lock_test_+profiles_test_`
  passed two generators, zero failures, 496.692 seconds on Windows OTP29.1.2.
- The final
  `rebar3 eunit --generator opendsc_tooling_tests:tooling_context_test_+metadata_test_+resolution_config_test_`
  passed three generators, zero failures, 227.559 seconds. These two green
  runs cover the five generators relevant to the scoped lock/configuration
  changes; they are not a fresh full F1 test or coverage run.
- A separately owned real project manifest declared project-plugin
  erlfmt1.8.0 and test dependency erlfmt1.7.0. Pinned rebar3
  `as test tree` successfully fetched/compiled the plugin and resolved the
  test dependency. Actual Hex metadata confirmed1.8.0 under default/plugins
  and1.7.0 under test/lib. This proves native resolver coexistence, not a
  complete audit or two independent clean resolutions. The fixture contained
  no links and was removed only within its inspected invocation-owned path.
- Final targeted formatting and `git diff --check` passed. Owned fixture
  entries, validation candidates and native workspaces were absent; no
  post-implementation extension hooks were registered.
- T007/T114/T272 remain open: general sources/test-transitive contexts, broader
  runtime/test resolver proof, complete shipped/tool embedded inventories,
  independent clean resolutions and real audit remain unfinished. No F1
  behavior or waiver changed, and the readiness barrier remains intact.

### T114 explicit test-transitive closure

- The new `test_transitive_test_` first reproduced configuration-time rejection
  of a test-transitive lock entry (one generator, one failure, 1.480 seconds).
  `test_transitive` is now an explicit supplemental package kind in the test
  namespace, distinct from `test` roots and plugin `transitive` entries.
  Configuration emits only actual roots; no global overrides are introduced.
- Inventory lookup, exact declaration checking, native identity sets and
  directory accounting now include test-transitive packages from test/lib.
  The shared fixture uses a synthetic test root depending on actual PropEr
  copied into an isolated tree, with a different-version same-name plugin.
  Both profile selections preserve output, reject source drift in either
  root context and the transitive package, then reconcile restored inputs to
  the unchanged readiness barrier. The configuration assertion verifies that
  PropEr is not promoted into the test root list.
- A negative metadata regression reproduced an orphan test-transitive entry
  reaching artifact lookup instead of being rejected at the lock boundary.
  Both configuration and inventory validation now require root reachability;
  orphan entries and self-cycles without a test root fail explicitly.
  Duplicate test-root/test-transitive names are also invalid.
- An intermediate test-runner assertion was accidentally nested as a
  `proplists:get_value` default; it was corrected before the green run.
  `rebar3 eunit --generator opendsc_tooling_tests:test_transitive_test_+tooling_context_test_+metadata_test_+resolution_config_test_+profiles_test_`
  passed five generators, zero failures, 449.048 seconds on Windows OTP29.1.2.
  After adding direct configuration/CLI orphan and self-cycle checks plus
  missing-transitive-lock and lost-native-edge assertions,
  `rebar3 eunit --generator opendsc_tooling_tests:test_transitive_test_`
  passed one generator, zero failures, 81.474 seconds. These are targeted
  tooling results, not a fresh full F1 regression or coverage run.
- A separately owned real project declared rebar3_sbom0.8.0 as a project
  plugin and test root, with no direct jsone test root. Pinned native
  `rebar3 as test tree` fetched both contexts and displayed the test edge
  rebar3_sbom0.8.0 -> jsone1.8.1. Actual Hex metadata confirmed both packages
  under default/plugins and test/lib. The inspected fixture had no links and
  was removed only within its owned path. This is native transitive resolver
  proof, not two independent clean resolutions or complete inventory/audit.
- Final targeted formatting and `git diff --check` passed. Build/site outputs
  remain ignored. Owned fixtures, validation candidates and native workspaces
  were absent, and no post-implementation extension hooks were registered.
- T007/T114/T272 remain open for general source contexts, broader runtime/test
  resolver proof, complete shipped/tool embedded inventories, independent
  clean resolutions and real audit. No F1 behavior or waiver changed.

### Consolidated T007-T010 inventory/audit milestone

The real audit execution/reporting path now exists; this is not yet a complete
repository audit or permission to remove the readiness barrier.

- Downloaded the already locked Windows OSV-Scanner 2.7.0 asset and verified
  SHA-256 `9964ed64ec9a387391eb4cc006ad5c531154821aef29b793e02c448de4686438`
  before execution. Its reported version was 2.7.0. No new dependency pin was
  selected and no vulnerable package was restored.
- `test/fixtures/audit/affected.cdx.json` contains inert hackney 1.20.1 identity
  data. The real supported `scan source -L` path returned exit 1 and
  `GHSA-vq52-99r9-h5pw`, with additional current advisories retained rather
  than filtering to the expected identifier. The deprecated `--sbom` input
  is not used by the adapter.
- `audit --output <file>` reconciles the shared graph/native XML and validates
  CycloneDX before invoking the digest-verified scanner. It disables call
  analysis and manifest resolution, requests all packages/advisories, checks
  exact identity accounting and exit/finding consistency, and retains full
  advisory/affected-version data and diagnostics. Tool output and execution
  have finite limits; invocation-owned intermediate files are cleaned.
- A direct real-scanner probe established that `--all-vulns` does not prevent
  `IgnoredVulns` configuration from removing an advisory from JSON. The
  adapter therefore supplies an invocation-owned empty TOML configuration.
  The affected regression also runs beside an ambient ignore file and must
  still report `GHSA-vq52-99r9-h5pw`; no project waiver is introduced.
- Reports explicitly distinguish fixtures from actual revision-attributed
  runs, identify expected/checked packages and all four role groups, and
  overwrite stale clean reports on handled input/tool/service failures.
  Graph drift remains exit 1; input/tool/service errors are exit 2.
- The end-to-end EUnit contract proves the real affected lookup, a real clean
  PropEr 1.5.0 scan with empty runtime/nonempty tooling groups, missing and
  tampered scanner errors, a refused advisory-service proxy, unsupported
  source identities, missing locks and native graph drift. A separately
  locked, isolated escript stand-in tests malformed/empty/missing results,
  omitted/duplicated/wrong identities, malformed advisories and contradictory
  exits, followed by restored clean output. That stand-in is parser/error
  coverage only; real clean/affected claims use the pinned scanner.
- Audit subprocess tests use the existing tooling-suite scheduler limits
  (`+S 2:2 +A 1`) instead of starting a full scheduler pool for each fixture.
  The SBOM generator's overall EUnit budget is 240 seconds rather than 180,
  accommodating its accumulated independent CLI/schema cases; the 30-second
  command and production schema-validator deadlines are unchanged.
- Initial expanded audit validation passed one generator, zero failures,
  151.305 seconds. Inventory/options generators also passed in the first
  combined run, but that run was not clean: SBOM exceeded its old 180-second
  overall budget. A subsequent run hit the concurrent subprocess deadline.
  Final `rebar3 eunit --module opendsc_dependency_tests --generator
  opendsc_tooling_tests:sbom_test_ --profile`, with the existing constrained
  Erlang scheduler settings, passed two generators, zero failures,
  366.167 seconds (audit 226.384; SBOM 139.707). This final run includes the
  ambient-ignore regression and actual non-fixture readiness-error report.
  These are focused interface results, not fresh F1 coverage or convergence.
- Final formatting checks for the adapter and both affected test modules,
  staged/unstaged whitespace checks, and scoped fixture/candidate cleanup
  passed. No post-implementation extension hooks were registered. No hosted
  operation, commit, tag or release was performed; F1 behavior and waiver
  remain unchanged.

T008 and T009 are complete: the independent clean-resolution evidence and
audit contract tests are recorded above. The remaining foundation gates are
consolidated, not duplicated into new convergence phases: complete
shipped/project/tool inventory, a supported advisory policy for every
shipped identity, and a successful non-fixture all-group audit. T007 and
T010 remain open until their full acceptance conditions are proven.

The maintainer selected a strict fail-closed policy: do not assign OTP/ERTS
components fictitious Hex identities or claim a clean complete audit while
OSV lacks a supported Erlang ecosystem. Keep T010 and the readiness barrier
blocked until an authoritative supported advisory source/policy covers every
shipped identity and a real all-group audit succeeds. WSL certificate-chain
failure is a separate transport limitation; TLS verification must remain
enabled.

Upstream source-inventory discovery found OTP 29.1.2's published
`bom.spdx.json` release asset. OSV-Scanner 2.7.0 publishes build provenance,
but no separate SBOM release asset. CycloneDX CLI 0.33.1 publishes binaries
without an SBOM/lock asset; its project targets .NET 10 and includes NuGet
dependencies, while source `Directory.Build.props` leaves restore-lock
generation/locked mode commented out. Direct project declarations alone
are therefore not proof of the validator binary's complete embedded closure.
These observations guide the next inventory work; none is a completeness
waiver or a claim that upstream source manifests match the local binaries.

Read-only inspection of the already digest-verified local binaries also
confirmed a viable embedded-inventory path without installing Go or .NET:
the scanner's Go build information names Go 1.27.0, its v2.7.0 main module,
193 dependency modules, no replacement directives, and the same clean Git
revision reported by `--version`. The validator's .NET single-file version-6
manifest contains 205 files and an embedded dependency manifest with one
project, 17 NuGet packages and the .NET 10.0.10 Windows runtime pack.
Two NuGet versions are exact prereleases, which the current numeric-only
graph-version validator cannot yet represent. The formats were checked
against upstream Go buildinfo and .NET bundle-manifest documentation/source.
Extraction scratch files were removed. These are concrete inputs for the
remaining adapter work, not an implemented cross-ecosystem inventory/audit.

### Embedded-tool inventory implementation and actual advisory blocker

The shared dependency adapter now implements the earlier binary-format
inspection as a reproducible, digest-bound `tools` sub-inventory command:

```powershell
escript scripts\dependencies.escript tools --output _build\tools\embedded-tools.cdx.json
```

The actual pinned Windows assets produce 214 validated components:
195 Go entries (scanner main module, 193 dependency modules and Go standard
library), and 19 validator entries (project, 17 NuGet packages and .NET runtime
pack). Of these, 213 have supported package URLs; the validator project is
explicitly retained without an invented package URL. All are build-only and
not shipped. Output metadata explicitly states `tool-assets` and
`complete-release=false`; this is not a successful actual repository audit
or a replacement for the incomplete-inventory barrier.

The parser checks actual binary digests before inspection. Its contracts cover
missing/ambiguous headers, unsupported formats, truncation and length bounds,
Go module framing/checksums/duplicates/replacements, .NET bundle bounds and
overlaps, compressed JSON manifests, exact main/project/runtime versions,
complete target/library/edge accounting and source-role attribution.
The .NET root retains the 205-file bundle manifest's count/digest. Tool
container checksums and Go module h1 checksums have distinct, explicit scopes.
Exact Go pseudo-versions and NuGet prereleases no longer require a broad
relaxation of ordinary Hex component versions.

`opendsc_tool_inventory_tests` compiles the existing escript body into an owned
test-only module for fast malformed-binary contracts, then executes the real
CLI and official schema validator. It verifies exact actual component/purl
counts, partial-scope markers, and active-base asset tampering with preserved
output. No Go/.NET SDK or runtime dependency was installed. Combined new
inventory and existing option-contract validation passed two generators,
zero failures, 92.795 seconds. The original missing-implementation test failed
before the parser functions were added.

The shared inventory/SBOM regression command
`rebar3 eunit --generator opendsc_tooling_tests:inventory_test_+sbom_test_`
also passed two generators, zero failures, 428.719 seconds. These focused
results are not a full F1 test/coverage run or F2 convergence.

An additional real scanner probe used the tool-only CycloneDX output with all
packages/advisories, disabled call analysis/resolution, and an owned empty TOML
configuration. It recognized exactly 195 Go and 18 NuGet package identities,
and visibly warned that the validator project has no package URL. It returned
exit 1 with findings against six embedded components:

| Component | Embedded version | Example reported advisory |
|---|---|---|
| Microsoft.NETCore.App.Runtime.win-x64 | 10.0.10 | GHSA-3rxq-g8rj-r2cf |
| System.Security.Cryptography.Pkcs | 10.0.10 | GHSA-2fmv-rv2c-59x7 |
| System.Security.Cryptography.Xml | 10.0.10 | GHSA-7hqp-7c5m-4vq6 |
| golang.org/x/crypto | v0.58.0 | GO-2026-5932 |
| golang.org/x/net | v0.61.0 | GO-2026-6860 |
| Go stdlib | v1.27.0 | GO-2026-6599 |

These are observed dependency-advisory findings, not claims of exploitability
in OpenDSC. Full raw findings remain in the ignored build report during local
validation; no finding was suppressed. Queried fixed ranges include .NET
10.0.13, Go 1.27.2 and x/net 0.62.0, but updating a manifest does not replace
those versions inside an already published executable. Both upstream latest
release endpoints still identify the currently pinned OSV-Scanner v2.7.0 and
CycloneDX CLI v0.33.1. Therefore no verified clean published successor was
available from those endpoints. A clean tooling audit is now blocked on an
explicit patched-build/tool-selection decision, as well as the remaining
full-inventory and independent-resolution work. The pins and acceptance gate
were not weakened to hide this result.

Final adapter/test formatting and staged/unstaged whitespace checks passed.
Owned parser fixtures, validation candidates and scanner-probe configuration
were cleaned; no post-implementation extension hooks were registered.
No SDK was installed and no commit, hosted change, tag or release was made.
The user subsequently selected investigation of reproducible patched source
builds, including locally scoped SDK installation where required. This
authorizes investigation, not promotion of unproven replacement assets or a
change to the audit acceptance policy.

### Patched-source-build investigation

The official `config/tooling.lock` pins remain unchanged. Candidate sources,
SDKs, caches and binaries are isolated under ignored `_build/patched-tools`
and `_build/tools/sdk`; neither SDK was added to the global PATH. Installation
followed observed missing Go/.NET SDK failures. The verified SDK downloads are:

| SDK | Upstream archive | Archive integrity |
|---|---|---|
| Go 1.27.3 | `https://go.dev/dl/go1.27.3.windows-amd64.zip` | SHA256 `f26081f438319757f8a1b46d7d0b2c5ec7583d4038e485e0aa725cfde7885fff` |
| .NET 10.0.403 | `https://builds.dotnet.microsoft.com/dotnet/Sdk/10.0.403/dotnet-sdk-10.0.403-win-x64.zip` | SHA512 `7a114c318fa7f1d9822991b534b2814d0e78386ceda816b371f5141acefe741d87ccb606ede06cadac8f9ac5070e32b708a67bbd1619ff5e5a7858a27874ef48` |

**Validator candidate:** both independent source checkouts resolve to
CycloneDX CLI v0.33.1 commit
`b3cfa4b0edc356dad07e0b6e7ab6da0a94af0246`. The only source-manifest patch
changes `System.Security.Cryptography.Xml` from 10.0.10 to 10.0.14 using
`dotnet add ... package ... --version 10.0.14 --no-restore`. Native restore
selects Pkcs 10.0.14 and the self-contained runtime is explicitly 10.0.14.
The complete generated `packages.lock.json` has SHA256
`0741a694640b4bbfe930653cbc46ceaf7d4a20f4ede0ea5cc663507853521175`;
the intended production restore subsequently passed in locked mode. A native
generated copy of that complete lock is retained in session evidence, not
silently adopted as the project's official tooling lock.

Reproduction uses separate source, output and NuGet-cache directories with:

- Restore: `--runtime win-x64 -p:RuntimeIdentifiers=win-x64
  -p:RuntimeFrameworkVersion=10.0.14 -p:SelfContained=true
  -p:RestorePackagesWithLockFile=true -p:Version=0.33.1`, using only the
  explicit `https://api.nuget.org/v3/index.json` source.
- Publish: `--runtime win-x64 --configuration Release --no-restore
  --self-contained true`, the same runtime/version properties, plus
  `-p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true
  -p:IncludeNativeLibrariesInSingleFile=true -p:Deterministic=true
  -p:ContinuousIntegrationBuild=true -p:RestoreLockedMode=true`.
- Both checkouts retain
  `https://github.com/CycloneDX/cyclonedx-cli.git` as their Git origin. A local
  filesystem origin initially omitted SourceLink and produced a different
  main assembly. Correcting only that checkout's origin restored identical
  SourceLink metadata and byte-identical published executables.
- SDK calls use owned `DOTNET_CLI_HOME`/`NUGET_PACKAGES`,
  `DOTNET_CLI_TELEMETRY_OPTOUT=1` and
  `DOTNET_GENERATE_ASPNET_CERTIFICATE=false`.

Both independently produced Windows binaries have SHA256
`2c99549d82eb5d6f76ffd4460a780e5aeaaa2271ca7f08adc3032bf47cd06a84`.
The candidate accepts a valid BOM (exit 0), rejects an invalid BOM (exit 1),
and passes all 34 upstream `ValidateTests` with zero skipped/failed tests.
The shared embedded parser extracts 19 components, retaining the unsupported
project root. An actual all-packages/all-advisories probe recognizes all 18
supported package identities and returns exit 0 with no findings, including
runtime/Xml/Pkcs 10.0.14. This is a partial Windows candidate result, not a
complete repository audit, a Linux proof or approval to replace official pins.

**Scanner candidate:** source resolves to OSV-Scanner v2.7.0 commit
`bfe2f84abd2f09fe0b83ba7f6dad40d296762f40`. Native Go tooling changes only
the Go directive to 1.27.3 and x/net to v0.62.0, retaining x/crypto v0.58.0.
The patched `go.mod`/`go.sum` SHA256 values are respectively
`36e461103d9f340e74da27911e379f8cf5a38c9e2e31cb226ee0754bc6c35e24`
and `ed024831c6e941b368fb6332f13e679b46b0524a0a360809ccc5886c973c450b`.
The actual Windows import closure contains 1,521 packages and no
`golang.org/x/crypto/openpgp` imports; its OpenPGP implementation uses the
maintained ProtonMail fork. Nevertheless, [GO-2026-5932](https://vuln.go.dev/ID/GO-2026-5932.json)
marks x/crypto from version zero without a fixed version, with the abandoned
OpenPGP package paths as affected imports. Merely upgrading that module cannot
clear this module-level advisory. It must not be hidden with an ignore file,
invented module version, removed inventory component or disabled advisory.

The Windows scanner candidate built successfully with `CGO_ENABLED=0`,
`GOTOOLCHAIN=local`, owned `GOMODCACHE`/`GOCACHE`, `GOMAXPROCS=2`, and
`go build -p 2 -mod=readonly -trimpath`. Linker flags are `-s -w` plus:

- `-X github.com/google/osv-scanner/v2/internal/version.OSVVersion=2.7.0+opendsc.1`
- `-X github.com/google/osv-scanner/v2/cmd/osv-scanner/internal/cmd.commit=bfe2f84abd2f09fe0b83ba7f6dad40d296762f40`
- `-X github.com/google/osv-scanner/v2/cmd/osv-scanner/internal/cmd.date=2026-10-12T00:39:39Z`

Its SHA256 is
`5d024ec9b9f6d6b7527a42cb7b53644fdcdbcc96501f3bd0c63ec4c33ad99572`.
Post-build `go mod verify` succeeds. SDK build metadata records the actual
main version `v2.7.0+dirty`, the expected source revision and modified source;
this is not a published module version. A separate candidate-only inventory
retains that project root without a fictional package URL and inventories all
193 embedded dependency modules plus Go stdlib 1.27.3. The 195-component BOM
passes explicit CycloneDX 1.6 schema validation. The pinned original scanner
recognizes exactly its 194 supported identities, each reconciled against
the candidate inventory, and returns exit 1 with exactly GO-2026-5932 on
x/crypto v0.58.0. The previously observed x/net/stdlib findings are absent.

The candidate scanner itself also recognizes the real affected hackney
fixture (exit 1, including GHSA-vq52-99r9-h5pw) and the patched validator's
18 supported identities (exit 0, no findings). All probes use the owned empty
configuration, all packages/advisories, and disabled call analysis/resolution.
The unsupported project roots remain visible warnings. These tests establish
candidate functionality, not a clean all-source audit or scanner build
reproducibility; the scanner has not had an independent second build.

**Decision gate:** patched builds address the fixable embedded findings but
do not satisfy the existing strict module-level gate. Proceeding requires
either selecting a replacement scanner/tool dependency chain that passes that
gate or explicitly designing an evidence-based package-applicability policy.
The latter is an audit-policy decision, not an already authorized ignore or
acceptance waiver. Linux candidates, full tool-source/SDK/shipping inventory
and complete independent-resolution proof also remain outstanding.
T007-T010 remain unchecked; no official pin, hosted setting or release changed.

### Replacement-auditor feasibility

The user selected replacement-scanner investigation, preserving the strict
module-level gate. A native OTP HTTPS client is the recommended replacement
candidate: it can query the same OSV service without shipping/restoring the Go
scanner's dependency chain. A TLS peer/hostname-verified OTP 29 probe against
the public v1 query endpoint passed four real identity assertions:

| Ecosystem/package/version | Observed result |
|---|---|
| Hex hackney 1.20.1 | Ten advisories, including GHSA-vq52-99r9-h5pw |
| Hex proper 1.5.0 | No advisories |
| NuGet System.Security.Cryptography.Xml 10.0.14 | No advisories |
| Go golang.org/x/crypto v0.58.0 | GO-2026-5932 retained |

This is feasibility evidence, not an installed replacement, a complete
four-group audit or F2 convergence. It proposes no finding suppression or
package-applicability exception. Adoption of first-party API-client code is
pending at that point; [research](research.md#replacement-auditor-investigation-and-approved-adoption)
records the response/pagination/identity/error proof obligations. Official
scanner pins, CLI behavior and completeness barriers are still unchanged.

### Approved native OTP audit-provider implementation

The user explicitly selected the native OTP OSV API implementation. This
supersedes the earlier external-scanner choice and its binary pins, not the
strict no-findings acceptance policy. `config/tooling.lock` now fixes provider
`otp_osv_api`, protocol `v1` and `https://api.osv.dev/v1/query`. The adapter uses
OTP's existing HTTPS/JSON facilities and records provider protocol, source
digest and service in its report; no package or language SDK was added.
The obsolete `--scanner` override is explicitly rejected.

The same native XML reconciliation, canonical graph, official CycloneDX
schema check, exact checked-identity accounting, four-group reporting and
actual complete-inventory barrier remain in place. Queries use canonical
versioned purls without duplicate top-level versions. Every full-record
response/page is validated and exhausted, with bounded requests/body/header
sizes, duplicate JSON/advisory/token guards and no advisory filtering.
Valid package-less Git ranges are retained; actual hackney advisory records
demonstrated why requiring a package object on every affected entry would
incorrectly reject valid OSV data.

`opendsc_osv_tests` first failed for the missing implementation. Native
protocol/transport tests and the real CLI affected/clean/error/report tests
subsequently passed together: two modules, zero failures, 101.974 seconds.
The CLI still finds GHSA-vq52-99r9-h5pw on hackney, ignores ambient advisory
suppression files, accounts for an empty runtime/nonempty tooling fixture,
and replaces reports on handled input/readiness failures. The new tests cover
pagination/interruption, malformed/trailing/duplicate-key JSON, duplicate
advisories, provider-lock drift, HTTP/redirect/refused-connection/deadline
errors and the native body-size limit, rather than a mock process exit.
The final in-memory RSA/SHA-256 TLS fixture also proves an untrusted
certificate is rejected specifically with `unknown_ca`; the protocol
generator passes in 4.288 seconds. Existing option/SBOM regression generators
pass together, two generators and zero failures, 278.844 seconds. These
results are not a full F1 coverage run.
Final combined provider/audit/tool-inventory validation passes all three
modules with zero failures, 106.982 seconds, including the untrusted-CA test.
The actual readiness probe also exposed an error-report encoding defect:
formatted Erlang character lists were becoming JSON integer arrays.
The shared failure helper now emits UTF-8 binaries, and malformed-service and
real CLI error-report tests require nonempty JSON error strings.

The external Go scanner and its 195-component binary closure are no longer
project audit dependencies; its unused binary parser has been removed.
`tools --output` now inventories only the still-pinned validator (19 Windows
components, 18 supported purls), keeping explicit incomplete-release scope.
The original validator still contains reported affected packages; the clean
patched Windows candidate has not replaced it, and Linux/source/SDK
attribution and complete independent-resolution proof remain open.
This replacement does not make T007-T010 or F2 converged.

### Reproducible patched schema-validator acquisition

The user authorized finishing the reproducible validator builds after the
native-provider replacement. The earlier official validator pins are now
superseded by native source-build pins in `config/tooling.lock`.
The assets are named explicitly; no official download URL is assigned a
different binary digest.

Committed inputs are `config/validator-build.config`, the Windows/Linux
native NuGet lock files and `scripts/build_validator.escript`. The exact
source remains b3cfa4b0edc356dad07e0b6e7ab6da0a94af0246, version 0.33.1.
The sole package patch advances System.Security.Cryptography.Xml from
10.0.10 to 10.0.14; runtime 10.0.14 and SDK 10.0.403 are fixed.
The builder verifies the host SDK archive SHA-512 before workspace creation,
extracts it locally, verifies its version, fetches the exact upstream
revision, forces LF source checkouts and uses locked native restore plus
deterministic publish. Each work directory must be new; SDK/source/NuGet
caches are independent. Candidate provenance includes the source patch,
recipe/builder/native-lock digests, SDK archive identity and binary digest.

| Native target | Independently reproduced SHA-256 |
|---|---|
| Windows x64 | `e6383163f991169ca95aac0401c019849aee59d0d5bb0b90aaa8268e143762f3` |
| Linux x64 | `d6787a10464b32c2c6a7d02ce0242b3505c8af6ba05cd91457b6640d9a1b7274` |

Two Windows executions of the durable builder used separate extracted
SDKs, remote source checkouts and empty NuGet caches and produced the exact
Windows hash above. Two native Ubuntu 24.04 WSL builds used separate
checkouts/caches and the verified Linux SDK and produced identical Linux
bytes. Both native validators accepted valid CycloneDX JSON and rejected
the upstream invalid 1.4 example with exit 1. The Linux SDK test run passed
all 34 upstream `ValidateTests`, zero failures. Windows upstream validation
was previously 34/34; the newly normalized binary also passed both direct
schema probes. The production manifest parser reconciled 19 components and
18 supported purls per platform; the production TLS/pagination OSV provider
queried all 36 platform-qualified package identities with zero findings
and no advisory filtering. The validator project root remains explicitly
unsupported by package lookup, not assigned a fictitious NuGet identity.

Important corrections discovered by real execution:

- The first Windows native-port invocation failed with the child status
  for console interruption. Hidden native ports fix it; successful and
  failing child-command propagation are covered.
- A Windows-generated Linux NuGet lock included a Windows runtime context
  and failed native Linux locked restore (NU1004). The Linux lock was
  regenerated by the native SDK and checked by successful locked restores.
  The recipe rejects cross-host targets rather than substituting a lock.
- Historical Windows CRLF builds and Windows-cross-built Linux artifacts
  differ from the final native pins. The durable recipe fixes LF checkout;
  those exploratory hashes are not the current promoted assets.

After downloading the native SDK archive from its exact recipe URL, run
from the repository root, using an unused work path:

```powershell
escript scripts\build_validator.escript --sdk-archive _build\tools\sdk\dotnet-sdk-10.0.403-win-x64.zip --work _build\patched-tools\validator-reviewed-win --runtime win-x64
Get-FileHash _build\patched-tools\validator-reviewed-win\publish\cyclonedx.exe -Algorithm SHA256
```

Compare the resulting hash with the reviewed Windows entry in
`config/tooling.lock` before copying it to
`_build\tools\cyclonedx-win-x64.exe` (or the selected `REBAR_BASE_DIR`).
The builder does not silently install/promote candidates. For native Linux,
use the Linux SDK archive, `linux-x64`, and the corresponding locked
`cyclonedx-linux-x64` destination. Native Linux .NET commands were exercised,
and the Erlang build entrypoint has since been executed there with kerl OTP
29.1.2 and rebar3 3.28.0. Two isolated Linux builds and the Linux validator
source-build were verified. WSL's OSV HTTPS request still fails certificate
chain validation; TLS verification remains enabled. The installed Linux
validator path was also executed successfully under WSL.

Test-first recipe contracts cover invalid/duplicate flags, archive drift
before workspace creation, existing workspace refusal, native-lock digests,
locked restore, deterministic publish, source/version alignment and child
success/failure propagation. Test-first source-build metadata checks cover
missing/malformed source revisions, path-traversing filenames and dishonest
download URLs. Combined recipe/embedded-inventory/native-OSV/CLI-audit
regressions passed four modules with zero failures in 100.306 seconds.
The final recipe/embedded-inventory rerun passed two modules, zero failures,
25.508 seconds. The final recipe contract alone passed in 2.618 seconds.
The existing CLI metadata matrix exceeded its monolithic 240-second test
timeout, both with and without the new source-build cases. Its unchanged
assertions were split into separately bounded lock, package-artifact and
bundle groups; new source-build malformed-lock cases run directly in the
focused parser suite rather than launching more CLI VMs. The final metadata,
options and canonical-SBOM run passed five groups, zero failures, 463.236
seconds. No case or per-command deadline was removed or relaxed.
The final builder also rechecked its recipe/script/native-lock digests before
emitting provenance, disabled persistent build workers, and completed another
fresh Windows build matching the promoted hash exactly.

This is validator acquisition and embedded-package evidence, not completion
of T007-T010. Full tool/source/SDK/shipping attribution, complete graph
integration, two independent complete rebar/cache resolutions and an actual
all-group audit remain required. The actual readiness barrier stays in
place. No F1 full-coverage, hosted setting, PR, tag or release is claimed.

### T007 Linux release-root snapshot (previous slice; modes unchanged)

The shared Linux inspector now adds `release-root-files` to both the partial
`release` diagnostic and explicit release-input `check`/`sbom`/`audit`.
Current membership is eight shipped components and 65 joined components.
The reviewed `otp_release.root_manifest` lists exactly 15 files beneath
`bin`, `config` and `releases`, with aggregate SHA-256
`caeb19aaec85555d12990916fa56ced16e49e669ba0a9b8946c42b3491b6c6db`.
The digest covers sorted relative-path/file-SHA-256/executable-bit records.
Shipped `sys.config` terms and exact `vm.args`/`peers.json` bytes also match
repository inputs independently of the snapshot.

Test-first evidence: the new root contract initially failed because
`release_root/4` did not exist. After implementation, focused Windows
release/options contracts passed two generators with zero failures in
90.124 seconds. Adding independent configuration-input drift/missing checks
passed the Windows release contract with zero failures in 2.003 seconds.
The corresponding Linux release/options run passed two generators with zero
failures in 22.757 seconds. These are focused checks, not broad-suite acceptance.
Contracts cover changed/missing/extra files, unsupported layout, malformed
locks and Linux executable-bit drift. Final root BOM shape and Linux symlink
rejection checks passed the release generator on Windows (4.100 seconds)
and Linux (1.310 seconds), zero failures; both edited Erlang files passed
the pinned formatter check. Root attribution properties and graph edges are
retained without a fictitious purl.

Using the existing kerl OTP 29.1.2 and native build/cache:

```bash
source /home/bertuola/.local/erlang/29.1.2/activate
export PATH=/home/bertuola/.local/erlang/29.1.2/bin:/home/bertuola/.local/bin:/usr/local/bin:/usr/bin:/bin
export ERL_FLAGS="+S 2:2 +A 1"
export REBAR_BASE_DIR=/home/bertuola/.cache/opendsc-f2-resolution-a/build
export REBAR_CACHE_DIR=/home/bertuola/.cache/opendsc-f2-resolution-a/cache
escript scripts/dependencies.escript release \
  --release-dir "$REBAR_BASE_DIR/default/rel/opendsc" \
  --otp-source /home/bertuola/.kerl/archives/OTP-29.1.2.tar.gz \
  --output /home/bertuola/.cache/opendsc-f2-resolution-a/linux-root-release.cdx.json
```

Observed: strict OTP checks, schema validation and post-validation reinspection
passed; the explicitly partial diagnostic was written with eight components.
Actual joined `sbom` generated native XML, reported 65 components (eight shipped),
passed CycloneDX schema validation, then correctly exited 2 without publishing
a complete BOM. It did not claim successful release-SBOM or audit acceptance.
Repeating joined `sbom` against the existing diagnostic output returned the
expected exit 2 after schema validation and preserved its SHA-256 unchanged.
Actual `audit` also returned 2 with `fixture=false`, `outcome=error`,
`checked_packages=[]`, `scanner_status="not completed"` and the real checkout
revision. No advisory scan was reported as completed.

`attribution_scope=reviewed-generated-files` is deliberately limited.
The current configuration executable modes (`8#111`) come from the
Windows-mounted checkout. Independent native-checkout portability and
authenticated relx source-to-output provenance remain open; different bytes
or modes require explicit review/re-pinning, never automatic acceptance.
External native-library/toolchain/source attribution, complete supported
advisory coverage, unavailable corporate CA trust and broad Windows timeout
closure also remain outstanding. T007/T010 stay unchecked; Phase 3 is gated.

### T007 rebar3 executable bundle (previous slice)

The maintainer chose to retain existing release configuration modes and
investigate another foundation gap. The root manifest was not re-pinned.
Non-fixture `check`, `sbom` and `audit` now inspect the actual rebar3 escript
selected from PATH before reconstructing packages or generating native XML.
The reviewed lock pins its full file digest, exact version and ten embedded
application declarations. Windows additionally checks the reviewed launcher
bytes before resolving its sibling escript; it does not guess unknown wrappers.

Windows `C:\Apps\Common\rebar3` and native Linux
`/home/bertuola/.local/bin/rebar3` both have SHA-256
`5a28b1cca082d3b023ec0f5df9d9f9d52557036c6f2a21c1ffa11b93a984dd42`.
The Windows launcher SHA-256 is
`6d0a42579c80d04e92d336b6cfd840e2257239d401084223b52f9ac185abfc1e`.
Embedded versions: bbmustache1.12.2, cf0.3.1, cth_readable1.6.1,
erlware_commons1.8.0, eunit_formatters0.6.0, getopt1.0.2, providers1.9.0,
rebar3.28.0, relx4.10.0 and ssl_verify_fun1.1.6.
These names are escript application identities, not presumed Hex resolutions.

All ten components use source `toolchain:rebar3`,
`integrity_scope=escript-archive`, `attribution_scope=reviewed-escript-bundle`,
build/documentation/test groups and `shipped=false`. Internal application
edges resolve in this distinct source context. Imported OTP names are retained
as `external_otp_applications` properties, not silently lost or claimed as
fully attributed OTP components. Native default/test package-context sets
remain unchanged. Current totals are 67 without release inputs / 75 with them,
including the same eight shipped components.

Test-first evidence: the new contract failed on missing `rebar_inventory/2`
and `rebar_lock/1` before implementation. Synthetic fixtures check executable/
launcher drift, missing input, pin inconsistency, malformed/duplicate metadata,
unresolved declarations and exact internal/external attribution. Actual
Windows/Linux archive and BOM-property checks exercise the installed assets.
The focused Windows rebar/shared-graph/release run passed three generators,
zero failures, 12.713 seconds. The Linux rebar/embedded-validator/release run
passed three generators, zero failures, 110.672 seconds. These are focused
regressions, not full F1/F2 coverage or broad Windows suite acceptance.

After moving executable verification before package reconstruction, the final
Windows run passed four generators (rebar archive, shared graph, CLI errors
and native isolation), zero failures, 287.222 seconds. The final Linux run
passed four generators (rebar archive, CLI errors, embedded integration and
native isolation), zero failures, 278.346 seconds. CLI controls exercised
all three actual commands for changed executable digest, missing rebar lock
and missing toolchain pin: exits 1/2, preserved existing BOM bytes and
`fixture=false` audit error reports with empty checked-package lists.
The restricted-PATH probe retains its existing missing-rebar diagnostic and
finite kerl launcher behavior. Isolated inventory fixtures now copy the
reviewed `.tool-versions`; their Linux cross-context generator passed,
zero failures, 117.909 seconds. All three edited Erlang files passed the
pinned formatter check, and `git diff --check` passed.

Actual Windows `sbom` generated native default/test XML and passed CycloneDX
schema validation, then correctly exited 2 without complete-BOM publication.
Actual Linux joined `sbom` reported 75 components (eight shipped), generated
native XML, passed the same schema check and deliberately exited 2.
No successful all-group audit is claimed.

Reproduce the focused rebar checks from the repository root:

```powershell
$env:ERL_FLAGS='+S 2:2 +A 1'
rebar3 eunit --generator 'opendsc_tool_inventory_tests:rebar_inventory_test_+resolved_graph_test_+rebar_cli_test_'
```

Use the existing kerl activation/native build/cache shown above for Linux.
No runtime/package installation, certificate import or TLS bypass occurred.
Bundle/file and declaration evidence does not authenticate upstream
source-to-binary provenance or independently identify all vendored modules.
Complete build-runtime OTP/native-library/source attribution and supported
advisory coverage remain open. T007/T010 remain unchecked; Phase 3 is gated.

### T007 shipped ELF declaration manifest (current slice)

The native release inspector now examines every regular shipped file for ELF
magic, not only `beam.smp` or ERTS. The reviewed
`otp_release.native_requirements` contains 16 paths: 14 ERTS programs plus
`lib/os_mon-2.12/priv/bin/cpu_sup` and `memsup`. Their absolute interpreter is
`/lib64/ld-linux-x86-64.so.2`; the union of declared libraries is
`libc.so.6`, `libgcc_s.so.1`, `libm.so.6`, `libstdc++.so.6`,
`libtinfo.so.6` and `libz.so.1`.

Inspection reads binary metadata only; it does not execute the programs,
invoke `ldd`, resolve system-library paths or install/download packages.
The parser supports bounded ELF64 little-endian x86-64 executable/shared-object
headers, program segments, interpreter and dynamic string tables. Invalid
ranges, unsupported architectures/static layouts, missing/duplicate metadata,
unterminated strings/dynamic entries and unimplemented search-path/filter/
audit/config loading tags fail explicitly with exit 2. Valid declarations
that differ from the reviewed file/library lock fail with exit 1.
Ordinary non-ELF release files retain the existing exact artifact checks.

Test-first evidence: the new generator failed on missing `elf_requirements/1`
and `release_native_requirements/2` before implementation. Contracts use
inert binary fixtures, cover malformed/duplicate/path-traversing locks,
changed/extra ELF file membership and exact CycloneDX property preservation.
The Linux generator independently compares every one of the 16 installed
programs with `readelf -W -d -l`; `readelf` is a test-only reference and is
not required by the production inventory adapter.

Final focused commands:

```powershell
$env:ERL_FLAGS='+S 2:2 +A 1'
rebar3 eunit --generator 'opendsc_release_inventory_tests:elf_requirements_test_+release_inventory_test_,opendsc_tool_inventory_tests:rebar_inventory_test_+resolved_graph_test_'
```

Use the existing kerl activation/native build/cache shown above on Linux.
Windows passed four generators with zero failures in 12.376 seconds;
Linux passed the same four with zero failures in 16.810 seconds.
Both edited Erlang files passed the pinned formatting check. These are
focused contract/reference regressions, not whole F1/F2 suite/coverage acceptance.

Actual Linux `release` passed strict OTP, schema validation and post-validation
reinspection, writing eight explicitly partial components. Its root carries
`native_requirements_scope=elf-dynamic-declarations`, JSON
`native_requirements_manifest` with exactly 16 path/interpreter/needed records
and digest
`70f6f7a0662cca3f97cbfd8077ae511381876330ad8f0044b072918b6dd6669a`.
Actual joined `sbom` reported 75 components/eight shipped, generated native
XML and passed schema validation, then correctly exited 2; the existing
requested output SHA-256 remained unchanged. Actual `audit` returned 2 with
`fixture=false`, `outcome=error`, `scanner_status="not completed"`,
empty checked-package identities and the real 40-character checkout revision.

The manifest records direct ELF declarations only. It does not identify
distribution packages or source versions/digests, resolve the loader,
prove recursive external-library closure or dynamic `dlopen` dependencies,
or establish exhaustive advisory coverage. No native-library components or
clean-audit results are fabricated. Counts and the configuration root pin/
modes remain unchanged. T007/T010 and the Phase 3 gate remain open.

### T007 recursive native-system attribution (continuous implementation)

The shared inspector now follows the reviewed recursive `DT_NEEDED` closure:
seven loader/library files in five Ubuntu 24.04 amd64 packages. It verifies
unique compatible loader-cache resolution, canonical file/interpreter targets,
ownership, actual SHA-256, installed binary/source versions and architecture.
The five components have qualified Ubuntu Debian purls and are external runtime
dependencies (`shipped=false`); they are not represented as copied release files.
Required-file digests and installed dpkg source associations remain explicitly
scoped, not claimed as authenticated source or `.deb` archive integrity.

The partial Linux release now contains 13 inventory components (eight shipped).
The actual joined graph contains 80 components (eight shipped), with unchanged
native package-context sets. Actual `release` passes schema validation and
post-validation reinspection. Actual joined `sbom` also passes schema validation,
then deliberately exits 2 at the completeness barrier; actual `audit` exits 2
with an error report, not a clean or exhaustive scan. Configuration modes and
the reviewed release-root digest remain unchanged.

Focused native contracts cover cycles; missing, unused and duplicate library
definitions; invalid distro/architecture/path/version inputs; owner/file/declaration/
binary-version/source-version drift; loader environment overrides; and inert
failed, missing or ambiguous loader-cache fixtures. They verify all five components'
graph, shipping classification, epoch-encoded purls and CycloneDX source/file
properties without altering installed libraries, package metadata or loader files.
The Linux tool/release inventory run passes 10 generators in 251.543 seconds;
the same final Windows selection passes 10 generators in 531.588 seconds.
Windows release contracts alone pass three generators in 12.533 seconds.
The expensive recipe CLI cases are now independent bounded generators, each with
four at-most-60-second child commands and a 300-second fixture/test ceiling;
the separately tested resolved graph is no longer redundantly rebuilt inside
the embedded-tool generator. All original negative command/report/output checks
are retained. Broader tooling runs exposed existing aggregate deadline problems
(Windows embedded inventory before the split; Linux tooling inventory); full
tooling/F1/F2 acceptance is not claimed by the focused results.

Remaining native/build evidence is material: the NSS configuration uses
`files systemd` for passwd/group and `files dns` for hosts; optional/dynamic
loading, build-runtime dependencies and launcher host tools are outside the
seven-file closure. The installed runtime's retained `.kerl_config` records
empty CFLAGS/configure options but not effective build/configuration logs;
kerl's original build directory and build record are absent. An isolated
kerl 4.4.0 build from the unchanged, verified cached OTP 29.1.2 archive now
succeeds as `opendsc-f2-43f859e6`. Its configure headers/logs are retained under
the kerl build directory; no runtime installation/replacement or pin/mode
change was made. Original and rebuilt ERTS text/rodata/data differ, as do
debug paths/build IDs. Identical sampled GCC flags/library declarations do not
make these byte-identical or authenticate the original build.

The shared inspector now independently reconciles all 613 shipped OTP application
source, BEAM and include files with the verified source archive. Nine explicit
relocations account for three os_mon files and six generated Diameter headers.
The source manifest/count/scope survives CycloneDX output. Installed/shipped
copies altered together still fail archive comparison; malformed, duplicate,
missing and unused mappings have negative controls. Actual per-application
counts are diameter 114, kernel 231, os_mon 21, sasl 37 and stdlib 210.
The latest source/OSV regression selection passes four generators on Windows
(15.666 seconds) and Linux (15.843 seconds). Actual 80-component joined
CycloneDX schema validation passes, followed by the deliberate exit-2
completeness refusal. T007/T010 and the Phase 3 gate remain open.

**TLS recheck: resolved.** Both curl routes and the actual native OTP provider
now complete verified OSV HTTPS POST requests on Windows and Linux with the
existing CA-store/hostname checks. The production OSV request/pagination functions
also return ten live hackney 1.20.1 advisories including GHSA-vq52-99r9-h5pw.
Controlled self-signed-certificate regressions still emit expected `unknown_ca`
notices; these are negative tests, not failures at the public OSV endpoint.
No verification bypass or CA import was made by this implementation.

Supported-subset probes are explicitly not an exhaustive audit: all 18 actual
NuGet purls return no advisories, while `Ubuntu:24.04` source-version queries
for glibc 2.39-0ubuntu8.9 return seven advisories:
UBUNTU-CVE-2016-20013, UBUNTU-CVE-2026-18374, UBUNTU-CVE-2026-8674,
UBUNTU-CVE-2026-86805, UBUNTU-CVE-2026-89092, UBUNTU-CVE-2026-95818 and
UBUNTU-CVE-2026-97399. Their Ubuntu 24.04 LTS ranges contain `introduced=0`
without a fixed-version event; cached apt metadata exposes no newer libc6
candidate. Other reviewed source packages gcc-14/ncurses/zlib return no
advisories. These findings remain unfiltered. No system package was installed
or updated, and no advisory waiver or unsupported-identity fallback was adopted.

```powershell
rebar3 eunit --module opendsc_tool_inventory_tests,opendsc_release_inventory_tests
```

On Linux, activate the kerl runtime and use the existing native build/cache
environment before running the same focused EUnit module selection. The
inspector also requires host `ldconfig`, `readlink` and `dpkg-query`; these
tools are already installed on the reviewed Ubuntu inspection host.

### T007 installed build OTP closure and renewed TLS proof

The original kerl OTP 29.1.2 installation is unchanged. The shared Linux
inspector now reconciles rebar3's 17 imported OTP roots, transitive ASN.1 and
the release assembly applications: 20 application nodes plus separate ERTS
17.1.1/preloaded trees. `otp_release.build_runtime` pins their exact versions
and prefixed whole-file manifest digests, including native/private assets.
Every node uses the distinct `toolchain:otp:linux-amd64:29.1.2` source context,
build/documentation/test roles and `shipped=false`.

All 1,822 build application source/BEAM/include files independently match the
verified archive. Twelve additional edoc/SNMP relocations supplement the nine
shipped mappings. Missing/duplicate/unused/malformed relocation and application
pins, unknown imported roots and runtime-file drift have negative contracts.
In the joined graph, rebar3 imports acquire real build OTP dependency edges.
The installed ERTS digest remains an integrity association, not proof of the
original native compiler invocation or preloaded-file archive provenance.

The build native extension verifies libcrypto.so.3 SHA-256
`6866ed711dab8927e1bf82bf1cd30e828bdfc34f3cc1e83b1c9eb01ce6c37d9a`
and libssl3t64/source openssl 3.0.13-0ubuntu3.16, including installed state,
architecture, ownership, exact versions and recursive ELF declarations.
The two crypto RUNPATHs require exact reviewed absolute values. Candidate
directories are checked in order; an earlier shadow cannot be bypassed by
selecting the expected ldconfig record. Unreviewed hwcaps directories and
loader environment overrides fail closed. No package was installed or updated.

Actual diagnostic evidence:

- Native `release` schema validation and post-validation reinspection pass,
  writing 35 explicitly partial components to
  `/home/bertuola/.cache/opendsc-f2-resolution-a/linux-build-runtime-release.cdx.json`.
- Independent assertions verify 21 build nodes, 1,822 source associations and
  eight shipped components. OpenSSL is build/documentation/test-only; crypto
  depends on it, but the shipped release-root component does not.
- The actual joined graph has 102 components, eight shipped. Native default/test
  XML reconciliation and complete CycloneDX schema validation pass; SBOM then
  deliberately exits 2 without publishing an incomplete release-ready output.
- A renewed probe of the production native OTP request/pagination functions
  succeeds on both Windows and Linux with peer/hostname verification and the
  existing CA store. proper 1.5.0 returns no advisories; hackney 1.20.1 returns
  ten, including GHSA-vq52-99r9-h5pw. No CA import, TLS override or bypass was used.
  Expected self-signed-certificate negative controls still reject `unknown_ca`.

The focused Linux tool/release/OSV regression run passed 11 generators in
419.870 seconds before the subsequent rebar CLI selector split. The concurrent
Windows run encountered native child startup status `0xC0000142` and exposed
a separate nine-child/180-second aggregate rebar test deadline. Rebar drift,
missing-lock and missing-pin scenarios are now independent bounded generators,
retaining every check/SBOM/audit diagnostic/report/output-preservation assertion.
The Windows rerun is performed without the concurrent Linux workload.

The bounded Windows rerun completed all 12 tool/release generators successfully
within a 488.739-second run; its additional OSV generator failed the exact
`unknown_ca` text assertion despite emitting certificate-rejection notices.
The assertion now retains the actual rejection message if this intermittent
failure recurs; neither TLS policy nor request deadlines were relaxed. The
standalone OSV rerun passed, followed by ten consecutive same-process passes.
Final Windows release/OSV selectors pass four generators in 21.566 seconds.
Linux rebar CLI/release selectors pass six generators in 81.661 seconds after
the split. Final actual native partial schema/graph/reinspection succeeds.
This does not turn the earlier combined Windows failure or the broader tooling
suite into accepted full-suite evidence.

These are not T007/T010 acceptance. Optional crypto provider/NSS loading,
launcher host tools, generated-file provenance/portability and remaining
vendored/SDK source attribution are still open. In particular, inspected crypto
source attempts the installed OpenSSL legacy provider, which is not yet in the
DT_NEEDED-only file manifest. The seven confirmed glibc advisories remain
unfiltered and the actual complete advisory adapter remains gated.

### Independent native assembly and configuration-mode control

Using the unchanged pinned kerl runtime, rebar3 executable, application inputs
and configuration modes, a new native relx assembly succeeded at
`/home/bertuola/.cache/opendsc-f2-resolution-a/generation-43f859e6-build-otp/opendsc`.
All 673 regular release files have identical membership, bytes and full
permission bits to the original release. Production inspection against the
unchanged root/application pins, complete diagnostic schema validation and
post-validation reinspection also succeed. Its 35-component graph has identical
identities, integrity, groups, source/native properties and dependency edges;
only evidence paths differ. The diagnostic is
`/home/bertuola/.cache/opendsc-f2-resolution-a/linux-independent-generation-release.cdx.json`.
This is an independent assembly from the same resolved inputs, not a second
clean application/compiler build or authenticated relx template provenance.

A separate controlled assembly used byte-identical **owned copies** of only
sys.config/vm.args with mode 0644, matching their committed Git modes.
The repository inputs and original release were not modified. Of all 673
output files, exactly `releases/0.1.0/sys.config` and
`releases/0.1.0/vm.args` changed: their bytes match, but modes changed from
0777 to 0644. The unchanged production root pin correctly rejects this assembly
with exit 1, `Release root file digest differs from lock`, without publishing
its proposed diagnostic. Actual repository configuration modes remain 0777.

Consequently, repeat assembly with the approved current modes is proven, but
native Git-style configuration-mode portability is not. The existing instruction
to preserve configuration modes/root pin remains authoritative: no normalization,
automatic re-pin or portability waiver was made. A changed input/output mode
policy requires an explicit maintainer decision before that acceptance gap can
close; other source/native-loading obligations remain separate.

### Current implementation: optional loading, launcher tools and advisory mappings

This checkpoint supersedes the older 35/102-component and eight-file loading
observations above, not their historical test outcomes or provenance limitations.

Production inspection now checks the installed OpenSSL legacy provider, default
OpenSSL configuration hash/canonical path and exact provider-directory membership.
OPENSSL configuration/module/engine overrides fail explicitly. NSS checks its
configuration hash and exactly passwd/group `files systemd`, hosts `files dns`,
then includes libnss_systemd and its recursive libcap dependencies. Unsupported,
duplicate, missing or reordered user/host declarations fail, rather than treating
an arbitrary newly pinned configuration as understood.

The pinned launcher additionally requires 17 reviewed host commands:
`sh`, `readlink`, `dirname`, `basename`, `sed`, `sort`, `head`, `dd`, `od`, `awk`,
`grep`, `cat`, `cut`, `mkdir`, `sleep`, `cp`, `logger`. Canonical PATH/interpreter
resolution, bytes, ownership, installed binary/source versions and recursive ELF
declarations are verified; shadowed commands, including the path resolver, fail.
Command manifests remain separate from library manifests. External packages are
not falsely marked copied/shipped. Ubuntu `sort` links libcrypto, so OpenSSL now
also has runtime role.

The actual native diagnostic now has **57 components/eight shipped**, including
**28 external packages/42 required files**. Graph/schema/post-validation
reinspection succeeds. Without retained validator inputs it composes with the
67-component shared graph to 124 components.

The production audit mapper now supports canonical Hex/NuGet/Go purls and
Ubuntu source name/version queries with `Ubuntu:24.04`. All identities are
validated before the first request. Reports preserve each exact `advisory_query`
and source-qualified `inventory_ref`; repeated purls in different inventory
contexts retain distinct roles/shipping coverage. Missing, duplicate, reordered-
and mismatched-coverage controls preserve fail-closed reporting; response order
itself does not change identities. OTP/tool/project/source identities without a
supported mapping remain errors, never omitted clean results.

Actual production-helper **supported-subset** probes checked 23 Windows identities
without findings and 51 Linux identities with outcome vulnerable. Linux returned
26 matches/25 unique IDs across nine binary packages:

| Binary package(s) | Advisory IDs |
|---|---|
| libc6 | UBUNTU-CVE-2016-20013, UBUNTU-CVE-2026-18374, UBUNTU-CVE-2026-8674, UBUNTU-CVE-2026-86805, UBUNTU-CVE-2026-89092, UBUNTU-CVE-2026-95818, UBUNTU-CVE-2026-97399 |
| libnss-systemd, libsystemd0 | UBUNTU-CVE-2026-40228 (one match per binary identity) |
| libacl1 | UBUNTU-CVE-2026-54369, UBUNTU-CVE-2026-54370 |
| liblz4-1 | UBUNTU-CVE-2025-62813 |
| libpcre2-8-0 | UBUNTU-CVE-2026-103111, UBUNTU-CVE-2026-86145, UBUNTU-CVE-2026-89156, UBUNTU-CVE-2026-89157, UBUNTU-CVE-2026-89158, UBUNTU-CVE-2026-89160, UBUNTU-CVE-2026-89161 |
| coreutils | UBUNTU-CVE-2016-2781 |
| dash | UBUNTU-CVE-2026-102473, UBUNTU-CVE-2026-102474 |
| bsdutils | UBUNTU-CVE-2026-76642, UBUNTU-CVE-2026-78408, UBUNTU-CVE-2026-78409, UBUNTU-CVE-2026-78410 |

The complete unfiltered helper report is retained at
`/home/bertuola/.cache/opendsc-f2-resolution-a/linux-supported-adapter-probe.json`;
the Windows report is `_build/windows-supported-adapter-probe.json`.
Both explicitly set `complete_inventory=false` and
`scope=supported-subset-implementation-probe`. These are implementation probes,
not complete CLI audit acceptance. No advisory was suppressed and no existing
OS-package/runtime/asset pin was updated. Public OTP-provider TLS remains
verified; expected local self-signed `unknown_ca` controls are not service failures.

### Retained native validator source/SDK graph

Paired `--validator-work`/`--sdk-archive` inputs now inspect retained native
builder outputs rather than merely copying recipe properties. The current
recipe/native lock, builder, published asset and receipt must agree exactly.
Git replacements are disabled; all 202 tracked source files match the pinned
commit, except the sole reviewed XML-package patch. Other tracked changes,
untracked inputs outside generated bin/obj directories, malformed paths,
SDK drift and stale/contradictory receipts fail.

Both platforms produce source-manifest SHA-256
`dc76f2d00ca42439c9cadc23e1ed69d35ead420148c07407db232bc8e461fc1d`.
SDK archives are streamed in bounded chunks and match the original recipe
SHA-512 pins. Their independently measured SHA-256 values are:

| Platform | SDK 10.0.403 archive SHA-256 |
|---|---|
| Windows x64 | `f398979a9cac2dba760771c4e01f16e431dcd6bcfb2213e3e8f5b3d354095cc0` |
| Linux x64 | `cd7224fe8e8ba57c15f1601439ff8785a1a72b54ae5c89dd5302a32dcfbddf18` |

A new native Linux execution of the unchanged durable builder, in
`/home/bertuola/.cache/opendsc-f2-resolution-a/validator-recipe-current-linux`,
used a fresh local SDK extraction, upstream checkout and NuGet cache and
reproduced the unchanged promoted Linux hash
`d6787a10464b32c2c6a7d02ce0242b3505c8af6ba05cd91457b6640d9a1b7274`.
The retained current Windows build also passes. An older Windows receipt with
a different builder digest correctly failed with exit 1; it was not waived.

For the retained current Windows build:

```powershell
escript scripts\dependencies.escript tools --validator-work _build\patched-tools\validator-recipe-final-win --sdk-archive _build\tools\sdk\dotnet-sdk-10.0.403-win-x64.zip --output _build\tools\validator-reviewed-build-inputs.cdx.json
```

For a retained **native Linux** build, after setting the corresponding paths:

```bash
escript scripts/dependencies.escript tools \
  --validator-work "$VALIDATOR_WORK" --sdk-archive "$SDK_ARCHIVE" \
  --output "$REBAR_BASE_DIR/validator-reviewed-build-inputs.cdx.json"
```

Each actual tool diagnostic has **21 components**, passes schema and
post-validation reinspection, and remains `complete-release=false`. The validator
root has edges to two new build-only/nonshipped nodes: patched tracked source
and verified SDK distribution archive. Source properties retain Git-declared
modes, not a claim about Windows executable-bit portability.
`build_receipt_scope=local-receipt-consistency-not-attestation` is explicit.
The archive/receipt association does not establish extracted SDK package
classification, generated bin/obj inputs or authenticated compilation.

The actual joined Linux graph with both release and retained validator inputs
has **126 components/eight shipped**. Native XML reconciliation and full
CycloneDX schema validation succeed, then the unchanged completeness barrier
returns exit 2 without publishing the proposed complete SBOM. The corresponding
actual audit returns exit 2/error and claims no checked packages. Its report is
`/home/bertuola/.cache/opendsc-f2-resolution-a/linux-current-incomplete-audit.json`.

The release/OSV/CLI-audit/full tool-source selectors pass **15 generators,
zero failures on each platform**: Windows 492.943 seconds and native Linux
221.683 seconds. After tightening malformed-versus-drift receipt validation,
revision-qualified input identities and interpreter properties, the final
source/release selectors pass four generators on each platform (Windows
49.404 seconds, Linux 34.947 seconds). Both actual 21-component retained-input
diagnostics and the native 57/126-component diagnostic/joined path were rerun
successfully against these final changes; complete publication remains refused.
Test-first controls cover source/patch/untracked injection, SDK/asset/receipt
drift, graph edges/output properties, paired/fixture options, native command
membership/shadowing and scoped NSS/backend loading.
Targeted pinned formatting and CRLF-aware staged/unstaged whitespace checks
pass. The ordinary staged whitespace check treats CR bytes in the pre-existing
byte-pinned recipe inputs as trailing whitespace; those files were not normalized
or re-pinned. No extension hook file is present. The invocation-owned probe
script was removed; its scoped evidence reports and native build work remain.

T007/T010 remain unchecked. Acceptance blockers still include the preserved
0777-versus-Git-0644 configuration-mode policy, original compiler/template
provenance, remaining vendored/SDK/build-source identities, supported advisory
mapping for every identity and the now-expanded vulnerable Ubuntu baseline.
The pinned launcher's absent ERTS lib directory and potentially empty
LD_LIBRARY_PATH segment also need an explicit runtime search-policy resolution;
inspection-host PATH/cache verification is not deployment enforcement.
No existing root/configuration mode/pin was changed, no waiver was introduced,
and Phase 3 was not started.

## 1. Validate local quality gates

From the repository root in PowerShell:

```powershell
escript scripts\check_otp.escript
rebar3 fmt --check
rebar3 compile
rebar3 xref
rebar3 dialyzer
escript scripts\dependencies.escript check
escript scripts\dependencies.escript audit
```

Every command must succeed on the valid baseline. Inspect the audit report to confirm runtime, build, documentation, test, transitive, and bundled-tool coverage; the currently empty runtime lock must not skip the audit.

Use the targeted new suites first:

```powershell
rebar3 ct --suite test\opendsc_docs_SUITE.erl,test\opendsc_fuzz_SUITE.erl
rebar3 eunit --module opendsc_tooling_tests
```

Then run the required combined validation once from a fresh coverage directory:

```powershell
rebar3 eunit --cover
rebar3 ct --cover
rebar3 cover
rebar3 cover --min_coverage=80
```

Do not delete broad `_build` trees to obtain freshness. Use a new resolved build directory via `REBAR_BASE_DIR` for a clean evidence run, or remove only the explicitly inspected coverage-export files before running both suites. Verify all handwritten application modules were instrumented and both new exports are present before accepting the percentage.

Expected: all original F1 cases plus documentation and bounded generated-input suites pass; combined coverage is at least 80%. A separate controlled coverage fixture with four covered and one uncovered executable lines must pass exactly 80%; a fixture below it must fail. Report executable counts as well as display percentage.

## 2. Verify documentation and catalogue

```powershell
escript scripts\gen_catalogues.escript
escript scripts\gen_catalogues.escript --check
escript scripts\check_readme.escript
git --no-pager diff --exit-code -- docs\operations\log-events.md
rebar3 ex_doc --ex_doc scripts\ex_doc_strict.escript
```

Expected:

- Existing event definitions, levels, common context, null handling, and privacy assertions remain unchanged.
- Every handwritten public module/API entry and configuration parameter is documented.
- Native doctests run both module documentation and Markdown files.
- Future pages identify their completing feature; delivered F1 behavior is substantive.
- Documentation output exists under `doc`, is ignored by Git, and includes every configured extra.
- A controlled unresolved documentation reference causes the strict ExDoc invocation to fail, not merely print a warning.

For an unknown event/catalogue check failure, compare the [data model](data-model.md) and source definitions; do not manually edit generated output as a substitute for fixing the source.

## 3. Prove reproducible tooling and identifier checks

Resolve from two separate clean build/cache directories using the same reviewed locks. Compare the normalized package graphs, versions, package integrity, and bundled ExDoc asset metadata. A changed plugin-transitive version or asset digest must be rejected.

Inject a realm value into a production signature expecting a host identity, and a peer-id confusion where applicable. Static analysis must fail. Generic fixture-only nominal declarations do not establish that production maps retain the types.

Run each generated-input property to its configured count: at least 1,000 peer-file cases and 100 admission cases per IPv4/IPv6 family. Inject a regression in each boundary and replay the recorded minimized counterexample with the suite's documented replay helper. Confirm unrelated peers and application/logger cleanup remain correct.

## 4. Capture N1-N12 negative evidence

Use the exact [specification matrix](spec.md#acceptance-evidence-matrix). Exercise every subcase, including all four bad-call categories, both module/Markdown example locations, both input boundaries, and advisory-service/unsupported-inventory errors.

For each demonstration record:

1. Source revision, exact toolchain, and isolated fixture/worktree location.
2. Controlled defect and expected failing command/check.
3. Observed exit status, diagnostic, and report/artifact link.
4. Restoration of valid inputs and a passing focused rerun.

Do not leave intentionally broken production files, real secrets, vulnerable executable dependencies, or untracked catalogue artifacts behind.

Open one real smoke-test PR with at least one controlled failure, record its failed required check and blocked merge state, then close it unmerged. Fork approval, missing checks, or an audit service outage must not appear as green CI.

## 5. Verify repository setup and hosted CI

Implementation/maintainer steps, not operations performed during planning:

1. Inspect the hosted default branch and establish `main` from the accepted history if still named `master`; update references and workflow filters together.
2. Run the F2 branch checks once to register the stable check identities.
3. Apply protection: PR-only, the exact required checks from the automation contract, up-to-date branches, zero approvals initially, force-push/deletion denied, no routine administrator bypass; allow all merge methods.
4. Enable GitHub private vulnerability reporting and inspect its private submission route.
5. Confirm the F2 PR is green on the exact pin and separately reports latest-29 compatibility.
6. Advance a disposable base/PR pair to demonstrate stale-branch blocking and fresh-check requirements. Verify direct/force/deletion rejection safely on a disposable equivalently protected branch or through confirmed pre-mutation rejection.
7. Verify an update proposal is deduplicated and requires normal review/checks; approve automation-created workflow runs where GitHub requires it.

Record applied settings and observed behavior, including the first actual hosted run URLs. Do not claim a local branch policy file proves hosted enforcement.

## 6. Verify Pages

After accepted main validation:

- Confirm the gated deployment job succeeds and the public site serves API and guides.
- Compare its embedded revision with the accepted main commit.
- Check all required extras and internal links, and verify a delayed older run cannot overwrite the newer site.
- Confirm failed/cancelled validation or deployment does not claim successful publication.

## 7. Release v0.1.0

Only after accepted F2 is on protected main, a maintainer may create/push `v0.1.0` according to the agreed release procedure. This guide deliberately does not tag the current working tree automatically.

Expected release workflow:

1. Verify SemVer, application/release metadata, main reachability, and exact-baseline validation for the tag revision.
2. Generate native application/test BOM intermediates and the reconciled complete inventory.
3. Validate JSON schema/graph/component completeness, package identities, group attribution, and shipped/development separation.
4. Attach the CycloneDX asset and toolchain source-inventory references to the matching release.
5. Publish only after successful required verification and asset attachment.

Download and inspect the attached asset; compare it with the tag's reviewed manifests and actual shipped release. A valid JSON document with missing build/test/tooling packages does not pass.

## Acceptance evidence record

At implementation time, append measured results here, not unchecked success claims:

| Evidence | Required observation |
|---|---|
| Local/hosted baseline | Tool versions, command results, complete module counts, aggregate coverage |
| Negative matrix | Every N1-N12 subcase and restoration |
| F2 PR/main | Exact revision and required check URLs |
| Governance | Root policies, six ADRs, applied settings and private reporting |
| Red smoke PR | Failed required check, blocked merge, closed unmerged |
| Update proposal | Version/graph change, deduplication, normal PR validation |
| Pages | Successful run, live URL, exact published revision |
| v0.1.0 | Tag revision, release URL, downloaded inventory reconciliation |
| F1 waiver | T051 remains explicitly waived, never relabeled passed |

Post-tag evidence is committed through a follow-up PR; do not move/rewrite the release tag to include it.

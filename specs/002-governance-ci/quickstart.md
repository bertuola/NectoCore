# F2 Validation Quickstart

This is the planned acceptance guide, not a record that F2 has passed. New scripts/workflows below are implemented by subsequent tasks.

**Current F1 status (2026-11-09):** F1 T051 is complete. Linux shell and plain-release validation passed on OTP 29.1.2, with focused Common Test passing 5/5. Because the production history path was inaccessible, the shell/release checks used a temporary `config/sys.config` changing only the F5 history path; this is local acceptance evidence, not production-deployment acceptance. Earlier dated notes below that call T051 waived describe the status at that time. See the [F1 acceptance record](../001-peer-connectivity/quickstart.md).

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
| F1 T051 at baseline (2026-11-02) | Shell checks were explicitly waived at baseline; T051 was later completed as recorded above |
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

- Added [native API contracts](../../test/governance/opendsc_doctest_tests.erl) and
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

### T013 isolated compiler and xref regressions

- Added isolated fixtures for a compiler warning promoted to failure and for
  OTP 29 diagnostics covering deprecated `catch`, exported subexpression
  variables, obsolete `and`/`or`, alias-pattern matches, and the obsolete
  `list/1` guard test. The test asserts each exact `erl_lint` diagnostic so a
  syntax error or unrelated warning cannot satisfy the regression.
- The boolean-operator fixture enables OTP 29's `warn_obsolete_bool_op`
  option explicitly; deprecated-catch, subexpression, alias-pattern, and
  obsolete-guard fixtures are rejected with `warnings_as_errors`.
- Two separately compiled fixture applications prove the configured native
  xref analyses detect undefined, deprecated, unsafe, and undocumented calls.
  The fixture source uses OTP's accepted `-unsafe`/`-deprecated` metadata
  shapes and keeps the cross-application calls explicit.
- On Windows with the pinned Erlang/OTP 29.1.2 toolchain:
  `rebar3 eunit --module=opendsc_quality_tests` passed (one generator, zero
  failures); `rebar3 fmt --check test/opendsc_quality_tests.erl` passed and
  `git diff --check` reported no whitespace errors.
- This completes T013's isolated regression-test task, not T018's native
  project-wide quality configuration, CI integration, the complete N1/N2
  acceptance evidence, or F2 acceptance. T014/T015 and T007/T010 remain open.

### N10 controlled formatter defect (2026-11-05)

At source revision `329f1b594a724627856d58c4a77ceda527ae81c1` on the dirty
F2 worktree, added `formatter_bad.erl.src` and an EUnit control that verifies
the pinned erlfmt API produces different bytes for the intentionally
misformatted source. `rebar3 eunit --module opendsc_quality_tests` passed both
quality generators (2 tests, 0 failures) with pinned OTP 29.1.2.

The actual required CLI was also exercised against an invocation-owned copy
at `_build\quality-regressions\formatter-cli-probe-1a82bdddec8c44e5befb921e2c0105ec\formatter_bad.erl`:
`rebar3 fmt --check <file>` rejected it with exit 1 and the code-style
diagnostic; `rebar3 fmt --write <file>` restored the copy, and a second
`--check` passed with exit 0. The scoped temporary file and directory were
removed. This supplies the local N10 negative-control evidence; it does not
complete the separate formatting-history PR/hash tasks T016-T017 or the full
N1-N12 reconciliation T068.

The full repository `rebar3 fmt --check` was also run without writing files.
It still fails on `test/opendsc_validator_build_tests.erl`,
`test/opendsc_test_peer.erl`, `test/opendsc_log_tests.erl`,
`test/opendsc_peer_SUITE.erl`, `test/opendsc_doctest_tests.erl`,
`test/opendsc_config_tests.erl`, `test/opendsc_capture_handler.erl`, and
`test/opendsc_compat_SUITE.erl`; the changed quality test itself passes its
focused formatter check. These files were not reformatted in this worktree:
T016 requires an isolated formatting-only history unit, and no commit or PR is
authorized. T016 remains open.

### T014 coverage threshold and freshness contracts

- Added synthetic coverage snapshots for exactly four of five executable
  lines, three of five lines, missing EUnit/CT exports, and a module absent
  from instrumentation despite the remaining fixture measuring 100%.
- The coverage checker accepts 80% exactly, rejects 60%, and fails closed on
  either missing suite export or required handwritten-module instrumentation.
  `begin` removes only the two known suite-export files before recording the
  run marker, so freshness does not depend on one-second file timestamp
  resolution. Production-mode checks prove missing EUnit/CT exports are
  rejected, including when old export files existed before `begin`.
- `rebar3 eunit --module=opendsc_coverage_tests` passed (one generator, zero
  failures) on Windows with OTP 29.1.2. The checker uses only the fresh
  `eunit.coverdata` and `ct.coverdata` files after `begin`, imports both into
  one Cover database, checks every source module except configured generated
  dictionaries, and compares integer line counts without rounded thresholds.
- A bounded full `rebar3 eunit --cover` attempt ran for 600 seconds and was
  stopped before its final report; the partial output contained an EUnit
  failure marker but no completed failure detail. `rebar3 ct --cover` and the
  aggregate were not run in that attempt. No complete-suite or aggregate
  result is claimed, and the partial export is not acceptance evidence.
- This completes T014's isolated coverage contracts only. Actual combined
  suite coverage, T020's complete coverage-gate integration and T007/T010 remain
  open; no result from the interrupted run was accepted as current coverage.

### T015 production-path nominal identifier confusion

- Added distinct opaque host, realm, and peer-id types while preserving their
  runtime binary representation. Validated bootstrap and peer maps carry the
  types; service/supervisor startup and registry admission signatures consume
  them. The Diameter callback's host/realm adapters preserve observed bytes,
  and typed case-folding helpers retain the existing case-insensitive match.
- `test/opendsc_identifier_tests.erl` compiles a mutation fixture against the
  real `opendsc_registry:admit/3` and `opendsc_config:identity_host/1`
  signatures. It requires Dialyzer contract diagnostics for realm-as-host and
  peer-id-as-host; no session identifier exists in the current F1 source.
- On Windows with OTP 29.1.2, `rebar3 compile`, `rebar3 dialyzer`,
  `rebar3 eunit --module=opendsc_config_tests`,
  `rebar3 eunit --module=opendsc_registry_tests`, and
  `rebar3 eunit --module=opendsc_identifier_tests` passed. The focused
  identifier suite requires the matching default Dialyzer PLT and passed with
  two expected negative contract diagnostics. Formatting checks passed for
  the changed Erlang sources and `git diff --check` reported no whitespace
  errors.
- This closes T015's regression contract only; T019 propagation and evidence
  are recorded below. No static-analysis CI or overall F2 acceptance is claimed.

### T019 nominal types through production consumers

- Exported opaque `host()`, `realm()`, and `peer_id()` types alongside explicit
  bootstrap configuration, decoded peer, and registry identifier-context map
  types. `opendsc_service`, `opendsc_sup`, `opendsc_registry`,
  `opendsc_app`, and `opendsc_diameter_cb` now carry those types through the
  actual startup and admission APIs. The source contains no session identifier,
  so no session-id type or runtime identifier was introduced.
- The Diameter adapters retain observed bytes; case-folding is typed
  separately for hosts and realms. Existing validation/admission order and
  runtime representations remain unchanged.
- On Windows with OTP 29.1.2, `rebar3 compile` and `rebar3 dialyzer` passed.
  Focused configuration and registry EUnit suites passed 11 and 23 tests;
  the identifier mutation suite passed and observed both expected negative
  Dialyzer contract warnings. The docs/EEP-48 Common Test suite passed all
  eight cases after documenting the new exports and refreshing the existing
  README example line inventory.
- The T019 implementation and local type-propagation evidence are ready, but
  its checkbox remains open to honor the task graph: T019 follows T018, which
  follows the isolated formatting/history prerequisite T017. No formatting PR
  or merge was authorized. T018's native analysis configuration, CI
  integration, full F1 regression/coverage, and T007/T010 remain separate open
  acceptance gates.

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
Shipped `sys.config` terms and exact `vm.args`/`diameter.json` bytes also match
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

Source-identity follow-up (2026-11-03): the lock now records
`https://github.com/erlang/rebar3.git`, release ref `3.28.0`, and peeled commit
`183065cc3f7ec5a9d9d4936f7e1df6246178df40`, resolved from the upstream tag.
Every rebar bundle component emits that repository/revision alongside its
independently verified escript digest. The explicit scope is
`reviewed-escript-bundle-and-source-tag-association-not-build-attestation`;
this associates the release with its upstream source tag but does not prove
the binary was built from that commit. Contract cases reject missing/malformed
source revisions, a mismatched tag, or another repository.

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

Source-identity follow-up (2026-11-03): `otp_release` now records the upstream
`https://github.com/erlang/otp.git` tag `OTP-29.1.2` and peeled commit
`d199a49a01a2079afb6f2c5c9ae047cd4555e68d`, resolved from the upstream tag.
Release and build OTP component properties carry that source repository and
revision in addition to the verified source-archive SHA-256. Lock validation
requires the repository, version-matched tag and full commit identity; negative
contracts reject an alternate repository, mismatched tag and malformed
revision. This is a source-tag/archive identity association, not proof that the
installed binaries or ERTS were compiled from that commit.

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

### OTP source-identity release-graph verification (2026-11-03)

The cached `OTP-29.1.2.tar.gz` archive was rehashed to
`c79966661e35fe4aff8ec003db63682e3b33b10b672220d51bf93c0a9244b049`, matching
the existing tooling lock. After regenerating the Linux release with the
current pinned build hook, the actual `dependencies.escript release` diagnostic
passed CycloneDX schema validation and wrote a 57-component partial inventory
to `/tmp/opendsc-f2-release-source-association.cdx.json` (SHA-256
`0cdf29a16f13c96509ccb3a9fcb3c0e29637c446c407336a2b169d25d9616825`).
Post-validation inspection confirmed the locked OTP source repository and
revision on the emitted ERTS and OTP application components. The diagnostic
explicitly reports `complete-release=false`; this verifies property
propagation through the actual release graph only, not a complete inventory or
build attestation. The focused Linux
`rebar3 eunit --module opendsc_release_inventory_tests` run passed four tests.

A separate controlled assembly used byte-identical **owned copies** of only
sys.config/vm.args with mode 0644, matching their committed Git modes.
The repository inputs and original release were not modified. Of all 673
output files, exactly `releases/0.1.0/sys.config` and
`releases/0.1.0/vm.args` changed: their bytes match, but modes changed from
0777 to 0644. The unchanged production root pin correctly rejects this assembly
with exit 1, `Release root file digest differs from lock`, without publishing
its proposed diagnostic. Actual repository configuration modes remain 0777.

At that point in the investigation, native Git-style configuration-mode
portability was unproven and the then-current instruction to preserve modes
prevented a normalization or re-pin. The later explicit policy approvals below
supersede that historical state; other source/native-loading obligations remain
separate.

The maintainer subsequently approved normalizing generated release
`sys.config` and `vm.args` files to mode `0644`, matching their tracked Git
modes, and updating the reviewed root manifest only after validation. A Linux
post-release hook now invokes `scripts/normalize_release_modes.sh` against the
generated release directory. It rejects missing or symlinked version/config
paths, verifies the resulting mode and unchanged SHA-256 for each file, and
does not modify repository inputs or other release files. The focused Linux
contract test checks byte preservation, untouched peer-file mode, acceptance
by the release-root inventory, and rejection of subsequent mode drift. The
maintainer also chose to remove the launcher's loader-path override and require
the locked system loader paths and absolute RUNPATHs. A fresh release contained
`export LD_LIBRARY_PATH="$ERTS_DIR/lib:$LD_LIBRARY_PATH"` although
`$ERTS_DIR/lib` is absent; an empty inherited value leaves a trailing empty
component, which the dynamic loader treats as the current directory. The same
post-release hook replaces the exact relx-generated assignment in both
`bin/opendsc` and `bin/opendsc-<version>` with `unset LD_LIBRARY_PATH`. It
preserves launcher modes and fails closed if either expected launcher or the
reviewed template line is missing or changed. After replacement it rejects
any other `LD_LIBRARY_PATH` reference; the focused contract verifies an
additional unreviewed assignment is rejected without modifying the launcher.

That validation is now complete for the recovered Ubuntu 24.04/OTP 29.1.2
release inputs. A native-filesystem Linux build with pinned rebar3 3.28.0 ran
the configured `release` post-hook, which set both generated files to 0644
without changing their SHA-256 values, and cleared inherited `LD_LIBRARY_PATH`
in both launchers. The focused Linux release-inventory EUnit selection passes
(4 tests, 0 failures); it proves byte preservation, untouched peer-file mode,
launcher-mode preservation, inventory acceptance, and rejection of later
executable-bit drift. The normalized root retains the same 15 reviewed files
and hashes to
`de1191ae560522df7b864e6c09c230c51bd8b5b0eb8b9095996ffc595eb3956d`.
After updating only that root digest in `config/tooling.lock`, the actual
native release diagnostic passes pinned source/release reconciliation and
CycloneDX schema validation (57 components). This remains a partial release
diagnostic, not full T007/T010 acceptance or a clean audit.
The subsequent production `check` still reconciles 124 components (8 shipped),
writes the native runtime/test SBOM intermediates, then exits 2 at the existing
completeness barrier. The mode and launcher-policy changes did not weaken or
bypass readiness.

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

The maintainer selected the fail-closed resolution for the seven glibc findings:
keep T010 unresolved until Ubuntu/OSV publishes authoritative fixes. For
`Ubuntu:24.04:LTS` source package `glibc` version `2.39-0ubuntu8.9` (binary
`libc6`), all seven OSV records list the pinned version as affected, with
`introduced=0` and no fixed-version event. A read-only `apt-cache policy`
check on 2026-11-03 reports the installed and candidate `libc6` versions both
as `2.39-0ubuntu8.9`; no package update is justified by available metadata.
Do not change the pin, suppress the findings, or claim a clean audit on this
basis. The other observed findings remain visible as well. This resolution
does not close the complete-inventory or all-group audit gates.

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

T007/T010 remain unchecked. The approved generated-configuration mode policy
and loader search policy are implemented and validated against a fresh native
pinned release; the reviewed root digest now reflects those generated bytes
and executable bits. Other acceptance blockers include original
compiler/template provenance, remaining vendored/SDK/build-source identities,
supported advisory mapping for every identity and the now-expanded vulnerable
Ubuntu baseline. T007/T010 remain incomplete; no advisories were suppressed,
and Phase 3 was not started.

## Recovery checkout validation (2026-11-03)

The recovered F2 tree was checked on the Windows host with pinned OTP
29.1.2/rebar3 3.28.0. `scripts/check_otp.escript` and `rebar3 compile`
passed. The focused strict ExDoc wrapper, native doctest API, native OSV
protocol, and validator source-attribution EUnit generators each passed
individually (one generator, zero failures); the validator recipe/lock
generator is independently runnable and also passed. These checks do not
establish the full F2 suite or audit acceptance.

The locked Windows .NET SDK 10.0.403 archive was downloaded from the recipe URL
to the ignored SDK cache and matched its declared SHA-512
`7a114c318fa7f1d9822991b534b2814d0e78386ceda816b371f5141acefe741d87ccb606ede06cadac8f9ac5070e32b708a67bbd1619ff5e5a7858a27874ef48`.
The documented `scripts/build_validator.escript` built the pinned source
revision with the locked Windows NuGet dependencies in a fresh work directory.
Its candidate matched the unchanged Windows asset SHA-256
`e6383163f991169ca95aac0401c019849aee59d0d5bb0b90aaa8268e143762f3` before
being copied to the ignored `_build/tools` cache. The actual
`dependencies.escript tools --validator-work ... --sdk-archive ...` diagnostic
then passed schema validation with 21 components, including source and SDK
inputs; it explicitly remains `complete-release=false`.

With that asset present, actual embedded-tool inventory, audit-contract,
native rebar SBOM inventory, rebar CLI boundary, and validator-recipe CLI
generators each passed (one generator, zero failures). Release inventory, ELF
declaration, native closure/NSS, and resolved-graph generators also passed
individually. The production `dependencies.escript check` was rerun both with
and without the retained validator work/SDK arguments; both invocations
generated the native default/test SBOM XML intermediates, then correctly failed
closed with exit 2 at the complete release/tool-inventory and source-provenance
barrier. This is not a complete SBOM or successful audit. T007/T010 remain
open for the full release/native/toolchain/source inventory and all-group
supported advisory coverage described above; known Ubuntu findings and
unsupported source identities remain unfiltered.

Recovery exposed a byte-level inconsistency in the Linux validator NuGet lock:
the file contained CRLF bytes while `config/validator-build.config` pins its
SHA-256 over LF bytes. The line endings were restored without changing the
declared digest; the Linux lock now hashes to
`b6dfb02ac2ad9a247417981f4239cbc081c89788455ca00e143aa358ba84a825`. The
Windows lock bytes were preserved. The rebar CLI contract fixture was also
made independent of the checkout's worktree `.git` pointer, explicit about
GitHub-compatible SHA-1 revisions, and safe to clean on Windows with read-only
Git object files.

`rebar3 fmt --check` remains failing on unformatted handwritten F1/F2 sources
and tests. Formatter adoption and its isolated history step remain open under
T016/T017; no formatting rewrite or PR was performed. T007/T010 and subsequent
F2 phases remain open.

### Validator generated build-output attribution (2026-11-03)

The formatted pinned Windows validator builder was rerun from the locked SDK
archive, source revision, recipe and NuGet lock. Its candidate still matches
the existing asset SHA-256
`e6383163f991169ca95aac0401c019849aee59d0d5bb0b90aaa8268e143762f3`, and
the receipt's builder digest matches the checked-in builder. The receipt now
records a sorted path/SHA-256 manifest for all regular files under the
validator project's top-level `bin` and `obj` output directories: 248 files,
97,900,748 bytes total (largest file 16,033,616 bytes).

The actual `tools --validator-work ... --sdk-archive ...` diagnostic validated
a 21-component CycloneDX output. Its source component carries the full
generated-file manifest, count, and explicit
`retained-receipt-file-consistency-not-attested-build-provenance` scope.
Focused EUnit coverage verifies these properties are serialized and rejects
malformed manifests, changed or additional generated files, and untracked
source paths outside the top-level generated directories. An actual generated
file mutation made the diagnostic exit 1 with a receipt-drift error; the file
was restored and its original SHA-256 rechecked.

This closes local generated-file receipt consistency only; it does not
authenticate compilation or establish complete release/toolchain provenance.
The production `check` generated both native SBOM XML intermediates and still
exited 2 at the complete release/native/shipping/toolchain/source evidence
barrier. No complete inventory or clean audit is claimed; T007 and T010 remain
open.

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
escript scripts\check_coverage.escript begin
rebar3 eunit --cover
rebar3 ct --cover
escript scripts\check_coverage.escript check
rebar3 cover
rebar3 cover --min_coverage=80
```

Do not delete broad `_build` trees to obtain freshness. Use a new resolved
build directory via `REBAR_BASE_DIR` for a clean evidence run, or let the
`begin` command remove only the explicitly named EUnit and Common Test
coverage exports before running both suites. Verify all handwritten
application modules were instrumented and both new exports are present before
accepting the percentage.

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

Local validation is `rebar3 ex_doc --ex_doc
scripts/ex_doc_strict.escript`, followed by checking `doc/index.html` and the
generated API/guide navigation. The main-branch quality job captures the exact
fresh coverage-check output and embeds it with `GITHUB_SHA` in
`doc/build-metadata.txt`; the artifact jobs reject a missing/malformed summary,
revision mismatch, or site without `index.html`. Do not construct accepted
metadata from stale local coverage or a dirty/unaccepted revision.

The workflow implementation now restricts Pages packaging/deployment to a
`push` on `main` after successful `F2 / quality-pinned` and `F2 / dependencies`
jobs. PR runs remain read-only; only `pages-deploy` has `pages: write` and
`id-token: write`, and it is bound to the `github-pages` environment. The
10-minute deployment job is serialized and compares the artifact SHA to the
current remote `main` immediately before invoking the deploy action. Artifact
creation, metadata checks, stale-revision rejection, and deployment have no
success fallbacks.

**Hosted setup and acceptance remain outstanding:** an administrator must
select GitHub Actions as the Pages source, configure the `github-pages`
environment to allow `main` and apply its protections, then inspect an actual
successful run and live site. Verify API/guides, exact published revision and
coverage summary, stale-run rejection, and visible failures. No hosted
configuration, run, artifact, or live-site inspection has been performed here;
record their URLs and observations in this section only after they exist.
These hosted observations are T074 evidence, not inferred from local workflow
files or an ExDoc build.

Local implementation validation (2026-11-04): the workflow parses with unique
YAML keys; static assertions confirmed main-push guards, successful required-job
dependencies, read-only packaging permissions, deploy-only Pages/OIDC
permissions, the `github-pages` environment, 10-minute timeouts, serialized
deployment, metadata/stale-revision checks, and full-SHA action references.
All embedded Bash steps passed `bash -n`. This is workflow-structure evidence,
not an executed Actions run or a generated site artifact. No rebar/ExDoc or
coverage command was run in this pass because it would alter shared build
state; therefore local site/artifact revision verification remains open under
T052, and no hosted settings or T074 evidence is claimed.

Local T052 recheck (2026-11-13): on pinned OTP 29.1.2/rebar3 3.28.0,
`scripts/gen_catalogues.escript --check`, `scripts/check_readme.escript
--check`, and strict ExDoc all passed; `doc/index.html` exists. A local ExDoc
build does not create `doc/build-metadata.txt`; the workflow creates it only
after fresh main-branch coverage succeeds. The checked-out revision was
`535acbb2eedfb3aef94dda757971f201e2dc99b3` in a dirty, unaccepted worktree,
so no accepted-main revision metadata or hosted evidence was created. T052
remains open for a valid workflow artifact's revision verification; T074
remains open for hosted settings, deployment, and live-site checks.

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
| F1 T051 | Passed locally on OTP 29.1.2; production-deployment acceptance remains open and must not be inferred |

Post-tag evidence is committed through a follow-up PR; do not move/rewrite the release tag to include it.

## Governance policy document slice (2026-11-03)

The local US2 policy artifacts now include the complete Apache-2.0 root license
and Erlang application license metadata, contribution/DCO guidance, Contributor
Covenant v2.1 with the agreed private enforcement contact, security reporting
and support expectations, and a truthful F1/F2 Unreleased changelog. README
links expose each policy. Developer testing and coding guidance are also
available under `docs/development/`.

The test-first `rebar3 eunit --module opendsc_governance_tests` run passed one
generator with zero failures on pinned OTP 29.1.2/rebar3 3.28.0. It checks all
nine Apache license sections, application metadata, policy/link contents, the
nonblocking manual DCO rule, and the planned (not published) v0.1.0 changelog.
A local Markdown-link scan found no broken relative links.

This is local document evidence only. GitHub private vulnerability reporting
has not been enabled or inspected, and no hosted setting was changed. T031
remains open until a maintainer verifies the setting and working private route.

## Initial architecture decision records (2026-11-03)

Added the six accepted MADR records under `docs/adr/`: Apache-2.0 licensing;
the OTP 29/rebar3, future Elixir 1.20/F15, and 3GPP Release 19 baseline;
Vendor-Id 10415; local-stop `DO_NOT_WANT_TO_TALK_TO_YOU`; startup-only
unversioned peer JSON until F10; and the agreed PR/DCO/review governance.
Each record includes status, context, decision, and consequences. A structural
check verified the six required filenames, all MADR sections, accepted status,
and every relative link.

## Future documentation placeholders (2026-11-03)

Added the ten T042 future-content pages and metadata placeholders, identifying
the completing increment while keeping delivered behavior distinct from future
work. The two JSON metadata files explicitly identify themselves as
non-OpenAPI and not implemented; they do not present incomplete contracts as
working APIs. The backend-development page explicitly says the feature is not
implemented.

A structural check verified each page's assigned increment and non-implemented
status, parsed both JSON files and checked their placeholder type, status,
increment, and explanatory note. The local future-page link check and
`git diff --check` passed. This closes T042's placeholder requirement only;
it does not claim that the future features themselves are implemented or that
the full documentation site passes ExDoc validation.

## Documentation contract tests (2026-11-03)

Added `test/opendsc_docs_SUITE.erl` for source/application module reconciliation,
EEP-48 module/function/type documentation, and exact schema-derived
Configuration tables. The configuration contract checks all ten bootstrap
keys and seven peer fields, unique identities, known nonempty reader lists,
the exact seven table columns, and exact property/row equality.

The test-first `rebar3 ct --suite=test/opendsc_docs_SUITE.erl` run compiled the
suite; source/application module reconciliation passed for all eleven
handwritten modules. The other two cases failed as intended before T035/T036:
public documentation is missing across the listed F1 modules, and
`opendsc_config:schema/0` does not yet exist. This is red implementation
evidence, not a passing documentation gate. `rebar3 fmt --check
test/opendsc_docs_SUITE.erl` and `git diff --check` passed.

## Configuration schema metadata (2026-11-03)

Added `opendsc_config:schema/0` as documentation metadata only. It describes
the ten existing bootstrap settings and seven peer JSON paths with their
current types/units/defaults/constraints, cold change class, invalid-value
effect, and concrete readers. The peer-field descriptions retain outbound-only
port/local-address rules, address-family matching, duplicate-id and
case-insensitive duplicate-host handling, and unknown-field rejection.
The existing validators and their F1 behavior were not changed.

The documentation suite reconciled the eleven source/application modules and
validated the schema's exact parameter sets, unique identities, counts,
required keys, nonempty known reader lists, and cold classifications before
reaching the expected missing-documentation assertion. The `opendsc_config`
Configuration table also matches every schema row exactly; the next failure
is the still-missing no-configuration statement for `opendsc`. The existing
`rebar3 eunit --module=opendsc_config_tests` regression run passed all 11
tests. The documentation contract suite remains red for the incomplete
module/API and Configuration documentation; this is not full US3 acceptance.

## F1 inline documentation backfill (2026-11-03)

Backfilled all eleven handwritten production modules with substantive EEP-48
module/API documentation, including runtime callbacks and the existing public
helpers. All exported functions identify their 0.1.0 introduction. Every
module now has either an exact schema-derived Configuration table or the
explicit no-reader statement. Reader membership records the modules that
inspect a parameter, not modules that only receive an otherwise opaque map.

`rebar3 ct --suite=test/opendsc_docs_SUITE.erl` now passes all three checks:
source/application inventory, exported function/type documentation and release
markers, and exact Configuration table/schema reconciliation. The combined
configuration/governance EUnit selector passed 12 tests with zero failures.
Formatting verification and whitespace checks are recorded alongside this
change; this local F1 documentation backfill does not imply the remaining
documentation examples, guide inventory, ExDoc site, or hosted gates pass.

## Getting started, installation, and configuration content (2026-11-03)

Added the missing getting-started and installation guides and completed the
existing configuration reference. They state the exact OTP/rebar pins, target
Linux build environment, startup-only peer policy, loopback-safe local use,
and future F11/F13/F15 boundaries; no Elixir or service-manager prerequisite
is moved earlier. The configuration guide now mirrors all 17 schema
properties in the seven-column format, while preserving the existing detailed
F1 admission, timer, logging, and shutdown behavior.

A local check passed for all three pages' relative links, pin/feature-boundary
statements, and the complete 17-row configuration table. This is implementation
progress, not T039 completion: T024 and the T044/T045 example-inventory and
execution gates remain open. T038 is now complete. Runnable shell examples
have not yet passed those gates, and the full ExDoc site is not claimed
warning-free.

## Example classification contract (2026-11-03)

Added `test/opendsc_examples_tests.erl` and isolated module/Markdown fixtures
for matching and intentionally incorrect doctest output, runnable versus
illustrative blocks, comment-only/empty execution, and unsupported or
unclassified fences. The inventory contract recognizes native Erlang
Markdown examples and requires adjacent reason-bearing markers for shell,
illustrative, and manual fences; `ct_doctest:file/2` alone silently ignores a
`bash` fence and is therefore not an inventory checker. Existing
`opendsc_doctest_tests` separately exercise all native API arities, stale skip
counts, timeout termination, and fixture cleanup.

`rebar3 eunit --module=opendsc_examples_tests,opendsc_doctest_tests` passed
both tests with zero failures. This establishes the contract-test foundation;
inventorying every operative documentation page, validating per-example
setup/cleanup/timeouts, and running all inventoried examples remain T044/T045
work. No shell example was executed by these tests.

## F1 event registry and catalogue (2026-11-04)

Added `opendsc_log_events` as the single source for the existing 20 F1 event
names, descriptions, default/conditional levels, common context meanings,
event-specific fields, and null semantics. `opendsc_log` now consumes its
shared allowlist and level policy; watchdog levels and unknown-event info
fallback remain unchanged. The deterministic catalogue generator compiles
the current registry source, emits stable LF bytes with sorted fields and no
timestamps, and `--check` rejects missing, stale, or Git-untracked output.
Generated `docs/operations/log-events.md` from that registry.

`rebar3 eunit --module=opendsc_events_tests,opendsc_log_tests` passed 9 tests;
the generated-catalogue and roadmap contract suites passed 5 tests. Tests
reconcile all emitted source event names against the registry, capture every
registered event through the existing allowlisted logger, preserve synthetic
secret non-disclosure, cover watchdog/unknown levels, and exercise deterministic
bytes plus tracked/stale/missing/untracked output in an isolated temporary Git
repository. The repository-local `--check` correctly reports the new catalogue
as untracked until it is committed; no commit is authorized here. T034 remains
open for the T047-owned README/status command group; T049 must join both groups.

## README and roadmap consistency (2026-11-04)

Reworked `README.md` to the project plan's eleven-section order, removed the
extra policies section by consolidating those links into the final section,
and replaced future-role claims with the currently delivered F1 relay behavior
and explicit limits. The README now links to existing user, operations, API,
and interoperability documentation; identifies CI and combined core coverage
as not yet accepted rather than presenting fabricated badges; and preserves
the explicit F1 T051 waiver as waived, not passed. Feature rows F1-F26 now use
the roadmap's exact statuses. F1/F2 reflect local work without claiming formal
acceptance, and the unreleased v0.1.0 claim remains aligned with CHANGELOG.md.

Added `scripts/check_readme.escript --check`, which validates the exact section
order, required documentation links, all 25 unique feature IDs in both tables,
exact status agreement, explicit F1 waiver wording, and changelog/release
claims. Its contract tests inject missing, duplicate, malformed and
status-mismatched rows, an unexpected section, and a release-claim mismatch.
`escript scripts/check_readme.escript --check` passed, and
`rebar3 eunit --module opendsc_catalogue_tests` passed 7 tests, and
`rebar3 eunit --module opendsc_events_tests,opendsc_examples_tests,opendsc_doctest_tests`
passed 4 tests. The changed catalogue test file passes
`rebar3 fmt --check test/opendsc_catalogue_tests.erl`. T034 and T047 are
complete. T040 content is now implemented and validated, but remains unchecked
until its explicit T024 prerequisite is satisfied. T049/T050 and remaining
docs/example work remain open. These focused results are not full F2 acceptance
and do not clear T007/T010.

## F1 architecture and lifecycle guides (2026-11-04)

Added `docs/architecture.md`, `docs/operations/lifecycle.md`, and
`docs/operations/troubleshooting.md`. They describe the actual
`rest_for_one`/registry/service ownership, observed TCP endpoints, current
admission and request-rejection boundary, startup behavior, cause-2 concurrent
DPR/DPA shutdown and bounded failure paths, and log-based troubleshooting.
Future systemd/readiness, alarms, management, and observability capabilities
are explicitly assigned to their roadmap increments rather than presented as
delivered. README links now target the new substantive pages and the checker
requires those linked files to exist.

`rebar3 ct --suite=test/opendsc_docs_SUITE.erl` passed all 3 tests;
`rebar3 eunit --generator opendsc_catalogue_tests:readme_check_contract_test_`
passed 1 test with missing, duplicate, malformed and status-mismatched
roadmap rows, structure and release-claim defects. The README checker and
`git diff --check` passed. T040's content is present, but its checkbox remains
open pending T024 as required by the task dependency text. T007/T010 remain
open and fail-closed.

The same slice expanded `docs/development/testing.md` with the exact pinned
local command sequence, fresh combined-coverage rules, advisory-versus-required
runtime distinction, the F1 T051 waiver, and remaining audit/hosted blockers.
T024's requested documentation content is now present, but T024 and therefore
T040 remain unchecked until the core workflow prerequisite in T021/T022 is
satisfied. No full coverage, complete audit, or F2 acceptance is claimed.

## F1 developer guides (2026-11-04)

Added `docs/development/architecture.md`, `docs/development/module-design.md`,
and `docs/development/event-processing.md`. The pages describe the implemented
supervision/process and ETS ownership, supported versus internal API
boundaries, actual Diameter request/admission and event flows, and explicit
future-feature limits. README links and the README checker inventory include
the new guide paths. The event page distinguishes valid requests with and
without the Proxyable bit from mandatory protocol-error responses.

Validation after these additions: `escript scripts/check_readme.escript
--check` passed; `rebar3 eunit --module opendsc_catalogue_tests` passed 7
tests; `rebar3 ct --suite=test/opendsc_docs_SUITE.erl` passed all 3 tests;
`rebar3 fmt --check test/opendsc_catalogue_tests.erl` passed; and
`git diff --check` passed. These checks cover current README consistency and
source/configuration documentation contracts, not execution/inventory of all
Markdown examples or ExDoc acceptance. T041 remains unchecked because its
task explicitly schedules these pages after the T024 dependency; T024's
workflow prerequisite remains unsatisfied. T007/T010 and hosted F2 acceptance
remain open.

The operative documentation inventory now lives in
`test/fixtures/documentation-inventory.config`. It records the current
operator/developer/governance pages with title, purpose, delivered/placeholder
state, completing increment, public/internal classification, and introduction
release; it records every Markdown fence's location/language/classification
and complete bounded-run metadata where executable. Illustrative entries
carry reasons without success-shaped outputs. Historical increment/spec
material is explicitly listed outside the operative-page set.
`opendsc_examples_tests` now checks inventory fields, required page coverage,
design-material classification, and exact Markdown fence line/language/
classification agreement. Unsupported unmarked `powershell`/`mermaid` content
was resolved by explicit manual/illustrative classification; no tool or
executable behavior was added for those snippets.

Test-first evidence: the inventory contract initially failed because the
fixture did not exist, then failed on an unclassified PowerShell fence. After
adding the inventory, adjacent markers, and narrow classifier support,
`rebar3 eunit --module opendsc_examples_tests` passed both tests. Focused
`rebar3 fmt --check` passed for the changed EUnit and parser modules, the
README checker passed, and `git diff --check` passed (Git emitted its existing
LF-to-CRLF working-copy warnings for unrelated dirty files). T044 is complete.
This only classifies/inventories Markdown examples; T045 still must execute
native doctests and bounded shell examples and check execution results.
T039-T041 documentation content remains locally present but their tasks stay
open pending dependency/integration acceptance; T007/T010 remain fail-closed.

## Documentation example execution (T045)

`test/opendsc_docs_SUITE.erl` now uses native `ct_doctest:module/2` on every
application module and `ct_doctest:file/2` on each inventoried Markdown page.
The inventory pins exact expected missing-function doctest identities for
module docs, zero skipped module blocks, and Markdown skipped-block counts;
errors/exceptions, stale/missing declarations, changed fence identities, and
empty pages fail the suite. This records intentionally absent function
examples explicitly rather than calling their absence a pass. Manual and
illustrative snippets are never represented as successfully executed.

The bounded shell example runs only the read-only pinned-toolchain guard with
a 30-second monotonic deadline and safe executable arguments. Its exact
reproduction command is `escript scripts/check_otp.escript`; observed output
contained `OpenDSC OTP 29.1.2 (strict; pin 29.1.2)`, matching the inventory's
expected output. Unsupported shell commands fail closed. No test starts the
production Diameter service or accesses external peers; synthetic peer
coverage remains owned by the existing loopback regression suites. The suite captures
and restores the application's loaded/running state and logger formatter/
primary level, with 120-second per-case timetraps.

Validation: `rebar3 eunit --module
opendsc_examples_tests,opendsc_doctest_tests` passed 3 tests; the expanded
`rebar3 ct --suite=test/opendsc_docs_SUITE.erl` passed all 6 cases; formatting
checks passed for the suite, inventory test and parser; `git diff --check`
passed with only existing worktree line-ending warnings. T045 is complete.
This is focused example/inventory evidence, not the combined docs completeness,
ExDoc, CI or hosted acceptance in T046-T076.

## Documentation completeness checks (T046)

The documentation Common Test suite reconciles parsed handwritten source with
the compiled application module list and EEP-48 docs. It checks every exported
function/type documentation entry and release marker, every module's exact
schema-derived Configuration rows (including explicit no-reader sections), and
the exact ten bootstrap plus seven peer-file parameter identities. Reader
membership is derived from literal field reads in parsed Erlang ASTs; passing a
whole map is not counted as reading each field. The inventory records the
narrow `dpa_timeout_ms` callback argument and the bootstrap/peer-file
`origin_host`/`origin_realm` key collisions with module-specific evidence.

The same suite verifies every inventoried Markdown page and its declared
example fences, then resolves local Markdown link targets against the working
tree. The operative-page inventory contract supplies the required page set;
T047 separately owns README/roadmap status consistency. No documentation
generation or production application startup is required for these checks.

Validation on pinned OTP 29.1.2/rebar3 3.28.0:

- `rebar3 ct --suite=test/opendsc_docs_SUITE.erl`: all 8 cases passed,
  including API docs, exact schema/property rows, source-derived readers,
  examples, shell smoke and guide links.
- `rebar3 eunit --module=opendsc_examples_tests,opendsc_events_tests,opendsc_catalogue_tests`:
  all 11 tests passed, including the applicable event/catalogue and status
  contracts.
- `rebar3 fmt --check test/opendsc_docs_SUITE.erl` and `git diff --check`
  passed; Git reported only existing LF-to-CRLF working-copy warnings.

T046 is complete. Controlled N3/N4/N7/N8 mutations and strict ExDoc-warning
failure remain T049 acceptance, not inferred from these positive completeness
checks; the full documentation/CI/hosted gates remain open.

## Documentation task reconciliation (2026-11-03)

The earlier T039 note preceded completion of T024 and the T044/T045 inventory
and execution prerequisites. The getting-started, installation, and
configuration content now satisfies T039; its 17 schema properties and local
links were checked, and the documentation Common Test suite passed all 8
cases. `rebar3 eunit --module opendsc_examples_tests` also passed all 3 tests
on the latest focused rerun. T024's testing and coding guidance already
documents pinned local verification, required/advisory separation, clean
coverage expectations, remaining gates, and the F1 T051 waiver. T024 and T039
are therefore complete. T049's controlled documentation regressions and
strict ExDoc failure, full CI integration, and hosted publication remain open;
no full documentation acceptance is inferred.

The existing F1 architecture, lifecycle, troubleshooting, and developer
guides were reconciled against their task criteria. `docs/development/testing.md`
and `coding-guidelines.md` now explicitly retain OTP/registry ownership,
private-ETS boundaries, non-routing request behavior, protocol-error results,
and payload-free event rules. After these updates,
`rebar3 ct --suite=test\opendsc_docs_SUITE.erl` passed all 8 cases and
`git diff --check` passed with only existing worktree line-ending warnings.
T040 and T041 are complete; T049's controlled failure injections and strict
ExDoc warning test, full workflow/coverage integration, and hosted acceptance
remain open.

## F1 threat model (T065)

Added [docs/security/threat-model.md](../../docs/security/threat-model.md) and
linked it from the README's user documentation list. The model inventories
assets and trust boundaries; describes the trusted-network assumption and
unauthenticated TCP listener; distinguishes configured identities from
untrusted CER/CEA claims and observed source addresses; and covers whole-file
peer parsing, log data, connection churn, and resource exhaustion. It maps
these risks to FS.19-informed screening themes without claiming conformance.
Current controls cite the actual configuration, registry, event and request
handling code plus peer/inventory test evidence. Residual risks remain explicit:
no channel authentication/encryption, no application-level connection rate or
concurrency cap, no explicit parser size/peer-count ceiling, and no F1 log
retention controls. TLS, screening, runtime config, logging/privacy and
management boundaries are assigned only to their relevant later features;
unassigned rate/resource control work is not attributed to future protections.

The security page is now in the T044 operative-document inventory, declared
with no runnable examples, included in required-page coverage, doctested with
the other Markdown guides, and checked for local links.

Validation on pinned OTP 29.1.2/rebar3 3.28.0:

- `rebar3 ct --suite=test/opendsc_docs_SUITE.erl`: all 8 cases passed,
  including the new page's Markdown doctest and local-link traversal.
- `rebar3 eunit --module=opendsc_examples_tests`: 2 tests passed.
- `rebar3 fmt --check test/opendsc_examples_tests.erl`,
  `escript scripts/check_readme.escript --check`, and `git diff --check`
  passed; Git reported only existing LF-to-CRLF working-copy warnings.

T065 is complete as the scoped documentation task. Measured generated-input
coverage and any counterexamples are intentionally deferred to T066; no
additional mitigations or FS.19 compliance are claimed.

### ExDoc integration progress (T048)

The ExDoc extras now include every inventoried Markdown page, the three
standalone policy pages, all six ADRs, and the changelog/license. Pages with
duplicate source basenames have explicit unique filenames, including the
overview landing page. References to design/specification material that is
deliberately not published as operative guidance point to the repository
instead; in-site guide links remain local and are validated by the docs suite.
`doc/` remains ignored.

Added an EUnit contract that parses `rebar.config` and requires exact equality
between inventoried Markdown paths and ExDoc extras, unique output filenames,
and a landing-page mapping. It passed with all 3
`opendsc_examples_tests`; `rebar3 ex_doc --ex_doc
scripts/ex_doc_strict.escript` then generated the complete site with zero
warnings, including the API status, interoperability, threat-model, and six
ADR pages. The strict ExDoc wrapper turns any remaining warning into failure.

T048 remains open for its accepted-revision and pinned-run coverage metadata.
The current worktree has uncommitted changes and no complete required pinned
coverage run; embedding the recovered commit or an unrelated/stale coverage
report as accepted evidence would be false. The metadata must be supplied by
the future pinned CI job after it has a real coverage result and the accepted
revision. This is dependency-blocked on T020/T050 and maintainer acceptance,
not waived.

### Documentation negative-control evidence (T049)

Added controlled N4 mutations for missing module, exported-function, exported-
type, callback, and supported-helper documentation, plus missing/extra
configuration rows and incorrect default/unit values. The test exposes exported
types from compiled abstract code, since `module_info(attributes)` omits
`export_type`; the production scan now uses the original BEAM object code so it
also works under Common Test coverage instrumentation. This revealed missing
documentation on the exported `opendsc_config` types, which now describe the
validated host/realm/peer identifiers, normalized configuration, and peer
configuration.

`rebar3 ct --suite=test/opendsc_docs_SUITE.erl` passed all 9 cases on OTP
29.1.2, including the N4 negative controls and public API completeness check.
`rebar3 eunit --module=opendsc_examples_tests,opendsc_events_tests,opendsc_catalogue_tests,opendsc_doctest_tests,opendsc_ex_doc_tests`
passed all 14 tests. These cover N3 with separate failing module/Markdown
examples; N7 with missing, untracked, and stale catalogue output in a temporary
repository; N8 with README/roadmap status and structure mutations in temporary
copies; and strict ExDoc rejection of an invalid API reference followed by a
restored clean guide. `rebar3 ex_doc --ex_doc scripts/ex_doc_strict.escript`
also built the production site successfully under warning-fatal mode. The
negative controls isolate mutations in fixtures or temporary trees and do not
leave tracked files changed. Per-file formatter checks and `git diff --check`
passed (Git emitted only its existing LF-to-CRLF working-copy warnings).

T049 is complete. T048 remains open for accepted-revision and pinned-run
coverage metadata; no full F2 acceptance is inferred.

### CI validator bootstrap and coverage resumption (2026-11-04)

Added `scripts/prepare_validator.sh` so each clean Linux CI job reads the
locked SDK URL from `config/validator-build.config`, downloads the archive with
normal TLS verification, and delegates SHA-512/source-revision/native-lock
checks to `scripts/build_validator.escript`. It stages the candidate under the
selected `REBAR_BASE_DIR` and runs `dependencies.escript tools` to check the
locked asset and produce a schema-validated tool inventory. The quality,
dependency, and compatibility jobs invoke this setup; the dependency job now
resolves both default and test artifacts before checking inventories. Cache
keys include the validator recipe, native locks, build/setup scripts, and
dependency/coverage inputs.

Local checks passed for the setup script's Bash syntax, extraction of exactly
one Linux SDK URL from the locked recipe, workflow YAML parsing, and
`rebar3 fmt --check test/opendsc_coverage_tests.erl`. Focused coverage-contract
and governance tests passed (2 tests, 0 failures) after bounding the coverage
contract's child VM to one scheduler and correcting the README changelog-link
capitalization asserted by the governance test. A fresh combined EUnit/CT
coverage attempt in `_build/coverage-t020` ended with exit 1 during EUnit:
87 tests, 10 failures, and 3 cancelled. Three child escript invocations exited
with Windows status `-1073741502` (`0xC0000142`); three tooling subprocesses
hit their 30-second deadline; three inventory fixtures failed cleanup with
`eacces` after copying locked files; and the strict ExDoc negative control did
not capture its expected unresolved-reference diagnostic. A tooling SBOM case
was listed pending after a child timeout. Common Test, fresh-export checking,
and aggregate coverage did not run, so no coverage percentage or T020
acceptance is claimed.

The test harness is being repaired narrowly: affected child Erlang processes
now use one scheduler, the tooling CLI deadline is 60 seconds, and copied
inventory files are made writable before cleanup. Formatting checks for those
test modules and `git diff --check` pass. Targeted EUnit validation of the
affected child-process contracts is in progress; the full fresh coverage run
will be retried only after that result. The helper/workflow have not been
executed on GitHub or a Linux runner. T021/T022 remain open; T007/T010 and the
fail-closed readiness barrier are unchanged.

### Expanded native xref analysis implementation (T018, 2026-11-04)

Enabled OTP xref's deprecated, unsafe, and undocumented function-call
analyses alongside the retained undefined-call/function and local-use checks
in `rebar.config`; warnings-as-errors and OTP 29 defaults are unchanged.
`rebar3 xref` passed on the pinned OTP 29.1.2/rebar3 3.28.0 toolchain, and
`rebar3 eunit --module=opendsc_quality_tests` passed (1 test, 0 failures),
including independently injected undefined, deprecated, unsafe, and
undocumented cross-application calls. No application behavior changes or
blanket xref suppressions were needed. The implementation and local evidence
are ready, but T018 remains open in the dependency-ordered checklist until the
T016/T017 isolated formatting-history prerequisite is completed; no commit or
hosted action was taken.

### Release documentation and validation (2026-11-04)

Added `docs/development/releasing.md` with repository-token update approvals,
full lock regeneration expectations, the current fail-closed OSV/glibc policy,
development versus shipped dependency groups, 0.x minor-per-increment SemVer,
the v0.1.0 first-release gate, and immutable same-tag retry behavior. Linked
the guide from `CONTRIBUTING.md` and the warning-fatal ExDoc extras, and added
it to the documentation inventory. Updated the contributor example's recorded
line after the added link shifted its location.

Validation: `rebar3 eunit --module=opendsc_ex_doc_tests,opendsc_doctest_tests`
passed (2 tests, 0 failures). The first `rebar3 ct
--suite=test\opendsc_docs_SUITE.erl` run found the stale contributor example
line (expected 45, actual 47); after correcting the inventory fixture, the
same suite passed all 9 tests. T059 is complete. This documentation does not
close T055's incomplete update-lock regeneration, T007/T010 inventory/audit
gates, or hosted release acceptance.

The tooling harness remains incomplete: the isolated
`opendsc_tooling_tests:inventory_test_` generator passed (1 test, 0 failures,
313.773 seconds) after increasing its bounded EUnit generator timeout to 600
seconds. The full tooling-module run then completed 15 tests with one failure
and three cancellations: `metadata/0` failed while cleanup tried to change a
copied fixture's mode (`eacces`), and `native_lock/0` was cancelled while a
child command was still in `collect/3`. Fixture cleanup now tries deletion
first and changes mode only when deletion fails, preserving explicit errors
if both operations fail. The targeted
`rebar3 eunit --generator opendsc_tooling_tests:metadata_test_` rerun passed
all 3 tests in 397.500 seconds, and `rebar3 fmt --check
test/opendsc_tooling_tests.erl` passed. A prepared-default-cache run of
`rebar3 eunit --generator opendsc_tooling_tests:native_lock_test_` first failed
after 543.312 seconds when one expected-error child exited with Windows status
`-1073741502` (`0xC0000142`) instead of producing its native-edge diagnostic.
A fresh retry passed the same generator (1 test, 0 failures, 1,352.685 seconds),
so the failure was not reproducible as a native-lock assertion defect. A full
tooling-module rerun after fixture-cleanup repair is in progress; no result is
claimed yet. CT, fresh-export checking, and aggregate coverage have not passed,
so no combined coverage percentage or T020 acceptance is claimed.

### Fuzz suite runtime evidence (2026-11-04)

The first `rebar3 ct --suite=test\opendsc_fuzz_SUITE.erl` run found mismatches
between the new suite's oracle and existing F1 behavior, without production
changes. The suite now expects duplicate top-level `peers` keys to fail as
`invalid_structure`, compares JSON log paths as binaries, and treats Windows
`enotconn` as a terminal closed socket after a rejected connection. The rerun
passed all 5 CT cases. Its generated-trial logs record 1,000 peer-file trials,
100 IPv4 admission trials, and 100 IPv6 admission trials. This closes runtime
execution of the bounded properties; T064's separate N11 mutation/replay
evidence is recorded below. Combined coverage and original full F1 regression/
coverage acceptance remain separate open gates.

The subsequent full `rebar3 ct --cover` run passed all 113 tests across
`opendsc_compat_SUITE`, `opendsc_docs_SUITE`, `opendsc_fuzz_SUITE`, and
`opendsc_peer_SUITE`. `rebar3 cover --verbose` displayed 88% total coverage;
`escript scripts/check_coverage.escript check` reported 88.63% (655/739
handwritten executable lines) and verified the available EUnit/CT export
artifacts and module instrumentation. This is measured local evidence, not
full coverage acceptance: the EUnit tooling module still fails on a child
`check_otp.escript` process exit of `-1073741502` (`0xC0000142`), so the
combined result does not represent a passing complete EUnit run. T020 and T066 remain open;
T064 is complete based on the isolated mutation/replay evidence below.

### Required CI documentation integration (T050)

The `quality-pinned` job in `.github/workflows/ci.yml` runs the full
`rebar3 ct --cover` suite without suite/case filters, so required CI discovers
the docs completeness/example checks and generated peer fuzz suite together
with the existing F1 Common Test suites. The job then requires the event
catalogue `--check`, README/roadmap `--check`, and strict ExDoc build as
ordinary failure-propagating steps. The freshness checker discovers every
handwritten Erlang module recursively under `src/`; the only coverage
exclusion is the generated `opendsc_s6a` dictionary, justified beside
`cover_excl_mods` in
`rebar.config`. No command is hidden behind `continue-on-error` or a success
fallback.

Local validation parsed the workflow YAML and asserted PR plus `main` push
triggers, all seven required quality commands, and full 40-character action
pins. The focused documentation CT suite passed 9/9 cases, and the full local
CT-with-coverage run passed 113/113 cases across docs, fuzz, compatibility,
and peer suites. This verifies the configured local checks, not a hosted CI run or accepted
branch protection. T021/T022/T023 hosted acceptance and T074 live-site
verification remain distinct.

### N11 production-boundary mutation and replay (T064)

The peer-file and admission regressions were tested independently in two
detached worktrees containing the current local tracked/untracked snapshot.
In the peer-file worktree, `opendsc_config:decode/1` was temporarily changed
to accept a JSON parse error as an empty peer list. The `peer_file` CT case
failed as intended (0.940 seconds), minimizing to `[{malformed,0}]` and
identifying `replay_peer_file`. A temporary CT wrapper then called
`replay_peer_file([{malformed,0}], PrivDir)`; its `proper:check/3` replay
detected the mutation and the wrapper passed (0.601 seconds).

In the admission worktree, `opendsc_registry:matches/4` temporarily bypassed
the configured source-address comparison. `admission_ipv4` failed as intended
(2.395 seconds), minimizing to `[{source,0,false,false}]` and identifying
`{replay_admission,inet}`. A temporary CT wrapper called
`replay_admission(inet,[{source,0,false,false}],PrivDir)`; the `proper:check/3`
replay detected the mutation and the wrapper passed (1.609 seconds).

The peer-file testcase uses the suite's 120-second timetrap; admission uses
its explicit 600-second timetrap. After removing both mutations and wrappers
with their isolated worktrees, a clean pinned-OTP run
`rebar3 ct --suite=test/opendsc_fuzz_SUITE` passed all 5 testcases in 113.322
seconds. Its Common Test logs confirm 1,000 peer-file, 100 IPv4, and 100 IPv6
trials. Both scratch worktrees and their generated builds were removed, and
the clean run left no mutation in the active worktree. No commit or hosted
operation was made. This closes T064 only; it does not close T020/T066 or
combined coverage/overall F2 acceptance.

### Supplemental package update discovery (2026-11-04)

Closed a silent update-discovery gap in `scripts/check_updates.escript`: Hex
metadata candidates now include the exact package identities from
`config/tooling.lock` as well as `rebar.lock`. The pure planner validates
supplemental package versions and SHA-256 checksums, deduplicates matching
identities across the locks, and rejects conflicting package versions rather
than choosing one implicitly. `rebar3 eunit --module=opendsc_update_tests`
passed all 7 tests, including malformed checksum, duplicate, and conflicting
lock controls.

This does not complete T055: proposal execution still lacks authoritative
regeneration of the OTP source/application lock and every supplemental package
lock from normal resolver output. No live metadata query, branch, PR, commit,
or hosted workflow was run. Existing pin values were not changed.

### Latest local documentation and coverage verification (2026-11-04)

A fresh combined coverage attempt began with `escript
scripts/check_coverage.escript begin` and stopped in `rebar3 eunit --cover`
after reporting 84 tests, 2 failures, and 3 cancellations. It did not reach
Common Test, the fresh-export checker, or the 80% threshold, so T020/T066
remain open. One failure exposed an undocumented manual runnable block in
`docs/development/testing.md`; the example is now explicitly classified and
declared in the documentation inventory. After that correction,
`rebar3 eunit --module opendsc_examples_tests` passed 3/3 tests. The other
failure was an OSV protocol timeout during the full run;
`rebar3 eunit --module opendsc_osv_tests` subsequently passed 1/1 test.
`opendsc_tooling_tests:invalid_options/0` also timed out while awaiting a
child `dependencies.escript` process: its generator had a 120-second limit
while each child command runner permits up to 600 seconds. The generator limit
is now 900 seconds, matching the other integration-level tooling checks.
Rerunning `rebar3 eunit --generator opendsc_tooling_tests:options_test_`
passed (1 test, 0 failures, 125.809 seconds). A fresh complete combined
coverage sequence is running; until it finishes, the complete EUnit result
and downstream coverage gates remain unverified.

`escript scripts/check_readme.escript --check` passed, and
`rebar3 ex_doc --ex_doc scripts/ex_doc_strict.escript` completed with
`doc/index.html` generated. The catalogue `--check` was attempted but
correctly refused the untracked generated `docs/operations/log-events.md`;
the clean tracked-tree check remains unverified in this uncommitted
worktree. The local site build does not carry accepted-main revision/coverage
metadata: that artifact is created only after the main-branch fresh coverage
gate. T052 and hosted T074 therefore remain open.

The update automation was separately checked against T056: Dependabot is
limited to GitHub Actions, the scheduled/manual workflow is guarded to
`main`, both actions use full 40-character commit pins, and write permissions
are scoped to its proposal job. The releasing guide documents repository-token
approval and the absence of a PAT. This is local configuration evidence only;
T056's local configuration/policy criteria are complete. The hosted workflow
and a real proposal were not run; T060 remains open for that proof. No hosted
workflow or proposal was run. The later 2026-11-19 isolation gate supersedes
this T056 completion assessment.

### Coverage rerun follow-up (2026-11-05)

The next fresh combined run reached the end of EUnit but failed with 85 tests,
1 failure, and 3 cancellations; it did not reach Common Test, fresh-export
checking, or the coverage threshold. `opendsc_catalogue_tests` encountered a
Windows child-VM initialization exit (`-1073741502` / `0xC0000142`), and
`opendsc_tooling_tests:metadata/0` exceeded its 240-second generator limit
while running child inventory checks.

The catalogue test now starts child Erlang processes with bounded scheduler
settings, matching the existing tooling-test helper. Its isolated generator
passed (1 test, 0 failures, 107.029 seconds). The tooling metadata generator
limit is now 900 seconds; its isolated three-test generator passed with 0
failures in 459.832 seconds. `rebar3 eunit --module opendsc_release_tests`
passed 2 tests, including the release workflow token-header contract.
Focused `rebar3 fmt --check` passed for all three changed test modules.

After the Markdown link corrections, strict ExDoc completed successfully and
a scan of all 50 generated HTML pages found zero missing local links. This is
local documentation evidence only; accepted-revision and pinned-run coverage
metadata are still unavailable. A new fresh combined coverage sequence has
started; its EUnit, Common Test, export-checker, and threshold outcomes are
pending. At that point T020/T066 remained open pending the task-specific
evidence reconciliation below; T020 remains open because the combined sequence
did not complete.

### T066 local integration reconciliation (2026-11-05)

The local T066 criteria are satisfied independently of the fresh combined
coverage gate. The full `quality-pinned` workflow contains an unfiltered
`rebar3 ct --cover` step, so the generated-input suite runs with the existing
F1 Common Test suites. The recorded CT-with-coverage run passed 113/113 cases
across documentation, fuzz, compatibility, and peer suites; its measured
coverage was 88.63% (655/739 handwritten executable lines). The fuzz suite
also has a later clean 5/5 run with the required 1,000 peer-file, 100 IPv4,
and 100 IPv6 trials. `docs/development/testing.md` documents the bounds,
replay, diagnostics/privacy assertions, cleanup, and threat-model evidence
maintenance; `test/fixtures/documentation-inventory.config` includes
`docs/security/threat-model.md`.

This closes T066's documentation, normal-CT integration, measured-coverage,
and threat-model inventory criteria only. It is not a successful fresh
EUnit-plus-CT coverage sequence: the last completed combined attempt failed
during EUnit before CT, freshness checking, or threshold enforcement; the
subsequent attempt was stopped before a final result and is not acceptance
evidence. T020 and T069 remain open, and the 80% acceptance gate is not
claimed complete.

### T018/T019 local completion reconciliation (2026-11-05)

The local dependency chain no longer makes F2 implementation wait on the
maintainer-controlled formatting merge. Existing focused evidence therefore
closes T018 and T019: pinned OTP 29.1.2/rebar3 3.28.0 xref and independent
undefined/deprecated/unsafe/undocumented-call controls passed; compile and
Dialyzer passed with opaque host/realm/peer-id types propagated through the
production startup/admission path; the identifier mutation suite produced
both expected contract diagnostics; and focused configuration, registry,
identifier, and documentation suites passed. Runtime binaries and validation/
admission order were preserved. F1 defines no session identifier, so none was
added.

This closes local implementation and focused evidence only. T016/T017 still
require the separately authorized formatting-only history unit and surviving
merge hash; full F1 regression/coverage, CI acceptance, and the T007/T010
readiness gates remain open.

### T021/T022 local workflow implementation reconciliation (2026-11-05)

The local CI workflow implementation is complete. A bounded static contract
check confirmed pull-request and `main` push triggers, read-only default
permissions, the three exact job identities, the quality and dependency
command wiring (including default/test inventory and audit), 45/15-minute
timeouts, rebar-only cache scope, and 15 full-SHA action references. The
separate OTP 29 compatibility job uses `29.x` in compatibility mode with a
45-minute limit; the workflow has no `continue-on-error` shortcut. Publication
permissions remain confined to the Pages deploy job.

This closes T021/T022's local workflow-wiring criteria, not successful
execution, check registration, or proof that the compatibility job is
non-required under hosted protection. T023 and T071-T073 still require actual
runtime/fork and hosted evidence. T020/T069 and T007/T010 remain open; the
workflow continues to expose those gates rather than converting their failures
to success.

### Serialized full EUnit diagnostic (2026-11-05)

Ran one complete `rebar3 eunit` invocation with
`ERL_FLAGS="+S 1:1 +A 0"` and no concurrent build/test command. It ended with
`37 tests, 0 failures, 6 cancelled`; the pending test was
`opendsc_registry_tests:send_failure_and_timeout_test/0`, blocked in
`application:ensure_all_started(diameter)`. A subsequent single-module
diagnostic ended with `23 tests, 0 failures, 3 cancelled`, at a different
`logger:set_primary_config/2` call in
`opendsc_registry_tests:late_disconnect_observation_test/0`. Running that
individual test alone passed in 0.278 seconds. The originally pending
`send_failure_and_timeout_test/0` also passed alone in 0.699 seconds. These
results do not establish a functional assertion defect; the differing OTP
service-call stalls are consistent with aggregate runtime/resource contention,
but do not by themselves prove its cause. The observed pending tests were
in-process OTP/logger calls, not child-process assertions, so subprocess-heavy
tests are not established as the cause. The full EUnit suite remains
unaccepted; no CT or fresh coverage export ran, and T020/T069 remain open.

A subsequent isolated registry-module diagnostic with two schedulers also
cancelled three tests (24 tests completed, 0 assertion failures); this time
`suspect_disconnect_cleanup_test/0` stalled in `sys:replace_state/2` from the
test-only `records/1` helper. Running that test alone also timed out in the
same helper after its watchdog/cleanup assertions. This is now a reproducible
registry-test diagnostic, not enough evidence to classify as a production
registry defect: the timeout is at the test's private-state inspection call,
and no stable reproducer or failing protocol assertion is established. Do not
count the registry suite or full EUnit as passing.

A noninteractive Erlang harness then replayed both suspect/watchdog cleanup
orders with the same registry callbacks, private-table inspection pattern, and
capture logger handler. It observed the admitted entry during the grace period
and an empty table after watchdog-down eviction in both orders; neither
`sys:replace_state/2` call stalled. This narrows the symptom to the EUnit
execution context or timing, but does not explain or negate the actual EUnit
cancellation. No registry source change was made for this diagnostic; do not
mark the suite passed without a successful EUnit run.

### Full EUnit rerun after targeted fixes (2026-11-05)

After the targeted OSV, tool-inventory, SBOM, catalogue, and profiles fixes,
one serialized `rebar3 eunit` invocation completed on pinned OTP 29.1.2 with
`ERL_FLAGS="+S 1:1 +A 0"`: **105 tests, 0 failures**, in 5125.179 seconds
(about 85 minutes). No other build or test suite overlapped this run. The
machine reached approximately 100% CPU during the run, consistent with the
observed delay from subprocess-heavy tests; no owned EUnit process remains.
This closes the earlier EUnit-only diagnostic, but it does not establish
Common Test, fresh combined coverage, the complete quickstart baseline, or
T069 acceptance. At the time of this 2026-11-05 run, the earlier F1 T051
waiver and T007/T010 audit barriers were unchanged.

### Serialized Common Test run after full EUnit (2026-11-05)

After the full EUnit process had exited, ran one `rebar3 ct` invocation on
the same pinned OTP 29.1.2 host with `ERL_FLAGS="+S 1:1 +A 0"`. All **113
Common Test cases passed**, covering `opendsc_compat_SUITE`,
`opendsc_docs_SUITE`, `opendsc_fuzz_SUITE`, and `opendsc_peer_SUITE`. This
was serialized after EUnit, with no overlapping build/test suite. These
ordinary EUnit and Common Test runs did not produce fresh coverage exports;
the complete coverage baseline and T069 remain open. No hosted check,
publication, or audit-clean claim is implied. At the time of this 2026-11-05
run, no change to the then-current T051 status was implied.

### Local documentation publication validation (2026-11-05)

`rebar3 ex_doc --ex_doc scripts/ex_doc_strict.escript` succeeded on the
pinned OTP 29.1.2 toolchain. The generated `doc/index.html` redirects to
`overview.html`, and the site contains the configured guide, API, ADR,
threat-model, and release-guide pages. This verifies the local warning-fatal
site build only. `doc/build-metadata.txt` was not generated: this checkout has
no fresh combined EUnit/Common Test coverage summary and is not an accepted
main revision. Therefore no artifact revision/coverage claim is made; T052's
local artifact metadata verification, T020/T069's fresh coverage, and T074's
hosted Pages proof remain open.

The three workflow metadata checks now share
`scripts/verify_pages_metadata.sh`: site creation checks the exact fresh
coverage summary and workflow SHA; packaging and pre-deploy checks require the
same two-line metadata shape, a full SHA matching `GITHUB_SHA`, and a
well-formed coverage record. `bash -n` passed. Scoped synthetic-file controls
accepted well-formed matching data and rejected a stale SHA, malformed
coverage, and extra fields. `rebar3 eunit --module
opendsc_pages_metadata_tests` passed (2 tests, 0 failures) with pinned OTP
29.1.2; its fixture covers matching and stale revisions, both metadata
validation modes, malformed and mismatched coverage, invalid SHA, extra
fields, missing files, and the publication-revision checkout required by the
`pages-artifact` job before it invokes the shared validator. These controls do
not fabricate `doc/build-metadata.txt` or satisfy T052's actual fresh
artifact/revision verification; that remains blocked on a fresh accepted
coverage summary.

### T053 update-planner test evidence (2026-11-05)

`rebar3 eunit --module=opendsc_update_tests` passed all 12 tests in 19.592
seconds with `ERL_FLAGS="+S 1:1 +A 0"`. Fixture cases cover a stable OTP 29
patch and Hex update, unsupported majors/prereleases, deduplication, surfaced
metadata/permission errors, exact-lock/readiness preconditions, and the
no-direct-main/no-auto-merge proposal boundary. This was a focused offline
contract run, not the full EUnit suite or a real hosted update proposal;
T060 remains open.

### T057/T058 local release implementation reconciliation (2026-11-05)

Read-only inspection confirms the tagged `verify` job checks out complete tag
history, verifies the exact tag SHA and reachability from `main`, uses the
strict pinned BEAM toolchain, runs the configured pinned quality/dependency
gates, builds the release CycloneDX inventory and verified draft assets, and
has read-only contents permission. The separate `publish` job requires
verification, revalidates the exact source/inventory, and is the only job with
`contents: write`. The verifier enforces full `vMAJOR.MINOR.PATCH`, matching
application/relx metadata, exact tag/revision identity, main reachability,
complete inventory, and immutable expected asset digests. The retry workflow
accepts only same-tag/revision state, uploads only missing expected assets,
re-reads and revalidates the release before publication, and fails visibly on
upload or verification errors without moving the tag.

`rebar3 eunit --module=opendsc_release_tests --verbose` passed both the
verifier/retry contract and publication-token contract tests (2 tests, 0
failures). No tag, release, or hosted workflow was invoked. T057/T058 local
implementation criteria are reconciled. T060/T075 still require authorized
hosted acceptance. This local work does not close T007/T010 or establish
release readiness.

### T020 coverage-gate implementation reconciliation (2026-11-05)

The implementation criteria for T020 are met: `check_coverage.escript`
invalidates old suite exports at `begin`, requires fresh nonempty EUnit and
Common Test exports, imports both into one Cover database, requires every
non-generated handwritten source module to be instrumented, and computes the
80% gate from integer executable-line counts. `rebar.config` enables coverage
and excludes only the generated `opendsc_s6a` dictionary with an adjacent
justification; the CI and release commands invoke `rebar3 cover
--min_coverage=80`. T014's exact-boundary, missing-export, stale-export,
empty-export, and missing-module tests passed. A prior local `rebar3 ct
--cover` plus `check_coverage.escript check` reported 88.63% (655/739 lines)
with both suite export artifacts and required instrumentation.

This closes T020's implementation and focused-contract task, not the
successful complete EUnit/CT baseline: recent full EUnit attempts still fail
or cancel before CT and therefore do not yield an accepted combined run.
T069 remains open for that full baseline; T007/T010 remain fail-closed.

### T070 workflow contract audit (2026-11-05)

Reviewed `.github/workflows/ci.yml`, `release.yml`, and `updates.yml` against
the automation contract. The pinned quality/dependency lanes use the strict
`.tool-versions` runtime and exact OTP check, run the required commands without
`continue-on-error`, and preserve failures from missing exports or cancelled
tests. The compatibility lane is isolated as a separately named advisory job,
uses latest stable OTP 29 in explicit compatibility mode, and does not gate or
mask the pinned lane. The dependency job checks both default and test profiles.
Validation caches contain only rebar package downloads and key on runner,
resolved toolchain, locks, and relevant scripts; validation permissions are
read-only, and Pages packaging/deployment is main-push-only after successful
required jobs.

The tag workflow verifies exact tag/revision identity, pinned runtime, main
reachability, and complete assets before a separate write-enabled publish job.
Its retry path re-fetches and revalidates assets after uploads; errors propagate
and conflicting/incomplete states remain unpublished. The update workflow is
main-only, grants write permissions only to its proposal job, and delegates to
the updater, which creates a reviewable PR and explicitly does not merge or
write to protected `main`. Existing YAML/Bash structural checks and focused
release/update contract tests passed; the read-only audit found no coupled
workflow gap requiring changes. This closes T070's local audit; required-check
source registration, branch protection, and hosted behavior remain T071-T074.

### T054 release verification contract completion (2026-11-05)

Expanded `test/opendsc_release_tests.erl` with a valid-graph mutation that
removes the OTP component's locked source-repository reference and requires
release inventory validation to reject it. Added an upload-failure workflow
contract that verifies the publication step enables `set -euo pipefail`, runs
both expected `gh release upload` branches directly in the retry loop, and
does not convert a failed upload into success with `|| true`. Existing tests
cover invalid SemVer, tag/application/relx mismatches, non-main reachability,
compatibility mode, incomplete graph/group/shipped attribution, missing or
changed source references, and conflicting retry assets.

`rebar3 fmt --check test/opendsc_release_tests.erl` passed and the serialized,
one-scheduler `rebar3 eunit --module=opendsc_release_tests` run passed all 3
tests with 0 failures. This verifies local release contracts only; no hosted
workflow, tag, or release was run. T054 is complete; hosted release readiness
remains T060/T075 and overall baseline acceptance remains T069.

### T023 focused local runtime evidence (2026-11-05)

At revision `329f1b594a724627856d58c4a77ceda527ae81c1`, pinned OTP 29.1.2
and rebar3 3.28.0, ran
`rebar3 ct --suite opendsc_compat_SUITE --case inbound_ipv4,inbound_ipv6`
with `ERL_FLAGS="+S 1:1 +A 0"` and the scoped
`REBAR_BASE_DIR="_build/coverage-focused"`; both local loopback cases passed.
`rebar3 eunit --module opendsc_quality_tests` passed 2 tests with 0 failures
under the same serialized settings. These are focused local controls, not
fork-runner evidence, actual newer-OTP 29 compatibility, or the complete
controlled red/green workflow matrix. Only OTP 29.1.2 is installed on this
host; T023 remains open until the newer-runtime and fork IPv4/IPv6 criteria
are observed.

### T023 focused pinned rerun (2026-11-13)

At checked-out revision `535acbb2eedfb3aef94dda757971f201e2dc99b3` in a dirty
worktree, OTP 29.1.2/rebar3 3.28.0, `ERL_FLAGS="+S 1:1 +A 0"`, and
`REBAR_BASE_DIR=_build/coverage-focused`, `rebar3 eunit
--module=opendsc_quality_tests` passed 2/2 and
`rebar3 ct --suite test/diameter/opendsc_compat_SUITE --case
inbound_ipv4,inbound_ipv6` passed 2/2. Only the pinned OTP is installed;
newer-29 execution and fork-runner IPv4/IPv6 evidence remain unavailable.
These focused local results do not complete T023.

### Pages artifact validator checkout regression (2026-11-05)

The `pages-artifact` job now checks out `${{ github.sha }}` with the pinned
checkout action and `persist-credentials: false` before downloading the site
and invoking `scripts/verify_pages_metadata.sh`. A focused workflow contract
test verifies the checkout is scoped to the artifact job, uses the pinned
action and exact workflow revision, disables persisted credentials, and
precedes both artifact download and validation. The focused contract also
checks that metadata creation follows fresh combined coverage, is main-push
only, uses the coverage step output and exact checked-out `GITHUB_SHA`, and
verifies the result before upload. A deployment contract checks main-only
execution, serialized deployment, scoped Pages/OIDC permissions, artifact
metadata validation, and rejection of a stale `main` SHA before deploy.
`rebar3 fmt --check test/opendsc_pages_metadata_tests.erl` passed and the
focused EUnit module passed 4 tests with 0 failures. `ci.yml` parsed as YAML,
and the serialized
warning-fatal `rebar3 ex_doc --ex_doc scripts/ex_doc_strict.escript` build
passed after updating `docs/development/testing.md` to document the checkout.
This is local workflow/documentation validation only: no metadata artifact was
fabricated, and T052/T074 remain open pending fresh accepted-revision coverage
and hosted publication evidence.

### F2 closeout reassessment (2026-11-05)

At the start of this reassessment, the canonical checklist had 57 of 76 tasks
checked and 19 open. This index reconciles the then-open IDs against the
requirements and measured evidence; the later T067 traceability section records
the additional locally completed task:

| Open task(s) | Verified local state | Required closure evidence / blocker |
|---|---|---|
| T007 | Partial production graph, native/source/tool inventories, schema validation, and drift controls are implemented and have focused evidence above. | Complete authentic shipped/toolchain/source/generated-build attribution, including unresolved original compiler/template provenance and remaining vendored/SDK identities. |
| T010 | Native OSV v1 provider has live supported-package queries and negative service/input tests; real findings remain visible. | Complete supported advisory mapping and successful truthful all-group audit. Seven Ubuntu glibc advisories remain unresolved; do not filter or call the scan clean. |
| T016 | Formatter is configured; N10 CLI negative control is recorded. Full `rebar3 fmt --check` reports eight existing test files out of format. | Reformat all handwritten inputs in the required behavior-preserving formatting-only history unit and run the F1 validation. The current dirty F2 worktree cannot supply the isolated commit; no commit/PR is authorized. |
| T017 | No formatting-only merge hash exists in this branch history. | Maintainer-controlled merge and surviving main-history hash; never invent or substitute the current F2 base. |
| T023 | At `329f1b594a724627856d58c4a77ceda527ae81c1`, local OTP 29.1.2 IPv4/IPv6 compatibility and focused quality selectors passed (see above). | Actual newer stable OTP 29 runtime and fork-runner IPv4/IPv6 results; neither is available from this Windows checkout. |
| T031 | Policy, README link, and governance tests are present; quickstart records a maintainer report that private reporting is enabled. | Independently inspect the live private-reporting setting and verified route; no hosted setting was changed here. |
| T048 | Inventory/extras, warning-fatal site build, and links have focused passing evidence. CI creates metadata only from its fresh coverage step on the exact main-push SHA. | Accepted-revision and pinned-run coverage metadata cannot exist until accepted main and a fresh successful required coverage run. |
| T052 | Publication instructions, shared metadata validator, and its malformed/stale controls are documented and locally tested. | No real artifact was generated: this checkout has no fresh accepted combined coverage summary or accepted-main revision. T074 live-site evidence is separate. |
| T055 | Planner/update code reads both exact lock sources, deduplicates proposals, and exposes network/permission failures; the focused planner contract passed 12 tests in the recorded run. | Safe authoritative regeneration is still unavailable for OTP source/application metadata and supplemental package/native closures. Do not edit pins or create proposals without those exact resolver inputs. |
| T060 | Local update/release contracts and real supported Hex advisory controls are recorded. | A real reviewed, deduplicated hosted proposal, complete N9/N12 audit against supported inventory, and proposal/run URLs; requires maintainer authorization and T007/T010 closure. |
| T068 | The supplemental 2026-11-05 matrix records focused N1-N12 controls; 21 EUnit tests and 9 documentation CT cases passed on the prior fingerprinted snapshot. The affected cleanup/audit selectors were rerun after adding explicit fixture-root assertions (13 EUnit/0 failures; 9 CT/0 failures) and raw output is retained locally. Both independent N11 mutation/replay worktrees and N10's actual formatter CLI rejection/restoration are recorded separately. CI now uploads EUnit/CT raw logs on success or failure, but the workflow has not yet run on GitHub. | Complete exact per-subcase child exit/restoration evidence, refresh the full matrix on a stable snapshot, observe retained workflow artifacts, and run the real blocked smoke PR separately under T072. |
| T069 | Individual EUnit/CT and coverage-contract evidence is recorded, but ordinary EUnit/CT runs did not create fresh combined exports. A full EUnit run took 5,125 seconds (about 85 minutes). | One fresh, complete, serial baseline with all exports, all modules, at least 80% coverage, and the specified advisory compatibility. Do not infer this from separate historical runs or partial exports. |
| T071-T072 | Workflow source and exact check names are implemented and reviewed locally. | Register live check identities, apply/inspect protection and Pages/private-reporting settings, safely demonstrate rejection, and observe a defective PR blocked then closed unmerged. Hosted maintainer operations are not authorized here. |
| T073-T076 | Release, update, and Pages workflows are locally implemented; no accepted F2 PR/main, live site, tag, or release was created. | Protected acceptance merge, live exact-revision Pages, authorized immutable v0.1.0 release with complete downloadable BOM, and post-tag evidence PR. These are sequential maintainer/hosted gates. |

No evidence in this reassessment changes the explicit T051 shell-check waiver,
the T007/T010 readiness barrier, any accepted pin, or hosted repository state.

### Requirement and success-criteria traceability (T067)

This is an implementation/evidence reconciliation, not a declaration that F2
has passed. "Locally evidenced" describes repository artifacts and focused
checks; it does not substitute for the fresh accepted-revision baseline or
hosted observations. The owning task and remaining acceptance are identified
for every requirement.

| Requirement | Local implementation/evidence | Remaining acceptance |
|---|---|---|
| FR-001 | Apache-2.0 `LICENSE`, application metadata, README link, and ADR-0001 are present (T026, T043). | None locally identified. |
| FR-002 | Contribution and DCO policy is documented and locally checked (T027, T025). | Hosted review/merge enforcement is FR-006/T071. |
| FR-003 | Contributor Covenant v2.1 and the agreed enforcement contact are present (T028). | None locally identified. |
| FR-004 | Security policy names private reporting and response expectations (T029). | Verify private reporting is enabled and inspect its route (T031). |
| FR-005 | Keep a Changelog, F1/F2 Unreleased entries, and planned v0.1.0 policy are present (T030). | Actual release/version evidence is FR-026/FR-027 and T075. |
| FR-006 | Governance policy and workflow checks are implemented (T003, T027, T070). | Live protected-main settings, required checks, and safe rejection proof (T071-T072). |
| FR-007 | Pinned and advisory compatibility workflows are configured (T021-T022). | Fresh full accepted-revision results and actual newer-OTP/fork execution (T023, T069, T071-T073). |
| FR-008 | Workflow actions use full-SHA pins, dependencies use locks, and publication permissions are scoped (T006, T021, T070). | Verify on the accepted hosted runs and settings (T069, T071-T073). |
| FR-009 | Warning-as-error, xref and Dialyzer configuration plus focused negative fixtures exist (T013, T018, T070). | Full required baseline and consolidated N1/N2 evidence (T068-T069). |
| FR-010 | Combined coverage collection, fresh-export/module accounting, threshold enforcement, and contract tests exist (T014, T020). | One fresh complete combined EUnit/CT run meeting 80% (T069); none is claimed by the focused closeout checks. |
| FR-011 | Documentation, catalogue, README, example, and warning-fatal checks are wired and have focused negative-control evidence (T032-T050). | Fresh complete required run and consolidated N3/N4/N7/N8 evidence (T068-T069). |
| FR-012 | Shared inventory/audit implementation and fail-closed controls exist (T007-T010 progress above). | T007 completeness and T010 truthful all-group audit remain open; seven Ubuntu glibc advisories remain visible and unresolved. |
| FR-013 | Actions monitoring and reviewed-proposal workflow are configured (T053, T056). | T055 safe exact-lock regeneration and a real deduplicated proposal (T060); no proposal is claimed. |
| FR-014 | Formatter is configured and the N10 CLI negative control passed (T016 progress above). | Dedicated behavior-preserving formatting-only history change and resulting main hash (T016-T017). |
| FR-015 | Opaque nominal identities flow through production consumers; the controlled mutation and focused identifier test passed (T015, T019; bounded checks above). | None locally identified; complete integrated baseline remains T069. |
| FR-016 | Both bounded generated-input paths, replay support, and normal CT integration are implemented (T061-T066). | Fresh complete run and consolidated scenario evidence (T068-T069). |
| FR-017 | README structure/status checker and roadmap alignment are implemented and locally checked (T047, T049); the current README, roadmap, and changelog still report F2 in progress. | Reconfirm status on accepted main before merge (T073); no accepted F2 status is advertised. |
| FR-018 | Public module/function/type/callback documentation checks and missing-doc controls are implemented (T032, T036, T046, T049). | Fresh complete required baseline (T069). |
| FR-019 | Shared schema and exact configuration-property/reader checks and user reference are implemented (T035, T046, T049). | Fresh complete required baseline (T069). |
| FR-020 | Module and Markdown executable-example execution and negative controls are implemented (T033, T045, T049). | Fresh complete required baseline (T069). |
| FR-021 | Event definitions and deterministic generated catalogue/check are implemented with drift controls (T034, T037-T038, T049); the current generated bytes match the source registry. | The ordinary check correctly rejects the candidate's untracked catalogue until it is in repository history; fresh required-run evidence remains T069. |
| FR-022 | Required documentation structure and future-feature placeholders are inventoried; the threat model/release guide are present (T042, T044, T059, T065). | Fresh complete site/inventory validation and publication acceptance (T048, T069, T074). |
| FR-023 | ExDoc extras, warning-fatal build, and main-only Pages workflow are implemented (T048, T051). | Accepted-main metadata, actual publication, live-site and stale-run evidence (T052, T074). |
| FR-024 | Six initial MADR decision records are present (T043). | None locally identified. |
| FR-025 | Substantive F1 threat model documents current controls and residual risks (T065). | None locally identified; do not infer protections outside F1 scope. |
| FR-026 | Release verifier/workflow, retry controls, and inventory generation are implemented (T054, T057-T058). | Complete T007 inventory plus accepted tag's attached/reconciled BOM and source-inventory references (T075). |
| FR-027 | Release, Pages, and governance mechanisms are implemented locally. | Actual v0.1.0 release/BOM, live docs site, and inspected hosted protections/private reporting (T031, T071, T074-T075). |
| FR-028 | Local negative-control fixtures/tests cover multiple N1-N12 classes; T064 records isolated N11 replay evidence (T049, T064). | T068's complete scenario/revision/cleanup record and a real defective smoke PR observed blocked and closed unmerged (T068, T072). |
| FR-029 | F1 behavior is preserved in the implementation scope; T051's local result and production-deployment limitation are documented (T001, T024, T029). | Fresh full F1 regression evidence in the complete baseline (T069); do not overstate local T051 validation as production-deployment acceptance. |

| Success criterion | Local implementation/evidence | Remaining acceptance |
|---|---|---|
| SC-001 | Required checks and most local negative-control mechanisms are implemented. | All required checks on accepted main, complete N1-N12 evidence, and hosted red smoke PR (T068-T073). |
| SC-002 | Coverage collection and strict 80% threshold are implemented and contract-tested. | Fresh complete combined coverage result at or above 80% (T069). |
| SC-003 | Governance documents and six ADRs are present. | Live private-reporting and protected-main settings verified (T031, T071). |
| SC-004 | Documentation structure, API/schema/example/catalogue/status checks are implemented and focused checks pass. | Complete fresh acceptance baseline and published-site check (T048, T069, T074). |
| SC-005 | Pages workflow and metadata/stale-deploy controls are implemented. | Live accepted-revision site and hosted failure/stale-run observations (T074). |
| SC-006 | Release workflow and shared inventory machinery are implemented. | Complete accepted-release graph, attached downloadable BOM, transitive accounting and source inventory reconciliation (T007, T075). |
| SC-007 | Both fuzz paths, production-boundary mutations, replay helpers and restoration evidence are implemented (T062-T066). | Fresh full required run and consolidated evidence record (T068-T069). |
| SC-008 | F1 behavior-preservation and T051's verified local result/limitation are retained. | Fresh full F1 regression results; production-deployment acceptance remains outside the local T051 evidence (T069). |

The README, roadmap, and changelog consistently describe F2 as in progress with
acceptance gates open. On 2026-11-05, `escript scripts/check_readme.escript
--check` passed, the documentation suite passed all 9 cases, and catalogue
bytes were compared through `gen_catalogues.escript --check` using a temporary
shadow Git index; the repository index and worktree were not staged or changed.
The ordinary catalogue command correctly refuses the present untracked
`docs/operations/log-events.md`, so this comparison proves byte freshness only,
not tracked-output acceptance. Existing T049/T070 records provide the focused
inventory and workflow/action-pin checks. No accepted revision, complete
advisory audit, combined-coverage result, hosted setting, smoke-PR result, live
site, or release is inferred here. T067 reconciliation is complete as a
truthful status map; the canonical checklist is now 58/76 checked, with 18
open tasks. All incomplete outcomes remain open under their owning tasks.

### Bounded serialized closeout checks (2026-11-05)

At base revision `329f1b594a724627856d58c4a77ceda527ae81c1` with the F2
worktree changes present, OTP 29.1.2, and `ERL_FLAGS="+S 1:1 +A 0"`, these
focused checks were run sequentially using the default `_build` directory:

| Command | Result |
|---|---|
| `rebar3 eunit --module opendsc_identifier_tests` | 1 test, 0 failures; the expected default Dialyzer PLT was present and the mutation fixture reported both forbidden identifier substitutions. |
| `rebar3 eunit --module opendsc_coverage_tests,opendsc_quality_tests` | 3 tests, 0 failures. |
| `rebar3 ct --suite opendsc_docs_SUITE` | 9 tests, 0 failures. |

These are focused contract results only. They do not create fresh EUnit/CT
coverage exports or satisfy the complete combined-coverage baseline, T068's
full N1-N12 evidence record, or any T007/T010 or hosted acceptance gate.

### Supplemental negative-control execution (T068 partial, 2026-11-05)

The following checks ran sequentially at revision
`329f1b594a724627856d58c4a77ceda527ae81c1` with the dirty F2 source snapshot
SHA-256 `03288f2ed23f7bbd52d2fabe568e139d7e140a7ba47f793704c89d9c6f2069fb`
(224 tracked and non-ignored untracked files, computed from sorted path and
per-file SHA-256 entries), rebar3 3.28.0 / OTP 29 / ERTS 17.1.1, and
`ERL_FLAGS="+S 1:1 +A 0"`. Each harness command exited 0;
for negative controls, this means the test assertions observed the expected
rejection, not that the intentionally defective input was accepted.

| Requirement/scenario | Controlled condition exercised | Actual result |
|---|---|---|
| N1 | Compiler warning under the warning-as-error contract (`test/opendsc_quality_tests.erl`; T013 evidence above) | Focused quality assertions passed; expected rejection observed. |
| N2a-d | Undefined, deprecated, unsafe, and undocumented calls (`test/opendsc_quality_tests.erl`; T013 evidence above) | Focused xref assertions passed for all four categories; expected rejections observed. |
| N3a | Incorrect module doctest (`test/opendsc_examples_tests.erl`, `test/fixtures/examples/example_contract_wrong.erl.src`) | The negative assertion observed `ct_doctest:module/3` raise `{1, errors}`; the fixture module is unloaded and its owned temporary tree removed in `after`. |
| N3b | Incorrect Markdown guide example (`test/opendsc_examples_tests.erl`, `test/fixtures/examples/wrong.md`) | The negative assertion observed `ct_doctest:file/2` raise `{1, errors}`; the committed fixture is not modified. |
| N4a | Missing public module/function/type/callback documentation (`test/opendsc_docs_SUITE.erl`, `test/fixtures/documentation-contracts/missing_api_docs.erl.src`) | Documentation negative-control assertions passed and detected each missing public entry. |
| N4b-c | Configuration reference missing and extra parameter rows (`test/opendsc_docs_SUITE.erl`) | The CT negative-control assertions passed; both row-set mismatches were rejected. |
| N5 | Controlled peer-id/realm-to-host type confusion (`test/fixtures/quality/identifier_confusion.erl.src`, exercised by `test/opendsc_identifier_tests.erl`) | On revision `329f1b594a724627856d58c4a77ceda527ae81c1`, OTP 29.1.2 / ERTS 17.1.1 / rebar3 3.28.0, `rebar3 eunit --module opendsc_identifier_tests` passed (1 test, 0 failures). Its direct `dialyzer:run` assertion observed `warn_contract_types` / `invalid_contract` for both `peer_id_as_host/1` and `realm_as_host/3`; the test's `after` cleanup removed its temporary fixture tree. Focused-input fingerprint: `52dd9f24511f76242ea90508dc1c37e6bee4d06e5761e454fb0e55cddde48e0f`. |
| N6 | Below-80% coverage and exact-80% boundary (`test/opendsc_coverage_tests.erl`) | Coverage contracts passed: below-threshold rejected and the exact boundary accepted. |
| N7 | Event definition changed without a matching catalogue (`test/opendsc_catalogue_tests.erl`) | Catalogue controls passed; expected drift rejection asserted. |
| N8 | README feature status inconsistent with roadmap (`test/opendsc_catalogue_tests.erl`, `scripts/check_readme.escript`) | Catalogue/status EUnit controls passed; standalone `escript scripts/check_readme.escript --check` also passed on the current consistent files. |
| N9 | Known-vulnerable `hackney@1.20.1` inventory (`test/opendsc_dependency_tests.erl`) | The audit assertion observed exit 1 and reported `GHSA-vq52-99r9-h5pw`; the separate `proper@1.5.0` fixture remains clean. This does not establish a clean T010 audit. |
| N10 | Misformatted source (`test/opendsc_quality_tests.erl` and actual CLI control) | Actual CLI rejected the isolated malformed copy with exit 1; formatting restored it and the second check exited 0, as detailed above. |
| N11a-b | Invalid peer-file and admission-boundary regressions | Both detached-worktree mutations were independently detected and replayed; restoration and subsequent clean fuzz results (5/5, with required trial counts) are recorded under T064 above. |
| N12a | Advisory service unavailable (`test/opendsc_osv_tests.erl`) | The provider negative control observed exit 2 with outcome `error` and the service-unavailable diagnostic. |
| N12b | Unsupported inventory source (`test/opendsc_dependency_tests.erl`) | The audit negative control observed exit 2 and wrote an `error` report rather than `clean`. |

The five focused invocations comprised 21 EUnit tests and 9 documentation CT
cases, all passing with zero failures:

| Focused command | Observed result |
|---|---|
| `rebar3 eunit --module opendsc_quality_tests,opendsc_identifier_tests,opendsc_coverage_tests,opendsc_governance_tests` | 5 tests, 0 failures |
| `rebar3 ct --suite opendsc_docs_SUITE` | 9 cases, 0 failures |
| `rebar3 eunit --module opendsc_osv_tests` | 1 test, 0 failures |
| `rebar3 eunit --module opendsc_dependency_tests` | 1 test, 0 failures |
| `rebar3 eunit --module opendsc_examples_tests,opendsc_events_tests,opendsc_catalogue_tests,opendsc_doctest_tests,opendsc_ex_doc_tests` | 14 tests, 0 failures |

The separate N10 CLI and N11 replay evidence is linked above and was not
rerun as part of this batch. In N4, the documentation test's `after` cleanup
unloads the temporary fixture module and removes its owned fixture tree. The
test summary above is preserved in the session's execution history, but raw
logs were not captured as workflow artifacts; this matrix records test
assertions and expected outcomes, not independent per-case child-process
statuses or cleanup confirmation for every fixture. Therefore this is
additional local evidence, not completion of T068, the fresh combined-coverage
baseline T069, or any T007/T010 or hosted acceptance gate.

N5's focused assertion was revalidated separately on the same worktree
revision and toolchain after the matrix run; this confirms the required
static-analysis failure for both confused identifier contracts, not merely
runtime identifier behavior. It does not replace the required full-run
negative-evidence artifact or the other T068 per-subcase records.

### Focused native-lock regression follow-up (2026-11-05)

After prior broader tooling runs cancelled this generator while it waited for
an expected-error child command, the isolated native-lock generator was rerun
sequentially on the Windows host with pinned OTP 29.1.2 / rebar3 3.28.0 and
`ERL_FLAGS="+S 1:1 +A 0"`:

```text
rebar3 eunit --generator opendsc_tooling_tests:native_lock_test_
Result: 1 test, 0 failures; 882.787 seconds.
```

No source or test change was needed for this rerun. It establishes a passing
focused native-lock generator, not a passing full tooling module or fresh
combined coverage run; the long runtime and prior intermittent child-process
failures remain relevant when scheduling future validation. T007/T010 and the
complete T069 baseline remain open.

### Authoritative Ubuntu glibc advisory recheck (2026-11-05)

Read-only GETs to the official OSV vulnerability API on 2026-11-05 returned
all seven records for the locked Ubuntu 24.04 LTS source package `glibc` /
binary `libc6` version `2.39-0ubuntu8.9`. Each Noble affected range has
`introduced=0` and no `fixed` event. Canonical's CVE tracker was also queried
directly; its status is recorded separately below because `Ignored` and
`Needs evaluation` are not fixed-package evidence. Tracker requests that
timed out are explicitly not represented as a Canonical disposition.

| Advisory | OSV record (last modified) | Canonical Ubuntu 24.04 disposition observed 2026-11-05 |
|---|---|---|
| `UBUNTU-CVE-2016-20013` | [OSV](https://api.osv.dev/v1/vulns/UBUNTU-CVE-2016-20013), 2026-09-10 | [Ubuntu CVE tracker](https://ubuntu.com/security/CVE-2016-20013): Ignored for Noble; no fixed version stated. OSV still matches the pinned source version. |
| `UBUNTU-CVE-2026-18374` | [OSV](https://api.osv.dev/v1/vulns/UBUNTU-CVE-2026-18374), 2026-09-10 | [Ubuntu CVE tracker](https://ubuntu.com/security/CVE-2026-18374): Vulnerable for Noble; no fixed version stated. |
| `UBUNTU-CVE-2026-8674` | [OSV](https://api.osv.dev/v1/vulns/UBUNTU-CVE-2026-8674), 2026-09-24 | Canonical tracker request timed out; OSV still matches the pinned source version and has no fixed event. |
| `UBUNTU-CVE-2026-86805` | [OSV](https://api.osv.dev/v1/vulns/UBUNTU-CVE-2026-86805), 2026-09-25 | [Ubuntu CVE tracker](https://ubuntu.com/security/CVE-2026-86805): Needs evaluation for Noble; an upstream patch is listed, but no fixed Noble package version is stated. |
| `UBUNTU-CVE-2026-89092` | [OSV](https://api.osv.dev/v1/vulns/UBUNTU-CVE-2026-89092), 2026-09-25 | [Ubuntu CVE tracker](https://ubuntu.com/security/CVE-2026-89092): Vulnerable for Noble; no fixed version stated. |
| `UBUNTU-CVE-2026-95818` | [OSV](https://api.osv.dev/v1/vulns/UBUNTU-CVE-2026-95818), 2026-09-25 | [Ubuntu CVE tracker](https://ubuntu.com/security/CVE-2026-95818): Needs evaluation for Noble; an upstream patch is listed, but no fixed Noble package version is stated. |
| `UBUNTU-CVE-2026-97399` | [OSV](https://api.osv.dev/v1/vulns/UBUNTU-CVE-2026-97399), 2026-10-01 | [Ubuntu CVE tracker](https://ubuntu.com/security/CVE-2026-97399): Needs evaluation for Noble; the tracker note describes a Power8-specific issue and no fixed Noble package version is stated. |

This evidence establishes that no authoritative fixed Noble package version
for the pinned source version was found in the queried OSV records or tracker
pages. It does **not** assert that Canonical classifies all seven as
`Vulnerable`: one is `Ignored`, several are `Needs evaluation`, and one
tracker lookup timed out. Per the selected fail-closed policy, these
distinctions do not authorize suppressing an OSV result, changing the pin, or
claiming a clean audit. The 2026-11-03 local `apt-cache policy` observation
also had installed and candidate `libc6` both at `2.39-0ubuntu8.9`; it is
historical repository-metadata evidence, not a fresh apt-index check on this
Windows host. A fix for another Ubuntu series (including 26.04) is not a fix
for the locked Ubuntu 24.04 base.

### F3 sequencing disposition (2026-11-05)

By explicit user direction, every currently open F2 task is nonblocking for
F3 refinement and isolated implementation. The exact open IDs and scope
boundaries are recorded in `tasks.md` and `closeout-plan.md`. This does not
change F2 acceptance or permit integration to `main` before the roadmap's F2
dependency is met. T007/T010 remain fail-closed for F2 inventory, audit, and
release readiness; the glibc records above remain unresolved under the
no-suppression/no-waiver policy. No F3 work was started in this F2 worktree.

### Serialized timeout and coverage baseline (2026-11-05)

On the Windows development host at worktree revision
`329f1b594a724627856d58c4a77ceda527ae81c1`, with OTP `29.1.2`, rebar3
`3.28.0`, and serialized Erlang workers (`ERL_FLAGS="+S 1:1 +A 0"`), the
fresh scoped sequence produced:

| Check | Result |
|---|---|
| Strict OTP check | Passed |
| Repository-wide `rebar3 fmt --check` | Failed on eight existing files: `opendsc_validator_build_tests.erl`, `opendsc_test_peer.erl`, `opendsc_log_tests.erl`, `opendsc_peer_SUITE.erl`, `opendsc_doctest_tests.erl`, `opendsc_config_tests.erl`, `opendsc_capture_handler.erl`, and `opendsc_compat_SUITE.erl` |
| Compile, xref, Dialyzer | Passed |
| Dependency check and audit | Both returned 2 because native/shipping attribution, build-toolchain/source provenance, and full inventory integration/proof remain incomplete; no clean audit is claimed |
| Full EUnit with coverage | 110 tests, 0 failures; 3383.120 seconds (56m23s) |
| Common Test with coverage | 113 tests passed |
| Fresh combined handwritten-core coverage | 91.47% (676/739 executable lines); the 80% threshold passed |

This was one serialized coverage run, not complete T069 evidence: the
repository-wide formatter check failed, T007/T010 remain incomplete, and the
T069 matrix also requires other core, documentation, fuzz, and F1 regression
evidence. The timeout cleanup regression below was added after this EUnit run
started, so it was validated separately rather than counted in the 110 tests.

The relevant subprocess limits remain finite: `profiles_test_` and
`native_lock_test_` each have an EUnit limit of 1800 seconds; the tooling
helper allows 600 seconds for `dependencies.escript`, 180 seconds for
`check_otp.escript`, and 60 seconds for other commands. `parallel_commands/1`
defaults to 30 seconds; the native-isolation and concurrent-SBOM cases use
180 and 120 seconds respectively. The inventory helper's child-port deadline
is 60 seconds, with up to two retries for the specific Windows child-VM
initialization exit code. The full EUnit run passed without hitting its
profile/native-lock generator limits.

The timeout review found that `parallel_commands/2` raised on its group
deadline but did not cancel its still-running worker processes. Those workers
could retain child ports with a 600-second deadline and overlap later tests.
It now terminates outstanding workers and waits up to five seconds for each
worker exit before re-raising the original failure. The focused
`parallel_commands_timeout_cleanup_test_` passed (1 test, 0 failures,
1.087 seconds), and `rebar3 fmt --check test/opendsc_tooling_tests.erl` passed.
No existing test timeout or acceptance threshold was raised or disabled.

The `quality-pinned` CI job has a 45-minute overall limit on `ubuntu-24.04`;
this Windows run's EUnit alone exceeded that limit. The different CI runner
means this local measurement does not prove a CI timeout failure, and no
hosted runtime evidence justifies changing that job limit. Do not attribute
the long local run to CPU saturation alone: sampled Erlang parent CPU time
was modest, while subprocess work continued serially.

### Focused closeout verification after formatting preparation

The current worktree remains at commit
`329f1b594a724627856d58c4a77ceda527ae81c1`; OTP is 29.1.2, rebar3 is 3.28.0,
and Erlang workers were serialized with `ERL_FLAGS="+S 1:1 +A 0"`. The
implementation-source fingerprint is
`cf9f1fd7850f6aef03297688aa36dd8314bc53c6f71af6051a44999ccb7889fa`,
computed as SHA-256 over sorted `path + per-file SHA-256` entries for all
tracked and non-ignored untracked files under `src/`, `test/`, `scripts/`, and
`config/`, plus `.tool-versions`, `rebar.config`, and `rebar.lock`.

The repository-wide formatter command now passes. A standalone
`format-only-f1.patch` was prepared against the accepted F1 base `5548432`;
it changes only the six F1 files that were unformatted in that base:
`opendsc_test_peer.erl`, `opendsc_log_tests.erl`, `opendsc_peer_SUITE.erl`,
`opendsc_config_tests.erl`, `opendsc_capture_handler.erl`, and
`opendsc_compat_SUITE.erl`. The other two files among the eight failures in
the current dirty F2 worktree are already formatted in the F1 base and their
formatting differences belong to later F2 edits, not the standalone F1 patch.
The patch applies cleanly to the F1 file set, the resulting eight-file
candidate passes `rebar3 fmt --check`, and Erlang lexical token streams are
identical before/after formatting for all eight files. Patch SHA-256:
`8856aa47ca0af4d8be22498bfffbfe89b60d76b70fce32c5a75794359cdefc85`.
This validates formatting isolation only; F1 compile/xref/Dialyzer/EUnit/CT/
coverage validation and a real format-only history/merge are still required
for T016/T017.

Focused N-control commands were rerun serially and their raw local console
outputs are retained in the ignored workspace files
`specs/002-governance-ci/evidence/t068-local-negative-controls.log` and
`specs/002-governance-ci/evidence/post-format-focused-verification.log`.
Results:

| Command group | Result |
|---|---|
| `opendsc_quality_tests`, `opendsc_identifier_tests`, `opendsc_coverage_tests`, `opendsc_governance_tests` | 5 EUnit tests, 0 failures |
| `opendsc_docs_SUITE` | 9 Common Test cases passed |
| `opendsc_examples_tests`, `opendsc_events_tests`, `opendsc_catalogue_tests`, `opendsc_doctest_tests`, `opendsc_ex_doc_tests` | 14 EUnit tests, 0 failures |
| `opendsc_dependency_tests` | 1 EUnit test, 0 failures; vulnerable fixture was detected, not accepted as clean |
| `opendsc_osv_tests` | 1 EUnit test, 0 failures; unavailable/invalid-CA service response remained an error |
| `opendsc_pages_metadata_tests` | 4 EUnit tests, 0 failures |
| `opendsc_update_tests` | 12 EUnit tests, 0 failures |
| `parallel_commands_timeout_cleanup_test_` | 1 EUnit test, 0 failures |
| Isolated N10 malformed-source formatter CLI control | Expected exit 1; temporary fixture removed; subsequent repository-wide formatter check exited 0 |
| `rebar3 fmt --check`; `git diff --check` | Both exit 0; Git emitted only existing LF-to-CRLF working-copy warnings |

These are focused local runs, not uploaded workflow artifacts. N11's detached
mutation/replay controls were not repeated or captured in this run, and the
local logs do not prove every subcase's independent cleanup/child exit status.
T068 remains open for its complete per-subcase evidence and retained CI
artifacts; T069 was not rerun. No full-suite or audit acceptance is claimed.

### Exact Git-source OSV audit identity (2026-11-05)

The OSV v1 query API supports a commit-only query (`{"commit":"<full commit>"}`)
without a package/version request. `scripts/dependencies.escript` now maps
bundled components only when they carry an exact 40-character lowercase Git
revision and an HTTPS GitHub repository. The audit report records a canonical
`pkg:github/<owner>/<repository>@<revision>` identity and sends the exact
commit-only query; unsupported hosts and malformed revisions remain exit-2
errors. No `pkg:hex` identity is assigned to an OTP or source component.

The pinned OTP commit
`d199a49a01a2079afb6f2c5c9ae047cd4555e68d`, rebar3 commit
`183065cc3f7ec5a9d9d4936f7e1df6246178df40`, and validator-source commit
`b3cfa4b0edc356dad07e0b6e7ab6da0a94af0246` were each queried at
`https://api.osv.dev/v1/query`; none returned advisory IDs. The focused
`rebar3 eunit --module opendsc_dependency_tests` run passed (1 test, 0
failures, 139.090 seconds), including a live OTP commit query and negative
controls for an unsupported repository and malformed revision.

This adds supported source-commit coverage without changing pins, the
completeness guard, advisory policy, or the inventory. At the time of this
reconciliation, static comparison of the recorded 126-component Linux graph
against the implemented OSV mappings left three exact unsupported query
identities:

* `dotnet-sdk` 10.0.403: verified distribution URL and SHA-512, but no
  OSV-supported package ecosystem/PURL or exact source commit.
* The shipped `opendsc` release component: its source is recorded as
  `bundled:release:opendsc`, but the dirty working tree has no immutable source
  revision that identifies the built bytes.
* Shipped `release-root-files`: its reviewed manifest digest identifies the
  generated files, but no exact source revision ties them to a repository
  tree.

The remaining recorded components map through Hex, NuGet, Go, Ubuntu 24.04
source-package/version, or exact GitHub-commit queries. This is static
reconciliation, not a production audit result: `check`, `sbom`, and `audit`
still stop at `require_complete_inventory/1` before these mappings are
exercised on the full graph. Do not omit these components, invent source
commits, or treat artifact hashes as advisory identities. The dotnet-sdk gap
listed here is superseded by the exact official source-tag mapping documented
below. The two first-party shipped gaps remain unresolved. The seven Ubuntu
glibc findings remain unfiltered. F2 does not require signed release
attestations or original compiler/template authentication; this does not relax
exact source, lock, artifact, integrity, group, dependency-edge, or shipped
evidence. T007/T010 remain open.

### Quality-fixture cleanup assertions (2026-11-05)

`test/opendsc_quality_tests.erl` now asserts that the temporary roots used by
the compiler-warning and xref negative controls are absent after their cleanup
blocks run. `rebar3 fmt --check test\opendsc_quality_tests.erl` passed, and
`ERL_FLAGS="+S 1:1 +A 0" rebar3 eunit --module opendsc_quality_tests` passed
both tests (0 failures, 0.398 seconds); raw output is retained in
`specs/002-governance-ci/evidence/t068-quality-cleanup.log`. The earlier
38-test/9-case matrix and
raw logs used source fingerprint `cf9f1fd...`, before this test-only change;
this focused rerun does not replace a refreshed all-subcase T068 evidence
matrix or its missing N11/CI artifacts.

### T010 explicit unsupported-identity controls (2026-11-05)

`test/opendsc_dependency_tests.erl` now includes the three statically
reconciled full-graph identities that lack a supported OSV query:
`dotnet-sdk` 10.0.403, shipped `opendsc`, and shipped `release-root-files`.
Each must return exit 2 with an error naming the component; none may produce a
clean report. `rebar3 fmt --check test\opendsc_dependency_tests.erl` passed,
and the serialized `ERL_FLAGS="+S 1:1 +A 0" rebar3 eunit --module
opendsc_dependency_tests` run passed (1 test, 0 failures, 152.257 seconds).
The positive OTP commit query and malformed/unsupported Git-source controls
remain in the same selector. This test preserves the fail-closed barrier; it
does not make the unsupported components auditable or satisfy T007/T010.

### Focused T068 rerun after local closeout (2026-11-05)

After the cleanup assertions and unsupported-identity controls were present,
the affected selectors were rerun serially on the current Windows worktree
with OTP 29.1.2, rebar3 3.28.0, and `ERL_FLAGS="+S 1:1 +A 0"`:

| Command | Result |
|---|---|
| `rebar3 fmt --check` | Passed; all matched files use erlfmt style. |
| `rebar3 eunit --module opendsc_quality_tests` | 2 tests, 0 failures; 0.542 seconds. |
| `rebar3 eunit --module opendsc_dependency_tests` | 1 test, 0 failures; 143.681 seconds. |

Raw command output is retained in the ignored local artifact
`specs/002-governance-ci/evidence/t068-closeout-current.log`. For these focused
runs, the source snapshot fingerprint is
`db55491536470865b5da632f3090722a750b0f7aad1bda6d96ab834e6eefa72e`,
computed as SHA-256 over sorted `path<TAB>file-SHA256<LF>` entries for the 116
tracked and non-ignored untracked paths under `src/`, `test/`, `scripts/`, and
`config/`, plus `.tool-versions`, `rebar.config`, and `rebar.lock`. This is a
fingerprint for the focused source snapshot, not evidence that every N1-N12
subcase was rerun on it. It does not replace the per-subcase cleanup/status
matrix or CI artifact retention required by T068, nor the fresh combined
coverage run required by T069.

### T068 fixture-cleanup assertions and CI log retention (2026-11-05)

The N3-N9 negative-control helpers now assert that their uniquely owned
temporary roots are absent after cleanup in `opendsc_examples_tests`,
`opendsc_docs_SUITE`, `opendsc_coverage_tests`, `opendsc_catalogue_tests`,
`opendsc_identifier_tests`, and `opendsc_dependency_tests`. The focused
selectors passed serially:

| Command | Result |
|---|---|
| `rebar3 eunit --module opendsc_identifier_tests,opendsc_coverage_tests,opendsc_catalogue_tests,opendsc_dependency_tests,opendsc_examples_tests` | 13 tests, 0 failures; 513.932 seconds. |
| `rebar3 ct --suite opendsc_docs_SUITE` | 9 cases passed. |
| `rebar3 fmt --check` | Passed. |

Raw output is retained locally in the ignored files
`specs/002-governance-ci/evidence/t068-cleanup-assertions-eunit.log` and
`specs/002-governance-ci/evidence/t068-cleanup-assertions-ct.log`. These runs
used source fingerprint
`8936e3edb5a404a6e1f49d542d5fb7136c0d5f2b4c8ca0ab9fe457de6f75dd8a`
(116 sorted source/lock paths; the hashing procedure is specified in the
preceding T068 rerun entry).

`.github/workflows/ci.yml` now tees the required EUnit and Common Test output
to `f2-evidence/eunit.log` and `f2-evidence/common-test.log`, then uploads
those logs on success or failure as a run- and attempt-specific artifact with
14-day retention. The workflow YAML and artifact-step contract passed local
validation; no hosted workflow was run, so no uploaded artifact or retention
is claimed. T068 remains open for its complete per-subcase evidence and
observed CI artifact, including the separate N11 mutation/replay evidence.

### T016 isolated F1 formatting-candidate validation (2026-11-05)

The standalone formatting patch
`specs/002-governance-ci/format-only-f1.patch` was applied in a temporary
detached worktree at the accepted F1 revision
`5548432582630b86177b36a83ab06299e559a632`. The candidate contained exactly
the six formatter-only test-file changes; `git diff --check` passed.
With OTP 29.1.2 / ERTS 17.1.1 / rebar3 3.28.0 and serialized schedulers
(`ERL_FLAGS="+S 1:1 +A 0"`), the required local F1 checks passed:

| Check | Result |
|---|---|
| `rebar3 compile` | Passed. |
| `rebar3 xref` | Passed. |
| `rebar3 dialyzer` | Passed; analyzed 11 project files. |
| `rebar3 eunit --cover` | 41 tests, 0 failures (11.115 seconds). |
| `rebar3 ct --cover` | 99 cases passed. |
| `rebar3 cover --min_coverage=80` | 90% total combined EUnit/Common Test coverage; threshold passed. |
| `git diff --check` | Passed; candidate contains only the six formatter patch files. |

`rebar3 fmt --check` was also attempted inside the clean F1 worktree, where
the formatter prerequisite is not configured (`Command fmt not found`).
The six-file patch had already passed the locked formatter check in a clean
copy and token-equivalence comparison recorded above; the full current F2
worktree formatter check also passes. No formatter dependency or manifest
change was added to the isolated F1 candidate because T016 requires those
prerequisites to be delivered separately. F1 T051 was not yet completed at
the time of this validation; it was later passed in the local Linux run
recorded at the top of this guide, with its production-deployment limitation
preserved. The temporary worktree was removed after validation. These local
results do not perform or claim the dedicated
format-only commit/PR/merge required to close T016/T017.

### T007/T010 .NET SDK source attribution (2026-11-05)

The official [.NET source-build notice for SDK 10.0.403](https://github.com/dotnet/source-build/discussions/5676)
specifies the `dotnet/dotnet` tag `v10.0.403` as the source-build tag. The
[GitHub tag-ref API](https://api.github.com/repos/dotnet/dotnet/git/ref/tags/v10.0.403)
resolves it to exact commit
`5a2162bea6845eabc1fc721624a43568c65db3b1`. A direct OSV v1 commit query for
that repository/commit returned an empty vulnerability list; the actual
dependency-test path now also checks that the graph maps to
`pkg:github/dotnet/dotnet@5a2162bea6845eabc1fc721624a43568c65db3b1` and sends
the exact commit query.

`config/validator-build.config` now pins the SDK source repository, tag, and
commit alongside the unchanged platform archive URLs and SHA-512 digests.
`config/tooling.lock` pins the updated recipe SHA-256
`09d9bc04c6829cc74c91e43a3c3b05ed25c786199a79b1a0a165625bce7b4389`.
`scripts/dependencies.escript` validates the GitHub source identity, full
commit, and tag/version relationship, then carries those attributes into the
SDK graph component; it does not infer a NuGet package identity or treat the
archive checksum as an advisory identity.

Focused validation passed serially with OTP 29.1.2 / ERTS 17.1.1 / rebar3
3.28.0 and `ERL_FLAGS="+S 1:1 +A 0"`:

| Command | Result |
|---|---|
| `rebar3 eunit --generator opendsc_tool_inventory_tests:validator_recipe_test_` | 1 test, 0 failures; exact source/tag/revision and malformed-source controls passed. |
| `rebar3 eunit --generator opendsc_tool_inventory_tests:validator_source_test_` | 1 test, 0 failures; graph/recipe attribution propagated to the SDK component. |
| `rebar3 eunit --module opendsc_dependency_tests` | 1 test, 0 failures; live commit mapping/query succeeded, while the two unsupported first-party source identities remained exit-2 errors. |

This removes `dotnet-sdk` 10.0.403 from the known unsupported audit identities
for this graph. It does not prove complete production graph reconciliation:
actual production commands still stop at the fail-closed completeness guard.
The shipped OpenDSC and release-root source revisions remain unavailable
without an accepted immutable source revision; all seven Ubuntu Noble glibc
findings remain visible and unresolved. No package pin, advisory, or release
policy was changed.

### SDK source-attribution focused recheck (2026-11-05)

After correcting a test-variable shadowing error in the CycloneDX property
assertion, the following serialized checks passed on OTP 29.1.2 / ERTS 17.1.1 /
rebar3 3.28.0 with `ERL_FLAGS="+S 1:1 +A 0"`:

| Command | Result |
|---|---|
| `rebar3 eunit --generator opendsc_tool_inventory_tests:validator_source_test_` | 1 test, 0 failures in 39.861 seconds; the generated SDK component retained the exact source-repository/tag/commit properties. |
| `rebar3 eunit --generator opendsc_tool_inventory_tests:validator_recipe_test_` | 1 test, 0 failures in 1.748 seconds; the source-build recipe and malformed-source controls passed. |
| `rebar3 eunit --module opendsc_dependency_tests` | 1 test, 0 failures in 181.124 seconds; the live SDK commit mapping/query passed and unsupported first-party identities remained errors. |
| `rebar3 fmt --check` | Passed; all matched Erlang files use the configured formatter. |
| `git diff --check` and recipe-lock digest comparison | Passed; `config/validator-build.config` SHA-256 matched `config/tooling.lock` (`09d9bc04c6829cc74c91e43a3c3b05ed25c786199a79b1a0a165625bce7b4389`). |
| `rebar3 ex_doc --ex_doc scripts/ex_doc_strict.escript` | Completed successfully with the warning-fatal wrapper. |
| `escript scripts/check_readme.escript --check` | Passed; README structure, feature statuses, and release claims are consistent. |
| `escript scripts/gen_catalogues.escript --check` | Correctly rejected the still-untracked `docs/operations/log-events.md`; a non-mutating `--print` byte comparison matched the generated catalogue exactly. Do not stage or claim the tracked-output gate passed until the accepted change is in Git history. |

These focused checks validate only the SDK attribution change; they are not a
fresh full EUnit/CT/coverage run and do not close T007, T010, or T069. The
production inventory completeness barrier and all seven unfiltered Ubuntu
Noble glibc findings remain unchanged.

### F2 continuation evidence (2026-11-09)

The local OTP installation is `/home/opendsc/otp/29.1.2`; adding its `bin`
directory to `PATH` restored the pinned toolchain for these checks. The
toolchain reported OTP 29 / ERTS 17.1.1 and rebar3 3.28.0.

| Command | Result |
|---|---|
| `PATH=/home/opendsc/otp/29.1.2/bin:$PATH ERL_FLAGS="+S 1:1 +A 0" rebar3 fmt --check` | Passed; all matched Erlang files use erlfmt style. |
| `PATH=/home/opendsc/otp/29.1.2/bin:$PATH ERL_FLAGS="+S 1:1 +A 0" rebar3 eunit --module=opendsc_update_tests` | Passed; 12 tests, 0 failures. This verifies safe planner behavior, including explicit rejection of OTP and supplemental updates without exact resolver inputs; it does not demonstrate lock regeneration. |
| `PATH=/home/opendsc/otp/29.1.2/bin:$PATH ERL_FLAGS="+S 1:1 +A 0" escript scripts/dependencies.escript check --profile default` | Generated and schema-validated default/test diagnostic CycloneDX graphs, then exited 2 at `require_complete_inventory`: native/shipping attribution, build-toolchain/source provenance, and full inventory integration/proof remain incomplete. |
| `PATH=/home/opendsc/otp/29.1.2/bin:$PATH ERL_FLAGS="+S 1:1 +A 0" escript scripts/dependencies.escript sbom --profile default --output /tmp/opendsc-f2-t007-sbom.xml` | Validated the candidate JSON, then exited 2 at the same completeness barrier. The requested output file was not created, preserving fail-closed publication behavior. |

These current probes do not satisfy T007 or T010; the seven Ubuntu Noble
glibc findings remain unresolved. T055 remains open because exact OTP release
and supplemental package/native closure regeneration is not implemented;
passing tests confirm the blocker is reported safely, not that updates can be
proposed. The current F1 T051 status and its production-deployment limitation
are recorded at the top of this guide; earlier dated waiver notes describe
historical state.

T068 also remains open: the earlier N1-N12 matrix does not provide complete
per-subcase child exit/restoration evidence at the current revision, a current
N11 mutation/replay, or an observed workflow artifact. GitHub API reads in this
session returned 404, so local test output is not represented as a hosted
artifact.

### Update-toolchain preflight (2026-11-13)

The update planner now verifies the exact OTP pin with
`scripts/check_otp.escript` and requires `.tool-versions`, the rebar version in
`config/tooling.lock`, and the running `rebar3 --version` to agree before it
requests update metadata. It also verifies the selected rebar3 executable and,
on Windows, its launcher against the locked SHA-256 values before invoking
rebar3. The local Linux resolver executable matched the locked digest.
Contract tests cover matching pins, each pin/runtime mismatch, tampered or
malformed executable digests, and malformed resolver output; a script-order
assertion verifies the preflight precedes metadata requests.

| Command | Result |
|---|---|
| `ERL_FLAGS="+S 1:1 +A 0" rebar3 fmt --check` | Passed; all matched Erlang files use erlfmt style. |
| `ERL_FLAGS="+S 1:1 +A 0" rebar3 eunit --module=opendsc_update_tests` | Passed; 14 tests, 0 failures. |

No update command, branch, lock, commit, push, or pull request was run. T055
remains open: exact OTP release and supplemental package/native closure
regeneration is still unavailable, and no real proposal or complete inventory
audit is claimed.

### T007 fixture-output scope labeling (2026-11-13)

The paired `--lock`/`--resolved` path is a synthetic reconciliation fixture,
not evidence that the full release/tool inventory is complete. `check` and
`sbom` now label fixture success explicitly, and fixture CycloneDX metadata
records `opendsc:inventory-scope=resolved-fixture` and
`opendsc:complete-release=false`. The production completeness barrier remains
unchanged.

`rebar3 fmt --check` passed for `scripts/dependencies.escript` and
`test/governance/opendsc_tooling_tests.erl`. The focused
`rebar3 eunit --generator opendsc_tooling_tests:inventory_test_` passed
(1 test, 0 failures), including assertions for fixture-only CLI output and
metadata. This does not close T007: full shipped-source attribution and the
actual production completeness/schema checks remain open.

### T007 pinned Linux validator and production-gate recheck (2026-11-13)

With the SDK archive explicitly authorized, .NET SDK 10.0.403 was fetched
from the pinned `validator-build.config` URL and its SHA-512 verified as
`b7b3d8461cf98b07d2552ce9199702fa3ad010ac2671a5f8cd5136f7534e50f6855ba7bbb02b11494563f1d04156276a31cda1103b900e5eecd0d9473dc7b9c5`.
The reviewed `scripts/build_validator.escript` built CycloneDX CLI 0.33.1
from its locked source revision and package lock in the scoped
`_build/f2-t007-clean/validator-work`; candidate SHA-256
`d6787a10464b32c2c6a7d02ce0242b3505c8af6ba05cd91457b6640d9a1b7274`
matches the Linux asset in `config/tooling.lock`. The candidate was promoted
only into the ignored scoped build tools directory.

Actual `check --profile default` and `check --profile test` runs generated and
reconciled both native profiles, then exited 2 at the existing completeness
barrier for release/tool attribution and integration. The corresponding
`sbom` runs for both profiles passed official CycloneDX schema validation,
then exited 2 at that same barrier; neither incomplete output file was
created. This closes the missing-validator execution blocker, not T007:
complete native/shipping attribution, build-toolchain/source provenance, and
full inventory integration/proof remain open.

### T007 runtime-release integration continuation

The release join now reconciles locked runtime-package components against the
actual release applications, preserves their resolved identities and
dependencies, and records the shipped artifact file count and manifest digest.
The pinned OTP release application set now includes `crypto`; its shipped
shared objects are included in the native ELF requirements, with interpreter-
less shared objects and the exact locked RUNPATHs represented explicitly. The
root-file lock was also updated for the three generated launcher scripts
present in the inspected release; the actual release diagnostic passed root
membership and digest verification after that update.

The host package logs show that `unattended-upgrade` changed `libc6` from
2.39-0ubuntu8.9 to 2.39-0ubuntu8.12 on 2026-11-13 at 06:06 UTC. Per explicit
approval, `config/tooling.lock` now pins the installed binary/source package
version and the current `libc.so.6`, `libm.so.6`, and loader SHA-256 values.
The focused `opendsc_release_inventory_tests` run then passed (6 tests,
0 failures). The previous OSV evidence was for 2.39-0ubuntu8.9; it does not
establish the advisory status of 2.39-0ubuntu8.12, so this change does not
close T010.

After refreshing the approved ASN.1, crypto, os_mon, and ERTS file locks, the
actual Linux `release` diagnostic passes CycloneDX schema validation and writes
the 61-component partial inventory. This supersedes the earlier ASN.1 lock
mismatch; the diagnostic still explicitly does not claim release/tool
completeness.

The actual default and test `check`/`sbom` commands now reconcile the same
128-component joined graph (12 shipped components) and both native profile
intermediates. The `check` commands exit 2 at the intended completeness
barrier. Both `sbom` commands validate their candidate JSON BOMs, then exit 2
at that barrier without publishing output. A mismatch in shared Hex package
group membership and release-added OTP/ERTS dependency edges was found and
fixed; the focused release inventory suite passes (6 tests, 0 failures),
`rebar3 fmt --check` passes, and `git diff --check` is clean.

T007 remains open: complete native/shipping attribution, build-toolchain and
source provenance, and full inventory integration/proof are still incomplete.
The updated `libc6` pin also has no fresh advisory evidence for version
2.39-0ubuntu8.12, so this does not close T010.

### T007 deterministic Linux release root (2026-11-13)

The generated backup CLI escript embedded ZIP member timestamps, so fresh
release builds changed the locked root digest even when their member contents
were unchanged. `scripts/build_backup_cli.sh` now runs
`scripts/normalize_backup_escript.escript` after `mix escript.build`. The
normalizer canonicalizes archive timestamps, verifies the archive contents,
and preserves the executable mode. Its regression creates two escripts with
different member timestamps and verifies byte-identical normalized output,
unchanged member contents, and executable modes.

Two independent pinned release builds produced identical hashes and modes for
all 19 files in `otp_release.root_manifest`. The reviewed manifest digest in
`config/tooling.lock` is now
`bb39ebdb065175646d300fa7651fa87651eb2ecfe9daef9b2894b682b3306780`.
The actual Linux release diagnostic passed root membership, digest, and
CycloneDX schema validation and emitted 61 components with
`opendsc:complete-release=false`; this is explicitly a partial inventory.

| Command | Result |
|---|---|
| `PATH=/home/opendsc/otp/29.1.2/bin:$PATH ERL_FLAGS="+S 1:1 +A 0" REBAR_BASE_DIR=_build/f2-t007-clean rebar3 fmt --check` | Passed. |
| `PATH=/home/opendsc/otp/29.1.2/bin:$PATH ERL_FLAGS="+S 1:1 +A 0" REBAR_BASE_DIR=_build/f2-t007-clean rebar3 eunit --module=opendsc_release_inventory_tests` | Passed; 7 tests, 0 failures. |
| `git diff --check` | Passed. |
| `escript scripts/dependencies.escript check --profile default|test --release-dir _build/f2-t007-clean/default/rel/opendsc --otp-source /home/opendsc/.kerl/archives/OTP-29.1.2.tar.gz` | Each profile reconciled 128 components (12 shipped), then exited 2 at the unchanged completeness barrier. |
| Matching `sbom --profile default|test` commands with the same release inputs | Both candidate JSON BOMs passed schema validation, then exited 2 at the completeness barrier; neither requested output file was created. |

T007 remains open for complete native/shipping attribution,
build-toolchain/source provenance, and full inventory integration/proof. No
complete release inventory or releasable SBOM is claimed.

### T007 fixture-scope regression recheck (2026-11-13)

At revision `535acbb2eedfb3aef94dda757971f201e2dc99b3`, the focused
`ERL_FLAGS="+S 1:1 +A 0" rebar3 eunit --generator
opendsc_tooling_tests:inventory_test_` run passed (1 test, 0 failures) with
the strict OTP 29.1.2 pin and rebar3 3.28.0. This verifies that synthetic
resolved fixtures remain explicitly labeled as incomplete; it does not
change the production inventory barrier or close T007/T010.

### T007 shipped project source attribution (2026-11-13)

Release inventory construction now attributes the shipped `opendsc` component
and release-root file component to the canonical GitHub repository and exact
40-character commit from the checkout's `origin`. It accepts HTTPS and SSH
GitHub remotes, rejects unsupported origins, malformed revisions, and any
tracked or untracked worktree changes before making that attribution. The
CycloneDX component properties retain the repository and revision alongside
the release-file integrity evidence.

The focused `rebar3 eunit --module=opendsc_release_inventory_tests` run passed
(8 tests, 0 failures), including clean/dirty worktree, remote normalization,
invalid source identity, and BOM property cases. `rebar3 fmt --check` also
passed. This adds source identity, not an authenticated source-to-binary build
attestation; the complete-inventory barrier and remaining toolchain/native
provenance gaps remain in place, so T007 is still open.

### T007 evidence-based completeness gate (working tree)

The unconditional production blocker has been replaced with a fail-closed
readiness check for `check`, `sbom`, and `audit`. Non-fixture calls require a
real `--release-dir` and `--otp-source`; the joined graph must validate all
four dependency groups, reconcile nonempty default/test profile identities,
include native-system evidence and source-attributed shipped OpenDSC/release
root/ERTS components, and preserve matching project/root repository and
revision. Production CycloneDX output is marked `complete-release=true` only
after this gate; synthetic fixtures and the standalone partial `release`
diagnostic remain `false`. CI and tagged-release jobs now build the release
before passing these inputs to checks and audits.

Focused validation passed:

| Command | Result |
|---|---|
| `rebar3 eunit --module=opendsc_release_inventory_tests` | 9 tests, 0 failures; covers passing/incomplete graph gates and fixture-vs-production completeness metadata. |
| `rebar3 eunit --generator opendsc_tooling_tests:inventory_test_` | 1 test, 0 failures. |
| `rebar3 eunit --generator opendsc_tooling_tests:sbom_test_` | 1 test, 0 failures. |
| `rebar3 fmt --check` and scoped `git diff --check` | Passed. |

An isolated clean-copy integration attempt successfully compiled the pinned
default/test dependencies, built the pinned validator, and assembled a Linux
release. Its first complete-inventory `check` stopped earlier at
`Release root file digest differs from lock`: the copy intentionally included
the existing uncommitted F11 `config/sys.config` changes, while the reviewed
root digest in `config/tooling.lock` must remain untouched until that F11 state
is integrated. Per maintainer direction, no lock update was made. Consequently
the complete production `check`/`sbom` path has not yet passed end-to-end and
T007 remains unchecked; rerun after the F11 release-root inputs are finalized.
The full tooling module also remains unverified in a clean resolved build
directory.

### T007 complete production inventory proof (2026-11-13)

This later result supersedes the earlier root-digest deferral above. Following
the explicit authorization to reconcile the current F11-inclusive release,
`config/tooling.lock`'s `otp_release.root_manifest.sha256` was updated from
`bb39ebdb065175646d300fa7651fa87651eb2ecfe9daef9b2894b682b3306780` to
`9380d6b2daf33b396bbae22f89ab0d8427ec8bc0117a15749c0b97976be090f3`.
No other lock entry was changed for this reconciliation.

The proof used a clean isolated copy of the current source, OTP 29.1.2 / ERTS
17.1.1 from `/home/opendsc/otp/29.1.2/bin`, rebar3 3.28.0, and the locked OTP
source archive at `/home/opendsc/.kerl/archives/OTP-29.1.2.tar.gz`. It compiled
the default and test profiles, built the Linux release and pinned validator,
then ran `dependencies.escript check` and `sbom` with the paired release
directory and OTP-source inputs for both profiles:

| Command/result | Evidence |
|---|---|
| `check --profile default` and `check --profile test` with `--release-dir` and `--otp-source` | Both passed the complete readiness gate; each reconciled 128 components, including 12 shipped components. |
| Matching `sbom --profile default` and `sbom --profile test` commands with `--output` | Both generated 128-component CycloneDX BOMs; the pinned official schema validator accepted each, and each reports `opendsc:inventory-scope=complete-release-tool` and `opendsc:complete-release=true`. |
| Independent release build in a separate build directory and partial `release` inventory check | Reproduced the root-manifest digest and passed root membership/digest validation. |
| `rebar3 eunit --module=opendsc_release_inventory_tests` | 9 tests, 0 failures. |
| `rebar3 eunit --generator opendsc_tooling_tests:inventory_test_` and `sbom_test_` | 1 test, 0 failures for each selector. |
| `rebar3 fmt --check` and scoped `git diff --check` | Passed. |

The temporary proof checkout used a synthetic local Git revision only to verify
that the OpenDSC and release-root BOM source properties agree with the built
release. It is not an accepted upstream revision or release. T007 is complete
on the graph, paired-profile checks, provenance properties, reproducible root
manifest, and schema-valid SBOM criteria; this does not claim an authenticated
build attestation or close T010. T010's supported advisory identities and
advisory outcome are updated in the following all-group audit record; no clean
audit is claimed.

### T010 ExDoc source identities and complete all-group audit (2026-11-13)

The three locked ExDoc assets now have explicit audit identities. The eight
bundled Hex applications carry canonical `pkg:hex/<name>@<version>` identities.
The `elixir`, `eex`, and `logger` applications carry the canonical
`elixir-lang/elixir` repository and exact revisions for 1.16.2
(`41f6ee3f2e605f7066b23d96362e3b0c620c565b`) and 1.19.5
(`d33fd8e413fe98e0e54dde7ef94fadb272b1ef67`). `documentation_lock/1` validates
the identity metadata for every base/overridden version; `bundles/2` attaches
the Hex PURL or Git source revision to each generated component. The
unsupported-identity preflight remains fail-closed.
The focused `opendsc_dependency_tests` selector passed (2 tests, 0 failures);
`rebar3 fmt --check` and `git diff --check` also passed.

### Optional OTP source archive for complete inventories (2026-11-17)

Complete dependency checks and audits now require the inspected Linux release,
not a local OTP source archive. Installed OTP version and release-file
inventories remain checked against the pinned lock; supplying `--otp-source`
is optional and adds archive-backed source-file attribution. The CI and
release workflows use the archive-free form. Historical T007 runs above used
the then-required archive and remain valid records of those runs.

On the pinned OTP 29.1.2 / ERTS 17.1.1 and rebar3 3.28.0, a clean temporary
source snapshot (`0990f49e8215a0c73830e46bd4762bce0046e69d`) passed the
release-input `check` for both default and test profiles. Both `sbom`
commands passed the pinned CycloneDX schema validator and emitted 128-component
BOMs with `complete-release=true` and 12 shipped components. The all-group
`audit --profile default` completed with scanner status `success`, checked all
128 identities across build/documentation/runtime/test, and returned **exit
1 / `outcome=vulnerable`**. This is a valid vulnerable result, not a clean
audit or service/tool failure. A raw JSON report was generated in the temporary
session workspace; its findings are summarized below. The snapshot revision is
synthetic validation evidence, not an accepted upstream revision.

The report contains 16 vulnerable inventory references, 11 unique PURLs, and
23 unique advisory IDs:

| Identity | Advisory IDs |
|---|---|
| Elixir 1.19.5 Git revision (documentation) | CVE-2026-109821, CVE-2026-115274, CVE-2026-75758, EEF-CVE-2026-115274, EEF-CVE-2026-75758 |
| `Microsoft.NETCore.App.Runtime.linux-x64` 10.0.14 (build) | GHSA-3g4v-f5gv-c7xf |
| Ubuntu `libacl1` 2.3.2-1build1.1 | UBUNTU-CVE-2026-54369, UBUNTU-CVE-2026-54370 |
| Ubuntu `liblz4-1` 1.9.4-1build1.1 | UBUNTU-CVE-2025-62813 |
| Ubuntu `libsystemd0` and `libnss-systemd` 255.4-1ubuntu8.18 | UBUNTU-CVE-2026-40228 |
| Ubuntu `libssl3t64` 3.0.13-0ubuntu3.16 | UBUNTU-CVE-2026-107496, UBUNTU-CVE-2026-88822, UBUNTU-CVE-2026-88823, UBUNTU-CVE-2026-95691, UBUNTU-CVE-2026-95692 |
| Ubuntu `libc6` 2.39-0ubuntu8.12 | UBUNTU-CVE-2016-20013, UBUNTU-CVE-2026-100290, UBUNTU-CVE-2026-115819 |
| Ubuntu `coreutils` 9.4-3ubuntu6.3 | UBUNTU-CVE-2016-2781 |
| Ubuntu `dash` 0.5.12-6ubuntu5 | UBUNTU-CVE-2026-102473, UBUNTU-CVE-2026-102474 |
| Ubuntu `bsdutils` 1:2.39.3-9ubuntu6.6 | UBUNTU-CVE-2026-76642, UBUNTU-CVE-2026-78410 |

`apt-cache policy` showed the installed versions are also the current
candidates for the affected Ubuntu packages; no package pin was changed.
No findings were filtered or suppressed. T010 remains unchecked because the
F2 plan requires a clean all-group scan; the implementation has now reached
the full scan, but upstream fixes or authoritative applicability resolution
are still required before clean audit/F2 readiness can be claimed.

### T010 fresh audit and advisory dispositions (2026-11-13)

The date was corrected from 2026-11-14 after checking the session execution
record: the scan ran on 2026-11-13. Its temporary raw-report workspace was
removed after the results were recorded, so this date is supported by session
history rather than a retained raw report.

The OSV response for Ubuntu `liblz4-1` 1.9.4-1build1.1 contains
`UBUNTU-CVE-2025-62813` with `withdrawn=2025-10-30T05:25:20Z`. Canonical's
[retired tracker record](https://git.launchpad.net/ubuntu-cve-tracker/plain/retired/CVE-2025-62813)
says the CNA withdrew the candidate because it was not a security issue and
marks Noble `not-affected`. The audit now validates OSV withdrawal timestamps,
retains withdrawn records in the report, and excludes them from active finding
counts. It does not use a local ID filter or ignore list. The focused live
regression failed before this change (counted the withdrawn record as
vulnerable) and passed afterward.

On OTP 29.1.2 / ERTS 17.1.1 and rebar3 3.28.0, clean synthetic source revision
`59a66c92f48d2f400a572e205d298a1e9805ad46` passed complete default and test
`check` runs, each covering 128 components and 12 shipped components. Both
profiles passed the schema-validated native inventory stage. The fresh
all-group default audit checked all 128 identities across
build/documentation/runtime/test, completed with scanner status `success`, and
returned **exit 1 / `outcome=vulnerable`**. Its inventory digest is
`7a8a836b3c0b6c166011213fb273938c00e46e24b5500aca74cdcab19fabd8e4`. The
report has 16 component references with OSV records: 15 have active findings
(48 returned active advisory occurrences, 22 distinct IDs across 10 PURLs);
the remaining record is the withdrawn LZ4 CVE retained for traceability.
This is not a clean result.

Authoritative remediation/applicability review:

| Inventory | Current authoritative evidence | T010 consequence |
|---|---|---|
| ExDoc Elixir 1.19.5 | Elixir [1.19.7](https://github.com/elixir-lang/elixir/releases/tag/v1.19.7) fixes CVE-2026-109821 and CVE-2026-115274; the [OSV CVE-2026-75758 record](https://api.osv.dev/v1/vulns/CVE-2026-75758) marks 1.19.6 as fixed. The actual bundled ExDoc assets still contain 1.19.5. | Do not change only the source revision; update and verify actual bundled assets and their lock evidence first. |
| .NET validator runtime 10.0.14 | Microsoft marks the runtime affected by [CVE-2026-109475](https://github.com/dotnet/announcements/issues/500). The official .NET [10.0.15 update](https://support.microsoft.com/en-us/servicing/dotnet/net-10/2026/net-10-0-update-november-10-2026) and [10.0 downloads](https://dotnet.microsoft.com/en-us/download/dotnet/10.0) publish SDK 10.0.404 with the fixed runtime. | The lock remains SDK 10.0.403/runtime 10.0.14. Rebuild the validator and regenerate its source/native closure locks before adopting the fix. |
| Ubuntu `libacl1` | [CVE-2026-54369](https://ubuntu.com/security/CVE-2026-54369) and [CVE-2026-54370](https://ubuntu.com/security/CVE-2026-54370) are `Ignored` for Noble because the backport is too intrusive, not `Not affected`. | Both remain unresolved findings. |
| Ubuntu `libsystemd0` / `libnss-systemd` | Canonical's [CVE-2026-40228 tracker entry](https://git.launchpad.net/ubuntu-cve-tracker/plain/active/CVE-2026-40228) says there is no upstream fix and Noble is `deferred`. | Remains unresolved. |
| Ubuntu `libssl3t64` | Canonical lists Noble `needs-triage` for [CVE-2026-107496](https://git.launchpad.net/ubuntu-cve-tracker/plain/active/CVE-2026-107496), [CVE-2026-88822](https://git.launchpad.net/ubuntu-cve-tracker/plain/active/CVE-2026-88822), [CVE-2026-88823](https://git.launchpad.net/ubuntu-cve-tracker/plain/active/CVE-2026-88823), [CVE-2026-95691](https://git.launchpad.net/ubuntu-cve-tracker/plain/active/CVE-2026-95691), and [CVE-2026-95692](https://git.launchpad.net/ubuntu-cve-tracker/plain/active/CVE-2026-95692). | No applicability or fixed-version outcome is available. |
| Ubuntu `libc6` | Noble is `needs-evaluation` for [CVE-2026-100290](https://ubuntu.com/security/CVE-2026-100290) and [CVE-2026-115819](https://ubuntu.com/security/CVE-2026-115819); [CVE-2016-20013](https://ubuntu.com/security/CVE-2016-20013) is `Ignored`. | These are not clean applicability findings. |
| Ubuntu `coreutils` | [CVE-2016-2781](https://ubuntu.com/security/CVE-2016-2781) is `Ignored`; Canonical says no viable solution exists. | Remains unresolved. |
| Ubuntu `dash` | [CVE-2026-102473](https://ubuntu.com/security/CVE-2026-102473) and [CVE-2026-102474](https://ubuntu.com/security/CVE-2026-102474) are `Vulnerable, fix deferred`; Canonical reports no upstream fix. | Remains unresolved. |
| Ubuntu `bsdutils` / util-linux | [CVE-2026-76642](https://ubuntu.com/security/CVE-2026-76642) is `Vulnerable` on Noble; upstream fixed 2.42.3-1 but Canonical lists the Noble update as `needed`. [CVE-2026-78410](https://ubuntu.com/security/CVE-2026-78410) is `Needs evaluation`. | Both remain unresolved. |

`apt-cache policy` confirms the installed and candidate versions still match for
the inventoried Ubuntu packages. `Ignored`, `deferred`, `needed`, and
`needs-evaluation`/`needs-triage` are not treated as `not-affected`. The Elixir
and .NET fixed releases are valid candidates, but they have not been integrated
into the exact locked assets; the active Ubuntu findings independently keep
T010 open. No lock pin or active finding was waived.

### T055 update preflight and release-input correction (2026-11-19)

The update workflow is configured to install the exact `.tool-versions` runtime
in strict mode, but is currently gated off as described below. Update
execution rejects compatibility mode before checkout or network
operations, so the advisory runtime cannot be mistaken for the accepted
resolver. For eligible existing Hex proposals, the updater now assembles the
candidate release before checking both dependency profiles and supplies the
release path derived from `REBAR_BASE_DIR`; an empty base directory is rejected
before creating a branch. The workflow also prepares the locked validator and
resolves locked management dependencies before invoking the updater, matching
the release-inventory prerequisites in CI. It configures the GitHub Actions
bot identity without fabricating a DCO sign-off; a maintainer must review and
sign each proposal commit. The real proposal test remains outstanding.

Test-first update regressions failed on the previous workflow/mode behavior and
missing release-input interface. After correction,
`ERL_FLAGS="+S 1:1 +A 0" rebar3 eunit --module=opendsc_update_tests` passed
37 tests on pinned OTP 29.1.2. `ERL_FLAGS="+S 1:1 +A 0" rebar3 release`
also completed successfully. The initial default release-inventory check failed
because `_build/tools/cyclonedx-linux-x64` was absent, and a direct audit
recorded that error. After interactive approval, the locked validator was
source-built, checked and installed successfully. Both default and test
inventory checks then returned exit 2 because the shared project worktree is
dirty; neither profile was verified. The current host is Ubuntu 26.04 rather
than the locked Ubuntu 24.04 baseline, so a supported isolated environment is
also required for release evidence.

The updater now commits an eligible candidate locally, then generates and
audits default/test BOMs before any push. Each clean audit must identify that
exact revision, be non-fixture, cover all four groups and match the retained
BOM digest; vulnerable, error and invalid reports prevent publication. The
candidate checkout and revision must remain unchanged around validation, and
the push names the audited commit explicitly. The workflow retains candidate
evidence even on failure when activated. Unit tests cover those outcomes and digest mismatch,
but no real candidate audit or proposal was completed. OTP and supplemental
candidate regeneration, scheduled Ubuntu discovery, T055 and T274-T278 remain open;
the existing unsupported-update refusals and T010 audit gate are unchanged.

The updater's native lock reader also now accepts the actual two-term Rebar
1.2.0 format, validates package identities and both checksum lists, rejects
unsupported or ambiguous entries, and passes the locked application alias
to the resolver. Before this correction, it expected one term and failed
before discovery. The focused tests read the current `rebar.lock` and exercise
its `hpack`/`hpack_erl` alias. The selected package and version are checked
after resolution and again before staging, so a different resolved version
cannot be published under the requested identity. No live upgrade was
performed.

Discovery also rejects incomplete OTP or Hex metadata, including a missing
current release, and rejects malformed or potentially truncated open-PR
results instead of treating them as no updates or no existing proposal.

The prior update workflow combined candidate resolution and release builds
with repository write permissions and persisted checkout credentials. It is
now read-only and fails explicitly before discovery; the direct updater also
fails before discovery. T056 and T276 remain open until
read-only builds, isolated publication and independent candidate validation
are implemented and reviewed.

Standalone `escript scripts/check_updates.escript ubuntu-releases` now queries
Canonical's HTTPS release metadata and reports newer series as unsupported
platform migrations, without modifying the locked baseline. On 2026-11-19 it
returned Ubuntu 24.10, 25.04 and 25.10 as no longer vendor-supported and
26.04.1 LTS as vendor-supported, all still unsupported by OpenDSC. The raw
metadata SHA-256 was
`d40f8e00a2518e9aea4243ef0e5f9f8f6d3afbb0ad5394bbdd166cdf77f89499`.
This is live discovery evidence only; scheduled integration, platform approval
and F11 verification remain open.

The separate `escript scripts/check_updates.escript ubuntu-packages` observes
the four locked Ubuntu native-package contexts without changing the lock.
On 2026-11-19, rootless Podman with the locally present Ubuntu image
`docker.io/library/ubuntu@sha256:77eb101c607d6e3d4f5ad0c8a02c2136c689b98aba1f359e6502ba517e5c57ec`
reported all 28 deduplicated Ubuntu 24.04 amd64 binary package candidates
equal to the locked versions. The disposable container refreshed its package
indexes and checked candidate availability and Debian version ordering.
The output is observational only: it neither verifies candidate source
bytes nor independently reproduces, audits or updates a lock. Scheduled
integration and T274-T278 remain open. The focused update suite passed
40 tests on pinned OTP 29.1.2.

The package discovery output now includes the source package/version and
binary archive SHA-256 advertised by the refreshed signed package indexes.
For an unchanged binary version, its source identity must agree with the
lock. Conflicting or incomplete metadata fails the observation. A fresh
rootless run on 2026-11-19 still reported all 28 versions equal, including
`bsdutils` from `util-linux` and `libc6` from `glibc`. The archive hashes are
index claims: the archives were not downloaded or independently verified, and
this does not establish candidate provenance or close T274-T278.

On 2026-11-19, the optional `ubuntu-packages --verify-archives` mode downloaded
all 28 observed candidates in the disposable rootless container, matched their
SHA-256 values against the authenticated package indexes, and checked binary
package/source identities and architecture in each archive. The mode returned
`archive-verified` for all 28 and did not modify the lock. The container and
downloads were discarded; this verifies the observed binary archives, not
source archives, reproducible candidate builds, inventories or audits.
An isolated copy of the checker with its computed archive hash deliberately
corrupted exited 1 on `bsdutils` with an archive-digest mismatch. The tooling
lock SHA-256 was unchanged, and the owned control files were removed. A second
owned-copy control corrupted the archive metadata comparison; it likewise
exited 1 on `bsdutils`, preserved the lock and removed its control files.

On 2026-11-19, `ubuntu-packages --reconcile` ran two separate disposable
containers against the same pinned image and configured repositories. Each
refreshed its own indexes and verified all 28 downloaded binary archives;
their candidate identities, source metadata, version comparisons and hashes
agreed, with every candidate equal to the current lock. Tests reject differing
hashes or versions, incomplete or duplicate results, and unverified input.
The focused update suite passed 41 tests. These observations neither
independently build a release nor reconcile dependency edges, inventories or
lock files; T274-T278 remain open.

Package observations now parse a single tooling-lock byte snapshot, report its
SHA-256 and reject a lock change before emitting the report. On 2026-11-19,
standalone discovery reported SHA-256
`2a04511f7c61f82d12ab448442e929c3f2bf1f46447b0d07499c459260b5eebe`,
matching the current lock bytes. An isolated fixture changes its copied lock
during discovery and verifies a nonzero result with no package report; the
test failed when the lock-change guard was temporarily removed and passed
after restoration. The focused suite passed 43 tests. A fresh two-container
reconciliation also returned 28 matching candidates against that snapshot.
This is snapshot attribution, not an accepted candidate revision or complete
release inventory.

The `--reconcile --output <new-file>` mode now writes the validated
observational report through an exclusive temporary file and atomic
non-overwriting link. Fixture tests cover existing destinations, symlinks,
invalid input and a changing lock. A live 2026-11-19 report was retained in
this session's local `files/f2-package-observation-2026-11-19.json`, SHA-256
`816f7fd824354dd0dd585301ff141d428988ab96068a1b6ca3a28f42e7f403a6`.
It contains two matching archive-verified observations for 28 packages and
the tooling-lock digest above. The session-local file is not a hosted artifact
or release evidence; the focused update suite passed 44 tests.

The gated pre-push audit checker now rejects empty or incomplete package
coverage and mismatches among expected, checked and per-group packages. It
checks the complete BOM digest, exact component references, dependency
references, group/shipped attribution and supported advisory-query identities
against the audit report. Test-first controls rejected missing or duplicate
checks, incorrect groups, findings mislabeled clean, differing BOM identities,
and mismatched Hex, Git and Ubuntu source queries. The focused suite passed
44 tests. These fixture checks do not replace a real candidate audit; the
proposal and T010 gates remain closed.

On 2026-11-19, the observational report format was extended to retain each
raw run and its SHA-256. A fresh `ubuntu-packages --reconcile --output` run
retained `files/f2-package-observation-with-raw.json` in this session,
SHA-256 `2f97a7f5ce0fb79c2675e4655605fcbaa94901ddb3adda2304ba0e611b44cc5f`.
Independent inspection confirmed both raw digests and 28 matching
archive-verified rows. Both runs still use the same image and configured
repositories, and neither archives nor repository indexes are retained.
This is not independent release-build or audit evidence. The test-first
fixture failed before raw observations were added; the focused suite passed
44 tests afterwards.

The read-only `otp-releases` command now checks matching `.tool-versions` and
tooling-lock OTP pins against paginated public OTP release metadata. It excludes
drafts, prereleases and unsupported major versions, requires complete pages and
the current stable release, and reports hashes for the pin snapshots and
metadata pages. Duplicate JSON keys are rejected instead of silently choosing a
value. Fixture and mocked-transport tests cover a newer patch,
multiple pages, incomplete metadata, transport failure and a changing lock;
the test-first CLI check failed before implementation, then the focused update
suite passed 46 tests. A live run on 2026-11-19 queried four GitHub metadata
pages and found no newer stable OTP 29.x release. This is observation only,
not source verification, candidate build, audit or proposal. The scheduled
proposal job remains gated.

The workflow now has a separate read-only discovery job configured for OTP,
Ubuntu releases and two-run Ubuntu package observation. It retains successful
reports and the triggering revision even when another observation fails; it
does not enable the gated proposal job. Ubuntu release discovery also hashes
its tooling-lock snapshot and rejects a lock change before reporting. Mocked
tests cover the lock race and workflow separation; the focused suite passed
47 tests and the workflow parsed as YAML. No hosted execution has been
observed, and these reports do not constitute candidate or audit evidence.

An offline `compare-boms` diagnostic now compares complete-release-shaped
CycloneDX component graphs, hashes, dependency edges and attribution while
ignoring the entire `opendsc:evidence` property and ordering. The test-first
run failed because the comparison was absent; focused tests cover matching graphs and changed hashes,
groups, shipped flags, missing identities, invalid edges and duplicate JSON
keys. This comparison does not validate the schema or prove independent generation and has not been
exercised on a real candidate BOM. It is not connected to proposal or release
gates and does not complete T275.

Read-only Hex discovery now checks the package endpoint and individual
release endpoints, rather than the nonexistent release-collection endpoint.
It combines Rebar and supplemental tooling identities, respects application
aliases, rejects incomplete metadata and lock changes, and skips retired
candidate releases. At that point packages unique to `management/mix.lock`
were not observed. Test-first
fixtures and a mocked transport covered endpoint selection, retirement,
missing details, failed requests and a lock race. The focused update suite
passed 50 tests. On 2026-11-19 `hex-releases --verify-archives` observed 19
packages and verified the downloaded SHA-256 for five candidate tarballs:
erlfmt 1.9.0, gproc 1.3.0, jsone 1.9.0, opentelemetry_exporter 1.11.0 and
telemetry 1.4.3. The downloads were not retained and their checksums came from
the registry, so this is not independent source provenance, a candidate build
or an audit. The scheduled job is configured to retain this observation, but
no hosted run or real candidate validation has been demonstrated.

On 2026-11-19, the opt-in `hex-releases --include-management
--verify-archives` path was added to the scheduled read-only job. It uses
the existing Mix inventory reconciliation, including package aliases and
input digests; unavailable Mix, mismatched locks and changes during
reconciliation fail without a report. A test-first run failed before the
adapter existed; afterward the focused update suite passed 52 tests and
`rebar3 fmt --check` passed. A live local observation covered 42 distinct
packages, including `hpack_erl` and `ts_chatterbox`, and verified the same
five candidate tarball digests listed above. The retained report is
`/home/demolab/.copilot/session-state/f3827c67-a53f-457e-ae18-1d9611b555d1/files/f2-hex-management-observation.json`
(SHA-256 `f6516c6e81c62c351efcfd07ad2ca5443e688b3ff438c80dd7b94ecd9cfdd36a`).
This remains a registry observation, not an independent build, complete
inventory, audit or hosted acceptance. T055-T056 and T274-T278 remain open.
The broader inventory regression run (`rebar3 eunit
--module=opendsc_dependency_tests,opendsc_tool_inventory_tests`) failed 2 of
14 tests: the native SBOM contains an unresolved `ref_component_hpack` edge,
and the resolved-graph test expects Mix application names rather than the
aliased Hex package names. These failures are not bypassed by discovery and
must be resolved before complete inventory/audit acceptance.

The native SBOM generator was then observed to emit `ref_component_hpack` and
`ref_component_chatterbox` edges while naming their components `hpack_erl` and
`ts_chatterbox`. A focused regression first failed on an unresolved alias.
The adapter now resolves only aliases from the verified profile association
to matching native package identities, rejects missing/ambiguous references,
and still reconciles checksums and edges. The resolved-graph test now compares
Hex package identities from the existing Mix inventory rather than application
aliases. `rebar3 eunit
--module=opendsc_dependency_tests,opendsc_tool_inventory_tests` passed 15 tests.
This fixes the observed regressions but does not establish a clean all-group
audit, independent candidate generation or hosted acceptance.
The local readiness probe `escript scripts/dependencies.escript check
--profile default --release-dir _build/default/rel/opendsc` exited 2:
`Invalid project source worktree must be clean`. The shared dirty worktree was
preserved; this probe is not a release inventory or audit pass.

### Native platform transition (2026-11-19)

The user selected native distribution-specific builds, initially Ubuntu
26.04 amd64. After preserving the prior work as WIP revision `4d0d11e`, an
Ubuntu 26.04 host built the release with `rebar3 release`; `check --profile
default --release-dir _build/default/rel/opendsc` exited 1 because the
generated root digest `c50c3c8e4f9fdc0cc9c4f46ae5572c71644ed47fa02118ef39a5a78664c661b4`
does not match the existing 24.04 lock
`c4024fa75261d1975719505f6ed8c742e5b7dca87adfbc7fce47d1963c5fd5c1`.
It was not repinned from this single build.

Test-first work adds platform-matched 26.04 component/advisory identities,
OS-release matching and candidate-BOM cross-distribution rejection. The
existing native lock, discovery workflow and release CI still target 24.04;
no complete 26.04 profile, independent reconciliation or release is claimed.
The 24.04 identity remains recognized for historical compatibility. T279-T281
and T010 remain open. After the new identity and mismatch fixtures first
failed, the focused update, OSV, tool-inventory and complete-inventory tests
passed (68 tests); `rebar3 fmt --check` passed.

The user subsequently removed the requirement for a committed 26.04 lock
and for migrating CI to 26.04. The remaining work is host-specific,
revision-bound inventory and audit evidence without that fixed lock; the
existing CI runner is unchanged and is not evidence for a 26.04 release.

A direct OSV v1 query for `Ubuntu:26.04`, source `glibc`, version
`2.43-2ubuntu2.7` returned five non-withdrawn advisory records, with no next
page: `UBUNTU-CVE-2026-100290`, `UBUNTU-CVE-2026-115819`,
`UBUNTU-CVE-2026-121757`, `UBUNTU-CVE-2026-121758` and
`UBUNTU-CVE-2026-124024`. The raw response is retained at
`/home/demolab/.copilot/session-state/f3827c67-a53f-457e-ae18-1d9611b555d1/files/f2-ubuntu-26-osv-glibc.json`
(SHA-256 `fd01a610860ede89c23dcef4af0f581254823572055a4cb80d62ebfe98717235`).
This single source-package query is neither a complete all-group scan nor a
clean audit.

The candidate audit gate now rejects malformed advisory withdrawal timestamps
instead of treating those findings as withdrawn. The new negative control
failed before the fix; `rebar3 eunit
--module=opendsc_update_tests,opendsc_osv_tests` then passed 54 tests, and
`rebar3 fmt --check` passed. The documentation inventory was also corrected
to remove two nonexistent F17 examples; `rebar3 ct
--suite=test/governance/opendsc_docs_SUITE` passed all 9 cases. These results
do not close T274, T279, the native-platform transition, or audit acceptance.

Candidate BOM comparison and audit reconciliation now also reject mixed Ubuntu
releases, unsupported native platforms and inconsistent or missing native
package identities. The mixed-platform negative test failed before the change;
the update and OSV suites subsequently passed 55 tests, and `rebar3 fmt
--check` passed. This is a reconciliation guard, not independently verified
per-build provenance or completion of T279-T281.

Release ELF observation now rechecks each file against the captured file
manifest before parsing it, including files that are not ELF. The focused
`rebar3 eunit --generator=opendsc_release_inventory_tests:elf_requirements_test_`
passed after adding mutation controls for both file types; `rebar3 fmt
--check` passed. A combined release-inventory, OSV and tool-inventory run
passed 24 tests and failed `native_closure_test_`: the test exercises the
locked Ubuntu 24.04 system inventory on this Ubuntu 26.04 host, which the
platform guard rejects. This is not a complete native-platform validation.

The user then requested removal of all Ubuntu 24.04 locks. The committed native
package/library, launcher, NSS, release-root, ERTS-file and build-runtime baselines and
the update-observation image pin were removed. The separate F15 audit fixture
now requires explicit immutable image and exact package-version inputs; no
replacement 26.04 lock or CI runner migration was introduced. A default
release inventory check exits 2 because verified per-build native evidence is
unavailable; Ubuntu package discovery exits 1 for the same missing evidence.
These failures do not establish an inventory or clean audit.

Ubuntu release discovery now compares metadata with the approved 26.04 target,
without relying on a host-specific native lock or treating the discovery host
as a release build. A fixture verifies that a later series is reported as an
unsupported migration, and a mocked request verifies that lock drift prevents
output. The test-first run failed before the host-independent path existed;
`rebar3 eunit --module=opendsc_update_tests` then passed 53 tests and
`rebar3 fmt --check` passed. A live run on 2026-11-19 found no later series
in the vendor metadata (SHA-256
`d40f8e00a2518e9aea4243ef0e5f9f8f6d3afbb0ad5394bbdd166cdf77f89499`).
It is observation only, not verified per-build provenance, candidate approval,
inventory or audit evidence. The unchanged CI runner has not been exercised
for this path. T055, T274-T281 and T010 remain open.

The native package verifier now parses an installed binary/source package
identity from `dpkg-query` and verifies that a second observation agrees.
Malformed, duplicate, non-installed and wrong-architecture metadata fail
explicitly; lock mismatch retains its existing drift failure. The test-first
contract failed before the observation functions existed. The focused
release-inventory and OSV suites then passed 13 tests, including a simulated
source-version change between observations and a local Ubuntu 26.04 `libc6`
check; `rebar3 fmt --check` passed. Two reads of the same installed package
database are not independently reproduced build provenance. They do not
replace the missing per-build native inventory, and T279-T281 remain open.

The native inspector can now derive a transitive ELF library closure from
loader-cache resolution, file hashes, dynamic declarations and installed
package ownership, then compare it with the expected closure. It rejects
missing or ambiguous loader entries, invalid names and package architectures.
The test-first contract failed before this observer existed. On the local
Ubuntu 26.04 host, a synthetic `libc.so.6` root was resolved through its
actual installed library closure and reconciled with `dpkg` identities; a
modified digest and a wrong-architecture owner were rejected. The focused
release-inventory and OSV suites passed 14 tests and `rebar3 fmt --check`
passed. This is not a scan of all release/build roots, independently
reproduced provenance, or a complete audit. T279-T281 remain open.

The `native-observation` diagnostic now scans an actual release's regular
files and ELF declarations, validates absolute RUNPATHs and resolves the
observed library/package closure twice on the same host. It writes an atomic
partial report outside the release tree, explicitly marking inventory and
audit incomplete and source revision unknown. Its test-first CLI and RUNPATH
contracts failed before implementation; the release-inventory and OSV suites
passed 16 tests with `OPENDSC_TEST_RELEASE_DIR` set to the actual release,
formatting passed, and the documentation suite passed 9 cases.

On 2026-11-19, the diagnostic observed the existing Ubuntu 26.04 release:
2,452 files, 20 ELF files, nine libraries and seven packages. The retained
report is
`/home/demolab/.copilot/session-state/f3827c67-a53f-457e-ae18-1d9611b555d1/files/f2-native-release-observation-verified.json`
(SHA-256 `474648917c4f89eb861c534fbf8522acc605c82f825bee8ca6de1a515b1418ed`).
The observations do not cover all build inputs, launcher/NSS/provider
dependencies, archive provenance or independent builds, and they do not
bind this previously built release to a revision. They cannot establish a
complete inventory or clean audit; T279-T281 and T010 remain open.

The diagnostic's optional `--build-otp current` mode now observes the active
OTP runtime's selected application/dependency closure, ERTS file manifests and
ELF dependencies, combining its native library roots with the release roots.
It validates the current OTP/ERTS pins and reports the tooling-lock digest.
It labels this as the current runtime only: it does not prove which runtime
built the release or cover all build inputs. Test-first contracts for the
closure and CLI failed before implementation; the release-inventory and OSV
suites passed 17 tests with the actual release, formatting passed, and the
documentation suite passed 9 cases.

The retained local release-and-OTP observation on 2026-11-19 is
`/home/demolab/.copilot/session-state/f3827c67-a53f-457e-ae18-1d9611b555d1/files/f2-native-release-and-otp-observation.json`
(SHA-256 `69242dda4344700d15dc88910d05708d4a9321d7dcf881ed3f3899e18cd418f8`).
It includes 20 installed OTP applications and 21 OTP ELF files, with nine
observed system libraries and seven packages across both roots. This is
neither independent build reconciliation nor complete audit evidence.

The native system inventory now rejects Ubuntu 24.04 as a build platform even
when its metadata matches, while retaining historical Ubuntu 24.04 advisory
identity handling. It also checks both the dpkg and kernel architecture before
using an amd64 native inventory. The new platform contract failed before the
change; simulated mismatched and unavailable architecture probes are rejected.
On 2026-11-19, the release-inventory and OSV EUnit suites passed 18 tests with
the actual release observation enabled, and `rebar3 fmt --check` passed.
This closes neither T279 nor T280: independently verified per-build
provenance and complete native/build/release manifests remain unavailable.

The complete-inventory graph validator now rejects both a 24.04-only native
graph and a mixed 24.04/26.04 native graph, rather than accepting either
because it contains a historically recognized Ubuntu identity. The regression
failed before the fix and the release-inventory and OSV suites then passed
18 tests with actual release observation enabled; formatting passed. Historical
24.04 package identities remain available for advisory queries. The missing
per-build evidence and the complete-inventory barrier are unchanged.

On 2026-11-19, two separate offline Ubuntu 26.04 amd64 containers built OTP
29.1.2 from the pinned source archive (SHA-256
`c79966661e35fe4aff8ec003db63682e3b33b10b672220d51bf93c0a9244b049`).
They used the same locally built image
`sha256:688c6bff95bb4b0f929a952763a1a7b43609628f26121ca7a99cb9f5a2ff7bc6`,
fixed source and installation paths, `SOURCE_DATE_EPOCH=1791936000`, and
`./configure --prefix=/opt/otp --without-javac --without-wx`. `diff -qr`
found no file-content differences, and a sorted comparison of 3,034 paths,
file types, modes and symlink targets matched. Both emulator SHA-256 values
were `c6669b68ca58a7dc79f32570b0c18a4a8bf25a76d847375a58f9b9dcff6cc9fc`;
their 194-package dpkg records also matched (SHA-256
`b1d41c57309cd40edfb28cec923c6bcf68967dab1ba338323c70f5675d7c283e`).
The builder and logs are retained under the session's `files/otp-repro-c`
and `files/otp-repro-d`, with `Containerfile.otp-repro` and
`build-otp-repro.sh` alongside them. This is exploratory OTP reproducibility,
not evidence that the existing OpenDSC release used either build, nor a
verified complete release inventory, independent release build or audit.

The same containers independently built Elixir 1.20.5 from the pinned Git
revision `4a28692668bef879029291b7ff329a84a1f933bb`, each against one of
the reproduced OTP installations. The initial builds differed in the `ExCk`
chunk of one Mix BEAM despite decoding to equal terms. Rebuilding with
Elixir's `ERL_COMPILER_OPTIONS=deterministic` produced matching file contents
and path/type/mode/symlink metadata; Mix reported 1.20.5 on ERTS 17.1.1.
The source archive, builder, first differing outputs and deterministic outputs
are retained in the session workspace. These do not establish release
provenance or resolve the complete-inventory gate.

Two additional independent containers assembled the OpenDSC release using
those OTP and Elixir builds and the same tracked but dirty source snapshot
(SHA-256 `1165f24962be9b7c2f269948faf4c4adb25302c1c2b78619034d3aa1d43f2c21`).
They used the exact rebar3 binary, the locally provisioned Hex 2.7.0 archive,
separate dependency resolution, and `build-release-repro.sh` in the session
workspace. The release contents compared equal with `diff -qr`; path/type/mode/
symlink metadata also matched across 2,489 entries (SHA-256
`c5f906a84c001bb39c7e48ca5dfebc7dcb4eb030cda6c4dbe42e04d1e1419771`).
Both builds reported relx warnings about unavailable Elixir `.erl` sources.
This proves only reproducibility of the exploratory dirty snapshot: it does
not bind either artifact to a clean revision, retain complete resolved
inventories, verify all builder/tool provenance, or constitute an audit.

On 2026-11-19, audit revision handling was tightened: a non-fixture audit
requires a clean project source and supported origin before reporting its
revision, and rechecks both after inventory and scanning. A dirty worktree or
changed revision produces an error report without a source revision; findings
already collected are retained. The dirty-worktree regression failed before
the change. The release-inventory, dependency and OSV EUnit suites passed 20
tests, and the release-inventory suite subsequently passed 17 tests with the
additional findings-retention case. `rebar3 fmt --check` and `git diff --check`
passed. This is a revision-bound reporting safeguard, not immutable-build
provenance or completion of T279-T281; the inventory gate remains closed.

On 2026-11-19, candidate BOM validation was aligned with the complete-inventory
platform rule: both audit/BOM matching and BOM comparison require at least one
Ubuntu 26.04 amd64 native component and reject 24.04-only, mixed, unsupported,
or absent native platforms. Historical 24.04 advisory query identities remain
recognized independently. The 24.04-only regression failed before the change.
`ERL_FLAGS='+S 1:1 +A 0' rebar3 eunit --module=opendsc_update_tests` passed
53 tests; `rebar3 fmt --check` and `git diff --check` passed. This does not
establish independent build provenance or complete T279-T281.

On 2026-11-19, the Ubuntu 26.04 native verifier was updated to check the
observed OpenSSL provider's package ownership and ELF requirements rather
than assume the old `libssl3t64` owner, and to accept the verified
`/usr/lib/cargo/bin/coreutils/` launcher layout as well as `/usr/bin/`.
The observed provider-owner regression failed before the change. With
`--build-otp current`, `native-observation` now also collects and verifies
the release and build ELF closure, NSS configuration, OpenSSL provider,
launcher files and their installed package/source identities as per-build
inputs. Collection rechecks the native inventory and preserves previous
output on failure; it is not independent provenance or a complete audit.

With `ERL_FLAGS='+S 1:1 +A 0'` and `OPENDSC_TEST_RELEASE_DIR` set to
`_build/default/rel/opendsc`, the release-inventory and OSV EUnit suites
passed 21 tests, including actual-host native reconciliation and failure
preservation. Formatting and `git diff --check` passed. An actual observation
of that dirty-worktree release produced 24 packages, 18 libraries and 17
launcher commands; the provider owner was `openssl-provider-legacy`. The
report is retained in the session workspace as `f2-native-system-inputs.json`
and explicitly marks its source revision as unknown, completeness as false
and audit as not performed. Both complete-inventory profiles still exited 2
because independently verified per-build inventory is unavailable. T279-T281
remain open.

On 2026-11-19, the native NSS verifier was extended to accept the Ubuntu
builder's `passwd` and `group` `files` configuration as well as the
previously observed `files systemd` configuration, with `hosts` limited to
`files` or `files dns`. Unsupported actions, backends, ordering and duplicate
or missing declarations still fail. The per-build evidence now records the
actual built-in and external backends and attributes their libraries to the
observed package owners. The file-only and backend-retention regressions
failed before the changes; the release-inventory and OSV EUnit suites passed
21 tests on the host with `OPENDSC_TEST_RELEASE_DIR` set, and formatting and
`git diff --check` passed.

Two separate offline containers from the locally built Ubuntu 26.04 image
`sha256:688c6bff95bb4b0f929a952763a1a7b43609628f26121ca7a99cb9f5a2ff7bc6`
ran `escript scripts/dependencies.escript native-observation --release-dir
/release --build-otp current --output /output/container.json` (the second
used `container-2.json`). They mounted the previously built `otp-repro-c` /
`release-repro-c` and `otp-repro-d` / `release-repro-d` artifacts respectively,
with the current working tree read-only and `--network none`. Both reports
matched byte-for-byte, SHA-256
`f87d90c29f82ed340eb09e8183c397a751fa45b8428045c565ab71c8b97f127e`;
each records 20 packages, 14 libraries, 17 launcher commands, and `files` /
`dns` with no external NSS backend. The reports are retained under the
session's `files/native-builder-observation/`. They inspect independently
built but dirty-snapshot artifacts; the observing script came from the
current dirty worktree. They do not prove a clean source revision, complete
inventory, immutable builder provenance or an audit. T279-T281 remain open.

The artifact comparison now also checks each shipped ERTS against its
corresponding installed OTP and repeats that check before writing the report.
The installed-runtime mismatch regression failed before this check was
implemented. With `OPENDSC_TEST_RELEASE_DIR=_build/default/rel/opendsc`,
the release-inventory and OSV EUnit suites passed 23 tests; formatting and
`git diff --check` passed. A fresh comparison in the retained Ubuntu builder
could not be run because access to its container image required an approval
unavailable in this session. This comparison remains artifact-only and does
not establish independent build provenance or complete inventory.

The comparison also checks every locked shipped OTP application against its
corresponding installed OTP, including ASN.1's shipped `c_src`, and repeats
the check before writing. Synthetic mismatch and missing-file cases failed
to run before implementation because the verifier was unavailable; after
implementation they passed, and the actual local release also matched its
installed OTP. The release-inventory and OSV EUnit suites passed 23 tests, formatting
and `git diff --check` passed. This remains comparison-only evidence, not
managed independent-build provenance or a complete inventory.

On 2026-11-20, after builder access became available, an offline container
from the previously recorded builder image compared the two exploratory
release trees and their corresponding OTP installations with the current
inspection script, including the ERTS and OTP application checks. The report
is retained as `native-builder-observation/reconciled-applications.json` in
the session workspace. It explicitly reports `complete_inventory=false`,
`audit_performed=false`, an unknown source revision and
`independent_provenance=false` for both comparisons. The artifacts still
originate from the dirty snapshot; this result does not close T279-T281.

The project-source check now rejects Git index flags that hide tracked-file
changes (`assume-unchanged` and `skip-worktree`). A regression with a hidden
modified file failed before the change; the release-inventory and OSV suites
then passed 23 tests, and formatting and `git diff --check` passed. This
strengthens revision checking but does not establish isolated-build provenance.

On 2026-11-20, `source-snapshot` was added to prepare a new Git archive from a
clean revision, verify its files and executable bits against the committed
tree, and publish it only if the checkout remains unchanged. It rejects
existing outputs, hidden index changes, export omissions/substitutions and
unsupported tree entries. The missing-command and export-omission regressions
failed before implementation. The release-inventory and OSV suites passed 23
tests, and formatting and `git diff --check` passed.

A separate clean local checkout at revision
`4d0d11e2d970e92ea10f2acaec4b1b8355e2d625` produced archive SHA-256
`cd6d12fe1f594698901ec8d65c823ef809302aa8fbe2fb9e2ef92ab938cb29e8`.
The inspecting script came from the current dirty worktree; the archive is
not the current changes and does not establish a build, complete inventory,
independent provenance or audit. T279-T281 remain open.

An Ubuntu package-snapshot probe on 2026-11-20 found that the base image
lacked the CA certificates needed for the HTTPS snapshot service. Its
`apt-get -S` update also returned zero despite failed snapshot indexes and
consulted live repositories, so that command is not acceptable as build
evidence. The exploratory builder image with CA certificates successfully
fetched signed `resolute`, `resolute-updates` and `resolute-security` indexes
from snapshot `20261119T000000Z` using an explicit snapshot-only sources list
and `APT::Update::Error-Mode=any`. This proves index availability only; it
does not validate the builder image's original package provenance or constitute
a reproducible build.

On 2026-11-20 the new native environment preparer was exercised with official
Ubuntu image digest
`sha256:0d5255be560e2d2ddcfbfda88549e9e815ef29e7cd7fc62183d5709e6e2963c6`
and snapshot `20261119T000000Z`. An uncached build with a temporary CA bind
mount produced image
`sha256:51dee8654a521cc09f4349907d91f302b9726389cd5043298c0517085a64194d`.
Its retained package list contains 194 records, and its three signed indexes
and 111 downloaded package archives are present in the image. Package, index
and download hash manifests matched a separate earlier environment build.
The final filesystem has no bootstrap CA file and image history has no CA
COPY layer; the private work directory retains the supplied bundle. Evidence
is in `native-builder-verified-environment-3` in the session workspace.

The cache-isolation regression failed before adding `--no-cache`; the update
suite subsequently passed 55 tests. These environment observations do not
prove independent project builds or verify the source attribution of every
base-image package. The report remains explicitly incomplete and unaudited;
T279-T281 and candidate generation remain open.

The initial environment had 194 installed packages but only 111 archives from
the package-install step. The preparer now downloads the exact installed
package versions from the signed snapshot, reconciles each archive's name,
version and architecture with the installed package list, and retains their
hashes. With the same image and snapshot, an uncached build produced image
`sha256:f0d061a61bbb85dfa9ac2cbc6948dc0e5f3b6eb6651e780f6e93dad209200a3c`;
all 194 installed package identities had matching archives and all retained
archive hashes verified offline. The archive-hash manifest SHA-256 is
`cacac776e0082d234b3c9ebd6479f92331b8f5d61db4268692b8e67dae47c7e4`.
The final recipe additionally permits APT's `_apt` user to write the archive
directory, avoiding the unsandboxed-download warning. A subsequent uncached
build produced image
`sha256:fe89244df66d075759a511418e83f4c6faa37dd4ae0c83f7ec62468eea96cd16`,
with the same 194-entry archive-hash manifest and no such warning.
Evidence is in `native-builder-verified-environment-4` and
`native-builder-verified-environment-5` in the session workspace.
The initial coverage comparison failed before this change; the update suite
then passed 56 tests. Snapshot archive availability is not proof that the base
image's files came from those archives, independent build provenance, a complete
inventory, or an audit. The corresponding tasks remain open.

The managed OTP-only stage was exercised on 2026-11-20 using the locked
OTP 29.1.2 source SHA-256
`c79966661e35fe4aff8ec003db63682e3b33b10b672220d51bf93c0a9244b049`,
the official Ubuntu digest and snapshot above. It created its own snapshot
environment and built OTP twice in separate network-disabled containers. Both
normalized installation archives have SHA-256
`49c3d656d3331cbc4e88c46621cdc751760aa7b9242f8edfab4bf0f552334482`.
Logs, configuration logs, installations and the explicitly incomplete report
are retained in `native-otp-managed-2` in the session workspace. The
source-digest test failed before implementation; subsequent tests also
exercise mismatched builds, staged-script mutation and existing-output
preservation. The update and ExDoc EUnit suites passed 59 tests; documentation
Common Test passed 9 tests; formatting and `git diff --check` passed.

These are two OTP builds using one managed environment, not independently
reconciled project releases. They have no project revision binding or complete
native provenance and do not open the inventory or audit gates.

The managed OTP stage was then extended to snapshot and recheck a clean project
checkout, taking the OTP lock from that checkout. A real run against historical
revision `4d0d11e2d970e92ea10f2acaec4b1b8355e2d625` produced the same
normalized OTP archive digest above and project snapshot SHA-256
`cd6d12fe1f594698901ec8d65c823ef809302aa8fbe2fb9e2ef92ab938cb29e8`;
its outputs are retained in `native-otp-managed-3`. The builder code used for
that run was from the dirty worktree, and no project release was built. A
subsequent test-first fix rejects mutation of the retained source snapshot.
The update and ExDoc EUnit suites passed 59 tests and documentation Common
Test passed 9 tests. This remains incomplete build provenance, inventory and
audit evidence and does not close T279-T281.

The managed stage can also snapshot the locked Elixir checkout and build it
twice, using the corresponding OTP installation for each build. A first
combined attempt timed out while fetching snapshot packages; its successor
retained a live log showing that the builder downloaded already-cached
packages again. The builder now reuses archives downloaded during installation,
rejects unexpected cached package identities and downloads only missing
installed packages; all 194 archives are still reconciled. The next run,
`native-toolchain-managed-3` in the session workspace, succeeded. It used the
historical project revision above and Elixir revision
`4a28692668bef879029291b7ff329a84a1f933bb`. The two normalized Elixir
installations matched at SHA-256
`2bbb2d2f42d2bb73ffaade1acd149a07660675506e45b5103746e0741a684f49`.
Its environment downloaded 83 missing package archives rather than repeating
all 194. The worktree builder was not part of the historical revision, and no
project release or complete inventory was built; the report remains incomplete
and unaudited.

The managed builder now retains partial container-build, OTP and Elixir logs
on timeout or output-limit failure. Negative tests also reject a changed
project snapshot, a lock from a different revision, wrong Elixir identity,
mismatched OTP/Elixir builds and modified retained artifacts. These controls
do not establish provenance for the Hex bootstrap, project dependencies or
assembled release; those remain necessary before the full gate can open.

The package-archive reconciliation is now a separately tested builder input,
whose SHA-256 is recorded and whose source and staged copies are rechecked
alongside the recipe and bootstrap CA. Offline tests cover cached and missing
archives, unexpected and corrupt archives, staged-input mutation and existing
manifest preservation. An offline run against the retained builder image
reconciled all 194 real archives and matched its existing manifest. A fresh
environment attempt timed out after fetching the missing archives; its log is
retained in `native-env-reconciliation-1`. This does not establish a fresh
builder image, independent provenance, a complete inventory or an audit.

The toolchain coordinator can reuse a retained environment by image ID without
pulling or rebuilding it. It validates the selected platform and compares the
image's package, index and archive evidence with the retained report, then
rechecks the retained and copied inputs before publishing its partial report.
OTP and Elixir builds use separate network-disabled containers and distinct
output directories; each container has its own writable layer. An opt-in
regression verified reuse checks against the retained
`sha256:26cb6b5ecc8c07145f9e6cc016cb484c5f5a31363ae66ccd99f87fe9326a45b4`
image, deliberately stopping before a real build. Mocked regressions exercised
the builds, mismatch rejection and evidence mutation. The redundant fresh
environment attempt `native-env-reconciliation-2` was stopped on request.
Image reuse does not establish independent release provenance or cache
isolation for the not-yet-implemented project dependency resolution.

Reuse regressions also reject an unsupported image architecture and missing
retained evidence without publishing a toolchain report. A proposed real
reuse build using a synthetic clean project fixture could not proceed:
initializing that fixture's Git repository required unavailable interactive
approval. No real build is claimed for that attempt.

After approvals became available, the official Hex 2.7.0 / Elixir 1.20 /
OTP 29 bootstrap archive was downloaded. Its SHA-512 matched the value from
the HTTPS-published installer metadata:
`d6631b4954a967d5c92d730c181de71eceeca703401588d5292e95c66ea5acc0fefcf90d90133d1f034b58dea485dcbdcfc3a449bf75e5b9f0c6e60c9f777ab0`.
No independent signature verification of that metadata is claimed. The
official Hex v2.7.0 source resolves to revision
`92cb6a1b10c9b008ccb6fa229f5d9916840dc09d`; its clean source snapshot
has SHA-256 `9fa62ac605debf713bc55bcbf51059604c71f7880b4cad822b7dac6df12c6b06`.
Its source identifies vendored hex_core 0.21.1, hex_solver 0.3.2, OTP
29.1.2 tar code, and gpb 4.21.1-generated modules. These observations do
not yet prove the downloaded binary's complete attribution or enable the
inventory and audit gates.

The retained builder image was then reused for two isolated OTP and Elixir
builds, recorded in `native-toolchain-reuse-1`; both normalized OTP outputs
matched `49c3d656d3331cbc4e88c46621cdc751760aa7b9242f8edfab4bf0f552334482`
and both Elixir outputs matched
`2bbb2d2f42d2bb73ffaade1acd149a07660675506e45b5103746e0741a684f49`.
Two network-disabled Hex source builds using those separate toolchains
produced archives with different ZIP bytes but the same 141 entry paths,
contents and executable bits. Their normalized content identity was
`b2975296900d95afdab10c951226170c0a794b2b512c31d357e1c666f2834342`.

Two exploratory release builds from historical project revision
`4d0d11e2d970e92ea10f2acaec4b1b8355e2d625` used separate containers,
isolated Mix/Hex/rebar caches, the corresponding locally built Hex, OTP and
Elixir artifacts, and the locked rebar3 executable. Both retained lock-file
digests matched and the normalized release archives matched SHA-256
`36ba9f5f497319990efabcb73ad9dcd4d1c18c2f4f9bd519484575b17409dc41`.
The exploratory commands and outputs are in `hex-reproduction-2` and
`project-release-exploratory-1`. The recipe and coordinator were not part of
that historical project revision, and these observations do not constitute a
managed release provenance record, complete source attribution, inventory or
audit. They do not close T279-T281.

The two resolver caches contained matching archive hashes for all 24 Mix Hex
packages and all 18 rebar Hex packages observed in each run. A separate
offline native observation in the retained builder compared both extracted
release trees and their matching OTP installations. It reported Ubuntu
26.04 amd64, 2,332 release files, 20 ELF inputs, 9 libraries and 7 native
packages, while retaining `complete_inventory=false` and
`independent_provenance=false`; see
`project-release-exploratory-1/native-observation.json`.

The Hex source vendoring transforms were checked against the exact upstream
commits: all 32 vendored hex_core files matched revision
`10707bf90049c1431096a0c90eb7e9ea1af4ebe2`, and all 20 solver files
matched revision `510bdd5fa6b9f79408dad8e54902afb837eda5ef`. The
hex_core v0.21.1 tag itself points elsewhere and must not be substituted for
the recorded vendored revision. Hex's tracked CA bundle hashes to SHA-256
`3523731c0b29497456b65a9385b1ab7f7cb6f743542448b9db08c55e77939c3e`.
This is source evidence, not a complete managed dependency attribution.

The project-build helper was exercised twice in separate containers using the
retained builder image, the historical project snapshot above, separate OTP
and Elixir outputs, and the same source-built Hex archive. Each run used fresh
Mix, Hex and rebar caches. Both lock digests and normalized release archives
matched; the archive SHA-256 was
`2bd5c1a7d3e2680804b7d9ff05e46cdef8723000db064d7c444a98472b599b6f`.
The 24 Mix and 18 rebar package archive hashes matched across the two caches.
The retained inputs, logs and outputs are in `project-build-helper-1`. The
run used helper SHA-256
`fbe38ab8a5c68a36e3bc1208e84eda43c090207ba15dd355d346e6784401c8d3`;
a subsequent change made final archive publication atomic and was tested with
a simulated copy failure, not another full release build. These runs are still
exploratory: the helper was outside the historical source revision, both used
the same Hex archive, and the outputs do not establish complete provenance,
inventory or audit. No task or release gate is closed by this evidence.

The Hex helper was exercised independently in two network-disabled containers
using the retained builder image and the separate OTP and Elixir outputs. The
helper SHA-256 was
`bf13a1157bd9827baa091c9f6d6970a87756bd7796646b1efe0e1608086a35d9`.
The resulting ZIP byte hashes differed, but the comparison utility verified
the same 141 entry paths, contents and executable bits and reported normalized
SHA-256 `b7339c9c8ed4363b6297e5eb89a803f2dedd6631e0b3f747f81a4aae5e1df37e`
and Hex application version 2.7.0. Inputs, logs and outputs are retained in
`hex-build-helper-1`. The coordinator now supports locked Hex source
reproduction, but its integrated tests use fixtures; the real helper runs were
not made by the coordinator from the current revision. Complete embedded
source attribution, a managed project build, inventory and audit remain open.

On 2026-11-20 a managed run against clean project revision
`b5a12f876f1be88a3fc954ebb2df07a24d3d41ac` reused the retained builder
environment and independently built OTP and Elixir twice. Their normalized
archive hashes matched the OTP and Elixir hashes recorded above. The
coordinator then failed before producing its report: it put the Hex build log
in the output directory that the Hex helper requires to be empty. Inputs and
logs are retained in `native-toolchain-post-rebase-1` in the session workspace.

A regression reproduced that failure and passed after the coordinator moved
the Hex log outside the output directory. Separately, two network-disabled
container runs of `native-hex-build.sh` with the corresponding retained OTP and
Elixir installations produced matching 141-entry Hex archives: the comparator
reported normalized SHA-256
`b7339c9c8ed4363b6297e5eb89a803f2dedd6631e0b3f747f81a4aae5e1df37e`.
The archives are in `hex-post-rebase-validation-1`. This separate validation
does not establish a successful integrated coordinator run, project release
provenance, complete inventory or audit; T279-T281 remain open.

The corrected coordinator was then run on clean project revision
`105217545e6cf4011dc488800fdc7dfb30b59454` with the same retained builder
image and snapshot. Its two OTP, Elixir and Hex builds matched the normalized
hashes above; `otp-build.json` and the separate logs and outputs are retained
in `native-toolchain-post-rebase-2`. The report explicitly records that
inventory, independent provenance and audit are incomplete. The initial
attempt to start a follow-on isolated project build was denied because command
approval was unavailable.

On retry, two separate project-build containers used the corresponding OTP,
Elixir and Hex outputs and fresh dependency caches. Both succeeded, with relx
warnings about unavailable Elixir source files. Their normalized release
archives matched SHA-256
`d39dc867a2d62681bdb76a28c9c88a808f836e87b44b0b7dd61b806e16432b35`,
and their before/after lock digests matched. Logs, inputs, outputs and caches
are retained in `project-build-post-rebase-1`. The command to compare the
dependency-cache archive hashes was denied because interactive approval was
unavailable, so cache reconciliation has not been verified. These exploratory
builds share a builder image and are not managed project-build provenance,
complete inventory or audit evidence. T279-T281 remain open.

The project-build helper now emits `cache-archives.sha256` on successful
builds, with separate relative paths for the Hex and rebar3 archives. A
focused fixture verified independent-run equality, package-cache drift
detection even when release archives match, missing-archive refusal, and
verification against retained cache bytes. The helper also hashes all three
lock files before and after resolution, including `config/tooling.lock`.

The managed coordinator accepts `--rebar3 /absolute/path/to/rebar3` together
with `--elixir-dir` and `--hex-dir` for future project reproduction. It checks
the rebar3 binary against `config/tooling.lock`, runs the project build in two
separate containers with their corresponding toolchains, and compares
release, lock, cache, and lock-reconciliation report digests before writing
its report. It resolves all three Mix environments and reconciles every
rebar.lock and Mix.lock package archive against its outer digest and embedded
CHECKSUM against both `config/tooling.lock` runtime/management pins; missing,
extra, malformed, tampered, or cross-lock-disagreeing archives fail closed.
It also recomputes cache manifests from retained cache bytes on the host.
Fixtures cover these failure paths and report suppression.
The containers need package repository access and start with empty caches.
No managed project build has yet run on a clean revision. This evidence does
not establish independent native provenance, complete BOMs, or audit results;
T279-T281 remain open.

On 2026-11-20, native inventory platform selection now reads the host's
`/etc/os-release` and dpkg/machine architecture rather than assigning a fixed
platform label. It still accepts only Ubuntu 26.04 amd64; Ubuntu 24.04,
other distributions, malformed/duplicate identity fields and unsupported
architectures fail closed. Native package inventory evidence now cites the
observed OS identity, installed package database, loader cache and artifact
paths instead of a nonexistent static `native_system` lock entry. Missing
build-runtime, root-file, native-requirement and ERTS-file lock entries can
now be derived from the actual OTP/release trees; the resulting OTP application,
ERTS, root-file and ELF manifests are validated against the observed artifacts.
T279's platform, mismatch, missing-evidence, candidate-BOM and audit-failure
contracts are complete.

Each isolated project release build now emits a native observation containing
its release and OTP ELF manifests, Ubuntu/dpkg identity, native libraries and
source-attributed packages. The coordinator requires Ubuntu 26.04 amd64, checks
the evidence shape, records the report digest and rejects differing reports
between the two builds. It also checks unique package/library identities,
non-empty source package/version attribution, package ownership of observed
libraries, and that release-level package/library closure is included in the
broader native-system closure. It validates release ELF paths against the
release file manifest and checks the OpenSSL provider, NSS configuration,
launcher commands and their resolved library/package closure. Fixture controls
verify unsupported-platform rejection, package-observation drift, missing
source identity, duplicate package identity, mismatched library ownership and
an ELF path outside the release manifest. These reports explicitly remain
`complete_inventory=false` and `audit_performed=false`; the fixture results
are not a clean revision-bound managed build or independent provenance proof.
The targeted
`ERL_FLAGS='+S 1:1 +A 0' rebar3 eunit --generator=opendsc_update_tests:native_otp_builder_rejects_mismatched_builds_test_`
passed after adding those consistency checks, including duplicate package
identity rejection and suppression of the final report on invalid evidence.

`ERL_FLAGS='+S 1:1 +A 0' rebar3 eunit --module=opendsc_release_inventory_tests`
passed 21 tests, including synthetic platform rejection cases and a real
Ubuntu 26.04 observation of installed OTP ELF dependencies, native package
versions/source identities, launcher commands and OpenSSL provider. The
candidate/reconciliation suite
(`ERL_FLAGS='+S 1:1 +A 0' rebar3 eunit --module=opendsc_update_tests`) passed
65 tests, including managed per-build native-observation mismatch controls.
These are local tests and current-host observations, not a clean revision-bound
managed release, independent full native/build/release reconciliation,
both-profile inventory, or all-group audit. T279 is complete; T280, T281 and
T010 remain open.

On 2026-11-20, `ERL_FLAGS='+S 1:1 +A 0' rebar3 release` assembled a release
on the local Ubuntu 26.04 amd64 host. Running
`escript scripts/dependencies.escript native-observation --release-dir
_build/default/rel/opendsc --output _build/native-platform-observation.json
--build-otp current` observed 2,467 release files, 20 ELF inputs, 9 libraries
and 7 source-attributed native packages. The release manifest digest was
`9a3412a772d42e989dc8d96f3c47a533c6f8197a171f1583a85db6e3589d7d15`.
The report has no revision attribution and explicitly retains
`complete_inventory=false` and `audit_performed=false`; this single local
build is exploratory evidence, not independent reconciliation or T281
acceptance.

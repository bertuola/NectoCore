# Tasks: F2 - Project Governance and CI

**Input**: [specification](spec.md), [plan](plan.md), [research](research.md), [data model](data-model.md), [automation contract](contracts/automation.md), [documentation contract](contracts/documentation.md), and [validation quickstart](quickstart.md).

**Prerequisites**: Accepted F1 behavior and the constitution remain authoritative. Tests are required by the specification and constitution XI; write tests first and observe their intended failure before implementation. This file schedules work; no checkbox implies completed implementation or hosted acceptance.

**Organization**: Setup, shared prerequisites, five story slices in priority order, then integrated/hosted acceptance. US1 delivers independently testable core verification first; its full documentation/fuzzing acceptance scenarios are completed by US3/US5 and final integration, not silently waived. Tasks T001-T076 and T273-T281 are canonical work items; the evidence matrix below summarizes their current closure state and does not add duplicate checkboxes.

## F3 sequencing disposition (2026-11-05)

By explicit user direction, the currently open F2 tasks below are **not blockers
to starting F3 refinement or isolated F3 implementation**. This is a sequencing
decision only: it does not change any F2 checkbox, acceptance criterion,
advisory result, waiver, or hosted/release gate. F3 work must be kept separate
from this F2 worktree and must preserve the accepted F1 behavior. F2's required
quality evidence still applies to F3 changes; focused local validation is
required while hosted required checks are not yet established.

| Open F2 tasks (2026-11-05 snapshot) | F3-start effect | Gates that remained |
|---|---|---|
| T007, T010 | Do not block F3 design or isolated implementation. | Keep inventory/audit fail-closed; block F2 acceptance and release readiness until complete source mapping and advisory outcomes are truthful. The seven Noble glibc findings remain unresolved. |
| T016, T017, T023 | Do not block F3 design or isolated implementation. | Keep the format-only history, newer-runtime, and fork-runner evidence open for F2 acceptance. Do not claim F2's required formatting history exists. |
| T031, T048, T052, T055, T060 | Do not block F3 design or isolated implementation. | Keep private-reporting inspection, accepted-revision docs metadata, safe lock regeneration, and real reviewed update proposal open for their F2 requirements. |
| T068, T069 | Do not block starting F3 work. | Keep the complete negative-evidence matrix and fresh complete F2 baseline open; F3 work must use available focused checks and may not claim these gates passed. |
| T071-T076 | Do not block F3 design or isolated implementation. | Keep hosted protection, smoke-PR, accepted-main merge, live Pages, v0.1.0 release, and post-release evidence gates open. F2 acceptance/release and integration to main remain governed by the roadmap dependency on F2. |

At that snapshot all 18 open tasks (T007, T010, T016, T017, T023, T031, T048,
T052, T055, T060, T068, T069, and T071-T076) are nonblocking only for F3
work-in-progress. None had been marked complete, and this note did not
authorize merging F3 to main before the project-governance dependency is met.

**Update (2026-11-13)**: T007 has since been completed with production
default/test checks and schema-validated complete SBOMs; see the acceptance
record in `quickstart.md`. T010 and the other listed hosted/acceptance tasks
remain open.

## Format and paths

- Each task has a sequential ID, checkbox, exact repository-relative file paths, and a story label only inside a story phase.
- `[P]` identifies independent work within the explicitly described parallel batch, after that batch's prerequisites. It does not authorize concurrent edits to shared files.
- Paths below use Windows separators. Generated logs/reports belong under the selected build directory; reviewed evidence belongs in [quickstart.md](quickstart.md).
- All new build tooling honors `REBAR_BASE_DIR` and the selected profile, fails explicitly on invalid/missing inputs, and does not start the production application merely to check documentation/inventories.
- No new runtime settings, event names, alarms, routing, identifier representation, configuration reload, or management interface. Preserve F1 behavior and accurately represent T051's local pass and production-deployment limitation.
- Run CPU-intensive builds and tests sequentially: never overlap full suites or coverage runs, prefer the narrowest selector that proves the current change, and use bounded timeouts. Where supported, constrain Erlang workers for local validation (for example `ERL_FLAGS="+S 1:1 +A 0"`); do not lower coverage/fuzz thresholds or change acceptance semantics to reduce load. Inspect and stop only processes started for the current command, by their specific PID, and allow adequate shutdown time before treating a high-CPU run as hung.

## Phase 1: Setup (Shared Infrastructure)

**Purpose**: Establish an honest baseline, reconcile draft guidance, and prepare maintainer-controlled bootstrap.

- [X] T001 Record actual branch/toolchain/module/test baseline and the then-current F1 waiver in `specs\002-governance-ci\quickstart.md`; inspect `rebar.config`, `src\opendsc.app.src`, and F1 acceptance without treating historic test counts as a fresh run. The later T051 completion record supersedes that waiver status.
- [X] T002 Synchronize `docs\increments\F2.md` and the F2 command/design text in `docs\project-plan.md` with `specs\002-governance-ci\spec.md` and `plan.md`: native module/Markdown doctests in F2, separate nominal identities, supplemental locking, CycloneDX scanner input, Actions-only Dependabot, and retained `docs\development` paths; do not mark F2 delivered.
- [X] T003 Inspect hosted permissions/default branch and document the maintainer bootstrap procedure in `specs\002-governance-ci\quickstart.md`; establish `main` from accepted `master` history if necessary, coordinate workflow references, and reserve check registration/protection activation for T071 before the accepted F2 merge; lack of permission is a blocker, not a bypass.

## Phase 2: Shared Prerequisites and Acceptance Gates

**Purpose**: Freeze shared tooling and interfaces before dependent integration. T007's complete inventory/check/SBOM criterion is closed. T010 remains open because the complete all-group audit reports real advisories; its audit identity mapping and execution path are now exercised end to end. Neither blocks independently implementable documentation, policy, fuzz, coverage, update, or release-verification work. Preserve fail-closed behavior whenever a dependent command requires incomplete inventory/audit acceptance.

- [X] T004 Write failing pin/lock/inventory contract tests in `test\opendsc_tooling_tests.erl` and synthetic data under `test\fixtures\tooling`: reject missing/duplicate/malformed pins, unresolved graph edges, versions inconsistent with the approved lock for a resolution context, incompatible metadata for the same component identity, absent integrity, stale resolved artifacts, plugin-transitive drift, and bundled-asset tampering; preserve separately approved `(source, name, version)` identities across profiles/tool bundles, and exercise isolated `REBAR_BASE_DIR` and non-default profiles.
- [X] T005 Create `.tool-versions` and update `scripts\check_otp.escript` using the rules "One exact stable OTP version, initially 29.1.2", "One exact rebar3 version, initially 3.28.0", and "Explicit build-only mode allowing stable OTP 29.x; never changes the shipping pin"; "Reject missing, duplicate, malformed, or unsupported-major entries." Required/release execution explicitly disables compatibility mode.
- [X] T006 Select exact supported erlfmt, PropEr and rebar3_sbom releases/digests and the approved audit provider; pin existing rebar3_ex_doc 0.3.0 in `rebar.config`, `rebar.lock`, `config\tooling.lock`, and `rebar.config.script`; apply exact test/plugin/transitive constraints before resolution, freeze bundled ExDoc components/assets, and restore dependencies only after manifest changes. The initial external scanner pin is superseded by the explicitly approved source-attributed native OTP OSV v1 provider. Root application locking alone is not sufficient.
- [X] T007 Implement shared graph reconciliation and `check`/`sbom` commands in `scripts\dependencies.escript`, using stable 0.8.0's native `rebar3 sbom -o <file>` default/test XML intermediates, narrow XML-to-CycloneDX-JSON normalization, and `config\tooling.lock`; reject unsupported XML/DTD/entity constructs; enforce `name, version`: "Exact package identity; no floating version in accepted inventories"; `source`: "Hex package, exact Git revision, bundled tool asset, or OTP/toolchain component"; `integrity`: "Available package checksum or source/asset digest; missing required integrity is an error"; `purl`: "Canonical package URL where supported, including `pkg:hex/<name>@<version>` for Hex"; `groups`: "Nonempty subset of runtime, build, documentation, test; groups are not exclusive"; `shipped`: "True only when the component is actually included in the release"; `dependencies`: "References to other components; all references must resolve"; `evidence`: "Source manifest/lock/profile and resolved artifact identifying the component". Preserve identity `(source, name, version)` and validate complete CycloneDX schema/graph output rather than accepting JSON syntax alone.
- [X] T008 Prove two independent clean build/cache resolutions produce identical graph identities/checksums/bundled metadata and that changed plugin-transitive/bundled inputs fail T004 in `specs\002-governance-ci\quickstart.md`; use explicitly scoped temporary directories, not broad build-tree deletion.
- [X] T009 Write audit contract tests in `test\opendsc_dependency_tests.erl` and `test\fixtures\audit`: a real known-affected Hex identity through the selected SBOM path, a clean complete inventory, unsupported identities, missing locks, service interruption, scanner errors, and an empty runtime group with nonempty tooling groups; use inert vulnerable inventory data, never execute a vulnerable package.
- [X] T010 Implement and prove `audit` in `scripts\dependencies.escript` with the approved native OTP OSV v1 HTTPS provider over the reconciled/schema-validated CycloneDX graph; validate every response/page without advisory filtering and normalize exits to 0 clean/valid, 1 vulnerability/drift, 2 invalid input/service/tool error. Reports include "source revision, inventory digest, checked package identities, advisory identifiers/affected versions, service/tool status, and outcome (`clean`, `vulnerable`, or `error`)", plus provider/protocol/source attribution; "Unsupported source identity, missing lock data, or service failure produces `error`, never `clean`." Record the real Hex advisory match and successful all-group scan in `specs\002-governance-ci\quickstart.md`. Closed 2026-11-21: implementation and end-to-end audit contracts pass, and real default/test all-group scans returned valid `outcome=vulnerable` results with retained reports. A clean audit is not claimed; pending-package findings remain pending official patches.

T007-T010 consolidated progress: the audit command/reporting path and
end-to-end contracts cover the real pinned Hex scanner, known affected hackney
identity, clean tooling-only fixture, refused service, missing/tampered scanner
assets, ambient advisory-ignore suppression, malformed/omitted/contradictory
scanner results, native drift and error-report replacement. Fixture and
non-fixture reports remain distinct. T008's independent resolution proof and
T009's audit contract tests are complete; see `quickstart.md`. T007 is complete:
the paired-release-input gate validates the joined graph, profile
reconciliation, shipped attribution, native-system evidence, and CycloneDX
output; production default/test checks and complete SBOMs passed. Fixture and
partial release diagnostics remain explicitly incomplete. T010 now maps all
128 identities and completes the actual all-group scan, but remains open
because the valid scan outcome is `vulnerable` (exit 1), not `clean`. Preserve
all findings; do not weaken the readiness gate or create an overlapping
convergence phase.

The following build-runtime and integration entries are chronological
checkpoint evidence. Their incomplete/open-status wording describes the
snapshot when recorded; the current T007/T010 status is summarized above.

Current build-runtime evidence: the installed Linux OTP closure now has 20
application nodes plus separate ERTS/preloaded files, whole-file integrity pins,
1,822 independent application archive-byte matches and twelve scoped edoc/SNMP
relocations. Rebar3 imports and build native edges now resolve in the joined
graph. Exact crypto RUNPATHs undergo ordered resolution. The optional legacy
OpenSSL provider/configuration, reviewed NSS user/host backends and 17 launcher
host commands now have byte/owner/source-version checks and recursive native
edges. The native diagnostic has 57 components, eight shipped: 28 external
packages cover 42 required executable/library files. The joined graph has 124
components, or 126 with the explicit retained-validator source/SDK inputs.
Both retained native validator builds verify 202 patched Git-tracked source
files and their SDK distribution archives, producing 21-component tool diagnostics.
Those source/SDK nodes are not authenticated receipts, extracted SDK package
closure or original compiler provenance.

Production audit mappings now support canonical Hex/NuGet/Go purls and Ubuntu
24.04 source-package/version queries. Preflight rejects unsupported identities
before network access; exact inventory references preserve repeated purls in
different source contexts. A live Linux supported-subset probe checked 51
identities and returned 26 advisory matches (25 unique IDs) across nine binary
packages; Windows checked 23 supported identities without findings. These are
partial probes, not complete audit acceptance. T007/T010 remain unchecked:
generated-file mode/provenance, launcher loading policy, remaining vendored/
SDK/build-source attribution and unsupported advisory identities still need
closure. No pin update, advisory filter, mode normalization or TLS bypass was used.

Independent assembly evidence now reproduces all 673 native release files
(bytes and full modes) and the 35-component diagnostic graph with unchanged
pins; only evidence paths differ. A separate owned-copy Git-mode control
changes exactly the two configuration output modes, from 0777 to 0644, and is
correctly rejected by the existing root pin. Original modes are unchanged.
Native Git-mode portability remains blocked on a maintainer mode-policy
decision; repeat assembly does not authenticate template/compiler provenance.
Do not remove the readiness barrier or create another convergence phase while
these gates are open.

Linux release-attribution progress under T007: `release --release-dir
<directory> --otp-source <archive> --output <file>` now reconciles the native
OpenDSC/OTP/ERTS subgraph with `.rel`, exact shipped-file membership, resolved
artifacts and a pinned cached OTP source archive. Output uses the shared
graph/schema validator and is explicitly partial (`complete-release=false`).
T007 still needs complete source/tool/native-library integration; T010
remains blocked under the selected strict advisory policy. This is not a
new convergence phase or a completed all-group audit.

Validator recipe-attribution progress under T007: `tools` now verifies the
digest-pinned build recipe/native package lock and reconciles embedded
package versions/edges, project direct dependencies and runtime. Output
records source/SDK/lock associations and the exact reviewed nonembedded
package set. Windows/Linux contract and actual schema-validation evidence
is in `quickstart.md`. This is input consistency, not authenticated build
provenance or a complete build/tool inventory; T007/T010 remain unchecked.

Validator shared-graph integration under T007: the actual `check`, `sbom`
and `audit` inventory now includes the same 19 reviewed validator components
as `tools`, with complete recipe/native-lock properties. The shared graph
has 67 components after the rebar3 slice below; native default/test package sets do not acquire validator
identities. Drift/missing inputs fail before readiness, without replacing
an existing BOM or claiming checked audit packages. Full shipping/native/
toolchain/source attribution and actual all-group audit remain open;
T007/T010 are deliberately unchecked. See current quickstart evidence.

Linux release shared-graph integration under T007: paired `--release-dir`
and `--otp-source` inputs now join eight shipped components (OpenDSC/
OTP/ERTS plus reviewed release-root files) into actual `check`, `sbom` and
`audit`, retaining all properties/edges and native package contexts. The actual 80-component
CycloneDX graph passes schema validation before the unchanged exit-2
barrier. Root coverage checks exact layout, 15 file paths, bytes and executable
bits against `otp_release.root_manifest`, plus repository configuration inputs.
This is reviewed generated-output attribution, not authenticated relx
source-to-output provenance or independent native-checkout reproducibility.
Remaining gaps are release generation provenance/portability, external native-library
and complete toolchain/source attribution, plus T010's supported complete
advisory coverage. Native OTP OSV TLS now verifies on Windows and Linux.
Upstream signed OpenVEX exists, but
its examined exact-version statements do not yet establish complete ERTS
coverage. No fallback or waiver was adopted; T007/T010 remain open.

Rebar3 build-tool attribution under T007: the actual Windows/Linux escripts
share the reviewed SHA-256, and all ten embedded application versions/
declarations are pinned and joined into the shared graph. Windows launcher
bytes are independently verified before interpreting its sibling path.
Build/documentation/test, nonshipped source contexts and internal edges stay
separate from Hex/native application package sets. Imported OTP names are
retained explicitly, not claimed as fully attributed graph components.
Current membership is 67 without release inputs / 80 with them (eight
shipped). Bundle metadata does not authenticate upstream source/build
provenance or identify all vendored modules. T007/T010 remain unchecked.
Configuration modes/root pin remain unchanged by maintainer choice.

Native ELF requirements under T007: byte-only inspection of all shipped
regular files now reconciles 16 ELF64 little-endian x86-64 programs (14 ERTS,
two `os_mon` ports) with exact per-file library names and interpreter path
in `otp_release.native_requirements`. Scoped JSON manifest/digest properties
survive the shared CycloneDX projection; malformed/unsupported declarations
fail with exit 2 and reviewed-manifest drift with exit 1. Counts remain
80/eight shipped after recursive native attribution below. ELF declarations
alone do not prove `dlopen` closure or waive advisory coverage.

Recursive native attribution under T007: `otp_release.native_system` pins
seven required library/loader files in five Ubuntu 24.04 amd64 packages.
The inspector reconciles unique compatible loader-cache resolutions, canonical
paths, file SHA-256, recursive ELF requirements, installed binary/source package
versions, architecture and ownership. Cycles are supported; unresolved/unused
locked libraries, ambiguous/missing loader entries, loader overrides and drift
fail explicitly. Five runtime dependencies are external (`shipped=false`), with
canonical qualified Debian purls and source/file properties. This produces 13
partial-release components or 80 joined components; exactly eight are shipped.
Installed dpkg source associations and required-file digests are not authenticated
source/package archives or exhaustive NSS/`dlopen` coverage. Retained kerl metadata
has no effective configure/build log; the original build directory is absent.
The current NSS configuration also references `systemd` for passwd/group, outside
the seven-file closure. An isolated same-version cached-source kerl build now
succeeds and retains effective configuration/build logs without replacing the
installed runtime. Its ERTS text/data differ from the original, so those logs
are not claimed as original-build provenance. These obligations and T010
remain open. Current configuration modes/root pin are preserved.

Shipped OTP archive attribution under T007 now checks all 613 source, BEAM
and include files in the five shipped OTP applications against exact cached
archive bytes. Nine reviewed relocations account for os_mon source/header
and generated Diameter headers; absent, changed, malformed or unused mappings
fail explicitly. CycloneDX retains scoped per-file path/origin/hash manifests
and counts. This closes that byte-association gap, not ERTS build provenance,
active build-runtime OTP/native dependencies or full generation attribution.

TLS verification now succeeds through the actual native OTP provider on both
platforms. The real hackney 1.20.1 lookup retains ten advisories, including
GHSA-vq52-99r9-h5pw. Supported-subset probes are not all-group audit acceptance:
18 actual NuGet purls returned no advisories, while Ubuntu:24.04 source-version
queries report seven glibc advisories for 2.39-0ubuntu8.9. Cached apt metadata has
no newer libc6 candidate. No advisory was suppressed and no OS package was
updated; T010 cannot be declared clean on this evidence.

**Historical tooling milestones:** The following investigation notes preserve
their checkpoint-local results/blockers. Current T007-T010 status is recorded
above and in the latest quickstart evidence; earlier unresolved T008/T009 or
Linux-entrypoint statements below are not current blockers.

Embedded-tool progress: `tools --output` now extracts and schema-validates
the actual pinned host binaries' Go/.NET closure (214 Windows components),
with explicit tool-only/incomplete-release scope, asset-bound integrity,
canonical package URLs, prerelease/pseudo-version support and adversarial
binary/CLI tests. Existing inventory/SBOM regression generators pass.
A real partial-inventory scan recognized 213 packages and returned findings
against six embedded components; the unsupported validator project remained
visible. Both currently pinned upstream tool releases are still latest.
T007-T010 therefore remain open: resolving the vulnerable binary closures
requires validated patched-build/tool-selection work; no clean
repository audit, full tool-source/shipping closure or independent-resolution
proof is claimed. See `quickstart.md` for measured results and advisory IDs.

The user approved patched-source-build investigation. A patched Windows
validator now passes 34 upstream validation tests, valid/invalid BOM probes
and an actual 18-package scan, and has byte-identical independent builds.
The scanner candidate builds and passes real affected-Hex/clean-validator
probes; its 194 supported embedded identities reconcile exactly. Go 1.27.3
and x/net v0.62.0 clear their earlier findings, but GO-2026-5932 remains on
x/crypto despite no affected OpenPGP imports in the actual Windows closure.
That advisory has no fixed module version. Official pins remain unchanged;
a replacement dependency chain or explicit package-applicability policy
decision is required before promotion. Linux/source/SDK attribution and
complete repository/resolution proof remain open. No overlapping tasks added.

Replacement investigation selected by the user: a TLS-verified native OTP
client successfully queried real Hex/NuGet/Go identities through OSV v1,
including the known Hex finding and the unwaived no-fixed Go finding.
The user subsequently approved native OTP API-client implementation.
The provider/lock/CLI/tool-inventory migration now removes the external Go
scanner rather than suppressing its findings. Focused native protocol and
real affected/clean CLI tests pass; the actual complete-inventory and
validator/source/resolution gates still keep T007-T010 open.

Validated source-build follow-through: the validator pins now name honest
native source-built Windows/Linux assets. The committed recipe verifies
SDK archive SHA-512, native NuGet-lock SHA-256 and locked package content,
normalizes source line endings, and emits build provenance. Windows builds
through the durable entrypoint reproduce byte-for-byte with independently
extracted SDK/source/NuGet directories; two native Linux builds reproduce
using equivalent .NET commands. Both native targets pass valid/invalid BOM
probes; Linux passes all 34 upstream validation cases. The native OSV
provider scans each actual 19-component/18-purl closure with no findings or
suppression. The Linux escript entrypoint, full tool-source/SDK/shipping
attribution, complete graph integration, independent rebar resolutions and
actual all-group scan remain open. This does not complete T007-T010 and
adds no duplicate convergence tasks. See the latest `quickstart.md` evidence.

- [X] T011 Write strict-documentation wrapper tests in `test\opendsc_ex_doc_tests.erl`, then implement `scripts\ex_doc_strict.escript` using the locked bundled asset, supported provider `--ex_doc` override, safe executable/argv forwarding, fatal warnings, and child status/output propagation; reject missing assets/unsupported flags and demonstrate a real unresolved reference makes the provider fail.
- [X] T012 Prove installed native `ct_doctest:module/1,2,3` and `ct_doctest:file/1,2,3` invocation/result handling with isolated fixtures under `test\fixtures\doctest`, and record executed versus skipped/comment-only results plus strict ExDoc proof in `specs\002-governance-ci\quickstart.md`; do not introduce a custom Markdown interpreter or claim that all F1 docs already pass.

T011 is complete with Windows and native Linux clean/failing/restored provider
controls, locked-asset/input/argv/status/deadline contracts, and portable LF/
executable script metadata. T012 is also complete with native module/file API
contracts, execution witnesses, exact skip/missing results and a bounded owned
worker on both platforms. See the current quickstart evidence. The broader
documentation closure tasks and whole-project ExDoc acceptance remain open:
missing pages/public documentation and operative-example inventory are
separate work. T010 still prevents whole-foundation acceptance; T007's
inventory/check/SBOM criterion is complete.

**Checkpoint**: Shared APIs and the strict documentation foundation are available to dependent work. T007's complete inventory/source-accounting criterion is closed; T010's supported all-group audit remains open. Neither status is a blanket prerequisite for independent story implementation.

## Phase 3: US1 - Merge Only Verified Changes (P1, Core MVP)

**Goal**: Provide real core quality/audit checks, safe advisory compatibility, inclusive fresh coverage, and separately identifiable formatting adoption.

**Independent test**: Run valid and deliberately invalid core changes through the read-only workflow; verify failures for format/build/xref/types/tests/coverage and separate advisory results. Final merge eligibility for the complete F2 contract also requires T067-T073.

### Tests first

- [X] T013 [P] [US1] Add isolated warning/xref regression fixtures and runner tests in `test\opendsc_quality_tests.erl` and `test\fixtures\quality` for N1 and each N2 category: undefined, deprecated, unsafe, and undocumented calls; retain OTP 29 default warnings for deprecated catch, exported subexpression variables, and/or operators, alias matches, and reject obsolete guard tests removed by OTP 30.
- [X] T014 [P] [US1] Add fresh coverage contract tests in `test\opendsc_coverage_tests.erl` and `test\fixtures\coverage`: four covered/one uncovered executable lines accepts exactly 80%, below 80% fails, absent EUnit/CT exports and missing handwritten-module instrumentation fail even if the numeric denominator would report 100%.
- [X] T015 [P] [US1] Add production-path nominal-confusion mutation tests in `test\opendsc_identifier_tests.erl`; require Dialyzer diagnostics when a known realm is passed through a real host signature and peer/session identity confusion wherever present, not merely in standalone nominal-type fixtures.

### Implementation

- [ ] T016 [US1] Configure erlfmt in `rebar.config` and run `rebar3 fmt` over all handwritten `src\*.erl`, `test\*.erl`, headers, scripts/build terms supported by the formatter; submit and merge an early dedicated formatting-only PR, with formatter installation/locked prerequisites delivered separately beforehand and no functional changes included. Isolate that PR from unfinished F2 work and intentionally red tests; run F1's required local compile/xref/Dialyzer/EUnit/CT/combined-coverage validation, retain T051's local pass and its production-deployment limitation, and record bootstrap review/results before merge. This is not the final F2 acceptance PR or permission to bypass existing protection.
- [ ] T017 [US1] After the early formatting-only PR is merged, record its actual surviving main-history hash in `.git-blame-ignore-revs` and explain use in `docs\development\coding-guidelines.md`; if squash rewrites the hash, record the resulting formatting-only hash and never squash functional work into it. Update the F2 branch from main before continuing; if awaiting the maintainer merge, leave this task blocked rather than inventing a hash.
- [X] T018 [US1] Enable native undefined/deprecated/unsafe/undocumented analyses and retained local checks in `rebar.config`, repair only coupled F1 warning/call issues in `src\*.erl` and `test\*.erl`, and retain warnings-as-errors and all OTP 29 defaults; document supported cross-module helpers instead of blanket suppression. Pinned-toolchain xref and independent negative-category evidence are recorded in `specs\002-governance-ci\quickstart.md`.
- [X] T019 [US1] Declare/export nominal host, realm, peer-id and already-present session-id types in `src\opendsc_config.erl` and propagate explicit config/peer/context maps and typed host/realm normalization through `src\opendsc_service.erl`, `src\opendsc_registry.erl`, and actual consuming modules; retain binary runtime values and admission/validation order, and make T015 fail as intended before restoring the valid code. Production-path Dialyzer mutation, compile, focused tests and runtime-preservation evidence are recorded in `specs\002-governance-ci\quickstart.md`; no session identifier was introduced because F1 has none.
- [X] T020 [US1] Implement fresh-export/module-accounting checks in `scripts\check_coverage.escript` and configure `rebar.config` for combined EUnit/CT coverage with `rebar3 cover --min_coverage=80`; exclude only generated dictionaries with per-exclusion justification and pass T014 without rounded-percentage or empty-inventory shortcuts. Implementation, focused T014 contracts, and a local coverage-checker run are evidenced in `specs\002-governance-ci\quickstart.md`; successful full EUnit/CT baseline acceptance remains T069.
- [X] T021 [US1] Create `.github\workflows\ci.yml` with full-SHA action pins, `ubuntu-24.04`, every PR and main push without path filters, read-only validation, and exact checks `F2 / quality-pinned`, `F2 / dependencies`, `F2 / compatibility-29`; wire core format/build/xref/Dialyzer/EUnit/CT/coverage and fail-closed inventory/audit commands, reserve later docs/Pages additions for T050/T051, and never represent this initial slice as full F2 acceptance. Local structure/command wiring evidence is recorded in `specs\002-governance-ci\quickstart.md`; full fresh-run acceptance remains T069/T070 and T007/T010.
- [X] T022 [US1] Add explicit latest-stable-29 resolution/compatibility mode and strict shipping lanes to `.github\workflows\ci.yml`; keep failures visible in a separate advisory job without masking/cancelling required checks, use 45-minute quality/compatibility and 15-minute dependency timeouts, cache by OS/exact versions/locks/options, and never restore old coverage or privileged outputs from PR caches. Local workflow wiring is recorded in `specs\002-governance-ci\quickstart.md`; actual newer-runtime, registered-check, and hosted branch-protection evidence remains T023/T071-T073.
- [ ] T023 [US1] Exercise core red/green checks, actual newer-29 compilation/tests past the runtime pre-hook, and required fork IPv4/IPv6 execution; record revision/toolchain/results in `specs\002-governance-ci\quickstart.md`, treating unavailable loopback families, missing/cancelled tests, or absent permissions as failures/blockers rather than successful skips.
- [X] T024 [US1] Document exact local verification, required/advisory separation, clean coverage, compatibility policy, and remaining full-F2 integration dependencies in `docs\development\testing.md` and `docs\development\coding-guidelines.md`; preserve F1 protocol/privacy assertions and accurately state T051's status and limitations.

**Checkpoint**: Core CI is independently demonstrable, not yet the full F2 merge/hosted acceptance baseline. US3 adds documentation gates; US5 adds generated-input cases to normal CT; final protection is verified after all required gates exist.

## Phase 4: US2 - Understand Participation and Reporting Rules (P1)

**Goal**: Deliver legal, contribution, conduct, support, and release-history policies with an accessible private reporting route.

**Independent test**: Navigate from the entry page to every policy, validate exact agreed text/semantics, and inspect enabled private reporting without submitting a fabricated vulnerability.

### Tests first

- [X] T025 [US2] Add policy-content/link acceptance tests in `test\opendsc_governance_tests.erl` for license/application identity, DCO manual-review policy, conduct contact/version, supported versions/timelines, SemVer/Unreleased, and absence of a blocking DCO/CLA requirement.

### Implementation

- [X] T026 [P] [US2] Add complete Apache-2.0 text in `LICENSE` and `Apache-2.0` application metadata in `src\opendsc.app.src`; no per-file SPDX requirement and no new runtime dependency.
- [X] T027 [P] [US2] Create `CONTRIBUTING.md` covering proposals, local validation, PRs, DCO 1.1 `Signed-off-by:`, manual sign-off review, zero approvals while solo/one with a second maintainer, all merge methods, strict freshness, and links to `docs\development`; no automated blocking sign-off gate or CLA.
- [X] T028 [P] [US2] Create `CODE_OF_CONDUCT.md` using Contributor Covenant v2.1 and enforcement contact `stefano.bertuola@gmail.com`, retaining required attribution and private handling instructions.
- [X] T029 [P] [US2] Create `SECURITY.md` directing reports to GitHub private vulnerability reporting, latest 0.x minor support, best-effort 7-day acknowledgement/30-day update, and coordinated disclosure after a fix; explicitly avoid SLA guarantees.
- [X] T030 [P] [US2] Create `CHANGELOG.md` in Keep a Changelog format with truthful F1/F2 Unreleased entries and planned first `v0.1.0` release/minor-per-subsequent-increment policy; reconcile already-existing 0.1.0 application/relx metadata without claiming a new version introduction or an already-published release.
- [ ] T031 [US2] README policy links and T025 are locally complete; still requires a maintainer to enable/inspect GitHub private vulnerability reporting and record the verified working route/settings in `specs\002-governance-ci\quickstart.md`. No hosted setting was changed.

**Checkpoint**: Policies and private reporting are independently usable. README's complete structure/status enforcement belongs to US3.

## Phase 5: US3 - Read Complete, Trustworthy Documentation (P1)

**Goal**: Complete F1 API/configuration/operator/developer documentation, execute examples, generate the event catalogue, and publish one revision-correct site.

**Independent test**: Build from a clean checkout, inventory all APIs/parameters/pages/examples/events, inject N3/N4/N7/N8 defects and a real ExDoc warning, then inspect the live accepted-revision site after T074.

### Tests first

- [X] T032 [P] [US3] Create `test\opendsc_docs_SUITE.erl` tests discovering handwritten application/source modules and EEP-48 exports/types/callbacks via `code:get_doc/1`; fail missing public docs, hidden supported helpers, missing/extra configuration rows, wrong defaults/units, unregistered raw/normalized readers, or blanket callback exclusions.
- [X] T033 [P] [US3] Add example-inventory contract tests in `test\opendsc_examples_tests.erl` and `test\fixtures\examples`; classify module/Markdown/shell/illustrative/manual examples, fail wrong outputs at both doc locations, unsupported/unclassified runnable blocks, unexpected empty/comment-only execution, stale skip lists, and setup/cleanup failures.
- [X] T034 [P] [US3] Add event preservation/catalogue tests in `test\opendsc_events_tests.erl` and catalogue/status command tests in `test\opendsc_catalogue_tests.erl`; cover missing/untracked/stale output, literal/configuration-returned event names, captured F1 events, common/null/allowlisted fields, watchdog conditional levels, unknown-event fallback, synthetic sensitive-data non-disclosure, and missing/duplicate/malformed roadmap rows.

### Implementation

- [X] T035 [US3] Add `schema/0` to `src\opendsc_config.erl` sharing current defaults/constraints without changing validation; enforce `parameter`: "Stable bootstrap key or peer JSON path"; `source`: "`bootstrap` or `peer_file`"; `type, unit`: "Validation type and `ms` for durations"; `default`: "Existing F1 value, `required`, or explicitly optional/absent"; `valid_values`: "Range, enum, literal-IP/identity format, and conditional presence rules"; `change_class`: "`cold` for every F1 setting"; `invalid_effect`: "Startup failure or skip/log entry under the existing F1 policy"; `readers`: "Nonempty list of production modules consuming the raw or normalized parameter". Include ten bootstrap keys/seven peer fields, outbound-only port/local_address, IP-family matching, duplicates/unknown-field policy, and many-to-many actual readers.
- [X] T036 [US3] Complete substantive module/function/type/callback documentation across all handwritten `src\*.erl`, including `opendsc_app`, `opendsc_service`, and `opendsc_sup`, supported cross-module helpers, errors/contracts, and introducing release 0.1.0; add exact schema-derived Configuration tables with Parameter/Source/Type/Default/Valid values/Change class/Effect columns or "This module reads no configuration." Explicitly classify runtime-only callbacks and compiler-generated exports.
- [X] T037 [US3] Create `src\opendsc_log_events.erl` and refactor `src\opendsc_log.erl` to share existing context/allowlist/level definitions, retaining "unique binary event name, description, existing default/conditional level policy, common context fields, event-specific fields, and meaning of explicit null/optional fields"; preserve watchdog okay/other levels and unknown-event fallback, and document the new registry/API/Configuration section.
- [X] T038 [US3] Implement deterministic `scripts\gen_catalogues.escript` generation/`--check` and generate `docs\operations\log-events.md`; sort events/fields, use stable line endings/no timestamps, compare expected bytes without rewriting in check mode, reject missing/untracked/stale outputs, and pass only T034's event/catalogue tests here without new emitted events. README/status tests from T034 require T047; join both test groups at T049.
- [X] T039 [P] [US3] Complete `docs\getting-started.md`, `docs\installation.md`, and `docs\configuration.md` for current plain release/loopback use, exact prerequisites, startup-only peers, every schema property, and safe runnable/illustrative examples; do not require Elixir before F15 or imply systemd integration before F11.
- [X] T040 [P] [US3] Complete `docs\architecture.md`, `docs\operations\lifecycle.md`, and `docs\operations\troubleshooting.md` with delivered supervision/admission/request-error/lifecycle behavior, bounded concurrent cause-2 shutdown, existing diagnostic actions, and separately identified future operational sections.
- [X] T041 [P] [US3] Complete `docs\development\architecture.md`, `docs\development\module-design.md`, and `docs\development\event-processing.md` with process/state/ETS ownership, actual public boundaries and request/log processing; extend `docs\development\testing.md` and `docs\development\coding-guidelines.md` after T024, not concurrently with it.
- [X] T042 [P] [US3] Create future-content pages `docs\deployment.md` (F11), `docs\backends.md` (F13/F16), `docs\operations\alarms.md` (F5), `docs\operations\monitoring.md` (F17), `docs\interop\README.md` (F7), `docs\api\README.md`, `docs\api\management.openapi.json` (F15), `docs\api\backends.openapi.json` (F16), `docs\development\behaviours.md`, and `docs\development\backend-development.md` (F13); name completing features, preserve delivered portions, and label JSON placeholders as non-OpenAPI/not implemented rather than fake working contracts.
- [X] T043 [P] [US3] Write six MADR records in `docs\adr\0001-license.md`, `0002-toolchain-standards.md`, `0003-vendor-id.md`, `0004-disconnect-cause.md`, `0005-startup-peer-configuration.md`, and `0006-governance.md`: context/decision/consequences/status for Apache-2.0, OTP29/Elixir1.20-from-F15/3GPP R19, Vendor-Id10415, DO_NOT_WANT_TO_TALK_TO_YOU, startup-only unversioned JSON until F10, and agreed PR/sign-off/review policy.
- [X] T044 [US3] Define operative-page/example inventory in `test\fixtures\documentation-inventory.config` with each page's title/purpose, delivered/placeholder state, completing increment, public/internal classification, and introducing release; each runnable example records "document, location, language, input, expected result, setup/cleanup, and timeout" and "An illustrative block carries a reason instead of a passing execution result." Classify historical increment/spec prose as design material, not current runnable instructions.
- [X] T045 [US3] Implement native module/Markdown doctest execution and inventory/result handling in `test\opendsc_docs_SUITE.erl` using `ct_doctest:module/1,2,3` and `ct_doctest:file/1,2,3`, plus bounded isolated shell-smoke equivalents; check errors/exceptions/missing/skipped counts, finite timetraps, expected/observed output, reproduction command, synthetic loopback inputs, and restored application/logger state; pass T033 without a second interpreter.
- [X] T046 [US3] Implement exact schema/property/reader/API/page/guide-link completeness checks in `test\opendsc_docs_SUITE.erl` using parsed source and compiled docs, not substring matching; distinguish passing a whole map from reading a field and document narrow callback/derived-field classifications; pass T032's public-API/schema checks and T034's applicable event-completeness checks; defer README/status checks until T047 and combined documentation acceptance until T049.
- [X] T047 [US3] Rework `README.md` in the exact eleven-section project-plan order, include learning notice/CI and exact-run coverage indicators/current capabilities/limits/requirements/quick start/config/docs/standards/layout/policies, and implement full feature-ID/status parsing in `scripts\check_readme.escript` against `docs\project-plan.md`; reject missing/duplicate/malformed rows and keep changelog/waiver/release claims truthful.
- [ ] T048 [US3] After T065 creates the threat model and T044's inventory is refreshed to include it, wire all guides/policies/ADRs into one warning-fatal ExDoc site in `rebar.config`, keep `doc` ignored in `.gitignore`, include accepted revision and pinned-run coverage metadata, and validate every extra/internal API link; mark deferred full logging/retention as F4 and never replace delivered F1 lifecycle content with a blanket placeholder.
- [X] T049 [US3] Run focused docs/catalogue/example checks and controlled N3/N4/N7/N8 plus strict-warning failures, restore valid files, and record results/counts in `specs\002-governance-ci\quickstart.md`; include both module and Markdown examples, public function/type/callback omissions, missing/extra params, hidden helpers, wrong units/defaults, and newly untracked catalogue output.
- [X] T050 [US3] Extend `.github\workflows\ci.yml` required quality execution with docs CT/completeness/examples, catalogue `--check`, README consistency, and strict ExDoc; ensure new handwritten registry instrumentation is included in coverage and no missing command/input is replaced by a green fallback.
- [X] T051 [US3] Add gated main-only Pages artifact/deploy jobs to `.github\workflows\ci.yml`, dependent on successful required main checks; scope `pages: write`/`id-token: write` to protected `github-pages` deployment, use 10-minute publication timeout, embed/check revision and coverage, serialize/reject stale deployments, and expose artifact/deploy failures without making post-merge Pages a circular PR requirement.
- [ ] T052 [US3] Document Pages/environment setup and local-to-hosted doc validation in `docs\development\testing.md` and `specs\002-governance-ci\quickstart.md`; verify build/artifact revision locally now and defer actual public-site/stale-deploy acceptance to T074.

**Checkpoint**: All delivered documentation, including the US5-owned threat model completed early at T065, is complete and tested. Publication implementation is ready; hosted proof follows the accepted main merge.

## Phase 6: US4 - Keep Dependencies and Releases Accountable (P2)

**Goal**: Build on the proven shared audit graph with reviewed update proposals and immutable, complete release inventories.

**Independent test**: Reproduce the affected-Hex finding, inspect/deduplicate an update proposal, reject malformed/incomplete release attempts, and download/reconcile the first actual release asset at T075.

### Tests first

- [X] T053 [P] [US4] Add update detection/proposal tests in `test\opendsc_update_tests.erl` with fixture metadata under `test\fixtures\updates`; cover newer stable OTP29 patch/Hex package, unsupported major/prerelease filtering, duplicate open proposals, permission/network errors, exact lock regeneration, and no direct-main/auto-merge path. The focused module passed 12/12 tests; fixture scope and the separate unperformed real-proposal gate are recorded in `specs\002-governance-ci\quickstart.md`.
- [X] T054 [P] [US4] Add release verification/inventory tests in `test\opendsc_release_tests.erl` and `test\fixtures\release`; reject invalid SemVer, mismatched tag/application/relx version, non-main-reachable revision, compatibility override, incomplete graph/groups/shipped attribution, missing toolchain references, upload failure, and conflicting retry assets. Focused verifier/inventory/retry tests and the upload-failure workflow contract are recorded in `specs\002-governance-ci\quickstart.md`.

### Implementation

- [ ] T055 [US4] Implement package/OTP metadata update and deduplicated branch/PR proposals in `scripts\check_updates.escript`, reading `.tool-versions`, `rebar.lock`, and `config\tooling.lock`; reuse the reconciled graph and normal resolver, fail visibly on network/permission errors, and use stable package/version proposal identities with no direct main updates or auto-merge. Integrate the independently verified candidate regeneration from T274-T275 and audit controls in T276; do not remove the existing unsafe-update refusal before those controls work.
- [ ] T056 [US4] Create `.github\dependabot.yml` for GitHub Actions only and `.github\workflows\updates.yml` for scheduled/manual Hex/tool/OTP patch proposals with pinned actions and narrowly scoped content/PR write permissions; document repository-token CI approval requirements without assuming unsupported rebar ecosystem support or adding a PAT. A read-only discovery job is configured but not hosted-verified; the proposal job still fails explicitly until candidate builds and write-capable publication are isolated. Historical local configuration evidence does not close this gate. Executing a real proposal remains the separate T060 acceptance gate.
- [X] T057 [US4] Complete release verification/build orchestration in `scripts\verify_release.escript` and `.github\workflows\release.yml`: validate full SemVer/main reachability/exact target metadata, run all pinned required checks on the tag revision with compatibility disabled, generate/reconcile CycloneDX via `scripts\dependencies.escript`, create draft assets, and publish only when complete; restrict `contents: write` to publication. Local workflow/script implementation review and focused verifier tests are recorded in `specs\002-governance-ci\quickstart.md`; no tag or hosted run was performed.
- [X] T058 [US4] Implement idempotent same-tag/revision asset retries and explicit failure on mismatched existing assets in `.github\workflows\release.yml`; enforce "verified accepted revision -> version tag -> verification/build -> draft assets -> complete published release; any build/inventory/upload failure leaves an explicit failed/incomplete result" and "Retry may finish the same immutable tag, but must never move it to hide a failure." Focused retry-state tests and local fail-fast workflow review are recorded in `specs\002-governance-ci\quickstart.md`; T054's upload-failure test and hosted release acceptance remain separate.
- [X] T059 [US4] Document update approvals, scanner remediation/fail-closed behavior, lock regeneration, actual-shipped versus development groups, SemVer/minor-per-increment, first tag and retry procedures in `docs\development\releasing.md` and link it from `CONTRIBUTING.md`/`rebar.config`; preserve source-inventory references for OTP/rebar/toolchain components.
- [ ] T060 [US4] Execute T053/T054 and a real reviewed/deduplicated update proposal, recheck N9/N12 with the locked scanner, and record proposal/run URLs plus inventory-group reconciliation in `specs\002-governance-ci\quickstart.md`; a not-yet-released SBOM is a candidate artifact, not proof of FR-027.

**Checkpoint**: Audit, update, and release mechanisms are independently tested. Actual v0.1.0 publication remains T075 after all stories and accepted-main verification.

## Phase 7: US5 - Exercise F1's Untrusted Input Boundaries (P2)

**Goal**: Close F1 fuzzing/threat-model debt without expanding protocol behavior or weakening isolation/privacy.

**Independent test**: Run both bounded generated-input paths at required counts, replay injected failures, verify surviving peers/log cleanup, and review the threat model against the actual code.

### Tests first

- [X] T061 [US5] Add expected-policy fixtures and intentionally failing regression/replay tests in `test\opendsc_fuzz_SUITE.erl` and `test\fixtures\fuzz`, reusing `test\opendsc_capture_handler.erl` and `test\opendsc_test_peer.erl`; distinguish documented whole-file/startup failure and per-entry rejection from uncontrolled crashes, and never commit an intentionally broken production mutation.

### Implementation

- [X] T062 [US5] Implement bounded PropEr peer-file generators/properties in `test\opendsc_fuzz_SUITE.erl`: at least 1,000 trials per required run, finite nesting/peer/binary limits and CT timetraps, malformed JSON/entries, duplicate/unknown fields, identity boundaries, conditional fields/families, exact F1 diagnostic/result policy, and application/logger/temp-file cleanup.
- [X] T063 [US5] Implement capabilities-admission generators/properties in `test\opendsc_fuzz_SUITE.erl`: at least 100 trials each for IPv4 and IPv6 per required run, bounded CER identity/source-address/direction/shared-address/duplicate combinations, complete-match-only admission, existing rejection/events, and an unrelated valid connected peer surviving rejected attempts; missing family support is an explicit failure.
- [X] T064 [US5] Add minimized counterexample reporting and documented `proper:check/3` replay helpers to `test\opendsc_fuzz_SUITE.erl`, inject a regression separately in each production boundary in isolated worktrees, prove N11 detects/replays each, restore valid inputs, and record counts/timetraps/reproduction/cleanup in `specs\002-governance-ci\quickstart.md`.
- [X] T065 [US5] Execute this documentation task early, after T047 and before T048: write substantive `docs\security\threat-model.md` covering assets/trust boundaries, trusted network, unauthenticated TCP, identity/source-address limitations, peer parsing, untrusted logging, resource exhaustion, GSMA FS.19 categories, current mitigations/evidence/residual risks, and deferred feature boundaries; do not claim TLS/auth/authorization/rate protections not yet implemented. Refresh `test\fixtures\documentation-inventory.config` from T044 with this page/examples; later T066 reconciles the model's evidence with measured fuzzing results.
- [X] T066 [US5] Document fuzz bounds, replay, diagnostics/privacy assertions, and threat-model maintenance in `docs\development\testing.md`; run new properties plus original F1 integration regressions through normal CT in `.github\workflows\ci.yml`, record measured CT coverage, and ensure the new threat-model page is included in ExDoc/example inventory. Local integration and CT evidence are reconciled in `specs\002-governance-ci\quickstart.md`; this does not close T020/T069, which still require successful fresh EUnit+CT exports and the complete 80% coverage acceptance sequence.

**Checkpoint**: Both input paths execute on every required run and are reproducible; all F1 regressions/privacy behavior and T051's verified result and limitation are preserved.

## Phase 8: Polish, Integrated Acceptance, and Hosted Completion

**Purpose**: Prove the complete contract, activate hosted enforcement before merge, and collect post-merge/tag evidence honestly.

- [X] T067 Reconcile the complete FR-001 through FR-029/SC-001 through SC-008 matrix in `specs\002-governance-ci\quickstart.md` against all story outputs, exact docs/example/module inventories, locks/action SHAs, F1 T051 evidence, and README/roadmap/CHANGELOG state; no unchecked future capability or missing threat-model/release-guide page may be advertised as complete. The dated traceability matrix identifies local evidence and unaccepted outcomes without overstating F2 status; README/status, documentation inventory, catalogue bytes, and prior action-pin checks are cross-referenced there.
- [ ] T068 Run every N1-N14 subcase from `specs\002-governance-ci\spec.md` in isolated fixtures/worktrees and record in `specs\002-governance-ci\quickstart.md` "requirement/scenario id, revision, toolchain, controlled defect, expected result, actual result/exit status, reproduction data, and cleanup/restoration confirmation"; preserve raw logs as workflow artifacts and remove only specifically resolved temporary fixtures, never broad directories.
- [ ] T069 Run the full `specs\002-governance-ci\quickstart.md` baseline once in a fresh scoped build directory: all core/dependency/docs/fuzz commands, original F1 regressions, both new cover exports, every handwritten core module including the registry, at least 80% combined coverage, warning-free docs, current catalogues/status, and resolved advisory compatibility; persist actual counts/results without overstating T051's local pass as production-deployment acceptance.
- [X] T070 Audit `.github\workflows\ci.yml`, `release.yml`, and `updates.yml` against `specs\002-governance-ci\contracts\automation.md`: complete required commands, exact source revision/runtime/profile, no required `continue-on-error`, missing/cancelled/skipped/pending not accepted, fork-safe credentials/cache trust, scoped publication rights, immutable release retries, and update approval behavior; repair only coupled gaps and rerun focused checks. Local structural/behavioral evidence is recorded in `specs\002-governance-ci\quickstart.md`; hosted required-check registration and settings remain T071.
- [ ] T071 Run the full F2 PR checks to register stable check source identities, then activate/inspect protected default `main` settings and record them in `specs\002-governance-ci\quickstart.md`: PR-only, both exact required checks, strict freshness, zero reviews initially, all merge methods, no linear-history/queue requirement, and no direct/force/deletion/routine-admin bypass; verify private reporting and Pages environment setup too.
- [ ] T072 Demonstrate stale-base/fresh-check and safe push/force/deletion rejection on a disposable equivalently protected branch or confirmed pre-mutation refusal; open one real defective smoke PR, observe failed required check/blocked merge, close unmerged, and record URLs/settings/revisions in `specs\002-governance-ci\quickstart.md`; never risk rewriting/deleting main or merge intentional defects.
- [ ] T073 Bring the valid F2 PR up to date after T278 candidate-regeneration acceptance, verify all final required checks freshly succeed for the exact revision with advisory results separately visible, review DCO manually, and merge only through protected PR flow; update truthful F2 accepted/not-yet-released status consistently in `README.md`, `docs\project-plan.md`, and `CHANGELOG.md` as part of the accepted change.
- [ ] T074 Observe successful main required jobs and live Pages deployment, verify API/guides/exact embedded revision/coverage and stale-deploy prevention plus failure visibility, and record the run/site URLs in `specs\002-governance-ci\quickstart.md`; publication failures block acceptance rather than counting a successful build as successful publication.
- [ ] T075 Reconcile 0.1.0 metadata and release notes in `src\opendsc.app.src`, `rebar.config`, and `CHANGELOG.md` through protected PRs as needed; after accepted main validation, perform maintainer tag/release `v0.1.0`, download/reconcile its attached CycloneDX against actual shipped components and all runtime/build/docs/test transitives, inspect toolchain source-inventory references, and record immutable tag/release/asset proof in `specs\002-governance-ci\quickstart.md`.
- [ ] T076 Submit a follow-up documentation PR containing post-merge/tag evidence in `specs\002-governance-ci\quickstart.md` and consistent release/status links in `README.md`, `docs\project-plan.md`, and `CHANGELOG.md`; verify green checks/live site again, close remaining acceptance items only with measured proof, and never move the release tag to include later evidence.

**Final checkpoint**: All stories and N1-N14 pass, protected/private-reporting settings are inspected, a real red PR is closed unmerged, accepted main docs are live, and v0.1.0 has a reconciled downloadable inventory. Missing hosted permissions/evidence leave the applicable tasks blocked.

## Dependencies and Execution Order

### Phase graph

```text
Setup T001-T003
  -> Shared contracts/tool bootstrap T004-T006
       -> Inventory implementation T007 (complete); audit acceptance T010 (hard readiness gate)
       -> Strict documentation executable T011-T012
  -> Story implementation proceeds when its direct prerequisites are met:
       US1 T013-T024; US2 T025-T031; US3 T032-T052;
       US4 T053-T060; US5 T061-T066
       (T065 remains after T047 and before T048)
  -> Local integrated evidence T067-T070 (record blocked criteria precisely)
  -> Hosted protection/red PR T071-T072
  -> Accepted F2 merge T073
  -> Pages T074
  -> Release T075
  -> Follow-up evidence PR T076
```

Execute tasks in dependency order, not merely numerical order. Keep T065 after T047 and before T048; T066 reconciles measured evidence and is not a substitute for T064. T017 records the actual surviving hash only after the maintainer-controlled formatting-only merge. Its hosted wait blocks that history/acceptance task, not independent local implementation; no merge hash or hosted evidence may be fabricated. Tests precede implementation; a red mutation is restored before moving on. IDs identify work items, not permission to bypass direct prerequisites or real hosted waits.

### Explicit prerequisite details

- T005/T006 follow T004; T007 follows T005/T006; T008 follows T007. T009 precedes T010, which also needs T007. T011 needs locked assets from T006; T012 follows T011. Only tasks with a direct dependency on these outputs wait for them; T007/T010 acceptance does not gate independent implementation.
- T013-T015 form one test batch. T016 may implement and locally validate formatting after formatter bootstrapping; the separate hosted merge/history requirement remains in T017 and is a final acceptance dependency, not a prerequisite for other local edits. T018 follows T013; T019 follows T015/T018; T020 follows T014. T021 follows T018 and the T020 checker interface; it wires, but does not claim successful, coverage/inventory gates. T022 follows T021; T023 retains actual runtime/fork execution and acceptance evidence.
- T025 precedes T026-T030, which form a separate-file parallel batch; T031 joins them. No license/policy test is considered complete until its real document exists.
- T032-T034 form an independent test batch. T035 precedes T036/T046; T037 precedes T038, which passes only T034's event/catalogue group; T047 implements T034's README/status group, and T049 joins both. T039-T043 may run together after T036/T038 and T024, with different page ownership. T044 inventories those pages; T045/T046 implement execution/completeness checks against the currently available content, not a complete-page success claim. T047 follows US2 entry links; T065 then creates the threat model and refreshes T044's inventory. T048, T049, and T050 require T065; T049 reruns T045/T046 over the complete current inventory. T050/T051 follow T049 and the US1 workflow; T052 follows publication implementation.
- T053/T054 form an independent test batch. T055 follows T053 and the exact resolver inputs it updates; T010 audit readiness remains required for clean audit acceptance, not for unrelated planner implementation. T056's workflow/policy configuration is independently implementable against the T055 interface. T057/T058 follow T054 and the actual US1/US3 validation commands; T059/T060 join US4 mechanisms, with T060 retaining real proposal and supported complete-audit acceptance. The complete release workflow's normal CT automatically includes US5 after that suite lands; do not tag early.
- T065 is an early documentation-only slice after T047 and before T048, independent of the later fuzz-suite implementation. T061 precedes T062/T063; those share one suite and are sequential. T064 joins them; T066 follows T064/T065 and reconciles threat-model evidence with measured results. US3's inventory/doc final success requires T065; no missing page is silently skipped.
- US3/US4/US5 can develop independently of hosted core CI but serialize changes to `rebar.config`, `.github\workflows\ci.yml`, `docs\development\testing.md`, `README.md`, and the evidence quickstart. US4 T059 adds an ExDoc extra after US3 T048. T066 must reconcile the full current doc inventory.
- T067-T070 reconcile all local criteria and evidence; incomplete inventory, advisory findings, and unavailable hosted outcomes remain explicitly open rather than blocking independent work. T071 requires actual check registration; T072 requires active matching protection. T073 requires green fresh checks and all pre-merge evidence. T074/T075 require accepted main; T075 must wait for live Pages. T076 is necessarily post-tag. These hosted/release tasks require maintainer authorization and must not be simulated locally.
- No circular check: Pages/release/post-tag evidence is not a PR prerequisite. F2 *completion* nevertheless requires those observed outcomes; the merge alone is not completion.

### Story completion order

US1 core MVP and US2 policies can be demonstrated first. US3 documentation and US5 threat-model/fuzzing close the full quality baseline together; US4 mechanisms can develop alongside them but release only after final integration. Complete the combined US1 merge-enforcement scenarios at T071-T073, US3 hosted publication at T074, and US4 actual release at T075.

## Parallel Examples per Story

The table identifies logically independent work, not permission to run CPU-intensive commands concurrently. Serialize builds, test suites, and coverage runs on the local host; only non-CPU-intensive edits/reviews to disjoint files may proceed in parallel.

| Story | Independent batch | Join |
|---|---|---|
| US1 | T013 quality fixtures, T014 coverage fixtures, T015 identifier fixtures | T018-T020 implementations; workflow T021 |
| US2 | After T025: T026 license/metadata, T027 contribution policy, T028 conduct policy, T029 security policy, T030 history | T031 entry links/private-reporting proof |
| US3 | T032 API/schema tests, T033 example tests, T034 event/catalogue tests; later T039-T043 distinct page sets | T044 inventory and T045/T046 execution/completeness |
| US4 | T053 update tests and T054 release tests | T055 update implementation and T057 release implementation |
| US5 | No `[P]` tasks: T061-T064 intentionally share the CT suite; execute the independent documentation slice T065 early after T047, before the US3 validation join | T066 full CT/docs integration and measured threat-model evidence |

There are 18 explicitly marked `[P]` tasks. Do not run their build/test validation concurrently on the CPU-constrained host or parallelize task items merely because they have different story labels.

## Requirement and Evidence Coverage

| Requirements | Implementing tasks | Acceptance proof |
|---|---|---|
| FR-001-FR-005 | T025-T031, T043, T059, T075 | Policies/contact/private route, metadata, history and actual release |
| FR-006 | T003, T027, T071-T073 | Active settings, freshness/rejected operations, green/red PRs |
| FR-007-FR-009 | T004-T006, T013, T018, T021-T024, T050, T070 | N1/N2, pinned/advisory/fork runs, exact revision |
| FR-010 | T014, T020, T023, T066, T069 | N6, inclusive boundary and fresh complete exports |
| FR-011 | T011-T012, T032-T052 | N3/N4/N7/N8 plus real warning-fatal build |
| FR-012 | T006-T010, T060 | N9/N12, real Hex finding, complete-group clean scan |
| FR-013 | T053, T055-T056, T060 | Real deduplicated update PR and normal approval/check flow |
| FR-014 | T016-T017 | N10 plus surviving formatting-only hash |
| FR-015 | T015, T019 | N5 in actual typed production path |
| FR-016 | T061-T064, T066 | N11 in both boundaries, minimum counts/replay/isolation |
| FR-017 | T047, T067, T073, T076 | Exact eleven sections, N8, truthful roadmap/release status |
| FR-018-FR-020 | T032-T033, T035-T036, T044-T046 | N3/N4 and full public API/reader/example accounting |
| FR-021 | T034, T037-T038, T049 | N7 and unchanged captured event/privacy contracts |
| FR-022-FR-024 | T039-T043, T048, T051-T052, T059, T065, T074 | Full tree/six ADRs/extras, real revision-correct site |
| FR-025 | T065-T066 | Substantive scoped threat model and actual mitigation evidence |
| FR-026-FR-027 | T054, T057-T060, T071, T074-T076 | Immutable actual v0.1.0, downloaded complete inventory, hosted settings/site |
| FR-028 | T049, T060, T064, T068, T072, T274-T278 | Every N1-N14 subcase, restoration, closed unmerged red PR |
| FR-029 | T001, T016, T019, T024, T035-T038, T061-T069 | Original regressions/privacy, no new behavior, T051 result and limitation accurately stated |
| FR-030-FR-032 | T010, T055-T056, T060, T274-T281 | Candidate detection, native-platform evidence, independent verified regeneration, default/test inventory and all-group audit, failure controls, review and platform-migration boundary |

N1=T013/T018; N2=T013/T018 (four categories); N3=T033/T045/T049 (module and Markdown); N4=T032/T046/T049; N5=T015/T019; N6=T014/T020; N7=T034/T038/T049; N8=T034/T047/T049; N9=T009/T010/T060; N10=T016/T068; N11=T064 (both paths); N12=T009/T010/T060; N13-N14=T274-T278. T068 collects every subcase, not merely one failure per row.

SC-001: T068-T073/T274-T281; SC-002: T014/T020/T069; SC-003: T025-T031/T043/T071; SC-004: T032-T052/T065-T070; SC-005: T074; SC-006: T075; SC-007: T061-T066; SC-008: T001/T024/T066/T069; SC-009: T274-T281.

## Implementation Strategy

### MVP first

Complete setup and each slice's direct prerequisites, then demonstrate valid/invalid behavior with bounded targeted selectors. This is a useful CI MVP, not permission to merge a purportedly complete F2 without docs, fuzzing, protection, release, or hosted evidence. Keep the formatting-only history unit separate from functional changes and record the surviving hash afterward.

### Incremental delivery

Deliver independently implementable US2 policies; implement documentation and generated-input/threat-model work; implement update/release mechanisms using the inventory interfaces while retaining their fail-closed readiness behavior. Use small reviewed slices, serialize shared files, and keep each slice buildable. Content and tests ship with their code. Add final required documentation/fuzzing gates before accepting the F2 merge, not afterward.

### Acceptance and persistence

Stop only the affected task on missing permissions, unsafe hosted operations, unsupported scanner identities, or unproven tool behavior; continue independent local work. Record a precise blocker rather than a success-shaped fallback. Preserve local raw evidence in scoped artifacts and reviewed summaries in the quickstart. Run one bounded CPU-intensive validation at a time, retaining all required thresholds and meaningful negative controls. Finish with protected green merge, live exact-revision Pages, immutable v0.1.0 inventory, and a normal follow-up evidence PR.

## Consolidated Remaining Work and Evidence Matrix

Tasks T001-T076 and T273-T281 are the canonical task checklist. The appended T077-T272 convergence rows repeated earlier obligations, produced conflicting historical counts/status claims, and sometimes called implemented files absent. Those duplicate task IDs and undated assessments are retired here; this does not remove any FR-001-FR-032, SC-001-SC-009, N1-N14, story acceptance, constitution, security, coverage, or hosted acceptance criterion. The task descriptions, requirement/evidence coverage above, and authoritative spec/contracts remain normative. Use this matrix to locate the owning task, distinguish local implementation/evidence from final acceptance, and keep the latest measured evidence in `quickstart.md`; never close a criterion from file presence alone.

| Area | Canonical task references | Local closure evidence still required | Acceptance boundary / current handling |
|---|---|---|---|
| F01 - CI and call analysis | T013, T018, T021-T024, T050, T070; FR-007-FR-009 | Reconcile every pinned command, warning/category negative control, fork-safe behavior, exact check identity, cache and timeout against the automation contract; record actual run revision/results. | Workflow code/static validation is local; live registered checks and protected merge remain maintainer/hosted proof. |
| F02 - governance policies | T025-T031, T043; FR-001-FR-005 | Retain policy-content/link tests and truthful license, DCO, conduct, support, security and changelog semantics. | Local documents are separate from T031 hosted private-reporting inspection; do not claim that setting is enabled without evidence. |
| F03 - metadata and public API docs | T032, T035-T036, T046; FR-018-FR-019 | Prove schema/readers and compiled/source-derived public API completeness, exact properties, and negative controls without changing F1 behavior. | Source/docs and targeted validation are local; whole-site and full inventory success remains part of integrated acceptance. |
| F04 - strict documentation execution | T011-T012, T033, T044-T045, T048-T050; FR-011, FR-020 | Preserve locked ExDoc, fatal warning/status propagation, native module/file doctests, explicit example classification, bounded execution, nonempty counts and real negative controls. | Focused executable proof is local; do not infer whole documentation acceptance from wrapper or schema tests. |
| F05 - guides, placeholders and ADRs | T039-T043, T048-T049; FR-022, FR-024 | Verify required user/developer/operations/API/interop pages, six ADRs, honest future-feature placeholders, extras and local links. | Local strict site build/link validation is distinct from T074 live revision-correct Pages proof. |
| F06 - event catalogue | T034, T037-T038, T049; FR-021 | Preserve F1 event names, levels, fields and privacy; prove deterministic generation and non-rewriting rejection for missing, untracked and stale output. | Local catalogue checks; integrated docs/run acceptance remains in T067-T070. |
| F07 - generated-input fuzzing | T061-T064, T066; FR-016, SC-007 | Run at least 1,000 peer-file trials and 100 admission trials per IP family; retain exact F1 diagnostics/privacy/isolation, minimized mutation replays and cleanup evidence. | Keep normal required CI integration and measured evidence; never turn unsupported family or skipped execution into success. |
| F08 - threat model | T047, T065-T066; FR-025 | Keep the substantive current-scope model, refreshed inventory and evidence reconciliation; describe residual risks without claiming deferred protections. | Documentation can be implemented independently; measured fuzz evidence joins at T066. |
| F09 - inventory and audit | T004-T010, T055-T060, T067-T070; FR-008, FR-012, FR-026 | Complete source/tool/native/shipped identity and integrity accounting; preserve independent clean-resolution and real affected-Hex controls; run truthful all-group audit with normalized errors. | T007 inventory/check/SBOM is complete. T010 remains a hard audit/release-readiness gate; the user-selected glibc findings stay visible and fail closed, with no filter, suppression, or clean claim. This gate does not block unrelated local implementation. |
| F10 - formatting history | T016-T017; FR-014 | Validate behavior-preserving formatting and F1 locally; keep the formatting-only history unit isolated. | Only a maintainer can authorize/merge the separate PR and supply the surviving hash; leave that gate open until real evidence exists, without blocking independent local work. |
| F11 - fresh combined coverage | T014, T020, T023, T066, T069; FR-010, SC-002 | Require fresh EUnit/CT exports, all handwritten core modules, nonempty instrumentation, justified exclusions and exact 80% threshold/negative control. | Run one bounded final sequence, not overlapping suites; preserve the threshold and do not infer acceptance from historical percentages or a partial marker. |
| F12 - nominal identifiers | T015, T019; FR-015 | Demonstrate a production-path Dialyzer confusion failure and valid typed signatures while preserving runtime binaries and validation/admission order. | Local focused static-analysis proof; standalone declarations are insufficient. |
| F13 - dependency updates | T053, T055-T056, T060; FR-013 | Test exact locks, supported updates, deduplication, and visible network/permission/approval errors; ensure proposals do not write directly to main or auto-merge. | Local planner/workflow checks are separate from observing an actual hosted proposal and normal review. |
| F14 - release verification/publication | T054, T057-T060, T075; FR-026-FR-027, SC-006 | Test strict immutable release metadata, complete inventory/source references, draft/retry/upload behavior and failure visibility. | Actual v0.1.0 publication/download/reconciliation waits for protected accepted main and live Pages plus explicit maintainer authorization. |
| F15 - documentation publication | T050-T052, T074; FR-023, SC-005 | Validate accepted-main gating, permissions, embedded revision/coverage, stale-deploy protection and visible failures. | Local workflow checks do not prove live Pages; record real deployment/site URLs after authorized publication. |
| F16 - hosted protection and reporting | T003, T031, T071-T073; FR-006, FR-027-FR-028, SC-003 | Prepare exact expected settings and safe disposable/pre-mutation controls; retain all local check identities. | Maintainer-only settings, red-PR and protected-merge observations remain open; never perform hosted actions without authorization. |
| F17 - newer OTP compatibility | T004-T006, T023, T067-T070; FR-007-FR-008 | Record actual baseline and newer supported OTP 29 results with fixture expectations derived from the runtime, keeping the shipping guard strict. | Advisory compatibility result is separate from required pinned checks; do not claim newer-runtime proof from baseline or synthetic fixtures. |
| F18 - integrated status/scenarios | T047, T049, T067-T070, T076, T274-T278; FR-017, FR-028-FR-032, SC-001-SC-009 | Reconcile README/roadmap/release status and every N1-N14 expected/actual result, reproduction and restoration; run the complete local baseline once. | T051 passed locally with a documented production-deployment limitation. Hosted outcomes and post-tag evidence require their own authorized maintainer steps; no release tag is moved. |
| F19 - fail-closed input/error boundaries | T007, T010 and the focused regressions/evidence in `quickstart.md` | Retain narrow shape validation, duplicate/incomplete option rejection, bounded native identifiers, contextual exit 1/2 behavior and preservation of existing outputs; do not repeat already verified repairs or add broad exception catches. | Local boundary repairs are recorded; they do not imply T007 inventory completeness or T010 clean-audit acceptance. |
| F20 - resolution contexts | T004, T007-T008 and relevant tooling tests/evidence in `quickstart.md` | Retain verified native runtime/plugin separation, test-transitive closure, source/name/version identity handling and actual artifact/profile mutation checks; prove any newly supported context with real artifacts and drift controls. | Unsupported multiple-version/source cases remain explicit failures until implemented; copied/synthetic snapshots do not satisfy independent resolution or shipping proof. |

## Revised Execution Order and CPU-Aware Validation

1. Complete local tasks by their direct dependencies, not by requiring T010 to pass first. T007's evidence-based inventory gate is complete; continue policy, documentation, fuzz, coverage, update and release-verification implementation where inputs exist, while retaining the separate audit gate.
2. Maintain the explicit documentation order T047 -> T065 -> T048, and serialize edits to shared files. Treat T017 and T031, T071-T076 as maintainer/hosted gates; prepare local code and evidence without fabricating a merge, setting, proposal, deployment or release.
3. On this host, execute at most one CPU-intensive build/test/coverage command at a time. Prefer bounded focused selectors, constrain Erlang workers where supported, preserve test timetraps and exact acceptance thresholds, and allow slow high-CPU processes their documented timeout before judging them hung. Record the command and result in `quickstart.md`; reserve the full combined baseline for one deliberate, fresh final run after local work is ready.
4. Before a long validation, inspect for an existing owned run. Do not start a duplicate. Stop only a process started by this session, using its specific PID and the project-safe termination path; do not kill unrelated processes or reduce required fuzz/coverage work to make the run cheaper.
5. Update only the owning canonical checkbox when its complete acceptance criterion has evidence. T007 is closed; keep T010, hosted gates, and unsupported audit identities/findings accurately open. Represent T051 as locally passed with its production-deployment limitation. The matrix is a navigation aid, not a second completion checklist.

## Phase 9: Convergence

- [X] T273 Reconcile the future-dated 2026-11-14 T010 audit/advisory record in `specs\002-governance-ci\quickstart.md` against its actual run timestamp and raw report; correct the date, or rerun and re-record from a verified pinned snapshot if provenance is unavailable, retaining all active findings and the no-suppression policy, per T067/SC-001 (contradicts). Corrected the mirrored quickstart and closeout-plan dates to 2026-11-13 based on the session execution record; the temporary raw-report workspace was not retained.

## Phase 10: Candidate Regeneration and Integrated Audit

These tasks extend the existing F2 work without changing completed historical evidence. T274 precedes implementation; T275 precedes T055/T276 integration; T277 follows the designed interfaces; T278 joins T055, T276 and T277 before T073. T010 still requires a clean all-group audit independently.

The 2026-11-19 native-platform amendment adds T279-T281 below. T279's tests precede T280; T280 and its verified Ubuntu 26.04 evidence precede T010 acceptance and T275-T278 platform acceptance. Existing 24.04 results remain historical.

- [X] T274 [US4] Add test-first candidate-update contracts in `test\governance\opendsc_update_tests.erl` and relevant inventory/audit fixtures. Cover OTP patch, Ubuntu package and new-release discovery; approved versus unsupported platform candidates; incomplete or unverified inputs; mismatched independent resolutions; partial-output preservation; vulnerable versus unavailable audit; exact candidate revision; deduplication and no bypass/auto-merge. Observe the relevant tests fail before implementation. Closed 2026-11-21: the candidate-update and native-platform contracts pass in `opendsc_update_tests` (65 tests on the pinned OTP run), including mismatched builds, partial-output preservation, candidate audits and Ubuntu/OTP/native platform controls.
- [X] T275 [US4] Implement isolated candidate generation for verified OTP, Ubuntu and supplemental package inputs using the normal resolver and actual assembled release. Derive and independently reconcile affected `.tool-versions`, `rebar.lock`, `config\tooling.lock`, native/build/release manifests and inventory identities, hashes, dependency edges and shipped attribution. Reject incomplete, unsupported or mismatched inputs and preserve existing locks on failure; retain reproducible source/image/package provenance and candidate evidence. Closed 2026-11-21: `scripts/build_native_otp.escript`, `scripts/native-project-build.sh`, and `scripts/reconcile_project_cache.escript` implement isolated/mismatch-fail-closed generation and reconciliation; `opendsc_update_tests` passes the candidate/native/Ubuntu contract suite. Real hosted candidate publication remains separately gated by T276/T278.
- [ ] T276 [US4] Extend `scripts\check_updates.escript` and `.github\workflows\updates.yml` to detect the specified candidates, integrate T275 with default/test inventory checks and complete all-group audits, and retain revision-bound BOM and distinct audit outcomes. Allow a vulnerable proposal only with an explicitly failed check for remediation review; require re-audit of the exact candidate before merge/release, no direct-main update or auto-merge, and maintainer-approved platform migration with applicable F11 lifecycle evidence. Keep credentials and publication privileges scoped. Partial 2026-11-21: candidate audit/BOM helpers, revision-bound evidence and no-push-before-audit controls are implemented and covered by the update suite; the workflow still intentionally rejects proposal execution until isolated publication and maintainer authorization exist.
- [X] T277 [US4] Document the actual candidate workflow, provenance, independent reconciliation, audit failure/remediation, maintainer review and Ubuntu/F11 migration boundary in `docs\development\releasing.md` and `docs\development\testing.md`; update the documentation example inventory as needed. Do not describe planned behavior as implemented before it is verified. Closed 2026-11-21: both guides now distinguish implemented candidate controls, required exact-revision/BOM/audit evidence, pending-patch findings and separately blocked hosted publication/Ubuntu-F11 migration gates.
- [ ] T278 [US4] Demonstrate successful controlled supported OTP-patch and Ubuntu-package candidates with independent reconciliation and both-profile inventory/audit behavior, and Ubuntu-release detection with either approved candidate verification or explicit unsupported/error output; exercise N13/N14. Retain exact commands, revisions, report identities, cleanup and results in `specs\002-governance-ci\quickstart.md`. Use a real candidate when available and record any unavailable hosted or migration evidence as blocked, not passed. A genuine hosted reviewed/deduplicated proposal remains T060; do not publish or merge without authorization. Blocked 2026-11-21: T276/T277 local controls exist, but real hosted candidate publication and maintainer review are unavailable; synthetic or fixture candidates do not satisfy this gate.

## Phase 11: Native Platform Profiles

- [X] T279 [US4] Add test-first platform-selection, per-build provenance, native ELF/package and OSV/BOM reconciliation contracts for Ubuntu 26.04 amd64, unsupported distributions, mixed-platform inputs, missing evidence and mismatches. Verify no partial candidate output or clean audit is published on failure. Verified by `opendsc_release_inventory_tests` (21 tests) and `opendsc_update_tests` (65 tests) on 2026-11-20.
- [ ] T280 [US4] Remove the fixed Ubuntu 24.04 native build/release baseline, initially validating Ubuntu 26.04 amd64. Derive and independently reconcile complete native/build/release manifests and package/source identities from actual build artifacts; retain per-build provenance and the matching advisory ecosystem, and reject unsupported or unverified platforms. Do not require a committed 26.04 lock or a CI migration.
- [ ] T281 [US4] Exercise Ubuntu 26.04 native build, both inventory profiles, release BOM and all-group audit, recording revision, commands, independent reconciliation and actual findings/errors. Update operational documentation and discovery for the selected platform; preserve historical 24.04 evidence without treating it as 26.04 proof. Maintain F11 lifecycle and hosted acceptance gates.

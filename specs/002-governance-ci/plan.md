# Implementation Plan: F2 - Project Governance and CI

**Branch**: actual Git branch `master`; Spec Kit feature identifier `002-governance-ci` | **Date**: 2026-11-02 | **Spec**: [spec.md](spec.md)

**Input**: Clarified F2 specification, [increment refinement](../../docs/increments/F2.md), existing F1 implementation, and [constitution](../../.specify/memory/constitution.md).

**Status**: Phase 0 research and Phase 1 design complete. No application, workflow, repository setting, tag, or release was changed by planning. Source/API inspection demonstrates design feasibility, not completed feature acceptance.

**2026-11-19 amendment:** FR-030-FR-032 and SC-009 add candidate regeneration and integrated audit. The existing design below remains historical. Read-only discovery is partially implemented; candidate regeneration and its independent validation remain proposed.

**2026-11-19 native-platform amendment:** The user selected native
distribution-specific builds and audits, initially Ubuntu 26.04 amd64.
The existing Ubuntu 24.04 lock, runner and observations are historical or
transitional, not evidence for 26.04. The user subsequently removed the
requirement for a committed 26.04 lock and CI migration; the existing CI
runner remains. Each native build must retain independently verified
package/source identities, manifests and matching advisory results;
unverified and unsupported platforms fail closed. T279-T281 track this
capability. The existing design and implementation below do not yet provide
complete 26.04 inventory or acceptance.

## Summary

Establish Apache-2.0 governance, protected PR-only integration, required CI, full F1 documentation/security-testing backfill, and a real first release with an attributable dependency inventory. Preserve F1 protocol behavior and payload privacy, and accurately represent T051's verified local result and production-deployment limitation.

Keep the single Erlang application. Use GitHub Actions with exact OTP 29.1.2/rebar3 3.28.0 plus a separately advisory latest-29 job, native OTP 29 doctests, erlfmt, current xref/Dialyzer/coverage tools, a shared event registry and configuration-documentation metadata, and test-only PropEr generators. Publish one ExDoc site after successful main validation.

Research corrected three draft assumptions: Dependabot cannot manage rebar3 packages natively; an auditor must not infer the full inventory from `rebar.lock`; and root locks do not pin project-plugin closures. Use a reviewed tooling lock/inventory adapter, schema-validated CycloneDX graph and scheduled Hex package proposals instead. The user approved replacing the vulnerable external scanner dependency chain with a native OTP OSV v1 HTTPS provider, without relaxing the advisory gate. The existing ExDoc provider needs a supported executable-wrapper override to make warnings fatal.

## Technical Context

**Language/Version**: Erlang/OTP 29.1.2 and rebar3 3.28.0; latest stable OTP 29.x is advisory only. Build metadata includes Erlang terms, JSON, Markdown, and GitHub Actions YAML. No Elixir until F15.

**Primary Dependencies**: Existing OTP `diameter`, `kernel`, `stdlib`, `sasl`, and `os_mon`; no new runtime package. Build-only `erlfmt`, pinned existing `rebar3_ex_doc` 0.3.0 and `rebar3_sbom`; test-only PropEr. Auditing uses pinned OTP's `inets`, `ssl`, `public_key` and native JSON through the OSV v1 HTTPS API, without an external scanner dependency. `ct_doctest` is native to OTP 29, not a package dependency. Resolve exact releases/checksums for newly added tools in the implementation's reviewed lock change.

**Storage**: Existing startup configuration/peer file and registry ETS are unchanged. New committed toolchain/tooling locks and code-owned schema/event metadata; ephemeral dependency/BOM/coverage/site artifacts under `_build` and `doc`. No new persistence service or operational config manager.

**Testing**: EUnit and Common Test including existing IPv4/IPv6 regressions; native module/file doctests; EEP-48/schema/public-API completeness; PropEr malformed-input properties; exact coverage-boundary fixture; tool-wrapper/inventory/update tests; local N1-N14 negative evidence and one real unmerged red PR.

**Target Platform**: Linux is the only supported runtime and release target;
build releases on Linux for the server's architecture. Pinned CI uses
`ubuntu-24.04`. Windows was used for historical development and local checks;
those checks are not Linux runtime validation or a Windows support commitment.
No F11 service-manager dependency.

**Project Type**: Existing single OTP application plus developer/CI tooling and documentation.

**Performance Goals**: No product throughput/latency target. Bounded CI work: initial job timeouts of 45 minutes for quality/compatibility, 15 minutes for dependency audit, and 10 minutes for publication; generated-input CT cases have explicit finite timetraps and input-size caps.

**Constraints**: Strict PR freshness, no routine administrator bypass, zero approvals initially, any merge method; read-only untrusted validation; no new wire behavior/events/settings/alarms; coverage at least 80% across all handwritten core modules; F2 completion requires actual hosted protection/private reporting/Pages/release evidence.

**Scale/Scope**: Eleven existing handwritten production modules plus the event registry; ten bootstrap keys and seven peer JSON fields; the existing roadmap feature table; six ADRs; all prescribed documentation pages and current events. Runtime peer capacity is not expanded or newly claimed.

## Constitution Check

*Pre-research intent and post-design review pass. The table evaluates the design; implementation proof gates below remain mandatory before F2 is accepted.*

| Principles | Design compliance and verification |
|---|---|
| I-II | Preserve F1 RFC references and OTP Diameter ownership; no custom protocol/codec. Threat claims identify evidence and residual risk. |
| III | No Elixir or second production application; extra packages stay build/test-only. |
| IV-V | No routing/backend changes; application rejection behavior remains covered by existing tests. |
| VI | Existing service/registry ownership is retained; new metadata is static and build-scoped, not new session state. |
| VII | Configuration schema metadata documents existing validation only; startup policy, defaults, and no-version peer format remain unchanged until F10. |
| VIII | Event registry drives existing fields/levels/catalogue without adding event names or leaking synthetic sensitive payloads. |
| IX-X | No runtime alarms/settings introduced; F5 alarm placeholder explicitly states no active alarms. Security/privacy and acceptance contracts are documented. |
| XI | PropEr backfills both F1 input paths; EUnit/CT exports aggregate on fresh coverage; every handwritten module is accounted for and the 80% boundary is tested. |
| XII | Inline public docs, Configuration sections, module and Markdown doctests, warning-fatal ExDoc, generated catalogue, README/CHANGELOG/ADRs and substantive threat model all land with F2. |
| XIII | Refined scope and clarified spec precede work; split implementation into independently reviewable slices and finish with actual v0.1.0 tagging. |
| XIV | Exact shipping OTP/rebar pin, reviewed patch proposals, and strictly separated advisory runtime. No native records or experimental features. |
| XV-XVI | No weakening of admission or privacy; fork checks have no publishing credentials; malformed-input tests use synthetic loopback data only. |
| XVII | Keep own-peer regressions; independent interoperability remains explicitly F7, not falsely claimed by F2. |
| XVIII | Existing shutdown deadlines, concurrent waits, cause-2 DPR, and lifecycle tests remain unchanged. |
| XIX | All agreed governance documents, PR-only protection, required CI/audits, pinned inventory, private reporting, and hosted evidence are explicit deliverables. |

No amendment or exception is proposed. The older increment's Markdown-doctest deferral conflicts with the constitution/current spec and must be corrected during documentation synchronization, not propagated into tasks.

### Mandatory implementation proof gates

Embedded inventory implementation refinement: inspect the pinned validator's
.NET single-file manifests, rather than restoring dependencies
from upstream source declarations and claiming they match a released binary.
The shared adapter exposes an explicitly partial `tools --output` diagnostic
for this subgraph and uses its normal graph/CycloneDX validation. This permits
independent asset/parser proof while full repository completeness is still
blocked; it does not replace the required `check`, `audit` or release gates.
Unsupported embedded formats/replacements fail, and actual advisory findings
must remain visible even when the affected tool is the scanner/validator
itself. Changing pinned upstream binaries to locally rebuilt patched tools
requires an explicit implementation decision and attributable build evidence.
The user approved investigation of reproducible patched source builds and
subsequently authorized finishing reproducible validator acquisition.
The validator now uses native Windows/Linux source-built asset pins, not
upstream binary URLs relabeled with different bytes. The exact upstream
revision, SDK archives/digests, runtime/XML patch and native NuGet locks are
recorded in `config/validator-build.config`; `scripts/build_validator.escript`
verifies/extracts a fresh SDK and uses independent source/cache directories.
Both native targets have byte-identical independent builds, functionality
probes and clean scans of their 18 supported embedded identities. Linux
native .NET commands and the escript entrypoint were exercised with kerl OTP
29.1.2. Complete source/toolchain attribution remains open.
The scanner investigation must preserve no-fixed
advisories even when source import evidence shows the affected package is not
linked. The user subsequently approved native OTP OSV API replacement;
the external Go scanner pins/parser are retired, not marked vulnerability-free.
No package-applicability waiver was adopted. The canonical inventory and
complete-release barrier remain authoritative; unsupported sources and
transport/protocol/pagination failures still fail closed.

The Linux `release --release-dir ... [--otp-source ...] --output ...`
diagnostic now uses that same component graph/CycloneDX validation for
partial shipped OpenDSC/OTP/ERTS attribution. It reconciles `.rel`, exact
component membership and file manifests against the installed pinned OTP
runtime without assigning fictitious Hex purls. Optional `--otp-source`
input adds archive-backed source-file attribution. Release-directory inputs
now join an eight-component subgraph (including reviewed
release-root files), six external native-system packages and 21 distinct
build OTP/ERTS nodes into actual
`check`, `sbom` and `audit` inventories. The combined 102-component graph
preserves native package contexts and validates its CycloneDX schema.
Root attribution pins exact generated-file membership, hashes and executable
bits, and reconciles shipped configuration with repository inputs.
All shipped regular files are now inspected for ELF magic, with 16 ELF64
x86-64 loader/library declarations matched to the reviewed lock and retained
as scoped root properties. This includes `os_mon` ports, not only ERTS.
The parser never executes inspected binaries. Seven recursively required
host library/loader files now have verified unique loader-cache resolution,
file SHA-256 and installed binary/source package metadata. Those scoped
associations do not authenticate package/source archives; NSS and dynamic
loading coverage remain unproven. The build extension additionally verifies
libcrypto.so.3, its OpenSSL binary/source package association, exact crypto
RUNPATH pins and ordered resolution. Five system packages are shared across
runtime/build/documentation/test; OpenSSL is build/documentation/test-only.
All 613 shipped OTP application source/BEAM/include files now independently
match the verified archive through nine explicit layout relocations. Scoped
per-file origin/hash manifests survive CycloneDX output. An isolated kerl
29.1.2 build now retains configuration/log evidence, but differs from the original
ERTS executable in text/data as well as debug paths; it is not substituted or
claimed as original-build provenance.
The Linux release hook now normalizes generated configuration modes to the
reviewed Git mode and clears the launcher's inherited `LD_LIBRARY_PATH`; a
fresh pinned release and partial inventory validate the resulting root digest.
The standalone `release` command remains explicitly partial. The production
`check`, `sbom`, and `audit` paths now use an evidence-based readiness gate:
they require the built Linux release, then validate the joined graph, all four
dependency groups, native default/test
profile reconciliation, shipped release components with file manifests, and
pinned native-system evidence before accepting the inventory. Only a
gate-passing production BOM is marked `complete-release=true`; fixture and
partial diagnostic BOMs remain false. CI and tagged-release jobs build the
release before invoking these commands. A clean isolated Linux checkout on the
pinned OTP 29.1.2 toolchain has now passed production `check` for both profiles
and generated schema-validated 128-component default/test BOMs, each with
12 shipped components and `complete-release=true`. Two independent release
builds reproduce the updated `otp_release.root_manifest` digest
`9380d6b2daf33b396bbae22f89ab0d8427ec8bc0117a15749c0b97976be090f3`, which
includes the current F11 configuration. T007 is complete. Signed build
attestations remain out of scope under the F2 refinement; T010 advisory
coverage and hosted release acceptance remain separate requirements.

The `tools` diagnostic also binds its verified validator asset to the
digest-pinned build recipe and native NuGet lock. It reconciles embedded
versions/edges and runtime, records SDK/source/package input associations,
and explicitly accounts for the one nonembedded native-lock package.
`attribution_scope=locked-build-recipe` does not authenticate a build receipt
or prove full source-to-binary/build-toolchain provenance. Full inventory
acceptance and the readiness barrier remain unchanged. Its same 19 validator
components now join the shared package/documentation graph, bringing current
resolved membership to 57 before rebar3 attribution. Ten reviewed applications
from the actual rebar3 escript now bring it to 67 without changing native
default/test package contexts. The executable hash and embedded versions/
declarations match the lock; Windows also verifies its launcher. Imported
OTP imports now resolve to the 20-application installed build closure plus
ERTS in the joined Linux graph. Whole-file digests and 1,822 independent
application archive-byte matches are checked, with twelve additional reviewed
edoc/SNMP relocations. This is escript-bundle/installed-file evidence rather than
authenticated upstream source/build provenance.
Explicit Linux release inputs now extend this to 124 components, eight shipped.
Optional provider/NSS loading and 17 launcher host commands cover 28 external
packages/42 required files. Explicit retained validator-work/SDK-archive inputs
add two build-only nodes (126 joined), independently verifying 202 patched
Git-tracked source files and the pinned SDK archive on each host. Local receipt
consistency now also includes a Windows diagnostic manifest of 248 generated
validator `bin/obj` files, with exact path/SHA-256 reconciliation in the
retained source component. This does not authenticate compilation or establish
complete SDK/vendored-package closure. Launcher loading policy, release
generation provenance/portability, remaining build/source attribution and
supported advisory coverage still require closure.
Native OTP OSV TLS verification now succeeds on Windows and Linux. Live supported
NuGet-subset probes return no advisories. Production mappings now support Hex,
NuGet, Go and exact Ubuntu 24.04 source queries, with source-context-qualified
coverage. The expanded live Linux subset checks 51 identities and reports
26 matches/25 unique advisories across nine binary packages, including the
previous glibc and systemd findings. This is explicit T010 failure evidence,
not a reason to suppress findings, update existing pins or weaken completeness.

1. **Tool bootstrap:** Freeze exact added package/tool assets; resolve from two independent clean directories and prove identical dependency graphs/integrity, including plugin-transitive and bundled ExDoc components.
2. **Audit:** Demonstrate a real known-affected Hex package through the normalized SBOM scan path and a clean scan covering every dependency group; fail explicitly on unsupported identities/service errors.
3. **Documentation:** Demonstrate native module and Markdown doctest failures, missing/extra docs/schema failures, and a real documentation warning causing the strict ExDoc child/provider to fail.
4. **Type safety:** Demonstrate a production-path host/realm or peer-id confusion fails static analysis; declarations erased by generic maps do not satisfy the gate.
5. **Compatibility:** Show the baseline guard accepts only the shipping pin, while the advisory lane compiles/tests a resolved newer 29.x without silently skipping pinned compatibility tests.
6. **Hosted completion:** Inspect required strict checks/protection/private reporting; observe green F2 PR/main, live revision-correct Pages, an unmerged red PR, and v0.1.0 with reconciled CycloneDX attached. Missing permissions leave this gate blocked.

## Project Structure

### Documentation (this feature)

```text
specs/002-governance-ci/
  spec.md
  plan.md
  research.md
  data-model.md
  quickstart.md
  checklists/requirements.md
  contracts/
    automation.md
    documentation.md
  tasks.md                       # generated later by /speckit-tasks
```

### Source Code (repository root)

Planned additions/modifications, not files created by this command:

```text
.tool-versions                   # canonical exact OTP/rebar pin
.github/
  dependabot.yml                 # GitHub Actions ecosystem
  workflows/
    ci.yml                       # required/advisory checks and gated Pages job
    release.yml
    updates.yml                  # OTP and Hex package proposals
.git-blame-ignore-revs
LICENSE
CONTRIBUTING.md
CODE_OF_CONDUCT.md
SECURITY.md
CHANGELOG.md
README.md
rebar.config
rebar.config.script              # exact test/plugin/transitive lock constraints
rebar.lock                       # native default-profile application lock
config/tooling.lock              # supplemental test/tool/package/asset lock
scripts/
  check_otp.escript              # existing strict guard, shared pin
  ex_doc_strict.escript
  dependencies.escript           # check/audit/sbom shared graph
  gen_catalogues.escript
  check_readme.escript
src/
  opendsc_config.erl             # schema metadata, nominal identifiers
  opendsc_log_events.erl          # event definitions
  opendsc_log.erl                # reuse definitions, preserve runtime output
  ...                            # docs/types and isolated formatting changes
test/
  opendsc_docs_SUITE.erl
  opendsc_fuzz_SUITE.erl
  opendsc_tooling_tests.erl
  ...                            # retain existing F1 suites/helpers
docs/
  adr/0001-*.md ... 0006-*.md
  development/
  operations/
  security/threat-model.md
  interop/
  api/
  ...                            # complete project-plan documentation structure
```

**Structure Decision**: Extend existing files/helpers before introducing abstractions. Keep the tooling inventory/audit/BOM operations together because they share one package graph. Native OTP doctests need no separate package or Markdown interpreter. Keep application behavior tests under the existing `test` tree.

**Approved implementation refinement:** Validate normalized CycloneDX1.4 JSON
with build-only official CycloneDX CLI0.33.1, pinned per-platform by digest in
`config/tooling.lock`; do not implement a general JSON Schema engine or assume
a draft06-only library validates a draft07 document. This adds no OpenDSC
runtime dependency. Account for the validator's embedded/source dependency
inventory before accepting a complete inventory/audit; package-only fixture
success is not release acceptance.

## Phase 0 - Research Decisions

[research.md](research.md) records evidence and alternatives for the exact runtime guard, xref scope, nominal typing, coverage semantics, native doctests, strict ExDoc wrapper, unsupported native dependency integrations, complete tooling locking, and workflow permissions.

Resolved implementation choices:

- Canonical `.tool-versions`; exact required and release lanes; explicit advisory-only override for OTP 29.x.
- Native `xref_checks` plus own EEP-48 completeness tests, since native undocumented-call analysis is cross-application.
- Native `ct_doctest:module` and `ct_doctest:file`, not a guessed `run` API.
- Supported `rebar3 ex_doc --ex_doc` override with an argument-safe wrapper forwarding fatal warnings.
- Reconciled/schema-validated CycloneDX identities feed the native OTP OSV API, not an inferred rebar-lock-only inventory.
- Dependabot for actions plus scheduled Hex/OTP proposals; no fictional Dependabot rebar ecosystem.
- Exact plugin/transitive constraints and a supplemental tooling lock, not the empty application lock alone.

## Phase 1 - Design

### Configuration and public API

Add `opendsc_config:schema/0` metadata and share existing default/constraint definitions where this can be done without rewriting failure semantics. Associate every raw and normalized reader with parameter definitions; use parser-based inventory/completeness checks rather than brittle text substring checks.

Export nominal identifier types from the existing configuration boundary and propagate typed configuration/peer/context maps through service/registry APIs. Use separate host/realm normalization wrappers; do not turn binaries into tagged runtime terms. Document all supported helpers and APIs, while explicitly classifying behavior-only callbacks.

### Event catalogue and documentation

Move current context fields, allowlist, and conditional level policy into the event registry as shared definitions, preserving unknown-name fallback behavior and all F1 captured event shapes. Generate a deterministic log catalogue and compare bytes in check mode.

Create every configured ExDoc extra; fill current behavior and label deferred sections with their completing feature. Keep `docs/development`, not a second developer-guide tree. Inventory runnable versus illustrative examples and execute module and Markdown examples using the native APIs. Keep alarm/API placeholders truthful rather than inventing working interfaces.

The strict ExDoc wrapper must identify a locked bundled asset, forward arguments using an executable/argv API rather than a concatenated shell command, append the fatal-warning option, and propagate output/status. A missing asset, unsupported flag, or child failure is an error.

T011's wrapper now satisfies those boundaries with an LF-only executable
and Windows/native Linux provider fixture proof. Provider 0.3.0's own
shell-string launch remains upstream behavior, so its invocation requires
ordinary repository/build paths; safe literal argv forwarding is guaranteed
from the wrapper to ExDoc, not before it. T012 now proves all six native
module/file API arities, exact skip/missing/error accounting, execution
witnesses and bounded worker cleanup on Windows and native Linux OTP 29.1.2.
This isolated EUnit foundation proof does not implement the later Common Test
inventory/runner or establish whole-site extras/docs acceptance.

### Test backfill

Reuse `opendsc_capture_handler` and existing registry/TCP peer setup. Bounded generators exercise malformed JSON/entries, duplicate/unknown fields, identity boundaries, shared addresses/directions, and CER identity/address combinations. Run at least 1,000 peer-file trials and 100 admission trials in each IP family per required run. Bound nesting, peers, and binary sizes; use finite per-case timetraps and replayable minimized counterexamples.

Include a surviving valid peer in admission integration properties or their linked wire scenarios. Keep documented rejection/startup failures distinct from uncontrolled crashes. Tests assert F1 diagnostics/privacy without introducing new rejection events.

### Dependency and publication pipeline

One inventory adapter accounts for the native application lock, supplementary locked test-profile/plugin closures, and bundled documentation assets. Apply exact supplemental dependency constraints before resolution, then reconcile hashes and group assignments. Do not assume non-default profile dependencies were persisted in the native lock. Stable rebar3_sbom 0.8.0 emits CycloneDX 1.4 XML intermediates for default/test profiles; narrowly normalize those into final CycloneDX JSON, validate their package identities, and supplement tooling components before audit or release. The installed stable release does not support the previously assumed `-F json` option.

**Approved context-isolation refinement:** Reuse native rebar3 application and
plugin resolver scopes instead of generating global tooling overrides, which
can overwrite unrelated runtime dependency configuration. Pin root tool/test
selections and retain the selected immutable tools' exact default/prod
dependency declarations, checked against the supplemental lock. Reject
floating/scripted or mismatched tooling declarations explicitly rather than
rewriting a different context. Preserve version-specific edges; merge matching
component identities only when integrity and dependency identities agree.
This adds no wrapper, global plugin installation or production application.
General source/profile contexts and independent-resolution acceptance still
require implementation proof.

Runtime/test reconciliation retains separate default/test identity sets even
when compatible components merge their groups. Test artifacts must match the
approved test selection; native default-lock precedence is not overridden or
treated as proof that a differing test root was selected. Inherited runtime
packages contribute test provenance and use their test-context dependency
selection, including selected optional dependencies.

The supplemental lock uses context/name uniqueness: plugin roots and their
transitive packages share one namespace, separate from test roots and their
explicit `test_transitive` closure members. The same
name can be pinned independently in the plugin and test namespaces, but
duplicate entries or dependency references satisfied only by the other
namespace are rejected before resolution. No new lock format or global
dependency override is needed for these existing two scopes. Test-transitive
entries use the test artifact tree and must be reachable from locked test
roots; they are not promoted to extra configured root dependencies. Reject
orphans, including cycles with no root, before resolution.

Actions are SHA-pinned; validator assets are version/digest-pinned native source builds with a committed recipe, SDK archive pins and native NuGet locks. The native audit provider is source-revision/digest-attributed and its OSV v1 HTTPS endpoint is fixed in the tooling lock. Required checks run read-only; publication is gated on successful main checks and grants job-scoped write permissions. Update automation opens reviewed PRs and records approval-required CI behavior instead of bypassing protection.

### Candidate regeneration and security audit (proposed)

Extend T055 with scheduled/manual detection of stable supported OTP patches, changes in the approved Ubuntu package baseline, and new Ubuntu releases. Treat release discovery separately from maintainer approval of a platform migration; F11 lifecycle verification is required where applicable. Do not equate an arbitrary contributor machine with the selected build and release environment.

Resolve each eligible candidate in an isolated Linux environment with a pinned image and package snapshot. Verify candidate sources and derive the relevant `.tool-versions`, `rebar.lock`, `config/tooling.lock`, native/package closures, artifact hashes and release-root manifest from actual resolved sources and assembled release inputs. Rebuild independently from the same declared inputs and compare identities, integrity, dependency edges and shipped attribution. Reuse the existing default/test inventory and schema checks; never infer complete provenance from a generator's own output alone. Candidate outputs are staged together only after reconciliation; failed generation preserves existing locks.

Audit both candidate profiles using the complete reconciled inventory, retain revision-bound BOMs and distinct clean/vulnerable/error reports, and run required quality checks. A vulnerable candidate may be exposed for remediation review with failed checks; incomplete evidence or service errors are failures. Re-run the audit on the exact candidate revision before merge and release. Separate read-only discovery/build validation from narrowly scoped, reviewed proposal creation; retain deduplication, manual review and protected-main rules.

The generator and independently reproducible environment are **not
implemented**. The workflow now configures a separate read-only discovery
job for OTP, Hex and Ubuntu observations; hosted execution is not yet verified,
and Ubuntu-release candidates remain unsupported migrations. The proposal job
remains gated. Existing eligible Hex proposal code has
pre-push, revision-bound default/test BOM and audit checks, but this partial
integration has not been demonstrated on a real candidate and does not satisfy
T274-T278. T010's unresolved findings remain a separate blocker.

### Delivery sequence and traceability

| Slice | Requirements | Independent acceptance |
|---|---|---|
| Bootstrap and tool compatibility | FR-007, FR-008, FR-009, FR-012, FR-013 | Pins/locks, clean closure, real audit lookup, baseline/advisory separation |
| Governance and branch policy | FR-001 through FR-006 | All root policies and strict PR-only repository settings; manual DCO review |
| Isolated formatting adoption | FR-014 | Format-only commit/PR, behavior unchanged, final main hash recorded afterward |
| Docs, configuration metadata, identifiers, event registry | FR-011, FR-015, FR-017 through FR-025 | N3-N8, all API/config/events accounted for, substantive threat model and six ADRs |
| Generated-input and regression testing | FR-010, FR-016, FR-029 | Both boundaries/replays, all F1 regressions, fresh inclusive coverage floor |
| Hosted CI, publishing, update proposals | FR-007 through FR-013, FR-023 | Green pinned PR/main, advisory result, real update proposal, Pages revision |
| Candidate regeneration and integrated audit | FR-030 through FR-032, SC-009 | Controlled OTP/package/platform candidates, independent reconciliation, audit failure controls and reviewed proposal evidence |
| First release and evidence | FR-005, FR-026 through FR-028 | N1-N14 evidence, closed red PR, v0.1.0 inventory and active repository settings |

Formatting is its own PR or otherwise its own preserved commit. If squash merging, record the resulting main-branch formatting-only hash, not a vanished branch commit; never squash functional changes into that formatting-only unit. Legal/doc scaffolding or tooling installation needed by the formatter may precede the format-only commit.

Main/default-branch establishment and initial protection are documented maintainer bootstrap actions. Register required checks after their first actual run and before the accepted F2 merge. The initial workflow introduction does not justify routine direct pushes or administrator bypass afterward.

Post-merge/tag evidence is collected in a follow-up documentation PR without moving the release tag. Only Phase 1 design is completed by this command; [quickstart.md](quickstart.md) defines implementation acceptance and `/speckit-tasks` must generate the dependency-ordered task list next.

## Complexity Tracking

No constitutional violation requires an exception. The extra tooling lock, inventory adapter, and ExDoc wrapper are narrowly necessary because upstream integrations do not provide the required plugin coverage or warning-fatal behavior. Their alternatives and proof gates are documented in research.

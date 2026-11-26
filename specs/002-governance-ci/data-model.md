# F2 Data Model

F2 adds versioned repository/build metadata, not a database or new operational configuration. All file shapes here are design contracts for implementation.

## 1. Toolchain and dependency inventory

### ToolchainPin

Canonical file: `.tool-versions`.

| Field | Rule |
|---|---|
| `erlang` | One exact stable OTP version, initially 29.1.2 |
| `rebar` | One exact rebar3 version, initially 3.28.0 |
| Compatibility selection | Explicit build-only mode allowing stable OTP 29.x; never changes the shipping pin |

Reject missing, duplicate, malformed, or unsupported-major entries. `check_otp.escript`, CI setup, update proposals, and release verification read the same source.

### DependencyComponent

| Field | Meaning and validation |
|---|---|
| `name`, `version` | Exact package identity; no floating version in accepted inventories |
| `source` | Hex package, exact Git revision, bundled tool asset, or OTP/toolchain component |
| `integrity` | Available package checksum or source/asset digest; missing required integrity is an error |
| `purl` | Canonical package URL where supported, including `pkg:hex/<name>@<version>` for Hex |
| `groups` | Nonempty subset of runtime, build, documentation, test; groups are not exclusive |
| `shipped` | True only when the component is actually included in the release |
| `dependencies` | References to other components; all references must resolve |
| `evidence` | Source manifest/lock/profile and resolved artifact identifying the component |

Identity is `(source, name, version)`; different versions never overwrite one another. A package used for testing and shipping has both groups and `shipped=true`, not two contradictory entries.

Default-profile application packages remain in native lock information. A committed tooling lock supplements it for test-profile packages, project-plugin closures, and packaged tool assets that native application locking does not durably capture. Exact test/plugin dependency constraints are applied before resolution. A single normalized graph feeds audit, update detection, and the release inventory; those paths must not independently reconstruct different package sets.

Supplemental package kinds distinguish roots from closure members:
`plugin` and `transitive` use the plugin namespace; `test` and
`test_transitive` use the test namespace. Names are unique within each
namespace. Only root kinds are emitted into rebar configuration. Every
`test_transitive` entry must be reachable from a locked test root; an orphan
cycle is not a valid root. All closure entries retain their own exact
version, integrity, groups, dependencies and resolved-artifact evidence.

Embedded validator components use source
`{bundled, <<"validator:<platform>">>}`. The `nuget` ecosystem requires
a matching canonical `purl` and exact ecosystem-specific version.
NuGet prereleases do not
permit floating versions for ordinary Hex/toolchain components. Integrity
is the verified containing binary's SHA-256, explicitly scoped as such.
The .NET runtime pack is represented, not discarded.
Bundle file-count/manifest-digest evidence is recorded separately.
All tool-asset components are build-only and not
shipped; a tool-only sub-inventory cannot satisfy release completeness.

### LinuxReleaseComponentInventory

The tooling lock's `otp_release` record pins OTP/ERTS and shipped application
versions, the cached OTP source archive's SHA-256/root, and Linux ERTS file
membership. The partial `release` diagnostic reconciles these with an actual
native release and installed/resolved component files.

OTP components use `{bundled, <<"otp:<OTP version>">>}` source identities,
and OpenDSC uses `{bundled, <<"release:opendsc">>}`. All are runtime/shipped.
Application dependencies and an explicit ERTS edge resolve within the graph.
No unsupported component receives a fabricated Hex purl.

Integrity uses a deterministic shipped-file manifest digest, scoped
`release-files`; `artifact_file_count` records its size. OTP components
separately record `source_digest` and `source_version` for the verified
cached archive association, not a reproducible source-to-binary claim.
Two-part versions are valid only in the OTP source namespace.

CycloneDX metadata marks `inventory-scope=linux-release-components` and
`complete-release=false`. Full release generation/native-library/tooling
coverage and source/build provenance remain separate obligations; this
subgraph does not remove the readiness barrier or imply a clean audit.

The `release-root-files` bundled component uses source `release:opendsc`,
the OpenDSC release version, runtime/shipped classification and dependencies
on all seven inspected application/runtime components. Its integrity is
`sha256:` over sorted `{relative_path, file_sha256, executable_bits}` records,
with `integrity_scope=release-files`,
`attribution_scope=reviewed-generated-files` and `artifact_file_count=15`.
`otp_release.root_manifest` pins the exact paths and aggregate digest.
Top-level layout and nested file membership must match; links and special
files are rejected. Shipped `sys.config` terms and exact `vm.args`/`diameter.json`
bytes must also match repository inputs.

`otp_release.native_requirements` additionally pins 16 shipped ELF paths,
per-file library names and the common absolute interpreter path.
The inspector scans all regular release files, not just ERTS or `beam.smp`;
the two shipped `os_mon` port programs are included. ELF64 little-endian
x86-64 executable/shared-object declarations are parsed from bytes; unsupported
formats/loading mechanisms fail explicitly.
The root component retains `native_requirements_scope=elf-dynamic-declarations`,
`native_requirements_manifest` as JSON records with binary `path`, `interpreter`
and sorted `needed` names, and `native_requirements_digest` as the lowercase
SHA-256 of their sorted Erlang external-term encoding.
These properties do not fabricate external native-library graph edges or
claim distribution/source/advisory coverage.

Each shipped OTP application additionally retains `source_files_scope`,
`source_file_count` and `source_file_manifest` for its source/BEAM/include
association with the verified archive. The manifest records sorted shipped
`path`, archive `origin` and file `sha256` values. Nine explicitly reviewed
`source_relocations` account for installation layout changes; otherwise the
archive path is direct. All 613 scoped files match. This is separate from the
compiled native runtime's provenance and keeps the original release-file
integrity digest unchanged.

`otp_release.native_system` additionally pins seven recursively required host
library/loader files and their five installed Ubuntu 24.04 amd64 binary/source
package identities. Each external package has `ecosystem=deb`, a qualified
Ubuntu purl and `shipped=false`. `source_package`,
`source_version` and `system_library_manifest` retain dpkg source association
and required path/file SHA-256 records. `integrity_scope=required-system-library-files`
is the sorted file-manifest digest; `attribution_scope=installed-dpkg-source-association`
does not authenticate source or `.deb` archives. Package edges derive from
recursive ELF requirements; cycles are valid, unresolved/unused inputs are not.

The build-runtime extension pins libcrypto.so.3 and the legacy OpenSSL provider
in libssl3t64 3.0.13-0ubuntu3.16 (source openssl), plus the reviewed default
OpenSSL configuration. NSS user/host lookup configuration and its systemd/libcap
closure are separately pinned. Relevant NSS declarations must be exactly
passwd/group `files systemd`, hosts `files dns`; configuration hashes alone do
not authorize new backends.

`otp_release.launcher` adds the 17 reviewed host commands and their recursive
ELF dependencies. There are now 28 external packages and 42 required files.
Executable packages retain `system_command_manifest` (command/path/SHA-256/
interpreter/needed records) and `integrity_scope=required-system-files`; library manifests
remain distinct. PATH resolution and `/bin/sh` must canonicalize to the reviewed
executables. OpenSSL now also has runtime role because Ubuntu's `sort` links
libcrypto. Role sets derive from per-root recursion, not a combined package list.
`native_loading_manifest` and `native_nss_manifest` retain scoped configuration
evidence; they do not prove arbitrary provider/engine/NSS or launcher loader closure.

`otp_release.build_runtime` additionally pins 20 installed OTP applications and
separate ERTS/preloaded trees with prefixed whole-file manifest digests.
Their source context is `toolchain:otp:linux-amd64:29.1.2`, with
build/documentation/test roles and `shipped=false`. Rebar3 import and native
system edges resolve to these distinct identities. All 1,822 application
source/BEAM/include files match the source archive; twelve additional
edoc/SNMP relocations are scoped to this build context. Two exact absolute
crypto RUNPATH pins survive the native declaration manifest and undergo
ordered candidate resolution; unreviewed shadowing/hwcaps fail closed.
Native/preloaded ERTS build provenance remains separate and unproven.

Paired release-directory/source-archive inputs can now join these 57
inspected components with the 67-component shared resolved graph. Joining
preserves component identity, shipped/runtime classification, source/file
properties, edges and native package-context metadata. The joined graph has
124 components, eight shipped; duplicates/unresolved edges fail rather than
being merged or dropped. A reviewed generated-file digest is not authenticated
relx provenance.
A native release post-hook now normalizes `sys.config`/`vm.args` modes to 0644
and clears inherited `LD_LIBRARY_PATH`; a fresh pinned build matches its
reviewed root digest. The inventory remains incomplete for authenticated
release generation provenance, full build/source attribution and supported
advisory coverage, and cannot claim a clean audit.

### ValidatorBuild

The tooling lock records `acquisition=source_build`, upstream version/exact
revision, the committed recipe path, and per-platform filename/SHA-256.
These are not upstream release-download assets. The recipe records SDK
version and per-host archive URL/SHA-512, runtime/XML package versions,
NuGet source and native package-lock path/SHA-256. Native lock content
hashes constrain every resolved NuGet package.

The tooling lock additionally pins the recipe SHA-256 and the exact reviewed
`nonembedded_packages` list. Git attributes preserve the recipe/native-lock
bytes without platform-specific newline conversion. The `tools` inventory reconciles each embedded
package's version/edges and project direct dependencies with the native lock,
and matches the embedded runtime with the recipe. Seventeen embedded NuGet
packages carry a separate base64 `nuget_content_hash`; primary integrity
remains scoped to the containing asset. The eighteenth native-lock package,
`System.IO.FileSystem.AccessControl` 5.0.0, is explicitly nonembedded on both
targets and recorded with its lock hash in root metadata, not fabricated as
an embedded component or silently omitted.

Root `attribution_scope=locked-build-recipe` properties record source
repository/revision, recipe/native-lock digests, SDK version/archive URL/
SHA-512, runtime version and package source. These are reviewed input
associations, not proof of actual SDK use or independently authenticated
source-to-binary provenance. The tool-only graph still contains 19 components.
These same components now join the shared resolved graph used by non-fixture
`check`, `sbom` and `audit`, retaining all source/recipe/lock properties.
Current shared membership is 67 components (five Hex, 33 documentation,
19 validator, ten rebar3), with no validator/rebar3 identity in `native_profiles.default`
or `native_profiles.test`. These context sets describe native application
packages, not every package sharing a build/test role. The Linux shipped component subgraph joins through explicit paired release
inputs, producing 102 components, eight shipped. Full inventory completeness and advisory
acceptance remain blocked.

### RebarExecutableBundle

The `rebar` tooling-lock entry pins executable SHA-256, Windows launcher
SHA-256, exact version, ten embedded application declarations and the
imported OTP name set. All declaration references must resolve to either
an embedded definition or an explicitly locked OTP name; unused/duplicate
classifications and a missing/inconsistent rebar root fail.
The executable version also matches `.tool-versions`.

Components use `{bundled, <<"toolchain:rebar3">>}`, exact embedded versions,
build/documentation/test groups and `shipped=false`. Primary integrity
belongs to the whole escript archive (`integrity_scope=escript-archive`),
not a separately downloaded package. Internal edges retain this source
context. `external_otp_applications` is a sorted comma-separated declaration
list, preserved in CycloneDX properties; with explicit Linux release inputs they
resolve to the distinct installed build-OTP graph. `attribution_scope=reviewed-escript-bundle`
does not authenticate source-to-binary provenance or identify every vendored
module as an independent upstream package. The completeness gate remains.

### ValidatorBuildCandidate

Build provenance records source repository/revision/patch/project digest,
recipe/builder/native-lock digests, host SDK archive identity, runtime/SDK
versions, target and candidate binary path/digest. Inputs changing during
execution invalidate the result. Candidate provenance does not assert
installation, an OSV-supported project-root identity or complete release
coverage. Toolchain/source/shipping inventory must still reconcile them
with the actual repository graph before the completeness barrier is removed.

Paired retained validator-work/SDK-archive inputs add source and SDK nodes under
`validator-build:<platform>:<source-revision>`, with build-only/nonshipped roles and edges from
the validator root. Both native hosts verify the same 202-file patched Git-tree
manifest. `source_files_scope=git-tracked-bytes-and-declared-modes-not-generated-outputs`
distinguishes source evidence from generated bin/obj contents. The SDK has
`integrity_scope=verified-sdk-distribution-archive`, actual SHA-256 and pinned
SHA-512/URL, not an invented supported purl or extracted-package inventory.
`build_receipt_digest` and
`build_receipt_scope=local-receipt-consistency-not-attestation` retain local
receipt consistency without promoting it to authenticated provenance.
These two nodes bring explicit joined membership to 126, eight shipped.

The retained build receipt also records a sorted SHA-256 manifest of every
regular file in the validator project's top-level generated `bin/` and `obj/`
directories. The graph re-enumerates those exact roots, rejects links and
special files, validates safe relative paths and digests, and requires exact
receipt membership and byte agreement. The source component exposes
`generated_build_file_count`, `generated_build_manifest` (path/digest records),
and `generated_build_files_scope=retained-receipt-file-consistency-not-attested-build-provenance`.
These generated outputs are separate from the Git-tracked source integrity
manifest; neither manifest authenticates the compiler invocation or
source-to-binary provenance.

These source, lock, asset, and generated-file records are inventory evidence,
not signed attestations. F2 requires exact source/artifact identities and
integrity evidence where available, but signed provenance attestations and
authentication of the original compiler/template invocation are explicitly
out of scope; neither is an additional T007 acceptance gate.

### AuditResult

Fields: source revision, inventory digest, checked package identities, advisory identifiers/affected versions, service/tool status, and outcome (`clean`, `vulnerable`, or `error`). An empty runtime set is valid only after all other groups have been accounted for. Unsupported source identity, missing lock data, or service failure produces `error`, never `clean`.

The implemented Hex/NuGet/Go paths use canonical versioned purls; Ubuntu uses
the exact installed source package/version with ecosystem `Ubuntu:24.04`,
preserving the binary package identity in the report. Bundled source
components with an exact 40-character Git revision and canonical HTTPS GitHub
repository use OSV's commit query (`{"commit":"<revision>"}`); the report uses
`pkg:github/<owner>/<repository>@<revision>` as the checked source identity.
No package/version fields are added to that commit query. Unsupported hosts,
malformed revisions, and other source assets still produce an error rather
than being skipped or treated as clean. Every checked entry retains its exact
`advisory_query` and source-context-qualified `inventory_ref`.
Coverage reconciliation uses that reference, not purl alone: repeated purls
in distinct contexts retain separate role/shipping coverage. The complete input
set is validated before any request. Unknown identities and failed/missing/
duplicate/mismatched results are errors, never empty clean coverage.

Reports record exact expected purls, all four groups'
package membership, and per-package `inventory_groups`/`shipped` alongside
OSV's original advisory data. Advisory `groups`
have a different meaning and remain separate. The inventory digest is SHA-256
of the schema-validated CycloneDX JSON bytes whose canonical identities feed
the native OTP OSV API queries. The report's provider, protocol, service URL
and provider source digest replace external scanner process exit/diagnostics.
No finding is filtered based on applicability or local configuration.
Fixture reports explicitly set `fixture=true` and revision `fixture`.
Errors before those values are available use null rather than inventing a
revision or digest. Actual inventory completeness remains a separate gate.

## 2. ConfigurationParameterDefinition

Owner: `opendsc_config:schema/0`, introduced alongside the existing validators rather than as a runtime config manager.

| Field | Rule |
|---|---|
| `parameter` | Stable bootstrap key or peer JSON path |
| `source` | `bootstrap` or `peer_file` |
| `type`, `unit` | Validation type and `ms` for durations |
| `default` | Existing F1 value, `required`, or explicitly optional/absent |
| `valid_values` | Range, enum, literal-IP/identity format, and conditional presence rules |
| `change_class` | `cold` for every F1 setting |
| `invalid_effect` | Startup failure or skip/log entry under the existing F1 policy |
| `readers` | Nonempty list of production modules consuming the raw or normalized parameter |

Definitions include all ten existing bootstrap keys and all seven peer-entry fields. Conditional rules include outbound-only `port` and `local_address`, matching IP families, duplicate-id/host handling, and unknown-field rejection. Schema metadata must not change existing validation results or add a peer-file version.

Reader membership is many-to-many: validation in `opendsc_config`, acquisition in `opendsc_app`, transport/service use in `opendsc_service`, and admission/timer/context use in `opendsc_registry` are distinct responsibilities. Passing a whole configuration map without inspecting a field is not itself a field read.

Completeness tests compare exact parameter sets and documented properties, not substring presence. An explicit no-configuration row is required for modules with no readers assigned. Tests also detect source field accesses not represented in the reader map, with narrowly documented callback/derived-field distinctions.

## 3. Nominal identifiers

Host identity, realm, and peer id are distinct nominal types over existing binaries, declared/exported by the configuration module. Session id receives a separate nominal type only where already used; no session store or application-message decoding is introduced.

Validated configuration and peer-map types name these fields explicitly. Host and realm normalization functions preserve their respective nominal types. Untrusted decoded capabilities are branded at the existing boundary without changing validation/admission order or introducing new rejection behavior.

N5 must pass a known realm value where a host value is expected through a production signature and obtain a static-analysis diagnostic. Raw generic binaries remaining compatible with nominal types are an EEP-69 property, not proof of strict branding everywhere.

## 4. EventDefinition

Owner: new `opendsc_log_events` module.

Fields: unique binary event name, description, existing default/conditional level policy, common context fields, event-specific fields, and meaning of explicit null/optional fields. Conditional level behavior includes watchdog `okay` versus other watchdog states.

The existing event formatter's common context, field allowlist, and level selection derive from the registry where practical. The registry must preserve the existing fallback behavior of the logging API; catalogue completeness is enforced by tests over emission sites and captured F1 events, not by adding new runtime failures.

Lifecycle:

1. Definition changes in source.
2. Deterministic generation computes a catalogue.
3. Check compares expected and committed bytes and identifies any mismatch.
4. A reviewed regeneration restores consistency.

The F2 alarm catalogue is a clear F5 placeholder, not a fabricated live alarm registry.

## 5. DocumentationEntry and ExecutableExample

A documentation entry identifies a source page or API symbol, title/purpose, delivered versus placeholder status, completing increment if deferred, public/internal classification, and introducing release where applicable.

A runnable example identifies its document, location, language, input, expected result, setup/cleanup, and timeout. An illustrative block carries a reason instead of a passing execution result. Shell commands and Erlang transcripts are not interchangeable languages.

Public API discovery comes from handwritten application modules plus compiled documentation/export/type/callback information. Generated dictionaries, compiler-generated exports, and behavior-only callbacks have explicit classifications; exclusions cannot conceal supported helpers called by another module.

## 6. Contribution and QualityGate

Contribution fields: PR number, head revision, base revision, sign-off review, required check identities/results, and merge eligibility.

Gate fields: unique name, exact revision, runtime lane, required/advisory flag, terminal status, and evidence URL/artifact.

State transitions:

- New or updated PR -> checks pending -> green or failed.
- Main advances -> PR becomes stale -> update required -> fresh checks pending.
- Only an up-to-date PR with every required result `success` may merge.
- Advisory failure is visible but does not change required-lane success.
- Cancelled, skipped, missing, or pending required execution is not accepted evidence.

## 7. Release and AcceptanceEvidence

Release fields: SemVer tag, accepted main-reachable revision, application/release version, successful verification identity, CycloneDX asset, documentation revision, toolchain source-inventory references, and publication state.

Lifecycle: verified accepted revision -> version tag -> verification/build -> draft assets -> complete published release; any build/inventory/upload failure leaves an explicit failed/incomplete result. Retry may finish the same immutable tag, but must never move it to hide a failure.

Evidence fields: requirement/scenario id, revision, toolchain, controlled defect, expected result, actual result/exit status, reproduction data, and cleanup/restoration confirmation. Store generated raw logs in workflow artifacts; keep reviewed summaries in the feature quickstart. Release/protection evidence collected after tagging is recorded in a follow-up PR, not by rewriting the tagged source.

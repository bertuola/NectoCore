# Automation and Publication Contracts

These are planned interfaces. None of the workflows or new commands are delivered by the planning phase.

## Required and advisory CI

Events: every `pull_request` and push to `main`, without path filters that leave required checks permanently pending. Read-only validation uses `contents: read`; no PR job receives publication secrets or a write token. Fork workflow approval may be required by GitHub, but required checks remain pending until execution is approved and succeeds.

Use stable job/check names:

| Check | Required | Responsibilities |
|---|---|---|
| `F2 / quality-pinned` | Yes | Exact baseline, format, warnings-as-errors build, xref, Dialyzer, test-profile build, EUnit/CT, combined coverage, documentation examples/completeness, catalogue and README consistency, strict docs build |
| `F2 / dependencies` | Yes | Complete pinned inventory, package integrity/drift verification, advisory audit |
| `F2 / compatibility-29` | No | Same applicable quality checks on latest stable 29.x, explicit build-only compatibility mode, no waiver of failed tests |

Required jobs never use `continue-on-error`. Compatibility uses a separate advisory result so its failure cannot mask a pinned failure or cancel the required lane. Timeouts/cancellation remain failures, never successful empty test results.

CI checks use fresh coverage exports from both EUnit and CT in one test profile. Preserve current IPv4 and IPv6 integration tests; an unavailable required loopback family is an explicit runner/test failure, not a silently passing skip.

Cache keys include runner OS, exact resolved OTP/rebar versions, all application/tooling locks, and relevant build options. Restoring a cache never substitutes for inventory validation or a check run. Do not reuse stale coverdata or save privileged-job build output from an untrusted PR cache.

## Main-branch protection

- Protected/default integration branch: `main`; establishing it from the current `master` is an explicit maintainer operation.
- Require pull requests, both named required checks above, and up-to-date branches.
- Require zero approving reviews initially; record the move to one when another maintainer joins.
- Reject direct pushes, force pushes, and deletion, including routine administrator operations.
- Allow squash, merge commits, and rebase; do not require linear history or a merge queue.
- Do not require Pages deployment as a pre-merge status: publication occurs after accepted main validation and must not create a circular merge gate.

Verification records the applied settings and required-check source identity, not merely a local YAML file. For destructive-operation rejection tests, use a protected disposable branch with matching restrictions or non-destructive requests demonstrably rejected before mutation; never risk rewriting or deleting main to gather evidence.

## Local interfaces

All commands below fail nonzero with actionable diagnostics on invalid/missing inputs. Paths are relative to the repository root in these examples.

| Command | Contract |
|---|---|
| `escript scripts/check_otp.escript` | Verify exact committed runtime pin; compatibility override exists only as explicit build mode in advisory CI |
| `rebar3 fmt --check` | Verify all handwritten Erlang sources/headers/tests and build configuration; no source rewrite |
| `rebar3 compile` | Compile with normal OTP warnings and `warnings_as_errors` |
| `rebar3 xref` | Undefined/deprecated/unsafe/undocumented calls plus retained local checks |
| `rebar3 dialyzer` | Fail on reported discrepancies, including propagated nominal-type confusions |
| `rebar3 eunit --cover` | Fresh unit test coverage export |
| `rebar3 ct --cover` | Existing integration tests plus docs and generated-input suites; fresh CT coverage export |
| `rebar3 cover --min_coverage=80` | Aggregate both exports; reject missing instrumentation/exports before accepting the numeric result |
| `rebar3 ex_doc --ex_doc scripts/ex_doc_strict.escript` | Forward to the verified bundled ExDoc executable with fatal warnings and preserve its exit status |
| `escript scripts/gen_catalogues.escript` | Deterministically regenerate committed event catalogue |
| `escript scripts/gen_catalogues.escript --check` | Compare expected catalogue bytes without rewriting; fail for missing/untracked/stale output |
| `escript scripts/check_readme.escript` | Parse complete feature tables; fail on missing/duplicate IDs or differing statuses |
| `escript scripts/dependencies.escript check --profile <default\|test> --release-dir <directory> [--otp-source <archive>]` | Validate the complete application/test/tooling/release inventory against resolved packages, native profile SBOMs and the Linux release; an optional OTP source archive adds source-file attribution checks |
| `escript scripts/dependencies.escript audit --profile <default\|test> --release-dir <directory> [--otp-source <archive>] --output <file>` | Audit the same complete inventory and write a JSON result; exit 0 only for a successful scan with no findings |
| `escript scripts/dependencies.escript sbom --profile <default\|test> --release-dir <directory> [--otp-source <archive>] --output <file>` | Write the complete CycloneDX release/tool inventory and validate component/group/shipping reconciliation |
| `escript scripts/dependencies.escript tools --output <file>` | Inspect the pinned host-platform validator binary and write a schema-validated, explicitly tool-only CycloneDX sub-inventory; never substitutes for the complete check/audit/release inventory |
| `escript scripts/dependencies.escript release --release-dir <directory> [--otp-source <archive>] --output <file>` | On native Linux with the strict OTP pin, write a schema-validated partial release-component diagnostic; it does not replace complete `check`, `sbom`, or `audit` commands |
| `escript scripts/build_validator.escript --sdk-archive <file> --work <new directory> --runtime win-x64\|linux-x64` | Build a native validator candidate from the pinned SDK archive, source revision, reviewed XML-package patch and native locked NuGet closure; emit candidate SHA-256 and build provenance, never silently install or promote it |

Dependency command exit categories: 0 clean/valid, 1 vulnerability or inventory drift, 2 invalid input/service/tool error. Service errors are surfaced without dropping findings. JSON reports record every checked package and unknown/unsupported components explicitly.

The audit implementation requires `--output`. It replaces an earlier report
with an `error` report when inventory validation, native reconciliation, schema
validation, asset verification or scanning fails after valid CLI parsing.
CLI syntax errors and an unwritable output path fail on stderr; they cannot
guarantee a report. A graph drift remains exit 1 with outcome `error`, distinct
from exit 1 with outcome `vulnerable`.

The native OTP provider queries `https://api.osv.dev/v1/query` with canonical
versioned Hex/NuGet/Go purls taken from the reconciled, schema-validated inventory,
without also supplying a top-level version. Reviewed Ubuntu components instead
query `package={ecosystem:"Ubuntu:24.04",name:<source_package>}` with top-level
`version=<source_version>`; the report preserves the binary name/version/purl.
The entire input set is mapped before any request, so one unsupported identity
cannot produce a partial success-shaped scan. The tooling lock fixes provider
`otp_osv_api`, protocol `v1` and that exact HTTPS endpoint; the provider code is
attributed by source revision and SHA-256. It uses pinned OTP's native JSON,
`inets`, `ssl` and `public_key`, not an external scanner/runtime/package.
The retired `--scanner` executable override is rejected, not silently ignored.
No ignore configuration, local advisory filtering, call analysis or
applicability waiver is supported; ambient `osv-scanner.toml` files have no
effect. OSV records with a valid `withdrawn` timestamp remain in the package
report for traceability but do not count as active findings; invalid
withdrawal timestamps fail the audit.
No vulnerable dependency is restored or executed.

The transport verifies the peer and HTTPS hostname against the platform CA
store and disables redirects. The shared audit deadline is 120 seconds;
each request has at most 30 seconds, with at most 10 seconds for connection
setup, and never exceeds the remaining deadline. Native HTTP limits are
64 KiB headers and 32 MiB body per response. Non-200 HTTP status, unavailable
trust/service, malformed/trailing/duplicate-key JSON, unsupported response
shape, repeated pagination tokens, duplicate advisories or incomplete
pagination fails the audit. Every query exhausts pagination, bounded by 100
continuations, 64 KiB tokens and 10,000 advisories per package. Package-less
affected entries are accepted only as explicit Git repository/event ranges.
An empty successful OSV response is the documented no-findings result, not a
fallback for unsupported identities or failed requests.

The source-built schema-validator asset must match the active platform's
committed SHA-256, including when `--validator` supplies an explicit path.
Its tooling-lock entry uses an explicit filename and source-build recipe,
never an upstream binary URL whose published bytes differ. Asset filenames
cannot contain paths, and source-build entries reject binary-download URLs.
The builder verifies the host SDK archive SHA-512 before creating its new
workspace, extracts that SDK locally, verifies its version, checks out the
exact revision with LF-normalized sources, applies the one package-manager
patch and restores in locked mode against the corresponding committed
NuGet lock/content hashes. Native builds only: cross-host locks/binaries are
not interchangeable. SDK, source and NuGet caches are invocation-owned.
Existing work directories, changed package locks, SDK digest/version drift,
command errors and bounded-output/deadline failures are explicit errors.
Candidate provenance records source/patch, recipe/builder/native-lock
digests, host SDK archive identity, versions, target and binary digest.
Promotion requires comparing that digest with the reviewed tooling lock
and copying it to the locked filename under the selected build's `tools`
directory. A successful candidate build or validator-only scan is not a
complete repository audit.
Its intermediate inventory files retain exclusive invocation-owned names
and are removed on success and handled failure.

Audit reports contain `source_revision`, `inventory_digest`, `fixture`,
`expected_packages`, `checked_packages`, `groups`, `group_packages`, scanner
provider/protocol/source digest/service/status, and `outcome`. Early failures use null for
unavailable revision/digest and do not claim checked packages. Every successful
report explicitly accounts for all four role groups, including an empty
runtime group. Each checked package carries its original OSV advisories
(including affected versions), `inventory_groups`, `shipped`, `advisory_query`
and source-context-qualified `inventory_ref`; OSV advisory
`groups` are not mistaken for dependency roles. Scanner identities must match
the expected names, versions, ecosystems, purls, queries and inventory references
exactly and once. The same purl in different source contexts must retain separate
group/shipping coverage; purl-only reconciliation is insufficient. Missing,
extra, duplicated or malformed results, contradictory exit/finding data, and
tool/service failures cannot become `clean`.
Report `error` values are nonempty UTF-8 JSON strings, not Erlang character-list
integer arrays.

Paired `--lock`/`--resolved` and native XML fixtures exercise this contract but
set `fixture=true` and revision `fixture`. They do not prove complete repository
inventory. Actual audit execution retains the incomplete-inventory barrier;
unsupported OTP/tool/project/source components remain explicit failures until their source
inventory and advisory identities are implemented.

The `tools` diagnostic reads only the active build base's locked
validator asset filename. It verifies its SHA-256 digest before parsing;
it never downloads assets or executes code while extracting metadata. The existing pinned
host validator is executed only to schema-check the resulting CycloneDX.
Only `--output`, `--profile` and the paired retained validator-work/SDK-archive
inputs are accepted; fixture/native XML inputs and
executable overrides cannot substitute different inspected assets.
Failures leave an existing output unchanged.

.NET extraction supports version-6 single-file bundle manifests, including
bounded raw-deflate JSON manifests. It rejects ambiguous signatures, invalid
bounds, overlapping files and duplicate paths, then reconciles the selected
target with every library and dependency edge, the pinned project version,
runtime identifier and included runtime-pack version. Every listed package
must be reachable from the project. The tool root records the bundle file
count and manifest digest, rather than inventing individual NuGet identities
for framework assemblies already covered by the runtime pack.

Output uses asset-specific bundled identities, exact NuGet purls, `build`
attribution and `shipped=false`. Source/asset SHA-256 values explicitly carry
`opendsc:integrity_scope=containing-asset`; they are not claimed to be hashes
of individual package archives. Ecosystem-scoped exact versions support
NuGet prereleases without relaxing the numeric Hex/runtime version checks.
Metadata sets `opendsc:inventory-scope=tool-assets` and
`opendsc:complete-release=false`. The complete-inventory barrier remains.

The tooling lock also pins the build recipe's SHA-256. `tools` verifies that
recipe and its selected native NuGet lock before reconciling source
revision/project version, direct dependencies, embedded package versions/edges,
the patched XML package and self-contained runtime version. JSON objects
with duplicate keys or trailing input are rejected. NuGet names are compared
case-insensitively without merging duplicate canonical identities.
Git attributes disable newline conversion for the recipe and both native
lock files on Windows and Linux, preserving reviewed bytes and existing digests.

Exactly the reviewed `nonembedded_packages` set may be present in the native
lock but absent from the embedded package manifest. Currently both targets
have one such entry, `System.IO.FileSystem.AccessControl` 5.0.0. Its identity
and native-lock content hash are recorded in the root's
`opendsc:nonembedded_lock_packages` JSON property, not silently discarded or
misrepresented as an embedded component. Embedded edges are compared with
the native lock after excluding that explicit set; project direct edges
must still match exactly, with the runtime-pack edge included.

The project records `attribution_scope=locked-build-recipe`, source repository/
revision, recipe/native-lock digests, SDK version/archive URL/SHA-512,
runtime version and package source. Embedded packages separately record
`nuget_content_hash` (NuGet archive SHA-512 in base64); their primary integrity
remains the containing binary's SHA-256, not a claimed package-archive hash.
Recipe/lock/artifact drift returns exit 1; invalid or missing inputs return
exit 2. Inputs are rechecked after schema validation and before output
replacement. These checks establish consistency with reviewed build inputs,
not independent proof of builder execution, patched source contents,
SDK installation or complete build-dependency coverage. Existing build
provenance receipts are not accepted as authoritative attestations.

The shared non-fixture inventory used by `check`, `sbom` and `audit` now
includes this same host-platform validator closure, using `tool_inventories`
rather than independently reconstructing its packages. All 19 components
retain build-only/nonshipped classification, canonical supported NuGet purls
and recipe/native-lock/asset properties. The current shared graph has
67 components: five resolved Hex packages, 33 packaged documentation
components, 19 validator components and ten rebar3 bundled applications. Default/test native XML membership
remains package-context-specific; validator packages are not inserted into
the native application's runtime/test package sets.

Missing validator/recipe/native-lock inputs and their digest drift fail
before the readiness barrier through every non-fixture command. `sbom`
preserves an existing output; `audit` writes an explicit error report without
claiming checked packages. Paired synthetic inventory fixtures remain
isolated from actual tool-closure reconstruction and remain labeled fixtures.
Successful shared reconciliation still does not authorize a complete BOM or
clean audit: full shipping/native-library/toolchain/source attribution and
supported advisory coverage remain incomplete.

The Linux `release` diagnostic accepts only `--release-dir`, optional
`--otp-source`, `--output` and `--profile`. It does not assemble/start the application,
restore packages, download archives, or accept fixture/validator overrides.
The default-profile OpenDSC artifact comes only from the active build base;
OTP artifacts come from the executing kerl-installed runtime. Required
toolchain verification explicitly uses strict mode, even if the caller set
compatibility mode.

`otp_release` in the tooling lock pins the OTP source archive SHA-256/root,
OTP/ERTS versions, shipped OTP application versions and Linux ERTS binary
membership. When supplied, the archive digest and its `OTP_VERSION` are checked against
the lock and installed runtime, and its source files provide supplemental
attribution. Without it, the installed OTP version and release-file inventory
are still checked against the lock; no source-archive attribution is claimed.

The diagnostic checks project/relx identity, included ERTS/source and
non-development mode, exact `.rel` application membership, library directories,
ERTS directories/binaries and application metadata/edges. It compares all
shipped application files with relx's `ebin`, `include`, `priv` and `src`
inputs, and ERTS files with the installed runtime. Absent optional input
directories are allowed; installed build-only `bin` tools are not fabricated
as shipped applications. Unsupported included/optional-application metadata
and release start-type entries fail explicitly instead of dropping edges.
Shipped links/special files and excessive directory depth are rejected.

Component integrity is SHA-256 over the Erlang external-term encoding of
sorted `{relative-path binary, file SHA-256 binary, executable-mode bits}`
records; paths use `/` in this portable manifest. Output records
`integrity_scope=release-files`, file counts and the OTP source version/digest
from the tooling lock separately. Two-part numeric versions are allowed only for OTP-attributed
components (for example SASL 4.4); ordinary Hex versions remain unchanged.
Every emitted component has `runtime` membership and `shipped=true`, with
resolved application and ERTS edges and no invented Hex purl.

The official pinned validator checks the output, then attribution inputs are
rechecked before writing. Failures preserve an existing requested output.
Metadata sets `inventory-scope=linux-release-components` and
`complete-release=false`: complete root-generation provenance, external native libraries,
build/documentation/test tooling and complete source/build provenance are
not covered. `check`, `sbom` and `audit` retain their existing readiness
barrier; successful diagnostic output is not acceptance of T007 or T010.

Actual `check`, `sbom` and `audit` require `--release-dir` to join this
inspected Linux release graph with the shared package/documentation/validator
inventory. `--otp-source` is optional and may add archive-backed OTP
source-file attribution; if supplied, it requires `--release-dir`.
Synthetic `--lock`/`--resolved` inputs and the `tools` command cannot use
release attribution. The shared release inspector enforces native Linux and strict OTP,
uses the same resolved default-profile application and pinned OTP runtime,
and retains every original component property, edge and file digest.
Duplicate identities or unresolved edges fail; joining does not change
the selected profile or native default/test package-context sets.

Current joined membership is 102 components, of which eight are shipped
runtime components. `sbom` reconciles native XML and validates this combined
CycloneDX graph, but still exits 2 without publishing because release generation
provenance/portability, dynamic native loading and full build/source attribution remain
incomplete. `audit` likewise writes an explicit non-fixture error report.
The optional release inputs neither waive advisory coverage nor remove
the completeness barrier. Commands without these options preserve their
existing package/tool-only scope and readiness refusal.

The eighth shipped component, `release-root-files`, pins exactly 15 launcher,
configuration and release metadata files under `bin`, `config` and `releases`.
The supported top-level layout is exact. Missing/extra files, changed bytes
or executable bits fail against `otp_release.root_manifest` before output;
links/special files are rejected by the shared file walker. Repository
`sys.config` terms and exact `vm.args`/`diameter.json` bytes are independently
reconciled with the shipped copies. The diagnostic re-inspects after schema
validation and marks `complete-release=false`.

`attribution_scope=reviewed-generated-files` deliberately does not authenticate
relx source-to-output provenance. The current reviewed digest includes
executable configuration modes inherited from the Windows-mounted checkout;
same-input independent native assembly reproduces all 673 release files.
An owned-copy Git-mode control changes exactly two configuration output modes
and fails the unchanged root pin with exit 1. Native-checkout mode portability
is therefore not proven. A changed build must
fail for explicit review/re-pinning, not silently accept a new digest.

### Shipped ELF requirements

Both the partial Linux `release` diagnostic and joined release-input
`check`/`sbom`/`audit` inspect every regular shipped file for ELF magic.
`otp_release.native_requirements` pins the exact 16 ELF paths, each file's
`DT_NEEDED` names and their shared `PT_INTERP` loader path. Fourteen are
ERTS executables; two are `os_mon` port programs. Unsupported ELF layouts
or malformed binary metadata fail with exit 2; a valid declaration manifest
that differs from the reviewed lock fails with exit 1.

Inspection reads bytes only. It never starts the inspected programs, invokes
`ldd`, downloads packages or calls an advisory service. A separate native-system
stage resolves the declared libraries using the inspected host's loader cache.
The bounded parser supports ELF64 little-endian x86-64 `ET_EXEC`/`ET_DYN`,
validates program-header/file ranges and uniquely file-backed dynamic strings,
and requires one terminated dynamic segment. Duplicate/missing string-table
tags, invalid library names, malformed strings and unimplemented
RPATH/filter/audit/config loading declarations fail explicitly. RUNPATH also
fails by default; build OTP inspection permits only the exact reviewed absolute
values described below.
Other architectures and static objects require implementation/review, not a
success-shaped empty result.

The root component carries `native_requirements_scope=elf-dynamic-declarations`,
`native_requirements_manifest` (JSON path/interpreter/sorted-needed records)
and `native_requirements_digest` (SHA-256 over their sorted Erlang term).
These are declarations, not external library graph identities. Counts remain
124 joined/eight shipped after the build/native-system stages below, or 126 with
explicit retained-validator build inputs. The diagnostic
re-inspects these inputs before output. Build-runtime and dynamic `dlopen`
dependencies are not proven by ELF declarations. The readiness/audit gate
remains closed.

### Recursive native-system declarations

`otp_release.native_system` currently supports the reviewed Ubuntu 24.04 amd64
inspection host. It is not a claim that an unspecified Linux server has the same
distribution/package baseline. Seven required library/loader files belong to five
external runtime packages: libc6, libgcc-s1, libstdc++6, libtinfo6 and zlib1g.
They are added as `shipped=false`, not counted as copied release contents.
The release-root aggregate depends on these packages; package edges reflect
recursive `DT_NEEDED` declarations with self-edges removed and cycles retained.
The build-runtime extension adds libcrypto.so.3 and the reviewed legacy provider
from libssl3t64 3.0.13-0ubuntu3.16 (source openssl). NSS configuration/module
and launcher-command extensions now bring the total to 42 required files in
28 packages. OpenSSL also has runtime role because reviewed Ubuntu `sort` links
libcrypto; role propagation follows actual per-root requirements.

Inspection requires exactly one compatible `ldconfig -p` mapping per name and
checks `readlink -e` targets, loader interpreter target, `dpkg-query -S` ownership,
binary/source versions, installed status, architecture and actual file SHA-256.
It parses each library's ELF declarations without executing it. Missing,
ambiguous, unused, unresolved, changed or unsupported inputs fail explicitly;
nonempty LD_LIBRARY_PATH/LD_PRELOAD/LD_AUDIT/LD_HWCAP_MASK/GLIBC_TUNABLES or
preload-file overrides are rejected.
No native package is downloaded or installed by the inspector.

Qualified `pkg:deb/ubuntu` purls encode epochs and include arch/distro qualifiers.
`integrity_scope=required-system-library-files` (or `required-system-files` for
packages containing reviewed commands) hashes the sorted path/file-digest
records, not an unverified `.deb` archive. `attribution_scope=installed-dpkg-source-association`,
`source_package`, `source_version` and `system_library_manifest` survive CycloneDX
projection. Local dpkg metadata is not authenticated upstream source provenance.
The provider manifest verifies the default OpenSSL configuration hash/canonical
path and exact legacy-provider directory membership; configuration/module/engine
environment overrides fail. NSS checks both its configuration hash and exactly
the reviewed passwd/group `files systemd`, hosts `files dns` declarations, then
roots libnss_systemd and its recursive dependencies. These scoped manifests do
not cover arbitrary NSS databases, FIPS/engines or application-selected dlopen.

`otp_release.launcher` requires exactly 17 reviewed host commands. `/bin/sh` and
PATH-selected utilities must resolve to their pinned canonical executable files;
all command aliases are checked before inspecting them. The digest-verified
reviewed readlink resolver performs those checks, rather than a shadowed PATH
resolver. File/owner/interpreter/needed declarations and package metadata must
match; changed, missing, duplicate or shadowed commands fail. Command packages
retain `system_command_manifest` separately from library records and are runtime,
nonshipped dependencies. This verifies inspected-host tools, not deployment PATH
enforcement or arbitrary launcher behavior. In particular, the pinned launcher
prepends an absent ERTS lib directory and may leave an empty LD_LIBRARY_PATH
segment; its runtime search policy remains an explicit completeness gap.
Neither this closure nor a valid schema removes the completeness barrier.

### Retained validator source/SDK inputs

Paired `--validator-work <directory>`/`--sdk-archive <archive>` inputs are accepted
by actual `tools`, `check`, `sbom` and `audit`, never fixture graphs or `release`.
Without them, normal diagnostic behavior is unchanged; their omission is not
proof that validator build inputs are complete. With them, the current recipe/
native lock, builder, published asset and retained receipt must agree exactly.
Older builder receipts fail rather than being silently reinterpreted.

The archive is streamed in 1 MiB chunks with a 1 GiB bound, checked against its
pinned SHA-512 and recorded with actual SHA-256. Git replacements are disabled;
the exact pinned commit's tracked blobs must match, except the sole reviewed XML
package patch. Untracked inputs outside generated bin/obj directories, symlink/
submodule entries, path escapes, other modifications and receipt/source drift
fail explicitly. Two build-only, nonshipped graph nodes represent the 202-file
patched source tree and SDK distribution archive; the validator root depends on
both. Source manifests retain bytes and Git-declared modes, not observed Windows
mode portability. `build_receipt_scope=local-receipt-consistency-not-attestation`
is explicit. The SDK's extracted/embedded package closure and original binary
compilation are not established by this archive/receipt association.
Both platform diagnostics have 21 components and pass schema plus reinspection.

### Installed build OTP closure

`otp_release.build_runtime` pins the exact closure of rebar3's 17 imported OTP
roots, their declared application dependencies and the release assembly inputs:
20 applications plus a distinct ERTS node. Identities use
`toolchain:otp:linux-amd64:29.1.2`, not the shipped OTP source context or a
fabricated package purl. Every node has build/documentation/test roles and
`shipped=false`. Exact application metadata, directory membership, prefixed
whole-file manifests and ERTS/preloaded-file integrity are required. Missing,
extra, changed, duplicate or unreviewed closure/pin inputs fail explicitly.
Joined rebar3 components acquire real edges to their imported build OTP nodes;
native OTP nodes acquire edges to the verified system packages they require.

The 20 applications independently match 1,822 source/BEAM/include files to the
same pinned archive. Twelve build-specific edoc/SNMP relocations supplement
the nine shipped mappings, with the same malformed/duplicate/unused checks.
The separate build ERTS node's installed-file digest is not a native compilation
receipt or an archive-source association for its preloaded/native output.

Only the two explicitly pinned crypto NIF RUNPATH values are permitted.
Each is bounded, absolute, ASCII and free of empty/dot/dotdot/variable segments.
Resolution checks directories in declared order; an earlier candidate must
canonicalize to the pinned library, not be ignored in favor of ldconfig.
Nonempty glibc-hwcaps search directories are unsupported and fail explicitly.
Absent RUNPATH candidates fall back to the separately verified unique cache
mapping. RUNPATH verification is not proof of optional OpenSSL provider, NSS
or arbitrary dlopen coverage; the completeness barrier remains closed.

### Shipped OTP archive-byte association

After comparing shipped files to installed components, the inspector independently
compares every OTP application `src`, `ebin` and `include` file to the digest-pinned
archive. `otp_release.source_relocations` explicitly maps the nine reviewed path
relocations; other files must match their direct archive paths. Mappings cannot
escape the archive/app prefix, repeat a shipped path, name an unconfigured app,
or remain unused. Missing/changed archive files fail with exit 1; malformed or
duplicate inputs fail with exit 2. Matching altered installed/shipped copies do
not bypass the independent archive check.

`source_files_scope=source-beam-include-archive-files`, `source_file_count` and
`source_file_manifest` (JSON path/origin/SHA-256 records) survive CycloneDX
projection. The actual five OTP application components account for 613 files.
This association does not cover native ERTS output, authenticate the original
compiler invocation, or assert that a fresh build is byte-identical.

Native OTP OSV HTTPS POST requests now verify on both Windows and Linux using
the provider's existing CA-store/hostname checks. Controlled untrusted-certificate
tests must still fail; their expected `unknown_ca` notices do not indicate that
the public endpoint remains broken. Supported-subset live probes do not remove
the complete-inventory or unsupported-identity gates.

### Rebar3 executable inventory

Non-fixture `check`, `sbom` and `audit` verify the rebar3 executable selected
from PATH before package reconstruction or native XML generation.
`config/tooling.lock:rebar` pins its full escript SHA-256, version and exact
embedded application versions/declarations. The version must match the
single rebar entry in `.tool-versions`. Windows additionally verifies the
reviewed `.cmd` launcher digest and its sibling escript; unknown `.bat`
wrappers are rejected rather than guessed. Missing input/invalid lock/tool
errors return 2; executable/launcher/metadata drift returns 1. Existing BOM
output is preserved and actual audit errors never claim checked packages.

Ten components use source `toolchain:rebar3`, all build/documentation/test,
nonshipped, with `integrity_scope=escript-archive` and
`attribution_scope=reviewed-escript-bundle`. Their internal application edges
resolve within that source context, separate from Hex/ExDoc identities.
The `external_otp_applications` property retains the exact imported OTP
application names; these are explicit unresolved attribution obligations,
not fabricated graph edges or clean advisory coverage. Native default/test
package-context membership is unchanged. No Hex purl is assigned merely
because an embedded application shares a Hex package name.

The Windows and Linux installed escripts have the same reviewed SHA-256.
This is bundle/file and declaration evidence, not authenticated upstream
source/build provenance. Vendored modules without separate `.app` metadata,
complete build-runtime OTP attribution and supported advisory identities
still require closure. No new runtime or package is installed.

The inventory adapter audits its reconciled CycloneDX graph through the native OTP OSV API provider; it does not claim native `rebar.lock` support. Prove a real affected Hex lookup through that exact path. Generate intermediate native CycloneDX 1.4 XML inventories using pinned stable 0.8.0's `rebar3 sbom -o <file>` and the corresponding test-profile invocation. Normalize that limited XML vocabulary into JSON, rejecting unsupported fields/identities rather than dropping them, then reconcile tooling/bundled components before scanning or publication. Reject XML DTDs/entities and external resource resolution. Final output is CycloneDX JSON, not XML; this corrects the unsupported `-F json` assumption without changing the audit/release contract.

The native generator can name an edge by an OTP application alias while its
component uses the Hex package name. Resolve such an edge only through the
verified profile's application/package association and an actual native
component with the matching package URL. Reject unknown or ambiguous
references, then compare the resolved package identities, hashes and all
edges with the independent profile inventory; alias normalization does not
permit missing components or mismatched dependencies.

Catalogue and README checks must be runnable without starting the production application or binding port 3868.

### Strict ExDoc wrapper (T011)

`scripts/ex_doc_strict.escript` resolves the repository lock relative to the
script, not the caller's working directory. It uses only the active
`REBAR_BASE_DIR` (default `<repository>/_build`) and
`default/plugins/rebar3_ex_doc/priv/<selected_asset>` from that lock. It
requires one selected reviewed asset and verifies its SHA-256 before
execution; missing, malformed, ambiguous or changed assets fail explicitly.
No fallback asset, download, global installation or unverified executable
override is accepted.

The wrapper accepts the provider's project/version/BEAM positional arguments,
`--quiet`, valued `--source-ref`, `--config`, `--output`, `--package`, `--paths`,
`--canonical`, `--language`, `--logo`, and formatter `-f`/`--formatter`.
Repeated paths and formatters are supported as in provider 0.3.0; duplicate
singleton flags, missing values, unsupported flags and caller-supplied
warning-policy flags fail before execution. It appends exactly one
`--warnings-as-errors`, launches `escript` with a separate executable/argument
vector, forwards child output and preserves the child's exit status.
Launch/input errors, the five-minute execution deadline or output beyond
16 MiB produce an actionable error and exit 2. No warning-text matching
substitutes for ExDoc's native fatal-warning option.

The script is executable and LF-only, including its shebang, for native
Linux provider execution; Windows provider 0.3.0 invokes it through escript.
That upstream provider still constructs its own shell command before the
wrapper receives argv. Use repository/build/provider paths without spaces
or shell metacharacters for provider invocations; the wrapper cannot restore
arguments already split by upstream. Direct `escript` invocation and the
wrapper-to-child boundary support literal spaces/quotes/metacharacters,
verified separately. This is not a claim of arbitrary upstream-shell safety.

The T011 provider fixture uses a documented application and a clean guide,
then an unresolved `strict_doc_fixture:absent/0` reference, then restoration.
Both Windows and native Linux must show success/failure/success. Full F1
documentation, native module/file doctests and all required extras remain
separate acceptance obligations.

All local tooling locates build inputs using the active `REBAR_BASE_DIR` when set, defaults to `_build`, and honors the selected profile. It must not read unrelated stale artifacts from a hard-coded default directory during an isolated validation run.

Inventory integration (T007, still in progress):

- `check` defaults to the `test` profile so test dependencies cannot silently
  disappear. Explicit `--profile default|test` selects the resolution context;
  unsupported profiles are errors. `REBAR_CACHE_DIR` selects the Hex archive
  cache, otherwise the native user cache is used. Missing artifacts do not
  trigger an implicit restore.
- Both supported profile selections audit the complete tooling scope.
  Test-only packages are read from `<base>/test/lib`, where the configuration
  script resolves them, even for `--profile default`; project plugins and
  bundled documentation assets remain under `<base>/default/plugins`.
  Directory accounting checks both `<base>/default/lib` and
  `<base>/test/lib`, including handwritten application presence and rejection
  of extra packages, rather than treating the selected profile as permission
  to omit test dependencies. Missing active-base artifacts are errors, never
  a reason to fall back to another profile or the working checkout's cache.
  Selection still sets the reported graph profile and native workspace parent.
  Native Hex lock format `1.2.0` is supported for distinct package names.
  Entries require exact versions, nonnegative levels and complete, unique
  `pkg_hash`/`pkg_hash_ext` sets. Hex archive bytes must match the outer hash;
  the archive's `CHECKSUM` must match the inner hash. Both runtime library
  contexts are checked against the archive and compiled application identity.
  Required runtime dependencies must be in the native lock, never satisfied
  by an unrelated plugin; absent optional dependencies are excluded.
  Native package and requirement names are ASCII identifiers bounded to
  255 bytes before any atom conversion. Oversized required and optional
  requirement names are invalid inputs in either runtime artifact profile;
  they report contextual exit2 rather than escaping as VM exceptions.
  Unsupported formats/sources and malformed hashes fail with exit2; resolved
  artifact, checksum, dependency or native XML drift fails with exit1.
  Application runtime and build-plugin dependencies resolve in separate
  contexts; a plugin cannot satisfy an absent runtime dependency. Different
  approved versions of the same Hex name coexist without sharing edges.
  Identical source/name/version components merge their groups and provenance
  only if their integrity and resolved dependency identities agree; conflicting
  metadata is rejected. Runtime/test shared names are reconciled against the
  selected test artifact and supplemental test lock, not rejected by name.
  Inherited runtime packages are checked in both library trees and acquire
  the test group/evidence; selected optional dependencies come from each
  context's metadata and package set. Explicit test selections replace that
  name only in the test graph, never in the default/runtime graph. Native XML
  reconciliation uses the exact per-profile identity sets, not merged group
  labels. Test dependencies cannot resolve through unrelated plugin packages.
  A native resolver selection differing from the approved test lock remains
  drift: a test declaration alone does not prove that native rebar selected a
  different version from its default application lock.
  Supplemental tooling names are unique within each resolution context, not
  globally: `plugin` and `transitive` entries share the plugin namespace,
  while `test` and `test_transitive` entries occupy the test namespace. Plugin and test entries may
  approve separate versions of the same name. Both configuration-time and
  inventory validation reject duplicate names within a namespace and edges
  that reference only the other tooling namespace; exact declarations are
  resolved against that namespace. Compatible identities still merge only
  after artifact/integrity/edge validation. Only `test` entries become configured
  test roots; `test_transitive` entries must be reachable through the locked
  test-root dependency closure, including through other test transitives.
  Orphans and cycles without a root fail before resolution in both the
  configuration script and inventory validator. Test-transitive artifacts
  and directory accounting use `<base>/test/lib`, and their exact declarations
  and native XML edges receive the same checks as test roots.
  The current graph includes reviewed release attribution and exact source
  contexts for the pinned Linux candidate. Completeness and independent
  production resolution remain acceptance gates; fixture success does not
  remove the readiness barrier or constitute independent clean-resolution
  evidence.
- The configuration script pins plugin/test roots without generating global
  tooling dependency overrides or replacing caller-supplied runtime overrides.
  The selected immutable tooling packages already declare their exact
  dependency versions in default/prod configuration. The inventory validates
  these declarations against the locked context and rejects floating,
  mismatched or scripted tooling declarations rather than rewriting the
  application's dependency graph. This supports the current declarative Hex
  tool closure, not arbitrary future plugin dependency configurations.
  Native rebar3 plugin/application separation is reused; no global-plugin
  installation, shell wrapper or second production application is introduced.
- Option preflight rejects duplicate flags (including `--profile`), missing
  values and incomplete fixture/native pairs with exit2 before resolution or
  tool execution. `sbom` requires `--output` at this same boundary. Malformed
  artifact/component list tails receive explicit contextual errors; no broad
  exception handler substitutes for input validation.
- Actual tooling-lock package, documentation and scanner/validator asset
  metadata is validated before traversal. Package metadata and application
  properties require proper, unambiguous key/value lists; application versions,
  dependency lists, bundled application terms and UTF-8 are checked before
  use. Malformed inputs report contextual exit2, while valid resolved identity
  or version drift retains exit1.
- Native generation and schema validation share narrow executable-launch
  error handling. Expected OS launch failures report the executable and reason
  with exit2; unexpected programming exceptions are not swallowed. A missing
  platform-specific validator asset is an explicit input error. Existing
  requested output is preserved on metadata, launch and validation failures,
  and only the invocation-owned temporary candidate is removed.
- Paired `--lock <term-file> --resolved <term-file>` inputs exercise isolated
  normalized-graph contracts only, not actual package or release evidence.
  Graphs contain `profile`, `components`, and optional
  `artifacts` (`path`/`sha256`) to verify real fixture-file tampering. These
  flags must not be used by required/release jobs to bypass actual resolution.
  The internal `native_profiles` identity index is reserved for actual
  resolution; fixture inventories supplying it are rejected with exit2 rather
  than allowed to override profile reconciliation.
- Paired `--native-runtime <xml> --native-test <xml>` select isolated native
  fixture inputs. Normal resolution invokes pinned stable `rebar3 sbom`
  separately for default/test in an invocation-owned PID/random workspace,
  exclusively reserved beneath `<base>/<profile>/inventory`, then reconciles
  identities/hashes/edges before cleanup. The workspace path is reported for
  diagnostics. Generation never overwrites the parent directory's existing
  `runtime.xml` or `test.xml`; only the invocation's two intermediate files
  and workspace are removed, including on tool/reconciliation failure.
  Directory reservation has at most three collision attempts, and cleanup
  errors fail explicitly rather than deleting unrelated files recursively.
  XML hash containers require exactly one hash child; license entries require
  exactly one id/name child. Container/tool/license attributes outside the
  supported vocabulary are rejected explicitly, not allowed to escape as
  structural-match exceptions. Valid license data is preserved for official
  schema validation; XML/schema rejection remains exit1.
- `sbom --output <file> [--validator <executable>]` verifies the validator
  digest against `config/tooling.lock` and validates a scoped temporary
  candidate using official CLI0.33.1's
  `validate --input-file <file> --input-format json --input-version v1_4 --fail-on-errors`.
  The default executable is under `<REBAR_BASE_DIR>/tools`, with its locked
  platform-specific filename. No validator is automatically downloaded.
  Invalid graph/XML/schema input leaves the requested output unchanged.
  Temporary validation candidates use PID/random names and exclusive creation,
  with bounded collision retries, inside the active base's
  `inventory-validation` directory. Each invocation removes only its own
  candidate on success/failure; simultaneous invocations must preserve
  one another's input and any pre-existing files. Tooling fixture files use
  the same isolation guarantees in `tooling-fixtures`.
- Current actual-resolution commands still fail closed after reconciliation:
  the latest quickstart records a 126-component/eight-shipped joined Linux
  graph that passes CycloneDX schema validation, followed by exit 2 at the
  explicit completeness barrier. The reviewed optional OpenSSL/NSS loading,
  launcher commands, OTP source-file manifests, build OTP closure, rebar3
  imports, validator inputs, and release subgraph are already represented;
  older notes claiming these are wholly absent are superseded. The production
  graph has not yet been proven complete against every T007/data-model field
  and every FR-012/FR-026 dependency group, so the guard remains mandatory.
  Supported native lock formats are reconciled; unsupported formats still
  fail explicitly rather than becoming an empty runtime graph. F2 requires
  source, lock, resolved-artifact, integrity, group, edge, and shipped
  evidence, but signed attestations and authentication of the original
  compiler/template invocation are out of scope. Replace the readiness failure
  only after complete production reconciliation and independent validation.
- Focused SBOM fixture tests use `OPENDSC_CYCLONEDX` to locate a pre-provisioned
  validator when the normal root build location is unsuitable; it is passed
  through `--validator` and must still match the approved digest. This is a
  test-only location override, not a way to trust a different executable.

## Pages publication

Use a deployment job in the CI workflow, dependent on successful required main checks. Only `push` to `refs/heads/main` may upload/deploy the accepted site. The deployment job receives `pages: write` and `id-token: write` in the protected `github-pages` environment; check jobs retain read-only permissions.

The site artifact includes ExDoc API reference, all guide extras, source revision metadata, and the coverage indicator generated from that pinned run. Documentation output remains ignored under `doc`.

Serialize deployment so an older delayed run cannot replace a newer accepted site; cancel or reject stale revisions before deployment. Failed build, missing artifact, deploy error, or revision mismatch is visible and does not create a successful publication claim.

## Release tags

Trigger on version tags; validate the full `vMAJOR.MINOR.PATCH` syntax rather than assuming a `v*` glob establishes SemVer.

1. Resolve tag commit, verify it is reachable from protected main, and compare tag/application/release versions.
2. Verify exact baseline with compatibility mode disabled; run the pinned required validation for that exact revision.
3. Generate complete CycloneDX inventory and validate its graph, group attribution, shipped membership, revision, and version.
4. Create/update the corresponding draft release and attach inventory plus references to OTP/toolchain source inventories.
5. Publish only after required assets succeed. Upload/retry is idempotent for that tag/revision; mismatched existing assets fail rather than being silently reused.

Grant `contents: write` only to the release publication job. Validation/build steps do not need release write permission. First production exercise: `v0.1.0`, after the accepted F2 main merge. No tag or release is created during planning.

## Scheduled updates

- Dependabot monitors GitHub Actions only at F2; no unsupported `rebar3` or misleading `mix` ecosystem entry is used.
- A scheduled/manual workflow checks locked Hex/tool packages and stable OTP 29.x patch versions using public package/runtime release metadata.
- Updates modify canonical pins/locks, run inventory resolution, and open a branch/PR; never push updates directly to main or auto-merge.
- Reuse a stable package/version update identity and inspect existing open proposals to avoid duplicates.
- Use a repository token with only the required content/PR permissions. If GitHub requires approval for the resulting PR's checks, document that step and keep merge blocked until checks run.
- A metadata/network/permission failure is a failed update run, not "no updates available." Registry credentials and raw sensitive configuration never enter logs.

### Candidate regeneration and audit extension (planned, not implemented)

- Detect newer supported OTP patches, changes to Ubuntu packages in the selected build/release baseline, and new Ubuntu releases. New Ubuntu releases require a reviewed platform-migration decision; detection does not change the supported platform.
- Construct candidates in isolated environments from verified sources and pinned image/package inputs. Derive and independently reconcile all affected pins, locks, native/build/release manifests and complete inventories, including exact dependency edges and shipped attribution; failure must not publish partial changes.
- Run default and test inventory checks and all-group audits for the candidate. Retain the candidate revision, inventory digest, provenance and distinct clean/vulnerable/error results. A vulnerable proposal may be made available for remediation review, but its check remains failed and it cannot merge or release.
- Re-audit the exact candidate revision before merge and release. Missing inputs, unsupported identities, incomplete results, drift and service failures are errors; findings are not filtered or suppressed. Proposal creation remains deduplicated and subject to manual review and protected-main checks.
- Candidate execution must not imply F11 lifecycle compatibility or supported-platform adoption. Record applicable F11 validation and maintainer approval separately.

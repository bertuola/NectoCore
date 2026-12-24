# F2 Research

Date: 2026-11-02. Sources below distinguish verified behavior from implementation acceptance work. This document records decisions, not completed F2 tests.

## 1. Existing implementation and toolchain

**Decision:** Retain the single `opendsc` application, OTP 29.1.2, and the locally available rebar3 3.28.0. Add no production dependency for governance.

**Evidence:** The installed runtime reports OTP_VERSION 29.1.2 and rebar3 reports 3.28.0. Both application and release metadata already say 0.1.0; F2 must reconcile and tag this version, not claim to introduce a previously absent version. Root `rebar.lock` is empty although `rebar3_ex_doc` 0.3.0 is installed as an unversioned project plugin. There are 11 handwritten production modules. `code:get_doc/1` succeeds for their existing BEAMs but module documentation is absent for `opendsc_app`, `opendsc_service`, and `opendsc_sup`.

**Rationale:** Existing F1 acceptance is the behavior baseline. An empty application lock is not an empty build-tool dependency graph.

**Alternatives considered:** Introducing Elixir now or creating a second production application would violate increment boundaries.

## 2. Runtime baseline versus advisory compatibility

**Decision:** Introduce a committed `.tool-versions` as the canonical OTP/rebar version source. Make `scripts/check_otp.escript` read the exact OTP pin instead of duplicating 29.1.2. Permit a deliberately selected build-only compatibility mode for the advisory OTP 29.x job; reject other majors. Release and mandatory jobs explicitly use strict mode.

**Evidence:** The existing compile pre-hook rejects every runtime except 29.1.2. Merely adding a latest-29 matrix entry would therefore fail before compiling application code. `setup-beam` supports `version-file` with `version-type: strict`; explicit version inputs and the version-file input must not be combined.

**Rationale:** Advisory testing must test real compatibility rather than only the baseline guard, without relaxing the shipping runtime policy.

**Alternatives considered:** Removing the guard or broadening production support to all 29.x releases would change the accepted runtime contract.

Source: <https://github.com/erlef/setup-beam>.

## 3. OTP 29 xref semantics

**Decision:** Extend native `xref_checks` with `deprecated_function_calls`, `unsafe_function_calls`, and `undocumented_function_calls`; retain existing undefined/local checks. Add independent EEP-48 completeness checks for the project's own modules and exported API.

**Evidence:** A read-only probe against installed OTP 29.1.2 returned `{ok,[]}` for all four required analysis names on an empty xref server. Installed `tools-4.2.3` source documents that `undocumented_function_calls` concerns calls across application boundaries to functions lacking a documentation directive. `unsafe_function_calls` also includes cross-application calls to explicitly hidden functions. These checks do not replace documentation completeness checks inside `opendsc`.

**Rationale:** Configuring real OTP analyses is simpler than a custom xref engine, but assuming they find every missing project function description would leave a hole.

**Alternatives considered:** Marking all internal cross-module helpers `-doc false` is not a substitute for documenting the Erlang API. Supported cross-module helpers are documented; runtime-only callbacks can be hidden with an explicit callback inventory.

Sources:

- <https://www.erlang.org/doc/apps/tools/xref.html#analyze/3>
- <https://github.com/erlang/rebar3/blob/3.28.0/apps/rebar/src/rebar_prv_xref.erl>
- Installed `xref.erl` lines 1595-1620 and `xref_base.erl` analyses.

## 4. Identifier types and malformed-input tests

**Decision:** Declare nominal host identity, realm, and peer-id types at the configuration boundary, with session-id typing only where that identifier already occurs. Carry typed configuration/peer/context maps through service and registry calls; use separate typed host/realm normalization wrappers around existing lowercase behavior. Retain the current raw binary representation.

**Rationale:** EEP-69 distinguishes named types but still accepts compatible unbranded structural values. Declaring types without propagating them through maps and function specifications would not catch real host/realm swaps. N5 must alter a real typed production call, not only an isolated demonstration module.

**Alternatives considered:** Tagged runtime tuples would change APIs and serialized values; generic `map()`/`binary()` annotations would erase the intended distinction.

**Decision:** Use test-profile PropEr directly from Common Test. Run at least 1,000 peer-file trials and 100 admission trials per IP family on each required run, with bounded data sizes and an explicit timetrap. Capture the minimized counterexample and replay it with `proper:check/3`; do not rely solely on undocumented seed options.

**Rationale:** PropEr documents bounded `numtests`/`max_size`, long-result counterexamples, and replay. Existing capture-handler, registry setup, and TCP peer helpers can verify policy and events without replacing OTP decoding.

Sources:

- <https://www.erlang.org/eeps/eep-0069>
- <https://proper-testing.github.io/apidocs/proper.html>

## 5. Coverage boundary and fresh evidence

**Decision:** Preserve `eunit --cover`, `ct --cover`, aggregation, and `cover --min_coverage=80` in one fresh test-profile build. Verify all handwritten application modules were instrumented and both suite exports exist. Cache dependency builds and PLTs, not prior coverage exports or accepted test results.

**Evidence:** rebar3 3.28.0 compares the unrounded aggregate percentage using `Total >= PassRate`; it does not compare the displayed truncated percentage. Its empty-denominator percentage is 100%, so the command alone cannot prove that the expected modules/tests ran.

**Rationale:** The threshold is inclusive and must not be passed using stale or empty coverage. A fixture with four covered and one uncovered executable lines can prove the exact 80% boundary independently of the evolving application percentage.

**Alternatives considered:** Separate unit/integration percentage averages, parsing rounded HTML, and restoring old coverdata can all misstate combined coverage.

Source: <https://github.com/erlang/rebar3/blob/3.28.0/apps/rebar/src/rebar_prv_cover.erl>.

## 6. Workflow trust, publication, and hosted settings

**Decision:** Use `pull_request` and pushes to `main` for read-only validation. Require stable, distinct pinned-baseline check names; latest-29 results remain advisory. Deploy Pages from the successful main run only, through a separate least-privilege job in the same workflow. Release publication verifies tag reachability from main and the exact target revision before creating assets.

**Rationale:** This avoids privileged execution of fork code and avoids cross-workflow artifact/revision confusion. Pages requires `pages: write`, `id-token: write`, and a deployment environment; PR checks do not.

**Decision:** Enforce strict up-to-date checks and PR-only main updates, including administrators, with no routine bypass. Keep zero approval requirements and all merge methods. Establish the hosted `main` branch/default branch as an explicit maintainer operation; the current local branch and cached remote default are both `master`.

**Decision:** Scheduled update PRs may use the repository token and require the maintainer to approve their CI runs when GitHub requests it. No auto-merge or long-lived personal token is needed. Lack of permission to create PRs is an explicit failed automation run.

**Evidence:** Current GitHub documentation states repository-token-created `opened`/`synchronize`/`reopened` PR events can create approval-required runs. A GitHub App token is an alternative if unattended triggering becomes necessary, not an F2 requirement.

**Alternatives considered:** `pull_request_target` for untrusted code, broad write permissions, or treating a generated workflow file as proof of active repository settings are rejected.

Sources:

- <https://docs.github.com/en/pages/getting-started-with-github-pages/using-custom-workflows-with-github-pages>
- <https://docs.github.com/en/actions/reference/security/secure-use>
- <https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-protected-branches/about-protected-branches>
- <https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/trigger-a-workflow>

## 7. Formatting and native doctests

**Decision:** Add an exact-version `erlfmt` project plugin; use `rebar3 fmt` and `rebar3 fmt --check`. No separate formatter-provider package is needed.

**Decision:** Use OTP 29's own `ct_doctest:module/1,2,3` and `ct_doctest:file/1,2,3` from a new documentation CT suite. Do not add a doctest dependency or call the obsolete/proposed `ct_doctest:run/1` spelling.

**Evidence:** Direct inspection of installed `common_test-1.31.2/src/ct_doctest.erl` confirms `since OTP 29.0`, both module and arbitrary-file entry points, EEP-48 Markdown input, options for skipped/missing tests, and failure returns/exceptions. A successful wrapper must inspect `ok` versus error/comment results and ensure the expected runnable-example inventory actually ran. A returned comment is not proof of executed tests.

**Rationale:** Native file support eliminates a proposed custom Markdown-to-module adapter. Keep expected skipped-block/missing-example lists explicit and fail stale lists.

**T012 implementation evidence:** The isolated EUnit proof passes on Windows
and native Linux with existing OTP 29.1.2. A binary compiled with an EEP-48
Docs chunk must also be persisted under its real BEAM path when loaded:
using its source path in `code:load_binary/3` made the native module API
return `{error, missing}`. Native `skip_tests` rejects a nonexistent entry
with `{skipped_tests_mismatch, Entry}`. Exact missing/stale/invalid lists,
skipped counts, prebound values and independent module/file failures are
verified. Process-dictionary witnesses distinguish actual execution from
empty/comment-only success; an acknowledged monitored example proves finite
termination. No custom parser, additional runtime or doctest package was
introduced. The later general Common Test inventory/runner remains unbuilt.

**Alternatives considered:** Third-party doctest packages and a hand-written Erlang example evaluator duplicate OTP capabilities.

Sources:

- <https://github.com/WhatsApp/erlfmt/blob/main/doc/RebarUsage.md>
- <https://github.com/erlang/otp/blob/OTP-29.1.2/lib/common_test/src/ct_doctest.erl>

## 8. Warning-fatal documentation builds

**Decision:** Keep the existing `rebar3_ex_doc` 0.3.0 plugin, pinned explicitly, and invoke it with `--ex_doc scripts/ex_doc_strict.escript`. The wrapper forwards the provider's argument vector to its locked bundled ExDoc executable with `--warnings-as-errors`, relays output, and preserves nonzero exit status.

**Evidence:** Direct inspection of the cached plugin confirms executable override via `--ex_doc`, not an external config override. It invokes regular files using `escript` on Windows. The plugin itself logs output as a warning but returns success when the child exits zero; it exposes no generic extra-argument passthrough. Its bundled executable is selected under its `priv` directory as `ex_doc_otp_<release>`, with fallback selection implemented by the plugin.

**Rationale:** This is a supported executable override, not fragile grepping for warning words. The wrapper must explicitly select and verify the locked asset, avoid shell-string argument interpolation, and fail if that asset or the fatal-warning flag is unsupported. Validate warning-fatal behavior with a controlled unresolved documentation reference before accepting this integration.

**Alternatives considered:** `rebar3 ex_doc --warnings-as-errors` is not a supported provider command. Parsing colored human-readable warning logs and silently accepting unsupported flags are rejected.

Sources:

- <https://github.com/jelly-beam/rebar3_ex_doc>
- Cached 0.3.0 `src/rebar3_ex_doc.erl`, functions `ex_doc/3`, `make_command_string/4`, `ex_doc_script_path/1`, and `ex_doc_exists_for/1`.
- <https://hexdocs.pm/ex_doc/readme.html>

**Implementation proof:** T011 now has an executable LF-only wrapper and
isolated Windows/Linux clean/failing/restored provider controls. Actual
0.3.0 emits repeated `-f` formatter arguments, which the wrapper supports.
Selected ExDoc 0.40.3 natively supports `--warnings-as-errors`; the unresolved
reference makes the wrapper and provider fail without log-text heuristics.
Asset SHA-256 and active-base selection are checked before safe argv launch.
The provider itself concatenates its shell command, so arbitrary paths with
spaces/metacharacters are not claimed safe at that upstream boundary; direct
wrapper-to-child forwarding is tested with such literal values. This proves
the selected wrapper interface, not full F1 docs or native doctest acceptance.

## 9. Native tooling gaps and the selected adapters

**Decision:** Do not configure Dependabot as if it supported rebar3. Use Dependabot for GitHub Actions and a scheduled Hex metadata check for package update proposals.

**Initial decision (superseded by the approved native provider below):** Do not pass `rebar.lock` directly to OSV-Scanner. Normalize the full package inventory into CycloneDX JSON containing canonical Hex package URLs and scan that supported SBOM input with a pinned OSV-Scanner v2 binary. The dependency escript owns reconciliation and invokes the scanner; any missing identity, unsupported component, tool error, or failed completeness reconciliation is fatal.

**Evidence:** Upstream supported-input documentation does not list a rebar lock extractor, while Dependabot's Hex support is via Mix. Native application lock contents omit project plugins and must not be assumed to freeze non-default profile dependencies. The required negative audit fixture must demonstrate a real affected Hex package lookup through the exact selected SBOM path, not merely a mocked nonzero scanner exit.

**Rationale:** Standard inventory conversion preserves the required audit outcome without claiming unsupported native integrations. Pin the scanner release and downloaded asset digest in the tooling lock; its concrete resolved release is part of implementation's reviewed dependency-lock change.

**Alternatives considered:** Dependabot-only alerts do not satisfy the blocking audit. Adding Mix merely to audit an Erlang project introduces an unrelated toolchain.

Sources:

- <https://google.github.io/osv-scanner/supported-languages-and-lockfiles/>
- <https://google.github.io/osv-scanner/usage/>
- <https://docs.github.com/en/code-security/dependabot/ecosystems-supported-by-dependabot/supported-ecosystems-and-repositories>

### Replacement-auditor investigation and approved adoption

The user selected replacement-scanner investigation rather than relaxing the
strict module-level gate after the patched Go scanner still reported
GO-2026-5932. After the feasibility results, the user explicitly approved
implementation of the native OTP OSV API provider. This supersedes the
external scanner choice, not the strict audit acceptance policy.

**Adopted approach:** query the OSV v1 HTTPS API from the existing
dependency adapter using pinned OTP's `inets`, `ssl`, `public_key` and native
JSON support. This removes the external Go scanner and its dependency chain
rather than ignoring an advisory within that chain. It adds first-party
audit-client code, not another language runtime or third-party package.
The canonical reconciled/schema-validated CycloneDX inventory remains the
input authority; no native-lock shortcut or completeness-barrier removal is
proposed.

**Measured feasibility:** an isolated OTP 29 escript successfully queried
`https://api.osv.dev/v1/query` with peer/hostname verification, the platform
CA set, explicit connection/request timeouts and disabled redirects. It
returned ten advisories for Hex hackney 1.20.1 (including
GHSA-vq52-99r9-h5pw), zero for Hex proper 1.5.0, zero for NuGet
System.Security.Cryptography.Xml 10.0.14, and GO-2026-5932 for Go
golang.org/x/crypto v0.58.0. Thus the candidate route retains the no-fixed
finding instead of introducing applicability filtering. Only these public
package identities were sent; no project source was uploaded.

**Implementation obligations:** update the plan/contracts/tooling-lock/provider surfaces coherently, and
replace scanner-process-specific tests rather than leaving accepted CLI
options silently unused. Use canonical versioned purls without also supplying
a duplicate top-level version. Explicitly allow supported ecosystem/source
identities and fail on unsupported identities before querying; an empty
service response cannot prove that an unsupported ecosystem was understood.
Validate response shape and exact query/result coverage, exhaust pagination
with duplicate/repeated-token guards and bounded requests, retain full
advisory/affected data, and preserve exit/report/error/role semantics.
Batch queries return only IDs/modification times, so their records require
full-advisory retrieval; a summary response alone is not the final report.
The implementation must prove malformed/partial responses, TLS/HTTP/service
errors and interrupted pagination cannot produce a clean result. The chosen
implementation uses full-record queries per identity rather than batch
summaries, avoiding an extra advisory-fetch/join stage. It records provider
source digest/protocol/service and preserves exact original advisories,
including valid package-less Git ranges. Canonical inventory reconciliation,
four-group reporting and completeness gates remain unchanged. The four
successful feasibility requests alone are not a complete inventory audit.

Sources:

- <https://google.github.io/osv.dev/api/>
- <https://google.github.io/osv.dev/post-v1-query/>
- <https://google.github.io/osv.dev/post-v1-querybatch/>
- <https://google.github.io/osv.dev/get-v1-vulns/>

## 10. Dependency locking and CycloneDX generation

**Decision:** Use stable `rebar3_sbom` 0.8.0 for native application/test inventory generation, then reconcile/enrich it using the same normalized graph used for audits. Use separate CycloneDX XML intermediates for runtime and test profiles, and a narrow XML-to-JSON normalization adapter. Final audit/release output remains CycloneDX JSON; do not assume the plugin supplies complete plugin or bundled-tool coverage.

**Evidence:** Implementation verified installed 0.8.0's help, source, and successful `rebar3 sbom -o <file>` / `rebar3 as test sbom -o <file>` executions. This release emits CycloneDX 1.4 XML only. The earlier JSON command came from newer upstream source, not the selected release; `-F json` is unsupported in 0.8.0. The maintainer chose stable XML normalization over prerelease 0.9.0-beta.1. The default intermediate has no packages; the test intermediate contains PropEr 1.5.0 with the correct Hex purl and checksum. The adapter must still reconcile native identities/edges against locks and resolved artifacts, not treat successful generation as completeness proof. Native rebar3 plugin handling saves/restores application lock state, so root `rebar.lock` cannot be the complete tooling lock.

**Decision:** Supplement native default-profile application locking with committed `config/tooling.lock`: exact test-profile packages, plugins and all their transitive versions, package integrity, bundled ExDoc asset digest/component metadata, and scanner asset identity. A small `rebar.config.script` reads this lock to construct exact test dependency/plugin declarations and dependency overrides before resolution. `dependencies.escript check` reconciles the resolved closure and hashes with the approved lock; missing/new/changed components fail. Do not rely on `rebar3 as test lock` creating a separate durable test lock.

**Rationale:** A post-build inventory alone would detect drift but still permit floating dependency selection. Applying exact package/dependency constraints before resolution, then checking resolved integrity, meets the explicit reproducibility requirement. Bundled documentation-tool applications must be inventoried from asset metadata or a verified upstream source inventory, not inferred from the outer plugin name.

**Implementation proof:** Resolve twice from independent clean build/cache directories and compare graphs/digests; deliberately change one plugin-transitive dependency and one bundled asset and prove rejection. Freeze exact plugin versions and scanner artifact digests in that implementation change. No package is installed during planning.

**Alternatives considered:** Native application lock alone, unversioned plugins, or scanning only runtime dependencies miss the agreed build/test/documentation scope. A custom full SBOM generator is unnecessary when an existing generator plus a narrow reconciliation adapter suffices.

**Implementation refinement:** The maintainer approved official CycloneDX CLI
0.33.1 as a build-only schema validator after inspection found the candidate
Erlang validator supports only JSON Schema drafts 03/04/06, not the draft07
used by CycloneDX 1.4. Linux-x64 and Windows-x64 asset digests are now locked.
The downloaded Windows executable matched its release digest and reported
`0.33.1+b3cfa4b0edc356dad07e0b6e7ab6da0a94af0246`; its real
`validate --input-file <file> --input-format json --input-version v1_4 --fail-on-errors`
interface accepted the generated package candidate and rejected an invalid
SPDX license identifier. It is not a replacement generator. Tool/source
dependency completeness remains an implementation proof gate: the selected
CLI is a self-contained .NET10 application, its source project declares
NuGet dependencies, and no package lock/source SBOM was found in the selected
release's source tree or release assets. A binary digest/version alone does
not prove its embedded dependency inventory. Do not treat the current
package-only candidate as a complete release BOM.

**Patched-build implementation decision:** Following the embedded findings,
the user authorized reproducible patched validator acquisition. Upstream
0.33.1 source revision remains unchanged; only the declared cryptography XML
package is advanced to 10.0.14 and the self-contained runtime is fixed at
10.0.14. Exact SDK 10.0.403 archives and SHA-512 digests, independently
generated native Windows/Linux NuGet locks with content hashes, and the
build recipe are committed. The builder extracts its own verified SDK,
normalizes Git source line endings, uses locked restore and deterministic
publish, and emits attributable candidate provenance. It does not silently
replace tools. The tooling lock now records the reviewed source-built
filenames/SHA-256 values rather than misrepresenting them as official
release downloads. Independent native builds match per target; both actual
embedded closures pass the native OSV provider without suppressions.
Native Linux .NET validation passed 34 upstream cases; the Erlang build
entrypoint was subsequently verified with kerl OTP 29.1.2. Complete tool/source/
shipping inventory and repository-level clean resolution/audit are separate
open gates, not inferred from these validator-only results.

**Recipe-attribution refinement:** The tool inventory now verifies the
recipe's tooling-lock SHA-256 and selected native lock digest, then reconciles
embedded project/package/runtime identities and dependency edges. Actual
Windows and Linux binaries each list 17 embedded NuGet packages, whereas
each native lock resolves 18. Both lack a package-manifest entry for
System.IO.FileSystem.AccessControl 5.0.0. An exact reviewed
`nonembedded_packages` list accounts for that difference explicitly; its
identity/content hash remain in root metadata. This is not permission to
ignore another missing package or classify the nonembedded package as
shipped inside the validator. SDK/source/lock properties are scoped
`locked-build-recipe`, not independent source-to-binary attestation or
complete build dependency integration.

**Shared-graph integration:** The same inspected/reconciled validator
components now join `resolved_inventory`, preserving the existing native
package-context sets. Both platforms' actual `sbom` path accepts the combined
57-component CycloneDX schema, then exits 2 without publication at the
unchanged completeness barrier. Exact tool membership and property retention
are tested for default/test profiles, alongside drift/missing-input
propagation through `check`, `sbom` and `audit`.

**Native test corrections:** An intentionally restricted PATH made the
kerl-installed OTP launcher loop because its shell script needs `dirname`
to discover the runtime root. Setting `ERL_ROOTDIR` for that negative probe
keeps runtime startup real while still making rebar3 unavailable; no runtime
installation or production PATH change was needed. The surviving test-owned
Linux helpers required maintainer cleanup, which was subsequently verified.
The native build/cache lives outside the Git checkout: an invocation-owned
gitfile now permits read-only lookup of the actual checkout HEAD for isolated
audit drift controls. Optional-file cleanup no longer masks an earlier
assertion with a missing-file/nonempty-directory error. Fixture allocation
is exclusive and randomly named. These fixture corrections do not waive
source attribution, command failures or inventory completeness.

**Bundled identity correction:** ExDoc's three executable assets are separate
resolution contexts. OTP26 carries Elixir/eex/logger1.16.2, whereas OTP27/28
carry1.19.5. Even the same earmark_parser version consequently has different
versioned Elixir edges. Preserve `(asset source, name, version)` identities;
do not merge these applications by name/version or silently discard either
asset's edges.

**Release-root generated-file attribution:** The Linux release inspector now
includes a shipped `release-root-files` component for exact launcher/config/
release metadata membership. A reviewed lock pins 15 paths and the aggregate
digest of sorted path/file-hash/executable-bit records; repository configuration
is independently compared with shipped copies. Actual native schema validation
passes for eight shipped components and the joined 65-component graph.
The root snapshot is generated-output evidence only, not authenticated relx
source-to-binary provenance. In particular, configuration executable bits
currently reflect the Windows-mounted checkout (`8#111`); independent fresh
native Git-checkout portability remains unproven. Do not normalize modes,
regenerate the pin automatically or claim T007 complete to conceal drift.

**Rebar3 bundled build-tool attribution:** Windows
`C:\Apps\Common\rebar3` and native Linux
`/home/bertuola/.local/bin/rebar3` share SHA-256
`5a28b1cca082d3b023ec0f5df9d9f9d52557036c6f2a21c1ffa11b93a984dd42`.
The reviewed Windows wrapper's SHA-256 is separately locked before its
sibling executable path is used. Archive inspection finds ten `.app`
definitions including rebar3.28.0 and relx4.10.0. Raw declarations are
reconciled rather than inferring package versions from source repositories.
Embedded application edges resolve within a distinct bundled source;
imported OTP names remain explicit properties/attribution obligations.
Vendored modules without separate application metadata are included in
the archive hash but are not claimed as independently attributed packages.
Neither identical installed bytes nor version declarations authenticate
the upstream source/build. No advisory waiver is implied. The maintainer
declined normalizing configuration modes; the root snapshot remains intact.

**Authoritative OTP advisory investigation (2026-11-03):** The
[upstream OpenVEX index](https://erlang.org/download/vex/) publishes OTP29
JSON and a Sigstore attestation, with a documented release-workflow identity.
It explicitly excludes external libraries linked by a NIF/driver from its
embedded-code evaluations. Direct TLS-verified retrieval of document version
115 (last updated 2026-10-21) found 114 statements, but only three exact
`pkg:github/erlang/otp@OTP-29.1.2` statements, all `fixed`, and none directly
for `pkg:otp/erts@17.1.1`. This does not prove absent ERTS vulnerabilities or
complete version coverage. The signature has not been verified and this
feed is not accepted by the audit implementation yet.

The [OSV EEF-CVE-2026-54890 record](https://api.osv.dev/v1/vulns/EEF-CVE-2026-54890)
provides an authoritative EEF source and Git introduced/fixed commits for an
ERTS vulnerability. It proves upstream OTP advisory data exists in OSV;
it does not establish that a generic/unsupported purl query covers the
installed runtime. A supported commit/version mapping and exhaustive
advisory coverage remain required, with no empty-response clean fallback.

Actual native `beam.smp` linkage identifies libtinfo, zlib, libstdc++, libm,
libgcc, libc and the loader on Ubuntu24.04.5. These external libraries require
distribution/source attribution and advisory coverage separately from
upstream embedded-code VEX. Byte-only ELF inspection is now implemented for
all shipped regular files: 16 ELF64 x86-64 programs, including `os_mon`'s
`cpu_sup`/`memsup`, match a reviewed per-file declaration lock. Synthetic
malformation/range/loading-tag contracts and native comparisons against
`readelf` verify the parser. `readelf` is a test-only reference, not used by
production inventory commands. The scoped declaration manifest does not
prove native completeness or a successful advisory scan. A separate
native-system stage now verifies seven recursive library/loader files, unique
compatible host resolutions, SHA-256 and five installed Ubuntu binary/source
package associations. No matching `.deb` archives are cached, so their
advertised apt hashes are not claimed as verified archive integrity.
The local NSS configuration uses `files systemd` for passwd/group and
`files dns` for hosts. `libnss_systemd.so.2` requires libcap in addition to
the reviewed closure; source/configuration and optional-loading coverage
remain open. The retained kerl control file has empty CFLAGS/configure
options, not effective build/configuration logs; the original build directory
is absent. An isolated kerl 4.4.0 build from the unchanged, verified cached
OTP 29.1.2 archive now succeeds under build name `opendsc-f2-43f859e6`.
It retains effective configure headers/logs without installing or replacing
the active runtime. Original/rebuilt ERTS hashes differ. Sampled DWARF producers
match GCC 13.3.0/flags and required library declarations agree, but executable
text, rodata, data and dynamic relocations also differ; removing debug/build-ID
sections does not make them identical. No original-build provenance or
normalization waiver is inferred from this new build.

The archive also contains prebuilt BEAM assets. Independent source/BEAM/include
comparison now reconciles all 613 shipped OTP application files, with three
os_mon and six Diameter path relocations. This exact association is implemented
in the shared release inspector and retained as scoped CycloneDX properties;
it must not be confused with authenticated native ERTS compilation.

The original installed build runtime now has a separately pinned 20-application
closure plus ERTS/preloaded trees. Rebar3's imported OTP declarations resolve to
real build-context graph identities. All 1,822 application source/BEAM/include
files independently match the cached archive; twelve additional edoc/SNMP
relocations account for installation layout. Whole installed-file manifest
digests bind native/private assets without claiming original compilation proof.
The crypto NIFs' two long absolute RUNPATHs require explicit exact pins; ordinary
ELF inspection still rejects RUNPATH by default. Ordered candidate inspection
rejects earlier shadowing and unsupported hwcaps search directories before using
the verified cache fallback. libcrypto.so.3 is now attributed to libssl3t64
3.0.13-0ubuntu3.16/source openssl, with verified file/owner/source metadata.
The diagnostic has 35 components; joining the shared graph yields 102, eight
shipped. OpenSSL remains build-only and the five shared libraries retain runtime
roles. Optional provider/NSS loading, generated release provenance, other tool/
SDK source closure and full advisory integration remain open.

Further read-only inspection confirms that crypto's source explicitly loads
the default/base OpenSSL providers and attempts the legacy provider (with
FIPS conditional on the original build). The installed legacy provider is
`/usr/lib/x86_64-linux-gnu/ossl-modules/legacy.so`, owned by libssl3t64,
SHA-256 `e639c7121825222dc720bd38aa1fca3ddcedd7d1213dc72ce006b8ccf541b547`;
its declarations require libcrypto.so.3 and libc.so.6. It is not in the current
DT_NEEDED-only package file manifest, so the eight-file declaration closure
must not be described as exhaustive. `/etc/nsswitch.conf` SHA-256 is
`b953df1d0016f515fc052ca6bb0ccd092b8d13c8789c51c4eaef2b0461574e57`;
`/etc/ssl/openssl.cnf` is
`529815b0dd4bd6608bafeeb3d410b0683374e61aef792b3e3f38b3767d26f747`.
These are investigation evidence, not yet accepted production configuration
pins or proof of the original FIPS/build settings.

Independent relx assembly into a new owned output directory now reproduces
all 673 release files exactly, including full permission bits. Its inspected
35-component graph differs only in evidence paths and passes the unchanged
production pins/schema/reinspection. This is same-input assembly evidence,
not independent compilation or authenticated template provenance.
A controlled assembly with two byte-identical owned configuration copies at
their Git mode 0644 changes exactly the two shipped sys.config/vm.args modes
(0777 to 0644), with no byte/membership changes. The unchanged root pin rejects
it with exit 1. Original configuration files/modes were preserved. Native
Git-mode portability therefore remains an explicit policy/acceptance gap,
not a reason to normalize files or silently re-pin the root.

After the user's TLS recheck request, both curl routes and the actual native
OTP provider's HTTPS POST requests succeed on Windows and Linux. No bypass or
trust import was made by this implementation. Live native pagination retains
ten hackney 1.20.1 advisories including GHSA-vq52-99r9-h5pw. Controlled local
untrusted-certificate tests still produce the expected `unknown_ca` rejection.
The previously recorded public-endpoint issuer failure is no longer current.

Supported-subset live queries over the actual 18 NuGet purls return no advisories;
this is not exhaustive all-group acceptance or production adapter integration.
OSV's authoritative ecosystem registry supports Ubuntu and maps its versions
through DPKG semantics. Source queries use `Ubuntu:24.04`, actual source package
names and their exact installed source versions, not fabricated Hex identities.
Queries for gcc-14/ncurses/zlib return no advisories; glibc 2.39-0ubuntu8.9 returns
UBUNTU-CVE-2016-20013, UBUNTU-CVE-2026-18374, UBUNTU-CVE-2026-8674,
UBUNTU-CVE-2026-86805, UBUNTU-CVE-2026-89092, UBUNTU-CVE-2026-95818 and
UBUNTU-CVE-2026-97399. Cached apt metadata exposes only the installed libc6 as
candidate. A follow-up read-only `apt-cache policy` check on 2026-11-03
confirmed both installed and candidate are `2.39-0ubuntu8.9`. The user selected
to keep T010 fail-closed until Ubuntu/OSV publishes authoritative fixes; no
applicability exception, finding suppression, or package-pin change is
authorized. Findings remain unfiltered.

Sources:

- <https://github.com/erlef/rebar3_sbom>
- <https://github.com/erlang/rebar3/blob/3.28.0/apps/rebar/src/rebar_plugins.erl>
- <https://rebar3.org/docs/configuration/configuration/>
- <https://github.com/CycloneDX/cyclonedx-cli/releases/tag/v0.33.1>
- <https://github.com/CycloneDX/cyclonedx-cli/blob/b3cfa4b0edc356dad07e0b6e7ab6da0a94af0246/src/cyclonedx/cyclonedx.csproj>
- <https://github.com/google/osv.dev/blob/master/osv/ecosystems/_ecosystems.py>
- <https://github.com/google/osv.dev/blob/master/osv/ecosystems/ubuntu.py>

### Current implementation evidence: scoped loading, queries and retained inputs

The preceding 35/102-node and eight-file observations are historical checkpoints.
Production inspection now includes the legacy OpenSSL provider and the two
configuration hashes above. Relevant NSS declarations are parsed as well as
hashed; unsupported/duplicate/missing/reordered user/host backend declarations
fail. The libnss-systemd/libcap recursion and the 17 reviewed launcher host
commands are implemented. Their recursive declarations, installed ownership,
binary/source versions and file bytes produce 28 external package nodes and
42 required files. The native diagnostic has 57 components, eight shipped;
the shared graph has 124 before optional retained validator build inputs.
Ubuntu `sort` links libcrypto, so OpenSSL is no longer build-only.

Launcher inspection also exposes an unresolved runtime search-policy boundary:
the pinned relx script exports an ERTS lib directory that is absent in this
release and appends the inherited LD_LIBRARY_PATH, potentially leaving an empty
segment (current-directory search). Verifying the inspection host's PATH and
cache is not proof of the launched process's complete search behavior.
No launcher/root pin or environment policy was silently changed.

The production advisory adapter now supports canonical Hex/NuGet/Go purls and
Ubuntu 24.04 source name/version queries. It validates the whole input before
network requests and preserves exact queries and source-qualified inventory
references, including duplicate purls in separate contexts. Real subset probes
check 23 supported Windows identities without findings and 51 Linux identities
with 26 matches/25 unique IDs across nine binary packages. Additional findings
cover acl, lz4, pcre2, systemd, coreutils, dash and util-linux alongside glibc;
the full unfiltered result is retained in the Linux supported-adapter report.
These probes explicitly exclude unsupported identities and are not an actual
complete repository audit.

Retained-build inspection now independently verifies 202 Git-tracked source
files against the recipe's exact commit plus its one reviewed XML-package patch.
Both native platforms produce the same source-manifest SHA-256,
`dc76f2d00ca42439c9cadc23e1ed69d35ead420148c07407db232bc8e461fc1d`.
SDK archives are streamed and verified against their original recipe SHA-512;
actual SHA-256 is `f398979a9cac2dba760771c4e01f16e431dcd6bcfb2213e3e8f5b3d354095cc0`
for Windows and `cd7224fe8e8ba57c15f1601439ff8785a1a72b54ae5c89dd5302a32dcfbddf18`
for Linux. A new execution of the unchanged durable builder on native Linux,
with a new extracted SDK/source/NuGet workspace, reproduces the unchanged
promoted Linux binary hash. The current retained Windows build also passes;
an older builder receipt is correctly rejected, not waived.

Explicit retained inputs add two build-only graph nodes. Each platform's
21-component diagnostic passes schema and reinspection; the actual joined
126-component/eight-shipped graph passes schema then refuses publication with
exit 2. Source/SDK graph edges, digest/receipt drift, unsupported options,
source patch drift and untracked source injection have negative contracts.
This proves scoped source/archive association and local receipt consistency,
not authenticated compilation, generated bin/obj inputs, extracted SDK package
classification or full vendored-source closure. The actual complete audit still
returns error before claiming any checked packages.

## Research closure

The original design choices have source evidence, with execution results
recorded above and in the quickstart. Later native-mode/loading policy,
remaining source/build attribution and complete advisory-baseline decisions
are still open. No constitutional exception, advisory suppression or implicit
acceptance is proposed.

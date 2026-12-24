# Releases and dependency updates

F2 has not been accepted and no release tag or GitHub release has been
created. The release workflow deliberately fails closed while the dependency
inventory is incomplete or the audit has unresolved findings.

The approved direction is per-build native platform evidence, initially for
Ubuntu 26.04 amd64, rather than a fixed Ubuntu 24.04 host requirement. No
committed 26.04 lock or CI runner migration is required. This capability is
incomplete: the 24.04 native locks and observation image have been removed.
Existing 24.04 evidence does not validate a 26.04 build, and the current
release gate must not be bypassed. No 26.04 release or clean all-group audit
is yet established.

## Reviewing dependency update proposals

Dependabot monitors pinned GitHub Actions only. The scheduled and manually
dispatched workflow now configures a separate read-only discovery job, but
its proposal job still fails explicitly before discovery. Its previous
design combined candidate builds with write permissions and persisted
credentials. Read-only candidate builds and a separate, verified publication
boundary are required before it can create proposals safely. Direct updater
execution also fails before discovery until that boundary exists; offline
fixture planning remains available.

Review the proposed version and the complete lock diff, including both
`rebar.lock` and `config/tooling.lock`. An update is acceptable only after
the normal resolver has regenerated exact versions and checksums, both default
and test profiles resolve, and the reconciled inventory checks pass. A package
listed only in the supplemental tooling lock is still an update dependency;
do not treat the root lock alone as a complete package list.

Repository settings may require a maintainer to approve the first workflow run
for a pull request created with the repository token. If its checks are
awaiting approval, a maintainer must approve those checks and wait for required
checks to pass before manually merging under the protected-branch rules. The
automation never bypasses that approval, branch protection, or review process.
The generated commit has no DCO sign-off: a maintainer must review the
contribution and add their own DCO 1.1 sign-off to every commit before merge.
Signing changes the revision, so required checks must run on the signed revision.

The update checker includes packages pinned only in `config/tooling.lock` when
checking public Hex metadata; it merges those exact package identities with
the root Rebar lock and rejects conflicting versions across locks. It preserves
Rebar application aliases when invoking the resolver and rejects unsupported
lock entries rather than skipping them. It checks that the resolved package
and version match the proposal before and after the build. It does not
yet regenerate the complete OTP source/application lock or every supplemental
package lock. OTP/tooling-lock proposals are not ready for acceptance until
that gap is closed and the regenerated inventories match the exact runtime
and source artifacts. T055 remains open. Network, metadata,
repository-permission, resolver, and inventory failures must remain visible;
incomplete release metadata or a truncated open-PR list also fails the run.
They are not “no updates available.” A rejected or superseded proposal may be
recreated by a later run after its stable branch identity is no longer open.

The audit uses the pinned native OTP OSV v1 provider over the reconciled
CycloneDX inventory. Unsupported identities, provider/network failures, and
findings fail closed; there are no advisory suppressions or applicability
exceptions. T010 still has unresolved Ubuntu glibc findings. Do not update or
remove a pin to make the report appear clean without an authoritative fixed
version and corresponding inventory evidence.

For an eligible Hex candidate, the updater builds a release and checks both
inventories, then creates a local candidate commit. Before pushing, it generates
and audits a BOM for each profile. Both audits must be clean, identify that
commit, cover all four dependency groups, and match their retained BOM digest.
The pre-push check also reconciles checked package references, group and shipped
attribution, dependency references and advisory queries with that complete BOM;
empty or inconsistent scan coverage is rejected.
The checkout must remain clean at that commit, and the push names that exact
commit. Findings, scanner errors, missing evidence and mismatches prevent it.
The workflow retains available reports and BOMs in the
`update-candidate-audit` artifact, including on failure. Required PR and release
checks independently audit the final revision; the pre-push check does not
replace them.

`escript scripts/check_updates.escript otp-releases` observes stable OTP 29.x
releases using paginated public GitHub release metadata. It requires the OTP
versions in `.tool-versions` and `config/tooling.lock` to agree, rejects
incomplete metadata and pin changes during discovery, and records the input
digests. Drafts and prereleases are excluded. This is read-only discovery,
not source verification, lock regeneration, candidate validation or a proposal.

`escript scripts/check_updates.escript hex-releases` observes Hex releases
for packages in `rebar.lock` and the supplemental tooling package list. It
checks the package endpoint and each prospective release's retirement state,
reports the advertised checksum, and fails if either lock changes during
discovery. With `--verify-archives`, it streams each selected candidate tarball
and checks its SHA-256 against the registry claim; archives are not retained.
Add `--include-management` before `--verify-archives` to include packages from
`apps/nf/opendsc_management/mix.lock`: the pinned Mix inventory reconciles aliases, versions,
checksums and dependencies with `config/tooling.lock`. It also records the Mix
lock and project-file digests and fails if those inputs change. The scheduled
observation uses this option. Without it, the report explicitly identifies its
limited coverage. Neither mode is complete inventory discovery, independent
provenance or candidate regeneration.

`escript scripts/check_updates.escript ubuntu-releases` compares public
Ubuntu metadata with the initially supported 26.04 target, independently of
the discovery host. Later series are marked as unsupported platform migrations.
This observation is not native build or audit evidence. `ubuntu-packages`
still fails explicitly because verified per-build package evidence is not yet
available. A distribution migration requires separate review and applicable
F11 lifecycle verification.

On Ubuntu 26.04 amd64, `escript scripts/dependencies.escript
native-observation --release-dir <directory> --output <file>` records a
partial, read-only observation of release files, ELF dependencies and installed
package identities. The output must be outside the release directory. It does
not establish the release's source revision, build provenance, dynamic
providers, launcher dependencies or a complete inventory, and it performs no
audit. It cannot satisfy a release gate.
Add `--build-otp current` to observe the currently executing OTP runtime and
its selected application closure as well. This does not prove that runtime
was used to build the release, or cover all build tools and dependencies.

The discovery job is configured to retain its successful OTP, Hex and Ubuntu
observations and
triggering revision even if another observation fails. It uses no proposal
credentials. Hosted execution has not yet been verified. Automatic regeneration for
OTP, Ubuntu and supplemental locks and independent candidate reproduction are
not yet implemented.

## Candidate workflow, evidence and remediation

Candidate update work is isolated from protected `main`. The local candidate
coordinator resolves project, OTP, Elixir/Hex and cache inputs, compares two
independent builds, and rejects mismatched artifacts, missing evidence,
unsupported platforms and partial output. It retains source/image/package
provenance and candidate reports outside the protected revision. It does not
publish, push or merge a candidate.

A candidate can be considered for review only after:

1. the exact `.tool-versions`, `rebar.lock`, `config/tooling.lock` and
   native/build/release identities are independently reconciled;
2. default and test release inventories are complete and match the candidate;
3. the candidate BOM and its default/test OSV audit reports are bound to the
   exact candidate revision;
4. a clean checkout and exact revision are confirmed before publication;
5. a maintainer reviews the DCO and dependency diff and adds any required
   sign-off.

Vulnerable audit findings are remediation evidence, not a clean result. A
vulnerable candidate may be retained for explicit review only when the
candidate workflow reports the failed audit separately and no unverified
finding is hidden. The final revision must be re-audited before merge or
release. OSV findings with no official patch remain pending: they do not block
isolated implementation, but they remain visible and must be rechecked when
updated Ubuntu packages or Erlang/Elixir fixes become available.

Ubuntu 26.04 amd64 native migration is a separate platform/release decision.
It requires independent native/build/release reconciliation, complete
both-profile inventories, all-group audit results and applicable F11 lifecycle
evidence. Historical Ubuntu 24.04 observations are not proof of Ubuntu 26.04.
No candidate workflow may silently migrate platforms or claim a clean audit.

The proposal workflow is still intentionally fail-closed. It has read-only
candidate discovery and fail-closed audit/evidence controls, but proposal
publication is not implemented until isolated build/publication credentials
and maintainer authorization are available. Hosted branch protection, pull
request, update-proposal and publication evidence remain separate acceptance
gates and must not be inferred from local tests.

`escript scripts/check_updates.escript compare-boms <first> <second>` provides
a diagnostic comparison of two complete-release-shaped BOM graphs. It checks
component identities, hashes, dependency edges and attribution, ignoring
ordering and the entire `opendsc:evidence` property, which may contain paths
and other information. The comparison does not validate the CycloneDX schema,
prove that the inputs were independently built, or establish their provenance;
it is not connected to the proposal or release gates.

## Release version and first tag

Use full SemVer tags of the form `vMAJOR.MINOR.PATCH`. During 0.x, each
released increment advances the minor version. The application and relx
metadata now say `1.0.0` for the requested platform parity baseline; this
does not mean `v1.0.0` has been tagged or published, that F2 has been
accepted, or that release gates have passed. The existing release workflow
requires the remote tag to exist before it runs. Constitution 9.0.0, adopted
in PR #14, moves the Build-phase release verification, inventory and SBOM gate
to publication. A local candidate tag does not establish release acceptance.
The incomplete inventory, open audit findings and hosted acceptance gaps
above remain blockers.

After a matching local candidate tag, a complete parity report may precede
release verification. That report must say release verification is not
established and is not release acceptance. The verification job, dependency
inventories, CycloneDX SBOM, and publication job's own checks must succeed for
that exact tag and commit before release artifacts are published. Failed,
incomplete, or unavailable checks block publication. Pushing a tag requires
separate authorization and starts the existing workflow, which may publish a
release automatically after verification.

The tag workflow verifies that the exact tag revision is reachable from
`origin/main`, that tag, application, and relx versions agree, and that the
strict pinned toolchain and required validation succeed. It builds on pinned
Linux, generates the complete CycloneDX inventory, and requires the inventory
to assert `complete-release=true` with the reviewed OTP and rebar3 source
inventory references. An incomplete graph or failing audit prevents draft
assets from being prepared. Validation uses read-only permissions; `contents:
write` is restricted to the separate publication job after verification.

On Linux, the release post-hook records the build runtime's exact OTP patch in
`config/otp-version` only after checking `.tool-versions`, the bundled ERTS
version and the hashes of the bundled emulator and os_mon memory helper
against the build runtime. Missing or mismatched inputs fail the build,
including in compatibility mode. The file is part of the locked release-root
inventory; changes to release inputs require a reviewed manifest update and
the normal inventory checks. This provenance is not a substitute for the
remaining F2 release and audit gates.

## Immutable retry procedure

Retry only the existing SemVer tag at its original commit. The verifier checks
the existing release notes, immutable revision marker, tag, asset names, and
SHA-256 digests. A matching draft may receive only missing expected assets;
unexpected, duplicate, or conflicting assets fail and leave the release
unpublished. After upload, the workflow downloads and verifies the assets
again before publishing. An already-published release is an idempotent success
only when the tag, revision, notes, and complete asset set still match.

Never move or recreate a tag to conceal a failed build or inventory. Correct
the source on a new accepted main revision, then use a new appropriate version
tag. Do not start the first release while T007/T010 remain open or while the
required hosted acceptance evidence is absent.

## F11 side-by-side upgrade and rollback

F11 uses immutable versioned release directories and a stable `current`
symlink; it does not hot-upgrade Erlang code. Install and provision the new
release before invoking the lifecycle script. Keep the prior directory and
the systemd unit available until the upgrade has passed its operational and
interoperability gates.

Run `bash scripts/interop/f11-lifecycle.sh upgrade CURRENT_LINK NEW_RELEASE STATE_FILE BACKUP_FILE KEY_FILE MIGRATOR [UNIT]` as root or the configured service account. `MIGRATOR` must be an executable that accepts the old release path, new release path, and verified pre-upgrade backup path, in that order. It runs with the service-account identity. The script creates and verifies an online backup from the old release, writes a private release-state record, stops the unit, atomically switches the symlink, invokes migration, starts the service, and checks systemd readiness before reporting success. Migration or startup failure triggers restoration of the previous release and backup; the failure remains visible.

The state directory must already be a real mode-`0700` directory owned by the service account. The backup must be a new path in a mode-`0700` service-account-owned directory outside release and repository roots. The backup credential must be service-account-owned, mode `0600`, and exactly 32 random bytes. The release state file is published atomically with mode `0600`; do not edit or reuse it. Keep it until the upgrade is accepted or rollback is complete.

For certificates and keys outside the standard backup roots, pass each mapping as a repeated `--external external/ARCHIVE_NAME=/absolute/path` argument after the optional systemd unit. The archive name must be unique and under `external/`; use the same local paths during rollback. The script stores these mappings in its private state file and reuses them to restore.

After a successful upgrade, run `bash scripts/interop/f11-lifecycle.sh rollback CURRENT_LINK STATE_FILE` to stop the unit, return the active symlink to the recorded release, restore the verified backup, and start the old release. Preserve the backup and state file until exact release/configuration comparison completes. Never run this procedure on a production service without an approved migration and a tested recovery path.

The script has local Common Test coverage for migration failure, startup
failure, successful readiness, external mapping preservation, and rollback to
the original configuration fixture. It has not been run against an independent
Diameter peer or a production-like systemd host. Independent-stack
interoperability is optional; the systemd-host check is a separate deployment
validation. Record any such results in
[`docs/interop/f11-lifecycle.md`](../interop/f11-lifecycle.md).

## F15 management artifacts

The Linux release hook builds the HTTPS management CLI and stages only the
locked management runtime applications alongside the native core release.
The path-dependent `opendsc` application is supplied by the single native
release graph, not copied from the Mix build. The separate F11 backup CLI
remains at `bin/opendsc-backup`; the management client is
`bin/opendsc-management`. Both artifacts follow `REBAR_BASE_DIR` (default
`_build`) for their build outputs. The management listener remains disabled by
default; enabling it requires the TLS, F10 authority, and synchronized audit
prerequisites in the [deployment guide](../installation.md#f15-management-service).
The release build and deployed-host startup acceptance remain open, so staged
artifacts are not yet a supported production release.

## Source snapshot preparation

From a clean repository root, `escript scripts/dependencies.escript source-snapshot --output /outside/repository/source.tar`
writes a new Git archive and reports its revision and SHA-256. It rejects hidden index changes,
archive omissions or substitutions, unsupported tree entries, and existing
output paths. The snapshot alone does not establish an independent build,
complete inventory, or audit.

`scripts/build_native_environment.escript` prepares an Ubuntu 26.04 amd64
builder from a digest-pinned official Ubuntu image and explicit signed snapshot
repositories. It requires `--base-image`, `--snapshot`, `--ca-bundle`, and a
new `--work` directory; it retains the build log and package, index, and
download hashes there. It also downloads and reconciles snapshot archives for
every installed package, including packages already in the base image; their
hashes are retained in the work directory and the archives in the image. This
does not prove that the base image's installed files came from those archives.
The report includes the reconciliation script's hash; the original and staged
script, recipe, and CA are rechecked before it is written. Builds disable the
container cache. `--environment-timeout` optionally sets the environment-build
deadline in seconds (1-7200; default 1200); the OTP coordinator forwards it
and allows 600 seconds more for evidence inspection. The bootstrap CA
is mounted during provisioning rather than copied into an image layer; a
copy remains in the private work directory. This prepares an environment only:
it does not build the project, prove independent provenance, produce a complete
inventory, or perform an audit.

`scripts/build_native_otp.escript` accepts the same environment options plus
`--otp-source` and `--project-dir`, and creates a new work directory. It
captures and rechecks a clean project source snapshot, verifies the OTP archive
against that checkout's `config/tooling.lock`, prepares its own builder environment, and
builds OTP twice in separate network-disabled containers. It compares normalized
installation archives and retains build logs and configure logs. Its report is
toolchain-only: it does not build the project release or establish complete
independent provenance or an audit. Build logs are retained even when a command
times out or exceeds its output limit.
To reuse a previously prepared environment, pass its work directory as
`--reuse-environment`; the base image, snapshot and CA options must still match.
The environment-build timeout option cannot be used with reuse.
The coordinator checks the image platform and retained evidence against the
local image, copies and rechecks the evidence, and never pulls the image.
Each build runs in a separate network-disabled container with its own writable
layer and output directory. Reusing an image is not independent provenance.
With `--elixir-dir`, it also verifies a clean Elixir checkout against the
project's locked source repository and revision, then builds Elixir twice with
the corresponding OTP installations and compares normalized archives.
Adding `--hex-dir` requires `--elixir-dir` and verifies the Hex checkout against
the project's source lock. It builds Hex in two separate network-disabled
containers using the corresponding OTP and Elixir outputs. It compares archive
entry paths, contents and executable bits rather than ZIP bytes, validates the
Hex application version against the lock, and retains both archives and the
comparison report. This comparison is not complete Hex component attribution,
project build provenance, an inventory, or an audit.

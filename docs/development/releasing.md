# Releases and dependency updates

F2 has not been accepted and no release tag or GitHub release has been
created. The release workflow deliberately fails closed while the dependency
inventory is incomplete or the audit has unresolved findings.

## Reviewing dependency update proposals

Dependabot monitors pinned GitHub Actions only. A scheduled or manually
dispatched workflow checks public OTP and Hex metadata and proposes one stable
update identity at a time. It uses the repository token to create a branch and
pull request; it does not write to protected `main`, merge a proposal, enable
auto-merge, or use a personal access token.

Review the proposed version and the complete lock diff, including both
`rebar.lock` and `config/tooling.lock`. An update is acceptable only after
the normal resolver has regenerated exact versions and checksums, both default
and test profiles resolve, and the reconciled inventory checks pass. A package
listed only in the supplemental tooling lock is still an update dependency;
do not treat the currently empty root lock as a complete package list.

Repository settings may require a maintainer to approve the first workflow run
for a pull request created with the repository token. If its checks are
awaiting approval, a maintainer must approve those checks and wait for required
checks to pass before manually merging under the protected-branch rules. The
automation never bypasses that approval, branch protection, or review process.

The update checker includes packages pinned only in `config/tooling.lock` when
checking public Hex metadata; it merges those exact package identities with
the root Rebar lock and rejects conflicting versions across locks. It does not
yet regenerate the complete OTP source/application lock or every supplemental
package lock. OTP/tooling-lock proposals are not ready for acceptance until
that gap is closed and the regenerated inventories match the exact runtime
and source artifacts. T055 remains open. Network, metadata,
repository-permission, resolver, and inventory failures must remain visible;
they are not “no updates available.” A rejected or superseded proposal may be
recreated by a later run after its stable branch identity is no longer open.

The audit uses the pinned native OTP OSV v1 provider over the reconciled
CycloneDX inventory. Unsupported identities, provider/network failures, and
findings fail closed; there are no advisory suppressions or applicability
exceptions. T010 still has unresolved Ubuntu glibc findings. Do not update or
remove a pin to make the report appear clean without an authoritative fixed
version and corresponding inventory evidence.

## Release version and first tag

Use full SemVer tags of the form `vMAJOR.MINOR.PATCH`. During 0.x, each
released increment advances the minor version. The application and relx
metadata already say `0.1.0`; this does not mean that `v0.1.0` has been tagged
or published. The first release is `v0.1.0`, covering the accepted F1 and F2
revision on protected `main`.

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

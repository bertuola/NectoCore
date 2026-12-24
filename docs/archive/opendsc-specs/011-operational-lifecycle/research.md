# F11 Research Decisions

**Date:** 2026-11-12
**Runtime baseline:** Erlang/OTP 29.1.2, Diameter 2.7.2, rebar3 3.28.0.

## R1. systemd readiness and watchdog integration

**Decision:** Use the Erlang `systemd` package for `READY=1`, `STOPPING=1`,
watchdog notifications, and status text. Pin an exact Hex version and add an
OTP 29.1.2 smoke test before relying on it in releases. Call readiness
explicitly only after the committed configuration is confirmed and the local
Diameter service and listeners are operational; do not use a supervisor child
that reports ready merely because it started. Send `STOPPING=1` from
`opendsc_app:prep_stop/1`. Configure the unit with `Type=notify`,
`NotifyAccess=main`, `WatchdogSec`, and `TimeoutStopSec` greater than the full
drain, DPA, and teardown budgets.

**Rationale:** The Hex package exposes the required notify and watchdog APIs.
Its latest Hex release is older than the pinned runtime and its CI does not
verify OTP 29, so the pinned-runtime smoke test is a release gate. The package
also has optional logger integration; F11 must not enable it or allow it to
replace OpenDSC's JSON logger configuration. Continue watchdog heartbeats
during a progressing graceful stop so systemd does not kill a healthy drain.

**Alternatives considered:** The package's `ready/0` supervisor child is too
early for readiness gating. An in-tree `NOTIFY_SOCKET` adapter avoids a
dependency but is not selected unless the exact pinned package fails its
compatibility or logging test.

**Sources:** [systemd package](https://hex.pm/packages/systemd),
[package repository](https://github.com/hauleth/erlang-systemd),
[systemd.service(5)](https://www.freedesktop.org/software/systemd/man/latest/systemd.service.html).

## R2. OTP priority messages for shutdown control

**Decision:** Use OTP 28+ priority messages only for low-volume, idempotent
lifecycle control sent to a receiver that explicitly opts in with a priority
alias. Do not send Diameter traffic or request data as priority messages.
Keep monotonic drain deadlines and bounded teardown as the correctness
mechanism; priority affects queue position but cannot preempt a callback that
is already running.

**Rationale:** EEP 76 requires both a receiver-created `erlang:alias([priority])`
and sends using that alias with the `priority` option. Ordinary calls or
signals are not upgraded automatically. Priority messages can overtake
ordinary messages, so shutdown handling must not assume all earlier ordinary
work has completed. The targeted path must be tested under a deliberately
busy mailbox.

**Alternatives considered:** Prioritizing all service or peer messages is
unnecessary and risks unbounded priority traffic. A dedicated lifecycle
control message plus a fixed deadline is easier to reason about.

**Source:** [OTP process messages reference, OTP 29.1.2](https://www.erlang.org/doc/system/ref_man_processes.html#priority-messages).

## R3. Diameter disconnect and shutdown ordering

**Decision:** Quiesce admissions and new application requests, drain existing
requests to their terminal deadline, answer any remaining requests with 3002,
then remove peer transports and wait for cause-2 DPR/DPA teardown. Configure
the existing `disconnect_cb` at transport creation to return cause 2 and the
bounded DPA timeout. Join terminal observations before reporting shutdown
complete.

**Rationale:** OTP's public `diameter:remove_transport/2` terminates the
matching transport and delegates DPR behavior to that transport's
`disconnect_cb`. The callback is selected for an open connection; a connection
not yet open can terminate without DPR. Removal itself is asynchronous, so a
successful return is not proof that every peer has completed teardown.
After a peer returns DPA, OTP terminates the transport; sending DPR before
draining therefore cannot guarantee that an in-flight answer can still arrive.
Drain-before-removal aligns with Constitution Principle XVIII and preserves
the acceptance guarantee for answers completed before the deadline.

**Alternatives considered:** Sending DPR and removing transports before the
drain relies on peer-specific delay of DPA and can close a connection before
an application answer arrives. Globally stopping the Diameter service loses
the per-peer lifecycle/terminal join and is not the selected path.

**Sources:** [OTP Diameter API, OTP 29.1.2](https://www.erlang.org/doc/apps/diameter/diameter.html),
[F10 R1/R2](../010-runtime-configuration/research.md),
[F1 lifecycle event definitions](../../docs/operations/log-events.md).

## R4. Consistent backup and safe restore

**Decision:** Provide a release-local Elixir CLI for backup and restore, over
documented Erlang core APIs. Keep archive creation, encryption, validation, and
restore operations in the Erlang core; the core must not depend on Elixir.
Use a versioned authenticated-encryption container around an uncompressed
USTAR/PAX archive plus a manifest. Preserve regular-file mode bits in the
manifest and archive; restore ownership to the configured service account,
reject special files and unsafe paths, and do not restore runtime state.
Encrypt in 1 MiB chunks with OTP `crypto` AES-256-GCM. The operator key file
contains exactly 32 cryptographically random bytes; generate a fresh 32-byte
data key and 96-bit random wrapping nonce per archive, and wrap the data key
with AES-256-GCM under the operator key. Derive each data-chunk nonce from a
32-bit random per-archive prefix and a 64-bit monotonically increasing chunk
index. Authenticate the container header, chunk index and final-chunk marker
as associated data. Verify all tags and the manifest before extraction.

The credential is supplied from an operator-managed key file owned by the
service account with mode `0600`. The output directory must be service-account
owned with mode `0700`, outside release and repository roots; the published
artifact has mode `0600`. Reject unsafe destinations before creating staging
files.

The Elixir CLI runs as the service account. For online snapshots it uses
authenticated Erlang distribution RPC bound to loopback and the service
account's standard cookie file; the RPC accepts a key-file path, not key
contents, and the Erlang core opens and validates that file locally. Offline
backup and stopped-node restore invoke the packaged Erlang API in the CLI's
local BEAM runtime. Package the exact pinned Elixir 1.20.x runtime and CLI with
the release.

Live backup calls an F10-owned snapshot operation: it waits up to 30 seconds
for pending active configuration/history writes, then pins one durable
generation while backup files are captured. If the wait expires, no final
artifact is published. The 30-second ceiling is fixed and is not an operator
setting. Offline backup reads durable state only. Restore
validates and stages the full set before publication; a durable restore
journal and retained prior files allow rollback after an error. Startup stays
not-ready if an interrupted restore journal needs recovery.

**Archive bound decision:** The supported source inventory is fixed at one
bootstrap file (1 MiB), one current operational document (4 MiB), up to ten
retained version documents (4 MiB each), one last-known-good document (4 MiB),
and up to twelve external certificate/key files (1 MiB each). More than ten
retained versions or twelve external files is unsupported for backup and must
fail before publication. This gives a 61 MiB source ceiling; a 1 MiB plaintext
allowance covers the manifest and bounded USTAR/PAX metadata, leaving the
maximum plaintext archive at 64 MiB. With 1 MiB chunks this is at most 64
AES-GCM chunk invocations. The encrypted artifact limit is 65 MiB, which
covers the 64 MiB plaintext, at most 64 sixteen-byte tags, the wrapped-key
header and bounded framing. A maximum of 25 source files and 32 USTAR/PAX members is supported, allowing
the 25 files, manifest, and bounded directory entries.

These are supported-input limits, not estimates of current deployment size:
capture must check every source before reading it and reject larger or
excess-count sources without creating a final artifact. At 64 invocations and
64 MiB total plaintext, GCM key use is far below the selected 96-bit-nonce,
unique-index construction's protocol limits. T021b boundary tests cover each
per-source limit, source/member count, plaintext aggregate, chunk count and
encrypted artifact ceiling; T024 must enforce them.

**Rationale:** OTP 29.1.2 provides `erl_tar` mode metadata, bounded extraction
with `{max_size, N}`, `crypto:crypto_one_time_aead/6,7`, and cryptographic
random bytes. One-shot AEAD over a whole archive would require unbounded
memory, so independent authenticated chunks avoid that limit. The tar is
staged in a private temporary directory; the final encrypted artifact is
written to a same-filesystem temporary path, synced, and renamed only after
all chunks are complete. Directory-sync durability is not claimed beyond the
public API evidence; backup success means the complete encrypted file was
published and verified.

**Security constraints:** Never extract before authentication succeeds. Reject
absolute or escaping paths, symlink/hardlink members, setuid/setgid bits and
unexpected file types; validate against the explicit backup allowlist. Record
the identity and metadata of bootstrap and external certificate/key sources
before capture and verify them again after capture; abort without publishing
if any source changed. Do not log credential contents or include them in
argv/environment. Clean temporary plaintext and encrypted staging files on
every normal error path.

**Alternatives considered:** A whole-archive one-shot AEAD operation has
unbounded memory cost. Shelling out to an external archive/encryption utility
adds a host dependency and was not selected. Restoring arbitrary uid/gid or
device metadata would exceed F11's permission-preservation requirement.

**Sources:** [OTP `erl_tar`, OTP 29.1.2](https://www.erlang.org/doc/apps/stdlib/erl_tar.html),
[OTP `file`, OTP 29.1.2](https://www.erlang.org/doc/apps/kernel/file.html),
[OTP `crypto`, OTP 29.1.2](https://www.erlang.org/doc/apps/crypto/crypto.html).

## R5. F10 configuration ownership and snapshot boundary

**Decision:** F11 must use a documented F10 configuration-manager backup
boundary to wait for durability and capture one generation. It must not read
the manager's private ETS table or copy a moving primary/history set without
coordination. Bootstrap and external key/certificate files are separately
validated for stable identity and metadata while the snapshot is staged.

The lifecycle drain duration is not F10 operational JSON: `drain_timeout_ms`
is a cold bootstrap application setting, validated at startup and consumed by
the service shutdown path. Its default is 30000 ms and its range is
1000..300000 ms.

**Rationale:** F10 owns operational configuration, history, persistence retry,
and last-known-good state. A live backup that only polls status and then reads
files can race a subsequent apply or history prune. A manager-owned snapshot
operation preserves the single-writer boundary and makes the 30-second
timeout testable.

**Dependency:** T020 tests the snapshot contract and T023 adds the
F10-owned operation before backup-set implementation. F10 acceptance remains
an external gate for F11 acceptance; adding the snapshot operation in F11 does
not claim F10 is accepted.

## R6. Release upgrade and rollback

**Decision:** Build with `rebar3 release`; install each release into an
immutable versioned directory and activate it through one stable `current`
path. Before upgrade, create a verified backup. Stop, switch to the new
release, migrate the configuration schema, start, and verify readiness.
Rollback stops the new node, switches to the previous release, restores the
pre-upgrade configuration backup, and verifies the prior release/configuration
before reporting success. Hot code upgrade remains out of scope.

**Rationale:** Side-by-side releases retain the exact prior executable while
configuration restore prevents an older schema from being paired with a
newer migrated configuration. The procedure is operator-driven and testable
in the independent interoperability lab.

**Sources:** [Project plan §9.11](../../docs/project-plan.md#911-operational-lifecycle),
[release guide](../../docs/development/releasing.md).

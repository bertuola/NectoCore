# F11 Operational Contracts

This contract defines local Erlang, systemd, backup/restore, and release
operator interfaces. F11 adds no HTTP endpoint; F15 owns the HTTP management
surface.

## Core lifecycle status

The public Erlang API exposes one local status call:

```erlang
opendsc:status() ->
    {ok, #{
        liveness := alive,
        readiness := ready | not_ready,
        phase := starting | ready | stopping | stopped,
        reasons := [bounded_reason()]
    }} | {error, not_started}.
```

`ready` requires a committed, confirmed operational configuration and all
required local Diameter services/listeners. Remote peer reachability is not a
readiness condition. Readiness becomes `not_ready` before shutdown quiesces
admissions. Reasons are bounded atoms/codes, never paths, secrets, or
application payloads. An HTTP representation is deferred to F15.

Liveness means the lifecycle owner can answer the call and the OTP application
is not in fatal shutdown. A caller that cannot reach the node has no liveness
response; the API does not claim to diagnose a stopped VM.

## systemd unit and notification contract

The Linux unit uses `Type=notify`, `NotifyAccess=main`, a `WatchdogSec` value,
and a `TimeoutStopSec` greater than the configured request drain plus the
existing bounded DPA and teardown budgets.

`drain_timeout_ms` is a cold bootstrap application setting with default
`30000` and valid range `1000..300000`; it is not mutable F10 operational JSON.
The startup validator rejects invalid values before the service starts.
The live-backup persistence wait is a separate fixed maximum of 30 seconds; it
is not operator-configurable.

| Notification | When sent | Contract |
|---|---|---|
| `STATUS=Starting` | Application startup begins | No readiness claim |
| `READY=1` | Configuration is committed/confirmed and required local services/listeners are up | Never wait for remote peers |
| `WATCHDOG=1` | Periodically while liveness is healthy and shutdown progress is being made | A missing heartbeat triggers systemd recovery |
| `STOPPING=1` | At entry to `opendsc_app:prep_stop/1` | Readiness immediately becomes false |

Use the Erlang `systemd` notification library, with explicit ready/stopping
calls at the lifecycle boundaries; do not use an automatically-ready child.
The watchdog health check is tied to lifecycle-owner and essential-child
health, not merely a timer process. Its heartbeat continues during a
progressing graceful stop.

## Shutdown contract

`prep_stop/1` performs one bounded, idempotent shutdown transaction:

1. Notify systemd `STOPPING=1`, mark readiness false, and fence new
   connections and application requests.
2. Drain in-flight requests until the monotonic configured deadline. Each
   public `diameter:call/4` attempt is capped at the remaining time.
3. Answer requests still pending at the deadline with
   `DIAMETER_UNABLE_TO_DELIVER` (3002); preserve answers already delivered.
4. Remove owned listener/peer transports using the configured OTP
   `disconnect_cb`, which sends cause-2 DPR to every open connected peer.
5. Join peer terminal/DPA observations within the existing per-peer bound,
   report the bounded drain outcome, then permit application teardown.

Transport removal is not treated as terminal completion. Connections not yet
open may terminate without DPR and must not be logged as having received one.
The existing peer-context event for a sent DPR is the evidence for
`node.peer_disconnect_sent`. The drain deadline does not extend when stop is
called repeatedly.

OTP 28+ priority messages may be used for a small idempotent control message
to a priority-alias receiver. They do not replace the deadline, preempt a
running callback, or carry request data.

## Backup and restore commands

Install the Elixir backup CLI executable in each release's `bin` directory.
The CLI invokes documented Erlang core APIs and supports:

```text
opendsc-backup create --mode online|offline --output PATH --key-file PATH
opendsc-backup restore --input PATH --key-file PATH
opendsc-backup verify --input PATH --key-file PATH
```

For online backup, the CLI requires `--node NAME@127.0.0.1` (or another
literal IPv4 loopback address) and runs as the service account. It uses
authenticated Erlang distribution RPC to request the F10 snapshot and binds
its own distribution listener to `127.0.0.1`. It uses the service account's
standard cookie file, never accepts the cookie in argv or environment, and
passes only the key-file path; the core opens and validates the key file on
the service node. Offline backup and stopped-node restore invoke the packaged
Erlang core API in the CLI's local BEAM runtime. Archive processing and
snapshot ownership remain in Erlang, and the Erlang application has no Elixir
dependency.

The CLI is built with the exact Elixir 1.20.5 OTP 29 toolchain as an escript
with Elixir embedded, then copied into the release `bin` directory by the
Linux release build hook. Its optional `--bootstrap-file`, `--diameter-file`,
`--config-state-dir`, `--release-root`, and repeatable
`--external ARCHIVE_PATH=LOCAL_PATH` options support explicit local
configuration and external-file mappings. The key contents are never read by
the CLI.

The key file is operator-managed, contains exactly 32 cryptographically
random bytes, and is owned by the service account with mode `0600`; its
contents never appear in argv, environment, logs, or events. The output
directory is owned by the service account with mode `0700`, outside release
and repository roots, and the published artifact has mode `0600`. Online
backup asks the F10 manager for one durable snapshot generation,
waiting at most 30 seconds for pending active configuration/history writes.
Offline backup includes only durable state. Both include operational
configuration, retained history, last-known-good, bootstrap configuration,
and configured certificate/key material; no runtime peer/session/transaction
state is included.

The encrypted artifact uses 1 MiB AES-256-GCM chunks, a fresh per-archive
32-byte data key wrapped with AES-256-GCM under the key file, unique nonces,
and authenticated header/chunk-index/final-marker metadata. Fixed supported
source bounds are 1 MiB for bootstrap configuration, 4 MiB for the current
operational document, 4 MiB for each of at most 10 retained versions, 4 MiB
for last-known-good, and 1 MiB for each of at most 12 external certificate/key
files. At most 25 source files and 32 USTAR/PAX members (including the
manifest and bounded directory entries) are supported. The plaintext USTAR/PAX
archive is limited to 64 MiB (including manifest and member metadata), the
encrypted artifact to 65 MiB, and the archive to 64 chunks. Exceeding any
per-source, count, plaintext, chunk, or artifact limit fails before publishing
the artifact.

The manifest
contains only normalized relative
paths, file modes, sizes, digests, configuration/schema version and release
version. The format has fixed finite per-source size bounds, including
external certificates and keys, plus aggregate archive-byte and chunk-count
limits. The 64-chunk ceiling keeps per-archive AES-GCM use well below the
selected construction's limits. Restore authenticates and validates the whole archive
before extraction, stages files privately, rejects unsafe members, and
preserves per-file mode bits while assigning ownership to the configured
service account. Restore runs only while the application is stopped. Bootstrap and
external certificate/key source identity and metadata are checked before and
after capture; any change fails without publishing an artifact. A restore
journal and previous-file set make partial publication recoverable; unresolved
journal state prevents readiness.

No artifact is reported as created before the final encrypted archive is
complete and published. Wrong credentials, incomplete/tampered archives,
unsupported schemas, missing required files, path escape, permissions errors,
and staging/publication failures are visible failures. Temporary plaintext
and staged files are private and removed on normal failure paths.

## Upgrade and rollback

Build an immutable release with `rebar3 release`, install it in a
version-specific directory, and keep the active release behind a stable
`current` path used by systemd. Upgrade is:

1. Create and verify a pre-upgrade backup.
2. Stop the service and install the new release side-by-side.
3. Switch the active path, migrate the supported configuration schema, and
   start the service.
4. Report success only after `READY=1` and the readiness API agree.

Rollback is:

1. Stop the service and switch the active path to the previous version.
2. Restore the verified pre-upgrade configuration/bootstrap/key backup.
3. Start the previous release and verify readiness and the exact pre-upgrade
   release/configuration identity.

Failures remain visible and do not claim upgrade or rollback success. The
procedure is operator-driven and tested against local synthetic Diameter
peers; external interoperability is optional evidence. OTP hot code upgrade is a stretch goal, not an F11 contract.

## Required structured events

F11 adds `node.starting`, `node.ready`, `node.shutdown_started`,
`node.peer_disconnect_sent`, `node.drain_completed`, `node.backup_created`,
`node.restore_completed`, `node.upgrade_started`, `node.upgrade_completed`,
and `node.rollback_performed`. Values are from bounded enums/counts and
version identifiers. No event contains secrets or application payloads.
F11 adds no alarms.

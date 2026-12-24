# Implementation Plan: F5 Alarm Management

**Branch**: `main` | **Date**: 2026-11-07 | **Spec**: [spec.md](spec.md)

## Summary

Implement a supervised alarm manager with a forwarding SASL handler and
code-owned alarm definitions. Integrate configured peer and route state,
capabilities and duplicate rejection, and os_mon. Preserve alarm history and
acknowledgement during manager restart. Persist bounded transition history
across node and system restarts without restoring active state or
acknowledgements.

The user approved one standard SASL marker set/clear per OpenDSC occurrence
and private `gen_event` updates for later changes. Retain the OTP default
handler and unrelated alarms; the supervised store is authoritative for
severity and details. Do not wire the subsystem into the application until
the lifecycle risk tests in T005 pass on pinned Linux OTP. Existing Windows
results are retained as historical compatibility evidence.
The user reserved SASL identity tuples beginning with `opendsc_alarm` for F5;
violation detection and preservation of unrelated identities remain mandatory
risk gates. OTP cannot guarantee preservation of a concurrently injected
same-identity entry from a namespace-violating producer.

The Linux application wiring and T025 persistence acceptance passed locally on
pinned OTP 29.1.2 on 2026-11-13. T035 also verified packaged application
startup with the bundled persistent sampler installer and authenticated
sampler request; see the [acceptance record](quickstart.md). These local checks
do not establish production deployment, hosted or release acceptance. The
production supervisor fails closed before creating F5 children when history,
lock or sampler prerequisites are missing or unsafe.

## Technical Context

Erlang/OTP 29, rebar3, EUnit and Common Test; volatile active state and
OTP-only persistent history. Linux is the only supported deployment target;
Windows deployment and acceptance are not required. See the
[platform policy](../../docs/installation.md#supported-platform-policy).
The existing Erlang core owns the API and Logger pipeline. No new
Erlang/rebar dependency or remote management surface is intended. Linux F5
does require the approved runtime tools and service prerequisites: GNU
coreutils `timeout` and `head`, util-linux `flock`, `/bin/sh`, systemd user
manager/bus and cgroup v2 with the validated service settings.

Persistent history has independent configurable memory and disk limits,
defaulting to 1,000 and 100,000 entries, with the disk limit at least as large
as the memory limit and oldest-first eviction in each. Design and test a
versioned, privacy-safe format, bounded streaming load and compaction, durable
writes and their ordering relative to transition logs, startup recovery and
non-crashing diagnostics for inaccessible or damaged data. Require an explicit
absolute history-file path outside the release in an operator-provisioned
private writable directory; mutable history must not be treated as an immutable
release-root artifact. If writes fail after startup, continue live alarm
transitions and structured logging, report non-durability, bound pending
writes and retry without silently dropping gaps. Persist acknowledgement
events and managed-object identity, but omit operator identity and
acknowledgement state from durable records and query results. Never restore
live acknowledgements or disclose sensitive fields in logs.
Production persistence is Linux-only; existing Windows compatibility returns an explicit
unsupported-platform error rather than claim comparable durability or privacy.
On Windows, start the application with F5 explicitly disabled and emit a
clear diagnostic. Do not start any F5 handler, timer or environmental policy,
or silently substitute volatile history. This is retained compatibility
behavior, not a Windows deployment or F5 acceptance requirement.

Add a separate in-node persistent-history query with exact field filters,
inclusive-start/exclusive-end UTC ranges, bounded pages and deterministic
sequence cursors. Keep `history(N)` unchanged; diagnose unavailable or
retention-invalidated queries explicitly. Read history with bounded memory.
After recovery, report the current retained-history incompleteness indicator
on every page regardless of filters. Return at most 1,000 ascending inclusive
gap ranges and flag truncation explicitly; gaps preceding the oldest retained
transition expire with compaction, and a checkpoint-only file retains no gaps.

The history owner serializes transition sequence assignment and writes. Use
a versioned, length-bounded, integrity-checked record format with explicit
transition and gap records, not executable Erlang terms from an untrusted
file. Validate every record during a streaming startup scan; a truncated,
malformed, checksum-invalid or unreadable file is left intact and produces a
safe degraded-state diagnostic. Maintain at most the configured in-memory
history window during the scan. Use a uniquely named private temporary file
in the same directory for bounded streaming compaction, sync it, atomically
rename it and sync the directory before treating compaction as durable.
Use durable per-transition writes and sync before emitting its structured
transition event when storage is healthy. A write failure does not suppress
the transition event or live state: diagnose non-durability and retain a
bounded oldest-first retry queue no larger than the in-memory history limit.
Overflow is diagnosed and recorded as a gap when storage recovers. Recovery
must detect and avoid duplicating a write whose sync result was uncertain,
preserve sequence order, and persist the gap before later records. A crash
during an outage can lose pending transitions and their unpersisted gap; do
not claim otherwise.
One separately tracked in-flight operation may precede the bounded waiting
queue; it must be reconciled before any queued gap or later transition. The
waiting queue evicts its oldest entries and tracks a bounded missing-count
prefix; the in-flight operation remains separately bounded to one.

Require a private operator-provisioned parent directory and regular history
files, deny symlink-based redirection into the release, and create private
files without a world-readable intermediate state. Check effective Linux
permissions and ownership before accessing records. Invalid path or privacy
configuration fails explicitly; corrupt or unreadable existing data must
instead leave the process running in diagnosed degraded mode. Unsupported
platforms are rejected explicitly. Persist only bounded, validated
allowlisted fields, excluding operator and acknowledgement state, with no
raw subscriber data or unbounded text. Cursor validation binds the query
criteria and sequence to a storage incarnation; report evicted cursors and
unavailable/degraded history explicitly.
The history directory must be owned by the process effective UID with mode
0700; an existing history file must have the same owner, mode 0600 and one
link. Reject unavailable effective-UID information. Path ancestors must be
owned by root or the effective UID and must not be writable by other users,
except for sticky directories such as `/tmp`. Linux mountinfo must reject
history paths backed by the release tree, including bind mounts, and ambiguous
or unavailable topology must fail closed. The operator must ensure that no
other process using OpenDSC's OS identity mutates the private history
directory, and that privileged mount topology stays fixed while running.
OTP cannot enforce those preconditions; path and installation safety is only
claimed within them, not against same-UID or privileged mutation.

Do not perform potentially blocking disk I/O in the live alarm state owner.
The isolated production supervisor rejects absent or invalid persistent
history configuration before starting any F5 child. A test-only supervisor
entry point retains the volatile fixture used for marker lifecycle tests;
it is not available in production builds. The isolated production supervisor
also derives protected roots from the code server rather than trusting its
caller: a bundled application is covered by the OTP/release root, while a
development application outside that root must have a recognizable project
root, which is independently protected. Reject unverified or dot-dot paths.
Each root is checked through the existing symlink and mountinfo validator;
the original directory-ownership and fixed-mount preconditions still apply.
Application bootstrap must use the derived values before F5 wiring.
Serialize disk work in a monitored worker with a bounded response timeout.
The isolated owner integration uses a capacity-scaled I/O deadline of at least
60 seconds and at most 300 seconds, and a one-second per-transition
logging deadline: if synchronization has not completed by then it diagnoses
non-durability and logs once. The maximum-capacity streaming fixture and a
reproducible ext4 fsync-contention profile passed locally on pinned WSL; see
the T041/T042 records in [quickstart.md](quickstart.md). This profile is not
physical-storage or production-hardware qualification.
On timeout, mark history degraded, emit the pending transition log and
continue live processing without claiming durability. Do not start a
replacement writer until the old worker has exited and closed its descriptors.
The worker claims a node-local registered name before opening storage, so a
restarted state owner receives `history_writer_busy` rather than overlapping
an earlier worker still blocked in I/O. The owner must diagnose and retry
that condition; the name is released when the old worker exits. A separate
monitor requests termination of the worker when its owner dies, including
while the worker is waiting inside an injected blocking operation. A new
owner must still wait for worker exit; no guarantee is made about interrupting
an indefinitely blocked kernel operation.
Before retrying an uncertain append, validate the file and reconcile its
sequence and exact encoded content against the bounded pending queue; never
blindly append a duplicate or overwrite unrelated/corrupt bytes. A damaged
file after a crash remains intact and diagnosed. All pending records and
outage bookkeeping remain bounded. After validating an existing stream on
open, synchronize it before exposing history or accepting writes, including
after a state-owner restart that cannot retain its prior in-flight state.
If that sync fails, close the file, report unavailability and retry without
altering the preserved history.

The approved recovery policy is at-least-once logging: assign each new
transition a random 128-bit ID before enqueueing or logging, persist it in a
versioned transition record, and include it in the initial and replayed
events. New readers accept legacy records and derive their replay ID from
storage incarnation and sequence; legacy pre-ID logs cannot be deduplicated.
Replay recovered retained transitions through a bounded streaming path that
does not block the state owner, and explicitly diagnose replay failures.
Replay events identify themselves and leave acknowledgement state unavailable
rather than guessing it. Duplicate logs can occur around a crash; transitions
lost before persistence or evicted before replay cannot be recovered.
For replay, require the F4 default `logger_std_h` standard-output destination
and formatter/safety configuration. Because OTP Logger's overload path may
drop an event while returning `ok`, the replay worker applies the same
normalization, safety filter and JSON formatter, then synchronously submits
each line to the same `user` standard-output device. An output error is
diagnosed and the same record is retried without advancing. This acknowledges
the OTP standard-output write, not persistence or acceptance by journald;
host-managed journald remains responsible for its own transport and retention.
Replay holds one validated snapshot and one record at a time, and yields
between records while the writer performs history I/O. Before capacity
compaction replaces history, it closes any still-active replay snapshot and
starts a new snapshot of retained records. A writer restart or compaction may
replay the same retained records again.

The planned schema is version 1: a fixed magic/version header and a
16-byte storage-incarnation identifier, followed by
length-prefixed UTF-8 JSON records with a SHA-256 integrity digest; reject
unknown versions and records over 65,536 bytes before allocating their
payload. The digest detects accidental corruption but does not authenticate
the file against a party that can modify it. Decode only known JSON field names and allowlisted values and
never create atoms from file input. Record the ordered sequence number,
transition kind and allowlisted alarm fields; a gap record contains only the
missing inclusive sequence interval. The history limit counts transition
records, not gap markers; coalesce adjacent gaps and remove gaps older than
the retained history boundary. To enforce the limit before appending, compact
the oldest transition when full and retain the newest `limit - 1` entries.
For replacement, validate the original and the private temporary copy, sync
the copy, create a same-directory hardlink backup of the original and sync the
directory before atomic rename. Sync the directory after rename before removing
the backup; sync again after removal. If the post-rename sync is uncertain,
preserve the backup and diagnose the uncertain result. On restart, recognize
and safely reconcile interrupted backups before accepting writes; never
silently overwrite either version. These steps assume the approved exclusive
directory and fixed mount preconditions.
When compaction retains no transition, write a sequence checkpoint so a crash
before the next append cannot reuse an evicted sequence. Preserve the
incarnation across compaction; a newly initialized file receives a new one.
`alarm_history_disk_limit` is an integer from 1 through 1,000,000 inclusive,
default 100,000, and must be at least `alarm_history_limit`. If an existing
file exceeds a newly lowered limit, perform validated oldest-first compaction
before accepting new durable writes, while loading only the bounded newest
memory window.
Represent stored and reloaded node names as binaries, preserving historical
names even when they differ from the current node. Filters normalize either
atom or binary node names without creating atoms from input.
Historical metadata is stored explicitly and checked against the version-one
definitions; future definition changes require a version-aware decoder or
migration rather than silently rewriting past event meanings.

## Constitution Check

Principles IX and X require the model and catalogues; XI requires test-first,
coverage and error-path tests; XII requires docs, generated catalogues, ADR,
README and changelog; XIII requires refinement before implementation. Preserve
privacy and journald requirements in XVI and existing F1/F3/F4 contracts.

**Environmental hysteresis:** native os_mon uses the same raise/clear threshold.
The user resolved the contradiction by choosing lower measured clear
thresholds: 60% memory and 70% disk by default, configurable and strictly
below the respective effective raise threshold. See [research](research.md).
The F5 store routes completed samples through the SASL event manager before
applying them. Earlier native sets therefore reach the owner first and
invalidate the sample; an unavailable mirror instead retains the alarm,
diagnoses the failure and retries. When marker reconciliation succeeds after
handler loss, active environmental conditions are resampled. After owner
restart, the adapter also replays native alarms still present in SASL after
orphan-marker cleanup. The memory path discovers a high condition absent from
SASL: on the pinned runtime, the exact watermark and fresh helper sample are
serialized inside a `memsup` system-state callback that leaves state unchanged.
A single flight survives a caller timeout until the monitor answers or exits,
bounding queued requests; an expired queued request performs no sample. Native
events and newer measured clears invalidate stale results. A clear sample also
checks that the current watermark still exceeds the configured clear threshold.
The authenticated disk sampler discovers high mounts absent from native SASL
markers and reconstructs per-mount alarms during reconciliation; focused
pinned-WSL tests cover reconstruction, retries and stale-snapshot rejection.
T025's persistent sampler service/system-restart, slow-storage and Linux
fault/privacy checks passed locally on pinned OTP 29.1.2. T035 additionally
verified local packaged-release application startup with the bundled per-user
sampler installer and authenticated sampler request; see the
[acceptance record](quickstart.md). These checks do not establish production
deployment, system-wide service installation, startup before a user's systemd
manager is active, hosted acceptance or production/release acceptance.
The user approved GNU coreutils `timeout` as a Linux runtime dependency for a
separate fresh disk command. The resulting command path validates the packaged
runtime, retains one owned in-flight command across caller or alarm-owner
death, diagnoses timeouts and command failures, and prevents retries from
overlapping a command that has not exited; the Linux local acceptance evidence
is recorded under T025/T035 in [quickstart.md](quickstart.md). It does not
claim bounded termination during an uninterruptible kernel wait.
The user approved investigation of util-linux `flock` and the operator
precondition that the private history directory and its permanent
`.opendsc-disk-sample.lock` inode remain unchanged across restarts. Before
moving the directory or replacing the lock file, the operator must verify
that all old samplers have exited. A prototype uses this lock around the
GNU timeout and direct df command; lock preparation validates the private
directory, rejects insecure files and never removes the permanent file.
Those prototype probes did not establish packaging, executable and filesystem
assumptions or full acceptance at that checkpoint. T025/T035 later verified
the packaged Linux path and local persistence, service/system-restart,
slow-storage and fault/privacy acceptance; production deployment, hosted and
release acceptance remain open.
The approved production sampler is an operator-provisioned persistent systemd
user service with private authenticated local IPC. It must already be
independently supervised before OpenDSC starts, own every subprocess in its
cgroup, and fail closed when unavailable. The production client now uses
bounded requests and output, peer authentication, service/cgroup identity and
runtime checks for `KillMode=control-group`, `Restart=on-failure`, and a
250 ms stop timeout. Its launcher and installer are included in Linux
releases. The earlier installer smoke test did not install a persistent unit;
T025 subsequently passed local persistence, service/system-restart,
slow-storage and Linux fault/privacy acceptance, and T035 verified packaged
application startup and authenticated sampler integration. These local
acceptance results do not establish production deployment, hosted or release
acceptance. The application supervisor adds F5 on Linux and does not add F5
children on Windows. GNU head, timeout and flock remain runtime dependencies.
Never claim bounded termination during an uninterruptible kernel wait.

**Engineering gate:** prove marker ownership, notification shapes, existing os_mon
state/recovery and hysteresis on the pinned version. Reconcile restart and
state ownership before claiming no-loss behavior. Any contradiction with the
approved semantics must be surfaced, not silently weakened.

## Project Structure

The application entry, configuration and supervisor remain at the root of
`src/`. Alarm management lives in `src/alarms/`, with disk sampling in
`src/alarms/disk/` and persistent history in `src/alarms/history/`; structured
logging lives in `src/logging/`. `test/` contains unit and loopback suites;
`docs/` holds generated catalogue, operator and architecture guidance; feature
artifacts live in this directory.

## Complexity Tracking

No constitutional exception is approved. Restart persistence requires
supervised state ownership independent of the manager and a recovery protocol;
an ephemeral ETS table owned only by the manager is insufficient.

# Application lifecycle

This page describes the delivered local OTP lifecycle and the F15 management
projections that are implemented. It records incomplete release integration
and acceptance gates explicitly; it is not a claim of whole-feature acceptance.

## Startup

1. `opendsc:start/0` calls `application:ensure_all_started/1`.
2. The application saves the existing default logger formatter and primary
   level, then installs the OpenDSC JSON formatter.
3. Bootstrap and protected storage are validated. The configuration manager
   validates and prepares the complete primary/seed; if unusable it may select
   a valid last-known-good copy without automatically repairing the primary.
   Invalid entries reject a whole source; neither usable source stops startup.
4. The `rest_for_one` supervisor starts the guard, configuration authority,
   registry, Linux alarm supervisor and Diameter service in dependency order.
   Assigned dedicated listener startup is observed; a failed bind fails startup
   without retrying another source. SCTP capability is checked during source
   selection before the service starts.
5. After local resources succeed the boot snapshot is committed. Dispatch stays
   denied until public application-start confirmation; `opendsc:start/0`
   waits up to 30 seconds for this confirmation and reports a timeout.
   Outbound connection attempts and inbound admissions continue under OTP's
   peer state machines; readiness does not mean every remote peer is connected.

The local F10 core API can submit version-checked route and peer changes;
bootstrap and listener-catalogue changes remain cold. See the [configuration
reference](../installation.md#configuration-reference) for API, timer, admission, and file semantics.
F10 remains unaccepted and is not deployable.

## Running and observing

Use the plain release in the foreground or `rebar3 shell` for local work. The
application emits structured JSON to the configured default logger handler.
`config.peers_loaded`, connection, admission, watchdog, disconnect, and
integration events are described in the [generated event catalogue](log-events.md).

The F10 configuration manager exposes in-node snapshot, status and history
inspection and does not watch files. F15's optional management application
now exposes authenticated peer status, configuration versions, rollback,
health and administrator audit-history queries through REST and its CLI;
authenticated requests use HTTPS. Alarm/backup service adapters, complete
parity and release integration remain incomplete; this is not whole-feature
acceptance.
There is no metrics endpoint.
Logs are a view of peer state, not a durable event store; the separate F5
alarm API and its Linux-backed history have their own operational requirements.

## Runtime changes and recovery

Hot route replacement publishes one committed snapshot. Warm peer changes
retire/join changed dedicated Refs before installing replacements; unaffected
peers retain their own Refs. Successful changes remain active when publication
fails, and status distinguishes pending persistence. An explicit rollback
revalidates retained or last-known-good contents as a new version.
If compensation cannot prove restoration or an action outcome is uncertain,
the guard fences dispatch and an independent enforcer initiates bounded
nonzero node shutdown. These behaviors have focused tests, not complete F10
acceptance.

## Graceful stop

Call `opendsc:stop/0` or stop the OTP application through its normal shutdown
path. OpenDSC first marks the registry as stopping so it will refuse new
connection associations and admissions and will not schedule new retries.
Diameter service shutdown sends a cause-2 DPR
(`DO_NOT_WANT_TO_TALK_TO_YOU`) to each open peer. Each peer's DPA deadline
starts independently when its DPR is sent; shutdown does not wait for peers
sequentially. Non-open connections close without a fabricated DPR event.

With the default `dpa_timeout_ms` of 2000 ms, the service budget is bounded by
the configured per-peer DPA interval plus its signaling, terminal-event join,
and outer teardown allowances (3000 ms total allowance). Matching terminal
connection observations are joined before successful teardown is reported.
The logger is asked to publish events before teardown completes, but logger
output flushing is not a durability guarantee.

If a worker, DPA wait, terminal join, or cleanup exceeds its deadline, stop
returns an error and emits a structured integration event. Forced cleanup
closes owned sockets and peer processes and removes retained Diameter transport
configuration; it is not reported as graceful success. A repeated stop returns
the original completed result and does not renew the deadline.

Stopping OpenDSC restores the prior default formatter and log level. Shared OTP
dependencies such as `diameter`, `sasl`, and `os_mon` are not stopped by
`opendsc:stop/0`. The application shutdown callback quiesces configuration
mutations and disarms the guard only after effects are terminal; pending
persistence is not turned into durable success by stopping.

## F11 managed lifecycle

The release profile includes `releases/dra/systemd/opendsc.service` with `Type=notify`.
The application reports systemd readiness only after the configuration
snapshot is committed and required local Diameter services and listeners are
operational. `opendsc:status/0` exposes distinct liveness and readiness;
readiness does not depend on remote peer connectivity and becomes false as
soon as shutdown begins. F15's authenticated `GET /v1/health/live` and
`GET /v1/health/ready` project this local Erlang API without redefining it.
Both are state queries: HTTP 200 can contain `readiness: not_ready`; unavailable
lifecycle state is a 503 problem. `health live` and `health ready` use the same
HTTPS routes, not Erlang distribution. Listener readiness remains separate.

`config versions` lists bounded native history summaries; `config view VERSION`
shows that exact retained version without credential authority.
`config rollback VERSION` requires the current expected version and submits a
new F10 change. An operator cannot restore different users, roles or credentials;
F10 authorizes the effective change atomically. Stale versions, retention misses,
cold restart requirements and pending persistence retain their native meaning.
Do not replay an uncertain rollback.

`audit history` is administrator-only, bounded and itself audited. Failures to
query or synchronize the dedicated journal are explicit, not empty history.
Journal retention stays host-managed; pending-operation reconciliation remains
the native audit owner's responsibility.

`alarms active` and `alarms history` provide bounded authenticated views of
current alarms and durable transitions. History results retain native gap and
incompleteness metadata; do not treat a gapped page as complete. An operator
can run `alarms acknowledge -- ALARM_ID` for a currently active alarm. The
`--` keeps IDs that start with `-` from being interpreted as options. The
acknowledgement records the authenticated operator and is audited; a stale
alarm identifier, unavailable alarm owner, or audit failure is an explicit
failure, not a successful acknowledgement.

On managed stop, OpenDSC first refuses new connections and application
requests, then drains admitted requests for `drain_timeout_ms` before removing
peer transports. That cold bootstrap setting defaults to 30000 ms and accepts
1000..300000 ms. Requests still pending at the deadline receive 3002; answers
already delivered are preserved. The service then sends the cause-2 DPR and
waits using the existing bounded DPA and teardown budgets. Set systemd
`TimeoutStopSec` above the configured drain duration plus the documented
peer-disconnect and teardown budgets; the packaged unit uses 360 seconds as
its default.

## Protected backup and restore

F14 topology-hiding backups include the durable pseudonym namespace and every
referenced pseudonym key file. Restore is staged and validated before live
publication. Corrupt, missing, partial, or permission-invalid key or mapping
material must not replace the current live state.

The release-local `bin/opendsc-backup` CLI supports `create`, `verify`, and
`restore`. Online create connects to the configured node using Erlang
distribution restricted to literal IPv4 loopback; the node authenticates the
operator through its distribution cookie, and the CLI sends the key-file path
so the core reads and validates the credential locally. Offline create
captures durable state only. The online persistence wait is fixed at 30
seconds and is not configurable. Both modes use the F10 snapshot boundary,
bounded authenticated encryption, and publish no artifact on failure.

Provision a service-account-owned 32-byte random key file with mode `0600`
and an output directory owned by the service account with mode `0700`. Store
the directory outside the release and repository roots; published artifacts
have mode `0600`. The archive contains the durable operational configuration,
retained history, last-known-good copy, bootstrap, and explicitly mapped
external certificate/key files. It excludes runtime peer, transaction and
in-flight request state. Pass each external mapping as
`--external external/ARCHIVE_NAME=/absolute/source/path` on create and the
corresponding destination mapping on restore. Keep those mappings available
for rollback.

Restore is supported only while the application is stopped. It authenticates
and validates the complete archive before publishing a recoverable set of
files; interrupted publication is recovered from its journal. `verify`
authenticates and validates an archive without extracting or publishing it.
See the release-local CLI help and F11 [validation quickstart](https://github.com/bertuola/OpenDSC/blob/main/specs/011-operational-lifecycle/quickstart.md)
for exact command options.

F15's REST API uses the cold `backup_directory`, `backup_key_file` and
`backup_bootstrap_file` settings from the validated core bootstrap. It generates
the artifact identifier and never accepts a path or key from an HTTP request.
List and metadata queries authenticate every artifact before returning a
bounded page. Management restore remains subject to F11's offline-only rule;
while the core is running, the API reports an incompatible state and publishes
no files. The release-local `opendsc-backup` CLI remains independent and retains
its explicit path-based offline workflow.

## Release upgrade and rollback

Install each release into an immutable versioned directory and point the
stable `current` symlink at the active release. Before migration, the operator
workflow makes and verifies an online backup, then records release versions,
backup/key paths, service unit, and external-file mappings in a private
mode-`0600` state file under a service-account-owned mode-`0700` directory.
The migration executable receives the old release, new release, and verified
backup path. The workflow starts the new release and reports success only
after systemd reports it active. Migration or startup failure triggers
automatic restoration of the previous release and backup; the explicit
rollback subcommand uses the same recorded state.

Run `bash scripts/interop/f11-lifecycle.sh upgrade CURRENT_LINK NEW_RELEASE STATE_FILE BACKUP_FILE KEY_FILE MIGRATOR [UNIT]` as root or the service account. Add repeated `--external ARCHIVE_PATH=LOCAL_PATH` arguments when the backup contains external files. Run `bash scripts/interop/f11-lifecycle.sh rollback CURRENT_LINK STATE_FILE` to restore the previous release and matching configuration. The procedure does not perform hot code upgrade.

F11 implementation and local synthetic release-workflow tests are present.
Independent F7 shutdown and release rollback interoperability evidence and F10
acceptance remain open; this page does not claim those gates have passed. F15
owns management APIs and F17 owns metrics and other observability interfaces.

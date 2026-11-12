# Application lifecycle

This page describes the delivered local OTP lifecycle. It does not describe
systemd integration, readiness reporting, request draining, backup, or upgrade
support; those are planned for F11.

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
reference](../configuration.md) for API, timer, admission, and file semantics.
F10 remains unaccepted and is not deployable.

## Running and observing

Use the plain release in the foreground or `rebar3 shell` for local work. The
application emits structured JSON to the configured default logger handler.
`config.peers_loaded`, connection, admission, watchdog, disconnect, and
integration events are described in the [generated event catalogue](log-events.md).

The F10 configuration manager exposes in-node snapshot, status and history
inspection. It does not watch files or provide a remote management interface.
There is no liveness/readiness or peer-status endpoint or metrics endpoint.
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

## Future operational lifecycle

F11 owns systemd readiness/notification, liveness, graceful request draining,
backup/restore, and upgrade/rollback procedures. F15 owns management APIs; F17
owns metrics and other observability interfaces. None of those
capabilities is implied by the F1 lifecycle described here.

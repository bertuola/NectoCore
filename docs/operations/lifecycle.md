# F1 lifecycle

This page describes the delivered local OTP lifecycle. It does not describe
systemd integration, readiness reporting, request draining, backup, or upgrade
support; those are planned for F11.

## Startup

1. `opendsc:start/0` calls `application:ensure_all_started/1`.
2. The application saves the existing default logger formatter and primary
   level, then installs the OpenDSC JSON formatter.
3. Bootstrap settings are validated and the peer JSON file is read once.
   Invalid peer entries are skipped individually with `config.peer_invalid`;
   a missing file warns and starts with no peers. Invalid bootstrap values,
   malformed peer-file structure, and other read failures stop startup.
4. The `rest_for_one` supervisor starts the registry before the Diameter
   service. The listener bind result is observed and awaited; a failed bind
   fails application startup.
5. Outbound connection attempts and inbound admissions proceed under OTP's
   peer state machines. An application-start result does not mean every
   configured outbound peer is connected.

Configuration changes require a restart. See the [F1 configuration
reference](../configuration.md) for timer, admission, and file semantics.

## Running and observing

Use the plain release in the foreground or `rebar3 shell` for local work. The
application emits structured JSON to the configured default logger handler.
`config.peers_loaded`, connection, admission, watchdog, disconnect, and
integration events are described in the [generated event catalogue](log-events.md).

F1 has no liveness/readiness endpoint, peer-status API, runtime reload,
management interface, alarm manager, or metrics endpoint. Logs are the
available view of peer state; they are not a durable event store.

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
`opendsc:stop/0`.

## Future operational lifecycle

F11 owns systemd readiness/notification, liveness, graceful request draining,
backup/restore, and upgrade/rollback procedures. F15 owns management APIs; F5
owns alarms; F17 owns metrics and other observability interfaces. None of those
capabilities is implied by the F1 lifecycle described here.

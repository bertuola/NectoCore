# F1 Interface Contracts

## Public Erlang Lifecycle API

`opendsc:start/0 -> ok | {error, Reason}` starts the OTP application and dependencies;
repeated start is idempotent. `opendsc:stop/0 -> ok | {error, Reason}` gracefully stops
only OpenDSC, not shared OTP dependencies; repeated stop is idempotent. Failures are
structured events and explicit error returns, not empty success.
No peer-status query, management API or request-originating API is introduced in F1.
Public modules/functions have Erlang documentation; full rendered docs are back-filled F2.

### Shutdown Budget

Use one monotonic stop deadline shared by prep_stop, service teardown and repeated
stop calls. Let D be configured dpa_timeout_ms, S a finite documented allowance for
signaling all peers, and J a finite documented allowance for terminal-event joins
and submission to OTP logger. The inner stop budget is B = S + D + J; S/J are
implementation bounds documented and tested, not new bootstrap settings.
Each peer's DPA timer remains D from its own successful DPR transmission.
No per-peer loop multiplies D, and repeated stop never renews B.

Service child shutdown and internal stop-call budgets must cover B. The public
API/application shutdown envelope must cover the inner budget plus a documented
finite outer teardown allowance; nested calls use the remaining shared deadline,
not independently renewed waits. Do not rely on conventional 5000ms defaults or
an unbounded wait. Keep registry alive through required event joins/submission.
Budget exhaustion returns/logs an explicit shutdown failure and closes remaining
owned transports; do not report successful graceful stop or fabricate DPA timeouts.
Test default D and D=6000ms with multiple silent/responding peers through public
stop and direct supervisor teardown, including final events and measured bounds.

Implementation allowances are S=1000ms, J=1000ms and outer=1000ms. The service
owns the first monotonic deadline; later stop calls reuse it. After Diameter
teardown/removal, the registry joins monitored terminal observations and the
subscribed Diameter `stop` event within that deadline before teardown succeeds.
The stop event follows earlier subscription events from the same service sender.
Direct teardown and failure cleanup continue forwarding those events while waiting
for their workers, rather than blocking the join. This guarantees submission to OTP logger,
not physical output-device flushing.

On inner-budget exhaustion or worker failure, force-close the owned physical
connections/FSMs, remove retained Diameter transport configuration and attempt
terminal joining using the remaining outer deadline. Reserve 100ms for the call
reply. Report any secondary cleanup timeout/failure explicitly and preserve the
original shutdown error; never renew DPA timers or return graceful-stop success.
Because bounded failure cleanup can expire before removal finishes, startup removes
all retained application-owned transport configurations before starting the service.
Removal errors fail startup explicitly; restart never revives an extra old listener.

## Configuration Contract

Release application environment is `opendsc`; bootstrap names/types/defaults and JSON
peer shape follow [data-model.md](../data-model.md) and
[F1 settings](../../../docs/increments/F1.md#bootstrap-settings).
File shape is `{ "peers": [...] }`, no schema version. Unknown peer-entry fields
invalidate an entry; top-level extra fields have no operational effect.
Do not accept YAML, hostname DNS lookups instead of literal configured IP, inbound ports,
address-family mismatch, duplicate retained id/Origin-Host or silent whole-file fallback.

## OTP Integration Boundary

- `opendsc_transport:start/3`: documented diameter transport behaviour; accept/connect,
  Ref, service and config passed through. Return the delegate's `{ok,Pid}`/
  `{ok,Pid,LocalAddresses}` or explicit error unchanged after registry attachment.
  No transport proxy process, framing or protocol rewrite.
- Inject FIRST `{module,opendsc_socket}` in `diameter_tcp` configuration. Strip only
  application decorator metadata; preserve valid TCP options and add `message_cb`.
  No TCP `accept` address filter: unknown sources must reach CER/CEA 3010 admission.
- Socket exports: `listen/2`, `accept/1`, `connect/3`, `send/2`, `close/1` delegate
  to gen_tcp; `setopts/2`, `sockname/1`, `peername/1`, `getstat/1` delegate to inet.
  Return original sockets/results; maintain controlling process and standard TCP messages.
  Record errors before returning them; never invent successful results.
- `sender=false`; no TLS options. Endpoint registration is synchronous before
  socket acquisition returns; `start/3` attachment is synchronous before FSM proceeds.
  Attachment preserves acquired socket/local/remote endpoints over configuration
  defaults or wildcard binds, independent of registration order; identity provenance
  and owner metadata remain attached to the same attempt.
- `capabilities_cb(Ref,Caps)` identifies owner using `self()`; registry finds attached
  actual endpoints, validates configured identities/source and reserves atomically.
  `ok` admits, 3010 rejects, `discard` closes duplicate without CEA.
  Missing internal association is an explicit integration error and fail-closed outcome.
- `restrict_connections=false` is mandatory; the registry is the sole inbound
  duplicate guard. No election. Outbound CEA identity must still be checked.
- Service capabilities omit Host-IP-Address; TCP supplies connection local addresses.
  Advertise Relay Auth-Application-Id only, configured vendor/local identities,
  Supported-Vendor-Id 10415, Product-Name OpenDSC; no firmware/state.
- Transport options: connect_timer=tc_ms, watchdog_timer=tw_ms,
  capx_timeout=capx_timeout_ms, dpa_timeout=dpa_timeout_ms.
  Standard dpr_timeout governs incoming DPR closure grace; do not confuse these.
- Disconnect callback returns `{dpr,[{cause,goaway},{timeout,TimeoutMs}]}`.
  Stop invokes service shutdown once for all transports, without serial DPA waits.
  Pinned source sends shutdown through every watchdog and invokes the callback when
  its peer FSM is Open, including a still-open suspect connection. Pending non-Open
  FSMs close without DPR; never fabricate dpr_sent for a peer not transmitted to.
- Relay handle_request returns 3002 for valid requests, never relay; mandatory
  protocol errors retain their RFC result. Both relay and RFC 6733 base applications
  set `{request_errors,callback}`. Normally return `{answer_message,Code}`; documented
  reply packets with `errors=false` prevent relay-only 3001 reset or preserve raw
  Proxy-Info. OTP retains encoding/header correlation; only required base fields and
  raw Session-Id/Proxy-Info/selected Failed-AVP are supplied, never decoded application values.

The module-delegation option is source-visible but not a documented OTP transport
contract. Pin OTP 29.1.2 and require compatibility tests for every patch update.
All other calls use documented OTP functions; no diameter_reg or private dictionary access.

## Structured Events

Use the [F1 catalogue](../../../docs/increments/F1.md#log-events) and
[specification](../spec.md#log-events) for names/triggers/levels/peer context.
Known endpoints are observed sockets, unknowns null; identities have explicit provenance.
`diameter.peer.reconnect_scheduled` includes:
`timer_kind` tc/tw, `timing_kind` exact/bounded, `delay_min_ms`, `delay_max_ms`,
attempt, nullable scheduling anchor and monotonic `observed_at_ms`. The pinned
public boundary does not expose the actual timer-rearm instant: keep the anchor
null rather than substituting observation/publication time. Delay bounds describe
timer duration, not remaining time at publication. Known Tc has equal bounds; Tw uses configured Tw±2000.
Account for rapid-restart guard and observation latency.

`message_cb` passes original messages unchanged, returns no action for ack false,
and never adds duplicate send/recv actions. Only base-protocol messages may be decoded
by the bundled codec for observations. Never retain raw bytes in registry/logger.
`diameter.request.rejected` logs peer context, command/Application-Id, result 3002 and
forwarding_disabled only; no Session-Id, subscriber identifier or other AVP.
Invalid requests instead emit `diameter.request.invalid` with the actual protocol
result and `protocol_validation_failed`, retaining the same payload-free header/context
boundary. Capabilities-timeout events carry `direction` inbound/outbound and
`deadline_ms`; each observed attempt also knows its direction, with null only when unavailable.
Successful socket send/ack establishes dpr_sent; an observed request-to-send alone does not.
Correlate matching DPA before interpreting actual owner terminal reason dpa_timeout.
Wait for TCP-process termination as well: its synchronous acknowledged-send/receive
observations must precede the monitor boundary, even if owner death arrived first.
Retain accepted/recovering connection context through required terminal subscription
joins, not a fixed age since monitor death. Final down/retry publication joins physical
termination and subscription completion; repeated up/watchdog observations are
deduplicated without suppressing legitimate suspect restoration.
Logical peer-down at suspect does not complete the terminal join; final watchdog-down
does. Initial exchanges without that transition use closed for dead, non-admitted
owners sharing the transport ref. Startup completes public old-service stop/removal
before creation, reports that completed boundary to the registry, and uses documented
`{monitor,self()}` service ownership so an abrupt owner crash cannot strand Diameter.

Runtime/SASL/os_mon reports must also be rendered as structured JSON with stable
event classifications and safe fields, not a generic dump of arbitrary reports.
Add explicit integration-error events for endpoint/association failures; never export
socket handles, PIDs' private state, packet bytes or raw configuration secret values.

## Wire and Compatibility Acceptance

Run increment A1-A21 and a focused compatibility suite proving:
first-option delegation, all nine socket exports, exact ownership/endpoint association,
immediate/concurrent accept/connect/failure races, reject-new without CEA, reservation
cleanup, unchanged messages, header-only application logging, watchdog recovery role
differences, capx anchors, dpa_timeout direction correlation, independent shutdown waits,
and bounded retry logs with no local-stop retry.
Compatibility failure blocks implementation/release; no silent fallback to plain
diameter_tcp without source-address admission is allowed.

Gate staging: foundation validates G1/G2 and socket-observation G3 before US1;
US3 validates timer/lifecycle G3; US4 validates disconnect/shutdown G3 including
the shutdown budget. Each subset blocks its dependent work, and all are release gates.

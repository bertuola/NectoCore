# F1 Research - OTP Diameter Integration

**Date**: 2026-11-01
**Status**: Phase 0 complete with source-verified adapter design. Runtime compatibility
and acceptance tests are required during implementation, not claimed as passed here.
**Scope**: Public documentation, pinned OTP 29.1.2 source and installed runtime.
No feature implementation or protocol tests performed.

## Evidence Baseline

Installed OTP reports major 29 and `diameter-2.7.2`; its release `OTP_VERSION` is
`29.1.2`. Source baseline:
[OTP-29.1.2](https://github.com/erlang/otp/tree/OTP-29.1.2/lib/diameter).
Public API documentation establishes contracts; pinned source establishes callback
ordering and exact timer paths. Neither is an end-to-end acceptance test.

## Runtime and Reuse

- **Decision**: Erlang/OTP 29.1.2, rebar3, one `opendsc` application, bundled RFC 6733
  base and relay dictionaries; no Elixir or 3GPP application dictionary in F1.
- **Rationale**: Matches the constitution and verified installed runtime.
- **Alternatives considered**: Custom FSM/codec/transport rejected by Principle II.
- **Source**: [Diameter API](https://www.erlang.org/doc/apps/diameter/diameter.html).

## Capabilities and Local Address

- **Decision**: Leave Host-IP-Address unspecified in service capabilities. Configure
  actual listener/local bind addresses; transport supplies per-connection addresses.
  Explicitly set the required relay/vendor/product capabilities and omit firmware/state.
- **Rationale**: Peer FSM `svc/2` fills an empty Host-IP-Address list from transport
  addresses. TCP returns addresses at start or connection notification. Verify both families
  on the wire; do not configure a single address for all differing outbound connections.
- **Alternatives considered**: Fixed service-wide addresses can advertise the wrong endpoint.
- **Sources**: [Transport contract](https://www.erlang.org/doc/apps/diameter/diameter_transport.html);
  [TCP](https://www.erlang.org/doc/apps/diameter/diameter_tcp.html);
  [peer FSM](https://github.com/erlang/otp/blob/OTP-29.1.2/lib/diameter/src/base/diameter_peer_fsm.erl),
  `svc/2`.

## Admission Results and Initial Public-Interface Limitation

- **Decision**: Completed integration must return `ok`, 3010 for mismatch, or
  `discard` for a duplicate from `capabilities_cb`; never trust claimed Host-IP-Address.
- **Rationale**: Callback receives transport reference and capabilities, not socket,
  transport PID or observed source address. `discard` closes without CEA; 3010 generates
  the requested error CEA.
- **Alternatives considered**: TCP `accept` filtering closes before CER, violating the
  unknown-address CEA 3010 requirement. `service_info/2` documents socket-level endpoint
  fields but permits absence; service `peer_acc/4`, `info_peer/3`, `info_port/1` depend
  on established peer records. Its existence after admission does not prove availability
  before callback admission.
- **Initial G1 finding**: The public callback alone cannot supply the required association.
  Resolved by the approved socket-delegation design below, not by a service-info lookup.
  Private dictionary extraction and undocumented `diameter_tcp:info/1` calls remain rejected.
- **Sources**: [Capabilities callback](https://www.erlang.org/doc/apps/diameter/diameter.html#capabilities_cb);
  [service info](https://www.erlang.org/doc/apps/diameter/diameter.html#service_info/2);
  [service source](https://github.com/erlang/otp/blob/OTP-29.1.2/lib/diameter/src/base/diameter_service.erl).

## Duplicate Restriction Is Not the Selected Feature Policy

- **Decision**: Do not assume default `restrict_connections` implements close-new/
  keep-existing without CEA.
- **Rationale**: Incoming CER `build_answer/4` registers before `caps_cb/1`;
  a duplicate can receive 4003 first. Watchdog `okay/3` recovery can close an earlier
  watchdog and enter REOPEN, also different from reject-new.
- **Selected alternative to defaults**: `restrict_connections=false` and serialized,
  monitored reservation in the callback. Source `reg/2` skips uniqueness enforcement
  with an empty restriction node list, permitting callback control.
- **G2 decision**: Use serialized, monitor-backed reservation with the per-connection
  owner association below; return `discard` for the loser. Compatibility tests must
  exercise release/concurrency before dependent story implementation.
- **Sources**: [Peer FSM](https://github.com/erlang/otp/blob/OTP-29.1.2/lib/diameter/src/base/diameter_peer_fsm.erl),
  `build_answer/4`, `reg/2`, `caps_cb/1`;
  [watchdog](https://github.com/erlang/otp/blob/OTP-29.1.2/lib/diameter/src/base/diameter_watchdog.erl),
  `okay/3`, `okay/1`, `restrict_nodes/1`.

## Reconnect Timing - User-Approved Specification Correction

- **Decision**: Use OTP/RFC semantics: Tc for initial attempts and terminated-watchdog
  restarts; jittered Tw for recovery inside a surviving watchdog. User approved this
  correction during planning; FR-005/SC-004 now reflect it.
- **Rationale**: `connect_timer` documentation explicitly distinguishes initial attempts
  from recovery. Received DPR marks `shutdown=true`; transport death stops that watchdog.
  Service `watchdog_down/2` restarts through Tc, regardless of defined Disconnect-Cause.
  A transport lost without this shutdown can remain in watchdog DOWN and recover through Tw.
- **Alternatives considered**: Universal fixed Tc would reset/replace lifecycle behaviour.
  Setting Tw=Tc is not a fix: Tw remains jittered and separately configurable.
- **Validation detail**: Integer Tw has independent jitter in `[Tw-2000, Tw+2000]` ms
  on each rearming. Default 30000; configured minimum 6000. Keep standard watchdog
  counters. Source `tc/2` has a rapid-restart guard that can raise Tc below 1000 ms to
  1000 ms; shortened tests must allow this. Default Tc is unaffected.
- **Sources**: [Connect timer](https://www.erlang.org/doc/apps/diameter/diameter.html#connect_timer);
  [RFC 3539 section 3.4](https://www.rfc-editor.org/rfc/rfc3539.html#section-3.4);
  [watchdog source](https://github.com/erlang/otp/blob/OTP-29.1.2/lib/diameter/src/base/diameter_watchdog.erl),
  `transition/2`, `timeout/1`, `tw/1`;
  [service source](https://github.com/erlang/otp/blob/OTP-29.1.2/lib/diameter/src/base/diameter_service.erl),
  `watchdog_down/2`, `restart/1`, `tc/2`.

## Capabilities and Shutdown Timeout Mapping

- **Decision**: Map capabilities setting to `capx_timeout`; outgoing-DPR response
  setting to `dpa_timeout`. Disconnect callback returns
  `{dpr, [{cause, goaway}, {timeout, TimeoutMs}]}` on node/service stop.
- **Rationale**: `goaway` is Disconnect-Cause 2; default service/application shutdown
  uses `rebooting` instead. `dpa_timeout` (OTP default 1000) waits after outgoing DPR.
  `dpr_timeout` (default 5000) waits for remote closure after incoming DPR and DPA.
  Peer FSMs independently own these timers, supporting overlapping shutdown waits.
- **Alternatives considered**: Setting `dpr_timeout` alone fails the 2-second DPA requirement.
  Serial disconnect waits violate clarification.
- **Verified anchors**: `send_CER/1` sends CER then starts the CEA timer; the accepting
  FSM starts its CER timer upon connection notification. Use `capx_timeout` in both
  directions. Although the public description refers to OKAY, pinned service shutdown
  signals every watchdog; `diameter_peer_fsm:dpr/2` tests peer-FSM Open, not watchdog
  OKAY. Thus a suspect connection whose FSM remains Open still gets DPR; pending
  non-Open FSMs close without DPR.
- **Sources**: [API](https://www.erlang.org/doc/apps/diameter/diameter.html);
  [peer FSM](https://github.com/erlang/otp/blob/OTP-29.1.2/lib/diameter/src/base/diameter_peer_fsm.erl);
  [RFC 6733 section 5.4](https://www.rfc-editor.org/rfc/rfc6733.html#section-5.4).

## Relay 3002 Without Application-Value Decoding

- **Decision**: Relay `handle_request/3` returns 3002 for valid requests, never
  `{relay, ...}`. Logs inspect only permitted header fields/peer context.
  The user confirmed "3002 for valid requests; preserve mandatory protocol errors"
  during T057 implementation. R+E request flags retain 3008; unsupported version
  retains 5011. P cleared alone receives 3002 rather than OTP's relay-only 3001.
- **Rationale**: Public callback supports protocol-error construction. Relay packets
  have undefined `msg`; codec collects raw AVP envelopes without application-value
  decoding. Traffic `answer_message/4` adds local Origin-Host/Realm/Result-Code,
  preserves Session-Id when present and Proxy-Info; OTP builds correlated error headers.
  None of those copied AVPs become log fields.
  Both applications explicitly use `{request_errors,callback}`. Configuring the
  RFC 6733 base dictionary as an application selects it for protocol construction;
  omitting a base application silently selects RFC 3588, which rejects 5xxx
  `answer_message` returns. Wire capability checks still require relay-only advertisement.
  `{answer_message,Code}` remains the normal path. Where relay-only 3001 would reset
  the callback result, or raw relay Proxy-Info would not be copied by OTP's
  decoded-group-only helper, use documented `{reply,#diameter_packet{errors=false}}`.
  OTP still encodes the answer and correlates headers; the callback supplies local
  identities/result and copies only raw Session-Id/Proxy-Info envelopes plus a
  selected Failed-AVP. No application-value decoding or private OTP calls are added.
  A header E-bit check preserves 3008 even when OTP's earlier P-cleared 3001 branch
  masks that error. Other detected errors remain authoritative.
  Valid rejection emits `diameter.request.rejected`; validation failure emits
  `diameter.request.invalid` with the actual result and no AVP content.
- **Alternatives considered**: Manual error-byte construction or application dictionaries
  are unnecessary. Intentionally failing a relay call introduces forwarding risk.
- **Sources**: [Application callback](https://www.erlang.org/doc/apps/diameter/diameter_app.html#c:handle_request/3);
  [traffic](https://github.com/erlang/otp/blob/OTP-29.1.2/lib/diameter/src/base/diameter_traffic.erl),
  `request_cb/5`, `answer_message/4`, `session_id/2`, `proxy_info/2`;
  [codec](https://github.com/erlang/otp/blob/OTP-29.1.2/lib/diameter/src/base/diameter_codec.erl),
  relay `decode/5`.
  Documented reply/error controls are in
  [handle_request/3](https://www.erlang.org/doc/apps/diameter/diameter_app.html#c:handle_request/3);
  protocol-error handling and header rules follow RFC 6733 sections 7.1.3, 7.1.5,
  7.2 and 3. Peer-FSM watchdog selection of the base dictionary and traffic
  `make_answer_packet/4`, `reset/5`, `proxy_info/2` are pinned source evidence, not
  application calls to those private helpers.

## Lifecycle Observation and JSON Logging

- **Decision**: Subscription covers up/down/watchdog, closed capabilities exchanges
  and reconnect attempts. Use OTP logger with a small formatter using built-in
  `json:encode/1`; no deprecated Elixir backend.
- **Rationale**: OTP bundles a JSON encoder but no JSON logger formatter.
  TCP public `message_cb` sees `send`, `recv`, `ack` of framed messages; an observer
  can preserve bytes unchanged and decode only base DPR/DPA with the bundled codec.
  It must handle ack `false`, preserve flow-control semantics and avoid payload logging.
- **Alternatives considered**: Subscription alone lacks DPR cause, explicit DPA timeout
  and the exact random delay when a retry is scheduled. Private FSM tracing is not
  a production interface. The selected observer uses the approved socket delegation.
- **G3 decision**: Join socket operations, owner termination and service/message
  events as described below. The sampled watchdog delay is not observed or fabricated.
- **Approved logging decision**: Option A requires less implementation effort. Report
  exact known Tc (including applicable restart guard) or explicitly bounded timing;
  Tw bounds are `tw_ms - 2000` and `tw_ms + 2000` milliseconds. Include timer kind,
  timing kind and lower/upper bounds; verify actual attempts against those bounds.
  An OTP hook exposing the selected random delay is unnecessary and not pursued.
- **Approved integration direction**: A transport-start observer/decorator and
  socket adapter using source-visible `{module, M}` delegation, pinned to OTP 29.1.2
  with compatibility tests. This is not a documented transport-contract option;
  source verification below establishes feasibility, not runtime test results.
  Socket operations remain delegated to `gen_tcp`; framing, codec
  and FSMs remain in OTP Diameter. No private process-dictionary access or FSM tracing.
- **Sources**: [Service events](https://www.erlang.org/doc/apps/diameter/diameter.html#service_event_info);
  [TCP message callback](https://www.erlang.org/doc/apps/diameter/diameter_tcp.html#start/3);
  [transport interface](https://www.erlang.org/doc/apps/diameter/diameter_transport.html);
  [JSON](https://www.erlang.org/doc/apps/stdlib/json.html);
  [logger](https://www.erlang.org/doc/apps/kernel/logger.html).

## Phase 0 Exit

The following source review resolves the design gates. These findings supersede the
earlier public-hooks-only limitation, after explicit user permission to use the pinned,
source-visible socket delegation option. No admission requirement is weakened.

## Selected Adapter and Ownership Ordering

- **Decision**: A transport-start decorator calls `diameter_tcp:start/3` directly,
  registering `self()` as peer-FSM owner before the call and attaching the returned
  TCP PID before returning. FIRST option `{module,opendsc_socket}` delegates socket
  calls through an observation shim. The shim calls only documented gen_tcp/inet APIs.
- **Rationale**: `diameter_peer:start/1` synchronously calls transport `start/3` in
  the FSM. `diameter_tcp:split/1` recognizes the module option only at the head.
  Socket `accept/1`/`connect/3` execute in the returned TCP process, whose `self()`
  provides its own safe key. Record observed endpoints synchronously before returning
  the socket. Provisional records keyed by TCP PID handle races before attachment.
  Acquired socket/local/remote endpoints override configuration defaults and wildcard
  binds when attaching provisional records; owner and identity metadata retain their
  separate precedence. Both orderings have a 12-combination IPv4/IPv6 unit regression
  covering absent, explicit and wildcard local binds.
  The FSM cannot reach `caps_cb/1` before its `start_transport` returns.
- **Alternatives considered**: Public callbacks alone cannot obtain actual endpoints;
  private process dictionaries/trace hooks and new socket/framing implementations
  remain rejected. Do not use OTP `diameter_reg` as the application registry: its
  functions are not part of the selected public API. Own supervised ETS registry
  provides monitored association and serialized admission.
- **Source locations**: `diameter_peer.erl:175-188` (transport apply);
  `diameter_peer_fsm.erl:245-294` (start transport);
  `diameter_tcp.erl:249-264` (start/split), `392-418` (accept/connect/up).
  [Pinned peer helper](https://github.com/erlang/otp/blob/OTP-29.1.2/lib/diameter/src/base/diameter_peer.erl),
  [TCP source](https://github.com/erlang/otp/blob/OTP-29.1.2/lib/diameter/src/transport/diameter_tcp.erl).

## Socket Surface and Duplicate Policy

- **Decision**: Implement nine delegation exports: listen/2, accept/1, connect/3,
  send/2, close/1, setopts/2, sockname/1, peername/1, getstat/1.
  Keep raw sockets and controlling TCP process unchanged, `sender=false`, no TLS.
  Disable restriction and make the application reservation the only inbound duplicate guard.
- **Rationale**: TCP source calls these functions for non-gen_tcp module selection;
  raw sockets retain standard tcp/tcp_closed/tcp_error messages. No socket proxy is needed.
  Restriction=false bypasses earlier uniqueness checks; callback reserve/discard implements
  the exact policy. Inbound watchdog terminates on socket death and reaccept is fresh;
  outbound watchdog still recovers through DOWN/REOPEN.
- **Alternatives considered**: Restriction defaults can preempt with 4003 or recovery
  behaviour unlike keep-existing. Releasing on logical peer_down alone would allow
  duplicates while the original is merely suspect.
- **Sources**: `diameter_tcp.erl:967-1074` (socket functions),
  `diameter_peer_fsm.erl:980-1003,1468-1481` (registration),
  `diameter_watchdog.erl:453-475,860-883` (role-dependent recovery).

## Lifecycle Correlation

- **Decision**: Socket-operation observations provide attempts/failures/endpoints;
  successful `send/2` return or documented message ack provides actual sent DPR.
  Receive callback decodes only base-protocol metadata and passes bytes unchanged.
  Monitor FSM/TCP termination and correlate outgoing DPR identifiers and matching DPA.
  Keep tombstones until closed/down events are joined, then bounded eviction.
- **Rationale**: `diameter_tcp:send1` invokes ack only after successful send;
  `actions/3` forwards untouched receive bytes to the peer FSM. OTP uses dpa_timeout
  for both an outgoing DPR response deadline and incoming DPR close grace.
  A terminal reason without the observed exchange direction cannot distinguish them.
  No raw packet storage, arbitrary report dumping or timer-state introspection is needed.
- **Alternatives considered**: A request-to-send is not successful transmission;
  a missing log is not proof of timeout. Parallel registry/service circular calls
  can deadlock; registry never calls service during serialized observation/admission.
- **Sources**: `diameter_tcp.erl:1096-1144` (actions/ack);
  `diameter_peer_fsm.erl:493-496,1417-1456` (DPA timeout).
  Tc still exists in `diameter_service.erl:1475-1533`; it is distinct from Tw in
  `diameter_watchdog.erl:572-601`. Both timer paths remain delegated to OTP.
  Service `shutdown/2`/`ss/3` (`diameter_service.erl:845-870`) signals all watchdogs
  before waiting; watchdog shutdown forwards to the peer FSM
  (`diameter_watchdog.erl:366-373`); `dpr/2` tests Open
  (`diameter_peer_fsm.erl:1341-1357`). Test shutdown during suspect as well as pending state.

**Exit decision**: G1-G3 are resolved at design/source-contract level in [plan.md](plan.md).
Phase 1 artifacts now exist. The first foundational compatibility suite must prove
associations, races, source admission and unchanged socket-observation semantics
on pinned OTP 29.1.2. Later US3/US4 compatibility cases prove timer/terminal and
shutdown behaviour; failures block the dependent checkpoint and release/patch adoption.
Implementation gate staging is foundation G1/G2/socket-observation G3, US3
timer/lifecycle G3, then US4 disconnect/shutdown G3; all subsets are required for release.
Analysis remediation additionally requires the complete parser/file policy in
foundation and a [shared shutdown budget](contracts/interfaces.md#shutdown-budget)
that covers configured DPA waits and final events. These are implementation
requirements, not newly executed runtime verification.

## Implementation findings

The source-contract research above is historical; measured runtime results now
appear in [quickstart](quickstart.md#local-implementation-evidence).

- A 2200ms registry-observation delay demonstrates that monitor/log processing
  time cannot be used as OTP's timer-rearm anchor. No private timer hook was added:
  logs retain configured exact/bounded timer durations, use null for unavailable
  `scheduling_anchor`, and expose monotonic `observed_at_ms` separately. Tests
  measure actual attempts from physical closure independently of publication.
- A failed attempt inside a surviving outbound watchdog remains Tw recovery,
  unlike initial failed capabilities exchange, which terminates the watchdog and
  uses Tc. The shortened-capabilities test exercises the 1000ms rapid-restart
  guard without depending on Windows' slower connection-refused reporting.
- Fault-injected shutdown worker death/budget exhaustion exposed retained
  Diameter transport configuration and pending FSMs. Closing an externally owned
  socket alone is not sufficient: failure teardown also terminates the associated
  owned peer FSMs and removes retained transports within the outer deadline.
  Cleanup faults are explicit, not successful-stop fallbacks.
- Repeated forced post-reservation CEA rejection in both families leaves admission
  reusable. Malformed Unicode filename lists are explicitly invalid bootstrap,
  rather than escaping validation as `badarg`.
- A repeated IPv6 budget-exhaustion restart exposed two retained listeners.
  Failure cleanup can expire before removing retained OTP transport configuration.
  Startup now removes all owned retained configurations before creating the service;
  removal failures remain explicit startup failures, not ignored cleanup.
- Terminal monitor completion alone is not the subscription join boundary.
  Successful teardown now also waits for the subscribed Diameter stop event, which
  follows earlier events from the same service sender. Direct terminate and failure
  cleanup forward subscription events while awaiting workers to avoid deadlocking
  that join. Direct budget exhaustion uses the same remaining outer cleanup allowance.
- Real outbound recovery now verifies standard REOPEN: no peer-up after the first
  two DWA responses, then restoration after the third, over IPv4 and IPv6.
  Restored peer-up logs the observed previous state `reopen`, not fabricated `initial`.
- Delaying owner-keyed terminal subscription observations beyond 1000ms reproduced
  lost peer/endpoint context. Accepted/recovering attempts now retain sanitized records
  until their terminal observations join, then evict on the 1000ms cycle. Physical
  terminal time/reason is independent from subscription completion.
- Reversing physical/peer-up ordering reproduced duplicate up events, missing down
  and incorrect initial-Tc classification. Terminal down/retry publication now waits
  for the subscription join and deduplicates each owner generation.
- A late matching DPA after owner death reproduced a false outgoing timeout.
  Classification now waits for TCP termination, joining its preceding synchronous
  send/receive observations. Nonmatching wire DPA identifiers still time out.
- Logical peer-down at suspect is not a terminal fence. Pinned
  `diameter_watchdog.erl:267-309` emits final watchdog-down on stop; initial-to-down
  is suppressed. Failed initial exchanges use closed after peer-FSM death
  (`diameter_watchdog.erl:455-477`); matching dead/non-admitted records are eligible,
  while live/new owners are not. Delayed-context, failed-reservation cleanup and
  incoming-DPR grace regressions verify bounded eviction after these actual fences.
- Real registry/service crash tests exposed an active old Diameter service surviving
  service-only restart and causing already_started loops. Startup now completes
  public service stop/removal before creation and publishes that completed boundary
  to the registry; the new service uses documented `{monitor,self()}` ownership.
- The pinned compatibility matrix grew to 20 cases, including both-family real
  service concurrency/fresh reaccept, capx/Tw/REOPEN/Tc and concurrent actual-DPR
  deadlines, inbound capx anchors, incoming-DPR grace and registry/service crashes.
  Public `which_connections/1` cannot inspect the decorated transport
  as native diameter_tcp; tests use documented `which_watchdogs/1` instead.
- Rebuilt bundled-runtime wire/file/stop/dependency smoke passed. Actual rebar3 shell
  provider invocation failed in this non-console Windows runner with OTP
  `ReadConsoleInputW` invalid-handle errors, even with controlled noshell modes;
  do not replace that missing interactive test with a packaged-runtime success.
- The user subsequently supplied real-terminal shell startup output: compilation,
  Eshell V17.1.1 and booted Diameter/SASL/os_mon/OpenDSC with structured startup/retry
  events. Startup is verified independently of the runner's console limitation.
  The [2026-11-06 supplied capture](quickstart.md#user-supplied-interactive-handshake-2026-11-06)
  subsequently verifies Windows interactive inbound loopback CER/CEA with result 2001.
  At the time of this assessment, interactive graceful stop/DPR, socket
  cleanup/restart, shared dependency retention and missing/mixed-invalid/malformed
  peer-file checks still lacked evidence. The user had instructed "Skip T051" on
  2026-11-01, so T051 was then skipped rather than treating startup and one handshake
  as full shell acceptance or Linux deployment validation. The waiver was reopened
  and T051 passed on Linux with OTP 29.1.2 on 2026-11-09; see the
  [completed T051 validation](quickstart.md#t051-shell-and-plain-release-validation).
  Production-deployment acceptance remains open.

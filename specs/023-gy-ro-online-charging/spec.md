# Feature Specification: Gy/Ro Online Charging

**Feature Directory**: `023-gy-ro-online-charging`

**Created**: 2026-11-20

**Status**: Draft

**Input**: Add online charging interfaces Gy and Ro (3GPP TS 32.299 on top of the Diameter Credit-Control Application, RFC 8506) in relay, proxy and middleware roles. The node routes each credit-control session with affinity and honours Destination-Host: requests that name the OCS that answered the initial request go to that OCS. The node never moves a credit-control session to another OCS on its own initiative. Failover is the credit-control client's decision under RFC 8506: when the client retransmits to an alternate OCS, which it may do only when the server indicated CC-Session-Failover FAILOVER_SUPPORTED, the node routes the request as addressed and preserves the T flag. When a request carries no Destination-Host and the session's OCS is unavailable, the node selects an alternate OCS only if the session's answers indicated FAILOVER_SUPPORTED; otherwise it answers DIAMETER_UNABLE_TO_DELIVER so the client applies its Credit-Control-Failure-Handling. Whether a session can actually continue on an alternate OCS depends on that OCS having the session context, which is a property of the OCS deployment, not of the node; this is stated in the documentation. In the middleware role, OCS backends perform duplicate and out-of-sequence detection with CC-Request-Number, and the node's duplicate handling complements it. Log events: credit-control session routed, client failover routed, failover refused (FAILOVER_NOT_SUPPORTED). Alarm: none new beyond peer and realm alarms. Acceptance: initial, update and termination requests of a session reach the same OCS; a retransmission with the T flag addressed by the client to an alternate OCS is routed there; with FAILOVER_NOT_SUPPORTED and the OCS unavailable, the node answers DIAMETER_UNABLE_TO_DELIVER and never reroutes.

**Refinement**: [F23 increment brief](../../docs/increments/F23.md) and
[roadmap entry](../../docs/project-plan.md#f23--gyro-online-charging).

## Clarifications

### Session 2026-11-20

- Q: If the original charging server is unavailable and a destination-less request succeeds at an allowed alternate server, which server should receive later destination-less requests in that session? → A: Use the alternate as the new affinity target after its successful answer.
- Q: How should the node route an update or termination request when it has no record of that session, such as after a restart or timeout? → A: Return DIAMETER_UNABLE_TO_DELIVER (3002), whether or not a destination is named, subject to the later clarification for cached middleware termination duplicates.
- Q: After a permitted client-addressed retransmission succeeds at an alternate charging server, which server should receive later destination-less requests in that session? → A: Use the alternate as the new affinity target after its successful answer.
- Q: Which credit-control flows should F23 cover beyond initial, update and termination requests? → A: Include one-time charging events and server-initiated re-authorization.
- Q: When answers to concurrent requests for the same charging session arrive out of order, how should the node prevent an older answer from changing newer affinity or failover state? → A: Use request numbers to prevent older answers from overwriting newer state; late answers must not reopen terminated sessions.
- Q: How should the node determine failover permission when a valid charging answer omits the failover indication? → A: Treat every omitted indication as failover not supported.
- Q: What should the node do when its affinity store is full and a new charging session arrives? → A: Reject the new session with an explicit failure before forwarding it; keep all existing session records.
- Q: How long should the node keep an inactive charging-session affinity record before removing it? → A: Use a configurable idle timeout, defaulting to 24 hours, refreshed by valid session activity.
- Q: What should the default maximum number of tracked charging sessions be per node? → A: Use a configurable limit defaulting to 100,000 sessions per node.
- Q: What should happen to a session's affinity when its termination request fails or times out? → A: Keep affinity until successful termination or idle expiry.
- Q: What should the node do when a charging answer contains an invalid failover indication? → A: Treat the answer as invalid, apply existing invalid-answer handling, and preserve affinity and failover state.
- Q: After successful termination removes affinity, should middleware replay a cached answer to a recognized duplicate termination request? → A: Replay a recognized cached duplicate under the configured middleware policy; otherwise return 3002 without reopening the session.
- Q: How should the node route another initial request for the same session while the first initial request is still awaiting an answer? → A: Route it to the first request's provisional server while that server remains eligible, preserving existing duplicate rules.
- Q: What should happen to the recorded server and failover permission when an alternate charging server returns a failure answer or does not answer? → A: Keep the existing server and failover permission; promote the alternate only after a successful answer.
- Q: How should the node handle a session update that names an alternate charging server but is not marked as a retransmission? → A: Route it to the eligible named alternate only when failover is supported, preserving the flag as received.
- Q: After an allowed unmarked update succeeds at the client's named alternate charging server, which server should receive later destination-less requests? → A: Use the alternate as the new affinity target after its successful answer.
- Q: How should the node handle a concurrent initial request when its provisional server is unavailable or conflicts with the request's named destination? → A: Return DIAMETER_UNABLE_TO_DELIVER (3002) without forwarding to another server, preserving the original in-flight attempt.
- Q: How should the node handle a new initial request that reuses the identity of an already established charging session? → A: Route to the existing affinity server without resetting affinity; the charging server applies application-level sequence checks.
- Q: What should happen to the provisional server association when all in-flight initial requests for a session fail or time out? → A: Release the association; late answers cannot establish affinity.
- Q: Which activity should refresh the idle timeout for an established charging session? → A: Refresh on authorized valid requests forwarded for the session and valid correlated answers, excluding rejected or stale traffic.
- Q: May a charging request reach its named or affinity server through an authorized intermediary rather than a direct connection? → A: Allow configured, authorized intermediaries while preserving the intended final OCS.
- Q: How should the node choose a provisional server when an initial request does not name an OCS and the route leads through an intermediary? → A: Require a directly selectable OCS for unnamed initial requests; reject if none is eligible.
- Q: How should the node choose an alternate OCS for a request without Destination-Host when failover is supported? → A: Select only a directly reachable eligible alternate OCS; return 3002 if none exists.
- Q: What should the node return when a session request names an alternate OCS but failover is not supported? → A: Return DIAMETER_UNABLE_TO_DELIVER (3002) without forwarding to any OCS, subject to standards verification.
- Q: If the original OCS and an allowed alternate both successfully answer attempts with the same request number, which answer should control affinity? → A: The most recently forwarded successful attempt controls affinity; an older attempt cannot overwrite it.
- Q: If a successful termination answer arrives after a successful update answer with a higher request number, should the node remove the session's affinity? → A: Remove affinity on successful termination even when its request number is older.
- Q: What should happen if a new initial request reuses a session identity after the old session has terminated or expired while an old answer is still in flight? → A: Allow the new initial request immediately; old answers cannot change the new session.
- Q: What should the node do when the only route to a session's OCS is through an intermediary but the node cannot determine that the route reaches that OCS? → A: Return 3002 without forwarding unless the configured route identifies the intended OCS.
- Q: How should an initial charging request without Destination-Host reach a local OCS backend in middleware mode? → A: Select the eligible local OCS backend and track affinity as for a direct OCS.

### Readiness refinement

- Q: What are the affinity settings' bounds and change class? → A: Cold
  bootstrap settings; idle timeout 1 ms through 7 days and capacity 1 through
  1,000,000 sessions, retaining the agreed defaults.
- Q: What result should capacity exhaustion return? → A: When a valid error
  answer can be formed, use 3004 for a request naming a specific server and
  5012 for a realm-only request, subject to standards and profile verification.
  This preliminary answer is superseded by the standards-review decision below.
- Q: Do one-time charging events consume session-affinity capacity? → A: No;
  route them without creating a session-affinity entry.
- Q: Does the existing F13 backend-failing alarm apply to Gy/Ro middleware?
  → A: Yes; reuse it without introducing an F23-specific alarm.

### Standards-review decisions 2026-11-21

- For affinity capacity exhaustion, return 5012 for both named and
  realm-only new sessions when a valid error answer can be formed. This is
  a selected permanent-failure policy, not a standardized transient-capacity
  code. RFC 6733 section 7.1.3 does not establish 3004 merely because the
  node's own affinity store is full.
- For an invalid failover indication in an OCS CCA, relay/proxy convert a
  success result to 5012, include Error-Reporting-Host and issue an STR as
  required by RFC 6733 section 6.2.2; a received failure result is forwarded
  without changing it. Invalid middleware backend answers produce 5012.
  No such answer changes affinity or failover state. RFC 6733 section 7's
  guidance for errors in an answer remains applicable.
- Retain that policy despite unverified OCS STR handling. Surface STR
  delivery failures with payload-free diagnostics, do not synthesize a
  termination CCR, and do not claim that STR releases OCS state or credit.
  Synthetic tests are required; real-OCS behavior remains unverified.

### Intermediary routing decision 2026-11-21

- An intermediary candidate may declare one final OCS identity for its
  route. For destination-less requests, the operator must configure the
  intermediary's downstream route for that realm and application to deliver
  to that OCS. OpenDSC does not add Destination-Host for this purpose or
  independently verify downstream routing; a misconfigured intermediary can
  still deliver elsewhere.

### Role-scope decision 2026-11-21

- Keep relay transparent under RFC 6733 section 2.8.1. Charging-specific
  affinity, learned failover enforcement and malformed-CCA policy apply only
  to proxy and middleware. Relay uses generic Diameter routing and may choose
  another peer according to generic route policy; it cannot enforce the OCS
  failover indication or guarantee session affinity. Common edge and privacy
  controls remain applicable.
- This decision supersedes earlier references to relay applying
  charging-specific invalid-answer conversion or affinity. Operators must
  use proxy or middleware when F23's affinity guarantees are required.
- When proxy converts a successful CCA with an invalid failover indication
  to 5012, remove that invalid indication from the forwarded error answer.
  A received failure Result-Code remains unchanged.
- For successful attempts sharing a request number, "most recently
  forwarded" means the node's serialized send-intent order, not observable
  order of wire delivery across peer connections.

### STR requirement decision 2026-11-21

- Follow RFC 6733 section 6.2.2: proxy MUST issue an STR when converting a
  successful CCA to 5012. This replaces the earlier no-STR exception for
  observed or indeterminate Session-Binding. Report construction, routing or
  delivery failures without payload, and do not claim OCS cleanup.
- Provisionally follow section 8.17 for a valid applicable Session-Binding:
  omit Destination-Host when its STR bit is set and include it when clear.
  When no applicable binding exists, or its applicability or value is
  malformed or indeterminate, attempt a host-addressed STR to the validated
  answering OCS. In all cases constrain routing to that OCS; do not retry an
  unverified alternate. An intermediary's dedicated downstream route is a
  trusted configuration contract, not proof of final delivery.
- These are selected engineering policies, not proof that section 6.5 permits
  the hostless agent-issued STR or that the fallback satisfies section 8.17.
  Binding applicability and the RFC interpretation remain open protocol
  questions; the selected fallback does not reinstate the no-STR exception.

## Role applicability

The session-affinity, failover, capacity, lifecycle and final-OCS
requirements and associated acceptance scenarios apply to proxy and
middleware, not transparent relay. Relay does not decode or inspect charging
AVPs to make routing decisions or learn charging state. It preserves
end-to-end application AVPs and uses the existing generic route and retry
policy, including RFC 6733 transport failover behavior. An operator cannot
infer charging-session affinity or `FAILOVER_NOT_SUPPORTED` enforcement from
relay operation. Common edge controls and fail-closed diagnostics/capture
privacy remain applicable in every role.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Maintain a credit-control session on one OCS (Priority: P1)

As an operator of Gy or Ro online charging, I need initial, update and
termination messages for one credit-control session to remain associated with
the OCS that answered the initial exchange, so that quota and session decisions
remain consistent.

**Why this priority**: Session affinity is the core F23 routing behavior.

**Independent Test**: A synthetic Gy or Ro client creates, updates and
terminates a session through two synthetic OCS peers; only the affinity OCS
receives all messages.

**Acceptance Scenarios**:

1. **Given** a new credit-control session with no prior affinity, **When**
   the initial request is successfully answered by an eligible OCS, **Then** that OCS
   becomes the session affinity target and the initial answer reaches the
   requester.
2. **Given** an established session, **When** an update or termination
   request is received, **Then** it reaches the affinity OCS except for a
   permitted client-addressed or destination-less failover.
3. **Given** a request names the affinity OCS in `Destination-Host`, **When**
   common edge checks allow it, **Then** it reaches that OCS even when other
   eligible OCS peers are available.
4. **Given** a termination answer completes the session, **When** affinity
   cleanup occurs, **Then** the session entry is removed and later sessions
   with a new session identity receive normal initial selection.
5. **Given** an initial request is awaiting an answer, **When** another
   initial request for the same session arrives, **Then** it is routed to
   the same provisional server if that server remains eligible and the
   request's destination and edge checks allow it.
6. **Given** an initial request is awaiting an answer, **When** another
   initial request for the same session arrives and the provisional server
   is unavailable or conflicts with its named destination, **Then** the node
   returns 3002 without forwarding the later request to another server.
7. **Given** an established session, **When** an initial request reuses its
   session identity and passes destination and edge checks, **Then** it is
   routed to the existing affinity server without resetting affinity; the
   charging server applies application-level sequence checks.
8. **Given** all in-flight initial attempts for a session fail or time out,
   **When** the attempts have resolved, **Then** the provisional association
   is released and their late answers cannot establish affinity.
9. **Given** a named or established affinity OCS reached through a configured,
   authorized intermediary, **When** edge and routing checks permit the
   request, **Then** it reaches the intended OCS, not a different final OCS;
   the intermediary itself is not treated as the affinity OCS.
10. **Given** a new initial request without `Destination-Host`, **When** no
    directly selectable eligible OCS is available, **Then** reject it before
    forwarding rather than choosing an intermediary as the provisional server.
11. **Given** a session has terminated or expired, **When** a new initial
    request reuses its identity, **Then** normal initial selection may start
    immediately and late answers from the old session cannot change the new
    session's affinity or failover state.
12. **Given** an intermediary is the only available route to the intended
    OCS, **When** its configured route does not identify that OCS, **Then**
    return 3002 without forwarding.
13. **Given** middleware mode and an eligible local OCS backend, **When** a
    new initial request without `Destination-Host` selects that backend,
    **Then** deliver it locally and apply the normal affinity capacity and
    lifecycle rules.
14. **Given** a destination-less request for an established affinity OCS and
    an authorized intermediary candidate declaring that OCS, **When** its
    dedicated downstream route is correctly configured, **Then** the request
    reaches that OCS without adding `Destination-Host`. A missing or
    mismatched declaration is not eligible.
15. **Given** an invalid final-OCS declaration, **When** configuration is
    validated, **Then** the candidate configuration is rejected and the
    prior configuration remains in effect.
16. **Given** transparent relay and generic routing that permits an addressed
    alternate, **When** charging traffic is forwarded, **Then** application
    AVPs remain unchanged and no charging affinity is created or used.
    Relay does not enforce the charging failover indication.

---

### User Story 2 - Apply RFC 8506 client-directed failover (Priority: P1)

As a credit-control client, I need the node to honor my addressed failover
decision, while allowing destination-less selection only under the specified
server-capability and availability conditions.

**Why this priority**: Incorrect node-directed rerouting can split a credit
session or bypass the client's failure-handling policy.

**Independent Test**: With two synthetic OCS peers, retransmit a T-marked
update to the alternate OCS and verify routing and T-flag preservation under
both failover modes.

**Acceptance Scenarios**:

1. **Given** a session was answered by the server with
   `CC-Session-Failover=FAILOVER_SUPPORTED`, **When** the client retransmits
   with `T` set and addresses an eligible alternate OCS, **Then** that OCS
   receives the request and the T flag is preserved. After a successful
   answer, that alternate becomes the affinity target for later
   destination-less requests, subject to concurrent-answer ordering.
2. **Given** a T-marked retransmission to an alternate OCS, **When** the
   latest applicable answer did not indicate `FAILOVER_SUPPORTED`, **Then**
   the node refuses that failover, emits the bounded failover-refused event,
   returns 3002 and does not forward to any OCS.
3. **Given** a destination-less session request and an unavailable affinity
   OCS, **When** the session indicated `FAILOVER_SUPPORTED`, **Then** the
   node may select a directly reachable eligible alternate only according to
   the existing routing and failover policy; if none exists, it returns 3002.
   After a successful answer from that alternate, it becomes the affinity
   target for later destination-less requests, subject to concurrent-answer
   ordering.
4. **Given** a destination-less session request and an unavailable affinity
   OCS, **When** the session indicated `FAILOVER_NOT_SUPPORTED`, **Then** the
   node answers `DIAMETER_UNABLE_TO_DELIVER` (3002) and never initiates
   alternate OCS delivery.
5. **Given** an alternate OCS is selected, **When** that OCS lacks the session
   context, **Then** the OCS deployment must reject or handle the request
   consistently; OpenDSC does not claim that session state transferred.
6. **Given** an allowed one-time charging event, **When** the client sends
   the request, **Then** the selected OCS receives it and its answer returns
   to the client without creating an affinity entry or consuming affinity
   capacity.
7. **Given** an allowed server-initiated re-authorization request, **When**
   an OCS sends it, **Then** the addressed client receives it and its answer
   returns to the OCS.
8. **Given** the latest applicable valid answer omits
   `CC-Session-Failover`, **When** an alternate would otherwise be selected,
   **Then** failover is treated as not supported, including after an earlier
   answer indicated support.
9. **Given** a charging answer with an invalid failover indication, **When**
   proxy receives a success, **Then** the client receives 5012 with
   Error-Reporting-Host, without the invalid failover AVP, and the node issues
   an STR to the server. If it
   receives a failure, **Then** it forwards the failure Result-Code
   unchanged. Neither answer changes affinity or failover state. STR delivery
   failures are visible in payload-free diagnostics; the node does not
   synthesize a termination CCR.
   In transparent relay, the charging-specific indication is not interpreted
   and this conversion and STR policy is not applied.
10. **Given** an allowed alternate attempt, **When** the alternate returns a
    failure answer or times out, **Then** the current affinity target and
    failover permission remain unchanged and the applicable failure is returned.
11. **Given** an update names an eligible alternate and is not marked as a
    retransmission, **When** failover is supported, **Then** the named server
    receives the request with its original flag unchanged. A successful answer
    makes that alternate the affinity target for later destination-less
    requests, subject to concurrent-answer ordering.
12. **Given** a session request naming an alternate OCS, **When** failover is
    not supported, **Then** return 3002 and forward it to no OCS, whether or
    not the T flag is set.
13. **Given** original and allowed alternate attempts with the same request
    number both succeed, **When** their answers arrive in either order,
    **Then** the most recently forwarded successful attempt controls affinity;
    the older attempt cannot overwrite its state.

---

### User Story 3 - Deliver Gy/Ro transactions to local OCS backends (Priority: P1)

As an operator hosting an OCS service in the node, I need allowed Gy or Ro
credit-control requests delivered to the configured OCS backend while backend
and node duplicate protection complement each other.

**Why this priority**: Middleware is an explicit role for F23.

**Independent Test**: A synthetic Gy or Ro client sends initial/update/
termination requests to an in-node OCS backend and verifies answer correlation,
duplicate handling and out-of-sequence behavior.

**Acceptance Scenarios**:

1. **Given** middleware role selection and a locally addressed credit-control
   request, **When** common edge checks allow it, **Then** the configured OCS
   backend receives the request.
2. **Given** an OCS backend answer, **When** it is correlated to the request,
   **Then** the corresponding credit-control answer returns and may establish
   or update session failover state.
3. **Given** a repeated `CCR` with the same `CC-Request-Number`, **When**
   middleware duplicate handling is enabled, **Then** the node and backend
   apply their respective bounded policies without fabricating success.
4. **Given** an out-of-sequence `CC-Request-Number`, **When** it reaches the
   OCS backend, **Then** the backend applies OCS duplicate/out-of-sequence
   detection and the node does not replace that detection with success.
5. **Given** backend failure, timeout or invalid answer, **When** a valid
   Diameter outcome can be constructed, **Then** the node returns the existing
   middleware failure answer and never invents a granted-units success; an
   invalid failover indication in a backend answer yields 5012.
6. **Given** an allowed one-time charging event or server-initiated
   re-authorization in middleware, **When** the configured OCS backend
   receives or originates the request respectively, **Then** the corresponding
   answer is returned to the originator.
7. **Given** successful termination has removed affinity and middleware's
   configured duplicate policy has a cached answer, **When** it recognizes a
   duplicate termination request, **Then** the cached answer is replayed
   without reopening affinity or calling the backend again.
8. **Given** repeated requests with the same `CC-Request-Number`, **When**
   they are processed, **Then** relay and proxy forward duplicates with the
   T flag preserved; middleware applies its configured transaction-duplicate
   policy and the backend applies charging sequence checks to requests it
   receives.

---

### User Story 4 - Operate charging state safely (Priority: P1)

As an operator, I need Gy/Ro session and failover state to be bounded, visible
and removable, so that affinity cannot survive successful session termination
or remain undetected indefinitely.

**Why this priority**: F23 introduces the project’s first stateful routing
affinity and therefore requires explicit lifecycle ownership.

**Independent Test**: Create, update, terminate and timeout sessions in
synthetic tests and verify affinity creation, failover learning, removal and
diagnostic events.

**Acceptance Scenarios**:

1. **Given** a valid successful initial CCA answer, **When** the selected OCS and
   failover capability are learned, **Then** the affinity entry is created
   behind the existing storage behavior; an omitted indication is treated as
   not supported.
2. **Given** an update or termination answer, **When** it contains a changed
   failover indication or completes termination, **Then** the affinity entry
   is updated or removed according to the reviewed lifecycle.
3. **Given** a session remains inactive beyond its configured idle timeout,
   **When** the timeout cleanup runs, **Then** the entry is removed and no
   later CCR uses stale affinity. Authorized valid requests forwarded for the
   session and valid correlated answers refresh the idle timeout, which
   defaults to 24 hours; rejected or stale traffic does not refresh it.
4. **Given** selected, client-failover or failover-refused routing occurs,
   **When** operational events are inspected, **Then** the F23-specific
   events are limited to the three specified bounded outcomes and contain no
   charging payload or subscriber secret. Existing events remain applicable.
5. **Given** the affinity store is full, **When** a new session arrives,
   **Then** it is rejected before forwarding, and existing session entries
   remain intact. Where a valid error answer can be formed, the result is
   5012 for both named and realm-only requests.
6. **Given** an existing session, **When** its termination request fails or
   times out, **Then** affinity remains until successful termination or idle
   expiry so that a permitted retry can use it.
7. **Given** a successful update answer with a higher request number has
   already changed affinity, **When** a valid correlated successful
   termination answer for the same live session arrives, **Then** remove
   affinity and do not let later answers reopen that session.
8. **Given** an affinity setting at either valid boundary or its default,
   **When** startup validation runs, **Then** it is accepted. Non-integer and
   out-of-range values are rejected, and an accepted change requires restart.
9. **Given** a backend failure meets the existing F13 alarm conditions,
   **When** it occurs for Gy/Ro middleware, **Then** the existing backend
   alarm behavior applies without introducing an F23-specific alarm.

---

### User Story 5 - Protect charging information in operations (Priority: P1)

As an operator, I need charging traffic to remain private in node-managed
diagnostics and captures, so that troubleshooting does not expose subscriber,
session or usage information.

**Why this priority**: Privacy applies to every supported charging role.

**Independent Test**: Exercise charging traffic containing distinct synthetic
sensitive markers and inspect the resulting operational outputs.

**Acceptance Scenarios**:

1. **Given** charging traffic contains synthetic subscriber identifiers,
   session identities, charging values and quota or usage values, **When**
   logs, traces, metrics, exports and node-managed captures are inspected,
   **Then** none of those markers appears in clear.
2. **Given** a node-managed capture mode can otherwise permit unmasked
   identifiers, **When** it captures Gy/Ro traffic, **Then** the F23-sensitive
   markers remain protected. Authentication material is never exposed in
   clear in any inspected output.
3. **Given** sensitive data appears in malformed or unclassifiable content,
   **When** diagnostics or capture processing cannot classify it safely,
   **Then** the existing fail-closed privacy policy applies and no marker is
   exposed in clear.

### Edge Cases

- Initial, update and termination `CC-Request-Number` values are missing,
  duplicated or out of sequence.
- A valid answer omits `CC-Session-Failover`, or an answer carries an invalid
  indication; invalid answers do not change affinity or failover state.
- `Destination-Host` names a disconnected, unauthorized or differently
  addressed OCS.
- A named or affinity OCS is reachable through an authorized intermediary
  rather than directly; an unauthorized path or different final OCS is
  forbidden.
- An intermediary is the only available route but its configured route does
  not identify the intended OCS; return 3002 without forwarding.
- An unnamed initial request has no directly selectable eligible OCS;
  an intermediary alone cannot establish its provisional server.
- An unnamed initial request selects an eligible local middleware backend;
  that backend counts as a directly selectable OCS for initial selection.
- A T-marked request arrives without server failover support.
- An unmarked update names an alternate server; it is routed there only if
  failover is supported and the destination is eligible.
- A session request names an alternate without failover support; return 3002
  with no OCS delivery, subject to standards verification.
- The affinity OCS is unavailable and no directly reachable alternate is
  eligible; an intermediary alone is not selected as the alternate.
- A selected alternate OCS has no session context.
- An alternate OCS returns a failure answer or times out; neither the
  affinity target nor its failover permission changes.
- Session termination succeeds but a late update or answer arrives.
- A new initial request reuses a terminated or expired session identity while
  an old answer remains in flight; that answer cannot affect the new session.
- A valid successful termination answer arrives after a successful update
  answer with a higher request number; termination still removes affinity.
- An update or termination arrives after restart or expiry without an
  affinity record; the node returns 3002 even if a destination is named.
- Duplicate or concurrent CCRs for the same session arrive before affinity
  cleanup or answer completion; older answers cannot overwrite state from
  newer requests except for the successful termination rule, and cannot
  reopen a terminated session.
- Multiple allowed attempts with the same request number succeed at different
  servers; forwarding order breaks the tie independently of answer order.
- Affinity capacity is exhausted when a new session arrives.
- A one-time event arrives while affinity capacity is exhausted; session
  capacity alone must not reject it, although existing edge and middleware
  capacity checks still apply.
- Affinity configuration is outside its allowed range or is not an integer;
  startup fails validation rather than choosing a silent default.
- Multiple initial requests for the same session are in flight before an
  initial answer establishes affinity.
- All in-flight initial attempts fail or time out; the provisional
  association is released and their late answers cannot establish affinity.
- An initial request reuses an established session identity; it does not
  create a new server association.
- A termination request fails or times out; affinity remains until successful
  termination or idle expiry.
- A recognized middleware duplicate of a successfully terminated request
  receives the cached answer without recreating affinity; other termination
  requests without affinity receive 3002.
- Charging identifiers or usage values appear in malformed AVPs or unknown
  grouped content; diagnostics and captures fail closed.
- A relay, proxy or middleware role is selected inconsistently for the Gy/Ro
  application and realm.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The system MUST support the Diameter Credit-Control Application
  for Gy and Ro as described by RFC 8506 and the 3GPP TS 32.299 profile in
  relay, proxy and middleware roles, including one-time charging events and
  server-initiated re-authorization. Relay is transparent and does not
  implement charging-specific affinity or validation.
- **FR-002**: Proxy and middleware MUST maintain credit-control session affinity behind
  the existing storage behavior. An affinity entry MUST identify the selected
  OCS and learn `CC-Session-Failover` from valid answers. When the latest
  applicable valid answer omits that indication, the node MUST treat
  failover as not supported, even if an earlier answer indicated support.
  An unsuccessful alternate answer is not applicable for this update
  (FR-007). An answer with an invalid indication MUST be handled as invalid
  and MUST NOT change affinity or failover state. For a received CCA, proxy
  MUST forward a failure Result-Code unchanged; for a success
  Result-Code they MUST return 5012, include Error-Reporting-Host, remove the
  invalid failover indication from the forwarded answer, and issue an STR to
  the server as required by RFC 6733 section 6.2.2. Middleware MUST
  return 5012 for an invalid backend answer where a valid error answer can
  be formed. RFC 6733 section 7's guidance for errors in an answer also
  applies. This is the selected F23 policy, not an error code mandated by
  RFC 8506 for an invalid failover indication. STR delivery failures MUST be
  surfaced in payload-free diagnostics; the node MUST NOT synthesize a
  termination CCR or claim that the OCS released credit or state. OCS STR
  handling is a deployment dependency and remains unverified by synthetic tests.
- **FR-003**: Initial, update and termination requests for one session MUST
  reach the affinity OCS except for a permitted client-addressed or
  destination-less failover according to server failover capability.
- **FR-004**: `Destination-Host` MUST take precedence for a credit-control
  request subject to the session and failover checks in FR-005, FR-006 and
  FR-009. The node MUST NOT move the session affinity on its own initiative
  solely because an alternate OCS was available; the destination-less
  failover in FR-006 is an explicit exception when the affinity OCS is
  unavailable.
- **FR-005**: A client-directed T-marked retransmission to an alternate OCS
  MUST be routed as addressed and preserve the T flag only when the session
  has learned `FAILOVER_SUPPORTED` from its latest applicable valid answer.
  A successful answer from that alternate makes it the affinity target for
  later destination-less requests, subject to FR-024 ordering.
- **FR-006**: For a destination-less request whose affinity OCS is unavailable,
  the node MUST select a directly reachable eligible alternate only when the
  session's learned `CC-Session-Failover` is `FAILOVER_SUPPORTED`; otherwise,
  or if no such alternate is available, it MUST return
  `DIAMETER_UNABLE_TO_DELIVER` (3002) and not reroute. A successful answer
  from an alternate selected this way makes it the affinity target for later
  destination-less requests, subject to FR-024 ordering.
- **FR-007**: Alternate-OCS session continuity MUST remain a property of the
  OCS deployment. The node MUST NOT claim, synthesize or persist OCS session
  context for an alternate server. A failed or timed-out alternate attempt
  MUST leave the current affinity target and failover permission unchanged
  and return the applicable failure.
- **FR-008**: Middleware role MUST deliver allowed Gy/Ro requests to a
  configured OCS backend, permit it to originate re-authorization requests,
  and return correlated answers; the backend MUST own duplicate and
  out-of-sequence detection for `CC-Request-Number`, and the node duplicate
  handling MUST complement rather than replace it. Middleware transaction
  duplicates are correlated by Origin-Host and End-to-End Identifier under
  the configured duplicate policy; the T flag does not determine identity.
  Relay and proxy MUST forward duplicates and preserve the T flag.
- **FR-009**: An affinity entry MUST be removed on successful termination or
  configured idle timeout. Its target and learned failover capability MUST be
  updated only by valid session answers. A failed or timed-out termination
  MUST NOT itself remove affinity.
  A stale entry MUST NOT be reused after removal. An update or
  termination request without an affinity entry, including after restart or
  expiry, MUST receive `DIAMETER_UNABLE_TO_DELIVER` (3002), whether or not it
  names a destination, except that middleware MUST replay a cached answer for
  a recognized duplicate termination after successful termination when its
  configured duplicate policy applies. That replay MUST NOT recreate affinity
  or call the backend again. For concurrent requests, state changes from an older
  `CC-Request-Number` MUST NOT overwrite changes from a newer one, except
  that a valid correlated successful termination answer for the same live
  session MUST remove affinity even after a higher-numbered successful update
  answer. Late answers MUST NOT reopen a terminated session.
- **FR-010**: The system MUST apply existing admission, authorization,
  screening and routing policy before Gy/Ro delivery. Malformed, denied,
  unsupported or unroutable charging traffic MUST NOT reach a forbidden OCS.
- **FR-011**: The node MUST emit only bounded, existing-style F23 operational
  events for credit-control session routing, client failover routing and
  failover refusal. No F23-specific alarm is introduced.
- **FR-012**: Charging data, subscriber identifiers, session identities and
  quota/usage values MUST NOT appear in clear in logs, traces, metrics,
  exports or node-managed captures. Authentication material MUST never be
  exposed in clear.
- **FR-013**: Metric labels MUST use only bounded configured values and MUST
  NOT contain subscriber identifiers, session identities or charging values.
- **FR-014**: F23 MUST be verifiable with local Gy/Ro clients and at least two
  synthetic OCS peers plus an in-node OCS backend. Independent
  interoperability is optional.
- **FR-015**: When no affinity capacity is available, the node MUST reject a
  new session before forwarding it. Where a valid error answer can be formed,
  it MUST return `DIAMETER_UNABLE_TO_COMPLY` (5012) for both named and
  realm-only requests. This is a permanent-failure policy (RFC 6733 section
  7.1.5), not a claim that the OCS is too busy. It MUST NOT evict existing
  session entries or forward a new session without affinity. The per-node
  capacity MUST be configurable and default to 100,000 sessions.
- **FR-016**: The affinity idle timeout MUST be configurable, default to 24
  hours and be refreshed by an authorized valid request forwarded to a peer
  or delivered to a backend for the session, or by a valid correlated answer.
  Rejected or stale traffic MUST NOT refresh it. The default is an operational
  choice, not a protocol-mandated lifetime.
- **FR-017**: While an initial request is awaiting an answer, subsequent
  initial requests for the same session MUST use its provisional server,
  provided that server remains eligible and destination and edge checks
  allow it. If that server is unavailable or conflicts with the named
  destination, the node MUST return `DIAMETER_UNABLE_TO_DELIVER` (3002) for
  the later request without forwarding it to another server or disturbing
  the original attempt. Existing role-specific duplicate handling and T-flag
  rules MUST still apply. Provisional state counts against the affinity
  capacity. When all in-flight initial attempts for the session fail or time
  out, the provisional association MUST be released; their late answers MUST
  NOT establish affinity, including for a later attempt reusing the identity.
- **FR-018**: An update that names an eligible alternate without the T flag
  MUST be routed as addressed only when failover is supported, preserving
  the flag as received. If failover is not supported, the node MUST NOT
  forward it to any OCS and MUST return 3002, subject to standards
  verification. A successful answer from that alternate makes
  it the affinity target for later destination-less requests, subject to
  FR-024 ordering.
- **FR-019**: An initial request reusing an established session identity
  MUST use the existing affinity server, subject to destination and edge
  checks, without resetting affinity. The charging server remains responsible
  for application-level sequence checks.
- **FR-020**: A one-time charging event MUST NOT create session affinity or
  consume affinity capacity. Existing edge and middleware capacity and
  duplicate checks remain applicable.
- **FR-021**: A request MAY reach its named or established affinity OCS
  through a configured, authorized intermediary when the configured route
  candidate declares the intended final OCS identity. If the intermediary
  is the only available route and its declaration is absent or mismatched,
  the node MUST return 3002 without forwarding. An intermediary MUST NOT be
  treated as the affinity OCS. Preserve an existing `Destination-Host`;
  do not add one to a destination-less request for this route. For such a
  request, the operator MUST configure the intermediary's downstream route
  for the realm and application to deliver to the declared OCS. This is a
  trusted deployment contract: OpenDSC cannot independently ensure a
  misconfigured intermediary delivers to that OCS.
- **FR-022**: A new initial request without `Destination-Host` MUST select a
  directly selectable eligible OCS as its provisional server. An eligible
  local OCS backend in middleware counts as directly selectable and uses the
  same affinity capacity and lifecycle rules. If no such OCS is available,
  the request MUST be rejected before forwarding; an intermediary alone MUST
  NOT be selected as the provisional server.
- **FR-023**: When a session request names an alternate OCS and failover is
  not supported, the node MUST NOT forward it to any OCS and MUST return 3002,
  whether or not the T flag is set, subject to standards verification.
- **FR-024**: When multiple allowed attempts with the same
  `CC-Request-Number` succeed, the most recently forwarded successful attempt
  in serialized send-intent order MUST determine affinity and failover state,
  regardless of answer arrival order. This order does not imply wire-delivery
  order. An older attempt's answer MUST NOT overwrite a newer successful
  attempt's state. Failed or timed-out alternate attempts retain the behavior
  in FR-007; late answers MUST NOT reopen a terminated or expired session.
- **FR-025**: A new initial request MAY reuse a session identity immediately
  after termination or expiry, subject to normal initial selection and
  existing duplicate handling. Answers belonging to the removed session MUST
  NOT create, remove, refresh or otherwise change the new session's affinity
  or failover state.
- **FR-026**: Transparent relay MUST NOT interpret charging AVPs for session
  affinity, failover permission or malformed-CCA handling, and MUST NOT
  create charging affinity. It MUST use generic Diameter routing and preserve
  application AVPs. Generic route policy may select another peer and does not
  establish the charging client's failover permission.

### Configuration

F23 uses existing controls where possible and introduces configurable
affinity idle timeout and capacity controls through the existing configuration
authority:

| Existing control | F23 use | Default and change behavior |
|---|---|---|
| Application support | Enable Gy/Ro by mapping each Application-Id to the reviewed credit-control dictionary | Applications unavailable until configured; changes follow existing cold-apply behavior |
| Routes and default route | Select eligible OCS destinations using realm/Application-Id routing | Routes default to an empty list; route changes follow existing hot-apply behavior |
| `routes[].peers[].final_ocs_host` and `default_route.peers[].final_ocs_host` | Declare the single final OCS for an intermediary candidate | Optional DiameterIdentity, default absent; valid nonempty host identity with ASCII labels and at most 255 bytes; hot operational change; configuration schema validates and routing reads |
| Peer authorization | Permit only authorized realms, applications and commands | Missing authorization denies; policy changes follow hot-apply behavior |
| OCS backend binding | Deliver locally addressed Gy/Ro requests to a configured OCS backend | No binding means no local delivery; binding changes follow existing cold behavior |
| `charging_affinity_idle_timeout_ms` | Bound inactive affinity lifetime | Cold bootstrap integer, default `86400000`, valid `1..604800000` ms; proposed affinity owner reads the validated setting |
| `charging_affinity_max_sessions` | Bound per-node provisional and established sessions | Cold bootstrap integer, default `100000`, valid `1..1000000`; proposed affinity owner reads the validated setting |

No new failover configuration key is introduced. Failover capability is learned
from valid CCA answers and cannot be assumed by route configuration.
The final-OCS declaration does not establish failover permission or authorize
a peer; existing edge checks still apply. It applies to explicit `peers`
candidates and uses the existing case-insensitive Diameter host identity
rules. Legacy scalar `peer_id` routes and candidates without a declaration
cannot serve as intermediaries for an affinity target. The
configuration authority validates route declarations and rejects an invalid
candidate configuration. Invalid affinity bootstrap settings fail startup
explicitly. Changing either affinity setting requires a restart, after which
the volatile affinity state is absent. The affinity owner is proposed, not an
existing module; its exact name and integration are planning decisions.

### Logging and Alarms

| Event | Trigger and safe context |
|---|---|
| `charging.session.routed` | A CCR or CCA established or used credit-control affinity; bounded OCS/session lifecycle context only |
| `charging.client_failover.routed` | A T-marked client-addressed retransmission reached an alternate OCS; bounded route and result context only |
| `charging.failover.refused` | Named-alternate or destination-less failover was refused because failover was not supported; no payload or charging values |

Report STR delivery failure through the existing `diameter.routing.rejected`
event with bounded reason `str_delivery_failed`; do not include session
identity or charging data.

No F23-specific alarm is introduced. Existing peer and realm alarms remain
applicable, as does the F13 backend-failing alarm for middleware backend
failures.

### Security and Privacy

Subscriber identifiers, charging session identities, usage and granted-units
values are sensitive. They are not included in logs, traces, metrics, exports
or node-managed captures. Authentication material is never exposed in clear.
Unknown or unclassifiable sensitive content follows the existing fail-closed
privacy policy.

### Scope Boundaries

F23 covers Gy and Ro in relay, proxy and middleware roles. It does not implement
Gx/Rx/S9 PCRF session binding, later 3GPP policy binding, production OCS
accounting or cross-node state replication. Independent interoperability is
optional; no external OCS context transfer is claimed.

### Dependencies

F23 depends on F22 for preceding interface work and on F17 for privacy-safe
observability and capture. F6 routing, F10 configuration, F12 screening and
F13 middleware remain existing ownership boundaries. F23 introduces the
first application-session affinity owner; F25 later reuses that broader state
model for PCRF bindings.

## Key Entities *(include if feature involves data)*

- **Credit-control session**: A Gy/Ro session identified by the Diameter
  Session-Id and associated with one selected OCS and learned failover mode.
- **OCS**: The online charging server that answers CCR/CCA exchanges or hosts
  local charging decisions.
- **Affinity entry**: Storage-backed state for session identity, selected OCS,
  failover capability and bounded lifetime.
- **Provisional target**: The server selected for a session's in-flight
  initial request before an answer establishes affinity; it consumes affinity
  capacity and is released when all in-flight initial attempts fail or time
  out.
- **CCR/CCA exchange**: Initial, update or termination credit-control request
  and answer, correlated by the existing Diameter transaction rules.
- **CC-Request-Number**: The client/backend ordering and duplicate identifier
  owned with OCS semantics and complemented by node duplicate handling.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: At least one positive synthetic session for each of Gy and Ro
  in proxy and middleware completes initial, update and termination exchanges
  without failover. In 100% of those sessions, requests reach the same
  affinity OCS and the correlated answers reach the requester. Relay separately
  forwards a session using generic routing without creating affinity.
- **SC-002**: In 100% of tested supported-failover retransmissions, a
  T-marked client-addressed alternate OCS request in proxy or middleware
  reaches the named OCS and preserves the T flag.
- **SC-003**: In 100% of tested unsupported-failover cases with an unavailable
  affinity OCS, proxy or middleware returns 3002 and delivers zero requests to
  another OCS. Transparent relay does not provide this guarantee.
- **SC-004**: No tested late, malformed or duplicate CCR causes the node to
  fabricate a successful charging answer or changes affinity to another OCS
  without a valid supported-failover action, including the permitted
  destination-less case. Valid duplicate-answer replay remains allowed.
- **SC-005**: Inspect logs, traces, metrics, exports and node-managed captures
  from synthetic charging traffic, including at least three persisted
  diagnostic/capture artifacts. No inspected output contains clear synthetic
  subscriber identifiers, session identities, charging/usage values or
  authentication-material markers, including in capture modes that otherwise
  permit unmasked identifiers.
- **SC-006**: Independent interoperability remains optional and may be used
  only as supplementary evidence.
- **SC-007**: Synthetic tests exercise a one-time charging event and a
  server-initiated re-authorization through each supported role, with each
  request and corresponding answer reaching its intended endpoint.
- **SC-008**: At a configured affinity limit, tests show that new named and
  realm-only sessions are rejected before delivery with 5012, where valid
  error answers can be formed. Existing affinity remains usable, and an eligible
  one-time event is not rejected merely because affinity is full.
- **SC-009**: Configuration tests accept both endpoints of each affinity
  setting's range and the specified defaults, reject out-of-range and
  non-integer values, and verify the cold restart and inactivity behavior.

## Assumptions

- RFC 8506 obsoletes RFC 4006 for the Diameter Credit-Control Application,
  and Gy/Ro use that application with a TS 32.299 AVP profile. TS 32.299
  V19.0.0 cites RFC 4006, rather than RFC 8506, for credit control; the
  compatibility of the complete F23 profile remains to be verified.
- The selected OCS, learned failover mode and session lifetime are request
  and answer lifecycle state behind the existing storage behavior.
- Alternate OCS session continuity is not guaranteed by OpenDSC.
- Existing peer, routing and middleware primitives remain the owners of
  transport, retry and duplicate state until F23 introduces session affinity.

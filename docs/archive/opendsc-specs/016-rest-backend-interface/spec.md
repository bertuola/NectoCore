# Feature Specification: REST Backend Interface

**Feature Directory**: `016-rest-backend-interface`

**Created**: 2026-11-18

**Status**: Draft

**Input**: Let external backends serve and originate Diameter requests
through the edge middleware using a versioned, authenticated REST contract.
See the [F16 refinement](../../docs/increments/F16.md).

## Clarifications

### Session 2026-11-18

- Q: If the node restarts before an idempotency key expires, what should a backend receive when it repeats the same request? → A: Return the recorded answer or explicitly report an uncertain outcome without sending again. If replay records are unavailable, block origination until the possibly affected replay window has elapsed.
- Q: If the backend instance assigned to an active Diameter session becomes unavailable or is removed, where should later requests in that session go? → A: Keep the assignment even across membership changes; fail while it is unavailable unless an explicitly opted-in redelivery returns a valid answer and establishes a new assignment.
- Q: How should the JSON contract represent an enumerated Diameter value when the dictionary has no name for its number? → A: Always use an object with `value`; include `name` only when the dictionary knows it.
- Q: Should the backend origination endpoint reject requests that do not include an idempotency key? → A: Require a valid key on every origination request and reject missing or invalid keys before dispatch.
- Q: When should the node stop treating a Diameter session’s backend assignment as active? → A: Expire the assignment after a configurable idle period without admitted requests for that session. The next admitted request establishes a new assignment.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Serve hosted requests outside the node (Priority: P1)

As a backend author, I can serve an existing hosted Diameter application
without running my service inside the node or using its runtime.

**Why this priority**: External delivery is the main integration capability.

**Independent Test**: Route synthetic Update-Location (ULR) and
Authentication-Information (AIR) requests through the same edge controls
used by the in-node HSS, but bind the application to a standalone service.

**Acceptance Scenarios**:

1. **Given** a valid REST binding, **When** an admitted, screened and valid
   locally addressed ULR or AIR arrives, **Then** the assigned service
   receives it and the peer receives the correlated answer.
2. **Given** a synthetic unknown subscriber, **When** the backend returns
   the 3GPP user-unknown outcome, **Then** the peer receives Experimental-Result
   5001 with Vendor-Id 10415, not base Result-Code 5001.
3. **Given** an out-of-scope request, excessive singleton AVP occurrences or
   an unsupported mandatory AVP, **When** the node examines it, **Then** it
   is not delivered to the REST backend, and applicable protocol errors
   retain their prescribed Diameter result.
4. **Given** a working module binding, **When** a new REST binding is
   invalid or requires restart, **Then** the current configuration remains
   active and the existing module still answers.

### User Story 2 - Originate a request and safely replay it (Priority: P1)

As a backend author, I can originate a Diameter request and retry my call
without creating another logical request when the first outcome is uncertain.

**Why this priority**: Server-originated traffic is part of the backend
contract; replay must not repeat a network operation.

**Independent Test**: Submit an authorized Cancel-Location-Request (CLR) with
an idempotency key and replay it while pending and after receiving its answer.

**Acceptance Scenarios**:

1. **Given** an authorized backend, **When** it requests a CLR, **Then** it
   receives the correlated Cancel-Location-Answer from the routed peer.
2. **Given** the same caller and key within the replay window, **When** the
   caller repeats the same request, **Then** it receives the stored outcome
   or a pending disposition without another logical Diameter dispatch.
3. **Given** a key already used by that caller, **When** it is reused with
   different request content, **Then** the node reports a conflict without
   dispatching. An unauthorized caller cannot send or retrieve an outcome.
4. **Given** the node restarts during the replay window, **When** an authorized
   caller repeats the request, **Then** it receives the recorded outcome or an
   explicit uncertain-outcome problem, and no new Diameter request is sent.
   If replay records are unavailable, origination is rejected until the
   possibly affected replay window elapses.
5. **Given** an otherwise authorized request with a missing or invalid
   idempotency key, **When** it reaches the endpoint, **Then** it receives
   a bad-request problem and no Diameter request is sent.

### User Story 3 - Integrate against a stable message contract (Priority: P1)

As an integrator, I can use a published contract to exchange Diameter content
without losing values, order within repeated AVPs, or optional unknown AVPs.

**Why this priority**: An external service cannot rely on private runtime
message or dictionary representations.

**Independent Test**: Validate representative messages in both directions
against the published contract and compare the resulting Diameter values.

**Acceptance Scenarios**:

1. **Given** grouped, repeated and optional unknown AVPs, **When** a message
   crosses the boundary, **Then** nesting, repetition order and opaque
   unknown AVP data survive and fixed-position AVPs are encoded correctly.
2. **Given** a 64-bit value outside the exact range of a JSON number or an
   Enumerated value with or without a dictionary name, **When** it crosses
   the boundary, **Then** its exact integer value survives and the
   Enumerated object includes `name` only when known.
3. **Given** a supported contract major, **When** a compatible release adds
   an unrecognized envelope field, **Then** existing consumers continue to
   work without losing or ignoring actual Diameter AVPs.

### User Story 4 - Operate a secure, multi-instance binding (Priority: P2)

As an operator, I can secure backend traffic, keep a session on one instance
in normal operation, and diagnose unhealthy bindings without exposing data.

**Why this priority**: An outage or authentication failure must not silently
move application work, bypass the edge, or disclose message contents.

**Independent Test**: Configure two synthetic instances; test normal
delivery, TLS/authentication failures, policy-controlled redelivery, and
all-down/recovery alarm transitions.

**Acceptance Scenarios**:

1. **Given** two healthy instances with unchanged binding membership,
   **When** requests for the same Diameter session arrive, **Then** they use
   one instance. If the assigned instance becomes unavailable or is removed,
   requests fail by default without going to another instance. With opt-in,
   the request may be redelivered under its original deadline and identifier;
   the session moves only if that attempt returns a valid answer.
2. **Given** a failed HTTP exchange, invalid backend answer or elapsed
   deadline, **When** delivery completes, **Then** the peer receives the
   applicable F13 failure/timeout outcome and the failure is observable.
3. **Given** all instances fail health checks, **When** that condition is
   confirmed, **Then** a major binding-unreachable alarm raises and clears
   once an instance passes a check.
4. **Given** traffic with absent or invalid credentials, plaintext, or an
   untrusted TLS identity, **When** an exchange is attempted in either
   direction, **Then** no application request is delivered or originated
   and diagnostic output contains no sensitive data.
5. **Given** a session has no admitted requests for the configured idle
   period and none of its admitted requests are still in flight, **When**
   its next admitted request arrives, **Then** it establishes a new
   assignment from the current eligible instances.

### Edge Cases

- Unknown mandatory AVP nested in a Grouped AVP; optional unknown AVPs
  retain their containing scope. AVP errors are subject to RFC 6733 handling
  rules, not treated as ordinary backend failures.
- Malformed or ambiguous JSON; out-of-range values; wrong answer command
  or correlation; HTTP success with an invalid body; delayed answer after
  the node has completed the request.
- No Session-Id where the command permits omission, no eligible instance,
  configuration changes while requests are in flight, or deadline too short
  for another attempt. Session affinity does not imply replicated state.
- Replay during concurrent admission, expiry, an uncertain outcome or
  restart; a different authenticated caller using the same key; failure
  of replay-state admission. No uncertain request may be resent under the
  same caller/key while its replay window still applies.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Operators MUST be able to select a module or REST binding
  for configured hosted identities and applications. Existing module
  bindings MUST continue to work. Binding changes MUST obey existing
  validation, atomic application, rollback and restart rules (Stories 1, 4).
- **FR-002**: The node MUST deliver matching, locally addressed requests
  by `POST {base_url}/v1/{application}/{command}`, with request context and
  message, after applicable edge controls. A remote answer MUST provide
  exactly one outcome: a complete answer, a base Result-Code, or an
  Experimental-Result. The node MUST validate and correlate the result;
  relay and proxy paths MUST remain unchanged (Story 1).
- **FR-003**: The separate backend endpoint (`POST /v1/requests`) MUST
  accept a request for a permitted local identity, application and command and return the
  correlated Diameter answer. Origination MUST use normal edge and routing
  rules. REST-side failures MUST use sanitized RFC 9457 problem details;
  a valid Diameter error answer is still an answer (Story 2).
- **FR-004**: The JSON OpenAPI 3.1 contract MUST cover both directions.
  The major MUST be in the path. Within a major, compatible changes MUST
  be additive; consumers MUST ignore unknown envelope fields. Deprecations
  MUST be announced at least one minor release in advance; every supported
  major MUST have contract tests (Story 3).
- **FR-005**: The contract MUST use dictionary AVP names, nested objects
  for Grouped AVPs, and arrays in received order for repeatable AVPs. The
  node MUST place fixed-position AVPs correctly when encoding Diameter.
  Excessive singleton occurrences MUST be rejected before external delivery
  with DIAMETER_AVP_OCCURS_TOO_MANY_TIMES (5009), where applicable
  (RFC 6733 sections 3.2 and 7.1.5; Stories 1, 3).
- **FR-006**: The contract MUST represent 32-bit integers and finite floats
  as numbers, 64-bit integers as decimal strings, OctetString as base64,
  textual AVPs as strings, Address as IP text and Time as RFC 3339 text.
  It MUST preserve supported non-finite float values unambiguously.
  Enumerated AVPs MUST use an object with a required numeric `value` and
  a `name` string only when the dictionary defines one; omit `name` rather
  than setting it to `null` for unnamed values. `value` is authoritative.
  The contract MUST define unambiguous representations for the types in supported dictionaries
  (Story 3).
- **FR-007**: Optional unknown AVPs MUST be carried separately with code,
  vendor, flags and base64 raw data, preserving order within that list and
  containing scope. An unsupported mandatory AVP MUST not reach the REST
  backend and MUST yield DIAMETER_AVP_UNSUPPORTED (5001) where RFC 6733
  requires rejection (sections 4.1, 4.4 and 7.1.5; Stories 1, 3).
- **FR-008**: Every delivery and redelivery MUST carry a stable identifier
  derived from Origin-Host and End-to-End Identifier. An active session MUST
  retain its instance assignment across health and membership changes,
  including a restart required to apply a membership change.
  If the assigned instance is unavailable or removed, a request MUST fail
  without reaching another instance unless the application explicitly opts
  into redelivery within the original deadline. A successful redelivery
  with a valid answer establishes the new assignment; an unsuccessful
  redelivery leaves it unchanged. An assignment MUST expire after a
  configurable idle period without admitted requests for that session,
  and MUST NOT expire while an admitted request is still in flight. The
  next admitted request after expiry establishes a new assignment.
  Existing middleware duplicate handling MUST remain separate
  (RFC 6733 section 3; Stories 1, 4).
- **FR-009**: The origination endpoint MUST require a valid
  `Idempotency-Key` on every request. It MUST reject missing or invalid
  keys with an HTTP 400 problem before dispatch.
  Within the configured window it MUST dispatch at most one logical
  Diameter request per authenticated caller and key. Identical concurrent
  replays MUST join or receive a pending disposition; completed replays
  MUST return the stored outcome. Conflicting reuse MUST be rejected.
  The replay window MUST survive a restart: return the recorded outcome
  for a completed replay, or an explicit uncertain-outcome problem if the
  previous dispatch's outcome is unknown. Neither may dispatch again. If
  replay records cannot be recovered, the node MUST temporarily reject all
  origination with a problem response until it can establish that every
  possibly affected replay window has elapsed.
  Existing Diameter retransmission rules are unchanged (Story 2).
- **FR-010**: Both directions, including instance health checks, MUST use
  verified TLS and either mutual TLS or bearer authentication over TLS.
  The node MUST authorize origination against configured caller scope
  before accessing replay outcomes or routing. Neither direction may
  downgrade to plaintext; credentials and sensitive payloads MUST NOT
  appear in logs, diagnostics, problem bodies or configuration exports
  (Stories 2, 4).
- **FR-011**: Failed HTTP exchanges and invalid backend outcomes MUST
  count toward the existing backend-failing alarm. F13 error semantics MUST
  be retained: 5012 for unusable outcomes and 3004 when the answer deadline
  is exhausted, where a Diameter answer can be formed. The node MUST
  complete the request at most once, including when a late answer arrives
  after expiry (Story 4).
- **FR-012**: The node MUST check instance health periodically and raise a
  separate major backend-unreachable alarm for a binding when all of its
  instances are confirmed unhealthy. It MUST clear the alarm once at least
  one instance is confirmed healthy and log both transitions (Story 4).
- **FR-013**: The node MUST log delivery-attempt outcomes (configured
  instance, status where available and latency), HTTP failures (classified
  reason), origination outcomes (configured caller when known, recognized
  command and result), and replay detections (disposition). Events MUST use
  bounded values and omit payloads, AVP values, credentials, raw URLs, raw
  request/session IDs and idempotency keys; existing peer-event context
  rules remain in force (Stories 2, 4).

### Key Entities

- **REST binding**: Associates a hosted identity and apps with instances,
  deadlines, retry policy and alarm settings.
- **Backend instance**: A configured service target with its own identity,
  transport configuration and observed health.
- **Delivery**: A validated Diameter request and stable identifier, with an
  instance assignment and one answer deadline across attempts.
- **Session assignment**: The assigned instance for an active session in a
  REST binding, retained until idle expiry or changed by successful,
  opted-in redelivery.
- **Originating caller and replay record**: A verified service identity with
  explicit permissions, and a time-bounded record of a key, request match
  and pending or final disposition.
- **Contract version**: A supported major and its published message
  representations and compatibility rules.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A standalone synthetic backend completes all four parity
  scenarios: ULR, AIR, vendor-specific user-unknown refusal, and originated
  CLR with its correlated answer. Zero edge-rejected requests reach it.
- **SC-002**: Every supported contract major passes the representation
  matrix and preserves exact 64-bit values, repeat order, and optional
  unknown AVP data. Both protocol-rejection scenarios produce their
  specified results with zero backend deliveries.
- **SC-003**: Concurrent, completed and post-restart replays dispatch one
  logical request total for a caller/key in the test window; conflicting,
  unauthorized or missing/invalid-key attempts add zero dispatches. Loss
  of replay records permits zero origination dispatches until the
  protected window elapses.
  A failed delivery with default retry policy adds zero cross-instance
  attempts.
- **SC-004**: A session uses one assigned instance throughout normal
  delivery. Unavailability or removal alone causes zero assignment changes.
  An opted-in redelivery retains its identifier, cannot outlive the answer
  deadline, and changes the assignment only after a valid answer. An idle
  assignment with no in-flight requests expires at the configured boundary;
  the next admitted request uses the current eligible instance set.
- **SC-005**: Each all-unhealthy to one-healthy test cycle yields one raise
  and one clear, without duplicate transitions. Rejected TLS or credentials
  yield zero accepted exchanges; seeded sensitive values are absent from
  diagnostics for both success and failure cases.

## Assumptions

- F13 supplies hosted bindings, the public origination path, and the
  existing failure semantics; F10 remains the configuration authority.
  F15's operator API, credentials and listener are separate from the backend
  data plane. Neither dependency is represented as fully accepted by F16.
- Configuration includes module/REST selection, instance addresses and
  health settings, TLS trust and credential references, caller scope, the
  origination listener, replay window, session idle period and opt-in
  per-application redelivery.
  Proposed setting ranges and change classes are listed in the refinement;
  no REST listener is enabled until configured.
- The Diameter device, dictionary and edge behavior remain authoritative.
  F16 does not add a new Diameter application, new business logic, or a
  cross-instance application-state replication guarantee.
- Local synthetic peer tests and the standalone test HSS use synthetic
  subscriber/authentication material only; independent-stack evidence is
  optional. Required acceptance includes F13 flow parity, malformed input
  tests, contract tests, privacy tests and existing project coverage gates.

# Feature Specification: Edge Middleware with In-Node Backends

**Feature Branch**: `013-edge-middleware`

**Created**: 2026-11-16

**Status**: Draft

**Later Cx exception:** When F19 is implemented, a Cx request addressed
only to the realm uses base 5012 rather than 3004 for a backend deadline or
full in-flight duplicate store. Cx requests naming the local server retain
3004. This supersedes the general 3004 outcomes below for Cx only; see
[F19 FR-008](../019-cx-ims-interface/spec.md). It does not claim that F19
or this exception is already implemented.

**Input**: User description: Allow the node to act as edge Diameter middleware for backend applications running in the same release. A backend is bound by configuration to a local Diameter identity and one or more applications; the node advertises those applications in capabilities exchange under that identity and delivers matching requests to the backend after the edge controls introduced by the project have run: admission, screening and validation, plus overload control when F25 provides it. Backends answer with a message, a Result-Code or an Experimental-Result, and can originate requests toward the network through the same routing as relayed traffic. If a backend fails or exceeds its configured deadline, the node answers on its behalf with DIAMETER_UNABLE_TO_COMPLY or DIAMETER_TOO_BUSY. Duplicate handling, in this role only: requests are correlated by Origin-Host and End-to-End Identifier whether or not the T flag is set, since the T flag is only a hint of retransmission; a duplicate that arrives while the original is still being processed is not delivered again and receives the original's answer when it is ready; a duplicate of a completed request receives the stored answer within a configurable duplicate window that does not exceed the four-minute End-to-End Identifier uniqueness period of RFC 6733; after the window a request is treated as new. Each backend binding states whether duplicate handling is enabled and whether the backend also performs application-level duplicate detection (for example with CC-Request-Number). The duplicate store is bounded in size, evicts the oldest entries when full, and does not survive restart, which is documented. Log events: request delivered, backend answered, backend failed, backend deadline exceeded, duplicate joined to in-flight request, duplicate answered from store, duplicate store eviction, backend-originated request sent. Alarm: backend failing (major), raised when timeouts or crashes exceed a configured rate, cleared when the rate falls below the clear threshold. Acceptance: the existing test HSS is reimplemented as a backend, serves Update-Location and Authentication-Information through the node, rejects an unknown IMSI with Experimental-Result 5001 (Vendor-Id 10415), and originates a Cancel-Location-Request to the test MME; a retransmitted ULR arriving while the original is in progress reaches the backend once and both receive the same answer.

## Clarifications

### Session 2026-11-16

- Q: What maximum number of completed duplicate answers should the node retain globally? → A: 10,000 entries.
- Q: What per-backend failure rate should raise the major alarm, and what lower rate should clear it? → A: Raise at 5 failures or timeouts in 60 seconds; clear below 2 in 60 seconds.
- Q: Should the 10,000-entry limit include both in-flight requests and completed answers, and what should happen when all entries are in flight? → A: Cap all records at 10,000, evict the oldest completed answer first, and reject a new request with DIAMETER_TOO_BUSY (3004) if no completed answer can be evicted.

## User Scenarios & Testing

### User Story 1 - Serve hosted applications (Priority: P1)

As an operator, I can bind an in-node backend to a local Diameter identity and
its supported applications so that remote peers can use those applications
through the node.

**Why this priority**: Local application delivery is the core value of F13 and
is required before backend-specific behavior can be used.

**Independent Test**: Configure the existing test HSS as a backend and verify
its applications are advertised and its Update-Location and
Authentication-Information requests reach it only after the applicable common
edge controls permit them.

**Acceptance Scenarios**:

1. **Given** a valid backend binding, **When** the node advertises its hosted
   identity, **Then** the bound applications are included in capabilities
   exchange under that identity.
2. **Given** an admitted, authorized and valid request for a bound
   application, **When** it is locally addressed, **Then** it is delivered to
   the configured backend after admission, screening and validation; local
   delivery also honors overload control when F25 provides it.
3. **Given** an invalid or absent binding, **When** a request targets that
   application, **Then** it is not delivered to an unrelated backend.

### User Story 2 - Return backend answers and errors (Priority: P1)

As a backend author, I can return an answer or a result and rely on the node
to construct the correlated Diameter answer and handle backend failure.

**Why this priority**: Correct answers and bounded failures are necessary for
an application to safely serve network requests.

**Independent Test**: Exercise successful answers, an unknown-IMSI
Experimental-Result, a backend crash and a backend deadline expiry using the
test HSS or focused test backends.

**Acceptance Scenarios**:

1. **Given** a backend returns an answer message, **When** it is valid,
   **Then** the answer is correlated to the original request and returned.
2. **Given** a backend returns a base Result-Code or Experimental-Result,
   **When** the node builds the answer, **Then** the corresponding result is
   represented correctly; 3GPP error 5001 uses Vendor-Id 10415 in
   Experimental-Result.
3. **Given** a backend crashes, **When** the request is pending, **Then** the
   node completes it with DIAMETER_UNABLE_TO_COMPLY (5012).
4. **Given** a backend does not answer before its configured deadline,
   **When** the deadline expires, **Then** the node completes it with
   DIAMETER_TOO_BUSY (3004).

### User Story 3 - Originate network requests (Priority: P2)

As a backend author, I can originate a Diameter request through the node and
receive its answer using the same routing available to relayed traffic.

**Why this priority**: Hosted applications need server-initiated transactions
such as Cancel-Location, without bypassing the node's routing controls.

**Independent Test**: Have the test HSS originate a Cancel-Location-Request
toward the test MME and verify the answer returns to the backend.

**Acceptance Scenarios**:

1. **Given** a backend issues an allowed request, **When** the node routes it,
   **Then** existing peer eligibility, routing and failover rules apply.
2. **Given** no eligible route or peer exists, **When** a backend-originated
   request is sent, **Then** the failure is surfaced to the backend and is
   not reported as a successful send.

### User Story 4 - Handle duplicates in middleware (Priority: P1)

As an operator, I need retransmitted requests to be handled once by the
backend so that duplicate network deliveries do not repeat application work.

**Why this priority**: Middleware terminates requests and is responsible for
duplicate handling, while relay and proxy roles must continue forwarding
duplicates.

**Independent Test**: Send two requests with the same Origin-Host and
End-to-End Identifier while the first is pending, then repeat after the
answer is cached and after the configured window.

**Acceptance Scenarios**:

1. **Given** duplicate handling is enabled and an original request is in
   flight, **When** a duplicate arrives with either T-flag value, **Then** the
   backend is called once and both requests receive the same answer.
2. **Given** a completed request is still in the configured duplicate window,
   **When** a matching request arrives, **Then** its stored answer is returned
   without a second backend delivery.
3. **Given** the duplicate window has expired, **When** a matching request
   arrives, **Then** it is treated as a new request.
4. **Given** the duplicate store is full, **When** a new entry is added,
   **Then** the oldest entry is evicted and an event is emitted.
5. **Given** the duplicate store is full and every entry is in flight,
    **When** another request arrives, **Then** it is rejected with
    DIAMETER_TOO_BUSY (3004) and no in-flight request is evicted.
6. **Given** duplicate handling is disabled on a binding, **When** a matching
    request arrives, **Then** each request is delivered independently.
7. **Given** the node restarts, **When** a formerly duplicated request
   arrives, **Then** the request is treated as new because duplicate state is
   volatile.
8. **Given** a request is handled in relay or proxy mode, **When** a duplicate
   arrives, **Then** it is forwarded and the T flag is preserved; middleware
   deduplication is not applied.

### Edge Cases

- A binding refers to an unavailable backend, duplicates a local identity or
  conflicts with an application owned by another identity.
- The backend returns an invalid, incomplete or mismatched answer, or returns
  after its deadline has already completed the request.
- A backend failure and timeout occur close together; the request must still
  complete once.
- An in-flight duplicate arrives just as the original completes or its entry
  expires.
- The duplicate store is full while concurrent requests are being inserted.
- The duplicate store is full with only in-flight entries; no in-flight
  record is evicted and a new request receives DIAMETER_TOO_BUSY (3004).
- A retransmission arrives after restart, when volatile duplicate history is
  absent.
- A configured duplicate window exceeds four minutes or a duplicate setting
  is invalid.
- Failure rates cross the alarm raise and clear thresholds repeatedly.
- A malformed or unauthorized request must not reach a backend.
- A backend-originated request has no eligible route or receives a routing
  failure.

## Requirements

### Functional Requirements

- **FR-001**: Operators MUST be able to bind an in-node backend to a local
  Diameter identity and one or more Application-Ids.
- **FR-002**: The node MUST advertise the applications assigned to each
  hosted identity and deliver locally addressed matching requests only to
  their configured backend.
- **FR-003**: Local delivery MUST occur only after peer admission, screening
  and validation permit the request. When F25 overload control is available,
  local delivery MUST honor its decision; F13 MUST NOT implement separate
  overload control.
- **FR-004**: A backend MUST be able to answer with a complete message, a
  Result-Code or an Experimental-Result. The node MUST construct a valid
  correlated answer; a 3GPP error code 5001 MUST be represented as an
  Experimental-Result with Vendor-Id 10415.
- **FR-005**: A backend MUST be able to originate requests through the
  existing routing path, with normal eligibility, failover and error
  reporting.
- **FR-006**: A backend crash MUST result in DIAMETER_UNABLE_TO_COMPLY
  (5012), and exceeding its configured answer deadline MUST result in
  DIAMETER_TOO_BUSY (3004), where a valid answer can be formed. A request
  MUST NOT be completed more than once.
- **FR-007**: A binding MUST specify whether middleware duplicate handling is
  enabled and whether the backend also performs application-level duplicate
  detection.
- **FR-008**: When enabled, duplicate requests MUST be correlated by
  Origin-Host and End-to-End Identifier regardless of the T flag. A duplicate
  of an in-flight request MUST NOT be delivered again and MUST receive the
  original answer. A duplicate within the configured completed-answer window
  MUST receive the stored answer; after expiry it MUST be treated as new. When
  duplicate handling is disabled, matching requests MUST each be delivered.
- **FR-009**: The duplicate window MUST be configurable and no greater than
  four minutes. The global duplicate store MUST contain no more than 10,000
  in-flight and completed entries. When full, it MUST evict the oldest
  completed answer; if all entries are in flight, it MUST reject a new request
  with DIAMETER_TOO_BUSY (3004) rather than evict an in-flight record. The
  store MUST not survive restart.
- **FR-010**: Duplicate elimination MUST apply only to middleware requests.
  Relay and proxy requests MUST continue to be forwarded with the T flag
  preserved.
- **FR-011**: The node MUST emit structured events for request delivery,
  backend answer, backend failure, deadline expiry, in-flight duplicate join,
  stored duplicate answer, duplicate-store eviction, duplicate-store-full
  rejection and backend-originated request send.
- **FR-012**: The node MUST raise a major backend-failing alarm for a backend
  with at least 5 failures or timeouts in a rolling 60-second window and clear
  it when the rate falls below 2 in a rolling 60-second window. Every
  transition MUST be logged.
- **FR-013**: Events and alarms MUST exclude message payloads, AVP values,
  subscriber identifiers and authentication material.
- **FR-014**: Invalid backend configuration MUST be rejected without a
  partially applied binding or capability advertisement.
- **FR-015**: The existing test HSS MUST serve Update-Location and
  Authentication-Information through the middleware, reject an unknown IMSI
  with Experimental-Result 5001 (Vendor-Id 10415), originate a
  Cancel-Location-Request to the test MME, and handle an in-flight duplicate
  ULR with a single backend delivery and identical answers.

### Key Entities

- **Backend binding**: A configured relationship between a local Diameter
  identity, supported applications and the in-node backend responsible for
  them, including deadline and duplicate policy.
- **Backend request**: A validated application request delivered to a backend
  and its eventual answer or failure outcome.
- **Duplicate record**: A volatile record keyed by Origin-Host and
  End-to-End Identifier, representing an in-flight request or a completed
  answer within its configured retention window.
- **Backend health condition**: A backend-specific failure/timeout rate
  condition that raises or clears the major alarm.

## Success Criteria

### Measurable Outcomes

- **SC-001**: Every permitted request for a configured hosted application is
  delivered to its assigned backend, and no rejected request reaches a
  backend.
- **SC-002**: The test HSS completes the Update-Location and
  Authentication-Information flows, returns the specified unknown-IMSI error,
  and completes an originated Cancel-Location flow.
- **SC-003**: For an in-flight duplicate test, exactly one backend invocation
  occurs and every duplicate receives the original outcome.
- **SC-004**: Backend crashes and deadline expiries produce their specified
  error answers, and no request is completed more than once.
- **SC-005**: Duplicate state is bounded, oldest-first eviction is observable,
  and restart clears stored duplicate state.
- **SC-006**: No relay or proxy duplicate is suppressed by F13.
- **SC-007**: All required backend events and alarm transitions are observable
  without exposing Diameter payloads or sensitive application values.

## Assumptions

- Backend applications are part of the node's release and are selected from
  configured, available backend implementations; remote backends are covered
  by F16.
- The common edge pipeline is authoritative. F13 does not bypass or reorder
  admission, screening, validation or controls introduced by later
  increments. Overload control is introduced by F25 and is honored when
  available; F13 does not implement it independently.
- The per-backend answer deadline is bounded by the local service's protocol
  timing requirements and is configurable.
- A duplicate window defaults to four minutes and can be configured shorter;
  it never exceeds RFC 6733's End-to-End Identifier uniqueness period.
- Duplicate state is intentionally in-memory only; following restart, a
  retransmission may be delivered to the backend again.
- F13 does not define application session state, affinity, or durable backend
  state.

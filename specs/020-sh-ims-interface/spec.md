# Feature Specification: Sh IMS Application-Server Interface

**Feature Branch**: `Not created`

**Created**: 2026-11-19

**Status**: Draft

**Input**: User description: Add the Sh interface of 3GPP TS 29.328 and TS
29.329 in relay, proxy and middleware roles, inside the home network. Sh
connects IMS application servers to the HSS (UDR/UDA, PUR/PUA, SNR/SNA,
PNR/PNA); HSS-initiated notifications (PNR) are routed to the application
server named in Destination-Host. Dh and SLF functionality are out of F20
scope. User-Data carries subscriber profile data and is never logged in clear
and masked in captures; Public-Identity and MSISDN are subscriber identifiers.
Acceptance: data read (UDR), update (PUR), subscription (SNR) and notification
(PNR) flows pass between a test application server and a test HSS through the
node; no unmasked subscriber data appears in logs or captures.

**Refinement**: [F20 increment brief](../../docs/increments/F20.md).

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Exchange application-server requests with the HSS (Priority: P1)

As an IMS application server operator, I need to read and update subscriber
data and subscribe to data-change notifications through the home-network
Diameter node so that my application can use HSS data without a direct
connection to each HSS.

**Why this priority**: UDR, PUR, and SNR are the application-server-initiated
Sh procedures required for data retrieval, update, and subscription.

**Independent Test**: Exercise UDR/UDA, PUR/PUA, and SNR/SNA with test
application-server and HSS peers through the relay and proxy roles.

**Acceptance Scenarios**:

1. **Given** an authorized application server and an eligible HSS, **When**
   the application server sends UDR, PUR, or SNR, **Then** the HSS receives
   the request and its corresponding answer returns to the application
   server.
2. **Given** relay or proxy service is selected, **When** each of UDR, PUR,
   and SNR is exercised, **Then** the request and corresponding answer
   complete without delivery to an unauthorized HSS.
3. **Given** an optional AVP not interpreted by the node, **When** the
   request is relayed or proxied, **Then** the AVP is not silently removed
   where the protocol permits it to be forwarded.

---

### User Story 2 - Deliver HSS notifications to the named application server (Priority: P1)

As an HSS operator, I need a push notification to reach the application
server identified by the HSS so that profile changes are delivered to the
intended consumer.

**Why this priority**: PNR is the HSS-initiated Sh procedure and must be
delivered in the reverse direction from the other requested flows.

**Independent Test**: Send PNR from a test HSS to a named test application
server and verify the PNA returns to the HSS.

**Acceptance Scenarios**:

1. **Given** a valid PNR with an authorized named application server,
   **When** the HSS sends the notification, **Then** only that application
   server receives it and its PNA returns to the HSS.
2. **Given** the named application server is reachable through a configured
   and authorized intermediate Diameter agent, **When** PNR is routed,
   **Then** the original Destination-Host is preserved and no other
   application server receives the notification.
3. **Given** the named application server is unavailable or no authorized
   path exists, **When** PNR is processed, **Then** the node does not send
   it to a different application server and applies the applicable
   protocol-defined failure outcome.

---

### User Story 3 - Provide Sh service through a local HSS backend (Priority: P1)

As an operator hosting an in-node HSS service, I need the node to deliver
allowed Sh requests to that service and return its answers, while allowing
the HSS service to originate notifications, so that locally hosted HSS
functionality participates in the same Sh interface.

**Why this priority**: The middleware role is part of F20 and must support
both application-server requests and HSS-originated notifications.

**Independent Test**: Use a test HSS backend to answer UDR, PUR, and SNR
and to originate PNR to a test application server.

**Acceptance Scenarios**:

1. **Given** an allowed UDR, PUR, or SNR addressed to the local HSS service,
   **When** the backend provides a valid answer, **Then** the corresponding
   answer returns to the requesting application server.
2. **Given** the HSS backend originates PNR to a named application server,
   **When** the application server answers with PNA, **Then** that answer
   returns to the backend that originated the notification.
3. **Given** an HSS backend has subscriber or subscription state,
   **When** requests and notifications are processed, **Then** that state
   remains authoritative at the HSS and the node does not create its own
   Sh subscription or recipient state.
4. **Given** the backend fails, times out, or supplies an invalid answer,
   **When** a request is processed, **Then** the requester does not receive
   a success-shaped response for the failure.

### Edge Cases

- A PNR missing its required Destination-Host is not forwarded; the node
  follows the applicable protocol error or discard behavior.
- A named application server that is unauthorized, differently addressed,
  or unavailable never causes delivery to another application server.
- Malformed, denied, unroutable, or unsupported requests do not reach a
  forbidden destination and are not reported as successfully delivered.
- Unknown mandatory AVPs follow protocol-defined error handling. Optional
  extensions outside the reviewed core set are not silently stripped in
  relay or proxy roles.
- User-Data remains redacted in all node-managed capture modes, including
  the audited mode that may unmask subscriber identifiers.
- Backend failure, timeout, or invalid answers never produce fabricated
  success.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The node MUST support UDR/UDA, PUR/PUA, SNR/SNA, and PNR/PNA
  in relay, proxy, and middleware roles.
- **FR-002**: The node MUST route each HSS-originated PNR to its named
  Destination-Host. It MAY use only configured and authorized intermediate
  Diameter agents, MUST preserve the original Destination-Host, and MUST
  NOT deliver the request to another application server.
- **FR-003**: The node MUST return each valid Sh answer to the peer or local
  HSS service associated with the corresponding request.
- **FR-004**: In middleware role, an HSS service MUST be able to answer
  UDR, PUR, and SNR and originate PNR. The HSS service, not the node, MUST
  remain authoritative for subscriber data and subscription decisions.
- **FR-005**: The node MUST NOT maintain Sh subscription or recipient state.
- **FR-006**: The node MUST apply the existing admission, authorization,
  validation, and routing policy before delivering Sh requests. Malformed,
  denied, unsupported, or unroutable requests MUST NOT be reported as
  successful delivery or reach a forbidden destination.
- **FR-007**: Relay and proxy handling MUST NOT silently remove optional
  Sh extension AVPs that are outside the reviewed core set when protocol
  rules permit forwarding them. Unsupported mandatory AVPs MUST receive
  the applicable protocol-defined handling.
- **FR-008**: The value of User-Data MUST NOT appear in logs, traces,
  metrics, or exports and MUST be redacted in every node-managed capture
  mode. Public-Identity and MSISDN MUST be masked in logs and traces and
  in default captures. They MAY be unmasked in capture only through the
  explicit, time-limited, audited exception defined by the capture policy.
  Authentication material MUST never be exposed in clear.
- **FR-009**: Metric labels MUST use bounded configured values and MUST
  NOT contain subscriber identifiers or other network-supplied values.
- **FR-010**: Sh handling MUST reuse existing routing, screening,
  validation, and backend events and alarms. F20 MUST NOT add a
  Sh-specific event or alarm, and diagnostics MUST NOT contain AVP values
  or application payloads.
- **FR-011**: The feature MUST be verifiable with local test application
  servers, HSS peers, and a local HSS service. Independent interoperability
  is optional evidence and is not required for acceptance.

### Configuration

F20 introduces no Sh-specific configuration. It uses the existing controls
and the generic intermediate-agent designation approved during implementation:

| Existing control | F20 use | Default and change behavior |
|---|---|---|
| Application support | Enable Sh by associating Application-Id `16777217` with its Sh application definition | Sh is unavailable when not configured; changing supported applications follows the existing restart-required behavior |
| Routes and default route | Select eligible destinations using the existing realm/Application-Id routing policy | Routes default to an empty list; route changes follow the existing hot-apply behavior |
| Peer authorization | Permit only authorized realms, applications, and commands | Missing authorization denies; policy changes follow the existing hot-apply behavior |
| Peer `transit_agent` designation | Identify a Diameter agent eligible as an intermediate on an applicable route; designation does not grant authorization | Defaults to false; changes are warm and retire the peer revision |
| Local HSS service binding | Deliver locally addressed Sh requests to the configured HSS service | No binding means no local HSS delivery; binding changes follow the existing cold-change behavior |

The absence of applicable authorization MUST continue to deny the request.

### Logging and Alarms

| Existing event or alarm | Trigger and safe context |
|---|---|
| `diameter.routing.selected`, `diameter.routing.forwarded` | Eligible selection and forwarding; configured route and peer context only |
| `diameter.routing.failover`, `diameter.routing.rejected` | Alternate attempt or failed routing; bounded reason and permitted result context |
| `diameter.screening.rejected`, `diameter.validation.failed` | Authorization or validation failure; bounded peer, action, and safe reason |
| F13 backend lifecycle events | Backend delivery, answer, deadline, or failure; configured backend and bounded outcome |
| `backend_failing` alarm | Existing F13 threshold and clear rules for the configured backend |

No Sh-specific event or alarm is introduced. Events contain bounded
operational context only; AVP values, User-Data, and message payloads are
excluded.

### Security and Privacy

User-Data is classified as sensitive subscriber-profile content and remains
redacted in every node-managed capture mode. Public-Identity and MSISDN are
subscriber identifiers: their values are masked in logs and traces and in
default captures. Unmasked capture of those identifiers is allowed only
under the explicit, time-limited, audited capture exception. Authentication
material is never exposed in clear. Unclassifiable sensitive capture
content follows the existing fail-closed redaction policy.

### Scope Boundaries

F20 covers only Sh in the home network. Dh, SLF, and Ph functionality,
production HSS storage and provisioning, external REST backends, and new
capture or observability infrastructure are out of scope.

### Dependencies

F20 depends on F19 for the preceding IMS application work and F17 for
privacy-safe observability and capture acceptance. F6 routing, F12
screening, F13 middleware, and F10 configuration remain existing
ownership boundaries; this specification does not claim their separate
acceptance is complete.

## Key Entities *(include if feature involves data)*

- **Sh request and answer**: One of the UDR/UDA, PUR/PUA, SNR/SNA, or
  PNR/PNA exchanges, correlated between its requester and responder.
- **Application server**: The Sh client that requests subscriber data,
  updates data, subscribes to notifications, or receives a PNR.
- **Home subscriber server**: The authoritative source of subscriber data
  and subscription decisions; it may be reached as a peer or provided as a
  local service.
- **Subscriber identity**: Public-Identity or MSISDN, treated as
  subscriber-sensitive data in diagnostics.
- **Subscriber profile**: User-Data and its verified nested content,
  protected as sensitive data in diagnostics and captures.
- **Notification destination**: The application server named by
  Destination-Host in an HSS-originated PNR.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: All four Sh procedures complete successfully in each of the
  three roles, covering all 12 procedure-role combinations with the
  corresponding answer returned to its requester.
- **SC-002**: Every tested PNR reaches only its named, authorized
  application server; zero tested PNR requests are delivered to a
  differently addressed or unauthorized application server.
- **SC-003**: In all tested failure cases, malformed, denied, unsupported,
  unavailable, or invalid-answer conditions produce the applicable
  protocol-defined failure outcome and zero success-shaped responses.
- **SC-004**: Across all tested diagnostic outputs, zero User-Data markers
  appear in logs, traces, metrics, or exports; User-Data is redacted in
  100% of node-managed capture modes; subscriber identifiers are masked
  except during the authorized capture exception; and zero authentication
  material is exposed in clear.
- **SC-005**: In every tested middleware PNR exchange, the answer returns
  to the HSS service that originated the request, and the node retains no
  Sh subscription or recipient state.

## Assumptions

- The feature targets 3GPP TS 29.328 and TS 29.329 Release 19; exact
  document versions and clause references are verified before planning.
- The four listed command pairs are the F20 core procedure set. Optional
  Sh extensions outside the reviewed core set are deferred; optional AVPs
  are not silently stripped in relay or proxy.
- The HSS owns subscriber and subscription state. The node only routes
  messages or delivers them to the configured local HSS service.
- Existing configuration and policy controls are sufficient; F20 adds
  no Sh-specific configuration, events, or alarms.
- F17's actual privacy-safe capture and trace behavior and F19's
  prerequisite work must be accepted before F20 claims full acceptance.
- Dh, SLF, and Ph are not part of F20. Independently implemented
  interoperability is optional and is not a prerequisite for acceptance.

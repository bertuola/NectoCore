# Feature Specification: S13/S13' Equipment Identity Check

**Feature Branch**: `Not created`

**Created**: 2026-11-18

**Status**: Draft

**Input**: User description: "Add the S13 and S13' interfaces of 3GPP TS
29.272 (MME or SGSN to the Equipment Identity Register, ME Identity Check
with ECR/ECA) in relay, proxy and middleware roles, routed inside the home
network with the routing model of F6. The IMEI and IMEISV carried in ECR are
subscriber-sensitive data and are masked in logs, traces and captures. In
the middleware role, an EIR backend answers with an Equipment-Status
(whitelisted, blacklisted or greylisted). Log events and alarms follow the
existing routing events. Acceptance: an ECR from a test MME reaches a test
EIR through the node and the ECA returns to the MME; with the middleware
role, a test EIR backend answers; no IMEI appears unmasked in logs or
captures."

**Refinement**: [F18 increment brief](../../docs/increments/F18.md).

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Check equipment through an EIR (Priority: P1)

As an MME or SGSN operator, I need an authorized equipment-identity check to
reach the intended EIR and its answer to return to the requesting node, so
that S13 and S13' checks can use the controller's existing in-home routing.

**Why this priority**: Completing the ECR/ECA exchange is the primary purpose
of both interfaces.

**Independent Test**: Connect synthetic MME, SGSN and EIR peers; exercise
authorized S13 and S13' ECRs in relay and proxy roles and observe the
corresponding ECA at the originator.

**Acceptance Scenarios**:

1. **Given** an authorized MME and an eligible configured EIR route, **When**
   the MME sends a valid ECR in relay mode, **Then** the selected EIR receives
   the request with Application-Id `16777252` and Command-Code `324`, and its
   correlated ECA returns to that MME.
2. **Given** an authorized SGSN and an eligible configured EIR route,
   **When** the SGSN sends a valid S13' ECR, **Then** the request reaches
   only the selected EIR and its ECA returns to the SGSN.
3. **Given** a valid ECR whose configured role is proxy, **When** the node
   processes it, **Then** it follows the existing proxy-role behavior and
   returns the correlated ECA without altering fields beyond the changes
   permitted by the applicable Diameter specifications.
4. **Given** an unauthorized request or no eligible EIR route, **When** the
   request is received, **Then** it does not reach any EIR and the originator
   receives the applicable visible failure when a valid answer can be formed.
5. **Given** a malformed ECR, **When** it is received, **Then** it is not
   forwarded and only a protocol-valid error is returned when one can be
   formed.
6. **Given** a malformed correlated ECA, **When** it is received, **Then**
   it is discarded, the originating request receives a protocol-valid error
   when possible, and the request is not retried; an uncorrelated malformed
   ECA is discarded without an answer.
7. **Given** an ECR/ECA exchange, **When** its session state is checked,
   **Then** it follows the implicitly terminated-session behavior required by
   TS 29.272 and does not create application affinity.

### User Story 2 - Serve a check with an EIR backend (Priority: P1)

As an operator hosting the EIR function in middleware, I need an authorized
ECR delivered to the configured EIR backend and its equipment decision
returned to the requester, so that the node can provide the EIR role without
inventing or storing equipment policy.

**Why this priority**: A local EIR backend is the middleware form of the
feature and is explicitly required by the requested acceptance.

**Independent Test**: Bind a synthetic EIR backend to the S13 application,
send an authorized ECR, and compare the returned ECA's Equipment-Status with
the backend's answer.

**Acceptance Scenarios**:

1. **Given** middleware role selection and a valid ECR, **When** the common
   request checks permit local delivery, **Then** the configured EIR backend
   receives the request.
2. **Given** the backend returns each supported Equipment-Status, **When**
   the node constructs the ECA, **Then** the answer carries that same
   standardized status and returns to the ECR originator.
3. **Given** the backend fails, times out, or returns an invalid answer,
   **When** the node completes the request, **Then** it reports the existing
   backend failure outcome (5012 for backend failure or invalid answer;
   3004 for deadline expiry), emits the existing safe backend event/alarm
   behavior, and never substitutes an equipment status.
4. **Given** S13/S13' traffic succeeds or fails, **When** operational
   events and alarms are inspected, **Then** existing safe routing/backend
   behavior is used and no F18-specific alarm is introduced.

### User Story 3 - Protect equipment and subscriber data (Priority: P1)

As a subscriber and network operator, I need equipment identifiers to remain
protected in operational diagnostics, so that an equipment check does not
disclose sensitive identity data.

**Why this priority**: ECR carries equipment identity information that can
identify or track a subscriber's device.

**Independent Test**: Send synthetic ECRs containing unique IMEI, software
version, MEID and subscriber-identity markers; inspect emitted logs, traces
and persisted captures, including while an otherwise authorized unmasked
capture is active.

**Acceptance Scenarios**:

1. **Given** an ECR containing synthetic equipment or subscriber identifiers,
   **When** the node emits logs or events, **Then** original values are absent
   and only the established masking or omission behavior is used.
2. **Given** an ECR containing those identifiers, **When** a trace is
   recorded, **Then** the trace contains no identifier values.
3. **Given** a packet capture includes an ECR, **When** the capture is
   persisted, **Then** equipment and subscriber identifiers are not
   unmasked, even during an otherwise authorized unmasked-capture window.
4. **Given** F18 traffic contributes metrics or structured events, **When**
   those records are inspected, **Then** identifiers do not appear in metric
   labels or event fields and event outcomes use only the existing bounded
   allowlist.

### User Story 4 - Configure the in-home route safely (Priority: P2)

As a network operator, I need S13/S13' routes, role selection and local EIR
bindings to use the established configuration controls, so that equipment
checks cannot bypass peer authorization or become active from a partial
configuration.

**Why this priority**: Operators need the new application to fit the existing
configuration and security model without a separate, less controlled path.

**Independent Test**: Apply valid and invalid S13 route, role and backend
configurations, send synthetic ECRs, and verify both effective routing and
all-or-nothing configuration behavior.

**Acceptance Scenarios**:

1. **Given** a valid route and authorization policy for the S13 application
   and ECR command, **When** the configuration is committed, **Then** new
   requests use that complete configuration.
2. **Given** an invalid, stale or incomplete candidate, **When** it is
   submitted, **Then** it is rejected without partial publication or
   unintended permission.
3. **Given** different configured EIR destinations for different realms,
   **When** requests are received, **Then** each request follows the existing
   routing precedence and reaches only an eligible configured destination.

### Edge Cases

- The ECR has a missing mandatory AVP, an invalid value, an unrecognized
  optional AVP, or an unsupported mandatory AVP.
- A `Vendor-Specific-Application-Id` AVP is supplied even though TS 29.272
  prohibits it in S13/S13' commands.
- An ECA is malformed, cannot be correlated, or arrives after its request has
  completed.
- The peer is connected but not authorized for the application, command or
  relevant realm.
- The route resolves to no EIR, or every candidate EIR is ineligible.
- The middleware binding is missing, unavailable, or returns no usable
  status, an out-of-range status, or a malformed answer.
- `Terminal-Information` contains IMEI, Software-Version, or a
  3GPP2-MEID/other member not permitted by the S13 procedure; invalid input
  must not be forwarded, and privacy protection must still cover every
  identifier in malformed traffic.
- A capture is requested with the general unmasked-capture capability; F18
  equipment and subscriber identifiers must remain masked.
- A configuration update occurs while an ECR is in flight; that exchange
  must not mix policy or routing from different committed configurations.
- A repeated ECR arrives; the existing transaction and middleware duplicate
  rules apply, and the request must not be completed twice.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The system MUST support the S13 and S13' ME Identity Check
  request and answer pair, ECR/ECA, as defined by 3GPP TS 29.272 Release 19.
  The application MUST use Application-Id `16777252` and Command-Code `324`
  for both commands.
- **FR-002**: The system MUST route S13/S13' requests inside the home network
  using the established realm and Application-Id routing behavior. Routing
  MUST preserve existing destination precedence, peer eligibility and
  failover behavior.
- **FR-003**: Relay, proxy and middleware role selection MUST use the
  established role and peer-authorization policy. An ECR MUST NOT bypass
  authorization, screening, or message validation because its destination is
  an EIR or its application is S13.
- **FR-004**: In relay and proxy roles, a valid ECR MUST reach only an
  eligible configured EIR; its correlated ECA MUST return to the originating
  MME or SGSN. The node MUST preserve all request and answer fields except
  changes permitted or required by RFC 6733 and TS 29.272 for the selected
  role.
- **FR-005**: In middleware role, the node MUST deliver an authorized ECR to
  the configured EIR backend and return its valid equipment decision in an
  ECA. Supported Equipment-Status values MUST be the TS 29.272 values:
  `PERMITTEDLISTED (0)`, `PROHIBITEDLISTED (1)`, and `TRACKINGLISTED (2)`.
  The conventional descriptions whitelist, blacklist and greylist refer to
  those standardized values; they MUST NOT become a separate wire
  enumeration.
- **FR-006**: The node MUST NOT invent an Equipment-Status. An unavailable
  backend or invalid backend answer MUST fail with the existing backend
  failure outcome (DIAMETER_UNABLE_TO_COMPLY, 5012); a backend deadline
  expiry MUST fail with DIAMETER_TOO_BUSY (3004). An unsupported status MUST
  be treated as an invalid backend answer. No failure may complete the
  request with a success-shaped fallback.
- **FR-007**: The system MUST validate ECR and ECA messages against the
  supported TS 29.272 definitions. Invalid or unauthorized requests MUST
  NOT reach an EIR or backend. A malformed ECA MUST be discarded; when it is
  correlated with an outstanding ECR, that request MUST receive a
  standards-compliant error when one can be formed, without a retry. An
  uncorrelated malformed ECA MUST be discarded without answering an answer.
  The node MUST NOT send `Vendor-Specific-Application-Id` in an S13/S13'
  command and MUST ignore it if received, as required by TS 29.272 §7.2.2.
- **FR-008**: Equipment identifiers and subscriber identifiers in ECR,
  including IMEI, the Software-Version that can form an IMEISV, 3GPP2-MEID
  when present, and subscriber identity values, MUST be treated as sensitive.
  Logs MUST mask or omit original values; traces MUST omit identifier values;
  persisted captures MUST never contain unmasked values, including during an
  otherwise authorized unmasked-capture window.
- **FR-009**: F18 identifiers MUST NOT be used as metric labels. Structured
  events MUST use the existing allowlisted event fields and MUST NOT contain
  AVP values, equipment identifiers, subscriber identifiers, or message
  payloads.
- **FR-010**: F18 MUST use existing routing, backend and alarm behavior. It
  MUST NOT add an F18-specific alarm; middleware backend failures MUST use
  the existing backend failure alarm behavior, and routing outcomes MUST
  remain visible through the existing safe events.
- **FR-011**: Operators MUST be able to configure S13/S13' routes, role
  selection, peer authorization and local EIR bindings through the existing
  configuration authority. Invalid changes MUST be rejected atomically and
  MUST NOT silently authorize a peer or publish partial behavior.
- **FR-012**: ECR and ECA MUST use the `Auth-Session-State` behavior required
  by TS 29.272 for implicitly terminated sessions. The node MUST NOT add
  application session, affinity, or durable equipment-decision state for
  this feature.

### Key Entities

- **S13/S13' peer**: An MME or SGSN that sends equipment checks, or an EIR
  that receives them and returns answers.
- **Equipment Identity Check**: An ECR request and correlated ECA answer
  using Application-Id 16777252 and Command-Code 324.
- **Terminal information**: The ECR's terminal data; S13 requires IMEI and
  permits optional Software-Version. Other members such as 3GPP2-MEID are
  invalid for S13 but remain sensitive if found in malformed traffic.
- **Equipment status**: The EIR's standardized permitted-listed,
  prohibited-listed or tracking-listed result.
- **EIR backend binding**: The configured local EIR handler for middleware
  role requests.
- **S13 route and role policy**: The established route, role and authorization
  configuration that determines whether an ECR is relayed, proxied or
  delivered locally.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: 100% of valid, authorized synthetic S13 and S13' ECRs in the
  acceptance matrix reach only the intended eligible EIR, and 100% of their
  valid ECAs return to the correct MME or SGSN.
- **SC-002**: 100% of middleware tests for the three standardized
  Equipment-Status values return the same status selected by the configured
  EIR backend.
- **SC-003**: 100% of unauthorized, malformed, unroutable and ineligible
  destination tests result in zero requests reaching a forbidden EIR or
  backend.
- **SC-004**: Zero original IMEI, IMEISV-related, MEID or subscriber-identity
  markers appear in logs or persisted captures; traces contain zero such
  identifier values, including during an unmasked-capture window.
- **SC-005**: 100% of backend failure, timeout and invalid-answer tests
  produce an explicit failure, with no fabricated equipment decision and no
  duplicate request completion.
- **SC-006**: In an operator acceptance exercise, an operator can identify
  the selected route or backend, role and bounded outcome using documented
  configuration and safe diagnostics without access to raw equipment
  identifiers or message payloads.

## Assumptions

- The protocol baseline is 3GPP TS 29.272 Release 19. The ECR/ECA command
  pair uses Application-Id 16777252 and Command-Code 324, and serves both
  MME-to-EIR S13 and SGSN-to-EIR S13'. See the
  [official 3GPP TS 29.272 page](https://www.3gpp.org/dynareport/29272.htm).
- TS 29.272 Release 19 §§7.2.19-7.2.20 define ECR/ECA; §7.2.2 defines
  command and application identifiers; §§7.3.3-7.3.5 define
  Terminal-Information, IMEI and Software-Version; §7.3.51 defines
  Equipment-Status; §7.1.4 defines implicitly terminated sessions.
  RFC 6733 §§6.1-6.3 and §7 govern routing, relay/proxy behavior and
  responses. Planning must pin the exact official Release 19 version and
  produce dictionary traceability before implementation. TS 29.272 §7.2.2
  prohibits sending `Vendor-Specific-Application-Id` in these commands and
  requires a receiver to ignore it if present.
- Release 19 ECR carries mandatory Terminal-Information and the S13
  procedure requires IMEI, permits Software-Version, and restricts group
  members to those two AVPs. The generic group also defines 3GPP2-MEID, but
  it is invalid on S13; protect it if encountered in malformed traffic. IMEI
  plus Software-Version can reveal the IMEISV. There is no separate IMEISV
  AVP assumed by this specification. Treat these values and any subscriber
  identity in the request as sensitive.
- The Equipment-Status terms in the user description are conceptual
  descriptions of the standard values: whitelist means PERMITTEDLISTED,
  blacklist means PROHIBITEDLISTED, and greylist means TRACKINGLISTED.
- The EIR backend is the authority for equipment decisions. F18 does not
  create an equipment database, infer a status, or add equipment-specific
  persistent state.
- Existing configuration, peer authorization, routing, validation, backend
  failure, logging and alarm controls are reused. Existing dependency
  acceptance is not established by F18.
- The privacy requirement for F18 is stricter than a general unmasked
  capture permission: ECR equipment and subscriber identifiers remain
  masked in persisted captures in all capture modes.
- Linux remains the only supported deployment target. No new listener, OS
  service, or deployment secret is required unless planning establishes
  otherwise.

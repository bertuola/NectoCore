# Feature Specification: SLg Location Services Interface

**Feature Branch**: `Not created`

**Created**: 2026-11-20

**Status**: Draft

**Input**: Add the SLg interface of 3GPP TS 29.172 between the GMLC and the MME (Provide-Location PLR/PLA, Location-Report LRR/LRA) in relay, proxy and middleware roles. GMLC requests are routed to the MME named in Destination-Host; MME-initiated location reports are routed to the GMLC. Location estimates, velocity estimates and cell identities are location data: masked in logs, traces and captures. IMSI, MSISDN and IMEI are subscriber identifiers. Acceptance: a Provide-Location request from a test GMLC reaches a test MME and the answer with a location estimate returns; a Location-Report from the MME reaches the GMLC; no location estimate appears unmasked in logs or captures.

**Refinement**: [F21 roadmap entry](../../docs/project-plan.md#f21--slg-gmlc-to-mme-location-services).

## Clarifications

### Session 2026-11-20

- Q: May PLR or LRR travel through a different, authorized Diameter agent to reach its named MME or GMLC? → A: No fallback; named peer only.
- Q: What must middleware support for SLg backend-originated exchanges? → A: Both answer and originate.
- Q: May an audited unmasked-capture window reveal SLg location estimates or velocity values? → A: Never reveal location data.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Exchange Provide-Location with an MME (Priority: P1)

As a location-services operator, I need a GMLC Provide-Location request to
reach the authorized MME named in `Destination-Host` and its location answer
to return to the GMLC.

**Why this priority**: PLR/PLA is the primary GMLC-initiated location
procedure and is the main SLg acceptance flow.

**Independent Test**: Exercise synthetic PLR/PLA exchanges between an
authorized GMLC and MME through the relay and proxy roles.

**Acceptance Scenarios**:

1. **Given** an authorized GMLC and an eligible MME named by
   `Destination-Host`, **When** the GMLC sends PLR, **Then** that MME receives
   the request and its correlated PLA returns to the GMLC.
2. **Given** relay or proxy service is selected, **When** PLR/PLA is
   processed, **Then** only protocol-permitted role changes occur and the
   correlated answer returns to the originating GMLC.
3. **Given** a denied or unroutable PLR, **When** common edge checks
   complete, **Then** no unauthorized MME receives it and the originating
   GMLC receives an applicable visible failure or required discard outcome.

---

### User Story 2 - Route MME location reports to the GMLC (Priority: P1)

As a location-services operator, I need an MME-initiated Location-Report to
reach the GMLC identified for the report and receive the correlated answer.

**Why this priority**: LRR/LRA is the reverse-direction SLg procedure and
must not be delivered to an unintended location server.

**Independent Test**: Send a synthetic LRR from an authorized MME to a named
test GMLC and verify the correlated LRA.

**Acceptance Scenarios**:

1. **Given** an authorized MME and an eligible GMLC named by
   `Destination-Host`, **When** the MME sends LRR, **Then** that GMLC receives
   the report and the correlated LRA returns to the MME.
2. **Given** no eligible path to the named GMLC, **When** LRR is processed,
   **Then** no differently addressed GMLC receives it and the applicable
   protocol or routing failure outcome is used.
3. **Given** an LRR missing its required named destination or containing
   invalid mandatory content, **When** common validation runs, **Then** it is
   not forwarded and follows the standards-based error or discard behavior.

---

### User Story 3 - Provide SLg through local GMLC or MME backends (Priority: P1)

As an operator hosting location logic in the node, I need an authorized
SLg request delivered to the configured GMLC or MME backend and a valid
correlated answer returned to the other side.

**Why this priority**: Middleware support is required for local location
services participation in the same SLg interface.

**Independent Test**: Bind a test GMLC or MME backend and exercise allowed
PLR/PLA and LRR/LRA exchanges, including valid answers and failure paths.

**Acceptance Scenarios**:

1. **Given** middleware role selection and a locally addressed, authorized
   PLR or LRR, **When** common edge checks permit delivery, **Then** the
   configured backend receives the request.
2. **Given** a valid backend answer, **When** it is correlated to the original
   request, **Then** the corresponding PLA or LRA returns to the requester.
3. **Given** backend failure, timeout, invalid answer or an unavailable
   local binding, **When** the request completes, **Then** no fabricated
   success is returned and the existing middleware failure contract applies.
4. **Given** a local backend originates LRR or PLR, **When** the peer answers,
   **Then** the correlated answer returns to that backend.

---

### User Story 4 - Protect location and subscriber data (Priority: P1)

As a subscriber and network operator, I need location estimates, velocity,
cell identities and subscriber identifiers protected in node-managed
diagnostics and captures.

**Why this priority**: SLg carries precise or coarse location information
that can identify a person's whereabouts and is privacy-sensitive.

**Independent Test**: Send synthetic location and identity markers through
SLg exchanges and inspect actual logs, traces and persisted captures.

**Acceptance Scenarios**:

1. **Given** a location exchange containing synthetic IMSI, MSISDN, IMEI,
   location estimate or velocity markers, **When** logs or traces are
   inspected, **Then** those values are absent or masked according to the
   existing privacy policy.
2. **Given** a default packet capture contains SLg traffic, **When** persisted
   bytes and decoded content are inspected, **Then** location estimates,
   velocity estimates and cell or area identities are not unmasked.
3. **Given** an explicitly authorized, audited and time-limited unmasked
   capture window, **When** SLg location content is inspected, **Then**
   location estimates and velocity estimates remain protected; only subscriber
   identifier handling follows the existing privacy exception.
4. **Given** unknown or malformed content that cannot be safely classified,
   **When** capture is attempted, **Then** unredacted location or subscriber
   data is not persisted and the failure is visible.

### Edge Cases

- A PLR or LRR is missing a mandatory AVP, contains an invalid location
  request or answer, or includes an unsupported mandatory AVP.
- A location answer is malformed, cannot be correlated or arrives after the
  request is complete.
- A peer is connected but unauthorized for the SLg application, command or
  relevant realm.
- The selected MME or GMLC route has no eligible destination or is unavailable.
- PLR or LRR names a MME or GMLC that cannot be reached directly. The node
  MUST NOT forward through an intermediate peer; it follows the applicable
  routing failure outcome.
- The middleware binding is missing, unavailable or supplies an invalid answer.
- Optional SLg AVPs outside the reviewed core set are not silently removed in
  relay or proxy roles when protocol rules permit forwarding.
- A duplicate LRR or PLR follows the existing transaction and middleware
  duplicate behavior; relay and proxy do not suppress it through a
  middleware-only rule.
- A location estimate, velocity estimate or cell identity appears in malformed
  traffic or an unknown AVP; it must not be exposed by fail-open capture or
  diagnostic behavior.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The system MUST support Provide-Location (PLR/PLA) and
  Location-Report (LRR/LRA) for the SLg interface between GMLCs and MMEs
  according to 3GPP TS 29.172 Release 19.
- **FR-002**: GMLC-originated PLR requests MUST be routed only through
  configured, authorized and eligible MME destinations named or resolved
  according to the existing routing policy. PLR MUST NOT be forwarded through
  an intermediary to a differently addressed MME.
- **FR-003**: MME-originated LRR requests MUST be routed only to the
  configured, authorized GMLC named by `Destination-Host`; no differently
  addressed GMLC may receive the report and no intermediate peer may carry
  LRR to reach it.
- **FR-004**: Valid correlated PLA and LRA answers MUST return to the peer
  or local backend associated with the original request.
- **FR-005**: In middleware role, the system MUST deliver allowed PLR and
  LRR requests to an appropriate configured GMLC or MME backend and return
  valid backend answers. The middleware MUST also support PLR or LRR
  originated by the configured backend and correlate the peer answer back to
  that backend. The backend, not the node, owns location-service decisions
  and subscriber location state.
- **FR-006**: The system MUST apply existing admission, authorization,
  screening, validation and routing policy before forwarding SLg traffic.
  Malformed, denied, unsupported or unroutable requests MUST NOT be reported
  as successfully delivered or reach a forbidden destination.
- **FR-007**: Relay and proxy handling MUST preserve optional SLg AVPs outside
  the reviewed core set when protocol rules permit forwarding. Unsupported
  mandatory AVPs MUST receive the applicable protocol-defined handling.
- **FR-008**: Location estimates, velocity estimates and cell or area
  identities MUST be classified as location data and remain masked in logs,
  traces and all node-managed capture modes, including audited unmasked-
  capture windows. No exception may reveal location estimates or velocity
  estimates.
- **FR-009**: IMSI, MSISDN and IMEI MUST be classified as subscriber
  identifiers and masked in logs and traces and in default captures. Any
  unmasked identifier output MUST follow the existing explicit, time-limited
  and audited capture exception.
- **FR-010**: Authentication material, if present in accepted or opaque
  content, MUST never appear in clear in logs, traces, metrics, exports or
  captures.
- **FR-011**: Metric labels MUST use only bounded configured values and MUST
  NOT contain subscriber identifiers or location data.
- **FR-012**: SLg handling MUST reuse existing routing, screening,
  validation and backend events and alarms. F21 MUST NOT introduce a
  new SLg-specific event or alarm, and diagnostics MUST NOT contain AVP
  values or application payloads.
- **FR-013**: The feature MUST be verifiable with local test GMLC and MME
  peers and a local GMLC or MME backend. Independent interoperability is
  optional evidence and is not an acceptance prerequisite.

### Configuration

F21 introduces no SLg-specific configuration. It uses existing controls:

| Existing control | F21 use | Default and change behavior |
|---|---|---|
| Application support | Enable SLg by associating its Application-Id with the reviewed SLg application definition | SLg is unavailable when not configured; supported-application changes follow the existing cold-change behavior |
| Routes and default route | Select eligible GMLC or MME destinations using existing realm and Application-Id routing policy | Routes default to an empty list; route changes follow the existing hot-apply behavior |
| Peer authorization | Permit only authorized realms, applications and commands | Missing authorization denies; authorization changes follow the existing hot-apply behavior |
| Local location backend binding | Deliver locally addressed SLg requests to the configured GMLC or MME backend | No binding means no local delivery; binding changes follow the existing cold-change behavior |

The absence of applicable authorization MUST continue to deny the request.

### Logging and Alarms

| Existing event or alarm | Trigger and safe context |
|---|---|
| `diameter.routing.selected`, `diameter.routing.forwarded` | Eligible selection and forwarding; configured route and peer context only |
| `diameter.routing.failover`, `diameter.routing.rejected` | Alternate attempt or routing failure; bounded reason and permitted result context |
| `diameter.screening.rejected`, `diameter.validation.failed` | Authorization or validation failure; bounded peer, action and safe reason |
| Existing backend lifecycle events | Backend delivery, answer, deadline or failure; configured backend and bounded outcome |
| Existing backend-failure alarm | Existing threshold and clear rules for the configured backend |

No SLg-specific event or alarm is introduced. Events contain bounded
operational context only; AVP values, location estimates and message payloads
are excluded.

### Security and Privacy

Location estimates, velocity estimates and cell or area identities are
protected location data. IMSI, MSISDN and IMEI are subscriber identifiers.
Authentication material is never exposed in clear. Node-managed logs,
traces, metrics, exports and captures must follow the fail-closed redaction
policy for unknown or unclassifiable sensitive content.

### Scope Boundaries

F21 covers SLg between GMLCs and MMEs in relay, proxy and middleware roles.
It does not implement SLh, production location database or positioning
policy, external REST backends, new capture infrastructure or independent
interoperability acceptance.

### Dependencies

F21 depends on F20 for the preceding application-interface work and on F17
for privacy-safe observability and capture acceptance. F6 routing, F12
screening, F13 middleware and F10 configuration remain existing ownership
boundaries; F21 does not claim their separate acceptance is complete.

## Key Entities *(include if feature involves data)*

- **SLg request and answer**: A PLR/PLA or LRR/LRA exchange correlated
  between the requesting and responding Diameter peers or backends.
- **GMLC**: The gateway mobile location center that requests or receives
  location information.
- **MME**: The mobility management entity that provides location support or
  sends location reports.
- **Subscriber identifier**: An IMSI, MSISDN or IMEI value that identifies
  or can correlate a subscriber or device.
- **Location result**: A location estimate, velocity estimate or cell or area
  identity protected as location data.
- **Named destination**: The GMLC or MME Destination-Host that identifies
  the intended receiver.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: PLR/PLA completes successfully in relay, proxy and middleware
  roles, with the location answer returned to the originating GMLC in at
  least 100% of positive local test scenarios.
- **SC-002**: LRR/LRA completes successfully in relay, proxy and middleware
  roles, with the answer returned to the originating MME in at least 100%
  of positive local test scenarios.
- **SC-003**: Every tested denied, malformed or unroutable PLR/LRR reaches
  zero forbidden MME or GMLC destinations.
- **SC-004**: Inspecting at least three persisted capture and diagnostic
  artifacts for positive SLg exchanges reveals zero unmasked location
  estimates and zero unmasked synthetic IMSI, MSISDN or IMEI values.
- **SC-005**: Backend failure, timeout and invalid-answer tests produce zero
  fabricated success answers and follow the existing failure contract.
- **SC-006**: Independent interoperability remains optional and may be used
  only as supplementary evidence; local acceptance is complete from
  synthetic peers and backends.

## Assumptions

- The planned SLg Application-Id and command definitions will be verified
  against 3GPP TS 29.172 Release 19 and the pinned OTP Diameter dictionary
  compiler before implementation.
- Existing relay, proxy, routing, screening and middleware mechanisms remain
  the ownership boundaries for delivery; F21 does not replace them.
- GMLCs and MMEs may be connected as peers or represented by configured
  in-node backends for middleware acceptance.
- The exact Release 19 document version and detailed clause citations will
  be recorded during planning.

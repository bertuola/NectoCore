# Feature Specification: SLh Location Routing Interface

**Feature Branch**: `022-slh-location-routing`

**Created**: 2026-11-20

**Status**: Draft

**Input**: Add the SLh interface of 3GPP TS 29.173 between the GMLC and the HSS (LCS-Routing-Info RIR/RIA), used by the GMLC to find the node currently serving a subscriber before sending SLg requests, in relay, proxy and middleware roles, inside the home network. IMSI and MSISDN are subscriber identifiers; the serving-node identities returned in RIA are internal topology and are never exposed beyond the home network. Acceptance: an LCS-Routing-Info request from a test GMLC reaches a test HSS and the answer naming the serving MME returns; the GMLC then reaches that MME over SLg (F21) through the node.

**Refinement**: [F22 roadmap entry](../../docs/project-plan.md#f22--slh-gmlc-to-hss-location-routing).

## Clarifications

### Session 2026-11-20

- Q: How should RIA's serving-node result lead to the subsequent SLg request? → A: GMLC sends separate PLR.
- Q: May the HSS or an SLh backend originate RIR/RIA exchanges? → A: Backend answers RIR only.
- Q: May an audited unmasked-capture window reveal HSS-returned serving-node identities? → A: Never reveal topology.
- Q: Which serving-node types must F22 accept in RIA and subsequent SLg routing? → A: MME only.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Resolve the serving node for a location request (Priority: P1)

As a GMLC operator, I need to query the HSS for the node currently serving a
subscriber so that I can send the corresponding SLg request to the correct
MME.

**Why this priority**: RIR/RIA is the core SLh routing-information exchange
and enables the GMLC-to-MME SLg flow.

**Independent Test**: Exercise synthetic RIR/RIA between an authorized GMLC
and HSS through relay and proxy roles.

**Acceptance Scenarios**:

1. **Given** an authorized GMLC and an eligible HSS, **When** the GMLC sends
   RIR for a subscriber, **Then** the HSS receives the request and the
   correlated RIA returns the serving-node identity.
2. **Given** relay or proxy role selection, **When** RIR/RIA is processed,
   **Then** only protocol-permitted role changes occur and the answer returns
   to the originating GMLC.
3. **Given** an unauthorized or unroutable RIR, **When** common edge checks
   complete, **Then** no forbidden HSS receives it and an applicable visible
   failure or required discard outcome is returned.

---

### User Story 2 - Continue resolved subscriber location over SLg (Priority: P1)

As a GMLC operator, I need the MME returned by RIA to remain the destination
for the subsequent SLg request so that F21 location handling reaches the
actual serving node.

**Why this priority**: SLh exists to route RIR to the HSS and supply a
serving-node identity that is consumed by the existing SLg flow.

**Independent Test**: Complete RIR/RIA to an HSS-backed synthetic MME identity
and then issue a synthetic PLR through F21 to that MME.

**Acceptance Scenarios**:

1. **Given** RIA identifies an authorized and reachable serving MME,
   **When** the GMLC sends the subsequent SLg PLR, **Then** the node routes
   the PLR to that MME and returns its correlated PLA.
2. **Given** RIA identifies an unknown, unauthorized or unreachable serving
   node or names a node type other than MME, **When** the GMLC attempts
   subsequent SLg delivery, **Then** no differently addressed MME receives
   the request and the applicable failure is returned.
3. **Given** the RIA serving-node identity differs in text from the
   configured node identity, **When** the node compares identities, **Then**
   existing Diameter identity normalization is used without exposing or
   changing the identity beyond the role-permitted behavior.

---

### User Story 3 - Serve SLh through a local HSS backend (Priority: P1)

As an operator hosting HSS location-routing logic in the node, I need an
authorized RIR delivered to the configured HSS backend and a valid RIA
returned to the GMLC.

**Why this priority**: Middleware support is required for local HSS
participation in the same SLh interface.

**Independent Test**: Bind a test HSS backend, send RIR, receive RIA naming
a synthetic serving MME, and exercise valid and failure outcomes.

**Acceptance Scenarios**:

1. **Given** middleware role selection and a locally addressed, authorized
   RIR, **When** common edge checks permit delivery, **Then** the configured
   HSS backend receives the request.
2. **Given** a valid backend RIA, **When** it identifies an authorized serving
   MME, **Then** the correlated RIA returns to the GMLC and no location
   routing state is stored by the node.
3. **Given** backend failure, timeout, invalid answer or an unavailable local
   binding, **When** RIR is processed, **Then** no fabricated success or
   serving-node identity is returned.
4. **Given** the backend originates no separate routing update, **When**
   subsequent SLg delivery occurs, **Then** F21 performs only that current
   routing decision and does not treat the RIA as a durable affinity binding.

### User Story 4 - Protect subscriber and topology identities (Priority: P1)

As a GMLC and HSS operator, I need subscriber identifiers and HSS-returned
serving-node identities protected in node-managed diagnostics and captures.

**Why this priority**: RIR/RIA carries IMSI/MSISDN and internal network
topology that must not be disclosed beyond the home network.

**Independent Test**: Send synthetic IMSI/MSISDN and serving-MME markers
through RIR/RIA and inspect logs, traces, captures, metrics and exports.

**Acceptance Scenarios**:

1. **Given** RIR/RIA contains synthetic subscriber and serving-node markers,
   **When** node-managed logs or traces are inspected, **Then** original
   identifier and topology values are absent or masked.
2. **Given** RIA is captured in default mode, **When** persisted capture bytes
   and decoded content are inspected, **Then** IMSI/MSISDN and serving-node
   identities are not unmasked.
3. **Given** an explicitly authorized, audited and time-limited capture
   window, **When** SLh subscriber or topology content is inspected,
   **Then** only existing policy may permit subscriber-identifier handling;
   HSS-returned serving-node identities remain permanently protected.
4. **Given** unknown or malformed content that cannot be classified safely,
   **When** capture is attempted, **Then** no unmasked subscriber or topology
   bytes are persisted and the failure is visible.

### Edge Cases

- RIR omits or duplicates IMSI/MSISDN or required routing fields.
- RIA omits, duplicates or names an unauthorized serving node.
- RIA names a node that is not directly configured, is not reachable, or is
  not an MME.
- A peer is authorized for a realm or application but not for RIR/RIA.
- The HSS backend is unavailable or returns an invalid answer.
- Optional SLh AVPs outside the reviewed core set are present.
- A duplicate RIR is processed; existing transaction and middleware duplicate
  behavior applies without creating routing affinity or subscriber state.
- Subscriber or topology values appear in malformed or unknown AVPs; capture
  and diagnostics fail closed rather than persisting raw values.
- RIA data is received from an external or home-boundary peer; internal
  topology must not be forwarded beyond the home network.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The system MUST support LCS-Routing-Info RIR/RIA according to
  3GPP TS 29.173 Release 19 between GMLCs and HSSs in applicable relay,
  proxy and middleware roles.
- **FR-002**: GMLC-originated RIR requests MUST be routed only to configured,
  authorized and eligible HSS destinations.
- **FR-003**: Valid correlated RIA answers MUST return to the GMLC or local
  HSS backend associated with the original RIR.
- **FR-004**: RIA serving-node identities MUST be usable for the subsequent
  existing SLg route only as the result used by the GMLC to send a separate
  PLR to an authorized, configured and eligible MME; OpenDSC MUST NOT
  store a cross-request mapping or substitute a serving node.
- **FR-005**: OpenDSC MUST NOT retain an RIA result as durable subscriber,
  affinity or routing state. F21 routing remains the decision owner for the
  subsequent SLg request.
- **FR-006**: In middleware role, an authorized RIR MUST be delivered to the
  configured HSS backend and a valid RIA returned. The HSS backend, not
  OpenDSC, owns subscriber routing decisions. F22 MUST NOT require the backend
  to originate RIR or RIA exchanges.
- **FR-007**: The system MUST apply existing admission, authorization,
  screening, validation and routing policy before forwarding or delivering
  SLh traffic. Malformed, denied, unsupported or unroutable traffic MUST NOT
  reach a forbidden destination or be reported as successfully delivered.
- **FR-008**: Relay and proxy handling MUST preserve optional SLh AVPs outside
  the reviewed core set when protocol rules permit forwarding. Unsupported
  mandatory AVPs MUST receive the applicable protocol-defined handling.
- **FR-009**: IMSI and MSISDN MUST be classified as subscriber identifiers and
  masked in logs and traces and in default captures. Any unmasked identifier
  output MUST follow the existing explicit, time-limited and audited capture
  exception.
- **FR-010**: Serving-node identities returned in RIA MUST be classified as
  internal topology and MUST NOT be exposed in logs, traces, metrics, exports
  or any node-managed capture mode, including audited unmasked-capture
  windows. No exception may reveal serving-node topology.
- **FR-011**: Authentication material, if present in accepted or opaque
  content, MUST never appear in clear in logs, traces, metrics, exports or
  captures.
- **FR-012**: Metric labels MUST use only bounded configured values and MUST
  NOT contain subscriber identifiers or serving-node topology.
- **FR-013**: SLh handling MUST reuse existing routing, screening, validation
  and backend events and alarms. F22 MUST NOT introduce a SLh-specific event
  or alarm.
- **FR-014**: The feature MUST be verifiable with local test GMLC and HSS
  peers and a local HSS backend, plus an end-to-end synthetic RIR/RIA to
  F21 SLg flow. Independent interoperability is optional.

### Configuration

F22 introduces no SLh-specific configuration. It uses existing controls:

| Existing control | F22 use | Default and change behavior |
|---|---|---|
| Application support | Enable SLh by associating its Application-Id with the reviewed SLh application definition | SLh is unavailable when not configured; application changes follow the existing cold-change behavior |
| Routes and default route | Select eligible GMLC or HSS destinations using existing realm and Application-Id routing policy | Routes default to an empty list; route changes follow hot-apply behavior |
| Peer authorization | Permit only authorized realms, applications and commands | Missing authorization denies; authorization changes follow hot-apply behavior |
| Local HSS backend binding | Deliver locally addressed RIR requests to the configured HSS backend | No binding means no local delivery; binding changes follow cold behavior |

The absence of applicable authorization MUST continue to deny the request.

### Logging and Alarms

| Existing event or alarm | Trigger and safe context |
|---|---|
| `diameter.routing.selected`, `diameter.routing.forwarded` | Eligible selection and forwarding; configured route and peer context only |
| `diameter.routing.failover`, `diameter.routing.rejected` | Alternate attempt or routing failure; bounded reason and permitted result context |
| `diameter.screening.rejected`, `diameter.validation.failed` | Authorization or validation failure; bounded peer, action and safe reason |
| Existing backend lifecycle events | Backend delivery, answer, deadline or failure; configured backend and bounded outcome |
| Existing backend-failure alarm | Existing threshold and clear rules for the configured backend |

No SLh-specific event or alarm is introduced. Events contain bounded
operational context only; AVP values, subscriber identifiers and serving-node
topology are excluded.

### Security and Privacy

IMSI and MSISDN are subscriber identifiers. HSS-returned serving-node identities
are internal topology. Both classes are protected in node-managed diagnostics
and captures. Unknown or unclassifiable sensitive content follows the existing
fail-closed privacy policy. Authentication material is never exposed in clear.

### Scope Boundaries

F22 covers SLh in the home network between GMLCs and HSSs in relay, proxy and
middleware roles. It does not implement SLg itself, SLF/Dh/Ph functionality,
production HSS routing state, external REST backends, new capture infrastructure
or independent interoperability acceptance.

### Dependencies

F22 depends on F21 for the downstream SLg route and F17 for privacy-safe
observability and capture. F6 routing, F10 configuration, F12 screening and
F13 middleware remain existing ownership boundaries; F22 does not claim their
separate acceptance is complete.

## Key Entities *(include if feature involves data)*

- **SLh request and answer**: A correlated RIR/RIA exchange between a GMLC
  and HSS or local HSS backend.
- **GMLC**: The location center that requests the identity of the node
  currently serving a subscriber.
- **HSS**: The authoritative routing-information source that returns the
  subscriber's serving node.
- **Subscriber identifier**: An IMSI or MSISDN identifying the subscriber.
- **Serving node**: The MME identity returned by RIA and consumed
  only as the next routing decision for the subsequent SLg request.
- **Serving-node route result**: A request-local routing result, never an
  OpenDSC-held affinity or persistent subscriber binding.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: RIR/RIA completes successfully in relay, proxy and middleware
  roles in at least 100% of positive local test scenarios.
- **SC-002**: In 100% of tested positive end-to-end scenarios, RIA names an
  authorized serving MME and the subsequent F21 PLR reaches that MME and
  returns the correlated PLA.
- **SC-003**: Every tested denied, malformed or unroutable RIR/RIA reaches
  zero forbidden HSS or serving-node destinations.
- **SC-004**: Inspecting at least three persisted capture and diagnostic
  artifacts reveals zero unmasked IMSI/MSISDN values and zero unmasked
  serving-node identities.
- **SC-005**: Backend failure, timeout and invalid-answer tests produce zero
  fabricated RIA success or serving-node values.
- **SC-006**: Independent interoperability remains optional and may be used
  only as supplementary evidence.

## Assumptions

- The planned SLh Application-Id and RIR/RIA command definitions will be
  verified against 3GPP TS 29.173 Release 19 and the pinned OTP dictionary
  compiler before implementation.
- SLh handling is stateless at the application level and uses no OpenDSC
  affinity or subscriber-routing store.
- The end-to-end scenario assumes F21 SLg implementation and test peers are
  available, but F22 does not alter or broaden F21 routing behavior.
- The exact Release 19 document version and detailed clause citations are
  planning verification items.

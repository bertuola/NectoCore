# Feature Specification: Cx IMS Interface

**Feature Branch**: `Not created`

**Created**: 2026-11-19

**Status**: Draft

**Input**: Add the Cx interface of 3GPP TS 29.228 and TS 29.229 in relay,
proxy and middleware roles, inside the home network, using the F6 routing
model. Cx connects the I-CSCF and S-CSCF to the HSS (UAR/UAA, SAR/SAA,
LIR/LIA, MAR/MAA, RTR/RTA and PPR/PPA); HSS-initiated requests (RTR, PPR)
are routed to the authorized S-CSCF named in Destination-Host. Dx and SLF
functionality are out of F19 scope. Private and public user identities are
subscriber identifiers; authentication material is never logged or
captured in clear. Acceptance: registration, location query and
HSS-initiated RTR/PPR flows pass between synthetic CSCFs and HSS through
the node; a test middleware HSS backend answers; sensitive data is
protected in logs and captures.

**Refinement**: [F19 increment brief](../../docs/increments/F19.md).

## Clarifications

### Session 2026-11-19

- Q: Should the local HSS backend also originate Cx deregistration and profile-update requests to the named S-CSCF? → A: Yes; acceptance requires the test backend to originate and complete both RTR/RTA and PPR/PPA.
- Q: How should the node respond when the local HSS backend returns an invalid Cx answer? → A: Return base Result-Code 5012 when a valid, standards-permitted answer can be formed; otherwise follow the required protocol outcome.
- Q: What should the HSS receive when a valid RTR or PPR cannot reach its named S-CSCF? → A: Follow F6 routing failures, including 3002 for an ineligible matching route or timeout-triggered exhaustion, 3003 for no matching route, and preservation of the first triggering peer error after error-triggered exhaustion; mandatory protocol rules take precedence. The later Cx-specific recognized-realm route-miss decision in FR-004 supersedes the general no-match 3003 outcome.
- Q: How much of a grouped Cx authentication field should captures replace with zeros? → A: Recursively zero every contained value at its original length, preserving field headers and group structure; fail closed if safe classification or redaction is impossible.
- Q: Should acceptance test registration as one connected scenario for the same synthetic subscriber, rather than only testing its Cx messages separately? → A: Yes; require a connected registration scenario involving UAR, MAR and SAR for the same synthetic subscriber as well as individual command tests.

### Planning decision 2026-11-19

- Q: When the named S-CSCF is not directly reachable, may the node route through a configured intermediate Diameter agent to reach it? → A: Yes; allow explicitly classified and authorized intermediate agents while preserving the named destination, but never send the request to another S-CSCF.
- Q: How should F19 handle an RTR that has no Destination-Host? → A: Fail closed without forwarding; return an applicable protocol-permitted error when possible, otherwise follow the required discard behavior.
- Q: For a Cx request addressed only to a realm, what should a backend deadline or full duplicate store return? → A: Use base 5012 conservatively; retain 3004 when the request names the local server. This is a Cx-specific exception to F13, subject to valid answer construction and mandatory protocol rules.
- Q: How should the RTR dictionary handle the conflict between TS 29.229 section 5.5 and its published RTR grammar? → A: Require Destination-Host explicitly and document the discrepancy; verify the dictionary and wire behavior before acceptance.
- Q: How many Session-Id AVPs should an RTA carry despite TS 29.229 Release 19 clause 6.1.10 listing two? → A: Carry exactly one Session-Id matching the RTR, following RFC 6733 section 6.2 answer correlation and the earlier 1..1 dictionary reference. Record the Release 19 source discrepancy; this local decision is not evidence of a formal correction or full conformance.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Exchange CSCF-originated Cx requests (Priority: P1)

As an IMS operator, I need CSCFs and HSSs to exchange Cx messages through
the node so registration and terminating-session location follow the home
network's routing policy.

**Why this priority**: Registration and location are the primary requested
CSCF-originated flows.

**Independent Test**: Exchange synthetic UAR/UAA, MAR/MAA, SAR/SAA and
LIR/LIA with an HSS through relay and proxy roles.

**Acceptance Scenarios**:

1. **Given** an authorized CSCF and an eligible HSS, **When** the CSCF
   sends UAR, MAR, SAR or LIR, **Then** the HSS receives the request and
   the correlated answer returns to the originating CSCF.
2. **Given** an allowed relay or proxy exchange, **When** the request and
   answer pass through the node, **Then** the selected role makes only
   protocol-permitted changes.
3. **Given** an unavailable destination, **When** the request is routed,
   **Then** F6 precedence, eligibility and bounded retry rules apply; no
   unauthorized or unconfigured peer receives it.
4. **Given** a denied, malformed or unsupported request, **When** it is
   processed, **Then** no forbidden HSS receives it and it follows the
   applicable screening and protocol error or discard rules.
5. **Given** a synthetic subscriber undergoing registration, **When** the
   connected initial-registration example exercises UAR, MAR, a second UAR
   and SAR in that order through relay and proxy, **Then** each correlated
   answer returns to the originating CSCF. This is the example in
   TS 29.228 Figure A.4.1.1, not a requirement on every registration.

### User Story 2 - Route HSS-initiated Cx requests (Priority: P1)

As an IMS operator, I need HSS-initiated deregistration and profile updates
to reach the addressed S-CSCF so the correct serving node can act on them.

**Why this priority**: RTR and PPR travel in the opposite direction from
the primary CSCF-originated requests.

**Independent Test**: Send synthetic RTR and PPR requests from an authorized
HSS to a named S-CSCF and inspect the correlated answers and denied targets.

**Acceptance Scenarios**:

1. **Given** an authorized S-CSCF named by Destination-Host, **When** the
   HSS sends RTR or PPR, **Then** that S-CSCF receives the request and
   the correlated RTA or PPA returns to the HSS.
2. **Given** no permitted path to the named S-CSCF, **When** the HSS sends
   RTR or PPR, **Then** no other S-CSCF receives the request and the
   applicable F6 failure is returned when a valid answer can be formed,
   subject to mandatory protocol rules.
3. **Given** an explicitly classified, authorized intermediate Diameter
   agent and no protocol condition requiring 3002,
   **When** the HSS sends RTR or PPR, **Then** the node may forward through
   that agent with Destination-Host unchanged. Unclassified intermediates
   and other S-CSCFs are ineligible.
4. **Given** an RTR without Destination-Host, **When** it is processed,
   **Then** no peer receives it; the node returns an applicable
   protocol-permitted error when possible, or follows required discard
   behavior, and reports the failure without payload data.
5. **Given** a transport failure and no possible alternate path to the
   fixed destination, **When** RFC 6733 section 5.5.4 applies, **Then**
   the node returns a protocol-error answer with Result-Code 3002 and does
   not retry through another peer.

### User Story 3 - Answer Cx through a local HSS backend (Priority: P1)

As an operator hosting an in-node HSS backend, I need authorized Cx
requests delivered to that backend and its answers returned to the CSCF.

**Why this priority**: The middleware role and a test backend are explicit
acceptance requirements.

**Independent Test**: Bind a synthetic HSS backend and exercise allowed
requests, valid answers and backend failure paths.

**Acceptance Scenarios**:

1. **Given** a locally addressed, authorized UAR, SAR, LIR or MAR, **When**
   common edge checks allow it, **Then** the configured backend receives it
   and its valid answer returns to the CSCF.
2. **Given** a backend crash or missed answer deadline, **When** a valid
   answer can be formed, **Then** the requester receives base Result-Code
   5012 for a crash; for a deadline it receives 3004 if the request names
   the local server or 5012 if it is addressed only to the realm. Neither
   case produces a fabricated success.
3. **Given** a duplicate request, **When** middleware duplicate handling
   is enabled, **Then** the existing F13 policy applies. Relay and proxy
   do not eliminate duplicates on the middleware's behalf.
4. **Given** an invalid backend answer, **When** it is handled, **Then**
   it is not returned to the requester; a valid, standards-permitted
   base Result-Code 5012 is returned when possible, and otherwise the required
   protocol outcome applies. A payload-free failure event is emitted.
5. **Given** an authorized S-CSCF named by Destination-Host, **When** the
   test HSS backend originates RTR or PPR, **Then** that S-CSCF receives the
   request and the backend receives the correlated RTA or PPA; no other
   S-CSCF receives the request.
6. **Given** the duplicate store is full of in-flight entries, **When** a
   new Cx request is addressed to the local server or only to its realm,
   **Then** it receives 3004 or base 5012 respectively when a valid answer
   can be formed; no in-flight entry is evicted or backend invoked.

### User Story 4 - Protect IMS data (Priority: P1)

As an operator, I need private and public IMS identities and authentication
material protected in node-managed diagnostics and captures.

**Why this priority**: Authentication material must never be exposed in
clear, and subscriber identities require privacy controls.

**Independent Test**: Send synthetic identity, profile and authentication
markers through Cx exchanges and inspect actual logs, traces, metric labels,
exports and persisted, decoded captures.

**Acceptance Scenarios**:

1. **Given** an exchange containing sensitive markers, **When** logs,
   traces and metric labels are inspected, **Then** they expose no
   subscriber identities, profiles or authentication material.
2. **Given** a default capture, **When** its persisted bytes and decoded
   content are inspected, **Then** subscriber identities and profiles are
   masked and authentication material is zeroed before persistence.
3. **Given** an explicitly authorized, audited, time-limited unmasked
   subscriber capture, **When** its output is inspected, **Then**
   profiles remain protected and authentication material remains zeroed;
   any permitted identity unmasking follows the F17 privacy contract.
4. **Given** unknown or malformed content that cannot be safely classified
   or redacted, **When** capture is attempted, **Then** unredacted sensitive
   bytes are not persisted and the failure is visible.
5. **Given** a safely parsed grouped authentication field with nested
   values, **When** a default or unmasked subscriber capture is written,
   **Then** every contained leaf value is replaced by same-length zeros
   while its field headers and group structure remain intact.

### User Story 5 - Operate Cx safely (Priority: P2)

As an operator, I need configuration changes and operational notifications
to follow the existing controls so that I can diagnose failures without
exposing subscriber data.

**Why this priority**: Safe configuration and diagnostics are necessary for
operating the feature, but do not define its message flows.

**Independent Test**: Apply valid and invalid Cx configuration changes,
roll back a valid change, and inspect routing and backend failure events.

**Acceptance Scenarios**:

1. **Given** a working configuration, **When** an invalid update is
   submitted, **Then** it is rejected and the active configuration remains
   unchanged.
2. **Given** a previously applied valid change, **When** the operator rolls
   it back, **Then** the complete prior configuration is restored.
3. **Given** selected, forwarded, rejected or failed Cx traffic, **When**
   applicable routing and backend notifications are inspected, **Then**
   they follow the existing event and alarm contracts and contain no
   application payloads or sensitive values.

### Edge Cases

- HSS-originated RTR/PPR must not reach an unauthorized or differently
  addressed S-CSCF, including when the named S-CSCF is unavailable.
- A malformed or uncorrelated answer must not be answered as a request or
  complete an unrelated transaction. A correlated malformed answer must
  follow the applicable validation and error contract.
- Backend failure, deadline expiry and duplicates follow the F13 middleware
  contract. Invalid backend answers produce 5012 where valid and permitted,
  or the required protocol outcome otherwise; failures never produce a
  successful answer.
- Capture redaction fails closed on unknown or malformed content, and
  authentication material remains protected in every capture mode.
- Cx and Dx share an application identifier and command set. Excluding
  Dx-specific functionality does not itself establish a wire-level
  classifier or filtering rule.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The system MUST support Cx UAR/UAA, SAR/SAA, LIR/LIA,
  MAR/MAA, RTR/RTA and PPR/PPA in the applicable relay and proxy roles.
- **FR-002**: The system MUST return valid correlated answers to the
  originating requester and apply only protocol-permitted role changes.
  An RTA MUST contain exactly one Session-Id matching the corresponding
  RTR; this is the F19 resolution of the duplicate Session-Id entry in
  TS 29.229 Release 19 clause 6.1.10, not a claim that the source text was
  formally corrected.
- **FR-003**: The system MUST route HSS-originated RTR and PPR to the
  authorized S-CSCF identified by Destination-Host and MUST NOT deliver
  those requests to another S-CSCF. A non-destination next hop is eligible
  only if explicitly classified as an intermediate Diameter agent and
  authorized by the existing edge controls; Destination-Host MUST remain
  unchanged. Unclassified next hops MUST NOT be used as intermediates.
  An RTR without Destination-Host MUST NOT be forwarded; the node MUST
  report the failure without payload data and return an applicable
  protocol-permitted error when possible, otherwise following required
  discard behavior.
- **FR-004**: The system MUST use F6 routing precedence, peer eligibility
  and bounded failover for Cx, subject to FR-003 and applicable standards.
  An unauthorized or unconfigured peer MUST NOT receive a request. For
  RTR/PPR routing failures, F6's outcomes include 3002 when a matching
  route has no eligible peer or timeout-triggered retries exhaust. For Cx,
  an unrecognized realm with no route returns 3003; a recognized realm
  with no matching route or default returns 3002, rather than F6's general
  no-match 3003. Error-triggered exhaustion preserves the first triggering
  peer error; mixed retries follow the initial trigger.
  A retransmission of an unacknowledged request after transport failure
  MUST set T. A retry triggered by a valid error answer MUST NOT newly
  set T; preserve T if it was set on the incoming forwarded request
  (RFC 6733 section 3).
  When no alternate path to the fixed destination is possible after a
  transport failure, RFC 6733 section 5.5.4 requires a protocol-error
  answer with Result-Code 3002 rather than retry through another peer.
  Mandatory protocol rules take precedence, and a local error is returned
  only when a valid answer can be formed.
- **FR-005**: The system MUST apply existing admission, authorization,
  screening and standards-based validation before delivery. Denied,
  unsupported and malformed requests MUST NOT reach a forbidden target.
  Protocol errors that require a response MUST take precedence over a
  screening discard. If no valid response can be formed, the node MUST
  discard or terminate only as the applicable protocol requires.
  Screening actions and malformed-message outcomes MUST follow the
  applicable F12 and protocol contracts.
- **FR-006**: Malformed answers MUST NOT receive an answer or complete an
  unrelated transaction. A malformed answer correlated to an outstanding
  relayed or proxied request MUST be discarded without retry and the
  request completed with a standards-compliant local error when possible,
  consistent with F12. The local error is base Result-Code 5012 for
  the original request, without copying Failed-AVP data from the answer.
- **FR-007**: The system MUST deliver allowed locally addressed Cx requests
  to the configured HSS backend and return its valid correlated answers.
  The backend supplies application decisions and authentication material.
  The backend MUST also be able to originate RTR and PPR through the F13
  request path, subject to FR-003 and the existing edge controls.
- **FR-008**: Backend failure, deadline and duplicate handling MUST follow
  the existing F13 contract. An invalid backend answer MUST NOT be returned
  to the requester; the node MUST emit a payload-free failure event and
  return base Result-Code 5012 when it can form a valid answer and the
  standards permit it, otherwise applying the required protocol outcome.
  A backend crash MUST produce base Result-Code 5012 when a valid answer
  can be formed. For a missed deadline or a duplicate store full of
  in-flight entries, Cx MUST return 3004 when the request names the local
  server and base 5012 when it has only Destination-Realm, provided a
  valid answer can be formed and the result is permitted. This Cx-specific
  exception supersedes F13's general 3004 rule; other applications are not
  changed. A request MUST NOT complete more than once. Base Result-Code 5012
  is distinct from the Cx
  Experimental-Result-Code of the same number.
- **FR-009**: Private and public IMS identities MUST be classified as
  subscriber identifiers, including User-Name, Public-Identity and
  identity-bearing Line-Identifier.
  SIP-Auth-Data-Item, SIP-Authenticate, SIP-Authorization,
  Confidentiality-Key, Integrity-Key, SIP-Authentication-Context,
  SIP-Digest-Authenticate, Digest-HA1 and Alternate-Digest-HA1 MUST be
  classified as authentication-sensitive. User-Data MUST be classified as
  subscriber-profile data. Other subscriber profiles and authentication
  material, including nested and inherited fields, MUST be classified and
  protected.
- **FR-010**: Logs, traces and metric labels MUST NOT expose subscriber
  identities, profiles, authentication material or application payloads.
  Authentication material MUST NOT be exported in clear.
- **FR-011**: Node-managed captures MUST mask subscriber identifiers and
  profiles by default, zero authentication material with same-length
  replacement before persistence, and fail closed when content cannot
  safely be classified or redacted. Profiles MUST remain protected in
  unmasked subscriber captures. For grouped authentication fields, the
  system MUST recursively replace every contained leaf value with
  same-length zeros while preserving field headers and group structure.
  Any exception for unmasked subscriber capture MUST be explicitly
  authorized, time-limited and audited under F17, and MUST NOT expose
  authentication material in clear.
- **FR-012**: Configuration updates MUST be validated and applied
  atomically; invalid updates MUST leave the active generation unchanged
  and rollback MUST restore a complete prior generation.
- **FR-013**: Operational events and alarms MUST follow existing routing,
  screening and backend contracts with bounded, payload-free fields.
- **FR-014**: The feature MUST provide standards traceability, synthetic
  peer and backend tests, malformed-input and redaction tests,
  denied-target assertions and Linux release evidence before acceptance.
- **FR-015**: F19 MUST implement Cx only. Dx and SLF functionality are out
  of scope; F19 MUST NOT claim Cx-specific Dx or SLF support. This boundary
  does not add a generic Diameter classifier or change generic handling.
- **FR-016**: Cx operation and conformance acceptance MUST use SCTP as
  required by TS 29.229 section 5.4. Cx application-format messages MUST use
  `NO_STATE_MAINTAINED` and MUST NOT contain Authorization-Lifetime or
  Session-Timeout, consistent with TS 29.229 section 5.3. Generic
  protocol-error answers follow their applicable base-protocol grammar.

### Acceptance Coverage

| Requirement | Acceptance coverage |
|---|---|
| FR-001–FR-002 | US1 AC1–2 and AC5; US2 AC1; SC-001 |
| FR-003–FR-004 | US2 AC1–5; US3 AC5–6; SC-002–SC-003 |
| FR-005–FR-006 | US1 AC4; US2 AC4–5; US3 AC4; SC-002 and SC-007 |
| FR-007–FR-008 | US3 AC1–6; SC-003 |
| FR-009–FR-011 | US4 AC1–5; SC-004–SC-005 |
| FR-012–FR-013 | US5 AC1–3; SC-006 and SC-008 |
| FR-014 and FR-016 | SC-001–SC-009, including the SCTP and message-format checks in SC-009 |
| FR-015 | Scope boundary: no Cx-specific Dx or SLF success claim; generic Diameter handling remains unchanged. |

<a id="deferred-postponed-cx-avp-extensions"></a>

### Deferred Cx AVP Extensions

The following optional AVP extensions are postponed beyond F19. This is a
deferral, not a permanent removal; their support may be planned in a later
increment. F19 does not generate them, interpret their application
semantics, or provide feature-specific handling or acceptance tests for
them:

| Deferred area | AVPs |
|---|---|
| Diameter priority and load/overload reporting | `DRMP`, `Load`, `Load-Type`, `Load-Value`, `SourceID`, `OC-Reg-Timer-Ext` |
| Additional SIP digest and access-line data | `Alternate-Digest-Algorithm`, `Alternate-Digest-HA1`, `Line-Identifier` |
| P-CSCF and S-CSCF restoration data | `Failed-PCSCF`, `PCSCF-FQDN`, `PCSCF-IP-Address`, `P-CSCF-Subscription-Info`, `Registration-Time-Out` |

The final row is specifically related to IMS restoration procedures in
Release 19 TS 23.380, including S-CSCF restoration data and P-CSCF
subscription data. It postpones these listed optional AVPs, not the whole
`SCSCF-Restoration-Info` group or all Cx restoration procedures. The
priority/load and digest/access-line rows are separate extensions and are
not all TS 23.380 recovery AVPs. F19 does not claim TS 23.380 restoration
support.

This deferral does not waive generic Diameter behavior: relay and proxy
roles MUST NOT silently strip an AVP received in a message. They may forward
it only as permitted by the base protocol and the applicable role; an
unsupported mandatory AVP follows the required protocol error behavior.
Middleware MUST NOT claim to support an operation whose success depends on
a deferred extension. These AVPs remain subject to the existing privacy
rules: unclassifiable content MUST NOT be logged or persisted in a capture,
and authentication-sensitive data MUST never be exposed in clear.
`Failed-AVP` and its applicable error-answer behavior are not deferred.

### Key Entities

- **CSCF and HSS**: Authorized IMS peers that originate or receive Cx
  requests and correlated answers.
- **Cx route**: Configured routing policy and eligible peers used for
  request delivery and bounded failover.
- **HSS backend**: Configured local provider of Cx responses; not a
  production HSS database.
- **Sensitive IMS data**: Private/public identities, subscriber profiles
  and authentication material carried in Cx messages.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: All four synthetic CSCF-originated command pairs and both
  HSS-originated pairs complete with correct correlated answers in relay
  and proxy acceptance tests. A connected registration scenario exercises
  UAR, MAR, UAR and SAR in that order for the same synthetic subscriber in
  each role.
- **SC-002**: In all tested HSS-originated cases, no unauthorized or
  differently addressed S-CSCF receives the request. F6 failover tests
  never select an unauthorized or unconfigured peer. Tested routing
  failures return the applicable F6 outcome, subject to protocol rules.
  Tests cover an explicitly classified authorized intermediate and prove
  that an unclassified peer is not used as an intermediate. A hostless RTR
  reaches no peer and produces the specified failure outcome. A
  recognized-realm route miss returns 3002; an unrecognized realm with no
  route returns 3003. Tests distinguish a transport retransmission with
  T set, an error-triggered retry with initially clear T still clear,
  and a correlated malformed answer that causes one local 5012 and no retry.
- **SC-003**: The synthetic middleware backend answers each agreed
  CSCF-originated request type and originates both RTR/RTA and PPR/PPA
  successfully to the named S-CSCF; tested crashes, deadlines and invalid
  answers never produce a successful answer, and invalid answers produce
  the specified failure and a payload-free event. Deadline and full-store
  tests cover both named-host 3004 and realm-only base 5012.
- **SC-004**: Zero synthetic identity, profile or authentication markers
  appear in inspected logs, trace attributes or metric labels, and no
  authentication marker appears in clear in exports. Default captures
  mask identity and profile markers and replace authentication markers
  with same-length zeros. In both capture modes every tested grouped
  authentication leaf is zeroed at its original length with headers and
  group structure preserved. Unmasked subscriber captures keep profiles
  protected and authentication markers zeroed.
- **SC-005**: All tested malformed or unclassifiable capture cases persist
  zero unredacted sensitive bytes and report the failure.
- **SC-006**: All tested invalid configuration updates leave the active
  configuration unchanged, and rollback restores a complete prior
  generation.
- **SC-007**: In all tested denied, malformed and no-route cases, zero
  forbidden targets receive a request.
- **SC-008**: All tested Cx routing and backend events and alarm transitions
  follow their applicable existing contracts and expose zero synthetic
  payload or sensitive-data markers.
- **SC-009**: Required synthetic Cx acceptance flows pass over SCTP, and
  every tested application-format message obeys the specified session-state
  and forbidden-AVP rules.

## Assumptions

- F6 routing, F10 configuration, F12 screening, F13 middleware and F17
  privacy capabilities are dependencies, not claims that their acceptance
  is complete. Unavailable capture or tracing evidence blocks F19
  acceptance.
- The target is the home network and the supported Linux release. Dx, SLF,
  a production HSS and subscriber database are not delivered by F19.
- The standards baseline is Release 19 TS 29.228 version 19.2.0 and
  TS 29.229 version 19.1.0, with TS 23.228 version 19.8.0 for Stage-2
  context. Verify command grammar, conditional rules, error behavior,
  transport and role-specific changes against those versions.
- Complete the standards-derived sensitive-AVP inventory and verify
  grouped, profile and extension-field capture treatment before
  implementation.
- Privacy guarantees apply to node-managed diagnostics and captures, not
  independent packet sniffers or unencrypted transport traffic.
- A configured, authenticated intermediate agent is trusted to forward
  toward the unchanged named destination. The node controls its own next
  hop, not the independent agent's subsequent forwarding decisions.
- Synthetic data is used for testing. External interoperability is optional
  supplementary evidence, not a substitute for local acceptance gates.

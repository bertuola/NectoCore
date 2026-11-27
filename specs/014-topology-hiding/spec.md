# Feature Specification: Topology Hiding

**Feature Branch**: `014-topology-hiding`

**Created**: 2026-11-18

**Status**: Draft

**Input**: User description: Add topology hiding for traffic toward roaming partners, per GSMA IR.88. Define transformation rules per application and direction for every identity-bearing AVP, including Origin-Host, Route-Record, Proxy-Host inside Proxy-Info, Error-Reporting-Host, Session-Id host components, Destination-Host, and application-specific host AVPs. Pseudonyms are deterministic, reversible, valid Diameter identities, and identify the key needed for rotation. Retain old keys for a configurable period longer than partner host-name retention. Document key generation, storage, rotation, backup and recovery; losing all key copies leaves pseudonyms unresolvable. Restore pseudonyms after restart, including server-initiated Cancel-Location and Insert-Subscriber-Data. An unresolvable pseudonym results in DIAMETER_UNABLE_TO_DELIVER. Preserve loop detection for the node's own identity. Enable hiding per partner in runtime configuration. Emit identity hidden, pseudonym resolved, pseudonym unresolvable, and key rotated events; operator logs may include the internal host and pseudonym but never keys. Raise a major alarm when resolution failures exceed a configured rate. Acceptance requires no internal host leakage in attach, location-update, and cancel-location flows, and successful delivery of CLR addressed to a pseudonym after restart and key rotation. Refinement decision: Origin-Realm and Destination-Realm remain unchanged.

## Clarifications

### Session 2026-11-18

- Q: Should the same internal host receive a different pseudonym for each roaming partner? → A: Yes; use a distinct, stable pseudonym per partner.
- Q: If a partner's answer contains a pseudonym the node cannot resolve, how should the node handle that answer? → A: Discard it; return DIAMETER_UNABLE_TO_DELIVER (3002) to the correlated requester when possible, otherwise discard and log it.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Hide internal host identities (Priority: P1)

As a roaming-network operator, I need partner-facing Diameter traffic to hide
internal host names so that interconnect partners cannot discover internal
network topology.

**Why this priority**: Preventing topology disclosure is the core security
outcome of F14.

**Independent Test**: Enable hiding for one partner and exercise synthetic
S6a/S6d attach, location-update, and cancel-location flows. Inspect every
forwarded AVP for the configured internal host identities and verify that
realm AVPs are unchanged.

**Acceptance Scenarios**:

1. **Given** hiding is enabled for a partner and application, **When** an
   outbound request or answer contains a configured internal host identity,
   **Then** the partner receives a valid pseudonym in each covered AVP.
2. **Given** an outbound message contains a Session-Id with an internal host
   as its leading component, **When** it is sent to the partner, **Then** the
   host component is hidden and the remaining Session-Id components are
   preserved.
3. **Given** an application-specific AVP is defined to carry a host identity,
   **When** traffic for that application is sent to a partner with hiding
   enabled, **Then** that AVP is transformed according to its direction rule.
4. **Given** Origin-Realm or Destination-Realm is present, **When** the
   message is transformed, **Then** the realm value remains unchanged.
5. **Given** the same internal host is sent to two different partners,
   **When** hiding is enabled for both, **Then** each partner receives its
   own stable pseudonym and cannot correlate the identities by comparing
   pseudonym values.

### User Story 2 - Route requests addressed to pseudonyms (Priority: P1)

As a roaming partner, I need to use a previously received pseudonym in a
request and have it reach the correct internal host, including after node
restart and key rotation.

**Why this priority**: Partners may retain host identities and initiate
requests later; hiding is useful only if those requests can still be resolved.

**Independent Test**: Send a synthetic server-initiated CLR to a pseudonym
that was issued before a restart and key rotation; verify delivery to the
intended internal MME and correct return transformation.

**Acceptance Scenarios**:

1. **Given** a partner sends a request addressed to a valid pseudonym,
   **When** the request reaches the node, **Then** the original internal host
   is restored before routing or local delivery.
2. **Given** a pseudonym was issued before a node restart, **When** it is
   presented again within its retention period, **Then** it resolves to the
   same internal host.
3. **Given** a pseudonym uses an old key that remains within its retention
   period, **When** it is presented after key rotation, **Then** it resolves
   and the request reaches the correct internal host.
4. **Given** a request contains the node's own identity in Route-Record,
   **When** topology hiding is enabled, **Then** the node still detects the
   routing loop.
5. **Given** a partner's answer contains an unresolvable pseudonym,
   **When** it is correlated to an outstanding request, **Then** the answer
   is discarded and the requester receives 3002 when a valid answer can be
   formed; an uncorrelated answer is discarded and logged.

### User Story 3 - Operate pseudonym keys safely (Priority: P1)

As an operator, I need to rotate, back up, and restore pseudonym keys without
losing the ability to resolve pseudonyms that partners may still use.

**Why this priority**: Unavailable key material can make legitimate
partner-initiated requests undeliverable and can weaken topology protection.

**Independent Test**: Rotate keys, restart the node, restore a protected
backup, and resolve pseudonyms issued under both current and retained keys.
Verify that losing all copies of a required key is reported as an
unresolvable-pseudonym condition.

**Acceptance Scenarios**:

1. **Given** an operator rotates the active key, **When** a partner presents
   a pseudonym produced by a retained key, **Then** it continues to resolve
   until the configured retention period expires.
2. **Given** all copies of a key needed by a pseudonym are lost, **When** the
   pseudonym is presented, **Then** it is reported as unresolvable and is not
   forwarded or delivered to an internal host.
3. **Given** a protected backup is restored, **When** the node resumes
   operation, **Then** its topology-hiding keys or mappings and their
   permissions are restored consistently.

### User Story 4 - Control hiding and diagnose failures (Priority: P2)

As an operator, I need hiding to be controlled independently for each partner
and to receive useful diagnostics without exposing key material.

**Why this priority**: Partner-specific control limits unintended changes,
while bounded diagnostics and alarms help operators identify broken mappings
or key-retention problems.

**Independent Test**: Enable hiding for one partner and disable it for
another; verify isolated message behavior, required events, and alarm
raise/clear behavior using configured thresholds.

**Acceptance Scenarios**:

1. **Given** hiding is disabled or absent for a partner/application/direction,
   **When** a message is processed, **Then** topology hiding does not alter
   that message.
2. **Given** a pseudonym is hidden, resolved, unresolvable, or a key is
   rotated, **When** the corresponding event is emitted, **Then** it includes
   the configured partner and bounded diagnostic context but no key material
   or application payload.
3. **Given** unresolvable pseudonyms exceed the configured raise threshold,
   **When** the alarm condition is observed, **Then** a major alarm is raised
   and its transition is logged; it clears when the configured clear
   condition is met.

### Edge Cases

- A pseudonym is unknown, malformed, expired, or identifies a key that is
  unavailable.
- A partner's answer contains an unresolvable pseudonym, with or without a
  correlated outstanding request.
- A generated pseudonym cannot fit within the Diameter identity limit or is
  otherwise invalid.
- A supported message contains a host-bearing AVP that has no applicable
  transformation rule.
- A transformation would make a message invalid or would alter a field
  outside the topology-hiding rules.
- A partially transformed message encounters a failure before it is sent.
- A partner has hiding disabled while another partner has it enabled.
- A Route-Record contains the node's own identity before transformation.
- A pseudonym is presented after the node restarts, after key rotation, or
  just before or after its retention period expires.
- A key rotation, configuration update, or backup restore fails partway
  through and must not leave a partial active state.
- Resolution failures fluctuate around alarm raise and clear thresholds.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Operators MUST be able to enable or disable topology hiding
  independently for each configured roaming partner and supported
  application. Rules MUST distinguish traffic direction. The policy MUST be
  readable and replaceable through the approved management control plane;
  replacement MUST be version-bound, administrator-authorized, and audited
  before publication.
- **FR-002**: For enabled S6a/S6d traffic sent toward a roaming partner, the
  node MUST hide internal host identities in Origin-Host, Route-Record,
  Proxy-Host within Proxy-Info, Error-Reporting-Host, the leading host
  component of Session-Id, and every supported application-specific AVP
  identified by its technical specification as carrying a host identity.
- **FR-003**: For traffic received from a configured partner, the node MUST
  restore recognized pseudonyms in Destination-Host, transformed Session-Id
  host components, and supported application-specific host-identity AVPs
  before routing or local delivery.
- **FR-004**: Topology hiding MUST NOT transform Origin-Realm or
  Destination-Realm. It MUST preserve unrelated AVPs and all non-host
  components of Session-Id.
- **FR-005**: Pseudonyms MUST be deterministic, reversible, valid Diameter
  identities, and carry enough key identification for the node to select the
  corresponding retained key. A pseudonym MUST be stable for the same
  internal host and partner, and different across partners for that host.
- **FR-006**: The node MUST resolve a valid pseudonym to the same internal
  host after restart and during the configured retention period for old keys.
  This MUST include partner-initiated requests such as Cancel-Location and
  Insert-Subscriber-Data addressed to a hidden internal host.
- **FR-007**: Old keys MUST remain available for resolution for a configurable
  period longer than the maximum supported period that a partner may retain
  a previously received host identity. Expired or unavailable key material
  MUST NOT be treated as a successful resolution.
- **FR-008**: If a pseudonym cannot be resolved, the node MUST NOT forward or
  locally deliver the request using an unverified destination. It MUST answer
  with DIAMETER_UNABLE_TO_DELIVER (3002) when a valid answer can be formed.
  If an answer contains an unresolvable pseudonym, the node MUST discard it;
  when it is correlated to an outstanding request, the node MUST return 3002
  to that request's originator when a valid answer can be formed. An
  uncorrelated answer MUST be discarded and logged.
- **FR-009**: Topology hiding MUST preserve loop detection for the node's own
  identity in Route-Record.
- **FR-010**: Key generation, storage, rotation, backup, restore, permissions,
  and recovery MUST be documented. If all copies of a key required to resolve
  a pseudonym are lost, the pseudonym MUST be reported as unresolvable.
- **FR-011**: The node MUST emit structured events for identity hidden,
  pseudonym resolved, pseudonym unresolvable, and key rotated. Events MAY
  include the internal host identity and its pseudonym for operator
  diagnosis, but MUST NOT include key material or application payloads.
- **FR-012**: The node MUST raise a major pseudonym-resolution alarm when
  unresolvable pseudonyms exceed the configured rate, clear it when the
  configured clear condition is met, and log every alarm transition.
- **FR-013**: The node MUST NOT expose an internal host identity in any
  forwarded AVP covered by an enabled rule. A transformation failure MUST
  fail visibly and MUST NOT result in sending a partially transformed message.

### Key Entities *(include if feature involves data)*

- **Partner hiding policy**: The operator's per-partner, per-application,
  per-direction choice of whether topology hiding applies.
- **Host identity**: A Diameter identity in a standard or application-specific
  AVP that can reveal an internal host.
- **Pseudonym**: A partner-facing Diameter identity that is stable within one
  partner's namespace and resolves to the internal host for which it was
  issued; another partner receives a different pseudonym for that host.
- **Pseudonym key generation**: A version of key material used to produce or
  resolve pseudonyms, with an active period and a configured retention period.
- **Resolution-failure alarm**: A major operator alert for a configured rate
  of pseudonyms that cannot be resolved.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Across all supported S6a/S6d attach, location-update, and
  cancel-location acceptance flows with hiding enabled, zero internal host
  identities covered by the rules appear in messages sent to roaming partners.
- **SC-002**: 100% of valid pseudonyms in the acceptance set resolve to their
  original internal hosts after node restart and key rotation, until their
  configured retention periods expire.
- **SC-003**: 100% of unknown, expired, or unavailable-key pseudonyms in the
  acceptance set are prevented from reaching an unverified destination.
  Requests and correlated outstanding transactions receive
  DIAMETER_UNABLE_TO_DELIVER (3002) when a valid answer can be formed;
  uncorrelated answers are discarded and logged.
- **SC-004**: 100% of messages for partners/applications/directions without
  an enabled policy remain unchanged by topology hiding, and all realm AVPs
  remain unchanged.
- **SC-005**: No key material or application payload appears in the required
  topology-hiding events or alarm-transition logs; each required event and
  alarm transition is observable in its corresponding acceptance scenario.
- **SC-006**: Operators can restore protected key or mapping state from backup
  and resolve all pseudonyms that remain within the configured retention
  period.
- **SC-007**: For every internal host used in the acceptance set, pseudonyms
  remain stable within each partner and differ between partners.
- **SC-008**: Management reads return the same version-bound policy;
  replacements publish with matching version, persistence, and audit
  outcomes, while stale versions and invalid policies retain the control
  plane's conflict and validation errors.

## Assumptions

- The initial application scope is S6a/S6d; other interfaces are addressed by
  their respective future feature increments.
- The supported technical specifications and dictionary identify the complete
  set of application-specific host-identity AVPs for the initial scope.
- Hiding applies to host identities only. Origin-Realm and Destination-Realm
  remain unchanged, as confirmed during refinement.
- The configured retention period is longer than the longest partner
  retention period supported by the deployment.
- Key loss is not silently recoverable: if all required copies are lost,
  affected pseudonyms cannot be resolved.
- Backup and restore of persistent operational state and keys follow the
  existing operational-lifecycle requirements.
- A local error answer is possible only when the received request contains
  sufficient valid protocol information to form one.

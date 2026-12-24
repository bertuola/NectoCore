# Feature Specification: DOIC Overload Control

**Feature Directory**: `026-doic-overload-control`

**Created**: 2026-11-22

**Status**: Draft; implementation planning and tasks prepared

**Input**: Add Diameter overload control per RFC 7683, including the agent
overload extension and peer overload report of RFC 8581. The node advertises
and negotiates overload control support, honours overload reports received
from peers by reducing traffic toward them, and reports its own overload to
peers when local admission thresholds are exceeded. Log events: overload
report received, overload report sent, abatement applied, abatement ended.
Alarms: peer overloaded (major), local overload (major), each cleared when
the condition ends. Acceptance: an overload report from the test HSS reduces
traffic toward it by the requested amount for its validity period, then
traffic returns to normal. See the [F26 increment brief](../../docs/increments/F26.md)
for the refined scope and assumptions.

**Standards**: [RFC 7683](../../docs/ref_specs/rfc7683.txt) and
[RFC 8581](../../docs/ref_specs/rfc8581.txt).

## Summary

OpenDSC will respond to overload signals by reducing selected traffic toward
the affected system while preserving routing and authorization policy. It
will also tell capable peers when its own request pressure is high. Operators
can observe when overload starts and ends without exposing request content in
diagnostics.

## Clarifications

### Session 2026-11-22

- Q: Should OpenDSC honor overload reports relayed by an authorized connected peer when they identify a downstream host or realm, or only when they identify that connected peer? → A: Honor reports from authorized connected peers; scope Host/Realm reports to the corresponding transaction identity, and require Peer Report `SourceID` to match the connected peer.
- Q: May F26 persist sequence-number high-water marks across restarts while keeping active overload state transient? → A: Follow RFC 7683; preserve the reporting sequence high-water marks across restarts and clear active overload state.
- Q: How is a missing sequence ledger initialized or recovered? → A: Use explicit authorized, audited provisioning; absence alone is not evidence of a new installation. Recovery requires trustworthy evidence that the restored high-water marks cannot regress.
- Q: How are withdrawals recovered after restart? → A: Conservatively reconstruct inactive withdrawals for the maximum report lifetime; never restore active overload.
- Q: Can an unset capacity reference suppress retained withdrawals? → A: No. It disables new active local overload reports, but retained and reconstructed zero-validity withdrawals are still sent to supporting peers.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Reduce traffic to an overloaded peer (Priority: P1)

As an operator, I need OpenDSC to react to a peer's overload report, so that
traffic is reduced toward that peer for the requested period without
violating configured routing and authorization policy.

**Why this priority**: This is the primary DOIC outcome and prevents an
overloaded Diameter peer from receiving its former request load.

**Independent Test**: A synthetic HSS sends an overload report through a
Diameter answer. A synthetic client then sends matching requests; measure
the traffic delivered to the reporting HSS, any eligible alternate, and the
client's answers through the report's active period and after expiry.

**Acceptance Scenarios**:

1. **Given** a negotiated peer and an active 25% Host Overload Report,
   **When** 20,000 otherwise-equivalent requests match that report,
   **Then** the HSS receives 23%-27% fewer matching requests than its
   baseline, with selected requests diverted only to authorized eligible
   alternatives.
2. **Given** an active report below 100% expires or a report is withdrawn,
   **When** matching traffic continues,
   **Then** normal routing resumes and no expired overload state excludes
   the reporting peer.
3. **Given** an abated request has no eligible alternate,
   **When** the request is selected for throttling,
   **Then** the client receives the RFC 7683 error appropriate to whether
   another path could serve the request, and the request is not delivered to
   a prohibited peer.
4. **Given** an active 100% report expires, **When** matching traffic continues
   without a newer report, **Then** traffic returns in a controlled ramp from
   a 1% to 100% probability of normal matching routing over 30 seconds,
   subject to other active reports and routing policy. The expired report is
   not kept active.
5. **Given** a supporting upstream peer and a relayed answer, **When**
   OpenDSC advertises Peer-Report support in that answer, **Then** the
   capability identifies OpenDSC, not the downstream peer.
6. **Given** an upstream request without `OC-Supported-Features`, **When**
   an authorized downstream answer carries a supported report, **Then**
   OpenDSC processes the report locally but sends the upstream answer
   without DOIC AVPs, preserving its result and unrelated application AVPs.
7. **Given** a valid received report, **When** its validity is absent or
   greater than 86,400 seconds, **Then** its validity is 30 seconds; zero
   withdraws the report and 86,400 remains valid.

### User Story 2 - Protect OpenDSC from local overload (Priority: P2)

As an operator, I need OpenDSC to report its own overload to peers that
support the agent extension, so that those peers can reduce the traffic sent
to OpenDSC.

**Why this priority**: It extends DOIC to the agent's own overload condition
without silently changing normal request admission or rejection behavior.

**Independent Test**: Configure a local in-flight capacity reference and use
synthetic peers to drive request occupancy through its high and clear
watermarks. Inspect eligible answers and verify peer reports, withdrawals,
alarms and the unchanged admission behavior.

**Acceptance Scenarios**:

1. **Given** a configured capacity reference, default settings and a peer
   that negotiated Peer-Report support, **When** local occupancy reaches 80%,
   **Then** eligible answers carry a Peer Overload Report identifying
   OpenDSC and requesting a 25% reduction.
2. **Given** a peer that did not negotiate Peer-Report support, **When**
   local occupancy reaches the high watermark, **Then** no Peer Overload
   Report is sent to that peer.
3. **Given** default settings and local occupancy returns to or below 60%, **When** an eligible
   answer is sent, **Then** it carries the withdrawal throughout the retained
   withdrawal period, including for different peers; if no answer is sent,
   each peer's report expires within its advertised validity duration.
4. **Given** no local capacity reference is configured, **When** occupancy
   changes, **Then** no active local overload report is generated and requests
   are not rejected because of the signal. Retained withdrawals are still
   sent in eligible answers.
5. **Given** valid non-default thresholds, reduction and validity, **When**
   occupancy crosses the configured thresholds, **Then** reports and
   withdrawal use those settings rather than the defaults.
6. **Given** local overload and a supporting peer, **When** a request reaches
   a local backend or produces an error answer, **Then** each eligible answer
   carries the report or withdrawal where the Diameter answer grammar permits,
   without changing the backend result or error semantics.
7. **Given** a restart after a report may have been sent, **When** the ledger
   is validated, **Then** inactive withdrawals are reconstructed for the
   maximum report lifetime with a newly committed sequence before emission,
   even if capacity is unset; no active condition is restored.
8. **Given** a missing, invalid or unavailable sequence ledger, **When** the
   node starts or reporting would advance the sequence, **Then** it fails
   closed and exposes the error. A missing ledger is provisioned only through
   an authorized, audited command with verified fresh-install evidence or
   non-regressing recovery evidence.
9. **Given** a syntactically valid but stale ledger or an exhausted reporting
   sequence, **When** the node starts or a new sequence is required, **Then**
   it fails closed without emitting a reused sequence or admitting Diameter
   application traffic until the condition is safely resolved. If connected
   peers must be stopped, bounded DPR/DPA shutdown remains available.
10. **Given** sustained local overload and eligible answers across more than
    one validity period, **When** a report's validity is extended, **Then**
    a newer sequence is durably committed before emission and supporting
    peers receiving that update continue abatement. Repeating an unchanged
    sequence alone does not extend an existing report's expiry.

### User Story 3 - Operate and audit overload behavior (Priority: P3)

As an operator, I need overload transitions and their impact to be visible
without exposing application data or raw protocol values, so that I can
understand whether overload control is active and when it ends.

**Independent Test**: Exercise peer and local overload transitions with
synthetic peers, assert the documented structured events and alarm
transitions, and inspect emitted diagnostics for prohibited data.

**Acceptance Scenarios**:

1. **Given** a valid report is accepted, **When** abatement starts and ends,
   **Then** the corresponding events and peer alarm transitions are
   observable.
2. **Given** local pressure crosses the configured thresholds, **When**
   local reporting starts and clears, **Then** the local event and alarm
   transitions are observable.
3. **Given** any overload event, **When** its diagnostic is recorded,
   **Then** it contains no application payload, subscriber data, raw OC-*
   AVP values or sequence numbers.
4. **Given** an overload event concerning a peer, **When** it is recorded,
   **Then** it includes the full established peer context listed below.

### Edge Cases

- An answer contains multiple reports, duplicate reports, stale sequence
  numbers, an unsupported algorithm, a malformed report or an invalid
  Peer-Report `SourceID`.
- A report has a zero-percent or 100-percent reduction, zero validity, the
  default validity, or a validity beyond the RFC maximum.
- A Peer Report identifies a different peer from the connected reporting
  peer, or a Host/Realm report does not match the corresponding transaction
  identity.
- An alternate route is absent, unauthorized, overloaded, or loses
  eligibility while abatement is active.
- The peer disconnects, reconnects or restarts while its report is active;
  OpenDSC itself restarts with transient overload state present.
- Local capacity is unset, occupancy oscillates around a threshold, or
  local pressure clears when no answer is available to carry withdrawal.
- Peers receive reports at different times, the node restarts before all
  reports can expire, a previously used ledger is lost or rolled back, or
  the reporting sequence reaches its maximum.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: OpenDSC MUST advertise DOIC support and the loss abatement
  algorithm on outgoing requests, and negotiate reporting capabilities for
  each transaction. If the original upstream request has no
  `OC-Supported-Features`, OpenDSC MUST NOT include DOIC AVPs in its answer;
  it MUST still process authorized supported downstream reports locally
  before removing them from a relayed answer (RFC 7683 §5.1.2).
- **FR-002**: OpenDSC MUST support RFC 8581 Peer-Report capability
  negotiation and identify itself using its Diameter identity. It MUST send
  Peer-Report OLRs only to peers whose transaction capabilities indicate
  support. In relayed answers it MUST remove the downstream capability
  `SourceID` and, for a supporting upstream peer, advertise Peer-Report
  support with its own `SourceID` and `OC-Peer-Algo` (RFC 8581 §6.1.2).
- **FR-003**: OpenDSC MUST accept overload reports only from authorized
  connected peers. It MUST process supported Host, Realm and Peer Overload
  Reports according to their application and report scope, including
  multiple reports, sequence ordering, expiry and explicit withdrawal.
  Host and Realm reports MUST be scoped to the corresponding transaction
  identity. A received `OC-Validity-Duration` that is absent or exceeds
  86,400 seconds MUST use the 30-second default; zero is withdrawal and
  86,400 is valid (RFC 7683 §7.5).
- **FR-004**: OpenDSC MUST apply the requested loss percentage only to
  matching requests. For Peer Reports, it MUST prefer eligible authorized
  diversion when available and MUST NOT forward an abated request to a
  peer excluded by that report.
- **FR-005**: When an abated request cannot be diverted, OpenDSC MUST return
  the RFC 7683 overload error appropriate to whether the request could
  succeed on another path; it MUST NOT silently drop the request or report
  success.
- **FR-006**: OpenDSC MUST ignore a Peer Overload Report whose `SourceID`
  does not match the connected reporting peer. Duplicate or stale sequence
  numbers and unsupported algorithms MUST NOT replace active state.
- **FR-007**: Local overload reporting MUST use node-wide in-flight request
  occupancy against an operator-configured capacity reference. The reference
  MUST NOT act as a hard admission limit. An unset reference MUST disable
  new active local overload reporting, but not retained withdrawals.
- **FR-008**: With a configured capacity reference, local overload MUST be
  raised at or above the configured high watermark and cleared at or below
  the configured clear watermark. While active, OpenDSC MUST use the
  configured reduction and validity and refresh reports in eligible answers.
  A validity-extending refresh MUST use a newer, durably committed sequence;
  retransmission of an unchanged sequence MUST NOT be treated as extending
  validity (RFC 7683 §§5.2.1.3, 5.2.1.4 and 7.5). If no eligible answer is
  available to a peer, its report may expire. Retain a zero-duration
  withdrawal for long enough to cover every previously advertised report,
  sending it in each eligible answer during
  that period (RFC 7683 §5.2.1.4). After restart, reconstruct only inactive
  withdrawals conservatively for the maximum report lifetime. Unset capacity
  does not suppress retained or reconstructed zero-validity withdrawals to
  eligible peers (RFC 8581 §6.2.4). Defaults are 80%, 60%, 25% and 30 seconds,
  respectively.
- **FR-009**: OpenDSC MUST emit the `overload_report_received`,
  `overload_report_sent`, `abatement_applied` and `abatement_ended`
  structured events and raise/clear major `peer_overloaded` and
  `local_overload` alarms on the conditions below.
- **FR-010**: Overload diagnostics MUST use the existing event allowlist and
  MUST NOT contain application payload, subscriber data, raw OC-* AVP
  values or sequence numbers.
- **FR-011**: Overload state MUST expire or be withdrawn according to the
  report and active overload state MUST NOT survive a node restart. The
  expiry of a 100% report MUST initiate controlled recovery rather than an
  immediate return to full matching traffic (RFC 7683 §5.2.2). Recovery
  samples a 1% probability of normal routing for otherwise-matching requests
  at expiry, increasing linearly to 100% over 30 seconds, subject to other
  active conditions and policy. A newer accepted report, including a
  zero-validity withdrawal, supersedes recovery; peer cleanup or node restart
  removes it. Recovery is transient and does not keep the expired report or
  its alarm active. The reporting sequence-number high-water mark MUST be
  preserved across restarts as required by RFC 7683. Invalid or unsupported reports MUST NOT
  create persistent routing exclusions. Missing, invalid or unavailable
  ledger state MUST NOT silently initialize or reset; explicit authorized,
  audited provisioning requires verified fresh-install evidence or
  trustworthy recovery evidence proving no high-water regression. A
  syntactically valid but stale ledger MUST fail closed too; normal startup
  and restoration require independent non-regression verification. No new
  reporting sequence may be emitted before its durable commit. At the
  Unsigned64 maximum, a required new sequence MUST fail closed visibly
  without wraparound, reuse, or admitting Diameter application traffic until
  safely resolved and revalidated. Preserve bounded DPR/DPA exchanges when
  stopping connected peers.

### Configuration

These are validated cold bootstrap settings; changing them requires a node
restart. Invalid values fail validation, and the capacity reference is not
an admission limit. The configuration authority owns and validates the
bootstrap values; the reader column names the runtime module that consumes
each value.

| Setting | Type | Default | Valid values and effect | Change class | Reader |
|---|---|---:|---|---|---|
| `local_capacity_reference` | Positive integer or `undefined` | `undefined` | `undefined` or 1 through 2,147,483,647; unset disables new active reports, permits retained withdrawals and never blocks admission. | Cold | `opendsc_lifecycle` |
| `local_high_watermark_percent` | Integer percent | 80 | 1 through 100; activate local pressure at or above this occupancy. | Cold | `opendsc_lifecycle` |
| `local_clear_watermark_percent` | Integer percent | 60 | 0 through 99 and less than the high watermark; clear local pressure at or below this occupancy. | Cold | `opendsc_lifecycle` |
| `local_reduction_percent` | Integer percent | 25 | 1 through 100; requested local loss reduction. | Cold | `opendsc_diameter_cb` |
| `local_report_validity_seconds` | Positive integer seconds | 30 | 1 through 86,400; local Peer OLR validity. | Cold | `opendsc_diameter_cb` |
| `doic_authority_endpoint` | HTTPS URI | Required | Absolute HTTPS URI with a host and path; no userinfo or fragment. The endpoint is fixed by bootstrap configuration and cannot be supplied by a management request. | Cold | `opendsc_doic_sequence_store` |
| `doic_authority_ca_file` | Absolute filesystem path | Required | Service-readable PEM trust-anchor file used to validate the authority certificate. | Cold | `opendsc_doic_sequence_store` |
| `doic_authority_server_identity` | DNS identity | Required | Non-wildcard DNS identity matched against the authority certificate using TLS hostname verification. | Cold | `opendsc_doic_sequence_store` |
| `doic_authority_client_cert_file` | Absolute filesystem path | Required | Service-readable PEM client certificate whose authenticated identity is bound to the configured Diameter `Origin-Host`. | Cold | `opendsc_doic_sequence_store` |
| `doic_authority_client_key_file` | Absolute filesystem path | Required | Matching PEM private key in a service-owned regular file with mode 0600; protect it against copying. | Cold | `opendsc_doic_sequence_store` |
| `doic_authority_connect_timeout_ms` | Positive integer milliseconds | 3000 | 100 through 30,000; bound connection and TLS-handshake time. | Cold | `opendsc_doic_sequence_store` |
| `doic_authority_request_timeout_ms` | Positive integer milliseconds | 5000 | 100 through 30,000 and not less than `doic_authority_connect_timeout_ms`; bound the complete authority request. | Cold | `opendsc_doic_sequence_store` |

Use mutually authenticated TLS and fail closed for absent, invalid, expired or
unavailable credentials, identity mismatch, timeout or oversized responses.
The authority protocol's 65,536-byte response limit is fixed, not a
configurable setting. Acceptance covers defaults, non-default values,
invalid boundaries, TLS identity/trust failures, timeout handling, the
response-size limit and an unset capacity reference.

### Events, alarms and privacy

| Event | Trigger |
|---|---|
| `overload_report_received` | A supported report is accepted or rejected. |
| `overload_report_sent` | A local Peer OLR is inserted into an eligible answer. |
| `abatement_applied` | A matching request is diverted or throttled. |
| `abatement_ended` | A reported condition expires, is withdrawn or is removed on peer cleanup; a separate 100% expiry recovery ramp may still be in progress. |

| Alarm | Severity | Raise | Clear |
|---|---|---|---|
| `peer_overloaded` | Major | A valid report is active for its application and target. | No active condition remains for the alarm identity, including after expiry, withdrawal or peer cleanup. |
| `local_overload` | Major | Occupancy reaches the high watermark with a capacity reference configured. | Occupancy reaches or falls below the clear watermark, or reporting is disabled. |

Alarm transitions are logged. Peer-related events include local identity,
peer Origin-Host and Origin-Realm with their CER/CEA or configuration
sources, configured peer ID, transport, local and remote addresses and
ports, and connection role. Use the existing event allowlist; never include
subscriber data, application payload, raw OC-* values or sequence numbers.
Acceptance exercises overlapping alarms, peer cleanup, and the full context
and privacy constraints.

### Security and trust

Accept reports only from connected peers authorized for the transaction's
realm, application and command by the F12 screening policy. Check the
connected source and the captured/current authorization boundary before
changing OCS; validate Host/Realm scope and Peer `SourceID` as in FR-003
and FR-006. No diversion may bypass egress authorization. F12 is in progress:
report acceptance is blocked until the answer-time boundary is implemented
and tested, and F26 acceptance additionally requires full F12 acceptance.
Missing or indeterminate authorization must not authorize a report.

The independent evidence source is a separately operated online sequence
authority with exclusive identity-issuance history, rollback-resistant
high-water state and verified writer fencing, as specified in the plan.
Its absence or inability to prove the required history blocks provisioning
and Diameter readiness; selecting this design does not assert that a
compliant authority is already available.

### Key Entities

- **Overload Report**: A report scoped to an application and host, realm or
  peer, carrying sequence, reduction and validity information.
- **Overload Condition**: The active state created or updated by a report,
  or by OpenDSC's local pressure threshold, and the request set to which it
  applies.
- **Post-expiry Recovery**: A transient, bounded ramp for a 100% received
  report that expired; it is not an active overload condition.
- **Peer Capability**: Per-transaction evidence that a connected peer
  supports DOIC or the RFC 8581 Peer-Report extension.
- **Local Capacity Reference**: An optional configured count used only to
  calculate local in-flight occupancy; it is not an admission ceiling.
- **Reporting Sequence High-Water Mark**: The durable per-Application-ID and
  report-type counter needed to generate RFC 7683 sequence numbers across
  restarts; it does not restore active overload conditions.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: With a 25% loss report active, the observed reduction in
  matching requests delivered to the reporting host is between 23% and 27%
  over a 20,000-request test sample.
- **SC-002**: After withdrawal or expiry below 100%, routing returns to
  baseline without retaining an overload exclusion. After expiry at 100%,
  it returns to baseline within 30 seconds, subject to other active
  conditions and routing policy.
- **SC-003**: Every throttled request receives the standards-appropriate
  error, and no request selected for abatement reaches a forbidden target.
- **SC-004**: Local Peer-Report messages are emitted only for peers that
  negotiated the extension. No new active local report is generated when no
  capacity reference is configured; retained withdrawals remain eligible.
- **SC-005**: All four overload events and both major alarm lifecycles are
  observable, with no application payload, subscriber data, raw OC-* AVP
  values or sequence numbers in diagnostics.

## Assumptions

- F26 implements the RFC 7683 loss algorithm and RFC 8581 Peer-Report
  extension; RFC 8582 rate abatement and RFC 7944 DRMP are deferred.
- A node-wide capacity reference is deployment-specific and therefore has
  no shipped default. New active local overload reporting stays disabled
  until an operator configures it; retained withdrawals remain eligible.
- The local high/clear thresholds, local reduction and report validity are
  configurable cold settings with the defaults above; they do not add a
  hard request limit or alter normal admission behavior.
- RFC 7683/RFC 8581 protocol behavior is verified with project-owned
  synthetic peers. Independent interoperability evidence is optional and
  is not claimed by synthetic tests.

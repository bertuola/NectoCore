# Feature Specification: Metrics, Packet Capture, and Tracing

**Feature Branch**: `[017-metrics-pcap-tracing]`

**Created**: 2026-11-18

**Status**: Draft

**Input**: User description: "Add metrics, packet capture export and tracing, with privacy and cardinality rules. Metrics: requests and answers per configured peer, application, command and result-code class; answer latency; peer state; active alarms per severity; configuration version. Metric labels use only bounded value sets taken from configuration; traffic from unknown sources is aggregated under a single label value; no subscriber identifier, Session-Id or network-supplied host name is ever a label. Metrics are exposed for Prometheus scraping. Packet capture: Diameter messages handled by the node can be written to a pcap file that Wireshark decodes natively, enabled per peer and time-limited; authentication material is always replaced by zero bytes of the same length; subscriber identifiers are masked unless an administrator explicitly enables unmasked capture for a limited time, which is audited; capture files have a retention period and are deleted automatically. Tracing: each request produces a trace covering edge-layer stages, routing decision and relay, proxy or backend handling; trace attributes contain no subscriber identifiers, and Session-Id appears only as a hash; trace identifiers appear in the related log events. Log events: capture started, capture stopped, capture deleted. Alarm: none new. Acceptance: no metric series is created from network-supplied values; a capture of an Authentication-Information exchange contains no authentication vector; traces contain no IMSI."

## Clarifications

### Session 2026-11-18

- Q: Which access rule should monitoring clients follow when reading metrics? → A: Existing viewer credentials over authenticated HTTPS.
- Q: What is the maximum number of packet captures OpenDSC may keep active at one time? → A: 1 active capture node-wide.
- Q: What should OpenDSC do when retained capture files reach the node’s storage limit? → A: Enforce a configured quota; reject new captures when full.

## User Scenarios & Testing

### User Story 1 - Scrape Safe Service Metrics (Priority: P1)

An operator scrapes OpenDSC metrics to understand request and answer volume,
latency, peer state, alarm severity, and the active configuration version
without exposing subscriber or arbitrary network data.

**Why this priority**: Operators need aggregate, low-risk evidence of service
behavior before investigating individual requests.

**Independent Test**: Run synthetic traffic with configured and unconfigured
peer/application/command values, scrape the metrics, and verify counts,
latency and state while confirming that unknown values map to one bounded
label value and no sensitive or network-supplied value creates a label.

**Acceptance Scenarios**:

1. **Given** a configured peer, application and command, **When** requests
   and answers with known result-code classes are handled, **Then** the
   corresponding request/answer counts and answer latency are observable
   using only configured, bounded labels.
2. **Given** unknown peer, application, command or host values, **When**
   otherwise valid traffic is handled, **Then** each unknown dimension is
   represented by the single documented unknown value and no new label value
   is created from the network input.
3. **Given** active peers, alarms and a configuration, **When** an operator
   scrapes metrics, **Then** peer state, active alarms by severity and the
   active configuration version are observable without putting the version
   in a label.
4. **Given** a client without authorized monitoring access, **When** it
   requests a scrape, **Then** access is denied and no metrics are disclosed.
5. **Given** a peer, application or command is removed from the active
   configuration, **When** the next scrape occurs, **Then** metrics no
   longer expose series using that retired label value.
   Only authenticated clients with the existing viewer role may scrape metrics
   over HTTPS.

### User Story 2 - Capture a Privacy-Protected Diameter Exchange (Priority: P1)

An authorized operator starts a time-limited capture for a configured peer
and receives a protected capture file that can be inspected with Wireshark.
Sensitive data is redacted by default; only an administrator may explicitly
request a bounded, audited unmasked capture of subscriber identifiers.

**Why this priority**: Captures are useful for diagnosing protocol exchanges
but can contain authentication and subscriber data, so safe capture and
auditable access are essential.

**Independent Test**: Exchange synthetic Diameter messages containing
authentication-vector and subscriber-identifying markers, capture the
exchange, and inspect both file bytes and Wireshark-decoded content. Verify
same-length zero replacement of authentication values, default masking,
authorized unmasked behavior, expiry and retention deletion.

**Acceptance Scenarios**:

1. **Given** a configured peer and an authorized operator, **When** a
   masked capture is started for a bounded duration, **Then** the resulting
   file is Wireshark-decodable and authentication material is replaced by
   zero bytes of the same length before the file is written.
2. **Given** subscriber identifiers or other classified sensitive data,
   **When** a default capture is written, **Then** those values are masked
   and cannot be recovered from the capture.
3. **Given** an administrator explicitly requests an unmasked capture for a
   bounded duration, **When** the request is authorized and audited, **Then**
   only subscriber data permitted by that request may remain unmasked and
   the capture stops at its expiry.
4. **Given** a non-administrator requests an unmasked capture, **When** the
   request is evaluated, **Then** it is denied and no unmasked bytes are
   written.
5. **Given** an expired capture file, **When** its configured retention
   period elapses, **Then** the file is automatically deleted and any
   deletion failure is made visible.
6. **Given** a capture starts, stops or is deleted, **When** the lifecycle
   transition occurs, **Then** the corresponding structured event is
   emitted without capture contents or sensitive identifiers.
7. **Given** a caller supplies capture identity, owner or masking values that
   conflict with authorized provider state, **When** a capture operation is
   evaluated, **Then** the provider's authoritative state controls the
   outcome and the request cannot spoof ownership or masking authorization.
8. **Given** a host user without capture-file access, **When** that user
   attempts to read a capture artifact, **Then** access is denied.
9. **Given** one capture is active, **When** another capture is requested,
   **Then** the new request is explicitly denied until the active capture is
   stopped or expires.
10. **Given** capture storage has reached its configured quota, **When** an
    operator requests another capture, **Then** the request is denied without
    deleting any unexpired capture file.
11. **Given** no finite capture-storage quota is configured, **When** an
    operator requests a capture, **Then** capture is unavailable and no file
    is created.

### User Story 3 - Follow a Request Across Processing Stages (Priority: P2)

An operator follows a request trace across the applicable edge, routing,
relay, proxy or backend stages and correlates it with related logs without
seeing subscriber identifiers or a raw Session-Id.

**Why this priority**: Cross-stage visibility helps operators locate where a
request was handled while preserving the privacy of subscriber data.

**Independent Test**: Send synthetic requests through relay and backend
paths, inspect their traces and related logs, and verify required stage
coverage, trace correlation, hashed Session-Id only, and absence of
subscriber markers.

**Acceptance Scenarios**:

1. **Given** a request that traverses multiple applicable processing stages,
   **When** it completes, **Then** its trace records those stages and the
   routing outcome, and related log events carry its trace identifier.
2. **Given** a request containing a Session-Id and subscriber identifier,
   **When** its trace is recorded, **Then** the Session-Id appears only as a
   cryptographic hash and no subscriber identifier or application payload
   appears in trace attributes.

### Edge Cases

- Unknown, missing or malformed peer/application/command metadata must map to
  the documented bounded unknown value rather than a label derived from the
  received message.
- A capture containing an unknown or malformed AVP must not be written if
  the implementation cannot establish that required sensitive data has been
  redacted.
- Failure to redact, create, protect, retain or delete a capture must be
  reported and must not be represented as successful capture delivery.
- Failure or unavailability of a metrics or tracing destination must not
  change Diameter routing, answers or protocol behavior.
- An audit failure must prevent an unmasked capture from starting.
- A capture-start request received while another capture is active must be
  denied without disturbing or replacing the existing capture.
- A capture-start request received when the storage quota is exhausted must
  be denied without deleting unexpired files. An active capture that reaches
  the quota must stop before any further data is written.
- Capture must remain unavailable if its finite storage quota is absent or
  invalid.
- A restart must not extend an active capture beyond its authorized duration
  or leave an expired capture file available beyond its retention.

## Requirements

### Functional Requirements

- **FR-001**: The system MUST expose metrics for Prometheus scraping.
- **FR-002**: The system MUST provide request and answer counts by configured
  peer, application and command, with answer counts additionally separated
  by result-code class; answer latency; peer state; active alarm count by
  severity; and the active configuration version.
- **FR-003**: Metric labels MUST be drawn only from bounded, allowlisted
  values associated with configuration or fixed result classes. Unknown
  traffic MUST map to one fixed unknown value per applicable dimension.
  After a source configuration value is retired, subsequent scrapes MUST
  stop exposing series with that value.
- **FR-004**: Metric labels MUST NOT contain subscriber identifiers,
  Session-Id, application payloads or arbitrary network-supplied host names.
  The configuration version MUST be a metric value, not a label.
- **FR-005**: Metrics access MUST require the existing viewer role over
  authenticated HTTPS. The system MUST NOT introduce a separate monitoring
  credential type.
- **FR-006**: An authorized operator MUST be able to start and stop a
  Diameter capture for a selected configured peer. Every capture MUST have
  an explicit finite duration and MUST produce a pcap file that Wireshark
  decodes as Diameter. No more than one capture MAY be active node-wide.
- **FR-007**: Before capture data is persisted, authentication material MUST
  be replaced with zero bytes of the same length. Subscriber identifiers,
  subscriber-profile data, UE network data and location data MUST be masked
  by default.
- **FR-008**: Only an authorized administrator MAY explicitly request an
  unmasked subscriber capture. The request MUST specify a bounded duration,
  be audited, and stop automatically at expiry. Authentication material
  MUST remain zeroed in unmasked captures.
- **FR-009**: Capture files MUST be automatically deleted after the configured
  retention period measured from capture completion. The default retention
  period MUST be 24 hours, and the maximum MUST be 7 days.
- **FR-010**: Capture files MUST be protected from unauthorized access.
  Capture MUST be unavailable unless a finite total-storage quota is
  configured. The total storage used by retained capture files MUST NOT
  exceed that quota. If the quota is full, new capture requests MUST be
  rejected and unexpired files MUST NOT be deleted early to make space. If
  an active capture exhausts the remaining quota, it MUST stop without
  writing beyond the quota and report the quota exhaustion. Redaction,
  storage, expiry or deletion failures MUST be reported; the system MUST NOT
  claim that a failed capture operation succeeded.
- **FR-011**: Each handled request MUST produce a trace spanning its
  applicable edge-processing stages, routing decision, and relay, proxy or
  backend handling.
- **FR-012**: Trace attributes MUST NOT contain subscriber identifiers or
  application payloads. A Session-Id MAY appear only as a cryptographic
  hash. Trace identifiers MUST be included in related structured log events.
- **FR-013**: Capture start, stop and deletion MUST emit the corresponding
  structured log events with bounded, payload-free fields. F17 MUST NOT
  introduce a new alarm.
- **FR-014**: Metrics and tracing destination failures MUST NOT alter
  Diameter request handling or produce a success-shaped observability
  result.
- **FR-015**: OpenDSC MUST assign and validate capture identity, owner,
  masking mode and expiry. A caller MUST NOT be able to override these
  values or establish ownership by supplying request fields.

### Configuration

- **CFG-001**: The metric label allowlist MUST be derived from the active
  validated configuration. Unknown peers, applications and commands MUST
  use the fixed unknown label; the active configuration version is a metric
  value, not a label.
- **CFG-002**: Capture configuration MUST identify the protected local
  storage location, configured peer, finite duration, masking mode and
  retention, and a finite total-storage quota. A quota MUST be configured
  before capture is enabled. Only one capture may be active node-wide. The
  masked duration defaults to 60 seconds; an unmasked capture
  requires an explicit 1,000-300,000 ms duration. Retention defaults to
  24 hours and MUST NOT exceed 7 days after capture completion.
- **CFG-003**: Metrics and trace export destinations MUST use the existing
  protected management/deployment boundary. Exact setting names, validation
  and change classes are resolved during planning; no observability setting
  may bypass the configuration authority.

### Security and Privacy

- Authentication material MUST never appear in logs, metrics or traces and
  MUST be zeroed to the same length in captures, including unmasked
  captures.
- Subscriber identifiers MUST be masked in captures by default. Only an
  explicitly authorized, audited, time-limited administrator capture may
  leave subscriber identifiers unmasked. Other classified sensitive data
  remains protected according to the existing project privacy policy.
- Subscriber identifiers, subscriber-profile data, UE network data and
  location data MUST NOT appear in metrics or trace attributes. Session-Id
  MUST NOT be a metric label and MUST appear in traces only as a
  cryptographic hash.
- Capture artifacts MUST be accessible only to authorized host operators;
  their local storage location and retention policy MUST be documented.

### Logging and Alarms

| Event or alarm | Trigger and bounded fields |
|---|---|
| Capture started | A capture begins; include capture identifier, configured peer, masking mode, expiry and outcome |
| Capture stopped | A capture ends; include capture identifier and bounded stop reason/outcome |
| Capture deleted | A capture artifact is deleted; include capture identifier and bounded deletion outcome |
| New F17 alarm | None |

Capture events MUST contain no AVP values, capture contents, authentication
material, subscriber identifiers, raw Session-Id or arbitrary file paths.
Existing alarms remain observable by severity; F17 does not add or redefine
alarm conditions.

### Key Entities

- **Metric Observation**: A bounded count, latency, state, alarm-severity or
  configuration-version measurement available to an authorized scraper.
- **Capture**: A peer-scoped, time-limited artifact with an owner, masking
  mode, start/stop state and retention expiry.
- **Trace**: A request-scoped record of applicable processing stages, safe
  attributes, a correlation identifier and an optional hashed Session-Id.

## Success Criteria

### Measurable Outcomes

- **SC-001**: In a synthetic test with configured traffic, all observed
  request and answer counts and answer-latency samples correspond to the
  tested traffic and configured label set.
- **SC-002**: Across tests that vary unknown network identities and message
  values, zero metric label values are created from those values; all such
  traffic maps to the documented fixed unknown value.
- **SC-003**: In every tested default capture, 100% of authentication-vector
  marker bytes are zeroed with unchanged length, and no unmasked subscriber,
  profile, UE-network or location marker remains.
- **SC-004**: Every tested unmasked capture is preceded by administrator
  authorization and an audit record, and stops no later than its authorized
  expiry.
- **SC-005**: Every expired test capture is deleted by the configured
  retention deadline; injected protection or deletion failures are reported.
- **SC-006**: Every synthetic request has a trace covering all stages it
  traversed, with a matching trace identifier in related logs, no raw
  Session-Id and no subscriber marker.
- **SC-007**: Injected metrics or tracing destination failures do not change
  Diameter answers, routing outcomes or peer state.
- **SC-008**: Every successful capture start, stop and deletion produces its
  corresponding structured event, and none of those events contains a
  sensitive marker or capture payload.
- **SC-009**: Across simultaneous capture-start requests, no more than one
  capture becomes active; all requests denied by the node-wide limit report
  an explicit failure and leave the active capture unchanged.
- **SC-010**: Retained capture storage never exceeds the configured quota;
  quota exhaustion rejects new captures or stops the active capture without
  deleting unexpired artifacts or writing past the limit.
- **SC-011**: When no valid finite storage quota is configured, all capture
  start attempts fail explicitly and create no capture file.
- **SC-012**: After a peer, application or command is removed from active
  configuration, the next scrape exposes no series with the retired value.

## Assumptions

- F15 supplies the existing authenticated management access, roles and
  synchronized audit boundary. Metrics scraping uses existing viewer
  credentials over authenticated HTTPS rather than adding a credential type
  or unauthenticated listener.
- Capture artifacts are stored in a protected local directory for authorized
  host-operator access. A management download endpoint is not required for
  this increment; start and stop continue through the existing capture
  management operations.
- The existing F15 capture limits apply: masked capture defaults to 60
  seconds; unmasked capture requires an explicit 1,000-300,000 ms duration.
- Capture-file retention defaults to 24 hours and may be configured up to a
  maximum of 7 days after capture completion.
- Metric configuration version is represented as a gauge value. Unknown
  peer/application/command values share a fixed `unknown` label value.
- Capture redaction follows the privacy classifications in project-plan
  section 9.10. If an AVP cannot be safely classified, capture fails closed.
- A trace is created for every request; sampling does not discard the
  request's trace record.
- Performance is not a feature success target; observability failures must
  not change Diameter protocol behavior.

# Feature Specification: F4 - Structured Logging Completion

**Feature Branch**: `main`

**Created**: 2026-11-06

**Status**: Approved for isolated refinement and implementation by the user on 2026-11-06; F2 acceptance remains open and unchanged.

**Input**: Complete structured logging on top of F1 peer lifecycle and F3 routing events, using journald-only retention, mandatory partial masking, and an atomic migration to nested event fields with RFC 3339 `ts`.

## User Scenarios & Testing

### User Story 1 - Diagnose route availability and peer state (Priority: P1)

As an operator, I can identify when a configured realm route becomes unavailable and correlate it with the relevant peer lifecycle and routing events.

**Why this priority**: Loss of the only configured next hop stops traffic to that realm; operators need one unambiguous transition event without alarms (owned by F5).

**Independent Test**: Connect a configured route peer, then stop it and inspect the captured structured events.

**Acceptance Scenarios**:

1. **Given** a usable configured route peer, **When** its connection transitions down, **Then** exactly one `diameter.realm.unreachable` event is emitted for the routed realm with the configured peer context.
2. **Given** a route peer that is already down or produces duplicate terminal observations, **When** further down/reconnect observations occur, **Then** no duplicate unreachable event is emitted for the same outage.
3. **Given** the route peer reconnects and becomes usable, **When** a later outage occurs, **Then** exactly one new unreachable event is emitted for that later transition.
4. **Given** any peer lifecycle event, **When** the event is formatted, **Then** connection uptime and the applicable reconnect attempt are present when known, with unknown context represented as `null`.

### User Story 2 - Read complete, privacy-safe structured events (Priority: P1)

As an operator, I can search a consistent event schema and correlate messages without exposing subscriber or authentication information.

**Why this priority**: Inconsistent schemas and sensitive values in operational logs undermine incident response and privacy.

**Independent Test**: Format synthetic lifecycle, routing, subscriber, address, authentication, and OTP supervisor reports and inspect every output field.

**Acceptance Scenarios**:

1. **Given** an event with known and unavailable values, **When** formatted, **Then** it uses the agreed nested context objects and a UTC RFC 3339 `ts` timestamp with microsecond precision; unavailable schema fields are explicit `null`.
2. **Given** fields classified as subscriber identifiers or UE addresses, **When** logged, **Then** IMSI, MSISDN, IPv4 and IPv6 values are partially masked according to the policy, with no unmasked-log mode.
3. **Given** authentication material or subscriber-profile data in an event or logger report, **When** the safety filter processes it, **Then** the sensitive content is not emitted.
4. **Given** a routing event, **When** formatted, **Then** its Session-Id correlation value remains a SHA-256 hash and raw Session-Id bytes are absent.
5. **Given** an OTP supervisor/crash report, **When** emitted through the configured logger, **Then** it is one safe JSON object in the same stream and does not serialize arbitrary process state or payload data.

### User Story 3 - Operate and audit the event catalogue and retention policy (Priority: P2)

As an operator or maintainer, I can find the complete event field definitions and understand where logs are retained without undocumented file-sink behavior.

**Why this priority**: A generated catalogue prevents documentation drift, while a clear retention statement establishes the operational boundary.

**Independent Test**: Compare emitted test event names and fields to the generated catalogue, and verify documentation describes journald retention without enabling a local rotating-file sink.

**Acceptance Scenarios**:

1. **Given** an event defined by the application, **When** the catalogue is generated, **Then** it lists the event, level, trigger, nested field meanings and sensitivity class; a stale catalogue is detected.
2. **Given** the normal application logger configuration, **When** the node starts, **Then** it uses the existing logger stream and creates no rotating-file handler or private log archive.
3. **Given** the operations documentation, **When** an operator checks retention, **Then** it states that retention and deletion are governed by the host's journald configuration and that this feature does not set a duration.

## Edge Cases

- Duplicate peer-down notifications, owner/TCP termination ordering, or repeated route state observations must not duplicate an outage event.
- A route peer that never became usable does not create a false down-transition event; a route can become reachable again after reconnection.
- Missing identities, endpoints, timestamps, state, or message context must remain explicit `null`, not be inferred from unrelated or untrusted values.
- Unknown event fields remain excluded by the allowlist. Every emitted/allowed field has a declared sensitivity class.
- A sensitive field detected by the safety filter causes safe suppression/redaction of the event; it must not fall through to a raw default logger formatter.
- Invalid or unavailable logger timestamps must be replaced only by the formatter's actual current UTC time, not by an invalid or success-shaped literal.
- The schema migration updates all event consumers and tests together; no compatibility mode emits both old and new schemas.
- Journald retention is an operator/host policy; no retention duration, rotating file, or automatic local deletion is introduced.

## Requirements

### Functional Requirements

- **FR-001**: The system MUST emit exactly one `diameter.realm.unreachable` event when a previously usable configured realm route becomes unavailable because its single configured F3 peer transitions down.
- **FR-002**: The system MUST suppress duplicate unreachable events during one outage and permit a new event only after the route has become usable again and subsequently becomes unavailable.
- **FR-003**: Peer lifecycle events MUST include connection uptime and reconnect attempt number when known, preserving `null` when unavailable and preserving existing event names and trigger semantics.
- **FR-004**: Every structured event MUST use one nested schema for timestamp, local identity, peer identity, transport, state, reason, connection, message, impact, and event-specific data; all existing consumers MUST migrate atomically with no mixed-schema compatibility mode.
- **FR-005**: Every event MUST contain `ts` as a UTC RFC 3339 timestamp with six fractional digits; output MUST not contain the legacy numeric `timestamp` field.
- **FR-006**: Every common, event-specific, and nested structured field MUST have a declared sensitivity class in the authoritative event definitions and generated catalogue.
- **FR-007**: The formatter MUST partially mask IMSI while retaining MCC/MNC, MSISDN while retaining its country code, IPv4 while retaining the first two octets, and IPv6 while retaining the /48; unmasked logging MUST NOT be configurable.
- **FR-008**: Authentication material and subscriber-profile data MUST never be emitted in logs; a logger safety filter MUST suppress reports containing such content, including OTP/runtime reports, without exposing arbitrary terms or process state.
- **FR-009**: Routing events MUST preserve the F3 SHA-256 Session-Id hash contract and MUST NOT include a raw Session-Id, AVP payload, subscriber profile, or authentication material.
- **FR-010**: OTP supervisor and crash reports MUST be represented in the same single-object JSON stream using the approved safe fields and timestamp schema.
- **FR-011**: The event catalogue MUST be generated deterministically from the authoritative event definitions and include every event and field emitted by tests, field meanings, sensitivity classes, levels, and triggers.
- **FR-012**: The operational documentation MUST define log retention as host-managed journald policy; the application MUST NOT install a rotating-file handler or claim a fixed retention period.
- **FR-013**: Existing protocol, routing, peer admission, lifecycle and telemetry behavior MUST remain unchanged apart from the structured-log event additions, privacy filtering/masking, and schema migration.
- **FR-014**: Documentation, changelog, README status and relevant threat-model/event-processing references MUST be updated with implementation; F4 MUST NOT claim F1, F2, Linux deployment, hosted governance, or release acceptance.

### Key Entities

- **Structured event**: A named event with level, UTC timestamp, nested context, event-specific fields, and declared field sensitivities.
- **Sensitivity class**: A policy label determining whether a value is safe, partially masked, or forbidden from logs.
- **Route availability transition**: The change between a previously usable configured route and an unavailable route, deduplicated for one outage.
- **Retention policy**: The documented host-managed journald retention boundary; no application-owned rotating log file.

## Success Criteria

### Measurable Outcomes

- **SC-001**: Every tested peer-down scenario after route usability emits exactly one realm-unreachable event per outage, and emits no duplicate event for repeated terminal observations.
- **SC-002**: 100% of events emitted by the test suites conform to the single nested schema and contain a parseable RFC 3339 UTC timestamp with six fractional digits.
- **SC-003**: Synthetic privacy markers for IMSI, MSISDN, IPv4 and IPv6 are partially masked exactly as specified; zero synthetic authentication-vector or subscriber-profile markers appear in captured logs.
- **SC-004**: All routing-event fixtures contain only the SHA-256 Session-Id hash and never the raw synthetic Session-Id.
- **SC-005**: Every registered event and field emitted by tests appears in the generated catalogue with its sensitivity class, level and trigger, and the repository's catalogue staleness check passes.
- **SC-006**: Normal startup creates zero rotating-file handlers; retention documentation identifies host-managed journald policy without claiming a duration.
- **SC-007**: Existing F3 routing/wire assertions and peer lifecycle behavior remain passing after event consumers migrate.

## Assumptions

- F3 is accepted locally at 20/20 tasks. The user explicitly permits isolated F4 work while F2 remains at 58/76; F2's requirements, checkboxes, and hosted/release gates remain unchanged.
- F3 has one configured peer per realm. F4 tracks availability for that route and does not add F6 multi-peer routing.
- The timestamp source is OTP Logger's microsecond system-time metadata; a real current UTC timestamp is used only if the metadata is absent or invalid.
- Event definitions remain the single authority for event names, field meanings, sensitivity classes, and levels. The generated catalogue is output, not a second source of truth.
- Logs continue through the existing OTP Logger output; host journald configuration governs retention and is outside application configuration.
- Synthetic data is used for privacy, routing and failure tests; no production subscriber or authentication data is collected.

# Feature Specification: F1 - Peer Connectivity

**Feature Branch**: `master` (no branch hook registered; no feature branch created)

**Created**: 2026-11-01

**Status**: Implementation and local acceptance complete. T051 passed on 2026-11-09
on Linux with OTP 29.1.2; the 2026-11-01 waiver was reopened before that run.
The run verified shell lifecycle/configuration and plain-release start/stop/restart,
along with its focused Common Test cases. See the [T051 validation evidence](quickstart.md#t051-shell-and-plain-release-validation).
The latest full local evidence records 41 EUnit tests, 99 Common Test cases and 91%
combined coverage; all locally executable A1-A21/G1-G3 gates pass. Because T051 used
a temporary configuration redirecting the unavailable F5 history path, it does not
establish Linux production-deployment acceptance. F1 is not tagged or released.

**Input**: User description: "Build the first increment of OpenDSC: peer connectivity
only inside an operator's home network, with no message forwarding."

**Source**: [Refined F1 increment](../../docs/increments/F1.md), including its full command
description, and [constitution v1.0.0](../../.specify/memory/constitution.md).

## Clarifications

### Session 2026-11-01

- Q: Should OpenDSC refuse to start when bootstrap settings are invalid or the peer file is malformed or unreadable for reasons other than being missing? -> A: Yes. Fail startup with a structured error; only missing files and individually invalid entries permit continued startup.
- Q: May multiple configured peers share an IP address, with inbound admission determined by each peer's complete identity-and-address match? -> A: Yes. Complete inbound matches are admitted; otherwise a complete outbound match is wrong_direction, a known address is identity_mismatch, and an unknown address is unknown_address.
- Q: When stopping OpenDSC, should all connected peers be asked to disconnect without waiting for one peer's answer before contacting the next? -> A: Yes. Start all disconnect exchanges without sequential DPA waits; each peer's deadline begins at its DPR transmission.
- Q: Should an otherwise valid peer entry be rejected if it contains an unrecognized field? -> A: Yes. Skip the entry and log unknown_field; only documented peer fields are permitted.
- Q: Should reconnect timing follow OTP/RFC behaviour rather than use a fixed Tc after every failure? -> A: Yes. Tc governs initial attempts and watchdog-process restarts, including received DPR; jittered Tw governs recovery within an existing watchdog.
- Q: May scheduled-retry logs report timing bounds instead of an unobservable exact watchdog delay? -> A: Yes (option A, lower implementation effort). Report exact Tc when known, otherwise labelled Tw lower/upper bounds and timer kind; no OTP timer-observation hook is required.
- Q: May the design use a narrow source-visible socket-delegation option pinned to OTP 29.1.2? -> A: Yes. Preserve gen_tcp/diameter_tcp machinery, require compatibility tests, and exclude private process dictionaries and FSM tracing.
- Implementation clarification for T057: The user confirmed "3002 for valid requests; preserve mandatory protocol errors." Otherwise valid application requests, including P-cleared requests, receive 3002; invalid request/header errors retain their RFC result and use a separate payload-free validation event.

### Session 2026-11-23

- Q: How should configured peer capability Application-Ids be represented?
  → A: Prefer case-insensitive string aliases, including `s6a` instead of
  `16777251` and `relay` instead of `4294967295`, while continuing to accept
  legacy numeric values and decimal strings. The shared F10 configuration
  authority defines the aliases and normalizes them to numeric IDs internally.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Connect to Configured Peers (Priority: P1)

An operator starts OpenDSC with its local identity, listener settings and peer file.
The node connects to outbound peers and accepts connections from authorized inbound
peers, advertising itself as a relay. The operator confirms connectivity from logs.

**Why this priority**: Reliable, correctly identified peer connections are the foundation
for later routing increments.

**Independent Test**: Start the node with one outbound or one inbound test peer and verify
the exchange, connection state and lifecycle logs without sending application traffic.

**Acceptance Scenarios**:

1. **Given** a reachable outbound peer, **When** the node starts, **Then** it connects
   to the configured address and port, completes CER/CEA, and logs `connecting` and `up`
   (increment A1; FR-001, FR-004, FR-006, FR-007).
2. **Given** either connection direction, **When** capabilities are exchanged, **Then**
   the node's CER or successful CEA contains exactly the advertised capabilities in
   FR-006, including the actual connection-local address (A3; FR-006).
3. **Given** a configured inbound peer with matching identity and source address,
   **When** it sends CER, **Then** the node answers with a successful CEA and logs `up`
   (A4; FR-002, FR-003, FR-009).
4. **Given** an outbound peer returning a different Origin-Host or Origin-Realm,
   **When** its CEA arrives, **Then** the connection is rejected, no `up` event is
   emitted, the mismatch is logged, and an outbound retry is scheduled
   (additional constitution acceptance; FR-005, FR-008).
5. **Given** an outbound peer configured with a local bind address, **When** it connects,
   **Then** its source address and advertised Host-IP-Address match that bind address
   (A1/A3 extension; FR-004, FR-006).

### User Story 2 - Reject Unauthorized and Duplicate Connections (Priority: P1)

An operator restricts connectivity to explicitly configured peers. Connections cannot
gain admission merely by reaching the listener, using a known source address or claiming
another peer's identity. A duplicate cannot displace an existing admitted connection.

**Why this priority**: Admission is the security boundary even before routing exists.

**Independent Test**: Use an inbound test peer with controlled source address and
capabilities to attempt each rejection independently, inspecting answers and logs.

**Acceptance Scenarios**:

1. **Given** a source address matching no configured peer, **When** it sends CER,
   **Then** the node reads the CER, sends CEA 3010, closes, and logs
   `admission_rejected` with `unknown_address`, claimed identity and source address
   (A5; FR-009, FR-010).
2. **Given** a configured inbound source address, **When** either Origin-Host or
   Origin-Realm mismatches, **Then** the node sends CEA 3010, closes and logs
   `identity_mismatch`; host-only and realm-only mismatches are tested separately
   (A6; FR-009, FR-010).
3. **Given** a peer configured as outbound, **When** it connects inbound and sends CER,
   **Then** the node sends CEA 3010, closes and logs `wrong_direction`
   (A7; FR-001, FR-010).
4. **Given** an admitted inbound connection, **When** that same peer connects again,
   **Then** the new connection is rejected and logged with `duplicate_connection`,
   closes without CEA, and the original remains usable without a down/up transition
   (A8; FR-011).
5. **Given** inbound and outbound peers sharing an IP address but distinct Origin-Host
   values, **When** CERs are received, **Then** a complete inbound match is admitted,
   a complete outbound match receives 3010 with `wrong_direction`, and an unmatched
   identity receives 3010 with `identity_mismatch`, independent of entry order
   (A6/A7 extension; FR-009, FR-010, FR-018).

### User Story 3 - Detect Failure and Restore Connectivity (Priority: P1)

An operator can distinguish failed connection attempts, incomplete capabilities exchanges,
silent peers and deliberate disconnects, and knows when the next outbound attempt will occur.

**Why this priority**: A connection that appears healthy after failure is operationally
misleading; automatic retries are essential for unattended operation.

**Independent Test**: Make a test peer unreachable, withhold capabilities or watchdog
answers, or send DPR, and inspect the resulting connection and event sequence.

**Acceptance Scenarios**:

1. **Given** an unreachable outbound peer, **When** a connection attempt fails,
   **Then** `connect_failed` and `reconnect_scheduled` are logged and the next attempt
   occurs after Tc; repeated failures continue this cycle (A2; FR-005).
2. **Given** an inbound TCP connection sending no CER, **When** the capabilities deadline
   expires, **Then** it closes and logs `capx_timeout` (A9; FR-007).
3. **Given** an outbound TCP connection receiving no CEA, **When** the capabilities deadline
   expires, **Then** it closes, logs `capx_timeout`, and schedules a retry
   (A9 extension; FR-005, FR-007).
4. **Given** an established peer with no subsequent traffic or watchdog responses,
   **When** watchdog intervals elapse, **Then** the node sends DWR, reports suspect,
   then reports down and closes; an outbound peer is retried according to the
   applicable OTP reconnect timer in FR-005
   (A10; FR-005, FR-012).
5. **Given** an established peer, **When** it sends DPR with each defined Disconnect-Cause,
   **Then** the node answers DPA, closes, logs `dpr_received` and `down`, and retries
   only if the peer is outbound (A11; FR-005, FR-013).

### User Story 4 - Stop Safely and Refuse Application Traffic (Priority: P2)

An operator can stop the node without indefinite waiting. Peers receive a protocol error
instead of having application requests silently dropped or unintentionally forwarded.

**Why this priority**: These boundaries make the connectivity-only increment safe to operate.

**Independent Test**: Establish peers that answer or withhold DPA, stop the node, and
separately send an application request while the node is running.

**Acceptance Scenarios**:

1. **Given** multiple connected inbound and outbound peers, **When** the node is stopped,
   **Then** each receives DPR with DO_NOT_WANT_TO_TALK_TO_YOU; the node logs `dpr_sent`,
   sends all DPRs without waiting for another peer's DPA, closes after each DPA or
   its own deadline measured from DPR transmission, and starts no further outbound attempts
   (A12; FR-014).
2. **Given** a peer withholding DPA during stop, **When** its DPA deadline expires,
   **Then** the connection closes and `dpa_timeout` is logged (A12; FR-014).
3. **Given** an admitted peer sending an otherwise valid application request, **When** the node receives
   it, **Then** it returns a correlated answer with 3002 and the E bit set, forwards
   nothing, logs `diameter.request.rejected`, and exposes no application payload or
   subscriber identifiers in logs (A13; FR-015, FR-019).

### User Story 5 - Load Peer Configuration and Diagnose Problems (Priority: P2)

An operator supplies a startup peer file and uses structured logs to identify rejected
entries without losing correctly configured peers.

**Why this priority**: Partial configuration errors must be visible and must not prevent
valid peer connectivity.

**Independent Test**: Start with valid, partially invalid and missing peer files and
compare admitted peers and configuration events.

**Acceptance Scenarios**:

1. **Given** a peer file with valid entries and one invalid entry, **When** it is loaded,
   **Then** only the invalid entry is skipped, `peer_invalid` identifies it and its
   reason, valid peers remain available, and `peers_loaded` reports loaded/skipped counts
   (A14; FR-016, FR-017).
2. **Given** the configured peer file is missing, **When** the node starts, **Then** it
   starts with no peers, keeps its listener available, and logs `diameter_file_missing`
   at warning level; any subsequently received CER is rejected (A15; FR-003, FR-017).
3. **Given** a running node, **When** the peer file changes, **Then** active configuration
   remains unchanged until restart (FR-016).
4. **Given** two otherwise valid entries sharing an id or Origin-Host, **When** the file
   is loaded, **Then** the first valid occurrence is retained, the later entry is skipped,
   and `peer_invalid` identifies `duplicate_id` or `duplicate_origin_host`
   (A14 extension; FR-017, FR-018).
5. **Given** invalid bootstrap settings, malformed whole-file JSON or an unreadable file
   other than file-not-found, **When** startup is attempted, **Then** startup fails with
   the structured configuration error specified below (FR-017 extension; Assumptions).
6. **Given** an otherwise valid peer entry containing an unrecognized field, **When**
   the file is loaded, **Then** that entry is skipped and `config.peer_invalid` identifies
   `unknown_field` and the offending field name, while other valid peers remain available
   (A14 extension; FR-017).
7. **Given** a peer capability definition using a registered Application-Id alias,
   its decimal string, or its numeric value, **When** the peer configuration is
   validated, **Then** each accepted form identifies the same capability, the
   canonical string form is preferred for new configuration, and an unknown or
   field-inappropriate alias is rejected.

### Edge Cases

- Repeat all address-dependent acceptance scenarios over IPv4 and IPv6. The single
  listener and outbound peers need not all use the same address family.
- Validate missing/malformed fields, duplicate ids/Origin-Host, invalid direction, invalid ports,
  unknown fields, inbound-only restrictions and local/remote address-family mismatch individually.
- Two different entries must not combine to satisfy one inbound admission match.
- Shared source addresses are allowed; admission and rejection reasons depend on
  complete matches rather than the first entry with the same address.
- Simultaneous duplicate inbound arrivals must never produce two admitted connections
  for the same configured peer.
- Failed connection attempts and unknown inbound peers have incomplete context; logs
  must not invent identities, configured ids or endpoint values.
- A healthy peer answering DWR must remain up without spurious down or reconnect events.
- Stop during a reconnect wait or capabilities exchange must close pending connections
  and cancel retries; DPR applies to peers whose capabilities exchange completed.
- Malformed JSON and unreadable files are not equivalent to a missing file; see Assumptions.
- Watchdog jitter and state-machine timing require standards verification during planning;
  the refined increment's nominal Tw/2Tw/3Tw sequence is not a license to replace RFC 3539.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Each configured peer MUST have exactly one direction, inbound or outbound.
- **FR-002**: Connectivity MUST use TCP over IPv4 or IPv6; addresses are literal IP
  addresses, with one address per peer.
- **FR-003**: The node MUST expose one listener on one configured address and port;
  the default port is 3868.
- **FR-004**: The node MUST connect to each outbound peer's configured address and port,
  using its optional local bind address when supplied.
- **FR-005**: While running, the node MUST schedule the next outbound attempt after
  global Tc for initial connection attempts and watchdog-process restarts, including
  capabilities-exchange failure and received DPR with any defined Disconnect-Cause.
  Recovery within an existing watchdog after an established connection fails MUST
  follow RFC 3539 and OTP's jittered Tw instead of a fixed Tc. Both global settings
  default to 30 seconds. The node MUST NOT initiate connections to inbound peers.
- **FR-006**: By default, CER and successful CEA MUST advertise only
  Auth-Application-Id 0xFFFFFFFF (Relay). When a peer explicitly configures
  `advertised_applications`, advertise those application IDs instead of Relay
  for that peer; a Relay-only capability MUST remain distinct from
  application-specific capabilities. CER and successful CEA also carry
  configured Origin-Host and Origin-Realm, Host-IP-Address equal to that
  connection's local address, configured Vendor-Id (default 10415),
  Supported-Vendor-Id 10415 and Product-Name "OpenDSC".
  Firmware-Revision and Origin-State-Id MUST be absent.
- **FR-007**: The capabilities exchange MUST complete within one globally configured
  deadline, default 5 seconds: wait for CER from inbound TCP acceptance and for CEA
  from outbound CER transmission. On expiry the node MUST close and log the timeout.
- **FR-008**: An outbound CEA's Origin-Host and Origin-Realm MUST match the configured
  peer before admission. A mismatch MUST close the connection and emit an explicit
  rejection reason; FR-005 then applies.
- **FR-009**: Every inbound CER MUST be admitted only if its Origin-Host, Origin-Realm
  and actual TCP source IP jointly match one configured inbound peer. The source IP
  means the observed transport address, not a claimed Host-IP-Address AVP.
- **FR-010**: Failed inbound admission MUST send CEA with DIAMETER_UNKNOWN_PEER (3010)
  and close. Logs MUST distinguish `unknown_address`, `identity_mismatch` and
  `wrong_direction` and include the claimed identities and actual source address.
  After checking for a complete inbound match, rejection classification MUST be:
  a complete outbound identity/address match is `wrong_direction`; otherwise an
  address present in any configured peer is `identity_mismatch`; otherwise it is
  `unknown_address`. Entry order MUST NOT affect the result. FR-011 applies separately
  to duplicates of a completely matched inbound peer.
- **FR-011**: A second connection for an already-connected inbound peer MUST be
  rejected by closing the new connection without CEA while retaining the existing
  connection, with reason `duplicate_connection`.
- **FR-012**: The watchdog MUST follow RFC 3539 with one global Tw, default 30 seconds
  and minimum 6 seconds. For an unresponsive peer the nominal sequence is DWR after
  one idle interval, suspect after the next, and down/close after the next, subject
  to RFC timer jitter and recovery rules. State changes MUST be logged.
- **FR-013**: On received DPR, the node MUST send DPA, close and log the cause.
  Outbound retries MUST follow FR-005 regardless of Disconnect-Cause.
- **FR-014**: On stop, the node MUST send DPR with DO_NOT_WANT_TO_TALK_TO_YOU to
  every connected peer and wait no longer than the globally configured DPA timeout
  (default 2 seconds) for each response. It MUST close on response or timeout, log
  sent DPR and DPA timeouts, and stop initiating or admitting new connections.
  All connected peers MUST be sent DPR without sequential DPA waits. Each DPA
  deadline MUST begin at that peer's DPR transmission; an unresponsive peer MUST
  NOT delay sending DPR to another peer.
  Outer stop/teardown timeouts MUST accommodate the configured DPA timeout plus
  documented bounded signaling and final-event processing; they MUST NOT truncate
  valid exchanges through shorter default call or supervisor timeouts. Overall
  shutdown MUST use one shared budget, not accumulate per-peer DPA waits.
- **FR-015**: Every otherwise valid application request MUST receive DIAMETER_UNABLE_TO_DELIVER (3002)
  as a protocol-error answer, with E bit set and RFC-compliant request correlation.
  No application request MUST be forwarded or delivered to a backend.
  Each rejection MUST emit `diameter.request.rejected` without application payload
  or subscriber identifiers.
  Mandatory protocol validation errors take precedence (for example R+E flags yield
  3008 and unsupported version yields 5011), with `diameter.request.invalid` recording
  the actual result instead. P cleared alone does not bypass the 3002 policy.
- **FR-016**: Bootstrap settings MUST be read from release configuration and operational
  peers from a JSON object with a `peers` array, once at startup. F1 MUST NOT require
  a peer-file schema version or support runtime changes or YAML.
- **FR-017**: Invalid peer entries MUST be skipped and logged while valid entries
  are used. Missing peer files MUST produce a warning and a running node with no peers.
  Successful reads MUST report loaded and skipped counts.
  Invalid bootstrap settings, malformed whole-file JSON, a missing/non-array `peers`
  member, and read errors other than file-not-found MUST fail startup with the
  corresponding structured configuration error; they MUST NOT become an empty-peer
  successful startup.
  Peer entries MUST contain only the documented fields. An entry with any unknown
  field MUST be skipped with `config.peer_invalid`, reason `unknown_field` and the
  offending field name; unrecognized fields MUST NOT be silently ignored.
- **FR-018**: Peer ids and peer Origin-Host values MUST each be unique within the file,
  including across directions. Identity comparison MUST follow DiameterIdentity rules.
  The first valid occurrence MUST be retained; later duplicates MUST be skipped and
  logged with `duplicate_id` or `duplicate_origin_host` respectively.
  IP addresses MAY be shared across peers, including across directions.
- **FR-019**: Every lifecycle/configuration event MUST be a single structured JSON
  object using the event definitions below. Peer events MUST carry complete context
  with truthful identity provenance and known endpoints, and state transitions MUST
  include previous/new state. Application payloads and secrets MUST NOT be logged.
- **FR-020**: F1 MUST deliver an updated README and configuration reference describing
  startup, peer configuration, defaults, current capabilities and exclusions.
- **FR-021**: F1 MUST remain startable interactively and as a plain release; it MUST
  introduce no management interface, metrics, tracing, alarms or systemd dependency.
- **FR-022**: Where peer definitions configure advertised Application-Ids, the
  configuration MUST accept supported case-insensitive string aliases, unsigned
  numeric values and decimal numeric strings. `relay` MUST represent
  `4294967295` only where the Relay Application-Id is valid; a Relay-only
  capability MUST remain distinct from a list of application-specific
  capabilities. Numeric input MUST remain backward compatible. Supported
  aliases MUST include the registered application names, including `cx`,
  `sh`, `s6a`/`s6d` and `s13`, with `relay` for the special Relay identifier.
  Their exact numeric mapping is owned by F10's shared configuration
  normalization. Names are preferred in operator configuration and in
  human-facing capability views.

### Configuration Items

Bootstrap settings are read once at startup. Names follow the refined increment;
all timers are global, and the reference must explain their units and validation.

| Setting | Type / constraint | Default |
|---------|-------------------|---------|
| `origin_host` | DiameterIdentity | Required |
| `origin_realm` | DiameterIdentity | Required |
| `listen_address` | IPv4 or IPv6 literal | Required |
| `listen_port` | Integer, 1-65535 | 3868 |
| `vendor_id` | Unsigned 32-bit integer | 10415 |
| `diameter_file` | File path | Required |
| `tc_ms` | Positive integer, milliseconds | 30000 |
| `tw_ms` | Integer, milliseconds, at least 6000 | 30000 |
| `capx_timeout_ms` | Positive integer, milliseconds | 5000 |
| `dpa_timeout_ms` | Positive integer, milliseconds | 2000 |

| Peer field | Type / constraint | Required |
|------------|-------------------|----------|
| `id` | Non-empty string, unique within file | Yes |
| `origin_host` | DiameterIdentity matching CER/CEA; unique within file | Yes |
| `origin_realm` | DiameterIdentity matching CER/CEA | Yes |
| `direction` | `inbound` or `outbound` | Yes |
| `address` | One IPv4 or IPv6 literal; may be shared by multiple peers | Yes |
| `port` | Integer, 1-65535; forbidden for inbound peers | Outbound only |
| `local_address` | IP literal of same family as `address`; forbidden for inbound peers | No |
| `advertised_applications` | Nonempty, unique list of Application-Ids with an application-module binding | No |

Missing/malformed required fields, duplicate ids/Origin-Host, inbound `port`/`local_address`,
unknown fields, invalid ports and mismatched bind-address family are invalid entries (FR-017).

### Log Events

Use the shared [project log schema](../../docs/project-plan.md#92-structured-log-schema).
Common F1 fields are timestamp, level, stable event name, node/service and local
Origin-Host/Origin-Realm. Peer context includes configured id, peer Origin-Host/
Origin-Realm, identity source (`cer`, `cea`, `configuration`), vendor/product/
applications when known, initiator/responder role, TCP, local/remote addresses and
ports. Unavailable values MUST be explicitly represented as unknown (JSON null);
claimed identities MUST remain distinguishable from configured identities.
Trace/span and routing-impact fields belong to later increments.

| Event | Level | Trigger | Additional required information |
|-------|-------|---------|---------------------------------|
| `diameter.peer.connecting` | info | Outbound attempt starts | Attempt number |
| `diameter.peer.connect_failed` | warning | Outbound attempt fails | Reason |
| `diameter.peer.reconnect_scheduled` | info | Retry scheduled | Attempt, timer kind (`tc` or `tw`), timing kind (`exact` or `bounded`), `delay_min_ms`, `delay_max_ms`; exact known Tc has equal bounds, Tw uses configured Tw ±2000 ms |
| `diameter.peer.capx_timeout` | warning | CER/CEA deadline expires | Direction, deadline |
| `diameter.peer.admission_rejected` | warning | Admission or duplicate rejection | Reason, claimed identities, source address |
| `diameter.peer.up` | info | Exchange completes and peer admitted | Previous/new state |
| `diameter.peer.down` | warning | Connection closes | Reason, previous/new state, uptime when known |
| `diameter.peer.watchdog` | info for okay; warning for suspect/down | Watchdog state changes | Previous/new state |
| `diameter.peer.dpr_received` | info | DPR received | Disconnect-Cause |
| `diameter.peer.dpr_sent` | info | Local DPR sent | Disconnect-Cause |
| `diameter.peer.dpa_timeout` | warning | Stop-time DPA deadline expires | Deadline |
| `diameter.request.rejected` | warning | Application request answered with 3002 | Full peer context, header command code/Application-Id, result code 3002, reason `forwarding_disabled`; no payload or subscriber identifiers |
| `diameter.request.invalid` | warning | Application request fails mandatory protocol validation | Full peer context, header command code/Application-Id, actual protocol result, reason `protocol_validation_failed`; no payload or subscriber identifiers |
| `config.peers_loaded` | info | Peer file successfully read | Path, loaded/skipped counts |
| `config.peer_invalid` | warning | Entry skipped | Entry index or id, reason, known peer context |
| `config.diameter_file_missing` | warning | Configured file missing | Path |
| `config.bootstrap_invalid` | error | Invalid bootstrap prevents startup | Setting, validation reason; no secret values |
| `config.diameter_file_invalid` | error | Invalid whole-file JSON/structure prevents startup | Path, validation reason |
| `config.diameter_file_read_failed` | error | Read failure other than file-not-found prevents startup | Path, failure reason |

Outbound identity mismatch uses `diameter.peer.admission_rejected` with
`identity_mismatch` and initiator role. Application-rejection events carry only the
listed header information, never a decoded message, Session-Id or other AVP values.
Configuration-error events do not imply successful startup.
Capabilities-timeout events include `direction` (`inbound` for CER wait, `outbound`
for CEA wait) and `deadline_ms`, even before exchanged identities are known.

Scheduled-retry timing MUST distinguish an exact known delay from a bound. For Tw,
report `delay_min_ms = tw_ms - 2000` and `delay_max_ms = tw_ms + 2000`, not a
fabricated selected jitter value. Exact Tc must account for OTP's rapid-restart guard;
if the effective delay is not observable, report truthful bounds instead. Acceptance
compares actual reconnect attempts with the applicable bounds and scheduler tolerance.
This changes logging precision only, not admission or actual retry behaviour.

### Alarms

F1 introduces no alarms, raise/clear conditions or alarm severities. Rejection and
failure conditions are events only; F5 adds the corresponding alarms. Acceptance
must confirm that F1 generates the listed logs without relying on alarm management.

### Security and Privacy Considerations

- TCP is for the operator's trusted home-network environment, not an authenticated
  or encrypted interconnect. Matching identity and source address does not substitute
  for TLS, which is deferred to F9.
- Admission requires one complete match, not a mix of fields across entries;
  outbound identity is verified as well. Rejection/duplicate tests exercise this boundary.
- F1 must not decode application payloads, log subscriber data or authentication
  material, or forward traffic. A13 must verify the error answer and absence of payload
  in collected logs; this includes a request carrying synthetic sensitive AVPs.
- Claimed peer identities are untrusted input and must remain valid escaped JSON data,
  not injected log records. Acceptance includes identities containing JSON metacharacters.
- Management authentication/authorization, command screening, log rotation/retention
  and packet capture are deferred with their corresponding management, F12, F4 and
  F17 features; F1 introduces no such access paths.

### Standards Traceability

| Behaviour | Defining reference | Requirements |
|-----------|--------------------|--------------|
| TCP transport and peer establishment | RFC 6733 sections 2.1, 5.6 | FR-001 to FR-005 |
| Relay capabilities, CER/CEA and unknown peer | RFC 6733 sections 2.4, 5.3, 5.3.1, 5.3.2 | FR-006 to FR-010 |
| Duplicate peer connection boundary | RFC 6733 sections 5.6, 5.6.4 | FR-011 |
| Watchdog messages and failure detection | RFC 6733 sections 5.5.1, 5.5.2; RFC 3539 section 3.4 | FR-012 |
| Disconnect exchange and cause | RFC 6733 sections 5.4, 5.4.1 to 5.4.3 | FR-013, FR-014 |
| Unable-to-deliver protocol error | RFC 6733 sections 7.1.3, 7.2 | FR-015 |

One-direction configuration, reject-new/keep-existing duplicate policy and retry after
every remote Disconnect-Cause are explicit project requirements; election is excluded.
Planning must record any unresolved standards interpretation rather than assume it.
No 3GPP application-specific behaviour is introduced by F1.

### Key Entities *(include if feature involves data)*

- **Node bootstrap configuration**: Local identity, listener, vendor identity, peer-file
  location and global timers; immutable for the duration of a run.
- **Configured peer**: Stable id, expected identity/realm, connection direction and
  endpoint; authorizes admission or defines an outbound destination.
- **Peer connection**: Actual local/remote endpoints, direction, exchanged capabilities,
  admission status, watchdog state and connection lifetime; distinct from configuration.
- **Lifecycle event**: Timestamped observation carrying peer provenance, known endpoints,
  state change/reason and applicable timing information.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: All 21 refined increment acceptance scenarios (A1-A21) and their extensions above
  pass; every address-dependent scenario passes over both IPv4 and IPv6.
- **SC-002**: 100% of unauthorized and duplicate attempts in the acceptance matrix are
  rejected; no existing admitted connection is displaced by a duplicate.
- **SC-003**: Every inspected CER/successful CEA contains the specified relay capabilities,
  and every tested valid application request returns correlated 3002 with E set and no forwarding;
  mandatory protocol errors retain their RFC result and payload-free validation event.
- **SC-004**: Both capabilities-timeout directions close at the configured deadline;
  outbound attempts follow the applicable Tc or jittered Tw timing in FR-005.
  Timer tests record elapsed time with a documented scheduler tolerance and verify
  the lower and upper bounds for the applicable timer rather than a universal fixed Tc.
- **SC-005**: Unresponsive peers traverse the required watchdog states and close within
  the standards-defined timer bounds; responsive peers remain up. Stop sends DPR to
  every connected peer without sequential DPA waits and closes each by its independent
  DPA deadline within documented test tolerance. A test with multiple silent peers
  MUST verify that their timeout waits overlap rather than accumulate.
  Repeat with `dpa_timeout_ms=6000` through public stop and supervisor teardown;
  all peers retain their independent deadlines and required terminal events despite
  the timeout exceeding conventional 5-second outer defaults.
- **SC-006**: 100% of required lifecycle/configuration events parse as single JSON objects
  with required context and reasons; operators can distinguish rejection, failure,
  retry and shutdown solely from those events, with no application payload exposed.
- **SC-007**: All invalid-entry cases skip the offending entry and preserve valid peers;
  missing-file startup remains operational with zero configured peers and a warning.
  Invalid bootstrap settings and whole-file parsing/structure/read failures other
  than file-not-found fail startup with the specified error event in every tested case.
- **SC-008**: F1 is not considered implemented until all tests pass, combined core
  coverage is at least 80%, local constitution quality gates pass, and the README and
  configuration reference describe the delivered behaviour. Specification checklist
  completion alone does not mean these implementation outcomes have passed.
- **SC-009**: Each supported peer capability alias, decimal string and numeric
  value resolves to the same Application-Id; invalid names and invalid
  Relay/application combinations are rejected without changing peer
  capabilities.

## Assumptions

- This is connectivity-only F1. Routing/forwarding start in F3; proxy/DEA, backend
  integration, SCTP, TLS, election, alarms, runtime changes, management, metrics,
  tracing and systemd integration are excluded.
- The refined F1 and constitution govern applicability: full documentation, governance,
  CI, fuzzing and threat-model backfill start in F2; independent interoperability
  testing starts in F7. F1 uses the project's own test peers.
- Implementation choices and verification of underlying protocol facilities belong in
  the plan, not this specification. Planning must verify per-connection Host-IP-Address,
  admission access to source IP, duplicate restriction semantics, timer jitter/recovery,
  shutdown DPR behaviour, all-cause outbound reconnects and 3002 error construction.
- Nominal watchdog intervals in increment A10 are interpreted subject to RFC 3539,
  including permitted jitter; no performance or fixed throughput target is introduced.
- Invalid bootstrap values, malformed whole-file JSON, a missing/non-array `peers`
  member, and read failures other than file-not-found fail startup with an explicit
  structured error. Only a missing file and individually invalid entries receive the
  specified continue-startup treatment, as confirmed in FR-017.
- Within duplicate-id/Origin-Host validation the first valid occurrence is retained and
  subsequent occurrences skipped. Unknown peer-entry fields invalidate the entry,
  as confirmed in FR-017.
- Event names from the refined F1 take precedence over earlier illustrative names in
  the shared design reference. Unknown log context uses null, never a fabricated value.
- Bootstrap/whole-file validation, healthy watchdog behaviour, shutdown during pending
  reconnect/exchange, and log escaping require the explicit A16-A21 acceptance tests.
- Decisions confirmed during specification on 2026-11-01: close duplicate inbound
  connections without CEA; require unique peer Origin-Host; log each application
  rejection without payload. The clarification phase has confirmed configuration
  failure handling, shared-address admission, independent shutdown waits and unknown-field
  rejection. During planning, the operator approved OTP/RFC reconnect timing in FR-005.
  The [implementation plan](plan.md) resolves G1-G3 through a source-verified, approved
  socket adapter and explicit connection ownership. Compatibility and acceptance
  tests remain mandatory during implementation; design completion is not a claim
  that those tests have passed.

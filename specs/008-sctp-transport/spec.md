# Feature Specification: F8 SCTP Transport

**Feature Branch**: `main`

**Created**: 2026-11-10

**Status**: Draft; clarified interactively, ready for planning

**Input**: User description: "Extend the agent so each configured peer can use SCTP as well as TCP, per RFC 6733 section 2.1, with the transport selected per peer in the configuration, for both inbound and outbound connections. Support single-homed and multihomed associations (several local and remote addresses per peer). When one path of a multihomed association fails, traffic continues on the remaining path without the Diameter connection going down. Log events: association up and down with all local and remote addresses, path down and path up with the affected address. Alarm: SCTP path down (minor), raised while a path of a live association is unavailable and cleared when it returns. The existing relay behaviour and its tests must work unchanged over SCTP, and SCTP is verified in the interoperability lab. Out of scope: TLS and DTLS."

## Clarifications

### Session 2026-11-10

- F7 (interoperability lab) is on stand-by by owner decision; F8 proceeds
  first. The project plan lists F7 as an F8 prerequisite; that ordering is
  waived. F8 is implemented and locally accepted with the independent
  SCTP verification (Principle XVII) recorded as an **open gate** ("interop
  verification pending") until F7 resumes and records the result.
- Inbound admission of a multihomed association is strict: every remote
  address of the association MUST be in the configured peer's address set,
  otherwise the association is rejected.
- Peer file shape: new fields `transport` (`tcp` or `sctp`, default `tcp`),
  `addresses` and `local_addresses`. `address` and `local_address` (scalars)
  serve TCP and single-homed SCTP. Giving both the scalar and the array form
  of the same side is invalid, and so is mixing a scalar on one side with an
  array on the other.
- The default transport is `tcp`.
- **Explicit addresses on both sides for every peer** (amends the earlier
  decision that existing peer files stay valid): every peer, TCP and SCTP,
  inbound and outbound, MUST state its remote and its local address(es). This
  is a deliberate **breaking change** to F1's peer file (F1 made `local_address`
  optional for outbound and forbidden for inbound). Peer files written before
  F8 therefore need a migration: entries without the local side are skipped
  and logged under the existing peer-file rule.
- The inbound SCTP listener has its own bootstrap settings and is off unless
  configured.
- The original unavailable-SCTP rule required a configured listener to fail
  startup and invalid SCTP peer entries to be skipped. This is superseded by
  F10 complete-document handling and the 2026-11-16 inactive-spare decision.
- The "SCTP path down" alarm has no raise or clear debounce and no startup
  grace beyond the SCTP stack's own failure detection; flaps update the same
  alarm identity.
- A path is identified by the configured peer and its **remote address**. Events
  also list the association's local addresses.
- A path that is unreachable when the association comes up is treated as a
  path down: the peer is up on the reachable path, the path-down event is
  logged and the minor alarm is raised, and both clear when the path becomes
  reachable.
- Path-state observation uses an OpenDSC wrapper over the SCTP transport to
  receive notifications first; if that is impossible, periodic association
  status polling; OTP is never forked or patched.
- Address lists hold at most 2 addresses (remote and local); a peer is
  therefore at most dual-homed. All addresses of one peer are of the same IP
  family.
- Address rules by peer: the remote side is `address` (scalar) or `addresses`
  (1 or 2), and the local side is `local_address` (scalar) or `local_addresses`,
  with the same count as the remote side (1 for single-homed, exactly 2 for
  multihomed). **Outbound**: local addresses are the source addresses the node
  binds. **Inbound**: remote addresses are the complete set the peer may use,
  and local addresses are the node's listener addresses that peer is allowed
  to connect to; each MUST be one of the node's configured listener addresses
  (`listen_address` for TCP, `sctp_listen_addresses` for SCTP). TCP peers
  are always single-address.
- Path-failure tests in two Linux network namespaces joined by two veth pairs
  are excluded from the default run and CI coverage gate but MUST be run and
  recorded once (date and counts) before F8 local acceptance.
- SCTP parameter sets are named sets defined in a sibling `sctp_parameter_sets`
  object of the peer file and referenced from an SCTP peer by
  `sctp_parameters`. An omitted reference selects a built-in `default` set.
  An unknown name invalidates only that peer entry.
- Configurable parameters: heartbeat interval, path max retransmissions,
  association max retransmissions, RTO (initial, min, max), SACK timeout.
  Stream counts and delivery order are not configurable.
- Consistency rule: association max retransmissions MUST be less than or
  equal to path max retransmissions multiplied by the number of paths of
  the peer. On violation the peer still starts, a **warning** alarm
  `sctp_parameters_inconsistent` is raised for that peer, and a log event
  records both values and the path count.
- The built-in `default` set uses RFC 9260 recommended values except
  association max retransmissions, which is 5 so that the consistency rule
  holds for single- and dual-homed peers. This is a documented deliberate
  deviation.
- Names: alarms `sctp_path_down` and `sctp_parameters_inconsistent`; events
  `diameter.sctp.association_up`, `diameter.sctp.association_down`,
  `diameter.sctp.path_down`, `diameter.sctp.path_up` (final spelling confirmed
  in the plan).

- **Interfaces and VRFs**: every peer MAY be bound to a network device (an
  interface or a VRF device) with an optional `bind_device`, and every listener
  MAY be bound to a device, for TCP and SCTP alike. Addresses are unique only
  within a device. A peer without `bind_device` uses no device binding. Several
  listeners per transport are supported, each with its own addresses, port and
  optional device. Linux only. Decided after the question whether multiple
  interfaces and VRFs were covered; they were not, until this decision.
- Q: What is the maximum delay between an SCTP path failing and the
  `sctp_path_down` alarm/event? → A: Path state is polled every 1 s; the
  alarm and event MUST appear within 2 s of the path failing (recommended
  option accepted by default, as the owner was unavailable).

### Session 2026-11-12

- The two-second path-event/alarm bound starts when the kernel reports the
  path inactive or active, not when the physical fault or repair occurs.
  Retain the existing parameter defaults, including the 30-second heartbeat.
  Acceptance measures physical-to-kernel detection separately and shares one
  two-second deadline between the corresponding event and alarm assertions.

### Session 2026-11-16

- Unassigned SCTP listener endpoints remain inactive spares, consistent with
  F10's dedicated-listener and warm-update contract. Only an endpoint assigned
  to an inbound peer is activated. An SCTP peer requires an eligible runtime
  and kernel support; an inactive spare alone does not. This supersedes the
  earlier requirement that every configured SCTP listener must start or fail.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Run a Diameter peer over single-homed SCTP (Priority: P1)

An operator selects SCTP, instead of TCP, for an individual peer in the peer
file. The node accepts inbound SCTP associations from inbound SCTP peers and
opens SCTP associations to outbound SCTP peers; capabilities exchange,
watchdog, disconnect, admission and lifecycle logging behave as for TCP. Peers
that do not select a transport keep using TCP.

**Why this priority**: Nothing else in this feature exists without per-peer
SCTP transport (RFC 6733 section 2.1).

**Independent Test**: With one SCTP inbound peer, one SCTP outbound peer and
one TCP peer on loopback, verify each connects, completes capabilities
exchange, exchanges watchdogs and disconnects cleanly, and the TCP peer is
unaffected.

**Acceptance Scenarios**:

1. **Given** an outbound peer with `transport: sctp` and one remote and one local address, **When**
   the node starts, **Then** an association is established, CER/CEA completes
   against the configured identity and the peer is up.
2. **Given** an inbound SCTP peer, **When** it opens an association from its
   configured address to the SCTP listener, **Then** its CER is admitted under
   the F1 identity rules and the peer is up.
3. **Given** a peer without `transport` but with explicit remote and local
   addresses, **When** the peer file loads, **Then** the peer uses TCP with F1's
   behaviour.
4. **Given** a second association from an already-connected inbound SCTP peer,
   **When** its CER arrives, **Then** it is rejected, the existing connection
   is kept and the duplicate-connection alarm behaviour of F5 applies.
5. **Given** a peer entry (TCP or SCTP, either direction) with no local
   address, **When** the peer file loads, **Then** the entry is skipped and
   logged with the missing field.
6. **Given** an inbound peer, **When** its connection arrives at a node address
   that is not in the peer's configured local set, **Then** it is rejected
   even if the source address is correct.

---

### User Story 2 - Survive the loss of one path of a multihomed association (Priority: P1)

An operator configures a dual-homed peer (2 remote and 2 local addresses).
When one network path fails, the association keeps carrying Diameter traffic on
the remaining path; the Diameter connection does not go down and requests
continue to be relayed.

**Why this priority**: Path redundancy inside one connection is the reason to
choose SCTP for signalling links.

**Independent Test**: On two paths between node and peer, fail one while
requests are relayed and verify the peer stays up, no peer or realm alarm is
raised and relay continues; restore it and verify traffic is still correct.

**Acceptance Scenarios**:

1. **Given** an established dual-homed association, **When** the link to one
   remote address fails, **Then** the peer stays up and requests are answered
   over the remaining path.
2. **Given** the failed path, **When** it recovers, **Then** the path is
   reported available again and the association is unchanged.
3. **Given** all paths fail until the association is lost, **When** failure
   detection concludes, **Then** the peer goes down and the existing peer-down
   and reconnect behaviour applies.

---

### User Story 3 - Observe association and path state (Priority: P1)

An operator sees in the structured log when an association comes up or goes
down with all its addresses, and when a path goes down or returns. The minor
alarm `sctp_path_down` is active while a path of a live association is
unavailable.

**Why this priority**: A degraded path is silent to Diameter clients because
traffic continues; without logs and an alarm, lost redundancy goes unnoticed.

**Independent Test**: Fail and restore one path of a live association and check
log events, the active alarm, its clearing and its history entry.

**Acceptance Scenarios**:

1. **Given** an association is established, **When** it comes up, **Then** an
   association-up event lists every local and remote address with the standard
   peer context.
2. **Given** a live association with a failed path, **When** the path is
   reported unavailable, **Then** a path-down event names the affected remote
   address and one minor `sctp_path_down` alarm is active for that peer and
   remote address.
3. **Given** the alarm is active, **When** the path returns, **Then** a path-up
   event is logged and the alarm clears.
4. **Given** the alarm is active, **When** the association goes down, **Then**
   the path alarm clears (peer-down covers the outage) and no path alarm
   remains for a connection that no longer exists.
5. **Given** an outbound dual-homed peer with one remote address unreachable at
   connect time, **When** the association comes up on the other path, **Then**
   the peer is up, a path-down event is logged and `sctp_path_down` is raised
   for the unreachable address; it clears when that address becomes reachable.

---

### User Story 4 - Tune SCTP behaviour with named parameter sets (Priority: P2)

An operator defines named SCTP parameter sets in the peer file (heartbeat
interval, path and association max retransmissions, RTO and SACK timeout)
and assigns one to each SCTP peer. Peers without an assignment use the
built-in `default` set. The node warns, with an alarm, when a peer's
association max retransmissions exceed its path max retransmissions multiplied
by its number of paths.

**Why this priority**: These parameters decide how fast a path is declared
down; operators need to adjust them, but the feature works with the defaults.

**Independent Test**: Load a peer file with two sets, one consistent and one
not, assigned to dual-homed and single-homed peers; verify applied values, the
alarm only for the violating peers and rejection of an unknown set name.

**Acceptance Scenarios**:

1. **Given** a peer referencing a defined set, **When** its association is
   established, **Then** the set's values are applied to the association.
2. **Given** a peer without `sctp_parameters`, **When** it starts, **Then** the
   built-in `default` set applies and raises no warning for single- or
   dual-homed peers.
3. **Given** a set with association max retransmissions 12 and path max
   retransmissions 5 used by a dual-homed peer (12 > 10), **When** the peer
   file loads, **Then** the peer starts, `sctp_parameters_inconsistent` is
   raised for that peer and a log event records both values and the path count.
4. **Given** the same set used by a single-homed peer (12 > 5), **Then** the
   alarm is raised for that peer too, and a set with association max
   retransmissions 5 and path max retransmissions 5 raises no alarm for either.
5. **Given** a peer referencing an unknown set name, **When** the file loads,
   **Then** that entry is skipped and logged and other peers start normally.

---

### User Story 5 - Relay behaves identically over SCTP (Priority: P2)

Every relay, routing, logging and alarm behaviour of F1 to F6 works unchanged
when the peers involved use SCTP, in any mix of TCP and SCTP peers.

**Why this priority**: Transport must be invisible to routing; it is P2 only
because it is verified by re-running existing suites.

**Independent Test**: Run the existing integration suites parameterised over
TCP and SCTP and obtain identical results; relay a request from a TCP peer to
an SCTP peer and back.

**Acceptance Scenarios**:

1. **Given** the existing F1, F3 and F6 integration scenarios, **When** the
   peers use SCTP, **Then** all pass with no change to their assertions.
2. **Given** a request arriving over TCP routed to an SCTP peer, **When** it is
   relayed, **Then** the answer returns to the TCP originator with identifiers
   and AVPs preserved.

---

### User Story 6 - Verify SCTP against an independent implementation (Priority: P2)

The project owner runs the SCTP scenarios against an independent Diameter
implementation in the F7 lab and records the result (Principle XVII).

**Why this priority**: Required for final acceptance, but F7 is on stand-by, so
this is an open gate, not a precondition for local acceptance.

**Independent Test**: Follow the F7 SCTP runbook once F7 exists.

**Acceptance Scenarios**:

1. **Given** the F7 lab, **When** the independent implementation connects over
   single-homed SCTP, **Then** capabilities exchange, watchdog, relay and
   disconnect succeed and the result is recorded.
2. **Given** the lab can provide two paths, **When** one is failed, **Then**
   the association survives and the result is recorded; otherwise the report
   states multihoming was not verified independently.

### Edge Cases

- The `sctp` kernel module is not loaded: a configuration requiring an SCTP
  peer is rejected with a structured diagnostic naming the prerequisite.
  An unassigned SCTP listener remains inactive; F10's complete-document
  rejection and startup recovery rules apply rather than skipping entries.
- The OTP release lacks the SCTP ERROR/ABORT chunk parsing fix: SCTP is
  refused for configurations requiring an SCTP peer, with a diagnostic naming
  the minimum patch level; an unassigned listener remains inactive.
- Invalid entries are skipped and logged with field and reason: unsupported
  `transport`; a missing local or remote side on any peer; scalar and array
  form of one side together, or scalar on one side and array on the other;
  empty or more than 2 addresses; duplicate addresses; mixed IP families within
  a peer; unequal local and remote counts; `addresses` or `local_addresses` on
  a TCP peer; an inbound local address that is not a configured listener
  address; unknown `sctp_parameters` name; invalid or out-of-range parameter
  values; a malformed `sctp_parameter_sets`.
- A peer file written before F8 (no local address): every entry is skipped and
  logged; the node starts with no usable peers and a warning, as F1 does for a
  missing file. The migration and this behaviour are documented.
- Inbound association reports a remote address outside the configured set:
  rejected, with an admission-rejected event naming the offending address.
- Inbound association from a configured address whose Origin-Host or
  Origin-Realm does not match: rejected as for TCP, with the existing reason.
- All configured remote addresses of an outbound peer are unreachable: the
  existing connect-failed and reconnect behaviour applies; no path alarm
  exists without a live association.
- A path flaps repeatedly: one alarm identity per peer and remote address with
  a recorded transition per change, never one alarm per flap.
- Path events arrive for an association that has already closed or for a peer
  that is not up: ignored, never raise an alarm, and logged at debug level.
- The association goes down, or the peer or alarm manager restarts, while a
  path alarm is active: the alarm clears or is rebuilt from live path state.
- One peer in a relay path uses TCP and another SCTP.
- A parameter set is shared by peers with different path counts: the
  consistency rule is evaluated per peer.
- Windows host: SCTP listener and peers are rejected as unsupported (FR-018),
  and `bind_device` and `listen_device` are rejected too.
- Two peers on different VRFs use identical addresses: both are valid, admitted
  only through the listener on their own device, and never confused in logs,
  alarms or admission.
- An inbound connection arrives through a listener on a different device than
  the peer's `bind_device`: rejected, with an admission-rejected event naming
  the device.
- A configured device does not exist or has no usable address when an assigned
  listener starts or later disappears: listener startup fails; outbound peers
  log the device and retry. An unassigned endpoint is not activated.

## Requirements *(mandatory)*

### Functional Requirements

#### Transport selection and peer configuration

- **FR-001**: Each peer MUST select TCP or SCTP independently through
  `transport`; omitting it MUST mean TCP.
- **FR-002**: Peer direction rules (exactly one direction per peer) MUST apply
  unchanged to SCTP peers.
- **FR-003**: Every peer, TCP or SCTP, inbound or outbound, MUST define both a
  remote and a local side explicitly. The remote side is `address` or
  `addresses`; the local side is `local_address` or `local_addresses`. Scalar
  fields serve TCP and single-homed SCTP; array fields (1 or 2 entries) are
  SCTP only. Supplying both forms of one side, mixing a scalar on one side with
  an array on the other, or giving array fields on a TCP peer MUST invalidate
  the entry. A missing side MUST invalidate the entry.
- **FR-004**: The local side MUST have the same number of addresses as the
  remote side: 1 for single-homed peers and exactly 2 for multihomed SCTP peers.
  There is no operating-system default for local address selection.
- **FR-005**: For an outbound peer the local addresses are the source addresses
  the node binds. For an inbound peer the remote addresses are the complete set
  the peer may use and the local addresses are the node listener addresses it is
  allowed to reach, each of which MUST equal a configured listener address
  (`listen_address` for TCP, `sctp_listen_addresses` for SCTP). Inbound admission
  MUST additionally require that the connection or association arrived at an
  address in the peer's local set; otherwise it MUST be rejected with an
  admission-rejected event naming the address.
- **FR-005b**: Every peer, TCP or SCTP, MAY define `bind_device`, the name of a
  network device (an interface or a VRF device) to which its sockets are bound.
  Absent means no device binding. An inbound peer is admitted only when the
  connection or association arrives through a listener bound to the same device
  (or, for an absent `bind_device`, through a listener without a device), in
  addition to the identity and address rules of FR-005 and FR-010. Addresses
  need to be unique only within a device, so two peers on different devices MAY
  share the same remote and local addresses; duplicate-address validation MUST
  be scoped by device. A device name MUST be a valid Linux interface name (at
  most 15 bytes, no slash or whitespace).
- **FR-005c**: The binding MUST apply to every socket of the peer, including all
  paths of an SCTP association. When a named device does not exist at runtime,
  an inbound listener MUST fail startup explicitly and an outbound peer MUST
  keep its entry, fail to connect with a structured diagnostic naming the
  device, and follow the existing connect-failed and reconnect behaviour.
  Binding is Linux only; on Windows a `bind_device` or `listen_device` MUST be
  rejected explicitly under FR-018's behaviour. The plan MUST verify what OTP's
  TCP and SCTP transports support (for example the `bind_to_device` socket
  option) and the privileges needed, and record any gap, never assume.
- **FR-005a**: This amends F1: `local_address` becomes required for outbound TCP
  peers and for inbound TCP peers (previously optional and forbidden). The F1
  configuration reference, example peer file, test fixtures, README and CHANGELOG
  (marked as a breaking change with a migration note) MUST be updated with the
  code, and F1 tests that asserted the old optional or forbidden `local_address`
  rule MUST be changed deliberately and listed in the plan. All other F1 to F6
  assertions are unchanged.
- **FR-006**: Address lists MUST contain only literal IP addresses, no
  duplicates, at most 2 entries, and all addresses of one peer MUST belong to
  the same IP family.
- **FR-007**: Invalid peer entries MUST be skipped and logged with an indexed
  field and reason under the existing peer-file rule, without affecting other
  entries.
- **FR-008**: The node MUST accept inbound SCTP associations on listeners
  configured by new bootstrap settings: `sctp_listen_addresses` (1 or 2 literal
  addresses, one IP family), `sctp_listen_port` (default 3868) and an optional
  `sctp_listen_device`. Several SCTP listeners, and likewise several TCP
  listeners, MAY be configured, each with its own addresses, port and optional
  device, so peers on different devices or VRFs can be served; the plan defines
  the setting shape. An SCTP listener MUST be off unless configured and MUST be
  independent of TCP listeners. Under F10, each assigned inbound endpoint
  serves at most one peer; an unassigned endpoint remains an inactive spare
  until a valid warm assignment. The TCP listener gains an optional
  `listen_device` with the same meaning.
- **FR-009**: Every new bootstrap and peer-file setting MUST be documented in
  the configuration reference with type, default, valid values, change class
  (all cold) and effect.

#### Association, admission and behaviour

- **FR-010**: Inbound SCTP admission MUST apply the F1 identity rule (Origin-Host,
  Origin-Realm and actual source address jointly matching one configured inbound
  peer) and, in addition, MUST reject an association if any of its remote
  addresses is outside the peer's configured `addresses` set, logging an
  admission-rejected event that names the offending address. CER
  Host-IP-Address MUST NOT authorize a connection.
- **FR-011**: Outbound SCTP peers MUST use all configured local and remote
  addresses of the peer, and the CEA identity MUST match the configuration as
  for TCP.
- **FR-012**: Capabilities exchange, watchdog, disconnect (including the DPR on
  stop), duplicate-connection rejection, reconnect and timeouts MUST behave
  over SCTP as over TCP, with no change to their requirements.
- **FR-013**: Message delivery MUST be set explicitly to unordered, as RFC 6733
  section 2.1 recommends to avoid head-of-line blocking; the value, its
  rationale and the fixed stream configuration MUST be documented.
- **FR-014**: When one path of a multihomed association fails, the node MUST
  keep exchanging Diameter messages over the remaining path without closing the
  association, changing the peer's up/down state, raising a `peer_down` or
  `realm_unreachable` alarm or logging peer-down or reconnect events caused by
  that path failure.
- **FR-015**: When the association is lost, existing peer-down, failover and
  reconnect behaviour MUST apply.
- **FR-016**: Routing, peer selection, failover and relay MUST be
  transport-independent and MUST NOT depend on which path an association uses.
  All existing F1 to F6 tests MUST pass for SCTP peers and for mixed TCP/SCTP
  peers, with the Common Test suites parameterised over both transports. Only
  fixtures (adding local addresses) and the assertions named in FR-005a change.

#### Platform and prerequisites

- **FR-017**: When SCTP cannot be used because the kernel support is missing or
  the OTP release lacks the fix for the SCTP ERROR/ABORT chunk parsing buffer
  overflow (fixed in OTP 29.0.2 and OTP 28.5.0.2; the project pins 29.1.2),
  a configuration requiring an SCTP peer MUST be rejected with a structured
  diagnostic naming the missing prerequisite. F10 complete-document rejection
  and startup recovery apply; an unassigned SCTP listener alone MUST remain
  inactive and MUST NOT require SCTP availability. TCP MUST be unaffected.
  The minimum OTP patch level MUST be documented and checked before SCTP use,
  and SCTP MUST never run on an unpatched release.
- **FR-018**: On Windows, SCTP is unsupported: SCTP listener settings and SCTP
  peer entries MUST be rejected with an explicit diagnostic, and the node MUST
  start normally for TCP. This defensive
  compatibility contract does not make Windows a supported platform or an
  acceptance target.

#### SCTP parameter sets

- **FR-019**: The peer file MAY contain a sibling `sctp_parameter_sets` object
  mapping unique names to parameter sets. A set MAY define: heartbeat interval,
  path max retransmissions, association max retransmissions, RTO initial, RTO
  min, RTO max and SACK timeout (delay). Omitted
  parameters in a set take the built-in `default` set's value; unknown
  parameters and out-of-range values MUST invalidate that set, and every peer
  referencing an invalid set MUST be skipped and logged.
- **FR-020**: An SCTP peer MAY reference a set with `sctp_parameters`; omitting
  it MUST select the built-in `default` set; an unknown name MUST invalidate
  only that peer entry. `sctp_parameters` on a TCP peer MUST invalidate the
  entry. The user-defined name `default` MUST be rejected to avoid ambiguity.
- **FR-021**: The built-in `default` set MUST use the RFC 9260 recommended values
  (heartbeat 30 s, path max retransmissions 5, RTO initial 3 s, RTO min 1 s,
  RTO max 60 s, SACK delay 200 ms) except association max
  retransmissions, which MUST be 5. The deviation MUST be documented as
  deliberate, with the reason that the consistency rule holds for single- and
  dual-homed peers. The plan MUST verify each value and the representable
  ranges against what OTP's SCTP support and the kernel accept.
- **FR-022**: The values of the applied set MUST be applied to each association
  of the peer and MUST be reported in the association-up event.
- **FR-023**: For each SCTP peer, if association max retransmissions exceeds
  path max retransmissions multiplied by the peer's number of paths (1 or 2),
  the peer MUST still start, a warning alarm `sctp_parameters_inconsistent` MUST
  be raised for the peer, and a log event MUST record the two values, the path
  count and the set name. The alarm is raised at startup and remains active
  while the node runs, because configuration is cold.

#### Log events

- **FR-024**: The node MUST log `diameter.sctp.association_up` and
  `diameter.sctp.association_down`, each carrying the standard peer context and
  all local and remote addresses and ports of the association; association-up
  MUST include the applied parameter set name and values, and association-down
  MUST include the reason where known.
- **FR-025**: The node MUST log `diameter.sctp.path_down` and
  `diameter.sctp.path_up`, each naming the affected remote address and carrying
  the standard peer context and the association's local addresses. A path that
  is unreachable when the association comes up MUST produce a path-down event
  once the association is up.
- **FR-026**: Existing peer events MUST report `sctp` as `transport` and, for
  SCTP associations, all local and remote addresses of the association in the
  established peer-context fields. Peer events and the new events MUST also
  carry the bound device when one is configured (a field for the peer context
  decided in the plan and added to the event catalogue). New events MUST appear in the event
  catalogue and its generated documentation with levels and field definitions
  (Principle XII).

#### Alarms

- **FR-027**: The node MUST raise a minor `sctp_path_down` alarm, event type
  communications, with the managed object being the configured peer id and the
  remote address of the path, while a path of a live association is
  unavailable, and clear it when the path is available again.
- **FR-028**: `sctp_path_down` MUST have no raise or clear debounce and no
  startup grace beyond the SCTP stack's own failure detection; repeated flaps
  MUST update the same alarm identity, with each raise, clear and acknowledgement
  logged and recorded in alarm history as all F5 alarms are.
- **FR-029**: `sctp_path_down` MUST NOT be raised for a path whose association
  is not up, MUST clear when its association goes down and MUST NOT leave an
  active alarm after the association is closed or the peer manager restarts;
  after a restart it MUST be rebuilt from the live path state.
- **FR-030**: Both new alarms MUST be added to the F5 alarm catalogue with
  meaning, raise and clear conditions, severity and operator action, and
  `sctp_parameters_inconsistent` MUST be warning severity, processing error,
  with the managed object being the configured peer id.

#### Path-state observation

- **FR-031**: Path state MUST be obtained by first checking whether OTP's SCTP
  transport exposes peer-address-change notifications and, when it does not or
  does not suffice, by an OpenDSC wrapper over the SCTP transport that receives
  the notifications; only if that is not feasible MAY periodic association status
  polling be used, with its detection delay documented (polling every 1 s;
  path-down/up event and alarm change within 2 s of the kernel reporting the
  corresponding inactive/active state; physical-to-kernel detection measured
  separately). OTP MUST NOT be forked
  or patched. The gap analysis and the decision MUST be recorded in the plan and
  in an architecture decision record (FR-034).

#### Security and privacy

- **FR-032**: SCTP MUST NOT add a way to bypass admission or authorization.
  The threat model MUST be updated for SCTP-specific threats: spoofed or
  injected association addresses, multihoming address-set confusion, SCTP
  ABORT/ERROR parsing, association exhaustion and unprotected transport (no
  TLS/DTLS before F9).
- **FR-033**: Peer and path addresses are network-element identifiers, not
  subscriber data; no subscriber identifiers, authentication material or
  secrets appear in the new events or alarms.

#### Interoperability, tests and documentation

- **FR-034**: F8 MUST update, with the code: module and function documentation
  with executed examples, the configuration reference, the generated log-event
  and alarm catalogues, the README (status, capabilities, requirements, the
  `sctp` kernel module and `lksctp-tools` prerequisites, configuration
  example), the CHANGELOG, the threat model and architecture decision records
  for delivery mode, path-state observation, admission strictness and the
  parameter-set defaults.
- **FR-035**: The tests MUST include: the Common Test suites parameterised over
  tcp and sctp; loopback multihoming with 127.0.0.1 and 127.0.0.2 in the
  default run; peer-file validation tests for every invalid case in the edge
  cases, with property and fuzz tests for the new peer-file fields; admission
  tests for foreign addresses; parameter-set and consistency-rule tests; and
  assertions on every new log event and alarm.
- **FR-036**: A separate, on-demand Common Test group using two Linux network
  namespaces joined by two veth pairs MUST fail and restore one link during a
  test and cover Stories 2 and 3, including a path unreachable at connect time.
  It requires root, is excluded from the default run and from the CI coverage
  gate, and its run (date and counts) MUST be recorded in the quickstart
  before F8 local acceptance. The same on-demand group MUST also cover device
  binding with at least two VRF devices (for TCP and SCTP): overlapping addresses
  on two VRFs, admission through the right listener only, and a missing device.
- **FR-037**: SCTP MUST be verified against at least one independent Diameter
  implementation in the F7 lab and the result recorded. Until then this gate
  remains open and the README and project plan MUST state "interop verification
  pending". F8's other acceptance gates are independent of it.
- **FR-038**: The `diameter_sctp` options MUST be checked against the OTP
  documentation, and every option set explicitly MUST be documented with its
  chosen value.

### Log events, alarms and configuration summary

| Kind | Name | Trigger | Clear | Severity or level |
| --- | --- | --- | --- | --- |
| Event | `diameter.sctp.association_up` | Association established | — | info |
| Event | `diameter.sctp.association_down` | Association closed or lost | — | warning |
| Event | `diameter.sctp.path_down` | A path of a live association unavailable, including at connect | — | warning |
| Event | `diameter.sctp.path_up` | A path available again | — | info |
| Event | parameter inconsistency (name in plan) | Consistency rule violated at load | — | warning |
| Alarm | `sctp_path_down` | Path of a live association unavailable | Path available again, or association down | minor, communications |
| Alarm | `sctp_parameters_inconsistent` | Association max retransmissions exceed path max retransmissions multiplied by path count | Node restart with a consistent file | warning, processing error |
| Config (peer) | `transport`, `address`/`addresses`, `local_address`/`local_addresses` (both sides mandatory), `sctp_parameters` | peer file | — | cold |
| Config (peer file) | `sctp_parameter_sets` | peer file | — | cold |
| Config (peer) | `bind_device` | peer file | — | cold |
| Config (bootstrap) | `sctp_listen_addresses`, `sctp_listen_port`, `sctp_listen_device`, `listen_device` | release config | — | cold |

### Key Entities *(include if feature involves data)*

- **Peer (extended)**: A configured peer with a transport, and for SCTP, a
  remote address set of 1 or 2 and a local address set of the same size (both always required),
  and a parameter set reference.
- **SCTP parameter set**: A named group of failure-detection and timing
  parameters, shared by any number of SCTP peers; `default` is built in.
- **Device binding**: The optional network device (interface or VRF) of a
  peer or listener; with it, addresses are unique only per device.
- **Association**: One live SCTP association of a peer, with its local and
  remote address sets and one state per path.
- **Path**: One remote address of an association, available or unavailable;
  with the peer it forms the managed object of `sctp_path_down`.
- **Alarms**: `sctp_path_down` (peer and remote address) and
  `sctp_parameters_inconsistent` (peer), following the F5 model and history.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: 100% of the existing F1 to F6 integration scenarios pass unchanged
  with SCTP peers and with a mix of TCP and SCTP peers.
- **SC-002**: With one path of a dual-homed association failed, 100% of requests
  sent during the failure are answered over the remaining path and the peer is
  never reported down because of the path failure.
- **SC-003**: Every association up/down and path down/up transition appears as
  exactly one log event naming all addresses or the affected remote address.
- **SC-004**: `sctp_path_down` is active for exactly the interval in which a path
  of a live association is reported inactive by the kernel (allowing at most
  2 s from the kernel state change for the matching event and alarm change,
  polling every 1 s), and no path alarm remains after the association closes.
  Physical-to-kernel detection delay is measured separately and depends on
  configured SCTP timers; it is not included in this two-second bound.
- **SC-005**: Every peer entry lacking an explicit local or remote side is
  skipped with a logged reason while all other peers start normally; a
  migrated F1-style peer file (local addresses added) behaves as before F8.
- **SC-006**: Every peer whose association max retransmissions exceed its
  path max retransmissions multiplied by its path count has the warning alarm,
  and no peer on a consistent set has one; the built-in `default` set never
  raises it.
- **SC-007**: SCTP is never active on a host that cannot provide it or on an
  unpatched OTP release, and in both cases the operator sees a structured
  diagnostic.
- **SC-008**: The network-namespace path-failure group has been run and its
  date and counts recorded before local acceptance.
- **SC-009**: The independent-implementation SCTP result is recorded in the
  documentation (open gate until F7 runs).
- **SC-010**: Repository quality gates (format, warnings-as-errors build, xref,
  Dialyzer, all tests, the 80% combined coverage gate, documentation and
  catalogue staleness checks) pass for F8.

## Assumptions

- Linux is the only supported deployment platform; the `sctp` kernel module
  and `lksctp-tools` are prerequisites and are documented. Existing Windows
  unsupported-SCTP diagnostics remain defensive compatibility behavior, not
  a Windows deployment acceptance requirement. See the
  [platform policy](../../docs/deployment.md#supported-platform-policy).
- TLS and DTLS are out of scope (F9 handles TLS over TCP); SCTP in F8 is
  unauthenticated and unencrypted at the transport layer, as TCP is before F9.
- OTP's diameter SCTP transport is reused (Principle II); F8 implements no SCTP
  stack. Wrapper modules around it are allowed under FR-031.
- Dual-homing is the maximum: at most 2 remote and 2 local addresses per peer,
  all of one IP family. Wider multihoming is a later feature.
- The peer file stays schema-less and read once at start-up (F1 to F9); F10
  refines it, including `sctp_parameter_sets`.
- Stream counts and delivery order are fixed by F8 and documented, not
  configurable.
- Path-state events are delivered by the SCTP transport or the wrapper; polling
  is a documented fallback only.
- Loopback multihoming in the default run cannot fail a path; real path failure
  is covered by the on-demand network-namespace group.
- No new remote management interface or REST surface is added.
- F7 is on stand-by; F8 proceeds ahead of it by owner decision with the
  interoperability gate (FR-037) open.
- Device binding needs the operating system's support (Linux) and possibly
  privileges, verified in the plan. Routing-table, VRF and interface creation
  remain operator responsibilities, not features of the node.
- Out of scope: TLS and DTLS, more than two paths, SCTP-specific management
  commands, runtime parameter changes (cold until F10), and any change to the
  F5 alarm model beyond the two new alarm types.

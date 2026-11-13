# Feature Specification: Operational Lifecycle

**Feature Branch**: Not created

**Created**: 2026-11-12

**Status**: Draft

**Input**: Define the node's operational lifecycle: readiness and liveness, graceful shutdown with bounded request draining, protected backup and restore, and tested release upgrade and rollback procedures.

## Clarifications

### Session 2026-11-12

- Q: Must an operator stop OpenDSC before creating a backup, or should backup capture a consistent snapshot while it is running? → A: Backups may be created online or offline. Online backup waits up to 30 seconds for the latest active configuration and required history to become durable, then fails without an artifact if persistence is still pending; offline backup includes durable state only.
- Q: Which configuration authority owns the drain duration? → A: It is a cold bootstrap setting supplied through release application configuration, validated at startup, and is not mutable F10 operational JSON.
- Q: Is the live-backup persistence wait configurable? → A: No. It has a fixed 30-second maximum and is not an operator setting.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Start only when ready (Priority: P1)

An operator starts OpenDSC as a managed service and can distinguish a live
process from a ready Diameter node. The service is reported ready only after
the configuration is loaded and all required Diameter services and listeners
are operational.

**Why this priority**: Sending traffic to a partially started node can cause
avoidable request failures and make service supervision misleading.

**Independent Test**: Start a disposable managed instance with delayed and
failed startup dependencies. Confirm it is not reported ready until startup
completes, and never reports ready when a required service or listener fails.

**Acceptance Scenarios**:

1. **Given** valid configuration and required services and listeners becoming
   available, **When** startup completes, **Then** the service manager reports
   the node active, the core status reports ready, and the node-starting and
   node-ready events are recorded.
2. **Given** configuration, service, or listener startup failure, **When**
   startup is attempted, **Then** the node never reports ready and startup
   failure remains visible to the operator.
3. **Given** a running node, **When** an operator checks liveness and readiness
   through the core interface, **Then** each reports its distinct current
   condition; an HTTP interface is deferred to F15.

### User Story 2 - Stop with bounded request draining (Priority: P1)

An operator stops the managed service without accepting new work, while
connected peers receive a graceful disconnect and requests already in progress
are allowed to finish within a configured bound.

**Why this priority**: Controlled shutdown protects peer state and avoids
discarding work that can still complete safely.

**Independent Test**: Use connected loopback peers and requests with both
prompt and delayed answers. Stop the node and verify peer disconnects, answer
preservation, deadline handling, and bounded process termination. The F7 lab
also verifies the shutdown exchange against an independent Diameter peer.

**Acceptance Scenarios**:

1. **Given** connected peers and active requests, **When** shutdown starts,
   **Then** readiness becomes false, new connections and new application
   requests are refused, and the shutdown-started event is recorded.
2. **Given** an in-flight request that completes before the drain deadline,
   **When** shutdown drains requests, **Then** its answer is delivered before
   peer disconnect begins and is not discarded by teardown.
3. **Given** requests still pending at the configured drain deadline,
   **When** the deadline expires, **Then** each is completed with
   DIAMETER_UNABLE_TO_DELIVER (3002), the drain outcome is recorded, and a
   cause-2 DPR is sent to every connected peer before the node stops.

### User Story 3 - Back up and restore node state (Priority: P2)

An operator can create a consistent backup from a running or stopped node and
restore a stopped node with its operational configuration, retained history,
last-known-good copy, bootstrap settings, certificates, and keys. Runtime
session and in-flight request state is not backed up.

**Why this priority**: Operators need a verifiable recovery path that preserves
configuration and identity material without implying that transient protocol
state survives restoration.

**Independent Test**: Create backups from running and stopped disposable
nodes, including a pending-persistence case. Alter or replace the configuration
and identity files, restore a backup, and verify the restored configuration,
history, and recovery copy while confirming no runtime session state was
restored.

**Acceptance Scenarios**:

1. **Given** a running or stopped node with durable configuration and history,
   **When** an operator invokes the documented backup command, **Then** a
   consistent protected backup contains the specified configuration, history,
   last-known-good copy, bootstrap, certificate, and key material and a
   backup-created event is recorded; its contents are unreadable without the
   operator-supplied protection secret, and command output and events reveal no
   key material or passphrase.
2. **Given** a running node with configuration persistence pending, **When**
   an operator requests a backup, **Then** the command waits up to the fixed
   30-second limit for the latest configuration and required history to become
   durable and creates no artifact if the wait expires.
3. **Given** a valid backup, **When** an operator restores it to a stopped
   node with the valid protection secret, **Then** the restored configuration,
   history, last-known-good copy, bootstrap, certificates, and keys match the
   backup, the node can start, and a restore-completed event is recorded.
4. **Given** a corrupt, incomplete, or incompatible backup, **When** restore is
   attempted, **Then** it fails visibly without leaving a partially restored
   node or claiming success.

### User Story 4 - Upgrade and roll back a release (Priority: P2)

An operator can install a new release, migrate the configuration, and start
the node, then use a documented rollback procedure to return to the previous
release and its matching configuration.

**Why this priority**: Release changes must be recoverable without pairing an
older binary with an incompatible or unintended configuration.

**Independent Test**: In the interoperability lab, upgrade a disposable node
with a supported schema migration, verify service readiness, then roll back
and compare the release and configuration to their pre-upgrade state.

**Acceptance Scenarios**:

1. **Given** a supported new release and valid prior configuration, **When**
   the documented upgrade is performed, **Then** configuration migration and
   startup complete before the node is reported ready, with upgrade-started
   and upgrade-completed events recorded.
2. **Given** an upgrade that fails migration or startup, **When** rollback is
   performed, **Then** the previous release and its matching configuration
   are restored and the failure remains visible.
3. **Given** a successfully upgraded node, **When** the documented rollback
   is performed, **Then** the original release and configuration are restored
   and verified in the interoperability lab, with a rollback-performed event
   recorded.

### Edge Cases

- Configuration or any required listener fails during startup; readiness must
  remain false.
- Shutdown begins while requests are active or while an F10 configuration
  change or persistence obligation is pending.
- A peer does not acknowledge DPR within the existing bounded disconnect
  interval; shutdown must not wait without bound.
- A live backup is requested while configuration persistence is pending; it
  must wait at most the fixed, non-configurable 30 seconds and fail without an
  artifact if the required state remains non-durable.
- A backup exceeds the finite archive-size or chunk-count limit; it must fail
  without publishing an artifact.
- A stopped-node backup encounters no verified durable configuration, or a
  required configuration, certificate, or key file is unreadable or changes
  identity or metadata during backup; it must fail without publishing an
  artifact.
- Restore encounters invalid archive contents, missing key material,
  incompatible schema, or insufficient destination permissions.
- Upgrade migration or post-migration startup fails; rollback must not combine
  the old release with the new release's incompatible configuration.
- The service manager's stop deadline is shorter than the configured request
  drain and peer-disconnect budgets.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The managed service MUST report ready only after operational
  configuration has loaded and all required Diameter services and listeners
  are up. Remote peer connectivity is not itself a readiness prerequisite.
- **FR-002**: The core interface MUST expose distinct liveness and readiness
  status. Readiness MUST be false during startup and after shutdown has begun.
  An HTTP status interface is outside F11 and belongs to F15.
- **FR-003**: Startup failure MUST remain visible and MUST NOT result in a
  ready indication.
- **FR-004**: On managed shutdown, the node MUST stop accepting new
  connections and new application requests, mark readiness false, and drain
  existing work before disconnecting peers.
- **FR-005**: After request draining completes or reaches its deadline, the
  node MUST send a DPR with
  Disconnect-Cause DO_NOT_WANT_TO_TALK_TO_YOU to every connected peer, using
  the existing bounded DPA handling defined by RFC 6733 sections 5.4.2-5.4.5.
- **FR-006**: The node MUST allow in-flight application requests to complete
  for a configurable, finite drain duration before peer disconnect begins.
  Requests still pending at the deadline MUST receive
  DIAMETER_UNABLE_TO_DELIVER (3002); answers already delivered MUST NOT be
  lost or replaced.
- **FR-007**: Shutdown MUST complete within the configured drain duration plus
  the existing bounded peer-disconnect and teardown budgets. The node MUST
  report whether graceful draining completed or the deadline forced pending
  requests to fail.
- **FR-008**: The documented backup command MUST create a consistent backup
  from a running or stopped node, containing one complete durable operational
  configuration, its retained version history and last-known-good copy,
  bootstrap configuration, certificates, and keys. Runtime session state and
  in-flight requests MUST NOT be included. A live backup MUST wait for a fixed,
  non-configurable maximum of 30 seconds for pending active-configuration and
  required-history writes; if they do not become durable, the command MUST
  fail without creating an artifact. The identity and metadata of each
  bootstrap, certificate, and key source MUST remain stable during capture; a
  change MUST fail the backup without publishing an artifact. An offline
  backup MUST include durable state only.
- **FR-009**: Backups containing certificates or keys MUST be encrypted and
  access-protected. Backup and restore operations MUST NOT expose key contents
  or passphrases in logs, command output, repository files, or configuration
  exports. The operator-managed key file MUST be owned by the service account
  with mode `0600` and contain exactly 32 cryptographically random bytes; the
  destination directory MUST be outside release and repository directories,
  owned by the service account with mode `0700`, and the published artifact
  MUST have mode `0600`. An incomplete backup MUST NOT be reported as
  successful.
- **FR-010**: The documented restore command MUST validate a complete backup
  before replacing node files and MUST restore the backed-up configuration,
  history, last-known-good copy, bootstrap settings, certificates, and keys as
  one recoverable set. It MUST fail visibly without reporting success if
  validation or restoration fails.
- **FR-011**: The upgrade procedure MUST install a new release, migrate the
  supported configuration schema, start the node, and verify readiness before
  reporting upgrade success.
- **FR-012**: The rollback procedure MUST restore the previous release and its
  matching configuration. Upgrade and rollback MUST be tested in the
  interoperability lab, including comparison with the pre-upgrade state.
- **FR-013**: The node MUST emit stable structured events for node starting,
  node ready, shutdown started, peer disconnect sent, drain completed, backup
  created, restore completed, upgrade started, upgrade completed, and rollback
  performed. Events MUST not contain secrets or application payloads.
- **FR-014**: F11 MUST introduce no new alarms. Existing alarm conditions and
  logging behavior MUST remain intact.
- **FR-015**: Backup creation MUST enforce a finite maximum archive size and
  chunk count derived from finite supported size bounds for every allowlisted
  source, including external certificate and key files, and the selected AEAD
  per-key usage limits. The per-file and aggregate limits MUST be established
  before implementation; larger backups MUST fail without publishing an
  artifact. These limits are fixed, not operator-configurable.

### Events, Alarms, Configuration, and Security

Required event names are `node.starting`, `node.ready`,
`node.shutdown_started`, `node.peer_disconnect_sent`, `node.drain_completed`,
`node.backup_created`, `node.restore_completed`, `node.upgrade_started`,
`node.upgrade_completed`, and `node.rollback_performed`. Their fields must
identify the lifecycle phase and outcome without exposing key material or
application payloads.

F11 adds no alarm. The configurable request drain duration is the cold
bootstrap parameter `drain_timeout_ms`, read from the release application
environment and validated by `opendsc_config_schema`; it is not part of F10's
mutable operational JSON. Its default is 30000 ms and its valid range is
1000..300000 ms. The service-manager stop timeout must exceed the drain
duration plus the existing peer-disconnect and teardown budgets.
The live-backup persistence wait is a separate fixed 30-second maximum, not a
configuration setting.

Security and privacy requirements: backup artifacts contain protected key
material and must be encrypted, stored in a service-account-owned `0700`
directory outside release and repository directories, and excluded from logs
and human-readable exports. The artifact and service-account-owned key file
must have mode `0600`. Backup must detect changes to source-file identity or
metadata during capture and abort without publishing an artifact. Restore must
not import runtime peer liveness, transaction state, or in-flight traffic.

### Key Entities

- **Readiness state**: Whether configuration and required local Diameter
  services/listeners are operational and whether the node is accepting work.
- **Drain operation**: The bounded shutdown period, its in-flight requests,
  peer disconnect progress, and terminal outcome.
- **Backup set**: A consistent, protected collection of operational
  configuration and history, bootstrap settings, certificates, and keys,
  excluding runtime session state.
- **Release state**: The installed release and the configuration schema and
  contents associated with it, including the previous state needed for rollback.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: In every startup test, the service manager reports the node
  active only after configuration, required services, and listeners are ready;
  failed startup never produces a ready indication.
- **SC-002**: In shutdown tests, every connected peer receives the required
  cause-2 disconnect, 100% of requests answered before the drain deadline
  retain their answers, and every request still pending at the deadline
  receives result code 3002. The shutdown/drain/DPR exchange is also verified
  against an independent Diameter implementation in the F7 lab.
- **SC-003**: Shutdown completes within the configured drain duration plus
  the documented peer-disconnect and teardown bounds.
- **SC-004**: A restore test recovers 100% of backed-up operational
  configuration, retained history, last-known-good copy, bootstrap settings,
  certificates, and keys, and restores zero runtime session or in-flight
  request state. A live backup with pending persistence either reaches durable
  state within the fixed 30-second limit or fails without producing an
  artifact.
- **SC-005**: Interoperability-lab upgrade and rollback tests return the node
  to the exact pre-upgrade release and configuration after rollback.
- **SC-006**: All ten required lifecycle events are emitted with bounded
  outcome fields and no secret or application-payload markers; the alarm
  definition catalogue remains exactly unchanged.
- **SC-007**: Backups at or below all established per-source and aggregate
  archive/chunk limits are handled normally; exceeding any limit fails without
  publishing an artifact.

## Assumptions

- F11 targets Linux systemd-managed releases. Windows remains a supported
  application platform but does not gain systemd integration.
- F10 supplies the validated configuration and retained history used by
  backup and restore. F10 is currently in progress and its acceptance gates
  remain open; F11 must not claim F10 acceptance.
- Liveness and readiness are exposed through a trusted local core interface;
  a remote HTTP interface is deferred to F15.
- Remote peer reachability is not required for readiness once local
  configuration, services, and listeners are operational.
- The cold bootstrap drain setting defaults to 30000 ms and ranges from
  1000..300000 ms. Operators configure the service-manager stop timeout to
  allow for draining and the existing bounded peer shutdown.
- Backup artifacts use authenticated encryption and restricted access; the
  operator supplies a 32-byte key file, which is not stored by the node.
- Backups may be created online or offline; offline backups contain durable
  state only. Restore is performed while the application is stopped and
  validates the complete set before publishing any restored files.
- A live backup waits at most the fixed, non-configurable 30 seconds for the
  latest active configuration and required history to become durable; timeout
  fails closed with no artifact.
- Release upgrade and rollback validation uses the independent
  interoperability lab; synthetic peers alone do not satisfy that gate.

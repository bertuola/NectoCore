# Feature Specification: Runtime Configuration with Rollback and Recovery

**Feature Branch**: `main` (unchanged; no branch hook installed)

**Feature Directory**: `specs/010-runtime-configuration`

**Created**: 2026-11-10

**Status**: Implementation and current Build-tier acceptance evidence for the
peer-local schema-1 revision are recorded; formal F10 acceptance remains open
pending maintainer sign-off. This status does not claim release publication or
future N/N-1 compatibility evidence. The first supported F10 release uses
explicitly versioned operational schema 1, as required by Constitution VII.
Pre-release data is not a supported migration source except for the narrow
offline Diameter-global preparation authorized by Constitution 8.0.0 VII.
Schema-1 Diameter timer
profiles, per-peer assignments and warm fan-out are implemented; synthetic
acceptance evidence for SC-019/SC-020 is recorded in the implementation tasks.

**Input**: User description: "Allow operational configuration (peers, routing
table, and later policies and backends) to be changed at run time without
restarting the node." Validate, prepare, apply and atomically persist through
one owner; compensate failed apply, distinguish applied-but-not-persisted
changes, keep version history, support rollback and recover
from last-known-good at startup. The refinement record is
[F10](../../docs/increments/F10.md).

## Clarifications

### Diameter global refinement (2026-11-25)

- The operational `config/diameter.json` document is authoritative for
  `global.origin_host`, `origin_realm`, `listen_address`, `listen_port`,
  `sctp_listeners`, `vendor_id`, `tc_ms`, `tw_ms`, `capx_timeout_ms` and
  `dpa_timeout_ms`. These ten settings are required in `global`; their former
  application-environment settings are rejected, not used as fallback.
- Startup, including last-known-good recovery, obtains identity and timers
  from the same verified document as peers and routes. Every subsequent
  export, version, backup and rollback retains these settings.
- To preserve existing operational-only clients, omitting `global` from a
  runtime replacement leaves the current JSON globals unchanged; supplying it
  validates the complete ten-setting object. Explicit null is invalid.
  Startup and rollback do not infer missing globals from another version;
  retained pre-migration versions remain readable but cannot be rolled back.
- A live global change requires every peer in both the current and resulting
  configurations to be administratively disabled. No transport, connection or
  outstanding request may remain; an unavailable or uncertain inventory denies
  the operation before service changes.
- A successful change recreates the Diameter services before publishing the
  new version. RFC 6733 section 5.3 capabilities are renegotiated when peers
  are subsequently enabled. Failure restores the previous services; uncertain
  restoration fences the node rather than claiming success.
- The user explicitly approved an offline migration command taking
  operator-supplied JSON globals. It must preserve existing verified files and
  history, create a new verified configuration version, and never silently
  import values from `sys.config`. This narrowly scoped migration supersedes
  the fresh-deployment-only policy for the addition of `global`, not for
  arbitrary older schemas. It does not provision administrator credentials.
  Stefano Bertuola approved Constitution 8.0.0 VII for this exception on
  2026-11-25. Authentication and synchronized audit admission are mandatory
  before output writes. The operator-approved execution model is an explicit
  maintenance invocation of `opendsc.service`, not a running Diameter node or
  an alternative audit identity. Existing credentials authorize the command;
  its native journal and sequence counter advance, while source configuration,
  retained versions and last-known-good bytes remain unchanged. The prepared
  tree inherits the completed transaction's audit high-water mark.
- Upgrade class: rolling restart. No installed configuration or running
  service is changed by repository development or tests.

### Session 2026-11-10

- Q: Which configuration may requests use while warm actions are running?
  A: Keep the old version visible until every warm action succeeds; a failed
  candidate must never become request-visible.
- Q: What happens if compensation itself cannot restore the previous state?
  A: Stop the node fail-closed and report failed restoration; do not continue
  serving an uncertain configuration or claim successful rollback.
- Q: May further changes be submitted while persistence retries are pending?
  A: Yes, allow serialized changes. Obsolete retries must never overwrite
  newer active or persisted versions.
- Q: When two callers submit changes based on the same configuration version,
  what should happen to the second change after the first succeeds? → A:
  Require the expected active version for every runtime update and rollback;
  reject a mismatch without side effects.
- Q: After starting from last-known-good because the primary configuration
  file is damaged, should the node automatically replace that primary file? → A:
  No. Leave it untouched and keep the recovery alarm until an explicit valid
  runtime update/rollback is applied and persisted, or a later startup uses
  a valid primary.
- Q: May inbound peers use dedicated preconfigured listener endpoints, with
  spare endpoints for warm additions and a one-time cold migration from shared
  endpoints? → A: Yes, proceed as proposed. An endpoint is a local transport,
  IP address set and port, not an accepted socket. Each endpoint serves at
  most one configured inbound peer. Existing shared-endpoint deployments
  require explicit endpoint mapping and remote-peer reconfiguration.

### Session 2026-11-22

- Q: Where are local endpoints configured? A: Each inbound and outbound peer
  carries its local address or address set and `local_port` in the operational
  document. Outbound `local_port` may be 0 to request an ephemeral source port;
  its existing `port` continues to mean the remote destination port.
- Q: May inbound peers share an endpoint? A: No. Preserve dedicated inbound
  endpoints and independent peer teardown.
- Q: What happens to existing configurations and endpoint changes? A: Support
  and migrate existing configurations, and apply per-peer endpoint changes
  warmly without a node restart. **Superseded:** the later first-deployment
  decision below removes the migration requirement.
- Q: Is an older deployment to be migrated or downgraded to? A: No. This is
  the first implementation and starts from scratch. Pre-release data and
  binaries are not supported upgrade or downgrade targets. Warm endpoint
  changes and dedicated inbound endpoints remain required.
- Q: Must the first implementation reset its operational schema to 1? A:
  Earlier clarification: no. **Superseded 2026-11-24 by Constitution VII**:
  the first supported F10 release must use explicitly versioned schema 1.
  This does not authorize migration or alteration of pre-release data.
- Q: How is the first administrator established? A: Pre-provision an enabled
  administrator and credential record in the protected initial configuration.
  An empty authority may start but remains read-only; there is no unaudited
  runtime first-administrator shortcut.

### Session 2026-11-23

- Q: How should Application-Ids be represented in configuration and management
  input? → A: Prefer stable, case-insensitive string aliases for supported
  Application-Ids, including `s6a` for `16777251` and `relay` for
  `4294967295`. Continue accepting numeric JSON values and decimal numeric
  strings for backward compatibility. Resolve all forms through the common
  F10 schema and normalize runtime identifiers to integers; human-facing
  canonical configuration and responses prefer the string aliases.
- Q: Which feature owns the aliases? → A: F1 owns peer-definition and
  capability semantics, F12 owns screening-policy identifiers and command
  names, and F10 owns the shared alias mapping, parsing, validation and
  normalization. CLI or REST inputs that expose these fields use the same
  accepted representations and errors; their broader interface behavior
  remains owned by F15.

## User Scenarios & Testing *(mandatory)*

Priorities describe validation order. A successful route-only demonstration
does not waive persistence, recovery, rollback or fault-path acceptance.

### User Story 1 - Change routes without restarting (Priority: P1)

An operator applies a routing change through the trusted core API. The node
continues running, and requests begun after the successful apply use the new
complete configuration rather than a mixture of old routes and new peers.

**Why this priority**: Live routing updates are the primary operational value.

**Independent Test**: Add a route while requests are running; confirm the next
request begun after the apply acknowledgement uses it, while concurrent
requests each use exactly one complete configuration version.

**Acceptance Scenarios**:

1. **Given** a valid running configuration, **When** a valid route is added,
   **Then** the next request begun after apply acknowledgement uses it without
   a node restart.
2. **Given** concurrent traffic, **When** an update is applied, **Then** each
   request uses one complete old or new version for its configuration decisions.
3. **Given** an invalid/unsupported candidate, a stale expected version or a
   change mixing routes and cold local settings, **When** it is submitted,
   **Then** the entire change is rejected with bounded reasons and no change
   to the running version.
4. **Given** a candidate containing supported Application-Ids as names,
   decimal strings or numeric values, **When** the same candidate is supplied
   through file and API validation, **Then** all supported forms normalize to
   the same runtime IDs, while unknown or ambiguous names reject the complete
   candidate without changing the active version.

### User Story 2 - Change peers with reversible warm actions (Priority: P1)

An operator adds, replaces or removes a peer without a node restart. Removal
is graceful. A partially failed operation restores the previous configuration
and transport intent rather than leaving half of a change installed.
Inbound additions define an unused dedicated local endpoint in the peer
document. Adding or changing that endpoint is a warm peer operation.

**Why this priority**: Peer lifecycle changes must not invalidate routing
consistency or silently damage other peer connections.

**Independent Test**: Remove a connected synthetic peer and observe graceful
disconnect; then inject a failure after another warm action has completed
and verify compensation with the old version still request-visible.

**Acceptance Scenarios**:

1. **Given** a connected peer, **When** its removal is applied, **Then** the
   node sends DPR with cause DO_NOT_WANT_TO_TALK_TO_YOU, waits within the
   existing DPA bound and removes its transport before reporting applied.
2. **Given** a candidate changing multiple peers/routes, **When** a middle
   warm action fails, **Then** added transports are removed, removed ones
   are restored with their previous parameters, the old version is retained,
   and no request has used the failed candidate.
3. **Given** new handshakes during preparation/apply, **When** a candidate is
   pending or rejected, **Then** candidate-only transports cannot carry
   application traffic; unaffected established peers remain usable.
4. **Given** compensation also fails, **When** the previous state cannot be
   restored, **Then** the node stops fail-closed, emits an explicit restoration
   failure and does not report a successful rollback.
5. **Given** a valid unused local endpoint in an inbound peer definition,
   **When** that peer is added or its endpoint is changed, **Then** its
   dedicated transport is established without restart and other peers remain
   usable. Conflicting inbound endpoints reject the candidate without effects.
6. **Given** a configured peer, **When** an administrator disables it through
   the version-checked manager operation, **Then** the peer remains in the
   committed configuration with `enabled` false, its active transport is
   retired by OTP, and no new outbound connection or peer-specific inbound
   admission is allowed; its public view reports administrative state disabled
   and live state disconnected. Re-enabling restores normal behavior.
7. **Given** an outbound peer with a fixed local port or port 0, **When**
   it connects, **Then** the observed source port is respectively the configured
   port or an OS-assigned port; its remote destination port is unchanged.
8. **Given** a warm endpoint replacement whose new local bind fails, **When**
   compensation succeeds, **Then** the prior endpoint intent and active version
   are restored and unaffected peers remain usable. Unverifiable restoration
   instead triggers the existing fail-closed outcome.
9. **Given** an existing route, peer or mandatory protocol rejection,
   **When** another peer or route is changed, **Then** the unaffected routing
   precedence, eligibility, admission and protocol behavior remain as defined
   by the existing routing and peer features.

### User Story 3 - Keep service active through persistence failure (Priority: P1)

An operator can distinguish a successfully applied configuration from one
that is also durable. A storage failure leaves the successful change active,
raises an alarm and triggers retries without blocking later valid changes.

**Why this priority**: Storage failure must neither undo working service
changes nor produce a false promise that they survive restart.

**Independent Test**: Make persistence fail after apply, observe the active
new version and major alarm, apply another change, restore storage and
confirm only current state and its required history become durable.

**Acceptance Scenarios**:

1. **Given** successful apply and failed persistence, **When** the API returns,
   **Then** it identifies the active version as applied but not persisted;
   the active change remains, the major alarm is raised, and retries occur.
2. **Given** pending persistence for version A, **When** version B is applied
   and later persisted, **Then** no retry for A overwrites B, and status/events
   never claim an obsolete version is the current durable configuration.
3. **Given** a pending persistence alarm, **When** the latest active state,
   required history and required recovery state are durably written,
   **Then** persistence is reported for that version and the alarm clears.

### User Story 4 - Start safely from valid recoverable configuration (Priority: P1)

An operator can restart a node with a damaged primary configuration and
understand which recovery copy was used. New installations start from a
valid operational document; invalid or unsupported inputs are never discarded.

**Why this priority**: A live configuration manager is incomplete without
honest startup recovery and compatibility behavior.

**Independent Test**: Corrupt the primary file and start from a valid
last-known-good copy; then invalidate both and verify refusal to start.
Reject older formats without changing them.

**Acceptance Scenarios**:

1. **Given** an unreadable, missing or invalid primary and valid last-known-good,
   **When** startup occurs, **Then** the node uses the validated recovery
   configuration, identifies its version/source, leaves the primary untouched
   and raises a major alarm without scheduling automatic primary repair.
2. **Given** neither source is valid and usable, **When** startup occurs,
   **Then** the node refuses to start rather than inventing an empty configuration.
3. **Given** an unversioned document, an unsupported schema number, or a
   document with obsolete fields or missing required endpoint fields, **When**
   it is loaded, **Then** it is rejected explicitly, never converted, partially
   accepted, overwritten or deleted.
4. **Given** an invalid entry or unsupported schema,
   **When** a source is loaded, **Then** it is rejected as a whole; fallback
   or startup refusal follows, never skip-and-log partial recovery.
5. **Given** a persisted runtime change, **When** no successful startup has
   yet used it, **Then** last-known-good remains the previously proven copy;
   after successful startup with the replacement, promotion is attempted
   atomically and any write failure raises the persistence condition.
6. **Given** a node running from last-known-good, **When** a valid primary
   starts successfully or an explicit valid runtime update/rollback is applied
   and persisted, **Then** the recovery condition clears; fallback alone,
   failed changes and unpersisted changes do not clear it.
7. **Given** the initial release, **When** it is deployed from fresh
   configuration, **Then** no pre-release binary or data is treated as a
   supported downgrade target. Future releases must test mixed N/N-1
   operation and downgrade against the preceding supported release.
8. **Given** supported partner/role, backend-binding or management-authority
   sections, **When** a valid document is stored and reloaded, **Then** those
   sections are preserved. Unsupported sections, transports and unknown
   fields reject the whole document without modifying the source.

### User Story 5 - Inspect history and explicitly roll back (Priority: P2)

An operator can identify active and retained versions and restore a retained
configuration through the same validated change pipeline.

**Why this priority**: Versioned, auditable recovery makes operator changes
reversible without bypassing current resource and safety checks.

**Independent Test**: Apply more than N versions, inspect retention and
persistence status, and reapply a retained version while preserving an
identifiable history of the rollback.

**Acceptance Scenarios**:

1. **Given** more than N applied versions, **When** history is inspected,
   **Then** the last N, including active, are retained, and last-known-good
   remains separately available even outside that window. Each applied
   version is positive and greater than all versions previously known to
   the node; rejected or compensated changes do not advance the active version.
2. **Given** a retained configuration, **When** explicit rollback succeeds,
   **Then** its contents become active under a newly assigned version,
   the source version is identified and normal persistence rules apply.
3. **Given** an unavailable version or currently unusable rollback resources,
   **When** rollback is requested, **Then** it fails explicitly without
   altering the active version or bypassing validation/compensation.
4. **Given** a configuration mutation or rollback from any interface,
   **When** audit admission fails, **Then** the action is refused before
   configuration or transport effects; a successful admission identifies
   the actor and precedes those effects.
5. **Given** a protected fresh configuration containing an enabled administrator
   and active credential, **When** that administrator authenticates, **Then**
   an authorized mutation can be submitted. With an empty authority, startup
   may succeed but all runtime mutations, including administrator provisioning,
   are refused.
6. **Given** an authenticated command, **When** its current authority is
   insufficient or its authorization is expired, reused, mismatched or
   invalidated by audit-owner loss, **Then** it is refused without configuration
   or transport effects. Denials are audited when the audit service is available.
7. **Given** a credential or role change, **When** it would leave no enabled
   administrator with an active credential, **Then** it is rejected without
   effects. Credential-changing rollback is subject to the same invariant.
8. **Given** an admitted mutation, **When** its effect has been submitted but
   its result or audit outcome cannot be confirmed, **Then** any available
   response reports an uncertain outcome rather than a definite rejection;
   a lost response is also uncertain and the effect is not replayed automatically.
9. **Given** local and REST/CLI mutations, **When** their audit records are
   inspected, **Then** the records identify the authenticated actor and role,
   action, target, trusted source, timestamp and sequence; they contain neither
   credentials nor configuration payloads. An address is not proof of identity.

### User Story 6 - Assign Diameter timers to configured peers (Priority: P2)

An operator can define reusable Diameter timer profiles in the versioned
operational configuration and assign them to configured peers. Peers without
an assignment, and omitted fields in an assigned profile, retain the current
bootstrap timer settings.

**Why this priority**: Operators need to tune OTP-owned connection lifecycle
timers by configured peer without changing application request deadlines or
transport-specific SCTP association parameters.

**Independent Test**: Assign a partial profile to multiple synthetic peers,
verify inherited values and direction-specific timer behavior, then update the
shared profile and inject a failure during its warm fan-out to verify
transactional visibility, compensation and diagnostics.

**Acceptance Scenarios**:

1. **Given** an optional root `diameter_timer_sets` object and a peer's
   `diameter_timer_set` reference, **When** a valid candidate is applied,
   **Then** supplied profile values override only their corresponding
   JSON global values; absent assignments and absent profile fields use the
   current authoritative globals, with no new defaults or ranges.
2. **Given** an unknown timer-set key or reference, an invalid supplied value,
   or removal of a referenced set, **When** a candidate is submitted,
   **Then** the complete candidate is rejected before transport or version
   effects. Each timer value uses the existing validation of its corresponding
   bootstrap setting.
3. **Given** multiple peers reference one profile, **When** that profile is
   changed, **Then** every affected peer is included in one warm configuration
   version; the old transport retires under its old timer settings and each
   replacement uses the candidate settings. An unreferenced profile change
   requires no transport replacement.
4. **Given** inbound and outbound peers use a profile, **When** OTP runs their
   connection/watchdog timers, **Then** Tc follows its direction-specific
   lifecycle (including outbound initial-connect behavior versus inbound
   accepted-connection retention), Tw retains OTP's jitter and minimum-delay
   behavior, and Capx is selected from the configured transport/endpoint
   before its deadline starts, without relying on peer identity learned only
   after CER.
5. **Given** an outgoing DPR or incoming DPR, **When** its relevant wait is
   applied, **Then** `dpa_timeout_ms` governs the outgoing DPR's DPA wait only;
   the incoming-DPR closure grace, application request/route timeout, and SCTP
   heartbeat/RTO remain outside the timer set.
6. **Given** a failure during a profile's multi-peer warm replacement,
   **When** compensation succeeds, **Then** the previous configuration
   version and transport intent are restored; if compensation fails, the
   existing fail-closed behavior applies. Diagnostics identify the affected
   peer changes and outcome without exposing timer values or candidate data.
   Inbound reconnects and in-flight requests on retired transports may be
   disrupted; rollback does not restore old sockets or requests.
7. **Given** the new optional document fields, **When** F10 is planned for a
   release, **Then** its schema-version and compatibility impact is determined
   and documented before implementation. No schema migration or compatibility
   result is assumed by this requirement.

### Edge Cases

- Concurrent mutations with stale expected versions, shutdown during a change
  and interrupted persistence.
- Mixed hot/warm/cold changes; removing a peer still referenced by a route.
- Replacing a peer under the same ID without overlapping usable connections.
- New handshakes during apply or compensation; in-flight requests whose
  previously selected peer is being removed.
- Missing DPA, transport add/remove failure and failed compensation.
- Successful persistence of an older version while a newer one is active.
- Read-only/full storage, interrupted atomic replacement and partial history.
- Unversioned or unsupported schema inputs; overlapping inbound binds,
  occupied local ports and endpoint swaps.
- Fixed outbound source-port conflicts, ephemeral port 0, and socket options
  that differ between TCP and SCTP.
- Last-known-good missing, damaged, older than retained history or unusable
  with current bootstrap resources.
- Startup fallback must not overwrite the damaged primary or silently turn
  into an automatic primary-repair retry.
- Rollback while persistence is pending; invalid history limit or retry interval.
- Missing alarm support or unsupported transport configuration.
- Missing, unsynchronized or unrecoverable audit service; revoked credentials,
  lost audit-owner authorization and uncertainty after effect submission.
- Partial timer profiles, missing peer assignments, unknown profile keys or
  references, invalid timer values, and deleting a profile still in use.
- Timer-profile fan-out to peers with inbound reconnects or in-flight requests;
  retirement under old timers, failure partway through replacement, and failed
  compensation.
- Capx selection before CER/CEA completion, direction-specific Tc behavior,
  OTP Tw jitter/minimum behavior, and keeping incoming-DPR grace,
  application-request timeouts and SCTP heartbeat/RTO separate.
- Schema compatibility for the optional timer fields across supported
  document versions and subsequent N/N-1 releases.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: One configuration authority MUST serialize all startup and
  runtime operational changes through validate, prepare, apply and persist.
  The core API MUST expose active version/content, persistence outcome,
  retained history and explicit rollback without a remote management layer.
  Every runtime update and rollback MUST supply an expected active version.
  The authority MUST check it when processing the request, before preparation
  or warm actions; a mismatch MUST return an explicit version conflict with
  the current active version and leave state unchanged. This precondition
  does not assign the candidate's new version.
- **FR-002**: F10 MUST cover existing peer definitions, realm routes and the
  default route and retain the existing, validated F12 partner/role and F13
  backend-binding sections and F15 management authority where present.
  Unsupported policy sections, unknown fields and unsupported transports,
  including currently blocked TLS, MUST NOT be accepted as opaque extensions
  or silently enabled or downgraded.
- **FR-003**: File and API inputs MUST use the same normalized schema and
  semantic constraints. Any invalid entry, duplicate, unknown field or
  unresolved reference MUST reject the complete candidate. F10 MUST NOT
  retain pre-F10 skip-and-log behavior for malformed individual entries.
- **FR-004**: Preparation MUST compile the complete candidate and check
  required supported resources before changing active state. Validation or
  preparation failure MUST leave the running version and transports unchanged.
- **FR-005**: Hot route changes MUST take effect for the first request begun
  after successful apply acknowledgement, without restarting the node.
- **FR-006**: Peer add/remove/replacement MUST be warm operations. Removal
  MUST use existing bounded cause-2 DPR/DPA handling (RFC 6733 sections
  5.4.2-5.4.5). Replacement MUST not overlap usable connections for one peer.
  Unchanged peers MUST not be unnecessarily disconnected. Installed transport
  is not synonymous with a peer having completed capabilities exchange.
  Each inbound peer MUST define its own dedicated local endpoint in the
  operational document; overlapping inbound endpoints MUST be rejected.
  Adding or changing peer-local addresses and ports MUST be warm.
  Admission MUST check identity and existing endpoint constraints, not treat
  the destination port alone as authentication.
- **FR-007**: Runtime attempts to change local identity or other remaining
  bootstrap-only settings MUST reject the whole request as requiring
  restart, including requests also containing valid hot/warm changes.
  This refers to remaining bootstrap-only settings, not peer-local endpoints.
- **FR-008**: Requests MUST retain the old complete configuration until every
  required warm action succeeds; commit MUST make the complete new version
  visible as one change. Each request MUST use a single version for its
  routing, candidate-selection and peer-generation decisions. As approved on
  2026-11-25, each attempt MUST also satisfy current fail-closed ingress/outbound
  authorization; this deny-only check MUST NOT broaden the pinned attempt set,
  substitute generations or replan routes. Candidate-only transports MUST not handle
  application traffic before commit; a failed candidate MUST never be
  request-visible.
- **FR-009**: An apply failure MUST compensate completed actions, removing
  newly added transports, restoring removed ones with prior parameters and
  retaining/restoring the exact previous configuration contents and version.
  Failed candidates MUST not enter applied history or emit applied success.
- **FR-010**: If compensation fails, the node MUST block further application
  traffic and stop fail-closed using bounded existing shutdown obligations.
  It MUST report restoration failure rather than continue in mixed state
  or claim that rollback succeeded.
- **FR-011**: After successful apply, persistence MUST publish a complete
  recoverable document atomically, never a partial file. Persistence failure
  MUST keep the applied version active, return applied-but-not-persisted with
  its version, raise the major persistence alarm and retry automatically.
  Durable success requires the active document and required retained history.
- **FR-012**: Further changes and rollback MUST remain allowed while
  persistence is pending. Changes and retry publication MUST be serialized;
  an obsolete retry MUST never replace a newer active/durable configuration.
  Successful storage of an older version MUST not clear a newer version's
  pending status or alarm.
- **FR-013**: Each successfully applied change MUST receive a positive
  version greater than all versions currently known to the node. Rejected
  and compensated failed changes MUST leave the current version unchanged.
  Schema version and applied configuration version MUST be distinct concepts.
- **FR-014**: The last N applied versions, including active, MUST be retained
  and inspectable with their persistence status. Last-known-good MUST be
  retained independently of N. Only durably stored versions/history are
  guaranteed to survive restart.
- **FR-015**: Explicit rollback MUST revalidate retained contents/resources,
  apply them through the ordinary pipeline and assign a new version with
  an identified source version. Unavailable or unusable targets MUST fail
  explicitly without changing the current version.
- **FR-016**: Operational documents MUST carry an integer `schema_version`;
  the first supported F10 release MUST use schema 1, and each later release
  MUST document which schema numbers it accepts. JSON object/number syntax
  follows RFC 8259 sections 4 and 6. Unversioned documents, unsupported schema
  numbers and documents with obsolete development-only fields MUST be rejected
  explicitly without conversion, partial acceptance or alteration of source
  artifacts. Supported partner/role,
  backend-binding and management authority data remain validated;
  unsupported policy data MUST be rejected, not silently discarded.
- **FR-017**: Startup MUST validate and prepare the primary source;
  if unusable, it MUST try last-known-good through the same checks, report
  fallback and raise its major alarm. If neither source is usable, startup
  MUST fail. Missing configuration MUST not silently mean no peers.
  Recovery startup MUST leave the primary untouched and MUST NOT itself
  schedule a primary-file rewrite or retry. Required history/recovery-copy
  writes retain their ordinary failure handling. Primary repair requires an
  explicit valid runtime update/rollback that is applied and persisted, or
  operator repair followed by successful startup with a valid primary.
- **FR-018**: Last-known-good MUST be promoted atomically only after successful
  node startup with that configuration, never merely after a runtime apply.
  Failure to store required recovery state MUST be visible as a persistence
  failure; a previously valid recovery copy MUST not be corrupted.
- **FR-019**: Configuration events and both major alarm conditions MUST
  follow the tables below. Every alarm transition MUST be logged. Missing
  platform/alarm support MUST fail explicitly, not silently omit conditions.
- **FR-020**: Changes, files, history, exports and diagnostics MUST not
  contain private keys or other secrets. Logs MUST not include raw candidate
  documents, paths, validation values, subscriber data or application payloads.
  Storage references and operational files MUST be access-protected.
- **FR-021**: Existing routing precedence, peer eligibility, admission,
  mandatory protocol errors and unaffected peer lifecycle MUST be preserved.
  Recovery restores configuration and transport intent, not historical
  connection IDs, in-flight work or network-driven state.
- **FR-022**: Runtime route activation and warm peer removal MUST be verified
  with local synthetic/loopback Diameter peers and recorded in regression
  tests. External interoperability is optional evidence and is not an
  acceptance gate.
- **FR-023**: Peers MUST specify local address(es) and `local_port`.
  Inbound `local_port` is 1-65535; outbound `local_port` is 0-65535, where
  0 requests an OS-assigned ephemeral source port. Outbound `port` remains
  the required remote port; inbound peers MUST NOT specify it. TCP and SCTP
  address-family, multihoming and device constraints remain enforced. New
  peers MUST NOT depend on defining a listener catalogue in bootstrap.
- **FR-024**: Configuration commits and rollbacks from every interface,
  including local callers, MUST use one management command path that
  authenticates and attributes the actor and durably admits the required
  audit record before effects. If audit admission fails, the action MUST be
  refused without changing configuration or transports. A trusted local API
  MUST NOT provide an unaudited alternate mutation path. An initial enabled
  administrator and credential record MUST be pre-provisioned in protected
  configuration before authenticated mutations are allowed; an empty
  authority MAY start but remains read-only. Credential and role changes
  use this same path and MUST preserve at least one enabled administrator
  with an active credential. Audit records MUST identify actor, role, action,
  target, observed source or local-origin marker, synchronized timestamp and
  a sequence that makes gaps detectable, without secrets or payloads. If a
  submitted effect or its audit outcome cannot be confirmed, any response MUST
  report uncertainty rather than a definite rejection. A lost response is also
  uncertain; the effect MUST NOT be replayed automatically.
- **FR-025**: The initial release has no
  supported N-1 release or downgrade to a pre-release binary for that initial
  deployment. Every subsequent release MUST support its N and N-1 nodes
  concurrently, version configuration and persisted formats so both
  directions work, and test upgrade and downgrade without silently losing
  endpoint intent or data. The release upgrade class is rolling restart for
  the incompatible schema/runtime change; initial installation is fresh
  provisioning, not a downgrade. No N/N-1 result is claimed for the initial
  release.
- **FR-026**: The shared configuration authority MUST accept each supported
  Application-Id as its unsigned numeric value, a decimal numeric string, or
  its documented case-insensitive string alias wherever that field permits
  the identifier. The alias set MUST cover the registered applications
  (`cx`, `sh`, `s6a`/`s6d`, `s13`) and the special Relay Application-Id
  (`relay`, `4294967295`) where Relay is valid. Unknown, unsupported or
  field-inappropriate aliases MUST reject the complete candidate; parsing
  MUST NOT guess. File, local API and management inputs MUST use the same
  mapping. Runtime configuration MUST normalize IDs to integers. Human-facing
  configuration examples and canonical configuration/API representations
  SHOULD prefer the string aliases, while existing numeric configurations
  remain valid and preserve their meaning.
- **FR-027**: The versioned operational document MAY contain a root
  `diameter_timer_sets` object mapping names to profile objects with optional
  `tc_ms`, `tw_ms`, `capx_timeout_ms` and `dpa_timeout_ms` integer fields.
  A peer MAY reference one named profile with `diameter_timer_set`. If the
  peer assignment is absent, all four values use their current JSON
  global settings; an omitted profile field inherits only its corresponding
  global value. Each supplied value MUST use the same validation as
  that global setting; F10 adds no timer defaults or bounds. The schema
  MUST reject unknown timer fields, invalid values, unresolved references and
  removal of a referenced set as a whole-candidate failure before effects.
  Profiles and assignments MUST be exposed and changed through the audited,
  versioned F10 configuration authority. Management CLI/REST updates to
  `diameter_timer_set` use F15's administrator-only `updatePeer` / `peers
  update` operation, which supports this field and delegates whole-candidate
  validation, version checks, audit-before-effect and warm compensation to
  F10 (see the [F15 peer-update requirement](../015-management-api-cli/spec.md)
  and [operation inventory](../015-management-api-cli/contracts/operations.md)).
- **FR-028**: Timer-profile changes affecting configured peers MUST fan out
  to every referencing peer as one warm change and one configuration version.
  Unreferenced profile changes require no transport replacement. A retiring
  transport MUST use its old timer settings and its replacement MUST use the
  candidate settings. OTP remains authoritative for direction-specific
  behavior (RFC 6733 sections 5.1, 5.3 and 5.4.2-5.4.5):
  Tc's outbound initial-connect behavior differs from retention of an
  accepted inbound connection; Tw retains OTP's jitter and minimum-delay
  behavior; Capx is selected from the configured transport/endpoint before
  its deadline starts and MUST NOT depend on peer identity learned only after
  CER; `dpa_timeout_ms` bounds the DPA wait for an outgoing DPR, not the
  incoming-DPR closure grace. Application request/route timeouts,
  incoming-DPR closure grace and SCTP heartbeat/RTO are excluded.
  Inbound reconnects and in-flight requests on retired transports may be
  disrupted. Successful compensation restores the old configuration and
  transport intent, not old sockets or in-flight requests; failed compensation
  uses the existing fail-closed outcome. Bounded diagnostics MUST identify the
  affected peer changes and outcome without exposing candidate data or timer
  values. Planning MUST determine and document the schema-version/compatibility
  impact before implementation; no schema change, migration, compatibility
  result or implementation is presumed.

### Configuration and change classes

| Item | Type / default / valid values | Runtime class |
| --- | --- | --- |
| `diameter_file` | Existing required filesystem reference; versioned operational JSON | Cold reference |
| `config_state_dir` | Required private absolute directory outside release artifacts; no NUL | Cold |
| `config_history_limit` | Positive integer; default 10, including active | Cold |
| `config_persist_retry_ms` | Integer milliseconds; default 5000, range 1-3600000; no overlapping retries | Cold |
| `schema_version` | Required integer identifying a supported operational format; absence and unsupported values rejected | Format metadata |
| Applied version | Positive manager-assigned number, not operator-assigned | Managed metadata |
| `peers` | Existing peer field constraints/defaults; whole-candidate validation | Warm |
| `peers[].enabled` | Optional Boolean; absent defaults to true; false retains the peer definition but disables its active transport and admission | Warm |
| `peers[].local_address` / `local_addresses` | Required for each peer; existing TCP/SCTP address forms and family checks apply | Warm |
| `peers[].local_port` | Required; inbound 1-65535, outbound 0-65535 with 0 for ephemeral | Warm |
| `peers[].port` | Required outbound remote port 1-65535; forbidden inbound | Warm |
| `diameter_timer_sets` | Optional object mapping profile names to timer fields | Optional `tc_ms`, `tw_ms`, `capx_timeout_ms`, `dpa_timeout_ms`; supplied values share authoritative JSON global validation; omitted fields inherit current global values | Warm when a referenced peer is affected; otherwise configuration-only |
| `peers[].diameter_timer_set` | Optional named-profile reference | Must resolve in `diameter_timer_sets`; absence uses current bootstrap timer values | Warm |
| `listener_id` and legacy import maps | Not peer-local fields; no legacy import required | Unsupported |
| `routes`, `default_route` | Existing routing constraints/defaults and reference integrity | Hot |
| Local identity, credential paths and remaining bootstrap settings | Existing bootstrap types/defaults | Cold; reject at runtime |
| Partner/role, backend bindings, management authority | Existing supported, validated sections; preserve when present | Owning features' existing rules |
| Unsupported policies and transports | Reject; no opaque acceptance or silent removal | Later owning feature |

Only supported operational sections are mutable. Direct file edits are not
automatically watched; all runtime changes enter through the audited command
path and the same core authority.

### Events and alarms

Each event carries the local node identity, operation phase/result and known
configuration version. Validation errors are bounded field identifiers and
reason codes, never rejected values. Change summaries contain bounded
categories/counts, not raw diffs. Peer-specific lifecycle events retain the
existing full peer context.

| Event | Trigger and required specific fields |
| --- | --- |
| `config.applied` | Successful commit; previous/new version, change counts, persistence status, optional rollback source |
| `config.rejected` | Version-conflict/validation/preparation/cold rejection; unchanged version, phase, bounded error fields/reasons |
| `config.apply_failed` | Warm failure; unchanged version, failed phase, bounded reason, restoration outcome `rolled_back` or `restoration_failed` |
| `config.persisted` | Successful durable write; exact persisted version |
| `config.persistence_failed` | Failed initial write/retry/recovery-copy write; affected version, bounded reason and pending status |
| `config.loaded_last_known_good` | Startup fallback; recovered version, bounded primary-source failure |
| `config.migrated` | Reserved for a future supported migration; no conversion occurs in the initial release |

| Alarm | Object / severity | Raise condition | Clear condition / operator action |
| --- | --- | --- | --- |
| `configuration_persistence_failed` | Node / major | Current active state or required history/recovery write is not persisted | Latest required state is persisted; repair storage access/capacity and verify retry/status |
| `configuration_last_known_good` | Node / major | Startup used recovery because primary was unusable | Valid primary startup, or explicit valid runtime update/rollback applied and persisted; repair primary and verify durable state |

### Security and privacy

The core remains usable without a remote management endpoint, but local
mutation callers must also be attributable and pass audit admission. The
audited command path must not create a core dependency on the management
application. Configuration
contains protected references, not key contents; snapshots/history exclude
peer liveness, transaction/session state and captured traffic. File and API
validation reject rather than partially sanitize invalid input. F10 does not
weaken the existing admission or routing restrictions during transitions.

### Key Entities

- **Candidate configuration**: Complete proposed operational contents and
  supported schema, not yet active.
- **Applied configuration version**: One committed, coherent configuration,
  its assigned version and persistence status.
- **Change attempt**: Serialized validation, preparation, warm actions,
  compensation if necessary, commit and persistence outcome. A runtime
  attempt also carries an expected-active-version precondition.
- **Retained version**: Immutable contents/status available within the N
  version retention window, distinct from a new rollback application.
- **Diameter timer profile**: A named set of optional OTP Diameter timer
  overrides, selectable by a configured peer, with omitted values inherited
  from the corresponding bootstrap settings.
- **Last-known-good copy**: Separately retained configuration proven by a
  successful startup, subject to validation again on recovery.
- **Persistence obligation**: Current state/history or recovery data awaiting
  durable storage, with version-safe retry and a node alarm condition.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: The first request begun after a successful route change uses
  the added route without a node restart.
- **SC-002**: Across concurrent readers and successful/failed warm changes,
  zero requests combine configuration versions or use a failed candidate.
- **SC-003**: Every tested connected-peer removal performs graceful bounded
  disconnect; unchanged peers are not disconnected by the change.
- **SC-004**: 100% of invalid, unsupported and cold-change cases leave
  active configuration/version unchanged and report bounded rejection reasons.
  Stale-version updates and rollback are rejected without warm actions,
  including when their expected version matched before an earlier queued
  change committed.
- **SC-005**: Injected failure at each warm step restores the prior
  configuration/version and transport intent; injected compensation failure
  prevents further application traffic and stops the node explicitly.
- **SC-006**: Every injected persistence failure leaves the applied version
  active with not-persisted status and a major alarm; after storage recovers,
  automatic retries persist current required state and clear that condition.
- **SC-007**: A sequence of changes while storage is unavailable never
  regresses active or durable state to an obsolete retry, including rollback.
- **SC-008**: After more than N applied changes, exactly the last N are
  retained, last-known-good remains available separately, and explicit
  rollback restores selected contents under an identifiable new version.
- **SC-009**: Corrupted/unreadable/missing primary cases start from a valid
  recovery copy with the major alarm; all neither-source-valid cases refuse
  startup without silently substituting empty configuration.
  Recovery startup performs zero automatic primary-file rewrites/retries;
  its alarm remains until an explicit valid update/rollback is applied and
  persisted or a later startup uses a valid primary.
- **SC-010**: Fresh supported documents round-trip with their complete supported
  contents, including supported partner/role, backend-binding and management
  authority sections. Unversioned, unsupported and invalid documents,
  including old-only fields or missing required endpoints, are rejected
  without partial acceptance or modification of source artifacts.
- **SC-011**: Required configuration events and alarm transitions contain
  their defined version/outcome fields and zero secret/payload/raw-value
  markers in privacy tests.
- **SC-012**: Local synthetic/loopback peer tests verify runtime route
  activation and graceful removal, with the outcome and regression evidence
  recorded before F10 acceptance. Optional external results are recorded
  separately and are not required.
- **SC-013**: TCP and supported SCTP tests observe configured inbound ports
  and outbound fixed/ephemeral source ports. Warm endpoint replacement and
  injected bind failures preserve unaffected peers and satisfy rollback rules.
- **SC-014**: For local and management apply, update and rollback, tests verify
  an attributable audit record precedes effects; failed audit admission leaves
  the active version and transport intent unchanged, with no bypass. Tests
  also exercise seeded and empty authorities, current authorization,
  credential changes and the final-administrator invariant, invalid or reused
  admission, and uncertain outcomes after submission. Audit records contain
  the FR-024 fields and exclude credentials and payloads.
- **SC-015**: Initial deployment and restart use the release baseline without
  depending on an older release. For each subsequent release, tested N/N-1
  coexistence, format exchange and upgrade/downgrade preserve supported
  endpoint intent, history and recovery data. Initial-release validation
  does not claim that a nonexistent prior release was tested.
- **SC-016**: Every supported Application-Id alias, decimal string and numeric
  form round-trips through shared file/API validation to the same integer
  runtime identifier; unknown or field-inappropriate names fail explicitly,
  and existing numeric configuration remains accepted.
- **SC-017**: Every tested omitted timer assignment/field resolves to the
  corresponding current JSON global value; every tested unknown field/reference,
  invalid timer value or referenced-profile deletion rejects the whole
  candidate without changing the active version or transports.
- **SC-018**: For each tested profile referenced by multiple peers, a valid
  edit applies all affected peers under one configuration version, retires
  transports using old timer settings and starts replacements with candidate
  settings; an unreferenced profile edit causes no transport replacement.
- **SC-019**: Synthetic inbound and outbound peer tests verify the specified
  Tc, Tw, Capx and outgoing-DPR DPA behavior, including that Capx selection
  does not depend on post-CER identity and that incoming-DPR grace,
  application request deadlines and SCTP heartbeat/RTO are unaffected.
- **SC-020**: Injected failure at each timer-profile fan-out step either
  restores the prior version and transport intent or enters the existing
  fail-closed outcome; bounded diagnostics identify affected peers and outcome
  without timer values or candidate data. The schema compatibility impact is
  documented before implementation, without presuming migration or results.

## Assumptions

- F10 is a single-node operational configuration feature. Existing F6 routing
  and peer lifecycle are prerequisites, not reimplemented protocols.
- The protected initial document, private state directory and enabled
  administrator credential are provisioned by the deployment operator before
  authenticated mutations. An empty authority is supported only read-only.
- Mutations require the native audit owner and a writable dedicated audit
  journal with a synchronized clock; failure to admit an audit record blocks
  the mutation. The core must work without the management application. REST
  and CLI adapters, when present, use the same boundary and existing REST TLS
  and authentication; their role rules are specified by
  [F15](../015-management-api-cli/contracts/operations.md).
- The supported acceptance environment has the existing alarm manager
  available (currently Linux). Porting alarm support or silently degrading
  unsupported platforms is not part of F10.
- TCP loopback is required for local interoperability tests; SCTP tests require
  an OTP build and host with SCTP support. An unavailable required test
  prerequisite is reported as a validation gap, not a pass. Independent
  external Diameter interoperability is optional, not an acceptance gate.
- The initial deployment has no supported predecessor or migration input and
  uses explicitly versioned schema 1, subject only to the Constitution VII
  offline Diameter-global exception. Each released format is documented and
  becomes the compatibility baseline for subsequent N/N-1 releases.
- The schema-version and compatibility impact of the optional Diameter timer
  profile fields is determined and documented during F10 planning; no
  migration or release compatibility result is presumed.
- Defaults chosen for unspecified operational policy are N=10, a required
  protected state-directory reference, and a 5000-ms persistence retry interval.
  They remain startup settings, not additional hot-change APIs.
- Rollback creates a new application version; compensated failure preserves
  the old one. Version assignment exceeds all currently known versions.
  Unpersisted changes are explicitly not guaranteed after restart.
- Following the existing F10 project-plan input, last-known-good is updated
  only after successful startup. Runtime persistence and recovery-copy
  promotion are distinct, observable obligations.
- Warm transitions can affect the availability of the peer being changed.
  They cannot undo already completed network exchanges or resurrect an old
  connection; unchanged peer service and version-consistent decisions remain
  required.
- Diameter TLS (F9) remains blocked; F10 neither enables it nor changes
  management REST TLS. Supported credential operations use the audited
  configuration authority; future operations must use that boundary too.
- Performance benchmarking, new remote management interfaces, automatic file
  watching, new policy/backend features and distributed configuration are out
  of scope. Existing supported sections and the audited management path remain
  in scope. The Build-phase fast tier is blocking; nightly and release checks
  follow their phase-specific status in the constitution.
- This specification is not deployment approval. Public transport lifecycle,
  committed-only visibility, durable recovery and fatal-stop feasibility must
  be proven during planning before production changes.

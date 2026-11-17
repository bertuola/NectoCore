# Feature Specification: Runtime Configuration with Rollback and Recovery

**Feature Branch**: `main` (unchanged; no branch hook installed)

**Feature Directory**: `specs/010-runtime-configuration`

**Created**: 2026-11-10

**Status**: Core implementation tasks complete; required local acceptance and ordered repository gates remain open; external interoperability is optional; F10 is not accepted or deployable

**Input**: User description: "Allow operational configuration (peers, routing
table, and later policies and backends) to be changed at run time without
restarting the node." Validate, prepare, apply and atomically persist through
one owner; compensate failed apply, distinguish applied-but-not-persisted
changes, keep version history, support rollback, migrate schemas and recover
from last-known-good at startup. The refinement record is
[F10](../../docs/increments/F10.md).

## Clarifications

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

### User Story 2 - Change peers with reversible warm actions (Priority: P1)

An operator adds, replaces or removes a peer without a node restart. Removal
is graceful. A partially failed operation restores the previous configuration
and transport intent rather than leaving half of a change installed.
Inbound additions select an unused endpoint from the cold bootstrap listener
catalogue; increasing that catalogue requires restart, not a warm peer update.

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
5. **Given** an unused preconfigured listener endpoint, **When** an inbound
   peer referring to it is added, **Then** its transport is established
   without restart and other peers remain usable. Unknown or multiply assigned
   endpoint references reject the whole candidate without side effects.
6. **Given** a configured peer, **When** an administrator disables it through
   the version-checked manager operation, **Then** the peer remains in the
   committed configuration with `enabled` false, its active transport is
   retired by OTP, and no new outbound connection or peer-specific inbound
   admission is allowed; its public view reports administrative state disabled
   and live state disconnected. Re-enabling restores normal behavior.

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
understand which recovery copy was used. Older supported documents remain
usable through migration, but no invalid entries are silently discarded.

**Why this priority**: A live configuration manager is incomplete without
honest startup recovery and compatibility behavior.

**Independent Test**: Corrupt the primary file and start from a valid
last-known-good copy; then invalidate both and verify refusal to start.
Load supported legacy documents and compare their operational meaning.

**Acceptance Scenarios**:

1. **Given** an unreadable, missing or invalid primary and valid last-known-good,
   **When** startup occurs, **Then** the node uses the validated recovery
   configuration, identifies its version/source, leaves the primary untouched
   and raises a major alarm without scheduling automatic primary repair.
2. **Given** neither source is valid and usable, **When** startup occurs,
   **Then** the node refuses to start rather than inventing an empty configuration.
3. **Given** a valid unversioned or supported older-schema document, **When**
   it is loaded with the required explicit inbound endpoint mapping, **Then**
   migration preserves identities/routes, adds dedicated endpoint references
   and records source/target schema versions before normal use. Formerly
   shared endpoints require the approved one-time cold network migration;
   ambiguous or missing assignments reject the source, never silently remap it.
4. **Given** an invalid entry, failed migration or unsupported future schema,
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
   remains separately available even outside that window.
2. **Given** a retained configuration, **When** explicit rollback succeeds,
   **Then** its contents become active under a newly assigned version,
   the source version is identified and normal persistence rules apply.
3. **Given** an unavailable version or currently unusable rollback resources,
   **When** rollback is requested, **Then** it fails explicitly without
   altering the active version or bypassing validation/compensation.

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
- Legacy invalid entries, unsupported schema versions and migration failure.
- Missing, conflicting or ambiguous legacy inbound endpoint assignments;
  no spare preconfigured endpoint for a proposed inbound peer.
- Last-known-good missing, damaged, older than retained history or unusable
  with current bootstrap resources.
- Startup fallback must not overwrite the damaged primary or silently turn
  into an automatic primary-repair retry.
- Rollback while persistence is pending; invalid history limit or retry interval.
- Missing alarm support or unsupported transport configuration.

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
  default route. Future policy/backend sections MUST remain unsupported until
  their owning features exist; unsupported transports, including currently
  blocked TLS, MUST NOT be silently enabled or downgraded.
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
  Each inbound peer MUST reference one dedicated bootstrap listener endpoint;
  an endpoint MUST NOT be assigned to multiple configured peers. Warm additions
  and reassignment MUST use existing endpoints, including configured spares.
  Admission MUST check identity and existing endpoint constraints, not treat
  the destination port alone as authentication.
- **FR-007**: Runtime attempts to change local identity, listen addresses or
  other bootstrap-only settings MUST reject the whole request as requiring
  restart, including requests also containing valid hot/warm changes.
  Listener endpoint IDs, transport/address/port/device definitions and legacy
  import mappings are cold; operational peer-to-endpoint assignments are warm.
- **FR-008**: Requests MUST retain the old complete configuration until every
  required warm action succeeds; commit MUST make the complete new version
  visible as one change. Each request MUST use a single version for its
  configuration decisions. Candidate-only transports MUST not handle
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
  JSON object/number syntax follows RFC 8259 sections 4 and 6.
  Unversioned pre-F10 files mean schema 1; the current schema is 6.
  Supported schemas 1-5 MUST migrate before current-schema validation without
  silently dropping entries or changing peer identities/routes. Schema 6 MUST
  use `diameter_host` and `diameter_realm` for peer identities; migration from
  older schemas MUST preserve those identity values exactly.
  The approved topology migration is explicit: retain peer identities/routes,
  resolve each legacy inbound peer to a unique dedicated bootstrap endpoint,
  and require remote endpoint changes where peers previously shared one.
  Never invent an ambiguous assignment or silently preserve shared-listener
  behavior. Unsupported versions and failed migration MUST be rejected explicitly.
- **FR-017**: Startup MUST validate, migrate and prepare the primary source;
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

### Configuration and change classes

| Item | Type / default / valid values | Runtime class |
| --- | --- | --- |
| `peers_file` | Existing required filesystem reference; versioned operational JSON | Cold reference |
| `config_state_dir` | Required private absolute directory outside release artifacts; no NUL | Cold |
| `config_history_limit` | Positive integer; default 10, including active | Cold |
| `config_persist_retry_ms` | Integer milliseconds; default 5000, range 1-3600000; no overlapping retries | Cold |
| `schema_version` | Current 6; absent means legacy 1; schemas 1-5 migrate; unsupported values rejected | Format metadata |
| Applied version | Positive manager-assigned number, not operator-assigned | Managed metadata |
| `peers` | Existing peer field constraints/defaults; whole-candidate validation | Warm |
| `peers[].enabled` | Optional Boolean; absent defaults to true; false retains the peer definition but disables its active transport and admission | Warm |
| `peers[].listener_id` | Required for schema-2 inbound peers; references one compatible, exclusively assigned bootstrap endpoint; forbidden for outbound | Warm |
| Listener IDs | Primary TCP: `tcp-primary`; additional listener `id`: nonempty string, unique across transports; legacy defaults `tcp-N` / `sctp-N` in list order | Cold |
| `legacy_inbound_listener_map` | Optional peer-ID to listener-ID bootstrap map, default empty; explicit legacy import assignments | Cold |
| `routes`, `default_route` | Existing routing constraints/defaults and reference integrity | Hot |
| Local identity, listeners, credential paths | Existing bootstrap types/defaults | Cold; reject at runtime |
| Policies/backends | No F10 implementation or opaque acceptance | Later owning feature |

Only supported operational sections are mutable. Direct file edits are not
automatically watched; runtime changes enter through the core Erlang API.
Future management interfaces must use this same authority.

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
| `config.migrated` | Successful format conversion, not necessarily activation; source/target schema versions and known configuration version |

| Alarm | Object / severity | Raise condition | Clear condition / operator action |
| --- | --- | --- | --- |
| `configuration_persistence_failed` | Node / major | Current active state or required history/recovery write is not persisted | Latest required state is persisted; repair storage access/capacity and verify retry/status |
| `configuration_last_known_good` | Node / major | Startup used recovery because primary was unusable | Valid primary startup, or explicit valid runtime update/rollback applied and persisted; repair primary and verify durable state |

### Security and privacy

The core API is a trusted local interface, not a new remotely exposed
management endpoint. Remote authentication/RBAC belongs to F15. Configuration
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
- **SC-010**: Every supported legacy fixture retains its valid operational
  identities/routes after migration with dedicated inbound endpoint mapping;
  ambiguous/shared assignments require explicit cold topology migration.
  All invalid-entry and unsupported-schema cases are rejected without partial
  acceptance.
- **SC-011**: Required configuration events and alarm transitions contain
  their defined version/outcome fields and zero secret/payload/raw-value
  markers in privacy tests.
- **SC-012**: Local synthetic/loopback peer tests verify runtime route
  activation and graceful removal, with the outcome and regression evidence
  recorded before F10 acceptance. Optional external results are recorded
  separately and are not required.

## Assumptions

- F10 is a single-node operational configuration feature. Existing F6 routing
  and peer lifecycle are prerequisites, not reimplemented protocols.
- The supported acceptance environment has the existing alarm manager
  available (currently Linux). Porting alarm support or silently degrading
  unsupported platforms is not part of F10.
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
- F9 TLS remains blocked; F10 neither enables it nor approves another runtime.
  Future credential operations must join the same configuration authority
  after their own integration/security gates pass.
- Performance benchmarking, remote management, automatic file watching,
  application policies/backends and distributed configuration are out of
  scope. Existing release, documentation, test-first, coverage, audit and
  interoperability gates remain mandatory.
- This specification is not deployment approval. Public transport lifecycle,
  committed-only visibility, durable recovery and fatal-stop feasibility must
  be proven during planning before production changes.

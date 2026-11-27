# Feature Specification: Operator Management API and CLI (F15)

**Feature Branch**: `015-management-api-cli`

**Created**: 2026-11-17

**Status**: Draft

**Peer-update refinement**: General peer-field update is implemented through
REST and CLI. Peer add, remove and administrative enable/disable operations
also exist; route and screening collection reads and item mutations are
implemented. Peer, route, screening-partner, screening-role and backend
operations now include individual and collection operations where supported.

**Screening resource refinement**: The aggregate `/v1/policies/screening`
endpoint is removed. Partners and roles expose GET/POST collections and
GET/PATCH/DELETE items. PATCH uses RFC 7396 (`application/merge-patch+json`):
omitted fields are preserved, objects merge, arrays replace, and null removes
members subject to whole-candidate validation. Identity fields are immutable.
Creation returns 201 with an encoded canonical Location; existing identities
return 409 and missing items return 404. Collection reads return bounded,
version-bound `version`, `items`, `next_cursor` pages without full exports.
Item reads retain the quoted global configuration-version ETag. Bulk changes
and clearing remain explicit through `PATCH /v1/configuration`, with arrays
replaced atomically, administrator authorization and synchronized auditing.

**Peer resource refinement**: `GET /v1/peers` returns a paginated configuration
collection, and `GET /v1/peers/{peer_id}` returns one configuration and its ETag.
`POST /v1/peers` creates a peer with a body ID and defaults its state to disabled;
`PATCH` and `DELETE /v1/peers/{peer_id}` require the peer to be disabled.
`GET /v1/peers/status` lists paginated combined configuration and live status.
`GET /v1/peers/{peer_id}/status` reports administrative/live state and
negotiated Application-Ids without claiming a live-state ETag.
`PATCH` on that status resource changes only `administrative_state`.
Version and stored-state checks are atomic; conflicts have no effects. An
omitted outbound local port defaults to 0; inbound local ports are required.
Global listener address and port are no longer configured. Current operational configuration
has GET/PUT/POST/PATCH at `/v1/configuration`. PUT replaces and POST applies a
complete public configuration as a new version; PATCH uses RFC 7396 merge
semantics. All writes retain `If-Match`, manager-owned whole-candidate validation,
administrator authorization and synchronized audit, preserving credential
authority and excluding bootstrap settings.

**API reference refinement**: The public read-only `/redoc` reference uses a
pinned, integrity-checked ReDoc CE renderer with responsive three-panel
navigation, synchronized menu navigation and scrolling, native light/dark
controls and CSS-variable theming. The initial color mode follows the system
preference unless the reader has selected a mode. Every OpenAPI operation
belongs to exactly one documented tag, and every tag appears exactly once in
the high-level `x-tagGroups` sidebar; no operation is hidden or duplicated.
Renderer telemetry is disabled. Authentication and API behavior are unchanged;
Swagger retains its existing renderer configuration. Upgrade class: management
restart after rebuilding the embedded documentation; no core state or
persisted-format migration.

**Input**: User description: "Add a management interface for operators: a REST API and a command-line tool covering peers (list with live status, add, remove), the routing table, screening and topology-hiding policies, backend bindings, configuration versions (list, view, roll back), alarms (list active, view history, acknowledge), backup and restore, and liveness and readiness. All changes go through the core's configuration manager, so validation, rollback, persistence and logging behave exactly as in F10. Cold changes are reported as requiring a restart. Access requires authentication with a per-user token over TLS and is authorized by role: viewer (read only), operator (acknowledge alarms, start packet captures, roll back to a previous configuration) and administrator (all changes, unmasked captures, key operations). Every change and every privileged action is written to an audit log (who, what, when, configuration version, result). The API is described by an OpenAPI document and returns errors as problem details. Log events: management request (user, role, operation, result), authorization denied. Alarm: none new. Acceptance: every operation available through the core's Erlang API is available through REST and the CLI with the same results; each role can perform exactly its permitted operations; every change appears in the audit log."

## Clarifications

### Session 2026-11-17

- Q: Should the REST API and CLI allow users to view audit history, and which roles should be able to do so? → A: Assumption (user unavailable): expose audit history to administrators only.
- Q: May issuance/rotation disclose a raw token once? → A: Approved 2026-11-17: deliver it once over TLS to an authenticated administrator; the CLI writes it only to an explicitly selected new mode-0600 file, never stdout. Subsequent responses, diagnostics, audit records, and exports contain no raw token.
- Q: May an operator roll back a version that changes management credentials or roles? → A: Approved 2026-11-17: no. Changes to users, roles, enabled states, or credential records require administrator authorization; F10 checks the effective change and applies it atomically.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Manage node configuration (Priority: P1)

As an administrator, I can inspect and change the node's peers, routes,
screening and topology-hiding policies, and backend bindings through either
the REST API or CLI, so that operational changes use the same validated
configuration authority.

**Why this priority**: Managing the live configuration is the core operator
value of F15 and the prerequisite for consistent access through both
interfaces.

**Independent Test**: Exercise every supported configuration operation through
REST and CLI against the same starting configuration and verify the resulting
active version and behavior are equivalent.

**Acceptance Scenarios**:

1. **Given** a valid administrator token, **When** the administrator lists
   peers, **Then** the response includes each peer's configured identity and
   current live status.
2. **Given** a valid administrator token and current configuration version,
   **When** the administrator adds, removes, enables, or disables a peer, or
   changes a route or policy, **Then** the core configuration manager validates
   and applies the complete change and reports its resulting version and
   outcome. Peer administrative state is distinct from observed live
   connectivity; a disabled peer remains configured but is disconnected.
3. **Given** a change that requires restart, **When** it is submitted, **Then**
   the response identifies that restart is required and does not present the
   change as active.
4. **Given** a stale expected configuration version or invalid candidate,
   **When** a configuration change is submitted, **Then** the operation is
   rejected without a partial change and the current active version remains
   authoritative.
5. **Given** an administrator and a current version, **When** supported
   fields of an existing peer are updated, **Then** only the requested fields
   change, other peer and configuration fields remain intact, and REST and
   CLI report the same version and core outcome. Explicitly clearing an
   optional timer-set assignment restores the F10 bootstrap inheritance.
6. **Given** a missing peer, unsupported or read-only field, invalid value,
   unresolved timer-set reference, stale version, denied role, or unavailable
   audit admission, **When** a peer update is requested, **Then** it fails
   explicitly without an unintended configuration or transport change.
7. **Given** an administrator and a current version, **When** routes or
   screening entries are changed or removed through item operations or a
   whole-configuration merge patch replacing their collection,
   **Then** the entire candidate is validated and published as one version;
   unrelated configuration is preserved and REST and CLI agree on the result.
8. **Given** a peer change requiring warm replacement, **When** the core
   applies it, **Then** the response reflects the actual lifecycle and
   compensation outcome, including possible connection and in-flight request
   disruption; cold changes are not reported as active.

### User Story 2 - Authenticate and act within a role (Priority: P1)

As an operator, I can use a per-user credential and receive only the
permissions assigned to my role, so that management and privileged actions
are attributable and access is limited.

**Why this priority**: The management interface exposes sensitive operational
controls; authentication, least privilege and accountability are required
before any management operation is safe.

**Independent Test**: Run the operation/role matrix for viewer, operator and
administrator over REST and CLI; verify allowed operations succeed, forbidden
operations are denied, and privileged actions are audited.

**Acceptance Scenarios**:

1. **Given** a valid user token presented over TLS, **When** the user invokes
   an operation allowed by their role, **Then** the operation is authorized
   and attributed to that user.
2. **Given** an unknown, invalid or revoked token, **When** a request is made,
   **Then** it is denied without revealing protected state or performing an
   operation.
3. **Given** a viewer, **When** they attempt a change or privileged action,
   **Then** it is denied and the denial is recorded.
4. **Given** an operator, **When** they acknowledge an alarm, start a packet
   capture, or roll back to a prior configuration, **Then** the action is
   permitted and audited when its documented core provider is available;
   otherwise the authorized capture request returns the explicit unsupported
   result and is audited. Other configuration changes remain denied.
   A rollback that would change management users, roles, enabled states, or
   credential records requires administrator authorization even when its
   other configuration changes would be permitted to an operator.
5. **Given** an administrator, **When** they perform a configuration change,
   restore, unmasked capture, or permitted key-management operation, **Then**
   the action is permitted and audited when its documented core provider is
   available; otherwise the operation returns the explicit unsupported result
   after the required authorization and audit checks.
6. **Given** an administrator, **When** they view audit history, **Then**
   they can review recorded changes and privileged actions without access to
   token secrets, key material, or application payloads.

### User Story 3 - Inspect and operate node services (Priority: P2)

As an authorized operator or administrator, I can inspect alarms,
configuration history, backup state, and node health, and perform the
operations permitted by my role, so that I can diagnose and recover the node
without bypassing its core services.

**Why this priority**: Operators need the lifecycle and health controls that
complement configuration management and support routine operations.

**Independent Test**: Query active alarms and alarm history, versions, backup
and restore operations, and liveness/readiness through both interfaces; verify
results match the documented core behavior and role permissions.

**Acceptance Scenarios**:

1. **Given** active or historical alarms, **When** an authorized user lists
   them, **Then** the response reflects the core alarm manager's current and
   historical state; an operator can acknowledge an eligible alarm.
2. **Given** retained configuration versions, **When** a user lists or views
   a version, **Then** the returned contents and metadata correspond to that
   version; when an operator rolls back, the core applies the contents as a
   new version.
3. **Given** a valid backup or restore request, **When** an administrator
   invokes it, **Then** the core lifecycle operation's success or failure is
   reported without claiming partial success.
4. **Given** the node is not ready or is not live, **When** health is queried,
   **Then** liveness and readiness are reported as distinct states matching
   the core lifecycle API.
5. **Given** an administrator requests audit history, **When** matching audit
   records exist, **Then** the records are returned; viewer and operator
   requests for audit history are denied.

### User Story 4 - Use either interface consistently (Priority: P1)

As an operator, I can perform every in-scope documented management operation
through REST or CLI and receive equivalent results, so that automation and
interactive administration use one consistent contract.

**Why this priority**: The two interfaces are intended to be interchangeable
management surfaces, not separate feature sets with different behavior.

**Independent Test**: For each operation in the public management-operation
inventory, compare REST and CLI authorization, effective result, errors,
configuration version and audit outcome.

**Acceptance Scenarios**:

1. **Given** the same user, role, input and starting state, **When** an
   operation is performed through REST and CLI, **Then** both produce the
   same effective result and state transition.
2. **Given** an API error, **When** REST returns it, **Then** it uses the
   documented problem-details representation; CLI reports the same error
   outcome and exits unsuccessfully.
3. **Given** a public management operation is available through the documented
   core API, **When** the management-operation inventory is checked, **Then**
   that operation is available through both REST and CLI with its documented
   role and result semantics.

### Edge Cases

- The configuration changes between a user's read and update; stale-version
  changes must be rejected without side effects.
- A requested operation is valid but cold; it must report restart-required
  and must not imply a runtime apply.
- A restore, rollback, backup, or alarm acknowledgement fails in the core;
  the management surfaces must return the actual failure, not a success-shaped
  fallback.
- A token is valid but its role does not permit the operation; no protected
  details or partial effects are returned.
- A configuration or audit operation cannot complete because its required
  core service is unavailable; the result must be explicit and must not claim
  success.
- A packet capture request asks for unmasked data or a key-management action;
  only an administrator may perform it, and sensitive key material must never
  be returned or logged.
- A user submits malformed, unsupported, or ambiguous input; the API returns
  a problem detail and the CLI reports a corresponding failure without a
  partial configuration change.
- A request fails authentication or authorization; it is denied, produces
  the required security event, and does not disclose whether protected
  resources exist.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The system MUST provide a REST API and a command-line interface
  for the same documented in-scope management-operation inventory.
- **FR-002**: The system MUST support per-user tokens and require authenticated
  management connections to use TLS. If plain HTTP is enabled, it MUST bind
  only to IPv4 loopback or IPv6 `::1`, reject every Authorization header, and
  expose only tokenless anonymous viewer operations.
- **FR-003**: The system MUST authorize each operation according to the user's
  assigned role and deny requests that are unauthenticated or not permitted.
- **FR-004**: A viewer MUST be limited to read-only operations, including
  viewing peers and live status, routes and policies, backend bindings,
  configuration versions and contents, alarms and alarm history, backup
  information, and liveness/readiness.
- **FR-005**: An operator MUST be permitted to perform viewer operations,
  acknowledge eligible alarms, start packet captures when a documented core
  capture provider is available, and roll back to a prior configuration
  version; if that provider is absent, capture start MUST return an explicit
  unsupported result after role checks and required audit admission. An
  operator MUST NOT perform other
  configuration changes or administrator-only actions.
  An operator rollback MUST leave management users, roles, enabled states,
  and credential records unchanged. F10 MUST atomically authorize the
  effective rollback change and apply it against the expected version;
  credential-changing rollback requires an administrator.
- **FR-006**: An administrator MUST be permitted to perform all in-scope
  configuration changes and administrator-only operations, including backup
  and restore, unmasked packet captures, and supported key-management
  operations. If a capture or key provider is absent, the request MUST return
  an explicit unsupported result after required authorization and audit checks;
  F15 MUST NOT implement those underlying provider capabilities.
- **FR-007**: The system MUST allow authorized users to list configured peers
  with live status and, when authorized, add and remove peers and change
  their administrative state. It MUST also provide general peer-field update
  through REST and CLI as specified by FR-026.
- **FR-008**: The system MUST allow authorized users to inspect and change the
  routing table, screening policies, topology-hiding policies, and backend
  bindings through the documented management operations when their public
  core configuration capabilities exist. F14 topology policy reads and
  mutations MUST use the public version-bound F10 configuration API;
  F15 MUST NOT implement topology-hiding behavior. Other absent providers
  continue to return an explicit unsupported result.
- **FR-009**: The system MUST allow users to list and view retained
  configuration versions and MUST allow authorized operators and
  administrators to roll back to a selected version through the core
  configuration manager.
- **FR-010**: Every configuration mutation MUST be submitted to the core
  configuration manager, preserving its validation, expected-version
  conflict handling, atomicity, rollback, persistence, and logging behavior.
  Management interfaces MUST NOT independently edit configuration artifacts
  or report a candidate as active before the core does.
- **FR-011**: A configuration change that requires restart MUST be reported
  as requiring restart and MUST NOT be reported as applied to the active
  configuration.
- **FR-012**: The system MUST expose active alarms, alarm history, and
  authorized alarm acknowledgement through both interfaces, using the
  existing core alarm operations and adding no alarm definition.
  Without time bounds, history MUST return the newest retained transitions
  first, with a default limit of 50 and an optional limit of 1..100. Bounds
  MUST accept RFC 3339 timestamps with an explicit timezone and up to six
  fractional digits, or nonnegative signed-64-bit Unix microseconds.
  `from` alone MUST default `until` to the server's current time, frozen in
  authenticated continuation cursors. `until` requires `from` and must be
  greater than it. Interval reads retain oldest-first, half-open semantics.
  Gap and incompleteness metadata MUST be preserved for both query modes.
- **FR-013**: The system MUST expose authorized backup and restore operations
  through both interfaces and MUST report the core operation's explicit
  success or failure without representing a partial operation as successful.
- **FR-014**: The system MUST expose distinct liveness and readiness results
  through both interfaces, consistent with the core lifecycle API.
- **FR-015**: The system MUST enforce the role restrictions for packet
  captures: operators may start captures, and only administrators may request
  unmasked captures when a documented capture provider is available. If absent,
  capture requests MUST return explicit unsupported outcomes after required
  authorization and audit checks. Capture operations MUST be audited.
  Key-management
  operations MUST be administrator-only, and key material MUST NOT be
  returned through management responses.
- **FR-016**: Every configuration change and every privileged action MUST
  produce an audit record containing the acting user, action, time,
  configuration version when applicable, and outcome. Failed and denied
  privileged actions MUST be recorded as outcomes; inability to record an
  audit entry MUST NOT be reported as a successful privileged action.
- **FR-017**: The system MUST emit a bounded management-request log event with
  user, role, operation and result, and an authorization-denied event for
  denied authorization attempts. Events MUST NOT include tokens, key
  material, subscriber data, or application payloads.
- **FR-018**: The REST API MUST have a complete OpenAPI 3.1 description for
  its supported operations, authentication requirements, role restrictions,
  request and response schemas, and errors.
- **FR-019**: REST errors MUST use problem details and distinguish at least
  authentication failure, authorization denial, invalid input, stale
  configuration version, restart-required changes, unavailable core
  operations, and operation failure.
- **FR-020**: The CLI MUST offer the same in-scope operations, authorization
  decisions and effective outcomes as REST. Its errors MUST clearly identify
  unsuccessful operations and MUST NOT present a failed operation as
  successful.
- **FR-021**: The system MUST prevent tokens and other secrets from appearing
  in logs, audit records, command output, API responses, or configuration
  exports, with one exception: a newly issued or rotated raw token may be
  delivered once over TLS to the authenticated administrator performing that
  operation. The CLI MUST write that value only to an explicitly selected,
  newly created mode-0600 file, reject existing files and symlinks, and never
  print it. Subsequent responses MUST NOT contain the raw token. Tokens MUST
  be stored in a form that does not permit recovery of
  their secret values. Token role assignment and token lifecycle operations
  MUST be attributable to an individual user.
- **FR-022**: The system MUST use only documented public core operations for
  management actions and MUST report unavailable or unsupported core
  capabilities explicitly rather than fabricating a successful result.
  Explicit unsupported outcomes for absent F14/F17 providers satisfy F15
  acceptance; implementing those providers is outside F15 scope.
- **FR-023**: The system MUST maintain an operation inventory that maps each
  in-scope documented public core management operation to its REST operation,
  CLI command, required role, result semantics, audit behavior, and error
  behavior.
- **FR-024**: The system MUST write audit records to a dedicated structured
  audit log with a defined retention policy; general management-request logs
  MUST NOT substitute for audit records.
- **FR-025**: The REST API and CLI MUST allow administrators to view audit
  history and MUST deny audit-history access to viewers and operators. Audit
  responses MUST omit tokens, key material, subscriber data, and application
  payloads. Audit-history access MUST itself be audited.
- **FR-026**: REST and CLI MUST provide an administrator-only general update
  for an existing peer, distinct from creation and removal. Administrative
  state uses the same item PATCH. The target peer ID identifies the peer and MUST NOT be changed
  by this operation; observed state and negotiated capabilities are read-only.
  The contract MUST identify the writable peer fields supported by F10
  (`diameter_host`, `diameter_realm`, `local_identity`, `direction`,
  `s6a_node_type`, `cx_transit`, `transit_agent`, `advertised_applications`,
  `validation_mode`, `transport`, `address`, `addresses`, `port`,
  `local_address`, `local_addresses`, `local_port`, `bind_device`,
  `sctp_parameters`, and `diameter_timer_set`), preserve every unspecified
  field and unrelated configuration, define `null` as removal for optional
  fields, and reject unknown, read-only,
  ambiguous or invalid fields. When F10 timer sets are available, updating or
  clearing `diameter_timer_set` MUST follow F10 validation and inheritance.
  Creation MUST explicitly set `administrative_state` to `disabled`.
  PUT/PATCH/DELETE MUST check the current administrative state atomically
  with version validation and require `disabled`; the sole exception for an
  enabled peer is a PATCH containing only `administrative_state: disabled`.
  Other enabled-peer mutations MUST return 409 without effects. A currently
  disabled peer MAY be re-enabled by its replacement or merge patch.
  The update MUST use the same strong configuration-version ETag and
  `If-Match` precondition as other REST mutations, with equivalent CLI
  behavior; F10 MUST validate and apply the whole candidate atomically.
  Durable audit intent MUST be confirmed before any effect and an outcome
  recorded before success. Warm changes follow F10 transport replacement and
  compensation; they may disrupt connections and in-flight requests, which
  compensation cannot restore. Cold changes report restart-required, not
  active. Missing peers, authorization failures, missing or stale
  preconditions, invalid candidates, unavailable audit or core services,
  failed compensation and uncertain timeouts MUST produce the corresponding
  existing problem-details or CLI failure outcome, never a fabricated
  success or an assertion that an uncertain operation had no effect.
- **FR-027**: REST and CLI MUST allow administrators to change or remove
  Diameter routes, including the default route, and screening configuration.
  Configuration patches and resource-level replacements preserve omitted root
  fields. A supplied routes or screening collection
  replaces that collection; an entry is removed by omitting it from the
  supplied collection. Omission of `default_route` preserves it, so F15 MUST
  provide an explicit, validated way to remove it: `default_route: null`
  removes it, while omission preserves it. Unrelated configuration MUST be
  preserved.
  The same strong version precondition, audit-before-effect, whole-candidate
  validation, atomicity and explicit error and uncertain-outcome rules apply.
  Committed changes take effect according to F10 and the owning routing or
  screening provider; they MUST NOT be represented as active before the core
  commits them. Screening items provide merge-patch and delete operations;
  their identity fields are immutable. Clearing partners may activate
  topology-derived inference, otherwise missing policies deny; clearing
  roles restores relay defaults. Native policy semantics remain unchanged.

- **FR-028**: Backend-binding collection and item reads MUST use narrow,
  version-bound native queries, independent of complete configuration exports.
  Collection GET returns `version`, `items` and `next_cursor`, defaults to 50
  items and accepts `limit` (1..100) and `cursor`; stale continuations return 412.
  Backend IDs MUST be valid UTF-8, 1..128 bytes, without ASCII controls.
  Item PUT remains complete replacement with an immutable ID matching the path;
  omitted optional settings reset to native defaults. Item PATCH and
  `backends patch` MUST use RFC 7396 for runtime settings only, preserve omitted
  settings and reset null settings to native defaults. Structural binding
  changes remain rejected with 409 `restart_required`, without persistence
  or a pending change; restarting alone does not apply a rejected request.
  A definite creation success returns 201 and a canonical encoded Location;
  this framing does not enable currently rejected structural creation.
  All mutations retain administrator authorization, strong If-Match, native
  atomic validation and audit-before-effect. OpenAPI documents defaults,
  ownership uniqueness and alarm clear-count/raise-count constraints.

### Key Entities

- **Management user**: An operator identity associated with one role and one
  or more individually attributable access tokens.
- **Access token**: A per-user credential presented over TLS and associated
  with an assigned role; secret token material is never exposed in logs or
  audit records.
- **Role**: The permission set for viewer, operator, or administrator.
- **Management operation**: A documented action available through REST and
  CLI, with a required role and a defined result.
- **Configuration version**: A versioned operational configuration managed
  by the core, including its active, retained, rollback, and persistence
  outcomes.
- **Audit record**: A record of a configuration change or privileged action,
  including actor, action, time, applicable configuration version, and
  outcome.
- **Alarm record**: An active alarm or historical transition exposed by the
  existing alarm manager, with acknowledgement state where supported.
- **Health state**: The core-reported liveness or readiness result, maintained
  as distinct states.
- **Capture operation**: A privileged request to start a packet capture,
  with masking behavior and actor recorded.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Every in-scope public core management operation in the reviewed
  operation inventory is available through both REST and CLI, with matching
  authorization and effective outcomes.
- **SC-002**: In the role-permission test matrix, 100% of permitted operations
  succeed when their prerequisites are met, and 100% of forbidden operations
  are denied without performing the requested action.
- **SC-003**: 100% of successful and failed configuration changes and
  privileged actions have an audit record containing the required actor,
  action, time, applicable configuration version, and outcome.
- **SC-004**: 100% of configuration mutations use the core configuration
  manager; invalid or stale changes leave the active configuration unchanged.
- **SC-005**: Every cold change tested is reported as restart-required and
  none is represented as active before a restart.
- **SC-006**: Every REST operation and documented error response is described
  in the OpenAPI document, and every REST error tested conforms to the
  documented problem-details contract.
- **SC-007**: Tests confirm that no access token, key material, subscriber
  data, or application payload appears in management logs, audit records,
  command output, or API responses except the single administrator-only TLS
  issuance/rotation delivery expressly allowed by FR-021. CLI tests verify
  exclusive mode-0600 file creation and absence from stdout/stderr.
- **SC-008**: Every configuration change and privileged action is written to
  the dedicated audit log, and its retention behavior follows the documented
  audit-retention policy.
- **SC-009**: Audit-history access tests confirm that administrators can view
  permitted records and viewers and operators are denied without receiving
  audit contents.

## Assumptions

### Topology policy resource refinement

Topology hiding exposes GET/PATCH `/v1/policies/topology-hiding` for global
retention/alarm settings, GET/POST `/v1/policies/topology-hiding/peers` for a
bounded peer-policy collection, and GET/PATCH/DELETE item resources under
`/{peer_id}`. Aggregate PUT is removed; atomic bulk updates use the existing
configuration API. Peer policy identities reference configured peers, not
screening partner IDs. Writes use administrator authorization, the strong
global version and synchronized audit-before-effect. Deletion removes only
policy configuration, never retained mappings, keys or audit history.

Application keys accept registered names and numeric IDs; aliases normalize
to one identity. Command selectors accept registered request/answer names and numeric
codes scoped by the application. Omission selects all supported commands, an
empty list selects none, and a nonempty list selects those commands. Normalized
duplicates and unknown fields are rejected. Numeric durable values round-trip
through canonical named management presentation. Only the existing S6a/S6d
application is supported. Provider absence prevents activation explicitly;
command-scoped activation requires an explicit provider capability and cannot
silently run as application-wide processing. PATCH follows RFC 7396 and final
native validation. Upgrade class: rolling restart; command selectors extend
persisted configuration but no process-state shape changes.

- F10 remains the single authority for operational configuration and
  configuration history; F15 adds interfaces over its documented public
  operations and does not create an alternate configuration path.
- Alarm acknowledgement and history, backup and restore, liveness and
  readiness, packet capture, and key-management operations are delegated to
  their respective documented core capabilities. F15 does not implement
  those underlying capabilities or add alarms.
- Screening, topology-hiding, and backend-binding management is available
  only for capabilities supported by the corresponding core configuration
  schema and public operations; unsupported capabilities are reported
  explicitly.
- Token creation, role assignment, revocation, and rotation are
  administrator-controlled operations. Tokens are stored in a form that
  does not permit recovery of their secret values and are never included in
  configuration exports. One-time delivery follows FR-021; plaintext values
  are not retained for later retrieval.
- The CLI authenticates with the same per-user tokens and role assignments
  as REST and does not require credentials to be placed in command arguments
  or printed in command output.
- An operator may stop a capture that the operator started; capture remains
  masked unless an administrator explicitly enables unmasked capture.
- Audit retention follows the project's operational retention policy; F15
  does not silently discard audit records before that policy permits.
- Audit-history viewing is administrator-only; this is a conservative default
  selected because no audit-read role was specified.
- F15 relies on the documented core behavior for change classes, rollback,
  persistence, alarms, backup, restore, and readiness; its interfaces expose
  those outcomes without changing their semantics.
- F15 acceptance is based on the public core capabilities available in this
  increment. When an F14/F17 provider is absent, its documented REST and CLI
  operation returns the explicit unsupported outcome with the correct role,
  precondition, audit, and privacy behavior. Implementing the provider in its
  owning increment is not a prerequisite for completing F15.

## Introduced Configuration

The names and limits below are the F15 adapter contract. They do not narrow
F10's existing Erlang API or change the core's Diameter readiness. F10 owns
operational changes; Elixir owns only management listener bootstrap settings.
Authenticated requests require HTTPS. Plain HTTP is permitted only on
loopback, rejects Authorization headers, and permits only tokenless anonymous
viewer access. Non-loopback binds require HTTPS. Token-required mode requires
HTTPS, provisioned credentials, and durable audit readiness before binding.
Public exports omit all credential digests and raw token values.

| Item | Owner/source | Type and default | Validation and failure | Change class |
|---|---|---|---|---|
| `enabled` | Management bootstrap | Boolean; `false` | No management listener or REST credential issuance when disabled; trusted local first provisioning remains possible; enabled startup enforces the prerequisites for its selected scheme and auth mode | cold |
| `scheme` | Management bootstrap | `"http"` | `"http"` or `"https"`; TLS 1.3 when HTTPS; HTTP is loopback-only and rejects every Authorization header | cold |
| `auth` | Management bootstrap | `"none"` | `"none"` permits tokenless anonymous viewer access; `"token"` requires HTTPS and a bearer token on every request | cold |
| `bind_address` | Management bootstrap | Literal IP; `127.0.0.1` | Valid IPv4/IPv6; HTTP permits only IPv4 loopback (127/8) or IPv6 `::1`; HTTPS may bind any valid literal; invalid value prevents listener startup | cold |
| `port` | Management bootstrap | Integer; `8443` | 1-65535; bind failure prevents listener startup | cold |
| `certfile`, `keyfile` | Management bootstrap | File references; required when enabled with HTTPS | Readable certificate and protected matching private key; invalid material prevents listener startup; forbidden with HTTP; contents never logged | cold |
| `request_max_bytes` | Management bootstrap | Integer; 1048576 | 1-1048576; excess request rejected before dispatch | cold |
| `response_max_bytes` | Management bootstrap | Integer; 1048576 | 1-1048576; oversized result returns an explicit failure, never a partial success | cold |
| `json_max_depth` | Management bootstrap | Integer; 32 | 1-32; deeper or malformed JSON rejected without a core call | cold |
| `identifier_max_bytes` | Management bootstrap | Integer; 128 | 1-128 for management-created user/token/operation IDs; peer identities retain F10 validation | cold |
| `page_size`, `page_max_size` | Management bootstrap | Integers; 50 and 100 | 1 <= page_size <= page_max_size <= 100; invalid queries rejected, never silently truncated | cold |
| `core_timeout_ms` | Management bootstrap | Integer; 5000 | 100-300000; timeout reports uncertain completion and never implies cancellation | cold |
| `audit_timeout_ms` | Core audit bootstrap | Integer; 5000 | 100-300000; failure to confirm durable intent prevents the effect; unconfirmed outcome prevents success | cold |
| `management_users` | F10 operational configuration | User/token records; empty on migration | Unique user/token IDs, one user per token, enabled boolean, role enum viewer/operator/administrator, one-way SHA-256 digests of 256-bit random tokens; listener remains disabled until securely provisioned | hot |
| Enabled-administrator invariant | F10 operational configuration | Required once provisioned | At least one enabled administrator with an active credential; destructive changes rejected atomically, including rollback/restore | hot |
| Credential-changing rollback | F10 manager operation | Administrator authorization required | Compare effective users/roles/enabled/credential state inside the same serialized expected-version operation; deny operator changes without effects | operation |
| Audit namespace | Core audit/host | `opendsc-audit`; required | Independently retained persistent journal; absent/inaccessible transport prevents privileged management dispatch; no file fallback | cold |
| Audit host retention | Host journald namespace | Required explicit `MaxRetentionSec`, `SystemMaxUse`, `SystemKeepFree` | Document all three on the deployment; acceptance verifies isolation, configured age/space policy, and visibility of journal failures; no unbounded retention assumption | host-managed |
| `capture_duration_ms` | Per-request F17 operation | Integer; 60000 | 1000-300000 and within provider limits; unmasked capture requires an explicit value and administrator authorization; unavailable F17 is unsupported | operation |
| `token_output` | CLI only | New file path; required for issuance/rotation | Exclusive creation, no symlink following, mode 0600; failure prevents the CLI from requesting issuance; never stdout | invocation |

Audit-history cursors are opaque strings of at most 4096 bytes; user-supplied
query filters must be allowlisted. Capture retention remains F17-owned. Audit
retention follows both configured age and space limits; the API does not
promise retention past host-enforced capacity limits or silently hide vacuumed
records as a complete history.

## Verification, Events, and Privacy

- Events: `management.request` (bounded actor, role, operation, result) and
  `authorization.denied`; dedicated audit intent/outcome records also carry
  time, operation ID, and applicable configuration version. Definitions and
  field allowlists are maintained in the core event catalogue.
- Alarms: none new; existing alarm history and acknowledgement remain
  core-owned.
- Run generated malformed-input tests for every new decoding/validation
  boundary: JSON bodies/depth, bearer headers, version preconditions,
  identifiers/cursors, operational credential records, and CLI arguments.
  Use reproducible seeds and bounded trial counts, assert no unauthorized
  effects or secret-bearing diagnostics, and run these tests in CI.
- Require the complete role matrix, atomic credential-changing rollback
  tests, one-time token-delivery tests, TLS rejection cases, and real audit
  synchronization/failure/retention evidence. Substituted audit providers do
  not prove host durability; F17-substituted captures do not prove capture
  acceptance.

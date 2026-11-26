# Management Operation Inventory

The REST and CLI entries below share one server-side operation mapping. Every
mutation is audited and configuration mutations use an expected F10 version.
The inventory is intentionally explicit about public APIs that must be added;
the Elixir layer must not substitute internal registry or store calls.

## Route-level Inventory

The API base path is `/v1`. Public informational Swagger UI and its source
document are served at `/docs` and `/openapi.json`; those routes do not grant
access to API operations. Role names denote minimum roles except the explicit
conditional rules. `V` means a required current `If-Match` configuration
version. All writes and all administrator-only reads require synchronized
audit intent/outcome; ordinary reads emit `management.request` without being
substituted for the audit stream. Denied privileged actions are also audited.

The [F10 audited command boundary](../../010-runtime-configuration/contracts/configuration-api.md#audited-mutation-boundary)
supersedes the earlier actor-bearing and actorless mutation contracts. All
local and management configuration mutations must authenticate and obtain
core-owned audit admission; an adapter-supplied actor or receipt alone is not
proof. The existing `update/3`, `rollback/3`, `apply/2` and `rollback/2`
must be adapted or disabled as needed, and the final administrator invariant
is checked atomically. The current interim mutation gate is not the completed
audited boundary.

Credential, configuration, health and audit-history adapters, alarm operations
and scoped backup operations have existing implementations; their presence
does not establish acceptance of the revised F10 boundary. The HTTPS CLI
dispatches inventoried commands; real-provider integration, release staging,
and full REST/CLI parity remain pending.
`authenticate/1` resolves
current authority and `management_users/0` returns credential-free user views.
The existing runtime `provision_administrator/2` must be removed or made
incapable of mutation. The initial administrator is instead provisioned in the
protected fresh seed, outside the running node. No route can be enabled before
the complete TLS/RBAC/durable-audit foundation is validated.

| Operation ID | Method/path | CLI | Role | Provider | V | Audit |
|---|---|---|---|---|---|---|
| getLiveness | GET `/health/live` | `health live` | viewer | `opendsc:status/0` | no | no |
| getReadiness | GET `/health/ready` | `health ready` | viewer | `opendsc:status/0` | no | no |
| listPeerStatuses | GET `/peers/status` | `peers status`, `peers list` | viewer | Allowlisted configuration plus live/admin state from `opendsc:peers/0` and exact-version F10 JSON export | no | no |
| getPeerStatus | GET `/peers/status/{peer_id}` | `peers status-one`, `peers show` | viewer | Combined single-peer view and configuration-version ETag | no | no |
| getPeerConfigurations | GET `/peers/configuration` | `peers configuration` | viewer | Complete peer collection and source-version ETag | no | no |
| getPeerConfiguration | GET `/peers/configuration/{peer_id}` | `peers configuration-one` | viewer | Complete single-peer replacement body and ETag | no | no |
| replacePeerConfiguration | PUT `/peers/configuration/{peer_id}` | `peers replace-one` | administrator | Complete replacement with immutable ID; current peer must be disabled | yes | yes |
| getConfiguration | GET `/configuration` | `config show` | viewer | Current public operational configuration and ETag | no | no |
| replaceConfiguration | PUT `/configuration` | `config replace` | administrator | Complete operational replacement preserving credential authority | yes | yes |
| applyConfiguration | POST `/configuration` | `config apply` | administrator | Apply complete operational configuration as a new version | yes | yes |
| patchConfiguration | PATCH `/configuration` | `config patch` | administrator | RFC 7396 merge patch inside the native manager | yes | yes |
| getGlobalConfiguration | GET `/configuration/global` | unavailable | viewer | Diameter global settings and source-version ETag | no | no |
| replaceGlobalConfiguration | PUT `/configuration/global` | unavailable | administrator | Complete Diameter global replacement | yes | yes |
| patchGlobalConfiguration | PATCH `/configuration/global` | unavailable | administrator | RFC 7396 merge patch of Diameter global settings | yes | yes |
| createPeerConfiguration | POST `/peers/configuration/{peer_id}` | `peers create PEER_ID` | administrator | Create only; matching body ID, absent peer and explicit disabled state required | yes | yes |
| patchPeerConfiguration | PATCH `/peers/configuration/{peer_id}` | `peers patch-one PEER_ID`, `peers update PEER_ID`, `peers enable`, `peers disable` | administrator | Native RFC 7396 patch; current peer disabled, except a state-only disabling patch of an enabled peer | yes | yes |
| removePeer | DELETE `/peers/configuration/{peer_id}` | `peers remove` | administrator | Manager-atomic version and disabled-state checks before removal | yes | yes |
| getRoutes | GET `/routes` | `routes show` | viewer | `opendsc_config:history/0`, `export/1` | no | no |
| replaceRoutes | PUT `/routes` | `routes replace` | administrator | `opendsc_config:update/3`; `default_route: null` uses the manager-owned removal operation | yes | yes |
| clearRoutes | DELETE `/routes` | `routes clear` | administrator | Clear routes and remove the default route | yes | yes |
| addRoute | POST `/routes` | `routes add` | administrator | Manager-owned identified route append | yes | yes |
| getRoute | GET `/routes/{route_id}` | `routes get` | viewer | Exact-version route view | no | no |
| updateRoute | PUT `/routes/{route_id}` | `routes update` | administrator | Manager-owned in-place route replacement | yes | yes |
| removeRoute | DELETE `/routes/{route_id}` | `routes remove` | administrator | Manager-owned route removal | yes | yes |
| migrateRouteIds | POST `/routes/migrate-ids` | `routes migrate-ids` | administrator | Assign IDs in an audited configuration version | yes | yes |
| getScreeningPolicies | GET `/policies/screening` | `screening show` | viewer | `opendsc_config:history/0`, `export/1`, F12 fields | no | no |
| replaceScreeningPolicies | PUT `/policies/screening` | `screening replace` | administrator | `opendsc_config:update/3`, replace F12 partners/roles | yes | yes |
| clearScreeningPolicies | DELETE `/policies/screening` | `screening clear` | administrator | Clear partner/role policies; native defaults apply | yes | yes |
| listScreeningPartners | GET `/policies/screening/partners` | `partners list` | viewer | Version-bound partner collection | no | no |
| addScreeningPartner | POST `/policies/screening/partners` | `partners add` | administrator | Append a partner through the native command | yes | yes |
| replaceScreeningPartners | PUT `/policies/screening/partners` | `partners replace` | administrator | Replace partners without changing roles | yes | yes |
| clearScreeningPartners | DELETE `/policies/screening/partners` | `partners clear` | administrator | Clear partners; native defaults apply | yes | yes |
| getScreeningPartner | GET `/policies/screening/partners/{partner_id}` | `partners get` | viewer | Version-bound partner view | no | no |
| updateScreeningPartner | PUT `/policies/screening/partners/{partner_id}` | `partners update` | administrator | Replace one partner by ID | yes | yes |
| removeScreeningPartner | DELETE `/policies/screening/partners/{partner_id}` | `partners remove` | administrator | Remove one partner by ID | yes | yes |
| listScreeningRoles | GET `/policies/screening/roles` | `roles list` | viewer | Version-bound role collection | no | no |
| addScreeningRole | POST `/policies/screening/roles` | `roles add` | administrator | Append a role through native validation | yes | yes |
| replaceScreeningRoles | PUT `/policies/screening/roles` | `roles replace` | administrator | Replace roles without changing partners | yes | yes |
| clearScreeningRoles | DELETE `/policies/screening/roles` | `roles clear` | administrator | Clear roles; native defaults apply | yes | yes |
| getScreeningRole | GET `/policies/screening/roles/{realm}/{application_id}` | `roles get` | viewer | Read by realm and numeric or named Application-Id | no | no |
| updateScreeningRole | PUT `/policies/screening/roles/{realm}/{application_id}` | `roles update` | administrator | Update the role for a composite identity | yes | yes |
| removeScreeningRole | DELETE `/policies/screening/roles/{realm}/{application_id}` | `roles remove` | administrator | Remove by composite identity | yes | yes |
| getTopologyHidingPolicies | GET `/policies/topology-hiding` | `topology show` | viewer | Version-bound `topology_hiding` view from F10 history/export | no | no |
| replaceTopologyHidingPolicies | PUT `/policies/topology-hiding` | `topology replace` | administrator | Replace the F14 schema-5 policy through F10 validation and atomic publication | yes | yes |
| getBackendBindings | GET `/backend-bindings` | `backends show` | viewer | `opendsc_config:history/0`, `export/1`, F13 fields | no | no |
| replaceBackendBindings | PUT `/backend-bindings` | `backends replace` | administrator | `opendsc_config:update/3`, replace bindings; cold rejection retained | yes | yes |
| clearBackendBindings | DELETE `/backend-bindings` | `backends clear` | administrator | Clear bindings subject to validation and cold rejection | yes | yes |
| addBackendBinding | POST `/backend-bindings` | `backends add` | administrator | Append a backend; cold rejection retained | yes | yes |
| getBackendBinding | GET `/backend-bindings/{backend_id}` | `backends get` | viewer | Version-bound backend view | no | no |
| updateBackendBinding | PUT `/backend-bindings/{backend_id}` | `backends update` | administrator | Replace a backend; cold rejection retained | yes | yes |
| removeBackendBinding | DELETE `/backend-bindings/{backend_id}` | `backends remove` | administrator | Remove a backend; cold rejection retained | yes | yes |
| listConfigurationVersions | GET `/configuration/versions` | `config versions` | viewer | `opendsc_config:history/0` | no | no |
| getConfigurationVersion | GET `/configuration/versions/{version}` | `config view` | viewer | `opendsc_config:export/1`, credential-free projection | no | no |
| rollbackConfiguration | POST `/configuration/rollback` | `config rollback` | operator, administrator for credential changes | `opendsc_config:rollback/3` | yes | yes |
| listActiveAlarms | GET `/alarms/active` | `alarms active` | viewer | `opendsc_alarm:active/0` | no | no |
| listAlarmHistory | GET `/alarms/history` | `alarms history` | viewer | `opendsc_alarm:history_query/1` | no | no |
| acknowledgeAlarm | POST `/alarms/{alarm_id}/acknowledge` | `alarms acknowledge` | operator | `opendsc_alarm:ack/2`, authenticated actor | no | yes |
| listBackups | GET `/backups` | `backup list` | viewer | bounded `opendsc_backup:list/1`, configured protected directory | no | no |
| createBackup | POST `/backups` | `backup create` | administrator | `opendsc_backup:create_managed/0`, server-owned paths/key settings | no | yes |
| getBackup | GET `/backups/{backup_id}` | `backup view` | viewer | authenticated `opendsc_backup:metadata/1` | no | no |
| restoreBackup | POST `/backups/{backup_id}/restore` | `backup restore` | administrator | version-checked `opendsc_backup:restore_managed/2`; offline-only restore returns incompatible-state while running | yes | yes |
| startCapture | POST `/captures` | `capture start` | operator masked; administrator unmasked | `opendsc_capture:start_capture/4`; actor-derived owner, finite duration, audited before start | no | yes |
| stopCapture | DELETE `/captures/{capture_id}` | `capture stop` | operator owner; administrator any | `opendsc_capture:stop_capture/3`; authoritative owner/masking context | no | yes |
| createToken | POST `/tokens` | `tokens create` | administrator | `opendsc_config:update/3`, digest-only issuance | yes | yes |
| revokeToken | DELETE `/tokens/{token_id}` | `tokens revoke` | administrator | `opendsc_config:update/3`, revoke credential | yes | yes |
| rotateToken | POST `/tokens/{token_id}/rotate` | `tokens rotate` | administrator | `opendsc_config:update/3`, atomic credential replacement | yes | yes |
| listManagementUsers | GET `/users` | `users list` | administrator | `opendsc_config:management_users/0`, credential-free version-bound pages | no | yes |
| changeUserRole | PUT `/users/{user_id}` | `users set-role` | administrator | `opendsc_config:update/3`, role assignment | yes | yes |
| listKeyMetadata | GET `/keys` | `keys list` | administrator | F14 public provider absent: unsupported, no guessed API | no | yes |
| rotateKey | POST `/keys/rotate` | `keys rotate` | administrator | F14 public provider absent: unsupported, no guessed API | yes | yes |
| listAuditHistory | GET `/audit` | `audit history` | administrator | bounded `opendsc:audit_history/1` | no | yes |

`version` values are the positive integer F10 versions, represented as quoted
decimal entity tags in `If-Match`. Missing preconditions produce 428; malformed
preconditions produce 400; stale versions produce 412. A validated cold
candidate returns a 409 `restart_required` problem without claiming an active
new version. Existing core applied results preserve their `persisted` flag:
`false` is not rewritten as durable success.

The inventory covers management-plane operations, not `opendsc:request/5`,
internal lifecycle start/stop, raw validator/store functions, Diameter
callbacks, or backend message delivery (F16). Such APIs are not implicitly
published over HTTP.

User/token REST writes preserve strong version preconditions, native final
administrator/ownership invariants and synchronized auditing. Issuance/rotation
alone return one raw token over administrator TLS with no-store caching.
Failed outcome synchronization suppresses delivery and reports uncertainty;
it never authorizes replay. User views and all exports/logs/audits omit
secrets and digests. Native rollback resolves the actor against current
authority, not historical roles. Encrypted offline F11 restore replaces that
authority on restart, including possible reactivation of older credentials.

Version list pages contain only the version, active flag and native persistence
flag when supplied, plus the active-version/continuation envelope. Continuations
are bounded and bound to the active F10 version. Version views export exactly
the requested retained version, not a later current snapshot; private recovery
metadata and credential authority are excluded. Retention misses remain 404.
Rollback submits the target and verified current actor to one native
`rollback/3` call: F10 alone authorizes effective credential changes and creates
the new version. Cold rejection, stale 412, pending persistence and uncertainty
are preserved rather than rewritten as success.

Both authenticated health routes query the same `opendsc:status/0` body.
HTTP 200 can contain `readiness: not_ready`; callers must inspect that field.
Unavailable lifecycle state returns 503, not a fabricated `dead` or `ready`.
Starting, ready and stopping reasons remain native and remote-peer availability
does not determine readiness.

Audit history accepts bounded `limit` and opaque `cursor` parameters only.
Administrator authorization and synchronized intent precede the public native
history query; its result is allowlisted and the outcome is synchronized once.
The query does not recursively admit another audit read. Integrity, retention,
transport and synchronization failures remain explicit; they never become an
empty successful page. This adapter does not replace host-managed journal
retention or native reconciliation.

The capture/key routes exist as audited capability boundaries. When their
providers are absent, they return the documented unsupported result after
the required role, precondition and audit checks; operators cannot establish
capture ownership through request fields and stop is denied without
authoritative provider state. This explicit behavior is the F15 acceptance
contract; successful provider behavior and provider-owned success schemas
belong to F14/F17 and are not F15 prerequisites.

Backup management identifiers are generated 32-character lowercase
hexadecimal IDs, not paths. F10's cold `backup_directory`,
`backup_key_file` and `backup_bootstrap_file` settings are the only management
filesystem/key configuration; every listed or viewed archive is authenticated
before metadata is returned. Restore validates the artifact and expected
current F10 version, then preserves F11's offline-only rule. A running core
returns the explicit `incompatible_state` result without publishing files.

| Operation | REST / CLI | Role | Documented core operation |
|---|---|---|---|
| Peer list and live status | `GET /peers/status`, `GET /peers/status/{peer_id}`; `peers status/status-one` (`list/show` aliases) | viewer | `opendsc:peers/0` plus exact-version F10 export; allowlisted configured/admin/live snapshot |
| Peer collection | GET `/peers/configuration`; `peers configuration` | viewer | Read-only complete, unpaginated peer definitions and source-version ETag; collection mutation methods are absent |
| Peer item mutations | POST/PUT/PATCH/DELETE `/peers/configuration/{peer_id}`; `peers create/replace-one/patch-one/remove` | administrator | POST is create-only; PUT completely replaces an existing peer; PATCH merges into an existing peer with immutable ID; DELETE removes it |
| Peer enable/disable | PATCH `/peers/configuration/{peer_id}`; `peers enable/disable` | administrator | Public `administrative_state` is `enabled` or `disabled`; native storage retains its boolean. There is no separate administrative-state endpoint |
| Routes, screening, topology-hiding policies, backend bindings | `GET/PUT` resource routes; `routes`, `screening`, `topology`, `backends` commands | viewer read; administrator write | Reads use `opendsc_config:history/0` and `export/1`; writes use `update/3` and active F10/F12/F13/F14 schemas |
| Configuration versions and view | `GET /configuration/versions*`; `config versions/view` | viewer | `opendsc_config:history/0` and `export/1`, with secret redaction in the management projection |
| Rollback | `POST /configuration/rollback`; `config rollback` | operator only when credential authority is unchanged; administrator otherwise | Core-audited, manager-serialized effective-change authorization; returns a new version and the core's persistence/outcome |
| Active alarms/history | `GET /alarms/active`, `GET /alarms/history`; `alarms active/history` | viewer | `opendsc_alarm:active/0`, `history_query/1` |
| Acknowledge alarm | `POST /alarms/{alarm_id}/acknowledge`; `alarms acknowledge` | operator | `opendsc_alarm:ack/2`, with the authenticated user ID as operator |
| Backup list/view | `GET /backups*`; `backup list/view` | viewer | `opendsc_backup:list/1` and `metadata/1`, scoped to the configured protected directory |
| Backup create/restore | `POST /backups`, `POST /backups/{backup_id}/restore`; `backup create/restore` | administrator | `opendsc_backup:create_managed/0` and version-checked `restore_managed/2`; callers cannot choose paths |
| Liveness/readiness | `GET /health/live`, `GET /health/ready`; `health live/ready` | viewer | `opendsc:status/0` |
| Capture start/stop | `POST /captures`, `DELETE /captures/{capture_id}`; `capture start/stop` | operator masked; administrator may request unmasked | Core capture provider with actor-derived ownership, authoritative stop context, bounded expiry and synchronized audit |
| User roles and token lifecycle | `/users*`, `/tokens*`; `users`, `tokens` | administrator | F10 operational configuration through documented manager-owned updates; raw token delivered once over TLS at issuance/rotation, CLI protected-file delivery only; redacted export must not be used to overwrite stored credentials |
| Key metadata and rotation | `/keys*`; `keys` | administrator | Documented F14 key API when present; otherwise explicit unsupported; never return key material |
| Audit history | `GET /audit`; `audit history` | administrator | New bounded `opendsc:audit_history/1` over the dedicated journald namespace |

Peer creation requires explicit disabled state. All other item mutations check
the stored state inside the manager at the expected version: it must be
disabled, except an enabled peer may receive exactly
`{"administrative_state":"disabled"}`. A disabled peer may be re-enabled.
State conflicts return 409 with reason `peer_not_disabled`, with no publication,
persistence, history or transport effects; attempts still receive synchronized
audit intent/outcome. Whole-configuration operations are unchanged.

Configuration-version REST/CLI reads return the credential-free native
configuration export. F12 owns name normalization and presentation for its
configuration fields; these existing F15 reads do not independently rewrite
the representation or durable numeric identities. F15 continues to own the
read operations and their access-control behavior.

## Result mapping

The native peer provider returns all configured peers as
`{ok, #{version => Version, items => Views}}`, with allowlisted normalized
configuration and `connected`, `disconnected`, `connecting` or `closing` state.
Connected requires current-revision admission, registry up state and a public
OTP Diameter okay watchdog. Idle inbound acceptors, dead and terminal owners
are not connections. Registry serialization never exposes ETS, owner PIDs,
sockets, capabilities or protocol payloads. Version/owner changes during
collection return `configuration_changed`; missing services/registry or failed
owner calls return `unavailable`, rather than a fabricated disconnected list.
Absent configuration authority returns `not_started`; a stopping registry is
`not_ready`. These are observations, not network-state reservations. REST must
bound collection, project addresses to JSON, paginate and map these explicit
errors when its adapter is implemented; the native provider does not enable
the route or CLI.

- REST uses `If-Match` for the expected F10 version; the CLI sends the same
  precondition. F10 version conflicts become HTTP 412 problem details.
- Invalid F10 candidates retain the core validation reasons and become 422
  problems; a valid cold change is explicitly marked restart-required and
  is never described as runtime-applied.
- The `reasons` problem extension contains only the core-owned symbolic `field`
  and `reason` labels, plus an optional nonnegative `index`; rejected values
  and extra diagnostic fields are never returned. Complete diagnostics share
  the response byte limit. Excess returns an explicit result-too-large failure
  retaining operation correlation/outcome, never a truncated reasons list.
- Core unavailability, persistence uncertainty, journal failures, and
  operation timeouts remain explicit. A timeout does not imply cancellation
  or success; callers inspect the core's documented status/history before
  retrying.
- Operation-specific results are returned unchanged in meaning. REST and CLI
  differ only in representation and exit status; server-side role checks and
  audit behavior are identical.

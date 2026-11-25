# Management Operation Inventory

The REST and CLI entries below share one server-side operation mapping. Every
mutation is audited and configuration mutations use an expected F10 version.
The inventory is intentionally explicit about public APIs that must be added;
the Elixir layer must not substitute internal registry or store calls.

## Route-level Inventory

The base path is `/v1`. Role names denote minimum roles except the explicit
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
| listPeers | GET `/peers` | `peers list` | viewer | `opendsc:peers/0` plus exact-version F10 JSON export | no | no |
| addPeer | POST `/peers` | `peers add` | administrator | `opendsc_config:update/3` field-replacement primitive | yes | yes |
| updatePeer | PUT `/peers/{peer_id}` | `peers update PEER_ID` | administrator | `opendsc_config:command/2`, `{update_peer, PeerId, Fields}`; F10 validates the merged whole peer and performs warm replacement/compensation | yes | yes |
| removePeer | DELETE `/peers/{peer_id}` | `peers remove` | administrator | `opendsc_config:update/3` field-replacement primitive | yes | yes |
| setPeerAdministrativeState | PUT `/peers/{peer_id}/administrative-state` | `peers enable`, `peers disable` | administrator | `opendsc_config:update/3`, `{set_peer_enabled, PeerId, Boolean}` | yes | yes |
| getRoutes | GET `/routes` | `routes show` | viewer | `opendsc_config:history/0`, `export/1` | no | no |
| replaceRoutes | PUT `/routes` | `routes replace` | administrator | `opendsc_config:update/3`; `default_route: null` uses the manager-owned removal operation | yes | yes |
| getScreeningPolicies | GET `/policies/screening` | `screening show` | viewer | `opendsc_config:history/0`, `export/1`, F12 fields | no | no |
| replaceScreeningPolicies | PUT `/policies/screening` | `screening replace` | administrator | `opendsc_config:update/3`, replace F12 partners/roles | yes | yes |
| getTopologyHidingPolicies | GET `/policies/topology-hiding` | `topology show` | viewer | REST reports absent F14 provider as unsupported, no guessed API | no | no |
| replaceTopologyHidingPolicies | PUT `/policies/topology-hiding` | `topology replace` | administrator | F14 schema absent: unsupported; future changes through F10 | yes | yes |
| getBackendBindings | GET `/backend-bindings` | `backends show` | viewer | `opendsc_config:history/0`, `export/1`, F13 fields | no | no |
| replaceBackendBindings | PUT `/backend-bindings` | `backends replace` | administrator | `opendsc_config:update/3`, replace bindings; cold rejection retained | yes | yes |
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
| Peer list and live status | `GET /peers`; `peers list` | viewer | New `opendsc:peers/0`; serialized, allowlisted configured/admin/live snapshot |
| Peer add/update/remove | `POST /peers`, `PUT /peers/{peer_id}`, `DELETE /peers/{peer_id}`; `peers add/update/remove` | administrator | Version-bound F10 commands preserve unspecified peer fields; null removes optional fields, and F10 owns whole-candidate validation and warm compensation |
| Peer enable/disable | `PUT /peers/{peer_id}/administrative-state`; `peers enable/disable` | administrator | Version-bound `opendsc_config:update/3` operation `{set_peer_enabled, PeerId, Boolean}`; persists administrative state and retires/recreates OTP transports |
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

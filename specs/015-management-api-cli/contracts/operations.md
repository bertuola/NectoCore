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

`update/3` and `rollback/3` are documented F10 credential-foundation entry points:
`update(ExpectedVersion, ResourceOperation, Actor)` constructs a candidate
inside the manager without exporting credentials, and
`rollback(ExpectedVersion, TargetVersion, Actor)` authorizes the effective
credential change atomically. `Actor` is authenticated context supplied by
the trusted in-process adapter, never request JSON. Existing trusted Erlang
`apply/2` and `rollback/2` remain available with their current semantics.
Credential operations and version-bound field replacement are implemented;
resource-specific REST/CLI adapters are still pending. `authenticate/1` resolves
current authority and `management_users/0` returns credential-free user views.
`provision_administrator/2` is trusted local bootstrap only and is deliberately
excluded from this HTTP inventory. No route can be enabled before the complete
TLS/RBAC/durable-audit foundation is validated.

| Operation ID | Method/path | CLI | Role | Provider | V | Audit |
|---|---|---|---|---|---|---|
| getLiveness | GET `/health/live` | `health live` | viewer | `opendsc:status/0` | no | no |
| getReadiness | GET `/health/ready` | `health ready` | viewer | `opendsc:status/0` | no | no |
| listPeers | GET `/peers` | `peers list` | viewer | `opendsc:peers/0`; REST/CLI adapters pending | no | no |
| addPeer | POST `/peers` | `peers add` | administrator | `opendsc_config:update/3` field-replacement primitive; peer adapter pending | yes | yes |
| removePeer | DELETE `/peers/{peer_id}` | `peers remove` | administrator | `opendsc_config:update/3` field-replacement primitive; peer adapter pending | yes | yes |
| setPeerAdministrativeState | PUT `/peers/{peer_id}/administrative-state` | `peers enable`, `peers disable` | administrator | `opendsc_config:update/3`, `{set_peer_enabled, PeerId, Boolean}`; REST/CLI handlers pending | yes | yes |
| getRoutes | GET `/routes` | `routes show` | viewer | `opendsc_config:history/0`, `export/1` | no | no |
| replaceRoutes | PUT `/routes` | `routes replace` | administrator | `opendsc_config:update/3` primitive; routing adapter pending | yes | yes |
| getScreeningPolicies | GET `/policies/screening` | `screening show` | viewer | `opendsc_config:history/0`, `export/1`, F12 fields | no | no |
| replaceScreeningPolicies | PUT `/policies/screening` | `screening replace` | administrator | `opendsc_config:update/3`, replace F12 partners/roles | yes | yes |
| getTopologyHidingPolicies | GET `/policies/topology-hiding` | `topology show` | viewer | F14 public provider absent: unsupported, no guessed API | no | no |
| replaceTopologyHidingPolicies | PUT `/policies/topology-hiding` | `topology replace` | administrator | F14 schema absent: unsupported; future changes through F10 | yes | yes |
| getBackendBindings | GET `/backend-bindings` | `backends show` | viewer | `opendsc_config:history/0`, `export/1`, F13 fields | no | no |
| replaceBackendBindings | PUT `/backend-bindings` | `backends replace` | administrator | `opendsc_config:update/3`, replace bindings | yes | yes |
| listConfigurationVersions | GET `/configuration/versions` | `config versions` | viewer | `opendsc_config:history/0` | no | no |
| getConfigurationVersion | GET `/configuration/versions/{version}` | `config view` | viewer | `opendsc_config:export/1`, credential-free projection | no | no |
| rollbackConfiguration | POST `/configuration/rollback` | `config rollback` | operator, administrator for credential changes | `opendsc_config:rollback/3` | yes | yes |
| listActiveAlarms | GET `/alarms/active` | `alarms active` | viewer | `opendsc_alarm:active/0` | no | no |
| listAlarmHistory | GET `/alarms/history` | `alarms history` | viewer | `opendsc_alarm:history_query/1` | no | no |
| acknowledgeAlarm | POST `/alarms/{alarm_id}/acknowledge` | `alarms acknowledge` | operator | `opendsc_alarm:ack/2`, authenticated actor | no | yes |
| listBackups | GET `/backups` | `backup list` | viewer | proposed protected-directory `opendsc_backup:list/1` | no | no |
| createBackup | POST `/backups` | `backup create` | administrator | `opendsc_backup:create/1`, server-owned online paths/key options | no | yes |
| getBackup | GET `/backups/{backup_id}` | `backup view` | viewer | proposed identifier-scoped `opendsc_backup:metadata/1` | no | no |
| restoreBackup | POST `/backups/{backup_id}/restore` | `backup restore` | administrator | proposed version-checked scoped F11 restore wrapper; offline-only providers return incompatible-state, never run an unsafe live restore | yes | yes |
| startCapture | POST `/captures` | `capture start` | operator masked; administrator unmasked | F17 public provider absent: unsupported, no guessed API | no | yes |
| stopCapture | DELETE `/captures/{capture_id}` | `capture stop` | operator owner; administrator any | F17 public provider absent: unsupported, no guessed API | no | yes |
| createToken | POST `/tokens` | `tokens create` | administrator | `opendsc_config:update/3`, digest-only issuance | yes | yes |
| revokeToken | DELETE `/tokens/{token_id}` | `tokens revoke` | administrator | `opendsc_config:update/3`, revoke credential | yes | yes |
| rotateToken | POST `/tokens/{token_id}/rotate` | `tokens rotate` | administrator | `opendsc_config:update/3`, atomic credential replacement | yes | yes |
| listManagementUsers | GET `/users` | `users list` | administrator | `opendsc_config:management_users/0`, credential-free projection | no | yes |
| changeUserRole | PUT `/users/{user_id}` | `users set-role` | administrator | `opendsc_config:update/3`, role assignment | yes | yes |
| listKeyMetadata | GET `/keys` | `keys list` | administrator | F14 public provider absent: unsupported, no guessed API | no | yes |
| rotateKey | POST `/keys/rotate` | `keys rotate` | administrator | F14 public provider absent: unsupported, no guessed API | yes | yes |
| listAuditHistory | GET `/audit` | `audit history` | administrator | proposed bounded `opendsc:audit_history/1` | no | yes |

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

| Operation | REST / CLI | Role | Documented core operation |
|---|---|---|---|
| Peer list and live status | `GET /peers`; `peers list` | viewer | New `opendsc:peers/0`; serialized, allowlisted configured/admin/live snapshot |
| Peer add/remove | `POST /peers`, `DELETE /peers/{peer_id}`; `peers add/remove` | administrator | Version-bound resource adapters use `opendsc_config:update/3`, never an exported configuration reapply |
| Peer enable/disable | `PUT /peers/{peer_id}/administrative-state`; `peers enable/disable` | administrator | Version-bound `opendsc_config:update/3` operation `{set_peer_enabled, PeerId, Boolean}`; persists administrative state and retires/recreates OTP transports; route/CLI handlers pending |
| Routes, screening, topology-hiding policies, backend bindings | `GET/PUT` resource routes; `routes`, `screening`, `topology`, `backends` commands | viewer read; administrator write | Reads use `opendsc_config:history/0` and `export/1`; writes use `update/3` and active F10/F12/F13/F14 schemas |
| Configuration versions and view | `GET /configuration/versions*`; `config versions/view` | viewer | `opendsc_config:history/0` and `export/1`, with secret redaction in the management projection |
| Rollback | `POST /configuration/rollback`; `config rollback` | operator only when credential authority is unchanged; administrator otherwise | Extend the documented F10 rollback operation with manager-serialized effective-change authorization; retain trusted Erlang `rollback/2`; returns a new version and the core's persistence/outcome |
| Active alarms/history | `GET /alarms/active`, `GET /alarms/history`; `alarms active/history` | viewer | `opendsc_alarm:active/0`, `history_query/1` |
| Acknowledge alarm | `POST /alarms/{alarm_id}/acknowledge`; `alarms acknowledge` | operator | `opendsc_alarm:ack/2`, with the authenticated user ID as operator |
| Backup list/view | `GET /backups*`; `backup list/view` | viewer | Add documented bounded `opendsc_backup:list/1` and metadata query scoped to the configured protected directory |
| Backup create/restore | `POST /backups`, `POST /backups/{backup_id}/restore`; `backup create/restore` | administrator | Existing `opendsc_backup:create/1` and `restore/1`, or documented identifier-scoped wrappers so callers cannot choose arbitrary paths |
| Liveness/readiness | `GET /health/live`, `GET /health/ready`; `health live/ready` | viewer | `opendsc:status/0` |
| Capture start/stop | `POST /captures`, `DELETE /captures/{capture_id}`; `capture start/stop` | operator masked; administrator may request unmasked | Documented F17 capture API; unavailable until that capability exists |
| User roles and token lifecycle | `/users*`, `/tokens*`; `users`, `tokens` | administrator | F10 operational configuration through documented manager-owned updates; raw token delivered once over TLS at issuance/rotation, CLI protected-file delivery only; redacted export must not be used to overwrite stored credentials |
| Key metadata and rotation | `/keys*`; `keys` | administrator | Documented F14 key API only; never return key material |
| Audit history | `GET /audit`; `audit history` | administrator | New bounded `opendsc:audit_history/1` over the dedicated journald namespace |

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

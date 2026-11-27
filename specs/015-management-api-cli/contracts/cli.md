# Management CLI Contract

The CLI is an escript REST client, not a second core adapter. It sends requests
to the management API and relies on server-side authentication and
authorization. HTTPS is required whenever credentials are used; plain HTTP
is loopback-only and permits only tokenless anonymous viewer access. It accepts no raw token argument. Credentials come from
`OPENDSC_TOKEN` or a mode-0600 `--token-file`; `--help` and parse errors list
the available options.

Use `--` before a positional identifier that begins with `-`. Put any options
before this separator.

## Global options

| Option | Meaning |
|---|---|
| `--base-url URL` | Management endpoint; HTTP is tokenless only, while HTTPS is required for bearer credentials |
| `--token-file PATH` | Read a token from a protected file; do not print it |
| `--ca-cert PATH` | Optional additional CA bundle for TLS validation |
| `--expected-version VERSION` | Send `If-Match` for a configuration mutation |
| `--format json\|text` | Select output format; defaults to text |
| `--timeout-ms N` | Bound the HTTP request; timeout is reported as an uncertain result, never success |
| `--token-output PATH` | Required for token create/rotate: exclusively create a mode-0600 file, reject existing files/symlinks before issuing the request, and write the one-time token without printing it |
| `--limit N`, `--cursor VALUE` | Continuation only for operations declaring pagination in OpenAPI; limit 1..100, cursor at most 4096 bytes |
| `--from TIME`, `--until TIME` | Alarm history only: optional RFC 3339 timestamps with a timezone and up to six fractional digits, or Unix microseconds in 0..9223372036854775807. `from` is inclusive; `until` is exclusive and requires `from`. Omitting `until` uses a fixed `now` cutoff. |
| `--help` | Show commands and all available options |

## Commands and role policy

| CLI command | REST method and path | Minimum role |
|---|---|---|
| `health live` | GET `/v1/health/live` | viewer |
| `health ready` | GET `/v1/health/ready` | viewer |
| `peers list` | GET `/v1/peers` | viewer |
| `peers show PEER_ID` | GET `/v1/peers/{peer_id}` | viewer |
| `peers status PEER_ID` | GET `/v1/peers/{peer_id}/status` | viewer |
| `peers status-one PEER_ID` | GET `/v1/peers/{peer_id}/status` | viewer |
| `peers configuration` | GET `/v1/peers` | viewer |
| `peers configuration-one PEER_ID` | GET `/v1/peers/{peer_id}` | viewer |
| `peers create` | POST `/v1/peers` | administrator |
| `peers patch-one PEER_ID` | PATCH `/v1/peers/{peer_id}` | administrator |
| `config show` | GET `/v1/configuration` | viewer |
| `config replace` | PUT `/v1/configuration` | administrator |
| `config apply` | POST `/v1/configuration` | administrator |
| `config patch` | PATCH `/v1/configuration` | administrator |
| `backends clear` | DELETE `/v1/backend-bindings` | administrator |
| `partners list` | GET `/v1/policies/screening/partners` | viewer |
| `partners add` | POST `/v1/policies/screening/partners` | administrator |
| `partners get PARTNER_ID` | GET `/v1/policies/screening/partners/{partner_id}` | viewer |
| `partners update PARTNER_ID` | PATCH `/v1/policies/screening/partners/{partner_id}` | administrator |
| `partners remove PARTNER_ID` | DELETE `/v1/policies/screening/partners/{partner_id}` | administrator |
| `roles list` | GET `/v1/policies/screening/roles` | viewer |
| `roles add` | POST `/v1/policies/screening/roles` | administrator |
| `roles get REALM APPLICATION_ID` | GET `/v1/policies/screening/roles/{realm}/{application_id}` | viewer |
| `roles update REALM APPLICATION_ID` | PATCH `/v1/policies/screening/roles/{realm}/{application_id}` | administrator |
| `roles remove REALM APPLICATION_ID` | DELETE `/v1/policies/screening/roles/{realm}/{application_id}` | administrator |
| `backends get BACKEND_ID` | GET `/v1/backend-bindings/{backend_id}` | viewer |
| `backends add` | POST `/v1/backend-bindings` | administrator |
| `backends update BACKEND_ID` | PUT `/v1/backend-bindings/{backend_id}` | administrator |
| `backends patch BACKEND_ID` | PATCH `/v1/backend-bindings/{backend_id}` | administrator |
| `backends remove BACKEND_ID` | DELETE `/v1/backend-bindings/{backend_id}` | administrator |
| `routes get ROUTE_ID` | GET `/v1/routes/{route_id}` | viewer |
| `routes add` | POST `/v1/routes` | administrator |
| `routes update ROUTE_ID` | PUT `/v1/routes/{route_id}` | administrator |
| `routes remove ROUTE_ID` | DELETE `/v1/routes/{route_id}` | administrator |
| `peers remove PEER_ID` | DELETE `/v1/peers/{peer_id}` | administrator |
| `peers update PEER_ID` | PATCH `/v1/peers/{peer_id}` | administrator |
| `peers enable PEER_ID` | PATCH `/v1/peers/{peer_id}/status` | administrator |
| `peers disable PEER_ID` | PATCH `/v1/peers/{peer_id}/status` | administrator |
| `routes show` | GET `/v1/routes` | viewer |
| `topology show` | GET `/v1/policies/topology-hiding` | viewer; global retention/alarm settings, unwrapped |
| `topology patch` | PATCH `/v1/policies/topology-hiding` | administrator; global RFC 7396 merge patch from bounded JSON stdin |
| `topology list` | GET `/v1/policies/topology-hiding/peers` | viewer; bounded version-bound page, `--limit` and `--cursor` |
| `topology add` | POST `/v1/policies/topology-hiding/peers` | administrator; peer policy including immutable `peer_id` from bounded JSON stdin |
| `topology get <peer_id>` | GET `/v1/policies/topology-hiding/peers/{peer_id}` | viewer |
| `topology update <peer_id>` | PATCH `/v1/policies/topology-hiding/peers/{peer_id}` | administrator; RFC 7396 merge patch from bounded JSON stdin |
| `topology remove <peer_id>` | DELETE `/v1/policies/topology-hiding/peers/{peer_id}` | administrator; removes only policy, never retained mappings/keys/audit |
| `backends show` | GET `/v1/backend-bindings` | viewer; bounded version-bound page, `--limit` and `--cursor` |
| `backends replace` | PUT `/v1/backend-bindings` | administrator |
| `config versions` | GET `/v1/configuration/versions` | viewer |
| `config view VERSION` | GET `/v1/configuration/versions/{version}` | viewer |
| `config rollback VERSION` | POST `/v1/configuration/rollback` | operator; administrator when credential authority changes |
| `alarms active` | GET `/v1/alarms/active` | viewer |
| `alarms history [--from FROM [--until UNTIL]]` | GET `/v1/alarms/history` | viewer |
| `alarms acknowledge -- ALARM_ID` | POST `/v1/alarms/{alarm_id}/acknowledge` | operator |
| `backup list` | GET `/v1/backups` | viewer |
| `backup view BACKUP_ID` | GET `/v1/backups/{backup_id}` | viewer |
| `backup create` | POST `/v1/backups` | administrator |
| `backup restore BACKUP_ID` | POST `/v1/backups/{backup_id}/restore` | administrator |
| `capture start` | POST `/v1/captures` | operator masked; administrator may request unmasked; bounded JSON request is read from stdin |
| `capture stop CAPTURE_ID` | DELETE `/v1/captures/{capture_id}` | owner operator; administrator |
| `users list` | GET `/v1/users` | administrator |
| `users set-role USER_ID ROLE` | PUT `/v1/users/{user_id}` | administrator |
| `tokens create USER_ID ROLE` | POST `/v1/tokens` | administrator |
| `tokens revoke TOKEN_ID` | DELETE `/v1/tokens/{token_id}` | administrator |
| `tokens rotate TOKEN_ID` | POST `/v1/tokens/{token_id}/rotate` | administrator |
| `keys list` | GET `/v1/keys` | administrator; returns `unsupported_capability` while the F14 provider is absent |
| `keys rotate` | POST `/v1/keys/rotate` | administrator; returns `unsupported_capability` while the F14 provider is absent |
| `audit history` | GET `/v1/audit` | administrator |

`peers list` returns a version-bound paginated configuration collection;
`peers show PEER_ID` returns one configuration and its version ETag.
`peers create` reads a peer definition including its ID from JSON stdin;
the peer must initially be disabled. `peers update` reads a merge patch,
excluding administrative state, from stdin. Status reads report live and
administrative state without a configuration ETag. Enable and disable use
the status endpoint and require the current configuration version.

`config show` returns current public operational configuration. `config replace`
and `config apply` consume a complete configuration object from standard input
and apply it as a new version; omitted optional fields reset to native defaults.
`config patch` consumes an RFC 7396 JSON Merge Patch and sends
`application/merge-patch+json`: objects merge, arrays replace, and null removes
members. All three require `--expected-version`; they preserve current
credential authority and cannot change bootstrap settings or credentials.
Native validation, warm compensation and cold-change rejection remain in force.

`config view VERSION` displays the credential-free native export returned by
the existing configuration-version REST operation. F12 defines name
presentation for its fields; the CLI does not rewrite durable numeric
identities or add a separate configuration writer.

`partners update PARTNER_ID` and `roles update REALM APPLICATION_ID` read an
RFC 7396 merge patch from JSON stdin and send `application/merge-patch+json`.
Identity fields are not writable. Omitted fields remain unchanged, objects
merge, arrays replace and null removes a member subject to native validation.
`partners list` and `roles list` support `--limit`/`--cursor` and return
`version`, `items`, `next_cursor`; use the returned version with
`--expected-version`. Mutations are administrator-only and audited.
Creation returns 201; duplicates return 409 and missing items 404.
Aggregate screening commands and collection replace/clear commands are removed;
use `config patch` for explicit atomic bulk changes. Clearing partners can
activate topology-derived inference, otherwise missing policies deny; clearing
roles restores relay defaults.

Capture routes likewise return an explicit unavailable result while F17's
provider is absent; the CLI does not claim capture success or provide capture
engine behavior. These unavailable outcomes satisfy F15; future provider
success remains owned by F17.

`backends show` now returns `version`, `items` and `next_cursor`, defaults to
50 items and accepts `--limit` (1..100) and `--cursor`. The page is not the
`{"backends":[...]}` body required by `backends replace`. Use its version with
`--expected-version`; item reads retain ETags. `backends update BACKEND_ID`
is complete PUT replacement: include the matching ID and all required binding
fields; omitted optional settings reset to native defaults.
`backends patch BACKEND_ID` reads a runtime-setting RFC 7396 merge patch from
JSON stdin. Omitted settings remain unchanged; null restores native defaults.
IDs, modules, hosted identities and application sets are not patchable.
Backend IDs are valid UTF-8 of 1..128 bytes without ASCII controls.
Structural additions, removals and replacements remain rejected with
`restart_required` (409); nothing is persisted or staged and restarting alone
does not apply a rejected request. Creation success framing is 201 with
Location, but does not enable structural creation.

The command names and REST path/method inventory are tested for parity. A
forbidden or failed operation exits non-zero, writes no success-shaped output,
and displays the same problem code/result as REST. Raw tokens are delivered
only once at issuance/rotation, written to the protected `--token-output` file,
and never printed to stdout/stderr or logs. If delivery fails after the server
commits issuance, report the uncertain result with nonsecret metadata; do not
replay issuance or claim that the credential was never created.

Operator rollback is denied when the effective change includes management
users, roles, enabled states, or credentials. Administrator authorization and
the current expected version are required for such a rollback.

## Executable and positional arguments

Build from the repository root with `bash scripts/build_management.sh .`.
The production executable is `_build/management/opendsc-management`; the F11
`_build/cli/opendsc-backup` remains separately buildable and unchanged.
`--help` lists every command and option without requiring credentials or
starting the core.

| Commands | Required positional arguments |
|---|---|
| `peers remove`, `peers enable`, `peers disable` | `PEER_ID` |
| `peers create`, `peers replace-one`, `peers patch-one`, `peers update` | `PEER_ID` |
| `partners get`, `partners update`, `partners remove` | `PARTNER_ID` |
| `roles get`, `roles update`, `roles remove` | `REALM APPLICATION_ID` |
| `config view`, `config rollback` | Positive `VERSION` |
| `alarms acknowledge` | `ALARM_ID` |
| `backup view`, `backup restore` | `BACKUP_ID` |
| `capture stop` | `CAPTURE_ID` |
| `tokens create` | `USER_ID ROLE` |
| `tokens rotate`, `tokens revoke` | `TOKEN_ID` |
| `users set-role` | `USER_ID ROLE` |

Other commands take no positional arguments. Roles are exactly `viewer`,
`operator` and `administrator`; identifiers are bounded UTF-8 path segments.
Alarm history without time bounds returns the latest 50 retained transitions,
newest first; `--limit` overrides the page size (1..100). Supplying `--from`
selects oldest-first interval pagination, with `--until` defaulting to the
server's current time. Both bounds accept RFC 3339, for example
`2026-11-27T09:00:00Z`, or Unix microseconds. The interval is half-open and
`until` must be greater than `from`. Use `--cursor` with the same supplied
bounds to continue; an implicit `until` remains fixed across pages.
`peers create/replace-one/patch-one/update`,
`config patch`, `partners add/update`, `roles add/update` and `backends replace`
consume one JSON object from stdin matching the corresponding OpenAPI request
schema. Input is limited to 1 MiB, depth 32 and the selected timeout; duplicate
object keys are rejected. No credential, payload or configuration JSON belongs
in command-line arguments.

`routes show` accepts `--limit` and `--cursor` and returns an ordered page,
configuration version, continuation and configured default route. A stale
cursor requires restarting the listing.

`peers update` is an alias for `peers patch-one`, accepting `PeerMergePatch`.
The peer ID is immutable. Set `administrative_state` to `enabled` or `disabled`;
`peers enable/disable` send that same PATCH without reading JSON from stdin.
The obsolete public `enabled` boolean is rejected. `null` removes an optional
field and lets F10 apply its default or bootstrap inheritance. `peers create`
requires a matching body ID and fails if the peer exists; `peers replace-one`
requires an existing peer and a complete definition. The peer collection is
GET-only; mutations require an explicit peer ID. For `config patch`,
omitting `default_route` preserves it, while `"default_route": null` removes it.

`peers create` defaults omitted `administrative_state` to `disabled`; explicitly enabled creation is rejected.
`peers replace-one`, `peers patch-one/update` and `peers remove` require the
stored peer to be disabled. `peers disable` is the state-only exception for an
enabled peer; it cannot be combined with other edits. A disabled peer may be
enabled again. Fetch the new version after disabling and before another edit.
These checks execute atomically in the native manager; REST and CLI return the
same 409 `peer_not_disabled` reason without applying a conflicting change.

HTTPS is mandatory whenever a bearer token is configured; HTTP requests with
credentials fail locally before connecting. Tokenless requests may use HTTP
for anonymous viewer operations. Additional CA certificates supplement system
roots; certificate and hostname verification cannot be disabled.
Redirects and automatic retries are disabled. `--expected-version` becomes a
strong quoted `If-Match`; the server remains the precondition authority.

Exactly one token source may be configured. A set `OPENDSC_TOKEN` conflicts
with `--token-file`, even if the variable is empty. Environment tokens have
exactly 43 Base64URL characters; files may add one trailing LF. On Linux, input
files must be owned by the process user, mode 0600, regular and single-link;
symlinks, hard links and changing descriptor/path identities are rejected.
Token-output ancestors must be root/process-user controlled and not unsafe
writable directories (root-owned sticky directories are allowed). A private
staging directory and atomic hard link prevent both overwrite and a
pre-chmod readable-file window. No process-wide umask is changed.

## Output and current acceptance

JSON emits the public result/problem document; text adds a short result label.
Definite successful results go to stdout. Problems and unconfirmed results go
to stderr. Tokens/digests and private raw exceptions are never printable.
Issuance metadata is printed only after protected token-file synchronization;
failed post-issuance delivery retains the operation ID/version where safe,
reports uncertainty and never retries.

| Exit | Meaning |
|---|---|
| 0 | Definite success; native version/outcome/persistence fields remain visible |
| 1 | API rejection or definite structured client/input failure, including cold restart-required changes |
| 2 | Invalid CLI arguments or credential-output preflight failure; no issuance request |
| 3 | Pending/uncertain completion, unsafe response or failed post-issuance delivery |

Parse errors list available options without reflecting arguments. A fixed
`cli_warning: token_output_cleanup_failed` extension reports failed local
reservation cleanup while preserving the original REST problem code and valid
JSON.

**Verified transport:** exact Mint 1.11.0 sends encoded path segments, optional
base-path prefixes and queries unchanged on one passive HTTP/1 TLS connection.
It does not normalize identifiers, follow redirects or replay requests.
Connect/send/receive share one monotonic deadline; timeout closes the connection
but does not prove a mutation was unapplied. Header/parser and 1 MiB body limits
bound responses. The retained real-wire regression runs and passes. T047 is
complete; complete CLI/native-provider and deployed-release parity remain open.

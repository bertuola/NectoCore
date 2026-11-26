# Configuration

**F10 is in progress and not deployable.** Startup now uses the strict
configuration manager, per-peer listener topology and protected durable store.
The core runtime API, rollback and persistence retry are implemented, with
focused regression evidence. The six-case SCTP gate passes; whole-feature
integration, interoperability and repository
acceptance remain open; see the
[validation checkpoint](https://github.com/bertuola/OpenDSC/blob/main/specs/010-runtime-configuration/quickstart.md#2026-11-11-sctp-and-persistence-regression-checkpoint).

OpenDSC selects a validated managed primary, external seed or
last-known-good document at application startup. It starts all configured
resources before committing the boot snapshot, then enables dispatch only after
the application controller confirms startup. Seed promotion and last-known-
good promotion happen only after that confirmation; fallback startup leaves the
primary untouched. The manager does not watch `diameter_file`: editing the seed
does not change running state or override an existing managed primary. Runtime
changes use the version-checked F10 authority; F15 exposes supported changes,
including peer updates, through its audited REST/CLI adapters to that authority.
F17 exposes peer state through its viewer-authenticated Prometheus endpoint on
the F15 TLS management listener; there is no separate peer-status API. Peer
state is also available through structured JSON logs and the F5 in-node alarm
API. F3 adds realm routes; F6 extends them with typed AVP rules, peer pools and
per-route retry policies. F6 focused checks pass; full acceptance remains open.
F5 alarms run on
Linux only and require the persistent history and sampler-service setup below;
the legacy Windows compatibility path explicitly disables F5, but Windows is
not a supported application or deployment target.

## Bootstrap

Use application `opendsc` in the Erlang release configuration. See
[the example](../config/sys.config). `diameter_file` is a nonempty binary or
Unicode filename string. Diameter identity, listener and timer settings belong
in the JSON document's required `global` object, not the application environment.
NUL bytes and malformed Unicode filename lists fail bootstrap validation explicitly.
Relative paths are resolved from the process working directory, not the
configuration file. The shipped deployment template places the operator-owned
Diameter document at `/etc/opendsc/diameter.json` and managed configuration state at
`/var/lib/opendsc/config`, both outside the release tree.

Before startup, provision the operational Diameter document from
[`config/diameter.json`](../config/diameter.json) at the configured `diameter_file`
location. The OpenDSC effective user must own that file and the private
`config_state_dir`; use mode `0600` for the file and `0700` for the state
directory. OpenDSC creates its managed `versions` directory and recovery copy
inside the state directory. Do not copy release artifacts into the mutable
state directory or point either setting into the release tree.
The F15 management backup API additionally uses the server-owned
`backup_directory`, `backup_key_file` and `backup_bootstrap_file` settings.
Provision the backup directory with mode `0700` and a 32-byte key file with
mode `0600`, both owned by the OpenDSC service account and outside release and
repository roots. Management requests identify artifacts by generated backup
ID; they cannot select filesystem paths or key material. `backup_bootstrap_file`
must name the exact configuration file loaded by the service so the encrypted
F11 archive can restore the same bootstrap.

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
|---|---|---|---|---|---|---|
| global.origin_host | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | warm | document rejection |
| global.origin_realm | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | warm | document rejection |
| global.listen_address | peer_file | Literal IP address | required | IPv4 or IPv6 accepted by inet:parse_address/1 | warm | document rejection |
| diameter_file | bootstrap | Nonempty filesystem path | required | Nonempty path without NUL; unreadable or invalid sources fail explicitly | cold | startup failure |
| config_state_dir | bootstrap | Absolute filesystem path | required | Private absolute directory outside release artifacts; no NUL | cold | startup failure |
| backup_directory | bootstrap | Absolute filesystem path | /var/lib/opendsc/backups | Service-account-owned directory with mode 0700, outside release and repository roots | cold | startup failure |
| backup_key_file | bootstrap | Absolute filesystem path | /var/lib/opendsc/backup.key | Service-account-owned regular file with mode 0600 containing exactly 32 bytes | cold | startup failure |
| backup_bootstrap_file | bootstrap | Absolute filesystem path | /etc/opendsc/sys.config | Existing regular bootstrap file readable by the service account; bounded to 1 MiB | cold | startup failure |
| capture_directory | bootstrap | Absolute filesystem path | required | Protected service-account-owned local directory; files mode 0600 and directory normalized to 0700 | cold | capture unavailable |
| capture_storage_quota_bytes | bootstrap | Positive integer (bytes) | required | Finite positive quota; no schema default | cold | capture unavailable |
| capture_retention_ms | bootstrap | Integer (ms) | 86400000 | 1 through 604800000, measured from capture completion | cold | startup failure |
| otlp_endpoint | bootstrap | HTTPS URI | optional | HTTPS collector endpoint without userinfo or fragment; requires a secret reference | cold | tracing export disabled |
| otlp_authorization_secret_ref | bootstrap | Environment-variable reference | optional | Uppercase environment-variable name required with `otlp_endpoint`; resolved value never enters snapshots or logs | cold | tracing export disabled |
| application_modules | bootstrap | Application-Id to OTP alias/dictionary map | S6a, S13, Sh, SLg, and SLh | Each entry has a unique atom alias and a loaded release dictionary module exporting `msg_header/1` and `msg_name/2`; every backend Application-Id must be mapped | cold | startup failure |
| config_history_limit | bootstrap | Positive integer | 10 | Greater than zero | cold | startup failure |
| config_persist_retry_ms | bootstrap | Integer (ms) | 5000 | 1 through 3600000 | cold | startup failure |
| legacy_inbound_listener_map | bootstrap | Peer-ID to endpoint-ID map | #{} | Nonempty binary keys/values with valid catalogue references; not used for peer-local endpoints | cold | startup failure |
| global.listen_port | peer_file | Integer | required | 1 through 65535 | warm | document rejection |
| listen_device | bootstrap | Linux interface or VRF device name | optional | 1 to 15 bytes, no slash or whitespace; binds the TCP listener to the device (SO_BINDTODEVICE) | cold | startup failure |
| tcp_listeners | bootstrap | Array of listener maps | [] | Each map has addresses (one literal IP), port (default 3868) and optional device; extra TCP listeners | cold | startup failure |
| global.sctp_listeners | peer_file | Array of listener maps | required | Each map has addresses (one or two literal IPs of one family), port (default 3868) and optional device; SCTP is off when empty | warm | document rejection |
| global.vendor_id | peer_file | Integer | required | 0 through 4294967295 | warm | document rejection |
| global.tc_ms | peer_file | Positive integer (ms) | required | Greater than zero | warm | document rejection |
| global.tw_ms | peer_file | Integer (ms) | required | 6000 or greater | warm | document rejection |
| global.capx_timeout_ms | peer_file | Positive integer (ms) | required | Greater than zero | warm | document rejection |
| global.dpa_timeout_ms | peer_file | Positive integer (ms) | required | Greater than zero | warm | document rejection |
| incoming_maxlen | bootstrap | Integer (bytes) | 4194304 | 20 through 16777215 | cold | startup failure |
| drain_timeout_ms | bootstrap | Integer (ms) | 30000 | 1000 through 300000 | cold | startup failure |
| alarm_startup_grace_ms | bootstrap | Integer (ms) | 60000 | 0 through 86400000 | cold | startup failure |
| alarm_raise_debounce_ms | bootstrap | Integer (ms) | 30000 | 0 through 86400000 | cold | startup failure |
| alarm_clear_debounce_ms | bootstrap | Integer (ms) | 30000 | 0 through 86400000 | cold | startup failure |
| alarm_duplicate_quiet_ms | bootstrap | Integer (ms) | 300000 | 1 through 86400000 | cold | startup failure |
| alarm_history_limit | bootstrap | Integer | 1000 | 1 through 100000 | cold | startup failure |
| alarm_history_disk_limit | bootstrap | Integer | 100000 | 1 through 1000000 and at least alarm_history_limit | cold | startup failure |
| alarm_history_path | bootstrap | Absolute filesystem path | required | Private Linux path outside the release | cold | startup failure |
| alarm_memory_clear_threshold | bootstrap | Number | 0.6 | 0 through 1 and less than the os_mon raise threshold | cold | startup failure |
| alarm_disk_clear_threshold | bootstrap | Number | 0.7 | 0 through 1 and less than the os_mon raise threshold | cold | startup failure |

F17 capture requires an existing absolute local `capture_directory` owned by
the service account. The provider enforces the finite quota and retention,
stops captures on expiry, and does not resume a capture after restart. A
missing/invalid quota leaves capture unavailable rather than selecting an
unbounded default. Only administrators can request bounded unmasked
subscriber-ID capture through F15, and audit admission precedes provider
start.

Tracing export is disabled unless both OTLP settings are present and valid.
`otlp_authorization_secret_ref` names an environment variable supplied by the
deployment; the resolved authorization value is passed directly to the
asynchronous OTLP/HTTP exporter and is not stored in configuration exports.
The exporter uses a bounded queue and HTTPS only. Missing credentials or
collector failures are diagnostic-only and cannot change Diameter outcomes.

### Authoritative Diameter globals

The ten `global.*` rows above are required JSON members, including an explicit
empty `sctp_listeners` array when SCTP catalogue listeners are unused. JSON
identities and addresses are strings; timers and ports are integers. The
catalogue's `peer_file` source label means the operational `diameter_file`
document. A verified primary, seed or recovery document supplies both these
globals and its peers/routes together. Missing globals, `null`, unknown global
members and obsolete copies in `sys.config` fail startup; there is no fallback
to application-environment values.

Runtime configuration GET/export includes `global`. PUT/POST omission preserves
the current JSON globals; PATCH merges individual members. Explicitly clearing
the object or required members is rejected. Before changing any global, disable
every peer and wait for all transports, connections and admitted requests to
finish. Both current and resulting peers must be disabled. The audited manager
recreates the quiescent OTP Diameter services before publishing a version.
Failures restore the previous services/configuration; uncertain restoration
fails closed. Primary-bound peer identities follow a changed Origin-Host;
unrelated backend/hosted identity changes remain cold. Peer-local addresses and
ports are not silently rewritten. RFC 6733 section 5.3 capabilities are exchanged
again when peers are subsequently enabled.

The service owner and independent configuration enforcer use the effective
shutdown budget. Transitions use the larger old/candidate budget; completion,
compensation and rollback restore the applicable committed budget. Already
established deadlines never reset, including emergency enforcer replacement.
The service child uses `infinity` because its owner enforces bounded teardown.

Existing managed documents without globals need an explicit **offline**
migration under Constitution 8.0.0 VII and **rolling restart**, not checksum
editing or a hot upgrade. Stop the source node first; the command cannot detect
a source running in another VM. Supply a separate strict JSON object containing
just the ten globals (no outer `global` wrapper; duplicate members are rejected).
Use an existing administrator token in an owned mode-0600 single-link regular
file, containing its 43 URL-safe characters with at most one trailing LF.

Run the release's `opendsc-backup migrate-globals --token-file
/protected/admin.token --global-file /protected/globals.json --output
/protected/new-config` with explicit `--bootstrap-file`, `--diameter-file`,
`--config-state-dir` and `--release-root` source paths. Execute it as an explicit
maintenance invocation of the existing **`opendsc.service`**, with its effective
user and native audit journal available, not as the ordinary Diameter service.
A direct shell or differently named unit does not supply the trusted journal
identity. The command starts only the restrictive maintenance authority and
native audit owner; it starts no source Diameter service or request snapshot.

Existing credentials authenticate through the single native management command
path. Durable audit intent precedes output writes; terminal outcome and reserved
sequence continuity are attributable to that same operation. The original native
audit counter intentionally advances, including terminal reservation. Source
bootstrap, Diameter document, verified retained/orphan versions and LKG bytes
remain unchanged; the copied counter includes both audit reservations.
The new private tree contains `sys.config`, `diameter.json` and `state/`, with
only the new configuration version newly encoded. It is never activated.

Existing output directories are rejected. An `.incomplete` marker forbids
activation, but its absence is not proof of audit success: an uncertain outcome
can leave a populated tree. Reconcile native audit before activation or another
attempt; never automatically replay an uncertain operation. Review a confirmed
result before separately activating the new bootstrap. Original configuration
remains available for offline restoration. Older history/LKG without globals
cannot be live rollback/startup sources; successful new-tree startup establishes
its own LKG. Normal retention applies after activation. No administrators are
provisioned, no values are imported from `sys.config`, and no alternate audit
identity or sink is supported.

The Diameter timers above are global. Listener and outbound address families are independent.
Use literal addresses, not DNS names. DiameterIdentity comparisons are
case-insensitive; logs retain configured and received spelling separately.
`incoming_maxlen` limits complete incoming Diameter messages across transports;
oversized messages are discarded by OTP Diameter. Its 4 MiB default is an
operational choice, not a protocol maximum. The service keeps decoded string
AVPs as binaries to avoid excessive copying.
`drain_timeout_ms` controls only the bounded request drain during managed
shutdown. It is read from the release application environment, is not part of
the F10 operational JSON, and requires a restart to change. The online backup
persistence wait is a separate fixed 30-second ceiling and is not configurable.
On Linux, `alarm_history_path` is required by F5 startup. Configure an absolute
file path outside the release, and provision its parent directory for the
OpenDSC effective user with mode `0700` before starting the application. The
history file and its sampler lock are private files in that directory. The
path is validated against the OTP/release roots and Linux mount topology.
The independently supervised sampler user service must already be installed
and running with the settings described in [deployment](deployment.md);
startup fails closed if the history path or service is unavailable. F5 does
not fall back to volatile history. Existing Windows startup disables F5 with a
diagnostic; F10's required behavior when alarm support is unavailable remains
an open acceptance item.

`application_modules` is a cold bootstrap map from numeric Application-Id to
an OTP application alias and dictionary module. S6a, S13, Sh, SLg, and SLh are
supplied by default (Application-Ids 16777251, 16777252, 16777217, 16777255, and
16777255, respectively); the SLg binding uses the reviewed
`opendsc_slg_r19` dictionary. Any additional entry in `sys.config` must use a
distinct alias, for example
`{application_modules, #{424242 => #{alias => test_backend, dictionary => opendsc_backend_test}}}`.
The dictionary module must be available in the release and export
`msg_header/1` and `msg_name/2`; every backend binding must use a mapped
Application-Id and aliases must be unique. For equipment checks, use the
S13 dictionary and Application-Id together; do not map S13 to the S6a
dictionary. SLg uses the existing route and peer-authorization controls for
Application-Id 16777255 and its PLR/LRR command codes 8388620/8388621.
Named destinations must be directly eligible; SLg requests do not fall back
to another destination. Local GMLC/MME backends include 16777255 in their
existing `backends[].applications` binding. Route, authorization, role and
backend-binding policy use the existing peer-file configuration and F10
commit authority. Rejected candidate documents do not partially change the
active snapshot.

## Peer file

The root is a JSON object containing a required `peers` array.
`schema_version` 1 is the current fresh-install format and uses
`diameter_host` and `diameter_realm` for peer identities. Missing or
unsupported versions and obsolete peer fields are rejected, not imported.
The optional sibling `routes` array defaults to `[]`; `default_route` is optional.
Unknown fields, duplicate JSON keys, non-whitespace trailing data, invalid
entries and unresolved references reject the complete document. The optional
`partners`, `roles`, `backends` and `management_users` sections are validated;
TLS fields remain unsupported.
See [the peer example](../config/diameter.json).

Bootstrap settings are cold. Peer definitions and their local endpoints are
warm; routes and the default route are hot. Hosted identities and backend
bindings are cold. Runtime mutation uses the audited F10 command boundary;
direct peer-file edits do not hot-reload the running node. Invalid peer-file
fields reject the complete document.

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
|---|---|---|---|---|---|---|
| schema_version | peer_file | Integer | required | Only schema 1 is supported; unversioned documents are rejected | format metadata | document rejection |
| backends | peer_file | Array of backend bindings | [] | Each binding names one existing backend module, local identity, application IDs and bounded callback/duplicate policy | cold | document rejection |
| backends[].module | peer_file | Module name | required | Resolved only to an existing atom; module must implement `opendsc_backend` | cold | hosted service startup failure |
| backends[].local_identity | peer_file | Diameter identity | required | Must not conflict with a different identity's application ownership | cold | document rejection |
| backends[].applications | peer_file | Application-Id array | required | Nonempty, unique supported application IDs; conflicts reject the candidate | cold | document rejection |
| backends[].answer_timeout_ms | peer_file | Integer (ms) | 1000 | 100 through 5000 | hot | callback timeout |
| backends[].duplicate_handling | peer_file | Boolean | true | Whether middleware requests use the duplicate store | hot | duplicate policy |
| backends[].duplicate_window_ms | peer_file | Integer (ms) | 240000 | 1 through 240000 | hot | answer retention |
| backends[].application_duplicate_detection | peer_file | Boolean | false | Declares backend-level duplicate detection; does not change middleware handling | hot | documentation and policy |
| backends[].alarm_raise_count | peer_file | Positive integer | 5 | 1 through 100000; failure or timeout count that raises the alarm | hot | document rejection |
| backends[].alarm_clear_count | peer_file | Positive integer | 2 | 1 through 99999 and below alarm_raise_count; clear when recent count is lower | hot | document rejection |
| backends[].alarm_window_ms | peer_file | Integer (ms) | 60000 | 1 through 86400000; rolling window for both thresholds | hot | document rejection |
| peers[].id | peer_file | Nonempty string | required | Unique within the file; duplicates and unknown fields reject the complete document | warm | document rejection |
| peers[].diameter_host | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot; duplicate hosts are case-insensitive | warm | document rejection |
| peers[].diameter_realm | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | warm | document rejection |
| peers[].direction | peer_file | Enum | required | inbound or outbound; unknown JSON fields reject the complete document | warm | document rejection |
| peers[].enabled | peer_file | Boolean | true | true enables the peer; false retires outbound attempts and inbound admission; OTP retires active transports | warm | document rejection |
| peers[].cx_transit | peer_file | Boolean | false | Designates a Cx intermediate; does not grant authorization | warm | document rejection |
| peers[].transit_agent | peer_file | Boolean | false | Designates an intermediate Diameter agent; does not grant authorization | warm | document rejection |
| peers[].advertised_applications | peer_file | Array of Application-Ids | optional | Nonempty, unique after normalization; accepts case-insensitive cx, sh, s6a/s6d, s13, decimal strings or numeric IDs for 16777216, 16777217, 16777251 or 16777252 with an application_modules binding; replaces Relay in this peer's CER/CEA | warm | document rejection |
| peers[].s6a_node_type | peer_file | Enum | optional | mme, sgsn, or combined for requests originated by this peer | warm | document rejection |
| peers[].validation_mode | peer_file | Enum | strict | `strict` or `non_strict`; omission defaults to strict; non-strict tolerates only safely decoded S6a/S6d application-validator findings from this peer and emits a payload-free warning | warm | validation disposition |
| peers[].address | peer_file | Literal IP address | required | IPv4 or IPv6 accepted by inet:parse_address/1; exactly one of address or addresses | warm | document rejection |
| peers[].port | peer_file | Integer | required | Outbound only, 1 through 65535; forbidden for inbound peers | warm | document rejection |
| peers[].local_address | peer_file | Literal IP address | required | Required for every peer, inbound or outbound; exactly one of local_address or local_addresses; family must match address | warm | document rejection |
| peers[].local_port | peer_file | Integer | required | Inbound 1 through 65535; outbound 0 through 65535 with 0 selecting an ephemeral port | warm | document rejection |
| peers[].addresses | peer_file | Array of literal IP addresses | none | SCTP only; one or two distinct addresses of one family; exclusive with address; count must equal local_addresses | warm | document rejection |
| peers[].local_addresses | peer_file | Array of literal IP addresses | none | SCTP only; one or two distinct addresses of one family; exclusive with local_address | warm | document rejection |
| peers[].transport | peer_file | Enum | tcp | tcp or sctp | warm | document rejection |
| peers[].bind_device | peer_file | Linux interface or VRF device name | optional | 1 to 15 bytes, no slash or whitespace; binds every socket of the peer to the device | warm | document rejection |
| peers[].sctp_parameters | peer_file | Nonempty string | optional | SCTP peers only; name of a sctp_parameter_sets entry or default; omitted selects the built-in default set | warm | document rejection |
| sctp_parameter_sets | peer_file | Object of named sets | #{} | Names other than default; keys heartbeat_ms 1-3600000, path_max_retrans 1-20, assoc_max_retrans 1-40, rto_initial_ms/rto_min_ms/rto_max_ms 1-3600000 with min <= initial <= max, sack_delay_ms 1-500; omitted keys take the default set | warm | document rejection |
| diameter_timer_sets | peer_file | Object of named timer profiles | optional | Names are bounded profile identifiers; fields are optional tc_ms, tw_ms, capx_timeout_ms and dpa_timeout_ms; unknown fields and invalid values reject the complete document | warm only when referenced by a peer; otherwise configuration-only | document rejection |
| peers[].diameter_timer_set | peer_file | Profile name | optional | Must resolve in diameter_timer_sets; omitted assignment uses all JSON global timer values; omitted profile fields inherit only their corresponding global value | warm | document rejection |

### Peer defaults and local ports

The **Default** column specifies what happens when a field is omitted, not an
example value. `required` means there is no default; `optional` or `none`
means the field may remain absent, with the behavior described below.

- `transport` defaults to `"tcp"` for both inbound and outbound peers.
  SCTP requires an explicit `"transport": "sctp"`; it is not autodetected.
- `local_identity` defaults to the `global.origin_host` (the primary local
  Diameter identity).
- `s6a_node_type` has no default node-type declaration.
- `bind_device` has no default device binding.
- `sctp_parameters`, when omitted for an SCTP peer, selects the built-in
  `default` set. Its seven numeric defaults are listed in
  [SCTP options, defaults and migration](#sctp-options-defaults-and-migration).
  `sctp_parameter_sets` defaults to an empty object, without removing that
  built-in set. TCP peers must omit `sctp_parameters`.
- Remote and local addresses have no defaults: supply `address` and
  `local_address`, or the corresponding SCTP address arrays. Neither address
  form supplies a default for the other.
- A `diameter_timer_sets` profile supplies only the timer fields it declares.
  An omitted `peers[].diameter_timer_set` or omitted profile field inherits
  the corresponding JSON global timer. Unknown fields, invalid values,
  unresolved peer references and removal of a referenced profile reject the
  complete candidate; this profile mechanism adds no timer defaults or ranges.
- Timer-profile changes affecting peers are warm fan-out changes. Transport
  retirement uses old timer intent and replacements use candidate timer intent.
  Profile changes that no configured peer references require no transport
  replacement. Application request deadlines, incoming-DPR closure grace and
  SCTP heartbeat/RTO are separate from these profiles.
- **Inbound local port:** required `local_port` from 1 through 65535.
- **Outbound local/source port:** required `local_port` from 0 through 65535;
  0 requests an OS-selected ephemeral port. Outbound `port` is the remote
  destination port, is required and has no default; inbound peers omit it.

`peers[].validation_mode` defaults to `strict`. In strict mode, S6a/S6d
application-validator findings retain the existing request rejection or
correlated-answer discard behavior. `non_strict` tolerates only safely decoded
application-validator findings with a bounded AVP identifier; it emits
`diameter.validation.tolerated` without AVP values or application payloads.
The mode belongs to the peer that sent the message, including the selected
outbound peer for a correlated answer. Decoder failures, non-application
protocol errors, uncorrelated answers, and admission, screening, routing and
loop-protection checks remain hard failures. A tolerated answer is forwarded
once and is not retried.

Changing the mode is a warm peer-revision change. Apply and rollback use the
existing atomic F10 configuration path, and requests already using a captured
generation retain its peer-mode decision. The persisted schema-1 document and
process state shape require no migration. Because older binaries reject this
field as unknown, upgrade all nodes before applying `non_strict`; upgrade
class: rolling restart.

For a running peer, editing `diameter_file` alone does not apply this setting.
Use the administrator `PUT /v1/peers/{peer_id}` operation or CLI
`peers update <peer-id>` with `{"validation_mode":"non_strict"}`. REST changes
require the current strong `If-Match` version; the CLI uses
`--expected-version` and reads the JSON body from stdin. Confirm the peer's
effective configuration and that the applied version is persisted before
relying on it after a restart. In-flight requests retain the mode from their
captured configuration generation; new requests use the mode after the warm
update succeeds.

`peers[].enabled` is an optional per-peer administrative setting. Omitting it
preserves legacy behavior and normalizes to `true`; it is valid across supported
operational schema versions and does not require a schema-version bump. An
enabled peer follows its configured direction and existing reconnect/admission
policy. Disabling a peer is a warm F10 change: it retires the peer's active
OTP Diameter transport, prevents outbound reconnect attempts and removes that
peer's dedicated inbound transport so it cannot be newly admitted. OTP owns the
existing connection shutdown (including DPR/DPA where applicable); OpenDSC
does not implement a second peer state machine. Re-enabling recreates the
configured transport and resumes normal connection/admission behavior.

The public `opendsc:peers/0` view returns `administrative_state` (`enabled` or
`disabled`) separately from observed `state`. A disabled peer is reported as
disconnected, not as connected/connecting/closing. A connected peer also
reports `negotiated_applications` with the sorted `local` (advertised by
OpenDSC), `remote` (advertised by the peer) and `common` Application-Id lists
from its CER/CEA exchange (RFC 6733 section 5.3); Relay (4294967295) on one
side makes `common` equal to the other side's list. The same field appears in
REST `GET /v1/peers/status` and CLI `peers list`. Peer configuration writes,
including this flag, require a current F10 version and administrator authority
through the management operation. No direct service or peer-FSM command is an
alternative configuration path.

`peers[].cx_transit` is an optional peer designation that defaults to `false`
in current and older documents. Setting it to `true` only permits the peer to
be considered as a Cx RTR/PPR intermediate when an onward route to the
unchanged Destination-Host exists. Current peer admission and partner
authorization are checked independently for every attempt. The designation is
a warm F10 change with a new peer revision; rollback publishes the prior
complete generation as a new version. Apply and rollback use the audited
management configuration path, not a direct peer/service command.

`peers[].transit_agent` is a generic intermediate-agent designation, defaulting
to `false`. For Sh PNR, an authorized designated peer may be selected only from
an applicable route; the original Destination-Host is preserved. The flag
does not grant admission or partner authorization and does not change the
Cx-only meaning of `cx_transit`. Changing it is a warm, revision-retiring F10
update. Upgrade class: rolling restart; remove the flag before downgrading to a
version that does not recognize it.

`peers[].advertised_applications` makes OpenDSC act as a proxy towards that
peer for the listed applications (RFC 6733 sections 2.4 and 5.3). Its CER/CEA
carry the listed Auth-Application-Ids instead of the Relay Application-Id 4294967295, so
the peer negotiates only those applications; OTP answers other applications
with 3007. Only Cx 16777216, Sh 16777217, S6a/S6d 16777251 and S13/S13'
16777252 are accepted, without duplicates, and each needs an
`application_modules` binding (Cx requires an explicit one). The list accepts
case-insensitive aliases (`cx`, `sh`, `s6a`/`s6d`, `s13`), decimal numeric
strings and legacy numeric IDs; aliases and numeric forms normalize to integer
IDs before duplicate checks. `relay`/`4294967295` is not valid inside this
application-specific list: Relay remains the separate default capability when
`advertised_applications` is absent. An unbound
Application-Id fails startup or the warm apply instead of being dropped.
Omitting the field keeps the Relay advertisement. Changing it is a warm F10
peer change that recreates the peer's transport; the new set applies at the
next capabilities exchange. Upgrade class: rolling restart; remove the field
before downgrading to a version that does not recognize it.

Peer IDs are exact and unique; Diameter host duplicates are case-insensitive.
Shared remote IP addresses are allowed, but inbound peers require exclusive
local endpoints. Overlapping inbound binds, including wildcard overlaps, reject
the candidate. Different transports may share a numeric port. There is no
listener assignment or legacy endpoint import.

The pure `opendsc_config` decode/read functions accept JSON and binary-key
objects through the same schema. Diagnostics carry bounded field/index/reason
codes, not paths, raw entries or values. Stored history and last-known-good
documents require valid version and digest metadata; fallback never rewrites
the damaged primary.

An invalid primary or unavailable SCTP capability can fall back to a validated
last-known-good copy; neither usable source causes startup failure, not empty
peers. Invalid bootstrap or occupied listeners also fail; asynchronous
transport registration alone is not listener readiness. A bind failure after
source selection does not yet retry last-known-good.

Source selection does not yet probe SCTP availability. If the primary needs
unavailable SCTP, service startup fails without trying a TCP-only last-known-
good copy. This recovery limitation remains open.

## Routing rules (F3 and F6)

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
|---|---|---|---|---|---|---|
| routes | peer_file | Array | [] | Optional array; non-array fails whole-file validation | hot | document rejection |
| routes[].realm | peer_file | Diameter identity | required | Case-insensitive realm key; same Application-Id may have distinct ordered match expressions | hot | document rejection |
| routes[].id | peer_file | Nonempty UTF-8 string | optional | Unique, at most 4096 bytes, without NUL; legacy routes may omit it | hot | document rejection |
| routes[].peer_id | peer_file | Nonempty string | optional | Legacy alternative to peers; exact id of a retained valid peer | hot | document rejection |
| routes[].application_id | peer_file | Unsigned integer or wildcard | any | Omitted means any; otherwise 0 through 4294967295 | hot | document rejection |
| routes[].action | peer_file | Enum | relay | Relay only | hot | document rejection |
| routes[].peers | peer_file | Array of candidates | required with peer id alternative | Nonempty; at most four named-route candidates; unique exact retained peer IDs | hot | document rejection |
| routes[].peers[].priority | peer_file | Integer | 1 | 0 through 65535; higher priority wins | hot | document rejection |
| routes[].peers[].weight | peer_file | Integer | 1 | 1 through 1000 | hot | document rejection |
| routes[].timeout_ms | peer_file | Integer (ms) | 1000 | 100 through 5000 per peer attempt | hot | document rejection |
| routes[].failover | peer_file | Object | #{on_timeout => false,result_codes => []} | Distinct base Result-Codes 3000 through 5999; connection failures always permit retry | hot | document rejection |
| routes[].match | peer_file | AVP expression | optional | Exact Application-Id required; 32 nodes, depth 8, path 8; dictionary resolution is deferred to routing | hot | document rejection |
| default_route | peer_file | Route object | optional | Same peer, timeout and failover rules; uncapped candidate count; AVP match forbidden | hot | document rejection |

Peers are validated before routes, regardless of textual key order. An invalid
route object, missing/unknown field, invalid realm/id, reference to an
absent peer, or duplicate expression for a canonical `{realm, application_id}`
key rejects the complete document. Realm matching is case-insensitive. An omitted `application_id`
matches any application; an explicit value is an unsigned 32-bit integer.
Distinct AVP expressions may share a key and are evaluated in file order.
The first matching rule wins; an unconditional catch-all for that key must
come last. An exact-key expression miss can proceed to wildcard/default
routes, but a matched route without an eligible peer returns 3002 rather than
trying a later rule or lower tier. Multiple realms may reference one retained
peer, inbound or outbound. No route is
inferred from a peer's realm. `routes` with any non-array value fails whole-file
validation, including through the compatibility peer-only decoder/reader.

F6 accepts only the `relay` action. A route may use the legacy `peer_id` field
or a nonempty `peers` array, but not both. A named route has at most four
distinct candidates. Each peer entry requires a retained
`peer_id`; `priority` defaults to 1 and is bounded to 0..65535, while `weight`
defaults to 1 and is bounded to 1..1000. Higher priority wins; equal-priority
peers share traffic in proportion to weight. The optional top-level
`default_route` uses the same action and peer-list syntax, without the
named-route candidate-count cap, and is used only when
no realm/Application-Id route matches. A malformed default route rejects the
complete document; numbered route diagnostics use one-based indexes.

`timeout_ms` is an integer per-peer-attempt timeout, default 1000 ms, range
100..5000 ms, for both legacy and pool routes. It replaces F3's 5000 ms default.
There is no total request deadline; total elapsed time can grow with the number
of attempts. A direct-host attempt uses the first matching realm route's
timeout, else the default route's timeout, else 1000 ms.

The optional `failover` object accepts only `on_timeout` (boolean, default
`false`) and `result_codes` (distinct exact integers in 3000..5999, default
`[]`, no new list-length cap). Connection failure always permits retry.
Timeout retries are opt-in. Result-Code retries require an error answer's
E bit and an exact listed base Result-Code, not Experimental-Result or a
vendor-specific lookalike. Each distinct peer is attempted at most once;
alternates set T. Retry selection rechecks eligibility, priority and weight
within the matched pool. Non-trigger answers stop retry unchanged; exhaustion
preserves the first triggering error answer for an initial Result-Code trigger,
otherwise returns 3002. Direct-host timeout/Result-Code retries are disabled;
a direct connection failure may enter a matching route/default pool, whose
policy then governs attempts.

### AVP expressions

Only named routes with an explicit Application-Id may contain `match`.
The default route cannot contain `match`, realm or Application-Id selectors.
An expression is either a nonempty `all`/`any` array of expressions, or a
predicate with `path`, `operator`, an operator-specific `value`, and optional
boolean `ignore_case` (default `false`, textual/byte comparisons only).
There is no `not`. A tree has at most 32 nodes and depth 8; each path is a
nonempty array of at most eight dictionary names or numeric
`{"vendor_id": 0, "code": 1}` selectors, mixed as needed for grouped children.

Names resolve case-insensitively in the request application's dictionary.
Ambiguous names require numeric disambiguation. Values must match the decoded
dictionary type; enumerated literals accept numeric codes or case-insensitive
dictionary names. Repeated occurrences use any-occurrence semantics. Grouped
AVPs allow child traversal and `exists`/`absent`, not scalar comparison.
Missing or undecodable values do not match (except explicit `absent` for a
missing path); matching never rewrites packet AVPs.

| Operator | Value and behavior |
| --- | --- |
| `equals` | One type-compatible scalar |
| `in` | Nonempty list of type-compatible scalars |
| `range` | Inclusive numeric `{"min": 1, "max": 10}` bounds |
| `prefix`, `suffix` | Text/bytes; case-sensitive unless `ignore_case` is true |
| `regex` | Erlang `re` pattern, compiled at startup, at most 256 bytes |
| `exists`, `absent` | No `value`; test path presence/absence |

Regex evaluation bounds input to 4096 bytes, `match_limit` to 100000 and
`match_limit_recursion` to 1000 per predicate. Oversize values and runtime
match-limit results are non-matches with bounded diagnostics. No implicit
Unicode normalization is applied. Unsupported dictionaries/selectors/types
or invalid literals/regexes invalidate the complete candidate. F6 adds no production
3GPP dictionaries; tests inject a synthetic application dictionary. Deploy
AVP rules only for an Application-Id whose dictionary is supplied by the
service. Never place subscriber data in examples or log predicate literals.

### Example

<!-- example: illustrative; reason: synthetic startup route shape; does not replace the inbound-only shipped peer file -->
```json
{
  "schema_version": 1,
  "peers": [
    {"id": "test-hss", "diameter_host": "hss.example.net",
     "diameter_realm": "example.net", "direction": "outbound",
     "address": "127.0.0.1", "local_address": "127.0.0.1", "local_port": 0, "port": 13869},
    {"id": "test-hss-backup", "diameter_host": "hss-backup.example.net",
     "diameter_realm": "example.net", "direction": "outbound",
     "address": "127.0.0.1", "local_address": "127.0.0.1", "local_port": 0, "port": 13870}
  ],
  "roles": [],
  "partners": [],
  "backends": [],
  "routes": [{
    "realm": "home.example.net",
    "application_id": 16777251,
    "action": "relay",
    "timeout_ms": 1000,
    "failover": {"on_timeout": true, "result_codes": [3002]},
    "peers": [
      {"peer_id": "test-hss", "priority": 10, "weight": 3},
      {"peer_id": "test-hss-backup", "priority": 5, "weight": 1}
    ]
  }],
  "default_route": {
    "action": "relay",
    "timeout_ms": 1000,
    "failover": {"on_timeout": false, "result_codes": []},
    "peers": [{"peer_id": "test-hss", "priority": 1, "weight": 1}]
  }
}
```

Invalid routes reject the entire candidate with bounded field/index/reason
diagnostics; the strict manager does not retain a partially valid source.
Startup selects a coherent primary, seed or last-known-good document.
Editing the external seed does not change running service state or override
an existing managed primary. The shipped peer example has an empty
`management_users` array and therefore starts read-only; provision an
administrator before expecting runtime mutations. See the
[routing reference](operations/routing.md) for Destination-Host precedence,
eligibility, weighted selection and failover.

## Topology hiding (F14)

Topology hiding is selected per partner, S6a/S6d Application-Id, and
ingress/egress direction. Policy is published as part of a schema-5 F10
snapshot. An absent or disabled policy leaves the corresponding message
unchanged.

The old-key and mapping retention is finite and must be 1–3650 days and
strictly longer than each enabled partner's declared maximum host-name
retention. Pseudonym key files are bootstrap-referenced; each file contains
exactly 32 bytes, uses mode `0600`, and resides below a directory restricted
to mode `0700`. Set the bootstrap `pseudonym_active_key_id` to the DNS-safe
identifier for the active key; it is unset by default, and startup fails if
any topology-hiding direction is enabled without an available active key.
The optional `pseudonym_key_files` map binds retained IDs to protected paths,
must include the active ID, and is limited to 11 entries. The active entry
must match `pseudonym_key_file`; omitting the map preserves legacy single-key
configuration. Key bytes are never written to operational JSON or logs.

Rotation activates a new 32-byte key atomically. Existing mappings remain
stable and old keys remain retained while an unexpired mapping references
them. Backup and restore publish mapping records and referenced key files
together. If every key copy or mapping copy is unavailable, pseudonym
resolution fails visibly and no unverified destination is forwarded.

The resolution-failure alarm defaults to five failures in 60 seconds and
clears below two failures. Operators may configure finite positive thresholds
with `clear_count < raise_count`.

The policy is managed through F10 by the authenticated REST API
`GET/PUT /v1/policies/topology-hiding` and the HTTPS CLI commands
`topology show` and `topology replace`. Replacement accepts the complete
`topology_hiding` object as bounded JSON input, requires the current
configuration version, and is administrator-only and audited. Key-file paths
and key material remain bootstrap-managed and are not exposed by these
operational configuration endpoints.

## Core runtime configuration API

The local `opendsc_config` manager is the sole mutation authority. Its
authenticated, audited `command/2` path supports schema-1 apply, update and
rollback; actorless mutation calls and the legacy
`provision_administrator/2` entry point return `audit_unavailable`. Caller-
supplied actor maps are not authorization. F15 exposes selected versioned
mutations, including administrator peer updates, through its audited REST/CLI
boundary; these are adapters to the F10 authority, not alternate writers.
Complete-document apply remains a local core API and is not exposed as an
arbitrary HTTP/CLI operation. It takes a positive expected active version and
a JSON binary or equivalent binary-key JSON map; it is not a patch.

Route changes are hot; peer-local endpoint changes are warm. Bootstrap changes
require restart. Requests pin one committed snapshot and peer-definition
revisions across retries; candidate resources cannot authorize application
traffic before commit. SCTP endpoints require a supported OTP build and Linux
kernel SCTP; bind actual configured local addresses and verify them at the
socket, not only in the accepted document.

A successful command returns a correlated result containing
`{ok, #{outcome => applied, version => V, persisted => Boolean}}`.
An applied-but-not-persisted result means running state changed: inspect
`status/0` rather than retrying blindly. The manager retries the latest pending
primary/history publication and keeps captured startup recovery promotion as
a separate obligation. Known compensated warm failure reports `rolled_back`;
uncertain effects or failed restoration fence traffic and stop the node. A
caller timeout does not cancel an executing change. Focused endpoint, rollback,
and stale-retry regressions pass; full F10 acceptance is still incomplete.

`snapshot/0` returns `{ok, Snapshot}` for the committed immutable snapshot.
`status/0` returns `{ok, Status}` with active and persisted versions, source,
phase/outcome and pending obligations. Its `pending` list distinguishes
`history`, `primary`, `cleanup` and `last_known_good`; `pending_reasons`
maps these to bounded codes, including `durability_unknown` when a rename or
cleanup cannot be confirmed durable. `blocked_by_history` means the primary
is waiting for required history; `storage_failed` reports another storage
failure. `reason_unavailable` can describe an obligation retained across an
upgrade from a manager without reason tracking. Cleanup includes failed
removal or directory sync of reserved temporary files, including files
rediscovered on restart; unexpected replacements are not deleted. It can
remain alongside a newer pending publication. No path or filesystem error
is included in these reasons.

`persisted_version` and `config.persisted` describe acknowledged primary,
history and retention publication; independent recovery or temporary cleanup
can still be pending. Startup syncs the protected directories before treating
loaded managed files as durable; unconfirmed syncs remain pending. A valid
primary also resumes cleanup of obsolete older history files. Fallback cleanup
does not rewrite the primary or prune its history.

Snapshot and status return `not_ready` before boot commit; history, export and
mutations return `not_ready` until startup confirmation. `history/0` returns
`{ok, History}` containing the newest N applied version summaries and
independent last-known-good availability; N defaults to 10. `export(Version)`
returns `{ok, JsonBinary}` for available canonical configuration contents,
without live state.

`rollback(ExpectedVersion, TargetVersion)` verifies available retained or
last-known-good contents and runs ordinary validation, warm actions and
persistence as a new version. Success includes `rollback_source`; it does not
revive old sockets or in-flight work. Pending retained contents are available
while the manager owns them, but unpersisted state is not guaranteed after
restart. Missing or invalid targets reject without changing active state.
Fallback startup leaves primary bytes untouched; only an explicit persisted
apply/rollback or later valid-primary startup clears the recovery condition.

See the [normative API contract](https://github.com/bertuola/OpenDSC/blob/main/specs/010-runtime-configuration/contracts/configuration-api.md)
for required acceptance assertions and result/privacy rules. Implementation
evidence is not a full F10 deployment claim.

## Admission and capabilities

Inbound CER Origin-Host, Origin-Realm and **actual TCP source IP** must jointly
match one inbound entry. CER Host-IP-Address does not authorize a connection.
After checking complete inbound matches, rejection precedence is:

1. Complete outbound match: `wrong_direction`.
2. Any configured actual source address: `identity_mismatch`.
3. Otherwise: `unknown_address`.

These failures receive CEA 3010 and closure. A duplicate live inbound connection
closes without CEA and leaves the original usable. Outbound CEA identities must
match the configured peer. The F1 base callbacks still reject application
requests; the F3 relay path forwards proxyable requests through an exact realm
route only when the target is admitted, watchdog-usable, application-eligible,
and neither ingress nor visited.
P-cleared requests receive 3002. Mandatory protocol validation errors retain
their RFC result (for example invalid R+E flags: 3008; unsupported version: 5011),
as explicitly confirmed during T057 implementation. These emit `diameter.request.invalid`
with header/context, actual result and `protocol_validation_failed`; ordinary 3002
base-path rejections emit `diameter.request.rejected`.

The minimum relay envelope requires Origin-Host, Origin-Realm and
Destination-Realm; missing mandatory identities give 5005, duplicate singleton
routing AVPs 5009 and invalid identities 5004. An own Route-Record loop gives
3005 before unknown realm lookup (3003). Local Destination-Host, unusable/
ineligible/source/visited target and initial connection/timeout exhaustion
give 3002. F6's per-attempt timeout defaults to 1000 ms, including legacy
routes. Alternates follow the matched pool's connection/opt-in timeout/error
policy described above. Non-trigger target answers remain unchanged; initial
Result-Code exhaustion preserves its first triggering error answer.
Generated errors preserve Session-Id, ordered Proxy-Info and required
Failed-AVP, with the original incoming identifiers.

By default CER/CEA advertise only Relay Auth-Application-Id 4294967295
(RFC 6733 section 2.4). A peer with `advertised_applications` instead
advertises exactly that proxy list, plus applications of backends hosted on its
local identity; backend identities advertise their bound applications. All
CER/CEA carry the configured local identity/Vendor-Id, Supported-Vendor-Id 10415, Product-Name OpenDSC and the
connection's actual local IP. Firmware-Revision and Origin-State-Id are absent.

## Timers and stop

The capabilities deadline runs from inbound connection notification or outbound
CER transmission. OTP owns protocol timers and watchdog recovery counters.
`diameter.peer.capx_timeout` includes `direction` (`inbound` for CER wait,
`outbound` for CEA wait), `deadline_ms` and full known endpoint/context fields.
Tw is independently jittered by +/-2000ms at each rearm. Tc governs initial
failures and watchdog termination, including received DPR with causes 0/1/2;
an established outbound connection recovering inside a surviving watchdog uses Tw.
OTP may apply a 1000ms rapid-restart guard to subsecond Tc.

Retry events identify `tc`/`tw`, exact/bounded timing and lower/upper delay bounds.
They do not claim to observe OTP's selected jitter or timer-rearm timestamp:
`scheduling_anchor` is null and `observed_at_ms` is the registry's monotonic
observation time. Delay bounds describe the OTP timer duration, not a countdown
from log publication. Wire tests measure from physical closure independently;
delaying registry observation must not relabel the publication time as a timer anchor.

Incoming DPR is answered with DPA. OTP's separate default 5000ms incoming-DPR
closure grace is not the configured outgoing DPA deadline.
Outgoing timeout classification waits for both owner and TCP-process termination,
joining the TCP process's prior synchronous observations. A late matching DPA cannot
be misreported as timeout; a DPA with nonmatching identifiers does not complete it.

`opendsc:stop().` gates new admissions/attempts and signals all Open peers with DPR
cause 2 concurrently. Non-Open connections close without a fabricated DPR event.
Each outgoing DPA timer is independent. The shared inner monotonic stop budget is
`1000ms signaling + dpa_timeout_ms + 1000ms terminal-event join`; call and child
budgets add 1000ms outer teardown allowance. Repeated stop does not renew the
deadline. Physical monitors and the subscribed service-stop boundary are joined;
direct/failure worker waits continue processing subscription events. Terminal
observations are submitted to the logger before successful
teardown; logger output-device flushing is not a durability guarantee.
Budget/worker/join failures are explicit errors, not graceful-stop success. Failure
cleanup closes owned sockets and peer FSMs, removes Diameter's retained transport
configuration, and joins terminal observations within the remaining outer allowance;
cleanup timeout/failure has its own explicit integration event. Reserve 100ms of the
outer allowance for replying to callers. A repeated failed stop returns the failure,
not a fabricated successful graceful stop.
Since bounded cleanup can expire or the service process can crash, startup stops the
old owned Diameter service and removes retained transport configuration before creating
the new service. The completed public stop is its old-service terminal fence. Errors
fail startup explicitly, and restart does not revive stale additional listeners.
Diameter also uses its documented monitor option for the owning OpenDSC service process.
Shared OTP dependencies are not stopped by OpenDSC.
Accepted/recovering attempts retain sanitized endpoint context until required terminal
subscription observations join, then evict on a 1000ms cycle. Physical-first event
arrival cannot fabricate an initial-Tc retry for established recovery; final down/retry
publication and repeated up/watchdog observations are deduplicated per connection.
Logical peer-down at suspect is not a terminal fence; final owner-keyed watchdog-down
is. Initial failed exchanges use closed events for matching dead, non-admitted owners.
Delayed terminal context, failed-exchange cleanup and fresh reaccept are tested without
replacing live/new ownership or retaining raw packets.

## Logging and runtime compatibility

See the [event catalogue](operations/log-events.md) for the nested JSON schema,
field paths, sensitivity classes, triggers and levels. Events include known
configured/claimed identities, provenance, observed endpoints and explicit nulls
for unavailable context. `ts` is UTC RFC 3339 with six fractional digits.
Arbitrary application AVPs, raw runtime reports, packet bytes and socket handles
are not serialized.
Once a socket is acquired, its actual local/remote addresses and ports override
configured defaults and wildcard binds in log context, regardless of registration
order. Configured and exchanged identities retain their separate provenance.

F3 routing context adds the configured target id, incoming hop/End-to-End ids,
numeric command/application, validated message Origin-Host/Destination-Realm
and lowercase SHA-256 Session-Id hash. Missing/malformed identities are null.
`diameter.routing.forwarded` is debug send intent (filtered by default info
logging); it may precede a late warning rejection and never guarantees delivery.
Telemetry 1.4.2 exposes only count, configured peer id and bounded
`s6a|other` / `ulr|air|other` categories. No exporter, raw Session-Id, packet
or application payload is emitted; see [monitoring](operations/monitoring.md).

IMSI, MSISDN, IPv4 and IPv6 values are partially masked; missing or invalid
private prefix metadata omits the value. Authentication and subscriber-profile
data are never logged. F3 Session-Id correlation remains SHA-256 only; raw
Session-Id and application payloads are never emitted. There is no unmasked
logging mode. OpenDSC sends one JSON object per line to stdout for host journald
collection. Retention is controlled by the host's journald policy; the
application adds no rotating-file handler, archive, deletion timer, or
retention-duration setting. OTP runtime report content is classified safely,
not dumped verbatim. The application installs and restores its logger formatter
and safety filter during its lifecycle callbacks.

**Exact OTP 29.1.2 is required**, including Diameter 2.7.2. The adapter relies on
the source-visible, non-public FIRST `{module, opendsc_socket}` diameter_tcp option.
All socket operations delegate to gen_tcp/inet with original ownership and framing.
Do not upgrade the OTP patch without rerunning compatibility and acceptance tests.
The remaining release gates and measured evidence are in
[the validation guide](https://github.com/bertuola/OpenDSC/blob/main/specs/001-peer-connectivity/quickstart.md).

## SCTP options, defaults and migration

SCTP uses OTP `diameter_sctp` for the association, framing, capabilities,
watchdog and transaction timers (RFC 6733 section 2.1). OpenDSC explicitly sets
the following per-peer values; omitted named-set keys inherit `default`.

| JSON parameter | Default | Tested `tuned` example | Allowed values | OTP option field |
|---|---|---|---|---|
| heartbeat_ms | 30000 | 1000 | 1-3600000 ms | sctp_peer_addr_params.hbinterval |
| path_max_retrans | 5 | 3 | 1-20 | sctp_peer_addr_params.pathmaxrxt |
| assoc_max_retrans | 5 | 3 | 1-40 | sctp_associnfo.asocmaxrxt |
| rto_initial_ms | 3000 | 500 | 1-3600000 ms | sctp_rtoinfo.initial |
| rto_min_ms | 1000 | 100 | 1-3600000 ms | sctp_rtoinfo.min |
| rto_max_ms | 60000 | 1000 | 1-3600000 ms | sctp_rtoinfo.max |
| sack_delay_ms | 200 | 100 | 1-500 ms | sctp_peer_addr_params.sackdelay |

RTO values must satisfy min <= initial <= max. The defaults follow the
RFC 9260 recommended profile (section 16) except association retransmissions: the project
uses 5 rather than 10 so the built-in set remains consistent for a single
path as well as two paths. If association retransmissions exceed path
retransmissions times the configured path count, startup continues with a
warning event and `sctp_parameters_inconsistent` processing-error alarm.
Changing the set or path count reevaluates that condition.

SCTP sockets explicitly enable `hb_enable` and `sackdelay_enable`, applying
path parameters through the wildcard address `{{0,0,0,0},0}` before connect
or listen. Accepted associations inherit their listener's peer-selected
values. `parameter_values_readback` in `opendsc_sctp_SUITE` verifies all seven
kernel values and event metadata for both directions with the default and
the `tuned` example above. Kernels can clamp options; validation bounds alone
are not evidence of applied values.

| Other explicit transport option | Fixed behavior |
|---|---|
| unordered | true; packet loss does not impose ordered-stream delivery on later messages |
| sender / packet | false / raw; retain the received association ID and restore Diameter stream metadata before delegating to OTP |
| ip / inet or inet6 | Every configured local address and its common address family |
| raddr / rport | Every configured remote address and the outbound peer port |
| port | Configured inbound listener port; outbound source port remains ephemeral |
| bind_to_device | Peer/listener device, when configured; no device option when absent |

Stream counts and stream selection are not configurable in OpenDSC.
Negotiation uses the pinned OTP/kernel defaults; OpenDSC does not force a
fixed negotiated count or replace OTP's stream handling. SACK frequency is
not exposed because OTP provides no per-association option for it.

Path observation polls association-specific kernel state every second.
Flaps shorter than the interval can be missed. The two-second event/alarm
bound starts when the kernel reports inactive/active, not at the physical
fault or repair; heartbeat, RTO and retransmission limits govern the separate
physical-to-kernel delay. The default 30-second heartbeat does not promise
two-second physical outage detection. Path alarms bypass startup grace and
debounce, are reasserted after alarm-store restart, and clear on path recovery
or association closure. See [ADR-0009](adr/0009-f8-sctp-transport.md).

Device binding is Linux-only; unsupported platforms reject bound peer and
listener settings explicitly, while unbound TCP remains supported. Linux
before 5.7 requires `CAP_NET_RAW` for `SO_BINDTODEVICE`; later kernels and
host policy can still impose restrictions. Network-namespace/VRF setup
requires root or the appropriate administrative capabilities. Do not make
BEAM setuid or weaken system-wide permissions to run the tests.

The security minimum within the OTP 29 line is 29.0.2 for the SCTP
ERROR/ABORT parsing fix (CVE-2026-49759); this project still requires **exact
OTP 29.1.2**, rebar3 3.28.0, an SCTP-enabled build and Linux SCTP support.
The minimum is not permission to relax the exact toolchain pin.

F10 requires an explicit local address and port for every peer. TCP uses
scalar addresses; SCTP may use either scalars or equal-length one/two-address
arrays, never both forms for one side. Invalid entries reject the entire
document; the old skip-invalid-entry policy is not a migration fallback.

## Policy foundation (F12, incomplete)

The optional `roles` and `partners` arrays default to empty in the current
schema. Obsolete development formats are not migrated.
Bootstrap settings, including `incoming_maxlen`, remain separate from this
operational JSON.

A role entry has `realm`, `application_id`, and `role`
(`relay` or `proxy`). Realm/application keys are unique after case-insensitive
Diameter identity normalization. Proxy is currently accepted only for S6a/S6d
Application-Id 16777251; an absent mapping defaults to relay.

A partner entry has a unique `id`, `peer_ids`, separate
`inbound_origin_realms` and `outbound_destination_realms`, `applications`,
`commands`, `on_reject`, and `remove_avps`. A configured peer may belong to
only one partner. Realm matching is exact and case-insensitive; application
identities are unsigned 32-bit and command codes are unsigned 24-bit. Empty
realm scopes always grant no permission. The optional `screening_mode` is
`enforce` or `allow_all`. Explicit `enforce` checks all four lists, including
when realm scopes are symmetric. `allow_all` requires both realm scopes to
be nonempty and bypasses only application and command lists. If the mode is
omitted, equal nonempty realm sets infer allow-all; otherwise all four lists
are enforced. Unknown modes or an empty explicit allow-all realm scope reject
the entire candidate. `on_reject` is `{"action":"discard"}` or
`{"action":"answer","result_code":N}`; the decoder currently bounds N to
3xxx or 5xxx, but that syntactic check does not resolve standards-valid answer
semantics. The only currently supported removal is the root-level DRMP AVP
(vendor ID 0, code 301) for an allowlisted S6a/S6d request command. Its
command grammar marks it optional; nested paths and other AVPs are rejected.
Removing DRMP deliberately removes explicit message-priority signaling.

With empty `partners`, the configured topology supplies a default only when
the origin realms of enabled inbound peers equal the explicit-route realms
having an enabled configured target, and both sets are nonempty. Route targets
can use either connection direction: inbound/outbound identifies who initiates
the connection, not request flow. Matching is exact and case-insensitive.
Any `default_route` disables this inference. Disabled/missing targets cannot
establish destination scope. Nonempty partners disable the global default and
unassociated peers deny. The default does not bypass admission, capabilities,
message validation, route selection, loop prevention or retry reauthorization.

Application IDs and command codes accept numbers, decimal strings and
case-insensitive registered names, bounded to 1024 bytes. `ULR` and `ulr`
both resolve to 316. Application fields in routes, roles, peer advertisements,
partners, backends and removal rules accept names. Peer advertisement lists
also retain their legacy standard application aliases. A named command in
`commands` must resolve uniquely among the partner's applications and remains
application-scoped. Explicit scope objects, such as
`{"application_id":"s6a","command_code":"ULR"}`, disambiguate names.
Unknown names, ambiguous scopes and duplicate resolved permissions reject.
Native exports and CLI/REST reads present registered aliases and canonical
request names in scoped objects. Internal snapshots, history and backups use
numeric identities. Unknown numeric IDs and legacy unscoped numeric command
permissions stay numeric on round-trip, preserving their original scope.
An ID whose registered aliases collide case-insensitively is also presented
numerically; ambiguous name input is rejected.

**Upgrade class: rolling restart.** The durable schema remains 1; omitted
`validation_mode` compiles to `strict` and is explicit in canonical exports.
Complete core deployment before publishing new `screening_mode`,
`validation_mode` fields or scoped command objects, which older cores reject.
No gen_server/ETS state shape is changed, and no live conversion of in-flight
compiled policies is promised. Restrictive symmetric deployments must stage
explicit `enforce` with the new core's startup configuration; do not apply
that field to a still-running older core.

The request path consumes the captured policy generation for ingress and
egress screening, selects relay or proxy behavior independently of routing,
and applies only the proven DRMP removal profile in proxy mode. The optional
per-peer `validation_mode` is implemented: omitted or `strict` rejects
S6a/S6d application-validator failures; `non_strict` logs and permits safely
decoded validator findings from that peer to continue. It never bypasses
decoding, answer correlation, admission, partner screening, route eligibility
or loop protection. This is an interoperability exception, not a conformance
claim. The F12 feature remains incomplete: conditional AVP semantics, full
enum domains, broader removal proofs and full local acceptance are still open
gates. Independent stack interoperability is optional.

An optional peer `s6a_node_type` may be `mme`, `sgsn`, or `combined`.
Only set it for the configured peer itself: OpenDSC uses it when the admitted
peer's Origin-Host matches the request's Origin-Host, and does not apply it to
requests relayed from another origin. Each partner can instead supply an
`origin_node_types` array of objects with `origin_host` and `node_type`
(`mme`, `sgsn`, or `combined`). Hosts are matched exactly, case-insensitively,
within the admitted peer's partner policy; duplicates and conflicts with a
direct peer's configured node type are rejected. This mapping does not
authenticate the Origin-Host or grant authorization. Unmapped origins do not
receive node-type dependent AIR, ULR or PUR validation. Immediate-use
conditions remain unvalidated because sender intent cannot be inferred.

## Management credential authority (F15, incomplete)

F10 owns management identities, authorization roles and token digests.
This foundation does not enable a management listener: TLS, HTTP authorization
and synchronized audit remain separate required startup gates.

| Parameter | Source | Type/default | Validation | Change class |
|---|---|---|---|---|
| management_users | Operational schema 1 | Optional array; default empty | Unique user IDs; nonempty authority retains an enabled administrator with an active token | hot |
| user_id | Each user | UTF-8 string | 1-128 bytes, no ASCII control characters | hot |
| role | Each user | Required enum | viewer, operator, administrator; unrelated to Diameter relay/proxy roles | hot |
| enabled | Each user | Required boolean | Disabled users cannot authenticate or authorize cached identities | hot |
| tokens | Each user | Required array | Globally unique token IDs and digests; each token has exactly one owner | hot |
| token_id | Each token | UTF-8 string | 1-128 bytes, no ASCII control characters; generated IDs are random | hot |
| token_digest | Each token | Required string | Lowercase, 64-character SHA-256 digest; no raw credential is persisted | hot |
| created_at, revoked_at | Each token | Unix seconds; revocation optional | Nonnegative integers; revocation cannot predate creation; a revoked token cannot authenticate | hot |

The current fresh-install format is schema 1. Unsupported or obsolete
development formats are rejected, not migrated. A nonempty credential authority
must retain an enabled administrator with an unrevoked token; an empty
authority is valid but read-only.

Provision the first administrator in the protected initial seed before
starting the node. Generate 32 cryptographically random bytes offline, encode
them as unpadded URL-safe base64, and store the encoded token in a newly
created, service-account-owned mode-0600 file. Compute lowercase SHA-256 over
the encoded token bytes and put only that digest in the seed's `token_digest`.
The seed's `management_users` entry requires `user_id`, `role`
(`administrator`), `enabled` (`true`) and `tokens`; each token requires a
unique `token_id`, `token_digest` and Unix-second `created_at`. Protect the
seed as described above. Use an offline program that writes the token directly
to its protected file; do not print it or put it in command arguments, shell
history, logs or source control. No default credential exists.

This procedure is for initial installation, not an upgrade or credential
reset. Existing managed primary/history/LKG state is never silently replaced
from the seed; unsupported earlier development formats are rejected rather
than migrated. Back up the credential file separately from configuration
artifacts and restrict it to the service account.

The native audited command path is required for subsequent apply, update and
rollback. Runtime credential-change commands and management mutation adapters
are not yet complete. `opendsc_config:provision_administrator/2` and actorless
manager calls remain blocked with `audit_unavailable`; an actor map or direct
manager call is not authorization. The management listener is a separate TLS
deployment setting and is not enabled by the Erlang core.

`authenticate/1` returns the authenticated user ID, token ID and role, never
the digest. `management_users/0` returns versioned user identities, roles and
enabled states without token records. Exports and public snapshots are
redacted views, not complete replacement candidates.

Encrypted F11 backups preserve private authority, including digests, roles and
revocations, but not raw tokens. Store token files separately and protect
backup keys. An offline restore can revive revoked credentials and roles;
review and rotate affected credentials once audited mutations are available.
Do not use a backup with empty authority as an online way to clear users.

### F15 cold management listener bootstrap

The separately built `opendsc_management` application defaults to `enabled:
false`. Its `Bootstrap` validator accepts only the settings below; unknown
or duplicate keys, invalid types/ranges and inconsistent page sizes fail
explicitly. Settings are cold and require management restart. Operational
documents and credential changes still go only through F10.

| Management release setting | Default | Constraint / optional environment override |
|---|---|---|
| `enabled` | `false` | Boolean; `OPENDSC_MANAGEMENT_ENABLED` accepts only `true` or `false` |
| `scheme` | `"http"` | `"http"` or `"https"`; HTTP is loopback-only and rejects Authorization headers; `OPENDSC_MANAGEMENT_SCHEME` |
| `auth` | `"none"` | `"none"` (tokenless requests act as an anonymous viewer) or `"token"` (HTTPS and bearer token required); `OPENDSC_MANAGEMENT_AUTH` |
| `bind_address`, `port` | `127.0.0.1`, `8443` | Literal IPv4/IPv6; HTTP permits IPv4 loopback (127/8) or IPv6 `::1` only; HTTPS may bind any valid literal; port 1-65535; `OPENDSC_MANAGEMENT_BIND_ADDRESS`, `OPENDSC_MANAGEMENT_PORT` |
| `certfile`, `keyfile` | required when enabled with `https`; rejected with `http` | `OPENDSC_MANAGEMENT_CERTFILE`, `OPENDSC_MANAGEMENT_KEYFILE` |
| `request_max_bytes`, `response_max_bytes` | 1048576 | 1-1048576; `OPENDSC_MANAGEMENT_REQUEST_MAX_BYTES`, `OPENDSC_MANAGEMENT_RESPONSE_MAX_BYTES` |
| `json_max_depth`, `identifier_max_bytes` | 32, 128 | 1-32 and 1-128; `OPENDSC_MANAGEMENT_JSON_MAX_DEPTH`, `OPENDSC_MANAGEMENT_IDENTIFIER_MAX_BYTES` |
| `page_size`, `page_max_size` | 50, 100 | 1 <= size <= maximum <= 100; `OPENDSC_MANAGEMENT_PAGE_SIZE`, `OPENDSC_MANAGEMENT_PAGE_MAX_SIZE` |
| `core_timeout_ms` | 5000 | 100-300000; `OPENDSC_MANAGEMENT_CORE_TIMEOUT_MS` |

`management/config/runtime.exs` parses only supplied environment overrides,
leaving absent values to release configuration and the documented defaults.
Invalid numeric/boolean syntax fails without reflecting the supplied value.
The release must include that runtime configuration provider before these
overrides can be used; staging it remains part of F15 release integration.
Do not pass bearer tokens through these settings.

With `auth` `"none"` (the default) a request without an `Authorization` header
runs viewer operations (health, peers, routes, policies, versions, alarms,
backups list, metrics) as the fixed `anonymous` viewer, without audit, and
startup does not require provisioned users or the audit journal. Plain HTTP
is loopback-only and rejects every `Authorization` header; non-loopback binds
require HTTPS. Use HTTPS for any authenticated request.
Privileged operations still need a valid token and the audit journal; a
presented token is always verified. Set `auth` to `"token"` to require HTTPS
and a token for every request and restore the provisioning/audit startup gate.

Certificate/key paths must be nonempty UTF-8 of at most 4096 bytes without NUL.
Install material in protected operator-owned directories. PEM files must be
regular, single-link, non-symlink files no larger than 65536 bytes; the private
key must have no group/other permissions. The leaf must be currently valid
and match the unencrypted key. The listener serves only TLS 1.3, never a
plaintext port. Clients must verify their CA trust and the server hostname.

Before binding, startup checks F10's credential-free `management_status/0`
(current version and provisioned state), activates only the fixed native
audit service, and verifies a synchronized readable journal. Missing authority,
unprovisioned access, audit failure, timeout, invalid TLS and bind failure
prevent listener startup. Resource routes remain closed pending their separate
foundation/implementation gates; an enabled component currently returns the
fixed foundation-not-ready problem for every path.

The Erlang core owns release setting `audit_timeout_ms` (default 5000,
integer 100-300000); it is not an `opendsc_management` setting or environment
override. Invalid values prevent core startup and native audit activation/admission. Startup
recovery uses this budget, and it caps caller-requested transaction/history
deadlines, including queue time, without restarting an in-progress deadline.
Production audit startup reads it from F10's validated runtime bootstrap once.
Only a recovered owner's PID-bound immutable budget is published; stale or
recovering owners cannot expose a usable value. Change it through core release
configuration and restart the core.

Management's in-process `OpenDSC.Management.Application.readiness/0` reports
management availability and rechecks current credential/audit prerequisites
under its cold core-call deadline. It does not change `opendsc:status/0`,
F11/systemd readiness, or require any remote peer to be connected. Common HTTP
body/output/core-call helpers inherit endpoint limits; controllers may tighten
but cannot raise them. Resource-specific identifier/page checks must use the
installed cold settings when their handlers are implemented.

### F15 trusted peer observations

The public Erlang `opendsc:peers/0` returns
`{ok, #{version => Version, items => Views}}`. Each view contains only
allowlisted normalized peer configuration under `configured` and an observed
`state`. It includes configured peers without connections; it does not expose
owner PIDs, sockets, capabilities, credentials or protocol payloads.

`connected` requires a living current-revision owner, registry admission and an
up observation, plus an okay watchdog observed through OTP Diameter's public
service API. A retiring current-revision connection is `closing`; other tracked
current-revision connections, including watchdog recovery, are `connecting`.
Absent, terminal or dead owners are `disconnected`. An inbound listener's idle
acceptor is not a connection. OTP Diameter still owns all protocol decisions.

The registry serializes the join through `opendsc_registry:peer_snapshot/3`;
`opendsc_service:peer_connections/0` supplies the public live-owner observation
without calling the registry. Collection verifies configuration version and
configuration/registry/service owner identities before returning. A changed
version or owner yields `{error, configuration_changed}`; absent authority is
`not_started`, stopping registry state is `not_ready`, and missing services,
missing registry or failed owner calls are `unavailable`. These failures are
never replaced by an apparently disconnected peer list.

This is a version-bound observation, not an atomic network-state snapshot or
connection reservation. Each public owner call has its normal bounded timeout;
adapters must also bound the complete collection. This trusted local API does
not authenticate callers. The HTTPS peer route adds authentication, canonical
JSON address projection and bounded version-bound pagination. CLI delivery
remains separate pending work.

### F15 configuration REST operations

The separately enabled TLS management listener implements peer list/add/remove
and administrative enable/disable, routing-table read/replace, screening
partners/application-role read/replace, and backend-binding read/replace.
Viewers, operators and administrators can read these resources; only
administrators can change them. All changes require a strong quoted `If-Match`
version and synchronized audit admission and outcome.

Routing, screening and binding GETs return their canonical resource fields and
a strong `ETag` containing the exact exported F10 version. Send that validator
unchanged as `If-Match`. Peer pages instead include the source `version` and a
bounded continuation; a continuation cannot cross versions. Live observations
can change within one version and are not connection reservations. Concurrent
configuration changes produce explicit conflicts, not merged or retried writes.

Routing replacement requires `routes`; screening requires `partners` and
`roles`; bindings require `backends`. Unknown envelope fields are rejected.
Optional omitted fields remain unchanged under F10's field-replacement
primitive. Credentials and unrelated configuration are never reconstructed
from a redacted export or overwritten by these adapters. The core alone
validates provider-owned definitions, plans changes, compensates failed warm
actions, publishes a version and reports whether persistence completed.

Rejected definitions remain 422 problems, stale versions are 412, compensated
failures report no applied change, and uncertain restoration is not success.
Cold backend/hosted-identity changes remain 409 `restart_required` rejections;
the adapter does not pretend they became active or restart the node.
Topology-hiding has no documented F14 provider/schema yet: its authenticated
read and administrator-only versioned/audited change return
`unsupported_capability`, with no invented policies or accepted update.
The CLI, deployed-release parity and complete F15 acceptance remain pending.

## Audit sequence state

The unfinished F10 audit integration requires a protected
`audit-sequence.json` in `config_state_dir`. For a **verified fresh
installation only**, with all OpenDSC instances and audit owners stopped,
the deployment operator can call
`opendsc_config_store:provision_audit_sequence(StateDir, ReleaseRoot)` in a
trusted Erlang environment as the service account. Both arguments are
absolute paths; `ReleaseRoot` is the OpenDSC application directory returned
by `code:lib_dir(opendsc)`. Check for `ok`; an error is not successful
provisioning. The operator must independently verify that no prior audit
sequence exists: an empty journal or missing file is not proof of freshness.

Preserve the counter across restarts. F11's configuration inventory does not
include it; do not add it as an external backup file or restore an older
counter. If the file is missing, corrupt, uncertain or older than retained
audit history, audit admission fails closed; do not reinitialize it as a repair.
Recovery from lost or rolled-back sequence state remains unresolved. F10
mutation admission and full deployment acceptance remain incomplete.

An in-flight sequence operation may outlive the audit owner or application
stop. While it remains blocked, audit recovery and fresh provisioning fail
closed. Do not terminate its guard or reset the counter to restore availability;
investigate the underlying storage failure.

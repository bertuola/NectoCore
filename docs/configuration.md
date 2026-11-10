# Configuration

OpenDSC reads configuration once at application startup. Changes require a restart.
There is no peer-status API, runtime reload or metrics endpoint. Peer state is
available through structured JSON logs and the F5 in-node alarm API. F3 adds
startup-only realm routes; F6 extends them with typed AVP rules, peer pools and
per-route retry policies. F6 focused checks pass; full acceptance remains open.
F5 alarms run on
Linux only and require the persistent history and sampler-service setup below;
Windows application startup explicitly disables F5.

## Bootstrap

Use application `opendsc` in the Erlang release configuration. See
[the loopback example](../config/sys.config). Identity and address values are
Erlang binaries; `peers_file` is a nonempty binary or Unicode filename string.
NUL bytes and malformed Unicode filename lists fail bootstrap validation explicitly.
Paths are relative to the process working directory, not the configuration file.

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
|---|---|---|---|---|---|---|
| origin_host | bootstrap | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | cold | startup failure |
| origin_realm | bootstrap | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | cold | startup failure |
| listen_address | bootstrap | Literal IP address | required | IPv4 or IPv6 accepted by inet:parse_address/1 | cold | startup failure |
| peers_file | bootstrap | Nonempty filesystem path | required | Nonempty path without NUL; a missing file warns and starts with no peers | cold | startup failure |
| listen_port | bootstrap | Integer | 3868 | 1 through 65535 | cold | startup failure |
| listen_device | bootstrap | Linux interface or VRF device name | optional | 1 to 15 bytes, no slash or whitespace; binds the TCP listener to the device (SO_BINDTODEVICE) | cold | startup failure |
| tcp_listeners | bootstrap | Array of listener maps | [] | Each map has addresses (one literal IP), port (default 3868) and optional device; extra TCP listeners | cold | startup failure |
| sctp_listeners | bootstrap | Array of listener maps | [] | Each map has addresses (one or two literal IPs of one family), port (default 3868) and optional device; SCTP is off when empty | cold | startup failure |
| vendor_id | bootstrap | Integer | 10415 | 0 through 4294967295 | cold | startup failure |
| tc_ms | bootstrap | Positive integer (ms) | 30000 | Greater than zero | cold | startup failure |
| tw_ms | bootstrap | Integer (ms) | 30000 | 6000 or greater | cold | startup failure |
| capx_timeout_ms | bootstrap | Positive integer (ms) | 5000 | Greater than zero | cold | startup failure |
| dpa_timeout_ms | bootstrap | Positive integer (ms) | 2000 | Greater than zero | cold | startup failure |
| alarm_startup_grace_ms | bootstrap | Integer (ms) | 60000 | 0 through 86400000 | cold | startup failure |
| alarm_raise_debounce_ms | bootstrap | Integer (ms) | 30000 | 0 through 86400000 | cold | startup failure |
| alarm_clear_debounce_ms | bootstrap | Integer (ms) | 30000 | 0 through 86400000 | cold | startup failure |
| alarm_duplicate_quiet_ms | bootstrap | Integer (ms) | 300000 | 1 through 86400000 | cold | startup failure |
| alarm_history_limit | bootstrap | Integer | 1000 | 1 through 100000 | cold | startup failure |
| alarm_history_disk_limit | bootstrap | Integer | 100000 | 1 through 1000000 and at least alarm_history_limit | cold | startup failure |
| alarm_history_path | bootstrap | Absolute filesystem path | required | Private Linux path outside the release | cold | startup failure |
| alarm_memory_clear_threshold | bootstrap | Number | 0.6 | 0 through 1 and less than the os_mon raise threshold | cold | startup failure |
| alarm_disk_clear_threshold | bootstrap | Number | 0.7 | 0 through 1 and less than the os_mon raise threshold | cold | startup failure |

All timers are global. The listener's family is independent of outbound peers.
Use literal addresses, not DNS names. DiameterIdentity comparisons are
case-insensitive; logs retain configured and received spelling separately.
On Linux, `alarm_history_path` is required by F5 startup. Configure an absolute
file path outside the release, and provision its parent directory for the
OpenDSC effective user with mode `0700` before starting the application. The
history file and its sampler lock are private files in that directory. The
path is validated against the OTP/release roots and Linux mount topology.
The independently supervised sampler user service must already be installed
and running with the settings described in [deployment](deployment.md);
startup fails closed if the history path or service is unavailable. F5 does
not fall back to volatile history. On Windows, application startup remains
supported with F5 disabled and a diagnostic; the history path is unused and
no F5 handlers, timers or environmental policy are installed.

## Peer file

The root is a JSON object containing a `peers` array, without a schema version.
The optional sibling `routes` array defaults to `[]`; `default_route` is optional.
Other root extensions retain their existing behavior. Unknown fields inside a
peer invalidate that entry.
See [the peer example](../config/peers.json).

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
|---|---|---|---|---|---|---|
| peers[].id | peer_file | Nonempty string | required | Unique within the file; duplicate ids and unknown fields reject only that entry | cold | skip log entry |
| peers[].origin_host | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot; duplicate hosts are case-insensitive | cold | skip log entry |
| peers[].origin_realm | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | cold | skip log entry |
| peers[].direction | peer_file | Enum | required | inbound or outbound; unknown JSON fields reject the entry | cold | skip log entry |
| peers[].address | peer_file | Literal IP address | required | IPv4 or IPv6 accepted by inet:parse_address/1; exactly one of address or addresses | cold | skip log entry |
| peers[].port | peer_file | Integer | required | Outbound only, 1 through 65535; forbidden for inbound peers | cold | skip log entry |
| peers[].local_address | peer_file | Literal IP address | required | Required for every peer, inbound or outbound; exactly one of local_address or local_addresses; family must match address | cold | skip log entry |
| peers[].addresses | peer_file | Array of literal IP addresses | none | SCTP only; one or two distinct addresses of one family; exclusive with address; count must equal local_addresses | cold | skip log entry |
| peers[].local_addresses | peer_file | Array of literal IP addresses | none | SCTP only; one or two distinct addresses of one family; exclusive with local_address; inbound addresses must be listener addresses | cold | skip log entry |
| peers[].transport | peer_file | Enum | tcp | tcp or sctp | cold | skip log entry |
| peers[].bind_device | peer_file | Linux interface or VRF device name | optional | 1 to 15 bytes, no slash or whitespace; binds every socket of the peer to the device | cold | skip log entry |
| peers[].sctp_parameters | peer_file | Nonempty string | optional | SCTP peers only; name of a sctp_parameter_sets entry or default; omitted selects the built-in default set | cold | skip log entry |
| sctp_parameter_sets | peer_file | Object of named sets | #{} | Names other than default; keys heartbeat_ms 1-3600000, path_max_retrans 1-20, assoc_max_retrans 1-40, rto_initial_ms/rto_min_ms/rto_max_ms 1-3600000 with min <= initial <= max, sack_delay_ms 1-500; omitted keys take the default set | cold | skip log entry |

Entries are processed in order. The first **valid** id/Origin-Host occurrence wins;
an invalid entry does not reserve either value. Shared IP addresses are allowed.
Invalid entries are skipped with indexed `config.peer_invalid` events, a field and
reason, and individually validated known context (never a raw entry dump).
`config.peers_loaded` reports retained/skipped counts.

A missing file emits `config.peers_file_missing` and starts an empty-peer,
empty-route listener.
Invalid bootstrap, malformed JSON, absent/non-array `peers`, and other read errors
fail startup with structured errors. An occupied listener also fails startup;
asynchronous transport registration alone is not treated as listener readiness.

## Routing rules (F3 and F6)

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
|---|---|---|---|---|---|---|
| routes | peer_file | Array | [] | Optional array; non-array fails whole-file validation | cold | startup failure |
| routes[].realm | peer_file | Diameter identity | required | Case-insensitive realm key; same Application-Id may have distinct ordered match expressions | cold | skip log entry |
| routes[].peer_id | peer_file | Nonempty string | optional | Legacy alternative to peers; exact id of a retained valid peer | cold | skip log entry |
| routes[].application_id | peer_file | Unsigned integer or wildcard | any | Omitted means any; otherwise 0 through 4294967295 | cold | skip log entry |
| routes[].action | peer_file | Enum | relay | Relay only | cold | skip log entry |
| routes[].peers | peer_file | Array of candidates | required with peer id alternative | Nonempty; at most four named-route candidates; unique exact retained peer IDs | cold | skip log entry |
| routes[].peers[].priority | peer_file | Integer | 1 | 0 through 65535; higher priority wins | cold | skip log entry |
| routes[].peers[].weight | peer_file | Integer | 1 | 1 through 1000 | cold | skip log entry |
| routes[].timeout_ms | peer_file | Integer (ms) | 1000 | 100 through 5000 per peer attempt | cold | skip log entry |
| routes[].failover | peer_file | Object | #{on_timeout => false,result_codes => []} | Distinct base Result-Codes 3000 through 5999; connection failures always permit retry | cold | skip log entry |
| routes[].match | peer_file | AVP expression | optional | Exact Application-Id required; 32 nodes, depth 8, path 8; dictionary resolution is deferred to routing | cold | skip log entry |
| default_route | peer_file | Route object | optional | Same peer, timeout and failover rules; uncapped candidate count; AVP match forbidden | cold | skip log entry |

Peers are validated before routes, regardless of textual key order. An invalid
route object, missing/unknown field, invalid realm/id, reference to a skipped
or absent peer, or duplicate expression for a canonical `{realm, application_id}`
key skips only
that route. Realm matching is case-insensitive. An omitted `application_id`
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
no realm/Application-Id route matches. A malformed default route is skipped
and reported with `config.route_invalid` index 0; numbered route entries use
one-based indexes.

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
or invalid literals/regexes invalidate only their route. F6 adds no production
3GPP dictionaries; tests inject a synthetic application dictionary. Deploy
AVP rules only for an Application-Id whose dictionary is supplied by the
service. Never place subscriber data in examples or log predicate literals.

### Example

<!-- example: illustrative; reason: synthetic startup route shape; does not replace the inbound-only shipped peer file -->
```json
{
  "peers": [
    {"id": "test-hss", "origin_host": "hss.example.net",
     "origin_realm": "example.net", "direction": "outbound",
     "address": "127.0.0.1", "port": 13869},
    {"id": "test-hss-backup", "origin_host": "hss-backup.example.net",
     "origin_realm": "example.net", "direction": "outbound",
     "address": "127.0.0.1", "port": 13870}
  ],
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

`config.route_invalid` gives the route index and bounded field/reason without
raw entries or unknown field names. `config.routes_loaded` counts retained and
skipped route entries after successful processing; an invalid default route
also contributes one skipped entry. A missing file produces only the existing
missing-file warning, not a loaded event.
The application reads and decodes the operational file once into a coherent
peer/route object. Restart rereads it. There is no hot reload; F10 owns runtime
configuration updates. See the [routing reference](operations/routing.md) for
Destination-Host precedence, eligibility, weighted selection and failover.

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

CER/CEA advertise only Relay Auth-Application-Id 4294967295, configured local
identity/Vendor-Id, Supported-Vendor-Id 10415, Product-Name OpenDSC and the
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

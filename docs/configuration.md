# Configuration

OpenDSC reads configuration once at application startup. Changes require a restart.
There is no peer-status API, runtime reload or metrics endpoint. Peer state is
available through structured JSON logs and the F5 in-node alarm API. F3 adds
startup-only realm routes; its acceptance gates remain open. F5 alarms run on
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
The optional sibling `routes` array defaults to `[]`; other root extensions
retain their existing behavior. Unknown fields inside a peer invalidate that entry.
See [the peer example](../config/peers.json).

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
|---|---|---|---|---|---|---|
| peers[].id | peer_file | Nonempty string | required | Unique within the file; duplicate ids and unknown fields reject only that entry | cold | skip log entry |
| peers[].origin_host | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot; duplicate hosts are case-insensitive | cold | skip log entry |
| peers[].origin_realm | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | cold | skip log entry |
| peers[].direction | peer_file | Enum | required | inbound or outbound; unknown JSON fields reject the entry | cold | skip log entry |
| peers[].address | peer_file | Literal IP address | required | IPv4 or IPv6 accepted by inet:parse_address/1 | cold | skip log entry |
| peers[].port | peer_file | Integer | required | Outbound only, 1 through 65535; forbidden for inbound peers | cold | skip log entry |
| peers[].local_address | peer_file | Literal IP address | optional | Optional for outbound peers; forbidden inbound; family must match address | cold | skip log entry |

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

## Realm routes (F3)

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
|---|---|---|---|---|---|---|
| routes | peer_file | Array | [] | Optional array; non-array fails whole-file validation | cold | startup failure |
| routes[].realm | peer_file | Diameter identity | required | Same identity policy as peer realms; first valid case-insensitive duplicate wins | cold | skip log entry |
| routes[].peer_id | peer_file | Nonempty string | required | Exact id of a retained valid peer; unknown fields reject only that route | cold | skip log entry |

Peers are validated before routes, regardless of textual key order. An invalid
route object, missing/unknown field, invalid realm/id, reference to a skipped
or absent peer, or duplicate canonical realm skips only that route.
The first **valid** case-insensitive realm wins. Multiple realms may reference
one retained peer, inbound or outbound. No route is inferred from a peer's realm.
`routes` with any non-array value fails whole-file validation, including through
the compatibility peer-only decoder/reader.

<!-- example: illustrative; reason: synthetic startup route shape; does not replace the inbound-only shipped peer file -->
```json
{
  "peers": [
    {"id": "test-hss", "origin_host": "hss.example.net",
     "origin_realm": "example.net", "direction": "outbound",
     "address": "127.0.0.1", "port": 13869}
  ],
  "routes": [{"realm": "home.example.net", "peer_id": "test-hss"}]
}
```

`config.route_invalid` gives the one-based index and bounded field/reason
without raw entries or unknown field names. `config.routes_loaded` counts
retained/skipped routes after successful processing; a missing file produces
only the existing missing-file warning, not a loaded event.
The application reads and decodes the operational file once into a coherent
peer/route object. Restart rereads it. No hot reload, default route, balancing,
failover, Destination-Host precedence table, or application-specific route
is provided; F6 owns the complete routing model.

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
ineligible/source/visited target, delivery failure or the fixed 5000ms answer
timeout gives 3002. No alternate peer is tried. Target error answers remain
unchanged. Generated errors preserve Session-Id, ordered Proxy-Info and required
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

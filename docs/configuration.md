# F1 configuration

OpenDSC reads configuration once at application startup. Changes require a restart.
There is no peer-status API, runtime reload, alarm manager or metrics endpoint.
Peer state is available through structured JSON logs.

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

All timers are global. The listener's family is independent of outbound peers.
Use literal addresses, not DNS names. DiameterIdentity comparisons are
case-insensitive; logs retain configured and received spelling separately.

## Peer file

The root is a JSON object containing a `peers` array, without a schema version.
Extra root fields have no effect. Unknown fields inside a peer invalidate that entry.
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

A missing file emits `config.peers_file_missing` and starts an empty-peer listener.
Invalid bootstrap, malformed JSON, absent/non-array `peers`, and other read errors
fail startup with structured errors. An occupied listener also fails startup;
asynchronous transport registration alone is not treated as listener readiness.

## Admission and capabilities

Inbound CER Origin-Host, Origin-Realm and **actual TCP source IP** must jointly
match one inbound entry. CER Host-IP-Address does not authorize a connection.
After checking complete inbound matches, rejection precedence is:

1. Complete outbound match: `wrong_direction`.
2. Any configured actual source address: `identity_mismatch`.
3. Otherwise: `unknown_address`.

These failures receive CEA 3010 and closure. A duplicate live inbound connection
closes without CEA and leaves the original usable. Outbound CEA identities must
match the configured peer. Otherwise valid application requests receive correlated E-bit 3002;
they are never forwarded.
P-cleared requests also receive 3002. Mandatory protocol validation errors retain
their RFC result (for example invalid R+E flags: 3008; unsupported version: 5011),
as explicitly confirmed during T057 implementation. These emit `diameter.request.invalid`
with header/context, actual result and `protocol_validation_failed`; ordinary 3002
rejections emit `diameter.request.rejected`. Neither event includes AVP values.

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

See the [F1 event catalogue](operations/log-events.md). Events include known
configured/claimed identities, provenance, observed endpoints and explicit nulls
for unavailable context. Arbitrary application AVPs, subscriber identifiers,
packet bytes, socket handles and raw runtime reports are not logged.
Once a socket is acquired, its actual local/remote addresses and ports override
configured defaults and wildcard binds in log context, regardless of registration
order. Configured and exchanged identities retain their separate provenance.

The shipped release config installs the JSON formatter through OTP kernel logger
configuration, before dependency startup, and retains it after OpenDSC shutdown.
When embedding OpenDSC in another release, configure that release's logger too:
the application callback alone cannot format reports produced before it starts.
Runtime reports are safely classified rather than dumped verbatim.

**Exact OTP 29.1.2 is required**, including Diameter 2.7.2. The adapter relies on
the source-visible, non-public FIRST `{module, opendsc_socket}` diameter_tcp option.
All socket operations delegate to gen_tcp/inet with original ownership and framing.
Do not upgrade the OTP patch without rerunning compatibility and acceptance tests.
The remaining release gates and measured evidence are in
[the validation guide](https://github.com/bertuola/OpenDSC/blob/main/specs/001-peer-connectivity/quickstart.md).

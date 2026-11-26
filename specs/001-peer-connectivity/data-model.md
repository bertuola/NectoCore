# F1 Data Model

Design only; implementation acceptance is defined in [spec.md](spec.md) and
[F1](../../docs/increments/F1.md). Interface shapes are in [contracts](contracts/interfaces.md).

## Bootstrap Configuration

Owner: `opendsc_service`, immutable during a run.
Fields: required DiameterIdentity `origin_host`, `origin_realm`; literal IP
`listen_address`; required path `diameter_file`; `listen_port` integer 1–65535,
default 3868; `vendor_id` unsigned 32-bit default 10415; positive integer milliseconds
`tc_ms=30000`, `capx_timeout_ms=5000`, `dpa_timeout_ms=2000`;
`tw_ms=30000`, integer at least 6000.
Invalid bootstrap fails startup with `config.bootstrap_invalid`.

## Configured Peer

Owner: service configuration; read-only registry indexes.
Required `id`: non-empty string unique among retained entries; `origin_host`:
DiameterIdentity unique across directions; `origin_realm`: DiameterIdentity;
`direction`: inbound/outbound; `address`: one parsed IPv4/IPv6 literal.
Outbound requires integer `port` 1–65535, optional `local_address` of the same IP family.
Inbound forbids both fields. Unknown peer fields are invalid.

Use ordered validation: only fully valid, retained entries reserve id/Origin-Host;
first valid occurrence wins. Identity matching/uniqueness uses DiameterIdentity
case-insensitive comparison while logs retain the original configured/claimed spelling.
Normalize IPs to address tuples, not textual equality. Shared IPs are permitted.
Malformed whole-file JSON/missing or non-array `peers` and non-missing read errors
fail startup. Missing file yields an empty list plus warning. Invalid entries
yield indexed reasons and are skipped.

## Transport Attempt / Physical Connection

Owner: supervised registry; key is generated attempt id, with indexes by peer-FSM PID,
TCP PID, socket and transport reference. Listener reference is NOT a connection key.
Fields: type connect/accept, role initiator/responder, configured peer id or null,
local/remote IP and port, start/connected/closed monotonic times, terminal reason,
capabilities with provenance, admission outcome, logical and watchdog state.

Decorator registers peer-FSM/ref/type before delegate start, attaches returned TCP PID
before returning. Socket adapter registers real endpoints by its own TCP PID before
returning the socket. Either registration may arrive first; merge provisional records.
Observed socket/local/remote addresses and ports take precedence over configured
defaults, absent binds and wildcard binds in either ordering. Owner/configuration
metadata and claimed-versus-configured identity provenance remain intact.
Monitor every registered process immediately. TCP data/read events never become stored
payloads. Endpoint acquisition failure closes the newly acquired socket, logs an explicit
observation error and fails the connection, never substitutes claimed addresses.

Transitions:
`starting -> connecting/accepted -> capabilities_pending -> admitted -> closed`.
Failed start/connect/capabilities/admission can move directly to closed.
Watchdog states are separate: initial, okay, suspect, down, reopen. Suspect is not
physical closure and must not release a reservation. Under restrictions=false inbound
reaccept is a new connection; outbound recovery uses OTP's existing watchdog.

## Inbound Reservation

Owner: serialized registry; key configured peer id, value `{attempt_id,owner_pid,tcp_pid}`.
Full identity/source validation and reserve occur in one call. Same owner is idempotent;
a different live owner gets duplicate_connection/discard.
Never reserve before full match. Release on physical TCP/owner death, including failed
exchange after reservation. Before replacing stale ownership, verify old connection
has terminated; a queued monitor message cannot cause replacement of a live socket.
Retain the original during concurrent duplicate attempts, including suspect state.

## Disconnect Observation

Owner: registry connection record.
Outgoing DPR metadata: Hop-by-Hop/End-to-End identifiers, cause, send timestamp,
DPA deadline, received matching DPA flag. Inbound DPR cause and grace are separate.
Never store Session-Id or other application AVPs.
Only successful send/ack emits dpr_sent. A received matching DPA completes the outgoing
exchange. Outgoing dpa_timeout classification joins actual owner termination with
TCP-process termination, so all preceding synchronous send/receive observations are
processed first. Only an outstanding acknowledged DPR without matching DPA emits
dpa_timeout; the same OTP reason after only inbound DPR is not an outgoing DPA timeout.

The service owns a shared monotonic stop deadline and finite signaling/final-event
allowances as defined in the [shutdown budget](contracts/interfaces.md#shutdown-budget).
Per-peer DPA deadlines remain independent; outer API/child shutdown budgets cannot
truncate them. Repeated stop shares the original deadline, not a new timeout window.
Successful terminal joining requires both physical monitors and the subscribed
service-stop boundary; direct teardown/failure waits continue processing subscription
events. Startup synchronously stops any old owned Diameter service and removes retained
transport configurations before service creation, including leftovers from exhausted
failure cleanup. The completed public stop supplies the old-service terminal boundary.
The new Diameter service monitors its owning OpenDSC service process.

## Retry Observation

Owner: registry; no application retry timer.
Fields: transport ref, attempt/generation, timer kind tc/tw, timing kind exact/bounded,
delay_min_ms/delay_max_ms, nullable scheduling anchor, monotonic observation time
`observed_at_ms` and optional elapsed bounds.
Initial/terminated watchdog retry uses Tc; surviving watchdog DOWN recovery uses Tw.
Observe terminal and state messages together, independent of mailbox ordering; emit one
schedule per generation, no schedule after local stop or transport removal.
Known Tc uses equal bounds; unobservable subsecond guard uses truthful guard bounds.
Tw duration bounds are Tw±2000 ms; the actual private timer-rearm instant is
unavailable and is null, not replaced by event publication/observation time.
Tests measure attempts independently from physical closure, including delayed observation.

## Event / Lifetime

Owner: logger output; no runtime event history API.
Single JSON object, timestamp/node/service/identity and known peer context; nulls for
unavailable data. Reasons and state transitions are explicit; network identities escaped.
Sanitized closed metadata is retained until required closed/down observations are joined,
then evicted on a bounded cleanup cycle; stale generations cannot overwrite a new connection.
Accepted/recovering attempts record physical terminal time/reason independently from
subscription completion. Final down/retry publication joins both observations and is
deduplicated per owner; an early physical monitor cannot misclassify established
recovery as initial Tc. A 1000ms eviction cycle does not discard still-pending joins.
Logical peer-down at suspect is not a terminal subscription fence. Final owner-keyed
watchdog-down supplies that fence; failed initial exchanges instead use closed events
for matching dead, non-admitted owners, leaving live/new ownership untouched.
Provisional records are removed on monitored process death/failed attachment.
No sessions, routing affinity, bindings, backend mappings or request-duplicate caches.

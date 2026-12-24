# F16 research decisions

## Core integration

**Decision:** Use the existing `opendsc_backend:handle_request/3` callback
and `opendsc:request/5`. The approved narrow core work is to extend the F10
binding schema and snapshot, project typed callback metadata and failure
classification as needed, and register structured events and the alarm.
No Elixir dependency in the core; no changes to Diameter routing or the
public origination signature.

**Rationale:** `src/config/opendsc_config_schema.erl` currently requires
`module` and rejects unknown binding keys. The callback already receives
dictionary, application, binding ID and monotonic deadline; its request
context already contains End-to-End ID. Capture the canonical Origin-Host
from the admitted packet and expose a documented field if the current
safe log projection cannot be used losslessly. Pass only the validated
REST policy from the same pinned snapshot. F13 invokes a monitored worker
and translates its timeout to 3004 and invalid outcomes to 5012. A
REST-specific, documented bounded timeout signal may be needed so the
adapter can stop I/O before the deadline yet preserve timeout semantics.
F13 defaults and module callback result semantics stay intact.

**Alternatives considered:** Split operational REST configuration outside
F10 (breaks atomic validation); dependency from core to adapter (violates
constitution); waiting out the worker timer after an HTTP timeout (wastes
resources and hides the failure classification).

## HTTPS boundary

**Decision:** Use Finch HTTP/2 pools isolated per configured instance, and
Plug/Bandit on a distinct HTTPS listener. Use server trust and hostname
verification in both directions; for caller identity choose verified mTLS
or a service bearer over TLS. Resolve identity to a configured principal,
then authorize the hosted identity, application and command before replay
lookup or dispatch. Health probes use the same verified transport.

**Rationale:** Share F15 TLS conventions where useful, not its listener,
principals or credentials. Allocate every pool checkout, response read and
retry from `core_deadline - monotonic_now - margin`; use a capped streaming
response and enforce an outer absolute deadline because receive timeouts
are not total exchange budgets. Set a 25 ms initial safety margin and fail
before checkout if no budget remains. Disable redirects and hidden retries.
Adapter timeouts are not substitutes for the existing core timer. Use
`protocols: [:http2]`; `size` is HTTP/1-only. Use an owned, cancellable
`async_request/3` stream with explicit byte, time and concurrency bounds:
Finch's synchronous and streaming helpers can automatically retry draining
HTTP/2 connections, whereas `async_request/3` does not. HTTP/2 streaming has
no application backpressure; limit concurrent exchanges and cancel on
limit or owner exit. For mTLS, require peer verification and a certificate
at handshake, then map only adapter-provided peer certificate evidence to
a principal. A loopback integration gate must prove absent/untrusted
certificates fail before routing and that verified evidence is available;
never substitute forwarded headers.

**Alternatives considered:** One pooled origin shared across bindings
(credential and instance isolation problems); per-attempt relative timers
(can overrun the original deadline). Verify option and cancellation
behavior against the exact lock during implementation.

## Dictionary and JSON boundary

**Decision:** Build a bounded lookup from trusted application dictionaries
using generated `avp_arity`, `avp_header`, `avp_name`, message lookup and
`dict/0` metadata. Use OTP for Diameter encoding/decoding and fixed order;
separately convert each message/group scope to the JSON contract.

**Rationale:** The pinned generated S6a modules expose these functions.
Strict arity represents mandatory singleton fields as scalars and can
represent optional singleton fields as one-item lists internally; JSON
shape follows the dictionary maximum, not the OTP representation.
Runtime validation applies to network JSON and dictionary-selected keys.
Use `Map.fetch!/2` only after validation on fixed required shapes; gradual
typing is supplementary, not proof of dynamic dictionary presence or JSON
encodability. Reject duplicate JSON keys before map materialization using
OTP JSON object callbacks, as F10 already does. Use StreamData and wire
round trips for nested generic AVPs, strict arity, enum fallback,
non-finite floats and fixed position. For a wire representation not
losslessly exported by the generated map decoder, carry the narrow
metadata/raw AVP through the documented callback boundary; do not
silently drop data or implement Diameter framing.

**Alternatives considered:** Infer shapes from live values (loses cardinality
and type), publish BEAM terms (not portable), or add a handwritten
per-command converter (schema drift). Section 9.4 is the starting contract;
the F16 spec supersedes its earlier numeric-only enum and optional-key text.

## State and recovery

**Decision:** Use a single supervised state owner behind
`opendsc_state_store` with durable replay and affinity namespaces. Use a
local authenticated-encrypted journal/checkpoint with synced commits,
exclusive ownership and bounded retention. Cache indexed state in memory
but never authorize dispatch or reassignment from a volatile-only write.
Use protected state and key bootstrap, separate from ordinary config
exports and backup/restore. Only a proven fresh installation may bootstrap
empty; missing, corrupt or rolled-back state is recovery, not first use.

**Rationale:** The existing behavior exposes basic get/put/insert/delete;
the adapter owner serializes compound transitions and the durable provider
defines sync/error semantics rather than treating ETS as persistent. A
reserved replay key without a provable final result becomes uncertain.
Store the final answer encrypted because it can contain sensitive AVPs.
Use opaque keyed digests for keys and request equality. Wall timestamps
alone never justify early expiry after restart: use proven elapsed time
or conservatively hold protection with a fresh monotonic recovery window.
Loss of replay state fences origination for the maximum affected window
after prior workers are fenced; unknown affinity state similarly fences
assignment until protection can be restored or safely retired.

**Alternatives considered:** ETS only (violates restart guarantees); HA
database (out of scope); retrying orphaned requests (violates at-most-once).

## Affinity, capacity and alarms

**Decision:** Use rendezvous hashing of the Session-Id over eligible
instances for initial assignment, not re-selection on each request. Set
idle expiry to 900000 ms by default (range 1000..86400000 ms), replay
window to 240000 ms (range 1..240000 ms), and initially cap active
assignments and protected replay entries at 10000 each per node.
Reject new work at capacity rather than evicting protected records.

**Rationale:** Persist assignments across membership changes; serialize
reassignment per session and commit it only after a validated response.
Use one alternate attempt at most when opted in. Completed valid Diameter
error answers are answers, not HTTP delivery failures. Health is
unknown until probed, with 10000 ms interval and 2000 ms timeout by
default; only confirmed all-down raises. Publish through `opendsc_alarm`
using a registered Major condition keyed by binding, independent of the
F13 failure-rate alarm. Reconcile desired vs published health after alarm
service recovery and suppress duplicate transitions.

**Alternatives considered:** Pure consistent rehash on membership changes
(would move active sessions), unbounded state, and using health alarms
as substitutes for delivery failure accounting.

## References for implementation verification

- [RFC 6733](https://www.rfc-editor.org/rfc/rfc6733.html), sections 3, 4,
  6 and 7.1.5; [OTP Diameter dictionary](https://www.erlang.org/doc/apps/diameter/diameter_dict.html).
- [RFC 9110](https://www.rfc-editor.org/rfc/rfc9110.html),
  [RFC 9113](https://www.rfc-editor.org/rfc/rfc9113.html),
  [RFC 9457](https://www.rfc-editor.org/rfc/rfc9457.html).
- [Finch](https://hexdocs.pm/finch/Finch.html),
  [Bandit](https://hexdocs.pm/bandit/Bandit.html),
  [Plug.Conn](https://hexdocs.pm/plug/Plug.Conn.html),
  [Elixir JSON](https://hexdocs.pm/elixir/JSON.html).

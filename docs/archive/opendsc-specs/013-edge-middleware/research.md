# F13 Research

## R1. OTP Diameter callback and message contract

**Decision**: Set each hosted application's `decode_format` to `map` and
`strict_arities` to `true`; pass backend implementations the decoded message
as OTP defines it:
`[MessageName | AvpMap]`, not a bare map. Grouped AVPs use the same
`[GroupedAvpName | GroupedAvpMap]` representation. The configured OTP
dictionary determines AVP names and cardinalities; repeated AVPs are lists,
while exactly-one AVPs are bare values when strict arity checking is enabled.
The OTP adapter unwraps `#diameter_packet.msg`, invokes
`opendsc_backend:handle_request/3` in a monitored worker, then returns an
explicit `{reply, Message}` or a valid `{answer_message, ResultCode}` to OTP.
Vendor Experimental-Result values are constructed explicitly.

**Rationale**: The pinned OTP 29.1.2 installation reports Diameter 2.7.2.
The official [diameter service options](https://www.erlang.org/doc/apps/diameter/diameter.html#service_opt)
define `decode_format` for messages and grouped AVPs and specify map format as
`[Name | Avps]`, with `Avps` a map keyed by AVP names. The
[dictionary documentation](https://www.erlang.org/doc/apps/diameter/diameter_dict.html#message-records)
defines AVP fields and occurrence-dependent value cardinality. The
[diameter_app request callback](https://www.erlang.org/doc/apps/diameter/diameter_app.html#c:handle_request/3)
receives a `#diameter_packet{}` whose `msg` contains the decoded message and
whose `errors` reports decode failures. It accepts `{reply, packet() |
message()}` or `{answer_message, 3000..3999 | 5000..5999}`. The latter builds
Origin-Host, Origin-Realm, Result-Code and (if present) Session-Id, but cannot
express the required vendor-specific Experimental-Result. The adapter will
reject decode-error requests from backend delivery and must not mutate shared
callback state.

**Alternatives considered**: Treat `Message` as a bare AVP map; rejected
because OTP's documented map-format message retains the leading message-name
atom. Return only numeric Result-Codes; rejected because that cannot express
the requested 3GPP Experimental-Result or application AVPs. Implement a codec
or transaction store; rejected because OTP owns both.

## R2. Service identity and capabilities

**Decision**: Manage one `diameter:start_service/2` service per hosted local
identity, as specified by the project design reference. The service owner
tracks all service and transport references and closes them during bounded
shutdown. A peer/route used by a backend-originated request must belong to the
same local identity.

**Rationale**: The pinned `diameter` API accepts a service name as an arbitrary
term, allows each service to configure one or more application dictionaries,
and supports separate service capability values. Capabilities, especially
the Application-Id AVPs, must match the applications configured on that
service. OTP also supports transport-specific capabilities overrides and
application restrictions, but distinct service ownership makes outbound
identity selection explicit and avoids sending a backend identity over a
connection established for another identity.

**Alternatives considered**: Reuse the primary service for every backend;
rejected because the request Origin-Host and negotiated local service identity
could differ. Share peers across services; rejected because OTP documents
shared peers as representing one Diameter node and expects matching aliases
and typically matching capabilities.

## R3. Outgoing request and deadline ownership

**Decision**: Expose
`opendsc:request(LocalIdentity, Application, Command, Message, Opts)`, where
`Application` is the configured OTP application alias and `Message` uses the
same name-plus-map format as inbound backend messages. Select the hosted
service by local identity and use the existing route compilation, peer
eligibility and `diameter:call/4` transaction path. Use the existing
per-attempt timeout contract plus the backend API's bounded overall deadline;
never use detached calls for the public API.

**Rationale**: OTP's public `diameter:call/4` accepts an application alias,
message and timeout option. It returns an answer or call error; the project
already uses this path for relay attempts. The backend request API should not
reimplement hop-by-hop correlation or transport timers.

**Alternatives considered**: A custom transaction registry or private
`diameter_dist` routing internals; rejected by the OTP ownership boundary and
the project design. F13 does not use `diameter_dist:route_session/2`; if that
API is introduced later, require Diameter 2.7.2 or later (OTP 29.0.4+), which
contains the documented zero-length-AVP fixes.

## R4. In-flight and completed duplicate storage

**Decision**: Add a storage behavior with atomic duplicate operations and an
ETS-backed implementation owned behind its public API. The duplicate key is
the normalized Origin-Host plus End-to-End Identifier. Cache the original
answer and share it with in-flight waiters. Apply a global limit of 10,000
in-flight plus completed records; evict the oldest completed record first.
If the store is full of in-flight records, return 3004 without evicting any
in-flight claim.

**Rationale**: The constitution requires one replaceable storage behavior for
state and forbids direct reads of private ETS. Atomic claim/complete prevents
concurrent duplicates from racing into the backend. In-flight eviction would
allow a duplicate backend call and violate the acceptance contract; rejecting
new work when there is no safe eviction preserves correctness and bounds
memory.

**Alternatives considered**: Cache only completed answers; rejected because
concurrent duplicates can repeat backend work and in-flight memory remains
unbounded. Persist the cache; rejected because the user explicitly requires
volatile state and restart-as-new semantics.

## R5. Backend worker failure and completion

**Decision**: Invoke backend callbacks in monitored, request-scoped workers.
The edge callback owns a single deadline timer and exactly-once completion.
Backend crash returns 5012; deadline expiry returns 3004. A late worker result
is discarded and cannot complete the original request twice.

**Rationale**: OTP invokes request callbacks in request-specific processes
when application callback state is not mutated. A separate monitor allows the
core to distinguish callback failure from successful result and avoid
blocking shared service processes. The selected codes and alarm behavior are
explicitly in the F13 increment and feature specification.

**Alternatives considered**: Run arbitrary backend code in the service or
peer FSM; rejected because it can block protocol progress. Use backend timers
as authoritative; rejected because the core must enforce deadlines.

## R6. Configuration and release compatibility

**Decision**: Introduce schema 4 with an empty backend list for schemas 1-3.
Validate all backend bindings as one candidate. Backend implementations are
separate OTP applications in the release. A hosted identity, dictionary set,
or module binding is cold and requires restart; deadlines, duplicate settings
and alarm rates are hot snapshot values. Resolve configured module names only
to existing atoms and verify the `opendsc_backend` behavior before starting
the associated hosted service.

**Rationale**: F10 currently emits schema 3 and deliberately rejects unknown
`backends`; F13 is the feature that owns the new section. F10's single config
authority must remain the only writer. Changing a Diameter service's local
identity/capability set is not a peer add/remove action and must not be
misrepresented as a compensated warm transport change.

**Alternatives considered**: Start/stop arbitrary services during a partial
runtime config apply; rejected until service lifecycle can be transactionally
compensated. Create atoms from JSON; rejected because malformed or hostile
configuration could exhaust the atom table. Compile the core against backend
applications; rejected because backends are release-level integrations and
the core must remain independently buildable.

## R7. Backend alarm and event catalogue

**Decision**: Track per-backend failure and timeout outcomes in a rolling
60-second window. Raise `backend_failing` at 5 or more outcomes and clear when
fewer than 2 remain. Add payload-free events through `opendsc_log_events` and
an alarm definition through `opendsc_alarm_defs`; regenerate catalogues.

**Rationale**: These thresholds were clarified for F13. Existing alarm
management owns alarm transitions/history, and every transition must have a
structured event.

**Alternatives considered**: Use only log events; rejected because F13
explicitly requires a major alarm. Emit arbitrary backend exception text;
rejected because event fields must be bounded and payload-free.

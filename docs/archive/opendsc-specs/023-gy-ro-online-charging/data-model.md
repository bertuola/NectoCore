# F23 Data Model

This is a design, not evidence that the feature or profile is implemented.
The [protocol contract](contracts/protocol-and-operations.md) specifies
role-specific behavior.

## Application and role

Gy and Ro use Diameter Credit-Control Application-Id 4. A configured
application binding selects the reviewed dictionary and profile context;
Application-Id alone does not distinguish the interfaces. Relay remains
transparent. Only proxy and middleware create or use the charging affinity
state below. Middleware local delivery remains subject to the existing edge
checks and backend binding.

## Affinity entry

The supervised affinity owner serializes all transitions and uses only the
existing `opendsc_state_store` API. Each entry is versioned, namespaced, and
keyed by the validated Session-Id. Session-Id is sensitive and never appears
in diagnostics or exports. Entries and owner state contain no funs.

| Field | Meaning |
|---|---|
| Generation | Fresh opaque token for this lifetime of the Session-Id |
| State | Provisional or established |
| OCS | Final Diameter host identity, or configured local OCS identity; never an intermediary identity |
| Failover | Supported or not supported, learned from the latest applicable valid answer |
| Request ordering | Highest applicable CC-Request-Number and successful send-intent sequence |
| Activity | Monotonic last valid activity and idle expiry |
| Initial attempts | Bounded in-flight attempt references for a provisional entry |

The initial association is provisional and counts against the configured
capacity. A successful valid initial answer establishes the OCS; an omitted
failover indication means not supported. Failed, timed-out or invalid initial
attempts cannot establish it; when all initial attempts finish unsuccessfully,
remove the provisional entry. A subsequent initial request for that identity
uses the same eligible provisional target or is rejected as specified in
FR-017. A one-time event does not allocate an entry.

Any state needed to determine whether a valid Session-Binding applies to an
agent-generated STR remains to be determined from the unresolved protocol
interpretation. The provisional handling of a valid set bit and the
malformed or indeterminate fallback are in the protocol contract. Such state
must not alter the affinity target or failover permission for invalid answers.

For an established entry, valid applicable answers update the failover value;
a permitted alternate is promoted only after a successful answer. A failure,
timeout or invalid answer never promotes an alternate or changes its failover
state. The highest applicable request number wins; for successful attempts
sharing that number, the later serialized send-intent wins, regardless of
answer arrival. Send-intent is the existing encoded send-intent point, not
wire-delivery order or a reservation before `diameter:call`. The design must
register the sequence before transmission and prevent transmission if
registration fails. In the encoded post-function, register a unique attempt
synchronously with the owner; on failure or timeout emit a bounded
payload-free diagnostic and raise a fixed non-sensitive exception. The
caller must not treat the resulting `{error, encode}` as retryable
transport failover. A pinned OTP loopback probe supports this initial-send
design; implementation tests must verify timeout races, owner failure,
retransmission, ordering and diagnostic privacy.

An attempt registration that times out may still reach the owner. A bounded
pre-registered token and monotonic deadline allow idempotent completion and
cancellation; closed or expired tokens reject late registration and answers.
Retain closed-token evidence until registration can no longer be valid.
Cancellation must preserve other live provisional attempts.
A valid successful termination removes the entry even after a higher-numbered
update answer. Failed termination retains it until a later successful
termination or expiry.

Only authorized valid forwarded requests and valid correlated answers refresh
the idle deadline. Removal on successful termination or expiry invalidates
the generation. A new initial request can reuse the Session-Id immediately;
an answer with an older generation cannot create, remove, refresh or alter it.
Recognized middleware termination duplicates may use the existing duplicate
cache without recreating affinity or calling the backend.

## Capacity, ownership and restart

The owner serializes capacity checks, allocation, expiry and state changes.
The limit includes provisional and established sessions; it never evicts an
existing session to admit a new one. Attempt bookkeeping must be bounded and
released on completion, timeout or generation removal; the existing admission
and duplicate mechanisms must be assessed rather than assumed to bound it.

Place the owner after the shared store and before the middleware duplicate
owner, registry and Diameter service in the `rest_for_one` tree. On start it
clears only its own namespace and resets its counts. An owner or store
restart therefore invalidates its generations and restarts downstream
request and duplicate owners; it must not clear unrelated store namespaces.
State is volatile: an update or termination with no entry after restart or
expiry receives 3002, except for the specified middleware duplicate replay.
Every new process state and stored record has a version; shape changes
include `code_change/3` conversion and focused upgrade tests.

## Configuration and snapshots

Cold bootstrap settings `charging_affinity_idle_timeout_ms` and
`charging_affinity_max_sessions` use the bounds and defaults in the
[specification](spec.md#configuration). Explicit route candidates may
declare `final_ocs_host`; absence grants no intermediary eligibility. The
field is validated as a DiameterIdentity, compared case-insensitively and
does not grant authorization or failover permission. Legacy scalar
`peer_id` candidates have no such declaration. Direct OCS peers and local
backends are identified independently of intermediary declarations.

Operational schema version 7 introduces the field. Earlier schemas
are read without inventing a declaration. F10 validates and atomically
publishes the complete snapshot; a request pins its policy generation while
live connection, peer revision and authorization are rechecked before delivery.
Changes to the declaration are hot. Older software rejects schema 7 even
without the field. Separate internal normalization from durable migration so
mixed-version rollout preserves schema-6 primary, LKG, exports and retained
history, including version identities and digests. Only activate schema 7
once all participating nodes can read it. Before starting any old node after
activation, use audited recovery to restore a complete schema-6-compatible
bundle on all participating nodes. A pre-activation backup may omit later
changes; operators must review and explicitly reapply compatible changes.
Do not silently drop declarations or rely on old binaries rejecting the
new primary: they may attempt LKG recovery. Test both version directions,
history, activation, rollback and restart, including publication failures.

The application binding and affinity settings are cold; the upgrade class is
**rolling restart**, subject to the documented mixed-version and rollback
precautions. No OCS session or balance data is stored.

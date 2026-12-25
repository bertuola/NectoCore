# F13 Data Model

F19 plans a Cx-only exception to the 3004 deadline and full-store outcomes
below for realm-only requests; see
[F19 FR-008](../019-cx-ims-interface/spec.md). Other applications retain
the F13 outcomes.

F10 remains the only configuration writer and publishes one validated
immutable generation. F13 adds backend configuration but does not place
connection state, transaction state, duplicate entries or application session
state in the snapshot.

## Operational configuration

F13 advances the managed operational document to schema 4. Schemas 1, 2 and
3 migrate through the existing validator; each gains an empty `backends` list.
History, last-known-good, rollback and F11 backups preserve their original
bytes/digests until an explicit migration or publication step.

| Entity | Fields and invariants |
|---|---|
| Backend binding | Unique bounded backend ID, existing backend module name, local Diameter identity, one or more unique unsigned 32-bit Application-Ids, answer deadline, duplicate settings and per-backend alarm thresholds. Backend module belongs to a separate OTP application in the release and must implement the F13 behavior; no atom is created from input. |
| Hosted identity | One Diameter identity serviced by an OTP Diameter service. Identity is unique among hosted identities and valid under the existing Diameter identity rules. Each application is assigned to exactly one backend for that identity. |
| Peer local identity | Local identity used for that peer connection. Omitted on migrated/legacy peers means the primary bootstrap identity. A backend-originated request may select only peers configured for its hosted identity. Identity-qualified peer IDs remain unique and route selection retains the configured peer ID. |
| Backend application | Application-Id, dictionary and command set selected by the binding. The configured app/dictionary and advertised capability must agree. |
| Deadline | Integer milliseconds; default 1000, valid range 100..5000. Expiry is owned by middleware and produces 3004. |
| Duplicate policy | Enabled by default for a hosted binding; separately records whether the backend also performs application-level deduplication. Disabling middleware deduplication delivers each request independently. |
| Duplicate window | Integer milliseconds; default 240000, valid range 1..240000. Entries expire after the configured interval using a monotonic clock. |
| Duplicate capacity | Positive integer; default and maximum 10,000 global records, counting both in-flight and completed entries. Capacity changes are hot and cannot exceed 10,000. |
| Backend failure alarm | Per backend, rolling 60-second window; raise at 5 failures/timeouts, clear when fewer than 2 remain. Threshold changes are hot and must retain clear < raise. |

Hosted identity/service creation or removal, application ownership, module
binding and reassignment of an existing peer to a different local identity
are cold changes requiring restart. Adding or removing a peer on an existing
hosted identity follows the warm peer/transport change path. Deadline,
duplicate window/capacity/policy and alarm settings are hot snapshot changes.
Invalid configuration is rejected atomically.

## Request and duplicate lifecycle

| State | Meaning | Transition |
|---|---|---|
| Not present | No in-flight or unexpired completed entry for the key | A permitted request atomically claims the key |
| In flight | One backend execution owns the key; duplicates join its waiters | Backend answer or middleware failure completes once |
| Completed | The validated answer is available until the configured expiry | A matching duplicate receives the stored answer; expiry removes the entry |
| At capacity | 10,000 total records exist | Evict the oldest completed record; if all entries are in flight, reject new work with 3004 |
| Restarted | Volatile storage is empty | A retransmission is treated as new |

The key is `{normalized Origin-Host, End-to-End Identifier}` regardless of
the T flag. The store is global across hosted backends to enforce one memory
bound. It never evicts an in-flight record. Relay/proxy traffic does not use
this store.

## Backend execution and answers

| Entity | Fields/ownership |
|---|---|
| Backend invocation | Backend ID, local identity, Application-Id, command-name atom, validated OTP map-format message (`[MessageName | AvpMap]`), request-local context/deadline and monitor reference. It exists only for the request lifetime. |
| Backend outcome | Complete answer message in OTP map format, base Result-Code, Experimental-Result, crash or deadline. The edge validates and constructs the final answer. |
| Backend-originated transaction | Local identity, application alias, command-name atom, OTP map-format message, bounded options/deadline and eventual answer/error. OTP Diameter owns transaction correlation and per-attempt timers. |
| Backend health | Per-backend rolling failure/timeout timestamps and active alarm state. Alarm history remains owned by the F5 alarm subsystem. |

The middleware copies request correlation and required protocol fields from
the original request, validates backend messages against the application's
dictionary, and completes at most once. With `decode_format = map` and
`strict_arities = true`, a message is represented as `[MessageName | AvpMap]`;
a grouped AVP is itself a map. Dictionary cardinality controls whether an AVP
value is bare or a list (including optional grouped AVPs represented as a
single-element list). Error 5001 with Vendor-Id 10415 is
encoded in Experimental-Result. Full message payloads are never stored in
event fields or alarm details.

## State and privacy boundaries

- Request-local transaction context is not a backend session.
- Duplicate state is volatile and accessed only through the shared storage
  behavior; consumers never read its ETS table.
- Backend modules and request/answer AVPs are not configuration identifiers
  and are never logged.
- Event fields use configured backend ID plus bounded application/command/
  result categories. Subscriber identifiers, AVP values and payloads are
  excluded.

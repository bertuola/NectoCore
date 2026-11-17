# F10 data model

**Status:** Approved dedicated-endpoint design; the core manager and warm
transport pipeline are implemented, but F10 acceptance remains incomplete.
[Research R1](research.md#r1-shared-inbound-removal-is-a-hard-stop) records
resolution of the original shared-listener blocker.

## Operational document

Binary JSON keys; one strict schema module handles file and API inputs.

| Field | Constraints |
| --- | --- |
| `schema_version` | Integer 6 for current output; absent on legacy input means 1; schemas 1-5 use the legacy peer keys |
| `peers[].diameter_host` | Required in schema 6; configured remote Diameter host identity |
| `peers[].diameter_realm` | Required in schema 6; configured remote Diameter realm identity |
| `version` | Optional on external seed/candidate; positive manager-owned applied version on stored output |
| `peers` | Existing required array; unique exact IDs and case-insensitive Diameter identities |
| `peers[].enabled` | Optional Boolean, default true; retained across versions and rollback; false disables the configured peer without removing its definition |
| `peers[].listener_id` | Required inbound, forbidden outbound; compatible catalogue reference, exclusive across candidate |
| `routes` | Existing array, default []; order and F6 expression/pool semantics preserved |
| `default_route` | Existing optional route; omit when absent, not a silently accepted arbitrary value |
| `sctp_parameter_sets` | Existing optional object, default empty; validate all names/values/references |
| `history` | Manager-owned primary manifest; optional on seeds/exported version documents |
| `sha256` | Manager-owned canonical version-content digest; required on generated stored documents |

Schemas 1-5 use `peers[].origin_host` and `peers[].origin_realm`; migration
maps those identities unchanged to the schema-6 names. Schema 6 rejects the
legacy peer keys. Unknown fields anywhere, duplicate JSON object keys, duplicate configured
identities/routes, invalid entries, unsupported features and unresolved
references reject the complete candidate. Existing configured values,
defaults, address-family and listener compatibility rules remain authoritative.
Policy/backend/TLS sections are not opaque extension blobs.

Operational contents are distinct from managed metadata. Runtime expected
version is an API precondition, not the next assigned version. If a candidate
carries exported `version`/`history`/`sha256`, they must match the manager's
current metadata for that expected version; they cannot edit history or allocate IDs.
Seed inputs without those fields are normalized by the same validator.
Runtime metadata asserts the exported base, not the digest of the proposed
edited contents. Stored-document loading instead checks its digest against
its own contents. Both paths use identical operational normalization and
validation; these are context-specific managed-envelope integrity checks.

Stored version files contain schema/version and canonical operational content;
they omit the primary manifest. The primary's manifest is a descending list
of `{version, sha256}` entries naming exactly its retained history set,
including itself. Digests cover canonical **operational version content**,
not the manifest or digest field, avoiding self-reference. Canonical encoding
uses explicit binary-key ordering and normalized IP/identity/default forms, not incidental
map iteration. Digests detect corruption/mismatched identity, not malicious
rewriting by a trusted host owner.

## Prepared snapshot

| Field | Meaning / owner |
| --- | --- |
| `schema_version` | 6 |
| `version` | Reserved next applied version; visible only on commit |
| `operational` | Complete normalized peer/route/parameter-set contents |
| `routing` | Output of the existing pure compiler, with zero diagnostics |
| `peer_revisions` | Peer ID to immutable definition revision |

Publish the whole term under `{opendsc, config}`. Never store sockets,
transport refs, process IDs, connectivity, persistence retries, alarms or
request/session/subscriber data in this snapshot. No mutation after capture.
Unchanged peer definitions retain their revision. A changed definition uses
a new revision even when its ID is reused.

Disabling a peer is a warm change: retire its active OTP Diameter transport,
prevent outbound reconnect attempts, and remove its peer-specific inbound
transport/admission. The peer remains in the operational document and snapshot
with `enabled => false`. Re-enabling restores the configured transport behavior.
The public peer view keeps `administrative_state` distinct from observed live
state and reports a disabled peer as disconnected. OTP remains responsible for
connection shutdown and DPR/DPA.

## Listener catalogue and desired assignment

The immutable bootstrap catalogue contains endpoint ID, transport, local
address set, port and optional device. Primary TCP is `tcp-primary`; additional
listener `id` is optional with legacy defaults `tcp-N` / `sctp-N`. All IDs are
nonempty binary strings and globally unique. Conflicting physical binds are
invalid. Existing address/device/SCTP rules remain authoritative.

Catalogue and `legacy_inbound_listener_map` are cold. The latter is an optional
peer-ID to endpoint-ID map, default empty, used only for schema-1 import.
Infer an import assignment only when uniquely compatible and exclusive across
the complete candidate; otherwise require explicit mappings and reject
ambiguity or conflicts. Validate all map entries; assignments use only peer
IDs present in that source, allowing primary/LKG to have different peer sets.
Formerly shared peers require coordinated cold endpoint/remote migration.
Schema-2 output stores resolved references.

Each inbound definition includes one `listener_id`; at most one configured
peer claims an endpoint. This assignment/revision belongs to the operational
snapshot and history; the live listen Ref and accepted owners do not.
An unassigned endpoint has no installed Ref and is not an OS reservation.
Warm addition/reassignment selects declared capacity, checks resources and
confirms local startup; extending the catalogue requires restart.

## Change attempt

| Field | Constraint |
| --- | --- |
| `change_id` | Manager-generated unique attempt identity; not an applied version |
| `expected_version` | Mandatory for runtime apply/rollback; checked at processing |
| `previous` | Exact committed snapshot/version and prior desired transport parameters |
| `candidate` | Strictly normalized content and prepared routing |
| `rollback_source` | Optional retained version selected by explicit rollback |
| `actions` | Deterministically ordered intents and completed inverse records |
| `phase` | queued, validating, preparing, warming, compensating, committing, persisting, terminal |
| `outcome` | rejected, rolled_back, applied_persisted, applied_not_persisted, restoration_failed |

Inbound intents/inverses also retain endpoint ID and complete effective listen
options. For swaps remove/join all conflicting old refs before installing new
ones; compensate in reverse, removing new refs before restoring old assignments.

Only one active mutation. Status reads cannot be mistaken for permission to
interleave another write. Callers queued on old expected versions are checked
again when execution begins. Timeout is outcome-unknown, not cancellation.

Record action intent before invoking it and completion immediately after
the confirmed effect. A removal inverse retains complete prior parameters;
an addition inverse retains the exact returned Ref and revision. Re-adding
does not revive the original Ref, socket, owner or transaction. Lost/late
action outcomes that cannot be bounded and verified enter restoration_failed.

## Live binding and staging state

Owned exclusively by registry/service processes, never exported as config.

| Field | Purpose |
| --- | --- |
| `peer_id`, `peer_revision` | Compare selected configuration definition |
| `listener_id` | Inbound endpoint owning the listen Ref; never inferred from source IP alone |
| `change_id` | Correlate stage/compensation, including pre-return startup |
| `transport_ref`, `owner` | Existing exact observed association |
| `lifecycle` | staged, eligible, retiring, terminal |
| existing endpoint/capability fields | Actual validated network context |

Staged does not imply connected; connected does not imply committed/eligible.
Before commit, new-only bindings cannot dispatch application requests.
Retiring old bindings cannot reconnect and defeat replacement. Unknown
bindings default to deny. Events for retired refs cannot overwrite new binding
state. Registry ETS stays private with `read_concurrency`.

The service owns endpoint-to-listen-Ref inventory. Every accepted owner under
one Ref must match the same expected peer revision and existing admission
checks; pending/duplicate owners do not create further endpoint assignments.
All owners of a retired Ref must be joined, not just its admitted peer.

## History and persistence

Applied version IDs are positive and greater than all IDs currently known
to the manager, including validated durable history/recovery artifacts.
Reserve IDs without reusing a possibly observed attempt; gaps are permitted.
Rejections and compensated failures leave active ID unchanged and never enter
applied history. No promise of recovering unpersisted history after node restart.

History contents are immutable; persistence progress is a separate ledger.
Keep the newest N applied versions including active in memory/API.
Last-known-good remains independently retained even if outside this window.

| Persistence ledger item | Rule |
| --- | --- |
| current publication | Latest active document plus required retained history |
| recovery promotion | Exact configuration proven by the last successful startup |
| retry | One timer/attempt at a time; reread current target, not captured old payload |
| acknowledged durable version | Exact last completely acknowledged primary/history publication |
| pending/uncertain reason | Bounded code; post-rename sync failure is not acknowledged success |
| retention cleanup | Remove unreferenced obsolete files after durable manifest commit |

Pruning failure is explicit pending storage work; no false all-obligations-
complete status or premature alarm clear. Unreferenced files awaiting cleanup
are not additional API-retained versions. The current manifest and standalone
LKG are never deleted to make room before a replacement is durable.

## Last-known-good and startup

A standalone schema/version/operational document plus its integrity digest,
promoted atomically only after startup success is confirmed. No links to
prunable history. Successful runtime apply is not promotion.

Primary invalid/unreadable/unusable -> validate/migrate/prepare standalone
LKG -> serve recovered configuration with its version/source and major alarm.
Neither usable -> startup failure. Fallback does not rewrite primary or
schedule primary retries. Only an explicit successful/persisted update or
rollback, or later valid-primary startup, clears the recovery condition.

An unversioned valid seed receives a manager version above known durable IDs.
A source claiming an existing version with different canonical contents is
invalid, not allowed to alias two configurations. Unreferenced files do not
select active state. A failed migration never drops just its offending entries.

## Invariants and transitions

1. Request decisions use exactly one snapshot; live availability may change.
2. Before commit every request uses old configuration; failed candidates
   never become a request configuration.
3. Successful known compensation restores old contents/version/transport
   intent; otherwise fatal fence and bounded node stop.
4. Commit creates a new applied version even for identical-content explicit
   apply; persistence failure never undoes it.
5. Retry success changes bookkeeping, not request configuration/version.
6. Explicit rollback creates a new version carrying a source-version reference.
7. No history, diagnostics or artifacts contain secrets/application state.

State flow: queued -> validate -> prepare -> warm -> commit -> persist ->
applied_persisted / applied_not_persisted. Pre-commit failure -> rejected or
compensate -> rolled_back / restoration_failed. Pending persistence -> latest
serialized publication, while later mutations remain allowed. Fatal state
never transitions back to serving through an ordinary child restart.

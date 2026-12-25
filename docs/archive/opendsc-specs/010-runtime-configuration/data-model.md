# F10 data model

**Status:** Schema-1 runtime configuration and peer-local endpoints are
implemented; current Build-tier evidence is recorded in
[quickstart.md](quickstart.md). Formal F10 acceptance remains open pending
maintainer sign-off. No release publication or future N/N-1 compatibility
result is claimed.
[Research R1](research.md#r1-shared-inbound-removal-is-a-hard-stop) records
resolution of the original shared-listener blocker.

## Operational document

Binary JSON keys; one strict schema module handles file and API inputs.

| Field | Constraints |
| --- | --- |
| `schema_version` | Required integer; the first supported F10 release requires `1`; absence and unsupported values rejected |
| `peers[].diameter_host` | Required; configured remote Diameter host identity |
| `peers[].diameter_realm` | Required; configured remote Diameter realm identity |
| `version` | Optional on external seed/candidate; positive manager-owned applied version on stored output |
| `peers` | Existing required array; unique exact IDs and case-insensitive Diameter identities |
| `peers[].enabled` | Optional Boolean, default true; retained across versions and rollback; false disables the configured peer without removing its definition |
| `peers[].local_address` / `local_addresses` | Required for both directions, using existing TCP/SCTP address forms |
| `peers[].local_port` | Required; inbound 1-65535, outbound 0-65535; 0 selects an ephemeral source port |
| `peers[].port` | Required outbound remote port 1-65535; forbidden inbound |
| `routes` | Existing array, default []; order and F6 expression/pool semantics preserved |
| `default_route` | Existing optional route; omit when absent, not a silently accepted arbitrary value |
| `sctp_parameter_sets` | Existing optional object, default empty; validate all names/values/references |
| `diameter_timer_sets` | Optional object mapping profile names to timer profiles |
| `diameter_timer_sets.*.tc_ms` | Optional integer; uses existing bootstrap `tc_ms` validation when supplied |
| `diameter_timer_sets.*.tw_ms` | Optional integer; uses existing bootstrap `tw_ms` validation when supplied |
| `diameter_timer_sets.*.capx_timeout_ms` | Optional integer; uses existing bootstrap `capx_timeout_ms` validation when supplied |
| `diameter_timer_sets.*.dpa_timeout_ms` | Optional integer; uses existing bootstrap `dpa_timeout_ms` validation when supplied |
| `peers[].diameter_timer_set` | Optional profile name; must resolve to `diameter_timer_sets`; omitted uses bootstrap timer values |
| `management_users` | Optional credential authority, default empty; a nonempty authority retains an enabled administrator with an unrevoked token |
| `history` | Manager-owned primary manifest; optional on seeds/exported version documents |
| `sha256` | Manager-owned canonical version-content digest; required on generated stored documents |

The peer-local format uses `peers[].diameter_host` and `peers[].diameter_realm`; it rejects
the legacy identity keys and `listener_id`. Unknown fields anywhere, duplicate JSON object keys, duplicate configured
identities/routes, invalid entries, unsupported features and unresolved
references reject the complete candidate. Existing configured values,
defaults, address-family and listener compatibility rules remain authoritative.
Policy/backend/TLS sections are not opaque extension blobs.

For initial authenticated administration, the protected seed contains
`management_users` records using the existing credential validator: each user
has `user_id`, `role`, `enabled` and `tokens`; each token has `token_id`,
`token_digest` and Unix-second `created_at`, with optional `revoked_at`.
Identifiers and digests are unique. The initial administrator is enabled and
has at least one unrevoked token. Generate its 256-bit secret with a
cryptographically secure source, encode it as unpadded URL-safe base64, and
store only the lowercase SHA-256 digest of that encoded token in the seed.
Protect the raw token separately; never include it in the document or logs.
An empty authority remains valid but cannot authenticate runtime mutations.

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
| `schema_version` | 2 for the current snapshot envelope; the operational document is nested in `operational` |
| `version` | Reserved next applied version; visible only on commit |
| `operational` | Complete normalized peer/route/parameter-set contents |
| `routing` | Output of the existing pure compiler, with zero diagnostics |
| `peer_revisions` | Peer ID to immutable definition revision |

Publish the whole term under `{opendsc, config}`. Never store sockets,
transport refs, process IDs, connectivity, persistence retries, alarms or
request/session/subscriber data in this snapshot. No mutation after capture.
Unchanged peer definitions retain their revision. A changed definition uses
a new revision even when its ID is reused.

Requests pin routing, candidate order/weights and peer revisions from this snapshot.
The current snapshot may be consulted before each attempt only to deny revoked
ingress/outbound authorization or changed revisions. It cannot broaden the original
attempt set, replan a route or substitute a new connection generation.

Disabling a peer is a warm change: retire its active OTP Diameter transport,
prevent outbound reconnect attempts, and remove its peer-specific inbound
transport/admission. The peer remains in the operational document and snapshot
with `enabled => false`. Re-enabling restores the configured transport behavior.
The public peer view keeps `administrative_state` distinct from observed live
state and reports a disabled peer as disconnected. OTP remains responsible for
connection shutdown and DPR/DPA.

A peer may reference a named Diameter timer profile. Effective peer timers are
computed as authoritative JSON global value plus profile override: omitted peer assignment
uses all global values; omitted profile fields inherit only the corresponding
global value. Profile fields are schema values, not default-bearing network
state. An unreferenced profile change is configuration-only; a change affecting
configured peers is warm fan-out. Warm teardown uses old timers and replacement
startup uses candidate timers. The application deadline, incoming-DPR grace,
and SCTP heartbeat/RTO fields are outside this model.

## Peer-local endpoint and fresh deployment

Each peer definition owns its local transport, address set, port and optional
device. Inbound definitions own exclusive dedicated endpoints; reject
overlapping binds, including wildcard/address-set overlaps. TCP and SCTP may
use the same numeric port. Disabled peers retain their configured endpoint.
The desired endpoint belongs to the snapshot and history; live refs and
accepted owners do not. Defining an endpoint does not reserve an OS port.

Provision peer-local endpoints directly. There is no required legacy import, bootstrap
listener catalogue or legacy map. Old development documents with the same
schema number are accepted only if they independently satisfy the new schema;
no automatic transformation or provenance distinction is implied. Reject unsupported policy
sections rather than silently discarding them or retaining opaque data.
Keep existing unsupported files unchanged; see the
[persistence contract](contracts/persistence.md#release-baseline-and-future-compatibility).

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

Inbound intents/inverses also retain endpoint identity and complete effective listen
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
| endpoint identity | Inbound endpoint owning the listen Ref; never inferred from source IP alone |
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

Primary invalid/unreadable/unusable -> validate/prepare standalone
LKG -> serve recovered configuration with its version/source and major alarm.
Neither usable -> startup failure. Fallback does not rewrite primary or
schedule primary retries. Only an explicit successful/persisted update or
rollback, or later valid-primary startup, clears the recovery condition.

A valid supported seed without an applied version receives a manager version
above known durable IDs.
A source claiming an existing version with different canonical contents is
invalid, not allowed to alias two configurations. Unreferenced files do not
select active state. An invalid or unsupported source is rejected as a whole.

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

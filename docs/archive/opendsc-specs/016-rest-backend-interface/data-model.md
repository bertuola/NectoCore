# F16 data model

| Entity | Key and contents | Ownership and validation |
|---|---|---|
| REST binding | F10 binding ID, hosted identity, application-to-dictionary mapping, instances, retry-allowed applications, inherited F13 thresholds | F10 snapshot; `type` defaults to module when absent. REST has nonempty unique stable instance IDs and retry applications must be bound. URL must be HTTPS, no userinfo, fragment or redirect; trust and credential references must resolve before enabling the adapter. |
| Instance | Binding ID + instance ID; HTTPS base and health target, expected identity, trust and credential mode/reference | ID identifies a service with compatible session state; a replacement lacking that state gets a new ID. Secrets are owned by protected bootstrap. Membership and trust are cold; safe retry policy is hot. |
| Caller | Stable service principal; allowed hosted identity/application/command triples; TLS certificate identity or bearer verifier | Deny unless explicitly permitted. Credential rotation retains the principal identity; never reuse deleted principal identifiers for another service while replay records exist. |
| Delivery | Binding snapshot, Origin-Host + End-to-End ID, command, optional Session-Id, current attempt, monotonic deadline | Core owns one Diameter completion. REST worker owns its bounded HTTP attempt only. The delivery ID is identical across attempts; raw identifiers are not logged. |
| Session assignment | Binding ID + keyed digest of exact Session-Id; assigned instance, epoch, idle expiry, in-flight references | One state owner; initial selection is rendezvous hash over eligible instances. Hold assignment through health and membership changes. Serialize alternate admission per session; require a valid response and current epoch before committing replacement. Never refresh or recreate an assignment solely from a stale worker result. |
| Replay record | Stable caller + keyed digest of `Idempotency-Key`; canonical request digest, admitted time/window, state and optional encrypted outcome | Reserve and durably sync before calling `opendsc:request/5`. Request identity includes contract major, identity, application, command and normalized AVPs; object order is immaterial, array order matters. Key scope is not widened by configuration or credential rotation. |
| Health | Binding + instance ID; `unknown`, `healthy`, `unhealthy`; probe generation | Volatile supervisor state. A stale probe cannot alter current membership. Raise once when every configured instance is known unhealthy; clear once any is known healthy. |

## Transition invariants

- Replay: `absent -> reserved -> complete` or `uncertain`. Identical in-flight
  repeats report pending; completed replays return the stored result.
  Crash or unknown completion becomes uncertain, never a new dispatch.
  A conflict returns 409. Never expire a still-running dispatch to admit a
  second one. Once the window has elapsed and no dispatch can still be active,
  reuse is new work. Capacity rejects new claims without displacing existing
  protected entries.
- Sessions: `absent -> assigned -> assigned-to-alternate` only on valid
  opted-in redelivery, or `assigned -> expired` after idle time with no
  in-flight request. Do not send new work to the old and alternate instance
  concurrently during a transition. A request without a valid Session-Id
  where omission is allowed selects by delivery ID and stores no affinity.
- Recovery: force one live owner; a prior worker must be fenced before a
  missing-state quarantine can start. Do not load historical backups as
  current transaction state. Validate journal continuity and recovery
  provenance; if freshness cannot be established, take the unavailable-state
  path. Fence origination for up to the maximum supported replay window
  after prior work is quiescent; protect unknown session assignments for the
  maximum affected idle period, conservatively using its supported bound if
  the old configuration cannot be established. Stop accepting new records
  when durability cannot be confirmed.

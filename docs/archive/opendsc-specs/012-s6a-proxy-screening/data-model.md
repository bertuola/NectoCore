# F12 Data Model

The F10 authority owns and publishes one immutable configuration generation.
Network-driven peer and transaction state is not placed in that snapshot.
Identifiers and constraints below define the design contract; no test-only
dictionary is a production source of truth.

## Operational document

F12 adds its fields to explicitly versioned schema 1, the first supported
fresh-install format required by Constitution VII. Do not import or migrate
unsupported pre-release development documents; reject them unchanged under
F10's current deployment contract. Within a supported schema-1 document,
absent role mappings and partner
policies retain the defaults specified by FR-012. Unknown fields, duplicate
identifiers and unresolved references reject the entire candidate. History,
rollback and last-known-good continue to use F10's integrity rules for
supported documents; they do not authorize conversion of unsupported formats.

| Entity | Fields and invariants |
|---|---|
| Role mapping | Exact normalized destination realm, exact 32-bit Application-Id, `relay` or `proxy`; unique realm/Application-Id pair; proxy only for S6a/S6d (16777251); absent mapping means relay. Independent of route selection. |
| Partner | Unique nonempty configured partner ID and a set of configured peer IDs; each peer belongs to at most one partner; absent association denies when any partners are configured. |
| Partner policy | Exact inbound Origin-Realm set, exact outbound Destination-Realm set, allowed Application-Id set and command permissions. Named commands normalize to `{application_id, command_code}` scope objects; legacy numeric commands retain code-only scope. Empty/absent lists deny under enforcement; inferred/explicit allow-all bypasses only application/command lists within nonempty realm scopes. |
| Peer validation mode | Optional `validation_mode` on a peer: `strict` or `non_strict`; omission in a supported document means `strict`. It governs decoded S6a/S6d messages received from that peer and is pinned in the request's configuration generation. |
| Screening mode | Optional `screening_mode`: `enforce` or `allow_all`. Omission infers allow-all for equal nonempty normalized realm sets, otherwise enforcement. Explicit allow-all with an empty realm scope rejects the candidate. |
| Topology default | With no partners, enabled configured inbound peer realms and explicit route realms with an enabled target form equal nonempty sets and no default route exists. Target connection direction is immaterial; live eligibility remains separate. |
| Screening action | `discard` or `answer` with a validated base Result-Code; no policy falls back to 5003 when an answer can be formed. Allowed codes and required answer encoding follow the standards decision in `research.md`. |
| Removal rule | Partner ID, application, command and ordered AVP path identified by vendor ID and code. Removes all occurrences at that path for the specified request scope. Only proxy mode uses it; no implicit additions or replacements. |
| Removal proof | An immutable compiler result. The current profile accepts only root DRMP (vendor 0/code 301) for supported S6a/S6d requests where its command grammar is optional; all other paths and candidates fail closed. |

Realm matching uses the project's Diameter identity normalization and exact
case-insensitive comparison, not suffix matching. Partner IDs and peer IDs
are configuration-controlled identifiers; they are not derived from
application message AVP values.

Application IDs and command codes accept unsigned numbers, decimal strings
and case-insensitive registered names (at most 1024 bytes). One named command
must resolve uniquely in the partner's application set; duplicate resolved
scopes and ambiguous names reject. Explicit scope objects disambiguate by
Application-Id. Snapshots/durable JSON retain numbers; credential-free native
exports and the CLI/REST resources present aliases and canonical request
names in scope objects. Unscoped numeric commands and unknown IDs remain
numeric. Publication metadata/digests and backup artifacts are not rewritten
for presentation. F12 supplies this representation through native export;
the existing F15 configuration-version REST/CLI reads consume it without
adding an endpoint or writer. F15 retains interface and access-control
ownership.

## Incoming message bound

The proposed cold bootstrap `incoming_maxlen` defaults to 4 MiB (4194304
bytes), counts the complete Diameter message, and accepts an operator-set
integer from 20 through 16777215 bytes. Four MiB is a conservative planning
assumption, not a standards-mandated maximum; deployments that need larger
messages must explicitly increase it. Values outside the supported range fail
startup. The final transport integration and bounds are subject to the pinned
OTP verification in `research.md`.

## Snapshot and live references

The prepared snapshot extends F10's existing `version`, `operational`,
`routing` and `peer_revisions` with compiled role mappings, partner
authorization and vetted removal rules. One request captures the complete
committed version once; all screening, destination choice, attempts, answer
validation and failure handling use that captured version. No fallback to an
old startup policy is allowed when the configuration authority is unavailable.
Peer revisions, live transport ownership, watchdog state and negotiated
capabilities remain independently checked through their existing public
boundaries at each attempt.

## Request and answer lifecycle

| Stage | Input | Result |
|---|---|---|
| Decode and validate | Wire packet, pinned verified dictionary, bounded transport settings, captured ingress peer mode | Strict: valid decoded view plus original ordered wire AVPs, or protocol-error detail. Non-strict: safely decoded S6a/S6d validator failures may continue with a tolerated outcome. Preserve permitted unknown AVPs. |
| Admit and screen | Admitted ingress owner, current peer revision, request identity and captured policy/default | Permit within an explicit/inferred realm scope; configured answer/discard; or 5003 for missing authorization. Protocol-required validation errors take precedence over a screening discard. |
| Role and route | Destination realm/Application-Id, envelope and captured mapping | Role plus existing precedence-ordered route plan; no role lookup changes the chosen destination. |
| Egress eligibility | Candidate peer's owner/revision, live state, capabilities and captured outbound policy | Candidate allowed or excluded before selection and every retry. |
| Act | Valid request, vetted optional-AVP removal rules and selected peer | Forward valid message, reject or discard. Revalidate modified result; invalid modification ends the original request locally without retry. |
| Answer | Correlated answer and request-local snapshot | Validate in both roles; return a valid answer unchanged except for role-required protocol handling. Strict mode discards a malformed correlated answer and ends the original request without retry; non-strict mode may deliver a safely decoded correlated answer with a tolerated-validation warning. Uncorrelated/late answers are always discarded. |

OTP Diameter continues to own peer FSMs, framing, correlation and per-attempt
timers. F11 owns admission to the drain and exactly-once completion. The
request-local context carries the snapshot, bounded attempt state and
lifecycle token only for the lifetime of the transaction. Uncorrelated or
late answers are discarded without producing a second answer or changing an
unrelated request's deadline/retry.

## Privacy and observability

Events carry configured peer/partner/rule identity, bounded rule category, action,
numeric protocol reason and safe AVP identifiers where applicable, plus the
existing peer context. They exclude payloads, offending values, subscriber
identifiers, authentication data and configured predicate literals. All
rejected and tolerated validation, status, crash and test diagnostics must
honor the same boundary.
F12 introduces no alarm and no network-derived metric labels.

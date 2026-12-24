# Implementation Plan: F26 DOIC Overload Control

**Branch**: `026-doic-overload-control` (planning target; current checkout is
`main`) | **Date**: 2026-11-22 | **Spec**: [spec.md](./spec.md)

**Input**: [F26 increment brief](../../docs/increments/F26.md) and
[feature specification](./spec.md)

## Summary

Implement RFC 7683 loss abatement and the RFC 8581 Peer-Report extension in
the existing Diameter service and routing path. OTP Diameter remains the
owner of base protocol behavior. The service uses OTP's RFC 7683 dictionary
plus a minimal generated RFC 8581 dictionary for the two missing AVPs.
`opendsc_registry` owns transient versioned OCS state and serializes access;
the route-attempt path applies RFC loss sampling before weighted peer
selection. A durable, versioned sequence ledger preserves the RFC-required
high-water marks without restoring active OCS; inactive withdrawals are
retained and conservatively reconstructed after restart. Local pressure uses the
existing lifecycle in-flight count and never becomes an admission limit.

## Technical Context

**Language/Version**: Erlang/OTP 29.1.2; rebar3 3.28.0.

**Primary Dependencies**: OTP `diameter` and its bundled
`diameter_gen_doic_rfc7683` dictionary; a generated supplement defining only
RFC 8581 `OC-Peer-Algo` and `SourceID`; a separately operated, trusted online
sequence authority as specified below. No new package dependency is selected.

**Storage**: Versioned transient active OCS in the private ETS table owned by
`opendsc_registry`; a versioned, atomically replaced sequence ledger under
the protected `config_state_dir`; local capacity and thresholds are cold
bootstrap settings, not operational peer-file data.

**Testing**: EUnit for dictionary, validation, loss-sampling, registry,
sequence persistence, alarm and event behavior; Common Test with synthetic
loopback peers for request/answer negotiation, diversion, throttling,
expiry and restart; management Mix integration tests cover the audited
provisioning and recovery path. Add generated malformed input for DOIC,
ledger, bootstrap and provisioning-evidence decoding and validation, plus
PropEr validation and routing properties using existing test roots and
runners. The fuzz/PropEr tier remains
nightly and report-only; do not introduce a later-phase blocking gate.

**Target Platform**: Linux release using pinned OTP 29.1.2. Development on
other hosts is not deployment acceptance.

**Project Type**: Existing single Erlang/OTP Diameter application.

**Performance Goals**: None; correctness and bounded state are primary.
Lookup and state operations must remain bounded by configured peers and
active reports.

**Constraints**:

- OTP Diameter owns peer FSMs, capabilities exchange, codec, correlation,
  transport and per-attempt timers. No custom wire codec or transaction
  table.
- Route matching remains a pure startup concern. Live OCS is consulted
  through the registry API immediately before final eligible weighted
  selection.
- Trust remains behind F12 peer authorization. Validate report authority,
  application/scope identity, sequence, selected algorithm, validity and
  Peer `SourceID`; do not turn a received report into an authorization
  bypass.
- F12 is in progress. Before accepting a report, verify
  that the connected source is authorized for the corresponding transaction's
  realm, application and command and that captured/current peer revisions
  and authorization remain valid. Missing or uncertain authorization fails
  closed. Egress alternatives remain subject to outbound screening. Full F12
  acceptance remains a prerequisite for F26 acceptance.
- Host/Realm treatment precedes Peer-Report treatment. Use stateless loss
  selection; divert selected requests only to authorized eligible peers,
  otherwise return the RFC 7683 error appropriate to retry prospects.
- Active OCS is volatile. Sequence high-water marks are durable and must
  not silently reset or be reused after a storage failure. Explicit
  authorized, audited provisioning requires verified fresh-install evidence
  or trustworthy non-regressing recovery evidence; absence of a ledger or
  audit authorization alone proves neither. Normal startup and restoration
  also verify independent non-regression evidence, including for a
  syntactically valid but stale ledger.
- Local withdrawals remain available to every eligible peer until all
  previously advertised reports can have expired. Restart reconstructs
  inactive withdrawals for the maximum report lifetime; unset local capacity
  suppresses new active reports but not those withdrawals.
- Local overload is based on node-wide in-flight requests and a positive
  operator reference; unset disables new active reports. The reference does
  not reject or cap requests.
- Reporting sequences are Unsigned64. If a new value is needed at the maximum,
  fail visibly and stop admitting Diameter application traffic; do not wrap
  or reuse the value. Preserve bounded DPR/DPA exchanges when stopping
  connected peers. Resume admission only after safe resolution and
  revalidation.
- No OC-* values, sequence numbers, subscriber data or application payload
  in diagnostics.

**Scale/Scope**: Configured Diameter applications, authorized connected
peers, and bounded per-application Host, Realm and Peer OCS. F26 includes
RFC 7683 loss abatement and RFC 8581 Peer-Report only; RFC 8582 rate
abatement, RFC 7944 DRMP and redirect-agent behavior remain deferred.

## Constitution Check

*Gate: evaluated before research and re-evaluated after design. Build-phase
gates only; later Harden and Operate gates are not planned here.*

| Principle | Design response | Status |
|---|---|---|
| I. Correctness and standards traceability | Cite RFC 6733 §§6.1-6.2, RFC 7683 §§5-8, and RFC 8581 §§5-7 at protocol behavior and test boundaries. | Pass |
| II. OTP Diameter ownership | Use OTP's service dictionary option and current callbacks/call path; no base protocol, codec, transaction or timer reimplementation. Constitution 5.0.1 clarifies that Vendor-Ids follow the defining standard; RFC 8581 requires these AVPs' V bit unset. | Pass |
| III. Hybrid architecture | Keep protocol and ledger effects in the Erlang core; expose provisioning through the existing management command boundary, not a core dependency on Elixir. | Pass |
| IV. One edge layer and protocol model | Handle DOIC capability/reporting on relay, proxy, local-backend and eligible error-answer paths; apply received OCS when selecting outbound peers, preserving F12 policy. | Pass |
| VI. Explicit state and ownership | Registry owns transient OCS; lifecycle remains authoritative for in-flight count; no public ETS reads or new supervised state owner. | Pass |
| VII. Configuration | Add validated cold bootstrap values through existing config authority; do not extend operational JSON or add a hard admission limit. | Pass |
| VIII, IX, XVI. Logging, alarms and privacy | Use event/alarm allowlists, full established peer context and bounded classifications, excluding protocol values and payloads. | Pass |
| X. Feature specification | Spec covers requirements, local configuration, events, alarms, privacy and measurable acceptance. | Pass |
| XI, XVII. Test-first and synthetic protocol verification | Author dictionary and failure-path tests before implementation; add generated malformed-input for all new decoding/validation paths, PropEr validation and routing properties, and loopback CT. | Pass |
| XII. Documentation with code | Implementation updates public module/configuration docs, management OpenAPI, catalogues, README and CHANGELOG; this plan adds a focused ADR for the state and dictionary boundary. | Pass |
| XIII. Refine before build | F26 brief, spec and accepted clarifications precede implementation planning. | Pass |
| XIV. Runtime | Exact pinned OTP/rebar toolchain and Linux acceptance. | Pass |
| XV. Security by default | Accept reports only after the F12 transaction authorization and current peer/revision checks; do not bypass outbound screening. F12 is still in progress. | Dependency open |
| XVIII. Upgrade safety | Version registry state/ETS records and add `code_change/3` conversion. Validate the ledger against the independent authority and test restart/downgrade behavior. | Implementation and authority prerequisite open |
| XXI. Audit before effect | Provision or recover only through the authenticated, authorized shared management command path with synchronized audit admission before mutation. | Startup integration implementation open |

The F12 dependency remains open; do not accept reports until its authorization
boundary is implemented and tested, or claim F26 acceptance before F12 itself
is accepted. The durable ledger is a new security-relevant protocol state
artifact. The authority and not-ready startup designs below are selected, not
implemented; a compliant authority and tested integration remain prerequisites.

## Project Structure

### Documentation (this feature)

```text
specs/026-doic-overload-control/
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/
│   └── diameter-doic.md
├── checklists/
│   └── requirements.md
└── tasks.md                         # Created by /speckit-tasks, not this plan

docs/adr/
└── 0022-f26-doic-overload-control.md
```

### Source Code (repository root)

```text
dia/
└── opendsc_doic_rfc8581.dia          # Only OC-Peer-Algo and SourceID

generated/doic_rfc8581/
└── opendsc_doic_rfc8581.erl          # Generated by the repository's dictionary pattern

src/
├── config/
│   └── opendsc_config_schema.erl     # Cold local-overload settings
├── diameter/
│   ├── opendsc_diameter_cb.erl       # Capability, OLR and route-attempt integration
│   ├── opendsc_service.erl           # Service-level avp_dictionaries option
│   ├── opendsc_doic.erl              # Stateless validation and loss policy
│   └── opendsc_doic_sequence_store.erl # Durable sequence file encoding/publication
├── lifecycle/
│   └── opendsc_lifecycle.erl         # Supported in-flight count observation
├── logging/
│   └── opendsc_log_events.erl        # Allowlisted DOIC event definitions
├── alarms/
│   └── opendsc_alarm_defs.erl        # Peer/local overload alarm definitions
└── peer/
    └── opendsc_registry.erl          # Versioned transient OCS and serialized ledger use

test/
├── diameter/                         # Dictionary and message-map tests
├── peer/                             # Registry/sequence state tests
├── routing/                          # Loss, diversion and synthetic-peer CT
└── alarms/core/                      # Alarm lifecycle tests
```

**Structure Decision**: Extend existing state owners rather than expose ETS.
Add a stateless `opendsc_doic` helper for validation and
loss decisions. `opendsc_registry` owns OCS and serializes sequence updates;
a focused persistence helper encodes and atomically publishes the durable
ledger under `config_state_dir`. Add a generated supplemental dictionary
through the existing `dia/` → `generated/` pattern. Test files use existing
test roots; do not add overlapping `extra_src_dirs`. Startup and management
integration must be changed as described below; do not assume an existing
offline provisioning path or invent an unaudited one.

## Phase 0: Research

Phase 0 is complete. [research.md](./research.md) records the OTP
dictionary/service option, RFC 8581 supplement, registry and route
integration, durable sequence behavior, priority-message applicability and
overlapping-scope ordering.

The RFC review establishes that a reacting node keeps OCS per Application-ID
and report target, ignores stale/duplicate sequence numbers, treats absence
of an OLR as no change, and expires zero-validity reports. An absent received
validity or one above 86,400 seconds uses the 30-second default, whereas
86,400 is valid (RFC 7683 §7.5); this is distinct from local bootstrap
validation. RFC 8581 requires
Peer `SourceID` to match the adjacent peer, request `SourceID` rewriting by a
supporting agent, and removal of Peer OLRs by an agent acting as a reacting
node. Local reports are carried only in answers to transactions whose peer
capability was established. Retransmitting the same sequence does not extend
validity at a peer; extending validity changes the reporting OCS and requires
a higher sequence (RFC 7683 §§5.2.1.3, 5.2.1.4 and 7.5). A durable
high-water mark prevents reuse across reporter restart.

The F26 trust decision is the clarified spec policy: only authorized
connected peers may supply reports; Host/Realm scope is tied to the
corresponding transaction identity; Peer `SourceID` must match the connected
peer. The existing callback checks outbound policy during selection and
rechecks current revisions before attempts only for selected Cx/Sh paths;
`handle_answer` returns the packet without an answer-time authorization
check. Peer revisions reflect peer configuration, not partner-policy-only
changes. These are not an answer-time authorization boundary.

For every attempt, capture its selected connection owner and peer ID, the
transaction realm/application/command, ingress association where present,
and peer revisions. At the correlated answer, validate the actual callback
owner against that attempt and require the same live admitted association.
Then check the captured revisions against the current snapshot and evaluate
the current outbound policy and, for forwarded traffic, the current ingress
policy and association. Backend-originated traffic has no ingress policy;
it still requires the outbound check. Missing, changed, unavailable or
indeterminate facts reject the report, not the application answer merely
because DOIC was rejected.

The check and registry OCS insertion must linearize with both configuration
publication and connection retirement: introduce a synchronous config-to-
registry publication barrier and serialize association changes and report
insertion in the registry. Never use the current asynchronous
`configuration_published` notification as a security barrier. Before a new
generation becomes visible to routing, the registry must discard or disable
received OCS and recovery whose source authorization is no longer valid.
Enter a transition state before that invalidation, reject report updates and
pause affected routing, publish the snapshot, then release the barrier.
Never route as if no OCS existed merely because the barrier is in progress.
If the barrier fails or its outcome is uncertain, fail closed using the
existing configuration guard. Routing must not use OCS across a generation
transition until the barrier completes. Preserve the existing lock order and
avoid synchronous registry-to-config callbacks while config waits on registry.
Test policy-only changes, peer replacement and disconnect races on both sides
of this linearization point. This is F26 boundary work using F12 policy, not
evidence that F12 as a whole is accepted.

The local capacity settings are
cold bootstrap values validated by the existing `opendsc_config_schema`;
they do not require new operational JSON behavior or an undeclared F10
dependency. The RFC error selection is determined by whether another path
could serve the request, using RFC 7683 §8.

## Phase 1: Design and Contracts

### Data and request path

1. Keep Host, Realm and Peer OCS entries in registry-owned, versioned ETS
   records. Key each by Application-ID and report target; retain
   reporting-peer provenance for authorization, diagnostics and lifecycle
   cleanup. Use monotonic expiry deadlines. Expiry/withdrawal ends the active
   reported condition but retains an inactive sequence tombstone
   for the peer association. On expiry of a 100% report, retain separate
   versioned transient recovery state for its scope and source. Starting at
   the report's monotonic expiry deadline, sample a 1% probability of normal
   routing for otherwise-matching requests, rising linearly to 100% at 30
   seconds; remove the recovery state at that deadline. For nonnegative
   elapsed milliseconds, use basis-point sampling: allow `100 + floor(9900 *
   min(elapsed_ms, 30000) / 30000)` of 10,000 equiprobable draws. Apply the
   existing diversion/error path to selected requests and preserve other
   active OCS and authorization. A newer accepted report, including a
   zero-validity withdrawal, supersedes recovery; source-peer cleanup removes
   it. Clear the alarm and emit the expiry event when the reported condition
   ends, not when recovery ends.
   On registry/node restart, discard received OCS and recovery state and
   reconstruct only inactive local withdrawals from validated ledger keys.
2. Keep the sequence high-water marks in a versioned file under the
   protected `config_state_dir`, keyed by Application-ID and report type.
   The registry serializes allocation. Atomically persist a changed OCS
   sequence before its OLR can be emitted. Missing state is not initialized
   automatically; provisioning and recovery follow the audited startup
   boundary below. Verify non-regression against independent evidence even
   for a syntactically valid ledger. Missing, stale, malformed, unsupported or
   unwritable state is a visible startup/send failure, never a reset-to-zero
   fallback. At Unsigned64 exhaustion, a required increment fails visibly;
   stop admitting Diameter application traffic without wrapping or reusing
   the sequence, while preserving bounded DPR/DPA shutdown exchanges.
3. Use a documented lifecycle count API at admission/completion transitions
   to update the node-local pressure condition at the configured high/clear
   watermarks (defaults 80%/60%). Do not read lifecycle state directly. Keep
   request admission semantics unchanged.
4. Parse/validate DOIC fields in `opendsc_diameter_cb`, preserving
   transaction-local capability state. Query matching OCS through the
   registry API before final weighted selection in `attempt/7`. Perform
   Host/Realm treatment before Peer-Report treatment and account for
   previous throttling. Selected requests exclude the overloaded peer and
   use authorized eligible diversion where possible; otherwise construct
   the RFC 7683 §8 error answer.
5. Add the bundled RFC 7683 dictionary and generated RFC 8581 supplement
   through the service-level `avp_dictionaries` option so DOIC AVPs are
   available with every application dictionary. The supplemental `.dia`
   defines only `OC-Peer-Algo` (648) and `SourceID` (649). Do not duplicate
   OTP definitions or write a codec.
6. Key the local reporting OCS by Application-ID, report type and selected
   algorithm, shared across eligible recipients. While active, retransmit
   the current sequence in eligible answers until half its configured
   validity has elapsed from the generation's first emission; on the next
   eligible answer, serialize a validity-extending OCS update and durably
   commit a higher sequence before emission. Use a monotonic clock and do not
   emit the update if the commit fails. Peers must receive the newer report
   before their prior report expires to maintain uninterrupted abatement;
   no answer to a peer means no such guarantee. Retain a zero-validity
   withdrawal through the latest possible expiry of previously advertised
   reports and send it in every eligible answer during that period. After
   restart reconstruct inactive withdrawals for ledger keys for 86,400
   seconds from restart, committing a higher sequence before emission; an
   unset capacity suppresses new active reports, not retained withdrawals in
   eligible answers (RFC 8581 §6.2.4). Serialize emissions and transitions so late sends do not
   undercut retention. Keep peer capability transaction-local; do not create
   per-recipient OCS sequence counters.
7. On requests, advertise the loss algorithm and Peer-Report bit, include
   OpenDSC `SourceID`, and rewrite an inbound request's `SourceID` when
   acting as a supporting agent. Capture whether the original upstream
   request contained `OC-Supported-Features` before modifying the outgoing
   request. On answers, process all authorized supported OLRs locally before
   adapting the answer for the upstream peer. If the original request lacked
   `OC-Supported-Features`, remove all recognized DOIC AVPs, including
   `OC-Supported-Features`, `OC-OLR` and recognized extension AVPs, from
   relayed and locally generated answers (RFC 7683 §5.1.2). Preserve unrelated
   application AVPs and the result. A DOIC-capable upstream peer that lacks
   only Peer-Report support is a separate case: retain permitted base DOIC
   capability and Host/Realm reports under the existing rules. Emit a local
   Peer OLR only when the transaction's peer capability matches the connected
   peer. Handle relay, proxy, local-backend and eligible
   error-answer paths at the common request/answer boundary, without changing
   the result or adding AVPs where the answer grammar disallows them. A
   remote OCS affects matching outbound attempts, not unrelated local
   delivery. Strip downstream Peer OLRs and the downstream capability
   `SourceID` at the agent boundary. For a supporting upstream peer, insert
   OpenDSC's own capability `SourceID`, Peer-Report feature bit and
   `OC-Peer-Algo` in the relayed answer, then add any eligible local Peer
   OLR (RFC 8581 §6.1.2). Never forward the downstream Peer OLR as a local
   report.
8. Generate the four event definitions and two major alarms through the
   existing catalogue owners. Clear the reported-condition alarm and emit its
   ended event on expiry, withdrawal or corresponding peer cleanup; recovery
   may still apply to requests after a 100% report expires. Clear local alarm
   at/below the configured clear watermark or when reporting is disabled. Scope alarm
   identities so one report's end cannot clear an alarm while another
   matching report remains active.

### Audited provisioning and startup dependency

The current `opendsc_sup` starts the Diameter service before its audit
supervisor. Failing that child during ledger validation prevents the
management and audit path from starting, so an offline command cannot be
assumed. Replace the service and audit children with a nested supervisor
placed after backend health and before capture in the existing `rest_for_one`
tree. Its ordered children are the audit supervisor and a service-gate
worker, and its restart intensity is zero: an unexpected audit or gate
failure terminates the nested supervisor, so the parent restarts that
subtree and capture. A capture failure still restarts capture alone, as
today. The gate owns and monitors the linked existing service process; an
unexpected service exit makes the gate fail, rather than restarting the
service independently. Shutdown stops the service within its existing
budget and drain/DPR/DPA order before stopping audit.

The gate starts without OTP Diameter or transports and returns from startup
without waiting for management. After boot configuration is committed, it
validates the ledger and authority before starting the service and listeners.
Adapt `opendsc_config` boot commit/confirmation so configuration and audit
are usable in this state without treating an absent service as a successful
Diameter start. It must also gate service restart after any earlier child fails. Update
`opendsc_app` boot confirmation and `opendsc_lifecycle` readiness so a
successful application start alone never marks Diameter ready: a blocked gate
reports a bounded reason and does not send systemd READY until the service
has started and config confirmation succeeds. Config, audit and management
can nevertheless start, subject to their own prerequisites.

An administrator invokes the fixed
`provisionDoicSequenceLedger` operation through HTTPS
`POST /v1/doic/sequence-ledger/provision`, the existing authentication,
authorization and audit command boundary; the core performs the durable
ledger effect only after synchronized audit admission. The bounded request
distinguishes fresh provisioning from recovery; evidence is obtained directly
from the configured authority, not supplied by the caller. Clients cannot
choose callbacks, providers, identities or server file paths. Use the
existing operation-id and problem-response conventions and document the
request, response and errors in the management OpenAPI contract. On success,
revalidate the ledger before enabling Diameter, and require a definite
synchronized audit outcome;
failure or uncertainty leaves it not ready until reconciled. Preserve the existing
supervision restart and shutdown guarantees, and do not assume management is
available when disabled, unprovisioned, or its audit prerequisites fail.

### Independent sequence authority contract

The selected trust root is a separately operated online authority, not the
local ledger, audit log or backup. It owns a durable, linearizable,
rollback-resistant identity registry and full sequence vector. Its operators
must establish exclusive control of the Diameter identity namespace and
maintain complete issuance history: a fresh identity is one newly issued by
that registry and never previously assigned or used. An existing or imported
identity is ineligible for fresh provisioning; recovery requires complete,
independently verified prior high-water history already held by the
authority. If history or exclusive control cannot be proven, that identity
cannot be provisioned. Neither operator assertion nor an empty authority
database proves non-use. Authority backup/restore must itself preserve the
linearizable high-water history; rollback or loss of that trust root makes
the identity unavailable until non-regression can independently be proven.

The authority also enforces one writer per identity. Before transferring
ownership it verifies infrastructure fencing that prevents the old instance
from sending Diameter traffic; an expired lease, process timeout or operator
assertion alone is not fencing. The authority binds the writer credential to
that identity and rejects other writers. Each machine has a distinct client
credential protected against copying, and an exclusive local process lock
prevents concurrent writers on that machine. Reboot on the same machine retains that ownership;
transfer to another machine requires the audited recovery operation and
verified fencing of the former machine before the authority changes owner.
The deployment must provide and validate credential protection and this fencing capability
independently; F26 cannot claim acceptance
using an authority that merely promises it. A disconnected writer cannot
acquire a replacement ownership grant or issue new sequences. This contract
does not assume that a local file or a clock can fence an old instance.

Configure a fixed HTTPS endpoint, pinned authority CA/server identity, client
certificate and key as validated cold bootstrap settings. Use mutually
authenticated TLS with hostname verification; fail closed on invalid,
expired or unavailable credentials. Bind the authority's authenticated client
identity to the canonical configured Diameter Origin-Host, and reject
identity mismatch. Configure bounded timeouts and response sizes. The
administrator's management request contains only `mode` (`fresh` or
`recover`); the core supplies its own identity and queries the fixed endpoint.
No externally supplied evidence token is accepted.

The version 1 authority protocol sends HTTPS POST requests to the configured
endpoint with `application/json` UTF-8 bodies and accepts only HTTP 200
responses with `application/json`. It uses UTF-8 JSON with duplicate or unknown
fields rejected, a maximum 64 KiB response, and an unpredictable 128-bit
request nonce encoded as 32 lowercase hexadecimal characters. Each request
contains `version` (integer 1), `operation` (`inspect`, `claim_fresh`,
`reserve`, or `recover`), `identity` (canonical DiameterIdentity), and
`nonce`. Responses echo all four fields and contain `result` (`ok`,
`denied`, `conflict`, or `unavailable`). An `ok` response also contains
`generation` (unsigned 64-bit decimal string), `owner` (the lowercase,
64-character hexadecimal SHA-256 digest of the DER-encoded leaf client
certificate authenticated by the authority), and `marks` (an array sorted by
`application_id` then `report_type`). Each mark contains `application_id`
(unsigned 32-bit integer), `report_type` (`peer`), and `sequence` (unsigned
64-bit decimal string). Reject duplicate keys, noncanonical numbers,
unsupported types, vectors exceeding the response size limit, mismatched
nonce/identity/owner, malformed responses, and non-success HTTP status.
Retain historical keys even when their applications are no longer
configured; never discard a high-water mark to fit the limit.
Authority responses are evidence only on the authenticated live connection;
cached responses, TLS session resumption alone and replayed responses are
not fresh evidence.

The client computes the expected owner from the same validated leaf
certificate bytes supplied to TLS and rejects a different configured or
returned owner. Certificate replacement changes the owner and therefore
requires the audited recovery and verified-fencing path. This fingerprint
identifies a certificate; it does not prove that the private key is
non-copyable, that the server required and authenticated the certificate, or
that the authority verified fencing. Those properties must still be validated
independently before the service gate opens.

`inspect` returns the complete current vector and generation without mutation.
`claim_fresh` atomically claims an authority-issued never-used identity with
an empty vector and refuses any prior claim. `reserve` additionally carries
`expected_generation`, `application_id`, `report_type`, `sequence`, and a
128-bit `operation_id` (lowercase hexadecimal). It atomically verifies the
current generation and owner, reserves zero only for a new key or exactly
the next value for an existing key, increments generation, durably records
the complete vector and operation ID, and returns it. Repeating the same
operation ID and identical request fields other than the nonce returns the
same committed result; reusing it with different input is rejected.
`recover` returns the complete vector for an already claimed identity and,
if the owner changes, atomically transfers ownership only after verified
fencing; it never creates an identity or reduces a mark. All operations are
linearizable and durable before success; the authority must reject generation
or sequence overflow. Responses to a retried operation echo the new nonce.

On startup and after restore, compare the complete locally decoded vector,
identity and authority generation to a fresh `inspect` response; any
difference, including a valid stale file or missing key, leaves the gate
closed. For a new OCS generation, reserve at the authority first, then
atomically write and fsync the complete local ledger and containing directory,
then and only then emit the OLR. A timeout is uncertain, not a failed
reservation: stop emission, inspect the fresh authority vector and do not
reuse a candidate. If authority state is ahead after a crash or
uncertain commit, require the audited `recover` operation to reconstruct
the complete local ledger from the authoritative vector; skipped sequences
are harmless. A local-ahead or conflicting state is not overwritten
automatically and requires independently verified reconciliation. Fresh
claim and recovery each occur only after synchronized audit admission; a
failed or uncertain audit outcome leaves the gate closed. Re-inspect after
the effect and enable only after exact agreement and a definite audit
outcome. On detected authority, fencing, audit, storage or verification
unavailability, withdraw readiness and stop new reporting; use the existing
bounded shutdown path when stopping Diameter. Never reset to zero or enable
on uncertainty.

The repository has preliminary authority transport and ledger helpers, but
not the complete audited integration, a compliant deployed authority, or a
verified fencing integration. A deployment must supply and verify the
independent prerequisites; the helpers and design are not evidence that
they exist.

The core CT suite tests core startup and ledger boundaries. A separate
management Mix integration test starts the real management and core
boundaries and exercises the HTTPS operation, authentication, authorization,
audit admission/outcome and Diameter readiness end to end; a core-only CT
run must not stand in for that test.

### Upgrade class

**Rolling restart.** F26 adds registry state and a durable sequence-ledger
format. Version registry state and every ETS record, convert the prior
registry state in `code_change/3`, and validate the ledger format before the
Diameter service starts. Active OCS never migrates or survives restart;
only conservative inactive withdrawals are reconstructed. Verify explicit
first-install provisioning, missing, malformed and valid-but-stale ledger failure,
restart with an active report, supported format upgrade, and
rollback/re-upgrade without sequence regression. The older release must not
delete or rewrite the new ledger.

### Documentation and ADR

The focused ADR records why the bundled RFC 7683 dictionary is supplemented
and why active OCS and durable sequence state have different lifetimes and
owners. Implementation updates `docs/installation.md`, relevant public
module docs, the management OpenAPI contract, generated event/alarm catalogues,
README feature status and CHANGELOG. The plan and contract cite the RFC
clauses used by the tests.

### Validation

Use [quickstart.md](./quickstart.md) for focused EUnit and synthetic-peer CT
acceptance. The measured 25% scenario uses 20,000 matching requests and a
23%-27% observed reduction at the reporting HSS. Also prove that selected
requests never reach a forbidden target, return to baseline after expiry or
withdrawal, and preserve the ordinary request path when no report matches.

The active Build fast tier remains the completion gate: format, compile with
warnings as errors, xref, product EUnit and Common Test with failure paths,
plus management format, compile and tests. Independent-stack interoperability,
coverage thresholds, Harden/Operate gates and CI-file content tests are not
required or added.

## Constitution Check — Post-Design

| Gate | Design evidence | Status |
|---|---|---|
| Standards and behavior | [diameter-doic.md](./contracts/diameter-doic.md) identifies RFC clauses and V-bit requirements; constitution 5.0.1 clarifies Vendor-Id handling. | Pass |
| OTP and ownership | Service dictionaries, callback flow and registry APIs preserve OTP Diameter and private ETS boundaries. | Pass |
| State and upgrade safety | Active OCS is transient; sequence ledger is versioned/durable; state and ETS records are versioned with conversion. Recovery uses the independent authority. | Authority and implementation open |
| Security and privacy | F12 authorization and report identity checks precede OCS changes; diagnostics use full peer context and bounded classifications. | F12 dependency open |
| Audit and startup | Shared authenticated, audited provisioning uses an independent authority and a management-available Diameter gate. | Authority and startup implementation open |
| Build-phase evidence | Focused EUnit/CT and the fast Build tier cover protocol and failure behavior with synthetic peers. | Pass |
| Documentation | Contract, data model, quickstart and ADR are present; implementation documentation/catalogue updates are explicitly gated. | Pass |

Open: implement the in-progress F12 authorization boundary, supply a compliant
independent authority, and implement the audited not-ready management
startup path before claiming F26 acceptance.

## Complexity Tracking

No Constitution exceptions.

## Phase Gate Check (active phase: Build)

**Lane**: Full. F26 adds protocol contracts, a new durable sequence artifact,
network-driven OCS state and a report-trust boundary; it is not a pattern-only
change, even though it reuses existing supervised owners.

| Build gate | How this feature meets it | Status |
|---|---|---|
| fmt, compile with warnings as errors, xref clean | Run repository formatter, compile and xref on the pinned toolchain after implementation. | Required |
| Protocol behavior tested with EUnit/CT and synthetic peers, failure paths included | Focused loss, identity, authorization, expiry, no-route and persistence-failure tests plus synthetic loopback HSS/client/alternate peers. | Required |
| Every protocol behavior cites RFC 6733 / 3GPP TS / IR.88 (Part A) | DOIC behavior cites RFC 6733, RFC 7683 and RFC 8581; no new 3GPP-specific behavior. | Required |
| Part A invariants respected (OTP diameter reuse, state ownership, admission, privacy masking) | OTP retains base protocol; registry owns OCS; lifecycle remains count authority; no hard cap or payload diagnostics. | Required |
| ADR written only if a new architectural element is introduced | ADR 0022 records the new durable sequence and supplemental dictionary boundary. | Required |
| README feature-status row and CHANGELOG entry updated | Implementation deliverable; not changed during planning. | Required |

**Not planned in this phase**: coverage thresholds, generated-catalogue
staleness checks, strict ExDoc/doctest inventories, dependency inventories,
SBOMs, release verification, and any test that inspects CI workflow files,
tool pins or documentation line numbers.

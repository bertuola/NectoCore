# F26 DOIC Research

## Decisions

### R1. Use OTP's DOIC dictionary and add only RFC 8581 additions

**Decision:** Configure the Diameter service with
`{avp_dictionaries, [diameter_gen_doic_rfc7683, opendsc_doic_rfc8581]}`.
Use OTP's dictionary for the RFC 7683 AVPs and grouped forms. Generate a small
supplemental dictionary for only RFC 8581's `OC-Peer-Algo` (648) and `SourceID`
(649); represent the Peer-Report report type as its RFC value, 2, and set the
Peer-Report feature bit to `0x10`. Do not duplicate RFC 7683 definitions or
write a separate codec.

**Rationale:** OTP 29.1.2 ships `diameter_gen_doic_rfc7683`, but its source
defines only the RFC 7683 AVPs 621-627. The RFC 8581 AVPs are absent. The
documented `avp_dictionaries` common option is valid at service and transport
scope and lets alternate dictionaries decode/encode AVPs inside any
application's messages. Set it at service scope so all application
dictionaries receive the same DOIC support.

**Alternatives considered:** Re-declaring all DOIC AVPs would duplicate the
bundled dictionary and risk type/flag drift. Generic raw AVP handling would
leave RFC 8581 fields manually encoded and decoded. Deferring the extension
would contradict F26's required Peer-Report scope.

**Sources:** [OTP 29.1.2 DOIC dictionary](https://github.com/erlang/otp/blob/OTP-29.1.2/lib/diameter/src/dict/doic_rfc7683.dia),
[OTP Diameter `avp_dictionaries` option](https://www.erlang.org/doc/apps/diameter/diameter.html#avp_dictionaries),
[RFC 8581 sections 7.1-7.4](../../docs/ref_specs/rfc8581.txt).

**Governance review completed:** RFC 8581 section 7.4 requires the V bit unset for both
added AVPs, so their wire encoding has no Vendor-Id. Constitution 5.0.1
clarifies that generated dictionaries use the Vendor-Id required by the
defining specification and do not encode one when the V flag must be unset.

### R2. Keep active overload state transient; persist reporting sequence high-water marks

**Decision:** Store active OCS in versioned, peer/scope-indexed ETS records.
Clear those records on node restart. Separately persist the reporting
sequence-number high-water marks by Application-ID and report type in a
versioned, atomically replaced file under the protected configuration state
directory. Commit a new high-water mark before emitting its report; fail
explicitly rather than reuse a sequence if the durable update fails.

**Rationale:** RFC 7683 section 5.2.3 requires sequence numbers for a new
overload condition to exceed prior active reports for the same application
and report type across a reporter reboot. This is distinct from restoring an
active overload condition. The user directed planning to follow RFC 7683.
Active OCS remains node-local volatile state and is not restored.

**Alternatives considered:** Keeping every OCS record transient would permit a
sequence reset while a peer still holds an unexpired report. Persisting the
whole OCS would preserve stale routing exclusions across restart and conflict
with F26's transient-state requirement.

The first-ever sequence for an Application-ID/report type is zero, as RFC
7683 section 5.2.1.4 recommends. Increment and durably commit it whenever
reporting OCS contents change, including a validity-extending refresh.
Unchanged retransmissions reuse the sequence but cannot extend expiry:
reacting nodes ignore equal sequences and measure validity from first receipt
of each sequence (sections 5.2.1.3 and 7.5). While active, refresh on the
first eligible answer at or after half the configured validity since the
generation's first emission, using a monotonic clock. A peer must receive a
newer report before its prior expiry to continue uninterrupted abatement.
Use a higher committed value for later OCS generations, including
reconstructed inactive withdrawals after restart. At the Unsigned64
maximum, a required increment fails visibly without wrapping or reuse, and
Diameter application admission remains unavailable until safe resolution and
revalidation; bounded DPR/DPA shutdown remains available.

**Sources:** [RFC 7683 sections 5.2.3 and 7.4](../../docs/ref_specs/rfc7683.txt);
[F26 refinement brief](../../docs/increments/F26.md).

### R3. Apply loss abatement in the existing route-attempt path

**Decision:** Keep `opendsc_routing` a pure route compiler/selector. Store
active OCS in the private ETS owned by `opendsc_registry`, accessed only
through synchronous registry APIs. The callback queries matching OCS state
before its final peer selection, applies per-request loss sampling, and
selects an eligible alternative for requests selected for diversion. Keep the
policy and report parsing in a focused `opendsc_doic` helper rather than
adding live state to the routing compiler.

**Rationale:** `opendsc_diameter_cb:attempt/7` already intersects route
candidates with registry admission, OTP liveness, capabilities and
authorization before weighted selection. `opendsc_registry` already owns
private ETS for peer-related state and synchronizes access; callers must not
read its table directly. This places abatement in the documented peer
eligibility path without duplicating peer liveness or route policy.

**Sources:** [internal architecture](../../docs/development/architecture.md),
[registry](../../src/peer/opendsc_registry.erl),
[routing callback](../../src/diameter/opendsc_diameter_cb.erl),
[pure route helper](../../src/routing/opendsc_routing.erl).

### R4. Do not use OTP priority messages for Diameter overload traffic

**Decision:** Do not use OTP 28 priority messages to reprioritize Diameter
requests, answers or DOIC AVPs. Keep normal OTP Diameter queueing and bounded
request/expiry behavior.

**Rationale:** EEP 76 priority messages are local Erlang process-mailbox
signals sent through a receiver-created priority alias; they do not assign
priority to a Diameter wire message or bypass OTP Diameter transport queues.
DOIC reports are piggybacked in application requests/answers, not separate
control messages. Existing F11 research also limits priority messages to
small idempotent lifecycle controls and prohibits sending Diameter traffic
or request data through priority aliases.

**Alternatives considered:** A priority alias could be used for internal
control notifications, but F26 does not need a separate priority control
channel and that would not prioritize the protocol message carrying an OLR.

**Sources:** [OTP process priority messages](https://www.erlang.org/doc/system/ref_man_processes.html#priority-messages),
[F11 priority-message decision](../../specs/011-operational-lifecycle/research.md),
[RFC 7683 section 5.1](../../docs/ref_specs/rfc7683.txt).

### R5. Process overlapping report scopes in standards order

**Decision:** Apply matching Host/Realm loss treatment before Peer-Report
treatment. For Peer-Report abatement, account for requests already throttled
by Host/Realm treatment so the combined behavior does not over-throttle.
Select requests using the RFC 7683 stateless loss algorithm, e.g. a uniform
draw from 1 through 100 compared with the requested reduction percentage.

**Rationale:** RFC 8581 section 5 defines the ordering and recommends
accounting for prior Host/Realm abatement when applying Peer-Report. RFC 7683
section 6 defines loss treatment as a percentage of otherwise-sent requests,
not a per-window deterministic cap.

**Sources:** [RFC 7683 sections 6 and 8](../../docs/ref_specs/rfc7683.txt),
[RFC 8581 sections 5 and 6.2.5](../../docs/ref_specs/rfc8581.txt).

### R6. Keep local Peer-Report OCS common across recipients

**Decision:** Key the local reporting OCS by Application-ID, report type and
selected algorithm, as RFC 7683 defines. Keep Peer-Report capability and
recipient identity in transaction-local state; include the common active OLR
only in eligible answers. Do not maintain a separate reporting sequence per
recipient.

**Rationale:** RFC 8581 section 6.2.4 directs a reporting node to include the
contents of its peer-report OCS in all answers to supporting peers. Its
capability state is per transaction; the reporting OCS is not per connection.
This keeps a single coherent sequence for the local overload condition.

**Alternatives considered:** Independent OCS and counters per recipient would
duplicate one node-wide condition and diverge from RFC 7683's reporting OCS
key.

### R7. Retain received sequence tombstones after abatement ends

**Decision:** Expiry or zero-validity withdrawal ends the reported condition
but retains the latest received sequence as inactive per-association state.
After a 100% report expires, separately ramp allowed matching traffic from
1% to 100% probability over 30 seconds using monotonic time and the existing
diversion/error path. A newer accepted report including withdrawal supersedes
recovery; peer cleanup or restart removes it. A newer report can
reactivate/update the condition; stale or duplicate messages cannot. Remove the tombstone when its
reporting peer association is cleaned up or when the node restarts.

**Rationale:** RFC 7683 section 5.2.2 requires controlled termination after
expiry of a 100% report; section 6.3 suggests probing before convergence.
The finite ramp is an implementation policy, not an RFC-mandated duration.
Sections 5.2.1.3 and 5.2.1.4 require sequence
comparison for existing OCS and say a zero-validity OCS is marked expired,
not necessarily deleted. Keeping the last sequence prevents a delayed
retransmission from recreating an ended condition.

**Alternatives considered:** Deleting the record immediately at expiry or
withdrawal loses the comparison value and can incorrectly reactivate stale
reports.

### R8. Retain and reconstruct local withdrawals

**Decision:** Retain a zero-validity local reporting OCS and send it in
every eligible answer until all reports previously advertised for that
condition can have expired. After restart reconstruct only inactive
withdrawals for previously allocated ledger keys for the maximum RFC report
lifetime of 86,400 seconds from restart. Commit a higher sequence before
emission. A new active condition supersedes the withdrawal using a higher
committed sequence. Unset capacity suppresses new active reports but not
retained withdrawals in eligible answers.

**Rationale:** RFC 7683 section 5.2.1.4 requires a zero-validity reporting
OCS to remain long enough for previously advertised reacting-node OCS to
expire. One answer cannot withdraw reports from multiple peers. A full
maximum-lifetime retention after restart avoids persisting active OCS or
assuming that a prior local validity setting still applies. RFC 8581 section
6.2.4 requires a reporting node to include an existing peer-report OCS in
answers to supporting peers, including a retained withdrawal.

### R9. Provision the ledger through audited management, never by absence

**Decision:** Provision or recover a missing ledger explicitly through the
authenticated, authorized shared management command path with synchronized
audit admission before mutation. Fresh initialization requires verified
evidence that the Diameter identity has never reported; recovery requires
trustworthy independent evidence that restored marks cannot regress. Missing
files, an operator assertion, audit authorization or an arbitrary backup do
not establish either fact. Fail closed if evidence is unavailable.

**Selected design:** A separately operated online authority owns exclusive
identity-issuance history and a rollback-resistant sequence vector, enforces
writer ownership with independently verified fencing, and is authenticated
over mutual TLS. The plan defines the versioned wire contract, reserve-before-
ledger ordering, and audited reconciliation. A supervised Diameter gate
keeps management and audit available while Diameter is not ready.

**Open implementation and deployment blockers:** Neither a compliant
authority and fencing integration nor the client and startup gate exist in
the current code. A deployment that cannot establish issuance history or
verified fencing cannot provision the identity. Selection of the design
does not establish operational evidence or complete F12 acceptance.

## Resolved planning inputs

- The pinned runtime is OTP 29.1.2 / Diameter 2.7.2; no additional runtime
  dependency is required.
- `avp_dictionaries` is the documented service-level integration point.
  The supplemental RFC 8581 dictionary is limited to the two AVPs missing
  from OTP's bundled RFC 7683 dictionary.
- Local overload occupancy comes from the existing lifecycle in-flight
  request registry. It is a signal only and does not become an admission cap.
- RFC 8582 rate abatement and RFC 7944 DRMP are not required in F26.
- The local reporting OCS is shared by Application-ID/report type/algorithm;
  transaction-local peer capability determines which answers carry it.
- Received OCS tombstones retain sequence order after expiry/withdrawal until
  their connected reporting peer is cleaned up; they do not remain active
  routing exclusions.
- Local withdrawals are retained for all previously advertised reports;
  restart reconstructs only inactive withdrawals with a conservatively
  bounded lifetime and a durably committed new sequence.
- Explicit audited ledger provisioning uses the selected independent online
  authority; the authority, fencing and management-available startup gate
  remain implementation and deployment prerequisites.
- F26's peer authorization prerequisite remains F12, which the roadmap
  currently marks in progress. Implementation must use the accepted F12
  policy rather than bypassing it.

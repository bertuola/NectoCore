# F23 Planning Research

**Status**: Partial. A loopback probe and a coexistence design address two
planning questions, but their final implementation must still be verified.
The user withdrew the no-STR exception and retained RFC 6733 section 6.2.2.
Provisional STR destination policies are selected, but Session-Binding
applicability and their standards interpretation remain unresolved.
Profile conformance and real-OCS behavior remain unverified.

## Protocol Baseline

**Finding**: [RFC 8506](https://www.rfc-editor.org/rfc/rfc8506.html)
obsoletes RFC 4006. The references in 3GPP TS 32.299 V19.0.0 (Release 19),
clause 2, cite RFC 4006 for credit control and RFC 6733 for Diameter; the
reviewed text did not reference RFC 8506. Obtain TS 32.299 from the
[official 3GPP archive](https://www.3gpp.org/ftp/Specs/archive/32_series/32.299/).
Do not describe the 3GPP profile as normatively based on RFC 8506 without
qualification. Compare the complete relevant profile against RFC 8506;
only the failover provisions below have been checked, not all commands/AVPs.

**Finding**: RFC 8506 sections 5.7 and 8.4 specify client failover based on
the server's indication, with omission defaulting to not supported.
TS 32.299 clause 6.3.10, Support of failover, specifies equivalent
supported/not-supported behavior and leaves OCS context transfer outside
3GPP standardization. Neither review established node-selected failover as
an application-client action. Assess the specified destination-less
selection as agent routing, not as evidence of client failover compliance.
One-time event failure handling is separate (RFC 8506 section 6.5).

**Finding**: RFC 8506 section 2 distinguishes protocol-transparent relays
from credit-control proxies, which must advertise the application. Section
5.7 constrains movement to a backup server and assigns session-state
transfer and duplicate or out-of-sequence detection to the server
deployment. These clauses do not establish that the node can transfer OCS
session context or that its affinity policy is mandated by the RFC.
Section 5.5.4 of RFC 6733 requires the T flag on queued messages sent to an
alternate agent after transport failure. This must be distinguished from
preserving a flag on a client-originated request or selecting a first
available route before any forwarding attempt. The current callback's
`mark_retry` sets the T flag in its generic retry path, with Cx-specific
handling; Gy/Ro-specific tests must establish which paths are actually
retransmissions and apply the applicable failover restrictions.

**Finding**: RFC 6733 section 2.8.1 describes relays as
protocol-transparent, modifying only routing information and performing no
application-level processing. RFC 8506 section 2 likewise distinguishes
transparent relays from credit-control proxies. The earlier F23 draft required
every role to interpret `CC-Session-Failover`, enforce charging-session
affinity, and process malformed charging answers. This application-specific
processing is not established to be compatible with the transparent relay
role. RFC 6733 section 6.2.2 separately addresses relay and proxy answer
handling; it does not by itself resolve the broader application-processing
and session-affinity conflict. Constitution Principle IV requires the roles
to follow RFC 6733.

**Decision (2026-11-21)**: Keep relay transparent; apply charging-specific
affinity, failover enforcement and malformed-answer handling only to proxy
and middleware. Generic relay routing does not guarantee affinity or enforce
the learned failover indication. Verify this role boundary with synthetic
tests and verify that configured edge controls do not introduce
application-level processing or mutation in relay. The maintainer reviewed
and accepted the reconciled remediation.

**Relay boundary design**: Retain admission and partner screening based on
peer identity, realm, application and command metadata. The existing routing
compiler can evaluate application AVP match expressions, so F23 configuration
must reject a charging-specific route match for a realm using transparent
relay rather than evaluate it or silently ignore it. Do not apply
charging-specific validation, AVP removal or affinity decisions in relay.
Capture classification operates on a separate observability copy and must
not modify or decide routing for the forwarded packet.

## Dictionary Reuse

**Finding**: OTP Diameter 2.7.2 includes
`doc/examples/dict/rfc4006_cc.dia`, an RFC 4006 example, but does not supply
it as a precompiled credit-control runtime dictionary. The separate
repository draft is `dia/rfc4006_cc.dia`. Neither is established to conform
to RFC 8506 or TS 32.299. OTP's `diameter_make` documentation describes
`@inherits`, compiled BEAM dependencies, and `indirect_inherits` for
recursive inheritance.

**Probe**: On pinned OTP 29.1.2, compiled the installed NAS and credit-control
examples with their `common` inheritance redirected to OTP's RFC 6733 base,
then compiled a small child dictionary with `indirect_inherits`. A synthetic
CCR successfully encoded and decoded a base `Session-Id`, inherited
`CC-Request-Type` and a test-only Vendor-Id 10415 AVP. This demonstrates
basic inheritance and extension, not conformance or all required AVPs.

**Grouped probe (2026-11-21)**: On the pinned OTP 29.1.2 installation,
compiled the bundled NAS and credit-control examples after redirecting their
base inheritance to `diameter_gen_base_rfc6733`. A test child using
`indirect_inherits` encoded and decoded an inherited `Subscription-Id`
group containing `Subscription-Id-Type` and `Subscription-Id-Data`.
This verifies one grouped path only, not the complete Gy/Ro profile.

**Finding**: The bundled RFC 4006 example and the repository draft do not
define `Subscription-Id-Extension`, `User-Equipment-Info-Extension`, or
`QoS-Final-Unit-Indication`. RFC 8506 sections 3.1 and 3.2 include the
first two in CCR and the third in CCA. The RFC 4006 message grammar is
therefore not a complete RFC 8506 grammar. OTP documents `@inherits` as
importing AVP definitions; a child still needs reviewed command definitions.
OTP also documents that `indirect_inherits` ignores intermediate vendor
overrides, so vendor IDs must be checked at the final child dictionary.

**Decision**: Use inheritance for AVP definitions only where their reviewed
RFC 8506 and TS 32.299 metadata and grouped grammar are compatible. Define
the Gy/Ro command grammars and missing or incompatible AVPs in a reviewed
profile dictionary; do not rely on the OTP example files being installed at
runtime. Use `indirect_inherits` when needed and test final vendor IDs.

**Open**: Exercise the actual profile dictionary and representative nested
groups on pinned OTP. Compare commands, AVP types, flags, vendors,
cardinalities and conditional rules line by line against the selected
specifications. The probes do not establish that the complete desired
dictionary compiles.

## Result Codes and Invalid Answers

**Finding**: RFC 6733 section 7.1.3 describes 3002 and limits 3004 to a
specific requested server that cannot provide the requested service; 3xxx
protocol-error answers require the E bit. Section 7.1.5 describes 5012 as
an unspecified permanent failure, which tells a peer the request should not
be attempted again. Local affinity-store capacity is not itself proof that
the named server cannot provide the service. RFC 6733 section 7.1.4 defines
4002 for an accounting request that cannot be committed to stable storage,
not for a full volatile affinity store. RFC 8506 section 9.1's charging
transient failures describe OCS service restrictions, inapplicable charging
or depleted credit, not local affinity exhaustion.

[RFC 7683 section 8](https://www.rfc-editor.org/rfc/rfc7683.html#section-8)
discusses 3004 and 5012 for DOIC overload decisions based on whether a retry
on a different path may succeed. Its examples are DOIC-specific and its
appendix A.2 explicitly leaves agent overload to a separate extension; it
does not establish that F23 implements DOIC or that either code is mandated
for this capacity condition. The proposed named-server 3004 needs revision
or additional justification. Choosing 5012 for local exhaustion is an
implementation policy with a permanent-failure consequence, not a
standards-mandated transient-capacity result.

**Finding**: There is no single existing invalid-answer outcome.
`opendsc_diameter_cb` handles certain S6a/S13 malformed answers with 5012,
while generic malformed application-answer failures normally flow to 3002;
middleware has its own backend failure and timeout outcomes. RFC 6733
section 6.2.2 prohibits changing a received failure Result-Code, and places
additional requirements on an agent changing a success into an error,
including Error-Reporting-Host and an STR. The reviewed sources did not
establish a specific rule for an invalid `CC-Session-Failover` enum in a
CCA. The prior reference to the existing path therefore did not identify a
single role-specific wire outcome. The decision below preserves affinity
and does not treat an invalid indication as supported or omitted.

RFC 6733 section 7 says that when an answer itself contains errors, the
related session SHOULD be terminated with STR or ASR; an application MAY
instead send an application-specific request to signal the error in the
described circumstances. Section 7.2 prohibits sending an E-bit message in
response to an answer. Section 7.1.5's 5004 is defined for an invalid AVP
in a request, not as an automatic response to an invalid CCA.

**Decision (2026-11-21)**: On capacity exhaustion, return 5012 for named
and realm-only new sessions where a valid answer can be formed. For an
invalid failover indication, proxy forwards received failure results
unchanged and converts received success to 5012 with Error-Reporting-Host and
an STR; middleware returns 5012 for an invalid backend answer when a valid
error answer can be formed. No invalid answer updates affinity. These are
selected F23 policies, not codes prescribed by RFC 8506 for these cases.
5012 signals a permanent failure. Verify answer construction, role-specific
AVP handling and STR delivery in design and synthetic tests, including
RFC 6733 section 7 guidance. Separately, verify 3002 for refused alternate
destinations against the actual routing circumstances and Gy/Ro profile.

**Open**: RFC 6733 section 6.2.2 unconditionally calls for an STR when an
agent changes success to failure; section 8.4.1 describes STR for an
authenticated or authorized session. RFC 8506 section 5.4 instead requires
a termination CCR for final credit-control interrogation; its separate
example sends an STR to the home AAA server, not the credit-control server.
Neither that clause nor the reviewed TS 32.299 failover text establishes
how an OCS handles the selected agent-generated STR. Do not treat successful
STR delivery or its effect on OCS credit-control state as established.
Verify the base-command application and routing, required AVPs, OCS support,
and failure handling before claiming a complete wire contract.

Further review of TS 32.299 V19.0.0 found no STR or STA command definition;
its reviewed ASR/ASA formats reference RFC 6733. RFC 6733 section 8.4.1
requires an `Auth-Application-Id` and `Termination-Cause` in an STR, but
the reviewed credit-control sources do not specify their values for this
agent-generated case. Section 8.17 also makes STR destination handling
depend on session binding in the authorization model; its application to
Gy/Ro CCAs has not been established. An OCS accepting an STR, releasing its
credit-control state, or refunding reserved credit cannot be assumed from
these sources.

**STR codec probe (2026-11-21)**: On pinned OTP 29.1.2,
`diameter_gen_base_rfc6733:msg_header('STR')` returns command 275 with
Application-Id 0. Encoding an STR through that base dictionary with
`Auth-Application-Id` 4 retained header Application-Id 0. A small
application-4 dictionary defining STR/STA and inheriting base AVPs instead
encoded and decoded a synthetic STR with both application identifiers 4.
RFC 6733 section 3 requires the header Application-Id to match relevant
Application-Id AVPs. This is a codec probe, not proof of OCS support, and
the application-4 dictionary and live routing still need verification.

**Official-source recheck (2026-11-21)**: RFC 8506 section 3.2 and
[3GPP TS 32.299 V19.0.0, clause 6.4.3](https://www.3gpp.org/ftp/Specs/archive/32_series/32.299/32299-j00.zip)
do not explicitly name Session-Binding in the CCA grammar, but both allow
extension AVPs. The official 3GPP document contains no Session-Binding
or Session-Termination-Request reference. Absence from the named grammar
therefore does not prove that a received extension is impossible or may be
ignored. RFC 6733 section 4.1's permission to ignore an unsupported AVP is
limited to an AVP whose M bit is clear; its base AVP table marks
Session-Binding M. Application-specific flag rules require review.

**Established destination cases**: When no applicable Session-Binding is
present, send the required STR to the validated answering server with
Destination-Host set to its Origin-Host and Destination-Realm set to its
Origin-Realm. When a valid Session-Binding applies and its STR bit is clear,
RFC 6733 section 8.17 requires Destination-Host; the same host-addressed
construction also satisfies section 6.5 if that section applies. Validate
the answer's origin against the selected final OCS and existing edge policy.
An intermediary's declared final OCS is a trusted configuration contract,
not independent proof of downstream identity.

**Open standards questions**: When an applicable STR bit is set,
section 8.17 forbids Destination-Host, whereas section 6.5 requires it for
an unsolicited agent-initiated message. The reviewed official sources do
not classify the section 6.2.2 proxy-issued STR as solicited or unsolicited,
or establish whether section 8.17 applies to a Gy/Ro CCA extension and this
proxy action. A direct connection or dedicated downstream route can
constrain the next hop but does not decide which AVPs the RFC requires.
The sources likewise do not define the destination for malformed or
indeterminate Session-Binding in this case. Do not select one rule as a
proven interpretation or replace the required STR with a diagnostic.

**Provisional destination decisions (2026-11-21)**: The user selected the
STR-specific section 8.17 rule for a valid applicable binding: omit
Destination-Host when the STR bit is set and include it when clear. If the
binding is malformed or its applicability or value is indeterminate,
attempt a host-addressed STR to the validated answering OCS. If no binding
applies, use the same host-addressed form. Constrain every attempt to an
authorized route for that OCS and do not retry an unverified alternate. For
a hostless intermediary route, the operator must configure a dedicated
downstream route; this is trusted configuration, not proof of delivery.
The set-bit choice gives effect to the STR-specific instruction in section
8.17 rather than assuming that section 6.5 classifies this proxy-issued STR
as unsolicited. The indeterminate fallback preserves an attempt addressed
to the validated server and meets section 6.5 if it applies, but could
conflict with section 8.17 if an applicable set bit cannot be determined.
The host-addressed fallback does not treat malformed information as a valid
clear bit. These choices do not establish that section 6.5 is inapplicable,
that section 8.17 applies to Gy/Ro, or that the fallback satisfies it. They
are not independent standards clarification or evidence of conformance.

**Additional routing and historical review**: RFC 6733 section 6.1 says a
request for a specific home server must include Destination-Host and
Destination-Realm, while calling section 6.1 an overview of general
guidelines; section 6.1.1 refers back to it. This does not explain how
that guidance interacts with section 8.17's set-bit prohibition. Section
6.5 also warns that omitting Destination-Host can route to any server for
the application in the realm, so a next-hop restriction alone is not proof
that an intermediary reaches the intended OCS. The superseded
[RFC 3588](https://www.rfc-editor.org/rfc/rfc3588.html), sections 6.2.2,
6.5 and 8.17, uses substantially the same wording and does not clarify
whether this proxy-issued STR is unsolicited. These sources do not resolve
the set-bit case.

**Wire design**: For the selected proxy conversion, construct an
application-4 STR and use `Auth-Application-Id` 4, the original Session-Id,
the proxy's local Origin-Host/Origin-Realm, the validated server's realm,
and `Termination-Cause=DIAMETER_BAD_ANSWER` (3). RFC 6733 section 3 requires
matching application identifiers; section 8.4.1 requires the STR fields.
Value 3 is an F23 choice for a bad answer, not a Gy/Ro-specific mandate.
Use the application dictionary's reviewed STR/STA definitions rather than
the application-0 base alias. Direct the STR to the validated answering OCS,
subject to existing authorization. Apply the provisional destination
decisions above. Section 8.17 describes a Session-Binding STR bit that
prohibits Destination-Host when set and requires it when cleared; section
6.5 requires Destination-Host for unsolicited agent-initiated messages.
Their application to this agent-generated Gy/Ro STR remains unresolved.
A dedicated route alone does not resolve that standards question. Do not select
an unverified alternate. RFC 8506's CCA grammar does not explicitly list
Session-Binding, although its extension slot permits additional AVPs; the
reviewed sources do not establish that the authorization-session binding
rules are inapplicable to an extension or to an agent acting on behalf of
the client. Do not silently ignore that uncertainty. In the absence of an
applicable binding, sending with Destination-Host is a conservative reading
of sections 6.5 and 8.17, not a Gy/Ro-specific mandate. Obtain the destination
host and realm from the answer only after validating their association with
the selected final OCS and existing edge policy; an intermediary is not the
final OCS. If identity or routing cannot be established, do not send to an
unverified server. If a valid, safely routed STR cannot
be constructed or delivered, report the failure through the specified
payload-free diagnostic. Synthetic tests must cover the encoded header,
AVPs, routing, timeout and error answer. This choice does not establish that
an OCS accepts an STR or frees credit.

**Decision (2026-11-21)**: Follow RFC 6733 section 6.2.2's requirement to
issue an STR on proxy success-to-error conversion. The previously selected
exception suppressing the STR when Session-Binding was observed or unknown
is withdrawn: a diagnostic is not a substitute for issuing it. This resolves
the explicit no-STR policy conflict, not the interpretation of sections 6.5
and 8.17. The subsequent provisional destination decisions above explicitly
record rather than resolve that interpretation. Actual construction, routing
and delivery failures remain visible; do not equate failed delivery with OCS
cleanup. Test prior, current, absent and unparseable binding cases against
the selected policy.

**Decision (2026-11-21)**: Retain the selected 5012 plus STR policy.
Test STR delivery and failure reporting with synthetic peers, surface
delivery failures without payloads, and document the OCS dependency. Do not
synthesize a termination CCR or claim that an STR released state or credit.
No real OCS deployment is available for interoperability validation. On
conversion of a successful CCA, remove the invalid failover indication from
the forwarded error answer; do not change a received failure Result-Code.

### Alternatives for the binding conflict

The local [RFC 6733 reference](../../docs/ref_specs/rfc6733.txt) is the
primary source for this comparison. The RFC Editor errata listing contained
no entries mentioning sections 6.2.2, 6.5 or 8.17, Session-Binding or
unsolicited requests when checked; this does not prove that no other
interpretation exists.

| Alternative | Evidence and remaining problem |
|---|---|
| Withdrawn fail-closed exception | Did not send an ambiguous STR and reported failure, but section 6.2.2 still requires the proxy to issue one after success-to-error conversion. Logging is not a substitute. |
| Apply the STR bit | Selected provisionally for a valid applicable binding. Section 8.17 calls for Destination-Host when the bit is clear and forbids it when set. The clear-bit case agrees with section 6.5. For a set bit, a validated direct connection or dedicated downstream route can constrain routing without inserting Destination-Host, but does not resolve whether section 6.5 applies to this agent-generated STR. Neither the specification nor local synthetic delivery proves that interpretation. |
| Ignore the extension and send a host-addressed STR | Section 4.1 permits ignoring an unsupported informational AVP with the M bit clear, but the base AVP table marks Session-Binding M and an application's rules determine the applicable flags. This does not justify ignoring a mandatory or malformed binding, nor establish that a Gy/Ro proxy can ignore a binding it understands. |
| Use ASR or a charging request instead | Section 7 discusses alternatives for errors in answers, but it does not explicitly override section 6.2.2's STR requirement when a proxy converts success to error. A synthetic termination CCR would additionally violate the selected policy and cannot be assumed safe for credit. |
| Avoid success-to-error conversion | The conditional STR obligation in section 6.2.2 would not be triggered by an unchanged Result-Code. However, forwarding an invalid successful answer or discarding it changes the accepted invalid-answer behavior; forwarding can expose an invalid charging indication to the client, while discarding is not established by the reviewed text as compliant with section 6.2.2's answer-forwarding requirement. Neither is adopted or presented as a proven safe solution. |
| Depend on a deployment contract | Reject incompatible configuration before sending and require a deployment that does not supply the extension. This reduces exposure but cannot rule out unexpected or malformed peer answers, so it does not resolve runtime handling or prove compliance. |

No reviewed source establishes the correct STR destination handling for
every possible binding and the selected 5012 outcome under section 6.2.2.
Independent expert interpretation or a standards clarification could narrow
the uncertainty; real OCS testing remains optional and cannot settle the RFC
interpretation. Do not mark the governance gate passed based on a local
fixture or by treating a locally synthesized error as a different operation
from converting the received success.

**Clarification venue**: The IETF
[DIME group page](https://datatracker.ietf.org/group/dime/about/) identifies
the working group as concluded and lists its mailing list,
`dime@ietf.org`; its closing note says the list remains open for discussion
and errata. A public-list discussion could provide expert input but is not
itself necessarily an authoritative standards update. No clarification
request has been sent and no response has been received.

## Storage, Routing and Privacy

**Finding**: `opendsc_state_store` serializes individual operations and
offers atomic `insert_new`, but does not make multi-operation capacity,
ordering and lifecycle transitions atomic. `opendsc_backend_store` is
prior art for a serialized owner. Design owner/store supervision and
restart behavior so state, counts and late-answer generations cannot
disagree; do not assume storage survives an owner or store restart.
The existing supervisor starts the shared store before the duplicate owner
and Diameter service under `rest_for_one`; a store restart also restarts
downstream children. The duplicate owner clears its own namespace on startup.
An affinity owner must similarly define its own restart and generation
semantics without clearing unrelated state.

**Affinity owner decision**: Start a versioned serialized affinity owner
after the shared store and before the middleware duplicate owner, registry
and Diameter service in the existing `rest_for_one` tree. Store only
versioned, namespaced entries through the storage behavior; never retain
funs. On owner start clear only its namespace and reset counts. An owner
failure restarts downstream duplicate and Diameter owners, so replay state
cannot outlive a silently cleared affinity generation. Use a fresh opaque
generation token for each new association and a separate per-attempt
sequence at the serialized send-intent point; reject all responses carrying
an old token. The maintainer chose send-intent order rather than unobservable
cross-connection wire-delivery order for same-number attempts. Monotonic idle expiry,
capacity, provisional claims and answer commits are serialized by this owner.
The store remains volatile and existing sessions cannot be restored after
restart. Compared with reconstructing counts from surviving entries, clearing
the namespace avoids trusting partially completed transitions after a crash.

**Send-intent finding**: The existing encoded send-intent observation uses
OTP `eval_packet`; OTP documents that its post-function return value is
ignored. It is not established that a failed registration can prevent the
packet's transmission via a return value. The installed OTP 29.1.2 source
calls the post-function before `send_R`, does not catch its exception there,
and maps a monitored request-process exit before an attempted send to
`{error, encode}`. A pinned OTP 29.1.2 loopback probe with a synthetic
application and real TCP peer confirmed that an exception in this hook
produced `{error, encode}` and no packet at the peer; a normal hook
subsequently sent a request and received its answer. The first probe run
reached the failure checks but lacked an existing fixture dependency; the
rerun with that dependency passed. This is evidence for one initial-send
path, not for F23, resends, simultaneous attempts or Linux acceptance.

**Send-intent design**: Synchronously register a generation-scoped,
unique attempt with the affinity owner in the encoded post-function before
allowing it to return. The owner assigns the serialized sequence. If
registration fails or times out, emit a bounded payload-free diagnostic and
raise a constant, non-sensitive exception so the request process exits
before send; never depend on the ignored return value. The existing retry
classifier does not retry `{error, encode}`; preserve that behavior and
never translate registration failure to transport failover. As OTP maps
this exception and an actual encode error to the same result, diagnostics
must be emitted at the failure source, without exposing packet or session
data in either the event or the OTP crash report.

A timed-out registration may nevertheless reach the owner: pre-register a
bounded unique attempt token and its monotonic registration deadline, and
make completion and cancellation idempotent. Cancellation and registration
are serialized by the owner; a closed token or expired deadline cannot be
registered, even if cancellation arrives before the registration message.
Do not delete the closed-token evidence while a still-valid registration
could arrive. Ignore answers for closed attempts or old generations.
Cancellation must not free a shared provisional entry while other initial
attempts are active. Pre-registration is not the selected ordering point:
the sequence is assigned only in the encoded post-function. Prove initial and retransmit paths,
owner death, timeout races, cleanup, diagnostics, forbidden-target absence
and concurrent ordering with the implemented F23 fixtures on pinned Linux;
the probe alone does not close those implementation acceptance checks.

**Finding**: Existing F6 route entries select next-hop peer IDs; they do not
explicitly declare a final OCS behind an intermediary. FR-021 needs a
validated final-target association, authorization, snapshot/change
semantics and tests; an intermediary's availability alone is not proof of
the final target. Review relay AVP mutation restrictions before deciding how
destination-less traffic can be kept on the intended final OCS.

**Decision (2026-11-21)**: Declare one final OCS per explicit intermediary
route candidate. For destination-less requests, operators must configure the
intermediary's downstream route for the realm and application to the declared
OCS; OpenDSC does not add Destination-Host or independently verify downstream
delivery. Missing or mismatched declarations are ineligible. This relies on
the intermediary's configuration and cannot guarantee behavior of a
misconfigured or untrusted intermediary. Verify schema-version changes,
rollback, mixed-version handling and the existing edge checks.
The current configuration decoder accepts source schema versions 1 through 6
and normalizes them to version 6. Adding the new field requires an explicit
compatibility and rollback design; existing rejection of unknown candidate
fields means an older node cannot be assumed to accept it.

**Configuration design**: Separate the internal normalized representation
from the durable wire schema. New nodes read schemas 1-7; an old-compatible
configuration with no declaration is represented and published as schema 6
while old nodes participate. In particular, reading a schema-6 primary
must not mark it as requiring durable migration merely because the internal
representation supports schema 7. Runtime apply, exports, LKG and retained
history remain schema 6 for the coexistence phase, with the original digests
and version identities preserved. Existing F10 startup migrates documents
when `migrated` is true and allocates new versions for migrated history;
the implementation must explicitly separate normalization from that durable
migration rather than blindly incrementing its current target version.
Use F10's existing atomic publication and validation paths.

An audited operator-controlled activation of schema 7 and declarations is
permitted only after every participating node runs the new release. Older
software rejects schema 7 even without the field. For rollback after
activation, first stop changes and return *all* nodes to a complete
schema-6-compatible authority, including primary, LKG and manifest-referenced
history, using the documented audited backup/restore procedure before
starting any old binary. Do not silently remove declarations. A pre-activation
backup can lose later configuration changes; operators must review and
explicitly apply any desired compatible changes after recovery. Restore the
complete bundle consistently, with version/digest checks; do not rewrite an
immutable document under an existing version.

This is a deployment contract, not automatic cluster coordination. Old
startup can try LKG recovery after primary failure, so an operator must not
start an old node against a schema-7 authority and rely on rejection.
Rolling restart is the selected upgrade class. Implementation must test both
version directions, history, activation, restart, backup and downgrade,
failure injection, and atomic publication on pinned Linux; no mixed-version
test has yet passed.

**Finding**: Existing capture classification treats Session-Id as public
and can allow unmasked subscriber identifiers. F23's stricter requirements
therefore need application-specific handling and fail-closed tests of
actual persisted diagnostics and captures. Classify nested and unknown
charging AVPs; no clear subscriber, session, usage or authentication
markers may appear in the covered artifacts.
The merged F19 Cx implementation provides application-specific capture
classification as prior art, but its results do not establish Gy/Ro
classification or privacy coverage.

## Evidence and Alternatives Still Required

- Complete the dictionary profile and representative nested-group review;
  replace inherited definitions that do not match the selected profile.
- Resolve Session-Binding applicability and the standards interpretation of
  the selected provisional destination rules before finalizing the wire
  contract. Verify final answer construction and final-OCS routing.
- Verify the implemented encoded send-intent path on owner failures, timeout
  races, retransmission and concurrency; the probe is not feature acceptance.
- Verify schema-6 coexistence, activation and downgrade across F10 automatic
  migration, publication and history; the design is not implementation proof.
- Cover CCR/CCA, one-time events and RAR/RAA in every role with synthetic
  peers, failure/denied-target tests and privacy evidence. An independent
  implementation remains optional and is not required acceptance evidence.

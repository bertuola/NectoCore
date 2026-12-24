# F23 Protocol and Operations Contract

This is a proposed contract. It does not establish 3GPP profile conformance,
actual OCS interoperability or implementation acceptance. Standards and
remaining verification are recorded in [research](../research.md).

## Roles and edge

RFC 6733 sections 2.8.1 and 2.8.2 and RFC 8506 section 2 distinguish
transparent relay from application-aware proxy. Relay uses generic routing,
does not interpret charging AVPs for affinity or failover, preserves
application AVPs and does not create charging affinity. Generic relay route
policy can select an alternate and cannot enforce `CC-Session-Failover`;
operators requiring that guarantee use proxy or middleware. Relay still
applies admission and partner screening based on peer, realm, application
and command metadata. F23 configuration rejects application-specific route
matches for a realm configured as transparent charging relay instead of
evaluating or ignoring them. A separate capture copy may be classified
without changing the forwarded message.

Proxy and middleware apply the common edge checks before charging selection.
A request never bypasses admission, authorization, screening or live peer
eligibility. Configured final-OCS declarations identify an intermediary's
intended downstream target but do not grant authorization or verify its
actual delivery. For a request without Destination-Host the operator must
configure the dedicated downstream route; OpenDSC does not insert that AVP.

## Charging requests and answers

The proposed profile uses Application-Id 4 and must cover CCR/CCA,
one-time events and RAR/RAA, including applicable Release 19 AVPs. Inherit
only reviewed compatible AVP definitions from the available RFC 4006 inputs;
define missing or incompatible definitions and message grammars in the
profile dictionary. Test `indirect_inherits`, effective Vendor-Ids and
representative nested groups. Compare codes, types, flags, cardinalities,
conditions and grouped paths against RFC 8506 and TS 32.299 before claiming
conformance. TS 32.299 V19.0.0 cites RFC 4006, not RFC 8506.

For proxy and middleware, the lifecycle and ordering in the
[data model](../data-model.md) apply. A permitted client-addressed alternate
retains the received T flag. A node-originated transport retransmission is
marked according to RFC 6733 section 5.5.4 and remains subject to the F23
failover restriction. An unavailable affinity target with unsupported
failover produces 3002 and no alternate delivery. An unnamed initial or
destination-less alternate uses only a directly selectable OCS, including an
eligible local backend. The OCS deployment owns session context and
duplicate/out-of-sequence handling by CC-Request-Number; OpenDSC does not
transfer that context.

When capacity is exhausted, reject a new session before forwarding and return
5012 if a valid answer can be formed; existing entries are not evicted.
This is an F23 permanent-failure policy, not an RFC-mandated capacity code.
Preserve RFC 6733 error-answer flags and existing proxy information; OTP
owns transaction correlation, peer state and per-attempt timers.

## Invalid CCA and termination notification

In proxy, an invalid failover indication never updates affinity. If the
received Result-Code is a failure, forward that Result-Code unchanged
(RFC 6733 section 6.2.2). For success, convert it to 5012, include
Error-Reporting-Host and remove the invalid failover indication. Preserve
other required correlation and proxy fields; do not generate an E-bit answer
in response to an answer (RFC 6733 section 7.2). Middleware returns 5012
for an invalid backend answer where a valid error answer can be formed.
Transparent relay does not apply this application-specific policy.

The proxy must issue the selected STR to the validated answering OCS. Use
Application-Id 4 in both the header and Auth-Application-Id, the original
Session-Id, proxy origin identity, validated server realm, and
`DIAMETER_BAD_ANSWER` (3) as the F23 Termination-Cause choice. Set
Destination-Realm to the validated answering OCS's Origin-Realm. When no
applicable Session-Binding is present, or an applicable valid binding has
its STR bit clear, set Destination-Host to that OCS's Origin-Host. Validate
both identities against the selected final OCS and existing edge policy.
When an applicable valid binding has its STR bit set, omit Destination-Host
under the selected section 8.17 interpretation. When the binding is malformed
or its applicability or value is indeterminate, attempt a host-addressed STR
to the validated OCS; do not treat malformed information as a valid clear bit.
Do not deliberately suppress the STR solely for an unknown binding.
Restrict all attempts to an authorized route for that final OCS; do not retry
an unverified alternate. A hostless intermediary route requires a dedicated
downstream route for that OCS, realm and application.
Do not copy a client destination or substitute an intermediary identity for
the final OCS. An intermediary's declaration is a trusted configuration
contract, not independent proof of downstream delivery.
Use reviewed application-4 STR/STA definitions rather than sending through
the application-0 base alias. Apply existing authorization and preserve OTP
transaction ownership. If construction, safe routing or delivery fails,
emit `diameter.routing.rejected` with bounded `str_delivery_failed` reason;
do not silently report successful delivery. Do not synthesize a termination
CCR or claim that OCS state or credit was released. The applicability of
authorization-session binding to Gy/Ro and real OCS STR handling are not
established by the reviewed sources or synthetic tests. RFC 6733 section 8.17
specifies destination handling for a Session-Binding STR bit, while section
6.5 requires Destination-Host for unsolicited agent-initiated messages. Their
application to this proxy-issued STR when the bit is set, and the standards
correctness of the malformed or indeterminate fallback, remain open. The
selected destination policy is provisional, not a claim of RFC conformance. See
[research](../research.md#result-codes-and-invalid-answers).

## Observability and operations

Use the three specified charging events and existing alarms; no F23-specific
alarm is added. No session identity, subscriber identifier, charging or usage
value, authentication material, or application payload appears in logs,
traces, metrics, exports or node-managed captures. Capture classification is
application-specific and fail-closed in all capture modes, including nested
and unknown AVPs. Validate actual persisted artifacts, not just classifier
return values.

Settings, candidate declarations, state ownership, upgrade and rollback are
specified in the [data model](../data-model.md). Mixed-version deployment
must preserve schema-6 authorities while old binaries participate, not merely
omit schema-7 declarations. Independent real OCS evidence is optional and
cannot be inferred from local fixtures.

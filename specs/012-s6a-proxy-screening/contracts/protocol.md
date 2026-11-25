# F12 Protocol and Event Contract

## Request disposition

For S6a/S6d in either role, preserve the original wire message and separately
validate against the complete reviewed application dictionary. Protocol
errors that require a response take precedence over a screening discard.
Where a valid error answer is possible, construct it from the original
request using the applicable RFC 6733 error, preserve required Session-Id and
ordered incoming Proxy-Info, and include Failed-AVP when required. Never log
its content. If no valid response can be formed, discard or terminate only
as the applicable protocol requires.

Connection admission is provided by the existing registry and capabilities
exchange. Screen **every application request**, including non-S6a/S6d relay
traffic, against the originating connection partner's exact Origin-Realm,
Application-Id and command. A mismatch uses that partner's configured action;
missing authorization answers 5003 if possible, except for the precisely scoped
defaults in FR-012 and the configuration contract. No denied request is routed
or retried. Destination-host, realm and default route precedence is unchanged.
Before every send and alternate attempt, also check the candidate partner's
Destination-Realm, Application-Id and command, its captured peer revision,
admitted owner, live watchdog and capability.

Separately resolve the role from the request's destination-realm/Application-Id
mapping, defaulting to relay. Relay preserves non-routing AVPs. Proxy may
remove only the policy-approved optional AVPs, and revalidates the resulting
message before sending. If post-modification validation fails, do not send or
retry; answer the original request with a standards-compliant local error
when possible. Unknown AVPs that are permitted by the dictionary's standard
extension rules must survive unless an explicitly proven rule removes them.

The admitted ingress peer's captured `validation_mode` controls disposition
for S6a/S6d application-validator findings in either role. `strict` uses the
validation rejection behavior below. `non_strict` emits a
`diameter.validation.tolerated` warning and continues a safely decoded request
through normal admission, screening, routing and eligibility checks. A
correlated answer with a validation finding is forwarded once to the
originator without retry. This does not make the message conformant to
3GPP TS 29.272. Failures preventing safe Diameter decoding or answer
correlation remain non-tolerable in both modes. The setting does not affect
screening decisions, non-S6a/S6d applications or local backend delivery.

For both roles, OTP owns transport/FSMs, per-attempt timer, wire correlation
and Hop-by-Hop replacement. Preserve End-to-End, required Route-Record and
ordered pre-existing Proxy-Info; add/remove the node's Proxy-Info only as
permitted. Preserve the T flag and set it on a failover retransmission as
required; never eliminate duplicates. The test audit compares entire
before/after messages, not just selected AVPs.

## Answer disposition

Validate S6a/S6d answers in relay and proxy modes before delivery. A valid
answer retains the original incoming hop association and existing Proxy-Info.
In `strict` mode, discard a malformed answer. If it is correlated to an
outstanding request, terminate that original request without retry and produce
a local 5012 error under research R3 when possible; never answer the received
answer. In `non_strict` mode, a successfully decoded, correlated answer with
an application-validation finding is forwarded once and logged as tolerated;
it is not retried. A late or uncorrelated answer is always discarded and
produces no second terminal result or effect on other requests or their
established timeouts. Coordinate with F11 drain so a deadline race completes
exactly once.

The concrete error-code and E-bit/answer grammar rules must follow the
standards and OTP analysis in `research.md`, not a generic error-shaped
fallback. If an OTP callback cannot surface a malformed correlated answer
with enough context, the feature cannot pass this contract until that
limitation is resolved using supported public APIs.

## Events and alarms

Extend the generated allowlisted catalogue with stable events for:

| Event | Trigger and bounded fields |
|---|---|
| `diameter.screening.rejected` | Denied ingress request: configured partner, rule category and answer/discard action, with peer context. |
| `diameter.screening.spoofed` | Origin-Realm not authorized for the connection's partner: partner and bounded category, with peer context; no observed realm value. |
| `diameter.validation.failed` | Request, answer or modified-message validation failure: direction/stage, bounded error code and safe AVP code/vendor identifiers, with peer context. |
| `diameter.validation.tolerated` | Non-strict peer's decoded S6a/S6d request or correlated answer continued despite application-validation findings: peer, direction/stage, bounded error code and safe AVP code/vendor identifiers, with forwarding action. |
| `diameter.policy.modified` | Each applied optional-AVP removal: configured partner and rule identity plus safe AVP identifiers; debug level. |

These names are the event contract; definitions in `opendsc_log_events` and
`opendsc_log` remain the source for catalogue regeneration. Existing
`diameter.request.invalid` and routing events must not expose duplicate
payload-bearing detail. Protocol Failed-AVP may necessarily contain wire
values in the response as required by the standard, but logging those values
is forbidden. No F12 alarm definitions are added.

## Resource boundary

The service enforces an explicit finite `incoming_maxlen` for every supported
transport and retains OctetString-derived values as binaries using the pinned
OTP `string_decode` setting where supported. Oversized messages are not
forwarded, and do not crash the node. Boundary behavior, effect on CER/CEA and
transport variants, selected limit and whether a connection closes or a
message is discarded must be validated against OTP documentation and real
loopback tests; no generic protocol answer is assumed.

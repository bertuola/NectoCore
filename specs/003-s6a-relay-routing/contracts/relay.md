# F3 proposed relay and observation contract

**Status:** User-approved contract; implementation and acceptance evidence tracked in tasks.md.

The user approved the public `diameter:call/4` adapter amendment recorded in
[plan.md](../plan.md). OTP still owns encoding, transactions and timers.
Its public API refuses a relay alias, so the existing base alias carries raw
header/AVPs with explicit admitted candidates and answer-error callbacks.
Candidate selection additionally checks OTP's public connection watchdog
state and the actual exchanged application's support. The adapter adds
Route-Record and restores the incoming answer hop without a second codec
or transaction table. Raw header/AVP answers avoid both dictionary rebuilding
and the pinned OTP binary-only reply counter failure.

## Routing result matrix

Evaluate after OTP framing and minimum routing-envelope validation.

| Condition | Result | Wire effect |
| --- | --- | --- |
| Mandatory protocol error | Defining 3xxx/5xxx result or transport handling | Never replace with routing result |
| P cleared, locally unsupported application request | 3002 | Never relay; base protocol remains with OTP |
| Own identity in Route-Record | 3005 | No forwarding; before realm lookup |
| Destination-Host equals local identity | 3002 | No backend/local delivery |
| No Destination-Realm route | 3003 | No forwarding |
| Target absent, not usable, wrong application, source or visited peer | 3002 | No alternate |
| Eligible configured target | Relay | One additional Route-Record |
| Target failure or answer timeout | 3002 | No failover/retry to another target |
| Target application/protocol error answer | Preserve answer | No local result substitution |

Minimum AVP checks include Destination-Realm presence (5005), singleton
routing AVP multiplicity (5009), identity type/content (5004), and valid
header request/error flags. Check Origin-Host and Origin-Realm as required
base identities and every Route-Record identity. Malformed structures stay
within OTP's codec/error boundary; do not create an alternate decoder.
Do not treat relay unknown-command indications as invalid application
payload. Application-specific mandatory fields remain endpoint concerns.

| Aspect | Request relay | Answer relay |
| --- | --- | --- |
| Hop-by-Hop | New locally unique id | Restore source request id |
| End-to-End | Preserve | Preserve |
| Original AVPs and order | Preserve; append sender Route-Record | Preserve |
| Origin-Host/Realm | Preserve; not replaced with local identity | Preserve target identity |
| Proxy-Info | Preserve; add no local Proxy-Info | Preserve; node inserted none |
| Flags | Preserve request T/P and application semantics | Preserve received answer semantics |
| Duplicate requests | Forward each | OTP correlates each transaction |

Generated errors follow RFC 6733 sections 6.2 and 7: same incoming
identifiers, local Origin-Host/Realm, E bit for protocol errors, Session-Id
copied if present, ordered Proxy-Info preserved, and Failed-AVP where
required. Reuse/extend the existing explicit error-answer path to avoid
the pinned OTP raw Proxy-Info omission; cover errors generated after
relay failure as well as pre-routing rejection.

## Structured events

Events use the existing registry/allowlist/formatter pipeline. Keep
`diameter.request.invalid` for protocol-validation failures rather than
misclassifying them as routing decisions.

| Event | Level | Trigger |
| --- | --- | --- |
| diameter.routing.forwarded | debug | Outgoing request encoded for the selected route peer; not a delivery/answer guarantee |
| diameter.routing.rejected | warning | Locally generated routing result, including late delivery failure/timeout |

Common context is existing local identity, actual ingress configured peer,
exchanged peer identities with source, transport endpoints/role and service.
Never replace unavailable observations with claimed configuration facts.
Add `route_peer_id`, `session_id_hash`, `hop_by_hop_id`, `end_to_end_id`,
`command_code`, `application_id`, `message_origin_host`,
`destination_realm`; rejection also includes `result_code` and `reason`.
The incoming hop id is used for correlation; the route peer is an
additional field, not a replacement for ingress peer context.
Unknown/unavailable fields are null.

Reasons: `unknown_realm`, `local_destination`, `peer_unavailable`,
`application_ineligible`, `source_peer`, `visited_peer`, `own_loop`,
`delivery_failed`, `answer_timeout`, `not_proxiable`. A no-candidate result
uses `peer_unavailable`, including an application-ineligible candidate
excluded during selection. No arbitrary exception formatting.
Each local rejection emits exactly one rejection event. A send observation
may precede a later rejection; do not report the send as HSS success.

`session_id_hash` is lowercase hexadecimal SHA-256 over original Session-Id
bytes. It is not reversible masking or an authorization credential.
No raw Session-Id or application payload reaches event construction.
Only validated identities of at most 255 bytes can enter diagnostic fields;
malformed values are null. No subscriber, auth, profile or location AVP is
inspected to build context. F4 may later generalize field sensitivity policy.

The application currently installs info-level logging; debug forwarding
events are intentionally filtered in default operation. Tests attach
capturing handlers and enable debug temporarily, restoring logger state.
Do not add an unrelated log-level bootstrap setting in F3.

## Telemetry

At the same outgoing-encoding observation point, emit:

- Event: `[opendsc, routing, forwarded]`
- Measurements: `#{count => 1}`
- Metadata: `#{peer_id => ConfiguredTargetId, application => s6a | other,
  command => ulr | air | other}`

`application = s6a` represents 16777251 (including S6d); ulr/air are used
only with that application and commands 316/318 respectively. All other
values map to the literal bounded `other` atom. Peer id comes from retained
configuration, never a network AVP.
No Session-Id/hash, raw Application-Id/command, network host/realm, payload
or arbitrary reason term is permitted in telemetry metadata. There is no
exporter, metric endpoint or per-session trace in F3.

## Traceability

| Requirement | Acceptance |
| --- | --- |
| FR-001 | AS-01, AS-03, AS-05, AS-06 |
| FR-002, FR-003 | AS-01 through AS-04, AS-07 |
| FR-004, FR-005, FR-006 | AS-05 through AS-07 |
| FR-007, FR-008, FR-009 | AS-09 through AS-11 |
| FR-010, FR-011, FR-012 | AS-02, AS-08, AS-10 |
| FR-013 | AS-09, AS-11, AS-12 |
| FR-014 | AS-04 |
| FR-015 | AS-01 through AS-03 |
| FR-016 | Documentation/quality gate in SC-006 |

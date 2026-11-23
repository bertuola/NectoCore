# Feature Specification: S6a/S6d Proxy, Screening and Validation

**Feature Branch**: Not created

**Created**: 2026-11-13

**Status**: Draft; ready for planning, subject to standards verification

**Input**: Add S6a/S6d proxy behavior, per-partner screening and
anti-spoofing, dictionary validation, runtime policy configuration and
privacy-safe observability, without new alarms.

**Refinement**: [F12 increment](../../docs/increments/F12.md).

## Clarifications

### Session 2026-11-13

- Q: Which policy-driven changes should F12 allow on proxied S6a/S6d requests? → A: Remove explicitly configured optional AVPs only; reject a policy that would remove a required AVP.
- Q: How should OpenDSC choose relay or proxy mode when a request names a directly connected destination or uses the default route? → A: Use a separate realm-and-application mode mapping for every request, including direct-host and default-route requests; unmapped traffic uses relay.
- Q: What should happen when a request arrives without a usable partner screening policy? → A: Return DIAMETER_AUTHORIZATION_REJECTED (5003) when a valid answer can be formed, except when the later topology-symmetry clarification explicitly infers partner-screening allow-all; never forward a denied request.
- Q: How should partner realm permissions apply when OpenDSC sends a request to an outgoing peer? → A: Use separate inbound origin-realm and outbound destination-realm allowlists; check application and command permissions in both directions.
- Q: How much of S6a/S6d should F12 validate and proxy, beyond the Update-Location Request used in its acceptance example? → A: Support all S6a/S6d commands in the selected standards release, with standard extension handling.
- Q: What should OpenDSC do when a destination peer returns a malformed S6a/S6d answer to a proxied request? → A: Discard the malformed answer, do not retry, and return a standards-compliant local error for the original request when possible.
- Q: Should the same malformed-answer protection apply when the request uses relay mode rather than proxy mode? → A: Apply malformed-answer validation and failure handling in both relay and proxy modes.
- Q: What should happen if an AVP-removal rule cannot be proven safe for every message it might match? → A: Reject the configuration unless the rule is provably safe for its entire declared scope.
- Q: If a message becomes invalid after an AVP-removal rule is applied despite the rule's safety check, how should OpenDSC handle the original request? → A: Do not forward; fail the original request with a standards-compliant local error when possible.

### Session 2026-11-23

- Q: What is the default screening behavior when inbound and outbound realm
  topology is symmetric? → A: When `partners` is empty, derive the inbound
  realm set from enabled configured inbound peers and the outbound destination
  realm set from explicit routes with at least one enabled configured outbound
  peer candidate. Compare nonempty sets using case-insensitive exact Diameter
  identity matching. Equal sets default to allow-all at the partner-screening
  layer; asymmetric topology without a policy denies. A `default_route` is
  unbounded and cannot establish finite symmetry. With partner policies
  configured, infer the default separately for each partner from its own
  nonempty realm sets. An explicit allow-all override is scoped to one
  configured partner and its realm relationship.
- Q: How should Application-Ids and command codes appear in screening
  configuration? → A: Prefer case-insensitive string names; continue accepting
  numeric values and decimal numeric strings. Resolve command names through
  the registered dictionary and Application-Id context, reject unknown or
  ambiguous names, and preserve application scope for named commands.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Permit authorized proxy traffic (Priority: P1)

An operator selects proxy mode in a separate mapping for a supported
application and destination realm and authorizes a roaming partner. Valid
requests from that partner reach an eligible peer, while the originator
receives the corresponding answers with the required protocol information
preserved.

**Why this priority**: Roaming traffic must work without weakening the
boundaries between partners or changing fields the node is not allowed to
change.

**Independent Test**: Configure one authorized partner and an S6a route,
send an Update-Location Request (ULR), and compare the request and its answer
at both sides against the role behavior reference.

**Acceptance Scenarios**:

1. **Given** a valid ULR whose partner, origin realm, application and command
   are authorized, **When** its realm-and-application mapping selects proxy,
   **Then** it reaches an eligible peer and the answer returns to the
   originator.
2. **Given** a request with existing Proxy-Info AVPs, **When** it is proxied
   and answered, **Then** the existing Proxy-Info is preserved in order and
   returned; any Proxy-Info added by this node is removed from the returning
   answer as required by the protocol.
3. **Given** a valid authorized request and no applicable modification
   policy, **When** it is proxied, **Then** a comparison shows no changes
   other than those permitted or required for the proxy role.
4. **Given** an authorized request with relay selected, **When** it is
   forwarded, **Then** it is still authorized at the common edge and is
   changed only as permitted or required for a relay.
5. **Given** a proxy mapping and an eligible directly addressed destination,
   **When** the request is routed, **Then** that destination retains routing
   precedence and the request uses proxy mode.
6. **Given** a proxy mapping and no applicable named destination route,
   **When** the default route is used, **Then** the request uses proxy mode;
   an unmapped realm/application instead uses relay.

### User Story 2 - Deny unauthorized and spoofed requests (Priority: P1)

An operator specifies which origin realms, applications and commands each
roaming partner may use, and whether a screened request receives a configured
error answer or is discarded. Requests that do not meet that authorization,
including spoofed origins, cannot reach a destination peer.

**Why this priority**: A connected partner is not automatically authorized
to send every request.

**Independent Test**: Exercise both configured screening actions against
requests with disallowed origin realms, applications and command codes,
including a spoofed origin on an otherwise admitted connection.

**Acceptance Scenarios**:

1. **Given** a request with an origin realm not allowed for its connection's
   partner and an answer action, **When** it is received, **Then** it is not
   forwarded, receives the configured Result-Code, and produces a
   privacy-safe screening and spoofing event.
2. **Given** a request excluded by its partner's application or command
   allowlist and a discard action, **When** it is received, **Then** it is not
   forwarded, no answer is generated for that request, and the rejection is
   recorded.
3. **Given** an admitted connection without a usable partner policy and
   asymmetric or indeterminate realm topology, or an empty allowlist while
   policy is enforced, **When** an application request is received, **Then**
   it is denied and never reaches a destination peer; the originator receives
   5003 when a valid answer can be formed.
4. **Given** a policy for one partner, **When** another partner sends the
   same request without equivalent authorization, **Then** that other
   partner's request is denied.
5. **Given** a destination peer whose partner does not allow the request's
   destination realm, application or command, **When** a destination is
   selected or retried, **Then** that peer receives nothing; only peers
   authorized for all three may be selected.
6. **Given** `partners` is empty and enabled inbound peer realms exactly equal
   the finite realms of routes with enabled outbound peer candidates, **When**
   an application request uses that realm relationship, **Then** partner
   screening defaults to allow-all without a partner entry, but normal peer
   admission, validation, route existence/eligibility and loop checks remain
   in force.
7. **Given** `partners` is empty and the derived inbound and outbound realm
   sets differ, are empty or are unbounded because of a `default_route`,
   **When** an application request arrives, **Then** it is denied before
   forwarding.
8. **Given** an explicit allow-all mode on one partner policy with nonempty
   inbound/outbound realm scopes, **When** a request falls within that
   relationship, **Then** application and command screening is bypassed only
   for that partner and relationship; requests outside the realm scopes and
   requests from other partners remain subject to policy.
9. **Given** a symmetric allow-all relationship, **When** the request is
   malformed, has no eligible route or peer, targets a loop, or is unauthorized
   at peer admission, **Then** the corresponding protocol, routing, loop or
   admission guard still prevents forwarding.

### User Story 3 - Reject malformed S6a/S6d messages (Priority: P1)

An operator relies on validation to prevent malformed S6a/S6d messages from
reaching peers and to return the protocol-required error where an answer can
be constructed.

**Why this priority**: Malformed traffic must not propagate or compromise the
service.

**Independent Test**: Send messages with missing mandatory AVPs, invalid AVP
values and generated malformed encodings; observe the response, destination
peer, node liveness and validation events.

**Acceptance Scenarios**:

1. **Given** an S6a/S6d request missing a mandatory AVP, **When** it is
   received, **Then** the originator receives DIAMETER_MISSING_AVP with
   Failed-AVP information as required by RFC 6733, and no peer receives it.
2. **Given** an S6a/S6d request with an invalid AVP value, **When** it is
   received, **Then** the applicable protocol error is returned, including
   Failed-AVP when required, and no peer receives it.
3. **Given** generated malformed input including malformed headers and
   encodings, **When** it is sent, **Then** the node remains available and
   the input is not forwarded; an answer is sent only when the protocol
   permits one to be formed.
4. **Given** each S6a/S6d command defined by the selected standards release,
   **When** a valid authorized request is received, **Then** it is validated
   and can be proxied, including extensions permitted by that standard.
5. **Given** a malformed S6a/S6d answer correlated to an outstanding
   relayed or proxied request, **When** it is received, **Then** it is not
   forwarded, no retry is attempted, and the original sender receives a
   standards-compliant local error for the request when possible.
6. **Given** a malformed S6a/S6d answer that cannot be correlated to an
   outstanding request, **When** it is received, **Then** it is discarded
   without sending an answer to the answer or inventing a request.

### User Story 4 - Change policy safely at runtime (Priority: P2)

An operator updates partner screening and routing roles without publishing a
partial or inconsistent configuration, and can revert a change using the
existing configuration history.

**Why this priority**: Operational changes must not briefly authorize
unintended traffic or mix rules from different versions.

**Independent Test**: Apply valid and invalid policy changes while sending
traffic, then roll back through the existing configuration authority.

**Acceptance Scenarios**:

1. **Given** a valid updated policy, **When** it is committed, **Then** new
   requests use that complete configuration and each in-flight request uses
   one consistent configuration generation.
2. **Given** an invalid policy, unknown peer association or stale expected
   version, **When** it is submitted, **Then** the update fails visibly and
   the previous configuration remains active.
3. **Given** a previous valid policy version, **When** the operator rolls
   back, **Then** its complete contents are applied as a new configuration
   version under the existing rollback contract.
4. **Given** an authorized proxy request with an explicitly configured
   removable optional AVP, **When** the policy applies, **Then** that AVP is
   removed, all other changes comply with the role contract, and a
   privacy-safe debug event identifies the action.
5. **Given** a policy that would remove a required AVP or a protocol
   field that must be preserved, **When** it is submitted, **Then** it is
   rejected without changing the active configuration.
6. **Given** an AVP-removal policy whose safety cannot be established for
   every message in its scope, including combined effects of its rules,
   **When** it is submitted, **Then** it is rejected without changing the
   active configuration.
7. **Given** an applied removal unexpectedly produces an invalid request,
   **When** the result is validated, **Then** it is not forwarded or retried,
   the failure is recorded without payload values, and the original sender
   receives a standards-compliant local error when possible.

### Edge Cases

- An unassociated peer, absent policy, empty allowlist or unknown partner
  must not gain access through a default route or relay selection when partner
  policies are configured or topology does not establish the defined
  symmetric default.
- When `partners` is empty, topology symmetry may provide the default
  partner-screening decision only when both derived realm sets are finite,
  nonempty and equal. An empty side, no usable explicit route, or unbounded
  default route cannot imply allow-all.
- A nonempty `partners` list disables the empty-policy topology fallback.
  Each admitted peer must resolve to its own policy; an unassociated peer
  remains denied even if some configured policy or topology is symmetric.
- Role selection is independent of the selected destination: an unmatched
  realm/application defaults to relay, but remains subject to authorization
  and validation. Ambiguous duplicate mappings are invalid configuration.
- Realm matching is case-insensitive exact identity matching, not a suffix,
  substring or wildcard match.
- A request fails both validation and authorization; it is never forwarded,
  and protocol-required validation handling is not replaced by a configured
  discard where a required answer can be formed.
- A malformed header or a lost transport prevents an answer; the failure
  remains visible without inventing a success or forwarding malformed data.
- A malformed answer arrives after the original request has already
  completed, or cannot be correlated; discard it without producing another
  terminal result or sending an answer to an answer. If no request can be
  identified, its ordinary timeout and configured failover behavior remain
  in effect.
- Multiple or nested Proxy-Info AVPs, unknown permitted AVPs, and failover
  retransmissions must not lose required information or eliminate duplicates.
- A peer disconnects or a policy is changed during an in-flight request;
  existing routing and transaction rules apply using that request's
  configuration generation.
- An otherwise reachable destination peer is not authorized for the
  outgoing destination realm, application or command; it is ineligible,
  including on failover. If no eligible peer remains, existing routing failure
  behavior applies rather than forwarding to the unauthorized peer.
- Missing policy fails closed except for the precisely defined symmetric,
  finite, nonempty topology default. Migration must not treat missing or
  indeterminate realm sets as symmetric.
- Commands outside the selected S6a/S6d standards release must not be treated
  as validated by assuming that a test-only subset is complete; standard
  extensibility rules still apply to supported commands.
- An AVP removable for one command or context may be required in another;
  configuration must identify its applicable scope and be rejected unless
  removal is provably safe for every message in that scope.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The operator MUST be able to select relay or proxy behavior
  using a separate exact destination-realm and Application-Id mapping,
  independently of destination selection. F12 supports proxy selection for
  S6a/S6d; unsupported proxy mappings MUST be rejected. The mapping applies
  to direct-host, named-route and default-route forwarding; unmapped
  combinations use relay.
  Destination-realm matching is case-insensitive, conflicting duplicate
  mappings are invalid, and existing routing precedence and peer eligibility
  rules remain unchanged.
- **FR-002**: In both relay and proxy modes, the node MUST authorize the
  incoming partner against the request's Origin-Realm, Application-Id and
  command, and each candidate outgoing partner against its Destination-Realm,
  Application-Id and command. Inbound and outbound realm allowlists MUST be
  separate; application and command permissions apply in both directions.
  When partner policies exist, a peer MUST have its associated policy and a
  mismatch MUST deny by default. When `partners` is empty, the node MUST derive
  enabled inbound-origin realms from enabled inbound peer definitions and
  outbound destination realms from explicit routes with at least one enabled
  outbound peer candidate. Nonempty case-insensitive exact set equality
  defaults partner screening to allow-all within those realm sets; asymmetric,
  empty or unbounded topology MUST deny without a policy. An unauthorized
  outgoing peer is ineligible for initial selection and failover; existing
  routing failure behavior applies if no eligible peer remains.
- **FR-003**: The node MUST associate each admitted connection with its
  configured peer and partner, and detect and screen an Origin-Realm that
  does not exactly match an allowed realm for that partner, using
  case-insensitive Diameter identity comparison.
- **FR-004**: A partner screening policy MUST support an explicit rejection
  action of either an error answer with a configured valid Result-Code or
  discard. A request without a usable policy MUST fail closed unless
  `partners` is empty and finite, nonempty derived inbound/outbound realm sets
  are equal. In that case only partner screening defaults to allow-all within
  the inferred realm relationship; protocol validation, peer admission,
  routing/peer eligibility and loop protection remain mandatory. A denied
  request receives DIAMETER_AUTHORIZATION_REJECTED (5003) when a valid answer
  can be formed (RFC 6733 sections 2.9 and 7.1.5); otherwise it MUST NOT be
  forwarded.
- **FR-005**: The node MUST support and validate requests for every S6a/S6d
  command in the selected 3GPP standards release against a standards-verified
  dictionary before forwarding, including standard extension handling, return
  the applicable RFC 6733 error and Failed-AVP when required and feasible,
  and never forward malformed requests. The protocol-required error takes
  precedence over a screening discard for a malformed request when an answer
  is required and can be formed. For S6a/S6d answers in relay and proxy modes,
  the node MUST validate before forwarding; on a malformed answer it MUST
  discard the answer and emit a payload-free validation event. If the answer
  is correlated to an outstanding relayed or proxied request, the node MUST
  NOT retry that request and MUST complete it with a standards-compliant local
  error when possible. An uncorrelated answer MUST NOT affect unrelated
  requests or their existing timeout and failover behavior. The node MUST NOT
  send an answer to an answer or complete a request more than once.
- **FR-006**: Relay and proxy changes MUST conform to the single protocol
  behavior table in [project plan section 9.6](../../docs/project-plan.md#96-protocol-behaviour-by-role)
  and RFC 6733 sections 6.1-6.3 and 7. The node MUST preserve existing
  Proxy-Info and return it in answers, preserve End-to-End identifiers,
  preserve the T flag except when retransmission requires setting it, and
  MUST NOT eliminate duplicates.
- **FR-007**: Proxy mode MAY remove explicitly configured optional AVPs in
  the policy's specified message scope, only when removal preserves all
  applicable dictionary and protocol requirements. Configuration MUST be
  rejected unless each removal rule and the combined effects of applicable
  rules are provably safe for every message in their declared scope. This
  includes rules that would remove a required AVP or a protocol field that
  must be preserved. The node MUST NOT forward a message if the result of
  modification fails validation; it MUST record the failure without payload
  values, fail the original request without retry, and return a
  standards-compliant local error when possible. Policy-driven AVP addition
  and replacement are outside F12; topology hiding is excluded until F14.
- **FR-008**: Role selection, peer/partner associations, inbound origin and
  outbound destination realm allowlists, application and command allowlists,
  screening actions and supported policy actions MUST be validated and
  managed as part of the F10 runtime configuration.
  Invalid candidates MUST be rejected without partial publication; each
  request MUST use one coherent committed configuration generation.
- **FR-009**: The node MUST produce structured events for screening rejection
  with partner, rule category and action; spoofing detection with peer
  context; validation failures with bounded error details; and each applied
  modification at debug level. Events MUST NOT include application AVP
  values, offending message values, subscriber identifiers, authentication
  material or application payloads. Peer events MUST carry the existing
  required peer context, including configured or CER/CEA peer identities.
- **FR-010**: F12 MUST introduce no new alarms and MUST preserve existing
  alarm definitions and behavior.
- **FR-011**: Acceptance MUST include role-change comparisons, generated
  malformed input, negative assertions that forbidden local synthetic peers
  receive nothing, and regression evidence from local synthetic Diameter
  tests. External interoperability is optional evidence.
- **FR-012**: For a configured partner policy, omitted screening mode MUST
  infer allow-all only when its nonempty inbound-origin and
  outbound-destination realm sets are equal after case-insensitive exact
  Diameter identity normalization; otherwise the configured application and
  command policy is enforced. An   explicit `allow_all` mode MUST be scoped to that policy's associated peers
  and nonempty realm sets. If `partners` is empty, topology inference MUST use
  enabled inbound peer realms and finite explicit route realms with enabled
  outbound candidates. An empty set, asymmetric topology or `default_route`
  without a finite realm scope MUST NOT grant access by inference. No allow-all
  mode may bypass admission, application
  capabilities, message validation, route existence or peer eligibility, loop
  protection, protocol errors, management authentication or audit controls.
- **FR-013**: Application-Id and command-code configuration MUST accept
  unsigned numeric values, decimal numeric strings and documented
  case-insensitive names. Application names MUST resolve through the
  registered application configuration. Command names MUST resolve to one
  unique `{Application-Id, command code}` in the configured application
  context; unknown or ambiguous names MUST be rejected without guessing.
  Named commands MUST remain scoped to their resolved Application-Id, while
  numeric command values retain their legacy code-based meaning. The TS
  29.272 Release 19 names MUST include ULR=316, CLR=317, AIR=318, IDR=319,
  DSR=320, PUR=321, RSR=322 and NOR=323; request and answer use the same
  command code.

### Configuration, Security and Standards

The logical configuration fields, defaults, change classes and consumers
are recorded in the [F12 increment](../../docs/increments/F12.md#decisions-and-configuration).
Asymmetric or unresolvable topology without an applicable partner policy means
deny; an empty enforced allowlist grants no permission. Symmetric inferred
allow-all is limited to the configured realm relationship and does not bypass
other guards. All runtime changes follow F10 validation, versioning, atomicity,
history and rollback.

The role table is the project reference; any conflict with RFC 6733 or
3GPP TS 29.272 must be resolved against the applicable standard before
implementation. Screening categories are guided by GSMA FS.19 and the DEA
role by GSMA IR.88; specific clauses and dictionary completeness must be
verified during planning. Error diagnostics use codes and safe identifiers,
not offending values. F12 does not implement F14 topology hiding, F13 backend
delivery or F15 management interfaces.

### Key Entities

- **Partner policy**: A partner identity, its associated admitted peers,
  separate allowed inbound origin and outbound destination realms, allowed
  applications and commands in both directions, inferred screening mode,
  optional relationship-scoped allow-all override and rejection action.
- **Inferred topology**: The normalized set of enabled inbound peer realms and
  the finite set of explicit destination realms having an enabled outbound
  route candidate; it is symmetric only when both nonempty sets are equal.
- **Role selection**: A separate mapping of destination realm and application
  to relay or proxy behavior, independent of destination routing; an absent
  mapping selects relay.
- **Policy action**: Removal of a specifically identified optional AVP,
  scoped to applicable messages and associated with a proxy policy.
- **Configuration generation**: One committed F10 version containing
  mutually consistent peers, routes and policies.
- **Validation outcome**: An allow or protocol-error decision with safe,
  bounded diagnostic identifiers and no application payload.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: In all authorized ULR acceptance cases, the request reaches
  the intended eligible peer, the answer reaches the originator, and the
  role-change comparison finds no unauthorized changes.
- **SC-002**: In every tested disallowed or spoofed inbound realm,
  application and command case, and every disallowed outbound destination
  realm, application and command case, zero requests reach a forbidden peer;
  the configured answer or discard action is observed for inbound screening.
- **SC-003**: Each S6a/S6d command in the selected release has a valid
  request acceptance case; every tested missing mandatory AVP and invalid AVP
  value produces the applicable protocol error and required Failed-AVP
  information, and zero malformed test requests reach a peer.
- **SC-004**: In the defined malformed-input corpus and generated fuzz runs,
  zero malformed requests or answers crash the node or reach a peer. Every
  tested malformed answer for an outstanding relayed or proxied request is
  discarded without retry, and produces a local error when possible.
- **SC-005**: All tested invalid and stale configuration updates leave the
  prior active configuration intact; concurrent-request tests observe no
  mixed configuration generations.
- **SC-006**: All tested screening, spoofing, validation and modification
  events contain their required safe fields and no injected sensitive
  markers; the alarm catalogue remains unchanged.
- **SC-007**: Local synthetic Diameter peers complete the authorized proxy
  exchange and exercise screening and validation rejection, with outcomes
  recorded in regression tests. Optional external interoperability results
  are supplementary and are not an acceptance requirement.

## Assumptions

- F10 supplies the configuration authority; its acceptance remains open and
  is not implied by this specification. F7's external interoperability
  facilities are optional; local synthetic peers provide the required tests.
- Existing admission, routing, failover and transport behavior remain in
  effect except for F12's explicit authorization and proxy additions.
- Operators configure any necessary partner associations and policy before
  sending traffic when topology is asymmetric or cannot be inferred. For an
  empty partner list, only a finite symmetric peer/route realm topology
  provides the allow-all partner-screening default.
- Application dictionary coverage includes every S6a/S6d command in the
  applicable TS 29.272 Release 19, or the latest earlier release if it has no
  Release 19 version, and is verified before implementation; the exact
  version remains to be verified, and the existing test-only subset is not
  presumed complete.
- Permitted configured Result-Codes and exact error-answer construction must
  be verified against the applicable standards during planning.
- The standards-compliant local error for a malformed answer and handling
  where an answer cannot be correlated must be verified during planning.

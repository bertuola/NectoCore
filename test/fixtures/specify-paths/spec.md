# Feature Specification: S6a/S6d Proxy, Screening and Validation

**Feature Branch**: Not created

**Created**: 2026-11-13

**Status**: Draft; ready for planning, subject to standards verification

**Input**: Add S6a/S6d proxy behavior, per-partner screening and
anti-spoofing, dictionary validation, runtime policy configuration and
privacy-safe observability, without new alarms.

**Refinement**: [F12 increment](../../docs/increments/F12.md).

**Review baseline (2026-11-24)**: Requirements review is separate from
implementation verification. Constitution Part B's Build gates determine
completion; the nightly 80% coverage/audit report is not a Build merge gate.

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
  realm set from explicit routes with at least one enabled configured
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

### Session 2026-11-24

- The maintainer confirmed that outbound destination-realm inference counts
  any enabled configured peer referenced by an explicit route, regardless of
  connection direction. `inbound` means the remote peer opens the connection;
  `outbound` means OpenDSC opens it. Either connection carries requests and
  answers in both directions. Traffic direction is not connection direction.
- `screening_mode` is an optional partner field: `enforce` always checks the
  application/command lists; `allow_all` bypasses only those lists within
  nonempty configured realm scopes. Omission infers allow-all only for equal,
  nonempty realm sets; otherwise it enforces the lists. A nonempty partner
  list never authorizes unassociated peers.
- The maintainer selected peer-level S6a/S6d validation modes: omitted mode
  means `strict`; `non_strict` records validator findings and permits a
  successfully decoded message to continue. The mode applies to messages
  received from that peer, including requests and correlated answers. It does
  not relax decoding, answer correlation, admission, partner screening,
  routing eligibility or loop protection. This is an explicit
  interoperability policy, not a claim that forwarded messages conform to
  3GPP requirements.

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
including a spoofed origin on an otherwise admitted connection. Also verify
FR-013 name normalization and round-trip presentation through native export
and the existing F15 configuration-version REST/CLI reads.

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
   the finite realms of routes with enabled peer candidates, irrespective of
   connection direction, **When**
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
10. **Given** a supported configuration containing registered application
    aliases, dictionary command names, legacy numeric commands and unknown
    numeric IDs, **When** the operator reads it through native export or the
    existing F15 configuration-version REST/CLI operations, **Then**
    unambiguous aliases and scoped command names are presented while legacy
    and unknown numeric values remain numeric; re-import preserves the same
    numeric identities and stored history/digests, without adding an endpoint
    or writer.

### User Story 3 - Validate S6a/S6d messages by peer policy (Priority: P1)

An operator selects strict validation by default and may explicitly configure
a peer to tolerate decoded S6a/S6d validation failures for interoperability.
Strict peers reject malformed messages; non-strict peers produce a warning
and allow a safely decoded, correlated message to continue.

**Why this priority**: Operators need strict protocol enforcement by default,
with a bounded way to interoperate with known peers that send non-conforming
application messages.

**Independent Test**: Send the same S6a/S6d validation failures from strict
and non-strict synthetic peers. Verify rejection versus warning-and-forward,
and verify that malformed Diameter framing, uncorrelated answers and unrelated
authorization/routing failures remain blocked in both modes.

**Acceptance Scenarios**:

1. **Given** an S6a/S6d request missing a mandatory AVP from a peer whose
   mode is omitted or `strict`, **When** it is received, **Then** the originator
   receives DIAMETER_MISSING_AVP with Failed-AVP information as required by
   RFC 6733, and no peer receives it.
2. **Given** an S6a/S6d request with an invalid AVP value from a peer whose
   mode is omitted or `strict`, **When** it is received, **Then** the
   applicable protocol error is returned, including Failed-AVP when required,
   and no peer receives it.
3. **Given** generated malformed input including malformed headers and
   encodings, **When** it is sent, **Then** the node remains available and
   input that cannot be safely decoded is never forwarded in either mode; an
   answer is sent only when the protocol permits one to be formed. Safely
   decoded application-validator failures follow the peer's configured mode.
4. **Given** each S6a/S6d command defined by the selected standards release,
   **When** a valid authorized request is received, **Then** it is validated
   and can be proxied, including extensions permitted by that standard.
5. **Given** a malformed S6a/S6d answer correlated to an outstanding
   relayed or proxied request from a peer whose mode is omitted or `strict`,
   **When** it is received, **Then** it is not forwarded, no retry is
   attempted, and the original sender receives a standards-compliant local
   error for the request when possible.
6. **Given** a malformed S6a/S6d answer that cannot be correlated to an
   outstanding request, **When** it is received, **Then** it is discarded
   without sending an answer to the answer or inventing a request.
7. **Given** a peer with no `validation_mode` or with `validation_mode:
   strict`, **When** it sends an S6a/S6d message rejected by application
   validation, **Then** strict handling applies: the request is not forwarded,
   or the correlated answer is discarded without retry and the original
   request receives the local error when possible.
8. **Given** a peer with `validation_mode: non_strict`, **When** it sends a
   successfully decoded S6a/S6d request rejected by application validation,
   **Then** OpenDSC emits a payload-free tolerated-validation warning and
   continues through normal admission, screening and routing checks.
9. **Given** a peer with `validation_mode: non_strict`, **When** it returns a
   successfully decoded but application-invalid answer for an outstanding
   request, **Then** the answer is forwarded once to the originator without
   retry; the warning identifies the validator finding without exposing AVP
   values.
10. **Given** a message that cannot be decoded safely, an answer that cannot
    be correlated, a denied peer/partner, or a request with no eligible route,
    **When** `validation_mode` is `non_strict`, **Then** the existing hard
    failure still prevents forwarding and does not create an answer to an
    answer.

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
  discard where a required answer can be formed when the source peer is strict.
- A `non_strict` peer does not relax partner screening, admission, route
  eligibility, loop checks, protocol transaction correlation or message-size
  limits; it only changes disposition for decoded S6a/S6d application
  validator findings.
- A mode omitted from a peer in a supported configuration document defaults
  to `strict`. Unsupported pre-release configuration formats are rejected by
  F10 without migration or rewrite. A mode change during a transaction does
  not mix configuration generations for that transaction.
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
  mismatch MUST deny by default. The exact empty-partner and per-policy
  topology inference rules are defined
  in FR-012. An unauthorized outgoing peer is ineligible for initial selection
  and failover; existing routing failure behavior applies if no eligible peer
  remains.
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
- **FR-005**: The node MUST validate requests and answers for every S6a/S6d
  command in the selected 3GPP standards release against a standards-verified
  dictionary, including standard extension handling. Each peer's optional
  `validation_mode` MUST be `strict` or `non_strict`; omission MUST mean
  `strict`. In strict mode, a validator-rejected request MUST NOT be forwarded
  and receives the applicable RFC 6733 error and Failed-AVP when required and
  feasible. A malformed correlated answer MUST be discarded without retry,
  and the original request MUST receive the standards-compliant local error
  when possible. Protocol-required request errors take precedence over a
  screening discard when an answer is required and can be formed.

  In `non_strict` mode, a successfully decoded S6a/S6d request or correlated
  answer received from that peer MAY continue despite a failure reported by
  the application validator. OpenDSC MUST still emit a payload-free warning
  that distinguishes tolerated-and-forwarded messages from rejected ones.
  Non-strict handling MUST NOT permit a message that cannot be safely
  decoded, an uncorrelated/late answer, an unauthorized peer or partner, a
  denied request, an ineligible route target or a loop. It MUST NOT change
  request correlation, retry, timeout or exactly-once behavior. It applies
  only to S6a/S6d relay/proxy traffic, not other applications or local
  middleware delivery. Forwarding under this mode is an explicit
  interoperability exception and MUST NOT be described as standards
  compliance.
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
  screening actions, per-peer `validation_mode` and supported policy actions
  MUST be validated and managed as part of the F10 runtime configuration.
  Invalid candidates MUST be rejected without partial publication; each
  request MUST use one coherent committed configuration generation.
- **FR-009**: The node MUST produce structured events for screening rejection
  with partner, rule category and action; spoofing detection with peer
  context; validation rejection and tolerated validation with bounded error
  details; and each applied modification at debug level. A tolerated event
  MUST identify the configured peer, message direction, application,
  command, safe AVP code/vendor identifiers and the forwarding action.
  Events MUST NOT include application AVP values, offending message values,
  subscriber identifiers, authentication material or application payloads.
  Peer events MUST carry the existing required peer context, including
  configured or CER/CEA peer identities.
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
  command policy is enforced. Explicit `screening_mode: enforce` MUST retain
  list enforcement even for equal realm sets. Explicit `allow_all` MUST be
  scoped to that policy's associated peers and nonempty realm sets.
  If `partners` is empty, topology inference MUST use enabled inbound peer
  realms and finite explicit route realms with enabled candidates, regardless
  of connection direction. An empty set, asymmetric topology or any configured
  `default_route` MUST NOT grant access by inference: the current default-route
  schema has no finite realm scope. No allow-all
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
  Configuration reads through native export, CLI and REST MUST present
  unambiguous registered application aliases and dictionary request names. A scoped
  command is presented as an object with `application_id` and `command_code`;
  both fields accept numbers, decimal strings or case-insensitive names.
  Durable state retains numeric identities. Legacy unscoped numeric commands
  and unknown numeric IDs MUST remain numeric on round-trip, rather than
  changing their scope. An ID with case-insensitively colliding aliases also
  stays numeric on presentation; ambiguous name input is rejected.
  Name/decimal-string inputs are bounded to 1024 bytes.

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
delivery, or new F15 management endpoints, authentication, RBAC or audit
behavior. FR-013 defines name normalization and presentation for native
exports consumed by the existing F15 configuration-version REST/CLI reads;
F15 retains ownership of those interfaces and their access controls.

### Key Entities

- **Partner policy**: A partner identity, its associated admitted peers,
  separate allowed inbound origin and outbound destination realms, allowed
  applications and commands in both directions, inferred screening mode,
  optional relationship-scoped allow-all override and rejection action.
- **Inferred topology**: The normalized set of enabled inbound peer realms and
  the finite set of explicit destination realms having an enabled route
  candidate, regardless of connection direction; it is symmetric only when
  both nonempty sets are equal and no default route is configured.
- **Role selection**: A separate mapping of destination realm and application
  to relay or proxy behavior, independent of destination routing; an absent
  mapping selects relay.
- **Policy action**: Removal of a specifically identified optional AVP,
  scoped to applicable messages and associated with a proxy policy.
- **Configuration generation**: One committed F10 version containing
  mutually consistent peers, routes and policies.
- **Validation outcome**: An allow, strict rejection or non-strict tolerated
  finding with safe, bounded diagnostic identifiers and no application
  payload.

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
  request acceptance case; in omitted/strict mode, every tested missing
  mandatory AVP and invalid AVP value produces the applicable protocol error
  and required Failed-AVP information, and zero validator-rejected requests
  reach a peer.
- **SC-004**: In the defined malformed-input corpus and generated fuzz runs,
  zero messages that cannot be safely decoded or correlated crash the node or
  reach a peer in either validation mode. In strict mode, validator-rejected
  requests and answers are not forwarded. In non-strict mode, only
  successfully decoded S6a/S6d validator-rejected messages from the configured
  peer may be forwarded, and each produces a tolerated-validation warning.
- **SC-009**: An omitted peer validation mode behaves exactly like `strict`;
  changing one peer to `non_strict` does not alter another peer's disposition,
  partner screening, route eligibility or non-S6a/S6d traffic. Applying or
  rolling back a mode update leaves each in-flight request on one coherent
  configuration generation.
- **SC-005**: All tested invalid and stale configuration updates leave the
  prior active configuration intact; concurrent-request tests observe no
  mixed configuration generations.
- **SC-006**: All tested screening, spoofing, validation and modification
  events contain their required safe fields and no injected sensitive
  markers; the alarm catalogue remains unchanged.
- **SC-007**: Local synthetic Diameter peers complete the authorized proxy
  exchange and exercise screening, strict validation rejection and non-strict
  tolerated forwarding, with outcomes recorded in regression tests. Optional
  external interoperability results are supplementary and are not an
  acceptance requirement.
- **SC-008**: Build completion requires the pinned fast tier in
  `docs/development/testing.md`: core format, warning-fatal compile, xref,
  product EUnit/CT and management format/compile/test. Nightly results are
  reviewed and recorded separately; failures are not passes but do not block
  Build merging. Release-tag requirements remain separate.

## Requirements review and closure criteria

### Screening decision and topology boundaries

For an empty `partners` list, derive the origin set from enabled configured
`inbound` peer realms, and the destination set from explicit route realms
with at least one referenced enabled peer. Disabled, missing or unreferenced
peers cannot establish destination scope. Connection direction does not
restrict a route target. This is a configured-topology calculation, not a
live-connectivity calculation; connection loss makes a target ineligible but
does not silently widen or replace the configured scopes.

| Situation | Partner-screening requirement |
|---|---|
| Empty partners; finite, nonempty equal sets; no default route | Permit within both inferred realm scopes only. |
| Empty partners; unequal/empty sets or any default route | Deny; 5003 at ingress when a valid answer can be formed. |
| Nonempty partners; peer has no association | Deny; another partner's symmetry never supplies a fallback. |
| Associated policy; omitted mode; equal nonempty sets | Bypass application/command lists only inside that policy's realm scopes. |
| Associated policy; omitted mode; unequal/empty sets, or explicit `enforce` | Check each realm, application and command list; absent/empty lists deny. |
| Associated policy; explicit `allow_all` | Require both nonempty realm scopes, match the applicable realm, and bypass only application/command lists. |
| Invalid mode, unknown association or empty realm scope with explicit allow-all | Reject the entire configuration candidate before publication. |

Acceptance covers exact mixed-case matches, nonmatching suffixes, disabled
targets, default routes, inbound-connected route targets, non-S6a requests,
unassociated peers, and explicit enforcement on a symmetric policy. Initial
and retry targets must satisfy the captured decision and current authority's
authorization/revision guards; authority failure never falls back to a
startup policy. A rollback publishes a new version, not an old version number.
No default grants route existence, capabilities, live admission or loop access.

### Validation and wire evidence

The eight command pairs and authoritative clauses are fixed by research R1:
ULR/ULA 316, CLR/CLA 317, AIR/AIA 318, IDR/IDA 319, DSR/DSA 320,
PUR/PUA 321, RSR/RSA 322 and NOR/NOA 323. Each remaining predicate uses
the [current verification register](research.md#current-verification-register)
to distinguish confirmed rules from unresolved applicability.

A predicate closes only with its source release/clause, request/answer and
group path, observable or trusted inputs, permitted and prohibited states,
specific result/Failed-AVP rule, focused valid/invalid tests and local wire
evidence. Cover each affected command and role, absence and invalid values,
alternative groups, recursive nesting and interacting conditions. Every
invalid request test observes zero delivery to every initial and failover
target when its ingress peer is strict. For non-strict peers, tests must
identify the exact validator-rejected message that is forwarded and prove
admission, screening, routing and loop guards still hold. Strict malformed
correlated answers are discarded, produce local 5012 for the original request
when possible, and never trigger retry; 5012 is the documented local policy,
not an RFC-mandated mapping. Non-strict correlated answers are delivered once
without retry and produce a tolerated-validation warning. Uncorrelated/late
answers are always discarded, produce no new terminal result and leave
unrelated timers and retry state unchanged. Generated header/encoding
failures separately prove node liveness and no forwarding in both modes, even
when no valid answer can be formed.

RAT-Type and QCI membership are resolved by research's dated domain reviews;
context-specific applicability is separate. Missing trusted sender type,
immediate-use intent, RAT selection or subscriber history cannot be inferred
from adjacent peer type or plausible AVPs. An unresolved rule remains visibly
open with its closure inputs; documenting it does not establish full semantic
validation or permit claiming FR-005 complete.

Removal acceptance covers each command in the root-DRMP proof profile, all
applicable rule combinations and repeat occurrences. Required, protected,
unknown and nested paths reject the candidate. Injected invalid post-removal
output produces zero forwards/retries and a protocol-valid local error where
possible. Whole-message comparisons cover original Proxy-Info order,
End-to-End identifiers, permitted unknown extensions, Route-Record and T-bit
behavior across direct-host, realm and default routing in both roles.
Forward duplicate requests as required by RFC 6733; duplicate/late answers
cannot complete the original request twice.

### Privacy, ownership and completion evidence

FR-009/SC-006 apply to validation, screening, malformed answers, exceptions,
status reports and evidence artifacts alike. Inject synthetic sensitive
markers and require zero occurrences in operational logs, traces, exports
and crash diagnostics; retain safe codes/vendor IDs and configured identities.
Authentication vectors/keys are never retained in clear, even if synthetic.
Wire assertions may examine synthetic Failed-AVP in memory; published evidence
contains case names and sanitized outcomes, not payload dumps.

The implementation author owns code/tests and task evidence; the standards
reviewer owns clause/applicability decisions; the maintainer owns requirements
decisions and phase acceptance; the acceptance runner records exact commands,
versions and outcomes. Names are recorded when those reviews/runs occur, not
invented here. Each convergence phase gets its own checkpoint; older task
markers or subset results cannot close a wider task.

Build and nightly/release evidence follow the
[plan's evidence contract](plan.md#phase-scoped-evidence-contract).
Tasks define the closure/alias map. Requirements checklist completion means
these criteria are testable and consistent, not that their code, standards
investigation, full test run or nightly report has passed.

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
  selected TS 29.272 V19.6.0 Release 19. Research R1 records the reviewed
  dictionary inventory; the test-only subset is not presumed complete.
- Permitted configured Result-Codes and exact error-answer construction must
  follow research R3 and require schema and local-wire evidence.
- The standards-compliant local error for a malformed answer and handling
  where an answer cannot be correlated follow research R3; remaining
  semantic applicability is tracked in the current verification register.
- Per-peer `validation_mode` is an explicit interoperability control:
  omitted means `strict`; `non_strict` permits decoded S6a/S6d validator
  findings to continue with a warning but does not permit undecodable or
  uncorrelated messages. It is not a waiver of TS 29.272 conformance.

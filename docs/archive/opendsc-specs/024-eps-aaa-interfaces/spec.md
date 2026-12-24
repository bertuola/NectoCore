# Feature Specification: EPS AAA Interfaces

**Feature Directory**: `024-eps-aaa-interfaces`

**Created**: 2026-11-21

**Status**: Refinement recovery reconciled and accepted by project maintainer
Stefano Bertuola on 2026-11-22. Planning may proceed; implementation remains
blocked until standards and dependency verification gates pass.

**Input**: Add TS 29.273 SWx, S6b, SWm and SWd in relay, proxy and
middleware roles. Support SWx authentication-vector exchanges, S6b PDN GW
registration and multi-round SWm EAP, including roaming via SWd. Apply
screening and topology hiding at the roaming border and protect
authentication material in logs and captures.

**Refinement**: [F24 increment brief](../../docs/increments/F24.md).
The brief did not meet the project-plan definition of ready before this
specification was created. Its Principle XIII recovery is recorded and
accepted in the increment brief. This acceptance does not waive remaining
standards or dependency gates.

## Clarifications

### Session 2026-11-21

- Q: Which access modes should F24 cover for PDN gateway registration over
  S6b? → A: PMIPv6 and GTPv2 identity updates; defer DSMIPv6.
- Q: On the roaming connection, should OpenDSC operate between an existing
  3GPP AAA proxy and AAA server, or replace the AAA proxy itself? → A:
  OpenDSC is a separate intermediary; the existing 3GPP AAA proxy retains
  its responsibilities.
- Q: What should happen when a roaming route requires identity hiding that
  a transparent relay cannot perform? → A: Reject incompatible relay traffic;
  use a compatible proxy or middleware role. Subsequent recovery extended
  the route-level unavailability requirement to proxy and middleware too:
  no role is approved without independent compatibility evidence.
- Q: How should OpenDSC route successive rounds of an EAP authentication
  exchange? → A: Use existing Diameter routing without adding an EAP-specific
  server association; OpenDSC does not guarantee that all rounds reach the
  same server.
- Q: How should F24 obtain the topology-hiding capability that roaming
  acceptance requires? → A: Require F14's capability before F24 acceptance;
  F24 adds the SWd-specific rules.

In subsequent readiness recovery, the user superseded the earlier rejection
of all SWm `ALL_SESSION` redirects and permitted the RFC 6733 temporary
session-keyed redirect cache. At capacity, new redirect-dependent work fails
without evicting live entries; capacity is reserved before forwarding an
SWm request that could create a new entry. The cold per-node cache limit
defaults to 100000, allows 1..1000000, and counts live entries and
reservations. This does not add general EAP server affinity.
The user extended the protected SWd route-level safeguard to proxy and
middleware as well as relay; no role has a demonstrated qualifying protected
deployment yet.

### Session 2026-11-22

- Q: Which shared dictionaries should F24 use? → A: Reuse reviewed TS 29.273
  application dictionaries and only explicitly reviewed shared definitions
  from RFC 4072, RFC 7155, RFC 5779 and RFC 5778. RFC 4072 and its NAS
  inheritance cover Diameter EAP and shared NAS AVPs; RFC 5779 and RFC 5778
  do not define a separate application ID or command code.
- Q: How should authentication data and EAP be classified? → A: Mark
  `EAP-Payload`, `EAP-Reissued-Payload`, `EAP-Master-Session-Key`,
  `EAP-Key-Name`, SWx vector and authentication-data AVPs and nested
  occurrences as `authentication_material`; they must never be emitted in
  clear or exposed by an unmasked capture.
- Q: How should protected SWd operate? → A: SWd has no separate application
  ID; it uses the underlying SWm or S6b procedure. Keep the AAA proxy
  separate and stateful, and keep protected relay, proxy and middleware
  routes unavailable until role-compatible screening and hiding is
  independently established.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Exchange authentication vectors (Priority: P1)

As an operator, I need an AAA server to exchange security information with
an HSS through OpenDSC, so that the requesting service receives the required
authentication vectors without exposing them in diagnostics.

**Independent Test**: Synthetic AAA and HSS peers complete an SWx
Multimedia-Authentication-Request/Answer exchange through each applicable
role; inspect the answer and node-managed diagnostic outputs.

**Acceptance Scenarios**:

1. **Given** an authorized SWx route, **When** the AAA server requests
   security information, **Then** the HSS receives the request and its answer
   reaches the requester with the synthetic authentication vector intact.
   Verify command 303, application ID 16777265, the required
   `Vendor-Specific-Application-Id`, and requested and delivered vector
   counts. A successful answer with zero delivered vectors has no
   authentication-data group; base and SWx-specific errors remain distinct.
2. **Given** a middleware backend serving the request, **When** that backend
   needs an SWx exchange, **Then** it can originate the exchange through the
   node and receive its result; failures are visible.
3. **Given** a distinctive synthetic vector, **When** logs, traces, metrics,
   exports and node-managed captures are examined, **Then** the vector never
   appears in clear, including during an authorized unmasked capture.
4. **Given** distinctive synthetic subscriber, UE address and location
   markers, **When** logs, traces and a default capture are examined,
   **Then** none appears in clear. An authorized unmasked capture may expose
   those markers only under the existing bounded and audited exception;
   authentication markers remain protected.
5. **Given** an unmasked capture is requested, **When** administrator
   authorization or the required audit record is unavailable, **Then**
   the capture does not start and the failure is visible.

### User Story 2 - Register a PDN gateway (Priority: P1)

As an operator, I need a PDN gateway to complete S6b registration with the
AAA service in direct and roaming deployments, so that the selected access
flow can proceed.

**Independent Test**: Synthetic PDN GW and AAA peers complete PMIPv6 and
GTPv2 identity updates in direct and roaming topologies and receive
correlated answers.

**Acceptance Scenarios**:

1. **Given** an authorized direct route, **When** the PDN GW sends a valid
   registration request for either supported mode, **Then** the intended
   AAA peer receives it and the answer returns to the PDN GW.
2. **Given** an authorized roaming route, **When** registration for each
   supported mode follows its SWd leg, **Then** the intended AAA service
   receives it and the answer returns through the protected border.
3. **Given** an unauthorized or unavailable destination, **When** the
   registration is attempted, **Then** the failure is visible and no
   forbidden peer or backend receives it.
4. **Given** a first authorization request for an APN uses a PDN GW
   identity without an FQDN and an authorized direct relay route, **When**
   it crosses the node, **Then** the identity and the accompanying
   visited-network identifier reach the intended AAA service unchanged.
5. **Given** either supported mode, **When** the AAA service returns a
   successful answer or an authorization rejection, **Then** the requester
   receives the result and success is not reported for the rejection; a
   successful answer retains the authorized feature and session timeout.
6. **Given** an AAA redirect with an ordered target list, **When** the
   redirect is handled according to the reviewed role-specific procedure,
   **Then** only an eligible listed target is selected in the required order,
   rather than a generic failover target.
7. **Given** a successful non-emergency PMIPv6 authorization, a successful
   GTPv2 authorization, or a successful emergency authorization, **When**
   the applicable answer crosses the node, **Then** the PMIPv6 profile is
   preserved, a GTPv2 answer can omit it, and an emergency answer omits it.
   Preserve the conditional static QoS profile on initial attach when
   requested and supplied, including template value zero, without inserting
   one when the request or success precondition is absent. Preserve a valid
   emergency request without QoS capability and do not invent that capability
   in a GTPv2 request.

### User Story 3 - Relay a multi-round EAP exchange (Priority: P1)

As an operator, I need an untrusted-access gateway and an AAA service to
exchange multiple rounds of SWm Diameter EAP, including roaming, so that the
access flow can continue without exposing EAP payloads.

**Independent Test**: Synthetic ePDG and AAA peers complete at least two
scripted request/answer rounds in direct and roaming topologies; compare
the transmitted EAP bytes and inspect diagnostic outputs.

**Acceptance Scenarios**:

1. **Given** an authorized direct SWm route, **When** the peers perform a
   multi-round exchange, **Then** each correlated answer returns and required
   session and EAP information remains intact in transit, including `State`
   AVPs returned by the synthetic access device in the next request. Later
   requests addressed to a specific home server carry its `Destination-Host`
   and the applicable `Destination-Realm`; the intended destination is
   preserved in transit. Verify `AUTHORIZE_AUTHENTICATE`, the request EAP
   payload and the synthetic master-session key in a successful answer.
2. **Given** an authorized roaming route, **When** the same exchange crosses
   the SWd leg, **Then** the intended AAA service receives each applicable
   round with the visited-network identifier and the answers return through
   the protected border.
3. **Given** distinctive synthetic EAP payloads, **When** node-managed
   diagnostics and captures are examined in both capture modes, **Then**
   none of those payloads or synthetic EAP key and reissued-payload markers
   appears in clear.
4. **Given** a home-server failure interrupts authentication, **When** the
   synthetic access device starts a new authentication with an alternate
   server, **Then** the restarted exchange can proceed over an authorized
   route without claiming the interrupted exchange resumed.
5. **Given** a repeated request with the T flag set, **When** it is routed
   in relay or proxy mode, **Then** the duplicate is forwarded without
   elimination and the T flag remains set.
6. **Given** middleware duplicate handling is enabled, **When** an eligible
   duplicate arrives at the local backend path, **Then** the existing F13
   duplicate policy applies instead of the relay/proxy forwarding rule.
7. **Given** a non-fatal EAP answer carries `EAP-Reissued-Payload`, **When**
   it is forwarded, **Then** its contents remain intact on the wire and
   are absent in clear from node-managed diagnostics and captures.
8. **Given** the ePDG recovery procedure sends
   `AAA-Failure-Indication` after the applicable redirect, **When** the
   request is routed, **Then** OpenDSC preserves that AVP without claiming
   to perform the endpoint's session termination or restart.
9. **Given** a request with T clear receives an error answer on its first
   attempt, **When** an authorized retry is made, **Then** that answer alone
   does not cause the node to set T. An unanswered request retried after
   connection failure sets T; an incoming T flag remains set (RFC 6733
   section 3).
10. **Given** a later round addressed to a specific home server, **When**
    routing falls back through another authorized peer, **Then** the
    destination remains that server; if the route cannot reach it, no
    different home server receives the round as a continuation.
11. **Given** a valid SWm redirect carries the `ALL_SESSION` hint and has
    an authorized reachable listed host, **When** it is handled, **Then**
    the receiver uses an authorized listed host in the specified order and
    the temporary session-keyed redirect route follows its advertised maximum
    lifetime and is removed when the host becomes unreachable. Verify route
    precedence, expiry and zero delivery to an unlisted host. The
    role-specific procedure and ePDG recovery interaction remain subject to
    standards review.
12. **Given** live entries and in-flight reservations fill the redirect
    cache, **When** an SWm request could create a new entry, **Then** it fails
    visibly before its first send without evicting a live entry, even if the
    server would have returned a non-redirect answer. Reservations are
    acquired and converted atomically, count against capacity, and are
    released when no new entry is needed or an attempt fails. Exercise
    concurrent requests at the limit and verify a bounded
    `redirect_cache_full` routing event without session or redirect values.
    At capacity one, exercise an `ALL_SESSION` redirect followed by a
    possible redirect with another nonzero usage; the next send must not be
    admitted without the required reservation. The first reservation alone
    does not establish capacity for the chain. The protocol failure response and
    chained redirects remain subject to standards review.

### User Story 4 - Protect the roaming border (Priority: P1)

As a roaming-border operator, I need configured partner screening and topology
hiding to protect SWd traffic, so that disallowed traffic and internal
identities are not exposed across the border.

**Independent Test**: Exercise an authorized roaming exchange and rejected
variants with synthetic partner peers, inspecting both directions and
confirming that forbidden peers receive nothing.

**Acceptance Scenarios**:

1. **Given** an enabled partner policy and a compatible role, **When**
   permitted traffic crosses the border, **Then** screening and the reviewed
   identity transformations apply, return traffic is restored where required,
   and the exchange completes.
2. **Given** screening rejects a request, or required hiding is unavailable
   or incompatible with the selected role, **When** the request is processed,
   **Then** it is not forwarded unprotected or delivered to a backend, and
   the failure is visible.
3. **Given** an unresolvable hidden identity, **When** return traffic needs
   that identity, **Then** the traffic is not forwarded using an unverified
   identity and the failure is visible.
4. **Given** required hiding cannot be reconciled with relay transparency,
   **When** the protected relay route is assessed, **Then** the entire route
   remains unavailable and no forbidden peer or backend receives traffic.
5. **Given** capture data cannot be classified or safely redacted, **When**
   it is processed, **Then** unsafe capture data is not published and
   Diameter processing continues independently.
6. **Given** a protected SWd exchange uses a session identity safe to expose,
   **When** its requests and answers cross the border, **Then** `Session-Id`
   remains byte-for-byte unchanged throughout the session.
7. **Given** an SWd `Session-Id` would expose an internal host or cannot be
   checked safely, **When** it is processed in any role, **Then** the affected
   traffic is rejected without rewriting it or delivering it to a forbidden
   peer or backend.
8. **Given** a protected outbound SWd request is forwarded by a relay or
   proxy, **When** the node appends a `Route-Record`, **Then** the entry
   remains the ingress peer's capabilities-exchange identity. If that
   identity would expose a configured internal host or cannot be checked
   safely, the request is rejected without delivery to a forbidden peer.
9. **Given** compatible border protection cannot be independently established
   for a protected SWd route or middleware path, **When** either a message
   with an unrecognized extension or one without it uses that route or path,
   **Then** neither is delivered to a forbidden peer or backend; the
   route-level failure is visible. Apply the applicable AVP and role rules;
   a relay must not reject only because the extension is unrecognized.
10. **Given** a protected outbound SWd message contains a recognized
    infrastructure address, including in `MIP6-Agent-Info`, **When** it
    exposes a configured internal infrastructure address or cannot be
    checked safely, **Then** it is rejected before forbidden delivery with
    a bounded, address-free reason. A safe address remains unchanged;
    when two are present, one unsafe address rejects the whole message,
    while two safe addresses remain unchanged. Exercise gateway addresses
    nested in `APN-Configuration` and trace collection addresses in
    `Trace-Info/Trace-Data`; a UE `Served-Party-IP-Address` is not an
    infrastructure address. This does not approve address translation or
    bypass the protected SWd route-level safeguard.

### Edge Cases

- An SWx or SWm message contains malformed or missing required data; no
  forbidden target receives it and a valid protocol error is returned when
  one can be formed. An unrecognized extension is not automatically a relay
  error (RFC 6733 section 4.1).
- TS 29.273 tables 7.2.3.1/1, 7.2.3.1/2, 8.2.3.0/1 and 9.2.3.2.1/1
  state that if an applicable AVP's M bit is clear, the receiver shall not
  return a rejection whether or not it understands the AVP. This includes
  the selected direct SWx exchange. Review security-policy handling in every
  applicable role against those rules.
- An error answer can itself disclose topology through `Session-Id`,
  `Failed-AVP` or `Proxy-Info`, including nested and opaque values.
  RFC 6733 sections 6.2 and 7.1.5 require those fields in applicable cases;
  section 6.2 also requires a locally generated answer to preserve the
  request's `Proxy-Info` order, and section 6.7.4 treats another node's
  `Proxy-State` as opaque. Do not send an unsafe error, silently remove
  required fields or alter foreign proxy state; verify a standards-compatible
  failure path before approving protected traffic.
- A selected peer, backend, screening service or hiding capability is
  unavailable; the result is visible and required border protection is not
  bypassed.
- A backend times out or returns an invalid answer; the requester receives a
  valid failure when possible and no invalid answer is reported as success.
- A later EAP round arrives after a peer failure, an interrupted exchange,
  or a repeated request; existing role-specific routing and duplicate
  policies apply, not a charging-affinity policy. RFC 4072 section 2.2
  requires authentication to restart if an interrupted session is directed
  to an alternate home server; the access device and server own their
  endpoint behavior.
- A capture contains unclassifiable or unsafe-to-redact data; the node fails
  closed for that capture without exposing authentication material.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The system MUST carry the selected SWx authentication-vector
  request and answer between authorized AAA and HSS peers, preserving
  security information in transit and correlating the answer. MAR/MAA use
  command 303 and application ID 16777265; their grammars require
  `Vendor-Specific-Application-Id`. Preserve the requested and delivered
  vector counts and the applicable authentication-data group. A successful
  answer carries the delivered count; if the count is zero or absent the
  group is absent. Preserve the distinction between base `Result-Code` and
  SWx `Experimental-Result` errors (TS 29.273 sections 8.1.2.1.1 and
  8.2.2.1).
- **FR-002**: The system MUST support the S6b PDN GW identity-update
  authorization procedure for both PMIPv6 and GTPv2 on S2a/S2b in direct
  and roaming deployments, using AAR/AAA command 265 and application ID
  16777272 (TS 29.273 V19.2.0 sections 9.1.2.2 and 9.2.2.2). DSMIPv6/S2c
  is deferred. Preserve the applicable authorization type, mode, APN,
  initial-request identity and visited-network information. On the first
  authorization request for an APN, the PDN GW supplies its identity; when
  that identity is present without an FQDN, it supplies the visited-network
  identifier (section 9.1.2.2.1, table 9.1.2.2.1/1). The PDN GW may use
  an address only if one address can serve all access networks and
  protocols; otherwise it uses an FQDN. MAG/AAA/HSS use an FQDN when known
  (section 9.2.3.2.2). These are endpoint obligations; the intermediary
  preserves the information in transit or rejects an unsafe address under
  the selected border policy, rather than inventing an FQDN.
  Preserve a forwarded authorization answer's result and applicable
  mobility feature, session timeout and profile information. A successful
  non-emergency PMIPv6 answer includes `APN-Configuration`; a GTPv2 answer
  may omit it, and an emergency answer must not include it. Its profile
  includes APN, authorized 3GPP QoS profile and APN-AMBR. `QoS-Resources`
  is included only when requested and authorization succeeds; the specified
  static profile is returned on initial attach when the user has one, with
  template value zero. The PDN GW may request it only at initial attach,
  should not request it for GTPv2 and must not request it for an emergency
  connection (section 9.1.2.2.1, tables 9.1.2.2.1/1 and /2). These are
  endpoint obligations, not permission for an intermediary to modify a
  request. The actual
  AAA proxy retains its stateful and QoS-policy responsibilities
  (TS 29.273 sections 9.1.2.2.1 and 9.1.2.2.4).
- **FR-003**: The system MUST carry at least two rounds of the selected SWm
  Diameter EAP exchange (DER/DEA command 268, application ID 16777264) in
  direct and roaming deployments, preserving the required EAP and session
  information and returning correlated answers. The endpoints use
  `AUTHORIZE_AUTHENTICATE`, include the EAP payload in the request and
  provide `Visited-Network-Identifier` when roaming; a successful answer
  contains `EAP-Master-Session-Key` (TS 29.273 tables 7.1.2.1.1/1 and /2).
  Preserve these values without inventing or replacing them.
  It MUST preserve the applicable `State` AVPs in transit; the originating
  access device's next-request obligation is specified by RFC 4072 section
  3.1. It MUST preserve `EAP-Reissued-Payload` and
  `AAA-Failure-Indication` when present, without taking over endpoint
  recovery (RFC 4072 section 2.4 and TS 29.273 section 7.1.2.1.4).
- **FR-004**: The system MUST support relay, proxy and middleware for the
  selected flows in accordance with their respective protocol role rules.
  Relay MUST remain transparent as required by RFC 6733 section 2.8.1;
  it MUST NOT reject a message merely because it contains an unrecognized
  AVP (section 4.1). Local backend delivery MUST pass through the common
  edge controls. Every protected SWd relay, proxy and middleware route or
  path MUST remain unavailable unless required protection can be
  independently established in accordance with the applicable role and
  AVP rules. A relay MUST NOT reject messages merely for unrecognized AVPs.
  This route-level decision MUST be independent of individual message
  contents. For each selected application,
  retries MUST distinguish unanswered requests from received error answers
  when setting T and preserve an incoming T flag (section 3).
- **FR-005**: The system MUST screen and hide the approved internal
  identities for the configured SWd roaming partner on applicable traffic.
  OpenDSC is a separate intermediary between the existing 3GPP AAA proxy
  and AAA server; the AAA proxy retains its TS 29.273 sections 6.1.2.2 and
  6.1.2.3 responsibilities. A protected SWd route MUST remain unavailable
  unless screening and hiding are independently shown compatible with its
  selected relay, proxy or middleware role. Compatibility MUST NOT be assumed
  merely from the selected role. F24 MUST add the SWd-specific hiding rules
  and depends on F14's general capability for acceptance. It MUST preserve `Session-Id`
  unchanged in every role and reject a protected SWd message when that value
  exposes an internal host or cannot be checked safely. For a protected
  outbound request forwarded by a relay or proxy, it MUST preserve the
  newly appended `Route-Record` as the ingress peer's capabilities-exchange
  identity and reject if that identity exposes an internal host or cannot
  be checked safely (RFC 6733 sections 6.1.9 and 6.7.1). A relay MUST NOT
  modify `Origin-Host` (section 6.3), including on a protected route. On protected
  outbound SWd it MUST reject a recognized infrastructure address that
  exposes a configured internal address or cannot be checked safely,
  including gateway addresses in `MIP6-Agent-Info` and trace-collection
  addresses nested in `Trace-Info/Trace-Data`; safe addresses remain
  unchanged. Apply this recursively within `APN-Configuration`.
  It MUST NOT translate addresses as part of this policy. Infrastructure
  addresses are distinct from UE addresses. Verify role legality and
  address classification, as well as the
  remaining identity transformation inventory and role/flow matrix against
  applicable standards before implementation.
- **FR-006**: The system MUST route successive EAP rounds using existing
  Diameter routing and role-specific duplicate handling without adding an
  EAP-specific server association. It MUST honor applicable explicit
  destinations and expose routing failures. The endpoint supplies the
  `Destination-Host` and `Destination-Realm` required for a round addressed
  to a specific home server; the intermediary preserves that destination,
  including through an alternate next hop (RFC 6733 section 6.1). Endpoints
  own authentication state and restart; OpenDSC does not guarantee that all
  rounds reach one server. For an SWm `ALL_SESSION` redirect, the receiver
  MUST support the temporary session-keyed redirect route described by
  RFC 6733 sections 6.1.8, 6.13 and 6.14, subject to authorized targets
  and border controls. It MUST respect the ordered target selection in
  TS 29.273 table 7.1.2.1.1/2, cache lifetime and removal on host
  unreachability. It MUST reserve capacity atomically before forwarding an
  SWm request that could create a new cache entry. When capacity is full,
  it MUST fail that request visibly before sending, without evicting live
  entries. Reservations count against capacity and are released when no new
  entry is needed or an attempt fails; a redirect that creates a new entry
  converts its reservation atomically. The cold per-node limit defaults to
  100000 and allows 1..1000000 entries and reservations combined. It MUST
  NOT forward to an unlisted
  host. This route is not general EAP server affinity. Verify the
  role-specific procedure, chained redirects, capacity failure, route
  interactions and ePDG recovery against the applicable 3GPP profile.
- **FR-007**: Where required partner screening or hiding is unavailable or
  cannot be performed compatibly by the chosen role, the protected route
  MUST remain unavailable. For an admitted route, screening or hiding
  failures MUST NOT cause unprotected forwarding. Failure handling MUST
  respect the applicable role and AVP rules and configured screening
  answer/discard policy, return a standards-valid error when an answer is
  required and can be formed, and emit a payload-free failure event.
- **FR-008**: Middleware MUST deliver eligible requests to an authorized
  backend, allow it to originate the SWx exchanges needed by the selected
  flows, and expose timeout, invalid-answer and unavailable-backend failures.
  OpenDSC itself is not required to make AAA authentication decisions.
- **FR-009**: Authentication vectors, EAP payloads and other classified
  authentication material MUST never appear in clear in logs, traces,
  metrics, exports or node-managed captures, including authorized unmasked
  captures. This includes the contents of `SIP-Auth-Data-Item`,
  `EAP-Payload`, `EAP-Reissued-Payload`, `EAP-Master-Session-Key` and the
  key identifier `EAP-Key-Name`, including nested or extension occurrences.
  Classification MUST recurse through grouped AVPs and treat unknown or
  unclassifiable content as unsafe in both capture modes unless the entire
  containing value is always redacted as authentication material. Captures
  that cannot be classified or safely redacted MUST fail closed without
  changing the forwarded message.
- **FR-010**: Subscriber identifiers, including IMSI, MSISDN, IMEI and
  IMEISV, UE IP addresses and location information MUST be masked by
  default in logs, traces and node-managed captures. An unmasked capture
  exception is limited to the existing explicit, time-limited, administrator-
  authorized and audited operation; it never exempts authentication material.
- **FR-011**: Malformed, unsupported, unauthorized or unroutable traffic
  MUST produce a visible failure and, when required and possible, a
  standards-valid answer; configured screening discard remains applicable.
  It MUST NOT reach a forbidden peer or backend. Sensitive values MUST NOT
  appear in diagnostic fields or metric labels.
- **FR-012**: The system MUST use configured peers, routes, application
  mappings, backend bindings and partner policies, with a consistent committed
  configuration for each request. Security-relevant management actions MUST
  use the management command path and be audited before taking effect.
- **FR-013**: Existing peer, routing, screening and backend events and alarms
  MUST be reused when applicable, with bounded, payload-free fields. Any
  additional definitions needed for this feature MUST identify their trigger,
  fields and, for alarms, severity and raise/clear conditions.

### Key Entities

- **AAA exchange**: A correlated request and answer between authorized peers,
  associated with an application and, where applicable, a session.
- **Roaming partner policy**: The configured partner, application, direction,
  screening and hiding requirements at a network border.
- **Authentication material**: Security vectors, keys and EAP payloads that
  remain protected in all node-managed diagnostic outputs.
- **Middleware backend**: An authorized service that answers incoming
  requests and may originate the SWx exchanges required by its flow.

### Configuration, events and alarms

Existing F10 application mappings, routes, role selection and backend
bindings, F12 screening, F14 partner-specific hiding and F17 capture policy
are the intended configuration surfaces. The [increment brief](../../docs/increments/F24.md)
records their existing or planned defaults, bounds, change classes and
consumers. F24-specific hiding policy and transformation rules remain open;
no F14 or F24 setting is claimed to be implemented. Current proxy-role
validation supports S6a/S6d only and must be extended for the verified F24
combinations.

Use the existing `diameter.routing.rejected` and
`diameter.screening.rejected` events only where their documented triggers
apply; reuse the matching validation, backend and capture events listed in
the brief. A pre-send redirect capacity failure uses
`diameter.routing.rejected` with bounded reason `redirect_cache_full`.
A new `diameter.topology.rejected` warning records a protected
SWd rejection caused by unavailable hiding, an incompatible role or an
unsafe or uncheckable `Session-Id`, newly appended `Route-Record` or
recognized infrastructure address. Its
fields and bounded reasons are specified in the brief; it contains no
session, host, address or payload values.
Existing
`peer_down` is major and raises when a configured peer remains down beyond
its grace/debounce period, clearing after stable recovery;
`realm_unreachable` is critical when no route is usable beyond its
grace/debounce period, clearing after the stable-up debounce; `backend_failing`
is major at the configured backend failure/timeout threshold and clears
below its recovery threshold. Acceptance must exercise applicable triggers,
clears and payload-free event fields. No new F24 alarm is selected; the
planned F14 hiding events and resolution alarm are not yet implemented.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: In each applicable role, every authorized synthetic SWx
  request in the acceptance cases reaches its intended HSS or backend and
  its answer reaches the requester with the test vector intact.
- **SC-002**: PMIPv6 and GTPv2 S6b identity updates each succeed in direct
  and roaming acceptance cases; forbidden targets receive zero requests.
- **SC-003**: At least two SWm request/answer rounds complete in both direct
  and roaming acceptance cases, with the original synthetic EAP bytes intact.
- **SC-004**: Every tested required-border-protection failure or policy
  rejection results in zero unprotected deliveries and a visible failure.
- **SC-005**: Zero distinct synthetic vector or EAP markers appear in clear
  in the inspected logs, traces, metrics, exports and persisted node-managed
  captures, in either capture mode; subscriber, UE address and location
  markers are absent in clear from logs, traces and default captures.
- **SC-006**: Every tested malformed, unauthorized, unroutable or failed
  backend case is visible; forbidden peers and backends receive zero requests.

## Assumptions

- The feature covers the roadmap-named exchanges, not the complete
  TS 29.273 AAA lifecycle. Backend services retain responsibility for AAA
  decisions; synthetic EAP tests do not prove cryptographic authentication.
- F10, F12, F13 and F17 are in progress and F14 topology hiding is not
  implemented. Required capabilities are dependencies, not existing
  acceptance evidence. F14's general hiding capability is a prerequisite
  for F24 acceptance.
- The selected border policy rejects relay use where hiding would require
  forbidden relay changes; protocol verification remains necessary.
- TS 29.273 Release 19, RFC 6733 and the applicable Diameter EAP and mobility
  specifications govern protocol behavior. SWd has no separate application
  ID; its underlying procedure determines the application ID.
- The selected S6b AAR/AAA command and application ID are verified against
  TS 29.273 V19.2.0; this is a specification requirement, not a claim that
  F24 is implemented.
- Local synthetic peer tests are required evidence; they do not prove
  independent interoperability. The conditional role matrix, SWd
  transformation rules, failure-event details and privacy inventory must be
  verified and completed during refinement recovery.
- Operators configure routes to the intended AAA service; generic routing
  and connection-failure retries alone do not ensure server affinity across
  EAP rounds. A selected peer is not necessarily a distinct home server;
  endpoint state and restart remain the endpoints' responsibility.
- Generic result-code failover does not establish ordered redirect target
  handling. Excluding `DIAMETER_REDIRECT_INDICATION` from that failover is
  not by itself proof of compliant redirect handling; the intermediary's
  role-specific behavior requires standards review.

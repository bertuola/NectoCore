# Feature Specification: F3 - S6a/S6d relay routing

**Feature Branch**: `main` (existing checkout; no feature branch created)

**Created**: 2026-11-06

**Status**: Approved for implementation by the user on 2026-11-06;
implementation and acceptance tracked separately in tasks.md

**Input**: "Prepare the F3 specification and plan for my approval (Recommended)",
grounded in `docs/project-plan.md` section 8 and the constitution.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Exchange messages through a realm route (Priority: P1)

As an operator, I can connect admitted network peers and route S6a/S6d
requests to the configured destination without changing subscriber data.

**Why this priority**: This is the first useful forwarding capability.

**Independent Test**: Connect a synthetic MME or SGSN and HSS through the
relay and exchange Update-Location and Authentication-Information messages.

**Acceptance Scenarios**:

1. **AS-01:** Given a valid realm route and eligible HSS, when an MME sends
   ULR, then ULA returns to that MME; request/answer identifiers and AVPs
   satisfy FR-002 and FR-003, including existing Proxy-Info and unknown AVPs.
2. **AS-02:** Given the same route, when an MME sends AIR and receives AIA
   containing synthetic authentication material, then that material arrives
   unchanged but never appears in logs or telemetry.
3. **AS-03:** Given SGSN-style S6d fixtures, when ULR/ULA and AIR/AIA cross
   the relay, then the same integrity guarantees hold. A synthetic opaque
   command and another Application-Id demonstrate no payload command gate;
   this is not full conformance acceptance for another application.
4. **AS-04:** Given simultaneous requests from two source connections with
   colliding incoming hop identifiers, when answers arrive out of order,
   then each answer returns only to the correct source with its original
   hop identifier. Repeated requests are forwarded, not deduplicated.

### User Story 2 - Diagnose safe routing failures (Priority: P1)

As an operator, I can distinguish unknown realms, unavailable peers and loops
without silently sending traffic somewhere else.

**Why this priority**: Wrong delivery is worse than an explicit error.

**Independent Test**: Submit synthetic requests for each routing outcome,
observe the exact answer and confirm no request reached a forbidden peer.

**Acceptance Scenarios**:

1. **AS-05:** Given an absent route, when a valid request arrives, then it
   receives 3003; a configured but disconnected, watchdog-unusable or
   application-ineligible route peer instead produces 3002.
2. **AS-06:** Given own identity in Route-Record, including a case variant,
   when a valid request arrives, then 3005 wins over unknown/unavailable
   routes and nothing is forwarded. If only the selected peer is already
   in Route-Record, that route is excluded and the result is 3002.
3. **AS-07:** Given an eligible peer lost during a request or a silent target,
   when delivery fails or the answer deadline expires, then 3002 returns
   without an alternate route or extra transmission. Malformed requests
   retain their applicable protocol result, not a fabricated routing result.
4. **AS-08:** Given routing events enabled, when forwarding or rejection
   occurs, then the required safe context is recorded with the actual
   result/reason; raw Session-Id and synthetic private markers never occur.

### User Story 3 - Configure routes without disrupting connectivity (Priority: P2)

As an operator, I can add routes alongside existing peers, see invalid entries
reported individually and apply valid changes by restarting.

**Why this priority**: Existing peer-only files must remain usable.

**Independent Test**: Load peer-only, mixed-validity and missing files; observe
retained routes, diagnostics and the unchanged admission policy.

**Acceptance Scenarios**:

1. **AS-09:** Given a peer-only file, omitted routes or an empty array, when
   startup succeeds, then no routes exist and valid relayable requests
   receive 3003; connectivity remains as before.
2. **AS-10:** Given valid/invalid peers and routes in arbitrary order, when
   loaded, then only routes referencing retained peers survive; invalid
   entries log safe indexed diagnostics without discarding other entries.
   Duplicate canonical realms keep the first valid route.
3. **AS-11:** Given a missing file, when started, then the existing warning
   and empty configuration policy remains. Malformed JSON, unreadable files
   and invalid array/root structure retain explicit startup failure behavior.
   Editing the file alone changes nothing; restart re-reads both arrays.
4. **AS-12:** Given the F1 admission/lifecycle regression suite, when F3 is
   added, then admission, base protocol, reconnect and bounded shutdown
   contracts remain unchanged, including negative privacy assertions.

### Edge Cases

- Missing Destination-Realm produces 5005; duplicate routing singleton AVPs
  produce 5009; invalid routing-identity content produces 5004. Invalid
  framing/header errors keep their defining protocol result or transport
  handling. Relay-only unknown command indications are not application
  validation failures.
- Destination-Host is preserved but does not choose the route in F3.
  Requests addressed to the local host cannot be consumed and return 3002.
  No destination realm is inferred from User-Name or subscriber data.
- Requests with P cleared MUST NOT be relayed (RFC 6733 section 3).
  Preserve base-protocol handling; other locally unsupported requests
  retain 3002 rather than being forwarded by realm.
- A route may point to an inbound peer; eligibility depends on the admitted
  connection, not connection direction. Route realm need not equal the
  next-hop peer's Origin-Realm.
- Peer and realm identities compare case-insensitively using the existing
  identity policy; no new trailing-dot normalization is introduced.
- A source peer cannot be selected as its own next hop. There is no default
  route or selection of another connected peer when the route is unusable.
- Error answers preserve request Session-Id and ordered Proxy-Info on the
  wire. Application rejection answers from HSS are forwarded unchanged.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001:** The node MUST select exactly the configured peer for the
  request's Destination-Realm; routes are application-agnostic. Selection
  MUST still require support for the request Application-Id or Relay
  Application-Id and an admitted usable connection.
- **FR-002:** Each forwarded request MUST append exactly one Route-Record
  containing the immediate sending peer's exchanged Origin-Host, replace
  the hop identifier with a locally unique value, and preserve End-to-End,
  flags including T, original AVPs, their values and relative order.
- **FR-003:** Each received answer MUST return to the original source with
  its incoming hop identifier restored, preserving End-to-End, answer AVPs,
  ordered Proxy-Info and result/error content.
- **FR-004:** An own-identity Route-Record loop MUST return 3005 before
  route lookup. A selected peer already in Route-Record or equal to the
  source MUST be excluded; with one route the result is 3002.
- **FR-005:** A valid routable request without a realm route MUST receive
  3003. An unusable route, delivery failure or bounded answer timeout MUST
  produce 3002. No fallback or failover route may be chosen.
- **FR-006:** The node MUST validate the header and routing AVPs required
  for relaying and preserve mandatory protocol errors, Session-Id and
  Proxy-Info in local error answers. It MUST NOT decode or validate
  application-specific command payloads.
- **FR-007:** A startup file MAY contain a `routes` array of objects with
  exactly `realm` and `peer_id`; omitted routes mean none. Each realm maps
  to one retained configured peer. Types and identity rules MUST match the
  existing peer configuration conventions.
- **FR-008:** Invalid route entries MUST be skipped and logged individually.
  Canonical-realm duplicates MUST keep the first valid entry. Invalid
  whole-file structure MUST fail startup; missing files retain F1's
  empty-configuration warning. Valid peers MUST NOT be lost due to a bad
  route entry.
- **FR-009:** Operational changes MUST take effect only at restart, using
  one coherent read of peers and routes. Existing peer-only configuration
  consumers MUST retain their established result shape.
- **FR-010:** Forwarding and routing-rejection events MUST include source
  peer/local/transport context, safe session correlation, incoming hop and
  end identifiers, command, application, origin host and destination realm;
  rejection MUST include result and reason. Invalid values MUST be
  represented as unavailable, never copied raw.
- **FR-011:** Session-Id MUST be logged only as lowercase SHA-256 hex of its
  original bytes, or null when absent. Other network-supplied diagnostic
  identities MUST pass identity validation. No raw application AVPs,
  authentication material, subscriber identifiers, profile or location data
  may enter logs or telemetry.
- **FR-012:** Relayed requests MUST emit a stable telemetry signal with
  bounded configuration-derived labels and count; no message identifier,
  network-supplied identity or payload may be telemetry metadata.
- **FR-013:** F1 peer admission, relay capabilities, base protocol and
  lifecycle behavior MUST be preserved. Only valid application request
  handling changes from F1's catch-all rejection.
- **FR-014:** Relay duplicate requests MUST NOT be suppressed or cached;
  transaction correlation MUST be separate from application session state.
- **FR-015:** S6a/S6d acceptance MUST cover ULR/ULA and AIR/AIA, including
  valid synthetic subscriber/authentication fields and unknown AVPs, using
  an explicitly reviewed Release 19 test baseline.
- **FR-016:** Configuration references, event catalogue, module/API docs,
  privacy/threat model, architectural rationale, README and CHANGELOG MUST
  describe the delivered behavior before F3 can be accepted.

### Key Entities

- **Realm route:** canonical destination realm and configured peer id.
- **Eligible peer:** admitted connection usable for the actual application;
  connectivity is not an immutable configuration fact.
- **Transaction:** source connection and identifiers maintained only until
  answer/error/timeout; not an S6a application session or duplicate cache.
- **Routing observation:** privacy-safe decision context, not a packet dump.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001:** All AS-01 through AS-12 pass with zero unintended deliveries.
- **SC-002:** Every successful test exchange preserves every original AVP
  and required identifier/flag, allowing only the specified relay changes.
- **SC-003:** Every negative routing case yields its specified result with
  zero alternate transmissions; colliding concurrent requests never cross.
- **SC-004:** No raw Session-Id, authentication material or private fixture
  marker appears in captured logs/telemetry, including malformed-input cases.
- **SC-005:** Every invalid route has an indexed diagnostic; peer-only
  files retain their established startup/connectivity behavior.
- **SC-006:** F3 acceptance requires affected documentation, compile/xref/
  Dialyzer, passing full EUnit and full Common Test, fresh serial combined
  handwritten-core coverage >=80%, and reconciliation of F3 dependency
  declarations, exact pins, native locks and application startup dependencies.
  The unfinished complete F2 inventory/provenance/audit gate is an external
  inherited limitation, not a prerequisite for F3 feature acceptance.
  F2 requirements and fail-closed checks remain unchanged; F3 acceptance
  does not establish release, Linux deployment or hosted acceptance.

## Assumptions

- Home-network use, existing TCP peers, no production-readiness claim.
  One route per realm is intentionally narrower than F6's full RFC model.
- Approved defaults: first-valid duplicate route wins; missing
  routes means empty; no next-hop/source bounce; minimum routing validation;
  5000 ms bounded relay answer wait (existing underlying default, not a new
  operator setting). No new application/command authorization policy.
- F2 is 58/76 checked locally as inspected on 2026-11-06. Its explicit
  sequencing disposition permits F3 preparation/isolated work, not main
  integration, F2 acceptance or release. This checkout stays on `main`;
  implementation must not be merged/committed here without separate consent.
- User-approved scoped decoupling on 2026-11-06 separates F3 feature
  acceptance from unfinished complete F2 inventory/provenance/audit work.
  This does not waive any F3 failing test, dependency reconciliation or
  fresh coverage requirement, or alter F2/integration/release restrictions.
- F1 T051 passed local Linux validation as recorded in the F1 quickstart;
  that does not establish production deployment acceptance.
- Scope and plan approval, task generation, consistency analysis and
  implementation are complete; acceptance evidence is recorded in quickstart.md.

## Clarifications

### Session 2026-11-06

- Q: Should F3 routing logs hash Session-Id instead of recording its raw
  value? A: Hash Session-Id in routing logs (user selected recommendation).
  FR-011 applies even when a peer embeds sensitive data in this identifier.
- Q: How should the unfinished F2 inventory/audit gate affect F3 acceptance?
  A: Decouple F3 acceptance from that gate; retain it as an external inherited
  limitation with all F2 requirements and fail-closed checks unchanged.

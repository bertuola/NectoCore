# Feature Specification: F6 Routing Model

**Branch**: `main` | **Created**: 2026-11-08 | **Status**: Proposal; implementation verification in progress

**Input**: F6 roadmap contract in [project-plan.md](../../docs/project-plan.md), existing F3 relay behavior, and decisions gathered interactively for this specification.

**Later Cx exception:** F19 specifies 3002 for a recognized-realm Cx route
miss, rather than the general no-match 3003 below; an unrecognized realm
with no route still produces 3003. See
[F19 FR-004](../019-cx-ims-interface/spec.md). This exception is not yet
implemented and does not change other applications.

## User Scenarios & Testing

### User Story 1 - Route requests to the right peer (Priority: P1)

An operator routes Diameter requests by Destination-Host, Destination-Realm,
Application-Id and, for supported dictionaries, typed AVP content including
nested grouped AVPs. Existing F3 realm-only single-peer routes remain valid.

### User Story 2 - Share traffic and fail over (Priority: P1)

An operator configures a bounded candidate pool, priority, weight, timeout,
and optional per-route failover triggers. Eligible peers at the highest
priority share requests by weight. Connection failure always permits trying a
distinct eligible alternate; timeout and selected Result-Code failover are
opt-in. Every retry sets the Diameter T flag.

### User Story 3 - Diagnose routing safely (Priority: P2)

Operators distinguish selection, retry and rejection events without exposing
AVP values, configured predicate literals, raw Session-Id, subscriber data,
authentication material or application payload.

### Edge Cases

The node's own Route-Record is rejected first with 3005. A local
Destination-Host is rejected with 3002 until F13 adds backend delivery. An
eligible direct Destination-Host peer precedes realm/Application-Id/AVP
routes; if it is unavailable before sending, continue through normal route
precedence. If a selected direct peer fails at the connection level, try
matching route/default candidates. Direct-peer timeout/error-code retries are
not enabled; after a direct connection failure, the selected fallback route's
policy governs its attempts.

Within an exact or wildcard key, evaluate routes in configuration order and
select the first AVP expression that matches. If all exact Application-Id
expressions fail to match, consider wildcard routes, then the optional default
route. If a route matches but has no eligible peer, stop with 3002; do not
try later same-key rules or lower-precedence routes. If no route/default
matches, return 3003.

## Acceptance Scenarios

| ID | Scenario | Expected result |
| --- | --- | --- |
| AS-01 | Route-Record contains the local identity | Return 3005 before route lookup |
| AS-02 | Destination-Host is local | Return 3002; do not relay locally |
| AS-03 | Eligible direct Destination-Host peer exists | Select it before named routes |
| AS-04 | Direct peer is unavailable before sending | Continue to exact, wildcard, then default routing |
| AS-05 | Exact route exists with matching AVP expression | Select the first matching exact route |
| AS-06 | Exact AVP rules do not match | Try wildcard route, then optional default |
| AS-07 | A matching route has no eligible peer | Return 3002 without lower-tier fallback |
| AS-08 | No route/default matches | Return 3003 |
| AS-09 | Equal highest-priority peers have unequal weights | Deterministic weighted mapping follows configured ratios |
| AS-10 | Connection fails with a pending request | Try each distinct eligible alternate at most once; set T |
| AS-11 | Timeout occurs with `on_timeout` false/true | Return 3002 / retry according to the route policy |
| AS-12 | Error answer has a configured/unconfigured Result-Code | Retry / return that answer unchanged |
| AS-13 | Error-triggered retries exhaust candidates | Preserve the first triggering error answer |
| AS-14 | Timeout-triggered retries exhaust candidates | Return 3002 |
| AS-15 | Nested AVP selector uses a synthetic dictionary | Route to expected peer through OTP loopback |
| AS-16 | Selection/failover occurs | Emit specified privacy-safe event at its required level |

## Functional Requirements

### Routing and peer selection

- **FR-001**: Preserve F3 request/answer handling, opaque AVPs and ordering,
  Route-Record semantics, identifiers, and error behavior, except that
  `timeout_ms` now defaults to 1000 ms rather than F3's 5000 ms.
- **FR-002**: Resolve a local Route-Record loop first (3005), then reject a
  local Destination-Host (3002), then try an eligible direct Destination-Host
  peer, exact realm/Application-Id routes, wildcard realm routes, an optional
  default route, and finally 3003 for no match.
- **FR-003**: If a direct peer is not eligible before sending, continue to
  normal route precedence. If a selected direct peer fails at the connection
  level, use matching realm-route candidates or the default-route candidates.
  A direct-peer timeout or Result-Code does not trigger error/timeout
  failover. If connection failover enters a named/default route, that route's
  policy governs subsequent attempts.
- **FR-004**: A route matches a normalized, case-insensitive realm and either
  an exact unsigned 32-bit Application-Id or wildcard (`application_id`
  omitted). Exact routes precede wildcard routes. Peer IDs match exact
  configured bytes. Multiple Application-Ids may share a realm.
- **FR-005**: Named routes accept the legacy single `peer_id` form or a
  nonempty `peers` candidate list, but not both. A candidate must refer to a
  retained configured peer. Named routes have at most four candidates;
  duplicate IDs within a pool invalidate that route. Route count is not
  newly capped.
- **FR-006**: Priority defaults to 1 and ranges from 0 to 65535; a higher
  number wins. Weight defaults to 1 and ranges from 1 to 1000. Random weighted
  selection applies only among eligible peers at the highest priority.
- **FR-007**: A peer is eligible only when admitted, owned by its configured
  identity, connected with an okay watchdog, supporting the request
  Application-Id or Relay Application-Id, and not the ingress or
  Route-Record-visited peer.
- **FR-008**: A route with no eligible peer returns 3002. It does not fall
  through to a later AVP rule, wildcard route or default route. A miss of all
  exact AVP rules may proceed to the wildcard/default tier.
- **FR-009**: An optional `default_route` uses the peer-list route form and
  the same timeout/failover policy. It is considered only when no exact or
  wildcard route matches. Its candidate count is not capped by the named-route
  four-candidate limit.

### AVP-based routing

- **FR-010**: Add an optional route-level `match` expression to named routes.
  AVP expressions refine realm/Application-Id routes; they are not standalone
  routes and require an explicit Application-Id. The default route cannot
  contain `match`.
- **FR-011**: Support arbitrary AVP selectors by dictionary name or numeric
  `{vendor_id, code}` identity, including mixed segments in a nested path.
  Resolve names case-insensitively through the dictionary associated with the
  request Application-Id; reject ambiguous names unless numeric identity
  disambiguates them. Peer route realm matching remains case-insensitive.
- **FR-012**: Infer AVP value types from the Diameter dictionary and validate
  configured literals against the decoded type. Grouped AVPs are traversed by
  child path and support presence/absence checks, not whole-group scalar
  comparison. Repeated path occurrences use any-occurrence semantics.
- **FR-013**: Support `equals`, `in`, inclusive numeric `range`, textual/byte
  `prefix`, `suffix`, and `regex`, plus `exists` and `absent`. Operators must
  be compatible with the dictionary type. Enumerated values accept numeric
  codes or case-insensitive dictionary names. Text predicates are
  case-sensitive by default with an explicit ignore-case option and no
  implicit Unicode normalization.
- **FR-014**: Compose predicates with nonempty nested `all`/`any` groups. Do
  not support `not`. A route expression has at most 32 total group/predicate
  nodes; a path has at most eight AVP segments. Invalid expressions invalidate
  only their route.
- **FR-015**: Compile regexes at startup with Erlang `re`; reject invalid or
  over-256-byte patterns. Limit evaluated text/byte values to 4096 bytes,
  `match_limit` to 100000 and `match_limit_recursion` to 1000 per predicate.
  An oversized value or runtime match-limit result is a non-match with a
  bounded diagnostic, not a crash or unbounded retry.
- **FR-016**: If an AVP path is absent, value/presence predicates do not match;
  only explicit `absent` matches. If a value cannot be decoded by the selected
  dictionary, the predicate is a non-match and routing continues. An
  unsupported or ambiguous selector/dictionary invalidates the route at
  startup.
- **FR-017**: Multiple routes may share a realm/Application-Id when their
  AVP expressions differ. The first matching route in configuration order
  wins. Identical match expressions for a key are duplicates; skip the later
  duplicate. An unconditional route sharing a key with conditioned routes
  must appear last.
- **FR-018**: F6 adds the generic AVP rule engine but no new 3GPP dictionary
  files. Additional dictionaries are introduced by later deployment
  features. Tests use a synthetic application dictionary; until a supported
  dictionary is available for an Application-Id, AVP-conditioned routes for
  it are rejected at startup.

### Failover and timeouts

- **FR-019**: Configure failover per named route and optional default route
  using a nested `failover` object. Connection failure always enables
  failover. `on_timeout` defaults to false; `result_codes` defaults to `[]`.
  A single-peer route may still specify these settings.
- **FR-020**: `result_codes` is a distinct-value list of exact base
  `Result-Code` integers in 3000..5999, inclusive (Diameter error classes
  3xxx, 4xxx and 5xxx). Do not match `Experimental-Result`. Trigger only on
  an error answer with E bit set and an exact listed code. Invalid or
  duplicate codes invalidate the route; list length has no new cap.
- **FR-021**: Configure top-level route `timeout_ms` per peer attempt, default
  1000 ms, bounded to 100..5000 ms. This default applies to legacy routes too.
  The default route uses the same range/default. A direct-host attempt uses
  the first matching realm route's timeout, else the default route's timeout,
  else 1000 ms.
- **FR-022**: Each peer attempt receives its configured per-route timeout.
  There is no separate total request deadline; total elapsed time may scale
  with the number of attempted peers. Connection failures always trigger
  failover. Timeout triggers it only when `on_timeout` is true. Listed
  Result-Codes trigger it only under FR-020.
- **FR-023**: Retry distinct candidate peer IDs at most once each. Apply the
  same eligibility, priority and weight rules to remaining peers. Keep retries
  within a matched route's candidate pool; the direct-host connection-failure
  exception is specified in FR-003. Every alternate retry sets the Diameter
  T flag and resends the original request unchanged except for
  transport-assigned Hop-by-Hop ID.
- **FR-024**: An unconfigured Result-Code answer is returned unchanged and
  stops retry. A configured Result-Code retry returns a successful or
  non-trigger retry answer as received; if retries exhaust, preserve the
  first triggering error answer. Timeout-triggered exhaustion returns 3002.
  For mixed retry attempts, exhaustion follows the initial trigger's rule.
- **FR-025**: OTP Diameter remains the transaction/retransmission owner. Verify
  callback shapes, timeout handling, answer retry behavior, context lifetime
  and T-flag preservation against pinned OTP before acceptance.

### Diagnostics, compatibility and scope

- **FR-026**: Emit `diameter.routing.selected` at debug with selected peer,
  route tier and priority. Emit `diameter.routing.failover` at info only when
  an alternate attempt starts, with bounded trigger reason and optional
  numeric Result-Code. Preserve existing rejection events.
- **FR-027**: Never log an AVP value or configured AVP predicate literal,
  raw Session-Id, subscriber data, authentication material or application
  payload. Do not expose raw AVP values in diagnostics. Selection and
  failover use existing safe routing context.
- **FR-028**: Do not add alarms, metrics exporters, new processes, ETS tables,
  transaction stores, runtime reload, session affinity, overload abatement,
  proxy action, or local backend delivery. Preserve existing F3 telemetry.
- **FR-029**: Invalid individual route/default entries are skipped with
  bounded diagnostics; malformed top-level `routes` still fails whole-file
  validation. Missing `peers` and missing-file behavior remain F3-compatible.

## Success Criteria

- **SC-001**: Acceptance scenarios AS-01 through AS-16 pass, including F3
  regressions and direct/exact/wildcard/default routing.
- **SC-002**: Pure properties show no ineligible peer is selected, a
  higher-priority eligible peer is not skipped, and deterministic weighted
  draw intervals match configured ratios.
- **SC-003**: Synthetic-dictionary tests cover nested paths, every operator,
  boolean composition, repeated AVPs, malformed/unknown selectors, limits and
  privacy. A pinned-OTP loopback test proves an AVP-conditioned route selects
  the expected peer.
- **SC-004**: Pinned-OTP loopback tests prove connection, timeout and
  Result-Code failover, attempt exhaustion, original answer behavior and T
  flag, while preserving F3 AVP/error behavior.
- **SC-005**: Configuration schema, module tables, log catalogue, routing
  reference, README and changelog agree with implementation.
- **SC-006**: All focused checks and repository-required quality gates pass
  before F6 is marked accepted.

## Assumptions and deferred scope

The generic AVP engine is introduced in F6; new 3GPP application dictionary
files are deferred to later deployments. F13 owns local backend delivery; F12
owns proxy/screening; F10 owns runtime configuration; F23 owns session
affinity. No interoperability claim beyond project test peers is made by F6.

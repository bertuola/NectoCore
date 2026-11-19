# F6 Routing and Failover Contract

## Precedence

1. Reject a local identity in Route-Record with 3005.
2. Reject a local Destination-Host with 3002; F13 owns local backend delivery.
3. Select an eligible directly connected Destination-Host peer.
4. Evaluate exact Destination-Realm/Application-Id routes in configuration
   order; AVP-conditioned routes match only when their expression is true.
5. If no exact route expression matches, evaluate wildcard realm routes.
6. If neither exact nor wildcard routes match, use optional `default_route`.
7. If no route/default matches, return 3003. F19 plans a Cx-only exception:
   return 3002 for a recognized-realm route miss; an unrecognized realm with
   no route remains 3003. See [F19 FR-004](../../019-cx-ims-interface/spec.md).

An ineligible direct peer before sending falls through to named/default
routes. A direct peer connection failure may fail over to route/default
candidates; direct-peer timeout or Result-Code does not trigger those
failovers. Once a named/default route is matched, an ineligible peer or a
matched route with no eligible peer returns 3002 and does not fall through.
If AVP predicates for an exact key all fail, the wildcard/default tier may
still match.

Within a key, the first route whose `match` expression succeeds wins. If that
route has no eligible peer, stop with 3002. An unconditional route is a
catch-all and must be last among routes with the same key.

## AVP predicates

AVP rules refine named routes and require an explicit Application-Id. The
default route cannot contain an AVP expression. A rule tree has nonempty
nested `all`/`any` groups and typed leaves with path, operator and value.
Supported operators are equality, membership, inclusive numeric range,
prefix, suffix, regex, exists and absent. There is no `not`.

Paths identify each AVP by case-insensitive dictionary name or numeric
`{vendor_id, code}`; mixed segments and nested grouped AVPs are supported.
Types are inferred from the Application-Id dictionary. Grouped AVPs are
traversed, not compared as scalar values. For repeated AVPs, any occurrence
can satisfy a value predicate. Missing paths fail value/presence predicates
and satisfy only `absent`. Failed dictionary decoding is a non-match.

F6 supplies a generic engine but no new 3GPP dictionary files. Use a
synthetic application dictionary for tests. Until a supported dictionary is
available for an Application-Id, an AVP-conditioned route for it is invalid
at startup.

## Eligibility and selection

Require registry admission and configured identity ownership, an okay OTP
watchdog, support for the request Application-Id or Relay Application-Id,
and exclusion from ingress and Route-Record-visited peers. Among eligible
candidates in the first usable precedence tier, select the highest priority;
use random weighted selection among peers at that priority.

## Timeout and failover

Each route has `timeout_ms` defaulting to 1000 ms, bounded to 100..5000 ms
per peer attempt. The timeout is also applied to legacy routes. Direct-host
attempts use matching realm-route timeout, then default-route timeout, then
1000 ms. There is no overall deadline; elapsed time can scale with attempted
peers.

Connection failure always allows failover. Each route can additionally set
`failover.on_timeout` (default false) and `failover.result_codes` (default
empty). Exact base `Result-Code` values 3000..5999 trigger only when the
answer E bit is set. Do not match `Experimental-Result`. A configured route
may contain a single peer; the policy remains valid even when no alternate
exists.

Retry each distinct peer at most once, applying live eligibility and
priority/weight rules to remaining peers. Keep retries within the matched
route's pool, except the direct-peer connection-failure fallback. Resend the
original request, set the T flag on every retry, and let OTP assign the
outgoing Hop-by-Hop ID. There is no separate retry cap beyond distinct
configured peers.

- Unconfigured Result-Code: return that answer unchanged immediately.
- Configured Result-Code: retry; on exhaustion preserve the first triggering
  error answer. If a retry returns a non-trigger answer, return that answer.
- Timeout: retry only when configured; on exhaustion return 3002.
- Mixed retries: exhaustion follows the initial trigger's rule.

## Events and privacy

`diameter.routing.selected` is debug-level and identifies selected configured
peer, route tier and priority. `diameter.routing.failover` is info-level and
is emitted only when an alternate attempt starts; include bounded trigger
reason and numeric Result-Code when applicable. Preserve existing rejection
events. Never log AVP values or configured predicate literals, raw
Session-Id, subscriber data, authentication material or application payload.

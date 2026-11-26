# Routing reference

F6 extends F3's opaque relay with Destination-Host precedence,
realm/Application-Id routes, optional default routing, peer priorities and
weights, and pending-request failover. F18 adds S13/S13' ECR/ECA through the
same realm and Application-Id routing controls, with existing peer eligibility
and configured relay/proxy role decisions. Local EIR delivery uses the F13
backend path. F18 acceptance and its dependencies remain open.

## Precedence

The router checks the request in this order:

| Order | Condition | Outcome |
| --- | --- | --- |
| Loop check | The node's own identity appears in Route-Record | DIAMETER_LOOP_DETECTED (3005) |
| 1 | Destination-Host is a local identity | Local delivery is not implemented in the relay; return 3002 |
| 2 | Destination-Host identifies an eligible directly connected peer | Select that peer |
| 3 | First matching AVP expression for exact Destination-Realm/Application-Id | Select from that route |
| 4 | No exact expression matches | Consider wildcard Application-Id routes, then the optional default |
| 5 | No matching route or default route exists | DIAMETER_REALM_NOT_SERVED (3003) |
| 6 | A matching route has no eligible peer | DIAMETER_UNABLE_TO_DELIVER (3002) |

Destination-Host matching is case-insensitive. An explicit host peer is tried
before realm routing; if it is not eligible, the router considers the matching
realm route and then the default route. A peer already named in Route-Record is
excluded to prevent a routing loop. A configured route with no usable peer
does not silently fall through to the default route.

An omitted route `application_id` matches any application. An exact
realm/Application-Id route takes precedence over that wildcard route. If no
route matches, the default route is considered even when the realm has routes
for other applications.

## Peer eligibility and selection

A configured peer is eligible only when its admitted connection is in the
watchdog `okay` state and its CER/CEA advertises the request Application-Id or
the Relay Application-Id. The registry also verifies the configured peer
identity. Ingress and Route-Record-visited peers are excluded. An explicit
`{peer, Owner}` candidate passed to OTP does not, by
itself, establish eligibility.

Only eligible peers at the highest configured priority are considered. For a
peer with weight `w` among equal-priority peers, its selection probability is
`w / sum(weights)`. A higher numeric priority is preferred. The legacy F3
`peer_id` route syntax is equivalent to a one-peer wildcard route with default
priority and weight.

## AVP matching

Named routes can refine an explicit Application-Id with a typed `match`
expression. Rules sharing a key are evaluated in configuration order; the
first matching expression wins. A matched route with no eligible candidate
returns 3002 without trying later rules or lower-precedence routes.

Selectors use dictionary names or numeric vendor/code identities, including
nested grouped paths. Matching does not modify the original packet. Unsupported
or ambiguous dictionary selectors/types invalidate only their route and emit
`config.route_invalid`, without including a predicate literal or AVP value.
The service supplies its configured Application-Id dictionaries to compilation;
the base application is available, but no production 3GPP dictionaries are
added by F6. Loopback tests inject a synthetic application dictionary.

## Failover and timeouts

OTP Diameter owns pending transactions, correlation and per-transmission timers.
The relay makes one public `diameter:call/4` per distinct peer attempt and
rechecks registry ownership, watchdog state and application support. No new
process, transaction store or ETS table is used.

Each route's `timeout_ms` applies independently to every attempt (default
1000 ms, range 100..5000); there is no separate total-request deadline.
Connection failures always allow an alternate. Timeout retries require
`failover.on_timeout`; answer retries require the E bit and an exact base
`Result-Code` in `failover.result_codes`. Experimental-Result and vendor-specific
lookalikes never trigger a retry.

A direct-host attempt uses the matching realm/default route's timeout, but
never retries on timeout or Result-Code. A direct connection failure may enter
the matching route pool, whose policy then governs subsequent attempts.

Every alternate sets T and resends the original request, retaining AVP bytes,
order, End-to-End Identifier and the single appended Route-Record; OTP assigns
a new Hop-by-Hop Identifier. Each distinct candidate is tried at most once.
Non-trigger answers are returned unchanged. Exhaustion after an initial
Result-Code trigger preserves that first answer; initial timeout or connection
exhaustion returns 3002. Relay and proxy roles do not deduplicate requests.

`diameter.routing.selected` is emitted at debug level when a peer is selected.
`diameter.routing.failover` is emitted at info when an alternate attempt starts,
with a bounded reason and, for answer-triggered retries, the numeric Result-Code.
Selection includes the configured peer, tier and priority. Both events use
the existing privacy-safe request context and never include predicate literals,
AVP values, raw Session-Id or application payload. No new alarm is introduced.

## Configuration and limits

Routes and the optional default route are hot operational entries in the peer
JSON file, published through the F10 configuration authority. Invalid entries
are skipped with `config.route_invalid`; rejected candidates do not partially
change the active snapshot. S13 routes use Application-Id 16777252 and the
configured S13 dictionary; peer admission and the existing role policy remain
authoritative. ECR/ECA command validation follows TS 29.272 §§7.2.19-7.2.20;
invalid requests are rejected before routing or backend delivery. No-route and
ineligible-target outcomes follow the existing table above. Existing
payload-free validation, routing and backend events remain in use; F18 adds no
alarm. See the [event catalogue](log-events.md) and
[configuration reference](../installation.md#configuration-reference) for details.

F6 alone does not implement proxy/local actions or runtime route changes; S13
uses the existing F12 roles, F13 local backend and F10 committed configuration.
Session affinity, overload-based exclusion, TLS and relay/proxy duplicate
elimination remain unsupported. The supported transport remains TCP over
IPv4 or IPv6.

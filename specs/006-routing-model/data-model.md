# F6 Routing Data Model

## Operational configuration

The existing startup JSON file retains its required `peers` array and optional
`routes` array. The optional `default_route` is at the same root level. The
file is read at startup; changes require restart.

| Entity | Fields | Constraints |
| --- | --- | --- |
| Named route | `realm`, optional `application_id`, optional `action`, `peer_id` or `peers`, optional `timeout_ms`, optional `failover`, optional `match` | `action` defaults to relay; `match` requires explicit Application-Id |
| Candidate | `peer_id`, optional `priority`, optional `weight` | Retained exact peer ID; priority 0..65535 default 1; weight 1..1000 default 1 |
| Default route | optional `action`, `peer_id` or `peers`, optional `timeout_ms`, optional `failover` | Used only after exact and wildcard misses; no AVP `match`; candidate count not capped |
| Failover policy | optional `on_timeout`, optional `result_codes` | Defaults false and `[]`; connection failure always permits retry |
| AVP predicate | `path`, one operator/value | Type inferred from Application-Id dictionary; maximum path depth 8 |

Named routes have at most four candidates. Candidate IDs are unique within a
route. The route array has no new count limit. `peer_id` and `peers` are
mutually exclusive. Multiple Application-Ids may share a realm. Route keys
are case-insensitive by realm; peer IDs are exact.

## AVP expression

An optional named-route `match` is a nonempty boolean expression tree:

```json
{
  "match": {
    "all": [
      {
        "path": ["Grouped-AVP", {"vendor_id": 10415, "code": 123}],
        "operator": "equals",
        "value": 2
      },
      {
        "any": [
          {"path": ["Vendor-AVP"], "operator": "exists"},
          {"path": ["Another-AVP"], "operator": "prefix", "value": "abc"}
        ]
      }
    ]
  }
}
```

Path segments may be dictionary names or numeric `{vendor_id, code}` pairs,
including mixed paths. Names resolve case-insensitively through the
Application-Id dictionary; ambiguous names are invalid. The expression
supports nested `all`/`any`, not `not`, and has at most 32 group/predicate
nodes. An absent `match` is unconditional; where it shares a realm/Application
key with conditioned routes, it must appear last. Identical match expressions
for one key are duplicate routes.

Operators are `equals`, `in`, inclusive numeric `range`, textual/byte
`prefix`, `suffix`, `regex`, `exists`, and `absent`. `Grouped` values are
traversed by child path and are not compared as scalar values. Repeated AVPs
use any-occurrence semantics. A missing path is a non-match except for
`absent`. Dictionary enum values accept numeric codes and case-insensitive
symbolic names.

Regex patterns are compiled at startup and limited to 256 bytes. Text/byte
input is limited to 4096 bytes; `match_limit` is 100000 and
`match_limit_recursion` is 1000 per predicate. A runtime limit hit or oversized
value is a non-match with bounded diagnostics. Neither AVP values nor
configured predicate literals may enter logs.

F6 adds the generic expression engine but no new 3GPP dictionary files.
Tests use a synthetic application dictionary. Route expressions require a
supported dictionary for their exact Application-Id; unsupported or
ambiguous selectors invalidate the route at startup.

## Compiled routing and request state

Compile normalized realm/Application-Id groups and AVP expressions into
immutable startup data. Keep configuration order within each key. Evaluate
direct Destination-Host before named route expressions. For exact routes,
select the first matching expression; only if none match proceed to wildcard
routes, then optional default. A route match with no eligible peer returns
3002 without trying a later rule or lower tier.

Each request context carries candidate tiers, the selected route policy,
ingress owner and safe event fields for OTP's pending-request lifecycle. It is
not a transaction store. Retry each distinct configured peer at most once;
apply live eligibility and priority/weight rules to remaining peers.

## Timeout and failover state

Each route has a `timeout_ms` default of 1000 and range 100..5000. The value
applies per peer attempt; there is no separate total request deadline. A
direct-host attempt uses the matching realm-route timeout, otherwise the
default-route timeout, otherwise 1000 ms. Direct-host attempts use
connection-failure-only policy; after such a failure, a selected route's
policy governs its attempts.

Connection failure always allows failover. `on_timeout` and exact base
`Result-Code` triggers are optional per-route behavior. Result-Code values
must be distinct error codes in 3000..5999. Every retry preserves the original
request except for OTP-assigned Hop-by-Hop ID and sets T. Error-triggered
exhaustion preserves the first triggering error answer; timeout-triggered
exhaustion returns 3002.

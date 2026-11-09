# F6 Operational Configuration Contract

**Status:** User-reviewed proposal; implementation verification pending.

## Root shape and compatibility

The existing startup JSON file retains its required `peers` array and optional
`routes` array. The optional `default_route` is at the same root level.
Preserve existing behavior for unknown root fields, peer validation, and
missing-file warning/empty startup. A non-array top-level `routes` is a
whole-file error; invalid individual route/default entries are skipped with
bounded diagnostics.

## Named routes

| Parameter | Type/default | Validation | Invalid entry behavior |
| --- | --- | --- | --- |
| `routes` | Array / `[]` | Must be an array when present | Whole-file error |
| `routes[].realm` | String / required | Existing Diameter identity validator; case-insensitive key | Skip route |
| `routes[].application_id` | Integer / omitted means `any` | 0..4294967295 | Skip route |
| `routes[].action` | `"relay"` / `"relay"` | Relay only | Skip route |
| `routes[].peer_id` | String / legacy alternative | Exact retained peer ID; conflicts with `peers` | Skip route |
| `routes[].peers` | Nonempty array / alternative to `peer_id` | At most four, unique IDs, all retained | Skip route |
| `routes[].peers[].peer_id` | String / required | Exact retained peer ID | Skip route |
| `routes[].peers[].priority` | Integer / 1 | 0..65535; higher wins | Skip route |
| `routes[].peers[].weight` | Integer / 1 | 1..1000 | Skip route |
| `routes[].timeout_ms` | Integer / 1000 | 100..5000 per peer attempt | Skip route |
| `routes[].failover` | Object / defaults `{on_timeout:false,result_codes:[]}` | Optional timeout and Result-Code triggers | Skip route |
| `routes[].failover.on_timeout` | Boolean / false | Exact boolean | Skip route |
| `routes[].failover.result_codes` | Array / `[]` | Distinct base error Result-Codes in 3000..5999; no new count limit | Skip route |
| `routes[].match` | Expression / absent is unconditional | Named routes only; explicit Application-Id required | Skip route |

Multiple routes may share a realm/Application-Id when their AVP match
expressions differ. Preserve configuration order and select the first
matching route. Identical match expressions for the same key are duplicates;
skip the later route. An unconditional route sharing a key with conditioned
routes must be last. Exact Application-Id routes precede wildcard routes.

## Default route

`default_route` is optional and is evaluated only if no exact or wildcard
named route matches. It uses relay action, legacy `peer_id` or a nonempty
`peers` list, `timeout_ms` with the same default/range, and the same optional
`failover` policy. Its candidate count is not capped. AVP `match` is not
allowed on the default route.

## AVP match expressions

An AVP-conditioned route has an explicit Application-Id and a `match` tree
using nonempty nested `all`/`any` groups. A leaf has a `path`, one operator,
and a typed `value` unless it uses `exists` or `absent`. Support equality,
membership, inclusive numeric range, prefix, suffix, regex, presence and
absence. Grouped AVPs use child paths, not whole-group comparisons. Repeated
AVPs use any-occurrence semantics. Missing paths match only explicit
`absent`; undecodable values are non-matches.

Identify path segments with case-insensitive dictionary names or numeric
`{vendor_id, code}` pairs; mixed paths are valid. Resolve names in the
dictionary for the request Application-Id and reject ambiguous/unavailable
selectors at startup. Infer types from the dictionary. Operators must be
type-compatible. Enumerated values accept numeric codes or
case-insensitive symbolic names. Text predicates are case-sensitive by
default; explicit ignore-case is permitted. Do not normalize Unicode.

Expressions are limited to 32 nodes and eight path segments. Regexes use
Erlang `re`, compile at startup, and are limited to 256-byte patterns,
4096-byte runtime values, `match_limit=100000`, and
`match_limit_recursion=1000`. Runtime oversize/limit failures are
non-matches with bounded diagnostics. AVP predicates require an exact
Application-Id and a supported dictionary. F6 adds no 3GPP dictionary files;
tests use a synthetic application dictionary.

## Duplicate and error policy

The first valid route for a realm/Application-Id key remains first. Distinct
AVP expressions allow multiple entries for that key. Duplicate peer IDs,
invalid selectors, malformed expressions, unknown fields, invalid
Result-Codes or unsupported actions skip only that entry. A malformed
top-level route array fails whole-file validation.

`config.route_invalid` carries path, route index (one-based; 0 for default),
and bounded field/reason only. It never includes raw JSON, an AVP value, or a
configured predicate literal. Route count and Result-Code-list length have no
new explicit cap; named peer pools are limited to four, default pool is
uncapped.

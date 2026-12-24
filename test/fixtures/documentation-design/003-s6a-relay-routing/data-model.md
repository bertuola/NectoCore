# F3 proposed data and state model

**Status:** Design for approval; not a new runtime API.

## Operational configuration

`operational = #{peers := [peer()], routes := [route()]}` is decoded once.
The existing peer type and nominal identities remain authoritative.

`route()` contains:

| Field | Type | Rule |
| --- | --- | --- |
| realm | `opendsc_config:realm()` | Validated identity; existing canonical comparison |
| peer_id | `opendsc_config:peer_id()` | Exact retained peer id; case-sensitive |

Compile routes into an immutable map from canonical realm to target
configured peer id/host. The realm is a destination, not a restriction
that the next hop's Origin-Realm must equal it. There are no priorities,
weights, application-keyed route entries, actions or defaults.
Array traversal order defines first-valid duplicate retention.

## Request-local relay context

The context passed through callback extras contains the ingress owner,
configured target identity, validated routing envelope and safe diagnostic
context. It is not stored in a shared table and ends with the request.
Use a tagged tuple/map distinct from base-callback state; reject unsupported
callback invocation shapes explicitly instead of routing by a default.

Raw Session-Id exists only in the packet and temporary hashing input;
safe context holds only `session_id_hash`. Do not retain application payload
or authentication data in a context, reason term or telemetry map.

## Ownership

| State | Owner | Lifetime / mutation |
| --- | --- | --- |
| Validated peers/routes | Startup chain and initial relay callback state | Immutable until restart |
| Peer transport/admission associations | Existing `opendsc_registry` private ETS | Existing serialized lifecycle |
| Usable candidates for actual application | OTP Diameter | Current callback invocation |
| Source/hop mapping, pending request, timer | OTP Diameter | Until answer/error/deadline |
| Application session, duplicate cache, affinity | None in F3 | Not introduced |
| Telemetry observations | Attached consumers | Synchronous publication only; no new store |

No persistent_term snapshot or separate connectivity cache is introduced.
The route map can outlive a peer connection, but cannot make that peer usable.
Restart rebuilds both arrays; there is no route refresh on peer-up.

## Decision flow

1. Retain OTP framing/error handling and perform minimum routing-envelope
   validation; mandatory protocol results win. Preserve base handling and
   reject other locally unsupported P-cleared requests with 3002; never relay.
2. Detect own identity in Route-Record: 3005.
3. If addressed to local host, reject 3002; no local application exists.
4. Resolve Destination-Realm: absent route returns 3003.
5. Restrict current eligible candidates to the retained configured target;
   exclude source and visited candidate: absent eligible target returns 3002.
6. Delegate relay mutation/correlation to OTP. No alternate selection.
7. An answer returns unchanged to OTP, which restores hop correlation.
   Delivery failure or 5000 ms relay timeout returns 3002.

Loop and realm comparisons use existing case-insensitive identity semantics.
The payload is never rewritten to its canonical form.

# F13 Middleware Protocol Contract

When F19 is implemented, its
[Cx-specific exception](../../019-cx-ims-interface/spec.md) overrides the
3004 deadline and full-store outcomes below for realm-only Cx requests:
those use base 5012 when a valid answer can be formed. Other applications
and Cx requests naming the local server retain the F13 mapping.

## Shared edge pipeline

For a local middleware outcome, apply the existing pipeline in this order:

1. Decode and protocol validation.
2. Peer admission and current peer-revision authorization.
3. F12 partner screening.
4. F26 overload control when present.
5. Routing precedence and local-identity/Application-Id ownership.
6. Middleware duplicate lookup/claim.
7. Monitored backend invocation and answer validation.
8. Exactly-once answer completion and duplicate waiter fan-out.

No local backend may receive a request rejected by an earlier stage. Relay and
proxy actions continue through the existing F6 path and do not enter the
duplicate store.

An application binding is selected only for a locally addressed request. A
present Destination-Host must match the hosted identity; otherwise, when no
Destination-Host is present, Destination-Realm must match the hosted identity's
realm. Non-local requests continue through configured routing even when the
application is also hosted.

## Backend message boundary

Hosted OTP applications use `decode_format = map` and
`strict_arities = true`. OTP passes the request to its Diameter callback as a
`#diameter_packet{}`; the edge adapter rejects
decode errors and passes the decoded `msg` to the backend behavior as
`[MessageName | AvpMap]`. Grouped AVPs use the same name-plus-map form, and
dictionary cardinality controls bare versus list-valued AVPs. The backend
contract and concrete example are in
[backend-behaviour.md](backend-behaviour.md).

## Answer construction

The backend may return a complete valid answer, a base Result-Code, or an
Experimental-Result. The core validates the message against the configured
dictionary, preserves request correlation and required protocol fields, and
returns the answer to the corresponding peer. For 3GPP 5001 use
Experimental-Result with Vendor-Id 10415. Use 5012 for backend failure and
3004 for deadline/store-capacity rejection. A late backend result is ignored.

The exact answer field/AVP behavior follows RFC 6733 sections 6.2 and 7.1.1,
the relevant application dictionary, and the pinned OTP `diameter_app`
contract. The API must reject malformed backend answers visibly rather than
send them or substitute a success result.

## Duplicate rules

| Request state | Required behavior |
|---|---|
| Existing in-flight key | Add the caller as a waiter; do not invoke backend again |
| Existing completed key before expiry | Return the stored answer |
| Key expired or absent | Atomically claim and invoke backend |
| Store at capacity | Evict oldest completed entry; never evict in-flight; if all are in flight, answer 3004 before invocation |
| Duplicate handling disabled | Every matching request is independent |
| Relay or proxy role | Forward duplicate and preserve T flag; do not consult middleware store |
| Restart | Clear all in-flight and completed state; next request is new |

The key is case-normalized Origin-Host plus End-to-End Identifier; T flag is
not part of the key. Retention is configurable up to 240000 ms. Per-application
duplicate semantics (for example CC-Request-Number) remain the backend's
responsibility when configured as such; they do not change the core key.

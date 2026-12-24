# F24 Data Model

F24 adds no persistent subscriber or authentication database. Network state
is limited to bounded SWm redirect cache entries and request-local transactions.

| Entity | Fields | Lifetimes and invariants |
|---|---|---|
| SWx exchange | MAR/MAA, vector count, authentication data | Request-local; correlated by OTP `diameter` |
| S6b authorization | AAR/AAA, mobility mode, APN, PDN GW identity | Request-local; no AAA decision engine |
| SWm exchange | DER/DEA, State, EAP payload, master-session key | Request-local; no general server affinity |
| SWm redirect entry | Session-Id key, authorized host, expiry | Live entry or pre-send reservation; bounded atomically |
| Roaming partner policy | Partner, direction, role, screening, hiding | Immutable configuration snapshot |
| Authentication material | Vectors, keys, EAP payloads | `authentication_material`; never persistent or logged |

All ETS state, if introduced for redirect cache or mappings, carries a
version and `code_change/3` conversion. No funs are stored in ETS or
`persistent_term`.

# F21 SLg Diameter Contract

This contract is a planning wire profile, not conformance evidence.
All grammar and AVP metadata must be verified against TS 29.172 V19.0.0.

## Application

| Field | Value |
|---|---|
| Application-Id | `16777255` |
| Vendor-Id | `10415` |
| Base protocol | RFC 6733 |
| Request/answer commands | PLR/PLA `8388620`; LRR/LRA `8388621` |

## Procedure directions

| Procedure | Request direction | Required named destination |
|---|---|---|
| PLR/PLA | GMLC to MME | MME |
| LRR/LRA | MME to GMLC | GMLC |

The node must not substitute another peer or route fixed-destination traffic
through an intermediate Diameter agent.

## Role behavior

- **Relay:** forward allowed requests through the common F6 route and return
  correlated answers; preserve protocol-permitted AVPs.
- **Proxy:** apply F12 authorization/validation and protocol-permitted proxy
  changes; preserve the fixed Destination-Host behavior.
- **Middleware:** deliver allowed local requests to F13 and support valid
  backend-originated PLR/LRR correlated answers.

Malformed, denied, unsupported, unroutable or unavailable traffic must not
reach a forbidden target or be reported as successful delivery.

## Privacy contract

Location-Estimate, Velocity-Estimate, ECGI and reviewed cell/area identities
are location-sensitive and must be absent or zeroed in node-managed capture.
They must not appear in logs, metrics, traces or exports.

IMSI, MSISDN and IMEI are subscriber identifiers and are masked in logs,
traces and default captures. An audited identifier-only capture exception
does not permit location values.

Authentication material is never clear.

## Failure contract

Use standards-grounded RFC 6733/TS 29.172 outcomes for malformed requests,
unsupported mandatory AVPs, denied destinations, unreachable named peers,
invalid answers and backend failures. No success-shaped fallback or delivery
to a different named destination is permitted.

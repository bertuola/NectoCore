# F22 SLh Diameter Contract

This is a planning wire profile, not conformance evidence. Verify it line by
line against TS 29.173 V19.0.0.

## Application

| Field | Value |
|---|---|
| Application-Id | `16777291` |
| Vendor-Id | `10415` |
| Command pair | RIR/RIA code `8388622` |
| Session behavior | NO_STATE_MAINTAINED |
| Base protocol | RFC 6733 |

## Procedure directions

| Procedure | Request direction | Responder |
|---|---|---|
| RIR/RIA | GMLC → HSS | HSS or local HSS backend |

RIA may return an MME identity only for the MME-only F22 profile. SGSN,
MSC, AAA and combined-node serving results are outside F22 downstream
acceptance and must not be substituted into F21 routing.

## Role behavior

- **Relay:** forward a valid RIR to an authorized HSS and return a correlated
  RIA to the GMLC.
- **Proxy:** apply existing screening/validation and permitted role changes,
  preserving the no-state RIR/RIA behavior.
- **Middleware:** deliver RIR to the local HSS backend and return a validated
  RIA or explicit failure. No backend-originated RIR/RIA is required.

## Downstream contract

RIA is not an affinity record. The GMLC sends a separate F21 PLR and F21
applies its own named-MME authorization and direct routing rules.

## Privacy contract

IMSI/MSISDN are subscriber identifiers. MME-Name, MME-Realm and grouped
Serving-Node topology are never clear in logs, traces, metrics, exports or
node-managed captures. Subscriber identifiers may use only F17's
identifier-only audited exception.

## Failure contract

Malformed, denied, unsupported, unroutable or invalid RIR/RIA traffic uses
standards-grounded RFC 6733/TS 29.173 errors or discard behavior. No
fabricated RIA, unknown MME, MME substitution or success-shaped backend
answer is permitted.

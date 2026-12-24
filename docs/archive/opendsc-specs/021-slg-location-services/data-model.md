# F21 Data Model: SLg

F21 adds no persistent location, subscriber, affinity or binding state.
Transaction state remains in OTP `diameter`; F13 holds only request-local
middleware state and bounded duplicate handling.

## Protocol entities

| Entity | Fields | Invariants |
|---|---|---|
| SLg application | Application-Id `16777255`; Vendor-Id `10415` | Enabled only via existing application configuration |
| Procedure pair | PLR/PLA code 8388620; LRR/LRA code 8388621 | Request/answer share a command code and correlate by Diameter identifiers |
| Named destination | GMLC or MME Diameter identity and realm | Directly reachable eligible peer only; no intermediary |
| Location result | Location estimate, velocity and reviewed cell/area identities | Diagnostic/capture `location` sensitivity |
| Subscriber identifier | IMSI, MSISDN or IMEI | Masked in logs/traces/default captures |

The listed command and AVP identities are the planning baseline. Exact AVP
metadata is verified against TS 29.172 and OTP in implementation.

## Message flows

| Procedure | Initiator | Responder | Node responsibility | State owner |
|---|---|---|---|---|
| PLR/PLA | GMLC | Named MME | Edge checks, direct route or local backend, correlated answer | MME/backend owns location decision |
| LRR/LRA | MME | Named GMLC | Edge checks, direct route or local backend, correlated answer | MME-originating state is request-local |

No intermediate peer is eligible for either fixed-destination exchange.

## Backend originations

The existing F13 API carries backend identity, Application-Id, command code,
request deadline and a correlated answer. Middleware originations may send
PLR or LRR only with the existing authorization and direct named-destination
rules. The backend receives the correlated PLA or LRA or the existing
failure outcome.

## Configuration

- `application_modules`: cold mapping for SLg Application-Id.
- F6 routes/default route: hot routing policy.
- F12 partner authorization: hot realm/application/command policy.
- F13 backend binding: cold binding for local GMLC/MME delivery.

No F21-specific peer field or persistent setting is introduced.

## Privacy inventory

Sensitivity is metadata for diagnostics and capture, not a wire field.

| AVP or identity | Sensitivity | Capture/log behavior |
|---|---|---|
| Location-Estimate | `location` | Redact in every capture mode; never emit in logs/traces |
| Velocity-Estimate | `location` | Redact in every capture mode; never emit in logs/traces |
| ECGI and reviewed cell/area identities | `location` | Redact or omit; never emit as metric labels |
| IMSI/MSISDN/IMEI | `subscriber_identifier` | Mask; audited exception is identifier-only |
| Authentication material | `authentication` | Never clear |

Unknown or unclassifiable sensitive AVPs fail closed in capture and never
produce a successful privacy-shaped validation fallback.

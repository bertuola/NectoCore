# F22 Data Model: SLh

F22 is stateless beyond OTP transaction correlation and request-local
middleware handling.

## Protocol entities

| Entity | Fields | Invariants |
|---|---|---|
| SLh application | Application-Id `16777291`; Vendor-Id `10415` | Enabled only via existing application mapping |
| RIR/RIA exchange | Command code `8388622`; Auth-Session-State NO_STATE_MAINTAINED | Correlate by Diameter identifiers; no affinity state |
| RIR subscriber identity | IMSI and/or MSISDN | Identifier sensitivity; at least one identity follows reviewed grammar |
| Serving-node result | MME-Name and MME-Realm from RIA | MME only; topology sensitivity; request-local |
| HSS/backend answer | Correlated RIA or explicit failure | HSS/backend remains authoritative |

Exact AVP codes and types remain verification items until T001-type research
is complete.

## Message flows

| Flow | Initiator | Responder | F22 responsibility | State owner |
|---|---|---|---|---|
| RIR/RIA | GMLC | HSS or HSS backend | Edge checks, route/deliver, correlated answer | HSS/backend supplies serving-MME result |
| Separate F21 PLR/PLA | GMLC | MME named by the GMLC | F21 reauthorizes and routes | MME/backend owns location decision |

F22 does not pass RIA data through a hidden callback or store it for a later
request. The GMLC receives RIA and sends a separate PLR.

## State and lifecycle

- OTP `diameter` owns RIR/RIA transaction correlation and per-attempt timers.
- F13 owns only bounded request-local backend callback/duplicate handling.
- No subscriber, topology, affinity or RIA cache record is created.
- A duplicate RIR follows OTP/F13 duplicate behavior and creates no routing
  binding.

## Privacy inventory

| AVP or identity | Sensitivity | Handling |
|---|---|---|
| User-Name/IMSI | `subscriber_identifier` | Mask in logs/traces/default captures |
| MSISDN | `subscriber_identifier` | Mask in logs/traces/default captures |
| MME-Name | `topology` | Never emit or capture unmasked |
| MME-Realm | `topology` | Never emit or capture unmasked |
| Serving-Node/grouped topology | `topology` | Fail closed if unclassifiable |

## Backend answer contract

The in-node HSS backend answers RIR with a valid RIA containing an authorized
MME result, or an existing failure outcome. F22 does not require backend
originated RIR/RIA.

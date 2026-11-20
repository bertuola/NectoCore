# F22 Research: SLh Location Routing

**Status**: Planning research complete, 2026-11-20. It pins the standards
baseline and design constraints; it does not certify a dictionary or
implementation.

## Standards baseline

**Decision**: Use 3GPP TS 29.173 V19.0.0 and TS 23.271 Release 19.

**Rationale**: V19.0.0 is the ETSI Release 19 edition for the Diameter-based
SLh interface and is reproducible for command/AVP review.

**Normative sources**:

- TS 29.173 V19.0.0 §6.2.2–6.2.4: command codes and RIR/RIA grammar.
- TS 29.173 V19.0.0 §6.3: result and experimental-result handling.
- TS 29.173 V19.0.0 §6.4: SLh AVP definitions.
- TS 23.271 Release 19: stage-2 location-routing flows.
- RFC 6733: base protocol, transaction and error behavior.

Official source:
[TS 29.173 V19.0.0](https://www.etsi.org/deliver/etsi_ts/129100_129199/129173/19.00.00_60/ts_129173v190000p.pdf).

## Procedure and identifiers

| Request/answer | Command-Code | Direction |
|---|---:|---|
| RIR/RIA | 8388622 | GMLC → HSS and HSS → GMLC |

The SLh Application-Id is `16777291`, Vendor-Id `10415`, and
Auth-Session-State is NO_STATE_MAINTAINED. TS 29.173 §6.2.2 says the
Vendor-Specific-Application-Id AVP is ignored or omitted as specified;
the exact response grammar and R-bit/PXY metadata require line review.

## Dictionary design

**Decision**: Generate `opendsc_slh_r19` from a dedicated
`dia/ts29173_slh_r19.dia` with OTP `diameter_make`,
`indirect_inherits` and an explicit shared-AVP allowlist.

**Rationale**: SLh shares base 3GPP AVPs and routing/topology types with
S6a/S13/SLg families. Selective inheritance prevents source drift and
unreviewed AVP import.

**Alternatives considered**:

- Copy every shared AVP locally: rejected because it duplicates metadata.
- Inherit every available dictionary: rejected because of unintended AVPs.
- Hand-maintain an OTP module: rejected because it bypasses deterministic
  dictionary generation and metadata checks.

## Open AVP verification gates

1. Verify RIR grammar: Session-Id, base AVPs, User-Name/MSISDN,
   GMLC-Number, Supported-Features, optional intermediates and Route-Record.
2. Verify RIA grammar: base AVPs, User-Name/MSISDN, LMSI, Serving-Node,
   Additional-Serving-Node, GMLC/PPR address fields and RIA-Flags.
3. Verify MME-Name and MME-Realm codes/types/flags, plus Serving-Node and
   grouped children. Confirm MME-only acceptance while rejecting other
   serving-node types.
4. Verify all cardinalities, optional/mandatory flags and result/error AVPs.
5. Verify `indirect_inherits` metadata under OTP 29.1.2.

## Routing and middleware

**Decision**: RIA is request-local. It does not create affinity or persistent
binding. The GMLC sends a separate F21 PLR that is reauthorized and rerouted.

**Rationale**: The project has no stateless subscriber affinity owner and
the clarification explicitly excludes cross-request F22 state. F21 remains
the owner of Destination-Host and direct-MME delivery.

The HSS/backend is authoritative for RIR and answers RIA only; F22 does not
require HSS-originated RIR/RIA.

## Privacy classification

| Content | Class | Handling |
|---|---|---|
| IMSI | `subscriber_identifier` | Mask in logs/traces/default captures; audited identifier-only exception may apply |
| MSISDN | `subscriber_identifier` | Mask in logs/traces/default captures; audited identifier-only exception may apply |
| MME-Name/MME-Realm and Serving-Node | `topology` | Never emit or persist unmasked |
| Authentication material | `authentication` | Never clear |

Unknown or unclassifiable topology/subscriber content follows F17
fail-closed capture behavior.

## Alternatives considered

- Store RIA as durable affinity: rejected by the clarification and
  project state model.
- Allow MME and SGSN serving nodes: rejected by clarification; F22 is MME-only.
- Permit backend-originated RIR/RIA: rejected; backend answers RIR only.
- Use a special HSS-to-GMLC topology exposure mode: rejected; topology
  remains protected in all node-managed captures.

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

## Reviewed traceability matrix

| Area | Review result | Normative reference | Implementation evidence |
|---|---|---|---|
| SLh application identity | Application-Id `16777291`, 3GPP Vendor-Id `10415` | TS 29.173 V19.0.0 §§6.1, 6.4 | `dia/ts29173_slh_r19.dia`; `opendsc_slh_validation.erl` |
| RIR command | Command code `8388622`, request, PXY | TS 29.173 V19.0.0 §6.2.2; RFC 6733 §3.1 | `opendsc_slh_r19:msg_header('RIR')`; RIR suite |
| RIA command | Command code `8388622`, answer, PXY | TS 29.173 V19.0.0 §6.2.2; RFC 6733 §3.1 | `opendsc_slh_r19:msg_header('RIA')`; RIA suite |
| Session state | `Auth-Session-State` is required and must be `NO_STATE_MAINTAINED` (`1`) | TS 29.173 V19.0.0 §6.2.2–6.2.4 | `opendsc_slh_validation:validate_common/2` |
| RIR subscriber identity | IMSI is `User-Name` and/or MSISDN AVP 701, 10415; at least one identity is required | TS 29.173 V19.0.0 §6.4 | Dictionary AVPs 1 and 701; `validate_request/1` |
| GMLC routing fields | `GMLC-Number` 1474 is OctetString, M/V; `Destination-Realm` and optional `Destination-Host` follow base routing | TS 29.173 V19.0.0 §§6.2.2, 6.4; RFC 6733 §6.1 | `dia/ts29173_slh_r19.dia`; fixed-destination routing |
| RIA serving node | `Serving-Node` 2401 and `Additional-Serving-Node` 2406 are 3GPP grouped AVPs; MME-only F22 acceptance requires MME-Name 2402 and MME-Realm 2408 | TS 29.173 V19.0.0 §6.4 | `validate_mme_result/1`; privacy classifier |
| MME identity | `MME-Name` 2402 is DiameterIdentity, M/V; `MME-Realm` 2408 is DiameterIdentity, V | TS 29.173 V19.0.0 §6.4 | Dictionary metadata tests; MME-only suite cases |
| LMSI and RIA-Flags | LMSI is inherited as `LMSI`; RIA-Flags 2411 is Unsigned32, V | TS 29.173 V19.0.0 §6.4 | Dictionary metadata and round-trip tests |
| Base AVP cardinalities | Session-Id, Auth-Session-State, Origin/Realm fields and answer result fields follow the reviewed RIR/RIA `.dia` grammar | TS 29.173 V19.0.0 §§6.2.2–6.2.4; RFC 6733 | `opendsc_slh_r19:avp_arity/2`; grammar tests |
| Result handling | Duplicate/missing and conflicting Result-Code/Experimental-Result AVPs are rejected; success answers require MME serving-node identity | TS 29.173 V19.0.0 §6.3; RFC 6733 §§7.1–7.2 | `validate_answer/1`, `validate_result/2`, `validate_mme_result/1` |
| Stage-2 flow | GMLC obtains the current MME by RIR/RIA, then sends a separate SLg PLR; F22 creates no subscriber affinity | TS 23.271 Release 19; clarification 2026-11-20 | F21/F22 loopback suite; no RIA cache or ETS binding |
| Optional AVPs and unknown mandatory AVPs | Relay/proxy preserve permitted optional AVPs; unknown mandatory AVPs use standards-base protocol error handling | RFC 6733 §3.2; TS 29.173 V19.0.0 §6.4 | Common relay forward/mandatory-error path; no F22 AVP stripping |

This matrix replaces the previous open gate for command, application, vendor,
session-state, grouped serving-node and result-handling metadata. Independent
interoperability remains optional and is not treated as evidence of
conformance.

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

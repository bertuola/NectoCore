# F21 Research: SLg Location Services

**Status**: Planning research complete, 2026-11-20. It pins the standards
baseline and design constraints; it does not certify a dictionary or
implementation.

## Standards baseline

**Decision**: Use 3GPP TS 29.172 V19.0.0 and TS 23.271 Release 19 for stage-2
and stage-3 location flows.

**Rationale**: V19.0.0 is the latest ETSI Release 19 edition found for
TS 29.172 and explicitly identifies the SLg ELP application and procedures.

**Normative sources**:

- TS 29.172 V19.0.0, §7.2: vendor-specific application and command codes.
- TS 29.172 V19.0.0, §7.3.1–7.3.4: PLR/PLA/LRR/LRA command definitions.
- TS 29.172 V19.0.0, §7.4: SLg AVP definitions.
- TS 29.172 V19.0.0, §7.5: Result-Code and Experimental-Result handling.
- TS 23.271 Release 19: location-services stage-2 flows.
- RFC 6733: Diameter base protocol, correlation and proxy behavior.

Official source:
[TS 29.172 V19.0.0](https://www.etsi.org/deliver/etsi_ts/129100_129199/129172/19.00.00_60/ts_129172v190000p.pdf).

## Procedure and application identifiers

| Request/answer | Command-Code | Direction |
|---|---:|---|
| PLR/PLA | 8388620 | GMLC → MME |
| LRR/LRA | 8388621 | MME → GMLC |

The SLg Application-Id is `16777255` and the 3GPP Vendor-Id is `10415`.
The exact R-bit/PXY bit and command grammar are implementation dictionary
gates requiring a line-by-line review of TS 29.172 §7.3.

TS 29.172 §7.2 states that Vendor-Specific-Application-Id is not included
in commands by compliant nodes and received instances are ignored. F21 must
verify this behavior in the reviewed grammar rather than copying an
interoperability workaround as a new validation rule.

## Dictionary design

**Decision**: Generate `opendsc_slg_r19` from a dedicated
`dia/ts29172_slg_r19.dia`. Build it with OTP 29.1.2 `diameter_make`,
`indirect_inherits` and a public explicit shared-AVP allowlist.

**Rationale**: SLg shares base and 3GPP AVPs with other applications.
Selective inheritance avoids copying metadata and drift. It does not prove
conformance; compile and runtime round-trip assertions remain required.

**Alternatives considered**:

- Copy every shared AVP locally: rejected because it duplicates source
  metadata and can cause code/vendor/type mismatches.
- Inherit all dictionaries recursively: rejected because unreviewed names
  can enter the SLg profile.
- A hand-written OTP module: rejected because it bypasses the repository's
  deterministic dictionary generation pattern.

## Open dictionary verification gates

1. Record every in-scope AVP with code, Vendor-Id, type, M/V flags,
   cardinality and grouped closure.
2. Verify all command grammars and answer alternatives from TS 29.172 §7.3.
3. Verify `Location-Estimate`, `Velocity-Estimate`, `ECGI`, position data,
   and all cell/area AVPs before assigning sensitivity.
4. Verify `indirect_inherits` is honored by OTP 29.1.2 and metadata checks
   fail on missing, duplicate or incompatible inherited AVPs.
5. Verify the MME/GMLC names and `Destination-Host` behavior against RFC 6733
   and the fixed-destination clarification.
6. Verify TS 29.172 §7.5 experimental and base error outcomes for no-route,
   denied, unavailable and malformed traffic.

## Routing and middleware

**Decision**: Reuse F6, F12 and F13. Never forward fixed-destination PLR/LRR
through an intermediate peer. In middleware, F13 delivers requests and
correlates valid peer answers back to a backend.

**Rationale**: The clarification establishes direct named-peer delivery.
No session/affinity state is needed for stateless location exchanges.
Backend originations use the existing F13 request path.

## Privacy classification

**Decision**: Classify location values as `location`, subscriber identifiers
as `subscriber_identifier`, and authentication material as
`authentication`. Location values are always zeroed or omitted in
node-managed capture and never emitted in logs, traces or metrics.

| Content | Class | Handling |
|---|---|---|
| Location-Estimate | `location` | Never clear in logs, traces, metrics, exports or captures |
| Velocity-Estimate | `location` | Never clear in logs, traces, metrics, exports or captures |
| ECGI and reviewed cell/area AVPs | `location` | Never clear in logs, traces, metrics, exports or captures |
| IMSI, MSISDN, IMEI | `subscriber_identifier` | Mask or omit; audited capture exception may apply only to identifiers |
| Authentication material | `authentication` | Never clear |

The AVP names and codes are inventory inputs, not complete verified wire
metadata. Unknown or unclassifiable location content follows F17
fail-closed capture behavior.

## Alternatives considered

- Allowing intermediaries for fixed destinations: rejected by clarification.
- Adding SLg state to OpenDSC: rejected because OTP transactions and F13
  request handling provide the needed lifetime.
- Adding F21 events/alarms: rejected because existing routing, screening,
  backend and validation contracts cover the outcomes.

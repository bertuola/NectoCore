# ADR 0020: F18 S13 dictionary and privacy boundary

## Status

Accepted as the F18 design direction; implementation and acceptance remain in
progress. F10, F12, F13 and F17 readiness remain independent prerequisites.

## Context

S13 and S13' equipment identity checks use Application-Id 16777252 and the
ECR/ECA command pair defined by 3GPP TS 29.272 Release 19 §§7.2.19-7.2.20.
S6a uses a different Application-Id and has different procedure constraints.
The implementation must preserve OTP Diameter ownership of framing, decoding,
correlation and transport, while reusing the established routing, screening,
backend and observability boundaries.

## Decisions

1. Define a distinct S13 dictionary and unique OTP application alias for
   Application-Id 16777252. Inherit reviewed common definitions from the
   existing S6a/F12 dictionary with OTP `indirect_inherits`; keep S6a's
   Application-Id and dictionary unchanged. Do not combine both application
   IDs in one dictionary or introduce a second codec.
2. Apply S13-specific ECR/ECA validation and role behavior at the existing
   Diameter callback boundary. Reuse F6 routing, F12 authorization and role
   policy, F10's committed configuration snapshot, F13's local backend
   contract and OTP Diameter's public calls. Do not create a second
   configuration authority or transaction store.
3. Treat Terminal-Information, IMEI, Software-Version, MEID and User-Name in
   ECR traffic as sensitive. F17 capture must force-mask these values in both
   capture modes, recurse through grouped AVPs and fail closed before
   persistence when the packet cannot be safely classified or rewritten.
   Logs, spans and metric dimensions continue to use existing allowlists and
   bounded label domains.
4. Do not infer equipment status or persist equipment state in the core. A
   deployment may provide the EIR decision through the existing in-node
   backend behavior; failures remain visible through existing safe events and
   alarm behavior.
5. Treat changes to bootstrap application mapping as cold. Activation of the
   S13 dictionary requires a management restart; this increment changes no
   existing process-state or durable peer-document shape.

## Consequences

- The complete inherited AVP closure and S13-specific command grammar require
  reviewed traceability and synthetic test evidence before enablement.
- Unmasked-subscriber capture does not exempt S13 equipment identifiers from
  masking. Unknown or malformed ECR capture data can stop capture rather
  than risk persisting original bytes.
- F18 remains incomplete until its dependency readiness, operator scenarios
  and ordered acceptance sequence are verified.

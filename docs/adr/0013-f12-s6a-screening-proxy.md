# ADR-0013: F12 S6a/S6d screening and role selection

## Status

Accepted implementation direction on 2026-11-14; F12 implementation and
acceptance remain in progress. The production S6a/S6d dictionary is registered,
but incomplete standards validation and acceptance gates still block release.

## Context

F12 adds partner authorization and independent proxy/relay selection to the
F6 request-routing path. F10 already publishes routing, roles, partner
policies and peer revisions as one immutable generation. A request must use
that generation while still checking registry-owned live admission,
capabilities and peer revision for every outbound attempt.

The production Release 19 dictionary is generated and registered. Its
validation remains incomplete: RAT-Type and QoS-Class-Identifier domains and
conditional AVP semantics still require authoritative verification. Earlier
synthetic probes exposed decode and missing-AVP generation failures; focused
tests now cover corrected Proxy-Info decoding, but do not establish complete
Release 19 validation. The pinned OTP proxy/resend spike also did not establish
the existing F11 drain deadline for a silent peer.

## Decision

- Capture routing, role mappings, partner policies and peer revisions once
  for each request. Select `relay` or `proxy` by exact normalized
  Destination-Realm and Application-Id independently of direct-host, route
  pool or default-route selection. An absent mapping selects relay.
- Screen every admitted request against its ingress partner's exact
  Origin-Realm, Application-Id and command policy. Before each send or retry,
  filter candidates against that peer's outbound Destination-Realm,
  Application-Id and command policy as well as existing live admission,
  watchdog, capability and captured-revision checks.
- Keep the public `diameter:call/4` request-local F6 path and its bounded
  distinct-peer selection. The pinned OTP spike showed that proxy/resend alone
  does not implement configured Result-Code and timeout retries or meet the
  F11 silent-peer drain deadline. Do not replace the explicit path unless a
  public-API implementation proves those contracts and the authorization and
  privacy requirements.
- Preserve ordered original AVPs, End-to-End identifiers and permitted
  optional unknown AVPs. Append the required Route-Record and leave Hop-by-Hop
  replacement and transaction correlation to OTP. Apply no AVP-removal rule
  until the schema compiler can prove its safety for every message in scope.
- Register the generated production application dictionary for S6a/S6d
  decoding, while treating incomplete enum and conditional validation as
  release blockers. Do not substitute the test-only S6a dictionary or infer
  values from an unverified draft.

## Consequences

The role-selection and screening path is integrated with the registered
production decoder, but current loopbacks do not establish full S6a/S6d
validation. Missing policy remains deny-by-default. Complete conditional and
enumerated-value validation, F7 interoperability and ordered acceptance remain
release gates. See the
F12 research record at `specs/012-s6a-proxy-screening/research.md` and the
[threat model](../security/threat-model.md).

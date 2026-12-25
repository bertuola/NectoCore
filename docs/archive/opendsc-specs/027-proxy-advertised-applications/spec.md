# Feature Specification: Proxy Advertised Applications

**Feature Directory**: `027-proxy-advertised-applications`

**Created**: 2026-11-22

**Status**: Implemented (light lane: spec.md + tasks.md)

**Input**: When OpenDSC acts as a proxy, the configuration must state which
Application-Ids are announced in CER/CEA. A field capture showed the primary
relay identity advertising Sh 16777217, S6a 16777251 and S13 16777252 next to
the Relay Application-Id, contrary to F1 FR-6.

**Standards**: [RFC 6733](../../docs/ref_specs/rfc6733.txt) §2.4 (relay
agents MUST advertise the Relay Application Id; other nodes advertise locally
supported applications), §5.3 (common applications are the intersection of
the advertised sets; a relay advertisement means all applications).

## Clarifications

### Session 2026-11-22

- Q: Where is the advertised set configured? → A: Per peer in the operational
  peer file (`peers[].advertised_applications`), applied to that peer's
  CER/CEA only.
- Q: Is the Relay Application-Id advertised with the list? → A: No. Relay is
  advertised only when no list is configured; a configured list replaces it.
- Q: Which Application-Ids may be listed? → A: Only proxy-capable ones, the
  same set as proxy `roles[]`: Cx 16777216, Sh 16777217, S6a/S6d 16777251 and
  S13/S13' 16777252.
- Q: Is the current primary advertisement corrected? → A: Yes. Without a list,
  the primary identity advertises only Relay 4294967295.

## Requirements

- **FR-001**: Without `advertised_applications`, a peer connection on the
  primary identity advertises Auth-Application-Id 4294967295 only (F1 FR-6).
- **FR-002**: `peers[].advertised_applications` is an optional, nonempty array
  of unique integers from the proxy-capable set. Any other value, an empty
  array or a duplicate rejects the complete document with a reason-bearing,
  payload-free diagnostic.
- **FR-003**: When present, that peer's CER/CEA advertises exactly the listed
  Application-Ids in Auth-Application-Id, without the Relay Application-Id,
  plus any applications of backends hosted on the peer's local identity.
- **FR-004**: Every listed Application-Id needs an installed
  `application_modules` dictionary binding. A peer listing an unbound
  Application-Id fails service startup or the warm apply explicitly; it is never
  silently dropped.
- **FR-005**: Changing the field is a warm F10 peer change. The peer gets a new
  revision and its transport is recreated, so the new set takes effect at the
  next capabilities exchange.
- **FR-006**: Hosted backend identities (F13) keep advertising their bound
  applications unchanged.
- **FR-007**: OTP `diameter` stays the owner of capabilities exchange. OpenDSC
  only supplies the per-transport `capabilities` option and does not
  reimplement CER/CEA.

## Acceptance

1. Default primary peer: the CER contains Auth-Application-Id `[4294967295]`
   only.
2. A peer with `"advertised_applications": [16777251]`: its CER contains
   `[16777251]` only.
3. Invalid lists are rejected (empty, duplicate, non-integer, non-proxy ID).

## Upgrade class

Rolling restart. Remove the field before downgrading to a version that does
not recognize it. The primary advertisement change is visible to peers at the
next capabilities exchange.

## Open questions

- Advertising proxied applications in Vendor-Specific-Application-Id with
  Vendor-Id 10415 (as some 3GPP peers do) is not part of this change.

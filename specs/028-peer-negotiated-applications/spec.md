# Feature Specification: Negotiated Application-Ids in the Peer View

**Feature Directory**: `028-peer-negotiated-applications`

**Created**: 2026-11-22

**Status**: Implemented (light lane: spec.md + tasks.md)

**Input**: Add Application-Id information to the CLI and the REST API, so an
operator can see which applications each connected peer negotiated, for both
incoming and outgoing connections.

**Standards**: [RFC 6733](../../docs/ref_specs/rfc6733.txt) §5.3 (the CER and
CEA carry each side's supported applications; the common set is their
intersection, and a Relay advertisement covers all applications), §2.4 (the
Relay Application Id 4294967295).

## Clarifications

### Session 2026-11-22

- Q: Which Application-Ids are shown? → A: Three sorted lists: `local`
  (advertised by OpenDSC), `remote` (advertised by the peer) and `common`.
- Q: How is `common` computed when one side is a relay? → A: Relay
  4294967295 on one side makes `common` equal to the other side's list. If
  neither side is a relay, `common` is the intersection.
- Q: When is the field present? → A: Only for a `connected` peer whose
  connection recorded the CER/CEA result. Disconnected peers omit it.
- Q: Are other capability fields (Vendor-Id, Product-Name, addresses)
  exposed? → A: No. This change adds Application-Ids only.

## Requirements

- **FR-001**: `opendsc:peers/0` adds `negotiated_applications =>
  #{local, remote, common}` to every connected peer view. Each value is a
  sorted list of unique Application-Ids from Auth-Application-Id,
  Acct-Application-Id and Vendor-Specific-Application-Id.
- **FR-002**: The field is taken from the capabilities OTP `diameter` reports
  in the `peer_up` callback. It works the same for inbound (the peer sends the
  CER) and outbound (OpenDSC sends the CER) connections. OpenDSC never
  reimplements CER/CEA.
- **FR-003**: A disconnected peer has no `negotiated_applications` field. A
  connection recorded without capability metadata also has none. Neither
  reports empty lists.
- **FR-004**: REST `GET /v1/peers/status` (`PeerView.negotiated_applications`) and
  CLI `peers list` show the same field. The management layer accepts it only
  for a `connected` view with exactly the `local`, `remote` and `common` keys,
  each holding known names or integers 0..4294967295 for unknown IDs.
  Anything else is an `invalid_response` (HTTP 500), never a partial projection.
- **FR-005**: The field contains only Application-Id names and integers. No AVP values,
  addresses or payloads are added.

## Acceptance

1. Outbound proxy peer that advertises `[16777251]`, with a CEA carrying
   `[16777251, 16777216]`: the core reports the IDs, while REST and CLI
   present `local = ["s6a"]`, `remote = ["cx", "s6a"]`, `common = ["s6a"]`.
2. Inbound proxy peer that advertises `[16777251]`, with a CER carrying
   `[16777251, 16777216]`: the same three lists.
3. Inbound peer where both sides advertise Relay: Relay on all three lists.
   The field is absent while the peer is disconnected.
4. The REST projection rejects a malformed or misplaced field with HTTP 500.

## Upgrade class

Rolling restart (core callback metadata, the registry view and the management
schema). Connection records from older code have no `local_applications` key.
They stay valid and only omit the field until the peer reconnects, so no
`code_change/3` conversion is needed.

## Open questions

- Whether to expose other negotiated capability fields (Vendor-Id,
  Product-Name, Firmware-Revision, Host-IP-Address) is left for a later
  change.

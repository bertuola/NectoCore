# S6a/S6d Topology-Hiding Contract

## Boundary

This contract governs Application-Id `16777251` for configured partners.
Topology hiding changes only configured host identities and URI host
components. It does not change the Diameter transport, framing, peer FSM,
transaction correlation, or timers owned by OTP `diameter`.

The partner policy is selected from one committed F10 schema-5 snapshot.
Ingress and egress are independent. If the partner/application/direction is
not enabled, F14 leaves the message unchanged. Internal identities are
selected by the configured node-identity namespace and the field's
specification-defined semantics, not by a textual dot or suffix heuristic.

## AVP and direction matrix

| AVP/path | Wire type | Egress toward partner | Ingress from partner |
|---|---|---|---|
| `Origin-Host` (264) | DiameterIdentity | Hide when it identifies an internal host, in requests and answers. | Partner's own origin identity remains unchanged. |
| `Destination-Host` (293) | DiameterIdentity | Hide only when it names an internal host. | Resolve partner-scoped pseudonyms before route selection or local delivery. |
| `Route-Record` (282) | DiameterIdentity | Hide internal identities, including this node's entry. | Restore only recognized locally issued entries before F6 loop detection; do not rewrite another node's entry. |
| `Proxy-Info/Proxy-Host` (284/280) | Grouped / DiameterIdentity | Hide an internal proxy identity; preserve other Proxy-Info children. | Restore recognized partner-scoped pseudonyms; preserve unrelated grouped data. |
| `Error-Reporting-Host` (294) | DiameterIdentity | Hide an internal identity. | Restore a recognized local pseudonym if present. |
| `Session-Id` (263), leading host component | UTF8String | Hide only the leading internal host component. | Restore only a recognized pseudonym in that component. Preserve remaining bytes. |
| `Redirect-Host` (292), URI host | DiameterURI | Rewrite only a known internal URI host. | Restore only a recognized partner pseudonym in the URI host. |
| `Failed-AVP` (279), nested host-bearing leaf | Grouped | Recurse and apply the matching leaf rule. Preserve unrelated error data. | Recurse and restore only recognized pseudonyms under applicable rules. |
| `Coupled-Node-Diameter-ID` (1666) | DiameterIdentity | Hide when it identifies an internal host. | Restore recognized pseudonyms. |
| `SGs-MME-Identity` (1664) | UTF8String; TS 23.003 defines an MME FQDN | Hide/restore as an internal MME host identity. | Restore recognized pseudonyms before local use. |
| `MIP6-Agent-Info/MIP-Home-Agent-Host/Destination-Host` (486/348/293) | Grouped / Grouped / DiameterIdentity | Recurse to the host leaf and hide internal identity. Preserve `Destination-Realm` and `MIP-Home-Agent-Address`. | Restore recognized pseudonyms at the host leaf; preserve other children. |
| `SCEF-ID` (3125) | DiameterIdentity | Hide when it names an internal node. | Restore recognized pseudonyms. |
| `Trace-Reporting-Consumer-Uri` (1727), URI host | DiameterURI | Rewrite only a known internal URI host. | Restore only a recognized partner pseudonym in the URI host. |

The inventory is sourced from [research.md](../research.md), TS 29.272 V19.6.0
and the production dictionary. `Origin-Realm`, `Destination-Realm`,
`SCEF-Realm`, APN names, IP addresses, subscriber identifiers, and opaque
application values are not host identities for this contract and are
unchanged.

For both URI AVPs, preserve scheme, port, transport, protocol parameters and
non-host URI text. A URI parse or rebuilt-value validation failure is an
explicit transformation failure, never a partial rewrite. For Session-Id,
preserve the exact non-host suffix. Host canonicalization may be used for
lookup, but the mapping returns the exact original identity bytes.

## Pipeline contract

1. Capture the configured partner identity and one F10 snapshot for the
   message.
2. On ingress, validate and screen according to existing F12 behavior, then
   restore applicable partner pseudonyms before `Destination-Host` routing,
   backend selection, local delivery, or F6 loop detection. Restore locally
   issued `Route-Record` values before checking this node's own identity.
3. On egress, finish routing/screening/proxy policy and protocol-owned
   `Route-Record` construction first. Transform a private finalized message
   copy immediately before the peer call/send. Each retry starts from the
   unmodified original and applies the selected peer's partner policy anew.
4. Validate the complete transformed message before forwarding. Persist a
   newly generated mapping before exposing its pseudonym. A persistence,
   key, resolution, URI, validation, or collision error prevents forwarding
   of the entire message.
5. Transform answers under the relevant partner/direction policy and preserve
   OTP `diameter` transaction correlation.

## Failure contract

- An ingress request with an unknown, malformed, expired, wrong-partner, or
  otherwise unauthenticated pseudonym is not routed or delivered. When a
  valid error answer can be formed, answer with
  `DIAMETER_UNABLE_TO_DELIVER` (3002).
- An answer containing an unresolvable pseudonym is discarded. If it is
  correlated to an outstanding request and a valid error answer can be
  formed, return 3002 to that request's originator; otherwise discard and
  emit the bounded unresolvable event.
- No transformation failure may send a partly transformed message, substitute
  a successful destination, or expose an unverified internal destination.
- The resolution-failure counter and major alarm are per configured partner.
  Logs include approved internal host/pseudonym diagnostics only where the
  event definition permits; key bytes and application payloads are forbidden.

## Required verification

Common Test uses synthetic loopback peers and checks every message actually
forwarded at the peer boundary. A recursive leak assertion searches every
AVP value, grouped child, Session-Id host component, and supported URI host
for configured internal-host fixtures. The assertion must also prove that
realm AVPs and all non-host Session-Id/URI components are unchanged.

Acceptance covers:

- Attach, Update-Location, Cancel-Location, Insert-Subscriber-Data and
  server-initiated Cancel-Location request flows.
- Unknown, expired, wrong-partner and missing-key pseudonyms; no forwarding
  to a forbidden target; expected 3002 or answer discard.
- Restart, key rotation, retained-key resolution, and protected F11
  backup/restore.
- Own `Route-Record` loop detection; disabled-policy isolation; mapping
  collision and persistence failure.
- Required allowlisted events and alarm raise/clear behavior without key or
  payload leakage.
- Wireshark inspection of a local synthetic capture to independently confirm
  the on-wire AVP values and unchanged realms.

## Management configuration contract

The policy resource is `GET/PUT /v1/policies/topology-hiding`. Reads require
viewer access and return the `topology_hiding` object from one retained F10
version with its strong ETag. Replacement requires administrator access, that
version in `If-Match`, and the complete `topology_hiding` object. The REST
operation and HTTPS CLI command `topology replace` submit the same audited F10
configuration update; validation, persistence, compensation, version
conflicts, and errors remain native-owned. CLI replacement reads bounded JSON
from stdin. Key paths and key bytes remain bootstrap-managed and are not part
of this resource.

## Standards sources

- RFC 6733 §§4.3.1–4.3.2, 6.3–6.7.3, 6.12, 7.4–7.5, 8.8 and 6.1.7.
- TS 29.272 V19.6.0 §§7.2, 7.3.45, 7.3.175, 7.3.177, 7.3.195 and 7.3.252.
- TS 29.336 §8.4.5; TS 23.003 §§19.4.2.4 and 19.4.2.6.
- GSMA IR.88 v28.0: DEA/IPX topology hiding and preserving path validation.
  Record the exact numbered paragraph locator from the official PDF before
  implementation acceptance.

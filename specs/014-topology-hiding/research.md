# F14 Research: Topology Hiding

## Decision: partner-scoped HMAC with durable mappings

Use HMAC-SHA-256 pseudonyms with a truncated 128-bit token and a durable,
partner-scoped reverse-mapping table. The output form is
`<key-id>.<base32-token>.<partner-facing-realm>`. The Base32 token is
lowercase, unpadded RFC 4648 Base32 (26 characters for 16 bytes) and fits in
one DNS label. The key-id is a short DNS-safe label. The complete generated
identity must fit the repository's Diameter identity validator and DNS name
limits; configuration that cannot leave room for the key-id, token and realm
is rejected.

The HMAC input is domain-separated and includes the configured partner ID and
the canonical internal host identity. It does not include Application-Id, so a
given internal host has one stable pseudonym within a partner's namespace,
even when that host appears in more than one S6a/S6d field. The partner-facing
realm is an explicit validated policy value used as the pseudonym suffix; it
does not change Origin-Realm, Destination-Realm, or other realm AVPs.

The map has a unique reverse key `(partner_id, key_id, token)` and a stable
forward key `(partner_id, canonical_internal_host)`. Existing mappings are
reused after key rotation; new mappings use the active key. A mapping is
persisted before its pseudonym is sent. On resolution, the partner scope and
key identifier must match, the mapping must be unexpired, and the HMAC must
be recomputed and compared before returning the original host bytes. Missing
mapping, expired mapping, unavailable key, or failed authentication is
unresolvable. Thus losing all copies of a required key makes its pseudonyms
unresolvable, even if a stale map row remains.

The map is a durable namespace behind the existing state-store abstraction;
the existing volatile operations used for F13 duplicate handling remain
volatile. The durable map and key ring are captured together in F11 protected
backups. Mapping records contain internal topology and are protected like
secrets. Key bytes remain in bootstrap-referenced files, have restrictive
permissions, and never enter operational JSON, logs, or clear exports.

## Alternatives considered

| Scheme | Advantages | Disadvantages | Decision |
|---|---|---|---|
| AES-SIV (RFC 5297) | Deterministic authenticated encryption; reverse operation needs no mapping table | OTP 29.1.2 does not expose AES-SIV as a public crypto cipher; implementing RFC 5297 from lower-level primitives or adding a cryptographic dependency is undesirable. Ciphertext expands with host length plus the SIV, then Base32 expansion can exceed Diameter/DNS identity limits when the partner-facing realm is appended. | Rejected |
| Keyed HMAC with durable mapping | Fixed-length pseudonym; available OTP HMAC primitive; deterministic and partner-scoped; short Base32 label | Requires durable, bounded mapping state; backup/restore must keep mappings and key files consistent; key loss or map loss makes affected pseudonyms unresolvable | Selected |
| Random pseudonym with mapping | Simple reverse lookup | Not deterministic and therefore fails the stable-pseudonym requirement | Rejected |
| AES-GCM with a deterministic nonce or custom AES-SIV | Could appear to avoid mapping state | Deterministic nonce use is not a safe substitute for SIV; custom cryptography would add risk | Rejected |

RFC 5297 §4 describes deterministic authenticated encryption using SIV and
producing a synthetic IV in addition to the ciphertext. The pinned OTP 29.1.2
crypto algorithm table lists the supported AEAD ciphers and does not list an
SIV cipher. A local `crypto:supports(ciphers)` probe returned no cipher whose
name contains `siv`; `crypto:supports(macs)` included `hmac`. This supports the
decision without relying on an external crypto dependency.

## Identity format and limits

- RFC 6733 §4.3.1 defines DiameterIdentity as a fully qualified domain name;
  RFC 6733 §4.3.2 defines DiameterURI. RFC 1035 §2.3.4 limits DNS labels to
  63 octets and the encoded name to 255 wire octets. RFC 4648 §6 supplies the
  Base32 alphabet. The existing configuration validator accepts identities
  up to 255 bytes; the F14 validator must additionally enforce label and
  complete-name limits for generated pseudonyms.
- The 16-byte HMAC token encodes to 26 unpadded Base32 characters, avoiding
  ciphertext-length leakage and keeping the token within one DNS label.
- Bound key-id label length, require lower-case DNS-safe labels, reject
  invalid or overlong partner-facing realms, and reject any complete
  pseudonym that cannot be represented as a valid Diameter identity.
- Detect a token collision against the unique mapping key. Never overwrite a
  different host mapping; fail the transformation visibly and do not send the
  message.

## S6a/S6d host-field inventory

The application scope is Application-Id `16777251` and TS 29.272 V19.6.0
(Release 19). The primary 3GPP archive entry is
[29272-j60.zip](https://www.3gpp.org/ftp/Specs/archive/29_series/29.272/29272-j60.zip).
The repository's production grammar is
[ts29272_s6a_s13_r19.dia](../../apps/stacks/necto_diameter/dia/ts29272_s6a_s13_r19.dia); its dictionary
traceability source is
[s6a-avp-traceability.csv](../012-s6a-proxy-screening/s6a-avp-traceability.csv).
The table below records host-bearing leaves and the host component of URI
values. All listed rules are restricted to values that identify a node in the
internal host namespace and are scoped by the configured partner.

| Field and path | AVP code/type | Source | Carrier/direction and rule |
|---|---|---|---|
| `Origin-Host` | 264, DiameterIdentity | RFC 6733 §6.3 | Egress request/answer: hide an internal identity. Ingress: leave the partner's own origin identity unchanged. |
| `Destination-Host` | 293, DiameterIdentity | RFC 6733 §6.5 | Ingress request: resolve this partner's pseudonym before route selection or local delivery. |
| `Route-Record` | 282, DiameterIdentity | RFC 6733 §6.7.1 | Egress: hide internal identities, including the node's own entry. Ingress: restore only recognized locally issued entries before loop detection; do not rewrite another node's entry. |
| `Proxy-Info/Proxy-Host` | 284 Grouped / 280 DiameterIdentity | RFC 6733 §§6.7.2–6.7.3 | Egress: hide internal proxy identities. Ingress: restore recognized partner-scoped pseudonyms; preserve other grouped data. |
| `Error-Reporting-Host` | 294, DiameterIdentity | RFC 6733 §7.4 | Egress: hide an internal identity. Ingress: restore a recognized pseudonym if present. |
| `Session-Id` leading host component | 263, UTF8String | RFC 6733 §8.8 | Egress: replace only the leading internal host component. Ingress: restore only that component; preserve the remaining components byte-for-byte. |
| `Redirect-Host` URI host component | 292, DiameterURI | RFC 6733 §§4.3.2, 6.12 | Egress/ingress: rewrite/restore the URI host only; preserve scheme, port, transport and protocol parameters. Included following user clarification. |
| Host AVPs nested in `Failed-AVP` | 279, Grouped | RFC 6733 §7.5 | Recurse through its contained AVP and apply the same leaf rule; do not rewrite unrelated error data. |
| `Coupled-Node-Diameter-ID` | 1666, DiameterIdentity | TS 29.272 §7.3.177; TS 23.003 §§19.4.2.4, 19.4.2.6 | Optional in ULR; contains the coupled S6a/S6d node identity. Hide/restore as an internal host. |
| `SGs-MME-Identity` | 1664, UTF8String | TS 29.272 §7.3.175; TS 23.003 §19.4.2.4 | Optional in ULR; its defined value is the MME node FQDN. Hide/restore the complete FQDN when it is internal. |
| `MIP6-Agent-Info/MIP-Home-Agent-Host/Destination-Host` | 486 Grouped / 348 Grouped / 293 DiameterIdentity | TS 29.272 §7.3.45; RFC 5447 and RFC 4004 §7.11 | Recurse into the grouped host field and hide/restore only the FQDN. Preserve the nested Destination-Realm and MIP-Home-Agent-Address. |
| `SCEF-ID` | 3125, DiameterIdentity | TS 29.336 §8.4.5; TS 29.272 grouped usages | Hide/restore the identity when it names an internal node. It is not a realm. |
| `Trace-Reporting-Consumer-Uri` URI host component | 1727, DiameterURI | TS 29.272 §7.3.252; RFC 6733 §4.3.2 | Reached through `Trace-Data` in subscription data. Rewrite/restore the URI host only; preserve the URI's other components. Included following user clarification. |

`Origin-Realm`, `Destination-Realm`, and `SCEF-Realm` remain unchanged. Other
AVPs are not transformed merely because they contain dots: for example,
`APN-OI-Replacement` is a domain name used to construct an APN-FQDN (TS 29.272
§7.3.32), not a Diameter host identity; `MIP-Home-Agent-Address` is an
address, not an FQDN. `SGs-MME-Identity` is the exception to a type-only scan:
although its wire type is UTF8String, TS 23.003 defines its value as an MME
node FQDN.

The application grammar was checked for all DiameterIdentity- and
DiameterURI-typed entries; semantic review added SGs-MME-Identity and
distinguished realm, address, APN, and opaque identifier fields. The
implementation contract must preserve this table and recursively cover the
listed leaves in every supported grouped placement. Unknown application
extensions are not silently treated as safe host fields: they require an
explicit dictionary/rule entry before being supported by F14. Common Test
must still scan every forwarded test message for the configured internal
host-name fixtures.

## Pipeline and operational decisions

1. Ingress admission identifies the configured partner and captures one F10
   snapshot. Existing structural validation and screening remain in the edge
   path. Restore recognized partner pseudonyms before `Destination-Host`
   routing, backend selection, or application delivery. Restore locally
   issued Route-Record aliases before F6 loop detection.
2. Egress applies F12 screening and proxy policy first, adds the Route-Record
   and other protocol-owned fields, then transforms the finalized request or
   answer for the selected partner immediately before the Diameter call/send.
   Each retry is transformed afresh from the unmodified request using that
   attempt's partner policy; never transform a previously transformed copy.
3. Validate the transformed message before sending. Persistence, key lookup,
   host validation, URI parsing, or AVP rewrite failure is visible and
   prevents forwarding; never send a partially transformed packet.
4. The key ring is referenced by bootstrap configuration. A 32-byte key is
   generated from OTP's cryptographic random source and stored in an
   operator-protected file. Rotation atomically selects one new active
   key-id; previous keys remain available until every mapping they validate
   has expired. HMAC resolution checks the key as well as the durable map, so
   losing every copy of a key is explicitly an unresolvable condition.
5. Configure a partner's maximum retained-host period and require the
   configured old-key/mapping retention to be strictly longer. Use a finite
   range of 1–3650 days for retention and require a partner-specific
   declaration whenever hiding is enabled. Existing mappings expire no
   earlier than the configured period after their last issuance; a retained
   key remains while any unexpired mapping references it.
6. Follow the existing backend-health rolling-window defaults for the
   resolution-failure alarm: raise at 5 failures, clear below 2, in 60
   seconds, configurable per partner with `1 <= clear < raise` and a
   positive window. The alarm is major and uses the configured partner as its
   managed object.
7. Add a schema-5 F10 policy with `topology_hiding` settings per partner,
   Application-Id and ingress/egress direction. Absence or false remains
   disabled. Key-file references are bootstrap settings; key bytes are never
   embedded in JSON. Policy publication is atomic.
8. Add a durable pseudonym namespace to the storage abstraction without
   changing F13's volatile duplicate-state semantics. Persist the mapping
   before exposing its pseudonym. F11 backup/restore stages the mapping and
   referenced key files together, authenticates the protected archive, checks
   permissions, and publishes only a complete validated set. Enforce a
   mapping/backup size bound; do not truncate mappings or report a partial
   backup as success.

## Sources

- Erlang/OTP 29.1.2, `crypto` application, [Algorithm Details](https://www.erlang.org/doc/apps/crypto/algorithm_details.html) and `crypto:supports/1`. The supported AEAD table includes CCM, GCM and ChaCha20-Poly1305 but not AES-SIV; the local probe found `hmac` available.
- [RFC 5297](https://www.rfc-editor.org/rfc/rfc5297), especially §§2 and 4 (SIV construction and deterministic authenticated encryption).
- [RFC 6733](https://www.rfc-editor.org/rfc/rfc6733), §§4.3.1–4.3.2, 6.3–6.7.3, 6.12, 7.4–7.5, 8.8, and 6.1.7 (Diameter identities, URI, AVPs, Session-Id, loop handling).
- [RFC 1035](https://www.rfc-editor.org/rfc/rfc1035), §2.3.4 (DNS name-size limits); [RFC 4648](https://www.rfc-editor.org/rfc/rfc4648), §6 (Base32).
- [TS 29.272 V19.6.0 archive](https://www.3gpp.org/ftp/Specs/archive/29_series/29.272/29272-j60.zip), especially §§7.2, 7.3.45, 7.3.175, 7.3.177, 7.3.195, and 7.3.252.
- [TS 29.336 archive](https://www.3gpp.org/ftp/Specs/archive/29_series/29.336/) and §8.4.5 (SCEF-ID); [TS 23.003 Release 19 archive](https://www.3gpp.org/ftp/Specs/archive/23_series/23.003/) and §§19.4.2.4, 19.4.2.6 (MME/SGSN identities).
- [GSMA IR.88 v28.0](https://www.gsma.com/newsroom/wp-content/uploads/IR.88-v28.0-4.pdf) (DEA/IPX agent topology hiding and the requirement not to impair path validation). The exact numbered paragraph was not exposed by the available PDF text extraction; implementation documentation must record its section locator from the source PDF before claiming standards traceability complete.

# F9 TLS Configuration Contract

## Peer file

The existing peer-file `transport` field accepts `tcp`, `sctp`, or `tls`;
omitting it retains the existing plaintext `tcp` default. The `tls` value is
valid only for TCP peers and selects TLS independently for each peer.

| Field | TLS contract |
| --- | --- |
| `transport` | `tls` enables direct TLS for this peer |
| `direction` | Existing `inbound` or `outbound`; exactly one direction remains required |
| `origin_host` | Expected Diameter identity and exact DNS SAN reference identity |
| `address` | Existing remote literal IP for an outbound peer |
| `local_address` | Existing local literal IP used for the peer |
| `port` | Outbound TLS peer must use TCP port 5658; inbound peers do not set a peer port |

TLS does not change peer admission, realm checks, request handling, or relay
behavior after authentication. `tcp` peers continue on the configured
plaintext listener and are not silently upgraded or downgraded.

## Bootstrap files and identity

The node configures these bootstrap filesystem references when at least one
TLS peer is configured:

| Bootstrap setting | Meaning |
| --- | --- |
| `tls_certificate_file` | Node certificate and chain |
| `tls_private_key_file` | Matching node private key |
| `tls_trust_anchors_file` | Shared peer trust-anchor bundle |
| `tls_allow_tls12` | Boolean, default `false`; explicitly permit TLS 1.2 compatibility alongside TLS 1.3 |

PEM/key contents are never accepted in peer entries or configuration exports.

Both sides present a certificate and validate the remote chain using the
configured trust anchors. The remote certificate must contain a DNS
subjectAltName exactly matching the peer's configured `origin_host`,
case-insensitively. Common Name fallback and wildcard matching are rejected.
CER `Origin-Host` must match the same configured identity; outbound CEA must
match it too. The node's own
certificate must contain a DNS subjectAltName exactly matching the local
bootstrap `origin_host`.

Use mutual `verify_peer` and listener `fail_if_no_peer_cert=true`. Outbound
`server_name_indication` is the configured DiameterIdentity, not the routing
IP address. Customize hostname verification or use `verify_fun` with an
explicit exact DNS SAN check: the generic `https` matcher permits wildcards
and is not sufficient. Fail chain/validity errors; never accept all callback
events. Inbound SNI is not the remote identity. Candidate inbound identities
must come from configured peers and existing endpoint/direction checks,
then bind to CER through authenticated evidence in `capabilities_cb`.

Certificate callbacks alone do not prove TLS completion, actual negotiated
parameters, or exact owner association. Missing or stale evidence rejects
admission; the supported handoff remains a mandatory integration gate.

## TLS profile

TLS 1.3 is the default. `tls_allow_tls12=true` permits only TLS 1.3 and TLS
1.2 and retains preference for TLS 1.3. `false` permits only TLS 1.3. Reject
invalid switch types and prohibit older versions in both profiles.

Follow RFC 9325 and its updates: retain available OTP TLS 1.3 suites; TLS
1.2 compatibility uses available ECDHE-RSA/ECDHE-ECDSA suites with AES-GCM
or ChaCha20-Poly1305 only. Filter with public OTP cipher APIs and validate
nonempty usable suites for each enabled version before supplying SSL options.
Do not pass an invalid/empty cipher list that can silently fall back.

Do not override production TLS 1.3 `supported_groups`. Preserve OTP's
backend-filtered default preference, including `x25519mlkem768` where its
cryptographic backend supports it. The current OpenSSL 3.0.13 build lacks
that group; record the limitation rather than claiming hybrid negotiation.
A hybrid-capable lab must prove a default handshake and classical fallback
against an independent peer without hybrid support. Keep actual negotiated
group evidence as defined in the [event contract](events-and-alarms.md).

Disable TLS 1.2 session reuse (`reuse_sessions=false`) and TLS 1.3 session
tickets (`session_tickets=disabled`) in both roles. Every new connection
revalidates the current trust/credential generation; existing inbound
sessions are preserved. No new peer-level cipher/group or trust-store knobs
are introduced.

## Direct-TLS listener behavior

When TLS peers are configured, the node adds TLS listeners on port 5658 for
the configured primary and additional TCP listener addresses. Existing
plaintext listeners remain unchanged. TLS begins immediately after TCP
connect, before CER/CEA; in-band TLS negotiation and fallback to plaintext
port 3868 are not used.

On Windows, reject each TLS peer entry explicitly with a bounded
unsupported-platform diagnostic and retain valid plaintext entries,
including mixed files, following the pre-F10 invalid-entry policy. Create
no TLS listener, credential monitor or TLS expiry alarm on Windows.

## Startup and errors

- Missing or invalid TLS bootstrap files, mismatched key/certificate,
  invalid local identity, or unusable trust anchors fail TLS startup visibly.
- A TLS peer with an invalid peer-file entry follows the existing
  reason-bearing, payload-free peer-entry rejection contract.
- TLS handshake and identity failures reject the connection before
  application requests are accepted.
- CRL and OCSP revocation checks are not part of F9.

## Platform qualification

The accepted upgrade policy permits a separately reviewed platform change
only when the full identity, negotiated-metadata and lifecycle contract
remains demonstrable through supported interfaces. It does not approve
automatic runtime selection, unsupported socket hooks or weaker admission.

No upgrade candidate is selected; current exact pins remain authoritative.
A specific candidate requires separate approval and isolated qualification
before adoption, as defined in the
[qualification plan](../plan.md#platform-qualification-and-adoption).
Changing the crypto backend to enable a hybrid group does not by itself
satisfy the missing Diameter owner/session association.

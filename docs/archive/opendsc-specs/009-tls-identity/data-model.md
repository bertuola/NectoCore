# F9 Data Model

F9 adds runtime TLS evidence and credential-validation state to the existing
configuration and peer lifecycle. No certificate or TLS session data is
persisted.

## Entities

### TLS peer configuration

| Field | Source | Rules |
| --- | --- | --- |
| `id` | Peer file | Existing unique configured peer identifier |
| `direction` | Peer file | Existing `inbound` or `outbound` direction |
| `transport` | Peer file | `tls` selects direct TLS; existing `tcp` and `sctp` retain their behavior |
| `origin_host` | Peer file | Expected Diameter identity and exact DNS SAN reference identity |
| `origin_realm` | Peer file | Existing Diameter admission identity |
| `address` / `local_address` | Peer file | Existing literal IP endpoint configuration |
| `port` | Peer file | Outbound TLS uses the direct-TLS port 5658; inbound does not set a peer port |

A TLS peer is linked to the shared node TLS configuration. It does not own
certificate contents, private keys, or an individual trust store.

### Node TLS configuration

| Field | Source | Rules |
| --- | --- | --- |
| Local Origin-Host | Bootstrap | Existing node identity; local certificate must have its exact DNS SAN, case-insensitively |
| `tls_certificate_file` | Bootstrap | Path to the node certificate/chain; contents remain on disk |
| `tls_private_key_file` | Bootstrap | Path to the matching private key; never logged or exported |
| `tls_trust_anchors_file` | Bootstrap | Shared trusted-CA bundle for peer chain validation |
| `tls_allow_tls12` | Bootstrap | Boolean, default `false`; `true` permits TLS 1.2 alongside preferred TLS 1.3 |

The three file references are required when TLS is configured. Initial
startup fails explicitly if the files are missing, malformed, unreadable,
inconsistent, or fail local certificate identity validation. On Windows,
reject TLS peer entries explicitly, retain valid plaintext entries, and
start no TLS listener or credential monitor.

No certificate/key/trust contents or cipher/group overrides are peer fields.
TLS versions are restricted to the
[configuration profile](contracts/tls-configuration.md#tls-profile); production
TLS 1.3 group preference remains OTP's backend-filtered default.

### Validated credential set

An in-memory, all-or-nothing snapshot of the active local certificate, key,
trust anchors, and file-content fingerprint.

**Invariants**

- The private key matches the active certificate.
- The certificate is currently valid and its DNS SAN matches the local
  Origin-Host exactly, ignoring case only.
- Trust anchors are parsed and usable for peer chain validation.
- A candidate replaces the current snapshot only after all validation and
  transport preparation succeeds.
- Candidate failure leaves the prior active snapshot and alarm identity
  unchanged.
- File paths, PEM contents, private-key data, and DER data are not included in
  events or exported runtime state.

### TLS session evidence

Ephemeral, validated evidence associated with one live Diameter peer:

| Field | Meaning |
| --- | --- |
| Peer reference | Existing Diameter transport/peer owner reference |
| Configured peer id | Existing configured peer identifier |
| Verified identity | DNS SAN used to bind certificate and Diameter identity |
| Protocol version | Actual negotiated TLS version |
| Cipher suite | Actual negotiated cipher suite |
| Key-exchange group | Actual TLS 1.3 `selected_group` or normalized TLS 1.2 `ecc`; missing evidence blocks admission |
| Credential generation | The validated generation used for this handshake, not necessarily the latest active generation |

This evidence is kept only for the lifetime of the peer association, and only
after its source and values are validated. The leaf certificate, private key,
and raw TLS socket are not retained by the registry. Obtaining the fields
through public OTP interfaces is a blocking integration-spike gate.

Before admission, evidence moves from `pending certificate validation` to
`handshake complete` only after a supported handoff proves authentication,
owner, endpoints and negotiated fields. A verification callback alone does
not authorize that transition. If inbound identity selection is not yet
unique, retain only bounded candidate configured peer IDs whose identities
match the certificate SAN, not arbitrary certificate names or the certificate.
`capabilities_cb` must bind the ultimately selected peer and CER/CEA to the
same completed TLS evidence before `admitted`. Owner termination removes
pending and admitted evidence; simultaneous owners must not share it.

An established inbound owner's older credential generation remains valid
until that session ends. Rotation does not invalidate retained inbound
sessions, but new sessions cannot resume an older generation because F9
disables session reuse and tickets.

### Certificate-expiry condition

One node-local condition represents the active local certificate:

| Remaining validity | Severity |
| --- | --- |
| More than 30 days | Clear |
| 30 days or less, but more than 7 days | Warning |
| 7 days or less, but not expired | Major |
| Expired | Critical |

The condition is associated with the node's configured Origin-Host. Valid
replacement clears the old certificate condition only after the new
credential set becomes active.
Immediately evaluate replacement expiry after clearing the prior condition;
a near-expiry replacement may raise a new condition. Evaluate the active
certificate's dates at least every 60 seconds, not an unactivated file.

### Credential reload attempt

Transient state for each detected file-content change:

`observed change -> candidate loaded -> candidate validated -> transport
replacement prepared -> candidate activated`

Any validation or activation failure transitions to `rejected`; the active
credential set remains unchanged and a failure event is emitted. No durable
reload history is added by F9.

Timing and serialization are defined in the
[reload contract](contracts/certificate-reload.md#timing-and-serialization).
F9 owns only credential-content monitoring; F10's future config manager
will coordinate the same operation as a warm change rather than adding a
second configuration owner.

## Relationships

- A TLS peer references the single node TLS configuration and has one live
  TLS session evidence record while connected.
- A TLS session is admitted only when the certificate SAN, configured peer
  Origin-Host, and CER Origin-Host all match.
- The node TLS configuration owns one active validated credential set.
- The active node certificate owns one expiry condition; trust-anchor
  certificates do not create F9 expiry alarms.

## Validation boundaries

- Configuration validation checks transport/platform/port rules and required
  bootstrap file references.
- OTP SSL validates the certificate chain and validity at handshake.
- F9 identity validation checks exact DNS SAN matching for remote and local
  certificates and binds the remote identity to CER Origin-Host.
- F9 does not perform CRL or OCSP revocation checks.
- Application payloads and subscriber identifiers are outside this model.

## Platform qualification

A separately reviewed platform upgrade may supply the required evidence
interface, but does not change this model or make pending certificate evidence
admissible. Every required field, owner lifetime and completed-handshake
transition must be proven on the approved exact build. No candidate is
selected; OTP 29.1.2 remains the baseline.

Qualification records belong in the design/validation evidence, not in new
application persistence or peer configuration. No runtime version switching
or opaque SSL socket storage is added. See the
[qualification plan](plan.md#platform-qualification-and-adoption).

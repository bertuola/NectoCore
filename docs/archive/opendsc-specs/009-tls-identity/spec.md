# Feature Specification: TLS over TCP with Identity Validation

**Feature Branch**: `009-tls-identity`

**Created**: 2026-11-10

**Status**: Planned; ready for task generation

**Input**: User description: "Start deploying F9 starting with initial questionnaire." F9 provides optional per-peer TLS over TCP with mutual certificate authentication, certificate-to-Diameter-identity validation, and certificate rotation. Questionnaire decisions: TLS is selected per peer while plaintext peers remain supported; node-level certificate/key references and a shared trust-anchor bundle are configured centrally; certificate identity requires an exact case-insensitive DNS subjectAltName match, with no Common Name fallback.

## Clarifications

### Session 2026-11-10

- Q: After the node reloads its certificate, what should happen to TLS
  connections that are already established? → A: Use the replacement for new
  handshakes, gracefully reconnect outbound peers, and leave established
  inbound sessions up until the remote peer reconnects. (Recommended default
  adopted while the user was unavailable.)
- Q: May F9 require a separately reviewed platform upgrade if the current
  platform cannot provide the authenticated TLS information it needs? → A:
  Yes. Permit a separately reviewed upgrade if necessary; existing version
  pins remain unchanged until that upgrade is approved, and implementation
  remains blocked until the required integration tests pass.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Secure a configured peer connection (Priority: P1)

An operator selects TLS for an inbound or outbound TCP peer. The node establishes
TLS before Diameter capabilities exchange, authenticates the remote certificate,
and then runs the existing Diameter peer lifecycle. Peers left configured for
plaintext TCP continue to connect as before.

**Why this priority**: Confidentiality and peer authentication are the primary
value of F9, while preserving existing peer behavior allows operators to adopt
TLS incrementally.

**Independent Test**: Connect one inbound and one outbound TLS peer alongside a
plaintext peer. Confirm mutual certificate authentication succeeds and all three
complete their expected Diameter lifecycle.

**Acceptance Scenarios**:

1. **Given** a TLS-configured peer with trusted certificates and matching
   identities, **When** the TCP connection starts, **Then** TLS is established
   before CER/CEA on the direct-TLS port 5658 and the normal Diameter peer
   lifecycle proceeds.
2. **Given** an otherwise valid plaintext-configured peer, **When** it connects,
   **Then** it continues to use plaintext TCP without being affected by TLS
   configuration.
3. **Given** a peer using TLS, **When** its certificate is untrusted, expired,
   or lacks a matching DNS subjectAltName, **Then** the connection is rejected
   before application traffic is accepted and a privacy-safe diagnostic event
   is recorded.
4. **Given** a peer that does not support the preferred key-exchange group,
   **When** another mutually supported secure group is available, **Then** TLS
   negotiates that group and reports the actual negotiated group.

### User Story 2 - Reject a peer with a mismatched Diameter identity (Priority: P1)

An operator can rely on the configured peer identity being bound to the
authenticated certificate and to the Origin-Host claimed during capabilities
exchange.

**Why this priority**: Encryption without binding the connection to the expected
Diameter peer does not provide the intended peer authentication.

**Independent Test**: Attempt connections with a certificate DNS subjectAltName
that does not match the configured peer identity, and with a CER Origin-Host
that does not match; both attempts must be rejected.

**Acceptance Scenarios**:

1. **Given** a trusted certificate whose DNS subjectAltName matches the
   configured Diameter identity, **When** the peer presents the same
   Origin-Host in CER, **Then** the connection is admitted.
2. **Given** a certificate with only a matching Common Name and no matching DNS
   subjectAltName, **When** the TLS handshake is evaluated, **Then** the
   connection is rejected.
3. **Given** a valid authenticated TLS connection, **When** CER contains a
   different Origin-Host, **Then** the capabilities exchange is rejected and
   the connection is not admitted.

### User Story 3 - Rotate certificates without stopping the node (Priority: P2)

An operator replaces the node's certificate, key, or trust-anchor files while
the node remains running. The node detects and validates the replacement,
activates it without a restart, and tracks the expiry condition of its own
active certificate.

**Why this priority**: Certificate rotation is necessary for routine operations
and to respond to expiry without an avoidable node-wide outage.

**Independent Test**: Replace a valid certificate/key pair while the node is
running, confirm new TLS connections use the replacement, and confirm the
certificate-reloaded event and applicable alarm transition.

**Acceptance Scenarios**:

1. **Given** valid replacement credential files, **When** the node detects
   their contents have changed, **Then** it activates them without a node
   restart and records a certificate-reloaded event; future inbound handshakes
   use the replacement, outbound TLS peers reconnect gracefully, and
   established inbound sessions remain until the remote peer reconnects.
2. **Given** invalid replacement credentials, **When** the node detects the
   change, **Then** the active valid credentials remain in use, the failure is
   visible, and the node does not report a successful reload.
3. **Given** the active local certificate reaches its expiry thresholds,
   **When** expiry is evaluated, **Then** the alarm severity is warning at
   30 days remaining, major at 7 days remaining, and critical when expired;
   successful replacement clears the alarm.

## Edge Cases

- A certificate is trusted but has no matching DNS subjectAltName, or only a
  matching Common Name.
- The certificate identity matches but the CER Origin-Host differs.
- The peer presents an expired certificate, an untrusted chain, or no client
  certificate when mutual authentication is required.
- A certificate/key file is missing, malformed, unreadable, mismatched, or
  replaced while a reload is underway.
- A TLS handshake fails before Diameter capabilities exchange; no application
  request may be processed on that connection.
- A TLS 1.2 or TLS 1.3 peer does not support the preferred key-exchange group.
- Certificate expiry crosses multiple severity thresholds between checks.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Operators MUST be able to select TLS independently for each TCP
  peer; peers not selected for TLS MUST retain existing plaintext behavior.
- **FR-002**: TLS MUST be established at connection start, before Diameter
  capabilities exchange on port 5658, without in-band security negotiation,
  consistent with RFC 6733 section 2.1. F9 MUST NOT fall back to plaintext on
  port 3868.
- **FR-003**: TLS peers MUST mutually authenticate certificates against the
  configured trust anchors. Connections with missing, untrusted, or expired
  certificates MUST be rejected.
- **FR-004**: A remote certificate MUST contain a DNS subjectAltName that
  matches the configured Diameter peer identity case-insensitively. Common
  Name fallback MUST NOT be accepted, consistent with RFC 9525.
- **FR-005**: The remote Origin-Host in CER MUST match the authenticated
  configured Diameter peer identity; a mismatch MUST reject the peer.
- **FR-006**: TLS 1.3 MUST be supported and preferred. TLS 1.2 MAY be supported
  as a non-default compatibility version; no earlier version may be
  negotiated. Configuration MUST follow current secure-use recommendations in
  RFC 9325 as updated by RFC 9852 and RFC 10015.
- **FR-007**: Operators MUST be able to replace node certificate/key material
  while the node is running. The node MUST detect changed certificate, key, or
  trust-anchor file contents and reload them automatically. Invalid
  replacement material MUST NOT displace active valid credentials, and success
  MUST be reported only after replacement credentials are validated and
  active. Future handshakes MUST use the replacement; outbound TLS peers MUST
  reconnect gracefully, while established inbound sessions remain until the
  remote peer reconnects.
- **FR-008**: The node MUST report certificate expiry for its own active
  certificates as warning at 30 days remaining, major at 7 days remaining,
  and critical when expired. Successful replacement MUST clear the prior
  certificate's alarm.
- **FR-009**: TLS lifecycle events MUST include full peer context when a peer
  is involved and MUST NOT include private key material, subscriber data, or
  application payloads.
- **FR-010**: The existing Diameter peer lifecycle and relay behavior MUST
  remain unchanged for TLS connections after successful authentication.
- **FR-011**: TLS behavior MUST be verified with local synthetic/loopback
  Diameter peers and the regression result MUST be recorded. External
  interoperability is optional evidence, not an acceptance gate.
- **FR-012**: When a peer does not support the preferred key-exchange group,
  TLS MUST negotiate another mutually supported secure group when available;
  the TLS-established event MUST identify the negotiated group.
- **FR-013**: The node's active certificate MUST contain a DNS subjectAltName
  matching the configured local Origin-Host, case-insensitively and without
  wildcard or Common Name fallback. Invalid local identity MUST prevent the
  certificate from becoming active.
- **FR-014**: TLS-configured peers MUST be supported only on Linux, the only
  supported deployment target. The existing design rejects Windows TLS
  configuration explicitly without disrupting valid plaintext entries;
  this is a defensive compatibility contract, not Windows deployment support.
  Windows acceptance is not required by the
  [platform policy](../../docs/installation.md#supported-platform-policy).

### Configuration

- The operator MUST be able to configure a node-level certificate and private
  key by protected references, plus a shared bundle of trusted peer
  certificates.
- TLS selection is per peer; certificate contents and private key material
  MUST NOT be embedded in peer configuration or included in configuration
  exports.
- Bootstrap and peer configuration continue to be loaded at startup. Only
  certificate, private-key, and trust-anchor file contents are monitored for
  automatic reload; runtime peer/configuration changes remain out of scope.

### Events and Alarms

- Required event names are `diameter.tls.handshake_failed`,
  `diameter.tls.identity_mismatch`, `diameter.tls.established`, and
  `diameter.tls.certificate_reloaded`.
- Handshake-failure events MUST contain a bounded, privacy-safe reason and
  full peer context. Identity-mismatch events MUST identify the failed
  comparison without logging certificate contents or application data.
- TLS-established events MUST include the negotiated protocol version, cipher
  suite, and key-exchange group, with full peer context.
- Certificate-reloaded events MUST distinguish successful activation from
  failure; they MUST NOT claim activation when validation fails.
- The `tls_certificate_expiring` alarm MUST represent the node's own active
  certificate expiry condition, with warning at 30 days, major at 7 days,
  critical when expired, and clear after valid replacement.

### Security and Privacy Considerations

- Private keys and secret contents MUST never appear in logs, exported
  configuration, captures, or repository files.
- TLS failures and certificate metadata MUST be logged only through the
  project's bounded event definitions; subscriber identifiers and Diameter
  application payloads MUST not be included.
- TLS authenticates transport peers and protects transport confidentiality; it
  does not add application authorization, message screening, or overload
  protection.
- F9 validates certificate chains against the configured trust anchors and
  certificate validity periods; online CRL/OCSP revocation checking is out of
  scope. Operators must remove compromised issuers from the trust bundle and
  rotate affected credentials.

### Key Entities

- **Configured peer**: A Diameter peer with connection direction, expected
  Origin-Host identity, and a per-peer choice of TLS or plaintext TCP.
- **Peer certificate**: A presented certificate chain whose trust, validity,
  and DNS subjectAltName bind it to the configured Diameter identity.
- **Node certificate**: The node's active certificate and associated private
  key, with a tracked validity period and replaceable credentials.
- **Trust-anchor bundle**: Operator-provided certificate authorities used to
  validate peer certificates.
- **Certificate-expiry alarm**: The active alarm state associated with the
  node's certificate validity thresholds.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Every configured TLS peer that presents a trusted, valid
  certificate with the matching DNS subjectAltName and CER Origin-Host can
  complete the existing Diameter peer lifecycle.
- **SC-002**: 100% of test connections with an untrusted, expired, missing, or
  identity-mismatched certificate are rejected before application traffic is
  accepted.
- **SC-003**: Existing plaintext TCP peers continue to connect and complete
  their current acceptance scenarios unchanged.
- **SC-004**: Valid certificate replacement is detected and takes effect
  without restarting the node; outbound TLS peers reconnect gracefully,
  inbound handshakes use the replacement certificate, established inbound
  sessions remain until remote reconnect, and invalid replacement leaves
  active valid credentials unchanged.
- **SC-005**: The certificate alarm reports the specified three severity
  thresholds and clears after successful replacement.
- **SC-006**: Local synthetic Diameter peers complete the TLS behavior
  scenarios, with outcomes and regression evidence recorded before F9
  acceptance. Optional external results are recorded separately.
- **SC-007**: Required TLS events contain their defined peer/security fields
  while containing no private keys, subscriber identifiers, or application
  payloads.
- **SC-008**: A peer lacking the preferred key-exchange group negotiates a
  mutually supported secure group when available, and the event records the
  negotiated group.
- **SC-009**: On Linux, a local certificate whose DNS subjectAltName does not
  match the node's configured Origin-Host is rejected on startup and reload.
  Windows TLS rejection without disrupting plaintext peers remains optional
  compatibility validation, not deployment acceptance.

## Assumptions

- F1 TCP peer lifecycle and admission are the base behavior; F9 does not alter
  peer direction, routing, or application handling.
- TLS is optional per peer so operators can migrate incrementally.
- Direct TLS uses port 5658 and never falls back to plaintext TCP.
- F9 TLS is enabled on Linux, where the certificate-expiry alarm is available;
  the Windows design retains plaintext compatibility but rejects TLS
  configuration without a deployment support commitment.
- The node certificate/key references and peer trust anchors are configured
  centrally in bootstrap settings; operators secure the referenced files.
- Credential rotation is initiated by replacing those files; the node detects
  the change automatically and exposes no remote management endpoint for it.
- The node's own certificate identity is checked against its configured
  Origin-Host before use.
- The node initiates reconnection after rotation for outbound TLS peers; inbound
  peers continue their existing sessions until they reconnect.
- F9 does not check certificate revocation status through CRLs or OCSP; trust
  anchor and credential rotation are the operator controls for compromised
  certificates.
- Existing TLS recommendations and certificate identity rules are those of
  RFC 9325, RFC 9852, RFC 10015, and RFC 9525; RFC 6733 section 2.1 defines
  when TLS begins.
- DTLS over SCTP, TLS over SCTP, runtime peer changes, application
  authorization, and management endpoints are out of scope.
- Independent interoperability is a release gate; absence of an available
  lab does not count as a successful verification.
- If the current pinned platform cannot provide the required authenticated
  TLS information through supported interfaces, F9 MAY require a separately
  reviewed platform upgrade. Exact version pins MUST remain unchanged until
  the upgrade is approved. Peer identity binding, actual negotiated metadata,
  graceful lifecycle, security and privacy requirements MUST NOT be weakened;
  implementation remains blocked until the upgrade is approved and the
  required integration tests pass.

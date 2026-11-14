# ADR-0010: F9 TLS integration stop gate

## Status

Blocked at T004 (reviewed 2026-11-14). This decision records a failed
implementation gate and a required handoff contract, not approval of a
specific TLS integration or acceptance of F9.

## Context

F9 requires mutual TLS before Diameter CER/CEA on TCP 5658 (RFC 6733
section 2.1), exact DNS SAN/configured/exchanged identity binding, real
negotiated TLS metadata, and safe credential rotation. OTP Diameter must
retain ownership of framing, peer FSMs, capabilities exchange, and shutdown.
Public SSL APIs need the SSL socket; the capabilities callback does not
receive one.

The test-only spike on OTP 29.1.2 and rebar3 3.28.0 successfully negotiates
mutual TLS 1.3 through stock `diameter_tcp` with `{ssl_options, true}` and
then completes CER/CEA. Missing, expired, future, untrusted, mismatched-key,
and plaintext clients cannot reach capabilities admission. The synthetic
client reports its actual cipher and `secp256r1` group through
`ssl:connection_information/2`.

However, the documented `diameter:service_info/2` transport/connection info
does not expose the required certificate/session evidence or usable
endpoints on this pinned implementation, either during the capabilities
callback or after establishment. Knowing the callback pid and the test
client's SSL socket is not an authenticated association to the server's
exact peer owner. The passing `public_metadata_boundary` characterization
asserts this limitation; it is not a feature-gate pass. T004 remains
incomplete: neither a supported public handoff nor an approved, exact
published OTP upgrade candidate has been demonstrated.

## Decision

Stop before production TLS changes. Preserve the existing plaintext
behavior and toolchain pins. Keep the safe fixture helper and repeatable
stock-OTP spike as evidence. T001-T002 are complete; the remaining
integration tasks, all user stories, and acceptance remain open.

Do not obtain evidence through private OTP process state, undocumented
peer accessors, tracing, opaque-socket reconstruction, forked framing, or
fabricated metadata. Do not use global service shutdown or overlapping
connections to bypass the separate rotation gate.

A supported pre-admission evidence hook, or an explicitly revised and
demonstrated public transport integration, is the proposed resolution. It
must preserve OTP Diameter ownership of framing, the peer FSM, CER/CEA and
shutdown, while making a completed TLS session's evidence available before
serialized Diameter admission. The handoff must unambiguously bind all of
the following to the exact Diameter connection/owner, without private state,
tracing, undocumented accessors, or reconstructed opaque sockets:

- completed mutual authentication (not merely a `valid_peer` verification
  callback), the authenticated leaf certificate, and usable local and remote
  endpoints;
- the actual negotiated protocol, cipher suite, and key-exchange group from
  that same session; missing fields cannot be replaced with defaults or
  `unknown`;
- a connection/session identity that prevents evidence from being stale,
  replayed, or associated with another simultaneous peer owner.

The proposed admission rule is exact identity agreement: the leaf
certificate's DNS subjectAltName must equal the configured Diameter identity
case-insensitively; reject CN-only identities and wildcard SANs. Inbound CER
Origin-Host and outbound CEA Origin-Host must each equal that same configured
identity. SNI is not client identity evidence, and no peer becomes admitted
or routing-eligible until the completed-session evidence and the applicable
identity checks are bound to its exact owner.

T004 is not passed by documenting this contract alone. A concrete,
documented public interface must be demonstrated on the current pin or an
identified, separately reviewed exact upgrade candidate. Preserve the
recorded no-newer-published-OTP-29 result; an OpenSSL-only capability change,
reporting-only fix, undocumented hook, or absence-characterization test does
not unblock the gate. After the interface is demonstrated, the blocking
spikes must positively prove simultaneous-owner binding, rejection of wrong
SAN/CER/CEA identities before admission, and targeted credential/trust
rotation with the required lifecycle and compensation behavior. Production
TLS/story work remains stopped until the T004-T009 interface and integration
gates pass, contract reconciliation (T010) is complete, and startup/dependency
checks (T011) pass.

F9 is Linux-only. For a TLS-configured peer, direct TLS starts before CER/CEA
on TCP 5658 and has no plaintext fallback; TLS failure must not downgrade to
plaintext. Existing plaintext-only peer configurations remain supported.
Independent F7 interoperability and complete repository acceptance are
separate F9 acceptance gates: implementation or local spike evidence does
not satisfy them. F9 cannot be accepted until positive independent F7
interoperability evidence and the required repository acceptance evidence
are recorded, in addition to the owner, identity-rejection, and rotation
evidence above.

## Consequences

F9 cannot be deployed from this checkpoint. The selected architecture
remains proposed; no relaxation of the authentication or observability
requirements is approved. A toolchain/API change requires a separate
reviewed decision, not an unpinned local patch.

The Windows mixed-configuration policy, TLS resumption after trust/key
rotation, bounded monitoring/retry policy, and replacement-expiry alarm
wording were unresolved at the spike checkpoint. The subsequent
[planning revision](https://github.com/bertuola/OpenDSC/blob/main/specs/009-tls-identity/research.md#replanning-decisions-2026-11-10)
defines those policies, TLS 1.2 opt-in and OTP default-group handling.
The current OpenSSL 3.0.13 runtime has no hybrid group; hybrid-capable
interoperability remains an explicit evidence prerequisite.
Independent interoperability, full coverage, dependency auditing, and
repository acceptance have not passed.

The revised certificate-verification design does not demonstrate TLS
Finished completion, negotiated metadata or exact owner association.
This ADR remains blocked: no public-interface exception, toolchain change
or production integration is approved by replanning.

The subsequent accepted clarification permits a separately reviewed platform
upgrade if necessary, but approves no specific upgrade or pin change. The
[upgrade assessment](https://github.com/bertuola/OpenDSC/blob/main/specs/009-tls-identity/research.md#reviewed-platform-upgrade-assessment-2026-11-10)
found no published OTP 29 release newer than the 29.1.2 baseline. The
[qualification plan](https://github.com/bertuola/OpenDSC/blob/main/specs/009-tls-identity/plan.md#platform-qualification-and-adoption)
now defines isolated candidate review, positive evidence/lifecycle tests and
adoption gates. Upgrading crypto capability alone does not establish the
missing Diameter handoff; STOP remains in force.

See the
[F9 verification checkpoint](https://github.com/bertuola/OpenDSC/blob/main/specs/009-tls-identity/quickstart.md)
and
[research results](https://github.com/bertuola/OpenDSC/blob/main/specs/009-tls-identity/research.md)
for exact commands and observed API boundaries.

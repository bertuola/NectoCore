# Implementation Plan: TLS over TCP with Identity Validation

**Spec Kit branch**: `009-tls-identity` | **Git branch**: `main`
**Date**: `2026-11-10` | **Spec**: [spec.md](spec.md)

## Summary

Add optional, per-peer mutual TLS over TCP while preserving plaintext TCP and
the OTP Diameter peer state machine. Use OTP's `diameter_tcp` direct-TLS mode
before CER/CEA on port 5658, bind certificate identities to configured and
exchanged Diameter identities, and automatically validate/activate replaced
credential files without restarting the node. TLS is Linux-only in F9 so
certificate expiry uses the existing alarm manager. Before implementation, a
pinned-OTP integration spike must prove that public OTP interfaces can provide
certificate and negotiated-session evidence and safely rotate TLS transports;
no private OTP state or Diameter framing changes are permitted.

**Implementation gate, 2026-11-10: BLOCKED.** The pinned-runtime spike proves
stock mutual direct TLS and CER/CEA but not the required public
certificate/session-to-owner association or adapter endpoint observation.
The original seven passing characterization tests reproduce this limitation;
they do not constitute a passed integration gate. T001-T003 are now verified
complete, with T003 limited to the eleven-test fixture/profile extension
recorded in [quickstart.md](quickstart.md#t003-test-only-fixture-implementation-2026-11-10).
In the regenerated task list, T004-T009 form the blocked supported-interface,
review and positive-spike chain; T003 is safe test-only fixture/profile work,
not integration approval. The recorded STOP remains in force. See the
[spike results](research.md#pinned-runtime-spike-results-2026-11-10)
and [ADR-0010](../../docs/adr/0010-f9-tls-identity.md).
The design below remains proposed, not a demonstrated production integration.

### Planning revision: explicit TLS profile, 2026-11-10

This revision incorporates the operator's new planning input without changing
the toolchain, enabling production TLS, or approving an undocumented adapter.
Support TLS 1.3 and explicit TLS 1.2 compatibility only, use RFC 9325 with its
updates, enforce RFC 9525 DNS SAN identity, retain OTP's available default
TLS 1.3 group preference, and verify classical fallback independently.
Certificate verification and negotiated-session observation are separate
obligations: a `verify_fun` can validate a certificate but does not itself
prove handshake completion or supply a session handle.

The local OTP 29.1.2 build uses OpenSSL 3.0.13. Its effective
`ssl:groups(default)` starts with `x25519` and contains no `x25519mlkem768`.
OTP 29 prefers that hybrid when the cryptographic backend supports it;
ML-KEM requires a capable backend, documented as OpenSSL 3.5. Do not force a
classical group or report hybrid coverage from this runtime. A hybrid-capable
lab environment with the approved exact OTP pin is required for that evidence;
changing or rebuilding a shared runtime is not authorized by this plan.

### Reviewed platform-change path

The accepted clarification permits a separately reviewed platform upgrade
when necessary; it does not approve any particular release, installation,
pin change or unsupported interface. The
[upgrade assessment](research.md#reviewed-platform-upgrade-assessment-2026-11-10)
found no published OTP 29 release newer than 29.1.2 in the official release
and tag indexes on 2026-11-10. No upgraded candidate is selected.

Keep the current baseline until a specific candidate has a documented public
interface capable of the complete pre-admission evidence handoff. Review its
exact OTP/SSL/Diameter and crypto-backend versions separately. An OpenSSL
upgrade that enables hybrid groups is not evidence that the Diameter API
gap is fixed. Unreleased branches and local transport patches are not
approved substitutes.

## Technical Context

**Language/Version**: Erlang/OTP 29.1.2; rebar3 3.28.0.

**Upgrade candidate**: None evidenced. The approved baseline remains exact;
the clarification authorizes a reviewed upgrade path, not unpinned `latest`.

**Primary Dependencies**: Existing OTP `diameter_tcp`, `ssl`, and
`public_key` applications; no third-party dependency. OTP's `ssl` application
must be started before TLS transports are configured.

**Storage**: Filesystem references to one local certificate, private key, and
shared trust-anchor bundle; the runtime retains the last valid credential set
in memory. No certificate, key, session, or trust data is persisted by F9.

**Testing**: EUnit for configuration, certificate validation, identity
matching, reload decisions, event fields, and expiry transitions; Common Test
with synthetic loopback Diameter peers for direct TLS, mutual authentication,
reload, and plaintext regression. External Diameter interoperability is
optional evidence, not a release acceptance gate. Run coverage with EUnit and Common Test in the same
`REBAR_BASE_DIR`, preserving the 80% handwritten-core threshold.

**Target Platform**: Linux-only deployment and acceptance. The legacy Windows
compatibility path rejects TLS peer entries explicitly and retains valid
plaintext compatibility, including mixed files; Windows is not a target or
acceptance platform.
See the [platform policy](../../docs/installation.md#supported-platform-policy).

**Project Type**: Single Erlang/OTP application.

**Performance Goals**: None; project constitution declares performance is not
a goal.

**Constraints**:

- OTP Diameter owns peer FSMs, CER/DWR/DPR, framing, and per-attempt timers.
- Direct TLS is selected with `diameter_tcp`'s `{ssl_options, true}` and starts
  before Diameter capabilities exchange. Its TLS options are supplied through
  the transport options accepted by OTP SSL; a list-valued `ssl_options`
  selects in-band TLS and is not used.
- RFC 6733 section 2.1 requires direct-TLS Diameter connections on TCP port
  5658. There is no plaintext fallback.
- TLS 1.3 is preferred; TLS 1.2 is a compatibility version only. No TLS
  version below 1.2 or obsolete TLS 1.2 key exchange may be enabled.
  Bootstrap `tls_allow_tls12` defaults to `false`; explicitly enabling it
  permits both versions, not TLS 1.2 alone. This implements the requested
  two-version capability while preserving FR-006's non-default compatibility
  rule. The exact profile is in
  [the configuration contract](contracts/tls-configuration.md#tls-profile).
- Rotation changes only certificate/key/trust-anchor file contents. Peer and
  bootstrap configuration remain startup-only; invalid candidate material
  leaves the last valid active set unchanged.
- Never inspect private OTP process state, fork `diameter_tcp`, or reimplement
  Diameter framing.
- F9 does not perform CRL or OCSP revocation checks; this residual risk and the
  operator response are recorded in the spec and threat-model update.

**Scale/Scope**: One node certificate/key pair and one shared trust-anchor
bundle; TLS on configured TCP peers only. TLS/SCTP, DTLS, peer-level trust
stores, runtime peer changes, application authorization, and remote management
are out of scope.

## Constitution Check

- **I, standards traceability**: Pass. Direct TLS/port behavior cites RFC 6733
  section 2.1; modern TLS profile cites RFC 9325, RFC 9852, and RFC 10015;
  DNS SAN identity follows RFC 9525. The OTP integration questions below
  remain explicit gates, not assumptions.
- **II, OTP Diameter ownership**: Pass by design. Use `diameter_tcp` direct
  TLS; do not replace Diameter peer FSMs, message framing, or transport
  lifecycle.
- **III-IV, architecture and edge model**: Pass. Implementation remains in
  the Erlang core and preserves the existing authenticated peer admission and
  request path.
- **VII, configuration**: Pass with a narrow F9 exception: only referenced
  credential-file contents are monitored; bootstrap and peer configuration
  remain startup-only. Candidate credentials are validated as one set and
  become active only after successful preparation. F10's config manager,
  history, rollback, and runtime peer changes are not introduced.
- **VIII, structured logging**: Pass if every TLS log uses the existing
  allowlisted logger, carries common peer context where applicable, and
  bounds protocol reasons and negotiated metadata. No file paths, certificate
  contents, keys, or payloads are logged.
  TLS 1.3 `selected_group` and TLS 1.2's observed `ecc` value must be
  normalized from their actual session, never from configured preferences.
- **IX, alarms**: Pass on Linux through the existing alarm manager. The local
  certificate alarm has one stable certificate object and warning/major/
  critical thresholds from the spec. Windows TLS is rejected rather than
  silently omitting the alarm.
- **XI, tests and coverage**: Pass when malformed certificate/identity paths,
  reload rollback, alarm boundaries, inbound/outbound lifecycle, and plaintext
  regression are tested; the full required coverage gate remains mandatory.
- **XII, documentation**: Pass when the implementation updates configuration,
  event and alarm catalogues, threat model, README, CHANGELOG, and any
  significant-decision ADR alongside code.
- **XIII, refinement**: Pass. F9 increment, spec, checklist, plan, research,
  data model, contracts, and quickstart are present. The pre-implementation
  OTP integration spike is a stop gate.
- **XIV/XIX, runtime and governance**: Pass only with separate review of any
  specific platform change and exact pins. The baseline is OTP 29; adopting
  another major would also require a reviewed constitutional amendment.
  Permission to consider upgrades does not waive that requirement.
- **XV-XVI, security and privacy**: Pass subject to identity checks against
  exact DNS SANs, mandatory mutual certificate authentication, no CN or
  wildcard fallback, and privacy-safe event fields. CRL/OCSP checking remains
  an explicitly documented residual risk.
- **XVII, synthetic protocol verification**: Local synthetic-peer tests are
  the acceptance basis. Record external implementation/version/result only
  when optional interoperability is performed.
- **XVIII, lifecycle**: Pass only if outbound rotation uses bounded DPR/DPA
  reconnection and leaves established inbound sessions up. The public-API
  behavior must be demonstrated by the spike before implementation.

**Post-design gate**: No constitutional deviation is approved. The two
blocking OTP integration questions are implementation stop gates; if a public
OTP path cannot satisfy them, revise the design/spec before writing feature
code rather than using private OTP state or global service shutdown.

## Design and Risks

### Decisions

- Support both requested TLS versions, but enable TLS 1.2 only through the
  explicit bootstrap compatibility switch. Use available OTP TLS 1.3 suites
  plus ECDHE-RSA/ECDHE-ECDSA AEAD suites for TLS 1.2; reject an empty usable
  profile rather than allowing an invalid cipher list to fall back silently.
- Omit a production TLS 1.3 `supported_groups` override. Record the effective
  backend-filtered defaults and test hybrid-capable/default and
  classical-only independent peers. The existing P-256-restricted fixture
  profile is characterization evidence, not proof of default preference.
- Extend the existing peer transport enum with `tls`; leave `tcp` and `sctp`
  behavior unchanged. TLS peers use `diameter_tcp`, mutual certificate
  verification, the shared trust bundle, and direct TLS on port 5658.
- When TLS is configured, create listeners on port 5658 for the node's
  configured TCP listener addresses in addition to existing plaintext
  listeners. An outbound TLS peer also enables the node's TLS listeners.
- The expected remote identity is the configured peer `origin_host`. Require
  its exact, case-insensitive DNS SAN in the remote certificate and require
  CER `Origin-Host` to equal the configured identity. Validate the local
  certificate's exact DNS SAN against the node's configured `origin_host`.
- Keep TLS selection and trust material centralized as chosen in the
  questionnaire: peer entries select TLS but contain no certificate/key
  contents or per-peer trust anchors.
- Detect changes to the referenced credential files, read and validate the
  complete candidate set, and activate it atomically. Failed candidates keep
  the previous active set and emit a failure event. No remote management API
  is added.
- Keep certificate expiry as a local condition: warning at 30 days, major at
  7 days, critical when expired; successful activation of a valid replacement
  clears the prior certificate alarm.
  Evaluate the active certificate's validity at activation and every 60
  seconds through the existing alarm manager, including immediate
  re-evaluation after replacement.
- Keep the OTP service as the owner of transport state. A small TLS helper
  module may own pure certificate/path/identity validation and normalized TLS
  evidence; service lifecycle integration stays in the existing service and
  registry modules.

### Authentication and metadata handoff

Use OTP `ssl` options with `verify_peer` on both roles and
`fail_if_no_peer_cert=true` on listeners. Outbound SNI uses the configured
DiameterIdentity, not the literal routing IP. `customize_hostname_check` or
`verify_fun` must enforce the explicit DNS-SAN-only rule: exact matching
ignoring case, no wildcard and no CN fallback. The generic `https` matcher is
not sufficient because it permits wildcard matching. Certificate-validation
callbacks must fail chain/validity errors and must not convert all validation
events into success.

Inbound SNI names the local server; it does not authenticate the remote peer.
If multiple configured inbound identities share an endpoint, certificate
validation may identify matching configured peer IDs, not select an arbitrary
identity or trust CER as its own reference. The existing serialized admission
checks select the peer from source/direction/realm and exchanged identity;
that selection must also match its certificate. Apply the equivalent binding
to outbound CEA in `capabilities_cb`.

The spike must prove that any callback user state is associated with the exact
live Diameter owner, including simultaneous inbound accepts. Pending
certificate evidence is not admissible until TLS authentication is complete
and actual endpoints/protocol/cipher/group are associated with that owner.
Read TLS 1.3 `selected_group`, or TLS 1.2 `ecc`, through public
`ssl:connection_information/2` on a legitimately obtained session handle.
An absent field is a failed evidence gate, not permission to log a configured
group, `unknown`, or data from another connection.

### Credential lifecycle before and after F10

F9 monitors only the three bootstrap-referenced credential files; it does not
introduce the future config manager or reload peer/bootstrap configuration.
The [reload contract](contracts/certificate-reload.md) fixes monitoring,
stability, retry, activation and compensation bounds. Disable TLS 1.2 session
reuse and TLS 1.3 tickets in F9 so a new connection revalidates the current
credentials and trust bundle. Existing accepted inbound sessions remain up.
When F10 exists, integrate this operation as a warm, compensated change
through its config manager; do not build a parallel manager now.

On Windows, reject each TLS peer entry with an explicit unsupported-platform
diagnostic and retain valid plaintext entries, including mixed files. This
resolves the prior mixed-configuration question using the constitution's
pre-F10 skip-and-log rule. No TLS listener or credential monitor is started
on Windows. This decision supersedes the earlier whole-startup wording;
node-wide bootstrap errors remain explicit on supported TLS configurations.

### Mandatory integration spike

Keep OTP 29.1.2's failed evidence as the baseline. Before implementing F9,
the following must pass on the approved exact build. A different candidate
requires the separate qualification review below; do not silently rerun it
under a different runtime or mix its build/coverage artifacts with the baseline.

1. Establish direct TLS with the existing `opendsc_transport`/socket adapter
   and confirm endpoint observation, mutual verification, CER/CEA, and the
   single-connection-per-peer invariant remain correct.
   Exercise default TLS 1.3 and explicitly opted-in TLS 1.2, plus rejection
   of earlier versions. Generate private test CA/certificates at suite start.
   Keep temporary files protected and clean them at suite teardown; do not
   place raw private material in logged Common Test configuration.
2. At the capabilities callback, retrieve the authenticated peer certificate
   and the negotiated TLS version, cipher suite, and key-exchange group through
   public OTP interfaces. Bind the certificate DNS SAN to the configured
   peer and CER identity. Prove an identity mismatch is rejected before any
   application request can be accepted.
   Cover SAN-only success, CN-only/wildcard/wrong-SAN rejection, and wrong
   CER/CEA after a valid TLS handshake. Do not equate `valid_peer` with a
   finished TLS handshake.
3. Replace only a TLS transport without stopping the Diameter service. Prove
   outbound peers complete bounded DPR/DPA teardown before reconnecting,
   established inbound sessions stay up, the new listener/transport uses the
   candidate credentials, and rollback succeeds if replacement fails.

The documented OTP APIs establish how `diameter_tcp` selects direct TLS and
how `ssl` reports connection information when given an SSL socket. They do
not, by themselves, establish that the current Diameter transport adapter
can safely obtain all required metadata or perform per-transport graceful
rotation. If any spike item fails, stop and revise the design/spec. Do not use
`sys:get_state`, private Diameter modules, unsafe overlapping connections, or
a service-wide stop as a substitute.

### Platform qualification and adoption

First identify a published candidate and cite its documented public interface,
including callback ordering and owner/session association. A reporting-only
socket-info fix or the existence of `selected_group` is insufficient.

Obtain separate review of the exact candidate and qualification worktree
before installation, rebuild or proposed pin changes there. Keep the active
checkout and shared runtime unchanged. Use a distinct resolved
`REBAR_BASE_DIR` for that exact build; never reuse baseline coverage or PLTs
across OTP versions.

The qualification evidence must prove completed mutual authentication,
actual certificate/endpoints/protocol/cipher/group, concurrent-owner isolation
and CER/CEA rejection before application traffic. It must also prove the
unchanged targeted rotation, compensation, inbound preservation and shared
DPA deadlines on that build. Record backend/default-group capability
separately from actual session metadata.

Adoption requires the separately reviewed platform change, exact pin/tooling
updates where applicable, the repository's complete baseline acceptance
sequence, and the passing F9 integration gates. Later F9 implementation still
requires its own full acceptance using local synthetic peers and repository
checks; independent interoperability is optional. A failed candidate stays
rejected; it does not authorize weaker evidence or hidden fallbacks. No
candidate installation, platform-change review or upgrade qualification has
been performed by this planning pass.

### Risks and open acceptance gates

- **OTP metadata access (blocking)**: the callback does not currently have a
  proven public path to the leaf certificate and negotiated TLS information.
  This blocks identity binding and required event fields until the spike
  demonstrates a safe adapter.
- **Upgrade availability (blocking)**: no post-29.1.2 published OTP 29
  candidate was evidenced. Reassess when a concrete supported interface or
  release is available; repeated unchanged characterization runs do not
  constitute progress through this gate.
- **Transport replacement (blocking)**: the existing service shutdown stops
  the whole Diameter service and removes every transport. The per-peer public
  removal/addition path and DPA behavior are unproven; do not implement reload
  until the spike passes.
- **Listener replacement**: certificate options are consumed when an SSL
  listener is created. Rebinding port 5658 must preserve already accepted
  inbound sessions and recover cleanly on bind or credential failure.
- **Interoperability**: TLS 1.2 compatibility, TLS 1.3 group negotiation,
  mutual authentication, and direct-TLS port behavior need an independent
  Diameter implementation; F7 lab availability is not evidence of a pass.
- **Revocation**: CRL/OCSP is excluded from F9. Operators must remove a
  compromised issuer from the shared bundle and rotate credentials; review
  this residual risk in the threat model.
- **Platform**: the existing alarm supervisor is Linux-only. TLS startup is
  rejected per TLS peer entry on Windows until alarm support is portable;
  unrelated plaintext entries remain usable.
- **Hybrid-capable backend**: the current OpenSSL 3.0.13 build cannot prove
  hybrid preference/fallback. Keep backend-filtered defaults and record this
  unavailable coverage; do not silently install another runtime.

## Project Structure

| Area | Existing paths to extend | Planned F9 additions |
| --- | --- | --- |
| Startup/peer config | `src/opendsc_config.erl` | TLS transport enum, TLS bootstrap paths, platform and listener validation |
| Diameter service | `src/diameter/opendsc_service.erl`, `src/diameter/opendsc_diameter_cb.erl` | TLS listeners/transports, credential reload coordination, pre-admission certificate binding |
| Transport | `src/transport/opendsc_transport.erl`, `src/transport/opendsc_socket.erl` | `src/transport/opendsc_tls.erl` for certificate identity/credential validation, only if the spike proves public-API integration |
| Peer context | `src/peer/opendsc_registry.erl` | Store only validated, allowlisted TLS evidence alongside existing connection context |
| Events and alarms | `src/logging/opendsc_log_events.erl`, `src/alarms/opendsc_alarm.erl`, `src/alarms/opendsc_alarm_defs.erl`, `src/alarms/opendsc_alarm_conditions.erl` | TLS event definitions, certificate-expiry alarm and transitions |
| EUnit / Common Test | `test/transport/`, `test/alarms/core/` | `opendsc_tls_tests.erl`, `opendsc_tls_SUITE.erl`, and focused TLS alarm tests |
| Documentation | `docs/installation.md`, `docs/operations/log-events.md`, `docs/operations/alarms.md`, `docs/security/threat-model.md`, `docs/interop/runbook.md`, `README.md`, `CHANGELOG.md` | TLS configuration, event/alarm catalogue updates, threat-model review, F9 interoperability case/evidence, release notes; add an ADR if the integration spike produces a significant decision |
| Feature artifacts | `specs/009-tls-identity/` | Revised `research.md`, `data-model.md`, `contracts/`, `quickstart.md`; existing `tasks.md` is a Phase 2 artifact and is not rewritten or checked off by this planning pass |

The implementation adds no application layer or third-party dependency. The
test profile already includes the non-overlapping `test/transport` and
`test/alarms/core` roots; do not add duplicate parent roots.

## Complexity Tracking

No constitution violations are approved. The blocking OTP API and lifecycle
questions are gates, not exceptions.

## Phase results and handoff

Phase 0 resolves profile and lifecycle policy decisions in
[research.md](research.md); Phase 1 updates the data model, contracts and
validation guide. OTP 28 optimization/ASN.1 history is not a compatibility
guarantee and does not change the OTP 29.1.2 pin.
The clarified upgrade policy is now incorporated with separate qualification
and adoption gates. Research found no released candidate to select; that is
an explicit negative assessment, not an approved upgrade.

**Post-design gate: ERROR / implementation remains blocked.** No supported
session-to-owner handoff or targeted rotation proof has been added by this
planning pass. Current T004-T009 remain blocked/open. The hybrid lab environment
is an additional explicit evidence prerequisite, not a fabricated local pass.
The regenerated [task list](tasks.md) now reconciles these contracts into
48 tasks with a legacy-ID map, preserving the two verified setup completions
at generation. T003 has since passed its test-only fixture checks, leaving
45 tasks open. Production tasks require T009-T011 to pass; do not append
duplicate carry-forward chains or mark characterization as feature acceptance.

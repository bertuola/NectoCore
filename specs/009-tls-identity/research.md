# F9 Research: TLS over TCP with Identity Validation

External interoperability references below are optional or historical; F9
acceptance uses local synthetic-peer tests and repository gates.

## Decisions

### Direct-TLS Diameter transport

**Decision**: Use OTP `diameter_tcp` with `{ssl_options, true}` for F9. This
starts the TLS handshake immediately after TCP connection establishment. Pass
the normal TLS client/server options through the transport options accepted by
OTP SSL. Do not use a list-valued `ssl_options`, which configures in-band TLS
after capabilities exchange. Use TCP port 5658 for direct TLS and never fall
back to plaintext.

**Rationale**: RFC 6733 section 2.1 distinguishes TLS-before-message transport
from in-band TLS and assigns port 5658 to TLS-before-message Diameter
connections. OTP 29.1.2 documents direct TLS in `diameter_tcp` and retains
ownership of the Diameter transport and peer state machine.

**Alternatives considered**: In-band TLS is rejected because F9 requires TLS
before CER/CEA. A custom TCP/TLS framing or peer FSM is rejected because OTP
Diameter owns those protocol responsibilities. Reusing port 3868 with silent
fallback is rejected because it weakens the operator's per-peer TLS choice.

### Mutual certificate authentication and identity binding

**Decision**: Require a valid certificate chain anchored by the configured
shared trust bundle and mutual certificate presentation. Bind the remote
certificate's exact, case-insensitive DNS subjectAltName to the configured
peer `origin_host`, then require the CER `Origin-Host` to match that same
configured identity. Validate the node's own certificate DNS SAN against the
local `origin_host`. Do not accept Common Name fallback or wildcard matching.

**Rationale**: RFC 9525 bases service identity on subjectAltName and does not
use the subject Common Name as a service identifier. Exact matching is the
feature's stronger configured policy. Chain/validity validation alone does
not establish the Diameter identity.

**Alternatives considered**: Matching the connection IP address is rejected
because the configured and exchanged Diameter peer identity is the intended
service identity. Common Name fallback and wildcard matching are rejected by
the questionnaire decisions. Per-peer trust stores or certificate pinning are
rejected in favor of the chosen shared trust-anchor bundle.

### TLS profile

**Decision**: Support TLS 1.3 and TLS 1.2 only. Prefer and enable TLS 1.3 by
default; `tls_allow_tls12=true` explicitly enables TLS 1.2 compatibility
alongside it. For TLS 1.2, allow only available ECDHE-RSA/ECDHE-ECDSA suites
with AES-GCM or ChaCha20-Poly1305. Exclude RSA key exchange, finite-field DH,
static ECDH, CBC, and obsolete versions. Keep OTP's backend-filtered default
TLS 1.3 group ordering; negotiate another secure group when available and
report the actual group rather than a configured preference.

**Rationale**: RFC 9325 is updated by RFC 9852, which requires TLS 1.3 for new
protocols using TLS. F9 secures the existing Diameter protocol, so the spec
retains non-default TLS 1.2 compatibility rather than treating Diameter as a
new protocol. RFC 10015 deprecates RSA and finite-field DH key exchanges and
discourages static ECDH for TLS 1.2.

**Alternatives considered**: Enabling TLS 1.0/1.1 or weak TLS 1.2 key exchanges
is rejected. Removing TLS 1.2 compatibility entirely is not selected because
the spec allows a compatibility mode for existing Diameter deployments.
Derive available suites through public OTP APIs and require a nonempty suite
set for each enabled version before passing a combined list to SSL. Exact
TLS 1.2 suite/group negotiation must be tested against OTP 29.1.2 and local
synthetic Diameter peers. Optional external observations may supplement, but
do not gate, that verification.

### Credential references and rotation

**Decision**: Keep one local certificate path, one private-key path, and one
shared trust-anchor bundle in bootstrap configuration. TLS peer entries select
the transport but contain no key/certificate contents or per-peer trust
material. Replacing the referenced files triggers automatic candidate
validation and activation; invalid candidates do not displace the last valid
set. No remote reload endpoint is added.

**Rationale**: This preserves the questionnaire's centralized credential
model and avoids a new management surface before F15. It also makes a
multi-file change atomic from the running node's perspective.

**Alternatives considered**: A remote reload API is rejected as out of scope.
Restart-only rotation is rejected by the feature requirement. Accepting any
partial or malformed replacement is rejected because it could leave the
service without valid credentials.

### OTP integration and stop gates

**Decision**: Reuse the stock OTP Diameter transport and public SSL/Diameter
interfaces only. Before feature implementation, run a pinned OTP 29.1.2 spike
to prove that the capabilities callback can access the authenticated leaf
certificate and negotiated TLS version, cipher suite, and group, and that
one TLS transport can be replaced while honoring bounded outbound DPR/DPA
shutdown and preserving accepted inbound sessions. If public APIs cannot
provide these behaviors, stop and revise the design/spec; do not use
`sys:get_state`, private OTP modules, or custom Diameter framing.

**Rationale**: `ssl:connection_information/2` operates on an SSL socket, while
the current Diameter callback receives peer/capability state rather than a
documented SSL socket handle. The current service shutdown path stops the
whole Diameter service and removes all transports. Neither required access
nor safe per-peer rotation is established by those facts alone.

**Alternatives considered**: Reading private OTP process state, forking
`diameter_tcp`, shutting down the whole service, or overlapping multiple
connections for one peer are rejected. Those options violate OTP ownership,
the existing bounded graceful-shutdown contract, or RFC 6733's one-transport
per peer-state-machine constraint.

### Platform and alarm policy

**Decision**: Enable TLS only on Linux in F9. On Windows, reject each TLS peer
entry with a reason-bearing unsupported-platform diagnostic, retain valid
plaintext entries even in mixed files, and create no TLS listener/monitor.
Raise and clear the local certificate-expiry condition through the existing
Linux alarm manager. This planning revision resolves the previously open
mixed-file policy using the constitution's pre-F10 skip-and-log semantics.

**Rationale**: The current alarm supervisor is Linux-only. TLS is not enabled
on a platform where the required expiry alarm would silently be unavailable.

**Alternatives considered**: Windows TLS with log-only expiry reporting is
rejected because it would create platform-dependent security/operations
semantics. Porting the alarm manager is outside F9.

### Certificate revocation

**Decision**: F9 validates trust chains and certificate validity periods but
does not add CRL or OCSP revocation checking. Record this as a residual threat
model risk; operators remove compromised issuers from the shared trust bundle
and rotate affected credentials.

**Rationale**: Revocation policy, distribution, cache behavior, and network
availability are not specified by F9. Inventing an online or local CRL/OCSP
policy here would expand the feature's configuration and operational model.

**Alternatives considered**: Adding online OCSP or CRL distribution is
deferred because it needs separate policy and failure-mode refinement. It
must not be represented as supported by F9.

## Replanning decisions: 2026-11-10

These are design decisions, not new handshake, owner-association or
interoperability passes. Historical spike evidence below remains unchanged.

### Exact identity checks and callback responsibility

**Decision**: Configure mutual `verify_peer`, require client certificates on
listeners, and use configured outbound DiameterIdentity as SNI. Enforce an
explicit exact, case-insensitive DNS SAN guard in `verify_fun` or customized
hostname verification. Reject CN-only and wildcard identities even where
generic hostname verification would accept them. Fail all path/validity
errors and leave unknown extensions to OTP's normal handling.

**Rationale**: RFC 9525 section 2 prohibits CN service identity; sections 4.3
and 6.3 permit technology-specific restrictions on wildcard matching. F9
chooses the stricter no-wildcard policy. OTP documents wildcard acceptance
for `pkix_verify_hostname_match_fun(https)` and CN fallback in its generic
hostname-verification guide. Neither should be assumed to implement F9's
exact policy without a guard.

Inbound SNI is the server identity, not proof of the client's identity.
Where several inbound configured peers share an endpoint, carry only matching
configured peer IDs as pending evidence and bind the selected configured peer
to CER at serialized admission; apply the same rule to outbound CEA.
`valid_peer` is certificate-path validation, not proof that TLS Finished has
completed. A public, demonstrated owner/session handoff is still required.

**Alternatives considered**: Trusting SNI, disabling hostname checks without
an equivalent SAN guard, accepting all `verify_fun` events, generic wildcard
matching, or treating callback invocation as handshake completion are rejected.

### OTP defaults and negotiated-group reporting

**Decision**: Do not set production `supported_groups`; retain OTP's effective
defaults. OTP 29's SSL 11.7 release notes prefer `x25519mlkem768` when available.
The SSL documentation filters defaults according to the linked crypto
library; the crypto release notes describe ML-KEM support through OpenSSL 3.5.
Require independent hybrid-capable and classical-only peers for fallback
evidence. A hybrid-capable backend with the approved exact OTP pin is a lab
prerequisite, not an approved change to the shared runtime.

**Pinned-runtime observation**: A bounded, local public-API probe on
2026-11-10 used OTP 29.1.2, SSL 11.7.8 and OpenSSL 3.0.13. `ssl:versions()`
reports TLS 1.3 and TLS 1.2 supported by default; older versions are still
implemented, so F9 must explicitly restrict `versions`. The effective
`ssl:groups(default)` is
`[x25519,x448,secp521r1,secp384r1,secp256r1,brainpoolP512r1tls13,brainpoolP384r1tls13,brainpoolP256r1tls13]`.
It does not contain `x25519mlkem768`. This is not evidence that hybrid
negotiation works or that a peer fell back from it.

Available default TLS 1.2 suites filtered with public
`ssl:filter_cipher_suites/2` include both ECDHE authentication families with
AES-128-GCM, AES-256-GCM and ChaCha20-Poly1305. This confirms usable profile
candidates, not successful TLS 1.2 Diameter interoperability.

**Actual-session mapping**: Request `protocol`, `selected_cipher_suite`,
`selected_group` and `ecc` with `ssl:connection_information/2` on the actual
session. Use TLS 1.3 `selected_group`; normalize the observed TLS 1.2
`{ecc,{named_curve,Curve}}` for the event's group. Prove this TLS 1.2 mapping
in the spike. Missing values fail the integration gate; never infer a group
from options or substitute another peer's observation.

**Alternatives considered**: Forcing P-256 as production policy, asserting
hybrid support from the OTP version alone, changing the crypto backend
silently, or exporting SSL secrets/keylog data are rejected. The existing
P-256 test restriction remains historical characterization only.

### Bounded monitoring, resumption and F10 boundary

**Decision**: Use fixed F9 bounds in the
[reload contract](contracts/certificate-reload.md#timing-and-serialization).
Poll at 5 seconds, require two complete matching snapshots 250 ms apart,
bound each candidate read/validation worker to 2 seconds, and retry an
unchanged rejected candidate no more often than every 30 seconds. Serialize
activation with shutdown; use the existing DPA-derived shared deadline for
concurrent outbound teardown, not a per-peer serial multiplier.

Disable TLS 1.2 session reuse and TLS 1.3 tickets in both roles for F9. A
local `ssl:listen/2` option-validation probe accepted
`reuse_sessions=false` and `session_tickets=disabled` with both versions;
the ephemeral loopback listener was immediately closed and no handshake was
performed. Actual non-resumption still requires integration tests.

Evaluate active-certificate expiry immediately on activation and at least
every 60 seconds. Clear the prior certificate condition after replacement
activation, then immediately evaluate the replacement so near-expiry material
can raise its own condition. Do not evaluate unactivated file contents as if
they were the active certificate.

**Rationale**: Fixed bounds make monitoring/failure behavior executable without
adding tuning knobs. Disabling resumption prevents stale cached trust from
bypassing a new handshake after rotation. Already accepted inbound sessions
remain intact by the clarified requirement. F9 monitors referenced contents
only; when F10 exists, route this as a warm, compensated config-manager change.

**Alternatives considered**: mtime-only detection, unbounded workers/retries,
resuming old security generations, whole-service restart, parallel config
managers or implementing F10 in F9 are rejected.

### OTP 28 context

**Decision**: Keep OTP 29.1.2 exact. The supplied OTP 28 optimization and
ASN.1 modernization background is not a compatibility guarantee or alternate
supported runtime. Official SSL notes describe optimization changes, but the
combined OTP-28 attribution and public_key API-equivalence claim was not
verified. Use documented APIs and pinned-runtime tests rather than assuming
behavior is interchangeable.

**Rationale / alternatives considered**: A performance or historical
implementation claim does not prove F9's current security/lifecycle contracts.
Downgrading, upgrading or patching the runtime implicitly is rejected.

Profile, platform, resumption, monitoring and alarm policy questions now have
explicit decisions. The failed owner/session integration and unrun lifecycle/
lab proofs remain technical stop gates, not resolved implementation evidence.

## Reviewed platform upgrade assessment: 2026-11-10

**Decision**: The accepted specification clarification allows a separately
reviewed platform upgrade if necessary, but no upgraded runtime is selected.
Official release/tag indexes checked during this planning pass identify
OTP 29.1.2 as the newest published OTP 29 release. No newer released candidate
was evidenced for a supported pre-admission certificate/session-to-owner
interface. Preserve the current exact pins and failed baseline evidence.

| Assessed path | Evidence | Disposition |
| --- | --- | --- |
| OTP 29.1.2 | Official release published 2026-10-14; SSL 11.7.8 matches the existing baseline | Already tested, not an upgrade or a passed evidence gate |
| Later published OTP 29 patch | Official OTP-29 tag enumeration and release/download indexes end at 29.1.2 | No released candidate found to qualify |
| `maint-29` | An unreleased branch, not a published runtime release | Not an approved candidate or proof of a supported new interface |
| Hybrid-capable crypto backend | A distinct algorithm-capability requirement | Does not itself add the missing Diameter handoff |

**Scope and limitations**: The investigation checked the canonical
`erlang/otp` OTP-29 tag enumeration, latest releases, official downloads
page and the beginning of the 29.1.2 release README. It did not re-prove the
baseline API limitations or review all unreleased changes. The README
response was truncated before its SSL section; it is not evidence of a
complete release-note audit. The unversioned `/patches` URL returned HTTP
404; release availability was established using the working indexes instead.
This result is not a claim that every possible supported integration is
impossible, or that future upstream work cannot supply one.

**Rationale**: Permission to require an upgrade does not establish that an
available version exposes the required interface. A socket-info reporting
fix alone would still need proof of actual negotiated fields, completed
authentication, pre-admission ordering and exact owner association.
`selected_group` already exists in the baseline. A newer crypto backend may
enable `x25519mlkem768` without solving the Diameter API boundary.

**Qualification decision**: Require a published, exact candidate plus
documented interface evidence before proposing a specific platform change.
Separately approve its isolated qualification worktree/build and any proposed
pin changes; do not alter the active checkout or shared runtime. Re-run the
positive evidence, concurrent-owner identity and targeted-lifecycle spikes on
that build, followed by full baseline acceptance. Adoption and F9 acceptance
remain separate reviews/gates. See the
[qualification plan](plan.md#platform-qualification-and-adoption).

**Alternatives considered**: Unpinned `latest`, unreleased branch builds,
local transport forks, undocumented peer/socket access, fabricated metadata
and weakening the event/identity contract are rejected. An OTP-major change
would additionally require the constitution's baseline to be amended through
review; the accepted feature clarification does not do that.

**Research outcome**: Upgrade availability was assessed, not left as an
unanswered policy question. No qualifying newer release is currently
evidenced. Record the supported-interface requirement for future upstream
work and reassess when there is a concrete release/API proposal; no upstream
issue, PR, installation or pin change was created by this planning pass.

### Upgrade-assessment sources

- [Official OTP-29 tags](https://api.github.com/repos/erlang/otp/git/matching-refs/tags/OTP-29):
  the enumerated published-version tags end at `OTP-29.1.2`.
- [Official release index](https://api.github.com/repos/erlang/otp/releases?per_page=5)
  and [downloads](https://www.erlang.org/downloads): newest listed release
  `29.1.2` at the time checked.
- [OTP 29.1.2 release](https://github.com/erlang/otp/releases/tag/OTP-29.1.2)
  and [release README](https://github.com/erlang/otp/releases/download/OTP-29.1.2/OTP-29.1.2.README):
  baseline release identity/date; the fetched README was only partially read.
- [Unreleased maint-29 history](https://api.github.com/repos/erlang/otp/commits?sha=maint-29&per_page=8):
  branch existence is not a release or qualification result.

## Source references

- [RFC 6733, section 2.1](https://www.rfc-editor.org/rfc/rfc6733.html#section-2.1):
  Diameter transport security and the direct-TLS port.
- [RFC 9325](https://www.rfc-editor.org/rfc/rfc9325.html),
  [RFC 9852](https://www.rfc-editor.org/rfc/rfc9852.html), and
  [RFC 10015](https://www.rfc-editor.org/rfc/rfc10015.html): TLS profile and
  current key-exchange recommendations.
- [RFC 9525](https://www.rfc-editor.org/rfc/rfc9525.html): TLS service
  identity verification.
- [OTP 29.1.2 `diameter_tcp`](https://www.erlang.org/doc/apps/diameter/diameter_tcp.html):
  direct TLS option behavior, TLS option forwarding, and requirement to start
  the `ssl` application before enabling TLS.
- [OTP 29.1.2 `diameter`](https://www.erlang.org/doc/apps/diameter/diameter.html):
  public Diameter service and transport APIs.
- [OTP `ssl`](https://www.erlang.org/doc/apps/ssl/ssl.html): public TLS
  connection-information and certificate APIs. The required linkage from
  the Diameter callback to an SSL socket remains to be demonstrated.
- [OTP SSL release notes](https://www.erlang.org/doc/apps/ssl/notes.html):
  SSL 11.7 hybrid preference and SSL 11.7.6 selected-group reporting.
- [OTP SSL hardening guide](https://www.erlang.org/doc/apps/ssl/ssl_hardening.html):
  backend-dependent availability and modern cipher configuration.
- [OTP crypto release notes](https://www.erlang.org/doc/apps/crypto/notes.html):
  ML-KEM/OpenSSL 3.5 support, OTP-19657.
- [OTP public_key API](https://www.erlang.org/doc/apps/public_key/public_key.html)
  and [hostname verification guide](https://www.erlang.org/doc/apps/public_key/using_public_key.html):
  matcher behavior, wildcard handling and historical CN fallback.
- Existing code seams: `src/diameter/opendsc_service.erl`,
  `src/transport/opendsc_transport.erl`,
  `src/transport/opendsc_socket.erl`,
  `src/diameter/opendsc_diameter_cb.erl`,
  `src/peer/opendsc_registry.erl`,
  `src/alarms/opendsc_alarm_defs.erl`, and
  `src/logging/opendsc_log_events.erl`.

## Remaining verification gates

1. Prove safe public-API access to peer certificate and negotiated TLS
   metadata during admission.
2. Prove adapter endpoint observation still works with direct TLS.
3. Prove per-transport listener/outbound replacement, bounded DPR/DPA
   sequencing, inbound-session preservation, and rollback.
4. Complete the required local synthetic verification and repository gates
   before F9 acceptance. Independent Diameter interoperability is optional.

## Pinned-runtime spike results: 2026-11-10

**Historical task references**: IDs in this spike checkpoint and its follow-up
refer to the pre-regeneration inventory. The
[legacy mapping](tasks.md#legacy-task-reference-map) identifies current
owners; the current public-interface/review/spike gate is T004-T009.
The historical observations and completion claims below are not new passes.

**Decision: STOP before production implementation.** This is a demonstrated
limitation of the selected integration, not an unavailable-runtime result.
The exact runtime/tool and command evidence is in [quickstart.md](quickstart.md).

The test-only `test/transport/opendsc_tls_spike_SUITE.erl` uses the documented
`diameter:start_service/2`, `diameter:add_transport/2`, stock `diameter_tcp`,
`{ssl_options, true}`, and public SSL APIs. Seven characterization/fixture
tests pass. No private OTP API, process dictionary, tracing, or registry ETS
access is used by the spike.

| Gate | Observed result | Acceptance state |
| --- | --- | --- |
| TLS before CER/CEA on 5658 | Mutual TLS 1.3 succeeds, then CER receives CEA 2001 | Proven stock transport subcase |
| Mutual authentication/validity | Missing, expired, future, untrusted, and key-mismatched client credentials cannot reach capabilities admission | Proven stock transport subcases |
| Plaintext rejection | Plaintext CER produces a TLS alert/close, without a capabilities callback | Proven stock transport subcase |
| Actual negotiated security | Client-owned SSL socket reports `protocol=tlsv1.3`, a real `selected_cipher_suite` map, and `selected_group=secp256r1` through `ssl:connection_information/2` | SSL API works when the caller has its socket; server-owner association remains unproven |
| Callback evidence | `diameter:service_info(Service, transport)` in `capabilities/4` has no usable TLS certificate/session/endpoint evidence | T004 not passed |
| Established connection info | `diameter:service_info(Service, connections)` confirms a connection, but provides no certificate or usable socket-level evidence | Not a pre-admission evidence path |
| Existing socket adapter observation | No supported TLS evidence/endpoint path for the existing adapter was demonstrated | T003 only partial |
| Simultaneous-owner identity binding and rotation | Not attempted after the evidence gate failed | T004 incomplete; T005 blocked |

### Why the selected public path is insufficient

`ssl:peercert/1`, `ssl:sockname/1`, `ssl:peername/1`, and
`ssl:connection_information/2` need an SSL socket. The Diameter capabilities
callback receives a transport reference and capabilities, not that socket.
The test can inspect its own client socket, but that does not establish a
safe association to the server's exact peer owner.

Read-only inspection of the pinned `diameter_tcp` source explains the
observed missing socket-level info: its TLS info entry contains a computed
certificate list where the info helper expects a callable function.
The enclosing Diameter info path catches that failure and omits the info.
Even correcting that reporting defect would not by itself add the required
negotiated protocol, selected cipher, and selected group, or establish their
availability before admission. This source inspection explains the test
result; no private function is invoked as an integration workaround.

The current `opendsc_socket` also wraps `gen_tcp`/`inet`, whereas immediate
TLS uses SSL with a TCP callback module underneath. That raw TCP boundary is
not the authenticated SSL socket and does not alone solve evidence
association. A documented, demonstrated SSL-to-Diameter-owner hook is still
needed. Exported-but-undocumented peer accessors are not an approved public
API, and constructing an opaque SSL socket or reading private state is not
permitted.

### Consequence and unblock condition

T001-T002 are verified; T003-T004 remain partial/unpassed. T005 and T007
onward must not proceed, and T006 is a recorded stop decision rather than
approval. Obtain a supported pre-admission evidence interface, or explicitly
revise the transport integration design while retaining OTP ownership,
mutual authentication, actual negotiated metadata, and exact owner binding.
Then rerun the blocking spike, including simultaneous peers and targeted
rotation, before authorizing production tasks.

At this spike checkpoint, the Windows mixed-configuration policy, resumption
after credential/trust rotation, exact monitoring bounds, and replacement-expiry
alarm wording remained unresolved. The subsequent replanning decisions above
resolve those policies without changing this failed integration result.

### T048 follow-up: second implementation pass

The public callback alternatives were checked against the installed OTP
29.1.2 SSL documentation before repeating the focused evidence test:

- `verify_fun` can expose the decoded/DER certificate during path validation.
  Its documented inputs are certificate, verification event and caller-supplied
  state, not the SSL socket or negotiated protocol/cipher/group. It may help
  certificate validation, but does not alone satisfy the complete evidence
  association gate, particularly for independently accepted inbound peers.
- `sni_fun` receives the client's requested server name and returns server
  options. SNI is not an authenticated peer identity, and this callback does
  not supply the session evidence or Diameter owner. It cannot replace SAN
  and capabilities binding.
- The pinned `diameter_tcp` implementation has a socket-module substitution
  hook, but that option is absent from its documented option types. A new
  TLS adapter dependent on this undocumented hook is not a demonstrated
  public-API solution under the current gate.
- Secret-exporting keylog callbacks, private process state, and constructed
  opaque SSL sockets remain excluded; they are not acceptable observability
  or ownership interfaces.

`rebar3 ct --suite=test/transport/opendsc_tls_spike_SUITE
--case=public_metadata_boundary` exited 0 on the strict pinned runtime in
`ct_run.nonode@nohost.2026-11-10_17.19.38`. This again verifies the absence
of the required public evidence, not F9 acceptance. Temporary credential
cleanup was confirmed. T048 is still blocked; no production code or task
completion marker changed in this pass.

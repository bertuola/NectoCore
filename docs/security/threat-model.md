# Threat model

## Status and scope

This model covers F1 TCP peer connectivity, F3 relay routing, F4 structured
logging, the locally implemented F5 alarm subsystem, the F6 routing
implementation with focused OTP 29.1.2 verification, F10 configuration work
in progress, the F11 local lifecycle, backup and release workflow, and the
implemented portions of F12 partner screening and independent role selection,
the in-progress F13 hosted-backend path, F22 RIR/RIA routing and MME-only
topology handling, and the implemented F17 metrics, capture and tracing
foundations. F10, F12, F13, F17, Linux/release and local
synthetic/loopback acceptance remain open; independent-stack interoperability
is optional.
It is an engineering threat model, not a penetration-test report,
a certification, or a claim of conformance to GSMA FS.19. FS.19
interconnect screening concerns inform the threat themes below; F1 does not
implement a complete FS.19 screening policy.

F1 assumes that OpenDSC and its configured Diameter peers communicate over an
operator-controlled trusted network. The listener is unauthenticated and
unencrypted. F1 is not suitable for an untrusted public network or as a
production-ready roaming interconnect by itself.

## Assets and trust boundaries

The relevant assets are service availability, the integrity of the configured
peer set and admission decision, the correctness of Diameter lifecycle
handling, and the confidentiality of application payloads and subscriber
identifiers. The bootstrap settings, mutable primary, retained versions,
last-known-good copy, in-node configuration API, local operating-system
account, network path, remote peers, TCP/SCTP bytes, CER/CEA identities, and
log destinations are separate trust boundaries.

OpenDSC does not store subscriber credentials. F3 now forwards opaque
application payloads between admitted peers through configured realm routes;
admission is not authorization of every command, subscriber or payload.
A peer able to reach the listener can consume transport and
protocol-processing resources before admission. An operator or deployment
mechanism that can alter the bootstrap or protected configuration artifacts,
or call the local Erlang configuration API, can change the peer set or routes
and is therefore trusted. F10 does not add authentication or RBAC to that
in-node API.

## Threat themes and current controls

| Threat theme (informed by FS.19) | Current controls and evidence | Residual risk |
|---|---|---|
| Unauthorized peer or identity impersonation | Inbound admission requires the configured Origin-Host, Origin-Realm, and observed TCP source address to match one complete inbound peer entry. Outbound CEA identity is checked against its configured peer. Duplicate inbound connections do not displace an admitted peer. See [admission code](https://github.com/bertuola/OpenDSC/blob/main/src/peer/opendsc_registry.erl) and [peer integration tests](https://github.com/bertuola/OpenDSC/blob/main/test/peer/opendsc_peer_SUITE.erl). | Diameter identities and source addresses are not cryptographic credentials. A host able to spoof or control traffic from an allowed address, or compromise an allowed peer, may impersonate it. Shared addresses are allowed when the full identity match is distinct. There is no TLS channel or certificate validation in F1. |
| Malformed or policy-inappropriate signaling | OTP Diameter owns framing and decoding. F3 validates the minimum base routing envelope; F6 retains route precedence and filters own/source/visited targets against admitted, watchdog-usable, application-eligible peers. F12 screens every request by ingress partner, exact Origin-Realm, Application-Id and command, and filters each outbound candidate by Destination-Realm, Application-Id and command; role selection is independent of route selection. Focused loopback tests cover spoofing, unauthorized initial/failover peers, and direct-host proxy/default-route relay selection. F12 specifies peer-level `strict` validation by default and an opt-in `non_strict` compatibility mode, but the mode is not implemented. | The production S6a/S6d dictionary is not registered, and dictionary-aware request/answer validation is incomplete. A generated missing-RAT-Type path can raise `badarg`; RAT-Type enum values and a Proxy-Info decode failure remain unresolved. If implemented, non-strict mode can pass safely decoded application-validator findings to downstream peers, which may reject or mishandle them; it must not relax decoding or independent admission, screening, routing, correlation and loop controls. Safe AVP-removal proof and full local F7 acceptance are also open. Do not treat focused screening tests as complete protocol validation or F12 acceptance. |
| Configuration tampering or parser input abuse | F10 validates complete candidates and startup sources through one schema; invalid entries, duplicate keys/identities and unresolved references reject the whole document. Stored versions use canonical digests, protected permissions and checked filesystem identities. Diagnostics omit raw documents and paths. See the [configuration reference](../installation.md#configuration-reference). | Digests detect corruption and inconsistent version content, not deliberate rewriting by a trusted owner. The operator must protect both the primary and state directories; same-UID or privileged actors remain within the trust boundary. The complete file is decoded in memory and aggregate file-size, peer-count and concurrency limits are not claimed. |
| Unauthorized or inconsistent runtime change | The core manager serializes writes against an expected active version. Requests capture one committed snapshot and compare peer definition revisions with registry-owned live admission; candidate-only and retired generations are denied. Dedicated inbound endpoints isolate removal, and an independent guard fences uncertain restoration. | The Erlang API trusts in-node callers and has no management authentication, authorization or audit identity. Wrong configuration by an authorized caller remains possible. Fatal fencing sacrifices availability when effects cannot be proven. Warm negative controls and complete F10 acceptance are still open. |
| Lost, stale or unavailable configuration state | The manager separates active and acknowledged durable versions, retains last-known-good independently, and retries required persistence. Fallback does not automatically repair the primary; protected file replacement and digest checks detect common corruption/identity mismatches. | A successful apply can remain unpersisted and be lost after restart. A listener bind failure after source selection does not retry recovery. Same-UID/privileged replacement races and storage failure are not excluded. Alarm-support failure handling and the full storage/recovery fault matrix remain acceptance gates; do not treat an unavailable alarm as proof of healthy persistence. |
| Backup disclosure, substitution or partial release rollback | F11 archives use authenticated encryption, bounded source/archive sizes, an operator key file with exactly 32 bytes and mode `0600`, a service-account-owned mode-`0700` destination, and mode-`0600` artifacts. The core validates source identity/metadata and archive members, stages restore with a recovery journal, and excludes runtime peer/session state. The release script verifies a pre-upgrade backup, keeps release versions side-by-side, stores rollback state privately, and starts the new release only after migration and readiness. | The operator must protect key, artifact, state directories, release ownership and external-file mappings. The workflow and CLI trust the local service account and Erlang distribution cookie; loopback binding does not protect against a compromised local account. A malicious/incorrect migration executable can corrupt state. Real systemd-host behavior and F10 snapshot acceptance remain open; the workflow is not a substitute for those checks. |
| Resource exhaustion and connection churn | Capabilities exchange has a configured deadline (5 seconds by default); watchdog and reconnect behavior use bounded protocol timers; stop uses a shared bounded DPA shutdown budget. Startup and peer validation failures are explicit. | F1 has no application-level connection-rate limit, concurrent-connection cap, or per-source quota. Reachable clients can consume TCP, Diameter, scheduler, and memory resources before timeout or rejection. Timer bounds do not constitute denial-of-service protection. |
| Backend crash, hang or duplicate flood | F13 invokes each backend in a monitored worker with a bounded per-binding deadline, maps failures to protocol errors, maintains a volatile duplicate store capped at 10,000 global records, and tracks per-backend failures/timeouts for a configurable rolling-window alarm. | The alarm detects repeated outcomes; it does not throttle calls, recover backend state, or guarantee availability. Backends execute in the same BEAM VM and share scheduler/memory resources. The global cache can reject new middleware requests when all entries are in flight, and restart discards duplicate state. External interoperability and F13 acceptance remain open. |
| Information disclosure or log injection | Events use one nested registry/allowlist, declared sensitivity classes and a Logger safety filter. IMSI/MSISDN/IP values are partially masked; missing prefix metadata omits the value. Authentication and subscriber-profile material, raw Session-Id, arbitrary report payloads and non-report strings are not serialized. F3 continues to record only SHA-256 Session-Id hashes and safe routing context. Telemetry uses configured peer ids and bounded application/command categories. See the [event catalogue](../operations/log-events.md) and [event processing guide](../development/event-processing.md). | Hashes allow correlation and are not anonymity or credentials. Validated network identities remain untrusted data. Restrict log access and host-managed journald retention; the application adds no rotating-file sink or retention policy. No centralized access control, trace/exporter or Linux deployment acceptance is claimed. |
| SLg location or subscriber-identity disclosure | F21 validates PLR/PLA and LRR/LRA and permits delivery only to the authorized, directly eligible named destination. The F17 redactor classifies location estimates, velocity, cell/area identities and grouped location AVPs for masking in both capture modes; subscriber identifiers use the existing identifier policy. Synthetic SLg privacy tests inspect persisted pcapng, logs, traces, metrics and exports for markers. | Synthetic evidence is not independent interoperability or F17 acceptance. Unknown or malformed content must fail closed; verify this behavior with the pinned provider path. F10/F12/F13/F17 acceptance gates remain separate, and location values must not be used as diagnostic context. |
| Equipment-identity disclosure | F18 classifies S13 Terminal-Information, IMEI, Software-Version, MEID and User-Name as sensitive. The F17 capture redactor force-masks these ECR fields in both ordinary masked and authorized generally-unmasked modes, recursively processes grouped AVPs, and refuses to persist malformed or unclassifiable ECR data. Focused tests inspect actual pcapng, emitted log and exported-span artifacts using synthetic markers. | This is focused synthetic evidence, not F18 acceptance or deployment authorization. Unknown AVPs deliberately stop capture; verify operator diagnostics without exposing raw ECR bytes. The feature remains gated on F10/F12/F13/F17 readiness and the complete ordered acceptance sequence. |
| Alarm-history disclosure, tampering or loss | F5 stores bounded transition history in an explicitly configured Linux path outside the release, validates mount aliases, uses private file/directory permissions and exposes filtered history only through the in-node API. Durable records omit operator identity and acknowledgement state; logs hash disk mount identities and do not include raw paths. | The operator must exclusively control the directory under the OpenDSC OS identity and keep privileged mount topology fixed. OTP cannot prevent a same-UID or privileged actor from racing file operations. History queries expose managed-object identities to authorized in-node callers. The legacy Windows compatibility path disables F5; Windows is not supported. Local Linux persistence, privacy, sampler-service/reboot, slow-storage and fault acceptance passed T025 on pinned OTP 29.1.2; production-deployment, hosted and release acceptance remain open. |

## F8 SCTP and device-binding boundary

SCTP reuses OTP `diameter_sctp`; OpenDSC does not implement the association
state machine or authorize addresses advertised in Diameter AVPs. Admission
uses the kernel-observed association endpoints, configured Diameter identity,
local endpoint and listener/device binding. SCTP remains unencrypted and
unauthenticated at the transport layer; TLS over TCP in F9 does not secure SCTP.

| Threat | Current control and evidence | Residual risk |
|---|---|---|
| Spoofed or injected association addresses | `opendsc_sctp_transport` records association-specific kernel endpoints before Diameter admission. `opendsc_registry` rejects an association containing any unconfigured remote address; `extra_remote_rejected` and `wrong_remote_rejected` exercise real SCTP rejection. Host-IP-Address AVPs do not authorize a socket. | IP addresses and Diameter identities are not cryptographic credentials. An on-path attacker or compromised allowed endpoint remains trusted by these checks. |
| Multihoming address-set confusion | Both address sides are explicit, contain one or two distinct literal addresses of one family, and have equal configured counts. Registry admission checks every observed remote/local address. Validation/fuzz tests cover malformed and conflicting address forms. | The kernel's SCTP address reporting and the host network topology are trusted. Wider multihoming is not supported. |
| SCTP ABORT/ERROR parsing | OTP owns chunk parsing. The exact OTP 29.1.2 pin includes the SCTP parsing fix identified in F8 research. The compile pre-hook checks the build runtime; SCTP startup separately checks the running OTP major and local patch metadata before opening sockets, rejecting mismatched or unverifiable versions. | Local version metadata is an eligibility check, not cryptographic runtime/source provenance. OpenDSC cannot compensate for an unpatched or compromised kernel/OTP installation. New upstream advisories still require review and adoption of an exact patched pin; complete release/tool inventory proof remains open. |
| Association exhaustion | OTP owns handshake, capabilities deadlines, watchdog and reconnect behavior. Admission rejects unknown, mismatched and duplicate peers; path failures do not create new Diameter peers. | There is no claimed per-source association quota, handshake rate limit or cryptographic admission. Rejected traffic can consume kernel and BEAM resources before rejection. |
| Unprotected signaling and path manipulation | Configured identity/address/device matching and payload-free diagnostics restrict admission and disclosure. Path observations are gated on a registered, admitted, live/up peer. Initialization/query failures are diagnosed and retried without fabricating state; failure/recovery and owner-death regressions exercise this boundary. Real SCTP watchdog tests exercise peer/realm alarm raise, recovery and history; the owner reran the six-case privileged group after Phase 12. | SCTP provides neither signaling confidentiality nor authenticated peer identity here. Network isolation and operator-managed protections are required; path alarms do not authenticate the cause of a failure. Independent interoperability remains pending. |
| Device/VRF boundary confusion | Peer and listener device bindings must agree, and socket binding applies to every SCTP path. Address overlap is isolated by device. The owner's Phase 12 six-case privileged run passed, including `netns_wrong_sctp_listener` and `netns_wrong_tcp_listener`, holding identity/address matches constant while exercising forbidden VRFs/listeners. | The service account's capabilities, privileged host operators, routing/sysctl configuration and kernel namespaces are trusted. A VRF is not a defense against a privileged host attacker. The local run does not establish complete release acceptance. |

Device binding uses Linux `SO_BINDTODEVICE`; older kernels require
`CAP_NET_RAW`. Privileged namespace fixtures are acceptance tooling, not an
application-managed network configuration interface. Production diagnostics
contain network-element identities and bounded SCTP parameters, never
subscriber AVPs or authentication material.

## F3/F6 forwarding boundary

Routes are immutable within each committed configuration snapshot; F10 may
replace the complete snapshot at runtime. Only validated peer ids can be
referenced. F6 keys routes by case-insensitive realm and Application-Id,
retains the F3 peer-only syntax, and adds a default route, Destination-Host
precedence, ordered dictionary-typed AVP predicates, weighted selection and
failover. Rule evaluation does not change forwarded AVPs and is not message
screening or subscriber authorization. The registry remains the sole
admission/association owner. Candidate selection also checks public Diameter
connection `watchdog=okay` and exchanged Auth/Acct/Vendor-Specific AppIds or
Relay support; explicit peer options do not guarantee eligibility. Own
Route-Record loops give 3005 before route lookup. A matching route without an
eligible peer gives 3002; a missing route and default gives 3003. These
controls are not cryptographic authentication, rate limiting or complete
authorization.

The approved public Diameter call adapter preserves opaque AVPs and ordered
Proxy-Info, appends the immediate exchanged sender's Route-Record and restores
the incoming answer hop. OTP owns encoding, hop generation, transactions and
each attempt's timer. The callback keeps immutable request-local retry state
and issues a separate public call per distinct eligible peer, without adding
a custom codec, session store, process or hop table. Per-attempt timeouts
default to 1000 ms, bounded to 100..5000 ms, including legacy routes. Named
pools contain at most four distinct peers; default pools are uncapped and
there is no separate total request deadline. Retry can therefore amplify work
and elapsed time. Connection failures always permit retry; timeout and exact
base Result-Code retries require route opt-ins. Error-code retry additionally
requires E and ignores Experimental-Result/vendor-specific lookalikes.
Direct-host attempts retry only on connection failure into a matching pool.
Each alternate sets T, but this is not duplicate elimination at remote peers.
Non-trigger target answers remain opaque and unchanged; initial Result-Code
exhaustion preserves the first triggering error answer. A send-intent event is not
proof of delivery, and bounded timeouts do not cap concurrent request volume.
There is no duplicate cache, session affinity or resource-exhaustion guarantee.
Focused loopback tests exercise F6 failover and privacy; full feature, load and
deployment acceptance are not implied.

F12's current callback checks compiled partner policy and selects a role from
the captured F10 generation without changing destination precedence. This is
not yet complete S6a/S6d application validation: the production dictionary
remains unregistered, enum domains need authoritative references, and
nonempty removal rules remain rejected. F12 also specifies an optional
peer-level `validation_mode` (`strict` by default, `non_strict` to log and
permit safely decoded validator findings); that compatibility mode is not
implemented and does not change current runtime behavior. See [ADR-0013](../adr/0013-f12-s6a-screening-proxy.md)
and the F12 research record at `specs/012-s6a-proxy-screening/research.md`.

F18 applies the existing authorization, role and route controls to S13 and
S13' equipment checks (TS 29.272 §§7.2.19-7.2.20); it does not infer equipment
status or create persistent equipment state. ECR terminal identifiers remain
sensitive even when an administrator enables general unmasked-subscriber
capture. S13-specific malformed or unclassifiable capture data fails closed
before persistence.

F20 applies the existing Sh routing, screening, backend and privacy controls
to UDR/UDA, PUR/PUA, SNR/SNA and PNR/PNA. Sh User-Data (AVP 702) is
subscriber-profile data and is never logged or captured in clear.
Public-Identity, MSISDN and External-Identifier are subscriber identifiers
with masking and capture-exception controls; HSS subscription state remains
outside OpenDSC.

AVP rules require a supported dictionary for their exact Application-Id; F6
adds no production 3GPP dictionaries. Unsupported/ambiguous selectors and
invalid literals reject the complete F10 candidate. Expressions are limited to 32 nodes,
depth 8 and paths of eight segments. Regexes compile at startup, with 256-byte
patterns, 4096-byte evaluated inputs, `match_limit` 100000 and recursion limit
1000. Oversized values, decode failures and match-limit results are non-matches,
not crashes or an unlimited retry loop. These bounds are not aggregate CPU,
memory, request-concurrency or configuration-file limits. Neither decoded AVP
values nor configured predicate literals may enter diagnostics or events.

The operational file remains trusted and read as a whole; route counts/file
size are not deployment sizing limits. Protect configuration ownership and
transport paths. S6a/S6d test fixtures use synthetic data only and must never be
replaced with production subscriber/authentication material.

These controls reduce specific risks but do not establish peer authenticity,
confidentiality, availability under hostile load, or complete message
screening. The F1 security and privacy constraints are also summarized in the
[F1 specification](https://github.com/bertuola/OpenDSC/blob/main/specs/001-peer-connectivity/spec.md#security-and-privacy-considerations).

## Deferred boundaries

- **F7 interop evidence** adds a local trust boundary around operator-supplied
  vendor hooks, private peer configuration, capture collection, and evidence
  publication. Hooks are invoked as argument vectors with bounded timeouts;
  configuration and raw evidence are kept in owner-only ignored run
  directories. The capture filter runs before persistence and rejects
  unprovable framing. Sanitized logs reduce publication risk; the planned
  current-run artifact allowlist is not yet implemented. These helpers do not
  prove commercial peer independence, vendor authorization, physical network
  isolation, or that a trusted runner is uncompromised. Do not expose vendor
  credentials or lab access to untrusted revisions. The complete lab
  lifecycle, trusted CI workflow, commercial runs, and evidence-publication
  gate remain unaccepted.
- **F9** TLS remains blocked and is not enabled. TLS would not by itself
  establish application-level authorization or safe resource limits.
- **F12** implements partner screening and independent role selection in
  part. Production S6a/S6d dictionary decoding, full request/answer validation,
  proven modifications and full local acceptance remain open. Its specified
  peer-level `non_strict` validator-tolerance mode is not implemented; until
  then it provides no runtime bypass. F3's minimum envelope checks and opaque
  relay are not a substitute for those protections.
- **F10** runtime configuration is implemented in part and remains
  unaccepted. Bootstrap listener capacity is cold; explicit updates do not
  watch files or add a remote management interface.
- **F4** implements the nested, masked JSON log contract locally and delegates
  retention to host journald policy; it does not add file rotation. F17 owns
  metrics, packet capture and tracing. F1/F2, Linux deployment and release
  gates remain independent and open.
- **F5** implements local alarm state, transition history, event logging and
  Linux startup gating. Windows F5 is explicitly disabled. Persistent sampler
  installation is operator-provisioned; this work does not claim reboot,
  slow-storage or full feature acceptance.
- Authentication/authorization for future management interfaces belongs to
  those interfaces' implementing features. No management interface exists in
  F1. Rate limiting and broader resource quotas are not claimed as implemented
  by any current F1 control.

## F14 topology-hiding key and mapping boundary

Pseudonym keys and durable mappings are sensitive topology material. Key
files use service-account-only `0600` permissions and protected `0700`
parents; mappings are stored outside operational JSON and never include
subscriber payload. Logs may expose bounded partner/internal-host/pseudonym
diagnostics, but never key bytes or application payload.

An unavailable, malformed, expired, or wrong-partner pseudonym is fail-closed:
it cannot select or deliver to an internal destination. Protected backup and
restore must keep mappings and referenced keys consistent; key loss makes
dependent pseudonyms unresolvable rather than producing a replacement or
fallback identity.

## Evidence maintenance

The [F1 peer tests](https://github.com/bertuola/OpenDSC/blob/main/test/peer/opendsc_peer_SUITE.erl) cover unknown and
mismatched inbound peers, wrong direction, duplicate admission, capabilities
timeouts, and request-rejection privacy. The [F1 implementation evidence](https://github.com/bertuola/OpenDSC/blob/main/specs/001-peer-connectivity/quickstart.md#local-implementation-evidence)
records the locally exercised acceptance results and its explicit T051 waiver.
F3 routing tests add forwarding/negative-envelope/privacy contracts using a
test-only TS 29.272 V19.6.0 dictionary; test presence is not acceptance evidence.
F2's bounded generated-input tests are tracked separately; this model must be
reconciled with their measured coverage and counterexamples before the F2
documentation gate is accepted.

## F15 management boundary (in progress)

The separately built management service is disabled by default. With `auth`
`"token"` it binds only after provisioned F10 authority and native audit
recovery (plus validated TLS when `scheme` is `https`). The default `auth`
`"none"` lets any client that reaches the listener read viewer resources
(peers, routes, policies, alarms, metrics) without a token or audit record;
privileged operations still require a token and audit. Use `"token"` whenever
the listener is reachable by untrusted clients. Plain HTTP is restricted to
loopback and rejects bearer headers; non-loopback binds require HTTPS. The first
administrator is provisioned only in a protected initial seed before startup;
the trusted local `opendsc_config:provision_administrator/2` entry point is
blocked with `audit_unavailable`. There is no bootstrap REST route, built-in
token or password. Runtime credential-change commands and management mutation
adapters remain incomplete; do not assume administrators can currently create
users or tokens through HTTP or CLI.

| Role | Permitted operation classes |
|---|---|
| viewer | Configuration, peer/live-status, version, alarm, backup-metadata and health reads |
| operator | Viewer operations, alarm acknowledgement, credential-preserving rollback, masked capture start and authoritative-owner masked stop when F17 exists |
| administrator | All changes, users/tokens, backup/restore, audit history, key operations and explicitly bounded unmasked captures when their providers exist |

The exact operation matrix is maintained in
`specs/015-management-api-cli/contracts/operations.md`.
User listing, key metadata and audit history are administrator-only audited
reads, not ordinary viewer reads. Health still requires authentication.
Viewer/operator self-escalation is denied before effects. Authentication reads
current F10 authority for every request and again inside audit admission;
the manager atomically rechecks mutations. Role changes, disabling and
revocation do not depend on an adapter credential cache. Final enabled
administrator/credential protections remain native invariants.

Only native F10 generates opaque secrets and stores their digests. The approved
exception to secret-free responses is one-time administrator TLS create/rotate
delivery, with no-store caching. User views, exports, diagnostics and audit
envelopes expose neither secrets nor digests. An unsuccessful synchronized
outcome suppresses secret delivery and reports uncertainty; it does not prove
the credential was not created and must not trigger automatic replay.
The CLI accepts exactly one environment/file credential source. Input files are
descriptor-verified, process-user owned, single-link and mode 0600. Before
issuance, a private staging directory and atomic hard link reserve a new
mode-0600 output without a readable pre-chmod window or overwriting an existing
path. Delivery synchronizes the file; failures preserve uncertainty without
printing the secret or replaying issuance. The pinned Mint HTTPS client sends
encoded identifiers unchanged rather than normalizing them into another
route. It verifies trust/hostname, bounds headers and bodies, shares one
connect/send/receive deadline, and never follows redirects or retries.
Complete native-provider and deployed-release CLI acceptance remain gated.

Credential-changing rollback requires manager-atomic administrator authority,
even for a token whose historical role was administrator. Native encrypted F11
backups preserve credential authority. Offline restore therefore reinstates
the backup's roles and digests: a since-revoked token can become valid again
and a newer token can disappear. Reassess access after restoring an older
backup. The online manager must be stopped before F11 restore; no unsafe live
restore is introduced.

Privileged actions require synchronized native audit intent/outcome, separately
retained from operational request/denial logs. Ordinary authenticated reads
remain independent of audit availability. Test writers and captured JSON
events prove adapter ordering/privacy, not host journal durability. Deployment
still requires the isolated proof's namespace/broker permissions and release
acceptance; shared-host configuration is not changed by management tests.

F14 topology-hiding implementation is present; its full acceptance remains
open pending standards traceability and the complete acceptance sequence. F17
now has a core capture provider and role/audit-checked F15 start/stop adapters.
Captures use a required finite quota, protected local files, bounded
expiry/retention, restart cleanup and payload-free lifecycle events. Masked
capture is default; unmasked subscriber-ID capture is administrator-only,
requires an explicit bounded duration and audit admission, and never disables
authentication-material zeroing. Native TCP/SCTP decoding remains a required
acceptance gate and is not claimed when `tshark` is unavailable.

F17 metrics are served on the authenticated management TLS listener with
viewer access; labels are constrained to configured values and fixed result
classes. Tracing uses manual allowlisted attributes and an optional protected
HTTPS OTLP endpoint with a deployment environment-secret reference. The
bounded asynchronous exporter may lose spans on failure, but must not block or
change Diameter behavior. Subscriber identifiers, raw Session-Id, AVP values,
payloads, endpoint addresses and credentials are excluded from trace and metric
data. The Session-Id hash remains correlation data, not anonymization. F17
whole-feature, native decode, Linux/release and ordered acceptance remain
open. TLS and bounded inputs are not management request-rate or aggregate-
concurrency limits.

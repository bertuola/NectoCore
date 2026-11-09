# Threat model

## Status and scope

This model covers F1 TCP peer connectivity, F3 realm relay routing, F4
structured logging and the locally implemented F5 alarm subsystem. F1/F2,
F5 Linux, and release acceptance remain open. It is an engineering threat model, not a penetration-test
report, a certification, or a claim of conformance to GSMA FS.19. FS.19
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
identifiers. The startup peer file, bootstrap configuration, local operating
system account, network path, remote peers, TCP bytes, CER/CEA identities, and
log destinations are separate trust boundaries.

OpenDSC does not store subscriber credentials. F3 now forwards opaque
application payloads between admitted peers through configured realm routes;
admission is not authorization of every command, subscriber or payload.
A peer able to reach the listener can consume transport and
protocol-processing resources before admission. An operator or deployment
mechanism that can alter the startup configuration can change the local
identity, listener, or set of expected peers and is therefore trusted.

## Threat themes and current controls

| Threat theme (informed by FS.19) | Current controls and evidence | Residual risk |
|---|---|---|
| Unauthorized peer or identity impersonation | Inbound admission requires the configured Origin-Host, Origin-Realm, and observed TCP source address to match one complete inbound peer entry. Outbound CEA identity is checked against its configured peer. Duplicate inbound connections do not displace an admitted peer. See [admission code](https://github.com/bertuola/OpenDSC/blob/main/src/peer/opendsc_registry.erl) and [peer integration tests](https://github.com/bertuola/OpenDSC/blob/main/test/peer/opendsc_peer_SUITE.erl). | Diameter identities and source addresses are not cryptographic credentials. A host able to spoof or control traffic from an allowed address, or compromise an allowed peer, may impersonate it. Shared addresses are allowed when the full identity match is distinct. There is no TLS channel or certificate validation in F1. |
| Malformed or policy-inappropriate signaling | OTP Diameter performs framing/decoding. F1 admission remains unchanged. F3 validates the minimum base routing envelope and excludes own/source/visited loops before forwarding to exactly one admitted usable application-eligible peer. Protocol errors retain precedence. See the [request boundary](../development/event-processing.md) and routing tests. | Relaying expands the forwarding trust boundary. Opaque payloads may contain malicious or unauthorized application data; no subscriber, command or application-specific mandatory-AVP screening is implemented. Decoding consumes resources before rejection. FS.19 screening remains deferred. |
| Peer-file tampering or parser input abuse | Bootstrap values and peer entries are validated; unknown peer fields and duplicate identifiers/hosts are rejected, invalid entries are skipped, and malformed whole-file JSON or structure fails startup. Diagnostics report validation categories rather than raw entries. See [configuration validation](https://github.com/bertuola/OpenDSC/blob/main/src/opendsc_config.erl) and [configuration reference](../configuration.md). | The file is read and decoded as a whole at startup. F1 imposes no application-level file-size, nesting-depth, peer-count, or identifier-length ceiling for every field. Filesystem ownership, permissions, integrity, backup, and safe deployment of the file are operational responsibilities. A compromised writer can change the accepted peer set. |
| Resource exhaustion and connection churn | Capabilities exchange has a configured deadline (5 seconds by default); watchdog and reconnect behavior use bounded protocol timers; stop uses a shared bounded DPA shutdown budget. Startup and peer validation failures are explicit. | F1 has no application-level connection-rate limit, concurrent-connection cap, or per-source quota. Reachable clients can consume TCP, Diameter, scheduler, and memory resources before timeout or rejection. Timer bounds do not constitute denial-of-service protection. |
| Information disclosure or log injection | Events use one nested registry/allowlist, declared sensitivity classes and a Logger safety filter. IMSI/MSISDN/IP values are partially masked; missing prefix metadata omits the value. Authentication and subscriber-profile material, raw Session-Id, arbitrary report payloads and non-report strings are not serialized. F3 continues to record only SHA-256 Session-Id hashes and safe routing context. Telemetry uses configured peer ids and bounded application/command categories. See the [event catalogue](../operations/log-events.md) and [event processing guide](../development/event-processing.md). | Hashes allow correlation and are not anonymity or credentials. Validated network identities remain untrusted data. Restrict log access and host-managed journald retention; the application adds no rotating-file sink or retention policy. No centralized access control, trace/exporter or Linux deployment acceptance is claimed. |
| Alarm-history disclosure, tampering or loss | F5 stores bounded transition history in an explicitly configured Linux path outside the release, validates mount aliases, uses private file/directory permissions and exposes filtered history only through the in-node API. Durable records omit operator identity and acknowledgement state; logs hash disk mount identities and do not include raw paths. | The operator must exclusively control the directory under the OpenDSC OS identity and keep privileged mount topology fixed. OTP cannot prevent a same-UID or privileged actor from racing file operations. History queries expose managed-object identities to authorized in-node callers. Windows F5 is disabled; persistent-service, reboot, slow-storage and full F5 acceptance remain open. |

## F3 forwarding boundary

Routes are immutable startup configuration. Only retained valid peer ids can
be referenced, and the first valid canonical realm wins. Missing routes do not
infer permission from peer realm; unknown realms give 3003. The registry remains
the sole admission/association owner. Candidate selection also checks public
Diameter connection `watchdog=okay` and exchanged Auth/Acct/Vendor-Specific
AppIds or Relay support; explicit peer options do not guarantee eligibility.
Source/visited/unusable targets give 3002 with no alternate. Own Route-Record
loops give 3005 before realm lookup. These controls are not cryptographic
authentication, rate limiting or complete authorization.

The approved public Diameter call adapter preserves opaque AVPs and ordered
Proxy-Info, appends the immediate exchanged sender's Route-Record and restores
the incoming answer hop. OTP owns encoding, hop generation, transactions and
the 5000ms answer timeout. No custom codec, session store or hop table is added.
Target answers, including errors, remain opaque. A send-intent event is not
proof of delivery, and bounded timeouts do not cap concurrent request volume.
There is no duplicate cache, failover or resource-exhaustion guarantee.

The operational file remains trusted and read as a whole; route counts/file
size are not deployment sizing limits. Protect configuration ownership and
transport paths. S6a/S6d test fixtures use synthetic data only and must never be
replaced with production subscriber/authentication material.

These controls reduce specific risks but do not establish peer authenticity,
confidentiality, availability under hostile load, or complete message
screening. The F1 security and privacy constraints are also summarized in the
[F1 specification](https://github.com/bertuola/OpenDSC/blob/main/specs/001-peer-connectivity/spec.md#security-and-privacy-considerations).

## Deferred boundaries

- **F9** adds TLS transport protections. It is not present in F1 and will not
  by itself establish application-level authorization or safe resource limits.
- **F12** owns the later Diameter message-screening policy informed by FS.19.
  F3's minimum envelope checks and opaque relay are not a substitute for that policy.
- **F10** adds runtime configuration behavior; until then the peer file and
  bootstrap configuration are read at startup.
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

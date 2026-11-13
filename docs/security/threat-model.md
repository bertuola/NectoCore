# Threat model

## Status and scope

This model covers F1 TCP peer connectivity, F3 relay routing, F4 structured
logging, the locally implemented F5 alarm subsystem, and the F6 routing
implementation with focused OTP 29.1.2 verification, plus F10 configuration
work in progress. F10, Linux/release and independent interoperability
acceptance remain open. It is an engineering threat model, not a penetration-test report,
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
| Malformed or policy-inappropriate signaling | OTP Diameter performs framing/decoding. F1 admission remains unchanged. F3 validates the minimum base routing envelope; F6 adds route precedence and filters own/source/visited targets against admitted, watchdog-usable, application-eligible peers. Protocol errors retain precedence. See the [request boundary](../development/event-processing.md) and routing tests. | Relaying expands the forwarding trust boundary. Opaque payloads may contain malicious or unauthorized application data; no subscriber, command or application-specific mandatory-AVP screening is implemented. Decoding consumes resources before rejection. FS.19 screening remains deferred. F6 acceptance has not yet been verified. |
| Configuration tampering or parser input abuse | F10 validates complete candidates and startup sources through one schema; invalid entries, duplicate keys/identities and unresolved references reject the whole document. Stored versions use canonical digests, protected permissions and checked filesystem identities. Diagnostics omit raw documents and paths. See the [configuration reference](../configuration.md). | Digests detect corruption and inconsistent version content, not deliberate rewriting by a trusted owner. The operator must protect both the primary and state directories; same-UID or privileged actors remain within the trust boundary. The complete file is decoded in memory and aggregate file-size, peer-count and concurrency limits are not claimed. |
| Unauthorized or inconsistent runtime change | The core manager serializes writes against an expected active version. Requests capture one committed snapshot and compare peer definition revisions with registry-owned live admission; candidate-only and retired generations are denied. Dedicated inbound endpoints isolate removal, and an independent guard fences uncertain restoration. | The Erlang API trusts in-node callers and has no management authentication, authorization or audit identity. Wrong configuration by an authorized caller remains possible. Fatal fencing sacrifices availability when effects cannot be proven. Warm negative controls, independent interoperability and complete F10 acceptance are still open. |
| Lost, stale or unavailable configuration state | The manager separates active and acknowledged durable versions, retains last-known-good independently, and retries required persistence. Fallback does not automatically repair the primary; protected file replacement and digest checks detect common corruption/identity mismatches. | A successful apply can remain unpersisted and be lost after restart. A listener bind failure after source selection does not retry recovery. Same-UID/privileged replacement races and storage failure are not excluded. Alarm-support failure handling and the full storage/recovery fault matrix remain acceptance gates; do not treat an unavailable alarm as proof of healthy persistence. |
| Resource exhaustion and connection churn | Capabilities exchange has a configured deadline (5 seconds by default); watchdog and reconnect behavior use bounded protocol timers; stop uses a shared bounded DPA shutdown budget. Startup and peer validation failures are explicit. | F1 has no application-level connection-rate limit, concurrent-connection cap, or per-source quota. Reachable clients can consume TCP, Diameter, scheduler, and memory resources before timeout or rejection. Timer bounds do not constitute denial-of-service protection. |
| Information disclosure or log injection | Events use one nested registry/allowlist, declared sensitivity classes and a Logger safety filter. IMSI/MSISDN/IP values are partially masked; missing prefix metadata omits the value. Authentication and subscriber-profile material, raw Session-Id, arbitrary report payloads and non-report strings are not serialized. F3 continues to record only SHA-256 Session-Id hashes and safe routing context. Telemetry uses configured peer ids and bounded application/command categories. See the [event catalogue](../operations/log-events.md) and [event processing guide](../development/event-processing.md). | Hashes allow correlation and are not anonymity or credentials. Validated network identities remain untrusted data. Restrict log access and host-managed journald retention; the application adds no rotating-file sink or retention policy. No centralized access control, trace/exporter or Linux deployment acceptance is claimed. |
| Alarm-history disclosure, tampering or loss | F5 stores bounded transition history in an explicitly configured Linux path outside the release, validates mount aliases, uses private file/directory permissions and exposes filtered history only through the in-node API. Durable records omit operator identity and acknowledgement state; logs hash disk mount identities and do not include raw paths. | The operator must exclusively control the directory under the OpenDSC OS identity and keep privileged mount topology fixed. OTP cannot prevent a same-UID or privileged actor from racing file operations. History queries expose managed-object identities to authorized in-node callers. Windows F5 is disabled. Local Linux persistence, privacy, sampler-service/reboot, slow-storage and fault acceptance passed T025 on pinned OTP 29.1.2; production-deployment, hosted and release acceptance remain open. |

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

- **F9** TLS remains blocked and is not enabled. TLS would not by itself
  establish application-level authorization or safe resource limits.
- **F12** owns the later Diameter message-screening policy informed by FS.19.
  F3's minimum envelope checks and opaque relay are not a substitute for that policy.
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

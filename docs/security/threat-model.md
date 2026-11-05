# F1 threat model

## Status and scope

This model covers the F1 TCP peer-connectivity implementation as it exists in
the repository. It is an engineering threat model, not a penetration-test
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

F1 does not store subscriber credentials or route application requests.
Nevertheless, a peer able to reach the listener can consume transport and
protocol-processing resources before admission. An operator or deployment
mechanism that can alter the startup configuration can change the local
identity, listener, or set of expected peers and is therefore trusted.

## Threat themes and current controls

| Threat theme (informed by FS.19) | Current F1 controls and evidence | Residual risk |
|---|---|---|
| Unauthorized peer or identity impersonation | Inbound admission requires the configured Origin-Host, Origin-Realm, and observed TCP source address to match one complete inbound peer entry. Outbound CEA identity is checked against its configured peer. Duplicate inbound connections do not displace an admitted peer. See [admission code](https://github.com/bertuola/OpenDSC/blob/main/src/opendsc_registry.erl) and [peer integration tests](https://github.com/bertuola/OpenDSC/blob/main/test/opendsc_peer_SUITE.erl). | Diameter identities and source addresses are not cryptographic credentials. A host able to spoof or control traffic from an allowed address, or compromise an allowed peer, may impersonate it. Shared addresses are allowed when the full identity match is distinct. There is no TLS channel or certificate validation in F1. |
| Malformed or policy-inappropriate signaling | OTP Diameter performs protocol decoding. F1 rejects incomplete or mismatched peer admission and does not route application requests; valid requests receive 3002 while mandatory protocol errors retain precedence. See the [request boundary](../development/event-processing.md) and peer tests. | Decoding and protocol work occur before admission. Rejecting application requests is not a full command/AVP screening policy and does not prevent all malformed-message resource use. FS.19 screening rules are not implemented. |
| Peer-file tampering or parser input abuse | Bootstrap values and peer entries are validated; unknown peer fields and duplicate identifiers/hosts are rejected, invalid entries are skipped, and malformed whole-file JSON or structure fails startup. Diagnostics report validation categories rather than raw entries. See [configuration validation](https://github.com/bertuola/OpenDSC/blob/main/src/opendsc_config.erl) and [configuration reference](../configuration.md). | The file is read and decoded as a whole at startup. F1 imposes no application-level file-size, nesting-depth, peer-count, or identifier-length ceiling for every field. Filesystem ownership, permissions, integrity, backup, and safe deployment of the file are operational responsibilities. A compromised writer can change the accepted peer set. |
| Resource exhaustion and connection churn | Capabilities exchange has a configured deadline (5 seconds by default); watchdog and reconnect behavior use bounded protocol timers; stop uses a shared bounded DPA shutdown budget. Startup and peer validation failures are explicit. | F1 has no application-level connection-rate limit, concurrent-connection cap, or per-source quota. Reachable clients can consume TCP, Diameter, scheduler, and memory resources before timeout or rejection. Timer bounds do not constitute denial-of-service protection. |
| Information disclosure or log injection | Events use a fixed event registry and allowlisted fields; the JSON formatter serializes structured values rather than writing peer text as a log format string. Application request events contain command/application/result metadata, not AVPs, payload, Session-Id, or subscriber identifiers. Tests exercise synthetic sensitive values and the F1 privacy boundary; see the [event catalogue](../operations/log-events.md) and [event processing guide](../development/event-processing.md). | Claimed identities and peer metadata remain attacker-controlled strings and may be present in structured rejection events. Downstream log viewers and exporters must render them as data and control access to logs. F1 does not provide log retention, rotation, or centralized-access controls. |

These controls reduce specific risks but do not establish peer authenticity,
confidentiality, availability under hostile load, or complete message
screening. The F1 security and privacy constraints are also summarized in the
[F1 specification](https://github.com/bertuola/OpenDSC/blob/main/specs/001-peer-connectivity/spec.md#security-and-privacy-considerations).

## Deferred boundaries

- **F9** adds TLS transport protections. It is not present in F1 and will not
  by itself establish application-level authorization or safe resource limits.
- **F12** owns the later Diameter message-screening policy informed by FS.19.
  F1's request-rejection boundary is not a substitute for that policy.
- **F10** adds runtime configuration behavior; until then the peer file and
  bootstrap configuration are read at startup.
- **F4** and **F17** own later logging/privacy and observability work,
  respectively. F1 does not promise log retention, rotation, metrics, or
  tracing.
- Authentication/authorization for future management interfaces belongs to
  those interfaces' implementing features. No management interface exists in
  F1. Rate limiting and broader resource quotas are not claimed as implemented
  by any current F1 control.

## Evidence maintenance

The [F1 peer tests](https://github.com/bertuola/OpenDSC/blob/main/test/opendsc_peer_SUITE.erl) cover unknown and
mismatched inbound peers, wrong direction, duplicate admission, capabilities
timeouts, and request-rejection privacy. The [F1 implementation evidence](https://github.com/bertuola/OpenDSC/blob/main/specs/001-peer-connectivity/quickstart.md#local-implementation-evidence)
records the locally exercised acceptance results and its explicit T051 waiver.
F2's bounded generated-input tests are tracked separately; this model must be
reconciled with their measured coverage and counterexamples before the F2
documentation gate is accepted.

# Monitoring

**Status:** F4 structured logging is implemented locally. Metrics, tracing, and
packet-capture export are not implemented; F17 owns exporters and broader
monitoring. This does not close F1/F2 or Linux/release acceptance.

## Current behavior

F1 provides structured lifecycle and configuration logs; F3 adds safe routing
events and a telemetry 1.4.2 send-intent hook; F4 adds nested privacy-safe logs,
route-unreachable transition events and a complete sensitivity catalogue.
OpenDSC does not expose a
metrics endpoint, distributed tracing, or packet-capture export. Logs are not
a peer-state query or a substitute for those deferred observability features.

## F3 routing observations

`diameter.routing.forwarded` is debug send intent. The default application
primary level is info, so it is intentionally filtered. It does not establish
wire delivery, an answer or HSS success. `diameter.routing.rejected` is warning
and reports a local routing failure exactly once; send intent may precede a
late failure. See the [event catalogue](log-events.md).

The telemetry event `[opendsc, routing, forwarded]` carries only measurement
`#{count => 1}` and metadata `#{peer_id => ConfiguredTargetId,
application => s6a | other, command => ulr | air | other}`. `s6a` represents
16777251 (including S6d); ulr/air mean commands 316/318 only in that application.
Peer ids come from retained configuration. No session/hash, network identity,
numeric application/command, payload or arbitrary label is exported.
There is no installed exporter, metrics endpoint or per-session tracing.

Logs include lowercase SHA-256 Session-Id hashes for correlation, never the
raw Session-Id. IMSI/MSISDN/IP values are partially masked; authentication and
subscriber-profile data are never logged. Treat hashes and validated identities
as sensitive operational metadata: restrict access and configure host journald
retention. The application adds no rotating-file sink or unmasked mode; hashing
is not anonymity.

## Deferred to F17

F17 will define supported metrics, bounded labels, tracing, capture controls,
privacy protections, and retention. Do not infer subscriber-level monitoring
or production observability from the current log events.

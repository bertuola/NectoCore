# F1 troubleshooting

F1 exposes peer and configuration diagnostics as structured JSON log events.
It has no peer-status API, alarm manager, health endpoint, metrics interface,
or packet-capture facility. Do not infer a healthy peer from a running OTP
application alone.

| Symptom or event | Checks and action |
| --- | --- |
| `config.bootstrap_invalid` | Check the named bootstrap setting in the release configuration against the [configuration reference](../configuration.md). Startup is rejected; the event reports a category, not the raw configuration value. |
| `config.peers_file_missing` | Check `peers_file` and the process working directory. Startup continues with an empty peer set, so no outbound attempts or configured inbound identity matches should be expected. |
| `config.peers_file_read_failed` or `config.peers_file_invalid` | Check file access and JSON root/`peers` structure. These whole-file failures prevent startup; individual invalid entries use a warning instead. |
| `config.peer_invalid` | Use the one-based `index`, `field`, and `reason` to correct that entry. It was skipped; other valid entries remain available. No raw entry is logged. |
| `listener_start_failed` or `transport_start_failed` in `diameter.integration.error` | Check the configured literal listen address and port, address-family support, and whether the port is already in use. Listener readiness is awaited; registration alone is not treated as a successful bind. |
| `diameter.peer.admission_rejected` | Compare the exchanged Origin-Host/Realm, configured direction, and actual TCP source address. `wrong_direction`, `identity_mismatch`, and `unknown_address` describe distinct checks. A duplicate live inbound connection is closed while the existing one remains. |
| `diameter.peer.capx_timeout` | Use `direction` to distinguish inbound CER wait from outbound CEA wait. Check TCP reachability and the remote Diameter identity; the event includes the configured deadline. |
| `diameter.peer.connect_failed` or `diameter.peer.reconnect_scheduled` | Check the configured outbound literal address/port and network reachability. Retry timing fields describe OTP's timer duration and observed publication time, not an exact timer-rearm timestamp. |
| `diameter.peer.down` or a watchdog transition | Review `reason`, previous/new state, peer identity provenance, and endpoint fields. Check the remote peer and path before changing configured watchdog/connect timers. |
| `diameter.peer.dpa_timeout` | The peer did not return the matching DPA before the configured per-peer deadline. Check the peer's shutdown handling and correlate Hop-by-Hop/End-to-End behavior using the peer's own diagnostics; do not treat timeout cleanup as graceful acknowledgement. |
| `diameter.integration.error` during stop | Treat a returned `{error, Reason}` as a failed or forced shutdown, not success. Use its bounded-lifecycle `reason` and related peer events to diagnose the failure. |

Use the [event catalogue](log-events.md) to interpret fields and nulls. Log
context intentionally excludes AVP values and application payloads. Do not
enable ad-hoc payload logging or publish captured traffic containing subscriber
data as a troubleshooting shortcut.

## Deferred diagnostics

F5 adds alarms and operator actions; F11 adds readiness and service-manager
integration; F15 adds management/status APIs; F17 adds metrics, packet capture,
and tracing. Until those increments are delivered, structured logs are the
supported diagnostic view and there is no remote status command to invoke.

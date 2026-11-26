# Troubleshooting

F1/F3/F4/F5/F6 expose peer, configuration, routing, alarm and route-availability
diagnostics as structured JSON log events. F5 is implemented locally, but its
persistent-service/reboot, slow-storage, full-suite, Linux and release
acceptance remain open. OpenDSC has no peer-status API, health endpoint,
metrics interface or packet-capture facility. Do not infer a healthy peer from
a running OTP application alone.

| Symptom or event | Checks and action |
| --- | --- |
| `config.bootstrap_invalid` | Check the named bootstrap setting in the release configuration against the [configuration reference](../installation.md#configuration-reference). Startup is rejected; the event reports a category, not the raw configuration value. |
| `config.diameter_file_read_failed` | The primary configuration file is missing or unreadable and no last-known-good copy was usable, so startup was refused. Check `diameter_file`, its permissions and its protected location using the `reason` category; the path is not logged. |
| `config.diameter_file_invalid` | The primary configuration could not be decoded or validated and no last-known-good copy was usable, so startup was refused. Correct the whole document using the `reason` category; one invalid entry rejects the complete document. |
| `config.peer_invalid` | Use the one-based `index`, `field`, and `reason` to correct that entry. It was skipped; other valid entries remain available. No raw entry is logged. |
| `config.route_invalid` | Correct the indexed entry using bounded `field`/`reason`; index 0 identifies `default_route`. Check relay action, exact retained peer IDs, duplicate candidates, four-candidate named-pool limit, timeout 100..5000 ms, boolean `on_timeout` and distinct Result-Codes 3000..5999. Same-key AVP rules must differ, with the unconditional catch-all last. `invalid_avp_match` means dictionary/type/selector compilation failed; check the supported exact Application-Id and expression limits without logging literals. A skipped peer cannot be a route target. |
| `config.routes_loaded` | Compare retained/skipped route counts with configuration. Omitted routes and default route mean no configured fallback, not inference from peer realms. Changes require restart. This event is absent for a missing file. |
| `listener_start_failed` or `transport_start_failed` in `diameter.integration.error` | Check the configured literal listen address and port, address-family support, and whether the port is already in use. Listener readiness is awaited; registration alone is not treated as a successful bind. |
| `diameter.peer.admission_rejected` | Compare the exchanged Origin-Host/Realm, configured direction, and actual TCP source address. `wrong_direction`, `identity_mismatch`, and `unknown_address` describe distinct checks. A duplicate live inbound connection is closed while the existing one remains. |
| `diameter.peer.capx_timeout` | Use `direction` to distinguish inbound CER wait from outbound CEA wait. Check TCP reachability and the remote Diameter identity; the event includes the configured deadline. |
| `diameter.peer.connect_failed` or `diameter.peer.reconnect_scheduled` | Check the configured outbound literal address/port and network reachability. Retry timing fields describe OTP's timer duration and observed publication time, not an exact timer-rearm timestamp. |
| `diameter.peer.down` or a watchdog transition | Review `reason`, previous/new state, peer identity provenance, and endpoint fields. Check the remote peer and path before changing configured watchdog/connect timers. |
| `diameter.realm.unreachable` | The previously usable configured realm route became unavailable. Check the named `msg.destination_realm`, `impact.realms_without_route`, peer id and connection/retry context; reconnecting the route peer allows a later outage to emit a new transition. |
| `diameter.peer.dpa_timeout` | The peer did not return the matching DPA before the configured per-peer deadline. Check the peer's shutdown handling and correlate Hop-by-Hop/End-to-End behavior using the peer's own diagnostics; do not treat timeout cleanup as graceful acknowledgement. |
| `diameter.integration.error` during stop | Treat a returned `{error, Reason}` as a failed or forced shutdown, not success. Use its bounded-lifecycle `reason` and related peer events to diagnose the failure. |
| `diameter.routing.rejected`, 3003 `unknown_realm` | No exact/AVP, wildcard or default rule matched. Check the case-insensitive realm, Application-Id and ordered AVP rules; absent, undecodable or regex-limit values may not match. An unavailable direct peer can fall through to these rules. Do not dump AVPs to diagnose matching. |
| Routing 3005 `own_loop` | Correct the network loop. An own identity in Route-Record takes precedence over an unknown realm; do not strip records to bypass protection. |
| Routing 3002 | Check local destination, source/visited exclusion, admitted ownership, watchdog and exchanged AppIds, not just TCP. A matched pool with no eligible peer stops without lower-tier fallback. Connection failures allow alternates; timeout retries require `on_timeout`. Direct-host timeout/error answers do not retry. Each attempt defaults to 1000 ms (100..5000), including legacy routes, without a total deadline. Initial timeout/connection exhaustion gives 3002; initial configured Result-Code exhaustion preserves its first error answer. |
| Minimum-envelope 5005/5009/5004 | Correct missing required identities, duplicate singleton routing AVPs or malformed identities at the sender. These are protocol-validation errors, not missing routes or S6a payload validation. |
| `diameter.routing.forwarded` | Debug send intent only; filtered by default info logging. It does not prove delivery or success and may precede a late warning after the configured per-attempt timeout. |
| `diameter.routing.selected` / `diameter.routing.failover` | Selection is debug with peer/tier/priority; failover is info only when an alternate starts, with bounded reason and optional numeric Result-Code. Check weights, eligibility and route policy. Answer retries require E plus an exact configured base code, never Experimental-Result. Alternates set T; these events do not prove delivery. |

Use the [event catalogue](log-events.md) to interpret nested paths, sensitivity
classes and explicit nulls. Timestamps are UTC RFC 3339 `ts` values with six
fractional digits. Log context includes safe headers and a SHA-256 Session-Id
hash, never raw Session-Id or application payloads. IMSI, MSISDN, IPv4 and IPv6
are partially masked; missing prefix metadata omits the value. Authentication
and subscriber-profile data are never logged. Retention is the host's journald
policy; OpenDSC adds no file sink, rotation or unmasked mode. Do not enable
ad-hoc payload logging or publish captured traffic containing subscriber data.

## Deferred diagnostics

F5 adds alarms and operator actions; F11 adds readiness and service-manager
integration; F15 adds management/status APIs; F17 adds metrics, packet capture,
and tracing. Until those increments are delivered, structured logs are the
supported diagnostic view and there is no remote status command to invoke.

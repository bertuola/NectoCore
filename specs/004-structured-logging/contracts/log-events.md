# F4 Structured Log Contract

## JSON event envelope

Every emitted line is one JSON object. The logger output shape is versioned by
this atomic F4 migration; there is no duplicate flat-field schema:

```json
{
  "ts": "2026-11-06T14:00:00.123456Z",
  "level": "warning",
  "event": "diameter.peer.down",
  "node": "opendsc@node",
  "service": "opendsc",
  "local": {"origin_host": null, "origin_realm": null},
  "peer": {"id": null, "origin_host": null, "origin_realm": null,
           "identity_source": null, "configured_origin_host": null,
           "configured_origin_realm": null, "vendor_id": null,
           "product_name": null, "applications": null, "role": null,
           "direction": null},
  "transport": {"protocol": null, "local_address": null, "local_port": null,
                "remote_address": null, "remote_port": null},
  "state": {"from": null, "to": null},
  "reason": {"category": null, "detail": null, "deadline_ms": null,
             "disconnect_cause": null},
  "connection": {"uptime_ms": null, "reconnect_attempt": null,
                 "timer_kind": null, "timing_kind": null,
                 "delay_min_ms": null, "delay_max_ms": null,
                 "scheduling_anchor": null, "observed_at_ms": null},
  "msg": {"route_peer_id": null, "session_id_hash": null,
          "hop_by_hop_id": null, "end_to_end_id": null,
          "command_code": null, "application_id": null,
          "message_origin_host": null, "destination_realm": null,
          "result_code": null},
  "impact": {"realms_without_route": null},
  "details": {}
}
```

Field meanings and sensitivity classes for all context and event-specific
fields are generated from `opendsc_log_events`. Unknown fields are discarded.
No arbitrary logger report, payload, raw Session-Id, authentication material,
subscriber-profile data, or process state is serialized.

## Timestamp

`ts` is UTC RFC 3339 with six fractional digits, e.g.
`2026-11-06T14:00:00.123456Z`. It is derived from OTP Logger's microsecond
system-time metadata; absent/invalid metadata uses the current system time.
The legacy numeric `timestamp` field is not emitted.

## Privacy

IMSI, MSISDN, IPv4 UE addresses and IPv6 UE addresses use the partial masks
defined in project-plan section 9.10. Sensitive prefix-length hints are never
serialized; values without required hints are omitted/suppressed. There is no
configuration for unmasked logging. F3's `msg.session_id_hash` remains a
lowercase SHA-256 digest; no raw Session-Id is accepted in the log envelope.

## Event semantics

- `diameter.realm.unreachable` is emitted once on the route peer's transition
  from usable to unavailable, and once again only after recovery followed by
  a new outage. Its `impact.realms_without_route` and peer context identify
  the configured realm and peer.
- `diameter.peer.up`/`diameter.peer.down` retain existing trigger and
  identity provenance. `connection.uptime_ms` and
  `connection.reconnect_attempt` are explicit null when unknown.
- `runtime.sasl`, `runtime.os_mon` and `runtime.report` contain only approved
  classification/context. Crash reason details are omitted unless explicitly
  allowlisted and classified safe.

## Retention

The application installs no rotating-file handler. Hosts may route the
existing OTP Logger output to journald; retention and deletion follow the
host's journald configuration. The application does not prescribe a duration.

# F4 Event Data Model

## Structured event

The formatter's JSON object is the stable operator-facing contract. The event
registry supplies an allowlist and sensitivity class for every field. Unknown
input fields are never copied to output.

| Output path | Meaning | Sensitivity |
|---|---|---|
| `ts` | UTC RFC 3339 timestamp with six fractional digits | operational |
| `level`, `event`, `node`, `service` | Stable severity/name and runtime identity | operational |
| `local.origin_host`, `local.origin_realm` | Configured local Diameter identity | network identity |
| `peer.id` | Configured peer identifier | configured identifier |
| `peer.origin_host`, `peer.origin_realm` | Exchanged or configured peer identity | network identity |
| `peer.identity_source`, `peer.configured_origin_host`, `peer.configured_origin_realm` | Peer identity provenance and expected identity | operational/network identity |
| `peer.vendor_id`, `peer.product_name`, `peer.applications`, `peer.role`, `peer.direction` | Bounded peer metadata and direction | operational |
| `transport.protocol`, `transport.local_address`, `transport.local_port`, `transport.remote_address`, `transport.remote_port` | Observed transport and endpoints | protocol / UE address when explicitly classified |
| `state.from`, `state.to` | Peer state transition | operational |
| `reason.category`, `reason.detail`, `reason.deadline_ms`, `reason.disconnect_cause` | Bounded event reason/context | operational |
| `connection.uptime_ms`, `connection.reconnect_attempt`, `connection.timer_kind`, `connection.timing_kind`, `connection.delay_min_ms`, `connection.delay_max_ms`, `connection.scheduling_anchor`, `connection.observed_at_ms` | Connection lifecycle and retry context | operational |
| `msg.route_peer_id`, `msg.session_id_hash`, `msg.hop_by_hop_id`, `msg.end_to_end_id`, `msg.command_code`, `msg.application_id`, `msg.message_origin_host`, `msg.destination_realm`, `msg.result_code` | Safe message/routing context; no payload | configured identifier / derived correlation / protocol metadata / network identity |
| `impact.realms_without_route` | Configured realms whose single route peer is unavailable | configured network identity |
| `details.*` | Allowlisted event-specific settings, counts, indexes, categories and identifiers | Per-field registry class |

Every stable object above is present in output with explicit `null` values for
unavailable fields; `details` is an object containing only fields defined for
that event. The F3 Session-Id field is `msg.session_id_hash` only, never
`msg.session_id`.

## Sensitivity classes

| Class | Handling |
|---|---|
| `operational` | Emit validated scalar, enum, bounded list, or explicit null. |
| `configured_identifier` | Emit only a value taken from validated configuration (for example peer ID). |
| `network_identity` | Emit the validated/escaped identity; never substitute untrusted or unrelated values. |
| `protocol_metadata` | Emit bounded numeric/enum protocol context only. |
| `derived_correlation` | Emit only the derived F3 SHA-256 Session-Id hash. |
| `imsi` | Partially mask, retaining MCC+MNC; requires private MNC-length metadata. |
| `msisdn` | Partially mask, retaining country code; requires private country-code-length metadata. |
| `ue_ipv4` | Retain only the first two octets; mask the last two. |
| `ue_ipv6` | Retain only the first 48 bits; mask/zero the remaining bits. |
| `never_log` | Suppress the value and reject/suppress a report that attempts to include it; applies to authentication material, subscriber-profile data, raw Session-Id, payload and arbitrary process state. |

Private prefix-length hints are validation metadata and MUST NOT appear in
output. If an identifier lacks valid prefix metadata, suppress its value
rather than guessing. There is no unmasked mode. Current event definitions do
not add subscriber AVPs to the production event allowlist.

## Route availability state

Each configured F3 realm maps to exactly one retained peer. For each route,
the registry tracks:

| State | Meaning |
|---|---|
| `reachable` | The configured route peer has an admitted usable Diameter association. |
| `unreachable` | No usable association exists after the route previously became reachable. |

Transition `reachable -> unreachable` emits exactly one
`diameter.realm.unreachable` event with the affected configured realm and
peer context. Repeated terminal/watchdog observations in that outage do not
re-emit. Transition back to `reachable` resets the outage guard. A peer that
never became usable does not create an outage event. This event is diagnostic
only; it does not select another route or raise an F5 alarm.

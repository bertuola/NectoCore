# Log event catalogue

Generated from `opendsc_log_events`; do not edit by hand. This catalogue describes the implemented F1 lifecycle and F3 routing events; acceptance remains separately recorded.

## Common context

Every event carries these context fields. Values unavailable for a particular event are `null`; configured and exchanged identities retain separate provenance.

| Field | Meaning |
| --- | --- |
| `node` | OTP node name. |
| `service` | OpenDSC service identity. |
| `origin_host` | Configured local Diameter Origin-Host. |
| `origin_realm` | Configured local Diameter Origin-Realm. |
| `peer_id` | Configured peer identifier, when associated. |
| `peer_origin_host` | Peer identity observed from CER/CEA or configuration, with provenance. |
| `peer_origin_realm` | Peer realm observed from CER/CEA or configuration, with provenance. |
| `identity_source` | Origin of the peer identity values, such as CER, CEA, or configuration. |
| `configured_origin_host` | Configured peer Origin-Host, retained separately from the exchanged identity. |
| `configured_origin_realm` | Configured peer Origin-Realm, retained separately from the exchanged identity. |
| `vendor_id` | Configured local Vendor-Id. |
| `product_name` | Configured local Product-Name. |
| `applications` | Diameter application identifiers associated with the connection. |
| `role` | Connection role, when known. |
| `direction` | Inbound or outbound connection direction, when known. |
| `local_address` | Actual local socket address, when available. |
| `local_port` | Actual local socket port, when available. |
| `remote_address` | Actual remote socket address, when available. |
| `remote_port` | Actual remote socket port, when available. |

## Events

### `config.bootstrap_invalid`

Invalid bootstrap configuration prevents startup.

**Level:** `error`

| Field | Meaning |
| --- | --- |
| `reason` | Validation failure category. |
| `setting` | Bootstrap setting that failed validation. |

### `config.peer_invalid`

A peer-file entry was skipped after validation failed.

**Level:** `warning`

| Field | Meaning |
| --- | --- |
| `field` | Invalid field name, when known. |
| `index` | One-based peer entry index. |
| `path` | Configured peer-file path. |
| `reason` | Validation failure category. |

### `config.peers_file_invalid`

The peer file could not be decoded or has an invalid root structure.

**Level:** `error`

| Field | Meaning |
| --- | --- |
| `reason` | File parsing or structure failure category. |

### `config.peers_file_missing`

The configured peer file is missing; startup continues with no peers.

**Level:** `warning`

| Field | Meaning |
| --- | --- |
| `path` | Configured peer-file path. |

### `config.peers_file_read_failed`

The configured peer file could not be read and startup fails.

**Level:** `error`

| Field | Meaning |
| --- | --- |
| `path` | Configured peer-file path. |
| `reason` | Read failure category. |

### `config.peers_loaded`

Peer-file processing completed with retained and skipped entry counts.

**Level:** `info`

| Field | Meaning |
| --- | --- |
| `loaded` | Number of retained peer entries. |
| `path` | Configured peer-file path. |
| `skipped` | Number of skipped peer entries. |

### `config.route_invalid`

A route entry was skipped after validation failed.

**Level:** `warning`

| Field | Meaning |
| --- | --- |
| `field` | Invalid field name. |
| `index` | One-based route index. |
| `path` | Operational file path. |
| `reason` | Validation category. |

### `config.routes_loaded`

Operational routes loaded at startup.

**Level:** `info`

| Field | Meaning |
| --- | --- |
| `loaded` | Retained route count. |
| `path` | Operational file path. |
| `skipped` | Skipped route count. |

### `diameter.integration.error`

An OpenDSC/OTP integration or bounded-lifecycle operation failed.

**Level:** `error`

| Field | Meaning |
| --- | --- |
| `reason` | Integration failure category. |

### `diameter.peer.admission_rejected`

An inbound connection failed configured identity, direction, or duplicate admission.

**Level:** `warning`

| Field | Meaning |
| --- | --- |
| `reason` | Admission rejection category. |

### `diameter.peer.capx_timeout`

A peer did not complete the capabilities exchange before its deadline.

**Level:** `warning`

| Field | Meaning |
| --- | --- |
| `deadline_ms` | Capabilities deadline in milliseconds. |
| `direction` | Inbound CER wait or outbound CEA wait. |

### `diameter.peer.connect_failed`

A connection attempt failed.

**Level:** `warning`

| Field | Meaning |
| --- | --- |
| `reason` | Connection failure category. |

### `diameter.peer.connecting`

An outbound peer connection attempt began.

**Level:** `info`

No event-specific fields.

### `diameter.peer.down`

A peer connection reached its terminal down state.

**Level:** `warning`

| Field | Meaning |
| --- | --- |
| `new_state` | Terminal peer state. |
| `previous_state` | Peer state before termination. |
| `reason` | Termination category, when known. |
| `uptime_ms` | Connection uptime in milliseconds, when known. |

### `diameter.peer.dpa_timeout`

A sent DPR did not receive its matching DPA before the configured deadline.

**Level:** `warning`

| Field | Meaning |
| --- | --- |
| `deadline_ms` | DPA deadline in milliseconds. |
| `disconnect_cause` | DPR Disconnect-Cause value. |

### `diameter.peer.dpr_received`

A peer sent a Disconnect-Peer-Request.

**Level:** `info`

| Field | Meaning |
| --- | --- |
| `disconnect_cause` | Received DPR Disconnect-Cause value. |

### `diameter.peer.dpr_sent`

OpenDSC sent a Disconnect-Peer-Request during shutdown.

**Level:** `info`

| Field | Meaning |
| --- | --- |
| `disconnect_cause` | Sent DPR Disconnect-Cause value. |

### `diameter.peer.reconnect_scheduled`

OTP scheduled a peer retry after a connection or watchdog failure.

**Level:** `info`

| Field | Meaning |
| --- | --- |
| `attempt` | Observed retry attempt number, when known. |
| `delay_max_ms` | Upper bound of the OTP timer duration. |
| `delay_min_ms` | Lower bound of the OTP timer duration. |
| `observed_at_ms` | Registry monotonic observation time in milliseconds. |
| `scheduling_anchor` | Null when OTP's timer-rearm anchor is unavailable. |
| `timer_kind` | OTP timer responsible for the retry. |
| `timing_kind` | Exact or bounded timing classification. |

### `diameter.peer.up`

A peer completed capabilities exchange and became usable.

**Level:** `info`

| Field | Meaning |
| --- | --- |
| `new_state` | Admitted peer state. |
| `previous_state` | Peer state before admission. |
| `uptime_ms` | Connection uptime in milliseconds, when known. |

### `diameter.peer.watchdog`

OTP changed watchdog state for a peer; okay is informational and other transitions warn.

**Level:** `info` when `new_state=okay`; `warning` otherwise

| Field | Meaning |
| --- | --- |
| `new_state` | Observed watchdog state. |
| `previous_state` | Prior watchdog state, when known. |

### `diameter.request.invalid`

A malformed application request was rejected with its protocol validation result.

**Level:** `warning`

| Field | Meaning |
| --- | --- |
| `application_id` | Diameter application identifier. |
| `command_code` | Diameter command code. |
| `result_code` | Protocol validation result code. |

### `diameter.request.rejected`

A valid application request was rejected because F1 does not route application traffic.

**Level:** `warning`

| Field | Meaning |
| --- | --- |
| `application_id` | Diameter application identifier. |
| `command_code` | Diameter command code. |
| `result_code` | Returned Diameter result code. |

### `diameter.routing.forwarded`

A routed request reached the encoded send-intent point; not a delivery guarantee.

**Level:** `debug`

| Field | Meaning |
| --- | --- |
| `application_id` | Diameter application identifier. |
| `command_code` | Diameter command code. |
| `destination_realm` | Validated bounded Destination-Realm, or null. |
| `end_to_end_id` | Incoming End-to-End Identifier. |
| `hop_by_hop_id` | Incoming Hop-by-Hop Identifier. |
| `message_origin_host` | Validated bounded message Origin-Host, or null. |
| `route_peer_id` | Configured target peer id, when resolved. |
| `session_id_hash` | Lowercase SHA-256 of Session-Id bytes, or null. |

### `diameter.routing.rejected`

A request failed local routing, including a late call failure or answer timeout.

**Level:** `warning`

| Field | Meaning |
| --- | --- |
| `application_id` | Diameter application identifier. |
| `command_code` | Diameter command code. |
| `destination_realm` | Validated bounded Destination-Realm, or null. |
| `end_to_end_id` | Incoming End-to-End Identifier. |
| `hop_by_hop_id` | Incoming Hop-by-Hop Identifier. |
| `message_origin_host` | Validated bounded message Origin-Host, or null. |
| `reason` | Bounded routing failure category. |
| `result_code` | Returned result code. |
| `route_peer_id` | Configured target peer id, when resolved. |
| `session_id_hash` | Lowercase SHA-256 of Session-Id bytes, or null. |


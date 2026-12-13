# Log event catalogue

Generated from application-owned event providers; do not edit by hand. Values unavailable for an event are `null`. Configured and exchanged identities retain separate provenance.

## Field schema

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `actor_id` | `details.actor_id` | Authenticated user ID, or null when no identity is authenticated; at most 128 UTF-8 bytes without ASCII controls. | `configured_identifier` |
| `actor_role` | `details.actor_role` | Current viewer, operator or administrator role; null for an unauthenticated actor. | `operational` |
| `alarm_acknowledged` | `details.alarm_acknowledged` | Whether the alarm is acknowledged, or null for a replay. | `operational` |
| `alarm_event_type` | `details.alarm_event_type` | Alarm event type. | `operational` |
| `alarm_object_id` | `details.alarm_object_id` | Configured object identity or hashed local disk mount. | `configured_identifier` |
| `alarm_object_kind` | `details.alarm_object_kind` | Managed object category. | `operational` |
| `alarm_probable_cause` | `details.alarm_probable_cause` | Bounded probable cause. | `operational` |
| `alarm_replayed` | `details.alarm_replayed` | Whether this event replays retained alarm history. | `operational` |
| `alarm_severity` | `details.alarm_severity` | Current perceived severity. | `operational` |
| `alarm_transition_id` | `details.alarm_transition_id` | Stable opaque transition identifier in lowercase hexadecimal. | `operational` |
| `alarm_type` | `details.alarm_type` | Registered alarm type. | `operational` |
| `application_id` | `msg.application_id` | Diameter application identifier. | `protocol_metadata` |
| `applications` | `peer.applications` | Diameter application identifiers associated with the connection. | `operational` |
| `assoc_max_retrans` | `details.assoc_max_retrans` | Resolved maximum retransmissions per association. | `operational` |
| `attempt` | `connection.reconnect_attempt` | Observed retry attempt number, when known. | `operational` |
| `authentication_material` | `details.authentication_material` | Never emitted; authentication material is prohibited. | `never_log` |
| `avp_category` | `details.avp_category` | Bounded host-AVP category. | `operational` |
| `avp_code` | `details.avp_code` | Offending AVP code, when available. | `protocol_metadata` |
| `avp_vendor_id` | `details.avp_vendor_id` | Offending AVP vendor identifier, when available. | `protocol_metadata` |
| `backend_id` | `details.backend_id` | Configured backend identifier. | `configured_identifier` |
| `bound_device` | `transport.bind_device` | Linux interface or VRF device the socket is bound to, when configured. | `operational` |
| `capture_id` | `details.capture_id` | Core-generated capture identifier. | `derived_correlation` |
| `changes` | `details.changes` | Bounded counts of added, removed and changed peers/routes. | `operational` |
| `command_code` | `msg.command_code` | Diameter command code. | `protocol_metadata` |
| `configured_origin_host` | `peer.configured_origin_host` | Configured peer Origin-Host, retained separately from the exchanged identity. | `network_identity` |
| `configured_origin_realm` | `peer.configured_origin_realm` | Configured peer Origin-Realm, retained separately from the exchanged identity. | `network_identity` |
| `connection` | `connection` | Connection lifecycle and retry context object. | `operational` |
| `deadline_ms` | `reason.deadline_ms` | Capabilities deadline in milliseconds. | `operational` |
| `delay_max_ms` | `connection.delay_max_ms` | Upper bound of the OTP timer duration. | `operational` |
| `delay_min_ms` | `connection.delay_min_ms` | Lower bound of the OTP timer duration. | `operational` |
| `destination_realm` | `msg.destination_realm` | Configured realm whose route is unavailable. | `network_identity` |
| `details` | `details` | Allowlisted event-specific fields. | `operational` |
| `direction` | `peer.direction` | Inbound or outbound connection direction, when known. | `operational` |
| `disconnect_cause` | `reason.disconnect_cause` | Sent DPR Disconnect-Cause value. | `operational` |
| `duration_ms` | `details.duration_ms` | Finite duration in milliseconds. | `operational` |
| `end_to_end_id` | `msg.end_to_end_id` | Incoming End-to-End Identifier. | `protocol_metadata` |
| `event` | `event` | Stable structured event name. | `operational` |
| `event_id` | `details.event_id` | Random 32-character lowercase hexadecimal event ID used for journal receipt confirmation. | `derived_correlation` |
| `field` | `details.field` | Invalid field name, when known. | `operational` |
| `from_version` | `details.from_version` | Previous or currently active release SemVer. | `operational` |
| `heartbeat_ms` | `details.heartbeat_ms` | Resolved heartbeat interval in milliseconds. | `operational` |
| `hop_by_hop_id` | `msg.hop_by_hop_id` | Incoming Hop-by-Hop Identifier. | `protocol_metadata` |
| `identity_source` | `peer.identity_source` | Origin of the peer identity values, such as CER, CEA, or configuration. | `operational` |
| `impact` | `impact` | Operational impact context object. | `operational` |
| `imsi` | `details.imsi` | Partially masked IMSI; MCC and MNC are retained. | `imsi` |
| `imsi_mnc_digits` | `details.imsi_mnc_digits` | Private masking metadata; never emitted. | `never_log` |
| `index` | `details.index` | One-based peer or route entry index; 0 identifies the default route. | `operational` |
| `internal_host` | `details.internal_host` | Internal Diameter identity for operator diagnosis. | `operational` |
| `key_id` | `details.key_id` | DNS-safe active key identifier. | `operational` |
| `level` | `level` | Structured event severity. | `operational` |
| `loaded` | `details.loaded` | Number of retained peer entries. | `operational` |
| `local` | `local` | Local identity context object. | `operational` |
| `local_address` | `transport.local_address` | Actual local socket address, when available. | `operational` |
| `local_port` | `transport.local_port` | Actual local socket port, when available. | `operational` |
| `masking_mode` | `details.masking_mode` | Bounded capture masking mode. | `operational` |
| `message_origin_host` | `msg.message_origin_host` | Validated bounded message Origin-Host, or null. | `network_identity` |
| `msg` | `msg` | Safe Diameter message context object. | `operational` |
| `msisdn` | `details.msisdn` | Partially masked MSISDN; country code is retained. | `msisdn` |
| `msisdn_country_code_length` | `details.msisdn_country_code_length` | Private masking metadata; never emitted. | `never_log` |
| `new_state` | `state.to` | Terminal peer state. | `operational` |
| `node` | `node` | OTP node identity. | `operational` |
| `observed_at_ms` | `connection.observed_at_ms` | Registry monotonic observation time in milliseconds. | `operational` |
| `offending_remote_addresses` | `details.offending_remote_addresses` | SCTP remote addresses outside the candidate peer's configured address set. | `operational` |
| `operation` | `details.operation` | Reviewed management operation ID, or unknown_operation; never a request URI or argument. | `operational` |
| `operation_id` | `details.operation_id` | Random 32-character lowercase hexadecimal operation correlation ID; not a credential. | `derived_correlation` |
| `origin_host` | `local.origin_host` | Configured local Diameter Origin-Host. | `network_identity` |
| `origin_realm` | `local.origin_realm` | Configured local Diameter Origin-Realm. | `network_identity` |
| `outcome` | `details.outcome` | Bounded send outcome category. | `operational` |
| `packet` | `details.packet` | Never emitted; packet data is prohibited. | `never_log` |
| `partner_id` | `details.partner_id` | Configured partner identifier. | `configured_identifier` |
| `path` | `details.path` | Configured peer-file path. | `operational` |
| `path_count` | `details.path_count` | Configured number of remote paths, one or two. | `operational` |
| `path_max_retrans` | `details.path_max_retrans` | Resolved maximum retransmissions per path. | `operational` |
| `payload` | `details.payload` | Never emitted; message payload is prohibited. | `never_log` |
| `peer` | `peer` | Peer identity and capability context object. | `operational` |
| `peer_id` | `peer.id` | Configured peer identifier, when associated. | `configured_identifier` |
| `peer_origin_host` | `peer.origin_host` | Peer identity observed from CER/CEA or configuration, with provenance. | `network_identity` |
| `peer_origin_realm` | `peer.origin_realm` | Peer realm observed from CER/CEA or configuration, with provenance. | `network_identity` |
| `pending` | `details.pending` | Whether a required persistence obligation remains. | `operational` |
| `persisted` | `details.persisted` | Whether required durable publication completed. | `operational` |
| `phase` | `details.phase` | Bounded phase in which rejection occurred. | `operational` |
| `previous_state` | `state.from` | Peer state before termination. | `operational` |
| `previous_version` | `details.previous_version` | Previously committed configuration version. | `operational` |
| `priority` | `details.priority` | Selected candidate priority. | `operational` |
| `product_name` | `peer.product_name` | Configured local Product-Name. | `operational` |
| `pseudonym` | `details.pseudonym` | Partner-facing pseudonym. | `operational` |
| `realms_without_route` | `impact.realms_without_route` | Configured realms with no usable route peer. | `network_identity` |
| `reason` | `reason` | Bounded reason context object. | `operational` |
| `reason_detail` | `reason.detail` | Safe bounded reason detail, when known. | `operational` |
| `reasons` | `details.reasons` | Bounded field identifiers and validation reason codes. | `operational` |
| `remote_address` | `transport.remote_address` | Actual remote socket address, when available. | `operational` |
| `remote_port` | `transport.remote_port` | Actual remote socket port, when available. | `operational` |
| `result` | `details.result` | Bounded success, failed, denied, uncertain or pending result. | `operational` |
| `result_class` | `details.result_class` | Base result, experimental result, or complete answer. | `operational` |
| `result_code` | `msg.result_code` | Protocol validation result code. | `protocol_metadata` |
| `role` | `peer.role` | Connection role, when known. | `operational` |
| `rollback_source` | `details.rollback_source` | Retained source version for an explicit rollback, when applicable. | `operational` |
| `route_peer_id` | `msg.route_peer_id` | Configured target peer id, when resolved. | `configured_identifier` |
| `route_tier` | `details.route_tier` | Selected routing tier: direct, exact, wildcard or default. | `operational` |
| `rto_initial_ms` | `details.rto_initial_ms` | Resolved initial retransmission timeout in milliseconds. | `operational` |
| `rto_max_ms` | `details.rto_max_ms` | Resolved maximum retransmission timeout in milliseconds. | `operational` |
| `rto_min_ms` | `details.rto_min_ms` | Resolved minimum retransmission timeout in milliseconds. | `operational` |
| `rule_index` | `details.rule_index` | Configured removal rule's one-based index. | `operational` |
| `sack_delay_ms` | `details.sack_delay_ms` | Resolved SACK delay in milliseconds. | `operational` |
| `scheduling_anchor` | `connection.scheduling_anchor` | Null when OTP's timer-rearm anchor is unavailable. | `operational` |
| `screening_action` | `details.screening_action` | Configured answer or discard action. | `operational` |
| `screening_rule` | `details.screening_rule` | Bounded screening rule category. | `operational` |
| `sctp_local_addresses` | `transport.local_addresses` | Every local address of a multihomed SCTP association, when available. | `operational` |
| `sctp_parameter_set` | `details.sctp_parameter_set` | Configured SCTP parameter-set name; default when omitted. | `operational` |
| `sctp_remote_addresses` | `transport.remote_addresses` | Every remote address of a multihomed SCTP association, when available. | `operational` |
| `sequence` | `details.sequence` | Positive per-node audit sequence; retained legacy records may omit it. | `operational` |
| `service` | `service` | OpenDSC service identity. | `operational` |
| `session_id` | `details.session_id` | Never emitted; raw Session-Id is prohibited. | `never_log` |
| `session_id_hash` | `msg.session_id_hash` | Lowercase SHA-256 of Session-Id bytes, or null. | `derived_correlation` |
| `setting` | `details.setting` | Bootstrap setting that failed validation. | `operational` |
| `skipped` | `details.skipped` | Number of skipped peer entries. | `operational` |
| `source` | `details.source` | Trusted local-origin marker or observed network source. | `operational` |
| `source_schema_version` | `details.source_schema_version` | Input schema version. | `operational` |
| `span_id` | `details.span_id` | Canonical lowercase hexadecimal OpenTelemetry span identifier. | `derived_correlation` |
| `state` | `state` | State transition context object. | `operational` |
| `subscriber_identifier` | `details.subscriber_identifier` | Never emitted as a raw subscriber identifier. | `subscriber_identifier` |
| `subscriber_profile` | `details.subscriber_profile` | Never emitted; subscriber-profile data is prohibited. | `never_log` |
| `target` | `details.target` | Bounded configuration or credential target identifier; no contents. | `operational` |
| `target_schema_version` | `details.target_schema_version` | Current output schema version. | `operational` |
| `timer_kind` | `connection.timer_kind` | OTP timer responsible for the retry. | `operational` |
| `timing_kind` | `connection.timing_kind` | Exact or bounded timing classification. | `operational` |
| `to_version` | `details.to_version` | Target or resulting release SemVer. | `operational` |
| `trace_id` | `details.trace_id` | Canonical lowercase hexadecimal OpenTelemetry trace identifier. | `derived_correlation` |
| `transport` | `transport` | Observed transport endpoint context object. | `operational` |
| `transport_protocol` | `transport.protocol` | Transport protocol. | `operational` |
| `ts` | `ts` | RFC 3339 UTC event timestamp with six fractional digits. | `operational` |
| `ue_ipv4` | `details.ue_ipv4` | Partially masked UE IPv4 address. | `ue_ipv4` |
| `ue_ipv6` | `details.ue_ipv6` | Partially masked UE IPv6 address. | `ue_ipv6` |
| `uptime_ms` | `connection.uptime_ms` | Connection uptime in milliseconds, when known. | `operational` |
| `validation_stage` | `details.validation_stage` | Bounded request, answer or modification stage. | `operational` |
| `vendor_id` | `peer.vendor_id` | Configured local Vendor-Id. | `operational` |
| `version` | `details.version` | New committed configuration version. | `operational` |

## Events

### `topology.identity_hidden`

An internal Diameter identity was hidden for a partner.

**Owner:** `diameter`

**Trigger:** An internal Diameter identity was hidden for a partner.

**Level:** `debug`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `application_id` | `msg.application_id` | Diameter application identifier. | `protocol_metadata` |
| `avp_category` | `details.avp_category` | Bounded host-AVP category. | `operational` |
| `internal_host` | `details.internal_host` | Internal Diameter identity for operator diagnosis. | `operational` |
| `partner_id` | `details.partner_id` | Configured partner identifier. | `configured_identifier` |
| `pseudonym` | `details.pseudonym` | Partner-facing pseudonym. | `operational` |

### `topology.pseudonym_resolved`

A partner pseudonym was resolved to an internal identity.

**Owner:** `diameter`

**Trigger:** A partner pseudonym was resolved to an internal identity.

**Level:** `debug`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `application_id` | `msg.application_id` | Diameter application identifier. | `protocol_metadata` |
| `avp_category` | `details.avp_category` | Bounded host-AVP category. | `operational` |
| `internal_host` | `details.internal_host` | Internal Diameter identity for operator diagnosis. | `operational` |
| `partner_id` | `details.partner_id` | Configured partner identifier. | `configured_identifier` |
| `pseudonym` | `details.pseudonym` | Partner-facing pseudonym. | `operational` |

### `topology.pseudonym_unresolvable`

A pseudonym could not be resolved safely.

**Owner:** `diameter`

**Trigger:** A pseudonym could not be resolved safely.

**Level:** `warning`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `application_id` | `msg.application_id` | Diameter application identifier. | `protocol_metadata` |
| `avp_category` | `details.avp_category` | Bounded host-AVP category. | `operational` |
| `partner_id` | `details.partner_id` | Configured partner identifier. | `configured_identifier` |
| `reason` | `reason` | Bounded pseudonym-resolution failure category. | `operational` |

### `topology.key_rotated`

A topology-hiding active key became valid.

**Owner:** `diameter`

**Trigger:** A topology-hiding active key became valid.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `key_id` | `details.key_id` | DNS-safe active key identifier. | `operational` |
| `reason` | `reason` | Bounded key-rotation outcome. | `operational` |

### `alarm.acknowledged`

An active alarm was acknowledged.

**Owner:** `platform`

**Trigger:** An active alarm was acknowledged.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `alarm_acknowledged` | `details.alarm_acknowledged` | Whether the alarm is acknowledged, or null for a replay. | `operational` |
| `alarm_event_type` | `details.alarm_event_type` | Alarm event type. | `operational` |
| `alarm_object_id` | `details.alarm_object_id` | Configured object identity or hashed local disk mount. | `configured_identifier` |
| `alarm_object_kind` | `details.alarm_object_kind` | Managed object category. | `operational` |
| `alarm_probable_cause` | `details.alarm_probable_cause` | Bounded probable cause. | `operational` |
| `alarm_replayed` | `details.alarm_replayed` | Whether this event replays retained alarm history. | `operational` |
| `alarm_severity` | `details.alarm_severity` | Current perceived severity. | `operational` |
| `alarm_transition_id` | `details.alarm_transition_id` | Stable opaque transition identifier in lowercase hexadecimal. | `operational` |
| `alarm_type` | `details.alarm_type` | Registered alarm type. | `operational` |

### `alarm.changed`

An active alarm changed.

**Owner:** `platform`

**Trigger:** An active alarm changed.

**Level:** `warning`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `alarm_acknowledged` | `details.alarm_acknowledged` | Whether the alarm is acknowledged, or null for a replay. | `operational` |
| `alarm_event_type` | `details.alarm_event_type` | Alarm event type. | `operational` |
| `alarm_object_id` | `details.alarm_object_id` | Configured object identity or hashed local disk mount. | `configured_identifier` |
| `alarm_object_kind` | `details.alarm_object_kind` | Managed object category. | `operational` |
| `alarm_probable_cause` | `details.alarm_probable_cause` | Bounded probable cause. | `operational` |
| `alarm_replayed` | `details.alarm_replayed` | Whether this event replays retained alarm history. | `operational` |
| `alarm_severity` | `details.alarm_severity` | Current perceived severity. | `operational` |
| `alarm_transition_id` | `details.alarm_transition_id` | Stable opaque transition identifier in lowercase hexadecimal. | `operational` |
| `alarm_type` | `details.alarm_type` | Registered alarm type. | `operational` |

### `alarm.cleared`

An active alarm cleared.

**Owner:** `platform`

**Trigger:** An active alarm cleared.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `alarm_acknowledged` | `details.alarm_acknowledged` | Whether the alarm is acknowledged, or null for a replay. | `operational` |
| `alarm_event_type` | `details.alarm_event_type` | Alarm event type. | `operational` |
| `alarm_object_id` | `details.alarm_object_id` | Configured object identity or hashed local disk mount. | `configured_identifier` |
| `alarm_object_kind` | `details.alarm_object_kind` | Managed object category. | `operational` |
| `alarm_probable_cause` | `details.alarm_probable_cause` | Bounded probable cause. | `operational` |
| `alarm_replayed` | `details.alarm_replayed` | Whether this event replays retained alarm history. | `operational` |
| `alarm_severity` | `details.alarm_severity` | Current perceived severity. | `operational` |
| `alarm_transition_id` | `details.alarm_transition_id` | Stable opaque transition identifier in lowercase hexadecimal. | `operational` |
| `alarm_type` | `details.alarm_type` | Registered alarm type. | `operational` |

### `alarm.disabled`

Alarm management is disabled on this platform.

**Owner:** `platform`

**Trigger:** Alarm management is disabled on this platform.

**Level:** `warning`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `reason` | `reason` | Reason alarm management is disabled. | `operational` |

### `alarm.disk_sampler.error`

The disk sampler could not start or complete an operational action.

**Owner:** `platform`

**Trigger:** The disk sampler could not start or complete an operational action.

**Level:** `error`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `reason` | `reason` | Bounded disk-sampler startup or service failure category. | `operational` |

### `alarm.disk_sampler.request_rejected`

The disk sampler rejected an invalid or unauthenticated request.

**Owner:** `platform`

**Trigger:** The disk sampler rejected an invalid or unauthenticated request.

**Level:** `warning`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `reason` | `reason` | Bounded disk-sampler request rejection category. | `operational` |

### `alarm.raised`

An alarm condition became active.

**Owner:** `platform`

**Trigger:** An alarm condition became active.

**Level:** `warning`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `alarm_acknowledged` | `details.alarm_acknowledged` | Whether the alarm is acknowledged, or null for a replay. | `operational` |
| `alarm_event_type` | `details.alarm_event_type` | Alarm event type. | `operational` |
| `alarm_object_id` | `details.alarm_object_id` | Configured object identity or hashed local disk mount. | `configured_identifier` |
| `alarm_object_kind` | `details.alarm_object_kind` | Managed object category. | `operational` |
| `alarm_probable_cause` | `details.alarm_probable_cause` | Bounded probable cause. | `operational` |
| `alarm_replayed` | `details.alarm_replayed` | Whether this event replays retained alarm history. | `operational` |
| `alarm_severity` | `details.alarm_severity` | Current perceived severity. | `operational` |
| `alarm_transition_id` | `details.alarm_transition_id` | Stable opaque transition identifier in lowercase hexadecimal. | `operational` |
| `alarm_type` | `details.alarm_type` | Registered alarm type. | `operational` |

### `backend.answered`

A backend produced a valid answer.

**Owner:** `diameter`

**Trigger:** A backend produced a valid answer.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `application_id` | `msg.application_id` | Diameter application identifier. | `protocol_metadata` |
| `backend_id` | `details.backend_id` | Configured backend identifier. | `configured_identifier` |
| `command_code` | `msg.command_code` | Diameter command code. | `protocol_metadata` |
| `result_class` | `details.result_class` | Base result, experimental result, or complete answer. | `operational` |

### `backend.deadline_exceeded`

A backend callback exceeded its configured deadline.

**Owner:** `diameter`

**Trigger:** A backend callback exceeded its configured deadline.

**Level:** `warning`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `application_id` | `msg.application_id` | Diameter application identifier. | `protocol_metadata` |
| `backend_id` | `details.backend_id` | Configured backend identifier. | `configured_identifier` |

### `backend.duplicate.evicted`

The oldest completed backend duplicate answer was evicted.

**Owner:** `diameter`

**Trigger:** The oldest completed backend duplicate answer was evicted.

**Level:** `warning`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `reason` | `reason` | Bounded eviction reason. | `operational` |

### `backend.duplicate.joined`

A middleware duplicate joined an in-flight backend request.

**Owner:** `diameter`

**Trigger:** A middleware duplicate joined an in-flight backend request.

**Level:** `debug`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `backend_id` | `details.backend_id` | Configured backend identifier. | `configured_identifier` |

### `backend.duplicate.replayed`

A middleware duplicate received a stored backend answer.

**Owner:** `diameter`

**Trigger:** A middleware duplicate received a stored backend answer.

**Level:** `debug`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `backend_id` | `details.backend_id` | Configured backend identifier. | `configured_identifier` |

### `backend.duplicate.store_full`

A backend request was rejected because every duplicate-store record is in flight.

**Owner:** `diameter`

**Trigger:** A backend request was rejected because every duplicate-store record is in flight.

**Level:** `warning`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `backend_id` | `details.backend_id` | Configured backend identifier. | `configured_identifier` |

### `backend.failed`

A backend crashed or returned an invalid result.

**Owner:** `diameter`

**Trigger:** A backend crashed or returned an invalid result.

**Level:** `warning`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `application_id` | `msg.application_id` | Diameter application identifier. | `protocol_metadata` |
| `backend_id` | `details.backend_id` | Configured backend identifier. | `configured_identifier` |
| `reason` | `reason` | Bounded backend failure category. | `operational` |

### `backend.request.delivered`

A permitted request was delivered to a backend.

**Owner:** `diameter`

**Trigger:** A permitted request was delivered to a backend.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `application_id` | `msg.application_id` | Diameter application identifier. | `protocol_metadata` |
| `backend_id` | `details.backend_id` | Configured backend identifier. | `configured_identifier` |
| `command_code` | `msg.command_code` | Diameter command code. | `protocol_metadata` |

### `backend.request.sent`

A backend-originated request entered the outbound routing path.

**Owner:** `diameter`

**Trigger:** A backend-originated request entered the outbound routing path.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `application_id` | `msg.application_id` | Diameter application identifier. | `protocol_metadata` |
| `backend_id` | `details.backend_id` | Configured backend identifier. | `configured_identifier` |
| `command_code` | `msg.command_code` | Diameter command code. | `protocol_metadata` |
| `outcome` | `details.outcome` | Bounded send outcome category. | `operational` |

### `capture.deleted`

A retained sanitized capture artifact was deleted.

**Owner:** `platform`

**Trigger:** A retained sanitized capture artifact was deleted.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `capture_id` | `details.capture_id` | Core-generated capture identifier. | `derived_correlation` |
| `reason` | `reason` | Bounded capture deletion reason. | `operational` |

### `capture.started`

A sanitized Diameter capture began for a configured peer.

**Owner:** `platform`

**Trigger:** A sanitized Diameter capture began for a configured peer.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `capture_id` | `details.capture_id` | Core-generated capture identifier. | `derived_correlation` |
| `duration_ms` | `details.duration_ms` | Finite authorized capture duration in milliseconds. | `operational` |
| `masking_mode` | `details.masking_mode` | Bounded capture masking mode. | `operational` |
| `peer_id` | `peer.id` | Configured peer identifier. | `configured_identifier` |

### `capture.stopped`

A Diameter capture stopped or expired.

**Owner:** `platform`

**Trigger:** A Diameter capture stopped or expired.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `capture_id` | `details.capture_id` | Core-generated capture identifier. | `derived_correlation` |
| `peer_id` | `peer.id` | Configured peer identifier. | `configured_identifier` |
| `reason` | `reason` | Bounded capture stop reason. | `operational` |

### `config.bootstrap_invalid`

Invalid bootstrap configuration prevents startup.

**Owner:** `platform`

**Trigger:** Invalid bootstrap configuration prevents startup.

**Level:** `error`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `reason` | `reason` | Validation failure category. | `operational` |
| `setting` | `details.setting` | Bootstrap setting that failed validation. | `operational` |

### `config.applied`

A complete runtime configuration was committed.

**Owner:** `platform`

**Trigger:** A complete runtime configuration was committed.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `changes` | `details.changes` | Bounded counts of added, removed and changed peers/routes. | `operational` |
| `persisted` | `details.persisted` | Whether required durable publication completed. | `operational` |
| `previous_version` | `details.previous_version` | Previously committed configuration version. | `operational` |
| `rollback_source` | `details.rollback_source` | Retained source version for an explicit rollback, when applicable. | `operational` |
| `version` | `details.version` | New committed configuration version. | `operational` |

### `config.rejected`

A candidate was rejected before commit.

**Owner:** `platform`

**Trigger:** A candidate was rejected before commit.

**Level:** `warning`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `phase` | `details.phase` | Bounded phase in which rejection occurred. | `operational` |
| `reasons` | `details.reasons` | Bounded field identifiers and validation reason codes. | `operational` |
| `version` | `details.version` | Unchanged active configuration version. | `operational` |

### `config.apply_failed`

A warm configuration action failed and restoration was attempted.

**Owner:** `platform`

**Trigger:** A warm configuration action failed and restoration was attempted.

**Level:** `warning`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `outcome` | `details.outcome` | Restoration result: rolled_back or restoration_failed. | `operational` |
| `phase` | `details.phase` | Bounded warm phase that failed. | `operational` |
| `reason` | `reason` | Bounded warm action failure category. | `operational` |
| `version` | `details.version` | Unchanged active configuration version. | `operational` |

### `config.persisted`

The active configuration and required retained history were durably published.

**Owner:** `platform`

**Trigger:** The active configuration and required retained history were durably published.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `version` | `details.version` | Exactly persisted active configuration version. | `operational` |

### `config.persistence_failed`

A required configuration or recovery artifact remains pending persistence.

**Owner:** `platform`

**Trigger:** A required configuration or recovery artifact remains pending persistence.

**Level:** `error`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `pending` | `details.pending` | Whether a required persistence obligation remains. | `operational` |
| `reason` | `reason` | Bounded persistence failure category. | `operational` |
| `version` | `details.version` | Affected active or recovery configuration version. | `operational` |

### `config.loaded_last_known_good`

Startup recovered from the standalone last-known-good configuration.

**Owner:** `platform`

**Trigger:** Startup recovered from the standalone last-known-good configuration.

**Level:** `warning`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `reason` | `reason` | Bounded primary-source failure category. | `operational` |
| `version` | `details.version` | Recovered configuration version. | `operational` |

### `config.migrated`

Operational configuration was converted to the current schema format.

**Owner:** `platform`

**Trigger:** Operational configuration was converted to the current schema format.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `source_schema_version` | `details.source_schema_version` | Input schema version. | `operational` |
| `target_schema_version` | `details.target_schema_version` | Current output schema version. | `operational` |
| `version` | `details.version` | Manager-assigned configuration version, when known. | `operational` |

### `config.peer_invalid`

A peer-file entry was skipped after validation failed.

**Owner:** `platform`

**Trigger:** A peer-file entry was skipped after validation failed.

**Level:** `warning`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `field` | `details.field` | Invalid field name, when known. | `operational` |
| `index` | `details.index` | One-based peer entry index. | `operational` |
| `path` | `details.path` | Configured peer-file path. | `operational` |
| `reason` | `reason` | Validation failure category. | `operational` |

### `config.diameter_file_invalid`

The primary configuration could not be decoded or validated and no last-known-good source was usable; startup is refused.

**Owner:** `platform`

**Trigger:** The primary configuration could not be decoded or validated and no last-known-good source was usable; startup is refused.

**Level:** `error`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `reason` | `reason` | File parsing, structure or preparation failure category. | `operational` |

### `config.diameter_file_read_failed`

The primary configuration file is missing or unreadable and no last-known-good source was usable; startup is refused.

**Owner:** `platform`

**Trigger:** The primary configuration file is missing or unreadable and no last-known-good source was usable; startup is refused.

**Level:** `error`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `reason` | `reason` | Read failure category. | `operational` |

### `config.peers_loaded`

Peer-file processing completed with retained and skipped entry counts.

**Owner:** `platform`

**Trigger:** Peer-file processing completed with retained and skipped entry counts.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `loaded` | `details.loaded` | Number of retained peer entries. | `operational` |
| `path` | `details.path` | Configured peer-file path. | `operational` |
| `skipped` | `details.skipped` | Number of skipped peer entries. | `operational` |

### `config.sctp_parameter_set_invalid`

A named SCTP parameter set was skipped after validation failed; peers that reference it are skipped.

**Owner:** `platform`

**Trigger:** A named SCTP parameter set was skipped after validation failed; peers that reference it are skipped.

**Level:** `warning`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `field` | `details.field` | Invalid parameter name. | `operational` |
| `path` | `details.path` | Peer file path. | `operational` |
| `reason` | `reason` | Validation category. | `operational` |

### `config.snapshot_invalid`

A prepared configuration snapshot failed version, content, or routing validation.

**Owner:** `platform`

**Trigger:** A prepared configuration snapshot failed version, content, or routing validation.

**Level:** `error`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `reason` | `reason` | Bounded snapshot validation failure category. | `operational` |

### `node.starting`

OpenDSC began startup.

**Owner:** `platform`

**Trigger:** OpenDSC began startup.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `outcome` | `details.outcome` | Bounded lifecycle operation outcome. | `operational` |
| `phase` | `details.phase` | Bounded lifecycle phase. | `operational` |

### `node.ready`

OpenDSC completed configuration and local service startup and is ready.

**Owner:** `platform`

**Trigger:** OpenDSC completed configuration and local service startup and is ready.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `outcome` | `details.outcome` | Bounded lifecycle operation outcome. | `operational` |
| `phase` | `details.phase` | Bounded lifecycle phase. | `operational` |

### `node.shutdown_started`

Managed shutdown began and readiness was withdrawn.

**Owner:** `platform`

**Trigger:** Managed shutdown began and readiness was withdrawn.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `outcome` | `details.outcome` | Bounded lifecycle operation outcome. | `operational` |
| `phase` | `details.phase` | Bounded lifecycle phase. | `operational` |

### `node.peer_disconnect_sent`

A cause-2 DPR was sent to a connected peer during shutdown.

**Owner:** `platform`

**Trigger:** A cause-2 DPR was sent to a connected peer during shutdown.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `disconnect_cause` | `reason.disconnect_cause` | Sent DPR Disconnect-Cause value. | `operational` |
| `outcome` | `details.outcome` | Bounded lifecycle operation outcome. | `operational` |
| `phase` | `details.phase` | Bounded lifecycle phase. | `operational` |

### `node.drain_completed`

Request draining and bounded shutdown completed with a terminal outcome.

**Owner:** `platform`

**Trigger:** Request draining and bounded shutdown completed with a terminal outcome.

**Level:** `info` when `new_state=okay`; `warning` otherwise

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `outcome` | `details.outcome` | Bounded lifecycle operation outcome. | `operational` |
| `phase` | `details.phase` | Bounded lifecycle phase. | `operational` |

### `node.backup_created`

A backup artifact was published after all contents were validated.

**Owner:** `platform`

**Trigger:** A backup artifact was published after all contents were validated.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `outcome` | `details.outcome` | Bounded lifecycle operation outcome. | `operational` |
| `phase` | `details.phase` | Bounded lifecycle phase. | `operational` |

### `node.restore_completed`

A verified backup restore was committed.

**Owner:** `platform`

**Trigger:** A verified backup restore was committed.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `outcome` | `details.outcome` | Bounded lifecycle operation outcome. | `operational` |
| `phase` | `details.phase` | Bounded lifecycle phase. | `operational` |

### `node.upgrade_started`

A release upgrade was requested and started.

**Owner:** `platform`

**Trigger:** A release upgrade was requested and started.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `from_version` | `details.from_version` | Previous or currently active release SemVer. | `operational` |
| `outcome` | `details.outcome` | Bounded lifecycle operation outcome. | `operational` |
| `phase` | `details.phase` | Bounded lifecycle phase. | `operational` |
| `to_version` | `details.to_version` | Target or resulting release SemVer. | `operational` |

### `node.upgrade_completed`

A release upgrade finished with a success or failure outcome.

**Owner:** `platform`

**Trigger:** A release upgrade finished with a success or failure outcome.

**Level:** `info` when `new_state=okay`; `warning` otherwise

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `from_version` | `details.from_version` | Previous or currently active release SemVer. | `operational` |
| `outcome` | `details.outcome` | Bounded lifecycle operation outcome. | `operational` |
| `phase` | `details.phase` | Bounded lifecycle phase. | `operational` |
| `to_version` | `details.to_version` | Target or resulting release SemVer. | `operational` |

### `node.rollback_performed`

A release rollback finished with a success or failure outcome.

**Owner:** `platform`

**Trigger:** A release rollback finished with a success or failure outcome.

**Level:** `info` when `new_state=okay`; `warning` otherwise

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `from_version` | `details.from_version` | Previous or currently active release SemVer. | `operational` |
| `outcome` | `details.outcome` | Bounded lifecycle operation outcome. | `operational` |
| `phase` | `details.phase` | Bounded lifecycle phase. | `operational` |
| `to_version` | `details.to_version` | Target or resulting release SemVer. | `operational` |

### `diameter.sctp.association_up`

An SCTP association was established; the transport fields carry every local and remote address and the bound device.

**Owner:** `diameter`

**Trigger:** An SCTP association was established; the transport fields carry every local and remote address and the bound device.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `assoc_max_retrans` | `details.assoc_max_retrans` | Resolved maximum retransmissions per association. | `operational` |
| `heartbeat_ms` | `details.heartbeat_ms` | Resolved heartbeat interval in milliseconds. | `operational` |
| `path_count` | `details.path_count` | Configured number of remote paths, one or two. | `operational` |
| `path_max_retrans` | `details.path_max_retrans` | Resolved maximum retransmissions per path. | `operational` |
| `rto_initial_ms` | `details.rto_initial_ms` | Resolved initial retransmission timeout in milliseconds. | `operational` |
| `rto_max_ms` | `details.rto_max_ms` | Resolved maximum retransmission timeout in milliseconds. | `operational` |
| `rto_min_ms` | `details.rto_min_ms` | Resolved minimum retransmission timeout in milliseconds. | `operational` |
| `sack_delay_ms` | `details.sack_delay_ms` | Resolved SACK delay in milliseconds. | `operational` |
| `sctp_parameter_set` | `details.sctp_parameter_set` | Configured SCTP parameter-set name; default when omitted. | `operational` |

### `diameter.sctp.association_down`

An SCTP association ended; the reason field carries the cause.

**Owner:** `diameter`

**Trigger:** An SCTP association ended; the reason field carries the cause.

**Level:** `warning`

No event-specific fields.

### `diameter.sctp.path_down`

An SCTP path of an established association became inactive; remote_address names the path.

**Owner:** `diameter`

**Trigger:** An SCTP path of an established association became inactive; remote_address names the path.

**Level:** `warning`

No event-specific fields.

### `diameter.sctp.path_up`

An SCTP path of an established association became active again; remote_address names the path.

**Owner:** `diameter`

**Trigger:** An SCTP path of an established association became active again; remote_address names the path.

**Level:** `info`

No event-specific fields.

### `diameter.sctp.path_ignored`

A path observation was ignored because its peer, transport, generation or address was not eligible; repeated identical rejection reasons are suppressed.

**Owner:** `diameter`

**Trigger:** A path observation was ignored because its peer, transport, generation or address was not eligible; repeated identical rejection reasons are suppressed.

**Level:** `debug`

No event-specific fields.

### `diameter.sctp.parameters_inconsistent`

A peer's SCTP parameter set has association maximum retransmissions above the sum of the path maximum retransmissions.

**Owner:** `diameter`

**Trigger:** A peer's SCTP parameter set has association maximum retransmissions above the sum of the path maximum retransmissions.

**Level:** `warning`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `assoc_max_retrans` | `details.assoc_max_retrans` | Resolved maximum retransmissions per association. | `operational` |
| `heartbeat_ms` | `details.heartbeat_ms` | Resolved heartbeat interval in milliseconds. | `operational` |
| `path_count` | `details.path_count` | Configured number of remote paths, one or two. | `operational` |
| `path_max_retrans` | `details.path_max_retrans` | Resolved maximum retransmissions per path. | `operational` |
| `rto_initial_ms` | `details.rto_initial_ms` | Resolved initial retransmission timeout in milliseconds. | `operational` |
| `rto_max_ms` | `details.rto_max_ms` | Resolved maximum retransmission timeout in milliseconds. | `operational` |
| `rto_min_ms` | `details.rto_min_ms` | Resolved minimum retransmission timeout in milliseconds. | `operational` |
| `sack_delay_ms` | `details.sack_delay_ms` | Resolved SACK delay in milliseconds. | `operational` |
| `sctp_parameter_set` | `details.sctp_parameter_set` | Configured SCTP parameter-set name; default when omitted. | `operational` |

### `config.route_invalid`

A route entry was skipped after validation failed.

**Owner:** `platform`

**Trigger:** A route entry was skipped after validation failed.

**Level:** `warning`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `field` | `details.field` | Invalid field name. | `operational` |
| `index` | `details.index` | One-based route index; 0 identifies the default route. | `operational` |
| `path` | `details.path` | Operational file path. | `operational` |
| `reason` | `reason` | Validation category. | `operational` |

### `config.routes_loaded`

Operational routes loaded at startup.

**Owner:** `platform`

**Trigger:** Operational routes loaded at startup.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `loaded` | `details.loaded` | Retained route count. | `operational` |
| `path` | `details.path` | Operational file path. | `operational` |
| `skipped` | `details.skipped` | Skipped route count. | `operational` |

### `diameter.integration.error`

An OpenDSC/OTP integration or bounded-lifecycle operation failed.

**Owner:** `diameter`

**Trigger:** An OpenDSC/OTP integration or bounded-lifecycle operation failed.

**Level:** `error`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `reason` | `reason` | Integration failure category. | `operational` |

### `diameter.peer.admission_rejected`

An inbound connection failed configured identity, address-set, direction, or duplicate admission.

**Owner:** `diameter`

**Trigger:** An inbound connection failed configured identity, address-set, direction, or duplicate admission.

**Level:** `warning`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `offending_remote_addresses` | `details.offending_remote_addresses` | SCTP remote addresses outside the candidate peer's configured address set. | `operational` |
| `reason` | `reason` | Admission rejection category. | `operational` |

### `diameter.peer.capx_timeout`

A peer did not complete the capabilities exchange before its deadline.

**Owner:** `diameter`

**Trigger:** A peer did not complete the capabilities exchange before its deadline.

**Level:** `warning`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `deadline_ms` | `reason.deadline_ms` | Capabilities deadline in milliseconds. | `operational` |
| `direction` | `peer.direction` | Inbound CER wait or outbound CEA wait. | `operational` |

### `diameter.peer.connect_failed`

A connection attempt failed.

**Owner:** `diameter`

**Trigger:** A connection attempt failed.

**Level:** `warning`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `reason` | `reason` | Connection failure category. | `operational` |

### `diameter.peer.connecting`

An outbound peer connection attempt began.

**Owner:** `diameter`

**Trigger:** An outbound peer connection attempt began.

**Level:** `info`

No event-specific fields.

### `diameter.peer.down`

A peer connection reached its terminal down state.

**Owner:** `diameter`

**Trigger:** A peer connection reached its terminal down state.

**Level:** `warning`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `new_state` | `state.to` | Terminal peer state. | `operational` |
| `previous_state` | `state.from` | Peer state before termination. | `operational` |
| `reason` | `reason` | Termination category, when known. | `operational` |
| `uptime_ms` | `connection.uptime_ms` | Connection uptime in milliseconds, when known. | `operational` |

### `diameter.peer.dpa_timeout`

A sent DPR did not receive its matching DPA before the configured deadline.

**Owner:** `diameter`

**Trigger:** A sent DPR did not receive its matching DPA before the configured deadline.

**Level:** `warning`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `deadline_ms` | `reason.deadline_ms` | DPA deadline in milliseconds. | `operational` |
| `disconnect_cause` | `reason.disconnect_cause` | DPR Disconnect-Cause value. | `operational` |

### `diameter.peer.dpr_received`

A peer sent a Disconnect-Peer-Request.

**Owner:** `diameter`

**Trigger:** A peer sent a Disconnect-Peer-Request.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `disconnect_cause` | `reason.disconnect_cause` | Received DPR Disconnect-Cause value. | `operational` |

### `diameter.peer.dpr_sent`

OpenDSC sent a Disconnect-Peer-Request during shutdown.

**Owner:** `diameter`

**Trigger:** OpenDSC sent a Disconnect-Peer-Request during shutdown.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `disconnect_cause` | `reason.disconnect_cause` | Sent DPR Disconnect-Cause value. | `operational` |

### `diameter.peer.reconnect_scheduled`

OTP scheduled a peer retry after a connection or watchdog failure.

**Owner:** `diameter`

**Trigger:** OTP scheduled a peer retry after a connection or watchdog failure.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `attempt` | `connection.reconnect_attempt` | Observed retry attempt number, when known. | `operational` |
| `delay_max_ms` | `connection.delay_max_ms` | Upper bound of the OTP timer duration. | `operational` |
| `delay_min_ms` | `connection.delay_min_ms` | Lower bound of the OTP timer duration. | `operational` |
| `observed_at_ms` | `connection.observed_at_ms` | Registry monotonic observation time in milliseconds. | `operational` |
| `scheduling_anchor` | `connection.scheduling_anchor` | Null when OTP's timer-rearm anchor is unavailable. | `operational` |
| `timer_kind` | `connection.timer_kind` | OTP timer responsible for the retry. | `operational` |
| `timing_kind` | `connection.timing_kind` | Exact or bounded timing classification. | `operational` |

### `diameter.peer.up`

A peer completed capabilities exchange and became usable.

**Owner:** `diameter`

**Trigger:** A peer completed capabilities exchange and became usable.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `new_state` | `state.to` | Admitted peer state. | `operational` |
| `previous_state` | `state.from` | Peer state before admission. | `operational` |
| `uptime_ms` | `connection.uptime_ms` | Connection uptime in milliseconds, when known. | `operational` |

### `diameter.peer.watchdog`

OTP changed watchdog state for a peer; okay is informational and other transitions warn.

**Owner:** `diameter`

**Trigger:** OTP changed watchdog state for a peer; okay is informational and other transitions warn.

**Level:** `info` when `new_state=okay`; `warning` otherwise

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `new_state` | `state.to` | Observed watchdog state. | `operational` |
| `previous_state` | `state.from` | Prior watchdog state, when known. | `operational` |

### `diameter.realm.unreachable`

A previously usable configured realm route became unavailable.

**Owner:** `diameter`

**Trigger:** A previously usable configured realm route became unavailable.

**Level:** `warning`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `attempt` | `connection.reconnect_attempt` | Observed reconnect attempt number, when known. | `operational` |
| `destination_realm` | `msg.destination_realm` | Configured realm whose route is unavailable. | `network_identity` |
| `realms_without_route` | `impact.realms_without_route` | Configured realms with no usable route peer. | `network_identity` |
| `uptime_ms` | `connection.uptime_ms` | Connection uptime in milliseconds, when known. | `operational` |

### `diameter.request.invalid`

A malformed application request was rejected with its protocol validation result.

**Owner:** `diameter`

**Trigger:** A malformed application request was rejected with its protocol validation result.

**Level:** `warning`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `application_id` | `msg.application_id` | Diameter application identifier. | `protocol_metadata` |
| `command_code` | `msg.command_code` | Diameter command code. | `protocol_metadata` |
| `result_code` | `msg.result_code` | Protocol validation result code. | `protocol_metadata` |

### `diameter.request.rejected`

A valid application request was rejected because F1 does not route application traffic.

**Owner:** `diameter`

**Trigger:** A valid application request was rejected because F1 does not route application traffic.

**Level:** `warning`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `application_id` | `msg.application_id` | Diameter application identifier. | `protocol_metadata` |
| `command_code` | `msg.command_code` | Diameter command code. | `protocol_metadata` |
| `result_code` | `msg.result_code` | Returned Diameter result code. | `protocol_metadata` |

### `diameter.screening.rejected`

A request was rejected by a partner screening rule.

**Owner:** `diameter`

**Trigger:** A request was rejected by a partner screening rule.

**Level:** `warning`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `partner_id` | `details.partner_id` | Configured partner identifier, when available. | `configured_identifier` |
| `screening_action` | `details.screening_action` | Configured answer or discard action. | `operational` |
| `screening_rule` | `details.screening_rule` | Bounded screening rule category. | `operational` |

### `diameter.screening.spoofed`

A request origin realm did not match its connection partner.

**Owner:** `diameter`

**Trigger:** A request origin realm did not match its connection partner.

**Level:** `warning`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `partner_id` | `details.partner_id` | Configured partner identifier. | `configured_identifier` |
| `screening_rule` | `details.screening_rule` | Bounded origin-realm screening category. | `operational` |

### `diameter.validation.failed`

A request, answer or modified request failed validation.

**Owner:** `diameter`

**Trigger:** A request, answer or modified request failed validation.

**Level:** `warning`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `avp_code` | `details.avp_code` | Offending AVP code, when available. | `protocol_metadata` |
| `avp_vendor_id` | `details.avp_vendor_id` | Offending AVP vendor identifier, when available. | `protocol_metadata` |
| `result_code` | `msg.result_code` | Diameter error code, when available. | `protocol_metadata` |
| `validation_stage` | `details.validation_stage` | Bounded request, answer or modification stage. | `operational` |

### `diameter.validation.tolerated`

A safely decoded S6a/S6d validation finding was tolerated for a peer.

**Owner:** `diameter`

**Trigger:** A safely decoded S6a/S6d validation finding was tolerated for a peer.

**Level:** `warning`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `avp_code` | `details.avp_code` | Offending AVP code, when available. | `protocol_metadata` |
| `avp_vendor_id` | `details.avp_vendor_id` | Offending AVP vendor identifier, when available. | `protocol_metadata` |
| `validation_stage` | `details.validation_stage` | Bounded request or answer validation stage. | `operational` |

### `diameter.policy.modified`

A configured proxy policy removed an AVP.

**Owner:** `diameter`

**Trigger:** A configured proxy policy removed an AVP.

**Level:** `debug`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `avp_code` | `details.avp_code` | Removed AVP code. | `protocol_metadata` |
| `avp_vendor_id` | `details.avp_vendor_id` | Removed AVP vendor identifier, when applicable. | `protocol_metadata` |
| `partner_id` | `details.partner_id` | Configured partner identifier. | `configured_identifier` |
| `rule_index` | `details.rule_index` | Configured removal rule's one-based index. | `operational` |

### `diameter.routing.failover`

An alternate eligible peer attempt started after connection failure, opt-in timeout or configured E-bit base Result-Code; not a delivery guarantee.

**Owner:** `diameter`

**Trigger:** An alternate eligible peer attempt started after connection failure, opt-in timeout or configured E-bit base Result-Code; not a delivery guarantee.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `application_id` | `msg.application_id` | Diameter application identifier. | `protocol_metadata` |
| `command_code` | `msg.command_code` | Diameter command code. | `protocol_metadata` |
| `destination_realm` | `msg.destination_realm` | Validated bounded Destination-Realm, or null. | `network_identity` |
| `end_to_end_id` | `msg.end_to_end_id` | Incoming End-to-End Identifier. | `protocol_metadata` |
| `hop_by_hop_id` | `msg.hop_by_hop_id` | Incoming Hop-by-Hop Identifier. | `protocol_metadata` |
| `message_origin_host` | `msg.message_origin_host` | Validated bounded message Origin-Host, or null. | `network_identity` |
| `priority` | `details.priority` | Selected candidate priority. | `operational` |
| `reason` | `reason` | Bounded retry trigger: connection_failure, answer_timeout or result_code. | `operational` |
| `result_code` | `msg.result_code` | Exact base Result-Code triggering retry, when applicable. | `protocol_metadata` |
| `route_peer_id` | `msg.route_peer_id` | Configured target peer id, when resolved. | `configured_identifier` |
| `route_tier` | `details.route_tier` | Selected routing tier: direct, exact, wildcard or default. | `operational` |
| `session_id_hash` | `msg.session_id_hash` | Lowercase SHA-256 of Session-Id bytes, or null. | `derived_correlation` |

### `diameter.routing.forwarded`

A routed request reached the encoded send-intent point; not a delivery guarantee.

**Owner:** `diameter`

**Trigger:** A routed request reached the encoded send-intent point; not a delivery guarantee.

**Level:** `debug`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `application_id` | `msg.application_id` | Diameter application identifier. | `protocol_metadata` |
| `command_code` | `msg.command_code` | Diameter command code. | `protocol_metadata` |
| `destination_realm` | `msg.destination_realm` | Validated bounded Destination-Realm, or null. | `network_identity` |
| `end_to_end_id` | `msg.end_to_end_id` | Incoming End-to-End Identifier. | `protocol_metadata` |
| `hop_by_hop_id` | `msg.hop_by_hop_id` | Incoming Hop-by-Hop Identifier. | `protocol_metadata` |
| `message_origin_host` | `msg.message_origin_host` | Validated bounded message Origin-Host, or null. | `network_identity` |
| `priority` | `details.priority` | Selected candidate priority. | `operational` |
| `route_peer_id` | `msg.route_peer_id` | Configured target peer id, when resolved. | `configured_identifier` |
| `route_tier` | `details.route_tier` | Selected routing tier: direct, exact, wildcard or default. | `operational` |
| `session_id_hash` | `msg.session_id_hash` | Lowercase SHA-256 of Session-Id bytes, or null. | `derived_correlation` |

### `diameter.routing.rejected`

A request failed local routing, including a late call failure or answer timeout.

**Owner:** `diameter`

**Trigger:** A request failed local routing, including a late call failure or answer timeout.

**Level:** `warning`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `application_id` | `msg.application_id` | Diameter application identifier. | `protocol_metadata` |
| `command_code` | `msg.command_code` | Diameter command code. | `protocol_metadata` |
| `destination_realm` | `msg.destination_realm` | Validated bounded Destination-Realm, or null. | `network_identity` |
| `end_to_end_id` | `msg.end_to_end_id` | Incoming End-to-End Identifier. | `protocol_metadata` |
| `hop_by_hop_id` | `msg.hop_by_hop_id` | Incoming Hop-by-Hop Identifier. | `protocol_metadata` |
| `message_origin_host` | `msg.message_origin_host` | Validated bounded message Origin-Host, or null. | `network_identity` |
| `priority` | `details.priority` | Selected candidate priority. | `operational` |
| `reason` | `reason` | Bounded routing failure category. | `operational` |
| `result_code` | `msg.result_code` | Returned result code. | `protocol_metadata` |
| `route_peer_id` | `msg.route_peer_id` | Configured target peer id, when resolved. | `configured_identifier` |
| `route_tier` | `details.route_tier` | Selected routing tier: direct, exact, wildcard or default. | `operational` |
| `session_id_hash` | `msg.session_id_hash` | Lowercase SHA-256 of Session-Id bytes, or null. | `derived_correlation` |

### `diameter.routing.selected`

An eligible peer was selected with tier and priority; no AVP values or configured predicate literals are emitted.

**Owner:** `diameter`

**Trigger:** An eligible peer was selected with tier and priority; no AVP values or configured predicate literals are emitted.

**Level:** `debug`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `application_id` | `msg.application_id` | Diameter application identifier. | `protocol_metadata` |
| `command_code` | `msg.command_code` | Diameter command code. | `protocol_metadata` |
| `destination_realm` | `msg.destination_realm` | Validated bounded Destination-Realm, or null. | `network_identity` |
| `end_to_end_id` | `msg.end_to_end_id` | Incoming End-to-End Identifier. | `protocol_metadata` |
| `hop_by_hop_id` | `msg.hop_by_hop_id` | Incoming Hop-by-Hop Identifier. | `protocol_metadata` |
| `message_origin_host` | `msg.message_origin_host` | Validated bounded message Origin-Host, or null. | `network_identity` |
| `priority` | `details.priority` | Selected candidate priority. | `operational` |
| `route_peer_id` | `msg.route_peer_id` | Configured target peer id, when resolved. | `configured_identifier` |
| `route_tier` | `details.route_tier` | Selected routing tier: direct, exact, wildcard or default. | `operational` |
| `session_id_hash` | `msg.session_id_hash` | Lowercase SHA-256 of Session-Id bytes, or null. | `derived_correlation` |

### `management.request`

A management request completed or failed; no request payload is emitted.

**Owner:** `platform`

**Trigger:** A management request completed or failed; no request payload is emitted.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `actor_id` | `details.actor_id` | Authenticated user ID, or null when no identity is authenticated; at most 128 UTF-8 bytes without ASCII controls. | `configured_identifier` |
| `actor_role` | `details.actor_role` | Current viewer, operator or administrator role; null for an unauthenticated actor. | `operational` |
| `event_id` | `details.event_id` | Random 32-character lowercase hexadecimal event ID used for journal receipt confirmation. | `derived_correlation` |
| `operation` | `details.operation` | Reviewed management operation ID, or unknown_operation; never a request URI or argument. | `operational` |
| `operation_id` | `details.operation_id` | Random 32-character lowercase hexadecimal operation correlation ID; not a credential. | `derived_correlation` |
| `reason` | `reason` | Bounded management failure or reconciliation category. | `operational` |
| `result` | `details.result` | Bounded success, failed, denied, uncertain or pending result. | `operational` |
| `sequence` | `details.sequence` | Positive per-node audit sequence; retained legacy records may omit it. | `operational` |
| `source` | `details.source` | Trusted local-origin marker or observed network source. | `operational` |
| `target` | `details.target` | Bounded configuration or credential target identifier; no contents. | `operational` |
| `version` | `details.version` | Applicable positive F10 configuration version, or null when unavailable. | `operational` |

### `authorization.denied`

Management authorization denied an operation before its effect.

**Owner:** `platform`

**Trigger:** Management authorization denied an operation before its effect.

**Level:** `warning`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `actor_id` | `details.actor_id` | Authenticated user ID, or null when no identity is authenticated; at most 128 UTF-8 bytes without ASCII controls. | `configured_identifier` |
| `actor_role` | `details.actor_role` | Current viewer, operator or administrator role; null for an unauthenticated actor. | `operational` |
| `event_id` | `details.event_id` | Random 32-character lowercase hexadecimal event ID used for journal receipt confirmation. | `derived_correlation` |
| `operation` | `details.operation` | Reviewed management operation ID, or unknown_operation; never a request URI or argument. | `operational` |
| `operation_id` | `details.operation_id` | Random 32-character lowercase hexadecimal operation correlation ID; not a credential. | `derived_correlation` |
| `reason` | `reason` | Bounded management failure or reconciliation category. | `operational` |
| `result` | `details.result` | Bounded success, failed, denied, uncertain or pending result. | `operational` |
| `sequence` | `details.sequence` | Positive per-node audit sequence; retained legacy records may omit it. | `operational` |
| `source` | `details.source` | Trusted local-origin marker or observed network source. | `operational` |
| `target` | `details.target` | Bounded configuration or credential target identifier; no contents. | `operational` |
| `version` | `details.version` | Applicable positive F10 configuration version, or null when unavailable. | `operational` |

### `audit.intent`

A privileged management operation requested durable admission; publication alone does not confirm synchronization.

**Owner:** `platform`

**Trigger:** A privileged management operation requested durable admission; publication alone does not confirm synchronization.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `actor_id` | `details.actor_id` | Authenticated user ID, or null when no identity is authenticated; at most 128 UTF-8 bytes without ASCII controls. | `configured_identifier` |
| `actor_role` | `details.actor_role` | Current viewer, operator or administrator role; null for an unauthenticated actor. | `operational` |
| `event_id` | `details.event_id` | Random 32-character lowercase hexadecimal event ID used for journal receipt confirmation. | `derived_correlation` |
| `operation` | `details.operation` | Reviewed management operation ID, or unknown_operation; never a request URI or argument. | `operational` |
| `operation_id` | `details.operation_id` | Random 32-character lowercase hexadecimal operation correlation ID; not a credential. | `derived_correlation` |
| `reason` | `reason` | Bounded management failure or reconciliation category. | `operational` |
| `result` | `details.result` | Bounded success, failed, denied, uncertain or pending result. | `operational` |
| `sequence` | `details.sequence` | Positive per-node audit sequence; retained legacy records may omit it. | `operational` |
| `source` | `details.source` | Trusted local-origin marker or observed network source. | `operational` |
| `target` | `details.target` | Bounded configuration or credential target identifier; no contents. | `operational` |
| `version` | `details.version` | Applicable positive F10 configuration version, or null when unavailable. | `operational` |

### `audit.outcome`

A privileged management operation recorded its bounded result; publication alone does not confirm synchronization.

**Owner:** `platform`

**Trigger:** A privileged management operation recorded its bounded result; publication alone does not confirm synchronization.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `actor_id` | `details.actor_id` | Authenticated user ID, or null when no identity is authenticated; at most 128 UTF-8 bytes without ASCII controls. | `configured_identifier` |
| `actor_role` | `details.actor_role` | Current viewer, operator or administrator role; null for an unauthenticated actor. | `operational` |
| `event_id` | `details.event_id` | Random 32-character lowercase hexadecimal event ID used for journal receipt confirmation. | `derived_correlation` |
| `operation` | `details.operation` | Reviewed management operation ID, or unknown_operation; never a request URI or argument. | `operational` |
| `operation_id` | `details.operation_id` | Random 32-character lowercase hexadecimal operation correlation ID; not a credential. | `derived_correlation` |
| `reason` | `reason` | Bounded management failure or reconciliation category. | `operational` |
| `result` | `details.result` | Bounded success, failed, denied, uncertain or pending result. | `operational` |
| `sequence` | `details.sequence` | Positive per-node audit sequence; retained legacy records may omit it. | `operational` |
| `source` | `details.source` | Trusted local-origin marker or observed network source. | `operational` |
| `target` | `details.target` | Bounded configuration or credential target identifier; no contents. | `operational` |
| `version` | `details.version` | Applicable positive F10 configuration version, or null when unavailable. | `operational` |

### `audit.reconciled`

A pending management audit operation was reconciled or explicitly remains unresolved.

**Owner:** `platform`

**Trigger:** A pending management audit operation was reconciled or explicitly remains unresolved.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `actor_id` | `details.actor_id` | Authenticated user ID, or null when no identity is authenticated; at most 128 UTF-8 bytes without ASCII controls. | `configured_identifier` |
| `actor_role` | `details.actor_role` | Current viewer, operator or administrator role; null for an unauthenticated actor. | `operational` |
| `event_id` | `details.event_id` | Random 32-character lowercase hexadecimal event ID used for journal receipt confirmation. | `derived_correlation` |
| `operation` | `details.operation` | Reviewed management operation ID, or unknown_operation; never a request URI or argument. | `operational` |
| `operation_id` | `details.operation_id` | Random 32-character lowercase hexadecimal operation correlation ID; not a credential. | `derived_correlation` |
| `reason` | `reason` | Bounded management failure or reconciliation category. | `operational` |
| `result` | `details.result` | Bounded success, failed, denied, uncertain or pending result. | `operational` |
| `sequence` | `details.sequence` | Positive per-node audit sequence; retained legacy records may omit it. | `operational` |
| `source` | `details.source` | Trusted local-origin marker or observed network source. | `operational` |
| `target` | `details.target` | Bounded configuration or credential target identifier; no contents. | `operational` |
| `version` | `details.version` | Applicable positive F10 configuration version, or null when unavailable. | `operational` |

### `overload_report_received`

A supported overload report was accepted or rejected.

**Owner:** `diameter`

**Trigger:** A supported overload report was accepted or rejected.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `application_id` | `msg.application_id` | Diameter application identifier. | `protocol_metadata` |
| `outcome` | `details.outcome` | Bounded overload processing outcome. | `operational` |
| `reason` | `reason` | Bounded overload transition or rejection category. | `operational` |
| `transport_protocol` | `transport.protocol` | Transport protocol for the peer connection. | `operational` |

### `overload_report_sent`

A local overload report was added to an eligible answer.

**Owner:** `diameter`

**Trigger:** A local overload report was added to an eligible answer.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `application_id` | `msg.application_id` | Diameter application identifier. | `protocol_metadata` |
| `outcome` | `details.outcome` | Bounded overload processing outcome. | `operational` |
| `reason` | `reason` | Bounded overload transition or rejection category. | `operational` |
| `transport_protocol` | `transport.protocol` | Transport protocol for the peer connection. | `operational` |

### `abatement_applied`

A request was diverted or throttled by overload treatment.

**Owner:** `diameter`

**Trigger:** A request was diverted or throttled by overload treatment.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `application_id` | `msg.application_id` | Diameter application identifier. | `protocol_metadata` |
| `outcome` | `details.outcome` | Bounded overload processing outcome. | `operational` |
| `reason` | `reason` | Bounded overload transition or rejection category. | `operational` |
| `transport_protocol` | `transport.protocol` | Transport protocol for the peer connection. | `operational` |

### `abatement_ended`

A received overload condition ended.

**Owner:** `diameter`

**Trigger:** A received overload condition ended.

**Level:** `info`

| Field | JSON path | Meaning | Sensitivity |
| --- | --- | --- | --- |
| `application_id` | `msg.application_id` | Diameter application identifier. | `protocol_metadata` |
| `outcome` | `details.outcome` | Bounded overload processing outcome. | `operational` |
| `reason` | `reason` | Bounded overload transition or rejection category. | `operational` |
| `transport_protocol` | `transport.protocol` | Transport protocol for the peer connection. | `operational` |


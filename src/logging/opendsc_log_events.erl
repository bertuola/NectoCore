-module(opendsc_log_events).
-moduledoc <<
    "Authoritative descriptions, levels, and field meanings for connectivity and routing events.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration.\n"
>>.
-export([
    events/0,
    lookup/1,
    common_fields/0,
    common_field_definitions/0,
    field_definitions/0,
    field_path/1,
    sensitivity/1,
    allowed_fields/0,
    level/2
]).

-type event() :: #{
    name := binary(),
    description := binary(),
    trigger := binary(),
    level := error | warning | info | debug | conditional,
    fields := [{atom(), binary()}]
}.

-doc "Return the sorted event catalogue with descriptions, default/conditional levels, and event-specific field meanings. Introduced in 0.1.0.".
-spec events() -> [event()].
events() ->
    [
        definition(
            <<"topology.identity_hidden">>,
            <<"An internal Diameter identity was hidden for a partner.">>,
            debug,
            [
                {partner_id, <<"Configured partner identifier.">>},
                {application_id, <<"Diameter application identifier.">>},
                {avp_category, <<"Bounded host-AVP category.">>},
                {internal_host, <<"Internal Diameter identity for operator diagnosis.">>},
                {pseudonym, <<"Partner-facing pseudonym.">>}
            ]
        ),
        definition(
            <<"topology.pseudonym_resolved">>,
            <<"A partner pseudonym was resolved to an internal identity.">>,
            debug,
            [
                {partner_id, <<"Configured partner identifier.">>},
                {application_id, <<"Diameter application identifier.">>},
                {avp_category, <<"Bounded host-AVP category.">>},
                {internal_host, <<"Internal Diameter identity for operator diagnosis.">>},
                {pseudonym, <<"Partner-facing pseudonym.">>}
            ]
        ),
        definition(
            <<"topology.pseudonym_unresolvable">>,
            <<"A pseudonym could not be resolved safely.">>,
            warning,
            [
                {partner_id, <<"Configured partner identifier.">>},
                {application_id, <<"Diameter application identifier.">>},
                {avp_category, <<"Bounded host-AVP category.">>},
                {reason, <<"Bounded pseudonym-resolution failure category.">>}
            ]
        ),
        definition(
            <<"topology.key_rotated">>,
            <<"A topology-hiding active key became valid.">>,
            info,
            [
                {key_id, <<"DNS-safe active key identifier.">>},
                {reason, <<"Bounded key-rotation outcome.">>}
            ]
        ),
        definition(
            <<"alarm.acknowledged">>,
            <<"An active alarm was acknowledged.">>,
            info,
            alarm_fields()
        ),
        definition(
            <<"alarm.changed">>,
            <<"An active alarm changed.">>,
            warning,
            alarm_fields()
        ),
        definition(
            <<"alarm.cleared">>,
            <<"An active alarm cleared.">>,
            info,
            alarm_fields()
        ),
        definition(
            <<"alarm.disabled">>,
            <<"Alarm management is disabled on this platform.">>,
            warning,
            [{reason, <<"Reason alarm management is disabled.">>}]
        ),
        definition(
            <<"alarm.disk_sampler.error">>,
            <<"The disk sampler could not start or complete an operational action.">>,
            error,
            [{reason, <<"Bounded disk-sampler startup or service failure category.">>}]
        ),
        definition(
            <<"alarm.disk_sampler.request_rejected">>,
            <<"The disk sampler rejected an invalid or unauthenticated request.">>,
            warning,
            [{reason, <<"Bounded disk-sampler request rejection category.">>}]
        ),
        definition(
            <<"alarm.raised">>,
            <<"An alarm condition became active.">>,
            warning,
            alarm_fields()
        ),
        definition(
            <<"backend.answered">>,
            <<"A backend produced a valid answer.">>,
            info,
            [
                {backend_id, <<"Configured backend identifier.">>},
                {application_id, <<"Diameter application identifier.">>},
                {command_code, <<"Diameter command code.">>},
                {result_class, <<"Base result, experimental result, or complete answer.">>}
            ]
        ),
        definition(
            <<"backend.deadline_exceeded">>,
            <<"A backend callback exceeded its configured deadline.">>,
            warning,
            [
                {backend_id, <<"Configured backend identifier.">>},
                {application_id, <<"Diameter application identifier.">>}
            ]
        ),
        definition(
            <<"backend.duplicate.evicted">>,
            <<"The oldest completed backend duplicate answer was evicted.">>,
            warning,
            [{reason, <<"Bounded eviction reason.">>}]
        ),
        definition(
            <<"backend.duplicate.joined">>,
            <<"A middleware duplicate joined an in-flight backend request.">>,
            debug,
            [{backend_id, <<"Configured backend identifier.">>}]
        ),
        definition(
            <<"backend.duplicate.replayed">>,
            <<"A middleware duplicate received a stored backend answer.">>,
            debug,
            [{backend_id, <<"Configured backend identifier.">>}]
        ),
        definition(
            <<"backend.duplicate.store_full">>,
            <<"A backend request was rejected because every duplicate-store record is in flight.">>,
            warning,
            [{backend_id, <<"Configured backend identifier.">>}]
        ),
        definition(
            <<"backend.failed">>,
            <<"A backend crashed or returned an invalid result.">>,
            warning,
            [
                {backend_id, <<"Configured backend identifier.">>},
                {application_id, <<"Diameter application identifier.">>},
                {reason, <<"Bounded backend failure category.">>}
            ]
        ),
        definition(
            <<"backend.request.delivered">>,
            <<"A permitted request was delivered to a backend.">>,
            info,
            [
                {backend_id, <<"Configured backend identifier.">>},
                {application_id, <<"Diameter application identifier.">>},
                {command_code, <<"Diameter command code.">>}
            ]
        ),
        definition(
            <<"backend.request.sent">>,
            <<"A backend-originated request entered the outbound routing path.">>,
            info,
            [
                {backend_id, <<"Configured backend identifier.">>},
                {application_id, <<"Diameter application identifier.">>},
                {command_code, <<"Diameter command code.">>},
                {outcome, <<"Bounded send outcome category.">>}
            ]
        ),
        definition(
            <<"capture.deleted">>,
            <<"A retained sanitized capture artifact was deleted.">>,
            info,
            [
                {capture_id, <<"Core-generated capture identifier.">>},
                {reason, <<"Bounded capture deletion reason.">>}
            ]
        ),
        definition(
            <<"capture.started">>,
            <<"A sanitized Diameter capture began for a configured peer.">>,
            info,
            [
                {capture_id, <<"Core-generated capture identifier.">>},
                {peer_id, <<"Configured peer identifier.">>},
                {masking_mode, <<"Bounded capture masking mode.">>},
                {duration_ms, <<"Finite authorized capture duration in milliseconds.">>}
            ]
        ),
        definition(
            <<"capture.stopped">>,
            <<"A Diameter capture stopped or expired.">>,
            info,
            [
                {capture_id, <<"Core-generated capture identifier.">>},
                {peer_id, <<"Configured peer identifier.">>},
                {reason, <<"Bounded capture stop reason.">>}
            ]
        ),
        definition(
            <<"config.bootstrap_invalid">>,
            <<"Invalid bootstrap configuration prevents startup.">>,
            error,
            [
                {setting, <<"Bootstrap setting that failed validation.">>},
                {reason, <<"Validation failure category.">>}
            ]
        ),
        definition(
            <<"config.applied">>,
            <<"A complete runtime configuration was committed.">>,
            info,
            [
                {previous_version, <<"Previously committed configuration version.">>},
                {version, <<"New committed configuration version.">>},
                {changes, <<"Bounded counts of added, removed and changed peers/routes.">>},
                {persisted, <<"Whether required durable publication completed.">>},
                {rollback_source,
                    <<"Retained source version for an explicit rollback, when applicable.">>}
            ]
        ),
        definition(
            <<"config.rejected">>,
            <<"A candidate was rejected before commit.">>,
            warning,
            [
                {version, <<"Unchanged active configuration version.">>},
                {phase, <<"Bounded phase in which rejection occurred.">>},
                {reasons, <<"Bounded field identifiers and validation reason codes.">>}
            ]
        ),
        definition(
            <<"config.apply_failed">>,
            <<"A warm configuration action failed and restoration was attempted.">>,
            warning,
            [
                {version, <<"Unchanged active configuration version.">>},
                {phase, <<"Bounded warm phase that failed.">>},
                {reason, <<"Bounded warm action failure category.">>},
                {outcome, <<"Restoration result: rolled_back or restoration_failed.">>}
            ]
        ),
        definition(
            <<"config.persisted">>,
            <<"The active configuration and required retained history were durably published.">>,
            info,
            [{version, <<"Exactly persisted active configuration version.">>}]
        ),
        definition(
            <<"config.persistence_failed">>,
            <<"A required configuration or recovery artifact remains pending persistence.">>,
            error,
            [
                {version, <<"Affected active or recovery configuration version.">>},
                {reason, <<"Bounded persistence failure category.">>},
                {pending, <<"Whether a required persistence obligation remains.">>}
            ]
        ),
        definition(
            <<"config.loaded_last_known_good">>,
            <<"Startup recovered from the standalone last-known-good configuration.">>,
            warning,
            [
                {version, <<"Recovered configuration version.">>},
                {reason, <<"Bounded primary-source failure category.">>}
            ]
        ),
        definition(
            <<"config.migrated">>,
            <<"Operational configuration was converted to the current schema format.">>,
            info,
            [
                {version, <<"Manager-assigned configuration version, when known.">>},
                {source_schema_version, <<"Input schema version.">>},
                {target_schema_version, <<"Current output schema version.">>}
            ]
        ),
        definition(
            <<"config.peer_invalid">>,
            <<"A peer-file entry was skipped after validation failed.">>,
            warning,
            [
                {path, <<"Configured peer-file path.">>},
                {index, <<"One-based peer entry index.">>},
                {field, <<"Invalid field name, when known.">>},
                {reason, <<"Validation failure category.">>}
            ]
        ),
        definition(
            <<"config.diameter_file_invalid">>,
            <<"The primary configuration could not be decoded or validated and no last-known-good source was usable; startup is refused.">>,
            error,
            [{reason, <<"File parsing, structure or preparation failure category.">>}]
        ),
        definition(
            <<"config.diameter_file_read_failed">>,
            <<"The primary configuration file is missing or unreadable and no last-known-good source was usable; startup is refused.">>,
            error,
            [{reason, <<"Read failure category.">>}]
        ),
        definition(
            <<"config.peers_loaded">>,
            <<"Peer-file processing completed with retained and skipped entry counts.">>,
            info,
            [
                {path, <<"Configured peer-file path.">>},
                {loaded, <<"Number of retained peer entries.">>},
                {skipped, <<"Number of skipped peer entries.">>}
            ]
        ),
        definition(
            <<"config.sctp_parameter_set_invalid">>,
            <<"A named SCTP parameter set was skipped after validation failed; peers that reference it are skipped.">>,
            warning,
            [
                {path, <<"Peer file path.">>},
                {field, <<"Invalid parameter name.">>},
                {reason, <<"Validation category.">>}
            ]
        ),
        definition(
            <<"config.snapshot_invalid">>,
            <<"A prepared configuration snapshot failed version, content, or routing validation.">>,
            error,
            [{reason, <<"Bounded snapshot validation failure category.">>}]
        ),
        definition(
            <<"node.starting">>,
            <<"OpenDSC began startup.">>,
            info,
            lifecycle_fields()
        ),
        definition(
            <<"node.ready">>,
            <<"OpenDSC completed configuration and local service startup and is ready.">>,
            info,
            lifecycle_fields()
        ),
        definition(
            <<"node.shutdown_started">>,
            <<"Managed shutdown began and readiness was withdrawn.">>,
            info,
            lifecycle_fields()
        ),
        definition(
            <<"node.peer_disconnect_sent">>,
            <<"A cause-2 DPR was sent to a connected peer during shutdown.">>,
            info,
            lifecycle_fields() ++ [{disconnect_cause, <<"Sent DPR Disconnect-Cause value.">>}]
        ),
        definition(
            <<"node.drain_completed">>,
            <<"Request draining and bounded shutdown completed with a terminal outcome.">>,
            conditional,
            lifecycle_fields()
        ),
        definition(
            <<"node.backup_created">>,
            <<"A backup artifact was published after all contents were validated.">>,
            info,
            lifecycle_fields()
        ),
        definition(
            <<"node.restore_completed">>,
            <<"A verified backup restore was committed.">>,
            info,
            lifecycle_fields()
        ),
        definition(
            <<"node.upgrade_started">>,
            <<"A release upgrade was requested and started.">>,
            info,
            release_lifecycle_fields()
        ),
        definition(
            <<"node.upgrade_completed">>,
            <<"A release upgrade finished with a success or failure outcome.">>,
            conditional,
            release_lifecycle_fields()
        ),
        definition(
            <<"node.rollback_performed">>,
            <<"A release rollback finished with a success or failure outcome.">>,
            conditional,
            release_lifecycle_fields()
        ),
        definition(
            <<"diameter.sctp.association_up">>,
            <<"An SCTP association was established; the transport fields carry every local and remote address and the bound device.">>,
            info,
            sctp_parameter_fields()
        ),
        definition(
            <<"diameter.sctp.association_down">>,
            <<"An SCTP association ended; the reason field carries the cause.">>,
            warning,
            []
        ),
        definition(
            <<"diameter.sctp.path_down">>,
            <<"An SCTP path of an established association became inactive; remote_address names the path.">>,
            warning,
            []
        ),
        definition(
            <<"diameter.sctp.path_up">>,
            <<"An SCTP path of an established association became active again; remote_address names the path.">>,
            info,
            []
        ),
        definition(
            <<"diameter.sctp.path_ignored">>,
            <<"A path observation was ignored because its peer, transport, generation or address was not eligible; repeated identical rejection reasons are suppressed.">>,
            debug,
            []
        ),
        definition(
            <<"diameter.sctp.parameters_inconsistent">>,
            <<"A peer's SCTP parameter set has association maximum retransmissions above the sum of the path maximum retransmissions.">>,
            warning,
            sctp_parameter_fields()
        ),
        definition(
            <<"config.route_invalid">>,
            <<"A route entry was skipped after validation failed.">>,
            warning,
            [
                {path, <<"Operational file path.">>},
                {index, <<"One-based route index; 0 identifies the default route.">>},
                {field, <<"Invalid field name.">>},
                {reason, <<"Validation category.">>}
            ]
        ),
        definition(
            <<"config.routes_loaded">>,
            <<"Operational routes loaded at startup.">>,
            info,
            [
                {path, <<"Operational file path.">>},
                {loaded, <<"Retained route count.">>},
                {skipped, <<"Skipped route count.">>}
            ]
        ),
        definition(
            <<"diameter.integration.error">>,
            <<"An OpenDSC/OTP integration or bounded-lifecycle operation failed.">>,
            error,
            [{reason, <<"Integration failure category.">>}]
        ),
        definition(
            <<"diameter.peer.admission_rejected">>,
            <<"An inbound connection failed configured identity, address-set, direction, or duplicate admission.">>,
            warning,
            [
                {reason, <<"Admission rejection category.">>},
                {offending_remote_addresses,
                    <<"SCTP remote addresses outside the candidate peer's configured address set.">>}
            ]
        ),
        definition(
            <<"diameter.peer.capx_timeout">>,
            <<"A peer did not complete the capabilities exchange before its deadline.">>,
            warning,
            [
                {direction, <<"Inbound CER wait or outbound CEA wait.">>},
                {deadline_ms, <<"Capabilities deadline in milliseconds.">>}
            ]
        ),
        definition(
            <<"diameter.peer.connect_failed">>,
            <<"A connection attempt failed.">>,
            warning,
            [{reason, <<"Connection failure category.">>}]
        ),
        definition(
            <<"diameter.peer.connecting">>,
            <<"An outbound peer connection attempt began.">>,
            info,
            []
        ),
        definition(
            <<"diameter.peer.down">>,
            <<"A peer connection reached its terminal down state.">>,
            warning,
            [
                {previous_state, <<"Peer state before termination.">>},
                {new_state, <<"Terminal peer state.">>},
                {uptime_ms, <<"Connection uptime in milliseconds, when known.">>},
                {reason, <<"Termination category, when known.">>}
            ]
        ),
        definition(
            <<"diameter.peer.dpa_timeout">>,
            <<"A sent DPR did not receive its matching DPA before the configured deadline.">>,
            warning,
            [
                {disconnect_cause, <<"DPR Disconnect-Cause value.">>},
                {deadline_ms, <<"DPA deadline in milliseconds.">>}
            ]
        ),
        definition(
            <<"diameter.peer.dpr_received">>,
            <<"A peer sent a Disconnect-Peer-Request.">>,
            info,
            [{disconnect_cause, <<"Received DPR Disconnect-Cause value.">>}]
        ),
        definition(
            <<"diameter.peer.dpr_sent">>,
            <<"OpenDSC sent a Disconnect-Peer-Request during shutdown.">>,
            info,
            [{disconnect_cause, <<"Sent DPR Disconnect-Cause value.">>}]
        ),
        definition(
            <<"diameter.peer.reconnect_scheduled">>,
            <<"OTP scheduled a peer retry after a connection or watchdog failure.">>,
            info,
            [
                {attempt, <<"Observed retry attempt number, when known.">>},
                {timer_kind, <<"OTP timer responsible for the retry.">>},
                {timing_kind, <<"Exact or bounded timing classification.">>},
                {delay_min_ms, <<"Lower bound of the OTP timer duration.">>},
                {delay_max_ms, <<"Upper bound of the OTP timer duration.">>},
                {scheduling_anchor, <<"Null when OTP's timer-rearm anchor is unavailable.">>},
                {observed_at_ms, <<"Registry monotonic observation time in milliseconds.">>}
            ]
        ),
        definition(
            <<"diameter.peer.up">>,
            <<"A peer completed capabilities exchange and became usable.">>,
            info,
            [
                {previous_state, <<"Peer state before admission.">>},
                {new_state, <<"Admitted peer state.">>},
                {uptime_ms, <<"Connection uptime in milliseconds, when known.">>}
            ]
        ),
        definition(
            <<"diameter.peer.watchdog">>,
            <<"OTP changed watchdog state for a peer; okay is informational and other transitions warn.">>,
            conditional,
            [
                {previous_state, <<"Prior watchdog state, when known.">>},
                {new_state, <<"Observed watchdog state.">>}
            ]
        ),
        definition(
            <<"diameter.realm.unreachable">>,
            <<"A previously usable configured realm route became unavailable.">>,
            warning,
            [
                {destination_realm, <<"Configured realm whose route is unavailable.">>},
                {realms_without_route, <<"Configured realms with no usable route peer.">>},
                {uptime_ms, <<"Connection uptime in milliseconds, when known.">>},
                {attempt, <<"Observed reconnect attempt number, when known.">>}
            ]
        ),
        definition(
            <<"diameter.request.invalid">>,
            <<"A malformed application request was rejected with its protocol validation result.">>,
            warning,
            [
                {command_code, <<"Diameter command code.">>},
                {application_id, <<"Diameter application identifier.">>},
                {result_code, <<"Protocol validation result code.">>}
            ]
        ),
        definition(
            <<"diameter.request.rejected">>,
            <<"A valid application request was rejected because F1 does not route application traffic.">>,
            warning,
            [
                {command_code, <<"Diameter command code.">>},
                {application_id, <<"Diameter application identifier.">>},
                {result_code, <<"Returned Diameter result code.">>}
            ]
        ),
        definition(
            <<"diameter.screening.rejected">>,
            <<"A request was rejected by a partner screening rule.">>,
            warning,
            [
                {partner_id, <<"Configured partner identifier, when available.">>},
                {screening_rule, <<"Bounded screening rule category.">>},
                {screening_action, <<"Configured answer or discard action.">>}
            ]
        ),
        definition(
            <<"diameter.screening.spoofed">>,
            <<"A request origin realm did not match its connection partner.">>,
            warning,
            [
                {partner_id, <<"Configured partner identifier.">>},
                {screening_rule, <<"Bounded origin-realm screening category.">>}
            ]
        ),
        definition(
            <<"diameter.validation.failed">>,
            <<"A request, answer or modified request failed validation.">>,
            warning,
            [
                {validation_stage, <<"Bounded request, answer or modification stage.">>},
                {result_code, <<"Diameter error code, when available.">>},
                {avp_code, <<"Offending AVP code, when available.">>},
                {avp_vendor_id, <<"Offending AVP vendor identifier, when available.">>}
            ]
        ),
        definition(
            <<"diameter.validation.tolerated">>,
            <<"A safely decoded S6a/S6d validation finding was tolerated for a peer.">>,
            warning,
            [
                {validation_stage, <<"Bounded request or answer validation stage.">>},
                {avp_code, <<"Offending AVP code, when available.">>},
                {avp_vendor_id, <<"Offending AVP vendor identifier, when available.">>}
            ]
        ),
        definition(
            <<"diameter.policy.modified">>,
            <<"A configured proxy policy removed an AVP.">>,
            debug,
            [
                {partner_id, <<"Configured partner identifier.">>},
                {rule_index, <<"Configured removal rule's one-based index.">>},
                {avp_code, <<"Removed AVP code.">>},
                {avp_vendor_id, <<"Removed AVP vendor identifier, when applicable.">>}
            ]
        ),
        definition(
            <<"diameter.routing.failover">>,
            <<"An alternate eligible peer attempt started after connection failure, opt-in timeout or configured E-bit base Result-Code; not a delivery guarantee.">>,
            info,
            routing_fields() ++
                [
                    {reason,
                        <<"Bounded retry trigger: connection_failure, answer_timeout or result_code.">>},
                    {result_code, <<"Exact base Result-Code triggering retry, when applicable.">>}
                ]
        ),
        definition(
            <<"diameter.routing.forwarded">>,
            <<"A routed request reached the encoded send-intent point; not a delivery guarantee.">>,
            debug,
            routing_fields()
        ),
        definition(
            <<"diameter.routing.rejected">>,
            <<"A request failed local routing, including a late call failure or answer timeout.">>,
            warning,
            routing_fields() ++
                [
                    {result_code, <<"Returned result code.">>},
                    {reason, <<"Bounded routing failure category.">>}
                ]
        ),
        definition(
            <<"diameter.routing.selected">>,
            <<"An eligible peer was selected with tier and priority; no AVP values or configured predicate literals are emitted.">>,
            debug,
            routing_fields()
        ),
        definition(
            <<"management.request">>,
            <<"A management request completed or failed; no request payload is emitted.">>,
            info,
            management_fields()
        ),
        definition(
            <<"authorization.denied">>,
            <<"Management authorization denied an operation before its effect.">>,
            warning,
            management_fields()
        ),
        definition(
            <<"audit.intent">>,
            <<"A privileged management operation requested durable admission; publication alone does not confirm synchronization.">>,
            info,
            management_fields()
        ),
        definition(
            <<"audit.outcome">>,
            <<"A privileged management operation recorded its bounded result; publication alone does not confirm synchronization.">>,
            info,
            management_fields()
        ),
        definition(
            <<"audit.reconciled">>,
            <<"A pending management audit operation was reconciled or explicitly remains unresolved.">>,
            info,
            management_fields()
        ),
        definition(
            <<"overload_report_received">>,
            <<"A supported overload report was accepted or rejected.">>,
            info,
            overload_fields()
        ),
        definition(
            <<"overload_report_sent">>,
            <<"A local overload report was added to an eligible answer.">>,
            info,
            overload_fields()
        ),
        definition(
            <<"abatement_applied">>,
            <<"A request was diverted or throttled by overload treatment.">>,
            info,
            overload_fields()
        ),
        definition(
            <<"abatement_ended">>,
            <<"A received overload condition ended.">>,
            info,
            overload_fields()
        )
    ].

overload_fields() ->
    [
        {application_id, <<"Diameter application identifier.">>},
        {transport_protocol, <<"Transport protocol for the peer connection.">>},
        {reason, <<"Bounded overload transition or rejection category.">>},
        {outcome, <<"Bounded overload processing outcome.">>}
    ].

-doc "Look up a registered event by stable binary name. Returns `{ok, Definition}` or `error`. Introduced in 0.1.0.".
-spec lookup(binary()) -> {ok, event()} | error.
lookup(Name) ->
    case lists:keyfind(Name, 1, [{maps:get(name, E), E} || E <- events()]) of
        {Name, Definition} -> {ok, Definition};
        false -> error
    end.

-doc "Return common context fields present on every normalized event, including explicit nulls for unavailable values. Introduced in 0.1.0.".
-spec common_fields() -> [atom()].
common_fields() ->
    [Field || {Field, _Meaning} <- common_field_definitions()].

-doc "Return common context fields with their meanings; values unavailable for a particular event are explicitly null. Introduced in 0.1.0.".
-spec common_field_definitions() -> [{atom(), binary()}].
common_field_definitions() ->
    [
        {node, <<"OTP node name.">>},
        {service, <<"OpenDSC service identity.">>},
        {origin_host, <<"Configured local Diameter Origin-Host.">>},
        {origin_realm, <<"Configured local Diameter Origin-Realm.">>},
        {peer_id, <<"Configured peer identifier, when associated.">>},
        {peer_origin_host,
            <<"Peer identity observed from CER/CEA or configuration, with provenance.">>},
        {peer_origin_realm,
            <<"Peer realm observed from CER/CEA or configuration, with provenance.">>},
        {identity_source,
            <<"Origin of the peer identity values, such as CER, CEA, or configuration.">>},
        {configured_origin_host,
            <<"Configured peer Origin-Host, retained separately from the exchanged identity.">>},
        {configured_origin_realm,
            <<"Configured peer Origin-Realm, retained separately from the exchanged identity.">>},
        {vendor_id, <<"Configured local Vendor-Id.">>},
        {product_name, <<"Configured local Product-Name.">>},
        {applications, <<"Diameter application identifiers associated with the connection.">>},
        {role, <<"Connection role, when known.">>},
        {direction, <<"Inbound or outbound connection direction, when known.">>},
        {local_address, <<"Actual local socket address, when available.">>},
        {local_port, <<"Actual local socket port, when available.">>},
        {remote_address, <<"Actual remote socket address, when available.">>},
        {remote_port, <<"Actual remote socket port, when available.">>},
        {sctp_local_addresses,
            <<"Every local address of a multihomed SCTP association, when available.">>},
        {sctp_remote_addresses,
            <<"Every remote address of a multihomed SCTP association, when available.">>},
        {bound_device, <<"Linux interface or VRF device the socket is bound to, when configured.">>}
    ].

-doc "Return the complete scalar field inventory with nested JSON path, meaning, and sensitivity class. Introduced in 0.1.0.".
-spec field_definitions() -> [{atom(), binary(), binary(), atom()}].
field_definitions() ->
    Names = lists:usort(
        [
            ts,
            level,
            event,
            node,
            service,
            local,
            peer,
            transport,
            state,
            reason,
            connection,
            msg,
            impact,
            details
        ] ++ allowed_fields()
    ),
    [
        {Name, field_path(Name), field_meaning(Name), sensitivity(Name)}
     || Name <- Names
    ].

-doc "Return the nested JSON path for a registered input field or schema property. Introduced in 0.1.0.".
-spec field_path(atom()) -> binary().
field_path(ts) -> <<"ts">>;
field_path(level) -> <<"level">>;
field_path(event) -> <<"event">>;
field_path(node) -> <<"node">>;
field_path(service) -> <<"service">>;
field_path(local) -> <<"local">>;
field_path(peer) -> <<"peer">>;
field_path(transport) -> <<"transport">>;
field_path(state) -> <<"state">>;
field_path(reason) -> <<"reason">>;
field_path(connection) -> <<"connection">>;
field_path(msg) -> <<"msg">>;
field_path(impact) -> <<"impact">>;
field_path(details) -> <<"details">>;
field_path(origin_host) -> <<"local.origin_host">>;
field_path(origin_realm) -> <<"local.origin_realm">>;
field_path(peer_id) -> <<"peer.id">>;
field_path(peer_origin_host) -> <<"peer.origin_host">>;
field_path(peer_origin_realm) -> <<"peer.origin_realm">>;
field_path(identity_source) -> <<"peer.identity_source">>;
field_path(configured_origin_host) -> <<"peer.configured_origin_host">>;
field_path(configured_origin_realm) -> <<"peer.configured_origin_realm">>;
field_path(vendor_id) -> <<"peer.vendor_id">>;
field_path(product_name) -> <<"peer.product_name">>;
field_path(applications) -> <<"peer.applications">>;
field_path(role) -> <<"peer.role">>;
field_path(direction) -> <<"peer.direction">>;
field_path(transport_protocol) -> <<"transport.protocol">>;
field_path(local_address) -> <<"transport.local_address">>;
field_path(local_port) -> <<"transport.local_port">>;
field_path(remote_address) -> <<"transport.remote_address">>;
field_path(remote_port) -> <<"transport.remote_port">>;
field_path(sctp_local_addresses) -> <<"transport.local_addresses">>;
field_path(sctp_remote_addresses) -> <<"transport.remote_addresses">>;
field_path(bound_device) -> <<"transport.bind_device">>;
field_path(previous_state) -> <<"state.from">>;
field_path(new_state) -> <<"state.to">>;
field_path(reason_detail) -> <<"reason.detail">>;
field_path(deadline_ms) -> <<"reason.deadline_ms">>;
field_path(disconnect_cause) -> <<"reason.disconnect_cause">>;
field_path(uptime_ms) -> <<"connection.uptime_ms">>;
field_path(attempt) -> <<"connection.reconnect_attempt">>;
field_path(timer_kind) -> <<"connection.timer_kind">>;
field_path(timing_kind) -> <<"connection.timing_kind">>;
field_path(delay_min_ms) -> <<"connection.delay_min_ms">>;
field_path(delay_max_ms) -> <<"connection.delay_max_ms">>;
field_path(scheduling_anchor) -> <<"connection.scheduling_anchor">>;
field_path(observed_at_ms) -> <<"connection.observed_at_ms">>;
field_path(route_peer_id) -> <<"msg.route_peer_id">>;
field_path(session_id_hash) -> <<"msg.session_id_hash">>;
field_path(hop_by_hop_id) -> <<"msg.hop_by_hop_id">>;
field_path(end_to_end_id) -> <<"msg.end_to_end_id">>;
field_path(command_code) -> <<"msg.command_code">>;
field_path(application_id) -> <<"msg.application_id">>;
field_path(message_origin_host) -> <<"msg.message_origin_host">>;
field_path(destination_realm) -> <<"msg.destination_realm">>;
field_path(result_code) -> <<"msg.result_code">>;
field_path(realms_without_route) -> <<"impact.realms_without_route">>;
field_path(Field) -> <<"details.", (atom_to_binary(Field, utf8))/binary>>.

-doc "Return the sensitivity class that controls whether a registered event field is emitted, masked, or suppressed. Introduced in 0.1.0.".
-spec sensitivity(atom()) -> atom().
sensitivity(imsi) -> imsi;
sensitivity(msisdn) -> msisdn;
sensitivity(subscriber_identifier) -> subscriber_identifier;
sensitivity(ue_ipv4) -> ue_ipv4;
sensitivity(ue_ipv6) -> ue_ipv6;
sensitivity(authentication_material) -> never_log;
sensitivity(subscriber_profile) -> never_log;
sensitivity(payload) -> never_log;
sensitivity(packet) -> never_log;
sensitivity(session_id) -> never_log;
sensitivity(imsi_mnc_digits) -> never_log;
sensitivity(msisdn_country_code_length) -> never_log;
sensitivity(peer_id) -> configured_identifier;
sensitivity(partner_id) -> configured_identifier;
sensitivity(backend_id) -> configured_identifier;
sensitivity(actor_id) -> configured_identifier;
sensitivity(alarm_object_id) -> configured_identifier;
sensitivity(route_peer_id) -> configured_identifier;
sensitivity(session_id_hash) -> derived_correlation;
sensitivity(capture_id) -> derived_correlation;
sensitivity(trace_id) -> derived_correlation;
sensitivity(span_id) -> derived_correlation;
sensitivity(operation_id) -> derived_correlation;
sensitivity(event_id) -> derived_correlation;
sensitivity(origin_host) -> network_identity;
sensitivity(origin_realm) -> network_identity;
sensitivity(peer_origin_host) -> network_identity;
sensitivity(peer_origin_realm) -> network_identity;
sensitivity(configured_origin_host) -> network_identity;
sensitivity(configured_origin_realm) -> network_identity;
sensitivity(message_origin_host) -> network_identity;
sensitivity(destination_realm) -> network_identity;
sensitivity(realms_without_route) -> network_identity;
sensitivity(command_code) -> protocol_metadata;
sensitivity(application_id) -> protocol_metadata;
sensitivity(hop_by_hop_id) -> protocol_metadata;
sensitivity(end_to_end_id) -> protocol_metadata;
sensitivity(result_code) -> protocol_metadata;
sensitivity(avp_code) -> protocol_metadata;
sensitivity(avp_vendor_id) -> protocol_metadata;
sensitivity(_) -> operational.

field_meaning(ts) ->
    <<"RFC 3339 UTC event timestamp with six fractional digits.">>;
field_meaning(level) ->
    <<"Structured event severity.">>;
field_meaning(event) ->
    <<"Stable structured event name.">>;
field_meaning(local) ->
    <<"Local identity context object.">>;
field_meaning(peer) ->
    <<"Peer identity and capability context object.">>;
field_meaning(transport) ->
    <<"Observed transport endpoint context object.">>;
field_meaning(state) ->
    <<"State transition context object.">>;
field_meaning(reason) ->
    <<"Bounded reason context object.">>;
field_meaning(connection) ->
    <<"Connection lifecycle and retry context object.">>;
field_meaning(msg) ->
    <<"Safe Diameter message context object.">>;
field_meaning(impact) ->
    <<"Operational impact context object.">>;
field_meaning(details) ->
    <<"Allowlisted event-specific fields.">>;
field_meaning(node) ->
    <<"OTP node identity.">>;
field_meaning(service) ->
    <<"OpenDSC service identity.">>;
field_meaning(index) ->
    <<"One-based peer or route entry index; 0 identifies the default route.">>;
field_meaning(capture_id) ->
    <<"Core-generated capture identifier.">>;
field_meaning(duration_ms) ->
    <<"Finite duration in milliseconds.">>;
field_meaning(masking_mode) ->
    <<"Bounded capture masking mode.">>;
field_meaning(trace_id) ->
    <<"Canonical lowercase hexadecimal OpenTelemetry trace identifier.">>;
field_meaning(span_id) ->
    <<"Canonical lowercase hexadecimal OpenTelemetry span identifier.">>;
field_meaning(transport_protocol) ->
    <<"Transport protocol.">>;
field_meaning(reason_detail) ->
    <<"Safe bounded reason detail, when known.">>;
field_meaning(imsi) ->
    <<"Partially masked IMSI; MCC and MNC are retained.">>;
field_meaning(msisdn) ->
    <<"Partially masked MSISDN; country code is retained.">>;
field_meaning(subscriber_identifier) ->
    <<"Never emitted as a raw subscriber identifier.">>;
field_meaning(ue_ipv4) ->
    <<"Partially masked UE IPv4 address.">>;
field_meaning(ue_ipv6) ->
    <<"Partially masked UE IPv6 address.">>;
field_meaning(authentication_material) ->
    <<"Never emitted; authentication material is prohibited.">>;
field_meaning(subscriber_profile) ->
    <<"Never emitted; subscriber-profile data is prohibited.">>;
field_meaning(payload) ->
    <<"Never emitted; message payload is prohibited.">>;
field_meaning(packet) ->
    <<"Never emitted; packet data is prohibited.">>;
field_meaning(session_id) ->
    <<"Never emitted; raw Session-Id is prohibited.">>;
field_meaning(imsi_mnc_digits) ->
    <<"Private masking metadata; never emitted.">>;
field_meaning(msisdn_country_code_length) ->
    <<"Private masking metadata; never emitted.">>;
field_meaning(Field) ->
    case lists:keyfind(Field, 1, common_field_definitions()) of
        {Field, Meaning} ->
            Meaning;
        false ->
            case
                lists:keyfind(
                    Field,
                    1,
                    lists:append([maps:get(fields, E) || E <- events()])
                )
            of
                {Field, EventMeaning} -> EventMeaning;
                false -> <<"Allowlisted event-specific field.">>
            end
    end.

-doc "Return the complete allowlist of common and event-specific context fields. Unknown fields are discarded. Introduced in 0.1.0.".
-spec allowed_fields() -> [atom()].
allowed_fields() ->
    lists:usort(
        common_fields() ++
            [
                backend_id,
                actor_id,
                actor_role,
                operation,
                result,
                operation_id,
                event_id,
                capture_id,
                duration_ms,
                masking_mode,
                trace_id,
                span_id,
                result_class,
                reason,
                offending_remote_addresses,
                previous_state,
                new_state,
                uptime_ms,
                attempt,
                timer_kind,
                timing_kind,
                delay_min_ms,
                delay_max_ms,
                scheduling_anchor,
                observed_at_ms,
                deadline_ms,
                disconnect_cause,
                command_code,
                application_id,
                result_code,
                path,
                loaded,
                skipped,
                index,
                field,
                setting,
                previous_version,
                version,
                target,
                source,
                sequence,
                changes,
                persisted,
                rollback_source,
                phase,
                reasons,
                outcome,
                pending,
                source_schema_version,
                target_schema_version,
                from_version,
                to_version,
                route_peer_id,
                partner_id,
                avp_category,
                internal_host,
                pseudonym,
                key_id,
                screening_rule,
                screening_action,
                validation_stage,
                rule_index,
                avp_code,
                avp_vendor_id,
                route_tier,
                priority,
                session_id_hash,
                hop_by_hop_id,
                end_to_end_id,
                message_origin_host,
                destination_realm,
                transport_protocol,
                reason_detail,
                sctp_parameter_set,
                heartbeat_ms,
                path_max_retrans,
                assoc_max_retrans,
                rto_initial_ms,
                rto_min_ms,
                rto_max_ms,
                sack_delay_ms,
                path_count,
                realms_without_route,
                alarm_type,
                alarm_object_kind,
                alarm_object_id,
                alarm_severity,
                alarm_event_type,
                alarm_probable_cause,
                alarm_acknowledged,
                alarm_transition_id,
                alarm_replayed,
                imsi,
                imsi_mnc_digits,
                msisdn,
                msisdn_country_code_length,
                subscriber_identifier,
                ue_ipv4,
                ue_ipv6,
                authentication_material,
                subscriber_profile,
                payload,
                packet,
                session_id
            ]
    ).

-doc "Return the existing event-specific logger level; watchdog okay is info, other watchdog states warn, and unknown events default to info. Introduced in 0.1.0.".
-spec level(binary(), map()) -> error | warning | info | debug.
level(<<"topology.identity_hidden">>, _) -> debug;
level(<<"topology.pseudonym_resolved">>, _) -> debug;
level(<<"topology.pseudonym_unresolvable">>, _) -> warning;
level(<<"topology.key_rotated">>, _) -> info;
level(<<"diameter.routing.forwarded">>, _) -> debug;
level(<<"diameter.routing.selected">>, _) -> debug;
level(<<"diameter.policy.modified">>, _) -> debug;
level(<<"diameter.screening.rejected">>, _) -> warning;
level(<<"diameter.screening.spoofed">>, _) -> warning;
level(<<"diameter.validation.failed">>, _) -> warning;
level(<<"diameter.validation.tolerated">>, _) -> warning;
level(<<"diameter.routing.failover">>, _) -> info;
level(<<"alarm.raised">>, _) -> warning;
level(<<"alarm.changed">>, _) -> warning;
level(<<"authorization.denied">>, _) -> warning;
level(<<"alarm.disk_sampler.error">>, _) -> error;
level(<<"alarm.disk_sampler.request_rejected">>, _) -> warning;
level(<<"diameter.routing.rejected">>, _) -> warning;
level(<<"config.route_invalid">>, _) -> warning;
level(<<"config.bootstrap_invalid">>, _) -> error;
level(<<"config.diameter_file_invalid">>, _) -> error;
level(<<"config.diameter_file_read_failed">>, _) -> error;
level(<<"config.persistence_failed">>, _) -> error;
level(<<"config.apply_failed">>, #{outcome := restoration_failed}) -> error;
level(<<"config.apply_failed">>, _) -> warning;
level(<<"node.drain_completed">>, #{outcome := drained}) -> info;
level(<<"node.drain_completed">>, #{outcome := deadline_expired}) -> warning;
level(<<"node.drain_completed">>, #{outcome := disconnect_failed}) -> error;
level(<<"node.drain_completed">>, #{outcome := teardown_failed}) -> error;
level(<<"node.drain_completed">>, _) -> warning;
level(<<"node.upgrade_completed">>, #{outcome := succeeded}) -> info;
level(<<"node.upgrade_completed">>, _) -> error;
level(<<"node.rollback_performed">>, #{outcome := succeeded}) -> info;
level(<<"node.rollback_performed">>, _) -> error;
level(<<"config.rejected">>, _) -> warning;
level(<<"config.loaded_last_known_good">>, _) -> warning;
level(<<"diameter.integration.error">>, _) -> error;
level(<<"diameter.peer.watchdog">>, #{new_state := okay}) -> info;
level(<<"diameter.peer.watchdog">>, _) -> warning;
level(<<"diameter.peer.connect_failed">>, _) -> warning;
level(<<"diameter.peer.capx_timeout">>, _) -> warning;
level(<<"diameter.peer.admission_rejected">>, _) -> warning;
level(<<"diameter.peer.down">>, _) -> warning;
level(<<"diameter.realm.unreachable">>, _) -> warning;
level(<<"diameter.peer.dpa_timeout">>, _) -> warning;
level(<<"diameter.request.rejected">>, _) -> warning;
level(<<"diameter.request.invalid">>, _) -> warning;
level(<<"config.peer_invalid">>, _) -> warning;
level(<<"config.sctp_parameter_set_invalid">>, _) -> warning;
level(<<"diameter.sctp.association_up">>, _) -> info;
level(<<"diameter.sctp.path_down">>, _) -> warning;
level(<<"diameter.sctp.path_up">>, _) -> info;
level(<<"diameter.sctp.path_ignored">>, _) -> debug;
level(<<"diameter.sctp.parameters_inconsistent">>, _) -> warning;
level(<<"diameter.sctp.association_down">>, _) -> warning;
level(_, _) -> info.

definition(Name, Description, Level, Fields) ->
    #{
        name => Name,
        description => Description,
        trigger => Description,
        level => Level,
        fields => Fields
    }.

management_fields() ->
    [
        {actor_id,
            <<"Authenticated user ID, or null when no identity is authenticated; at most 128 UTF-8 bytes without ASCII controls.">>},
        {actor_role,
            <<"Current viewer, operator or administrator role; null for an unauthenticated actor.">>},
        {operation,
            <<"Reviewed management operation ID, or unknown_operation; never a request URI or argument.">>},
        {result, <<"Bounded success, failed, denied, uncertain or pending result.">>},
        {operation_id,
            <<"Random 32-character lowercase hexadecimal operation correlation ID; not a credential.">>},
        {event_id,
            <<"Random 32-character lowercase hexadecimal event ID used for journal receipt confirmation.">>},
        {version, <<"Applicable positive F10 configuration version, or null when unavailable.">>},
        {target, <<"Bounded configuration or credential target identifier; no contents.">>},
        {source, <<"Trusted local-origin marker or observed network source.">>},
        {sequence, <<"Positive per-node audit sequence; retained legacy records may omit it.">>},
        {reason, <<"Bounded management failure or reconciliation category.">>}
    ].

lifecycle_fields() ->
    [
        {phase, <<"Bounded lifecycle phase.">>},
        {outcome, <<"Bounded lifecycle operation outcome.">>}
    ].

release_lifecycle_fields() ->
    lifecycle_fields() ++
        [
            {from_version, <<"Previous or currently active release SemVer.">>},
            {to_version, <<"Target or resulting release SemVer.">>}
        ].

sctp_parameter_fields() ->
    [
        {sctp_parameter_set, <<"Configured SCTP parameter-set name; default when omitted.">>},
        {heartbeat_ms, <<"Resolved heartbeat interval in milliseconds.">>},
        {path_max_retrans, <<"Resolved maximum retransmissions per path.">>},
        {assoc_max_retrans, <<"Resolved maximum retransmissions per association.">>},
        {rto_initial_ms, <<"Resolved initial retransmission timeout in milliseconds.">>},
        {rto_min_ms, <<"Resolved minimum retransmission timeout in milliseconds.">>},
        {rto_max_ms, <<"Resolved maximum retransmission timeout in milliseconds.">>},
        {sack_delay_ms, <<"Resolved SACK delay in milliseconds.">>},
        {path_count, <<"Configured number of remote paths, one or two.">>}
    ].

alarm_fields() ->
    [
        {alarm_type, <<"Registered alarm type.">>},
        {alarm_object_kind, <<"Managed object category.">>},
        {alarm_object_id, <<"Configured object identity or hashed local disk mount.">>},
        {alarm_severity, <<"Current perceived severity.">>},
        {alarm_event_type, <<"Alarm event type.">>},
        {alarm_probable_cause, <<"Bounded probable cause.">>},
        {alarm_acknowledged, <<"Whether the alarm is acknowledged, or null for a replay.">>},
        {alarm_transition_id, <<"Stable opaque transition identifier in lowercase hexadecimal.">>},
        {alarm_replayed, <<"Whether this event replays retained alarm history.">>}
    ].

routing_fields() ->
    [
        {route_peer_id, <<"Configured target peer id, when resolved.">>},
        {route_tier, <<"Selected routing tier: direct, exact, wildcard or default.">>},
        {priority, <<"Selected candidate priority.">>},
        {session_id_hash, <<"Lowercase SHA-256 of Session-Id bytes, or null.">>},
        {hop_by_hop_id, <<"Incoming Hop-by-Hop Identifier.">>},
        {end_to_end_id, <<"Incoming End-to-End Identifier.">>},
        {command_code, <<"Diameter command code.">>},
        {application_id, <<"Diameter application identifier.">>},
        {message_origin_host, <<"Validated bounded message Origin-Host, or null.">>},
        {destination_realm, <<"Validated bounded Destination-Realm, or null.">>}
    ].

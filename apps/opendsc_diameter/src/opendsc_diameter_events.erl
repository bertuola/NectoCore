-module(opendsc_diameter_events).
-moduledoc "Diameter-owned structured event definitions.".
-behaviour(nexgen_log_events).
-export([definitions/0]).

-doc "Return the owner-local event definitions and metadata. Introduced in 0.1.0. Unreleased P1 addition.".
-spec definitions() -> map().
definitions() ->
    Common = provider_common_fields(),
    #{
        events => provider_events(),
        fields => provider_fields(),
        common_fields => [Name || {Name, _} <- Common],
        common_field_meanings => Common,
        allowed_fields => [
            actor_id,
            actor_role,
            alarm_acknowledged,
            alarm_event_type,
            alarm_object_id,
            alarm_object_kind,
            alarm_probable_cause,
            alarm_replayed,
            alarm_severity,
            alarm_transition_id,
            alarm_type,
            application_id,
            applications,
            assoc_max_retrans,
            attempt,
            authentication_material,
            avp_category,
            avp_code,
            avp_vendor_id,
            backend_id,
            bound_device,
            capture_id,
            changes,
            command_code,
            configured_origin_host,
            configured_origin_realm,
            deadline_ms,
            delay_max_ms,
            delay_min_ms,
            destination_realm,
            direction,
            disconnect_cause,
            duration_ms,
            end_to_end_id,
            event_id,
            field,
            from_version,
            heartbeat_ms,
            hop_by_hop_id,
            identity_source,
            imsi,
            imsi_mnc_digits,
            index,
            internal_host,
            key_id,
            loaded,
            local_address,
            local_port,
            masking_mode,
            message_origin_host,
            msisdn,
            msisdn_country_code_length,
            new_state,
            node,
            observed_at_ms,
            offending_remote_addresses,
            operation,
            operation_id,
            origin_host,
            origin_realm,
            outcome,
            packet,
            partner_id,
            path,
            path_count,
            path_max_retrans,
            payload,
            peer_id,
            peer_origin_host,
            peer_origin_realm,
            pending,
            persisted,
            phase,
            previous_state,
            previous_version,
            priority,
            product_name,
            pseudonym,
            realms_without_route,
            reason,
            reason_detail,
            reasons,
            remote_address,
            remote_port,
            result,
            result_class,
            result_code,
            role,
            rollback_source,
            route_peer_id,
            route_tier,
            rto_initial_ms,
            rto_max_ms,
            rto_min_ms,
            rule_index,
            sack_delay_ms,
            scheduling_anchor,
            screening_action,
            screening_rule,
            sctp_local_addresses,
            sctp_parameter_set,
            sctp_remote_addresses,
            sequence,
            service,
            session_id,
            session_id_hash,
            setting,
            skipped,
            source,
            source_schema_version,
            span_id,
            subscriber_identifier,
            subscriber_profile,
            target,
            target_schema_version,
            timer_kind,
            timing_kind,
            to_version,
            trace_id,
            transport_protocol,
            ue_ipv4,
            ue_ipv6,
            uptime_ms,
            validation_stage,
            vendor_id,
            version
        ],
        event_order => #{
            <<"diameter.peer.dpr_sent">> =>
                64,
            <<"topology.pseudonym_resolved">> =>
                2,
            <<"diameter.screening.rejected">> =>
                71,
            <<"diameter.sctp.path_down">> =>
                50,
            <<"diameter.sctp.path_up">> =>
                51,
            <<"backend.failed">> =>
                18,
            <<"diameter.validation.failed">> =>
                73,
            <<"diameter.peer.connecting">> =>
                60,
            <<"diameter.sctp.path_ignored">> =>
                52,
            <<"diameter.peer.admission_rejected">> =>
                57,
            <<"diameter.routing.selected">> =>
                79,
            <<"abatement_ended">> =>
                88,
            <<"overload_report_sent">> =>
                86,
            <<"diameter.realm.unreachable">> =>
                68,
            <<"diameter.sctp.association_up">> =>
                48,
            <<"topology.pseudonym_unresolvable">> =>
                3,
            <<"diameter.routing.rejected">> =>
                78,
            <<"diameter.request.rejected">> =>
                70,
            <<"backend.duplicate.store_full">> =>
                17,
            <<"diameter.peer.reconnect_scheduled">> =>
                65,
            <<"topology.key_rotated">> =>
                4,
            <<"diameter.integration.error">> =>
                56,
            <<"topology.identity_hidden">> =>
                1,
            <<"backend.deadline_exceeded">> =>
                13,
            <<"diameter.peer.capx_timeout">> =>
                58,
            <<"diameter.peer.up">> =>
                66,
            <<"diameter.validation.tolerated">> =>
                74,
            <<"overload_report_received">> =>
                85,
            <<"backend.request.delivered">> =>
                19,
            <<"diameter.request.invalid">> =>
                69,
            <<"diameter.policy.modified">> =>
                75,
            <<"backend.duplicate.replayed">> =>
                16,
            <<"abatement_applied">> =>
                87,
            <<"diameter.routing.forwarded">> =>
                77,
            <<"backend.answered">> =>
                12,
            <<"backend.request.sent">> =>
                20,
            <<"diameter.peer.watchdog">> =>
                67,
            <<"backend.duplicate.evicted">> =>
                14,
            <<"backend.duplicate.joined">> =>
                15,
            <<"diameter.peer.connect_failed">> =>
                59,
            <<"diameter.peer.dpa_timeout">> =>
                62,
            <<"diameter.sctp.association_down">> =>
                49,
            <<"diameter.peer.dpr_received">> =>
                63,
            <<"diameter.peer.down">> =>
                61,
            <<"diameter.routing.failover">> =>
                76,
            <<"diameter.sctp.parameters_inconsistent">> =>
                53,
            <<"diameter.screening.spoofed">> =>
                72
        },
        level_policies => #{
            <<"diameter.peer.dpr_sent">> =>
                #{default => info, rules => []},
            <<"topology.pseudonym_resolved">> =>
                #{default => debug, rules => []},
            <<"diameter.screening.rejected">> =>
                #{default => warning, rules => []},
            <<"diameter.sctp.path_down">> =>
                #{default => warning, rules => []},
            <<"diameter.sctp.path_up">> =>
                #{default => info, rules => []},
            <<"backend.failed">> =>
                #{default => info, rules => []},
            <<"diameter.validation.failed">> =>
                #{default => warning, rules => []},
            <<"diameter.peer.connecting">> =>
                #{default => info, rules => []},
            <<"diameter.sctp.path_ignored">> =>
                #{default => debug, rules => []},
            <<"diameter.peer.admission_rejected">> =>
                #{default => warning, rules => []},
            <<"diameter.routing.selected">> =>
                #{default => debug, rules => []},
            <<"abatement_ended">> =>
                #{default => info, rules => []},
            <<"overload_report_sent">> =>
                #{default => info, rules => []},
            <<"diameter.realm.unreachable">> =>
                #{default => warning, rules => []},
            <<"diameter.sctp.association_up">> =>
                #{default => info, rules => []},
            <<"topology.pseudonym_unresolvable">> =>
                #{default => warning, rules => []},
            <<"diameter.routing.rejected">> =>
                #{default => warning, rules => []},
            <<"diameter.request.rejected">> =>
                #{default => warning, rules => []},
            <<"backend.duplicate.store_full">> =>
                #{default => info, rules => []},
            <<"diameter.peer.reconnect_scheduled">> =>
                #{default => info, rules => []},
            <<"topology.key_rotated">> =>
                #{default => info, rules => []},
            <<"diameter.integration.error">> =>
                #{default => error, rules => []},
            <<"topology.identity_hidden">> =>
                #{default => debug, rules => []},
            <<"backend.deadline_exceeded">> =>
                #{default => info, rules => []},
            <<"diameter.peer.capx_timeout">> =>
                #{default => warning, rules => []},
            <<"diameter.peer.up">> =>
                #{default => info, rules => []},
            <<"diameter.validation.tolerated">> =>
                #{default => warning, rules => []},
            <<"overload_report_received">> =>
                #{default => info, rules => []},
            <<"backend.request.delivered">> =>
                #{default => info, rules => []},
            <<"diameter.request.invalid">> =>
                #{default => warning, rules => []},
            <<"diameter.policy.modified">> =>
                #{default => debug, rules => []},
            <<"backend.duplicate.replayed">> =>
                #{default => info, rules => []},
            <<"abatement_applied">> =>
                #{default => info, rules => []},
            <<"diameter.routing.forwarded">> =>
                #{default => debug, rules => []},
            <<"backend.answered">> =>
                #{default => info, rules => []},
            <<"backend.request.sent">> =>
                #{default => info, rules => []},
            <<"diameter.peer.watchdog">> =>
                #{
                    default => warning,
                    rules => [{new_state, okay, info}]
                },
            <<"backend.duplicate.evicted">> =>
                #{default => info, rules => []},
            <<"backend.duplicate.joined">> =>
                #{default => info, rules => []},
            <<"diameter.peer.connect_failed">> =>
                #{default => warning, rules => []},
            <<"diameter.peer.dpa_timeout">> =>
                #{default => warning, rules => []},
            <<"diameter.sctp.association_down">> =>
                #{default => warning, rules => []},
            <<"diameter.peer.dpr_received">> =>
                #{default => info, rules => []},
            <<"diameter.peer.down">> =>
                #{default => warning, rules => []},
            <<"diameter.routing.failover">> =>
                #{default => info, rules => []},
            <<"diameter.sctp.parameters_inconsistent">> =>
                #{default => warning, rules => []},
            <<"diameter.screening.spoofed">> =>
                #{default => warning, rules => []}
        }
    }.

provider_events() ->
    [
        #{
            name => <<"topology.identity_hidden">>,
            level => debug,
            description =>
                <<"An internal Diameter identity was hidden for a partner.">>,
            fields =>
                [
                    {partner_id, <<"Configured partner identifier.">>},
                    {application_id, <<"Diameter application identifier.">>},
                    {avp_category, <<"Bounded host-AVP category.">>},
                    {internal_host, <<"Internal Diameter identity for operator diagnosis.">>},
                    {pseudonym, <<"Partner-facing pseudonym.">>}
                ],
            trigger =>
                <<"An internal Diameter identity was hidden for a partner.">>
        },
        #{
            name => <<"topology.pseudonym_resolved">>,
            level => debug,
            description =>
                <<"A partner pseudonym was resolved to an internal identity.">>,
            fields =>
                [
                    {partner_id, <<"Configured partner identifier.">>},
                    {application_id, <<"Diameter application identifier.">>},
                    {avp_category, <<"Bounded host-AVP category.">>},
                    {internal_host, <<"Internal Diameter identity for operator diagnosis.">>},
                    {pseudonym, <<"Partner-facing pseudonym.">>}
                ],
            trigger =>
                <<"A partner pseudonym was resolved to an internal identity.">>
        },
        #{
            name => <<"topology.pseudonym_unresolvable">>,
            level => warning,
            description => <<"A pseudonym could not be resolved safely.">>,
            fields =>
                [
                    {partner_id, <<"Configured partner identifier.">>},
                    {application_id, <<"Diameter application identifier.">>},
                    {avp_category, <<"Bounded host-AVP category.">>},
                    {reason, <<"Bounded pseudonym-resolution failure category.">>}
                ],
            trigger => <<"A pseudonym could not be resolved safely.">>
        },
        #{
            name => <<"topology.key_rotated">>,
            level => info,
            description => <<"A topology-hiding active key became valid.">>,
            fields =>
                [
                    {key_id, <<"DNS-safe active key identifier.">>},
                    {reason, <<"Bounded key-rotation outcome.">>}
                ],
            trigger => <<"A topology-hiding active key became valid.">>
        },
        #{
            name => <<"backend.answered">>,
            level => info,
            description => <<"A backend produced a valid answer.">>,
            fields =>
                [
                    {backend_id, <<"Configured backend identifier.">>},
                    {application_id, <<"Diameter application identifier.">>},
                    {command_code, <<"Diameter command code.">>},
                    {result_class, <<"Base result, experimental result, or complete answer.">>}
                ],
            trigger => <<"A backend produced a valid answer.">>
        },
        #{
            name => <<"backend.deadline_exceeded">>,
            level => warning,
            description =>
                <<"A backend callback exceeded its configured deadline.">>,
            fields =>
                [
                    {backend_id, <<"Configured backend identifier.">>},
                    {application_id, <<"Diameter application identifier.">>}
                ],
            trigger => <<"A backend callback exceeded its configured deadline.">>
        },
        #{
            name => <<"backend.duplicate.evicted">>,
            level => warning,
            description =>
                <<"The oldest completed backend duplicate answer was evicted.">>,
            fields => [{reason, <<"Bounded eviction reason.">>}],
            trigger =>
                <<"The oldest completed backend duplicate answer was evicted.">>
        },
        #{
            name => <<"backend.duplicate.joined">>,
            level => debug,
            description =>
                <<"A middleware duplicate joined an in-flight backend request.">>,
            fields => [{backend_id, <<"Configured backend identifier.">>}],
            trigger =>
                <<"A middleware duplicate joined an in-flight backend request.">>
        },
        #{
            name => <<"backend.duplicate.replayed">>,
            level => debug,
            description =>
                <<"A middleware duplicate received a stored backend answer.">>,
            fields => [{backend_id, <<"Configured backend identifier.">>}],
            trigger =>
                <<"A middleware duplicate received a stored backend answer.">>
        },
        #{
            name => <<"backend.duplicate.store_full">>,
            level => warning,
            description =>
                <<"A backend request was rejected because every duplicate-store record is in flight.">>,
            fields => [{backend_id, <<"Configured backend identifier.">>}],
            trigger =>
                <<"A backend request was rejected because every duplicate-store record is in flight.">>
        },
        #{
            name => <<"backend.failed">>,
            level => warning,
            description => <<"A backend crashed or returned an invalid result.">>,
            fields =>
                [
                    {backend_id, <<"Configured backend identifier.">>},
                    {application_id, <<"Diameter application identifier.">>},
                    {reason, <<"Bounded backend failure category.">>}
                ],
            trigger => <<"A backend crashed or returned an invalid result.">>
        },
        #{
            name => <<"backend.request.delivered">>,
            level => info,
            description => <<"A permitted request was delivered to a backend.">>,
            fields =>
                [
                    {backend_id, <<"Configured backend identifier.">>},
                    {application_id, <<"Diameter application identifier.">>},
                    {command_code, <<"Diameter command code.">>}
                ],
            trigger => <<"A permitted request was delivered to a backend.">>
        },
        #{
            name => <<"backend.request.sent">>,
            level => info,
            description =>
                <<"A backend-originated request entered the outbound routing path.">>,
            fields =>
                [
                    {backend_id, <<"Configured backend identifier.">>},
                    {application_id, <<"Diameter application identifier.">>},
                    {command_code, <<"Diameter command code.">>},
                    {outcome, <<"Bounded send outcome category.">>}
                ],
            trigger =>
                <<"A backend-originated request entered the outbound routing path.">>
        },
        #{
            name => <<"diameter.sctp.association_up">>,
            level => info,
            description =>
                <<"An SCTP association was established; the transport fields carry every local and remote address and the bound device.">>,
            fields =>
                [
                    {sctp_parameter_set,
                        <<"Configured SCTP parameter-set name; default when omitted.">>},
                    {heartbeat_ms, <<"Resolved heartbeat interval in milliseconds.">>},
                    {path_max_retrans, <<"Resolved maximum retransmissions per path.">>},
                    {assoc_max_retrans, <<"Resolved maximum retransmissions per association.">>},
                    {rto_initial_ms,
                        <<"Resolved initial retransmission timeout in milliseconds.">>},
                    {rto_min_ms, <<"Resolved minimum retransmission timeout in milliseconds.">>},
                    {rto_max_ms, <<"Resolved maximum retransmission timeout in milliseconds.">>},
                    {sack_delay_ms, <<"Resolved SACK delay in milliseconds.">>},
                    {path_count, <<"Configured number of remote paths, one or two.">>}
                ],
            trigger =>
                <<"An SCTP association was established; the transport fields carry every local and remote address and the bound device.">>
        },
        #{
            name => <<"diameter.sctp.association_down">>,
            level => warning,
            description =>
                <<"An SCTP association ended; the reason field carries the cause.">>,
            fields => [],
            trigger =>
                <<"An SCTP association ended; the reason field carries the cause.">>
        },
        #{
            name => <<"diameter.sctp.path_down">>,
            level => warning,
            description =>
                <<"An SCTP path of an established association became inactive; remote_address names the path.">>,
            fields => [],
            trigger =>
                <<"An SCTP path of an established association became inactive; remote_address names the path.">>
        },
        #{
            name => <<"diameter.sctp.path_up">>,
            level => info,
            description =>
                <<"An SCTP path of an established association became active again; remote_address names the path.">>,
            fields => [],
            trigger =>
                <<"An SCTP path of an established association became active again; remote_address names the path.">>
        },
        #{
            name => <<"diameter.sctp.path_ignored">>,
            level => debug,
            description =>
                <<"A path observation was ignored because its peer, transport, generation or address was not eligible; repeated identical rejection reasons are suppressed.">>,
            fields => [],
            trigger =>
                <<"A path observation was ignored because its peer, transport, generation or address was not eligible; repeated identical rejection reasons are suppressed.">>
        },
        #{
            name => <<"diameter.sctp.parameters_inconsistent">>,
            level => warning,
            description =>
                <<"A peer's SCTP parameter set has association maximum retransmissions above the sum of the path maximum retransmissions.">>,
            fields =>
                [
                    {sctp_parameter_set,
                        <<"Configured SCTP parameter-set name; default when omitted.">>},
                    {heartbeat_ms, <<"Resolved heartbeat interval in milliseconds.">>},
                    {path_max_retrans, <<"Resolved maximum retransmissions per path.">>},
                    {assoc_max_retrans, <<"Resolved maximum retransmissions per association.">>},
                    {rto_initial_ms,
                        <<"Resolved initial retransmission timeout in milliseconds.">>},
                    {rto_min_ms, <<"Resolved minimum retransmission timeout in milliseconds.">>},
                    {rto_max_ms, <<"Resolved maximum retransmission timeout in milliseconds.">>},
                    {sack_delay_ms, <<"Resolved SACK delay in milliseconds.">>},
                    {path_count, <<"Configured number of remote paths, one or two.">>}
                ],
            trigger =>
                <<"A peer's SCTP parameter set has association maximum retransmissions above the sum of the path maximum retransmissions.">>
        },
        #{
            name => <<"diameter.integration.error">>,
            level => error,
            description =>
                <<"An OpenDSC/OTP integration or bounded-lifecycle operation failed.">>,
            fields => [{reason, <<"Integration failure category.">>}],
            trigger =>
                <<"An OpenDSC/OTP integration or bounded-lifecycle operation failed.">>
        },
        #{
            name => <<"diameter.peer.admission_rejected">>,
            level => warning,
            description =>
                <<"An inbound connection failed configured identity, address-set, direction, or duplicate admission.">>,
            fields =>
                [
                    {reason, <<"Admission rejection category.">>},
                    {offending_remote_addresses,
                        <<"SCTP remote addresses outside the candidate peer's configured address set.">>}
                ],
            trigger =>
                <<"An inbound connection failed configured identity, address-set, direction, or duplicate admission.">>
        },
        #{
            name => <<"diameter.peer.capx_timeout">>,
            level => warning,
            description =>
                <<"A peer did not complete the capabilities exchange before its deadline.">>,
            fields =>
                [
                    {direction, <<"Inbound CER wait or outbound CEA wait.">>},
                    {deadline_ms, <<"Capabilities deadline in milliseconds.">>}
                ],
            trigger =>
                <<"A peer did not complete the capabilities exchange before its deadline.">>
        },
        #{
            name => <<"diameter.peer.connect_failed">>,
            level => warning,
            description => <<"A connection attempt failed.">>,
            fields => [{reason, <<"Connection failure category.">>}],
            trigger => <<"A connection attempt failed.">>
        },
        #{
            name => <<"diameter.peer.connecting">>,
            level => info,
            description => <<"An outbound peer connection attempt began.">>,
            fields => [],
            trigger => <<"An outbound peer connection attempt began.">>
        },
        #{
            name => <<"diameter.peer.down">>,
            level => warning,
            description => <<"A peer connection reached its terminal down state.">>,
            fields =>
                [
                    {previous_state, <<"Peer state before termination.">>},
                    {new_state, <<"Terminal peer state.">>},
                    {uptime_ms, <<"Connection uptime in milliseconds, when known.">>},
                    {reason, <<"Termination category, when known.">>}
                ],
            trigger => <<"A peer connection reached its terminal down state.">>
        },
        #{
            name => <<"diameter.peer.dpa_timeout">>,
            level => warning,
            description =>
                <<"A sent DPR did not receive its matching DPA before the configured deadline.">>,
            fields =>
                [
                    {disconnect_cause, <<"DPR Disconnect-Cause value.">>},
                    {deadline_ms, <<"DPA deadline in milliseconds.">>}
                ],
            trigger =>
                <<"A sent DPR did not receive its matching DPA before the configured deadline.">>
        },
        #{
            name => <<"diameter.peer.dpr_received">>,
            level => info,
            description => <<"A peer sent a Disconnect-Peer-Request.">>,
            fields =>
                [{disconnect_cause, <<"Received DPR Disconnect-Cause value.">>}],
            trigger => <<"A peer sent a Disconnect-Peer-Request.">>
        },
        #{
            name => <<"diameter.peer.dpr_sent">>,
            level => info,
            description =>
                <<"OpenDSC sent a Disconnect-Peer-Request during shutdown.">>,
            fields => [{disconnect_cause, <<"Sent DPR Disconnect-Cause value.">>}],
            trigger =>
                <<"OpenDSC sent a Disconnect-Peer-Request during shutdown.">>
        },
        #{
            name => <<"diameter.peer.reconnect_scheduled">>,
            level => info,
            description =>
                <<"OTP scheduled a peer retry after a connection or watchdog failure.">>,
            fields =>
                [
                    {attempt, <<"Observed retry attempt number, when known.">>},
                    {timer_kind, <<"OTP timer responsible for the retry.">>},
                    {timing_kind, <<"Exact or bounded timing classification.">>},
                    {delay_min_ms, <<"Lower bound of the OTP timer duration.">>},
                    {delay_max_ms, <<"Upper bound of the OTP timer duration.">>},
                    {scheduling_anchor, <<"Null when OTP's timer-rearm anchor is unavailable.">>},
                    {observed_at_ms, <<"Registry monotonic observation time in milliseconds.">>}
                ],
            trigger =>
                <<"OTP scheduled a peer retry after a connection or watchdog failure.">>
        },
        #{
            name => <<"diameter.peer.up">>,
            level => info,
            description =>
                <<"A peer completed capabilities exchange and became usable.">>,
            fields =>
                [
                    {previous_state, <<"Peer state before admission.">>},
                    {new_state, <<"Admitted peer state.">>},
                    {uptime_ms, <<"Connection uptime in milliseconds, when known.">>}
                ],
            trigger =>
                <<"A peer completed capabilities exchange and became usable.">>
        },
        #{
            name => <<"diameter.peer.watchdog">>,
            level => conditional,
            description =>
                <<"OTP changed watchdog state for a peer; okay is informational and other transitions warn.">>,
            fields =>
                [
                    {previous_state, <<"Prior watchdog state, when known.">>},
                    {new_state, <<"Observed watchdog state.">>}
                ],
            trigger =>
                <<"OTP changed watchdog state for a peer; okay is informational and other transitions warn.">>
        },
        #{
            name => <<"diameter.realm.unreachable">>,
            level => warning,
            description =>
                <<"A previously usable configured realm route became unavailable.">>,
            fields =>
                [
                    {destination_realm, <<"Configured realm whose route is unavailable.">>},
                    {realms_without_route, <<"Configured realms with no usable route peer.">>},
                    {uptime_ms, <<"Connection uptime in milliseconds, when known.">>},
                    {attempt, <<"Observed reconnect attempt number, when known.">>}
                ],
            trigger =>
                <<"A previously usable configured realm route became unavailable.">>
        },
        #{
            name => <<"diameter.request.invalid">>,
            level => warning,
            description =>
                <<"A malformed application request was rejected with its protocol validation result.">>,
            fields =>
                [
                    {command_code, <<"Diameter command code.">>},
                    {application_id, <<"Diameter application identifier.">>},
                    {result_code, <<"Protocol validation result code.">>}
                ],
            trigger =>
                <<"A malformed application request was rejected with its protocol validation result.">>
        },
        #{
            name => <<"diameter.request.rejected">>,
            level => warning,
            description =>
                <<"A valid application request was rejected because F1 does not route application traffic.">>,
            fields =>
                [
                    {command_code, <<"Diameter command code.">>},
                    {application_id, <<"Diameter application identifier.">>},
                    {result_code, <<"Returned Diameter result code.">>}
                ],
            trigger =>
                <<"A valid application request was rejected because F1 does not route application traffic.">>
        },
        #{
            name => <<"diameter.screening.rejected">>,
            level => warning,
            description =>
                <<"A request was rejected by a partner screening rule.">>,
            fields =>
                [
                    {partner_id, <<"Configured partner identifier, when available.">>},
                    {screening_rule, <<"Bounded screening rule category.">>},
                    {screening_action, <<"Configured answer or discard action.">>}
                ],
            trigger => <<"A request was rejected by a partner screening rule.">>
        },
        #{
            name => <<"diameter.screening.spoofed">>,
            level => warning,
            description =>
                <<"A request origin realm did not match its connection partner.">>,
            fields =>
                [
                    {partner_id, <<"Configured partner identifier.">>},
                    {screening_rule, <<"Bounded origin-realm screening category.">>}
                ],
            trigger =>
                <<"A request origin realm did not match its connection partner.">>
        },
        #{
            name => <<"diameter.validation.failed">>,
            level => warning,
            description =>
                <<"A request, answer or modified request failed validation.">>,
            fields =>
                [
                    {validation_stage, <<"Bounded request, answer or modification stage.">>},
                    {result_code, <<"Diameter error code, when available.">>},
                    {avp_code, <<"Offending AVP code, when available.">>},
                    {avp_vendor_id, <<"Offending AVP vendor identifier, when available.">>}
                ],
            trigger =>
                <<"A request, answer or modified request failed validation.">>
        },
        #{
            name => <<"diameter.validation.tolerated">>,
            level => warning,
            description =>
                <<"A safely decoded S6a/S6d validation finding was tolerated for a peer.">>,
            fields =>
                [
                    {validation_stage, <<"Bounded request or answer validation stage.">>},
                    {avp_code, <<"Offending AVP code, when available.">>},
                    {avp_vendor_id, <<"Offending AVP vendor identifier, when available.">>}
                ],
            trigger =>
                <<"A safely decoded S6a/S6d validation finding was tolerated for a peer.">>
        },
        #{
            name => <<"diameter.policy.modified">>,
            level => debug,
            description => <<"A configured proxy policy removed an AVP.">>,
            fields =>
                [
                    {partner_id, <<"Configured partner identifier.">>},
                    {rule_index, <<"Configured removal rule's one-based index.">>},
                    {avp_code, <<"Removed AVP code.">>},
                    {avp_vendor_id, <<"Removed AVP vendor identifier, when applicable.">>}
                ],
            trigger => <<"A configured proxy policy removed an AVP.">>
        },
        #{
            name => <<"diameter.routing.failover">>,
            level => info,
            description =>
                <<"An alternate eligible peer attempt started after connection failure, opt-in timeout or configured E-bit base Result-Code; not a delivery guarantee.">>,
            fields =>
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
                    {destination_realm, <<"Validated bounded Destination-Realm, or null.">>},
                    {reason,
                        <<"Bounded retry trigger: connection_failure, answer_timeout or result_code.">>},
                    {result_code, <<"Exact base Result-Code triggering retry, when applicable.">>}
                ],
            trigger =>
                <<"An alternate eligible peer attempt started after connection failure, opt-in timeout or configured E-bit base Result-Code; not a delivery guarantee.">>
        },
        #{
            name => <<"diameter.routing.forwarded">>,
            level => debug,
            description =>
                <<"A routed request reached the encoded send-intent point; not a delivery guarantee.">>,
            fields =>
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
                ],
            trigger =>
                <<"A routed request reached the encoded send-intent point; not a delivery guarantee.">>
        },
        #{
            name => <<"diameter.routing.rejected">>,
            level => warning,
            description =>
                <<"A request failed local routing, including a late call failure or answer timeout.">>,
            fields =>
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
                    {destination_realm, <<"Validated bounded Destination-Realm, or null.">>},
                    {result_code, <<"Returned result code.">>},
                    {reason, <<"Bounded routing failure category.">>}
                ],
            trigger =>
                <<"A request failed local routing, including a late call failure or answer timeout.">>
        },
        #{
            name => <<"diameter.routing.selected">>,
            level => debug,
            description =>
                <<"An eligible peer was selected with tier and priority; no AVP values or configured predicate literals are emitted.">>,
            fields =>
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
                ],
            trigger =>
                <<"An eligible peer was selected with tier and priority; no AVP values or configured predicate literals are emitted.">>
        },
        #{
            name => <<"overload_report_received">>,
            level => info,
            description =>
                <<"A supported overload report was accepted or rejected.">>,
            fields =>
                [
                    {application_id, <<"Diameter application identifier.">>},
                    {transport_protocol, <<"Transport protocol for the peer connection.">>},
                    {reason, <<"Bounded overload transition or rejection category.">>},
                    {outcome, <<"Bounded overload processing outcome.">>}
                ],
            trigger => <<"A supported overload report was accepted or rejected.">>
        },
        #{
            name => <<"overload_report_sent">>,
            level => info,
            description =>
                <<"A local overload report was added to an eligible answer.">>,
            fields =>
                [
                    {application_id, <<"Diameter application identifier.">>},
                    {transport_protocol, <<"Transport protocol for the peer connection.">>},
                    {reason, <<"Bounded overload transition or rejection category.">>},
                    {outcome, <<"Bounded overload processing outcome.">>}
                ],
            trigger =>
                <<"A local overload report was added to an eligible answer.">>
        },
        #{
            name => <<"abatement_applied">>,
            level => info,
            description =>
                <<"A request was diverted or throttled by overload treatment.">>,
            fields =>
                [
                    {application_id, <<"Diameter application identifier.">>},
                    {transport_protocol, <<"Transport protocol for the peer connection.">>},
                    {reason, <<"Bounded overload transition or rejection category.">>},
                    {outcome, <<"Bounded overload processing outcome.">>}
                ],
            trigger =>
                <<"A request was diverted or throttled by overload treatment.">>
        },
        #{
            name => <<"abatement_ended">>,
            level => info,
            description => <<"A received overload condition ended.">>,
            fields =>
                [
                    {application_id, <<"Diameter application identifier.">>},
                    {transport_protocol, <<"Transport protocol for the peer connection.">>},
                    {reason, <<"Bounded overload transition or rejection category.">>},
                    {outcome, <<"Bounded overload processing outcome.">>}
                ],
            trigger => <<"A received overload condition ended.">>
        }
    ].

provider_fields() ->
    [
        {actor_id, <<"details.actor_id">>,
            <<"Authenticated user ID, or null when no identity is authenticated; at most 128 UTF-8 bytes without ASCII controls.">>,
            configured_identifier},
        {actor_role, <<"details.actor_role">>,
            <<"Current viewer, operator or administrator role; null for an unauthenticated actor.">>,
            operational},
        {alarm_acknowledged, <<"details.alarm_acknowledged">>,
            <<"Whether the alarm is acknowledged, or null for a replay.">>, operational},
        {alarm_event_type, <<"details.alarm_event_type">>, <<"Alarm event type.">>, operational},
        {alarm_object_id, <<"details.alarm_object_id">>,
            <<"Configured object identity or hashed local disk mount.">>, configured_identifier},
        {alarm_object_kind, <<"details.alarm_object_kind">>, <<"Managed object category.">>,
            operational},
        {alarm_probable_cause, <<"details.alarm_probable_cause">>, <<"Bounded probable cause.">>,
            operational},
        {alarm_replayed, <<"details.alarm_replayed">>,
            <<"Whether this event replays retained alarm history.">>, operational},
        {alarm_severity, <<"details.alarm_severity">>, <<"Current perceived severity.">>,
            operational},
        {alarm_transition_id, <<"details.alarm_transition_id">>,
            <<"Stable opaque transition identifier in lowercase hexadecimal.">>, operational},
        {alarm_type, <<"details.alarm_type">>, <<"Registered alarm type.">>, operational},
        {application_id, <<"msg.application_id">>, <<"Diameter application identifier.">>,
            protocol_metadata},
        {applications, <<"peer.applications">>,
            <<"Diameter application identifiers associated with the connection.">>, operational},
        {assoc_max_retrans, <<"details.assoc_max_retrans">>,
            <<"Resolved maximum retransmissions per association.">>, operational},
        {attempt, <<"connection.reconnect_attempt">>,
            <<"Observed retry attempt number, when known.">>, operational},
        {authentication_material, <<"details.authentication_material">>,
            <<"Never emitted; authentication material is prohibited.">>, never_log},
        {avp_category, <<"details.avp_category">>, <<"Bounded host-AVP category.">>, operational},
        {avp_code, <<"details.avp_code">>, <<"Offending AVP code, when available.">>,
            protocol_metadata},
        {avp_vendor_id, <<"details.avp_vendor_id">>,
            <<"Offending AVP vendor identifier, when available.">>, protocol_metadata},
        {backend_id, <<"details.backend_id">>, <<"Configured backend identifier.">>,
            configured_identifier},
        {bound_device, <<"transport.bind_device">>,
            <<"Linux interface or VRF device the socket is bound to, when configured.">>,
            operational},
        {capture_id, <<"details.capture_id">>, <<"Core-generated capture identifier.">>,
            derived_correlation},
        {changes, <<"details.changes">>,
            <<"Bounded counts of added, removed and changed peers/routes.">>, operational},
        {command_code, <<"msg.command_code">>, <<"Diameter command code.">>, protocol_metadata},
        {configured_origin_host, <<"peer.configured_origin_host">>,
            <<"Configured peer Origin-Host, retained separately from the exchanged identity.">>,
            network_identity},
        {configured_origin_realm, <<"peer.configured_origin_realm">>,
            <<"Configured peer Origin-Realm, retained separately from the exchanged identity.">>,
            network_identity},
        {connection, <<"connection">>, <<"Connection lifecycle and retry context object.">>,
            operational},
        {deadline_ms, <<"reason.deadline_ms">>, <<"Capabilities deadline in milliseconds.">>,
            operational},
        {delay_max_ms, <<"connection.delay_max_ms">>, <<"Upper bound of the OTP timer duration.">>,
            operational},
        {delay_min_ms, <<"connection.delay_min_ms">>, <<"Lower bound of the OTP timer duration.">>,
            operational},
        {destination_realm, <<"msg.destination_realm">>,
            <<"Configured realm whose route is unavailable.">>, network_identity},
        {details, <<"details">>, <<"Allowlisted event-specific fields.">>, operational},
        {direction, <<"peer.direction">>,
            <<"Inbound or outbound connection direction, when known.">>, operational},
        {disconnect_cause, <<"reason.disconnect_cause">>, <<"Sent DPR Disconnect-Cause value.">>,
            operational},
        {duration_ms, <<"details.duration_ms">>, <<"Finite duration in milliseconds.">>,
            operational},
        {end_to_end_id, <<"msg.end_to_end_id">>, <<"Incoming End-to-End Identifier.">>,
            protocol_metadata},
        {event, <<"event">>, <<"Stable structured event name.">>, operational},
        {event_id, <<"details.event_id">>,
            <<"Random 32-character lowercase hexadecimal event ID used for journal receipt confirmation.">>,
            derived_correlation},
        {field, <<"details.field">>, <<"Invalid field name, when known.">>, operational},
        {from_version, <<"details.from_version">>,
            <<"Previous or currently active release SemVer.">>, operational},
        {heartbeat_ms, <<"details.heartbeat_ms">>,
            <<"Resolved heartbeat interval in milliseconds.">>, operational},
        {hop_by_hop_id, <<"msg.hop_by_hop_id">>, <<"Incoming Hop-by-Hop Identifier.">>,
            protocol_metadata},
        {identity_source, <<"peer.identity_source">>,
            <<"Origin of the peer identity values, such as CER, CEA, or configuration.">>,
            operational},
        {impact, <<"impact">>, <<"Operational impact context object.">>, operational},
        {imsi, <<"details.imsi">>, <<"Partially masked IMSI; MCC and MNC are retained.">>, imsi},
        {imsi_mnc_digits, <<"details.imsi_mnc_digits">>,
            <<"Private masking metadata; never emitted.">>, never_log},
        {index, <<"details.index">>,
            <<"One-based peer or route entry index; 0 identifies the default route.">>,
            operational},
        {internal_host, <<"details.internal_host">>,
            <<"Internal Diameter identity for operator diagnosis.">>, operational},
        {key_id, <<"details.key_id">>, <<"DNS-safe active key identifier.">>, operational},
        {level, <<"level">>, <<"Structured event severity.">>, operational},
        {loaded, <<"details.loaded">>, <<"Number of retained peer entries.">>, operational},
        {local, <<"local">>, <<"Local identity context object.">>, operational},
        {local_address, <<"transport.local_address">>,
            <<"Actual local socket address, when available.">>, operational},
        {local_port, <<"transport.local_port">>, <<"Actual local socket port, when available.">>,
            operational},
        {masking_mode, <<"details.masking_mode">>, <<"Bounded capture masking mode.">>,
            operational},
        {message_origin_host, <<"msg.message_origin_host">>,
            <<"Validated bounded message Origin-Host, or null.">>, network_identity},
        {msg, <<"msg">>, <<"Safe Diameter message context object.">>, operational},
        {msisdn, <<"details.msisdn">>, <<"Partially masked MSISDN; country code is retained.">>,
            msisdn},
        {msisdn_country_code_length, <<"details.msisdn_country_code_length">>,
            <<"Private masking metadata; never emitted.">>, never_log},
        {new_state, <<"state.to">>, <<"Terminal peer state.">>, operational},
        {node, <<"node">>, <<"OTP node identity.">>, operational},
        {observed_at_ms, <<"connection.observed_at_ms">>,
            <<"Registry monotonic observation time in milliseconds.">>, operational},
        {offending_remote_addresses, <<"details.offending_remote_addresses">>,
            <<"SCTP remote addresses outside the candidate peer's configured address set.">>,
            operational},
        {operation, <<"details.operation">>,
            <<"Reviewed management operation ID, or unknown_operation; never a request URI or argument.">>,
            operational},
        {operation_id, <<"details.operation_id">>,
            <<"Random 32-character lowercase hexadecimal operation correlation ID; not a credential.">>,
            derived_correlation},
        {origin_host, <<"local.origin_host">>, <<"Configured local Diameter Origin-Host.">>,
            network_identity},
        {origin_realm, <<"local.origin_realm">>, <<"Configured local Diameter Origin-Realm.">>,
            network_identity},
        {outcome, <<"details.outcome">>, <<"Bounded send outcome category.">>, operational},
        {packet, <<"details.packet">>, <<"Never emitted; packet data is prohibited.">>, never_log},
        {partner_id, <<"details.partner_id">>, <<"Configured partner identifier.">>,
            configured_identifier},
        {path, <<"details.path">>, <<"Configured peer-file path.">>, operational},
        {path_count, <<"details.path_count">>, <<"Configured number of remote paths, one or two.">>,
            operational},
        {path_max_retrans, <<"details.path_max_retrans">>,
            <<"Resolved maximum retransmissions per path.">>, operational},
        {payload, <<"details.payload">>, <<"Never emitted; message payload is prohibited.">>,
            never_log},
        {peer, <<"peer">>, <<"Peer identity and capability context object.">>, operational},
        {peer_id, <<"peer.id">>, <<"Configured peer identifier, when associated.">>,
            configured_identifier},
        {peer_origin_host, <<"peer.origin_host">>,
            <<"Peer identity observed from CER/CEA or configuration, with provenance.">>,
            network_identity},
        {peer_origin_realm, <<"peer.origin_realm">>,
            <<"Peer realm observed from CER/CEA or configuration, with provenance.">>,
            network_identity},
        {pending, <<"details.pending">>, <<"Whether a required persistence obligation remains.">>,
            operational},
        {persisted, <<"details.persisted">>, <<"Whether required durable publication completed.">>,
            operational},
        {phase, <<"details.phase">>, <<"Bounded phase in which rejection occurred.">>, operational},
        {previous_state, <<"state.from">>, <<"Peer state before termination.">>, operational},
        {previous_version, <<"details.previous_version">>,
            <<"Previously committed configuration version.">>, operational},
        {priority, <<"details.priority">>, <<"Selected candidate priority.">>, operational},
        {product_name, <<"peer.product_name">>, <<"Configured local Product-Name.">>, operational},
        {pseudonym, <<"details.pseudonym">>, <<"Partner-facing pseudonym.">>, operational},
        {realms_without_route, <<"impact.realms_without_route">>,
            <<"Configured realms with no usable route peer.">>, network_identity},
        {reason, <<"reason">>, <<"Bounded reason context object.">>, operational},
        {reason_detail, <<"reason.detail">>, <<"Safe bounded reason detail, when known.">>,
            operational},
        {reasons, <<"details.reasons">>,
            <<"Bounded field identifiers and validation reason codes.">>, operational},
        {remote_address, <<"transport.remote_address">>,
            <<"Actual remote socket address, when available.">>, operational},
        {remote_port, <<"transport.remote_port">>, <<"Actual remote socket port, when available.">>,
            operational},
        {result, <<"details.result">>,
            <<"Bounded success, failed, denied, uncertain or pending result.">>, operational},
        {result_class, <<"details.result_class">>,
            <<"Base result, experimental result, or complete answer.">>, operational},
        {result_code, <<"msg.result_code">>, <<"Protocol validation result code.">>,
            protocol_metadata},
        {role, <<"peer.role">>, <<"Connection role, when known.">>, operational},
        {rollback_source, <<"details.rollback_source">>,
            <<"Retained source version for an explicit rollback, when applicable.">>, operational},
        {route_peer_id, <<"msg.route_peer_id">>, <<"Configured target peer id, when resolved.">>,
            configured_identifier},
        {route_tier, <<"details.route_tier">>,
            <<"Selected routing tier: direct, exact, wildcard or default.">>, operational},
        {rto_initial_ms, <<"details.rto_initial_ms">>,
            <<"Resolved initial retransmission timeout in milliseconds.">>, operational},
        {rto_max_ms, <<"details.rto_max_ms">>,
            <<"Resolved maximum retransmission timeout in milliseconds.">>, operational},
        {rto_min_ms, <<"details.rto_min_ms">>,
            <<"Resolved minimum retransmission timeout in milliseconds.">>, operational},
        {rule_index, <<"details.rule_index">>, <<"Configured removal rule's one-based index.">>,
            operational},
        {sack_delay_ms, <<"details.sack_delay_ms">>, <<"Resolved SACK delay in milliseconds.">>,
            operational},
        {scheduling_anchor, <<"connection.scheduling_anchor">>,
            <<"Null when OTP's timer-rearm anchor is unavailable.">>, operational},
        {screening_action, <<"details.screening_action">>,
            <<"Configured answer or discard action.">>, operational},
        {screening_rule, <<"details.screening_rule">>, <<"Bounded screening rule category.">>,
            operational},
        {sctp_local_addresses, <<"transport.local_addresses">>,
            <<"Every local address of a multihomed SCTP association, when available.">>,
            operational},
        {sctp_parameter_set, <<"details.sctp_parameter_set">>,
            <<"Configured SCTP parameter-set name; default when omitted.">>, operational},
        {sctp_remote_addresses, <<"transport.remote_addresses">>,
            <<"Every remote address of a multihomed SCTP association, when available.">>,
            operational},
        {sequence, <<"details.sequence">>,
            <<"Positive per-node audit sequence; retained legacy records may omit it.">>,
            operational},
        {service, <<"service">>, <<"OpenDSC service identity.">>, operational},
        {session_id, <<"details.session_id">>, <<"Never emitted; raw Session-Id is prohibited.">>,
            never_log},
        {session_id_hash, <<"msg.session_id_hash">>,
            <<"Lowercase SHA-256 of Session-Id bytes, or null.">>, derived_correlation},
        {setting, <<"details.setting">>, <<"Bootstrap setting that failed validation.">>,
            operational},
        {skipped, <<"details.skipped">>, <<"Number of skipped peer entries.">>, operational},
        {source, <<"details.source">>,
            <<"Trusted local-origin marker or observed network source.">>, operational},
        {source_schema_version, <<"details.source_schema_version">>, <<"Input schema version.">>,
            operational},
        {span_id, <<"details.span_id">>,
            <<"Canonical lowercase hexadecimal OpenTelemetry span identifier.">>,
            derived_correlation},
        {state, <<"state">>, <<"State transition context object.">>, operational},
        {subscriber_identifier, <<"details.subscriber_identifier">>,
            <<"Never emitted as a raw subscriber identifier.">>, subscriber_identifier},
        {subscriber_profile, <<"details.subscriber_profile">>,
            <<"Never emitted; subscriber-profile data is prohibited.">>, never_log},
        {target, <<"details.target">>,
            <<"Bounded configuration or credential target identifier; no contents.">>, operational},
        {target_schema_version, <<"details.target_schema_version">>,
            <<"Current output schema version.">>, operational},
        {timer_kind, <<"connection.timer_kind">>, <<"OTP timer responsible for the retry.">>,
            operational},
        {timing_kind, <<"connection.timing_kind">>, <<"Exact or bounded timing classification.">>,
            operational},
        {to_version, <<"details.to_version">>, <<"Target or resulting release SemVer.">>,
            operational},
        {trace_id, <<"details.trace_id">>,
            <<"Canonical lowercase hexadecimal OpenTelemetry trace identifier.">>,
            derived_correlation},
        {transport, <<"transport">>, <<"Observed transport endpoint context object.">>,
            operational},
        {transport_protocol, <<"transport.protocol">>, <<"Transport protocol.">>, operational},
        {ts, <<"ts">>, <<"RFC 3339 UTC event timestamp with six fractional digits.">>, operational},
        {ue_ipv4, <<"details.ue_ipv4">>, <<"Partially masked UE IPv4 address.">>, ue_ipv4},
        {ue_ipv6, <<"details.ue_ipv6">>, <<"Partially masked UE IPv6 address.">>, ue_ipv6},
        {uptime_ms, <<"connection.uptime_ms">>,
            <<"Connection uptime in milliseconds, when known.">>, operational},
        {validation_stage, <<"details.validation_stage">>,
            <<"Bounded request, answer or modification stage.">>, operational},
        {vendor_id, <<"peer.vendor_id">>, <<"Configured local Vendor-Id.">>, operational},
        {version, <<"details.version">>, <<"New committed configuration version.">>, operational}
    ].

provider_common_fields() ->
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

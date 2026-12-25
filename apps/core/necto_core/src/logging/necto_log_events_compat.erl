-module(necto_log_events_compat).
-behaviour(necto_log_events).
-moduledoc """
Platform-owned event definitions and generated legacy catalogue views.
Runtime logging uses the registered table rather than these compatibility
views.

## Configuration

| Parameter | Source | Default | Effect |
| --- | --- | --- | --- |
| catalogue_compat | necto_core application environment | opendsc_catalogue_compat | Selects the legacy catalogue snapshot module |
""".
-export([
    definitions/0,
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

-doc "Return the legacy ordered merged event catalogue. Introduced in 0.1.0.".
-spec events() -> [event()].
events() -> maps:get(events, snapshot()).

-doc "Look up a registered event by stable binary name. Introduced in 0.1.0.".
-spec lookup(binary()) -> {ok, event()} | error.
lookup(Name) ->
    case [Event || #{name := N} = Event <- events(), N =:= Name] of
        [Event] -> {ok, Event};
        [] -> error
    end.

-doc "Return the ordered common context field names. Introduced in 0.1.0.".
-spec common_fields() -> [atom()].
common_fields() -> [Field || {Field, _} <- common_field_definitions()].

-doc "Return the common context fields and meanings. Introduced in 0.1.0.".
-spec common_field_definitions() -> [{atom(), binary()}].
common_field_definitions() -> maps:get(common_fields, snapshot()).

-doc "Return the scalar field inventory, paths, meanings and sensitivities. Introduced in 0.1.0.".
-spec field_definitions() -> [{atom(), binary(), binary(), atom()}].
field_definitions() -> maps:get(fields, snapshot()).

-doc "Return the nested JSON path for a field. Introduced in 0.1.0.".
-spec field_path(atom()) -> binary().
field_path(Field) ->
    case lists:keyfind(Field, 1, field_definitions()) of
        {_, Path, _, _} -> Path;
        false -> <<"details.", (atom_to_binary(Field, utf8))/binary>>
    end.

-doc "Return the sensitivity class that controls emission of a field. Introduced in 0.1.0.".
-spec sensitivity(atom()) -> atom().
sensitivity(Field) ->
    case lists:keyfind(Field, 1, field_definitions()) of
        {_, _, _, Class} -> Class;
        false -> operational
    end.

-doc "Return the legacy input field allowlist. Introduced in 0.1.0.".
-spec allowed_fields() -> [atom()].
allowed_fields() -> maps:get(allowed_fields, snapshot()).

-doc "Return the event-specific level, including conditional policies. Introduced in 0.1.0.".
-spec level(binary(), map()) -> error | warning | info | debug.
level(Name, Fields) ->
    Policies = maps:get(policies, snapshot()),
    case maps:find(Name, Policies) of
        {ok, #{default := Default, rules := Rules}} -> policy_level(Rules, Fields, Default);
        error -> info
    end.

snapshot() ->
    Compat = necto_manifest_provider:provider(
        necto_core, <<"catalogue_compat">>, catalogue_compat, opendsc_catalogue_compat
    ),
    Compat:snapshot().

policy_level([{Field, Value, Level} | Rest], Fields, Default) when is_map(Fields) ->
    case maps:find(Field, Fields) of
        {ok, Value} -> Level;
        _ -> policy_level(Rest, Fields, Default)
    end;
policy_level(_, _, Default) ->
    Default.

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
            <<"capture.deleted">> =>
                21,
            <<"capture.stopped">> =>
                23,
            <<"node.restore_completed">> =>
                44,
            <<"capture.started">> =>
                22,
            <<"config.routes_loaded">> =>
                55,
            <<"config.rejected">> =>
                26,
            <<"audit.outcome">> =>
                83,
            <<"audit.intent">> =>
                82,
            <<"node.backup_created">> =>
                43,
            <<"config.persistence_failed">> =>
                29,
            <<"authorization.denied">> =>
                81,
            <<"config.loaded_last_known_good">> =>
                30,
            <<"config.sctp_parameter_set_invalid">> =>
                36,
            <<"alarm.raised">> =>
                11,
            <<"node.peer_disconnect_sent">> =>
                41,
            <<"alarm.disabled">> =>
                8,
            <<"config.persisted">> =>
                28,
            <<"config.peers_loaded">> =>
                35,
            <<"config.snapshot_invalid">> =>
                37,
            <<"alarm.changed">> =>
                6,
            <<"config.apply_failed">> =>
                27,
            <<"config.applied">> =>
                25,
            <<"node.shutdown_started">> =>
                40,
            <<"config.diameter_file_invalid">> =>
                33,
            <<"node.rollback_performed">> =>
                47,
            <<"node.upgrade_started">> =>
                45,
            <<"node.drain_completed">> =>
                42,
            <<"config.peer_invalid">> =>
                32,
            <<"audit.reconciled">> =>
                84,
            <<"alarm.acknowledged">> =>
                5,
            <<"management.request">> =>
                80,
            <<"alarm.disk_sampler.error">> =>
                9,
            <<"config.migrated">> =>
                31,
            <<"node.ready">> =>
                39,
            <<"node.upgrade_completed">> =>
                46,
            <<"config.diameter_file_read_failed">> =>
                34,
            <<"config.route_invalid">> =>
                54,
            <<"alarm.disk_sampler.request_rejected">> =>
                10,
            <<"config.bootstrap_invalid">> =>
                24,
            <<"node.starting">> =>
                38,
            <<"alarm.cleared">> =>
                7
        },
        level_policies => #{
            <<"capture.deleted">> =>
                #{default => info, rules => []},
            <<"capture.stopped">> =>
                #{default => info, rules => []},
            <<"node.restore_completed">> =>
                #{default => info, rules => []},
            <<"capture.started">> =>
                #{default => info, rules => []},
            <<"config.routes_loaded">> =>
                #{default => info, rules => []},
            <<"config.rejected">> =>
                #{default => warning, rules => []},
            <<"audit.outcome">> =>
                #{default => info, rules => []},
            <<"audit.intent">> => #{default => info, rules => []},
            <<"node.backup_created">> =>
                #{default => info, rules => []},
            <<"config.persistence_failed">> =>
                #{default => error, rules => []},
            <<"authorization.denied">> =>
                #{default => warning, rules => []},
            <<"config.loaded_last_known_good">> =>
                #{default => warning, rules => []},
            <<"config.sctp_parameter_set_invalid">> =>
                #{default => warning, rules => []},
            <<"alarm.raised">> =>
                #{default => warning, rules => []},
            <<"node.peer_disconnect_sent">> =>
                #{default => info, rules => []},
            <<"alarm.disabled">> =>
                #{default => info, rules => []},
            <<"config.persisted">> =>
                #{default => info, rules => []},
            <<"config.peers_loaded">> =>
                #{default => info, rules => []},
            <<"config.snapshot_invalid">> =>
                #{default => info, rules => []},
            <<"alarm.changed">> =>
                #{default => warning, rules => []},
            <<"config.apply_failed">> =>
                #{
                    default => warning,
                    rules => [{outcome, restoration_failed, error}]
                },
            <<"config.applied">> =>
                #{default => info, rules => []},
            <<"node.shutdown_started">> =>
                #{default => info, rules => []},
            <<"config.diameter_file_invalid">> =>
                #{default => error, rules => []},
            <<"node.rollback_performed">> =>
                #{
                    default => error,
                    rules => [{outcome, succeeded, info}]
                },
            <<"node.upgrade_started">> =>
                #{default => info, rules => []},
            <<"node.drain_completed">> =>
                #{
                    default => warning,
                    rules =>
                        [
                            {outcome, drained, info},
                            {outcome, disconnect_failed, error},
                            {outcome, teardown_failed, error}
                        ]
                },
            <<"config.peer_invalid">> =>
                #{default => warning, rules => []},
            <<"audit.reconciled">> =>
                #{default => info, rules => []},
            <<"alarm.acknowledged">> =>
                #{default => info, rules => []},
            <<"management.request">> =>
                #{default => info, rules => []},
            <<"alarm.disk_sampler.error">> =>
                #{default => error, rules => []},
            <<"config.migrated">> =>
                #{default => info, rules => []},
            <<"node.ready">> => #{default => info, rules => []},
            <<"node.upgrade_completed">> =>
                #{
                    default => error,
                    rules => [{outcome, succeeded, info}]
                },
            <<"config.diameter_file_read_failed">> =>
                #{default => error, rules => []},
            <<"config.route_invalid">> =>
                #{default => warning, rules => []},
            <<"alarm.disk_sampler.request_rejected">> =>
                #{default => warning, rules => []},
            <<"config.bootstrap_invalid">> =>
                #{default => error, rules => []},
            <<"node.starting">> =>
                #{default => info, rules => []},
            <<"alarm.cleared">> =>
                #{default => info, rules => []}
        }
    }.

provider_events() ->
    [
        #{
            name => <<"alarm.acknowledged">>,
            level => info,
            description => <<"An active alarm was acknowledged.">>,
            fields =>
                [
                    {alarm_type, <<"Registered alarm type.">>},
                    {alarm_object_kind, <<"Managed object category.">>},
                    {alarm_object_id, <<"Configured object identity or hashed local disk mount.">>},
                    {alarm_severity, <<"Current perceived severity.">>},
                    {alarm_event_type, <<"Alarm event type.">>},
                    {alarm_probable_cause, <<"Bounded probable cause.">>},
                    {alarm_acknowledged,
                        <<"Whether the alarm is acknowledged, or null for a replay.">>},
                    {alarm_transition_id,
                        <<"Stable opaque transition identifier in lowercase hexadecimal.">>},
                    {alarm_replayed, <<"Whether this event replays retained alarm history.">>}
                ],
            trigger => <<"An active alarm was acknowledged.">>
        },
        #{
            name => <<"alarm.changed">>,
            level => warning,
            description => <<"An active alarm changed.">>,
            fields =>
                [
                    {alarm_type, <<"Registered alarm type.">>},
                    {alarm_object_kind, <<"Managed object category.">>},
                    {alarm_object_id, <<"Configured object identity or hashed local disk mount.">>},
                    {alarm_severity, <<"Current perceived severity.">>},
                    {alarm_event_type, <<"Alarm event type.">>},
                    {alarm_probable_cause, <<"Bounded probable cause.">>},
                    {alarm_acknowledged,
                        <<"Whether the alarm is acknowledged, or null for a replay.">>},
                    {alarm_transition_id,
                        <<"Stable opaque transition identifier in lowercase hexadecimal.">>},
                    {alarm_replayed, <<"Whether this event replays retained alarm history.">>}
                ],
            trigger => <<"An active alarm changed.">>
        },
        #{
            name => <<"alarm.cleared">>,
            level => info,
            description => <<"An active alarm cleared.">>,
            fields =>
                [
                    {alarm_type, <<"Registered alarm type.">>},
                    {alarm_object_kind, <<"Managed object category.">>},
                    {alarm_object_id, <<"Configured object identity or hashed local disk mount.">>},
                    {alarm_severity, <<"Current perceived severity.">>},
                    {alarm_event_type, <<"Alarm event type.">>},
                    {alarm_probable_cause, <<"Bounded probable cause.">>},
                    {alarm_acknowledged,
                        <<"Whether the alarm is acknowledged, or null for a replay.">>},
                    {alarm_transition_id,
                        <<"Stable opaque transition identifier in lowercase hexadecimal.">>},
                    {alarm_replayed, <<"Whether this event replays retained alarm history.">>}
                ],
            trigger => <<"An active alarm cleared.">>
        },
        #{
            name => <<"alarm.disabled">>,
            level => warning,
            description => <<"Alarm management is disabled on this platform.">>,
            fields => [{reason, <<"Reason alarm management is disabled.">>}],
            trigger => <<"Alarm management is disabled on this platform.">>
        },
        #{
            name => <<"alarm.disk_sampler.error">>,
            level => error,
            description =>
                <<"The disk sampler could not start or complete an operational action.">>,
            fields =>
                [{reason, <<"Bounded disk-sampler startup or service failure category.">>}],
            trigger =>
                <<"The disk sampler could not start or complete an operational action.">>
        },
        #{
            name => <<"alarm.disk_sampler.request_rejected">>,
            level => warning,
            description =>
                <<"The disk sampler rejected an invalid or unauthenticated request.">>,
            fields =>
                [{reason, <<"Bounded disk-sampler request rejection category.">>}],
            trigger =>
                <<"The disk sampler rejected an invalid or unauthenticated request.">>
        },
        #{
            name => <<"alarm.raised">>,
            level => warning,
            description => <<"An alarm condition became active.">>,
            fields =>
                [
                    {alarm_type, <<"Registered alarm type.">>},
                    {alarm_object_kind, <<"Managed object category.">>},
                    {alarm_object_id, <<"Configured object identity or hashed local disk mount.">>},
                    {alarm_severity, <<"Current perceived severity.">>},
                    {alarm_event_type, <<"Alarm event type.">>},
                    {alarm_probable_cause, <<"Bounded probable cause.">>},
                    {alarm_acknowledged,
                        <<"Whether the alarm is acknowledged, or null for a replay.">>},
                    {alarm_transition_id,
                        <<"Stable opaque transition identifier in lowercase hexadecimal.">>},
                    {alarm_replayed, <<"Whether this event replays retained alarm history.">>}
                ],
            trigger => <<"An alarm condition became active.">>
        },
        #{
            name => <<"capture.deleted">>,
            level => info,
            description => <<"A retained sanitized capture artifact was deleted.">>,
            fields =>
                [
                    {capture_id, <<"Core-generated capture identifier.">>},
                    {reason, <<"Bounded capture deletion reason.">>}
                ],
            trigger => <<"A retained sanitized capture artifact was deleted.">>
        },
        #{
            name => <<"capture.started">>,
            level => info,
            description =>
                <<"A sanitized Diameter capture began for a configured peer.">>,
            fields =>
                [
                    {capture_id, <<"Core-generated capture identifier.">>},
                    {peer_id, <<"Configured peer identifier.">>},
                    {masking_mode, <<"Bounded capture masking mode.">>},
                    {duration_ms, <<"Finite authorized capture duration in milliseconds.">>}
                ],
            trigger =>
                <<"A sanitized Diameter capture began for a configured peer.">>
        },
        #{
            name => <<"capture.stopped">>,
            level => info,
            description => <<"A Diameter capture stopped or expired.">>,
            fields =>
                [
                    {capture_id, <<"Core-generated capture identifier.">>},
                    {peer_id, <<"Configured peer identifier.">>},
                    {reason, <<"Bounded capture stop reason.">>}
                ],
            trigger => <<"A Diameter capture stopped or expired.">>
        },
        #{
            name => <<"config.bootstrap_invalid">>,
            level => error,
            description => <<"Invalid bootstrap configuration prevents startup.">>,
            fields =>
                [
                    {setting, <<"Bootstrap setting that failed validation.">>},
                    {reason, <<"Validation failure category.">>}
                ],
            trigger => <<"Invalid bootstrap configuration prevents startup.">>
        },
        #{
            name => <<"config.applied">>,
            level => info,
            description => <<"A complete runtime configuration was committed.">>,
            fields =>
                [
                    {previous_version, <<"Previously committed configuration version.">>},
                    {version, <<"New committed configuration version.">>},
                    {changes, <<"Bounded counts of added, removed and changed peers/routes.">>},
                    {persisted, <<"Whether required durable publication completed.">>},
                    {rollback_source,
                        <<"Retained source version for an explicit rollback, when applicable.">>}
                ],
            trigger => <<"A complete runtime configuration was committed.">>
        },
        #{
            name => <<"config.rejected">>,
            level => warning,
            description => <<"A candidate was rejected before commit.">>,
            fields =>
                [
                    {version, <<"Unchanged active configuration version.">>},
                    {phase, <<"Bounded phase in which rejection occurred.">>},
                    {reasons, <<"Bounded field identifiers and validation reason codes.">>}
                ],
            trigger => <<"A candidate was rejected before commit.">>
        },
        #{
            name => <<"config.apply_failed">>,
            level => warning,
            description =>
                <<"A warm configuration action failed and restoration was attempted.">>,
            fields =>
                [
                    {version, <<"Unchanged active configuration version.">>},
                    {phase, <<"Bounded warm phase that failed.">>},
                    {reason, <<"Bounded warm action failure category.">>},
                    {outcome, <<"Restoration result: rolled_back or restoration_failed.">>}
                ],
            trigger =>
                <<"A warm configuration action failed and restoration was attempted.">>
        },
        #{
            name => <<"config.persisted">>,
            level => info,
            description =>
                <<"The active configuration and required retained history were durably published.">>,
            fields =>
                [{version, <<"Exactly persisted active configuration version.">>}],
            trigger =>
                <<"The active configuration and required retained history were durably published.">>
        },
        #{
            name => <<"config.persistence_failed">>,
            level => error,
            description =>
                <<"A required configuration or recovery artifact remains pending persistence.">>,
            fields =>
                [
                    {version, <<"Affected active or recovery configuration version.">>},
                    {reason, <<"Bounded persistence failure category.">>},
                    {pending, <<"Whether a required persistence obligation remains.">>}
                ],
            trigger =>
                <<"A required configuration or recovery artifact remains pending persistence.">>
        },
        #{
            name => <<"config.loaded_last_known_good">>,
            level => warning,
            description =>
                <<"Startup recovered from the standalone last-known-good configuration.">>,
            fields =>
                [
                    {version, <<"Recovered configuration version.">>},
                    {reason, <<"Bounded primary-source failure category.">>}
                ],
            trigger =>
                <<"Startup recovered from the standalone last-known-good configuration.">>
        },
        #{
            name => <<"config.migrated">>,
            level => info,
            description =>
                <<"Operational configuration was converted to the current schema format.">>,
            fields =>
                [
                    {version, <<"Manager-assigned configuration version, when known.">>},
                    {source_schema_version, <<"Input schema version.">>},
                    {target_schema_version, <<"Current output schema version.">>}
                ],
            trigger =>
                <<"Operational configuration was converted to the current schema format.">>
        },
        #{
            name => <<"config.peer_invalid">>,
            level => warning,
            description =>
                <<"A peer-file entry was skipped after validation failed.">>,
            fields =>
                [
                    {path, <<"Configured peer-file path.">>},
                    {index, <<"One-based peer entry index.">>},
                    {field, <<"Invalid field name, when known.">>},
                    {reason, <<"Validation failure category.">>}
                ],
            trigger =>
                <<"A peer-file entry was skipped after validation failed.">>
        },
        #{
            name => <<"config.diameter_file_invalid">>,
            level => error,
            description =>
                <<"The primary configuration could not be decoded or validated and no last-known-good source was usable; startup is refused.">>,
            fields =>
                [{reason, <<"File parsing, structure or preparation failure category.">>}],
            trigger =>
                <<"The primary configuration could not be decoded or validated and no last-known-good source was usable; startup is refused.">>
        },
        #{
            name => <<"config.diameter_file_read_failed">>,
            level => error,
            description =>
                <<"The primary configuration file is missing or unreadable and no last-known-good source was usable; startup is refused.">>,
            fields => [{reason, <<"Read failure category.">>}],
            trigger =>
                <<"The primary configuration file is missing or unreadable and no last-known-good source was usable; startup is refused.">>
        },
        #{
            name => <<"config.peers_loaded">>,
            level => info,
            description =>
                <<"Peer-file processing completed with retained and skipped entry counts.">>,
            fields =>
                [
                    {path, <<"Configured peer-file path.">>},
                    {loaded, <<"Number of retained peer entries.">>},
                    {skipped, <<"Number of skipped peer entries.">>}
                ],
            trigger =>
                <<"Peer-file processing completed with retained and skipped entry counts.">>
        },
        #{
            name => <<"config.sctp_parameter_set_invalid">>,
            level => warning,
            description =>
                <<"A named SCTP parameter set was skipped after validation failed; peers that reference it are skipped.">>,
            fields =>
                [
                    {path, <<"Peer file path.">>},
                    {field, <<"Invalid parameter name.">>},
                    {reason, <<"Validation category.">>}
                ],
            trigger =>
                <<"A named SCTP parameter set was skipped after validation failed; peers that reference it are skipped.">>
        },
        #{
            name => <<"config.snapshot_invalid">>,
            level => error,
            description =>
                <<"A prepared configuration snapshot failed version, content, or routing validation.">>,
            fields =>
                [{reason, <<"Bounded snapshot validation failure category.">>}],
            trigger =>
                <<"A prepared configuration snapshot failed version, content, or routing validation.">>
        },
        #{
            name => <<"node.starting">>,
            level => info,
            description => <<"OpenDSC began startup.">>,
            fields =>
                [
                    {phase, <<"Bounded lifecycle phase.">>},
                    {outcome, <<"Bounded lifecycle operation outcome.">>}
                ],
            trigger => <<"OpenDSC began startup.">>
        },
        #{
            name => <<"node.ready">>,
            level => info,
            description =>
                <<"OpenDSC completed configuration and local service startup and is ready.">>,
            fields =>
                [
                    {phase, <<"Bounded lifecycle phase.">>},
                    {outcome, <<"Bounded lifecycle operation outcome.">>}
                ],
            trigger =>
                <<"OpenDSC completed configuration and local service startup and is ready.">>
        },
        #{
            name => <<"node.shutdown_started">>,
            level => info,
            description =>
                <<"Managed shutdown began and readiness was withdrawn.">>,
            fields =>
                [
                    {phase, <<"Bounded lifecycle phase.">>},
                    {outcome, <<"Bounded lifecycle operation outcome.">>}
                ],
            trigger => <<"Managed shutdown began and readiness was withdrawn.">>
        },
        #{
            name => <<"node.peer_disconnect_sent">>,
            level => info,
            description =>
                <<"A cause-2 DPR was sent to a connected peer during shutdown.">>,
            fields =>
                [
                    {phase, <<"Bounded lifecycle phase.">>},
                    {outcome, <<"Bounded lifecycle operation outcome.">>},
                    {disconnect_cause, <<"Sent DPR Disconnect-Cause value.">>}
                ],
            trigger =>
                <<"A cause-2 DPR was sent to a connected peer during shutdown.">>
        },
        #{
            name => <<"node.drain_completed">>,
            level => conditional,
            description =>
                <<"Request draining and bounded shutdown completed with a terminal outcome.">>,
            fields =>
                [
                    {phase, <<"Bounded lifecycle phase.">>},
                    {outcome, <<"Bounded lifecycle operation outcome.">>}
                ],
            trigger =>
                <<"Request draining and bounded shutdown completed with a terminal outcome.">>
        },
        #{
            name => <<"node.backup_created">>,
            level => info,
            description =>
                <<"A backup artifact was published after all contents were validated.">>,
            fields =>
                [
                    {phase, <<"Bounded lifecycle phase.">>},
                    {outcome, <<"Bounded lifecycle operation outcome.">>}
                ],
            trigger =>
                <<"A backup artifact was published after all contents were validated.">>
        },
        #{
            name => <<"node.restore_completed">>,
            level => info,
            description => <<"A verified backup restore was committed.">>,
            fields =>
                [
                    {phase, <<"Bounded lifecycle phase.">>},
                    {outcome, <<"Bounded lifecycle operation outcome.">>}
                ],
            trigger => <<"A verified backup restore was committed.">>
        },
        #{
            name => <<"node.upgrade_started">>,
            level => info,
            description => <<"A release upgrade was requested and started.">>,
            fields =>
                [
                    {phase, <<"Bounded lifecycle phase.">>},
                    {outcome, <<"Bounded lifecycle operation outcome.">>},
                    {from_version, <<"Previous or currently active release SemVer.">>},
                    {to_version, <<"Target or resulting release SemVer.">>}
                ],
            trigger => <<"A release upgrade was requested and started.">>
        },
        #{
            name => <<"node.upgrade_completed">>,
            level => conditional,
            description =>
                <<"A release upgrade finished with a success or failure outcome.">>,
            fields =>
                [
                    {phase, <<"Bounded lifecycle phase.">>},
                    {outcome, <<"Bounded lifecycle operation outcome.">>},
                    {from_version, <<"Previous or currently active release SemVer.">>},
                    {to_version, <<"Target or resulting release SemVer.">>}
                ],
            trigger =>
                <<"A release upgrade finished with a success or failure outcome.">>
        },
        #{
            name => <<"node.rollback_performed">>,
            level => conditional,
            description =>
                <<"A release rollback finished with a success or failure outcome.">>,
            fields =>
                [
                    {phase, <<"Bounded lifecycle phase.">>},
                    {outcome, <<"Bounded lifecycle operation outcome.">>},
                    {from_version, <<"Previous or currently active release SemVer.">>},
                    {to_version, <<"Target or resulting release SemVer.">>}
                ],
            trigger =>
                <<"A release rollback finished with a success or failure outcome.">>
        },
        #{
            name => <<"config.route_invalid">>,
            level => warning,
            description => <<"A route entry was skipped after validation failed.">>,
            fields =>
                [
                    {path, <<"Operational file path.">>},
                    {index, <<"One-based route index; 0 identifies the default route.">>},
                    {field, <<"Invalid field name.">>},
                    {reason, <<"Validation category.">>}
                ],
            trigger => <<"A route entry was skipped after validation failed.">>
        },
        #{
            name => <<"config.routes_loaded">>,
            level => info,
            description => <<"Operational routes loaded at startup.">>,
            fields =>
                [
                    {path, <<"Operational file path.">>},
                    {loaded, <<"Retained route count.">>},
                    {skipped, <<"Skipped route count.">>}
                ],
            trigger => <<"Operational routes loaded at startup.">>
        },
        #{
            name => <<"management.request">>,
            level => info,
            description =>
                <<"A management request completed or failed; no request payload is emitted.">>,
            fields =>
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
                    {version,
                        <<"Applicable positive F10 configuration version, or null when unavailable.">>},
                    {target,
                        <<"Bounded configuration or credential target identifier; no contents.">>},
                    {source, <<"Trusted local-origin marker or observed network source.">>},
                    {sequence,
                        <<"Positive per-node audit sequence; retained legacy records may omit it.">>},
                    {reason, <<"Bounded management failure or reconciliation category.">>}
                ],
            trigger =>
                <<"A management request completed or failed; no request payload is emitted.">>
        },
        #{
            name => <<"authorization.denied">>,
            level => warning,
            description =>
                <<"Management authorization denied an operation before its effect.">>,
            fields =>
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
                    {version,
                        <<"Applicable positive F10 configuration version, or null when unavailable.">>},
                    {target,
                        <<"Bounded configuration or credential target identifier; no contents.">>},
                    {source, <<"Trusted local-origin marker or observed network source.">>},
                    {sequence,
                        <<"Positive per-node audit sequence; retained legacy records may omit it.">>},
                    {reason, <<"Bounded management failure or reconciliation category.">>}
                ],
            trigger =>
                <<"Management authorization denied an operation before its effect.">>
        },
        #{
            name => <<"audit.intent">>,
            level => info,
            description =>
                <<"A privileged management operation requested durable admission; publication alone does not confirm synchronization.">>,
            fields =>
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
                    {version,
                        <<"Applicable positive F10 configuration version, or null when unavailable.">>},
                    {target,
                        <<"Bounded configuration or credential target identifier; no contents.">>},
                    {source, <<"Trusted local-origin marker or observed network source.">>},
                    {sequence,
                        <<"Positive per-node audit sequence; retained legacy records may omit it.">>},
                    {reason, <<"Bounded management failure or reconciliation category.">>}
                ],
            trigger =>
                <<"A privileged management operation requested durable admission; publication alone does not confirm synchronization.">>
        },
        #{
            name => <<"audit.outcome">>,
            level => info,
            description =>
                <<"A privileged management operation recorded its bounded result; publication alone does not confirm synchronization.">>,
            fields =>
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
                    {version,
                        <<"Applicable positive F10 configuration version, or null when unavailable.">>},
                    {target,
                        <<"Bounded configuration or credential target identifier; no contents.">>},
                    {source, <<"Trusted local-origin marker or observed network source.">>},
                    {sequence,
                        <<"Positive per-node audit sequence; retained legacy records may omit it.">>},
                    {reason, <<"Bounded management failure or reconciliation category.">>}
                ],
            trigger =>
                <<"A privileged management operation recorded its bounded result; publication alone does not confirm synchronization.">>
        },
        #{
            name => <<"audit.reconciled">>,
            level => info,
            description =>
                <<"A pending management audit operation was reconciled or explicitly remains unresolved.">>,
            fields =>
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
                    {version,
                        <<"Applicable positive F10 configuration version, or null when unavailable.">>},
                    {target,
                        <<"Bounded configuration or credential target identifier; no contents.">>},
                    {source, <<"Trusted local-origin marker or observed network source.">>},
                    {sequence,
                        <<"Positive per-node audit sequence; retained legacy records may omit it.">>},
                    {reason, <<"Bounded management failure or reconciliation category.">>}
                ],
            trigger =>
                <<"A pending management audit operation was reconciled or explicitly remains unresolved.">>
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

-module(necto_log_policy).
-moduledoc """
OpenDSC-specific validation, sensitivity and masking policy for structured events.
The `necto_core_log` compatibility facade retains normalization and safety-filter
ownership. This policy supplies identity, trace context and field rules to the
generic logging mechanisms.

## Configuration

This module reads no configuration.
""".
-export([
    details/1, event_fields/2, policy_level/3, safe_value/1, process_field/2, context/2, identity/0
]).
-behaviour(necto_log_event).
-import(necto_core_log, [common_fields/0]).

-doc "Apply OpenDSC's trusted field policy after the shared allowlist. Introduced in 1.0.0.".
-spec process_field(atom(), term()) -> {ok, term()} | drop.
process_field(_, Value) -> {ok, Value}.

-doc "Apply the OpenDSC allowlist and event-specific rules with the current trace context. Introduced in 1.0.0.".
-spec context(binary(), map()) -> map().
context(Name, Fields) ->
    Registered = necto_log_event:filter(
        maps:merge(Fields, necto_trace:current_ids()),
        necto_core_log:allowed_fields(),
        ?MODULE
    ),
    event_fields(Name, Registered).

-doc "Return the local OpenDSC event identity. Introduced in 1.0.0.".
-spec identity() -> {node(), opendsc}.
identity() -> {node(), opendsc}.

-doc "Apply OpenDSC event-level rules. Introduced in 1.0.0.".
-spec policy_level(list(), term(), atom()) -> atom().
policy_level([{Field, Value, Level} | Rest], Fields, Default) when is_map(Fields) ->
    case maps:find(Field, Fields) of
        {ok, Value} -> Level;
        _ -> policy_level(Rest, Fields, Default)
    end;
policy_level(_, _, Default) ->
    Default.

-doc "Build policy-filtered detail fields. Introduced in 1.0.0.".
-spec details(map()) -> map().
details(Allowed) ->
    Fixed = [
        origin_host,
        origin_realm,
        peer_id,
        peer_origin_host,
        peer_origin_realm,
        identity_source,
        configured_origin_host,
        configured_origin_realm,
        vendor_id,
        product_name,
        applications,
        role,
        direction,
        transport_protocol,
        local_address,
        local_port,
        remote_address,
        remote_port,
        sctp_local_addresses,
        sctp_remote_addresses,
        bound_device,
        previous_state,
        new_state,
        reason,
        reason_detail,
        deadline_ms,
        disconnect_cause,
        uptime_ms,
        attempt,
        timer_kind,
        timing_kind,
        delay_min_ms,
        delay_max_ms,
        scheduling_anchor,
        observed_at_ms,
        route_peer_id,
        session_id_hash,
        hop_by_hop_id,
        end_to_end_id,
        command_code,
        application_id,
        message_origin_host,
        destination_realm,
        result_code,
        realms_without_route
    ],
    maps:from_list([
        {Field, sanitize_detail(Field, Value, Allowed)}
     || {Field, Value} <- maps:to_list(Allowed),
        not lists:member(Field, Fixed),
        not lists:member(necto_core_log:sensitivity(Field), [never_log])
    ]).

sanitize_detail(imsi, Value, Allowed) ->
    mask_imsi(Value, maps:get(imsi_mnc_digits, Allowed, undefined));
sanitize_detail(msisdn, Value, Allowed) ->
    mask_msisdn(Value, maps:get(msisdn_country_code_length, Allowed, undefined));
sanitize_detail(ue_ipv4, Value, _) ->
    mask_ipv4(Value);
sanitize_detail(ue_ipv6, Value, _) ->
    mask_ipv6(Value);
sanitize_detail(changes, Value, _) ->
    safe_change_counts(Value);
sanitize_detail(reasons, Value, _) ->
    safe_reasons(Value);
sanitize_detail(Field, Value, _) ->
    safe_value(Value, necto_core_log:sensitivity(Field)).

configuration_event_fields(Name, Fields) when
    Name =:= <<"config.applied">>;
    Name =:= <<"config.rejected">>;
    Name =:= <<"config.apply_failed">>;
    Name =:= <<"config.persisted">>;
    Name =:= <<"config.persistence_failed">>;
    Name =:= <<"config.loaded_last_known_good">>;
    Name =:= <<"config.migrated">>;
    Name =:= <<"config.snapshot_invalid">>
->
    maps:filter(fun valid_configuration_field/2, Fields);
configuration_event_fields(_, Fields) ->
    Fields.

-doc "Validate fields for the named OpenDSC event. Introduced in 1.0.0.".
-spec event_fields(binary(), map()) -> map().
event_fields(Name, Fields) ->
    correlation_fields(
        doic_event_fields(
            Name,
            capture_event_fields(
                Name,
                management_event_fields(
                    Name,
                    policy_event_fields(
                        Name, configuration_event_fields(Name, lifecycle_event_fields(Name, Fields))
                    )
                )
            )
        )
    ).

doic_event_fields(Name, Fields) when
    Name =:= <<"overload_report_received">>;
    Name =:= <<"overload_report_sent">>;
    Name =:= <<"abatement_applied">>;
    Name =:= <<"abatement_ended">>
->
    maps:filter(
        fun(Field, Value) ->
            valid_doic_common(Field, Value) orelse
                valid_doic_field(Field, Value)
        end,
        Fields
    );
doic_event_fields(_, Fields) ->
    Fields.

valid_doic_common(identity_source, Value) ->
    lists:member(Value, [cer, cea, configuration]);
valid_doic_common(role, Value) ->
    lists:member(Value, [accept, connect, initiator, responder]);
valid_doic_common(direction, Value) ->
    lists:member(Value, [inbound, outbound]);
valid_doic_common(Field, _) ->
    lists:member(Field, common_fields()).

valid_doic_field(application_id, Value) ->
    is_integer(Value, 0, 16#FFFFFFFF);
valid_doic_field(transport_protocol, Value) ->
    lists:member(Value, [tcp, sctp]);
valid_doic_field(reason, Value) ->
    lists:member(Value, [
        accepted,
        rejected,
        invalid_report,
        unauthorized,
        stale,
        duplicate,
        unsupported,
        expired,
        withdrawn,
        peer_removed,
        recovery,
        diverted,
        throttled
    ]);
valid_doic_field(outcome, Value) ->
    lists:member(Value, [accepted, rejected, sent, diverted, throttled, ended]);
valid_doic_field(trace_id, Value) ->
    valid_hex_identifier(Value, 32);
valid_doic_field(span_id, Value) ->
    valid_hex_identifier(Value, 16);
valid_doic_field(_, _) ->
    false.

capture_event_fields(Name, Fields) when
    Name =:= <<"capture.started">>;
    Name =:= <<"capture.stopped">>;
    Name =:= <<"capture.deleted">>
->
    maps:filter(fun(Field, Value) -> valid_capture_field(Name, Field, Value) end, Fields);
capture_event_fields(_, Fields) ->
    Fields.

valid_capture_field(_, capture_id, Value) ->
    valid_hex_identifier(Value, 32);
valid_capture_field(Name, peer_id, Value) when
    Name =:= <<"capture.started">>; Name =:= <<"capture.stopped">>
->
    is_binary(Value) andalso byte_size(Value) > 0 andalso byte_size(Value) =< 128 andalso
        unicode:characters_to_binary(Value, utf8, utf8) =:= Value andalso
        lists:all(fun(C) -> C >= 32 andalso C =/= 127 end, binary_to_list(Value));
valid_capture_field(<<"capture.started">>, masking_mode, Value) ->
    lists:member(Value, [masked, unmasked_subscriber_ids]);
valid_capture_field(<<"capture.started">>, duration_ms, Value) ->
    is_integer(Value) andalso Value >= 1 andalso Value =< 300000;
valid_capture_field(_, trace_id, Value) ->
    valid_hex_identifier(Value, 32);
valid_capture_field(_, span_id, Value) ->
    valid_hex_identifier(Value, 16);
valid_capture_field(<<"capture.stopped">>, reason, Value) ->
    lists:member(Value, [
        requested,
        expired,
        quota_exhausted,
        writer_overflow,
        redaction_failed,
        storage_failed,
        restart
    ]);
valid_capture_field(<<"capture.deleted">>, reason, Value) ->
    lists:member(Value, [retention_expired, failed_capture_cleanup, restart_cleanup]);
valid_capture_field(_, _, _) ->
    false.

correlation_fields(Fields) ->
    maps:filter(
        fun
            (trace_id, Value) -> valid_hex_identifier(Value, 32);
            (span_id, Value) -> valid_hex_identifier(Value, 16);
            (_, _) -> true
        end,
        Fields
    ).

valid_hex_identifier(Value, Length) when is_binary(Value), byte_size(Value) =:= Length ->
    lists:all(
        fun(C) -> (C >= $0 andalso C =< $9) orelse (C >= $a andalso C =< $f) end,
        binary_to_list(Value)
    ) andalso lists:any(fun(C) -> C =/= $0 end, binary_to_list(Value));
valid_hex_identifier(_, _) ->
    false.

management_event_fields(Name, Fields) when
    Name =:= <<"management.request">>;
    Name =:= <<"authorization.denied">>;
    Name =:= <<"audit.intent">>;
    Name =:= <<"audit.outcome">>;
    Name =:= <<"audit.reconciled">>
->
    maps:filter(fun valid_management_field/2, Fields);
management_event_fields(_, Fields) ->
    maps:without([actor_id, actor_role, operation, result, operation_id, event_id], Fields).

valid_management_field(actor_id, null) ->
    true;
valid_management_field(actor_id, Value) when
    is_binary(Value), byte_size(Value) > 0, byte_size(Value) =< 128
->
    unicode:characters_to_binary(Value, utf8, utf8) =:= Value andalso
        lists:all(fun(C) -> C >= 32 andalso C =/= 127 end, binary_to_list(Value));
valid_management_field(actor_role, Value) ->
    lists:member(Value, [viewer, operator, administrator, null]);
valid_management_field(operation, Value) ->
    lists:member(Value, management_operations());
valid_management_field(result, Value) ->
    lists:member(Value, [success, failed, denied, uncertain, pending]);
valid_management_field(Field, Value) when Field =:= operation_id; Field =:= event_id ->
    is_binary(Value) andalso byte_size(Value) =:= 32 andalso
        lists:all(
            fun(C) -> (C >= $0 andalso C =< $9) orelse (C >= $a andalso C =< $f) end,
            binary_to_list(Value)
        );
valid_management_field(version, Value) ->
    Value =:= null orelse (is_integer(Value) andalso Value > 0);
valid_management_field(target, Value) ->
    is_binary(Value) andalso byte_size(Value) >= 1 andalso byte_size(Value) =< 4096 andalso
        unicode:characters_to_binary(Value, utf8, utf8) =:= Value andalso
        lists:all(fun(C) -> C >= 32 andalso C =/= 127 end, binary_to_list(Value));
valid_management_field(source, Value) ->
    is_binary(Value) andalso byte_size(Value) >= 1 andalso byte_size(Value) =< 4096 andalso
        unicode:characters_to_binary(Value, utf8, utf8) =:= Value andalso
        lists:all(fun(C) -> C >= 32 andalso C =/= 127 end, binary_to_list(Value));
valid_management_field(sequence, Value) ->
    is_integer(Value) andalso Value > 0;
valid_management_field(reason, Value) ->
    lists:member(Value, [
        authentication_failed,
        forbidden,
        core_failure,
        core_timeout,
        audit_failure,
        audit_timeout,
        invalid_request,
        unsupported,
        restart_required,
        stale_version,
        unavailable,
        reconciliation_pending,
        unresolved
    ]);
valid_management_field(_, _) ->
    false.

management_operations() ->
    [
        <<"getLiveness">>,
        <<"getReadiness">>,
        <<"getMetrics">>,
        <<"listPeers">>,
        <<"getPeer">>,
        <<"listPeerStatuses">>,
        <<"getPeerStatus">>,
        <<"getPeerConfigurations">>,
        <<"getPeerConfiguration">>,
        <<"getConfiguration">>,
        <<"replacePeerConfiguration">>,
        <<"createPeerConfiguration">>,
        <<"patchPeerConfiguration">>,
        <<"patchPeers">>,
        <<"replaceConfiguration">>,
        <<"applyConfiguration">>,
        <<"patchConfiguration">>,
        <<"replacePeers">>,
        <<"clearPeers">>,
        <<"addPeer">>,
        <<"updatePeer">>,
        <<"removePeer">>,
        <<"setPeerAdministrativeState">>,
        <<"getRoutes">>,
        <<"replaceRoutes">>,
        <<"getRoute">>,
        <<"addRoute">>,
        <<"updateRoute">>,
        <<"removeRoute">>,
        <<"migrateRouteIds">>,
        <<"migrateDiameterGlobals">>,
        <<"resetConfiguration">>,
        <<"clearRoutes">>,
        <<"clearScreeningPolicies">>,
        <<"clearBackendBindings">>,
        <<"listScreeningPartners">>,
        <<"getScreeningPartner">>,
        <<"addScreeningPartner">>,
        <<"updateScreeningPartner">>,
        <<"removeScreeningPartner">>,
        <<"replaceScreeningPartners">>,
        <<"clearScreeningPartners">>,
        <<"getBackendBinding">>,
        <<"addBackendBinding">>,
        <<"updateBackendBinding">>,
        <<"patchBackendBinding">>,
        <<"removeBackendBinding">>,
        <<"listScreeningRoles">>,
        <<"getScreeningRole">>,
        <<"addScreeningRole">>,
        <<"updateScreeningRole">>,
        <<"removeScreeningRole">>,
        <<"replaceScreeningRoles">>,
        <<"clearScreeningRoles">>,
        <<"getScreeningPolicies">>,
        <<"replaceScreeningPolicies">>,
        <<"getTopologyHidingPolicies">>,
        <<"replaceTopologyHidingPolicies">>,
        <<"patchTopologyHidingSettings">>,
        <<"listTopologyHidingPeers">>,
        <<"getTopologyHidingPeer">>,
        <<"addTopologyHidingPeer">>,
        <<"patchTopologyHidingPeer">>,
        <<"removeTopologyHidingPeer">>,
        <<"getBackendBindings">>,
        <<"replaceBackendBindings">>,
        <<"listConfigurationVersions">>,
        <<"getConfigurationVersion">>,
        <<"replaceConfiguration">>,
        <<"rollbackConfiguration">>,
        <<"listActiveAlarms">>,
        <<"listAlarmHistory">>,
        <<"acknowledgeAlarm">>,
        <<"listBackups">>,
        <<"createBackup">>,
        <<"getBackup">>,
        <<"restoreBackup">>,
        <<"startCapture">>,
        <<"stopCapture">>,
        <<"createToken">>,
        <<"revokeToken">>,
        <<"rotateToken">>,
        <<"listManagementUsers">>,
        <<"changeUserRole">>,
        <<"changeUserEnabled">>,
        <<"listKeyMetadata">>,
        <<"rotateKey">>,
        <<"listAuditHistory">>,
        <<"provisionDoicSequenceLedger">>,
        <<"getGlobalConfiguration">>,
        <<"replaceGlobalConfiguration">>,
        <<"patchGlobalConfiguration">>,
        unknown_operation
    ].

policy_event_fields(Name, Fields) when
    Name =:= <<"diameter.screening.rejected">>;
    Name =:= <<"diameter.screening.spoofed">>;
    Name =:= <<"diameter.validation.failed">>;
    Name =:= <<"diameter.validation.tolerated">>;
    Name =:= <<"diameter.policy.modified">>
->
    EventFields = policy_fields(Name),
    maps:filter(
        fun(Field, Value) ->
            lists:member(Field, common_fields()) orelse
                (lists:member(Field, EventFields) andalso valid_policy_field(Field, Value))
        end,
        Fields
    );
policy_event_fields(_, Fields) ->
    Fields.

policy_fields(<<"diameter.screening.rejected">>) ->
    [partner_id, screening_rule, screening_action];
policy_fields(<<"diameter.screening.spoofed">>) ->
    [partner_id, screening_rule];
policy_fields(<<"diameter.validation.failed">>) ->
    [validation_stage, result_code, avp_code, avp_vendor_id];
policy_fields(<<"diameter.validation.tolerated">>) ->
    [validation_stage, avp_code, avp_vendor_id];
policy_fields(<<"diameter.policy.modified">>) ->
    [partner_id, rule_index, avp_code, avp_vendor_id].

valid_policy_field(partner_id, Value) ->
    is_binary(Value) andalso byte_size(Value) > 0;
valid_policy_field(screening_rule, Value) ->
    lists:member(Value, [missing_policy, origin_realm, destination_realm, application, command]);
valid_policy_field(screening_action, Value) ->
    lists:member(Value, [answer, discard]);
valid_policy_field(validation_stage, Value) ->
    lists:member(Value, [request, answer, modified_request]);
valid_policy_field(result_code, Value) ->
    is_integer(Value, 3000, 3999) orelse is_integer(Value, 5000, 5999);
valid_policy_field(Field, Value) when Field =:= avp_code; Field =:= avp_vendor_id ->
    is_integer(Value, 0, 16#FFFFFFFF);
valid_policy_field(rule_index, Value) ->
    is_integer(Value) andalso Value > 0;
valid_policy_field(_, _) ->
    false.

lifecycle_event_fields(Name, Fields) when
    Name =:= <<"node.starting">>;
    Name =:= <<"node.ready">>;
    Name =:= <<"node.shutdown_started">>;
    Name =:= <<"node.peer_disconnect_sent">>;
    Name =:= <<"node.drain_completed">>;
    Name =:= <<"node.backup_created">>;
    Name =:= <<"node.restore_completed">>;
    Name =:= <<"node.upgrade_started">>;
    Name =:= <<"node.upgrade_completed">>;
    Name =:= <<"node.rollback_performed">>
->
    maps:filter(fun(Field, Value) -> valid_lifecycle_field(Name, Field, Value) end, Fields);
lifecycle_event_fields(_, Fields) ->
    Fields.

valid_lifecycle_field(<<"node.peer_disconnect_sent">>, disconnect_cause, 2) ->
    true;
valid_lifecycle_field(Name, Field, Value) when
    (Field =:= from_version orelse Field =:= to_version),
    (Name =:= <<"node.upgrade_started">> orelse
        Name =:= <<"node.upgrade_completed">> orelse
        Name =:= <<"node.rollback_performed">>)
->
    valid_release_version(Value);
valid_lifecycle_field(Name, phase, Value) ->
    lists:member(Value, lifecycle_phases(Name));
valid_lifecycle_field(Name, outcome, Value) ->
    lists:member(Value, lifecycle_outcomes(Name));
valid_lifecycle_field(_, _, _) ->
    false.

valid_release_version(Version) when is_binary(Version), byte_size(Version) =< 32 ->
    re:run(Version, "^[0-9]+\\.[0-9]+\\.[0-9]+$", [{capture, none}]) =:= match;
valid_release_version(_) ->
    false.

lifecycle_phases(<<"node.starting">>) ->
    [starting];
lifecycle_phases(<<"node.ready">>) ->
    [ready];
lifecycle_phases(<<"node.shutdown_started">>) ->
    [quiescing];
lifecycle_phases(<<"node.peer_disconnect_sent">>) ->
    [disconnecting];
lifecycle_phases(<<"node.drain_completed">>) ->
    [complete, failed];
lifecycle_phases(<<"node.backup_created">>) ->
    [backup];
lifecycle_phases(<<"node.restore_completed">>) ->
    [restore];
lifecycle_phases(<<"node.upgrade_started">>) ->
    [upgrade];
lifecycle_phases(<<"node.upgrade_completed">>) ->
    [upgrade];
lifecycle_phases(<<"node.rollback_performed">>) ->
    [rollback].

lifecycle_outcomes(<<"node.starting">>) ->
    [started];
lifecycle_outcomes(<<"node.ready">>) ->
    [ready];
lifecycle_outcomes(<<"node.shutdown_started">>) ->
    [started];
lifecycle_outcomes(<<"node.peer_disconnect_sent">>) ->
    [sent];
lifecycle_outcomes(<<"node.drain_completed">>) ->
    [drained, deadline_expired, disconnect_failed, teardown_failed];
lifecycle_outcomes(<<"node.backup_created">>) ->
    [created];
lifecycle_outcomes(<<"node.restore_completed">>) ->
    [committed];
lifecycle_outcomes(<<"node.upgrade_started">>) ->
    [started];
lifecycle_outcomes(<<"node.upgrade_completed">>) ->
    [succeeded, failed];
lifecycle_outcomes(<<"node.rollback_performed">>) ->
    [succeeded, failed].

valid_configuration_field(Field, Value) when Field =:= origin_host; Field =:= origin_realm ->
    Provider = necto_config_provider:configured_provider(),
    Provider:valid_identity(Value);
valid_configuration_field(version, Value) ->
    is_positive_integer(Value);
valid_configuration_field(previous_version, Value) ->
    is_positive_integer(Value);
valid_configuration_field(rollback_source, Value) ->
    is_positive_integer(Value);
valid_configuration_field(source_schema_version, Value) ->
    is_positive_integer(Value);
valid_configuration_field(target_schema_version, Value) ->
    is_positive_integer(Value);
valid_configuration_field(persisted, Value) ->
    is_boolean(Value);
valid_configuration_field(pending, Value) ->
    is_boolean(Value);
valid_configuration_field(changes, Value) ->
    is_map(Value) andalso safe_change_counts(Value) =/= null;
valid_configuration_field(reasons, Value) ->
    is_list(Value) andalso safe_reasons(Value) =/= null;
valid_configuration_field(phase, Value) ->
    lists:member(Value, [
        queued, validating, preparing, warming, compensating, committing, persisting, terminal, warm
    ]);
valid_configuration_field(outcome, Value) ->
    lists:member(Value, [rolled_back, restoration_failed]);
valid_configuration_field(reason, Value) ->
    lists:member(Value, configuration_reason_codes());
valid_configuration_field(field, Value) ->
    is_atom(Value);
valid_configuration_field(setting, Value) ->
    is_atom(Value);
valid_configuration_field(_, _) ->
    false.

safe_change_counts(Changes) when is_map(Changes) ->
    Keys = [
        peers_added,
        peers_removed,
        peers_changed,
        routes_added,
        routes_removed,
        routes_changed
    ],
    case
        lists:sort(maps:keys(Changes)) =:= lists:sort(Keys) andalso
            lists:all(fun is_nonnegative_integer/1, maps:values(Changes))
    of
        true -> Changes;
        false -> null
    end;
safe_change_counts(_) ->
    null.

safe_reasons(Reasons) when is_list(Reasons), length(Reasons) =< 32 ->
    SafeReasons = [safe_reason(Reason) || Reason <- Reasons],
    case lists:member(invalid, SafeReasons) of
        true -> null;
        false -> SafeReasons
    end;
safe_reasons(_) ->
    null.

safe_reason(#{field := Field, index := Index, reason := Reason} = Entry) ->
    case
        map_size(Entry) =:= 3 andalso is_atom(Field) andalso is_positive_integer(Index) andalso
            lists:member(Reason, configuration_reason_codes())
    of
        true -> #{field => Field, index => Index, reason => Reason};
        false -> invalid
    end;
safe_reason(_) ->
    invalid.

configuration_reason_codes() ->
    [
        invalid_json,
        invalid_structure,
        missing_field,
        invalid_field,
        invalid_operational,
        invalid_previous,
        invalid_version_or_bootstrap,
        unknown_field,
        duplicate_field,
        duplicate_id,
        unknown_peer,
        unsupported_schema_version,
        checksum_mismatch,
        digest_mismatch,
        permission_denied,
        eacces,
        enoent,
        eisdir,
        read_failed,
        write_failed,
        sync_failed,
        close_failed,
        rename_failed,
        directory_sync_failed,
        transport_start_failed,
        transport_stop_failed,
        registry_stage_failed,
        guard_completion_failed,
        timeout,
        stale_version,
        invalid_candidate,
        migration_required,
        rollback_unavailable,
        invalid_history,
        owner_mismatch,
        unsafe_path,
        version_not_new,
        route_compilation_failed,
        persistence_pending
    ].

is_positive_integer(Value) ->
    is_integer(Value) andalso Value > 0.

is_nonnegative_integer(Value) ->
    is_integer(Value) andalso Value >= 0.

mask_imsi(<<"+", _/binary>>, _) ->
    null;
mask_imsi(Value, MncDigits) when is_binary(Value), (MncDigits =:= 2 orelse MncDigits =:= 3) ->
    necto_log_event:mask_digits(Value, 3 + MncDigits);
mask_imsi(_, _) ->
    null.

mask_msisdn(Value, CountryCodeLength) when
    is_binary(Value),
    is_integer(CountryCodeLength),
    CountryCodeLength >= 1,
    CountryCodeLength =< 3
->
    necto_log_event:mask_digits(Value, CountryCodeLength);
mask_msisdn(_, _) ->
    null.

mask_ipv4({A, B, _, _}) when
    is_integer(A), A >= 0, A =< 255, is_integer(B), B >= 0, B =< 255
->
    iolist_to_binary(io_lib:format("~B.~B.x.x", [A, B]));
mask_ipv4(Value) when is_binary(Value) ->
    case inet:parse_address(binary_to_list(Value)) of
        {ok, {A, B, _, _}} -> iolist_to_binary(io_lib:format("~B.~B.x.x", [A, B]));
        _ -> null
    end;
mask_ipv4(_) ->
    null.

mask_ipv6({A, B, C, _, _, _, _, _}) when
    is_integer(A),
    A >= 0,
    A =< 16#ffff,
    is_integer(B),
    B >= 0,
    B =< 16#ffff,
    is_integer(C),
    C >= 0,
    C =< 16#ffff
->
    address_binary(inet:ntoa({A, B, C, 0, 0, 0, 0, 0}));
mask_ipv6(Value) when is_binary(Value) ->
    case inet:parse_address(binary_to_list(Value)) of
        {ok, {A, B, C, _, _, _, _, _}} ->
            address_binary(inet:ntoa({A, B, C, 0, 0, 0, 0, 0}));
        _ ->
            null
    end;
mask_ipv6(_) ->
    null.

address_binary({error, _}) -> null;
address_binary(Address) -> list_to_binary(Address).

-doc "Convert an OpenDSC event value to its safe representation. Introduced in 1.0.0.".
-spec safe_value(term()) -> term().
safe_value(Value) ->
    safe_value(Value, operational).

safe_value(null, _) ->
    null;
safe_value(Value, never_log) ->
    _ = Value,
    null;
safe_value(Value, ue_ipv4) ->
    mask_ipv4(Value);
safe_value(Value, ue_ipv6) ->
    mask_ipv6(Value);
safe_value(Value, imsi) ->
    _ = Value,
    null;
safe_value(Value, msisdn) ->
    _ = Value,
    null;
safe_value(Value, subscriber_identifier) ->
    _ = Value,
    null;
safe_value(Value, _) when is_atom(Value); is_binary(Value); is_integer(Value); is_float(Value) ->
    Value;
safe_value(Value, _) when is_boolean(Value) ->
    Value;
safe_value(Values, _) when is_list(Values) ->
    [safe_value(Value) || Value <- Values];
safe_value({A, B, C, D} = Address, _) when
    is_integer(A), is_integer(B), is_integer(C), is_integer(D)
->
    address_binary(inet:ntoa(Address));
safe_value({A, B, C, D, E, F, G, H} = Address, _) when
    is_integer(A),
    is_integer(B),
    is_integer(C),
    is_integer(D),
    is_integer(E),
    is_integer(F),
    is_integer(G),
    is_integer(H)
->
    address_binary(inet:ntoa(Address));
safe_value(_, _) ->
    null.

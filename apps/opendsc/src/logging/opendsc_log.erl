-module(opendsc_log).
-moduledoc <<
    "Allowlisted structured events shared by all OpenDSC components.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration.\n"
>>.
-export([
    configure/0,
    event/2,
    emit/2,
    safety_filter/2,
    is_normalized/1,
    build_table/1,
    publish_table/2,
    clear_table/0,
    registered/0,
    registered_snapshot/0,
    replace_owner/2,
    allowed_fields/0,
    common_fields/0,
    sensitivity/1,
    level/2
]).

-define(CATALOGUE_KEY, {?MODULE, catalogue}).

-doc "Publish an already validated staging handoff and event table atomically. Introduced in 0.1.0. Unreleased P1 addition.".
-spec publish_table(map(), map()) -> ok.
publish_table(#{version := 1, sealed := true} = Staging, #{version := 1, sealed := true} = Table) ->
    Alarms = nexgen_alarm_catalogue:from_staging(Staging),
    persistent_term:put(?CATALOGUE_KEY, #{staging => Staging, events => Table, alarms => Alarms}).

-doc "Remove the published catalogue snapshot. Introduced in 0.1.0. Unreleased P1 addition.".
-spec clear_table() -> ok.
clear_table() ->
    _ = persistent_term:erase(?CATALOGUE_KEY),
    ok.

-doc "Return whether a complete event table is published. Introduced in 0.1.0. Unreleased P1 addition.".
-spec registered() -> boolean().
registered() ->
    persistent_term:get(?CATALOGUE_KEY, undefined) =/= undefined.

-doc "Return the published staging handoff and event table or an explicit error. Introduced in 0.1.0. Unreleased P1 addition.".
-spec registered_snapshot() -> {ok, map()} | {error, not_registered}.
registered_snapshot() ->
    case persistent_term:get(?CATALOGUE_KEY, undefined) of
        undefined -> {error, not_registered};
        Snapshot -> {ok, Snapshot}
    end.

-doc "Validate and atomically replace an owner's registered contribution. Introduced in 0.1.0. Unreleased P1 addition.".
-spec replace_owner(platform | diameter, map()) -> ok | {error, term()}.
replace_owner(Owner, Contribution) ->
    case registered_snapshot() of
        {ok, #{staging := Staging}} ->
            case nexgen_catalogue_staging:replace(Staging, Owner, Contribution) of
                {ok, Updated} ->
                    case build_table(Updated) of
                        {ok, Table} -> publish_table(Updated, Table);
                        {error, _} = Error -> Error
                    end;
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end.

-doc "Return the registered event input allowlist. Introduced in 0.1.0. Unreleased P1 addition.".
-spec allowed_fields() -> [atom()].
allowed_fields() ->
    maps:get(allowed_fields, event_table()).

-doc "Return the registered ordered common event fields. Introduced in 0.1.0. Unreleased P1 addition.".
-spec common_fields() -> [atom()].
common_fields() ->
    maps:get(common_fields, event_table()).

-doc "Return a registered field's sensitivity, or the legacy unknown-field class. Introduced in 0.1.0. Unreleased P1 addition.".
-spec sensitivity(atom()) -> atom().
sensitivity(Field) ->
    case maps:find(Field, maps:get(fields, event_table())) of
        {ok, {_, _, Class}} -> Class;
        error -> operational
    end.

-doc "Return the registered event level, applying conditional policy rules. Introduced in 0.1.0. Unreleased P1 addition.".
-spec level(binary(), map()) -> error | warning | info | debug.
level(Name, Fields) ->
    case maps:find(Name, maps:get(level_policies, event_table())) of
        {ok, #{default := Default, rules := Rules}} -> policy_level(Rules, Fields, Default);
        error -> info
    end.

policy_level([{Field, Value, Level} | Rest], Fields, Default) when is_map(Fields) ->
    case maps:find(Field, Fields) of
        {ok, Value} -> Level;
        _ -> policy_level(Rest, Fields, Default)
    end;
policy_level(_, _, Default) ->
    Default.

event_table() ->
    case registered_snapshot() of
        {ok, #{events := Table}} -> Table;
        {error, not_registered} -> error(catalogue_not_registered)
    end.

-doc "Build a complete event table from a sealed owner handoff without publishing it. Introduced in 0.1.0. Unreleased P1 addition.".
-spec build_table(map()) -> {ok, map()} | {error, term()}.
build_table(#{version := 1, sealed := true, owners := Owners}) ->
    Initial = #{
        version => 1,
        sealed => true,
        owners => #{},
        events => #{},
        event_owners => #{},
        fields => #{},
        field_owners => #{},
        level_policies => #{}
    },
    build_owner_tables([platform, diameter], Owners, Initial);
build_table(_) ->
    {error, unsealed_catalogue}.

build_owner_tables([], _, Table) ->
    {ok, Table};
build_owner_tables([Owner | Rest], Owners, Table) ->
    case maps:find(Owner, Owners) of
        {ok, #{events := Providers}} ->
            case build_providers(Owner, Providers, Table) of
                {ok, Next} ->
                    Registered = maps:get(owners, Next),
                    build_owner_tables(Rest, Owners, Next#{
                        owners := Registered#{Owner => Providers}
                    });
                {error, _} = Error ->
                    Error
            end;
        error ->
            {error, {missing_owner, Owner}}
    end.

build_providers(_, [], Table) ->
    {ok, Table};
build_providers(Owner, [Provider | Rest], Table) ->
    case nexgen_catalogue_loader:validate_event_data(Provider) of
        ok -> add_provider(Owner, Provider, Rest, Table);
        {error, invalid_event_data} -> {error, {invalid_event_contribution, Owner}}
    end.

add_provider(Owner, Provider, Rest, Table) ->
    case add_shared_metadata(Owner, Provider, Table) of
        {ok, WithShared} ->
            case add_fields(Owner, maps:get(fields, Provider), WithShared) of
                {ok, WithFields} ->
                    case add_events(Owner, maps:get(events, Provider), Provider, WithFields) of
                        {ok, Next} -> build_providers(Owner, Rest, Next);
                        {error, _} = Error -> Error
                    end;
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end.

add_shared_metadata(Owner, Provider, Table) ->
    Keys = [common_fields, common_field_meanings],
    Shared = maps:with(Keys, Provider),
    case maps:find(shared_owner, Table) of
        error ->
            {ok,
                maps:merge(
                    Table#{
                        shared_owner => Owner, allowed_fields => maps:get(allowed_fields, Provider)
                    },
                    Shared
                )};
        {ok, Previous} ->
            case [Key || Key <- Keys, maps:get(Key, Table) =/= maps:get(Key, Shared)] of
                [] ->
                    Allowed = maps:get(allowed_fields, Table),
                    New = [
                        Field
                     || Field <- maps:get(allowed_fields, Provider),
                        not lists:member(Field, Allowed)
                    ],
                    {ok, Table#{allowed_fields := Allowed ++ New}};
                [Key | _] ->
                    {error, {conflicting_metadata, Key, common, {Previous, Owner}}}
            end
    end.

add_fields(_, [], Table) ->
    {ok, Table};
add_fields(Owner, [{Name, Path, Meaning, Sensitivity} | Rest], Table) ->
    Fields = maps:get(fields, Table),
    Owners = maps:get(field_owners, Table),
    Metadata = {Path, Meaning, Sensitivity},
    case maps:find(Name, Fields) of
        error ->
            add_fields(Owner, Rest, Table#{
                fields := Fields#{Name => Metadata}, field_owners := Owners#{Name => Owner}
            });
        {ok, Metadata} ->
            add_fields(Owner, Rest, Table);
        {ok, _} ->
            {error, {conflicting_metadata, field, Name, {maps:get(Name, Owners), Owner}}}
    end.

add_events(_, [], _, Table) ->
    {ok, Table};
add_events(Owner, [#{name := Name} = Event | Rest], Provider, Table) ->
    Events = maps:get(events, Table),
    Owners = maps:get(event_owners, Table),
    case maps:find(Name, Owners) of
        {ok, Previous} ->
            {error, {duplicate_event, Name, Previous, Owner}};
        error ->
            Policies = maps:get(level_policies, Table),
            Policy = maps:get(Name, maps:get(level_policies, Provider)),
            add_events(Owner, Rest, Provider, Table#{
                events := Events#{Name => Event},
                event_owners := Owners#{Name => Owner},
                level_policies := Policies#{Name => Policy}
            })
    end.

-doc "Install the shared F4 JSON formatter, safety filter and primary log level on the default handler. Returns an explicit logger configuration error. Introduced in 0.1.0.".
-spec configure() -> ok | {error, term()}.
configure() ->
    case logger:set_handler_config(default, formatter, {opendsc_json_formatter, #{}}) of
        ok ->
            case ensure_safety_filter() of
                ok -> logger:set_primary_config(level, info);
                {error, _} = Error -> Error
            end;
        {error, _} = Error ->
            Error
    end.

-doc "Build the normalized nested event envelope from internal flat context, applying only registered fields and their sensitivity policy. Returns an internal normalized map. Introduced in 0.1.0.".
-spec event(binary(), map()) -> map().
event(Name, Fields) ->
    Registered = maps:with(
        allowed_fields(),
        maps:merge(Fields, opendsc_trace:current_ids())
    ),
    Allowed = event_fields(Name, Registered),
    #{
        '$opendsc_normalized' => normalization_token(),
        event => Name,
        node => node(),
        service => opendsc,
        local => #{
            origin_host => safe_value(maps:get(origin_host, Allowed, null)),
            origin_realm => safe_value(maps:get(origin_realm, Allowed, null))
        },
        peer => #{
            id => safe_value(maps:get(peer_id, Allowed, null)),
            origin_host => safe_value(maps:get(peer_origin_host, Allowed, null)),
            origin_realm => safe_value(maps:get(peer_origin_realm, Allowed, null)),
            identity_source => safe_value(maps:get(identity_source, Allowed, null)),
            configured_origin_host => safe_value(maps:get(configured_origin_host, Allowed, null)),
            configured_origin_realm => safe_value(maps:get(configured_origin_realm, Allowed, null)),
            vendor_id => safe_value(maps:get(vendor_id, Allowed, null)),
            product_name => safe_value(maps:get(product_name, Allowed, null)),
            applications => safe_value(maps:get(applications, Allowed, null)),
            role => safe_value(maps:get(role, Allowed, null)),
            direction => safe_value(maps:get(direction, Allowed, null))
        },
        transport => #{
            protocol => safe_value(maps:get(transport_protocol, Allowed, null)),
            local_address => safe_value(maps:get(local_address, Allowed, null)),
            local_port => safe_value(maps:get(local_port, Allowed, null)),
            remote_address => safe_value(maps:get(remote_address, Allowed, null)),
            remote_port => safe_value(maps:get(remote_port, Allowed, null)),
            sctp_local_addresses => safe_value(maps:get(sctp_local_addresses, Allowed, null)),
            sctp_remote_addresses => safe_value(maps:get(sctp_remote_addresses, Allowed, null)),
            bound_device => safe_value(maps:get(bound_device, Allowed, null))
        },
        state => #{
            from => safe_value(maps:get(previous_state, Allowed, null)),
            to => safe_value(maps:get(new_state, Allowed, null))
        },
        reason => #{
            category => safe_value(maps:get(reason, Allowed, null)),
            detail => safe_value(maps:get(reason_detail, Allowed, null)),
            deadline_ms => safe_value(maps:get(deadline_ms, Allowed, null)),
            disconnect_cause => safe_value(maps:get(disconnect_cause, Allowed, null))
        },
        connection => #{
            uptime_ms => safe_value(maps:get(uptime_ms, Allowed, null)),
            reconnect_attempt => safe_value(maps:get(attempt, Allowed, null)),
            timer_kind => safe_value(maps:get(timer_kind, Allowed, null)),
            timing_kind => safe_value(maps:get(timing_kind, Allowed, null)),
            delay_min_ms => safe_value(maps:get(delay_min_ms, Allowed, null)),
            delay_max_ms => safe_value(maps:get(delay_max_ms, Allowed, null)),
            scheduling_anchor => safe_value(maps:get(scheduling_anchor, Allowed, null)),
            observed_at_ms => safe_value(maps:get(observed_at_ms, Allowed, null))
        },
        msg => #{
            route_peer_id => safe_value(maps:get(route_peer_id, Allowed, null)),
            session_id_hash => safe_value(maps:get(session_id_hash, Allowed, null)),
            hop_by_hop_id => safe_value(maps:get(hop_by_hop_id, Allowed, null)),
            end_to_end_id => safe_value(maps:get(end_to_end_id, Allowed, null)),
            command_code => safe_value(maps:get(command_code, Allowed, null)),
            application_id => safe_value(maps:get(application_id, Allowed, null)),
            message_origin_host => safe_value(maps:get(message_origin_host, Allowed, null)),
            destination_realm => safe_value(maps:get(destination_realm, Allowed, null)),
            result_code => safe_value(maps:get(result_code, Allowed, null))
        },
        impact => #{
            realms_without_route => safe_value(maps:get(realms_without_route, Allowed, null))
        },
        details => details(Allowed)
    }.

-doc "Check that an internal event carries this module's private normalization marker. Introduced in 0.1.0.".
-spec is_normalized(map()) -> boolean().
is_normalized(#{'$opendsc_normalized' := Token}) ->
    Token =:= normalization_token();
is_normalized(_) ->
    false.

-doc "Emit the normalized event at its event-specific level and return ok. Unknown fields are discarded before Logger receives the report. Introduced in 0.1.0.".
-spec emit(binary(), map()) -> ok.
emit(Name, Fields) ->
    logger:log(
        level(Name, Fields),
        event(Name, Fields),
        opendsc_trace:current_ids()
    ).

ensure_safety_filter() ->
    case logger:get_handler_config(default) of
        {ok, Handler} ->
            case lists:keyfind(opendsc_safety, 1, maps:get(filters, Handler, [])) of
                false ->
                    logger:add_handler_filter(
                        default,
                        opendsc_safety,
                        {fun opendsc_log:safety_filter/2, undefined}
                    );
                {opendsc_safety, {Filter, _}} ->
                    case Filter =:= fun opendsc_log:safety_filter/2 of
                        true -> ok;
                        false -> {error, conflicting_safety_filter}
                    end
            end;
        {error, _} = Error ->
            Error
    end.

-doc "Suppress logger reports whose map keys identify authentication material, subscriber profile, raw Session-Id, or payload data. Returns `stop` or the unchanged logger event. Introduced in 0.1.0.".
-spec safety_filter(logger:log_event(), term()) -> logger:log_event() | stop.
safety_filter(#{msg := Msg} = LogEvent, _) ->
    case Msg of
        {report, Report} ->
            case forbidden_report({report, Report}) of
                true -> stop;
                false -> LogEvent
            end;
        _ ->
            stop
    end;
safety_filter(LogEvent, _) ->
    _ = LogEvent,
    stop.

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
        not lists:member(sensitivity(Field), [never_log])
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
    safe_value(Value, sensitivity(Field)).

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
    opendsc_config_schema:valid_identity(Value);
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

mask_imsi(Value, MncDigits) when is_binary(Value), (MncDigits =:= 2 orelse MncDigits =:= 3) ->
    PrefixLength = 3 + MncDigits,
    case all_digits(Value) andalso byte_size(Value) > PrefixLength of
        true ->
            <<Prefix:PrefixLength/binary, Rest/binary>> = Value,
            <<Prefix/binary, (binary:copy(<<"x">>, byte_size(Rest)))/binary>>;
        false ->
            null
    end;
mask_imsi(_, _) ->
    null.

mask_msisdn(Value, CountryCodeLength) when
    is_binary(Value),
    is_integer(CountryCodeLength),
    CountryCodeLength >= 1,
    CountryCodeLength =< 3
->
    {Prefix, Digits} =
        case Value of
            <<"+", Rest/binary>> -> {<<"+">>, Rest};
            _ -> {<<>>, Value}
        end,
    case all_digits(Digits) andalso byte_size(Digits) > CountryCodeLength of
        true ->
            <<Country:CountryCodeLength/binary, NumberTail/binary>> = Digits,
            <<
                Prefix/binary,
                Country/binary,
                (binary:copy(<<"x">>, byte_size(NumberTail)))/binary
            >>;
        false ->
            null
    end;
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

all_digits(<<>>) -> false;
all_digits(Value) -> lists:all(fun(C) -> C >= $0 andalso C =< $9 end, binary_to_list(Value)).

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

forbidden_report({report, #{msg := #{session_id_hash := Hash} = Message} = Report}) ->
    case is_normalized(Report) andalso valid_session_hash(Hash) of
        true -> contains_forbidden(Report#{msg => maps:remove(session_id_hash, Message)});
        false -> contains_forbidden(Report)
    end;
forbidden_report({report, Report}) ->
    contains_forbidden(Report).

valid_session_hash(null) ->
    true;
valid_session_hash(Hash) when is_binary(Hash), byte_size(Hash) =:= 64 ->
    lists:all(
        fun(C) -> (C >= $0 andalso C =< $9) orelse (C >= $a andalso C =< $f) end,
        binary_to_list(Hash)
    );
valid_session_hash(_) ->
    false.

contains_forbidden(Map) when is_map(Map) ->
    lists:any(
        fun({Key, Value}) -> forbidden_key(Key) orelse contains_forbidden(Value) end,
        maps:to_list(Map)
    );
contains_forbidden(List) when is_list(List) ->
    lists:any(fun contains_forbidden/1, List);
contains_forbidden(Tuple) when is_tuple(Tuple) ->
    contains_forbidden(tuple_to_list(Tuple));
contains_forbidden(_) ->
    false.

forbidden_key(Key) when is_atom(Key) ->
    forbidden_key(atom_to_binary(Key, utf8));
forbidden_key(Key) when is_binary(Key) ->
    Normalized = [
        Character
     || Character <- string:lowercase(binary_to_list(Key)),
        (Character >= $a andalso Character =< $z) orelse
            (Character >= $0 andalso Character =< $9)
    ],
    lists:any(
        fun(Bad) -> string:find(Normalized, Bad) =/= nomatch end,
        [
            "auth",
            "credential",
            "rand",
            "xres",
            "autn",
            "kasme",
            "eap",
            "subscriber",
            "profile",
            "userdata",
            "subscriptiondata",
            "sessionid",
            "payload",
            "packet"
        ]
    );
forbidden_key(_) ->
    false.

normalization_token() ->
    Key = {?MODULE, normalized_event_token},
    case persistent_term:get(Key, undefined) of
        undefined ->
            global:trans(
                {Key, self()},
                fun() ->
                    case persistent_term:get(Key, undefined) of
                        undefined ->
                            Token = make_ref(),
                            persistent_term:put(Key, Token),
                            Token;
                        Token ->
                            Token
                    end
                end
            );
        Token ->
            Token
    end.

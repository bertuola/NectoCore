-module(opendsc_log).
-moduledoc <<
    "Allowlisted structured events shared by all OpenDSC components.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration.\n"
>>.
-import(opendsc_log_policy, [details/1, policy_level/3, safe_value/1]).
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

-doc "Publish an already validated staging handoff and event table atomically. Introduced in 0.1.0. Unreleased P1 addition.".
-spec publish_table(map(), map()) -> ok.
publish_table(#{version := 1, sealed := true} = Staging, #{version := 1, sealed := true} = Table) ->
    opendsc_catalogue_coordinator:publish_table(Staging, Table).

-doc "Remove the published catalogue snapshot. Introduced in 0.1.0. Unreleased P1 addition.".
-spec clear_table() -> ok.
clear_table() ->
    opendsc_catalogue_coordinator:clear().

-doc "Return whether a complete event table is published. Introduced in 0.1.0. Unreleased P1 addition.".
-spec registered() -> boolean().
registered() ->
    opendsc_catalogue_coordinator:registered().

-doc "Return the published staging handoff and event table or an explicit error. Introduced in 0.1.0. Unreleased P1 addition.".
-spec registered_snapshot() -> {ok, map()} | {error, not_registered}.
registered_snapshot() ->
    opendsc_catalogue_coordinator:snapshot().

-doc "Validate and atomically replace an owner's registered contribution. Introduced in 0.1.0. Unreleased P1 addition.".
-spec replace_owner(platform | diameter, map()) -> ok | {error, term()}.
replace_owner(Owner, Contribution) ->
    opendsc_catalogue_coordinator:replace_owner(Owner, Contribution).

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

event_table() ->
    case registered_snapshot() of
        {ok, #{events := Table}} -> Table;
        {error, not_registered} -> error(catalogue_not_registered)
    end.

-doc "Build a complete event table from a sealed owner handoff without publishing it. Introduced in 0.1.0. Unreleased P1 addition.".
-spec build_table(map()) -> {ok, map()} | {error, term()}.
build_table(#{version := 1, sealed := true, owners := Owners}) when is_map(Owners) ->
    necto_log_catalogue:build_staged(
        [platform, diameter], Owners, {necto_catalogue_loader, validate_event_data}
    );
build_table(#{version := 1, sealed := true, owners := Owners}) ->
    maps:find(platform, Owners);
build_table(_) ->
    {error, unsealed_catalogue}.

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
    Allowed = opendsc_log_policy:context(Name, Fields),
    {Node, Service} = opendsc_log_policy:identity(),
    #{
        '$opendsc_normalized' => normalization_token(),
        event => Name,
        node => Node,
        service => Service,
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

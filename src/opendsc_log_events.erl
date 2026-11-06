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
    allowed_fields/0,
    level/2
]).

-type event() :: #{
    name := binary(),
    description := binary(),
    level := error | warning | info | debug | conditional,
    fields := [{atom(), binary()}]
}.

-doc "Return the sorted event catalogue with descriptions, default/conditional levels, and event-specific field meanings. Introduced in 0.1.0.".
-spec events() -> [event()].
events() ->
    [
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
            <<"config.peers_file_invalid">>,
            <<"The peer file could not be decoded or has an invalid root structure.">>,
            error,
            [{reason, <<"File parsing or structure failure category.">>}]
        ),
        definition(
            <<"config.peers_file_missing">>,
            <<"The configured peer file is missing; startup continues with no peers.">>,
            warning,
            [{path, <<"Configured peer-file path.">>}]
        ),
        definition(
            <<"config.peers_file_read_failed">>,
            <<"The configured peer file could not be read and startup fails.">>,
            error,
            [{path, <<"Configured peer-file path.">>}, {reason, <<"Read failure category.">>}]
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
            <<"config.route_invalid">>,
            <<"A route entry was skipped after validation failed.">>,
            warning,
            [
                {path, <<"Operational file path.">>},
                {index, <<"One-based route index.">>},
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
            <<"An inbound connection failed configured identity, direction, or duplicate admission.">>,
            warning,
            [{reason, <<"Admission rejection category.">>}]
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
        )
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
        {remote_port, <<"Actual remote socket port, when available.">>}
    ].

-doc "Return the complete allowlist of common and event-specific context fields. Unknown fields are discarded. Introduced in 0.1.0.".
-spec allowed_fields() -> [atom()].
allowed_fields() ->
    lists:usort(
        common_fields() ++
            [
                reason,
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
                route_peer_id,
                session_id_hash,
                hop_by_hop_id,
                end_to_end_id,
                message_origin_host,
                destination_realm
            ]
    ).

-doc "Return the existing event-specific logger level; watchdog okay is info, other watchdog states warn, and unknown events default to info. Introduced in 0.1.0.".
-spec level(binary(), map()) -> error | warning | info | debug.
level(<<"diameter.routing.forwarded">>, _) -> debug;
level(<<"diameter.routing.rejected">>, _) -> warning;
level(<<"config.route_invalid">>, _) -> warning;
level(<<"config.bootstrap_invalid">>, _) -> error;
level(<<"config.peers_file_invalid">>, _) -> error;
level(<<"config.peers_file_read_failed">>, _) -> error;
level(<<"diameter.integration.error">>, _) -> error;
level(<<"diameter.peer.watchdog">>, #{new_state := okay}) -> info;
level(<<"diameter.peer.watchdog">>, _) -> warning;
level(<<"diameter.peer.connect_failed">>, _) -> warning;
level(<<"diameter.peer.capx_timeout">>, _) -> warning;
level(<<"diameter.peer.admission_rejected">>, _) -> warning;
level(<<"diameter.peer.down">>, _) -> warning;
level(<<"diameter.peer.dpa_timeout">>, _) -> warning;
level(<<"diameter.request.rejected">>, _) -> warning;
level(<<"diameter.request.invalid">>, _) -> warning;
level(<<"config.peer_invalid">>, _) -> warning;
level(<<"config.peers_file_missing">>, _) -> warning;
level(_, _) -> info.

definition(Name, Description, Level, Fields) ->
    #{name => Name, description => Description, level => Level, fields => Fields}.

routing_fields() ->
    [
        {route_peer_id, <<"Configured target peer id, when resolved.">>},
        {session_id_hash, <<"Lowercase SHA-256 of Session-Id bytes, or null.">>},
        {hop_by_hop_id, <<"Incoming Hop-by-Hop Identifier.">>},
        {end_to_end_id, <<"Incoming End-to-End Identifier.">>},
        {command_code, <<"Diameter command code.">>},
        {application_id, <<"Diameter application identifier.">>},
        {message_origin_host, <<"Validated bounded message Origin-Host, or null.">>},
        {destination_realm, <<"Validated bounded Destination-Realm, or null.">>}
    ].

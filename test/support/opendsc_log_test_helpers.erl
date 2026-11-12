-module(opendsc_log_test_helpers).
-export([field/2, field/3, timestamp_us/1]).

field(Event, Field, Default) ->
    try field(Event, Field) of
        Value -> Value
    catch
        error:{badkey, _} -> Default
    end.

field(Event, <<"event">>) -> maps:get(<<"event">>, Event);
field(Event, <<"level">>) -> maps:get(<<"level">>, Event);
field(Event, <<"ts">>) -> maps:get(<<"ts">>, Event);
field(Event, <<"origin_host">>) -> get(Event, [<<"local">>, <<"origin_host">>]);
field(Event, <<"origin_realm">>) -> get(Event, [<<"local">>, <<"origin_realm">>]);
field(Event, <<"peer_id">>) -> get(Event, [<<"peer">>, <<"id">>]);
field(Event, <<"peer_origin_host">>) -> get(Event, [<<"peer">>, <<"origin_host">>]);
field(Event, <<"peer_origin_realm">>) -> get(Event, [<<"peer">>, <<"origin_realm">>]);
field(Event, <<"identity_source">>) -> get(Event, [<<"peer">>, <<"identity_source">>]);
field(Event, <<"configured_origin_host">>) -> get(Event, [<<"peer">>, <<"configured_origin_host">>]);
field(Event, <<"configured_origin_realm">>) -> get(Event, [<<"peer">>, <<"configured_origin_realm">>]);
field(Event, <<"vendor_id">>) -> get(Event, [<<"peer">>, <<"vendor_id">>]);
field(Event, <<"product_name">>) -> get(Event, [<<"peer">>, <<"product_name">>]);
field(Event, <<"applications">>) -> get(Event, [<<"peer">>, <<"applications">>]);
field(Event, <<"role">>) -> get(Event, [<<"peer">>, <<"role">>]);
field(Event, <<"direction">>) -> get(Event, [<<"peer">>, <<"direction">>]);
field(Event, <<"transport_protocol">>) -> get(Event, [<<"transport">>, <<"protocol">>]);
field(Event, <<"local_address">>) -> get(Event, [<<"transport">>, <<"local_address">>]);
field(Event, <<"local_port">>) -> get(Event, [<<"transport">>, <<"local_port">>]);
field(Event, <<"remote_address">>) -> get(Event, [<<"transport">>, <<"remote_address">>]);
field(Event, <<"remote_port">>) -> get(Event, [<<"transport">>, <<"remote_port">>]);
field(Event, <<"sctp_local_addresses">>) -> get(Event, [<<"transport">>, <<"sctp_local_addresses">>]);
field(Event, <<"sctp_remote_addresses">>) ->
    get(Event, [<<"transport">>, <<"sctp_remote_addresses">>]);
field(Event, <<"bound_device">>) -> get(Event, [<<"transport">>, <<"bound_device">>]);
field(Event, <<"previous_state">>) -> get(Event, [<<"state">>, <<"from">>]);
field(Event, <<"new_state">>) -> get(Event, [<<"state">>, <<"to">>]);
field(Event, <<"reason">>) -> get(Event, [<<"reason">>, <<"category">>]);
field(Event, <<"reason_detail">>) -> get(Event, [<<"reason">>, <<"detail">>]);
field(Event, <<"deadline_ms">>) -> get(Event, [<<"reason">>, <<"deadline_ms">>]);
field(Event, <<"disconnect_cause">>) -> get(Event, [<<"reason">>, <<"disconnect_cause">>]);
field(Event, <<"uptime_ms">>) -> get(Event, [<<"connection">>, <<"uptime_ms">>]);
field(Event, <<"attempt">>) -> get(Event, [<<"connection">>, <<"reconnect_attempt">>]);
field(Event, <<"timer_kind">>) -> get(Event, [<<"connection">>, <<"timer_kind">>]);
field(Event, <<"timing_kind">>) -> get(Event, [<<"connection">>, <<"timing_kind">>]);
field(Event, <<"delay_min_ms">>) -> get(Event, [<<"connection">>, <<"delay_min_ms">>]);
field(Event, <<"delay_max_ms">>) -> get(Event, [<<"connection">>, <<"delay_max_ms">>]);
field(Event, <<"scheduling_anchor">>) -> get(Event, [<<"connection">>, <<"scheduling_anchor">>]);
field(Event, <<"observed_at_ms">>) -> get(Event, [<<"connection">>, <<"observed_at_ms">>]);
field(Event, <<"route_peer_id">>) -> get(Event, [<<"msg">>, <<"route_peer_id">>]);
field(Event, <<"session_id_hash">>) -> get(Event, [<<"msg">>, <<"session_id_hash">>]);
field(Event, <<"hop_by_hop_id">>) -> get(Event, [<<"msg">>, <<"hop_by_hop_id">>]);
field(Event, <<"end_to_end_id">>) -> get(Event, [<<"msg">>, <<"end_to_end_id">>]);
field(Event, <<"command_code">>) -> get(Event, [<<"msg">>, <<"command_code">>]);
field(Event, <<"application_id">>) -> get(Event, [<<"msg">>, <<"application_id">>]);
field(Event, <<"message_origin_host">>) -> get(Event, [<<"msg">>, <<"message_origin_host">>]);
field(Event, <<"destination_realm">>) -> get(Event, [<<"msg">>, <<"destination_realm">>]);
field(Event, <<"result_code">>) -> get(Event, [<<"msg">>, <<"result_code">>]);
field(Event, <<"realms_without_route">>) -> get(Event, [<<"impact">>, <<"realms_without_route">>]);
field(Event, Field) -> get(Event, [<<"details">>, Field]).

timestamp_us(Event) ->
    calendar:rfc3339_to_system_time(binary_to_list(maps:get(<<"ts">>, Event)), [
        {unit, microsecond}
    ]).

get(Map, [Key]) ->
    maps:get(Key, Map);
get(Map, [Key | Rest]) ->
    get(maps:get(Key, Map), Rest).

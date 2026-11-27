-module(opendsc_alarm_history_codec_tests).
-include_lib("eunit/include/eunit.hrl").

backend_failure_transitions_round_trip_test() ->
    {ok, Definition} = opendsc_alarm_defs:lookup(backend_failing),
    Alarm = Definition#{
        key => {backend_failing, {backend, <<"proof-backend">>}},
        details => #{},
        first_raised => 100,
        last_changed => 200,
        cleared_at => undefined
    },
    lists:foreach(
        fun(Transition) ->
            Record = #{transition => Transition, alarm => Alarm},
            {ok, Json} = opendsc_alarm_history_codec:encode(1, Record),
            ?assertEqual({ok, 1, Record}, opendsc_alarm_history_codec:decode(Json))
        end,
        [raised, acknowledged]
    ).

overload_transitions_round_trip_test() ->
    lists:foreach(
        fun({Type, Object}) ->
            {ok, Definition} = opendsc_alarm_defs:lookup(Type),
            Alarm = Definition#{
                key => {Type, Object},
                details => #{},
                first_raised => 100,
                last_changed => 200,
                cleared_at => undefined
            },
            Record = #{transition => raised, alarm => Alarm},
            {ok, Json} = opendsc_alarm_history_codec:encode(1, Record),
            ?assertEqual({ok, 1, Record}, opendsc_alarm_history_codec:decode(Json))
        end,
        [
            {peer_overloaded, {peer, <<"peer-1">>}},
            {local_overload, {node, <<"previous@node">>}}
        ]
    ).

round_trip_historical_alarm_test() ->
    Record = #{
        transition => acknowledged,
        alarm => #{
            key => {memory_high, {node, <<"previous@node">>}},
            severity => major,
            event_type => environmentalAlarm,
            probable_cause => memory_high,
            specific_problem => <<"Memory high">>,
            details => #{reason => resource_high},
            first_raised => 100,
            last_changed => 200,
            cleared_at => undefined
        }
    },
    {ok, Json} = opendsc_alarm_history_codec:encode(42, Record),
    Stored = json:decode(Json),
    ?assertEqual(<<"environmentalAlarm">>, maps:get(<<"event_type">>, Stored)),
    ?assertEqual(<<"memory_high">>, maps:get(<<"probable_cause">>, Stored)),
    ?assertEqual(<<"Memory high">>, maps:get(<<"specific_problem">>, Stored)),
    ?assertEqual({ok, 42, Record}, opendsc_alarm_history_codec:decode(Json)).

sctp_alarm_reasons_round_trip_test() ->
    lists:foreach(
        fun({Type, Object, Severity, EventType}) ->
            {ok, Definition} = opendsc_alarm_defs:lookup(Type),
            ?assertEqual(EventType, maps:get(event_type, Definition)),
            Record = #{
                transition => raised,
                alarm => Definition#{
                    key => {Type, Object},
                    severity => Severity,
                    details => #{reason => Type},
                    first_raised => 100,
                    last_changed => 100,
                    cleared_at => undefined
                }
            },
            {ok, Json} = opendsc_alarm_history_codec:encode(1, Record),
            ?assertEqual({ok, 1, Record}, opendsc_alarm_history_codec:decode(Json))
        end,
        [
            {sctp_path_down, {peer, <<"peer-1/127.0.0.2">>}, minor, communicationsAlarm},
            {sctp_parameters_inconsistent, {peer, <<"peer-1">>}, warning, processingErrorAlarm}
        ]
    ).

legacy_sctp_consistency_classification_round_trip_test() ->
    {ok, Definition} = opendsc_alarm_defs:lookup(sctp_parameters_inconsistent),
    Record = #{
        transition => raised,
        alarm => Definition#{
            key => {sctp_parameters_inconsistent, {peer, <<"peer-1">>}},
            event_type => communicationsAlarm,
            details => #{reason => sctp_parameters_inconsistent},
            first_raised => 100,
            last_changed => 100,
            cleared_at => undefined
        }
    },
    {ok, Json} = opendsc_alarm_history_codec:encode(1, Record),
    ?assertEqual({ok, 1, Record}, opendsc_alarm_history_codec:decode(Json)).

corrupt_and_unrecognized_json_is_rejected_test() ->
    lists:foreach(
        fun(Json) ->
            ?assertEqual({error, invalid_record}, opendsc_alarm_history_codec:decode(Json))
        end,
        [
            <<"not-json">>,
            <<"[]">>,
            <<"{\"sequence\":1}">>,
            <<"{\"sequence\":1,\"operator\":\"private\"}">>,
            <<"{}">>
        ]
    ).

unknown_or_sensitive_fields_are_rejected_test() ->
    Record = #{
        transition => raised,
        alarm => #{
            key => {peer_down, {peer, <<"peer-1">>}},
            severity => major,
            event_type => communicationsAlarm,
            probable_cause => peer_unavailable,
            specific_problem => <<"Peer down">>,
            details => #{},
            first_raised => 1,
            last_changed => 1,
            cleared_at => undefined
        }
    },
    {ok, Json} = opendsc_alarm_history_codec:encode(1, Record),
    Map = json:decode(Json),
    lists:foreach(
        fun(Bad) ->
            ?assertEqual(
                {error, invalid_record},
                opendsc_alarm_history_codec:decode(iolist_to_binary(json:encode(Bad)))
            )
        end,
        [
            Map#{<<"operator">> => <<"private">>},
            Map#{<<"acknowledged">> => true},
            Map#{<<"type">> => <<"unrecognized-type">>},
            Map#{<<"reason">> => <<"raw-data">>},
            Map#{<<"event_type">> => <<"environmentalAlarm">>},
            Map#{<<"probable_cause">> => <<"memory_high">>},
            Map#{<<"specific_problem">> => <<"unexpected free text">>},
            Map#{<<"object_kind">> => <<"disk">>},
            Map#{<<"sequence">> => 0},
            Map#{<<"last_changed">> => -1}
        ]
    ).

gap_round_trip_test() ->
    {ok, Json} = opendsc_alarm_history_codec:encode_gap(5, 10),
    ?assertEqual({gap, 5, 10}, opendsc_alarm_history_codec:decode(Json)),
    ?assertEqual({error, invalid_record}, opendsc_alarm_history_codec:encode_gap(0, 1)),
    ?assertEqual({error, invalid_record}, opendsc_alarm_history_codec:encode_gap(10, 5)),
    ?assertEqual(
        {error, invalid_record},
        opendsc_alarm_history_codec:encode_gap(1, 16#10000000000000000)
    ).

checkpoint_round_trip_test() ->
    {ok, Json} = opendsc_alarm_history_codec:encode_checkpoint(42),
    ?assertEqual({checkpoint, 42}, opendsc_alarm_history_codec:decode(Json)),
    ?assertEqual({error, invalid_record}, opendsc_alarm_history_codec:encode_checkpoint(0)),
    ?assertEqual(
        {error, invalid_record},
        opendsc_alarm_history_codec:encode_checkpoint(16#10000000000000000)
    ).

versioned_transition_id_round_trip_test() ->
    Record = #{
        transition => raised,
        transition_id => <<123:128>>,
        alarm => #{
            key => {peer_down, {peer, <<"peer-1">>}},
            severity => major,
            event_type => communicationsAlarm,
            probable_cause => peer_unavailable,
            specific_problem => <<"Peer down">>,
            details => #{},
            first_raised => 1,
            last_changed => 1,
            cleared_at => undefined
        }
    },
    {ok, Bytes} = opendsc_alarm_history_codec:encode(1, Record),
    Map = json:decode(Bytes),
    ?assertEqual(2, maps:get(<<"record_version">>, Map)),
    ?assertEqual(<<"0000000000000000000000000000007b">>, maps:get(<<"transition_id">>, Map)),
    ?assertEqual({ok, 1, Record}, opendsc_alarm_history_codec:decode(Bytes)),
    lists:foreach(
        fun(Invalid) ->
            ?assertEqual(
                {error, invalid_record},
                opendsc_alarm_history_codec:decode(iolist_to_binary(json:encode(Invalid)))
            )
        end,
        [
            Map#{<<"record_version">> => 3},
            Map#{<<"transition_id">> => <<"123">>},
            Map#{<<"transition_id">> => <<"zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz">>},
            Map#{<<"operator">> => <<"private">>},
            Map#{<<"acknowledged">> => true}
        ]
    ).

all_alarm_types_and_accepted_reasons_round_trip_test() ->
    Types = [
        {peer_down, {peer, <<"peer-1">>}},
        {realm_unreachable, {realm, <<"example.net">>}},
        {capabilities_exchange_failed, {peer, <<"peer-1">>}},
        {duplicate_peer_connection, {peer, <<"peer-1">>}},
        {memory_high, {node, <<"history@node">>}},
        {disk_almost_full, {disk, <<"/data">>}},
        {sctp_path_down, {peer, <<"peer-1">>}},
        {sctp_parameters_inconsistent, {peer, <<"peer-1">>}},
        {configuration_persistence_failed, {node, <<"history@node">>}},
        {configuration_last_known_good, {node, <<"history@node">>}}
    ],
    Details = [
        #{},
        #{reason => watchdog_timeout},
        #{reason => connection_closed},
        #{reason => capabilities_timeout},
        #{reason => capabilities_rejected},
        #{reason => no_common_application},
        #{reason => duplicate_connection},
        #{reason => resource_high},
        #{reason => sctp_path_down},
        #{reason => sctp_parameters_inconsistent},
        #{reason => persistence_failed},
        #{reason => primary_unusable}
    ],
    lists:foreach(
        fun({Type, Object}) ->
            {ok, Definition} = opendsc_alarm_defs:lookup(Type),
            lists:foreach(
                fun(AlarmDetails) ->
                    Record = #{
                        transition => raised,
                        alarm => #{
                            key => {Type, Object},
                            severity => maps:get(severity, Definition),
                            event_type => maps:get(event_type, Definition),
                            probable_cause => maps:get(probable_cause, Definition),
                            specific_problem => maps:get(specific_problem, Definition),
                            details => AlarmDetails,
                            first_raised => 1,
                            last_changed => 1,
                            cleared_at => undefined
                        }
                    },
                    {ok, Encoded} = opendsc_alarm_history_codec:encode(1, Record),
                    ?assertEqual({ok, 1, Record}, opendsc_alarm_history_codec:decode(Encoded))
                end,
                Details
            )
        end,
        Types
    ).

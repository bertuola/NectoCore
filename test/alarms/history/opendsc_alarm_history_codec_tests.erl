-module(opendsc_alarm_history_codec_tests).
-include_lib("eunit/include/eunit.hrl").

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

-module(opendsc_alarm_history_record_tests).
-include_lib("eunit/include/eunit.hrl").

durable_projection_omits_acknowledgement_metadata_test() ->
    Record = #{
        transition => acknowledged,
        alarm => #{
            key => {peer_down, {peer, <<"peer-1">>}},
            severity => major,
            event_type => communicationsAlarm,
            probable_cause => peer_unavailable,
            specific_problem => <<"Peer down">>,
            details => #{reason => watchdog_timeout},
            first_raised => 100,
            last_changed => 200,
            cleared_at => undefined,
            acknowledged => true,
            operator => <<"private-operator">>,
            unexpected_private_data => <<"must-not-be-persisted">>
        }
    },
    {ok, Durable} = opendsc_alarm_history_record:project(Record),
    #{transition := acknowledged, alarm := Alarm} = Durable,
    ?assertEqual({peer_down, {peer, <<"peer-1">>}}, maps:get(key, Alarm)),
    ?assertEqual(#{reason => watchdog_timeout}, maps:get(details, Alarm)),
    ?assertNot(maps:is_key(operator, Alarm)),
    ?assertNot(maps:is_key(acknowledged, Alarm)),
    ?assertNot(maps:is_key(unexpected_private_data, Alarm)),
    Serialized = term_to_binary(Durable),
    ?assertEqual(nomatch, binary:match(Serialized, <<"private-operator">>)),
    ?assertEqual(nomatch, binary:match(Serialized, <<"must-not-be-persisted">>)).

invalid_records_are_rejected_test() ->
    Alarm = #{
        key => {memory_high, {node, node()}},
        severity => major,
        event_type => environmentalAlarm,
        probable_cause => memory_high,
        specific_problem => <<"Memory high">>,
        details => #{},
        first_raised => 100,
        last_changed => 200,
        cleared_at => undefined
    },
    lists:foreach(
        fun(Record) ->
            ?assertEqual({error, invalid_record}, opendsc_alarm_history_record:project(Record))
        end,
        [
            #{transition => unknown, alarm => Alarm},
            #{transition => raised, alarm => Alarm#{event_type => communicationsAlarm}},
            #{transition => raised, alarm => Alarm#{details => #{reason => <<"raw-data">>}}},
            #{transition => raised, alarm => Alarm#{key => {memory_high, {peer, <<"bad">>}}}},
            #{transition => raised, alarm => Alarm#{last_changed => -1}},
            #{transition => raised, alarm => maps:remove(severity, Alarm)},
            invalid
        ]
    ).

live_node_is_projected_to_binary_without_substitution_test() ->
    Alarm = #{
        key => {memory_high, {node, node()}},
        severity => major,
        event_type => environmentalAlarm,
        probable_cause => memory_high,
        specific_problem => <<"Memory high">>,
        details => #{},
        first_raised => 100,
        last_changed => 200,
        cleared_at => undefined
    },
    {ok, #{alarm := #{key := {memory_high, {node, Name}}}}} =
        opendsc_alarm_history_record:project(#{transition => raised, alarm => Alarm}),
    ?assertEqual(atom_to_binary(node(), utf8), Name).

transition_id_survives_private_projection_test() ->
    Alarm = #{
        key => {memory_high, {node, node()}},
        severity => major,
        event_type => environmentalAlarm,
        probable_cause => memory_high,
        specific_problem => <<"Memory high">>,
        details => #{},
        first_raised => 100,
        last_changed => 200,
        cleared_at => undefined,
        acknowledged => true,
        operator => <<"private">>
    },
    Id = <<1:128>>,
    {ok, Durable} = opendsc_alarm_history_record:project(
        #{transition => raised, transition_id => Id, alarm => Alarm}
    ),
    ?assertEqual(Id, maps:get(transition_id, Durable)),
    ?assertNot(maps:is_key(operator, maps:get(alarm, Durable))),
    ?assertNot(maps:is_key(acknowledged, maps:get(alarm, Durable))),
    ?assertEqual(
        {error, invalid_record},
        opendsc_alarm_history_record:project(
            #{transition => raised, transition_id => <<1>>, alarm => Alarm}
        )
    ).

replay_id_preserves_new_id_and_derives_legacy_id_test() ->
    Incarnation = <<7:128>>,
    Id = <<1:128>>,
    ?assertEqual(
        Id, opendsc_alarm_history_record:replay_id(Incarnation, 1, #{transition_id => Id})
    ),
    Legacy = opendsc_alarm_history_record:replay_id(Incarnation, 1, #{}),
    ?assertEqual(16, byte_size(Legacy)),
    ?assertEqual(Legacy, opendsc_alarm_history_record:replay_id(Incarnation, 1, #{})),
    ?assertNotEqual(Legacy, opendsc_alarm_history_record:replay_id(Incarnation, 2, #{})),
    ?assertNotEqual(Legacy, opendsc_alarm_history_record:replay_id(<<8:128>>, 1, #{})).

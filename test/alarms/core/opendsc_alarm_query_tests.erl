-module(opendsc_alarm_query_tests).
-include_lib("eunit/include/eunit.hrl").

filter_validation_test() ->
    ?assert(necto_alarm_query:valid_filters(#{})),
    ?assert(
        necto_alarm_query:valid_filters(#{
            type => peer_down,
            object => {peer, <<"peer-1">>},
            severity => major,
            event_type => communicationsAlarm,
            transition => acknowledged
        })
    ),
    ?assert(necto_alarm_query:valid_filters(#{object => {realm, <<"example.net">>}})),
    ?assert(necto_alarm_query:valid_filters(#{object => {node, 'old@node'}})),
    ?assert(necto_alarm_query:valid_filters(#{object => {node, <<"old@node">>}})),
    lists:foreach(
        fun(Filters) -> ?assertNot(necto_alarm_query:valid_filters(Filters)) end,
        [
            not_a_map,
            #{unknown => value},
            #{type => unknown},
            #{severity => unknown},
            #{event_type => unknown},
            #{transition => unknown},
            #{object => {peer, <<>>}},
            #{object => {disk, <<255>>}},
            #{object => {node, <<>>}},
            #{object => {node, <<255>>}},
            #{object => {unknown, <<"value">>}}
        ]
    ).

node_filter_preserves_historical_name_test() ->
    Record = #{
        transition => raised,
        alarm => #{
            key => {memory_high, {node, <<"old@node">>}},
            severity => major,
            event_type => environmentalAlarm,
            last_changed => 200
        }
    },
    ?assert(necto_alarm_query:matches(Record, 0, 1000, #{object => {node, 'old@node'}})),
    ?assert(necto_alarm_query:matches(Record, 0, 1000, #{object => {node, <<"old@node">>}})),
    ?assertNot(necto_alarm_query:matches(Record, 0, 1000, #{object => {node, 'new@node'}})).

exact_filters_and_half_open_range_test() ->
    Record = #{
        transition => acknowledged,
        alarm => #{
            key => {peer_down, {peer, <<"peer-1">>}},
            severity => major,
            event_type => communicationsAlarm,
            last_changed => 200
        }
    },
    Filters = #{
        type => peer_down,
        object => {peer, <<"peer-1">>},
        severity => major,
        event_type => communicationsAlarm,
        transition => acknowledged
    },
    ?assert(necto_alarm_query:matches(Record, 200, 201, Filters)),
    ?assertNot(necto_alarm_query:matches(Record, 199, 200, Filters)),
    ?assertNot(necto_alarm_query:matches(Record, 201, 202, Filters)),
    lists:foreach(
        fun(Other) ->
            ?assertNot(necto_alarm_query:matches(Record, 0, 1000, maps:merge(Filters, Other)))
        end,
        [
            #{type => realm_unreachable},
            #{object => {peer, <<"peer-2">>}},
            #{severity => critical},
            #{event_type => environmentalAlarm},
            #{transition => cleared}
        ]
    ).

-module(opendsc_alarm_history_pending_tests).
-include_lib("eunit/include/eunit.hrl").

oldest_entries_are_evicted_and_reported_test() ->
    {ok, Empty} = opendsc_alarm_history_pending:new(2),
    {ok, One, none} = opendsc_alarm_history_pending:push(Empty, one),
    {ok, Two, none} = opendsc_alarm_history_pending:push(One, two),
    {ok, Three, dropped} = opendsc_alarm_history_pending:push(Two, three),
    {ok, Four, dropped} = opendsc_alarm_history_pending:push(Three, four),
    {{gap, 2}, A} = opendsc_alarm_history_pending:take(Four),
    {{record, three}, B} = opendsc_alarm_history_pending:take(A),
    {{record, four}, C} = opendsc_alarm_history_pending:take(B),
    ?assertEqual(empty, opendsc_alarm_history_pending:take(C)).

eviction_exposes_record_for_transition_logging_test() ->
    {ok, Empty} = opendsc_alarm_history_pending:new(1),
    {ok, One, none} = opendsc_alarm_history_pending:push_with_evicted(Empty, first),
    {ok, Two, {dropped, first}} =
        opendsc_alarm_history_pending:push_with_evicted(One, second),
    {{gap, 1}, A} = opendsc_alarm_history_pending:take(Two),
    {{record, second}, B} = opendsc_alarm_history_pending:take(A),
    ?assertEqual(empty, opendsc_alarm_history_pending:take(B)).

pending_gap_precedes_newer_drops_test() ->
    {ok, Empty} = opendsc_alarm_history_pending:new(1),
    {ok, One, none} = opendsc_alarm_history_pending:push(Empty, one),
    {ok, Two, dropped} = opendsc_alarm_history_pending:push(One, two),
    {{gap, 1}, A} = opendsc_alarm_history_pending:take(Two),
    {ok, Three, dropped} = opendsc_alarm_history_pending:push(A, three),
    {{gap, 1}, B} = opendsc_alarm_history_pending:take(Three),
    {{record, three}, C} = opendsc_alarm_history_pending:take(B),
    ?assertEqual(empty, opendsc_alarm_history_pending:take(C)).

invalid_limits_are_rejected_test() ->
    lists:foreach(
        fun(Limit) ->
            ?assertEqual({error, invalid_limit}, opendsc_alarm_history_pending:new(Limit))
        end,
        [0, -1, 100001, infinity]
    ).

sequence_exhaustion_is_explicit_test() ->
    {ok, Empty} = opendsc_alarm_history_pending:new(1),
    {ok, Full, none} = opendsc_alarm_history_pending:push(Empty, one),
    Exhausted = Full#{lost => 16#FFFFFFFFFFFFFFFF},
    ?assertEqual(
        {error, sequence_exhausted},
        opendsc_alarm_history_pending:push(Exhausted, two)
    ),
    {{gap, 16#FFFFFFFFFFFFFFFF}, A} = opendsc_alarm_history_pending:take(Exhausted),
    {{record, one}, B} = opendsc_alarm_history_pending:take(A),
    ?assertEqual(empty, opendsc_alarm_history_pending:take(B)).

pending_operations_assign_contiguous_sequences_test() ->
    ?assertEqual(
        {ok, 1, {append, first}},
        opendsc_alarm_history_pending:assign(undefined, {record, first})
    ),
    ?assertEqual(
        {ok, 4, {gap, 2, 4}},
        opendsc_alarm_history_pending:assign(1, {gap, 3})
    ),
    ?assertEqual(
        {ok, 5, {append, next}},
        opendsc_alarm_history_pending:assign(4, {record, next})
    ).

pending_assignment_rejects_sequence_overflow_test() ->
    Max = 16#FFFFFFFFFFFFFFFF,
    ?assertEqual(
        {ok, Max, {gap, Max - 1, Max}},
        opendsc_alarm_history_pending:assign(Max - 2, {gap, 2})
    ),
    ?assertEqual(
        {error, sequence_exhausted},
        opendsc_alarm_history_pending:assign(Max - 1, {gap, 2})
    ),
    ?assertEqual(
        {error, sequence_exhausted},
        opendsc_alarm_history_pending:assign(Max, {record, last})
    ),
    ?assertEqual(
        {error, invalid_pending_operation},
        opendsc_alarm_history_pending:assign(undefined, {gap, 0})
    ).

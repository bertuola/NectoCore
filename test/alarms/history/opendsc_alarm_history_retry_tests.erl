-module(opendsc_alarm_history_retry_tests).
-include_lib("eunit/include/eunit.hrl").

uncertain_transition_is_reconciled_before_later_gap_test() ->
    {ok, S0} = necto_alarm_history_retry:new(1, undefined),
    {ok, S1, none} = necto_alarm_history_retry:enqueue(S0, first),
    {{append, first}, S2} = necto_alarm_history_retry:next(S1),
    ?assertEqual(busy, necto_alarm_history_retry:next(S2)),
    {ok, S3, none} = necto_alarm_history_retry:enqueue(S2, second),
    {ok, S4, {dropped, second}} = necto_alarm_history_retry:enqueue(S3, third),
    S5 = necto_alarm_history_retry:uncertain(S4),
    {{reconcile_append, 1, first}, S6} = necto_alarm_history_retry:next(S5),
    ?assertEqual(busy, necto_alarm_history_retry:next(S6)),
    {ok, S7} = necto_alarm_history_retry:resolve(S6, {ok, already_durable}),
    {{gap, 2, 2}, S8} = necto_alarm_history_retry:next(S7),
    {ok, S9} = necto_alarm_history_retry:resolve(S8, ok),
    {{append, third}, S10} = necto_alarm_history_retry:next(S9),
    {ok, S11} = necto_alarm_history_retry:resolve(S10, {ok, 3}),
    ?assertEqual(empty, necto_alarm_history_retry:next(S11)).

unwritten_operation_is_retried_with_same_sequence_test() ->
    {ok, S0} = necto_alarm_history_retry:new(2, 12),
    {ok, S1, none} = necto_alarm_history_retry:enqueue(S0, first),
    {{append, first}, S2} = necto_alarm_history_retry:next(S1),
    S3 = necto_alarm_history_retry:uncertain(S2),
    {{reconcile_append, 13, first}, S4} = necto_alarm_history_retry:next(S3),
    {ok, S5} = necto_alarm_history_retry:resolve(S4, {ok, not_written}),
    {{append, first}, S6} = necto_alarm_history_retry:next(S5),
    ?assertEqual({error, unexpected_result}, necto_alarm_history_retry:resolve(S6, {ok, 14})),
    {ok, S7} = necto_alarm_history_retry:resolve(S6, {ok, 13}),
    ?assertEqual(empty, necto_alarm_history_retry:next(S7)).

uncertain_gap_is_reconciled_test() ->
    {ok, S0} = necto_alarm_history_retry:new(1, 7),
    {ok, S1, none} = necto_alarm_history_retry:enqueue(S0, discarded),
    {ok, S2, {dropped, discarded}} = necto_alarm_history_retry:enqueue(S1, retained),
    {{gap, 8, 8}, S3} = necto_alarm_history_retry:next(S2),
    S4 = necto_alarm_history_retry:uncertain(S3),
    {{reconcile_gap, 8, 8}, S5} = necto_alarm_history_retry:next(S4),
    {ok, S6} = necto_alarm_history_retry:resolve(S5, {ok, not_written}),
    {{gap, 8, 8}, S7} = necto_alarm_history_retry:next(S6),
    {ok, S8} = necto_alarm_history_retry:resolve(S7, ok),
    {{append, retained}, _} = necto_alarm_history_retry:next(S8).

sequence_exhaustion_preserves_waiting_record_test() ->
    Max = 16#FFFFFFFFFFFFFFFF,
    {ok, S0} = necto_alarm_history_retry:new(1, Max),
    {ok, S1, none} = necto_alarm_history_retry:enqueue(S0, retained),
    ?assertEqual({error, sequence_exhausted}, necto_alarm_history_retry:next(S1)),
    ?assertEqual({error, sequence_exhausted}, necto_alarm_history_retry:next(S1)).

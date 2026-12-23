-module(opendsc_doic_local_tests).
-include_lib("eunit/include/eunit.hrl").

refresh_and_staggered_withdrawal_test() ->
    Active = {active, 25, 30},
    Inactive = {inactive, 25},
    ?assertEqual(reserve, necto_diameter_doic_local:plan(undefined, Active, 0)),
    {ok, First, R1} = necto_diameter_doic_local:emit(undefined, Active, 0, {reserved, 0}),
    ?assertMatch(#{sequence := 0, reduction := 25, validity := 30}, R1),
    ?assertEqual(reuse, necto_diameter_doic_local:plan(First, Active, 14999)),
    {ok, LaterPeer, R1} = necto_diameter_doic_local:emit(First, Active, 14999, reuse),
    ?assertEqual(reserve, necto_diameter_doic_local:plan(LaterPeer, Active, 15000)),
    ?assertEqual(
        {error, sequence_not_newer},
        necto_diameter_doic_local:emit(LaterPeer, Active, 15000, {reserved, 0})
    ),
    {ok, Refreshed, R2} = necto_diameter_doic_local:emit(LaterPeer, Active, 15000, {reserved, 1}),
    ?assertMatch(#{sequence := 1, validity := 30}, R2),
    {ok, LastPeer, R2} = necto_diameter_doic_local:emit(Refreshed, Active, 29000, reuse),
    ?assertEqual(reserve, necto_diameter_doic_local:plan(LastPeer, Inactive, 30000)),
    {ok, Withdrawn, W} = necto_diameter_doic_local:emit(LastPeer, Inactive, 30000, {reserved, 2}),
    ?assertMatch(#{sequence := 2, validity := 0}, W),
    ?assertEqual(reuse, necto_diameter_doic_local:plan(Withdrawn, Inactive, 58999)),
    ?assertEqual(suppress, necto_diameter_doic_local:plan(Withdrawn, Inactive, 59000)),
    ?assertEqual(reserve, necto_diameter_doic_local:plan(Withdrawn, Active, 35000)).

restart_reconstructs_only_bounded_withdrawals_test() ->
    Inactive = {inactive, 25},
    {ok, Reconstructed} = necto_diameter_doic_local:reconstruct(40, 1000),
    ?assertEqual(reserve, necto_diameter_doic_local:plan(Reconstructed, Inactive, 1000)),
    ?assertEqual(
        {error, sequence_not_newer},
        necto_diameter_doic_local:emit(Reconstructed, Inactive, 1000, {reserved, 40})
    ),
    {ok, Withdrawn, Report} = necto_diameter_doic_local:emit(
        Reconstructed, Inactive, 1000, {reserved, 41}
    ),
    ?assertMatch(#{sequence := 41, validity := 0}, Report),
    ?assertEqual(reuse, necto_diameter_doic_local:plan(Withdrawn, Inactive, 86400999)),
    ?assertEqual(suppress, necto_diameter_doic_local:plan(Withdrawn, Inactive, 86401000)),
    {ok, Restarted} = necto_diameter_doic_local:reconstruct(41, 5000),
    ?assertEqual(reserve, necto_diameter_doic_local:plan(Restarted, Inactive, 86401000)).

new_pressure_supersedes_withdrawal_test() ->
    Active = {active, 25, 30},
    {ok, First, _} = necto_diameter_doic_local:emit(undefined, Active, 0, {reserved, 0}),
    {ok, Withdrawn, _} = necto_diameter_doic_local:emit(First, {inactive, 25}, 1000, {reserved, 1}),
    ?assertEqual(reserve, necto_diameter_doic_local:plan(Withdrawn, Active, 2000)),
    {ok, Reactivated, Report} = necto_diameter_doic_local:emit(
        Withdrawn, Active, 2000, {reserved, 2}
    ),
    ?assertMatch(#{sequence := 2, validity := 30}, Report),
    ?assertEqual(reserve, necto_diameter_doic_local:plan(Reactivated, {active, 30, 30}, 2001)),
    ?assertEqual(reserve, necto_diameter_doic_local:plan(Reactivated, {active, 25, 60}, 2001)),
    ?assertEqual({error, invalid_input}, necto_diameter_doic_local:plan(Reactivated, Active, 1999)).

shorter_update_keeps_previous_advertised_expiry_test() ->
    {ok, First, _} = necto_diameter_doic_local:emit(
        undefined, {active, 25, 60}, 0, {reserved, 0}
    ),
    {ok, Shorter, _} = necto_diameter_doic_local:emit(
        First, {active, 25, 1}, 1000, {reserved, 1}
    ),
    {ok, Withdrawn, _} = necto_diameter_doic_local:emit(
        Shorter, {inactive, 25}, 2000, {reserved, 2}
    ),
    ?assertEqual(reuse, necto_diameter_doic_local:plan(Withdrawn, {inactive, 25}, 59999)),
    ?assertEqual(suppress, necto_diameter_doic_local:plan(Withdrawn, {inactive, 25}, 60000)).

commit_failure_never_changes_report_test() ->
    Active = {active, 25, 30},
    {ok, State, _} = necto_diameter_doic_local:emit(undefined, Active, 0, {reserved, 1}),
    ?assertEqual(reserve, necto_diameter_doic_local:plan(State, Active, 15000)),
    ?assertEqual(
        {error, reservation_required}, necto_diameter_doic_local:emit(State, Active, 15000, reuse)
    ),
    ?assertEqual(reserve, necto_diameter_doic_local:plan(State, Active, 15000)),
    ?assertEqual(
        {error, invalid_transition},
        necto_diameter_doic_local:emit(State, {inactive, 25}, 30000, {reserved, 2})
    ).

exhausted_sequence_cannot_be_reused_for_update_test() ->
    Max = 16#FFFFFFFFFFFFFFFF,
    {ok, Reconstructed} = necto_diameter_doic_local:reconstruct(Max, 0),
    ?assertEqual(reserve, necto_diameter_doic_local:plan(Reconstructed, {inactive, 25}, 1)),
    ?assertEqual(
        {error, sequence_not_newer},
        necto_diameter_doic_local:emit(Reconstructed, {inactive, 25}, 1, {reserved, Max})
    ),
    ?assertEqual(
        {error, invalid_sequence},
        necto_diameter_doic_local:emit(Reconstructed, {inactive, 25}, 1, {reserved, Max + 1})
    ).

invalid_report_state_is_rejected_test() ->
    ?assertEqual({error, invalid_input}, necto_diameter_doic_local:plan(undefined, {active, 0, 30}, 0)),
    ?assertEqual(
        {error, invalid_input}, necto_diameter_doic_local:plan(undefined, {active, 25, 86401}, 0)
    ),
    ?assertEqual({error, invalid_input}, necto_diameter_doic_local:plan(#{}, {inactive, 25}, 0)),
    ?assertEqual({error, invalid_input}, necto_diameter_doic_local:reconstruct(-1, 0)).

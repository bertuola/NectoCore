-module(opendsc_backend_health_tests).
-include_lib("eunit/include/eunit.hrl").

raises_at_five_failures_in_a_rolling_minute_test() ->
    Times = [5000, 4000, 3000, 2000, 1000],
    ?assertEqual(
        {raise, Times},
        opendsc_backend_health:test_transition(Times, false, 5000)
    ).

clears_below_two_failures_in_a_rolling_minute_test() ->
    ?assertEqual(
        {clear, [40000]},
        opendsc_backend_health:test_transition([40000], true, 50000)
    ),
    ?assertEqual(
        {none, [40000, 30000]},
        opendsc_backend_health:test_transition([40000, 30000], true, 50000)
    ).

expires_old_failures_and_supports_repeated_crossings_test() ->
    ?assertEqual(
        {none, [100001]},
        opendsc_backend_health:test_transition([40000, 30000, 20000, 10000, 100001], false, 100001)
    ),
    ?assertEqual(
        {clear, []},
        opendsc_backend_health:test_transition([1000], true, 61000)
    ),
    ?assertEqual(
        {raise, [5000, 4000, 3000, 2000, 1000]},
        opendsc_backend_health:test_transition([5000, 4000, 3000, 2000, 1000], false, 5000)
    ).

configured_backend_thresholds_test() ->
    Thresholds = #{
        alarm_raise_count => 3,
        alarm_clear_count => 1,
        alarm_window_ms => 1000
    },
    ?assertEqual(
        {raise, [900, 600, 300]},
        opendsc_backend_health:test_transition([900, 600, 300], false, 900, Thresholds)
    ),
    ?assertEqual(
        {none, [900, 600, 300]},
        opendsc_backend_health:test_transition([900, 600, 300], false, 900, Thresholds#{alarm_raise_count := 4})
    ),
    ?assertEqual(
        {none, [501]},
        opendsc_backend_health:test_transition([501], true, 1500, Thresholds)
    ),
    ?assertEqual(
        {clear, []},
        opendsc_backend_health:test_transition([499], true, 1500, Thresholds)
    ).

-module(opendsc_pseudonym_health_tests).
-include_lib("eunit/include/eunit.hrl").

rolling_defaults_test() ->
    with_health_server(fun() ->
        Partner = <<"partner-defaults">>,
        _ = necto_pseudonym_health:reset(Partner),
        lists:foreach(
            fun(_) ->
                necto_pseudonym_health:observe(Partner, <<"malformed_pseudonym">>)
            end,
            lists:seq(1, 5)
        ),
        #{failure_count := 5} =
            necto_pseudonym_health:status(Partner, 60000),
        ok = necto_pseudonym_health:reset(Partner),
        #{failure_count := 0} =
            necto_pseudonym_health:status(Partner, 60000)
    end).

configured_threshold_test() ->
    with_health_server(fun() ->
        Partner = <<"partner-configured">>,
        ok = necto_pseudonym_health:reset(Partner),
        normal = necto_pseudonym_health:observe(
            Partner,
            <<"unknown_pseudonym">>,
            3,
            1,
            60000
        ),
        normal = necto_pseudonym_health:observe(
            Partner,
            <<"unknown_pseudonym">>,
            3,
            1,
            60000
        )
    end).

concurrent_updates_are_serialized_test() ->
    with_health_server(fun() ->
        Partner = <<"partner-concurrent">>,
        ok = necto_pseudonym_health:reset(Partner),
        Parent = self(),
        Count = 32,
        [
            spawn(fun() ->
                Parent ! {observed,
                          necto_pseudonym_health:observe(
                              Partner, <<"unknown_pseudonym">>, 100, 1, 60000
                          )}
            end)
         || _ <- lists:seq(1, Count)
        ],
        [
            receive
                {observed, normal} -> ok
            after 1000 ->
                erlang:error(pseudonym_health_observation_timeout)
            end
         || _ <- lists:seq(1, Count)
        ],
        #{failure_count := Count} = necto_pseudonym_health:status(Partner, 60000)
    end).

versioned_health_state_converts_legacy_state_test() ->
    ?assertEqual(
        {ok, #{
            version => 2,
            failures => #{},
            raised => #{},
            policies => #{},
            timers => #{}
        }},
        necto_pseudonym_health:code_change(old, #{}, undefined)
    ),
    ?assertEqual(
        {ok, #{
            version => 2,
            failures => #{},
            raised => #{},
            policies => #{},
            timers => #{}
        }},
        necto_pseudonym_health:code_change(
            old, #{version => 1, failures => #{}}, undefined
        )
    ).

with_health_server(Fun) ->
    case whereis(necto_pseudonym_health) of
        undefined ->
            {ok, Pid} = necto_pseudonym_health:start_link(),
            try Fun()
            after ok = gen_server:stop(Pid) end;
        _Pid ->
            Fun()
    end.

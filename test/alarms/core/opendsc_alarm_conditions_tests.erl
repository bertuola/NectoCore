-module(opendsc_alarm_conditions_tests).
-include_lib("eunit/include/eunit.hrl").

grace_and_stable_recovery_test() ->
    S0 = state(100, 30, 20, 50),
    {S1, []} = opendsc_alarm_conditions:advance(99, S0),
    {S2, Raised} = opendsc_alarm_conditions:advance(100, S1),
    ?assertEqual(
        [
            {raise, peer_down, {peer, <<"peer">>}, major},
            {raise, realm_unreachable, {realm, <<"realm">>}, critical}
        ],
        lists:sort(Raised)
    ),
    {S3, []} = opendsc_alarm_conditions:observe({peer, <<"peer">>}, up, 101, S2),
    {S4, []} = opendsc_alarm_conditions:advance(120, S3),
    {_, Cleared} = opendsc_alarm_conditions:advance(121, S4),
    ?assertEqual(
        [
            {clear, peer_down, {peer, <<"peer">>}},
            {clear, realm_unreachable, {realm, <<"realm">>}}
        ],
        lists:sort(Cleared)
    ).

flapping_invalidates_deadlines_test() ->
    S0 = state(0, 30, 20, 50),
    {S1, []} = opendsc_alarm_conditions:observe({peer, <<"peer">>}, up, 10, S0),
    {S2, []} = opendsc_alarm_conditions:observe({peer, <<"peer">>}, down, 20, S1),
    {S3, []} = opendsc_alarm_conditions:advance(30, S2),
    {S4, Raised} = opendsc_alarm_conditions:advance(50, S3),
    ?assertEqual(2, length(Raised)),
    {S5, []} = opendsc_alarm_conditions:observe({peer, <<"peer">>}, up, 51, S4),
    {S6, []} = opendsc_alarm_conditions:observe({peer, <<"peer">>}, down, 60, S5),
    {S7, []} = opendsc_alarm_conditions:advance(71, S6),
    {S8, []} = opendsc_alarm_conditions:observe({peer, <<"peer">>}, up, 72, S7),
    {_, Cleared} = opendsc_alarm_conditions:advance(92, S8),
    ?assertEqual(2, length(Cleared)).

duplicate_quiet_and_grace_test() ->
    S0 = state(100, 1000, 20, 50),
    {S1, []} = opendsc_alarm_conditions:observe({peer, <<"peer">>}, duplicate, 60, S0),
    {S2, []} = opendsc_alarm_conditions:observe({peer, <<"peer">>}, duplicate, 90, S1),
    {S3, [Raise]} = opendsc_alarm_conditions:advance(100, S2),
    ?assertEqual({raise, duplicate_peer_connection, {peer, <<"peer">>}, minor}, Raise),
    {S4, []} = opendsc_alarm_conditions:observe({peer, <<"peer">>}, duplicate, 130, S3),
    {S5, []} = opendsc_alarm_conditions:advance(140, S4),
    {_, [Clear]} = opendsc_alarm_conditions:advance(180, S5),
    ?assertEqual({clear, duplicate_peer_connection, {peer, <<"peer">>}}, Clear).

capabilities_grace_and_validation_test() ->
    S0 = state(100, 1000, 20, 50),
    ?assertEqual(
        {error, invalid_observation},
        opendsc_alarm_conditions:observe({peer, <<"unknown">>}, duplicate, 5, S0)
    ),
    {S1, []} = opendsc_alarm_conditions:observe({peer, <<"peer">>}, capabilities_failed, 10, S0),
    {S2, []} = opendsc_alarm_conditions:observe({peer, <<"peer">>}, capabilities_ok, 20, S1),
    {S3, []} = opendsc_alarm_conditions:advance(100, S2),
    {S4, [Raise]} = opendsc_alarm_conditions:observe(
        {peer, <<"peer">>}, capabilities_failed, 101, S3
    ),
    ?assertEqual({raise, capabilities_exchange_failed, {peer, <<"peer">>}, major}, Raise),
    {_, [Clear]} = opendsc_alarm_conditions:observe(
        {peer, <<"peer">>}, capabilities_ok, 102, S4
    ),
    ?assertEqual({clear, capabilities_exchange_failed, {peer, <<"peer">>}}, Clear).

deadlines_and_zero_debounce_test() ->
    S0 = state(0, 0, 0, 50),
    ?assertEqual(0, opendsc_alarm_conditions:next_deadline(S0)),
    {S1, Raised} = opendsc_alarm_conditions:advance(0, S0),
    ?assertEqual(2, length(Raised)),
    ?assertEqual(infinity, opendsc_alarm_conditions:next_deadline(S1)),
    {S2, Cleared} = opendsc_alarm_conditions:observe({peer, <<"peer">>}, up, 1, S1),
    ?assertEqual(2, length(Cleared)),
    ?assertEqual({error, invalid_time}, opendsc_alarm_conditions:advance(0, S2)).

multiple_peers_keep_realm_available_test() ->
    Config = #{
        alarm_startup_grace_ms => 0,
        alarm_raise_debounce_ms => 10,
        alarm_clear_debounce_ms => 10,
        alarm_duplicate_quiet_ms => 50
    },
    S0 = opendsc_alarm_conditions:new(
        Config,
        [<<"a">>, <<"b">>],
        [
            #{realm => <<"realm">>, peer_id => <<"a">>},
            #{realm => <<"realm">>, peer_id => <<"b">>}
        ],
        0
    ),
    {S1, []} = opendsc_alarm_conditions:observe({peer, <<"a">>}, up, 1, S0),
    {S2, []} = opendsc_alarm_conditions:observe({peer, <<"b">>}, up, 2, S1),
    {S3, []} = opendsc_alarm_conditions:observe({peer, <<"a">>}, down, 5, S2),
    {S4, Actions} = opendsc_alarm_conditions:advance(15, S3),
    ?assertEqual([{raise, peer_down, {peer, <<"a">>}, major}], Actions),
    {S5, []} = opendsc_alarm_conditions:observe({peer, <<"b">>}, down, 16, S4),
    {_, Later} = opendsc_alarm_conditions:advance(26, S5),
    ?assertEqual(
        [
            {raise, peer_down, {peer, <<"b">>}, major},
            {raise, realm_unreachable, {realm, <<"realm">>}, critical}
        ],
        lists:sort(Later)
    ).

application_routes_keep_realm_available_test() ->
    Config = #{
        alarm_startup_grace_ms => 0,
        alarm_raise_debounce_ms => 10,
        alarm_clear_debounce_ms => 10,
        alarm_duplicate_quiet_ms => 50
    },
    Routes = [
        #{
            realm => <<"home.example.net">>,
            application_id => 16777251,
            peers => [
                #{peer_id => <<"a">>, priority => 10, weight => 2},
                #{peer_id => <<"b">>, priority => 5, weight => 1}
            ]
        },
        #{
            realm => <<"HOME.EXAMPLE.NET">>,
            application_id => 16777252,
            peers => [#{peer_id => <<"c">>, priority => 1, weight => 1}]
        }
    ],
    S0 = opendsc_alarm_conditions:new(Config, [<<"a">>, <<"b">>, <<"c">>], Routes, 0),
    {S1, []} = opendsc_alarm_conditions:observe({peer, <<"a">>}, up, 1, S0),
    {S2, []} = opendsc_alarm_conditions:observe({peer, <<"b">>}, down, 2, S1),
    {S3, PeerActions} = opendsc_alarm_conditions:advance(12, S2),
    ?assertEqual(
        [
            {raise, peer_down, {peer, <<"b">>}, major},
            {raise, peer_down, {peer, <<"c">>}, major}
        ],
        lists:sort(PeerActions)
    ),
    {S4, []} = opendsc_alarm_conditions:observe({peer, <<"a">>}, down, 13, S3),
    {_, Actions} = opendsc_alarm_conditions:advance(23, S4),
    ?assert(
        lists:member(
            {raise, realm_unreachable, {realm, <<"home.example.net">>}, critical},
            Actions
        )
    ).

reconfiguration_preserves_unaffected_debounce_test() ->
    S0 = state(0, 30, 20, 50),
    Routes = [#{realm => <<"realm">>, peer_id => <<"peer">>}],
    {S1, []} = opendsc_alarm_conditions:reconfigure(
        #{<<"peer">> => {one, true}}, Routes, 0, S0
    ),
    {S2, []} = opendsc_alarm_conditions:observe({peer, <<"peer">>}, down, 10, S1),
    {S3, []} = opendsc_alarm_conditions:reconfigure(
        #{<<"peer">> => {one, false}, <<"new">> => {two, true}},
        Routes ++ [#{realm => <<"new.realm">>, peer_id => <<"new">>}],
        20,
        S2
    ),
    {S4, []} = opendsc_alarm_conditions:advance(39, S3),
    {S5, Actions} = opendsc_alarm_conditions:advance(40, S4),
    ?assertEqual(
        [
            {raise, peer_down, {peer, <<"peer">>}, major},
            {raise, realm_unreachable, {realm, <<"realm">>}, critical}
        ],
        lists:sort(Actions)
    ),
    ?assertEqual(
        {error, invalid_time},
        opendsc_alarm_conditions:reconfigure(#{}, [], 39, S5)
    ).

reconfiguration_preserves_startup_grace_test() ->
    S0 = state(100, 30, 20, 50),
    Routes = [
        #{realm => <<"realm">>, peer_id => <<"peer">>},
        #{realm => <<"new.realm">>, peer_id => <<"new">>}
    ],
    {S1, []} = opendsc_alarm_conditions:reconfigure(
        #{<<"peer">> => {one, false}, <<"new">> => {two, false}}, Routes, 20, S0
    ),
    {S2, []} = opendsc_alarm_conditions:advance(99, S1),
    {_, Actions} = opendsc_alarm_conditions:advance(100, S2),
    ?assertEqual(
        [
            {raise, peer_down, {peer, <<"new">>}, major},
            {raise, peer_down, {peer, <<"peer">>}, major},
            {raise, realm_unreachable, {realm, <<"new.realm">>}, critical},
            {raise, realm_unreachable, {realm, <<"realm">>}, critical}
        ],
        lists:sort(Actions)
    ).

reconfiguration_retires_and_replaces_scoped_conditions_test() ->
    S0 = state(0, 0, 20, 100),
    Routes = [#{realm => <<"realm">>, peer_id => <<"peer">>}],
    {S1, Initial} = opendsc_alarm_conditions:reconfigure(
        #{<<"peer">> => {one, false}}, Routes, 0, S0
    ),
    ?assertEqual(2, length(Initial)),
    {S2, [_]} = opendsc_alarm_conditions:observe({peer, <<"peer">>}, duplicate, 1, S1),
    {S3, [_]} = opendsc_alarm_conditions:observe(
        {peer, <<"peer">>}, capabilities_failed, 2, S2
    ),
    ?assertEqual(
        [
            {raise, capabilities_exchange_failed, {peer, <<"peer">>}, major},
            {raise, duplicate_peer_connection, {peer, <<"peer">>}, minor},
            {raise, peer_down, {peer, <<"peer">>}, major},
            {raise, realm_unreachable, {realm, <<"realm">>}, critical}
        ],
        lists:sort(opendsc_alarm_conditions:raised(S3))
    ),
    {S4, Replaced} = opendsc_alarm_conditions:reconfigure(
        #{<<"peer">> => {two, true}}, Routes, 3, S3
    ),
    ?assertEqual(
        [
            {clear, capabilities_exchange_failed, {peer, <<"peer">>}},
            {clear, duplicate_peer_connection, {peer, <<"peer">>}}
        ],
        lists:sort(Replaced)
    ),
    {S5, []} = opendsc_alarm_conditions:advance(22, S4),
    {S6, Recovered} = opendsc_alarm_conditions:advance(23, S5),
    ?assertEqual(
        [
            {clear, peer_down, {peer, <<"peer">>}},
            {clear, realm_unreachable, {realm, <<"realm">>}}
        ],
        lists:sort(Recovered)
    ),
    {S7, RaisedAgain} = opendsc_alarm_conditions:observe({peer, <<"peer">>}, down, 24, S6),
    ?assertEqual(2, length(RaisedAgain)),
    {S8, [_]} = opendsc_alarm_conditions:observe({peer, <<"peer">>}, duplicate, 25, S7),
    {S9, [_]} = opendsc_alarm_conditions:observe(
        {peer, <<"peer">>}, capabilities_failed, 26, S8
    ),
    {S10, Retired} = opendsc_alarm_conditions:reconfigure(#{}, [], 27, S9),
    ?assertEqual(
        [
            {clear, capabilities_exchange_failed, {peer, <<"peer">>}},
            {clear, duplicate_peer_connection, {peer, <<"peer">>}},
            {clear, peer_down, {peer, <<"peer">>}},
            {clear, realm_unreachable, {realm, <<"realm">>}}
        ],
        lists:sort(Retired)
    ),
    ?assertEqual(infinity, opendsc_alarm_conditions:next_deadline(S10)).

state(Grace, Raise, Clear, Quiet) ->
    opendsc_alarm_conditions:new(
        #{
            alarm_startup_grace_ms => Grace,
            alarm_raise_debounce_ms => Raise,
            alarm_clear_debounce_ms => Clear,
            alarm_duplicate_quiet_ms => Quiet
        },
        [<<"peer">>],
        [#{realm => <<"realm">>, peer_id => <<"peer">>}],
        0
    ).

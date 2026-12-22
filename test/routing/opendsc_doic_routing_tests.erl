-module(opendsc_doic_routing_tests).
-include_lib("eunit/include/eunit.hrl").

loss_sampling_boundaries_test() ->
    ?assertNot(necto_diameter_doic:loss_selected(0, 0)),
    ?assert(necto_diameter_doic:loss_selected(100, 9999)),
    ?assert(necto_diameter_doic:loss_selected(25, 2499)),
    ?assertNot(necto_diameter_doic:loss_selected(25, 2500)).

expiry_recovery_ramp_test() ->
    ?assertNot(necto_diameter_doic:recovery_selected(0, 99)),
    ?assert(necto_diameter_doic:recovery_selected(0, 100)),
    ?assertNot(necto_diameter_doic:recovery_selected(15000, 5049)),
    ?assert(necto_diameter_doic:recovery_selected(15000, 5050)),
    ?assertNot(necto_diameter_doic:recovery_selected(30000, 9999)),
    ?assertNot(necto_diameter_doic:recovery_selected(60000, 9999)),
    Peer = #{active => false, recovery => #{expiry => 0, deadline => 30000}},
    ?assertEqual({ok, peer}, necto_diameter_doic:route_treatment(not_found, Peer, 0, {0, 9899})),
    ?assertEqual({ok, none}, necto_diameter_doic:route_treatment(not_found, Peer, 0, {0, 9900})),
    ?assertEqual({ok, peer}, necto_diameter_doic:route_treatment(not_found, Peer, 15000, {0, 4949})),
    ?assertEqual({ok, none}, necto_diameter_doic:route_treatment(not_found, Peer, 15000, {0, 4950})),
    ?assertEqual({ok, none}, necto_diameter_doic:route_treatment(not_found, Peer, 30000, {0, 0})).

peer_loss_accounts_for_prior_host_treatment_test() ->
    ?assert(necto_diameter_doic:peer_loss_selected(0, 25, 2499)),
    ?assertNot(necto_diameter_doic:peer_loss_selected(0, 25, 2500)),
    ?assert(necto_diameter_doic:peer_loss_selected(2000, 55, 4374)),
    ?assertNot(necto_diameter_doic:peer_loss_selected(2000, 55, 4375)),
    ?assertNot(necto_diameter_doic:peer_loss_selected(5500, 55, 0)),
    ?assertNot(necto_diameter_doic:peer_loss_selected(10000, 100, 0)),
    ?assert(necto_diameter_doic:peer_loss_selected(9900, 100, 9999)).

overlapping_loss_preserves_larger_reduction_test() ->
    rand:seed(exsplus, {26, 7683, 8581}),
    Selected = length([
        selected
     || _ <- lists:seq(1, 20000),
        HostDraw <- [rand:uniform(10000) - 1],
        PeerDraw <- [rand:uniform(10000) - 1],
        necto_diameter_doic:loss_selected(20, HostDraw) orelse
            necto_diameter_doic:peer_loss_selected(2000, 55, PeerDraw)
    ]),
    ?assert(Selected >= 10600),
    ?assert(Selected =< 11400).

host_then_peer_and_recovery_treatment_test() ->
    Host = #{active => true, reduction => 20, recovery => undefined},
    Peer = #{active => true, reduction => 55, recovery => undefined},
    ?assertEqual({ok, host}, necto_diameter_doic:route_treatment(Host, Peer, 1000, {1999, 0})),
    ?assertEqual({ok, peer}, necto_diameter_doic:route_treatment(Host, Peer, 1000, {2000, 4374})),
    ?assertEqual({ok, none}, necto_diameter_doic:route_treatment(Host, Peer, 1000, {2000, 4375})),
    Recovery = #{active => false, recovery => #{expiry => 1000, deadline => 31000}},
    ?assertEqual({ok, host}, necto_diameter_doic:route_treatment(Recovery, not_found, 1000, {100, 0})),
    ?assertEqual({ok, none}, necto_diameter_doic:route_treatment(Recovery, not_found, 16000, {5049, 0})),
    ?assertEqual({ok, host}, necto_diameter_doic:route_treatment(Recovery, not_found, 16000, {5050, 0})),
    ?assertEqual({ok, none}, necto_diameter_doic:route_treatment(Recovery, not_found, 31000, {9999, 0})),
    ?assertEqual({ok, peer}, necto_diameter_doic:route_treatment(Recovery, Peer, 31000, {0, 0})),
    ?assertEqual({ok, host}, necto_diameter_doic:route_treatment(Host, Recovery, 16000, {0, 0})),
    ?assertEqual({ok, peer}, necto_diameter_doic:route_treatment(Host, Recovery, 16000, {2000, 3687})),
    ?assertEqual({ok, none}, necto_diameter_doic:route_treatment(Host, Recovery, 16000, {2000, 3688})),
    ?assertEqual(
        {error, invalid_condition},
        necto_diameter_doic:route_treatment(Recovery, not_found, 999, {0, 0})
    ),
    ?assertEqual(
        {error, invalid_draw},
        necto_diameter_doic:route_treatment(not_found, not_found, 1000, {10000, 0})
    ),
    ?assertEqual(
        {error, invalid_condition},
        necto_diameter_doic:route_treatment(#{active => true, reduction => 101}, Peer, 1000, {0, 0})
    ).

multiple_base_conditions_are_preserved_test() ->
    Host = #{active => true, reduction => 20, recovery => undefined},
    Realm = #{active => true, reduction => 40, recovery => undefined},
    Peer = #{active => true, reduction => 55, recovery => undefined},
    Conditions = #{host => Host, realm => Realm, peer => Peer},
    ?assertEqual(
        {ok, [host, realm]},
        necto_diameter_doic:route_treatments(Conditions, 1000, {0, 0, 0})
    ),
    ?assertEqual(
        {ok, [host]},
        necto_diameter_doic:route_treatments(Conditions, 1000, {0, 4000, 0})
    ),
    ?assertEqual(
        {ok, [realm]},
        necto_diameter_doic:route_treatments(Conditions, 1000, {2000, 0, 0})
    ),
    ?assertEqual(
        {ok, [peer]},
        necto_diameter_doic:route_treatments(Conditions, 1000, {2000, 4000, 624})
    ),
    ?assertEqual(
        {ok, []},
        necto_diameter_doic:route_treatments(Conditions, 1000, {2000, 4000, 625})
    ),
    Recovery = #{active => false, recovery => #{expiry => 1000, deadline => 31000}},
    ?assertEqual(
        {ok, [host, realm]},
        necto_diameter_doic:route_treatments(
            Conditions#{host => Recovery}, 16000, {5050, 0, 0}
        )
    ),
    ?assertEqual(
        {error, invalid_condition},
        necto_diameter_doic:route_treatments(
            Conditions#{realm => #{}}, 1000, {0, 0, 0}
        )
    ).

three_scope_combined_sampling_test() ->
    rand:seed(exsplus, {7683, 8581, 26}),
    Conditions = #{
        host => #{active => true, reduction => 20, recovery => undefined},
        realm => #{active => true, reduction => 40, recovery => undefined},
        peer => #{active => true, reduction => 55, recovery => undefined}
    },
    Selected = length([
        selected
     || _ <- lists:seq(1, 20000),
        Draws <- [
            {
                rand:uniform(10000) - 1, rand:uniform(10000) - 1, rand:uniform(10000) - 1
            }
        ],
        {ok, Treatment} <- [necto_diameter_doic:route_treatments(Conditions, 0, Draws)],
        Treatment =/= []
    ]),
    ?assert(Selected >= 10600),
    ?assert(Selected =< 11400).

candidate_filter_never_selects_denied_or_abated_test() ->
    First = spawn(fun() ->
        receive
            stop -> ok
        end
    end),
    Second = spawn(fun() ->
        receive
            stop -> ok
        end
    end),
    Denied = spawn(fun() ->
        receive
            stop -> ok
        end
    end),
    try
        Host = #{active => true, reduction => 100, recovery => undefined},
        Snapshot = #{
            sampled_at => 1000,
            candidates => [
                {First, <<"first">>, {ok, #{host => Host, realm => not_found, peer => not_found}}},
                {Second, <<"second">>,
                    {ok, #{host => not_found, realm => not_found, peer => not_found}}},
                {Denied, <<"denied">>, {error, unauthorized}}
            ]
        },
        ?assertEqual(
            {ok, #{
                eligible => [{Second, <<"second">>}],
                abated => [{First, <<"first">>, [host]}],
                denied => [{Denied, <<"denied">>}]
            }},
            necto_diameter_doic:filter_candidates(Snapshot, {0, 0, 0})
        ),
        ?assertEqual(
            {error, invalid_candidate},
            necto_diameter_doic:filter_candidates(
                Snapshot#{candidates => [{First, <<"first">>, {error, unavailable}}]}, {0, 0, 0}
            )
        ),
        ?assertEqual(
            {error, invalid_draw}, necto_diameter_doic:filter_candidates(Snapshot, {0, -1, 0})
        ),
        Shared = #{host => not_found, realm => Host, peer => not_found},
        ?assertMatch(
            {ok, #{eligible := [], abated := [{_, _, [realm]}, {_, _, [realm]}]}},
            necto_diameter_doic:filter_candidates(
                Snapshot#{
                    candidates => [
                        {First, <<"first">>, {ok, Shared}}, {Second, <<"second">>, {ok, Shared}}
                    ]
                },
                {0, 0, 0}
            )
        )
    after
        exit(First, kill),
        exit(Second, kill),
        exit(Denied, kill)
    end.

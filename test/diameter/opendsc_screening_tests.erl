-module(opendsc_screening_tests).
-include_lib("eunit/include/eunit.hrl").

allowed_directions_test() ->
    Policy = opendsc_screening:compile(policy()),
    ?assertEqual(
        allow, opendsc_screening:check(inbound, <<"PARTNER.EXAMPLE">>, 16777251, 316, Policy)
    ),
    ?assertEqual(
        allow, opendsc_screening:check(outbound, <<"VISITED.EXAMPLE">>, 16777251, 316, Policy)
    ).

independent_realm_permissions_test() ->
    Policy = opendsc_screening:compile(policy()),
    ?assertEqual(
        {deny, origin_realm, {answer, 5003}},
        opendsc_screening:check(inbound, <<"visited.example">>, 16777251, 316, Policy)
    ),
    ?assertEqual(
        {deny, destination_realm, {answer, 5003}},
        opendsc_screening:check(outbound, <<"partner.example">>, 16777251, 316, Policy)
    ),
    ?assertEqual(
        {deny, origin_realm, {answer, 5003}},
        opendsc_screening:check(inbound, <<"evil.partner.example">>, 16777251, 316, Policy)
    ).

named_commands_remain_application_scoped_test() ->
    Scoped = opendsc_screening:compile((policy())#{
        applications => [16777251, 16777252],
        commands => [#{application_id => 16777251, command_code => 316}]
    }),
    lists:foreach(
        fun({Direction, Realm}) ->
            ?assertEqual(allow, opendsc_screening:check(Direction, Realm, 16777251, 316, Scoped)),
            ?assertMatch(
                {deny, command, _},
                opendsc_screening:check(Direction, Realm, 16777252, 316, Scoped)
            ),
            Legacy = opendsc_screening:compile((policy())#{
                applications => [16777251, 16777252], commands => [316]
            }),
            ?assertEqual(allow, opendsc_screening:check(Direction, Realm, 16777252, 316, Legacy))
        end,
        [{inbound, <<"partner.example">>}, {outbound, <<"visited.example">>}]
    ).

application_and_command_denial_test() ->
    Policy = opendsc_screening:compile((policy())#{on_reject => #{action => discard}}),
    lists:foreach(
        fun({Direction, Realm}) ->
            ?assertEqual(
                {deny, application, discard},
                opendsc_screening:check(Direction, Realm, 16777252, 316, Policy)
            ),
            ?assertEqual(
                {deny, command, discard},
                opendsc_screening:check(Direction, Realm, 16777251, 317, Policy)
            )
        end,
        [{inbound, <<"partner.example">>}, {outbound, <<"visited.example">>}]
    ).

missing_and_empty_policy_denies_test() ->
    ?assertEqual(
        {deny, missing_policy, {answer, 5003}},
        opendsc_screening:check(inbound, <<"partner.example">>, 16777251, 316, undefined)
    ),
    lists:foreach(
        fun(Field) ->
            Policy = opendsc_screening:compile(maps:remove(Field, policy())),
            ?assertMatch(
                {deny, _, {answer, 5003}},
                opendsc_screening:check(inbound, <<"partner.example">>, 16777251, 316, Policy)
            )
        end,
        [inbound_origin_realms, applications, commands]
    ),
    Policy = opendsc_screening:compile((policy())#{outbound_destination_realms => []}),
    ?assertMatch(
        {deny, destination_realm, {answer, 5003}},
        opendsc_screening:check(outbound, <<"visited.example">>, 16777251, 316, Policy)
    ).

spoofing_takes_precedence_test() ->
    Policy = opendsc_screening:compile((policy())#{on_reject => #{action => discard}}),
    ?assertEqual(
        {deny, origin_realm, discard},
        opendsc_screening:check(inbound, <<"other.example">>, 0, 0, Policy)
    ).

partner_permissions_are_isolated_test() ->
    First = opendsc_screening:compile(policy()),
    Second = opendsc_screening:compile((policy())#{
        id => <<"partner-b">>, inbound_origin_realms => [<<"other.example">>]
    }),
    ?assertEqual(
        allow, opendsc_screening:check(inbound, <<"partner.example">>, 16777251, 316, First)
    ),
    ?assertEqual(
        {deny, origin_realm, {answer, 5003}},
        opendsc_screening:check(inbound, <<"partner.example">>, 16777251, 316, Second)
    ).

peer_policy_index_test() ->
    First = (policy())#{peer_ids => [<<"in-a">>, <<"out-a">>]},
    Second = (policy())#{
        id => <<"partner-b">>,
        peer_ids => [<<"in-b">>],
        inbound_origin_realms => [<<"other.example">>]
    },
    {ok, Index} = opendsc_screening:compile_partners([First, Second]),
    ?assertEqual(
        allow,
        opendsc_screening:check(
            inbound, <<"partner.example">>, 16777251, 316, maps:get(<<"in-a">>, Index)
        )
    ),
    ?assertEqual(
        allow,
        opendsc_screening:check(
            outbound, <<"visited.example">>, 16777251, 316, maps:get(<<"out-a">>, Index)
        )
    ),
    ?assertEqual(
        {deny, origin_realm, {answer, 5003}},
        opendsc_screening:check(
            inbound, <<"partner.example">>, 16777251, 316, maps:get(<<"in-b">>, Index)
        )
    ),
    ?assertEqual(
        {deny, missing_policy, {answer, 5003}},
        opendsc_screening:check(
            inbound, <<"partner.example">>, 16777251, 316, maps:get(<<"missing">>, Index, undefined)
        )
    ),
    ?assertEqual({ok, #{}}, opendsc_screening:compile_partners([])),
    ?assertEqual(
        {error, duplicate_peer},
        opendsc_screening:compile_partners([First, Second#{peer_ids => [<<"in-a">>]}])
    ),
    ?assertEqual(
        {error, duplicate_partner},
        opendsc_screening:compile_partners([First, Second#{id => <<"partner-a">>}])
    ),
    ?assertEqual(
        {error, duplicate_peer},
        opendsc_screening:compile_partners([First#{peer_ids => [<<"in-a">>, <<"in-a">>]}])
    ).

invalid_ranges_are_not_accepted_test() ->
    Policy = opendsc_screening:compile(policy()),
    ?assertError(
        function_clause, opendsc_screening:check(inbound, <<"partner.example">>, -1, 316, Policy)
    ),
    ?assertError(
        function_clause,
        opendsc_screening:check(inbound, <<"partner.example">>, 16777251, 16777216, Policy)
    ),
    ?assertError(function_clause, opendsc_screening:compile((policy())#{applications => [-1]})),
    ?assertError(function_clause, opendsc_screening:compile((policy())#{commands => [16777216]})).

symmetric_partner_modes_keep_realm_scopes_test() ->
    Symmetric = (policy())#{
        outbound_destination_realms => [<<"PARTNER.EXAMPLE">>],
        applications => [],
        commands => []
    },
    Inferred = opendsc_screening:compile(Symmetric),
    Explicit = opendsc_screening:compile(Symmetric#{screening_mode => allow_all}),
    lists:foreach(
        fun(Policy) ->
            ?assertEqual(
                allow, opendsc_screening:check(inbound, <<"partner.example">>, 999, 318, Policy)
            ),
            ?assertEqual(
                allow, opendsc_screening:check(outbound, <<"PARTNER.EXAMPLE">>, 999, 318, Policy)
            ),
            ?assertMatch(
                {deny, origin_realm, _},
                opendsc_screening:check(inbound, <<"evil.partner.example">>, 999, 318, Policy)
            ),
            ?assertMatch(
                {deny, destination_realm, _},
                opendsc_screening:check(outbound, <<"other.example">>, 999, 318, Policy)
            )
        end,
        [Inferred, Explicit]
    ),
    Enforced = opendsc_screening:compile(Symmetric#{screening_mode => enforce}),
    ?assertMatch(
        {deny, application, _},
        opendsc_screening:check(inbound, <<"partner.example">>, 999, 318, Enforced)
    ),
    Asymmetric = opendsc_screening:compile((policy())#{
        screening_mode => allow_all, applications => [], commands => []
    }),
    ?assertEqual(
        allow, opendsc_screening:check(outbound, <<"visited.example">>, 999, 318, Asymmetric)
    ).

topology_default_uses_enabled_route_targets_in_either_direction_test() ->
    Peers = topology_peers(),
    Routes = [#{realm => <<"PARTNER.EXAMPLE">>, peers => [#{peer_id => <<"target">>}]}],
    lists:foreach(
        fun(Direction) ->
            [Ingress, Target] = Peers,
            {ok, Policies} = opendsc_screening:compile_partners(
                [], [Ingress, Target#{direction => Direction}], Routes, undefined
            ),
            ?assertEqual(
                allow,
                opendsc_screening:check(
                    inbound, <<"partner.example">>, 999, 318, maps:get(<<"ingress">>, Policies)
                )
            ),
            ?assertEqual(
                allow,
                opendsc_screening:check(
                    outbound, <<"partner.example">>, 999, 318, maps:get(<<"target">>, Policies)
                )
            ),
            ?assertMatch(
                {deny, destination_realm, _},
                opendsc_screening:check(
                    outbound, <<"evil.partner.example">>, 999, 318, maps:get(<<"target">>, Policies)
                )
            )
        end,
        [inbound, outbound]
    ).

indeterminate_topologies_and_unassociated_peers_deny_test() ->
    Peers = topology_peers(),
    [Ingress, Target] = Peers,
    Route = #{realm => <<"partner.example">>, peers => [#{peer_id => <<"target">>}]},
    Cases = [
        {Peers, [], undefined},
        {Peers, [Route#{realm => <<"other.example">>}], undefined},
        {Peers, [Route], #{}},
        {[Ingress, Target#{enabled => false}], [Route], undefined},
        {[Ingress#{enabled => false}, Target#{direction => outbound}], [Route], undefined},
        {Peers, [Route#{peers => [#{peer_id => <<"missing">>}]}], undefined},
        {Peers, [Route#{peers => []}], undefined}
    ],
    lists:foreach(
        fun({Configured, Routes, Default}) ->
            ?assertEqual(
                {ok, #{}},
                opendsc_screening:compile_partners([], Configured, Routes, Default)
            )
        end,
        Cases
    ),
    Partner = (policy())#{peer_ids => [<<"ingress">>]},
    {ok, Policies} = opendsc_screening:compile_partners([Partner], Peers, [Route], undefined),
    ?assertMatch(
        {deny, missing_policy, _},
        opendsc_screening:check(
            outbound,
            <<"partner.example">>,
            16777251,
            316,
            maps:get(<<"target">>, Policies, undefined)
        )
    ).

topology_peers() ->
    [
        #{
            id => <<"ingress">>,
            origin_realm => <<"partner.example">>,
            direction => inbound,
            enabled => true
        },
        #{
            id => <<"target">>,
            origin_realm => <<"partner.example">>,
            direction => inbound,
            enabled => true
        }
    ].

policy() ->
    #{
        id => <<"partner-a">>,
        inbound_origin_realms => [<<"Partner.Example">>],
        outbound_destination_realms => [<<"Visited.Example">>],
        applications => [16777251],
        commands => [316],
        on_reject => #{action => answer, result_code => 5003}
    }.

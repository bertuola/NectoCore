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
        opendsc_screening:check(inbound, <<"partner.example">>, 16777251, 316, maps:get(<<"in-a">>, Index))
    ),
    ?assertEqual(
        allow,
        opendsc_screening:check(outbound, <<"visited.example">>, 16777251, 316, maps:get(<<"out-a">>, Index))
    ),
    ?assertEqual(
        {deny, origin_realm, {answer, 5003}},
        opendsc_screening:check(inbound, <<"partner.example">>, 16777251, 316, maps:get(<<"in-b">>, Index))
    ),
    ?assertEqual(
        {deny, missing_policy, {answer, 5003}},
        opendsc_screening:check(inbound, <<"partner.example">>, 16777251, 316, maps:get(<<"missing">>, Index, undefined))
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

policy() ->
    #{
        id => <<"partner-a">>,
        inbound_origin_realms => [<<"Partner.Example">>],
        outbound_destination_realms => [<<"Visited.Example">>],
        applications => [16777251],
        commands => [316],
        on_reject => #{action => answer, result_code => 5003}
    }.

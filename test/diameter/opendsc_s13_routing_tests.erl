-module(opendsc_s13_routing_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

s13_application_route_precedes_wildcard_route_test() ->
    Peers = peers(),
    Routes = [
        #{
            realm => <<"eir.example.net">>,
            application_id => 16777252,
            peers => [
                #{peer_id => <<"eir-a">>, priority => 10, weight => 1},
                #{peer_id => <<"eir-b">>, priority => 10, weight => 1}
            ]
        },
        #{
            realm => <<"eir.example.net">>,
            peers => [#{peer_id => <<"fallback">>}]
        }
    ],
    Compiled = opendsc_routing:compile(Routes, Peers, undefined),
    {ok, Tiers} = opendsc_routing:candidates(envelope(), 16777252, Compiled, <<"opendsc.example.net">>),
    ?assertEqual(
        [<<"eir-a">>, <<"eir-b">>],
        [maps:get(peer_id, Candidate) || Candidate <- hd(Tiers)]
    ),
    ?assertEqual({ok, #{peer_id => <<"eir-b">>, priority => 10, weight => 1}}, opendsc_routing:select(
        Tiers, [<<"eir-b">>], 1
    )),
    ?assertEqual(false, opendsc_routing:select(Tiers, [], 1)).

direct_host_precedes_application_realm_route_test() ->
    Compiled = opendsc_routing:compile(
        [
            #{
                realm => <<"eir.example.net">>,
                application_id => 16777252,
                peers => [#{peer_id => <<"eir-a">>, priority => 0, weight => 1}]
            }
        ],
        peers(),
        undefined
    ),
    {ok, Tiers} = opendsc_routing:candidates(
        (envelope())#{host => <<"eir-b.example.net">>},
        16777252,
        Compiled,
        <<"opendsc.example.net">>
    ),
    ?assertEqual(<<"eir-b">>, maps:get(peer_id, hd(hd(Tiers)))),
    ?assertEqual(
        {ok, #{peer_id => <<"eir-b">>, priority => 0, weight => 1}},
        opendsc_routing:select(Tiers, [<<"eir-b">>], 1)
    ).

visited_egress_peer_is_not_selected_test() ->
    Compiled = opendsc_routing:compile(
        [
            #{
                realm => <<"eir.example.net">>,
                application_id => 16777252,
                peers => [
                    #{peer_id => <<"eir-a">>, priority => 0, weight => 1},
                    #{peer_id => <<"eir-b">>, priority => 0, weight => 1}
                ]
            }
        ],
        peers(),
        undefined
    ),
    {ok, Tiers} = opendsc_routing:candidates(
        (envelope())#{records => [<<"eir-a.example.net">>]},
        16777252,
        Compiled,
        <<"opendsc.example.net">>
    ),
    ?assertEqual(
        {ok, #{peer_id => <<"eir-b">>, priority => 0, weight => 1}},
        opendsc_routing:select(Tiers, [<<"eir-a">>, <<"eir-b">>], 1)
    ).

no_s13_route_has_no_candidate_test() ->
    Compiled = opendsc_routing:compile([], peers(), undefined),
    ?assertEqual(
        {error, 3003, unknown_realm},
        opendsc_routing:candidates(envelope(), 16777252, Compiled, <<"opendsc.example.net">>)
    ).

s13_proxy_role_is_accepted_test() ->
    ?assertMatch(
        {ok, _},
        opendsc_roles:compile([
            #{realm => <<"eir.example.net">>, application_id => 16777252, role => proxy}
        ])
    ).

malformed_success_answer_has_no_equipment_decision_test() ->
    Packet = #diameter_packet{
        header = #diameter_header{
            version = 1,
            cmd_code = 324,
            application_id = 16777252,
            is_request = false,
            is_error = false,
            is_proxiable = true
        },
        avps = [
            #diameter_avp{code = 263, data = <<"eir.example.net;s13-routing">>},
            #diameter_avp{code = 277, data = <<1:32>>},
            #diameter_avp{code = 264, data = <<"eir.example.net">>},
            #diameter_avp{code = 296, data = <<"example.net">>},
            #diameter_avp{code = 268, data = <<2001:32>>}
        ]
    },
    ?assertMatch(
        {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 1445}}},
        necto_diameter_s13_validation:validate(Packet, answer)
    ).

envelope() ->
    #{
        realm => <<"eir.example.net">>,
        host => undefined,
        records => [],
        avps => []
    }.

peers() ->
    [
        #{id => <<"eir-a">>, origin_host => <<"eir-a.example.net">>},
        #{id => <<"eir-b">>, origin_host => <<"eir-b.example.net">>},
        #{id => <<"fallback">>, origin_host => <<"fallback.example.net">>}
    ].

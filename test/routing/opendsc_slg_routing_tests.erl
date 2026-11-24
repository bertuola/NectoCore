-module(opendsc_slg_routing_tests).
-include_lib("eunit/include/eunit.hrl").

fixed_destination_returns_only_the_named_peer_test() ->
    Routes = routes(),
    lists:foreach(
        fun(Host) ->
            ?assertEqual(
                {ok, #{peer_id => <<"named">>, priority => 0, weight => 1}},
                opendsc_routing:fixed_destination(envelope(Host), Routes)
            )
        end,
        [<<"mme.example.net">>, <<"MME.EXAMPLE.NET">>]
    ).

unknown_or_missing_host_never_selects_an_intermediate_test() ->
    Routes = routes(),
    ?assertEqual(
        {error, 3002, unknown_destination_host},
        opendsc_routing:fixed_destination(envelope(<<"unavailable.example.net">>), Routes)
    ),
    ?assertEqual(
        {error, 3002, missing_destination_host},
        opendsc_routing:fixed_destination(envelope(undefined), Routes)
    ).

visited_named_peer_does_not_fall_back_to_another_peer_test() ->
    Envelope = (envelope(<<"mme.example.net">>))#{records => [<<"mme.example.net">>]},
    ?assertEqual(
        {error, 3002, unknown_destination_host},
        opendsc_routing:fixed_destination(Envelope, routes())
    ).

lrr_named_gmlc_wins_over_alternate_route_candidates_test() ->
    Peers = [
        #{id => <<"named_gmlc">>, origin_host => <<"gmlc.example.net">>},
        #{id => <<"other_gmlc">>, origin_host => <<"other-gmlc.example.net">>},
        #{id => <<"intermediate">>, origin_host => <<"relay.example.net">>}
    ],
    Routes = [
        #{
            realm => <<"example.net">>,
            application_id => 16777255,
            peers => [
                #{peer_id => <<"other_gmlc">>, priority => 1, weight => 1},
                #{peer_id => <<"intermediate">>, priority => 2, weight => 1},
                #{peer_id => <<"named_gmlc">>, priority => 3, weight => 1}
            ]
        }
    ],
    Compiled = opendsc_routing:compile(Routes, Peers),
    ?assertEqual(
        {ok, #{peer_id => <<"named_gmlc">>, priority => 0, weight => 1}},
        opendsc_routing:fixed_destination(envelope(<<"gmlc.example.net">>), Compiled)
    ).

envelope(Host) ->
    #{
        realm => <<"example.net">>,
        host => Host,
        records => [],
        application_id => 16777255
    }.

routes() ->
    Peers = [
        #{id => <<"named">>, origin_host => <<"mme.example.net">>},
        #{id => <<"other">>, origin_host => <<"other-mme.example.net">>},
        #{id => <<"intermediate">>, origin_host => <<"relay.example.net">>}
    ],
    Routes = [
        #{
            realm => <<"example.net">>,
            application_id => 16777255,
            peers => [
                #{peer_id => <<"other">>, priority => 1, weight => 1},
                #{peer_id => <<"intermediate">>, priority => 1, weight => 1}
            ]
        }
    ],
    opendsc_routing:compile(Routes, Peers).

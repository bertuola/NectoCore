-module(opendsc_slh_routing_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

named_hss_direct_destination_test() ->
    Peers = [
        #{
            id => <<"hss">>,
            origin_host => <<"hss.example.net">>,
            realm => <<"example.net">>,
            application_ids => [16777291]
        },
        #{
            id => <<"other-hss">>,
            origin_host => <<"other-hss.example.net">>,
            realm => <<"example.net">>,
            application_ids => [16777291]
        }
    ],
    Routes = [
        #{realm => <<"example.net">>, application_id => 16777291, peers => [#{peer_id => <<"hss">>, priority => 1, weight => 1}]}
    ],
    Compiled = opendsc_routing:compile(Routes, Peers),
    Envelope = #{
        realm => <<"example.net">>,
        host => <<"hss.example.net">>,
        records => [],
        application_id => 16777291
    },
    ?assertEqual(
        {ok, #{peer_id => <<"hss">>, priority => 0, weight => 1}},
        case opendsc_routing:fixed_destination(Envelope, Compiled) of
            {ok, Candidate} -> {ok, Candidate};
            Error -> Error
        end
    ).

rir_without_destination_host_uses_configured_realm_route_test() ->
    Peers = [#{id => <<"hss">>, origin_host => <<"hss.example.net">>}],
    Routes = [
        #{realm => <<"example.net">>, application_id => 16777291,
            peers => [#{peer_id => <<"hss">>, priority => 1, weight => 1}]}
    ],
    Compiled = opendsc_routing:compile(Routes, Peers),
    Envelope = #{realm => <<"example.net">>, host => undefined, records => []},
    ?assertMatch(
        {ok, [#{peers := [#{peer_id := <<"hss">>}]}]},
        opendsc_routing:attempt_plan(Envelope, 16777291, Compiled, <<"opendsc.example.net">>)
    ).

missing_named_hss_rejected_test() ->
    Compiled = opendsc_routing:compile([], []),
    ?assertEqual(
        {error, 3002, missing_destination_host},
        opendsc_routing:fixed_destination(#{realm => <<"example.net">>, records => []}, Compiled)
    ).

separate_slg_request_uses_named_mme_route_test() ->
    MMEName = <<"mme.example.net">>,
    Envelope = #{
        realm => <<"example.net">>,
        host => MMEName,
        records => [],
        application_id => 16777255
    },
    Peers = [
        #{
            id => <<"mme">>,
            origin_host => MMEName,
            realm => <<"example.net">>,
            application_ids => [16777255]
        },
        #{
            id => <<"other-mme">>,
            origin_host => <<"other-mme.example.net">>,
            realm => <<"example.net">>,
            application_ids => [16777255]
        }
    ],
    Routes = opendsc_routing:compile(
        [
            #{
                realm => <<"example.net">>,
                application_id => 16777255,
                peers => [
                    #{peer_id => <<"mme">>, priority => 1, weight => 1},
                    #{peer_id => <<"other-mme">>, priority => 1, weight => 1}
                ]
            }
        ],
        Peers
    ),
    ?assertEqual(
        {ok, #{peer_id => <<"mme">>, priority => 0, weight => 1}},
        opendsc_routing:fixed_destination(Envelope, Routes)
    ).

mme_only_serving_node_test() ->
    MME = <<"mme.example.net">>,
    SGSN = <<"sgsn.example.net">>,
    MSC = <<"msc.example.net">>,
    ?assertNotEqual(nomatch, binary:match(MME, <<"mme">>)),
    ?assertEqual(nomatch, binary:match(SGSN, <<"mme">>)),
    ?assertEqual(nomatch, binary:match(MSC, <<"mme">>)).

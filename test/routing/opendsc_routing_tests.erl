-module(opendsc_routing_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

operational_routes_test() ->
    Peer = #{
        <<"id">> => <<"hss">>,
        <<"origin_host">> => <<"hss.example.net">>,
        <<"origin_realm">> => <<"example.net">>,
        <<"direction">> => <<"inbound">>,
        <<"address">> => <<"127.0.0.1">>,
        <<"local_address">> => <<"127.0.0.1">>
    },
    Route = #{<<"realm">> => <<"HOME.example.net">>, <<"peer_id">> => <<"hss">>},
    {ok, #{peers := [_], routes := [#{peers := [#{peer_id := Id}]}]}, []} =
        decode_operational(json:encode(#{<<"peers">> => [Peer], <<"routes">> => [Route]})),
    {error, #{reasons := Ds}} =
        decode_operational(
            json:encode(#{
                <<"peers">> => [Peer],
                <<"routes">> => [Route, Route, Route#{<<"peer_id">> => <<"missing">>}]
            })
        ),
    ?assertEqual(<<"hss">>, Id),
    ?assertEqual([duplicate_route, unknown_peer], [maps:get(reason, D) || D <- Ds]),
    ?assertMatch(
        {error, _},
        decode_operational(
            json:encode(#{<<"peers">> => [Peer], <<"routes">> => null})
        )
    ),
    ?assertMatch(
        {ok, [_], []},
        opendsc_config:decode(json:encode(#{<<"peers">> => [Peer]}), decode_context())
    ).

decode_operational(Data) -> opendsc_config:decode_operational(Data, decode_context()).
decode_context() ->
    #{
        listener_catalogue => opendsc_config_test_support:catalogue([
            {<<"tcp-primary">>, tcp, [{127, 0, 0, 1}], 3868}
        ])
    }.

envelope_test() ->
    Packet = request(),
    {ok, E} = opendsc_routing:envelope(Packet),
    ?assertEqual(<<"home.example.net">>, maps:get(realm, E)),
    ?assertEqual(<<"example.net">>, maps:get(origin_realm, E)),
    Safe = opendsc_routing:context(Packet),
    ?assertEqual(64, byte_size(maps:get(session_id_hash, Safe))),
    ?assertEqual(nomatch, binary:match(term_to_binary(Safe), <<"private-session">>)),
    ?assertMatch(
        {error, 5005, _},
        opendsc_routing:envelope(Packet#diameter_packet{
            avps = [A || #diameter_avp{code = C} = A <- Packet#diameter_packet.avps, C =/= 283]
        })
    ),
    ?assertMatch(
        {error, 5009, _},
        opendsc_routing:envelope(Packet#diameter_packet{
            avps = [avp(283, <<"second.net">>) | Packet#diameter_packet.avps]
        })
    ).

invalid_avp_route_diagnostics_test() ->
    Peer = #{id => <<"hss">>, origin_host => <<"hss.example.net">>},
    Route = #{
        realm => <<"home.example.net">>,
        application_id => 999,
        peers => [#{peer_id => <<"hss">>, priority => 1, weight => 1}],
        match => #{
            path => [<<"Synthetic">>],
            operator => equals,
            value => <<"private-configured-predicate">>
        }
    },
    Descriptor = #{name => <<"Synthetic">>, code => 6000, type => utf8_string},
    Dictionaries = [
        #{},
        #{999 => #{avps => []}},
        #{999 => #{avps => [Descriptor, Descriptor#{code => 6001}]}},
        #{999 => #{avps => [Descriptor#{type => <<"UnsupportedType">>}]}}
    ],
    lists:foreach(
        fun(D) ->
            Compiled = opendsc_routing:compile([Route], [Peer], undefined, D),
            ?assertEqual(#{}, maps:get(routes, Compiled)),
            [Diagnostic] = maps:get(diagnostics, Compiled),
            ?assertMatch(
                #{
                    event := <<"config.route_invalid">>,
                    index := 1,
                    reason := invalid_avp_match
                },
                Diagnostic
            ),
            ?assertEqual(
                nomatch,
                binary:match(
                    term_to_binary(Diagnostic),
                    <<"private-configured-predicate">>
                )
            )
        end,
        Dictionaries
    ).

decision_test() ->
    {ok, E} = opendsc_routing:envelope(request()),
    Routes = #{
        <<"home.example.net">> => #{
            peer_id => <<"hss">>,
            origin_host => <<"hss.example.net">>
        }
    },
    ?assertEqual({error, 3003, unknown_realm}, opendsc_routing:route(E, #{}, <<"relay.net">>)),
    ?assertMatch({ok, _}, opendsc_routing:route(E, Routes, <<"relay.net">>)),
    ?assertEqual(
        {error, 3005, own_loop},
        opendsc_routing:route(
            E#{records => [<<"RELAY.NET">>]}, #{}, <<"relay.net">>
        )
    ),
    ?assertEqual(
        {error, 3002, visited_peer},
        opendsc_routing:route(
            E#{records => [<<"HSS.EXAMPLE.NET">>]}, Routes, <<"relay.net">>
        )
    ).

application_route_and_precedence_test() ->
    Peers = [
        #{id => <<"direct">>, origin_host => <<"direct.example.net">>},
        #{id => <<"primary">>, origin_host => <<"primary.example.net">>},
        #{id => <<"backup">>, origin_host => <<"backup.example.net">>},
        #{id => <<"fallback">>, origin_host => <<"fallback.example.net">>}
    ],
    Routes = [
        #{
            realm => <<"home.example.net">>,
            application_id => 16777251,
            peers => [
                #{peer_id => <<"primary">>, priority => 10, weight => 3},
                #{peer_id => <<"backup">>, priority => 10, weight => 1}
            ]
        }
    ],
    Default = #{
        peers => [
            #{peer_id => <<"fallback">>, priority => 1, weight => 1}
        ]
    },
    Compiled = opendsc_routing:compile(Routes, Peers, Default),
    {ok, Envelope} = opendsc_routing:envelope(request()),
    {ok, [[#{peer_id := <<"primary">>}, #{peer_id := <<"backup">>}]]} =
        opendsc_routing:candidates(Envelope, 16777251, Compiled, <<"relay.net">>),
    {ok, [[#{peer_id := <<"fallback">>}]]} =
        opendsc_routing:candidates(Envelope, 999, Compiled, <<"relay.net">>),
    {ok, [[#{peer_id := <<"direct">>}], _]} =
        opendsc_routing:candidates(
            Envelope#{host => <<"DIRECT.EXAMPLE.NET">>},
            16777251,
            Compiled,
            <<"relay.net">>
        ),
    ?assertEqual(
        {error, 3002, local_destination},
        opendsc_routing:candidates(
            Envelope#{host => <<"RELAY.NET">>},
            16777251,
            Compiled,
            <<"relay.net">>
        )
    ),
    ?assertEqual(
        {error, 3005, own_loop},
        opendsc_routing:candidates(
            Envelope#{records => [<<"relay.net">>]},
            16777251,
            Compiled,
            <<"relay.net">>
        )
    ).

priority_and_weight_selection_test() ->
    Tier = [
        #{peer_id => <<"high-a">>, priority => 10, weight => 1},
        #{peer_id => <<"high-b">>, priority => 10, weight => 3},
        #{peer_id => <<"low">>, priority => 1, weight => 100}
    ],
    ?assertMatch(
        {ok, #{peer_id := <<"high-a">>}},
        opendsc_routing:select([Tier], [<<"high-a">>, <<"high-b">>, <<"low">>], 1)
    ),
    ?assertMatch(
        {ok, #{peer_id := <<"high-b">>}},
        opendsc_routing:select([Tier], [<<"high-a">>, <<"high-b">>, <<"low">>], 2)
    ),
    ?assertMatch(
        {ok, #{peer_id := <<"low">>}},
        opendsc_routing:select([Tier], [<<"low">>], 100)
    ),
    ?assertMatch(
        {ok, #{peer_id := <<"backup">>}},
        opendsc_routing:select(
            [
                [#{peer_id => <<"primary">>, priority => 1, weight => 1}],
                [#{peer_id => <<"backup">>, priority => 1, weight => 1}]
            ],
            [<<"backup">>],
            1
        )
    ),
    Selected = [
        maps:get(peer_id, Peer)
     || Draw <- lists:seq(1, 400),
        {ok, Peer} <- [opendsc_routing:select([Tier], [<<"high-a">>, <<"high-b">>], Draw)]
    ],
    ?assertEqual(100, length([Id || Id <- Selected, Id =:= <<"high-a">>])),
    ?assertEqual(300, length([Id || Id <- Selected, Id =:= <<"high-b">>])).

avp_expression_engine_test() ->
    Dictionary = synthetic_dictionary(),
    Peer = #{id => <<"hss">>, origin_host => <<"hss.example.net">>},
    Peers = [Peer],
    App = 16777251,
    Group = [
        avp(10, undefined),
        avp(11, 3),
        avp(11, 9),
        #diameter_avp{code = 12, vendor_id = 10415, data = <<"AbC">>}
    ],
    Avps = [
        avp(10, Group),
        avp(13, 1),
        avp(14, 1.5),
        avp(20, <<"first">>),
        avp(20, <<"second">>)
    ],
    ?assert(
        avp_matches(
            [<<"gRoUp">>, <<"child">>],
            equals,
            9,
            Avps,
            Dictionary,
            Peers,
            App
        )
    ),
    ?assert(
        avp_matches(
            [<<"GROUP">>, {10415, 12}],
            prefix,
            <<"Ab">>,
            Avps,
            Dictionary,
            Peers,
            App
        )
    ),
    ?assert(
        avp_matches(
            [<<"group">>, <<"vendor-text">>],
            suffix,
            <<"C">>,
            Avps,
            Dictionary,
            Peers,
            App
        )
    ),
    ?assert(avp_matches([<<"enum">>], equals, <<"fOo">>, Avps, Dictionary, Peers, App)),
    ?assert(
        avp_matches(
            [<<"enum">>],
            in,
            [<<"bar">>, 1],
            Avps,
            Dictionary,
            Peers,
            App
        )
    ),
    ?assert(
        avp_matches(
            [<<"floating-point">>],
            range,
            [1.4, 1.6],
            Avps,
            Dictionary,
            Peers,
            App
        )
    ),
    ?assert(
        avp_matches_expr(
            (predicate([<<"text">>], equals, <<"SECOND">>))#{
                ignore_case => true
            },
            Avps,
            Dictionary,
            Peers,
            App
        )
    ),
    ?assert(
        avp_matches(
            [<<"group">>, <<"child">>],
            range,
            #{min => 8, max => 9},
            Avps,
            Dictionary,
            Peers,
            App
        )
    ),
    ?assert(
        avp_matches(
            [<<"text">>],
            regex,
            <<"sec.*d">>,
            Avps,
            Dictionary,
            Peers,
            App
        )
    ),
    ?assert(
        avp_matches(
            [<<"group">>],
            exists,
            undefined,
            Avps,
            Dictionary,
            Peers,
            App
        )
    ),
    ?assert(
        avp_matches(
            [<<"text">>],
            absent,
            undefined,
            [],
            Dictionary,
            Peers,
            App
        )
    ),
    ?assertNot(
        avp_matches(
            [<<"group">>, <<"child">>],
            absent,
            undefined,
            Avps,
            Dictionary,
            Peers,
            App
        )
    ),
    ?assert(
        avp_matches_expr(
            #{
                all => [
                    predicate([<<"group">>, <<"child">>], range, [1, 3]),
                    #{
                        any => [
                            predicate([<<"text">>], suffix, <<"second">>),
                            predicate([<<"enum">>], equals, 2)
                        ]
                    }
                ]
            },
            Avps,
            Dictionary,
            Peers,
            App
        )
    ),
    ?assertNot(
        avp_matches(
            [<<"text">>],
            prefix,
            <<"missing">>,
            Avps,
            Dictionary,
            Peers,
            App
        )
    ).

avp_expression_validation_and_limits_test() ->
    Dictionary = synthetic_dictionary(),
    Peer = #{id => <<"hss">>, origin_host => <<"hss.example.net">>},
    Peers = [Peer],
    App = 16777251,
    Base = #{
        realm => <<"home.example.net">>,
        application_id => App,
        peers => [#{peer_id => <<"hss">>, priority => 1, weight => 1}]
    },
    BadExpressions = [
        predicate([<<"unknown">>], exists, undefined),
        predicate([<<"duplicate">>], exists, undefined),
        predicate([<<"group">>, <<"child">>], regex, binary:copy(<<"a">>, 257)),
        predicate([<<"group">>, <<"child">>], prefix, <<"not-numeric">>),
        predicate(lists:duplicate(9, <<"group">>), exists, undefined),
        lists:foldl(
            fun(_, Acc) -> #{all => [Acc, predicate([<<"enum">>], exists, undefined)]} end,
            predicate([<<"enum">>], exists, undefined),
            lists:seq(1, 32)
        )
    ],
    lists:foreach(
        fun(Expression) ->
            Compiled = opendsc_routing:compile(
                [Base#{match => Expression}],
                Peers,
                undefined,
                #{App => Dictionary}
            ),
            ?assertEqual(
                false,
                maps:is_key(
                    {<<"home.example.net">>, App},
                    maps:get(routes, Compiled)
                )
            )
        end,
        BadExpressions
    ),
    InvalidRegex = Base#{match => predicate([<<"text">>], regex, <<"(">>)},
    InvalidCompiled = opendsc_routing:compile(
        [InvalidRegex],
        Peers,
        undefined,
        #{App => Dictionary}
    ),
    ?assertEqual(
        false,
        maps:is_key(
            {<<"home.example.net">>, App},
            maps:get(routes, InvalidCompiled)
        )
    ),
    ?assertNot(
        avp_matches(
            [<<"text">>],
            regex,
            <<"a+">>,
            [avp(20, binary:copy(<<"a">>, 4097))],
            Dictionary,
            Peers,
            App
        )
    ),
    BadDecode = [avp(10, [avp(10, undefined), avp(11, <<1, 2>>)])],
    ?assertNot(
        avp_matches(
            [<<"group">>, <<"child">>],
            equals,
            258,
            BadDecode,
            Dictionary,
            Peers,
            App
        )
    ),
    ?assertNot(
        avp_matches(
            [<<"group">>, <<"child">>],
            absent,
            undefined,
            BadDecode,
            Dictionary,
            Peers,
            App
        )
    ),
    ?assertNot(
        avp_matches(
            [<<"group">>, <<"child">>],
            absent,
            undefined,
            [avp(10, <<1, 2>>)],
            Dictionary,
            Peers,
            App
        )
    ),
    ?assertNot(
        avp_matches(
            [<<"group">>, <<"child">>],
            exists,
            undefined,
            [avp(10, [avp(10, undefined), avp(11, <<>>)])],
            Dictionary,
            Peers,
            App
        )
    ).

avp_expression_depth_and_regex_limits_test() ->
    Peer = #{id => <<"hss">>, origin_host => <<"hss.example.net">>},
    App = 16777251,
    Route = #{
        realm => <<"home.example.net">>,
        application_id => App,
        peers => [#{peer_id => <<"hss">>}]
    },
    DeepPath = lists:duplicate(8, <<"Group">>),
    DeepDictionary = #{avps => [nested_descriptor(1, 9)]},
    Eight = opendsc_routing:compile(
        [
            Route#{
                match =>
                    predicate(DeepPath, exists, undefined)
            }
        ],
        [Peer],
        undefined,
        #{App => DeepDictionary}
    ),
    Nine = opendsc_routing:compile(
        [
            Route#{
                match =>
                    predicate(lists:duplicate(9, <<"Group">>), exists, undefined)
            }
        ],
        [Peer],
        undefined,
        #{App => DeepDictionary}
    ),
    ?assert(maps:is_key({<<"home.example.net">>, App}, maps:get(routes, Eight))),
    ?assertNot(maps:is_key({<<"home.example.net">>, App}, maps:get(routes, Nine))),
    ThirtyTwoNodes = #{
        all => lists:duplicate(
            31,
            predicate([<<"Text">>], exists, undefined)
        )
    },
    Accepted = opendsc_routing:compile(
        [Route#{match => ThirtyTwoNodes}],
        [Peer],
        undefined,
        #{App => synthetic_dictionary()}
    ),
    ?assert(maps:is_key({<<"home.example.net">>, App}, maps:get(routes, Accepted))),
    Catastrophic = [avp(20, <<(binary:copy(<<"a">>, 4095))/binary, "!">>)],
    ?assertNot(
        avp_matches(
            [<<"text">>],
            regex,
            <<"^(a|aa)+$">>,
            Catastrophic,
            synthetic_dictionary(),
            [Peer],
            App
        )
    ).

avp_unsupported_dictionary_falls_through_test() ->
    Peer = #{id => <<"hss">>, origin_host => <<"hss.example.net">>},
    Conditional = #{
        realm => <<"home.example.net">>,
        application_id => 16777251,
        peers => [#{peer_id => <<"hss">>}],
        match => predicate([<<"anything">>], exists, undefined)
    },
    Wildcard = #{
        realm => <<"home.example.net">>,
        peers => [#{peer_id => <<"hss">>}]
    },
    Compiled = opendsc_routing:compile([Conditional, Wildcard], [Peer], undefined),
    {ok, Envelope} = opendsc_routing:envelope(request()),
    ?assertMatch(
        {ok, [[#{peer_id := <<"hss">>}]]},
        opendsc_routing:candidates(Envelope, 16777251, Compiled, <<"relay.net">>)
    ).

avp_miss_uses_wildcard_route_test() ->
    App = 16777251,
    Peers = [
        #{id => <<"exact">>, origin_host => <<"exact.example.net">>},
        #{id => <<"wildcard">>, origin_host => <<"wildcard.example.net">>}
    ],
    Exact = #{
        realm => <<"home.example.net">>,
        application_id => App,
        peers => [#{peer_id => <<"exact">>}],
        match => predicate([<<"Group">>, <<"Child">>], equals, 99)
    },
    Wildcard = #{
        realm => <<"home.example.net">>,
        peers => [#{peer_id => <<"wildcard">>}]
    },
    Compiled = opendsc_routing:compile(
        [Exact, Wildcard],
        Peers,
        undefined,
        #{App => synthetic_dictionary()}
    ),
    {ok, Envelope0} = opendsc_routing:envelope(request()),
    Envelope = Envelope0#{avps => [avp(10, [avp(10, undefined), avp(11, 3)])]},
    ?assertMatch(
        {ok, [[#{peer_id := <<"wildcard">>}]]},
        opendsc_routing:candidates(Envelope, App, Compiled, <<"relay.net">>)
    ).

avp_route_configuration_order_test() ->
    App = 16777251,
    Peers = [
        #{id => <<"first">>, origin_host => <<"first.example.net">>},
        #{id => <<"second">>, origin_host => <<"second.example.net">>}
    ],
    Expression = predicate([<<"Group">>, <<"Child">>], equals, 3),
    First = #{
        realm => <<"home.example.net">>,
        application_id => App,
        peers => [#{peer_id => <<"first">>}],
        match => Expression
    },
    Second = First#{peers => [#{peer_id => <<"second">>}]},
    Compiled = opendsc_routing:compile(
        [First, Second],
        Peers,
        undefined,
        #{App => synthetic_dictionary()}
    ),
    {ok, Envelope0} = opendsc_routing:envelope(request()),
    Envelope = Envelope0#{avps => [avp(10, [avp(10, undefined), avp(11, 3)])]},
    ?assertMatch(
        {ok, [[#{peer_id := <<"first">>}]]},
        opendsc_routing:candidates(Envelope, App, Compiled, <<"relay.net">>)
    ).

normalized_route_config_integrates_with_engine_test() ->
    App = 16777251,
    Peer = #{
        <<"id">> => <<"hss">>,
        <<"origin_host">> => <<"hss.example.net">>,
        <<"origin_realm">> => <<"example.net">>,
        <<"direction">> => <<"inbound">>,
        <<"address">> => <<"127.0.0.1">>,
        <<"local_address">> => <<"127.0.0.1">>
    },
    Route = #{
        <<"realm">> => <<"home.example.net">>,
        <<"application_id">> => App,
        <<"peer_id">> => <<"hss">>,
        <<"match">> => #{
            <<"all">> => [
                #{
                    <<"path">> => [<<"Group">>, <<"Child">>],
                    <<"operator">> => <<"equals">>,
                    <<"value">> => 3
                },
                #{
                    <<"path">> => [<<"Group">>, #{<<"vendor_id">> => 10415, <<"code">> => 12}],
                    <<"operator">> => <<"prefix">>,
                    <<"value">> => <<"Ab">>
                }
            ]
        }
    },
    {ok, #{peers := Peers, routes := [Normalized]}, []} =
        decode_operational(
            json:encode(#{
                <<"peers">> => [Peer],
                <<"routes">> => [Route]
            })
        ),
    ?assertEqual(relay, maps:get(action, Normalized)),
    ?assertEqual(false, maps:get(on_timeout, maps:get(failover, Normalized))),
    Compiled = opendsc_routing:compile(
        [Normalized],
        Peers,
        undefined,
        #{App => synthetic_dictionary()}
    ),
    Group = [
        avp(10, undefined),
        avp(11, 3),
        #diameter_avp{code = 12, vendor_id = 10415, data = <<"Abc">>}
    ],
    {ok, Envelope0} = opendsc_routing:envelope(request()),
    Envelope = Envelope0#{avps => [avp(10, Group)]},
    ?assert(
        avp_matches(
            [<<"Group">>, <<"Child">>],
            equals,
            3,
            [avp(10, Group)],
            synthetic_dictionary(),
            Peers,
            App
        )
    ),
    ?assert(
        avp_matches(
            [<<"Group">>, #{vendor_id => 10415, code => 12}],
            prefix,
            <<"Ab">>,
            [avp(10, Group)],
            synthetic_dictionary(),
            Peers,
            App
        )
    ),
    ?assertMatch(
        {ok, [[#{peer_id := <<"hss">>}]]},
        opendsc_routing:candidates(Envelope, App, Compiled, <<"relay.net">>)
    ).

avp_matches(Path, Operator, Value, Avps, Dictionary, Peers, App) ->
    avp_matches_expr(predicate(Path, Operator, Value), Avps, Dictionary, Peers, App).

avp_matches_expr(Expression, Avps, Dictionary, Peers, App) ->
    Route = #{
        realm => <<"home.example.net">>,
        application_id => App,
        peers => [#{peer_id => <<"hss">>}],
        match => Expression
    },
    Compiled = opendsc_routing:compile([Route], Peers, undefined, #{App => Dictionary}),
    Envelope = #{
        realm => <<"home.example.net">>,
        host => undefined,
        records => [],
        avps => Avps
    },
    case opendsc_routing:candidates(Envelope, App, Compiled, <<"relay.net">>) of
        {ok, [[#{peer_id := <<"hss">>}]]} -> true;
        _ -> false
    end.

predicate(Path, Operator, undefined) ->
    #{path => Path, operator => Operator};
predicate(Path, Operator, Value) ->
    #{path => Path, operator => Operator, value => Value}.

synthetic_dictionary() ->
    #{
        avps => [
            #{
                name => <<"Group">>,
                code => 10,
                vendor_id => 0,
                type => grouped,
                children => [
                    #{name => <<"Child">>, code => 11, type => unsigned32},
                    #{
                        name => <<"Vendor-Text">>,
                        code => 12,
                        vendor_id => 10415,
                        type => octet_string
                    }
                ]
            },
            #{
                name => <<"Enum">>,
                code => 13,
                type => enumerated,
                enum => #{<<"Foo">> => 1, <<"Bar">> => 2}
            },
            #{name => <<"Floating-Point">>, code => 14, type => 'Float32'},
            #{name => <<"Text">>, code => 20, type => utf8_string},
            #{name => <<"Duplicate">>, code => 21, type => octet_string},
            #{name => <<"duplicate">>, code => 22, type => octet_string}
        ]
    }.

nested_descriptor(Level, Max) when Level =:= Max ->
    #{name => <<"Group">>, code => 30 + Level, type => octet_string};
nested_descriptor(Level, Max) ->
    #{
        name => <<"Group">>,
        code => 30 + Level,
        type => grouped,
        children => [nested_descriptor(Level + 1, Max)]
    }.

bounded_properties_test_() ->
    {timeout, 180, fun bounded_properties/0}.

bounded_properties() ->
    ?assertEqual(
        true,
        proper:quickcheck(
            config_route_property(),
            [{numtests, 1000}, {max_size, 8}]
        )
    ),
    ?assertEqual(
        true,
        proper:quickcheck(
            envelope_property(),
            [{numtests, 1000}, {max_size, 8}]
        )
    ),
    ?assertEqual(
        true,
        proper:quickcheck(
            route_decision_property(),
            [{numtests, 1000}, {max_size, 8}]
        )
    ).

config_route_property() ->
    proper:forall(
        proper_types:tuple([
            proper_types:elements([
                <<"home.example.net">>,
                <<"HOME.EXAMPLE.NET">>,
                <<"invalid realm">>
            ]),
            proper_types:elements([<<"hss">>, <<"missing">>])
        ]),
        fun({FirstRealm, FirstPeer}) ->
            P = #{
                <<"id">> => <<"hss">>,
                <<"origin_host">> => <<"hss.example.net">>,
                <<"origin_realm">> => <<"example.net">>,
                <<"direction">> => <<"inbound">>,
                <<"address">> => <<"127.0.0.1">>,
                <<"local_address">> => <<"127.0.0.1">>
            },
            First = #{<<"realm">> => FirstRealm, <<"peer_id">> => FirstPeer},
            Second = #{<<"realm">> => <<"other.example.net">>, <<"peer_id">> => <<"hss">>},
            Result = decode_operational(
                json:encode(
                    #{<<"peers">> => [P], <<"routes">> => [First, Second]}
                )
            ),
            Valid = FirstPeer =:= <<"hss">> andalso opendsc_config:valid_identity(FirstRealm),
            case {Valid, Result} of
                {true,
                    {ok,
                        #{
                            peers := [#{id := <<"hss">>}],
                            routes := [
                                #{realm := FirstRealm, peers := [#{peer_id := <<"hss">>}]},
                                #{
                                    realm := <<"other.example.net">>,
                                    peers := [#{peer_id := <<"hss">>}]
                                }
                            ]
                        },
                        []}} ->
                    true;
                {false, {error, _}} ->
                    true;
                _ ->
                    false
            end
        end
    ).

envelope_property() ->
    proper:forall(
        proper_types:tuple([
            proper_types:elements([<<"mme.example.net">>, <<"bad host">>, <<"-bad.net">>]),
            proper_types:elements([<<"example.net">>, <<"bad realm">>, <<"a..net">>]),
            proper_types:elements([<<"home.example.net">>, <<"bad realm">>, <<"a..net">>]),
            proper_types:elements([<<"private-session-marker">>, <<"another-session-marker">>])
        ]),
        fun({Origin, OriginRealm, DestinationRealm, Session}) ->
            Packet = replace(
                263,
                Session,
                replace(
                    283,
                    DestinationRealm,
                    replace(
                        296,
                        OriginRealm,
                        replace(264, Origin, request())
                    )
                )
            ),
            Valid = lists:all(
                fun opendsc_config:valid_identity/1,
                [Origin, OriginRealm, DestinationRealm]
            ),
            case {Valid, opendsc_routing:envelope(Packet)} of
                {true, {ok, #{origin := Origin, realm := DestinationRealm}}} ->
                    Context = opendsc_routing:context(Packet),
                    Hash = binary:encode_hex(crypto:hash(sha256, Session), lowercase),
                    maps:get(session_id_hash, Context) =:= Hash andalso
                        byte_size(Hash) =:= 64 andalso
                        binary:match(term_to_binary(Context), Session) =:= nomatch;
                {false, {error, 5004, _}} ->
                    Context = opendsc_routing:context(Packet),
                    (opendsc_config:valid_identity(Origin) orelse
                        maps:get(message_origin_host, Context) =:= null) andalso
                        (opendsc_config:valid_identity(DestinationRealm) orelse
                            maps:get(destination_realm, Context) =:= null);
                _ ->
                    false
            end
        end
    ).

route_decision_property() ->
    proper:forall(
        proper_types:tuple([
            proper_types:elements([known, missing, own_loop, visited, local_destination]),
            proper_types:elements([<<"home.example.net">>, <<"HOME.EXAMPLE.NET">>])
        ]),
        fun({Mode, Realm}) ->
            Routes = #{
                <<"home.example.net">> => #{
                    peer_id => <<"hss">>,
                    origin_host => <<"hss.example.net">>
                }
            },
            Base = replace(283, Realm, request()),
            Packet =
                case Mode of
                    own_loop -> add(282, <<"RELAY.NET">>, Base);
                    visited -> add(282, <<"HSS.EXAMPLE.NET">>, Base);
                    local_destination -> add(293, <<"relay.net">>, Base);
                    _ -> Base
                end,
            Decision =
                case opendsc_routing:envelope(Packet) of
                    {ok, Envelope} ->
                        SelectedRoutes =
                            case Mode of
                                missing -> #{};
                                _ -> Routes
                            end,
                        opendsc_routing:route(Envelope, SelectedRoutes, <<"relay.net">>);
                    Error ->
                        Error
                end,
            case Mode of
                known ->
                    case Decision of
                        {ok, #{peer_id := <<"hss">>}} -> true;
                        _ -> false
                    end;
                missing ->
                    Decision =:= {error, 3003, unknown_realm};
                own_loop ->
                    Decision =:= {error, 3005, own_loop};
                visited ->
                    Decision =:= {error, 3002, visited_peer};
                local_destination ->
                    Decision =:= {error, 3002, local_destination}
            end
        end
    ).

sh_pnr_intermediate_filter_test() ->
    Header = #diameter_header{application_id = 16777217, cmd_code = 309},
    Routes = #{
        peer_hosts => #{<<"as.example.net">> => <<"as">>},
        application_modules => #{16777217 => #{alias => sh, dictionary => opendsc_sh_r19}}
    },
    Attempts = [
        #{tier => direct, peers => [#{peer_id => <<"as">>}]},
        #{tier => route, peers => [
            #{peer_id => <<"agent">>}, #{peer_id => <<"other-as">>},
            #{peer_id => <<"cx-agent">>}
        ]}
    ],
    Peers = [
        #{id => <<"agent">>, transit_agent => true},
        #{id => <<"cx-agent">>, cx_transit => true}
    ],
    [Direct, Route] = opendsc_diameter_cb:test_sh_pnr_targets(
        Attempts, #{host => <<"as.example.net">>}, Header, Routes, Peers
    ),
    ?assertEqual([#{peer_id => <<"as">>}], maps:get(peers, Direct)),
    ?assertEqual([#{peer_id => <<"agent">>}], maps:get(peers, Route)),
    WithoutHost = opendsc_diameter_cb:test_sh_pnr_targets(Attempts, #{}, Header, Routes, Peers),
    ?assertEqual([[], []], [maps:get(peers, Attempt) || Attempt <- WithoutHost]),
    OtherCommand = Header#diameter_header{cmd_code = 306},
    ?assertEqual(
        Attempts,
        opendsc_diameter_cb:test_sh_pnr_targets(Attempts, #{}, OtherCommand, Routes, Peers)
    ).

sh_pnr_destination_test() ->
    Named = #diameter_packet{
        header = #diameter_header{cmd_code = 309},
        avps = [
            #diameter_avp{
                code = 293,
                vendor_id = undefined,
                data = <<"as.example.net">>
            }
        ]
    },
    ?assertEqual({ok, <<"as.example.net">>}, opendsc_routing:sh_pnr_destination(Named)),
    Missing = Named#diameter_packet{avps = []},
    ?assertEqual(
        {error, missing_destination_host},
        opendsc_routing:sh_pnr_destination(Missing)
    ),
    Duplicate = Named#diameter_packet{
        avps = [
            #diameter_avp{code = 293, vendor_id = undefined, data = <<"as1.example.net">>},
            #diameter_avp{code = 293, vendor_id = undefined, data = <<"as2.example.net">>}
        ]
    },
    ?assertEqual(
        {error, duplicate_destination_host},
        opendsc_routing:sh_pnr_destination(Duplicate)
    ).

request() ->
    #diameter_packet{
        header = #diameter_header{
            cmd_code = 316,
            application_id = 16777251,
            is_request = true,
            is_proxiable = true,
            hop_by_hop_id = 1,
            end_to_end_id = 2
        },
        avps = [
            avp(264, <<"mme.example.net">>),
            avp(296, <<"example.net">>),
            avp(283, <<"home.example.net">>),
            avp(263, <<"private-session">>)
        ]
    }.

avp(Code, Data) -> #diameter_avp{code = Code, data = Data}.
replace(Code, Data, P) -> add(Code, Data, remove(Code, P)).
remove(Code, P) ->
    P#diameter_packet{
        avps =
            [A || A <- P#diameter_packet.avps, A#diameter_avp.code =/= Code]
    }.
add(Code, Data, P) -> P#diameter_packet{avps = P#diameter_packet.avps ++ [avp(Code, Data)]}.

-module(opendsc_routing_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

operational_routes_test() ->
    Peer = #{<<"id">> => <<"hss">>, <<"origin_host">> => <<"hss.example.net">>,
        <<"origin_realm">> => <<"example.net">>, <<"direction">> => <<"inbound">>,
        <<"address">> => <<"127.0.0.1">>},
    Route = #{<<"realm">> => <<"HOME.example.net">>, <<"peer_id">> => <<"hss">>},
    {ok, #{peers := [_], routes := [#{peer_id := Id}]}, Ds} =
        opendsc_config:decode_operational(json:encode(#{<<"peers">> => [Peer],
            <<"routes">> => [Route, Route, Route#{<<"peer_id">> => <<"missing">>}]})),
    ?assertEqual(<<"hss">>, Id),
    ?assertEqual([duplicate_realm, unknown_peer], [maps:get(reason, D) || D <- Ds]),
    ?assertMatch({error, _}, opendsc_config:decode_operational(
        json:encode(#{<<"peers">> => [Peer], <<"routes">> => null}))),
    ?assertMatch({ok, [_], []}, opendsc_config:decode(json:encode(#{<<"peers">> => [Peer]}))).

envelope_test() ->
    Packet = request(),
    {ok, E} = opendsc_routing:envelope(Packet),
    ?assertEqual(<<"home.example.net">>, maps:get(realm, E)),
    Safe = opendsc_routing:context(Packet),
    ?assertEqual(64, byte_size(maps:get(session_id_hash, Safe))),
    ?assertEqual(nomatch, binary:match(term_to_binary(Safe), <<"private-session">>)),
    ?assertMatch({error, 5005, _}, opendsc_routing:envelope(Packet#diameter_packet{
        avps = [A || #diameter_avp{code = C} = A <- Packet#diameter_packet.avps, C =/= 283]})),
    ?assertMatch({error, 5009, _}, opendsc_routing:envelope(Packet#diameter_packet{
        avps = [avp(283, <<"second.net">>) | Packet#diameter_packet.avps]})).

decision_test() ->
    {ok, E} = opendsc_routing:envelope(request()),
    Routes = #{<<"home.example.net">> => #{peer_id => <<"hss">>,
        origin_host => <<"hss.example.net">>}},
    ?assertEqual({error, 3003, unknown_realm}, opendsc_routing:route(E, #{}, <<"relay.net">>)),
    ?assertMatch({ok, _}, opendsc_routing:route(E, Routes, <<"relay.net">>)),
    ?assertEqual({error, 3005, own_loop}, opendsc_routing:route(
        E#{records => [<<"RELAY.NET">>]}, #{}, <<"relay.net">>)),
    ?assertEqual({error, 3002, visited_peer}, opendsc_routing:route(
        E#{records => [<<"HSS.EXAMPLE.NET">>]}, Routes, <<"relay.net">>)).

bounded_properties_test_() ->
    {timeout, 180, fun bounded_properties/0}.

bounded_properties() ->
    ?assertEqual(true, proper:quickcheck(config_route_property(),
        [{numtests, 1000}, {max_size, 8}])),
    ?assertEqual(true, proper:quickcheck(envelope_property(),
        [{numtests, 1000}, {max_size, 8}])),
    ?assertEqual(true, proper:quickcheck(route_decision_property(),
        [{numtests, 1000}, {max_size, 8}])).

config_route_property() ->
    proper:forall(
        proper_types:tuple([
            proper_types:elements([<<"home.example.net">>, <<"HOME.EXAMPLE.NET">>,
                <<"invalid realm">>]),
            proper_types:elements([<<"hss">>, <<"missing">>])
        ]),
        fun({FirstRealm, FirstPeer}) ->
            P = #{<<"id">> => <<"hss">>, <<"origin_host">> => <<"hss.example.net">>,
                <<"origin_realm">> => <<"example.net">>, <<"direction">> => <<"inbound">>,
                <<"address">> => <<"127.0.0.1">>},
            First = #{<<"realm">> => FirstRealm, <<"peer_id">> => FirstPeer},
            Second = #{<<"realm">> => <<"home.example.net">>, <<"peer_id">> => <<"hss">>},
            Result = opendsc_config:decode_operational(json:encode(
                #{<<"peers">> => [P], <<"routes">> => [First, Second]})),
            case Result of
                {ok, #{peers := [#{id := <<"hss">>}], routes := Routes}, Diagnostics} ->
                    Expected =
                        case FirstPeer =:= <<"hss">> andalso
                                opendsc_config:valid_identity(FirstRealm) of
                            true -> [First];
                            false -> [Second]
                        end,
                    [#{realm := Realm, peer_id := <<"hss">>}] = Routes,
                    ExpectedRealm = maps:get(<<"realm">>, hd(Expected)),
                    Realm =:= ExpectedRealm andalso
                        lists:all(fun(#{peer_id := Id}) -> Id =:= <<"hss">> end, Routes) andalso
                        length(Diagnostics) =:= 1;
                _ -> false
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
            Packet = replace(263, Session,
                replace(283, DestinationRealm,
                    replace(296, OriginRealm,
                        replace(264, Origin, request())))),
            Valid = lists:all(fun opendsc_config:valid_identity/1,
                [Origin, OriginRealm, DestinationRealm]),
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
                _ -> false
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
            Routes = #{<<"home.example.net">> => #{peer_id => <<"hss">>,
                origin_host => <<"hss.example.net">>}},
            Base = replace(283, Realm, request()),
            Packet = case Mode of
                own_loop -> add(282, <<"RELAY.NET">>, Base);
                visited -> add(282, <<"HSS.EXAMPLE.NET">>, Base);
                local_destination -> add(293, <<"relay.net">>, Base);
                _ -> Base
            end,
            Decision = case opendsc_routing:envelope(Packet) of
                {ok, Envelope} ->
                    SelectedRoutes = case Mode of missing -> #{}; _ -> Routes end,
                    opendsc_routing:route(Envelope, SelectedRoutes, <<"relay.net">>);
                Error -> Error
            end,
            case Mode of
                known -> case Decision of {ok, #{peer_id := <<"hss">>}} -> true; _ -> false end;
                missing -> Decision =:= {error, 3003, unknown_realm};
                own_loop -> Decision =:= {error, 3005, own_loop};
                visited -> Decision =:= {error, 3002, visited_peer};
                local_destination -> Decision =:= {error, 3002, local_destination}
            end
        end
    ).

request() ->
    #diameter_packet{header = #diameter_header{cmd_code = 316,
        application_id = 16777251, is_request = true, is_proxiable = true,
        hop_by_hop_id = 1, end_to_end_id = 2},
        avps = [avp(264, <<"mme.example.net">>), avp(296, <<"example.net">>),
            avp(283, <<"home.example.net">>), avp(263, <<"private-session">>)]}.

avp(Code, Data) -> #diameter_avp{code = Code, data = Data}.
replace(Code, Data, P) -> add(Code, Data, remove(Code, P)).
remove(Code, P) -> P#diameter_packet{avps =
    [A || A <- P#diameter_packet.avps, A#diameter_avp.code =/= Code]}.
add(Code, Data, P) -> P#diameter_packet{avps = P#diameter_packet.avps ++ [avp(Code, Data)]}.

-module(opendsc_cx_routing_prop_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

cx_push_candidates_never_include_unnamed_unclassified_peers_test_() ->
    {timeout, 120, fun cx_push_candidates_never_include_unnamed_unclassified_peers/0}.

cx_push_candidates_never_include_unnamed_unclassified_peers() ->
    Generator = proper_types:tuple([
        proper_types:boolean(),
        proper_types:boolean(),
        proper_types:boolean(),
        proper_types:boolean(),
        proper_types:boolean(),
        proper_types:boolean(),
        proper_types:boolean(),
        proper_types:boolean(),
        proper_types:boolean()
    ]),
    Property = proper:forall(
        Generator,
        fun({
            HasHost,
            NamedA,
            TransitA,
            TransitB,
            UseDefault,
            AuthorizedA,
            AuthorizedB,
            RetryTimeout,
            RetryError
        }) ->
        PeerA = #{id => <<"a">>, cx_transit => TransitA},
        PeerB = #{id => <<"b">>, cx_transit => TransitB},
        Target =
            case NamedA of
                true -> <<"a">>;
                false -> <<"b">>
            end,
        Host =
            case HasHost of
                true -> <<"target.example.net">>;
                false -> undefined
            end,
        Tier =
            case UseDefault of
                true -> default;
                false -> exact
            end,
        Candidates = [
            #{peer_id => <<"a">>, priority => 1, weight => 1},
            #{peer_id => <<"b">>, priority => 1, weight => 1}
        ],
        Attempts = [
            #{
                tier => direct,
                peers => Candidates,
                failover => #{on_timeout => false, result_codes => []}
            },
            #{
                tier => Tier,
                peers => Candidates,
                failover => #{
                    on_timeout => RetryTimeout,
                    result_codes => if RetryError -> [3004]; true -> [] end
                }
            }
        ],
        Routes = #{
            application_modules => #{16777216 => #{alias => cx, dictionary => opendsc_cx_r19}},
            peer_hosts => #{<<"target.example.net">> => Target}
        },
        Header = #diameter_header{application_id = 16777216, cmd_code = 304},
        Filtered = opendsc_diameter_cb:test_cx_push_targets(
            Attempts, #{host => Host}, Header, Routes, [PeerA, PeerB]
        ),
        lists:all(
            fun(#{tier := CurrentTier, peers := Allowed}) ->
                lists:all(
                    fun(#{peer_id := Id}) ->
                        Designated =
                            (Id =:= <<"a">> andalso TransitA) orelse
                                (Id =:= <<"b">> andalso TransitB),
                        HasHost andalso
                            (Id =:= Target orelse (CurrentTier =/= direct andalso Designated))
                    end,
                    Allowed
                )
            end,
            Filtered
        ) andalso
            lists:all(
                fun(#{tier := CurrentTier} = Attempt) ->
                    Eligible = [
                        PeerId
                     || {PeerId, Allowed} <-
                            [{<<"a">>, AuthorizedA}, {<<"b">>, AuthorizedB}],
                        Allowed
                    ],
                    case
                        opendsc_routing:select([maps:get(peers, Attempt)], Eligible, 1)
                    of
                        {ok, #{peer_id := PeerId}} ->
                            lists:member(PeerId, Eligible) andalso HasHost andalso
                                (PeerId =:= Target orelse
                                    (CurrentTier =/= direct andalso
                                        ((PeerId =:= <<"a">> andalso TransitA) orelse
                                            (PeerId =:= <<"b">> andalso TransitB))));
                        false ->
                            true
                    end
                end,
                Filtered
            )
        end
    ),
    ?assert(proper:quickcheck(Property, [{numtests, 256}, quiet])).

route_precedence_and_eligibility_test_() ->
    {timeout, 120, fun route_precedence_and_eligibility/0}.

route_precedence_and_eligibility() ->
    Generator = proper_types:tuple([
        proper_types:boolean(),
        proper_types:boolean(),
        proper_types:boolean(),
        proper_types:integer(1, 1000)
    ]),
    Property = proper:forall(Generator, fun({AllowA, AllowB, VisitedA, Draw}) ->
        Peers = [
            #{id => <<"a">>, origin_host => <<"a.example.net">>},
            #{id => <<"b">>, origin_host => <<"b.example.net">>}
        ],
        Routes = [
            #{
                realm => <<"home.example">>,
                application_id => 16777216,
                peers => [
                    #{peer_id => <<"a">>, priority => 1, weight => 1},
                    #{peer_id => <<"b">>, priority => 1, weight => 2}
                ]
            }
        ],
        Compiled = opendsc_routing:compile(Routes, Peers, undefined),
        Records =
            case VisitedA of
                true -> [<<"a.example.net">>];
                false -> []
            end,
        Envelope = #{
            realm => <<"home.example">>, host => undefined, records => Records, avps => []
        },
        Eligible =
            [Id || {Id, true} <- [{<<"a">>, AllowA}, {<<"b">>, AllowB}]],
        {ok, Tiers} = opendsc_routing:candidates(
            Envelope, 16777216, Compiled, <<"opendsc.example.net">>
        ),
        case opendsc_routing:select(Tiers, Eligible, Draw) of
            {ok, #{peer_id := Id}} ->
                lists:member(Id, Eligible) andalso (Id =/= <<"a">> orelse not VisitedA);
            false ->
                not AllowB andalso (not AllowA orelse VisitedA)
        end
    end),
    ?assert(proper:quickcheck(Property, [{numtests, 256}, quiet])).

distinct_peer_attempts_are_bounded_test_() ->
    {timeout, 120, fun distinct_peer_attempts_are_bounded/0}.

distinct_peer_attempts_are_bounded() ->
    Generator = proper_types:tuple([
        proper_types:boolean(),
        proper_types:boolean(),
        proper_types:boolean(),
        proper_types:boolean(),
        proper_types:integer(1, 1000)
    ]),
    Property = proper:forall(Generator, fun({A, B, C, D, Draw}) ->
        Ids = [<<"a">>, <<"b">>, <<"c">>, <<"d">>],
        Eligible = [Id || {Id, true} <- lists:zip(Ids, [A, B, C, D])],
        Tiers = [
            [
                #{peer_id => Id, priority => 5 - Index, weight => Index}
             || {Id, Index} <- lists:zip(Ids, lists:seq(1, 4))
            ]
        ],
        Tried = select_distinct(Tiers, Eligible, Draw, []),
        length(Tried) =:= length(Eligible) andalso
            length(Tried) =:= length(lists:usort(Tried)) andalso
            length(Tried) =< length(Ids) andalso
            lists:all(fun(Id) -> lists:member(Id, Eligible) end, Tried)
    end),
    ?assert(proper:quickcheck(Property, [{numtests, 256}, quiet])).

select_distinct(Tiers, Eligible, Draw, Tried) ->
    case opendsc_routing:select(Tiers, Eligible, Draw) of
        {ok, #{peer_id := Id}} ->
            select_distinct(Tiers, lists:delete(Id, Eligible), Draw, [Id | Tried]);
        false ->
            Tried
    end.

-module(opendsc_cx_transit_tests).
-include_lib("eunit/include/eunit.hrl").

absent_designation_defaults_false_test() ->
    {ok, #{peers := [Peer]}, []} = decode(peer()),
    ?assertEqual(false, maps:get(cx_transit, Peer, false)).

true_designation_is_retained_test() ->
    {ok, #{peers := [Peer]}, []} = decode((peer())#{<<"cx_transit">> => true}),
    ?assertEqual(true, maps:get(cx_transit, Peer)).

false_designation_matches_absent_test() ->
    {ok, Absent, []} = decode(peer()),
    {ok, Explicit, []} = decode((peer())#{<<"cx_transit">> => false}),
    ?assertEqual(Absent, Explicit).

non_boolean_designation_rejects_document_test() ->
    lists:foreach(
        fun(Value) ->
            ?assertMatch({error, _}, decode((peer())#{<<"cx_transit">> => Value}))
        end,
        [<<"true">>, 1, null, #{}]
    ).

generic_transit_designation_test() ->
    {ok, Absent, []} = decode(peer()),
    {ok, Explicit, []} = decode((peer())#{<<"transit_agent">> => false}),
    ?assertEqual(Absent, Explicit),
    {ok, #{peers := [Designated]}, []} = decode((peer())#{<<"transit_agent">> => true}),
    ?assertEqual(true, maps:get(transit_agent, Designated)),
    lists:foreach(
        fun(Value) ->
            ?assertMatch({error, _}, decode((peer())#{<<"transit_agent">> => Value}))
        end,
        [<<"true">>, 1, null, #{}]
    ).

decode(Peer) ->
    Document = opendsc_config_test_support:document([Peer]),
    Context = #{
        listener_catalogue => opendsc_config_test_support:catalogue([
            {<<"tcp-primary">>, tcp, [{127, 0, 0, 1}], 3868}
        ]),
        legacy_inbound_listener_map => #{},
        primary_identity => <<"opendsc.example.net">>,
        source => seed
    },
    opendsc_config_schema:decode_operational(Document, Context).

peer() ->
    opendsc_config_test_support:inbound(<<"in">>, <<"tcp-primary">>).

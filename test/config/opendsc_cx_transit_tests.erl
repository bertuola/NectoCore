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
    Document = #{<<"schema_version">> => 1, <<"peers">> => [Peer]},
    opendsc_config_schema:decode_operational(Document, #{source => seed}).

peer() ->
    Legacy = opendsc_config_test_support:inbound(<<"in">>, <<"tcp-primary">>),
    (maps:without([<<"listener_id">>, <<"origin_host">>, <<"origin_realm">>], Legacy))#{
        <<"diameter_host">> => <<"in.example.net">>,
        <<"diameter_realm">> => <<"example.net">>,
        <<"local_port">> => 3868
    }.

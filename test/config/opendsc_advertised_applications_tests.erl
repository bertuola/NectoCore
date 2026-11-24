-module(opendsc_advertised_applications_tests).
-include_lib("eunit/include/eunit.hrl").

absent_list_keeps_relay_advertisement_test() ->
    {ok, #{peers := [Peer]}, []} = decode(peer()),
    ?assertNot(maps:is_key(advertised_applications, Peer)).

proxy_list_is_retained_in_order_test() ->
    Apps = [16777252, 16777251, 16777217, 16777216],
    {ok, #{peers := [Peer]}, []} = decode((peer())#{<<"advertised_applications">> => Apps}),
    ?assertEqual(Apps, maps:get(advertised_applications, Peer)).

application_aliases_and_decimal_strings_are_normalized_test() ->
    Apps = [<<"CX">>, <<"Sh">>, <<"s6a">>, <<"s6D">>, <<"s13">>, <<"slg">>, <<"16777251">>],
    ?assertMatch(
        {error, #{reasons := [#{reason := duplicate_application}]}},
        decode((peer())#{<<"advertised_applications">> => Apps})
    ),
    DistinctApps = [<<"CX">>, <<"Sh">>, <<"s6a">>, <<"s13">>, <<"slg">>],
    {ok, #{peers := [Peer]}, []} =
        decode((peer())#{<<"advertised_applications">> => DistinctApps}),
    ?assertEqual(
        [16777216, 16777217, 16777251, 16777252, 16777255],
        maps:get(advertised_applications, Peer)
    ),
    {ok, #{peers := [NumericPeer]}, []} =
        decode((peer())#{<<"advertised_applications">> => [<<"00016777216">>, 16777217]}),
    ?assertEqual([16777216, 16777217], maps:get(advertised_applications, NumericPeer)).

relay_alias_is_not_an_application_proxy_list_test() ->
    ?assertMatch(
        {error, #{reasons := [#{reason := unsupported_proxy_application}]}},
        decode((peer())#{<<"advertised_applications">> => [<<"ReLaY">>]})
    ).

invalid_lists_reject_document_test() ->
    lists:foreach(
        fun({Value, Reason}) ->
            ?assertMatch(
                {error, #{
                    reasons := [#{field := advertised_applications, reason := Reason}]
                }},
                decode((peer())#{<<"advertised_applications">> => Value}),
                Value
            )
        end,
        [
            {[], invalid_advertised_applications},
            {16777251, invalid_advertised_applications},
            {[16777251, 16777251], duplicate_application},
            {[16#FFFFFFFF], unsupported_proxy_application},
            {[<<"4294967295">>], unsupported_proxy_application},
            {[16777238], unsupported_proxy_application},
            {[<<"unknown">>], invalid_advertised_applications},
            {[<<"4294967296">>], invalid_advertised_applications},
            {[4294967296], invalid_advertised_applications}
        ]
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

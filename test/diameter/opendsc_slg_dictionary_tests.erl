-module(opendsc_slg_dictionary_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

release_19_command_and_avp_metadata_test() ->
    Module = opendsc_slg_r19,
    ?assertEqual(16777255, Module:id()),
    ?assertEqual({8388620, 16#C0, 16777255}, Module:msg_header('Provide-Location-Request')),
    ?assertEqual({8388620, 16#40, 16777255}, Module:msg_header('Provide-Location-Answer')),
    ?assertEqual({8388621, 16#C0, 16777255}, Module:msg_header('Location-Report-Request')),
    ?assertEqual({8388621, 16#40, 16777255}, Module:msg_header('Location-Report-Answer')),
    lists:foreach(
        fun({Name, Header, Type}) ->
            ?assertEqual(Header, Module:avp_header(Name)),
            {Code, _, Vendor} = Header,
            ?assertEqual({Name, Type}, Module:avp_name(Code, Vendor))
        end,
        [
            {'Session-Id', {263, 16#40, undefined}, 'UTF8String'},
            {'DRMP', {301, 0, undefined}, 'Enumerated'},
            {'Proxy-Info', {284, 16#40, undefined}, 'Grouped'},
            {'Proxy-Host', {280, 16#40, undefined}, 'DiameterIdentity'},
            {'Proxy-State', {33, 16#40, undefined}, 'OctetString'},
            {'Supported-Features', {628, 16#80, 10415}, 'Grouped'},
            {'LCS-Client-Type', {1241, 16#C0, 10415}, 'Enumerated'},
            {'Location-Estimate', {1242, 16#C0, 10415}, 'OctetString'},
            {'Serving-Node', {2401, 16#C0, 10415}, 'Grouped'},
            {'GMLC-Address', {2405, 16#80, 10415}, 'Address'},
            {'SLg-Location-Type', {2500, 16#C0, 10415}, 'Enumerated'},
            {'LCS-QoS', {2504, 16#C0, 10415}, 'Grouped'},
            {'Supported-GAD-Shapes', {2510, 16#C0, 10415}, 'Unsigned32'},
            {'Velocity-Estimate', {2515, 16#C0, 10415}, 'OctetString'},
            {'ECGI', {2517, 16#C0, 10415}, 'OctetString'},
            {'Civic-Address', {2556, 16#80, 10415}, 'UTF8String'}
        ]
    ).

command_and_group_cardinality_test() ->
    Module = opendsc_slg_r19,
    ?assertEqual(1, Module:avp_arity('Provide-Location-Request', 'Destination-Host')),
    ?assertEqual(1, Module:avp_arity('Provide-Location-Request', 'LCS-EPS-Client-Name')),
    ?assertEqual({0, 1}, Module:avp_arity('Provide-Location-Request', 'LCS-QoS')),
    ?assertEqual({0, '*'}, Module:avp_arity('Provide-Location-Request', 'Supported-Features')),
    ?assertEqual({1, 10}, Module:avp_arity('Area-Definition', 'Area')),
    ?assertEqual({0, 240}, Module:avp_arity('Area-Definition', 'Additional-Area')),
    ?assertEqual(1, Module:avp_arity('LCS-Privacy-Check-Session', 'LCS-Privacy-Check')),
    ?assertEqual({1, 20}, Module:avp_arity('Reporting-PLMN-List', 'PLMN-ID-List')).

release_19_handover_to_5gc_event_is_value_seven_test() ->
    with_diameter(fun() ->
        Request = [
            'Location-Report-Request'
            | #{
                'Session-Id' => <<"mme.example.net;slg;handover">>,
                'Auth-Session-State' => 1,
                'Origin-Host' => <<"mme.example.net">>,
                'Origin-Realm' => <<"example.net">>,
                'Destination-Host' => <<"gmlc.example.net">>,
                'Destination-Realm' => <<"example.net">>,
                'Location-Event' => 7
            }
        ],
        #diameter_packet{bin = Wire} = diameter_codec:encode(opendsc_slg_r19, Request),
        #diameter_packet{avps = Decoded} = diameter_codec:decode(opendsc_slg_r19, Wire),
        ?assertMatch(
            [#diameter_avp{value = 7}],
            [Avp || Avp = #diameter_avp{name = 'Location-Event'} <- Decoded]
        )
    end).

location_answer_round_trip_test() ->
    with_diameter(fun() ->
        Features = group(628, 10415, [
            avp(629, 10415, <<1:32>>),
            avp(630, 10415, <<1:32>>)
        ]),
        ServingNode = group(2401, 10415, [
            avp(2402, 10415, <<"mme.example.net">>)
        ]),
        Avps = [
            avp(263, undefined, <<"gmlc.example.net;slg;1">>),
            avp(277, undefined, <<1:32>>),
            avp(264, undefined, <<"mme.example.net">>),
            avp(296, undefined, <<"example.net">>),
            avp(268, undefined, <<2001:32>>),
            avp(1242, 10415, <<1, 2, 3, 4>>),
            avp(2515, 10415, <<5, 6, 7, 8>>),
            avp(2517, 10415, <<9, 10, 11, 12>>),
            avp(2556, 10415, <<"synthetic-civic-address">>),
            ServingNode,
            Features
        ],
        #diameter_packet{bin = Wire} = diameter_codec:encode(
            opendsc_slg_r19, [header(8388620, false) | Avps]
        ),
        #diameter_packet{errors = [], avps = Decoded} = diameter_codec:decode(
            opendsc_slg_r19, Wire
        ),
        ?assertEqual(
            [<<"synthetic-civic-address">>],
            [
                Value
             || #diameter_avp{code = 2556, vendor_id = 10415, data = Value} <- Decoded
            ]
        ),
        ?assertEqual(1, count_code(1242, Decoded)),
        ?assertEqual(1, count_code(2515, Decoded)),
        ?assertEqual(1, count_code(2517, Decoded))
    end).

provide_location_request_round_trip_test() ->
    with_diameter(fun() ->
        ClientName = group(2501, 10415, [
            avp(1238, 10415, <<"synthetic-gmlc">>)
        ]),
        Qos = group(2504, 10415, [
            avp(2523, 10415, <<0:32>>),
            avp(2505, 10415, <<10:32>>)
        ]),
        Features = group(628, 10415, [
            avp(629, 10415, <<1:32>>),
            avp(630, 10415, <<1:32>>)
        ]),
        Avps = [
            avp(263, undefined, <<"gmlc.example.net;slg;2">>),
            avp(277, undefined, <<1:32>>),
            avp(264, undefined, <<"gmlc.example.net">>),
            avp(296, undefined, <<"example.net">>),
            avp(293, undefined, <<"mme.example.net">>),
            avp(283, undefined, <<"example.net">>),
            avp(2500, 10415, <<0:32>>),
            ClientName,
            avp(1241, 10415, <<0:32>>),
            Qos,
            Features
        ],
        #diameter_packet{bin = Wire} = diameter_codec:encode(
            opendsc_slg_r19, [header(8388620, true) | Avps]
        ),
        #diameter_packet{errors = [], avps = Decoded} = diameter_codec:decode(
            opendsc_slg_r19, Wire
        ),
        ?assertEqual(1, count_code(2504, Decoded)),
        ?assertEqual(1, count_code(628, Decoded))
    end).

header(Command, IsRequest) ->
    #diameter_header{
        version = 1,
        cmd_code = Command,
        application_id = 16777255,
        hop_by_hop_id = 1,
        end_to_end_id = 2,
        is_request = IsRequest,
        is_proxiable = true
    }.

avp(Code, Vendor, Data) ->
    #diameter_avp{code = Code, vendor_id = Vendor, data = Data}.

group(Code, Vendor, Children) ->
    #diameter_avp{code = Code, vendor_id = Vendor, type = 'Grouped', data = Children}.

count_code(Code, Avps) ->
    length([ok || #diameter_avp{code = AvpCode} <- lists:flatten(Avps), AvpCode =:= Code]).

with_diameter(Fun) ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Fun()
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

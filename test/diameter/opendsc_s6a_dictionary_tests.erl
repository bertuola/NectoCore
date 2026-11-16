-module(opendsc_s6a_dictionary_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

release_19_command_and_avp_headers_test() ->
    Module = opendsc_s6a_r19,
    ?assertEqual(16777251, Module:id()),
    assert_command_inventory(Module),
    ?assertEqual({1624, 128, 10415}, Module:avp_header('Area-Scope')),
    ?assertEqual({1623, 128, 10415}, Module:avp_header('Job-Type')),
    ?assertEqual(
        {3708, 192, 10415},
        Module:avp_header('Authorized-Discovery-Range')
    ),
    ?assertEqual(
        {1707, 128, 10415},
        Module:avp_header('Ethernet-PDN-Type-Indicator')
    ),
    ?assertEqual(
        {0, 1},
        Module:avp_arity('APN-Configuration', 'Ethernet-PDN-Type-Indicator')
    ),
    ?assertEqual(
        {0, 1},
        Module:avp_arity('APN-Configuration-Profile', 'Third-Context-Identifier')
    ),
    assert_reused_avp_headers(Module),
    ?assertEqual({'Monitoring-Type', 'Unsigned32'}, Module:avp_name(3127, 10415)),
    ?assertEqual({'MONTE-Location-Type', 'Unsigned32'}, Module:avp_name(3136, 10415)),
    ?assertEqual({'Accuracy', 'Unsigned32'}, Module:avp_name(3137, 10415)),
    ?assertEqual({621, 0, undefined}, Module:avp_header('OC-Supported-Features')),
    ?assertEqual({623, 0, undefined}, Module:avp_header('OC-OLR')),
    ?assertEqual({622, 0, undefined}, rfc7683_oc:avp_header('OC-Feature-Vector')),
    ?assertEqual({624, 0, undefined}, rfc7683_oc:avp_header('OC-Sequence-Number')),
    ?assertEqual({625, 0, undefined}, rfc7683_oc:avp_header('OC-Validity-Duration')),
    ?assertEqual({626, 0, undefined}, rfc7683_oc:avp_header('OC-Report-Type')),
    ?assertEqual(
        {627, 0, undefined},
        rfc7683_oc:avp_header('OC-Reduction-Percentage')
    ),
    ?assertEqual({650, 0, undefined}, Module:avp_header('Load')),
    ?assertEqual({651, 0, undefined}, rfc8583:avp_header('Load-Type')),
    ?assertEqual({652, 0, undefined}, rfc8583:avp_header('Load-Value')),
    ?assertEqual({649, 0, undefined}, rfc8583:avp_header('SourceID')),
    ?assertEqual({486, 0, undefined}, Module:avp_header('MIP6-Agent-Info')),
    ?assertEqual(
        {334, 64, undefined},
        rfc4004_mip:avp_header('MIP-Home-Agent-Address')
    ),
    ?assertEqual(
        {348, 64, undefined},
        rfc4004_mip:avp_header('MIP-Home-Agent-Host')
    ),
    ?assertEqual(
        {'MIP-Home-Agent-Host', 'Grouped'},
        rfc4004_mip:avp_name(348, undefined)
    ),
    ?assertEqual({125, 0, undefined}, Module:avp_header('MIP6-Home-Link-Prefix')).

qos_enumerated_values_decode_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Request = opendsc_s6a_peer:request(316, 223, 323, false),
        Avps = [
            Avp
         || Avp <- Request#diameter_packet.avps,
            Avp#diameter_avp.code =/= 9999
        ],
        Qcis = [
            #diameter_avp{
                code = 1028,
                vendor_id = 10415,
                data = <<Value:32>>,
                is_mandatory = false
            }
         || Value <- [1, 75]
        ],
        Wire = opendsc_s6a_peer:encode(Request#diameter_packet{avps = Avps ++ Qcis}),
        #diameter_packet{avps = DecodedAvps} = diameter_codec:decode(opendsc_s6a_r19, Wire),
        ?assertEqual(
            [
                {<<1:32>>, 1, 'Enumerated'},
                {<<75:32>>, 75, 'Enumerated'}
            ],
            [
                {Avp#diameter_avp.data, Avp#diameter_avp.value, Avp#diameter_avp.type}
             || Avp <- opendsc_s6a_peer:values(
                    1028,
                    #diameter_packet{avps = DecodedAvps}
                )
            ]
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

monitoring_unsigned32_wire_decode_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Request = opendsc_s6a_peer:request(316, 223, 323, false),
        lists:foreach(
            fun(Code) ->
                Avp = #diameter_avp{
                    code = Code,
                    vendor_id = 10415,
                    data = <<16#FFFFFFFF:32>>,
                    is_mandatory = false
                },
                Wire = opendsc_s6a_peer:encode(
                    Request#diameter_packet{avps = Request#diameter_packet.avps ++ [Avp]}
                ),
                #diameter_packet{errors = [], avps = Decoded} =
                    diameter_codec:decode(opendsc_s6a_r19, Wire),
                [DecodedAvp] = opendsc_s6a_peer:values(Code, #diameter_packet{avps = Decoded}),
                ?assertEqual('Unsigned32', DecodedAvp#diameter_avp.type),
                ?assertEqual(16#FFFFFFFF, DecodedAvp#diameter_avp.value)
            end,
            [3115, 3119, 3139, 3140, 3153, 3162, 3168]
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

drmp_enum_values_decode_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Request = opendsc_s6a_peer:request(316, 223, 323, false),
        lists:foreach(
            fun(Value) ->
                Drmp = #diameter_avp{
                    code = 301,
                    data = <<Value:32>>,
                    is_mandatory = false
                },
                Wire = opendsc_s6a_peer:encode(
                    Request#diameter_packet{avps = Request#diameter_packet.avps ++ [Drmp]}
                ),
                #diameter_packet{errors = [], avps = DecodedAvps} =
                    diameter_codec:decode(opendsc_s6a_r19, Wire),
                ?assertEqual(
                    [<<Value:32>>],
                    [
                        Avp#diameter_avp.data
                     || Avp <- opendsc_s6a_peer:values(
                            301,
                            #diameter_packet{avps = DecodedAvps}
                        )
                    ]
                )
            end,
            lists:seq(0, 15)
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

production_dictionary_decodes_proxy_envelopes_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        lists:foreach(
            fun({Command, RatType}) ->
                Request0 = opendsc_s6a_peer:request(Command, 223, 323, false),
                Request =
                    case RatType of
                        undefined ->
                            Request0;
                        _ ->
                            Request0#diameter_packet{
                                avps = [
                                    case Avp of
                                        #diameter_avp{code = 1032} ->
                                            Avp#diameter_avp{data = <<RatType:32>>};
                                        _ ->
                                            Avp
                                    end
                                 || Avp <- Request0#diameter_packet.avps
                                ]
                            }
                    end,
                Wire = opendsc_s6a_peer:encode(Request),
                #diameter_packet{errors = [], avps = Avps} =
                    diameter_codec:decode(opendsc_s6a_r19, Wire),
                ?assertEqual(
                    2,
                    length(
                        opendsc_s6a_peer:values(284, #diameter_packet{avps = Avps})
                    )
                )
            end,
            [{316, 1000}, {316, 1004}, {318, undefined}]
        ),
        Request = opendsc_s6a_peer:request(316, 224, 324, false),
        WithoutRat = Request#diameter_packet{
            avps = [
                Avp
             || Avp <- Request#diameter_packet.avps,
                Avp#diameter_avp.code =/= 1032
            ]
        },
        Wire = opendsc_s6a_peer:encode(WithoutRat),
        #diameter_packet{
            errors = [{5005, #diameter_avp{code = 1032, vendor_id = 10415}}]
        } = diameter_codec:decode(opendsc_s6a_r19, Wire)
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

assert_reused_avp_headers(Module) ->
    Headers = [
        {'Visited-Network-Identifier', {600, 128, 10415}},
        {'GMLC-Address', {2405, 128, 10415}},
        {'User-CSG-Information', {2319, 128, 10415}},
        {'ProSe-Subscription-Data', {3701, 128, 10415}},
        {'SCEF-Reference-ID', {3124, 128, 10415}},
        {'SCEF-ID', {3125, 128, 10415}},
        {'AESE-Communication-Pattern', {3113, 128, 10415}},
        {'Communication-Pattern-Set', {3114, 128, 10415}},
        {'Monitoring-Event-Configuration', {3122, 128, 10415}},
        {'Monitoring-Event-Report', {3123, 128, 10415}},
        {'UE-Reachability-Configuration', {3129, 128, 10415}},
        {'eNodeB-ID', {4008, 128, 10415}},
        {'SCEF-Reference-ID-for-Deletion', {3126, 128, 10415}},
        {'Monitoring-Type', {3127, 128, 10415}},
        {'Maximum-Number-of-Reports', {3128, 128, 10415}},
        {'Monitoring-Duration', {3130, 128, 10415}},
        {'Charged-Party', {857, 128, 10415}},
        {'Location-Information-Configuration', {3135, 128, 10415}},
        {'Reachability-Type', {3132, 128, 10415}},
        {'Maximum-Response-Time', {3134, 128, 10415}},
        {'Reachability-Information', {3140, 128, 10415}},
        {'Reachability-Cause', {4325, 128, 10415}},
        {'Monitoring-Event-Config-Status', {3142, 128, 10415}},
        {'Supported-Services', {3143, 128, 10415}},
        {'Supported-Monitoring-Events', {3144, 128, 10415}},
        {'DRMP', {301, 0, undefined}},
        {'Reference-ID-Validity-Time', {3148, 128, 10415}},
        {'Maximum-UE-Availability-Time', {3329, 128, 10415}},
        {'Extended-eNodeB-ID', {4013, 128, 10415}},
        {'External-Identifier', {3111, 128, 10415}},
        {'Loss-Of-Connectivity-Reason', {3162, 128, 10415}},
        {'Active-Time', {4324, 128, 10415}},
        {'Idle-Status-Indication', {4322, 128, 10415}},
        {'MTC-Provider-Info', {3178, 128, 10415}},
        {'Traffic-Profile', {3183, 128, 10415}},
        {'PDN-Connectivity-Status-Configuration', {3180, 128, 10415}},
        {'PDN-Connectivity-Status-Report', {3181, 128, 10415}},
        {'Battery-Indicator', {3185, 128, 10415}},
        {'SCEF-Reference-ID-Ext', {3186, 128, 10415}},
        {'SCEF-Reference-ID-for-Deletion-Ext', {3187, 128, 10415}},
        {'RAT-Type', {1032, 192, 10415}}
    ],
    lists:foreach(
        fun({Name, Header}) ->
            ?assertEqual(Header, Module:avp_header(Name))
        end,
        Headers
    ).

assert_command_inventory(Module) ->
    Commands = [
        {316, 'ULR', 'ULA'},
        {317, 'CLR', 'CLA'},
        {318, 'AIR', 'AIA'},
        {319, 'IDR', 'IDA'},
        {320, 'DSR', 'DSA'},
        {321, 'PUR', 'PUA'},
        {322, 'RSR', 'RSA'},
        {323, 'NOR', 'NOA'}
    ],
    lists:foreach(
        fun({Code, Request, Answer}) ->
            ?assertEqual({Code, 192, 16777251}, Module:msg_header(Request)),
            ?assertEqual({Code, 64, 16777251}, Module:msg_header(Answer)),
            ?assertEqual(Request, Module:msg_name(Code, true)),
            ?assertEqual(Answer, Module:msg_name(Code, false))
        end,
        Commands
    ).

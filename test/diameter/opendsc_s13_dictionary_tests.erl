-module(opendsc_s13_dictionary_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

release_19_command_and_avp_headers_test() ->
    Module = opendsc_s13_r19,
    ?assertEqual(16777252, Module:id()),
    ?assertEqual({324, 192, 16777252}, Module:msg_header('ECR')),
    ?assertEqual({324, 64, 16777252}, Module:msg_header('ECA')),
    ?assertEqual({1401, 192, 10415}, Module:avp_header('Terminal-Information')),
    ?assertEqual({1402, 192, 10415}, Module:avp_header('IMEI')),
    ?assertEqual({1403, 192, 10415}, Module:avp_header('Software-Version')),
    ?assertEqual({1445, 192, 10415}, Module:avp_header('Equipment-Status')),
    ?assertEqual({277, 64, undefined}, Module:avp_header('Auth-Session-State')),
    ?assert(lists:member({'Terminal-Information', 1}, Module:avp_arity('ECR'))),
    ?assertEqual(1, Module:avp_arity('Terminal-Information', 'IMEI')),
    ?assertEqual({0, 1}, Module:avp_arity('Terminal-Information', 'Software-Version')),
    ?assertEqual(0, Module:avp_arity('Terminal-Information', '3GPP2-MEID')),
    ?assertEqual(1, Module:avp_arity('Experimental-Result', 'Vendor-Id')),
    ?assertEqual(1, Module:avp_arity('Experimental-Result', 'Experimental-Result-Code')),
    ?assertEqual(
        [<<0:32>>, <<1:32>>, <<2:32>>],
        [Module:enumerated_avp(encode, 'Equipment-Status', Value) || Value <- [0, 1, 2]]
    ).

equipment_status_wire_values_test() ->
    with_diameter(fun() ->
        lists:foreach(
            fun(Value) ->
                Status = #diameter_avp{
                    code = 1445,
                    vendor_id = 10415,
                    data = <<Value:32>>,
                    is_mandatory = true
                },
                Wire = encode_packet(false, [
                    base_avp(263, <<"eir.example.net;s13-dictionary">>),
                    base_avp(277, <<1:32>>),
                    base_avp(264, <<"eir.example.net">>),
                    base_avp(296, <<"example.net">>),
                    base_avp(268, <<2001:32>>),
                    Status
                ]),
                #diameter_packet{errors = [], avps = Avps} =
                    diameter_codec:decode(opendsc_s13_r19, Wire),
                [Decoded] = [opendsc_routing:header(Avp) || Avp <- Avps, Avp#diameter_avp.code =:= 1445],
                ?assertEqual(<<Value:32>>, Decoded#diameter_avp.data),
                ?assertEqual(Value, Decoded#diameter_avp.value),
                ?assertEqual('Enumerated', Decoded#diameter_avp.type),
                ?assertEqual(Value, opendsc_s13_r19:enumerated_avp(
                    decode, 'Equipment-Status', <<Value:32>>
                ))
            end,
            [0, 1, 2]
        )
    end).

terminal_information_wire_group_test() ->
    with_diameter(fun() ->
        Imei = #diameter_avp{
            code = 1402,
            vendor_id = 10415,
            data = <<"12345678901234">>,
            is_mandatory = true
        },
        SoftwareVersion = #diameter_avp{
            code = 1403,
            vendor_id = 10415,
            data = <<"01">>,
            is_mandatory = true
        },
        TerminalInformation = #diameter_avp{
            code = 1401,
            vendor_id = 10415,
            data = encode_group([Imei, SoftwareVersion]),
            is_mandatory = true
        },
        Wire = encode_packet(true, [
            base_avp(263, <<"mme.example.net;s13-dictionary">>),
            base_avp(277, <<1:32>>),
            base_avp(264, <<"mme.example.net">>),
            base_avp(296, <<"example.net">>),
            base_avp(283, <<"eir.example.net">>),
            base_avp(293, <<"eir.example.net">>),
            TerminalInformation
        ]),
        #diameter_packet{errors = [], avps = Avps} =
            diameter_codec:decode(opendsc_s13_r19, Wire),
        [DecodedGroup] = [
            Header
         || Avp <- Avps,
            Header <- [opendsc_routing:header(Avp)],
            Header#diameter_avp.code =:= 1401,
            Header#diameter_avp.vendor_id =:= 10415
        ],
        ?assertEqual('Terminal-Information', DecodedGroup#diameter_avp.name),
        ?assertEqual('Grouped', DecodedGroup#diameter_avp.type),
        ?assertEqual(1, opendsc_s13_r19:avp_arity('Terminal-Information', 'IMEI'))
    end).

s6a_dictionary_remains_unchanged_test() ->
    ?assertEqual({316, 192, 16777251}, opendsc_s6a_r19:msg_header('ULR')),
    ?assertEqual({1401, 192, 10415}, opendsc_s6a_r19:avp_header('Terminal-Information')),
    ?assertEqual({0, 1}, opendsc_s6a_r19:avp_arity('Terminal-Information', '3GPP2-MEID')),
    ?assertEqual(
        <<0:32>>,
    opendsc_s6a_r19:enumerated_avp(encode, 'Equipment-Status', 0)
    ).

encode_packet(IsRequest, Avps) ->
    Header = #diameter_header{
        version = 1,
        cmd_code = 324,
        application_id = 16777252,
        hop_by_hop_id = 1,
        end_to_end_id = 2,
        is_request = IsRequest,
        is_proxiable = true
    },
    #diameter_packet{bin = Wire} = diameter_codec:encode(opendsc_s13_r19, [Header | Avps]),
    Wire.

encode_group(Avps) ->
    #diameter_packet{bin = Wire} = diameter_codec:encode(
        opendsc_s13_r19,
        [#diameter_header{
            version = 1,
            cmd_code = 324,
            application_id = 16777252,
            hop_by_hop_id = 1,
            end_to_end_id = 2,
            is_request = true,
            is_proxiable = true
        } | Avps]
    ),
    <<_:20/binary, Body/binary>> = Wire,
    Body.

base_avp(Code, Data) ->
    #diameter_avp{code = Code, data = Data, is_mandatory = true}.

with_diameter(Fun) ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Fun()
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

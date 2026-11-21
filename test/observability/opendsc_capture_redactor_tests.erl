-module(opendsc_capture_redactor_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

authentication_material_is_zeroed_with_same_length_in_every_mode_test() ->
    with_diameter(fun() ->
        lists:foreach(
            fun(Mode) ->
                Wire = aia_wire([
                    grouped(1413, [
                        grouped(1414, [
                            avp(1447, <<"random-challenge">>),
                            avp(1448, <<"expected-response">>),
                            avp(1449, <<"auth-token">>),
                            avp(1450, <<"session-key">>)
                        ])
                    ])
                ]),
                {ok, Redacted} = opendsc_capture_redactor:redact(opendsc_s6a, Wire, Mode),
                ?assertEqual(byte_size(Wire), byte_size(Redacted)),
                #diameter_packet{errors = []} = diameter_codec:decode(opendsc_s6a, Redacted),
                [AuthInfo] = avp_values(1413, Redacted),
                [Vector] = avp_stream_values(1414, AuthInfo),
                lists:foreach(
                    fun({Code, Expected}) ->
                        [Sensitive] = avp_stream_values(Code, Vector),
                        ?assertEqual(byte_size(Expected), byte_size(Sensitive)),
                        ?assertEqual(binary:copy(<<0>>, byte_size(Expected)), Sensitive)
                    end,
                    [
                        {1447, <<"random-challenge">>},
                        {1448, <<"expected-response">>},
                        {1449, <<"auth-token">>},
                        {1450, <<"session-key">>}
                    ]
                )
            end,
            [masked, unmasked_subscriber_ids]
        )
    end).

default_mode_masks_subscriber_ids_and_unmasked_mode_preserves_them_test() ->
    with_diameter(fun() ->
        Wire = ulr_wire(<<"001010123456789">>),
        {ok, Masked} = opendsc_capture_redactor:redact(opendsc_s6a, Wire, masked),
        {ok, Unmasked} =
            opendsc_capture_redactor:redact(opendsc_s6a, Wire, unmasked_subscriber_ids),
        #diameter_packet{errors = []} = diameter_codec:decode(opendsc_s6a, Masked),
        #diameter_packet{errors = []} = diameter_codec:decode(opendsc_s6a, Unmasked),
        [MaskedUser] = avp_values(1, Masked),
        [UnmaskedUser] = avp_values(1, Unmasked),
        ?assertEqual(byte_size(<<"001010123456789">>), byte_size(MaskedUser)),
        ?assertNotEqual(<<"001010123456789">>, MaskedUser),
        ?assertEqual(<<"001010123456789">>, UnmaskedUser)
    end).

proxy_state_is_preserved_in_captured_relay_packets_test() ->
    with_diameter(fun() ->
        ProxyInfo = #diameter_avp{
            code = 284,
            vendor_id = undefined,
            type = 'Grouped',
            data = [
                #diameter_avp{
                    code = 280,
                    vendor_id = undefined,
                    data = <<"proxy.example.net">>,
                    is_mandatory = false
                },
                #diameter_avp{
                    code = 33,
                    vendor_id = undefined,
                    data = <<"proxy-state-marker">>,
                    is_mandatory = false
                }
            ],
            is_mandatory = false
        },
        Wire = ulr_wire(<<"001010123456789">>, [ProxyInfo]),
        {ok, Redacted} = opendsc_capture_redactor:redact(opendsc_s6a, Wire, masked),
        ?assertEqual(nomatch, binary:match(Redacted, <<"001010123456789">>)),
        ?assertNotEqual(nomatch, binary:match(Redacted, <<"proxy-state-marker">>)),
        #diameter_packet{errors = []} = diameter_codec:decode(opendsc_s6a, Redacted)
    end).

profile_location_and_ue_network_data_remain_masked_in_unmasked_mode_test() ->
    with_diameter(fun() ->
        Wire = ulr_wire(<<"001010123456789">>, [
            grouped(1400, [
                avp(701, <<"15551234567">>),
                avp(1604, <<"cell-location-marker">>),
                avp(13, <<"profile-marker">>)
            ]),
            avp(30000, <<192, 0, 2, 88>>)
        ]),
        {ok, Masked} = opendsc_capture_redactor:redact(opendsc_s6a, Wire, masked),
        {ok, Unmasked} =
            opendsc_capture_redactor:redact(opendsc_s6a, Wire, unmasked_subscriber_ids),
        #diameter_packet{errors = []} = diameter_codec:decode(opendsc_s6a, Masked),
        #diameter_packet{errors = []} = diameter_codec:decode(opendsc_s6a, Unmasked),
        [MaskedMsisdn] = avp_values(701, Masked),
        [UnmaskedMsisdn] = avp_values(701, Unmasked),
        [MaskedLocation] = avp_values(1604, Masked),
        [UnmaskedLocation] = avp_values(1604, Unmasked),
        [MaskedProfile] = avp_values(13, Masked),
        [UnmaskedProfile] = avp_values(13, Unmasked),
        [MaskedAddress] = avp_values(30000, Masked),
        [UnmaskedAddress] = avp_values(30000, Unmasked),
        ?assertEqual(binary:copy(<<0>>, byte_size(<<"15551234567">>)), MaskedMsisdn),
        ?assertEqual(<<"15551234567">>, UnmaskedMsisdn),
        ?assertEqual(binary:copy(<<0>>, byte_size(<<"cell-location-marker">>)), MaskedLocation),
        ?assertEqual(
            binary:copy(<<0>>, byte_size(<<"cell-location-marker">>)), UnmaskedLocation
        ),
        ?assertEqual(binary:copy(<<0>>, byte_size(<<"profile-marker">>)), MaskedProfile),
        ?assertEqual(binary:copy(<<0>>, byte_size(<<"profile-marker">>)), UnmaskedProfile),
        ?assertEqual(<<0, 0, 0, 0>>, MaskedAddress),
        ?assertEqual(<<0, 0, 0, 0>>, UnmaskedAddress)
    end).

unknown_malformed_and_unclassifiable_messages_fail_closed_test() ->
    with_diameter(fun() ->
        UnknownWire = aia_wire([
            #diameter_avp{
                code = 99999,
                vendor_id = 10415,
                data = <<"unclassified">>,
                is_mandatory = false
            }
        ]),
        ?assertMatch(
            {error, _},
            opendsc_capture_redactor:redact(opendsc_s6a, UnknownWire, masked)
        ),
        ?assertMatch(
            {error, _},
            opendsc_capture_redactor:redact(opendsc_s6a, <<1, 2, 3>>, masked)
        )
    end).

known_but_unclassified_avps_fail_closed_in_both_modes_test() ->
    with_diameter(fun() ->
        Wire = ulr_wire(<<"001010123456789">>, [avp(1729, <<0:32>>)]),
        lists:foreach(
            fun(Mode) ->
                ?assertEqual(
                    {error, unclassifiable_avp},
                    opendsc_capture_redactor:redact(opendsc_s6a, Wire, Mode)
                )
            end,
            [masked, unmasked_subscriber_ids]
        )
    end).

proxy_state_is_redacted_inside_proxy_info_test() ->
    with_diameter(fun() ->
        ProxyState = <<"opaque-private-proxy-state">>,
        ProxyInfo = #diameter_avp{
            code = 284,
            vendor_id = undefined,
            type = 'Grouped',
            data = [
                #diameter_avp{
                    code = 280,
                    vendor_id = undefined,
                    data = <<"proxy.example.net">>
                },
                #diameter_avp{code = 33, vendor_id = undefined, data = ProxyState}
            ]
        },
        Wire = aia_wire([ProxyInfo]),
        {ok, Redacted} = opendsc_capture_redactor:redact(opendsc_s6a, Wire, masked),
        ?assertEqual(byte_size(Wire), byte_size(Redacted)),
        ?assertEqual(
            [binary:copy(<<0>>, byte_size(ProxyState))],
            avp_values(33, Redacted)
        )
    end).

aia_wire(Extra) ->
    Header = header(318, false),
    Avps =
        [
            avp(263, <<"mme.example.net;capture-test">>),
            avp(277, <<1:32>>),
            avp(264, <<"hss.example.net">>),
            avp(296, <<"example.net">>),
            avp(268, <<2001:32>>)
        ] ++ Extra,
    #diameter_packet{bin = Wire, errors = []} =
        diameter_codec:encode(opendsc_s6a, [Header | Avps]),
    Wire.

ulr_wire(UserName) ->
    ulr_wire(UserName, []).

ulr_wire(UserName, Extra) ->
    Header = header(316, true),
    Avps =
        [
            avp(263, <<"mme.example.net;capture-test">>),
            avp(277, <<1:32>>),
            avp(264, <<"mme.example.net">>),
            avp(296, <<"example.net">>),
            avp(283, <<"example.net">>),
            avp(1, UserName),
            avp(1032, <<1004:32>>),
            avp(1405, <<1:32>>),
            avp(1407, <<1, 2, 3>>)
        ] ++ Extra,
    #diameter_packet{bin = Wire, errors = []} =
        diameter_codec:encode(opendsc_s6a, [Header | Avps]),
    Wire.

header(Command, IsRequest) ->
    #diameter_header{
        version = 1,
        cmd_code = Command,
        application_id = 16777251,
        hop_by_hop_id = 1,
        end_to_end_id = 2,
        is_request = IsRequest,
        is_proxiable = true
    }.

avp(Code, Data) ->
    #diameter_avp{
        code = Code,
        vendor_id = vendor_id(Code),
        data = Data,
        is_mandatory = false
    }.

grouped(Code, Children) ->
    #diameter_avp{
        code = Code,
        vendor_id = 10415,
        type = 'Grouped',
        data = Children,
        is_mandatory = false
    }.

avp_values(Code, <<_Header:20/binary, Body/binary>>) ->
    avp_stream_values(Code, Body);
avp_values(Code, Body) when is_binary(Body) ->
    avp_stream_values(Code, Body).

avp_stream_values(_Code, <<>>) ->
    [];
avp_stream_values(Code, <<AvpCode:32, Flags:8, Length:24, Rest/binary>>) when Length >= 8 ->
    HeaderLength =
        case Flags band 16#80 of
            0 -> 8;
            _ -> 12
        end,
    DataLength = Length - HeaderLength,
    PaddingLength = (4 - (Length rem 4)) rem 4,
    VendorLength = HeaderLength - 8,
    <<_:VendorLength/binary, Data:DataLength/binary, _Padding:PaddingLength/binary, Tail/binary>> =
        Rest,
    Matches =
        case AvpCode =:= Code of
            true -> [Data];
            false -> []
        end,
    Nested =
        case AvpCode of
            284 -> avp_stream_values(Code, Data);
            1400 -> avp_stream_values(Code, Data);
            1413 -> avp_stream_values(Code, Data);
            1414 -> avp_stream_values(Code, Data);
            _ -> []
        end,
    Matches ++ Nested ++ avp_stream_values(Code, Tail).

vendor_id(Code) when
    Code =:= 1;
    Code =:= 263;
    Code =:= 264;
    Code =:= 268;
    Code =:= 277;
    Code =:= 283;
    Code =:= 296
->
    undefined;
vendor_id(_) ->
    10415.

with_diameter(Fun) ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Fun()
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

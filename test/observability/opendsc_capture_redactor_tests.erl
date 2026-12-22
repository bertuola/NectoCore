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
                {ok, Redacted} = necto_diameter_capture_redactor:redact(opendsc_s6a, Wire, Mode),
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
        {ok, Masked} = necto_diameter_capture_redactor:redact(opendsc_s6a, Wire, masked),
        {ok, Unmasked} =
            necto_diameter_capture_redactor:redact(opendsc_s6a, Wire, unmasked_subscriber_ids),
        #diameter_packet{errors = []} = diameter_codec:decode(opendsc_s6a, Masked),
        #diameter_packet{errors = []} = diameter_codec:decode(opendsc_s6a, Unmasked),
        [MaskedUser] = avp_values(1, Masked),
        [UnmaskedUser] = avp_values(1, Unmasked),
        ?assertEqual(byte_size(<<"001010123456789">>), byte_size(MaskedUser)),
        ?assertNotEqual(<<"001010123456789">>, MaskedUser),
        ?assertEqual(<<"001010123456789">>, UnmaskedUser)
    end).

proxy_state_is_redacted_in_captured_relay_packets_test() ->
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
        {ok, Redacted} = necto_diameter_capture_redactor:redact(opendsc_s6a, Wire, masked),
        ?assertEqual(nomatch, binary:match(Redacted, <<"001010123456789">>)),
        ?assertEqual(nomatch, binary:match(Redacted, <<"proxy-state-marker">>)),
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
        {ok, Masked} = necto_diameter_capture_redactor:redact(opendsc_s6a, Wire, masked),
        {ok, Unmasked} =
            necto_diameter_capture_redactor:redact(opendsc_s6a, Wire, unmasked_subscriber_ids),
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
            necto_diameter_capture_redactor:redact(opendsc_s6a, UnknownWire, masked)
        ),
        ?assertMatch(
            {error, _},
            necto_diameter_capture_redactor:redact(opendsc_s6a, <<1, 2, 3>>, masked)
        )
    end).

known_but_unclassified_avps_fail_closed_in_both_modes_test() ->
    with_diameter(fun() ->
        Wire = ulr_wire(<<"001010123456789">>, [avp(1729, <<0:32>>)]),
        lists:foreach(
            fun(Mode) ->
                ?assertEqual(
                    {error, unclassifiable_avp},
                    necto_diameter_capture_redactor:redact(opendsc_s6a, Wire, Mode)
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
        {ok, Redacted} = necto_diameter_capture_redactor:redact(opendsc_s6a, Wire, masked),
        ?assertEqual(byte_size(Wire), byte_size(Redacted)),
        ?assertEqual(
            [binary:copy(<<0>>, byte_size(ProxyState))],
            avp_values(33, Redacted)
        )
    end).

sh_profile_and_identifiers_follow_capture_policy_test() ->
    with_diameter(fun() ->
        lists:foreach(
            fun({Code, Identifier}) ->
                Wire = sh_pnr_wire(Code, Identifier, []),
                {ok, Masked} = necto_diameter_capture_redactor:redact(opendsc_sh_r19, Wire, masked),
                {ok, Unmasked} =
                    necto_diameter_capture_redactor:redact(opendsc_sh_r19, Wire, unmasked_subscriber_ids),
                lists:foreach(
                    fun(Output) ->
                        ?assertEqual(nomatch, binary:match(Output, <<"private-profile">>)),
                        #diameter_packet{errors = []} = diameter_codec:decode(
                            opendsc_sh_r19, Output
                        )
                    end,
                    [Masked, Unmasked]
                ),
                ?assertEqual(nomatch, binary:match(Masked, Identifier)),
                ?assertNotEqual(nomatch, binary:match(Unmasked, Identifier))
            end,
            [
                {601, <<"sip:subscriber@example.net">>},
                {701, <<"123456789">>},
                {3111, <<"external@example.net">>}
            ]
        )
    end).

sh_unclassified_optional_avp_fails_closed_test() ->
    with_diameter(fun() ->
        Unknown = #diameter_avp{code = 99999, vendor_id = 10415, data = <<"unclassified">>},
        Wire = sh_pnr_wire(601, <<"sip:subscriber@example.net">>, [Unknown]),
        lists:foreach(
            fun(Mode) ->
                ?assertEqual(
                    {error, unclassifiable_avp},
                    necto_diameter_capture_redactor:redact(opendsc_sh_r19, Wire, Mode)
                )
            end,
            [masked, unmasked_subscriber_ids]
        )
    end).

sh_standard_extensions_are_classified_safely_test() ->
    with_diameter(fun() ->
        Peer = #{
            identity => <<"as.example.net">>,
            session_id => <<"sh-capture-standard-extensions">>,
            public_identity => <<"sip:subscriber@example.net">>,
            profile => <<"private-profile">>
        },
        ['UDR' | Fields] = opendsc_sh_peer:request_message(Peer, 'UDR', <<"hss.example.net">>),
        Request = [
            'UDR'
            | Fields#{
                'DRMP' => [1],
                'OC-Supported-Features' => [#{'OC-Feature-Vector' => [1]}],
                'DSAI-Tag' => [<<"private-dsai">>],
                'Call-Reference-Info' => [
                    #{
                        'Call-Reference-Number' => <<"private-call-reference">>,
                        'AS-Number' => <<"private-as-number">>
                    }
                ]
            }
        ],
        #diameter_packet{bin = Wire} = diameter_codec:encode(opendsc_sh_r19, Request),
        Answer = [
            'UDA'
            | #{
                'Session-Id' => <<"sh-capture-standard-extensions">>,
                'Vendor-Specific-Application-Id' => #{
                    'Vendor-Id' => 10415, 'Auth-Application-Id' => [16777217]
                },
                'Auth-Session-State' => 1,
                'Origin-Host' => <<"hss.example.net">>,
                'Origin-Realm' => <<"example.net">>,
                'Result-Code' => [2001],
                'Load' => [
                    #{
                        'Load-Type' => [0],
                        'Load-Value' => [42],
                        'SourceID' => [<<"private-source.example.net">>]
                    }
                ]
            }
        ],
        #diameter_packet{bin = AnswerWire} = diameter_codec:encode(opendsc_sh_r19, Answer),
        lists:foreach(
            fun(Mode) ->
                {ok, Output} = necto_diameter_capture_redactor:redact(opendsc_sh_r19, Wire, Mode),
                lists:foreach(
                    fun(Secret) -> ?assertEqual(nomatch, binary:match(Output, Secret)) end,
                    [<<"private-dsai">>, <<"private-call-reference">>, <<"private-as-number">>]
                ),
                ?assertMatch(
                    #diameter_packet{errors = []}, diameter_codec:decode(opendsc_sh_r19, Output)
                ),
                {ok, AnswerOutput} = necto_diameter_capture_redactor:redact(
                    opendsc_sh_r19, AnswerWire, Mode
                ),
                ?assertEqual(nomatch, binary:match(AnswerOutput, <<"private-source.example.net">>)),
                ?assertMatch(
                    #diameter_packet{errors = []},
                    diameter_codec:decode(opendsc_sh_r19, AnswerOutput)
                )
            end,
            [masked, unmasked_subscriber_ids]
        )
    end).

sh_reviewed_grammar_has_complete_capture_classification_test() ->
    Parents = [
        'UDR',
        'UDA',
        'PUR',
        'PUA',
        'SNR',
        'SNA',
        'PNR',
        'PNA',
        'User-Identity',
        'Supported-Features',
        'Supported-Applications',
        'Repository-Data-ID',
        'Call-Reference-Info',
        'Load',
        'OC-Supported-Features',
        'OC-OLR',
        'Vendor-Specific-Application-Id',
        'Experimental-Result',
        'Proxy-Info'
    ],
    lists:foreach(
        fun(Parent) ->
            lists:foreach(
                fun
                    ({'AVP', _}) ->
                        ok;
                    ({Name, _}) ->
                        {Code, _, Vendor, Type} = sh_capture_metadata(Name),
                        ?assertNotEqual(
                            unclassified,
                            necto_diameter_capture_sh:classify(
                                opendsc_sh_r19, Parent, Code, Vendor, Name, Type
                            )
                        )
                end,
                opendsc_sh_r19:avp_arity(Parent)
            )
        end,
        Parents
    ).

sh_capture_metadata(Name) ->
    Dictionary =
        case lists:member(Name, ['Proxy-Host', 'Proxy-State']) of
            true -> diameter_gen_base_rfc6733;
            false -> opendsc_sh_r19
        end,
    {Code, Flags, Vendor} = Dictionary:avp_header(Name),
    {Name, Type} = Dictionary:avp_name(Code, Vendor),
    {Code, Flags, Vendor, Type}.

sh_reviewed_optional_data_is_protected_in_both_modes_test() ->
    with_diameter(fun() ->
        Peer = #{
            identity => <<"as.example.net">>,
            session_id => <<"sh-capture-test">>,
            public_identity => <<"sip:subscriber@example.net">>,
            profile => <<"unused">>
        },
        ['UDR' | Fields] = opendsc_sh_peer:request_message(Peer, 'UDR', <<"hss.example.net">>),
        Message = [
            'UDR'
            | Fields#{
                'Wildcarded-IMPU' => [<<"sip:private-wildcard@example.net">>],
                'Service-Indication' => [<<"private-service">>],
                'Requested-Domain' => [0]
            }
        ],
        #diameter_packet{bin = Wire} = diameter_codec:encode(opendsc_sh_r19, Message),
        lists:foreach(
            fun(Mode) ->
                {ok, Output} = necto_diameter_capture_redactor:redact(opendsc_sh_r19, Wire, Mode),
                ?assertEqual(nomatch, binary:match(Output, <<"private-service">>)),
                case Mode of
                    masked ->
                        ?assertEqual(nomatch, binary:match(Output, <<"sip:private-wildcard">>));
                    unmasked_subscriber_ids ->
                        ?assertNotEqual(nomatch, binary:match(Output, <<"sip:private-wildcard">>))
                end,
                #diameter_packet{errors = []} = diameter_codec:decode(opendsc_sh_r19, Output)
            end,
            [masked, unmasked_subscriber_ids]
        )
    end).

slg_location_and_subscriber_markers_follow_capture_policy_test() ->
    with_diameter(fun() ->
        ImA = <<"001010123456789">>,
        Msisdn = <<"15551234567">>,
        Imei = <<"356789012345678">>,
        Area = grouped(2535, [
            avp(2536, <<1:32>>),
            avp(2537, <<"synthetic-area-marker">>)
        ]),
        AreaDefinition = grouped(2534, [Area]),
        AreaEvent = grouped(2533, [AreaDefinition]),
        MotionEvent = grouped(2559, [
            avp(2560, <<16#A1, 16#B2, 16#C3, 7>>),
            avp(2561, <<16#A1, 16#B2, 16#C3, 8>>),
            avp(2562, <<16#A1, 16#B2, 16#C3, 9>>),
            avp(2563, <<16#A1, 16#B2, 16#C3, 10>>),
            avp(2564, <<16#A1, 16#B2, 16#C3, 11>>)
        ]),
        Plr = slg_request_wire([
            avp(1, ImA),
            avp(701, Msisdn),
            avp(1402, Imei),
            AreaEvent,
            MotionEvent
        ]),
        CellInfo = grouped(2552, [
            avp(2517, <<"synthetic-nested-ecgi-marker">>),
            avp(2553, <<7:32>>)
        ]),
        Pla = slg_answer_wire([
            avp(1242, <<"synthetic-location-estimate">>),
            avp(2515, <<"synthetic-velocity-estimate">>),
            avp(2517, <<"synthetic-ecgi-marker">>),
            avp(1604, <<"synthetic-cell-global-marker">>),
            avp(1607, <<"synthetic-service-area-marker">>),
            avp(2556, <<"synthetic-civic-address">>),
            CellInfo
        ]),
        ?assertMatch(#diameter_packet{errors = []}, diameter_codec:decode(opendsc_slg_r19, Plr)),
        ?assertMatch(#diameter_packet{errors = []}, diameter_codec:decode(opendsc_slg_r19, Pla)),
        lists:foreach(
            fun(Mode) ->
                {ok, RedactedRequest} =
                    necto_diameter_capture_redactor:redact(opendsc_slg_r19, Plr, Mode),
                {ok, RedactedAnswer} =
                    necto_diameter_capture_redactor:redact(opendsc_slg_r19, Pla, Mode),
                ?assertEqual(byte_size(Plr), byte_size(RedactedRequest)),
                ?assertEqual(byte_size(Pla), byte_size(RedactedAnswer)),
                ?assertMatch(
                    #diameter_packet{errors = []},
                    diameter_codec:decode(opendsc_slg_r19, RedactedRequest)
                ),
                ?assertMatch(
                    #diameter_packet{errors = []},
                    diameter_codec:decode(opendsc_slg_r19, RedactedAnswer)
                ),
                lists:foreach(
                    fun(Marker) ->
                        ?assertEqual(
                            {Marker, nomatch}, {Marker, binary:match(RedactedRequest, Marker)}
                        ),
                        ?assertEqual(
                            {Marker, nomatch}, {Marker, binary:match(RedactedAnswer, Marker)}
                        )
                    end,
                    [
                        <<"synthetic-area-marker">>,
                        <<"synthetic-location-estimate">>,
                        <<"synthetic-velocity-estimate">>,
                        <<"synthetic-ecgi-marker">>,
                        <<"synthetic-nested-ecgi-marker">>,
                        <<"synthetic-cell-global-marker">>,
                        <<"synthetic-service-area-marker">>,
                        <<"synthetic-civic-address">>,
                        <<16#A1, 16#B2, 16#C3, 7>>,
                        <<16#A1, 16#B2, 16#C3, 8>>,
                        <<16#A1, 16#B2, 16#C3, 9>>,
                        <<16#A1, 16#B2, 16#C3, 10>>,
                        <<16#A1, 16#B2, 16#C3, 11>>
                    ]
                ),
                case Mode of
                    masked ->
                        lists:foreach(
                            fun(Marker) ->
                                ?assertEqual(nomatch, binary:match(RedactedRequest, Marker))
                            end,
                            [ImA, Msisdn, Imei]
                        );
                    unmasked_subscriber_ids ->
                        lists:foreach(
                            fun(Marker) ->
                                ?assertNotEqual(nomatch, binary:match(RedactedRequest, Marker))
                            end,
                            [ImA, Msisdn, Imei]
                        )
                end
            end,
            [masked, unmasked_subscriber_ids]
        )
    end).

sh_pnr_wire(IdentityCode, Identifier, Extra) ->
    Header = (header(309, true))#diameter_header{application_id = 16777217},
    App = #diameter_avp{
        code = 260,
        type = 'Grouped',
        data = [
            #diameter_avp{code = 266, data = <<10415:32>>},
            #diameter_avp{code = 258, data = <<16777217:32>>}
        ]
    },
    Identity = grouped(700, [avp(IdentityCode, Identifier)]),
    Avps =
        [
            avp(263, <<"sh;capture-test">>),
            App,
            avp(277, <<1:32>>),
            avp(264, <<"hss.example.net">>),
            avp(296, <<"example.net">>),
            #diameter_avp{code = 293, data = <<"as.example.net">>},
            avp(283, <<"example.net">>),
            Identity,
            avp(702, <<"private-profile">>)
        ] ++ Extra,
    #diameter_packet{bin = Wire, errors = []} =
        diameter_codec:encode(opendsc_sh_r19, [Header | Avps]),
    Wire.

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

slg_request_wire(Extra) ->
    Header = #diameter_header{
        version = 1,
        application_id = 16777255,
        cmd_code = 8388620,
        hop_by_hop_id = 1,
        end_to_end_id = 2,
        is_request = true,
        is_proxiable = true
    },
    ClientName = grouped(2501, [avp(1238, <<"synthetic-gmlc">>)]),
    Avps =
        [
            avp(263, <<"gmlc.example.net;slg;capture">>),
            avp(277, <<1:32>>),
            avp(264, <<"gmlc.example.net">>),
            avp(296, <<"example.net">>),
            #diameter_avp{code = 293, vendor_id = undefined, data = <<"mme.example.net">>},
            avp(283, <<"example.net">>),
            avp(2500, <<0:32>>),
            ClientName,
            avp(1241, <<0:32>>)
        ] ++ Extra,
    #diameter_packet{bin = Wire, errors = []} =
        diameter_codec:encode(opendsc_slg_r19, [Header | Avps]),
    Wire.

slg_answer_wire(Extra) ->
    Header = #diameter_header{
        version = 1,
        application_id = 16777255,
        cmd_code = 8388620,
        hop_by_hop_id = 1,
        end_to_end_id = 2,
        is_request = false,
        is_proxiable = true
    },
    Avps =
        [
            avp(263, <<"gmlc.example.net;slg;capture">>),
            avp(277, <<1:32>>),
            avp(264, <<"mme.example.net">>),
            avp(296, <<"example.net">>),
            avp(268, <<2001:32>>)
        ] ++ Extra,
    #diameter_packet{bin = Wire, errors = []} =
        diameter_codec:encode(opendsc_slg_r19, [Header | Avps]),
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
    Code =:= 293;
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

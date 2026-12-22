-module(opendsc_sh_validation_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

pnr_missing_destination_test() ->
    Packet = #diameter_packet{
        bin = <<1:8, 20:24, 0:8, 309:24, 16777217:32, 1:32, 2:32, 0:32, 0:32>>,
        header = #diameter_header{
            application_id = 16777217,
            cmd_code = 309,
            is_request = true,
            is_error = false
        },
        avps = []
    },
    ?assertMatch({error, _}, necto_diameter_sh_validation:validate(Packet, request)).

packets_without_wire_bytes_test() ->
    Packet = #diameter_packet{header = #diameter_header{application_id = 16777217}},
    ?assertEqual(
        {error, #{result_code => 5015}},
        necto_diameter_sh_validation:validate(Packet, request)
    ).

missing_command_specific_avps_test() ->
    with_diameter(fun() ->
        Base = request_avps(),
        lists:foreach(
            fun({Command, Extra, Missing}) ->
                Packet = packet(Command, Base ++ Extra),
                ?assertMatch(
                    {error, #{result_code := 5005, failed_avp := #diameter_avp{code = Missing}}},
                    necto_diameter_sh_validation:validate(Packet, request)
                )
            end,
            [
                {307, [avp(703, 10415, <<0:32>>)], 702},
                {308, [avp(703, 10415, <<0:32>>)], 705},
                {309, [avp(293, undefined, <<"as.example.net">>)], 702}
            ]
        )
    end).

conditional_access_keys_test() ->
    with_diameter(fun() ->
        Cases = [
            {306, [avp(703, 10415, <<14:32>>), avp(706, 10415, <<0:32>>)], 707},
            {306, [avp(703, 10415, <<14:32>>), avp(707, 10415, <<0:32>>)], 706},
            {306, [avp(703, 10415, <<15:32>>)], 706},
            {308, [avp(703, 10415, <<25:32>>), avp(705, 10415, <<0:32>>)], 712}
        ],
        lists:foreach(
            fun({Command, Extra, Missing}) ->
                Packet = packet(Command, request_avps() ++ Extra),
                lists:foreach(
                    fun(Role) ->
                        {error,
                            #{
                                result_code := 5005,
                                failed_avp := #diameter_avp{
                                    code = Missing, vendor_id = 10415
                                }
                            } = Error} = necto_diameter_sh_validation:validate(Packet, request, Role),
                        ?assertMatch(
                            {ok, #diameter_avp{code = Missing, vendor_id = 10415}},
                            necto_diameter_sh_validation:wire_failed_avp(Packet, Error)
                        ),
                        Valid = packet(
                            Command,
                            request_avps() ++ Extra ++
                                [
                                    avp(Missing, 10415, <<0:32>>)
                                ]
                        ),
                        ?assertEqual(ok, necto_diameter_sh_validation:validate(Valid, request, Role))
                    end,
                    [relay, proxy]
                )
            end,
            Cases
        )
    end).

location_selector_constraints_test() ->
    with_diameter(fun() ->
        Base =
            request_avps() ++
                [
                    avp(703, 10415, <<14:32>>),
                    avp(706, 10415, <<1:32>>),
                    avp(707, 10415, <<1:32>>)
                ],
        lists:foreach(
            fun({Code, Value}) ->
                Packet = packet(306, Base ++ [avp(Code, 10415, <<Value:32>>)]),
                lists:foreach(
                    fun(Role) ->
                        {error, #{result_code := 5004, failed_avp := #diameter_avp{code = Code}} =
                            Error} = necto_diameter_sh_validation:validate(Packet, request, Role),
                        ?assertMatch(
                            {ok, #diameter_avp{code = Code, vendor_id = 10415}},
                            necto_diameter_sh_validation:wire_failed_avp(Packet, Error)
                        )
                    end,
                    [relay, proxy]
                )
            end,
            [{714, 0}, {718, 0}]
        ),
        ?assertEqual(
            ok,
            necto_diameter_sh_validation:validate(
                packet(306, Base ++ [avp(718, 10415, <<1:32>>)]), request
            )
        ),
        Passive = replace(707, avp(707, 10415, <<0:32>>), Base),
        ?assertEqual(
            ok,
            necto_diameter_sh_validation:validate(
                packet(306, Passive ++ [avp(714, 10415, <<0:32>>), avp(718, 10415, <<0:32>>)]),
                request
            )
        )
    end).

repository_and_subscription_access_keys_test() ->
    with_diameter(fun() ->
        Cases = [
            {306, 0, [], 704, <<"service">>},
            {308, 0, [avp(705, 10415, <<0:32>>)], 704, <<"service">>},
            {306, 13, [], 602, <<"sip:as.example.net">>},
            {308, 10, [avp(705, 10415, <<0:32>>)], 708, <<0:32>>},
            {306, 19, [avp(602, 10415, <<"sip:as.example.net">>)], 711, <<"tag">>},
            {308, 19, [avp(705, 10415, <<0:32>>), avp(711, 10415, <<"tag">>)], 602,
                <<"sip:as.example.net">>}
        ],
        lists:foreach(
            fun({Command, Reference, Extra, Missing, Value}) ->
                Base = request_avps() ++ [avp(703, 10415, <<Reference:32>>)] ++ Extra,
                Packet = packet(Command, Base),
                lists:foreach(
                    fun(Role) ->
                        {error,
                            #{
                                result_code := 5005,
                                failed_avp := #diameter_avp{
                                    code = Missing, vendor_id = 10415
                                }
                            } = Error} = necto_diameter_sh_validation:validate(Packet, request, Role),
                        ?assertMatch(
                            {ok, #diameter_avp{code = Missing, vendor_id = 10415}},
                            necto_diameter_sh_validation:wire_failed_avp(Packet, Error)
                        ),
                        ?assertEqual(
                            ok,
                            necto_diameter_sh_validation:validate(
                                packet(Command, Base ++ [avp(Missing, 10415, Value)]), request, Role
                            )
                        )
                    end,
                    [relay, proxy]
                )
            end,
            Cases
        )
    end).

mutually_exclusive_wildcards_test() ->
    with_diameter(fun() ->
        Wildcards = [
            avp(634, 10415, <<"sip:psi@example.net">>),
            avp(636, 10415, <<"sip:impu@example.net">>)
        ],
        Cases = [
            {306, [avp(703, 10415, <<11:32>>)]},
            {307, [avp(703, 10415, <<0:32>>), avp(702, 10415, <<"profile">>)]},
            {308, [avp(703, 10415, <<11:32>>), avp(705, 10415, <<0:32>>)]},
            {309, [avp(293, undefined, <<"as.example.net">>), avp(702, 10415, <<"profile">>)]}
        ],
        lists:foreach(
            fun({Command, Extra}) ->
                Packet = packet(Command, request_avps() ++ Extra ++ Wildcards),
                ?assertMatch(
                    {error, #{result_code := 5004}},
                    necto_diameter_sh_validation:validate(Packet, request)
                )
            end,
            Cases
        )
    end).

malformed_and_duplicate_request_avps_test() ->
    with_diameter(fun() ->
        Identity = group(700, 10415, [avp(601, 10415, <<"sip:test@example.net">>)]),
        Cases = [
            {306, [avp(703, 10415, <<11:32>>), Identity], 5009},
            {306, [avp(703, 10415, <<11>>)], 5004},
            {307, [
                avp(703, 10415, <<0:32>>),
                avp(702, 10415, <<"a">>),
                avp(702, 10415, <<"b">>)
            ], 5009},
            {307, [avp(703, 10415, <<0>>), avp(702, 10415, <<"profile">>)], 5004},
            {308, [
                avp(703, 10415, <<11:32>>),
                avp(705, 10415, <<0:32>>),
                avp(705, 10415, <<0:32>>)
            ], 5009},
            {308, [avp(703, 10415, <<11:32>>), avp(705, 10415, <<0>>)], 5004},
            {309, [
                avp(293, undefined, <<"as.example.net">>),
                avp(702, 10415, <<"a">>),
                avp(702, 10415, <<"b">>)
            ], 5009},
            {309, [
                avp(293, undefined, <<"as.example.net">>),
                avp(702, 10415, <<"profile">>),
                Identity
            ], 5009}
        ],
        lists:foreach(
            fun({Command, Extra, ResultCode}) ->
                Packet = packet(Command, request_avps() ++ Extra),
                lists:foreach(
                    fun(Role) ->
                        ?assertMatch(
                            {error, #{result_code := ResultCode}},
                            necto_diameter_sh_validation:validate(Packet, request, Role)
                        )
                    end,
                    [relay, proxy]
                )
            end,
            Cases
        )
    end).

pnr_unknown_mandatory_avp_test() ->
    with_diameter(fun() ->
        Unknown = (avp(999999, 10415, <<"private-marker">>))#diameter_avp{
            is_mandatory = true
        },
        Packet = packet(
            309,
            request_avps() ++
                [
                    avp(293, undefined, <<"as.example.net">>),
                    avp(702, 10415, <<"profile">>),
                    Unknown
                ]
        ),
        Error = necto_diameter_sh_validation:validate(Packet, request, proxy),
        ?assertMatch({error, #{result_code := 5001}}, Error),
        ?assertEqual(nomatch, binary:match(term_to_binary(Error), <<"private-marker">>)),
        {error, ErrorInfo} = Error,
        ?assertMatch(
            {ok, #diameter_avp{code = 999999, data = <<"private-marker">>}},
            necto_diameter_sh_validation:wire_failed_avp(Packet, ErrorInfo)
        ),
        ?assertEqual(ok, necto_diameter_sh_validation:validate(Packet, request, relay))
    end).

unknown_mandatory_avp_handling_for_each_sh_command_test() ->
    with_diameter(fun() ->
        Unknown = (avp(999999, 10415, <<"private-marker">>))#diameter_avp{
            is_mandatory = true
        },
        Cases = [
            {306, [avp(703, 10415, <<11:32>>)]},
            {307, [avp(703, 10415, <<0:32>>), avp(702, 10415, <<"profile">>)]},
            {308, [avp(703, 10415, <<11:32>>), avp(705, 10415, <<0:32>>)]},
            {309, [avp(293, undefined, <<"as.example.net">>), avp(702, 10415, <<"profile">>)]}
        ],
        lists:foreach(
            fun({Command, Extra}) ->
                Packet = packet(Command, request_avps() ++ Extra ++ [Unknown]),
                ?assertMatch(
                    {error, #{result_code := 5001}},
                    necto_diameter_sh_validation:validate(Packet, request, proxy)
                ),
                ?assertEqual(ok, necto_diameter_sh_validation:validate(Packet, request, relay))
            end,
            Cases
        )
    end).

missing_avp_wire_example_test() ->
    with_diameter(fun() ->
        Packet = packet(309, request_avps() ++ [avp(293, undefined, <<"as.example.net">>)]),
        {error, #{result_code := 5005} = Error} = necto_diameter_sh_validation:validate(Packet, request),
        ?assertMatch(
            {ok, #diameter_avp{code = 702, vendor_id = 10415, is_mandatory = true}},
            necto_diameter_sh_validation:wire_failed_avp(Packet, Error)
        )
    end).

nested_failed_avp_is_recovered_only_from_its_recorded_path_test() ->
    with_diameter(fun() ->
        Secret = <<"nested-private-marker">>,
        Unknown = (avp(999999, 10415, Secret))#diameter_avp{is_mandatory = true},
        Identity = (group(700, 10415, [
            avp(601, 10415, <<"sip:test@example.net">>), Unknown
        ]))#diameter_avp{
            is_mandatory = true
        },
        Packet = packet(
            309,
            replace(700, Identity, request_avps()) ++
                [
                    avp(293, undefined, <<"as.example.net">>),
                    avp(702, 10415, <<"profile">>)
                ]
        ),
        {error, #{result_code := 5001, failed_avp_path := Path} = Error} =
            necto_diameter_sh_validation:validate(Packet, request, proxy),
        ?assertEqual(nomatch, binary:match(term_to_binary(Error), Secret)),
        {ok, Failed} = necto_diameter_sh_validation:wire_failed_avp(Packet, Error),
        ?assertMatch(
            #diameter_avp{code = 700, data = [#diameter_avp{code = 999999, data = Secret}]},
            Failed
        ),
        #diameter_packet{bin = FailureWire} = diameter_codec:encode(
            diameter_gen_base_rfc6733,
            [
                #diameter_header{
                    version = 1,
                    cmd_code = 309,
                    application_id = 16777217,
                    hop_by_hop_id = 1,
                    end_to_end_id = 2,
                    is_request = false,
                    is_proxiable = true,
                    is_error = true
                },
                avp(263, undefined, <<"sh-session">>),
                avp(264, undefined, <<"hss.example.net">>),
                avp(296, undefined, <<"example.net">>),
                avp(268, undefined, <<5001:32>>),
                group(279, undefined, [Failed])
            ]
        ),
        ?assertNotEqual(nomatch, binary:match(FailureWire, Secret)),
        ?assertEqual(nomatch, binary:match(FailureWire, <<"sip:test@example.net">>)),
        ?assertEqual(ok, necto_diameter_sh_validation:validate(Packet, request, relay)),
        #diameter_packet{errors = DecodeErrors} = diameter_codec:decode(
            opendsc_sh_r19, Packet#diameter_packet.bin
        ),
        ?assertEqual(
            [],
            opendsc_diameter_cb:test_relay_protocol_errors(DecodeErrors, opendsc_sh_r19, relay)
        ),
        ?assertEqual(
            {error, unavailable},
            necto_diameter_sh_validation:wire_failed_avp(Packet, Error#{failed_avp_path := [1]})
        ),
        ?assert(length(Path) > 1)
    end).

sh_relay_preserves_unknown_avp_errors_test() ->
    Unknown = {5001, #diameter_avp{code = 999999, name = undefined, is_mandatory = true}},
    Other = {5005, #diameter_avp{code = 700}},
    ?assertEqual(
        [Other],
        opendsc_diameter_cb:test_relay_protocol_errors([Unknown, Other], opendsc_sh_r19, relay)
    ),
    ?assertEqual(
        [Unknown, Other],
        opendsc_diameter_cb:test_relay_protocol_errors([Unknown, Other], opendsc_sh_r19, proxy)
    ).

answer_requires_one_result_test() ->
    with_diameter(fun() ->
        Base = lists:sublist(request_avps(), 5),
        ?assertMatch(
            {error, #{result_code := 5005}},
            necto_diameter_sh_validation:validate(answer(306, Base), answer)
        ),
        ?assertEqual(
            ok,
            necto_diameter_sh_validation:validate(
                answer(306, Base ++ [avp(268, undefined, <<2001:32>>)]), answer
            )
        )
    end).

answer_result_values_test() ->
    with_diameter(fun() ->
        Base = lists:sublist(request_avps(), 5),
        Experimental = group(297, undefined, [
            avp(266, undefined, <<10415:32>>),
            avp(298, undefined, <<5001:32>>)
        ]),
        BadVendor = group(297, undefined, [
            avp(266, undefined, <<999:32>>),
            avp(298, undefined, <<5001:32>>)
        ]),
        Packet = answer(306, Base ++ [Experimental]),
        ?assertEqual(ok, necto_diameter_sh_validation:validate(Packet, answer)),
        lists:foreach(
            fun(Extra) ->
                ?assertMatch(
                    {error, #{result_code := 5004}},
                    necto_diameter_sh_validation:validate(answer(306, Base ++ Extra), answer)
                )
            end,
            [[avp(268, undefined, <<3004:32>>)], [BadVendor]]
        )
    end).

answer_decoder_errors_for_all_commands_test() ->
    with_diameter(fun() ->
        Base = lists:sublist(request_avps(), 5),
        Result = avp(268, undefined, <<2001:32>>),
        Unknown = (avp(999999, 10415, <<"private-marker">>))#diameter_avp{
            is_mandatory = true
        },
        lists:foreach(
            fun(Command) ->
                Duplicate = answer(Command, Base ++ [Result, Result]),
                Malformed = answer(Command, Base ++ [avp(268, undefined, <<1>>)]),
                WithUnknown = answer(Command, Base ++ [Result, Unknown]),
                lists:foreach(
                    fun(Role) ->
                        ?assertMatch(
                            {error, #{result_code := 5009}},
                            necto_diameter_sh_validation:validate(Duplicate, answer, Role)
                        ),
                        ?assertMatch(
                            {error, #{result_code := 5014}},
                            necto_diameter_sh_validation:validate(Malformed, answer, Role)
                        )
                    end,
                    [relay, proxy]
                ),
                ?assertMatch(
                    {error, #{result_code := 5001}},
                    necto_diameter_sh_validation:validate(WithUnknown, answer, proxy)
                ),
                ?assertEqual(ok, necto_diameter_sh_validation:validate(WithUnknown, answer, relay))
            end,
            [306, 307, 308, 309]
        )
    end).

answer_proxiable_flag_test() ->
    with_diameter(fun() ->
        Base = lists:sublist(request_avps(), 5) ++ [avp(268, undefined, <<2001:32>>)],
        lists:foreach(
            fun(Command) ->
                #diameter_packet{bin = <<Prefix:4/binary, Flags:8, Rest/binary>>} =
                    answer(Command, Base),
                Packet = #diameter_packet{bin = <<Prefix/binary, (Flags band 16#BF), Rest/binary>>},
                lists:foreach(
                    fun(Role) ->
                        ?assertMatch(
                            {error, #{result_code := 3008}},
                            necto_diameter_sh_validation:validate(Packet, answer, Role)
                        )
                    end,
                    [relay, proxy]
                )
            end,
            [306, 307, 308, 309]
        )
    end).

protocol_error_answer_test() ->
    with_diameter(fun() ->
        Header = #diameter_header{
            version = 1,
            cmd_code = 306,
            application_id = 16777217,
            hop_by_hop_id = 1,
            end_to_end_id = 2,
            is_request = false,
            is_proxiable = true,
            is_error = true
        },
        Avps = [
            avp(263, undefined, <<"sh-session">>),
            avp(264, undefined, <<"hss.example.net">>),
            avp(296, undefined, <<"example.net">>),
            avp(268, undefined, <<3004:32>>)
        ],
        #diameter_packet{bin = Wire} = diameter_codec:encode(
            diameter_gen_base_rfc6733, [Header | Avps]
        ),
        ?assertEqual(ok, necto_diameter_sh_validation:validate(#diameter_packet{bin = Wire}, answer)),
        <<Prefix:4/binary, Flags:8, Rest/binary>> = Wire,
        ?assertMatch(
            {error, #{result_code := 3008}},
            necto_diameter_sh_validation:validate(
                #diameter_packet{bin = <<Prefix/binary, (Flags band 16#BF), Rest/binary>>},
                answer
            )
        )
    end).

protocol_error_answer_for_unsupported_command_is_rejected_test() ->
    with_diameter(fun() ->
        Header = #diameter_header{
            version = 1,
            cmd_code = 399,
            application_id = 16777217,
            hop_by_hop_id = 1,
            end_to_end_id = 2,
            is_request = false,
            is_proxiable = true,
            is_error = true
        },
        Avps = [
            avp(263, undefined, <<"sh-session">>),
            avp(264, undefined, <<"hss.example.net">>),
            avp(296, undefined, <<"example.net">>),
            avp(268, undefined, <<3004:32>>)
        ],
        #diameter_packet{bin = Wire} = diameter_codec:encode(
            diameter_gen_base_rfc6733, [Header | Avps]
        ),
        ?assertEqual(
            {error, #{result_code => 5011}},
            necto_diameter_sh_validation:validate(#diameter_packet{bin = Wire}, answer)
        )
    end).

wire_version_and_length_test() ->
    with_diameter(fun() ->
        #diameter_packet{bin = <<1, Length:24, Rest/binary>>} =
            packet(
                309,
                request_avps() ++
                    [
                        avp(293, undefined, <<"as.example.net">>),
                        avp(702, 10415, <<"profile">>)
                    ]
            ),
        ?assertMatch(
            {error, _},
            necto_diameter_sh_validation:validate(
                #diameter_packet{bin = <<2, Length:24, Rest/binary>>}, request
            )
        ),
        ?assertMatch(
            {error, _},
            necto_diameter_sh_validation:validate(
                #diameter_packet{bin = <<1, (Length - 4):24, Rest/binary>>}, request
            )
        )
    end).

invalid_application_envelope_test() ->
    with_diameter(fun() ->
        Base = request_avps(),
        InvalidVendor = group(260, undefined, [
            avp(266, undefined, <<999:32>>),
            avp(258, undefined, <<16777217:32>>)
        ]),
        InvalidState = avp(277, undefined, <<0:32>>),
        Extra = [avp(293, undefined, <<"as.example.net">>), avp(702, 10415, <<"profile">>)],
        lists:foreach(
            fun(Avps) ->
                ?assertMatch(
                    {error, #{result_code := 5004}},
                    necto_diameter_sh_validation:validate(packet(309, Avps ++ Extra), request)
                )
            end,
            [
                replace(260, InvalidVendor, Base),
                replace(277, InvalidState, Base)
            ]
        )
    end).

empty_user_identity_is_rejected_test() ->
    with_diameter(fun() ->
        Base = replace(700, group(700, 10415, []), request_avps()),
        Packet = packet(
            309,
            Base ++
                [
                    avp(293, undefined, <<"as.example.net">>),
                    avp(702, 10415, <<"profile">>)
                ]
        ),
        ?assertMatch({error, _}, necto_diameter_sh_validation:validate(Packet, request))
    end).

external_identifier_is_accepted_test() ->
    with_diameter(fun() ->
        Base = replace(
            700,
            group(700, 10415, [avp(3111, 10415, <<"synthetic@example.net">>)]),
            request_avps()
        ),
        Packet = packet(
            309,
            Base ++
                [
                    avp(293, undefined, <<"as.example.net">>),
                    avp(702, 10415, <<"profile">>)
                ]
        ),
        ?assertEqual(ok, necto_diameter_sh_validation:validate(Packet, request))
    end).

request_avps() ->
    [
        avp(263, undefined, <<"sh-session">>),
        group(260, undefined, [
            avp(266, undefined, <<10415:32>>),
            avp(258, undefined, <<16777217:32>>)
        ]),
        avp(277, undefined, <<1:32>>),
        avp(264, undefined, <<"hss.example.net">>),
        avp(296, undefined, <<"example.net">>),
        avp(283, undefined, <<"example.net">>),
        group(700, 10415, [avp(601, 10415, <<"sip:test@example.net">>)])
    ].

packet(Command, Avps) ->
    encode_packet(Command, true, Avps).

answer(Command, Avps) ->
    encode_packet(Command, false, Avps).

encode_packet(Command, Request, Avps) ->
    Header = #diameter_header{
        version = 1,
        cmd_code = Command,
        application_id = 16777217,
        hop_by_hop_id = 1,
        end_to_end_id = 2,
        is_request = Request,
        is_proxiable = true,
        is_error = false
    },
    #diameter_packet{bin = Wire} = diameter_codec:encode(opendsc_sh_r19, [Header | Avps]),
    #diameter_packet{header = Header, bin = Wire}.

avp(Code, Vendor, Data) ->
    #diameter_avp{code = Code, vendor_id = Vendor, data = Data}.

group(Code, Vendor, Children) ->
    #diameter_avp{code = Code, vendor_id = Vendor, type = 'Grouped', data = Children}.

replace(Code, Replacement, Avps) ->
    [
        case Avp#diameter_avp.code of
            Code -> Replacement;
            _ -> Avp
        end
     || Avp <- Avps
    ].

with_diameter(Fun) ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Fun()
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

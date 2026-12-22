-module(opendsc_s6a_validation_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

-define(DICTIONARY, opendsc_s6a_r19).

s6a_command_request_answer_matrix_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        lists:foreach(
            fun({Request, Answer}) ->
                assert_dictionary_valid(Request),
                assert_missing_required(Request),
                assert_dictionary_valid(Answer),
                assert_missing_required(Answer)
            end,
            command_pairs()
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

s6a_requires_no_state_maintained_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        lists:foreach(
            fun({Request, Answer}) ->
                lists:foreach(
                    fun(Command) ->
                        Packet = decode(Command, command_wire(Command)),
                        ?assertEqual(
                            ok, necto_diameter_s6a_validation:validate(Packet, direction(Command))
                        ),
                        Avps = [
                            case Avp of
                                #diameter_avp{code = 277, vendor_id = undefined} ->
                                    Avp#diameter_avp{data = <<0:32>>, value = 0};
                                _ ->
                                    Avp
                            end
                         || Avp <- Packet#diameter_packet.avps
                        ],
                        ?assertMatch(
                            {error, #{
                                result_code := 5004,
                                failed_avp := #diameter_avp{code = 277}
                            }},
                            necto_diameter_s6a_validation:validate(
                                Packet#diameter_packet{avps = Avps, bin = undefined},
                                direction(Command)
                            )
                        )
                    end,
                    [Request, Answer]
                )
            end,
            command_pairs()
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

predecoded_answer_duplicate_results_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Experimental = wire_group('Experimental-Result', [
            wire_avp('Vendor-Id', <<10415:32>>),
            wire_avp('Experimental-Result-Code', <<5001:32>>)
        ]),
        DuplicateExperimental = wire_group('Experimental-Result', [
            wire_avp('Vendor-Id', <<10415:32>>),
            wire_avp('Experimental-Result-Code', <<5002:32>>)
        ]),
        lists:foreach(
            fun({_Request, Answer}) ->
                Packet = decode(Answer, command_wire(Answer)),
                Avps = Packet#diameter_packet.avps,
                [Result] = [
                    Avp
                 || #diameter_avp{code = 268, vendor_id = undefined} = Avp <- Avps
                ],
                DuplicateResult = Result#diameter_avp{data = <<2002:32>>, value = 2002},
                WithoutResult = [
                    Avp
                 || Avp <- Avps,
                    not is_record(Avp, diameter_avp) orelse
                        Avp#diameter_avp.code =/= 268 orelse
                        Avp#diameter_avp.vendor_id =/= undefined
                ],
                lists:foreach(
                    fun({ExtraAvps, FailedAvp}) ->
                        ExpectedAvp = FailedAvp#diameter_avp{value = undefined},
                        ?assertMatch(
                            {error, #{
                                result_code := 5009,
                                failed_avp := ExpectedAvp
                            }},
                            necto_diameter_s6a_validation:validate(
                                Packet#diameter_packet{avps = ExtraAvps, bin = undefined}, answer
                            )
                        )
                    end,
                    [
                        {Avps ++ [DuplicateResult], DuplicateResult},
                        {
                            WithoutResult ++ [Experimental, DuplicateExperimental],
                            DuplicateExperimental
                        },
                        {Avps ++ [Experimental, DuplicateExperimental], DuplicateExperimental}
                    ]
                )
            end,
            command_pairs()
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

s6a_prohibits_session_lifetime_avps_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        lists:foreach(
            fun({Request, Answer}) ->
                lists:foreach(
                    fun(Command) ->
                        lists:foreach(
                            fun(Code) ->
                                lists:foreach(
                                    fun(Flags) ->
                                        Wire = append_session_avp(
                                            command_wire(Command), Code, Flags
                                        ),
                                        Packet = decode(Command, Wire),
                                        ?assertMatch(
                                            {error, #{
                                                result_code := 5008,
                                                failed_avp := #diameter_avp{code = Code}
                                            }},
                                            necto_diameter_s6a_validation:validate(
                                                Packet, direction(Command)
                                            )
                                        )
                                    end,
                                    [0, 64]
                                )
                            end,
                            [27, 291]
                        )
                    end,
                    [Request, Answer]
                )
            end,
            command_pairs()
        ),
        lists:foreach(
            fun(Code) ->
                <<Version:8, Length:24, Rest/binary>> = command_wire('ULR'),
                Wire = <<
                    Version:8,
                    (Length + 16):24,
                    Rest/binary,
                    Code:32,
                    128:8,
                    16:24,
                    10415:32,
                    1:32
                >>,
                ?assertEqual(ok, necto_diameter_s6a_validation:validate(decode('ULR', Wire), request))
            end,
            [27, 291]
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

append_session_avp(<<Version:8, Length:24, Rest/binary>>, Code, Flags) ->
    <<Version:8, (Length + 12):24, Rest/binary, Code:32, Flags:8, 12:24, 1:32>>.

collection_period_m7_nr_domain_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        lists:foreach(
            fun(Value) ->
                Packet = ula_with_m7_period(Value),
                ?assertEqual([], Packet#diameter_packet.errors),
                ?assertEqual(ok, necto_diameter_s6a_validation:validate(Packet, answer))
            end,
            [1, 60]
        ),
        lists:foreach(
            fun(Value) ->
                Packet = ula_with_m7_period(Value),
                ?assertEqual([], Packet#diameter_packet.errors),
                ?assertMatch(
                    {error, #{
                        result_code := 5004,
                        failed_avp := #diameter_avp{code = 1724, vendor_id = 10415}
                    }},
                    necto_diameter_s6a_validation:validate(Packet, answer)
                )
            end,
            [0, 61, 16#FFFFFFFF]
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

trace_depth_release_19_domain_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        lists:foreach(
            fun(Value) ->
                Packet = ula_with_trace_depth(Value, []),
                ?assertEqual([], Packet#diameter_packet.errors),
                ?assertEqual(ok, necto_diameter_s6a_validation:validate(Packet, answer))
            end,
            lists:seq(0, 8)
        ),
        Packet = ula_with_trace_depth(9, []),
        ?assertMatch(
            {error, #{result_code := 5004}},
            necto_diameter_s6a_validation:validate(Packet, answer)
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

mdt_common_conditions_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Interval = wire_avp('Logging-Interval', <<0:32>>),
        Duration = wire_avp('Logging-Duration', <<0:32>>),
        lists:foreach(
            fun(Job) ->
                Validate = fun(Members) ->
                    necto_diameter_s6a_validation:validate(ula_with_mdt(Job, Members), answer)
                end,
                ?assertMatch(
                    {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 1631}}},
                    Validate([])
                ),
                ?assertMatch(
                    {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 1632}}},
                    Validate([Interval])
                ),
                ?assertEqual(ok, Validate([Interval, Duration]))
            end,
            [1, 6]
        ),
        List = wire_avp('List-Of-Measurements', <<(1 bsl 24):32>>),
        Trigger = wire_avp('Reporting-Trigger', <<(1 bsl 24):32>>),
        ReportInterval = wire_avp('Report-Interval', <<0:32>>),
        Amount = wire_avp('Report-Amount', <<0:32>>),
        lists:foreach(
            fun(Job) ->
                Validate = fun(Members) ->
                    necto_diameter_s6a_validation:validate(ula_with_mdt(Job, Members), answer)
                end,
                ?assertMatch(
                    {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 1625}}},
                    Validate([])
                ),
                ?assertMatch(
                    {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 1626}}},
                    Validate([List])
                ),
                ?assertMatch(
                    {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 1627}}},
                    Validate([List, Trigger])
                ),
                ?assertMatch(
                    {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 1628}}},
                    Validate([List, Trigger, ReportInterval])
                ),
                ?assertEqual(ok, Validate([List, Trigger, ReportInterval, Amount])),
                ?assertEqual(
                    ok,
                    Validate([List, wire_avp('Reporting-Trigger', <<(1 bsl 25):32>>)])
                ),
                ?assertEqual(ok, Validate([wire_avp('List-Of-Measurements', <<0:32>>)]))
            end,
            [0, 3, 9, 10, 12]
        ),
        ?assertEqual(ok, necto_diameter_s6a_validation:validate(ula_with_mdt(2, []), answer))
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

mdt_nr_measurement_conditions_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        lists:foreach(
            fun(Job) ->
                MissingList = ula_with_mdt_nr(Job, []),
                ?assertMatch(
                    {error, #{
                        result_code := 5005,
                        failed_avp := #diameter_avp{code = 1625, vendor_id = 10415}
                    }},
                    necto_diameter_s6a_validation:validate(MissingList, answer)
                ),
                lists:foreach(
                    fun(Bit) ->
                        List = wire_avp('List-Of-Measurements', <<Bit:32>>),
                        MissingPeriod = ula_with_mdt_nr(Job, [List]),
                        ?assertMatch(
                            {error, #{
                                result_code := 5005,
                                failed_avp := #diameter_avp{code = 1724, vendor_id = 10415}
                            }},
                            necto_diameter_s6a_validation:validate(MissingPeriod, answer)
                        ),
                        Valid = ula_with_mdt_nr(Job, [
                            List, wire_avp('Collection-Period-M7-NR', <<1:32>>)
                        ]),
                        ?assertEqual(ok, necto_diameter_s6a_validation:validate(Valid, answer))
                    end,
                    [1 bsl 29, 1 bsl 20]
                ),
                lists:foreach(
                    fun(Bit) ->
                        List = wire_avp('List-Of-Measurements', <<Bit:32>>),
                        MissingPeriod = ula_with_mdt_nr(Job, [List]),
                        ?assertMatch(
                            {error, #{
                                result_code := 5005,
                                failed_avp := #diameter_avp{code = 1723, vendor_id = 10415}
                            }},
                            necto_diameter_s6a_validation:validate(MissingPeriod, answer)
                        ),
                        Valid = ula_with_mdt_nr(Job, [
                            List, wire_avp('Collection-Period-M6-NR', <<0:32>>)
                        ]),
                        ?assertEqual(ok, necto_diameter_s6a_validation:validate(Valid, answer))
                    end,
                    [1 bsl 28, 1 bsl 19]
                ),
                lists:foreach(
                    fun(Bit) ->
                        List = wire_avp('List-Of-Measurements', <<Bit:32>>),
                        MissingPeriod = ula_with_mdt_nr(Job, [List]),
                        ?assertMatch(
                            {error, #{
                                result_code := 5005,
                                failed_avp := #diameter_avp{code = 1722, vendor_id = 10415}
                            }},
                            necto_diameter_s6a_validation:validate(MissingPeriod, answer)
                        ),
                        Valid = ula_with_mdt_nr(Job, [
                            List, wire_avp('Collection-Period-RRM-NR', <<0:32>>)
                        ]),
                        ?assertEqual(ok, necto_diameter_s6a_validation:validate(Valid, answer))
                    end,
                    [1 bsl 26, 1 bsl 27, (1 bsl 26) bor (1 bsl 27)]
                )
            end,
            [0, 3, 9, 10, 12]
        ),
        ?assertEqual(ok, necto_diameter_s6a_validation:validate(ula_with_mdt_nr(1, []), answer)),
        ?assertEqual(
            ok,
            necto_diameter_s6a_validation:validate(
                ula_with_mdt_nr(1, [wire_avp('List-Of-Measurements', <<(1 bsl 26):32>>)]),
                answer
            )
        ),
        OtherMeasurement = wire_avp('List-Of-Measurements', <<(1 bsl 25):32>>),
        ?assertEqual(
            ok, necto_diameter_s6a_validation:validate(ula_with_mdt_nr(0, [OtherMeasurement]), answer)
        ),
        Both = wire_avp('List-Of-Measurements', <<((1 bsl 29) bor (1 bsl 28)):32>>),
        ?assertMatch(
            {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 1723}}},
            necto_diameter_s6a_validation:validate(ula_with_mdt_nr(0, [Both]), answer)
        ),
        ?assertMatch(
            {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 1724}}},
            necto_diameter_s6a_validation:validate(
                ula_with_mdt_nr(0, [Both, wire_avp('Collection-Period-M6-NR', <<0:32>>)]),
                answer
            )
        ),
        Mixed = wire_avp('List-Of-Measurements', <<((1 bsl 26) bor (1 bsl 28)):32>>),
        ?assertMatch(
            {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 1722}}},
            necto_diameter_s6a_validation:validate(
                ula_with_mdt_nr(0, [Mixed, wire_avp('Collection-Period-M6-NR', <<0:32>>)]),
                answer
            )
        ),
        ?assertEqual(
            ok,
            necto_diameter_s6a_validation:validate(
                ula_with_mdt_nr(0, [
                    Mixed,
                    wire_avp('Collection-Period-M6-NR', <<0:32>>),
                    wire_avp('Collection-Period-RRM-NR', <<4:32>>)
                ]),
                answer
            )
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

mdt_nr_reporting_conditions_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        M1 = wire_avp('List-Of-Measurements', <<(1 bsl 24):32>>),
        Trigger = fun(Bits) -> wire_avp('Reporting-Trigger', <<Bits:32>>) end,
        Interval = wire_avp('Report-Interval', <<0:32>>),
        Amount = wire_avp('Report-Amount', <<0:32>>),
        lists:foreach(
            fun(Job) ->
                Validate = fun(Members) ->
                    necto_diameter_s6a_validation:validate(ula_with_mdt_nr(Job, Members), answer)
                end,
                ?assertMatch(
                    {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 1626}}},
                    Validate([M1])
                ),
                lists:foreach(
                    fun(Bits) ->
                        ?assertEqual(ok, Validate([M1, Trigger(Bits)]))
                    end,
                    [0, 1 bsl 29]
                ),
                lists:foreach(
                    fun(Bits) ->
                        ?assertMatch(
                            {error, #{
                                result_code := 5005, failed_avp := #diameter_avp{code = 1629}
                            }},
                            Validate([M1, Trigger(Bits)])
                        ),
                        lists:foreach(
                            fun(Name) ->
                                ?assertEqual(
                                    ok, Validate([M1, Trigger(Bits), wire_avp(Name, <<0:32>>)])
                                )
                            end,
                            ['Event-Threshold-RSRP', 'Event-Threshold-RSRQ', 'Event-Threshold-SINR']
                        )
                    end,
                    [1 bsl 25, 1 bsl 28]
                ),
                ?assertMatch(
                    {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 1627}}},
                    Validate([M1, Trigger(1 bsl 24)])
                ),
                ?assertMatch(
                    {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 1628}}},
                    Validate([M1, Trigger(1 bsl 24), Interval])
                ),
                ?assertEqual(ok, Validate([M1, Trigger(1 bsl 24), Interval, Amount])),
                lists:foreach(
                    fun(Bits) ->
                        ?assertMatch(
                            {error, #{
                                result_code := 5004, failed_avp := #diameter_avp{code = 1626}
                            }},
                            Validate([M1, Trigger(Bits)])
                        )
                    end,
                    [
                        (1 bsl 24) bor (1 bsl 25),
                        (1 bsl 24) bor (1 bsl 28),
                        (1 bsl 25) bor (1 bsl 28)
                    ]
                )
            end,
            [0, 3, 9, 10, 12]
        ),
        NonM1 = wire_avp('List-Of-Measurements', <<(1 bsl 25):32>>),
        ?assertEqual(
            ok,
            necto_diameter_s6a_validation:validate(
                ula_with_mdt_nr(0, [NonM1, Trigger(1 bsl 24)]), answer
            )
        ),
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 1626}}},
            necto_diameter_s6a_validation:validate(
                ula_with_mdt_nr(0, [NonM1, Trigger((1 bsl 24) bor (1 bsl 25))]), answer
            )
        ),
        ?assertEqual(ok, necto_diameter_s6a_validation:validate(ula_with_mdt_nr(1, [M1]), answer))
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

mdt_nr_a2_threshold_range_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        lists:foreach(
            fun({Name, Code}) ->
                lists:foreach(
                    fun(Value) ->
                        Packet = ula_with_mdt_nr(1, [wire_avp(Name, <<Value:32>>)]),
                        ?assertEqual(ok, necto_diameter_s6a_validation:validate(Packet, answer))
                    end,
                    [0, 127]
                ),
                lists:foreach(
                    fun(Value) ->
                        Packet = ula_with_mdt_nr(1, [wire_avp(Name, <<Value:32>>)]),
                        ?assertMatch(
                            {error, #{
                                result_code := 5004, failed_avp := #diameter_avp{code = Code}
                            }},
                            necto_diameter_s6a_validation:validate(Packet, answer)
                        )
                    end,
                    [128, 16#ffffffff]
                )
            end,
            [
                {'Event-Threshold-RSRP', 1629},
                {'Event-Threshold-RSRQ', 1630},
                {'Event-Threshold-SINR', 1721}
            ]
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

csg_id_padding_validation_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        lists:foreach(
            fun(Command) ->
                Prefix =
                    case Command of
                        'ULA' -> [make_avp('Subscriber-Status')];
                        'IDR' -> []
                    end,
                lists:foreach(
                    fun(Value) ->
                        Group = wire_group('CSG-Subscription-Data', [
                            wire_avp('CSG-Id', <<Value:32>>)
                        ]),
                        ?assertEqual(ok, validate_subscription(Command, Prefix ++ [Group]))
                    end,
                    [0, 32, 16#FFFFFFE0]
                ),
                lists:foreach(
                    fun(Value) ->
                        Group = wire_group('CSG-Subscription-Data', [
                            wire_avp('CSG-Id', <<Value:32>>)
                        ]),
                        ?assertMatch(
                            {error, #{
                                result_code := 5004,
                                failed_avp := #diameter_avp{code = 1437}
                            }},
                            validate_subscription(Command, Prefix ++ [Group])
                        )
                    end,
                    [1, 16#1F, 16#FFFFFFFF]
                )
            end,
            ['ULA', 'IDR']
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

integer_range_validation_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Packet = decode('ULR', command_wire('ULR')),
        Avps = [
            case Avp of
                #diameter_avp{code = 1032, vendor_id = 10415} ->
                    Avp#diameter_avp{value = 16#100000000};
                _ ->
                    Avp
            end
         || Avp <- Packet#diameter_packet.avps
        ],
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 1032}}},
            necto_diameter_s6a_validation:validate(
                Packet#diameter_packet{avps = Avps, bin = undefined},
                request
            )
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

malformed_wire_decode_translation_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Packet = decode('ULR', command_wire('ULR')),
        Malformed = <<
            1:8,
            28:24,
            16#C0:8,
            316:24,
            16777251:32,
            1:32,
            1:32,
            277:32,
            16#40:8,
            0:24
        >>,
        ?assertMatch(
            {error, #{result_code := 5014, failed_avp := #diameter_avp{code = 277}}},
            necto_diameter_s6a_validation:validate(
                Packet#diameter_packet{bin = Malformed, errors = []}, request
            )
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

enumerated_value_domain_validation_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Packet = decode('ULR', command_wire('ULR')),
        Avps = [
            case Avp of
                #diameter_avp{code = 277, vendor_id = undefined} ->
                    Avp#diameter_avp{data = <<2:32>>, value = 2};
                _ ->
                    Avp
            end
         || Avp <- Packet#diameter_packet.avps
        ],
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 277}}},
            necto_diameter_s6a_validation:validate(
                Packet#diameter_packet{avps = Avps, bin = undefined},
                request
            )
        ),
        {Code, Flags, VendorId} = ?DICTIONARY:avp_header('Cancellation-Type'),
        InvalidEnum = #diameter_avp{
            code = Code,
            vendor_id = VendorId,
            is_mandatory = Flags band 64 =/= 0,
            data = <<16#FFFFFFFF:32>>,
            value = 16#FFFFFFFF,
            type = 'Enumerated'
        },
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = Code}}},
            necto_diameter_s6a_validation:validate(
                Packet#diameter_packet{
                    avps = [InvalidEnum | Packet#diameter_packet.avps], bin = undefined
                },
                request
            )
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

rat_type_release_19_domain_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Valid =
            lists:seq(0, 5) ++ lists:seq(1000, 1008) ++ lists:seq(1011, 1014) ++
                lists:seq(1021, 1024) ++ lists:seq(1031, 1040) ++ lists:seq(2000, 2003),
        lists:foreach(
            fun(Value) ->
                Packet = ulr_with_rat(Value),
                ?assertEqual({Value, []}, {Value, Packet#diameter_packet.errors}),
                ?assertEqual(ok, necto_diameter_s6a_validation:validate(Packet, request))
            end,
            Valid
        ),
        lists:foreach(
            fun(Value) ->
                Packet = ulr_with_rat(Value),
                ?assertMatch(
                    {error, #{result_code := 5004}},
                    necto_diameter_s6a_validation:validate(Packet, request)
                )
            end,
            [6, 999, 1009, 1010, 1015, 1020, 1025, 1030, 1041, 1999, 2004, 16#FFFFFFFF]
        ),
        Original = decode('ULR', command_wire('ULR')),
        Invalid = [
            case Avp of
                #diameter_avp{code = 1032, vendor_id = 10415} ->
                    Avp#diameter_avp{value = 1009, data = <<1009:32>>};
                _ ->
                    Avp
            end
         || Avp <- Original#diameter_packet.avps
        ],
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 1032}}},
            necto_diameter_s6a_validation:validate(
                Original#diameter_packet{avps = Invalid, bin = undefined}, request
            )
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

nested_integer_range_validation_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Packet = decode('ULR', command_wire('ULR')),
        Group = [
            #diameter_avp{
                code = 1400,
                vendor_id = 10415,
                type = 'Grouped'
            },
            #diameter_avp{
                code = 1611,
                vendor_id = 10415,
                type = 'Unsigned32',
                data = <<0:32>>,
                value = 16#100000000
            }
        ],
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 1611}}},
            necto_diameter_s6a_validation:validate(
                Packet#diameter_packet{
                    avps = [Group | Packet#diameter_packet.avps], bin = undefined
                },
                request
            )
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

recursive_group_required_member_validation_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Packet = decode('ULA', command_wire('ULA')),
        MissingQci = grouped_avp(1431, [
            make_avp('Allocation-Retention-Priority')
        ]),
        Subscription = grouped_avp(1400, [MissingQci]),
        Modified = Packet#diameter_packet{
            avps = Packet#diameter_packet.avps ++ [Subscription],
            bin = undefined
        },
        ?assertMatch(
            {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 1028}}},
            necto_diameter_s6a_validation:validate(Modified, answer)
        ),
        DuplicateQci = grouped_avp(1431, [
            make_avp('Allocation-Retention-Priority'),
            wire_avp('QoS-Class-Identifier', <<9:32>>),
            wire_avp('QoS-Class-Identifier', <<9:32>>)
        ]),
        ?assertMatch(
            {error, #{result_code := 5009, failed_avp := #diameter_avp{code = 1028}}},
            necto_diameter_s6a_validation:validate(
                Packet#diameter_packet{
                    avps = Packet#diameter_packet.avps ++
                        [grouped_avp(1400, [DuplicateQci])],
                    bin = undefined
                },
                answer
            )
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

trusted_node_and_rat_context_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        ULR = ulr_with_flags(0),
        ?assertEqual(ok, necto_diameter_s6a_validation:validate(ULR, request, mme)),
        ?assertEqual(ok, necto_diameter_s6a_validation:validate(ULR, request, sgsn)),
        ?assertEqual(ok, necto_diameter_s6a_validation:validate(ULR, request, unknown)),
        lists:foreach(
            fun(Value) ->
                Packet = ulr_with_rat(Value),
                case lists:member(
                    Value,
                    [0, 1, 2, 3, 4, 5, 1000, 1004, 1011, 1012, 1013, 1014,
                     1021, 1022, 1023, 1024, 1031, 1032, 1033, 1034, 1035,
                     1036, 1037, 1038, 1039, 1040, 2000, 2001, 2002, 2003]
                ) of
                    true ->
                        ?assertEqual(ok, necto_diameter_s6a_validation:validate(Packet, request, unknown));
                    false ->
                        ?assertMatch(
                            {error, #{result_code := 5004}},
                            necto_diameter_s6a_validation:validate(Packet, request, unknown)
                        )
                end
            end,
            [0, 1004, 1009, 1025, 2003, 2004, 16#FFFFFFFF]
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

air_grouped_exclusivity_validation_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Packet = decode('AIR', command_wire('AIR')),
        RequestedEutran = grouped_avp(
            1408,
            [grouped_child(1411, 'OctetString', <<0:240>>)]
        ),
        RequestedUtran = grouped_avp(
            1409,
            [grouped_child(1411, 'OctetString', <<0:240>>)]
        ),
        RequestedUtranNoResync = grouped_avp(
            1409,
            [grouped_child(1410, 'Unsigned32', <<1:32>>)]
        ),
        ?assertEqual(
            ok,
            validate_air(Packet, [RequestedEutran, RequestedUtranNoResync])
        ),
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 1409}}},
            validate_air(Packet, [RequestedEutran, RequestedUtran])
        ),
        ImmediateEutran = grouped_avp(
            1408,
            [grouped_child(1412, 'Unsigned32', <<0:32>>)]
        ),
        ImmediateUtran = grouped_avp(
            1409,
            [grouped_child(1412, 'Unsigned32', <<0:32>>)]
        ),
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 1409}}},
            validate_air(Packet, [ImmediateEutran, ImmediateUtran])
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

authentication_vectors_require_item_numbers_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Unnumbered = fun(Name) -> authentication_vector(Name, []) end,
        Numbered = fun(Name, N) ->
            authentication_vector(Name, [wire_avp('Item-Number', <<N:32>>)])
        end,
        lists:foreach(
            fun(Name) ->
                ?assertEqual(ok, validate_authentication_vectors([Unnumbered(Name)])),
                ?assertEqual(
                    ok, validate_authentication_vectors([Numbered(Name, 1), Numbered(Name, 2)])
                ),
                ?assertMatch(
                    {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 1419}}},
                    validate_authentication_vectors([Numbered(Name, 1), Unnumbered(Name)])
                )
            end,
            ['E-UTRAN-Vector', 'UTRAN-Vector', 'GERAN-Vector']
        ),
        ?assertMatch(
            {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 1419}}},
            validate_authentication_vectors([
                Numbered('E-UTRAN-Vector', 1), Unnumbered('UTRAN-Vector')
            ])
        ),
        ?assertEqual(
            ok,
            validate_authentication_vectors([
                Numbered('E-UTRAN-Vector', 1), Numbered('UTRAN-Vector', 2)
            ])
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

validate_authentication_vectors(Vectors) ->
    #diameter_packet{header = Header} = decode('AIA', command_wire('AIA')),
    Required = [make_avp(Name) || {Name, 1} <- ?DICTIONARY:avp_arity('AIA')],
    AuthInfo = wire_group('Authentication-Info', Vectors),
    #diameter_packet{bin = Wire} = diameter_codec:encode(
        ?DICTIONARY,
        [Header | Required ++ [wire_avp('Result-Code', <<2001:32>>), AuthInfo]]
    ),
    Packet = decode('AIA', Wire),
    ?assertEqual([], Packet#diameter_packet.errors),
    necto_diameter_s6a_validation:validate(Packet, answer).

authentication_vector(Name, Optional) ->
    Required = [make_avp(Member) || {Member, 1} <- ?DICTIONARY:avp_arity(Name)],
    wire_group(Name, Required ++ Optional).

ulr_standalone_mme_gprs_flag_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Invalid = ulr_with_flags(1 bsl 3),
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 1405}}},
            necto_diameter_s6a_validation:validate(Invalid, request, mme)
        ),
        ?assertEqual(ok, necto_diameter_s6a_validation:validate(ulr_with_flags(0), request, mme)),
        ?assertEqual(ok, necto_diameter_s6a_validation:validate(Invalid, request, sgsn)),
        ?assertEqual(ok, necto_diameter_s6a_validation:validate(Invalid, request, combined)),
        ?assertEqual(ok, necto_diameter_s6a_validation:validate(Invalid, request, unknown))
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

pur_sender_node_type_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        lists:foreach(
            fun({NodeType, Flags, Valid}) ->
                Packet = pur_with_flags(Flags),
                ?assertEqual([], Packet#diameter_packet.errors),
                case Valid of
                    true ->
                        ?assertEqual(
                            ok, necto_diameter_s6a_validation:validate(Packet, request, NodeType)
                        );
                    false ->
                        ?assertMatch(
                            {error, #{
                                result_code := 5004,
                                failed_avp := #diameter_avp{code = 1635, vendor_id = 10415}
                            }},
                            necto_diameter_s6a_validation:validate(Packet, request, NodeType)
                        )
                end
            end,
            [
                {mme, 0, true},
                {mme, 1, true},
                {mme, 2, false},
                {mme, 3, false},
                {sgsn, 0, true},
                {sgsn, 1, false},
                {sgsn, 2, true},
                {sgsn, 3, false},
                {combined, 3, true},
                {unknown, 3, true}
            ]
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

pur_with_flags(Flags) ->
    #diameter_packet{header = Header} = decode('PUR', command_wire('PUR')),
    Required = [make_avp(Name) || {Name, 1} <- ?DICTIONARY:avp_arity('PUR')],
    #diameter_packet{bin = Wire} = diameter_codec:encode(
        ?DICTIONARY, [Header | Required ++ [wire_avp('PUR-Flags', <<Flags:32>>)]]
    ),
    decode('PUR', Wire).

air_sender_node_type_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Eutran = wire_group('Requested-EUTRAN-Authentication-Info', []),
        Utran = wire_group('Requested-UTRAN-GERAN-Authentication-Info', []),
        lists:foreach(
            fun({NodeType, Groups}) ->
                Packet = air_with_groups(Groups),
                ?assertEqual([], Packet#diameter_packet.errors),
                ?assertEqual(ok, necto_diameter_s6a_validation:validate(Packet, request, NodeType))
            end,
            [
                {mme, [Eutran]},
                {sgsn, [Utran]},
                {combined, [Eutran, Utran]},
                {unknown, [Eutran, Utran]}
            ]
        ),
        ?assertMatch(
            {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 1408}}},
            necto_diameter_s6a_validation:validate(air_with_groups([]), request, mme)
        ),
        ?assertMatch(
            {error, #{result_code := 5008, failed_avp := #diameter_avp{code = 1409}}},
            necto_diameter_s6a_validation:validate(air_with_groups([Eutran, Utran]), request, mme)
        ),
        ?assertMatch(
            {error, #{result_code := 5008, failed_avp := #diameter_avp{code = 1408}}},
            necto_diameter_s6a_validation:validate(air_with_groups([Eutran, Utran]), request, sgsn)
        ),
        ?assertMatch(
            {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 1409}}},
            necto_diameter_s6a_validation:validate(air_with_groups([]), request, sgsn)
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

air_wire_grouped_exclusivity_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        lists:foreach(
            fun({Name, Data}) ->
                Child = wire_avp(Name, Data),
                Eutran = wire_group('Requested-EUTRAN-Authentication-Info', [Child]),
                Utran = wire_group('Requested-UTRAN-GERAN-Authentication-Info', [Child]),
                ?assertEqual(
                    ok, necto_diameter_s6a_validation:validate(air_with_groups([Eutran]), request)
                ),
                Packet = air_with_groups([Eutran, Utran]),
                ?assertEqual([], Packet#diameter_packet.errors),
                {error, #{result_code := 5004, failed_avp := Failed}} =
                    necto_diameter_s6a_validation:validate(Packet, request),
                ?assertMatch(
                    #diameter_avp{code = 1409, data = <<_/binary>>, value = undefined}, Failed
                ),
                ?assertEqual(group_avps_data([Child]), Failed#diameter_avp.data)
            end,
            [
                {'Re-Synchronization-Info', <<0:240>>},
                {'Immediate-Response-Preferred', <<0:32>>}
            ]
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

answer_requires_result_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Packet = decode('ULA', command_wire('ULA', undefined, false)),
        ?assertMatch(
            {error, #{result_code := 5005}},
            necto_diameter_s6a_validation:validate(Packet, answer)
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

ula_subscription_requires_subscriber_status_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Valid = ula_with_subscription([make_avp('Subscriber-Status')]),
        Missing = ula_with_subscription([]),
        ?assertEqual([], Valid#diameter_packet.errors),
        ?assertEqual([], Missing#diameter_packet.errors),
        ?assertEqual(ok, necto_diameter_s6a_validation:validate(Valid, answer)),
        ?assertMatch(
            {error, #{
                result_code := 5005,
                failed_avp := #diameter_avp{code = 1424, vendor_id = 10415}
            }},
            necto_diameter_s6a_validation:validate(Missing, answer)
        ),
        ?assertEqual(
            ok, necto_diameter_s6a_validation:validate(decode('IDR', command_wire('IDR')), request)
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

subscription_barring_conditions_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Granted = wire_avp('Subscriber-Status', <<0:32>>),
        Barred = wire_avp('Subscriber-Status', <<1:32>>),
        Operator = wire_avp('Operator-Determined-Barring', <<1:32>>),
        Hplmn = wire_avp('HPLMN-ODB', <<1:32>>),
        lists:foreach(
            fun(Command) ->
                ?assertEqual(ok, validate_subscription(Command, [Barred, Operator])),
                ?assertEqual(ok, validate_subscription(Command, [Barred, Hplmn])),
                ?assertMatch(
                    {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 1425}}},
                    validate_subscription(Command, [Barred])
                )
            end,
            ['ULA', 'IDR']
        ),
        ?assertEqual(ok, validate_subscription('ULA', [Granted])),
        ?assertEqual(ok, validate_subscription('IDR', [Operator])),
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 1425}}},
            validate_subscription('ULA', [Granted, Operator])
        ),
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 1418}}},
            validate_subscription('ULA', [Granted, Hplmn])
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

ula_subscription_depends_on_request_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Required = ulr_with_flags(2),
        Skip = ulr_with_flags(22),
        Missing = ula_with_flags(2001, false),
        Present = ula_with_subscription([make_avp('Subscriber-Status')]),
        ?assertMatch(
            {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 1400}}},
            necto_diameter_s6a_validation:validate_answer(Missing, Required)
        ),
        ?assertEqual(ok, necto_diameter_s6a_validation:validate_answer(Present, Required)),
        ?assertEqual(ok, necto_diameter_s6a_validation:validate_answer(Missing, Skip)),
        ?assertEqual(ok, necto_diameter_s6a_validation:validate_answer(Present, Skip)),
        ?assertEqual(
            ok,
            necto_diameter_s6a_validation:validate_answer(ula_with_flags(5003, false), Required)
        ),
        ?assertEqual(
            ok,
            necto_diameter_s6a_validation:validate_answer(ula_with_flags(experimental, false), Required)
        ),
        ?assertMatch(
            {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 268}}},
            necto_diameter_s6a_validation:validate_answer(ula_with_flags(no_result, false), Required)
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

ida_requested_state_and_location_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Request = fun(Flags) ->
            command_with_extras('IDR', [wire_avp('IDR-Flags', <<Flags:32>>)])
        end,
        Answer = fun(Extra) -> command_with_extras('IDA', Extra) end,
        State = wire_group('EPS-User-State', []),
        Location = wire_group('EPS-Location-Information', []),
        Empty = Answer([]),
        lists:foreach(
            fun({Flags, MissingCode}) ->
                ?assertMatch(
                    {error, #{result_code := 5005, failed_avp := #diameter_avp{code = MissingCode}}},
                    necto_diameter_s6a_validation:validate_answer(Empty, Request(Flags))
                )
            end,
            [{4, 1495}, {8, 1496}, {12, 1495}]
        ),
        ?assertEqual(ok, necto_diameter_s6a_validation:validate_answer(Answer([State]), Request(4))),
        ?assertEqual(ok, necto_diameter_s6a_validation:validate_answer(Answer([Location]), Request(8))),
        ?assertMatch(
            {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 1496}}},
            necto_diameter_s6a_validation:validate_answer(Answer([State]), Request(12))
        ),
        ?assertEqual(
            ok, necto_diameter_s6a_validation:validate_answer(Answer([State, Location]), Request(12))
        ),
        ?assertEqual(ok, necto_diameter_s6a_validation:validate_answer(Empty, Request(0))),
        ?assertEqual(
            ok, necto_diameter_s6a_validation:validate_answer(Empty, command_with_extras('IDR', []))
        ),
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 268}}},
            necto_diameter_s6a_validation:validate_answer(Empty, Request(16))
        ),
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 268}}},
            necto_diameter_s6a_validation:validate_answer(Answer([State]), Request(20))
        ),
        ?assertEqual(ok, necto_diameter_s6a_validation:validate_answer(Answer([Location]), Request(24))),
        ?assertEqual(
            ok,
            necto_diameter_s6a_validation:validate_answer(
                answer_with_flags('IDA', 'IDA-Flags', 5012, false), Request(16)
            )
        ),
        ?assertEqual(
            ok,
            necto_diameter_s6a_validation:validate_answer(
                answer_with_flags('IDA', 'IDA-Flags', 5003, false), Request(12)
            )
        ),
        ?assertEqual(
            ok,
            necto_diameter_s6a_validation:validate_answer(
                answer_with_flags('IDA', 'IDA-Flags', experimental, false), Request(12)
            )
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

ida_monitoring_configuration_status_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Configuration = wire_group('Monitoring-Event-Configuration', [
            wire_avp('SCEF-ID', <<"scef.example.net">>),
            wire_avp('SCEF-Realm', <<"example.net">>),
            wire_avp('SCEF-Reference-ID', <<1:32>>),
            wire_avp('Monitoring-Type', <<0:32>>)
        ]),
        Request = idr_with_subscription([Configuration]),
        ?assertEqual(ok, necto_diameter_s6a_validation:validate(Request, request)),
        #diameter_packet{bin = Wire} = Request,
        Relay = (diameter_codec:decode(diameter_gen_relay, Wire))#diameter_packet{bin = undefined},
        Empty = command_with_extras('IDA', []),
        Status = wire_group('Monitoring-Event-Config-Status', [
            wire_avp('SCEF-Reference-ID', <<1:32>>)
        ]),
        lists:foreach(
            fun(OriginatingRequest) ->
                ?assertMatch(
                    {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 3142}}},
                    necto_diameter_s6a_validation:validate_answer(Empty, OriginatingRequest)
                ),
                ?assertEqual(
                    ok,
                    necto_diameter_s6a_validation:validate_answer(
                        command_with_extras('IDA', [Status]), OriginatingRequest
                    )
                ),
                ?assertEqual(
                    ok,
                    necto_diameter_s6a_validation:validate_answer(
                        answer_with_flags('IDA', 'IDA-Flags', 5003, false), OriginatingRequest
                    )
                )
            end,
            [Request, Relay]
        ),
        ?assertEqual(ok, necto_diameter_s6a_validation:validate_answer(Empty, idr_with_subscription([])))
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

ida_monitoring_status_references_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Configuration = fun(References) ->
            wire_group('Monitoring-Event-Configuration', [
                wire_avp('SCEF-ID', <<"scef.example.net">>),
                wire_avp('SCEF-Realm', <<"example.net">>),
                wire_avp('Monitoring-Type', <<0:32>>)
                | References
            ])
        end,
        Status = fun(Reference, Extended) ->
            wire_group('Monitoring-Event-Config-Status', [
                wire_avp('SCEF-Reference-ID', <<Reference:32>>) | Extended
            ])
        end,
        First = Configuration([wire_avp('SCEF-Reference-ID', <<1:32>>)]),
        Second = Configuration([wire_avp('SCEF-Reference-ID-for-Deletion', <<2:32>>)]),
        Request = idr_with_subscription([First, Second]),
        #diameter_packet{bin = Wire} = Request,
        Relay = (diameter_codec:decode(diameter_gen_relay, Wire))#diameter_packet{bin = undefined},
        FirstStatus = Status(1, []),
        SecondStatus = Status(2, []),
        lists:foreach(
            fun(OriginatingRequest) ->
                ?assertMatch(
                    {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 3142}}},
                    necto_diameter_s6a_validation:validate_answer(
                        command_with_extras('IDA', [FirstStatus]), OriginatingRequest
                    )
                ),
                ?assertEqual(
                    ok,
                    necto_diameter_s6a_validation:validate_answer(
                        command_with_extras('IDA', [SecondStatus, FirstStatus]), OriginatingRequest
                    )
                )
            end,
            [Request, Relay]
        ),
        ExtendedRequest = idr_with_subscription([
            Configuration([
                wire_avp('SCEF-Reference-ID', <<999:32>>),
                wire_avp('SCEF-Reference-ID-Ext', <<42:64>>),
                wire_avp('SCEF-Reference-ID-for-Deletion-Ext', <<43:64>>)
            ])
        ]),
        ExtendedStatus = Status(0, [wire_avp('SCEF-Reference-ID-Ext', <<42:64>>)]),
        ExtendedDeletion = Status(1, [wire_avp('SCEF-Reference-ID-Ext', <<43:64>>)]),
        ?assertMatch(
            {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 3142}}},
            necto_diameter_s6a_validation:validate_answer(
                command_with_extras('IDA', [ExtendedStatus]), ExtendedRequest
            )
        ),
        ?assertEqual(
            ok,
            necto_diameter_s6a_validation:validate_answer(
                command_with_extras('IDA', [ExtendedStatus, ExtendedDeletion]), ExtendedRequest
            )
        ),
        ?assertMatch(
            {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 3142}}},
            necto_diameter_s6a_validation:validate_answer(
                command_with_extras('IDA', [Status(42, [])]), ExtendedRequest
            )
        ),
        Predecoded = command_with_extras('IDA', []),
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 3142}}},
            necto_diameter_s6a_validation:validate_answer(
                Predecoded#diameter_packet{
                    bin = undefined,
                    avps =
                        Predecoded#diameter_packet.avps ++
                            [
                                #diameter_avp{code = 3142, vendor_id = 10415}
                            ]
                },
                Request
            )
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

ida_monitoring_status_scef_identity_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Configuration = fun(Identity) ->
            wire_group('Monitoring-Event-Configuration', [
                wire_avp('SCEF-ID', Identity),
                wire_avp('SCEF-Realm', <<"example.net">>),
                wire_avp('SCEF-Reference-ID', <<7:32>>),
                wire_avp('Monitoring-Type', <<0:32>>)
            ])
        end,
        Status = fun(Identities) ->
            wire_group('Monitoring-Event-Config-Status', [
                wire_avp('SCEF-Reference-ID', <<7:32>>) | Identities
            ])
        end,
        Identity = fun(Value) -> wire_avp('SCEF-ID', Value) end,
        A = Configuration(<<"a.example.net">>),
        B = Configuration(<<"b.example.net">>),
        Request = idr_with_subscription([A, B]),
        #diameter_packet{bin = Wire} = Request,
        Relay = (diameter_codec:decode(diameter_gen_relay, Wire))#diameter_packet{bin = undefined},
        AStatus = Status([Identity(<<"A.EXAMPLE.NET">>)]),
        BStatus = Status([Identity(<<"b.example.net">>)]),
        WrongStatus = Status([Identity(<<"other.example.net">>)]),
        Anonymous = Status([]),
        lists:foreach(
            fun(OriginatingRequest) ->
                Check = fun(Statuses) ->
                    necto_diameter_s6a_validation:validate_answer(
                        command_with_extras('IDA', Statuses), OriginatingRequest
                    )
                end,
                ?assertMatch({error, #{result_code := 5005}}, Check([AStatus])),
                ?assertMatch({error, #{result_code := 5005}}, Check([Anonymous])),
                ?assertMatch({error, #{result_code := 5005}}, Check([AStatus, AStatus])),
                ?assertMatch({error, #{result_code := 5005}}, Check([AStatus, WrongStatus])),
                ?assertEqual(ok, Check([AStatus, BStatus])),
                ?assertEqual(ok, Check([AStatus, Anonymous])),
                ?assertEqual(ok, Check([Anonymous, Anonymous]))
            end,
            [Request, Relay]
        ),
        DuplicateRequest = idr_with_subscription([A, A]),
        ?assertEqual(
            ok,
            necto_diameter_s6a_validation:validate_answer(
                command_with_extras('IDA', [AStatus]), DuplicateRequest
            )
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

conditional_apn_profile_requirements_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Status = make_avp('Subscriber-Status'),
        Ambr = make_avp('AMBR'),
        GoodProfile = apn_profile(true, true),
        ?assertEqual(ok, validate_subscription('ULA', [Status, Ambr, GoodProfile])),
        ?assertEqual(ok, validate_subscription('IDR', [GoodProfile])),
        ?assertMatch(
            {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 1435}}},
            validate_subscription('ULA', [Status, GoodProfile])
        ),
        lists:foreach(
            fun(Command) ->
                Prefix =
                    case Command of
                        'ULA' -> [Status, Ambr];
                        'IDR' -> []
                    end,
                ?assertMatch(
                    {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 1431}}},
                    validate_subscription(Command, Prefix ++ [apn_profile(false, true)])
                ),
                ?assertMatch(
                    {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 1435}}},
                    validate_subscription(Command, Prefix ++ [apn_profile(true, false)])
                )
            end,
            ['ULA', 'IDR']
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

apn_profile_context_conditions_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Status = make_avp('Subscriber-Status'),
        Ambr = make_avp('AMBR'),
        Valid = apn_profile_contexts(2, [1, 2]),
        MissingDefault = apn_profile_contexts(3, [1, 2]),
        ZeroContext = apn_profile_contexts(1, [1, 0]),
        DuplicateContext = apn_profile_contexts(1, [1, 1]),
        ?assertEqual(ok, validate_subscription('ULA', [Status, Ambr, Valid])),
        ?assertEqual(ok, validate_subscription('IDR', [MissingDefault])),
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 1423}}},
            validate_subscription('ULA', [Status, Ambr, MissingDefault])
        ),
        lists:foreach(
            fun({Command, Prefix}) ->
                ?assertMatch(
                    {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 1423}}},
                    validate_subscription(Command, Prefix ++ [ZeroContext])
                ),
                ?assertMatch(
                    {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 1423}}},
                    validate_subscription(Command, Prefix ++ [DuplicateContext])
                )
            end,
            [{'ULA', [Status, Ambr]}, {'IDR', []}]
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

apn_profile_service_selection_uniqueness_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Status = make_avp('Subscriber-Status'),
        Ambr = make_avp('AMBR'),
        Valid = apn_profile_values(1, [{1, <<"first">>}, {2, <<"second">>}]),
        Duplicate = apn_profile_values(1, [{1, <<"first">>}, {2, <<"first">>}]),
        MixedCaseDuplicate = apn_profile_values(1, [
            {1, <<"First.Example">>}, {2, <<"fIRST.eXAMPLE">>}
        ]),
        lists:foreach(
            fun({Command, Prefix}) ->
                ?assertEqual(ok, validate_subscription(Command, Prefix ++ [Valid])),
                lists:foreach(
                    fun(Profile) ->
                        ?assertMatch(
                            {error, #{
                                result_code := 5004,
                                failed_avp := #diameter_avp{code = 493, vendor_id = undefined}
                            }},
                            validate_subscription(Command, Prefix ++ [Profile])
                        )
                    end,
                    [Duplicate, MixedCaseDuplicate]
                )
            end,
            [{'ULA', [Status, Ambr]}, {'IDR', []}]
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

apn_profile_wildcard_conditions_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Specific = wire_group('Specific-APN-Info', [
            make_avp('MIP6-Agent-Info'), wire_avp('Service-Selection', <<"internet">>)
        ]),
        lists:foreach(
            fun({Command, Prefix}) ->
                Check = fun(Default, Apns) ->
                    validate_subscription(Command, Prefix ++ [apn_profile_entries(Default, Apns)])
                end,
                Explicit = {1, <<"internet">>, []},
                Wildcard = {2, <<"*">>, [Specific]},
                ?assertEqual(ok, Check(1, [Explicit, Wildcard])),
                ?assertMatch(
                    {error, #{
                        result_code := 5004,
                        failed_avp := #diameter_avp{code = 493, vendor_id = undefined}
                    }},
                    Check(2, [Explicit, Wildcard])
                ),
                ?assertMatch(
                    {error, #{result_code := 5008, failed_avp := #diameter_avp{code = 1472}}},
                    Check(1, [{1, <<"internet">>, [Specific]}])
                )
            end,
            [{'ULA', [make_avp('Subscriber-Status'), make_avp('AMBR')]}, {'IDR', []}]
        ),
        ?assertEqual(
            ok,
            validate_subscription('IDR', [apn_profile_entries(1, [{2, <<"*">>, [Specific]}])])
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

service_selection_syntax_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Valid = [
            <<"a">>,
            <<"1">>,
            <<"Example-1.Net">>,
            binary:copy(<<"a">>, 62),
            <<(binary:copy(<<"a">>, 30))/binary, ".", (binary:copy(<<"b">>, 31))/binary>>
        ],
        Invalid = [
            <<>>,
            <<".internet">>,
            <<"internet.">>,
            <<"a..b">>,
            <<"-name">>,
            <<"name-">>,
            <<"a_b">>,
            <<"ab*">>,
            <<"rac1">>,
            <<"LAC1">>,
            <<"SGSN1">>,
            <<"Rnc1">>,
            <<"internet.GPRS">>,
            <<"gprs">>,
            binary:copy(<<"a">>, 63),
            <<(binary:copy(<<"a">>, 31))/binary, ".", (binary:copy(<<"b">>, 31))/binary>>
        ],
        lists:foreach(
            fun({Command, Prefix}) ->
                Check = fun(Name) ->
                    Profile = apn_profile_values(1, [{1, Name}]),
                    validate_subscription(Command, Prefix ++ [Profile])
                end,
                lists:foreach(fun(Name) -> ?assertEqual(ok, Check(Name)) end, Valid),
                lists:foreach(
                    fun(Name) ->
                        ?assertMatch(
                            {error, #{
                                result_code := 5004,
                                failed_avp := #diameter_avp{code = 493, vendor_id = undefined}
                            }},
                            Check(Name)
                        )
                    end,
                    Invalid
                )
            end,
            [{'ULA', [make_avp('Subscriber-Status'), make_avp('AMBR')]}, {'IDR', []}]
        ),
        Pdp = fun(Name) ->
            Context = wire_group('PDP-Context', [
                make_avp('Context-Identifier'),
                wire_avp('PDP-Type', <<16#21>>),
                make_avp('QoS-Subscribed'),
                wire_avp('Service-Selection', Name)
            ]),
            wire_group('GPRS-Subscription-Data', [
                make_avp('Complete-Data-List-Included-Indicator'), Context
            ])
        end,
        ?assertEqual(ok, validate_subscription('IDR', [Pdp(<<"*">>)])),
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 493}}},
            validate_subscription('IDR', [Pdp(<<"bad..name">>)])
        ),
        Failed = wire_group('Failed-AVP', [wire_avp('Service-Selection', <<"bad..name">>)]),
        #diameter_packet{header = Header} = decode('ULA', command_wire('ULA')),
        Mandatory = [make_avp(Name) || {Name, 1} <- ?DICTIONARY:avp_arity('ULA')],
        #diameter_packet{bin = FailedWire} = diameter_codec:encode(
            ?DICTIONARY, [Header | Mandatory ++ [wire_avp('Result-Code', <<5004:32>>), Failed]]
        ),
        ?assertEqual(
            ok, necto_diameter_s6a_validation:validate(decode('ULA', FailedWire), answer)
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

apn_profile_static_address_families_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        V4 = wire_avp('Served-Party-IP-Address', <<1:16, 192, 0, 2, 1>>),
        OtherV4 = wire_avp('Served-Party-IP-Address', <<1:16, 192, 0, 2, 2>>),
        V6 = wire_avp('Served-Party-IP-Address', <<2:16, 16#20010DB800000000:64, 1:64>>),
        OtherV6 = wire_avp('Served-Party-IP-Address', <<2:16, 16#20010DB800000000:64, 2:64>>),
        lists:foreach(
            fun({Command, Prefix}) ->
                Check = fun(Addresses) ->
                    validate_subscription(Command, Prefix ++ [apn_profile_with_extra(Addresses)])
                end,
                lists:foreach(
                    fun(Addresses) -> ?assertEqual(ok, Check(Addresses)) end,
                    [[], [V4], [V6], [V4, V6], [V6, V4]]
                ),
                lists:foreach(
                    fun(Addresses) ->
                        ?assertMatch(
                            {error, #{
                                result_code := 5004,
                                failed_avp := #diameter_avp{code = 848, vendor_id = 10415}
                            }},
                            Check(Addresses)
                        )
                    end,
                    [[V4, OtherV4], [V6, OtherV6]]
                )
            end,
            [{'ULA', [make_avp('Subscriber-Status'), make_avp('AMBR')]}, {'IDR', []}]
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

missing_service_selection_predecoded_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Packet = decode('IDR', command_wire('IDR')),
        Apn = [
            #diameter_avp{code = 1430, vendor_id = 10415, type = 'Grouped'},
            wire_avp('Context-Identifier', <<1:32>>),
            make_avp('PDN-Type'),
            wire_avp('EPS-Subscribed-QoS-Profile', <<>>),
            wire_avp('AMBR', <<>>)
        ],
        Profile = [
            #diameter_avp{code = 1429, vendor_id = 10415, type = 'Grouped'},
            make_avp('All-APN-Configurations-Included-Indicator'),
            wire_avp('Context-Identifier', <<1:32>>),
            Apn
        ],
        Subscription = [#diameter_avp{code = 1400, vendor_id = 10415, type = 'Grouped'}, Profile],
        ?assertMatch(
            {error, #{
                result_code := 5005,
                failed_avp := #diameter_avp{code = 493, vendor_id = undefined}
            }},
            necto_diameter_s6a_validation:validate(
                Packet#diameter_packet{
                    bin = undefined,
                    avps = Packet#diameter_packet.avps ++ [Subscription]
                },
                request
            )
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

monitoring_value_domains_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Check = fun(Name, Value) ->
            Avp = wire_avp(Name, <<Value:32>>),
            Report = wire_group('Service-Report', [Avp#diameter_avp{is_mandatory = false}]),
            validate_subscription('IDR', [Report#diameter_avp{is_mandatory = false}])
        end,
        lists:foreach(
            fun({Name, Code, Max}) ->
                lists:foreach(
                    fun(Value) -> ?assertEqual(ok, Check(Name, Value)) end,
                    lists:seq(0, Max)
                ),
                lists:foreach(
                    fun(Value) ->
                        ?assertMatch(
                            {error, #{
                                result_code := 5004,
                                failed_avp := #diameter_avp{code = Code, vendor_id = 10415}
                            }},
                            Check(Name, Value)
                        )
                    end,
                    [Max + 1, 16#FFFFFFFF]
                )
            end,
            [
                {'Periodic-Communication-Indicator', 3115, 1},
                {'Stationary-Indication', 3119, 1},
                {'Roaming-Information', 3139, 1},
                {'Reachability-Information', 3140, 1},
                {'Node-Type', 3153, 2},
                {'Loss-Of-Connectivity-Reason', 3162, 5},
                {'Type-Of-External-Identifier', 3168, 1}
            ]
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

communication_pattern_period_conditions_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Check = fun(Indicator, Times) ->
            Set = wire_group('Communication-Pattern-Set', Indicator ++ Times),
            Pattern = wire_group('AESE-Communication-Pattern', [
                wire_avp('SCEF-ID', <<"scef.example.net">>),
                wire_avp('SCEF-Reference-ID', <<1:32>>),
                Set
            ]),
            validate_subscription('IDR', [Pattern])
        end,
        Periodic = [wire_avp('Periodic-Communication-Indicator', <<0:32>>)],
        OnDemand = [wire_avp('Periodic-Communication-Indicator', <<1:32>>)],
        ?assertEqual(ok, Check([], [])),
        ?assertEqual(ok, Check(OnDemand, [])),
        lists:foreach(
            fun({Name, Code}) ->
                Time = wire_avp(Name, <<5:32>>),
                ?assertEqual(ok, Check(Periodic, [Time])),
                lists:foreach(
                    fun(Indicator) ->
                        ?assertMatch(
                            {error, #{
                                result_code := 5008,
                                failed_avp := #diameter_avp{code = Code, vendor_id = 10415}
                            }},
                            Check(Indicator, [Time])
                        )
                    end,
                    [[], OnDemand]
                )
            end,
            [{'Communication-Duration-Time', 3116}, {'Periodic-Time', 3117}]
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

monitoring_location_value_domains_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Check = fun(Name, Value) ->
            Location = wire_group('Location-Information-Configuration', [
                wire_avp(Name, <<Value:32>>)
            ]),
            Monitor = wire_group('Monitoring-Event-Configuration', [
                wire_avp('SCEF-ID', <<"scef.example.net">>),
                wire_avp('SCEF-Realm', <<"example.net">>),
                wire_avp('SCEF-Reference-ID', <<1:32>>),
                wire_avp('Monitoring-Type', <<2:32>>),
                Location
            ]),
            validate_subscription('IDR', [Monitor])
        end,
        lists:foreach(
            fun({Name, Code, Max}) ->
                lists:foreach(
                    fun(Value) -> ?assertEqual(ok, Check(Name, Value)) end,
                    lists:seq(0, Max)
                ),
                lists:foreach(
                    fun(Value) ->
                        ?assertMatch(
                            {error, #{
                                result_code := 5004,
                                failed_avp := #diameter_avp{code = Code, vendor_id = 10415}
                            }},
                            Check(Name, Value)
                        )
                    end,
                    [Max + 1, 16#FFFFFFFF]
                )
            end,
            [{'MONTE-Location-Type', 3136, 1}, {'Accuracy', 3137, 4}]
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

battery_indicator_conditions_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Check = fun(Value) ->
            Set = wire_group('Communication-Pattern-Set', [
                wire_avp('Battery-Indicator', <<Value:32>>)
            ]),
            Pattern = wire_group('AESE-Communication-Pattern', [
                wire_avp('SCEF-ID', <<"scef.example.net">>),
                wire_avp('SCEF-Reference-ID', <<1:32>>),
                Set
            ]),
            validate_subscription('IDR', [Pattern])
        end,
        lists:foreach(
            fun(Value) -> ?assertEqual(ok, Check(Value)) end,
            [0, 1, 2, 4, 6, 16#80000001]
        ),
        lists:foreach(
            fun(Value) ->
                ?assertMatch(
                    {error, #{
                        result_code := 5004,
                        failed_avp := #diameter_avp{code = 3185, vendor_id = 10415}
                    }},
                    Check(Value)
                )
            end,
            [3, 5, 7, 16#80000003]
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

monitoring_status_and_traffic_domains_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Status = fun(Value) ->
            Pdn = wire_group('PDN-Connectivity-Status-Report', [
                wire_avp('Service-Selection', <<"synthetic">>),
                wire_avp('PDN-Connectivity-Status-Type', <<Value:32>>)
            ]),
            validate_monitoring_report([wire_avp('Monitoring-Type', <<4:32>>), Pdn])
        end,
        Traffic = fun(Value) ->
            Set = wire_group('Communication-Pattern-Set', [
                wire_avp('Traffic-Profile', <<Value:32>>)
            ]),
            Pattern = wire_group('AESE-Communication-Pattern', [
                wire_avp('SCEF-ID', <<"scef.example.net">>),
                wire_avp('SCEF-Reference-ID', <<1:32>>),
                Set
            ]),
            validate_subscription('IDR', [Pattern])
        end,
        lists:foreach(
            fun({Check, Code, Max}) ->
                lists:foreach(fun(Value) -> ?assertEqual(ok, Check(Value)) end, lists:seq(0, Max)),
                lists:foreach(
                    fun(Value) ->
                        ?assertMatch(
                            {error, #{
                                result_code := 5004,
                                failed_avp := #diameter_avp{code = Code, vendor_id = 10415}
                            }},
                            Check(Value)
                        )
                    end,
                    [Max + 1, 16#FFFFFFFF]
                )
            end,
            [{Status, 3182, 1}, {Traffic, 3183, 4}]
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

monitoring_report_type_domain_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Check = fun(Value) ->
            Extra =
                case Value of
                    1 -> [wire_avp('Reachability-Information', <<1:32>>)];
                    _ -> []
                end,
            validate_monitoring_report([wire_avp('Monitoring-Type', <<Value:32>>) | Extra])
        end,
        lists:foreach(fun(Value) -> ?assertEqual(ok, Check(Value)) end, lists:seq(0, 11)),
        lists:foreach(
            fun(Value) ->
                ?assertMatch(
                    {error, #{
                        result_code := 5004,
                        failed_avp := #diameter_avp{code = 3127, vendor_id = 10415}
                    }},
                    Check(Value)
                )
            end,
            [12, 16#FFFFFFFF]
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

monitoring_report_conditions_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Type = fun(Value) -> wire_avp('Monitoring-Type', <<Value:32>>) end,
        Reachability = fun(Value) -> wire_avp('Reachability-Information', <<Value:32>>) end,
        Pdn = fun(Value) ->
            wire_group('PDN-Connectivity-Status-Report', [
                wire_avp('Service-Selection', <<"synthetic">>),
                wire_avp('PDN-Connectivity-Status-Type', <<Value:32>>)
            ])
        end,
        ?assertEqual(ok, validate_monitoring_report([Type(1), Reachability(1)])),
        ?assertMatch(
            {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 3140}}},
            validate_monitoring_report([Type(1)])
        ),
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 3140}}},
            validate_monitoring_report([Type(1), Reachability(0)])
        ),
        ?assertEqual(ok, validate_monitoring_report([Type(10)])),
        ?assertEqual(ok, validate_monitoring_report([Type(10), Pdn(0)])),
        ?assertEqual(ok, validate_monitoring_report([Type(4), Pdn(1)])),
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 3182}}},
            validate_monitoring_report([Type(10), Pdn(1)])
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

pdn_status_report_addresses_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Check = fun(Extra) ->
            Pdn = wire_group('PDN-Connectivity-Status-Report', [
                wire_avp('Service-Selection', <<"synthetic">>),
                wire_avp('PDN-Connectivity-Status-Type', <<0:32>>)
                | Extra
            ]),
            validate_monitoring_report([wire_avp('Monitoring-Type', <<10:32>>), Pdn])
        end,
        IPv4 = wire_avp('Served-Party-IP-Address', <<1:16, 192, 0, 2, 1>>),
        IPv6 = wire_avp('Served-Party-IP-Address', <<2:16, 16#20010DB800000000:64, 0:64>>),
        IPv6Address = wire_avp('Served-Party-IP-Address', <<2:16, 16#20010DB800000000:64, 1:64>>),
        V4Type = wire_avp('PDN-Type', <<0:32>>),
        V6Type = wire_avp('PDN-Type', <<1:32>>),
        Dual = wire_avp('PDN-Type', <<2:32>>),
        ?assertEqual(ok, Check([V4Type, IPv4])),
        ?assertEqual(ok, Check([V6Type, IPv6])),
        ?assertEqual(ok, Check([V6Type, IPv6Address])),
        ?assertEqual(ok, Check([Dual, IPv4, IPv6])),
        ?assertEqual(ok, Check([Dual, IPv6, IPv4])),
        ?assertMatch(
            {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 1456}}},
            Check([IPv4])
        ),
        ?assertMatch(
            {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 1456}}},
            Check([IPv4, IPv6])
        ),
        lists:foreach(
            fun(Extra) ->
                ?assertMatch(
                    {error, #{
                        result_code := 5004,
                        failed_avp := #diameter_avp{code = 848, vendor_id = 10415}
                    }},
                    Check(Extra)
                )
            end,
            [
                [Dual, IPv4, IPv4],
                [Dual, IPv6, IPv6],
                [V4Type, IPv4, IPv6]
            ]
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

pdn_status_report_conditions_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Check = fun(Extra) ->
            Pdn = wire_group('PDN-Connectivity-Status-Report', [
                wire_avp('Service-Selection', <<"synthetic">>),
                wire_avp('PDN-Connectivity-Status-Type', <<0:32>>)
                | Extra
            ]),
            validate_monitoring_report([wire_avp('Monitoring-Type', <<10:32>>), Pdn])
        end,
        NonIp = wire_avp('Non-IP-PDN-Type-Indicator', <<1:32>>),
        Delivery = wire_avp('Non-IP-Data-Delivery-Mechanism', <<0:32>>),
        lists:foreach(
            fun(Value) -> ?assertEqual(ok, Check([wire_avp('PDN-Type', <<Value:32>>)])) end,
            [0, 1, 2]
        ),
        ?assertEqual(ok, Check([NonIp, Delivery])),
        lists:foreach(
            fun({Extra, Result, Code}) ->
                ?assertMatch(
                    {error, #{
                        result_code := Result,
                        failed_avp := #diameter_avp{code = Code, vendor_id = 10415}
                    }},
                    Check(Extra)
                )
            end,
            [
                {[wire_avp('PDN-Type', <<3:32>>)], 5004, 1456},
                {[wire_avp('Non-IP-PDN-Type-Indicator', <<0:32>>)], 5004, 1681},
                {[NonIp], 5005, 1682},
                {[wire_avp('PDN-Type', <<0:32>>), NonIp, Delivery], 5008, 1681},
                {[wire_avp('PDN-Type', <<0:32>>), Delivery], 5008, 1682}
            ]
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

monitoring_configuration_conditions_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Scef = wire_avp('SCEF-ID', <<"scef.example.net">>),
        Realm = wire_avp('SCEF-Realm', <<"example.net">>),
        Reference = wire_avp('SCEF-Reference-ID', <<1:32>>),
        Deletion = wire_avp('SCEF-Reference-ID-for-Deletion', <<1:32>>),
        OneReport = wire_avp('Maximum-Number-of-Reports', <<1:32>>),
        Reports = wire_avp('Maximum-Number-of-Reports', <<2:32>>),
        Last = wire_group('Location-Information-Configuration', [
            wire_avp('MONTE-Location-Type', <<1:32>>)
        ]),
        Current = wire_group('Location-Information-Configuration', [
            wire_avp('MONTE-Location-Type', <<0:32>>),
            wire_avp('Accuracy', <<2:32>>)
        ]),
        Monitor = fun(Type, Extra) ->
            wire_group('Monitoring-Event-Configuration', [
                Scef, wire_avp('Monitoring-Type', <<Type:32>>) | Extra
            ])
        end,
        Check = fun(Group) -> validate_subscription('IDR', [Group]) end,
        ?assertEqual(ok, Check(Monitor(6, [Realm, Reference]))),
        ?assertEqual(ok, Check(Monitor(6, [Realm, Deletion, Reports]))),
        ?assertEqual(ok, Check(Monitor(11, [Realm, Reference]))),
        ?assertEqual(ok, Check(Monitor(12, [Realm, Deletion]))),
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 3127}}},
            Check(Monitor(12, [Realm, Reference]))
        ),
        ?assertEqual(ok, Check(Monitor(2, [Realm, Reference, OneReport]))),
        ?assertEqual(ok, Check(Monitor(2, [Realm, Reference, Reports, Current]))),
        Reachability = fun(Value) ->
            wire_group('UE-Reachability-Configuration', [
                wire_avp('Reachability-Type', <<Value:32>>)
            ])
        end,
        ?assertEqual(ok, Check(Monitor(1, [Realm, Reference, Reachability(2)]))),
        lists:foreach(
            fun(Value) ->
                ?assertMatch(
                    {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 3132}}},
                    Check(Monitor(1, [Realm, Reference, Reachability(Value)]))
                )
            end,
            [0, 1, 3]
        ),
        ?assertMatch(
            {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 1684}}},
            Check(Monitor(6, [Reference]))
        ),
        lists:foreach(
            fun({Command, Prefix}) ->
                ?assertMatch(
                    {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 3124}}},
                    validate_subscription(Command, Prefix ++ [Monitor(1, [Realm])])
                ),
                lists:foreach(
                    fun(Name) ->
                        ?assertEqual(
                            ok,
                            validate_subscription(
                                Command, Prefix ++ [Monitor(1, [Realm, make_avp(Name)])]
                            )
                        )
                    end,
                    [
                        'SCEF-Reference-ID',
                        'SCEF-Reference-ID-Ext',
                        'SCEF-Reference-ID-for-Deletion',
                        'SCEF-Reference-ID-for-Deletion-Ext'
                    ]
                )
            end,
            [{'IDR', []}, {'ULA', [make_avp('Subscriber-Status')]}]
        ),
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 3128}}},
            Check(Monitor(6, [Realm, Reference, Reports]))
        ),
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 3128}}},
            Check(Monitor(6, [Realm, make_avp('SCEF-Reference-ID-Ext'), OneReport]))
        ),
        lists:foreach(
            fun(Extra) ->
                ?assertMatch(
                    {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 3128}}},
                    Check(Monitor(2, [Realm, Reference, Reports | Extra]))
                )
            end,
            [[], [Last]]
        ),
        Pattern = fun(Extra) -> wire_group('AESE-Communication-Pattern', [Scef | Extra]) end,
        ?assertMatch(
            {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 3124}}},
            Check(Pattern([]))
        ),
        lists:foreach(
            fun(Name) -> ?assertEqual(ok, Check(Pattern([make_avp(Name)]))) end,
            [
                'SCEF-Reference-ID',
                'SCEF-Reference-ID-Ext',
                'SCEF-Reference-ID-for-Deletion',
                'SCEF-Reference-ID-for-Deletion-Ext'
            ]
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

pdp_context_conditions_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        IPv4 = wire_avp('PDP-Address', <<1:16, 127, 0, 0, 1>>),
        IPv6 = wire_avp('PDP-Address', <<2:16, 0:128>>),
        ExtIPv4 = wire_avp('Ext-PDP-Address', <<1:16, 127, 0, 0, 2>>),
        ExtIPv6 = wire_avp('Ext-PDP-Address', <<2:16, 0:128>>),
        ExtType = wire_avp('Ext-PDP-Type', <<16#8D>>),
        Delivery = wire_avp('Non-IP-Data-Delivery-Mechanism', <<1:32>>),
        Scef = wire_avp('SCEF-ID', <<"scef.example.net">>),
        lists:foreach(
            fun(Command) ->
                ?assertEqual(ok, validate_pdp_context(Command, <<16#21>>, [IPv4, ExtIPv6])),
                ?assertEqual(ok, validate_pdp_context(Command, <<16#57>>, [IPv6, ExtIPv4])),
                ?assertEqual(ok, validate_pdp_context(Command, <<16#21>>, [ExtType])),
                ?assertEqual(ok, validate_pdp_context(Command, <<16#57>>, [ExtType])),
                ?assertEqual(ok, validate_pdp_context(Command, <<16#02>>, [Delivery, Scef])),
                ?assertEqual(ok, validate_pdp_context(Command, <<16#57>>, [])),
                lists:foreach(
                    fun({Type, Extra, Code, FailedCode}) ->
                        ?assertMatch(
                            {error, #{
                                result_code := Code,
                                failed_avp := #diameter_avp{code = FailedCode}
                            }},
                            validate_pdp_context(Command, Type, Extra)
                        )
                    end,
                    [
                        {<<16#21>>, [ExtIPv6], 5008, 1621},
                        {<<16#21>>, [IPv4, ExtIPv4], 5004, 1621},
                        {<<16#57>>, [IPv6, ExtIPv6], 5004, 1621},
                        {<<16#02>>, [ExtType], 5008, 1620},
                        {<<16#21>>, [wire_avp('Ext-PDP-Type', <<16#21>>)], 5004, 1620},
                        {<<16#57>>, [wire_avp('Ext-PDP-Type', <<16#FF>>)], 5004, 1620},
                        {<<16#21>>, [wire_avp('Ext-PDP-Type', <<>>)], 5004, 1620},
                        {<<16#57>>, [wire_avp('Ext-PDP-Type', <<16#8D, 0>>)], 5004, 1620},
                        {<<16#21>>, [Delivery], 5008, 1682},
                        {<<16#02>>, [Scef], 5008, 3125},
                        {<<16#FF>>, [], 5004, 1470},
                        {<<16#21, 0>>, [], 5004, 1470}
                    ]
                )
            end,
            ['ULA', 'IDR']
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

dsr_monitoring_deletion_requires_scef_id_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Scef = wire_avp('SCEF-ID', <<"scef.example.net">>),
        ?assertEqual(ok, validate_dsr(0, [])),
        ?assertEqual(ok, validate_dsr(0, [Scef])),
        ?assertEqual(ok, validate_dsr(1 bsl 21, [Scef])),
        ?assertMatch(
            {error, #{
                result_code := 5005,
                failed_avp := #diameter_avp{code = 3125, vendor_id = 10415}
            }},
            validate_dsr(1 bsl 21, [])
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

dsr_withdrawal_dependencies_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Trace = wire_avp('Trace-Reference', <<0:48>>),
        Context = wire_avp('Context-Identifier', <<1:32>>),
        ZeroContext = wire_avp('Context-Identifier', <<0:32>>),
        Ts = wire_avp('TS-Code', <<0>>),
        Ss = wire_avp('SS-Code', <<0>>),
        Edrx = wire_group('eDRX-Related-RAT', [wire_avp('RAT-Type', <<1004:32>>)]),
        External = wire_avp('External-Identifier', <<"synthetic@example.net">>),
        lists:foreach(
            fun({Avp, Code, ValidFlags}) ->
                ?assertMatch(
                    {error, #{result_code := 5004, failed_avp := #diameter_avp{code = Code}}},
                    validate_dsr(0, [Avp])
                ),
                lists:foreach(
                    fun(Flags) -> ?assertEqual(ok, validate_dsr(Flags, [Avp])) end,
                    ValidFlags
                )
            end,
            [
                {Trace, 1459, [1 bsl 8]},
                {Context, 1423, [1 bsl 3, 1 bsl 6]},
                {Ts, 1487, [1 bsl 13]},
                {Ss, 1476, [1 bsl 12, 1 bsl 13]},
                {Edrx, 1705, [1 bsl 30]},
                {External, 3111, [1 bsl 26]}
            ]
        ),
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 1423}}},
            validate_dsr(1 bsl 3, [ZeroContext])
        ),
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 1421}}},
            validate_dsr((1 bsl 3) bor (1 bsl 6), [])
        ),
        ?assertEqual(ok, validate_dsr(1 bsl 30, [])),
        ?assertEqual(ok, validate_dsr(1 bsl 26, []))
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

rsr_subscription_conditions_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Reset = wire_avp('Reset-ID', <<"reset-1">>),
        Subscription = wire_group('Subscription-Data', []),
        Deletion = wire_group('Subscription-Data-Deletion', [
            wire_avp('DSR-Flags', <<0:32>>)
        ]),
        ?assertEqual(ok, validate_rsr([])),
        ?assertEqual(ok, validate_rsr([Reset])),
        ?assertEqual(ok, validate_rsr([Reset, Subscription])),
        ?assertEqual(ok, validate_rsr([Reset, Deletion])),
        ?assertMatch(
            {error, #{result_code := 5008, failed_avp := #diameter_avp{code = 1400}}},
            validate_rsr([Subscription])
        ),
        ?assertMatch(
            {error, #{result_code := 5008, failed_avp := #diameter_avp{code = 1685}}},
            validate_rsr([Deletion])
        ),
        ?assertMatch(
            {error, #{result_code := 5008, failed_avp := #diameter_avp{code = 1685}}},
            validate_rsr([Reset, Subscription, Deletion])
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

apn_configuration_dependencies_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Allocation = make_avp('PDN-GW-Allocation-Type'),
        Agent = make_avp('MIP6-Agent-Info'),
        Indicator = wire_avp('Non-IP-PDN-Type-Indicator', <<1:32>>),
        FalseIndicator = wire_avp('Non-IP-PDN-Type-Indicator', <<0:32>>),
        Delivery = wire_avp('Non-IP-Data-Delivery-Mechanism', <<1:32>>),
        OtherDelivery = wire_avp('Non-IP-Data-Delivery-Mechanism', <<0:32>>),
        ScefId = wire_avp('SCEF-ID', <<"scef.example.net">>),
        ScefRealm = wire_avp('SCEF-Realm', <<"example.net">>),
        lists:foreach(
            fun(Command) ->
                Prefix =
                    case Command of
                        'ULA' -> [make_avp('Subscriber-Status'), make_avp('AMBR')];
                        'IDR' -> []
                    end,
                Check = fun(Extra) ->
                    validate_subscription(Command, Prefix ++ [apn_profile_with_extra(Extra)])
                end,
                ?assertEqual(ok, Check([Allocation, Agent])),
                ?assertEqual(ok, Check([Indicator, Delivery, ScefId, ScefRealm])),
                ?assertEqual(ok, Check([Indicator, OtherDelivery])),
                lists:foreach(
                    fun({Extra, Code}) ->
                        ?assertMatch(
                            {error, #{
                                result_code := 5004, failed_avp := #diameter_avp{code = Code}
                            }},
                            Check(Extra)
                        )
                    end,
                    [
                        {[Allocation], 1438},
                        {[Delivery], 1682},
                        {[FalseIndicator, Delivery], 1682},
                        {[ScefId], 3125},
                        {[Indicator, ScefId], 3125},
                        {[Indicator, OtherDelivery, ScefId], 3125},
                        {[Indicator, OtherDelivery, ScefRealm], 1684}
                    ]
                )
            end,
            ['ULA', 'IDR']
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

ula_flags_require_success_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        ?assertEqual(ok, necto_diameter_s6a_validation:validate(ula_with_flags(2001, true), answer)),
        ?assertEqual(ok, necto_diameter_s6a_validation:validate(ula_with_flags(5003, false), answer)),
        ?assertMatch(
            {error, #{
                result_code := 5004,
                failed_avp := #diameter_avp{code = 1406, vendor_id = 10415}
            }},
            necto_diameter_s6a_validation:validate(ula_with_flags(5003, true), answer)
        ),
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 1406}}},
            necto_diameter_s6a_validation:validate(ula_with_flags(experimental, true), answer)
        ),
        ?assertMatch(
            {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 268}}},
            necto_diameter_s6a_validation:validate(ula_with_flags(no_result, true), answer)
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

pua_flags_require_success_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        ?assertEqual(
            ok,
            necto_diameter_s6a_validation:validate(
                answer_with_flags('PUA', 'PUA-Flags', 2001, true), answer
            )
        ),
        ?assertEqual(
            ok,
            necto_diameter_s6a_validation:validate(
                answer_with_flags('PUA', 'PUA-Flags', 5003, false), answer
            )
        ),
        lists:foreach(
            fun(Result) ->
                ?assertMatch(
                    {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 1442}}},
                    necto_diameter_s6a_validation:validate(
                        answer_with_flags('PUA', 'PUA-Flags', Result, true), answer
                    )
                )
            end,
            [5003, experimental]
        ),
        ?assertMatch(
            {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 268}}},
            necto_diameter_s6a_validation:validate(
                answer_with_flags('PUA', 'PUA-Flags', no_result, true), answer
            )
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

ula_nested_qos_enum_domains_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        ValidQci =
            lists:seq(1, 9) ++ lists:seq(65, 67) ++ lists:seq(69, 76) ++
                [79, 80] ++ lists:seq(82, 85) ++ lists:seq(128, 254),
        lists:foreach(
            fun({Qci, Capability, Vulnerability}) ->
                Packet = qos_ula_packet(Qci, Capability, Vulnerability),
                ?assertEqual([], Packet#diameter_packet.errors),
                ?assertEqual(ok, necto_diameter_s6a_validation:validate(Packet, answer))
            end,
            [{Qci, 1, 0} || Qci <- ValidQci]
        ),
        InvalidQci =
            [0] ++ lists:seq(10, 64) ++ [68] ++ lists:seq(77, 78) ++ [81] ++
                lists:seq(86, 127) ++ [255, 256, 16#FFFFFFFF],
        lists:foreach(
            fun(Qci) ->
                ?assertMatch(
                    {error, #{result_code := 5004}},
                    necto_diameter_s6a_validation:validate(qos_ula_packet(Qci, 1, 0), answer)
                )
            end,
            InvalidQci
        ),
        lists:foreach(
            fun({Capability, Vulnerability}) ->
                ?assertMatch(
                    {error, #{result_code := 5004}},
                    necto_diameter_s6a_validation:validate(qos_ula_packet(9, Capability, Vulnerability), answer)
                )
            end,
            [{2, 0}, {1, 2}]
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

protocol_error_answer_validation_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Header = #diameter_header{
            version = 1,
            cmd_code = 316,
            application_id = 16777251,
            hop_by_hop_id = 1,
            end_to_end_id = 1,
            is_request = false,
            is_proxiable = true,
            is_error = true
        },
        Avps = [
            #diameter_avp{code = 263, data = <<"f12-error;1">>},
            #diameter_avp{code = 264, data = <<"hss.example.net">>},
            #diameter_avp{code = 268, data = <<3004:32>>},
            #diameter_avp{code = 296, data = <<"home.example.net">>}
        ],
        #diameter_packet{bin = Wire} = diameter_codec:encode(
            diameter_gen_base_rfc6733, [Header | Avps]
        ),
        Packet = diameter_codec:decode(diameter_gen_base_rfc6733, Wire),
        ?assertEqual(ok, necto_diameter_s6a_validation:validate(Packet, answer)),
        Experimental = wire_group('Experimental-Result', [
            wire_avp('Vendor-Id', <<10415:32>>),
            wire_avp('Experimental-Result-Code', <<5001:32>>)
        ]),
        #diameter_packet{bin = ExtendedWire} = diameter_codec:encode(
            diameter_gen_base_rfc6733, [Header | Avps ++ [Experimental]]
        ),
        Extended = diameter_codec:decode(diameter_gen_base_rfc6733, ExtendedWire),
        ?assertEqual(ok, necto_diameter_s6a_validation:validate(Extended, answer)),
        #diameter_packet{bin = VendorWire} = diameter_codec:encode(
            diameter_gen_relay, [Header | Avps ++ [wire_avp('ULR-Flags', <<0:32>>)]]
        ),
        VendorPacket = diameter_codec:decode(diameter_gen_relay, VendorWire),
        ?assertEqual(ok, necto_diameter_s6a_validation:validate(VendorPacket, answer)),
        CheckRootExtension = fun(Extension) ->
            #diameter_packet{bin = ExtensionWire} = diameter_codec:encode(
                diameter_gen_relay, [Header | Avps ++ [Extension]]
            ),
            necto_diameter_s6a_validation:validate(
                diameter_codec:decode(diameter_gen_relay, ExtensionWire), answer
            )
        end,
        ?assertMatch(
            {error, #{result_code := 5014, failed_avp := #diameter_avp{code = 1405}}},
            CheckRootExtension(wire_avp('ULR-Flags', <<1>>))
        ),
        ?assertEqual(
            ok,
            CheckRootExtension(wire_group('CSG-Subscription-Data', [wire_avp('CSG-Id', <<32:32>>)]))
        ),
        ?assertMatch(
            {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 1436}}},
            CheckRootExtension(wire_group('CSG-Subscription-Data', []))
        ),
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 3185}}},
            CheckRootExtension(wire_avp('Battery-Indicator', <<7:32>>))
        ),
        lists:foreach(
            fun(Mandatory) ->
                ?assertEqual(
                    ok,
                    CheckRootExtension(#diameter_avp{
                        code = 999999, vendor_id = 10415, is_mandatory = Mandatory, data = <<>>
                    })
                )
            end,
            [false, true]
        ),
        ProxyInfo = wire_group('Proxy-Info', [
            wire_avp('Proxy-Host', <<"proxy.example.net">>),
            wire_avp('Proxy-State', <<"synthetic">>)
        ]),
        #diameter_packet{bin = ProxiedWire} = diameter_codec:encode(
            diameter_gen_relay, [Header | Avps ++ [ProxyInfo, ProxyInfo]]
        ),
        Proxied = diameter_codec:decode(diameter_gen_relay, ProxiedWire),
        ?assertEqual(ok, necto_diameter_s6a_validation:validate(Proxied, answer)),
        ExtendedProxy = wire_group('Proxy-Info', [
            wire_avp('Proxy-Host', <<"proxy.example.net">>),
            wire_avp('Proxy-State', <<"synthetic">>),
            wire_avp('ULR-Flags', <<0:32>>),
            wire_avp('ULA-Flags', <<0:32>>)
        ]),
        #diameter_packet{bin = ExtendedProxyWire} = diameter_codec:encode(
            diameter_gen_relay, [Header | Avps ++ [ExtendedProxy]]
        ),
        ?assertEqual(
            ok,
            necto_diameter_s6a_validation:validate(
                diameter_codec:decode(diameter_gen_relay, ExtendedProxyWire), answer
            )
        ),
        CheckGroupedExtension = fun(Members) ->
            Group = wire_group('CSG-Subscription-Data', Members),
            Proxy = wire_group('Proxy-Info', [
                wire_avp('Proxy-Host', <<"proxy.example.net">>),
                wire_avp('Proxy-State', <<"synthetic">>),
                Group
            ]),
            #diameter_packet{bin = GroupWire} = diameter_codec:encode(
                diameter_gen_relay, [Header | Avps ++ [Proxy]]
            ),
            necto_diameter_s6a_validation:validate(
                diameter_codec:decode(diameter_gen_relay, GroupWire), answer
            )
        end,
        CsgId = wire_avp('CSG-Id', <<32:32>>),
        ?assertEqual(ok, CheckGroupedExtension([CsgId])),
        ?assertMatch({error, #{result_code := 5005}}, CheckGroupedExtension([])),
        ?assertMatch(
            {error, #{result_code := 5014}},
            CheckGroupedExtension([wire_avp('CSG-Id', <<1>>)])
        ),
        ?assertMatch(
            {error, #{result_code := 5001}},
            CheckGroupedExtension([
                CsgId,
                #diameter_avp{code = 999999, vendor_id = 10415, is_mandatory = true, data = <<>>}
            ])
        ),
        OptionalBadGroup = (wire_group('CSG-Subscription-Data', []))#diameter_avp{
            is_mandatory = false
        },
        OptionalGroupProxy = wire_group('Proxy-Info', [
            wire_avp('Proxy-Host', <<"proxy.example.net">>),
            wire_avp('Proxy-State', <<"synthetic">>),
            OptionalBadGroup
        ]),
        #diameter_packet{bin = OptionalGroupWire} = diameter_codec:encode(
            diameter_gen_relay, [Header | Avps ++ [OptionalGroupProxy]]
        ),
        ?assertMatch(
            {error, #{result_code := 5005}},
            necto_diameter_s6a_validation:validate(
                diameter_codec:decode(diameter_gen_relay, OptionalGroupWire), answer
            )
        ),
        Pdp = wire_group('PDP-Context', [
            wire_avp('Context-Identifier', <<1:32>>),
            wire_avp('PDP-Type', <<16#21>>),
            wire_avp('QoS-Subscribed', <<0>>),
            wire_avp('Service-Selection', <<"synthetic">>),
            wire_avp('Ext-PDP-Type', <<16#21>>)
        ]),
        PdpProxy = wire_group('Proxy-Info', [
            wire_avp('Proxy-Host', <<"proxy.example.net">>),
            wire_avp('Proxy-State', <<"synthetic">>),
            Pdp
        ]),
        #diameter_packet{bin = PdpProxyWire} = diameter_codec:encode(
            diameter_gen_relay, [Header | Avps ++ [PdpProxy]]
        ),
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 1620}}},
            necto_diameter_s6a_validation:validate(
                diameter_codec:decode(diameter_gen_relay, PdpProxyWire), answer
            )
        ),
        OptionalPdpProxy = wire_group('Proxy-Info', [
            wire_avp('Proxy-Host', <<"proxy.example.net">>),
            wire_avp('Proxy-State', <<"synthetic">>),
            Pdp#diameter_avp{is_mandatory = false}
        ]),
        #diameter_packet{bin = OptionalPdpWire} = diameter_codec:encode(
            diameter_gen_relay, [Header | Avps ++ [OptionalPdpProxy]]
        ),
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 1620}}},
            necto_diameter_s6a_validation:validate(
                diameter_codec:decode(diameter_gen_relay, OptionalPdpWire), answer
            )
        ),
        BadExtensionProxy = wire_group('Proxy-Info', [
            wire_avp('Proxy-Host', <<"proxy.example.net">>),
            wire_avp('Proxy-State', <<"synthetic">>),
            wire_avp('ULR-Flags', <<1>>)
        ]),
        #diameter_packet{bin = BadExtensionProxyWire} = diameter_codec:encode(
            diameter_gen_relay, [Header | Avps ++ [BadExtensionProxy]]
        ),
        ?assertMatch(
            {error, #{result_code := 5014, failed_avp := #diameter_avp{code = 284}}},
            necto_diameter_s6a_validation:validate(
                diameter_codec:decode(diameter_gen_relay, BadExtensionProxyWire), answer
            )
        ),
        UnknownExtensionProxy = wire_group('Proxy-Info', [
            wire_avp('Proxy-Host', <<"proxy.example.net">>),
            wire_avp('Proxy-State', <<"synthetic">>),
            wire_avp('ULR-Flags', <<0:32>>),
            #diameter_avp{code = 999999, vendor_id = 10415, is_mandatory = true, data = <<0:32>>}
        ]),
        #diameter_packet{bin = UnknownExtensionProxyWire} = diameter_codec:encode(
            diameter_gen_relay, [Header | Avps ++ [UnknownExtensionProxy]]
        ),
        ?assertMatch(
            {error, #{result_code := 5001, failed_avp := #diameter_avp{code = 284}}},
            necto_diameter_s6a_validation:validate(
                diameter_codec:decode(diameter_gen_relay, UnknownExtensionProxyWire), answer
            )
        ),
        FailedAvp = wire_group('Failed-AVP', [wire_avp('ULR-Flags', <<0:32>>)]),
        #diameter_packet{bin = FailedWire} = diameter_codec:encode(
            diameter_gen_relay, [Header | Avps ++ [FailedAvp, wire_avp('ULR-Flags', <<0:32>>)]]
        ),
        FailedPacket = diameter_codec:decode(diameter_gen_relay, FailedWire),
        ?assertEqual(ok, necto_diameter_s6a_validation:validate(FailedPacket, answer)),
        lists:foreach(
            fun({Members, MissingCode}) ->
                Group = wire_group('Experimental-Result', Members),
                #diameter_packet{bin = InvalidGroupWire} = diameter_codec:encode(
                    diameter_gen_relay,
                    [Header | Avps ++ [wire_avp('ULR-Flags', <<0:32>>), Group]]
                ),
                InvalidGroup = diameter_codec:decode(diameter_gen_relay, InvalidGroupWire),
                ?assertMatch(
                    {error, #{
                        result_code := 5005,
                        failed_avp := #diameter_avp{
                            code = 297, data = [#diameter_avp{code = MissingCode}]
                        }
                    }},
                    necto_diameter_s6a_validation:validate(InvalidGroup, answer)
                )
            end,
            [
                {[wire_avp('Experimental-Result-Code', <<5001:32>>)], 266},
                {[wire_avp('Vendor-Id', <<10415:32>>)], 298}
            ]
        ),
        BadProxy = wire_group('Proxy-Info', [wire_avp('Proxy-Host', <<"proxy.example.net">>)]),
        #diameter_packet{bin = BadProxyWire} = diameter_codec:encode(
            diameter_gen_relay, [Header | Avps ++ [BadProxy, wire_avp('ULR-Flags', <<0:32>>)]]
        ),
        ?assertMatch(
            {error, #{
                result_code := 5005,
                failed_avp := #diameter_avp{code = 284, data = [#diameter_avp{code = 33}]}
            }},
            necto_diameter_s6a_validation:validate(
                diameter_codec:decode(diameter_gen_relay, BadProxyWire), answer
            )
        ),
        BadProxyWithExtension = wire_group('Proxy-Info', [
            wire_avp('Proxy-Host', <<"proxy.example.net">>),
            wire_avp('ULR-Flags', <<0:32>>)
        ]),
        #diameter_packet{bin = BadProxyWithExtensionWire} = diameter_codec:encode(
            diameter_gen_relay, [Header | Avps ++ [BadProxyWithExtension]]
        ),
        ?assertMatch(
            {error, #{
                result_code := 5005,
                failed_avp := #diameter_avp{code = 284, data = [#diameter_avp{code = 33}]}
            }},
            necto_diameter_s6a_validation:validate(
                diameter_codec:decode(diameter_gen_relay, BadProxyWithExtensionWire), answer
            )
        ),
        BadOriginState = #diameter_avp{code = 278, data = <<1>>},
        #diameter_packet{bin = BadOriginStateWire} = diameter_codec:encode(
            diameter_gen_relay, [Header | Avps ++ [BadOriginState]]
        ),
        ?assertMatch(
            {error, #{result_code := 5014, failed_avp := #diameter_avp{code = 278}}},
            necto_diameter_s6a_validation:validate(
                diameter_codec:decode(diameter_gen_relay, BadOriginStateWire), answer
            )
        ),
        MissingResult = Extended#diameter_packet{
            bin = undefined,
            avps = [
                Avp
             || Avp <- Extended#diameter_packet.avps,
                not is_record(Avp, diameter_avp) orelse Avp#diameter_avp.code =/= 268
            ]
        },
        ?assertMatch(
            {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 268}}},
            necto_diameter_s6a_validation:validate(MissingResult, answer)
        ),
        lists:foreach(
            fun(Code) ->
                #diameter_packet{bin = MissingOriginWire} = diameter_codec:encode(
                    diameter_gen_relay,
                    [Header | [Avp || Avp <- Avps, Avp#diameter_avp.code =/= Code]]
                ),
                RelayPacket = diameter_codec:decode(diameter_gen_relay, MissingOriginWire),
                ?assertMatch(
                    {error, #{result_code := 5005, failed_avp := #diameter_avp{code = Code}}},
                    necto_diameter_s6a_validation:validate(RelayPacket, answer)
                )
            end,
            [264, 296]
        ),
        lists:foreach(
            fun({_Name, Code, Value, AlreadyPresent}) ->
                Additional =
                    case AlreadyPresent of
                        true -> [Value];
                        false -> [Value, Value]
                    end,
                #diameter_packet{bin = DuplicateWire} = diameter_codec:encode(
                    diameter_gen_relay, [Header | Avps ++ Additional]
                ),
                Duplicate = diameter_codec:decode(diameter_gen_relay, DuplicateWire),
                ?assertMatch(
                    {error, #{result_code := 5009, failed_avp := #diameter_avp{code = Code}}},
                    necto_diameter_s6a_validation:validate(Duplicate, answer)
                )
            end,
            [
                {'Session-Id', 263, wire_avp('Session-Id', <<"duplicate">>), true},
                {'Origin-Host', 264, wire_avp('Origin-Host', <<"hss.example.net">>), true},
                {'Result-Code', 268, wire_avp('Result-Code', <<3004:32>>), true},
                {'Origin-Realm', 296, wire_avp('Origin-Realm', <<"example.net">>), true},
                {'Origin-State-Id', 278, #diameter_avp{code = 278, data = <<1:32>>}, false},
                {'Error-Message', 281, #diameter_avp{code = 281, data = <<"error">>}, false},
                {'Error-Reporting-Host', 294,
                    #diameter_avp{code = 294, data = <<"hss.example.net">>}, false},
                {'Experimental-Result', 297, Experimental, false},
                {'Failed-AVP', 279, wire_group('Failed-AVP', [wire_avp('Result-Code', <<0:32>>)]),
                    false}
            ]
        ),
        lists:foreach(
            fun(Code) ->
                lists:foreach(
                    fun(Flags) ->
                        Invalid = diameter_codec:decode(
                            diameter_gen_base_rfc6733, append_session_avp(Wire, Code, Flags)
                        ),
                        ?assertMatch(
                            {error, #{
                                result_code := 5008, failed_avp := #diameter_avp{code = Code}
                            }},
                            necto_diameter_s6a_validation:validate(Invalid, answer)
                        )
                    end,
                    [0, 64]
                )
            end,
            [27, 291]
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

command_pairs() ->
    [
        {'ULR', 'ULA'},
        {'CLR', 'CLA'},
        {'AIR', 'AIA'},
        {'IDR', 'IDA'},
        {'DSR', 'DSA'},
        {'PUR', 'PUA'},
        {'RSR', 'RSA'},
        {'NOR', 'NOA'}
    ].

assert_dictionary_valid(Command) ->
    Packet = decode(Command, command_wire(Command)),
    #diameter_packet{errors = Errors} = Packet,
    ?assertEqual(ok, necto_diameter_s6a_validation:validate(Packet, direction(Command))),
    ?assertEqual({Command, []}, {Command, Errors}).

assert_missing_required(Command) ->
    Missing = first_required_avp(Command),
    Wire = command_wire(Command, Missing),
    Packet = decode(Command, Wire),
    #diameter_packet{errors = Errors} = Packet,
    ?assert(
        lists:any(fun error_is_missing_avp/1, Errors),
        {Command, Missing, Errors}
    ),
    ?assertMatch(
        {error, #{result_code := 5005}},
        necto_diameter_s6a_validation:validate(Packet, direction(Command))
    ).

command_wire(Command) ->
    command_wire(Command, undefined).

command_with_extras(Command, Extra) ->
    #diameter_packet{header = Header} = decode(Command, command_wire(Command)),
    Mandatory = [make_avp(Name) || {Name, 1} <- ?DICTIONARY:avp_arity(Command)],
    Result =
        case Header#diameter_header.is_request of
            true -> [];
            false -> [wire_avp('Result-Code', <<2001:32>>)]
        end,
    #diameter_packet{bin = Wire} = diameter_codec:encode(
        ?DICTIONARY, [Header | Mandatory ++ Result ++ Extra]
    ),
    Packet = decode(Command, Wire),
    ?assertEqual([], Packet#diameter_packet.errors),
    Packet.

command_wire(Command, Missing) ->
    command_wire(Command, Missing, true).

command_wire(Command, Missing, IncludeAnswerResult) ->
    {Code, Flags, ApplicationId} = ?DICTIONARY:msg_header(Command),
    Header = #diameter_header{
        version = 1,
        cmd_code = Code,
        application_id = ApplicationId,
        hop_by_hop_id = 1,
        end_to_end_id = 1,
        is_request = Flags band 128 =/= 0,
        is_proxiable = Flags band 64 =/= 0
    },
    Required = [
        Name
     || {Name, 1} <- ?DICTIONARY:avp_arity(Command),
        Name =/= Missing
    ],
    Avps =
        [make_avp(Name) || Name <- Required] ++
            answer_result(Command, IncludeAnswerResult),
    #diameter_packet{bin = Wire} = diameter_codec:encode(?DICTIONARY, [Header | Avps]),
    Wire.

make_avp(Name) ->
    {Code, Flags, VendorId} = ?DICTIONARY:avp_header(Name),
    {Name, Type} = ?DICTIONARY:avp_name(Code, VendorId),
    #diameter_avp{
        code = Code,
        vendor_id = VendorId,
        data = avp_data(Name, Type),
        is_mandatory = Flags band 64 =/= 0
    }.

avp_data('Session-Id', _) ->
    <<"f12-matrix;1">>;
avp_data('Origin-Host', _) ->
    <<"origin.example.net">>;
avp_data('Origin-Realm', _) ->
    <<"origin.example.net">>;
avp_data('Destination-Host', _) ->
    <<"destination.example.net">>;
avp_data('Destination-Realm', _) ->
    <<"destination.example.net">>;
avp_data('User-Name', _) ->
    <<"synthetic-user">>;
avp_data('Service-Selection', _) ->
    <<"synthetic">>;
avp_data('RAT-Type', _) ->
    <<1004:32>>;
avp_data('Visited-PLMN-Id', _) ->
    <<16#21, 16#F3, 16#54>>;
avp_data(Name, 'Grouped') ->
    group_data(Name);
avp_data(Name, 'Enumerated') ->
    enum_data(Name);
avp_data(_Name, 'Unsigned32') ->
    <<0:32>>;
avp_data(_Name, 'Integer32') ->
    <<0:32>>;
avp_data(_Name, 'Unsigned64') ->
    <<0:64>>;
avp_data(_Name, 'Integer64') ->
    <<0:64>>;
avp_data(_Name, 'Address') ->
    <<0, 1, 0, 0, 0, 0>>;
avp_data(_Name, 'Time') ->
    <<0:32>>;
avp_data(_Name, _) ->
    <<>>.

group_data(Name) ->
    Members = [
        make_avp(Avp)
     || {Avp, 1} <- ?DICTIONARY:avp_arity(Name)
    ],
    group_avps_data(Members).

group_avps_data(Members) ->
    Header = #diameter_header{
        version = 1,
        cmd_code = 316,
        application_id = 16777251,
        hop_by_hop_id = 1,
        end_to_end_id = 1,
        is_request = true,
        is_proxiable = true
    },
    #diameter_packet{bin = Wire} = diameter_codec:encode(?DICTIONARY, [Header | Members]),
    <<_:20/binary, Data/binary>> = Wire,
    Data.

air_with_groups(Groups) ->
    #diameter_packet{header = Header} = decode('AIR', command_wire('AIR')),
    Mandatory = [make_avp(Name) || {Name, 1} <- ?DICTIONARY:avp_arity('AIR')],
    #diameter_packet{bin = Wire} = diameter_codec:encode(
        ?DICTIONARY, [Header | Mandatory ++ Groups]
    ),
    decode('AIR', Wire).

ulr_with_rat(Value) ->
    #diameter_packet{header = Header} = decode('ULR', command_wire('ULR')),
    Required = [
        case Name of
            'RAT-Type' -> wire_avp(Name, <<Value:32>>);
            _ -> make_avp(Name)
        end
     || {Name, 1} <- ?DICTIONARY:avp_arity('ULR')
    ],
    #diameter_packet{bin = Wire} = diameter_codec:encode(?DICTIONARY, [Header | Required]),
    decode('ULR', Wire).

ulr_with_flags(Flags) ->
    Packet = ulr_with_rat(1004),
    Avps = [
        case Avp of
            #diameter_avp{code = 1405, vendor_id = 10415} ->
                Avp#diameter_avp{data = <<Flags:32>>, value = Flags};
            _ ->
                Avp
        end
     || Avp <- Packet#diameter_packet.avps
    ],
    Packet#diameter_packet{avps = Avps, bin = undefined}.

qos_ula_packet(Qci, Capability, Vulnerability) ->
    Retention = wire_group('Allocation-Retention-Priority', [
        make_avp('Priority-Level'),
        wire_avp('Pre-emption-Capability', <<Capability:32>>),
        wire_avp('Pre-emption-Vulnerability', <<Vulnerability:32>>)
    ]),
    Qos = wire_group('EPS-Subscribed-QoS-Profile', [
        Retention, wire_avp('QoS-Class-Identifier', <<Qci:32>>)
    ]),
    Apn = wire_group('APN-Configuration', [
        wire_avp('Context-Identifier', <<1:32>>),
        make_avp('PDN-Type'),
        make_avp('Service-Selection'),
        make_avp('AMBR'),
        Qos
    ]),
    Profile = wire_group('APN-Configuration-Profile', [
        make_avp('All-APN-Configurations-Included-Indicator'),
        wire_avp('Context-Identifier', <<1:32>>),
        Apn
    ]),
    ula_with_subscription([make_avp('Subscriber-Status'), make_avp('AMBR'), Profile]).

apn_profile(WithQos, WithAmbr) ->
    Qos =
        case WithQos of
            true -> [make_avp('EPS-Subscribed-QoS-Profile')];
            false -> []
        end,
    Ambr =
        case WithAmbr of
            true -> [make_avp('AMBR')];
            false -> []
        end,
    Apn = wire_group(
        'APN-Configuration',
        [
            wire_avp('Context-Identifier', <<1:32>>),
            make_avp('PDN-Type'),
            make_avp('Service-Selection')
        ] ++
            Qos ++ Ambr
    ),
    wire_group('APN-Configuration-Profile', [
        make_avp('All-APN-Configurations-Included-Indicator'),
        wire_avp('Context-Identifier', <<1:32>>),
        Apn
    ]).

apn_profile_with_extra(Extra) ->
    Apn = wire_group('APN-Configuration', [
        wire_avp('Context-Identifier', <<1:32>>),
        make_avp('PDN-Type'),
        make_avp('Service-Selection'),
        make_avp('EPS-Subscribed-QoS-Profile'),
        make_avp('AMBR')
        | Extra
    ]),
    wire_group('APN-Configuration-Profile', [
        make_avp('All-APN-Configurations-Included-Indicator'),
        wire_avp('Context-Identifier', <<1:32>>),
        Apn
    ]).

apn_profile_contexts(Default, Contexts) ->
    apn_profile_values(
        Default,
        [
            {Context, <<"apn", (integer_to_binary(Index))/binary>>}
         || {Context, Index} <- lists:zip(Contexts, lists:seq(1, length(Contexts)))
        ]
    ).

apn_profile_values(Default, Values) ->
    apn_profile_entries(Default, [{Context, Name, []} || {Context, Name} <- Values]).

apn_profile_entries(Default, Values) ->
    Apns = [
        wire_group('APN-Configuration', [
            wire_avp('Context-Identifier', <<Context:32>>),
            make_avp('PDN-Type'),
            wire_avp('Service-Selection', Name),
            make_avp('EPS-Subscribed-QoS-Profile'),
            make_avp('AMBR')
            | Extra
        ])
     || {Context, Name, Extra} <- Values
    ],
    wire_group('APN-Configuration-Profile', [
        make_avp('All-APN-Configurations-Included-Indicator'),
        wire_avp('Context-Identifier', <<Default:32>>)
        | Apns
    ]).

idr_with_subscription(Members) ->
    Subscription = wire_group('Subscription-Data', Members),
    #diameter_packet{header = Header} = decode('IDR', command_wire('IDR')),
    Mandatory = [
        make_avp(Name)
     || {Name, 1} <- ?DICTIONARY:avp_arity('IDR'), Name =/= 'Subscription-Data'
    ],
    #diameter_packet{bin = Wire} = diameter_codec:encode(
        ?DICTIONARY, [Header | Mandatory ++ [Subscription]]
    ),
    Packet = decode('IDR', Wire),
    ?assertEqual([], Packet#diameter_packet.errors),
    Packet.

validate_subscription(Command, Members) ->
    Subscription = wire_group('Subscription-Data', Members),
    HeaderPacket = decode(Command, command_wire(Command)),
    Mandatory = [
        make_avp(Name)
     || {Name, 1} <- ?DICTIONARY:avp_arity(Command), Name =/= 'Subscription-Data'
    ],
    #diameter_packet{bin = Wire} = diameter_codec:encode(
        ?DICTIONARY,
        [
            HeaderPacket#diameter_packet.header
            | Mandatory ++ answer_result(Command, true) ++ [Subscription]
        ]
    ),
    Packet = decode(Command, Wire),
    ?assertEqual([], Packet#diameter_packet.errors),
    necto_diameter_s6a_validation:validate(Packet, direction(Command)).

validate_monitoring_report(Members) ->
    Report = wire_group('Monitoring-Event-Report', [
        wire_avp('SCEF-Reference-ID', <<1:32>>) | Members
    ]),
    #diameter_packet{header = Header} = decode('IDA', command_wire('IDA')),
    Mandatory = [make_avp(Name) || {Name, 1} <- ?DICTIONARY:avp_arity('IDA')],
    #diameter_packet{bin = Wire} = diameter_codec:encode(
        ?DICTIONARY, [Header | Mandatory ++ [wire_avp('Result-Code', <<2001:32>>), Report]]
    ),
    Packet = decode('IDA', Wire),
    ?assertEqual([], Packet#diameter_packet.errors),
    necto_diameter_s6a_validation:validate(Packet, answer).

validate_pdp_context(Command, Type, Extra) ->
    Context = wire_group('PDP-Context', [
        make_avp('Context-Identifier'),
        wire_avp('PDP-Type', Type),
        make_avp('QoS-Subscribed'),
        make_avp('Service-Selection')
        | Extra
    ]),
    Gprs = wire_group('GPRS-Subscription-Data', [
        make_avp('Complete-Data-List-Included-Indicator'), Context
    ]),
    Prefix =
        case Command of
            'ULA' -> [make_avp('Subscriber-Status')];
            'IDR' -> []
        end,
    validate_subscription(Command, Prefix ++ [Gprs]).

validate_dsr(Flags, Extra) ->
    #diameter_packet{header = Header} = decode('DSR', command_wire('DSR')),
    Mandatory = [
        case Name of
            'DSR-Flags' -> wire_avp(Name, <<Flags:32>>);
            _ -> make_avp(Name)
        end
     || {Name, 1} <- ?DICTIONARY:avp_arity('DSR')
    ],
    #diameter_packet{bin = Wire} = diameter_codec:encode(
        ?DICTIONARY, [Header | Mandatory ++ Extra]
    ),
    Packet = decode('DSR', Wire),
    ?assertEqual([], Packet#diameter_packet.errors),
    necto_diameter_s6a_validation:validate(Packet, request).

validate_rsr(Extra) ->
    #diameter_packet{header = Header} = decode('RSR', command_wire('RSR')),
    Mandatory = [make_avp(Name) || {Name, 1} <- ?DICTIONARY:avp_arity('RSR')],
    #diameter_packet{bin = Wire} = diameter_codec:encode(?DICTIONARY, [
        Header | Mandatory ++ Extra
    ]),
    Packet = decode('RSR', Wire),
    ?assertEqual([], Packet#diameter_packet.errors),
    necto_diameter_s6a_validation:validate(Packet, request).

ula_with_subscription(Members) ->
    Subscription = wire_group('Subscription-Data', Members),
    Header = #diameter_header{
        version = 1,
        cmd_code = 316,
        application_id = 16777251,
        hop_by_hop_id = 1,
        end_to_end_id = 1,
        is_request = false,
        is_proxiable = true
    },
    Mandatory = [make_avp(Name) || {Name, 1} <- ?DICTIONARY:avp_arity('ULA')],
    #diameter_packet{bin = Wire} = diameter_codec:encode(
        ?DICTIONARY,
        [Header | Mandatory ++ [wire_avp('Result-Code', <<2001:32>>), Subscription]]
    ),
    decode('ULA', Wire).

ula_with_m7_period(Value) ->
    ula_with_mdt_nr(0, [
        wire_avp('List-Of-Measurements', <<0:32>>),
        wire_avp('Collection-Period-M7-NR', <<Value:32>>)
    ]).

ula_with_mdt_nr(Job, Members) ->
    Mdt = wire_group('MDT-Configuration-NR', [wire_avp('Job-Type', <<Job:32>>) | Members]),
    ula_with_trace_depth(0, [Mdt]).

ula_with_mdt(Job, Members) ->
    Mdt = wire_group('MDT-Configuration', [wire_avp('Job-Type', <<Job:32>>) | Members]),
    ula_with_trace_depth(0, [Mdt]).

ula_with_trace_depth(Depth, Additional) ->
    Mandatory = [
        case Name of
            'Trace-Depth' -> wire_avp(Name, <<Depth:32>>);
            _ -> make_avp(Name)
        end
     || {Name, 1} <- ?DICTIONARY:avp_arity('Trace-Data')
    ],
    Trace = wire_group(
        'Trace-Data',
        Mandatory ++ Additional
    ),
    ula_with_subscription([make_avp('Subscriber-Status'), Trace]).

ula_with_flags(Result, IncludeFlags) ->
    answer_with_flags('ULA', 'ULA-Flags', Result, IncludeFlags).

answer_with_flags(Command, FlagName, Result, IncludeFlags) ->
    #diameter_packet{header = Header} = decode(Command, command_wire(Command)),
    Mandatory = [make_avp(Name) || {Name, 1} <- ?DICTIONARY:avp_arity(Command)],
    Flags =
        case IncludeFlags of
            true -> [make_avp(FlagName)];
            false -> []
        end,
    ResultAvps =
        case Result of
            no_result ->
                [];
            experimental ->
                [
                    wire_group('Experimental-Result', [
                        make_avp('Vendor-Id'), wire_avp('Experimental-Result-Code', <<5001:32>>)
                    ])
                ];
            Code ->
                [wire_avp('Result-Code', <<Code:32>>)]
        end,
    #diameter_packet{bin = Wire} = diameter_codec:encode(
        ?DICTIONARY, [Header | Mandatory ++ ResultAvps ++ Flags]
    ),
    Packet = decode(Command, Wire),
    ?assertEqual([], Packet#diameter_packet.errors),
    Packet.

wire_group(Name, Members) ->
    wire_avp(Name, group_avps_data(Members)).

wire_avp(Name, Data) ->
    {Code, Flags, VendorId} = ?DICTIONARY:avp_header(Name),
    #diameter_avp{
        code = Code,
        vendor_id = VendorId,
        is_mandatory = Flags band 64 =/= 0,
        data = Data
    }.

enum_data('Auth-Session-State') ->
    <<1:32>>;
enum_data(Name) ->
    enum_data(Name, 0).

enum_data(Name, Value) when Value =< 10000 ->
    try ?DICTIONARY:enumerated_avp(encode, Name, Value) of
        Data -> Data
    catch
        error:badarg -> enum_data(Name, Value + 1)
    end;
enum_data(Name, _Value) ->
    erlang:error({missing_test_enum, Name}).

answer_result(Command, Include) ->
    case ?DICTIONARY:msg_header(Command) of
        {_Code, Flags, _ApplicationId} when Flags band 128 =:= 0, Include ->
            [(make_avp('Result-Code'))#diameter_avp{data = <<5003:32>>}];
        _ ->
            []
    end.

direction(Command) ->
    {_Code, Flags, _ApplicationId} = ?DICTIONARY:msg_header(Command),
    case Flags band 128 of
        0 -> answer;
        _ -> request
    end.

validate_air(Packet, ExtraGroups) ->
    necto_diameter_s6a_validation:validate(
        Packet#diameter_packet{avps = Packet#diameter_packet.avps ++ ExtraGroups, bin = undefined},
        request
    ).

grouped_avp(Code, Children) ->
    #diameter_avp{
        code = Code,
        vendor_id = 10415,
        is_mandatory = true,
        type = 'Grouped',
        data = Children
    }.

grouped_child(Code, Type, Data) ->
    #diameter_avp{
        code = Code,
        vendor_id = 10415,
        is_mandatory = true,
        type = Type,
        data = Data
    }.

first_required_avp(Command) ->
    [{Name, 1} | _] = ?DICTIONARY:avp_arity(Command),
    Name.

decode(Command, Wire) ->
    {Code, _Flags, _ApplicationId} = ?DICTIONARY:msg_header(Command),
    case diameter_codec:decode(?DICTIONARY, Wire) of
        #diameter_packet{header = #diameter_header{cmd_code = Code}} = Packet ->
            Packet;
        Other ->
            ?assert(false, {Command, Other})
    end.

error_is_missing_avp({5005, _}) ->
    true;
error_is_missing_avp(5005) ->
    true;
error_is_missing_avp(_) ->
    false.

-module(opendsc_s13_validation_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

valid_ecr_and_ignored_vendor_specific_application_id_test() ->
    with_diameter(fun() ->
        Vsa = grouped_avp('Vendor-Specific-Application-Id', [
            avp('Vendor-Id', <<10415:32>>),
            avp('Auth-Application-Id', <<16777252:32>>)
        ]),
        Packet = request_packet(
            [avp('IMEI', <<"12345678901234">>), avp('Software-Version', <<"01">>)],
            [Vsa],
            1
        ),
        ?assertEqual([], Packet#diameter_packet.errors),
        ?assertEqual(ok, necto_diameter_s13_validation:validate(Packet, request))
    end).

ecr_requires_valid_imei_and_auth_session_state_test() ->
    with_diameter(fun() ->
        MissingImei = request_packet([], [], 1),
        ?assertMatch(
            {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 1402}}},
            necto_diameter_s13_validation:validate(MissingImei, request)
        ),
        InvalidImei = request_packet([avp('IMEI', <<"1234567890123x">>)], [], 1),
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 1402}}},
            necto_diameter_s13_validation:validate(InvalidImei, request)
        ),
        InvalidSessionState = request_packet([avp('IMEI', <<"12345678901234">>)], [], 0),
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 277}}},
            necto_diameter_s13_validation:validate(InvalidSessionState, request)
        ),
        MissingSessionState = InvalidSessionState#diameter_packet{
            avps = [
                Entry
             || Entry <- InvalidSessionState#diameter_packet.avps,
                (opendsc_routing:header(Entry))#diameter_avp.code =/= 277
            ],
            bin = undefined
        },
        ?assertMatch(
            {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 277}}},
            necto_diameter_s13_validation:validate(MissingSessionState, request)
        ),
        ProhibitedSessionTimeout = InvalidSessionState#diameter_packet{
            avps = InvalidSessionState#diameter_packet.avps ++ [base_avp(27, <<60:32>>)],
            bin = undefined
        },
        ?assertMatch(
            {error, #{result_code := 5008, failed_avp := #diameter_avp{code = 27}}},
            necto_diameter_s13_validation:validate(ProhibitedSessionTimeout, request)
        )
    end).

ecr_rejects_malformed_terminal_information_and_unknown_mandatory_avps_test() ->
    with_diameter(fun() ->
        DuplicateImei = request_packet(
            [
                avp('IMEI', <<"12345678901234">>),
                avp('IMEI', <<"12345678901235">>)
            ],
            [],
            1
        ),
        ?assertMatch(
            {error, #{result_code := 5009, failed_avp := #diameter_avp{code = 1402}}},
            necto_diameter_s13_validation:validate(DuplicateImei, request)
        ),
        UnknownMandatory = request_packet(
            [avp('IMEI', <<"12345678901234">>)],
            [#diameter_avp{code = 9999, is_mandatory = true, data = <<1:32>>}],
            1
        ),
        ?assertMatch(
            {error, #{result_code := 5001, failed_avp := #diameter_avp{code = 9999}}},
            necto_diameter_s13_validation:validate(UnknownMandatory, request)
        )
    end).

ecr_header_and_meid_are_rejected_test() ->
    with_diameter(fun() ->
        Valid = request_packet(
            [avp('IMEI', <<"12345678901234">>)],
            [],
            1
        ),
        WrongApplication = Valid#diameter_packet{
            header = (Valid#diameter_packet.header)#diameter_header{application_id = 16777251},
            bin = undefined
        },
        ?assertMatch(
            {error, #{result_code := 3001}},
            necto_diameter_s13_validation:validate(WrongApplication, request)
        ),
        WrongCommand = Valid#diameter_packet{
            header = (Valid#diameter_packet.header)#diameter_header{cmd_code = 316},
            bin = undefined
        },
        ?assertMatch(
            {error, #{result_code := 3008}},
            necto_diameter_s13_validation:validate(WrongCommand, request)
        ),
        NotProxyable = Valid#diameter_packet{
            header = (Valid#diameter_packet.header)#diameter_header{is_proxiable = false},
            bin = undefined
        },
        ?assertMatch(
            {error, #{result_code := 3008}},
            necto_diameter_s13_validation:validate(NotProxyable, request)
        ),
        WrongDirection = Valid#diameter_packet{
            header = (Valid#diameter_packet.header)#diameter_header{is_request = false},
            bin = undefined
        },
        ?assertMatch(
            {error, #{result_code := 3008}},
            necto_diameter_s13_validation:validate(WrongDirection, request)
        ),
        Meid = grouped_avp('Terminal-Information', [
            avp('IMEI', <<"12345678901234">>),
            #diameter_avp{
                code = 1471,
                vendor_id = 10415,
                is_mandatory = true,
                data = <<1, 2, 3, 4, 5, 6, 7, 8>>
            }
        ]),
        WithMeid = request_packet_with_terminal(Meid, [], 1),
        ?assertNotEqual(ok, necto_diameter_s13_validation:validate(WithMeid, request))
    end).

eca_requires_success_status_and_valid_implicit_session_test() ->
    with_diameter(fun() ->
        lists:foreach(
            fun(Status) ->
                ?assertEqual(
                    ok, necto_diameter_s13_validation:validate(answer_packet(Status, 2001, 1), answer)
                )
            end,
            [0, 1, 2]
        ),
        MissingStatus = answer_packet(undefined, 2001, 1),
        ?assertMatch(
            {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 1445}}},
            necto_diameter_s13_validation:validate(MissingStatus, answer)
        ),
        InvalidStatus = answer_packet(3, 2001, 1),
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 1445}}},
            necto_diameter_s13_validation:validate(InvalidStatus, answer)
        ),
        StatusOnError = answer_packet(0, 5001, 1),
        ?assertMatch(
            {error, #{result_code := 5008, failed_avp := #diameter_avp{code = 1445}}},
            necto_diameter_s13_validation:validate(StatusOnError, answer)
        ),
        UnknownEquipment = answer_packet(undefined, {experimental, 10415, 5422}, 1),
        ?assertEqual(ok, necto_diameter_s13_validation:validate(UnknownEquipment, answer)),
        InvalidSessionState = answer_packet(0, 2001, 0),
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 277}}},
            necto_diameter_s13_validation:validate(InvalidSessionState, answer)
        )
    end).

eca_rejects_missing_or_ambiguous_result_test() ->
    with_diameter(fun() ->
        MissingResult = answer_packet(0, undefined, 1),
        ?assertMatch(
            {error, #{result_code := 5005}},
            necto_diameter_s13_validation:validate(MissingResult, answer)
        ),
        BothResults = answer_packet(0, {both, 2001, 10415, 5422}, 1),
        ?assertMatch(
            {error, #{result_code := 5004}},
            necto_diameter_s13_validation:validate(BothResults, answer)
        )
    end).

eca_rejects_duplicate_experimental_result_children_test() ->
    with_diameter(fun() ->
        DuplicateVendor = answer_with_experimental_children([
            base_avp(266, <<10415:32>>),
            base_avp(266, <<10415:32>>),
            base_avp(298, <<5422:32>>)
        ]),
        DuplicateCode = answer_with_experimental_children([
            base_avp(266, <<10415:32>>),
            base_avp(298, <<5422:32>>),
            base_avp(298, <<5423:32>>)
        ]),
        ?assertMatch(
            {error, #{result_code := 5009, failed_avp := #diameter_avp{code = 266}}},
            necto_diameter_s13_validation:validate(DuplicateVendor, answer)
        ),
        ?assertMatch(
            {error, #{result_code := 5009, failed_avp := #diameter_avp{code = 298}}},
            necto_diameter_s13_validation:validate(DuplicateCode, answer)
        )
    end).

answer_with_experimental_children(Children) ->
    #diameter_packet{
        header = #diameter_header{
            version = 1,
            cmd_code = 324,
            application_id = 16777252,
            is_request = false,
            is_error = false,
            is_proxiable = true
        },
        avps = [
            base_avp(263, <<"eir.example.net;s13-validation">>),
            base_avp(277, <<1:32>>),
            base_avp(264, <<"eir.example.net">>),
            base_avp(296, <<"example.net">>),
            #diameter_avp{code = 297, type = 'Grouped', data = Children}
        ]
    }.

request_packet(TerminalChildren, ExtraAvps, SessionState) ->
    Terminal = grouped_avp('Terminal-Information', TerminalChildren),
    request_packet_with_terminal(Terminal, ExtraAvps, SessionState).

request_packet_with_terminal(Terminal, ExtraAvps, SessionState) ->
    packet(true, [
        base_avp(263, <<"mme.example.net;s13-validation">>),
        base_avp(277, <<SessionState:32>>),
        base_avp(264, <<"mme.example.net">>),
        base_avp(296, <<"example.net">>),
        base_avp(283, <<"eir.example.net">>),
        Terminal
        | ExtraAvps
    ]).

answer_packet(Status, Result, SessionState) ->
    ResultAvps =
        case Result of
            undefined ->
                [];
            {experimental, Vendor, Code} ->
                [
                    grouped_avp('Experimental-Result', [
                        base_avp(266, <<Vendor:32>>),
                        base_avp(298, <<Code:32>>)
                    ])
                ];
            {both, ResultCode, Vendor, ExperimentalCode} ->
                [
                    base_avp(268, <<ResultCode:32>>),
                    grouped_avp('Experimental-Result', [
                        base_avp(266, <<Vendor:32>>),
                        base_avp(298, <<ExperimentalCode:32>>)
                    ])
                ];
            Code when is_integer(Code) ->
                [base_avp(268, <<Code:32>>)]
        end,
    StatusAvps =
        case Status of
            undefined -> [];
            Value -> [avp('Equipment-Status', <<Value:32>>)]
        end,
    packet(false, [
        base_avp(263, <<"eir.example.net;s13-validation">>),
        base_avp(277, <<SessionState:32>>),
        base_avp(264, <<"eir.example.net">>),
        base_avp(296, <<"example.net">>)
        | ResultAvps ++ StatusAvps
    ]).

packet(IsRequest, Avps) ->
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
    diameter_codec:decode(opendsc_s13_r19, Wire).

grouped_avp(Name, Children) ->
    {Code, Flags, VendorId} = opendsc_s13_r19:avp_header(Name),
    #diameter_avp{
        code = Code,
        vendor_id = VendorId,
        is_mandatory = Flags band 64 =/= 0,
        data = encode_group(Children)
    }.

encode_group(Children) ->
    Header = #diameter_header{
        version = 1,
        cmd_code = 324,
        application_id = 16777252,
        hop_by_hop_id = 1,
        end_to_end_id = 2,
        is_request = true,
        is_proxiable = true
    },
    #diameter_packet{bin = Wire} = diameter_codec:encode(opendsc_s13_r19, [Header | Children]),
    <<_:20/binary, Body/binary>> = Wire,
    Body.

avp(Name, Data) ->
    {Code, Flags, VendorId} = opendsc_s13_r19:avp_header(Name),
    #diameter_avp{
        code = Code,
        vendor_id = VendorId,
        is_mandatory = Flags band 64 =/= 0,
        data = Data
    }.

base_avp(Code, Data) ->
    #diameter_avp{code = Code, data = Data, is_mandatory = true}.

with_diameter(Fun) ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Fun()
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

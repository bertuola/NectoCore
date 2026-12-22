-module(opendsc_cx_validation_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

valid_application_and_protocol_error_answers_test() ->
    with_diameter(fun() ->
        ?assertEqual(ok, validate(answer(300, [avp(268, undefined, <<2001:32>>)]))),
        Experimental = group(297, undefined, [
            avp(266, undefined, <<10415:32>>),
            avp(298, undefined, <<5001:32>>)
        ]),
        ?assertEqual(ok, validate(answer(300, [Experimental]))),
        ?assertEqual(ok, validate(protocol_error(300, 3004))),
        ?assertEqual(ok, validate(protocol_error(300, 5012))),
        ?assertMatch(
            {error, #{result_code := 5004}},
            validate(answer(300, [avp(268, undefined, <<2001:32>>), Experimental]))
        ),
        BadVendor = group(297, undefined, [
            avp(266, undefined, <<999:32>>),
            avp(298, undefined, <<5001:32>>)
        ]),
        ?assertMatch({error, #{result_code := 5004}}, validate(answer(300, [BadVendor]))),
        lists:foreach(
            fun(Code) ->
                InvalidResult = group(297, undefined, [
                    avp(266, undefined, <<10415:32>>),
                    avp(298, undefined, <<Code:32>>)
                ]),
                ?assertMatch(
                    {error, #{result_code := 5004}}, validate(answer(300, [InvalidResult]))
                )
            end,
            [1000, 3004, 6000]
        )
    end).

wire_header_version_and_length_test() ->
    with_diameter(fun() ->
        #diameter_packet{bin = Bin} = answer(300, [avp(268, undefined, <<2001:32>>)]),
        <<1, Length:24, Rest/binary>> = Bin,
        ?assertMatch(
            {error, #{result_code := 5011}},
            necto_diameter_cx_validation:validate(
                #diameter_packet{bin = <<2, Length:24, Rest/binary>>}, answer
            )
        ),
        lists:foreach(
            fun(Declared) ->
                ?assertMatch(
                    {error, #{result_code := 5015}},
                    necto_diameter_cx_validation:validate(
                        #diameter_packet{bin = <<1, Declared:24, Rest/binary>>}, answer
                    )
                )
            end,
            [Length - 4, Length + 4]
        )
    end).

session_state_and_lifetime_test() ->
    with_diameter(fun() ->
        Good = answer(300, [avp(268, undefined, <<2001:32>>)]),
        ?assertEqual(ok, validate(Good)),
        BadState = replace_wire_avp(Good, 277, avp(277, undefined, <<0:32>>)),
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 277}}},
            validate(BadState)
        ),
        Lifetime = answer(300, [
            avp(268, undefined, <<2001:32>>), avp(291, undefined, <<60:32>>)
        ]),
        ?assertMatch({error, #{result_code := 5008}}, validate(Lifetime))
    end).

missing_and_duplicate_named_destination_test() ->
    with_diameter(fun() ->
        NoHost = request(305, [
            avp(283, undefined, <<"example.net">>),
            avp(1, undefined, <<"private-identity">>),
            avp(606, 10415, <<"synthetic-profile">>)
        ]),
        ?assertMatch(
            {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 293}}},
            validate(NoHost)
        ),
        Hosts = [
            avp(283, undefined, <<"example.net">>),
            avp(1, undefined, <<"private-identity">>),
            avp(606, 10415, <<"synthetic-profile">>),
            avp(293, undefined, <<"first.example.net">>),
            avp(293, undefined, <<"sensitive-second.example.net">>)
        ],
        DuplicatePacket = request(305, Hosts),
        {error, #{result_code := 5009, failed_avp := Failed} = Error} =
            validate(DuplicatePacket),
        ?assertMatch(#diameter_avp{code = 293}, Failed),
        #diameter_packet{avps = Decoded} = diameter_codec:decode(
            opendsc_cx_r19, DuplicatePacket#diameter_packet.bin
        ),
        [_, Second] = [
            opendsc_routing:header(Entry)
         || Entry <- Decoded,
            (opendsc_routing:header(Entry))#diameter_avp.code =:= 293
        ],
        ?assert(is_integer(Failed#diameter_avp.index)),
        ?assertEqual(Second#diameter_avp.index, Failed#diameter_avp.index),
        ?assertEqual(<<>>, Failed#diameter_avp.data),
        ?assertEqual(nomatch, binary:match(term_to_binary(Error), <<"sensitive-second">>)),
        ?assertMatch(
            {ok, #diameter_avp{code = 293, data = <<"sensitive-second.example.net">>}},
            necto_diameter_cx_validation:wire_failed_avp(DuplicatePacket, Error)
        ),
        ?assertEqual(
            {error, unavailable},
            necto_diameter_cx_validation:wire_failed_avp(
                DuplicatePacket, Error#{failed_avp_path => [1]}
            )
        ),
        {error, MissingError} = validate(NoHost),
        ?assertMatch(
            {ok, #diameter_avp{code = 293, is_mandatory = true}},
            necto_diameter_cx_validation:wire_failed_avp(NoHost, MissingError)
        )
    end).

missing_group_example_has_required_wire_shape_test() ->
    with_diameter(fun() ->
        Packet = request(304, [
            avp(283, undefined, <<"example.net">>),
            avp(293, undefined, <<"scscf.example.net">>),
            avp(1, undefined, <<"private-identity">>)
        ]),
        {error, #{result_code := 5005} = Error} = validate(Packet),
        ?assertMatch(
            {ok, #diameter_avp{code = 615, vendor_id = 10415, type = 'Grouped'}},
            necto_diameter_cx_validation:wire_failed_avp(Packet, Error)
        )
    end).

ppr_update_and_charging_test() ->
    with_diameter(fun() ->
        Address = [
            avp(283, undefined, <<"example.net">>),
            avp(293, undefined, <<"scscf.example.net">>),
            avp(1, undefined, <<"private-identity">>)
        ],
        ?assertMatch({error, #{result_code := 5005}}, validate(request(305, Address))),
        Waf = group(656, 10415, [avp(657, 10415, <<"waf.example.net">>)]),
        ?assertEqual(ok, validate(request(305, Address ++ [Waf]))),
        SecondaryOnly = group(618, 10415, [
            avp(620, 10415, <<"aaa://charge.example.net">>)
        ]),
        ?assertMatch(
            {error, #{result_code := 5005}},
            validate(request(305, Address ++ [SecondaryOnly]))
        ),
        Primary = group(618, 10415, [avp(619, 10415, <<"aaa://charge.example.net">>)]),
        ?assertEqual(ok, validate(request(305, Address ++ [Primary]))),
        ?assertMatch(
            {error, #{result_code := 5005}},
            validate(answer(301, [avp(268, undefined, <<2001:32>>), SecondaryOnly]))
        )
    end).

sar_registration_identity_cardinality_test() ->
    with_diameter(fun() ->
        Base = [
            avp(283, undefined, <<"example.net">>),
            avp(602, 10415, <<"sip:scscf.example.net">>),
            avp(614, 10415, <<1:32>>),
            avp(624, 10415, <<0:32>>)
        ],
        Identity = avp(601, 10415, <<"sip:synthetic@example.net">>),
        ?assertEqual(ok, validate(request(301, Base ++ [Identity]))),
        ?assertMatch({error, #{result_code := 5005}}, validate(request(301, Base))),
        ?assertMatch(
            {error, #{result_code := 5009}},
            validate(request(301, Base ++ [Identity, Identity]))
        )
    end).

sar_identity_rules_cover_all_assignment_types_test() ->
    with_diameter(fun() ->
        Base = [
            avp(283, undefined, <<"example.net">>),
            avp(602, 10415, <<"sip:scscf.example.net">>),
            avp(624, 10415, <<0:32>>)
        ],
        Identity = avp(601, 10415, <<"sip:synthetic@example.net">>),
        Private = avp(1, undefined, <<"private-identity">>),
        lists:foreach(
            fun(Assignment) ->
                Prefix = Base ++ [avp(614, 10415, <<Assignment:32>>)],
                ?assertMatch({error, #{result_code := 5005}}, validate(request(301, Prefix))),
                ?assertEqual(ok, validate(request(301, Prefix ++ [Identity]))),
                ?assertMatch(
                    {error, #{result_code := 5009}},
                    validate(request(301, Prefix ++ [Identity, Identity]))
                )
            end,
            [0, 1, 2, 3, 9, 10]
        ),
        lists:foreach(
            fun(Assignment) ->
                Prefix = Base ++ [avp(614, 10415, <<Assignment:32>>)],
                ?assertMatch({error, #{result_code := 5005}}, validate(request(301, Prefix))),
                ?assertEqual(ok, validate(request(301, Prefix ++ [Private]))),
                ?assertEqual(ok, validate(request(301, Prefix ++ [Identity, Identity])))
            end,
            [4, 5, 6, 7, 8, 11]
        )
    end).

rtr_new_server_requires_public_identity_test() ->
    with_diameter(fun() ->
        Base = [
            avp(283, undefined, <<"example.net">>),
            avp(293, undefined, <<"scscf.example.net">>),
            avp(1, undefined, <<"private-identity">>),
            group(615, 10415, [avp(616, 10415, <<1:32>>)])
        ],
        ?assertMatch({error, #{result_code := 5005}}, validate(request(304, Base))),
        Identity = avp(601, 10415, <<"sip:synthetic@example.net">>),
        ?assertEqual(ok, validate(request(304, Base ++ [Identity])))
    end).

rtr_reason_code_domain_test() ->
    with_diameter(fun() ->
        Base = [
            avp(283, undefined, <<"example.net">>),
            avp(293, undefined, <<"scscf.example.net">>),
            avp(1, undefined, <<"private-identity">>),
            avp(601, 10415, <<"sip:synthetic@example.net">>)
        ],
        lists:foreach(
            fun(Code) ->
                Reason = group(615, 10415, [avp(616, 10415, <<Code:32>>)]),
                ?assertEqual(ok, validate(request(304, Base ++ [Reason])))
            end,
            [0, 1, 2, 3]
        ),
        Invalid = group(615, 10415, [avp(616, 10415, <<4:32>>)]),
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 615}}},
            validate(request(304, Base ++ [Invalid]))
        )
    end).

sar_flags_assignment_context_test() ->
    with_diameter(fun() ->
        Base = [
            avp(283, undefined, <<"example.net">>),
            avp(602, 10415, <<"sip:scscf.example.net">>),
            avp(624, 10415, <<0:32>>),
            avp(601, 10415, <<"sip:synthetic@example.net">>),
            avp(655, 10415, <<1:32>>)
        ],
        ?assertMatch(
            {error, #{result_code := 5008}},
            validate(request(301, Base ++ [avp(614, 10415, <<0:32>>)]))
        ),
        ?assertEqual(ok, validate(request(301, Base ++ [avp(614, 10415, <<3:32>>)]))),
        ?assertEqual(ok, validate(request(301, Base ++ [avp(614, 10415, <<8:32>>)])))
    end).

mar_scheme_and_maa_item_count_test() ->
    with_diameter(fun() ->
        MarBase = [
            avp(283, undefined, <<"example.net">>),
            avp(1, undefined, <<"private-identity">>),
            avp(601, 10415, <<"sip:synthetic@example.net">>),
            avp(602, 10415, <<"sip:scscf.example.net">>),
            avp(607, 10415, <<1:32>>)
        ],
        EmptyItem = group(612, 10415, []),
        ?assertMatch(
            {error, #{result_code := 5005}},
            validate(request(303, MarBase ++ [EmptyItem]))
        ),
        DigestItem = group(612, 10415, [avp(608, 10415, <<"SIP Digest">>)]),
        ?assertEqual(ok, validate(request(303, MarBase ++ [DigestItem]))),
        MaaBase = [
            avp(268, undefined, <<2001:32>>),
            avp(1, undefined, <<"private-identity">>),
            avp(601, 10415, <<"sip:synthetic@example.net">>)
        ],
        ?assertEqual(ok, validate(answer(303, MaaBase ++ [avp(607, 10415, <<0:32>>)]))),
        ?assertMatch(
            {error, #{result_code := 5004}},
            validate(answer(303, MaaBase ++ [avp(607, 10415, <<0:32>>), DigestItem]))
        ),
        ?assertMatch(
            {error, #{result_code := 5004}},
            validate(answer(303, [avp(268, undefined, <<5001:32>>), DigestItem]))
        ),
        ?assertMatch(
            {error, #{result_code := 5004}},
            validate(answer(303, MaaBase ++ [avp(607, 10415, <<2:32>>), DigestItem, DigestItem]))
        )
    end).

authentication_scheme_constraints_test() ->
    with_diameter(fun() ->
        MarBase = [
            avp(283, undefined, <<"example.net">>),
            avp(1, undefined, <<"private-identity">>),
            avp(601, 10415, <<"sip:synthetic@example.net">>),
            avp(602, 10415, <<"sip:scscf.example.net">>),
            avp(607, 10415, <<1:32>>)
        ],
        Aka = avp(608, 10415, <<"Digest-AKAv1-MD5">>),
        Context = avp(611, 10415, <<"synthetic-context">>),
        ?assertMatch(
            {error, #{result_code := 5008}},
            validate(request(303, MarBase ++ [group(612, 10415, [Aka, Context])]))
        ),
        MaaBase = [
            avp(268, undefined, <<2001:32>>),
            avp(1, undefined, <<"private-identity">>),
            avp(601, 10415, <<"sip:synthetic@example.net">>),
            avp(607, 10415, <<1:32>>)
        ],
        ?assertMatch(
            {error, #{result_code := 5005}},
            validate(answer(303, MaaBase ++ [group(612, 10415, [Aka])]))
        ),
        Key = avp(625, 10415, <<"synthetic-key">>),
        ?assertEqual(ok, validate(answer(303, MaaBase ++ [group(612, 10415, [Aka, Key])]))),
        Digest = avp(608, 10415, <<"SIP Digest">>),
        ?assertMatch(
            {error, #{result_code := 5008}},
            validate(answer(303, MaaBase ++ [group(612, 10415, [Digest, Key])]))
        )
    end).

nested_failed_avp_is_resolved_without_exposing_error_payload_test() ->
    with_diameter(fun() ->
        Item = group(612, 10415, [
            avp(608, 10415, <<"SIP Digest">>),
            avp(610, 10415, <<"synthetic-secret">>)
        ]),
        Packet = request(303, [
            avp(283, undefined, <<"example.net">>),
            avp(1, undefined, <<"private-identity">>),
            avp(601, 10415, <<"sip:synthetic@example.net">>),
            avp(602, 10415, <<"sip:scscf.example.net">>),
            avp(607, 10415, <<1:32>>),
            Item
        ]),
        {error, #{result_code := 5008, failed_avp := #diameter_avp{code = 610}} = Error} =
            validate(Packet),
        ?assertEqual(nomatch, binary:match(term_to_binary(Error), <<"synthetic-secret">>)),
        ?assertMatch(
            {ok, #diameter_avp{code = 610, data = <<"synthetic-secret">>}},
            necto_diameter_cx_validation:wire_failed_avp(Packet, Error)
        )
    end).

repeated_nested_failed_avp_uses_parent_occurrence_test() ->
    with_diameter(fun() ->
        Digest = group(635, 10415, [
            avp(104, undefined, <<"example.net">>),
            avp(110, undefined, <<"auth">>),
            avp(121, undefined, <<"synthetic-ha1">>)
        ]),
        Item = group(612, 10415, [
            avp(608, 10415, <<"Digest-AKAv1-MD5">>),
            avp(625, 10415, <<"synthetic-key">>),
            Digest
        ]),
        Packet = answer(303, [
            avp(268, undefined, <<2001:32>>),
            avp(1, undefined, <<"private-identity">>),
            avp(601, 10415, <<"sip:synthetic@example.net">>),
            avp(607, 10415, <<2:32>>),
            Item,
            Item
        ]),
        {error, #{result_code := 5008, failed_avp_path := [Position | _]} = Error} =
            validate(Packet),
        #diameter_packet{avps = Avps} = diameter_codec:decode(
            opendsc_cx_r19, Packet#diameter_packet.bin
        ),
        [FirstItem | _] = [
            Entry
         || Entry <- Avps,
            (opendsc_routing:header(Entry))#diameter_avp.code =:= 612
        ],
        ?assertEqual(FirstItem, lists:nth(Position, Avps)),
        ?assertMatch(
            {ok, #diameter_avp{code = 635}}, necto_diameter_cx_validation:wire_failed_avp(Packet, Error)
        ),
        ?assertEqual(nomatch, binary:match(term_to_binary(Error), <<"synthetic-ha1">>))
    end).

digest_authentication_group_test() ->
    with_diameter(fun() ->
        Base = [
            avp(268, undefined, <<2001:32>>),
            avp(1, undefined, <<"private-identity">>),
            avp(601, 10415, <<"sip:synthetic@example.net">>),
            avp(607, 10415, <<1:32>>)
        ],
        Check = fun(Qop, Algorithm) ->
            Digest = group(635, 10415, [
                avp(104, undefined, <<"example.net">>),
                avp(110, undefined, Qop),
                avp(121, undefined, <<"synthetic-ha1">>)
                | Algorithm
            ]),
            Item = group(612, 10415, [avp(608, 10415, <<"SIP Digest">>), Digest]),
            validate(answer(303, Base ++ [Item]))
        end,
        ?assertEqual(ok, Check(<<"auth">>, [])),
        ?assertEqual(ok, Check(<<"auth">>, [avp(111, undefined, <<"MD5">>)])),
        ?assertMatch({error, #{result_code := 5004}}, Check(<<"auth-int">>, [])),
        ?assertMatch(
            {error, #{result_code := 5004}}, Check(<<"auth">>, [avp(111, undefined, <<"other">>)])
        )
    end).

framed_ipv6_prefix_encoding_test() ->
    with_diameter(fun() ->
        Base = [
            avp(268, undefined, <<2001:32>>),
            avp(1, undefined, <<"private-identity">>),
            avp(601, 10415, <<"sip:synthetic@example.net">>),
            avp(607, 10415, <<1:32>>)
        ],
        Scheme = avp(608, 10415, <<"Early-IMS-Security">>),
        Check = fun(Prefix) ->
            Item = group(612, 10415, [Scheme, avp(97, undefined, Prefix)]),
            validate(answer(303, Base ++ [Item]))
        end,
        ?assertEqual(ok, Check(<<0, 65, 16#20, 1, 16#0D, 16#B8, 0, 0, 0, 0, 16#80>>)),
        ?assertEqual(
            ok,
            Check(<<0, 65, 16#20, 1, 16#0D, 16#B8, 0, 0, 0, 0, 16#80, 0:56>>)
        ),
        ?assertMatch({error, #{result_code := 5004}}, Check(<<1, 0>>)),
        ?assertMatch({error, #{result_code := 5004}}, Check(<<0, 129>>)),
        ?assertMatch({error, #{result_code := 5004}}, Check(<<0, 1, 16#81>>))
    end).

known_m_bit_and_wrong_context_test() ->
    with_diameter(fun() ->
        lists:foreach(
            fun(IsMandatory) ->
                Feature = (avp(621, undefined, <<>>))#diameter_avp{
                    is_mandatory = IsMandatory
                },
                ?assertEqual(
                    ok, validate(answer(300, [avp(268, undefined, <<2001:32>>), Feature]))
                ),
                Identity = (avp(601, 10415, <<"sip:synthetic@example.net">>))#diameter_avp{
                    is_mandatory = IsMandatory
                },
                ?assertEqual(
                    ok,
                    validate(
                        request(300, [
                            avp(283, undefined, <<"example.net">>),
                            avp(1, undefined, <<"private-identity">>),
                            avp(600, 10415, <<"synthetic-network">>),
                            Identity
                        ])
                    )
                ),
                Scheme = (avp(608, 10415, <<"SIP Digest">>))#diameter_avp{
                    is_mandatory = IsMandatory
                },
                ?assertEqual(
                    ok,
                    validate(
                        request(303, [
                            avp(283, undefined, <<"example.net">>),
                            avp(1, undefined, <<"private-identity">>),
                            avp(601, 10415, <<"sip:synthetic@example.net">>),
                            avp(602, 10415, <<"sip:scscf.example.net">>),
                            avp(607, 10415, <<1:32>>),
                            group(612, 10415, [Scheme])
                        ])
                    )
                )
            end,
            [false, true]
        ),
        WrongContext = (avp(293, undefined, <<"wrong.example.net">>))#diameter_avp{
            is_mandatory = true
        },
        WrongPacket = answer(300, [avp(268, undefined, <<2001:32>>), WrongContext]),
        ?assertNotEqual(ok, validate(WrongPacket)),
        ?assertNotEqual(ok, necto_diameter_cx_validation:validate(WrongPacket, answer, relay))
    end).

unknown_mandatory_and_payload_free_error_test() ->
    with_diameter(fun() ->
        Unknown = (avp(9999, undefined, <<"secret-marker">>))#diameter_avp{
            is_mandatory = true
        },
        Packet = answer(300, [avp(268, undefined, <<2001:32>>), Unknown]),
        Error = validate(Packet),
        ?assertMatch({error, #{result_code := 5001}}, Error),
        ?assertMatch({error, #{failed_avp := #diameter_avp{name = undefined}}}, Error),
        ?assertEqual(ok, necto_diameter_cx_validation:validate(Packet, answer, relay)),
        ?assertEqual(nomatch, binary:match(term_to_binary(Error), <<"secret-marker">>))
    end).

missing_decoded_avp_list_is_rejected_test() ->
    Packet = #diameter_packet{header = header(300, true, false), avps = undefined},
    ?assertMatch({error, #{result_code := 5004}}, validate(Packet)).

decoded_packet_without_wire_is_rejected_test() ->
    with_diameter(fun() ->
        Packet = #diameter_packet{
            header = header(300, true, false),
            avps = common()
        },
        ?assertMatch({error, #{result_code := 5004}}, validate(Packet))
    end).

malformed_decoded_avp_is_rejected_test() ->
    with_diameter(fun() ->
        Packet = #diameter_packet{
            header = header(300, true, false),
            avps = [#diameter_avp{}]
        },
        ?assertMatch({error, #{result_code := 5004}}, validate(Packet))
    end).

validate(#diameter_packet{header = #diameter_header{is_request = Request}} = Packet) ->
    Direction =
        case Request of
            true -> request;
            false -> answer
        end,
    necto_diameter_cx_validation:validate(Packet, Direction).

answer(Command, Extra) ->
    packet(Command, false, false, common() ++ Extra).

request(Command, Extra) ->
    packet(Command, true, false, common() ++ Extra).

protocol_error(Command, Code) ->
    Header = header(Command, false, true),
    Avps = [
        avp(263, undefined, <<"cx-session">>),
        avp(264, undefined, <<"hss.example.net">>),
        avp(296, undefined, <<"example.net">>),
        avp(268, undefined, <<Code:32>>)
    ],
    #diameter_packet{bin = Wire} = diameter_codec:encode(
        diameter_gen_base_rfc6733, [Header | Avps]
    ),
    #diameter_packet{bin = Wire, header = Header}.

common() ->
    [
        avp(263, undefined, <<"cx-session">>),
        group(260, undefined, [
            avp(266, undefined, <<10415:32>>),
            avp(258, undefined, <<16777216:32>>)
        ]),
        avp(277, undefined, <<1:32>>),
        avp(264, undefined, <<"origin.example.net">>),
        avp(296, undefined, <<"example.net">>)
    ].

packet(Command, Request, Error, Avps) ->
    Header = header(Command, Request, Error),
    #diameter_packet{bin = Wire} = diameter_codec:encode(opendsc_cx_r19, [Header | Avps]),
    #diameter_packet{bin = Wire, header = Header}.

replace_wire_avp(#diameter_packet{header = Header, bin = Wire}, Code, Replacement) ->
    #diameter_packet{avps = Avps} = diameter_codec:decode(opendsc_cx_r19, Wire),
    Updated = [
        case opendsc_routing:header(Entry) of
            #diameter_avp{code = Code} -> Replacement;
            _ -> Entry
        end
     || Entry <- Avps
    ],
    #diameter_packet{bin = NewWire} = diameter_codec:encode(opendsc_cx_r19, [Header | Updated]),
    #diameter_packet{bin = NewWire, header = Header}.

header(Command, Request, Error) ->
    #diameter_header{
        version = 1,
        cmd_code = Command,
        application_id = 16777216,
        hop_by_hop_id = 1,
        end_to_end_id = 2,
        is_request = Request,
        is_proxiable = true,
        is_error = Error
    }.

avp(Code, Vendor, Data) ->
    #diameter_avp{code = Code, vendor_id = Vendor, data = Data}.

group(Code, Vendor, Children) ->
    #diameter_avp{code = Code, vendor_id = Vendor, type = 'Grouped', data = Children}.

with_diameter(Fun) ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Fun()
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

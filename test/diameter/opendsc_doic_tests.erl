-module(opendsc_doic_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

sequence_comparison_test() ->
    Max = 16#FFFFFFFFFFFFFFFF,
    OnePercent = Max div 100,
    ?assert(necto_diameter_doic:sequence_newer(11, 10)),
    ?assertNot(necto_diameter_doic:sequence_newer(10, 10)),
    ?assertNot(necto_diameter_doic:sequence_newer(9, 10)),
    ?assert(necto_diameter_doic:sequence_newer(0, Max)),
    ?assert(necto_diameter_doic:sequence_newer(OnePercent, Max - OnePercent)),
    ?assertNot(necto_diameter_doic:sequence_newer(OnePercent + 1, Max)),
    ?assertNot(necto_diameter_doic:sequence_newer(0, Max - OnePercent - 1)).

received_validity_test() ->
    ?assertEqual(30, necto_diameter_doic:received_validity(undefined)),
    ?assertEqual(0, necto_diameter_doic:received_validity(0)),
    ?assertEqual(86400, necto_diameter_doic:received_validity(86400)),
    ?assertEqual(30, necto_diameter_doic:received_validity(86401)),
    ?assertEqual(30, necto_diameter_doic:received_validity(16#FFFFFFFF)),
    ?assertError(function_clause, necto_diameter_doic:received_validity(-1)),
    ?assertError(function_clause, necto_diameter_doic:received_validity(16#100000000)).

wire_reports_are_independent_test() ->
    Reports = [
        report(0, [avp(624, <<7:64>>), avp(627, <<25:32>>)]),
        report(1, [avp(624, <<8:64>>), avp(627, <<50:32>>), avp(625, <<86401:32>>)]),
        report(2, [avp(624, <<9:64>>), avp(627, <<100:32>>), avp(649, <<"peer.example">>)]),
        report(0, [avp(624, <<10:64>>), avp(627, <<101:32>>)])
    ],
    Packet = wire_answer(Reports),
    ?assertEqual(
        {ok, [
            {ok, #{
                application_id => 16777251,
                scope => host,
                target => <<"host.example">>,
                sequence => 7,
                reduction => 25,
                validity => undefined
            }},
            {ok, #{
                application_id => 16777251,
                scope => realm,
                target => <<"realm.example">>,
                sequence => 8,
                reduction => 50,
                validity => 86401
            }},
            {ok, #{
                application_id => 16777251,
                scope => peer,
                target => <<"peer.example">>,
                sequence => 9,
                reduction => 100,
                validity => undefined
            }},
            {error, invalid_report}
        ]},
        necto_diameter_doic:decode_reports(Packet)
    ).

raw_peer_report_and_malformed_group_test() ->
    Peer = <<"peer.example">>,
    Padding = (4 - (byte_size(Peer) rem 4)) rem 4,
    Length = 8 + byte_size(Peer),
    Raw = <<
        624:32,
        0:8,
        16:24,
        9:64,
        626:32,
        0:8,
        12:24,
        2:32,
        627:32,
        0:8,
        12:24,
        100:32,
        649:32,
        0:8,
        Length:24,
        Peer/binary,
        0:(Padding * 8)
    >>,
    Header = #diameter_header{application_id = 16777251, is_request = false},
    Packet = #diameter_packet{header = Header, avps = [avp(623, Raw)]},
    ?assertMatch(
        {ok, [{ok, #{scope := peer, target := Peer, sequence := 9, reduction := 100}}]},
        necto_diameter_doic:decode_reports(Packet)
    ),
    ?assertEqual(
        {ok, [{error, invalid_report}]},
        necto_diameter_doic:decode_reports(Packet#diameter_packet{avps = [avp(623, <<Raw/binary, 1>>)]})
    ),
    ?assertEqual(
        {ok, [{error, invalid_report}]},
        necto_diameter_doic:decode_reports(Packet#diameter_packet{
            avps = [avp(623, <<Raw/binary, 700:32, 16#40:8, 8:24>>)]
        })
    ),
    ?assertMatch(
        {ok, [{ok, #{scope := peer}}]},
        necto_diameter_doic:decode_reports(Packet#diameter_packet{
            avps = [avp(623, <<Raw/binary, 700:32, 0:8, 8:24>>)]
        })
    ).

malformed_wire_reports_are_rejected_test() ->
    Cases = [
        [avp(624, <<1:64>>)],
        [avp(624, <<1:64>>), avp(624, <<2:64>>), avp(627, <<1:32>>)],
        [avp(624, <<1:32>>), avp(627, <<1:32>>)],
        [avp(624, <<1:64>>), avp(627, <<1:32>>), avp(625, <<1:32>>), avp(625, <<2:32>>)]
    ],
    Packet = wire_answer([report(0, Children) || Children <- Cases]),
    ?assertEqual(
        {ok, lists:duplicate(length(Cases), {error, invalid_report})},
        necto_diameter_doic:decode_reports(Packet)
    ),
    ?assertMatch(
        {ok, [{error, invalid_report}]},
        necto_diameter_doic:decode_reports(
            wire_answer([
                report(2, [avp(624, <<1:64>>), avp(627, <<1:32>>)])
            ])
        )
    ),
    ?assertMatch(
        {ok, [{error, invalid_report}]},
        necto_diameter_doic:decode_reports(
            wire_answer([
                report(2, [
                    avp(624, <<1:64>>),
                    avp(627, <<1:32>>),
                    avp(649, <<"peer.example">>),
                    avp(649, <<"other.example">>)
                ])
            ])
        )
    ),
    ?assertEqual({error, invalid_packet}, necto_diameter_doic:decode_reports(#diameter_packet{})).

answer_capabilities_are_transaction_scoped_test() ->
    Peer = <<"peer.example">>,
    ?assertEqual(
        {ok, #{loss => true, peer_report => true}},
        necto_diameter_doic:decode_capabilities(
            wire_answer([
                features([avp(622, <<17:64>>), avp(648, <<1:64>>), avp(649, Peer)])
            ]),
            Peer
        )
    ),
    ?assertEqual(
        {ok, #{loss => true, peer_report => false}},
        necto_diameter_doic:decode_capabilities(
            wire_answer([
                features([avp(622, <<17:64>>), avp(648, <<1:64>>), avp(649, <<"other.example">>)])
            ]),
            Peer
        )
    ),
    ?assertEqual(
        {ok, #{loss => true, peer_report => false}},
        necto_diameter_doic:decode_capabilities(wire_answer([features([])]), Peer)
    ),
    ?assertEqual(
        {ok, #{loss => true, peer_report => true}},
        necto_diameter_doic:decode_capabilities(
            wire_answer([
                features([avp(622, <<17:64>>), avp(648, <<1:64>>), avp(649, <<"PEER.example">>)])
            ]),
            Peer
        )
    ),
    ?assertEqual(
        {ok, #{loss => true, peer_report => false}},
        necto_diameter_doic:decode_capabilities(
            wire_answer([
                features([avp(622, <<17:64>>), avp(648, <<2:64>>), avp(649, Peer)])
            ]),
            Peer
        )
    ),
    ?assertEqual(
        {ok, #{loss => false, peer_report => false}},
        necto_diameter_doic:decode_capabilities(
            wire_answer([
                features([avp(622, <<2:64>>)])
            ]),
            Peer
        )
    ),
    ?assertEqual(
        {error, invalid_capabilities},
        necto_diameter_doic:decode_capabilities(wire_answer([features([avp(622, <<0:64>>)])]), Peer)
    ),
    ?assertEqual(
        {error, invalid_capabilities},
        necto_diameter_doic:decode_capabilities(wire_answer([features([]), features([])]), Peer)
    ),
    ?assertEqual(
        {error, invalid_capabilities},
        necto_diameter_doic:decode_capabilities(
            wire_answer([
                features([avp(622, <<1:64>>), avp(622, <<1:64>>)])
            ]),
            Peer
        )
    ),
    ?assertEqual(
        {error, missing_capabilities},
        necto_diameter_doic:decode_capabilities(wire_answer([]), Peer)
    ).

request_capabilities_replace_source_and_preserve_extensions_test() ->
    #diameter_packet{header = Header, avps = Avps} = wire_answer([
        features([
            avp(622, <<16:64>>), avp(649, <<"upstream.example">>), avp(7000, <<1, 2, 3>>)
        ])
    ]),
    Request = [Header#diameter_header{is_request = true} | Avps],
    {ok, Updated} = necto_diameter_doic:advertise_request(Request, <<"agent.example">>),
    #diameter_packet{avps = Decoded} = decode_wire(Updated),
    [[_ | Children]] = [Group || Group = [#diameter_avp{code = 621} | _] <- Decoded],
    ?assertMatch(
        [#diameter_avp{data = <<17:64>>}],
        [A || A = #diameter_avp{code = 622} <- Children]
    ),
    ?assertMatch(
        [#diameter_avp{data = <<1:64>>}],
        [A || A = #diameter_avp{code = 648} <- Children]
    ),
    ?assertMatch(
        [#diameter_avp{data = <<"agent.example">>}],
        [A || A = #diameter_avp{code = 649} <- Children]
    ),
    ?assertMatch(
        [#diameter_avp{data = <<1, 2, 3>>}],
        [A || A = #diameter_avp{code = 7000} <- Children]
    ),
    ?assertMatch(
        [#diameter_avp{data = <<"host.example">>}],
        [A || A = #diameter_avp{code = 264} <- Decoded]
    ).

request_capabilities_reject_malformed_input_test() ->
    #diameter_packet{header = Header, avps = Avps} = wire_answer([
        features([avp(622, <<1:64>>), avp(622, <<1:64>>)])
    ]),
    ?assertEqual(
        {error, invalid_capabilities},
        necto_diameter_doic:advertise_request(
            [Header#diameter_header{is_request = true} | Avps], <<"agent.example">>
        )
    ),
    ?assertEqual(
        {error, invalid_packet},
        necto_diameter_doic:advertise_request([Header | Avps], <<"agent.example">>)
    ).

request_capabilities_are_added_when_absent_test() ->
    #diameter_packet{header = Header, avps = Avps} = wire_answer([]),
    Request = [Header#diameter_header{is_request = true} | Avps],
    {ok, Updated} = necto_diameter_doic:advertise_request(Request, <<"agent.example">>),
    Decoded = decode_wire(Updated),
    ?assertEqual(
        {ok, #{doic => true, loss => true, peer_report => true}},
        necto_diameter_doic:request_capabilities(Decoded, <<"agent.example">>)
    ),
    ?assertEqual(
        {error, invalid_identity},
        necto_diameter_doic:advertise_request(Request, <<"not a valid identity">>)
    ).

incoming_request_capabilities_check_ingress_identity_test() ->
    #diameter_packet{header = Header, avps = Avps} = wire_answer([
        features([avp(622, <<17:64>>), avp(649, <<"INGRESS.example">>)])
    ]),
    Request = #diameter_packet{header = Header#diameter_header{is_request = true}, avps = Avps},
    ?assertEqual(
        {ok, #{doic => true, loss => true, peer_report => true}},
        necto_diameter_doic:request_capabilities(Request, <<"ingress.example">>)
    ),
    ?assertEqual(
        {ok, #{doic => true, loss => true, peer_report => false}},
        necto_diameter_doic:request_capabilities(Request, <<"other.example">>)
    ),
    ?assertEqual(
        {ok, #{doic => false, loss => false, peer_report => false}},
        necto_diameter_doic:request_capabilities(Request#diameter_packet{avps = []}, <<"ingress.example">>)
    ),
    ?assertEqual(
        {error, invalid_packet},
        necto_diameter_doic:request_capabilities(
            Request#diameter_packet{header = Header}, <<"ingress.example">>
        )
    ).

raw_capabilities_are_validated_for_both_sides_test() ->
    Peer = <<"peer.example">>,
    Raw = raw_group([
        {622, <<17:64>>}, {648, <<1:64>>}, {649, Peer}
    ]),
    #diameter_packet{header = Header} = Packet = wire_answer([]),
    Answer = Packet#diameter_packet{avps = [avp(621, Raw)]},
    ?assertEqual(
        {ok, #{loss => true, peer_report => true}},
        necto_diameter_doic:decode_capabilities(Answer, Peer)
    ),
    Request = Answer#diameter_packet{header = Header#diameter_header{is_request = true}},
    ?assertEqual(
        {ok, #{doic => true, loss => true, peer_report => true}},
        necto_diameter_doic:request_capabilities(Request, Peer)
    ),
    ?assertEqual(
        {error, invalid_capabilities},
        necto_diameter_doic:request_capabilities(
            Request#diameter_packet{avps = [avp(621, <<Raw/binary, 1>>)]}, Peer
        )
    ),
    ?assertEqual(
        {error, invalid_capabilities},
        necto_diameter_doic:decode_capabilities(
            Answer#diameter_packet{
                avps = [avp(621, <<Raw/binary, 700:32, 16#40:8, 8:24>>)]
            },
            Peer
        )
    ).

raw_capabilities_and_host_report_survive_base_relay_test() ->
    RawFeatures = raw_group([{622, <<17:64>>}, {648, <<1:64>>}, {649, <<"peer.example">>}]),
    RawHost = raw_group([{624, <<1:64>>}, {626, <<0:32>>}, {627, <<25:32>>}]),
    #diameter_packet{avps = Avps} = Packet = wire_answer([]),
    RawPacket = Packet#diameter_packet{avps = Avps ++ [avp(621, RawFeatures), avp(623, RawHost)]},
    {ok, Relayed} = necto_diameter_doic:relay_answer(
        RawPacket, #{doic => true, peer_report => false}, <<"agent.example">>
    ),
    Reencoded = decode_wire([Relayed#diameter_packet.header | Relayed#diameter_packet.avps]),
    ?assertMatch({ok, [{ok, #{scope := host}}]}, necto_diameter_doic:decode_reports(Reencoded)),
    ?assertEqual(
        {ok, #{loss => true, peer_report => false}},
        necto_diameter_doic:decode_capabilities(Reencoded, <<"agent.example">>)
    ),
    RawPeer = raw_group([
        {624, <<1:64>>}, {626, <<2:32>>}, {627, <<25:32>>}, {649, <<"peer.example">>}
    ]),
    {ok, PeerRelayed} = necto_diameter_doic:relay_answer(
        RawPacket#diameter_packet{avps = Avps ++ [avp(621, RawFeatures), avp(623, RawPeer)]},
        #{doic => true, peer_report => true},
        <<"agent.example">>
    ),
    PeerReencoded = decode_wire([
        PeerRelayed#diameter_packet.header | PeerRelayed#diameter_packet.avps
    ]),
    ?assertEqual({ok, []}, necto_diameter_doic:decode_reports(PeerReencoded)),
    ?assertEqual(
        {ok, #{loss => true, peer_report => true}},
        necto_diameter_doic:decode_capabilities(PeerReencoded, <<"agent.example">>)
    ).

raw_group(Entries) ->
    iolist_to_binary([
        begin
            Length = 8 + byte_size(Data),
            Padding = (4 - (Length rem 4)) rem 4,
            <<Code:32, 0:8, Length:24, Data/binary, 0:(Padding * 8)>>
        end
     || {Code, Data} <- Entries
    ]).

local_answer_strips_doic_but_preserves_unrelated_values_test() ->
    RawDoic = avp(649, <<"source.example">>),
    RawOther = avp(7000, <<1, 2, 3>>),
    VendorSpecific = RawDoic#diameter_avp{vendor_id = 10415},
    Message = [
        'ULA'
        | #{
            'Result-Code' => 2001,
            'OC-Supported-Features' => [#{}],
            'OC-OLR' => [#{}],
            'AVP' => [RawDoic, RawOther, VendorSpecific],
            'User-Name' => <<"user">>
        }
    ],
    ?assertEqual(
        [
            'ULA'
            | #{
                'Result-Code' => 2001,
                'AVP' => [RawOther, VendorSpecific],
                'User-Name' => <<"user">>
            }
        ],
        necto_diameter_doic:strip_answer_message(Message)
    ).

local_peer_report_wire_roundtrip_test() ->
    Identity = <<"agent.example">>,
    lists:foreach(
        fun({Sequence, Reduction, Validity}) ->
            {ok, Report} = necto_diameter_doic:encode_local_peer_report(
                Sequence, Reduction, Validity, Identity
            ),
            #diameter_packet{header = Header, avps = Avps} = wire_answer([]),
            Decoded = decode_wire([Header | Avps ++ [Report]]),
            ?assertMatch(
                {ok, [
                    {ok, #{
                        application_id := 16777251,
                        scope := peer,
                        target := Identity,
                        sequence := Sequence,
                        reduction := Reduction,
                        validity := Validity
                    }}
                ]},
                necto_diameter_doic:decode_reports(Decoded)
            )
        end,
        [{0, 25, 30}, {16#FFFFFFFFFFFFFFFF, 100, 86400}, {1, 25, 0}]
    ).

local_peer_report_rejects_invalid_values_test() ->
    Identity = <<"agent.example">>,
    lists:foreach(
        fun({Sequence, Reduction, Validity, Source}) ->
            ?assertEqual(
                {error, invalid_report},
                necto_diameter_doic:encode_local_peer_report(Sequence, Reduction, Validity, Source)
            )
        end,
        [
            {-1, 25, 30, Identity},
            {16#10000000000000000, 25, 30, Identity},
            {0, 0, 30, Identity},
            {0, 101, 30, Identity},
            {0, 25, 86401, Identity},
            {0, 25, 30, <<"not an identity">>}
        ]
    ).

relay_answer_strips_doic_for_unsupported_upstream_test() ->
    Packet = wire_answer([
        features([avp(622, <<17:64>>), avp(648, <<1:64>>), avp(649, <<"peer.example">>)]),
        report(2, [avp(624, <<1:64>>), avp(627, <<25:32>>), avp(649, <<"peer.example">>)]),
        report(0, [avp(624, <<2:64>>), avp(627, <<50:32>>)]),
        avp(7000, <<1, 2, 3>>)
    ]),
    {ok, Clean} = necto_diameter_doic:relay_answer(
        Packet, #{doic => false, peer_report => false}, <<"agent.example">>
    ),
    #diameter_packet{avps = Avps, header = Header, bin = Bin} = Clean,
    ?assertEqual(Packet#diameter_packet.header, Header),
    ?assertEqual(undefined, Bin),
    ?assertEqual([], Clean#diameter_packet.errors),
    ?assertEqual([], [
        A
     || A <- Avps, lists:member((opendsc_routing:header(A))#diameter_avp.code, [621, 623])
    ]),
    ?assertMatch([#diameter_avp{data = <<1, 2, 3>>}], [A || A = #diameter_avp{code = 7000} <- Avps]).

relay_answer_advertises_only_upstream_capabilities_test() ->
    Packet = wire_answer([
        features([avp(622, <<17:64>>), avp(648, <<1:64>>), avp(649, <<"peer.example">>)]),
        report(2, [avp(624, <<1:64>>), avp(627, <<25:32>>), avp(649, <<"peer.example">>)]),
        report(0, [avp(624, <<2:64>>), avp(627, <<50:32>>)])
    ]),
    lists:foreach(
        fun(PeerSupported) ->
            {ok, Clean} = necto_diameter_doic:relay_answer(
                Packet, #{doic => true, peer_report => PeerSupported}, <<"agent.example">>
            ),
            #diameter_packet{avps = Avps} =
                Reencoded = decode_wire([
                    Clean#diameter_packet.header | Clean#diameter_packet.avps
                ]),
            ?assertMatch({ok, [{ok, #{scope := host}}]}, necto_diameter_doic:decode_reports(Reencoded)),
            [[_ | Children]] = [Group || Group = [#diameter_avp{code = 621} | _] <- Avps],
            case PeerSupported of
                true ->
                    ?assertMatch(
                        [#diameter_avp{data = <<"agent.example">>}],
                        [A || A = #diameter_avp{code = 649} <- Children]
                    ),
                    ?assertMatch(
                        [#diameter_avp{data = <<1:64>>}],
                        [A || A = #diameter_avp{code = 648} <- Children]
                    );
                false ->
                    ?assertEqual([], [A || A = #diameter_avp{code = 649} <- Children]),
                    ?assertEqual([], [A || A = #diameter_avp{code = 648} <- Children]),
                    ?assertMatch(
                        [#diameter_avp{data = <<1:64>>}],
                        [A || A = #diameter_avp{code = 622} <- Children]
                    )
            end
        end,
        [false, true]
    ).

relay_answer_preserves_selected_base_algorithm_test() ->
    Packet = wire_answer([features([avp(622, <<2:64>>)])]),
    {ok, Clean} = necto_diameter_doic:relay_answer(
        Packet, #{doic => true, peer_report => true}, <<"agent.example">>
    ),
    #diameter_packet{avps = Avps} = decode_wire([
        Clean#diameter_packet.header | Clean#diameter_packet.avps
    ]),
    [[_ | Children]] = [Group || Group = [#diameter_avp{code = 621} | _] <- Avps],
    ?assertMatch(
        [#diameter_avp{data = <<18:64>>}],
        [A || A = #diameter_avp{code = 622} <- Children]
    ).

relay_answer_drops_malformed_base_reports_test() ->
    Packet = wire_answer([
        features([]),
        report(0, [avp(627, <<25:32>>)]),
        report(1, [avp(624, <<2:64>>), avp(627, <<50:32>>)]),
        report(3, [avp(624, <<3:64>>), avp(627, <<50:32>>)])
    ]),
    {ok, Clean} = necto_diameter_doic:relay_answer(
        Packet, #{doic => true, peer_report => false}, <<"agent.example">>
    ),
    #diameter_packet{avps = Avps} =
        Reencoded = decode_wire([
            Clean#diameter_packet.header | Clean#diameter_packet.avps
        ]),
    ?assertMatch({ok, [{ok, #{scope := realm}}]}, necto_diameter_doic:decode_reports(Reencoded)),
    ?assertEqual(1, length([Group || Group = [#diameter_avp{code = 623} | _] <- Avps])).

avp(Code, Data) ->
    #diameter_avp{code = Code, data = Data}.

features(Children) ->
    #diameter_avp{code = 621, type = 'Grouped', data = Children}.

report(Type, Children) ->
    #diameter_avp{
        code = 623,
        type = 'Grouped',
        data = [
            avp(626, <<Type:32>>) | Children
        ]
    }.

wire_answer(Reports) ->
    Header = #diameter_header{
        version = 1,
        cmd_code = 316,
        application_id = 16777251,
        hop_by_hop_id = 1,
        end_to_end_id = 2,
        is_request = false,
        is_proxiable = true
    },
    decode_wire([Header, avp(264, <<"host.example">>), avp(296, <<"realm.example">>) | Reports]).

decode_wire(Message) ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        #diameter_packet{bin = Wire} = diameter_codec:encode(opendsc_s6a_r19, Message),
        diameter_codec:decode(
            opendsc_s6a_r19,
            #{
                decode_format => map,
                string_decode => false,
                strict_mbit => true,
                strict_arities => false,
                rfc => 6733,
                avp_dictionaries => [diameter_gen_doic_rfc7683, opendsc_doic_rfc8581]
            },
            Wire
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

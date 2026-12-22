-module(opendsc_slg_validation_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

peer_fixture_identity_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    {ok, Gmlc} = opendsc_slg_peer:start(gmlc, self()),
    try
        {ok, Mme} = opendsc_slg_peer:start(mme, self()),
        try
            ?assertNotEqual(opendsc_slg_peer:identity(Gmlc), opendsc_slg_peer:identity(Mme)),
            ?assertNotEqual(opendsc_slg_peer:marker(Gmlc), opendsc_slg_peer:marker(Mme)),
            ?assertEqual(0, opendsc_slg_peer:request_count(Gmlc)),
            ?assertEqual(0, opendsc_slg_peer:request_count(Mme)),
            Request = #diameter_packet{
                msg = ['PLR' | #{'Session-Id' => opendsc_slg_peer:session_id(Mme)}]
            },
            {reply, ['PLA' | Answer]} = opendsc_slg_peer:handle_request(
                Request, maps:get(service, Mme), undefined
            ),
            ?assertEqual(opendsc_slg_peer:marker(Mme), maps:get('Location-Estimate', Answer)),
            ?assertEqual(1, opendsc_slg_peer:request_count(Mme)),
            receive
                {slg_peer_request, mme, Request} -> ok
            after 0 ->
                ?assert(false)
            end
        after
            ok = opendsc_slg_peer:stop(Mme)
        end
    after
        ok = opendsc_slg_peer:stop(Gmlc),
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

valid_plr_and_lrr_requests_test() ->
    ?assertEqual(ok, necto_diameter_slg_validation:validate(request(8388620, plr_avps()), request)),
    ?assertEqual(ok, necto_diameter_slg_validation:validate(request(8388621, lrr_avps()), request)).

missing_required_request_avp_test() ->
    Packet = request(8388620, lists:keydelete(293, #diameter_avp.code, plr_avps())),
    ?assertMatch(
        {error, #{result_code := 5005, failed_avp := #diameter_avp{code = 293, data = <<>>}}},
        necto_diameter_slg_validation:validate(Packet, request)
    ).

duplicate_singleton_request_avp_test() ->
    Avps = plr_avps(),
    Duplicate = avp(293, undefined, <<"other-mme.example.net">>),
    ?assertMatch(
        {error, #{result_code := 5009, failed_avp := #diameter_avp{code = 293, data = <<>>}}},
        necto_diameter_slg_validation:validate(request(8388620, Avps ++ [Duplicate]), request)
    ).

unsupported_mandatory_avp_is_reported_without_value_test() ->
    Packet = (request(8388620, plr_avps()))#diameter_packet{
        errors = [{5001, avp(99999, undefined, <<"must-not-leak">>)}]
    },
    ?assertMatch(
        {error, #{result_code := 5001, failed_avp := #diameter_avp{data = <<>>}}},
        necto_diameter_slg_validation:validate(Packet, request)
    ).

wrong_application_or_command_header_test() ->
    Packet = request(8388620, plr_avps()),
    WrongApplication = Packet#diameter_packet{
        header = (Packet#diameter_packet.header)#diameter_header{application_id = 4}
    },
    WrongCommand = Packet#diameter_packet{
        header = (Packet#diameter_packet.header)#diameter_header{cmd_code = 4}
    },
    ?assertMatch({error, #{result_code := 3001}}, necto_diameter_slg_validation:validate(WrongApplication, request)),
    ?assertMatch({error, #{result_code := 3008}}, necto_diameter_slg_validation:validate(WrongCommand, request)).

malformed_wire_packet_test() ->
    Packet = (request(8388620, plr_avps()))#diameter_packet{bin = <<1, 2, 3>>},
    ?assertMatch(
        {error, #{result_code := 5004}},
        necto_diameter_slg_validation:validate(Packet, request)
    ).

valid_pla_and_lra_answers_test() ->
    ?assertEqual(ok, necto_diameter_slg_validation:validate(answer(8388620, result_avps()), answer)),
    ?assertEqual(ok, necto_diameter_slg_validation:validate(answer(8388621, result_avps()), answer)).

answer_requires_exactly_one_result_test() ->
    Missing = answer(8388620, []),
    Duplicate = answer(8388620, result_avps() ++ [avp(268, undefined, <<2001:32>>)]),
    Both = answer(8388620, result_avps() ++ [experimental_result()]),
    ?assertMatch(
        {error, #{result_code := 5005}},
        necto_diameter_slg_validation:validate(Missing, answer)
    ),
    ?assertMatch(
        {error, #{result_code := 5009}},
        necto_diameter_slg_validation:validate(Duplicate, answer)
    ),
    ?assertMatch(
        {error, #{result_code := 5004}},
        necto_diameter_slg_validation:validate(Both, answer)
    ).

result_error_flag_must_match_test() ->
    Packet = answer(8388620, [avp(268, undefined, <<3002:32>>)]),
    ?assertMatch(
        {error, #{result_code := 5004}},
        necto_diameter_slg_validation:validate(Packet, answer)
    ).

valid_experimental_result_test() ->
    Packet = answer(8388620, [experimental_result()]),
    ?assertEqual(ok, necto_diameter_slg_validation:validate(Packet, answer)).

malformed_experimental_result_test() ->
    Packet = answer(8388620, [
        group(297, undefined, [
            avp(266, undefined, <<0:32>>),
            avp(298, undefined, <<1:32>>)
        ])
    ]),
    ?assertMatch(
        {error, #{result_code := 5004}},
        necto_diameter_slg_validation:validate(Packet, answer)
    ).

request(Command, Avps) ->
    packet(Command, true, Avps).

answer(Command, Avps) ->
    packet(Command, false, common_avps() ++ Avps).

packet(Command, IsRequest, Avps) ->
    #diameter_packet{
        header = #diameter_header{
            version = 1,
            application_id = 16777255,
            cmd_code = Command,
            is_request = IsRequest,
            is_proxiable = true,
            is_error = false,
            hop_by_hop_id = 1,
            end_to_end_id = 2
        },
        avps = Avps,
        errors = []
    }.

common_avps() ->
    [
        avp(263, undefined, <<"slg.example.net;slg;1">>),
        avp(277, undefined, <<1:32>>),
        avp(264, undefined, <<"gmlc.example.net">>),
        avp(296, undefined, <<"example.net">>)
    ].

plr_avps() ->
    common_avps() ++ [
        avp(293, undefined, <<"mme.example.net">>),
        avp(283, undefined, <<"example.net">>),
        avp(2500, 10415, <<0:32>>),
        group(2501, 10415, [avp(1238, 10415, <<"synthetic-gmlc">>)]),
        avp(1241, 10415, <<0:32>>)
    ].

lrr_avps() ->
    common_avps() ++ [
        avp(293, undefined, <<"gmlc.example.net">>),
        avp(283, undefined, <<"example.net">>),
        avp(2518, 10415, <<0:32>>)
    ].

result_avps() ->
    [avp(268, undefined, <<2001:32>>)].

experimental_result() ->
    group(297, undefined, [
        avp(266, undefined, <<10415:32>>),
        avp(298, undefined, <<1:32>>)
    ]).

avp(Code, Vendor, Data) ->
    #diameter_avp{code = Code, vendor_id = Vendor, data = Data}.

group(Code, Vendor, Children) ->
    #diameter_avp{code = Code, vendor_id = Vendor, type = 'Grouped', data = Children}.

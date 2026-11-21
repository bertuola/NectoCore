-module(opendsc_cx_dictionary_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

command_and_inherited_dictionary_test() ->
    Module = opendsc_cx_r19,
    ?assertEqual(16777216, Module:id()),
    lists:foreach(
        fun({Code, Request, Answer}) ->
            ?assertEqual({Code, 192, 16777216}, Module:msg_header(Request)),
            ?assertEqual({Code, 64, 16777216}, Module:msg_header(Answer)),
            ?assertEqual(Request, Module:msg_name(Code, true)),
            ?assertEqual(Answer, Module:msg_name(Code, false))
        end,
        [
            {300, 'UAR', 'UAA'},
            {301, 'SAR', 'SAA'},
            {302, 'LIR', 'LIA'},
            {303, 'MAR', 'MAA'},
            {304, 'RTR', 'RTA'},
            {305, 'PPR', 'PPA'}
        ]
    ),
    lists:foreach(
        fun({Name, Header, Type}) ->
            ?assertEqual(Header, Module:avp_header(Name)),
            {Code, _, Vendor} = Header,
            ?assertEqual({Name, Type}, Module:avp_name(Code, Vendor))
        end,
        [
            {'Public-Identity', {601, 192, 10415}, 'UTF8String'},
            {'SIP-Auth-Data-Item', {612, 192, 10415}, 'Grouped'},
            {'Proxy-Info', {284, 64, undefined}, 'Grouped'},
            {'Proxy-Host', {280, 64, undefined}, 'DiameterIdentity'},
            {'Proxy-State', {33, 64, undefined}, 'OctetString'},
            {'OC-Supported-Features', {621, 0, undefined}, 'Grouped'},
            {'OC-Feature-Vector', {622, 0, undefined}, 'Unsigned64'},
            {'OC-OLR', {623, 0, undefined}, 'Grouped'},
            {'OC-Sequence-Number', {624, 0, undefined}, 'Unsigned64'},
            {'OC-Report-Type', {626, 0, undefined}, 'Enumerated'}
        ]
    ),
    ?assertEqual(1, Module:avp_arity('RTR', 'Destination-Host')),
    ?assertEqual(1, Module:avp_arity('RTA', 'Session-Id')),
    ?assertEqual(1, Module:avp_arity('Proxy-Info', 'Proxy-Host')),
    ?assertEqual(1, Module:avp_arity('Proxy-Info', 'Proxy-State')),
    ?assertEqual({0, 1}, Module:avp_arity('OC-Supported-Features', 'OC-Feature-Vector')),
    ?assertEqual(1, Module:avp_arity('OC-OLR', 'OC-Sequence-Number')),
    ?assertEqual(1, Module:avp_arity('OC-OLR', 'OC-Report-Type')).

production_and_source_comparison_dictionary_match_test() ->
    ?assertEqual(
        dictionary_profile(ts29229_cx:dict()),
        dictionary_profile(opendsc_cx_r19:dict())
    ).

decoded_proxy_and_overload_groups_test() ->
    with_diameter(fun() ->
        Proxy = group(284, undefined, [
            avp(280, undefined, <<"proxy.example.net">>),
            avp(33, undefined, <<"state">>)
        ]),
        Features = group(621, undefined, [avp(622, undefined, <<1:64>>)]),
        Overload = group(623, undefined, [
            avp(624, undefined, <<1:64>>),
            avp(626, undefined, <<0:32>>)
        ]),
        Wire = packet(300, false, false, answer_avps() ++ [Features, Overload, Proxy]),
        #diameter_packet{errors = [], avps = Avps} = diameter_codec:decode(opendsc_cx_r19, Wire),
        lists:foreach(
            fun(Code) ->
                ?assertEqual(
                    1,
                    length([
                        Avp
                     || Item <- Avps,
                        Avp <- [opendsc_routing:header(Item)],
                        Avp#diameter_avp.code =:= Code,
                        Avp#diameter_avp.type =:= 'Grouped'
                    ])
                )
            end,
            [284, 621, 623]
        )
    end).

rtr_destination_host_wire_test() ->
    with_diameter(fun() ->
        Avps = [
            avp(263, undefined, <<"cx-session">>),
            group(260, undefined, [
                avp(266, undefined, <<10415:32>>),
                avp(258, undefined, <<16777216:32>>)
            ]),
            avp(277, undefined, <<1:32>>),
            avp(264, undefined, <<"hss.example.net">>),
            avp(296, undefined, <<"example.net">>),
            avp(283, undefined, <<"example.net">>),
            avp(1, undefined, <<"private-identity">>),
            group(615, 10415, [avp(616, 10415, <<0:32>>)])
        ],
        #diameter_packet{errors = Errors} =
            diameter_codec:decode(opendsc_cx_r19, packet(304, true, false, Avps)),
        ?assert(
            lists:any(
                fun
                    ({5005, #diameter_avp{code = 293}}) -> true;
                    (_) -> false
                end,
                Errors
            )
        ),
        WithHost = Avps ++ [avp(293, undefined, <<"scscf.example.net">>)],
        ?assertMatch(
            #diameter_packet{errors = []},
            diameter_codec:decode(opendsc_cx_r19, packet(304, true, false, WithHost))
        )
    end).

rta_session_cardinality_wire_test() ->
    with_diameter(fun() ->
        Avps = answer_avps(),
        #diameter_packet{errors = [], avps = Decoded} =
            diameter_codec:decode(opendsc_cx_r19, packet(304, false, false, Avps)),
        ?assertEqual(
            [<<"cx-session">>],
            [
                Avp#diameter_avp.data
             || Item <- Decoded,
                Avp <- [opendsc_routing:header(Item)],
                Avp#diameter_avp.code =:= 263
            ]
        ),
        Duplicate = Avps ++ [avp(263, undefined, <<"cx-session">>)],
        #diameter_packet{errors = Errors} =
            diameter_codec:decode(opendsc_cx_r19, packet(304, false, false, Duplicate)),
        ?assertMatch([{5009, #diameter_avp{code = 263}} | _], Errors)
    end).

generic_error_answer_wire_test() ->
    with_diameter(fun() ->
        Avps = [
            avp(263, undefined, <<"cx-session">>),
            avp(264, undefined, <<"hss.example.net">>),
            avp(296, undefined, <<"example.net">>),
            avp(268, undefined, <<3004:32>>)
        ],
        #diameter_packet{bin = Wire} = diameter_codec:encode(
            diameter_gen_base_rfc6733, [header(304, false, true) | Avps]
        ),
        #diameter_packet{errors = [], header = #diameter_header{is_error = true}} =
            diameter_codec:decode(diameter_gen_base_rfc6733, Wire)
    end).

deferred_extension_wire_preservation_test() ->
    with_diameter(fun() ->
        Deferred = #diameter_avp{code = 650, data = <<1, 2, 3, 4>>},
        DeferredChild = #diameter_avp{code = 667, vendor_id = 10415, data = <<30:32>>},
        Overload = group(623, undefined, [
            avp(624, undefined, <<1:64>>),
            avp(626, undefined, <<0:32>>),
            DeferredChild
        ]),
        Wire = packet(300, false, false, answer_avps() ++ [Deferred, Overload]),
        #diameter_packet{errors = [], header = Header, avps = Avps} =
            diameter_codec:decode(opendsc_cx_r19, Wire),
        #diameter_packet{bin = Forwarded} = diameter_codec:encode(
            opendsc_cx_r19, [Header | Avps]
        ),
        ?assertEqual(Wire, Forwarded)
    end).

known_m_bit_variants_wire_test() ->
    with_diameter(fun() ->
        lists:foreach(
            fun(IsMandatory) ->
                Feature = (avp(621, undefined, <<>>))#diameter_avp{
                    is_mandatory = IsMandatory
                },
                Wire = packet(300, false, false, answer_avps() ++ [Feature]),
                ?assertMatch(
                    #diameter_packet{errors = []},
                    diameter_codec:decode(opendsc_cx_r19, Wire)
                )
            end,
            [false, true]
        )
    end).

other_application_regression_test() ->
    ?assertEqual({316, 192, 16777251}, opendsc_s6a_r19:msg_header('ULR')),
    ?assertEqual({324, 192, 16777252}, opendsc_s13_r19:msg_header('ECR')),
    ?assertEqual({1401, 192, 10415}, opendsc_s13_r19:avp_header('Terminal-Information')).

answer_avps() ->
    [
        avp(263, undefined, <<"cx-session">>),
        group(260, undefined, [
            avp(266, undefined, <<10415:32>>),
            avp(258, undefined, <<16777216:32>>)
        ]),
        avp(277, undefined, <<1:32>>),
        avp(264, undefined, <<"hss.example.net">>),
        avp(296, undefined, <<"example.net">>),
        avp(268, undefined, <<2001:32>>)
    ].

packet(Command, Request, Error, Avps) ->
    #diameter_packet{bin = Wire} = diameter_codec:encode(
        opendsc_cx_r19, [header(Command, Request, Error) | Avps]
    ),
    Wire.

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

dictionary_profile(Dict) ->
    [Entry || Entry <- Dict, not dictionary_identity(Entry)].

dictionary_identity({name, _}) -> true;
dictionary_identity({prefix, _}) -> true;
dictionary_identity(_) -> false.

with_diameter(Fun) ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Fun()
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

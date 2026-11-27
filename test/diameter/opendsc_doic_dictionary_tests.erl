-module(opendsc_doic_dictionary_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

%% RFC 8581 sections 7.1.2, 7.3 and 7.4.
supplement_avp_contract_test() ->
    Module = opendsc_doic_rfc8581,
    lists:foreach(
        fun({Name, Code, Type}) ->
            ?assertEqual({Code, 0, undefined}, Module:avp_header(Name)),
            ?assertEqual({Name, Type}, Module:avp_name(Code, undefined)),
            ?assertEqual('AVP', Module:avp_name(Code, 10415))
        end,
        [
            {'OC-Peer-Algo', 648, 'Unsigned64'},
            {'SourceID', 649, 'DiameterIdentity'}
        ]
    ).

supplement_value_roundtrip_test() ->
    Module = opendsc_doic_rfc8581,
    lists:foreach(
        fun({Name, Value}) ->
            Encoded = Module:avp(encode, Value, Name, #{}),
            ?assertEqual(Value, Module:avp(decode, Encoded, Name, #{}))
        end,
        [
            {'OC-Peer-Algo', 16#FFFFFFFFFFFFFFFF},
            {'SourceID', <<"agent.example.net">>}
        ]
    ).

otp_doic_dictionary_coexistence_test() ->
    Base = diameter_gen_doic_rfc7683,
    Supplement = opendsc_doic_rfc8581,
    ?assertEqual({621, 0, undefined}, Base:avp_header('OC-Supported-Features')),
    ?assertEqual({623, 0, undefined}, Base:avp_header('OC-OLR')),
    ?assertEqual({'OC-Sequence-Number', 'Unsigned64'}, Base:avp_name(624, undefined)),
    ?assertEqual('AVP', Supplement:avp_name(621, undefined)),
    ?assertEqual('AVP', Supplement:avp_name(623, undefined)),
    ?assertEqual('AVP', Base:avp_name(648, undefined)),
    ?assertEqual('AVP', Base:avp_name(649, undefined)).

supplement_decodes_inside_existing_application_groups_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        lists:foreach(
            fun({Dict, AppId, Command}) ->
                Header = #diameter_header{
                    version = 1,
                    cmd_code = Command,
                    application_id = AppId,
                    hop_by_hop_id = 1,
                    end_to_end_id = 2,
                    is_request = false,
                    is_proxiable = true
                },
                Features = #diameter_avp{
                    code = 621,
                    type = 'Grouped',
                    data = [
                        #diameter_avp{code = 622, data = <<17:64>>},
                        #diameter_avp{code = 648, data = <<1:64>>},
                        #diameter_avp{code = 649, data = <<"agent.example.net">>}
                    ]
                },
                #diameter_packet{bin = Wire} = diameter_codec:encode(Dict, [Header, Features]),
                Options = #{
                    decode_format => map,
                    string_decode => false,
                    strict_mbit => true,
                    strict_arities => false,
                    rfc => 6733,
                    avp_dictionaries => [diameter_gen_doic_rfc7683, opendsc_doic_rfc8581]
                },
                #diameter_packet{avps = Avps, errors = []} =
                    diameter_codec:decode(Dict, Options, Wire),
                [Group] = [Avp || Avp = [#diameter_avp{code = 621} | _] <- Avps],
                ?assertMatch(
                    [#diameter_avp{code = 648, type = 'Unsigned64', value = 1}],
                    [Avp || Avp = #diameter_avp{code = 648} <- Group]
                ),
                ?assertMatch(
                    [#diameter_avp{
                        code = 649, type = 'DiameterIdentity', value = <<"agent.example.net">>
                    }],
                    [Avp || Avp = #diameter_avp{code = 649} <- Group]
                )
            end,
            [{opendsc_s6a_r19, 16777251, 316}, {opendsc_cx_r19, 16777216, 300}]
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

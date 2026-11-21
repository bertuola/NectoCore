-module(opendsc_sh_dictionary_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

application_and_commands_test() ->
    ?assertEqual(306, element(1, opendsc_sh_r19:msg_header('UDR'))),
    ?assertEqual(307, element(1, opendsc_sh_r19:msg_header('PUR'))),
    ?assertEqual(308, element(1, opendsc_sh_r19:msg_header('SNR'))),
    ?assertEqual(309, element(1, opendsc_sh_r19:msg_header('PNR'))).

userdata_and_identity_metadata_test() ->
    ?assertEqual(
        {702, 16#40, 10415},
        avp_shape('User-Data')
    ),
    ?assertEqual({701, 16#40, 10415}, avp_shape('MSISDN')),
    ?assertEqual({700, 16#40, 10415}, avp_shape('User-Identity')),
    ?assertEqual(
        {606, 16#40, 10415},
        avp_shape_cx('User-Data')
    ).

avp_shape(Name) ->
    {Code, Flags, Vendor} = opendsc_sh_r19:avp_header(Name),
    {Code, Flags band 16#40, Vendor}.

avp_shape_cx(Name) ->
    {Code, Flags, Vendor} = opendsc_cx_r19:avp_header(Name),
    {Code, Flags band 16#40, Vendor}.

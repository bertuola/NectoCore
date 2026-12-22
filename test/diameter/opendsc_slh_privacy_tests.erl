-module(opendsc_slh_privacy_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

topology_and_subscriber_markers_are_redacted_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
    Header = #diameter_header{
        version = 1,
        application_id = 16777291,
        cmd_code = 8388622,
        is_request = false,
        is_proxiable = true,
        hop_by_hop_id = 1,
        end_to_end_id = 2
    },
    Serving = #diameter_avp{
        code = 2401,
        vendor_id = 10415,
        is_mandatory = true,
        data = [
            #diameter_avp{
                code = 2402,
                vendor_id = 10415,
                is_mandatory = true,
                data = <<"mme-secret.example.net">>
            }
        ]
    },
    #diameter_packet{bin = Wire} =
        diameter_codec:encode(opendsc_slh_r19, [
            Header
            | [
                #diameter_avp{code = 263, data = <<"gmlc;slh">>},
                #diameter_avp{code = 277, data = <<1:32>>},
                #diameter_avp{code = 264, data = <<"hss.example.net">>},
                #diameter_avp{code = 296, data = <<"example.net">>},
                #diameter_avp{code = 268, data = <<2001:32>>},
                Serving,
                #diameter_avp{code = 1, data = <<"001010123456789">>}
            ]
        ]),
    lists:foreach(
        fun(Mode) ->
            {ok, Output} =
                necto_diameter_capture_redactor:redact(opendsc_slh_r19, Wire, Mode),
            ?assertEqual(nomatch, binary:match(Output, <<"mme-secret.example.net">>)),
            case Mode of
                masked ->
                    ?assertEqual(nomatch, binary:match(Output, <<"001010123456789">>));
                unmasked_subscriber_ids ->
                    ok
            end
        end,
        [masked, unmasked_subscriber_ids]
    )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

unknown_topology_avp_fails_closed_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Header = #diameter_header{
            version = 1,
            application_id = 16777291,
            cmd_code = 8388622,
            is_request = false,
            is_proxiable = true,
            hop_by_hop_id = 1,
            end_to_end_id = 2
        },
        Unknown = #diameter_avp{
            code = 99999,
            vendor_id = 10415,
            data = <<"unknown-topology-marker">>
        },
        #diameter_packet{bin = Wire} =
            diameter_codec:encode(opendsc_slh_r19, [
                Header
                | [
                    #diameter_avp{code = 263, data = <<"gmlc;slh">>},
                    #diameter_avp{code = 277, data = <<1:32>>},
                    #diameter_avp{code = 264, data = <<"hss.example.net">>},
                    #diameter_avp{code = 296, data = <<"example.net">>},
                    Unknown
                ]
            ]),
        lists:foreach(
            fun(Mode) ->
                ?assertEqual(
                    {error, unclassifiable_avp},
                    necto_diameter_capture_redactor:redact(opendsc_slh_r19, Wire, Mode)
                )
            end,
            [masked, unmasked_subscriber_ids]
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

malformed_capture_input_fails_closed_test() ->
    lists:foreach(
        fun(Mode) ->
            ?assertEqual(
                {error, invalid_input},
                necto_diameter_capture_redactor:redact(opendsc_slh_r19, <<1, 2, 3>>, Mode)
            )
        end,
        [masked, unmasked_subscriber_ids]
    ).

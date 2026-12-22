-module(opendsc_s13_privacy_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

s13_equipment_and_subscriber_markers_are_masked_in_every_capture_mode_test() ->
    with_diameter(fun() ->
        Markers = [
            <<"f18-imei-marker">>,
            <<"f18-software-version-marker">>,
            <<"f18-imsi-marker">>
        ],
        Wire = ecr_wire(Markers),
        lists:foreach(
            fun(Mode) ->
                {ok, Redacted} = necto_diameter_capture_redactor:redact(opendsc_s13_r19, Wire, Mode),
                ?assertMatch(
                    #diameter_packet{errors = []},
                    diameter_codec:decode(
                        opendsc_s13_r19, Redacted
                    )
                ),
                lists:foreach(
                    fun(Marker) -> ?assertEqual(nomatch, binary:match(Redacted, Marker)) end,
                    Markers
                )
            end,
            [masked, unmasked_subscriber_ids]
        ),
        ?assert(lists:all(fun(Marker) -> binary:match(Wire, Marker) =/= nomatch end, Markers))
    end).

malformed_s13_ecr_fails_closed_test() ->
    with_diameter(fun() ->
        Wire = ecr_wire([
            <<"f18-imei-marker">>,
            <<"f18-software-version-marker">>,
            <<"f18-imsi-marker">>
        ]),
        ?assertMatch(
            {error, _},
            necto_diameter_capture_redactor:redact(opendsc_s13_r19, <<Wire/binary, 1, 2, 3>>, masked)
        )
    end).

unknown_s13_ecr_avp_fails_closed_test() ->
    with_diameter(fun() ->
        Wire = ecr_with_unknown_avp(<<"f18-unknown-avp-marker">>),
        lists:foreach(
            fun(Mode) ->
                ?assertMatch(
                    {error, _},
                    necto_diameter_capture_redactor:redact(opendsc_s13_r19, Wire, Mode)
                )
            end,
            [masked, unmasked_subscriber_ids]
        )
    end).

diagnostic_fields_do_not_accept_s13_identity_markers_test() ->
    Marker = <<"f18-diagnostic-identity-marker">>,
    SafeTrace = necto_trace:test_safe_attributes(#{
        <<"application">> => <<"s13">>,
        <<"command">> => <<"ecr">>,
        <<"imei">> => Marker,
        <<"user.name">> => Marker
    }),
    ?assertEqual(
        #{<<"application">> => <<"s13">>, <<"command">> => <<"ecr">>},
        SafeTrace
    ),
    SafeDimensions = necto_metrics:normalize_dimensions(
        #{
            peer_id => <<"mme">>,
            application => <<"s13">>,
            command => <<"ecr">>,
            imei => Marker
        },
        #{
            peer_ids => [<<"mme">>],
            applications => [<<"s13">>],
            commands => [<<"ecr">>]
        }
    ),
    ?assertEqual(
        #{peer_id => <<"mme">>, application => <<"s13">>, command => <<"ecr">>},
        SafeDimensions
    ),
    Event = necto_core_log:event(<<"diameter.validation.failed">>, #{
        validation_stage => request,
        avp_code => 1402,
        avp_vendor_id => 10415,
        imei => Marker,
        payload => Marker
    }),
    ?assertEqual(nomatch, binary:match(term_to_binary(Event), Marker)).

malformed_meid_ecr_is_never_returned_unmasked_test() ->
    with_diameter(fun() ->
        Marker = <<"f18-malformed-meid-marker">>,
        Wire = ecr_with_meid(Marker),
        ?assertNotEqual(nomatch, binary:match(Wire, Marker)),
        case necto_diameter_capture_redactor:redact(opendsc_s13_r19, Wire, unmasked_subscriber_ids) of
            {ok, Redacted} -> ?assertEqual(nomatch, binary:match(Redacted, Marker));
            {error, _} -> ok
        end
    end).

ecr_wire([Imei, SoftwareVersion, UserName]) ->
    Request = [
        'ECR'
        | #{
            'Session-Id' => <<"mme.example.net;s13;privacy">>,
            'Auth-Session-State' => 1,
            'Origin-Host' => <<"mme.example.net">>,
            'Origin-Realm' => <<"example.net">>,
            'Destination-Realm' => <<"eir.example.net">>,
            'User-Name' => UserName,
            'Terminal-Information' => #{
                'IMEI' => Imei,
                'Software-Version' => SoftwareVersion
            }
        }
    ],
    #diameter_packet{bin = Wire, errors = []} = diameter_codec:encode(opendsc_s13_r19, Request),
    Wire.

ecr_with_meid(Meid) ->
    Header = #diameter_header{
        version = 1,
        cmd_code = 324,
        application_id = 16777252,
        hop_by_hop_id = 1,
        end_to_end_id = 2,
        is_request = true,
        is_proxiable = true
    },
    Avps = [
        #diameter_avp{code = 263, data = <<"mme.example.net;s13;malformed">>},
        #diameter_avp{code = 277, data = <<1:32>>},
        #diameter_avp{code = 264, data = <<"mme.example.net">>},
        #diameter_avp{code = 296, data = <<"example.net">>},
        #diameter_avp{code = 283, data = <<"eir.example.net">>},
        #diameter_avp{
            code = 1401,
            vendor_id = 10415,
            type = 'Grouped',
            data = [
                #diameter_avp{code = 1402, vendor_id = 10415, data = <<"49000000000001">>},
                #diameter_avp{code = 1471, vendor_id = 10415, data = Meid}
            ]
        }
    ],
    #diameter_packet{bin = Wire} = diameter_codec:encode(opendsc_s13_r19, [Header | Avps]),
    Wire.

ecr_with_unknown_avp(Marker) ->
    Header = #diameter_header{
        version = 1,
        cmd_code = 324,
        application_id = 16777252,
        hop_by_hop_id = 1,
        end_to_end_id = 2,
        is_request = true,
        is_proxiable = true
    },
    Avps = [
        #diameter_avp{code = 263, data = <<"mme.example.net;s13;unknown">>},
        #diameter_avp{code = 277, data = <<1:32>>},
        #diameter_avp{code = 264, data = <<"mme.example.net">>},
        #diameter_avp{code = 296, data = <<"example.net">>},
        #diameter_avp{code = 283, data = <<"eir.example.net">>},
        #diameter_avp{
            code = 99999,
            vendor_id = 10415,
            data = Marker,
            is_mandatory = false
        }
    ],
    #diameter_packet{bin = Wire} = diameter_codec:encode(opendsc_s13_r19, [Header | Avps]),
    Wire.

with_diameter(Fun) ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Fun()
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

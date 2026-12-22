-module(opendsc_cx_capture_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

cx_proxy_and_capture_privacy_test() ->
    with_dictionary(fun() ->
        ?assertEqual({280, 64, undefined}, ts29229_cx:avp_header('Proxy-Host')),
        ?assertEqual({33, 64, undefined}, ts29229_cx:avp_header('Proxy-State')),
        Proxy = group(284, undefined, [
            (avp(280, undefined, <<"proxy.example.net">>))#diameter_avp{is_mandatory = true},
            (avp(33, undefined, <<"opaque-proxy-state">>))#diameter_avp{is_mandatory = true}
        ]),
        Wire = packet(305, false, [avp(268, undefined, <<2001:32>>), Proxy]),
        ?assertMatch(#diameter_packet{errors = []}, diameter_codec:decode(ts29229_cx, Wire)),
        lists:foreach(
            fun(Mode) ->
                {ok, Captured} = necto_diameter_capture_redactor:redact(ts29229_cx, Wire, Mode),
                ?assertMatch(
                    #diameter_packet{errors = []}, diameter_codec:decode(ts29229_cx, Captured)
                ),
                lists:foreach(
                    fun(Marker) -> ?assertEqual(nomatch, binary:match(Captured, Marker)) end,
                    [<<"private-session">>, <<"hss.example.net">>, <<"opaque-proxy-state">>]
                )
            end,
            [masked, unmasked_subscriber_ids]
        )
    end).

cx_authentication_and_failed_avp_test() ->
    with_dictionary(fun() ->
        Auth = group(612, 10415, [
            avp(608, 10415, <<"SIP Digest">>),
            avp(609, 10415, <<"authentication-marker">>),
            group(635, 10415, [
                avp(104, undefined, <<"realm-marker">>),
                avp(110, undefined, <<"auth">>),
                avp(121, undefined, <<"digest-secret">>)
            ])
        ]),
        Failed = group(279, undefined, [avp(1, undefined, <<"failed-identity">>)]),
        Wire = packet(303, false, [
            avp(268, undefined, <<2001:32>>),
            avp(1, undefined, <<"permitted-identity">>),
            Auth,
            Failed
        ]),
        ?assertMatch(#diameter_packet{errors = []}, diameter_codec:decode(ts29229_cx, Wire)),
        {ok, ProductionCapture} = necto_diameter_capture_redactor:redact(opendsc_cx_r19, Wire, masked),
        {ok, ComparisonCapture} = necto_diameter_capture_redactor:redact(ts29229_cx, Wire, masked),
        ?assertEqual(ComparisonCapture, ProductionCapture),
        lists:foreach(
            fun(Mode) ->
                {ok, Captured} = necto_diameter_capture_redactor:redact(ts29229_cx, Wire, Mode),
                lists:foreach(
                    fun(Marker) -> ?assertEqual(nomatch, binary:match(Captured, Marker)) end,
                    [
                        <<"authentication-marker">>,
                        <<"digest-secret">>,
                        <<"realm-marker">>,
                        <<"failed-identity">>
                    ]
                ),
                [AuthData] = values(612, 10415, body(Captured)),
                [Authentication] = values(609, 10415, AuthData),
                ?assertEqual(
                    binary:copy(<<0>>, byte_size(<<"authentication-marker">>)), Authentication
                ),
                [Digest] = values(635, 10415, AuthData),
                ?assertEqual(
                    [binary:copy(<<0>>, byte_size(<<"digest-secret">>))],
                    values(121, undefined, Digest)
                ),
                case Mode of
                    masked ->
                        ?assertEqual(nomatch, binary:match(Captured, <<"permitted-identity">>));
                    unmasked_subscriber_ids ->
                        ?assertNotEqual(nomatch, binary:match(Captured, <<"permitted-identity">>))
                end
            end,
            [masked, unmasked_subscriber_ids]
        )
    end).

cx_unexpected_known_extension_fails_closed_test() ->
    with_dictionary(fun() ->
        Wire = packet(305, false, [
            avp(268, undefined, <<2001:32>>),
            avp(601, 10415, <<"unexpected-identity">>)
        ]),
        ?assertMatch(#diameter_packet{errors = []}, diameter_codec:decode(ts29229_cx, Wire)),
        ?assertEqual(
            {error, unclassifiable_avp},
            necto_diameter_capture_redactor:redact(ts29229_cx, Wire, unmasked_subscriber_ids)
        )
    end).

cx_named_dictionary_paths_have_capture_classifications_test() ->
    with_dictionary(fun() ->
        Parents = [
            'UAR',
            'UAA',
            'SAR',
            'SAA',
            'LIR',
            'LIA',
            'MAR',
            'MAA',
            'RTR',
            'RTA',
            'PPR',
            'PPA',
            'Server-Capabilities',
            'SIP-Auth-Data-Item',
            'Deregistration-Reason',
            'Charging-Information',
            'Supported-Features',
            'Supported-Applications',
            'Associated-Identities',
            'SIP-Digest-Authenticate',
            'SCSCF-Restoration-Info',
            'Subscription-Info',
            'Associated-Registered-Identities',
            'Restoration-Info',
            'Identity-with-Emergency-Registration',
            'Allowed-WAF-WWSF-Identities',
            'Experimental-Result',
            'Vendor-Specific-Application-Id',
            'Proxy-Info',
            'OC-Supported-Features',
            'OC-OLR'
        ],
        lists:foreach(
            fun(Parent) ->
                lists:foreach(
                    fun
                        ({'AVP', _}) ->
                            ok;
                        ({Name, _}) ->
                            {Code, Flags, Vendor} = ts29229_cx:avp_header(Name),
                            EffectiveVendor =
                                case Flags band 16#80 of
                                    0 -> undefined;
                                    _ -> Vendor
                                end,
                            {Name, Type} = ts29229_cx:avp_name(Code, EffectiveVendor),
                            Class = necto_diameter_capture_cx:classify(
                                ts29229_cx, Parent, Code, EffectiveVendor, Name, Type
                            ),
                            case Name of
                                'Line-Identifier' -> ?assertEqual(unclassified, Class);
                                _ -> ?assertNotEqual(unclassified, Class)
                            end
                    end,
                    ts29229_cx:avp_arity(Parent)
                )
            end,
            Parents
        )
    end).

cx_deferred_authentication_extension_fails_closed_test() ->
    with_dictionary(fun() ->
        Auth = group(612, 10415, [
            avp(608, 10415, <<"NASS-Bundled">>),
            avp(500, 13019, <<"line-identity">>)
        ]),
        Wire = packet(303, false, [avp(268, undefined, <<2001:32>>), Auth]),
        ?assertMatch(#diameter_packet{errors = []}, diameter_codec:decode(ts29229_cx, Wire)),
        lists:foreach(
            fun(Mode) ->
                ?assertEqual(
                    {error, unclassifiable_avp},
                    necto_diameter_capture_redactor:redact(ts29229_cx, Wire, Mode)
                )
            end,
            [masked, unmasked_subscriber_ids]
        )
    end).

cx_overload_and_authentication_vendor_collision_test() ->
    with_dictionary(fun() ->
        Overload = group(623, undefined, [
            avp(624, undefined, <<42:64>>),
            avp(626, undefined, <<0:32>>),
            avp(625, undefined, <<120:32>>)
        ]),
        Auth = group(612, 10415, [
            avp(608, 10415, <<"Digest-AKAv1-MD5">>),
            avp(625, 10415, <<"confidential-key">>)
        ]),
        Wire = packet(303, false, [avp(268, undefined, <<2001:32>>), Overload, Auth]),
        ?assertMatch(#diameter_packet{errors = []}, diameter_codec:decode(ts29229_cx, Wire)),
        {ok, Captured} =
            necto_diameter_capture_redactor:redact(ts29229_cx, Wire, unmasked_subscriber_ids),
        [CapturedOverload] = values(623, undefined, body(Captured)),
        ?assertEqual([<<120:32>>], values(625, undefined, CapturedOverload)),
        [CapturedAuth] = values(612, 10415, body(Captured)),
        ?assertEqual(
            [binary:copy(<<0>>, byte_size(<<"confidential-key">>))],
            values(625, 10415, CapturedAuth)
        )
    end).

cx_charging_uri_is_masked_and_decodable_test() ->
    with_dictionary(fun() ->
        Uri = <<"aaa://charging.private.example.net:3868;transport=tcp">>,
        Charging = group(618, 10415, [avp(619, 10415, Uri)]),
        Wire = packet(301, false, [avp(268, undefined, <<2001:32>>), Charging]),
        ?assertMatch(#diameter_packet{errors = []}, diameter_codec:decode(ts29229_cx, Wire)),
        lists:foreach(
            fun(Mode) ->
                {ok, Captured} = necto_diameter_capture_redactor:redact(ts29229_cx, Wire, Mode),
                ?assertMatch(
                    #diameter_packet{errors = []}, diameter_codec:decode(ts29229_cx, Captured)
                ),
                ?assertEqual(nomatch, binary:match(Captured, <<"charging.private.example.net">>)),
                [CapturedCharging] = values(618, 10415, body(Captured)),
                [CapturedUri] = values(619, 10415, CapturedCharging),
                ?assertEqual(byte_size(Uri), byte_size(CapturedUri))
            end,
            [masked, unmasked_subscriber_ids]
        )
    end).

cx_restoration_identity_stays_masked_test() ->
    with_dictionary(fun() ->
        Restoration = group(639, 10415, [
            avp(1, undefined, <<"restoration-identity">>),
            group(649, 10415, [
                avp(640, 10415, <<"path-marker">>),
                avp(641, 10415, <<"contact-marker">>)
            ])
        ]),
        Wire = packet(301, false, [
            avp(268, undefined, <<2001:32>>),
            avp(1, undefined, <<"normal-identity">>),
            Restoration
        ]),
        ?assertMatch(#diameter_packet{errors = []}, diameter_codec:decode(ts29229_cx, Wire)),
        {ok, Captured} =
            necto_diameter_capture_redactor:redact(ts29229_cx, Wire, unmasked_subscriber_ids),
        ?assertNotEqual(nomatch, binary:match(Captured, <<"normal-identity">>)),
        lists:foreach(
            fun(Marker) -> ?assertEqual(nomatch, binary:match(Captured, Marker)) end,
            [<<"restoration-identity">>, <<"path-marker">>, <<"contact-marker">>]
        )
    end).

cx_generic_error_answer_test() ->
    with_dictionary(fun() ->
        Header = (header(305, false))#diameter_header{is_error = true},
        Avps = [
            avp(263, undefined, <<"private-session">>),
            avp(264, undefined, <<"hss.example.net">>),
            avp(296, undefined, <<"example.net">>),
            avp(268, undefined, <<3002:32>>),
            avp(281, undefined, <<"private-error">>),
            group(279, undefined, [avp(1, undefined, <<"failed-identity">>)])
        ],
        #diameter_packet{bin = Wire} = diameter_codec:encode(ts29229_cx, [Header | Avps]),
        ?assertMatch(
            #diameter_packet{errors = []},
            diameter_codec:decode(
                {diameter_gen_base_rfc6733, ts29229_cx},
                #{decode_format => record, string_decode => true, strict_mbit => true, rfc => 6733},
                Wire
            )
        ),
        {ok, Captured} =
            necto_diameter_capture_redactor:redact(ts29229_cx, Wire, unmasked_subscriber_ids),
        lists:foreach(
            fun(Marker) -> ?assertEqual(nomatch, binary:match(Captured, Marker)) end,
            [<<"private-session">>, <<"private-error">>, <<"failed-identity">>]
        )
    end).

shared_application_id_does_not_select_cx_policy_test() ->
    with_dictionary(fun() ->
        Header = (header(305, false))#diameter_header{is_error = true},
        Avps = [
            avp(263, undefined, <<"legacy-session">>),
            avp(264, undefined, <<"origin.example.net">>),
            avp(296, undefined, <<"example.net">>),
            avp(268, undefined, <<3004:32>>)
        ],
        #diameter_packet{bin = Wire} = diameter_codec:encode(
            diameter_gen_base_rfc6733, [Header | Avps]
        ),
        {ok, Captured} = necto_diameter_capture_redactor:redact(
            diameter_gen_base_rfc6733, Wire, masked
        ),
        ?assertNotEqual(nomatch, binary:match(Captured, <<"legacy-session">>))
    end).

cx_untrusted_padding_is_not_persisted_test() ->
    with_dictionary(fun() ->
        Wire = packet(305, false, [avp(268, undefined, <<2001:32>>)]),
        Padded = binary:replace(
            Wire, <<"private-session", 0>>, <<"private-session", $X>>
        ),
        ?assertNotEqual(Wire, Padded),
        ?assertMatch(#diameter_packet{errors = []}, diameter_codec:decode(ts29229_cx, Padded)),
        {ok, Captured} = necto_diameter_capture_redactor:redact(ts29229_cx, Padded, masked),
        ?assertEqual(nomatch, binary:match(Captured, <<$X>>)),
        ?assertEqual(byte_size(Padded), byte_size(Captured))
    end).

packet(Command, IsRequest, Extra) ->
    Header = header(Command, IsRequest),
    Avps =
        [
            avp(263, undefined, <<"private-session">>),
            group(260, undefined, [
                avp(266, undefined, <<10415:32>>),
                avp(258, undefined, <<16777216:32>>)
            ]),
            avp(277, undefined, <<1:32>>),
            avp(264, undefined, <<"hss.example.net">>),
            avp(296, undefined, <<"example.net">>)
        ] ++ Extra,
    #diameter_packet{bin = Wire} = diameter_codec:encode(ts29229_cx, [Header | Avps]),
    Wire.

header(Command, IsRequest) ->
    #diameter_header{
        version = 1,
        cmd_code = Command,
        application_id = 16777216,
        hop_by_hop_id = 1,
        end_to_end_id = 2,
        is_request = IsRequest,
        is_proxiable = true
    }.

avp(Code, Vendor, Data) ->
    #diameter_avp{code = Code, vendor_id = Vendor, data = Data, is_mandatory = false}.

group(Code, Vendor, Children) ->
    #diameter_avp{code = Code, vendor_id = Vendor, type = 'Grouped', data = Children}.

body(<<_:20/binary, Body/binary>>) -> Body.

values(_Code, _Vendor, <<>>) ->
    [];
values(Code, Vendor, <<Current:32, Flags:8, Length:24, Rest/binary>>) ->
    HasVendor = Flags band 16#80 =/= 0,
    HeaderLength =
        case HasVendor of
            true -> 12;
            false -> 8
        end,
    ValueLength = Length - HeaderLength,
    PaddingLength = (4 - (Length rem 4)) rem 4,
    {CurrentVendor, DataAndTail} =
        case HasVendor of
            true ->
                <<V:32, AfterVendor/binary>> = Rest,
                {V, AfterVendor};
            false ->
                {undefined, Rest}
        end,
    <<Value:ValueLength/binary, _:PaddingLength/binary, Tail/binary>> = DataAndTail,
    case {Current, CurrentVendor} of
        {Code, Vendor} -> [Value | values(Code, Vendor, Tail)];
        _ -> values(Code, Vendor, Tail)
    end.

with_dictionary(Fun) ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        {module, ts29229_cx} = code:ensure_loaded(ts29229_cx),
        Fun()
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

-module(opendsc_slg_privacy_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

location_and_subscriber_markers_follow_both_capture_modes_test() ->
    with_diameter(fun() ->
        UserName = <<"slg-imsi-marker">>,
        Msisdn = <<"slg-msisdn-marker">>,
        Location = <<"slg-location-estimate-marker">>,
        ServingNode = grouped(2401, [
            avp(2402, <<"slg-mme-name-marker">>),
            avp(2408, <<"slg-mme-realm-marker">>)
        ]),
        Motion = grouped(2559, [
            avp(2560, <<16#A1, 16#B2, 16#C3, 7>>),
            avp(2562, <<16#A1, 16#B2, 16#C3, 9>>)
        ]),
        #diameter_packet{bin = Wire} = packet(8388620, true, [
            avp(263, <<"slg-privacy-session">>),
            avp(277, <<1:32>>),
            avp(264, <<"gmlc.example.net">>),
            avp(296, <<"example.net">>),
            avp(293, <<"mme.example.net">>),
            avp(283, <<"example.net">>),
            avp(2500, <<0:32>>),
            grouped(2501, [avp(1238, <<"test-gmlc">>)]),
            avp(1241, <<0:32>>),
            avp(1, UserName),
            avp(701, Msisdn),
            ServingNode,
            Motion,
            avp(1242, Location)
        ]),
        lists:foreach(
            fun(Mode) ->
                {ok, Redacted} = necto_diameter_capture_redactor:redact(opendsc_slg_r19, Wire, Mode),
                ?assertEqual(nomatch, binary:match(Redacted, Location)),
                ?assertEqual(nomatch, binary:match(Redacted, <<"slg-mme-name-marker">>)),
                ?assertEqual(nomatch, binary:match(Redacted, <<"slg-mme-realm-marker">>)),
                ?assertEqual(nomatch, binary:match(Redacted, <<16#A1, 16#B2, 16#C3, 7>>)),
                case Mode of
                    masked ->
                        ?assertEqual(nomatch, binary:match(Redacted, UserName)),
                        ?assertEqual(nomatch, binary:match(Redacted, Msisdn));
                    unmasked_subscriber_ids ->
                        ?assertNotEqual(nomatch, binary:match(Redacted, UserName)),
                        ?assertNotEqual(nomatch, binary:match(Redacted, Msisdn))
                end
            end,
            [masked, unmasked_subscriber_ids]
        )
    end).

unknown_or_malformed_sl_g_content_fails_closed_test() ->
    with_diameter(fun() ->
        Base = packet(8388620, true, [
            avp(263, <<"slg-privacy-session">>),
            avp(277, <<1:32>>),
            avp(264, <<"gmlc.example.net">>),
            avp(296, <<"example.net">>),
            avp(293, <<"mme.example.net">>),
            avp(283, <<"example.net">>),
            avp(2500, <<0:32>>),
            grouped(2501, [avp(1238, <<"test-gmlc">>)]),
            avp(1241, <<0:32>>)
        ]),
        #diameter_packet{bin = Valid} = Base,
        #diameter_packet{header = Header, avps = Avps} =
            diameter_codec:decode(opendsc_slg_r19, Valid),
        Unknown = #diameter_avp{code = 99999, vendor_id = 10415, data = <<"unclassified-marker">>},
        #diameter_packet{bin = UnknownWire} =
            diameter_codec:encode(opendsc_slg_r19, [Header | Avps ++ [Unknown]]),
        lists:foreach(
            fun(Mode) ->
                ?assertEqual(
                    {error, unclassifiable_avp},
                    necto_diameter_capture_redactor:redact(opendsc_slg_r19, UnknownWire, Mode)
                ),
                ?assertEqual(
                    {error, invalid_input},
                    necto_diameter_capture_redactor:redact(opendsc_slg_r19, <<1, 2, 3>>, Mode)
                )
            end,
            [masked, unmasked_subscriber_ids]
        )
    end).

packet(Command, IsRequest, Avps) ->
    diameter_codec:encode(opendsc_slg_r19, [
        #diameter_header{
            version = 1,
            application_id = 16777255,
            cmd_code = Command,
            is_request = IsRequest,
            is_proxiable = true,
            hop_by_hop_id = 1,
            end_to_end_id = 2
        }
        | Avps
    ]).

avp(Code, Data) ->
    #diameter_avp{code = Code, vendor_id = vendor_id(Code), data = Data}.

grouped(Code, Children) ->
    #diameter_avp{code = Code, vendor_id = 10415, type = 'Grouped', data = Children}.

vendor_id(Code) when
    Code =:= 1;
    Code =:= 263;
    Code =:= 264;
    Code =:= 277;
    Code =:= 283;
    Code =:= 293;
    Code =:= 296
->
    undefined;
vendor_id(_) ->
    10415.

with_diameter(Fun) ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Fun()
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

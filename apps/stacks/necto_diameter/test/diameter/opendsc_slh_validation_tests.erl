-module(opendsc_slh_validation_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

valid_rir_test() ->
    Packet = packet(true, [
        avp(263, undefined, <<"gmlc;129;">>),
        avp(277, undefined, <<1:32>>),
        avp(264, undefined, <<"gmlc.example.net">>),
        avp(296, undefined, <<"example.net">>),
        avp(283, undefined, <<"hss.example.net">>),
        avp(1, undefined, <<"001010123456789">>)
    ]),
    ?assertEqual(ok, necto_diameter_slh_validation:validate(Packet, request)).

missing_subscriber_test() ->
    Packet = packet(true, [
        avp(263, undefined, <<"gmlc;129;">>),
        avp(277, undefined, <<1:32>>),
        avp(264, undefined, <<"gmlc.example.net">>),
        avp(296, undefined, <<"example.net">>),
        avp(283, undefined, <<"hss.example.net">>)
    ]),
    ?assertMatch({error, #{result_code := 5005}}, necto_diameter_slh_validation:validate(Packet, request)).

valid_msisdn_test() ->
    Packet = packet(true, [
        avp(263, undefined, <<"gmlc;129;">>),
        avp(277, undefined, <<1:32>>),
        avp(264, undefined, <<"gmlc.example.net">>),
        avp(296, undefined, <<"example.net">>),
        avp(283, undefined, <<"hss.example.net">>),
        avp(701, 10415, <<16#91, 16#19, 16#21>>)
    ]),
    ?assertEqual(ok, necto_diameter_slh_validation:validate(Packet, request)).

valid_mme_ria_test() ->
    Serving = avp(2401, 10415, [
        avp(2402, 10415, <<"mme.example.net">>),
        avp(2408, 10415, <<"example.net">>)
    ]),
    Packet = packet(false, [
        avp(263, undefined, <<"gmlc;129;">>),
        avp(277, undefined, <<1:32>>),
        avp(264, undefined, <<"hss.example.net">>),
        avp(296, undefined, <<"example.net">>),
        avp(268, undefined, <<2001:32>>),
        Serving
    ]),
    ?assertEqual(ok, necto_diameter_slh_validation:validate(Packet, answer)).

missing_mme_ria_test() ->
    Packet = packet(false, [
        avp(263, undefined, <<"gmlc;129;">>),
        avp(277, undefined, <<1:32>>),
        avp(264, undefined, <<"hss.example.net">>),
        avp(296, undefined, <<"example.net">>),
        avp(268, undefined, <<2001:32>>)
    ]),
    ?assertMatch({error, #{result_code := 5005}}, necto_diameter_slh_validation:validate(Packet, answer)).

duplicate_subscriber_test() ->
    Packet = packet(true, [
        avp(263, undefined, <<"gmlc;129;">>),
        avp(277, undefined, <<1:32>>),
        avp(264, undefined, <<"gmlc.example.net">>),
        avp(296, undefined, <<"example.net">>),
        avp(283, undefined, <<"hss.example.net">>),
        avp(1, undefined, <<"001010123456789">>),
        avp(1, undefined, <<"001010987654321">>)
    ]),
    ?assertMatch({error, #{result_code := 5009}}, necto_diameter_slh_validation:validate(Packet, request)).

unsupported_mandatory_avp_test() ->
    Packet = (packet(true, []))#diameter_packet{errors = [{5001, #diameter_avp{code = 99999}}]},
    ?assertMatch({error, #{result_code := 5001}}, necto_diameter_slh_validation:validate(Packet, request)).

wrong_command_header_test() ->
    Packet = (packet(true, []))#diameter_packet{
        header = #diameter_header{
            version = 1,
            application_id = 16777291,
            cmd_code = 8388000,
            is_request = true,
            is_proxiable = true
        }
    },
    ?assertMatch({error, #{result_code := 3008}}, necto_diameter_slh_validation:validate(Packet, request)).

malformed_packet_test() ->
    Packet = (packet(true, []))#diameter_packet{bin = <<1, 2, 3>>},
    ?assertMatch({error, #{result_code := 5004}}, necto_diameter_slh_validation:validate(Packet, request)).

duplicate_result_code_test() ->
    Packet = packet(false, [
        avp(263, undefined, <<"gmlc;129;">>),
        avp(277, undefined, <<1:32>>),
        avp(264, undefined, <<"hss.example.net">>),
        avp(296, undefined, <<"example.net">>),
        avp(268, undefined, <<2001:32>>),
        avp(268, undefined, <<2001:32>>)
    ]),
    ?assertMatch({error, #{result_code := 5009}}, necto_diameter_slh_validation:validate(Packet, answer)).

packet(IsRequest, Avps) ->
    #diameter_packet{
        header = #diameter_header{
            version = 1,
            application_id = 16777291,
            cmd_code = 8388622,
            is_request = IsRequest,
            is_proxiable = true,
            is_error = false,
            hop_by_hop_id = 1,
            end_to_end_id = 2
        },
        avps = Avps,
        errors = []
    }.

avp(Code, Vendor, Data) ->
    #diameter_avp{
        code = Code,
        vendor_id = Vendor,
        name = avp_name(Code),
        type = avp_type(Code),
        is_mandatory = true,
        data = Data
    }.

avp_type(2401) -> 'Grouped';
avp_type(_) -> 'OctetString'.

avp_name(263) -> 'Session-Id';
avp_name(277) -> 'Auth-Session-State';
avp_name(264) -> 'Origin-Host';
avp_name(296) -> 'Origin-Realm';
avp_name(283) -> 'Destination-Realm';
avp_name(1) -> 'User-Name';
avp_name(268) -> 'Result-Code';
avp_name(2401) -> 'Serving-Node';
avp_name(2402) -> 'MME-Name';
avp_name(2408) -> 'MME-Realm';
avp_name(_) -> 'AVP'.

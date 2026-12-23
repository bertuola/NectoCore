-module(opendsc_slh_validation_prop_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

missing_and_duplicate_subscriber_never_validate_test() ->
    lists:foreach(
        fun(Avps) ->
            Packet = packet(true, Avps),
            ?assertMatch({error, _}, necto_diameter_slh_validation:validate(Packet, request))
        end,
        [
            base_avps(),
            base_avps() ++ [avp(1, undefined, <<"001010123456789">>),
                avp(1, undefined, <<"001010987654321">>)],
            base_avps() ++ [avp(701, 10415, <<"001010123456789">>),
                avp(701, 10415, <<"001010987654321">>)]
        ]
    ).

mme_and_non_mme_serving_node_results_test() ->
    MME = packet(false, base_avps() ++ [avp(268, undefined, <<2001:32>>),
        grouped(2401, [avp(2402, 10415, <<"mme.example.net">>)])]),
    ?assertEqual(ok, necto_diameter_slh_validation:validate(MME, answer)),
    SGSN = packet(false, base_avps() ++ [avp(268, undefined, <<2001:32>>),
        grouped(2401, [avp(2409, 10415, <<"sgsn.example.net">>)])]),
    ?assertMatch({error, #{result_code := 5004}}, necto_diameter_slh_validation:validate(SGSN, answer)).

base_avps() ->
    [
        avp(263, undefined, <<"gmlc;slh">>),
        avp(277, undefined, <<1:32>>),
        avp(264, undefined, <<"gmlc.example.net">>),
        avp(296, undefined, <<"example.net">>),
        avp(283, undefined, <<"hss.example.net">>)
    ].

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
    Base = #diameter_avp{
        code = Code,
        vendor_id = Vendor,
        name = avp_name(Code),
        type = avp_type(Code),
        is_mandatory = true,
        data = Data
    },
    case Code of
        268 -> Base#diameter_avp{value = 2001};
        _ -> Base
    end.

grouped(Code, Children) ->
    (avp(Code, 10415, Children))#diameter_avp{type = 'Grouped'}.

avp_name(263) -> 'Session-Id';
avp_name(277) -> 'Auth-Session-State';
avp_name(264) -> 'Origin-Host';
avp_name(296) -> 'Origin-Realm';
avp_name(283) -> 'Destination-Realm';
avp_name(268) -> 'Result-Code';
avp_name(2401) -> 'Serving-Node';
avp_name(2402) -> 'MME-Name';
avp_name(2409) -> 'SGSN-Name';
avp_name(701) -> 'MSISDN';
avp_name(1) -> 'User-Name';
avp_name(_) -> 'AVP'.

avp_type(2401) -> 'Grouped';
avp_type(268) -> 'Unsigned32';
avp_type(_) -> 'OctetString'.

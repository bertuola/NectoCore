-module(opendsc_sh_validation_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

pnr_missing_destination_test() ->
    Packet = #diameter_packet{
        bin = <<1:8, 20:24, 0:8, 309:24, 16777217:32, 1:32, 2:32, 0:32, 0:32>>,
        header = #diameter_header{
            application_id = 16777217,
            cmd_code = 309,
            is_request = true,
            is_error = false
        },
        avps = []
    },
    ?assertMatch({error, _}, opendsc_sh_validation:validate(Packet, request)).

packets_without_wire_bytes_test() ->
    Packet = #diameter_packet{header = #diameter_header{application_id = 16777217}},
    ?assertEqual(
        {error, #{result_code => 5015}},
        opendsc_sh_validation:validate(Packet, request)
    ).

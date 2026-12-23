-module(opendsc_slg_validation_prop_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

every_required_request_avp_is_enforced_test() ->
    lists:foreach(
        fun({Command, Avps, Required}) ->
            lists:foreach(
                fun(Code) ->
                    Mutated = lists:keydelete(Code, #diameter_avp.code, Avps),
                    ?assertMatch(
                        {error, #{result_code := 5005}},
                        necto_diameter_slg_validation:validate(packet(Command, Mutated), request)
                    )
                end,
                Required
            )
        end,
        [
            {8388620, plr_avps(), [263, 277, 264, 296, 293, 283, 2500, 2501, 1241]},
            {8388621, lrr_avps(), [263, 277, 264, 296, 293, 283, 2518]}
        ]
    ).

every_singleton_duplicate_is_rejected_test() ->
    lists:foreach(
        fun({Command, Avps, Singles}) ->
            lists:foreach(
                fun(Code) ->
                    Existing = hd([Avp || #diameter_avp{code = AvpCode} = Avp <- Avps, AvpCode =:= Code]),
                    ?assertMatch(
                        {error, #{result_code := 5009}},
                        necto_diameter_slg_validation:validate(
                            packet(Command, Avps ++ [Existing]), request
                        )
                    )
                end,
                Singles
            )
        end,
        [
            {8388620, plr_avps(), [263, 277, 264, 296, 293, 283, 2500, 2501, 1241]},
            {8388621, lrr_avps(), [263, 277, 264, 296, 293, 283, 2518]}
        ]
    ).

packet(Command, Avps) ->
    #diameter_packet{
        header = #diameter_header{
            version = 1,
            application_id = 16777255,
            cmd_code = Command,
            is_request = true,
            is_proxiable = true,
            is_error = false
        },
        avps = Avps,
        errors = []
    }.

plr_avps() ->
    common_avps() ++ [
        avp(293, undefined, <<"mme.example.net">>),
        avp(283, undefined, <<"example.net">>),
        avp(2500, 10415, <<0:32>>),
        group(2501, 10415, [avp(1238, 10415, <<"synthetic-gmlc">>)]),
        avp(1241, 10415, <<0:32>>)
    ].

lrr_avps() ->
    common_avps() ++ [
        avp(293, undefined, <<"gmlc.example.net">>),
        avp(283, undefined, <<"example.net">>),
        avp(2518, 10415, <<0:32>>)
    ].

common_avps() ->
    [
        avp(263, undefined, <<"slg.example.net;slg;1">>),
        avp(277, undefined, <<1:32>>),
        avp(264, undefined, <<"gmlc.example.net">>),
        avp(296, undefined, <<"example.net">>)
    ].

avp(Code, Vendor, Data) ->
    #diameter_avp{code = Code, vendor_id = Vendor, data = Data}.

group(Code, Vendor, Children) ->
    #diameter_avp{code = Code, vendor_id = Vendor, type = 'Grouped', data = Children}.

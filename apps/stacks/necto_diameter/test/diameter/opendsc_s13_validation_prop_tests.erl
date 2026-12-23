-module(opendsc_s13_validation_prop_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

equipment_status_domain_property_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Valid = valid_success_answer(),
        Property = proper:forall(proper_types:integer(0, 15), fun(Status) ->
            Packet = replace_status(Valid, Status),
            Result = necto_diameter_s13_validation:validate(Packet, answer),
            case Status =< 2 of
                true -> Result =:= ok;
                false ->
                    case Result of
                        {error, #{
                            result_code := 5004,
                            failed_avp := #diameter_avp{
                                code = 1445,
                                vendor_id = 10415,
                                data = <<Status:32>>
                            }
                        }} ->
                            true;
                        _ ->
                            false
                    end
            end
        end),
        ?assert(proper:quickcheck(Property, [{numtests, 64}]))
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

valid_success_answer() ->
    Header = #diameter_header{
        version = 1,
        cmd_code = 324,
        application_id = 16777252,
        is_request = false,
        is_error = false,
        is_proxiable = true
    },
    #diameter_packet{
        header = Header,
        avps = [
            #diameter_avp{code = 263, data = <<"eir.example.net;s13-property">>, is_mandatory = true},
            #diameter_avp{code = 277, data = <<1:32>>, is_mandatory = true},
            #diameter_avp{code = 264, data = <<"eir.example.net">>, is_mandatory = true},
            #diameter_avp{code = 296, data = <<"example.net">>, is_mandatory = true},
            #diameter_avp{
                code = 268,
                data = <<2001:32>>,
                is_mandatory = true
            },
            #diameter_avp{
                code = 1445,
                vendor_id = 10415,
                data = <<0:32>>,
                is_mandatory = true
            }
        ]
    }.

replace_status(#diameter_packet{avps = Avps} = Packet, Status) ->
    Packet#diameter_packet{
        bin = undefined,
        avps = [
            case Avp of
                #diameter_avp{code = 1445, vendor_id = 10415} ->
                    Avp#diameter_avp{data = <<Status:32>>, value = Status};
                _ ->
                    Avp
            end
         || Avp <- Avps
        ]
    }.

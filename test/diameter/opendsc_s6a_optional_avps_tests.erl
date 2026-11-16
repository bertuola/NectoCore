-module(opendsc_s6a_optional_avps_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

release_19_ulr_optional_avps_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        assert_release_19_ulr_optional_avps()
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

area_scope_and_job_type_wire_ids_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Request = opendsc_s6a_peer:request(316, 223, 323, false),
        Avps = [
            case Avp of
                #diameter_avp{code = 9999} ->
                    Avp#diameter_avp{is_mandatory = false};
                _ ->
                    Avp
            end
         || Avp <- Request#diameter_packet.avps
        ],
        AreaScope = #diameter_avp{
            code = 1624,
            vendor_id = 10415,
            data = <<>>,
            is_mandatory = false
        },
        JobType = #diameter_avp{
            code = 1623,
            vendor_id = 10415,
            data = <<12:32>>,
            is_mandatory = false
        },
        Wire = opendsc_s6a_peer:encode(Request#diameter_packet{
            avps = Avps ++ [AreaScope, JobType]
        }),
        #diameter_packet{errors = [], avps = DecodedAvps} = opendsc_s6a_peer:decode(Wire),
        ?assertMatch(
            [#diameter_avp{
                code = 1624,
                vendor_id = 10415,
                is_mandatory = false,
                name = 'Area-Scope',
                type = 'Grouped'
            }],
            opendsc_s6a_peer:values(1624, #diameter_packet{avps = DecodedAvps})
        ),
        ?assertMatch(
            [#diameter_avp{
                code = 1623,
                vendor_id = 10415,
                is_mandatory = false,
                name = 'Job-Type',
                value = 12,
                type = 'Enumerated'
            }],
            opendsc_s6a_peer:values(1623, #diameter_packet{avps = DecodedAvps})
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

authorized_discovery_range_vendor_avp_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Request = opendsc_s6a_peer:request(316, 223, 323, false),
        Avps = [
            case Avp of
                #diameter_avp{code = 9999} ->
                    Avp#diameter_avp{is_mandatory = false};
                _ ->
                    Avp
            end
         || Avp <- Request#diameter_packet.avps
        ],
        ProSePermission = <<3702:32, 16#C0, 16:24, 10415:32, 1:32>>,
        AuthorizedDiscoveryRange = <<3708:32, 16#C0, 16:24, 10415:32, 3:32>>,
        ProSeAllowedPlmn = <<
            3703:32,
            16#C0,
            28:24,
            10415:32,
            AuthorizedDiscoveryRange/binary
        >>,
        ProSeSubscriptionData = <<ProSePermission/binary, ProSeAllowedPlmn/binary>>,
        ProSeSubscriptionAvp = #diameter_avp{
            code = 3701,
            vendor_id = 10415,
            data = ProSeSubscriptionData,
            is_mandatory = false
        },
        Wire = opendsc_s6a_peer:encode(Request#diameter_packet{
            avps = Avps ++ [ProSeSubscriptionAvp]
        }),
        #diameter_packet{errors = [], avps = DecodedAvps} = opendsc_s6a_peer:decode(Wire),
        ?assertMatch(
            [
                #diameter_avp{
                    code = 3701,
                    vendor_id = 10415,
                    is_mandatory = false,
                    name = 'ProSe-Subscription-Data',
                    value =
                        {'opendsc_s6a_ProSe-Subscription-Data', 1, [
                            {'opendsc_s6a_ProSe-Allowed-PLMN', [], [3], [], []}
                        ], [], []}
                }
            ],
            opendsc_s6a_peer:values(3701, #diameter_packet{avps = DecodedAvps})
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

assert_release_19_ulr_optional_avps() ->
    #diameter_packet{avps = Original} =
        Request =
        opendsc_s6a_peer:request(316, 223, 323, false),
    Avps = [
        case Avp of
            #diameter_avp{code = 9999} ->
                Avp#diameter_avp{is_mandatory = false};
            _ ->
                Avp
        end
     || Avp <- Original
    ],
    Extensions = [
        #diameter_avp{
            code = 1729,
            vendor_id = 10415,
            is_mandatory = false,
            data = <<0:32>>
        },
        #diameter_avp{
            code = 1730,
            vendor_id = 10415,
            is_mandatory = false,
            data = <<0:32>>
        }
    ],
    Wire = opendsc_s6a_peer:encode(Request#diameter_packet{avps = Avps ++ Extensions}),
    #diameter_packet{msg = Message, errors = Errors} = opendsc_s6a_peer:decode(Wire),
    ?assertEqual([], Errors),
    ?assertEqual(1, length(opendsc_s6a:'#get-'('SF-ULR-Timestamp', Message))),
    ?assertEqual([0], opendsc_s6a:'#get-'('SF-Provisional-Indication', Message)).

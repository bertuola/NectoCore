-module(opendsc_topology_hiding_tests).
-include_lib("diameter/include/diameter.hrl").
-include_lib("eunit/include/eunit.hrl").

ordinary_ingress_host_is_preserved_test() ->
    Value = #{
        destination_host => <<"hss.partner.example">>,
        route_record => [
            <<"relay.partner.example">>,
            <<"node.external.partner.example">>
        ]
    },
    ?assertEqual(
        {ok, Value},
        opendsc_topology_hiding:transform_ingress(
            Value, <<"partner-a">>, <<"partner.example">>, test_ring()
        )
    ).

unknown_pseudonym_candidate_fails_closed_test() ->
    with_store(fun() ->
        Pseudonym = <<"k99.aaaaaaaaaaaaaaaaaaaaaaaaaa.other.example">>,
        ?assertMatch(
            {error, _},
            opendsc_topology_hiding:transform_ingress(
                #{destination_host => Pseudonym},
                <<"partner-a">>,
                <<"partner.example">>,
                test_ring()
            )
        ),
        Packet = #diameter_packet{
            avps = [#diameter_avp{code = 282, data = Pseudonym}]
        },
        ?assertMatch(
            {error, _},
            opendsc_topology_hiding:transform_packet_ingress(
                Packet, <<"partner-a">>, <<"partner.example">>, test_ring()
            )
        )
    end).

issued_destination_and_route_record_restore_test() ->
    with_store(fun() ->
        Partner =
            <<"f14-test-",
                (integer_to_binary(
                    erlang:unique_integer([positive])
                ))/binary>>,
        Host = <<"mme.internal.example">>,
        Realm = <<"partner.example">>,
        Ring = test_ring(),
        {ok, Pseudonym} =
            opendsc_pseudonym:issue(Partner, Host, Realm, Ring, 30),
        Packet = #diameter_packet{
            avps = [
                #diameter_avp{code = 293, data = Pseudonym},
                #diameter_avp{code = 282, data = Pseudonym}
            ]
        },
        {ok, #diameter_packet{avps = [Destination, RouteRecord]}} =
            opendsc_topology_hiding:transform_packet_ingress(
                Packet, Partner, Realm, Ring
            ),
        ?assertEqual(Host, Destination#diameter_avp.data),
        ?assertEqual(Host, RouteRecord#diameter_avp.data)
    end).

vendor_id_is_part_of_the_s6a_avp_match_test() ->
    with_store(fun() ->
        Host = <<"mme.internal.example">>,
        Packet = #diameter_packet{
            avps = [
                #diameter_avp{code = 1666, vendor_id = 10415, data = Host},
                #diameter_avp{code = 1666, vendor_id = 99999, data = Host},
                #diameter_avp{code = 264, vendor_id = 99999, data = Host}
            ]
        },
        {ok, #diameter_packet{avps = [S6aAvp, OtherVendorAvp, CollisionAvp]}} =
            opendsc_topology_hiding:transform_packet_egress(
                Packet,
                <<"partner-a">>,
                <<"partner.example">>,
                test_ring(),
                30
            ),
        ?assertNotEqual(Host, S6aAvp#diameter_avp.data),
        ?assertEqual(Host, OtherVendorAvp#diameter_avp.data),
        ?assertEqual(Host, CollisionAvp#diameter_avp.data)
    end).

mip6_home_agent_host_is_transformed_without_changing_other_children_test() ->
    with_store(fun() ->
        Host = <<"mme.internal.example">>,
        Realm = <<"partner.example">>,
        Ring = test_ring(),
        Packet = #diameter_packet{
            avps = [
                #diameter_avp{
                    code = 486,
                    data = [
                        #diameter_avp{
                            code = 348,
                            data = [
                                #diameter_avp{code = 293, data = Host},
                                #diameter_avp{code = 283, data = Realm}
                            ]
                        }
                    ]
                }
            ]
        },
        {ok,
            #diameter_packet{
                avps = [
                    #diameter_avp{
                        data = [
                            #diameter_avp{data = [HiddenHost, UnchangedRealm]}
                        ]
                    }
                ]
            } = HiddenPacket} =
            opendsc_topology_hiding:transform_packet_egress(
                Packet,
                <<"partner-a">>,
                Realm,
                Ring,
                30
            ),
        ?assertNotEqual(Host, HiddenHost#diameter_avp.data),
        ?assertEqual(Realm, UnchangedRealm#diameter_avp.data),
        {ok, #diameter_packet{
            avps = [
                #diameter_avp{
                    data = [
                        #diameter_avp{data = [RestoredHost, PreservedRealm]}
                    ]
                }
            ]
        }} =
            opendsc_topology_hiding:transform_packet_ingress(
                HiddenPacket,
                <<"partner-a">>,
                Realm,
                Ring
            ),
        ?assertEqual(Host, RestoredHost#diameter_avp.data),
        ?assertEqual(Realm, PreservedRealm#diameter_avp.data)
    end).

production_dictionary_host_avp_matrix_test() ->
    with_store(fun() ->
        Host = <<"mme.matrix.internal.example">>,
        Realm = <<"partner.example">>,
        Partner =
            <<"f14-matrix-",
                (integer_to_binary(erlang:unique_integer([positive])))/binary>>,
        Ring = test_ring(),
        assert_production_host_headers(),
        Packet = #diameter_packet{
            avps = [
                #diameter_avp{code = 264, data = undefined, value = binary_to_list(Host)},
                #diameter_avp{code = 293, data = Host},
                #diameter_avp{code = 282, vendor_id = 0, data = Host},
                #diameter_avp{
                    code = 284,
                    data = [#diameter_avp{code = 280, data = Host}]
                },
                #diameter_avp{code = 294, data = Host},
                #diameter_avp{code = 263, data = <<Host/binary, ";session;tail">>},
                #diameter_avp{
                    code = 292,
                    data = <<"aaa://", Host/binary, ":3868;transport=tcp;protocol=diameter">>
                },
                #diameter_avp{code = 1666, vendor_id = 10415, data = Host},
                #diameter_avp{code = 1664, vendor_id = 10415, data = Host},
                #diameter_avp{code = 3125, vendor_id = 10415, data = Host},
                #diameter_avp{
                    code = 1727,
                    vendor_id = 10415,
                    data = <<"aaa://", Host/binary, ";transport=tcp;protocol=diameter">>
                },
                #diameter_avp{
                    code = 279,
                    data = [#diameter_avp{code = 1666, vendor_id = 10415, data = Host}]
                },
                #diameter_avp{
                    code = 486,
                    data = [
                        #diameter_avp{
                            code = 348,
                            data = [
                                #diameter_avp{code = 293, data = Host},
                                #diameter_avp{code = 283, data = Realm}
                            ]
                        }
                    ]
                },
                #diameter_avp{code = 283, data = Realm}
            ]
        },
        {ok, HiddenPacket} = opendsc_topology_hiding:transform_packet_egress(
            Packet, Partner, Realm, Ring, 30
        ),
        assert_no_host_leaks(HiddenPacket, Host),
        ?assertEqual(
            Realm,
            (lists:last(HiddenPacket#diameter_packet.avps))#diameter_avp.data
        ),
        OriginalSessionId = (lists:nth(6, Packet#diameter_packet.avps))#diameter_avp.data,
        HiddenSessionId =
            (lists:nth(6, HiddenPacket#diameter_packet.avps))#diameter_avp.data,
        ?assertEqual(
            <<Host/binary, ";session;tail">>,
            OriginalSessionId
        ),
        [HiddenSessionHost, HiddenSessionSuffix] =
            binary:split(HiddenSessionId, <<";">>),
        ?assertNotEqual(Host, HiddenSessionHost),
        ?assertEqual(<<"session;tail">>, HiddenSessionSuffix)
    end).

binary_group_payload_is_transformed_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        with_store(fun() ->
            Host = <<"mme.binary-group.internal.example">>,
            Realm = <<"partner.example">>,
            {Command, Flags, ApplicationId} = opendsc_s6a_r19:msg_header('ULR'),
            Header = #diameter_header{
                version = 1,
                cmd_code = Command,
                application_id = ApplicationId,
                hop_by_hop_id = 1,
                end_to_end_id = 1,
                is_request = Flags band 128 =/= 0,
                is_proxiable = Flags band 64 =/= 0
            },
            ProxyInfo = binary_group_avp(
                Header,
                284,
                [
                    #diameter_avp{code = 280, data = Host},
                    #diameter_avp{code = 33, data = <<"proxy-state">>}
                ]
            ),
            FailedAvp = binary_group_avp(
                Header,
                279,
                [#diameter_avp{code = 1666, vendor_id = 10415, data = Host}]
            ),
            HomeAgent = binary_group_avp(
                Header,
                348,
                [
                    #diameter_avp{code = 293, data = Host},
                    #diameter_avp{code = 283, data = Realm}
                ]
            ),
            Mip6AgentInfo = binary_group_avp(Header, 486, [HomeAgent]),
            Avps = [
                #diameter_avp{code = 264, data = Host},
                #diameter_avp{code = 293, data = Host},
                #diameter_avp{code = 282, data = Host},
                ProxyInfo,
                #diameter_avp{code = 294, data = Host},
                #diameter_avp{
                    code = 292,
                    data = <<"aaa://", Host/binary, ":3868;transport=tcp;protocol=diameter">>
                },
                #diameter_avp{code = 1666, vendor_id = 10415, data = Host},
                #diameter_avp{code = 1664, vendor_id = 10415, data = Host},
                #diameter_avp{code = 3125, vendor_id = 10415, data = Host},
                #diameter_avp{
                    code = 1727,
                    vendor_id = 10415,
                    data = <<"aaa://", Host/binary, ";transport=tcp;protocol=diameter">>
                },
                FailedAvp,
                Mip6AgentInfo,
                #diameter_avp{
                    data = {diameter_gen_base_rfc6733, 'Route-Record', Host}
                }
            ],
            Packet = #diameter_packet{
                avps = undefined,
                msg = [Header | Avps]
            },
            {ok, #diameter_packet{
                msg = [_ | TransformedAvps]
            }} = opendsc_topology_hiding:transform_packet_egress(
                Packet,
                <<"partner-a">>,
                Realm,
                test_ring(),
                30
            ),
            ?assertEqual(nomatch, host_match(lists:nth(3, TransformedAvps), Host)),
            ?assertEqual(nomatch, host_match(lists:nth(10, TransformedAvps), Host)),
            ?assertNotEqual(
                Mip6AgentInfo#diameter_avp.data,
                (lists:nth(12, TransformedAvps))#diameter_avp.data
            ),
            ?assertEqual(nomatch, host_match(lists:nth(11, TransformedAvps), Host)),
            ?assertEqual(nomatch, host_match(lists:nth(12, TransformedAvps), Host)),
            RealmAvpLength = 8 + byte_size(Realm),
            ?assertNotEqual(
                nomatch,
                binary:match(
                    (lists:nth(12, TransformedAvps))#diameter_avp.data,
                    <<283:32, 0:8, RealmAvpLength:24, Realm/binary>>
                )
            ),
            ?assertEqual(nomatch, host_match(TransformedAvps, Host))
        end)
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

assert_production_host_headers() ->
    Headers = [
        {'Coupled-Node-Diameter-ID', {1666, 128, 10415}},
        {'SGs-MME-Identity', {1664, 128, 10415}},
        {'SCEF-ID', {3125, 128, 10415}},
        {'Trace-Reporting-Consumer-Uri', {1727, 128, 10415}}
    ],
    lists:foreach(
        fun({Name, Header}) ->
            ?assertEqual(Header, opendsc_s6a_r19:avp_header(Name))
        end,
        Headers
    ).

assert_no_host_leaks(#diameter_packet{avps = Avps}, Host) ->
    assert_no_host_leaks(Avps, Host);
assert_no_host_leaks(#diameter_avp{data = Data}, Host) when is_binary(Data) ->
    ?assertEqual(nomatch, binary:match(Data, Host));
assert_no_host_leaks(#diameter_avp{data = Children}, Host) when is_list(Children) ->
    assert_no_host_leaks(Children, Host);
assert_no_host_leaks(Values, Host) when is_list(Values) ->
    lists:foreach(fun(Value) -> assert_no_host_leaks(Value, Host) end, Values);
assert_no_host_leaks(_, _) ->
    ok.

host_match(#diameter_avp{data = Data}, Host) when is_binary(Data) ->
    binary:match(Data, Host);
host_match(#diameter_avp{data = Children}, Host) when is_list(Children) ->
    host_match(Children, Host);
host_match({_Dictionary, _Name, Value}, Host) ->
    host_match(Value, Host);
host_match(Values, Host) when is_list(Values) ->
    lists:foldl(
        fun(Value, nomatch) -> host_match(Value, Host);
            (_, Match) -> Match
        end,
        nomatch,
        Values
    );
host_match(_, _) ->
    nomatch.

binary_group_avp(Header, Code, Children) ->
    #diameter_packet{bin = <<_:20/binary, Data/binary>>} =
        diameter_codec:encode(opendsc_s6a_r19, [Header | Children]),
    #diameter_avp{code = Code, data = Data}.

with_store(Fun) ->
    Path = filename:join(
        "/tmp",
        "opendsc-f14-mappings-" ++
            integer_to_list(erlang:unique_integer([positive])) ++ ".dets"
    ),
    PreviousPath = application:get_env(opendsc, pseudonym_store_file),
    ok = application:set_env(opendsc, pseudonym_store_file, Path),
    StoreState =
        case whereis(opendsc_state_store_ets) of
            undefined ->
                {ok, Pid} = opendsc_state_store_ets:start_link(),
                {started, Pid};
            ExistingPid ->
                {existing, ExistingPid}
        end,
    try
        Fun()
    after
        case PreviousPath of
            {ok, ConfiguredPath} ->
                ok = application:set_env(opendsc, pseudonym_store_file, ConfiguredPath);
            undefined ->
                ok = application:unset_env(opendsc, pseudonym_store_file)
        end,
        case StoreState of
            {started, StorePid} -> gen_server:stop(StorePid);
            {existing, _StorePid} -> ok
        end,
        _ = file:delete(Path)
    end.

test_ring() ->
    KeyId = <<"k1">>,
    #{active_key_id => KeyId, keys => #{KeyId => crypto:strong_rand_bytes(32)}}.

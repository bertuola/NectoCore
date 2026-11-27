-module(opendsc_diameter_cb_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

enabled_topology_policy_fails_closed_without_key_ring_test() ->
    with_key_ring(undefined, fun() ->
        ?assertEqual(
            {error, key_ring_unavailable},
            opendsc_diameter_cb:test_topology_policy(
                #{},
                <<"partner-a">>,
                egress,
                operational_policy(true)
            )
        )
    end).

disabled_topology_policy_does_not_require_key_ring_test() ->
    with_key_ring(undefined, fun() ->
        Packet = #{origin_host => <<"internal.example">>},
        ?assertEqual(
            {ok, Packet},
            opendsc_diameter_cb:test_topology_policy(
                Packet,
                <<"partner-a">>,
                egress,
                operational_policy(false)
            )
        )
    end).

unresolvable_correlated_answer_maps_to_3002_test() ->
    ?assertEqual(
        3002,
        opendsc_diameter_cb:test_forward_failure_code(unresolvable_pseudonym)
    ).

overload_exhaustion_uses_retry_prospects_test() ->
    Fields = #{application_id => 16777251},
    Peer = #{
        fields => Fields,
        doic_abated => [peer],
        doic_target_host => undefined,
        doic_transaction => #{upstream => #{doic => true, peer_report => true}}
    },
    ?assertEqual(
        {{error, overload_too_busy}, Fields},
        opendsc_diameter_cb:test_empty_attempt(Peer)
    ),
    ?assertEqual(
        {{error, overload_unable_to_comply}, Fields},
        opendsc_diameter_cb:test_empty_attempt(Peer#{doic_abated => [realm]})
    ),
    ?assertEqual(
        {{error, overload_unable_to_comply}, Fields},
        opendsc_diameter_cb:test_empty_attempt(Peer#{doic_target_host => <<"host.example">>})
    ),
    ?assertEqual(
        {{error, overload_unable_to_comply}, Fields},
        opendsc_diameter_cb:test_empty_attempt(
            Peer#{doic_transaction => #{upstream => #{doic => false, peer_report => false}}}
        )
    ),
    ?assertEqual(
        {{error, overload_unable_to_comply}, Fields},
        opendsc_diameter_cb:test_empty_attempt(Peer#{doic_transaction => #{upstream => undefined}})
    ),
    ?assertEqual(3004, opendsc_diameter_cb:test_forward_failure_code(overload_too_busy)),
    ?assertEqual(5012, opendsc_diameter_cb:test_forward_failure_code(overload_unable_to_comply)).

uncertain_overload_update_preserves_application_answer_test() ->
    ?assertEqual(undefined, whereis(opendsc_registry)),
    ?assertEqual(undefined, whereis(opendsc_config)),
    ?assertEqual(undefined, persistent_term:get({opendsc, config}, undefined)),
    Config = spawn(fun() ->
        receive
            stop -> ok
        end
    end),
    Registry = spawn(fun uncertain_registry/0),
    ConfigMonitor = monitor(process, Config),
    RegistryMonitor = monitor(process, Registry),
    true = register(opendsc_config, Config),
    true = register(opendsc_registry, Registry),
    persistent_term:put({opendsc, config}, #{operational => #{}}),
    try
        Avp = fun(Code, Data) -> #diameter_avp{code = Code, data = Data} end,
        Peer = <<"peer.example">>,
        Answer = #diameter_packet{
            header = #diameter_header{application_id = 1, is_request = false},
            avps = [
                Avp(268, <<2001:32>>),
                [Avp(621, <<>>), Avp(622, <<17:64>>), Avp(648, <<1:64>>), Avp(649, Peer)],
                [
                    Avp(623, <<>>),
                    Avp(624, <<1:64>>),
                    Avp(626, <<2:32>>),
                    Avp(627, <<25:32>>),
                    Avp(649, Peer)
                ]
            ],
            errors = []
        },
        Owner = self(),
        Context = #{
            selected => {Owner, <<"peer">>},
            fields => #{application_id => 1},
            doic_transaction => #{
                upstream => #{doic => false, peer_report => false},
                local_identity => <<"agent.example">>
            }
        },
        Caps = #diameter_caps{origin_host = {<<"agent.example">>, Peer}},
        Header = Answer#diameter_packet.header,
        ?assertEqual(
            {error, invalid_answer},
            opendsc_diameter_cb:test_validate_doic_answer(
                opendsc_diameter_cb:handle_answer(
                    Answer#diameter_packet{header = Header#diameter_header{is_request = true}},
                    undefined,
                    undefined,
                    {Owner, Caps},
                    Context
                ),
                Context,
                undefined
            )
        ),
        #diameter_packet{avps = Returned} = opendsc_diameter_cb:test_validate_doic_answer(
            opendsc_diameter_cb:handle_answer(
                Answer, undefined, undefined, {Owner, Caps}, Context
            ),
            Context,
            undefined
        ),
        ?assertMatch([#diameter_avp{code = 268, data = <<2001:32>>}], Returned)
    after
        exit(Registry, kill),
        exit(Config, kill),
        receive
            {'DOWN', RegistryMonitor, process, Registry, _} -> ok
        end,
        receive
            {'DOWN', ConfigMonitor, process, Config, _} -> ok
        end,
        _ = persistent_term:erase({opendsc, config})
    end.

uncertain_registry() ->
    receive
        {'$gen_call', From, {routing_context, _}} ->
            gen_server:reply(From, #{peer_id => <<"peer">>}),
            uncertain_registry();
        {'$gen_call', _, {doic_apply, _, _, _, _, _}} ->
            exit(simulated_failure)
    end.

operational_policy(Enabled) ->
    #{
        topology_hiding => #{
            retention_days => 30,
            partners => #{
                <<"partner-a">> => #{
                    partner_facing_realm => <<"partner.example">>,
                    applications => #{
                        16777251 => #{egress => Enabled}
                    }
                }
            }
        }
    }.

with_key_ring(Ring, Fun) ->
    Key = {opendsc, pseudonym_key_ring},
    Previous = persistent_term:get(Key, undefined),
    case Ring of
        undefined -> persistent_term:erase(Key);
        _ -> persistent_term:put(Key, Ring)
    end,
    try
        Fun()
    after
        case Previous of
            undefined -> persistent_term:erase(Key);
            _ -> persistent_term:put(Key, Previous)
        end
    end.

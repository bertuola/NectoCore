-module(opendsc_config_tests).
-include_lib("eunit/include/eunit.hrl").
-export([with_runtime_manager/2]).

bootstrap_test() ->
    {ok, C} = opendsc_config:bootstrap(base()),
    ?assertNot(maps:is_key(listen_port, C)),
    ?assertEqual(30000, maps:get(tc_ms, C)),
    ?assertEqual(10415, maps:get(vendor_id, C)),
    ?assertNot(maps:is_key(listen_address, C)),
    lists:foreach(
        fun({K, V}) ->
            ?assertMatch(
                {error, #{event := <<"config.bootstrap_invalid">>}},
                opendsc_config:bootstrap((base())#{K => V})
            )
        end,
        [
            {listen_port, 0},
            {vendor_id, -1},
            {tc_ms, 0},
            {tw_ms, 5999},
            {capx_timeout_ms, false},
            {dpa_timeout_ms, 0},
            {listen_address, <<"localhost">>},
            {origin_host, <<>>},
            {origin_realm, 123},
            {origin_host, <<"node.example.net\n">>},
            {diameter_file, <<>>}
        ]
    ).

topology_policy_activation_requires_a_provider_and_loaded_key_ring_test() ->
    Key = {opendsc, pseudonym_key_ring},
    Previous = persistent_term:get(Key, undefined),
    Disabled = #{
        topology_hiding => #{
            partners => #{
                <<"partner-a">> => #{
                    applications => #{16777251 => #{ingress => false, egress => false}}
                }
            }
        }
    },
    Enabled = #{
        topology_hiding => #{
            partners => #{
                <<"partner-a">> => #{
                    applications => #{16777251 => #{ingress => true, egress => false}}
                }
            }
        }
    },
    try
        persistent_term:erase(Key),
        ?assertEqual(ok, opendsc_config:test_topology_keyring_readiness(Disabled)),
        ?assertEqual(
            {error, key_ring_unavailable},
            opendsc_config:test_topology_keyring_readiness(Enabled)
        ),
        persistent_term:put(Key, #{
            active_key_id => <<"k1">>,
            keys => #{<<"k1">> => crypto:strong_rand_bytes(32)}
        }),
        Expected =
            case code:ensure_loaded(opendsc_pseudonym_keys) of
                {module, opendsc_pseudonym_keys} -> ok;
                {error, _} -> {error, key_ring_unavailable}
            end,
        ?assertEqual(Expected, opendsc_config:test_topology_keyring_readiness(Enabled)),
        Scoped = put_in_topology_commands(Enabled, [316]),
        ?assertEqual(
            {error, command_scope_unavailable},
            opendsc_config:test_topology_keyring_readiness(Scoped)
        ),
        ?assertEqual(
            {error, command_scope_unavailable},
            opendsc_config:test_topology_keyring_readiness(
                put_in_topology_commands(Enabled, [])
            )
        )
    after
        case Previous of
            undefined -> persistent_term:erase(Key);
            Ring -> persistent_term:put(Key, Ring)
        end
    end.

put_in_topology_commands(Operational, Commands) ->
    #{topology_hiding := Topology = #{partners := Partners}} = Operational,
    Partner = maps:get(<<"partner-a">>, Partners),
    Applications = maps:get(applications, Partner),
    Policy = maps:get(16777251, Applications),
    Operational#{
        topology_hiding := Topology#{
            partners := Partners#{
                <<"partner-a">> := Partner#{
                    applications := Applications#{
                        16777251 := Policy#{commands => Commands}
                    }
                }
            }
        }
    }.

topology_scoped_activation_cannot_bypass_runtime_guard_on_startup_test() ->
    {ok, Bootstrap} = opendsc_config:bootstrap(base()),
    Raw = (runtime_document([]))#{
        <<"topology_hiding">> => #{
            <<"partners">> => #{
                <<"out">> => #{
                    <<"partner_facing_realm">> => <<"partner.example">>,
                    <<"max_host_retention_days">> => 7,
                    <<"applications">> => #{
                        <<"s6a">> => #{
                            <<"egress">> => true, <<"commands">> => [<<"ULR">>]
                        }
                    }
                }
            }
        }
    },
    {ok, Operational, _} = opendsc_config:decode_operational(
        Raw,
        Bootstrap#{primary_identity => maps:get(origin_host, Bootstrap)}
    ),
    ?assertMatch(
        {error, #{reason := command_scope_unavailable}},
        opendsc_config:prepare_snapshot(2, Operational, Bootstrap, undefined)
    ).

alarm_bootstrap_test() ->
    {ok, C} = opendsc_config:bootstrap(base()),
    ?assertEqual(60000, maps:get(alarm_startup_grace_ms, C)),
    ?assertEqual(30000, maps:get(alarm_raise_debounce_ms, C)),
    ?assertEqual(30000, maps:get(alarm_clear_debounce_ms, C)),
    ?assertEqual(300000, maps:get(alarm_duplicate_quiet_ms, C)),
    ?assertEqual(1000, maps:get(alarm_history_limit, C)),
    ?assertEqual(100000, maps:get(alarm_history_disk_limit, C)),
    ?assertEqual(0.60, maps:get(alarm_memory_clear_threshold, C)),
    ?assertEqual(0.70, maps:get(alarm_disk_clear_threshold, C)),
    lists:foreach(
        fun({Key, Invalid}) ->
            ?assertMatch(
                {error, #{event := <<"config.bootstrap_invalid">>}},
                opendsc_config:bootstrap((base())#{Key => Invalid})
            )
        end,
        [
            {alarm_startup_grace_ms, -1},
            {alarm_raise_debounce_ms, 86400001},
            {alarm_clear_debounce_ms, false},
            {alarm_duplicate_quiet_ms, 0},
            {alarm_history_limit, 100001},
            {alarm_history_disk_limit, 0},
            {alarm_history_disk_limit, 1000001},
            {alarm_history_disk_limit, false},
            {alarm_history_disk_limit, 999},
            {alarm_memory_clear_threshold, 0.80},
            {alarm_disk_clear_threshold, -0.01}
        ]
    ).

alarm_history_path_preserved_test() ->
    Path = <<"/var/lib/opendsc/alarm-history.bin">>,
    ?assertMatch(
        {ok, #{alarm_history_path := Path}},
        opendsc_config:bootstrap((base())#{alarm_history_path => Path})
    ).

alarm_history_disk_limit_test() ->
    ?assertMatch(
        {ok, #{alarm_history_limit := 1, alarm_history_disk_limit := 1}},
        opendsc_config:bootstrap((base())#{alarm_history_limit => 1, alarm_history_disk_limit => 1})
    ),
    ?assertMatch(
        {ok, #{alarm_history_disk_limit := 1000000}},
        opendsc_config:bootstrap((base())#{alarm_history_disk_limit => 1000000})
    ),
    ?assertMatch(
        {error, #{event := <<"config.bootstrap_invalid">>, setting := alarm_history_disk_limit}},
        opendsc_config:bootstrap(
            (base())#{alarm_history_limit => 10000, alarm_history_disk_limit => 9999}
        )
    ).

alarm_threshold_override_test() ->
    Previous = application:get_env(os_mon, system_memory_high_watermark),
    try
        ok = application:set_env(os_mon, system_memory_high_watermark, 0.55),
        ?assertMatch(
            {error, #{
                event := <<"config.bootstrap_invalid">>, setting := alarm_memory_clear_threshold
            }},
            opendsc_config:bootstrap(base())
        ),
        ?assertMatch(
            {ok, _},
            opendsc_config:bootstrap((base())#{alarm_memory_clear_threshold => 0.50})
        )
    after
        case Previous of
            {ok, Value} -> application:set_env(os_mon, system_memory_high_watermark, Value);
            undefined -> application:unset_env(os_mon, system_memory_high_watermark)
        end
    end.

disk_threshold_rounding_test() ->
    Previous = application:get_env(os_mon, disk_almost_full_threshold),
    try
        ok = application:set_env(os_mon, disk_almost_full_threshold, 0.804),
        ?assertMatch(
            {error, #{
                event := <<"config.bootstrap_invalid">>, setting := alarm_disk_clear_threshold
            }},
            opendsc_config:bootstrap((base())#{alarm_disk_clear_threshold => 0.803})
        )
    after
        case Previous of
            {ok, Value} -> application:set_env(os_mon, disk_almost_full_threshold, Value);
            undefined -> application:unset_env(os_mon, disk_almost_full_threshold)
        end
    end.

peer_validation_test() ->
    Good = peer(),
    Invalid = [
        maps:remove(<<"id">>, Good),
        Good#{<<"extra">> => true},
        Good#{<<"direction">> => <<"both">>},
        Good#{<<"port">> => 3868},
        maps:remove(<<"local_address">>, Good),
        Good#{<<"local_address">> => <<"::1">>},
        Good#{<<"address">> => <<"hostname">>},
        Good#{<<"id">> => 1}
    ],
    reject_peers(Invalid).

duplicates_test() ->
    P = peer(),
    Entries = [
        P#{<<"direction">> => <<"bad">>},
        P,
        P#{<<"diameter_host">> => <<"other.example.net">>},
        P#{<<"id">> => <<"other">>, <<"diameter_host">> => <<"IN.EXAMPLE.NET">>},
        P#{<<"id">> => <<"shared">>, <<"diameter_host">> => <<"shared.example.net">>}
    ],
    ?assertMatch(
        {error, _},
        decode(json:encode(#{<<"schema_version">> => 1, <<"peers">> => Entries}))
    ),
    lists:foreach(
        fun(Duplicate) ->
            ?assertMatch(
                {error, _},
                decode(
                    json:encode(#{<<"schema_version">> => 1, <<"peers">> => [P, Duplicate]})
                )
            )
        end,
        [
            P#{<<"diameter_host">> => <<"other.example.net">>},
            P#{<<"id">> => <<"other">>, <<"diameter_host">> => <<"IN.EXAMPLE.NET">>}
        ]
    ).

outbound_test() ->
    P = (peer())#{
        <<"direction">> => <<"outbound">>,
        <<"port">> => 3869,
        <<"address">> => <<"::1">>,
        <<"local_address">> => <<"0:0:0:0:0:0:0:1">>
    },
    {ok, [C], []} = decode(json:encode(#{<<"schema_version">> => 1, <<"peers">> => [P]})),
    ?assertEqual(maps:get(address, C), maps:get(local_address, C)),
    lists:foreach(
        fun(Bad) ->
            ?assertMatch(
                {error, _},
                decode(json:encode(#{<<"schema_version">> => 1, <<"peers">> => [Bad]}))
            )
        end,
        [
            maps:remove(<<"port">>, P),
            P#{<<"port">> => 65536},
            P#{<<"local_address">> => <<"127.0.0.1">>}
        ]
    ).

file_policy_test() ->
    lists:foreach(
        fun(Bin) ->
            ?assertMatch(
                {error, #{event := <<"config.diameter_file_invalid">>}},
                decode(Bin)
            )
        end,
        [<<"{">>, <<"[]">>, <<"{}">>, <<"{\"peers\":false}">>]
    ),
    ?assertMatch({error, _}, decode(<<"{\"peers\":[],\"extra\":true}">>)),
    Missing = filename:join([test_dir(), "missing.json"]),
    ?assertMatch(
        {error, _},
        opendsc_config:read_peers(Missing)
    ),
    ?assertMatch(
        {error, #{event := <<"config.diameter_file_read_failed">>}},
        opendsc_config:read_peers(test_dir())
    ).

operational_route_contract_test() ->
    Peer = peer(),
    PeerOnly = #{<<"schema_version">> => 1, <<"peers">> => [Peer]},
    {ok, #{peers := [_], routes := []}, []} =
        decode_operational(json:encode(PeerOnly)),
    {ok, #{peers := [_], routes := []}, []} =
        decode_operational(json:encode(PeerOnly#{<<"routes">> => []})),
    Routes = [
        #{<<"realm">> => <<"home.example.net">>, <<"peer_id">> => <<"in">>},
        #{<<"realm">> => <<"HOME.EXAMPLE.NET">>, <<"peer_id">> => <<"in">>},
        #{<<"realm">> => <<"other.example.net">>, <<"peer_id">> => <<"missing">>},
        #{<<"realm">> => <<"invalid realm">>, <<"peer_id">> => <<"in">>},
        #{<<"realm">> => <<"empty.example.net">>, <<"peer_id">> => <<>>},
        #{<<"realm">> => <<"missing-peer.example.net">>},
        #{
            <<"realm">> => <<"extra.example.net">>,
            <<"peer_id">> => <<"in">>,
            <<"secret-route-field">> => <<"synthetic-route-secret">>
        }
    ],
    ?assertMatch(
        {error, _},
        decode_operational(json:encode(PeerOnly#{<<"routes">> => Routes}))
    ),
    ?assertMatch(
        {error, _},
        decode_operational(
            json:encode(PeerOnly#{<<"routes">> => lists:sublist(Routes, 2)})
        )
    ),
    reject_routes(lists:nthtail(2, Routes), PeerOnly),
    {error, Diagnostic} = decode_operational(
        json:encode(PeerOnly#{<<"routes">> => [lists:last(Routes)]})
    ),
    ?assertEqual(nomatch, binary:match(term_to_binary(Diagnostic), <<"synthetic-route-secret">>)),
    ?assertMatch(
        {error, #{event := <<"config.diameter_file_invalid">>}},
        decode_operational(json:encode(PeerOnly#{<<"routes">> => null}))
    ),
    Missing = filename:join(
        test_dir(),
        "missing-operational-" ++
            integer_to_list(erlang:unique_integer([positive])) ++ ".json"
    ),
    ?assertMatch(
        {error, _},
        opendsc_config:read_operational(Missing)
    ).

routing_model_configuration_test() ->
    Peer = peer(),
    Backup = Peer#{
        <<"id">> => <<"backup">>,
        <<"diameter_host">> => <<"backup.example.net">>,
        <<"local_port">> => 3869
    },
    Config = #{
        <<"schema_version">> => 1,
        <<"peers">> => [Peer, Backup],
        <<"routes">> => [
            #{
                <<"realm">> => <<"home.example.net">>,
                <<"application_id">> => 16777251,
                <<"action">> => <<"relay">>,
                <<"peers">> => [
                    #{<<"peer_id">> => <<"in">>, <<"priority">> => 10, <<"weight">> => 3},
                    #{<<"peer_id">> => <<"backup">>, <<"priority">> => 10, <<"weight">> => 1}
                ]
            },
            #{<<"realm">> => <<"HOME.EXAMPLE.NET">>, <<"peer_id">> => <<"in">>}
        ],
        <<"default_route">> => #{
            <<"action">> => <<"relay">>,
            <<"peers">> => [#{<<"peer_id">> => <<"backup">>}]
        }
    },
    {ok, #{routes := [Specific, Wildcard], default_route := Default}, []} =
        decode_operational(json:encode(Config)),
    ?assertEqual(16777251, maps:get(application_id, Specific)),
    ?assertEqual(
        [
            #{peer_id => <<"in">>, priority => 10, weight => 3},
            #{peer_id => <<"backup">>, priority => 10, weight => 1}
        ],
        maps:get(peers, Specific)
    ),
    ?assertEqual(any, maps:get(application_id, Wildcard)),
    ?assertEqual(
        [#{peer_id => <<"in">>, priority => 1, weight => 1}],
        maps:get(peers, Wildcard)
    ),
    ?assertEqual(1000, maps:get(timeout_ms, Specific)),
    ?assertEqual(#{on_timeout => false, result_codes => []}, maps:get(failover, Specific)),
    ?assertEqual(1000, maps:get(timeout_ms, Default)),
    ?assertEqual(#{on_timeout => false, result_codes => []}, maps:get(failover, Default)),
    ?assertEqual(
        [#{peer_id => <<"backup">>, priority => 1, weight => 1}],
        maps:get(peers, Default)
    ),
    Invalid = Config#{
        <<"routes">> => [
            #{
                <<"realm">> => <<"invalid-app.example.net">>,
                <<"application_id">> => 16#100000000,
                <<"peers">> => [#{<<"peer_id">> => <<"in">>}]
            }
        ],
        <<"default_route">> => #{<<"peers">> => []}
    },
    ?assertMatch({error, _}, decode_operational(json:encode(Invalid))),
    ?assertMatch(
        {error, _},
        decode_operational(
            json:encode(Config#{<<"routes">> => maps:get(<<"routes">>, Invalid)})
        )
    ),
    ?assertMatch(
        {error, _},
        decode_operational(
            json:encode(Config#{<<"default_route">> => #{<<"peers">> => []}})
        )
    ).

route_policy_validation_test() ->
    Peer = peer(),
    PeerList = [#{<<"peer_id">> => <<"in">>}],
    Base = #{<<"schema_version">> => 1, <<"peers">> => [Peer]},
    GoodRoute = #{
        <<"realm">> => <<"home.example.net">>,
        <<"application_id">> => 4,
        <<"peers">> => PeerList,
        <<"timeout_ms">> => 250,
        <<"failover">> => #{
            <<"on_timeout">> => true,
            <<"result_codes">> => [3001, 4000, 5999]
        }
    },
    {ok, #{routes := [Route]}, []} =
        decode_operational(json:encode(Base#{<<"routes">> => [GoodRoute]})),
    ?assertEqual(250, maps:get(timeout_ms, Route)),
    ?assertEqual(
        #{on_timeout => true, result_codes => [3001, 4000, 5999]},
        maps:get(failover, Route)
    ),
    Invalid = [
        GoodRoute#{<<"timeout_ms">> => 99},
        GoodRoute#{<<"timeout_ms">> => 5001},
        GoodRoute#{<<"failover">> => #{<<"on_timeout">> => 1}},
        GoodRoute#{<<"failover">> => #{<<"result_codes">> => [2999]}},
        GoodRoute#{<<"failover">> => #{<<"result_codes">> => [6000]}},
        GoodRoute#{<<"failover">> => #{<<"result_codes">> => [3000, 3000]}},
        GoodRoute#{<<"peers">> => lists:duplicate(5, hd(PeerList))},
        GoodRoute#{<<"peers">> => [hd(PeerList), hd(PeerList)]}
    ],
    reject_routes(Invalid, Base).

route_match_validation_test() ->
    Peer = peer(),
    Base = #{<<"schema_version">> => 1, <<"peers">> => [Peer]},
    Prefix = #{
        <<"realm">> => <<"home.example.net">>,
        <<"application_id">> => 4,
        <<"peer_id">> => <<"in">>
    },
    Expr = #{
        <<"all">> => [
            #{
                <<"path">> => [<<"Grouped-AVP">>, #{<<"vendor_id">> => 10415, <<"code">> => 42}],
                <<"operator">> => <<"equals">>,
                <<"value">> => 1
            },
            #{
                <<"any">> => [
                    #{<<"path">> => [<<"Session-Id">>], <<"operator">> => <<"exists">>},
                    #{
                        <<"path">> => [#{<<"vendor_id">> => 0, <<"code">> => 263}],
                        <<"operator">> => <<"regex">>,
                        <<"value">> => <<"^abc">>,
                        <<"ignore_case">> => true
                    }
                ]
            }
        ]
    },
    {ok, #{routes := [Route]}, []} = decode_operational(
        json:encode(Base#{<<"routes">> => [Prefix#{<<"match">> => Expr}]})
    ),
    Match = maps:get(match, Route),
    ?assertMatch(
        #{all := [#{path := [<<"Grouped-AVP">>, #{vendor_id := 10415, code := 42}]}, _]},
        Match
    ),
    Invalid = [
        {Prefix, #{<<"path">> => [<<"A">>], <<"operator">> => <<"equals">>}},
        {Prefix, #{<<"not">> => #{}}},
        {Prefix, #{<<"all">> => []}},
        {Prefix, #{<<"path">> => [], <<"operator">> => <<"exists">>}},
        {Prefix, #{<<"path">> => lists:duplicate(9, <<"A">>), <<"operator">> => <<"exists">>}},
        {Prefix, #{<<"path">> => [<<"A">>], <<"operator">> => <<"in">>, <<"value">> => []}},
        {Prefix, #{<<"path">> => [<<"A">>], <<"operator">> => <<"range">>, <<"value">> => [3, 2]}},
        {Prefix, #{<<"path">> => [<<"A">>], <<"operator">> => <<"regex">>, <<"value">> => <<"(">>}},
        {Prefix, #{
            <<"path">> => [<<"A">>],
            <<"operator">> => <<"regex">>,
            <<"value">> => binary:copy(<<"a">>, 257)
        }},
        {maps:remove(<<"application_id">>, Prefix), #{
            <<"path">> => [<<"A">>], <<"operator">> => <<"exists">>
        }}
    ],
    BadRoutes = [R#{<<"match">> => M} || {R, M} <- Invalid],
    reject_routes(BadRoutes, Base),
    Leaf = #{<<"path">> => [<<"A">>], <<"operator">> => <<"exists">>},
    Depth8 = lists:foldl(fun(_, E) -> #{<<"all">> => [E]} end, Leaf, lists:seq(1, 7)),
    Depth9 = #{<<"all">> => [Depth8]},
    Nodes32 = #{<<"all">> => lists:duplicate(31, Leaf)},
    Nodes33 = #{<<"all">> => lists:duplicate(32, Leaf)},
    {ok, #{routes := [_]}, []} =
        decode_operational(
            json:encode(Base#{<<"routes">> => [Prefix#{<<"match">> => Depth8}]})
        ),
    ?assertMatch(
        {error, _},
        decode_operational(
            json:encode(Base#{<<"routes">> => [Prefix#{<<"match">> => Depth9}]})
        )
    ),
    {ok, #{routes := [_]}, []} =
        decode_operational(
            json:encode(Base#{<<"routes">> => [Prefix#{<<"match">> => Nodes32}]})
        ),
    ?assertMatch(
        {error, _},
        decode_operational(
            json:encode(Base#{<<"routes">> => [Prefix#{<<"match">> => Nodes33}]})
        )
    ).

default_route_uncapped_pool_test() ->
    Peers = [
        (peer())#{
            <<"id">> => <<"p", (integer_to_binary(N))/binary>>,
            <<"diameter_host">> => <<"p", (integer_to_binary(N))/binary, ".example.net">>,
            <<"local_port">> => 3868 + N
        }
     || N <- lists:seq(1, 5)
    ],
    Candidates = [
        #{<<"peer_id">> => <<"p", (integer_to_binary(N))/binary>>}
     || N <- lists:seq(1, 5)
    ],
    {ok, #{default_route := #{peers := Normalized}}, []} = decode_operational(
        json:encode(#{
            <<"schema_version">> => 1,
            <<"peers">> => Peers,
            <<"default_route">> => #{<<"peers">> => Candidates}
        })
    ),
    ?assertEqual(5, length(Normalized)).

route_match_operator_syntax_test() ->
    Peer = peer(),
    Match = #{
        <<"all">> => [
            #{<<"path">> => [<<"A">>], <<"operator">> => <<"equals">>, <<"value">> => 1},
            #{<<"path">> => [<<"B">>], <<"operator">> => <<"in">>, <<"value">> => [1, 2]},
            #{
                <<"path">> => [<<"C">>],
                <<"operator">> => <<"range">>,
                <<"value">> => #{<<"min">> => 1, <<"max">> => 5}
            },
            #{<<"path">> => [<<"D">>], <<"operator">> => <<"prefix">>, <<"value">> => <<"ab">>},
            #{<<"path">> => [<<"E">>], <<"operator">> => <<"suffix">>, <<"value">> => <<"yz">>},
            #{<<"path">> => [<<"F">>], <<"operator">> => <<"regex">>, <<"value">> => <<".+">>},
            #{<<"path">> => [<<"G">>], <<"operator">> => <<"exists">>},
            #{<<"path">> => [<<"H">>], <<"operator">> => <<"absent">>}
        ]
    },
    Route = #{
        <<"realm">> => <<"home.example.net">>,
        <<"application_id">> => 4,
        <<"peer_id">> => <<"in">>,
        <<"match">> => Match
    },
    {ok, #{routes := [#{match := #{all := Children}}]}, []} =
        decode_operational(
            json:encode(
                #{<<"schema_version">> => 1, <<"peers">> => [Peer], <<"routes">> => [Route]}
            )
        ),
    ?assertEqual(8, length(Children)),
    ?assertMatch([#{operator := equals, value := 1} | _], Children).

route_match_ordering_test() ->
    Peer = peer(),
    Base = #{<<"schema_version">> => 1, <<"peers">> => [Peer]},
    Route = #{
        <<"realm">> => <<"home.example.net">>,
        <<"application_id">> => 4,
        <<"peer_id">> => <<"in">>
    },
    A = #{<<"path">> => [<<"A">>], <<"operator">> => <<"exists">>},
    B = #{<<"path">> => [<<"B">>], <<"operator">> => <<"exists">>},
    Good = [
        Route#{<<"match">> => A},
        Route#{<<"match">> => B},
        Route
    ],
    {ok, #{routes := [_, _, _]}, []} =
        decode_operational(json:encode(Base#{<<"routes">> => Good})),
    ?assertMatch(
        {error, _},
        decode_operational(
            json:encode(Base#{
                <<"routes">> => [
                    Route#{<<"match">> => A},
                    Route#{<<"match">> => A}
                ]
            })
        )
    ),
    ?assertMatch(
        {error, _},
        decode_operational(
            json:encode(Base#{<<"routes">> => [Route, Route#{<<"match">> => A}]})
        )
    ).

identity_test() ->
    ?assertEqual(
        opendsc_config:identity(<<"IN.Example.Net">>),
        opendsc_config:identity(<<"in.example.net">>)
    ).

invalid_context_test() ->
    P = (peer())#{<<"extra">> => <<"synthetic-config-secret">>},
    {error, D} = decode(json:encode(#{<<"schema_version">> => 1, <<"peers">> => [P]})),
    ?assertEqual(
        nomatch,
        binary:match(
            term_to_binary(D),
            <<"synthetic-config-secret">>
        )
    ).

bootstrap_contract_test() ->
    {ok, C} = opendsc_config:bootstrap(base()),
    ?assertEqual(
        #{
            vendor_id => 10415,
            tc_ms => 30000,
            tw_ms => 30000,
            capx_timeout_ms => 5000,
            dpa_timeout_ms => 2000
        },
        maps:with(
            [
                vendor_id,
                tc_ms,
                tw_ms,
                capx_timeout_ms,
                dpa_timeout_ms
            ],
            C
        )
    ),
    lists:foreach(
        fun(K) ->
            ?assertMatch(
                {error, #{setting := K, reason := missing_field}},
                opendsc_config:bootstrap(maps:remove(K, base()))
            )
        end,
        [origin_host, origin_realm, diameter_file, config_state_dir]
    ),
    lists:foreach(
        fun(K) ->
            lists:foreach(
                fun(V) ->
                    ?assertMatch(
                        {error, #{setting := K}},
                        opendsc_config:bootstrap((base())#{K => V})
                    )
                end,
                [null, false, <<"1">>, 1.5, -1]
            )
        end,
        [vendor_id, tc_ms, tw_ms, capx_timeout_ms, dpa_timeout_ms]
    ),
    lists:foreach(
        fun({K, V}) ->
            ?assertMatch(
                {error, #{setting := K}},
                opendsc_config:bootstrap((base())#{K => V})
            )
        end,
        [
            {vendor_id, 16#100000000},
            {diameter_file, [invalid_atom]},
            {diameter_file, <<0>>}
        ]
    ),
    {ok, Max} = opendsc_config:bootstrap((base())#{
        vendor_id => 16#FFFFFFFF,
        tw_ms => 6000,
        diameter_file => "diameter.json"
    }),
    ?assertEqual(16#FFFFFFFF, maps:get(vendor_id, Max)).

peer_field_contract_test() ->
    P = peer(),
    Required = [
        <<"id">>,
        <<"diameter_host">>,
        <<"diameter_realm">>,
        <<"direction">>,
        <<"address">>,
        <<"local_address">>,
        <<"local_port">>
    ],
    Missing = [maps:remove(K, P) || K <- Required],
    BadTypes =
        [
            P#{K => V}
         || K <- lists:delete(<<"local_port">>, Required), V <- [null, false, 1, [], #{}]
        ] ++
            [P#{<<"local_port">> => V} || V <- [null, false, [], #{}]],
    Empty = [P#{K => <<>>} || K <- Required],
    Invalid = Missing ++ BadTypes ++ Empty ++ [null, [], false, 1],
    reject_peers(Invalid),
    Out = P#{<<"direction">> => <<"outbound">>, <<"port">> => 1},
    InvalidOut =
        [Out#{<<"port">> => V} || V <- [0, 65536, 1.5, <<"3868">>, null]] ++
            [Out#{<<"local_address">> => V} || V <- [false, <<"localhost">>, <<"::1">>]],
    reject_peers(InvalidOut),
    {ok, [Last], []} = decode(
        json:encode(
            #{<<"schema_version">> => 1, <<"peers">> => [Out#{<<"port">> => 65535}]}
        )
    ),
    ?assertEqual(65535, maps:get(port, Last)).

identity_boundaries_test() ->
    Valid = [<<"a">>, <<"Ab-C.example.">>, binary:copy(<<"a">>, 63)],
    Invalid = [
        <<"-a.net">>,
        <<"a-.net">>,
        <<"a..net">>,
        <<"a_b.net">>,
        <<"a.net\n">>,
        binary:copy(<<"a">>, 64),
        binary:copy(<<"a.">>, 128)
    ],
    lists:foreach(
        fun(H) ->
            ?assertMatch(
                {ok, [_], []},
                decode(
                    json:encode(
                        #{
                            <<"schema_version">> => 1,
                            <<"peers">> => [(peer())#{<<"diameter_host">> => H}]
                        }
                    )
                )
            )
        end,
        Valid
    ),
    lists:foreach(
        fun(H) ->
            ?assertMatch(
                {error, _},
                decode(
                    json:encode(
                        #{
                            <<"schema_version">> => 1,
                            <<"peers">> => [(peer())#{<<"diameter_host">> => H}]
                        }
                    )
                )
            )
        end,
        Invalid
    ),
    P = peer(),
    Out = P#{
        <<"id">> => <<"out">>,
        <<"direction">> => <<"outbound">>,
        <<"diameter_host">> => <<"IN.EXAMPLE.NET">>,
        <<"port">> => 3868
    },
    ?assertMatch(
        {error, _},
        decode(json:encode(#{<<"schema_version">> => 1, <<"peers">> => [P, Out]}))
    ).

read_invalid_document_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(#{diameter_file := File}) ->
        ok = file:write_file(File, json:encode(#{<<"peers">> => [null, peer(), peer()]})),
        ?assertMatch({error, _}, opendsc_config:read_peers(File)),
        lists:foreach(
            fun(B) ->
                ok = file:write_file(File, B),
                ?assertMatch({error, _}, opendsc_config:read_peers(File))
            end,
            [<<"{\"peers\":null}">>, <<"{\"peers\":{}}">>, <<"{} trailing">>, <<255>>]
        )
    end).

apply_invalid_expected_version_test() ->
    with_runtime_manager(fun(_Fixture) ->
        Candidate = runtime_document([runtime_route(<<"one.example.net">>)]),
        lists:foreach(
            fun(Expected) ->
                ?assertMatch(
                    {error, #{reason := invalid_request}},
                    audited_apply(Expected, Candidate)
                ),
                ?assertMatch({ok, #{version := 1}}, opendsc_config:snapshot())
            end,
            [undefined, 0, -1, 1.5, <<"1">>]
        )
    end).

apply_queued_callers_conflict_on_active_version_test() ->
    with_runtime_manager(fun(_Fixture) ->
        Pid = whereis(opendsc_config),
        ok = sys:suspend(Pid),
        Parent = self(),
        {First, Second} =
            try
                FirstCaller = spawn_apply_caller(
                    Parent,
                    first,
                    1,
                    runtime_document([
                        runtime_route(<<"first.example.net">>)
                    ])
                ),
                receive
                    {apply_caller_ready, first} -> ok
                after 1000 -> error(first_caller_not_ready)
                end,
                ?assert(wait_for_queue(Pid, 1, 1000)),
                SecondCaller = spawn_apply_caller(
                    Parent,
                    second,
                    1,
                    runtime_document([
                        runtime_route(<<"second.example.net">>)
                    ])
                ),
                receive
                    {apply_caller_ready, second} -> ok
                after 1000 -> error(second_caller_not_ready)
                end,
                ?assert(wait_for_queue(Pid, 2, 1000)),
                {FirstCaller, SecondCaller}
            after
                ok = sys:resume(Pid)
            end,
        FirstResult = receive_apply_result(first, First),
        SecondResult = receive_apply_result(second, Second),
        Results = [FirstResult, SecondResult],
        ?assertEqual(
            1,
            length([ok || {ok, #{outcome := applied, version := 2}} <- Results])
        ),
        ?assertEqual(
            1,
            length([conflict || {error, {version_conflict, 2}} <- Results])
        ),
        ?assertMatch({ok, #{version := 2}}, opendsc_config:snapshot())
    end).

apply_binary_key_map_matches_json_test() ->
    Candidate = runtime_document([runtime_route(<<"one.example.net">>)]),
    JsonResult = with_runtime_manager(fun(_Fixture) ->
        audited_apply(1, json:encode(Candidate))
    end),
    MapResult = with_runtime_manager(fun(_Fixture) ->
        audited_apply(1, Candidate)
    end),
    {ok, JsonResultMap} = JsonResult,
    {ok, MapResultMap} = MapResult,
    ?assertEqual(
        maps:without([operation_id], JsonResultMap),
        maps:without([operation_id], MapResultMap)
    ),
    ?assertMatch({ok, #{outcome := applied, version := 2}}, JsonResult).

apply_cold_peer_and_route_change_rejected_together_test() ->
    with_runtime_manager(fun(_Fixture) ->
        ChangedPeer = (runtime_peer())#{<<"address">> => <<"127.0.0.3">>},
        Candidate = (runtime_document([runtime_route(<<"one.example.net">>)]))#{
            <<"peers">> => [ChangedPeer]
        },
        ?assertMatch(
            {error, #{outcome := rejected, phase := _, reasons := [_ | _]}},
            audited_apply(1, Candidate)
        ),
        ?assertMatch({ok, #{version := 1}}, opendsc_config:snapshot())
    end).

apply_compiler_diagnostics_reject_complete_candidate_test() ->
    with_runtime_manager(fun(_Fixture) ->
        UnknownMatch = #{
            <<"path">> => [<<"Synthetic-Unknown-AVP">>],
            <<"operator">> => <<"exists">>
        },
        Routes = [
            (runtime_route(<<"one.example.net">>))#{<<"match">> => UnknownMatch},
            (runtime_route(<<"two.example.net">>))#{<<"match">> => UnknownMatch}
        ],
        ?assertMatch(
            {error, #{outcome := rejected, reasons := [_, _]}},
            audited_apply(1, runtime_document(Routes))
        ),
        ?assertMatch({ok, #{version := 1}}, opendsc_config:snapshot())
    end).

apply_identical_document_creates_new_versions_test() ->
    with_runtime_manager(fun(_Fixture) ->
        Candidate = runtime_document([]),
        ?assertMatch(
            {ok, #{outcome := applied, version := 2, persisted := true}},
            audited_apply(1, Candidate)
        ),
        ?assertMatch(
            {ok, #{outcome := applied, version := 3, persisted := true}},
            audited_apply(2, Candidate)
        )
    end).

apply_rejects_managed_version_content_alias_test() ->
    with_runtime_manager(fun(_Fixture) ->
        Candidate = (runtime_document([runtime_route(<<"one.example.net">>)]))#{
            <<"version">> => 1
        },
        ?assertMatch(
            {error, #{outcome := rejected, phase := _, reasons := [_ | _]}},
            audited_apply(1, Candidate)
        ),
        ?assertMatch({ok, #{version := 1}}, opendsc_config:snapshot())
    end).

apply_pending_write_does_not_change_version_precondition_test() ->
    with_runtime_manager(fun(#{diameter_file := Primary}) ->
        Backup = Primary ++ ".saved",
        ok = file:rename(Primary, Backup),
        ok = file:make_dir(Primary),
        try
            First = runtime_document([runtime_route(<<"first.example.net">>)]),
            ?assertMatch(
                {ok, #{outcome := applied, version := 2, persisted := false}},
                audited_apply(1, First)
            ),
            ?assertEqual(
                {error, {version_conflict, 2}},
                audited_apply(
                    1,
                    runtime_document([
                        runtime_route(<<"second.example.net">>)
                    ])
                )
            )
        after
            ok = file:del_dir(Primary),
            ok = file:rename(Backup, Primary)
        end
    end).

retry_persists_latest_active_version_once_test() ->
    with_runtime_manager(#{config_persist_retry_ms => 60000}, fun(#{diameter_file := Primary}) ->
        with_config_log_capture(fun() ->
            Failure = atomics:new(1, []),
            ok = atomics:put(Failure, 1, 1),
            Hook = retry_write_hook(primary, Failure, self()),
            opendsc_config_store:with_io_test_hook(Hook, fun() ->
                Pid = whereis(opendsc_config),
                First = runtime_document([runtime_route(<<"first.example.net">>)]),
                Second = runtime_document([runtime_route(<<"second.example.net">>)]),
                ?assertMatch(
                    {ok, #{version := 2, persisted := false}},
                    audited_apply(1, First)
                ),
                {Timer1, Token1} = retry_timer(Pid),
                ?assertMatch(
                    {ok, #{active_version := 2, persisted_version := 1, pending := [primary]}},
                    opendsc_config:status()
                ),
                ?assertMatch(
                    {ok, #{version := 3, persisted := false}},
                    audited_apply(2, Second)
                ),
                ?assertEqual({Timer1, Token1}, retry_timer(Pid)),
                ?assertMatch(
                    {ok, #{active_version := 3, persisted_version := 1, pending := [primary]}},
                    opendsc_config:status()
                ),
                ?assertEqual([2, 3], retry_writes(primary)),

                fire_retry(Pid, Timer1, Token1),
                await_retry_write(primary, 3),
                ?assertMatch(
                    {ok, #{active_version := 3, persisted_version := 1, pending := [primary]}},
                    opendsc_config:status()
                ),
                {Timer2, Token2} = retry_timer(Pid),
                ?assertNotEqual(Timer1, Timer2),
                ?assertNotEqual(Token1, Token2),
                Pid ! {retry_persistence, Token1},
                ?assertMatch({ok, #{pending := [primary]}}, opendsc_config:status()),
                ?assertEqual({Timer2, Token2}, retry_timer(Pid)),
                ?assertEqual([], retry_writes(primary)),

                ok = atomics:put(Failure, 1, 0),
                fire_retry(Pid, Timer2, Token2),
                await_retry_write(primary, 3),
                ?assertMatch(
                    {ok, #{
                        active_version := 3,
                        persisted_version := 3,
                        high_water_version := 3,
                        pending := []
                    }},
                    opendsc_config:status()
                ),
                Pid ! {retry_persistence, Token2},
                ?assertMatch({ok, #{active_version := 3, pending := []}}, opendsc_config:status()),
                ?assertEqual(undefined, retry_timer(Pid)),
                ?assertEqual([], retry_writes(primary)),

                {ok, Bytes} = file:read_file(Primary),
                Stored = json:decode(Bytes),
                ?assertEqual(3, maps:get(<<"version">>, Stored)),
                ?assertMatch(
                    [#{<<"realm">> := <<"second.example.net">>}], maps:get(<<"routes">>, Stored)
                ),
                ?assertEqual(
                    [3, 2, 1],
                    [maps:get(<<"version">>, Entry) || Entry <- maps:get(<<"history">>, Stored)]
                ),
                {ok, #{versions := Versions}} = opendsc_config:history(),
                ?assertEqual([3, 2, 1], [maps:get(version, Entry) || Entry <- Versions]),
                Events = captured_config_logs(),
                ?assertEqual([2, 3], event_versions(<<"config.applied">>, Events)),
                ?assertEqual([3], event_versions(<<"config.persisted">>, Events))
            end)
        end)
    end).

guard_tracks_latest_durable_retry_test() ->
    with_guard_stub(fun() ->
        with_runtime_manager(#{config_persist_retry_ms => 60000}, fun(_Fixture) ->
            Failure = atomics:new(1, []),
            ok = atomics:put(Failure, 1, 1),
            Hook = retry_write_hook(primary, Failure, self()),
            opendsc_config_store:with_io_test_hook(Hook, fun() ->
                ?assertMatch(
                    {ok, #{version := 2, persisted := false}},
                    audited_apply(
                        1, runtime_document([runtime_route(<<"first.example.net">>)])
                    )
                ),
                ?assertMatch(
                    {ok, #{version := 3, persisted := false}},
                    audited_apply(
                        2, runtime_document([runtime_route(<<"second.example.net">>)])
                    )
                ),
                ?assertEqual([2, 3], retry_writes(primary)),
                ?assertMatch(
                    #{active_version := 3, persisted_version := 1}, necto_config_guard:status()
                ),
                Pid = whereis(opendsc_config),
                {Timer, Token} = retry_timer(Pid),
                ok = atomics:put(Failure, 1, 0),
                fire_retry(Pid, Timer, Token),
                await_retry_write(primary, 3),
                ?assertMatch(
                    {ok, #{active_version := 3, persisted_version := 3, pending := []}},
                    opendsc_config:status()
                ),
                ?assertMatch(
                    #{active_version := 3, persisted_version := 3}, necto_config_guard:status()
                )
            end)
        end)
    end).

guard_distinguishes_durable_primary_from_pending_recovery_test() ->
    with_guard_stub(fun() ->
        Failure = atomics:new(1, []),
        ok = atomics:put(Failure, 1, 1),
        Hook = retry_write_hook(lkg, Failure, self()),
        opendsc_config_store:with_io_test_hook(Hook, fun() ->
            with_unconfirmed_manager(#{config_persist_retry_ms => 60000}, fun(_Fixture) ->
                ?assertMatch(
                    {ok, #{version := 1, persisted := false}}, opendsc_config:confirm_start()
                ),
                await_retry_write(lkg, 1),
                ?assertMatch(
                    {ok, #{version := 2, persisted := false}},
                    audited_apply(
                        1, runtime_document([runtime_route(<<"new.example.net">>)])
                    )
                ),
                ?assertMatch(
                    {ok, #{
                        active_version := 2, persisted_version := 2, pending := [last_known_good]
                    }},
                    opendsc_config:status()
                ),
                ?assertMatch(
                    #{active_version := 2, persisted_version := 2}, necto_config_guard:status()
                ),
                Pid = whereis(opendsc_config),
                {Timer, Token} = retry_timer(Pid),
                ok = atomics:put(Failure, 1, 0),
                fire_retry(Pid, Timer, Token),
                await_retry_write(lkg, 1),
                ?assertMatch({ok, #{pending := []}}, opendsc_config:status()),
                ?assertMatch(
                    #{active_version := 2, persisted_version := 2}, necto_config_guard:status()
                )
            end)
        end)
    end).

guard_rejecting_retry_stops_authority_test() ->
    with_guard_stub(fun() ->
        with_runtime_manager(#{config_persist_retry_ms => 60000}, fun(_Fixture) ->
            Failure = atomics:new(1, []),
            ok = atomics:put(Failure, 1, 1),
            opendsc_config_store:with_io_test_hook(
                retry_write_hook(primary, Failure, self()), fun() ->
                    ?assertMatch(
                        {ok, #{version := 2, persisted := false}},
                        audited_apply(
                            1, runtime_document([runtime_route(<<"new.example.net">>)])
                        )
                    ),
                    await_retry_write(primary, 2),
                    Pid = whereis(opendsc_config),
                    unlink(Pid),
                    Monitor = monitor(process, Pid),
                    try
                        guard_stub_control({active_version, 1}),
                        {Timer, Token} = retry_timer(Pid),
                        ok = atomics:put(Failure, 1, 0),
                        fire_retry(Pid, Timer, Token),
                        await_retry_write(primary, 2),
                        receive
                            {'DOWN', Monitor, process, Pid, guard_persistence_failed} ->
                                ok;
                            {'DOWN', Monitor, process, Pid, Reason} ->
                                error({unexpected_exit, Reason})
                        after 1000 -> error(guard_rejection_not_fatal)
                        end
                    after
                        demonitor(Monitor, [flush])
                    end
                end
            )
        end)
    end).

guard_dies_during_retry_acknowledgement_stops_authority_test() ->
    with_guard_stub(fun() ->
        with_runtime_manager(#{config_persist_retry_ms => 60000}, fun(_Fixture) ->
            with_config_log_capture(fun() ->
                Failure = atomics:new(1, []),
                ok = atomics:put(Failure, 1, 1),
                opendsc_config_store:with_io_test_hook(
                    retry_write_hook(primary, Failure, self()), fun() ->
                        ?assertMatch(
                            {ok, #{version := 2, persisted := false}},
                            audited_apply(
                                1, runtime_document([runtime_route(<<"new.example.net">>)])
                            )
                        ),
                        await_retry_write(primary, 2),
                        Pid = whereis(opendsc_config),
                        unlink(Pid),
                        Monitor = monitor(process, Pid),
                        try
                            guard_stub_control({exit_next_call, persisted}),
                            {Timer, Token} = retry_timer(Pid),
                            ok = atomics:put(Failure, 1, 0),
                            fire_retry(Pid, Timer, Token),
                            await_retry_write(primary, 2),
                            receive
                                {'DOWN', Monitor, process, Pid, guard_persistence_failed} ->
                                    ok;
                                {'DOWN', Monitor, process, Pid, Reason} ->
                                    error({unexpected_exit, Reason})
                            after 1000 -> error(guard_loss_not_fatal)
                            end,
                            ?assertMatch(
                                [
                                    #{
                                        <<"reason">> := #{
                                            <<"category">> := <<"guard_persistence_failed">>
                                        }
                                    }
                                ],
                                [
                                    Event
                                 || #{
                                        <<"event">> := <<"diameter.integration.error">>,
                                        <<"reason">> := #{
                                            <<"category">> := <<"guard_persistence_failed">>
                                        }
                                    } = Event <- captured_config_logs()
                                ]
                            )
                        after
                            _ = retry_writes(primary),
                            demonitor(Monitor, [flush])
                        end
                    end
                )
            end)
        end)
    end).

guard_expired_completion_never_reports_applied_test() ->
    with_guard_stub(fun() ->
        with_runtime_manager(fun(_Fixture) ->
            with_config_log_capture(fun() ->
                Pid = whereis(opendsc_config),
                unlink(Pid),
                Monitor = monitor(process, Pid),
                try
                    guard_stub_control(expire_next_completion),
                    ?assertMatch(
                        {error, uncertain},
                        capture_apply(1, runtime_document([runtime_route(<<"new.example.net">>)]))
                    ),
                    receive
                        {'DOWN', Monitor, process, Pid, guard_completion_failed} -> ok;
                        {'DOWN', Monitor, process, Pid, Reason} -> error({unexpected_exit, Reason})
                    after 1000 -> error(guard_completion_not_fatal)
                    end,
                    ?assertMatch(#{fenced := true}, necto_config_guard:status()),
                    ?assert(
                        lists:any(
                            fun
                                (
                                    #{
                                        <<"event">> := <<"config.apply_failed">>,
                                        <<"reason">> := #{
                                            <<"category">> := <<"guard_completion_failed">>
                                        },
                                        <<"details">> := #{
                                            <<"outcome">> := <<"restoration_failed">>
                                        }
                                    }
                                ) ->
                                    true;
                                (_) ->
                                    false
                            end,
                            captured_config_logs()
                        )
                    )
                after
                    demonitor(Monitor, [flush])
                end
            end)
        end)
    end).

guard_dies_during_completion_reports_restoration_failure_test() ->
    with_guard_stub(fun() ->
        with_runtime_manager(fun(_Fixture) ->
            with_config_log_capture(fun() ->
                Pid = whereis(opendsc_config),
                unlink(Pid),
                Monitor = monitor(process, Pid),
                try
                    guard_stub_control({exit_next_call, complete}),
                    ?assertMatch(
                        {error, uncertain},
                        capture_apply(1, runtime_document([runtime_route(<<"new.example.net">>)]))
                    ),
                    receive
                        {'DOWN', Monitor, process, Pid, guard_completion_failed} -> ok;
                        {'DOWN', Monitor, process, Pid, Reason} -> error({unexpected_exit, Reason})
                    after 1000 -> error(guard_loss_not_fatal)
                    end,
                    ?assertMatch(
                        [
                            #{
                                <<"reason">> := #{<<"category">> := <<"guard_completion_failed">>},
                                <<"details">> := #{<<"outcome">> := <<"restoration_failed">>}
                            }
                        ],
                        [
                            Event
                         || #{<<"event">> := <<"config.apply_failed">>} = Event <-
                                captured_config_logs()
                        ]
                    )
                after
                    demonitor(Monitor, [flush])
                end
            end)
        end)
    end).

required_guard_missing_at_manager_start_is_rejected_test() ->
    with_recovery_fixture(
        fun(Fixture, _Bootstrap, _Options) -> Fixture end,
        fun(_Fixture, Bootstrap, Store) ->
            {ok, {_Flags, Children}} = opendsc_sup:init({Bootstrap, Store}),
            ?assertMatch(
                [#{start := {opendsc_config, start_link, [#{require_guard := true}]}}],
                [Child || #{id := config} = Child <- Children]
            ),
            Parent = self(),
            {Worker, Monitor} = spawn_monitor(fun() ->
                process_flag(trap_exit, true),
                Result = opendsc_config:start_link(#{
                    bootstrap => Bootstrap, store => Store, require_guard => true
                }),
                case Result of
                    {ok, Pid} -> ok = gen_server:stop(Pid);
                    _ -> ok
                end,
                Parent ! {guard_start_result, Result}
            end),
            receive
                {guard_start_result, Result} -> ?assertEqual({error, guard_unavailable}, Result)
            after 1000 -> error(manager_start_not_returned)
            end,
            receive
                {'DOWN', Monitor, process, Worker, normal} -> ok;
                {'DOWN', Monitor, process, Worker, Reason} -> error({manager_worker_failed, Reason})
            after 1000 -> error(manager_worker_not_stopped)
            end
        end
    ).

guard_missing_before_confirmation_does_not_promote_test() ->
    with_guard_stub(fun() ->
        with_unconfirmed_manager(#{}, fun(
            #{diameter_file := Primary, last_known_good := LastKnownGood}
        ) ->
            {ok, Original} = file:read_file(Primary),
            ?assertEqual({error, enoent}, file:read_file(LastKnownGood)),
            guard_stub_control(unregister),
            ?assertEqual(
                {error, {guard_activation_failed, guard_unavailable}},
                opendsc_config:confirm_start()
            ),
            ?assertEqual({ok, Original}, file:read_file(Primary)),
            ?assertEqual({error, enoent}, file:read_file(LastKnownGood))
        end)
    end).

guard_fenced_before_confirmation_does_not_write_test() ->
    with_guard_stub(fun() ->
        with_unconfirmed_manager(#{}, fun(
            #{diameter_file := Primary, last_known_good := LastKnownGood}
        ) ->
            {ok, Original} = file:read_file(Primary),
            ?assertEqual({error, enoent}, file:read_file(LastKnownGood)),
            guard_stub_control(fence),
            ?assertEqual(
                {error, {guard_activation_failed, guard_unavailable}},
                opendsc_config:confirm_start()
            ),
            ?assertEqual({ok, Original}, file:read_file(Primary)),
            ?assertEqual({error, enoent}, file:read_file(LastKnownGood))
        end)
    end).

guard_enforcer_loss_before_activation_fences_guard_test() ->
    Monitor = make_ref(),
    Enforcer = self(),
    State = #{
        enforcer => Enforcer,
        enforcer_monitor => Monitor,
        ready => false,
        fenced => false
    },
    ?assertMatch(
        {noreply, #{enforcer := undefined, enforcer_monitor := undefined, fenced := true}},
        necto_config_guard:handle_info({'DOWN', Monitor, process, Enforcer, killed}, State)
    ).

guard_missing_at_completion_never_reports_applied_test() ->
    with_guard_stub(fun() ->
        with_runtime_manager(fun(_Fixture) ->
            Pid = whereis(opendsc_config),
            unlink(Pid),
            Monitor = monitor(process, Pid),
            ok = opendsc_config:test_hook(fun
                (after_commit, _) ->
                    guard_stub_control(unregister),
                    continue;
                (_, _) ->
                    continue
            end),
            try
                ?assertMatch(
                    {error, uncertain},
                    capture_apply(1, runtime_document([runtime_route(<<"new.example.net">>)]))
                ),
                receive
                    {'DOWN', Monitor, process, Pid, guard_completion_failed} -> ok;
                    {'DOWN', Monitor, process, Pid, Reason} -> error({unexpected_exit, Reason})
                after 1000 -> error(guard_loss_not_fatal)
                end
            after
                ok = opendsc_config:test_hook(undefined),
                demonitor(Monitor, [flush])
            end
        end)
    end).

guard_missing_at_retry_stops_authority_test() ->
    with_guard_stub(fun() ->
        with_runtime_manager(#{config_persist_retry_ms => 60000}, fun(_Fixture) ->
            Failure = atomics:new(1, []),
            ok = atomics:put(Failure, 1, 1),
            opendsc_config_store:with_io_test_hook(
                retry_write_hook(primary, Failure, self()), fun() ->
                    ?assertMatch(
                        {ok, #{version := 2, persisted := false}},
                        audited_apply(
                            1, runtime_document([runtime_route(<<"new.example.net">>)])
                        )
                    ),
                    await_retry_write(primary, 2),
                    Pid = whereis(opendsc_config),
                    unlink(Pid),
                    Monitor = monitor(process, Pid),
                    try
                        guard_stub_control(unregister),
                        {Timer, Token} = retry_timer(Pid),
                        ok = atomics:put(Failure, 1, 0),
                        fire_retry(Pid, Timer, Token),
                        receive
                            {'DOWN', Monitor, process, Pid, guard_persistence_failed} ->
                                ok;
                            {'DOWN', Monitor, process, Pid, Reason} ->
                                error({unexpected_exit, Reason})
                        after 1000 -> error(guard_loss_not_fatal)
                        end,
                        ?assertEqual([], retry_writes(primary))
                    after
                        _ = retry_writes(primary),
                        _ = retry_writes(lkg),
                        demonitor(Monitor, [flush])
                    end
                end
            )
        end)
    end).

guard_fenced_before_retry_stops_authority_test() ->
    with_guard_stub(fun() ->
        with_runtime_manager(
            #{config_persist_retry_ms => 60000},
            fun(#{diameter_file := Primary}) ->
                Failure = atomics:new(1, []),
                ok = atomics:put(Failure, 1, 1),
                opendsc_config_store:with_io_test_hook(
                    retry_write_hook(primary, Failure, self()), fun() ->
                        ?assertMatch(
                            {ok, #{version := 2, persisted := false}},
                            audited_apply(
                                1, runtime_document([runtime_route(<<"new.example.net">>)])
                            )
                        ),
                        await_retry_write(primary, 2),
                        Pid = whereis(opendsc_config),
                        unlink(Pid),
                        Monitor = monitor(process, Pid),
                        try
                            guard_stub_control(fence),
                            {Timer, Token} = retry_timer(Pid),
                            ok = atomics:put(Failure, 1, 0),
                            fire_retry(Pid, Timer, Token),
                            receive
                                {'DOWN', Monitor, process, Pid, guard_persistence_failed} ->
                                    ok;
                                {'DOWN', Monitor, process, Pid, Reason} ->
                                    error({unexpected_exit, Reason})
                            after 1000 -> error(fenced_retry_did_not_stop)
                            end,
                            ?assertEqual([], retry_writes(primary)),
                            ?assertEqual(1, stored_version(Primary))
                        after
                            _ = retry_writes(primary),
                            demonitor(Monitor, [flush])
                        end
                    end
                )
            end
        )
    end).

guard_fenced_during_retry_acknowledgement_stops_authority_test() ->
    with_guard_stub(fun() ->
        with_runtime_manager(#{config_persist_retry_ms => 60000}, fun(_Fixture) ->
            Failure = atomics:new(1, []),
            ok = atomics:put(Failure, 1, 1),
            opendsc_config_store:with_io_test_hook(
                retry_write_hook(primary, Failure, self()), fun() ->
                    ?assertMatch(
                        {ok, #{version := 2, persisted := false}},
                        audited_apply(
                            1, runtime_document([runtime_route(<<"new.example.net">>)])
                        )
                    ),
                    await_retry_write(primary, 2),
                    Pid = whereis(opendsc_config),
                    unlink(Pid),
                    Monitor = monitor(process, Pid),
                    try
                        guard_stub_control(fence_next_persisted),
                        {Timer, Token} = retry_timer(Pid),
                        ok = atomics:put(Failure, 1, 0),
                        fire_retry(Pid, Timer, Token),
                        await_retry_write(primary, 2),
                        receive
                            {'DOWN', Monitor, process, Pid, guard_persistence_failed} ->
                                ok;
                            {'DOWN', Monitor, process, Pid, Reason} ->
                                error({unexpected_exit, Reason})
                        after 1000 -> error(fenced_acknowledgement_did_not_stop)
                        end,
                        ?assertMatch(#{fenced := true}, necto_config_guard:status()),
                        ?assertMatch(
                            {reply, {error, guard_fenced}, _},
                            necto_config_guard:handle_call(
                                {persisted, 2},
                                {Pid, make_ref()},
                                #{authority => Pid, active_version => 2, fenced => true}
                            )
                        )
                    after
                        _ = retry_writes(primary),
                        demonitor(Monitor, [flush])
                    end
                end
            )
        end)
    end).

startup_retry_without_bound_guard_preserves_files_test() ->
    with_guard_stub(fun() ->
        Failure = atomics:new(1, []),
        ok = atomics:put(Failure, 1, 1),
        Hook = retry_write_hook([primary, lkg], Failure, self()),
        opendsc_config_store:with_io_test_hook(Hook, fun() ->
            with_unconfirmed_manager(
                #{config_persist_retry_ms => 60000},
                fun(#{diameter_file := Primary, last_known_good := LastKnownGood}) ->
                    {ok, Original} = file:read_file(Primary),
                    with_alarm_unavailable(fun() ->
                        ?assertMatch(
                            {error, {persistence_alarm_failed, unavailable, persistence_failed}},
                            opendsc_config:confirm_start()
                        ),
                        await_retry_write(primary, 1),
                        await_retry_write(lkg, 1)
                    end),
                    Pid = whereis(opendsc_config),
                    unlink(Pid),
                    Monitor = monitor(process, Pid),
                    try
                        guard_stub_control(unregister),
                        {Timer, Token} = retry_timer(Pid),
                        ok = atomics:put(Failure, 1, 0),
                        fire_retry(Pid, Timer, Token),
                        receive
                            {'DOWN', Monitor, process, Pid, guard_persistence_failed} ->
                                ok;
                            {'DOWN', Monitor, process, Pid, Reason} ->
                                error({unexpected_exit, Reason})
                        after 1000 -> error(guard_loss_not_fatal)
                        end,
                        ?assertEqual([], retry_writes(primary)),
                        ?assertEqual([], retry_writes(lkg)),
                        ?assertEqual({ok, Original}, file:read_file(Primary)),
                        ?assertEqual({error, enoent}, file:read_file(LastKnownGood))
                    after
                        _ = retry_writes(primary),
                        _ = retry_writes(lkg),
                        demonitor(Monitor, [flush])
                    end
                end
            )
        end)
    end).

guard_lost_during_retry_cannot_acknowledge_test() ->
    with_guard_stub(fun() ->
        with_runtime_manager(#{config_persist_retry_ms => 60000}, fun(_Fixture) ->
            Failure = atomics:new(1, []),
            ok = atomics:put(Failure, 1, 1),
            Trace = retry_write_hook(primary, Failure, self()),
            Hook = fun
                ({primary, temporary_open} = Point, Version) ->
                    Result = Trace(Point, Version),
                    case atomics:get(Failure, 1) of
                        0 -> guard_stub_control(unregister);
                        _ -> ok
                    end,
                    Result;
                (Point, Version) ->
                    Trace(Point, Version)
            end,
            opendsc_config_store:with_io_test_hook(Hook, fun() ->
                ?assertMatch(
                    {ok, #{version := 2, persisted := false}},
                    audited_apply(
                        1, runtime_document([runtime_route(<<"new.example.net">>)])
                    )
                ),
                await_retry_write(primary, 2),
                Pid = whereis(opendsc_config),
                unlink(Pid),
                Monitor = monitor(process, Pid),
                try
                    {Timer, Token} = retry_timer(Pid),
                    ok = atomics:put(Failure, 1, 0),
                    fire_retry(Pid, Timer, Token),
                    await_retry_write(primary, 2),
                    receive
                        {'DOWN', Monitor, process, Pid, guard_persistence_failed} -> ok;
                        {'DOWN', Monitor, process, Pid, Reason} -> error({unexpected_exit, Reason})
                    after 1000 -> error(guard_loss_not_fatal)
                    end
                after
                    demonitor(Monitor, [flush])
                end
            end)
        end)
    end).

guard_lost_during_temporary_cleanup_stops_authority_test() ->
    with_guard_stub(fun() ->
        with_runtime_manager(#{config_persist_retry_ms => 60000}, fun(#{diameter_file := Primary}) ->
            Failure = atomics:new(1, []),
            ok = atomics:put(Failure, 1, 1),
            Parent = self(),
            Tag = make_ref(),
            Hook = fun(Point, Version) ->
                case Point of
                    {primary, temporary_open} -> Parent ! {retry_write, primary, Version};
                    {primary, temporary_delete} -> Parent ! {Tag, delete, Version};
                    _ -> ok
                end,
                case {Point, atomics:get(Failure, 1)} of
                    {{primary, write}, 1} ->
                        {return, {error, enospc}};
                    {{primary, temporary_delete}, 1} ->
                        {return, {error, eio}};
                    {{primary, temporary_delete}, 0} ->
                        guard_stub_control(unregister),
                        continue;
                    _ ->
                        continue
                end
            end,
            opendsc_config_store:with_io_test_hook(Hook, fun() ->
                ?assertMatch(
                    {ok, #{version := 2, persisted := false}},
                    audited_apply(1, runtime_document([]))
                ),
                await_retry_write(primary, 2),
                receive
                    {Tag, delete, 2} -> ok
                after 1000 -> error(temporary_cleanup_not_attempted)
                end,
                Pid = whereis(opendsc_config),
                unlink(Pid),
                Monitor = monitor(process, Pid),
                try
                    {Timer, Token} = retry_timer(Pid),
                    ok = atomics:put(Failure, 1, 0),
                    fire_retry(Pid, Timer, Token),
                    receive
                        {Tag, delete, 2} -> ok
                    after 1000 -> error(temporary_cleanup_not_retried)
                    end,
                    receive
                        {'DOWN', Monitor, process, Pid, guard_persistence_failed} -> ok;
                        {'DOWN', Monitor, process, Pid, Reason} -> error({unexpected_exit, Reason})
                    after 1000 -> error(guard_loss_not_fatal)
                    end,
                    ?assertEqual([], retry_writes(primary)),
                    ?assertEqual(1, stored_version(Primary)),
                    ?assertEqual(set_alarm, lists:last(persistence_alarm_events()))
                after
                    _ = retry_writes(primary),
                    demonitor(Monitor, [flush])
                end
            end)
        end)
    end).

guard_lost_during_failed_primary_retry_stops_authority_test() ->
    with_guard_stub(fun() ->
        with_runtime_manager(#{config_persist_retry_ms => 60000}, fun(_Fixture) ->
            Failure = atomics:new(1, []),
            ok = atomics:put(Failure, 1, 1),
            Hook = guard_loss_retry_hook([primary], primary, Failure, self()),
            opendsc_config_store:with_io_test_hook(Hook, fun() ->
                ?assertMatch(
                    {ok, #{version := 2, persisted := false}},
                    audited_apply(
                        1, runtime_document([runtime_route(<<"new.example.net">>)])
                    )
                ),
                await_retry_write(primary, 2),
                Pid = whereis(opendsc_config),
                unlink(Pid),
                Monitor = monitor(process, Pid),
                try
                    {Timer, Token} = retry_timer(Pid),
                    ok = atomics:put(Failure, 1, 2),
                    fire_retry(Pid, Timer, Token),
                    await_retry_write(primary, 2),
                    receive
                        {'DOWN', Monitor, process, Pid, guard_persistence_failed} -> ok;
                        {'DOWN', Monitor, process, Pid, Reason} -> error({unexpected_exit, Reason})
                    after 1000 -> error(guard_loss_not_fatal)
                    end
                after
                    _ = retry_writes(primary),
                    demonitor(Monitor, [flush])
                end
            end)
        end)
    end).

guard_lost_during_startup_primary_retry_blocks_recovery_test() ->
    with_guard_stub(fun() ->
        Failure = atomics:new(1, []),
        ok = atomics:put(Failure, 1, 1),
        Hook = guard_loss_retry_hook([primary, lkg], primary, Failure, self()),
        opendsc_config_store:with_io_test_hook(Hook, fun() ->
            with_unconfirmed_manager(
                #{config_persist_retry_ms => 60000},
                fun(#{last_known_good := LastKnownGood}) ->
                    with_alarm_unavailable(fun() ->
                        ?assertMatch(
                            {error, {persistence_alarm_failed, unavailable, persistence_failed}},
                            opendsc_config:confirm_start()
                        ),
                        await_retry_write(primary, 1),
                        await_retry_write(lkg, 1)
                    end),
                    Pid = whereis(opendsc_config),
                    unlink(Pid),
                    Monitor = monitor(process, Pid),
                    try
                        {Timer, Token} = retry_timer(Pid),
                        ok = atomics:put(Failure, 1, 0),
                        fire_retry(Pid, Timer, Token),
                        await_retry_write(primary, 1),
                        receive
                            {'DOWN', Monitor, process, Pid, guard_persistence_failed} ->
                                ok;
                            {'DOWN', Monitor, process, Pid, Reason} ->
                                error({unexpected_exit, Reason})
                        after 1000 -> error(guard_loss_not_fatal)
                        end,
                        ?assertEqual([], retry_writes(lkg)),
                        ?assertEqual({error, enoent}, file:read_file(LastKnownGood))
                    after
                        _ = retry_writes(primary),
                        _ = retry_writes(lkg),
                        demonitor(Monitor, [flush])
                    end
                end
            )
        end)
    end).

guard_lost_during_recovery_retry_stops_authority_test() ->
    with_guard_stub(fun() ->
        Failure = atomics:new(1, []),
        ok = atomics:put(Failure, 1, 1),
        Hook = guard_loss_retry_hook([lkg], lkg, Failure, self()),
        opendsc_config_store:with_io_test_hook(Hook, fun() ->
            with_unconfirmed_manager(#{config_persist_retry_ms => 60000}, fun(_Fixture) ->
                ?assertMatch(
                    {ok, #{version := 1, persisted := false}}, opendsc_config:confirm_start()
                ),
                await_retry_write(lkg, 1),
                Pid = whereis(opendsc_config),
                unlink(Pid),
                Monitor = monitor(process, Pid),
                try
                    {Timer, Token} = retry_timer(Pid),
                    ok = atomics:put(Failure, 1, 0),
                    fire_retry(Pid, Timer, Token),
                    await_retry_write(lkg, 1),
                    receive
                        {'DOWN', Monitor, process, Pid, guard_persistence_failed} -> ok;
                        {'DOWN', Monitor, process, Pid, Reason} -> error({unexpected_exit, Reason})
                    after 1000 -> error(guard_loss_not_fatal)
                    end
                after
                    _ = retry_writes(lkg),
                    demonitor(Monitor, [flush])
                end
            end)
        end)
    end).

guard_lost_during_startup_primary_blocks_recovery_test() ->
    with_guard_stub(fun() ->
        Failure = atomics:new(1, []),
        Hook = guard_loss_retry_hook([primary, lkg], primary, Failure, self()),
        opendsc_config_store:with_io_test_hook(Hook, fun() ->
            with_unconfirmed_manager(#{}, fun(#{last_known_good := LastKnownGood}) ->
                Pid = whereis(opendsc_config),
                unlink(Pid),
                Monitor = monitor(process, Pid),
                try
                    Result =
                        try opendsc_config:confirm_start() of
                            Value -> Value
                        catch
                            exit:CallExit -> {caller_exit, CallExit}
                        end,
                    ?assertMatch({caller_exit, {guard_persistence_failed, _}}, Result),
                    await_retry_write(primary, 1),
                    receive
                        {'DOWN', Monitor, process, Pid, guard_persistence_failed} -> ok;
                        {'DOWN', Monitor, process, Pid, Reason} -> error({unexpected_exit, Reason})
                    after 1000 -> error(guard_loss_not_fatal)
                    end,
                    ?assertEqual([], retry_writes(lkg)),
                    ?assertEqual({error, enoent}, file:read_file(LastKnownGood))
                after
                    _ = retry_writes(primary),
                    _ = retry_writes(lkg),
                    demonitor(Monitor, [flush])
                end
            end)
        end)
    end).

retry_preserves_older_startup_recovery_obligation_test() ->
    Failure = atomics:new(1, []),
    ok = atomics:put(Failure, 1, 1),
    Hook = retry_write_hook(lkg, Failure, self()),
    opendsc_config_store:with_io_test_hook(Hook, fun() ->
        with_runtime_manager(
            #{config_persist_retry_ms => 60000},
            fun(#{diameter_file := Primary, last_known_good := LastKnownGood}) ->
                await_retry_write(lkg, 1),
                ?assertMatch(
                    {ok, #{
                        active_version := 1,
                        persisted_version := 1,
                        pending := [last_known_good]
                    }},
                    opendsc_config:status()
                ),
                {ok, ProvenStartup} = opendsc_config:export(1),
                ?assertMatch(
                    {ok, #{version := 2, persisted := false}},
                    audited_apply(
                        1, runtime_document([runtime_route(<<"new.example.net">>)])
                    )
                ),
                ?assertMatch(
                    {ok, #{
                        active_version := 2,
                        persisted_version := 2,
                        pending := [last_known_good]
                    }},
                    opendsc_config:status()
                ),
                ?assertEqual([set_alarm], persistence_alarm_events()),
                ?assertNot(filelib:is_regular(LastKnownGood)),
                ?assertEqual(2, stored_version(Primary)),

                Pid = whereis(opendsc_config),
                {Timer, Token} = retry_timer(Pid),
                ok = atomics:put(Failure, 1, 0),
                fire_retry(Pid, Timer, Token),
                await_retry_write(lkg, 1),
                ?assertMatch(
                    {ok, #{active_version := 2, persisted_version := 2, pending := []}},
                    opendsc_config:status()
                ),
                ?assertEqual(1, stored_version(LastKnownGood)),
                {ok, RecoveryBytes} = file:read_file(LastKnownGood),
                RecoveryDocument = json:decode(RecoveryBytes),
                ?assertEqual(
                    json:decode(ProvenStartup),
                    maps:without(
                        [<<"version">>, <<"sha256">>, <<"management_users">>], RecoveryDocument
                    )
                ),
                {_, TestUsers} = persistent_term:get({?MODULE, test_credentials}),
                ?assertEqual(TestUsers, maps:get(<<"management_users">>, RecoveryDocument)),
                ?assertEqual(2, stored_version(Primary)),
                ?assertEqual([set_alarm, clear_alarm], persistence_alarm_events())
            end
        )
    end).

startup_requires_alarm_support_before_confirming_test() ->
    with_unconfirmed_manager(#{}, fun(_Fixture) ->
        with_alarm_unavailable(fun() ->
            ?assertEqual(
                {error, {startup_alarm_failed, unavailable}}, opendsc_config:confirm_start()
            ),
            ?assertEqual({error, not_ready}, audited_apply(1, runtime_document([])))
        end),
        ?assertMatch({ok, #{version := 1, persisted := true}}, opendsc_config:confirm_start()),
        ?assertMatch(
            {ok, #{active_version := 1, persisted_version := 1, pending := []}},
            opendsc_config:status()
        )
    end).

startup_confirmation_retries_alarm_outage_test() ->
    with_unconfirmed_manager(#{config_persist_retry_ms => 60000}, fun(_Fixture) ->
        Pid = whereis(opendsc_config),
        InitialAlarms = persistence_alarm_events(),
        with_alarm_unavailable(fun() ->
            ?assertEqual(
                {error, {startup_alarm_failed, unavailable}}, opendsc_config:confirm_start()
            ),
            ?assertEqual({error, not_ready}, audited_apply(1, runtime_document([]))),
            {Timer, Token} = retry_timer(Pid),
            fire_retry(Pid, Timer, Token),
            ?assertEqual({error, not_ready}, audited_apply(1, runtime_document([]))),
            ?assertMatch({_, _}, retry_timer(Pid))
        end),
        {Timer, Token} = retry_timer(Pid),
        fire_retry(Pid, Timer, Token),
        wait_for_alarm_events(
            configuration_persistence_failed, InitialAlarms ++ [clear_alarm], 100
        ),
        ?assertMatch(
            {ok, #{outcome := applied, version := 2, persisted := true}},
            audited_apply(1, runtime_document([]))
        ),
        ?assertEqual(undefined, retry_timer(Pid))
    end).

startup_confirmation_uses_automatic_retry_timer_test() ->
    with_unconfirmed_manager(#{config_persist_retry_ms => 20}, fun(_Fixture) ->
        InitialAlarms = persistence_alarm_events(),
        with_alarm_unavailable(fun() ->
            ?assertEqual(
                {error, {startup_alarm_failed, unavailable}}, opendsc_config:confirm_start()
            ),
            ?assertEqual({error, not_ready}, audited_apply(1, runtime_document([])))
        end),
        wait_for_alarm_events(
            configuration_persistence_failed, InitialAlarms ++ [clear_alarm], 100
        ),
        ?assertMatch(
            {ok, #{outcome := applied, version := 2, persisted := true}},
            audited_apply(1, runtime_document([]))
        )
    end).

startup_confirmation_retries_pending_recovery_alarm_test() ->
    Failure = atomics:new(1, []),
    ok = atomics:put(Failure, 1, 1),
    Hook = retry_write_hook(lkg, Failure, self()),
    opendsc_config_store:with_io_test_hook(Hook, fun() ->
        with_unconfirmed_manager(#{config_persist_retry_ms => 60000}, fun(
            #{diameter_file := Primary, last_known_good := LastKnownGood}
        ) ->
            Pid = whereis(opendsc_config),
            with_alarm_unavailable(fun() ->
                ?assertMatch(
                    {error, {persistence_alarm_failed, unavailable, persistence_failed}},
                    opendsc_config:confirm_start()
                ),
                await_retry_write(lkg, 1),
                ?assertEqual({error, not_ready}, audited_apply(1, runtime_document([])))
            end),
            {Timer1, Token1} = retry_timer(Pid),
            fire_retry(Pid, Timer1, Token1),
            await_retry_write(lkg, 1),
            ?assertMatch(
                {ok, #{active_version := 1, persisted_version := 1, pending := [last_known_good]}},
                opendsc_config:status()
            ),
            ?assert(lists:member(set_alarm, persistence_alarm_events())),
            ?assertMatch(
                {ok, #{version := 2, persisted := false}},
                audited_apply(1, runtime_document([]))
            ),
            ?assertEqual(2, stored_version(Primary)),
            ok = atomics:put(Failure, 1, 0),
            {Timer2, Token2} = retry_timer(Pid),
            fire_retry(Pid, Timer2, Token2),
            await_retry_write(lkg, 1),
            ?assertMatch(
                {ok, #{active_version := 2, persisted_version := 2, pending := []}},
                opendsc_config:status()
            ),
            ?assertEqual(1, stored_version(LastKnownGood)),
            ?assertEqual(clear_alarm, lists:last(persistence_alarm_events()))
        end)
    end).

fallback_confirmation_retries_recovery_alarm_test() ->
    with_unconfirmed_fallback_manager(fun(#{diameter_file := Primary}) ->
        {ok, Original} = file:read_file(Primary),
        InitialRecovery = alarm_events(configuration_last_known_good),
        Pid = whereis(opendsc_config),
        with_alarm_unavailable(fun() ->
            ?assertEqual(
                {error, {startup_alarm_failed, unavailable}}, opendsc_config:confirm_start()
            ),
            ?assertEqual({error, not_ready}, opendsc_config:history())
        end),
        {Timer, Token} = retry_timer(Pid),
        fire_retry(Pid, Timer, Token),
        wait_for_alarm_events(
            configuration_last_known_good, InitialRecovery ++ [set_alarm], 100
        ),
        ?assertMatch(
            {ok, #{active_version := 1, source := last_known_good, pending := []}},
            opendsc_config:status()
        ),
        ?assertMatch({ok, _}, opendsc_config:history()),
        ?assertEqual({ok, Original}, file:read_file(Primary)),
        ?assertEqual(InitialRecovery ++ [set_alarm], alarm_events(configuration_last_known_good)),
        ?assertMatch(
            {ok, #{version := 2, persisted := true}},
            audited_apply(1, runtime_document([]))
        ),
        ?assertEqual(
            InitialRecovery ++ [set_alarm, clear_alarm],
            alarm_events(configuration_last_known_good)
        )
    end).

startup_falls_back_when_primary_cannot_compile_test_() ->
    [
        {atom_to_list(Source), fun() -> startup_falls_back_when_primary_cannot_compile(Source) end}
     || Source <- [seed, primary]
    ].

startup_falls_back_when_primary_cannot_compile(Source) ->
    PreviousTrap = process_flag(trap_exit, true),
    try
        Prepare = fun(Fixture, Bootstrap, Options) ->
            prepare_unusable_primary(Source, Fixture, Bootstrap, Options)
        end,
        with_unconfirmed_fallback_manager(Prepare, fun(
            #{diameter_file := Primary, original_primary := Original}
        ) ->
            ?assertEqual({ok, Original}, file:read_file(Primary)),
            ?assertMatch({ok, #{version := 1, persisted := false}}, opendsc_config:confirm_start()),
            ?assertMatch(
                {ok, #{active_version := 1, source := last_known_good, pending := []}},
                opendsc_config:status()
            ),
            ?assertEqual({ok, Original}, file:read_file(Primary)),
            ?assertEqual(undefined, retry_timer(whereis(opendsc_config))),
            ?assertEqual(set_alarm, lists:last(alarm_events(configuration_last_known_good))),
            case Source of
                seed -> ok;
                primary -> ?assertMatch({ok, #{high_water_version := 2}}, opendsc_config:status())
            end
        end)
    after
        process_flag(trap_exit, PreviousTrap)
    end.

startup_refuses_unusable_primary_without_recovery_test() ->
    PreviousTrap = process_flag(trap_exit, true),
    try
        with_test_audit(fun() ->
            opendsc_config_test_support:with_alarm_stub(fun() ->
                opendsc_config_test_support:with_fixture(
                    "/tmp",
                    fun(#{directory := Directory, diameter_file := Primary} = Fixture) ->
                        StateDir = maps:get(config_state_dir, Fixture),
                        ReleaseRoot = filename:join(Directory, "release"),
                        ok = file:make_dir(ReleaseRoot),
                        ok = file:make_dir(filename:join(StateDir, "versions")),
                        ok = file:change_mode(ReleaseRoot, 8#700),
                        ok = file:change_mode(StateDir, 8#700),
                        ok = file:change_mode(filename:join(StateDir, "versions"), 8#700),
                        Lkg = maps:get(last_known_good, Fixture),
                        _ = file:delete(Lkg),
                        {ok, Bootstrap} = opendsc_config:bootstrap(
                            (base())#{diameter_file => Primary, config_state_dir => StateDir}
                        ),
                        Options = #{
                            diameter_file => Primary,
                            config_state_dir => StateDir,
                            release_root => ReleaseRoot
                        },
                        #{original_primary := Original} =
                            prepare_unusable_primary(seed, Fixture, Bootstrap, Options),
                        {ok, Store} = opendsc_config_store:prepare(Options),
                        ?assertMatch(
                            {error,
                                {invalid_manager_initial_state, {
                                    no_valid_configuration_source,
                                    #{reason := route_compilation_failed},
                                    _
                                }}},
                            opendsc_config:start_link(#{bootstrap => Bootstrap, store => Store})
                        ),
                        ?assertEqual(undefined, whereis(opendsc_config)),
                        ?assertEqual({error, not_ready}, opendsc_config:snapshot()),
                        ?assertEqual({ok, Original}, file:read_file(Primary))
                    end
                )
            end)
        end)
    after
        process_flag(trap_exit, PreviousTrap)
    end.

startup_refusal_logs_bounded_primary_reason_test() ->
    PreviousTrap = process_flag(trap_exit, true),
    try
        with_config_log_capture(fun() ->
            Refuse = fun(Bytes) ->
                Prepare = fun(#{diameter_file := Primary, last_known_good := Lkg} = Fixture, _, _) ->
                    case Bytes of
                        missing -> ok = file:delete(Primary);
                        _ -> ok = file:write_file(Primary, Bytes)
                    end,
                    ok = file:write_file(Lkg, <<"{invalid">>),
                    Fixture
                end,
                with_recovery_fixture(Prepare, fun(#{diameter_file := Primary}, Bootstrap, Store) ->
                    _ = captured_config_logs(),
                    ?assertMatch(
                        {error, {invalid_manager_initial_state, _}},
                        opendsc_config:start_link(#{bootstrap => Bootstrap, store => Store})
                    ),
                    Events = captured_config_logs(),
                    ?assertEqual(
                        nomatch,
                        binary:match(
                            iolist_to_binary(json:encode(Events)),
                            unicode:characters_to_binary(Primary)
                        )
                    ),
                    [
                        {Name, maps:get(<<"category">>, maps:get(<<"reason">>, Event))}
                     || #{<<"event">> := <<"config.diameter_file_", _/binary>> = Name} = Event <-
                            Events
                    ]
                end)
            end,
            ?assertEqual(
                [{<<"config.diameter_file_invalid">>, <<"invalid_json">>}], Refuse(<<"{">>)
            ),
            ?assertEqual(
                [{<<"config.diameter_file_read_failed">>, <<"enoent">>}], Refuse(missing)
            )
        end)
    after
        process_flag(trap_exit, PreviousTrap)
    end.

prepare_unusable_primary(Source, #{diameter_file := Primary} = Fixture, Bootstrap, Options) ->
    Match = #{<<"path">> => [<<"Synthetic-Unknown-AVP">>], <<"operator">> => <<"exists">>},
    Route = (runtime_route(<<"unusable.example.net">>))#{
        <<"application_id">> => 0, <<"match">> => Match
    },
    Candidate = runtime_document([Route]),
    {ok, Operational, []} = opendsc_config:decode_operational(Candidate, #{
        primary_identity => maps:get(origin_host, Bootstrap)
    }),
    ?assertMatch(
        {error, #{reason := route_compilation_failed}},
        opendsc_config:prepare_snapshot(2, Operational, Bootstrap, undefined)
    ),
    case Source of
        seed ->
            ok = file:write_file(Primary, json:encode(Candidate));
        primary ->
            {ok, Store} = opendsc_config_store:prepare(Options),
            {ok, Document} = opendsc_config_store:document(2, Operational),
            {ok, _} = opendsc_config_store:publish(Store, Document, [Document])
    end,
    {ok, Original} = file:read_file(Primary),
    Fixture#{original_primary => Original}.

legacy_seed_is_rejected_without_overwriting_source_test() ->
    with_config_log_capture(fun() ->
        Prepare = fun(#{diameter_file := Primary} = Fixture, _Bootstrap, _Options) ->
            LegacyPeer = maps:remove(
                <<"listener_id">>,
                opendsc_config_test_support:inbound(<<"legacy">>, <<"tcp-primary">>)
            ),
            Legacy = #{
                <<"peers">> => [LegacyPeer],
                <<"routes">> => [
                    #{<<"realm">> => <<"legacy.example.net">>, <<"peer_id">> => <<"legacy">>}
                ]
            },
            Bytes = iolist_to_binary(json:encode(Legacy)),
            ok = file:write_file(Primary, Bytes),
            Fixture#{legacy_bytes => Bytes}
        end,
        with_unconfirmed_fallback_manager(Prepare, fun(
            #{diameter_file := Primary, legacy_bytes := LegacyBytes}
        ) ->
            ?assertMatch(
                {ok, #{version := 1, persisted := false}}, opendsc_config:confirm_start()
            ),
            ?assertMatch(
                {ok, #{active_version := 1, source := last_known_good}},
                opendsc_config:status()
            ),
            ?assertEqual({ok, LegacyBytes}, file:read_file(Primary))
        end),
        ?assertEqual([], migration_events(captured_config_logs()))
    end).

legacy_runtime_is_rejected_before_valid_apply_test() ->
    with_runtime_manager(fun(#{diameter_file := Primary}) ->
        with_config_log_capture(fun() ->
            {ok, Before} = file:read_file(Primary),
            Legacy = maps:remove(<<"schema_version">>, runtime_document([])),
            ?assertMatch({error, _}, audited_apply(1, Legacy)),
            ?assertEqual({ok, Before}, file:read_file(Primary)),
            ?assertMatch(
                {ok, #{version := 2, outcome := applied}},
                audited_apply(1, runtime_document([]))
            ),
            Events = captured_config_logs(),
            ?assertEqual([], migration_events(Events)),
            ?assertEqual([2], event_versions(<<"config.applied">>, Events)),
            ?assertMatch({ok, #{version := 2}}, opendsc_config:snapshot())
        end)
    end).

legacy_conversion_does_not_imply_activation_test() ->
    with_runtime_manager(fun(_) ->
        with_config_log_capture(fun() ->
            Match = #{<<"path">> => [<<"Synthetic-Unknown-AVP">>], <<"operator">> => <<"exists">>},
            Route = (runtime_route(<<"unusable.example.net">>))#{
                <<"application_id">> => 0, <<"match">> => Match
            },
            Legacy = maps:remove(<<"schema_version">>, runtime_document([Route])),
            ?assertMatch({error, _}, audited_apply(1, Legacy)),
            Events = captured_config_logs(),
            ?assertEqual([], migration_events(Events)),
            ?assertEqual([], event_versions(<<"config.applied">>, Events)),
            ?assertMatch({ok, #{active_version := 1}}, opendsc_config:status())
        end)
    end).

legacy_last_known_good_is_rejected_without_overwrite_test() ->
    PreviousTrap = process_flag(trap_exit, true),
    try
        legacy_last_known_good_is_rejected_without_overwrite()
    after
        process_flag(trap_exit, PreviousTrap)
    end.

legacy_last_known_good_is_rejected_without_overwrite() ->
    with_config_log_capture(fun() ->
        with_recovery_fixture(
            legacy_recovery_bootstrap(),
            fun(Fixture, _Bootstrap, _Options) -> prepare_legacy_recovery(Fixture, 5) end,
            fun(#{last_known_good := Lkg, original_lkg := OriginalLkg}, Bootstrap, Store) ->
                ?assertEqual({ok, OriginalLkg}, file:read_file(Lkg)),
                Result = opendsc_config:start_link(#{bootstrap => Bootstrap, store => Store}),
                case Result of
                    {ok, Unexpected} -> ok = gen_server:stop(Unexpected);
                    {error, _} -> ok
                end,
                ?assertMatch({error, _}, Result),
                ?assertEqual({ok, OriginalLkg}, file:read_file(Lkg))
            end
        ),
        ?assertEqual([], migration_events(captured_config_logs()))
    end).

legacy_recovery_migration_indexes_but_does_not_activate_orphans_test() ->
    Prepare = fun(#{config_state_dir := StateDir} = Fixture, Bootstrap, _Options) ->
        Prepared = prepare_legacy_recovery(Fixture, 5),
        {ok, Operational, []} = opendsc_config:decode_operational(runtime_document([]), #{
            primary_identity => maps:get(origin_host, Bootstrap)
        }),
        {ok, Orphan} = opendsc_config_store:document(9, Operational),
        Path = filename:join([StateDir, "versions", "9.json"]),
        ok = file:write_file(Path, opendsc_config_store:canonical(Orphan), [exclusive]),
        ok = file:change_mode(Path, 8#600),
        Prepared#{legacy_orphan_path => Path}
    end,
    assert_unsupported_legacy_recovery(legacy_recovery_bootstrap(), Prepare).

legacy_recovery_promotion_retry_keeps_newer_primary_test() ->
    legacy_recovery_promotion_retry_keeps_newer_primary().

legacy_recovery_promotion_retry_keeps_newer_primary() ->
    assert_unsupported_legacy_recovery(
        legacy_recovery_bootstrap(),
        fun(Fixture, _Bootstrap, _Options) -> prepare_legacy_recovery(Fixture, 5) end
    ).

legacy_recovery_rejects_ambiguous_mapping_and_version_alias_test() ->
    lists:foreach(
        fun(Version) ->
            assert_unsupported_legacy_recovery(
                legacy_recovery_bootstrap(),
                fun(Fixture, _Bootstrap, _Options) ->
                    prepare_legacy_recovery(Fixture, Version)
                end
            )
        end,
        [1, 5]
    ).

unusable_legacy_recovery_is_not_exported_test() ->
    Overrides = (legacy_recovery_bootstrap())#{legacy_inbound_listener_map => #{}},
    Prepare = fun(#{diameter_file := Primary} = Fixture, _Bootstrap, _Options) ->
        {ok, PrimaryBytes} = file:read_file(Primary),
        Prepared = prepare_legacy_recovery(Fixture, 5),
        ok = file:write_file(Primary, PrimaryBytes),
        Prepared
    end,
    with_recovery_fixture(Overrides, Prepare, fun(_Fixture, Bootstrap, Store) ->
        Failure = atomics:new(1, []),
        ok = atomics:put(Failure, 1, 1),
        Hook = retry_write_hook(lkg, Failure, self()),
        opendsc_config_store:with_io_test_hook(Hook, fun() ->
            {ok, Pid} = opendsc_config:start_link(#{bootstrap => Bootstrap, store => Store}),
            try
                ok = opendsc_config:commit_boot(),
                ?assertMatch(
                    {ok, #{version := 1, persisted := false}}, opendsc_config:confirm_start()
                ),
                await_retry_write(lkg, 1),
                ?assertMatch(
                    {ok, #{last_known_good := #{available := false}}}, opendsc_config:history()
                ),
                ?assertEqual({error, unavailable_version}, opendsc_config:export(5)),
                ?assertMatch(
                    {error, #{outcome := rejected, version := 1}}, audited_rollback(1, 5)
                )
            after
                ok = gen_server:stop(Pid)
            end
        end)
    end).

legacy_recovery_bootstrap() ->
    #{
        tcp_listeners => [
            #{id => <<"spare">>, addresses => [<<"127.0.0.1">>], port => 3870}
        ]
    }.

assert_unsupported_legacy_recovery(Overrides, Prepare) ->
    PreviousTrap = process_flag(trap_exit, true),
    try
        with_recovery_fixture(Overrides, Prepare, fun(
            #{
                diameter_file := Primary,
                last_known_good := Lkg,
                original_primary := OriginalPrimary,
                original_lkg := OriginalLkg
            } = Fixture,
            Bootstrap,
            Store
        ) ->
            Result = opendsc_config:start_link(#{bootstrap => Bootstrap, store => Store}),
            case Result of
                {ok, Unexpected} -> ok = gen_server:stop(Unexpected);
                {error, _} -> ok
            end,
            ?assertMatch({error, {invalid_manager_initial_state, _}}, Result),
            ?assertEqual(undefined, whereis(opendsc_config)),
            ?assertEqual({error, not_ready}, opendsc_config:snapshot()),
            ?assertEqual({ok, OriginalPrimary}, file:read_file(Primary)),
            ?assertEqual({ok, OriginalLkg}, file:read_file(Lkg)),
            case maps:find(legacy_orphan_path, Fixture) of
                {ok, OrphanPath} -> ?assert(filelib:is_regular(OrphanPath));
                error -> ok
            end
        end)
    after
        process_flag(trap_exit, PreviousTrap)
    end.

prepare_legacy_recovery(
    #{diameter_file := Primary, last_known_good := Lkg} = Fixture, Version
) ->
    Peer = maps:remove(
        <<"listener_id">>, opendsc_config_test_support:inbound(<<"legacy">>, <<"tcp-primary">>)
    ),
    Content = #{
        <<"schema_version">> => 1,
        <<"version">> => Version,
        <<"peers">> => [Peer],
        <<"routes">> => [#{<<"realm">> => <<"legacy.example.net">>, <<"peer_id">> => <<"legacy">>}]
    },
    Digest = binary:encode_hex(
        crypto:hash(sha256, opendsc_config_store:canonical(Content)), lowercase
    ),
    LkgBytes = opendsc_config_store:canonical(Content#{<<"sha256">> => Digest}),
    PrimaryBytes = <<"{damaged">>,
    ok = file:write_file(Lkg, LkgBytes),
    ok = file:write_file(Primary, PrimaryBytes),
    Fixture#{
        original_primary => PrimaryBytes,
        original_lkg => LkgBytes,
        legacy_digest => Digest
    }.

startup_falls_back_when_sctp_is_unavailable_test_() ->
    [
        {atom_to_list(Source), fun() -> startup_falls_back_when_sctp_is_unavailable(Source) end}
     || Source <- [seed, primary]
    ].

startup_falls_back_when_sctp_runtime_is_unpatched_test_() ->
    [
        {atom_to_list(Source), fun() ->
            ok = necto_diameter_sctp_params:test_runtime({"29", {ok, <<"29.0.1">>}}),
            try
                startup_falls_back_when_sctp_is_unavailable(Source, true)
            after
                ok = necto_diameter_sctp_params:test_runtime(undefined)
            end
        end}
     || Source <- [seed, primary]
    ].

startup_falls_back_when_sctp_is_unavailable(Source) ->
    startup_falls_back_when_sctp_is_unavailable(Source, false).

startup_falls_back_when_sctp_is_unavailable(Source, SocketAvailable) ->
    PreviousTrap = process_flag(trap_exit, true),
    ok = necto_diameter_sctp_params:test_availability(SocketAvailable),
    try
        Prepare = fun(Fixture, Bootstrap, Options) ->
            prepare_sctp_primary(Source, Fixture, Bootstrap, Options)
        end,
        with_unconfirmed_fallback_manager(Prepare, fun(
            #{diameter_file := Primary, last_known_good := Lkg, original_primary := Original}
        ) ->
            {ok, RecoveryBytes} = file:read_file(Lkg),
            ?assertMatch({ok, #{version := 1, persisted := false}}, opendsc_config:confirm_start()),
            ?assertMatch(
                {ok, #{active_version := 1, source := last_known_good, pending := []}},
                opendsc_config:status()
            ),
            {ok, #{operational := #{peers := [Peer]}}} = opendsc_config:snapshot(),
            ?assertEqual(tcp, maps:get(transport, Peer)),
            ?assertEqual({ok, Original}, file:read_file(Primary)),
            ?assertEqual({ok, RecoveryBytes}, file:read_file(Lkg)),
            ?assertEqual(undefined, retry_timer(whereis(opendsc_config))),
            ?assertEqual(set_alarm, lists:last(alarm_events(configuration_last_known_good)))
        end)
    after
        ok = necto_diameter_sctp_params:test_availability(undefined),
        process_flag(trap_exit, PreviousTrap)
    end.

startup_accepts_primary_when_sctp_is_available_test() ->
    ok = necto_diameter_sctp_params:test_availability(true),
    try
        Prepare = fun(Fixture, Bootstrap, Options) ->
            prepare_sctp_primary(candidate, Fixture, Bootstrap, Options)
        end,
        candidate_first_recovery_fixture(Prepare, fun(_Fixture, Bootstrap, Store) ->
            {ok, Pid} = opendsc_config:start_link(#{bootstrap => Bootstrap, store => Store}),
            try
                ok = opendsc_config:commit_boot(),
                ?assertMatch(
                    {ok, #{version := 2, persisted := true}}, opendsc_config:confirm_start()
                ),
                ?assertMatch(
                    {ok, #{active_version := 2, source := primary}}, opendsc_config:status()
                ),
                {ok, #{operational := #{peers := [Peer]}}} = opendsc_config:snapshot(),
                ?assertEqual(sctp, maps:get(transport, Peer))
            after
                ok = gen_server:stop(Pid)
            end
        end)
    after
        ok = necto_diameter_sctp_params:test_availability(undefined)
    end.

startup_refuses_when_both_sources_require_unavailable_sctp_test() ->
    PreviousTrap = process_flag(trap_exit, true),
    ok = necto_diameter_sctp_params:test_availability(false),
    try
        Prepare = fun(Fixture, Bootstrap, Options) ->
            Prepared = prepare_sctp_primary(seed, Fixture, Bootstrap, Options),
            {ok, Operational, []} = opendsc_config:decode_operational(
                sctp_runtime_document(),
                #{primary_identity => maps:get(origin_host, Bootstrap)}
            ),
            {ok, Document} = opendsc_config_store:document(2, Operational),
            {ok, Store} = opendsc_config_store:prepare(Options),
            {ok, _} = opendsc_config_store:promote(Store, Document),
            Prepared
        end,
        candidate_first_recovery_fixture(Prepare, fun(
            #{diameter_file := Primary, original_primary := Original}, Bootstrap, Store
        ) ->
            Result = opendsc_config:start_link(#{bootstrap => Bootstrap, store => Store}),
            case Result of
                {ok, Unexpected} -> ok = gen_server:stop(Unexpected);
                {error, _} -> ok
            end,
            ?assertMatch(
                {error, {invalid_manager_initial_state, #{reason := transport_unavailable}}},
                Result
            ),
            ?assertEqual(undefined, whereis(opendsc_config)),
            ?assertEqual({error, not_ready}, opendsc_config:snapshot()),
            ?assertEqual({ok, Original}, file:read_file(Primary))
        end)
    after
        ok = necto_diameter_sctp_params:test_availability(undefined),
        process_flag(trap_exit, PreviousTrap)
    end.

prepare_sctp_primary(Source, #{diameter_file := Primary} = Fixture, Bootstrap, Options) ->
    Candidate = with_test_users(sctp_runtime_document()),
    {ok, Operational, []} = opendsc_config:decode_operational(Candidate, #{
        primary_identity => maps:get(origin_host, Bootstrap)
    }),
    ?assertMatch({ok, _}, opendsc_config:prepare_snapshot(2, Operational, Bootstrap, undefined)),
    case Source of
        candidate ->
            {ok, Document} = opendsc_config_store:document(2, Operational),
            {ok, Store} = opendsc_config_store:prepare(Options),
            {ok, _} = opendsc_config_store:publish(Store, Document, [Document]),
            ok;
        seed ->
            ok = file:write_file(
                Primary,
                json:encode(Candidate)
            );
        primary ->
            {ok, Store} = opendsc_config_store:prepare(Options),
            {ok, Document} = opendsc_config_store:document(2, Operational),
            {ok, _} = opendsc_config_store:publish(Store, Document, [Document])
    end,
    {ok, Original} = file:read_file(Primary),
    Fixture#{original_primary => Original}.

sctp_runtime_document() ->
    (runtime_document([]))#{
        <<"peers">> => [(runtime_peer())#{<<"transport">> => <<"sctp">>}]
    }.

startup_seed_allocates_above_known_versions_test_() ->
    [
        {integer_to_list(Highest), fun() -> startup_seed_allocates_above_known_versions(Highest) end}
     || Highest <- [1, 9]
    ].

startup_seed_allocates_above_known_versions(Highest) ->
    Prepare = fun(
        #{diameter_file := Primary, config_state_dir := StateDir, last_known_good := Lkg} = Fixture,
        Bootstrap,
        Options
    ) ->
        _ = file:delete(Primary),
        _ = file:delete(Lkg),
        VersionsDir = filename:join(StateDir, "versions"),
        case file:list_dir(VersionsDir) of
            {ok, Names} ->
                lists:foreach(
                    fun(Name) ->
                        _ = file:delete(filename:join(VersionsDir, Name))
                    end,
                    Names
                );
            _ ->
                ok
        end,
        Candidate = with_test_users(runtime_document([runtime_route(<<"new-seed.example.net">>)])),
        {ok, Operational, []} = opendsc_config:decode_operational(Candidate, #{
            primary_identity => maps:get(origin_host, Bootstrap)
        }),
        CandidateVersion = Highest + 1,
        {ok, CandidateDocument} =
            opendsc_config_store:document(CandidateVersion, Operational),
        OrphanRealm =
            case Highest of
                1 -> <<"known-one.example.net">>;
                9 -> <<"orphan.example.net">>
            end,
        {ok, OrphanOperational, []} = opendsc_config:decode_operational(
            runtime_document([runtime_route(OrphanRealm)]),
            #{primary_identity => maps:get(origin_host, Bootstrap)}
        ),
        {ok, OrphanDocument} =
            opendsc_config_store:document(Highest, OrphanOperational),
        {ok, Store} = opendsc_config_store:prepare(Options),
        {ok, _} = opendsc_config_store:publish(
            Store,
            CandidateDocument,
            [CandidateDocument, OrphanDocument]
        ),
        Fixture
    end,
    candidate_first_recovery_fixture(Prepare, fun(
        #{diameter_file := Primary, last_known_good := LastKnownGood},
        Bootstrap,
        Store
    ) ->
        {ok, Pid} = opendsc_config:start_link(#{bootstrap => Bootstrap, store => Store}),
        try
            ok = opendsc_config:commit_boot(),
            Expected = Highest + 1,
            ?assertMatch(
                {ok, #{
                    version := Expected,
                    operational := #{routes := [#{realm := <<"new-seed.example.net">>}]}
                }},
                opendsc_config:snapshot()
            ),
            ?assertMatch(
                {ok, #{version := Expected, persisted := true}}, opendsc_config:confirm_start()
            ),
            ?assertMatch(
                {ok, #{
                    active_version := Expected,
                    persisted_version := Expected,
                    high_water_version := Expected,
                    pending := []
                }},
                opendsc_config:status()
            ),
            ?assertEqual(Expected, stored_version(Primary)),
            ?assertEqual(Expected, stored_version(LastKnownGood))
        after
            ok = gen_server:stop(Pid)
        end
    end).

startup_rejects_conflicting_recovery_version_test() ->
    PreviousTrap = process_flag(trap_exit, true),
    try
        Prepare = fun(#{last_known_good := LastKnownGood} = Fixture, Bootstrap, _) ->
            Different = runtime_document([runtime_route(<<"different.example.net">>)]),
            {ok, Operational, []} = opendsc_config:decode_operational(Different, #{
                primary_identity => maps:get(origin_host, Bootstrap)
            }),
            {ok, Document} = opendsc_config_store:document(1, Operational),
            Bytes = opendsc_config_store:canonical(Document),
            ok = file:write_file(LastKnownGood, Bytes),
            Fixture#{original_lkg => Bytes}
        end,
        with_recovery_fixture(Prepare, fun(
            #{last_known_good := LastKnownGood, original_lkg := Original}, Bootstrap, Store
        ) ->
            Start = opendsc_config:start_link(#{bootstrap => Bootstrap, store => Store}),
            case Start of
                {ok, UnexpectedPid} -> ok = gen_server:stop(UnexpectedPid);
                {error, _} -> ok
            end,
            ?assertEqual(
                {error, {invalid_manager_initial_state, version_content_alias}},
                Start
            ),
            ?assertEqual(undefined, whereis(opendsc_config)),
            ?assertEqual({error, not_ready}, opendsc_config:snapshot()),
            ?assertEqual({ok, Original}, file:read_file(LastKnownGood))
        end)
    after
        process_flag(trap_exit, PreviousTrap)
    end.

startup_retry_after_alarm_outage_preserves_durable_primary_test() ->
    Failure = atomics:new(1, []),
    ok = atomics:put(Failure, 1, 1),
    Hook = retry_write_hook(lkg, Failure, self()),
    opendsc_config_store:with_io_test_hook(Hook, fun() ->
        with_unconfirmed_manager(#{config_persist_retry_ms => 60000}, fun(
            #{diameter_file := Primary}
        ) ->
            with_alarm_unavailable(fun() ->
                ?assertMatch(
                    {error, {persistence_alarm_failed, unavailable, persistence_failed}},
                    opendsc_config:confirm_start()
                ),
                await_retry_write(lkg, 1),
                ?assertEqual(1, stored_version(Primary)),
                ?assertEqual({error, not_ready}, audited_apply(1, runtime_document([])))
            end),
            ?assertMatch({ok, #{version := 1, persisted := false}}, opendsc_config:confirm_start()),
            ?assertMatch(
                {ok, #{
                    active_version := 1,
                    persisted_version := 1,
                    pending := [last_known_good]
                }},
                opendsc_config:status()
            ),
            ?assertEqual([set_alarm], persistence_alarm_events()),
            Pid = whereis(opendsc_config),
            {Timer, Token} = retry_timer(Pid),
            ok = atomics:put(Failure, 1, 0),
            fire_retry(Pid, Timer, Token),
            await_retry_write(lkg, 1),
            ?assertMatch(
                {ok, #{active_version := 1, persisted_version := 1, pending := []}},
                opendsc_config:status()
            ),
            ?assertEqual([set_alarm, clear_alarm], persistence_alarm_events())
        end)
    end).

startup_retry_after_alarm_outage_retains_both_storage_obligations_test() ->
    Failure = atomics:new(1, []),
    ok = atomics:put(Failure, 1, 1),
    Hook = retry_write_hook([primary, lkg], Failure, self()),
    opendsc_config_store:with_io_test_hook(Hook, fun() ->
        with_unconfirmed_manager(#{config_persist_retry_ms => 60000}, fun(_Fixture) ->
            with_alarm_unavailable(fun() ->
                ?assertMatch(
                    {error, {persistence_alarm_failed, unavailable, persistence_failed}},
                    opendsc_config:confirm_start()
                ),
                await_retry_write(primary, 1),
                await_retry_write(lkg, 1)
            end),
            ?assertMatch({ok, #{version := 1, persisted := false}}, opendsc_config:confirm_start()),
            ?assertMatch(
                {ok, #{
                    active_version := 1,
                    persisted_version := undefined,
                    pending := [primary, last_known_good]
                }},
                opendsc_config:status()
            ),
            ?assertEqual([set_alarm], persistence_alarm_events()),
            Pid = whereis(opendsc_config),
            {Timer, Token} = retry_timer(Pid),
            ok = atomics:put(Failure, 1, 0),
            fire_retry(Pid, Timer, Token),
            await_retry_write(primary, 1),
            await_retry_write(lkg, 1),
            ?assertMatch(
                {ok, #{active_version := 1, persisted_version := 1, pending := []}},
                opendsc_config:status()
            ),
            ?assertEqual([set_alarm, clear_alarm], persistence_alarm_events())
        end)
    end).

recovery_retry_reports_repeated_alarm_outages_test() ->
    Failure = atomics:new(1, []),
    ok = atomics:put(Failure, 1, 1),
    Hook = retry_write_hook(lkg, Failure, self()),
    opendsc_config_store:with_io_test_hook(Hook, fun() ->
        with_runtime_manager(#{config_persist_retry_ms => 60000}, fun(_Fixture) ->
            with_config_log_capture(fun() ->
                await_retry_write(lkg, 1),
                InitialAlarms = persistence_alarm_events(),
                ?assertEqual([set_alarm], InitialAlarms),
                Pid = whereis(opendsc_config),
                {Timer1, Token1} = retry_timer(Pid),
                with_alarm_unavailable(fun() ->
                    fire_retry(Pid, Timer1, Token1),
                    await_retry_write(lkg, 1),
                    ?assertMatch({ok, #{pending := [last_known_good]}}, opendsc_config:status()),
                    ?assertEqual(
                        [<<"configuration_persistence_failed">>],
                        alarm_delivery_errors(captured_config_logs())
                    )
                end),
                {Timer2, Token2} = retry_timer(Pid),
                fire_retry(Pid, Timer2, Token2),
                await_retry_write(lkg, 1),
                ?assertMatch({ok, #{pending := [last_known_good]}}, opendsc_config:status()),
                ?assertEqual(InitialAlarms ++ [set_alarm], persistence_alarm_events()),
                _ = captured_config_logs(),
                {Timer3, Token3} = retry_timer(Pid),
                with_alarm_unavailable(fun() ->
                    fire_retry(Pid, Timer3, Token3),
                    await_retry_write(lkg, 1),
                    ?assertMatch({ok, #{pending := [last_known_good]}}, opendsc_config:status()),
                    ?assertEqual(
                        [<<"configuration_persistence_failed">>],
                        alarm_delivery_errors(captured_config_logs())
                    )
                end),
                ok = atomics:put(Failure, 1, 0),
                {Timer4, Token4} = retry_timer(Pid),
                fire_retry(Pid, Timer4, Token4),
                await_retry_write(lkg, 1),
                ?assertMatch({ok, #{pending := []}}, opendsc_config:status()),
                ?assertEqual(clear_alarm, lists:last(persistence_alarm_events()))
            end)
        end)
    end).

persistence_failure_boundaries_test_() ->
    [
        {
            atom_to_list(Kind) ++ "/" ++ atom_to_list(Step),
            {timeout, 10, fun() ->
                persistence_failure_boundary({Kind, Step}, VisibleVersion, FaultVersion)
            end}
        }
     || {{Kind, Step}, VisibleVersion, FaultVersion} <- [
            {{version, temporary_open}, 1, 2},
            {{version, directory_open}, 1, 2},
            {{version, directory_sync}, 1, 2},
            {{version, directory_close}, 1, 2},
            {{primary, temporary_open}, 1, 2},
            {{primary, write}, 1, 2},
            {{primary, sync}, 1, 2},
            {{primary, close}, 1, 2},
            {{primary, rename}, 1, 2},
            {{primary, directory_open}, 2, 2},
            {{primary, directory_sync}, 2, 2},
            {{primary, directory_close}, 2, 2},
            {{cleanup, delete}, 2, 1},
            {{cleanup, directory_open}, 2, 1},
            {{cleanup, directory_sync}, 2, 1},
            {{cleanup, directory_close}, 2, 1}
        ]
    ].

persistence_failure_boundary(Point, VisibleVersion, FaultVersion) ->
    Overrides = #{config_persist_retry_ms => 60000, config_history_limit => 1},
    with_runtime_manager(Overrides, fun(#{diameter_file := Primary}) ->
        with_config_log_capture(fun() ->
            _ = retry_writes(primary),
            Failure = atomics:new(1, []),
            ok = atomics:put(Failure, 1, 1),
            Hook = persistence_fault_hook(Point, Failure, self()),
            opendsc_config_store:with_io_test_hook(Hook, fun() ->
                InitialAlarms = persistence_alarm_events(),
                ?assertMatch(
                    {ok, #{version := 2, persisted := false}},
                    audited_apply(
                        1, runtime_document([runtime_route(<<"new.example.net">>)])
                    )
                ),
                ?assertEqual(FaultVersion, await_persistence_fault(Point)),
                ?assertMatch({ok, #{version := 2}}, opendsc_config:snapshot()),
                ExpectedPending =
                    case Point of
                        {version, _} -> [history, primary];
                        {cleanup, _} -> [cleanup];
                        _ -> [primary]
                    end,
                ExpectedReasons =
                    case Point of
                        {version, DirectoryStep} when
                            DirectoryStep =:= directory_open;
                            DirectoryStep =:= directory_sync;
                            DirectoryStep =:= directory_close
                        ->
                            #{history => durability_unknown, primary => blocked_by_history};
                        {version, _} ->
                            #{history => storage_failed, primary => blocked_by_history};
                        {cleanup, DirectoryStep} when
                            DirectoryStep =:= directory_open;
                            DirectoryStep =:= directory_sync;
                            DirectoryStep =:= directory_close
                        ->
                            #{cleanup => durability_unknown};
                        {cleanup, _} ->
                            #{cleanup => storage_failed};
                        {primary, DirectoryStep} when
                            DirectoryStep =:= directory_open;
                            DirectoryStep =:= directory_sync;
                            DirectoryStep =:= directory_close
                        ->
                            #{primary => durability_unknown};
                        _ ->
                            #{primary => storage_failed}
                    end,
                ?assertMatch(
                    {ok, #{
                        active_version := 2,
                        persisted_version := 1,
                        pending := ExpectedPending,
                        pending_reasons := ExpectedReasons
                    }},
                    opendsc_config:status()
                ),
                ?assertEqual(VisibleVersion, stored_version(Primary)),
                ?assertMatch(
                    {ok, #{
                        versions := [#{version := 2, persisted := false}],
                        last_known_good := #{available := true, version := 1}
                    }},
                    opendsc_config:history()
                ),
                ?assertEqual(InitialAlarms ++ [set_alarm], persistence_alarm_events()),
                PendingEvents = captured_config_logs(),
                ?assertEqual([2], event_versions(<<"config.applied">>, PendingEvents)),
                ?assertEqual([2], event_versions(<<"config.persistence_failed">>, PendingEvents)),
                ?assertEqual([], event_versions(<<"config.persisted">>, PendingEvents)),
                _ = retry_writes(primary),

                Pid = whereis(opendsc_config),
                case Point of
                    {version, directory_sync} ->
                        {RetryTimer, RetryToken} = retry_timer(Pid),
                        fire_retry(Pid, RetryTimer, RetryToken),
                        ?assertEqual(2, await_persistence_fault(Point)),
                        ?assertMatch(
                            {ok, #{
                                pending := [history, primary],
                                pending_reasons := #{
                                    history := durability_unknown,
                                    primary := blocked_by_history
                                }
                            }},
                            opendsc_config:status()
                        );
                    _ ->
                        ok
                end,
                {Timer, Token} = retry_timer(Pid),
                ok = atomics:put(Failure, 1, 0),
                fire_retry(Pid, Timer, Token),
                await_retry_write(primary, 2),
                ?assertMatch(
                    {ok, #{
                        active_version := 2,
                        persisted_version := 2,
                        high_water_version := 2,
                        pending := []
                    }},
                    opendsc_config:status()
                ),
                ?assertEqual(2, stored_version(Primary)),
                ?assertMatch(
                    {ok, #{versions := [#{version := 2, persisted := true}]}},
                    opendsc_config:history()
                ),
                ?assertEqual(clear_alarm, lists:last(persistence_alarm_events())),
                RetryEvents = captured_config_logs(),
                ?assertEqual([], event_versions(<<"config.applied">>, RetryEvents)),
                ?assertEqual([2], event_versions(<<"config.persisted">>, RetryEvents))
            end)
        end)
    end).

publication_pending_status_tracks_newer_changes_test() ->
    Overrides = #{config_persist_retry_ms => 60000, config_history_limit => 1},
    with_runtime_manager(Overrides, fun(#{diameter_file := Primary}) ->
        with_config_log_capture(fun() ->
            _ = retry_writes(primary),
            Failure = atomics:new(1, []),
            ok = atomics:put(Failure, 1, 1),
            Parent = self(),
            Hook = fun(Point, Version) ->
                case Point of
                    {primary, temporary_open} -> Parent ! {retry_write, primary, Version};
                    _ -> ok
                end,
                case {Point, atomics:get(Failure, 1)} of
                    {{cleanup, delete}, Mode} when Mode > 0 -> {return, {error, eio}};
                    {{version, write}, 2} -> {return, {error, enospc}};
                    {{primary, temporary_open}, 3} -> {return, {error, eio}};
                    _ -> continue
                end
            end,
            opendsc_config_store:with_io_test_hook(Hook, fun() ->
                InitialAlarms = persistence_alarm_events(),
                ?assertMatch(
                    {ok, #{version := 2, persisted := false}},
                    audited_apply(1, runtime_document([runtime_route(<<"a.example.net">>)]))
                ),
                ?assertEqual([2], retry_writes(primary)),
                ?assertEqual(2, stored_version(Primary)),
                ?assertMatch(
                    {ok, #{
                        active_version := 2,
                        persisted_version := 1,
                        pending := [cleanup],
                        pending_reasons := #{cleanup := storage_failed}
                    }},
                    opendsc_config:status()
                ),

                ok = atomics:put(Failure, 1, 2),
                ?assertMatch(
                    {ok, #{version := 3, persisted := false}},
                    audited_apply(2, runtime_document([runtime_route(<<"b.example.net">>)]))
                ),
                ?assertEqual([], retry_writes(primary)),
                ?assertEqual(2, stored_version(Primary)),
                ?assertMatch(
                    {ok, #{
                        active_version := 3,
                        persisted_version := 1,
                        pending := [history, primary, cleanup],
                        pending_reasons := #{
                            history := storage_failed,
                            primary := blocked_by_history,
                            cleanup := storage_failed
                        }
                    }},
                    opendsc_config:status()
                ),
                ?assertEqual(InitialAlarms ++ [set_alarm, set_alarm], persistence_alarm_events()),

                Pid = whereis(opendsc_config),
                {Timer1, Token1} = retry_timer(Pid),
                ok = atomics:put(Failure, 1, 3),
                fire_retry(Pid, Timer1, Token1),
                await_retry_write(primary, 3),
                ?assertMatch(
                    {ok, #{
                        active_version := 3,
                        persisted_version := 1,
                        pending := [primary, cleanup],
                        pending_reasons := #{primary := storage_failed, cleanup := storage_failed}
                    }},
                    opendsc_config:status()
                ),
                ?assertEqual(2, stored_version(Primary)),

                {Timer2, Token2} = retry_timer(Pid),
                ok = atomics:put(Failure, 1, 1),
                fire_retry(Pid, Timer2, Token2),
                await_retry_write(primary, 3),
                ?assertMatch(
                    {ok, #{
                        active_version := 3,
                        persisted_version := 1,
                        pending := [cleanup],
                        pending_reasons := #{cleanup := storage_failed}
                    }},
                    opendsc_config:status()
                ),
                ?assertEqual(3, stored_version(Primary)),
                ?assertEqual(
                    InitialAlarms ++ [set_alarm, set_alarm, set_alarm, set_alarm],
                    persistence_alarm_events()
                ),

                {Timer3, Token3} = retry_timer(Pid),
                ok = atomics:put(Failure, 1, 0),
                fire_retry(Pid, Timer3, Token3),
                await_retry_write(primary, 3),
                {ok, #{
                    active_version := 3,
                    persisted_version := 3,
                    pending := [],
                    pending_reasons := FinalReasons
                }} = opendsc_config:status(),
                ?assertEqual(#{}, FinalReasons),
                ?assertEqual(clear_alarm, lists:last(persistence_alarm_events())),
                Events = captured_config_logs(),
                ?assertEqual([2, 3], event_versions(<<"config.applied">>, Events)),
                ?assertEqual([3], event_versions(<<"config.persisted">>, Events))
            end)
        end)
    end).

primary_sync_uncertainty_survives_newer_failures_test() ->
    with_runtime_manager(#{config_persist_retry_ms => 60000}, fun(#{diameter_file := Primary}) ->
        _ = retry_writes(primary),
        Failure = atomics:new(1, []),
        ok = atomics:put(Failure, 1, 1),
        Parent = self(),
        Hook = fun(Point, Version) ->
            case Point of
                {primary, temporary_open} -> Parent ! {retry_write, primary, Version};
                _ -> ok
            end,
            case {Point, atomics:get(Failure, 1), Version} of
                {{primary, directory_sync}, 1, 2} -> {return, {error, eio}};
                {{version, temporary_open}, 2, 3} -> {return, {error, enospc}};
                {{primary, temporary_open}, 3, 3} -> {return, {error, eio}};
                _ -> continue
            end
        end,
        opendsc_config_store:with_io_test_hook(Hook, fun() ->
            ?assertMatch(
                {ok, #{version := 2, persisted := false}},
                audited_apply(1, runtime_document([]))
            ),
            ?assertEqual([2], retry_writes(primary)),
            ?assertEqual(2, stored_version(Primary)),
            ?assertMatch(
                {ok, #{
                    persisted_version := 1,
                    pending := [primary],
                    pending_reasons := #{primary := durability_unknown}
                }},
                opendsc_config:status()
            ),
            ok = atomics:put(Failure, 1, 2),
            ?assertMatch(
                {ok, #{version := 3, persisted := false}},
                audited_apply(2, runtime_document([]))
            ),
            ?assertEqual(2, stored_version(Primary)),
            ?assertMatch(
                {ok, #{
                    active_version := 3,
                    persisted_version := 1,
                    pending := [history, primary],
                    pending_reasons := #{
                        history := storage_failed,
                        primary := durability_unknown
                    }
                }},
                opendsc_config:status()
            ),

            Pid = whereis(opendsc_config),
            {Timer1, Token1} = retry_timer(Pid),
            ok = atomics:put(Failure, 1, 3),
            fire_retry(Pid, Timer1, Token1),
            await_retry_write(primary, 3),
            ?assertMatch(
                {ok, #{
                    persisted_version := 1,
                    pending := [primary],
                    pending_reasons := #{primary := durability_unknown}
                }},
                opendsc_config:status()
            ),
            ?assertEqual(2, stored_version(Primary)),

            {Timer2, Token2} = retry_timer(Pid),
            ok = atomics:put(Failure, 1, 0),
            fire_retry(Pid, Timer2, Token2),
            await_retry_write(primary, 3),
            ?assertMatch(
                {ok, #{persisted_version := 3, pending := []}}, opendsc_config:status()
            ),
            ?assertEqual(3, stored_version(Primary)),
            ?assertEqual(clear_alarm, lists:last(persistence_alarm_events()))
        end)
    end).

history_sync_uncertainty_survives_newer_failures_test() ->
    Overrides = #{config_persist_retry_ms => 60000, config_history_limit => 2},
    with_runtime_manager(Overrides, fun(#{diameter_file := Primary}) ->
        _ = retry_writes(primary),
        Failure = atomics:new(1, []),
        ok = atomics:put(Failure, 1, 1),
        Parent = self(),
        Hook = fun(Point, Version) ->
            case Point of
                {primary, temporary_open} -> Parent ! {retry_write, primary, Version};
                _ -> ok
            end,
            case {Point, atomics:get(Failure, 1), Version} of
                {{version, directory_sync}, 1, 2} -> {return, {error, eio}};
                {{version, temporary_open}, 2, 3} -> {return, {error, enospc}};
                {{primary, temporary_open}, 3, 3} -> {return, {error, eio}};
                _ -> continue
            end
        end,
        opendsc_config_store:with_io_test_hook(Hook, fun() ->
            ?assertMatch(
                {ok, #{version := 2, persisted := false}},
                audited_apply(1, runtime_document([]))
            ),
            ?assertEqual([], retry_writes(primary)),
            ok = atomics:put(Failure, 1, 2),
            ?assertMatch(
                {ok, #{version := 3, persisted := false}},
                audited_apply(2, runtime_document([]))
            ),
            ?assertEqual(1, stored_version(Primary)),
            ?assertMatch(
                {ok, #{
                    persisted_version := 1,
                    pending := [history, primary],
                    pending_reasons := #{
                        history := durability_unknown,
                        primary := blocked_by_history
                    }
                }},
                opendsc_config:status()
            ),
            Pid = whereis(opendsc_config),
            {Timer1, Token1} = retry_timer(Pid),
            ok = atomics:put(Failure, 1, 3),
            fire_retry(Pid, Timer1, Token1),
            await_retry_write(primary, 3),
            ?assertMatch(
                {ok, #{
                    persisted_version := 1,
                    pending := [primary],
                    pending_reasons := #{primary := storage_failed}
                }},
                opendsc_config:status()
            ),
            {Timer2, Token2} = retry_timer(Pid),
            ok = atomics:put(Failure, 1, 0),
            fire_retry(Pid, Timer2, Token2),
            await_retry_write(primary, 3),
            ?assertMatch(
                {ok, #{persisted_version := 3, pending := []}}, opendsc_config:status()
            ),
            ?assertEqual(3, stored_version(Primary))
        end)
    end).

temporary_cleanup_failure_remains_pending_test() ->
    with_runtime_manager(#{config_persist_retry_ms => 60000}, fun(#{diameter_file := Primary}) ->
        _ = retry_writes(primary),
        Failure = atomics:new(1, []),
        ok = atomics:put(Failure, 1, 1),
        Parent = self(),
        Hook = fun(Point, Version) ->
            case Point of
                {primary, temporary_open} -> Parent ! {retry_write, primary, Version};
                {primary, temporary_delete} -> Parent ! {temporary_delete, primary, Version};
                _ -> ok
            end,
            case {Point, atomics:get(Failure, 1)} of
                {{primary, write}, 1} -> {return, {error, enospc}};
                {{primary, temporary_delete}, Mode} when Mode > 0 -> {return, {error, eio}};
                _ -> continue
            end
        end,
        opendsc_config_store:with_io_test_hook(Hook, fun() ->
            ?assertMatch(
                {ok, #{version := 2, persisted := false}},
                audited_apply(1, runtime_document([]))
            ),
            ?assertEqual([2], retry_writes(primary)),
            Temporary = temporary_paths(Primary, primary),
            ?assertMatch([_], Temporary),
            ?assertMatch(
                {ok, #{
                    persisted_version := 1,
                    pending := [primary, cleanup],
                    pending_reasons := #{primary := storage_failed, cleanup := storage_failed}
                }},
                opendsc_config:status()
            ),
            receive
                {temporary_delete, primary, 2} -> ok
            after 1000 -> error(temporary_cleanup_not_attempted)
            end,

            Pid = whereis(opendsc_config),
            {Timer1, Token1} = retry_timer(Pid),
            ok = atomics:put(Failure, 1, 2),
            fire_retry(Pid, Timer1, Token1),
            receive
                {temporary_delete, primary, 2} -> ok
            after 1000 -> error(temporary_cleanup_retry_not_attempted)
            end,
            ?assertMatch(
                {ok, #{persisted_version := 1, pending := [primary, cleanup]}},
                opendsc_config:status()
            ),
            ?assertEqual([], retry_writes(primary)),

            {Timer2, Token2} = retry_timer(Pid),
            ok = atomics:put(Failure, 1, 0),
            fire_retry(Pid, Timer2, Token2),
            await_retry_write(primary, 2),
            ?assertMatch(
                {ok, #{persisted_version := 2, pending := []}}, opendsc_config:status()
            ),
            [TemporaryPath] = Temporary,
            ?assertEqual({error, enoent}, file:read_file(TemporaryPath)),
            ?assertEqual(clear_alarm, lists:last(persistence_alarm_events()))
        end)
    end).

temporary_cleanup_refuses_replaced_file_test() ->
    with_runtime_manager(#{config_persist_retry_ms => 60000}, fun(#{diameter_file := Primary}) ->
        Failure = atomics:new(1, []),
        ok = atomics:put(Failure, 1, 1),
        Parent = self(),
        Tag = make_ref(),
        Hook = fun(Point, Version) ->
            case Point of
                {primary, temporary_check} -> Parent ! {Tag, check, Version};
                {primary, temporary_open} -> Parent ! {retry_write, primary, Version};
                _ -> ok
            end,
            case {Point, atomics:get(Failure, 1)} of
                {{primary, write}, 1} -> {return, {error, enospc}};
                {{primary, temporary_delete}, 1} -> {return, {error, eio}};
                _ -> continue
            end
        end,
        opendsc_config_store:with_io_test_hook(Hook, fun() ->
            ?assertMatch(
                {ok, #{version := 2, persisted := false}},
                audited_apply(1, runtime_document([]))
            ),
            _ = retry_writes(primary),
            receive
                {Tag, check, 2} -> ok
            after 1000 -> error(temporary_check_not_attempted)
            end,
            [Temporary] = temporary_paths(Primary, primary),
            Saved = Temporary ++ ".saved",
            ok = file:rename(Temporary, Saved),
            ok = file:write_file(Temporary, <<"operator-owned">>, [exclusive]),
            ok = file:change_mode(Temporary, 8#600),
            try
                Pid = whereis(opendsc_config),
                {Timer1, Token1} = retry_timer(Pid),
                ok = atomics:put(Failure, 1, 0),
                fire_retry(Pid, Timer1, Token1),
                receive
                    {Tag, check, 2} -> ok
                after 1000 -> error(replaced_temporary_not_checked)
                end,
                ?assertMatch(
                    {ok, #{persisted_version := 1, pending := [primary, cleanup]}},
                    opendsc_config:status()
                ),
                ?assertEqual({ok, <<"operator-owned">>}, file:read_file(Temporary)),
                ?assertEqual([], retry_writes(primary)),

                ok = file:delete(Temporary),
                ok = file:rename(Saved, Temporary),
                {Timer2, Token2} = retry_timer(Pid),
                fire_retry(Pid, Timer2, Token2),
                await_retry_write(primary, 2),
                ?assertMatch(
                    {ok, #{persisted_version := 2, pending := []}}, opendsc_config:status()
                ),
                ?assertEqual({error, enoent}, file:read_file(Temporary))
            after
                case file:read_file_info(Saved) of
                    {ok, _} ->
                        ok = file:delete(Temporary),
                        ok = file:rename(Saved, Temporary);
                    {error, enoent} ->
                        ok
                end
            end
        end)
    end).

temporary_cleanup_sync_uncertainty_is_retried_test() ->
    with_runtime_manager(#{config_persist_retry_ms => 60000}, fun(#{diameter_file := Primary}) ->
        _ = retry_writes(primary),
        Failure = atomics:new(1, []),
        ok = atomics:put(Failure, 1, 1),
        Parent = self(),
        Tag = make_ref(),
        Hook = fun(Point, Version) ->
            case Point of
                {primary, temporary_cleanup_sync} -> Parent ! {Tag, sync, Version};
                {primary, temporary_open} -> Parent ! {retry_write, primary, Version};
                _ -> ok
            end,
            case {Point, atomics:get(Failure, 1)} of
                {{primary, write}, 1} ->
                    {return, {error, enospc}};
                {{primary, temporary_cleanup_sync}, Mode} when Mode > 0 ->
                    {return, {error, eio}};
                _ ->
                    continue
            end
        end,
        opendsc_config_store:with_io_test_hook(Hook, fun() ->
            ?assertMatch(
                {ok, #{version := 2, persisted := false}},
                audited_apply(1, runtime_document([]))
            ),
            _ = retry_writes(primary),
            receive
                {Tag, sync, 2} -> ok
            after 1000 -> error(temporary_cleanup_sync_not_attempted)
            end,
            ?assertEqual([], temporary_paths(Primary, primary)),
            ?assertMatch(
                {ok, #{
                    persisted_version := 1,
                    pending := [primary, cleanup],
                    pending_reasons := #{primary := storage_failed, cleanup := durability_unknown}
                }},
                opendsc_config:status()
            ),
            Pid = whereis(opendsc_config),
            {Timer1, Token1} = retry_timer(Pid),
            ok = atomics:put(Failure, 1, 2),
            fire_retry(Pid, Timer1, Token1),
            receive
                {Tag, sync, 2} -> ok
            after 1000 -> error(temporary_cleanup_sync_not_retried)
            end,
            ?assertMatch(
                {ok, #{
                    pending := [primary, cleanup],
                    pending_reasons := #{cleanup := durability_unknown}
                }},
                opendsc_config:status()
            ),
            ?assertEqual([], retry_writes(primary)),
            {Timer2, Token2} = retry_timer(Pid),
            ok = atomics:put(Failure, 1, 0),
            fire_retry(Pid, Timer2, Token2),
            await_retry_write(primary, 2),
            ?assertMatch(
                {ok, #{persisted_version := 2, pending := []}}, opendsc_config:status()
            )
        end)
    end).

retention_and_temporary_cleanup_share_one_truthful_status_test() ->
    Overrides = #{config_persist_retry_ms => 60000, config_history_limit => 1},
    with_runtime_manager(Overrides, fun(_Fixture) ->
        Failure = atomics:new(1, []),
        ok = atomics:put(Failure, 1, 1),
        Parent = self(),
        Tag = make_ref(),
        Hook = fun(Point, Version) ->
            case Point of
                {primary, temporary_open} -> Parent ! {retry_write, primary, Version};
                {primary, temporary_cleanup_sync} -> Parent ! {Tag, sync, Version};
                _ -> ok
            end,
            case {Point, atomics:get(Failure, 1)} of
                {{cleanup, delete}, Mode} when Mode > 0 -> {return, {error, eio}};
                {{primary, write}, 2} ->
                    {return, {error, enospc}};
                {{primary, temporary_cleanup_sync}, Mode} when Mode =:= 2; Mode =:= 3 ->
                    {return, {error, eio}};
                _ ->
                    continue
            end
        end,
        opendsc_config_store:with_io_test_hook(Hook, fun() ->
            with_config_log_capture(fun() ->
                ?assertMatch(
                    {ok, #{version := 2, persisted := false}},
                    audited_apply(1, runtime_document([]))
                ),
                ?assertEqual([2], retry_writes(primary)),
                ?assertMatch(
                    {ok, #{
                        persisted_version := 1,
                        pending := [cleanup],
                        pending_reasons := #{cleanup := storage_failed}
                    }},
                    opendsc_config:status()
                ),
                ok = atomics:put(Failure, 1, 2),
                ?assertMatch(
                    {ok, #{version := 3, persisted := false}},
                    audited_apply(2, runtime_document([]))
                ),
                ?assertEqual([3], retry_writes(primary)),
                receive
                    {Tag, sync, 3} -> ok
                after 1000 -> error(temporary_cleanup_sync_not_attempted)
                end,
                ?assertMatch(
                    {ok, #{
                        persisted_version := 1,
                        pending := [primary, cleanup],
                        pending_reasons := #{
                            primary := storage_failed, cleanup := durability_unknown
                        }
                    }},
                    opendsc_config:status()
                ),
                ?assertEqual([], event_versions(<<"config.persisted">>, captured_config_logs())),

                Pid = whereis(opendsc_config),
                {Timer1, Token1} = retry_timer(Pid),
                ok = atomics:put(Failure, 1, 3),
                fire_retry(Pid, Timer1, Token1),
                receive
                    {Tag, sync, 3} -> ok
                after 1000 -> error(temporary_cleanup_sync_not_retried)
                end,
                ?assertMatch(
                    {ok, #{
                        pending := [primary, cleanup],
                        pending_reasons := #{
                            cleanup := durability_unknown
                        }
                    }},
                    opendsc_config:status()
                ),
                ?assertEqual([], retry_writes(primary)),
                {Timer2, Token2} = retry_timer(Pid),
                ok = atomics:put(Failure, 1, 4),
                fire_retry(Pid, Timer2, Token2),
                receive
                    {Tag, sync, 3} -> ok
                after 1000 -> error(temporary_cleanup_sync_not_completed)
                end,
                await_retry_write(primary, 3),
                ?assertMatch(
                    {ok, #{
                        persisted_version := 1,
                        pending := [cleanup],
                        pending_reasons := #{cleanup := storage_failed}
                    }},
                    opendsc_config:status()
                ),
                ?assertEqual([], event_versions(<<"config.persisted">>, captured_config_logs())),
                {Timer3, Token3} = retry_timer(Pid),
                ok = atomics:put(Failure, 1, 0),
                fire_retry(Pid, Timer3, Token3),
                await_retry_write(primary, 3),
                ?assertMatch(
                    {ok, #{persisted_version := 3, pending := []}}, opendsc_config:status()
                ),
                ?assertEqual([3], event_versions(<<"config.persisted">>, captured_config_logs()))
            end)
        end)
    end).

temporary_cleanup_is_recovered_after_restart_test() ->
    with_runtime_manager(#{config_persist_retry_ms => 60000}, fun(
        #{directory := Directory, diameter_file := Primary, config_state_dir := StateDir}
    ) ->
        Failure = atomics:new(1, []),
        ok = atomics:put(Failure, 1, 1),
        Parent = self(),
        Tag = make_ref(),
        Hook = fun(Point, Version) ->
            case Point of
                {primary, temporary_delete} -> Parent ! {Tag, delete, Version};
                {primary, temporary_open} -> Parent ! {retry_write, primary, Version};
                _ -> ok
            end,
            case {Point, atomics:get(Failure, 1)} of
                {{primary, write}, 1} -> {return, {error, enospc}};
                {{primary, temporary_delete}, Mode} when Mode > 0 -> {return, {error, eio}};
                _ -> continue
            end
        end,
        opendsc_config_store:with_io_test_hook(Hook, fun() ->
            Pid = whereis(opendsc_config),
            Bootstrap = maps:get(bootstrap, sys:get_state(Pid)),
            {ok, Original} = file:read_file(Primary),
            ?assertMatch(
                {ok, #{version := 2, persisted := false}},
                audited_apply(1, runtime_document([]))
            ),
            _ = retry_writes(primary),
            receive
                {Tag, delete, 2} -> ok
            after 1000 -> error(temporary_cleanup_not_attempted)
            end,
            [Temporary] = temporary_paths(Primary, primary),
            ok = gen_server:stop(Pid),
            {ok, Store} = opendsc_config_store:prepare(#{
                diameter_file => Primary,
                config_state_dir => StateDir,
                release_root => filename:join(Directory, "release")
            }),
            {ok, Restarted} = opendsc_config:start_link(#{bootstrap => Bootstrap, store => Store}),
            try
                ok = opendsc_config:commit_boot(),
                ?assertMatch(
                    {ok, #{version := 1, persisted := false}}, opendsc_config:confirm_start()
                ),
                ?assertEqual({ok, Original}, file:read_file(Primary)),
                ?assertMatch(
                    {ok, #{
                        active_version := 1,
                        persisted_version := 1,
                        pending := [cleanup],
                        pending_reasons := #{cleanup := storage_failed}
                    }},
                    opendsc_config:status()
                ),
                {Timer1, Token1} = retry_timer(Restarted),
                ok = atomics:put(Failure, 1, 2),
                fire_retry(Restarted, Timer1, Token1),
                receive
                    {Tag, delete, 0} -> ok
                after 1000 -> error(recovered_temporary_cleanup_not_attempted)
                end,
                ?assertMatch({ok, #{pending := [cleanup]}}, opendsc_config:status()),
                ?assertEqual([], retry_writes(primary)),
                ?assertEqual({ok, Original}, file:read_file(Primary)),
                {Timer2, Token2} = retry_timer(Restarted),
                ok = atomics:put(Failure, 1, 0),
                fire_retry(Restarted, Timer2, Token2),
                receive
                    {Tag, delete, 0} -> ok
                after 1000 -> error(recovered_temporary_cleanup_not_retried)
                end,
                ?assertMatch({ok, #{pending := []}}, opendsc_config:status()),
                ?assertEqual({error, enoent}, file:read_file(Temporary)),
                ?assertEqual({ok, Original}, file:read_file(Primary)),
                ?assertEqual(clear_alarm, lists:last(persistence_alarm_events()))
            after
                ok = gen_server:stop(Restarted)
            end
        end)
    end).

restart_does_not_acknowledge_unconfirmed_directory_test_() ->
    [
        {atom_to_list(Kind), fun() -> restart_does_not_acknowledge_unconfirmed_directory(Kind) end}
     || Kind <- [version, primary]
    ].

restart_does_not_acknowledge_unconfirmed_directory(Kind) ->
    with_runtime_manager(#{config_persist_retry_ms => 60000}, fun(
        #{directory := Directory, diameter_file := Primary, config_state_dir := StateDir}
    ) ->
        Failure = atomics:new(1, []),
        ok = atomics:put(Failure, 1, 1),
        Parent = self(),
        Tag = make_ref(),
        Hook = fun(Point, Version) ->
            case Point of
                {primary, temporary_open} -> Parent ! {retry_write, primary, Version};
                {Kind, temporary_cleanup_sync} -> Parent ! {Tag, retry_sync, Version};
                _ -> ok
            end,
            case {Point, atomics:get(Failure, 1)} of
                {{primary, directory_sync}, 1} -> {return, {error, eio}};
                {{Kind, startup_directory_sync}, 2} -> {return, {error, eio}};
                {{Kind, temporary_cleanup_sync}, 2} -> {return, {error, eio}};
                _ -> continue
            end
        end,
        opendsc_config_store:with_io_test_hook(Hook, fun() ->
            Pid = whereis(opendsc_config),
            Bootstrap = maps:get(bootstrap, sys:get_state(Pid)),
            ?assertMatch(
                {ok, #{version := 2, persisted := false}},
                audited_apply(1, runtime_document([]))
            ),
            ?assertEqual([2], retry_writes(primary)),
            ?assertMatch(
                {ok, #{
                    persisted_version := 1,
                    pending_reasons := #{
                        primary := durability_unknown
                    }
                }},
                opendsc_config:status()
            ),
            ?assertEqual(2, stored_version(Primary)),
            ok = gen_server:stop(Pid),
            ok = atomics:put(Failure, 1, 2),
            {ok, Store} = opendsc_config_store:prepare(#{
                diameter_file => Primary,
                config_state_dir => StateDir,
                release_root => filename:join(Directory, "release")
            }),
            {ok, Restarted} = opendsc_config:start_link(#{bootstrap => Bootstrap, store => Store}),
            try
                with_config_log_capture(fun() ->
                    ok = opendsc_config:commit_boot(),
                    ?assertMatch(
                        {ok, #{version := 2, persisted := false}}, opendsc_config:confirm_start()
                    ),
                    {ExpectedPending, ExpectedReasons} =
                        case Kind of
                            version ->
                                {[history, primary, cleanup], #{
                                    history => durability_unknown,
                                    primary => blocked_by_history,
                                    cleanup => durability_unknown
                                }};
                            primary ->
                                {[primary, cleanup], #{
                                    primary => durability_unknown, cleanup => durability_unknown
                                }}
                        end,
                    {ok, InitialStatus} = opendsc_config:status(),
                    ?assertMatch(
                        #{
                            source := primary,
                            active_version := 2,
                            persisted_version := undefined
                        },
                        InitialStatus
                    ),
                    ?assertEqual(ExpectedPending, maps:get(pending, InitialStatus)),
                    ?assertEqual(ExpectedReasons, maps:get(pending_reasons, InitialStatus)),
                    ?assertEqual(
                        [], event_versions(<<"config.persisted">>, captured_config_logs())
                    ),
                    {Timer1, Token1} = retry_timer(Restarted),
                    fire_retry(Restarted, Timer1, Token1),
                    receive
                        {Tag, retry_sync, 0} -> ok
                    after 1000 -> error(startup_directory_sync_not_retried)
                    end,
                    ?assertMatch(
                        {ok, #{persisted_version := undefined, pending := ExpectedPending}},
                        opendsc_config:status()
                    ),
                    ?assertEqual([], retry_writes(primary)),
                    {Timer2, Token2} = retry_timer(Restarted),
                    ok = atomics:put(Failure, 1, 0),
                    fire_retry(Restarted, Timer2, Token2),
                    await_retry_write(primary, 2),
                    ?assertMatch(
                        {ok, #{persisted_version := 2, pending := []}}, opendsc_config:status()
                    ),
                    ?assertEqual(
                        [2], event_versions(<<"config.persisted">>, captured_config_logs())
                    )
                end)
            after
                ok = gen_server:stop(Restarted)
            end
        end)
    end).

restart_recovers_uncertain_temporary_deletion_test() ->
    with_runtime_manager(#{config_persist_retry_ms => 60000}, fun(
        #{directory := Directory, diameter_file := Primary, config_state_dir := StateDir}
    ) ->
        Failure = atomics:new(1, []),
        ok = atomics:put(Failure, 1, 1),
        Parent = self(),
        Tag = make_ref(),
        Hook = fun(Point, Version) ->
            case Point of
                {primary, temporary_open} -> Parent ! {retry_write, primary, Version};
                {primary, temporary_cleanup_sync} -> Parent ! {Tag, retry_sync, Version};
                _ -> ok
            end,
            case {Point, atomics:get(Failure, 1)} of
                {{primary, write}, 1} ->
                    {return, {error, enospc}};
                {{primary, startup_directory_sync}, 2} ->
                    {return, {error, eio}};
                {{primary, temporary_cleanup_sync}, Mode} when Mode > 0 ->
                    {return, {error, eio}};
                _ ->
                    continue
            end
        end,
        opendsc_config_store:with_io_test_hook(Hook, fun() ->
            Pid = whereis(opendsc_config),
            Bootstrap = maps:get(bootstrap, sys:get_state(Pid)),
            {ok, Original} = file:read_file(Primary),
            ?assertMatch(
                {ok, #{version := 2, persisted := false}},
                audited_apply(1, runtime_document([]))
            ),
            ?assertEqual([2], retry_writes(primary)),
            receive
                {Tag, retry_sync, 2} -> ok
            after 1000 -> error(temporary_deletion_sync_not_attempted)
            end,
            ?assertEqual([], temporary_paths(Primary, primary)),
            ?assertMatch(
                {ok, #{pending_reasons := #{cleanup := durability_unknown}}},
                opendsc_config:status()
            ),
            ok = gen_server:stop(Pid),
            ok = atomics:put(Failure, 1, 2),
            {ok, Store} = opendsc_config_store:prepare(#{
                diameter_file => Primary,
                config_state_dir => StateDir,
                release_root => filename:join(Directory, "release")
            }),
            {ok, Restarted} = opendsc_config:start_link(#{bootstrap => Bootstrap, store => Store}),
            try
                ok = opendsc_config:commit_boot(),
                ?assertMatch(
                    {ok, #{version := 1, persisted := false}}, opendsc_config:confirm_start()
                ),
                ?assertMatch(
                    {ok, #{
                        active_version := 1,
                        high_water_version := 2,
                        persisted_version := undefined,
                        pending := [primary, cleanup],
                        pending_reasons := #{cleanup := durability_unknown}
                    }},
                    opendsc_config:status()
                ),
                ?assertEqual({ok, Original}, file:read_file(Primary)),
                {Timer1, Token1} = retry_timer(Restarted),
                fire_retry(Restarted, Timer1, Token1),
                receive
                    {Tag, retry_sync, 0} -> ok
                after 1000 -> error(restarted_temporary_sync_not_retried)
                end,
                ?assertMatch({ok, #{pending := [primary, cleanup]}}, opendsc_config:status()),
                ?assertEqual([], retry_writes(primary)),
                {Timer2, Token2} = retry_timer(Restarted),
                ok = atomics:put(Failure, 1, 0),
                fire_retry(Restarted, Timer2, Token2),
                await_retry_write(primary, 1),
                ?assertMatch(
                    {ok, #{active_version := 1, persisted_version := 1, pending := []}},
                    opendsc_config:status()
                ),
                ?assertEqual({ok, Original}, file:read_file(Primary))
            after
                ok = gen_server:stop(Restarted)
            end
        end)
    end).

restart_recovers_unfinished_retention_cleanup_test() ->
    Overrides = #{config_persist_retry_ms => 60000, config_history_limit => 1},
    with_runtime_manager(Overrides, fun(
        #{directory := Directory, diameter_file := Primary, config_state_dir := StateDir}
    ) ->
        Failure = atomics:new(1, []),
        ok = atomics:put(Failure, 1, 1),
        Parent = self(),
        Hook = fun(Point, Version) ->
            case Point of
                {primary, temporary_open} -> Parent ! {retry_write, primary, Version};
                _ -> ok
            end,
            case {Point, atomics:get(Failure, 1)} of
                {{cleanup, delete}, 1} -> {return, {error, eio}};
                _ -> continue
            end
        end,
        opendsc_config_store:with_io_test_hook(Hook, fun() ->
            Pid = whereis(opendsc_config),
            Bootstrap = maps:get(bootstrap, sys:get_state(Pid)),
            ?assertMatch(
                {ok, #{version := 2, persisted := false}},
                audited_apply(1, runtime_document([]))
            ),
            ?assertEqual([2], retry_writes(primary)),
            ?assertEqual(2, stored_version(Primary)),
            Obsolete = filename:join([StateDir, "versions", "1.json"]),
            ?assertMatch({ok, _}, file:read_file(Obsolete)),
            ok = gen_server:stop(Pid),
            {ok, Store} = opendsc_config_store:prepare(#{
                diameter_file => Primary,
                config_state_dir => StateDir,
                release_root => filename:join(Directory, "release")
            }),
            {ok, Restarted} = opendsc_config:start_link(#{bootstrap => Bootstrap, store => Store}),
            try
                with_config_log_capture(fun() ->
                    ok = opendsc_config:commit_boot(),
                    ?assertMatch(
                        {ok, #{version := 2, persisted := false}}, opendsc_config:confirm_start()
                    ),
                    ?assertMatch(
                        {ok, #{
                            active_version := 2,
                            persisted_version := undefined,
                            pending := [cleanup],
                            pending_reasons := #{cleanup := storage_failed}
                        }},
                        opendsc_config:status()
                    ),
                    ?assertEqual(
                        [], event_versions(<<"config.persisted">>, captured_config_logs())
                    ),
                    {Timer1, Token1} = retry_timer(Restarted),
                    fire_retry(Restarted, Timer1, Token1),
                    await_retry_write(primary, 2),
                    ?assertMatch(
                        {ok, #{persisted_version := undefined, pending := [cleanup]}},
                        opendsc_config:status()
                    ),
                    ?assertMatch({ok, _}, file:read_file(Obsolete)),
                    {Timer2, Token2} = retry_timer(Restarted),
                    ok = atomics:put(Failure, 1, 0),
                    fire_retry(Restarted, Timer2, Token2),
                    await_retry_write(primary, 2),
                    ?assertMatch(
                        {ok, #{persisted_version := 2, pending := []}}, opendsc_config:status()
                    ),
                    ?assertEqual({error, enoent}, file:read_file(Obsolete)),
                    ?assertEqual(
                        [2], event_versions(<<"config.persisted">>, captured_config_logs())
                    ),
                    ?assertEqual(clear_alarm, lists:last(persistence_alarm_events()))
                end)
            after
                ok = gen_server:stop(Restarted)
            end
        end)
    end).

fallback_directory_sync_retry_never_repairs_primary_test_() ->
    [
        {lists:flatten(io_lib:format("~p/~p", [Kind, Step])), fun() ->
            fallback_directory_sync_retry_never_repairs_primary(Kind, Step)
        end}
     || Kind <- [version, primary, lkg],
        Step <- [startup_directory_open, startup_directory_sync, startup_directory_close]
    ].

fallback_directory_sync_retry_never_repairs_primary(Kind, Step) ->
    Failure = atomics:new(1, []),
    Parent = self(),
    Tag = make_ref(),
    Hook = fun(Point, Version) ->
        case Point of
            {primary, temporary_open} -> Parent ! {retry_write, primary, Version};
            {Kind, temporary_cleanup_sync} -> Parent ! {Tag, retry_sync, Version};
            _ -> ok
        end,
        case {Point, atomics:get(Failure, 1)} of
            {{Kind, Step}, 1} -> {return, {error, eio}};
            {{Kind, temporary_cleanup_sync}, 1} -> {return, {error, eio}};
            _ -> continue
        end
    end,
    Prepare = fun(#{diameter_file := Primary} = Fixture, _, _) ->
        ok = file:write_file(Primary, <<"{invalid">>),
        ok = atomics:put(Failure, 1, 1),
        Fixture
    end,
    opendsc_config_store:with_io_test_hook(Hook, fun() ->
        with_unconfirmed_fallback_manager(Prepare, fun(#{diameter_file := Primary}) ->
            _ = retry_writes(primary),
            {ok, Original} = file:read_file(Primary),
            ?assertMatch({ok, #{version := 1, persisted := false}}, opendsc_config:confirm_start()),
            ?assertMatch(
                {ok, #{
                    source := last_known_good,
                    persisted_version := undefined,
                    pending := [cleanup],
                    pending_reasons := #{cleanup := durability_unknown}
                }},
                opendsc_config:status()
            ),
            Pid = whereis(opendsc_config),
            {Timer1, Token1} = retry_timer(Pid),
            fire_retry(Pid, Timer1, Token1),
            receive
                {Tag, retry_sync, 0} -> ok
            after 1000 -> error(fallback_directory_sync_not_retried)
            end,
            ?assertMatch(
                {ok, #{source := last_known_good, pending := [cleanup]}}, opendsc_config:status()
            ),
            ?assertEqual({ok, Original}, file:read_file(Primary)),
            ?assertEqual([], retry_writes(primary)),
            {Timer2, Token2} = retry_timer(Pid),
            ok = atomics:put(Failure, 1, 0),
            fire_retry(Pid, Timer2, Token2),
            receive
                {Tag, retry_sync, 0} -> ok
            after 1000 -> error(fallback_directory_sync_not_completed)
            end,
            ?assertMatch(
                {ok, #{source := last_known_good, pending := []}}, opendsc_config:status()
            ),
            ?assertEqual({ok, Original}, file:read_file(Primary)),
            ?assertEqual([], retry_writes(primary)),
            ?assertEqual(clear_alarm, lists:last(persistence_alarm_events())),
            ?assertEqual(set_alarm, lists:last(alarm_events(configuration_last_known_good)))
        end)
    end).

seed_directory_sync_failures_remain_pending_test_() ->
    [
        {atom_to_list(Kind), fun() -> seed_directory_sync_failure_remains_pending(Kind) end}
     || Kind <- [version, primary, lkg]
    ].

seed_directory_sync_failure_remains_pending(Kind) ->
    Failure = atomics:new(1, []),
    ok = atomics:put(Failure, 1, 1),
    Parent = self(),
    Tag = make_ref(),
    Hook = fun(Point, Version) ->
        case Point of
            {primary, temporary_open} -> Parent ! {retry_write, primary, Version};
            {lkg, temporary_open} -> Parent ! {retry_write, lkg, Version};
            {Kind, temporary_cleanup_sync} -> Parent ! {Tag, retry_sync, Version};
            _ -> ok
        end,
        case {Point, atomics:get(Failure, 1)} of
            {{Kind, startup_directory_sync}, 1} -> {return, {error, eio}};
            {{Kind, temporary_cleanup_sync}, 1} -> {return, {error, eio}};
            _ -> continue
        end
    end,
    opendsc_config_store:with_io_test_hook(Hook, fun() ->
        with_unconfirmed_manager(#{config_persist_retry_ms => 60000}, fun(_Fixture) ->
            ?assertMatch({ok, #{version := 1, persisted := false}}, opendsc_config:confirm_start()),
            receive
                {Tag, retry_sync, 0} -> ok
            after 1000 -> error(seed_directory_sync_not_attempted)
            end,
            _ = retry_writes(primary),
            _ = retry_writes(lkg),
            {ExpectedPending, ExpectedReasons, ExpectedPersisted} =
                case Kind of
                    version ->
                        {
                            [history, primary, cleanup],
                            #{
                                history => durability_unknown,
                                primary => blocked_by_history,
                                cleanup => durability_unknown
                            },
                            undefined
                        };
                    primary ->
                        {
                            [primary, cleanup],
                            #{
                                primary => durability_unknown, cleanup => durability_unknown
                            },
                            undefined
                        };
                    lkg ->
                        {
                            [last_known_good, cleanup],
                            #{
                                last_known_good => durability_unknown, cleanup => durability_unknown
                            },
                            1
                        }
                end,
            {ok, InitialStatus} = opendsc_config:status(),
            ?assertEqual(ExpectedPersisted, maps:get(persisted_version, InitialStatus)),
            ?assertEqual(ExpectedPending, maps:get(pending, InitialStatus)),
            ?assertEqual(ExpectedReasons, maps:get(pending_reasons, InitialStatus)),
            Pid = whereis(opendsc_config),
            {Timer1, Token1} = retry_timer(Pid),
            fire_retry(Pid, Timer1, Token1),
            receive
                {Tag, retry_sync, 0} -> ok
            after 1000 -> error(seed_directory_sync_not_retried)
            end,
            ?assertMatch(
                {ok, #{pending := ExpectedPending}}, opendsc_config:status()
            ),
            ?assertEqual([], retry_writes(primary)),
            ?assertEqual([], retry_writes(lkg)),
            {Timer2, Token2} = retry_timer(Pid),
            ok = atomics:put(Failure, 1, 0),
            fire_retry(Pid, Timer2, Token2),
            receive
                {Tag, retry_sync, 0} -> ok
            after 1000 -> error(seed_directory_sync_not_completed)
            end,
            Target =
                case Kind of
                    lkg -> lkg;
                    _ -> primary
                end,
            await_retry_write(Target, 1),
            ?assertMatch(
                {ok, #{persisted_version := 1, pending := []}}, opendsc_config:status()
            ),
            ?assertEqual(clear_alarm, lists:last(persistence_alarm_events()))
        end)
    end).

recovered_temporary_symlink_is_never_followed_or_deleted_test() ->
    with_runtime_manager(#{config_persist_retry_ms => 60000}, fun(
        #{directory := Directory, diameter_file := Primary, config_state_dir := StateDir}
    ) ->
        Pid = whereis(opendsc_config),
        Bootstrap = maps:get(bootstrap, sys:get_state(Pid)),
        {ok, Original} = file:read_file(Primary),
        ok = gen_server:stop(Pid),
        Temporary = filename:join(
            Directory, ".opendsc-config-primary-" ++ lists:duplicate(32, $A) ++ ".tmp"
        ),
        Unrelated = filename:join(Directory, ".opendsc-config-primary-operator.tmp"),
        ok = file:make_symlink(Primary, Temporary),
        ok = file:write_file(Unrelated, <<"operator-owned">>, [exclusive]),
        ok = file:change_mode(Unrelated, 8#600),
        {ok, Store} = opendsc_config_store:prepare(#{
            diameter_file => Primary,
            config_state_dir => StateDir,
            release_root => filename:join(Directory, "release")
        }),
        {ok, Restarted} = opendsc_config:start_link(#{bootstrap => Bootstrap, store => Store}),
        try
            Parent = self(),
            Tag = make_ref(),
            Hook = fun
                ({primary, temporary_check}, Version) ->
                    Parent ! {Tag, check, Version},
                    continue;
                (_, _) ->
                    continue
            end,
            opendsc_config_store:with_io_test_hook(Hook, fun() ->
                ok = opendsc_config:commit_boot(),
                ?assertMatch(
                    {ok, #{version := 1, persisted := false}}, opendsc_config:confirm_start()
                ),
                ?assertMatch(
                    {ok, #{pending := [cleanup], pending_reasons := #{cleanup := storage_failed}}},
                    opendsc_config:status()
                ),
                {Timer, Token} = retry_timer(Restarted),
                fire_retry(Restarted, Timer, Token),
                receive
                    {Tag, check, 0} -> ok
                after 1000 -> error(recovered_temporary_not_checked)
                end,
                ?assertMatch({ok, #{pending := [cleanup]}}, opendsc_config:status()),
                ?assertEqual({ok, Primary}, file:read_link(Temporary)),
                ?assertEqual({ok, Original}, file:read_file(Primary)),
                ?assertEqual({ok, <<"operator-owned">>}, file:read_file(Unrelated)),
                ?assertEqual(set_alarm, lists:last(persistence_alarm_events()))
            end)
        after
            ok = gen_server:stop(Restarted)
        end
    end).

recovery_temporary_cleanup_does_not_block_primary_retry_test() ->
    Failure = atomics:new(1, []),
    ok = atomics:put(Failure, 1, 1),
    Parent = self(),
    Tag = make_ref(),
    Hook = fun(Point, Version) ->
        case Point of
            {primary, temporary_open} -> Parent ! {retry_write, primary, Version};
            {lkg, temporary_open} -> Parent ! {retry_write, lkg, Version};
            {lkg, temporary_delete} -> Parent ! {Tag, delete, Version};
            _ -> ok
        end,
        case {Point, atomics:get(Failure, 1)} of
            {{version, temporary_open}, 1} -> {return, {error, enospc}};
            {{lkg, write}, 1} -> {return, {error, enospc}};
            {{lkg, temporary_delete}, Mode} when Mode > 0 -> {return, {error, eio}};
            _ -> continue
        end
    end,
    opendsc_config_store:with_io_test_hook(Hook, fun() ->
        with_unconfirmed_manager(#{config_persist_retry_ms => 60000}, fun(
            #{diameter_file := Primary, last_known_good := LastKnownGood}
        ) ->
            ?assertMatch({ok, #{version := 1, persisted := false}}, opendsc_config:confirm_start()),
            await_retry_write(lkg, 1),
            receive
                {Tag, delete, 1} -> ok
            after 1000 -> error(recovery_temporary_cleanup_not_attempted)
            end,
            ?assertMatch(
                {ok, #{
                    persisted_version := undefined,
                    pending := [history, primary, last_known_good, cleanup],
                    pending_reasons := #{
                        history := storage_failed,
                        primary := blocked_by_history,
                        last_known_good := storage_failed,
                        cleanup := storage_failed
                    }
                }},
                opendsc_config:status()
            ),
            Pid = whereis(opendsc_config),
            {Timer1, Token1} = retry_timer(Pid),
            ok = atomics:put(Failure, 1, 2),
            fire_retry(Pid, Timer1, Token1),
            receive
                {Tag, delete, 1} -> ok
            after 1000 -> error(recovery_temporary_cleanup_not_retried)
            end,
            await_retry_write(primary, 1),
            ?assertMatch(
                {ok, #{persisted_version := 1, pending := [last_known_good, cleanup]}},
                opendsc_config:status()
            ),
            ?assertEqual(1, stored_version(Primary)),
            ?assertEqual([], retry_writes(lkg)),
            {Timer2, Token2} = retry_timer(Pid),
            ok = atomics:put(Failure, 1, 0),
            fire_retry(Pid, Timer2, Token2),
            receive
                {Tag, delete, 1} -> ok
            after 1000 -> error(recovery_temporary_cleanup_not_completed)
            end,
            await_retry_write(lkg, 1),
            ?assertMatch({ok, #{persisted_version := 1, pending := []}}, opendsc_config:status()),
            ?assertEqual(1, stored_version(LastKnownGood)),
            ?assertEqual(clear_alarm, lists:last(persistence_alarm_events()))
        end)
    end).

version_temporary_cleanup_does_not_block_recovery_retry_test() ->
    Failure = atomics:new(1, []),
    ok = atomics:put(Failure, 1, 1),
    Parent = self(),
    Tag = make_ref(),
    Hook = fun(Point, Version) ->
        case Point of
            {primary, temporary_open} -> Parent ! {retry_write, primary, Version};
            {lkg, temporary_open} -> Parent ! {retry_write, lkg, Version};
            {version, temporary_delete} -> Parent ! {Tag, delete, Version};
            _ -> ok
        end,
        case {Point, atomics:get(Failure, 1)} of
            {{version, write}, 1} -> {return, {error, enospc}};
            {{version, temporary_delete}, Mode} when Mode > 0 -> {return, {error, eio}};
            {{lkg, temporary_open}, 1} -> {return, {error, eio}};
            _ -> continue
        end
    end,
    opendsc_config_store:with_io_test_hook(Hook, fun() ->
        with_unconfirmed_manager(#{config_persist_retry_ms => 60000}, fun(
            #{diameter_file := Primary, last_known_good := LastKnownGood}
        ) ->
            with_config_log_capture(fun() ->
                {ok, Original} = file:read_file(Primary),
                ?assertMatch(
                    {ok, #{version := 1, persisted := false}}, opendsc_config:confirm_start()
                ),
                await_retry_write(lkg, 1),
                receive
                    {Tag, delete, 1} -> ok
                after 1000 -> error(version_temporary_cleanup_not_attempted)
                end,
                ?assertMatch(
                    {ok, #{
                        persisted_version := undefined,
                        pending := [history, primary, last_known_good, cleanup]
                    }},
                    opendsc_config:status()
                ),
                ?assertEqual([], event_versions(<<"config.persisted">>, captured_config_logs())),
                Pid = whereis(opendsc_config),
                {Timer1, Token1} = retry_timer(Pid),
                ok = atomics:put(Failure, 1, 2),
                fire_retry(Pid, Timer1, Token1),
                receive
                    {Tag, delete, 1} -> ok
                after 1000 -> error(version_temporary_cleanup_not_retried)
                end,
                await_retry_write(lkg, 1),
                ?assertMatch(
                    {ok, #{
                        persisted_version := undefined,
                        pending := [history, primary, cleanup]
                    }},
                    opendsc_config:status()
                ),
                ?assertEqual({ok, Original}, file:read_file(Primary)),
                ?assertEqual(1, stored_version(LastKnownGood)),
                ?assertEqual([], retry_writes(primary)),
                ?assertEqual([], event_versions(<<"config.persisted">>, captured_config_logs())),
                {Timer2, Token2} = retry_timer(Pid),
                ok = atomics:put(Failure, 1, 0),
                fire_retry(Pid, Timer2, Token2),
                receive
                    {Tag, delete, 1} -> ok
                after 1000 -> error(version_temporary_cleanup_not_completed)
                end,
                await_retry_write(primary, 1),
                ?assertMatch(
                    {ok, #{persisted_version := 1, pending := []}}, opendsc_config:status()
                ),
                ?assertEqual([1], event_versions(<<"config.persisted">>, captured_config_logs()))
            end)
        end)
    end).

recovery_promotion_never_reports_an_obsolete_publication_test() ->
    Failure = atomics:new(1, []),
    ok = atomics:put(Failure, 1, 1),
    Hook = retry_write_hook(lkg, Failure, self()),
    opendsc_config_store:with_io_test_hook(Hook, fun() ->
        with_unconfirmed_manager(#{config_persist_retry_ms => 60000}, fun(_Fixture) ->
            with_config_log_capture(fun() ->
                ?assertMatch(
                    {ok, #{version := 1, persisted := false}}, opendsc_config:confirm_start()
                ),
                await_retry_write(lkg, 1),
                ?assertEqual([1], event_versions(<<"config.persisted">>, captured_config_logs())),
                ?assertMatch(
                    {ok, #{version := 2, persisted := false}},
                    audited_apply(1, runtime_document([]))
                ),
                ?assertEqual([2], event_versions(<<"config.persisted">>, captured_config_logs())),
                Pid = whereis(opendsc_config),
                {Timer, Token} = retry_timer(Pid),
                ok = atomics:put(Failure, 1, 0),
                fire_retry(Pid, Timer, Token),
                await_retry_write(lkg, 1),
                ?assertMatch(
                    {ok, #{active_version := 2, persisted_version := 2, pending := []}},
                    opendsc_config:status()
                ),
                ?assertEqual([], event_versions(<<"config.persisted">>, captured_config_logs()))
            end)
        end)
    end).

fallback_cleanup_never_repairs_primary_implicitly_test() ->
    Prepare = fun(#{diameter_file := Primary, last_known_good := LastKnownGood} = Fixture, _, _) ->
        ok = file:write_file(Primary, <<"{invalid">>),
        Temporary = filename:join(
            filename:dirname(LastKnownGood),
            ".opendsc-config-lkg-" ++ lists:duplicate(32, $A) ++ ".tmp"
        ),
        ok = file:write_file(Temporary, <<"orphan">>, [exclusive]),
        ok = file:change_mode(Temporary, 8#600),
        Fixture#{recovered_temporary => Temporary}
    end,
    with_unconfirmed_fallback_manager(Prepare, fun(
        #{diameter_file := Primary, recovered_temporary := Temporary}
    ) ->
        Failure = atomics:new(1, []),
        ok = atomics:put(Failure, 1, 1),
        Parent = self(),
        Tag = make_ref(),
        Hook = fun(Point, Version) ->
            case Point of
                {primary, temporary_open} -> Parent ! {retry_write, primary, Version};
                {lkg, temporary_delete} -> Parent ! {Tag, delete, Version};
                _ -> ok
            end,
            case {Point, atomics:get(Failure, 1)} of
                {{lkg, temporary_delete}, 1} -> {return, {error, eio}};
                _ -> continue
            end
        end,
        opendsc_config_store:with_io_test_hook(Hook, fun() ->
            {ok, InvalidPrimary} = file:read_file(Primary),
            ?assertMatch({ok, #{version := 1, persisted := false}}, opendsc_config:confirm_start()),
            ?assertMatch(
                {ok, #{
                    source := last_known_good,
                    persisted_version := undefined,
                    pending := [cleanup]
                }},
                opendsc_config:status()
            ),
            ?assertEqual({ok, InvalidPrimary}, file:read_file(Primary)),
            Pid = whereis(opendsc_config),
            {Timer1, Token1} = retry_timer(Pid),
            fire_retry(Pid, Timer1, Token1),
            receive
                {Tag, delete, 0} -> ok
            after 1000 -> error(fallback_temporary_cleanup_not_attempted)
            end,
            ?assertMatch(
                {ok, #{source := last_known_good, pending := [cleanup]}}, opendsc_config:status()
            ),
            ?assertEqual({ok, InvalidPrimary}, file:read_file(Primary)),
            ?assertEqual([], retry_writes(primary)),
            ?assertEqual(set_alarm, lists:last(alarm_events(configuration_last_known_good))),

            ?assertMatch(
                {ok, #{version := 2, persisted := false}},
                audited_apply(1, runtime_document([]))
            ),
            ?assertEqual([2], retry_writes(primary)),
            {ok, RepairedPrimary} = file:read_file(Primary),
            ?assertMatch(
                {ok, #{
                    source := last_known_good,
                    persisted_version := 2,
                    pending := [cleanup]
                }},
                opendsc_config:status()
            ),
            ?assertEqual(set_alarm, lists:last(alarm_events(configuration_last_known_good))),
            {Timer2, Token2} = retry_timer(Pid),
            ok = atomics:put(Failure, 1, 0),
            fire_retry(Pid, Timer2, Token2),
            receive
                {Tag, delete, 0} -> ok
            after 1000 -> error(fallback_temporary_cleanup_not_completed)
            end,
            ?assertMatch({ok, #{source := primary, pending := []}}, opendsc_config:status()),
            ?assertEqual({error, enoent}, file:read_file(Temporary)),
            ?assertEqual({ok, RepairedPrimary}, file:read_file(Primary)),
            ?assertEqual([], retry_writes(primary)),
            ?assertEqual(clear_alarm, lists:last(persistence_alarm_events())),
            ?assertEqual(clear_alarm, lists:last(alarm_events(configuration_last_known_good)))
        end)
    end).

partial_retention_cleanup_reports_uncertain_durability_test() ->
    Overrides = #{config_persist_retry_ms => 60000, config_history_limit => 1},
    with_runtime_manager(Overrides, fun(#{config_state_dir := StateDir}) ->
        Failure = atomics:new(2, []),
        ok = atomics:put(Failure, 1, 1),
        Parent = self(),
        Tag = make_ref(),
        Hook = fun(Point, Version) ->
            case Point of
                {primary, temporary_open} -> Parent ! {retry_write, primary, Version};
                _ -> ok
            end,
            case {Point, atomics:get(Failure, 1)} of
                {{cleanup, delete}, 1} ->
                    {return, {error, eio}};
                {{cleanup, delete}, 2} ->
                    Count = atomics:add_get(Failure, 2, 1),
                    Parent ! {Tag, cleanup, Version, Count},
                    case Count of
                        1 -> continue;
                        _ -> {return, {error, eio}}
                    end;
                _ ->
                    continue
            end
        end,
        opendsc_config_store:with_io_test_hook(Hook, fun() ->
            ?assertMatch(
                {ok, #{version := 2, persisted := false}},
                audited_apply(1, runtime_document([]))
            ),
            _ = retry_writes(primary),
            ok = atomics:put(Failure, 1, 2),
            ?assertMatch(
                {ok, #{version := 3, persisted := false}},
                audited_apply(2, runtime_document([]))
            ),
            _ = retry_writes(primary),
            Deleted =
                receive
                    {Tag, cleanup, DeletedVersion, 1} -> DeletedVersion
                after 1000 -> error(first_cleanup_delete_not_attempted)
                end,
            Remaining =
                receive
                    {Tag, cleanup, RemainingVersion, 2} -> RemainingVersion
                after 1000 -> error(second_cleanup_delete_not_attempted)
                end,
            DeletedPath = filename:join([StateDir, "versions", integer_to_list(Deleted) ++ ".json"]),
            RemainingPath = filename:join([
                StateDir, "versions", integer_to_list(Remaining) ++ ".json"
            ]),
            ?assertEqual({error, enoent}, file:read_file(DeletedPath)),
            ?assertMatch({ok, _}, file:read_file(RemainingPath)),
            ?assertMatch(
                {ok, #{
                    active_version := 3,
                    persisted_version := 1,
                    pending := [cleanup],
                    pending_reasons := #{cleanup := durability_unknown}
                }},
                opendsc_config:status()
            ),
            Pid = whereis(opendsc_config),
            {Timer1, Token1} = retry_timer(Pid),
            ok = atomics:put(Failure, 1, 1),
            fire_retry(Pid, Timer1, Token1),
            await_retry_write(primary, 3),
            ?assertMatch(
                {ok, #{
                    persisted_version := 1,
                    pending := [cleanup],
                    pending_reasons := #{cleanup := durability_unknown}
                }},
                opendsc_config:status()
            ),
            ?assertMatch({ok, _}, file:read_file(RemainingPath)),

            ?assertMatch(
                {ok, #{version := 4, persisted := false}},
                audited_apply(3, runtime_document([]))
            ),
            ?assertEqual([4], retry_writes(primary)),
            ?assertMatch(
                {ok, #{
                    active_version := 4,
                    persisted_version := 1,
                    pending := [cleanup],
                    pending_reasons := #{cleanup := storage_failed}
                }},
                opendsc_config:status()
            ),
            {Timer2, Token2} = retry_timer(Pid),
            ok = atomics:put(Failure, 1, 0),
            fire_retry(Pid, Timer2, Token2),
            await_retry_write(primary, 4),
            ?assertMatch(
                {ok, #{persisted_version := 4, pending := []}}, opendsc_config:status()
            ),
            ?assertEqual({error, enoent}, file:read_file(RemainingPath)),
            ?assertEqual(clear_alarm, lists:last(persistence_alarm_events()))
        end)
    end).

startup_status_distinguishes_history_and_recovery_obligations_test() ->
    Failure = atomics:new(1, []),
    ok = atomics:put(Failure, 1, 1),
    Parent = self(),
    Hook = fun(Point, Version) ->
        case Point of
            {primary, temporary_open} -> Parent ! {retry_write, primary, Version};
            {lkg, temporary_open} -> Parent ! {retry_write, lkg, Version};
            _ -> ok
        end,
        case {Point, atomics:get(Failure, 1)} of
            {{version, temporary_open}, 1} -> {return, {error, enospc}};
            {{lkg, temporary_open}, Mode} when Mode > 0 -> {return, {error, eio}};
            _ -> continue
        end
    end,
    opendsc_config_store:with_io_test_hook(Hook, fun() ->
        with_unconfirmed_manager(#{config_persist_retry_ms => 60000}, fun(_Fixture) ->
            ?assertMatch({ok, #{version := 1, persisted := false}}, opendsc_config:confirm_start()),
            await_retry_write(lkg, 1),
            ?assertMatch(
                {ok, #{
                    active_version := 1,
                    persisted_version := undefined,
                    pending := [history, primary, last_known_good],
                    pending_reasons := #{
                        history := storage_failed,
                        primary := blocked_by_history,
                        last_known_good := storage_failed
                    }
                }},
                opendsc_config:status()
            ),
            Pid = whereis(opendsc_config),
            {Timer1, Token1} = retry_timer(Pid),
            ok = atomics:put(Failure, 1, 2),
            fire_retry(Pid, Timer1, Token1),
            await_retry_write(primary, 1),
            await_retry_write(lkg, 1),
            ?assertMatch(
                {ok, #{persisted_version := 1, pending := [last_known_good]}},
                opendsc_config:status()
            ),
            {Timer2, Token2} = retry_timer(Pid),
            ok = atomics:put(Failure, 1, 0),
            fire_retry(Pid, Timer2, Token2),
            await_retry_write(lkg, 1),
            ?assertMatch({ok, #{persisted_version := 1, pending := []}}, opendsc_config:status())
        end)
    end).

recovery_sync_uncertainty_remains_independent_test() ->
    Failure = atomics:new(1, []),
    ok = atomics:put(Failure, 1, 1),
    Parent = self(),
    Hook = fun(Point, Version) ->
        case Point of
            {lkg, temporary_open} -> Parent ! {retry_write, lkg, Version};
            _ -> ok
        end,
        case {Point, atomics:get(Failure, 1)} of
            {{lkg, directory_sync}, 1} -> {return, {error, eio}};
            {{lkg, temporary_open}, 2} -> {return, {error, eio}};
            _ -> continue
        end
    end,
    opendsc_config_store:with_io_test_hook(Hook, fun() ->
        with_unconfirmed_manager(#{config_persist_retry_ms => 60000}, fun(
            #{diameter_file := Primary, last_known_good := LastKnownGood}
        ) ->
            ?assertMatch({ok, #{version := 1, persisted := false}}, opendsc_config:confirm_start()),
            await_retry_write(lkg, 1),
            ?assertEqual(1, stored_version(LastKnownGood)),
            ?assertMatch(
                {ok, #{
                    persisted_version := 1,
                    pending := [last_known_good],
                    pending_reasons := #{last_known_good := durability_unknown}
                }},
                opendsc_config:status()
            ),
            ?assertMatch(
                {ok, #{version := 2, persisted := false}},
                audited_apply(1, runtime_document([runtime_route(<<"new.example.net">>)]))
            ),
            ?assertEqual(2, stored_version(Primary)),
            ?assertMatch(
                {ok, #{
                    persisted_version := 2,
                    pending := [last_known_good],
                    pending_reasons := #{last_known_good := durability_unknown}
                }},
                opendsc_config:status()
            ),
            Pid = whereis(opendsc_config),
            {Timer1, Token1} = retry_timer(Pid),
            ok = atomics:put(Failure, 1, 2),
            fire_retry(Pid, Timer1, Token1),
            await_retry_write(lkg, 1),
            ?assertMatch(
                {ok, #{
                    persisted_version := 2,
                    pending := [last_known_good],
                    pending_reasons := #{last_known_good := durability_unknown}
                }},
                opendsc_config:status()
            ),
            {Timer2, Token2} = retry_timer(Pid),
            ok = atomics:put(Failure, 1, 0),
            fire_retry(Pid, Timer2, Token2),
            await_retry_write(lkg, 1),
            {ok, #{persisted_version := 2, pending := [], pending_reasons := FinalReasons}} =
                opendsc_config:status(),
            ?assertEqual(#{}, FinalReasons),
            ?assertEqual(1, stored_version(LastKnownGood)),
            ?assertEqual(clear_alarm, lists:last(persistence_alarm_events()))
        end)
    end).

legacy_pending_status_exposes_unavailable_reason_test() ->
    with_runtime_manager(#{config_persist_retry_ms => 60000}, fun(_Fixture) ->
        Failure = atomics:new(1, []),
        ok = atomics:put(Failure, 1, 1),
        opendsc_config_store:with_io_test_hook(
            retry_write_hook(primary, Failure, self()), fun() ->
                ?assertMatch(
                    {ok, #{version := 2, persisted := false}},
                    audited_apply(1, runtime_document([]))
                ),
                await_retry_write(primary, 2),
                Pid = whereis(opendsc_config),
                _ = sys:replace_state(Pid, fun(State) ->
                    maps:without([publication_pending, pending_reasons], State)
                end),
                ?assertMatch(
                    {ok, #{
                        pending := [primary],
                        pending_reasons := #{primary := reason_unavailable}
                    }},
                    opendsc_config:status()
                ),
                {Timer, Token} = retry_timer(Pid),
                ok = atomics:put(Failure, 1, 0),
                fire_retry(Pid, Timer, Token),
                await_retry_write(primary, 2),
                {ok, #{persisted_version := 2, pending := [], pending_reasons := Reasons}} =
                    opendsc_config:status(),
                ?assertEqual(#{}, Reasons)
            end
        )
    end).

persistence_alarm_raise_unavailable_is_reported_and_retried_test() ->
    with_runtime_manager(#{config_persist_retry_ms => 60000}, fun(_Fixture) ->
        with_config_log_capture(fun() ->
            Failure = atomics:new(1, []),
            ok = atomics:put(Failure, 1, 1),
            Hook = retry_write_hook(primary, Failure, self()),
            opendsc_config_store:with_io_test_hook(Hook, fun() ->
                _ = captured_config_logs(),
                Pid = whereis(opendsc_config),
                InitialAlarms = persistence_alarm_events(),
                with_alarm_unavailable(fun() ->
                    ?assertMatch(
                        {ok, #{version := 2, persisted := false}},
                        audited_apply(1, runtime_document([]))
                    ),
                    await_retry_write(primary, 2),
                    ?assertMatch({ok, #{pending := [primary]}}, opendsc_config:status()),
                    ?assertEqual(
                        [<<"configuration_persistence_failed">>],
                        alarm_delivery_errors(captured_config_logs())
                    )
                end),
                ?assertEqual(InitialAlarms, persistence_alarm_events()),
                {Timer1, Token1} = retry_timer(Pid),
                fire_retry(Pid, Timer1, Token1),
                await_retry_write(primary, 2),
                ?assertMatch({ok, #{pending := [primary]}}, opendsc_config:status()),
                ?assertEqual(InitialAlarms ++ [set_alarm], persistence_alarm_events()),
                ok = atomics:put(Failure, 1, 0),
                {Timer2, Token2} = retry_timer(Pid),
                fire_retry(Pid, Timer2, Token2),
                await_retry_write(primary, 2),
                ?assertMatch(
                    {ok, #{persisted_version := 2, pending := []}}, opendsc_config:status()
                ),
                ?assertEqual(clear_alarm, lists:last(persistence_alarm_events()))
            end)
        end)
    end).

persistence_alarm_clear_unavailable_is_retried_test() ->
    with_runtime_manager(#{config_persist_retry_ms => 60000}, fun(_Fixture) ->
        with_config_log_capture(fun() ->
            Failure = atomics:new(1, []),
            ok = atomics:put(Failure, 1, 1),
            Hook = retry_write_hook(primary, Failure, self()),
            opendsc_config_store:with_io_test_hook(Hook, fun() ->
                Pid = whereis(opendsc_config),
                InitialAlarms = persistence_alarm_events(),
                ?assertMatch(
                    {ok, #{version := 2, persisted := false}},
                    audited_apply(1, runtime_document([]))
                ),
                await_retry_write(primary, 2),
                ?assertEqual(InitialAlarms ++ [set_alarm], persistence_alarm_events()),
                _ = captured_config_logs(),
                ok = atomics:put(Failure, 1, 0),
                {Timer1, Token1} = retry_timer(Pid),
                with_alarm_unavailable(fun() ->
                    fire_retry(Pid, Timer1, Token1),
                    await_retry_write(primary, 2),
                    ?assertMatch(
                        {ok, #{persisted_version := 2, pending := []}}, opendsc_config:status()
                    ),
                    ?assertMatch({_, _}, retry_timer(Pid)),
                    ?assertEqual(
                        [<<"configuration_persistence_failed">>],
                        alarm_delivery_errors(captured_config_logs())
                    )
                end),
                {Timer2, Token2} = retry_timer(Pid),
                fire_retry(Pid, Timer2, Token2),
                wait_for_alarm_events(
                    configuration_persistence_failed, InitialAlarms ++ [set_alarm, clear_alarm], 100
                ),
                ?assertEqual(undefined, retry_timer(Pid)),
                ?assertEqual([], retry_writes(primary)),
                RetryEvents = captured_config_logs(),
                ?assertEqual([], event_versions(<<"config.applied">>, RetryEvents)),
                ?assertEqual([], event_versions(<<"config.persisted">>, RetryEvents))
            end)
        end)
    end).

new_persistence_failure_supersedes_failed_alarm_clear_test() ->
    with_runtime_manager(#{config_persist_retry_ms => 60000}, fun(_Fixture) ->
        Failure = atomics:new(1, []),
        ok = atomics:put(Failure, 1, 1),
        Hook = retry_write_hook(primary, Failure, self()),
        opendsc_config_store:with_io_test_hook(Hook, fun() ->
            Pid = whereis(opendsc_config),
            InitialAlarms = persistence_alarm_events(),
            ?assertMatch(
                {ok, #{version := 2, persisted := false}},
                audited_apply(1, runtime_document([]))
            ),
            await_retry_write(primary, 2),
            ok = atomics:put(Failure, 1, 0),
            {Timer1, Token1} = retry_timer(Pid),
            with_alarm_unavailable(fun() ->
                fire_retry(Pid, Timer1, Token1),
                await_retry_write(primary, 2),
                ?assertMatch(
                    {ok, #{persisted_version := 2, pending := []}}, opendsc_config:status()
                ),
                ?assertMatch({_, _}, retry_timer(Pid))
            end),
            ok = atomics:put(Failure, 1, 1),
            ?assertMatch(
                {ok, #{version := 3, persisted := false}},
                audited_apply(2, runtime_document([]))
            ),
            await_retry_write(primary, 3),
            {Timer2, Token2} = retry_timer(Pid),
            fire_retry(Pid, Timer2, Token2),
            await_retry_write(primary, 3),
            ?assertMatch({ok, #{pending := [primary]}}, opendsc_config:status()),
            LaterAlarms = lists:nthtail(length(InitialAlarms), persistence_alarm_events()),
            ?assertNot(lists:member(clear_alarm, LaterAlarms)),
            ok = atomics:put(Failure, 1, 0),
            {Timer3, Token3} = retry_timer(Pid),
            fire_retry(Pid, Timer3, Token3),
            await_retry_write(primary, 3),
            ?assertMatch(
                {ok, #{active_version := 3, persisted_version := 3, pending := []}},
                opendsc_config:status()
            ),
            ?assertEqual(clear_alarm, lists:last(persistence_alarm_events()))
        end)
    end).

recovery_alarm_clear_unavailable_is_retried_after_repair_test() ->
    with_fallback_manager(fun(#{diameter_file := Primary}) ->
        with_config_log_capture(fun() ->
            ?assertMatch(
                {ok, #{active_version := 1, source := last_known_good, pending := []}},
                opendsc_config:status()
            ),
            InitialRecovery = alarm_events(configuration_last_known_good),
            ?assertEqual(set_alarm, lists:last(InitialRecovery)),
            Pid = whereis(opendsc_config),
            with_alarm_unavailable(fun() ->
                ?assertMatch(
                    {ok, #{version := 2, persisted := true}},
                    audited_apply(1, runtime_document([]))
                ),
                ?assertMatch(
                    {ok, #{
                        active_version := 2,
                        persisted_version := 2,
                        source := primary,
                        pending := []
                    }},
                    opendsc_config:status()
                ),
                ?assertEqual(2, stored_version(Primary)),
                ?assertMatch({_, _}, retry_timer(Pid)),
                ?assertEqual(
                    [
                        <<"configuration_last_known_good">>,
                        <<"configuration_persistence_failed">>
                    ],
                    lists:sort(alarm_delivery_errors(captured_config_logs()))
                )
            end),
            {Timer, Token} = retry_timer(Pid),
            fire_retry(Pid, Timer, Token),
            wait_for_alarm_events(
                configuration_last_known_good, InitialRecovery ++ [clear_alarm], 100
            ),
            ?assertEqual(undefined, retry_timer(Pid)),
            ?assertEqual(2, stored_version(Primary))
        end)
    end).

apply_export_strips_managed_base_metadata_test() ->
    with_runtime_manager(fun(#{diameter_file := Primary, config_state_dir := StateDir}) ->
        {ok, #{version := Version}} = audited_apply(
            1, runtime_document([runtime_route(<<"one.example.net">>)])
        ),
        {ok, Export} = opendsc_config:export(Version),
        Exported = json:decode(Export),
        ?assertEqual(1, maps:get(<<"schema_version">>, Exported)),
        ?assertNot(maps:is_key(<<"version">>, Exported)),
        ?assertNot(maps:is_key(<<"history">>, Exported)),
        ?assertNot(maps:is_key(<<"sha256">>, Exported)),
        ?assertEqual(nomatch, binary:match(Export, list_to_binary(Primary))),
        ?assertEqual(nomatch, binary:match(Export, list_to_binary(StateDir))),
        ?assertEqual(
            [],
            maps:keys(
                maps:without(
                    [
                        <<"schema_version">>,
                        <<"backends">>,
                        <<"peers">>,
                        <<"routes">>,
                        <<"sctp_parameter_sets">>,
                        <<"partners">>,
                        <<"roles">>,
                        <<"diameter_timer_sets">>,
                        <<"topology_hiding">>
                    ],
                    Exported
                )
            )
        ),
        ?assertMatch(
            {ok, #{outcome := applied, version := 3}}, audited_apply(Version, Export)
        )
    end).

apply_exported_base_metadata_must_match_current_test() ->
    with_runtime_manager(fun(_Fixture) ->
        {ok, #{versions := [#{version := 1, sha256 := Digest} | _]}} =
            opendsc_config:history(),
        Candidate = runtime_document([runtime_route(<<"one.example.net">>)]),
        ?assertMatch(
            {error, #{outcome := rejected, reasons := [_ | _]}},
            audited_apply(1, Candidate#{
                <<"version">> => 1, <<"sha256">> => binary:copy(<<"0">>, 64)
            })
        ),
        ?assertMatch(
            {ok, #{outcome := applied, version := 2}},
            audited_apply(1, Candidate#{<<"version">> => 1, <<"sha256">> => Digest})
        )
    end).

history_retention_and_durability_are_independent_test() ->
    with_runtime_manager(
        #{config_history_limit => 2, config_persist_retry_ms => 60000},
        fun(_Fixture) ->
            {ok, RecoveryExport} = opendsc_config:export(1),
            ?assertMatch(
                {ok, #{version := 2, persisted := true}},
                audited_apply(1, runtime_document([runtime_route(<<"first.example.net">>)]))
            ),
            Invalid = (runtime_document([]))#{<<"unexpected">> => true},
            ?assertMatch(
                {error, #{outcome := rejected, version := 2}}, audited_apply(2, Invalid)
            ),
            ?assertMatch(
                {ok, #{version := 3, persisted := true}},
                audited_apply(2, runtime_document([runtime_route(<<"second.example.net">>)]))
            ),
            Failure = atomics:new(1, []),
            ok = atomics:put(Failure, 1, 1),
            Hook = retry_write_hook(primary, Failure, self()),
            opendsc_config_store:with_io_test_hook(Hook, fun() ->
                ?assertMatch(
                    {ok, #{version := 4, persisted := false}},
                    audited_apply(
                        3, runtime_document([runtime_route(<<"third.example.net">>)])
                    )
                ),
                await_retry_write(primary, 4),
                {ok, #{
                    versions := [
                        #{version := 4, active := true, persisted := false, sha256 := Digest},
                        #{version := 3, active := false, persisted := true}
                    ],
                    last_known_good := #{available := true, version := 1}
                }} = opendsc_config:history(),
                {ok, Export} = opendsc_config:export(4),
                ?assertEqual(Export, opendsc_config_store:canonical(json:decode(Export))),
                ?assertEqual({error, unavailable_version}, opendsc_config:export(2)),
                ?assertEqual({ok, RecoveryExport}, opendsc_config:export(1)),
                Pid = whereis(opendsc_config),
                {Timer, Token} = retry_timer(Pid),
                ok = atomics:put(Failure, 1, 0),
                fire_retry(Pid, Timer, Token),
                await_retry_write(primary, 4),
                ?assertMatch(
                    {ok, #{
                        versions := [
                            #{version := 4, active := true, persisted := true, sha256 := Digest},
                            #{version := 3, active := false, persisted := true}
                        ],
                        last_known_good := #{available := true, version := 1}
                    }},
                    opendsc_config:history()
                ),
                ?assertEqual({ok, Export}, opendsc_config:export(4)),
                ?assertMatch(
                    {ok, #{version := 5, persisted := true, rollback_source := 1}},
                    audited_rollback(4, 1)
                ),
                await_retry_write(primary, 5),
                ?assertEqual({ok, RecoveryExport}, opendsc_config:export(5)),
                ?assertMatch(
                    {ok, #{
                        versions := [#{version := 5}, #{version := 4}],
                        last_known_good := #{available := true, version := 1}
                    }},
                    opendsc_config:history()
                )
            end)
        end
    ).

managed_startup_indexes_primary_history_and_recovery_test() ->
    with_recovery_fixture(
        fun(Fixture, _Bootstrap, Options) ->
            {ok, Store} = opendsc_config_store:prepare(Options),
            Primary = json:decode(forged_version_with_users(6, <<"primary.example.net">>)),
            History = json:decode(forged_version_with_users(4, <<"history.example.net">>)),
            Recovery = json:decode(forged_version_with_users(8, <<"recovery.example.net">>)),
            {ok, Published} = opendsc_config_store:publish(Store, Primary, [Primary, History]),
            {ok, _} = opendsc_config_store:promote(Published, Recovery),
            Fixture
        end,
        fun(_Fixture, Bootstrap, Store) ->
            {ok, Pid} = opendsc_config:start_link(#{bootstrap => Bootstrap, store => Store}),
            try
                ok = opendsc_config:commit_boot(),
                ?assertMatch(
                    {ok, #{active_version := 6, high_water_version := 8}},
                    opendsc_config:status()
                ),
                ?assertMatch({ok, #{version := 6}}, opendsc_config:confirm_start()),
                ?assertMatch(
                    {ok, #{
                        versions := [#{version := 6}, #{version := 4}],
                        last_known_good := #{available := true, version := 6}
                    }},
                    opendsc_config:history()
                ),
                ?assertMatch(
                    {ok, #{version := 9, persisted := true}},
                    audited_apply(
                        6, runtime_document([runtime_route(<<"next.example.net">>)])
                    )
                ),
                ?assertMatch(
                    {ok, #{versions := [#{version := 9}, #{version := 6}, #{version := 4}]}},
                    opendsc_config:history()
                )
            after
                ok = gen_server:stop(Pid)
            end
        end
    ).

compensated_attempt_is_excluded_from_history_test() ->
    with_warm_history_stubs(fun() ->
        with_runtime_manager(fun(_Fixture) ->
            ok = fail_after_first_warm_action(),
            try
                ?assertMatch(
                    {error, #{outcome := rolled_back, version := 1}},
                    audited_apply(1, warm_history_candidate())
                )
            after
                ok = opendsc_config:test_hook(undefined)
            end,
            Ref =
                receive
                    {stub_added, <<"additional">>, AddedRef} -> AddedRef
                after 1000 -> error(missing_stub_add)
                end,
            receive
                {stub_removed, <<"additional">>, [Ref]} -> ok
            after 1000 -> error(missing_stub_inverse)
            end,
            ?assertMatch(
                {ok, #{active_version := 1, high_water_version := 2}}, opendsc_config:status()
            ),
            ?assertMatch(
                {ok, #{versions := [#{version := 1, active := true}]}}, opendsc_config:history()
            ),
            ?assertEqual({error, unavailable_version}, opendsc_config:export(2)),
            ?assertMatch(
                {ok, #{version := 3, persisted := true}},
                audited_apply(1, runtime_document([]))
            ),
            ?assertMatch(
                {ok, #{versions := [#{version := 3}, #{version := 1}]}}, opendsc_config:history()
            )
        end)
    end).

guard_expired_compensation_never_reports_rollback_test() ->
    with_warm_history_stubs(fun() ->
        with_guard_stub(fun() ->
            with_runtime_manager(fun(_Fixture) ->
                with_config_log_capture(fun() ->
                    Pid = whereis(opendsc_config),
                    unlink(Pid),
                    Monitor = monitor(process, Pid),
                    ok = fail_after_first_warm_action(),
                    try
                        guard_stub_control(expire_next_completion),
                        ?assertMatch(
                            {error, uncertain},
                            capture_apply(1, warm_history_candidate())
                        ),
                        receive
                            {'DOWN', Monitor, process, Pid, guard_completion_failed} ->
                                ok;
                            {'DOWN', Monitor, process, Pid, Reason} ->
                                error({unexpected_exit, Reason})
                        after 1000 -> error(guard_completion_not_fatal)
                        end,
                        Ref =
                            receive
                                {stub_added, <<"additional">>, AddedRef} -> AddedRef
                            after 1000 -> error(missing_stub_add)
                            end,
                        receive
                            {stub_removed, <<"additional">>, [Ref]} -> ok
                        after 1000 -> error(missing_stub_inverse)
                        end,
                        ?assertMatch(#{fenced := true}, necto_config_guard:status()),
                        Events = captured_config_logs(),
                        Outcomes = [
                            maps:get(<<"outcome">>, maps:get(<<"details">>, Event))
                         || #{<<"event">> := <<"config.apply_failed">>} = Event <- Events
                        ],
                        ?assertEqual([<<"restoration_failed">>], Outcomes)
                    after
                        ok = opendsc_config:test_hook(undefined),
                        demonitor(Monitor, [flush])
                    end
                end)
            end)
        end)
    end).

retry_after_fatal_restoration_does_not_write_test() ->
    with_warm_history_stubs(fun() ->
        with_guard_stub(fun() ->
            with_runtime_manager(
                #{config_persist_retry_ms => 60000},
                fun(#{diameter_file := Primary}) ->
                    Failure = atomics:new(1, []),
                    ok = atomics:put(Failure, 1, 1),
                    opendsc_config_store:with_io_test_hook(
                        retry_write_hook(primary, Failure, self()), fun() ->
                            ?assertMatch(
                                {ok, #{version := 2, persisted := false}},
                                audited_apply(
                                    1, runtime_document([runtime_route(<<"new.example.net">>)])
                                )
                            ),
                            await_retry_write(primary, 2),
                            Pid = whereis(opendsc_config),
                            unlink(Pid),
                            Monitor = monitor(process, Pid),
                            ok = opendsc_config:test_hook(fun
                                ({after_action, 1}, #{direction := forward}) ->
                                    {error, injected_failure};
                                ({after_action, 1}, #{direction := inverse}) ->
                                    {error, injected_inverse_failure};
                                (_, _) ->
                                    continue
                            end),
                            try
                                ?assertMatch(
                                    {error, uncertain},
                                    audited_apply(2, warm_history_candidate())
                                ),
                                Ref =
                                    receive
                                        {stub_added, <<"additional">>, AddedRef} -> AddedRef
                                    after 1000 -> error(missing_stub_add)
                                    end,
                                receive
                                    {stub_removed, <<"additional">>, [Ref]} -> ok
                                after 1000 -> error(missing_stub_inverse)
                                end,
                                ?assertMatch(#{fenced := true}, necto_config_guard:status()),
                                ?assertMatch(
                                    {ok, #{outcome := restoration_failed}},
                                    opendsc_config:status()
                                ),
                                {Timer, Token} = retry_timer(Pid),
                                ok = atomics:put(Failure, 1, 0),
                                fire_retry(Pid, Timer, Token),
                                receive
                                    {'DOWN', Monitor, process, Pid, restoration_failed} ->
                                        ok;
                                    {'DOWN', Monitor, process, Pid, Reason} ->
                                        error({unexpected_exit, Reason})
                                after 1000 ->
                                    error({
                                        fatal_retry_did_not_stop,
                                        retry_writes(primary),
                                        stored_version(Primary)
                                    })
                                end,
                                ?assertEqual([], retry_writes(primary)),
                                ?assertEqual(1, stored_version(Primary))
                            after
                                ok = opendsc_config:test_hook(undefined),
                                _ = retry_writes(primary),
                                demonitor(Monitor, [flush])
                            end
                        end
                    )
                end
            )
        end)
    end).

warm_history_candidate() ->
    Additional = (runtime_peer())#{
        <<"id">> => <<"additional">>,
        <<"diameter_host">> => <<"additional.example.net">>,
        <<"port">> => 3870
    },
    (runtime_document([]))#{<<"peers">> => [runtime_peer(), Additional]}.

fail_after_first_warm_action() ->
    opendsc_config:test_hook(fun
        ({after_action, 1}, #{direction := forward}) -> {error, injected_failure};
        (_, _) -> continue
    end).

rollback_unpersisted_retained_version_test() ->
    with_runtime_manager(fun(_Fixture) ->
        First = runtime_document([runtime_route(<<"first.example.net">>)]),
        Second = runtime_document([runtime_route(<<"second.example.net">>)]),
        FirstExport = opendsc_config_store:with_io_test_hook(
            fun
                ({version, temporary_open}, _) -> {return, {error, enospc}};
                (_, _) -> continue
            end,
            fun() ->
                ?assertMatch(
                    {ok, #{version := 2, persisted := false}},
                    audited_apply(1, First)
                ),
                {ok, Export} = opendsc_config:export(2),
                ?assertMatch(
                    {ok, #{version := 3, persisted := false}},
                    audited_apply(2, Second)
                ),
                Export
            end
        ),
        ?assertMatch(
            {ok, #{version := 4, persisted := true, rollback_source := 2}},
            audited_rollback(3, 2)
        ),
        {ok, Export} = opendsc_config:export(4),
        ?assertEqual(FirstExport, Export),
        {ok, #{versions := Versions}} = opendsc_config:history(),
        ?assertEqual([4, 3, 2, 1], [maps:get(version, V) || V <- Versions])
    end).

rollback_rejects_tampered_retained_version_test() ->
    with_runtime_manager(fun(#{config_state_dir := StateDir}) ->
        {ok, #{version := 2}} = audited_apply(
            1, runtime_document([runtime_route(<<"first.example.net">>)])
        ),
        {ok, #{version := 3}} = audited_apply(
            2, runtime_document([runtime_route(<<"second.example.net">>)])
        ),
        Path = filename:join([StateDir, "versions", "2.json"]),
        {ok, Original} = file:read_file(Path),
        try
            ok = file:write_file(Path, <<"invalid retained document">>),
            {ok, Before} = opendsc_config:snapshot(),
            ?assertEqual({error, {version_conflict, 3}}, audited_rollback(2, 2)),
            ?assertMatch(
                {error, #{outcome := rejected, version := 3}},
                audited_rollback(3, 2)
            ),
            ?assertEqual({ok, Before}, opendsc_config:snapshot())
        after
            ok = file:write_file(Path, Original)
        end
    end).

rollback_rejects_rehashed_retained_version_test() ->
    with_runtime_manager(fun(_Fixture) ->
        {ok, #{version := 2}} = audited_apply(
            1, runtime_document([runtime_route(<<"first.example.net">>)])
        ),
        {ok, #{version := 3}} = audited_apply(
            2, runtime_document([runtime_route(<<"second.example.net">>)])
        ),
        {ok, Before} = opendsc_config:snapshot(),
        {ok, OriginalExport} = opendsc_config:export(2),
        Forged = forged_version(2, <<"altered.example.net">>),
        opendsc_config_store:with_io_test_hook(
            fun
                ({version, read}, 2) -> {return, {ok, Forged}};
                (_, _) -> continue
            end,
            fun() ->
                ?assertMatch(
                    {error, #{outcome := rejected, version := 3}},
                    audited_rollback(3, 2)
                ),
                ?assertEqual({ok, Before}, opendsc_config:snapshot()),
                ?assertEqual({ok, OriginalExport}, opendsc_config:export(2))
            end
        )
    end).

rehashed_recovery_version_is_unavailable_test() ->
    with_runtime_manager(#{config_history_limit => 1}, fun(_Fixture) ->
        {ok, #{version := 2}} = audited_apply(
            1, runtime_document([runtime_route(<<"active.example.net">>)])
        ),
        {ok, Before} = opendsc_config:snapshot(),
        Forged = forged_version(1, <<"altered.example.net">>),
        opendsc_config_store:with_io_test_hook(
            fun
                ({lkg, read}, _) -> {return, {ok, Forged}};
                (_, _) -> continue
            end,
            fun() ->
                ?assertMatch(
                    {ok, #{last_known_good := #{available := false}}},
                    opendsc_config:history()
                ),
                ?assertEqual({error, unavailable_version}, opendsc_config:export(1)),
                ?assertMatch(
                    {error, #{outcome := rejected, version := 2}},
                    audited_rollback(2, 1)
                ),
                ?assertEqual({ok, Before}, opendsc_config:snapshot())
            end
        )
    end).

unproven_known_version_is_not_last_known_good_test() ->
    with_runtime_manager(#{config_history_limit => 1}, fun(_Fixture) ->
        Candidate = runtime_document([runtime_route(<<"unproven.example.net">>)]),
        ?assertMatch({ok, #{version := 2}}, audited_apply(1, Candidate)),
        Unproven = forged_version(2, <<"unproven.example.net">>),
        ?assertMatch(
            {ok, #{version := 3}},
            audited_apply(2, runtime_document([runtime_route(<<"current.example.net">>)]))
        ),
        {ok, Before} = opendsc_config:snapshot(),
        ?assertMatch(
            {ok, #{last_known_good := #{available := true, version := 1}}},
            opendsc_config:history()
        ),
        opendsc_config_store:with_io_test_hook(
            fun
                ({lkg, read}, _) -> {return, {ok, Unproven}};
                (_, _) -> continue
            end,
            fun() ->
                ?assertMatch(
                    {ok, #{last_known_good := #{available := false}}},
                    opendsc_config:history()
                ),
                ?assertEqual({error, unavailable_version}, opendsc_config:export(2)),
                ?assertMatch(
                    {error, #{outcome := rejected, version := 3}},
                    audited_rollback(3, 2)
                ),
                ?assertEqual({ok, Before}, opendsc_config:snapshot())
            end
        )
    end).

recovery_provenance_tracks_pending_promotion_test_() ->
    [
        {atom_to_list(Point), fun() -> recovery_provenance_after_failure(Point, Expected) end}
     || {Point, Expected} <- [{temporary_open, 1}, {directory_sync, 2}]
    ].

recovery_provenance_after_failure(Point, Expected) ->
    with_recovery_fixture(
        fun(Fixture, _Bootstrap, Options) ->
            {ok, Store} = opendsc_config_store:prepare(Options),
            Document = json:decode(forged_version(2, <<"startup.example.net">>)),
            {ok, _} = opendsc_config_store:publish(Store, Document, [Document]),
            Fixture
        end,
        fun(_Fixture, Bootstrap, Store) ->
            {ok, Pid} = opendsc_config:start_link(#{bootstrap => Bootstrap, store => Store}),
            try
                ok = opendsc_config:commit_boot(),
                Failure = atomics:new(1, []),
                ok = atomics:put(Failure, 1, 1),
                Parent = self(),
                opendsc_config_store:with_io_test_hook(
                    fun
                        ({lkg, Step}, Version) ->
                            case Step of
                                temporary_open -> Parent ! {retry_write, lkg, Version};
                                _ -> ok
                            end,
                            case Step =:= Point andalso atomics:get(Failure, 1) =:= 1 of
                                true -> {return, {error, eio}};
                                false -> continue
                            end;
                        (_, _) ->
                            continue
                    end,
                    fun() ->
                        ?assertMatch(
                            {ok, #{version := 2, persisted := false}},
                            opendsc_config:confirm_start()
                        ),
                        await_retry_write(lkg, 2),
                        ?assertMatch(
                            {ok, #{
                                last_known_good := #{available := true, version := Expected}
                            }},
                            opendsc_config:history()
                        ),
                        {Timer, Token} = retry_timer(Pid),
                        ok = atomics:put(Failure, 1, 0),
                        fire_retry(Pid, Timer, Token),
                        await_retry_write(lkg, 2),
                        ?assertMatch(
                            {ok, #{
                                pending := [],
                                active_version := 2
                            }},
                            opendsc_config:status()
                        ),
                        ?assertMatch(
                            {ok, #{last_known_good := #{available := true, version := 2}}},
                            opendsc_config:history()
                        )
                    end
                )
            after
                ok = gen_server:stop(Pid)
            end
        end
    ).

forged_version(Version, Realm) ->
    {ok, Operational, []} = opendsc_config:decode_operational(
        runtime_document([runtime_route(Realm)])
    ),
    {ok, Document} = opendsc_config_store:document(Version, Operational),
    ?assertEqual(ok, opendsc_config_store:verify(Document, stored)),
    opendsc_config_store:canonical(Document).

forged_version_with_users(Version, Realm) ->
    {ok, Operational, []} = opendsc_config:decode_operational(
        with_test_users(runtime_document([runtime_route(Realm)]))
    ),
    {ok, Document} = opendsc_config_store:document(Version, Operational),
    ?assertEqual(ok, opendsc_config_store:verify(Document, stored)),
    opendsc_config_store:canonical(Document).

apply_caller_timeout_does_not_cancel_mutation_test_() ->
    {timeout, 12, fun apply_caller_timeout_does_not_cancel_mutation/0}.

apply_caller_timeout_does_not_cancel_mutation() ->
    with_runtime_manager(fun(_Fixture) ->
        Parent = self(),
        {_, CallerRef} = spawn_monitor(fun() ->
            Parent !
                {apply_timeout_result,
                    capture_apply(
                        1, runtime_document([runtime_route(<<"one.example.net">>)])
                    )}
        end),
        try
            receive
                {apply_timeout_result, {caller_exit, {timeout, _}}} -> ok;
                {apply_timeout_result, {error, not_ready}} -> ok;
                {apply_timeout_result, {ok, #{outcome := applied}}} -> ok;
                {apply_timeout_result, Other} -> ?assertMatch({ok, #{outcome := applied}}, Other)
            after 6000 ->
                ?assert(false)
            end
        after
            ok
        end,
        receive
            {'DOWN', CallerRef, process, _, _} -> ok
        after 1000 -> ok
        end,
        wait_for_version(2, 100),
        ?assertMatch({ok, #{version := 2}}, opendsc_config:snapshot()),
        ok = opendsc_config:test_hook(undefined)
    end).

base() ->
    #{
        origin_host => <<"opendsc.example.net">>,
        origin_realm => <<"example.net">>,
        diameter_file => <<"diameter.json">>,
        config_state_dir => <<"/tmp/opendsc-config-governance-state">>,
        capture_directory => <<"/tmp/opendsc-config-governance-capture">>,
        capture_storage_quota_bytes => 1048576
    }.

default_bootstrap() ->
    #{
        application_modules => #{
            16777251 => #{alias => s6a, dictionary => opendsc_s6a_r19}
        }
    }.
sctp_peer_fields_test() ->
    Sctp = (peer())#{
        <<"transport">> => <<"sctp">>,
        <<"address">> => null,
        <<"addresses">> => [<<"127.0.0.1">>, <<"127.0.0.3">>],
        <<"local_addresses">> => [<<"127.0.0.2">>, <<"127.0.0.4">>],
        <<"bind_device">> => <<"vrf-a">>
    },
    Good = maps:remove(<<"local_address">>, maps:remove(<<"address">>, Sctp)),
    Context = decode_context(),
    {ok, [P], []} = opendsc_config:decode(
        json:encode(#{<<"schema_version">> => 1, <<"peers">> => [Good]}), Context
    ),
    ?assertEqual(sctp, maps:get(transport, P)),
    ?assertEqual(2, length(maps:get(addresses, P))),
    ?assertEqual(<<"vrf-a">>, maps:get(bind_device, P)),
    Invalid = [
        Good#{<<"addresses">> => [<<"127.0.0.1">>]},
        Good#{<<"addresses">> => [<<"127.0.0.1">>, <<"127.0.0.1">>]},
        Good#{<<"addresses">> => [<<"127.0.0.1">>, <<"::1">>]},
        Good#{<<"addresses">> => [<<"127.0.0.1">>, <<"127.0.0.3">>, <<"127.0.0.5">>]},
        Good#{<<"address">> => <<"127.0.0.1">>},
        Good#{<<"bind_device">> => <<"bad/dev">>},
        Good#{<<"bind_device">> => <<"a-very-long-device-name">>},
        Good#{<<"transport">> => <<"udp">>},
        Good#{<<"sctp_parameters">> => <<"missing">>},
        (peer())#{<<"addresses">> => [<<"127.0.0.1">>, <<"127.0.0.3">>]}
    ],
    reject_peers(Invalid, Good, Context).

reject_peers(Invalid) ->
    reject_peers(Invalid, peer(), decode_context()).

reject_peers(Invalid, Valid, Context) ->
    Companion = (peer())#{
        <<"id">> => <<"valid-companion">>,
        <<"diameter_host">> => <<"valid-companion.example.net">>,
        <<"direction">> => <<"outbound">>,
        <<"port">> => 3869
    },
    ?assertMatch(
        {ok, [_, _], []},
        opendsc_config:decode(
            json:encode(#{<<"schema_version">> => 1, <<"peers">> => [Companion, Valid]}), Context
        )
    ),
    lists:foreach(
        fun(Bad) ->
            ?assertMatch(
                {error, _},
                opendsc_config:decode(
                    json:encode(#{<<"schema_version">> => 1, <<"peers">> => [Companion, Bad]}),
                    Context
                )
            )
        end,
        Invalid
    ).

reject_routes(Invalid, Document) ->
    Companion = #{<<"realm">> => <<"valid-companion.example.net">>, <<"peer_id">> => <<"in">>},
    Other = Companion#{<<"realm">> => <<"valid-baseline.example.net">>},
    ?assertMatch(
        {ok, #{routes := [_, _]}, []},
        decode_operational(
            json:encode(Document#{<<"routes">> => [Companion, Other]})
        )
    ),
    lists:foreach(
        fun(Bad) ->
            ?assertMatch(
                {error, _},
                decode_operational(
                    json:encode(Document#{<<"routes">> => [Companion, Bad]})
                )
            )
        end,
        Invalid
    ).

decode(Data) -> opendsc_config:decode(Data, decode_context()).
decode_operational(Data) -> opendsc_config:decode_operational(Data, decode_context()).

decode_context() ->
    #{}.

peer() ->
    #{
        <<"id">> => <<"in">>,
        <<"diameter_host">> => <<"in.example.net">>,
        <<"diameter_realm">> => <<"example.net">>,
        <<"direction">> => <<"inbound">>,
        <<"address">> => <<"127.0.0.1">>,
        <<"local_address">> => <<"127.0.0.2">>,
        <<"local_port">> => 3868
    }.
test_dir() -> filename:dirname(code:which(?MODULE)).

with_warm_history_stubs(Fun) ->
    Parent = self(),
    Service = fun
        ({add_peer, #{id := Id}, _Revision, _ChangeId, _Deadline}) ->
            Ref = make_ref(),
            Parent ! {stub_added, Id, Ref},
            {ok, Ref};
        ({remove_peer, Id, Refs, _Deadline}) ->
            Parent ! {stub_removed, Id, Refs},
            {ok, Refs}
    end,
    Registry = fun
        ({abort_change, _ChangeId}) -> ok;
        ({begin_doic_publication, _Token, _Version}) -> ok;
        ({end_doic_publication, _Token, _Version}) -> ok
    end,
    with_named_stub(opendsc_service, Service, fun() ->
        with_named_stub(opendsc_registry, Registry, Fun)
    end).

with_named_stub(Name, Handler, Fun) ->
    Parent = self(),
    Pid = spawn_link(fun() ->
        true = register(Name, self()),
        Parent ! {named_stub_ready, Name, self()},
        named_stub_loop(Handler)
    end),
    Monitor = monitor(process, Pid),
    receive
        {named_stub_ready, Name, Pid} -> ok
    after 1000 -> error({named_stub_not_ready, Name})
    end,
    try
        Fun()
    after
        unlink(Pid),
        Pid ! stop,
        receive
            {'DOWN', Monitor, process, Pid, normal} -> ok;
            {'DOWN', Monitor, process, Pid, Reason} -> error({named_stub_failed, Name, Reason})
        after 1000 -> error({named_stub_stop_timeout, Name})
        end
    end.

named_stub_loop(Handler) ->
    receive
        {'$gen_call', From, Request} ->
            gen:reply(From, Handler(Request)),
            named_stub_loop(Handler);
        stop ->
            ok
    end.

with_guard_stub(Fun) ->
    Parent = self(),
    Pid = spawn_link(fun() ->
        true = register(necto_config_guard, self()),
        Parent ! {guard_stub_ready, self()},
        guard_stub_loop(#{
            enforcer => self(),
            authority => undefined,
            authority_monitor => undefined,
            armed => undefined,
            armed_deadline => undefined,
            active_version => undefined,
            persisted_version => undefined,
            ready => false,
            quiescing => false,
            prepared => false,
            fenced => false
        })
    end),
    Monitor = monitor(process, Pid),
    receive
        {guard_stub_ready, Pid} -> ok
    after 1000 -> error(guard_stub_not_ready)
    end,
    Registry =
        case whereis(opendsc_registry) of
            undefined ->
                {ok, Owned} = opendsc_registry:start_link([]),
                {owned, Owned};
            _ ->
                existing
        end,
    try
        Fun()
    after
        case Registry of
            {owned, OwnedPid} -> ok = gen_server:stop(OwnedPid);
            existing -> ok
        end,
        unlink(Pid),
        Pid ! stop,
        receive
            {'DOWN', Monitor, process, Pid, normal} -> ok;
            {'DOWN', Monitor, process, Pid, Reason} -> error({guard_stub_failed, Reason})
        after 1000 -> error(guard_stub_stop_timeout)
        end
    end.

guard_stub_loop(State) ->
    receive
        {'$gen_call', From, Request} ->
            case {maps:get(exit_next_call, State, undefined), Request} of
                {_, {set_budget, Budget}} ->
                    gen:reply(From, ok),
                    guard_stub_loop(State#{budget => Budget});
                {complete, {complete, _, _, _}} ->
                    ok;
                {persisted, {persisted, _}} ->
                    ok;
                _ ->
                    State1 = guard_stub_request_state(Request, State),
                    {reply, Reply, Next} = necto_config_guard:handle_call(Request, From, State1),
                    gen:reply(From, Reply),
                    guard_stub_loop(Next)
            end;
        {control, {active_version, Version}, Caller} ->
            Caller ! guard_stub_controlled,
            guard_stub_loop(State#{active_version => Version});
        {control, expire_next_completion, Caller} ->
            Caller ! guard_stub_controlled,
            guard_stub_loop(State#{expire_next_completion => true});
        {control, {exit_next_call, Call}, Caller} ->
            Caller ! guard_stub_controlled,
            guard_stub_loop(State#{exit_next_call => Call});
        {control, fence, Caller} ->
            Caller ! guard_stub_controlled,
            guard_stub_loop(State#{fenced => true});
        {control, fence_next_persisted, Caller} ->
            Caller ! guard_stub_controlled,
            guard_stub_loop(State#{fence_next_persisted => true});
        {control, unregister, Caller} ->
            true = unregister(necto_config_guard),
            Caller ! guard_stub_controlled,
            guard_stub_loop(State);
        stop ->
            ok;
        _ ->
            guard_stub_loop(State)
    end.

guard_stub_request_state({complete, _, _, _}, #{expire_next_completion := true} = State) ->
    (maps:remove(expire_next_completion, State))#{
        armed_deadline => erlang:monotonic_time(millisecond) - 1
    };
guard_stub_request_state({persisted, _}, #{fence_next_persisted := true} = State) ->
    (maps:remove(fence_next_persisted, State))#{fenced => true};
guard_stub_request_state(_Request, State) ->
    State.

guard_stub_control(Control) ->
    necto_config_guard ! {control, Control, self()},
    receive
        guard_stub_controlled -> ok
    after 1000 -> error(guard_stub_unavailable)
    end.

with_runtime_manager(Fun) ->
    with_runtime_manager(#{}, Fun).

with_runtime_manager(Overrides, Fun) ->
    with_test_audit(fun() ->
        opendsc_config_test_support:with_alarm_stub(fun() ->
            with_runtime_manager_fixture(Overrides, Fun)
        end)
    end).

with_test_audit(Fun) ->
    Token = base64:encode(crypto:strong_rand_bytes(32), #{mode => urlsafe, padding => false}),
    Digest = binary:encode_hex(crypto:hash(sha256, Token), lowercase),
    Users = [
        #{
            <<"user_id">> => <<"admin">>,
            <<"role">> => <<"administrator">>,
            <<"enabled">> => true,
            <<"tokens">> => [
                #{<<"token_id">> => <<"seed">>, <<"token_digest">> => Digest, <<"created_at">> => 1}
            ]
        }
    ],
    {ok, Audit} = necto_audit:start_link(#{
        write => fun(_, _, _) -> ok end,
        recover => fun(_) -> {ok, []} end,
        sequence => necto_audit:sequence_test()
    }),
    unlink(Audit),
    persistent_term:put({?MODULE, test_credentials}, {Token, Users}),
    try
        Fun()
    after
        persistent_term:erase({?MODULE, test_credentials}),
        ok = gen_server:stop(Audit)
    end.

test_seed_document() ->
    with_test_users(runtime_document([])).

with_test_users(Document) ->
    {_, Users} = persistent_term:get({?MODULE, test_credentials}),
    Document#{<<"management_users">> => Users}.

audited_apply(Version, Candidate) ->
    {Token, Users} = persistent_term:get({?MODULE, test_credentials}),
    CandidateWithUsers =
        case Candidate of
            Map when is_map(Map) ->
                Map#{<<"management_users">> => Users};
            Encoded when is_binary(Encoded); is_list(Encoded) ->
                (json:decode(iolist_to_binary(Encoded)))#{<<"management_users">> => Users}
        end,
    Input =
        case Candidate of
            InputBytes when is_binary(InputBytes); is_list(InputBytes) ->
                iolist_to_binary(json:encode(CandidateWithUsers));
            _ ->
                CandidateWithUsers
        end,
    command_result(opendsc_config:command(Token, {apply, Version, Input})).

audited_rollback(Version, Target) ->
    {Token, _Users} = persistent_term:get({?MODULE, test_credentials}),
    command_result(opendsc_config:command(Token, {rollback, Version, Target})).

command_result({error, #{reason := Reason, operation_id := Id}}) when is_binary(Id) ->
    {error, Reason};
command_result(Result) ->
    Result.

with_runtime_manager_fixture(Overrides, Fun) ->
    with_unconfirmed_manager_fixture(Overrides, fun(Fixture) ->
        {ok, _} = opendsc_config:confirm_start(),
        Fun(Fixture)
    end).

with_unconfirmed_manager(Overrides, Fun) ->
    with_test_audit(fun() ->
        opendsc_config_test_support:with_alarm_stub(fun() ->
            with_unconfirmed_manager_fixture(Overrides, Fun)
        end)
    end).

with_unconfirmed_manager_fixture(Overrides, Fun) ->
    opendsc_config_test_support:with_fixture("/tmp", fun(#{directory := Directory} = Fixture) ->
        Primary = maps:get(diameter_file, Fixture),
        StateDir = maps:get(config_state_dir, Fixture),
        ReleaseRoot = filename:join(Directory, "release"),
        ok = file:make_dir(ReleaseRoot),
        ok = opendsc_config_test_support:write_document(Fixture, test_seed_document()),
        BootstrapInput = maps:merge(
            maps:merge(
                default_bootstrap(),
                (base())#{diameter_file => Primary, config_state_dir => StateDir}
            ),
            Overrides
        ),
        {ok, Bootstrap} = opendsc_config:bootstrap(BootstrapInput),
        {ok, Store} = opendsc_config_store:prepare(#{
            diameter_file => Primary,
            config_state_dir => StateDir,
            release_root => ReleaseRoot
        }),
        {ok, Pid} = opendsc_config:start_link(#{bootstrap => Bootstrap, store => Store}),
        try
            ok = opendsc_config:commit_boot(),
            Fun(Fixture)
        after
            case is_process_alive(Pid) of
                true -> ok = gen_server:stop(Pid);
                false -> ok
            end
        end
    end).

with_fallback_manager(Fun) ->
    with_unconfirmed_fallback_manager(fun(Fixture) ->
        {ok, _} = opendsc_config:confirm_start(),
        Fun(Fixture)
    end).

with_unconfirmed_fallback_manager(Fun) ->
    with_unconfirmed_fallback_manager(
        fun(#{diameter_file := Primary} = Fixture, _Bootstrap, _Options) ->
            ok = file:write_file(Primary, <<"{invalid">>),
            Fixture
        end,
        Fun
    ).

with_unconfirmed_fallback_manager(Prepare, Fun) ->
    with_recovery_fixture(Prepare, fun(Fixture, Bootstrap, RecoveryStore) ->
        {ok, Pid} = opendsc_config:start_link(#{
            bootstrap => Bootstrap, store => RecoveryStore
        }),
        try
            ok = opendsc_config:commit_boot(),
            Fun(Fixture)
        after
            ok = gen_server:stop(Pid)
        end
    end).

candidate_first_recovery_fixture(Prepare, Fun) ->
    with_test_audit(fun() ->
        opendsc_config_test_support:with_alarm_stub(fun() ->
            opendsc_config_test_support:with_fixture(
                "/tmp",
                fun(#{directory := Directory} = Fixture) ->
                    Primary = maps:get(diameter_file, Fixture),
                    StateDir = maps:get(config_state_dir, Fixture),
                    ReleaseRoot = filename:join(Directory, "release"),
                    ok = file:make_dir(ReleaseRoot),
                    ok = file:make_dir(filename:join(StateDir, "versions")),
                    ok = file:change_mode(ReleaseRoot, 8#700),
                    ok = file:change_mode(StateDir, 8#700),
                    ok = file:change_mode(filename:join(StateDir, "versions"), 8#700),
                    BootstrapInput = maps:merge(
                        (base())#{
                            diameter_file => Primary,
                            config_state_dir => StateDir,
                            config_persist_retry_ms => 60000
                        },
                        #{}
                    ),
                    {ok, Bootstrap} = opendsc_config:bootstrap(BootstrapInput),
                    Options = #{
                        diameter_file => Primary,
                        config_state_dir => StateDir,
                        release_root => ReleaseRoot
                    },
                    PreparedFixture = Prepare(Fixture, Bootstrap, Options),
                    {ok, Store} = opendsc_config_store:prepare(Options),
                    Fun(PreparedFixture, Bootstrap, Store)
                end
            )
        end)
    end).

with_recovery_fixture(Prepare, Fun) ->
    with_recovery_fixture(#{}, Prepare, Fun).

with_recovery_fixture(Overrides, Prepare, Fun) ->
    with_test_audit(fun() ->
        opendsc_config_test_support:with_alarm_stub(fun() ->
            opendsc_config_test_support:with_fixture(
                "/tmp",
                fun(#{directory := Directory} = Fixture) ->
                    Primary = maps:get(diameter_file, Fixture),
                    StateDir = maps:get(config_state_dir, Fixture),
                    ReleaseRoot = filename:join(Directory, "release"),
                    ok = file:make_dir(ReleaseRoot),
                    ok = opendsc_config_test_support:write_document(Fixture, test_seed_document()),
                    BootstrapInput = maps:merge(
                        maps:merge(
                            default_bootstrap(),
                            (base())#{
                                diameter_file => Primary,
                                config_state_dir => StateDir,
                                config_persist_retry_ms => 60000
                            }
                        ),
                        Overrides
                    ),
                    {ok, Bootstrap} = opendsc_config:bootstrap(BootstrapInput),
                    Options = #{
                        diameter_file => Primary,
                        config_state_dir => StateDir,
                        release_root => ReleaseRoot
                    },
                    {ok, SeedStore} = opendsc_config_store:prepare(Options),
                    {ok, SeedPid} = opendsc_config:start_link(#{
                        bootstrap => Bootstrap, store => SeedStore
                    }),
                    try
                        ok = opendsc_config:commit_boot(),
                        {ok, _} = opendsc_config:confirm_start()
                    after
                        ok = gen_server:stop(SeedPid)
                    end,
                    PreparedFixture = Prepare(Fixture, Bootstrap, Options),
                    {ok, RecoveryStore} = opendsc_config_store:prepare(Options),
                    Fun(PreparedFixture, Bootstrap, RecoveryStore)
                end
            )
        end)
    end).

retry_write_hook(Target, Failure, Parent) when is_atom(Target) ->
    retry_write_hook([Target], Failure, Parent);
retry_write_hook(Targets, Failure, Parent) ->
    fun
        ({Kind, temporary_open}, Version) ->
            case lists:member(Kind, Targets) of
                true ->
                    Parent ! {retry_write, Kind, Version},
                    case atomics:get(Failure, 1) of
                        1 -> {return, {error, enospc}};
                        0 -> continue
                    end;
                false ->
                    continue
            end;
        (_, _) ->
            continue
    end.

guard_loss_retry_hook(Targets, LostDuring, Failure, Parent) ->
    Trace = retry_write_hook(Targets, Failure, Parent),
    fun(Point, Version) ->
        case {Point, atomics:get(Failure, 1)} of
            {{LostDuring, temporary_open}, 0} ->
                Result = Trace(Point, Version),
                guard_stub_control(unregister),
                Result;
            {{LostDuring, temporary_open}, 2} ->
                Parent ! {retry_write, LostDuring, Version},
                guard_stub_control(unregister),
                {return, {error, enospc}};
            _ ->
                Trace(Point, Version)
        end
    end.

persistence_fault_hook(Target, Failure, Parent) ->
    fun(Point, Version) ->
        case Point of
            {primary, temporary_open} -> Parent ! {retry_write, primary, Version};
            _ -> ok
        end,
        case Point =:= Target andalso atomics:get(Failure, 1) =:= 1 of
            true ->
                Parent ! {persistence_fault, Point, Version},
                Reason =
                    case Point of
                        {_, write} -> enospc;
                        _ -> eio
                    end,
                {return, {error, Reason}};
            false ->
                continue
        end
    end.

await_persistence_fault(Point) ->
    receive
        {persistence_fault, Point, Version} -> Version
    after 1000 -> error({persistence_fault_not_reached, Point})
    end.

retry_timer(Pid) ->
    maps:get(retry_timer, sys:get_state(Pid)).

fire_retry(Pid, Timer, Token) ->
    ?assert(is_integer(erlang:cancel_timer(Timer))),
    Pid ! {retry_persistence, Token},
    ok.

await_retry_write(Target, Version) ->
    receive
        {retry_write, Target, Version} -> ok;
        {retry_write, Target, Other} -> error({unexpected_retry_version, Target, Other})
    after 1000 -> error({retry_not_attempted, Target, Version})
    end.

retry_writes(Target) ->
    receive
        {retry_write, Target, Version} -> [Version | retry_writes(Target)]
    after 0 -> []
    end.

stored_version(Path) ->
    {ok, Bytes} = file:read_file(Path),
    maps:get(<<"version">>, json:decode(Bytes)).

temporary_paths(Target, Kind) ->
    Parent = filename:dirname(Target),
    Prefix = ".opendsc-config-" ++ atom_to_list(Kind) ++ "-",
    {ok, Names} = file:list_dir(Parent),
    [
        filename:join(Parent, Name)
     || Name <- Names, lists:prefix(Prefix, Name), lists:suffix(".tmp", Name)
    ].

persistence_alarm_events() ->
    alarm_events(configuration_persistence_failed).

alarm_events(Type) ->
    [
        element(1, Event)
     || {AlarmType, _, _, Event} <- opendsc_config_test_support:alarm_submissions(),
        AlarmType =:= Type
    ].

with_alarm_unavailable(Fun) ->
    Pid = whereis(necto_alarm),
    ?assert(is_pid(Pid)),
    true = unregister(necto_alarm),
    try
        Fun()
    after
        true = register(necto_alarm, Pid)
    end.

wait_for_alarm_events(Type, Expected, Attempts) when Attempts > 0 ->
    case alarm_events(Type) of
        Expected ->
            ok;
        _ ->
            timer:sleep(10),
            wait_for_alarm_events(Type, Expected, Attempts - 1)
    end;
wait_for_alarm_events(Type, Expected, 0) ->
    ?assertEqual(Expected, alarm_events(Type)).

alarm_delivery_errors(Events) ->
    [
        Detail
     || #{
            <<"event">> := <<"diameter.integration.error">>,
            <<"reason">> := #{
                <<"category">> := <<"alarm_condition_delivery_failed">>,
                <<"detail">> := Detail
            }
        } <- Events
    ].

with_config_log_capture(Fun) ->
    Primary = logger:get_primary_config(),
    ok = logger:set_primary_config(level, all),
    try
        _ = captured_config_logs(),
        ok = logger:add_handler(opendsc_config_retry_capture, opendsc_capture_handler, #{
            level => all, config => #{owner => self()}
        }),
        try
            Fun()
        after
            ok = logger:remove_handler(opendsc_config_retry_capture),
            _ = captured_config_logs()
        end
    after
        ok = logger:set_primary_config(level, maps:get(level, Primary))
    end.

captured_config_logs() ->
    receive
        {json_log, Bytes} -> [json:decode(Bytes) | captured_config_logs()]
    after 0 -> []
    end.

migration_events(Events) ->
    [
        Details
     || #{<<"event">> := <<"config.migrated">>, <<"details">> := Details} <- Events
    ].

event_versions(Name, Events) ->
    [
        maps:get(<<"version">>, maps:get(<<"details">>, Event))
     || #{<<"event">> := EventName} = Event <- Events, EventName =:= Name
    ].

runtime_document(Routes) ->
    #{
        <<"schema_version">> => 1,
        <<"peers">> => [runtime_peer()],
        <<"routes">> => Routes,
        <<"backends">> => [],
        <<"partners">> => [],
        <<"roles">> => [],
        <<"sctp_parameter_sets">> => #{},
        <<"diameter_timer_sets">> => #{}
    }.

runtime_peer() ->
    #{
        <<"id">> => <<"out">>,
        <<"diameter_host">> => <<"out.example.net">>,
        <<"diameter_realm">> => <<"example.net">>,
        <<"direction">> => <<"outbound">>,
        <<"address">> => <<"127.0.0.2">>,
        <<"local_address">> => <<"127.0.0.1">>,
        <<"local_port">> => 0,
        <<"port">> => 3869
    }.

runtime_route(Realm) ->
    #{<<"realm">> => Realm, <<"peer_id">> => <<"out">>}.

spawn_apply_caller(Parent, Id, Version, Candidate) ->
    spawn_monitor(fun() ->
        Parent ! {apply_caller_ready, Id},
        Parent ! {apply_caller_result, Id, capture_apply(Version, Candidate)}
    end).

capture_apply(Version, Candidate) ->
    try audited_apply(Version, Candidate) of
        Result -> Result
    catch
        exit:Reason -> {caller_exit, Reason}
    end.

wait_for_queue(_Pid, 0, _Attempts) ->
    true;
wait_for_queue(Pid, Needed, Attempts) when Attempts > 0 ->
    case process_info(Pid, message_queue_len) of
        {message_queue_len, Count} when Count >= Needed ->
            true;
        _ ->
            timer:sleep(1),
            wait_for_queue(Pid, Needed, Attempts - 1)
    end;
wait_for_queue(_Pid, _Needed, _Attempts) ->
    false.

receive_apply_result(Id, {_Pid, Ref}) ->
    receive
        {apply_caller_result, Id, Result} ->
            receive
                {'DOWN', Ref, process, _, _} -> ok
            after 1000 -> ok
            end,
            Result;
        {'DOWN', Ref, process, _, Reason} ->
            {caller_exit, Reason}
    after 10000 ->
        error({apply_caller_timeout, Id})
    end.

wait_for_version(_Version, 0) ->
    error(apply_did_not_finish_after_caller_timeout);
wait_for_version(Version, Attempts) ->
    case opendsc_config:snapshot() of
        {ok, #{version := Version}} ->
            ok;
        _ ->
            timer:sleep(10),
            wait_for_version(Version, Attempts - 1)
    end.

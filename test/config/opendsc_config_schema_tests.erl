-module(opendsc_config_schema_tests).
-include_lib("eunit/include/eunit.hrl").
-export([malformed_trials/2]).

file_and_api_share_validation_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(#{peers_file := Path}) ->
        Document = document(),
        Expected = opendsc_config_schema:decode(Document, context()),
        ?assertMatch({ok, #{peers := [_], routes := []}, _}, Expected),
        ?assertEqual(Expected, opendsc_config_schema:decode(json:encode(Document), context())),
        ok = file:write_file(Path, json:encode(Document)),
        ?assertEqual(Expected, opendsc_config_schema:read(Path, context())),
        Bad = Document#{<<"peers">> => [peer(), null]},
        ?assertMatch({error, _}, opendsc_config_schema:decode(Bad, context())),
        ?assertMatch({error, _}, opendsc_config_schema:decode(json:encode(Bad), context())),
        ok = file:write_file(Path, json:encode(Bad)),
        ?assertMatch({error, _}, opendsc_config_schema:read(Path, context())),
        ok = file:delete(Path),
        ?assertMatch({error, _}, opendsc_config_schema:read(Path, context()))
    end).

partner_origin_node_types_test() ->
    TypedPeer = (peer())#{<<"s6a_node_type">> => <<"mme">>},
    {ok, #{peers := Peers}, _} = opendsc_config_schema:decode(
        (document())#{<<"peers">> => [TypedPeer]}, context()
    ),
    Mapping = #{<<"origin_host">> => <<"Relay-Origin.Example">>, <<"node_type">> => <<"sgsn">>},
    Partner = #{
        <<"id">> => <<"partner-a">>,
        <<"peer_ids">> => [<<"in">>],
        <<"on_reject">> => #{<<"action">> => <<"discard">>},
        <<"origin_node_types">> => [Mapping]
    },
    {ok, #{partners := [Normalized]}} =
        opendsc_config_schema:validate_f12_candidates([Partner], [], Peers),
    ?assertMatch(
        [#{origin_host := <<"Relay-Origin.Example">>, node_type := sgsn}],
        maps:get(origin_node_types, Normalized)
    ),
    Policy = opendsc_screening:compile(Normalized),
    ?assertEqual(sgsn, maps:get(<<"relay-origin.example">>, maps:get(origin_node_types, Policy))),
    Duplicate = Mapping#{<<"origin_host">> => <<"relay-origin.example">>},
    ?assertMatch(
        {error, _},
        opendsc_config_schema:validate_f12_candidates(
            [Partner#{<<"origin_node_types">> => [Mapping, Duplicate]}], [], Peers
        )
    ),
    ?assertMatch(
        {error, _},
        opendsc_config_schema:validate_f12_candidates(
            [Partner#{<<"origin_node_types">> => [Mapping#{<<"node_type">> => <<"hss">>}]}],
            [],
            Peers
        )
    ),
    DirectHost = maps:get(origin_host, hd(Peers)),
    Conflict = #{<<"origin_host">> => DirectHost, <<"node_type">> => <<"sgsn">>},
    ?assertMatch(
        {error, _},
        opendsc_config_schema:validate_f12_candidates(
            [Partner#{<<"origin_node_types">> => [Conflict]}], [], Peers
        )
    ),
    ?assertMatch(
        {ok, _},
        opendsc_config_schema:validate_f12_candidates(
            [Partner#{<<"origin_node_types">> => [Conflict#{<<"node_type">> => <<"mme">>}]}],
            [],
            Peers
        )
    ),
    Managed = (document())#{
        <<"schema_version">> => 3,
        <<"peers">> => [TypedPeer],
        <<"partners">> => [Partner],
        <<"roles">> => []
    },
    {ok, Operational, _} = opendsc_config_schema:decode(Managed, (context())#{source => runtime}),
    ?assertMatch(
        {ok, #{partners := [#{origin_node_types := [#{node_type := sgsn}]}]}, _},
        opendsc_config_schema:decode(
            opendsc_config_store:canonical_operational(Operational),
            (context())#{source => runtime}
        )
    ).

peer_s6a_node_type_test() ->
    lists:foreach(
        fun({Input, Expected}) ->
            Document = (document())#{
                <<"peers">> => [(peer())#{<<"s6a_node_type">> => Input}]
            },
            {ok, #{peers := [#{s6a_node_type := Expected}]} = Operational, _} =
                opendsc_config_schema:decode(Document, context()),
            ?assertMatch(
                {ok, #{peers := [#{s6a_node_type := Expected}]}, _},
                opendsc_config_schema:decode(
                    opendsc_config_store:canonical_operational(Operational),
                    (context())#{source => runtime}
                )
            )
        end,
        [
            {<<"mme">>, mme},
            {<<"sgsn">>, sgsn},
            {<<"combined">>, combined}
        ]
    ),
    Bad = (document())#{<<"peers">> => [(peer())#{<<"s6a_node_type">> => <<"hss">>}]},
    ?assertMatch({error, _}, opendsc_config_schema:decode(Bad, context())).

peer_administrative_state_defaults_enabled_and_validates_boolean_test() ->
    Base = document(),
    {ok, #{peers := [DefaultPeer]}, _} = opendsc_config_schema:decode(Base, context()),
    ?assertEqual(true, maps:get(enabled, DefaultPeer)),
    {ok, #{peers := [DisabledPeer]}, _} = opendsc_config_schema:decode(
        Base#{<<"peers">> => [(peer())#{<<"enabled">> => false}]}, context()
    ),
    ?assertEqual(false, maps:get(enabled, DisabledPeer)),
    lists:foreach(
        fun(Invalid) ->
            ?assertMatch(
                {error, _},
                opendsc_config_schema:decode(
                    Base#{<<"peers">> => [(peer())#{<<"enabled">> => Invalid}]}, context()
                )
            )
        end,
        [null, 0, <<"false">>, []]
    ).

peer_diameter_identity_keys_migrate_and_round_trip_test() ->
    LegacyPeer = peer(),
    CurrentPeer =
        (maps:without([<<"origin_host">>, <<"origin_realm">>], LegacyPeer))#{
            <<"diameter_host">> => <<"in.example.net">>,
            <<"diameter_realm">> => <<"example.net">>
        },
    Legacy = document(),
    {ok, LegacyOperational, #{source_schema := 2, migrated := true}} =
        opendsc_config_schema:decode(Legacy, context()),
    ?assertMatch(#{schema_version := 6}, LegacyOperational),
    LegacyExport = json:decode(
        opendsc_config_store:canonical_operational(LegacyOperational)
    ),
    [MigratedPeer] = maps:get(<<"peers">>, LegacyExport),
    ?assertEqual(<<"in.example.net">>, maps:get(<<"diameter_host">>, MigratedPeer)),
    ?assertEqual(<<"example.net">>, maps:get(<<"diameter_realm">>, MigratedPeer)),
    ?assertNot(maps:is_key(<<"origin_host">>, MigratedPeer)),
    ?assertNot(maps:is_key(<<"origin_realm">>, MigratedPeer)),

    Current = Legacy#{
        <<"schema_version">> => 6,
        <<"peers">> => [CurrentPeer],
        <<"backends">> => [],
        <<"partners">> => [],
        <<"roles">> => []
    },
    {ok, CurrentOperational, #{source_schema := 6, migrated := false}} =
        opendsc_config_schema:decode(Current, context()),
    ?assertMatch(
        #{schema_version := 6, peers := [#{origin_host := <<"in.example.net">>}]},
        CurrentOperational
    ),
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(
            Current#{<<"peers">> => [LegacyPeer]}, context()
        )
    ),
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(
            Legacy#{<<"peers">> => [CurrentPeer]}, context()
        )
    ),
    DuplicatePeer = CurrentPeer#{
        <<"id">> => <<"duplicate">>,
        <<"diameter_host">> => <<"IN.EXAMPLE.NET">>
    },
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(
            Current#{<<"peers">> => [CurrentPeer, DuplicatePeer]}, context()
        )
    ).

shipped_peer_file_uses_current_schema_test() ->
    {ok, Bytes} = file:read_file("config/peers.json"),
    Document = json:decode(Bytes),
    ?assertMatch(
        {ok, #{schema_version := 6}, #{source_schema := 6, migrated := false}},
        opendsc_config_schema:decode(Document, context())
    ).

f12_policy_candidate_validation_test() ->
    {ok, #{peers := Peers}, _} = opendsc_config_schema:decode(document(), context()),
    ?assertEqual(
        {'DRMP', {0, 1}},
        lists:keyfind('DRMP', 1, opendsc_s6a_r19:avp_arity('ULR'))
    ),
    Partner = #{
        <<"id">> => <<"partner-a">>,
        <<"peer_ids">> => [<<"in">>],
        <<"inbound_origin_realms">> => [<<"Partner.Example">>],
        <<"outbound_destination_realms">> => [<<"home.example">>],
        <<"applications">> => [16777251],
        <<"commands">> => [316],
        <<"on_reject">> => #{<<"action">> => <<"answer">>, <<"result_code">> => 5003},
        <<"remove_avps">> => []
    },
    Role = #{
        <<"realm">> => <<"home.example">>,
        <<"application_id">> => 16777251,
        <<"role">> => <<"proxy">>
    },
    {ok, #{partners := [Normalized], roles := [NormalizedRole]}} =
        opendsc_config_schema:validate_f12_candidates([Partner], [Role], Peers),
    ?assertMatch(#{id := <<"partner-a">>, peer_ids := [<<"in">>]}, Normalized),
    {ok, #{partners := [ProtocolReject]}} = opendsc_config_schema:validate_f12_candidates(
        [
            Partner#{
                <<"on_reject">> => #{<<"action">> => <<"answer">>, <<"result_code">> => 3002}
            }
        ],
        [],
        Peers
    ),
    ?assertMatch(#{on_reject := #{action := answer, result_code := 3002}}, ProtocolReject),
    RemovalRule = #{
        <<"application_id">> => 16777251,
        <<"command_code">> => 316,
        <<"max_depth">> => 1,
        <<"path">> => [#{<<"vendor_id">> => 0, <<"code">> => 301}]
    },
    {ok, #{partners := [WithRemoval]}} = opendsc_config_schema:validate_f12_candidates(
        [Partner#{<<"remove_avps">> => [RemovalRule]}], [], Peers
    ),
    ?assertMatch(
        [
            #{
                application_id := 16777251,
                command_code := 316,
                max_depth := 1,
                path := [#{vendor_id := 0, code := 301}]
            }
        ],
        maps:get(remove_avps, WithRemoval)
    ),
    Policy = opendsc_screening:compile(Normalized),
    ?assertEqual(
        allow, opendsc_screening:check(inbound, <<"partner.example">>, 16777251, 316, Policy)
    ),
    {ok, CompiledRoles} = opendsc_roles:compile([NormalizedRole]),
    ?assertEqual(proxy, opendsc_roles:select(<<"HOME.EXAMPLE">>, 16777251, CompiledRoles)),
    {ok, #{partners := [DenyAll]}} =
        opendsc_config_schema:validate_f12_candidates(
            [
                maps:without(
                    [
                        <<"inbound_origin_realms">>,
                        <<"outbound_destination_realms">>,
                        <<"applications">>,
                        <<"commands">>
                    ],
                    Partner
                )
            ],
            [],
            Peers
        ),
    ?assertMatch(
        {deny, origin_realm, _},
        opendsc_screening:check(
            inbound, <<"partner.example">>, 16777251, 316, opendsc_screening:compile(DenyAll)
        )
    ),
    {ok, #{partners := [Discard]}} = opendsc_config_schema:validate_f12_candidates(
        [Partner#{<<"on_reject">> => #{<<"action">> => <<"discard">>}}], [], Peers
    ),
    ?assertMatch(
        {deny, application, discard},
        opendsc_screening:check(
            inbound, <<"partner.example">>, 0, 316, opendsc_screening:compile(Discard)
        )
    ),
    lists:foreach(
        fun({Partners, Roles}) ->
            ?assertMatch(
                {error, _}, opendsc_config_schema:validate_f12_candidates(Partners, Roles, Peers)
            )
        end,
        [
            {[Partner, Partner], []},
            {[Partner, Partner#{<<"id">> => <<"partner-b">>}], []},
            {[Partner#{<<"peer_ids">> => [<<"missing">>]}], []},
            {[Partner#{<<"peer_ids">> => [<<"in">>, <<"in">>]}], []},
            {[Partner#{<<"inbound_origin_realms">> => [<<"X.EXAMPLE">>, <<"x.example">>]}], []},
            {[Partner#{<<"inbound_origin_realms">> => [<<"bad realm">>]}], []},
            {[Partner#{<<"applications">> => [16#100000000]}], []},
            {[Partner#{<<"commands">> => [-1]}], []},
            {
                [
                    Partner#{
                        <<"on_reject">> => #{
                            <<"action">> => <<"answer">>, <<"result_code">> => 2001
                        }
                    }
                ],
                []
            },
            {
                [
                    Partner#{
                        <<"on_reject">> => #{
                            <<"action">> => <<"answer">>, <<"result_code">> => 4000
                        }
                    }
                ],
                []
            },
            {
                [
                    Partner#{
                        <<"on_reject">> => #{
                            <<"action">> => <<"answer">>, <<"result_code">> => 4999
                        }
                    }
                ],
                []
            },
            {
                [
                    Partner#{
                        <<"on_reject">> => #{
                            <<"action">> => <<"discard">>, <<"result_code">> => 5003
                        }
                    }
                ],
                []
            },
            {[Partner#{<<"remove_avps">> => [#{}]}], []},
            {[Partner#{<<"remove_avps">> => [RemovalRule, RemovalRule]}], []},
            {
                [
                    Partner#{
                        <<"remove_avps">> => [
                            RemovalRule,
                            RemovalRule#{<<"max_depth">> => 2}
                        ]
                    }
                ],
                []
            },
            {
                [
                    Partner#{
                        <<"remove_avps">> => [
                            RemovalRule#{<<"path">> => [#{<<"vendor_id">> => 0, <<"code">> => 263}]}
                        ]
                    }
                ],
                []
            },
            {
                [
                    Partner#{
                        <<"remove_avps">> => [
                            RemovalRule#{<<"path">> => [#{<<"vendor_id">> => 0, <<"code">> => 284}]}
                        ]
                    }
                ],
                []
            },
            {
                [
                    Partner#{
                        <<"remove_avps">> => [
                            RemovalRule,
                            RemovalRule#{<<"path">> => [#{<<"vendor_id">> => 0, <<"code">> => 263}]}
                        ]
                    }
                ],
                []
            },
            {
                [
                    Partner#{
                        <<"remove_avps">> => [
                            RemovalRule#{
                                <<"path">> => [#{<<"vendor_id">> => 10415, <<"code">> => 1028}]
                            }
                        ]
                    }
                ],
                []
            },
            {
                [
                    Partner#{
                        <<"remove_avps">> => [
                            RemovalRule#{
                                <<"max_depth">> => 2,
                                <<"path">> => [
                                    #{<<"vendor_id">> => 0, <<"code">> => 263},
                                    #{<<"vendor_id">> => 0, <<"code">> => 301}
                                ]
                            }
                        ]
                    }
                ],
                []
            },
            {[Partner#{<<"remove_avps">> => [RemovalRule#{<<"application_id">> => 0}]}], []},
            {[Partner#{<<"remove_avps">> => [RemovalRule#{<<"command_code">> => 318}]}], []},
            {[Partner#{<<"remove_avps">> => [RemovalRule#{<<"max_depth">> => 0}]}], []},
            {[Partner#{<<"unknown">> => <<"sensitive-marker">>}], []},
            {[], [Role, Role#{<<"realm">> => <<"HOME.EXAMPLE">>}]},
            {[], [Role#{<<"application_id">> => 42}]},
            {[], [Role#{<<"role">> => <<"redirect">>}]}
        ]
    ),
    {error, Diagnostic} = opendsc_config_schema:validate_f12_candidates(
        [Partner#{<<"unknown">> => <<"sensitive-marker">>}], [], Peers
    ),
    ?assertEqual(nomatch, binary:match(term_to_binary(Diagnostic), <<"sensitive-marker">>)).

schema3_operational_decodes_partner_and_role_test() ->
    Partner = #{
        <<"id">> => <<"partner-a">>,
        <<"peer_ids">> => [<<"in">>],
        <<"inbound_origin_realms">> => [<<"partner.example">>],
        <<"outbound_destination_realms">> => [<<"home.example.net">>],
        <<"applications">> => [16777251],
        <<"commands">> => [316],
        <<"on_reject">> => #{<<"action">> => <<"answer">>, <<"result_code">> => 5003},
        <<"remove_avps">> => []
    },
    Role = #{
        <<"realm">> => <<"home.example.net">>,
        <<"application_id">> => 16777251,
        <<"role">> => <<"proxy">>
    },
    Candidate = (document())#{
        <<"schema_version">> => 3,
        <<"partners">> => [Partner],
        <<"roles">> => [Role]
    },
    ?assertMatch(
        {ok,
            #{
                schema_version := 6,
                backends := [],
                partners := [#{id := <<"partner-a">>}],
                roles := [#{realm := <<"home.example.net">>, role := proxy}]
            },
            #{source_schema := 3, migrated := true}},
        opendsc_config_schema:decode(Candidate, context())
    ).

schema1_to3_migrate_to_schema6_with_empty_backends_and_primary_peer_identity_test() ->
    LegacyPeer = legacy_peer(<<"in">>),
    Candidates = [
        {LegacyPeer, 1, #{}},
        {peer(), 2, #{}},
        {peer(), 3, #{<<"partners">> => [], <<"roles">> => []}}
    ],
    lists:foreach(
        fun({Peer, Version, Extra}) ->
            Root = maps:merge(
                Extra,
                #{<<"schema_version">> => Version, <<"peers">> => [Peer], <<"routes">> => []}
            ),
            {ok, Operational, #{source_schema := Version, migrated := true}} =
                opendsc_config_schema:decode(Root, context()),
            ?assertMatch(
                #{
                    schema_version := 6,
                    backends := [],
                    peers := [#{local_identity := <<"opendsc.example.net">>}]
                },
                Operational
            )
        end,
        Candidates
    ).

schema4_accepts_backend_binding_and_identity_qualified_peer_test() ->
    Backend = #{
        <<"id">> => <<"hss">>,
        <<"module">> => <<"opendsc_app">>,
        <<"local_identity">> => <<"hss.example.net">>,
        <<"applications">> => [16777251],
        <<"alarm_raise_count">> => 8,
        <<"alarm_clear_count">> => 3,
        <<"alarm_window_ms">> => 30000
    },
    Peer = (peer())#{<<"local_identity">> => <<"hss.example.net">>},
    Root = (document())#{
        <<"schema_version">> => 4,
        <<"peers">> => [Peer],
        <<"backends">> => [Backend]
    },
    ?assertMatch(
        {ok,
            #{
                schema_version := 6,
                backends := [
                    #{
                        id := <<"hss">>,
                        module := opendsc_app,
                        local_identity := <<"hss.example.net">>,
                        applications := [16777251],
                        alarm_raise_count := 8,
                        alarm_clear_count := 3,
                        alarm_window_ms := 30000
                    }
                ],
                peers := [#{local_identity := <<"hss.example.net">>}]
            },
            #{source_schema := 4, migrated := true}},
        opendsc_config_schema:decode(Root, context())
    ).

schema4_rejects_unknown_modules_conflicting_owners_and_unhosted_peers_test() ->
    Backend = #{
        <<"id">> => <<"hss">>,
        <<"module">> => <<"opendsc_app">>,
        <<"local_identity">> => <<"hss.example.net">>,
        <<"applications">> => [16777251]
    },
    Base = (document())#{<<"schema_version">> => 4, <<"backends">> => [Backend]},
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(
            Base#{<<"backends">> => [Backend#{<<"module">> => <<"f13_unloaded_backend_xyz">>}]},
            context()
        )
    ),
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(
            Base#{
                <<"backends">> => [
                    Backend,
                    Backend#{<<"id">> => <<"other">>, <<"module">> => <<"opendsc_app">>}
                ]
            },
            context()
        )
    ),
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(
            Base#{<<"peers">> => [(peer())#{<<"local_identity">> => <<"unknown.example.net">>}]},
            context()
        )
    ),
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(
            Base#{
                <<"backends">> => [
                    Backend#{
                        <<"alarm_raise_count">> => 2,
                        <<"alarm_clear_count">> => 2
                    }
                ]
            },
            context()
        )
    ).

schema2_migrates_to_schema6_with_deny_default_policy_test() ->
    Candidate = (document())#{<<"schema_version">> => 2},
    ?assertMatch(
        {ok, #{schema_version := 6, backends := [], partners := [], roles := []}, #{
            source_schema := 2, migrated := true
        }},
        opendsc_config_schema:decode(Candidate, context())
    ).

contextless_inbound_requires_catalogue_test() ->
    Legacy = #{<<"peers">> => [maps:remove(<<"listener_id">>, peer())]},
    ?assertMatch({error, _}, opendsc_config:decode(json:encode(Legacy))),
    ?assertMatch({error, _}, opendsc_config:decode_operational(json:encode(document()))),
    ?assertMatch({error, _}, opendsc_config_schema:decode(document(), #{})),
    ?assertMatch({ok, [_], []}, opendsc_config:decode(json:encode(Legacy), context())),
    Outbound = (maps:remove(<<"listener_id">>, peer()))#{
        <<"direction">> => <<"outbound">>, <<"port">> => 3869
    },
    ?assertMatch(
        {ok, [_], []}, opendsc_config:decode(json:encode((document())#{<<"peers">> => [Outbound]}))
    ).

duplicate_keys_and_remainder_test() ->
    Valid = iolist_to_binary(json:encode(document())),
    Peer = iolist_to_binary(json:encode(peer())),
    ?assertMatch(
        {ok, _, _},
        opendsc_config_schema:decode(<<Valid/binary, " \r\n\t">>, context())
    ),
    lists:foreach(
        fun(Bytes) -> ?assertMatch({error, _}, opendsc_config_schema:decode(Bytes, context())) end,
        [
            <<"{\"schema_version\":1,\"schema_version\":2,\"peers\":[]}">>,
            <<"{\"schema_version\":2,\"peers\":[],\"peers\":[]}">>,
            <<"{\"peers\":[],\"sctp_parameter_sets\":{\"unused\":{\"heartbeat_ms\":1,\"heartbeat_ms\":2}}}">>,
            <<"{\"schema_version\":2,\"peers\":[", Peer/binary,
                "],\"default_route\":{\"peers\":[{\"peer_id\":\"in\"}],\"failover\":{\"on_timeout\":false,\"on_timeout\":true}}}">>,
            <<Valid/binary, "{}">>,
            <<Valid/binary, " null">>,
            <<Valid/binary, 0>>,
            <<"{\"peers\":[],\"unknown\":\"", 255, "\"}">>
        ]
    ).

unknown_fields_and_future_features_test() ->
    Good = document(),
    lists:foreach(
        fun(Bad) -> ?assertMatch({error, _}, opendsc_config_schema:decode(Bad, context())) end,
        [
            Good#{<<"unknown">> => false},
            Good#{<<"tls">> => #{}},
            Good#{<<"policies">> => []},
            Good#{<<"backends">> => []},
            Good#{
                <<"schema_version">> => 3,
                <<"partners">> => [#{<<"id">> => <<"partner-a">>}]
            },
            Good#{peers => []},
            Good#{<<"peers">> => self()},
            Good#{<<"peers">> => [(peer())#{<<"direction">> => inbound}]},
            Good#{<<"peers">> => [(peer())#{<<"id">> => make_ref()}]},
            Good#{<<"peers">> => [(peer())#{<<"id">> => fun() -> ok end}]},
            Good#{<<"peers">> => [(peer())#{<<"transport">> => <<"tls">>}]},
            Good#{<<"peers">> => [(peer())#{<<"extra">> => true}]},
            Good#{<<"routes">> => [(route())#{<<"extra">> => true}]},
            Good#{<<"routes">> => [(route())#{<<"failover">> => #{<<"extra">> => false}}]},
            Good#{
                <<"routes">> => [
                    (route())#{
                        <<"peers">> => [#{<<"peer_id">> => <<"in">>, <<"extra">> => true}]
                    }
                ]
            },
            Good#{<<"default_route">> => false},
            Good#{<<"sctp_parameter_sets">> => #{<<"unused">> => #{<<"heartbeat_ms">> => 0}}},
            Good#{<<"sctp_parameter_sets">> => #{<<"unused">> => #{<<"extra">> => 1}}},
            Good#{<<"sctp_parameter_sets">> => []}
        ]
    ).

unknown_input_is_neither_interned_nor_echoed_test() ->
    lists:foreach(
        fun(_) ->
            Key = <<"f10-unknown-", (binary:encode_hex(crypto:strong_rand_bytes(16)))/binary>>,
            ?assertError(badarg, binary_to_existing_atom(Key, utf8)),
            {error, Diagnostic} = opendsc_config_schema:decode(
                json:encode((document())#{Key => <<"synthetic-private-value">>}), context()
            ),
            ?assertError(badarg, binary_to_existing_atom(Key, utf8)),
            Bytes = term_to_binary(Diagnostic),
            ?assertEqual(nomatch, binary:match(Bytes, Key)),
            ?assertEqual(nomatch, binary:match(Bytes, <<"synthetic-private-value">>))
        end,
        lists:seq(1, 16)
    ).

duplicates_and_references_reject_complete_documents_test() ->
    Other = (peer())#{<<"id">> => <<"other">>, <<"origin_host">> => <<"other.example.net">>},
    lists:foreach(
        fun(Bad) -> ?assertMatch({error, _}, opendsc_config_schema:decode(Bad, context())) end,
        [
            (document())#{<<"peers">> => [peer(), peer()]},
            (document())#{
                <<"peers">> => [peer(), Other#{<<"origin_host">> => <<"IN.EXAMPLE.NET">>}]
            },
            (document())#{<<"routes">> => [route(), route()]},
            (document())#{<<"routes">> => [(route())#{<<"peer_id">> => <<"missing">>}]},
            (document())#{<<"peers">> => [peer(), null]},
            (document())#{<<"routes">> => [route(), null]},
            (document())#{<<"peers">> => [maps:remove(<<"local_address">>, peer())]},
            (document())#{<<"peers">> => [(peer())#{<<"listener_id">> => <<"missing">>}]},
            (document())#{<<"peers">> => [peer(), Other]},
            (document())#{<<"peers">> => [maps:remove(<<"listener_id">>, peer())]},
            (document())#{
                <<"peers">> => [
                    (peer())#{
                        <<"direction">> => <<"outbound">>, <<"port">> => 3869
                    }
                ]
            }
        ]
    ).

legacy_migration_requires_unique_exclusive_assignment_test() ->
    LegacyPeer = maps:remove(<<"listener_id">>, peer()),
    Legacy = #{<<"peers">> => [LegacyPeer], <<"routes">> => [route()]},
    lists:foreach(
        fun(Input) ->
            ?assertMatch(
                {ok,
                    #{
                        schema_version := 6,
                        peers := [#{id := <<"in">>, listener_id := <<"tcp-primary">>}],
                        routes := [#{peers := [#{peer_id := <<"in">>}]}]
                    },
                    _},
                opendsc_config_schema:decode(Input, context())
            )
        end,
        [Legacy, Legacy#{<<"schema_version">> => 1}]
    ),
    Ambiguous = (context())#{
        listener_catalogue => catalogue([
            {<<"tcp-primary">>, tcp, [{127, 0, 0, 1}], 3868},
            {<<"spare">>, tcp, [{127, 0, 0, 1}], 3869}
        ])
    },
    ?assertMatch({error, _}, opendsc_config_schema:decode(Legacy, Ambiguous)),
    Explicit = Ambiguous#{legacy_inbound_listener_map => #{<<"in">> => <<"spare">>}},
    ?assertMatch(
        {ok, #{peers := [#{listener_id := <<"spare">>}]}, _},
        opendsc_config_schema:decode(Legacy, Explicit)
    ),
    Absent = Explicit#{
        legacy_inbound_listener_map => #{
            <<"in">> => <<"spare">>, <<"absent-from-this-source">> => <<"spare">>
        }
    },
    ?assertMatch({ok, _, _}, opendsc_config_schema:decode(Legacy, Absent)),
    lists:foreach(
        fun(BadMap) ->
            ?assertMatch(
                {error, _},
                opendsc_config_schema:decode(Legacy, Ambiguous#{
                    legacy_inbound_listener_map => BadMap
                })
            )
        end,
        [[], #{in => <<"spare">>}, #{<<"in">> => 1}, #{<<"in">> => <<"missing">>}]
    ),
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(
            Legacy#{
                <<"peers">> => [
                    LegacyPeer,
                    LegacyPeer#{
                        <<"id">> => <<"other">>, <<"origin_host">> => <<"other.example.net">>
                    }
                ]
            },
            context()
        )
    ).

legacy_migration_preserves_transport_and_routes_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Import = #{
            <<"tcp4">> => <<"tcp-1">>,
            <<"sctp2">> => <<"sctp-1">>,
            <<"sctp1">> => <<"sctp-explicit">>
        },
        {ok, Bootstrap} = opendsc_config:bootstrap((bootstrap(Fixture))#{
            tcp_listeners => [
                #{addresses => [<<"127.0.0.1">>], port => 3869},
                #{id => <<"tcp-v6">>, addresses => [<<"::1">>], port => 3868}
            ],
            sctp_listeners => [
                #{addresses => [<<"127.0.0.3">>, <<"127.0.0.4">>], port => 3868},
                #{id => <<"sctp-explicit">>, addresses => [<<"127.0.0.7">>], port => 3868}
            ],
            legacy_inbound_listener_map => Import
        }),
        Context = (maps:with([listener_catalogue, legacy_inbound_listener_map], Bootstrap))#{
            source => seed
        },
        Tcp4 = (legacy_peer(<<"tcp4">>))#{<<"address">> => <<"127.0.0.2">>},
        Tcp6 = (legacy_peer(<<"tcp6">>))#{
            <<"address">> => <<"2001:db8::2">>, <<"local_address">> => <<"::1">>
        },
        Sctp2 = (maps:without([<<"address">>, <<"local_address">>], legacy_peer(<<"sctp2">>)))#{
            <<"transport">> => <<"sctp">>,
            <<"addresses">> => [<<"127.0.0.5">>, <<"127.0.0.6">>],
            <<"local_addresses">> => [<<"127.0.0.3">>, <<"127.0.0.4">>],
            <<"sctp_parameters">> => <<"tuned">>
        },
        Sctp1 = (maps:without([<<"address">>, <<"local_address">>], legacy_peer(<<"sctp1">>)))#{
            <<"transport">> => <<"sctp">>,
            <<"addresses">> => [<<"127.0.0.8">>],
            <<"local_addresses">> => [<<"127.0.0.7">>]
        },
        Outbound = (legacy_peer(<<"sctp-out">>))#{
            <<"direction">> => <<"outbound">>,
            <<"transport">> => <<"sctp">>,
            <<"sctp_parameters">> => <<"default">>,
            <<"port">> => 3868
        },
        Legacy = #{
            <<"peers">> => [Tcp4, Tcp6, Sctp2, Sctp1, Outbound],
            <<"routes">> => [
                #{<<"realm">> => <<"legacy.example.net">>, <<"peer_id">> => <<"tcp4">>},
                #{
                    <<"realm">> => <<"pool.example.net">>,
                    <<"application_id">> => 16777251,
                    <<"peers">> => [
                        #{<<"peer_id">> => <<"sctp2">>, <<"priority">> => 9, <<"weight">> => 3},
                        #{<<"peer_id">> => <<"sctp-out">>}
                    ],
                    <<"failover">> => #{<<"on_timeout">> => true}
                }
            ],
            <<"default_route">> => #{<<"peer_id">> => <<"sctp1">>},
            <<"sctp_parameter_sets">> => #{<<"tuned">> => #{<<"heartbeat_ms">> => 5000}}
        },
        CurrentDocument = Legacy#{
            <<"schema_version">> => 2,
            <<"peers">> => [
                Tcp4#{<<"listener_id">> => <<"tcp-1">>},
                Tcp6#{<<"listener_id">> => <<"tcp-v6">>},
                Sctp2#{<<"listener_id">> => <<"sctp-1">>},
                Sctp1#{<<"listener_id">> => <<"sctp-explicit">>},
                Outbound
            ]
        },
        {ok, Expected, #{source_schema := 2, migrated := true}} =
            opendsc_config_schema:decode(CurrentDocument, Context),
        ?assertMatch(
            #{
                schema_version := 6,
                peers := [
                    #{
                        id := <<"tcp4">>,
                        origin_host := <<"tcp4.example.net">>,
                        origin_realm := <<"example.net">>,
                        listener_id := <<"tcp-1">>,
                        address := {127, 0, 0, 2}
                    },
                    #{id := <<"tcp6">>, listener_id := <<"tcp-v6">>},
                    #{
                        id := <<"sctp2">>,
                        listener_id := <<"sctp-1">>,
                        addresses := [{127, 0, 0, 5}, {127, 0, 0, 6}],
                        local_addresses := [{127, 0, 0, 3}, {127, 0, 0, 4}],
                        sctp_params := #{heartbeat_ms := 5000}
                    },
                    #{
                        id := <<"sctp1">>,
                        listener_id := <<"sctp-explicit">>,
                        sctp_params := #{heartbeat_ms := 30000}
                    },
                    #{
                        id := <<"sctp-out">>,
                        direction := outbound,
                        sctp_parameters := <<"default">>,
                        sctp_params := #{heartbeat_ms := 30000}
                    }
                ],
                routes := [
                    #{peers := [#{peer_id := <<"tcp4">>, priority := 1, weight := 1}]},
                    #{
                        application_id := 16777251,
                        peers := [
                            #{peer_id := <<"sctp2">>, priority := 9, weight := 3},
                            #{peer_id := <<"sctp-out">>, priority := 1, weight := 1}
                        ],
                        failover := #{on_timeout := true}
                    }
                ],
                default_route := #{peers := [#{peer_id := <<"sctp1">>}]}
            },
            Expected
        ),
        lists:foreach(
            fun(Input) ->
                {ok, Migrated, Metadata} = opendsc_config_schema:decode(Input, Context),
                ?assertEqual(Expected, Migrated),
                ?assertMatch(#{source_schema := 1, migrated := true}, Metadata)
            end,
            [Legacy, Legacy#{<<"schema_version">> => 1}, json:encode(Legacy)]
        ),
        OtherImport = Context#{legacy_inbound_listener_map => #{<<"tcp4">> => <<"tcp-primary">>}},
        ?assertMatch(
            {ok, Expected, #{source_schema := 2, migrated := true}},
            opendsc_config_schema:decode(CurrentDocument, OtherImport)
        )
    end).

legacy_sources_use_independent_mapping_test() ->
    Import = #{<<"primary">> => <<"tcp-primary">>, <<"fallback">> => <<"spare">>},
    Context = (context())#{
        listener_catalogue => catalogue([
            {<<"tcp-primary">>, tcp, [{127, 0, 0, 1}], 3868},
            {<<"spare">>, tcp, [{127, 0, 0, 1}], 3869},
            {<<"sctp-1">>, sctp, [{127, 0, 0, 1}], 3868}
        ]),
        legacy_inbound_listener_map => Import
    },
    Primary = #{<<"peers">> => [legacy_peer(<<"primary">>)]},
    Fallback = #{<<"peers">> => [legacy_peer(<<"fallback">>)]},
    ?assertMatch(
        {ok, #{peers := [#{id := <<"primary">>, listener_id := <<"tcp-primary">>}]}, _},
        opendsc_config_schema:decode(Primary, Context)
    ),
    ?assertMatch(
        {ok, #{peers := [#{id := <<"fallback">>, listener_id := <<"spare">>}]}, _},
        opendsc_config_schema:decode(Fallback, Context#{source => stored})
    ),
    Both = #{<<"peers">> => [legacy_peer(<<"primary">>), legacy_peer(<<"fallback">>)]},
    ?assertMatch({ok, #{peers := [_, _]}, _}, opendsc_config_schema:decode(Both, Context)),
    ?assertMatch(
        {error, #{reasons := [#{reason := duplicate_assignment}]}},
        opendsc_config_schema:decode(Both, Context#{
            legacy_inbound_listener_map => Import#{<<"fallback">> => <<"tcp-primary">>}
        })
    ),
    ?assertMatch(
        {error, #{reasons := [#{reason := incompatible_listener}]}},
        opendsc_config_schema:decode(Primary, Context#{
            legacy_inbound_listener_map => Import#{<<"primary">> => <<"sctp-1">>}
        })
    ),
    ?assertMatch(
        {error, #{reasons := [#{reason := unknown_listener}]}},
        opendsc_config_schema:decode(Primary, Context#{
            legacy_inbound_listener_map => Import#{<<"absent">> => <<"missing">>}
        })
    ),
    ?assertMatch(
        {error, #{reasons := [#{reason := requires_schema_2}]}},
        opendsc_config_schema:decode(
            Primary#{
                <<"peers">> => [
                    (legacy_peer(<<"primary">>))#{
                        <<"listener_id">> => <<"tcp-primary">>
                    }
                ]
            },
            Context
        )
    ).

legacy_generated_address_and_route_forms_test() ->
    Seed = 1701,
    lists:foreach(fun(Trial) -> legacy_form_trial(Seed, Trial) end, lists:seq(0, 127)).

legacy_form_trial(Seed, Trial) ->
    {Octet, _} = rand:uniform_s(253, rand:seed_s(exsplus, {Seed, Trial + 1, 29})),
    First = integer_to_binary(Octet),
    Next = integer_to_binary(Octet + 1),
    {Local, Remote} =
        case (Trial div 16) rem 2 of
            0 ->
                {
                    [<<"192.0.2.", First/binary>>, <<"192.0.2.", Next/binary>>],
                    [<<"198.51.100.", First/binary>>, <<"198.51.100.", Next/binary>>]
                };
            1 ->
                {
                    [<<"2001:db8:1::", First/binary>>, <<"2001:db8:1::", Next/binary>>],
                    [<<"2001:db8:2::", First/binary>>, <<"2001:db8:2::", Next/binary>>]
                }
        end,
    [Local1, Local2] = Local,
    [Remote1, Remote2] = Remote,
    {Transport, LocalInput, AddressFields} =
        case Trial rem 4 of
            0 ->
                {tcp, [Local1], #{<<"local_address">> => Local1, <<"address">> => Remote1}};
            1 ->
                {sctp, [Local1], #{<<"local_address">> => Local1, <<"address">> => Remote1}};
            2 ->
                {sctp, [Local1], #{<<"local_addresses">> => [Local1], <<"addresses">> => [Remote1]}};
            3 ->
                {sctp, [Local1, Local2], #{
                    <<"local_addresses">> => [Local1, Local2],
                    <<"addresses">> => [Remote1, Remote2]
                }}
        end,
    Id = <<"legacy-", (integer_to_binary(Trial))/binary>>,
    Peer = maps:merge(
        maps:without([<<"address">>, <<"local_address">>], legacy_peer(Id)),
        AddressFields#{<<"transport">> => atom_to_binary(Transport)}
    ),
    Route =
        case (Trial div 4) rem 2 of
            0 ->
                #{<<"realm">> => <<"legacy.example.net">>, <<"peer_id">> => Id};
            1 ->
                #{
                    <<"realm">> => <<"legacy.example.net">>,
                    <<"peers">> => [#{<<"peer_id">> => Id, <<"priority">> => 3, <<"weight">> => 2}]
                }
        end,
    Version =
        case (Trial div 8) rem 2 of
            0 -> #{};
            1 -> #{<<"schema_version">> => 1}
        end,
    Legacy = Version#{<<"peers">> => [Peer], <<"routes">> => [Route]},
    Current = Legacy#{
        <<"schema_version">> => 2,
        <<"peers">> => [Peer#{<<"listener_id">> => <<"endpoint">>}]
    },
    ParsedLocal = [
        begin
            {ok, Address} = inet:parse_address(binary_to_list(A)),
            Address
        end
     || A <- LocalInput
    ],
    Context = #{
        source => seed,
        listener_catalogue => catalogue([{<<"endpoint">>, Transport, ParsedLocal, 3868}])
    },
    {ok, Expected, _} = opendsc_config_schema:decode(Current, Context),
    {ok, Actual, Metadata} = opendsc_config_schema:decode(json:encode(Legacy), Context),
    ?assertEqual(Expected, Actual, #{seed => Seed, trial => Trial}),
    ?assertMatch(
        #{
            peers := [#{id := Id, listener_id := <<"endpoint">>, local_addresses := ParsedLocal}],
            routes := [#{peers := [#{peer_id := Id}]}]
        },
        Actual,
        #{seed => Seed, trial => Trial}
    ),
    ?assertMatch(#{source_schema := 1, migrated := true}, Metadata, #{seed => Seed, trial => Trial}),
    Invalid = Legacy#{
        <<"routes">> => [
            Route,
            #{<<"realm">> => <<"invalid.example.net">>, <<"peer_id">> => <<"missing">>}
        ]
    },
    ?assertMatch(
        {error, _}, opendsc_config_schema:decode(Invalid, Context), #{seed => Seed, trial => Trial}
    ).

inbound_listener_requires_matching_device_test() ->
    Context = context(),
    Catalogue = maps:get(listener_catalogue, Context),
    Endpoint = maps:get(<<"tcp-primary">>, Catalogue),
    BoundContext = Context#{
        listener_catalogue => Catalogue#{
            <<"tcp-primary">> => Endpoint#{device => <<"vrf-a">>}
        }
    },
    BoundPeer = (peer())#{<<"bind_device">> => <<"vrf-a">>},
    OtherPeer = BoundPeer#{<<"bind_device">> => <<"vrf-b">>},
    ?assertMatch(
        {error, #{reasons := [#{reason := incompatible_listener}]}},
        opendsc_config_schema:decode(document(), BoundContext)
    ),
    ?assertMatch(
        {error, #{reasons := [#{reason := incompatible_listener}]}},
        opendsc_config_schema:decode((document())#{<<"peers">> => [OtherPeer]}, BoundContext)
    ),
    ?assertMatch(
        {error, #{reasons := [#{reason := incompatible_listener}]}},
        opendsc_config_schema:decode((document())#{<<"peers">> => [BoundPeer]}, Context)
    ),
    ?assertMatch({ok, _, _}, opendsc_config_schema:decode(document(), Context)),
    ?assertMatch(
        {ok, _, _},
        opendsc_config_schema:decode((document())#{<<"peers">> => [BoundPeer]}, BoundContext)
    ).

sctp_multihomed_listener_requires_matching_device_test() ->
    SctpPeer = (maps:without([<<"address">>, <<"local_address">>], peer()))#{
        <<"transport">> => <<"sctp">>,
        <<"addresses">> => [<<"127.0.0.1">>, <<"127.0.0.2">>],
        <<"local_addresses">> => [<<"127.0.0.1">>, <<"127.0.0.2">>],
        <<"listener_id">> => <<"sctp1">>
    },
    Endpoint = #{
        transport => sctp,
        addresses => [{127, 0, 0, 1}, {127, 0, 0, 2}],
        port => 3868,
        device => <<"vrf-a">>
    },
    BaseContext = context(),
    Catalogue = maps:get(listener_catalogue, BaseContext),
    Context = BaseContext#{listener_catalogue => Catalogue#{<<"sctp1">> => Endpoint}},
    ?assertMatch(
        {error, #{reasons := [#{reason := incompatible_listener}]}},
        opendsc_config_schema:decode((document())#{<<"peers">> => [SctpPeer]}, Context)
    ),
    ?assertMatch(
        {ok, _, _},
        opendsc_config_schema:decode(
            (document())#{<<"peers">> => [SctpPeer#{<<"bind_device">> => <<"vrf-a">>}]}, Context
        )
    ).

legacy_listener_inference_respects_device_test() ->
    Context = context(),
    Catalogue = maps:get(listener_catalogue, Context),
    Endpoint = maps:get(<<"tcp-primary">>, Catalogue),
    BoundEndpoint = Endpoint#{port => 3869, device => <<"vrf-a">>},
    BothContext = Context#{
        listener_catalogue => Catalogue#{<<"device-bound">> => BoundEndpoint}
    },
    LegacyPeer = legacy_peer(<<"in">>),
    Legacy = #{<<"peers">> => [LegacyPeer]},
    ?assertMatch(
        {ok, #{peers := [#{listener_id := <<"tcp-primary">>}]}, _},
        opendsc_config_schema:decode(Legacy, BothContext)
    ),
    ?assertMatch(
        {ok, #{peers := [#{listener_id := <<"device-bound">>}]}, _},
        opendsc_config_schema:decode(
            Legacy#{<<"peers">> => [LegacyPeer#{<<"bind_device">> => <<"vrf-a">>}]},
            BothContext
        )
    ),
    ?assertMatch(
        {error, #{reasons := [#{reason := incompatible_listener}]}},
        opendsc_config_schema:decode(
            Legacy,
            BothContext#{legacy_inbound_listener_map => #{<<"in">> => <<"device-bound">>}}
        )
    ),
    ?assertMatch(
        {error, #{reasons := [#{reason := ambiguous_assignment}]}},
        opendsc_config_schema:decode(
            Legacy, Context#{listener_catalogue => #{<<"device-bound">> => BoundEndpoint}}
        )
    ).

endpoint_compatibility_and_cold_catalogue_test() ->
    lists:foreach(
        fun(Endpoint) ->
            ?assertMatch(
                {error, _},
                opendsc_config_schema:decode(document(), #{
                    listener_catalogue => #{<<"tcp-primary">> => Endpoint}
                })
            )
        end,
        [
            #{transport => sctp, addresses => [{127, 0, 0, 1}], port => 3868},
            #{transport => tcp, addresses => [{127, 0, 0, 2}], port => 3868}
        ]
    ),
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(
            (document())#{<<"peers">> => [(peer())#{<<"bind_device">> => <<"vrf-a">>}]}, context()
        )
    ),
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Base = bootstrap(Fixture),
        lists:foreach(
            fun(Extra) ->
                ?assertMatch({error, _}, opendsc_config:bootstrap(maps:merge(Base, Extra)))
            end,
            [
                #{
                    tcp_listeners => [
                        #{id => <<"tcp-2">>, addresses => [<<"127.0.0.2">>], port => 3869},
                        #{addresses => [<<"127.0.0.3">>], port => 3870}
                    ]
                },
                #{tcp_listeners => [#{id => <<>>, addresses => [<<"127.0.0.2">>]}]},
                #{sctp_listeners => [#{id => <<"tcp-primary">>, addresses => [<<"127.0.0.2">>]}]},
                #{legacy_inbound_listener_map => #{<<"absent">> => <<"missing">>}}
            ]
        ),
        ?assertMatch(
            {ok, _},
            opendsc_config:bootstrap(Base#{
                listen_device => <<"vrf-a">>,
                tcp_listeners => [#{addresses => [<<"127.0.0.1">>], device => <<"vrf-b">>}]
            })
        )
    end).

audit_timeout_is_validated_as_core_bootstrap_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Base = bootstrap(Fixture),
        {ok, Default} = opendsc_config:bootstrap(Base),
        ?assertEqual(5000, maps:get(audit_timeout_ms, Default)),
        lists:foreach(
            fun(Timeout) ->
                {ok, Config} = opendsc_config:bootstrap(Base#{audit_timeout_ms => Timeout}),
                ?assertEqual(Timeout, maps:get(audit_timeout_ms, Config))
            end,
            [100, 300000]
        ),
        lists:foreach(
            fun(Timeout) ->
                ?assertMatch(
                    {error, _}, opendsc_config:bootstrap(Base#{audit_timeout_ms => Timeout})
                )
            end,
            [99, 300001, -1, 100.0, <<"5000">>, infinity]
        )
    end).

incoming_maxlen_bootstrap_default_and_range_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Base = bootstrap(Fixture),
        {ok, Default} = opendsc_config:bootstrap(Base),
        ?assertEqual(4194304, maps:get(incoming_maxlen, Default)),
        lists:foreach(
            fun(Length) ->
                {ok, Config} = opendsc_config:bootstrap(Base#{incoming_maxlen => Length}),
                ?assertEqual(Length, maps:get(incoming_maxlen, Config))
            end,
            [20, 16777215]
        ),
        lists:foreach(
            fun(Length) ->
                ?assertMatch({error, _}, opendsc_config:bootstrap(Base#{incoming_maxlen => Length}))
            end,
            [19, 16777216, -1, <<"4096">>]
        )
    end).

drain_timeout_bootstrap_default_and_range_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Base = bootstrap(Fixture),
        {ok, Default} = opendsc_config:bootstrap(Base),
        ?assertEqual(30000, maps:get(drain_timeout_ms, Default)),
        lists:foreach(
            fun(Timeout) ->
                {ok, Config} = opendsc_config:bootstrap(Base#{drain_timeout_ms => Timeout}),
                ?assertEqual(Timeout, maps:get(drain_timeout_ms, Config))
            end,
            [1000, 300000]
        ),
        lists:foreach(
            fun(Timeout) ->
                ?assertMatch(
                    {error, _},
                    opendsc_config:bootstrap(Base#{drain_timeout_ms => Timeout})
                )
            end,
            [0, 999, 300001, -1, <<"30000">>]
        ),
        ?assertMatch({ok, _, []}, opendsc_config_schema:decode_operational(document(), context())),
        ?assertMatch(
            {error, _},
            opendsc_config_schema:decode_operational(
                (document())#{<<"drain_timeout_ms">> => 1000}, context()
            )
        )
    end).

device_bindings_require_linux_test() ->
    lists:foreach(
        fun(Key) ->
            ?assertEqual(
                <<"vrf-a">>,
                opendsc_config_schema:device_name(
                    <<"vrf-a">>, Key, {unix, linux}
                )
            ),
            lists:foreach(
                fun(Platform) ->
                    ?assertThrow(
                        {invalid, Key, unsupported_platform},
                        opendsc_config_schema:device_name(<<"vrf-a">>, Key, Platform)
                    )
                end,
                [{win32, nt}, {unix, darwin}]
            )
        end,
        [listen_device, tcp_listeners, sctp_listeners, bind_device]
    ).

runtime_metadata_asserts_base_not_edited_contents_test() ->
    Digest = binary:encode_hex(crypto:hash(sha256, <<"synthetic committed version">>), lowercase),
    Metadata = #{
        <<"version">> => 7,
        <<"sha256">> => Digest,
        <<"history">> => [#{<<"version">> => 7, <<"sha256">> => Digest}]
    },
    Context = (context())#{source => runtime, current_metadata => Metadata},
    Edited = (document())#{<<"routes">> => [route()]},
    ?assertMatch(
        {ok, #{routes := [_]}, _},
        opendsc_config_schema:decode(maps:merge(Edited, Metadata), Context)
    ),
    ?assertMatch({ok, _, _}, opendsc_config_schema:decode(Edited, Context)),
    lists:foreach(
        fun(BadMetadata) ->
            ?assertMatch(
                {error, _},
                opendsc_config_schema:decode(maps:merge(Edited, BadMetadata), Context)
            )
        end,
        [
            Metadata#{<<"version">> => 8},
            Metadata#{<<"version">> => 0},
            Metadata#{<<"sha256">> => binary:copy(<<"0">>, 64)},
            Metadata#{<<"history">> => []},
            Metadata#{
                <<"history">> => [#{<<"version">> => 7, <<"sha256">> => Digest, <<"extra">> => 1}]
            }
        ]
    ).

cold_mixed_change_is_not_silently_discarded_test() ->
    lists:foreach(
        fun({Setting, Value}) ->
            Candidate = (document())#{<<"routes">> => [route()], Setting => Value},
            {error, #{reasons := Reasons}} = opendsc_config_schema:decode(
                Candidate, (context())#{source => runtime}
            ),
            ?assert(lists:any(fun(#{reason := Reason}) -> Reason =:= restart_required end, Reasons))
        end,
        [
            {<<"origin_host">>, <<"changed.example.net">>},
            {<<"listen_address">>, <<"127.0.0.2">>},
            {<<"tcp_listeners">>, []},
            {<<"config_state_dir">>, <<"/synthetic/private/state">>}
        ]
    ).

compiler_diagnostics_cannot_produce_a_snapshot_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        {ok, Bootstrap} = opendsc_config:bootstrap(bootstrap(Fixture)),
        {ok, Operational, _} = opendsc_config_schema:decode(
            (document())#{
                <<"routes">> => [
                    (route())#{
                        <<"application_id">> => 4,
                        <<"match">> => #{
                            <<"path">> => [<<"unknown-avp">>], <<"operator">> => <<"exists">>
                        }
                    }
                ]
            },
            context()
        ),
        Dictionary = #{avps => [#{name => <<"known-avp">>, code => 1, type => octet_string}]},
        Compiled = opendsc_routing:compile(
            maps:get(routes, Operational), maps:get(peers, Operational), undefined, #{
                4 => Dictionary
            }
        ),
        ?assertMatch([#{reason := invalid_avp_match}], maps:get(diagnostics, Compiled)),
        ?assertMatch(
            {error, _},
            opendsc_config:prepare_snapshot(
                1,
                Operational,
                Bootstrap#{application_dictionaries => #{4 => Dictionary}},
                undefined
            )
        )
    end).

prepared_snapshot_captures_complete_configuration_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        {ok, Bootstrap} = opendsc_config:bootstrap(bootstrap(Fixture)),
        {ok, Operational, _} = opendsc_config_schema:decode(document(), context()),
        {ok, Snapshot} = opendsc_config:prepare_snapshot(7, Operational, Bootstrap, undefined),
        ?assertEqual(
            [
                operational,
                partner_policies,
                peer_revisions,
                roles,
                routing,
                schema_version,
                version
            ],
            lists:sort(maps:keys(Snapshot))
        ),
        ?assertEqual(2, maps:get(schema_version, Snapshot)),
        ?assertEqual(7, maps:get(version, Snapshot)),
        ?assertEqual(Operational, maps:get(operational, Snapshot)),
        ?assertEqual([], maps:get(diagnostics, maps:get(routing, Snapshot))),
        ?assertMatch(
            #{<<"in">> := Revision} when is_reference(Revision),
            maps:get(peer_revisions, Snapshot)
        ),
        ?assertMatch(
            {error, _}, opendsc_config:prepare_snapshot(0, Operational, Bootstrap, undefined)
        ),
        ?assertMatch(
            {error, _}, opendsc_config:prepare_snapshot(7, Operational, Bootstrap, Snapshot)
        ),
        ?assertMatch(
            {error, _},
            opendsc_config:prepare_snapshot(
                8, Operational, Bootstrap, Snapshot#{live_status => connected}
            )
        )
    end).

unchanged_peer_preserves_revision_and_edits_get_fresh_revision_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        {ok, Bootstrap} = opendsc_config:bootstrap(bootstrap(Fixture)),
        {ok, Initial, _} = opendsc_config_schema:decode(document(), context()),
        {ok, First} = opendsc_config:prepare_snapshot(1, Initial, Bootstrap, undefined),
        FirstRevision = maps:get(<<"in">>, maps:get(peer_revisions, First)),
        {ok, RouteOnly, _} = opendsc_config_schema:decode(
            (document())#{<<"routes">> => [route()]}, context()
        ),
        {ok, Second} = opendsc_config:prepare_snapshot(2, RouteOnly, Bootstrap, First),
        SecondRevision = maps:get(<<"in">>, maps:get(peer_revisions, Second)),
        ?assertEqual(FirstRevision, SecondRevision),
        {ok, Edited, _} = opendsc_config_schema:decode(
            (document())#{
                <<"peers">> => [(peer())#{<<"address">> => <<"127.0.0.2">>}]
            },
            context()
        ),
        {ok, Third} = opendsc_config:prepare_snapshot(3, Edited, Bootstrap, Second),
        ThirdRevision = maps:get(<<"in">>, maps:get(peer_revisions, Third)),
        ?assertNotEqual(SecondRevision, ThirdRevision),
        {ok, RestoredDefinition} = opendsc_config:prepare_snapshot(4, Initial, Bootstrap, Third),
        ?assertNotEqual(
            FirstRevision, maps:get(<<"in">>, maps:get(peer_revisions, RestoredDefinition))
        )
    end).

bootstrap_state_history_retry_and_catalogue_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Base = bootstrap(Fixture),
        {ok, Valid} = opendsc_config:bootstrap(Base),
        ?assertEqual(10, maps:get(config_history_limit, Valid)),
        ?assertEqual(5000, maps:get(config_persist_retry_ms, Valid)),
        ?assertEqual(<<"/var/lib/opendsc/backups">>, maps:get(backup_directory, Valid)),
        ?assertEqual(<<"/var/lib/opendsc/backup.key">>, maps:get(backup_key_file, Valid)),
        ?assertEqual(<<"/etc/opendsc/sys.config">>, maps:get(backup_bootstrap_file, Valid)),
        ?assertMatch({error, _}, opendsc_config:bootstrap(maps:remove(config_state_dir, Base))),
        lists:foreach(
            fun({Key, Value}) ->
                ?assertMatch({error, _}, opendsc_config:bootstrap(Base#{Key => Value}))
            end,
            [
                {config_state_dir, <<"relative">>},
                {config_state_dir, <<"/tmp/", 0>>},
                {config_state_dir, filename:join(code:lib_dir(opendsc), "state")},
                {backup_directory, <<"relative">>},
                {backup_directory, filename:join(code:lib_dir(opendsc), "backups")},
                {backup_key_file, <<"/tmp/", 0>>},
                {backup_bootstrap_file, <<"relative">>},
                {config_history_limit, 0},
                {config_history_limit, false},
                {config_history_limit, 1.5},
                {config_persist_retry_ms, 0},
                {config_persist_retry_ms, 3600001},
                {config_persist_retry_ms, <<"5000">>},
                {tcp_listeners, [#{id => <<"tcp-primary">>, addresses => [<<"127.0.0.2">>]}]},
                {tcp_listeners, [#{addresses => [<<"0.0.0.0">>], port => 3868}]}
            ]
        ),
        ?assertMatch(
            {ok, _},
            opendsc_config:bootstrap(Base#{
                config_history_limit => 1, config_persist_retry_ms => 1
            })
        ),
        ?assertMatch({ok, _}, opendsc_config:bootstrap(Base#{config_persist_retry_ms => 3600000})),
        {ok, WithIds} = opendsc_config:bootstrap(Base#{
            tcp_listeners => [
                #{id => <<"spare">>, addresses => [<<"127.0.0.1">>], port => 3869},
                #{addresses => [<<"127.0.0.1">>], port => 3870}
            ],
            sctp_listeners => [#{addresses => [<<"127.0.0.1">>], port => 3868}]
        }),
        ?assertEqual(
            [<<"sctp-1">>, <<"spare">>, <<"tcp-2">>, <<"tcp-primary">>],
            lists:sort(maps:keys(maps:get(listener_catalogue, WithIds)))
        )
    end).

capture_bootstrap_settings_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Base = (bootstrap(Fixture))#{capture_directory => <<"/tmp/opendsc-captures">>},
        ?assertMatch(
            {error, #{setting := capture_storage_quota_bytes}},
            opendsc_config:bootstrap(maps:remove(capture_storage_quota_bytes, Base))
        ),
        ?assertMatch(
            {error, #{setting := capture_directory}},
            opendsc_config:bootstrap(
                maps:remove(capture_directory, Base#{capture_storage_quota_bytes => 1024})
            )
        ),
        {ok, Default} = opendsc_config:bootstrap(Base#{capture_storage_quota_bytes => 1024}),
        ?assertEqual(86400000, maps:get(capture_retention_ms, Default)),
        ?assertEqual(1024, maps:get(capture_storage_quota_bytes, Default)),
        {ok, Minimum} = opendsc_config:bootstrap(
            Base#{capture_storage_quota_bytes => 1, capture_retention_ms => 1}
        ),
        ?assertEqual(1, maps:get(capture_retention_ms, Minimum)),
        {ok, Maximum} = opendsc_config:bootstrap(
            Base#{capture_storage_quota_bytes => 1, capture_retention_ms => 604800000}
        ),
        ?assertEqual(604800000, maps:get(capture_retention_ms, Maximum)),
        lists:foreach(
            fun(Quota) ->
                ?assertMatch(
                    {error, #{setting := capture_storage_quota_bytes}},
                    opendsc_config:bootstrap(Base#{capture_storage_quota_bytes => Quota})
                )
            end,
            [0, -1, false, 1.5, <<"1024">>, undefined]
        ),
        lists:foreach(
            fun(Retention) ->
                ?assertMatch(
                    {error, #{setting := capture_retention_ms}},
                    opendsc_config:bootstrap(
                        Base#{capture_storage_quota_bytes => 1, capture_retention_ms => Retention}
                    )
                )
            end,
            [0, -1, 604800001, false, 1.5, <<"86400000">>]
        ),
        lists:foreach(
            fun(Directory) ->
                ?assertMatch(
                    {error, #{setting := capture_directory}},
                    opendsc_config:bootstrap(
                        Base#{
                            capture_storage_quota_bytes => 1,
                            capture_directory => Directory
                        }
                    )
                )
            end,
            [<<"relative">>, <<"/tmp/", 0>>, filename:join(code:lib_dir(opendsc), "captures")]
        ),
        {ok, TlsExporter} = opendsc_config:bootstrap(
            Base#{
                capture_storage_quota_bytes => 1,
                otlp_endpoint => <<"https://collector.example:4318/v1/traces">>,
                otlp_authorization_secret_ref => <<"OPENDSC_OTLP_AUTHORIZATION">>
            }
        ),
        ?assertEqual(
            <<"https://collector.example:4318/v1/traces">>,
            maps:get(otlp_endpoint, TlsExporter)
        ),
        ?assertMatch(
            {error, #{setting := otlp_endpoint}},
            opendsc_config:bootstrap(
                Base#{
                    capture_storage_quota_bytes => 1,
                    otlp_endpoint => <<"http://collector.example:4318/v1/traces">>
                }
            )
        ),
        ?assertMatch(
            {error, #{setting := otlp_authorization_secret_ref}},
            opendsc_config:bootstrap(
                Base#{
                    capture_storage_quota_bytes => 1,
                    otlp_authorization_secret_ref => <<"raw-bearer-secret">>
                }
            )
        )
    end).

application_modules_bootstrap_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Base = bootstrap(Fixture),
        {ok, Default} = opendsc_config:bootstrap(Base),
        ?assertEqual(
            #{
                16777251 => #{alias => s6a, dictionary => opendsc_s6a_r19},
                16777252 => #{alias => s13, dictionary => opendsc_s13_r19},
                16777217 => #{alias => sh, dictionary => opendsc_sh_r19}
            },
            maps:get(application_modules, Default)
        ),
        {ok, CxConfig} = opendsc_config:bootstrap(Base#{
            application_modules => #{
                16777216 => #{alias => cx, dictionary => opendsc_cx_r19}
            }
        }),
        ?assertMatch(
            #{
                16777216 := #{alias := cx, dictionary := opendsc_cx_r19},
                16777251 := #{alias := s6a, dictionary := opendsc_s6a_r19},
                16777252 := #{alias := s13, dictionary := opendsc_s13_r19},
                16777217 := #{alias := sh, dictionary := opendsc_sh_r19}
            },
            maps:get(application_modules, CxConfig)
        ),
        Modules = #{
            424242 => #{alias => test_backend, dictionary => opendsc_backend_test}
        },
        {ok, Config} = opendsc_config:bootstrap(Base#{application_modules => Modules}),
        ?assertMatch(
            #{
                16777251 := #{alias := s6a, dictionary := opendsc_s6a_r19},
                16777252 := #{alias := s13, dictionary := opendsc_s13_r19},
                16777217 := #{alias := sh, dictionary := opendsc_sh_r19},
                424242 := #{alias := test_backend, dictionary := opendsc_backend_test}
            },
            maps:get(application_modules, Config)
        ),
        ?assertMatch(
            {error, #{reason := _}},
            opendsc_config:bootstrap(Base#{
                application_modules => #{
                    424242 => #{alias => test_backend, dictionary => opendsc_config}
                }
            })
        ),
        ?assertMatch(
            {error, #{reason := _}},
            opendsc_config:bootstrap(Base#{
                application_modules => #{
                    424242 => #{alias => s6a, dictionary => opendsc_backend_test}
                }
            })
        )
    end).

management_authority_schema_test() ->
    Document = management_document(),
    ?assertMatch(
        {ok, #{schema_version := 6, management_users := [#{role := administrator}]}, _},
        opendsc_config_schema:decode(Document, context())
    ),
    {ok, Operational, _} = opendsc_config_schema:decode(Document, context()),
    {ok, Stored} = opendsc_config_store:document(1, Operational),
    ?assertEqual(ok, opendsc_config_store:verify(Stored, stored)),
    ?assertMatch(
        {ok, #{management_users := [_]}, _},
        opendsc_config_schema:decode(
            opendsc_config_store:canonical_operational(Operational), context()
        )
    ),
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(Document#{<<"schema_version">> => 4}, context())
    ),
    ?assertMatch(
        {ok, #{management_users := []}, _},
        opendsc_config_schema:decode(Document#{<<"management_users">> => []}, context())
    ).

management_authority_rejects_malformed_records_test_() ->
    [Admin] = maps:get(<<"management_users">>, management_document()),
    [Token] = maps:get(<<"tokens">>, Admin),
    Other = Admin#{<<"user_id">> => <<"other">>},
    BadUsers = [
        not_a_list,
        [42],
        [Admin, Admin],
        [Admin#{<<"user_id">> => <<>>}],
        [Admin#{<<"user_id">> => binary:copy(<<"a">>, 129)}],
        [Admin#{<<"user_id">> => <<255>>}],
        [Admin#{<<"role">> => <<"root">>}],
        [Admin#{<<"enabled">> => <<"true">>}],
        [Admin#{<<"role">> => <<"viewer">>}],
        [Admin#{<<"enabled">> => false}],
        [Admin#{<<"tokens">> => []}],
        [Admin#{<<"raw_token">> => <<"must-not-be-accepted">>}],
        [Admin#{<<"tokens">> => [Token, Token]}],
        [Admin, Other],
        [Admin, Other#{<<"tokens">> => [Token#{<<"token_id">> => <<"different">>}]}],
        [Admin#{<<"tokens">> => [Token#{<<"token_digest">> => <<"raw-secret">>}]}],
        [Admin#{<<"tokens">> => [Token#{<<"token_digest">> => binary:copy(<<"g">>, 64)}]}],
        [Admin#{<<"tokens">> => [Token#{<<"revoked_at">> => 1}]}],
        [Admin#{<<"tokens">> => [Token#{<<"created_at">> => -1}]}]
    ],
    [
        ?_assertMatch(
            {error, _},
            opendsc_config_schema:decode(
                (management_document())#{<<"management_users">> => Users}, context()
            )
        )
     || Users <- BadUsers
    ].

management_document() ->
    #{
        <<"schema_version">> => 5,
        <<"peers">> => [],
        <<"backends">> => [],
        <<"partners">> => [],
        <<"roles">> => [],
        <<"management_users">> => [
            #{
                <<"user_id">> => <<"admin">>,
                <<"role">> => <<"administrator">>,
                <<"enabled">> => true,
                <<"tokens">> => [
                    #{
                        <<"token_id">> => <<"first">>,
                        <<"token_digest">> => binary:copy(<<"a">>, 64),
                        <<"created_at">> => 0
                    }
                ]
            }
        ]
    }.

management_generated_malformed_inputs_test() ->
    [Admin] = maps:get(<<"management_users">>, management_document()),
    [AdminToken] = maps:get(<<"tokens">>, Admin),
    Token = AdminToken#{
        <<"token_id">> => <<"viewer-token">>,
        <<"token_digest">> => binary:copy(<<"b">>, 64)
    },
    Viewer = Admin#{
        <<"user_id">> => <<"viewer">>,
        <<"role">> => <<"viewer">>,
        <<"tokens">> => [Token]
    },
    lists:foldl(
        fun(Trial, State) ->
            {N, Next} = rand:uniform_s(1024, State),
            Bad =
                case N rem 8 of
                    0 ->
                        Viewer#{<<"user_id">> => binary:copy(<<"x">>, N + 128)};
                    1 ->
                        Viewer#{<<"role">> => integer_to_binary(N)};
                    2 ->
                        Viewer#{<<"enabled">> => N};
                    3 ->
                        Viewer#{<<"tokens">> => [Token#{<<"created_at">> => -N}]};
                    4 ->
                        Viewer#{
                            <<"tokens">> => [Token#{<<"token_digest">> => integer_to_binary(N)}]
                        };
                    5 ->
                        Viewer#{<<"tokens">> => [Token#{<<"token_id">> => <<"first">>}]};
                    6 ->
                        Viewer#{<<"user_id">> => <<N:32, 255>>};
                    7 ->
                        Viewer#{<<"unrecognized">> => <<"credential-marker">>}
                end,
            Result = opendsc_config_schema:decode(
                (management_document())#{<<"management_users">> => [Admin, Bad]}, context()
            ),
            ?assertMatch({error, _}, Result, #{seed => 915, trial => Trial}),
            ?assertEqual(nomatch, binary:match(term_to_binary(Result), <<"credential-marker">>)),
            Next
        end,
        rand:seed_s(exsplus, {915, 17, 29}),
        lists:seq(1, 1000)
    ).

management_credential_properties_test_() ->
    {timeout, 30, fun() ->
        management_property(
            151,
            proper_types:tuple([
                proper_types:choose(0, 132), proper_types:elements([user_id, token_id])
            ]),
            fun({Size, Field}) ->
                [Admin] = maps:get(<<"management_users">>, management_document()),
                [Token] = maps:get(<<"tokens">>, Admin),
                Id = binary:copy(<<"x">>, Size),
                User =
                    case Field of
                        user_id -> Admin#{<<"user_id">> => Id};
                        token_id -> Admin#{<<"tokens">> => [Token#{<<"token_id">> => Id}]}
                    end,
                management_accepts([User]) =:= (Size >= 1 andalso Size =< 128)
            end
        ),
        management_property(
            152,
            proper_types:tuple([
                proper_types:choose(0, 65535),
                proper_types:elements([unique, duplicate_user, duplicate_token, duplicate_digest])
            ]),
            fun({N, Kind}) ->
                [Admin] = maps:get(<<"management_users">>, management_document()),
                [AdminToken] = maps:get(<<"tokens">>, Admin),
                Token = management_token(N),
                Other = Admin#{
                    <<"user_id">> => <<"user-", (integer_to_binary(N))/binary>>,
                    <<"role">> => <<"viewer">>,
                    <<"tokens">> => [Token]
                },
                Modified =
                    case Kind of
                        unique ->
                            Other;
                        duplicate_user ->
                            Other#{<<"user_id">> => maps:get(<<"user_id">>, Admin)};
                        duplicate_token ->
                            Other#{
                                <<"tokens">> => [
                                    Token#{<<"token_id">> => maps:get(<<"token_id">>, AdminToken)}
                                ]
                            };
                        duplicate_digest ->
                            Other#{
                                <<"tokens">> => [
                                    Token#{
                                        <<"token_digest">> => maps:get(
                                            <<"token_digest">>, AdminToken
                                        )
                                    }
                                ]
                            }
                    end,
                management_accepts([Admin, Modified]) =:= (Kind =:= unique)
            end
        ),
        Record = proper_types:tuple([
            proper_types:elements([<<"viewer">>, <<"operator">>, <<"administrator">>, <<"unknown">>]),
            proper_types:elements([true, false, <<"true">>]),
            proper_types:elements([active, revoked, empty])
        ]),
        management_property(
            153,
            proper_types:resize(8, proper_types:list(Record)),
            fun(Records) ->
                Users = [
                    #{
                        <<"user_id">> => <<"user-", (integer_to_binary(Index))/binary>>,
                        <<"role">> => Role,
                        <<"enabled">> => Enabled,
                        <<"tokens">> =>
                            case State of
                                active -> [management_token(Index)];
                                revoked -> [(management_token(Index))#{<<"revoked_at">> => 1}];
                                empty -> []
                            end
                    }
                 || {{Role, Enabled, State}, Index} <-
                        lists:zip(Records, lists:seq(1, length(Records)))
                ],
                FieldsValid = lists:all(
                    fun({Role, Enabled, _}) ->
                        lists:member(Role, [<<"viewer">>, <<"operator">>, <<"administrator">>]) andalso
                            is_boolean(Enabled)
                    end,
                    Records
                ),
                HasAdministrator = lists:member({<<"administrator">>, true, active}, Records),
                Expected = FieldsValid andalso (Records =:= [] orelse HasAdministrator),
                management_accepts(Users) =:= Expected
            end
        ),
        management_property(
            154,
            proper_types:tuple([
                proper_types:choose(60, 68), proper_types:elements("0afgAF")
            ]),
            fun({Size, Character}) ->
                [Admin] = maps:get(<<"management_users">>, management_document()),
                [Token] = maps:get(<<"tokens">>, Admin),
                Users = [
                    Admin#{
                        <<"tokens">> => [
                            Token#{<<"token_digest">> => binary:copy(<<Character>>, Size)}
                        ]
                    }
                ],
                Expected = Size =:= 64 andalso lists:member(Character, "0af"),
                management_accepts(Users) =:= Expected
            end
        )
    end}.

management_property(Seed, Generator, Predicate) ->
    Property = proper:setup(
        fun() ->
            _ = rand:seed(exsplus, {Seed, 17, 29}),
            fun() -> ok end
        end,
        proper:forall(Generator, Predicate)
    ),
    ?assert(
        proper:quickcheck(Property, [{numtests, 1000}, {max_size, 12}, quiet]),
        #{seed => Seed}
    ).

management_accepts(Users) ->
    case
        opendsc_config_schema:decode(
            (management_document())#{<<"management_users">> => Users}, context()
        )
    of
        {ok, _, _} -> true;
        {error, _} -> false
    end.

management_token(N) ->
    Id = integer_to_binary(N),
    #{
        <<"token_id">> => <<"token-", Id/binary>>,
        <<"token_digest">> => <<(binary:copy(<<"0">>, 64 - byte_size(Id)))/binary, Id/binary>>,
        <<"created_at">> => 0
    }.

management_revocation_tolerates_clock_skew_test() ->
    [Admin] = maps:get(<<"management_users">>, management_document()),
    Token = (management_token(9))#{
        <<"created_at">> => erlang:system_time(second) + 3600
    },
    Viewer = #{
        <<"user_id">> => <<"future">>,
        <<"role">> => <<"viewer">>,
        <<"enabled">> => true,
        <<"tokens">> => [Token]
    },
    {ok, Users} = opendsc_config_credentials:decode([Admin, Viewer]),
    {ok, Revoked, _} = opendsc_config_credentials:mutate(
        {revoke_token, maps:get(<<"token_id">>, Token)}, Users
    ),
    ?assert(opendsc_config_credentials:valid(Revoked)).

malformed_inputs_test_() ->
    {timeout, 30, fun() -> malformed_trials(731, 1000) end}.

-doc "Replay bounded test-only malformed inputs; the generator imposes no production configuration-size limit.".
malformed_trials(Seed, Count) when is_integer(Seed), is_integer(Count), Count >= 0 ->
    malformed_trials(Count, rand:seed_s(exsplus, {Seed, 17, 29}), Seed, 1).

malformed_trials(0, _, _, _) ->
    ok;
malformed_trials(Count, State, Seed, Index) ->
    {N, Next} = rand:uniform_s(1024, State),
    Bad =
        case N rem 6 of
            0 ->
                (document())#{<<"schema_version">> => N + 3};
            1 ->
                (document())#{<<"unknown-", (integer_to_binary(N))/binary>> => N};
            2 ->
                (document())#{<<"peers">> => [peer(), N]};
            3 ->
                <<"{\"schema_version\":2,\"peers\":[],\"peers\":[]}">>;
            4 ->
                <<(iolist_to_binary(json:encode(document())))/binary, " trailing">>;
            5 ->
                (document())#{
                    <<"sctp_parameter_sets">> => #{<<"unused">> => #{<<"heartbeat_ms">> => -N}}
                }
        end,
    ?assertMatch(
        {error, _}, opendsc_config_schema:decode(Bad, context()), #{seed => Seed, trial => Index}
    ),
    malformed_trials(Count - 1, Next, Seed, Index + 1).

document() -> opendsc_config_test_support:document([peer()]).
peer() -> opendsc_config_test_support:inbound(<<"in">>, <<"tcp-primary">>).
legacy_peer(Id) ->
    maps:remove(<<"listener_id">>, opendsc_config_test_support:inbound(Id, <<"unused">>)).
route() -> #{<<"realm">> => <<"home.example.net">>, <<"peer_id">> => <<"in">>}.
catalogue(Entries) -> opendsc_config_test_support:catalogue(Entries).
context() ->
    #{
        listener_catalogue => catalogue([{<<"tcp-primary">>, tcp, [{127, 0, 0, 1}], 3868}]),
        legacy_inbound_listener_map => #{},
        primary_identity => <<"opendsc.example.net">>,
        source => seed
    }.
bootstrap(#{config_state_dir := State, peers_file := Primary}) ->
    #{
        origin_host => <<"opendsc.example.net">>,
        origin_realm => <<"example.net">>,
        listen_address => <<"127.0.0.1">>,
        peers_file => Primary,
        config_state_dir => State,
        capture_directory => <<"/tmp/opendsc-captures">>,
        capture_storage_quota_bytes => 1073741824
    }.

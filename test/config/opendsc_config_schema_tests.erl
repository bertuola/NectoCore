-module(opendsc_config_schema_tests).
-include_lib("eunit/include/eunit.hrl").
-export([malformed_trials/2]).

topology_names_commands_and_strict_fields_test() ->
    Peer = schema1_peer(<<"partner-a">>, <<"inbound">>),
    Partner = #{
        <<"partner_facing_realm">> => <<"partner.example">>,
        <<"max_host_retention_days">> => 7,
        <<"applications">> => #{
            <<"S6D">> => #{<<"commands">> => [<<"ULR">>, <<"318">>]}
        }
    },
    Topology = #{<<"partners">> => #{<<"partner-a">> => Partner}},
    Base = (schema1_document([Peer]))#{<<"topology_hiding">> => Topology},
    {ok, Operational, _} = opendsc_config_schema:decode(Base, schema1_context()),
    ?assertMatch(
        #{
            topology_hiding := #{
                partners := #{
                    <<"partner-a">> :=
                        #{applications := #{16777251 := #{commands := [316, 318]}}}
                }
            }
        },
        Operational
    ),
    Stored = json:decode(opendsc_config_store:canonical_operational(Operational)),
    {ok, Presented} = opendsc_config_schema:present_names(Stored, schema1_context()),
    PublicPolicy = maps:get(
        <<"partner-a">>,
        maps:get(
            <<"partners">>,
            maps:get(<<"topology_hiding">>, Presented)
        )
    ),
    ?assertMatch(
        #{<<"s6a">> := #{<<"commands">> := [<<"ULR">>, <<"AIR">>]}},
        maps:get(<<"applications">>, PublicPolicy)
    ),
    ?assertMatch(
        {ok, Operational, _},
        opendsc_config_schema:decode(Presented, schema1_context())
    ),
    for_bad_topology(Base, Topology#{<<"enabled">> => true}),
    for_bad_topology(Base, Topology#{<<"resolution_alarm">> => #{<<"typo">> => 1}}),
    for_bad_topology(Base, Topology#{
        <<"partners">> =>
            #{<<"partner-a">> => Partner#{<<"enabled">> => true}}
    }),
    lists:foreach(
        fun(Applications) ->
            for_bad_topology(Base, Topology#{
                <<"partners">> =>
                    #{<<"partner-a">> => Partner#{<<"applications">> => Applications}}
            })
        end,
        [
            #{<<"s6a">> => #{}, <<"16777251">> => #{}},
            #{<<"s6a">> => #{<<"commands">> => [<<"ULR">>, 316]}},
            #{<<"s6a">> => #{<<"commands">> => [<<"no-such-command">>]}},
            #{<<"s6a">> => #{<<"commands">> => [999]}},
            #{<<"s13">> => #{}}
        ]
    ).

for_bad_topology(Base, Topology) ->
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(
            Base#{<<"topology_hiding">> => Topology}, schema1_context()
        )
    ).

topology_hiding_policy_validation_test() ->
    Valid = #{
        retention_days => 30,
        resolution_alarm => #{
            raise_count => 5,
            clear_count => 2,
            window_seconds => 60
        },
        partners => #{
            <<"partner-a">> => #{
                partner_facing_realm => <<"partner.example">>,
                max_host_retention_days => 7,
                applications => #{
                    16777251 => #{ingress => true, egress => true}
                }
            }
        }
    },
    ?assertMatch({ok, _}, opendsc_config_schema:validate_topology_hiding(Valid)),
    ?assertMatch(
        {error, _},
        opendsc_config_schema:validate_topology_hiding(
            Valid#{retention_days => 7}
        )
    ).

topology_hiding_operational_config_is_strict_test() ->
    Peer = schema1_peer(<<"partner-a">>, <<"inbound">>),
    Base = (schema1_document([Peer]))#{
        <<"schema_version">> => 5,
        <<"topology_hiding">> => #{
            <<"retention_days">> => 30,
            <<"partners">> => #{
                <<"partner-a">> => #{
                    <<"partner_facing_realm">> => <<"partner.example">>,
                    <<"max_host_retention_days">> => 7,
                    <<"applications">> => #{
                        <<"16777251">> => #{
                            <<"ingress">> => true,
                            <<"egress">> => true
                        }
                    }
                }
            }
        }
    },
    ?assertMatch(
        {ok,
            #{
                topology_hiding := #{
                    resolution_alarm := #{
                        raise_count := 5,
                        clear_count := 2,
                        window_seconds := 60
                    },
                    partners := #{<<"partner-a">> := _}
                }
            },
            _},
        opendsc_config_schema:decode(Base, schema1_context())
    ),
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(
            update_topology_partner(Base, fun(Partner) ->
                maps:remove(<<"max_host_retention_days">>, Partner)
            end),
            schema1_context()
        )
    ),
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(
            update_topology_application(Base, fun(Policy) ->
                Policy#{<<"egress">> => <<"true">>}
            end),
            schema1_context()
        )
    ),
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(
            update_topology_application(
                Base,
                fun(_Policy) ->
                    #{<<"ingress">> => true, <<"egress">> => false}
                end,
                <<"16777252">>
            ),
            schema1_context()
        )
    ),
    UnknownPartner = Base#{
        <<"topology_hiding">> => #{
            <<"retention_days">> => 30,
            <<"partners">> => #{
                <<"not-configured">> => #{
                    <<"partner_facing_realm">> => <<"partner.example">>,
                    <<"max_host_retention_days">> => 7,
                    <<"applications">> => #{}
                }
            }
        }
    },
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(UnknownPartner, schema1_context())
    ).

update_topology_partner(#{<<"topology_hiding">> := Topology} = Document, Update) ->
    Partners = maps:get(<<"partners">>, Topology),
    Partner = maps:get(<<"partner-a">>, Partners),
    Document#{
        <<"topology_hiding">> =>
            Topology#{
                <<"partners">> =>
                    Partners#{<<"partner-a">> => Update(Partner)}
            }
    }.

update_topology_application(Document, Update) ->
    update_topology_application(Document, Update, <<"16777251">>).

update_topology_application(#{<<"topology_hiding">> := Topology} = Document, Update, AppId) ->
    Partners = maps:get(<<"partners">>, Topology),
    Partner = maps:get(<<"partner-a">>, Partners),
    Applications = maps:get(<<"applications">>, Partner),
    Policy = maps:get(AppId, Applications, #{}),
    Document#{
        <<"topology_hiding">> =>
            Topology#{
                <<"partners">> =>
                    Partners#{
                        <<"partner-a">> =>
                            Partner#{
                                <<"applications">> =>
                                    Applications#{AppId => Update(Policy)}
                            }
                    }
            }
    }.

file_and_api_share_validation_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(#{diameter_file := Path}) ->
        Peer = schema1_peer(<<"in">>, <<"inbound">>),
        Document = schema1_document([Peer]),
        Context = schema1_context(),
        Expected = opendsc_config_schema:decode(Document, Context),
        ?assertMatch({ok, #{peers := [_], routes := []}, _}, Expected),
        ?assertEqual(Expected, opendsc_config_schema:decode(json:encode(Document), Context)),
        ok = file:write_file(Path, json:encode(Document)),
        ?assertEqual(Expected, opendsc_config_schema:read(Path, Context)),
        Bad = Document#{<<"peers">> => [Peer, null]},
        ?assertMatch({error, _}, opendsc_config_schema:decode(Bad, Context)),
        ?assertMatch({error, _}, opendsc_config_schema:decode(json:encode(Bad), Context)),
        ok = file:write_file(Path, json:encode(Bad)),
        ?assertMatch({error, _}, opendsc_config_schema:read(Path, Context)),
        ok = file:delete(Path),
        ?assertMatch({error, _}, opendsc_config_schema:read(Path, Context))
    end).

route_ids_are_optional_unique_and_survive_storage_test() ->
    Peer = schema1_peer(<<"in">>, <<"inbound">>),
    Route = #{<<"realm">> => <<"example.net">>, <<"peer_id">> => <<"in">>},
    Document = (schema1_document([Peer]))#{<<"routes">> => [Route]},
    {ok, Legacy, _} = opendsc_config_schema:decode(Document, schema1_context()),
    ?assertNot(maps:is_key(id, hd(maps:get(routes, Legacy)))),
    Named = Route#{<<"id">> => <<"r1">>},
    {ok, Operational, _} = opendsc_config_schema:decode(
        Document#{<<"routes">> => [Named]}, schema1_context()
    ),
    ?assertMatch(#{routes := [#{id := <<"r1">>}]}, Operational),
    ?assertMatch(
        {ok, #{routes := [#{id := <<"r1">>}]}, _},
        opendsc_config_schema:decode(
            opendsc_config_store:canonical_operational(Operational), schema1_context()
        )
    ),
    Duplicate = Named#{<<"realm">> => <<"other.example.net">>},
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(
            Document#{<<"routes">> => [Named, Duplicate]}, schema1_context()
        )
    ),
    lists:foreach(
        fun(Id) ->
            ?assertMatch(
                {error, _},
                opendsc_config_schema:decode(
                    Document#{<<"routes">> => [Route#{<<"id">> => Id}]}, schema1_context()
                )
            )
        end,
        [<<>>, <<"bad", 0>>, <<255>>, binary:copy(<<"a">>, 4097)]
    ).

partner_origin_node_types_test() ->
    TypedPeer = (schema1_peer(<<"in">>, <<"inbound">>))#{<<"s6a_node_type">> => <<"mme">>},
    {ok, #{peers := Peers}, _} = opendsc_config_schema:decode(
        schema1_document([TypedPeer]), schema1_context()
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
    Managed = (schema1_document([TypedPeer]))#{<<"partners">> => [Partner]},
    {ok, Operational, _} = opendsc_config_schema:decode(
        Managed, (schema1_context())#{source => runtime}
    ),
    ?assertMatch(
        {ok, #{partners := [#{origin_node_types := [#{node_type := sgsn}]}]}, _},
        opendsc_config_schema:decode(
            opendsc_config_store:canonical_operational(Operational),
            (schema1_context())#{source => runtime}
        )
    ).

peer_s6a_node_type_test() ->
    lists:foreach(
        fun({Input, Expected}) ->
            Peer = (schema1_peer(<<"in">>, <<"inbound">>))#{<<"s6a_node_type">> => Input},
            Document = schema1_document([Peer]),
            {ok, #{peers := [#{s6a_node_type := Expected}]} = Operational, _} =
                opendsc_config_schema:decode(Document, schema1_context()),
            ?assertMatch(
                {ok, #{peers := [#{s6a_node_type := Expected}]}, _},
                opendsc_config_schema:decode(
                    opendsc_config_store:canonical_operational(Operational),
                    (schema1_context())#{source => runtime}
                )
            )
        end,
        [
            {<<"mme">>, mme},
            {<<"sgsn">>, sgsn},
            {<<"combined">>, combined}
        ]
    ),
    Bad = (schema1_peer(<<"in">>, <<"inbound">>))#{<<"s6a_node_type">> => <<"hss">>},
    ?assertMatch(
        {error, _}, opendsc_config_schema:decode(schema1_document([Bad]), schema1_context())
    ).

diameter_timer_profile_warm_plan_test() ->
    Bootstrap = #{
        tc_ms => 30000,
        tw_ms => 30000,
        capx_timeout_ms => 5000,
        dpa_timeout_ms => 2000
    },
    Peer = #{
        <<"id">> => <<"in">>,
        <<"diameter_host">> => <<"in.example.net">>,
        <<"diameter_realm">> => <<"example.net">>,
        <<"direction">> => <<"inbound">>,
        <<"address">> => <<"127.0.0.2">>,
        <<"local_address">> => <<"127.0.0.1">>,
        <<"local_port">> => 3868,
        <<"diameter_timer_set">> => <<"edge">>
    },
    Document = (schema1_document([Peer]))#{
        <<"diameter_timer_sets">> => #{<<"edge">> => #{<<"tc_ms">> => 30000}}
    },
    {ok, Decoded, _} = opendsc_config_schema:decode(Document, schema1_context()),
    PeerAtom = maps:get(peers, Decoded),
    OldOperational =
        #{
            peers => PeerAtom,
            diameter_timer_sets => #{<<"edge">> => #{tc_ms => 30000}}
        },
    NewOperational =
        #{
            peers => PeerAtom,
            diameter_timer_sets => #{<<"edge">> => #{tc_ms => 45000}}
        },
    OldRevision = make_ref(),
    NewRevision = make_ref(),
    Active = #{operational => OldOperational, peer_revisions => #{<<"in">> => OldRevision}},
    Snapshot = #{operational => NewOperational, peer_revisions => #{<<"in">> => NewRevision}},
    Plan = opendsc_config:test_warm_plan(Active, Snapshot, Bootstrap),
    ?assertMatch(
        [{remove, <<"in">>, _, OldRevision}, {add, _, NewRevision}],
        Plan
    ),
    Unreferenced = NewOperational#{diameter_timer_sets => #{<<"edge">> => #{tw_ms => 10000}}},
    Unchanged = #{operational => OldOperational, peer_revisions => #{<<"in">> => OldRevision}},
    UnchangedSnapshot = #{
        operational =>
            (OldOperational#{
                diameter_timer_sets => #{<<"unused">> => #{tc_ms => 45000}}
            }),
        peer_revisions => #{<<"in">> => OldRevision}
    },
    ?assertEqual([], opendsc_config:test_warm_plan(Unchanged, UnchangedSnapshot, Bootstrap)),
    ?assertEqual(
        45000,
        maps:get(
            tc_ms,
            opendsc_config:test_effective_timer_values(hd(PeerAtom), NewOperational, Bootstrap)
        )
    ),
    ?assertNotEqual(
        Unreferenced,
        NewOperational
    ).

diameter_timer_profile_partial_and_rejection_test() ->
    Inbound = (schema1_peer(<<"in">>, <<"inbound">>))#{
        <<"diameter_timer_set">> => <<"edge">>
    },
    Document = (schema1_document([Inbound]))#{
        <<"diameter_timer_sets">> => #{
            <<"edge">> => #{
                <<"tc_ms">> => 45000,
                <<"dpa_timeout_ms">> => 2500
            }
        }
    },
    ?assertMatch(
        {ok,
            #{
                peers := [#{diameter_timer_set := <<"edge">>}],
                diameter_timer_sets := #{<<"edge">> := #{tc_ms := 45000, dpa_timeout_ms := 2500}}
            },
            _},
        opendsc_config_schema:decode(Document, schema1_context())
    ),
    lists:foreach(
        fun(Bad) ->
            ?assertMatch(
                {error, _},
                opendsc_config_schema:decode(Bad, schema1_context())
            )
        end,
        [
            Document#{
                <<"peers">> => [Inbound#{<<"diameter_timer_set">> => <<"missing">>}]
            },
            Document#{<<"diameter_timer_sets">> => #{<<"edge">> => #{<<"unknown_ms">> => 1}}},
            Document#{<<"diameter_timer_sets">> => #{<<"edge">> => #{<<"timeout_ms">> => 1750}}},
            Document#{
                <<"diameter_timer_sets">> => #{<<"edge">> => #{<<"heartbeat_ms">> => 7000}}
            },
            Document#{<<"diameter_timer_sets">> => #{<<"edge">> => #{<<"tc_ms">> => 0}}},
            Document#{<<"diameter_timer_sets">> => #{<<"edge">> => #{<<"tw_ms">> => 5999}}},
            Document#{<<"diameter_timer_sets">> => #{<<"edge">> => #{<<"capx_timeout_ms">> => 0}}},
            Document#{<<"diameter_timer_sets">> => #{<<"edge">> => #{<<"dpa_timeout_ms">> => 0}}}
        ]
    ).

peer_administrative_state_defaults_enabled_and_validates_boolean_test() ->
    Peer = schema1_peer(<<"in">>, <<"inbound">>),
    Base = schema1_document([Peer]),
    {ok, #{peers := [DefaultPeer]}, _} = opendsc_config_schema:decode(Base, schema1_context()),
    ?assertEqual(true, maps:get(enabled, DefaultPeer)),
    {ok, #{peers := [DisabledPeer]}, _} = opendsc_config_schema:decode(
        Base#{<<"peers">> => [Peer#{<<"enabled">> => false}]}, schema1_context()
    ),
    ?assertEqual(false, maps:get(enabled, DisabledPeer)),
    lists:foreach(
        fun(Invalid) ->
            ?assertMatch(
                {error, _},
                opendsc_config_schema:decode(
                    Base#{<<"peers">> => [Peer#{<<"enabled">> => Invalid}]}, schema1_context()
                )
            )
        end,
        [null, 0, <<"false">>, []]
    ).

peer_diameter_identity_keys_round_trip_and_reject_legacy_test() ->
    LegacyPeer = peer(),
    CurrentPeer = schema1_peer(<<"in">>, <<"inbound">>),
    Current = schema1_document([CurrentPeer]),
    {ok, CurrentOperational, #{source_schema := 1, migrated := false}} =
        opendsc_config_schema:decode(Current, schema1_context()),
    ?assertMatch(
        #{schema_version := 1, peers := [#{origin_host := <<"in.example.net">>}]},
        CurrentOperational
    ),
    Export = json:decode(opendsc_config_store:canonical_operational(CurrentOperational)),
    [ExportedPeer] = maps:get(<<"peers">>, Export),
    ?assertEqual(<<"in.example.net">>, maps:get(<<"diameter_host">>, ExportedPeer)),
    ?assertEqual(<<"example.net">>, maps:get(<<"diameter_realm">>, ExportedPeer)),
    ?assertNot(maps:is_key(<<"origin_host">>, ExportedPeer)),
    ?assertNot(maps:is_key(<<"origin_realm">>, ExportedPeer)),
    ?assertMatch({ok, _, _}, opendsc_config_schema:decode(Export, schema1_context())),
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(
            Current#{<<"peers">> => [LegacyPeer]}, schema1_context()
        )
    ),
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(document(), context())
    ),
    DuplicatePeer = CurrentPeer#{
        <<"id">> => <<"duplicate">>,
        <<"diameter_host">> => <<"IN.EXAMPLE.NET">>,
        <<"local_port">> => 3869
    },
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(
            Current#{<<"peers">> => [CurrentPeer, DuplicatePeer]}, schema1_context()
        )
    ).

shipped_peer_file_uses_current_schema_test() ->
    {ok, Bytes} = file:read_file("config/diameter.json"),
    Document = json:decode(Bytes),
    ?assertMatch(
        {ok, #{schema_version := 1}, #{source_schema := 1, migrated := false}},
        opendsc_config_schema:decode(Document, context())
    ).

diameter_global_is_validated_and_binds_the_primary_identity_test() ->
    Global = global_document(),
    Document = (schema1_document([]))#{<<"global">> => Global},
    {ok, #{global := Settings}, _} =
        opendsc_config_schema:decode(Document, schema1_context()),
    ?assertEqual(<<"dra.example.net">>, maps:get(origin_host, Settings)),
    ?assertNot(maps:is_key(listen_address, Settings)),
    ?assertNot(maps:is_key(listen_port, Settings)),
    lists:foreach(
        fun(Invalid) ->
            ?assertMatch(
                {error, _},
                opendsc_config_schema:decode(
                    Document#{<<"global">> => Invalid}, schema1_context()
                )
            )
        end,
        [
            null,
            maps:remove(<<"origin_host">>, Global),
            Global#{<<"unknown">> => true},
            Global#{<<"tw_ms">> => 5999},
            Global#{<<"listen_port">> => 0},
            Global#{<<"listen_address">> => <<"invalid">>}
        ]
    ).

diameter_timer_profiles_share_global_boundaries_test() ->
    Global = global_document(),
    Base = (schema1_document([]))#{<<"global">> => Global},
    lists:foreach(
        fun({Field, Minimum}) ->
            lists:foreach(
                fun(Value) ->
                    GlobalResult = opendsc_config_schema:decode(
                        Base#{<<"global">> => Global#{Field => Value}}, schema1_context()
                    ),
                    ProfileResult = opendsc_config_schema:decode(
                        Base#{<<"diameter_timer_sets">> => #{<<"timers">> => #{Field => Value}}},
                        schema1_context()
                    ),
                    case is_integer(Value) andalso Value >= Minimum of
                        true ->
                            ?assertMatch({ok, _, _}, GlobalResult),
                            ?assertMatch({ok, _, _}, ProfileResult);
                        false ->
                            ?assertMatch({error, _}, GlobalResult),
                            ?assertMatch({error, _}, ProfileResult)
                    end
                end,
                [Minimum - 1, Minimum, 16#FFFFFFFF, 16#100000000, 1.0, null, <<"1">>]
            )
        end,
        [
            {<<"tc_ms">>, 1},
            {<<"tw_ms">>, 6000},
            {<<"capx_timeout_ms">>, 1},
            {<<"dpa_timeout_ms">>, 1}
        ]
    ).

diameter_global_is_authoritative_over_application_environment_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Environment = maps:without(
            opendsc_config_schema:global_settings(), bootstrap(Fixture)
        ),
        ?assertMatch({ok, _}, opendsc_config_schema:bootstrap_files(Environment)),
        ?assertMatch(
            {error, #{reason := moved_to_global}},
            opendsc_config_schema:bootstrap_files(Environment#{tc_ms => 30000})
        ),
        {ok, Settings} =
            opendsc_config_schema:bootstrap_global(Environment, global_document()),
        ?assertEqual(<<"dra.example.net">>, maps:get(origin_host, Settings))
    end).

sctp_listeners_are_peer_local_test() ->
    Global = global_document(),
    ?assertMatch({ok, _}, opendsc_config_schema:global(Global)),
    ?assertMatch(
        {error, _}, opendsc_config_schema:global(Global#{<<"sctp_listeners">> => []})
    ),
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Environment = maps:without(opendsc_config_schema:global_settings(), bootstrap(Fixture)),
        ?assertMatch(
            {error, #{reason := obsolete_setting}},
            opendsc_config_schema:bootstrap_files(Environment#{sctp_listeners => []})
        )
    end).

global_document() ->
    #{
        <<"origin_host">> => <<"dra.example.net">>,
        <<"origin_realm">> => <<"example.net">>,
        <<"vendor_id">> => 10415,
        <<"tc_ms">> => 30000,
        <<"tw_ms">> => 30000,
        <<"capx_timeout_ms">> => 5000,
        <<"dpa_timeout_ms">> => 2000
    }.

f12_dictionary_names_and_numeric_scope_test() ->
    Partner = named_partner(),
    Names = [
        <<"ulr">>, <<"CLR">>, <<"Air">>, <<"IDR">>, <<"DSR">>, <<"PUR">>, <<"RSR">>, <<"NOR">>
    ],
    {ok, #{partners := [Normalized], roles := [Role]}, _} =
        opendsc_config_schema:decode(
            (schema1_document([]))#{
                <<"partners">> => [Partner#{<<"commands">> => Names}],
                <<"roles">> => [
                    #{
                        <<"realm">> => <<"home.example">>,
                        <<"application_id">> => <<"S6D">>,
                        <<"role">> => <<"proxy">>
                    }
                ],
                <<"routes">> => []
            },
            schema1_context()
        ),
    ?assertEqual([16777251, 16777252], maps:get(applications, Normalized)),
    ?assertEqual(16777251, maps:get(application_id, Role)),
    ?assertEqual(
        [
            #{application_id => 16777251, command_code => Code}
         || Code <- [316, 317, 318, 319, 320, 321, 322, 323]
        ],
        maps:get(commands, Normalized)
    ),
    {ok, #{partners := [Numeric]}, _} = opendsc_config_schema:decode(
        (schema1_document([]))#{
            <<"partners">> => [
                Partner#{
                    <<"applications">> => [<<"16777251">>],
                    <<"commands">> => [<<"00316">>, 16#FFFFFF]
                }
            ]
        },
        schema1_context()
    ),
    ?assertEqual([316, 16#FFFFFF], maps:get(commands, Numeric)),
    RelayContext = (schema1_context())#{
        application_modules => #{
            16#FFFFFFFF => #{alias => unused_binding, dictionary => opendsc_s6a_r19}
        }
    },
    ?assertMatch(
        {ok, #{partners := [#{applications := [16#FFFFFFFF]}]}, _},
        opendsc_config_schema:decode(
            (schema1_document([]))#{
                <<"partners">> => [
                    Partner#{<<"applications">> => [<<"relay">>], <<"commands">> => [316]}
                ]
            },
            RelayContext
        )
    ),
    Canonical = opendsc_config_store:canonical_operational(#{
        schema_version => 1, peers => [], routes => [], partners => [Normalized], roles => [Role]
    }),
    ?assertMatch(
        {ok, #{partners := [Normalized], roles := [Role]}, _},
        opendsc_config_schema:decode(Canonical, schema1_context())
    ).

f12_named_scope_rejects_unknown_ambiguous_and_duplicate_test() ->
    Base = (schema1_document([]))#{<<"partners">> => [named_partner()]},
    Context = (schema1_context())#{
        application_modules => #{
            99 => #{alias => other_s6a, dictionary => opendsc_s6a_r19}
        }
    },
    lists:foreach(
        fun({Partner, SelectedContext}) ->
            ?assertMatch(
                {error, _},
                opendsc_config_schema:decode(
                    Base#{<<"partners">> => [Partner]}, SelectedContext
                )
            )
        end,
        [
            {(named_partner())#{<<"commands">> => [<<"unknown-command">>]}, schema1_context()},
            {
                (named_partner())#{<<"applications">> => [<<"unknown-application">>]},
                schema1_context()
            },
            {(named_partner())#{<<"commands">> => [<<"ULR">>, <<"ula">>]}, schema1_context()},
            {(named_partner())#{<<"applications">> => [<<"s6a">>, 16777251]}, schema1_context()},
            {(named_partner())#{<<"applications">> => [16777251, 99]}, Context},
            {(named_partner())#{<<"applications">> => [<<"4294967296">>]}, schema1_context()},
            {(named_partner())#{<<"commands">> => [<<"16777216">>]}, schema1_context()},
            {
                (named_partner())#{
                    <<"commands">> => [
                        #{<<"application_id">> => <<"s13">>, <<"command_code">> => <<"ULR">>}
                    ]
                },
                schema1_context()
            }
        ]
    ),
    {ok, #{partners := [Scoped]}, _} = opendsc_config_schema:decode(
        Base#{
            <<"partners">> => [
                (named_partner())#{
                    <<"applications">> => [16777251, 99],
                    <<"commands">> => [
                        #{<<"application_id">> => <<"s6a">>, <<"command_code">> => <<"ULR">>}
                    ]
                }
            ]
        },
        Context
    ),
    ?assertEqual([#{application_id => 16777251, command_code => 316}], maps:get(commands, Scoped)),
    AliasContext = (schema1_context())#{
        application_modules => #{
            99 => #{alias => 'S6A', dictionary => opendsc_s6a_r19}
        }
    },
    ?assertMatch({error, _}, opendsc_config_schema:decode(Base, AliasContext)),
    {ok, AliasNormalized, _} = opendsc_config_schema:decode(
        Base#{
            <<"partners">> => [
                (named_partner())#{
                    <<"applications">> => [16777251, 99],
                    <<"commands">> => [
                        #{<<"application_id">> => 16777251, <<"command_code">> => 316}
                    ]
                }
            ]
        },
        AliasContext
    ),
    {ok, AliasView} = opendsc_config_schema:present_names(
        json:decode(opendsc_config_store:canonical_operational(AliasNormalized)), AliasContext
    ),
    ?assertMatch(
        {ok, AliasNormalized, _}, opendsc_config_schema:decode(AliasView, AliasContext)
    ),
    Custom = (schema1_context())#{
        application_modules => #{
            16777251 => #{alias => subscriber, dictionary => opendsc_s6a_r19}
        }
    },
    ?assertMatch(
        {ok, _, _},
        opendsc_config_schema:decode(
            Base#{<<"partners">> => [(named_partner())#{<<"applications">> => [<<"SUBSCRIBER">>]}]},
            Custom
        )
    ),
    LongAlias =
        'application_alias_exceeding_the_former_128_byte_limit_but_within_the_supported_UTF8_atom_bound_for_registered_dictionary_context_round_trips',
    LongContext = (schema1_context())#{
        application_modules => #{
            16777251 => #{alias => LongAlias, dictionary => opendsc_s6a_r19}
        }
    },
    {ok, LongNormalized, _} = opendsc_config_schema:decode(
        Base#{
            <<"peers">> => [
                (schema1_peer(<<"in">>, <<"inbound">>))#{
                    <<"advertised_applications">> => [atom_to_binary(LongAlias)]
                }
            ],
            <<"partners">> => [
                (named_partner())#{<<"applications">> => [atom_to_binary(LongAlias)]}
            ]
        },
        LongContext
    ),
    {ok, Presented} = opendsc_config_schema:present_names(
        json:decode(opendsc_config_store:canonical_operational(LongNormalized)), LongContext
    ),
    ?assertMatch(
        {ok, LongNormalized, _},
        opendsc_config_schema:decode(Presented, LongContext#{source => stored})
    ).

f12_name_input_size_boundaries_test() ->
    Partner = named_partner(),
    MaxApplicationId = <<(binary:copy(<<"0">>, 1016))/binary, "16777251">>,
    MaxCommandCode = <<(binary:copy(<<"0">>, 1021))/binary, "316">>,
    {ok, #{partners := [Normalized]}, _} = opendsc_config_schema:decode(
        (schema1_document([]))#{
            <<"partners">> => [
                Partner#{
                    <<"applications">> => [MaxApplicationId],
                    <<"commands">> => [MaxCommandCode]
                }
            ]
        },
        schema1_context()
    ),
    ?assertEqual([16777251], maps:get(applications, Normalized)),
    ?assertEqual([316], maps:get(commands, Normalized)),
    TooLongName = binary:copy(<<"x">>, 1025),
    TooLongNumeric = <<(binary:copy(<<"0">>, 1017))/binary, "16777251">>,
    lists:foreach(
        fun(Invalid) ->
            ?assertMatch(
                {error, _},
                opendsc_config_schema:decode(
                    (schema1_document([]))#{
                        <<"partners">> => [
                            Partner#{<<"applications">> => [Invalid], <<"commands">> => [316]}
                        ]
                    },
                    schema1_context()
                )
            ),
            ?assertMatch(
                {error, _},
                opendsc_config_schema:decode(
                    (schema1_document([]))#{
                        <<"partners">> => [
                            Partner#{<<"applications">> => [16777251], <<"commands">> => [Invalid]}
                        ]
                    },
                    schema1_context()
                )
            )
        end,
        [TooLongName, TooLongNumeric]
    ).

f12_named_routes_and_removal_rules_test() ->
    Peer = schema1_peer(<<"in">>, <<"inbound">>),
    Partner = (named_partner())#{
        <<"peer_ids">> => [<<"in">>],
        <<"remove_avps">> => [
            #{
                <<"application_id">> => <<"s6a">>,
                <<"command_code">> => <<"ULR">>,
                <<"max_depth">> => 1,
                <<"path">> => [#{<<"vendor_id">> => 0, <<"code">> => 301}]
            }
        ]
    },
    {ok, #{routes := [Route], partners := [Normalized]}, _} =
        opendsc_config_schema:decode(
            (schema1_document([Peer]))#{
                <<"partners">> => [Partner],
                <<"routes">> => [
                    #{
                        <<"realm">> => <<"home.example">>,
                        <<"application_id">> => <<"S6a">>,
                        <<"peer_id">> => <<"in">>
                    }
                ]
            },
            schema1_context()
        ),
    ?assertEqual(16777251, maps:get(application_id, Route)),
    ?assertMatch(
        [#{application_id := 16777251, command_code := 316}],
        maps:get(remove_avps, Normalized)
    ).

named_partner() ->
    #{
        <<"id">> => <<"named">>,
        <<"peer_ids">> => [],
        <<"inbound_origin_realms">> => [<<"partner.example">>],
        <<"outbound_destination_realms">> => [<<"home.example">>],
        <<"applications">> => [<<"S6a">>, <<"s13">>],
        <<"commands">> => [<<"ULR">>],
        <<"screening_mode">> => <<"enforce">>,
        <<"on_reject">> => #{<<"action">> => <<"answer">>, <<"result_code">> => 5003}
    }.

validation_mode_defaults_to_strict_and_rejects_unknown_values_test() ->
    Peer = schema1_peer(<<"in">>, <<"inbound">>),
    {ok, #{peers := [Omitted]}, _} =
        opendsc_config_schema:decode(schema1_document([Peer]), schema1_context()),
    {ok, #{peers := [ExplicitStrict]}, _} = opendsc_config_schema:decode(
        schema1_document([Peer#{<<"validation_mode">> => <<"strict">>}]), schema1_context()
    ),
    ?assertEqual(ExplicitStrict, Omitted),
    ?assertEqual(strict, maps:get(validation_mode, Omitted)),
    {ok, #{peers := [NonStrict]}, _} = opendsc_config_schema:decode(
        schema1_document([Peer#{<<"validation_mode">> => <<"non_strict">>}]), schema1_context()
    ),
    ?assertEqual(non_strict, maps:get(validation_mode, NonStrict)),
    lists:foreach(
        fun(Value) ->
            ?assertMatch(
                {error, _},
                opendsc_config_schema:decode(
                    schema1_document([Peer#{<<"validation_mode">> => Value}]), schema1_context()
                )
            )
        end,
        [<<"permissive">>, <<"NON_STRICT">>, null, true, 1]
    ).

f12_screening_modes_validate_and_preserve_omission_test() ->
    {ok, #{peers := Peers}, _} = opendsc_config_schema:decode(
        schema1_document([schema1_peer(<<"in">>, <<"inbound">>)]), schema1_context()
    ),
    Partner = #{
        <<"id">> => <<"partner-a">>,
        <<"peer_ids">> => [<<"in">>],
        <<"inbound_origin_realms">> => [<<"Partner.Example">>],
        <<"outbound_destination_realms">> => [<<"home.example">>],
        <<"on_reject">> => #{<<"action">> => <<"answer">>, <<"result_code">> => 5003}
    },
    {ok, #{partners := [Omitted]}} =
        opendsc_config_schema:validate_f12_candidates([Partner], [], Peers),
    ?assertNot(maps:is_key(screening_mode, Omitted)),
    lists:foreach(
        fun({Value, Expected}) ->
            {ok, #{partners := [Normalized]}} =
                opendsc_config_schema:validate_f12_candidates(
                    [Partner#{<<"screening_mode">> => Value}], [], Peers
                ),
            ?assertEqual(Expected, maps:get(screening_mode, Normalized)),
            {ok, Document} = opendsc_config_store:document(1, #{
                schema_version => 1,
                peers => Peers,
                routes => [],
                partners => [Normalized],
                roles => [],
                backends => [],
                sctp_parameter_sets => #{}
            }),
            ?assertEqual(
                Value, maps:get(<<"screening_mode">>, hd(maps:get(<<"partners">>, Document)))
            )
        end,
        [{<<"enforce">>, enforce}, {<<"allow_all">>, allow_all}]
    ),
    lists:foreach(
        fun(Invalid) ->
            ?assertMatch(
                {error, _},
                opendsc_config_schema:validate_f12_candidates([Invalid], [], Peers)
            )
        end,
        [
            Partner#{<<"screening_mode">> => <<"unknown">>},
            Partner#{<<"screening_mode">> => null},
            Partner#{<<"screening_mode">> => true},
            Partner#{<<"screening_mode">> => <<"allow_all">>, <<"inbound_origin_realms">> => []},
            Partner#{
                <<"screening_mode">> => <<"allow_all">>, <<"outbound_destination_realms">> => []
            }
        ]
    ).

f12_policy_candidate_validation_test() ->
    {ok, #{peers := Peers}, _} = opendsc_config_schema:decode(
        schema1_document([schema1_peer(<<"in">>, <<"inbound">>)]), schema1_context()
    ),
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

operational_decodes_partner_and_role_test() ->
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
    Candidate = (schema1_document([schema1_peer(<<"in">>, <<"inbound">>)]))#{
        <<"partners">> => [Partner],
        <<"roles">> => [Role]
    },
    ?assertMatch(
        {ok,
            #{
                schema_version := 1,
                backends := [],
                partners := [#{id := <<"partner-a">>}],
                roles := [#{realm := <<"home.example.net">>, role := proxy}]
            },
            #{source_schema := 1, migrated := false}},
        opendsc_config_schema:decode(Candidate, schema1_context())
    ).

obsolete_formats_and_peer_fields_are_rejected_test() ->
    LegacyPeer = legacy_peer(<<"in">>),
    Current = schema1_document([schema1_peer(<<"in">>, <<"inbound">>)]),
    ?assertMatch({ok, _, _}, opendsc_config_schema:decode(Current, schema1_context())),
    lists:foreach(
        fun(Candidate) ->
            ?assertMatch({error, _}, opendsc_config_schema:decode(Candidate, schema1_context()))
        end,
        [
            Current#{<<"peers">> => [LegacyPeer]},
            Current#{<<"schema_version">> => 2},
            Current#{<<"schema_version">> => 3}
        ]
    ).

current_schema_accepts_backend_binding_and_primary_peer_identity_test() ->
    Backend = #{
        <<"id">> => <<"hss">>,
        <<"module">> => <<"opendsc_app">>,
        <<"local_identity">> => <<"hss.example.net">>,
        <<"applications">> => [16777251],
        <<"alarm_raise_count">> => 8,
        <<"alarm_clear_count">> => 3,
        <<"alarm_window_ms">> => 30000
    },
    Root = (schema1_document([schema1_peer(<<"in">>, <<"inbound">>)]))#{
        <<"backends">> => [Backend]
    },
    ?assertMatch(
        {ok,
            #{
                schema_version := 1,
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
                peers := [#{local_identity := <<"opendsc.example.net">>}]
            },
            #{source_schema := 1, migrated := false}},
        opendsc_config_schema:decode(Root, schema1_context())
    ).

backend_ids_share_management_utf8_byte_and_control_bounds_test() ->
    Backend = #{
        <<"id">> => <<"hss">>,
        <<"module">> => <<"opendsc_app">>,
        <<"local_identity">> => <<"hss.example.net">>,
        <<"applications">> => [16777251]
    },
    Root = (schema1_document([]))#{<<"backends">> => [Backend]},
    Invalid =
        [<<>>, <<255>>, binary:copy(<<"x">>, 129), binary:copy(<<195, 169>>, 65)] ++
            [<<"hss", C>> || C <- lists:seq(0, 31) ++ [127]],
    lists:foreach(
        fun(Id) ->
            ?assertMatch(
                {error, _},
                opendsc_config_schema:decode(
                    Root#{<<"backends">> => [Backend#{<<"id">> => Id}]}, schema1_context()
                )
            )
        end,
        Invalid
    ),
    lists:foreach(
        fun(Id) ->
            ?assertMatch(
                {ok, _, _},
                opendsc_config_schema:decode(
                    Root#{<<"backends">> => [Backend#{<<"id">> => Id}]}, schema1_context()
                )
            )
        end,
        [<<"hss.a/%">>, binary:copy(<<"x">>, 128), binary:copy(<<195, 169>>, 64)]
    ).

current_schema_rejects_unknown_modules_conflicting_owners_and_legacy_peer_identity_test() ->
    Backend = #{
        <<"id">> => <<"hss">>,
        <<"module">> => <<"opendsc_app">>,
        <<"local_identity">> => <<"hss.example.net">>,
        <<"applications">> => [16777251]
    },
    Peer = schema1_peer(<<"in">>, <<"inbound">>),
    Base = (schema1_document([Peer]))#{<<"backends">> => [Backend]},
    ?assertMatch({ok, _, _}, opendsc_config_schema:decode(Base, schema1_context())),
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(
            Base#{<<"backends">> => [Backend#{<<"module">> => <<"f13_unloaded_backend_xyz">>}]},
            schema1_context()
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
            schema1_context()
        )
    ),
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(
            Base#{<<"peers">> => [Peer#{<<"local_identity">> => <<"unknown.example.net">>}]},
            schema1_context()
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
            schema1_context()
        )
    ).

current_schema_defaults_empty_policy_and_rejects_old_version_test() ->
    Candidate = maps:without(
        [<<"backends">>, <<"partners">>, <<"roles">>],
        schema1_document([schema1_peer(<<"in">>, <<"inbound">>)])
    ),
    ?assertMatch(
        {ok, #{schema_version := 1, backends := [], partners := [], roles := []}, #{
            source_schema := 1, migrated := false
        }},
        opendsc_config_schema:decode(Candidate, schema1_context())
    ),
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(Candidate#{<<"schema_version">> => 2}, schema1_context())
    ).

peer_local_endpoints_do_not_require_catalogue_test() ->
    Legacy = #{<<"peers">> => [maps:remove(<<"listener_id">>, peer())]},
    ?assertMatch({error, _}, opendsc_config:decode(json:encode(Legacy))),
    ?assertMatch({error, _}, opendsc_config:decode_operational(json:encode(document()))),
    ?assertMatch({error, _}, opendsc_config_schema:decode(document(), #{})),
    ?assertMatch({error, _}, opendsc_config:decode(json:encode(Legacy), context())),
    Inbound = schema1_document([schema1_peer(<<"in">>, <<"inbound">>)]),
    ?assertMatch({ok, [_], []}, opendsc_config:decode(json:encode(Inbound))),
    ?assertMatch({ok, _, []}, opendsc_config:decode_operational(json:encode(Inbound))),
    Outbound = schema1_peer(<<"out">>, <<"outbound">>),
    ?assertMatch(
        {ok, [_], []}, opendsc_config:decode(json:encode(schema1_document([Outbound])))
    ).

duplicate_keys_and_remainder_test() ->
    Peer = iolist_to_binary(json:encode(schema1_peer(<<"in">>, <<"inbound">>))),
    Valid = iolist_to_binary(
        json:encode(schema1_document([schema1_peer(<<"in">>, <<"inbound">>)]))
    ),
    ?assertMatch(
        {ok, _, _},
        opendsc_config_schema:decode(<<Valid/binary, " \r\n\t">>, context())
    ),
    lists:foreach(
        fun(Bytes) -> ?assertMatch({error, _}, opendsc_config_schema:decode(Bytes, context())) end,
        [
            <<"{\"schema_version\":1,\"schema_version\":2,\"peers\":[]}">>,
            <<"{\"schema_version\":1,\"peers\":[],\"peers\":[]}">>,
            <<"{\"schema_version\":1,\"peers\":[],\"sctp_parameter_sets\":{\"unused\":{\"heartbeat_ms\":1,\"heartbeat_ms\":2}}}">>,
            <<"{\"schema_version\":1,\"peers\":[", Peer/binary,
                "],\"default_route\":{\"peers\":[{\"peer_id\":\"in\"}],\"failover\":{\"on_timeout\":false,\"on_timeout\":true}}}">>,
            <<Valid/binary, "{}">>,
            <<Valid/binary, " null">>,
            <<Valid/binary, 0>>,
            <<"{\"peers\":[],\"unknown\":\"", 255, "\"}">>
        ]
    ).

unknown_fields_and_future_features_test() ->
    Peer = schema1_peer(<<"in">>, <<"inbound">>),
    Good = schema1_document([Peer]),
    ?assertMatch({ok, _, _}, opendsc_config_schema:decode(Good, schema1_context())),
    lists:foreach(
        fun(Bad) ->
            ?assertMatch({error, _}, opendsc_config_schema:decode(Bad, schema1_context()))
        end,
        [
            Good#{<<"unknown">> => false},
            Good#{<<"tls">> => #{}},
            Good#{<<"policies">> => []},
            Good#{
                <<"partners">> => [#{<<"id">> => <<"partner-a">>}]
            },
            Good#{peers => []},
            Good#{<<"peers">> => self()},
            Good#{<<"peers">> => [Peer#{<<"direction">> => inbound}]},
            Good#{<<"peers">> => [Peer#{<<"id">> => make_ref()}]},
            Good#{<<"peers">> => [Peer#{<<"id">> => fun() -> ok end}]},
            Good#{<<"peers">> => [Peer#{<<"transport">> => <<"tls">>}]},
            Good#{<<"peers">> => [Peer#{<<"extra">> => true}]},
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
    Good = schema1_document([schema1_peer(<<"in">>, <<"inbound">>)]),
    ?assertMatch({ok, _, _}, opendsc_config_schema:decode(Good, schema1_context())),
    lists:foreach(
        fun(_) ->
            Key = <<"f10-unknown-", (binary:encode_hex(crypto:strong_rand_bytes(16)))/binary>>,
            ?assertError(badarg, binary_to_existing_atom(Key, utf8)),
            {error, Diagnostic} = opendsc_config_schema:decode(
                json:encode(Good#{Key => <<"synthetic-private-value">>}), schema1_context()
            ),
            ?assertError(badarg, binary_to_existing_atom(Key, utf8)),
            Bytes = term_to_binary(Diagnostic),
            ?assertEqual(nomatch, binary:match(Bytes, Key)),
            ?assertEqual(nomatch, binary:match(Bytes, <<"synthetic-private-value">>))
        end,
        lists:seq(1, 16)
    ).

duplicates_and_references_reject_complete_documents_test() ->
    Peer = schema1_peer(<<"in">>, <<"inbound">>),
    Good = schema1_document([Peer]),
    Other = (schema1_peer(<<"other">>, <<"inbound">>))#{<<"local_port">> => 3869},
    ?assertMatch({ok, _, _}, opendsc_config_schema:decode(Good, schema1_context())),
    ?assertMatch(
        {ok, _, _},
        opendsc_config_schema:decode(Good#{<<"peers">> => [Peer, Other]}, schema1_context())
    ),
    lists:foreach(
        fun(Bad) ->
            ?assertMatch({error, _}, opendsc_config_schema:decode(Bad, schema1_context()))
        end,
        [
            Good#{<<"peers">> => [Peer, Peer]},
            Good#{
                <<"peers">> => [Peer, Other#{<<"diameter_host">> => <<"IN.EXAMPLE.NET">>}]
            },
            Good#{<<"routes">> => [route(), route()]},
            Good#{<<"routes">> => [(route())#{<<"peer_id">> => <<"missing">>}]},
            Good#{<<"peers">> => [Peer, null]},
            Good#{<<"routes">> => [route(), null]},
            Good#{<<"peers">> => [maps:remove(<<"local_address">>, Peer)]},
            Good#{<<"peers">> => [Peer#{<<"listener_id">> => <<"missing">>}]},
            Good#{<<"peers">> => [Peer, Other#{<<"local_port">> => 3868}]},
            Good#{<<"peers">> => [maps:remove(<<"local_port">>, Peer)]},
            Good#{
                <<"peers">> => [
                    Peer#{
                        <<"direction">> => <<"outbound">>
                    }
                ]
            }
        ]
    ).

legacy_listener_mapping_cannot_enable_import_test() ->
    LegacyPeer = maps:remove(<<"listener_id">>, peer()),
    Legacy = #{<<"peers">> => [LegacyPeer], <<"routes">> => [route()]},
    Ambiguous = (context())#{
        listener_catalogue => catalogue([
            {<<"tcp-primary">>, tcp, [{127, 0, 0, 1}], 3868},
            {<<"spare">>, tcp, [{127, 0, 0, 1}], 3869}
        ])
    },
    Explicit = Ambiguous#{legacy_inbound_listener_map => #{<<"in">> => <<"spare">>}},
    lists:foreach(
        fun(Context) ->
            ?assertMatch({error, _}, opendsc_config_schema:decode(Legacy, Context)),
            ?assertMatch(
                {error, _},
                opendsc_config_schema:decode(Legacy#{<<"schema_version">> => 1}, Context)
            )
        end,
        [context(), Ambiguous, Explicit]
    ),
    Current = (schema1_document([schema1_peer(<<"in">>, <<"inbound">>)]))#{
        <<"routes">> => [route()]
    },
    ?assertMatch(
        {ok, #{peers := [#{local_port := 3868}], routes := [_]}, _},
        opendsc_config_schema:decode(Current, Explicit)
    ).

peer_local_transport_and_routes_round_trip_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Import = #{<<"tcp4">> => <<"tcp-1">>},
        {ok, Bootstrap} = opendsc_config:bootstrap((bootstrap(Fixture))#{
            tcp_listeners => [
                #{addresses => [<<"127.0.0.1">>], port => 3869},
                #{id => <<"tcp-v6">>, addresses => [<<"::1">>], port => 3868}
            ],
            legacy_inbound_listener_map => Import
        }),
        Context = (maps:with([listener_catalogue, legacy_inbound_listener_map], Bootstrap))#{
            source => seed
        },
        Tcp4 = (schema1_peer(<<"tcp4">>, <<"inbound">>))#{
            <<"address">> => <<"127.0.0.2">>, <<"local_port">> => 3869
        },
        Tcp6 = (schema1_peer(<<"tcp6">>, <<"inbound">>))#{
            <<"address">> => <<"2001:db8::2">>, <<"local_address">> => <<"::1">>
        },
        Sctp2 = (maps:without(
            [<<"address">>, <<"local_address">>], schema1_peer(<<"sctp2">>, <<"inbound">>)
        ))#{
            <<"transport">> => <<"sctp">>,
            <<"addresses">> => [<<"127.0.0.5">>, <<"127.0.0.6">>],
            <<"local_addresses">> => [<<"127.0.0.3">>, <<"127.0.0.4">>],
            <<"sctp_parameters">> => <<"tuned">>
        },
        Sctp1 = (maps:without(
            [<<"address">>, <<"local_address">>], schema1_peer(<<"sctp1">>, <<"inbound">>)
        ))#{
            <<"transport">> => <<"sctp">>,
            <<"addresses">> => [<<"127.0.0.8">>],
            <<"local_addresses">> => [<<"127.0.0.7">>]
        },
        Outbound = (schema1_peer(<<"sctp-out">>, <<"outbound">>))#{
            <<"transport">> => <<"sctp">>,
            <<"sctp_parameters">> => <<"default">>,
            <<"port">> => 3868,
            <<"local_port">> => 0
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
        CurrentDocument = Legacy#{<<"schema_version">> => 1},
        {ok, Expected, #{source_schema := 1, migrated := false}} =
            opendsc_config_schema:decode(CurrentDocument, Context),
        ?assertMatch(
            #{
                schema_version := 1,
                peers := [
                    #{
                        id := <<"tcp4">>,
                        origin_host := <<"tcp4.example.net">>,
                        origin_realm := <<"example.net">>,
                        local_port := 3869,
                        address := {127, 0, 0, 2}
                    },
                    #{id := <<"tcp6">>, local_port := 3868},
                    #{
                        id := <<"sctp2">>,
                        local_port := 3868,
                        addresses := [{127, 0, 0, 5}, {127, 0, 0, 6}],
                        local_addresses := [{127, 0, 0, 3}, {127, 0, 0, 4}],
                        sctp_params := #{heartbeat_ms := 5000}
                    },
                    #{
                        id := <<"sctp1">>,
                        local_port := 3868,
                        sctp_params := #{heartbeat_ms := 30000}
                    },
                    #{
                        id := <<"sctp-out">>,
                        direction := outbound,
                        sctp_parameters := <<"default">>,
                        local_port := 0,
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
                {ok, Decoded, Metadata} = opendsc_config_schema:decode(Input, Context),
                ?assertEqual(Expected, Decoded),
                ?assertMatch(#{source_schema := 1, migrated := false}, Metadata)
            end,
            [CurrentDocument, json:encode(CurrentDocument)]
        ),
        ?assertMatch({error, _}, opendsc_config_schema:decode(Legacy, Context)),
        ?assertMatch(
            {error, _},
            opendsc_config_schema:decode(
                CurrentDocument#{
                    <<"peers">> => [
                        Tcp4#{<<"listener_id">> => <<"tcp-1">>}, Tcp6, Sctp2, Sctp1, Outbound
                    ]
                },
                Context
            )
        ),
        OtherImport = Context#{legacy_inbound_listener_map => #{<<"tcp4">> => <<"tcp-primary">>}},
        ?assertMatch(
            {ok, Expected, #{source_schema := 1, migrated := false}},
            opendsc_config_schema:decode(CurrentDocument, OtherImport)
        )
    end).

peer_local_sources_are_independent_test() ->
    Import = #{<<"primary">> => <<"tcp-primary">>, <<"fallback">> => <<"spare">>},
    Context = (context())#{
        listener_catalogue => catalogue([
            {<<"tcp-primary">>, tcp, [{127, 0, 0, 1}], 3868},
            {<<"spare">>, tcp, [{127, 0, 0, 1}], 3869},
            {<<"sctp-1">>, sctp, [{127, 0, 0, 1}], 3868}
        ]),
        legacy_inbound_listener_map => Import
    },
    PrimaryPeer = schema1_peer(<<"primary">>, <<"inbound">>),
    FallbackPeer = (schema1_peer(<<"fallback">>, <<"inbound">>))#{<<"local_port">> => 3869},
    Primary = schema1_document([PrimaryPeer]),
    Fallback = schema1_document([FallbackPeer]),
    ?assertMatch(
        {ok, #{peers := [#{id := <<"primary">>, local_port := 3868}]}, _},
        opendsc_config_schema:decode(Primary, Context)
    ),
    ?assertMatch(
        {ok, #{peers := [#{id := <<"fallback">>, local_port := 3869}]}, _},
        opendsc_config_schema:decode(Fallback, Context#{source => stored})
    ),
    Both = schema1_document([PrimaryPeer, FallbackPeer]),
    ?assertMatch({ok, #{peers := [_, _]}, _}, opendsc_config_schema:decode(Both, Context)),
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(
            Both#{<<"peers">> => [PrimaryPeer, FallbackPeer#{<<"local_port">> => 3868}]}, Context
        )
    ),
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(
            Primary#{
                <<"peers">> => [PrimaryPeer#{<<"listener_id">> => <<"tcp-primary">>}]
            },
            Context
        )
    ).

peer_local_generated_address_and_route_forms_test() ->
    Seed = 1701,
    lists:foreach(fun(Trial) -> peer_local_form_trial(Seed, Trial) end, lists:seq(0, 127)).

peer_local_form_trial(Seed, Trial) ->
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
        maps:without(
            [<<"address">>, <<"local_address">>], schema1_peer(Id, <<"inbound">>)
        ),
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
    Current = (schema1_document([Peer]))#{<<"routes">> => [Route]},
    ParsedLocal = [
        begin
            {ok, Address} = inet:parse_address(binary_to_list(A)),
            Address
        end
     || A <- LocalInput
    ],
    Context = schema1_context(),
    {ok, Expected, _} = opendsc_config_schema:decode(Current, Context),
    {ok, Actual, Metadata} = opendsc_config_schema:decode(json:encode(Current), Context),
    ?assertEqual(Expected, Actual, #{seed => Seed, trial => Trial}),
    ?assertMatch(
        #{
            peers := [#{id := Id, local_port := 3868, local_addresses := ParsedLocal}],
            routes := [#{peers := [#{peer_id := Id}]}]
        },
        Actual,
        #{seed => Seed, trial => Trial}
    ),
    ?assertMatch(#{source_schema := 1, migrated := false}, Metadata, #{seed => Seed, trial => Trial}),
    Invalid = Current#{
        <<"routes">> => [
            Route,
            #{<<"realm">> => <<"invalid.example.net">>, <<"peer_id">> => <<"missing">>}
        ]
    },
    ?assertMatch(
        {error, _}, opendsc_config_schema:decode(Invalid, Context), #{seed => Seed, trial => Trial}
    ).

inbound_peer_device_controls_bind_overlap_test() ->
    BoundPeer = (schema1_peer(<<"in">>, <<"inbound">>))#{<<"bind_device">> => <<"vrf-a">>},
    OtherPeer = (schema1_peer(<<"other">>, <<"inbound">>))#{<<"bind_device">> => <<"vrf-b">>},
    ?assertMatch(
        {ok, #{peers := [#{bind_device := <<"vrf-a">>}, #{bind_device := <<"vrf-b">>}]}, _},
        opendsc_config_schema:decode(schema1_document([BoundPeer, OtherPeer]), schema1_context())
    ),
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(
            schema1_document([BoundPeer, OtherPeer#{<<"bind_device">> => <<"vrf-a">>}]),
            schema1_context()
        )
    ),
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(
            schema1_document([BoundPeer, maps:remove(<<"bind_device">>, OtherPeer)]),
            schema1_context()
        )
    ).

sctp_multihomed_peer_device_controls_bind_overlap_test() ->
    SctpPeer = (maps:without(
        [<<"address">>, <<"local_address">>], schema1_peer(<<"in">>, <<"inbound">>)
    ))#{
        <<"transport">> => <<"sctp">>,
        <<"addresses">> => [<<"127.0.0.1">>, <<"127.0.0.2">>],
        <<"local_addresses">> => [<<"127.0.0.1">>, <<"127.0.0.2">>],
        <<"bind_device">> => <<"vrf-a">>
    },
    Other = SctpPeer#{
        <<"id">> => <<"other">>,
        <<"diameter_host">> => <<"other.example.net">>,
        <<"bind_device">> => <<"vrf-b">>
    },
    ?assertMatch(
        {ok, #{peers := [#{bind_device := <<"vrf-a">>}, #{bind_device := <<"vrf-b">>}]}, _},
        opendsc_config_schema:decode(schema1_document([SctpPeer, Other]), schema1_context())
    ),
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(
            schema1_document([SctpPeer, Other#{<<"bind_device">> => <<"vrf-a">>}]),
            schema1_context()
        )
    ),
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(
            schema1_document([SctpPeer#{<<"bind_device">> => <<"vrf/a">>}]), schema1_context()
        )
    ).

legacy_listener_inference_is_not_enabled_by_device_test() ->
    Context = context(),
    Catalogue = maps:get(listener_catalogue, Context),
    Endpoint = maps:get(<<"tcp-primary">>, Catalogue),
    BoundEndpoint = Endpoint#{port => 3869, device => <<"vrf-a">>},
    BothContext = Context#{
        listener_catalogue => Catalogue#{<<"device-bound">> => BoundEndpoint}
    },
    LegacyPeer = legacy_peer(<<"in">>),
    Legacy = #{<<"peers">> => [LegacyPeer]},
    ?assertMatch({error, _}, opendsc_config_schema:decode(Legacy, BothContext)),
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(
            Legacy#{<<"peers">> => [LegacyPeer#{<<"bind_device">> => <<"vrf-a">>}]},
            BothContext
        )
    ),
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(
            Legacy,
            BothContext#{legacy_inbound_listener_map => #{<<"in">> => <<"device-bound">>}}
        )
    ),
    ?assertMatch(
        {error, _},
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
                #{
                    tcp_listeners => [#{id => <<"duplicate">>, addresses => [<<"127.0.0.1">>]}],
                    sctp_listeners => [#{id => <<"duplicate">>, addresses => [<<"127.0.0.2">>]}]
                },
                #{legacy_inbound_listener_map => #{<<"absent">> => <<"missing">>}}
            ]
        ),
        ?assertMatch(
            {error, #{reason := obsolete_setting}},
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
        Document = schema1_document([schema1_peer(<<"in">>, <<"inbound">>)]),
        ?assertMatch(
            {ok, _, []}, opendsc_config_schema:decode_operational(Document, schema1_context())
        ),
        ?assertMatch(
            {error, _},
            opendsc_config_schema:decode_operational(
                Document#{<<"drain_timeout_ms">> => 1000}, schema1_context()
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
    Context = (schema1_context())#{source => runtime, current_metadata => Metadata},
    Edited = (schema1_document([schema1_peer(<<"in">>, <<"inbound">>)]))#{
        <<"routes">> => [route()]
    },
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
    Good = schema1_document([schema1_peer(<<"in">>, <<"inbound">>)]),
    ?assertMatch({ok, _, _}, opendsc_config_schema:decode(Good, schema1_context())),
    lists:foreach(
        fun({Setting, Value}) ->
            Candidate = Good#{<<"routes">> => [route()], Setting => Value},
            {error, #{reasons := Reasons}} = opendsc_config_schema:decode(
                Candidate, (schema1_context())#{source => runtime}
            ),
            ?assert(lists:any(fun(#{reason := Reason}) -> Reason =:= restart_required end, Reasons))
        end,
        [
            {<<"drain_timeout_ms">>, 5000},
            {<<"tcp_listeners">>, []},
            {<<"config_state_dir">>, <<"/synthetic/private/state">>}
        ]
    ).

compiler_diagnostics_cannot_produce_a_snapshot_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        {ok, Bootstrap} = opendsc_config:bootstrap(bootstrap(Fixture)),
        {ok, Operational, _} = opendsc_config_schema:decode(
            (schema1_document([schema1_peer(<<"in">>, <<"inbound">>)]))#{
                <<"routes">> => [
                    (route())#{
                        <<"application_id">> => 4,
                        <<"match">> => #{
                            <<"path">> => [<<"unknown-avp">>], <<"operator">> => <<"exists">>
                        }
                    }
                ]
            },
            schema1_context()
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
        {ok, Operational, _} = opendsc_config_schema:decode(
            schema1_document([schema1_peer(<<"in">>, <<"inbound">>)]), schema1_context()
        ),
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
        Peer = schema1_peer(<<"in">>, <<"inbound">>),
        Document = schema1_document([Peer]),
        {ok, Initial, _} = opendsc_config_schema:decode(Document, schema1_context()),
        {ok, First} = opendsc_config:prepare_snapshot(1, Initial, Bootstrap, undefined),
        FirstRevision = maps:get(<<"in">>, maps:get(peer_revisions, First)),
        {ok, RouteOnly, _} = opendsc_config_schema:decode(
            Document#{<<"routes">> => [route()]}, schema1_context()
        ),
        {ok, Second} = opendsc_config:prepare_snapshot(2, RouteOnly, Bootstrap, First),
        SecondRevision = maps:get(<<"in">>, maps:get(peer_revisions, Second)),
        ?assertEqual(FirstRevision, SecondRevision),
        {ok, Edited, _} = opendsc_config_schema:decode(
            Document#{
                <<"peers">> => [Peer#{<<"address">> => <<"127.0.0.3">>}]
            },
            schema1_context()
        ),
        {ok, Third} = opendsc_config:prepare_snapshot(3, Edited, Bootstrap, Second),
        ThirdRevision = maps:get(<<"in">>, maps:get(peer_revisions, Third)),
        ?assertNotEqual(SecondRevision, ThirdRevision),
        {ok, RestoredDefinition} = opendsc_config:prepare_snapshot(4, Initial, Bootstrap, Third),
        ?assertNotEqual(
            FirstRevision, maps:get(<<"in">>, maps:get(peer_revisions, RestoredDefinition))
        )
    end).

bootstrap_requires_diameter_file_setting_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Base = maps:remove(diameter_file, bootstrap(Fixture)),
        Path = maps:get(diameter_file, Fixture),
        ?assertMatch({error, _}, opendsc_config:bootstrap(Base)),
        ?assertMatch({error, _}, opendsc_config:bootstrap(Base#{peers_file => Path})),
        {ok, Valid} = opendsc_config:bootstrap(Base#{diameter_file => Path}),
        ?assertEqual(unicode:characters_to_binary(Path), maps:get(diameter_file, Valid))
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
        {ok, WithKeyId} =
            opendsc_config:bootstrap(Base#{pseudonym_active_key_id => <<"k1">>}),
        ?assertEqual(<<"k1">>, maps:get(pseudonym_active_key_id, WithKeyId)),
        {ok, WithRetainedKeys} = opendsc_config:bootstrap(
            Base#{
                pseudonym_active_key_id => <<"k2">>,
                pseudonym_key_files => #{
                    <<"k1">> => <<"/var/lib/opendsc/pseudonym-old.key">>,
                    <<"k2">> => <<"/var/lib/opendsc/pseudonym.key">>
                }
            }
        ),
        ?assertEqual(
            #{
                <<"k1">> => <<"/var/lib/opendsc/pseudonym-old.key">>,
                <<"k2">> => <<"/var/lib/opendsc/pseudonym.key">>
            },
            maps:get(pseudonym_key_files, WithRetainedKeys)
        ),
        ?assertMatch(
            {error, _},
            opendsc_config:bootstrap(
                Base#{
                    pseudonym_active_key_id => <<"k2">>,
                    pseudonym_key_files => #{<<"k1">> => <<"/var/lib/opendsc/old.key">>}
                }
            )
        ),
        ?assertMatch(
            {error, _},
            opendsc_config:bootstrap(
                Base#{
                    pseudonym_active_key_id => <<"k2">>,
                    pseudonym_key_files => #{
                        <<"k2">> => <<"/var/lib/opendsc/other.key">>
                    }
                }
            )
        ),
        ?assertMatch(
            {error, _},
            opendsc_config:bootstrap(Base#{pseudonym_active_key_id => <<"bad.id">>})
        ),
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
                {listen_port, 3868},
                {tcp_listeners, [
                    #{addresses => [<<"0.0.0.0">>], port => 3868},
                    #{addresses => [<<"127.0.0.1">>], port => 3868}
                ]}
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
            ]
        }),
        ?assertEqual(
            [<<"spare">>, <<"tcp-2">>],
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
                16777217 => #{alias => sh, dictionary => opendsc_sh_r19},
                16777255 => #{alias => slg, dictionary => opendsc_slg_r19},
                16777291 => #{alias => slh, dictionary => opendsc_slh_r19}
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
                16777217 := #{alias := sh, dictionary := opendsc_sh_r19},
                16777255 := #{alias := slg, dictionary := opendsc_slg_r19}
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
                16777255 := #{alias := slg, dictionary := opendsc_slg_r19},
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
        {ok, #{schema_version := 1, management_users := [#{role := administrator}]}, _},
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
        <<"schema_version">> => 1,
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
    ok = malformed_trials(Count, rand:seed_s(exsplus, {Seed, 17, 29}), Seed, 1),
    schema1_endpoint_trials(Seed, Count).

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

schema1_peer_local_endpoint_boundaries_test() ->
    Inbound = schema1_peer(<<"in">>, <<"inbound">>),
    Outbound = schema1_peer(<<"out">>, <<"outbound">>),
    lists:foreach(
        fun({Peer, Port}) ->
            assert_schema1_valid(schema1_document([Peer#{<<"local_port">> => Port}]))
        end,
        [{Inbound, 1}, {Inbound, 65535}, {Outbound, 0}, {Outbound, 1}, {Outbound, 65535}]
    ),
    assert_schema1_valid(
        schema1_document([Outbound#{<<"port">> => 1}, Inbound#{<<"local_port">> => 65535}])
    ),
    ?assertMatch(
        {ok, #{peers := [#{local_port := 0}]}, _},
        opendsc_config_schema:decode(
            schema1_document([maps:remove(<<"local_port">>, Outbound)]), schema1_context()
        )
    ),
    assert_schema1_valid(schema1_document([Outbound#{<<"port">> => 65535}])).

schema1_peer_identifier_transport_boundaries_test() ->
    Peer = schema1_peer(<<"in">>, <<"inbound">>),
    assert_schema1_valid(schema1_document([Peer#{<<"id">> => binary:copy(<<"x">>, 4096)}])),
    assert_schema1_invalid(schema1_document([Peer#{<<"id">> => binary:copy(<<"x">>, 4097)}])),
    assert_schema1_invalid(schema1_document([Peer#{<<"id">> => <<"bad", 0, "id">>}])).

schema1_peer_local_endpoint_required_and_legacy_fields_test() ->
    Inbound = schema1_peer(<<"in">>, <<"inbound">>),
    Outbound = schema1_peer(<<"out">>, <<"outbound">>),
    Base = schema1_document([Inbound]),
    assert_schema1_valid(Base),
    Invalid = [
        maps:remove(<<"schema_version">>, Base),
        Base#{<<"schema_version">> => 2},
        Base#{<<"peers">> => [maps:remove(<<"local_port">>, Inbound)]},
        Base#{<<"peers">> => [maps:remove(<<"local_address">>, Inbound)]},
        Base#{<<"peers">> => [maps:remove(<<"local_address">>, Outbound)]},
        Base#{<<"peers">> => [maps:remove(<<"port">>, Outbound)]},
        Base#{<<"peers">> => [Inbound#{<<"local_port">> => 0}]},
        Base#{<<"peers">> => [Outbound#{<<"local_port">> => 65536}]},
        Base#{<<"peers">> => [Outbound#{<<"port">> => 0}]},
        Base#{<<"peers">> => [Inbound#{<<"port">> => 3868}]},
        Base#{<<"peers">> => [Inbound#{<<"listener_id">> => <<"old">>}]},
        Base#{
            <<"peers">> => [
                (maps:without([<<"diameter_host">>, <<"diameter_realm">>], Inbound))#{
                    <<"origin_host">> => <<"in.example.net">>,
                    <<"origin_realm">> => <<"example.net">>
                }
            ]
        },
        Base#{<<"policies">> => #{}}
    ],
    lists:foreach(fun assert_schema1_invalid/1, Invalid).

schema1_endpoint_conflicts_and_address_forms_test() ->
    First = schema1_peer(<<"in">>, <<"inbound">>),
    Second = schema1_peer(<<"other">>, <<"inbound">>),
    assert_schema1_valid(schema1_document([First, Second#{<<"local_port">> => 3869}])),
    assert_schema1_valid(
        schema1_document([First, Second#{<<"transport">> => <<"sctp">>}])
    ),
    Invalid = [
        schema1_document([First, Second]),
        schema1_document([First, Second#{<<"enabled">> => false}]),
        schema1_document([First#{<<"local_address">> => <<"0.0.0.0">>}, Second]),
        schema1_document([First#{<<"local_address">> => <<"::1">>}]),
        schema1_document([First#{<<"bind_device">> => <<"bad/device">>}]),
        schema1_document([First#{<<"local_addresses">> => [<<"127.0.0.1">>]}]),
        schema1_document([
            (maps:remove(<<"local_address">>, First))#{
                <<"transport">> => <<"sctp">>,
                <<"local_addresses">> => [<<"127.0.0.1">>, <<"::1">>]
            }
        ])
    ],
    lists:foreach(fun assert_schema1_invalid/1, Invalid),
    Sctp = (maps:without([<<"address">>, <<"local_address">>], First))#{
        <<"transport">> => <<"sctp">>,
        <<"addresses">> => [<<"127.0.0.2">>, <<"127.0.0.3">>],
        <<"local_addresses">> => [<<"127.0.0.1">>, <<"127.0.0.4">>]
    },
    assert_schema1_valid(schema1_document([Sctp])),
    SctpOther = Sctp#{
        <<"id">> => <<"other">>,
        <<"diameter_host">> => <<"other.example.net">>,
        <<"local_addresses">> => [<<"127.0.0.4">>, <<"127.0.0.5">>]
    },
    assert_schema1_invalid(schema1_document([Sctp, SctpOther])),
    IPv6First = First#{<<"address">> => <<"::1">>, <<"local_address">> => <<"::">>},
    IPv6Second = Second#{<<"address">> => <<"::1">>, <<"local_address">> => <<"::1">>},
    assert_schema1_invalid(schema1_document([IPv6First, IPv6Second])).

schema1_preserves_supported_sections_test() ->
    Peer = (schema1_peer(<<"in">>, <<"inbound">>))#{
        <<"local_identity">> => <<"hss.example.net">>
    },
    Backend = #{
        <<"id">> => <<"hss">>,
        <<"module">> => <<"opendsc_app">>,
        <<"local_identity">> => <<"hss.example.net">>,
        <<"applications">> => [16777251]
    },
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
    Document = (schema1_document([Peer]))#{
        <<"routes">> => [route()],
        <<"backends">> => [Backend],
        <<"partners">> => [Partner],
        <<"roles">> => [Role],
        <<"management_users">> => maps:get(<<"management_users">>, management_document())
    },
    assert_schema1_valid(Document),
    ?assertMatch(
        {ok,
            #{
                peers := [#{local_identity := <<"hss.example.net">>}],
                routes := [_],
                backends := [#{id := <<"hss">>}],
                partners := [#{id := <<"partner-a">>}],
                roles := [#{role := proxy}],
                management_users := [#{role := administrator}]
            },
            _},
        opendsc_config_schema:decode(Document, schema1_context())
    ).

schema1_endpoint_trials(Seed, Count) ->
    Inbound = schema1_peer(<<"in">>, <<"inbound">>),
    Outbound = schema1_peer(<<"out">>, <<"outbound">>),
    Base = schema1_document([Inbound, Outbound]),
    assert_schema1_valid(Base),
    opendsc_config_test_support:with_fixture("/tmp", fun(#{diameter_file := Path}) ->
        schema1_endpoint_trials(Count, rand:seed_s(exsplus, {Seed, 17, 29}), Seed, 1, Path)
    end).

schema1_endpoint_trials(0, _, _, _, _) ->
    ok;
schema1_endpoint_trials(Count, State, Seed, Index, Path) ->
    {N, Next} = rand:uniform_s(1024, State),
    Inbound = schema1_peer(<<"in">>, <<"inbound">>),
    Outbound = schema1_peer(<<"out">>, <<"outbound">>),
    Other = schema1_peer(<<"other">>, <<"inbound">>),
    Peers =
        case N rem 8 of
            0 -> [Inbound#{<<"local_port">> => -N}, Outbound];
            1 -> [Inbound#{<<"local_port">> => 65535 + N}, Outbound];
            2 -> [Inbound, Outbound#{<<"local_port">> => -N}];
            3 -> [Inbound, Outbound#{<<"port">> => 65535 + N}];
            4 -> [Inbound#{<<"local_address">> => <<"not-an-ip">>}, Outbound];
            5 -> [Inbound#{<<"local_address">> => <<"::1">>}, Outbound];
            6 -> [Inbound#{<<"local_addresses">> => [<<"127.0.0.1">>]}, Outbound];
            7 -> [Inbound#{<<"local_address">> => <<"0.0.0.0">>}, Other]
        end,
    Document = schema1_document(Peers),
    Context = schema1_context(),
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(Document, Context#{source => runtime}),
        #{seed => Seed, trial => Index}
    ),
    ok = file:write_file(Path, json:encode(Document)),
    ?assertMatch(
        {error, _},
        opendsc_config_schema:read(Path, Context),
        #{seed => Seed, trial => Index}
    ),
    schema1_endpoint_trials(Count - 1, Next, Seed, Index + 1, Path).

schema1_peer(Id, Direction) ->
    Base = #{
        <<"id">> => Id,
        <<"diameter_host">> => <<Id/binary, ".example.net">>,
        <<"diameter_realm">> => <<"example.net">>,
        <<"direction">> => Direction,
        <<"address">> => <<"127.0.0.2">>,
        <<"local_address">> => <<"127.0.0.1">>,
        <<"local_port">> => 3868
    },
    case Direction of
        <<"inbound">> -> Base;
        <<"outbound">> -> Base#{<<"port">> => 3868}
    end.

schema1_document(Peers) ->
    #{
        <<"schema_version">> => 1,
        <<"peers">> => Peers,
        <<"routes">> => [],
        <<"partners">> => [],
        <<"roles">> => [],
        <<"backends">> => [],
        <<"management_users">> => []
    }.

schema1_context() ->
    #{primary_identity => <<"opendsc.example.net">>, source => seed}.

assert_schema1_valid(Document) ->
    Context = schema1_context(),
    ?assertMatch({ok, #{schema_version := 1}, _}, opendsc_config_schema:decode(Document, Context)),
    ?assertMatch(
        {ok, #{schema_version := 1}, _},
        opendsc_config_schema:decode(json:encode(Document), Context#{source => runtime})
    ),
    opendsc_config_test_support:with_fixture("/tmp", fun(#{diameter_file := Path}) ->
        ok = file:write_file(Path, json:encode(Document)),
        ?assertMatch({ok, #{schema_version := 1}, _}, opendsc_config_schema:read(Path, Context))
    end).

assert_schema1_invalid(Document) ->
    Context = schema1_context(),
    ?assertMatch({error, _}, opendsc_config_schema:decode(Document, Context#{source => runtime})),
    opendsc_config_test_support:with_fixture("/tmp", fun(#{diameter_file := Path}) ->
        ok = file:write_file(Path, json:encode(Document)),
        ?assertMatch({error, _}, opendsc_config_schema:read(Path, Context))
    end).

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
bootstrap(#{config_state_dir := State, diameter_file := Primary}) ->
    #{
        origin_host => <<"opendsc.example.net">>,
        origin_realm => <<"example.net">>,
        diameter_file => Primary,
        config_state_dir => State,
        capture_directory => <<"/tmp/opendsc-captures">>,
        capture_storage_quota_bytes => 1073741824
    }.

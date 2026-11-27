-module(opendsc_config_snapshot_tests).
-include_lib("eunit/include/eunit.hrl").

-export([replay/1, generate/2, generate_warm/2]).

-define(KEY, {opendsc, config}).

hot_change_publishes_one_snapshot_test() ->
    with_audited_manager(doc([]), fun() ->
        {ok, #{version := 1}} = opendsc_config:snapshot(),
        ?assertEqual(1, published_version()),
        ?assertMatch(
            {ok, #{outcome := applied, version := 2}},
            audited_apply(1, doc([<<"a.example.net">>]))
        ),
        {ok, Snapshot} = opendsc_config:snapshot(),
        ?assertEqual({ok, Snapshot}, opendsc_config:published_snapshot()),
        ?assertEqual(Snapshot, persistent_term:get(?KEY)),
        ?assertEqual(2, maps:get(version, Snapshot))
    end).

published_generation_follows_manager_and_registry_restart_test() ->
    with_audited_manager(doc([]), fun() ->
        {ok, Registry} = opendsc_registry:start_link([]),
        try
            ?assertEqual({error, not_ready}, opendsc_registry:doic_publication_status()),
            ?assertEqual(ok, opendsc_config:synchronize_doic_registry()),
            ?assertEqual({ok, 1}, opendsc_registry:doic_publication_status()),
            ?assertMatch(
                {ok, #{outcome := applied, version := 2}},
                audited_apply(1, doc([<<"a.example.net">>]))
            ),
            ?assertEqual({ok, 2}, opendsc_registry:doic_publication_status())
        after
            ok = gen_server:stop(Registry)
        end,
        {ok, Restarted} = opendsc_registry:start_link([]),
        try
            ?assertEqual({error, not_ready}, opendsc_registry:doic_publication_status()),
            ?assertEqual(ok, opendsc_config:synchronize_doic_registry()),
            ?assertEqual({ok, 2}, opendsc_registry:doic_publication_status())
        after
            ok = gen_server:stop(Restarted)
        end
    end).

manager_pauses_routing_before_publishing_new_generation_test() ->
    with_audited_manager(doc([]), fun() ->
        {ok, Registry} = opendsc_registry:start_link([]),
        Parent = self(),
        Token = get({?MODULE, audit_token}),
        Users = get({?MODULE, audit_users}),
        Candidate = (doc([<<"a.example.net">>]))#{<<"management_users">> => Users},
        Hook = fun
            ({before_doic_publication, 2}, _) ->
                Parent ! {transition_entered, self()},
                receive
                    continue -> continue
                end;
            (_, _) ->
                continue
        end,
        try
            ok = opendsc_config:synchronize_doic_registry(),
            ok = opendsc_config:test_hook(Hook),
            {Worker, Monitor} = spawn_monitor(fun() ->
                Parent !
                    {apply_result, self(), opendsc_config:command(Token, {apply, 1, Candidate})}
            end),
            try
                Manager =
                    receive
                        {transition_entered, Pid} -> Pid
                    after 1000 -> error(transition_not_entered)
                    end,
                ?assertMatch({ok, #{version := 1}}, opendsc_config:published_snapshot()),
                ?assertEqual({error, transitioning}, opendsc_registry:doic_publication_status()),
                Manager ! continue,
                receive
                    {apply_result, Worker, Result} ->
                        ?assertMatch({ok, #{outcome := applied, version := 2}}, Result)
                after 2000 -> error(publication_not_completed)
                end,
                ?assertEqual({ok, 2}, opendsc_registry:doic_publication_status())
            after
                case whereis(opendsc_config) of
                    undefined -> ok;
                    ManagerPid -> ManagerPid ! continue
                end,
                exit(Worker, kill),
                receive
                    {'DOWN', Monitor, process, Worker, _} -> ok
                end
            end
        after
            ok = opendsc_config:test_hook(undefined),
            ok = gen_server:stop(Registry)
        end
    end).

manager_publication_fences_reports_and_rechecks_routing_test() ->
    Partner = #{
        <<"id">> => <<"partner">>,
        <<"peer_ids">> => [<<"out">>],
        <<"inbound_origin_realms">> => [<<"example.net">>],
        <<"outbound_destination_realms">> => [<<"example.net">>],
        <<"applications">> => [16777251],
        <<"commands">> => [316],
        <<"on_reject">> => #{<<"action">> => <<"discard">>}
    },
    Seed = (doc([]))#{<<"partners">> => [Partner]},
    with_audited_manager(Seed, fun() ->
        {ok, Snapshot} = opendsc_config:published_snapshot(),
        [Peer] = maps:get(peers, maps:get(operational, Snapshot)),
        Revision = maps:get(<<"out">>, maps:get(peer_revisions, Snapshot)),
        {ok, Registry} = opendsc_registry:start_link([Peer]),
        Owner = spawn(fun() ->
            receive
                stop -> ok
            end
        end),
        Tcp = spawn(fun() ->
            receive
                stop -> ok
            end
        end),
        Parent = self(),
        Token = get({?MODULE, audit_token}),
        Users = get({?MODULE, audit_users}),
        Candidate = (doc([]))#{<<"management_users">> => Users},
        Hook = fun
            ({before_doic_publication, 2}, _) ->
                Parent ! {transition_entered, self()},
                receive
                    continue -> continue
                end;
            (_, _) ->
                continue
        end,
        try
            ok = opendsc_config:synchronize_doic_registry(),
            {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), Peer, Revision),
            ok = opendsc_registry:begin_owner(Owner, make_ref(), connect, Metadata),
            ok = opendsc_registry:attach(Owner, Tcp),
            ok = opendsc_registry:endpoints(
                Tcp, socket, {127, 0, 0, 1}, 40000, {127, 0, 0, 2}, 3869
            ),
            ok = opendsc_registry:admit(Owner, <<"out.example.net">>, <<"example.net">>),
            ok = opendsc_registry:peer_up(Owner),
            Context = #{
                selected => {Owner, <<"out">>},
                ingress => undefined,
                doic_capabilities => #{loss => true, peer_report => true},
                revisions => #{<<"out">> => Revision},
                fields => #{
                    destination_realm => <<"example.net">>,
                    application_id => 16777251,
                    command_code => 316
                }
            },
            Report = #{
                application_id => 16777251,
                scope => peer,
                target => <<"out.example.net">>,
                sequence => 1,
                reduction => 25,
                validity => 30,
                algorithm => loss
            },
            ?assertEqual(
                {ok, applied}, opendsc_registry:doic_apply(Owner, <<"out">>, Context, Report)
            ),
            ok = opendsc_config:test_hook(Hook),
            {Worker, Monitor} = spawn_monitor(fun() ->
                Parent !
                    {apply_result, self(), opendsc_config:command(Token, {apply, 1, Candidate})}
            end),
            try
                Manager =
                    receive
                        {transition_entered, Pid} -> Pid
                    after 1000 -> error(transition_not_entered)
                    end,
                ?assertEqual(
                    {error, transitioning},
                    opendsc_registry:doic_apply(Owner, <<"out">>, Context, Report#{sequence => 2})
                ),
                {Reporter, ReporterMonitor} = spawn_monitor(fun() ->
                    Parent !
                        {route_result, self(),
                            opendsc_registry:doic_route_conditions(Owner, <<"out">>, Context)}
                end),
                try
                    await_doic_waiter(100),
                    Manager ! continue,
                    receive
                        {apply_result, Worker, Result} ->
                            ?assertMatch({ok, #{outcome := applied, version := 2}}, Result)
                    after 2000 -> error(publication_not_completed)
                    end,
                    receive
                        {route_result, Reporter, Result2} ->
                            ?assertEqual({error, unauthorized}, Result2)
                    after 2000 -> error(route_not_released)
                    end,
                    ?assertEqual(
                        {error, unauthorized},
                        opendsc_registry:doic_apply(Owner, <<"out">>, Context, Report#{
                            sequence => 2
                        })
                    ),
                    ?assertMatch(
                        {ok, #{active := false, sequence := 1}},
                        opendsc_registry:doic_lookup(16777251, peer, <<"out.example.net">>)
                    )
                after
                    exit(Reporter, kill),
                    receive
                        {'DOWN', ReporterMonitor, process, Reporter, _} -> ok
                    end
                end
            after
                case whereis(opendsc_config) of
                    undefined -> ok;
                    ManagerPid -> ManagerPid ! continue
                end,
                exit(Worker, kill),
                receive
                    {'DOWN', Monitor, process, Worker, _} -> ok
                end
            end
        after
            ok = opendsc_config:test_hook(undefined),
            exit(Owner, kill),
            exit(Tcp, kill),
            ok = gen_server:stop(Registry)
        end
    end).

await_doic_waiter(0) ->
    error(report_not_queued);
await_doic_waiter(Attempts) ->
    case sys:get_state(opendsc_registry) of
        #{doic_waiters := [_ | _]} ->
            ok;
        _ ->
            timer:sleep(10),
            await_doic_waiter(Attempts - 1)
    end.

audited_route_change_keeps_captured_snapshot_test() ->
    Token = base64:encode(crypto:strong_rand_bytes(32), #{mode => urlsafe, padding => false}),
    Digest = binary:encode_hex(crypto:hash(sha256, Token), lowercase),
    User = #{
        <<"user_id">> => <<"admin">>,
        <<"role">> => <<"administrator">>,
        <<"enabled">> => true,
        <<"tokens">> => [
            #{<<"token_id">> => <<"seed">>, <<"token_digest">> => Digest, <<"created_at">> => 1}
        ]
    },
    Seed = (doc([<<"old.example.net">>]))#{<<"management_users">> => [User]},
    Candidate = Seed#{
        <<"routes">> => [#{<<"realm">> => <<"new.example.net">>, <<"peer_id">> => <<"out">>}]
    },
    with_manager(Seed, fun() ->
        {ok, AuditSup} = opendsc_audit_sup:start_link(),
        try
            {ok, _} = supervisor:start_child(AuditSup, #{
                id => audit,
                start =>
                    {opendsc_audit, start_link, [
                        #{
                            write => fun(_, _, _) -> ok end,
                            recover => fun(_) -> {ok, []} end,
                            sequence => opendsc_audit:sequence_test()
                        }
                    ]},
                restart => temporary,
                type => worker,
                modules => [opendsc_audit]
            }),
            {ok, Captured} = opendsc_config:snapshot(),
            ?assertMatch({ok, [_ | _]}, snapshot_candidates(Captured, <<"old.example.net">>)),
            ?assertMatch({error, _, _}, snapshot_candidates(Captured, <<"new.example.net">>)),
            ?assertMatch(
                {ok, #{outcome := applied, version := 2}},
                opendsc_config:command(Token, {apply, 1, Candidate})
            ),
            {ok, Current} = opendsc_config:snapshot(),
            ?assertMatch({error, _, _}, snapshot_candidates(Current, <<"old.example.net">>)),
            ?assertMatch({ok, [_ | _]}, snapshot_candidates(Current, <<"new.example.net">>)),
            ?assertMatch({ok, [_ | _]}, snapshot_candidates(Captured, <<"old.example.net">>)),
            ?assertMatch({error, _, _}, snapshot_candidates(Captured, <<"new.example.net">>)),
            ?assertEqual(maps:get(peer_revisions, Captured), maps:get(peer_revisions, Current)),
            Invalid = Candidate#{
                <<"routes">> => [
                    #{<<"realm">> => <<"invalid.example.net">>, <<"peer_id">> => <<"missing">>}
                ]
            },
            ?assertMatch(
                {error, #{outcome := rejected}},
                command_result(opendsc_config:command(Token, {apply, 2, Invalid}))
            ),
            ?assertEqual({ok, Current}, opendsc_config:snapshot()),
            ?assertEqual(Current, persistent_term:get(?KEY))
        after
            ok = gen_server:stop(AuditSup)
        end
    end).

snapshot_candidates(Snapshot, Realm) ->
    opendsc_routing:candidates(
        #{realm => Realm, host => undefined, records => []},
        16777251,
        maps:get(routing, Snapshot),
        <<"opendsc.example.net">>
    ).

rejected_change_never_publishes_candidate_test() ->
    with_audited_manager(doc([]), fun() ->
        {ok, Before} = opendsc_config:snapshot(),
        Invalid = (doc([<<"a.example.net">>]))#{
            <<"routes">> => [#{<<"realm">> => <<"x">>, <<"peer_id">> => <<"missing">>}]
        },
        ?assertMatch({error, #{outcome := rejected}}, audited_apply(1, Invalid)),
        ?assertEqual(
            {error, {version_conflict, 1}}, audited_apply(7, doc([<<"b.example.net">>]))
        ),
        ?assertEqual(Before, persistent_term:get(?KEY)),
        ?assertEqual({ok, Before}, opendsc_config:snapshot())
    end).

concurrent_readers_see_consistent_versions_test() ->
    with_audited_manager(doc([]), fun() ->
        Parent = self(),
        Readers = [
            spawn_link(fun() -> reader(Parent, 200, []) end)
         || _ <- lists:seq(1, 4)
        ],
        Trace = generate(1, 12),
        Expected = replay(Trace),
        Observed = lists:append([
            receive
                {reader_done, R, Seen} -> Seen
            after 10000 -> error(reader_timeout)
            end
         || R <- Readers
        ]),
        %% Every observed (version, routing) pair must match what the manager
        %% reported for that version: no torn or failed-candidate snapshots.
        lists:foreach(
            fun({Version, Routing}) ->
                case maps:find(Version, Expected) of
                    {ok, Routing} -> ok;
                    error -> error({unknown_published_version, Version});
                    {ok, Other} -> ?assertEqual(Other, Routing)
                end
            end,
            Observed
        )
    end).

captured_reference_survives_later_commits_test() ->
    with_audited_manager(doc([]), fun() ->
        Captured = persistent_term:get(?KEY),
        {ok, _} = audited_apply(1, doc([<<"c.example.net">>])),
        ?assertEqual(1, maps:get(version, Captured)),
        ?assertEqual(2, published_version()),
        ?assertNotEqual(maps:get(routing, Captured), maps:get(routing, persistent_term:get(?KEY)))
    end).

legacy_manager_upgrade_retains_published_peers_and_rollback_test() ->
    with_audited_manager(doc([]), fun() ->
        {ok, Original} = opendsc_config:snapshot(),
        {ok, #{version := 2}} = audited_apply(1, doc([<<"c.example.net">>])),
        {ok, Before} = opendsc_config:snapshot(),
        _ = sys:replace_state(opendsc_config, fun(State) -> maps:remove(state_version, State) end),
        ok = sys:suspend(opendsc_config),
        try
            ok = sys:change_code(opendsc_config, opendsc_config, legacy, [])
        after
            ok = sys:resume(opendsc_config)
        end,
        ?assertEqual({ok, Before}, opendsc_config:snapshot()),
        ?assertEqual(maps:get(peer_revisions, Original), maps:get(peer_revisions, Before)),
        ?assertMatch({ok, #{version := 3, rollback_source := 1}}, audited_rollback(2, 1)),
        {ok, Restored} = opendsc_config:snapshot(),
        ?assertEqual(
            maps:get(peers, maps:get(operational, Original)),
            maps:get(peers, maps:get(operational, Restored))
        )
    end).

peer_revisions_are_stable_for_unchanged_definitions_test() ->
    {ok, Operational, _} = opendsc_config_schema:decode(doc([]), #{
        primary_identity => <<"opendsc.example.net">>
    }),
    Bootstrap = default_bootstrap(),
    {ok, First} = opendsc_config:prepare_snapshot(1, Operational, Bootstrap, undefined),
    {ok, Same} = opendsc_config:prepare_snapshot(2, Operational, Bootstrap, First),
    Peer = hd(maps:get(peers, Operational)),
    ChangedOperational = Operational#{peers => [Peer#{port => 3870}]},
    {ok, Changed} = opendsc_config:prepare_snapshot(3, ChangedOperational, Bootstrap, Same),
    LocalChangedOperational = Operational#{peers => [Peer#{local_port => 3871}]},
    {ok, LocalChanged} = opendsc_config:prepare_snapshot(
        4, LocalChangedOperational, Bootstrap, Same
    ),
    ?assertEqual(
        maps:get(<<"out">>, maps:get(peer_revisions, First)),
        maps:get(<<"out">>, maps:get(peer_revisions, Same))
    ),
    ?assertNotEqual(
        maps:get(<<"out">>, maps:get(peer_revisions, Same)),
        maps:get(<<"out">>, maps:get(peer_revisions, Changed))
    ),
    ?assertNotEqual(
        maps:get(<<"out">>, maps:get(peer_revisions, Same)),
        maps:get(<<"out">>, maps:get(peer_revisions, LocalChanged))
    ),
    ?assertEqual(
        maps:get(peers, maps:get(operational, First)),
        maps:get(peers, maps:get(operational, Same))
    ).

peer_endpoint_replacement_keeps_old_request_snapshot_test() ->
    {ok, Operational, _} = opendsc_config_schema:decode(doc([<<"old.example.net">>]), #{
        primary_identity => <<"opendsc.example.net">>
    }),
    Bootstrap = default_bootstrap(),
    {ok, Captured} = opendsc_config:prepare_snapshot(1, Operational, Bootstrap, undefined),
    [Peer] = maps:get(peers, Operational),
    [OldRoute] = maps:get(routes, Operational),
    Replacement = Operational#{
        peers => [Peer#{local_address => <<"127.0.0.3">>, local_port => 3871}],
        routes => [OldRoute#{realm => <<"new.example.net">>}]
    },
    {ok, Current} = opendsc_config:prepare_snapshot(2, Replacement, Bootstrap, Captured),
    CapturedRevision = maps:get(<<"out">>, maps:get(peer_revisions, Captured)),
    CurrentRevision = maps:get(<<"out">>, maps:get(peer_revisions, Current)),
    ?assertNotEqual(CapturedRevision, CurrentRevision),
    ?assertMatch({ok, [_ | _]}, snapshot_candidates(Captured, <<"old.example.net">>)),
    ?assertMatch({error, _, _}, snapshot_candidates(Captured, <<"new.example.net">>)),
    ?assertMatch({error, _, _}, snapshot_candidates(Current, <<"old.example.net">>)),
    ?assertMatch({ok, [_ | _]}, snapshot_candidates(Current, <<"new.example.net">>)),
    ?assertEqual(CapturedRevision, maps:get(<<"out">>, maps:get(peer_revisions, Captured))),
    ?assertEqual(CurrentRevision, maps:get(<<"out">>, maps:get(peer_revisions, Current))).

cx_transit_change_retires_peer_revision_test() ->
    {ok, Operational, _} = opendsc_config_schema:decode(doc([]), #{
        primary_identity => <<"opendsc.example.net">>
    }),
    Bootstrap = default_bootstrap(),
    {ok, First} = opendsc_config:prepare_snapshot(1, Operational, Bootstrap, undefined),
    Peer = hd(maps:get(peers, Operational)),
    Designated = Operational#{peers => [Peer#{cx_transit => true}]},
    {ok, Second} = opendsc_config:prepare_snapshot(2, Designated, Bootstrap, First),
    {ok, Third} = opendsc_config:prepare_snapshot(3, Operational, Bootstrap, Second),
    Revision = fun(Snapshot) -> maps:get(<<"out">>, maps:get(peer_revisions, Snapshot)) end,
    ?assertNotEqual(Revision(First), Revision(Second)),
    ?assertNotEqual(Revision(Second), Revision(Third)).

generic_transit_change_retires_peer_revision_test() ->
    {ok, Operational, _} = opendsc_config_schema:decode(doc([]), #{
        primary_identity => <<"opendsc.example.net">>
    }),
    Bootstrap = default_bootstrap(),
    {ok, First} = opendsc_config:prepare_snapshot(1, Operational, Bootstrap, undefined),
    Peer = hd(maps:get(peers, Operational)),
    Designated = Operational#{peers => [Peer#{transit_agent => true}]},
    {ok, Second} = opendsc_config:prepare_snapshot(2, Designated, Bootstrap, First),
    {ok, Third} = opendsc_config:prepare_snapshot(3, Operational, Bootstrap, Second),
    Revision = fun(Snapshot) -> maps:get(<<"out">>, maps:get(peer_revisions, Snapshot)) end,
    ?assertNotEqual(Revision(First), Revision(Second)),
    ?assertNotEqual(Revision(Second), Revision(Third)).

native_export_presents_names_without_rewriting_history_test() ->
    ApplicationModules = #{
        16777251 => #{alias => s6a, dictionary => opendsc_s6a_r19}
    },
    with_manager(
        named_export_document(),
        #{application_modules => ApplicationModules},
        fun(_Bootstrap, Store, _Fixture) ->
            VersionPath = filename:join(maps:get(versions_dir, Store), "1.json"),
            {ok, StoredBefore} = file:read_file(VersionPath),
            {ok, HistoryBefore} = opendsc_config:history(),
            {ok, Export} = opendsc_config:export(1),
            Presented = json:decode(Export),
            [Partner] = maps:get(<<"partners">>, Presented),
            ?assertEqual([<<"s6a">>, 4294967294], maps:get(<<"applications">>, Partner)),
            ?assertEqual(
                [
                    #{
                        <<"application_id">> => <<"s6a">>,
                        <<"command_code">> => <<"ULR">>
                    },
                    321,
                    #{
                        <<"application_id">> => <<"s6a">>,
                        <<"command_code">> => 16777215
                    }
                ],
                maps:get(<<"commands">>, Partner)
            ),
            [Role] = maps:get(<<"roles">>, Presented),
            ?assertEqual(<<"s6a">>, maps:get(<<"application_id">>, Role)),
            {ok, Decoded, _} = opendsc_config_schema:decode(Presented, #{
                application_modules => ApplicationModules,
                primary_identity => <<"opendsc.example.net">>
            }),
            {ok, Snapshot} = opendsc_config:snapshot(),
            ?assertEqual(maps:get(operational, Snapshot), Decoded),
            {ok, StoredAfter} = file:read_file(VersionPath),
            {ok, HistoryAfter} = opendsc_config:history(),
            ?assertEqual(StoredBefore, StoredAfter),
            ?assertEqual(HistoryBefore, HistoryAfter)
        end
    ).

native_export_keeps_colliding_alias_numeric_test() ->
    ApplicationModules = #{
        16777251 => #{alias => base, dictionary => opendsc_s6a_r19}
    },
    with_manager(
        named_export_document(),
        #{application_modules => ApplicationModules},
        fun(_Bootstrap, _Store, _Fixture) ->
            {ok, Export} = opendsc_config:export(1),
            Presented = json:decode(Export),
            [Partner] = maps:get(<<"partners">>, Presented),
            ?assertEqual([16777251, 4294967294], maps:get(<<"applications">>, Partner)),
            [Scoped | _] = maps:get(<<"commands">>, Partner),
            ?assertEqual(16777251, maps:get(<<"application_id">>, Scoped)),
            ?assertEqual(<<"ULR">>, maps:get(<<"command_code">>, Scoped))
        end
    ).

cx_transit_invalid_update_is_atomic_test() ->
    with_audited_manager(doc([]), fun() ->
        {ok, Before} = opendsc_config:snapshot(),
        [Peer] = maps:get(<<"peers">>, doc([])),
        Invalid = (doc([]))#{<<"peers">> := [Peer#{<<"cx_transit">> => <<"true">>}]},
        ?assertMatch({error, #{outcome := rejected}}, audited_apply(1, Invalid)),
        ?assertEqual(Before, persistent_term:get(?KEY)),
        ?assertEqual({ok, Before}, opendsc_config:snapshot())
    end).

policy_compilation_publishes_with_the_matching_generation_test() ->
    with_audited_manager(doc([]), fun() ->
        RemovalRule = #{
            <<"application_id">> => 16777251,
            <<"command_code">> => 316,
            <<"max_depth">> => 1,
            <<"path">> => [#{<<"vendor_id">> => 0, <<"code">> => 301}]
        },
        Partner = #{
            <<"id">> => <<"partner-a">>,
            <<"peer_ids">> => [<<"out">>],
            <<"inbound_origin_realms">> => [<<"origin.example">>],
            <<"outbound_destination_realms">> => [<<"home.example.net">>],
            <<"applications">> => [16777251],
            <<"commands">> => [316],
            <<"on_reject">> => #{<<"action">> => <<"discard">>},
            <<"origin_node_types">> => [
                #{<<"origin_host">> => <<"Node.Origin.Example">>, <<"node_type">> => <<"sgsn">>}
            ],
            <<"remove_avps">> => [RemovalRule]
        },
        Candidate = (doc([]))#{
            <<"partners">> => [Partner],
            <<"roles">> => [
                #{
                    <<"realm">> => <<"home.example.net">>,
                    <<"application_id">> => 16777251,
                    <<"role">> => <<"proxy">>
                }
            ]
        },
        ?assertMatch({ok, #{outcome := applied, version := 2}}, audited_apply(1, Candidate)),
        {ok, Snapshot} = opendsc_config:snapshot(),
        ?assertEqual(
            #{{<<"home.example.net">>, 16777251} => proxy},
            maps:get(roles, Snapshot)
        ),
        Policies = maps:get(partner_policies, Snapshot),
        ?assertEqual(
            #{<<"node.origin.example">> => sgsn},
            maps:get(origin_node_types, maps:get(<<"out">>, Policies))
        ),
        ?assertEqual(
            allow,
            opendsc_screening:check(
                outbound,
                <<"HOME.EXAMPLE.NET">>,
                16777251,
                316,
                maps:get(<<"out">>, Policies)
            )
        ),
        ?assertMatch(
            [
                #{
                    application_id := 16777251,
                    command_code := 316,
                    path := [#{vendor_id := 0, code := 301}]
                }
            ],
            maps:get(remove_avps, maps:get(<<"out">>, Policies))
        ),
        ?assertEqual(Snapshot, persistent_term:get(?KEY)),
        Invalid = Candidate#{
            <<"partners">> => [
                Partner#{
                    <<"remove_avps">> => [
                        RemovalRule#{<<"path">> => [#{<<"vendor_id">> => 0, <<"code">> => 263}]}
                    ]
                }
            ]
        },
        ?assertMatch(
            {error, #{outcome := rejected}},
            audited_apply(2, Invalid)
        ),
        DuplicateOrigin = #{
            <<"origin_host">> => <<"node.origin.example">>, <<"node_type">> => <<"mme">>
        },
        InvalidMapping = Candidate#{
            <<"partners">> => [
                Partner#{
                    <<"origin_node_types">> =>
                        maps:get(<<"origin_node_types">>, Partner) ++ [DuplicateOrigin]
                }
            ]
        },
        ?assertMatch({error, #{outcome := rejected}}, audited_apply(2, InvalidMapping)),
        ?assertEqual({error, {version_conflict, 2}}, audited_apply(1, Candidate)),
        ?assertEqual(Snapshot, persistent_term:get(?KEY)),
        ?assertMatch(
            {ok, #{version := 3, rollback_source := 1}},
            audited_rollback(2, 1)
        ),
        {ok, RolledBack} = opendsc_config:snapshot(),
        ?assertEqual(3, maps:get(version, RolledBack)),
        ?assertEqual(#{}, maps:get(roles, RolledBack)),
        ?assertEqual(#{}, maps:get(partner_policies, RolledBack))
    end).

replay_trace_matches_versions_test() ->
    with_audited_manager(doc([]), fun() ->
        Trace = [{apply, [<<"a.example.net">>]}, invalid, {apply, [<<"b.example.net">>]}, stale],
        Result = replay(Trace),
        ?assertEqual([1, 2, 3], lists:sort(maps:keys(Result))),
        ?assertEqual(3, published_version())
    end).

topology_defaults_follow_captured_generation_test() ->
    {ok, Operational, _} = opendsc_config_schema:decode(topology_doc(), #{
        primary_identity => <<"opendsc.example.net">>
    }),
    {ok, Captured} = opendsc_config:prepare_snapshot(
        1, Operational, default_bootstrap(), undefined
    ),
    [Route] = maps:get(routes, Operational),
    Asymmetric = Operational#{routes => [Route#{realm => <<"other.example.net">>}]},
    {ok, Current} = opendsc_config:prepare_snapshot(
        2, Asymmetric, default_bootstrap(), Captured
    ),
    ?assertEqual(allow, topology_decision(Captured)),
    ?assertMatch({deny, missing_policy, _}, topology_decision(Current)),
    ?assertEqual(allow, topology_decision(Captured)),
    ?assertEqual(maps:get(peer_revisions, Captured), maps:get(peer_revisions, Current)).

topology_default_apply_rollback_and_persistence_test() ->
    with_audited_manager(topology_doc(), fun() ->
        {ok, Captured} = opendsc_config:snapshot(),
        ?assertEqual(allow, topology_decision(Captured)),
        Candidate = (topology_doc())#{
            <<"routes">> => [#{<<"realm">> => <<"other.example.net">>, <<"peer_id">> => <<"out">>}]
        },
        ?assertMatch({ok, #{version := 2}}, audited_apply(1, Candidate)),
        {ok, Current} = opendsc_config:snapshot(),
        ?assertMatch({deny, missing_policy, _}, topology_decision(Current)),
        ?assertEqual(allow, topology_decision(Captured)),
        ?assertMatch({ok, #{version := 3, rollback_source := 1}}, audited_rollback(2, 1)),
        {ok, Restored} = opendsc_config:snapshot(),
        ?assertEqual(allow, topology_decision(Restored)),
        {ok, Bytes} = opendsc_config:export(3),
        {ok, Recovered, _} = opendsc_config_schema:decode(Bytes, #{
            primary_identity => <<"opendsc.example.net">>, source => stored
        }),
        {ok, Snapshot} = opendsc_config:prepare_snapshot(
            4, Recovered, default_bootstrap(), undefined
        ),
        ?assertEqual(allow, topology_decision(Snapshot))
    end).

explicit_screening_mode_survives_export_and_rollback_test() ->
    with_audited_manager(topology_doc(), fun() ->
        Partner = #{
            <<"id">> => <<"restricted">>,
            <<"peer_ids">> => [<<"out">>],
            <<"inbound_origin_realms">> => [<<"example.net">>],
            <<"outbound_destination_realms">> => [<<"example.net">>],
            <<"applications">> => [],
            <<"commands">> => [],
            <<"screening_mode">> => <<"enforce">>,
            <<"on_reject">> => #{<<"action">> => <<"answer">>, <<"result_code">> => 5003}
        },
        Candidate = (topology_doc())#{<<"partners">> => [Partner]},
        ?assertMatch({ok, #{version := 2}}, audited_apply(1, Candidate)),
        {ok, Enforced} = opendsc_config:snapshot(),
        ?assertMatch({deny, application, _}, topology_decision(Enforced)),
        {ok, Bytes} = opendsc_config:export(2),
        ?assertEqual(
            <<"enforce">>,
            maps:get(<<"screening_mode">>, hd(maps:get(<<"partners">>, json:decode(Bytes))))
        ),
        Invalid = Candidate#{
            <<"partners">> => [Partner#{<<"screening_mode">> => <<"unsupported">>}]
        },
        ?assertMatch({error, #{outcome := rejected}}, audited_apply(2, Invalid)),
        ?assertEqual({ok, Enforced}, opendsc_config:snapshot()),
        ?assertMatch({ok, #{version := 3}}, audited_rollback(2, 1)),
        {ok, Restored} = opendsc_config:snapshot(),
        ?assertEqual(allow, topology_decision(Restored)),
        ?assertMatch({ok, #{version := 4}}, audited_rollback(3, 2)),
        {ok, Reenforced} = opendsc_config:snapshot(),
        ?assertMatch({deny, application, _}, topology_decision(Reenforced))
    end).

topology_default_recovers_from_last_known_good_test() ->
    with_manager(topology_doc(), fun(Bootstrap, _Store, Fixture) ->
        {ok, Captured} = opendsc_config:snapshot(),
        ?assertEqual(allow, topology_decision(Captured)),
        ok = gen_server:stop(opendsc_config),
        ok = file:write_file(maps:get(diameter_file, Fixture), <<"invalid JSON">>),
        {ok, Store} = opendsc_config_store:prepare(#{
            diameter_file => maps:get(diameter_file, Fixture),
            config_state_dir => maps:get(config_state_dir, Fixture),
            release_root => filename:join(maps:get(directory, Fixture), "release")
        }),
        {ok, _} = opendsc_config:start_link(#{bootstrap => Bootstrap, store => Store}),
        ok = opendsc_config:commit_boot(),
        {ok, _} = opendsc_config:confirm_start(),
        ?assertMatch({ok, #{source := last_known_good}}, opendsc_config:status()),
        {ok, Recovered} = opendsc_config:snapshot(),
        ?assertEqual(allow, topology_decision(Recovered)),
        ?assertNotEqual(maps:get(peer_revisions, Captured), maps:get(peer_revisions, Recovered))
    end).

named_scope_export_preserves_storage_and_rollback_test() ->
    with_audited_manager(topology_doc(), fun() ->
        Partner = #{
            <<"id">> => <<"named">>,
            <<"peer_ids">> => [<<"out">>],
            <<"inbound_origin_realms">> => [<<"example.net">>],
            <<"outbound_destination_realms">> => [<<"example.net">>],
            <<"applications">> => [<<"s6a">>, <<"s13">>],
            <<"commands">> => [<<"AIR">>, 316],
            <<"screening_mode">> => <<"enforce">>,
            <<"on_reject">> => #{<<"action">> => <<"answer">>, <<"result_code">> => 5003}
        },
        Candidate = (topology_doc())#{<<"partners">> => [Partner]},
        ?assertMatch({ok, #{version := 2}}, audited_apply(1, Candidate)),
        {ok, Snapshot} = opendsc_config:snapshot(),
        ?assertEqual(allow, topology_decision(Snapshot)),
        [StoredPartner] = maps:get(partners, maps:get(operational, Snapshot)),
        ?assertEqual([16777251, 16777252], maps:get(applications, StoredPartner)),
        ?assertEqual(
            [#{application_id => 16777251, command_code => 318}, 316],
            maps:get(commands, StoredPartner)
        ),
        {ok, Bytes} = opendsc_config:export(2),
        [Presented] = maps:get(<<"partners">>, json:decode(Bytes)),
        ?assertEqual([<<"s6a">>, <<"s13">>], maps:get(<<"applications">>, Presented)),
        ?assertEqual(
            [#{<<"application_id">> => <<"s6a">>, <<"command_code">> => <<"AIR">>}, 316],
            maps:get(<<"commands">>, Presented)
        ),
        {ok, Recovered, _} = opendsc_config_schema:decode(Bytes, #{
            primary_identity => <<"opendsc.example.net">>, source => stored
        }),
        ?assertEqual(StoredPartner, hd(maps:get(partners, Recovered))),
        ?assertMatch({ok, #{version := 3}}, audited_rollback(2, 1)),
        ?assertMatch({ok, #{version := 4}}, audited_rollback(3, 2)),
        {ok, Restored} = opendsc_config:snapshot(),
        ?assertEqual(StoredPartner, hd(maps:get(partners, maps:get(operational, Restored))))
    end).

peer_validation_mode_changes_snapshot_and_warm_plan_test() ->
    with_manager(doc([]), fun(Bootstrap, _Store, _Fixture) ->
        [Peer] = maps:get(<<"peers">>, doc([])),
        Candidate = (doc([]))#{
            <<"peers">> => [Peer#{<<"validation_mode">> => <<"non_strict">>}]
        },
        {ok, Previous} = opendsc_config:snapshot(),
        {ok, Operational, _} = opendsc_config_schema:decode(Candidate, #{
            primary_identity => <<"opendsc.example.net">>, source => peer_file
        }),
        {ok, Next} = opendsc_config:prepare_snapshot(2, Operational, Bootstrap, Previous),
        [NextPeer] = maps:get(peers, maps:get(operational, Next)),
        ?assertEqual(non_strict, maps:get(validation_mode, NextPeer)),
        ?assertNotEqual(maps:get(peer_revisions, Previous), maps:get(peer_revisions, Next)),
        ?assertMatch(
            [{remove, <<"out">>, _, _}, {add, _, _}],
            opendsc_config:test_warm_plan(Previous, Next, Bootstrap)
        )
    end).

topology_decision(Snapshot) ->
    opendsc_screening:check(
        outbound,
        <<"example.net">>,
        16777251,
        318,
        maps:get(<<"out">>, maps:get(partner_policies, Snapshot), undefined)
    ).

topology_doc() ->
    [Peer] = maps:get(<<"peers">>, doc([])),
    Inbound = (maps:remove(<<"port">>, Peer))#{
        <<"direction">> => <<"inbound">>, <<"local_port">> => 3869
    },
    (doc([<<"example.net">>]))#{<<"peers">> => [Inbound]}.

%% Bounded deterministic trace generator; US2 warm traces extend the step kinds.
-spec generate(integer(), pos_integer()) -> [term()].
generate(Seed, Count) when Count > 0, Count =< 64 ->
    rand:seed(exsss, {Seed, Seed, Seed}),
    [
        case rand:uniform(4) of
            1 -> invalid;
            2 -> stale;
            _ -> {apply, [realm(rand:uniform(5))]}
        end
     || _ <- lists:seq(1, Count)
    ].

-spec generate_warm(integer(), pos_integer()) -> [{atom(), pos_integer()}].
generate_warm(Seed, Count) when Count >= 4, Count =< 1000 ->
    Kinds = {hot, invalid, compensated, same_id},
    Random = rand:seed_s(exsss, {Seed, Seed + 1, Seed + 2}),
    {Generated, _} = lists:mapfoldl(
        fun(Index, State) ->
            {Choice, Next} = rand:uniform_s(4, State),
            Kind =
                case Index =< 4 of
                    true -> element(Index, Kinds);
                    false -> element(Choice, Kinds)
                end,
            {{Kind, Index}, Next}
        end,
        Random,
        lists:seq(1, Count)
    ),
    Generated.

%% Apply each step against the live manager; return #{Version => Routing}.
-spec replay([term()]) -> #{pos_integer() => term()}.
replay(Trace) ->
    {ok, Initial} = opendsc_config:snapshot(),
    Start = #{maps:get(version, Initial) => maps:get(routing, Initial)},
    lists:foldl(fun step/2, Start, Trace).

step({apply, Realms}, Acc) ->
    {ok, #{version := V}} = opendsc_config:snapshot(),
    case audited_apply(V, doc(Realms)) of
        {ok, #{version := New}} ->
            {ok, #{routing := Routing, version := New}} = opendsc_config:snapshot(),
            ?assertEqual(New, published_version()),
            Acc#{New => Routing};
        Other ->
            error({unexpected_apply, Other})
    end;
step(invalid, Acc) ->
    {ok, #{version := V} = Before} = opendsc_config:snapshot(),
    Bad = (doc([<<"z.example.net">>]))#{
        <<"routes">> => [#{<<"realm">> => <<"z">>, <<"peer_id">> => <<"missing">>}]
    },
    ?assertMatch({error, #{outcome := rejected}}, audited_apply(V, Bad)),
    ?assertEqual(Before, persistent_term:get(?KEY)),
    Acc;
step(stale, Acc) ->
    {ok, #{version := V} = Before} = opendsc_config:snapshot(),
    ?assertEqual(
        {error, {version_conflict, V}}, audited_apply(V + 100, doc([<<"s.example.net">>]))
    ),
    ?assertEqual(Before, persistent_term:get(?KEY)),
    Acc.

reader(Parent, 0, Seen) ->
    Parent ! {reader_done, self(), Seen};
reader(Parent, N, Seen) ->
    #{version := V, routing := Routing} = persistent_term:get(?KEY),
    timer:sleep(1),
    reader(Parent, N - 1, [{V, Routing} | Seen]).

realm(N) -> <<"r", (integer_to_binary(N))/binary, ".example.net">>.

published_version() -> maps:get(version, persistent_term:get(?KEY)).

doc(Realms) ->
    #{
        <<"schema_version">> => 1,
        <<"peers">> => [
            #{
                <<"id">> => <<"out">>,
                <<"diameter_host">> => <<"out.example.net">>,
                <<"diameter_realm">> => <<"example.net">>,
                <<"direction">> => <<"outbound">>,
                <<"address">> => <<"127.0.0.2">>,
                <<"local_address">> => <<"127.0.0.1">>,
                <<"local_port">> => 0,
                <<"port">> => 3869
            }
        ],
        <<"routes">> => [#{<<"realm">> => R, <<"peer_id">> => <<"out">>} || R <- Realms]
    }.

named_export_document() ->
    (doc([]))#{
        <<"partners">> => [
            #{
                <<"id">> => <<"named">>,
                <<"peer_ids">> => [],
                <<"inbound_origin_realms">> => [<<"partner.example">>],
                <<"outbound_destination_realms">> => [<<"home.example">>],
                <<"applications">> => [16777251, 4294967294],
                <<"commands">> => [
                    #{<<"application_id">> => 16777251, <<"command_code">> => 316},
                    321,
                    #{<<"application_id">> => 16777251, <<"command_code">> => 16777215}
                ],
                <<"screening_mode">> => <<"enforce">>,
                <<"on_reject">> => #{<<"action">> => <<"answer">>, <<"result_code">> => 5003}
            }
        ],
        <<"roles">> => [
            #{
                <<"realm">> => <<"home.example">>,
                <<"application_id">> => 16777251,
                <<"role">> => <<"proxy">>
            }
        ]
    }.

audited_apply(ExpectedVersion, Document) ->
    Token = get({?MODULE, audit_token}),
    Users = get({?MODULE, audit_users}),
    command_result(
        opendsc_config:command(
            Token,
            {apply, ExpectedVersion, Document#{<<"management_users">> => Users}}
        )
    ).

audited_rollback(ExpectedVersion, TargetVersion) ->
    command_result(
        opendsc_config:command(
            get({?MODULE, audit_token}),
            {rollback, ExpectedVersion, TargetVersion}
        )
    ).

command_result({error, #{reason := Reason, operation_id := Id}}) when is_binary(Id) ->
    {error, Reason};
command_result(Result) ->
    Result.

default_bootstrap() ->
    #{
        application_modules => #{
            16777251 => #{alias => s6a, dictionary => opendsc_s6a_r19}
        },
        tc_ms => 30000,
        tw_ms => 30000,
        capx_timeout_ms => 5000,
        dpa_timeout_ms => 2000
    }.

with_audited_manager(Document, Fun) ->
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
    with_manager(Document#{<<"management_users">> => Users}, fun() ->
        {ok, Audit} = opendsc_audit:start_link(#{
            write => fun(_, _, _) -> ok end,
            recover => fun(_) -> {ok, []} end,
            sequence => opendsc_audit:sequence_test()
        }),
        put({?MODULE, audit_token}, Token),
        put({?MODULE, audit_users}, Users),
        try
            Fun()
        after
            erase({?MODULE, audit_token}),
            erase({?MODULE, audit_users}),
            ok = gen_server:stop(Audit)
        end
    end).

with_manager(Seed, Fun) when is_function(Fun, 0) ->
    with_manager(Seed, #{}, fun(_, _, _) -> Fun() end);
with_manager(Seed, Fun) when is_function(Fun, 3) ->
    with_manager(Seed, #{}, Fun).
with_manager(Seed, BootstrapOverrides, Fun) when
    is_map(BootstrapOverrides), is_function(Fun, 3)
->
    opendsc_config_test_support:with_alarm_stub(fun() ->
        opendsc_config_test_support:with_fixture("/tmp", fun(#{directory := Directory} = Fixture) ->
            Primary = maps:get(diameter_file, Fixture),
            StateDir = maps:get(config_state_dir, Fixture),
            ReleaseRoot = filename:join(Directory, "release"),
            ok = file:make_dir(ReleaseRoot),
            ok = opendsc_config_test_support:write_document(Fixture, Seed),
            BootstrapInput = maps:merge(
                #{
                    origin_host => <<"opendsc.example.net">>,
                    origin_realm => <<"example.net">>,
                    diameter_file => Primary,
                    config_state_dir => StateDir,
                    capture_directory => filename:join(Directory, "capture"),
                    capture_storage_quota_bytes => 1048576
                },
                BootstrapOverrides
            ),
            {ok, Bootstrap} = opendsc_config:bootstrap(BootstrapInput),
            {ok, Store} = opendsc_config_store:prepare(#{
                diameter_file => Primary,
                config_state_dir => StateDir,
                release_root => ReleaseRoot
            }),
            {ok, _} = opendsc_config:start_link(#{bootstrap => Bootstrap, store => Store}),
            try
                ok = opendsc_config:commit_boot(),
                {ok, _} = opendsc_config:confirm_start(),
                Fun(Bootstrap, Store, Fixture)
            after
                ok = gen_server:stop(opendsc_config)
            end
        end)
    end).

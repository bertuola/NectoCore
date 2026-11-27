-module(opendsc_registry_tests).
-include_lib("eunit/include/eunit.hrl").

peer_local_generation_claims_and_admission_test() ->
    Peer = (maps:remove(listener_id, configuration_peer(<<"in">>, <<"unused">>)))#{
        local_port => 3868
    },
    Other = Peer#{id => <<"other">>, origin_host => <<"other.example.net">>},
    with_registry([Peer, Other], fun(Owner, Tcp, Wrong) ->
        {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), Peer, 1),
        ?assertEqual(
            {error, listener_in_use},
            opendsc_registry:stage_peer(make_ref(), Other, 2)
        ),
        Wildcard = Other#{local_address => {0, 0, 0, 0}, local_addresses => [{0, 0, 0, 0}]},
        ?assertEqual(
            {error, listener_in_use},
            opendsc_registry:stage_peer(make_ref(), Wildcard, 2)
        ),
        {ok, _} = opendsc_registry:stage_peer(make_ref(), Other#{local_port => 3869}, 2),
        Ref = make_ref(),
        configuration_associate(Wrong, Wrong, Ref, Metadata, 3869),
        ?assertEqual(3010, opendsc_registry:admit(Wrong, <<"in.example.net">>, <<"example.net">>)),
        ok = opendsc_registry:endpoints(
            Wrong, socket, {127, 0, 0, 2}, 3868, {127, 0, 0, 1}, 40000
        ),
        ?assertEqual(3010, opendsc_registry:admit(Wrong, <<"in.example.net">>, <<"example.net">>)),
        configuration_associate(Owner, Tcp, Ref, Metadata, 3868),
        ?assertEqual(
            3010, opendsc_registry:admit(Owner, <<"other.example.net">>, <<"example.net">>)
        ),
        ?assertEqual(ok, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)),
        ?assert(opendsc_registry:routing_peer(Owner, <<"in">>, 1))
    end).

peer_local_disabled_peer_denies_admission_test() ->
    Peer = (maps:remove(listener_id, configuration_peer(<<"in">>, <<"unused">>)))#{
        local_port => 3868, enabled => false
    },
    Other = Peer#{id => <<"other">>, origin_host => <<"other.example.net">>, enabled => true},
    with_registry([Peer], fun(Owner, Tcp, _) ->
        {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), Peer, 1),
        ?assertEqual({error, listener_in_use}, opendsc_registry:stage_peer(make_ref(), Other, 2)),
        configuration_associate(Owner, Tcp, make_ref(), Metadata, 3868),
        ?assertEqual(3010, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>))
    end).

peer_local_device_claims_and_admission_test() ->
    Peer = (maps:remove(listener_id, configuration_peer(<<"in">>, <<"unused">>)))#{
        transport => sctp, local_port => 3868, bind_device => <<"device-a">>
    },
    Other = Peer#{id => <<"other">>, origin_host => <<"other.example.net">>},
    with_registry([Peer, Other], fun(Owner, Tcp, _) ->
        {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), Peer, 1),
        ?assertEqual(
            {error, listener_in_use},
            opendsc_registry:stage_peer(make_ref(), Other, 2)
        ),
        ?assertEqual(
            {error, listener_in_use},
            opendsc_registry:stage_peer(make_ref(), maps:remove(bind_device, Other), 2)
        ),
        {ok, _} = opendsc_registry:stage_peer(make_ref(), Other#{bind_device => <<"device-b">>}, 2),
        ok = opendsc_registry:begin_owner(Owner, make_ref(), accept, Metadata),
        ok = opendsc_registry:attach(Owner, Tcp),
        Local = [{127, 0, 0, 1}],
        ok = opendsc_registry:sctp_endpoints(
            Tcp, socket, Local, 3868, Local, 40000, <<"device-b">>
        ),
        ?assertEqual(3010, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)),
        ok = opendsc_registry:sctp_endpoints(
            Tcp, socket, Local, 3868, Local, 40000, <<"device-a">>
        ),
        ?assertEqual(ok, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)),
        ?assert(opendsc_registry:routing_peer(Owner, <<"in">>, 1))
    end).

peer_local_retirement_and_late_events_test() ->
    Old = (maps:remove(listener_id, configuration_peer(<<"in">>, <<"unused">>)))#{
        local_port => 3868
    },
    New = Old#{origin_host => <<"replacement.example.net">>},
    with_registry([Old], fun(Owner, Tcp, Replacement) ->
        {ok, OldMetadata} = opendsc_registry:stage_peer(make_ref(), Old, 1),
        OldRef = make_ref(),
        configuration_associate(Owner, Tcp, OldRef, OldMetadata, 3868),
        ?assertEqual(ok, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)),
        ok = opendsc_registry:retire_transport(OldRef),
        ?assertEqual({error, listener_in_use}, opendsc_registry:stage_peer(make_ref(), New, 2)),
        ?assertNot(opendsc_registry:routing_peer(Owner, <<"in">>, 1)),
        Owner ! stop,
        Tcp ! stop,
        ok = opendsc_registry:await_transport(OldRef, erlang:monotonic_time(millisecond) + 1000),
        {ok, NewMetadata} = opendsc_registry:stage_peer(make_ref(), New, 2),
        configuration_associate(Replacement, Replacement, make_ref(), NewMetadata, 3868),
        ?assertEqual(
            ok,
            opendsc_registry:admit(Replacement, <<"replacement.example.net">>, <<"example.net">>)
        ),
        ok = opendsc_registry:service_event({watchdog, OldRef, Owner, {okay, down}, []}),
        ok = opendsc_registry:service_event({closed, OldRef, normal, []}),
        ok = opendsc_registry:peer_up(Owner),
        ?assert(opendsc_registry:routing_peer(Replacement, <<"in">>, 2)),
        ?assertEqual(
            {error, retired}, opendsc_registry:begin_owner(self(), OldRef, accept, OldMetadata)
        )
    end).

legacy_state_upgrade_preserves_admitted_peer_test() ->
    with_registry([peer()], fun(Owner, Tcp, _) ->
        associate(Owner, Tcp, accept, undefined, {127, 0, 0, 1}),
        ok = opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>),
        Before = opendsc_registry:routing_context(Owner),
        _ = sys:replace_state(opendsc_registry, fun(State) -> maps:remove(state_version, State) end),
        ok = sys:suspend(opendsc_registry),
        try
            ok = sys:change_code(opendsc_registry, opendsc_registry, legacy, [])
        after
            ok = sys:resume(opendsc_registry)
        end,
        ?assertMatch(
            #{state_version := 6, doic_publication := not_ready},
            sys:get_state(opendsc_registry)
        ),
        ?assertEqual(Before, opendsc_registry:routing_context(Owner))
    end).

legacy_route_records_upgrade_test() ->
    Table = ets:new(legacy_routes, [set, private]),
    Realm = <<"example.net">>,
    Legacy = #{
        realm => Realm,
        peer_ids => [<<"in">>],
        peer_states => #{<<"in">> => false},
        usable => false
    },
    true = ets:insert(Table, {{route, Realm}, Legacy}),
    {ok, #{state_version := 6, doic_publication := not_ready}} = opendsc_registry:code_change(
        previous, #{state_version => 2, table => Table}, []
    ),
    ?assertEqual(
        [{{route, Realm}, Legacy#{record_version => 1}}],
        ets:lookup(Table, {route, Realm})
    ),
    ets:delete(Table).

unknown_route_record_version_rejects_upgrade_test() ->
    Table = ets:new(unknown_routes, [set, private]),
    Realm = <<"example.net">>,
    Unknown = #{
        record_version => 999,
        realm => Realm,
        peer_ids => [<<"in">>],
        peer_states => #{<<"in">> => false},
        usable => false
    },
    true = ets:insert(Table, {{route, Realm}, Unknown}),
    ?assertEqual(
        {error, unsupported_route_record_version},
        opendsc_registry:code_change(previous, #{state_version => 2, table => Table}, [])
    ),
    ?assertEqual([{{route, Realm}, Unknown}], ets:lookup(Table, {route, Realm})),
    ets:delete(Table).

legacy_connection_records_upgrade_test() ->
    Table = ets:new(legacy_connections, [set, private]),
    Owner = self(),
    Legacy = #{peer => peer(), admitted => true},
    true = ets:insert(Table, {{owner, Owner}, Legacy}),
    {ok, #{state_version := 6, doic_publication := not_ready}} = opendsc_registry:code_change(
        legacy, #{table => Table}, []
    ),
    ?assertEqual(
        [{{owner, Owner}, Legacy#{record_version => 2}}],
        ets:lookup(Table, {owner, Owner})
    ),
    ets:delete(Table).

unknown_connection_record_version_rejects_upgrade_test() ->
    Table = ets:new(unknown_connections, [set, private]),
    true = ets:insert(Table, {{owner, self()}, #{record_version => 999}}),
    ?assertEqual(
        {error, unsupported_connection_record_version},
        opendsc_registry:code_change(legacy, #{table => Table}, [])
    ),
    ets:delete(Table).

management_peer_snapshot_exposes_transit_designations_test() ->
    Peer = (configuration_peer(<<"in">>, <<"tcp-primary">>))#{
        enabled => true, cx_transit => true, transit_agent => true
    },
    with_configuration_registry([Peer], fun(_, _, _) ->
        ?assertMatch(
            {ok, [
                #{configured := #{cx_transit := true, transit_agent := true}, state := disconnected}
            ]},
            opendsc_registry:peer_snapshot([Peer], #{<<"in">> => 1}, #{})
        )
    end).

management_peer_snapshot_requires_admission_revision_and_public_liveness_test() ->
    Peer = (configuration_peer(<<"in">>, <<"tcp-primary">>))#{enabled => true},
    with_configuration_registry([Peer], fun(Owner, Tcp, _) ->
        Revisions = #{<<"in">> => 1},
        Query = fun(Live) -> opendsc_registry:peer_snapshot([Peer], Revisions, Live) end,
        ?assertMatch({ok, [#{state := disconnected}]}, Query(#{})),
        {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), Peer, 1),
        Ref = make_ref(),
        ok = opendsc_registry:begin_owner(Owner, Ref, accept, Metadata),
        ?assertMatch({ok, [#{state := disconnected}]}, Query(#{})),
        ok = opendsc_registry:attach(Owner, Tcp),
        ok = opendsc_registry:endpoints(Tcp, socket, {127, 0, 0, 1}, 3868, {127, 0, 0, 1}, 40000),
        ?assertMatch({ok, [#{state := connecting}]}, Query(#{Owner => true})),
        ok = opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>),
        ok = opendsc_registry:peer_up(Owner),
        ?assertMatch({ok, [#{state := connecting}]}, Query(#{})),
        ?assertEqual(
            {ok, [
                #{
                    configured => Peer#{enabled => true},
                    administrative_state => enabled,
                    state => connected
                }
            ]},
            Query(#{Owner => true})
        ),
        ?assertMatch(
            {ok, [#{state := disconnected}]},
            opendsc_registry:peer_snapshot([Peer], #{<<"in">> => 2}, #{Owner => true})
        ),
        ok = opendsc_registry:service_event({peer_down, Owner}),
        ?assertMatch({ok, [#{state := connecting}]}, Query(#{Owner => true})),
        RefDown = monitor(process, Owner),
        exit(Owner, kill),
        receive
            {'DOWN', RefDown, process, Owner, killed} -> ok
        after 1000 -> error(peer_owner_did_not_stop)
        end,
        ?assertMatch({ok, [#{state := disconnected}]}, Query(#{Owner => true}))
    end).

management_peer_snapshot_omits_connection_and_unknown_configuration_fields_test() ->
    Peer = (configuration_peer(<<"in">>, <<"tcp-primary">>))#{enabled => true},
    with_configuration_registry([Peer], fun(Owner, Tcp, _) ->
        {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), Peer, 1),
        Ref = make_ref(),
        configuration_associate(Owner, Tcp, Ref, Metadata, 3868),
        ok = opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>),
        ok = opendsc_registry:peer_up(Owner),
        Supplied = Peer#{payload => <<"synthetic-private-payload">>, socket => socket},
        ?assertEqual(
            {ok, [
                #{
                    configured => Peer#{enabled => true},
                    administrative_state => enabled,
                    state => connected
                }
            ]},
            opendsc_registry:peer_snapshot([Supplied], #{<<"in">> => 1}, #{Owner => true})
        ),
        ok = opendsc_registry:retire_transport(Ref),
        ?assertMatch(
            {ok, [#{state := closing}]},
            opendsc_registry:peer_snapshot([Peer], #{<<"in">> => 1}, #{Owner => true})
        ),
        ok = opendsc_registry:stopping(),
        ?assertEqual(
            {error, not_ready},
            opendsc_registry:peer_snapshot([Peer], #{<<"in">> => 1}, #{Owner => true})
        )
    end).

management_peer_snapshot_rejects_invalid_query_shape_test() ->
    ?assertEqual({error, invalid_request}, opendsc_registry:peer_snapshot(not_a_list, #{}, #{})),
    ?assertEqual({error, invalid_request}, opendsc_registry:peer_snapshot([], [], #{})),
    ?assertEqual({error, invalid_request}, opendsc_registry:peer_snapshot([], #{}, [])),
    ?assertEqual({error, not_started}, opendsc:peers()).

management_peer_snapshot_exposes_administrative_state_separately_test() ->
    Peer = configuration_peer(<<"in">>, <<"tcp-primary">>),
    Disabled = Peer#{enabled => false},
    with_configuration_registry([Disabled], fun(_Owner, _Tcp, _) ->
        ?assertMatch(
            {ok, [
                #{
                    configured := #{enabled := false},
                    administrative_state := disabled,
                    state := disconnected
                }
            ]},
            opendsc_registry:peer_snapshot([Disabled], #{<<"in">> => 1}, #{})
        )
    end).

management_peer_snapshot_malformed_records_test() ->
    rand:seed(exsss, {1523, 25, 1000}),
    lists:foreach(
        fun(I) ->
            Invalid =
                case rand:uniform(4) of
                    1 ->
                        I;
                    2 ->
                        #{id => I};
                    3 ->
                        #{id => integer_to_binary(I)};
                    4 ->
                        #{
                            payload => list_to_binary([
                                rand:uniform(256) - 1
                             || _ <- lists:seq(1, I rem 64)
                            ])
                        }
                end,
            ?assertEqual(
                {error, invalid_request}, opendsc_registry:peer_snapshot([Invalid], #{}, #{})
            )
        end,
        lists:seq(1, 1000)
    ).

sctp_routing_context_retains_actual_multihomed_addresses_test() ->
    with_registry([peer()], fun(Owner, Tcp, _) ->
        associate(Owner, Tcp, accept, undefined, {127, 0, 0, 1}),
        Locals = [{127, 0, 0, 1}, {127, 0, 0, 4}],
        Remotes = [{127, 0, 0, 2}, {127, 0, 0, 5}],
        ok = opendsc_registry:sctp_endpoints(
            Tcp, synthetic_socket, Locals, 3868, Remotes, 3869, <<"loopback">>
        ),
        Context = opendsc_registry:routing_context(Owner),
        ?assertEqual(Context, opendsc_registry:transport_context(Tcp)),
        ?assertEqual(Locals, maps:get(sctp_local_addresses, Context)),
        ?assertEqual(Remotes, maps:get(sctp_remote_addresses, Context)),
        ?assertEqual(<<"loopback">>, maps:get(bound_device, Context)),
        ?assertNot(maps:is_key(socket, Context)),
        ?assertNot(maps:is_key(tcp, Context))
    end).

sctp_endpoint_refresh_and_closed_owner_test() ->
    with_registry([sctp_outbound_peer()], fun(Owner, Tcp, _) ->
        associate(Owner, Tcp, connect, sctp_outbound_peer(), {127, 0, 0, 1}),
        _ = logs([]),
        Record = fun() ->
            opendsc_registry:sctp_endpoints(
                Tcp, synthetic_socket, [{127, 0, 0, 1}], 3868, [{127, 0, 0, 2}], 3869, undefined
            )
        end,
        ok = Record(),
        ok = Record(),
        ?assertEqual(
            [<<"diameter.sctp.association_up">>],
            [
                Name
             || #{<<"event">> := Name} <- logs([]), Name =:= <<"diameter.sctp.association_up">>
            ]
        ),
        Monitor = monitor(process, Owner),
        exit(Owner, kill),
        receive
            {'DOWN', Monitor, process, Owner, killed} -> ok
        after 1000 -> error(owner_alive)
        end,
        ?assertEqual({error, closed_owner}, Record()),
        ?assertEqual(
            [],
            [
                Name
             || #{<<"event">> := Name} <- logs([]), Name =:= <<"diameter.sctp.association_up">>
            ]
        )
    end).

sctp_inbound_association_event_after_admission_test() ->
    Peer = (sctp_outbound_peer())#{direction => inbound},
    with_registry([Peer], fun(Owner, Tcp, _) ->
        associate(Owner, Tcp, accept, Peer, {127, 0, 0, 1}),
        ok = opendsc_registry:sctp_endpoints(
            Tcp, synthetic_socket, [{127, 0, 0, 1}], 3868, [{127, 0, 0, 2}], 3869, undefined
        ),
        ?assertEqual([], association_events(logs([]))),
        ok = opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>),
        [Event] = association_events(logs([])),
        ?assertEqual(<<"diameter.sctp.association_up">>, maps:get(<<"event">>, Event)),
        PeerContext = maps:get(<<"peer">>, Event),
        ?assertEqual(<<"in">>, maps:get(<<"id">>, PeerContext)),
        ?assertEqual(<<"in.example.net">>, maps:get(<<"origin_host">>, PeerContext)),
        ?assertEqual(<<"example.net">>, maps:get(<<"origin_realm">>, PeerContext)),
        ?assertEqual(<<"cer">>, maps:get(<<"identity_source">>, PeerContext)),
        ok = opendsc_registry:sctp_endpoints(
            Tcp, synthetic_socket, [{127, 0, 0, 1}], 3868, [{127, 0, 0, 2}], 3869, undefined
        ),
        ?assertEqual([], association_events(logs([])))
    end).

sctp_unadmitted_association_events_are_anonymous_test() ->
    Peer = (sctp_outbound_peer())#{direction => inbound},
    lists:foreach(
        fun(Attempt) ->
            with_registry([Peer], fun(Owner, Tcp, _) ->
                associate(Owner, Tcp, accept, Peer, {127, 0, 0, 1}),
                ok = opendsc_registry:sctp_endpoints(
                    Tcp,
                    synthetic_socket,
                    [{127, 0, 0, 1}],
                    3868,
                    [{127, 0, 0, 2}],
                    3869,
                    undefined
                ),
                ?assertEqual([], association_events(logs([]))),
                RejectedEvents =
                    case Attempt of
                        rejected ->
                            ?assertEqual(
                                3010,
                                opendsc_registry:admit(
                                    Owner, <<"wrong.example.net">>, <<"example.net">>
                                )
                            ),
                            Captured = association_events(logs([])),
                            ?assertEqual(
                                [<<"diameter.sctp.association_up">>],
                                [maps:get(<<"event">>, E) || E <- Captured]
                            ),
                            Captured;
                        silent ->
                            []
                    end,
                exit(Tcp, kill),
                await_dead(Tcp),
                Events = RejectedEvents ++ association_events(logs([])),
                ?assertEqual(
                    [<<"diameter.sctp.association_up">>, <<"diameter.sctp.association_down">>],
                    [maps:get(<<"event">>, E) || E <- Events]
                ),
                lists:foreach(
                    fun(E) ->
                        Context = maps:get(<<"peer">>, E),
                        ?assertEqual(null, maps:get(<<"id">>, Context)),
                        ?assertEqual(null, maps:get(<<"configured_origin_host">>, Context))
                    end,
                    Events
                )
            end)
        end,
        [rejected, silent]
    ).

sctp_accepted_association_closed_before_endpoint_observation_test() ->
    with_registry([], fun(Owner, Tcp, _) ->
        Ref = make_ref(),
        ok = opendsc_registry:begin_owner(Owner, Ref, accept),
        ok = opendsc_registry:attach(Owner, Tcp),
        ok = opendsc_registry:sctp_accepted(Tcp),
        exit(Tcp, kill),
        await_dead(Tcp),
        Events = association_events(logs([])),
        ?assertEqual(
            [<<"diameter.sctp.association_up">>, <<"diameter.sctp.association_down">>],
            [maps:get(<<"event">>, E) || E <- Events]
        ),
        lists:foreach(
            fun(E) ->
                Context = maps:get(<<"peer">>, E),
                Transport = maps:get(<<"transport">>, E),
                ?assertEqual(null, maps:get(<<"id">>, Context)),
                ?assertEqual(null, maps:get(<<"configured_origin_host">>, Context)),
                ?assertEqual(<<"sctp">>, maps:get(<<"protocol">>, Transport)),
                ?assertEqual(null, maps:get(<<"sctp_local_addresses">>, Transport)),
                ?assertEqual(null, maps:get(<<"sctp_remote_addresses">>, Transport))
            end,
            Events
        )
    end).

sctp_accepted_without_owner_returns_explicit_error_test() ->
    with_registry([], fun(_, Tcp, _) ->
        ?assertEqual(
            {error, missing_sctp_accept_owner},
            opendsc_registry:sctp_accepted(Tcp)
        )
    end).

association_events(Events) ->
    [
        E
     || #{<<"event">> := Name} = E <- Events,
        Name =:= <<"diameter.sctp.association_up">> orelse
            Name =:= <<"diameter.sctp.association_down">>
    ].

sctp_path_alarm_submission_failure_remains_retryable_test() ->
    Out = sctp_outbound_peer(),
    with_registry([Out], fun(Owner, Tcp, _) ->
        Remote = {127, 0, 0, 2},
        associate(Owner, Tcp, connect, Out, {127, 0, 0, 1}),
        ok = opendsc_registry:sctp_endpoints(
            Tcp, synthetic_socket, [{127, 0, 0, 1}], 3868, [Remote], 3869, undefined
        ),
        ok = opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>),
        ok = opendsc_registry:peer_up(Owner),
        _ = logs([]),
        States = opendsc_sctp_transport:path_transition(Tcp, Remote, false, #{}),
        ?assertMatch(#{Remote := {false, pending}}, States),
        ?assertEqual(
            [<<"diameter.sctp.path_down">>],
            [Name || #{<<"event">> := Name} <- logs([]), Name =:= <<"diameter.sctp.path_down">>]
        ),
        ?assertEqual(States, opendsc_sctp_transport:path_transition(Tcp, Remote, false, States)),
        ?assertEqual(
            [],
            [Name || #{<<"event">> := Name} <- logs([]), Name =:= <<"diameter.sctp.path_down">>]
        ),
        ?assertMatch(
            #{Remote := {true, undefined}},
            opendsc_sctp_transport:path_transition(Tcp, Remote, true, States)
        )
    end).

sctp_path_observations_require_live_peer_test() ->
    Out = sctp_outbound_peer(),
    with_registry([Out], fun(Owner, Tcp, _) ->
        Remote = {127, 0, 0, 2},
        associate(Owner, Tcp, connect, Out, {127, 0, 0, 1}),
        ok = opendsc_registry:sctp_endpoints(
            Tcp, synthetic_socket, [{127, 0, 0, 1}], 3868, [Remote], 3869, undefined
        ),
        _ = logs([]),
        ?assertMatch({ignore, path_peer_not_up, _}, opendsc_registry:path_context(Tcp, Remote)),
        Pending = opendsc_sctp_transport:path_transition(Tcp, Remote, false, #{}),
        ?assertMatch(#{Remote := {ignored, undefined, path_peer_not_up}}, Pending),
        ?assertEqual(
            [<<"diameter.sctp.path_ignored">>],
            [Name || #{<<"event">> := Name} <- logs([]), is_path_event(Name)]
        ),
        ?assertEqual(
            3010, opendsc_registry:admit(Owner, <<"wrong.example.net">>, <<"example.net">>)
        ),
        ?assertMatch({ignore, path_peer_not_up, _}, opendsc_registry:path_context(Tcp, Remote)),
        ok = opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>),
        ok = opendsc_registry:peer_up(Owner),
        ?assertMatch({ok, _}, opendsc_registry:path_context(Tcp, Remote)),
        ?assertMatch({ok, _}, opendsc_registry:path_context(Owner, Remote)),
        ?assertMatch(
            {ignore, path_address_unknown, _},
            opendsc_registry:path_context(Tcp, {127, 0, 0, 3})
        ),
        _ = logs([]),
        Down = opendsc_sctp_transport:path_transition(Tcp, Remote, false, Pending),
        ?assertMatch(#{Remote := {false, pending}}, Down),
        ?assertEqual(
            [<<"diameter.sctp.path_down">>],
            [Name || #{<<"event">> := Name} <- logs([]), is_path_event(Name)]
        ),
        Monitor = monitor(process, Owner),
        exit(Owner, kill),
        receive
            {'DOWN', Monitor, process, Owner, killed} -> ok
        after 1000 -> error(owner_alive)
        end,
        ?assertMatch({ignore, path_owner_closed, _}, opendsc_registry:path_context(Tcp, Remote)),
        _ = logs([]),
        Closed = opendsc_sctp_transport:path_transition(Tcp, Remote, true, Down),
        ?assertMatch(#{Remote := {ignored, {false, undefined}, path_owner_closed}}, Closed),
        ?assertEqual(
            [<<"diameter.sctp.path_ignored">>],
            [Name || #{<<"event">> := Name} <- logs([]), is_path_event(Name)]
        )
    end).

is_path_event(<<"diameter.sctp.path_", _/binary>>) -> true;
is_path_event(_) -> false.

sctp_outbound_peer() ->
    (peer())#{
        direction => outbound,
        transport => sctp,
        address => {127, 0, 0, 2},
        addresses => [{127, 0, 0, 2}],
        local_address => {127, 0, 0, 1},
        local_addresses => [{127, 0, 0, 1}],
        port => 3869
    }.

sctp_path_alarm_recovery_test_() ->
    case os:type() of
        {unix, linux} -> {timeout, 10, fun sctp_path_alarm_recovery/0};
        _ -> []
    end.

sctp_path_alarm_recovery() ->
    {ok, _} = application:ensure_all_started(sasl),
    Out = sctp_outbound_peer(),
    {ok, Sup} = opendsc_alarm_sup:start_test_link(
        #{
            alarm_history_limit => 10,
            environment_discovery => false,
            environment_disk_discovery => false
        },
        [Out]
    ),
    try
        with_registry([Out], fun(Owner, Tcp, _) ->
            Remote = {127, 0, 0, 2},
            associate(Owner, Tcp, connect, Out, {127, 0, 0, 1}),
            ok = opendsc_registry:sctp_endpoints(
                Tcp, synthetic_socket, [{127, 0, 0, 1}], 3868, [Remote], 3869, undefined
            ),
            ok = opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>),
            ok = opendsc_registry:peer_up(Owner),
            Down = opendsc_sctp_transport:path_transition(Tcp, Remote, false, #{}),
            wait_for_alarm(sctp_path_down, 100),
            Manager = whereis(opendsc_alarm),
            Monitor = monitor(process, Manager),
            exit(whereis(opendsc_alarm_store), kill),
            receive
                {'DOWN', Monitor, process, Manager, _} -> ok
            after 2000 -> error(alarm_manager_restart_timeout)
            end,
            _ = supervisor:which_children(Sup),
            ?assertEqual([], opendsc_alarm:active()),
            Rebuilt = opendsc_sctp_transport:path_transition(Tcp, Remote, false, Down),
            wait_for_alarm(sctp_path_down, 100),
            _ = logs([]),
            NewManager = whereis(opendsc_alarm),
            true = unregister(opendsc_alarm),
            {Cleaner, CleanerMonitor} = spawn_monitor(fun() ->
                opendsc_sctp_transport:clear_all(Rebuilt)
            end),
            try
                _ = await_log_event(<<"diameter.integration.error">>, 1000),
                ?assert(is_process_alive(Cleaner)),
                ?assertMatch([_], opendsc_alarm_store:active())
            after
                true = register(opendsc_alarm, NewManager)
            end,
            receive
                {'DOWN', CleanerMonitor, process, Cleaner, normal} -> ok
            after 2000 -> error(path_alarm_cleanup_retry_timeout)
            end,
            wait_for_alarm_clear(sctp_path_down, 100),
            _ = opendsc_sctp_transport:path_transition(Tcp, Remote, false, Rebuilt),
            wait_for_alarm(sctp_path_down, 100),
            _ = logs([]),
            true = unregister(opendsc_alarm),
            Up =
                try
                    ?assertEqual(
                        Rebuilt,
                        opendsc_sctp_transport:path_transition(Tcp, Remote, false, Rebuilt)
                    ),
                    Next = opendsc_sctp_transport:path_transition(Tcp, Remote, true, Rebuilt),
                    ?assertMatch(#{Remote := {true, _}}, Next),
                    ?assertEqual(
                        [<<"diameter.sctp.path_up">>],
                        [
                            Name
                         || #{<<"event">> := Name} <- logs([]),
                            Name =:= <<"diameter.sctp.path_up">>
                        ]
                    ),
                    Next
                after
                    true = register(opendsc_alarm, NewManager)
                end,
            _ = opendsc_sctp_transport:path_transition(Tcp, Remote, true, Up),
            wait_for_alarm_clear(sctp_path_down, 100),
            ?assertEqual(
                [],
                [Name || #{<<"event">> := Name} <- logs([]), Name =:= <<"diameter.sctp.path_up">>]
            )
        end)
    after
        unlink(Sup),
        MonitorSup = monitor(process, Sup),
        exit(Sup, shutdown),
        receive
            {'DOWN', MonitorSup, process, Sup, _} -> ok
        after 2000 -> error(alarm_supervisor_stop_timeout)
        end
    end.

connect_start_result_is_ref_scoped_and_remote_failure_is_not_local_test() ->
    Out = (peer())#{id => <<"out">>, direction => outbound},
    with_registry([Out], fun(Owner, Tcp, Other) ->
        LocalRef = make_ref(),
        ok = opendsc_registry:begin_owner(Owner, LocalRef, connect, Out),
        ok = opendsc_registry:attach(Owner, Tcp),
        ?assertEqual(pending, opendsc_registry:connect_start_result(LocalRef)),
        ok = opendsc_registry:socket_failed(Tcp, eaddrnotavail),
        ?assertEqual(
            {error, {local_start_failed, eaddrnotavail}},
            opendsc_registry:connect_start_result(LocalRef)
        ),
        RemoteRef = make_ref(),
        ok = opendsc_registry:begin_owner(Other, RemoteRef, connect, Out),
        ok = opendsc_registry:attach(Other, Other),
        ok = opendsc_registry:socket_failed(Other, econnrefused),
        ?assertEqual(ready, opendsc_registry:connect_start_result(RemoteRef)),
        ?assertEqual(pending, opendsc_registry:connect_start_result(make_ref()))
    end).

local_socket_started_confirms_sctp_start_for_exact_owner_test() ->
    Out = (peer())#{id => <<"out">>, direction => outbound},
    with_registry([Out], fun(Owner, Tcp, _) ->
        Ref = make_ref(),
        ok = opendsc_registry:begin_owner(Owner, Ref, connect, Out),
        ok = opendsc_registry:attach(Owner, Tcp),
        ?assertEqual(pending, opendsc_registry:connect_start_result(Ref)),
        ok = opendsc_registry:local_socket_started(Owner),
        ?assertEqual(ready, opendsc_registry:connect_start_result(Ref))
    end).

captured_revision_gates_association_before_peer_up_test() ->
    Peer = configuration_peer(<<"in">>, <<"tcp-primary">>),
    with_configuration_registry([Peer], fun(Owner, Tcp, _) ->
        {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), Peer, 2),
        configuration_associate(Owner, Tcp, make_ref(), Metadata, 3868),
        ?assertEqual(ok, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)),
        ?assertNot(opendsc_registry:routing_peer(Owner, <<"in">>, 1)),
        ?assert(opendsc_registry:routing_peer(Owner, <<"in">>, 2)),
        ?assertNot(opendsc_registry:routing_peer(Owner, <<"other">>, 2)),
        ok = opendsc_registry:peer_up(Owner),
        ?assertNot(opendsc_registry:routing_peer(Owner, <<"in">>, 1)),
        ?assert(opendsc_registry:routing_peer(Owner, <<"in">>, 2))
    end).

unbound_or_legacy_admission_is_not_application_authority_test() ->
    with_registry([peer()], fun(Owner, Tcp, Other) ->
        ?assertNot(opendsc_registry:routing_peer(Other, <<"in">>, 1)),
        associate(Owner, Tcp, accept, undefined, {127, 0, 0, 1}),
        ?assertEqual(ok, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)),
        ?assertNot(opendsc_registry:routing_peer(Owner, <<"in">>, 1))
    end).

dedicated_endpoint_has_one_expected_identity_test() ->
    A = configuration_peer(<<"in">>, <<"tcp-primary">>),
    B = configuration_peer(<<"other">>, <<"spare">>),
    with_configuration_registry([A, B], fun(Owner, Tcp, Other) ->
        {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), A, 1),
        Ref = make_ref(),
        configuration_associate(Owner, Tcp, Ref, Metadata, 3868),
        ?assertEqual(
            3010, opendsc_registry:admit(Owner, <<"other.example.net">>, <<"example.net">>)
        ),
        ?assertEqual(ok, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)),
        configuration_associate(Other, Other, Ref, Metadata, 3869),
        ?assertEqual(3010, opendsc_registry:admit(Other, <<"in.example.net">>, <<"example.net">>)),
        ?assert(opendsc_registry:routing_peer(Owner, <<"in">>, 1)),
        ?assertNot(opendsc_registry:routing_peer(Other, <<"in">>, 1))
    end).

managed_listener_rejection_classification_test_() ->
    [
        ?_test(assert_managed_listener_rejection(Transport, Direction, Host, Reason, Retiring))
     || Transport <- [tcp, sctp],
        {Direction, Host, Reason, Retiring} <- [
            {outbound, <<"out.example.net">>, <<"identity_mismatch">>, false},
            {outbound, <<"wrong.example.net">>, <<"unknown_address">>, false},
            {inbound, <<"out.example.net">>, <<"unknown_address">>, false},
            {outbound, <<"out.example.net">>, <<"unknown_address">>, true}
        ]
    ].

assert_managed_listener_rejection(Transport, Direction, Host, Reason, Retiring) ->
    In = (configuration_peer(<<"in">>, <<"primary">>))#{
        transport => Transport,
        address => {127, 0, 0, 2},
        addresses => [{127, 0, 0, 2}]
    },
    Other0 = In#{
        id => <<"out">>,
        origin_host => <<"out.example.net">>,
        direction => Direction,
        address => {127, 0, 0, 3},
        addresses => [{127, 0, 0, 3}],
        listener_id => <<"spare">>
    },
    Other =
        case Direction of
            outbound -> maps:remove(listener_id, Other0#{port => 3999});
            inbound -> Other0
        end,
    Catalogue = opendsc_config_test_support:catalogue([
        {<<"primary">>, Transport, [{127, 0, 0, 1}], 3868},
        {<<"spare">>, Transport, [{127, 0, 0, 1}], 3869}
    ]),
    Config = #{tc_ms => 1000, tw_ms => 6000, listener_catalogue => Catalogue},
    with_registry_config(Config, [In, Other], fun(Owner, Tcp, _) ->
        {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), In, 1),
        Ref = make_ref(),
        ok = opendsc_registry:begin_owner(Owner, Ref, accept, Metadata),
        ok = opendsc_registry:attach(Owner, Tcp),
        observe_wildcard_path(Transport, Tcp, [{127, 0, 0, 1}], 3868, {127, 0, 0, 3}),
        case Retiring of
            true -> ok = opendsc_registry:retire_transport(Ref);
            false -> ok
        end,
        ?assertEqual(3010, opendsc_registry:admit(Owner, Host, <<"example.net">>)),
        ?assertNot(opendsc_registry:routing_peer(Owner, <<"in">>, 1)),
        ?assertNot(opendsc_registry:routing_peer(Owner, <<"out">>, 1)),
        [Rejected] = [
            Event
         || #{<<"event">> := <<"diameter.peer.admission_rejected">>} = Event <- logs([])
        ],
        ?assertEqual(Reason, opendsc_log_test_helpers:field(Rejected, <<"reason">>)),
        case Reason of
            <<"wrong_direction">> ->
                ?assertEqual(<<"out">>, opendsc_log_test_helpers:field(Rejected, <<"peer_id">>)),
                ?assertEqual(
                    <<"out.example.net">>,
                    opendsc_log_test_helpers:field(Rejected, <<"configured_origin_host">>)
                );
            _ ->
                ok
        end,
        observe_wildcard_path(Transport, Tcp, [{127, 0, 0, 1}], 3868, {127, 0, 0, 2}),
        case Retiring of
            false ->
                ?assertEqual(
                    ok, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)
                ),
                ?assert(opendsc_registry:routing_peer(Owner, <<"in">>, 1));
            true ->
                ?assertEqual(
                    3010, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)
                ),
                ?assertNot(opendsc_registry:routing_peer(Owner, <<"in">>, 1))
        end
    end).

wildcard_listener_matches_observed_local_address_test_() ->
    [
        ?_test(
            assert_wildcard_listener(Transport, Wildcard, Locals, Remote, OtherRemote, WrongFamily)
        )
     || {Transport, Wildcard, Locals, Remote, OtherRemote, WrongFamily} <- [
            {tcp, {0, 0, 0, 0}, [{127, 0, 0, 1}], {127, 0, 0, 2}, {127, 0, 0, 3},
                {0, 0, 0, 0, 0, 0, 0, 1}},
            {tcp, {0, 0, 0, 0, 0, 0, 0, 0}, [{0, 0, 0, 0, 0, 0, 0, 1}], {0, 0, 0, 0, 0, 0, 0, 1},
                {0, 0, 0, 0, 0, 0, 0, 2}, {127, 0, 0, 1}},
            {sctp, {0, 0, 0, 0}, [{127, 0, 0, 1}, {127, 0, 0, 4}], {127, 0, 0, 2}, {127, 0, 0, 3},
                {0, 0, 0, 0, 0, 0, 0, 1}},
            {sctp, {0, 0, 0, 0, 0, 0, 0, 0}, [{0, 0, 0, 0, 0, 0, 0, 1}], {0, 0, 0, 0, 0, 0, 0, 1},
                {0, 0, 0, 0, 0, 0, 0, 2}, {127, 0, 0, 1}}
        ]
    ].

assert_wildcard_listener(Transport, Wildcard, Locals, Remote, OtherRemote, WrongFamily) ->
    Peer = (configuration_peer(<<"in">>, <<"tcp-primary">>))#{
        transport => Transport,
        address => Remote,
        addresses => [Remote],
        local_address => Wildcard,
        local_addresses => [Wildcard]
    },
    Catalogue = opendsc_config_test_support:catalogue([
        {<<"tcp-primary">>, Transport, [Wildcard], 3868}
    ]),
    Config = #{tc_ms => 1000, tw_ms => 6000, listener_catalogue => Catalogue},
    with_registry_config(Config, [Peer], fun(Owner, Tcp, Other) ->
        {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), Peer, 1),
        Ref = make_ref(),
        ok = opendsc_registry:begin_owner(Other, Ref, accept, Metadata),
        ok = opendsc_registry:attach(Other, Other),
        observe_wildcard_path(Transport, Other, Locals, 3869, Remote),
        ?assertEqual(3010, opendsc_registry:admit(Other, <<"in.example.net">>, <<"example.net">>)),
        observe_wildcard_path(Transport, Other, [WrongFamily], 3868, Remote),
        ?assertEqual(3010, opendsc_registry:admit(Other, <<"in.example.net">>, <<"example.net">>)),
        observe_wildcard_path(Transport, Other, Locals, 3868, OtherRemote),
        ?assertEqual(3010, opendsc_registry:admit(Other, <<"in.example.net">>, <<"example.net">>)),
        observe_wildcard_path(Transport, Other, Locals, 3868, Remote),
        ?assertEqual(
            3010, opendsc_registry:admit(Other, <<"wrong.example.net">>, <<"example.net">>)
        ),
        ok = opendsc_registry:begin_owner(Owner, Ref, accept, Metadata),
        ok = opendsc_registry:attach(Owner, Tcp),
        observe_wildcard_path(Transport, Tcp, Locals, 3868, Remote),
        ?assertEqual(ok, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)),
        ?assert(opendsc_registry:routing_peer(Owner, <<"in">>, 1))
    end).

observe_wildcard_path(tcp, Tcp, [Local], Port, Remote) ->
    ok = opendsc_registry:endpoints(Tcp, socket, Local, Port, Remote, 40000);
observe_wildcard_path(sctp, Tcp, Locals, Port, Remote) ->
    ok = opendsc_registry:sctp_endpoints(Tcp, socket, Locals, Port, [Remote], 40000, undefined).

duplicate_candidate_never_becomes_a_usable_binding_test() ->
    Peer = configuration_peer(<<"in">>, <<"tcp-primary">>),
    with_configuration_registry([Peer], fun(Owner, Tcp, Other) ->
        {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), Peer, 1),
        Ref = make_ref(),
        configuration_associate(Owner, Tcp, Ref, Metadata, 3868),
        ?assertEqual(ok, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)),
        configuration_associate(Other, Other, Ref, Metadata, 3868),
        ?assertEqual(
            discard, opendsc_registry:admit(Other, <<"in.example.net">>, <<"example.net">>)
        ),
        ?assert(opendsc_registry:routing_peer(Owner, <<"in">>, 1)),
        ?assertNot(opendsc_registry:routing_peer(Other, <<"in">>, 1))
    end).

replacement_and_late_events_preserve_definition_revision_test() ->
    Old = configuration_peer(<<"in">>, <<"tcp-primary">>),
    New = Old#{origin_host => <<"replacement.example.net">>},
    with_configuration_registry([Old], fun(Owner, Tcp, Replacement) ->
        {ok, OldMetadata} = opendsc_registry:stage_peer(make_ref(), Old, 1),
        OldRef = make_ref(),
        configuration_associate(Owner, Tcp, OldRef, OldMetadata, 3868),
        ?assertEqual(ok, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)),
        ok = opendsc_registry:retire_transport(OldRef),
        ?assertNot(opendsc_registry:routing_peer(Owner, <<"in">>, 1)),
        ?assertEqual(3010, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)),
        Owner ! stop,
        Tcp ! stop,
        ok = opendsc_registry:await_transport(OldRef, erlang:monotonic_time(millisecond) + 1000),
        ?assertEqual(
            {error, retired},
            opendsc_registry:begin_owner(self(), make_ref(), accept, OldMetadata)
        ),
        {ok, NewMetadata} = opendsc_registry:stage_peer(make_ref(), New, 2),
        configuration_associate(Replacement, Replacement, make_ref(), NewMetadata, 3868),
        ?assertEqual(
            ok,
            opendsc_registry:admit(Replacement, <<"replacement.example.net">>, <<"example.net">>)
        ),
        ?assertNot(opendsc_registry:routing_peer(Replacement, <<"in">>, 1)),
        ?assert(opendsc_registry:routing_peer(Replacement, <<"in">>, 2)),
        ok = opendsc_registry:service_event({watchdog, OldRef, Owner, {okay, down}, []}),
        ok = opendsc_registry:service_event({closed, OldRef, normal, []}),
        ok = opendsc_registry:peer_up(Owner),
        ?assert(opendsc_registry:routing_peer(Replacement, <<"in">>, 2)),
        ?assertEqual(
            {error, retired}, opendsc_registry:begin_owner(self(), OldRef, accept, OldMetadata)
        )
    end).

same_id_candidate_is_fenced_across_retirement_test() ->
    Old = configuration_peer(<<"in">>, <<"tcp-primary">>),
    New = Old#{listener_id => <<"spare">>},
    OldRevision = make_ref(),
    NewRevision = make_ref(),
    with_configuration_registry([Old], fun(Owner, Tcp, Duplicate) ->
        {ok, OldMetadata} = opendsc_registry:stage_peer(make_ref(), Old, OldRevision),
        {ok, NewMetadata} = opendsc_registry:stage_peer(make_ref(), New, NewRevision),
        OldRef = make_ref(),
        NewRef = make_ref(),
        configuration_associate(Owner, Tcp, OldRef, OldMetadata, 3868),
        ?assertEqual(ok, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)),
        configuration_associate(Duplicate, Duplicate, NewRef, NewMetadata, 3869),
        ?assertEqual(
            discard, opendsc_registry:admit(Duplicate, <<"in.example.net">>, <<"example.net">>)
        ),
        ?assert(opendsc_registry:routing_peer(Owner, <<"in">>, OldRevision)),
        ?assertNot(opendsc_registry:routing_peer(Duplicate, <<"in">>, NewRevision)),

        ok = opendsc_registry:retire_transport(OldRef),
        ?assertNot(opendsc_registry:routing_peer(Owner, <<"in">>, OldRevision)),
        ?assertEqual(
            {error, terminal_join_timeout},
            opendsc_registry:await_transport(OldRef, erlang:monotonic_time(millisecond) + 30)
        ),
        Duplicate ! stop,
        Owner ! stop,
        Tcp ! stop,
        ok = opendsc_registry:await_transport(OldRef, erlang:monotonic_time(millisecond) + 1000),

        with_owned_registry_actor(fun(Replacement) ->
            configuration_associate(Replacement, Replacement, NewRef, NewMetadata, 3869),
            ?assertEqual(
                ok, opendsc_registry:admit(Replacement, <<"in.example.net">>, <<"example.net">>)
            ),
            ?assertNot(opendsc_registry:routing_peer(Replacement, <<"in">>, OldRevision)),
            ?assert(opendsc_registry:routing_peer(Replacement, <<"in">>, NewRevision)),
            ok = opendsc_registry:peer_up(Owner),
            ok = opendsc_registry:service_event({closed, OldRef, normal, []}),
            ?assert(opendsc_registry:routing_peer(Replacement, <<"in">>, NewRevision)),
            ?assertNot(opendsc_registry:routing_peer(Replacement, <<"in">>, OldRevision))
        end)
    end).

same_definition_can_be_restored_under_a_fresh_change_after_join_test() ->
    Peer = configuration_peer(<<"in">>, <<"tcp-primary">>),
    with_configuration_registry([Peer], fun(Owner, Tcp, Replacement) ->
        {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), Peer, 1),
        Ref = make_ref(),
        configuration_associate(Owner, Tcp, Ref, Metadata, 3868),
        ?assertEqual(ok, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)),
        ok = opendsc_registry:retire_transport(Ref),
        Owner ! stop,
        Tcp ! stop,
        ok = opendsc_registry:await_transport(Ref, erlang:monotonic_time(millisecond) + 1000),
        {ok, RestoredMetadata} = opendsc_registry:stage_peer(make_ref(), Peer, 1),
        configuration_associate(Replacement, Replacement, make_ref(), RestoredMetadata, 3868),
        ?assertEqual(
            ok,
            opendsc_registry:admit(Replacement, <<"in.example.net">>, <<"example.net">>)
        ),
        ?assert(opendsc_registry:routing_peer(Replacement, <<"in">>, 1))
    end).

aborted_change_releases_unowned_listener_generation_test() ->
    Peer = configuration_peer(<<"in">>, <<"tcp-primary">>),
    with_configuration_registry([Peer], fun(Owner, Tcp, _) ->
        ChangeId = make_ref(),
        {ok, Metadata} = opendsc_registry:stage_peer(ChangeId, Peer, 1),
        Ref = make_ref(),
        configuration_associate(Owner, Tcp, Ref, Metadata, 3868),
        ?assertEqual({error, generation_in_use}, opendsc_registry:abort_change(ChangeId)),
        Owner ! stop,
        Tcp ! stop,
        ok = opendsc_registry:await_terminal(erlang:monotonic_time(millisecond) + 1000),
        ?assertEqual(ok, opendsc_registry:abort_change(ChangeId)),
        {ok, _} = opendsc_registry:stage_peer(ChangeId, Peer, 1)
    end).

service_stop_releases_listener_for_restarted_service_test() ->
    %% A restarted service stops Diameter first, so the previous lifetime's
    %% generation must not keep its endpoint claimed against the new one.
    Peer = configuration_peer(<<"in">>, <<"tcp-primary">>),
    with_configuration_registry([Peer], fun(Owner, Tcp, _) ->
        {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), Peer, 1),
        configuration_associate(Owner, Tcp, make_ref(), Metadata, 3868),
        ?assertEqual({error, listener_in_use}, opendsc_registry:stage_peer(make_ref(), Peer, 1)),
        ok = opendsc_registry:service_event(stop),
        ?assertMatch({ok, _}, opendsc_registry:stage_peer(make_ref(), Peer, 1)),
        ?assertNot(opendsc_registry:routing_peer(Owner, <<"in">>, 1))
    end).

targeted_join_includes_pending_owners_but_not_unchanged_peers_test() ->
    Peer = configuration_peer(<<"in">>, <<"tcp-primary">>),
    Unchanged = configuration_peer(<<"unchanged">>, <<"spare">>),
    with_configuration_registry([Peer, Unchanged], fun(Owner, Tcp, Pending) ->
        with_owned_registry_actor(fun(Other) ->
            {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), Peer, 1),
            {ok, UnchangedMetadata} = opendsc_registry:stage_peer(make_ref(), Unchanged, 3),
            Ref = make_ref(),
            configuration_associate(Owner, Tcp, Ref, Metadata, 3868),
            ?assertEqual(
                ok, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)
            ),
            configuration_associate(Pending, Pending, Ref, Metadata, 3868),
            configuration_associate(Other, Other, make_ref(), UnchangedMetadata, 3869),
            ?assertEqual(
                ok, opendsc_registry:admit(Other, <<"unchanged.example.net">>, <<"example.net">>)
            ),
            ok = opendsc_registry:retire_transport(Ref),
            ?assertNot(opendsc_registry:routing_peer(Owner, <<"in">>, 1)),
            Owner ! stop,
            Tcp ! stop,
            ?assertEqual(
                {error, terminal_join_timeout},
                opendsc_registry:await_transport(Ref, erlang:monotonic_time(millisecond) + 30)
            ),
            ?assert(opendsc_registry:routing_peer(Other, <<"unchanged">>, 3)),
            Pending ! stop,
            ?assertEqual(
                ok, opendsc_registry:await_transport(Ref, erlang:monotonic_time(millisecond) + 1000)
            ),
            ?assert(is_process_alive(Other)),
            ?assert(opendsc_registry:routing_peer(Other, <<"unchanged">>, 3))
        end)
    end).

retirement_releases_generation_after_last_owner_exits_test() ->
    Peer = configuration_peer(<<"in">>, <<"tcp-primary">>),
    Replacement = Peer#{origin_host => <<"replacement.example.net">>},
    with_configuration_registry([Peer], fun(Owner, _Tcp, _Other) ->
        {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), Peer, 1),
        Ref = make_ref(),
        ok = opendsc_registry:begin_owner(Owner, Ref, accept, Metadata),
        Owner ! stop,
        ?assertEqual(
            ok, opendsc_registry:await_terminal(erlang:monotonic_time(millisecond) + 1000)
        ),
        ok = opendsc_registry:retire_transport(Ref),
        ?assertEqual(
            ok, opendsc_registry:await_transport(Ref, erlang:monotonic_time(millisecond) + 1000)
        ),
        ?assertEqual(
            {error, retired}, opendsc_registry:begin_owner(self(), Ref, accept, Metadata)
        ),
        ?assertMatch({ok, _}, opendsc_registry:stage_peer(make_ref(), Replacement, 2))
    end).

retirement_before_first_owner_fences_late_start_test() ->
    Peer = configuration_peer(<<"in">>, <<"tcp-primary">>),
    Replacement = Peer#{origin_host => <<"replacement.example.net">>},
    with_configuration_registry([Peer], fun(_Owner, _Tcp, _Other) ->
        {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), Peer, 1),
        Ref = make_ref(),
        ?assertEqual(ok, opendsc_registry:retire_transport(Ref, Metadata)),
        ?assertEqual(
            ok, opendsc_registry:await_transport(Ref, erlang:monotonic_time(millisecond) + 1000)
        ),
        ?assertEqual(
            {error, retired}, opendsc_registry:begin_owner(self(), Ref, accept, Metadata)
        ),
        ?assertEqual(
            {error, retired}, opendsc_registry:begin_owner(self(), make_ref(), accept, Metadata)
        ),
        ?assertMatch({ok, _}, opendsc_registry:stage_peer(make_ref(), Replacement, 2))
    end).

retirement_keeps_listener_claimed_until_old_owners_join_test() ->
    Peer = configuration_peer(<<"in">>, <<"tcp-primary">>),
    Replacement = Peer#{origin_host => <<"replacement.example.net">>},
    with_configuration_registry([Peer], fun(Owner, Tcp, _Other) ->
        {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), Peer, 1),
        Ref = make_ref(),
        configuration_associate(Owner, Tcp, Ref, Metadata, 3868),
        ?assertEqual(ok, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)),
        ok = opendsc_registry:retire_transport(Ref, Metadata),
        ?assertNot(opendsc_registry:routing_peer(Owner, <<"in">>, 1)),
        ?assertEqual(
            {error, listener_in_use}, opendsc_registry:stage_peer(make_ref(), Replacement, 2)
        ),
        ?assertEqual(
            {error, terminal_join_timeout},
            opendsc_registry:await_transport(Ref, erlang:monotonic_time(millisecond) + 30)
        ),
        Owner ! stop,
        Tcp ! stop,
        ?assertEqual(
            ok, opendsc_registry:await_transport(Ref, erlang:monotonic_time(millisecond) + 1000)
        ),
        ?assertMatch({ok, _}, opendsc_registry:stage_peer(make_ref(), Replacement, 2))
    end).

retirement_rejects_mismatched_generation_without_fencing_owner_test() ->
    Peer = configuration_peer(<<"in">>, <<"tcp-primary">>),
    OtherPeer = configuration_peer(<<"other">>, <<"spare">>),
    with_configuration_registry([Peer, OtherPeer], fun(Owner, Tcp, _Other) ->
        {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), Peer, 1),
        {ok, OtherMetadata} = opendsc_registry:stage_peer(make_ref(), OtherPeer, 2),
        Ref = make_ref(),
        configuration_associate(Owner, Tcp, Ref, Metadata, 3868),
        ?assertEqual(ok, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)),
        ?assertEqual({error, invalid_generation}, opendsc_registry:retire_transport(Ref, #{})),
        ?assertEqual(
            {error, generation_conflict}, opendsc_registry:retire_transport(Ref, OtherMetadata)
        ),
        ?assert(opendsc_registry:routing_peer(Owner, <<"in">>, 1))
    end).

retirement_rejects_another_ref_for_live_generation_test() ->
    Peer = configuration_peer(<<"in">>, <<"tcp-primary">>),
    Replacement = Peer#{origin_host => <<"replacement.example.net">>},
    with_configuration_registry([Peer], fun(Owner, Tcp, _Other) ->
        {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), Peer, 1),
        Ref = make_ref(),
        configuration_associate(Owner, Tcp, Ref, Metadata, 3868),
        ?assertEqual(ok, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)),
        ?assertEqual(
            {error, generation_conflict},
            opendsc_registry:retire_transport(make_ref(), Metadata)
        ),
        ?assert(opendsc_registry:routing_peer(Owner, <<"in">>, 1)),
        ?assertEqual(
            {error, listener_in_use}, opendsc_registry:stage_peer(make_ref(), Replacement, 2)
        )
    end).

retire_before_transport_attach_blocks_new_starts_and_joins_test() ->
    Peer = configuration_peer(<<"in">>, <<"tcp-primary">>),
    with_configuration_registry([Peer], fun(_Owner, _Tcp, _Pending) ->
        with_owned_registry_actor(fun(Early) ->
            {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), Peer, 1),
            Ref = make_ref(),
            ok = opendsc_registry:begin_owner(Early, Ref, accept, Metadata),
            ok = opendsc_registry:retire_transport(Ref),
            ?assertNot(opendsc_registry:routing_peer(Early, <<"in">>, 1)),
            ?assertEqual(
                {error, retired},
                opendsc_registry:begin_owner(self(), Ref, accept, Metadata)
            ),
            Early ! stop,
            ?assertEqual(
                ok, opendsc_registry:await_transport(Ref, erlang:monotonic_time(millisecond) + 1000)
            )
        end)
    end).

one_listener_ref_cannot_bind_multiple_peer_generations_test() ->
    Peer = configuration_peer(<<"in">>, <<"tcp-primary">>),
    OtherPeer = configuration_peer(<<"other">>, <<"spare">>),
    with_configuration_registry([Peer, OtherPeer], fun(Owner, Tcp, Other) ->
        {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), Peer, 1),
        {ok, OtherMetadata} = opendsc_registry:stage_peer(make_ref(), OtherPeer, 2),
        Ref = make_ref(),
        configuration_associate(Owner, Tcp, Ref, Metadata, 3868),
        ?assertEqual(
            {error, generation_conflict},
            opendsc_registry:begin_owner(Other, Ref, accept, OtherMetadata)
        )
    end).

one_generation_cannot_bind_multiple_transport_refs_test() ->
    Peer = configuration_peer(<<"in">>, <<"tcp-primary">>),
    with_configuration_registry([Peer], fun(Owner, Tcp, Pending) ->
        {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), Peer, 1),
        Ref = make_ref(),
        configuration_associate(Owner, Tcp, Ref, Metadata, 3868),
        ?assertEqual(ok, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)),
        ?assertEqual(ok, opendsc_registry:begin_owner(Pending, Ref, accept, Metadata)),
        ?assertEqual(
            {error, generation_conflict},
            opendsc_registry:begin_owner(self(), make_ref(), accept, Metadata)
        ),
        ?assert(opendsc_registry:routing_peer(Owner, <<"in">>, 1))
    end).

tcp_admission_rejects_observed_listener_device_mismatch_test() ->
    Primary = #{
        id => <<"tcp-primary">>,
        transport => tcp,
        addresses => [{127, 0, 0, 1}],
        port => 3868,
        device => <<"vrf-a">>
    },
    Peer = (configuration_peer(<<"in">>, <<"tcp-primary">>))#{
        bind_device => <<"vrf-a">>
    },
    Config = #{
        origin_host => <<"opendsc.example.net">>,
        origin_realm => <<"example.net">>,
        tc_ms => 1000,
        tw_ms => 6000,
        listener_catalogue => #{<<"tcp-primary">> => Primary}
    },
    with_registry_config(Config, [Peer], fun(Owner, Tcp, _) ->
        {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), Peer, 1),
        configuration_associate(Owner, Tcp, make_ref(), Metadata, 3868),
        ObservedEndpoint = Primary#{device => <<"vrf-b">>},
        ok = opendsc_registry:metadata(Owner, #{
            listener_endpoint => ObservedEndpoint,
            bound_device => <<"vrf-b">>
        }),
        ?assertEqual(
            3010, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)
        ),
        [Rejected] = [
            Event
         || #{<<"event">> := <<"diameter.peer.admission_rejected">>} = Event <- logs([])
        ],
        ?assertEqual(
            <<"tcp">>, opendsc_log_test_helpers:field(Rejected, <<"transport_protocol">>)
        ),
        ?assertEqual(
            <<"vrf-b">>, opendsc_log_test_helpers:field(Rejected, <<"bound_device">>)
        )
    end).

sctp_admission_rejects_observed_listener_device_mismatch_test() ->
    Primary = #{
        id => <<"sctp-primary">>,
        transport => sctp,
        addresses => [{127, 0, 0, 1}],
        port => 3868,
        device => <<"vrf-a">>
    },
    Peer = (configuration_peer(<<"in">>, <<"sctp-primary">>))#{
        transport => sctp,
        addresses => [{127, 0, 0, 1}],
        local_addresses => [{127, 0, 0, 1}],
        bind_device => <<"vrf-a">>
    },
    Config = #{
        origin_host => <<"opendsc.example.net">>,
        origin_realm => <<"example.net">>,
        tc_ms => 1000,
        tw_ms => 6000,
        listener_catalogue => #{<<"sctp-primary">> => Primary}
    },
    with_registry_config(Config, [Peer], fun(Owner, Tcp, _) ->
        {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), Peer, 1),
        Ref = make_ref(),
        ok = opendsc_registry:begin_owner(Owner, Ref, accept, Metadata),
        ok = opendsc_registry:attach(Owner, Tcp),
        ok = opendsc_registry:sctp_endpoints(
            Tcp,
            socket,
            [{127, 0, 0, 1}],
            3868,
            [{127, 0, 0, 1}],
            40000,
            <<"vrf-a">>
        ),
        ObservedEndpoint = Primary#{device => <<"vrf-b">>},
        ok = opendsc_registry:metadata(Owner, #{
            listener_endpoint => ObservedEndpoint,
            bound_device => <<"vrf-b">>
        }),
        ?assertEqual(
            3010, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)
        ),
        [Rejected] = [
            Event
         || #{<<"event">> := <<"diameter.peer.admission_rejected">>} = Event <- logs([])
        ],
        ?assertEqual(
            <<"vrf-b">>, opendsc_log_test_helpers:field(Rejected, <<"bound_device">>)
        )
    end).

tcp_admission_rejects_observed_local_address_mismatch_test() ->
    Primary = #{
        id => <<"tcp-primary">>,
        transport => tcp,
        addresses => [{127, 0, 0, 1}],
        port => 3868
    },
    Peer = configuration_peer(<<"in">>, <<"tcp-primary">>),
    Config = #{
        origin_host => <<"opendsc.example.net">>,
        origin_realm => <<"example.net">>,
        tc_ms => 1000,
        tw_ms => 6000,
        listener_catalogue => #{<<"tcp-primary">> => Primary}
    },
    with_registry_config(Config, [Peer], fun(Owner, Tcp, _) ->
        {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), Peer, 1),
        configuration_associate(Owner, Tcp, make_ref(), Metadata, 3868),
        ok = opendsc_registry:metadata(Owner, #{
            listener_endpoint => Primary#{addresses => [{127, 0, 0, 2}]},
            local_address => {127, 0, 0, 2}
        }),
        ?assertEqual(
            3010, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)
        ),
        [Rejected] = [
            Event
         || #{<<"event">> := <<"diameter.peer.admission_rejected">>} = Event <- logs([])
        ],
        ?assertEqual(
            <<"127.0.0.2">>, opendsc_log_test_helpers:field(Rejected, <<"local_address">>)
        )
    end).

sctp_admission_rejects_observed_local_address_mismatch_test() ->
    Primary = #{
        id => <<"sctp-primary">>,
        transport => sctp,
        addresses => [{127, 0, 0, 1}],
        port => 3868
    },
    Peer = (configuration_peer(<<"in">>, <<"sctp-primary">>))#{
        transport => sctp,
        addresses => [{127, 0, 0, 1}],
        local_addresses => [{127, 0, 0, 1}]
    },
    Config = #{
        origin_host => <<"opendsc.example.net">>,
        origin_realm => <<"example.net">>,
        tc_ms => 1000,
        tw_ms => 6000,
        listener_catalogue => #{<<"sctp-primary">> => Primary}
    },
    with_registry_config(Config, [Peer], fun(Owner, Tcp, _) ->
        {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), Peer, 1),
        Ref = make_ref(),
        ok = opendsc_registry:begin_owner(Owner, Ref, accept, Metadata),
        ok = opendsc_registry:attach(Owner, Tcp),
        ok = opendsc_registry:sctp_endpoints(
            Tcp,
            socket,
            [{127, 0, 0, 1}],
            3868,
            [{127, 0, 0, 1}],
            40000,
            undefined
        ),
        ok = opendsc_registry:metadata(Owner, #{
            listener_endpoint => Primary#{addresses => [{127, 0, 0, 2}]},
            local_addresses => [{127, 0, 0, 2}]
        }),
        ?assertEqual(
            3010, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)
        ),
        [Rejected] = [
            Event
         || #{<<"event">> := <<"diameter.peer.admission_rejected">>} = Event <- logs([])
        ],
        ?assertEqual(
            [<<"127.0.0.2">>],
            opendsc_log_test_helpers:field(Rejected, <<"sctp_local_addresses">>)
        )
    end).

configuration_peer(Id, Listener) ->
    #{
        id => Id,
        origin_host => <<Id/binary, ".example.net">>,
        origin_realm => <<"example.net">>,
        direction => inbound,
        transport => tcp,
        address => {127, 0, 0, 1},
        addresses => [{127, 0, 0, 1}],
        local_address => {127, 0, 0, 1},
        local_addresses => [{127, 0, 0, 1}],
        listener_id => Listener
    }.

with_configuration_registry(Peers, Fun) ->
    Catalogue = opendsc_config_test_support:catalogue([
        {<<"tcp-primary">>, tcp, [{127, 0, 0, 1}], 3868},
        {<<"spare">>, tcp, [{127, 0, 0, 1}], 3869}
    ]),
    with_registry_config(
        #{tc_ms => 1000, tw_ms => 6000, listener_catalogue => Catalogue}, Peers, Fun
    ).

configuration_associate(Owner, Tcp, Ref, Metadata, Port) ->
    ok = opendsc_registry:begin_owner(Owner, Ref, accept, Metadata),
    ok = opendsc_registry:attach(Owner, Tcp),
    ok = opendsc_registry:endpoints(Tcp, socket, {127, 0, 0, 1}, Port, {127, 0, 0, 1}, 40000).

with_owned_registry_actor(Fun) ->
    Pid = spawn(fun() ->
        receive
            stop -> ok
        end
    end),
    Monitor = monitor(process, Pid),
    try
        Fun(Pid)
    after
        exit(Pid, kill),
        receive
            {'DOWN', Monitor, process, Pid, _} -> ok
        after 1000 -> error(configuration_registry_actor_not_reaped)
        end
    end.

association_test() ->
    {ok, P} = opendsc_registry:start_link([peer()]),
    try
        Ref = make_ref(),
        ok = opendsc_registry:begin_owner(self(), Ref, accept),
        Tcp = spawn(fun() ->
            receive
                stop -> ok
            end
        end),
        ok = opendsc_registry:endpoints(Tcp, socket, {127, 0, 0, 1}, 3868, {127, 0, 0, 1}, 1234),
        ok = opendsc_registry:attach(self(), Tcp),
        ?assertEqual(ok, opendsc_registry:admit(self(), <<"IN.EXAMPLE.NET">>, <<"example.net">>)),
        ?assertEqual(ok, opendsc_registry:admit(self(), <<"in.example.net">>, <<"example.net">>)),
        Other = spawn(fun() ->
            receive
                stop -> ok
            end
        end),
        ok = opendsc_registry:begin_owner(Other, Ref, accept),
        ok = opendsc_registry:attach(Other, Other),
        ok = opendsc_registry:endpoints(Other, other, {127, 0, 0, 1}, 3868, {127, 0, 0, 1}, 1235),
        ?assertEqual(
            discard, opendsc_registry:admit(Other, <<"in.example.net">>, <<"example.net">>)
        ),
        ?assertEqual(
            3010, opendsc_registry:admit(Other, <<"wrong.example.net">>, <<"example.net">>)
        ),
        Other ! stop,
        Tcp ! stop
    after
        gen_server:stop(P)
    end.

unknown_association_test() ->
    {ok, P} = opendsc_registry:start_link([]),
    try
        ?assertEqual(3010, opendsc_registry:admit(self(), <<"in.example.net">>, <<"example.net">>))
    after
        gen_server:stop(P)
    end.

message_actions_test() ->
    Bin = <<1, 0, 0, 20, 128, 0, 1, 60, 0:96>>,
    ?assertEqual([Bin], opendsc_transport:message(send, Bin)),
    ?assertEqual([Bin], opendsc_transport:message(recv, Bin)),
    ?assertEqual([], opendsc_transport:message(ack, false)),
    ?assertEqual([], opendsc_transport:message(ack, Bin)).

peer() ->
    #{
        id => <<"in">>,
        origin_host => <<"in.example.net">>,
        origin_realm => <<"example.net">>,
        direction => inbound,
        address => {127, 0, 0, 1}
    }.

admission_precedence_test() ->
    In = peer(),
    Out = In#{id => <<"out">>, origin_host => <<"out.example.net">>, direction => outbound},
    lists:foreach(
        fun(Peers) ->
            with_registry(Peers, fun(Owner, Tcp, _) ->
                associate(Owner, Tcp, accept, undefined, {127, 0, 0, 1}),
                ?assertEqual(
                    ok, opendsc_registry:admit(Owner, <<"IN.EXAMPLE.NET">>, <<"EXAMPLE.NET">>)
                ),
                ?assertEqual(
                    3010, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"wrong.net">>)
                ),
                ?assertEqual(
                    3010, opendsc_registry:admit(Owner, <<"out.example.net">>, <<"example.net">>)
                ),
                ?assertEqual(
                    3010, opendsc_registry:admit(Owner, <<"wrong.net">>, <<"example.net">>)
                )
            end)
        end,
        [[In, Out], [Out, In]]
    ).

physical_ownership_test() ->
    with_registry([peer()], fun(Owner, Tcp, Other) ->
        associate(Owner, Tcp, accept, undefined, {127, 0, 0, 1}),
        ?assertEqual(ok, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)),
        exit(Owner, kill),
        await_dead(Owner),
        associate(Other, Other, accept, undefined, {127, 0, 0, 1}),
        ?assertEqual(
            discard, opendsc_registry:admit(Other, <<"in.example.net">>, <<"example.net">>)
        ),
        exit(Tcp, kill),
        await_dead(Tcp),
        ?assertEqual(ok, opendsc_registry:admit(Other, <<"in.example.net">>, <<"example.net">>))
    end).

attachment_first_test() ->
    with_registry([peer()], fun(Owner, Tcp, _) ->
        ok = opendsc_registry:begin_owner(Owner, make_ref(), accept),
        ok = opendsc_registry:attach(Owner, Tcp),
        ok = opendsc_registry:endpoints(Tcp, socket, {127, 0, 0, 1}, 3868, {127, 0, 0, 1}, 1234),
        ?assertEqual(ok, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)),
        ?assertEqual(ok, opendsc_registry:stopping()),
        ?assertEqual(
            discard, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)
        ),
        ?assertEqual({error, stopping}, opendsc_registry:begin_owner(self(), make_ref(), accept))
    end).

observed_outbound_endpoints_test() ->
    lists:foreach(
        fun({Local, Remote, Wildcard}) ->
            lists:foreach(
                fun(Bind) ->
                    Out0 = (peer())#{direction => outbound, address => Remote, port => 3869},
                    Out =
                        case Bind of
                            absent -> Out0;
                            _ -> Out0#{local_address => Bind}
                        end,
                    lists:foreach(
                        fun(Order) ->
                            with_registry([Out], fun(Owner, Tcp, _) ->
                                ok = opendsc_registry:begin_owner(Owner, make_ref(), connect, Out),
                                case Order of
                                    endpoint_first ->
                                        ok = opendsc_registry:endpoints(
                                            Tcp, socket, Local, 45000, Remote, 3869
                                        ),
                                        ok = opendsc_registry:attach(Owner, Tcp);
                                    attachment_first ->
                                        ok = opendsc_registry:attach(Owner, Tcp),
                                        ok = opendsc_registry:endpoints(
                                            Tcp, socket, Local, 45000, Remote, 3869
                                        )
                                end,
                                ?assertEqual(
                                    ok,
                                    opendsc_registry:admit(
                                        Owner, <<"IN.EXAMPLE.NET">>, <<"example.net">>
                                    )
                                ),
                                ok = opendsc_registry:peer_up(Owner),
                                [Up] = [
                                    L
                                 || #{<<"event">> := <<"diameter.peer.up">>} = L <- logs([])
                                ],
                                ?assertEqual(
                                    list_to_binary(inet:ntoa(Local)),
                                    opendsc_log_test_helpers:field(Up, <<"local_address">>)
                                ),
                                ?assertEqual(
                                    45000, opendsc_log_test_helpers:field(Up, <<"local_port">>)
                                ),
                                ?assertEqual(
                                    list_to_binary(inet:ntoa(Remote)),
                                    opendsc_log_test_helpers:field(Up, <<"remote_address">>)
                                ),
                                ?assertEqual(
                                    3869, opendsc_log_test_helpers:field(Up, <<"remote_port">>)
                                ),
                                ?assertEqual(
                                    <<"cea">>,
                                    opendsc_log_test_helpers:field(Up, <<"identity_source">>)
                                ),
                                ?assertEqual(
                                    <<"IN.EXAMPLE.NET">>,
                                    opendsc_log_test_helpers:field(Up, <<"peer_origin_host">>)
                                ),
                                ?assertEqual(
                                    <<"in.example.net">>,
                                    opendsc_log_test_helpers:field(Up, <<"configured_origin_host">>)
                                )
                            end)
                        end,
                        [endpoint_first, attachment_first]
                    )
                end,
                [absent, Local, Wildcard]
            )
        end,
        [
            {{127, 0, 0, 2}, {127, 0, 0, 1}, {0, 0, 0, 0}},
            {{0, 0, 0, 0, 0, 0, 0, 2}, {0, 0, 0, 0, 0, 0, 0, 1}, {0, 0, 0, 0, 0, 0, 0, 0}}
        ]
    ).

disconnect_correlation_test() ->
    with_registry([peer()], fun(Owner, Tcp, _) ->
        associate(Owner, Tcp, accept, undefined, {127, 0, 0, 1}),
        ok = opendsc_registry:disconnect(Tcp, ack, true, 12, 34, 2),
        ok = opendsc_registry:disconnect(Tcp, ack, true, 12, 34, 2),
        ok = opendsc_registry:disconnect(Tcp, recv, false, 12, 35, null),
        ok = opendsc_registry:disconnect(Tcp, recv, false, 12, 34, null),
        exit(Owner, {shutdown, dpa_timeout}),
        await_dead(Owner),
        Tcp ! stop,
        await_dead(Tcp),
        Logs = logs([]),
        ?assertEqual(1, length([L || #{<<"event">> := <<"diameter.peer.dpr_sent">>} = L <- Logs])),
        ?assertEqual([], [L || #{<<"event">> := <<"diameter.peer.dpa_timeout">>} = L <- Logs])
    end).

capabilities_timeout_context_test() ->
    lists:foreach(
        fun({Type, Direction, Message}) ->
            Out = (peer())#{direction => outbound, port => 3869},
            with_registry([Out], fun(Owner, Tcp, _) ->
                Peer =
                    case Type of
                        accept -> undefined;
                        connect -> Out
                    end,
                associate(Owner, Tcp, Type, Peer, {127, 0, 0, 1}),
                exit(Owner, {shutdown, {Message, timeout}}),
                await_dead(Owner),
                [Timeout] = [
                    L
                 || #{<<"event">> := <<"diameter.peer.capx_timeout">>} = L <- logs([])
                ],
                ?assertEqual(Direction, opendsc_log_test_helpers:field(Timeout, <<"direction">>)),
                ?assertEqual(5000, opendsc_log_test_helpers:field(Timeout, <<"deadline_ms">>)),
                ?assertEqual(<<"warning">>, maps:get(<<"level">>, Timeout)),
                ?assertEqual(
                    <<"127.0.0.1">>, opendsc_log_test_helpers:field(Timeout, <<"local_address">>)
                ),
                ?assertEqual(3868, opendsc_log_test_helpers:field(Timeout, <<"local_port">>)),
                ?assertEqual(
                    <<"127.0.0.1">>, opendsc_log_test_helpers:field(Timeout, <<"remote_address">>)
                ),
                ?assertEqual(3869, opendsc_log_test_helpers:field(Timeout, <<"remote_port">>))
            end)
        end,
        [{accept, <<"inbound">>, 'CER'}, {connect, <<"outbound">>, 'CEA'}]
    ).

capabilities_timeout_is_attributed_once_test() ->
    with_registry([peer()], fun(Owner, Tcp, _) ->
        Ref = associate_ref(Owner, Tcp, accept, undefined, {127, 0, 0, 1}),
        Reason = {'CER', timeout},
        ok = opendsc_registry:service_event({closed, Ref, Reason, []}),
        exit(Owner, {shutdown, Reason}),
        await_dead(Owner),
        ?assertEqual(
            1,
            length([L || #{<<"event">> := <<"diameter.peer.capx_timeout">>} = L <- logs([])])
        )
    end).

retry_context_test() ->
    Out = (peer())#{direction => outbound, port => 3869, bind_device => <<"loopback">>},
    with_registry([Out], fun(Owner, Tcp, _) ->
        associate(Owner, Tcp, connect, Out, {127, 0, 0, 1}),
        ok = opendsc_registry:socket_failed(Tcp, econnrefused),
        Owner ! stop,
        await_dead(Owner),
        Logs = logs([]),
        [Failure] = [L || #{<<"event">> := <<"diameter.peer.connect_failed">>} = L <- Logs],
        ?assertEqual(3869, opendsc_log_test_helpers:field(Failure, <<"remote_port">>)),
        ?assertEqual(
            <<"loopback">>, opendsc_log_test_helpers:field(Failure, <<"bound_device">>)
        ),
        [Retry] = [L || #{<<"event">> := <<"diameter.peer.reconnect_scheduled">>} = L <- Logs],
        ?assertEqual(<<"tc">>, opendsc_log_test_helpers:field(Retry, <<"timer_kind">>)),
        ?assertEqual(1000, opendsc_log_test_helpers:field(Retry, <<"delay_min_ms">>)),
        ?assertEqual(1000, opendsc_log_test_helpers:field(Retry, <<"delay_max_ms">>))
    end).

provisional_failure_test() ->
    with_registry([], fun(Owner, Tcp, _) ->
        ok = opendsc_registry:begin_owner(Owner, make_ref(), connect, (peer())#{
            direction => outbound
        }),
        ok = opendsc_registry:socket_failed(Tcp, econnrefused),
        exit(Tcp, kill),
        await_dead(Tcp),
        ok = opendsc_registry:attach(Owner, Tcp),
        Logs = logs([]),
        ?assertEqual(
            1, length([L || #{<<"event">> := <<"diameter.peer.connect_failed">>} = L <- Logs])
        )
    end).

failed_exchange_cleanup_test() ->
    with_registry([peer()], fun(Owner, Tcp, Other) ->
        Ref = associate_ref(Owner, Tcp, accept, undefined, {127, 0, 0, 1}),
        ?assertEqual(ok, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)),
        exit(Owner, {shutdown, failed_exchange}),
        exit(Tcp, kill),
        await_dead(Owner),
        await_dead(Tcp),
        associate(Other, Other, accept, undefined, {127, 0, 0, 1}),
        ?assertEqual(ok, opendsc_registry:admit(Other, <<"in.example.net">>, <<"example.net">>)),
        ok = opendsc_registry:service_event({closed, Ref, {capabilities, 5010}, []}),
        timer:sleep(1100),
        ?assertEqual(#{}, opendsc_registry:routing_context(Owner)),
        ?assertEqual(ok, opendsc_registry:admit(Other, <<"in.example.net">>, <<"example.net">>)),
        #{reservations := Rs} = sys:get_state(opendsc_registry),
        ?assertMatch(#{<<"in">> := #{owner := Other}}, Rs)
    end).

split_identity_and_suspect_test() ->
    A = peer(),
    B = A#{id => <<"other">>, origin_host => <<"other.net">>, origin_realm => <<"other.net">>},
    with_registry([A, B], fun(Owner, Tcp, Other) ->
        associate(Owner, Tcp, accept, undefined, {127, 0, 0, 1}),
        ?assertEqual(3010, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"other.net">>)),
        ?assertEqual(ok, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)),
        ok = opendsc_registry:service_event({watchdog, make_ref(), Owner, {okay, suspect}, []}),
        associate(Other, Other, accept, undefined, {127, 0, 0, 1}),
        ?assertEqual(
            discard, opendsc_registry:admit(Other, <<"in.example.net">>, <<"example.net">>)
        )
    end).

send_failure_and_timeout_test() ->
    with_registry([peer()], fun(Owner, Tcp, _) ->
        associate(Owner, Tcp, accept, undefined, {127, 0, 0, 1}),
        Dpr = <<1, 0, 0, 20, 128, 0, 1, 60, 0:96>>,
        ?assertEqual([Dpr], opendsc_transport:message(send, Dpr)),
        ?assertEqual([], opendsc_transport:message(ack, false)),
        ?assertEqual([], logs([])),
        ok = opendsc_registry:disconnect(Tcp, ack, true, 12, 34, 2),
        ok = opendsc_registry:disconnect(Tcp, recv, false, 12, 35, null),
        exit(Owner, {shutdown, dpa_timeout}),
        await_dead(Owner),
        Tcp ! stop,
        await_dead(Tcp),
        Logs = logs([]),
        ?assertEqual(1, length([L || #{<<"event">> := <<"diameter.peer.dpr_sent">>} = L <- Logs])),
        ?assertEqual(
            1, length([L || #{<<"event">> := <<"diameter.peer.dpa_timeout">>} = L <- Logs])
        )
    end).

incoming_grace_test() ->
    with_registry([peer()], fun(Owner, Tcp, _) ->
        associate(Owner, Tcp, accept, undefined, {127, 0, 0, 1}),
        ok = opendsc_registry:disconnect(Tcp, recv, true, 12, 34, 1),
        exit(Owner, {shutdown, dpa_timeout}),
        await_dead(Owner),
        Logs = logs([]),
        ?assertEqual([], [L || #{<<"event">> := <<"diameter.peer.dpa_timeout">>} = L <- Logs])
    end).

terminal_join_test() ->
    with_registry([], fun(Owner, Tcp, _) ->
        associate(Owner, Tcp, accept, undefined, {127, 0, 0, 1}),
        ok = opendsc_registry:stopping(),
        ?assertEqual(
            {error, terminal_join_timeout},
            opendsc_registry:await_terminal(erlang:monotonic_time(millisecond) + 30)
        ),
        Owner ! stop,
        Tcp ! stop,
        ?assertEqual(ok, opendsc_registry:await_terminal(erlang:monotonic_time(millisecond) + 1000))
    end).

subscription_join_test() ->
    with_registry([], fun(Owner, Tcp, _) ->
        associate(Owner, Tcp, accept, undefined, {127, 0, 0, 1}),
        ok = opendsc_registry:service_event(start),
        ok = opendsc_registry:stopping(),
        Owner ! stop,
        Tcp ! stop,
        await_dead(Owner),
        await_dead(Tcp),
        ?assertEqual(
            {error, terminal_join_timeout},
            opendsc_registry:await_terminal(erlang:monotonic_time(millisecond) + 30)
        ),
        Parent = self(),
        spawn(fun() ->
            Parent !
                {joined,
                    opendsc_registry:await_terminal(
                        erlang:monotonic_time(millisecond) + 1000
                    )}
        end),
        ok = opendsc_registry:service_event(stop),
        receive
            {joined, Result} -> ?assertEqual(ok, Result)
        after 1000 -> ?assert(false)
        end
    end).

stale_monitor_test() ->
    with_registry([peer()], fun(Owner, Tcp, _) ->
        associate(Owner, Tcp, accept, undefined, {127, 0, 0, 1}),
        ?assertEqual(ok, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)),
        opendsc_registry ! {'DOWN', make_ref(), process, Owner, killed},
        #{monitors := Ms, reservations := Rs} = sys:get_state(opendsc_registry),
        ?assert(maps:is_key(Owner, Ms)),
        ?assertMatch(#{<<"in">> := #{owner := Owner}}, Rs),
        ?assertEqual(
            [],
            [
                E
             || E <- logs([]),
                maps:get(<<"event">>, E, null) =:= <<"diameter.realm.unreachable">>
            ]
        )
    end).

delayed_terminal_context_test_() ->
    {timeout, 15, fun delayed_terminal_context/0}.

delayed_terminal_context() ->
    with_registry([peer()], fun(Owner, Tcp, _) ->
        associate(Owner, Tcp, accept, undefined, {127, 0, 0, 1}),
        ok = opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>),
        ok = opendsc_registry:peer_up(Owner),
        _ = logs([]),
        exit(Owner, kill),
        exit(Tcp, kill),
        await_dead(Owner),
        await_dead(Tcp),
        timer:sleep(1100),
        Ref = make_ref(),
        ok = opendsc_registry:service_event({watchdog, Ref, Owner, {okay, suspect}, []}),
        ok = opendsc_registry:service_event({watchdog, Ref, Owner, {suspect, down}, []}),
        Logs = logs([]),
        Watchdogs = [L || #{<<"event">> := <<"diameter.peer.watchdog">>} = L <- Logs],
        ?assertEqual(2, length(Watchdogs)),
        lists:foreach(
            fun(L) ->
                ?assertEqual(<<"in">>, opendsc_log_test_helpers:field(L, <<"peer_id">>)),
                ?assertEqual(
                    <<"127.0.0.1">>, opendsc_log_test_helpers:field(L, <<"remote_address">>)
                )
            end,
            Watchdogs
        ),
        timer:sleep(1100),
        ?assertEqual(#{}, opendsc_registry:routing_context(Owner))
    end).

reordered_lifecycle_test() ->
    lists:foreach(
        fun(Order) ->
            Out = (peer())#{direction => outbound, port => 3869},
            with_registry([Out], fun(Owner, Tcp, _) ->
                associate(Owner, Tcp, connect, Out, {127, 0, 0, 1}),
                ok = opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>),
                _ = logs([]),
                Ref = make_ref(),
                case Order of
                    terminal_first ->
                        exit(Owner, kill),
                        exit(Tcp, kill),
                        await_dead(Owner),
                        await_dead(Tcp);
                    subscription_first ->
                        ok
                end,
                ok = opendsc_registry:peer_up(Owner),
                ok = opendsc_registry:peer_up(Owner),
                ok = opendsc_registry:service_event({watchdog, Ref, Owner, {okay, down}, []}),
                ok = opendsc_registry:service_event({watchdog, Ref, Owner, {okay, down}, []}),
                case Order of
                    subscription_first ->
                        exit(Owner, kill),
                        exit(Tcp, kill),
                        await_dead(Owner),
                        await_dead(Tcp);
                    terminal_first ->
                        ok
                end,
                Logs = logs([]),
                [Up] = [L || #{<<"event">> := <<"diameter.peer.up">>} = L <- Logs],
                [Down] = [L || #{<<"event">> := <<"diameter.peer.down">>} = L <- Logs],
                [Retry] = [
                    L
                 || #{<<"event">> := <<"diameter.peer.reconnect_scheduled">>} = L <- Logs
                ],
                ?assertEqual(<<"in">>, opendsc_log_test_helpers:field(Up, <<"peer_id">>)),
                ?assertEqual(<<"in">>, opendsc_log_test_helpers:field(Down, <<"peer_id">>)),
                ?assertEqual(<<"tw">>, opendsc_log_test_helpers:field(Retry, <<"timer_kind">>)),
                ?assertEqual(
                    1, length([L || #{<<"event">> := <<"diameter.peer.watchdog">>} = L <- Logs])
                )
            end)
        end,
        [terminal_first, subscription_first]
    ).

late_disconnect_observation_test_() ->
    {timeout, 20, fun late_disconnect_observation/0}.

late_disconnect_observation() ->
    lists:foreach(
        fun(Matching) ->
            with_registry([peer()], fun(Owner, Tcp, _) ->
                associate(Owner, Tcp, accept, undefined, {127, 0, 0, 1}),
                ok = opendsc_registry:disconnect(Tcp, ack, true, 12, 34, 2),
                exit(Owner, {shutdown, dpa_timeout}),
                await_dead(Owner),
                Before = logs([]),
                ?assertEqual([], [
                    L
                 || #{<<"event">> := <<"diameter.peer.dpa_timeout">>} = L <- Before
                ]),
                End =
                    case Matching of
                        true -> 34;
                        false -> 35
                    end,
                ok = opendsc_registry:disconnect(Tcp, recv, false, 12, End, null),
                Tcp ! stop,
                await_dead(Tcp),
                After = logs([]),
                Count =
                    case Matching of
                        true -> 0;
                        false -> 1
                    end,
                ?assertEqual(
                    Count,
                    length([L || #{<<"event">> := <<"diameter.peer.dpa_timeout">>} = L <- After])
                )
            end)
        end,
        [true, false]
    ).

suspect_disconnect_cleanup_test_() ->
    {timeout, 20, fun suspect_disconnect_cleanup/0}.

suspect_disconnect_cleanup() ->
    lists:foreach(
        fun(Order) ->
            with_registry([peer()], fun(Owner, Tcp, _) ->
                associate(Owner, Tcp, accept, undefined, {127, 0, 0, 1}),
                ok = opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>),
                ok = opendsc_registry:peer_up(Owner),
                ok = opendsc_registry:disconnect(Tcp, recv, true, 12, 34, 1),
                Ref = make_ref(),
                case Order of
                    subscription_first ->
                        ok = opendsc_registry:service_event(
                            {watchdog, Ref, Owner, {okay, suspect}, []}
                        );
                    terminal_first ->
                        ok
                end,
                exit(Owner, {shutdown, dpa_timeout}),
                Tcp ! stop,
                await_dead(Owner),
                await_dead(Tcp),
                case Order of
                    terminal_first ->
                        ok = opendsc_registry:service_event(
                            {watchdog, Ref, Owner, {okay, suspect}, []}
                        );
                    subscription_first ->
                        ok
                end,
                timer:sleep(1100),
                ?assertMatch(#{peer_id := <<"in">>}, opendsc_registry:routing_context(Owner)),
                ok = opendsc_registry:service_event({watchdog, Ref, Owner, {suspect, down}, []}),
                Logs = logs([]),
                [Down] = [L || #{<<"event">> := <<"diameter.peer.down">>} = L <- Logs],
                ?assertEqual(
                    <<"suspect">>, opendsc_log_test_helpers:field(Down, <<"previous_state">>)
                ),
                ?assertEqual([], [
                    L
                 || #{<<"event">> := <<"diameter.peer.dpa_timeout">>} = L <- Logs
                ]),
                timer:sleep(1100),
                ?assertEqual(#{}, opendsc_registry:routing_context(Owner))
            end)
        end,
        [subscription_first, terminal_first]
    ).

concurrent_reservation_test() ->
    with_registry([peer()], fun(_, _, _) ->
        Parent = self(),
        Owners = [
            spawn(fun() ->
                Pid = self(),
                associate(Pid, Pid, accept, undefined, {127, 0, 0, 1}),
                Parent ! {ready, Pid},
                receive
                    reserve ->
                        Result = opendsc_registry:admit(
                            Pid, <<"in.example.net">>, <<"example.net">>
                        ),
                        Parent ! {reserved, Pid, Result},
                        receive
                            stop -> ok
                        end
                end
            end)
         || _ <- lists:seq(1, 16)
        ],
        try
            lists:foreach(
                fun(Pid) ->
                    receive
                        {ready, Pid} -> ok
                    after 1000 -> ?assert(false)
                    end
                end,
                Owners
            ),
            lists:foreach(fun(Pid) -> Pid ! reserve end, Owners),
            Results = [
                receive
                    {reserved, Pid, Result} -> Result
                after 1000 -> ?assert(false)
                end
             || Pid <- Owners
            ],
            ?assertEqual(1, length([ok || ok <- Results])),
            ?assertEqual(15, length([discard || discard <- Results]))
        after
            lists:foreach(fun(Pid) -> exit(Pid, kill) end, Owners)
        end
    end).

associate(Owner, Tcp, Type, Peer, Address) ->
    _ = associate_ref(Owner, Tcp, Type, Peer, Address),
    ok.

associate_ref(Owner, Tcp, Type, Peer, Address) ->
    Ref = make_ref(),
    ok = opendsc_registry:begin_owner(Owner, Ref, Type, Peer),
    ok = opendsc_registry:endpoints(Tcp, socket, Address, 3868, Address, 3869),
    ok = opendsc_registry:attach(Owner, Tcp),
    Ref.
with_registry(Peers, Fun) ->
    with_registry_config(#{tc_ms => 1000, tw_ms => 6000}, Peers, Fun).

duplicate_rejection_raises_minor_alarm_until_quiet_test_() ->
    case os:type() of
        {unix, linux} -> {timeout, 10, fun duplicate_rejection_raises_minor_alarm_until_quiet/0};
        _ -> []
    end.

duplicate_rejection_raises_minor_alarm_until_quiet() ->
    {ok, _} = application:ensure_all_started(sasl),
    Peer = peer(),
    AlarmConfig = #{
        alarm_history_limit => 10,
        alarm_startup_grace_ms => 100,
        alarm_raise_debounce_ms => 0,
        alarm_clear_debounce_ms => 0,
        alarm_duplicate_quiet_ms => 250,
        routes => [],
        environment_discovery => false,
        environment_disk_discovery => false
    },
    {ok, AlarmSup} = opendsc_alarm_sup:start_test_link(AlarmConfig, [Peer]),
    try
        Config = #{
            tc_ms => 1000,
            tw_ms => 6000,
            alarm_startup_grace_ms => 100,
            alarm_raise_debounce_ms => 0,
            alarm_clear_debounce_ms => 0,
            alarm_duplicate_quiet_ms => 250
        },
        with_registry_config(Config, [Peer], fun(Owner, Tcp, Other) ->
            associate(Owner, Tcp, accept, undefined, {127, 0, 0, 1}),
            ?assertEqual(
                ok, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)
            ),
            ok = opendsc_registry:peer_up(Owner),
            associate(Other, Other, accept, undefined, {127, 0, 0, 1}),
            ?assertEqual(
                discard, opendsc_registry:admit(Other, <<"in.example.net">>, <<"example.net">>)
            ),
            wait_for_alarm(duplicate_peer_connection, 100),
            [Duplicate] = [
                Alarm
             || #{key := {duplicate_peer_connection, {peer, <<"in">>}}} = Alarm <-
                    opendsc_alarm:active()
            ],
            ?assertEqual(minor, maps:get(severity, Duplicate)),
            timer:sleep(150),
            ?assertEqual(
                discard, opendsc_registry:admit(Other, <<"in.example.net">>, <<"example.net">>)
            ),
            timer:sleep(150),
            ?assertMatch([_], opendsc_alarm:active()),
            wait_for_alarm_clear(duplicate_peer_connection, 100)
        end)
    after
        unlink(AlarmSup),
        Monitor = monitor(process, AlarmSup),
        exit(AlarmSup, shutdown),
        receive
            {'DOWN', Monitor, process, AlarmSup, _} -> ok
        after 1000 -> error(alarm_supervisor_shutdown_timeout)
        end
    end.

peer_and_realm_alarm_recover_with_registry_state_test_() ->
    case os:type() of
        {unix, linux} -> {timeout, 10, fun peer_and_realm_alarm_recover_with_registry_state/0};
        _ -> []
    end.

capabilities_rejection_raises_configured_peer_alarm_test_() ->
    case os:type() of
        {unix, linux} ->
            {timeout, 10, fun capabilities_rejection_raises_configured_peer_alarm/0};
        _ ->
            []
    end.

capabilities_rejection_raises_configured_peer_alarm() ->
    {ok, _} = application:ensure_all_started(sasl),
    Peer = peer(),
    AlarmConfig = #{
        alarm_history_limit => 10,
        alarm_startup_grace_ms => 0,
        alarm_raise_debounce_ms => 0,
        alarm_clear_debounce_ms => 0,
        alarm_duplicate_quiet_ms => 250,
        routes => [],
        environment_discovery => false,
        environment_disk_discovery => false
    },
    {ok, AlarmSup} = opendsc_alarm_sup:start_test_link(AlarmConfig, [Peer]),
    try
        Config = #{
            tc_ms => 1000,
            tw_ms => 6000,
            alarm_startup_grace_ms => 0,
            alarm_raise_debounce_ms => 0,
            alarm_clear_debounce_ms => 0,
            alarm_duplicate_quiet_ms => 250
        },
        with_registry_config(Config, [Peer], fun(Owner, Tcp, _) ->
            Ref = associate_ref(Owner, Tcp, accept, undefined, {127, 0, 0, 1}),
            ?assertEqual(
                ok, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)
            ),
            wait_for_alarm(peer_down, 100),
            ok = opendsc_registry:peer_up(Owner),
            wait_for_alarm_clear(peer_down, 100),
            ok = opendsc_registry:service_event(
                {closed, Ref, {'CER', 5010, undefined, undefined}, {listen, []}}
            ),
            wait_for_alarm(capabilities_exchange_failed, 100),
            ?assert(
                lists:any(
                    fun
                        (#{key := {capabilities_exchange_failed, {peer, <<"in">>}}}) -> true;
                        (_) -> false
                    end,
                    opendsc_alarm:active()
                )
            ),
            ok = opendsc_registry:peer_up(Owner),
            wait_for_alarm_clear(capabilities_exchange_failed, 100)
        end)
    after
        unlink(AlarmSup),
        Monitor = monitor(process, AlarmSup),
        exit(AlarmSup, shutdown),
        receive
            {'DOWN', Monitor, process, AlarmSup, _} -> ok
        after 1000 -> error(alarm_supervisor_shutdown_timeout)
        end
    end.

unattributed_capabilities_rejection_is_diagnosed_test() ->
    with_registry([peer()], fun(Owner, Tcp, _) ->
        Ref = associate_ref(Owner, Tcp, accept, undefined, {127, 0, 0, 1}),
        ok = opendsc_registry:service_event(
            {closed, Ref, {'CER', 5010, undefined, undefined}, {listen, []}}
        ),
        Event = await_log_event(<<"diameter.integration.error">>, 1000),
        ?assertEqual(
            <<"unattributed_capabilities_failure">>,
            opendsc_log_test_helpers:field(Event, <<"reason">>)
        )
    end).

peer_and_realm_alarm_on_terminal_lifecycle_test_() ->
    case os:type() of
        {unix, linux} ->
            {timeout, 10, fun peer_and_realm_alarm_on_terminal_lifecycle/0};
        _ ->
            []
    end.

late_owner_down_does_not_demote_reconnected_peer_test_() ->
    case os:type() of
        {unix, linux} ->
            {timeout, 10, fun late_owner_down_does_not_demote_reconnected_peer/0};
        _ ->
            []
    end.

late_owner_down_does_not_demote_reconnected_peer() ->
    {ok, _} = application:ensure_all_started(sasl),
    Peer = (peer())#{id => <<"out">>, direction => outbound, port => 3869},
    Config = #{
        alarm_history_limit => 10,
        alarm_startup_grace_ms => 0,
        alarm_raise_debounce_ms => 0,
        alarm_clear_debounce_ms => 0,
        alarm_duplicate_quiet_ms => 250,
        routes => [#{realm => <<"home.example.net">>, peer_id => <<"out">>}],
        environment_discovery => false,
        environment_disk_discovery => false
    },
    {ok, AlarmSup} = opendsc_alarm_sup:start_test_link(Config, [Peer]),
    try
        with_registry_config(Config, [Peer], fun(Old, Tcp, New) ->
            associate(Old, Tcp, connect, Peer, {127, 0, 0, 1}),
            ?assertEqual(ok, opendsc_registry:admit(Old, <<"in.example.net">>, <<"example.net">>)),
            ok = opendsc_registry:peer_up(Old),
            associate(New, New, connect, Peer, {127, 0, 0, 1}),
            ?assertEqual(ok, opendsc_registry:admit(New, <<"in.example.net">>, <<"example.net">>)),
            ok = opendsc_registry:peer_up(New),
            wait_for_alarm_clear(peer_down, 100),
            wait_for_alarm_clear(realm_unreachable, 100),
            ok = opendsc_registry:service_event({peer_down, Old}),
            ?assertEqual([], opendsc_alarm:active()),
            ok = opendsc_registry:service_event({peer_down, New}),
            wait_for_alarm(peer_down, 100),
            wait_for_alarm(realm_unreachable, 100)
        end)
    after
        unlink(AlarmSup),
        Monitor = monitor(process, AlarmSup),
        exit(AlarmSup, shutdown),
        receive
            {'DOWN', Monitor, process, AlarmSup, _} -> ok
        after 1000 -> error(alarm_supervisor_shutdown_timeout)
        end
    end.

peer_and_realm_alarm_on_terminal_lifecycle() ->
    {ok, _} = application:ensure_all_started(sasl),
    Peer = (peer())#{id => <<"out">>, direction => outbound, port => 3869},
    Route = #{realm => <<"home.example.net">>, peer_id => <<"out">>},
    AlarmConfig = #{
        alarm_history_limit => 10,
        alarm_startup_grace_ms => 0,
        alarm_raise_debounce_ms => 0,
        alarm_clear_debounce_ms => 0,
        alarm_duplicate_quiet_ms => 250,
        routes => [Route],
        environment_discovery => false,
        environment_disk_discovery => false
    },
    {ok, AlarmSup} = opendsc_alarm_sup:start_test_link(AlarmConfig, [Peer]),
    try
        Config = #{
            tc_ms => 1000,
            tw_ms => 6000,
            alarm_startup_grace_ms => 0,
            alarm_raise_debounce_ms => 0,
            alarm_clear_debounce_ms => 0,
            alarm_duplicate_quiet_ms => 250,
            routes => [Route]
        },
        with_registry_config(Config, [Peer], fun(Owner, Tcp, _) ->
            associate(Owner, Tcp, connect, Peer, {127, 0, 0, 1}),
            ?assertEqual(
                ok, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)
            ),
            wait_for_alarm(peer_down, 100),
            wait_for_alarm(realm_unreachable, 100),
            ok = opendsc_registry:peer_up(Owner),
            wait_for_alarm_clear(peer_down, 100),
            wait_for_alarm_clear(realm_unreachable, 100),
            ok = opendsc_registry:service_event(stop),
            wait_for_alarm(peer_down, 100),
            wait_for_alarm(realm_unreachable, 100),
            ok = opendsc_registry:service_event(start),
            ok = opendsc_registry:peer_up(Owner),
            wait_for_alarm_clear(peer_down, 100),
            wait_for_alarm_clear(realm_unreachable, 100),
            CallbackState = make_ref(),
            ?assertEqual(
                CallbackState,
                opendsc_diameter_cb:peer_down(test_service, {Owner, []}, CallbackState)
            ),
            wait_for_alarm(peer_down, 100),
            wait_for_alarm(realm_unreachable, 100),
            ok = opendsc_registry:peer_up(Owner),
            wait_for_alarm_clear(peer_down, 100),
            wait_for_alarm_clear(realm_unreachable, 100),
            exit(Owner, kill),
            await_dead(Owner),
            wait_for_alarm(peer_down, 100),
            wait_for_alarm(realm_unreachable, 100)
        end)
    after
        unlink(AlarmSup),
        Monitor = monitor(process, AlarmSup),
        exit(AlarmSup, shutdown),
        receive
            {'DOWN', Monitor, process, AlarmSup, _} -> ok
        after 1000 -> error(alarm_supervisor_shutdown_timeout)
        end
    end.

peer_and_realm_alarm_recover_with_registry_state() ->
    {ok, _} = application:ensure_all_started(sasl),
    Peer = (peer())#{id => <<"out">>, direction => outbound, port => 3869},
    Route = #{realm => <<"home.example.net">>, peer_id => <<"out">>},
    AlarmConfig = #{
        alarm_history_limit => 10,
        alarm_startup_grace_ms => 50,
        alarm_raise_debounce_ms => 0,
        alarm_clear_debounce_ms => 0,
        alarm_duplicate_quiet_ms => 250,
        routes => [Route],
        environment_discovery => false,
        environment_disk_discovery => false
    },
    {ok, AlarmSup} = opendsc_alarm_sup:start_test_link(AlarmConfig, [Peer]),
    try
        Config = #{
            tc_ms => 1000,
            tw_ms => 6000,
            alarm_startup_grace_ms => 50,
            alarm_raise_debounce_ms => 0,
            alarm_clear_debounce_ms => 0,
            alarm_duplicate_quiet_ms => 250,
            routes => [Route]
        },
        with_registry_config(Config, [Peer], fun(Owner, Tcp, _) ->
            associate(Owner, Tcp, connect, Peer, {127, 0, 0, 1}),
            ?assertEqual(
                ok, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)
            ),
            ok = opendsc_registry:peer_up(Owner),
            ok = opendsc_registry:service_event(
                {watchdog, make_ref(), Owner, {okay, down}, []}
            ),
            wait_for_alarm(peer_down, 100),
            wait_for_alarm(realm_unreachable, 100),
            ?assert(
                lists:all(
                    fun(#{severity := Severity}) ->
                        Severity =:= major orelse Severity =:= critical
                    end,
                    opendsc_alarm:active()
                )
            ),
            ok = opendsc_registry:peer_up(Owner),
            wait_for_alarm_clear(peer_down, 100),
            wait_for_alarm_clear(realm_unreachable, 100)
        end)
    after
        unlink(AlarmSup),
        Monitor = monitor(process, AlarmSup),
        exit(AlarmSup, shutdown),
        receive
            {'DOWN', Monitor, process, AlarmSup, _} -> ok
        after 1000 -> error(alarm_supervisor_shutdown_timeout)
        end
    end.

route_outage_transition_test() ->
    Out = (peer())#{id => <<"out">>, direction => outbound, port => 3869},
    Config = #{
        origin_host => <<"relay.example.net">>,
        origin_realm => <<"example.net">>,
        tc_ms => 1000,
        tw_ms => 6000,
        routes => [#{realm => <<"home.example.net">>, peer_id => <<"out">>}]
    },
    with_registry_config(Config, [Out], fun(Owner, Tcp, Other) ->
        associate(Owner, Tcp, connect, Out, {127, 0, 0, 1}),
        ?assertEqual(ok, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)),
        ok = opendsc_registry:peer_up(Owner),
        Ref = make_ref(),
        ok = opendsc_registry:service_event({watchdog, Ref, Owner, {okay, down}, []}),
        ok = opendsc_registry:service_event({watchdog, Ref, Owner, {down, down}, []}),
        Unavailable = await_log_event(<<"diameter.realm.unreachable">>, 2000),
        ?assertEqual(
            <<"home.example.net">>,
            maps:get(<<"destination_realm">>, maps:get(<<"msg">>, Unavailable))
        ),
        ?assertEqual(
            [<<"home.example.net">>],
            maps:get(<<"realms_without_route">>, maps:get(<<"impact">>, Unavailable))
        ),
        associate(Other, Other, connect, Out, {127, 0, 0, 1}),
        ?assertEqual(ok, opendsc_registry:admit(Other, <<"in.example.net">>, <<"example.net">>)),
        ok = opendsc_registry:peer_up(Other),
        Ref2 = make_ref(),
        ok = opendsc_registry:service_event({watchdog, Ref2, Other, {okay, down}, []}),
        ok = opendsc_registry:service_event({watchdog, Ref2, Other, {down, down}, []}),
        _ = await_log_event(<<"diameter.realm.unreachable">>, 2000),
        ?assertEqual(
            [],
            [
                E
             || E <- logs([]),
                maps:get(<<"event">>, E, null) =:= <<"diameter.realm.unreachable">>
            ]
        )
    end).

route_never_usable_test() ->
    Out = (peer())#{id => <<"out">>, direction => outbound, port => 3869},
    Config = #{
        tc_ms => 1000,
        tw_ms => 6000,
        routes => [#{realm => <<"home.example.net">>, peer_id => <<"out">>}]
    },
    with_registry_config(Config, [Out], fun(Owner, Tcp, _) ->
        associate(Owner, Tcp, connect, Out, {127, 0, 0, 1}),
        ?assertEqual(ok, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)),
        ok = opendsc_registry:service_event(
            {watchdog, make_ref(), Owner, {initial, down}, []}
        ),
        ?assertEqual(
            [],
            [
                E
             || E <- logs([]),
                maps:get(<<"event">>, E, null) =:= <<"diameter.realm.unreachable">>
            ]
        )
    end).

with_registry_config(Config, Peers, Fun) ->
    Old = logger:get_primary_config(),
    ok = logger:set_primary_config(level, all),
    ok = logger:add_handler(
        opendsc_registry_capture,
        opendsc_capture_handler,
        #{level => all, config => #{owner => self()}}
    ),
    {ok, R} = opendsc_registry:start_link({Config, Peers}),
    Pids = [
        spawn(fun() ->
            receive
                stop -> ok
            end
        end)
     || _ <- [1, 2, 3]
    ],
    try
        apply(Fun, Pids)
    after
        lists:foreach(fun(Pid) -> exit(Pid, kill) end, Pids),
        gen_server:stop(R, normal, 15000),
        logger:remove_handler(opendsc_registry_capture),
        logger:set_primary_config(level, maps:get(level, Old)),
        logs([])
    end.
await_dead(Pid) ->
    M = monitor(process, Pid),
    receive
        {'DOWN', M, process, Pid, _} -> ok
    after 1000 -> ?assert(false)
    end,
    _ = sys:get_state(opendsc_registry),
    ok.
logs(Acc) ->
    receive
        {json_log, Bin} -> logs([json:decode(Bin) | Acc])
    after 100 -> lists:reverse(Acc)
    end.

await_log_event(Name, Timeout) ->
    receive
        {json_log, Bin} ->
            Event = json:decode(Bin),
            case maps:get(<<"event">>, Event, null) of
                Name -> Event;
                _ -> await_log_event(Name, Timeout)
            end
    after Timeout ->
        ?assert(false)
    end.

wait_for_alarm(Type, Attempts) when Attempts > 0 ->
    case
        lists:any(
            fun(#{key := {CurrentType, _}}) -> CurrentType =:= Type end,
            opendsc_alarm:active()
        )
    of
        true ->
            ok;
        false ->
            timer:sleep(10),
            wait_for_alarm(Type, Attempts - 1)
    end;
wait_for_alarm(_, 0) ->
    error(alarm_raise_timeout).

wait_for_alarm_clear(Type, Attempts) when Attempts > 0 ->
    case
        lists:any(
            fun(#{key := {CurrentType, _}}) -> CurrentType =:= Type end,
            opendsc_alarm:active()
        )
    of
        false ->
            ok;
        true ->
            timer:sleep(10),
            wait_for_alarm_clear(Type, Attempts - 1)
    end;
wait_for_alarm_clear(_, 0) ->
    error(alarm_clear_timeout).

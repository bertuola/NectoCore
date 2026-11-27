-module(opendsc_doic_registry_tests).

-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").
-export([with_publication_registry/2, config_call/2]).

unavailable_registry_is_explicit_test() ->
    ?assertEqual(undefined, whereis(opendsc_registry)),
    ?assertEqual({error, unavailable}, opendsc_registry:doic_publication_status()),
    ?assertEqual(
        {error, unavailable}, opendsc_registry:begin_doic_publication(make_ref(), 1)
    ),
    ?assertEqual(
        {error, unavailable}, opendsc_registry:end_doic_publication(make_ref(), 1)
    ),
    ?assertEqual(
        {error, unavailable}, opendsc_registry:doic_apply(self(), <<"peer">>, #{}, #{})
    ),
    ?assertEqual(
        {error, unavailable}, opendsc_registry:doic_lookup(1, host, <<"peer.example.net">>)
    ),
    ?assertEqual(
        {error, unavailable}, opendsc_registry:doic_route_conditions(self(), <<"peer">>, #{})
    ),
    ?assertEqual(
        {error, unavailable}, opendsc_registry:doic_candidate_conditions([], #{})
    ).

unavailable_registry_preserves_correlated_answer_test() ->
    ?assertEqual(undefined, whereis(opendsc_registry)),
    assert_correlated_answer_preserved().

unavailable_diagnostics_preserve_selected_peer_context_test() ->
    ?assertEqual(undefined, whereis(opendsc_registry)),
    Handler = opendsc_doic_failure_capture,
    ok = logger:add_handler(Handler, opendsc_capture_handler, #{
        level => all, config => #{owner => self()}
    }),
    try
        Owner = self(),
        Peer = <<"peer.example.net">>,
        Context = #{
            selected => {Owner, <<"peer">>},
            doic_peer_context => {Owner, <<"peer">>, #{
                origin_host => <<"agent.example.net">>,
                origin_realm => <<"example.net">>,
                peer_id => <<"peer">>,
                peer_origin_host => Peer,
                peer_origin_realm => <<"example.net">>,
                identity_source => cea,
                role => initiator,
                transport_protocol => tcp,
                local_address => {127, 0, 0, 1},
                local_port => 3868,
                remote_address => {127, 0, 0, 2},
                remote_port => 3869,
                payload => <<"sensitive-payload">>
            }},
            fields => #{application_id => 16777251},
            doic_transaction => #{
                upstream => #{doic => false, peer_report => false},
                local_identity => <<"agent.example.net">>
            }
        },
        Packet = doic_answer(16777251, Peer, 1),
        Caps = #diameter_caps{origin_host = {<<"agent.example.net">>, Peer}},
        ?assertMatch(
            #diameter_packet{},
            opendsc_diameter_cb:test_process_validated_doic_answer(
                {doic_correlated_answer, Packet, Owner, Caps}, Context
            )
        ),
        Events = collect_doic_failure_events([]),
        Integration = [
            Event
         || Event <- Events,
            maps:get(<<"event">>, Event) =:= <<"diameter.integration.error">>
        ],
        ?assert(length(Integration) >= 2),
        lists:foreach(
            fun(Event) ->
                ?assertMatch(
                    #{<<"origin_host">> := <<"agent.example.net">>}, maps:get(<<"local">>, Event)
                ),
                ?assertMatch(
                    #{
                        <<"id">> := <<"peer">>,
                        <<"origin_host">> := Peer,
                        <<"origin_realm">> := <<"example.net">>,
                        <<"identity_source">> := <<"cea">>,
                        <<"role">> := <<"initiator">>
                    },
                    maps:get(<<"peer">>, Event)
                ),
                ?assertMatch(
                    #{
                        <<"protocol">> := <<"tcp">>,
                        <<"local_address">> := <<"127.0.0.1">>,
                        <<"local_port">> := 3868,
                        <<"remote_address">> := <<"127.0.0.2">>,
                        <<"remote_port">> := 3869
                    },
                    maps:get(<<"transport">>, Event)
                ),
                ?assertEqual(nomatch, binary:match(term_to_binary(Event), <<"sensitive-payload">>))
            end,
            Integration
        )
    after
        ok = logger:remove_handler(Handler)
    end.

collect_doic_failure_events(Events) ->
    receive
        {json_log, Data} -> collect_doic_failure_events([json:decode(Data) | Events])
    after 100 ->
        Events
    end.

different_source_never_uses_selected_peer_context_test() ->
    Handler = opendsc_doic_mismatch_capture,
    ok = logger:add_handler(Handler, opendsc_capture_handler, #{
        level => all, config => #{owner => self()}
    }),
    try
        SelectedOwner = remote_fixture_pid(),
        Context = #{
            selected => {SelectedOwner, <<"selected-peer">>},
            doic_peer_context => {SelectedOwner, <<"selected-peer">>, #{
                peer_id => <<"selected-peer">>
            }},
            doic_transaction => #{
                upstream => undefined, local_identity => <<"agent.example.net">>
            }
        },
        Packet = doic_answer(16777251, <<"other.example.net">>, 1),
        ?assertEqual(
            Packet,
            opendsc_diameter_cb:test_process_validated_doic_answer(
                {doic_correlated_answer, Packet, self(), #diameter_caps{}}, Context
            )
        ),
        Events = collect_doic_failure_events([]),
        [Event] = [
            E
         || E <- Events,
            maps:get(<<"event">>, E) =:= <<"diameter.integration.error">>
        ],
        ?assertEqual(null, maps:get(<<"id">>, maps:get(<<"peer">>, Event)))
    after
        ok = logger:remove_handler(Handler)
    end.

uncertain_registry_preserves_correlated_answer_test() ->
    ?assertEqual(undefined, whereis(opendsc_registry)),
    Registry = spawn(fun() ->
        receive
            {'$gen_call', From, {doic_apply, _, _, _, _, _}} ->
                gen_server:reply(From, {error, {uncertain, simulated_failure}})
        end,
        receive
            stop -> ok
        end
    end),
    Monitor = monitor(process, Registry),
    true = register(opendsc_registry, Registry),
    try
        assert_correlated_answer_preserved()
    after
        Registry ! stop,
        receive
            {'DOWN', Monitor, process, Registry, normal} -> ok
        after 1000 -> error(simulated_registry_not_stopped)
        end
    end.

expired_doic_diagnostic_is_not_emitted_test() ->
    State = #{table => ets:new(doic_diagnostic_fixture, [set, private])},
    try
        Deadline = erlang:monotonic_time(millisecond) - 1,
        ?assertEqual(
            {reply, {error, expired}, State},
            opendsc_registry:handle_call(
                {doic_routing_event, self(), <<"overload_report_received">>, #{}, undefined,
                    Deadline},
                {self(), make_ref()},
                State
            )
        )
    after
        ets:delete(maps:get(table, State))
    end.

assert_correlated_answer_preserved() ->
    Peer = <<"peer.example.net">>,
    Owner = self(),
    Packet = doic_answer(16777251, Peer, 1),
    Caps = #diameter_caps{origin_host = {<<"agent.example.net">>, Peer}},
    Context = #{
        selected => {Owner, <<"peer">>},
        fields => #{application_id => 16777251},
        doic_transaction => #{
            upstream => #{doic => false, peer_report => false},
            local_identity => <<"agent.example.net">>
        }
    },
    #diameter_packet{avps = Avps} = opendsc_diameter_cb:test_process_validated_doic_answer(
        {doic_correlated_answer, Packet, Owner, Caps}, Context
    ),
    ?assertMatch([#diameter_avp{data = <<2001:32>>}], [A || #diameter_avp{code = 268} = A <- Avps]),
    ?assertEqual([], [
        A
     || Entry <- Avps,
        #diameter_avp{code = Code, vendor_id = undefined} = A <-
            [opendsc_routing:header(Entry)],
        lists:member(Code, [621, 622, 623, 624, 625, 626, 627, 648, 649])
    ]).

registry_crash_is_uncertain_test() ->
    assert_registry_crash_is_uncertain(fun() ->
        opendsc_registry:begin_doic_publication(make_ref(), 1)
    end).

report_update_crash_is_uncertain_test() ->
    assert_registry_crash_is_uncertain(fun() ->
        opendsc_registry:doic_apply(self(), <<"peer">>, #{}, #{})
    end).

assert_registry_crash_is_uncertain(Call) ->
    ?assertEqual(undefined, whereis(opendsc_registry)),
    Pid = spawn(fun() ->
        receive
            {'$gen_call', _, _} -> exit(simulated_failure)
        end
    end),
    Monitor = monitor(process, Pid),
    true = register(opendsc_registry, Pid),
    try
        ?assertEqual(
            {error, {uncertain, simulated_failure}},
            Call()
        )
    after
        exit(Pid, kill),
        receive
            {'DOWN', Monitor, process, Pid, _} -> ok
        end
    end.

new_registry_starts_doic_unavailable_test() ->
    {ok, Registry} = opendsc_registry:start_link([]),
    try
        ?assertMatch(
            #{state_version := 6, doic_publication := not_ready},
            sys:get_state(Registry)
        )
    after
        ok = gen_server:stop(Registry)
    end.

version_three_upgrade_starts_doic_unavailable_test() ->
    {ok, Registry} = opendsc_registry:start_link([]),
    try
        Before = sys:replace_state(Registry, fun(Current) ->
            maps:without(
                [
                    doic_publication,
                    doic_waiters,
                    doic_alarm_peers,
                    doic_alarm_timer,
                    local_alarm_observation
                ],
                Current#{state_version => 3}
            )
        end),
        ok = sys:suspend(Registry),
        try
            ok = sys:change_code(Registry, opendsc_registry, previous, [])
        after
            ok = sys:resume(Registry)
        end,
        ?assertEqual(
            Before#{
                state_version => 6,
                doic_publication => not_ready,
                doic_waiters => [],
                doic_alarm_peers => #{},
                doic_alarm_timer => undefined,
                local_alarm_observation => undefined
            },
            sys:get_state(Registry)
        )
    after
        ok = gen_server:stop(Registry)
    end.

registry_does_not_wait_for_unpublished_configuration_test_() ->
    case os:type() of
        {unix, linux} -> fun registry_does_not_wait_for_unpublished_configuration/0;
        _ -> []
    end.

registry_does_not_wait_for_unpublished_configuration() ->
    ?assertEqual(undefined, whereis(opendsc_config)),
    ?assertEqual(undefined, persistent_term:get({opendsc, config}, undefined)),
    Config = spawn(fun() ->
        receive
            stop -> ok
        end
    end),
    ConfigMonitor = monitor(process, Config),
    true = register(opendsc_config, Config),
    try
        ?assertEqual({error, not_ready}, opendsc_config:published_snapshot()),
        {ok, Registry} = opendsc_registry:start_link({#{}, []}),
        unlink(Registry),
        RegistryMonitor = monitor(process, Registry),
        try
            ?assertEqual(ok, gen_server:call(Registry, quiescent, 500))
        after
            exit(Registry, kill),
            receive
                {'DOWN', RegistryMonitor, process, Registry, _} -> ok
            end
        end
    after
        exit(Config, kill),
        receive
            {'DOWN', ConfigMonitor, process, Config, _} -> ok
        end
    end.

publication_transition_requires_authority_and_published_version_test() ->
    with_publication_registry(fun(Config) ->
        Token = make_ref(),
        WrongToken = make_ref(),
        ?assertEqual({error, not_ready}, opendsc_registry:doic_publication_status()),
        ?assertEqual(
            {error, authorization_denied}, opendsc_registry:begin_doic_publication(Token, 1)
        ),
        ?assertEqual(
            {error, invalid_publication}, config_call(Config, {begin_publication, Token, 0})
        ),
        ?assertEqual(ok, config_call(Config, {begin_publication, Token, 1})),
        ?assertEqual({error, transitioning}, opendsc_registry:doic_publication_status()),
        ?assertEqual(
            {error, authorization_denied}, opendsc_registry:end_doic_publication(Token, 1)
        ),
        ?assertEqual(
            {error, transitioning}, config_call(Config, {begin_publication, make_ref(), 2})
        ),
        ?assertEqual(
            {error, invalid_transition}, config_call(Config, {end_publication, WrongToken, 1})
        ),
        ?assertEqual(
            {error, snapshot_not_published}, config_call(Config, {end_publication, Token, 1})
        ),
        ?assertEqual({error, transitioning}, opendsc_registry:doic_publication_status()),
        ok = config_call(Config, {publish, 1}),
        ?assertEqual(ok, config_call(Config, {end_publication, Token, 1})),
        ?assertEqual({ok, 1}, opendsc_registry:doic_publication_status()),
        ?assertEqual(
            {error, stale_generation}, config_call(Config, {begin_publication, make_ref(), 1})
        ),
        ok = config_call(Config, {publish, 2}),
        ?assertEqual({error, not_ready}, opendsc_registry:doic_publication_status()),
        ?assertEqual(
            {error, snapshot_already_published},
            config_call(Config, {begin_publication, make_ref(), 2})
        ),
        Next = make_ref(),
        ?assertEqual(ok, config_call(Config, {begin_publication, Next, 3})),
        ?assertEqual({error, transitioning}, opendsc_registry:doic_publication_status()),
        ok = opendsc_registry:stopping(),
        ?assertEqual({error, not_ready}, opendsc_registry:doic_publication_status()),
        ?assertEqual({error, not_ready}, config_call(Config, {end_publication, Next, 3}))
    end).

lost_authority_cannot_release_transition_test() ->
    with_publication_registry(fun(Config) ->
        Token = make_ref(),
        ok = config_call(Config, {begin_publication, Token, 1}),
        Monitor = monitor(process, Config),
        exit(Config, kill),
        receive
            {'DOWN', Monitor, process, Config, _} -> ok
        end,
        Replacement = spawn(fun configuration_actor/0),
        ReplacementMonitor = monitor(process, Replacement),
        try
            true = register(opendsc_config, Replacement),
            ok = config_call(Replacement, {publish, 1}),
            ?assertEqual(
                {error, invalid_transition},
                config_call(Replacement, {end_publication, Token, 1})
            ),
            ?assertEqual(
                {error, transitioning},
                config_call(Replacement, {begin_publication, make_ref(), 2})
            ),
            ?assertEqual({error, transitioning}, opendsc_registry:doic_publication_status())
        after
            exit(Replacement, kill),
            receive
                {'DOWN', ReplacementMonitor, process, Replacement, _} -> ok
            end
        end
    end).

replacement_authority_cannot_inherit_ready_generation_test() ->
    with_publication_registry(fun(Config) ->
        Token = make_ref(),
        ok = config_call(Config, {begin_publication, Token, 1}),
        ok = config_call(Config, {publish, 1}),
        ok = config_call(Config, {end_publication, Token, 1}),
        Monitor = monitor(process, Config),
        exit(Config, kill),
        receive
            {'DOWN', Monitor, process, Config, _} -> ok
        end,
        Replacement = spawn(fun configuration_actor/0),
        ReplacementMonitor = monitor(process, Replacement),
        try
            true = register(opendsc_config, Replacement),
            ?assertEqual({error, not_ready}, opendsc_registry:doic_publication_status()),
            ?assertEqual(
                {error, authority_changed},
                config_call(Replacement, {begin_publication, make_ref(), 2})
            )
        after
            exit(Replacement, kill),
            receive
                {'DOWN', ReplacementMonitor, process, Replacement, _} -> ok
            end
        end
    end).

timed_out_transition_remains_fenced_test() ->
    with_publication_registry(fun(Config) ->
        Token = make_ref(),
        Registry = whereis(opendsc_registry),
        ok = sys:suspend(Registry),
        try
            ?assertEqual(
                {error, uncertain}, config_call(Config, {begin_timeout, Token, 1})
            )
        after
            ok = sys:resume(Registry)
        end,
        ?assertEqual({error, transitioning}, opendsc_registry:doic_publication_status())
    end).

transition_pauses_peer_selection_until_publication_test() ->
    Peer = #{
        id => <<"peer">>,
        origin_host => <<"peer.example.net">>,
        origin_realm => <<"example.net">>,
        direction => inbound,
        address => {127, 0, 0, 1}
    },
    with_publication_registry([Peer], fun(Config) ->
        Owner = self(),
        Ref = make_ref(),
        ok = opendsc_registry:begin_owner(Owner, Ref, accept),
        ok = opendsc_registry:attach(Owner, Owner),
        ok = opendsc_registry:endpoints(
            Owner, socket, {127, 0, 0, 1}, 3868, {127, 0, 0, 1}, 40000
        ),
        ok = opendsc_registry:admit(Owner, <<"peer.example.net">>, <<"example.net">>),
        ?assert(opendsc_registry:routing_peer(Owner, <<"peer">>)),
        Token = make_ref(),
        ok = config_call(Config, {begin_publication, Token, 1}),
        Caller = self(),
        {Worker, Monitor} = spawn_monitor(fun() ->
            Caller ! {selection, self(), opendsc_registry:routing_peer(Owner, <<"peer">>)}
        end),
        try
            await_doic_waiter(100),
            receive
                {selection, Worker, _} -> error(selection_not_paused)
            after 0 -> ok
            end,
            ok = config_call(Config, {publish, 1}),
            ok = config_call(Config, {end_publication, Token, 1}),
            receive
                {selection, Worker, Result} -> ?assert(Result)
            after 1000 -> error(selection_not_released)
            end
        after
            exit(Worker, kill),
            receive
                {'DOWN', Monitor, process, Worker, _} -> ok
            end
        end
    end).

retired_association_is_rechecked_after_publication_test() ->
    Peer = #{
        id => <<"peer">>,
        origin_host => <<"peer.example.net">>,
        origin_realm => <<"example.net">>,
        direction => inbound,
        transport => tcp,
        address => {127, 0, 0, 1},
        addresses => [{127, 0, 0, 1}],
        local_address => {127, 0, 0, 1},
        local_addresses => [{127, 0, 0, 1}],
        local_port => 3868
    },
    with_publication_registry([Peer], fun(Config) ->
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
        try
            {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), Peer, 1),
            Ref = make_ref(),
            ok = opendsc_registry:begin_owner(Owner, Ref, accept, Metadata),
            ok = opendsc_registry:attach(Owner, Tcp),
            ok = opendsc_registry:endpoints(
                Tcp, socket, {127, 0, 0, 1}, 3868, {127, 0, 0, 1}, 40000
            ),
            ok = opendsc_registry:admit(Owner, <<"peer.example.net">>, <<"example.net">>),
            ?assert(opendsc_registry:routing_peer(Owner, <<"peer">>, 1)),
            Token = make_ref(),
            ok = config_call(Config, {begin_publication, Token, 1}),
            Caller = self(),
            {Worker, Monitor} = spawn_monitor(fun() ->
                Caller ! {selection, self(), opendsc_registry:routing_peer(Owner, <<"peer">>, 1)}
            end),
            try
                await_doic_waiter(100),
                ok = opendsc_registry:retire_transport(Ref),
                ok = config_call(Config, {publish, 1}),
                ok = config_call(Config, {end_publication, Token, 1}),
                receive
                    {selection, Worker, Result} -> ?assertNot(Result)
                after 1000 -> error(selection_not_released)
                end
            after
                exit(Worker, kill),
                receive
                    {'DOWN', Monitor, process, Worker, _} -> ok
                end
            end
        after
            exit(Owner, kill),
            exit(Tcp, kill)
        end
    end).

policy_only_publication_rechecks_queued_routing_test() ->
    Peer = #{
        id => <<"peer">>,
        origin_host => <<"peer.example.net">>,
        origin_realm => <<"example.net">>,
        direction => inbound,
        transport => tcp,
        address => {127, 0, 0, 1},
        addresses => [{127, 0, 0, 1}],
        local_address => {127, 0, 0, 1},
        local_addresses => [{127, 0, 0, 1}],
        local_port => 3868
    },
    with_publication_registry([Peer], fun(Config) ->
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
        try
            {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), Peer, 1),
            Ref = make_ref(),
            ok = opendsc_registry:begin_owner(Owner, Ref, accept, Metadata),
            ok = opendsc_registry:attach(Owner, Tcp),
            ok = opendsc_registry:endpoints(
                Tcp, socket, {127, 0, 0, 1}, 3868, {127, 0, 0, 1}, 40000
            ),
            ok = opendsc_registry:admit(Owner, <<"peer.example.net">>, <<"example.net">>),
            Context = #{
                ingress => undefined,
                revisions => #{<<"peer">> => 1},
                fields => #{
                    destination_realm => <<"example.net">>,
                    application_id => 16777251,
                    command_code => 316
                }
            },
            Policy = opendsc_screening:compile(#{
                id => <<"partner">>,
                on_reject => #{action => discard},
                inbound_origin_realms => [<<"example.net">>],
                outbound_destination_realms => [<<"example.net">>]
            }),
            First = #{
                version => 1,
                peer_revisions => #{<<"peer">> => 1},
                partner_policies => #{<<"peer">> => Policy}
            },
            Token1 = make_ref(),
            ok = config_call(Config, {begin_publication, Token1, 1}),
            ok = config_call(Config, {publish_snapshot, First}),
            ok = config_call(Config, {end_publication, Token1, 1}),
            ?assert(opendsc_registry:routing_authorized(Owner, <<"peer">>, Context)),
            ?assertEqual(
                {ok, #{host => not_found, realm => not_found, peer => not_found}},
                opendsc_registry:doic_route_conditions(Owner, <<"peer">>, Context)
            ),
            ?assertEqual(
                {error, unauthorized},
                opendsc_registry:doic_route_conditions(Tcp, <<"peer">>, Context)
            ),
            ?assertNot(opendsc_registry:routing_authorized(Tcp, <<"peer">>, Context)),
            ?assertNot(
                opendsc_registry:routing_authorized(
                    Owner, <<"peer">>, Context#{revisions => #{<<"peer">> => 2}}
                )
            ),
            Ingress = Context#{
                ingress => Owner,
                ingress_origin_realm => <<"example.net">>,
                fields => (maps:get(fields, Context))#{peer_id => <<"peer">>}
            },
            ?assert(opendsc_registry:routing_authorized(Owner, <<"peer">>, Ingress)),
            ?assertNot(
                opendsc_registry:routing_authorized(
                    Owner, <<"peer">>, Ingress#{ingress_origin_realm => <<"forbidden.example">>}
                )
            ),
            Token2 = make_ref(),
            ok = config_call(Config, {begin_publication, Token2, 2}),
            Caller = self(),
            {Worker, Monitor} = spawn_monitor(fun() ->
                Caller !
                    {authorization, self(),
                        opendsc_registry:routing_authorized(Owner, <<"peer">>, Context)}
            end),
            {ConditionsWorker, ConditionsMonitor} = spawn_monitor(fun() ->
                Caller !
                    {conditions, self(),
                        opendsc_registry:doic_route_conditions(Owner, <<"peer">>, Context)}
            end),
            try
                await_doic_waiter(100),
                await_doic_waiter_count(2, 100),
                ok = config_call(
                    Config,
                    {publish_snapshot, First#{
                        version => 2, partner_policies => #{}
                    }}
                ),
                ok = config_call(Config, {end_publication, Token2, 2}),
                receive
                    {authorization, Worker, Result} -> ?assertNot(Result)
                after 1000 -> error(authorization_not_released)
                end,
                receive
                    {conditions, ConditionsWorker, ConditionsResult} ->
                        ?assertEqual({error, unauthorized}, ConditionsResult)
                after 1000 -> error(conditions_not_released)
                end
            after
                exit(Worker, kill),
                receive
                    {'DOWN', Monitor, process, Worker, _} -> ok
                end,
                exit(ConditionsWorker, kill),
                receive
                    {'DOWN', ConditionsMonitor, process, ConditionsWorker, _} -> ok
                end
            end,
            Token3 = make_ref(),
            ok = config_call(Config, {begin_publication, Token3, 3}),
            {RetiringWorker, RetiringMonitor} = spawn_monitor(fun() ->
                Caller !
                    {authorization, self(),
                        opendsc_registry:routing_authorized(Owner, <<"peer">>, Context)}
            end),
            try
                await_doic_waiter(100),
                ok = opendsc_registry:retire_transport(Ref),
                ok = config_call(Config, {publish_snapshot, First#{version => 3}}),
                ok = config_call(Config, {end_publication, Token3, 3}),
                receive
                    {authorization, RetiringWorker, RetiringResult} -> ?assertNot(RetiringResult)
                after 1000 -> error(retired_authorization_not_released)
                end
            after
                exit(RetiringWorker, kill),
                receive
                    {'DOWN', RetiringMonitor, process, RetiringWorker, _} -> ok
                end
            end
        after
            exit(Owner, kill),
            exit(Tcp, kill)
        end
    end).

validated_test_answer(Packet, Service, Request, Peer, Context) ->
    Staged = opendsc_diameter_cb:handle_answer(Packet, Service, Request, Peer, Context),
    ?assertMatch({doic_correlated_answer, #diameter_packet{}, _, _}, Staged),
    opendsc_diameter_cb:test_process_validated_doic_answer(Staged, Context).

received_reports_require_live_authorized_association_test() ->
    Peer = #{
        id => <<"peer">>,
        origin_host => <<"peer.example.net">>,
        origin_realm => <<"example.net">>,
        direction => inbound,
        transport => tcp,
        address => {127, 0, 0, 1},
        addresses => [{127, 0, 0, 1}],
        local_address => {127, 0, 0, 1},
        local_addresses => [{127, 0, 0, 1}],
        local_port => 3868
    },
    with_publication_registry([Peer], fun(Config) ->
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
        try
            {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), Peer, 1),
            Ref = make_ref(),
            ok = opendsc_registry:begin_owner(Owner, Ref, accept, Metadata),
            ok = opendsc_registry:attach(Owner, Tcp),
            ok = opendsc_registry:endpoints(
                Tcp, socket, {127, 0, 0, 1}, 3868, {127, 0, 0, 1}, 40000
            ),
            ok = opendsc_registry:admit(Owner, <<"peer.example.net">>, <<"example.net">>),
            Context = #{
                selected => {Owner, <<"peer">>},
                ingress => undefined,
                doic_capabilities => #{loss => true, peer_report => true},
                doic_target_host => <<"peer.example.net">>,
                revisions => #{<<"peer">> => 1},
                fields => #{
                    destination_realm => <<"example.net">>,
                    destination_host => <<"peer.example.net">>,
                    application_id => 16777251,
                    command_code => 316
                }
            },
            Policy = opendsc_screening:compile(#{
                id => <<"partner">>,
                on_reject => #{action => discard},
                inbound_origin_realms => [<<"example.net">>],
                outbound_destination_realms => [<<"example.net">>]
            }),
            Snapshot = #{
                version => 1,
                peer_revisions => #{<<"peer">> => 1},
                partner_policies => #{<<"peer">> => Policy},
                operational => #{}
            },
            Token = make_ref(),
            ok = config_call(Config, {begin_publication, Token, 1}),
            ok = config_call(Config, {publish_snapshot, Snapshot}),
            ok = config_call(Config, {end_publication, Token, 1}),
            Report = #{
                application_id => 16777251,
                scope => peer,
                target => <<"PEER.example.net">>,
                sequence => 7,
                reduction => 25,
                validity => 30,
                algorithm => loss
            },
            ?assertEqual(
                {error, unauthorized},
                opendsc_registry:doic_apply(Owner, <<"peer">>, Context, Report)
            ),
            ok = opendsc_registry:peer_up(Owner),
            RemoteIngress = Context#{
                ingress => remote_fixture_pid(),
                ingress_origin_realm => <<"example.net">>,
                fields => (maps:get(fields, Context))#{peer_id => <<"peer">>}
            },
            ?assertNot(opendsc_registry:routing_authorized(Owner, <<"peer">>, RemoteIngress)),
            ?assertEqual(
                {error, unauthorized},
                opendsc_registry:doic_apply(Owner, <<"peer">>, RemoteIngress, Report)
            ),
            Key = {16777251, peer, <<"peer.example.net">>},
            Registry = whereis(opendsc_registry),
            _ = sys:replace_state(Registry, fun(RegistryState) ->
                Table = maps:get(table, RegistryState),
                true = ets:insert(
                    Table,
                    {{doic, Key}, #{
                        record_version => 1, sequence => invalid
                    }}
                ),
                RegistryState
            end),
            ?assertEqual(
                {error, invalid_doic_record},
                opendsc_registry:doic_apply(Owner, <<"peer">>, Context, Report)
            ),
            _ = sys:replace_state(Registry, fun(RegistryState) ->
                Table = maps:get(table, RegistryState),
                true = ets:delete(Table, {doic, Key}),
                true = ets:insert(Table, {{doic_recovery, Key}, #{record_version => 1}}),
                RegistryState
            end),
            ?assertEqual(
                {error, invalid_doic_record},
                opendsc_registry:doic_lookup(16777251, peer, <<"peer.example.net">>)
            ),
            ?assertEqual(
                {error, invalid_doic_record},
                opendsc_registry:doic_apply(Owner, <<"peer">>, Context, Report)
            ),
            _ = sys:replace_state(Registry, fun(RegistryState) ->
                true = ets:delete(maps:get(table, RegistryState), {doic_recovery, Key}),
                RegistryState
            end),
            ?assertEqual(
                {ok, applied},
                opendsc_registry:doic_apply(
                    Owner,
                    <<"peer">>,
                    Context#{doic_capabilities => #{loss => false, peer_report => true}},
                    Report#{sequence => 0}
                )
            ),
            _ = sys:replace_state(Registry, fun(RegistryState) ->
                true = ets:insert(
                    maps:get(table, RegistryState),
                    {
                        {doic_recovery, Key}, #{record_version => 1}
                    }
                ),
                RegistryState
            end),
            ?assertEqual(
                {error, invalid_doic_record},
                opendsc_registry:doic_lookup(16777251, peer, <<"peer.example.net">>)
            ),
            ?assertEqual(
                {error, invalid_doic_record},
                opendsc_registry:doic_apply(Owner, <<"peer">>, Context, Report)
            ),
            _ = sys:replace_state(Registry, fun(RegistryState) ->
                true = ets:delete(maps:get(table, RegistryState), {doic_recovery, Key}),
                RegistryState
            end),
            ?assertMatch(
                {ok, #{sequence := 0, active := true}},
                opendsc_registry:doic_lookup(16777251, peer, <<"peer.example.net">>)
            ),
            ?assertEqual(
                {error, invalid_report},
                opendsc_registry:doic_apply(
                    Owner,
                    <<"peer">>,
                    Context#{doic_capabilities => #{loss => false, peer_report => true}},
                    Report#{scope => host, target => <<"peer.example.net">>, sequence => 0}
                )
            ),
            Answer = doic_answer(16777251, <<"peer.example.net">>, 6),
            Caps = #diameter_caps{origin_host = {<<"agent.example.net">>, <<"peer.example.net">>}},
            AnswerContext = Context#{
                doic_transaction => #{
                    upstream => #{doic => false, peer_report => false},
                    local_identity => <<"agent.example.net">>
                }
            },
            Untrusted = validated_test_answer(
                doic_answer(16777251, <<"other.example.net">>, 5),
                undefined,
                undefined,
                {Owner, Caps},
                AnswerContext
            ),
            ?assertMatch(#diameter_packet{}, Untrusted),
            ?assertMatch(
                {ok, #{sequence := 0, active := true}},
                opendsc_registry:doic_lookup(16777251, peer, <<"peer.example.net">>)
            ),
            ?assertEqual(
                {ok, not_found},
                opendsc_registry:doic_lookup(16777251, peer, <<"other.example.net">>)
            ),
            Returned = validated_test_answer(
                Answer, undefined, undefined, {Owner, Caps}, AnswerContext
            ),
            ?assertMatch(#diameter_packet{}, Returned),
            ?assertMatch([#diameter_avp{data = <<2001:32>>}], [
                A
             || A = #diameter_avp{code = 268} <- Returned#diameter_packet.avps
            ]),
            ?assertEqual([], [
                A
             || A <- Returned#diameter_packet.avps,
                (opendsc_routing:header(A))#diameter_avp.code =:= 623
            ]),
            ?assertMatch(
                {ok, #{sequence := 6, active := true}},
                opendsc_registry:doic_lookup(16777251, peer, <<"peer.example.net">>)
            ),
            ?assertEqual(
                {error, invalid_report},
                opendsc_registry:doic_apply(
                    Owner,
                    <<"peer">>,
                    Context#{doic_capabilities => #{loss => true, peer_report => false}},
                    Report
                )
            ),
            ?assertEqual(
                {error, unauthorized},
                opendsc_registry:doic_apply(
                    Owner, <<"peer">>, Context#{selected => {Tcp, <<"peer">>}}, Report
                )
            ),
            ?assertEqual(
                {error, invalid_report},
                opendsc_registry:doic_apply(
                    Owner, <<"peer">>, Context, Report#{target => <<"other.example.net">>}
                )
            ),
            ?assertEqual(
                {ok, applied}, opendsc_registry:doic_apply(Owner, <<"peer">>, Context, Report)
            ),
            ?assertMatch(
                {ok, #{record_version := 1, sequence := 7, active := true, reduction := 25}},
                opendsc_registry:doic_lookup(16777251, peer, <<"peer.example.net">>)
            ),
            ?assertMatch(
                {ok, #{
                    host := not_found,
                    realm := not_found,
                    peer := #{sequence := 7, active := true, reduction := 25}
                }},
                opendsc_registry:doic_route_conditions(Owner, <<"peer">>, Context)
            ),
            ?assertEqual(
                {ok, ignored},
                opendsc_registry:doic_apply(Owner, <<"peer">>, Context, Report#{reduction => 99})
            ),
            ?assertEqual(
                {ok, applied},
                opendsc_registry:doic_apply(
                    Owner, <<"peer">>, Context, Report#{sequence => 8, validity => 0}
                )
            ),
            ?assertMatch(
                {ok, #{sequence := 8, active := false}},
                opendsc_registry:doic_lookup(16777251, peer, <<"peer.example.net">>)
            ),
            ?assertEqual(
                {ok, ignored}, opendsc_registry:doic_apply(Owner, <<"peer">>, Context, Report)
            ),
            ?assertEqual(
                {error, invalid_report},
                opendsc_registry:doic_apply(
                    Owner, <<"peer">>, Context, Report#{sequence => 9, algorithm => unknown}
                )
            ),
            ?assertEqual(
                {ok, applied},
                opendsc_registry:doic_apply(
                    Owner,
                    <<"peer">>,
                    Context,
                    Report#{sequence => 9, reduction => 100, validity => 1}
                )
            ),
            timer:sleep(1050),
            ?assertMatch(
                {ok, #{
                    sequence := 9,
                    active := false,
                    recovery := #{
                        record_version := 1, expiry := _, deadline := _
                    }
                }},
                opendsc_registry:doic_lookup(16777251, peer, <<"peer.example.net">>)
            ),
            {ok, #{recovery := #{expiry := Expiry, deadline := Deadline}}} =
                opendsc_registry:doic_lookup(16777251, peer, <<"peer.example.net">>),
            ?assertEqual(Expiry + 30000, Deadline),
            ?assertEqual(
                {ok, ignored},
                opendsc_registry:doic_apply(Owner, <<"peer">>, Context, Report#{sequence => 9})
            ),
            HostReport = Report#{
                scope => host,
                target => <<"peer.example.net">>,
                sequence => 1,
                reduction => 100,
                validity => 1
            },
            ?assertEqual(
                {ok, applied}, opendsc_registry:doic_apply(Owner, <<"peer">>, Context, HostReport)
            ),
            timer:sleep(1050),
            ?assertMatch(
                {ok, #{active := false, recovery := #{deadline := _}}},
                opendsc_registry:doic_lookup(16777251, host, <<"peer.example.net">>)
            ),
            ?assertEqual(
                {ok, applied},
                opendsc_registry:doic_apply(
                    Owner, <<"peer">>, Context, HostReport#{sequence => 2, validity => 0}
                )
            ),
            ?assertMatch(
                {ok, #{sequence := 2, active := false, recovery := undefined}},
                opendsc_registry:doic_lookup(16777251, host, <<"peer.example.net">>)
            ),
            ?assertMatch(
                {ok, #{sequence := 9, recovery := #{deadline := Deadline}}},
                opendsc_registry:doic_lookup(16777251, peer, <<"peer.example.net">>)
            ),
            ?assertEqual(
                {ok, applied},
                opendsc_registry:doic_apply(Owner, <<"peer">>, Context, Report#{sequence => 10})
            ),
            ?assertMatch(
                {ok, #{sequence := 10, active := true, recovery := undefined}},
                opendsc_registry:doic_lookup(16777251, peer, <<"peer.example.net">>)
            ),
            ?assertEqual(
                {ok, applied},
                opendsc_registry:doic_apply(
                    Owner,
                    <<"peer">>,
                    Context#{doic_target_host => undefined},
                    Report#{scope => host, target => <<"peer.example.net">>}
                )
            ),
            ?assertEqual(
                {error, invalid_report},
                opendsc_registry:doic_apply(
                    Owner,
                    <<"peer">>,
                    Context#{doic_target_host => undefined},
                    Report#{scope => host, target => <<"other.example.net">>}
                )
            ),
            ?assertEqual(
                {ok, applied},
                opendsc_registry:doic_apply(
                    Owner,
                    <<"peer">>,
                    Context,
                    Report#{scope => realm, target => <<"example.net">>}
                )
            ),
            ?assertMatch(
                {ok, #{
                    host := #{sequence := 7, active := true},
                    realm := #{sequence := 7, active := true},
                    peer := #{sequence := 10, active := true}
                }},
                opendsc_registry:doic_route_conditions(Owner, <<"peer">>, Context)
            ),
            BeforeBatch = erlang:monotonic_time(millisecond),
            BatchConditions = opendsc_registry:doic_candidate_conditions(
                [{Owner, <<"peer">>}, {Tcp, <<"peer">>}], Context
            ),
            AfterBatch = erlang:monotonic_time(millisecond),
            ?assertMatch(
                {ok, #{
                    sampled_at := _,
                    candidates := [
                        {_, <<"peer">>,
                            {ok, #{
                                host := #{sequence := 7, active := true},
                                realm := #{sequence := 7, active := true},
                                peer := #{sequence := 10, active := true}
                            }}},
                        {_, <<"peer">>, {error, unauthorized}}
                    ]
                }},
                BatchConditions
            ),
            {ok, #{sampled_at := SampledAt}} = BatchConditions,
            ?assert(BeforeBatch =< SampledAt andalso SampledAt =< AfterBatch),
            Pool = [#{peer_id => <<"peer">>, priority => 1, weight => 1}],
            ?assertMatch(
                {ok, #{selected := none, abated := [{_, <<"peer">>, [host, realm]}]}},
                opendsc_registry:doic_select(
                    [{Owner, <<"peer">>}], Pool, Context, {0, 0, 0}
                )
            ),
            ?assertMatch(
                {ok, #{
                    selected := {_, #{peer_id := <<"peer">>}},
                    selected_context := #{peer_id := <<"peer">>, transport_protocol := tcp},
                    abated := []
                }},
                opendsc_registry:doic_select(
                    [{Owner, <<"peer">>}], Pool, Context, {9999, 9999, 9999}
                )
            ),
            ?assertMatch(
                {ok, #{host := #{sequence := 7, active := true}}},
                opendsc_registry:doic_route_conditions(
                    Owner, <<"peer">>, Context#{doic_target_host => undefined}
                )
            ),
            ?assertMatch(
                {ok, #{host := not_found, realm := #{active := true}, peer := #{active := true}}},
                opendsc_registry:doic_route_conditions(
                    Owner, <<"peer">>, Context#{doic_target_host => <<"other.example.net">>}
                )
            ),
            ?assertEqual(
                {error, invalid_report},
                opendsc_registry:doic_apply(
                    Owner,
                    <<"peer">>,
                    Context#{doic_target_host => <<"different.example">>},
                    Report#{scope => host}
                )
            ),
            Kept = make_ref(),
            ok = config_call(Config, {begin_publication, Kept, 2}),
            Caller = self(),
            {Waiting, WaitingMonitor} = spawn_monitor(fun() ->
                Caller !
                    {retained_conditions, self(),
                        opendsc_registry:doic_route_conditions(Owner, <<"peer">>, Context)}
            end),
            {Batch, BatchMonitor} = spawn_monitor(fun() ->
                Caller !
                    {retained_batch, self(),
                        opendsc_registry:doic_candidate_conditions([{Owner, <<"peer">>}], Context)}
            end),
            {Selector, SelectorMonitor} = spawn_monitor(fun() ->
                Caller !
                    {retained_selection, self(),
                        opendsc_registry:doic_select(
                            [{Owner, <<"peer">>}], Pool, Context, {0, 0, 0}
                        )}
            end),
            try
                await_doic_waiter_count(3, 100),
                ok = config_call(Config, {publish_snapshot, Snapshot#{version => 2}}),
                ok = config_call(Config, {end_publication, Kept, 2}),
                receive
                    {retained_conditions, Waiting, Conditions} ->
                        ?assertMatch(
                            {ok, #{
                                host := #{active := true},
                                realm := #{active := true},
                                peer := #{active := true}
                            }},
                            Conditions
                        )
                after 1000 -> error(conditions_not_released)
                end,
                receive
                    {retained_batch, Batch, BatchResult} ->
                        ?assertMatch(
                            {ok, #{
                                sampled_at := _,
                                candidates := [
                                    {_, <<"peer">>,
                                        {ok, #{
                                            host := #{active := true},
                                            realm := #{active := true},
                                            peer := #{active := true}
                                        }}}
                                ]
                            }},
                            BatchResult
                        )
                after 1000 -> error(batch_not_released)
                end,
                receive
                    {retained_selection, Selector, SelectionResult} ->
                        ?assertMatch(
                            {ok, #{
                                selected := none,
                                abated := [
                                    {_, <<"peer">>, [host, realm]}
                                ]
                            }},
                            SelectionResult
                        )
                after 1000 -> error(selection_not_released)
                end
            after
                exit(Waiting, kill),
                receive
                    {'DOWN', WaitingMonitor, process, Waiting, _} -> ok
                end,
                exit(Batch, kill),
                receive
                    {'DOWN', BatchMonitor, process, Batch, _} -> ok
                end,
                exit(Selector, kill),
                receive
                    {'DOWN', SelectorMonitor, process, Selector, _} -> ok
                end
            end,
            ?assertMatch(
                {ok, #{sequence := 10, active := true}},
                opendsc_registry:doic_lookup(16777251, peer, <<"peer.example.net">>)
            ),
            ok = opendsc_registry:service_event({watchdog, Ref, Owner, {okay, suspect}, undefined}),
            ?assertMatch(
                {ok, #{sequence := 10, active := true}},
                opendsc_registry:doic_lookup(16777251, peer, <<"peer.example.net">>)
            ),
            ?assertEqual(
                {error, unauthorized},
                opendsc_registry:doic_apply(
                    Owner, <<"peer">>, Context, Report#{sequence => 11}
                )
            ),
            ok = opendsc_registry:peer_up(Owner),
            Token2 = make_ref(),
            ok = config_call(Config, {begin_publication, Token2, 3}),
            ?assertEqual(
                {error, transitioning},
                opendsc_registry:doic_apply(
                    Owner, <<"peer">>, Context, Report#{sequence => 11}
                )
            ),
            TransitionAnswer = validated_test_answer(
                doic_answer(16777251, <<"peer.example.net">>, 11),
                undefined,
                undefined,
                {Owner, Caps},
                AnswerContext
            ),
            ?assertMatch(#diameter_packet{}, TransitionAnswer),
            ?assertMatch([#diameter_avp{data = <<2001:32>>}], [
                A
             || A = #diameter_avp{code = 268} <- TransitionAnswer#diameter_packet.avps
            ]),
            ?assertEqual([], [
                A
             || A <- TransitionAnswer#diameter_packet.avps,
                (opendsc_routing:header(A))#diameter_avp.code =:= 623
            ]),
            Caller = self(),
            {Reader, ReaderMonitor} = spawn_monitor(fun() ->
                Caller !
                    {lookup, self(),
                        opendsc_registry:doic_lookup(16777251, peer, <<"peer.example.net">>)}
            end),
            try
                await_doic_waiter(100),
                ok = config_call(
                    Config,
                    {publish_snapshot, Snapshot#{version => 3, partner_policies => invalid}}
                ),
                ?assertEqual(
                    {error, invalid_snapshot}, config_call(Config, {end_publication, Token2, 3})
                ),
                ?assertEqual({error, transitioning}, opendsc_registry:doic_publication_status()),
                UncertainAnswer = validated_test_answer(
                    doic_answer(16777251, <<"peer.example.net">>, 100),
                    undefined,
                    undefined,
                    {Owner, Caps},
                    AnswerContext
                ),
                ?assertMatch([#diameter_avp{data = <<2001:32>>}], [
                    A
                 || A = #diameter_avp{code = 268} <- UncertainAnswer#diameter_packet.avps
                ]),
                ?assertEqual([], [
                    A
                 || A <- UncertainAnswer#diameter_packet.avps,
                    (opendsc_routing:header(A))#diameter_avp.code =:= 623
                ]),
                receive
                    {lookup, Reader, _} -> error(lookup_released_before_revalidation)
                after 0 -> ok
                end,
                ok = config_call(
                    Config,
                    {publish_snapshot, Snapshot#{
                        version => 3, partner_policies => #{}
                    }}
                ),
                ok = config_call(Config, {end_publication, Token2, 3}),
                receive
                    {lookup, Reader, Lookup} ->
                        ?assertMatch({ok, #{sequence := 10, active := false}}, Lookup)
                after 1000 -> error(lookup_not_released)
                end
            after
                exit(Reader, kill),
                receive
                    {'DOWN', ReaderMonitor, process, Reader, _} -> ok
                end
            end,
            ?assertEqual(
                {error, unauthorized},
                opendsc_registry:doic_apply(
                    Owner, <<"peer">>, Context, Report#{sequence => 11}
                )
            ),
            NextAnswer = doic_answer(16777251, <<"peer.example.net">>, 11),
            NextReturned = validated_test_answer(
                NextAnswer, undefined, undefined, {Owner, Caps}, AnswerContext
            ),
            ?assertMatch(#diameter_packet{}, NextReturned),
            ?assertMatch(
                {ok, #{sequence := 10, active := false, recovery := undefined}},
                opendsc_registry:doic_lookup(16777251, peer, <<"peer.example.net">>)
            ),
            ok = opendsc_registry:retire_transport(Ref),
            ?assertEqual(
                {ok, not_found},
                opendsc_registry:doic_lookup(16777251, peer, <<"peer.example.net">>)
            ),
            ?assertEqual(
                {error, unauthorized},
                opendsc_registry:doic_apply(
                    Owner, <<"peer">>, Context, Report#{sequence => 11}
                )
            ),
            ?assertEqual(
                {ok, not_found},
                opendsc_registry:doic_lookup(16777251, peer, <<"peer.example.net">>)
            )
        after
            exit(Owner, kill),
            exit(Tcp, kill)
        end
    end).

doic_answer(Application, Peer, Sequence) ->
    Avp = fun(Code, Data) -> #diameter_avp{code = Code, data = Data} end,
    #diameter_packet{
        header = #diameter_header{application_id = Application, is_request = false},
        avps = [
            Avp(268, <<2001:32>>),
            Avp(264, Peer),
            Avp(296, <<"example.net">>),
            [Avp(621, <<>>), Avp(622, <<17:64>>), Avp(648, <<1:64>>), Avp(649, Peer)],
            [
                Avp(623, <<>>),
                Avp(624, <<Sequence:64>>),
                Avp(626, <<2:32>>),
                Avp(627, <<25:32>>),
                Avp(649, Peer)
            ]
        ],
        errors = []
    }.

accepted_report_survives_ingress_disconnect_test() ->
    accepted_report_after_ingress_disconnect(policy).

accepted_report_invalidated_by_ingress_revision_test() ->
    accepted_report_after_ingress_disconnect(revision).

dead_transport_cannot_authorize_queued_report_test() ->
    queued_report_cannot_be_applied(dead_transport).

timed_out_queued_report_is_not_applied_test_() ->
    {timeout, 10, fun() -> queued_report_cannot_be_applied(timeout) end}.

dead_caller_cannot_apply_queued_report_test() ->
    queued_report_cannot_be_applied(dead_caller).

queued_report_cannot_be_applied(Reason) ->
    Peer = #{
        id => <<"peer">>,
        origin_host => <<"peer.example.net">>,
        origin_realm => <<"example.net">>,
        direction => inbound,
        transport => tcp,
        address => {127, 0, 0, 1},
        addresses => [{127, 0, 0, 1}],
        local_address => {127, 0, 0, 1},
        local_addresses => [{127, 0, 0, 1}],
        local_port => 3868
    },
    with_publication_registry([Peer], fun(Config) ->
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
        try
            {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), Peer, 1),
            ok = opendsc_registry:begin_owner(Owner, make_ref(), accept, Metadata),
            ok = opendsc_registry:attach(Owner, Tcp),
            ok = opendsc_registry:endpoints(
                Tcp, socket, {127, 0, 0, 1}, 3868, {127, 0, 0, 1}, 40000
            ),
            ok = opendsc_registry:admit(Owner, <<"peer.example.net">>, <<"example.net">>),
            ok = opendsc_registry:peer_up(Owner),
            Policy = opendsc_screening:compile(#{
                id => <<"partner">>,
                on_reject => #{action => discard},
                inbound_origin_realms => [<<"example.net">>],
                outbound_destination_realms => [<<"example.net">>]
            }),
            Snapshot = #{
                version => 1,
                peer_revisions => #{<<"peer">> => 1},
                partner_policies => #{<<"peer">> => Policy}
            },
            Token = make_ref(),
            ok = config_call(Config, {begin_publication, Token, 1}),
            ok = config_call(Config, {publish_snapshot, Snapshot}),
            ok = config_call(Config, {end_publication, Token, 1}),
            Context = #{
                selected => {Owner, <<"peer">>},
                ingress => undefined,
                doic_capabilities => #{loss => true, peer_report => true},
                revisions => #{<<"peer">> => 1},
                fields => #{
                    destination_realm => <<"example.net">>,
                    application_id => 16777251,
                    command_code => 316
                }
            },
            Report = #{
                application_id => 16777251,
                scope => peer,
                target => <<"peer.example.net">>,
                sequence => 1,
                reduction => 25,
                validity => 30,
                algorithm => loss
            },
            Registry = whereis(opendsc_registry),
            ok = sys:suspend(Registry),
            Caller = self(),
            {Sender, SenderMonitor} = spawn_monitor(fun() ->
                Caller !
                    {report_result, self(),
                        opendsc_registry:doic_apply(Owner, <<"peer">>, Context, Report)}
            end),
            try
                await_queued_report(Registry, 100),
                case Reason of
                    dead_transport ->
                        TcpMonitor = monitor(process, Tcp),
                        exit(Tcp, kill),
                        receive
                            {'DOWN', TcpMonitor, process, Tcp, _} -> ok
                        end;
                    timeout ->
                        receive
                            {report_result, Sender, Result0} ->
                                ?assertEqual({error, {uncertain, timeout}}, Result0)
                        after 6000 -> error(report_did_not_timeout)
                        end;
                    dead_caller ->
                        exit(Sender, kill),
                        receive
                            {'DOWN', SenderMonitor, process, Sender, killed} -> ok
                        end
                end
            after
                ok = sys:resume(Registry)
            end,
            case Reason of
                dead_transport ->
                    receive
                        {report_result, Sender, Result} ->
                            ?assertEqual({error, unauthorized}, Result)
                    after 1000 -> error(report_not_released)
                    end;
                _ ->
                    ok
            end,
            case Reason of
                dead_caller ->
                    ok;
                _ ->
                    receive
                        {'DOWN', SenderMonitor, process, Sender, _} -> ok
                    end
            end,
            ?assertEqual(
                {ok, not_found},
                opendsc_registry:doic_lookup(16777251, peer, <<"peer.example.net">>)
            )
        after
            exit(Owner, kill),
            exit(Tcp, kill)
        end
    end).

await_queued_report(_, 0) ->
    error(report_not_queued);
await_queued_report(Registry, Attempts) ->
    {messages, Messages} = process_info(Registry, messages),
    case
        lists:any(
            fun
                ({'$gen_call', _, {doic_apply, _, _, _, _, _}}) -> true;
                (_) -> false
            end,
            Messages
        )
    of
        true ->
            ok;
        false ->
            timer:sleep(10),
            await_queued_report(Registry, Attempts - 1)
    end.

accepted_report_after_ingress_disconnect(Change) ->
    Peer = #{
        id => <<"peer">>,
        origin_host => <<"peer.example.net">>,
        origin_realm => <<"example.net">>,
        direction => inbound,
        transport => tcp,
        address => {127, 0, 0, 1},
        addresses => [{127, 0, 0, 1}],
        local_address => {127, 0, 0, 1},
        local_addresses => [{127, 0, 0, 1}],
        local_port => 3868
    },
    IngressPeer = Peer#{
        id => <<"ingress">>, origin_host => <<"ingress.example.net">>, local_port => 3869
    },
    with_publication_registry([Peer, IngressPeer], fun(Config) ->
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
        Ingress = spawn(fun() ->
            receive
                stop -> ok
            end
        end),
        IngressTcp = spawn(fun() ->
            receive
                stop -> ok
            end
        end),
        try
            lists:foreach(
                fun({P, Pid, Socket}) ->
                    {ok, Metadata} = opendsc_registry:stage_peer(make_ref(), P, 1),
                    ok = opendsc_registry:begin_owner(Pid, make_ref(), accept, Metadata),
                    ok = opendsc_registry:attach(Pid, Socket),
                    ok = opendsc_registry:endpoints(
                        Socket,
                        socket,
                        {127, 0, 0, 1},
                        maps:get(local_port, P),
                        {127, 0, 0, 1},
                        40000
                    ),
                    ok = opendsc_registry:admit(
                        Pid, maps:get(origin_host, P), maps:get(origin_realm, P)
                    ),
                    ok = opendsc_registry:peer_up(Pid)
                end,
                [{Peer, Owner, Tcp}, {IngressPeer, Ingress, IngressTcp}]
            ),
            Policy = opendsc_screening:compile(#{
                id => <<"partner">>,
                on_reject => #{action => discard},
                inbound_origin_realms => [<<"example.net">>],
                outbound_destination_realms => [<<"example.net">>]
            }),
            Snapshot = #{
                version => 1,
                peer_revisions => #{<<"peer">> => 1, <<"ingress">> => 1},
                partner_policies => #{<<"peer">> => Policy, <<"ingress">> => Policy},
                operational => #{}
            },
            Token = make_ref(),
            ok = config_call(Config, {begin_publication, Token, 1}),
            ok = config_call(Config, {publish_snapshot, Snapshot}),
            ok = config_call(Config, {end_publication, Token, 1}),
            Context = #{
                selected => {Owner, <<"peer">>},
                ingress => Ingress,
                ingress_origin_realm => <<"example.net">>,
                doic_capabilities => #{loss => true, peer_report => true},
                revisions => #{<<"peer">> => 1, <<"ingress">> => 1},
                fields => #{
                    peer_id => <<"ingress">>,
                    destination_realm => <<"example.net">>,
                    application_id => 16777251,
                    command_code => 316
                }
            },
            Report = #{
                application_id => 16777251,
                scope => peer,
                target => <<"peer.example.net">>,
                sequence => 1,
                reduction => 25,
                validity => 30,
                algorithm => loss
            },
            ?assertEqual(
                {ok, applied}, opendsc_registry:doic_apply(Owner, <<"peer">>, Context, Report)
            ),
            Pool = [
                #{peer_id => <<"peer">>, priority => 10, weight => 1},
                #{peer_id => <<"ingress">>, priority => 1, weight => 1}
            ],
            Candidates = [{Owner, <<"peer">>}, {Ingress, <<"ingress">>}],
            ?assertMatch(
                {ok, #{
                    selected := {Ingress, #{peer_id := <<"ingress">>}},
                    abated := [{Owner, <<"peer">>, [peer]}]
                }},
                opendsc_registry:doic_select(
                    Candidates, Pool, Context#{ingress => undefined}, {0, 0, 0}
                )
            ),
            ?assertMatch(
                {selected, Ingress, #{peer_id := <<"ingress">>}, [{Owner, <<"peer">>, [peer]}], _},
                opendsc_diameter_cb:test_select_attempt(
                    [
                        {{Owner, #diameter_caps{}}, <<"peer">>},
                        {{Ingress, #diameter_caps{}}, <<"ingress">>}
                    ],
                    Pool,
                    Context#{ingress => undefined, doic_transaction => #{}, doic_draws => {0, 0, 0}}
                )
            ),
            ?assertMatch(
                {ok, #{selected := none, abated := [{Owner, <<"peer">>, [peer]}]}},
                opendsc_registry:doic_select(
                    [{Owner, <<"peer">>}], Pool, Context#{ingress => undefined}, {0, 0, 0}
                )
            ),
            WrongCaps = #diameter_caps{
                origin_host = {<<"agent.example.net">>, <<"ingress.example.net">>}
            },
            WrongContext = Context#{
                doic_transaction => #{
                    upstream => #{doic => false, peer_report => false},
                    local_identity => <<"agent.example.net">>
                }
            },
            WrongAnswer = validated_test_answer(
                doic_answer(16777251, <<"peer.example.net">>, 2),
                undefined,
                undefined,
                {Ingress, WrongCaps},
                WrongContext
            ),
            ?assertMatch(#diameter_packet{}, WrongAnswer),
            ?assertEqual([], [
                A
             || A <- WrongAnswer#diameter_packet.avps,
                (opendsc_routing:header(A))#diameter_avp.code =:= 623
            ]),
            ?assertMatch(
                {ok, #{sequence := 1, active := true}},
                opendsc_registry:doic_lookup(16777251, peer, <<"peer.example.net">>)
            ),
            Registry = whereis(opendsc_registry),
            ok = sys:suspend(Registry),
            Caller = self(),
            {Sender, SenderMonitor} = spawn_monitor(fun() ->
                Caller !
                    {ingress_report_result, self(),
                        opendsc_registry:doic_apply(Owner, <<"peer">>, Context, Report#{
                            sequence => 2
                        })}
            end),
            try
                await_queued_report(Registry, 100),
                TcpMonitor = monitor(process, IngressTcp),
                exit(IngressTcp, kill),
                receive
                    {'DOWN', TcpMonitor, process, IngressTcp, _} -> ok
                end
            after
                ok = sys:resume(Registry)
            end,
            receive
                {ingress_report_result, Sender, Result} ->
                    ?assertEqual({error, unauthorized}, Result)
            after 1000 -> error(ingress_report_not_released)
            end,
            receive
                {'DOWN', SenderMonitor, process, Sender, _} -> ok
            end,
            ?assertMatch(
                {ok, #{sequence := 1, active := true}},
                opendsc_registry:doic_lookup(16777251, peer, <<"peer.example.net">>)
            ),
            Monitor = monitor(process, Ingress),
            exit(Ingress, kill),
            receive
                {'DOWN', Monitor, process, Ingress, _} -> ok
            end,
            ?assertMatch(
                {ok, #{sequence := 1, active := true}},
                opendsc_registry:doic_lookup(16777251, peer, <<"peer.example.net">>)
            ),
            ?assertEqual(
                {error, unauthorized},
                opendsc_registry:doic_apply(Owner, <<"peer">>, Context, Report#{sequence => 2})
            ),
            Next = make_ref(),
            ok = config_call(Config, {begin_publication, Next, 2}),
            Updated =
                case Change of
                    policy -> Snapshot#{partner_policies => #{<<"peer">> => Policy}};
                    revision -> Snapshot#{peer_revisions => #{<<"peer">> => 1, <<"ingress">> => 2}}
                end,
            ok = config_call(Config, {publish_snapshot, Updated#{version => 2}}),
            ok = config_call(Config, {end_publication, Next, 2}),
            ?assertMatch(
                {ok, #{sequence := 1, active := false}},
                opendsc_registry:doic_lookup(16777251, peer, <<"peer.example.net">>)
            )
        after
            exit(Owner, kill),
            exit(Tcp, kill),
            exit(Ingress, kill),
            exit(IngressTcp, kill)
        end
    end).

shutdown_releases_paused_selection_as_ineligible_test() ->
    with_publication_registry(fun(Config) ->
        ok = config_call(Config, {begin_publication, make_ref(), 1}),
        Caller = self(),
        {Worker, Monitor} = spawn_monitor(fun() ->
            Caller ! {selection, self(), opendsc_registry:routing_peer(Caller, <<"peer">>)}
        end),
        try
            await_doic_waiter(100),
            ok = opendsc_registry:stopping(),
            receive
                {selection, Worker, Result} -> ?assertNot(Result)
            after 1000 -> error(selection_not_released)
            end,
            ?assertNot(opendsc_registry:routing_peer(Caller, <<"peer">>))
        after
            exit(Worker, kill),
            receive
                {'DOWN', Monitor, process, Worker, _} -> ok
            end
        end
    end).

await_doic_waiter(0) ->
    error(selection_not_queued);
await_doic_waiter(Attempts) ->
    case sys:get_state(opendsc_registry) of
        #{doic_waiters := [_ | _]} ->
            ok;
        _ ->
            timer:sleep(10),
            await_doic_waiter(Attempts - 1)
    end.

await_doic_waiter_count(_, 0) ->
    error(conditions_not_queued);
await_doic_waiter_count(Count, Attempts) ->
    case sys:get_state(opendsc_registry) of
        #{doic_waiters := Waiters} when length(Waiters) >= Count -> ok;
        _ ->
            timer:sleep(10),
            await_doic_waiter_count(Count, Attempts - 1)
    end.

with_publication_registry(Fun) ->
    with_publication_registry([], Fun).

with_publication_registry(Peers, Fun) ->
    ?assertEqual(undefined, whereis(opendsc_config)),
    ?assertEqual(undefined, persistent_term:get({opendsc, config}, undefined)),
    Config = spawn(fun configuration_actor/0),
    ConfigMonitor = monitor(process, Config),
    true = register(opendsc_config, Config),
    try
        {ok, Registry} = opendsc_registry:start_link(Peers),
        try
            Fun(Config)
        after
            case whereis(opendsc_registry) of
                Registry -> ok = gen_server:stop(Registry);
                Replacement when is_pid(Replacement) -> ok = gen_server:stop(Replacement);
                undefined -> error(registry_stopped_unexpectedly)
            end
        end
    after
        exit(Config, kill),
        receive
            {'DOWN', ConfigMonitor, process, Config, _} -> ok
        end,
        _ = persistent_term:erase({opendsc, config})
    end.

config_call(Config, Request) ->
    Ref = make_ref(),
    Config ! {request, self(), Ref, Request},
    receive
        {Ref, Result} -> Result
    after 1000 -> error(configuration_actor_timeout)
    end.

configuration_actor() ->
    receive
        {request, Caller, Ref, Request} ->
            Result =
                case Request of
                    {begin_publication, Token, Version} ->
                        opendsc_registry:begin_doic_publication(Token, Version);
                    {begin_timeout, Token, Version} ->
                        try
                            gen_server:call(
                                opendsc_registry, {begin_doic_publication, Token, Version}, 20
                            )
                        of
                            Reply -> Reply
                        catch
                            exit:{timeout, _} -> {error, uncertain}
                        end;
                    {end_publication, Token, Version} ->
                        opendsc_registry:end_doic_publication(Token, Version);
                    {adopt_publication, Version} ->
                        opendsc_registry:adopt_doic_publication(Version);
                    {publish, Version} ->
                        persistent_term:put({opendsc, config}, #{version => Version});
                    {publish_snapshot, Snapshot} ->
                        persistent_term:put({opendsc, config}, Snapshot)
                end,
            Caller ! {Ref, Result},
            configuration_actor()
    end.

unsupported_registry_state_version_test() ->
    State = #{state_version => 999, marker => make_ref()},
    ?assertEqual(
        {error, {unsupported_state_version, 999}},
        opendsc_registry:code_change(previous, State, [])
    ).

rejected_record_upgrade_is_atomic_test() ->
    Table = ets:new(doic_upgrade_fixture, [set, private]),
    try
        Legacy = {{route, <<"legacy.example">>}, #{realm => <<"legacy.example">>}},
        Unknown = {
            {route, <<"unknown.example">>},
            #{record_version => 999, realm => <<"unknown.example">>}
        },
        true = ets:insert(Table, [Legacy, Unknown]),
        ?assertEqual(
            {error, unsupported_route_record_version},
            opendsc_registry:code_change(previous, #{state_version => 2, table => Table}, [])
        ),
        ?assertEqual([Legacy], ets:lookup(Table, element(1, Legacy))),
        ?assertEqual([Unknown], ets:lookup(Table, element(1, Unknown)))
    after
        ets:delete(Table)
    end.

unsupported_doic_record_upgrade_is_rejected_test() ->
    Table = ets:new(doic_upgrade_fixture, [set, private]),
    try
        Valid = {{doic, {1, host, <<"one.example">>}}, #{
            record_version => 1,
            source_owner => self(),
            source_peer => <<"peer">>,
            authorization => valid_test_doic_authorization(),
            sequence => 1,
            reduction => 25,
            algorithm => loss,
            expiry => erlang:monotonic_time(millisecond) + 1000,
            active => true
        }},
        Unknown = {{doic_recovery, {1, host, <<"two.example">>}}, #{record_version => 2}},
        true = ets:insert(Table, [Valid, Unknown]),
        ?assertEqual(
            {error, unsupported_doic_record_version},
            opendsc_registry:code_change(previous, #{state_version => 4, table => Table}, [])
        ),
        ?assertEqual(
            {error, unsupported_doic_record_version},
            opendsc_registry:code_change(previous, #{state_version => 3, table => Table}, [])
        ),
        ?assertEqual(
            {error, unsupported_doic_record_version},
            opendsc_registry:code_change(previous, #{state_version => 5, table => Table}, [])
        ),
        ?assertEqual([Valid], ets:lookup(Table, element(1, Valid))),
        ?assertEqual([Unknown], ets:lookup(Table, element(1, Unknown))),
        true = ets:delete(Table, element(1, Unknown)),
        State = #{
            state_version => 6,
            table => Table,
            doic_alarm_peers => #{},
            doic_alarm_timer => undefined
        },
        ?assertEqual({ok, State}, opendsc_registry:code_change(previous, State, [])),
        ?assertEqual([Valid], ets:lookup(Table, element(1, Valid)))
    after
        ets:delete(Table)
    end.

malformed_doic_records_reject_upgrade_test() ->
    Table = ets:new(doic_upgrade_fixture, [set, private]),
    try
        Key = {1, host, <<"peer.example.net">>},
        Incomplete = #{record_version => 1, active => true},
        true = ets:insert(Table, {{doic, Key}, Incomplete}),
        lists:foreach(
            fun(Version) ->
                ?assertEqual(
                    {error, invalid_doic_record},
                    opendsc_registry:code_change(
                        previous, #{state_version => Version, table => Table}, []
                    )
                )
            end,
            [2, 3, 4, 5, 6]
        ),
        true = ets:delete(Table, {doic, Key}),
        true = ets:insert(Table, {{doic_recovery, Key}, #{record_version => 1, deadline => 5}}),
        ?assertEqual(
            {error, invalid_doic_record},
            opendsc_registry:code_change(previous, #{state_version => 4, table => Table}, [])
        )
    after
        ets:delete(Table)
    end.

malformed_doic_record_lookup_fails_closed_test() ->
    with_publication_registry(fun(Config) ->
        Table = ets:new(doic_lookup_fixture, [set, private]),
        try
            ok = config_call(Config, {publish_snapshot, #{version => 1}}),
            Key = {1, host, <<"peer.example.net">>},
            true = ets:insert(
                Table,
                {{doic, Key}, #{
                    record_version => 1,
                    source_owner => self(),
                    source_peer => <<"peer">>,
                    authorization => valid_test_doic_authorization(),
                    sequence => 1
                }}
            ),
            State = #{table => Table, stopping => false, doic_publication => {ready, Config, 1}},
            ?assertEqual(
                {reply, {error, invalid_doic_record}, State},
                opendsc_registry:handle_call(
                    {doic_lookup, 1, host, <<"peer.example.net">>}, {self(), make_ref()}, State
                )
            )
        after
            ets:delete(Table)
        end
    end).

malformed_alarm_records_do_not_clear_or_crash_test() ->
    Table = ets:new(doic_alarm_fixture, [set, private]),
    try
        State = #{
            table => Table,
            doic_alarm_peers => #{<<"peer">> => true},
            doic_alarm_timer => undefined
        },
        Key = {1, host, <<"peer.example.net">>},
        Record = #{
            record_version => 1,
            source_owner => self(),
            source_peer => <<"peer">>,
            authorization => valid_test_doic_authorization(),
            sequence => 1,
            reduction => 25,
            algorithm => loss,
            expiry => erlang:monotonic_time(millisecond) - 1,
            active => true
        },
        MissingFields = [
            maps:remove(Field, Record)
         || Field <- [
                source_owner,
                source_peer,
                authorization,
                sequence,
                reduction,
                algorithm,
                expiry,
                active
            ]
        ],
        InvalidFields = [
            Record#{source_owner => invalid},
            Record#{source_peer => invalid},
            Record#{authorization => invalid},
            Record#{authorization => #{}},
            Record#{authorization => (valid_test_doic_authorization())#{revisions => invalid}},
            Record#{authorization => (valid_test_doic_authorization())#{ingress => invalid}},
            Record#{sequence => -1},
            Record#{sequence => 16#10000000000000000},
            Record#{reduction => 101},
            Record#{algorithm => invalid},
            Record#{expiry => invalid},
            Record#{active => invalid}
        ],
        lists:foreach(
            fun(Invalid) ->
                true = ets:insert(Table, {{doic, Key}, Invalid}),
                ?assertEqual(
                    {noreply, State},
                    opendsc_registry:handle_info(doic_conditions_changed, State)
                )
            end,
            [#{record_version => 2}, #{record_version => 1, active => true}] ++
                MissingFields ++ InvalidFields
        ),
        lists:foreach(
            fun(InvalidKey) ->
                true = ets:delete(Table, {doic, Key}),
                true = ets:insert(Table, {{doic, InvalidKey}, Record}),
                ?assertEqual(
                    {noreply, State},
                    opendsc_registry:handle_info(doic_conditions_changed, State)
                ),
                true = ets:delete(Table, {doic, InvalidKey})
            end,
            [invalid, {-1, host, <<"peer.example.net">>}, {1, invalid, <<"peer.example.net">>}]
        )
    after
        ets:delete(Table)
    end.

valid_test_doic_authorization() ->
    #{
        selected => {self(), <<"peer">>},
        ingress => undefined,
        revisions => #{<<"peer">> => 1},
        fields => #{
            destination_realm => <<"example.net">>, application_id => 1, command_code => 316
        }
    }.

remote_doic_owner_lookup_fails_closed_test() ->
    with_publication_registry(fun(Config) ->
        ok = config_call(Config, {publish_snapshot, #{version => 1}}),
        ok = config_call(Config, {adopt_publication, 1}),
        Registry = whereis(opendsc_registry),
        Key = {1, host, <<"peer.example.net">>},
        Remote = remote_fixture_pid(),
        _ = sys:replace_state(Registry, fun(State) ->
            true = ets:insert(maps:get(table, State), {{doic, Key}, remote_owner_record(Remote)}),
            State
        end),
        ?assertEqual(
            {error, invalid_doic_record},
            opendsc_registry:doic_lookup(1, host, <<"peer.example.net">>)
        ),
        ?assert(is_process_alive(Registry))
    end).

remote_routing_owner_is_unauthorized_test() ->
    with_publication_registry(fun(Config) ->
        ok = config_call(Config, {publish_snapshot, #{
            version => 1,
            peer_revisions => #{<<"peer">> => 1},
            partner_policies => #{}
        }}),
        ok = config_call(Config, {adopt_publication, 1}),
        Context = #{
            ingress => undefined,
            revisions => #{<<"peer">> => 1},
            fields => #{
                destination_realm => <<"example.net">>, application_id => 1, command_code => 316
            }
        },
        Registry = whereis(opendsc_registry),
        ?assertNot(opendsc_registry:routing_authorized(remote_fixture_pid(), <<"peer">>, Context)),
        ?assert(is_process_alive(Registry))
    end).

remote_doic_owners_preserve_alarms_and_reject_upgrade_test() ->
    {ok, Registry} = opendsc_registry:start_link([]),
    try
        Key = {1, host, <<"peer.example.net">>},
        Remote = remote_fixture_pid(),
        Report = (remote_owner_record(Remote))#{expiry => erlang:monotonic_time(millisecond) - 1},
        Recovery = #{
            record_version => 1,
            source_owner => Remote,
            expiry => 0,
            deadline => 30000
        },
        RemoteIngress = (remote_owner_record(self()))#{
            authorization => (valid_test_doic_authorization())#{
                ingress => Remote,
                ingress_origin_realm => <<"example.net">>,
                fields => #{
                    peer_id => <<"peer">>,
                    destination_realm => <<"example.net">>,
                    application_id => 1,
                    command_code => 316
                }
            }
        },
        lists:foreach(
            fun({Kind, Record}) ->
                _ = sys:replace_state(Registry, fun(State) ->
                    Table = maps:get(table, State),
                    true = ets:insert(Table, {{Kind, Key}, Record}),
                    State#{doic_alarm_peers => #{<<"peer">> => true}}
                end),
                Registry ! doic_conditions_changed,
                ?assertMatch(
                    #{doic_alarm_peers := #{<<"peer">> := true}}, sys:get_state(Registry)
                ),
                ok = opendsc_registry:service_event({peer_down, Remote}),
                ?assertMatch(
                    #{doic_alarm_peers := #{<<"peer">> := true}}, sys:get_state(Registry)
                ),
                ok = sys:suspend(Registry),
                try
                    ?assertEqual(
                        {error, {error, invalid_doic_record}},
                        sys:change_code(Registry, opendsc_registry, previous, [])
                    )
                after
                    ok = sys:resume(Registry)
                end,
                _ = sys:replace_state(Registry, fun(State) ->
                    true = ets:delete(maps:get(table, State), {Kind, Key}),
                    State
                end)
            end,
            [{doic, Report}, {doic, RemoteIngress}, {doic_recovery, Recovery}]
        ),
        ?assert(is_process_alive(Registry))
    after
        ok = gen_server:stop(Registry)
    end.

remote_fixture_pid() ->
    Remote = binary_to_term(<<131, 88, 100, 0, 14, "remote@invalid", 0:32, 0:32, 0:32>>),
    ?assertNotEqual(node(), node(Remote)),
    Remote.

remote_owner_record(Remote) ->
    #{
        record_version => 1,
        source_owner => Remote,
        source_peer => <<"peer">>,
        authorization => (valid_test_doic_authorization())#{selected => {Remote, <<"peer">>}},
        sequence => 1,
        reduction => 25,
        algorithm => loss,
        expiry => erlang:monotonic_time(millisecond) + 60000,
        active => true
    }.

malformed_recovery_survives_owner_cleanup_and_service_stop_test() ->
    {ok, Registry} = opendsc_registry:start_link([]),
    try
        Key = {1, host, <<"peer.example.net">>},
        _ = sys:replace_state(Registry, fun(State) ->
            true = ets:insert(
                maps:get(table, State),
                {
                    {doic_recovery, Key}, #{record_version => 1}
                }
            ),
            State#{doic_alarm_peers => #{<<"peer">> => true}}
        end),
        ok = opendsc_registry:service_event({peer_down, self()}),
        ok = opendsc_registry:service_event(stop),
        ?assertMatch(#{doic_alarm_peers := #{<<"peer">> := true}}, sys:get_state(Registry)),
        ok = sys:suspend(Registry),
        try
            ?assertEqual(
                {error, {error, invalid_doic_record}},
                sys:change_code(Registry, opendsc_registry, previous, [])
            )
        after
            ok = sys:resume(Registry)
        end,
        ?assert(is_process_alive(Registry))
    after
        ok = gen_server:stop(Registry)
    end.

unsupported_live_upgrade_preserves_registry_state_test() ->
    {ok, Registry} = opendsc_registry:start_link([]),
    try
        State = sys:replace_state(Registry, fun(Current) ->
            Current#{state_version => 999}
        end),
        ok = sys:suspend(Registry),
        try
            ?assertMatch(
                {error, {error, {unsupported_state_version, 999}}},
                sys:change_code(Registry, opendsc_registry, previous, [])
            )
        after
            ok = sys:resume(Registry)
        end,
        ?assertEqual(State, sys:get_state(Registry))
    after
        ok = gen_server:stop(Registry)
    end.

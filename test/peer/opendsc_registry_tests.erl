-module(opendsc_registry_tests).
-include_lib("eunit/include/eunit.hrl").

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
        associate(Owner, Tcp, accept, undefined, {127, 0, 0, 1}),
        [{{owner, Owner}, #{ref := Ref}}] = records(Owner),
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
    Out = (peer())#{direction => outbound, port => 3869},
    with_registry([Out], fun(Owner, Tcp, _) ->
        associate(Owner, Tcp, connect, Out, {127, 0, 0, 1}),
        ok = opendsc_registry:socket_failed(Tcp, econnrefused),
        Owner ! stop,
        await_dead(Owner),
        Logs = logs([]),
        [Failure] = [L || #{<<"event">> := <<"diameter.peer.connect_failed">>} = L <- Logs],
        ?assertEqual(3869, opendsc_log_test_helpers:field(Failure, <<"remote_port">>)),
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
        associate(Owner, Tcp, accept, undefined, {127, 0, 0, 1}),
        ?assertEqual(ok, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)),
        [{{owner, Owner}, #{ref := Ref}}] = records(Owner),
        exit(Owner, {shutdown, failed_exchange}),
        exit(Tcp, kill),
        await_dead(Owner),
        await_dead(Tcp),
        associate(Other, Other, accept, undefined, {127, 0, 0, 1}),
        ?assertEqual(ok, opendsc_registry:admit(Other, <<"in.example.net">>, <<"example.net">>)),
        ok = opendsc_registry:service_event({closed, Ref, {capabilities, 5010}, []}),
        timer:sleep(1100),
        ?assertEqual([], records(Owner)),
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
        Parent = self(),
        _ = sys:replace_state(opendsc_registry, fun(#{table := T} = State) ->
            Parent ! {retained, ets:lookup(T, {owner, Owner})},
            State
        end),
        receive
            {retained, Records} -> ?assertEqual([], Records)
        after 1000 -> ?assert(false)
        end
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
                ?assertMatch([_], records(Owner)),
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
                ?assertEqual([], records(Owner))
            end)
        end,
        [subscription_first, terminal_first]
    ).

records(Owner) ->
    Parent = self(),
    _ = sys:replace_state(opendsc_registry, fun(#{table := T} = State) ->
        Parent ! {records, ets:lookup(T, {owner, Owner})},
        State
    end),
    receive
        {records, Records} -> Records
    after 1000 -> ?assert(false)
    end.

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
    ok = opendsc_registry:begin_owner(Owner, make_ref(), Type, Peer),
    ok = opendsc_registry:endpoints(Tcp, socket, Address, 3868, Address, 3869),
    ok = opendsc_registry:attach(Owner, Tcp).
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
            associate(Owner, Tcp, accept, undefined, {127, 0, 0, 1}),
            ?assertEqual(
                ok, opendsc_registry:admit(Owner, <<"in.example.net">>, <<"example.net">>)
            ),
            [{{owner, Owner}, #{ref := Ref}}] = records(Owner),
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
        associate(Owner, Tcp, accept, undefined, {127, 0, 0, 1}),
        [{{owner, Owner}, #{ref := Ref}}] = records(Owner),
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

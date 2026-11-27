-module(opendsc_alarm_tests).
-include_lib("eunit/include/eunit.hrl").

unavailable_manager_returns_errors_test() ->
    ?assertEqual({error, unavailable}, opendsc_alarm:active()),
    ?assertEqual({error, unavailable}, opendsc_alarm:history(0)),
    ?assertEqual({error, unavailable}, opendsc_alarm:history_query(#{})),
    ?assertEqual(
        {error, unavailable}, opendsc_alarm:ack({peer_down, {peer, <<"peer-1">>}}, <<"operator">>)
    ),
    ?assertEqual(
        {error, unavailable}, opendsc_alarm:raise(peer_down, {peer, <<"peer-1">>}, major, #{})
    ).

unavailable_store_returns_errors_test() ->
    {ok, Manager} = opendsc_alarm:start_link(),
    try
        ?assertEqual({error, unavailable}, opendsc_alarm:active()),
        ?assertEqual({error, unavailable}, opendsc_alarm:history(0)),
        ?assertEqual({error, unavailable}, opendsc_alarm:history_query(#{})),
        ?assertEqual(
            {error, unavailable},
            opendsc_alarm:ack({peer_down, {peer, <<"peer-1">>}}, <<"operator">>)
        )
    after
        gen_server:stop(Manager)
    end.

unavailable_handler_returns_error_test() ->
    with_manager(fun() ->
        ok = gen_event:delete_handler(alarm_handler, opendsc_alarm_handler, []),
        try
            ?assertEqual(
                {error, unavailable},
                opendsc_alarm:raise(peer_down, {peer, <<"peer-1">>}, major, #{})
            )
        after
            ok = gen_event:add_handler(
                alarm_handler, opendsc_alarm_handler, {mirror, whereis(opendsc_alarm_store)}
            )
        end
    end).

alarm_lifecycle_test() ->
    with_manager(fun() ->
        Key = {peer_down, {peer, <<"peer-1">>}},
        ok = opendsc_alarm:raise(peer_down, {peer, <<"peer-1">>}, major, #{}),
        [Raised] = await_active(1),
        ?assertEqual(Key, maps:get(key, Raised)),
        ?assertEqual(major, maps:get(severity, Raised)),
        ok = opendsc_alarm:ack(Key, <<"operator">>),
        ok = opendsc_alarm:ack(Key, <<"other">>),
        [Acknowledged] = opendsc_alarm:active(),
        ?assertEqual(true, maps:get(acknowledged, Acknowledged)),
        ?assertEqual(<<"operator">>, maps:get(operator, Acknowledged)),
        ok = opendsc_alarm:raise(peer_down, {peer, <<"peer-1">>}, critical, #{}),
        [Escalated] = await_severity(critical),
        ?assertEqual(false, maps:get(acknowledged, Escalated)),
        ?assertEqual(undefined, maps:get(operator, Escalated)),
        ok = opendsc_alarm:clear(peer_down, {peer, <<"peer-1">>}),
        [] = await_active(0),
        ?assertEqual({error, not_found}, opendsc_alarm:ack(Key, <<"operator">>)),
        ?assertEqual(3, length(opendsc_alarm:history(3)))
    end).

overload_alarms_are_independent_and_clearable_test() ->
    with_manager(fun() ->
        Peer = {peer, <<"peer-1">>},
        Node = {node, node()},
        ok = opendsc_alarm:raise(peer_overloaded, Peer, major, #{}),
        ok = opendsc_alarm:raise(local_overload, Node, major, #{}),
        Alarms = await_active(2),
        ?assertEqual(
            lists:sort([{peer_overloaded, Peer}, {local_overload, Node}]),
            lists:sort([maps:get(key, Alarm) || Alarm <- Alarms])
        ),
        ok = opendsc_alarm:clear(peer_overloaded, Peer),
        [Remaining] = await_active(1),
        ?assertEqual({local_overload, Node}, maps:get(key, Remaining)),
        ok = opendsc_alarm:clear(local_overload, Node),
        ?assertEqual([], await_active(0))
    end).

manager_restart_preserves_state_test() ->
    with_manager(fun() ->
        Key = {peer_down, {peer, <<"peer-1">>}},
        ok = opendsc_alarm:raise(peer_down, {peer, <<"peer-1">>}, major, #{}),
        [_] = await_active(1),
        ok = opendsc_alarm:ack(Key, <<"operator">>),
        ok = gen_server:stop(opendsc_alarm),
        {ok, _} = opendsc_alarm:start_link(),
        [Alarm] = opendsc_alarm:active(),
        ?assertEqual(true, maps:get(acknowledged, Alarm)),
        ?assertEqual(2, length(opendsc_alarm:history(3)))
    end).

reject_unconfigured_peer_test() ->
    with_manager(fun() ->
        ?assertEqual(
            {error, invalid_alarm},
            opendsc_alarm:raise(peer_down, {peer, <<"unconfigured">>}, major, #{})
        ),
        ?assertEqual([], opendsc_alarm:active())
    end).

sctp_path_alarm_uses_configured_peer_and_remote_address_test() ->
    with_manager(fun() ->
        Previous = persistent_term:get({opendsc, config}, undefined),
        Peer = #{
            id => <<"peer/one">>,
            transport => sctp,
            addresses => [{127, 0, 0, 2}]
        },
        Object = {peer, <<"peer/one/127.0.0.2">>},
        try
            persistent_term:put({opendsc, config}, #{
                peer_revisions => #{<<"peer/one">> => one},
                operational => #{peers => [Peer]}
            }),
            ok = opendsc_alarm:raise(sctp_path_down, Object, minor, #{reason => sctp_path_down}),
            ?assertMatch([#{key := {sctp_path_down, Object}}], await_active(1)),
            ?assertEqual(
                {error, invalid_alarm},
                opendsc_alarm:raise(
                    sctp_path_down, {peer, <<"peer/one/127.0.0.3">>}, minor, #{}
                )
            ),
            ?assertEqual(
                {error, invalid_alarm},
                opendsc_alarm:raise(sctp_path_down, {peer, <<"unknown/127.0.0.2">>}, minor, #{})
            ),
            persistent_term:put({opendsc, config}, #{
                peer_revisions => #{}, operational => #{peers => []}
            }),
            ok = opendsc_alarm:clear(sctp_path_down, Object),
            ?assertEqual([], await_active(0))
        after
            case Previous of
                undefined -> persistent_term:erase({opendsc, config});
                _ -> persistent_term:put({opendsc, config}, Previous)
            end
        end
    end).

condition_transitions_are_fenced_by_committed_version_test() ->
    with_manager(fun() ->
        Key = {peer_down, {peer, <<"peer-1">>}},
        Previous = persistent_term:get({opendsc, config}, undefined),
        Authority = spawn(fun() ->
            receive
                stop -> ok
            end
        end),
        true = register(opendsc_config, Authority),
        try
            persistent_term:put({opendsc, config}, #{
                version => 1,
                peer_revisions => #{<<"peer-1">> => one},
                routing => #{realms => #{<<"old.realm">> => true}}
            }),
            ?assertEqual(
                {error, stale_configuration},
                opendsc_alarm:condition(0, {raise, peer_down, {peer, <<"peer-1">>}, major})
            ),
            ok = opendsc_alarm:condition(
                1, {raise, peer_down, {peer, <<"peer-1">>}, major}
            ),
            [_] = await_active(1),
            persistent_term:put({opendsc, config}, #{
                version => 2,
                peer_revisions => #{<<"peer-2">> => two},
                routing => #{realms => #{<<"new.realm">> => true}}
            }),
            ?assertEqual(
                {error, stale_configuration},
                opendsc_alarm:condition(1, {clear, peer_down, {peer, <<"peer-1">>}})
            ),
            ?assertMatch([#{key := Key}], opendsc_alarm:active()),
            ?assertEqual(
                {error, invalid_alarm},
                opendsc_alarm:raise(peer_down, {peer, <<"peer-1">>}, major, #{})
            ),
            ok = opendsc_alarm:condition(2, {clear, peer_down, {peer, <<"peer-1">>}}),
            ?assertEqual(
                {error, not_found},
                opendsc_alarm:condition(2, {clear, peer_down, {peer, <<"peer-1">>}})
            ),
            Node = {node, node()},
            ok = opendsc_alarm:condition(2, {raise, local_overload, Node, major}),
            ?assertMatch([#{key := {local_overload, Node}}], await_active(1)),
            ?assertEqual(
                {error, stale_configuration},
                opendsc_alarm:condition(1, {clear, local_overload, Node})
            ),
            ok = opendsc_alarm:condition(2, {clear, local_overload, Node}),
            ?assertEqual([], await_active(0)),
            ok = opendsc_alarm:condition(
                2, {raise, realm_unreachable, {realm, <<"new.realm">>}, critical}
            ),
            ?assertEqual(
                {error, invalid_alarm},
                opendsc_alarm:condition(
                    2, {raise, realm_unreachable, {realm, <<"old.realm">>}, critical}
                )
            ),
            true = unregister(opendsc_config),
            ?assertEqual(
                {error, stale_configuration},
                opendsc_alarm:condition(
                    2, {clear, realm_unreachable, {realm, <<"new.realm">>}}
                )
            )
        after
            case whereis(opendsc_config) of
                Authority -> unregister(opendsc_config);
                undefined -> ok
            end,
            Monitor = monitor(process, Authority),
            Authority ! stop,
            receive
                {'DOWN', Monitor, process, Authority, _} -> ok
            after 1000 -> error(configuration_authority_shutdown_timeout)
            end,
            case Previous of
                undefined -> persistent_term:erase({opendsc, config});
                _ -> persistent_term:put({opendsc, config}, Previous)
            end
        end
    end).

reject_invalid_disk_identity_test() ->
    with_manager(fun() ->
        ?assertEqual(
            {error, invalid_alarm},
            opendsc_alarm:raise(disk_almost_full, {disk, <<255>>}, major, #{})
        ),
        ?assertEqual([], opendsc_alarm:active())
    end).

environmental_clear_without_evidence_is_rejected_test() ->
    {ok, _} = application:ensure_all_started(sasl),
    {ok, Sup} = opendsc_alarm_sup:start_test_link(
        #{alarm_history_limit => 10, routes => []}, []
    ),
    Objects = [{memory_high, {node, node()}}, {disk_almost_full, {disk, <<"/f5-test">>}}],
    try
        lists:foreach(
            fun({Type, Object}) ->
                ok = opendsc_alarm:raise(Type, Object, major, #{}),
                ?assertEqual({error, measurement_required}, opendsc_alarm:clear(Type, Object))
            end,
            Objects
        ),
        ?assertEqual(2, length(opendsc_alarm:active())),
        ?assertEqual([raised, raised], [maps:get(transition, T) || T <- opendsc_alarm:history(10)])
    after
        unlink(Sup),
        Ref = erlang:monitor(process, Sup),
        exit(Sup, shutdown),
        receive
            {'DOWN', Ref, process, Sup, _} -> ok
        after 1000 -> error(supervisor_shutdown_timeout)
        end,
        lists:foreach(
            fun({Type, Object}) ->
                ok = gen_event:sync_notify(
                    alarm_handler, {clear_alarm, {opendsc_alarm, Type, Object}}
                )
            end,
            Objects
        )
    end.

history_eviction_and_new_occurrence_test() ->
    with_manager(fun() ->
        Key = {peer_down, {peer, <<"peer-1">>}},
        ok = opendsc_alarm:raise(peer_down, {peer, <<"peer-1">>}, major, #{}),
        [_] = await_active(1),
        ok = opendsc_alarm:ack(Key, <<"operator">>),
        ok = opendsc_alarm:clear(peer_down, {peer, <<"peer-1">>}),
        [] = await_active(0),
        ok = opendsc_alarm:raise(peer_down, {peer, <<"peer-1">>}, major, #{}),
        [New] = await_active(1),
        ?assertEqual(false, maps:get(acknowledged, New)),
        ?assertEqual(undefined, maps:get(operator, New)),
        ?assertEqual(
            [acknowledged, cleared, raised],
            [maps:get(transition, T) || T <- opendsc_alarm:history(3)]
        ),
        ?assertEqual([], opendsc_alarm:history(0)),
        ?assertEqual({error, invalid_limit}, opendsc_alarm:history(4)),
        ?assertEqual({error, invalid_limit}, opendsc_alarm:history(-1))
    end).

raise_with_bounded_reason_test() ->
    with_manager(fun() ->
        ok = opendsc_alarm:raise(peer_down, {peer, <<"peer-1">>}, major, #{
            reason => watchdog_timeout
        }),
        [Alarm] = await_active(1),
        ?assertEqual(#{reason => watchdog_timeout}, maps:get(details, Alarm)),
        ?assertEqual(
            {error, invalid_alarm},
            opendsc_alarm:raise(peer_down, {peer, <<"peer-1">>}, major, #{reason => <<"raw-value">>})
        )
    end).

transition_logging_test() ->
    Previous = logger:get_primary_config(),
    ok = logger:set_primary_config(level, all),
    ok = logger:add_handler(opendsc_alarm_capture, opendsc_capture_handler, #{
        level => all, config => #{owner => self()}
    }),
    try
        with_manager(fun() ->
            Key = {peer_down, {peer, <<"peer-1">>}},
            ok = opendsc_alarm:raise(peer_down, {peer, <<"peer-1">>}, major, #{}),
            [_] = await_active(1),
            Raised = receive_event(<<"alarm.raised">>),
            ?assertEqual(
                <<"peer_down">>, maps:get(<<"alarm_type">>, maps:get(<<"details">>, Raised))
            ),
            ok = opendsc_alarm:ack(Key, <<"synthetic-private-operator">>),
            Ack = receive_event(<<"alarm.acknowledged">>),
            ?assertEqual(
                nomatch,
                binary:match(iolist_to_binary(json:encode(Ack)), <<"synthetic-private-operator">>)
            )
        end)
    after
        ok = logger:remove_handler(opendsc_alarm_capture),
        ok = logger:set_primary_config(level, maps:get(level, Previous))
    end.

receive_event(Name) ->
    receive
        {json_log, Bytes} ->
            Event = json:decode(Bytes),
            case maps:get(<<"event">>, Event) of
                Name -> Event;
                _ -> receive_event(Name)
            end
    after 1000 ->
        error({missing_event, Name})
    end.

with_manager(Fun) ->
    {ok, _} = application:ensure_all_started(sasl),
    {ok, Store} = opendsc_alarm_store:start_link(#{
        alarm_history_limit => 3, alarm_peers => [<<"peer-1">>], alarm_realms => []
    }),
    ok = gen_event:add_handler(alarm_handler, opendsc_alarm_handler, {mirror, Store}),
    {ok, _} = opendsc_alarm:start_link(),
    try
        Fun()
    after
        [
            begin
                {Type, Object} = maps:get(key, Alarm),
                ok = opendsc_alarm:clear(Type, Object)
            end
         || Alarm <- opendsc_alarm_store:active(), whereis(opendsc_alarm) =/= undefined
        ],
        case whereis(opendsc_alarm) of
            undefined -> ok;
            _ -> gen_server:stop(opendsc_alarm)
        end,
        ok = gen_event:delete_handler(alarm_handler, opendsc_alarm_handler, []),
        gen_server:stop(Store)
    end.

await_active(Count) ->
    await(
        fun() ->
            Active = opendsc_alarm:active(),
            case length(Active) =:= Count of
                true -> {ok, Active};
                false -> retry
            end
        end,
        100
    ).

await_severity(Severity) ->
    await(
        fun() ->
            Active = opendsc_alarm:active(),
            case Active of
                [#{severity := Severity}] -> {ok, Active};
                _ -> retry
            end
        end,
        100
    ).

await(Fun, Attempts) when Attempts > 0 ->
    case Fun() of
        {ok, Value} ->
            Value;
        retry ->
            timer:sleep(10),
            await(Fun, Attempts - 1)
    end;
await(_, 0) ->
    error(alarm_timeout).

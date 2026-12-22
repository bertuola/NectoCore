-module(opendsc_sctp_transport_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("kernel/include/inet_sctp.hrl").

poller_initialization_retries_test_() ->
    {timeout, 6, fun poller_initialization_retries/0}.

poller_initialization_retries() ->
    Parent = self(),
    Remote = {127, 0, 0, 3},
    Query = fun
        (_, {peernames, _}) ->
            case get(initialization_attempted) of
                undefined ->
                    put(initialization_attempted, 1),
                    Parent ! {initialization_failed, self()},
                    {error, closed};
                1 ->
                    put(initialization_attempted, 2),
                    {error, closed};
                2 ->
                    Parent ! {initialization_retried, self()},
                    {ok, [{Remote, 3868}]}
            end;
        (_, {getopts, {sctp_status, _}}) ->
            {ok, [{sctp_status, #sctp_status{}}]};
        (_, {getopts, {sctp_get_peer_addr_info, _}}) ->
            Parent ! {path_queried, self()},
            {error, closed}
    end,
    with_queries(Query, fun(Owner) ->
        ok = opendsc_sctp_transport:start_poller(Owner, synthetic_socket, 1),
        Poller = receive
            {initialization_failed, Pid} -> Pid
        after 2500 -> error(initialization_not_attempted)
        end,
        Monitor = monitor(process, Poller),
        receive
            {initialization_retried, Poller} -> ok
        after 2500 -> error(initialization_not_retried)
        end,
        receive
            {path_queried, Poller} -> ok
        after 1000 -> error(path_monitor_not_started)
        end,
        ?assertEqual(
            [<<"sctp_monitor_initialization_failed">>, <<"sctp_path_query_failed">>],
            diagnostics()
        ),
        Owner ! stop,
        receive
            {'DOWN', Monitor, process, Poller, normal} -> ok
        after 1500 -> error(poller_survived_owner)
        end
    end).

failed_initialization_monitor_follows_owner_test_() ->
    {timeout, 4, fun failed_initialization_monitor_follows_owner/0}.

failed_initialization_monitor_follows_owner() ->
    Parent = self(),
    Query = fun(_, _) ->
        Parent ! {failed_query, self()},
        {error, closed}
    end,
    with_queries(Query, fun(Owner) ->
        ok = opendsc_sctp_transport:start_poller(Owner, synthetic_socket, 1),
        Poller = receive
            {failed_query, Pid} -> Pid
        after 2500 -> error(initialization_not_attempted)
        end,
        Monitor = monitor(process, Poller),
        Owner ! stop,
        receive
            {'DOWN', Monitor, process, Poller, normal} -> ok
        after 1000 -> error(failed_monitor_survived_owner)
        end
    end).

failed_path_queries_preserve_state_and_retry_test() ->
    Remote = {127, 0, 0, 3},
    Remotes = [{Remote, 3868}],
    States = #{Remote => {false, pending}},
    Failure = fun(_, _) -> {error, closed} end,
    with_queries(Failure, fun(Owner) ->
        {States, Failed} = opendsc_sctp_transport:observe(
            Owner, synthetic_socket, 1, Remotes, States, #{}
        ),
        ?assertEqual(
            {States, Failed},
            opendsc_sctp_transport:observe(Owner, synthetic_socket, 1, Remotes, States, Failed)
        ),
        ?assertEqual([<<"sctp_path_query_failed">>], diagnostics()),
        ok = opendsc_sctp_transport:test_query(fun(_, _) ->
            {ok, [{sctp_get_peer_addr_info, #sctp_paddrinfo{state = inactive}}]}
        end),
        {Recovered, Cleared} = opendsc_sctp_transport:observe(
            Owner, synthetic_socket, 1, Remotes, States, Failed
        ),
        ?assertEqual(#{}, Cleared),
        ok = opendsc_sctp_transport:test_query(Failure),
        {Recovered, _} = opendsc_sctp_transport:observe(
            Owner, synthetic_socket, 1, Remotes, Recovered, Cleared
        ),
        ?assertEqual([<<"sctp_path_query_failed">>], diagnostics()),
        ?assertEqual([], events())
    end).

malformed_path_observations_do_not_invent_state_test() ->
    Remote = {127, 0, 0, 3},
    States = #{Remote => {true, undefined}},
    Query = fun(_, _) ->
        {ok, [{sctp_get_peer_addr_info, #sctp_paddrinfo{state = unexpected}}]}
    end,
    with_queries(Query, fun(Owner) ->
        {States, _} = opendsc_sctp_transport:observe(
            Owner, synthetic_socket, 1, [{Remote, 3868}], States, #{}
        ),
        ?assertEqual([<<"sctp_path_query_failed">>], diagnostics())
    end).

with_queries(Query, Fun) ->
    Old = logger:get_primary_config(),
    ok = logger:set_primary_config(level, all),
    ok = logger:add_handler(
        opendsc_sctp_capture,
        opendsc_capture_handler,
        #{level => all, config => #{owner => self()}}
    ),
    Owner = spawn(fun() -> receive stop -> ok end end),
    try
        ok = opendsc_sctp_transport:test_query(Query),
        Fun(Owner)
    after
        Owner ! stop,
        try
            ok = opendsc_sctp_transport:test_query(undefined)
        after
            logger:remove_handler(opendsc_sctp_capture),
            ok = logger:set_primary_config(level, maps:get(level, Old)),
            _ = diagnostics()
        end
    end.

diagnostics() ->
    receive
        {json_log, Bin} ->
            case json:decode(Bin) of
                #{
                    <<"event">> := <<"diameter.integration.error">>,
                    <<"reason">> := #{<<"category">> := Reason}
                } ->
                    [Reason | diagnostics()];
                _ ->
                    diagnostics()
            end
    after 100 -> []
    end.

initial_ack_does_not_observe_endpoints_test() ->
    erase(opendsc_sctp_endpoints),
    try
        ?assertEqual([], opendsc_sctp_transport:message(ack, false, undefined)),
        ?assertEqual(undefined, get(opendsc_sctp_endpoints))
    after
        erase(opendsc_sctp_endpoints)
    end.

unknown_owner_path_observations_are_ignored_test() ->
    Old = logger:get_primary_config(),
    ok = logger:set_primary_config(level, all),
    ok = logger:add_handler(
        opendsc_sctp_capture,
        opendsc_capture_handler,
        #{level => all, config => #{owner => self()}}
    ),
    try
        A = {127, 0, 0, 3},
        S0 = opendsc_sctp_transport:path_transition(self(), A, false, #{}),
        ?assertMatch(#{A := {ignored, undefined, _}}, S0),
        ?assertEqual([<<"diameter.sctp.path_ignored">>], events()),
        S0 = opendsc_sctp_transport:path_transition(self(), A, false, S0),
        S0 = opendsc_sctp_transport:path_transition(self(), A, true, S0),
        ?assertEqual([], events())
    after
        logger:remove_handler(opendsc_sctp_capture),
        ok = logger:set_primary_config(level, maps:get(level, Old))
    end.

alarm_objects_are_valid_test() ->
    Object = {peer, <<"peer-1/127.0.0.3">>},
    ?assert(necto_alarm_defs_compat:valid(sctp_path_down, Object, minor)),
    ?assert(necto_alarm_defs_compat:valid_details(#{reason => sctp_path_down})),
    ?assert(
        necto_alarm_defs_compat:valid(sctp_parameters_inconsistent, {peer, <<"peer-1">>}, warning)
    ).

events() ->
    receive
        {json_log, Bin} ->
            case maps:get(<<"event">>, json:decode(Bin)) of
                <<"diameter.sctp.path_", _/binary>> = Event -> [Event | events()];
                _ -> events()
            end
    after 100 -> []
    end.

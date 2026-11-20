-module(opendsc_alarm_marker_tests).
-behaviour(gen_event).
-include_lib("eunit/include/eunit.hrl").
-export([init/1, handle_event/2, handle_call/2, handle_info/2, terminate/2, code_change/3]).

repeated_raise_keeps_one_marker_and_unrelated_alarm_test() ->
    {ok, _} = application:ensure_all_started(sasl),
    Peer = <<"marker-risk-test-", (integer_to_binary(erlang:unique_integer([positive])))/binary>>,
    Id = {opendsc_alarm, peer_down, {peer, Peer}},
    External = {opendsc_marker_risk_external, make_ref()},
    ok = gen_event:sync_notify(alarm_handler, {set_alarm, {External, preserved}}),
    {ok, Sup} = opendsc_alarm_sup:start_test_link(
        #{alarm_history_limit => 10, routes => []}, [#{id => Peer}]
    ),
    ok = gen_event:add_handler(alarm_handler, ?MODULE, self()),
    try
        lists:foreach(
            fun(_) -> ok = opendsc_alarm:raise(peer_down, {peer, Peer}, major, #{}) end,
            lists:seq(1, 25)
        ),
        Alarms = gen_event:call(alarm_handler, alarm_handler, get_alarms),
        ?assertEqual(1, length([ok || {Key, _} <- Alarms, Key =:= Id])),
        ?assert(lists:member({External, preserved}, Alarms)),
        ok = opendsc_alarm:raise(peer_down, {peer, Peer}, critical, #{reason => watchdog_timeout}),
        [Updated] = opendsc_alarm:active(),
        ?assertEqual(critical, maps:get(severity, Updated)),
        ?assertEqual(#{reason => watchdog_timeout}, maps:get(details, Updated)),
        receive
            {private_update, Id, {set_alarm, {Id, #{severity := critical}}}} -> ok
        after 1000 ->
            error(missing_private_update)
        end,
        ?assertEqual(
            1,
            length([
                ok
             || {Key, _} <- gen_event:call(alarm_handler, alarm_handler, get_alarms),
                Key =:= Id
            ])
        ),
        ok = opendsc_alarm:clear(peer_down, {peer, Peer}),
        Cleared = gen_event:call(alarm_handler, alarm_handler, get_alarms),
        ?assertEqual([], [Alarm || {Key, _} = Alarm <- Cleared, Key =:= Id]),
        ?assert(lists:member({External, preserved}, Cleared))
    after
        ok = gen_event:delete_handler(alarm_handler, ?MODULE, []),
        unlink(Sup),
        Ref = erlang:monitor(process, Sup),
        exit(Sup, shutdown),
        receive
            {'DOWN', Ref, process, Sup, _} -> ok
        after 1000 ->
            error(supervisor_shutdown_timeout)
        end,
        lists:foreach(
            fun(_) -> ok = gen_event:sync_notify(alarm_handler, {clear_alarm, Id}) end,
            lists:seq(1, 25)
        ),
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, External})
    end.

concurrent_raises_are_serialized_test() ->
    {ok, _} = application:ensure_all_started(sasl),
    Peer = <<"marker-concurrent-", (integer_to_binary(erlang:unique_integer([positive])))/binary>>,
    Id = {opendsc_alarm, peer_down, {peer, Peer}},
    {ok, Sup} = opendsc_alarm_sup:start_test_link(
        #{alarm_history_limit => 10, routes => []}, [#{id => Peer}]
    ),
    Parent = self(),
    try
        [
            spawn(fun() ->
                Parent ! {result, opendsc_alarm:raise(peer_down, {peer, Peer}, major, #{})}
            end)
         || _ <- lists:seq(1, 40)
        ],
        [
            receive
                {result, Result} -> ?assertEqual(ok, Result)
            after 5000 -> error(timeout)
            end
         || _ <- lists:seq(1, 40)
        ],
        ?assertEqual(1, length(opendsc_alarm:active())),
        Alarms = gen_event:call(alarm_handler, alarm_handler, get_alarms),
        ?assertEqual(1, length([ok || {Key, _} <- Alarms, Key =:= Id])),
        ok = opendsc_alarm:clear(peer_down, {peer, Peer})
    after
        unlink(Sup),
        Ref = erlang:monitor(process, Sup),
        exit(Sup, shutdown),
        receive
            {'DOWN', Ref, process, Sup, _} -> ok
        after 1000 -> error(shutdown_timeout)
        end
    end.

event_manager_restart_reconciles_active_marker_test() ->
    {ok, _} = application:ensure_all_started(sasl),
    Peer = <<"marker-restart-", (integer_to_binary(erlang:unique_integer([positive])))/binary>>,
    Id = {opendsc_alarm, peer_down, {peer, Peer}},
    {ok, Sup} = opendsc_alarm_sup:start_test_link(
        #{alarm_history_limit => 10, routes => []}, [#{id => Peer}]
    ),
    try
        ok = opendsc_alarm:raise(peer_down, {peer, Peer}, major, #{}),
        ok = opendsc_alarm:ack({peer_down, {peer, Peer}}, <<"operator">>),
        {adapter, Adapter, worker, _} = lists:keyfind(adapter, 1, supervisor:which_children(Sup)),
        Old = whereis(alarm_handler),
        exit(Old, kill),
        wait_recovered(Old, Id, 300),
        ?assertMatch(
            {adapter, Adapter, worker, _},
            lists:keyfind(adapter, 1, supervisor:which_children(Sup))
        ),
        [Active] = opendsc_alarm:active(),
        ?assertEqual(true, maps:get(acknowledged, Active)),
        ok = opendsc_alarm:clear(peer_down, {peer, Peer})
    after
        unlink(Sup),
        Ref = erlang:monitor(process, Sup),
        exit(Sup, shutdown),
        receive
            {'DOWN', Ref, process, Sup, _} -> ok
        after 1000 -> error(shutdown_timeout)
        end
    end.

mirror_handler_loss_preserves_active_and_unrelated_alarms_test() ->
    {ok, _} = application:ensure_all_started(sasl),
    Peer = <<"marker-mirror-loss-", (integer_to_binary(erlang:unique_integer([positive])))/binary>>,
    Id = {opendsc_alarm, peer_down, {peer, Peer}},
    External = {unrelated_mirror_loss_alarm, make_ref()},
    ok = gen_event:sync_notify(alarm_handler, {set_alarm, {External, preserved}}),
    {ok, Sup} = opendsc_alarm_sup:start_test_link(
        #{alarm_history_limit => 10, routes => []}, [#{id => Peer}]
    ),
    try
        ok = opendsc_alarm:raise(peer_down, {peer, Peer}, major, #{}),
        ok = opendsc_alarm:ack({peer_down, {peer, Peer}}, <<"operator">>),
        ok = gen_event:delete_handler(alarm_handler, opendsc_alarm_handler, []),
        wait_for_mirror_marker(Id, 300),
        [Active] = opendsc_alarm:active(),
        ?assertEqual(true, maps:get(acknowledged, Active)),
        ?assert(
            lists:member(
                {External, preserved}, gen_event:call(alarm_handler, alarm_handler, get_alarms)
            )
        ),
        ok = opendsc_alarm:clear(peer_down, {peer, Peer})
    after
        unlink(Sup),
        Ref = erlang:monitor(process, Sup),
        exit(Sup, shutdown),
        receive
            {'DOWN', Ref, process, Sup, _} -> ok
        after 1000 -> error(shutdown_timeout)
        end,
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, Id}),
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, External})
    end.

wait_for_mirror_marker(Id, Attempts) when Attempts > 0 ->
    case lists:member(opendsc_alarm_handler, gen_event:which_handlers(alarm_handler)) of
        true ->
            wait_for_default_marker(Id, Attempts);
        false ->
            timer:sleep(10),
            wait_for_mirror_marker(Id, Attempts - 1)
    end;
wait_for_mirror_marker(_, 0) ->
    error(mirror_handler_recovery_timeout).

default_handler_loss_reconciles_active_marker_test() ->
    {ok, _} = application:ensure_all_started(sasl),
    ok = logger:add_handler(opendsc_marker_race_capture, opendsc_capture_handler, #{
        level => all, config => #{owner => self()}
    }),
    Peer =
        <<"marker-default-loss-", (integer_to_binary(erlang:unique_integer([positive])))/binary>>,
    Id = {opendsc_alarm, peer_down, {peer, Peer}},
    ExternalBefore = {unrelated_before_handler_loss, make_ref()},
    ExternalAfter = {unrelated_after_handler_loss, make_ref()},
    ok = gen_event:sync_notify(alarm_handler, {set_alarm, {ExternalBefore, discarded}}),
    EventManager = whereis(alarm_handler),
    {ok, Sup} = opendsc_alarm_sup:start_test_link(
        #{alarm_history_limit => 10, routes => []}, [#{id => Peer}]
    ),
    ok = gen_event:add_handler(alarm_handler, ?MODULE, self()),
    try
        ok = opendsc_alarm:raise(peer_down, {peer, Peer}, major, #{}),
        ok = gen_event:delete_handler(alarm_handler, alarm_handler, []),
        ?assertEqual(
            {<<"alarm_handler_lost">>, <<"unrelated_sasl_state_unrecoverable">>},
            receive_default_handler_diagnostic()
        ),
        wait_for_default_marker(Id, 300),
        ?assertEqual(EventManager, whereis(alarm_handler)),
        ?assert(lists:member(?MODULE, gen_event:which_handlers(alarm_handler))),
        Alarms = gen_event:call(alarm_handler, alarm_handler, get_alarms),
        ?assertNot(lists:keymember(ExternalBefore, 1, Alarms)),
        ok = gen_event:sync_notify(alarm_handler, {set_alarm, {ExternalAfter, preserved}}),
        ?assert(
            lists:member(
                {ExternalAfter, preserved}, gen_event:call(alarm_handler, alarm_handler, get_alarms)
            )
        ),
        ?assertEqual(1, length(opendsc_alarm:active())),
        ok = opendsc_alarm:clear(peer_down, {peer, Peer})
    after
        case lists:member(alarm_handler, gen_event:which_handlers(alarm_handler)) of
            true -> ok;
            false -> ok = gen_event:add_handler(alarm_handler, alarm_handler, [])
        end,
        ok = gen_event:delete_handler(alarm_handler, ?MODULE, []),
        ok = logger:remove_handler(opendsc_marker_race_capture),
        unlink(Sup),
        Ref = erlang:monitor(process, Sup),
        exit(Sup, shutdown),
        receive
            {'DOWN', Ref, process, Sup, _} -> ok
        after 1000 -> error(shutdown_timeout)
        end,
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, Id}),
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, ExternalAfter})
    end.

missing_default_handler_at_startup_is_restored_test() ->
    {ok, _} = application:ensure_all_started(sasl),
    ok = logger:add_handler(opendsc_marker_race_capture, opendsc_capture_handler, #{
        level => all, config => #{owner => self()}
    }),
    ok = gen_event:delete_handler(alarm_handler, alarm_handler, []),
    try
        {ok, Sup} = opendsc_alarm_sup:start_test_link(
            #{alarm_history_limit => 10, routes => []}, []
        ),
        try
            ?assertEqual(
                {<<"alarm_handler_lost">>, <<"unrelated_sasl_state_unrecoverable">>},
                receive_default_handler_diagnostic()
            ),
            ?assert(lists:member(alarm_handler, gen_event:which_handlers(alarm_handler)))
        after
            unlink(Sup),
            Ref = erlang:monitor(process, Sup),
            exit(Sup, shutdown),
            receive
                {'DOWN', Ref, process, Sup, _} -> ok
            after 1000 -> error(shutdown_timeout)
            end
        end
    after
        case lists:member(alarm_handler, gen_event:which_handlers(alarm_handler)) of
            true -> ok;
            false -> ok = gen_event:add_handler(alarm_handler, alarm_handler, [])
        end,
        ok = logger:remove_handler(opendsc_marker_race_capture)
    end.

default_handler_loss_after_set_does_not_permanently_quarantine_test() ->
    {ok, _} = application:ensure_all_started(sasl),
    Peer = <<"marker-loss-window-", (integer_to_binary(erlang:unique_integer([positive])))/binary>>,
    Id = {opendsc_alarm, peer_down, {peer, Peer}},
    {ok, Sup} = opendsc_alarm_sup:start_test_link(
        #{alarm_history_limit => 10, routes => []}, [#{id => Peer}]
    ),
    Parent = self(),
    try
        Store = whereis(opendsc_alarm_store),
        _ = sys:replace_state(Store, fun(State) -> State#{test_marker_hook => Parent} end),
        spawn(fun() ->
            Parent ! {loss_window_result, opendsc_alarm:raise(peer_down, {peer, Peer}, major, #{})}
        end),
        receive
            {marker_created, Store} -> ok
        after 1000 -> error(marker_timeout)
        end,
        ok = gen_event:delete_handler(alarm_handler, alarm_handler, []),
        Store ! marker_continue,
        receive
            {loss_window_result, Result} -> ?assertEqual({error, unavailable}, Result)
        after 1000 -> error(loss_window_timeout)
        end,
        wait_for_default_handler(300),
        _ = sys:replace_state(Store, fun(State) -> maps:remove(test_marker_hook, State) end),
        ?assertEqual(ok, opendsc_alarm:raise(peer_down, {peer, Peer}, major, #{})),
        wait_for_default_marker(Id, 300),
        ok = opendsc_alarm:clear(peer_down, {peer, Peer})
    after
        case lists:member(alarm_handler, gen_event:which_handlers(alarm_handler)) of
            true -> ok;
            false -> ok = gen_event:add_handler(alarm_handler, alarm_handler, [])
        end,
        unlink(Sup),
        Ref = erlang:monitor(process, Sup),
        exit(Sup, shutdown),
        receive
            {'DOWN', Ref, process, Sup, _} -> ok
        after 1000 -> error(shutdown_timeout)
        end,
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, Id})
    end.

default_handler_loss_after_clear_retains_alarm_for_retry_test() ->
    {ok, _} = application:ensure_all_started(sasl),
    Peer = <<"marker-clear-loss-", (integer_to_binary(erlang:unique_integer([positive])))/binary>>,
    Id = {opendsc_alarm, peer_down, {peer, Peer}},
    {ok, Sup} = opendsc_alarm_sup:start_test_link(
        #{alarm_history_limit => 10, routes => []}, [#{id => Peer}]
    ),
    Parent = self(),
    try
        ok = opendsc_alarm:raise(peer_down, {peer, Peer}, major, #{}),
        Store = whereis(opendsc_alarm_store),
        _ = sys:replace_state(Store, fun(State) -> State#{test_clear_hook => Parent} end),
        spawn(fun() ->
            Parent ! {clear_loss_result, opendsc_alarm:clear(peer_down, {peer, Peer})}
        end),
        receive
            {marker_cleared, Store} -> ok
        after 1000 -> error(marker_clear_timeout)
        end,
        ok = gen_event:delete_handler(alarm_handler, alarm_handler, []),
        Store ! marker_continue,
        receive
            {clear_loss_result, Result} -> ?assertEqual({error, unavailable}, Result)
        after 1000 -> error(clear_loss_timeout)
        end,
        ?assertEqual(1, length(opendsc_alarm:active())),
        wait_for_default_marker(Id, 300),
        _ = sys:replace_state(Store, fun(State) -> maps:remove(test_clear_hook, State) end),
        ?assertEqual(ok, opendsc_alarm:clear(peer_down, {peer, Peer})),
        ?assertEqual([], opendsc_alarm:active())
    after
        case lists:member(alarm_handler, gen_event:which_handlers(alarm_handler)) of
            true -> ok;
            false -> ok = gen_event:add_handler(alarm_handler, alarm_handler, [])
        end,
        unlink(Sup),
        Ref = erlang:monitor(process, Sup),
        exit(Sup, shutdown),
        receive
            {'DOWN', Ref, process, Sup, _} -> ok
        after 1000 -> error(shutdown_timeout)
        end,
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, Id})
    end.

event_manager_restart_during_marker_set_allows_retry_test() ->
    {ok, _} = application:ensure_all_started(sasl),
    Peer =
        <<"marker-manager-window-", (integer_to_binary(erlang:unique_integer([positive])))/binary>>,
    Id = {opendsc_alarm, peer_down, {peer, Peer}},
    {ok, Sup} = opendsc_alarm_sup:start_test_link(
        #{alarm_history_limit => 10, routes => []}, [#{id => Peer}]
    ),
    Parent = self(),
    try
        Store = whereis(opendsc_alarm_store),
        OldEventManager = whereis(alarm_handler),
        _ = sys:replace_state(Store, fun(State) -> State#{test_marker_hook => Parent} end),
        spawn(fun() ->
            Parent ! {manager_loss_result, opendsc_alarm:raise(peer_down, {peer, Peer}, major, #{})}
        end),
        receive
            {marker_created, Store} -> ok
        after 1000 -> error(marker_timeout)
        end,
        exit(OldEventManager, kill),
        wait_for_new_event_manager(OldEventManager, 300),
        Store ! marker_continue,
        receive
            {manager_loss_result, Result} -> ?assertEqual({error, unavailable}, Result)
        after 1000 -> error(manager_loss_timeout)
        end,
        wait_for_mirror(300),
        {adapter, Adapter, worker, _} = lists:keyfind(adapter, 1, supervisor:which_children(Sup)),
        _ = sys:get_state(Adapter),
        _ = sys:replace_state(Store, fun(State) -> maps:remove(test_marker_hook, State) end),
        ?assertEqual(ok, opendsc_alarm:raise(peer_down, {peer, Peer}, major, #{})),
        ok = opendsc_alarm:clear(peer_down, {peer, Peer})
    after
        unlink(Sup),
        Ref = erlang:monitor(process, Sup),
        exit(Sup, shutdown),
        receive
            {'DOWN', Ref, process, Sup, _} -> ok
        after 1000 -> error(shutdown_timeout)
        end,
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, Id})
    end.

event_manager_restart_during_marker_clear_retains_alarm_test() ->
    {ok, _} = application:ensure_all_started(sasl),
    Peer =
        <<"marker-manager-clear-", (integer_to_binary(erlang:unique_integer([positive])))/binary>>,
    Id = {opendsc_alarm, peer_down, {peer, Peer}},
    {ok, Sup} = opendsc_alarm_sup:start_test_link(
        #{alarm_history_limit => 10, routes => []}, [#{id => Peer}]
    ),
    Parent = self(),
    try
        ok = opendsc_alarm:raise(peer_down, {peer, Peer}, major, #{}),
        Store = whereis(opendsc_alarm_store),
        OldEventManager = whereis(alarm_handler),
        _ = sys:replace_state(Store, fun(State) -> State#{test_clear_hook => Parent} end),
        spawn(fun() ->
            Parent ! {manager_clear_result, opendsc_alarm:clear(peer_down, {peer, Peer})}
        end),
        receive
            {marker_cleared, Store} -> ok
        after 1000 -> error(marker_clear_timeout)
        end,
        exit(OldEventManager, kill),
        wait_for_new_event_manager(OldEventManager, 300),
        Store ! marker_continue,
        receive
            {manager_clear_result, Result} -> ?assertEqual({error, unavailable}, Result)
        after 1000 -> error(manager_loss_timeout)
        end,
        wait_for_mirror(300),
        {adapter, Adapter, worker, _} = lists:keyfind(adapter, 1, supervisor:which_children(Sup)),
        _ = sys:get_state(Adapter),
        _ = sys:replace_state(Store, fun(State) -> maps:remove(test_clear_hook, State) end),
        ?assertEqual(1, length(opendsc_alarm:active())),
        wait_for_default_marker(Id, 300),
        ?assertEqual(ok, opendsc_alarm:clear(peer_down, {peer, Peer}))
    after
        unlink(Sup),
        Ref = erlang:monitor(process, Sup),
        exit(Sup, shutdown),
        receive
            {'DOWN', Ref, process, Sup, _} -> ok
        after 1000 -> error(shutdown_timeout)
        end,
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, Id})
    end.

wait_for_new_event_manager(Old, Attempts) when Attempts > 0 ->
    case whereis(alarm_handler) of
        Pid when is_pid(Pid), Pid =/= Old -> wait_for_default_handler(Attempts);
        _ ->
            timer:sleep(10),
            wait_for_new_event_manager(Old, Attempts - 1)
    end;
wait_for_new_event_manager(_, 0) ->
    error(event_manager_recovery_timeout).

wait_for_mirror(Attempts) when Attempts > 0 ->
    case lists:member(opendsc_alarm_handler, gen_event:which_handlers(alarm_handler)) of
        true ->
            ok;
        false ->
            timer:sleep(10),
            wait_for_mirror(Attempts - 1)
    end;
wait_for_mirror(0) ->
    error(mirror_handler_recovery_timeout).

wait_for_default_handler(Attempts) when Attempts > 0 ->
    case lists:member(alarm_handler, gen_event:which_handlers(alarm_handler)) of
        true ->
            ok;
        false ->
            timer:sleep(10),
            wait_for_default_handler(Attempts - 1)
    end;
wait_for_default_handler(0) ->
    error(default_handler_recovery_timeout).

wait_for_default_marker(Id, Attempts) when Attempts > 0 ->
    case lists:member(alarm_handler, gen_event:which_handlers(alarm_handler)) of
        true ->
            case lists:keymember(Id, 1, gen_event:call(alarm_handler, alarm_handler, get_alarms)) of
                true ->
                    ok;
                false ->
                    timer:sleep(10),
                    wait_for_default_marker(Id, Attempts - 1)
            end;
        false ->
            timer:sleep(10),
            wait_for_default_marker(Id, Attempts - 1)
    end;
wait_for_default_marker(_, 0) ->
    error(default_handler_recovery_timeout).

receive_default_handler_diagnostic() ->
    receive
        {json_log, Bytes} ->
            Event = json:decode(Bytes),
            case maps:get(<<"event">>, Event) of
                <<"diameter.integration.error">> ->
                    Reason = maps:get(<<"reason">>, Event),
                    case maps:get(<<"category">>, Reason) of
                        <<"alarm_handler_lost">> ->
                            {maps:get(<<"category">>, Reason), maps:get(<<"detail">>, Reason)};
                        _ ->
                            receive_default_handler_diagnostic()
                    end;
                _ ->
                    receive_default_handler_diagnostic()
            end
    after 3000 ->
        error(missing_default_handler_diagnostic)
    end.

wait_recovered(Old, Id, Attempts) when Attempts > 0 ->
    case whereis(alarm_handler) of
        Pid when is_pid(Pid), Pid =/= Old ->
            Handlers = gen_event:which_handlers(Pid),
            case
                lists:member(alarm_handler, Handlers) andalso
                    lists:member(opendsc_alarm_handler, Handlers) andalso
                    lists:keymember(Id, 1, gen_event:call(Pid, alarm_handler, get_alarms))
            of
                true ->
                    ok;
                false ->
                    timer:sleep(10),
                    wait_recovered(Old, Id, Attempts - 1)
            end;
        _ ->
            timer:sleep(10),
            wait_recovered(Old, Id, Attempts - 1)
    end;
wait_recovered(_, _, 0) ->
    error(marker_reconciliation_timeout).

foreign_duplicate_is_not_cleared_test() ->
    {ok, _} = application:ensure_all_started(sasl),
    Peer = <<"marker-foreign-", (integer_to_binary(erlang:unique_integer([positive])))/binary>>,
    Id = {opendsc_alarm, peer_down, {peer, Peer}},
    {ok, Sup} = opendsc_alarm_sup:start_test_link(
        #{alarm_history_limit => 10, routes => []}, [#{id => Peer}]
    ),
    try
        ok = opendsc_alarm:raise(peer_down, {peer, Peer}, major, #{}),
        ok = gen_event:sync_notify(alarm_handler, {set_alarm, {Id, foreign}}),
        ?assertEqual(
            {error, alarm_identity_collision}, opendsc_alarm:clear(peer_down, {peer, Peer})
        ),
        Alarms = gen_event:call(alarm_handler, alarm_handler, get_alarms),
        ?assert(lists:member({Id, foreign}, Alarms)),
        ?assertEqual(1, length(opendsc_alarm:active()))
    after
        unlink(Sup),
        Ref = erlang:monitor(process, Sup),
        exit(Sup, shutdown),
        receive
            {'DOWN', Ref, process, Sup, _} -> ok
        after 1000 -> error(shutdown_timeout)
        end,
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, Id}),
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, Id})
    end.

namespace_violation_remains_quarantined_after_handler_recovery_test() ->
    {ok, _} = application:ensure_all_started(sasl),
    Peer = <<"marker-quarantine-", (integer_to_binary(erlang:unique_integer([positive])))/binary>>,
    Id = {opendsc_alarm, peer_down, {peer, Peer}},
    {ok, Sup} = opendsc_alarm_sup:start_test_link(
        #{alarm_history_limit => 10, routes => []}, [#{id => Peer}]
    ),
    try
        ok = opendsc_alarm:raise(peer_down, {peer, Peer}, major, #{}),
        ok = gen_event:sync_notify(alarm_handler, {set_alarm, {Id, foreign}}),
        ?assertEqual(
            {error, alarm_identity_collision}, opendsc_alarm:clear(peer_down, {peer, Peer})
        ),
        ok = gen_event:delete_handler(alarm_handler, alarm_handler, []),
        wait_for_default_marker(Id, 300),
        ?assertEqual(
            {error, alarm_identity_collision}, opendsc_alarm:clear(peer_down, {peer, Peer})
        ),
        ?assertEqual(1, length(opendsc_alarm:active()))
    after
        case lists:member(alarm_handler, gen_event:which_handlers(alarm_handler)) of
            true -> ok;
            false -> ok = gen_event:add_handler(alarm_handler, alarm_handler, [])
        end,
        unlink(Sup),
        Ref = erlang:monitor(process, Sup),
        exit(Sup, shutdown),
        receive
            {'DOWN', Ref, process, Sup, _} -> ok
        after 1000 -> error(shutdown_timeout)
        end,
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, Id})
    end.

foreign_set_while_idle_is_diagnosed_test() ->
    {ok, _} = application:ensure_all_started(sasl),
    ok = logger:add_handler(opendsc_marker_race_capture, opendsc_capture_handler, #{
        level => all, config => #{owner => self()}
    }),
    Peer = <<"marker-idle-", (integer_to_binary(erlang:unique_integer([positive])))/binary>>,
    Id = {opendsc_alarm, peer_down, {peer, Peer}},
    {ok, Sup} = opendsc_alarm_sup:start_test_link(
        #{alarm_history_limit => 10, routes => []}, [#{id => Peer}]
    ),
    try
        ok = opendsc_alarm:raise(peer_down, {peer, Peer}, major, #{}),
        ok = gen_event:sync_notify(alarm_handler, {set_alarm, {Id, foreign}}),
        ?assertEqual(<<"alarm_identity_collision">>, receive_collision_diagnostic()),
        ?assertEqual(
            {error, alarm_identity_collision}, opendsc_alarm:clear(peer_down, {peer, Peer})
        )
    after
        ok = logger:remove_handler(opendsc_marker_race_capture),
        unlink(Sup),
        Ref = erlang:monitor(process, Sup),
        exit(Sup, shutdown),
        receive
            {'DOWN', Ref, process, Sup, _} -> ok
        after 1000 -> error(shutdown_timeout)
        end,
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, Id}),
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, Id})
    end.

foreign_clear_while_idle_is_diagnosed_test() ->
    {ok, _} = application:ensure_all_started(sasl),
    ok = logger:add_handler(opendsc_marker_race_capture, opendsc_capture_handler, #{
        level => all, config => #{owner => self()}
    }),
    Peer = <<"marker-idle-clear-", (integer_to_binary(erlang:unique_integer([positive])))/binary>>,
    Id = {opendsc_alarm, peer_down, {peer, Peer}},
    {ok, Sup} = opendsc_alarm_sup:start_test_link(
        #{alarm_history_limit => 10, routes => []}, [#{id => Peer}]
    ),
    try
        ok = opendsc_alarm:raise(peer_down, {peer, Peer}, major, #{}),
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, Id}),
        ?assertEqual(<<"alarm_identity_collision">>, receive_collision_diagnostic()),
        ?assertEqual(
            {error, alarm_identity_collision}, opendsc_alarm:clear(peer_down, {peer, Peer})
        ),
        ?assertEqual(1, length(opendsc_alarm:active()))
    after
        ok = logger:remove_handler(opendsc_marker_race_capture),
        unlink(Sup),
        Ref = erlang:monitor(process, Sup),
        exit(Sup, shutdown),
        receive
            {'DOWN', Ref, process, Sup, _} -> ok
        after 1000 -> error(shutdown_timeout)
        end
    end.

store_crash_after_marker_set_can_reconcile_test() ->
    {ok, _} = application:ensure_all_started(sasl),
    Peer = <<"marker-crash-", (integer_to_binary(erlang:unique_integer([positive])))/binary>>,
    Id = {opendsc_alarm, peer_down, {peer, Peer}},
    {ok, Sup} = opendsc_alarm_sup:start_test_link(
        #{alarm_history_limit => 10, routes => []}, [#{id => Peer}]
    ),
    Parent = self(),
    try
        OldStore = whereis(opendsc_alarm_store),
        _ = sys:replace_state(
            OldStore, fun(State) -> State#{test_marker_hook => Parent} end
        ),
        spawn(fun() ->
            try
                opendsc_alarm:raise(peer_down, {peer, Peer}, major, #{})
            catch
                exit:_ -> ok
            end
        end),
        receive
            {marker_created, OldStore} -> ok
        after 1000 -> error(marker_timeout)
        end,
        exit(OldStore, kill),
        wait_for_restarted_store(OldStore, 200),
        ?assertEqual(ok, opendsc_alarm:raise(peer_down, {peer, Peer}, major, #{})),
        ?assertEqual(1, length(opendsc_alarm:active())),
        ?assertEqual(
            1,
            length([
                ok
             || {Key, _} <- gen_event:call(alarm_handler, alarm_handler, get_alarms),
                Key =:= Id
            ])
        ),
        ok = opendsc_alarm:clear(peer_down, {peer, Peer})
    after
        unlink(Sup),
        Ref = erlang:monitor(process, Sup),
        exit(Sup, shutdown),
        receive
            {'DOWN', Ref, process, Sup, _} -> ok
        after 1000 -> error(shutdown_timeout)
        end,
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, Id})
    end.

store_crash_after_marker_clear_can_reconcile_test() ->
    {ok, _} = application:ensure_all_started(sasl),
    Peer = <<"marker-clear-crash-", (integer_to_binary(erlang:unique_integer([positive])))/binary>>,
    Id = {opendsc_alarm, peer_down, {peer, Peer}},
    External = {unrelated_clear_crash_alarm, make_ref()},
    ok = gen_event:sync_notify(alarm_handler, {set_alarm, {External, preserved}}),
    {ok, Sup} = opendsc_alarm_sup:start_test_link(
        #{alarm_history_limit => 10, routes => []}, [#{id => Peer}]
    ),
    Parent = self(),
    try
        ok = opendsc_alarm:raise(peer_down, {peer, Peer}, major, #{}),
        OldStore = whereis(opendsc_alarm_store),
        _ = sys:replace_state(OldStore, fun(State) -> State#{test_clear_hook => Parent} end),
        spawn(fun() ->
            try
                opendsc_alarm:clear(peer_down, {peer, Peer})
            catch
                exit:_ -> ok
            end
        end),
        receive
            {marker_cleared, OldStore} -> ok
        after 1000 -> error(marker_clear_timeout)
        end,
        exit(OldStore, kill),
        wait_for_restarted_store(OldStore, 200),
        ?assertEqual(ok, opendsc_alarm:raise(peer_down, {peer, Peer}, major, #{})),
        Alarms = gen_event:call(alarm_handler, alarm_handler, get_alarms),
        ?assertEqual(1, length([ok || {Key, _} <- Alarms, Key =:= Id])),
        ?assert(lists:member({External, preserved}, Alarms)),
        ok = opendsc_alarm:clear(peer_down, {peer, Peer})
    after
        unlink(Sup),
        Ref = erlang:monitor(process, Sup),
        exit(Sup, shutdown),
        receive
            {'DOWN', Ref, process, Sup, _} -> ok
        after 1000 -> error(shutdown_timeout)
        end,
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, Id}),
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, External})
    end.

orphan_marker_reconciles_without_touching_unrelated_alarms_test() ->
    {ok, _} = application:ensure_all_started(sasl),
    Peer = <<"marker-orphan-", (integer_to_binary(erlang:unique_integer([positive])))/binary>>,
    Id = {opendsc_alarm, peer_down, {peer, Peer}},
    External = {unrelated_alarm, make_ref()},
    ok = gen_event:sync_notify(alarm_handler, {set_alarm, {Id, {opendsc_marker, make_ref()}}}),
    ok = gen_event:sync_notify(alarm_handler, {set_alarm, {External, preserved}}),
    {ok, Sup} = opendsc_alarm_sup:start_test_link(
        #{alarm_history_limit => 10, routes => []}, [#{id => Peer}]
    ),
    try
        ok = opendsc_alarm:raise(peer_down, {peer, Peer}, major, #{}),
        Alarms = gen_event:call(alarm_handler, alarm_handler, get_alarms),
        ?assertEqual(1, length([ok || {Key, _} <- Alarms, Key =:= Id])),
        ?assert(lists:member({External, preserved}, Alarms)),
        ok = opendsc_alarm:clear(peer_down, {peer, Peer})
    after
        unlink(Sup),
        Ref = erlang:monitor(process, Sup),
        exit(Sup, shutdown),
        receive
            {'DOWN', Ref, process, Sup, _} -> ok
        after 1000 -> error(shutdown_timeout)
        end,
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, Id}),
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, External})
    end.

duplicate_orphans_are_diagnosed_without_silent_removal_test() ->
    {ok, _} = application:ensure_all_started(sasl),
    ok = logger:add_handler(opendsc_marker_race_capture, opendsc_capture_handler, #{
        level => all, config => #{owner => self()}
    }),
    Peer =
        <<"marker-orphan-duplicate-",
            (integer_to_binary(erlang:unique_integer([positive])))/binary>>,
    Id = {opendsc_alarm, peer_down, {peer, Peer}},
    ok = gen_event:sync_notify(alarm_handler, {set_alarm, {Id, {opendsc_marker, make_ref()}}}),
    ok = gen_event:sync_notify(alarm_handler, {set_alarm, {Id, {opendsc_marker, make_ref()}}}),
    {ok, Sup} = opendsc_alarm_sup:start_test_link(
        #{alarm_history_limit => 10, routes => []}, [#{id => Peer}]
    ),
    try
        ?assertEqual(<<"alarm_identity_collision">>, receive_collision_diagnostic()),
        Alarms = gen_event:call(alarm_handler, alarm_handler, get_alarms),
        ?assertEqual(2, length([ok || {Key, _} <- Alarms, Key =:= Id])),
        ?assertEqual(
            {error, alarm_identity_collision},
            opendsc_alarm:raise(peer_down, {peer, Peer}, major, #{})
        )
    after
        ok = logger:remove_handler(opendsc_marker_race_capture),
        unlink(Sup),
        Ref = erlang:monitor(process, Sup),
        exit(Sup, shutdown),
        receive
            {'DOWN', Ref, process, Sup, _} -> ok
        after 1000 -> error(shutdown_timeout)
        end,
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, Id}),
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, Id})
    end.

wait_for_restarted_store(Old, Attempts) when Attempts > 0 ->
    case {whereis(opendsc_alarm_store), whereis(opendsc_alarm)} of
        {Store, Manager} when is_pid(Store), Store =/= Old, is_pid(Manager) ->
            ok;
        _ ->
            timer:sleep(10),
            wait_for_restarted_store(Old, Attempts - 1)
    end;
wait_for_restarted_store(_, 0) ->
    error(store_restart_timeout).

concurrent_raises_and_clears_are_consistent_test() ->
    {ok, _} = application:ensure_all_started(sasl),
    Peer = <<"marker-mixed-", (integer_to_binary(erlang:unique_integer([positive])))/binary>>,
    Id = {opendsc_alarm, peer_down, {peer, Peer}},
    {ok, Sup} = opendsc_alarm_sup:start_test_link(
        #{alarm_history_limit => 10, routes => []}, [#{id => Peer}]
    ),
    Parent = self(),
    try
        [
            spawn(fun() ->
                Result =
                    case N rem 2 of
                        0 -> opendsc_alarm:clear(peer_down, {peer, Peer});
                        1 -> opendsc_alarm:raise(peer_down, {peer, Peer}, major, #{})
                    end,
                Parent ! {mixed_result, Result}
            end)
         || N <- lists:seq(1, 60)
        ],
        [
            receive
                {mixed_result, Result} -> ?assertEqual(ok, Result)
            after 5000 -> error(timeout)
            end
         || _ <- lists:seq(1, 60)
        ],
        Alarms = gen_event:call(alarm_handler, alarm_handler, get_alarms),
        ?assertEqual(
            length(opendsc_alarm:active()),
            length([ok || {Key, _} <- Alarms, Key =:= Id])
        ),
        ?assert(length(opendsc_alarm:history(10)) =< 10),
        ok = opendsc_alarm:clear(peer_down, {peer, Peer})
    after
        unlink(Sup),
        Ref = erlang:monitor(process, Sup),
        exit(Sup, shutdown),
        receive
            {'DOWN', Ref, process, Sup, _} -> ok
        after 1000 -> error(shutdown_timeout)
        end
    end.

collision_between_snapshot_and_set_is_rejected_test() ->
    {ok, _} = application:ensure_all_started(sasl),
    Peer = <<"marker-race-", (integer_to_binary(erlang:unique_integer([positive])))/binary>>,
    Id = {opendsc_alarm, peer_down, {peer, Peer}},
    {ok, Sup} = opendsc_alarm_sup:start_test_link(
        #{alarm_history_limit => 10, routes => []}, [#{id => Peer}]
    ),
    Parent = self(),
    try
        _ = sys:replace_state(
            opendsc_alarm_store,
            fun(State) -> State#{test_snapshot_hook => Parent} end
        ),
        spawn(fun() ->
            Parent ! {race_result, opendsc_alarm:raise(peer_down, {peer, Peer}, major, #{})}
        end),
        Store =
            receive
                {marker_snapshot, Pid} -> Pid
            after 1000 -> error(snapshot_timeout)
            end,
        ok = gen_event:sync_notify(alarm_handler, {set_alarm, {Id, foreign}}),
        Store ! marker_continue,
        Result =
            receive
                {race_result, R} -> R
            after 1000 -> error(result_timeout)
            end,
        ?assertEqual({error, alarm_identity_collision}, Result),
        ?assert(
            lists:member({Id, foreign}, gen_event:call(alarm_handler, alarm_handler, get_alarms))
        ),
        ?assertEqual([], opendsc_alarm:active()),
        ?assertEqual(
            {error, alarm_identity_collision}, opendsc_alarm:clear(peer_down, {peer, Peer})
        )
    after
        unlink(Sup),
        Ref = erlang:monitor(process, Sup),
        exit(Sup, shutdown),
        receive
            {'DOWN', Ref, process, Sup, _} -> ok
        after 1000 -> error(shutdown_timeout)
        end,
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, Id}),
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, Id})
    end.

collision_between_snapshot_and_clear_is_diagnosed_test() ->
    {ok, _} = application:ensure_all_started(sasl),
    ok = logger:add_handler(opendsc_marker_race_capture, opendsc_capture_handler, #{
        level => all, config => #{owner => self()}
    }),
    Peer = <<"marker-clear-race-", (integer_to_binary(erlang:unique_integer([positive])))/binary>>,
    Id = {opendsc_alarm, peer_down, {peer, Peer}},
    {ok, Sup} = opendsc_alarm_sup:start_test_link(
        #{alarm_history_limit => 10, routes => []}, [#{id => Peer}]
    ),
    Parent = self(),
    try
        ok = opendsc_alarm:raise(peer_down, {peer, Peer}, major, #{}),
        _ = sys:replace_state(
            opendsc_alarm_store,
            fun(State) -> State#{test_snapshot_hook => Parent} end
        ),
        spawn(fun() ->
            Parent ! {race_clear_result, opendsc_alarm:clear(peer_down, {peer, Peer})}
        end),
        Store =
            receive
                {marker_snapshot, Pid} -> Pid
            after 1000 -> error(snapshot_timeout)
            end,
        ok = gen_event:sync_notify(alarm_handler, {set_alarm, {Id, foreign}}),
        Store ! marker_continue,
        Result =
            receive
                {race_clear_result, R} -> R
            after 1000 -> error(result_timeout)
            end,
        ?assertEqual({error, alarm_identity_collision}, Result),
        ?assertEqual(<<"alarm_identity_collision">>, receive_collision_diagnostic()),
        ?assertEqual(1, length(opendsc_alarm:active())),
        ?assertEqual(
            {error, alarm_identity_collision}, opendsc_alarm:clear(peer_down, {peer, Peer})
        )
    after
        ok = logger:remove_handler(opendsc_marker_race_capture),
        unlink(Sup),
        Ref = erlang:monitor(process, Sup),
        exit(Sup, shutdown),
        receive
            {'DOWN', Ref, process, Sup, _} -> ok
        after 1000 -> error(shutdown_timeout)
        end,
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, Id}),
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, Id})
    end.

receive_collision_diagnostic() ->
    receive
        {json_log, Bytes} ->
            Event = json:decode(Bytes),
            case maps:get(<<"event">>, Event) of
                <<"diameter.integration.error">> ->
                    maps:get(<<"category">>, maps:get(<<"reason">>, Event));
                _ ->
                    receive_collision_diagnostic()
            end
    after 1000 ->
        error(missing_collision_diagnostic)
    end.

unrelated_alarm_during_clear_is_preserved_test() ->
    {ok, _} = application:ensure_all_started(sasl),
    Peer = <<"marker-unrelated-", (integer_to_binary(erlang:unique_integer([positive])))/binary>>,
    External = {unrelated_alarm, make_ref()},
    {ok, Sup} = opendsc_alarm_sup:start_test_link(
        #{alarm_history_limit => 10, routes => []}, [#{id => Peer}]
    ),
    Parent = self(),
    try
        ok = opendsc_alarm:raise(peer_down, {peer, Peer}, major, #{}),
        _ = sys:replace_state(
            opendsc_alarm_store,
            fun(State) -> State#{test_snapshot_hook => Parent} end
        ),
        spawn(fun() ->
            Parent ! {unrelated_clear_result, opendsc_alarm:clear(peer_down, {peer, Peer})}
        end),
        Store =
            receive
                {marker_snapshot, Pid} -> Pid
            after 1000 -> error(snapshot_timeout)
            end,
        ok = gen_event:sync_notify(alarm_handler, {set_alarm, {External, preserved}}),
        Store ! marker_continue,
        receive
            {unrelated_clear_result, Result} -> ?assertEqual(ok, Result)
        after 1000 -> error(result_timeout)
        end,
        ?assert(
            lists:member(
                {External, preserved}, gen_event:call(alarm_handler, alarm_handler, get_alarms)
            )
        )
    after
        unlink(Sup),
        Ref = erlang:monitor(process, Sup),
        exit(Sup, shutdown),
        receive
            {'DOWN', Ref, process, Sup, _} -> ok
        after 1000 -> error(shutdown_timeout)
        end,
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, External})
    end.

preexisting_collision_is_not_overwritten_test() ->
    {ok, _} = application:ensure_all_started(sasl),
    Peer = <<"marker-collision-", (integer_to_binary(erlang:unique_integer([positive])))/binary>>,
    Id = {opendsc_alarm, peer_down, {peer, Peer}},
    Foreign = #{severity => major, details => #{}},
    ok = gen_event:sync_notify(alarm_handler, {set_alarm, {Id, Foreign}}),
    {ok, Sup} = opendsc_alarm_sup:start_test_link(
        #{alarm_history_limit => 10, routes => []}, [#{id => Peer}]
    ),
    try
        ?assertEqual(
            {error, alarm_identity_collision},
            opendsc_alarm:raise(peer_down, {peer, Peer}, major, #{})
        ),
        ?assert(
            lists:member({Id, Foreign}, gen_event:call(alarm_handler, alarm_handler, get_alarms))
        ),
        ?assertEqual([], opendsc_alarm:active())
    after
        unlink(Sup),
        Ref = erlang:monitor(process, Sup),
        exit(Sup, shutdown),
        receive
            {'DOWN', Ref, process, Sup, _} -> ok
        after 1000 -> error(shutdown_timeout)
        end,
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, Id})
    end.

preexisting_namespace_violation_is_diagnosed_on_reconciliation_test() ->
    {ok, _} = application:ensure_all_started(sasl),
    ok = logger:add_handler(opendsc_marker_race_capture, opendsc_capture_handler, #{
        level => all, config => #{owner => self()}
    }),
    Peer = <<"marker-preexisting-", (integer_to_binary(erlang:unique_integer([positive])))/binary>>,
    Id = {opendsc_alarm, peer_down, {peer, Peer}},
    ok = gen_event:sync_notify(alarm_handler, {set_alarm, {Id, foreign}}),
    {ok, Sup} = opendsc_alarm_sup:start_test_link(
        #{alarm_history_limit => 10, routes => []}, [#{id => Peer}]
    ),
    try
        ?assertEqual(<<"alarm_identity_collision">>, receive_collision_diagnostic()),
        ?assert(
            lists:member({Id, foreign}, gen_event:call(alarm_handler, alarm_handler, get_alarms))
        ),
        ?assertEqual([], opendsc_alarm:active())
    after
        ok = logger:remove_handler(opendsc_marker_race_capture),
        unlink(Sup),
        Ref = erlang:monitor(process, Sup),
        exit(Sup, shutdown),
        receive
            {'DOWN', Ref, process, Sup, _} -> ok
        after 1000 -> error(shutdown_timeout)
        end,
        ok = gen_event:sync_notify(alarm_handler, {clear_alarm, Id})
    end.

init(Owner) -> {ok, Owner}.
handle_event({opendsc_alarm_update, Id, Event}, Owner) ->
    Owner ! {private_update, Id, Event},
    {ok, Owner};
handle_event(_, Owner) ->
    {ok, Owner}.
handle_call(_, Owner) -> {ok, unsupported, Owner}.
handle_info(_, Owner) -> {ok, Owner}.
terminate(_, _) -> ok.
code_change(_, Owner, _) -> {ok, Owner}.

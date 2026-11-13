-module(opendsc_lifecycle_tests).
-include_lib("eunit/include/eunit.hrl").

startup_status_is_live_but_not_ready_test() ->
    with_lifecycle(fun() ->
        Status = opendsc_lifecycle:status(),
        assert_status(Status, #{
            liveness => alive,
            readiness => not_ready,
            phase => starting,
            reasons => [startup_in_progress]
        }),
        ?assert(is_integer(maps:get(started_at, Status))),
        ?assert(lists:member(maps:get(watchdog_state, Status), [disabled, unhealthy]))
    end).

readiness_clears_reasons_only_after_ready_transition_test() ->
    with_lifecycle(fun() ->
        ok = opendsc_lifecycle:mark_ready(),
        Status = opendsc_lifecycle:status(),
        assert_status(Status, #{
            liveness => alive,
            readiness => ready,
            phase => ready,
            reasons => []
        }),
        ?assert(lists:member(maps:get(watchdog_state, Status), [disabled, healthy]))
    end).

public_status_hides_internal_lifecycle_fields_test() ->
    with_lifecycle(fun() ->
        ?assertEqual(
            {ok, #{
                liveness => alive,
                readiness => not_ready,
                phase => starting,
                reasons => [startup_in_progress]
            }},
            opendsc:status()
        )
    end).

stopping_is_monotonic_and_not_ready_test() ->
    with_lifecycle(fun() ->
        ok = opendsc_lifecycle:mark_ready(),
        ok = opendsc_lifecycle:mark_stopping(),
        assert_status(opendsc_lifecycle:status(), #{
            liveness => alive,
            readiness => not_ready,
            phase => stopping,
            reasons => [shutting_down]
        }),
        ?assertEqual({error, invalid_transition}, opendsc_lifecycle:mark_ready())
    end).

startup_failure_never_reports_ready_test() ->
    with_lifecycle(fun() ->
        ok = opendsc_lifecycle:mark_startup_failed(),
        assert_status(opendsc_lifecycle:status(), #{
            liveness => alive,
            readiness => not_ready,
            phase => stopped,
            reasons => [startup_failed]
        }),
        ?assertEqual({error, invalid_transition}, opendsc_lifecycle:mark_ready())
    end).

release_events_accept_only_bounded_versions_and_fields_test() ->
    with_lifecycle(fun() ->
        EventFields = #{
            phase => upgrade,
            outcome => started,
            from_version => <<"0.1.0">>,
            to_version => <<"0.2.0">>
        },
        ?assertEqual(ok, opendsc_lifecycle:emit_release_event(
            <<"node.upgrade_started">>, EventFields
        )),
        ?assertEqual(
            {error, invalid_release_event},
            opendsc_lifecycle:emit_release_event(
                <<"node.upgrade_started">>,
                EventFields#{to_version => <<"secret-payload">>}
            )
        ),
        ?assertEqual(
            {error, invalid_release_event},
            opendsc_lifecycle:emit_release_event(
                <<"node.upgrade_started">>,
                EventFields#{key => <<"not-allowed">>}
            )
        )
    end).

drain_refuses_admission_and_tracks_terminal_requests_test() ->
    with_lifecycle(fun() ->
        ok = opendsc_lifecycle:mark_ready(),
        First = make_ref(),
        Second = make_ref(),
        ok = opendsc_lifecycle:admit_request(First),
        ok = opendsc_lifecycle:admit_request(Second),
        {ok, OperationId, Deadline} = opendsc_lifecycle:begin_drain(1000),
        ?assert(is_reference(OperationId)),
        ?assert(is_integer(Deadline)),
        ?assertEqual({error, quiescing}, opendsc_lifecycle:admit_request(make_ref())),
        ?assertEqual({ok, Deadline}, opendsc_lifecycle:request_deadline(First)),
        ?assertEqual(2, maps:get(in_flight, opendsc_lifecycle:drain_status())),
        ok = opendsc_lifecycle:complete_request(First),
        ?assertEqual(1, maps:get(in_flight, opendsc_lifecycle:drain_status())),
        ok = opendsc_lifecycle:complete_request(Second),
        ?assertEqual({ok, drained}, opendsc_lifecycle:await_drain(OperationId)),
        ?assertEqual(drained, maps:get(outcome, opendsc_lifecycle:drain_status()))
    end).

request_lifetime_is_not_limited_by_drain_timeout_test() ->
    PreviousTimeout = application:get_env(opendsc, drain_timeout_ms),
    try
        ok = application:set_env(opendsc, drain_timeout_ms, 1000),
        with_lifecycle(fun() ->
            ok = opendsc_lifecycle:mark_ready(),
            Request = make_ref(),
            ok = opendsc_lifecycle:admit_request(Request),
            ?assertEqual({error, not_draining}, opendsc_lifecycle:request_deadline(Request)),
            timer:sleep(1100),
            ?assertEqual(ok, opendsc_lifecycle:complete_request(Request))
        end)
    after
        case PreviousTimeout of
            {ok, Timeout} -> application:set_env(opendsc, drain_timeout_ms, Timeout);
            undefined -> application:unset_env(opendsc, drain_timeout_ms)
        end
    end.

answer_completed_before_deadline_is_preserved_test() ->
    with_lifecycle(fun() ->
        ok = opendsc_lifecycle:mark_ready(),
        Request = make_ref(),
        ok = opendsc_lifecycle:admit_request(Request),
        {ok, OperationId, _Deadline} = opendsc_lifecycle:begin_drain(1000),
        ok = opendsc_lifecycle:complete_request(Request),
        ?assertEqual({ok, drained}, opendsc_lifecycle:await_drain(OperationId))
    end).

deadline_marks_pending_request_without_replacing_terminal_outcome_test() ->
    with_lifecycle(fun() ->
        ok = opendsc_lifecycle:mark_ready(),
        Request = make_ref(),
        ok = opendsc_lifecycle:admit_request(Request),
        {ok, OperationId, _Deadline} = opendsc_lifecycle:begin_drain(1000),
        timer:sleep(1000),
        ?assertEqual({ok, deadline_expired, [Request]}, opendsc_lifecycle:await_drain(OperationId)),
        ?assertEqual({error, deadline_expired}, opendsc_lifecycle:complete_request(Request)),
        ok = opendsc_lifecycle:complete_request(Request, error),
        ok = opendsc_lifecycle:finish_shutdown(deadline_expired),
        Status = opendsc_lifecycle:drain_status(),
        ?assertEqual(deadline_expired, maps:get(outcome, Status)),
        ?assertEqual(0, maps:get(in_flight, Status)),
        ?assertEqual(complete, maps:get(phase, Status))
    end).

watchdog_remains_healthy_during_maximum_bounded_drain_test_() ->
    {timeout, 15, fun() ->
        with_lifecycle(fun() ->
            ok = opendsc_lifecycle:mark_ready(),
            Request = make_ref(),
            ok = opendsc_lifecycle:admit_request(Request),
            {ok, OperationId, Deadline} = opendsc_lifecycle:begin_drain(300000),
            timer:sleep(5100),
            ?assert(Deadline > erlang:monotonic_time(millisecond)),
            ?assertEqual({ok, draining}, drain_phase(OperationId)),
            ?assert(opendsc_lifecycle:watchdog_healthy()),
            ok = opendsc_lifecycle:complete_request(Request, error),
            ?assertEqual({ok, drained}, opendsc_lifecycle:await_drain(OperationId)),
            timer:sleep(5100),
            ?assert(opendsc_lifecycle:watchdog_healthy())
        end)
    end}.

shutdown_records_disconnects_and_terminal_outcome_test() ->
    with_lifecycle(fun() ->
        ok = opendsc_lifecycle:mark_ready(),
        {ok, OperationId, _Deadline} = opendsc_lifecycle:begin_drain(1000),
        ?assertEqual({ok, drained}, opendsc_lifecycle:await_drain(OperationId)),
        Observation = #{cause => 2, dpr_sent => true, dpa => received, terminal => joined},
        ok = opendsc_lifecycle:record_peer_disconnect(Observation),
        ok = opendsc_lifecycle:finish_shutdown(drained),
        ok = opendsc_lifecycle:finish_shutdown(drained),
        Status = opendsc_lifecycle:drain_status(),
        ?assertEqual(complete, maps:get(phase, Status)),
        ?assertEqual(drained, maps:get(outcome, Status)),
        ?assertEqual([Observation], maps:get(peer_disconnects, Status)),
        ?assertEqual({error, invalid_transition}, opendsc_lifecycle:finish_shutdown(teardown_failed)),
        ?assertEqual(
            {error, invalid_disconnect_observation},
            opendsc_lifecycle:record_peer_disconnect(Observation#{peer_id => <<"peer">>})
        )
    end).

drain_phase(OperationId) ->
    case opendsc_lifecycle:drain_status() of
        #{operation_id := OperationId, phase := Phase} -> {ok, Phase};
        Other -> {error, Other}
    end.

failed_teardown_records_pending_drain_failure_test() ->
    with_lifecycle(fun() ->
        ok = opendsc_lifecycle:mark_ready(),
        Request = make_ref(),
        ok = opendsc_lifecycle:admit_request(Request),
        {ok, OperationId, _Deadline} = opendsc_lifecycle:begin_drain(1000),
        timer:sleep(1000),
        ?assertMatch(
            {ok, deadline_expired, [Request]},
            opendsc_lifecycle:await_drain(OperationId)
        ),
        ok = opendsc_lifecycle:finish_shutdown(teardown_failed),
        Status = opendsc_lifecycle:drain_status(),
        ?assertEqual(failed, maps:get(phase, Status)),
        ?assertEqual(teardown_failed, maps:get(outcome, Status))
    end).

priority_shutdown_control_overtakes_queued_ordinary_messages_test() ->
    Parent = self(),
    {Pid, Monitor} = spawn_monitor(fun() -> priority_control_owner(Parent) end),
    receive
        {priority_alias, Pid, Alias} ->
            Pid ! ordinary_one,
            Pid ! ordinary_two,
            ok = erlang:send(Alias, {lifecycle_control, mark_stopping}, [priority]),
            receive
                {priority_delivery, Pid, _Message} -> ?assert(false);
                {running_work_completed, Pid} -> ?assert(false)
            after 0 ->
                ok
            end,
            Pid ! continue,
            receive
                {running_work_completed, Pid} -> ok
            after 1000 ->
                erlang:error(priority_owner_did_not_continue)
            end,
            ?assertEqual(
                [
                    {lifecycle_control, mark_stopping},
                    ordinary_one,
                    ordinary_two
                ],
                collect_priority_deliveries(Pid, 3, [])
            )
    after 1000 ->
        erlang:error(priority_alias_not_created)
    end,
    receive
        {'DOWN', Monitor, process, Pid, normal} -> ok
    after 1000 ->
        erlang:error(priority_owner_did_not_exit)
    end.

priority_shutdown_control_marks_lifecycle_stopping_test() ->
    with_lifecycle(fun() ->
        ok = opendsc_lifecycle:mark_ready(),
        Alias = opendsc_lifecycle:control_alias(),
        ok = erlang:send(Alias, {lifecycle_control, mark_stopping}, [priority]),
        ?assertEqual(stopping, maps:get(phase, opendsc_lifecycle:status()))
    end).

assert_status(Status, Expected) ->
    ?assertEqual(Expected, maps:with(maps:keys(Expected), Status)).

priority_control_owner(Parent) ->
    Alias = erlang:alias([priority]),
    Parent ! {priority_alias, self(), Alias},
    receive
        continue -> Parent ! {running_work_completed, self()}
    end,
    lists:foreach(
        fun(_) ->
            receive
                Message -> Parent ! {priority_delivery, self(), Message}
            end
        end,
        lists:seq(1, 3)
    ),
    _ = erlang:unalias(Alias),
    ok.

collect_priority_deliveries(_Pid, 0, Acc) ->
    lists:reverse(Acc);
collect_priority_deliveries(Pid, Remaining, Acc) ->
    receive
        {priority_delivery, Pid, Message} ->
            collect_priority_deliveries(Pid, Remaining - 1, [Message | Acc])
    after 1000 ->
        erlang:error({priority_trace_timeout, Remaining})
    end.

with_lifecycle(Fun) ->
    {ok, Pid} = opendsc_lifecycle:start_link(),
    try
        Fun()
    after
        gen_server:stop(Pid)
    end.

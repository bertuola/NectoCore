-module(opendsc_lifecycle_doic_tests).
-include_lib("eunit/include/eunit.hrl").

in_flight_lifecycle_test() ->
    ?assertEqual({error, not_started}, opendsc:in_flight()),
    {ok, Lifecycle} = opendsc_lifecycle:start_link(),
    try
        ?assertEqual({ok, 0}, opendsc:in_flight()),
        First = make_ref(),
        Second = make_ref(),
        ?assertEqual(ok, opendsc_lifecycle:admit_request(First)),
        ?assertEqual(ok, opendsc_lifecycle:admit_request(First)),
        ?assertEqual(ok, opendsc_lifecycle:admit_request(Second)),
        ?assertEqual({ok, 2}, opendsc:in_flight()),
        ?assertEqual({error, unknown_request}, opendsc_lifecycle:complete_request(make_ref())),
        ?assertEqual({ok, 2}, opendsc:in_flight()),
        ?assertEqual(ok, opendsc_lifecycle:complete_request(First)),
        ?assertEqual({ok, 1}, opendsc:in_flight()),
        ?assertEqual(ok, opendsc_lifecycle:complete_request(Second, error)),
        ?assertEqual({ok, 0}, opendsc:in_flight())
    after
        ok = gen_server:stop(Lifecycle)
    end.

concurrent_in_flight_test() ->
    {ok, Lifecycle} = opendsc_lifecycle:start_link(),
    try
        Refs = [make_ref() || _ <- lists:seq(1, 50)],
        Parent = self(),
        lists:foreach(
            fun(Ref) ->
                spawn(fun() -> Parent ! {admitted, Ref, opendsc_lifecycle:admit_request(Ref)} end)
            end,
            Refs
        ),
        lists:foreach(
            fun(Ref) ->
                receive
                    {admitted, Ref, Result} -> ?assertEqual(ok, Result)
                after 5000 -> error(admission_timeout)
                end
            end,
            Refs
        ),
        ?assertEqual({ok, 50}, opendsc:in_flight()),
        lists:foreach(
            fun(Ref) ->
                spawn(fun() ->
                    Parent ! {completed, Ref, opendsc_lifecycle:complete_request(Ref)}
                end)
            end,
            Refs
        ),
        lists:foreach(
            fun(Ref) ->
                receive
                    {completed, Ref, Result} -> ?assertEqual(ok, Result)
                after 5000 -> error(completion_timeout)
                end
            end,
            Refs
        ),
        ?assertEqual({ok, 0}, opendsc:in_flight())
    after
        ok = gen_server:stop(Lifecycle)
    end.

local_pressure_hysteresis_test() ->
    {ok, Lifecycle} = opendsc_lifecycle:start_link(#{
        local_capacity_reference => 10,
        local_high_watermark_percent => 80,
        local_clear_watermark_percent => 60,
        local_reduction_percent => 25,
        local_report_validity_seconds => 30
    }),
    try
        Refs = [make_ref() || _ <- lists:seq(1, 12)],
        [ok = opendsc_lifecycle:admit_request(Ref) || Ref <- lists:sublist(Refs, 7)],
        ?assertMatch({ok, #{active := false, in_flight := 7}}, opendsc_lifecycle:local_pressure()),
        [Eighth, Ninth, Tenth, Eleventh, Twelfth] = lists:nthtail(7, Refs),
        [
            ok = opendsc_lifecycle:admit_request(Ref)
         || Ref <- [Eighth, Ninth, Tenth, Eleventh, Twelfth]
        ],
        ?assertMatch(
            {ok, #{active := true, in_flight := 12, reduction := 25, validity := 30}},
            opendsc_lifecycle:local_pressure()
        ),
        [ok = opendsc_lifecycle:complete_request(Ref) || Ref <- lists:sublist(Refs, 5)],
        ?assertMatch({ok, #{active := true, in_flight := 7}}, opendsc_lifecycle:local_pressure()),
        ok = opendsc_lifecycle:complete_request(lists:nth(6, Refs)),
        ?assertMatch({ok, #{active := false, in_flight := 6}}, opendsc_lifecycle:local_pressure()),
        [ok = opendsc_lifecycle:admit_request(make_ref()) || _ <- lists:seq(1, 2)],
        ?assertMatch({ok, #{active := true, in_flight := 8}}, opendsc_lifecycle:local_pressure())
    after
        ok = gen_server:stop(Lifecycle)
    end.

local_pressure_alarm_restart_test_() ->
    case os:type() of
        {unix, linux} -> {timeout, 15, fun local_pressure_alarm_restart/0};
        _ -> []
    end.

local_pressure_alarm_restart() ->
    {ok, SaslApps} = application:ensure_all_started(sasl),
    {ok, Lifecycle} = opendsc_lifecycle:start_link(#{
        local_capacity_reference => 10,
        local_high_watermark_percent => 80,
        local_clear_watermark_percent => 60
    }),
    Refs = [make_ref() || _ <- lists:seq(1, 8)],
    [ok = opendsc_lifecycle:admit_request(Ref) || Ref <- Refs],
    {ok, Registry} = opendsc_registry:start_link({#{}, []}),
    {ok, AlarmSup} = opendsc_alarm_sup:start_test_link(
        #{
            alarm_history_limit => 10,
            environment_discovery => false,
            environment_disk_discovery => false
        },
        []
    ),
    try
        await_local_alarm(true, 400),
        gen_server:cast(Registry, {local_pressure_changed, Lifecycle, 0, false}),
        _ = sys:get_state(Registry),
        await_local_alarm(true, 100),
        _ = sys:replace_state(Registry, fun(State) ->
            maps:remove(local_alarm_observation, State#{state_version => 5})
        end),
        ok = sys:suspend(Registry),
        try
            ok = sys:change_code(Registry, opendsc_registry, previous, [])
        after
            ok = sys:resume(Registry)
        end,
        await_local_observation(Registry, Lifecycle, 200),
        OldManager = whereis(opendsc_alarm),
        Monitor = monitor(process, OldManager),
        exit(whereis(opendsc_alarm_store), kill),
        receive
            {'DOWN', Monitor, process, OldManager, _} -> ok
        after 2000 -> error(alarm_restart_timeout)
        end,
        _ = supervisor:which_children(AlarmSup),
        await_local_alarm(true, 400),
        ok = opendsc_lifecycle:complete_request(hd(Refs)),
        await_local_alarm(true, 100),
        ok = opendsc_lifecycle:complete_request(lists:nth(2, Refs)),
        await_local_alarm(false, 400),
        ?assertMatch({ok, #{active := false, in_flight := 6}}, opendsc_lifecycle:local_pressure())
    after
        ok = gen_server:stop(Registry),
        ok = gen_server:stop(AlarmSup),
        ok = gen_server:stop(Lifecycle),
        [ok = application:stop(App) || App <- lists:reverse(SaslApps)]
    end.

await_local_observation(_, _, 0) ->
    error(local_observation_timeout);
await_local_observation(Registry, Lifecycle, Attempts) ->
    case sys:get_state(Registry) of
        #{state_version := 6, local_alarm_observation := {Lifecycle, _, true}} ->
            ok;
        _ ->
            timer:sleep(10),
            await_local_observation(Registry, Lifecycle, Attempts - 1)
    end.

await_local_alarm(_, 0) ->
    error(local_alarm_timeout);
await_local_alarm(Expected, Attempts) ->
    case opendsc_alarm:active() of
        Alarms when is_list(Alarms) ->
            Active = lists:any(
                fun(#{key := Key}) -> Key =:= {local_overload, {node, node()}} end,
                Alarms
            ),
            case Active =:= Expected of
                true ->
                    ok;
                false ->
                    timer:sleep(10),
                    await_local_alarm(Expected, Attempts - 1)
            end;
        {error, unavailable} ->
            timer:sleep(10),
            await_local_alarm(Expected, Attempts - 1)
    end.

lifecycle_upgrade_retains_in_flight_requests_test() ->
    Ref = make_ref(),
    OldState = #{requests => #{Ref => true}},
    {ok, State} = opendsc_lifecycle:code_change(old, OldState, []),
    ?assertMatch(
        #{
            state_version := 3,
            requests := #{Ref := true},
            doic_gate := disabled,
            local_pressure := false,
            local_doic_settings := #{local_capacity_reference := undefined}
        },
        State
    ),
    ?assertEqual({ok, State}, opendsc_lifecycle:code_change(current, State, [])),
    ?assertEqual(
        {ok, State},
        opendsc_lifecycle:code_change(
            old, maps:remove(doic_gate, State#{state_version => 2}), []
        )
    ),
    ?assertEqual(
        {error, unsupported_state_version},
        opendsc_lifecycle:code_change(newer, State#{state_version => 4}, [])
    ).

doic_gate_controls_readiness_and_admission_test() ->
    {ok, Lifecycle} = opendsc_lifecycle:start_link(),
    Parent = self(),
    Gate = spawn(fun() -> gate_loop(Parent) end),
    true = register(opendsc_doic_gate, Gate),
    Monitor = monitor(process, Gate),
    try
        OldRequest = make_ref(),
        ?assertEqual(ok, opendsc_lifecycle:admit_request(OldRequest)),
        ?assertEqual({error, unauthorized}, opendsc_lifecycle:attach_doic_gate()),
        ?assertEqual(ok, gate_call(Gate, attach)),
        ?assertMatch(
            #{readiness := not_ready, phase := starting, reasons := [doic_not_ready]},
            opendsc_lifecycle:status()
        ),
        ?assertEqual({error, doic_not_ready}, opendsc_lifecycle:mark_ready()),
        ?assertEqual(ok, opendsc_app:test_confirm_readiness()),
        ?assertMatch(
            #{readiness := not_ready, phase := starting, reasons := [doic_not_ready]},
            opendsc_lifecycle:status()
        ),
        ?assertEqual({error, unauthorized}, opendsc_lifecycle:mark_doic_ready()),
        ?assertEqual({error, unauthorized}, opendsc_lifecycle:block_doic()),
        ?assertEqual({error, quiescing}, opendsc_lifecycle:admit_request(make_ref())),
        ?assert(opendsc_lifecycle:watchdog_healthy()),
        ?assertEqual(ok, opendsc_lifecycle:complete_request(OldRequest)),
        ?assertEqual(ok, gate_call(Gate, ready)),
        ?assertMatch(#{readiness := ready}, opendsc_lifecycle:status()),
        ?assertEqual(ok, opendsc_lifecycle:admit_request(make_ref())),
        ?assertEqual(ok, gate_call(Gate, block)),
        ?assertMatch(
            #{readiness := not_ready, reasons := [doic_not_ready]},
            opendsc_lifecycle:status()
        ),
        ?assertEqual({error, quiescing}, opendsc_lifecycle:admit_request(make_ref())),
        ?assertEqual(ok, gate_call(Gate, ready)),
        exit(Gate, kill),
        receive
            {'DOWN', Monitor, process, Gate, _} -> ok
        after 1000 -> error(doic_gate_not_stopped)
        end,
        await_gate_not_ready(100),
        ?assertEqual({error, doic_not_ready}, opendsc_lifecycle:mark_ready()),
        ?assertEqual({error, quiescing}, opendsc_lifecycle:admit_request(make_ref())),
        ?assertNot(opendsc_lifecycle:watchdog_healthy()),
        Replacement = spawn(fun() -> gate_loop(Parent) end),
        true = register(opendsc_doic_gate, Replacement),
        ReplacementMonitor = monitor(process, Replacement),
        try
            ?assertEqual(ok, gate_call(Replacement, attach)),
            ?assertEqual({error, quiescing}, opendsc_lifecycle:admit_request(make_ref())),
            ?assertEqual(ok, gate_call(Replacement, ready)),
            ?assertMatch(#{readiness := ready}, opendsc_lifecycle:status()),
            ?assertEqual(ok, opendsc_lifecycle:mark_stopping()),
            ?assertEqual({error, invalid_transition}, gate_call(Replacement, ready))
        after
            exit(Replacement, kill),
            receive
                {'DOWN', ReplacementMonitor, process, Replacement, _} -> ok
            after 1000 -> error(replacement_gate_not_stopped)
            end
        end,
        ?assertMatch(
            #{phase := stopping, readiness := not_ready, reasons := [shutting_down]},
            opendsc_lifecycle:status()
        )
    after
        exit(Gate, kill),
        demonitor(Monitor, [flush]),
        ok = gen_server:stop(Lifecycle)
    end.

dead_gate_cannot_admit_queued_requests_test() ->
    {ok, Lifecycle} = opendsc_lifecycle:start_link(),
    Parent = self(),
    Gate = spawn(fun() -> gate_loop(Parent) end),
    true = register(opendsc_doic_gate, Gate),
    GateMonitor = monitor(process, Gate),
    try
        ?assertEqual(ok, gate_call(Gate, attach)),
        ?assertEqual(ok, gate_call(Gate, ready)),
        ok = sys:suspend(Lifecycle),
        {Caller, CallerMonitor} = spawn_monitor(fun() ->
            Parent ! {queued_admission, opendsc_lifecycle:admit_request(make_ref())}
        end),
        try
            await_queued_admission(Lifecycle, 100),
            exit(Gate, kill),
            receive
                {'DOWN', GateMonitor, process, Gate, _} -> ok
            after 1000 -> error(doic_gate_not_stopped)
            end
        after
            ok = sys:resume(Lifecycle)
        end,
        receive
            {queued_admission, Result} -> ?assertEqual({error, quiescing}, Result)
        after 1000 -> error(queued_admission_not_released)
        end,
        receive
            {'DOWN', CallerMonitor, process, Caller, normal} -> ok
        after 1000 -> error(queued_admission_caller_not_stopped)
        end,
        ?assertMatch(
            #{readiness := not_ready, reasons := [doic_not_ready]},
            opendsc_lifecycle:status()
        )
    after
        exit(Gate, kill),
        demonitor(GateMonitor, [flush]),
        ok = gen_server:stop(Lifecycle)
    end.

await_queued_admission(_, 0) ->
    error(admission_not_queued);
await_queued_admission(Lifecycle, Attempts) ->
    {messages, Messages} = process_info(Lifecycle, messages),
    case
        lists:any(
            fun
                ({'$gen_call', _, {admit_request, _}}) -> true;
                (_) -> false
            end,
            Messages
        )
    of
        true ->
            ok;
        false ->
            timer:sleep(10),
            await_queued_admission(Lifecycle, Attempts - 1)
    end.

gate_loop(Parent) ->
    receive
        {call, attach} -> Parent ! {gate_result, opendsc_lifecycle:attach_doic_gate()};
        {call, ready} -> Parent ! {gate_result, opendsc_lifecycle:mark_doic_ready()};
        {call, block} -> Parent ! {gate_result, opendsc_lifecycle:block_doic()}
    end,
    gate_loop(Parent).

gate_call(Gate, Operation) ->
    Gate ! {call, Operation},
    receive
        {gate_result, Result} -> Result
    after 1000 -> error({doic_gate_call_timeout, Operation})
    end.

await_gate_not_ready(0) ->
    error(doic_gate_readiness_not_withdrawn);
await_gate_not_ready(Attempts) ->
    case opendsc_lifecycle:status() of
        #{readiness := not_ready, reasons := [doic_not_ready]} ->
            ok;
        _ ->
            timer:sleep(10),
            await_gate_not_ready(Attempts - 1)
    end.

invalid_pressure_configuration_test() ->
    ?assertMatch(
        {error, #{setting := local_clear_watermark_percent}},
        opendsc_config_schema:local_doic_bootstrap(#{
            local_high_watermark_percent => 50, local_clear_watermark_percent => 50
        })
    ).

unset_capacity_never_activates_or_rejects_test() ->
    {ok, Lifecycle} = opendsc_lifecycle:start_link(),
    try
        Refs = [make_ref() || _ <- lists:seq(1, 50)],
        [ok = opendsc_lifecycle:admit_request(Ref) || Ref <- Refs],
        ?assertMatch({ok, #{active := false, in_flight := 50}}, opendsc_lifecycle:local_pressure())
    after
        ok = gen_server:stop(Lifecycle)
    end.

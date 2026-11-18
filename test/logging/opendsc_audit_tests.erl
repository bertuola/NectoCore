-module(opendsc_audit_tests).
-include_lib("eunit/include/eunit.hrl").

core_budget_caps_a_longer_adapter_deadline_test() ->
    Parent = self(),
    {ok, Pid} = opendsc_audit:start_link(#{
        write => fun(_, _, _) -> receive
            after 1000 -> ok
            end end,
        recover => fun(_) -> {ok, []} end,
        audit_timeout_ms => 100
    }),
    try
        ?assertEqual({ok, 100}, opendsc_audit:timeout()),
        Started = erlang:monotonic_time(millisecond),
        ?assertMatch(
            {error, #{reason := audit_timeout}},
            opendsc_audit:execute(
                context(), fun() -> Parent ! forbidden_effect end, 1000
            )
        ),
        ?assert(erlang:monotonic_time(millisecond) - Started < 750),
        receive
            forbidden_effect -> ?assert(false)
        after 0 -> ok
        end
    after
        gen_server:stop(Pid)
    end,
    ?assertEqual({error, audit_failure}, opendsc_audit:timeout()).

invalid_core_budget_is_never_replaced_by_a_successful_default_test() ->
    Parent = self(),
    lists:foreach(
        fun(Value) ->
            {Caller, Ref} = spawn_monitor(fun() ->
                process_flag(trap_exit, true),
                Parent !
                    {
                        self(),
                        opendsc_audit:start_link(#{
                            write => fun(_, _, _) -> ok end,
                            recover => fun(_) ->
                                Parent ! forbidden_recovery,
                                {ok, []}
                            end,
                            audit_timeout_ms => Value
                        })
                    }
            end),
            receive
                {Caller, Result} -> ?assertEqual({error, invalid_audit_timeout}, Result)
            after 1000 -> ?assert(false)
            end,
            receive
                {'DOWN', Ref, process, Caller, _} -> ok
            after 1000 -> ?assert(false)
            end,
            ?assertEqual({error, audit_failure}, opendsc_audit:timeout()),
            receive
                forbidden_recovery -> ?assert(false)
            after 0 -> ok
            end
        end,
        [99, 300001, <<"5000">>, infinity]
    ).

startup_recovery_uses_the_core_budget_test() ->
    Parent = self(),
    {Caller, Ref} = spawn_monitor(fun() ->
        Recover = fun(Deadline) ->
            Parent ! {recovering, self(), Deadline - erlang:monotonic_time(millisecond)},
            receive
                resume -> {ok, []}
            end
        end,
        {ok, Pid} = opendsc_audit:start_link(#{
            write => fun(_, _, _) -> ok end, recover => Recover, audit_timeout_ms => 1000
        }),
        Parent ! {recovered, Pid},
        receive
            stop -> gen_server:stop(Pid)
        end
    end),
    try
        receive
            {recovering, Worker, Budget} ->
                ?assert(Budget > 0 andalso Budget =< 1000),
                ?assertEqual({error, audit_failure}, opendsc_audit:timeout()),
                Worker ! resume
        after 1000 -> ?assert(false)
        end,
        receive
            {recovered, _} -> ?assertEqual({ok, 1000}, opendsc_audit:timeout())
        after 1000 -> ?assert(false)
        end
    after
        Caller ! stop,
        receive
            {'DOWN', Ref, process, Caller, _} -> ok
        after 1000 -> ?assert(false)
        end
    end.

intent_precedes_effect_and_outcome_precedes_reply_test() ->
    Parent = self(),
    Phase = atomics:new(1, []),
    Write = fun(Name, Fields, _) ->
        case Name of
            <<"audit.intent">> ->
                atomics:put(Phase, 1, 1);
            <<"audit.outcome">> ->
                ?assertEqual(2, atomics:get(Phase, 1)),
                atomics:put(Phase, 1, 3)
        end,
        Parent ! {write, Name, Fields},
        ok
    end,
    with_owner(Write, fun(Pid) ->
        Effect = fun() ->
            ?assertEqual(1, atomics:get(Phase, 1)),
            atomics:put(Phase, 1, 2),
            Parent ! effect,
            {{ok, changed}, success, 2}
        end,
        {audited, {ok, changed}, Id} = opendsc_audit:execute_test(Pid, context(), Effect, 1000),
        ?assertEqual(3, atomics:get(Phase, 1)),
        Intent =
            receive
                {write, <<"audit.intent">>, IntentFields} ->
                    ?assertEqual(Id, maps:get(operation_id, IntentFields)),
                    IntentFields
            after 0 -> erlang:error(missing_intent)
            end,
        receive
            effect -> ok
        after 0 -> ?assert(false)
        end,
        receive
            {write, <<"audit.outcome">>, Outcome} ->
                ?assertEqual(success, maps:get(result, Outcome)),
                ?assertEqual(2, maps:get(version, Outcome)),
                ?assertNotEqual(maps:get(event_id, Intent), maps:get(event_id, Outcome))
        after 0 -> ?assert(false)
        end,
        ?assertEqual([], opendsc_audit:pending_test(Pid))
    end).

failed_intent_never_invokes_effect_test() ->
    Parent = self(),
    with_owner(fun(_, _, _) -> {error, audit_failure} end, fun(Pid) ->
        ?assertMatch(
            {error, #{reason := audit_failure}},
            opendsc_audit:execute_test(
                Pid, context(), fun() -> Parent ! forbidden_effect end, 1000
            )
        ),
        receive
            forbidden_effect -> ?assert(false)
        after 0 -> ok
        end
    end).

failed_outcome_is_pending_and_never_success_test() ->
    Write = fun
        (<<"audit.intent">>, _, _) -> ok;
        (<<"audit.outcome">>, _, _) -> {error, audit_failure}
    end,
    with_owner(Write, fun(Pid) ->
        {error, #{reason := uncertain, operation_id := Id}} = opendsc_audit:execute_test(
            Pid, context(), fun() -> {{ok, changed}, success, 2} end, 1000
        ),
        [#{operation_id := Id}] = opendsc_audit:pending_test(Pid)
    end).

next_request_reconciles_failed_outcome_before_admission_test() ->
    Parent = self(),
    Tag = make_ref(),
    Sequence = atomics:new(1, []),
    Outcomes = atomics:new(1, []),
    Write = fun(Name, Fields, _) ->
        case Name =:= <<"audit.outcome">> andalso atomics:add_get(Outcomes, 1, 1) =:= 1 of
            true ->
                {error, audit_failure};
            false ->
                Parent ! {Tag, atomics:add_get(Sequence, 1, 1), {durable, Name, Fields}},
                ok
        end
    end,
    with_owner(Write, fun(Pid) ->
        {error, #{reason := uncertain, operation_id := First}} = opendsc_audit:execute_test(
            Pid, context(), fun() -> {changed, success, 2} end, 1000
        ),
        receive
            {Tag, _, {durable, <<"audit.intent">>, #{operation_id := First}}} -> ok
        after 0 -> ?assert(false)
        end,
        {audited, ok, Second} = opendsc_audit:execute_test(
            Pid,
            context(),
            fun() ->
                Parent ! {Tag, atomics:add_get(Sequence, 1, 1), effect},
                {ok, success, 2}
            end,
            1000
        ),
        Messages = [
            receive
                {Tag, Order, Message} -> {Order, Message}
            after 0 -> missing
            end
         || _ <- lists:seq(1, 4)
        ],
        ?assertMatch(
            [
                {2, {durable, <<"audit.reconciled">>, #{operation_id := First, result := uncertain}}},
                {3, {durable, <<"audit.intent">>, #{operation_id := Second}}},
                {4, effect},
                {5, {durable, <<"audit.outcome">>, #{operation_id := Second}}}
            ],
            lists:sort(Messages)
        ),
        ?assertMatch(
            [#{operation_id := First, result := uncertain}], opendsc_audit:pending_test(Pid)
        )
    end).

failed_request_reconciliation_blocks_new_effect_test() ->
    Parent = self(),
    Write = fun
        (<<"audit.intent">>, _, _) -> ok;
        (_, _, _) -> {error, audit_failure}
    end,
    with_owner(Write, fun(Pid) ->
        {error, #{reason := uncertain, operation_id := First}} = opendsc_audit:execute_test(
            Pid, context(), fun() -> {changed, success, 2} end, 1000
        ),
        ?assertEqual(
            {error, #{reason => audit_failure}},
            opendsc_audit:execute_test(
                Pid, context(), fun() -> Parent ! forbidden_effect end, 1000
            )
        ),
        ?assertMatch([#{operation_id := First}], opendsc_audit:pending_test(Pid)),
        receive
            forbidden_effect -> ?assert(false)
        after 0 -> ok
        end
    end).

synchronized_uncertain_outcome_is_not_rewritten_on_next_request_test() ->
    Parent = self(),
    with_owner(
        fun(Name, _, _) ->
            Parent ! Name,
            ok
        end,
        fun(Pid) ->
            {error, #{reason := uncertain}} = opendsc_audit:execute_test(
                Pid, context(), fun() -> {unknown, uncertain, 2} end, 1000
            ),
            ?assertMatch(
                {audited, ok, _},
                opendsc_audit:execute_test(Pid, context(), fun() -> {ok, success, 2} end, 1000)
            ),
            receive
                <<"audit.reconciled">> -> ?assert(false)
            after 0 -> ok
            end
        end
    ).

request_reconciliation_shares_the_new_request_deadline_test() ->
    Parent = self(),
    Write = fun
        (<<"audit.intent">>, _, _) ->
            ok;
        (<<"audit.outcome">>, _, _) ->
            {error, audit_failure};
        (<<"audit.reconciled">>, _, Deadline) ->
            Parent ! {reconciliation_deadline, Deadline},
            receive
                never_complete -> ok
            end
    end,
    with_owner(Write, fun(Pid) ->
        {error, #{reason := uncertain}} = opendsc_audit:execute_test(
            Pid, context(), fun() -> {changed, success, 2} end, 1000
        ),
        Before = erlang:monotonic_time(millisecond),
        Deadline = Before + 100,
        ?assertEqual(
            {error, #{reason => audit_timeout}},
            gen_server:call(
                Pid,
                {execute, context(), fun() -> Parent ! forbidden_effect end, Deadline,
                    binary:copy(<<"c">>, 32)},
                1000
            )
        ),
        receive
            {reconciliation_deadline, Observed} -> ?assertEqual(Deadline, Observed)
        after 0 -> ?assert(false)
        end,
        ?assert(erlang:monotonic_time(millisecond) - Before < 1000),
        receive
            forbidden_effect -> ?assert(false)
        after 0 -> ok
        end
    end).

failed_or_denied_effect_has_synchronized_outcome_test() ->
    lists:foreach(
        fun(Result) ->
            Parent = self(),
            with_owner(
                fun(Name, Fields, _) ->
                    Parent ! {Name, Fields},
                    ok
                end,
                fun(Pid) ->
                    ?assertMatch(
                        {audited, {error, forbidden}, _},
                        opendsc_audit:execute_test(
                            Pid, context(), fun() -> {{error, forbidden}, Result, 1} end, 1000
                        )
                    ),
                    receive
                        {<<"audit.intent">>, _} -> ok
                    after 0 -> ?assert(false)
                    end,
                    receive
                        {<<"audit.outcome">>, Fields} ->
                            ?assertEqual(Result, maps:get(result, Fields))
                    after 0 -> ?assert(false)
                    end
                end
            )
        end,
        [failed, denied]
    ).

effect_timeout_or_crash_remains_uncertain_test() ->
    lists:foreach(
        fun(Effect) ->
            with_owner(fun(_, _, _) -> ok end, fun(Pid) ->
                {error, #{reason := uncertain, operation_id := Id}} =
                    opendsc_audit:execute_test(Pid, context(), Effect, 100),
                [#{operation_id := Id}] = opendsc_audit:pending_test(Pid)
            end)
        end,
        [
            fun() -> receive
                after 500 -> {{ok, late}, success, 2}
                end end,
            fun() -> exit(synthetic_effect_crash) end,
            fun() -> invalid_effect_contract end
        ]
    ).

expired_queue_entry_and_invalid_context_do_not_execute_test() ->
    Parent = self(),
    Tag = make_ref(),
    with_owner(
        fun(_, _, _) ->
            Parent ! {Tag, unexpected_write},
            ok
        end,
        fun(Pid) ->
            ?assertMatch(
                {error, #{reason := invalid_request}},
                opendsc_audit:execute_test(
                    Pid,
                    maps:remove(actor_id, context()),
                    fun() -> Parent ! {Tag, effect} end,
                    1000
                )
            ),
            ?assertMatch(
                {error, #{reason := audit_timeout}},
                gen_server:call(
                    Pid,
                    {execute, context(), fun() -> Parent ! {Tag, effect} end,
                        erlang:monotonic_time(millisecond) - 1, binary:copy(<<"a">>, 32)}
                )
            ),
            receive
                {Tag, unexpected_write} -> ?assert(false)
            after 0 -> ok
            end,
            receive
                {Tag, effect} -> ?assert(false)
            after 0 -> ok
            end
        end
    ).

context() ->
    #{
        actor_id => <<"alice">>,
        actor_role => administrator,
        operation => <<"addPeer">>,
        version => 1
    }.

public_history_rejects_invalid_options_without_a_transport_test() ->
    lists:foreach(
        fun(Options) ->
            ?assertEqual({error, invalid_request}, opendsc:audit_history(Options))
        end,
        [
            undefined,
            [],
            #{limit => 0},
            #{limit => 101},
            #{cursor => none},
            #{cursor => <<>>},
            #{cursor => <<255>>},
            #{other => true},
            #{timeout => 99},
            #{timeout => 300001},
            #{timeout => infinity}
        ]
    ).

restart_recovers_uncertain_operations_without_replaying_effects_test() ->
    Store = ets:new(audit_test_store, [ordered_set, public]),
    Count = atomics:new(1, []),
    Write = fun
        (Name, Fields, _) when Name =/= <<"audit.outcome">> ->
            ets:insert(Store, {erlang:unique_integer([monotonic]), {Name, Fields}}),
            ok;
        (<<"audit.outcome">>, _, _) ->
            {error, audit_failure}
    end,
    Recover = fun(_) -> {ok, [Record || {_, Record} <- ets:tab2list(Store)]} end,
    try
        {ok, First} = opendsc_audit:start_link_test(Write, Recover),
        {error, #{reason := uncertain, operation_id := Id}} = opendsc_audit:execute_test(
            First,
            context(),
            fun() ->
                atomics:add(Count, 1, 1),
                {{ok, changed}, success, 2}
            end,
            1000
        ),
        gen_server:stop(First),
        {ok, Second} = opendsc_audit:start_link_test(Write, Recover),
        try
            [#{operation_id := Id}] = opendsc_audit:pending_test(Second),
            ?assertEqual(1, atomics:get(Count, 1))
        after
            gen_server:stop(Second)
        end
    after
        ets:delete(Store)
    end.

owner_crash_after_effect_never_returns_success_test() ->
    Parent = self(),
    Write = fun
        (<<"audit.intent">>, _, _) ->
            ok;
        (<<"audit.outcome">>, Fields, _) ->
            Parent ! {outcome_entered, maps:get(operation_id, Fields)},
            receive
                never_complete -> ok
            end
    end,
    {ok, Pid} = opendsc_audit:start_link_test(Write),
    unlink(Pid),
    spawn(fun() ->
        Reply = opendsc_audit:execute_test(
            Pid, context(), fun() -> {{ok, changed}, success, 2} end, 1000
        ),
        Parent ! {caller_reply, Reply}
    end),
    Id =
        receive
            {outcome_entered, OperationId} -> OperationId
        after 1000 -> erlang:error(effect_did_not_finish)
        end,
    exit(Pid, kill),
    receive
        {caller_reply, Reply} ->
            ?assertEqual({error, #{reason => uncertain, operation_id => Id}}, Reply)
    after 1000 -> erlang:error(caller_did_not_finish)
    end.

recovery_rejects_mismatched_correlation_and_failed_reader_test() ->
    Fields = (context())#{
        event_id => binary:copy(<<"b">>, 32),
        operation_id => binary:copy(<<"a">>, 32),
        result => pending
    },
    Intent = {<<"audit.intent">>, Fields},
    OtherActorOutcome =
        {<<"audit.outcome">>, Fields#{
            actor_id => <<"other-user">>, result => success
        }},
    lists:foreach(
        fun(Recover) ->
            Parent = self(),
            {Pid, Ref} = spawn_monitor(fun() ->
                process_flag(trap_exit, true),
                Parent ! {self(), opendsc_audit:start_link_test(fun(_, _, _) -> ok end, Recover)}
            end),
            receive
                {Pid, Result} -> ?assertEqual({error, audit_recovery_failed}, Result)
            after 1000 -> erlang:error(recovery_did_not_finish)
            end,
            receive
                {'DOWN', Ref, process, Pid, normal} -> ok
            after 1000 -> erlang:error(recovery_caller_did_not_finish)
            end
        end,
        [
            fun(_) -> {error, audit_failure} end,
            fun(_) -> {ok, [Intent, OtherActorOutcome]} end,
            fun(_) -> {ok, lists:duplicate(10001, Intent)} end
        ]
    ).

recovery_closes_definite_outcomes_without_reconciliation_test() ->
    lists:foreach(
        fun(Result) ->
            Fields = recovered_fields(),
            Recover = fun(_) ->
                {ok, [
                    {<<"audit.intent">>, Fields},
                    {<<"audit.outcome">>, Fields#{result => Result, version => 2}}
                ]}
            end,
            Writes = atomics:new(1, []),
            {ok, Pid} = opendsc_audit:start_link_test(
                fun(_, _, _) ->
                    atomics:add(Writes, 1, 1),
                    ok
                end,
                Recover
            ),
            try
                ?assertEqual([], opendsc_audit:pending_test(Pid)),
                ?assertEqual(0, atomics:get(Writes, 1))
            after
                gen_server:stop(Pid)
            end
        end,
        [success, failed, denied]
    ).

recovery_reconciles_once_without_replaying_effects_test() ->
    Parent = self(),
    Fields = recovered_fields(),
    Recover = fun(_) -> {ok, [{<<"audit.intent">>, Fields}]} end,
    Write = fun(Name, Record, _) ->
        Parent ! {reconciled, Name, Record},
        ok
    end,
    {ok, First} = opendsc_audit:start_link_test(Write, Recover),
    Reconciled =
        try
            receive
                {reconciled, <<"audit.reconciled">>, Record} ->
                    ?assertEqual(uncertain, maps:get(result, Record)),
                    ?assertEqual(unresolved, maps:get(reason, Record)),
                    ?assertNotEqual(maps:get(event_id, Fields), maps:get(event_id, Record)),
                    ?assertEqual([Record], opendsc_audit:pending_test(First)),
                    Record
            after 0 -> erlang:error(missing_reconciliation)
            end
        after
            gen_server:stop(First)
        end,
    {ok, Second} = opendsc_audit:start_link_test(
        Write,
        fun(_) ->
            {ok, [{<<"audit.intent">>, Fields}, {<<"audit.reconciled">>, Reconciled}]}
        end
    ),
    try
        [#{result := uncertain}] = opendsc_audit:pending_test(Second),
        receive
            {reconciled, _, _} -> erlang:error(repeated_reconciliation)
        after 0 -> ok
        end
    after
        gen_server:stop(Second)
    end.

failed_reconciliation_prevents_startup_test() ->
    Parent = self(),
    {Pid, Ref} = spawn_monitor(fun() ->
        process_flag(trap_exit, true),
        Parent !
            {
                self(),
                opendsc_audit:start_link_test(
                    fun(_, _, _) -> {error, audit_failure} end,
                    fun(_) -> {ok, [{<<"audit.intent">>, recovered_fields()}]} end
                )
            }
    end),
    receive
        {Pid, Result} -> ?assertEqual({error, audit_recovery_failed}, Result)
    after 1000 -> erlang:error(recovery_did_not_finish)
    end,
    receive
        {'DOWN', Ref, process, Pid, normal} -> ok
    after 1000 -> erlang:error(recovery_caller_did_not_finish)
    end.

recovered_fields() ->
    (context())#{
        event_id => binary:copy(<<"b">>, 32),
        operation_id => binary:copy(<<"a">>, 32),
        result => pending
    }.

one_deadline_covers_both_writes_test() ->
    Parent = self(),
    with_owner(
        fun(_, _, Deadline) ->
            Parent ! {deadline, Deadline},
            ok
        end,
        fun(Pid) ->
            {audited, ok, _} = opendsc_audit:execute_test(
                Pid, context(), fun() -> {ok, success, 1} end, 1000
            ),
            First =
                receive
                    {deadline, D1} -> D1
                after 0 -> erlang:error(missing_deadline)
                end,
            receive
                {deadline, D2} -> ?assertEqual(First, D2)
            after 0 -> erlang:error(missing_deadline)
            end
        end
    ).

provider_result_and_context_payload_never_enter_pending_state_test() ->
    Secret = <<"synthetic-one-time-token-not-for-audit-state">>,
    with_owner(fun(_, _, _) -> ok end, fun(Pid) ->
        {audited, Secret, _} = opendsc_audit:execute_test(
            Pid, (context())#{payload => Secret}, fun() -> {Secret, success, 2} end, 1000
        ),
        ?assertEqual(nomatch, binary:match(term_to_binary(sys:get_status(Pid)), Secret)),
        ?assertEqual([], opendsc_audit:pending_test(Pid))
    end).

status_redacts_debug_messages_reasons_and_queued_context_test() ->
    Secret = <<"synthetic-secret-in-runtime-diagnostics">>,
    Status = #{
        state => #{pending => #{}},
        message => Secret,
        reason => Secret,
        log => [Secret],
        unexpected => Secret
    },
    ?assertEqual(
        nomatch,
        binary:match(term_to_binary(opendsc_audit:format_status(Status)), Secret)
    ).

provider_exceptions_never_reach_runtime_logs_test() ->
    Parent = self(),
    Secret = <<"synthetic-private-exception-payload">>,
    Filter = fun(Event, _) ->
        Parent ! {audit_runtime_log, Event},
        Event
    end,
    ok = logger:add_primary_filter(audit_exception_capture, {Filter, undefined}),
    try
        lists:foreach(
            fun(Effect) ->
                with_owner(fun(_, _, _) -> ok end, fun(Pid) ->
                    ?assertMatch(
                        {error, #{reason := uncertain}},
                        opendsc_audit:execute_test(Pid, context(), Effect, 1000)
                    ),
                    assert_no_secret_logs(Secret, erlang:monotonic_time(millisecond) + 100)
                end)
            end,
            [
                fun() -> erlang:error(Secret) end,
                fun() -> throw(Secret) end,
                fun() -> exit(Secret) end
            ]
        )
    after
        ok = logger:remove_primary_filter(audit_exception_capture)
    end.

assert_no_secret_logs(Secret, Deadline) ->
    Wait = max(0, Deadline - erlang:monotonic_time(millisecond)),
    receive
        {audit_runtime_log, Event} ->
            ?assertEqual(nomatch, binary:match(term_to_binary(Event), Secret)),
            assert_no_secret_logs(Secret, Deadline)
    after Wait ->
        ok
    end.

queued_request_cannot_gain_a_fresh_deadline_test() ->
    Parent = self(),
    with_owner(fun(_, _, _) -> ok end, fun(Pid) ->
        spawn(fun() ->
            Reply = opendsc_audit:execute_test(
                Pid,
                context(),
                fun() ->
                    Parent ! {effect_waiting, self()},
                    receive
                        release -> {ok, success, 1}
                    end
                end,
                1000
            ),
            Parent ! {first_reply, Reply}
        end),
        Worker =
            receive
                {effect_waiting, W} -> W
            after 1000 -> erlang:error(first_effect_did_not_start)
            end,
        spawn(fun() ->
            Parent !
                {second_reply,
                    opendsc_audit:execute_test(
                        Pid, context(), fun() -> Parent ! forbidden_effect end, 100
                    )}
        end),
        receive
            {second_reply, Reply} ->
                ?assertMatch({error, #{reason := uncertain, operation_id := _}}, Reply)
        after 1000 -> erlang:error(second_caller_did_not_timeout)
        end,
        Worker ! release,
        receive
            {first_reply, Reply1} -> ?assertMatch({audited, ok, _}, Reply1)
        after 1000 -> erlang:error(first_caller_did_not_finish)
        end,
        ?assertEqual([], opendsc_audit:pending_test(Pid)),
        receive
            forbidden_effect -> ?assert(false)
        after 0 -> ok
        end
    end).

with_owner(Write, Test) ->
    {ok, Pid} = opendsc_audit:start_link_test(Write),
    try
        Test(Pid)
    after
        gen_server:stop(Pid)
    end.

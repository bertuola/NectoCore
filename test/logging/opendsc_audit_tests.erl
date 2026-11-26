-module(opendsc_audit_tests).
-include_lib("eunit/include/eunit.hrl").
-export([child_case/2, start/2, stop/1]).

maintenance_audit_rejects_invalid_release_root_test() ->
    lists:foreach(
        fun(Root) ->
            ?assertEqual({error, audit_failure}, opendsc_audit:start_link_maintenance(Root))
        end,
        [undefined, "", "relative", "/nonexistent-opendsc-release"]
    ).

audit_state_upgrade_requires_recoverable_high_water_test() ->
    Write = fun(_, _, _) -> ok end,
    Pending = #{},
    ?assertEqual(
        {error, audit_recovery_required},
        opendsc_audit:code_change(old, #{write => Write, pending => Pending}, undefined)
    ),
    ?assertEqual(
        {error, audit_recovery_required},
        opendsc_audit:code_change(
            old, #{write => Write, pending => Pending, high_water => 17}, undefined
        )
    ),
    ?assertEqual(
        {error, audit_recovery_required},
        opendsc_audit:code_change(old, #{state_version => 1}, undefined)
    ).

core_budget_caps_a_longer_adapter_deadline_test() ->
    Parent = self(),
    {ok, Pid} = opendsc_audit:start_link(#{
        write => fun(_, _, _) -> receive
            after 1000 -> ok
            end end,
        recover => fun(_) -> {ok, []} end,
        sequence => opendsc_audit:sequence_test(),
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
                            sequence => opendsc_audit:sequence_test(),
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
            write => fun(_, _, _) -> ok end,
            recover => Recover,
            sequence => opendsc_audit:sequence_test(),
            audit_timeout_ms => 1000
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
        Effect = fun(OperationId) ->
            ?assertEqual(1, atomics:get(Phase, 1)),
            atomics:put(Phase, 1, 2),
            Parent ! {effect, OperationId},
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
            {effect, Id} -> ok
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

configuration_context_and_sequence_survive_intent_and_outcome_test() ->
    Parent = self(),
    Write = fun(Name, Fields, _) ->
        Parent ! {audit_write, Name, Fields},
        ok
    end,
    Context = (context())#{target => <<"peer:in">>, source => <<"local">>},
    with_owner(Write, fun(Pid) ->
        {audited, ok, _} = opendsc_audit:execute_test(
            Pid, Context, fun() -> {ok, success, 2} end, 1000
        ),
        Intent =
            receive
                {audit_write, <<"audit.intent">>, IntentFields} -> IntentFields
            after 0 -> error(missing_intent)
            end,
        Outcome =
            receive
                {audit_write, <<"audit.outcome">>, OutcomeFields} -> OutcomeFields
            after 0 -> error(missing_outcome)
            end,
        ?assertMatch(#{target := <<"peer:in">>, source := <<"local">>}, Intent),
        ?assertMatch(#{target := <<"peer:in">>, source := <<"local">>}, Outcome),
        IntentSequence = maps:get(sequence, Intent),
        OutcomeSequence = maps:get(sequence, Outcome),
        ?assert(is_integer(IntentSequence) andalso IntentSequence > 0),
        ?assert(is_integer(OutcomeSequence) andalso OutcomeSequence > IntentSequence)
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
                {2,
                    {durable, <<"audit.reconciled">>, #{operation_id := First, result := uncertain}}},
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
        version => 1,
        target => <<"configuration">>,
        source => <<"local">>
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

recovery_rejects_changed_configuration_target_and_source_test() ->
    Fields = (recovered_fields())#{
        target => <<"peer:in">>, source => <<"local">>, sequence => 7
    },
    Intent = {<<"audit.intent">>, Fields},
    Outcomes = [
        {<<"audit.outcome">>, Fields#{
            target => <<"peer:other">>, result => success, sequence => 8
        }},
        {<<"audit.outcome">>, Fields#{source => <<"other">>, result => success, sequence => 8}},
        {<<"audit.outcome">>, Fields#{result => success, sequence => 7}},
        {<<"audit.outcome">>, Fields#{result => success, sequence => 6}},
        {<<"audit.outcome">>, Fields#{result => success, sequence => 0}},
        {<<"audit.outcome">>, maps:remove(sequence, Fields#{result => success})}
    ],
    lists:foreach(
        fun(Outcome) ->
            Parent = self(),
            {Pid, Ref} = spawn_monitor(fun() ->
                process_flag(trap_exit, true),
                Result = opendsc_audit:start_link_test(
                    fun(_, _, _) -> ok end, fun(_) -> {ok, [Intent, Outcome]} end
                ),
                Parent ! {self(), Result},
                receive
                    stop -> ok
                end,
                case Result of
                    {ok, Owner} -> gen_server:stop(Owner);
                    _ -> ok
                end
            end),
            Result =
                receive
                    {Pid, Reply} -> Reply
                after 1000 -> error(recovery_did_not_finish)
                end,
            Pid ! stop,
            receive
                {'DOWN', Ref, process, Pid, normal} -> ok
            after 1000 -> error(recovery_caller_did_not_finish)
            end,
            ?assertEqual({error, audit_recovery_failed}, Result)
        end,
        Outcomes
    ).

recovery_rejects_partial_context_on_legacy_records_test() ->
    Parent = self(),
    Legacy = recovered_fields(),
    Records = [{<<"audit.intent">>, Legacy#{target => <<"peer:in">>}}],
    {Caller, Ref} = spawn_monitor(fun() ->
        process_flag(trap_exit, true),
        Result = opendsc_audit:start_link_test(
            fun(_, _, _) ->
                Parent ! unexpected_write,
                ok
            end,
            fun(_) -> {ok, Records} end
        ),
        Parent ! {self(), Result},
        case Result of
            {ok, Owner} -> gen_server:stop(Owner);
            _ -> ok
        end
    end),
    receive
        {Caller, Result} -> ?assertEqual({error, audit_recovery_failed}, Result)
    after 1000 -> error(recovery_did_not_finish)
    end,
    receive
        {'DOWN', Ref, process, Caller, normal} -> ok
    after 1000 -> error(recovery_caller_did_not_finish)
    end,
    receive
        unexpected_write -> error(recovery_wrote_before_validation)
    after 0 -> ok
    end.

sequence_continues_after_owner_recovery_test() ->
    Parent = self(),
    Fields = (recovered_fields())#{
        target => <<"peer:in">>, source => <<"local">>, sequence => 7
    },
    Records = [
        {<<"audit.intent">>, Fields},
        {<<"audit.outcome">>, Fields#{
            event_id => binary:copy(<<"c">>, 32), result => success, sequence => 8
        }}
    ],
    Write = fun(Name, Record, _) ->
        Parent ! {recovered_write, Name, Record},
        ok
    end,
    {ok, Pid} = opendsc_audit:start_link_test(Write, fun(_) -> {ok, Records} end),
    try
        Context = (context())#{target => <<"peer:in">>, source => <<"local">>},
        {audited, ok, _} = opendsc_audit:execute_test(
            Pid, Context, fun() -> {ok, success, 2} end, 1000
        ),
        receive
            {recovered_write, <<"audit.intent">>, #{sequence := Sequence}} ->
                ?assert(Sequence > 8)
        after 0 -> error(missing_sequenced_intent)
        end
    after
        gen_server:stop(Pid)
    end.

sequence_gap_remains_visible_and_high_water_is_preserved_test() ->
    Parent = self(),
    Fields = (recovered_fields())#{
        target => <<"peer:in">>, source => <<"local">>, sequence => 7
    },
    Records = [
        {<<"audit.intent">>, Fields},
        {<<"audit.outcome">>, Fields#{
            event_id => binary:copy(<<"c">>, 32), result => success, sequence => 9
        }}
    ],
    Write = fun(Name, Record, _) ->
        Parent ! {gap_write, Name, Record},
        ok
    end,
    {ok, Pid} = opendsc_audit:start_link_test(Write, fun(_) -> {ok, Records} end),
    try
        Context = (context())#{target => <<"peer:in">>, source => <<"local">>},
        {audited, ok, _} = opendsc_audit:execute_test(
            Pid, Context, fun() -> {ok, success, 2} end, 1000
        ),
        receive
            {gap_write, <<"audit.intent">>, #{sequence := 10}} -> ok
        after 0 -> error(missing_high_water_intent)
        end,
        receive
            {gap_write, <<"audit.outcome">>, #{sequence := 11}} -> ok
        after 0 -> error(missing_high_water_outcome)
        end
    after
        gen_server:stop(Pid)
    end.

recovery_rejects_reused_sequence_across_transactions_test() ->
    Parent = self(),
    Fields = (recovered_fields())#{
        target => <<"peer:in">>, source => <<"local">>, sequence => 7
    },
    Other = Fields#{
        event_id => binary:copy(<<"d">>, 32),
        operation_id => binary:copy(<<"e">>, 32)
    },
    Records = [
        {<<"audit.intent">>, Fields},
        {<<"audit.outcome">>, Fields#{
            event_id => binary:copy(<<"c">>, 32), result => success, sequence => 8
        }},
        {<<"audit.intent">>, Other#{sequence => 8}}
    ],
    {Caller, Ref} = spawn_monitor(fun() ->
        process_flag(trap_exit, true),
        Result = opendsc_audit:start_link_test(
            fun(_, _, _) ->
                Parent ! unexpected_write,
                ok
            end,
            fun(_) -> {ok, Records} end
        ),
        Parent ! {self(), Result},
        case Result of
            {ok, Owner} -> gen_server:stop(Owner);
            _ -> ok
        end
    end),
    receive
        {Caller, Result} -> ?assertEqual({error, audit_recovery_failed}, Result)
    after 1000 -> error(recovery_did_not_finish)
    end,
    receive
        {'DOWN', Ref, process, Caller, normal} -> ok
    after 1000 -> error(recovery_caller_did_not_finish)
    end,
    receive
        unexpected_write -> error(recovery_wrote_before_validation)
    after 0 -> ok
    end.

recovery_rejects_decreasing_sequence_across_transactions_test() ->
    Parent = self(),
    Fields = (recovered_fields())#{
        target => <<"peer:in">>, source => <<"local">>, sequence => 7
    },
    Other = Fields#{
        event_id => binary:copy(<<"d">>, 32),
        operation_id => binary:copy(<<"e">>, 32),
        sequence => 8
    },
    Records = [
        {<<"audit.intent">>, Fields},
        {<<"audit.outcome">>, Fields#{
            event_id => binary:copy(<<"c">>, 32), result => success, sequence => 9
        }},
        {<<"audit.intent">>, Other}
    ],
    {Caller, Ref} = spawn_monitor(fun() ->
        process_flag(trap_exit, true),
        Result = opendsc_audit:start_link_test(
            fun(_, _, _) ->
                Parent ! unexpected_write,
                ok
            end,
            fun(_) -> {ok, Records} end
        ),
        Parent ! {self(), Result},
        case Result of
            {ok, Owner} -> gen_server:stop(Owner);
            _ -> ok
        end
    end),
    receive
        {Caller, Result} -> ?assertEqual({error, audit_recovery_failed}, Result)
    after 1000 -> error(recovery_did_not_finish)
    end,
    receive
        {'DOWN', Ref, process, Caller, normal} -> ok
    after 1000 -> error(recovery_caller_did_not_finish)
    end,
    receive
        unexpected_write -> error(recovery_wrote_before_validation)
    after 0 -> ok
    end.

reconciliation_allocates_sequence_after_recovered_intent_test() ->
    Parent = self(),
    Fields = (recovered_fields())#{
        target => <<"peer:in">>, source => <<"local">>, sequence => 7
    },
    Write = fun(Name, Record, _) ->
        Parent ! {sequenced_write, Name, Record},
        ok
    end,
    {ok, Pid} = opendsc_audit:start_link_test(
        Write, fun(_) -> {ok, [{<<"audit.intent">>, Fields}]} end
    ),
    try
        ReconciledSequence =
            receive
                {sequenced_write, <<"audit.reconciled">>, #{sequence := Sequence}} ->
                    ?assert(Sequence > 7),
                    Sequence
            after 0 -> error(missing_sequenced_reconciliation)
            end,
        Context = (context())#{target => <<"peer:in">>, source => <<"local">>},
        {audited, ok, _} = opendsc_audit:execute_test(
            Pid, Context, fun() -> {ok, success, 2} end, 1000
        ),
        IntentSequence =
            receive
                {sequenced_write, <<"audit.intent">>, #{sequence := Sequence1}} ->
                    ?assert(Sequence1 > ReconciledSequence),
                    Sequence1
            after 0 -> error(missing_sequenced_intent)
            end,
        receive
            {sequenced_write, <<"audit.outcome">>, #{sequence := Sequence2}} ->
                ?assert(Sequence2 > IntentSequence)
        after 0 -> error(missing_sequenced_outcome)
        end
    after
        gen_server:stop(Pid)
    end.

failed_outcome_sequence_is_not_reused_for_reconciliation_test() ->
    Parent = self(),
    Outcomes = atomics:new(1, []),
    Write = fun(Name, Fields, _) ->
        Parent ! {sequence_attempt, Name, Fields},
        case Name =:= <<"audit.outcome">> andalso atomics:add_get(Outcomes, 1, 1) =:= 1 of
            true -> {error, audit_failure};
            false -> ok
        end
    end,
    Context = (context())#{target => <<"peer:in">>, source => <<"local">>},
    with_owner(Write, fun(Pid) ->
        {error, #{reason := uncertain}} = opendsc_audit:execute_test(
            Pid, Context, fun() -> {changed, success, 2} end, 1000
        ),
        receive
            {sequence_attempt, <<"audit.intent">>, #{sequence := _}} -> ok
        after 0 -> error(missing_sequenced_intent)
        end,
        FailedSequence =
            receive
                {sequence_attempt, <<"audit.outcome">>, #{sequence := Sequence}} -> Sequence
            after 0 -> error(missing_failed_sequence)
            end,
        ?assertMatch(
            {audited, ok, _},
            opendsc_audit:execute_test(Pid, Context, fun() -> {ok, success, 2} end, 1000)
        ),
        ReconcileSequence =
            receive
                {sequence_attempt, <<"audit.reconciled">>, #{sequence := Reconciled}} ->
                    ?assert(Reconciled > FailedSequence),
                    Reconciled
            after 0 -> error(missing_sequenced_reconciliation)
            end,
        IntentSequence =
            receive
                {sequence_attempt, <<"audit.intent">>, #{sequence := NextIntent}} ->
                    ?assert(NextIntent > ReconcileSequence),
                    NextIntent
            after 0 -> error(missing_next_sequenced_intent)
            end,
        receive
            {sequence_attempt, <<"audit.outcome">>, #{sequence := NextOutcome}} ->
                ?assert(NextOutcome > IntentSequence)
        after 0 -> error(missing_next_sequenced_outcome)
        end
    end).

failed_reconciliation_sequence_is_not_reused_test() ->
    Parent = self(),
    Outcomes = atomics:new(1, []),
    Reconciliations = atomics:new(1, []),
    Write = fun(Name, Fields, _) ->
        Parent ! {reconciliation_attempt, Name, Fields},
        case Name of
            <<"audit.outcome">> ->
                case atomics:add_get(Outcomes, 1, 1) of
                    1 -> {error, audit_failure};
                    _ -> ok
                end;
            <<"audit.reconciled">> ->
                case atomics:add_get(Reconciliations, 1, 1) of
                    1 -> {error, audit_failure};
                    _ -> ok
                end;
            _ ->
                ok
        end
    end,
    with_owner(Write, fun(Pid) ->
        ?assertMatch(
            {error, #{reason := uncertain}},
            opendsc_audit:execute_test(Pid, context(), fun() -> {changed, success, 2} end, 1000)
        ),
        ?assertEqual(
            {error, #{reason => audit_failure}},
            opendsc_audit:execute_test(Pid, context(), fun() -> error(unexpected_effect) end, 1000)
        ),
        FailedSequence =
            receive
                {reconciliation_attempt, <<"audit.reconciled">>, #{sequence := Failed}} -> Failed
            after 0 -> error(missing_failed_reconciliation)
            end,
        ?assertMatch(
            {audited, ok, _},
            opendsc_audit:execute_test(Pid, context(), fun() -> {ok, success, 2} end, 1000)
        ),
        receive
            {reconciliation_attempt, <<"audit.reconciled">>, #{sequence := Retried}} ->
                ?assert(Retried > FailedSequence)
        after 0 -> error(missing_retried_reconciliation)
        end
    end).

sequence_reservation_failure_prevents_audit_write_and_effect_test() ->
    Parent = self(),
    Reservations = atomics:new(1, []),
    SequenceStore = #{
        open => fun(0, _) -> {ok, 0, sequence_store} end,
        reserve => fun(sequence_store, 1, _) ->
            atomics:add(Reservations, 1, 1),
            {error, audit_failure}
        end
    },
    Write = fun(_, _, _) ->
        Parent ! unexpected_sequence_write,
        ok
    end,
    {ok, Pid} = opendsc_audit:start_link_test(Write, fun(_) -> {ok, []} end, SequenceStore),
    try
        ?assertMatch(
            {error, #{reason := audit_failure}},
            opendsc_audit:execute_test(
                Pid, context(), fun() -> Parent ! unexpected_sequence_effect end, 1000
            )
        ),
        ?assertMatch(
            {error, #{reason := audit_failure}},
            opendsc_audit:execute_test(
                Pid, context(), fun() -> Parent ! unexpected_sequence_effect end, 1000
            )
        ),
        ?assertEqual(1, atomics:get(Reservations, 1)),
        receive
            unexpected_sequence_write -> error(write_without_sequence_reservation);
            unexpected_sequence_effect -> error(effect_without_sequence_reservation)
        after 0 -> ok
        end
    after
        gen_server:stop(Pid)
    end.

expired_reservation_never_writes_or_executes_effect_test() ->
    Parent = self(),
    SequenceStore = #{
        open => fun(0, _) -> {ok, 0, sequence_store} end,
        reserve => fun(sequence_store, 1, _) ->
            receive
            after 250 -> ok
            end,
            Parent ! reservation_finished,
            {ok, sequence_store}
        end
    },
    Write = fun(_, _, _) ->
        Parent ! unexpected_sequence_write,
        ok
    end,
    {ok, Pid} = opendsc_audit:start_link_test(Write, fun(_) -> {ok, []} end, SequenceStore),
    try
        ?assertMatch(
            {error, _},
            opendsc_audit:execute_test(
                Pid, context(), fun() -> Parent ! unexpected_sequence_effect end, 100
            )
        ),
        receive
            reservation_finished -> ok
        after 1000 -> error(reservation_did_not_finish)
        end,
        ?assertMatch(
            {error, #{reason := audit_failure}},
            opendsc_audit:execute_test(
                Pid, context(), fun() -> Parent ! unexpected_sequence_effect end, 1000
            )
        ),
        receive
            unexpected_sequence_write -> error(write_after_reservation_timeout);
            unexpected_sequence_effect -> error(effect_after_reservation_timeout)
        after 0 -> ok
        end
    after
        gen_server:stop(Pid)
    end.

sequence_recovery_failure_prevents_reconciliation_test() ->
    Parent = self(),
    Fields = (recovered_fields())#{
        target => <<"peer:in">>, source => <<"local">>, sequence => 7
    },
    Records = [{<<"audit.intent">>, Fields}],
    lists:foreach(
        fun(Open) ->
            {Caller, Ref} = spawn_monitor(fun() ->
                process_flag(trap_exit, true),
                SequenceStore = #{
                    open => Open,
                    reserve => fun(_, _, _) ->
                        Parent ! unexpected_sequence_reservation,
                        {error, audit_failure}
                    end
                },
                Result = opendsc_audit:start_link_test(
                    fun(_, _, _) ->
                        Parent ! unexpected_sequence_write,
                        ok
                    end,
                    fun(_) -> {ok, Records} end,
                    SequenceStore
                ),
                Parent ! {self(), Result},
                case Result of
                    {ok, Owner} -> gen_server:stop(Owner);
                    _ -> ok
                end
            end),
            receive
                {Caller, Result} ->
                    ?assertEqual({error, audit_recovery_failed}, Result);
                {'DOWN', Ref, process, Caller, Reason} ->
                    error({sequence_recovery_caller_failed, Reason})
            after 1000 -> error(sequence_recovery_did_not_finish)
            end,
            receive
                {'DOWN', Ref, process, Caller, normal} -> ok
            after 1000 -> error(sequence_recovery_caller_did_not_finish)
            end,
            receive
                unexpected_sequence_write -> error(write_without_sequence_recovery);
                unexpected_sequence_reservation -> error(reservation_without_sequence_recovery)
            after 0 -> ok
            end
        end,
        [
            fun(_, _) -> {error, audit_failure} end,
            fun(7, _) -> {ok, 6, sequence_store} end
        ]
    ).

sequence_open_obeys_startup_deadline_test() ->
    Parent = self(),
    {Caller, Ref} = spawn_monitor(fun() ->
        process_flag(trap_exit, true),
        Result = opendsc_audit:start_link(#{
            write => fun(_, _, _) -> ok end,
            recover => fun(_) -> {ok, []} end,
            sequence => #{
                open => fun(_, _) ->
                    Parent ! {sequence_open_started, self(), whereis(opendsc_audit)},
                    receive
                    after 1500 -> {ok, 0, sequence_store}
                    end
                end,
                reserve => fun(_, _, _) -> {error, audit_failure} end
            },
            audit_timeout_ms => 100
        }),
        Parent ! {sequence_open_result, self(), Result}
    end),
    {Worker, Owner} =
        receive
            {sequence_open_started, Pid, AuditPid} -> {Pid, AuditPid}
        after 1000 -> error(sequence_open_not_started)
        end,
    try
        receive
            {sequence_open_result, Caller, Result} ->
                ?assertEqual({error, audit_recovery_failed}, Result)
        after 750 -> error(sequence_open_deadline_not_enforced)
        end,
        receive
            {'DOWN', Ref, process, Caller, normal} -> ok
        after 1000 -> error(sequence_open_caller_did_not_finish)
        end
    after
        exit(Worker, kill),
        exit(Owner, kill),
        exit(Caller, kill),
        erlang:demonitor(Ref, [flush])
    end.

sequence_reconciliation_obeys_startup_deadline_test() ->
    Parent = self(),
    Fields = (recovered_fields())#{
        target => <<"peer:in">>, source => <<"local">>, sequence => 7
    },
    {Caller, Ref} = spawn_monitor(fun() ->
        process_flag(trap_exit, true),
        Result = opendsc_audit:start_link(#{
            write => fun(_, _, _) ->
                Parent ! unexpected_reconciliation_write,
                ok
            end,
            recover => fun(_) -> {ok, [{<<"audit.intent">>, Fields}]} end,
            sequence => #{
                open => fun(7, _) -> {ok, 7, sequence_store} end,
                reserve => fun(sequence_store, 8, _) ->
                    Parent ! {reconciliation_reservation_started, self(), whereis(opendsc_audit)},
                    receive
                        release_reconciliation -> {ok, sequence_store}
                    end
                end
            },
            audit_timeout_ms => 100
        }),
        Parent ! {reconciliation_start_result, self(), Result}
    end),
    {Worker, Owner} =
        receive
            {reconciliation_reservation_started, Pid, AuditPid} -> {Pid, AuditPid}
        after 1000 -> error(reconciliation_reservation_not_started)
        end,
    try
        receive
            {reconciliation_start_result, Caller, Result} ->
                ?assertEqual({error, audit_recovery_failed}, Result)
        after 750 -> error(reconciliation_deadline_not_enforced)
        end,
        ?assert(is_process_alive(Worker)),
        Worker ! release_reconciliation,
        receive
            {'DOWN', Ref, process, Caller, normal} -> ok
        after 1000 -> error(reconciliation_caller_did_not_finish)
        end,
        receive
            unexpected_reconciliation_write -> error(write_after_reconciliation_timeout)
        after 0 -> ok
        end
    after
        Worker ! release_reconciliation,
        exit(Owner, kill),
        exit(Caller, kill),
        erlang:demonitor(Ref, [flush])
    end.

restart_refuses_inflight_sequence_reservation_test() ->
    Parent = self(),
    Counter = atomics:new(1, []),
    SequenceStore = #{
        open => fun(High, _) ->
            Current = atomics:get(Counter, 1),
            case Current >= High of
                true -> {ok, Current, Counter};
                false -> {error, audit_failure}
            end
        end,
        reserve => fun(Ref, Sequence, _) ->
            case Sequence of
                1 ->
                    Parent ! {inflight_reservation, self()},
                    receive
                        release_inflight -> ok
                    end;
                _ ->
                    ok
            end,
            case atomics:compare_exchange(Ref, 1, Sequence - 1, Sequence) of
                ok -> {ok, Ref};
                _ -> {error, audit_failure}
            end
        end
    },
    Write = fun(Name, Fields, _) ->
        Parent ! {inflight_write, Name, Fields},
        ok
    end,
    {ok, First} = opendsc_audit:start_link_test(Write, fun(_) -> {ok, []} end, SequenceStore),
    unlink(First),
    FirstMonitor = erlang:monitor(process, First),
    {Caller, CallerMonitor} = spawn_monitor(fun() ->
        Parent !
            {inflight_result,
                opendsc_audit:execute_test(
                    First, context(), fun() -> Parent ! unexpected_inflight_effect end, 100
                )}
    end),
    Worker =
        receive
            {inflight_reservation, Pid} -> Pid
        after 1000 -> error(reservation_not_started)
        end,
    WorkerMonitor = erlang:monitor(process, Worker),
    try
        ?assertEqual({group_leader, whereis(init)}, process_info(Worker, group_leader)),
        receive
            {inflight_result, {error, _}} -> ok
        after 750 -> error(reservation_deadline_not_enforced)
        end,
        exit(First, kill),
        receive
            {'DOWN', FirstMonitor, process, First, killed} -> ok
        after 1000 -> error(first_owner_did_not_stop)
        end,
        opendsc_config_test_support:with_fixture("/tmp", fun(#{config_state_dir := Directory}) ->
            ?assertEqual(
                {error, #{reason => audit_owner_active}},
                opendsc_config_store:provision_audit_sequence(Directory, code:lib_dir(opendsc))
            )
        end),
        {Starter, StarterMonitor} = spawn_monitor(fun() ->
            process_flag(trap_exit, true),
            Result = opendsc_audit:start_link_test(Write, fun(_) -> {ok, []} end, SequenceStore),
            Parent ! {inflight_restart, Result},
            case Result of
                {ok, Started} -> gen_server:stop(Started);
                _ -> ok
            end
        end),
        receive
            {inflight_restart, Result} -> ?assertEqual({error, audit_recovery_failed}, Result)
        after 1000 -> error(inflight_restart_did_not_fail)
        end,
        receive
            {'DOWN', StarterMonitor, process, Starter, normal} -> ok
        after 1000 -> error(inflight_starter_did_not_stop)
        end,
        Worker ! release_inflight,
        receive
            {'DOWN', WorkerMonitor, process, Worker, normal} -> ok
        after 1000 -> error(inflight_worker_did_not_finish)
        end,
        {ok, Second} = opendsc_audit:start_link_test(Write, fun(_) -> {ok, []} end, SequenceStore),
        try
            ?assertMatch(
                {audited, ok, _},
                opendsc_audit:execute_test(Second, context(), fun() -> {ok, success, 2} end, 1000)
            ),
            receive
                {inflight_write, <<"audit.intent">>, #{sequence := 2}} -> ok
            after 1000 -> error(reserved_sequence_reused)
            end,
            receive
                {inflight_write, <<"audit.outcome">>, _} -> ok
            after 1000 -> error(inflight_outcome_missing)
            end,
            receive
                unexpected_inflight_effect -> error(effect_after_timeout)
            after 0 -> ok
            end
        after
            gen_server:stop(Second)
        end
    after
        Worker ! release_inflight,
        exit(First, kill),
        exit(Caller, kill),
        erlang:demonitor(FirstMonitor, [flush]),
        erlang:demonitor(CallerMonitor, [flush]),
        erlang:demonitor(WorkerMonitor, [flush])
    end.

sequence_guard_survives_application_stop_test_() ->
    {timeout, 70, fun() ->
        opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
            Result = opendsc_config_node:run_case(?MODULE, sequence_guard_stop, Fixture),
            ?assertMatch(#{exit_status := 0}, Result)
        end)
    end}.

child_case(sequence_guard_stop, _Fixture) ->
    Parent = self(),
    Counter = atomics:new(1, []),
    App = opendsc_sequence_guard_fixture,
    ok = application:load(
        {application, App, [
            {description, "Isolated audit sequence guard test"},
            {vsn, "1"},
            {modules, [?MODULE, opendsc_audit]},
            {registered, [opendsc_sequence_fixture_owner]},
            {applications, [kernel, stdlib]},
            {mod, {?MODULE, {Parent, Counter}}}
        ]}
    ),
    ok = application:start(App),
    Owner = whereis(opendsc_sequence_fixture_owner),
    {Caller, Monitor} = spawn_monitor(fun() ->
        Parent !
            {fixture_result,
                opendsc_audit:execute_test(
                    Owner, context(), fun() -> Parent ! unexpected_fixture_effect end, 1000
                )}
    end),
    Worker =
        receive
            {fixture_reservation, Pid} -> Pid
        after 1000 -> error(fixture_reservation_not_started)
        end,
    WorkerMonitor = erlang:monitor(process, Worker),
    try
        ok = application:stop(App),
        ?assert(is_process_alive(Worker)),
        ?assertEqual(Worker, whereis(opendsc_audit_sequence_guard)),
        receive
            {fixture_result, Result} -> ?assertMatch({error, _}, Result);
            {'DOWN', Monitor, process, Caller, Reason} -> error({fixture_caller_failed, Reason})
        after 1000 -> error(fixture_result_not_uncertain)
        end,
        receive
            {'DOWN', Monitor, process, Caller, normal} -> ok
        after 1000 -> error(fixture_caller_did_not_finish)
        end,
        Worker ! release_fixture_reservation,
        receive
            {'DOWN', WorkerMonitor, process, Worker, normal} -> ok
        after 1000 -> error(fixture_worker_did_not_finish)
        end,
        ?assertEqual(1, atomics:get(Counter, 1)),
        receive
            unexpected_fixture_effect -> error(fixture_effect_after_stop);
            unexpected_fixture_write -> error(fixture_write_after_stop)
        after 0 -> ok
        end,
        ok
    after
        Worker ! release_fixture_reservation,
        exit(Caller, kill),
        erlang:demonitor(Monitor, [flush]),
        erlang:demonitor(WorkerMonitor, [flush])
    end.

start(_Type, {Parent, Counter}) ->
    Sequence = #{
        open => fun(0, _) -> {ok, 0, Counter} end,
        reserve => fun(Ref, 1, _) ->
            Parent ! {fixture_reservation, self()},
            receive
                release_fixture_reservation -> ok
            end,
            ok = atomics:compare_exchange(Ref, 1, 0, 1),
            {ok, Ref}
        end
    },
    {ok, Owner} = opendsc_audit:start_link_test(
        fun(_, _, _) ->
            Parent ! unexpected_fixture_write,
            ok
        end,
        fun(_) -> {ok, []} end,
        Sequence
    ),
    true = register(opendsc_sequence_fixture_owner, Owner),
    {ok, Owner}.

stop(_State) ->
    ok.

failed_outcome_sequence_is_not_reused_after_restart_test() ->
    Parent = self(),
    SequenceStore = sequence_store(atomics:new(1, [])),
    Write = fun(Name, Fields, _) ->
        Parent ! {restart_sequence_write, Name, Fields},
        case Name of
            <<"audit.outcome">> -> {error, audit_failure};
            _ -> ok
        end
    end,
    {ok, First} = opendsc_audit:start_link_test(Write, fun(_) -> {ok, []} end, SequenceStore),
    try
        ?assertMatch(
            {error, #{reason := uncertain}},
            opendsc_audit:execute_test(First, context(), fun() -> {changed, success, 2} end, 1000)
        )
    after
        gen_server:stop(First)
    end,
    Intent =
        receive
            {restart_sequence_write, <<"audit.intent">>, Record} -> Record
        after 1000 -> error(missing_intent)
        end,
    FailedSequence =
        receive
            {restart_sequence_write, <<"audit.outcome">>, #{sequence := Sequence}} -> Sequence
        after 1000 -> error(missing_failed_outcome)
        end,
    {Caller, Ref} = spawn_monitor(fun() ->
        process_flag(trap_exit, true),
        Result = opendsc_audit:start_link_test(
            fun(Name, Fields, _) ->
                Parent ! {restart_recovery_write, Name, Fields},
                ok
            end,
            fun(_) -> {ok, [{<<"audit.intent">>, Intent}]} end,
            SequenceStore
        ),
        Parent ! {self(), Result},
        case Result of
            {ok, Owner} -> gen_server:stop(Owner);
            _ -> ok
        end
    end),
    receive
        {Caller, {error, audit_recovery_failed}} ->
            ok;
        {Caller, {ok, _}} ->
            receive
                {restart_recovery_write, <<"audit.reconciled">>, #{sequence := Recovered}} ->
                    ?assert(Recovered > FailedSequence)
            after 1000 -> error(missing_reconciliation)
            end
    after 1000 -> error(recovery_did_not_finish)
    end,
    receive
        {'DOWN', Ref, process, Caller, normal} -> ok
    after 1000 -> error(recovery_caller_did_not_finish)
    end.

failed_first_intent_sequence_is_not_reused_after_restart_test() ->
    Parent = self(),
    SequenceStore = sequence_store(atomics:new(1, [])),
    {ok, First} = opendsc_audit:start_link_test(
        fun(Name, Fields, _) ->
            Parent ! {failed_first_write, Name, Fields},
            {error, audit_failure}
        end,
        fun(_) -> {ok, []} end,
        SequenceStore
    ),
    try
        ?assertMatch(
            {error, #{reason := audit_failure}},
            opendsc_audit:execute_test(
                First, context(), fun() -> error(unexpected_effect) end, 1000
            )
        )
    after
        gen_server:stop(First)
    end,
    FailedSequence =
        receive
            {failed_first_write, <<"audit.intent">>, #{sequence := Sequence}} -> Sequence
        after 1000 -> error(missing_failed_intent)
        end,
    {Caller, Ref} = spawn_monitor(fun() ->
        process_flag(trap_exit, true),
        Result = opendsc_audit:start_link_test(
            fun(Name, Fields, _) ->
                Parent ! {fresh_recovery_write, Name, Fields},
                ok
            end,
            fun(_) -> {ok, []} end,
            SequenceStore
        ),
        case Result of
            {ok, Owner} ->
                Reply = opendsc_audit:execute_test(
                    Owner, context(), fun() -> {ok, success, 1} end, 1000
                ),
                gen_server:stop(Owner),
                Parent ! {self(), Reply};
            _ ->
                Parent ! {self(), Result}
        end
    end),
    receive
        {Caller, {error, audit_recovery_failed}} ->
            ok;
        {Caller, {audited, ok, _}} ->
            receive
                {fresh_recovery_write, <<"audit.intent">>, #{sequence := Recovered}} ->
                    ?assert(Recovered > FailedSequence)
            after 1000 -> error(missing_recovered_intent)
            end
    after 1000 -> error(recovery_did_not_finish)
    end,
    receive
        {'DOWN', Ref, process, Caller, normal} -> ok
    after 1000 -> error(recovery_caller_did_not_finish)
    end.

file_sequence_reservations_survive_owner_restarts_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(#{config_state_dir := Directory}) ->
        Parent = self(),
        Release = code:lib_dir(opendsc),
        ok = opendsc_config_store:provision_audit_sequence(Directory, Release),
        SequenceStore = #{
            open => fun(High, _) ->
                opendsc_config_store:open_audit_sequence(Directory, Release, High)
            end,
            reserve => fun(Store, Sequence, _) ->
                opendsc_config_store:reserve_audit_sequence(Store, Sequence)
            end
        },
        {ok, First} = opendsc_audit:start_link_test(
            fun(_, Fields, _) ->
                Parent ! {failed_file_intent, Fields},
                {error, audit_failure}
            end,
            fun(_) -> {ok, []} end,
            SequenceStore
        ),
        try
            ?assertMatch(
                {error, #{reason := audit_failure}},
                opendsc_audit:execute_test(
                    First, context(), fun() -> error(unexpected_effect) end, 1000
                )
            )
        after
            gen_server:stop(First)
        end,
        FailedIntent =
            receive
                {failed_file_intent, #{sequence := S1}} -> S1
            after 1000 -> error(missing_failed_file_intent)
            end,
        {ok, Second} = opendsc_audit:start_link_test(
            fun(Name, Fields, _) ->
                Parent ! {file_write, Name, Fields},
                case Name of
                    <<"audit.outcome">> -> {error, audit_failure};
                    _ -> ok
                end
            end,
            fun(_) -> {ok, []} end,
            SequenceStore
        ),
        try
            ?assertMatch(
                {error, #{reason := uncertain}},
                opendsc_audit:execute_test(
                    Second, context(), fun() -> {changed, success, 2} end, 1000
                )
            )
        after
            gen_server:stop(Second)
        end,
        Intent =
            receive
                {file_write, <<"audit.intent">>, #{sequence := S2} = Record} ->
                    ?assert(S2 > FailedIntent),
                    Record
            after 1000 -> error(missing_file_intent)
            end,
        FailedOutcome =
            receive
                {file_write, <<"audit.outcome">>, #{sequence := S3}} -> S3
            after 1000 -> error(missing_file_outcome)
            end,
        {ok, Third} = opendsc_audit:start_link_test(
            fun(Name, Fields, _) ->
                Parent ! {file_recovery, Name, Fields},
                ok
            end,
            fun(_) -> {ok, [{<<"audit.intent">>, Intent}]} end,
            SequenceStore
        ),
        try
            receive
                {file_recovery, <<"audit.reconciled">>, #{sequence := S4}} ->
                    ?assert(S4 > FailedOutcome)
            after 1000 -> error(missing_file_reconciliation)
            end
        after
            gen_server:stop(Third)
        end
    end).

owner_death_during_file_reservation_test() ->
    lists:foreach(
        fun({Point, Expected}) -> restart_after_interrupted_file_reservation(Point, Expected) end,
        [{{audit_sequence, rename}, 2}, {{audit_sequence, directory_sync}, 2}]
    ).

restart_after_interrupted_file_reservation(Point, Expected) ->
    opendsc_config_test_support:with_fixture("/tmp", fun(#{config_state_dir := Directory}) ->
        Parent = self(),
        Release = code:lib_dir(opendsc),
        ok = opendsc_config_store:provision_audit_sequence(Directory, Release),
        SequenceStore = #{
            open => fun(High, _) ->
                opendsc_config_store:open_audit_sequence(Directory, Release, High)
            end,
            reserve => fun(Store, Sequence, _) ->
                opendsc_config_store:reserve_audit_sequence(Store, Sequence)
            end
        },
        Writer = fun(Name, Fields, _) ->
            Parent ! {owner_death_write, Name, Fields},
            ok
        end,
        Once = atomics:new(1, []),
        Hook = fun
            (HookPoint, 1) when HookPoint =:= Point ->
                case atomics:compare_exchange(Once, 1, 0, 1) of
                    ok ->
                        Parent ! {reservation_blocked, self()},
                        receive
                            resume_reservation -> continue
                        end;
                    _ ->
                        continue
                end;
            (_, _) ->
                continue
        end,
        opendsc_config_store:with_io_test_hook(Hook, fun() ->
            {ok, First} = opendsc_audit:start_link_test(
                Writer, fun(_) -> {ok, []} end, SequenceStore
            ),
            unlink(First),
            Monitor = erlang:monitor(process, First),
            {Caller, CallerMonitor} = spawn_monitor(fun() ->
                Result = opendsc_audit:execute_test(
                    First, context(), fun() -> Parent ! unexpected_old_effect end, 1000
                ),
                Parent ! {old_owner_result, Result}
            end),
            Worker =
                receive
                    {reservation_blocked, Pid} -> Pid
                after 1000 -> error(reservation_not_blocked)
                end,
            WorkerMonitor = erlang:monitor(process, Worker),
            try
                ?assertNotEqual(First, Worker),
                exit(First, kill),
                receive
                    {'DOWN', Monitor, process, First, killed} -> ok
                after 1000 -> error(old_owner_did_not_stop)
                end,
                receive
                    {old_owner_result, {error, #{reason := uncertain}}} -> ok
                after 1000 -> error(old_owner_call_not_uncertain)
                end,
                receive
                    {'DOWN', CallerMonitor, process, Caller, normal} -> ok
                after 1000 -> error(old_owner_caller_did_not_stop)
                end,
                Worker ! resume_reservation,
                receive
                    {'DOWN', WorkerMonitor, process, Worker, normal} -> ok
                after 1000 -> error(reservation_worker_did_not_stop)
                end,
                {ok, Second} = opendsc_audit:start_link_test(
                    Writer, fun(_) -> {ok, []} end, SequenceStore
                ),
                try
                    ?assertMatch(
                        {audited, ok, _},
                        opendsc_audit:execute_test(
                            Second, context(), fun() -> {ok, success, 2} end, 1000
                        )
                    ),
                    receive
                        {owner_death_write, <<"audit.intent">>, #{sequence := Expected}} -> ok
                    after 1000 -> error(unexpected_restart_sequence)
                    end,
                    receive
                        {owner_death_write, <<"audit.outcome">>, _} -> ok
                    after 1000 -> error(missing_restart_outcome)
                    end,
                    receive
                        unexpected_old_effect -> error(old_effect_ran);
                        {owner_death_write, _, _} -> error(unexpected_old_write)
                    after 0 -> ok
                    end
                after
                    gen_server:stop(Second)
                end
            after
                Worker ! resume_reservation,
                exit(First, kill),
                exit(Caller, kill),
                erlang:demonitor(Monitor, [flush]),
                erlang:demonitor(CallerMonitor, [flush]),
                erlang:demonitor(WorkerMonitor, [flush])
            end
        end)
    end).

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
    Fields = (recovered_fields())#{
        target => <<"configuration">>, source => <<"local">>, sequence => 1
    },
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

recovery_rejects_unattributable_legacy_intent_without_fabrication_test() ->
    Parent = self(),
    {Caller, Ref} = spawn_monitor(fun() ->
        process_flag(trap_exit, true),
        Result = opendsc_audit:start_link_test(
            fun(_, _, _) ->
                Parent ! unexpected_write,
                ok
            end,
            fun(_) -> {ok, [{<<"audit.intent">>, recovered_fields()}]} end
        ),
        Parent ! {self(), Result},
        case Result of
            {ok, Owner} -> gen_server:stop(Owner);
            _ -> ok
        end
    end),
    receive
        {Caller, Result} -> ?assertEqual({error, audit_recovery_failed}, Result)
    after 1000 -> error(recovery_did_not_finish)
    end,
    receive
        {'DOWN', Ref, process, Caller, normal} -> ok
    after 1000 -> error(recovery_caller_did_not_finish)
    end,
    receive
        unexpected_write -> error(fabricated_legacy_context)
    after 0 -> ok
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
                    fun(_) ->
                        Fields = (recovered_fields())#{
                            target => <<"configuration">>, source => <<"local">>, sequence => 1
                        },
                        {ok, [{<<"audit.intent">>, Fields}]}
                    end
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
    (maps:without([target, source], context()))#{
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

sequence_store(Counter) ->
    #{
        open => fun(JournalHigh, _) ->
            High = atomics:get(Counter, 1),
            case High >= JournalHigh of
                true -> {ok, High, Counter};
                false -> {error, audit_failure}
            end
        end,
        reserve => fun(Ref, Sequence, _) ->
            case atomics:compare_exchange(Ref, 1, Sequence - 1, Sequence) of
                ok -> {ok, Ref};
                _ -> {error, audit_failure}
            end
        end
    }.

with_owner(Write, Test) ->
    {ok, Pid} = opendsc_audit:start_link_test(Write),
    try
        Test(Pid)
    after
        gen_server:stop(Pid)
    end.

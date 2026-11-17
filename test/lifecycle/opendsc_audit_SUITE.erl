-module(opendsc_audit_SUITE).
-export([all/0, dormant_supervision/1, owner_restart_recovers_without_replay/1]).

all() ->
    [dormant_supervision, owner_restart_recovers_without_replay].

dormant_supervision(_) ->
    {ok, Sup} = opendsc_audit_sup:start_link_test(),
    try
        [] = supervisor:which_children(Sup)
    after
        stop(Sup)
    end.

owner_restart_recovers_without_replay(_) ->
    Store = ets:new(audit_lifecycle_journal, [ordered_set, public]),
    Count = atomics:new(1, []),
    Write = fun(Name, Fields, _) ->
        ets:insert(Store, {erlang:unique_integer([monotonic]), {Name, Fields}}),
        ok
    end,
    Recover = fun(_) -> {ok, [Record || {_, Record} <- ets:tab2list(Store)]} end,
    {ok, Sup} = opendsc_audit_sup:start_link_test(),
    try
        {ok, First} = opendsc_audit_sup:activate_test(Sup, Write, Recover),
        Context = #{
            actor_id => <<"lifecycle-administrator">>,
            actor_role => administrator,
            operation => <<"addPeer">>,
            version => 1
        },
        {error, #{reason := uncertain, operation_id := Id}} = opendsc_audit:execute_test(
            First,
            Context,
            fun() ->
                atomics:add(Count, 1, 1),
                {changed, uncertain, 2}
            end,
            1000
        ),
        Ref = monitor(process, First),
        exit(First, kill),
        receive
            {'DOWN', Ref, process, First, killed} -> ok
        after 1000 -> ct:fail(owner_did_not_stop)
        end,
        Second = await_restarted(Sup, First, erlang:monotonic_time(millisecond) + 1000),
        [#{operation_id := Id, result := uncertain}] = opendsc_audit:pending_test(Second),
        1 = atomics:get(Count, 1),
        2 = ets:info(Store, size)
    after
        stop(Sup),
        ets:delete(Store)
    end.

await_restarted(Sup, First, Deadline) ->
    case supervisor:which_children(Sup) of
        [{audit, Pid, worker, [opendsc_audit]}] when is_pid(Pid), Pid =/= First ->
            Pid;
        _ ->
            case Deadline > erlang:monotonic_time(millisecond) of
                true ->
                    receive
                    after 10 -> ok
                    end,
                    await_restarted(Sup, First, Deadline);
                false ->
                    ct:fail(owner_did_not_restart)
            end
    end.

stop(Sup) ->
    unlink(Sup),
    Ref = monitor(process, Sup),
    exit(Sup, shutdown),
    receive
        {'DOWN', Ref, process, Sup, shutdown} -> ok
    after 1000 -> ct:fail(supervisor_did_not_stop)
    end.

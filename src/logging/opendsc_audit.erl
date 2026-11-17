-module(opendsc_audit).
-moduledoc """
Serialized audit admission, effect execution and outcome ownership.

The trusted startup adapter supplies a synchronized writer and recovery reader.
Neither callback can come from a management request. The writer returns `ok`
only after exact persistent receipt and namespace synchronization; recovery
returns chronologically ordered retained `{EventName, FlatFields}` records only
after a synchronization barrier. New unresolved intents receive a synchronized
reconciliation record before admission; existing uncertain records remain
pending without repeated writes. Each subsequent admitted request also
reconciles unsynchronized pending outcomes before publishing its new intent.
Reconciliation shares that request's deadline and failure prevents its effect.
This module does not substitute an asynchronous logger acknowledgement.

Effects return `{OriginalResult, AuditResult, ApplicableVersion}`; the adapter,
not the audit owner, interprets provider-specific results. Audit results are
`success`, `failed`, `denied` or `uncertain`. No provider result is stored or
logged. An `audited` reply means the outcome was synchronized, not that an
error-valued provider result succeeded.

Effects and transport callbacks have one absolute deadline. Killing a timed-out
Erlang worker does not cancel an already submitted F10 operation. An uncertain
effect or outcome remains pending and is never automatically replayed.
Recovery does not infer completion from configuration version numbers.
Callback exceptions cross the worker boundary only as an explicit bounded
failure; their reasons and stacks never enter Erlang runtime crash reports.

## Configuration

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
| --- | --- | --- | --- | --- | --- | --- |
| audit_timeout_ms | bootstrap | Integer (ms) | 5000 | 100 through 300000 | cold | startup failure |

Production startup reads validated `audit_timeout_ms` from F10's runtime
bootstrap once. It defaults to 5000 and must be an integer in 100..300000.
Only that immutable owner-local bootstrap budget is published, paired with the
owner PID; pending or network-driven state never enters persistent_term.
Failed/restarting owners cannot expose a stale budget. No management setting
can increase it. Release changes require core restart. `start_link/1` requires trusted `write/3`
and `recover/1` callbacks. Recovery and pending state are limited to 10000
records/operations; exceeding a limit fails explicitly instead of truncating.
Startup recovery uses the core budget. Callers supply a 100-300000 ms
transaction budget capped by the core budget, including queue time. Production supervision and native transport wiring must
be installed before exposing management resources.
Introduced in 0.1.0. F15 addition.
""".
-behaviour(gen_server).
-export([
    start_link/0,
    start_link/1,
    execute/3,
    timeout/0,
    history/1,
    init/1,
    handle_call/3,
    handle_cast/2,
    handle_info/2,
    format_status/1
]).
-ifdef(TEST).
-export([start_link_test/1, start_link_test/2, execute_test/4, pending_test/1]).
-endif.

-define(MAX_PENDING, 10000).
-define(CONTEXT, [actor_id, actor_role, operation, version]).
-define(BUDGET_KEY, {?MODULE, bootstrap_budget}).

-doc "Return the recovered owner's immutable core bootstrap budget, never a request override or stale/recovering-owner value. Introduced in 0.1.0. F15 addition.".
-spec timeout() -> {ok, 100..300000} | {error, audit_failure}.
timeout() ->
    case {whereis(?MODULE), persistent_term:get(?BUDGET_KEY, undefined)} of
        {Pid, {Pid, Budget}} when is_pid(Pid) -> {ok, Budget};
        _ -> {error, audit_failure}
    end.

-doc "Start the registered owner with the fixed native synchronized writer and recovery adapter. Intended for core supervision; startup fails if native recovery cannot be confirmed. Introduced in 0.1.0.".
-spec start_link() -> gen_server:start_ret().
start_link() ->
    case opendsc_config:runtime_config() of
        {ok, #{audit_timeout_ms := Budget}, _, _} ->
            start_link(#{
                write => fun opendsc_audit_handler:write/3,
                recover => fun opendsc_audit_handler:recover/1,
                audit_timeout_ms => Budget
            });
        _ ->
            {error, audit_failure}
    end.

-doc "Start the registered owner with trusted synchronized write/recovery callbacks and optional audit_timeout_ms (default 5000). This adapter constructor is for trusted in-process integrations; production supervision uses start_link/0 and F10 bootstrap. Invalid settings or failed recovery prevent startup. Introduced in 0.1.0.".
-spec start_link(map()) -> gen_server:start_ret().
start_link(Adapter) ->
    gen_server:start_link({local, ?MODULE}, ?MODULE, Adapter, []).

-doc "Run a trusted provider effect only after durable admission; return its original result only after a synchronized definite outcome. Timeouts never imply cancellation. Introduced in 0.1.0.".
-spec execute(term(), term(), term()) ->
    {audited, term(), binary()} | {error, map()}.
execute(Context, Effect, Timeout) ->
    case whereis(?MODULE) of
        undefined ->
            {error, #{reason => audit_failure}};
        Pid ->
            case
                {timeout(), is_integer(Timeout) andalso Timeout >= 100 andalso Timeout =< 300000}
            of
                {{ok, Budget}, true} -> call(Pid, Context, Effect, min(Timeout, Budget));
                {{error, _}, _} -> {error, #{reason => audit_failure}};
                _ -> {error, #{reason => invalid_request}}
            end
    end.

-doc """
Read a bounded audit page only while a recovered owner is registered.

Options are `limit` (1-100, default 50), optional opaque `cursor`, and `timeout`
(100-300000 ms, default 5000). Trusted local callers need no bearer credential;
the management boundary owns administrator authorization and auditing of this
privileged read. The query does not call the serialized owner recursively, so
it can safely run inside an already admitted audit effect. No completion is
inferred from a configuration version. Introduced in 0.1.0.
""".
-spec history(term()) -> {ok, map()} | {error, atom()}.
history(Options) when is_map(Options), map_size(Options) =< 3 ->
    Timeout = maps:get(timeout, Options, 5000),
    Page = opendsc_audit_reader:validate_options(maps:remove(timeout, Options)),
    case {is_integer(Timeout) andalso Timeout >= 100 andalso Timeout =< 300000, Page} of
        {true, {ok, Valid}} ->
            case whereis(?MODULE) of
                undefined ->
                    {error, audit_failure};
                _ ->
                    case timeout() of
                        {ok, Budget} ->
                            opendsc_audit_handler:history(
                                Valid, erlang:monotonic_time(millisecond) + min(Timeout, Budget)
                            );
                        {error, _} ->
                            {error, audit_failure}
                    end
            end;
        _ ->
            {error, invalid_request}
    end;
history(_) ->
    {error, invalid_request}.

-ifdef(TEST).
-doc "Start an isolated owner with a test writer and empty recovery stream. Introduced in 0.1.0.".
start_link_test(Write) ->
    start_link_test(Write, fun(_) -> {ok, []} end).
-doc "Start an isolated owner with explicit test durability and recovery callbacks. Introduced in 0.1.0.".
start_link_test(Write, Recover) ->
    gen_server:start_link(?MODULE, #{write => Write, recover => Recover}, []).
-doc "Exercise an isolated owner without changing production registration. Introduced in 0.1.0.".
execute_test(Pid, Context, Effect, Timeout) ->
    call(Pid, Context, Effect, Timeout).
-doc "Inspect only bounded pending metadata in an isolated test owner. Introduced in 0.1.0.".
pending_test(Pid) ->
    gen_server:call(Pid, pending).
-endif.

call(Server, Context, Effect, Timeout) when
    is_map(Context),
    is_function(Effect, 0),
    is_integer(Timeout),
    Timeout >= 100,
    Timeout =< 300000
->
    call_with_budget(Server, Context, Effect, Timeout);
call(_, _, _, _) ->
    {error, #{reason => invalid_request}}.

call_with_budget(Server, Context, Effect, Budget) ->
    Deadline = erlang:monotonic_time(millisecond) + Budget,
    Id = new_id(),
    SafeContext = maps:with(?CONTEXT, Context),
    try gen_server:call(Server, {execute, SafeContext, Effect, Deadline, Id}, Budget + 100) of
        Result -> Result
    catch
        exit:{_, {gen_server, call, _}} ->
            {error, #{reason => uncertain, operation_id => Id}}
    end.

-doc "Recover pending operations before admitting calls; no effects are replayed. Introduced in 0.1.0.".
init(#{write := Write, recover := Recover} = Adapter) when
    is_function(Write, 3), is_function(Recover, 1), map_size(Adapter) =< 3
->
    process_flag(trap_exit, true),
    Budget = maps:get(audit_timeout_ms, Adapter, 5000),
    case
        {
            maps:without([write, recover, audit_timeout_ms], Adapter),
            is_integer(Budget) andalso Budget >= 100 andalso Budget =< 300000
        }
    of
        {Empty, true} when map_size(Empty) =:= 0 -> recover_owner(Write, Recover, Budget);
        {Empty, false} when map_size(Empty) =:= 0 -> {stop, invalid_audit_timeout};
        _ -> {stop, invalid_audit_adapter}
    end;
init(_) ->
    {stop, invalid_audit_adapter}.

recover_owner(Write, Recover, Budget) ->
    Deadline = erlang:monotonic_time(millisecond) + Budget,
    case run(fun() -> Recover(Deadline) end, Deadline) of
        {ok, {ok, Records}} when is_list(Records), length(Records) =< ?MAX_PENDING ->
            case replay(Records, #{}) of
                {ok, Pending} ->
                    case reconcile(maps:to_list(Pending), Write, Deadline, Pending) of
                        {ok, Reconciled} ->
                            case whereis(?MODULE) of
                                Pid when Pid =:= self() ->
                                    persistent_term:put(?BUDGET_KEY, {Pid, Budget});
                                _ ->
                                    ok
                            end,
                            {ok, #{write => Write, pending => Reconciled}};
                        {error, _, _} ->
                            {stop, audit_recovery_failed}
                    end;
                error ->
                    {stop, audit_recovery_failed}
            end;
        _ ->
            {stop, audit_recovery_failed}
    end.

-doc "Serialize admission/effect/outcome transitions under the caller's unchanged deadline. Introduced in 0.1.0.".
handle_call({execute, Context, Effect, Deadline, Id}, _, State) when
    is_map(Context), is_function(Effect, 0), is_integer(Deadline)
->
    case remaining(Deadline) of
        Wait when Wait > 0, Wait =< 300000 -> admit(Context, Effect, Deadline, Id, State);
        _ -> {reply, {error, #{reason => audit_timeout}}, State}
    end;
handle_call(pending, _, State) ->
    {reply, maps:values(maps:get(pending, State)), State};
handle_call(_, _, State) ->
    {reply, {error, #{reason => invalid_request}}, State}.

-doc "Ignore unsolicited casts without treating them as audit admission. Introduced in 0.1.0.".
handle_cast(_, State) -> {noreply, State}.
-doc "Discard completed worker exit notifications without reflecting their payloads. Introduced in 0.1.0.".
handle_info(_, State) -> {noreply, State}.
-doc "Hide transport closures and pending actor metadata from process-status reports. Introduced in 0.1.0.".
format_status(#{state := State} = Status) ->
    SafeMetadata = maps:with([status, parent, module], Status),
    SafeMetadata#{
        state => #{pending_count => map_size(maps:get(pending, State))},
        message => redacted,
        reason => redacted,
        log => []
    }.

admit(Context, Effect, Deadline, Id, #{write := Write, pending := Pending} = State) ->
    Fields = (maps:with(?CONTEXT, Context))#{
        operation_id => Id, event_id => new_id(), result => pending
    },
    case opendsc_audit_codec:encode(<<"audit.intent">>, Fields, 0) of
        {ok, _, _} when map_size(Pending) < ?MAX_PENDING ->
            case reconcile(maps:to_list(Pending), Write, Deadline, Pending) of
                {ok, Reconciled} ->
                    publish_intent(Fields, Effect, Deadline, State#{pending => Reconciled});
                {error, Reason, Reconciled} ->
                    {reply, {error, #{reason => Reason}}, State#{pending => Reconciled}}
            end;
        {ok, _, _} ->
            {reply, {error, #{reason => audit_capacity}}, State};
        {error, _} ->
            {reply, {error, #{reason => invalid_request}}, State}
    end.

publish_intent(
    #{operation_id := Id} = Fields,
    Effect,
    Deadline,
    #{write := Write, pending := Pending} = State
) ->
    PendingState = State#{pending => Pending#{Id => Fields}},
    case run(fun() -> Write(<<"audit.intent">>, Fields, Deadline) end, Deadline) of
        {ok, ok} ->
            perform(Fields, Effect, Deadline, PendingState);
        {error, audit_timeout} ->
            {reply, {error, #{reason => audit_timeout, operation_id => Id}}, PendingState};
        {ok, {error, audit_timeout}} ->
            {reply, {error, #{reason => audit_timeout, operation_id => Id}}, PendingState};
        _ ->
            {reply, {error, #{reason => audit_failure, operation_id => Id}}, PendingState}
    end.

perform(Fields, Effect, Deadline, State) ->
    case run(Effect, Deadline) of
        {ok, {Original, Result, Version}} when
            Result =:= success; Result =:= failed; Result =:= denied; Result =:= uncertain
        ->
            Outcome = Fields#{event_id => new_id(), result => Result, version => Version},
            case opendsc_audit_codec:encode(<<"audit.outcome">>, Outcome, 0) of
                {ok, _, _} -> complete(Original, Outcome, Deadline, State);
                {error, _} -> unresolved(Fields, State)
            end;
        _ ->
            unresolved(Fields, State)
    end.

complete(
    Original,
    #{operation_id := Id, result := Result} = Outcome,
    Deadline,
    #{write := Write, pending := Pending} = State
) ->
    case run(fun() -> Write(<<"audit.outcome">>, Outcome, Deadline) end, Deadline) of
        {ok, ok} when Result =/= uncertain ->
            {reply, {audited, Original, Id}, State#{pending => maps:remove(Id, Pending)}};
        {ok, ok} ->
            unresolved(Outcome, State#{pending => Pending#{Id => Outcome}});
        _ ->
            unresolved(Outcome, State)
    end.

unresolved(#{operation_id := Id}, State) ->
    {reply, {error, #{reason => uncertain, operation_id => Id}}, State}.

replay([], Pending) ->
    {ok, Pending};
replay([{Name, #{operation_id := Id, result := Result} = Fields} | Rest], Pending) ->
    case opendsc_audit_codec:encode(Name, Fields, 0) of
        {ok, _, _} ->
            Prior = maps:get(Id, Pending, undefined),
            Safe = maps:with(?CONTEXT ++ [operation_id, event_id, result], Fields),
            case same_operation(Prior, Safe) of
                true ->
                    Next =
                        case {Name, Result} of
                            {<<"audit.intent">>, _} -> Pending#{Id => Safe};
                            {_, uncertain} -> Pending#{Id => Safe};
                            {_, pending} -> Pending#{Id => Safe};
                            _ -> maps:remove(Id, Pending)
                        end,
                    replay(Rest, Next);
                false ->
                    error
            end;
        {error, _} ->
            error
    end;
replay(_, _) ->
    error.

same_operation(undefined, _) ->
    true;
same_operation(Prior, Current) ->
    Keys = [actor_id, actor_role, operation, operation_id],
    maps:with(Keys, Prior) =:= maps:with(Keys, Current).

reconcile([], _, _, Pending) ->
    {ok, Pending};
reconcile([{_, #{result := uncertain}} | Rest], Write, Deadline, Pending) ->
    reconcile(Rest, Write, Deadline, Pending);
reconcile([{Id, Fields} | Rest], Write, Deadline, Pending) ->
    Unresolved = Fields#{event_id => new_id(), result => uncertain, reason => unresolved},
    case run(fun() -> Write(<<"audit.reconciled">>, Unresolved, Deadline) end, Deadline) of
        {ok, ok} -> reconcile(Rest, Write, Deadline, Pending#{Id => Unresolved});
        {error, audit_timeout} -> {error, audit_timeout, Pending};
        {ok, {error, audit_timeout}} -> {error, audit_timeout, Pending};
        _ -> {error, audit_failure, Pending}
    end.

run(Fun, Deadline) ->
    case remaining(Deadline) of
        Wait when Wait > 0 ->
            Alias = erlang:alias([reply]),
            {Pid, Ref} = spawn_opt(fun() -> Alias ! {Alias, invoke(Fun)} end, [link, monitor]),
            try
                receive
                    {Alias, {ok, Value}} ->
                        case remaining(Deadline) > 0 of
                            true -> {ok, Value};
                            false -> {error, audit_timeout}
                        end;
                    {Alias, {error, audit_worker_failed}} ->
                        {error, audit_worker_failed};
                    {'DOWN', Ref, process, Pid, _} ->
                        {error, audit_worker_failed}
                after Wait ->
                    {error, audit_timeout}
                end
            after
                erlang:unalias(Alias),
                unlink(Pid),
                exit(Pid, kill),
                erlang:demonitor(Ref, [flush])
            end;
        _ ->
            {error, audit_timeout}
    end.

invoke(Fun) ->
    try
        {ok, Fun()}
    catch
        error:_ -> {error, audit_worker_failed};
        exit:_ -> {error, audit_worker_failed};
        throw:_ -> {error, audit_worker_failed}
    end.

remaining(Deadline) ->
    Deadline - erlang:monotonic_time(millisecond).

new_id() ->
    binary:encode_hex(crypto:strong_rand_bytes(16), lowercase).

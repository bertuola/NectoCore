-module(necto_audit).
-moduledoc """
Serialized audit admission, effect execution and outcome ownership.

The trusted startup adapter supplies a synchronized writer, recovery reader
and durable sequence reservation.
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
| config_state_dir | bootstrap | Absolute filesystem path | required | Private absolute directory outside release artifacts; no NUL | cold | startup failure |

Production startup reads validated `audit_timeout_ms` from F10's runtime
bootstrap once. It defaults to 5000 and must be an integer in 100..300000.
Only that immutable owner-local bootstrap budget is published, paired with the
owner PID; pending or network-driven state never enters persistent_term.
Failed/restarting owners cannot expose a stale budget. No management setting
can increase it. Release changes require core restart. `start_link/1` requires trusted `write/3`,
`recover/1`, and sequence `open/2` and `reserve/3` callbacks. The sequence
open callback may read and synchronize existing state but must not publish
reservations or other new state. A timed-out sequence callback continues under
an exclusive node-local guard until it returns, including after owner death;
recovery and admission fail closed while that guard is held. The guard follows
the configuration enforcer's independent group-leader lifetime and may remain
blocked if the filesystem call never returns.
Recovery and pending state are limited to 10000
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
    start_link_maintenance/1,
    execute/3,
    execute_config_command/3,
    execute_config_command/4,
    timeout/0,
    history/1,
    init/1,
    handle_call/3,
    handle_cast/2,
    handle_info/2,
    code_change/3,
    format_status/1
]).
-ifdef(TEST).
-export([
    start_link_test/1, start_link_test/2, start_link_test/3,
    sequence_test/0,
    execute_test/4,
    pending_test/1
]).
-endif.

-define(MAX_PENDING, 10000).
-define(CONTEXT, [actor_id, actor_role, operation, version, target, source]).
-define(BUDGET_KEY, {?MODULE, bootstrap_budget}).
-define(SEQUENCE_GUARD, opendsc_audit_sequence_guard).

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
    start_native(code:lib_dir(opendsc)).

-doc "Start the native owner for a verified offline maintenance release root. Introduced in 0.1.0.".
-spec start_link_maintenance(file:filename_all()) -> gen_server:start_ret().
start_link_maintenance(Release) when is_list(Release); is_binary(Release) ->
    case
        Release =/= [] andalso Release =/= <<>> andalso
            filename:pathtype(Release) =:= absolute andalso filelib:is_dir(Release)
    of
        true -> start_native(Release);
        false -> {error, audit_failure}
    end;
start_link_maintenance(_) ->
    {error, audit_failure}.

start_native(Release) ->
    Provider = necto_config_provider:configured_provider(),
    case Provider:runtime_config() of
        {ok, #{audit_timeout_ms := Budget, config_state_dir := Directory}, _, _} ->
            start_link(#{
                write => fun necto_audit_handler:write/3,
                recover => fun necto_audit_handler:recover/1,
                sequence => #{
                    open => fun(High, _) ->
                        Provider:open_audit_sequence(Directory, Release, High)
                    end,
                    reserve => fun(Store, Sequence, _) ->
                        Provider:reserve_audit_sequence(Store, Sequence)
                    end
                },
                audit_timeout_ms => Budget
            });
        _ ->
            {error, audit_failure}
    end.

-doc "Start the registered owner with trusted synchronized write, recovery and sequence-reservation callbacks and optional audit_timeout_ms (default 5000). This adapter constructor is for trusted in-process integrations; production supervision uses start_link/0 and F10 bootstrap. Invalid settings or failed recovery prevent startup. Introduced in 0.1.0.".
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
Execute a typed configuration command with a synchronized intent and
manager-bound single-use permit; unlike execute/3, no callback or actor
context is accepted. Introduced in 0.1.0.
""".
-spec execute_config_command(binary(), term(), term()) ->
    {audited, term(), binary()} | {error, map()}.
execute_config_command(Token, Request, Timeout) when is_binary(Token) ->
    execute_config_command(Token, Request, <<"local">>, Timeout);
execute_config_command(_, _, _) ->
    {error, #{reason => invalid_request}}.

-doc """
Execute a typed configuration command with source attribution supplied by the
trusted ingress boundary. Introduced in 0.1.0.
""".
-spec execute_config_command(binary(), term(), binary(), term()) ->
    {audited, term(), binary()} | {error, map()}.
execute_config_command(Token, Request, Source, Timeout) when
    is_binary(Token), is_binary(Source)
->
    case {whereis(?MODULE), timeout(), is_integer(Timeout) andalso Timeout >= 100} of
        {undefined, _, _} ->
            {error, #{reason => audit_failure}};
        {_, {ok, Budget}, true} ->
            Deadline = erlang:monotonic_time(millisecond) + min(Timeout, Budget),
            Id = new_id(),
            try
                gen_server:call(
                    ?MODULE,
                    {execute_config_command, Token, Request, Source, Deadline, Id},
                    min(Timeout, Budget) + 100
                )
            of
                Result -> Result
            catch
                exit:{_, {gen_server, call, _}} ->
                    {error, #{reason => uncertain, operation_id => Id}}
            end;
        _ ->
            {error, #{reason => invalid_request}}
    end;
execute_config_command(_, _, _, _) ->
    {error, #{reason => invalid_request}}.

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
    Page = necto_audit_reader:validate_options(maps:remove(timeout, Options)),
    case {is_integer(Timeout) andalso Timeout >= 100 andalso Timeout =< 300000, Page} of
        {true, {ok, Valid}} ->
            case whereis(?MODULE) of
                undefined ->
                    {error, audit_failure};
                _ ->
                    case timeout() of
                        {ok, Budget} ->
                            necto_audit_handler:history(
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
    start_link_test(Write, Recover, sequence_test()).
-doc "Start an isolated owner with explicit test sequence reservation. Introduced in 0.1.0.".
start_link_test(Write, Recover, Sequence) ->
    gen_server:start_link(?MODULE, #{write => Write, recover => Recover, sequence => Sequence}, []).
-doc "Create an ephemeral sequence adapter for isolated single-owner tests. Introduced in 0.1.0.".
sequence_test() ->
    #{
        open => fun(High, _) -> {ok, High, High} end,
        reserve => fun(Previous, Next, _) when Next =:= Previous + 1 -> {ok, Next} end
    }.
-doc "Exercise an isolated owner without changing production registration. Introduced in 0.1.0.".
execute_test(Pid, Context, Effect, Timeout) ->
    call(Pid, Context, Effect, Timeout).
-doc "Inspect only bounded pending metadata in an isolated test owner. Introduced in 0.1.0.".
pending_test(Pid) ->
    gen_server:call(Pid, pending).
-endif.

call(Server, Context, Effect, Timeout) when
    is_map(Context),
    (is_function(Effect, 0) orelse is_function(Effect, 1)),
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
init(
    #{
        write := Write,
        recover := Recover,
        sequence := #{open := Open, reserve := Reserve} = Sequence
    } = Adapter
) when
    is_function(Write, 3),
    is_function(Recover, 1),
    is_function(Open, 2),
    is_function(Reserve, 3),
    map_size(Sequence) =:= 2,
    map_size(Adapter) =< 4
->
    process_flag(trap_exit, true),
    Budget = maps:get(audit_timeout_ms, Adapter, 5000),
    case
        {
            maps:without([write, recover, sequence, audit_timeout_ms], Adapter),
            is_integer(Budget) andalso Budget >= 100 andalso Budget =< 300000
        }
    of
        {Empty, true} when map_size(Empty) =:= 0 ->
            recover_owner(Write, Recover, Open, Reserve, Budget);
        {Empty, false} when map_size(Empty) =:= 0 -> {stop, invalid_audit_timeout};
        _ ->
            {stop, invalid_audit_adapter}
    end;
init(_) ->
    {stop, invalid_audit_adapter}.

recover_owner(Write, Recover, Open, Reserve, Budget) ->
    Deadline = erlang:monotonic_time(millisecond) + Budget,
    case run(fun() -> Recover(Deadline) end, Deadline) of
        {ok, {ok, Records}} when is_list(Records), length(Records) =< ?MAX_PENDING ->
            case replay(Records, #{}, 0, #{}) of
                {ok, Pending, HighWater} ->
                    case open_sequence(Open, HighWater, Deadline) of
                        {ok, ReservedHigh, Store} ->
                            State = #{
                                state_version => 2,
                                write => Write,
                                pending => Pending,
                                high_water => ReservedHigh,
                                reserve => Reserve,
                                sequence_store => Store,
                                sequence_ready => true
                            },
                            finish_recovery(State, Deadline, Budget);
                        error ->
                            {stop, audit_recovery_failed}
                    end;
                error ->
                    {stop, audit_recovery_failed}
            end;
        _ ->
            {stop, audit_recovery_failed}
    end.

finish_recovery(State, Deadline, Budget) ->
    case reconcile(maps:to_list(maps:get(pending, State)), Deadline, State) of
        {ok, Reconciled} ->
            case whereis(?MODULE) of
                Pid when Pid =:= self() ->
                    persistent_term:put(?BUDGET_KEY, {Pid, Budget});
                _ ->
                    ok
            end,
            {ok, Reconciled};
        {error, _, _} ->
            {stop, audit_recovery_failed}
    end.

open_sequence(Open, JournalHigh, Deadline) ->
    case run_sequence(fun() -> Open(JournalHigh, Deadline) end, Deadline) of
        {ok, {ok, High, Store}} when is_integer(High), High >= JournalHigh ->
            {ok, High, Store};
        _ ->
            error
    end.

-doc "Serialize admission/effect/outcome transitions under the caller's unchanged deadline. Introduced in 0.1.0.".
handle_call({execute, Context, Effect, Deadline, Id}, _, State) when
    is_map(Context),
    (is_function(Effect, 0) orelse is_function(Effect, 1)),
    is_integer(Deadline)
->
    case remaining(Deadline) of
        Wait when Wait > 0, Wait =< 300000 ->
            admit(Context, Effect, Deadline, Id, undefined, State);
        _ ->
            {reply, {error, #{reason => audit_timeout}}, State}
    end;
handle_call({execute_config_command, Token, Request, Source, Deadline, Id}, _, State) when
    is_binary(Token), is_binary(Source), is_integer(Deadline), is_binary(Id)
->
    case remaining(Deadline) of
        Wait when Wait > 0, Wait =< 300000 ->
            admit_config_command(Token, Request, Source, Deadline, Id, State);
        _ ->
            {reply, {error, #{reason => audit_timeout, operation_id => Id}}, State}
    end;
handle_call(pending, _, State) ->
    {reply, maps:values(maps:get(pending, State)), State};
handle_call(_, _, State) ->
    {reply, {error, #{reason => invalid_request}}, State}.

-doc "Ignore unsolicited casts without treating them as audit admission. Introduced in 0.1.0.".
handle_cast(_, State) -> {noreply, State}.
-doc "Discard completed worker exit notifications without reflecting their payloads. Introduced in 0.1.0.".
handle_info(_, State) -> {noreply, State}.
-doc "Upgrade an audit-owner state only when durable sequence reservation is already installed; older states require restart and recovery. Introduced in 0.1.0.".
code_change(_, #{state_version := 2} = State, _) ->
    {ok, State};
code_change(_, #{state_version := Version}, _) when Version =/= 1 ->
    {error, unsupported_audit_state};
code_change(_, _, _) ->
    {error, audit_recovery_required}.

-doc "Hide transport closures and pending actor metadata from process-status reports. Introduced in 0.1.0.".
format_status(#{state := State} = Status) ->
    SafeMetadata = maps:with([status, parent, module], Status),
    SafeMetadata#{
        state => #{pending_count => map_size(maps:get(pending, State))},
        message => redacted,
        reason => redacted,
        log => []
    }.

admit_config_command(Token, Request, Source, Deadline, Id, State) ->
    Provider = necto_config_provider:configured_provider(),
    case Provider:authenticate(Token, remaining(Deadline)) of
        {ok, Actor} ->
            case Provider:command_context(Request, Actor) of
                {ok, Context, Target, _Operation} ->
                    Expected = maps:get(version, Context),
                    Digest = binary:encode_hex(
                        crypto:hash(sha256, term_to_binary(Request, [deterministic]))
                    ),
                    AuditContext = Context#{
                        target => Target,
                        source => Source,
                        version => Expected
                    },
                    Permit = #{
                        operation_id => Id,
                        request_digest => Digest,
                        actor_id => maps:get(actor_id, Context),
                        actor_role => maps:get(actor_role, Context),
                        action => maps:get(operation, Context),
                        expected_version => Expected,
                        deadline => Deadline,
                        owner => self()
                    },
                    Effect = fun(OperationId) ->
                        Provider:audit_effect(Token, Request, Actor, OperationId)
                    end,
                    admit(AuditContext, Effect, Deadline, Id, Permit, State);
                {error, _} ->
                    {reply, {error, #{reason => invalid_request}}, State}
            end;
        {error, _} ->
            admit_authentication_denial(Source, Deadline, Id, State)
    end.

admit_authentication_denial(Source, Deadline, Id, State) ->
    Provider = necto_config_provider:configured_provider(),
    Version =
        case Provider:snapshot() of
            {ok, #{version := ActiveVersion}} -> ActiveVersion;
            {error, not_ready} -> null;
            {error, maintenance_only} -> null
        end,
    Context = #{
        actor_id => null,
        actor_role => null,
        operation => unknown_operation,
        target => <<"configuration">>,
        source => Source,
        version => Version
    },
    admit(
        Context,
        fun() -> {{error, authentication_failed}, denied, Version} end,
        Deadline,
        Id,
        undefined,
        State
    ).

admit(
    Context,
    Effect,
    Deadline,
    Id,
    Permit,
    #{pending := Pending, high_water := HighWater} = State
) ->
    Context1 =
        (maps:with(?CONTEXT, Context))#{
            target => maps:get(target, Context, <<"configuration">>),
            source => maps:get(source, Context, <<"local">>)
        },
    Sequence = HighWater + 1,
    Fields = Context1#{
        operation_id => Id, event_id => new_id(), result => pending, sequence => Sequence
    },
    case necto_audit_codec:encode(<<"audit.intent">>, Fields, 0) of
        {ok, _, _} when map_size(Pending) < ?MAX_PENDING ->
            case reconcile(maps:to_list(Pending), Deadline, State) of
                {ok, Reconciled} ->
                    publish_intent(
                        Fields#{sequence => maps:get(high_water, Reconciled) + 1},
                        Effect,
                        Deadline,
                        Reconciled,
                        Permit
                    );
                {error, Reason, Reconciled} ->
                    {reply, {error, #{reason => Reason}}, Reconciled}
            end;
        {ok, _, _} ->
            {reply, {error, #{reason => audit_capacity}}, State};
        {error, _} ->
            {reply, {error, #{reason => invalid_request}}, State}
    end.

publish_intent(
    #{operation_id := Id, sequence := Sequence} = Fields,
    Effect,
    Deadline,
    #{write := Write, pending := Pending} = State,
    Permit
) ->
    case reserve_sequence(Sequence, Deadline, State) of
        {ok, Reserved} ->
            PendingState = Reserved#{pending => Pending#{Id => Fields}},
            write_intent(Write, Fields, Effect, Deadline, PendingState, Permit);
        {error, Reason, Blocked} ->
            {reply, {error, #{reason => Reason, operation_id => Id}}, Blocked}
    end.

write_intent(Write, #{operation_id := Id} = Fields, Effect, Deadline, State, Permit) ->
    Provider = necto_config_provider:configured_provider(),
    case run(fun() -> Write(<<"audit.intent">>, Fields, Deadline) end, Deadline) of
        {ok, ok} ->
            case Permit of
                undefined ->
                    perform(Fields, Effect, Deadline, State);
                _ ->
                    case Provider:register_audit_permit(Permit, remaining(Deadline)) of
                        ok ->
                            perform(Fields, Effect, Deadline, State);
                        {error, _Reason} ->
                            {reply, {error, #{reason => audit_failure, operation_id => Id}}, State}
                    end
            end;
        {error, audit_timeout} ->
            {reply, {error, #{reason => audit_timeout, operation_id => Id}}, State};
        {ok, {error, audit_timeout}} ->
            {reply, {error, #{reason => audit_timeout, operation_id => Id}}, State};
        _ ->
            {reply, {error, #{reason => audit_failure, operation_id => Id}}, State}
    end.

perform(#{operation := Operation} = Fields, Effect, Deadline, State) when
    Operation =:= <<"migrateDiameterGlobals">>; Operation =:= <<"resetConfiguration">>
->
    Sequence = maps:get(high_water, State) + 1,
    case reserve_sequence(Sequence, Deadline, State) of
        {ok, Reserved} -> perform_effect(Fields, Effect, Deadline, Reserved, Sequence);
        {error, _, Blocked} -> unresolved(Fields, Blocked)
    end;
perform(Fields, Effect, Deadline, State) ->
    perform_effect(Fields, Effect, Deadline, State, undefined).

perform_effect(Fields, Effect, Deadline, State, ReservedSequence) ->
    OperationId = maps:get(operation_id, Fields),
    case run(fun() -> invoke_effect(Effect, OperationId) end, Deadline) of
        {ok, {Original, Result, Version}} when
            Result =:= success; Result =:= failed; Result =:= denied; Result =:= uncertain
        ->
            Sequence =
                case ReservedSequence of
                    undefined -> maps:get(high_water, State, maps:get(sequence, Fields, 0)) + 1;
                    _ -> ReservedSequence
                end,
            Outcome = Fields#{
                event_id => new_id(),
                result => Result,
                version => Version,
                sequence => Sequence
            },
            case necto_audit_codec:encode(<<"audit.outcome">>, Outcome, 0) of
                {ok, _, _} when is_integer(ReservedSequence) ->
                    write_outcome(maps:get(write, State), Original, Outcome, Deadline, State);
                {ok, _, _} ->
                    complete(Original, Outcome, Deadline, State);
                {error, _} ->
                    unresolved(Fields, State)
            end;
        _ ->
            unresolved(Fields, State)
    end.

invoke_effect(Effect, _OperationId) when is_function(Effect, 0) ->
    Effect();
invoke_effect(Effect, OperationId) when is_function(Effect, 1) ->
    Effect(OperationId).

complete(
    Original,
    #{sequence := Sequence} = Outcome,
    Deadline,
    #{write := Write} = State
) ->
    case reserve_sequence(Sequence, Deadline, State) of
        {ok, Reserved} ->
            write_outcome(Write, Original, Outcome, Deadline, Reserved);
        {error, _, Blocked} ->
            unresolved(Outcome, Blocked)
    end.

write_outcome(
    Write,
    Original,
    #{operation_id := Id, result := Result} = Outcome,
    Deadline,
    #{pending := Pending} = State
) ->
    case run(fun() -> Write(<<"audit.outcome">>, Outcome, Deadline) end, Deadline) of
        {ok, ok} when Result =/= uncertain ->
            {reply, {audited, Original, Id}, State#{
                pending => maps:remove(Id, Pending)
            }};
        {ok, ok} ->
            unresolved(Outcome, State#{pending => Pending#{Id => Outcome}});
        _ ->
            unresolved(Outcome, State)
    end.

unresolved(#{operation_id := Id, sequence := Sequence}, State) ->
    {reply, {error, #{reason => uncertain, operation_id => Id}}, State#{
        high_water => max(maps:get(high_water, State, 0), Sequence)
    }}.

replay([], Pending, HighWater, _Seen) ->
    {ok, Pending, HighWater};
replay([{Name, #{operation_id := Id, result := Result} = Fields} | Rest], Pending, HighWater, Seen) ->
    ContextPresent =
        maps:is_key(target, Fields) andalso maps:is_key(source, Fields) andalso
            maps:is_key(sequence, Fields),
    ContextValid =
        case map_size(maps:with([target, source, sequence], Fields)) of
            3 ->
                case necto_audit_codec:encode(Name, Fields, 0) of
                    {ok, _, _} -> true;
                    {error, _} -> false
                end;
            0 ->
                true;
            _ ->
                false
        end,
    case ContextValid of
        true ->
            Prior = maps:get(Id, Pending, undefined),
            SafeKeys =
                case ContextPresent of
                    true -> ?CONTEXT ++ [operation_id, event_id, result, target, source, sequence];
                    false -> ?CONTEXT ++ [operation_id, event_id, result]
                end,
            Safe = maps:with(SafeKeys, Fields),
            Sequence =
                case maps:find(sequence, Safe) of
                    {ok, Value} -> Value;
                    error -> undefined
                end,
            SequenceValid =
                case Sequence of
                    undefined ->
                        true;
                    Seq when is_integer(Seq), Seq > 0 ->
                        Seq > HighWater andalso not maps:is_key(Seq, Seen);
                    _ ->
                        false
                end,
            case
                SequenceValid andalso
                    (Prior =:= undefined orelse ContextPresent orelse
                        not maps:is_key(sequence, Prior)) andalso
                    same_operation(Prior, Safe) andalso
                    sequence_order(Name, Prior, Safe)
            of
                true ->
                    Next =
                        case {Name, Result} of
                            {<<"audit.intent">>, _} -> Pending#{Id => Safe};
                            {_, uncertain} -> Pending#{Id => Safe};
                            {_, pending} -> Pending#{Id => Safe};
                            _ -> maps:remove(Id, Pending)
                        end,
                    NextHigh =
                        case Sequence of
                            undefined -> HighWater;
                            _ -> max(HighWater, Sequence)
                        end,
                    NextSeen =
                        case Sequence of
                            undefined -> Seen;
                            _ -> Seen#{Sequence => true}
                        end,
                    replay(Rest, Next, NextHigh, NextSeen);
                false ->
                    error
            end;
        false ->
            error
    end;
replay(_, _, _, _) ->
    error.

same_operation(undefined, _) ->
    true;
same_operation(Prior, Current) ->
    Keys = [actor_id, actor_role, operation, operation_id, target, source],
    maps:with(Keys, Prior) =:= maps:with(Keys, Current).

sequence_order(<<"audit.intent">>, _Prior, _Current) ->
    true;
sequence_order(_Name, undefined, _Current) ->
    true;
sequence_order(_Name, Prior, Current) ->
    case {maps:find(sequence, Prior), maps:find(sequence, Current)} of
        {{ok, IntentSequence}, {ok, OutcomeSequence}} ->
            OutcomeSequence > IntentSequence;
        _ ->
            true
    end.

reconcile([], _, State) ->
    {ok, State};
reconcile([{_, #{result := uncertain}} | Rest], Deadline, State) ->
    reconcile(Rest, Deadline, State);
reconcile([{_, Fields} | _], _, State) when not is_map_key(sequence, Fields) ->
    {error, audit_failure, State};
reconcile(
    [{Id, Fields} | Rest],
    Deadline,
    #{write := Write, pending := Pending, high_water := HighWater} = State
) ->
    Sequence = HighWater + 1,
    Unresolved = Fields#{
        event_id => new_id(),
        result => uncertain,
        reason => unresolved,
        sequence => Sequence
    },
    case reserve_sequence(Sequence, Deadline, State) of
        {ok, Reserved} ->
            reconcile_write(
                Rest, Write, Deadline, Pending#{Id => Unresolved}, Unresolved, Reserved
            );
        {error, Reason, Blocked} ->
            {error, Reason, Blocked}
    end.

reconcile_write(Rest, Write, Deadline, Pending, Unresolved, State) ->
    case run(fun() -> Write(<<"audit.reconciled">>, Unresolved, Deadline) end, Deadline) of
        {ok, ok} ->
            reconcile(Rest, Deadline, State#{pending => Pending});
        {error, audit_timeout} ->
            {error, audit_timeout, State};
        {ok, {error, audit_timeout}} ->
            {error, audit_timeout, State};
        _ ->
            {error, audit_failure, State}
    end.

reserve_sequence(_, _, #{sequence_ready := false} = State) ->
    {error, audit_failure, State};
reserve_sequence(Sequence, Deadline, #{reserve := Reserve, sequence_store := Store} = State) ->
    case run_sequence(fun() -> Reserve(Store, Sequence, Deadline) end, Deadline) of
        {ok, {ok, NextStore}} ->
            {ok, State#{sequence_store => NextStore, high_water => Sequence}};
        {error, audit_timeout} ->
            {error, audit_timeout, State#{sequence_ready => false}};
        _ ->
            {error, audit_failure, State#{sequence_ready => false}}
    end.

run_sequence(Fun, Deadline) ->
    case remaining(Deadline) of
        InitialWait when InitialWait > 0 ->
            Parent = self(),
            Alias = erlang:alias([reply]),
            {Pid, Ref} = spawn_monitor(fun() -> sequence_worker(Parent, Alias, Fun) end),
            case acquire_sequence_guard(Pid) of
                true ->
                    try
                        case remaining(Deadline) of
                            Wait when Wait > 0 ->
                                Pid ! start,
                                receive_sequence(Pid, Ref, Alias, Deadline, Wait);
                            _ ->
                                exit(Pid, kill),
                                {error, audit_timeout}
                        end
                    after
                        erlang:unalias(Alias),
                        erlang:demonitor(Ref, [flush])
                    end;
                false ->
                    exit(Pid, kill),
                    erlang:unalias(Alias),
                    erlang:demonitor(Ref, [flush]),
                    {error, audit_failure}
            end;
        _ ->
            {error, audit_timeout}
    end.

receive_sequence(Pid, Ref, Alias, Deadline, Wait) ->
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
    end.

acquire_sequence_guard(Pid) ->
    try register(?SEQUENCE_GUARD, Pid) of
        true -> true
    catch
        error:badarg -> false
    end.

sequence_worker(Parent, Alias, Fun) ->
    Init = whereis(init),
    true = is_pid(Init),
    true = group_leader(Init, self()),
    Ref = erlang:monitor(process, Parent),
    receive
        start ->
            erlang:demonitor(Ref, [flush]),
            % Do not release the guard until the submitted filesystem operation returns.
            Result = invoke(Fun),
            true = unregister(?SEQUENCE_GUARD),
            Alias ! {Alias, Result};
        {'DOWN', Ref, process, Parent, _} ->
            ok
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

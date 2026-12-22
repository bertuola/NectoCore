-module(necto_lifecycle).
-moduledoc """
Own transient OpenDSC readiness, liveness, lifecycle phase, and watchdog health.

The lifecycle owner does not inspect remote peer connectivity. Startup callers
mark the node ready only after configuration and required local Diameter
services/listeners are confirmed. It also accounts for opaque in-flight request
references during bounded shutdown; request payloads are never retained.

## Configuration

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
| --- | --- | --- | --- | --- | --- | --- |
| drain_timeout_ms | bootstrap | Integer (ms) | 30000 | 1000 through 300000 | cold | startup failure |
| local_capacity_reference | bootstrap | Integer or undefined | undefined | Undefined or 1 through 2147483647; unset suppresses new active reports | cold | startup failure |
| local_high_watermark_percent | bootstrap | Integer | 80 | 1 through 100 | cold | startup failure |
| local_clear_watermark_percent | bootstrap | Integer | 60 | 0 through 99 and less than the high watermark | cold | startup failure |
| local_reduction_percent | bootstrap | Integer | 25 | 1 through 100 | cold | startup failure |
| local_report_validity_seconds | bootstrap | Integer (seconds) | 30 | 1 through 86400 | cold | startup failure |
""".
-behaviour(gen_server).

-export([
    start_link/0,
    start_link/1,
    status/0,
    mark_ready/0,
    attach_doic_gate/0,
    mark_doic_ready/0,
    block_doic/0,
    mark_stopping/0,
    mark_startup_failed/0,
    watchdog_healthy/0,
    control_alias/0,
    begin_drain/1,
    begin_drain/2,
    admit_request/1,
    in_flight/0,
    local_pressure/0,
    request_deadline/1,
    complete_request/1,
    complete_request/2,
    await_drain/1,
    drain_status/0,
    quiescent/0,
    record_peer_disconnect/1,
    finish_shutdown/1,
    emit_release_event/2
]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).

-define(WATCHDOG_PROGRESS_GRACE_MS, 5000).

-type phase() :: starting | ready | stopping | stopped.
-type reason() :: startup_in_progress | shutting_down | startup_failed | doic_not_ready.
-type watchdog_state() :: disabled | healthy | unhealthy.
-type drain_phase() :: quiescing | draining | failing_pending | disconnecting | complete | failed.
-type drain_outcome() ::
    undefined | drained | deadline_expired | disconnect_failed | teardown_failed.
-type disconnect_observation() :: #{
    cause := 2,
    dpr_sent := true,
    dpa := received | timeout,
    terminal := joined | timeout
}.
-type lifecycle_status() :: #{
    liveness := alive,
    readiness := ready | not_ready,
    phase := phase(),
    reasons := [reason()],
    started_at := integer(),
    watchdog_state := watchdog_state()
}.

-doc "Start the registered transient lifecycle-state owner. Returns its pid or a start error. Introduced in 0.1.0.".
-spec start_link() -> {ok, pid()} | {error, term()}.
start_link() ->
    start_link(#{}).

-doc "Start the lifecycle owner using validated local overload-observation bootstrap settings. Introduced in 0.1.0.".
-spec start_link(map()) -> {ok, pid()} | {error, term()}.
start_link(Bootstrap) ->
    gen_server:start_link({local, ?MODULE}, ?MODULE, Bootstrap, []).

-doc """
Return the current local lifecycle status or `{error, not_started}`.

<!-- example: illustrative; reason: demonstrates the local status contract without starting the application -->
```erlang
1> {ok, Lifecycle} = necto_lifecycle:start_link().
2> #{phase := starting, readiness := not_ready} = necto_lifecycle:status().
3> ok = gen_server:stop(Lifecycle).
```

Introduced in 0.1.0.
""".
-spec status() -> lifecycle_status() | {error, not_started}.
status() ->
    case call(status) of
        {error, not_started} = Error ->
            Error;
        Status ->
            Status#{watchdog_state => watchdog_state()}
    end.

-doc "Transition startup to ready and clear readiness reasons. A blocked DOIC gate returns `{error, doic_not_ready}`; calls after shutdown or startup failure return `{error, invalid_transition}`. Introduced in 0.1.0.".
-spec mark_ready() -> ok | {error, not_started | invalid_transition | doic_not_ready}.
mark_ready() ->
    call(mark_ready).

-doc """
Attach the registered DOIC service gate and withdraw readiness until it
finishes validation. Only the registered gate may attach. Introduced in 0.1.0.
""".
-spec attach_doic_gate() -> ok | {error, not_started | unauthorized | invalid_transition}.
attach_doic_gate() ->
    call(attach_doic_gate).

-doc """
Mark Diameter ready after the attached gate has verified all startup and
configuration prerequisites. The lifecycle owner does not perform that
verification. Introduced in 0.1.0.
""".
-spec mark_doic_ready() -> ok | {error, not_started | unauthorized | invalid_transition}.
mark_doic_ready() ->
    call(mark_doic_ready).

-doc """
Withdraw readiness and stop new application admissions when the attached
DOIC gate detects unavailable or uncertain prerequisites. Existing requests
remain tracked for bounded shutdown. Introduced in 0.1.0.
""".
-spec block_doic() -> ok | {error, not_started | unauthorized | invalid_transition}.
block_doic() ->
    call(block_doic).

-doc "Withdraw readiness and begin managed shutdown. Repeated calls are idempotent. Introduced in 0.1.0.".
-spec mark_stopping() -> ok | {error, not_started}.
mark_stopping() ->
    case control_alias() of
        {error, not_started} = Error ->
            Error;
        Alias ->
            ok = erlang:send(Alias, {lifecycle_control, mark_stopping}, [priority]),
            call(mark_stopping)
    end.

-doc "Return the receiver-owned OTP priority alias for bounded lifecycle-control messages. The alias accepts no request data. Introduced in 0.1.0.".
-spec control_alias() -> reference() | {error, not_started}.
control_alias() ->
    call(control_alias).

-doc "Begin one idempotent request-drain operation with a finite timeout in milliseconds. Returns its reference and monotonic deadline. Introduced in 0.1.0.".
-spec begin_drain(pos_integer()) ->
    {ok, reference(), integer()} | {error, not_started | invalid_timeout}.
begin_drain(TimeoutMs) ->
    call({begin_drain, TimeoutMs}).

-doc "Begin a request drain bounded by `TimeoutMs` and the absolute monotonic `ShutdownDeadline`. Introduced in 0.1.0.".
-spec begin_drain(pos_integer(), integer()) ->
    {ok, reference(), integer()} | {error, not_started | invalid_timeout}.
begin_drain(TimeoutMs, ShutdownDeadline) ->
    call({begin_drain, TimeoutMs, ShutdownDeadline}).

-doc "Register an opaque request reference while the node is ready. Refuses new work after quiescing begins. Introduced in 0.1.0.".
-spec admit_request(reference()) -> ok | {error, not_started | quiescing | invalid_request}.
admit_request(RequestRef) ->
    call({admit_request, RequestRef}).

-doc "Return the current number of admitted application requests, or an explicit error if lifecycle is unavailable. Introduced in 0.1.0.".
-spec in_flight() -> {ok, non_neg_integer()} | {error, not_started}.
in_flight() ->
    call(in_flight).

-doc "Return the local pressure observation without affecting request admission. Introduced in 0.1.0.".
-spec local_pressure() ->
    {ok, #{
        active := boolean(),
        in_flight := non_neg_integer(),
        reduction := pos_integer(),
        validity := pos_integer()
    }}
    | {error, not_started}.
local_pressure() ->
    call(local_pressure).

-doc "Return the drain deadline for an admitted request, or not_draining before shutdown begins. Introduced in 0.1.0.".
-spec request_deadline(reference()) ->
    {ok, integer()} | {error, not_started | unknown_request | not_draining}.
request_deadline(RequestRef) ->
    call({request_deadline, RequestRef}).

-doc "Record successful completion of an admitted request. An answer completing after the drain deadline is refused. Introduced in 0.1.0.".
-spec complete_request(reference()) ->
    ok | {error, not_started | unknown_request | deadline_expired}.
complete_request(RequestRef) ->
    complete_request(RequestRef, answer).

-doc "Record an admitted request's terminal answer or error without retaining payload data. An answer after the deadline is refused; an error can close the pending request. Introduced in 0.1.0.".
-spec complete_request(reference(), answer | error) ->
    ok | {error, not_started | unknown_request | deadline_expired | invalid_outcome}.
complete_request(RequestRef, Outcome) ->
    call({complete_request, RequestRef, Outcome}).

-doc "Wait for the current drain operation to finish or reach its deadline. Pending request references are returned only when the deadline expires. Introduced in 0.1.0.".
-spec await_drain(reference()) ->
    {ok, drained}
    | {ok, deadline_expired, [reference()]}
    | {error, not_started | unknown_operation}.
await_drain(OperationId) ->
    call({await_drain, OperationId}, infinity).

-doc "Return the bounded drain phase, outcome, deadline, and in-flight count, or `none` before shutdown. Introduced in 0.1.0.".
-spec drain_status() ->
    none
    | {error, not_started}
    | #{
        operation_id := reference(),
        phase := drain_phase(),
        outcome := drain_outcome(),
        started_at := integer(),
        deadline := integer(),
        in_flight := non_neg_integer(),
        peer_disconnects := [map()]
    }.
drain_status() ->
    call(drain_status).

-doc "Prove the ready node has no admitted application request without beginning shutdown. Introduced in 0.1.0.".
-spec quiescent() -> ok | {error, not_quiescent | not_started}.
quiescent() ->
    call(quiescent).

-doc "Record bounded cause-2 disconnect and terminal-join results without peer payload or context. Introduced in 0.1.0.".
-spec record_peer_disconnect(disconnect_observation()) ->
    ok | {error, not_started | invalid_disconnect_observation | invalid_transition}.
record_peer_disconnect(Observation) ->
    call({record_peer_disconnect, Observation}).

-doc "Record the terminal managed-shutdown outcome before application teardown. Repeated identical outcomes are idempotent. Introduced in 0.1.0.".
-spec finish_shutdown(drained | deadline_expired | disconnect_failed | teardown_failed) ->
    ok | {error, not_started | invalid_transition}.
finish_shutdown(Outcome) ->
    call({finish_shutdown, Outcome}).

-doc """
Emit one validated release upgrade or rollback event through the lifecycle
owner. Only fixed event names, enum phase/outcome values, and SemVer version
identifiers are accepted. Introduced in 0.1.0.
""".
-spec emit_release_event(
    binary(),
    map()
) -> ok | {error, not_started | invalid_release_event}.
emit_release_event(Name, Fields) ->
    call({release_event, Name, Fields}).

-doc "Record a terminal startup failure without advertising readiness. Introduced in 0.1.0.".
-spec mark_startup_failed() -> ok | {error, not_started | invalid_transition}.
mark_startup_failed() ->
    call(mark_startup_failed).

-doc "Report whether lifecycle health is good enough for a systemd watchdog heartbeat. Introduced in 0.1.0.".
-spec watchdog_healthy() -> boolean().
watchdog_healthy() ->
    case call(watchdog_healthy) of
        true -> true;
        _ -> false
    end.

-doc "gen_server init/1 callback: begin in a live, not-ready startup phase and record an in-process monotonic timestamp. Introduced in 0.1.0.".
-spec init(map()) -> {ok, map()} | {stop, term()}.
init(Bootstrap) ->
    Provider = necto_config_provider:configured_provider(),
    case Provider:local_doic_bootstrap(Bootstrap) of
        {ok, Settings} ->
            init_state(Settings);
        {error, Reason} ->
            {stop, Reason}
    end.

init_state(Settings) ->
    Now = erlang:monotonic_time(millisecond),
    ControlAlias = erlang:alias([priority]),
    {ok, #{
        state_version => 3,
        phase => starting,
        reasons => [startup_in_progress],
        started_at => Now,
        progress_at => Now,
        control_alias => ControlAlias,
        requests => #{},
        local_doic_settings => Settings,
        local_pressure => false,
        doic_gate => disabled,
        request_deadlines => #{},
        drain => undefined
    }}.

-doc "gen_server handle_call/3 callback: serialize lifecycle transitions and status reads. Introduced in 0.1.0.".
-spec handle_call(term(), gen_server:from(), map()) -> {reply, term(), map()}.
handle_call(status, _From, State0) ->
    State = refresh_doic_gate(State0),
    {reply, status_map(State), State};
handle_call(control_alias, _From, #{control_alias := Alias} = State) ->
    {reply, Alias, State};
handle_call(drain_status, _From, State) ->
    {reply, drain_status_map(State), State};
handle_call(quiescent, _From, #{phase := ready, requests := Requests} = State) when
    map_size(Requests) =:= 0
->
    {reply, ok, State};
handle_call(quiescent, _From, State) ->
    {reply, {error, not_quiescent}, State};
handle_call({record_peer_disconnect, Observation}, _From, State) ->
    record_peer_disconnect_call(Observation, State);
handle_call({release_event, Name, Fields}, _From, State) ->
    case valid_release_event(Name, Fields) of
        true ->
            ok = necto_core_log:emit(Name, Fields),
            {reply, ok, State};
        false ->
            {reply, {error, invalid_release_event}, State}
    end;
handle_call({finish_shutdown, Outcome}, _From, State) when
    Outcome =:= drained;
    Outcome =:= deadline_expired;
    Outcome =:= disconnect_failed;
    Outcome =:= teardown_failed
->
    finish_shutdown_call(Outcome, State);
handle_call({finish_shutdown, _Outcome}, _From, State) ->
    {reply, {error, invalid_transition}, State};
handle_call({begin_drain, TimeoutMs}, _From, State) when
    is_integer(TimeoutMs), TimeoutMs >= 1000, TimeoutMs =< 300000
->
    begin_drain_call(TimeoutMs, undefined, State);
handle_call({begin_drain, TimeoutMs, ShutdownDeadline}, _From, State) when
    is_integer(TimeoutMs),
    TimeoutMs >= 1000,
    TimeoutMs =< 300000,
    is_integer(ShutdownDeadline)
->
    begin_drain_call(TimeoutMs, ShutdownDeadline, State);
handle_call({begin_drain, _TimeoutMs}, _From, State) ->
    {reply, {error, invalid_timeout}, State};
handle_call({begin_drain, _TimeoutMs, _ShutdownDeadline}, _From, State) ->
    {reply, {error, invalid_timeout}, State};
handle_call({admit_request, RequestRef}, _From, State) when is_reference(RequestRef) ->
    admit_request_call(RequestRef, refresh_doic_gate(State));
handle_call({admit_request, _RequestRef}, _From, State) ->
    {reply, {error, invalid_request}, State};
handle_call(in_flight, _From, #{requests := Requests} = State) ->
    {reply, {ok, map_size(Requests)}, State};
handle_call(
    local_pressure,
    _From,
    #{
        requests := Requests, local_pressure := Active, local_doic_settings := Settings
    } = State
) ->
    {reply,
        {ok, #{
            active => Active,
            in_flight => map_size(Requests),
            reduction => maps:get(local_reduction_percent, Settings),
            validity => maps:get(local_report_validity_seconds, Settings)
        }},
        State};
handle_call(
    {request_deadline, RequestRef},
    _From,
    #{requests := Requests, request_deadlines := Deadlines} = State
) ->
    case maps:is_key(RequestRef, Requests) of
        false ->
            {reply, {error, unknown_request}, State};
        true ->
            case maps:find(RequestRef, Deadlines) of
                {ok, Deadline} -> {reply, {ok, Deadline}, State};
                error -> {reply, {error, not_draining}, State}
            end
    end;
handle_call({complete_request, RequestRef, Outcome}, _From, State) when
    is_reference(RequestRef), (Outcome =:= answer orelse Outcome =:= error)
->
    complete_request_call(RequestRef, Outcome, State);
handle_call({complete_request, _RequestRef, _Outcome}, _From, State) ->
    {reply, {error, invalid_outcome}, State};
handle_call({await_drain, OperationId}, From, State) ->
    await_drain_call(OperationId, From, State);
handle_call(watchdog_healthy, _From, State0) ->
    State = refresh_doic_gate(State0),
    {reply, watchdog_health(State), State};
handle_call(attach_doic_gate, {Pid, _}, #{phase := Phase} = State0) when
    Phase =:= starting; Phase =:= ready
->
    State = refresh_doic_gate(State0),
    Gate = maps:get(doic_gate, State),
    case {whereis(opendsc_doic_gate), Gate} of
        {Pid, {Pid, _}} ->
            {reply, ok, State};
        {Pid, disabled} ->
            attach_doic_gate(Pid, State);
        {Pid, unavailable} ->
            attach_doic_gate(Pid, State);
        _ ->
            {reply, {error, unauthorized}, State}
    end;
handle_call(attach_doic_gate, _From, State) ->
    {reply, {error, invalid_transition}, State};
handle_call(mark_doic_ready, {Pid, _}, #{phase := starting, drain := undefined} = State) ->
    case authorized_doic_gate(Pid, State) of
        true -> {reply, ok, State#{phase => ready, reasons => [], progress_at => now_ms()}};
        false -> {reply, {error, unauthorized}, State}
    end;
handle_call(mark_doic_ready, _From, State) ->
    {reply, {error, invalid_transition}, State};
handle_call(block_doic, {Pid, _}, #{phase := Phase} = State) when
    Phase =:= starting; Phase =:= ready
->
    case authorized_doic_gate(Pid, State) of
        true -> {reply, ok, doic_not_ready(State)};
        false -> {reply, {error, unauthorized}, State}
    end;
handle_call(block_doic, _From, State) ->
    {reply, {error, invalid_transition}, State};
handle_call(mark_ready, _From, #{phase := starting, doic_gate := disabled} = State) ->
    {reply, ok, State#{phase => ready, reasons => [], progress_at => now_ms()}};
handle_call(mark_ready, _From, #{phase := starting, reasons := [doic_not_ready]} = State) ->
    {reply, {error, doic_not_ready}, State};
handle_call(mark_ready, _From, #{phase := ready} = State0) ->
    State = refresh_doic_gate(State0),
    case maps:get(phase, State) of
        ready -> {reply, ok, State};
        _ -> {reply, {error, doic_not_ready}, State}
    end;
handle_call(mark_ready, _From, State) ->
    {reply, {error, invalid_transition}, State};
handle_call(mark_startup_failed, _From, #{phase := starting} = State) ->
    {reply, ok, State#{phase => stopped, reasons => [startup_failed]}};
handle_call(mark_startup_failed, _From, State) ->
    {reply, {error, invalid_transition}, State};
handle_call(mark_stopping, _From, #{phase := Phase} = State) when
    Phase =:= starting; Phase =:= ready
->
    {reply, ok, stopping_state(State)};
handle_call(mark_stopping, _From, State) ->
    {reply, ok, State};
handle_call(_Request, _From, State) ->
    {reply, {error, unsupported_request}, State}.

-doc "gen_server handle_cast/2 callback: respond to local alarm synchronization and ignore unsupported messages. Introduced in 0.1.0.".
-spec handle_cast(term(), map()) -> {noreply, map()}.
handle_cast({request_local_alarm_observation, Registry}, #{local_pressure := Active} = State) when
    is_pid(Registry)
->
    case whereis(opendsc_registry) of
        Registry ->
            gen_server:cast(Registry, {
                local_pressure_changed, self(), erlang:unique_integer([monotonic, positive]), Active
            });
        _ ->
            ok
    end,
    {noreply, State};
handle_cast(_Message, State) ->
    {noreply, State}.

-doc "gen_server handle_info/2 callback: preserve lifecycle state for unrelated messages. Introduced in 0.1.0.".
-spec handle_info(term(), map()) -> {noreply, map()}.
handle_info({lifecycle_control, mark_stopping}, State) ->
    {noreply, stopping_state(State)};
handle_info({'DOWN', Monitor, process, Pid, _}, #{doic_gate := {Pid, Monitor}} = State) ->
    {noreply, doic_gate_lost(State)};
handle_info(
    {drain_started, OperationId},
    #{drain := #{operation_id := OperationId, phase := quiescing} = Drain} = State
) ->
    {noreply, State#{drain => Drain#{phase => draining}}};
handle_info({drain_deadline, OperationId}, State) ->
    {noreply, expire_drain(OperationId, State)};
handle_info(_Message, State) ->
    {noreply, State}.

-doc "gen_server terminate/2 callback: stop transient lifecycle state. Introduced in 0.1.0.".
-spec terminate(term(), map()) -> ok.
terminate(_Reason, State) ->
    _ = erlang:unalias(maps:get(control_alias, State)),
    cancel_drain_timer(maps:get(drain, State)),
    ok.

-doc "gen_server code_change/3 callback: preserve transient lifecycle state across code upgrades. Introduced in 0.1.0.".
-spec code_change(term(), map(), term()) -> {ok, map()} | {error, term()}.
code_change(_OldVersion, #{state_version := 3} = State, _Extra) ->
    {ok, State};
code_change(_OldVersion, #{state_version := 2} = State, _Extra) ->
    {ok, State#{state_version => 3, doic_gate => disabled}};
code_change(_OldVersion, #{requests := Requests} = State, _Extra) when is_map(Requests) ->
    case maps:is_key(state_version, State) of
        false ->
            Provider = necto_config_provider:configured_provider(),
            {ok, Settings} = Provider:local_doic_bootstrap(#{}),
            {ok, State#{
                state_version => 3,
                local_doic_settings => Settings,
                local_pressure => false,
                doic_gate => disabled
            }};
        true ->
            {error, unsupported_state_version}
    end;
code_change(_OldVersion, _State, _Extra) ->
    {error, invalid_state}.

attach_doic_gate(Pid, State) ->
    Monitor = monitor(process, Pid),
    {reply, ok, doic_not_ready(State#{doic_gate => {Pid, Monitor}})}.

authorized_doic_gate(Pid, #{doic_gate := {Pid, _}}) ->
    whereis(opendsc_doic_gate) =:= Pid;
authorized_doic_gate(_, _) ->
    false.

doic_not_ready(State) ->
    State#{phase => starting, reasons => [doic_not_ready], progress_at => now_ms()}.

refresh_doic_gate(#{doic_gate := {Pid, Monitor}} = State) ->
    case is_process_alive(Pid) andalso whereis(opendsc_doic_gate) =:= Pid of
        true ->
            State;
        false ->
            demonitor(Monitor, [flush]),
            doic_gate_lost(State)
    end;
refresh_doic_gate(State) ->
    State.

doic_gate_lost(State) ->
    Next = State#{doic_gate => unavailable},
    case maps:get(phase, State) of
        Phase when Phase =:= starting; Phase =:= ready -> doic_not_ready(Next);
        _ -> Next
    end.

call(Request) ->
    call(Request, 5000).

call(Request, Timeout) ->
    case whereis(?MODULE) of
        undefined -> {error, not_started};
        _Pid -> gen_server:call(?MODULE, Request, Timeout)
    end.

valid_release_event(Name, Fields) when is_map(Fields) ->
    Keys = lists:sort(maps:keys(Fields)),
    ExpectedKeys = lists:sort([phase, outcome, from_version, to_version]),
    Keys =:= ExpectedKeys andalso
        valid_release_event_values(Name, Fields) andalso
        valid_release_version(maps:get(from_version, Fields)) andalso
        valid_release_version(maps:get(to_version, Fields));
valid_release_event(_, _) ->
    false.

valid_release_event_values(<<"node.upgrade_started">>, Fields) ->
    maps:get(phase, Fields) =:= upgrade andalso maps:get(outcome, Fields) =:= started;
valid_release_event_values(<<"node.upgrade_completed">>, Fields) ->
    maps:get(phase, Fields) =:= upgrade andalso
        lists:member(maps:get(outcome, Fields), [succeeded, failed]);
valid_release_event_values(<<"node.rollback_performed">>, Fields) ->
    maps:get(phase, Fields) =:= rollback andalso
        lists:member(maps:get(outcome, Fields), [succeeded, failed]);
valid_release_event_values(_, _) ->
    false.

valid_release_version(Version) when is_binary(Version), byte_size(Version) =< 32 ->
    case re:run(Version, "^[0-9]+\\.[0-9]+\\.[0-9]+$", [{capture, none}]) of
        match -> true;
        nomatch -> false
    end;
valid_release_version(_) ->
    false.

begin_drain_call(
    _TimeoutMs,
    _ShutdownDeadline,
    #{drain := #{operation_id := OperationId, deadline := Deadline}} = State
) ->
    {reply, {ok, OperationId, Deadline}, State};
begin_drain_call(TimeoutMs, ShutdownDeadline0, State) ->
    StartedAt = now_ms(),
    OperationId = make_ref(),
    Deadline = StartedAt + TimeoutMs,
    ShutdownDeadline =
        case ShutdownDeadline0 of
            undefined -> Deadline;
            Candidate -> max(Deadline, Candidate)
        end,
    Timer = erlang:send_after(TimeoutMs, self(), {drain_deadline, OperationId}),
    Drain = #{
        operation_id => OperationId,
        phase => quiescing,
        started_at => StartedAt,
        deadline => Deadline,
        shutdown_deadline => ShutdownDeadline,
        outcome => undefined,
        waiters => [],
        timer => Timer,
        pending => [],
        peer_disconnects => []
    },
    Deadlines = maps:from_list([
        {RequestRef, Deadline}
     || RequestRef <- maps:keys(
            maps:get(requests, State)
        )
    ]),
    self() ! {drain_started, OperationId},
    Next = (stopping_state(State))#{
        drain => Drain,
        request_deadlines => Deadlines,
        progress_at => StartedAt
    },
    {reply, {ok, OperationId, Deadline}, Next}.

admit_request_call(
    _RequestRef,
    #{phase := starting, reasons := [doic_not_ready]} = State
) ->
    {reply, {error, quiescing}, State};
admit_request_call(
    RequestRef,
    #{phase := Phase, drain := undefined, requests := Requests} = State
) when Phase =:= starting; Phase =:= ready ->
    {reply, ok, observe_local_pressure(State#{requests => Requests#{RequestRef => true}})};
admit_request_call(_RequestRef, State) ->
    {reply, {error, quiescing}, State}.

complete_request_call(RequestRef, Outcome, #{requests := Requests} = State) ->
    case maps:is_key(RequestRef, Requests) of
        false ->
            {reply, {error, unknown_request}, State};
        true ->
            case answer_after_deadline(RequestRef, Outcome, State) of
                true ->
                    Expired = expire_drain_for_state(State),
                    {reply, {error, deadline_expired}, Expired};
                false ->
                    Next = State#{
                        requests => maps:remove(RequestRef, Requests),
                        request_deadlines => maps:remove(
                            RequestRef, maps:get(request_deadlines, State)
                        ),
                        progress_at => now_ms()
                    },
                    {Reply, Finished} = maybe_finish_drained(observe_local_pressure(Next)),
                    {reply, Reply, Finished}
            end
    end.

observe_local_pressure(
    #{
        requests := Requests,
        local_pressure := Active,
        local_doic_settings := Settings
    } = State
) ->
    Count = map_size(Requests),
    NewActive =
        case maps:get(local_capacity_reference, Settings) of
            undefined ->
                false;
            Capacity when Active ->
                Count * 100 > Capacity * maps:get(local_clear_watermark_percent, Settings);
            Capacity ->
                Count * 100 >= Capacity * maps:get(local_high_watermark_percent, Settings)
        end,
    case NewActive =/= Active of
        true ->
            gen_server:cast(opendsc_registry, {
                local_pressure_changed,
                self(),
                erlang:unique_integer([monotonic, positive]),
                NewActive
            });
        false ->
            ok
    end,
    State#{local_pressure => NewActive}.

answer_after_deadline(_RequestRef, answer, #{drain := #{deadline := Deadline}}) ->
    now_ms() >= Deadline;
answer_after_deadline(_RequestRef, _Outcome, _State) ->
    false.

expire_drain_for_state(#{drain := #{operation_id := OperationId}} = State) ->
    expire_drain(OperationId, State);
expire_drain_for_state(State) ->
    State.

maybe_finish_drained(#{drain := #{outcome := undefined}} = State) ->
    case map_size(maps:get(requests, State)) of
        0 ->
            Next = finish_drained(State),
            {ok, Next};
        _ ->
            {ok, State}
    end;
maybe_finish_drained(#{drain := #{phase := failing_pending} = Drain} = State) ->
    case map_size(maps:get(requests, State)) of
        0 ->
            {ok, State#{drain => Drain#{phase => disconnecting}, progress_at => now_ms()}};
        _ ->
            {ok, State}
    end;
maybe_finish_drained(State) ->
    {ok, State}.

await_drain_call(OperationId, From, #{drain := #{operation_id := OperationId} = Drain} = State) ->
    case maps:get(outcome, Drain) of
        drained ->
            {reply, {ok, drained}, State};
        deadline_expired ->
            {reply, {ok, deadline_expired, maps:get(pending, Drain)}, State};
        undefined ->
            case map_size(maps:get(requests, State)) of
                0 ->
                    Next = finish_drained(State),
                    {reply, {ok, drained}, Next};
                _ ->
                    {noreply, State#{drain => Drain#{waiters => [From | maps:get(waiters, Drain)]}}}
            end
    end;
await_drain_call(_OperationId, _From, State) ->
    {reply, {error, unknown_operation}, State}.

expire_drain(
    OperationId, #{drain := #{operation_id := OperationId, outcome := undefined} = Drain} = State
) ->
    case map_size(maps:get(requests, State)) of
        0 ->
            finish_drained(State);
        _ ->
            Pending = maps:keys(maps:get(requests, State)),
            lists:foreach(
                fun(From) ->
                    gen_server:reply(From, {ok, deadline_expired, Pending})
                end,
                maps:get(waiters, Drain)
            ),
            State#{
                drain => Drain#{
                    phase => failing_pending,
                    outcome => deadline_expired,
                    pending => Pending,
                    waiters => []
                }
            }
    end;
expire_drain(_OperationId, State) ->
    State.

finish_drained(#{drain := Drain} = State) ->
    cancel_drain_timer(Drain),
    lists:foreach(
        fun(From) -> gen_server:reply(From, {ok, drained}) end,
        maps:get(waiters, Drain)
    ),
    State#{
        drain => Drain#{phase => disconnecting, outcome => drained, waiters => []},
        progress_at => now_ms()
    }.

cancel_drain_timer(#{timer := Timer}) ->
    _ = erlang:cancel_timer(Timer),
    ok;
cancel_drain_timer(_) ->
    ok.

stopping_state(#{phase := Phase} = State) when Phase =:= starting; Phase =:= ready ->
    State#{phase => stopping, reasons => [shutting_down], progress_at => now_ms()};
stopping_state(State) ->
    State.

drain_status_map(#{drain := undefined}) ->
    none;
drain_status_map(#{drain := Drain, requests := Requests}) ->
    #{
        operation_id => maps:get(operation_id, Drain),
        phase => maps:get(phase, Drain),
        outcome => maps:get(outcome, Drain),
        started_at => maps:get(started_at, Drain),
        deadline => maps:get(deadline, Drain),
        in_flight => map_size(Requests),
        peer_disconnects => maps:get(peer_disconnects, Drain)
    }.

record_peer_disconnect_call(
    #{
        cause := 2,
        dpr_sent := true,
        dpa := Dpa,
        terminal := Terminal
    } = Observation,
    #{drain := #{phase := disconnecting, peer_disconnects := Disconnects} = Drain} = State
) when
    map_size(Observation) =:= 4,
    (Dpa =:= received orelse Dpa =:= timeout),
    (Terminal =:= joined orelse Terminal =:= timeout)
->
    {reply, ok, State#{drain => Drain#{peer_disconnects => [Observation | Disconnects]}}};
record_peer_disconnect_call(Observation, State) when is_map(Observation) ->
    {reply, {error, invalid_disconnect_observation}, State};
record_peer_disconnect_call(_Observation, State) ->
    {reply, {error, invalid_disconnect_observation}, State}.

finish_shutdown_call(Outcome, #{drain := #{phase := Phase, outcome := Outcome}} = State) when
    Phase =:= complete; Phase =:= failed
->
    {reply, ok, State};
finish_shutdown_call(Outcome, #{drain := #{phase := disconnecting} = Drain} = State) ->
    Phase =
        case Outcome of
            drained -> complete;
            deadline_expired -> complete;
            disconnect_failed -> failed;
            teardown_failed -> failed
        end,
    {reply, ok, State#{drain => Drain#{phase => Phase, outcome => Outcome}}};
finish_shutdown_call(
    Outcome,
    #{drain := #{phase := Phase} = Drain} = State
) when
    (Outcome =:= disconnect_failed orelse Outcome =:= teardown_failed),
    (Phase =:= quiescing orelse Phase =:= draining orelse Phase =:= failing_pending orelse
        Phase =:= disconnecting)
->
    cancel_drain_timer(Drain),
    lists:foreach(
        fun(From) -> gen_server:reply(From, {error, shutdown_failed}) end,
        maps:get(waiters, Drain, [])
    ),
    {reply, ok, State#{drain => Drain#{phase => failed, outcome => Outcome, waiters => []}}};
finish_shutdown_call(_Outcome, State) ->
    {reply, {error, invalid_transition}, State}.

status_map(#{phase := Phase, reasons := Reasons, started_at := StartedAt}) ->
    #{
        liveness => alive,
        readiness => readiness(Phase),
        phase => Phase,
        reasons => Reasons,
        started_at => StartedAt
    }.

readiness(ready) -> ready;
readiness(_) -> not_ready.

watchdog_state() ->
    case whereis(systemd_watchdog) of
        undefined ->
            disabled;
        _Pid ->
            _ = systemd:watchdog(state),
            case watchdog_healthy() of
                true -> healthy;
                false -> unhealthy
            end
    end.

watchdog_health(#{phase := ready}) ->
    true;
watchdog_health(#{phase := starting, reasons := [doic_not_ready], doic_gate := {Pid, _}}) ->
    is_process_alive(Pid);
watchdog_health(
    #{
        phase := stopping,
        drain := #{phase := DrainPhase, shutdown_deadline := ShutdownDeadline}
    }
) when
    DrainPhase =:= quiescing;
    DrainPhase =:= draining;
    DrainPhase =:= failing_pending;
    DrainPhase =:= disconnecting
->
    now_ms() < ShutdownDeadline;
watchdog_health(#{phase := stopping, progress_at := ProgressAt}) ->
    now_ms() - ProgressAt =< ?WATCHDOG_PROGRESS_GRACE_MS;
watchdog_health(_) ->
    false.

now_ms() ->
    erlang:monotonic_time(millisecond).

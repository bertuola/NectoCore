-module(opendsc_config_guard).
-moduledoc """
Watch the configuration authority and fail closed on uncertain warm changes.
The guard owns no configuration writes; its independent enforcer owns the
fatal-stop deadline and survives guard/application teardown.

## Configuration

This module reads no configuration. `start_link/1` receives the service
shutdown budget in milliseconds, derived by the caller from bootstrap settings.
The bound authority updates that budget from the selected and committed configuration.
""".
-behaviour(gen_server).
-export([
    start_link/1,
    bind_authority/1,
    activate/0,
    activate/2,
    set_budget/1,
    arm/2,
    complete/3,
    persisted/1,
    quiesce/0,
    prepare_stop/0,
    fail_closed/2,
    dispatch_allowed/0,
    status/0,
    init/1,
    handle_call/3,
    handle_cast/2,
    handle_info/2,
    terminate/2,
    code_change/3
]).

-define(SERVER, ?MODULE).
-define(ENFORCER, opendsc_config_guard_enforcer).
-define(FATAL_KEY, {?MODULE, fatal}).
-define(CALL_TIMEOUT, 6000).

-doc "Start the registered guard with the positive per-step service shutdown budget. Introduced in 0.1.0. Unreleased F10 addition.".
-spec start_link(pos_integer()) -> {ok, pid()} | {error, term()}.
start_link(Budget) when is_integer(Budget), Budget > 0 ->
    gen_server:start_link({local, ?SERVER}, ?MODULE, Budget, []).

-doc "Bind the configuration authority process exactly once; only that process may arm or settle changes. Introduced in 0.1.0. Unreleased F10 addition.".
-spec bind_authority(pid()) -> ok | {error, term()}.
bind_authority(Pid) when is_pid(Pid) ->
    gen_server:call(?SERVER, {bind_authority, Pid}, ?CALL_TIMEOUT).

-doc "Enable request admission after startup has committed a complete configuration. Introduced in 0.1.0. Unreleased F10 addition.".
-spec activate() -> ok | {error, term()}.
activate() ->
    gen_server:call(?SERVER, activate, ?CALL_TIMEOUT).

-doc "Enable request admission after a publicly confirmed startup and record its active and durable version. Introduced in 0.1.0. Unreleased F10 addition.".
-spec activate(pos_integer(), boolean()) -> ok | {error, term()}.
activate(Version, Persisted) when is_integer(Version), Version > 0, is_boolean(Persisted) ->
    gen_server:call(?SERVER, {activate, Version, Persisted}, ?CALL_TIMEOUT).

-doc "Synchronize the positive shutdown budget with the independent enforcer; only the bound authority may update it, and existing deadlines never move. Introduced in 0.1.0.".
-spec set_budget(pos_integer()) -> ok | {error, term()}.
set_budget(Budget) when is_integer(Budget), Budget > 0 ->
    gen_server:call(?SERVER, {set_budget, Budget}, ?CALL_TIMEOUT).

-doc "Arm the independent fatal deadline before a warm side effect, using its absolute monotonic deadline. Introduced in 0.1.0. Unreleased F10 addition.".
-spec arm(reference(), integer()) -> ok | {error, term()}.
arm(ChangeId, Deadline) ->
    gen_server:call(?SERVER, {arm, ChangeId, Deadline}, ?CALL_TIMEOUT).

-doc "Settle a known terminal warm outcome and record whether its new version is durably persisted. Introduced in 0.1.0. Unreleased F10 addition.".
-spec complete(reference(), pos_integer(), boolean()) -> ok | {error, term()}.
complete(ChangeId, Version, Persisted) ->
    gen_server:call(?SERVER, {complete, ChangeId, Version, Persisted}, ?CALL_TIMEOUT).

-doc "Clear only the matching active version's persistence obligation while unfenced; stale retries cannot clear newer state. Introduced in 0.1.0. Unreleased F10 addition.".
-spec persisted(pos_integer()) -> ok | {error, term()}.
persisted(Version) ->
    gen_server:call(?SERVER, {persisted, Version}, ?CALL_TIMEOUT).

-doc "Quiesce mutation admission after the authority has joined its queued work; an armed transition cannot be disarmed. Introduced in 0.1.0. Unreleased F10 addition.".
-spec quiesce() -> ok | {error, term()}.
quiesce() ->
    gen_server:call(?SERVER, quiesce, ?CALL_TIMEOUT).

-doc "Disarm the independent enforcer after quiescence and known terminal effects; pending persistence remains visible. Introduced in 0.1.0. Unreleased F10 addition.".
-spec prepare_stop() -> ok | {error, term()}.
prepare_stop() ->
    gen_server:call(?SERVER, prepare_stop, ?CALL_TIMEOUT).

-doc "Enter the bounded fatal-stop path for an unknown action outcome or failed restoration. Introduced in 0.1.0. Unreleased F10 addition.".
-spec fail_closed(reference(), atom()) -> ok | {error, term()}.
fail_closed(ChangeId, Reason) when is_reference(ChangeId), is_atom(Reason) ->
    gen_server:call(?SERVER, {fail_closed, ChangeId, Reason}, ?CALL_TIMEOUT).

-doc "Return false until startup activation or whenever the guard has fenced service. Introduced in 0.1.0. Unreleased F10 addition.".
-spec dispatch_allowed() -> boolean().
dispatch_allowed() ->
    case persistent_term:get(?FATAL_KEY, false) of
        true -> false;
        false -> gen_server:call(?SERVER, dispatch_allowed, ?CALL_TIMEOUT)
    end.

-doc "Return bounded lifecycle state without configuration contents or peer data. Introduced in 0.1.0. Unreleased F10 addition.".
-spec status() -> map().
status() ->
    gen_server:call(?SERVER, status, ?CALL_TIMEOUT).

-doc "Start the independent deadline owner before accepting authority calls. Introduced in 0.1.0. Unreleased F10 addition.".
-spec init(pos_integer()) -> {ok, map()} | {stop, term()}.
init(Budget) ->
    case persistent_term:get(?FATAL_KEY, false) of
        true ->
            {stop, guard_lifetime_lost};
        false ->
            case start_enforcer(Budget) of
                {ok, Enforcer, Monitor} ->
                    {ok, #{
                        state_version => 2,
                        budget => Budget,
                        fatal_deadline => undefined,
                        enforcer => Enforcer,
                        enforcer_monitor => Monitor,
                        authority => undefined,
                        authority_monitor => undefined,
                        armed => undefined,
                        armed_deadline => undefined,
                        active_version => undefined,
                        persisted_version => undefined,
                        ready => false,
                        quiescing => false,
                        prepared => false,
                        fenced => false
                    }};
                {error, Reason} ->
                    {stop, Reason}
            end
    end.

-doc "Handle authority lifecycle and serialized guard operations. Introduced in 0.1.0. Unreleased F10 addition.".
-spec handle_call(term(), {pid(), term()}, map()) -> {reply, term(), map()}.
handle_call(
    {bind_authority, Pid},
    {Pid, _},
    #{
        authority := undefined, quiescing := false, fenced := false
    } = State
) ->
    AuthorityMonitor = monitor(process, Pid),
    maps:get(enforcer, State) ! {bind_authority, Pid},
    {reply, ok, State#{authority => Pid, authority_monitor => AuthorityMonitor}};
handle_call({bind_authority, Pid}, {Pid, _}, #{authority := Pid} = State) ->
    {reply, ok, State};
handle_call({bind_authority, _Pid}, _From, State) ->
    {reply, {error, unauthorized_or_already_bound}, State};
handle_call(
    activate,
    {Pid, _},
    #{
        authority := Pid, quiescing := false, fenced := false
    } = State
) when is_pid(Pid) ->
    maps:get(enforcer, State) ! operational,
    {reply, ok, State#{ready => true}};
handle_call(activate, _From, State) ->
    {reply, {error, not_ready}, State};
handle_call(
    {activate, Version, Persisted},
    {Pid, _},
    #{
        authority := Pid,
        active_version := undefined,
        persisted_version := undefined,
        quiescing := false,
        fenced := false
    } = State
) when is_integer(Version), Version > 0, is_boolean(Persisted) ->
    maps:get(enforcer, State) ! operational,
    PersistedVersion =
        case Persisted of
            true -> Version;
            false -> undefined
        end,
    {reply, ok, State#{
        ready => true,
        active_version => Version,
        persisted_version => PersistedVersion
    }};
handle_call({activate, _Version, _Persisted}, _From, State) ->
    {reply, {error, not_ready}, State};
handle_call(
    {set_budget, Budget},
    {Pid, _},
    #{authority := Pid, fenced := false, quiescing := false} = State
) when is_pid(Pid), is_integer(Budget), Budget > 0 ->
    Enforcer = maps:get(enforcer, State),
    Ref = make_ref(),
    Enforcer ! {set_budget, self(), Ref, Budget},
    receive
        {Ref, ok} ->
            {reply, ok, State#{budget => Budget}};
        {Ref, {error, Reason}} ->
            {reply, {error, Reason}, State#{fenced => true}}
    after 1000 ->
        Enforcer ! {fatal, budget_sync_failed},
        {reply, {error, budget_sync_failed}, State#{
            budget => max(Budget, maps:get(budget, State)), fenced => true
        }}
    end;
handle_call({set_budget, _Budget}, _From, State) ->
    {reply, {error, unauthorized_or_fenced}, State};
handle_call(
    {arm, ChangeId, Deadline},
    {Pid, _},
    #{
        authority := Pid, armed := undefined, quiescing := false, fenced := false
    } = State
) ->
    case
        is_reference(ChangeId) andalso is_integer(Deadline) andalso
            Deadline > erlang:monotonic_time(millisecond)
    of
        true ->
            maps:get(enforcer, State) ! {arm, ChangeId, Deadline},
            {reply, ok, State#{armed => ChangeId, armed_deadline => Deadline}};
        false ->
            {reply, {error, invalid_deadline_or_change}, State}
    end;
handle_call({arm, _ChangeId, _Deadline}, _From, State) ->
    {reply, {error, not_armed}, State};
handle_call(
    {complete, ChangeId, Version, Persisted},
    {Pid, _},
    #{
        authority := Pid, armed := ChangeId, armed_deadline := Deadline, fenced := false
    } = State
) when is_integer(Version), Version > 0, is_boolean(Persisted) ->
    case erlang:monotonic_time(millisecond) < Deadline of
        true ->
            maps:get(enforcer, State) ! {complete, ChangeId},
            PersistedVersion =
                case Persisted of
                    true -> Version;
                    false -> maps:get(persisted_version, State)
                end,
            {reply, ok, State#{
                armed => undefined,
                armed_deadline => undefined,
                active_version => Version,
                persisted_version => PersistedVersion
            }};
        false ->
            maps:get(enforcer, State) ! {fatal, warm_deadline_expired},
            {reply, {error, warm_deadline_expired}, State#{fenced => true}}
    end;
handle_call({complete, _ChangeId, _Version, _Persisted}, _From, State) ->
    {reply, {error, unknown_or_nonterminal_change}, State};
handle_call(
    {persisted, Version},
    {Pid, _},
    #{
        authority := Pid, active_version := Version, fenced := false
    } = State
) when is_integer(Version), Version > 0 ->
    {reply, ok, State#{persisted_version => Version}};
handle_call(
    {persisted, Version},
    {Pid, _},
    #{authority := Pid, active_version := Version, fenced := true} = State
) ->
    {reply, {error, guard_fenced}, State};
handle_call({persisted, _Version}, _From, State) ->
    {reply, {error, stale_persistence}, State};
handle_call(quiesce, {Pid, _}, #{authority := Pid, armed := undefined} = State) ->
    {reply, ok, State#{quiescing => true}};
handle_call(quiesce, {Pid, _}, #{authority := Pid} = State) ->
    {reply, {error, change_in_progress}, State};
handle_call(quiesce, _From, State) ->
    {reply, {error, unauthorized}, State};
handle_call(prepare_stop, _From, #{quiescing := true, armed := undefined} = State) ->
    case disarm_enforcer(State) of
        {ok, State1} -> {reply, ok, State1#{prepared => true}};
        {error, Reason} -> {reply, {error, Reason}, State}
    end;
handle_call(prepare_stop, _From, State) ->
    {reply, {error, not_quiesced_or_change_in_progress}, State};
handle_call(
    {fail_closed, ChangeId, Reason},
    {Pid, _},
    #{
        authority := Pid, armed := ChangeId, fenced := false
    } = State
) ->
    maps:get(enforcer, State) ! {fatal, Reason},
    {reply, ok, State#{fenced => true}};
handle_call({fail_closed, _ChangeId, _Reason}, _From, State) ->
    {reply, {error, unknown_or_nonterminal_change}, State};
handle_call(dispatch_allowed, _From, State) ->
    {reply,
        maps:get(ready, State) andalso not maps:get(fenced, State) andalso
            not maps:get(quiescing, State),
        State};
handle_call(status, _From, State) ->
    Public = maps:with(
        [armed, active_version, persisted_version, ready, quiescing, prepared, fenced, budget],
        State
    ),
    {reply, Public, State};
handle_call(_Request, _From, State) ->
    {reply, {error, unsupported_request}, State}.

-doc "Ignore casts; guard control is synchronous so callers know when admission changes. Introduced in 0.1.0. Unreleased F10 addition.".
-spec handle_cast(term(), map()) -> {noreply, map()}.
handle_cast(_Request, State) ->
    {noreply, State}.

-doc "Fence on enforcer loss; operational authority or enforcer loss begins fatal shutdown, while prepared shutdown is exempt. Introduced in 0.1.0. Unreleased F10 addition.".
-spec handle_info(term(), map()) -> {noreply, map()}.
handle_info({fatal_started, Enforcer, Deadline}, #{enforcer := Enforcer} = State) ->
    {noreply, State#{fatal_deadline => Deadline, fenced => true}};
handle_info(
    {'DOWN', Monitor, process, Pid, _Reason},
    #{
        authority_monitor := Monitor, authority := Pid, prepared := true
    } = State
) ->
    {noreply, State#{authority => undefined, authority_monitor => undefined}};
handle_info(
    {'DOWN', Monitor, process, Pid, _Reason},
    #{
        authority_monitor := Monitor,
        authority := Pid,
        ready := false
    } = State
) ->
    {noreply, State#{authority => undefined, authority_monitor => undefined}};
handle_info(
    {'DOWN', Monitor, process, Pid, Reason},
    #{
        authority_monitor := Monitor, authority := Pid
    } = State
) ->
    maps:get(enforcer, State) ! {fatal, {authority_down, Reason}},
    {noreply, State#{fenced => true}};
handle_info(
    {'DOWN', Monitor, process, _Pid, normal},
    #{
        enforcer_monitor := Monitor, prepared := true
    } = State
) ->
    {noreply, State#{enforcer => undefined, enforcer_monitor => undefined}};
handle_info(
    {'DOWN', Monitor, process, _Pid, _Reason},
    #{enforcer_monitor := Monitor, ready := false} = State
) ->
    {noreply, State#{enforcer => undefined, enforcer_monitor => undefined, fenced => true}};
handle_info(
    {'DOWN', Monitor, process, Pid, Reason},
    #{
        enforcer_monitor := Monitor, enforcer := Pid
    } = State
) ->
    persistent_term:put(?FATAL_KEY, true),
    spawn_emergency_fatal(State, Reason),
    {noreply, State#{enforcer => undefined, enforcer_monitor => undefined, fenced => true}};
handle_info(_Info, State) ->
    {noreply, State}.

-doc "Keep the independent enforcer alive for unexpected shutdown and disarm it only after prepare_stop/0. Introduced in 0.1.0. Unreleased F10 addition.".
-spec terminate(term(), map()) -> ok.
terminate(_Reason, #{prepared := true}) ->
    ok;
terminate(_Reason, _State) ->
    ok.

-doc "Preserve guard state across code upgrades. Introduced in 0.1.0. Unreleased F10 addition.".
-spec code_change(term(), map(), term()) -> {ok, map()} | {error, term()}.
code_change(_OldVersion, #{state_version := 2} = State, _Extra) ->
    {ok, State};
code_change(_OldVersion, #{state_version := 1} = State, _Extra) ->
    {ok, State#{state_version => 2, fatal_deadline => undefined}};
code_change(_OldVersion, #{state_version := Version}, _Extra) ->
    {error, {unsupported_state_version, Version}};
code_change(_OldVersion, State, _Extra) ->
    {ok, State#{state_version => 2, fatal_deadline => undefined}}.

start_enforcer(Budget) ->
    case whereis(?ENFORCER) of
        undefined ->
            Guard = self(),
            {Pid, Monitor} = spawn_monitor(fun() -> enforcer_start(Guard, Budget) end),
            receive
                {enforcer_ready, Pid} ->
                    {ok, Pid, Monitor};
                {'DOWN', Monitor, process, Pid, Reason} ->
                    {error, {enforcer_start_failed, Reason}}
            after 1000 ->
                exit(Pid, kill),
                {error, enforcer_start_timeout}
            end;
        _ ->
            {error, guard_lifetime_lost}
    end.

enforcer_start(Guard, Budget) ->
    case {whereis(?ENFORCER), whereis(init)} of
        {undefined, Init} when is_pid(Init) ->
            true = group_leader(Init, self()),
            true = register(?ENFORCER, self()),
            GuardMonitor = monitor(process, Guard),
            Guard ! {enforcer_ready, self()},
            enforcer_loop(#{
                budget => Budget,
                guard => Guard,
                guard_monitor => GuardMonitor,
                authority => undefined,
                authority_monitor => undefined,
                armed => undefined,
                warm_timer => undefined,
                operational => false
            });
        _ ->
            exit(guard_lifetime_lost)
    end.

enforcer_loop(
    #{
        armed := Armed,
        guard_monitor := GuardMonitor,
        authority_monitor := AuthorityMonitor
    } = State
) ->
    receive
        {set_budget, Guard, Ref, Budget} when Guard =:= map_get(guard, State) ->
            Guard ! {Ref, ok},
            enforcer_loop(State#{budget => Budget});
        {bind_authority, Pid} when is_pid(Pid) ->
            case maps:get(authority, State) of
                undefined ->
                    Monitor = monitor(process, Pid),
                    enforcer_loop(State#{authority => Pid, authority_monitor => Monitor});
                Pid ->
                    enforcer_loop(State);
                _ ->
                    fatal(State, authority_lifetime_lost)
            end;
        {arm, ChangeId, Deadline} ->
            Delay = max(0, Deadline - erlang:monotonic_time(millisecond)),
            Timer = erlang:send_after(Delay, self(), {warm_deadline, ChangeId}),
            enforcer_loop(State#{armed => ChangeId, warm_timer => Timer});
        {complete, ChangeId} when Armed =:= ChangeId ->
            cancel_timer(maps:get(warm_timer, State)),
            enforcer_loop(State#{armed => undefined, warm_timer => undefined});
        operational ->
            enforcer_loop(State#{operational => true});
        {fatal, Reason} ->
            fatal(State, Reason);
        {warm_deadline, ChangeId} when Armed =:= ChangeId ->
            fatal(State, warm_deadline_expired);
        {clean_stop, Caller, Ref} when Armed =:= undefined ->
            demonitor_optional(maps:get(guard_monitor, State)),
            demonitor_optional(maps:get(authority_monitor, State)),
            Caller ! {Ref, ok};
        {clean_stop, Caller, Ref} ->
            Caller ! {Ref, {error, change_in_progress}},
            enforcer_loop(State);
        {'DOWN', GuardMonitor, process, _Pid, Reason} ->
            case maps:get(operational, State) of
                true -> fatal(State, {guard_down, Reason});
                false -> ok
            end;
        {'DOWN', AuthorityMonitor, process, _Pid, Reason} ->
            case maps:get(operational, State) of
                true ->
                    fatal(State, {authority_down, Reason});
                false ->
                    enforcer_loop(State#{authority => undefined, authority_monitor => undefined})
            end;
        _ ->
            enforcer_loop(State)
    end.

disarm_enforcer(#{enforcer := Enforcer, enforcer_monitor := Monitor, budget := Budget} = State) when
    is_pid(Enforcer), is_reference(Monitor)
->
    Ref = make_ref(),
    Enforcer ! {clean_stop, self(), Ref},
    receive
        {Ref, ok} ->
            demonitor(Monitor, [flush]),
            {ok, State#{enforcer => undefined, enforcer_monitor => undefined}};
        {Ref, {error, Reason}} ->
            {error, Reason};
        {'DOWN', Monitor, process, Enforcer, normal} ->
            {ok, State#{enforcer => undefined, enforcer_monitor => undefined}};
        {'DOWN', Monitor, process, Enforcer, Reason} ->
            {error, {enforcer_down, Reason}}
    after Budget ->
        {error, enforcer_stop_timeout}
    end;
disarm_enforcer(_State) ->
    {error, enforcer_unavailable}.

fatal(State, Reason) ->
    persistent_term:put(?FATAL_KEY, true),
    Started = erlang:monotonic_time(millisecond),
    Deadline =
        case maps:get(fatal_deadline, State, undefined) of
            undefined -> Started + maps:get(budget, State) + 1000;
            Established -> Established
        end,
    maps:get(guard, State) ! {fatal_started, self(), Deadline},
    erlang:display(f10_fatal),
    _ = fence_authority(maps:get(authority, State), Reason),
    _ = erlang:send_after(max(0, Deadline - erlang:monotonic_time(millisecond)), self(), hard_exit),
    %% Keep the deadline owner responsive while OTP drains applications.
    _ = spawn(fun() -> init:stop(1) end),
    fatal_wait(Started).

fatal_wait(Started) ->
    receive
        {set_budget, Caller, Ref, _Budget} ->
            Caller ! {Ref, {error, guard_fenced}},
            fatal_wait(Started);
        hard_exit ->
            erlang:display({f10_hard_exit, erlang:monotonic_time(millisecond) - Started}),
            erlang:halt(73);
        _ ->
            fatal_wait(Started)
    end.

spawn_emergency_fatal(State, Reason) ->
    Guard = self(),
    spawn(fun() ->
        case whereis(init) of
            Init when is_pid(Init) -> true = group_leader(Init, self());
            _ -> ok
        end,
        true = register(?ENFORCER, self()),
        fatal(State#{guard => Guard}, {enforcer_down, Reason})
    end),
    ok.

fence_authority(Pid, Reason) when is_pid(Pid) ->
    Pid ! {opendsc_config_guard, fence, bounded_reason(Reason)};
fence_authority(_, _) ->
    ok.

bounded_reason(Reason) when is_atom(Reason) -> Reason;
bounded_reason(_) -> unknown_failure.

cancel_timer(undefined) ->
    ok;
cancel_timer(Ref) ->
    _ = erlang:cancel_timer(Ref),
    ok.

demonitor_optional(undefined) ->
    ok;
demonitor_optional(Ref) ->
    demonitor(Ref, [flush]).

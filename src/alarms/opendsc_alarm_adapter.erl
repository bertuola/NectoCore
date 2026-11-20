-module(opendsc_alarm_adapter).
-moduledoc <<
    "Monitor a SASL alarm forwarding handler without replacing the default handler.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration.\n"
>>.
-behaviour(gen_server).
-define(DEFAULT_HANDLER_CHECK_MS, 1000).
-export([start_link/2]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).

-doc "Start a linked monitor for the event manager and forwarding handler. Introduced in F5 (unreleased).".
-spec start_link(atom(), pid() | atom()) -> {ok, pid()} | {error, term()}.
start_link(EventManager, Owner) ->
    gen_server:start_link(?MODULE, {EventManager, Owner}, []).

-doc "Initialize the SASL alarm adapter. Introduced in F5 (unreleased).".
init({EventManager, OwnerName}) when is_atom(OwnerName) ->
    case whereis(OwnerName) of
        undefined -> {stop, alarm_store_unavailable};
        Owner -> init({EventManager, Owner, true})
    end;
init({EventManager, Owner}) when is_pid(Owner) ->
    init({EventManager, Owner, false});
init({EventManager, Owner, Synchronous}) when is_pid(Owner) ->
    case ensure_initial_default(EventManager, Owner, Synchronous) of
        ok -> init_handler(EventManager, Owner, Synchronous);
        {error, Reason} -> {stop, Reason}
    end.

init_handler(EventManager, Owner, Synchronous) ->
    %% add_sup_handler links to the event manager; let the monitor drive recovery.
    process_flag(trap_exit, true),
    case install(EventManager, Owner) of
        {ok, Pid, Ref} ->
            case reconcile(Owner, Synchronous) of
                ok ->
                    Timer = schedule_default_check(Synchronous),
                    {ok, #{
                        event_manager => EventManager,
                        owner => Owner,
                        pid => Pid,
                        monitor => Ref,
                        synchronous => Synchronous,
                        default_lost => false,
                        default_timer => Timer
                    }};
                {error, Reason} ->
                    erlang:demonitor(Ref, [flush]),
                    _ = safe_event_call(fun() ->
                        gen_event:delete_handler(Pid, opendsc_alarm_handler, [])
                    end),
                    {stop, {reconciliation_failed, Reason}}
            end;
        {error, Reason} ->
            {stop, Reason}
    end.

ensure_initial_default(_, _, false) ->
    ok;
ensure_initial_default(Manager, Owner, true) ->
    case whereis(Manager) of
        undefined ->
            {error, event_manager_unavailable};
        Pid ->
            case safe_event_call(fun() -> gen_event:which_handlers(Pid) end) of
                Handlers when is_list(Handlers) ->
                    case lists:member(alarm_handler, Handlers) of
                        true ->
                            ok;
                        false ->
                            emit_default_loss(),
                            safe_event_call(fun() ->
                                gen_server:call(Owner, restore_default_handler)
                            end)
                    end;
                {error, _} = Error ->
                    Error
            end
    end.

-doc "Handle a synchronous request to the SASL alarm adapter. Introduced in F5 (unreleased).".
handle_call(_, _, State) -> {reply, {error, unsupported}, State}.

-doc "Handle an asynchronous notification to the SASL alarm adapter. Introduced in F5 (unreleased).".
handle_cast(_, State) -> {noreply, State}.

-doc "Handle an ordinary message delivered to the SASL alarm adapter. Introduced in F5 (unreleased).".
handle_info({'DOWN', Ref, process, _, _}, #{monitor := Ref} = State) ->
    lost(State);
handle_info(
    {timeout, Ref, check_default_handler},
    #{synchronous := true, default_timer := Ref} = State
) when is_reference(Ref) ->
    Next = check_default_handler(State),
    {noreply, Next#{default_timer => schedule_default_check(true)}};
handle_info({gen_event_EXIT, opendsc_alarm_handler, _}, #{monitor := Ref} = State) when
    is_reference(Ref)
->
    erlang:demonitor(Ref, [flush]),
    lost(State);
handle_info(reinstall, #{event_manager := Manager, owner := Owner, synchronous := Sync} = State) ->
    case install(Manager, Owner) of
        {ok, Pid, Ref} ->
            case reconcile(Owner, Sync) of
                ok ->
                    {noreply, State#{pid => Pid, monitor => Ref}};
                {error, _} ->
                    erlang:demonitor(Ref, [flush]),
                    _ = safe_event_call(fun() ->
                        gen_event:delete_handler(Pid, opendsc_alarm_handler, [])
                    end),
                    _ = erlang:send_after(1000, self(), reinstall),
                    {noreply, State}
            end;
        {error, _} ->
            _ = erlang:send_after(1000, self(), reinstall),
            {noreply, State}
    end;
handle_info(_, State) ->
    {noreply, State}.

-doc "Terminate the SASL alarm adapter. Introduced in F5 (unreleased).".
terminate(_, #{pid := Pid}) when is_pid(Pid) ->
    _ = safe_event_call(fun() -> gen_event:delete_handler(Pid, opendsc_alarm_handler, []) end),
    ok;
terminate(_, _) ->
    ok.

-doc "Preserve the SASL alarm adapter state during a code change. Introduced in F5 (unreleased).".
code_change(_, State, _) -> {ok, State}.

reconcile(Owner, true) ->
    safe_event_call(fun() -> gen_server:call(Owner, reconcile_markers) end);
reconcile(Owner, false) ->
    gen_server:cast(Owner, reconcile_markers),
    ok.

install(Manager, Owner) ->
    case whereis(Manager) of
        undefined ->
            {error, event_manager_unavailable};
        Pid ->
            Ref = erlang:monitor(process, Pid),
            case safe_event_call(fun() -> install_handler(Pid, Owner) end) of
                ok ->
                    {ok, Pid, Ref};
                Error ->
                    erlang:demonitor(Ref, [flush]),
                    {error, {alarm_handler_install_failed, Error}}
            end
    end.

install_handler(Pid, Owner) ->
    case gen_event:add_sup_handler(Pid, opendsc_alarm_handler, {mirror, Owner}) of
        ok ->
            case gen_event:call(Pid, alarm_handler, get_alarms) of
                Alarms when is_list(Alarms) ->
                    case gen_event:call(Pid, opendsc_alarm_handler, {initial_alarms, Alarms}) of
                        ok ->
                            ok;
                        Error ->
                            _ = gen_event:delete_handler(Pid, opendsc_alarm_handler, []),
                            {error, {handoff_failed, Error}}
                    end;
                Error ->
                    _ = gen_event:delete_handler(Pid, opendsc_alarm_handler, []),
                    {error, {snapshot_failed, Error}}
            end;
        Error ->
            Error
    end.

lost(State) ->
    opendsc_log:emit(<<"diameter.integration.error">>, #{reason => alarm_handler_lost}),
    _ = erlang:send_after(100, self(), reinstall),
    {noreply, State#{pid => undefined, monitor => undefined}}.

schedule_default_check(true) ->
    erlang:start_timer(?DEFAULT_HANDLER_CHECK_MS, self(), check_default_handler);
schedule_default_check(false) ->
    undefined.

check_default_handler(#{event_manager := Manager, owner := Owner, default_lost := Lost} = State) ->
    case whereis(Manager) of
        undefined ->
            State;
        Pid ->
            case safe_event_call(fun() -> gen_event:which_handlers(Pid) end) of
                Handlers when is_list(Handlers) ->
                    case lists:member(alarm_handler, Handlers) andalso not Lost of
                        true ->
                            State;
                        false ->
                            case Lost of
                                false ->
                                    emit_default_loss();
                                true ->
                                    ok
                            end,
                            case
                                safe_event_call(fun() ->
                                    gen_server:call(Owner, restore_default_handler)
                                end)
                            of
                                ok -> State#{default_lost => false};
                                {error, _} -> State#{default_lost => true}
                            end
                    end;
                {error, _} ->
                    State
            end
    end.

emit_default_loss() ->
    opendsc_log:emit(<<"diameter.integration.error">>, #{
        reason => alarm_handler_lost,
        reason_detail => unrelated_sasl_state_unrecoverable
    }).

safe_event_call(Fun) ->
    try
        Fun()
    catch
        exit:{noproc, _} -> {error, unavailable};
        exit:{normal, _} -> {error, unavailable};
        exit:{shutdown, _} -> {error, unavailable};
        exit:{{shutdown, _}, _} -> {error, unavailable};
        exit:{timeout, _} -> {error, unavailable}
    end.

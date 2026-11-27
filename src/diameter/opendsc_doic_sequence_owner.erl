-module(opendsc_doic_sequence_owner).
-moduledoc """
Serialize authority-first DOIC sequence reservations under a local writer lock.

Startup compares the complete existing ledger with the live authority; it does
not provision a ledger, verify infrastructure fencing, authenticate the
authority's identity binding, or authorize Diameter traffic. A supervising
service gate must independently establish those prerequisites and fence
traffic whenever this process exits or returns an uncertain outcome.

## Configuration

This module reads no configuration.
The caller supplies the protected state directory, release root, validated
authority settings, and canonical Diameter identity.
""".
-behaviour(gen_server).

-export([start_link/4, reserve/3]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3, format_status/1]).

-define(CALL_TIMEOUT_MS, 35000).

-doc """
Acquire the local writer lock and compare the existing ledger with a live
authority vector. Success alone does not establish authority compliance or
fencing. Introduced in 0.1.0.
""".
-spec start_link(file:filename_all(), file:filename_all(), map(), binary()) ->
    {ok, pid()} | {error, term()}.
start_link(Directory, Release, Settings, Identity) ->
    gen_server:start_link(?MODULE, {Directory, Release, Settings, Identity}, []).

-doc """
Reserve and durably publish the next sequence. After authority uncertainty,
only the same application and operation identifier may be retried. Local
commit uncertainty or a caller timeout requires reconciliation before further
reservations. This does not authorize report emission. Introduced in 0.1.0.
""".
-spec reserve(pid(), non_neg_integer(), binary()) ->
    {ok, non_neg_integer()} | {error, term()}.
reserve(Pid, Application, OperationId) ->
    Deadline = erlang:monotonic_time(millisecond) + ?CALL_TIMEOUT_MS,
    try gen_server:call(Pid, {reserve, Application, OperationId, Deadline}, ?CALL_TIMEOUT_MS) of
        Result -> Result
    catch
        exit:{Reason, {gen_server, call, _}} -> {error, {uncertain, Reason}}
    end.

-doc "gen_server init/1 callback: acquire the lock and compare the existing ledger. Introduced in 0.1.0.".
-spec init(term()) -> {ok, map()} | {stop, term()}.
init({Directory, Release, Settings, Identity}) ->
    case opendsc_doic_lock:start_link(Directory, Release) of
        {ok, Lock} ->
            Guard = spawn_link(fun() -> guard_lock(Lock) end),
            case opendsc_doic_startup:compare_live_ledger(Directory, Release, Settings, Identity) of
                {ok, _Ledger, Store} ->
                    case opendsc_doic_lock:check(Lock) of
                        ok ->
                            {ok, #{
                                state_version => 1,
                                lock => Lock,
                                lock_monitor => monitor(process, Lock),
                                lock_guard => Guard,
                                settings => Settings,
                                store => Store,
                                pending => none
                            }};
                        {error, Reason} ->
                            stop_guard(Guard),
                            stop_lock(Lock),
                            {stop, {lock_unavailable, Reason}}
                    end;
                {error, Reason} ->
                    stop_guard(Guard),
                    stop_lock(Lock),
                    {stop, Reason}
            end;
        {error, Reason} ->
            {stop, Reason}
    end.

-doc "gen_server handle_call/3 callback: serialize reservations and uncertainty. Introduced in 0.1.0.".
-spec handle_call(term(), gen_server:from(), map()) -> {reply, term(), map()}.
handle_call({reserve, Application, OperationId, Deadline}, {Caller, _}, State) ->
    case {live_caller(Caller, Deadline), permitted(Application, OperationId, State)} of
        {false, _} ->
            {reply, {error, expired}, State};
        {true, false} ->
            {reply, {error, reconciliation_required}, State};
        {true, true} ->
            reserve_locked(Application, OperationId, Caller, Deadline, State)
    end.

permitted(_, _, #{pending := none}) -> true;
permitted(Application, OperationId, #{pending := {retry, Application, OperationId}}) -> true;
permitted(_, _, _) -> false.

reserve_locked(Application, OperationId, Caller, Deadline, #{lock := Lock} = State) ->
    case opendsc_doic_lock:check(Lock) of
        ok ->
            Result = opendsc_doic_reservation:reserve(
                maps:get(settings, State), maps:get(store, State), Application, OperationId
            ),
            finish_reservation(Result, Application, OperationId, Caller, Deadline, State);
        {error, Reason} ->
            {reply, {error, {lock_unavailable, Reason}}, State#{pending => blocked}}
    end.

finish_reservation(Result, Application, OperationId, Caller, Deadline, #{lock := Lock} = State) ->
    case {live_caller(Caller, Deadline), opendsc_doic_lock:check(Lock)} of
        {true, ok} ->
            record_reservation(Result, Application, OperationId, State);
        _ ->
            {reply, {error, {uncertain, reservation_outcome}}, State#{pending => blocked}}
    end.

record_reservation({ok, Sequence, Store}, _, _, State) ->
    {reply, {ok, Sequence}, State#{store => Store, pending => none}};
record_reservation({error, {reservation_uncertain, _}} = Error, Application, OperationId, State) ->
    {reply, Error, State#{pending => {retry, Application, OperationId}}};
record_reservation({error, {local_commit_uncertain, _}} = Error, _, _, State) ->
    {reply, Error, State#{pending => blocked}};
record_reservation({error, sequence_exhausted} = Error, _, _, State) ->
    {reply, Error, State#{pending => blocked}};
record_reservation({error, generation_exhausted} = Error, _, _, State) ->
    {reply, Error, State#{pending => blocked}};
record_reservation({error, _} = Error, _, _, State) ->
    {reply, Error, State}.

live_caller(Caller, Deadline) ->
    is_pid(Caller) andalso node(Caller) =:= node() andalso is_integer(Deadline) andalso
        is_process_alive(Caller) andalso erlang:monotonic_time(millisecond) < Deadline.

-doc "gen_server handle_cast/2 callback. Introduced in 0.1.0.".
-spec handle_cast(term(), map()) -> {noreply, map()}.
handle_cast(_Message, State) ->
    {noreply, State}.

-doc "gen_server handle_info/2 callback. Introduced in 0.1.0.".
-spec handle_info(term(), map()) -> {noreply, map()} | {stop, term(), map()}.
handle_info({'DOWN', Monitor, process, Lock, Reason}, #{
    lock := Lock, lock_monitor := Monitor
} = State) ->
    {stop, {lock_lost, Reason}, State};
handle_info(_Message, State) ->
    {noreply, State}.

-doc "gen_server terminate/2 callback: release the local writer lock. Introduced in 0.1.0.".
-spec terminate(term(), map()) -> ok.
terminate(_Reason, #{lock := Lock, lock_guard := Guard}) ->
    stop_guard(Guard),
    stop_lock(Lock).

guard_lock(Lock) ->
    Monitor = monitor(process, Lock),
    receive
        {'DOWN', Monitor, process, Lock, Reason} -> exit({lock_lost, Reason})
    end.

stop_guard(Guard) ->
    unlink(Guard),
    exit(Guard, shutdown),
    ok.

stop_lock(Lock) ->
    try gen_server:stop(Lock) of
        ok -> ok
    catch
        exit:noproc -> ok;
        exit:normal -> ok;
        exit:{noproc, _} -> ok;
        exit:{normal, _} -> ok
    end.

-doc "gen_server code_change/3 callback: retain versioned reservation state. Introduced in 0.1.0.".
-spec code_change(term(), map(), term()) -> {ok, map()} | {error, term()}.
code_change(_OldVersion, #{state_version := 1} = State, _Extra) ->
    {ok, State};
code_change(_OldVersion, _State, _Extra) ->
    {error, unsupported_state_version}.

-doc "Redact ledger, credentials and reservation details from status and crash reports. Introduced in 0.1.0.".
-spec format_status(map()) -> map().
format_status(#{state := State} = Status) ->
    Pending =
        case maps:get(pending, State) of
            none -> none;
            blocked -> blocked;
            {retry, _, _} -> retry
        end,
    (maps:with([status, parent, module], Status))#{
        state => #{state_version => maps:get(state_version, State), pending => Pending},
        message => redacted,
        reason => redacted,
        log => []
    }.

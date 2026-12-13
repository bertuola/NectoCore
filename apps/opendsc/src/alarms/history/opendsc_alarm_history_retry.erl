-module(opendsc_alarm_history_retry).
-moduledoc <<
    "Track a bounded history retry queue and one uncertain in-flight operation.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration. The caller supplies the capacity and durable sequence.\n"
>>.
-export([new/2, enqueue/2, next/1, uncertain/1, resolve/2]).
-define(MAX_SEQUENCE, 16#FFFFFFFFFFFFFFFF).

-doc "Create retry state at the last known durable sequence. Introduced in F5 (unreleased).".
-spec new(term(), term()) -> {ok, map()} | {error, invalid_limit | invalid_sequence}.
new(Limit, Last) when
    Last =:= undefined;
    is_integer(Last), Last >= 0, Last =< ?MAX_SEQUENCE
->
    case opendsc_alarm_history_pending:new(Limit) of
        {ok, Queue} -> {ok, #{queue => Queue, last => Last, inflight => none}};
        {error, _} = Error -> Error
    end;
new(_, _) ->
    {error, invalid_sequence}.

-doc "Queue a transition and return any evicted transition for explicit logging. Introduced in F5 (unreleased).".
-spec enqueue(map(), term()) ->
    {ok, map(), none | {dropped, term()}}.
enqueue(#{queue := Queue} = State, Record) ->
    case opendsc_alarm_history_pending:push_with_evicted(Queue, Record) of
        {ok, Next, Dropped} -> {ok, State#{queue => Next}, Dropped};
        {error, _} = Error -> Error
    end.

-doc "Select the next append, gap or reconciliation; never overtake an in-flight operation. Introduced in F5 (unreleased).".
-spec next(map()) -> empty | busy | {term(), map()} | {error, sequence_exhausted}.
next(#{inflight := none, queue := Queue, last := Last} = State) ->
    case opendsc_alarm_history_pending:take(Queue) of
        empty ->
            empty;
        {Operation, Rest} ->
            case opendsc_alarm_history_pending:assign(Last, Operation) of
                {ok, Sequence, Command} ->
                    {Command, State#{
                        queue => Rest,
                        inflight => #{sequence => Sequence, command => Command, status => running}
                    }};
                {error, sequence_exhausted} = Error ->
                    Error
            end
    end;
next(#{inflight := #{status := running}}) ->
    busy;
next(#{inflight := #{status := reconciling}}) ->
    busy;
next(#{inflight := #{status := ready, command := Command} = Inflight} = State) ->
    {Command, State#{inflight => Inflight#{status => running}}};
next(
    #{inflight := #{status := uncertain, command := Command, sequence := Sequence} = Inflight} =
        State
) ->
    Reconcile =
        case Command of
            {append, Record} -> {reconcile_append, Sequence, Record};
            {gap, From, Until} -> {reconcile_gap, From, Until}
        end,
    {Reconcile, State#{inflight => Inflight#{status => reconciling}}}.

-doc "Mark an interrupted operation uncertain for reconciliation after worker exit. Introduced in F5 (unreleased).".
-spec uncertain(map()) -> map().
uncertain(#{inflight := none} = State) ->
    State;
uncertain(#{inflight := Inflight} = State) ->
    State#{inflight => Inflight#{status => uncertain}}.

-doc "Resolve a successful write or reconciliation without losing the in-flight operation on invalid results. Introduced in F5 (unreleased).".
-spec resolve(map(), term()) -> {ok, map()} | {error, unexpected_result}.
resolve(#{inflight := #{status := reconciling} = Inflight} = State, {ok, not_written}) ->
    {ok, State#{inflight => Inflight#{status => ready}}};
resolve(
    #{inflight := #{status := reconciling, sequence := Sequence}} = State, {ok, already_durable}
) ->
    {ok, State#{last => Sequence, inflight => none}};
resolve(
    #{inflight := #{status := running, sequence := Sequence, command := {append, _}}} = State,
    {ok, Sequence}
) ->
    {ok, State#{last => Sequence, inflight => none}};
resolve(
    #{inflight := #{status := running, sequence := Sequence, command := {gap, _, _}}} = State, ok
) ->
    {ok, State#{last => Sequence, inflight => none}};
resolve(_, _) ->
    {error, unexpected_result}.

-module(opendsc_alarm_history_pending).
-moduledoc <<
    "Bound an outage retry queue and account for oldest-first evictions.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration. The validated capacity is supplied by the caller.\n"
>>.
-export([new/1, push/2, push_with_evicted/2, take/1, assign/2]).
-define(MAX_SEQUENCE, 16#FFFFFFFFFFFFFFFF).

-doc "Create an empty pending queue with a bounded transition capacity. Introduced in F5 (unreleased).".
-spec new(term()) -> {ok, map()} | {error, invalid_limit}.
new(Limit) when is_integer(Limit), Limit >= 1, Limit =< 100000 ->
    {ok, #{limit => Limit, items => queue:new(), lost => 0}};
new(_) ->
    {error, invalid_limit}.

-doc "Enqueue one transition, reporting an oldest-first eviction explicitly. Introduced in F5 (unreleased).".
-spec push(map(), term()) -> {ok, map(), none | dropped} | {error, sequence_exhausted}.
push(State, Record) ->
    case push_with_evicted(State, Record) of
        {ok, Next, {dropped, _}} -> {ok, Next, dropped};
        Result -> Result
    end.

-doc "Enqueue a transition and return an evicted record to its caller for explicit logging. Introduced in F5 (unreleased).".
-spec push_with_evicted(map(), term()) ->
    {ok, map(), none | {dropped, term()}} | {error, sequence_exhausted}.
push_with_evicted(#{limit := Limit, items := Items, lost := Lost} = State, Record) ->
    case queue:len(Items) < Limit of
        true ->
            {ok, State#{items => queue:in(Record, Items)}, none};
        false when Lost < ?MAX_SEQUENCE ->
            {{value, Dropped}, Remaining} = queue:out(Items),
            {ok, State#{items => queue:in(Record, Remaining), lost => Lost + 1},
                {dropped, Dropped}};
        false ->
            {error, sequence_exhausted}
    end.

-doc "Take the next gap count or transition; the caller retains it until durable. Introduced in F5 (unreleased).".
-spec take(map()) -> empty | {{gap, pos_integer()} | {record, term()}, map()}.
take(#{lost := Lost} = State) when Lost > 0 ->
    {{gap, Lost}, State#{lost => 0}};
take(#{items := Items} = State) ->
    case queue:out(Items) of
        {{value, Item}, Remaining} -> {{record, Item}, State#{items => Remaining}};
        {empty, _} -> empty
    end.

-doc "Assign a contiguous durable sequence to a retained operation without overflowing the 64-bit history format. Introduced in F5 (unreleased).".
-spec assign(undefined | non_neg_integer(), {gap, pos_integer()} | {record, term()}) ->
    {ok, pos_integer(), {gap, pos_integer(), pos_integer()} | {append, term()}}
    | {error, invalid_pending_operation | sequence_exhausted}.
assign(undefined, Operation) ->
    assign(0, Operation);
assign(Last, {record, Record}) when is_integer(Last), Last >= 0, Last < ?MAX_SEQUENCE ->
    {ok, Last + 1, {append, Record}};
assign(Last, {gap, Count}) when
    is_integer(Last),
    Last >= 0,
    Last =< ?MAX_SEQUENCE,
    is_integer(Count),
    Count > 0,
    Count =< ?MAX_SEQUENCE
->
    case Count =< ?MAX_SEQUENCE - Last of
        true -> {ok, Last + Count, {gap, Last + 1, Last + Count}};
        false -> {error, sequence_exhausted}
    end;
assign(?MAX_SEQUENCE, {record, _}) ->
    {error, sequence_exhausted};
assign(_, _) ->
    {error, invalid_pending_operation}.

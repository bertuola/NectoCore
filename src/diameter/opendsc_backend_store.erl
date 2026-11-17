-module(opendsc_backend_store).
-behaviour(gen_server).
-moduledoc """
Serialize claims and completion for the volatile middleware duplicate cache.
The store keeps at most 10,000 in-flight and completed records globally.

## Configuration

This module reads no configuration.
""".

-export([start_link/0, claim/5, complete/6]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).

-define(MAX_RECORDS, 10000).
-define(KEY_PREFIX, ?MODULE).

-type store_state() :: #{count := non_neg_integer()}.
-type claim_reply() ::
    {claimed, reference()}
    | joined
    | {replay, term()}
    | store_full
    | {error, term()}.

-doc "Start the registered duplicate-store owner. Introduced in 0.1.0.".
-spec start_link() -> {ok, pid()} | {error, term()}.
start_link() ->
    gen_server:start_link({local, ?MODULE}, ?MODULE, [], []).

-doc """
Atomically claim a duplicate key, join an in-flight request, or replay a
completed answer. The key is Origin-Host plus End-to-End Identifier. `Now`
must use monotonic milliseconds and `Ttl` is the configured expiry window.
Introduced in 0.1.0.
""".
-spec claim(binary(), 0..16#FFFFFFFF, pid(), integer(), pos_integer()) -> claim_reply().
claim(OriginHost, EndToEnd, Waiter, Now, Ttl) ->
    gen_server:call(?MODULE, {claim, OriginHost, EndToEnd, Waiter, Now, Ttl}).

-doc "Complete the matching claim with a monotonic timestamp and return only joined callers. Introduced in 0.1.0.".
-spec complete(binary(), 0..16#FFFFFFFF, reference(), term(), integer(), pos_integer()) ->
    {ok, [pid()]} | {error, term()}.
complete(OriginHost, EndToEnd, Token, Answer, Now, Ttl) ->
    gen_server:call(?MODULE, {complete, OriginHost, EndToEnd, Token, Answer, Now, Ttl}).

-doc "Initialize the serialized duplicate-store owner. This is a gen_server callback. Introduced in 0.1.0.".
-spec init([]) -> {ok, store_state()}.
init([]) ->
    clear_store(),
    {ok, #{count => 0}}.

-doc "Process a duplicate claim or completion request. This is a gen_server callback. Introduced in 0.1.0.".
-spec handle_call(term(), gen_server:from(), store_state()) ->
    {reply, term(), store_state()}.
handle_call(
    {claim, OriginHost, EndToEnd, Waiter, Now, Ttl},
    _From,
    #{count := Count} = State
) when
    is_binary(OriginHost),
    byte_size(OriginHost) > 0,
    is_integer(EndToEnd),
    EndToEnd >= 0,
    EndToEnd =< 16#FFFFFFFF,
    is_pid(Waiter),
    is_integer(Now),
    is_integer(Ttl),
    Ttl > 0
->
    Key = store_key(OriginHost, EndToEnd),
    case opendsc_state_store:get(Key) of
        {ok, #{status := in_flight, waiters := Waiters} = Entry} ->
            ok = opendsc_state_store:put(Key, Entry#{waiters := [Waiter | Waiters]}),
            {reply, joined, State};
        {ok, #{status := completed, answer := Answer, expires_at := Expiry}} when Expiry > Now ->
            {reply, {replay, Answer}, State};
        {ok, #{status := completed}} ->
            ok = opendsc_state_store:delete(Key),
            claim_new(Key, Now, Count - 1, State#{count := Count - 1});
        not_found ->
            claim_new(Key, Now, Count, State)
    end;
handle_call(
    {complete, OriginHost, EndToEnd, Token, Answer, Now, Ttl},
    _From,
    State
) when
    is_binary(OriginHost),
    byte_size(OriginHost) > 0,
    is_integer(EndToEnd),
    EndToEnd >= 0,
    EndToEnd =< 16#FFFFFFFF,
    is_reference(Token),
    is_integer(Now),
    is_integer(Ttl),
    Ttl > 0
->
    complete_claim(store_key(OriginHost, EndToEnd), Token, Answer, Now, Ttl, State);
handle_call(_Request, _From, State) ->
    {reply, {error, invalid_request}, State}.

-doc "Ignore unsupported casts without changing state. This is a gen_server callback. Introduced in 0.1.0.".
-spec handle_cast(term(), store_state()) -> {noreply, store_state()}.
handle_cast(_Message, State) ->
    {noreply, State}.

-doc "Ignore unsupported messages without changing state. This is a gen_server callback. Introduced in 0.1.0.".
-spec handle_info(term(), store_state()) -> {noreply, store_state()}.
handle_info(_Message, State) ->
    {noreply, State}.

-doc "Leave volatile cache contents to the shared state owner. This is a gen_server callback. Introduced in 0.1.0.".
-spec terminate(term(), store_state()) -> ok.
terminate(_Reason, _State) ->
    ok.

-doc "Preserve the record count across code changes. This is a gen_server callback. Introduced in 0.1.0.".
-spec code_change(term(), store_state(), term()) -> {ok, store_state()}.
code_change(_OldVersion, State, _Extra) ->
    {ok, State}.

claim_new(Key, Now, Count, State) when Count < ?MAX_RECORDS ->
    Token = make_ref(),
    ok = opendsc_state_store:put(Key, #{
        status => in_flight,
        token => Token,
        waiters => [],
        started_at => Now
    }),
    {reply, {claimed, Token}, State#{count := Count + 1}};
claim_new(Key, Now, Count, State) ->
    case evict_oldest_completed() of
        none ->
            {reply, store_full, State#{count := Count}};
        {ok, _EvictedKey} ->
            opendsc_log:emit(<<"backend.duplicate.evicted">>, #{reason => capacity_eviction}),
            Token = make_ref(),
            ok = opendsc_state_store:put(Key, #{
                status => in_flight,
                token => Token,
                waiters => [],
                started_at => Now
            }),
            {reply, {claimed, Token}, State#{count := Count}}
    end.

complete_claim(Key, Token, Answer, Now, Ttl, State) ->
    case opendsc_state_store:get(Key) of
        {ok, #{status := in_flight, token := Token, waiters := Waiters}} ->
            ok = opendsc_state_store:put(Key, #{
                status => completed,
                answer => Answer,
                completed_at => Now,
                expires_at => Now + Ttl
            }),
            {reply, {ok, lists:reverse(Waiters)}, State};
        _ ->
            {reply, {error, stale_claim}, State}
    end.

evict_oldest_completed() ->
    case
        lists:sort([
            {maps:get(completed_at, Entry), Key}
         || {Key, #{status := completed} = Entry} <- store_entries()
        ])
    of
        [{_CompletedAt, Key} | _] ->
            ok = opendsc_state_store:delete(Key),
            {ok, Key};
        [] ->
            none
    end.

store_entries() ->
    [
        {Key, Entry}
     || {Key = {?KEY_PREFIX, _OriginHost, _EndToEnd}, Entry} <- opendsc_state_store:all()
    ].

clear_store() ->
    lists:foreach(
        fun({Key, _Entry}) -> ok = opendsc_state_store:delete(Key) end,
        store_entries()
    ).

store_key(OriginHost, EndToEnd) ->
    {?KEY_PREFIX, OriginHost, EndToEnd}.

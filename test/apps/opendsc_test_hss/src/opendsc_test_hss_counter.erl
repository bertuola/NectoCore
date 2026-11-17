-module(opendsc_test_hss_counter).
-behaviour(gen_server).
-moduledoc "Count synthetic backend invocations for duplicate-delivery tests.".

-export([start_link/0, increment/0, count/0, reset/0]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).

-doc "Start the test-only invocation counter.".
-spec start_link() -> {ok, pid()} | {error, term()}.
start_link() ->
    gen_server:start_link({local, ?MODULE}, ?MODULE, [], []).

-doc "Increment the number of callback invocations.".
-spec increment() -> ok.
increment() ->
    gen_server:call(?MODULE, increment).

-doc "Return the current callback invocation count.".
-spec count() -> non_neg_integer().
count() ->
    gen_server:call(?MODULE, count).

-doc "Reset the callback invocation count.".
-spec reset() -> ok.
reset() ->
    gen_server:call(?MODULE, reset).

-doc "Initialize the invocation count. This is a gen_server callback.".
-spec init([]) -> {ok, non_neg_integer()}.
init([]) ->
    {ok, 0}.

-doc "Update or read the invocation count. This is a gen_server callback.".
-spec handle_call(term(), gen_server:from(), non_neg_integer()) ->
    {reply, term(), non_neg_integer()}.
handle_call(increment, _From, Count) ->
    {reply, ok, Count + 1};
handle_call(count, _From, Count) ->
    {reply, Count, Count};
handle_call(reset, _From, _Count) ->
    {reply, ok, 0};
handle_call(_Request, _From, Count) ->
    {reply, {error, unsupported_request}, Count}.

-doc "Ignore casts. This is a gen_server callback.".
-spec handle_cast(term(), non_neg_integer()) -> {noreply, non_neg_integer()}.
handle_cast(_Message, Count) ->
    {noreply, Count}.

-doc "Ignore unrelated messages. This is a gen_server callback.".
-spec handle_info(term(), non_neg_integer()) -> {noreply, non_neg_integer()}.
handle_info(_Message, Count) ->
    {noreply, Count}.

-doc "Stop without additional cleanup. This is a gen_server callback.".
-spec terminate(term(), non_neg_integer()) -> ok.
terminate(_Reason, _Count) ->
    ok.

-doc "Preserve the count across code changes. This is a gen_server callback.".
-spec code_change(term(), non_neg_integer(), term()) -> {ok, non_neg_integer()}.
code_change(_OldVersion, Count, _Extra) ->
    {ok, Count}.

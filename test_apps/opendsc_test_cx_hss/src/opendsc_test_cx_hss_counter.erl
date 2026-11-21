-module(opendsc_test_cx_hss_counter).
-behaviour(gen_server).
-moduledoc "Count invocations of the synthetic Cx HSS backend.".

-export([start_link/0, increment/0, count/0, reset/0]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).

-spec start_link() -> {ok, pid()} | {error, term()}.
start_link() ->
    gen_server:start_link({local, ?MODULE}, ?MODULE, [], []).

-spec increment() -> ok.
increment() ->
    gen_server:call(?MODULE, increment).

-spec count() -> non_neg_integer().
count() ->
    gen_server:call(?MODULE, count).

-spec reset() -> ok.
reset() ->
    gen_server:call(?MODULE, reset).

-spec init([]) -> {ok, #{version := 1, count := non_neg_integer()}}.
init([]) ->
    {ok, #{version => 1, count => 0}}.

-spec handle_call(term(), gen_server:from(), map()) -> {reply, term(), map()}.
handle_call(increment, _From, #{version := 1, count := Count} = State) ->
    {reply, ok, State#{count := Count + 1}};
handle_call(count, _From, #{version := 1, count := Count} = State) ->
    {reply, Count, State};
handle_call(reset, _From, #{version := 1} = State) ->
    {reply, ok, State#{count := 0}};
handle_call(_Request, _From, State) ->
    {reply, {error, unsupported_request}, State}.

-spec handle_cast(term(), map()) -> {noreply, map()}.
handle_cast(_Message, State) ->
    {noreply, State}.

-spec handle_info(term(), map()) -> {noreply, map()}.
handle_info(_Message, State) ->
    {noreply, State}.

-spec terminate(term(), map()) -> ok.
terminate(_Reason, _State) ->
    ok.

-spec code_change(term(), term(), term()) -> {ok, map()}.
code_change(_OldVersion, Count, _Extra) when is_integer(Count), Count >= 0 ->
    {ok, #{version => 1, count => Count}};
code_change(_OldVersion, #{version := 1, count := Count} = State, _Extra)
    when is_integer(Count), Count >= 0 ->
    {ok, State};
code_change(_OldVersion, _State, _Extra) ->
    {error, unsupported_state}.

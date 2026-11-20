-module(opendsc_test_eir_counter).
-behaviour(gen_server).
-moduledoc "Control outcomes and count invocations for the synthetic EIR fixture.".

-export([start_link/0, increment/0, count/0, outcome/0, reset/0, set_outcome/1]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).

-doc "Start the test-only counter.".
-spec start_link() -> {ok, pid()} | {error, term()}.
start_link() ->
    gen_server:start_link({local, ?MODULE}, ?MODULE, [], []).

-doc "Record one backend invocation.".
-spec increment() -> ok.
increment() ->
    gen_server:call(?MODULE, increment).

-doc "Return the backend invocation count.".
-spec count() -> non_neg_integer().
count() ->
    gen_server:call(?MODULE, count).

-doc "Read the configured synthetic backend outcome.".
-spec outcome() -> term().
outcome() ->
    gen_server:call(?MODULE, outcome).

-doc "Reset count and backend outcome.".
-spec reset() -> ok.
reset() ->
    gen_server:call(?MODULE, reset).

-doc "Set the deterministic outcome used by backend calls.".
-spec set_outcome(term()) -> ok.
set_outcome(Outcome) ->
    gen_server:call(?MODULE, {set_outcome, Outcome}).

-doc "Initialize versioned counter state.".
-spec init([]) -> {ok, map()}.
init([]) ->
    {ok, #{version => 1, count => 0, outcome => {status, 0}}}.

-doc "Update or read fixture state.".
-spec handle_call(term(), gen_server:from(), map()) -> {reply, term(), map()}.
handle_call(increment, _From, #{count := Count} = State) ->
    {reply, ok, State#{count := Count + 1}};
handle_call(count, _From, #{count := Count} = State) ->
    {reply, Count, State};
handle_call(outcome, _From, #{outcome := Outcome} = State) ->
    {reply, Outcome, State};
handle_call(reset, _From, State) ->
    {reply, ok, State#{count := 0, outcome := {status, 0}}};
handle_call({set_outcome, Outcome}, _From, State) ->
    {reply, ok, State#{outcome := Outcome}};
handle_call(_Request, _From, State) ->
    {reply, {error, unsupported_request}, State}.

-doc "Ignore casts. This is a gen_server callback.".
-spec handle_cast(term(), map()) -> {noreply, map()}.
handle_cast(_Message, State) ->
    {noreply, State}.

-doc "Ignore unrelated messages. This is a gen_server callback.".
-spec handle_info(term(), map()) -> {noreply, map()}.
handle_info(_Message, State) ->
    {noreply, State}.

-doc "Stop without additional cleanup. This is a gen_server callback.".
-spec terminate(term(), map()) -> ok.
terminate(_Reason, _State) ->
    ok.

-doc "Preserve the versioned state during upgrades.".
-spec code_change(term(), map(), term()) -> {ok, map()}.
code_change(_OldVersion, #{version := 1} = State, _Extra) ->
    {ok, State}.

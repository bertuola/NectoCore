-module(opendsc_state_store_ets).
-moduledoc """
Private ETS storage owner implementing `opendsc_state_store`. The table is
created and accessed only by this registered process.

## Configuration

This module reads no configuration.
""".
-behaviour(gen_server).
-behaviour(opendsc_state_store).

-export([
    start_link/0,
    get/1,
    put/2,
    insert_new/2,
    delete/1,
    all/0
]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).

-type table() :: ets:tid().

-doc "Start the locally registered private ETS owner. Introduced in 0.1.0.".
-spec start_link() -> {ok, pid()} | {error, term()}.
start_link() ->
    gen_server:start_link({local, ?MODULE}, ?MODULE, [], []).

-doc "Read one key through the owner. Introduced in 0.1.0.".
-spec get(term()) -> {ok, term()} | not_found.
get(Key) ->
    gen_server:call(?MODULE, {get, Key}).

-doc "Insert or replace one key/value pair through the owner. Introduced in 0.1.0.".
-spec put(term(), term()) -> ok.
put(Key, Value) ->
    gen_server:call(?MODULE, {put, Key, Value}).

-doc "Atomically insert one key/value pair when the key is absent. Introduced in 0.1.0.".
-spec insert_new(term(), term()) -> boolean().
insert_new(Key, Value) ->
    gen_server:call(?MODULE, {insert_new, Key, Value}).

-doc "Delete one key through the owner. Introduced in 0.1.0.".
-spec delete(term()) -> ok.
delete(Key) ->
    gen_server:call(?MODULE, {delete, Key}).

-doc "Return a copied list of stored pairs without returning the ETS table identifier. Introduced in 0.1.0.".
-spec all() -> [{term(), term()}].
all() ->
    gen_server:call(?MODULE, all).

-doc "Initialize the owner and its private table. This is a gen_server callback. Introduced in 0.1.0.".
-spec init([]) -> {ok, table()}.
init([]) ->
    {ok, ets:new(?MODULE, [set, private])}.

-doc "Handle synchronous storage operations. This is a gen_server callback. Introduced in 0.1.0.".
-spec handle_call(term(), gen_server:from(), table()) -> {reply, term(), table()}.
handle_call({get, Key}, _From, Table) ->
    Reply =
        case ets:lookup(Table, Key) of
            [{Key, Value}] -> {ok, Value};
            [] -> not_found
        end,
    {reply, Reply, Table};
handle_call({put, Key, Value}, _From, Table) ->
    true = ets:insert(Table, {Key, Value}),
    {reply, ok, Table};
handle_call({insert_new, Key, Value}, _From, Table) ->
    {reply, ets:insert_new(Table, {Key, Value}), Table};
handle_call({delete, Key}, _From, Table) ->
    true = ets:delete(Table, Key),
    {reply, ok, Table};
handle_call(all, _From, Table) ->
    {reply, ets:tab2list(Table), Table};
handle_call(_, _From, Table) ->
    {reply, {error, unsupported}, Table}.

-doc "Ignore asynchronous casts; all operations are synchronous. This is a gen_server callback. Introduced in 0.1.0.".
-spec handle_cast(term(), table()) -> {noreply, table()}.
handle_cast(_, Table) ->
    {noreply, Table}.

-doc "Ignore unrelated process messages. This is a gen_server callback. Introduced in 0.1.0.".
-spec handle_info(term(), table()) -> {noreply, table()}.
handle_info(_, Table) ->
    {noreply, Table}.

-doc "Release the private ETS table when the owner terminates. This is a gen_server callback. Introduced in 0.1.0.".
-spec terminate(term(), table()) -> ok.
terminate(_, _Table) ->
    ok.

-doc "Preserve the private table across code upgrades. This is a gen_server callback. Introduced in 0.1.0.".
-spec code_change(term(), table(), term()) -> {ok, table()}.
code_change(_, Table, _) ->
    {ok, Table}.

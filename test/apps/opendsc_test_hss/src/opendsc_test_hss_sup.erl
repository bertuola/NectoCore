-module(opendsc_test_hss_sup).
-behaviour(supervisor).
-moduledoc "Empty supervisor for the synthetic test-only HSS application.".

-export([start_link/0, init/1]).

-doc "Start the HSS test application's supervisor.".
-spec start_link() -> {ok, pid()} | {error, term()}.
start_link() ->
    supervisor:start_link({local, ?MODULE}, ?MODULE, []).

-doc "Initialize an empty one-for-one supervision tree.".
-spec init([]) -> {ok, {supervisor:sup_flags(), []}}.
init([]) ->
    Counter = #{
        id => opendsc_test_hss_counter,
        start => {opendsc_test_hss_counter, start_link, []},
        restart => permanent,
        shutdown => 5000,
        type => worker,
        modules => [opendsc_test_hss_counter]
    },
    {ok, {#{strategy => one_for_one, intensity => 1, period => 5}, [Counter]}}.

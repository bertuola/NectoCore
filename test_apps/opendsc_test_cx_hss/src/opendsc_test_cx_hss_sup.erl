-module(opendsc_test_cx_hss_sup).
-behaviour(supervisor).
-moduledoc "Supervise the synthetic Cx HSS test counter.".

-export([start_link/0, init/1]).

-spec start_link() -> {ok, pid()} | {error, term()}.
start_link() ->
    supervisor:start_link({local, ?MODULE}, ?MODULE, []).

-spec init([]) -> {ok, {supervisor: sup_flags(), [supervisor: child_spec()]}}.
init([]) ->
    Counter = #{
        id => opendsc_test_cx_hss_counter,
        start => {opendsc_test_cx_hss_counter, start_link, []},
        restart => permanent,
        shutdown => 5000,
        type => worker,
        modules => [opendsc_test_cx_hss_counter]
    },
    {ok, {#{strategy => one_for_one, intensity => 1, period => 5}, [Counter]}}.

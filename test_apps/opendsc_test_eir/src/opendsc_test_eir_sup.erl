-module(opendsc_test_eir_sup).
-behaviour(supervisor).
-moduledoc "Supervise the synthetic EIR invocation counter.".

-export([start_link/0, init/1]).

-doc "Start the EIR fixture supervisor.".
-spec start_link() -> {ok, pid()} | {error, term()}.
start_link() ->
    supervisor:start_link({local, ?MODULE}, ?MODULE, []).

-doc "Create the fixture's supervised children.".
-spec init([]) -> {ok, {supervisor:sup_flags(), [supervisor:child_spec()]}}.
init([]) ->
    Counter = #{
        id => opendsc_test_eir_counter,
        start => {opendsc_test_eir_counter, start_link, []},
        restart => permanent,
        shutdown => 5000,
        type => worker,
        modules => [opendsc_test_eir_counter]
    },
    {ok, {#{strategy => one_for_one, intensity => 1, period => 5}, [Counter]}}.

-module(opendsc_test_hss_app).
-behaviour(application).
-moduledoc "Application callback for the isolated synthetic HSS test application.".

-export([start/2, stop/1]).

-doc "Start the test application's empty supervision tree.".
-spec start(application:start_type(), term()) -> {ok, pid()} | {error, term()}.
start(_StartType, _StartArgs) ->
    opendsc_test_hss_sup:start_link().

-doc "Stop the test application.".
-spec stop(term()) -> ok.
stop(_State) ->
    ok.

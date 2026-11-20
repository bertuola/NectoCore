-module(opendsc_test_eir_app).
-behaviour(application).
-moduledoc "Application callback for the synthetic S13 EIR test backend.".

-export([start/2, stop/1]).

-doc "Start the EIR fixture supervision tree.".
-spec start(application:start_type(), term()) -> {ok, pid()} | {error, term()}.
start(_StartType, _StartArgs) ->
    opendsc_test_eir_sup:start_link().

-doc "Stop the EIR fixture.".
-spec stop(term()) -> ok.
stop(_State) ->
    ok.

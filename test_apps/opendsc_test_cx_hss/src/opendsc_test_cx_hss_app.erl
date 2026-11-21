-module(opendsc_test_cx_hss_app).
-behaviour(application).
-moduledoc "Application callback for the synthetic Cx HSS test backend.".

-export([start/2, stop/1]).

-spec start(application:start_type(), term()) -> {ok, pid()} | {error, term()}.
start(_Type, _Args) ->
    opendsc_test_cx_hss_sup:start_link().

-spec stop(term()) -> ok.
stop(_State) ->
    ok.

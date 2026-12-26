-module(necto_test_log_handler).
-behaviour(logger_handler).
-moduledoc "Logger handler that forwards test events to an owner process.".
-export([adding_handler/1, changing_config/3, log/2, removing_handler/1]).

adding_handler(Config) ->
    {ok, Config}.

changing_config(_SetOrUpdate, _OldConfig, NewConfig) ->
    {ok, NewConfig}.

log(Event, #{owner := Owner}) ->
    Owner ! {necto_test_log_event, Event},
    ok.

removing_handler(_Config) ->
    ok.

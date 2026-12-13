-module(opendsc_catalogue_invalid_events).
-behaviour(nexgen_log_events).
-export([definitions/0]).

definitions() ->
    {ok, Contribution} = application:get_env(opendsc_catalogue_test, event_contribution),
    Contribution.

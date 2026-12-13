-module(opendsc_catalogue_invalid_alarms).
-behaviour(nexgen_alarm_defs).
-export([definitions/0]).

definitions() ->
    {ok, Contribution} = application:get_env(opendsc_catalogue_test, alarm_contribution),
    Contribution.

-module(opendsc_catalogue_duplicate_alarms).
-behaviour(necto_alarm_defs).
-export([definitions/0]).

definitions() ->
    Definitions =
        case application:get_env(opendsc_catalogue_test, duplicate_source, platform) of
            platform -> necto_alarm_defs_compat:definitions();
            diameter -> opendsc_diameter_alarms:definitions()
        end,
    [Alarm | _] = Definitions,
    case application:get_env(opendsc_catalogue_test, conflicting_duplicate, false) of
        true -> [Alarm#{specific_problem := <<"synthetic-private-definition">>}];
        false -> [Alarm]
    end.

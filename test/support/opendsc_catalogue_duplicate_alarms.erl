-module(opendsc_catalogue_duplicate_alarms).
-behaviour(nexgen_alarm_defs).
-export([definitions/0]).

definitions() ->
    Definitions =
        case application:get_env(opendsc_catalogue_test, duplicate_source, platform) of
            platform -> opendsc_alarm_defs:definitions();
            diameter -> opendsc_diameter_alarms:definitions()
        end,
    [Alarm | _] = Definitions,
    case application:get_env(opendsc_catalogue_test, conflicting_duplicate, false) of
        true -> [Alarm#{specific_problem := <<"synthetic-private-definition">>}];
        false -> [Alarm]
    end.

-module(opendsc_catalogue_duplicate_events).
-behaviour(necto_log_events).
-export([definitions/0]).

definitions() ->
    Definitions =
        case application:get_env(opendsc_catalogue_test, duplicate_source, platform) of
            platform -> necto_log_events_compat:definitions();
            diameter -> opendsc_diameter_events:definitions()
        end,
    #{events := [Event | _]} = Definitions,
    Duplicate =
        case application:get_env(opendsc_catalogue_test, conflicting_duplicate, false) of
            true -> Event#{description := <<"synthetic-private-definition">>};
            false -> Event
        end,
    Definitions#{events := [Duplicate]}.

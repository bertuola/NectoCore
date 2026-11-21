-module(opendsc_cx_config_SUITE).
-include_lib("common_test/include/ct.hrl").

-export([all/0, init_per_suite/1, end_per_suite/1, init_per_testcase/2, end_per_testcase/2]).
-export([
    cx_route_and_screening_events_are_payload_free/1,
    cx_backend_alarm_raises_and_clears/1,
    cx_transit_warm_apply_and_rollback/1,
    push_retry_transit_revoked/1
]).

all() ->
    [
        cx_route_and_screening_events_are_payload_free,
        cx_backend_alarm_raises_and_clears,
        cx_transit_warm_apply_and_rollback,
        push_retry_transit_revoked
    ].

init_per_suite(Config) ->
    opendsc_cx_SUITE:init_per_suite(Config).

end_per_suite(Config) ->
    opendsc_cx_SUITE:end_per_suite(Config).

init_per_testcase(TestCase, Config) ->
    opendsc_cx_SUITE:init_per_testcase(TestCase, Config).

end_per_testcase(TestCase, Config) ->
    opendsc_cx_SUITE:end_per_testcase(TestCase, Config).

cx_route_and_screening_events_are_payload_free(Config) ->
    opendsc_cx_SUITE:cx_route_and_screening_events_are_payload_free(Config).

cx_backend_alarm_raises_and_clears(Config) ->
    opendsc_cx_SUITE:cx_backend_alarm_raises_and_clears(Config).

cx_transit_warm_apply_and_rollback(Config) ->
    opendsc_cx_SUITE:cx_transit_warm_apply_and_rollback(Config).

push_retry_transit_revoked(Config) ->
    opendsc_cx_push_SUITE:push_retry_transit_revoked(Config).

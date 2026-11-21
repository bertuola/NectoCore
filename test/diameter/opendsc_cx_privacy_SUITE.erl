-module(opendsc_cx_privacy_SUITE).
-include_lib("common_test/include/ct.hrl").

-export([all/0, init_per_suite/1, end_per_suite/1, init_per_testcase/2, end_per_testcase/2]).
-export([
    live_cx_capture_masks_sctp_traffic/1,
    live_cx_unmasked_capture_is_audited_and_redacted/1
]).

all() ->
    [
        live_cx_capture_masks_sctp_traffic,
        live_cx_unmasked_capture_is_audited_and_redacted
    ].

init_per_suite(Config) ->
    opendsc_cx_SUITE:init_per_suite(Config).

end_per_suite(Config) ->
    opendsc_cx_SUITE:end_per_suite(Config).

init_per_testcase(TestCase, Config) ->
    opendsc_cx_SUITE:init_per_testcase(TestCase, Config).

end_per_testcase(TestCase, Config) ->
    opendsc_cx_SUITE:end_per_testcase(TestCase, Config).

live_cx_capture_masks_sctp_traffic(Config) ->
    opendsc_cx_SUITE:live_cx_capture_masks_sctp_traffic(Config).

live_cx_unmasked_capture_is_audited_and_redacted(Config) ->
    opendsc_cx_SUITE:live_cx_unmasked_capture_is_audited_and_redacted(Config).

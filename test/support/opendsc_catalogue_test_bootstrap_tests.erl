-module(opendsc_catalogue_test_bootstrap_tests).
-include_lib("eunit/include/eunit.hrl").

restores_state_after_success_and_failure_test() ->
    Snapshot = necto_core_log:registered_snapshot(),
    Flags = os:getenv("ERL_AFLAGS"),
    Apps = loaded_applications(),
    Environments = environments(),
    ?assertEqual(
        ok,
        opendsc_catalogue_test_bootstrap:run(opendsc_alarm_log_tests, fun() ->
            ?assert(necto_core_log:registered()),
            ?assertMatch({ok, _}, necto_alarm_catalogue:lookup(peer_down)),
            ok = application:set_env(opendsc, fixture_temporary, true),
            ok
        end)
    ),
    ?assertError(
        fixture_failure,
        opendsc_catalogue_test_bootstrap:run(opendsc_alarm_log_tests, fun() ->
            error(fixture_failure)
        end)
    ),
    ?assertEqual(Snapshot, necto_core_log:registered_snapshot()),
    ?assertEqual(Flags, os:getenv("ERL_AFLAGS")),
    ?assertEqual(Apps, loaded_applications()),
    ?assertEqual(Environments, environments()).

ct_hook_restores_after_failed_init_test() ->
    Snapshot = necto_core_log:registered_snapshot(),
    {[], Pending} = opendsc_catalogue_ct_hook:pre_init_per_testcase(
        opendsc_audit_SUITE, example, [], none
    ),
    ?assert(necto_core_log:registered()),
    ?assertEqual(
        {{skip, intentional}, none},
        opendsc_catalogue_ct_hook:post_init_per_testcase(
            opendsc_audit_SUITE, example, [], {skip, intentional}, Pending
        )
    ),
    ?assertEqual(Snapshot, necto_core_log:registered_snapshot()),
    ?assertEqual(
        {[], none},
        opendsc_catalogue_ct_hook:pre_init_per_testcase(
            opendsc_catalogue_registration_SUITE, public_start_failure, [], none
        )
    ).

loaded_applications() ->
    [{App, application:get_key(App, vsn)} || App <- [opendsc, opendsc_diameter]].

environments() ->
    [{App, lists:sort(application:get_all_env(App))} || App <- [opendsc, opendsc_diameter]].

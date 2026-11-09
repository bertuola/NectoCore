-module(opendsc_alarm_disk_cgroup_tests).
-include_lib("eunit/include/eunit.hrl").

unit_name_is_stable_and_path_specific_test() ->
    First = opendsc_alarm_disk_cgroup:unit_name("/private/one/.opendsc-disk-sample.lock"),
    ?assertEqual(
        First,
        opendsc_alarm_disk_cgroup:unit_name("/private/one/.opendsc-disk-sample.lock")
    ),
    ?assertNotEqual(
        First,
        opendsc_alarm_disk_cgroup:unit_name("/private/two/.opendsc-disk-sample.lock")
    ).

service_cgroup_membership_test() ->
    Unit = opendsc_alarm_disk_cgroup:unit_name("/private/lock"),
    Path =
        <<"/user.slice/user-1002.slice/user@1002.service/app.slice/", (list_to_binary(Unit))/binary,
            ".service">>,
    Content = <<"0::", Path/binary, "\n">>,
    ?assertEqual({ok, Path}, opendsc_alarm_disk_cgroup:service_path(Content, 1002, Unit)),
    ?assertEqual(
        {error, invalid_cgroup},
        opendsc_alarm_disk_cgroup:service_path(Content, 1003, Unit)
    ),
    ?assertEqual(
        {error, invalid_cgroup},
        opendsc_alarm_disk_cgroup:service_path(
            <<"0::/somewhere/", (list_to_binary(Unit))/binary, ".service\n">>, 1002, Unit
        )
    ),
    ?assertEqual(
        {error, invalid_cgroup},
        opendsc_alarm_disk_cgroup:service_path(<<Content/binary, "0::/extra\n">>, 1002, Unit)
    ).

process_membership_test() ->
    ?assert(opendsc_alarm_disk_cgroup:contains_pid(<<"123\n456\n">>, 123)),
    ?assertNot(opendsc_alarm_disk_cgroup:contains_pid(<<"1234\n456\n">>, 123)),
    ?assertNot(opendsc_alarm_disk_cgroup:contains_pid(<<"123\nbad\n">>, 123)),
    ?assertNot(opendsc_alarm_disk_cgroup:contains_pid(<<>>, 123)).

unmanaged_service_command_is_rejected_test() ->
    case os:type() of
        {unix, linux} ->
            ?assertEqual(
                {error, service_authentication_failed},
                opendsc_alarm_disk_command:run_service("/tmp/fake-lock", sample, 1000)
            );
        _ ->
            ?assertMatch(
                {error, _},
                opendsc_alarm_disk_command:run_service("lock", sample, 1000)
            )
    end.

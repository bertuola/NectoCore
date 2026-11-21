-module(opendsc_alarm_history_mount_tests).
-include_lib("eunit/include/eunit.hrl").

release_subdirectory_bind_alias_test() ->
    Info = <<
        "10 1 8:1 / / rw - ext4 /dev/x rw\n",
        "11 10 8:1 /opt/release/sub /srv/history rw - ext4 /dev/x rw\n"
    >>,
    ?assertEqual(
        {error, inside_release},
        opendsc_alarm_history_mount:check(<<"/srv/history">>, <<"/opt/release">>, Info)
    ).

nested_release_mount_alias_test() ->
    Info = <<
        "10 1 8:1 / / rw - ext4 /dev/x rw\n",
        "11 10 8:2 / /opt/release/data rw - ext4 /dev/y rw\n",
        "12 10 8:2 /history /srv/history rw - ext4 /dev/y rw\n"
    >>,
    ?assertEqual(
        {error, inside_release},
        opendsc_alarm_history_mount:check(<<"/srv/history">>, <<"/opt/release">>, Info)
    ).

release_file_bind_alias_test() ->
    Info = <<
        "10 1 8:1 / / rw - ext4 /dev/x rw\n",
        "11 10 8:1 /opt/release/state /srv/history/file rw - ext4 /dev/x rw\n"
    >>,
    ?assertEqual(
        {error, inside_release},
        opendsc_alarm_history_mount:check(<<"/srv/history/file">>, <<"/opt/release">>, Info)
    ).

same_filesystem_siblings_are_distinct_test() ->
    Info = <<"10 1 8:1 / / rw - ext4 /dev/x rw\n">>,
    ?assertEqual(
        ok, opendsc_alarm_history_mount:check(<<"/var/history">>, <<"/opt/release">>, Info)
    ),
    ?assertEqual(
        ok, opendsc_alarm_history_mount:check(<<"/opt/release-old">>, <<"/opt/release">>, Info)
    ).

escaped_mount_paths_test() ->
    Info = <<
        "10 1 8:1 / / rw - ext4 /dev/x rw\n",
        "11 10 8:1 /opt/release/my\\040data /srv/hist\\040dir rw - ext4 /dev/x rw\n"
    >>,
    ?assertEqual(
        {error, inside_release},
        opendsc_alarm_history_mount:check(<<"/srv/hist dir">>, <<"/opt/release">>, Info)
    ).

unrelated_network_namespace_mount_test() ->
    Info = <<
        "10 1 8:1 / / rw - ext4 /dev/x rw\n",
        "11 10 0:4 net:[4026533000] /run/netns/f8 rw - nsfs nsfs rw\n"
    >>,
    ?assertEqual(
        ok, opendsc_alarm_history_mount:check(<<"/srv/history">>, <<"/opt/release">>, Info)
    ),
    ?assertEqual(
        {error, ambiguous_mount},
        opendsc_alarm_history_mount:check(<<"/run/netns/f8">>, <<"/opt/release">>, Info)
    ),
    ?assertEqual(
        {error, ambiguous_mount},
        opendsc_alarm_history_mount:check(<<"/srv/history">>, <<"/run/netns">>, Info)
    ).

unrelated_mount_namespace_mount_test() ->
    Info = <<
        "10 1 8:1 / / rw - ext4 /dev/x rw\n",
        "11 10 0:5 mnt:[4026532749] /run/snapd/ns/lxd.mnt rw - nsfs nsfs rw\n"
    >>,
    ?assertEqual(
        ok, opendsc_alarm_history_mount:check(<<"/srv/history">>, <<"/opt/release">>, Info)
    ),
    ?assertEqual(
        {error, ambiguous_mount},
        opendsc_alarm_history_mount:check(
            <<"/run/snapd/ns/lxd.mnt">>, <<"/opt/release">>, Info
        )
    ),
    ?assertEqual(
        {error, ambiguous_mount},
        opendsc_alarm_history_mount:check(
            <<"/srv/history">>, <<"/run/snapd/ns">>, Info
        )
    ).

ambiguous_or_malformed_topology_fails_closed_test() ->
    lists:foreach(
        fun(Info) ->
            ?assertEqual(
                {error, ambiguous_mount},
                opendsc_alarm_history_mount:check(<<"/srv/history">>, <<"/opt/release">>, Info)
            )
        end,
        [
            <<>>,
            <<"not mountinfo\n">>,
            <<"10 1 8:1 / / rw - ext4 /dev/x rw\n11 10 8:1 /bad\\999 /srv rw - ext4 /dev/x rw\n">>,
            <<"10 1 8:1 / / rw - ext4 /dev/x rw\n11 10 0:5 mnt:[invalid] /run/ns rw - nsfs nsfs rw\n">>,
            <<
                "10 1 8:1 / / rw - ext4 /dev/x rw\n",
                "11 10 8:1 /one /srv/history rw - ext4 /dev/x rw\n",
                "12 10 8:2 /two /srv/history rw - ext4 /dev/y rw\n"
            >>
        ]
    ).

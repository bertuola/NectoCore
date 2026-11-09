-module(opendsc_alarm_disk_tests).
-include_lib("eunit/include/eunit.hrl").

clear_threshold_boundary_test() ->
    ?assertEqual(
        clear, opendsc_alarm_disk:evaluate(<<"/home">>, [{"/home", 100, 30, 70}], 0.70)
    ),
    ?assertEqual(
        retain, opendsc_alarm_disk:evaluate(<<"/home">>, [{"/home", 100, 29, 71}], 0.70)
    ),
    ?assertEqual(
        retain, opendsc_alarm_disk:evaluate(<<"/home">>, [{"/home", 100, 30, 70}], 0.699)
    ).

mount_identity_is_exact_test() ->
    Data = [{"/home", 100, 40, 60}, {"/home2", 100, 5, 95}],
    ?assertEqual(clear, opendsc_alarm_disk:evaluate(<<"/home">>, Data, 0.70)),
    ?assertEqual(retain, opendsc_alarm_disk:evaluate(<<"/home2">>, Data, 0.70)),
    ?assertEqual(
        {error, missing_mount}, opendsc_alarm_disk:evaluate(<<"/other">>, Data, 0.70)
    ).

invalid_samples_do_not_clear_test() ->
    lists:foreach(
        fun(Data) ->
            ?assertMatch({error, _}, opendsc_alarm_disk:evaluate(<<"/home">>, Data, 0.70))
        end,
        [
            [],
            [{"none", 0, 0, 0}],
            [{"/home", 0, 0, 0}],
            [{"/home", 100, -1, 0}],
            [{"/home", 100, 101, 0}],
            [{"/home", 100, 30, -1}],
            [{"/home", 100, 30, 101}],
            [{"/home", 100, 30, 70}, {"/home", 100, 30, 70}],
            [{"/home", 100, 30}],
            [{[invalid], 100, 30, 70}],
            [{[16#110000], 100, 30, 70}],
            invalid
        ]
    ).

discovery_uses_exact_disk_raise_boundary_test() ->
    Data = [{"/a", 100, 21, 79}, {"/b", 100, 20, 80}, {"/c", 100, 19, 81}],
    ?assertEqual(
        {ok, [<<"/b">>, <<"/c">>]}, opendsc_alarm_disk:discover(Data, 80)
    ),
    ?assertEqual({error, invalid_threshold}, opendsc_alarm_disk:discover(Data, 101)).

discovery_rejects_ambiguous_or_unavailable_data_test() ->
    Bad = [
        [],
        [{"none", 0, 0, 0}],
        [{"/a", 0, 0, 0}],
        [{"/a", 100, 1, 99}, {"/a", 100, 10, 90}],
        [{"/a", 100, 1, 99}, {"/b", 100, 1000, 20}],
        [{"/a", 100, 1, 99}, {"", 100, 1, 99}],
        [{"/a", 100, 1, 99}, bad],
        invalid
    ],
    lists:foreach(
        fun(Data) -> ?assertMatch({error, _}, opendsc_alarm_disk:discover(Data, 80)) end, Bad
    ).

discovery_rejects_unbounded_mount_count_test() ->
    Data = [{integer_to_list(N), 100, 1, 99} || N <- lists:seq(1, 4097)],
    ?assertEqual({error, too_many_mounts}, opendsc_alarm_disk:discover(Data, 80)).

parse_linux_df_test() ->
    Data = <<
        "Filesystem 1K-blocks Used Available Use% Mounted on\n"
        "/dev/a 100 20 80 20% /mnt/a\n"
        "/dev/b 100 80 20 80% /mnt/with spaces\n"
    >>,
    ?assertEqual(
        {ok, [{"/mnt/a", 100, 80, 20}, {"/mnt/with spaces", 100, 20, 80}]},
        opendsc_alarm_disk:parse_df(Data)
    ),
    ?assertEqual({error, invalid_sample}, opendsc_alarm_disk:parse_df(<<"garbage\n">>)),
    ?assertEqual(
        {error, invalid_sample},
        opendsc_alarm_disk:parse_df(<<"Filesystem blocks\n/dev/a 100 80 20 80% /a\nbad\n">>)
    ).

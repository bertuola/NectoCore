-module(opendsc_alarm_environment_tests).
-include_lib("eunit/include/eunit.hrl").

native_memory_events_test() ->
    Object = {node, node()},
    ?assertEqual(
        {raise, memory_high, Object},
        opendsc_alarm_environment:classify({set_alarm, {system_memory_high_watermark, []}})
    ),
    ?assertEqual(
        {sample, memory_high, Object},
        opendsc_alarm_environment:classify({clear_alarm, system_memory_high_watermark})
    ).

native_disk_events_keep_mount_identity_test() ->
    lists:foreach(
        fun({Mount, Binary}) ->
            ?assertEqual(
                {raise, disk_almost_full, {disk, Binary}},
                opendsc_alarm_environment:classify({set_alarm, {{disk_almost_full, Mount}, []}})
            ),
            ?assertEqual(
                {sample, disk_almost_full, {disk, Binary}},
                opendsc_alarm_environment:classify({clear_alarm, {disk_almost_full, Mount}})
            )
        end,
        [{"/", <<"/">>}, {"/var", <<"/var">>}]
    ).

invalid_native_disk_identity_is_diagnostic_test() ->
    lists:foreach(
        fun(Mount) ->
            ?assertEqual(
                {error, invalid_identity},
                opendsc_alarm_environment:classify({set_alarm, {{disk_almost_full, Mount}, []}})
            ),
            ?assertEqual(
                {error, invalid_identity},
                opendsc_alarm_environment:classify({clear_alarm, {disk_almost_full, Mount}})
            )
        end,
        [[], [16#110000], [invalid], lists:duplicate(4097, $a), <<"/">>]
    ).

unrelated_events_are_ignored_test() ->
    ?assertEqual(ignore, opendsc_alarm_environment:classify({set_alarm, {some_other_alarm, []}})),
    ?assertEqual(ignore, opendsc_alarm_environment:classify({clear_alarm, some_other_alarm})),
    ?assertEqual(ignore, opendsc_alarm_environment:classify(unexpected)).

native_events_through_sasl_mirror_test() ->
    {ok, Events} = gen_event:start_link(),
    try
        ok = gen_event:add_handler(Events, alarm_handler, []),
        ok = gen_event:add_handler(Events, opendsc_alarm_handler, {mirror, self()}),
        lists:foreach(
            fun({Event, Expected}) ->
                ok = gen_event:sync_notify(Events, Event),
                receive
                    {'$gen_cast', {alarm_event, Events, Forwarded}} ->
                        ?assertEqual(Expected, opendsc_alarm_environment:classify(Forwarded))
                after 1000 ->
                    error(missing_native_event)
                end
            end,
            [
                {
                    {set_alarm, {system_memory_high_watermark, []}},
                    {raise, memory_high, {node, node()}}
                },
                {
                    {set_alarm, {{disk_almost_full, "/"}, []}},
                    {raise, disk_almost_full, {disk, <<"/">>}}
                },
                {
                    {set_alarm, {{disk_almost_full, "/var"}, []}},
                    {raise, disk_almost_full, {disk, <<"/var">>}}
                },
                {
                    {clear_alarm, system_memory_high_watermark},
                    {sample, memory_high, {node, node()}}
                },
                {
                    {clear_alarm, {disk_almost_full, "/"}},
                    {sample, disk_almost_full, {disk, <<"/">>}}
                },
                {
                    {clear_alarm, {disk_almost_full, "/var"}},
                    {sample, disk_almost_full, {disk, <<"/var">>}}
                }
            ]
        )
    after
        gen_event:stop(Events)
    end.

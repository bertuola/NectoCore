-module(opendsc_alarm_handler_tests).
-include_lib("eunit/include/eunit.hrl").

otp_default_repeated_set_clear_leaves_older_entry_test() ->
    {ok, Events} = gen_event:start_link(),
    try
        ok = gen_event:add_handler(Events, alarm_handler, []),
        ok = gen_event:sync_notify(Events, {set_alarm, {same, first}}),
        ok = gen_event:sync_notify(Events, {set_alarm, {same, second}}),
        ok = gen_event:sync_notify(Events, {clear_alarm, same}),
        ?assertEqual([{same, first}], gen_event:call(Events, alarm_handler, get_alarms))
    after
        gen_event:stop(Events)
    end.

otp_default_swap_restoration_discards_transferred_state_test() ->
    {ok, Events} = gen_event:start_link(),
    try
        ok = gen_event:add_handler(Events, alarm_handler, []),
        ok = gen_event:sync_notify(Events, {set_alarm, {existing, description}}),
        ok = gen_event:swap_handler(
            Events, {alarm_handler, swap}, {alarm_handler, []}
        ),
        ?assertEqual([], gen_event:call(Events, alarm_handler, get_alarms))
    after
        gen_event:stop(Events)
    end.

swap_and_forward_test() ->
    {ok, Events} = gen_event:start_link(),
    try
        ok = gen_event:add_handler(Events, alarm_handler, []),
        ok = gen_event:sync_notify(Events, {set_alarm, {existing_alarm, existing_description}}),
        ok = gen_event:swap_handler(
            Events, {alarm_handler, swap}, {opendsc_alarm_handler, self()}
        ),
        ?assertEqual(
            {initial_alarms, [{existing_alarm, existing_description}]},
            receive_forwarded()
        ),
        ok = gen_event:sync_notify(Events, {set_alarm, {new_alarm, description}}),
        ?assertEqual({set_alarm, {new_alarm, description}}, receive_forwarded()),
        ok = gen_event:sync_notify(Events, {clear_alarm, new_alarm}),
        ?assertEqual({clear_alarm, new_alarm}, receive_forwarded())
    after
        gen_event:stop(Events)
    end.

mirror_snapshot_reconciles_intervening_events_test() ->
    {ok, Events} = gen_event:start_link(),
    try
        ok = gen_event:add_handler(Events, alarm_handler, []),
        ok = gen_event:sync_notify(Events, {set_alarm, {old, old_description}}),
        ok = gen_event:sync_notify(Events, {set_alarm, {stable, stable_description}}),
        ok = gen_event:sync_notify(Events, {set_alarm, {updated, previous}}),
        ok = gen_event:add_handler(Events, opendsc_alarm_handler, {mirror, self()}),
        Snapshot = gen_event:call(Events, alarm_handler, get_alarms),
        ok = gen_event:sync_notify(Events, {clear_alarm, old}),
        ok = gen_event:sync_notify(Events, {set_alarm, {new, new_description}}),
        ok = gen_event:sync_notify(Events, {set_alarm, {updated, latest}}),
        ok = gen_event:call(Events, opendsc_alarm_handler, {initial_alarms, Snapshot}),
        ?assertEqual({clear_alarm, old}, receive_forwarded()),
        ?assertEqual({set_alarm, {new, new_description}}, receive_forwarded()),
        ?assertEqual({set_alarm, {updated, latest}}, receive_forwarded()),
        ?assertEqual({initial_alarms, [{stable, stable_description}]}, receive_forwarded()),
        ok = gen_event:delete_handler(Events, opendsc_alarm_handler, []),
        ?assertEqual(
            [
                {updated, latest},
                {new, new_description},
                {updated, previous},
                {stable, stable_description}
            ],
            gen_event:call(Events, alarm_handler, get_alarms)
        )
    after
        gen_event:stop(Events)
    end.

mirror_native_events_identify_event_manager_test() ->
    {ok, Events} = gen_event:start_link(),
    try
        ok = gen_event:add_handler(Events, opendsc_alarm_handler, {mirror, self()}),
        Event = {set_alarm, {system_memory_high_watermark, []}},
        ok = gen_event:sync_notify(Events, Event),
        receive
            {'$gen_cast', {alarm_event, Events, Event}} -> ok
        after 1000 ->
            error(missing_event_manager_identity)
        end,
        ok = gen_event:call(Events, opendsc_alarm_handler, {initial_alarms, []}),
        receive
            {'$gen_cast', {alarm_event, Events, {initial_alarms, []}}} -> ok
        after 1000 ->
            error(missing_snapshot_manager_identity)
        end
    after
        gen_event:stop(Events)
    end.

stale_event_manager_observations_are_ignored_test() ->
    {ok, _} = application:ensure_all_started(sasl),
    {ok, Store} = opendsc_alarm_store:start_link(#{
        alarm_history_limit => 10, alarm_peers => [<<"peer-1">>], alarm_realms => []
    }),
    try
        Id = {opendsc_alarm, peer_down, {peer, <<"peer-1">>}},
        Event = {set_alarm, {Id, #{severity => major, details => #{}}}},
        gen_server:cast(Store, {alarm_event, self(), Event}),
        gen_server:cast(Store, {alarm_event, self(), {initial_alarms, [element(2, Event)]}}),
        ?assertEqual([], opendsc_alarm_store:active()),
        ?assertEqual([], opendsc_alarm_store:history(10))
    after
        gen_server:stop(Store)
    end.

transferred_repeated_sets_keep_latest_value_test() ->
    {ok, Events} = gen_event:start_link(),
    {ok, Store} = opendsc_alarm_store:start_link(#{
        alarm_history_limit => 10, alarm_peers => [<<"peer-1">>], alarm_realms => []
    }),
    Id = {opendsc_alarm, peer_down, {peer, <<"peer-1">>}},
    try
        ok = gen_event:add_handler(Events, alarm_handler, []),
        ok = gen_event:sync_notify(
            Events, {set_alarm, {Id, #{severity => major, details => #{}}}}
        ),
        ok = gen_event:sync_notify(
            Events, {set_alarm, {Id, #{severity => critical, details => #{}}}}
        ),
        ok = gen_event:swap_handler(
            Events, {alarm_handler, swap}, {opendsc_alarm_handler, Store}
        ),
        wait_for_history(2, 100),
        [Alarm] = opendsc_alarm_store:active(),
        ?assertEqual(critical, maps:get(severity, Alarm)),
        [First, Second] = opendsc_alarm_store:history(10),
        ?assertEqual(major, maps:get(severity, maps:get(alarm, First))),
        ?assertEqual(critical, maps:get(severity, maps:get(alarm, Second)))
    after
        gen_event:stop(Events),
        gen_server:stop(Store)
    end.

wait_for_history(Count, Attempts) when Attempts > 0 ->
    case length(opendsc_alarm_store:history(10)) of
        Count ->
            ok;
        _ ->
            timer:sleep(10),
            wait_for_history(Count, Attempts - 1)
    end;
wait_for_history(_, 0) ->
    error(alarm_history_timeout).

receive_forwarded() ->
    receive
        {'$gen_cast', {alarm_event, Event}} -> Event;
        {'$gen_cast', {alarm_event, _, Event}} -> Event
    after 1000 ->
        error(alarm_forward_timeout)
    end.

-module(opendsc_alarm_adapter_tests).
-include_lib("eunit/include/eunit.hrl").

installation_and_restoration_test() ->
    {ok, Events} = gen_event:start_link({local, opendsc_alarm_test_events}),
    try
        ok = gen_event:add_handler(Events, alarm_handler, []),
        ok = gen_event:sync_notify(Events, {set_alarm, {existing, description}}),
        {ok, Adapter} = opendsc_alarm_adapter:start_link(opendsc_alarm_test_events, self()),
        try
            ?assertEqual({initial_alarms, [{existing, description}]}, receive_forwarded()),
            ok = gen_event:sync_notify(Events, {set_alarm, {next, description}}),
            ?assertEqual({set_alarm, {next, description}}, receive_forwarded())
        after
            gen_server:stop(Adapter)
        end,
        ?assertEqual(
            [{next, description}, {existing, description}],
            gen_event:call(Events, alarm_handler, get_alarms)
        )
    after
        gen_event:stop(Events)
    end.

removed_handler_is_reinstalled_test() ->
    {ok, Events} = gen_event:start_link({local, opendsc_alarm_test_events}),
    try
        ok = gen_event:add_handler(Events, alarm_handler, []),
        {ok, Adapter} = opendsc_alarm_adapter:start_link(opendsc_alarm_test_events, self()),
        try
            ?assertEqual({initial_alarms, []}, receive_forwarded()),
            ok = gen_event:delete_handler(Events, opendsc_alarm_handler, []),
            wait_for_handler(Events, 100),
            ?assertEqual({initial_alarms, []}, receive_forwarded()),
            ok = gen_event:sync_notify(Events, {set_alarm, {next, description}}),
            ?assertEqual({set_alarm, {next, description}}, receive_forwarded())
        after
            gen_server:stop(Adapter)
        end
    after
        gen_event:stop(Events)
    end.

event_manager_restart_is_detected_test() ->
    {ok, Events} = gen_event:start_link({local, opendsc_alarm_test_events}),
    ok = gen_event:add_handler(Events, alarm_handler, []),
    {ok, Adapter} = opendsc_alarm_adapter:start_link(opendsc_alarm_test_events, self()),
    try
        ?assertEqual({initial_alarms, []}, receive_forwarded()),
        ok = gen_event:stop(Events),
        {ok, Replacement} = gen_event:start_link({local, opendsc_alarm_test_events}),
        try
            ok = gen_event:add_handler(Replacement, alarm_handler, []),
            wait_for_handler(Replacement, 200),
            ?assertEqual({initial_alarms, []}, receive_forwarded()),
            ok = gen_event:sync_notify(Replacement, {set_alarm, {next, description}}),
            ?assertEqual({set_alarm, {next, description}}, receive_forwarded())
        after
            gen_event:stop(Replacement)
        end
    after
        gen_server:stop(Adapter)
    end.

wait_for_handler(Events, Attempts) when Attempts > 0 ->
    case lists:member(opendsc_alarm_handler, gen_event:which_handlers(Events)) of
        true ->
            ok;
        false ->
            timer:sleep(10),
            wait_for_handler(Events, Attempts - 1)
    end;
wait_for_handler(_, 0) ->
    error(handler_reinstall_timeout).

receive_forwarded() ->
    receive
        {'$gen_cast', {alarm_event, _, Event}} -> Event
    after 1000 ->
        error(alarm_forward_timeout)
    end.

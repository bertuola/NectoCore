-module(opendsc_alarm_store_codec_tests).
-include_lib("eunit/include/eunit.hrl").

accepted_configuration_alarms_are_durable_test_() ->
    case os:type() of
        {unix, linux} -> {timeout, 30, fun accepted_configuration_alarms_are_durable/0};
        _ -> []
    end.

accepted_configuration_alarms_are_durable() ->
    with_directory(fun(Path, Release) ->
        Config = #{
            alarm_history_limit => 2,
            alarm_history_disk_limit => 3,
            alarm_history_path => Path,
            alarm_history_release_root => Release,
            alarm_peers => [],
            history_worker_hook => fun(_) -> ok end,
            io_timeout => 1000
        },
        {ok, Store} = opendsc_alarm_store:start_link(Config),
        try
            Accepted = [
                {configuration_persistence_failed, persistence_failed},
                {configuration_last_known_good, primary_unusable}
            ],
            lists:foreach(
                fun({Type, Reason}) ->
                    gen_server:cast(
                        Store,
                        {alarm_event,
                            {set_alarm,
                                {
                                    {opendsc_alarm, Type, {node, node()}},
                                    #{severity => major, details => #{reason => Reason}}
                                }}}
                    )
                end,
                Accepted
            ),
            Items = await_history(Store, 100),
            ?assertEqual(
                [raised, raised], lists:sort([maps:get(transition, Item) || Item <- Items])
            ),
            ?assertEqual(
                lists:sort([
                    {configuration_persistence_failed, {node, atom_to_binary(node(), utf8)}},
                    {configuration_last_known_good, {node, atom_to_binary(node(), utf8)}}
                ]),
                lists:sort([maps:get(key, maps:get(alarm, Item)) || Item <- Items])
            ),
            ?assertEqual(
                lists:sort([
                    #{reason => persistence_failed},
                    #{reason => primary_unusable}
                ]),
                lists:sort([maps:get(details, maps:get(alarm, Item)) || Item <- Items])
            )
        after
            gen_server:stop(Store)
        end
    end).

await_history(Store, Attempts) when Attempts > 0 ->
    case
        opendsc_alarm_store:history_query(
            #{from => 0, until => 16#7FFFFFFFFFFFFFFF, limit => 10}
        )
    of
        {ok, #{items := [_First, _Second] = Items}} ->
            Items;
        _ ->
            timer:sleep(20),
            await_history(Store, Attempts - 1)
    end;
await_history(_, 0) ->
    error(durable_history_timeout).

with_directory(Fun) ->
    Base = filename:join(
        "/tmp", "history-codec-" ++ binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16)))
    ),
    Release = filename:join(Base, "release"),
    Directory = filename:join(Base, "private"),
    Path = filename:join(Directory, "history"),
    ok = file:make_dir(Base),
    ok = file:change_mode(Base, 8#700),
    ok = file:make_dir(Release),
    ok = file:make_dir(Directory),
    ok = file:change_mode(Directory, 8#700),
    try
        Fun(Path, Release)
    after
        {ok, Names} = file:list_dir(Directory),
        lists:foreach(fun(Name) -> ok = file:delete(filename:join(Directory, Name)) end, Names),
        ok = file:del_dir(Directory),
        ok = file:del_dir(Release),
        ok = file:del_dir(Base)
    end.

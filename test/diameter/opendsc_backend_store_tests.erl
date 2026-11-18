-module(opendsc_backend_store_tests).
-include_lib("eunit/include/eunit.hrl").

atomic_claim_join_and_completed_replay_test() ->
    with_store(fun() ->
        {claimed, Token} = claim(<<"peer.example.net">>, 1, self(), 100, 1000),
        ?assertEqual(
            joined,
            claim(<<"peer.example.net">>, 1, self(), 101, 1000)
        ),
        {ok, Waiters} = complete(<<"peer.example.net">>, 1, Token, answer, 100, 1000),
        ?assertEqual([self()], Waiters),
        ?assertEqual(
            {replay, answer},
            claim(<<"peer.example.net">>, 1, self(), 101, 1000)
        )
    end).

completed_expiry_allows_a_new_claim_test() ->
    with_store(fun() ->
        {claimed, Token} = claim(<<"peer.example.net">>, 2, self(), 100, 20),
        {ok, []} = complete(<<"peer.example.net">>, 2, Token, answer, 100, 20),
        ?assertEqual(
            {replay, answer},
            claim(<<"peer.example.net">>, 2, self(), 119, 20)
        ),
        ?assertMatch(
            {claimed, _},
            claim(<<"peer.example.net">>, 2, self(), 120, 20)
        )
    end).

concurrent_same_key_has_one_backend_owner_test() ->
    with_store(fun() ->
        Parent = self(),
        lists:foreach(
            fun(_) ->
                spawn(fun() ->
                    Parent ! {claim, claim(<<"peer.example.net">>, 3, self(), 100, 1000)}
                end)
            end,
            lists:seq(1, 24)
        ),
        Results = [
            receive
                {claim, Result} -> Result
            after 1000 ->
                timeout
            end
         || _ <- lists:seq(1, 24)
        ],
        ?assertEqual(1, length([Token || {claimed, Token} <- Results])),
        ?assertEqual(23, length([joined || joined <- Results]))
    end).

evicts_oldest_completed_entry_at_global_capacity_test() ->
    with_log_capture(fun(Tag) ->
        with_store(fun() ->
            Tokens = fill_in_flight(10000),
            {ok, []} = complete(
                <<"peer.example.net">>, 1, maps:get(1, Tokens), oldest, 1, 100000
            ),
            {ok, []} = complete(
                <<"peer.example.net">>, 2, maps:get(2, Tokens), newer, 2, 100000
            ),
            ?assertMatch({claimed, _}, claim(<<"peer.example.net">>, 10001, self(), 3, 1000)),
            ?assertEqual(
                {replay, newer},
                claim(<<"peer.example.net">>, 2, self(), 5, 1000)
            ),
            ?assertMatch({claimed, _}, claim(<<"peer.example.net">>, 1, self(), 6, 1000)),
            ?assertEqual(
                <<"backend.duplicate.evicted">>,
                receive
                    {Tag, Bytes} -> maps:get(<<"event">>, json:decode(Bytes))
                after 1000 -> timeout
                end
            )
        end)
    end).

all_in_flight_entries_reject_at_global_capacity_test() ->
    with_store(fun() ->
        fill_in_flight(10000),
        ?assertEqual(store_full, claim(<<"peer.example.net">>, 10001, self(), 1, 1000))
    end).

restart_discards_in_flight_and_completed_records_test() ->
    {ok, StorePid} = opendsc_state_store_ets:start_link(),
    {ok, FirstBackendStore} = opendsc_backend_store:start_link(),
    try
        {claimed, Token} = claim(<<"peer.example.net">>, 1, self(), 1, 1000),
        {ok, []} = complete(<<"peer.example.net">>, 1, Token, answer, 1, 1000),
        {claimed, _} = claim(<<"peer.example.net">>, 2, self(), 1, 1000),
        ok = gen_server:stop(FirstBackendStore),
        {ok, SecondBackendStore} = opendsc_backend_store:start_link(),
        try
            ?assertMatch({claimed, _}, claim(<<"peer.example.net">>, 1, self(), 2, 1000)),
            ?assertMatch({claimed, _}, claim(<<"peer.example.net">>, 2, self(), 2, 1000))
        after
            ok = gen_server:stop(SecondBackendStore)
        end
    after
        case whereis(opendsc_backend_store) of
            undefined -> ok;
            Pid -> ok = gen_server:stop(Pid)
        end,
        ok = gen_server:stop(StorePid)
    end.

claim(OriginHost, EndToEnd, Waiter, Now, Ttl) ->
    opendsc_backend_store:claim(OriginHost, EndToEnd, Waiter, Now, Ttl).

complete(OriginHost, EndToEnd, Token, Answer, Now, Ttl) ->
    opendsc_backend_store:complete(OriginHost, EndToEnd, Token, Answer, Now, Ttl).

fill_in_flight(Count) ->
    lists:foldl(
        fun(EndToEnd, Acc) ->
            {claimed, Token} = claim(<<"peer.example.net">>, EndToEnd, self(), 0, 100000),
            Acc#{EndToEnd => Token}
        end,
        #{},
        lists:seq(1, Count)
    ).

with_store(Fun) ->
    {ok, StorePid} = opendsc_state_store_ets:start_link(),
    {ok, BackendStorePid} = opendsc_backend_store:start_link(),
    try
        Fun()
    after
        ok = gen_server:stop(BackendStorePid),
        ok = gen_server:stop(StorePid)
    end.

with_log_capture(Fun) ->
    OldPrimary = logger:get_primary_config(),
    ok = logger:set_primary_config(level, all),
    Tag = make_ref(),
    EvictionFilter = fun
        (#{msg := {report, #{event := <<"backend.duplicate.evicted">>}}} = Event, _) ->
            Event;
        (_, _) ->
            stop
    end,
    ok = logger:add_handler(opendsc_backend_store_capture, opendsc_capture_handler, #{
        level => all,
        filters => [{eviction, {EvictionFilter, undefined}}],
        config => #{owner => self(), tag => Tag}
    }),
    try
        Fun(Tag)
    after
        ok = logger:remove_handler(opendsc_backend_store_capture),
        ok = logger:set_primary_config(level, maps:get(level, OldPrimary))
    end.

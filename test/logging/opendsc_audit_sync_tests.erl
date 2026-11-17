-module(opendsc_audit_sync_tests).
-include_lib("eunit/include/eunit.hrl").

complete_authenticated_ack_test() ->
    with_peer(
        fun(Socket) -> ok = socket:send(Socket, <<"SYNCED\n">>, 1000) end,
        fun(Path, Uid) ->
            ?assertEqual(ok, opendsc_audit_sync:sync_test(Path, deadline(1000), Uid))
        end
    ).

wrong_peer_never_confirms_sync_test() ->
    with_peer(
        fun(Socket) -> _ = socket:send(Socket, <<"SYNCED\n">>, 1000) end,
        fun(Path, Uid) ->
            ?assertEqual(
                {error, audit_failure},
                opendsc_audit_sync:sync_test(Path, deadline(1000), Uid + 1)
            )
        end
    ).

malformed_or_missing_ack_never_confirms_sync_test() ->
    lists:foreach(
        fun(Ack) ->
            with_peer(
                fun(Socket) -> _ = socket:send(Socket, Ack, 1000) end,
                fun(Path, Uid) ->
                    ?assertEqual(
                        {error, audit_failure},
                        opendsc_audit_sync:sync_test(Path, deadline(1000), Uid)
                    )
                end
            )
        end,
        [<<"SYNCED">>, <<"SYNCED\r">>, <<"FAILED\n">>, <<"secret\n">>, <<>>]
    ).

malformed_ack_corpus_test_() ->
    {timeout, 30, fun() ->
        rand:seed(exsplus, {151, 15, 29}),
        lists:foreach(
            fun(_) ->
                Tail = list_to_binary([
                    rand:uniform(256) - 1
                 || _ <- lists:seq(1, rand:uniform(16))
                ]),
                with_peer(
                    fun(Socket) -> _ = socket:send(Socket, <<0, Tail/binary>>, 1000) end,
                    fun(Path, Uid) ->
                        ?assertEqual(
                            {error, audit_failure},
                            opendsc_audit_sync:sync_test(Path, deadline(1000), Uid)
                        )
                    end
                )
            end,
            lists:seq(1, 200)
        )
    end}.

ack_deadline_is_not_reset_between_fragments_test() ->
    with_peer(
        fun(Socket) ->
            _ = socket:send(Socket, <<"S">>, 1000),
            timer:sleep(200),
            _ = socket:send(Socket, <<"YNCED\n">>, 1000)
        end,
        fun(Path, Uid) ->
            ?assertEqual(
                {error, audit_timeout},
                opendsc_audit_sync:sync_test(Path, deadline(100), Uid)
            )
        end
    ).

absent_broker_and_expired_deadline_test() ->
    Path = abstract_path(),
    {ok, #{uid := Uid}} = opendsc_alarm_disk_ipc:self_credentials(),
    ?assertEqual(
        {error, audit_failure},
        opendsc_audit_sync:sync_test(Path, deadline(1000), Uid)
    ),
    ?assertEqual({error, audit_timeout}, opendsc_audit_sync:sync(deadline(-1))),
    ?assertEqual({error, invalid_request}, opendsc_audit_sync:sync(infinity)),
    ?assertEqual({error, invalid_request}, opendsc_audit_sync:sync(deadline(400000))).

with_peer(Serve, Test) ->
    {ok, Listener} = socket:open(local, stream, default),
    Path = abstract_path(),
    ok = socket:bind(Listener, #{family => local, path => Path}),
    ok = socket:listen(Listener),
    {Pid, Ref} = spawn_monitor(fun() ->
        case socket:accept(Listener, 2000) of
            {ok, Socket} ->
                try
                    Serve(Socket)
                after
                    socket:close(Socket)
                end;
            {error, _} ->
                ok
        end
    end),
    try
        {ok, #{uid := Uid}} = opendsc_alarm_disk_ipc:self_credentials(),
        Test(Path, Uid)
    after
        socket:close(Listener),
        exit(Pid, kill),
        receive
            {'DOWN', Ref, process, Pid, _} -> ok
        after 2000 ->
            erlang:error(peer_cleanup_timeout)
        end
    end.

abstract_path() ->
    <<0, "opendsc-audit-sync-test-", (crypto:strong_rand_bytes(16))/binary>>.

deadline(Wait) ->
    erlang:monotonic_time(millisecond) + Wait.

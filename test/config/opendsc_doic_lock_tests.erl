-module(opendsc_doic_lock_tests).
-include_lib("eunit/include/eunit.hrl").

exclusive_lock_and_release_test_() ->
    {timeout, 10, fun() ->
        with_state_dir(fun(Directory, Release) ->
            {ok, First} = opendsc_doic_lock:start_link(Directory, Release),
            try
                timer:sleep(100),
                ?assertEqual(ok, opendsc_doic_lock:check(First)),
                ?assertEqual(
                    nomatch,
                    binary:match(
                        iolist_to_binary(io_lib:format("~tp", [sys:get_status(First)])),
                        list_to_binary(Directory)
                    )
                ),
                ?assertMatch({error, locked}, opendsc_doic_lock:start_link(Directory, Release))
            after
                ok = gen_server:stop(First)
            end,
            {ok, Second} = await_lock(Directory, Release, 100),
            ok = gen_server:stop(Second)
        end)
    end}.

owner_death_releases_lock_test_() ->
    {timeout, 10, fun() ->
        with_state_dir(fun(Directory, Release) ->
            Parent = self(),
            {Owner, Monitor} = spawn_monitor(fun() ->
                {ok, Lock} = opendsc_doic_lock:start_link(Directory, Release),
                Parent ! {lock_ready, Lock},
                receive stop -> ok end
            end),
            Lock = receive {lock_ready, L} -> L after 2000 -> error(lock_not_ready) end,
            LockMonitor = monitor(process, Lock),
            exit(Owner, kill),
            receive {'DOWN', Monitor, process, Owner, killed} -> ok end,
            receive {'DOWN', LockMonitor, process, Lock, _} -> ok end,
            {ok, Replacement} = await_lock(Directory, Release, 100),
            ok = gen_server:stop(Replacement)
        end)
    end}.

helper_loss_stops_the_lock_owner_test_() ->
    {timeout, 10, fun() ->
        with_state_dir(fun(Directory, Release) ->
            {ok, Lock} = opendsc_doic_lock:start_link(Directory, Release),
            Monitor = monitor(process, Lock),
            #{port := Port} = sys:get_state(Lock),
            true = erlang:port_close(Port),
            receive
                {'DOWN', Monitor, process, Lock, _} -> ok
            after 2000 -> error(lock_owner_survived_helper_loss)
            end,
            ?assertMatch({error, {lock_unavailable, _}}, opendsc_doic_lock:check(Lock))
        end)
    end}.

replaced_directory_is_not_trusted_test() ->
    with_state_dir(fun(Directory, Release) ->
        {ok, Lock} = opendsc_doic_lock:start_link(Directory, Release),
        Saved = Directory ++ ".saved",
        try
            ok = file:rename(Directory, Saved),
            ok = file:make_dir(Directory),
            ok = file:change_mode(Directory, 8#700),
            ?assertEqual({error, directory_changed}, opendsc_doic_lock:check(Lock))
        after
            ok = gen_server:stop(Lock),
            ok = file:del_dir(Directory),
            ok = file:rename(Saved, Directory)
        end
    end).

unprotected_directory_is_rejected_test() ->
    with_state_dir(fun(Directory, Release) ->
        ok = file:change_mode(Directory, 8#755),
        try
            ?assertMatch({error, _}, opendsc_doic_lock:start_link(Directory, Release))
        after
            ok = file:change_mode(Directory, 8#700)
        end
    end).

await_lock(_, _, 0) ->
    error(lock_not_released);
await_lock(Directory, Release, Attempts) ->
    case opendsc_doic_lock:start_link(Directory, Release) of
        {error, locked} ->
            timer:sleep(10),
            await_lock(Directory, Release, Attempts - 1);
        Result ->
            Result
    end.

with_state_dir(Fun) ->
    Previous = process_flag(trap_exit, true),
    try
        opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
            Fun(maps:get(config_state_dir, Fixture), code:lib_dir(opendsc))
        end)
    after
        process_flag(trap_exit, Previous)
    end.

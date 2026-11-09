-module(opendsc_alarm_disk_ipc_tests).
-include_lib("eunit/include/eunit.hrl").

peer_credentials_test_() ->
    case os:type() of
        {unix, linux} ->
            [
                fun peer_credentials/0,
                fun credential_support/0,
                {timeout, 15, fun separate_process_credentials/0}
            ];
        _ ->
            []
    end.

peer_credentials() ->
    Directory = filename:join(
        "/tmp", "f5-ipc-" ++ binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16)))
    ),
    Path = filename:join(Directory, "socket"),
    ok = file:make_dir(Directory),
    ok = file:change_mode(Directory, 8#700),
    try
        {ok, Listener} = socket:open(local, stream, default),
        try
            ok = socket:bind(Listener, #{family => local, path => Path}),
            ok = socket:listen(Listener),
            {ok, Client} = socket:open(local, stream, default),
            try
                ok = socket:connect(Client, #{family => local, path => Path}),
                {ok, Server} = socket:accept(Listener),
                try
                    {ok, Self} = opendsc_alarm_disk_ipc:self_credentials(),
                    ?assertEqual({ok, Self}, opendsc_alarm_disk_ipc:peer_credentials(Server)),
                    ?assertEqual({ok, Self}, opendsc_alarm_disk_ipc:peer_credentials(Client))
                after
                    ok = socket:close(Server)
                end
            after
                ok = socket:close(Client)
            end
        after
            ok = socket:close(Listener),
            ok = file:delete(Path)
        end
    after
        ok = file:del_dir(Directory)
    end.

invalid_socket_is_explicit_test() ->
    ?assertMatch({error, _}, opendsc_alarm_disk_ipc:peer_credentials(not_a_socket)).

credential_support() ->
    ?assertEqual(ok, opendsc_alarm_disk_ipc:check_credentials_support()).

separate_process_credentials() ->
    Directory = filename:join(
        "/tmp", "f5-ipc-" ++ binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16)))
    ),
    Path = filename:join(Directory, "socket"),
    ok = file:make_dir(Directory),
    ok = file:change_mode(Directory, 8#700),
    try
        {ok, Listener} = socket:open(local, stream, default),
        try
            ok = socket:bind(Listener, #{family => local, path => Path}),
            ok = socket:listen(Listener),
            Eval =
                "{ok,C}=socket:open(local,stream,default),"
                "ok=socket:connect(C,#{family=>local,path=>os:getenv(\"F5_TEST_SOCKET\")}),"
                "io:format(\"ready~n\"),io:get_line(\"\"),ok=socket:close(C),halt().",
            Port = open_port(
                {spawn_executable, os:find_executable("erl")},
                [
                    {args, ["-noshell", "-eval", Eval]},
                    {env, [{"F5_TEST_SOCKET", Path}]},
                    binary,
                    exit_status
                ]
            ),
            try
                {os_pid, ChildPid} = erlang:port_info(Port, os_pid),
                {ok, Server} = socket:accept(Listener, 5000),
                try
                    {ok, #{uid := Uid, gid := Gid}} =
                        opendsc_alarm_disk_ipc:self_credentials(),
                    ?assertEqual(
                        {ok, #{pid => ChildPid, uid => Uid, gid => Gid}},
                        opendsc_alarm_disk_ipc:peer_credentials(Server)
                    ),
                    receive
                        {Port, {data, <<"ready\n">>}} -> ok
                    after 5000 -> error(child_not_ready)
                    end,
                    true = erlang:port_command(Port, <<"stop\n">>),
                    receive
                        {Port, {exit_status, 0}} -> ok;
                        {Port, {exit_status, Status}} -> error({child_failed, Status})
                    after 5000 -> error(child_not_stopped)
                    end
                after
                    ok = socket:close(Server)
                end
            after
                case erlang:port_info(Port) of
                    undefined -> ok;
                    _ -> erlang:port_close(Port)
                end
            end
        after
            ok = socket:close(Listener),
            ok = file:delete(Path)
        end
    after
        ok = file:del_dir(Directory)
    end.

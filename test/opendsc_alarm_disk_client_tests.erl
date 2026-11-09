-module(opendsc_alarm_disk_client_tests).
-include_lib("eunit/include/eunit.hrl").

linux_client_test_() ->
    case os:type() of
        {unix, linux} ->
            [
                fun unavailable_service/0,
                {timeout, 10, fun reject_fake_service/0}
            ];
        _ ->
            []
    end.

unavailable_service() ->
    opendsc_alarm_disk_test_support:with_lock(fun({History, Release}) ->
        {ok, Lock} = opendsc_alarm_disk_lock:prepare(History, Release),
        ?assertEqual(
            {error, service_unavailable},
            opendsc_alarm_disk_client:request(Lock, probe, 1000)
        )
    end).

reject_fake_service() ->
    opendsc_alarm_disk_test_support:with_lock(fun({History, Release}) ->
        {ok, Lock} = opendsc_alarm_disk_lock:prepare(History, Release),
        Path = filename:join(filename:dirname(Lock), ".opendsc-disk-sample.sock"),
        {ok, Listener} = socket:open(local, stream, default),
        try
            ok = socket:bind(Listener, #{family => local, path => Path}),
            ok = file:change_mode(Path, 8#600),
            ok = socket:listen(Listener),
            Parent = self(),
            spawn(fun() ->
                {ok, Accepted} = socket:accept(Listener, 5000),
                Parent ! {fake_request, socket:recv(Accepted, 0, 3000)},
                socket:close(Accepted)
            end),
            ?assertEqual(
                {error, service_authentication_failed},
                opendsc_alarm_disk_client:request(Lock, probe, 1000)
            ),
            receive
                {fake_request, {error, closed}} -> ok;
                {fake_request, Other} -> error({unexpected_request, Other})
            after 5000 -> error(fake_service_not_closed)
            end
        after
            ok = socket:close(Listener),
            ok = file:delete(Path)
        end
    end).

invalid_request_test() ->
    ?assertEqual(
        {error, invalid_request}, opendsc_alarm_disk_client:request("/tmp/lock", sample, 0)
    ).

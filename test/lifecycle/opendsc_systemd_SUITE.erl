-module(opendsc_systemd_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").

-export([
    suite/0,
    all/0,
    init_per_suite/1,
    end_per_suite/1,
    notification_and_watchdog/1,
    managed_stop_notifies_and_joins_peers/1
]).

suite() -> [{timetrap, {seconds, 45}}].

all() -> [notification_and_watchdog, managed_stop_notifies_and_joins_peers].

init_per_suite(Config) ->
    case os:type() of
        {unix, linux} ->
            SystemdWasStarted = lists:keymember(systemd, 1, application:which_applications()),
            case SystemdWasStarted of
                true -> ok = application:stop(systemd);
                false -> ok
            end,
            [{systemd_was_started, SystemdWasStarted} | Config];
        Other -> {skip, {systemd_requires_linux, Other}}
    end.

end_per_suite(Config) ->
    case proplists:get_value(systemd_was_started, Config, false) of
        true ->
            {ok, _} = application:ensure_all_started(systemd),
            ok;
        false ->
            ok
    end.

notification_and_watchdog(_Config) ->
    SocketPath = filename:join(
        "/tmp",
        "opendsc-notify-" ++ os:getpid() ++ "-" ++
            integer_to_list(erlang:unique_integer([positive]))
    ),
    {ok, Socket} = socket:open(local, dgram),
    PreviousEnvironment = save_environment(["NOTIFY_SOCKET", "WATCHDOG_PID", "WATCHDOG_USEC"]),
    PreviousFormatter = logger:get_handler_config(default),
    PreviousFormatterSetting = application:get_env(systemd, auto_formatter),
    {ok, Lifecycle} = opendsc_lifecycle:start_link(),
    try
        ok = socket:bind(Socket, #{family => local, path => SocketPath}),
        ok = application:set_env(systemd, auto_formatter, false),
        true = os:putenv("NOTIFY_SOCKET", SocketPath),
        true = os:putenv("WATCHDOG_PID", os:getpid()),
        true = os:putenv("WATCHDOG_USEC", "400000"),
        {ok, Started} = application:ensure_all_started(systemd),
        try
            ok = opendsc_lifecycle:mark_ready(),
            ?assertEqual(healthy, maps:get(watchdog_state, opendsc_lifecycle:status())),
            ok = opendsc_systemd:starting(),
            ok = expect_notification(Socket, <<"STATUS=Starting\n">>),
            ok = opendsc_systemd:ready(),
            ok = expect_notification(Socket, <<"STATUS=Ready\n">>),
            ok = expect_notification(Socket, <<"READY=1\n">>),
            ok = opendsc_systemd:watchdog(),
            ok = expect_notification(Socket, <<"WATCHDOG=1\n">>),
            ?assertEqual(PreviousFormatter, logger:get_handler_config(default)),
            ok = opendsc_systemd:stopping(),
            ok = expect_notification(Socket, <<"STATUS=Stopping\n">>),
            ok = expect_notification(Socket, <<"STOPPING=1\n">>),
            ok = application:stop(systemd),
            ok = expect_notification(Socket, <<"STOPPING=1\n">>),
            ?assertEqual(PreviousFormatter, logger:get_handler_config(default))
        after
            stop_started_apps(Started)
        end
    after
        gen_server:stop(Lifecycle),
        restore_environment(PreviousEnvironment),
        restore_application_env(auto_formatter, PreviousFormatterSetting),
        ok = socket:close(Socket),
        _ = file:delete(SocketPath)
    end.

managed_stop_notifies_and_joins_peers(_Config) ->
    SocketPath = filename:join(
        "/tmp",
        "opendsc-stop-notify-" ++ os:getpid() ++ "-" ++
            integer_to_list(erlang:unique_integer([positive]))
    ),
    {ok, Socket} = socket:open(local, dgram),
    PreviousEnvironment = save_environment(["NOTIFY_SOCKET"]),
    PreviousFormatterSetting = application:get_env(systemd, auto_formatter),
    ok = socket:bind(Socket, #{family => local, path => SocketPath}),
    ok = application:set_env(systemd, auto_formatter, false),
    true = os:putenv("NOTIFY_SOCKET", SocketPath),
    {ok, StartedApps} = application:ensure_all_started(systemd),
    {ok, DiameterApps} = application:ensure_all_started(diameter),
    {ok, TelemetryApps} = application:ensure_all_started(telemetry),
    try
        run_managed_stop(Socket, true),
        run_managed_stop(Socket, false)
    after
        stop_started_apps(TelemetryApps ++ DiameterApps ++ StartedApps),
        restore_environment(PreviousEnvironment),
        restore_application_env(auto_formatter, PreviousFormatterSetting),
        ok = socket:close(Socket),
        _ = file:delete(SocketPath)
    end.

run_managed_stop(Socket, ReplyDpa) ->
    Port = unused_port(),
    Config = #{
        origin_host => <<"relay.example.net">>,
        origin_realm => <<"example.net">>,
        listen_address => {127, 0, 0, 1},
        listen_port => Port,
        vendor_id => 10415,
        tc_ms => 1000,
        tw_ms => 6000,
        capx_timeout_ms => 1000,
        dpa_timeout_ms => 100,
        drain_timeout_ms => 1000,
        application_modules => #{16777251 => #{alias => s6a, dictionary => opendsc_s6a_r19}},
        listener_catalogue => #{
            <<"tcp-primary">> => #{
                id => <<"tcp-primary">>,
                transport => tcp,
                addresses => [{127, 0, 0, 1}],
                port => Port
            }
        },
        routes => []
    },
    Peer = #{
        id => <<"in">>,
        origin_host => <<"in.example.net">>,
        origin_realm => <<"example.net">>,
        direction => inbound,
        transport => tcp,
        address => {127, 0, 0, 1},
        local_address => {127, 0, 0, 1},
        listener_id => <<"tcp-primary">>
    },
    {ok, Lifecycle} = opendsc_lifecycle:start_link(),
    try
        {ok, Registry} = opendsc_registry:start_link({Config, [Peer]}),
        try
            {ok, Service} = opendsc_service:start_link(Config, [Peer], #{<<"in">> => make_ref()}),
            try
                ok = opendsc_lifecycle:mark_ready(),
                {ok, Connection} =
                    gen_tcp:connect({127, 0, 0, 1}, Port, [binary, {active, false}], 1000),
                try
                    ok = gen_tcp:send(
                        Connection,
                        opendsc_test_peer:cer(
                            <<"in.example.net">>, <<"example.net">>, {127, 0, 0, 1}
                        )
                    ),
                    {ok, #diameter_packet{msg = CEA}} = opendsc_test_peer:recv(Connection, 2000),
                    ?assertEqual(
                        2001,
                        diameter_gen_base_rfc6733:'#get-'('Result-Code', CEA)
                    ),
                    Parent = self(),
                    StartedAt = erlang:monotonic_time(millisecond),
                    _ = spawn(fun() -> Parent ! {stop_result, opendsc_service:stop()} end),
                    ok = expect_notification(Socket, <<"STATUS=Stopping\n">>),
                    ok = expect_notification(Socket, <<"STOPPING=1\n">>),
                    ok = expect_notification(Socket, <<"STATUS=Draining\n">>),
                    {ok, #diameter_packet{header = Header, msg = DPR}} =
                        opendsc_test_peer:recv(Connection, 2000),
                    ?assertEqual(
                        2,
                        diameter_gen_base_rfc6733:'#get-'('Disconnect-Cause', DPR)
                    ),
                    case ReplyDpa of
                        true ->
                            ok = gen_tcp:send(
                                Connection,
                                opendsc_test_peer:answer(Header, 'DPA', [
                                    {'Result-Code', 2001},
                                    {'Origin-Host', <<"in.example.net">>},
                                    {'Origin-Realm', <<"example.net">>}
                                ])
                            );
                        false ->
                            ok
                    end,
                    receive
                        {stop_result, ok} ->
                            ?assert(erlang:monotonic_time(millisecond) - StartedAt < 3000),
                            #{outcome := Outcome, peer_disconnects := Disconnects} =
                                opendsc_lifecycle:drain_status(),
                            ExpectedOutcome =
                                case ReplyDpa of
                                    true -> drained;
                                    false -> disconnect_failed
                                end,
                            ?assertEqual(ExpectedOutcome, Outcome),
                            ExpectedDpa =
                                case ReplyDpa of
                                    true -> received;
                                    false -> timeout
                                end,
                            ?assertMatch(
                                [
                                    #{
                                        cause := 2,
                                        dpr_sent := true,
                                        dpa := ExpectedDpa,
                                        terminal := joined
                                    }
                                ],
                                Disconnects
                            )
                    after 4000 ->
                        ct:fail({managed_stop_timeout, ReplyDpa})
                    end
                after
                    gen_tcp:close(Connection)
                end
            after
                ok = gen_server:stop(Service)
            end
        after
            ok = gen_server:stop(Registry)
        end
    after
        ok = gen_server:stop(Lifecycle)
    end.

unused_port() ->
    {ok, Socket} = gen_tcp:listen(0, [{ip, {127, 0, 0, 1}}, {active, false}]),
    try
        {ok, Port} = inet:port(Socket),
        Port
    after
        ok = gen_tcp:close(Socket)
    end.

expect_notification(Socket, Expected) ->
    expect_notification(Socket, Expected, erlang:monotonic_time(millisecond) + 5000).

expect_notification(Socket, Expected, Deadline) ->
    Timeout = max(0, Deadline - erlang:monotonic_time(millisecond)),
    case socket:recvfrom(Socket, 1024, [], Timeout) of
        {ok, {_Address, Expected}} ->
            ok;
        {ok, {_Address, _Other}} ->
            expect_notification(Socket, Expected, Deadline);
        {error, Reason} ->
            ct:fail({missing_systemd_notification, Expected, Reason})
    end.

save_environment(Names) ->
    [{Name, os:getenv(Name)} || Name <- Names].

restore_environment(Environment) ->
    lists:foreach(
        fun
            ({Name, false}) -> os:unsetenv(Name);
            ({Name, Value}) -> os:putenv(Name, Value)
        end,
        Environment
    ).

restore_application_env(Key, {ok, Value}) ->
    ok = application:set_env(systemd, Key, Value);
restore_application_env(Key, undefined) ->
    application:unset_env(systemd, Key).

stop_started_apps(Apps) ->
    lists:foreach(
        fun(App) ->
            case lists:keymember(App, 1, application:which_applications()) of
                true -> _ = application:stop(App);
                false -> ok
            end
        end,
        lists:reverse(Apps)
    ).

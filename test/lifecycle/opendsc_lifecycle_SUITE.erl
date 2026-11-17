-module(opendsc_lifecycle_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").

-export([suite/0, all/0, init_per_suite/1, end_per_suite/1]).
-export([
    delayed_local_listener_does_not_report_ready/1, listener_start_failure_never_reports_ready/1
]).

-define(IP, {127, 0, 0, 1}).

suite() -> [{timetrap, {seconds, 30}}].

all() ->
    [delayed_local_listener_does_not_report_ready, listener_start_failure_never_reports_ready].

init_per_suite(Config) ->
    {ok, DiameterStarted} = application:ensure_all_started(diameter),
    {ok, TelemetryStarted} = application:ensure_all_started(telemetry),
    PreviousSystemdFormatter = application:get_env(systemd, auto_formatter),
    ok = application:set_env(systemd, auto_formatter, false),
    {ok, SystemdStarted} = application:ensure_all_started(systemd),
    [
        {started_apps, DiameterStarted ++ TelemetryStarted ++ SystemdStarted},
        {systemd_formatter, PreviousSystemdFormatter}
        | Config
    ].

end_per_suite(Config) ->
    lists:foreach(
        fun(App) -> _ = application:stop(App) end,
        lists:reverse(proplists:get_value(started_apps, Config, []))
    ),
    restore_systemd_formatter(proplists:get_value(systemd_formatter, Config)),
    ok.

restore_systemd_formatter({ok, Value}) ->
    ok = application:set_env(systemd, auto_formatter, Value);
restore_systemd_formatter(undefined) ->
    ok = application:unset_env(systemd, auto_formatter).

delayed_local_listener_does_not_report_ready(_Config) ->
    Port = unused_port(),
    {ok, Lifecycle} = opendsc_lifecycle:start_link(),
    try
        ?assertEqual(not_ready, maps:get(readiness, opendsc_lifecycle:status())),
        timer:sleep(100),
        ?assertEqual(starting, maps:get(phase, opendsc_lifecycle:status())),
        {ok, Registry} = opendsc_registry:start_link({bootstrap(Port), [inbound_peer()]}),
        try
            {ok, Service} = opendsc_service:start_link(
                bootstrap(Port),
                [inbound_peer()],
                #{<<"in">> => make_ref()}
            ),
            try
                ok = opendsc_lifecycle:mark_ready(),
                ?assertEqual(ready, maps:get(readiness, opendsc_lifecycle:status())),
                ?assertEqual(2001, cer_result(Port))
            after
                ok = opendsc_service:stop(),
                ok = gen_server:stop(Service)
            end
        after
            ok = gen_server:stop(Registry)
        end
    after
        gen_server:stop(Lifecycle)
    end.

listener_start_failure_never_reports_ready(_Config) ->
    Port = unused_port(),
    {ok, Occupied} = gen_tcp:listen(Port, [{ip, ?IP}, {active, false}]),
    {ok, Lifecycle} = opendsc_lifecycle:start_link(),
    try
        {ok, Registry} = opendsc_registry:start_link({bootstrap(Port), [inbound_peer()]}),
        try
            Result =
                start_trapping_exit(fun() ->
                    opendsc_service:start_link(
                        bootstrap(Port),
                        [inbound_peer()],
                        #{<<"in">> => make_ref()}
                    )
                end),
            ?assertMatch({error, _}, Result),
            ok = opendsc_lifecycle:mark_startup_failed(),
            ?assertEqual(not_ready, maps:get(readiness, opendsc_lifecycle:status())),
            ?assertEqual(stopped, maps:get(phase, opendsc_lifecycle:status()))
        after
            ok = gen_server:stop(Registry)
        end
    after
        ok = gen_tcp:close(Occupied),
        gen_server:stop(Lifecycle)
    end.

bootstrap(Port) ->
    #{
        origin_host => <<"relay.example.net">>,
        origin_realm => <<"example.net">>,
        listen_address => ?IP,
        listen_port => Port,
        vendor_id => 10415,
        tc_ms => 1000,
        tw_ms => 6000,
        capx_timeout_ms => 1000,
        dpa_timeout_ms => 100,
        application_modules => default_application_modules(),
        listener_catalogue => #{
            <<"tcp-primary">> => #{
                id => <<"tcp-primary">>, transport => tcp, addresses => [?IP], port => Port
            }
        },
        routes => []
    }.

default_application_modules() ->
    #{16777251 => #{alias => s6a, dictionary => opendsc_s6a_r19}}.

inbound_peer() ->
    #{
        id => <<"in">>,
        origin_host => <<"in.example.net">>,
        origin_realm => <<"example.net">>,
        direction => inbound,
        transport => tcp,
        address => ?IP,
        local_address => ?IP,
        listener_id => <<"tcp-primary">>
    }.

cer_result(Port) ->
    {ok, Socket} = gen_tcp:connect(?IP, Port, [binary, {active, false}], 1000),
    try
        ok = gen_tcp:send(
            Socket,
            opendsc_test_peer:cer(<<"in.example.net">>, <<"example.net">>, ?IP)
        ),
        {ok, #diameter_packet{msg = CEA}} = opendsc_test_peer:recv(Socket, 2000),
        diameter_gen_base_rfc6733:'#get-'('Result-Code', CEA)
    after
        gen_tcp:close(Socket)
    end.

start_trapping_exit(Start) ->
    Previous = process_flag(trap_exit, true),
    try
        Start()
    catch
        exit:Reason -> {error, Reason}
    after
        process_flag(trap_exit, Previous),
        receive
            {'EXIT', _Pid, _Reason} -> ok
        after 0 ->
            ok
        end
    end.

unused_port() ->
    {ok, Socket} = gen_tcp:listen(0, [{ip, ?IP}, {active, false}]),
    try
        {ok, Port} = inet:port(Socket),
        Port
    after
        ok = gen_tcp:close(Socket)
    end.

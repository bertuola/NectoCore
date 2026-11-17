-module(opendsc_service_listener_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").

-export([suite/0, all/0, init_per_suite/1, end_per_suite/1]).
-export([
    assigned_inbound_endpoints_have_isolated_listener_refs/1,
    oversized_control_with_larger_limit/1,
    oversized_cea_is_not_admitted/1,
    failed_listener_start_releases_staged_generation/1,
    unavailable_sctp_rejects_complete_startup/1,
    unassigned_sctp_spare_remains_inactive/1
]).

-define(IP, {127, 0, 0, 1}).

suite() -> [{timetrap, {seconds, 30}}].

all() ->
    [
        assigned_inbound_endpoints_have_isolated_listener_refs,
        oversized_control_with_larger_limit,
        oversized_cea_is_not_admitted,
        failed_listener_start_releases_staged_generation,
        unavailable_sctp_rejects_complete_startup,
        unassigned_sctp_spare_remains_inactive
    ].

init_per_suite(Config) ->
    {ok, SystemdStarted} = application:ensure_all_started(systemd),
    {ok, DiameterStarted} = application:ensure_all_started(diameter),
    {ok, TelemetryStarted} = application:ensure_all_started(telemetry),
    {ok, Lifecycle} = opendsc_lifecycle:start_link(),
    unlink(Lifecycle),
    [
        {lifecycle, Lifecycle},
        {started_apps, SystemdStarted ++ DiameterStarted ++ TelemetryStarted}
        | Config
    ].

end_per_suite(Config) ->
    ok = opendsc_sctp_params:test_availability(undefined),
    ok = gen_server:stop(proplists:get_value(lifecycle, Config)),
    lists:foreach(
        fun(App) -> _ = application:stop(App) end,
        lists:reverse(proplists:get_value(started_apps, Config, []))
    ),
    ok.

assigned_inbound_endpoints_have_isolated_listener_refs(_Config) ->
    ?assertEqual(undefined, whereis(opendsc_registry)),
    ?assertEqual(undefined, whereis(opendsc_service)),
    PortA = unused_port(),
    PortB = unused_port(),
    UnassignedPort = unused_port(),
    Catalogue = #{
        <<"tcp-primary">> => #{
            id => <<"tcp-primary">>, transport => tcp, addresses => [?IP], port => PortA
        },
        <<"spare">> => #{id => <<"spare">>, transport => tcp, addresses => [?IP], port => PortB},
        <<"unused">> => #{
            id => <<"unused">>, transport => tcp, addresses => [?IP], port => UnassignedPort
        }
    },
    Peers = [inbound_peer(<<"a">>, <<"tcp-primary">>), inbound_peer(<<"b">>, <<"spare">>)],
    Bootstrap = #{
        origin_host => <<"relay.example.net">>,
        origin_realm => <<"example.net">>,
        listen_address => ?IP,
        listen_port => PortA,
        vendor_id => 10415,
        tc_ms => 1000,
        tw_ms => 6000,
        capx_timeout_ms => 1000,
        dpa_timeout_ms => 100,
        incoming_maxlen => 512,
        application_modules => default_application_modules(),
        listener_catalogue => Catalogue,
        routes => []
    },
    Revisions = #{<<"a">> => make_ref(), <<"b">> => make_ref()},
    {ok, Registry} = opendsc_registry:start_link({Bootstrap, Peers}),
    try
        {ok, Service} = opendsc_service:start_link(Bootstrap, Peers, Revisions),
        try
            ?assertEqual(false, maps:get(string_decode, diameter:service_info(opendsc, options))),
            ?assertEqual(512, maps:get(incoming_maxlen, diameter:service_info(opendsc, options))),
            State = sys:get_state(Service),
            ListenerRefs = maps:get(listener_refs, State),
            ?assertEqual([<<"spare">>, <<"tcp-primary">>], lists:sort(maps:keys(ListenerRefs))),
            ?assertEqual(2, map_size(maps:get(transport_refs, State))),
            ?assertEqual(2001, cer_result(PortA, <<"a.example.net">>)),
            ?assertEqual(2001, cer_result(PortB, <<"b.example.net">>)),
            ?assertEqual(3010, cer_result(PortA, <<"b.example.net">>)),
            ?assertMatch({error, _}, sized_cer_result(PortA, <<"a.example.net">>, 516)),
            {ok, #diameter_packet{msg = BoundaryCEA}} =
                sized_cer_result(PortA, <<"a.example.net">>, 512),
            ?assertEqual(2001, diameter_gen_base_rfc6733:'#get-'('Result-Code', BoundaryCEA))
        after
            ok = opendsc_service:stop(),
            ok = gen_server:stop(Service)
        end
    after
        ok = gen_server:stop(Registry)
    end.

oversized_control_with_larger_limit(_Config) ->
    Port = unused_port(),
    Catalogue = #{
        <<"tcp-primary">> => #{
            id => <<"tcp-primary">>, transport => tcp, addresses => [?IP], port => Port
        }
    },
    Peers = [inbound_peer(<<"a">>, <<"tcp-primary">>)],
    Bootstrap = (startup_config(Catalogue, Port))#{incoming_maxlen => 4096},
    {ok, Registry} = opendsc_registry:start_link({Bootstrap, Peers}),
    try
        {ok, Service} = opendsc_service:start_link(Bootstrap, Peers),
        try
            {ok, #diameter_packet{msg = CEA}} =
                sized_cer_result(Port, <<"a.example.net">>, 516),
            ?assertEqual(2001, diameter_gen_base_rfc6733:'#get-'('Result-Code', CEA))
        after
            ok = opendsc_service:stop(),
            ok = gen_server:stop(Service)
        end
    after
        ok = gen_server:stop(Registry)
    end.

oversized_cea_is_not_admitted(_Config) ->
    {ok, Listener} = gen_tcp:listen(0, [{ip, ?IP}, binary, {active, false}]),
    try
        {ok, Port} = inet:port(Listener),
        Peer = #{
            id => <<"out">>,
            origin_host => <<"out.example.net">>,
            origin_realm => <<"example.net">>,
            direction => outbound,
            transport => tcp,
            address => ?IP,
            local_address => ?IP,
            port => Port
        },
        Bootstrap = (startup_config(#{}, unused_port()))#{incoming_maxlen => 512},
        {ok, Registry} = opendsc_registry:start_link({Bootstrap, [Peer]}),
        try
            {ok, Service} = opendsc_service:start_link(Bootstrap, [Peer]),
            try
                {ok, First} = gen_tcp:accept(Listener, 3000),
                try
                    send_sized_cea(First, 516),
                    ?assertEqual({error, closed}, gen_tcp:recv(First, 0, 3000)),
                    ?assertEqual([], opendsc_registry:routing_owners(<<"out">>))
                after
                    gen_tcp:close(First)
                end,
                {ok, Second} = gen_tcp:accept(Listener, 5000),
                try
                    send_sized_cea(Second, 512),
                    await_outbound_owner(erlang:monotonic_time(millisecond) + 3000),
                    [Connection] = diameter:service_info(opendsc, connections),
                    Caps = proplists:get_value(caps, Connection),
                    ?assertMatch({_, <<"out.example.net">>}, proplists:get_value(origin_host, Caps)),
                    ?assertMatch({_, <<"example.net">>}, proplists:get_value(origin_realm, Caps)),
                    ?assertMatch({_, <<"test">>}, proplists:get_value(product_name, Caps))
                after
                    gen_tcp:close(Second)
                end
            after
                ok = opendsc_service:stop(),
                ok = gen_server:stop(Service)
            end
        after
            ok = gen_server:stop(Registry)
        end
    after
        gen_tcp:close(Listener)
    end.

send_sized_cea(Socket, Size) ->
    {ok, #diameter_packet{header = Header}} = opendsc_test_peer:recv(Socket, 2000),
    CEA = opendsc_test_peer:answer(Header, 'CEA', [
        {'Result-Code', 2001},
        {'Origin-Host', <<"out.example.net">>},
        {'Origin-Realm', <<"example.net">>},
        {'Host-IP-Address', [?IP]},
        {'Vendor-Id', 10415},
        {'Product-Name', <<"test">>},
        {'Auth-Application-Id', [16#FFFFFFFF]}
    ]),
    gen_tcp:send(Socket, sized_packet(CEA, Size)).

await_outbound_owner(Deadline) ->
    case opendsc_registry:routing_owners(<<"out">>) of
        [_] ->
            ok;
        [] ->
            case erlang:monotonic_time(millisecond) < Deadline of
                true ->
                    timer:sleep(20),
                    await_outbound_owner(Deadline);
                false ->
                    ct:fail(outbound_peer_not_admitted)
            end
    end.

failed_listener_start_releases_staged_generation(_Config) ->
    Port = unused_port(),
    Peer = inbound_peer(<<"a">>, <<"tcp-primary">>),
    Catalogue = #{
        <<"tcp-primary">> => #{
            id => <<"tcp-primary">>, transport => tcp, addresses => [?IP], port => Port
        }
    },
    Bootstrap = #{
        origin_host => <<"relay.example.net">>,
        origin_realm => <<"example.net">>,
        listen_address => ?IP,
        listen_port => Port,
        vendor_id => 10415,
        tc_ms => 1000,
        tw_ms => 6000,
        capx_timeout_ms => 1000,
        dpa_timeout_ms => 100,
        listener_catalogue => Catalogue,
        routes => []
    },
    Peers = [Peer],
    Revisions = #{<<"a">> => make_ref()},
    {ok, Registry} = opendsc_registry:start_link({Bootstrap, Peers}),
    try
        {ok, Occupied} = gen_tcp:listen(Port, [{ip, ?IP}, {active, false}]),
        try
            ?assertMatch(
                {error, _},
                start_trapping_exit(fun() ->
                    opendsc_service:start_link(Bootstrap, Peers, Revisions)
                end)
            )
        after
            ok = gen_tcp:close(Occupied)
        end,
        ok = await_port_available(Port, erlang:monotonic_time(millisecond) + 2000),
        ChangeId = make_ref(),
        {ok, Metadata} = opendsc_registry:stage_peer(ChangeId, Peer, make_ref()),
        ?assertEqual(<<"a">>, maps:get(peer_id, Metadata)),
        ok = opendsc_registry:abort_change(ChangeId)
    after
        ok = gen_server:stop(Registry)
    end.

unavailable_sctp_rejects_complete_startup(_Config) ->
    Port = unused_port(),
    Tcp = inbound_peer(<<"tcp">>, <<"tcp-listener">>),
    Outbound = #{
        id => <<"sctp-out">>,
        origin_host => <<"sctp-out.example.net">>,
        origin_realm => <<"example.net">>,
        direction => outbound,
        transport => sctp,
        address => {127, 0, 0, 2},
        addresses => [{127, 0, 0, 2}],
        local_address => ?IP,
        local_addresses => [?IP],
        port => Port,
        sctp_params => opendsc_sctp_params:default()
    },
    Inbound = (inbound_peer(<<"sctp-in">>, <<"sctp-listener">>))#{
        transport => sctp,
        addresses => [?IP],
        local_addresses => [?IP],
        sctp_params => opendsc_sctp_params:default()
    },
    TcpCatalogue = #{
        <<"tcp-listener">> => #{
            id => <<"tcp-listener">>, transport => tcp, addresses => [?IP], port => Port
        }
    },
    SctpCatalogue = #{
        <<"sctp-listener">> => #{
            id => <<"sctp-listener">>, transport => sctp, addresses => [?IP], port => Port
        }
    },
    ok = opendsc_sctp_params:test_availability(false),
    try
        assert_unavailable_start([Tcp, Outbound], TcpCatalogue, Port),
        assert_unavailable_start([Inbound], SctpCatalogue, Port),
        assert_tcp_start([Tcp], TcpCatalogue, Port)
    after
        ok = opendsc_sctp_params:test_availability(undefined)
    end.

unassigned_sctp_spare_remains_inactive(_Config) ->
    Port = unused_port(),
    Catalogue = #{
        <<"tcp-listener">> => #{
            id => <<"tcp-listener">>, transport => tcp, addresses => [?IP], port => Port
        },
        <<"sctp-spare">> => #{
            id => <<"sctp-spare">>, transport => sctp, addresses => [?IP], port => Port
        }
    },
    Tcp = inbound_peer(<<"tcp">>, <<"tcp-listener">>),
    ok = opendsc_sctp_params:test_availability(false),
    try
        lists:foreach(
            fun({Peers, Expected}) ->
                Config = startup_config(Catalogue, Port),
                {ok, Registry} = opendsc_registry:start_link({Config, Peers}),
                try
                    {ok, Service} = opendsc_service:start_link(Config, Peers),
                    try
                        ListenerRefs = maps:get(listener_refs, sys:get_state(Service)),
                        ?assertEqual(Expected, lists:sort(maps:keys(ListenerRefs))),
                        case Peers of
                            [] -> ok;
                            [_] -> ?assertEqual(2001, cer_result(Port, <<"tcp.example.net">>))
                        end
                    after
                        ok = opendsc_service:stop(),
                        ok = gen_server:stop(Service)
                    end
                after
                    ok = gen_server:stop(Registry)
                end
            end,
            [{[], []}, {[Tcp], [<<"tcp-listener">>]}]
        )
    after
        ok = opendsc_sctp_params:test_availability(undefined)
    end.

assert_unavailable_start(Peers, Catalogue, Port) ->
    Config = startup_config(Catalogue, Port),
    Revisions = maps:from_list([{maps:get(id, Peer), make_ref()} || Peer <- Peers]),
    {ok, Registry} = opendsc_registry:start_link({Config, Peers}),
    try
        Result = start_trapping_exit(fun() ->
            opendsc_service:start_link(Config, Peers, Revisions)
        end),
        case Result of
            {ok, Service} ->
                ok = opendsc_service:stop(),
                ok = gen_server:stop(Service);
            _ ->
                ok
        end,
        ?assertMatch(
            {error, {startup_fallback_failed, transport_unavailable, not_ready}}, Result
        ),
        ?assertEqual(undefined, whereis(opendsc_service)),
        ?assertEqual(undefined, diameter:service_info(opendsc, transport)),
        lists:foreach(
            fun
                (#{direction := inbound} = Peer) ->
                    ChangeId = make_ref(),
                    {ok, _} = opendsc_registry:stage_peer(ChangeId, Peer, make_ref()),
                    ok = opendsc_registry:abort_change(ChangeId);
                (_) ->
                    ok
            end,
            Peers
        )
    after
        ok = gen_server:stop(Registry)
    end.

assert_tcp_start(Peers, Catalogue, Port) ->
    Config = startup_config(Catalogue, Port),
    {ok, Registry} = opendsc_registry:start_link({Config, Peers}),
    try
        {ok, Service} = opendsc_service:start_link(Config, Peers),
        try
            ?assertEqual(1, map_size(maps:get(listener_refs, sys:get_state(Service))))
        after
            ok = opendsc_service:stop(),
            ok = gen_server:stop(Service)
        end
    after
        ok = gen_server:stop(Registry)
    end.

startup_config(Catalogue, Port) ->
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
        listener_catalogue => Catalogue,
        routes => []
    }.

default_application_modules() ->
    #{16777251 => #{alias => s6a, dictionary => opendsc_s6a_r19}}.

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

inbound_peer(Id, ListenerId) ->
    #{
        id => Id,
        origin_host => <<Id/binary, ".example.net">>,
        origin_realm => <<"example.net">>,
        direction => inbound,
        transport => tcp,
        address => ?IP,
        local_address => ?IP,
        listener_id => ListenerId
    }.

cer_result(Port, Host) ->
    {ok, Socket} = gen_tcp:connect(?IP, Port, [binary, {active, false}], 1000),
    try
        ok = gen_tcp:send(Socket, opendsc_test_peer:cer(Host, <<"example.net">>, ?IP)),
        {ok, #diameter_packet{msg = CEA}} = opendsc_test_peer:recv(Socket, 2000),
        diameter_gen_base_rfc6733:'#get-'('Result-Code', CEA)
    after
        gen_tcp:close(Socket)
    end.

sized_cer_result(Port, Host, Size) ->
    {ok, Socket} = gen_tcp:connect(?IP, Port, [binary, {active, false}], 1000),
    try
        CER = opendsc_test_peer:cer(Host, <<"example.net">>, ?IP),
        ok = gen_tcp:send(Socket, sized_packet(CER, Size)),
        opendsc_test_peer:recv(Socket, 1500)
    after
        gen_tcp:close(Socket)
    end.

sized_packet(<<1, _Length:24, Body/binary>>, Size) ->
    ExtraSize = Size - 4 - byte_size(Body),
    true = ExtraSize >= 8 andalso ExtraSize rem 4 =:= 0,
    DataSize = ExtraSize - 8,
    <<1, Size:24, Body/binary, 9999:32, 0:8, ExtraSize:24, 0:(DataSize * 8)>>.

unused_port() ->
    {ok, Socket} = gen_tcp:listen(0, [{ip, ?IP}, {active, false}]),
    try
        {ok, Port} = inet:port(Socket),
        Port
    after
        ok = gen_tcp:close(Socket)
    end.

await_port_available(Port, Deadline) ->
    Now = erlang:monotonic_time(millisecond),
    case gen_tcp:listen(Port, [{ip, ?IP}, {active, false}]) of
        {ok, Socket} ->
            ok = gen_tcp:close(Socket),
            ok;
        {error, eaddrinuse} when Now < Deadline ->
            timer:sleep(20),
            await_port_available(Port, Deadline);
        {error, eaddrinuse} ->
            {error, timeout};
        {error, Reason} ->
            {error, Reason}
    end.

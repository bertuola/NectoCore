-module(opendsc_config_lifecycle_spike_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").
-include_lib("kernel/include/inet_sctp.hrl").
-export([all/0, init_per_suite/1, end_per_suite/1, init_per_testcase/2, end_per_testcase/2]).
-export([
    tcp_shared_listener/1,
    sctp_shared_listener/1,
    tcp_dedicated_dpa/1,
    sctp_dedicated_dpa/1,
    tcp_dedicated_timeout/1,
    sctp_dedicated_timeout/1,
    tcp_wrong_endpoint/1,
    sctp_wrong_endpoint/1
]).

-define(IP, {127, 0, 0, 1}).
-define(A, <<"a.example.net">>).
-define(B, <<"b.example.net">>).
-define(C, <<"c.example.net">>).
-define(DPA_MS, 250).

all() ->
    [
        tcp_shared_listener,
        sctp_shared_listener,
        tcp_dedicated_dpa,
        sctp_dedicated_dpa,
        tcp_dedicated_timeout,
        sctp_dedicated_timeout,
        tcp_wrong_endpoint,
        sctp_wrong_endpoint
    ].

init_per_suite(Config) ->
    {ok, Started} = application:ensure_all_started(diameter),
    [{started_apps, Started} | Config].

end_per_suite(Config) ->
    lists:foreach(
        fun(App) -> ok = application:stop(App) end,
        lists:reverse(?config(started_apps, Config))
    ).

init_per_testcase(Case, Config) ->
    case lists:prefix("sctp_", atom_to_list(Case)) andalso not necto_diameter_sctp_params:available() of
        true -> {skip, "SCTP is not available on this host"};
        false -> Config
    end.

end_per_testcase(_Case, _Config) ->
    ok.

tcp_shared_listener(_) -> shared(tcp).
sctp_shared_listener(_) -> shared(sctp).
tcp_dedicated_dpa(_) -> dedicated(tcp, reply).
sctp_dedicated_dpa(_) -> dedicated(sctp, reply).
tcp_dedicated_timeout(_) -> dedicated(tcp, timeout).
sctp_dedicated_timeout(_) -> dedicated(sctp, timeout).
tcp_wrong_endpoint(_) -> wrong_endpoint(tcp).
sctp_wrong_endpoint(_) -> wrong_endpoint(sctp).

shared(Protocol) ->
    with_service(fun(Service) ->
        {Ref, Port} = listener(Service, Protocol, any),
        with_peer(Protocol, Port, ?A, fun(A) ->
            with_peer(Protocol, Port, ?B, fun(B) ->
                await_connections(Service, 2),
                request(A, ?A),
                request(B, ?B),
                ok = diameter:remove_transport(Service, Ref),
                dpr(A, ?A, reply),
                dpr(B, ?B, reply),
                closed(A, deadline()),
                closed(B, deadline()),
                await_connections(Service, 0)
            end)
        end)
    end).

dedicated(Protocol, Mode) ->
    with_service(fun(Service) ->
        {RefA, PortA} = listener(Service, Protocol, ?A),
        with_peer(Protocol, PortA, ?A, fun(A) ->
            request(A, ?A),
            {RefB, PortB} = listener(Service, Protocol, ?B),
            ?assertNotEqual(RefA, RefB),
            ?assertNotEqual(PortA, PortB),
            with_peer(Protocol, PortB, ?B, fun(B) ->
                await_connections(Service, 2),
                request(A, ?A),
                request(B, ?B),
                Start = erlang:monotonic_time(millisecond),
                ok = diameter:remove_transport(Service, RefA),
                dpr(A, ?A, Mode),
                request(B, ?B),
                closed(A, deadline()),
                Elapsed = erlang:monotonic_time(millisecond) - Start,
                ?assert(Elapsed < ?DPA_MS + 2000),
                case Mode of
                    timeout -> ?assert(Elapsed >= ?DPA_MS);
                    reply -> ok
                end,
                await_connections(Service, 1),
                ?assert(
                    lists:any(
                        fun(Info) -> proplists:get_value(ref, Info) =:= RefB end,
                        diameter:service_info(Service, transport)
                    )
                ),
                request(B, ?B),
                {NewRef, PortA} = listener_at(Service, Protocol, ?C, PortA),
                ?assertNotEqual(RefA, NewRef),
                with_peer(Protocol, PortA, ?C, fun(C) ->
                    await_connections(Service, 2),
                    request(C, ?C),
                    request(B, ?B)
                end)
            end)
        end)
    end).

wrong_endpoint(Protocol) ->
    with_service(fun(Service) ->
        {_, Port} = listener(Service, Protocol, ?A),
        with_client(Protocol, Port, fun(Client) ->
            send(Client, opendsc_test_peer:cer(?B, <<"example.net">>, ?IP)),
            #diameter_packet{msg = CEA} = recv(Client, deadline()),
            ?assertEqual(3010, diameter_gen_base_rfc6733:'#get-'('Result-Code', CEA)),
            closed(Client, deadline()),
            await_connections(Service, 0)
        end)
    end).

with_service(Fun) ->
    ct:timetrap({seconds, 30}),
    Service = {?MODULE, make_ref()},
    ok = diameter:start_service(Service, [
        {'Origin-Host', <<"spike.example.net">>},
        {'Origin-Realm', <<"example.net">>},
        {'Host-IP-Address', [?IP]},
        {'Vendor-Id', 10415},
        {'Product-Name', <<"F10 topology spike">>},
        {'Auth-Application-Id', [16#FFFFFFFF]},
        {restrict_connections, false},
        {monitor, self()},
        {application, [
            {alias, relay},
            {dictionary, diameter_gen_relay},
            {module, opendsc_test_peer}
        ]}
    ]),
    try
        Fun(Service)
    after
        ok = diameter:stop_service(Service)
    end.

listener(Service, Protocol, Host) ->
    Port = unused_port(Protocol),
    listener_at(Service, Protocol, Host, Port).

listener_at(Service, Protocol, Host, Port) ->
    Module =
        case Protocol of
            tcp -> diameter_tcp;
            sctp -> diameter_sctp
        end,
    Options = [
        {transport_module, Module},
        {transport_config, [{ip, ?IP}, {port, Port}, {reuseaddr, true}]},
        {watchdog_timer, 6000},
        {capx_timeout, 2000},
        {disconnect_cb, {opendsc_diameter_cb, disconnect, [?DPA_MS]}}
    ],
    Admission =
        case Host of
            any ->
                [];
            _ ->
                [
                    {capabilities_cb, fun(_, #diameter_caps{origin_host = {_, Remote}}) ->
                        case iolist_to_binary(Remote) of
                            Host -> ok;
                            _ -> 3010
                        end
                    end}
                ]
        end,
    {ok, Ref} = diameter:add_transport(Service, {listen, Options ++ Admission}),
    {Ref, Port}.

unused_port(tcp) ->
    {ok, Socket} = gen_tcp:listen(0, [{ip, ?IP}, {active, false}]),
    try
        {ok, Port} = inet:port(Socket),
        Port
    after
        ok = gen_tcp:close(Socket)
    end;
unused_port(sctp) ->
    {ok, Socket} = gen_sctp:open([{ip, ?IP}, {port, 0}, {active, false}]),
    try
        {ok, Port} = inet:port(Socket),
        Port
    after
        ok = gen_sctp:close(Socket)
    end.

with_peer(Protocol, Port, Host, Fun) ->
    with_client(Protocol, Port, fun(Client) ->
        send(Client, opendsc_test_peer:cer(Host, <<"example.net">>, ?IP)),
        #diameter_packet{msg = CEA} = recv(Client, deadline()),
        ?assertEqual(2001, diameter_gen_base_rfc6733:'#get-'('Result-Code', CEA)),
        Fun(Client)
    end).

with_client(Protocol, Port, Fun) ->
    Client = await_client(Protocol, Port, deadline()),
    try
        Fun(Client)
    after
        close(Client)
    end.

await_client(Protocol, Port, Deadline) ->
    Result = connect(Protocol, Port, remaining(Deadline)),
    case Result of
        {ok, Client} ->
            Client;
        {error, Reason} when
            Reason =:= econnrefused;
            is_record(Reason, sctp_assoc_change), Reason#sctp_assoc_change.state =:= cant_assoc
        ->
            timer:sleep(10),
            await_client(Protocol, Port, Deadline);
        Other ->
            ct:fail({listener_connect_failed, Other})
    end.

connect(tcp, Port, Timeout) ->
    case gen_tcp:connect(?IP, Port, [binary, {active, false}], Timeout) of
        {ok, Socket} -> {ok, {tcp, Socket}};
        Error -> Error
    end;
connect(sctp, Port, Timeout) ->
    {ok, Socket} = gen_sctp:open([{ip, ?IP}, {active, false}, binary]),
    case gen_sctp:connect(Socket, ?IP, Port, [{active, false}], Timeout) of
        {ok, #sctp_assoc_change{assoc_id = Assoc}} ->
            {ok, {sctp, Socket, Assoc}};
        Error ->
            ok = gen_sctp:close(Socket),
            Error
    end.

close({tcp, Socket}) -> ok = gen_tcp:close(Socket);
close({sctp, Socket, _}) -> ok = gen_sctp:close(Socket).

send({tcp, Socket}, Bin) -> ok = gen_tcp:send(Socket, Bin);
send({sctp, Socket, Assoc}, Bin) -> ok = gen_sctp:send(Socket, Assoc, 0, Bin).

recv({tcp, Socket}, Deadline) ->
    {ok, Packet} = opendsc_test_peer:recv(Socket, remaining(Deadline)),
    Packet;
recv({sctp, Socket, _} = Client, Deadline) ->
    case gen_sctp:recv(Socket, remaining(Deadline)) of
        {ok, {_, _, _, Bin}} when is_binary(Bin) ->
            diameter_codec:decode(diameter_gen_base_rfc6733, Bin);
        {ok, {_, _, _, Notification}} when is_tuple(Notification) ->
            recv(Client, Deadline);
        Error ->
            ct:fail({sctp_receive_failed, Error})
    end.

dpr(Client, Host, Mode) ->
    #diameter_packet{header = Header, msg = Msg} = recv(Client, deadline()),
    ?assertEqual(282, Header#diameter_header.cmd_code),
    ?assertEqual(true, Header#diameter_header.is_request),
    ?assertEqual(2, diameter_gen_base_rfc6733:'#get-'('Disconnect-Cause', Msg)),
    case Mode of
        reply ->
            send(
                Client,
                opendsc_test_peer:answer(Header, 'DPA', [
                    {'Result-Code', 2001},
                    {'Origin-Host', Host},
                    {'Origin-Realm', <<"example.net">>}
                ])
            );
        timeout ->
            ok
    end.

closed({tcp, Socket}, Deadline) ->
    ?assertEqual({error, closed}, gen_tcp:recv(Socket, 0, remaining(Deadline)));
closed({sctp, Socket, Assoc} = Client, Deadline) ->
    case gen_sctp:recv(Socket, remaining(Deadline)) of
        {ok, {_, _, _, #sctp_assoc_change{assoc_id = Assoc, state = State}}} when
            State =:= shutdown_comp; State =:= comm_lost
        ->
            ok;
        {ok, {_, _, _, #sctp_shutdown_event{assoc_id = Assoc}}} ->
            closed(Client, Deadline);
        Other ->
            ct:fail({sctp_not_closed, Other})
    end.

request(Client, Host) ->
    Hop = erlang:unique_integer([positive]) band 16#FFFFFFFF,
    #diameter_packet{bin = Bin} = diameter_codec:encode(diameter_gen_relay, [
        #diameter_header{
            version = 1,
            cmd_code = 316,
            application_id = 16777251,
            hop_by_hop_id = Hop,
            end_to_end_id = Hop,
            is_request = true,
            is_proxiable = true
        },
        #diameter_avp{code = 264, is_mandatory = true, data = Host},
        #diameter_avp{code = 296, is_mandatory = true, data = <<"example.net">>},
        #diameter_avp{code = 283, is_mandatory = true, data = <<"target.example.net">>}
    ]),
    send(Client, Bin),
    #diameter_packet{header = Header, msg = Msg} = recv(Client, deadline()),
    ?assertEqual(Hop, Header#diameter_header.hop_by_hop_id),
    ?assertEqual(false, Header#diameter_header.is_request),
    ?assertEqual(3002, diameter_gen_base_rfc6733:'#get-'('Result-Code', Msg)).

await_connections(Service, Count) ->
    await_connections(Service, Count, deadline()).

await_connections(Service, Count, Deadline) ->
    case length(diameter:service_info(Service, connections)) of
        Count ->
            ok;
        _ ->
            _ = remaining(Deadline),
            timer:sleep(10),
            await_connections(Service, Count, Deadline)
    end.

deadline() -> erlang:monotonic_time(millisecond) + 3000.

remaining(Deadline) ->
    case Deadline - erlang:monotonic_time(millisecond) of
        N when N > 0 -> N;
        _ -> ct:fail(topology_deadline_expired)
    end.

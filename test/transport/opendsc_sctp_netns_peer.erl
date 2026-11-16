-module(opendsc_sctp_netns_peer).
-include_lib("diameter/include/diameter.hrl").
-include_lib("kernel/include/inet_sctp.hrl").
-export([
    start/2,
    start/3,
    start/4,
    start_tcp/2,
    start_tcp/3,
    connect_inbound/5,
    connect_tcp_inbound/5,
    probe/0,
    status/0,
    stop/0
]).

start(Addresses, Device) ->
    start(Addresses, Device, <<"out.example.net">>).

start(Addresses, Device, Host) ->
    start(Addresses, Device, Host, []).

start(Addresses, Device, Host, SocketOptions) ->
    Parent = self(),
    Ref = make_ref(),
    Pid = spawn(fun() -> listen(Parent, Ref, Addresses, Device, Host, SocketOptions) end),
    receive
        {Ref, {ok, Port}} -> {ok, Port};
        {Ref, Error} -> Error
    after 5000 ->
        exit(Pid, kill),
        {error, listener_start_timeout}
    end.

start_tcp(Address, Device) ->
    start_tcp(Address, Device, <<"out.example.net">>).

start_tcp(Address, Device, Host) ->
    Parent = self(),
    Ref = make_ref(),
    Pid = spawn(fun() -> listen_tcp(Parent, Ref, Address, Device, Host) end),
    receive
        {Ref, {ok, Port}} -> {ok, Port};
        {Ref, Error} -> Error
    after 5000 ->
        exit(Pid, kill),
        {error, listener_start_timeout}
    end.

connect_inbound(LocalAddress, Device, RemoteAddress, Port, Host) ->
    Parent = self(),
    Ref = make_ref(),
    Pid = spawn(fun() ->
        connect_inbound_worker(Parent, Ref, LocalAddress, Device, RemoteAddress, Port, Host)
    end),
    receive
        {Ref, ok} -> ok;
        {Ref, Error} -> Error
    after 10000 ->
        exit(Pid, kill),
        {error, association_start_timeout}
    end.

connect_tcp_inbound(LocalAddress, Device, RemoteAddress, Port, Host) ->
    Parent = self(),
    Ref = make_ref(),
    Pid = spawn(fun() ->
        tcp_inbound_worker(Parent, Ref, LocalAddress, Device, RemoteAddress, Port, Host)
    end),
    receive
        {Ref, Result} -> Result
    after 10000 ->
        exit(Pid, kill),
        {error, connection_start_timeout}
    end.

tcp_inbound_worker(Parent, Ref, LocalAddress, Device, RemoteAddress, Port, Host) ->
    case
        gen_tcp:connect(
            RemoteAddress,
            Port,
            [binary, {active, false}, {ip, LocalAddress}] ++ device_options(Device),
            5000
        )
    of
        {ok, Socket} ->
            ok = gen_tcp:send(
                Socket,
                opendsc_test_peer:cer(Host, <<"example.net">>, LocalAddress)
            ),
            case tcp_inbound_cea(Socket) of
                ok ->
                    true = register(?MODULE, self()),
                    Parent ! {Ref, ok},
                    tcp_loop(undefined, Socket, undefined, Host);
                Error ->
                    gen_tcp:close(Socket),
                    Parent ! {Ref, Error}
            end;
        Error ->
            Parent ! {Ref, Error}
    end.

tcp_inbound_cea(Socket) ->
    case opendsc_test_peer:recv(Socket, 5000) of
        {ok, #diameter_packet{
            header = #diameter_header{cmd_code = 257, is_request = false}, msg = Msg
        }} ->
            case diameter_gen_base_rfc6733:'#get-'('Result-Code', Msg) of
                2001 -> ok;
                Code -> {error, {cea_result_code, Code}}
            end;
        {ok, _} ->
            {error, unexpected_cea};
        Error ->
            Error
    end.

probe() ->
    request({probe, self(), make_ref()}).

status() ->
    request({status, self(), make_ref()}).

stop() ->
    request({stop, self(), make_ref()}).

request({Kind, _, Ref} = Message) when Kind =:= probe; Kind =:= status ->
    case whereis(?MODULE) of
        undefined ->
            {error, not_started};
        Pid ->
            Pid ! Message,
            receive
                {Ref, Result} -> Result
            after 5000 ->
                {error,
                    case Kind of
                        probe -> probe_timeout;
                        status -> status_timeout
                    end}
            end
    end;
request({stop, _, Ref} = Message) ->
    case whereis(?MODULE) of
        undefined ->
            ok;
        Pid ->
            Pid ! Message,
            receive
                {Ref, Result} -> Result
            after 5000 -> {error, stop_timeout}
            end
    end.

listen(Parent, Ref, Addresses, Device, Host, SocketOptions) ->
    Opts =
        [{ip, Address} || Address <- Addresses] ++
            [{port, 0}, {active, false}, binary] ++ device_options(Device),
    case gen_sctp:open(Opts) of
        {ok, Socket} ->
            case inet:setopts(Socket, proplists:delete(unordered, SocketOptions)) of
                ok ->
                    case gen_sctp:listen(Socket, true) of
                        ok ->
                            {ok, Port} = inet:port(Socket),
                            true = register(?MODULE, self()),
                            Parent ! {Ref, {ok, Port}},
                            loop(Socket, undefined, undefined, Addresses, Host);
                        Error ->
                            gen_sctp:close(Socket),
                            Parent ! {Ref, Error}
                    end;
                Error ->
                    gen_sctp:close(Socket),
                    Parent ! {Ref, Error}
            end;
        Error ->
            Parent ! {Ref, Error}
    end.

listen_tcp(Parent, Ref, Address, Device, Host) ->
    case
        gen_tcp:listen(0, [
            binary,
            {ip, Address},
            {active, false},
            {reuseaddr, true},
            {bind_to_device, Device}
        ])
    of
        {ok, Listener} ->
            {ok, {_, Port}} = inet:sockname(Listener),
            true = register(?MODULE, self()),
            Parent ! {Ref, {ok, Port}},
            tcp_loop(Listener, undefined, undefined, Host);
        Error ->
            Parent ! {Ref, Error}
    end.

connect_inbound_worker(Parent, Ref, LocalAddress, Device, RemoteAddress, Port, Host) ->
    case
        gen_sctp:open([
            {ip, LocalAddress},
            {port, 0},
            {active, false},
            binary,
            {bind_to_device, Device}
        ])
    of
        {ok, Socket} ->
            case gen_sctp:connect(Socket, RemoteAddress, Port, [{active, false}]) of
                {ok, #sctp_assoc_change{assoc_id = Assoc}} ->
                    Cer = opendsc_test_peer:packet([
                        'CER',
                        {'Origin-Host', Host},
                        {'Origin-Realm', <<"example.net">>},
                        {'Host-IP-Address', [LocalAddress]},
                        {'Vendor-Id', 10415},
                        {'Product-Name', <<"netns-inbound-test">>},
                        {'Auth-Application-Id', [16777251]}
                    ]),
                    case gen_sctp:send(Socket, Assoc, 0, Cer) of
                        ok ->
                            case await_cea(Socket, erlang:monotonic_time(millisecond) + 5000) of
                                ok ->
                                    true = register(?MODULE, self()),
                                    Parent ! {Ref, ok},
                                    loop(Socket, Assoc, undefined, [LocalAddress], Host);
                                Error ->
                                    gen_sctp:close(Socket),
                                    Parent ! {Ref, Error}
                            end;
                        Error ->
                            gen_sctp:close(Socket),
                            Parent ! {Ref, Error}
                    end;
                Error ->
                    gen_sctp:close(Socket),
                    Parent ! {Ref, Error}
            end;
        Error ->
            Parent ! {Ref, Error}
    end.

await_cea(Socket, Deadline) ->
    case Deadline - erlang:monotonic_time(millisecond) of
        Remaining when Remaining =< 0 ->
            {error, cea_timeout};
        Remaining ->
            case gen_sctp:recv(Socket, Remaining) of
                {ok, {_, _, _, Data}} when is_binary(Data) ->
                    case diameter_codec:decode(diameter_gen_base_rfc6733, Data) of
                        #diameter_packet{
                            header = #diameter_header{cmd_code = 257, is_request = false},
                            msg = Msg
                        } ->
                            case diameter_gen_base_rfc6733:'#get-'('Result-Code', Msg) of
                                2001 -> ok;
                                Code -> {error, {cea_result_code, Code}}
                            end;
                        _ ->
                            await_cea(Socket, Deadline)
                    end;
                {ok, _} ->
                    await_cea(Socket, Deadline);
                Error ->
                    Error
            end
    end.

tcp_loop(Listener, Socket, Pending, Host) ->
    receive
        {stop, From, Ref} ->
            close_tcp_socket(Socket),
            close_tcp_socket(Listener),
            unregister(?MODULE),
            From ! {Ref, ok};
        {probe, From, Ref} when Socket =:= undefined ->
            From ! {Ref, {error, not_connected}},
            tcp_loop(Listener, Socket, Pending, Host);
        {probe, From, Ref} ->
            Dwr = opendsc_test_peer:packet([
                'DWR',
                {'Origin-Host', Host},
                {'Origin-Realm', <<"example.net">>}
            ]),
            ok = gen_tcp:send(Socket, Dwr),
            tcp_loop(Listener, Socket, {From, Ref}, Host);
        _ ->
            tcp_loop(Listener, Socket, Pending, Host)
    after 0 ->
        tcp_receive(Listener, Socket, Pending, Host)
    end.

tcp_receive(undefined, undefined, Pending, _Host) ->
    fail_pending(Pending, closed),
    unregister(?MODULE);
tcp_receive(Listener, undefined, Pending, Host) ->
    case gen_tcp:accept(Listener, 100) of
        {ok, Socket} ->
            case opendsc_test_peer:recv(Socket, 5000) of
                {ok, #diameter_packet{header = Header}} ->
                    Cea = opendsc_test_peer:answer(Header, 'CEA', [
                        {'Result-Code', 2001},
                        {'Origin-Host', Host},
                        {'Origin-Realm', <<"example.net">>},
                        {'Host-IP-Address', [{198, 18, 0, 2}]},
                        {'Vendor-Id', 10415},
                        {'Product-Name', <<"netns-tcp-test">>},
                        {'Auth-Application-Id', [16777251]}
                    ]),
                    ok = gen_tcp:send(Socket, Cea),
                    tcp_loop(Listener, Socket, Pending, Host);
                _ ->
                    gen_tcp:close(Socket),
                    tcp_loop(Listener, undefined, Pending, Host)
            end;
        {error, timeout} ->
            tcp_loop(Listener, undefined, Pending, Host);
        {error, Reason} ->
            fail_pending(Pending, Reason),
            tcp_loop(Listener, undefined, undefined, Host)
    end;
tcp_receive(Listener, Socket, Pending, Host) ->
    case opendsc_test_peer:recv(Socket, 100) of
        {ok, #diameter_packet{header = Header}} ->
            tcp_handle_packet(Listener, Socket, Header, Pending, Host);
        {error, timeout} ->
            tcp_loop(Listener, Socket, Pending, Host);
        {error, Reason} ->
            fail_pending(Pending, Reason),
            gen_tcp:close(Socket),
            tcp_loop(Listener, undefined, undefined, Host)
    end.

tcp_handle_packet(Listener, Socket, Header, Pending, Host) ->
    case {Header#diameter_header.cmd_code, Header#diameter_header.is_request, Pending} of
        {280, true, _} ->
            Dwa = opendsc_test_peer:answer(Header, 'DWA', [
                {'Result-Code', 2001},
                {'Origin-Host', Host},
                {'Origin-Realm', <<"example.net">>}
            ]),
            ok = gen_tcp:send(Socket, Dwa),
            tcp_loop(Listener, Socket, Pending, Host);
        {280, false, {From, Ref}} ->
            From ! {Ref, ok},
            tcp_loop(Listener, Socket, undefined, Host);
        _ ->
            tcp_loop(Listener, Socket, Pending, Host)
    end.

close_tcp_socket(undefined) -> ok;
close_tcp_socket(Socket) -> ok = gen_tcp:close(Socket).

device_options(undefined) -> [];
device_options(Device) when is_binary(Device) -> [{bind_to_device, Device}].

loop(Socket, Assoc, Pending, Addresses, Host) ->
    receive
        {status, From, Ref} ->
            Count =
                case get(relayed_requests) of
                    undefined -> 0;
                    N -> N
                end,
            From ! {Ref, #{socket => Socket, association => Assoc, relayed_requests => Count}},
            loop(Socket, Assoc, Pending, Addresses, Host);
        {stop, From, Ref} ->
            ok = gen_sctp:close(Socket),
            unregister(?MODULE),
            From ! {Ref, ok};
        {probe, From, Ref} when Assoc =:= undefined ->
            From ! {Ref, {error, not_connected}},
            loop(Socket, Assoc, Pending, Addresses, Host);
        {probe, From, Ref} ->
            Request = opendsc_test_peer:packet([
                'DWR',
                {'Origin-Host', Host},
                {'Origin-Realm', <<"example.net">>}
            ]),
            ok = gen_sctp:send(Socket, Assoc, 0, Request),
            loop(Socket, Assoc, {From, Ref}, Addresses, Host);
        {_, _} ->
            loop(Socket, Assoc, Pending, Addresses, Host)
    after 0 ->
        receive_sctp(Socket, Assoc, Pending, Addresses, Host)
    end.

receive_sctp(Socket, Assoc, Pending, Addresses, Host) ->
    case gen_sctp:recv(Socket, 100) of
        {ok, {_, _, _, #sctp_assoc_change{state = comm_up, assoc_id = AssocId}}} ->
            loop(Socket, AssocId, Pending, Addresses, Host);
        {ok, {_, _, _, #sctp_assoc_change{state = comm_lost, assoc_id = Assoc}}} ->
            fail_pending(Pending, association_lost),
            loop(Socket, undefined, undefined, Addresses, Host);
        {ok, {_, _, Ancillary, Data}} when is_binary(Data) ->
            [#sctp_sndrcvinfo{assoc_id = Assoc}] =
                [Info || #sctp_sndrcvinfo{} = Info <- Ancillary],
            Packet = diameter_codec:decode(diameter_gen_base_rfc6733, Data),
            handle_packet(Socket, Assoc, Packet, Pending, Addresses, Host);
        {error, timeout} ->
            loop(Socket, Assoc, Pending, Addresses, Host);
        {error, Reason} ->
            fail_pending(Pending, Reason),
            loop(Socket, Assoc, undefined, Addresses, Host);
        _ ->
            loop(Socket, Assoc, Pending, Addresses, Host)
    end.

handle_packet(
    Socket, Assoc, #diameter_packet{header = Header, avps = Avps}, Pending, Addresses, Host
) ->
    case {Header#diameter_header.cmd_code, Header#diameter_header.is_request, Pending} of
        {257, true, _} ->
            Answer = opendsc_test_peer:answer(Header, 'CEA', [
                {'Result-Code', 2001},
                {'Origin-Host', Host},
                {'Origin-Realm', <<"example.net">>},
                {'Host-IP-Address', Addresses},
                {'Vendor-Id', 10415},
                {'Product-Name', <<"netns-test">>},
                {'Auth-Application-Id', [16777251]}
            ]),
            ok = gen_sctp:send(Socket, Assoc, 0, Answer),
            loop(Socket, Assoc, Pending, Addresses, Host);
        {280, true, _} ->
            Answer = opendsc_test_peer:answer(Header, 'DWA', [
                {'Result-Code', 2001},
                {'Origin-Host', Host},
                {'Origin-Realm', <<"example.net">>}
            ]),
            ok = gen_sctp:send(Socket, Assoc, 0, Answer),
            loop(Socket, Assoc, Pending, Addresses, Host);
        {280, false, {From, Ref}} ->
            From ! {Ref, ok},
            loop(Socket, Assoc, undefined, Addresses, Host);
        {316, true, _} ->
            Answer = opendsc_s6a_peer:encode(
                opendsc_s6a_peer:answer(#diameter_packet{header = Header, avps = Avps})
            ),
            ok = gen_sctp:send(Socket, Assoc, 0, Answer),
            Count =
                case get(relayed_requests) of
                    undefined -> 0;
                    N -> N
                end,
            put(relayed_requests, Count + 1),
            loop(Socket, Assoc, Pending, Addresses, Host);
        _ ->
            loop(Socket, Assoc, Pending, Addresses, Host)
    end.

fail_pending(undefined, _) -> ok;
fail_pending({From, Ref}, Reason) -> From ! {Ref, {error, Reason}}.

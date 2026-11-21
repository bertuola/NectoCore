-module(opendsc_sh_peer).
-include_lib("diameter/include/diameter.hrl").
-export([
    start/2,
    listen/1,
    listen/2,
    connect_to/3,
    connect_to/4,
    stop/1,
    call/3,
    call/2,
    request_message/3,
    request_count/1,
    set_answer_proxiable/2,
    peer_up/3,
    peer_down/3,
    pick_peer/4,
    prepare_request/3,
    prepare_retransmit/3,
    handle_answer/4,
    handle_error/4,
    handle_request/3
]).

-define(APP_ID, 16777217).

start(Role, Owner) when
    (Role =:= application_server orelse Role =:= hss orelse Role =:= agent), is_pid(Owner)
->
    Unique = integer_to_binary(erlang:unique_integer([positive, monotonic])),
    RoleName =
        case Role of
            application_server -> <<"as">>;
            hss -> <<"hss">>;
            agent -> <<"agent">>
        end,
    Identity = <<RoleName/binary, "-", Unique/binary, ".example.net">>,
    SessionId = <<Identity/binary, ";sh;", Unique/binary>>,
    Counter = atomics:new(4, []),
    Service = {?MODULE, Role, Owner, Counter, Identity},
    true = diameter:subscribe(Service),
    ok = diameter:start_service(Service, service_options(Identity)),
    {ok, #{
        service => Service,
        role => Role,
        identity => Identity,
        session_id => SessionId,
        public_identity => <<"sip:synthetic-", Unique/binary, "@example.net">>,
        profile => <<"synthetic-profile-", Unique/binary>>,
        counter => Counter,
        transports => []
    }}.

listen(Peer) ->
    listen(Peer, sctp).

listen(#{service := Service, transports := Transports} = Peer, Protocol) ->
    {Transport, Port} = listener(Protocol),
    {ok, Ref} = diameter:add_transport(
        Service,
        {listen, [
            {transport_module, Transport},
            {transport_config, [{ip, {127, 0, 0, 1}}, {port, Port}]}
        ]}
    ),
    {ok, Peer#{port => Port, transports => [Ref | Transports]}}.

connect_to(Peer, Address, Port) ->
    connect_to(Peer, Address, Port, sctp).

connect_to(#{service := Service, transports := Transports} = Peer, Address, Port, Protocol) when
    is_tuple(Address), is_integer(Port), Port > 0
->
    Existing = length(diameter:service_info(Service, connections)),
    Transport =
        case Protocol of
            sctp -> diameter_sctp;
            tcp -> diameter_tcp
        end,
    {ok, Ref} = diameter:add_transport(
        Service,
        {connect, [
            {transport_module, Transport},
            {transport_config, [{ip, {127, 0, 0, 1}}, {raddr, Address}, {rport, Port}]},
            {connect_timer, 1000},
            {watchdog_timer, 6000},
            {capx_timeout, 2000}
        ]}
    ),
    case await_connection(Service, Existing + 1, 100) of
        ok ->
            {ok, Peer#{transports => [Ref | Transports]}};
        {error, connection_timeout} = Error ->
            ok = diameter:remove_transport(Service, Ref),
            Error
    end.

stop(#{service := Service}) ->
    ok = diameter:stop_service(Service),
    ok = diameter:remove_transport(Service, true),
    true = diameter:unsubscribe(Service),
    ok.

call(#{service := Service} = Peer, Command, Destination) ->
    diameter:call(
        Service,
        sh,
        request_message(Peer, Command, Destination),
        [{timeout, 5000}]
    ).

call(#{service := Service}, [#diameter_header{} = Header | Avps]) ->
    diameter:call(Service, sh, [Header | Avps], [{timeout, 5000}]);
call(#{service := Service}, [Name | Avps]) when is_atom(Name), is_map(Avps) ->
    diameter:call(Service, sh, [Name | Avps], [{timeout, 5000}]);
call(#{service := Service}, #diameter_packet{header = Header, avps = Avps}) ->
    diameter:call(Service, sh, [Header | Avps], [{timeout, 5000}]).

request_message(Peer, Command, Destination) ->
    SessionId = maps:get(session_id, Peer),
    Identity = maps:get(identity, Peer),
    Profile = maps:get(profile, Peer),
    Common = #{
        'Session-Id' => SessionId,
        'Vendor-Specific-Application-Id' => vendor_application(),
        'Auth-Session-State' => 1,
        'Origin-Host' => Identity,
        'Origin-Realm' => <<"example.net">>,
        'Destination-Realm' => <<"example.net">>,
        'Destination-Host' => [Destination],
        'User-Identity' => #{'Public-Identity' => [maps:get(public_identity, Peer)]}
    },
    Fields =
        case Command of
            'UDR' ->
                Common#{'Data-Reference' => [0], 'Service-Indication' => [<<"service">>]};
            'PUR' ->
                Common#{'Data-Reference' => [0], 'User-Data' => Profile};
            'SNR' ->
                Common#{
                    'Data-Reference' => [0],
                    'Service-Indication' => [<<"service">>],
                    'Subs-Req-Type' => 0
                };
            'PNR' ->
                Common#{
                    'Destination-Host' => Destination, 'User-Data' => Profile
                }
        end,
    [Command | Fields].

request_count(#{counter := Counter}) ->
    atomics:get(Counter, 1).

set_answer_proxiable(#{counter := Counter}, Proxiable) when is_boolean(Proxiable) ->
    atomics:put(Counter, 2, case Proxiable of true -> 0; false -> 1 end).

vendor_application() ->
    #{'Vendor-Id' => 10415, 'Auth-Application-Id' => [?APP_ID]}.

service_options(Identity) ->
    [
        {'Origin-Host', Identity},
        {'Origin-Realm', <<"example.net">>},
        {'Host-IP-Address', [{127, 0, 0, 1}]},
        {'Vendor-Id', 10415},
        {'Product-Name', <<"OpenDSC synthetic Sh peer">>},
        {'Auth-Application-Id', [?APP_ID]},
        {restrict_connections, false},
        {decode_format, map},
        {string_decode, false},
        {application, [
            {alias, sh},
            {dictionary, opendsc_sh_r19},
            {module, ?MODULE},
            {answer_errors, callback},
            {request_errors, callback}
        ]}
    ].

peer_up(_Service, _Peer, State) -> State.
peer_down(_Service, _Peer, State) -> State.
pick_peer([Peer | _], _, _, _) -> {ok, Peer};
pick_peer([], _, _, _) -> false.
prepare_request(Packet, _, _) -> {send, Packet}.
prepare_retransmit(Packet, _, _) -> {send, Packet}.
handle_answer(Packet, _, _, _) -> Packet.
handle_error(Reason, _, _, _) -> {error, Reason}.
handle_request(
    #diameter_packet{header = Header, avps = Avps, msg = ['PNR' | Fields]} = Packet,
    {?MODULE, agent, Owner, Counter, _} = Service,
    _
) ->
    _ = atomics:add_get(Counter, 1, 1),
    Owner ! {sh_peer_request, agent, Packet},
    Destination = maps:get('Destination-Host', Fields),
    case
        diameter:call(Service, sh, [Header | Avps], [
            {filter, {host, Destination}}, {timeout, 3000}
        ])
    of
        #diameter_packet{header = AnswerHeader, avps = AnswerAvps} ->
            {reply, [AnswerHeader | AnswerAvps]};
        {error, _} ->
            {answer_message, 3002}
    end;
handle_request(
    #diameter_packet{msg = [Command | Fields]} = Packet,
    {?MODULE, Role, Owner, Counter, Identity},
    _
) ->
    _ = atomics:add_get(Counter, 1, 1),
    Owner ! {sh_peer_request, Role, Packet},
    case allowed_request(Role, Command) of
        true ->
            Common = #{
                'Session-Id' => maps:get('Session-Id', Fields),
                'Vendor-Specific-Application-Id' => vendor_application(),
                'Auth-Session-State' => 1,
                'Origin-Host' => Identity,
                'Origin-Realm' => <<"example.net">>,
                'Result-Code' => [2001]
            },
            Answer =
                case Command of
                    'UDR' -> Common#{'User-Data' => [<<"synthetic-profile-", Identity/binary>>]};
                    _ -> Common
                end,
            Message = [answer_name(Command) | Answer],
            case atomics:get(Counter, 2) of
                0 ->
                    {reply, Message};
                1 ->
                    #diameter_packet{bin = Wire} = diameter_codec:encode(opendsc_sh_r19, Message),
                    #diameter_packet{header = AnswerHeader, avps = AnswerAvps} =
                        diameter_codec:decode(opendsc_sh_r19, Wire),
                    RequestHeader = Packet#diameter_packet.header,
                    {reply, [
                        AnswerHeader#diameter_header{
                            is_proxiable = false,
                            hop_by_hop_id = RequestHeader#diameter_header.hop_by_hop_id,
                            end_to_end_id = RequestHeader#diameter_header.end_to_end_id
                        }
                        | AnswerAvps
                    ]}
            end;
        false ->
            {answer_message, 3002}
    end.

allowed_request(hss, Command) ->
    lists:member(Command, ['UDR', 'PUR', 'SNR']);
allowed_request(application_server, 'PNR') ->
    true;
allowed_request(_, _) ->
    false.

answer_name('UDR') -> 'UDA';
answer_name('PUR') -> 'PUA';
answer_name('SNR') -> 'SNA';
answer_name('PNR') -> 'PNA'.

listener(tcp) ->
    {ok, Socket} = gen_tcp:listen(0, [{active, false}, {reuseaddr, true}]),
    {ok, {_Address, Port}} = inet:sockname(Socket),
    ok = gen_tcp:close(Socket),
    {diameter_tcp, Port};
listener(sctp) ->
    {ok, Socket} = gen_sctp:open([{ip, {127, 0, 0, 1}}, {port, 0}]),
    {ok, Port} = inet:port(Socket),
    ok = gen_sctp:close(Socket),
    {diameter_sctp, Port}.

await_connection(_, _, 0) ->
    {error, connection_timeout};
await_connection(Service, Expected, Attempts) ->
    case length(diameter:service_info(Service, connections)) >= Expected of
        false ->
            timer:sleep(10),
            await_connection(Service, Expected, Attempts - 1);
        true ->
            ok
    end.

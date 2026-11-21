-module(opendsc_cx_peer).
-include_lib("diameter/include/diameter.hrl").
-export([
    start/2,
    listen/1,
    connect_to/3,
    connect_to/4,
    stop/1,
    call/3,
    call/2,
    request_message/3,
    request_count/1,
    set_response/2,
    delay_response/2,
    peer_up/3,
    peer_down/3,
    pick_peer/4,
    prepare_request/3,
    prepare_retransmit/3,
    handle_answer/4,
    handle_error/4,
    handle_request/3
]).

-define(APP_ID, 16777216).

start(Role, Owner) when
    (Role =:= icscf orelse Role =:= scscf orelse Role =:= hss), is_pid(Owner)
->
    Unique = integer_to_binary(erlang:unique_integer([positive, monotonic])),
    RoleName = atom_to_binary(Role),
    Identity = <<RoleName/binary, "-", Unique/binary, ".example.net">>,
    SessionId = <<Identity/binary, ";cx;", Unique/binary>>,
    Private = <<"synthetic-private-", Unique/binary, "@example.net">>,
    Public = <<"sip:synthetic-public-", Unique/binary, "@example.net">>,
    Counter = atomics:new(3, []),
    Service = {?MODULE, Role, Owner, Counter, Identity},
    true = diameter:subscribe(Service),
    ok = diameter:start_service(Service, service_options(Identity)),
    {ok, #{
        service => Service,
        role => Role,
        identity => Identity,
        session_id => SessionId,
        private_identity => Private,
        public_identity => Public,
        counter => Counter,
        transports => []
    }}.

listen(#{service := Service, transports := Transports} = Peer) ->
    Port = free_port(),
    {ok, Ref} = diameter:add_transport(
        Service,
        {listen, [
            {transport_module, diameter_sctp},
            {transport_config, [{ip, {127, 0, 0, 1}}, {port, Port}]}
        ]}
    ),
    {ok, Peer#{port => Port, transports => [Ref | Transports]}}.

connect_to(Peer, Address, Port) ->
    connect_to(Peer, Address, Port, sctp).

connect_to(#{service := Service, transports := Transports} = Peer, Address, Port, Protocol) when
    is_tuple(Address), is_integer(Port), Port > 0
->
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
    ok = await_connection(Service, 100),
    {ok, Peer#{transports => [Ref | Transports]}}.

stop(#{service := Service}) ->
    ok = diameter:stop_service(Service),
    ok = diameter:remove_transport(Service, true),
    true = diameter:unsubscribe(Service),
    ok.

call(#{service := Service} = Peer, Command, Destination) ->
    diameter:call(Service, cx, request_message(Peer, Command, Destination), [{timeout, 5000}]).

call(#{service := Service}, [#diameter_header{} = Header | Avps]) when is_list(Avps) ->
    diameter:call(Service, cx, [Header | Avps], [{timeout, 5000}]);
call(#{service := Service}, [Name | Avps] = Message) when is_atom(Name), is_map(Avps) ->
    diameter:call(Service, cx, Message, [{timeout, 5000}]);
call(#{service := Service}, #diameter_packet{header = Header, avps = Avps}) ->
    diameter:call(Service, cx, [Header | Avps], [{timeout, 5000}]).

request_message(
    #{
        identity := Identity,
        session_id := SessionId,
        private_identity := Private,
        public_identity := Public
    },
    Command,
    Destination
) ->
    Common = #{
        'Session-Id' => SessionId,
        'Vendor-Specific-Application-Id' => vendor_application(),
        'Auth-Session-State' => 1,
        'Origin-Host' => Identity,
        'Origin-Realm' => <<"example.net">>,
        'Destination-Realm' => <<"example.net">>,
        'Destination-Host' => [Destination]
    },
    Fields =
        case Command of
            'UAR' ->
                Common#{
                    'User-Name' => Private,
                    'Public-Identity' => Public,
                    'Visited-Network-Identifier' => <<"synthetic-network">>
                };
            'SAR' ->
                Common#{
                    'User-Name' => [Private],
                    'Public-Identity' => [Public],
                    'Server-Name' => <<"sip:scscf.example.net">>,
                    'Server-Assignment-Type' => 1,
                    'User-Data-Already-Available' => 0
                };
            'LIR' ->
                Common#{'Public-Identity' => Public};
            'MAR' ->
                Common#{
                    'User-Name' => Private,
                    'Public-Identity' => Public,
                    'Server-Name' => <<"sip:scscf.example.net">>,
                    'SIP-Number-Auth-Items' => 1,
                    'SIP-Auth-Data-Item' => #{
                        'SIP-Authentication-Scheme' => [<<"SIP Digest">>]
                    }
                };
            'RTR' ->
                Common#{
                    'Destination-Host' => Destination,
                    'User-Name' => Private,
                    'Deregistration-Reason' => #{'Reason-Code' => 0}
                };
            'PPR' ->
                Common#{
                    'Destination-Host' => Destination,
                    'User-Name' => Private,
                    'User-Data' => [<<"synthetic-profile">>]
                }
        end,
    [Command | Fields].

request_count(#{counter := Counter}) ->
    atomics:get(Counter, 1).

set_response(#{counter := Counter}, normal) ->
    atomics:put(Counter, 2, 0),
    ok;
set_response(#{counter := Counter}, failure) ->
    atomics:put(Counter, 2, 1),
    ok;
set_response(#{counter := Counter}, missing_session_state) ->
    atomics:put(Counter, 2, 2),
    ok;
set_response(#{counter := Counter}, protocol_error) ->
    atomics:put(Counter, 2, 3),
    ok;
set_response(#{counter := Counter}, too_busy) ->
    atomics:put(Counter, 2, 4),
    ok.

delay_response(#{counter := Counter}, Milliseconds) when
    is_integer(Milliseconds), Milliseconds >= 0
->
    atomics:put(Counter, 3, Milliseconds),
    ok.

peer_up(_, _, State) -> State.
peer_down(_, _, State) -> State.
pick_peer([Peer | _], _, _, _) -> {ok, Peer};
pick_peer([], _, _, _) -> false.
prepare_request(Packet, _, _) -> {send, Packet}.
prepare_retransmit(Packet, _, _) -> {send, Packet}.
handle_answer(Packet, _, _, _) -> Packet.
handle_error(Reason, _, _, _) -> {error, Reason}.

handle_request(
    #diameter_packet{msg = [Command | Fields]} = Packet,
    {?MODULE, Role, Owner, Counter, Identity},
    _
) ->
    _ = atomics:add_get(Counter, 1, 1),
    Owner ! {cx_peer_request, Role, Packet},
    timer:sleep(atomics:get(Counter, 3)),
    case allowed_request(Role, Command) of
        true -> answer(Command, Fields, Counter, Identity, Packet#diameter_packet.header);
        false -> {answer_message, 3002}
    end.

allowed_request(hss, Command) ->
    lists:member(Command, ['UAR', 'SAR', 'LIR', 'MAR']);
allowed_request(scscf, Command) ->
    lists:member(Command, ['RTR', 'PPR']);
allowed_request(icscf, _) ->
    false.

answer(Command, Fields, Counter, Identity, RequestHeader) ->
    Result =
        case atomics:get(Counter, 2) of
            1 -> 5012;
            _ -> 2001
        end,
    Answer0 = #{
        'Session-Id' => maps:get('Session-Id', Fields),
        'Vendor-Specific-Application-Id' => vendor_application(),
        'Auth-Session-State' => 1,
        'Origin-Host' => Identity,
        'Origin-Realm' => <<"example.net">>,
        'Result-Code' => [Result]
    },
    Answer1 =
        case {Command, Result} of
            {'UAR', 2001} ->
                Answer0#{'Server-Name' => [<<"sip:scscf.example.net">>]};
            {'LIR', 2001} ->
                Answer0#{'Server-Name' => [<<"sip:scscf.example.net">>]};
            {'SAR', 2001} ->
                Answer0#{
                    'User-Name' => maps:get('User-Name', Fields, []),
                    'User-Data' => [<<"synthetic-profile">>],
                    'Charging-Information' => [
                        #{
                            'Primary-Event-Charging-Function-Name' => [
                                <<"aaa://charge.example.net">>
                            ]
                        }
                    ]
                };
            {'MAR', 2001} ->
                Answer0#{
                    'User-Name' => [maps:get('User-Name', Fields)],
                    'Public-Identity' => [maps:get('Public-Identity', Fields)],
                    'SIP-Number-Auth-Items' => [1],
                    'SIP-Auth-Data-Item' => [
                        #{
                            'SIP-Authentication-Scheme' => [<<"SIP Digest">>],
                            'SIP-Digest-Authenticate' => [
                                #{
                                    'Digest-Realm' => <<"example.net">>,
                                    'Digest-QoP' => <<"auth">>,
                                    'Digest-HA1' => <<"synthetic-ha1">>
                                }
                            ]
                        }
                    ]
                };
            _ ->
                Answer0
        end,
    case atomics:get(Counter, 2) of
        2 ->
            #diameter_packet{bin = Bin} = diameter_codec:encode(
                opendsc_cx_r19, [answer_name(Command) | Answer1]
            ),
            #diameter_packet{avps = Avps} = diameter_codec:decode(opendsc_cx_r19, Bin),
            Header = RequestHeader#diameter_header{
                is_request = false, is_error = false, is_retransmitted = false
            },
            {reply, [Header | [Avp || Avp <- Avps, avp_code(Avp) =/= 277]]};
        3 ->
            {answer_message, 3002};
        4 ->
            {answer_message, 3004};
        _ ->
            {reply, [answer_name(Command) | Answer1]}
    end.

avp_code(#diameter_avp{code = Code}) -> Code;
avp_code([#diameter_avp{code = Code} | _]) -> Code.

answer_name('UAR') -> 'UAA';
answer_name('SAR') -> 'SAA';
answer_name('LIR') -> 'LIA';
answer_name('MAR') -> 'MAA';
answer_name('RTR') -> 'RTA';
answer_name('PPR') -> 'PPA'.

vendor_application() ->
    #{'Vendor-Id' => 10415, 'Auth-Application-Id' => [16777216]}.

service_options(Identity) ->
    [
        {'Origin-Host', Identity},
        {'Origin-Realm', <<"example.net">>},
        {'Host-IP-Address', [{127, 0, 0, 1}]},
        {'Vendor-Id', 10415},
        {'Product-Name', <<"OpenDSC synthetic Cx peer">>},
        {'Auth-Application-Id', [?APP_ID]},
        {restrict_connections, false},
        {decode_format, map},
        {string_decode, false},
        {application, [
            {alias, cx},
            {dictionary, opendsc_cx_r19},
            {module, ?MODULE},
            {answer_errors, callback},
            {request_errors, callback}
        ]}
    ].

free_port() ->
    {ok, Socket} = gen_sctp:open([{ip, {127, 0, 0, 1}}, {port, 0}]),
    {ok, Port} = inet:port(Socket),
    ok = gen_sctp:close(Socket),
    Port.

await_connection(_, 0) ->
    {error, connection_timeout};
await_connection(Service, Attempts) ->
    case diameter:service_info(Service, connections) of
        [_ | _] ->
            ok;
        _ ->
            timer:sleep(20),
            await_connection(Service, Attempts - 1)
    end.

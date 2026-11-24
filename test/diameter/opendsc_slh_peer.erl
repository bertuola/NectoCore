-module(opendsc_slh_peer).
-include_lib("diameter/include/diameter.hrl").
-export([
    start/2,
    start/3,
    listen/1,
    connect_to/3,
    stop/1,
    call/3,
    call/4,
    identity/1,
    request_count/1,
    peer_up/3,
    peer_down/3,
    pick_peer/4,
    prepare_request/3,
    prepare_retransmit/3,
    handle_answer/4,
    handle_error/4,
    handle_request/3
]).

-define(APP_ID, 16777291).

start(Role, Owner) when (Role =:= gmlc orelse Role =:= hss), is_pid(Owner) ->
    start(Role, Owner, valid).

start(Role, Owner, Outcome) when (Role =:= gmlc orelse Role =:= hss), is_pid(Owner) ->
    Unique = integer_to_binary(erlang:unique_integer([positive, monotonic])),
    RoleName = atom_to_binary(Role),
    Identity = <<RoleName/binary, "-", Unique/binary, ".example.net">>,
    SessionId = <<Identity/binary, ";slh;", Unique/binary>>,
    Marker = <<"synthetic-slh-", Unique/binary>>,
    Counter = atomics:new(1, []),
    Service = {?MODULE, Role, Owner, Counter, Identity, SessionId, Marker, Outcome},
    true = diameter:subscribe(Service),
    ok = diameter:start_service(Service, service_options(Identity)),
    {ok, #{
        service => Service,
        role => Role,
        identity => Identity,
        session_id => SessionId,
        marker => Marker,
        counter => Counter,
        transports => []
    }}.

listen(#{service := Service, transports := Transports} = Peer) ->
    Port = free_port(),
    {ok, Ref} = diameter:add_transport(Service, {listen, [
        {transport_module, diameter_tcp},
        {transport_config, [{ip, {127, 0, 0, 1}}, {port, Port}]}
    ]}),
    {ok, Peer#{port => Port, transports => [Ref | Transports]}}.

connect_to(#{service := Service, transports := Transports} = Peer, Address, Port)
when is_tuple(Address), is_integer(Port), Port > 0 ->
    {ok, Ref} = diameter:add_transport(Service, {connect, [
        {transport_module, diameter_tcp},
        {transport_config, [{raddr, Address}, {rport, Port}, inet]},
        {connect_timer, 1000},
        {watchdog_timer, 6000},
        {capx_timeout, 2000}
    ]}),
    Connected = Peer#{transports => [Ref | Transports]},
    ok = await_connection(Service, 100),
    {ok, Connected}.

stop(#{service := Service}) ->
    ok = diameter:stop_service(Service),
    ok = diameter:remove_transport(Service, true),
    true = diameter:unsubscribe(Service),
    ok.

call(#{service := Service} = Peer, 'RIR', DestinationHost) ->
    diameter:call(Service, slh, [
        'RIR'
        | request_fields(Peer, DestinationHost)
    ], [{timeout, 5000}]).

call(#{service := Service} = Peer, 'RIR', DestinationHost, {msisdn, Value})
when is_binary(Value) ->
    Fields = (request_fields(Peer, DestinationHost))#{
        'MSISDN' => Value
    },
    diameter:call(Service, slh, ['RIR' | maps:remove('User-Name', Fields)], [
        {timeout, 5000}
    ]).

request_fields(#{identity := Identity, session_id := SessionId}, DestinationHost) ->
    #{
        'Session-Id' => SessionId,
        'Auth-Session-State' => 1,
        'Origin-Host' => Identity,
        'Origin-Realm' => <<"example.net">>,
        'Destination-Host' => DestinationHost,
        'Destination-Realm' => <<"example.net">>,
        'User-Name' => <<"001010123456789">>,
        'GMLC-Number' => <<"synthetic-gmlc">>
    }.

identity(#{identity := Identity}) ->
    Identity.

request_count(#{counter := Counter}) ->
    atomics:get(Counter, 1).

peer_up(_, _, State) ->
    State.

peer_down(_, _, State) ->
    State.

pick_peer([Peer | _], _, _, _) ->
    {ok, Peer};
pick_peer([], _, _, _) ->
    false.

prepare_request(Packet, _, _) ->
    {send, Packet}.

prepare_retransmit(Packet, _, _) ->
    {send, Packet}.

handle_answer(Packet, _, _, _) ->
    Packet.

handle_error(Reason, _, _, _) ->
    {error, Reason}.

handle_request(
    #diameter_packet{header = #diameter_header{cmd_code = 8388622}, avps = Avps} = Packet,
    {?MODULE, hss, Owner, Counter, Identity, _, _Marker, Outcome},
    _
) ->
    _ = atomics:add_get(Counter, 1, 1),
    Owner ! {slh_peer_request, hss, Packet},
    SessionId = avp_data(263, Avps),
    {reply, ['RIA' | ria_fields(Outcome, SessionId, Identity)]};
handle_request(Packet, {?MODULE, Role, Owner, Counter, _, _, _, _}, _) ->
    _ = atomics:add_get(Counter, 1, 1),
    Owner ! {slh_peer_request, Role, Packet},
    {answer_message, 3002}.

ria_fields(valid, SessionId, Identity) ->
    (ria_base(SessionId, Identity))#{
        'Serving-Node' => #{
            'MME-Name' => <<"mme.example.net">>,
            'MME-Realm' => <<"example.net">>
        }
    };
ria_fields({valid, MMEName}, SessionId, Identity) when is_binary(MMEName) ->
    (ria_base(SessionId, Identity))#{
        'Serving-Node' => #{
            'MME-Name' => MMEName,
            'MME-Realm' => <<"example.net">>
        }
    };
ria_fields(missing_mme, SessionId, Identity) ->
    ria_base(SessionId, Identity);
ria_fields(non_mme, SessionId, Identity) ->
    (ria_base(SessionId, Identity))#{
        'Serving-Node' => #{'SGSN-Name' => <<"sgsn.example.net">>}
    }.

ria_base(SessionId, Identity) ->
    #{
        'Session-Id' => SessionId,
        'Auth-Session-State' => 1,
        'Origin-Host' => Identity,
        'Origin-Realm' => <<"example.net">>,
        'Result-Code' => 2001,
        'RIA-Flags' => 0
    }.

service_options(Identity) ->
    [
        {'Origin-Host', Identity},
        {'Origin-Realm', <<"example.net">>},
        {'Host-IP-Address', [{127, 0, 0, 1}]},
        {'Vendor-Id', 10415},
        {'Product-Name', <<"OpenDSC synthetic SLh peer">>},
        {'Auth-Application-Id', [?APP_ID]},
        {restrict_connections, false},
        {decode_format, map},
        {string_decode, false},
        {application, [
            {alias, slh},
            {dictionary, opendsc_slh_r19},
            {module, ?MODULE},
            {answer_errors, callback}
        ]}
    ].

avp_data(Code, Avps) ->
    [#diameter_avp{data = Data} | _] = [
        opendsc_routing:header(Entry)
     || Entry <- Avps,
        (opendsc_routing:header(Entry))#diameter_avp.code =:= Code
    ],
    Data.

free_port() ->
    {ok, Socket} = gen_tcp:listen(0, [{ip, {127, 0, 0, 1}}, {active, false}]),
    {ok, {{127, 0, 0, 1}, Port}} = inet:sockname(Socket),
    ok = gen_tcp:close(Socket),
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

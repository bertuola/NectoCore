-module(opendsc_s13_peer).
-include_lib("diameter/include/diameter.hrl").
-export([
    start/2,
    listen/1,
    connect_to/3,
    stop/1,
    call/1,
    call/2,
    omit_equipment_status/1,
    delay_response/2,
    request_message/1,
    terminal_imei/1,
    session_id/1,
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

-define(APP_ID, 16777252).

start(Role, Owner) when
    (Role =:= mme orelse Role =:= sgsn orelse Role =:= eir), is_pid(Owner)
->
    Unique = integer_to_binary(erlang:unique_integer([positive, monotonic])),
    RoleName = atom_to_binary(Role),
    Identity = <<RoleName/binary, "-", Unique/binary, ".example.net">>,
    SessionId = <<Identity/binary, ";s13;", Unique/binary>>,
    Imei = terminal_marker(),
    Counter = atomics:new(3, []),
    Service = {?MODULE, Role, Owner, Counter, Identity, SessionId},
    true = diameter:subscribe(Service),
    ok = diameter:start_service(Service, service_options(Identity)),
    {ok, #{
        service => Service,
        role => Role,
        identity => Identity,
        session_id => SessionId,
        imei => Imei,
        counter => Counter,
        transports => []
    }}.

listen(#{service := Service, transports := Transports} = Peer) ->
    Port = free_port(),
    {ok, Ref} = diameter:add_transport(
        Service,
        {listen, [
            {transport_module, diameter_tcp},
            {transport_config, [{ip, {127, 0, 0, 1}}, {port, Port}]}
        ]}
    ),
    {ok, Peer#{port => Port, transports => [Ref | Transports]}}.

connect_to(
    #{service := Service, transports := Transports} = Peer,
    Address,
    Port
) when is_tuple(Address), is_integer(Port), Port > 0 ->
    {ok, Ref} = diameter:add_transport(
        Service,
        {connect, [
            {transport_module, diameter_tcp},
            {transport_config, [{raddr, Address}, {rport, Port}, inet]},
            {connect_timer, 1000},
            {watchdog_timer, 6000},
            {capx_timeout, 2000}
        ]}
    ),
    Connected = Peer#{transports => [Ref | Transports]},
    ok = await_connection(Service, 100),
    {ok, Connected}.

stop(#{service := Service}) ->
    ok = diameter:stop_service(Service),
    ok = diameter:remove_transport(Service, true),
    true = diameter:unsubscribe(Service),
    ok.

call(Peer) ->
    call(Peer, request_message(Peer)).

call(#{service := Service}, Message) ->
    diameter:call(Service, s13, Message, [{timeout, 5000}]).

omit_equipment_status(#{counter := Counter}) ->
    atomics:put(Counter, 2, 3),
    ok.

delay_response(#{counter := Counter}, Milliseconds) when
    is_integer(Milliseconds), Milliseconds >= 0
->
    atomics:put(Counter, 3, Milliseconds),
    ok.

request_message(#{identity := Identity, session_id := SessionId, imei := Imei}) ->
    [
        'ECR'
        | #{
            'Session-Id' => SessionId,
            'Auth-Session-State' => 1,
            'Origin-Host' => Identity,
            'Origin-Realm' => <<"example.net">>,
            'Destination-Realm' => <<"eir.example.net">>,
            'Terminal-Information' => #{'IMEI' => Imei}
        }
    ].

terminal_imei(#{imei := Imei}) ->
    Imei.

session_id(#{session_id := SessionId}) ->
    SessionId.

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
    #diameter_packet{avps = Avps} = Packet,
    {?MODULE, eir, Owner, Counter, Identity, _},
    _
) ->
    _ = atomics:add_get(Counter, 1, 1),
    Owner ! {s13_peer_request, eir, Packet},
    SessionId = avp_data(263, Avps),
    timer:sleep(atomics:get(Counter, 3)),
    Status = atomics:get(Counter, 2),
    Answer = #{
        'Session-Id' => SessionId,
        'Auth-Session-State' => 1,
        'Origin-Host' => Identity,
        'Origin-Realm' => <<"example.net">>,
        'Result-Code' => 2001
    },
    {reply, ['ECA' | maybe_equipment_status(Answer, Status)]};
handle_request(Packet, {?MODULE, Role, Owner, Counter, _, _}, _) ->
    _ = atomics:add_get(Counter, 1, 1),
    Owner ! {s13_peer_request, Role, Packet},
    {answer_message, 3002}.

service_options(Identity) ->
    [
        {'Origin-Host', Identity},
        {'Origin-Realm', <<"example.net">>},
        {'Host-IP-Address', [{127, 0, 0, 1}]},
        {'Vendor-Id', 10415},
        {'Product-Name', <<"OpenDSC synthetic S13 peer">>},
        {'Auth-Application-Id', [?APP_ID]},
        {restrict_connections, false},
        {decode_format, map},
        {string_decode, false},
        {application, [
            {alias, s13},
            {dictionary, opendsc_s13_r19},
            {module, ?MODULE},
            {answer_errors, callback}
        ]}
    ].

terminal_marker() ->
    Unique = erlang:unique_integer([positive, monotonic]),
    integer_to_binary(10000000000000 + (Unique rem 90000000000000)).

maybe_equipment_status(Answer, 3) ->
    Answer;
maybe_equipment_status(Answer, Status) ->
    Answer#{'Equipment-Status' => Status}.

avp_data(Code, Avps) ->
    [#diameter_avp{data = Data} | _] = [
        opendsc_routing:header(Entry)
     || Entry <- Avps,
        (opendsc_routing:header(Entry))#diameter_avp.code =:= Code
    ],
    Data.

free_port() ->
    {ok, Socket} = gen_tcp:listen(0, [{ip, {127, 0, 0, 1}}]),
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

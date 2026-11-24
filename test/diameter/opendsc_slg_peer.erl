-module(opendsc_slg_peer).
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
    session_id/1,
    marker/1,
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

-define(APP_ID, 16777255).

start(Role, Owner) when (Role =:= gmlc orelse Role =:= mme), is_pid(Owner) ->
    start(Role, Owner, success).

start(Role, Owner, Outcome) when
    (Role =:= gmlc orelse Role =:= mme),
    is_pid(Owner),
    (Outcome =:= success orelse Outcome =:= failure)
->
    Unique = integer_to_binary(erlang:unique_integer([positive, monotonic])),
    RoleName = atom_to_binary(Role),
    Identity = <<RoleName/binary, "-", Unique/binary, ".example.net">>,
    SessionId = <<Identity/binary, ";slg;", Unique/binary>>,
    Marker = <<"synthetic-slg-", Unique/binary>>,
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

connect_to(#{service := Service, transports := Transports} = Peer, Address, Port) when
    is_tuple(Address), is_integer(Port), Port > 0
->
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

call(#{role := gmlc} = Peer, 'PLR', DestinationHost) ->
    call(Peer, 'PLR', DestinationHost, #{});
call(#{role := mme} = Peer, 'LRR', DestinationHost) ->
    call(Peer, 'LRR', DestinationHost, #{}).

call(
    #{service := Service, role := gmlc} = Peer,
    'PLR',
    DestinationHost,
    Overrides
) when is_map(Overrides) ->
    ['Provide-Location-Request' | Fields] = provide_location_request(Peer, DestinationHost),
    Request = maps:filter(
        fun(_Name, Value) -> Value =/= undefined end,
        maps:merge(Fields, Overrides)
    ),
    diameter:call(Service, slg, ['Provide-Location-Request' | Request], [{timeout, 5000}]);
call(
    #{service := Service, role := mme} = Peer,
    'LRR',
    DestinationHost,
    Overrides
) when is_map(Overrides) ->
    ['Location-Report-Request' | Fields] = location_report_request(Peer, DestinationHost),
    Request = maps:filter(
        fun(_Name, Value) -> Value =/= undefined end,
        maps:merge(Fields, Overrides)
    ),
    diameter:call(Service, slg, ['Location-Report-Request' | Request], [{timeout, 5000}]).

identity(#{identity := Identity}) ->
    Identity.

session_id(#{session_id := SessionId}) ->
    SessionId.

marker(#{marker := Marker}) ->
    Marker.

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
    #diameter_packet{msg = [Command | Fields]} = Packet,
    {?MODULE, Role, Owner, Counter, Identity, _SessionId, Marker, Outcome},
    _
) ->
    _ = atomics:add_get(Counter, 1, 1),
    Owner ! {slg_peer_request, Role, Packet},
    answer(Role, Command, Fields, Identity, Marker, Outcome).

provide_location_request(
    #{identity := Identity, session_id := SessionId, marker := Marker},
    DestinationHost
) ->
    [
        'Provide-Location-Request'
        | #{
            'Session-Id' => SessionId,
            'Auth-Session-State' => 1,
            'Origin-Host' => Identity,
            'Origin-Realm' => <<"example.net">>,
            'Destination-Host' => DestinationHost,
            'Destination-Realm' => <<"example.net">>,
            'SLg-Location-Type' => 0,
            'LCS-EPS-Client-Name' => #{'LCS-Name-String' => <<"synthetic-gmlc">>},
            'LCS-Client-Type' => 0,
            'User-Name' => <<"001010123456789">>,
            'LCS-Codeword' => Marker
        }
    ].

location_report_request(
    #{identity := Identity, session_id := SessionId, marker := Marker},
    DestinationHost
) ->
    [
        'Location-Report-Request'
        | #{
            'Session-Id' => SessionId,
            'Auth-Session-State' => 1,
            'Origin-Host' => Identity,
            'Origin-Realm' => <<"example.net">>,
            'Destination-Host' => DestinationHost,
            'Destination-Realm' => <<"example.net">>,
            'Location-Event' => 0,
            'Location-Estimate' => Marker
        }
    ].

answer(Role, Command, Fields, Identity, Marker, Outcome) ->
    ResultCode =
        case Outcome of
            success -> 2001;
            failure -> 5012
        end,
    Base = #{
        'Session-Id' => maps:get('Session-Id', Fields),
        'Auth-Session-State' => 1,
        'Origin-Host' => Identity,
        'Origin-Realm' => <<"example.net">>,
        'Result-Code' => ResultCode
    },
    Answer =
        case {Role, Command, Outcome} of
            {mme, Command, success} when
                Command =:= 'PLR'; Command =:= 'Provide-Location-Request'
            ->
                Base#{'Location-Estimate' => Marker};
            {gmlc, Command, success} when
                Command =:= 'LRR'; Command =:= 'Location-Report-Request'
            ->
                Base#{'LRA-Flags' => 0};
            _ ->
                Base
        end,
    {reply, [answer_command(Command) | Answer]}.

answer_command('PLR') ->
    'PLA';
answer_command('LRR') ->
    'LRA';
answer_command('Provide-Location-Request') ->
    'Provide-Location-Answer';
answer_command('Location-Report-Request') ->
    'Location-Report-Answer'.

service_options(Identity) ->
    [
        {'Origin-Host', Identity},
        {'Origin-Realm', <<"example.net">>},
        {'Host-IP-Address', [{127, 0, 0, 1}]},
        {'Vendor-Id', 10415},
        {'Product-Name', <<"OpenDSC synthetic SLg peer">>},
        {'Auth-Application-Id', [?APP_ID]},
        {restrict_connections, false},
        {decode_format, map},
        {string_decode, false},
        {application, [
            {alias, slg},
            {dictionary, opendsc_slg_r19},
            {module, ?MODULE},
            {answer_errors, callback},
            {request_errors, callback}
        ]}
    ].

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

-module(opendsc_sh_peer).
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
    (Role =:= application_server orelse Role =:= hss), is_pid(Owner)
->
    Unique = integer_to_binary(erlang:unique_integer([positive, monotonic])),
    Identity = <<(atom_to_binary(Role, utf8))/binary, "-", Unique/binary, ".example.net">>,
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
    #diameter_packet{
        header = #diameter_header{
            application_id = ?APP_ID,
            cmd_code = Command,
            is_request = true,
            is_proxiable = true
        },
        avps = [
            avp(263, undefined, SessionId),
            avp(260, undefined, vendor_application()),
            avp(277, undefined, <<1:32>>),
            avp(264, undefined, Identity),
            avp(296, undefined, <<"hss.example.net">>),
            avp(293, undefined, Destination)
        ]
    }.

vendor_application() ->
    [
        avp(266, undefined, <<10415:32>>),
        avp(258, undefined, <<?APP_ID:32>>)
    ].

avp(Code, Vendor, Data) ->
    #diameter_avp{code = Code, vendor_id = Vendor, data = Data}.

service_options(Identity) ->
    [
        {application, [{alias, sh}, {dictionary, opendsc_sh_r19}]},
        {origin_host, iolist_to_binary(Identity)},
        {origin_realm, <<"example.net">>},
        {vendor_id, 10415},
        {product_name, "OpenDSC Sh Synthetic Peer"},
        {capabilities_cb, {?MODULE, []}},
        {transport_options, [{reuseaddr, true}]},
        {dict, opendsc_sh_r19}
    ].

peer_up(_Service, _Peer, State) -> State.
peer_down(_Service, _Peer, State) -> State.
pick_peer(_Local, _Remote, _Service, _Candidates) -> false.
prepare_request(_Service, Request, _State) -> {send, Request}.
prepare_retransmit(_Service, Request, _State) -> {send, Request}.
handle_answer(_Service, _Request, _Answer, State) -> {ok, State}.
handle_error(_Service, _Request, _Error, State) -> {ok, State}.
handle_request(_Service, _Request, State) -> {reply, 5011, State}.

free_port() ->
    {ok, Socket} = gen_tcp:listen(0, [{active, false}, {reuseaddr, true}]),
    {ok, {_Address, Port}} = inet:sockname(Socket),
    ok = gen_tcp:close(Socket),
    Port.

await_connection(Service, Attempts) ->
    case diameter:service_info(Service, connections) of
        [] when Attempts > 0 ->
            timer:sleep(10),
            await_connection(Service, Attempts - 1);
        _ ->
            ok
    end.

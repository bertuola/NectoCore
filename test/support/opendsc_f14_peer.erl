-module(opendsc_f14_peer).
-include_lib("diameter/include/diameter.hrl").
-export([
    start/2,
    connect_to/3,
    stop/1,
    call_air/1,
    call_ulr/1,
    call_ulr_with_host_matrix/4,
    call_unknown_destination/3,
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

-define(APP_ID, 16777251).

start(Role, Owner) when (Role =:= mme orelse Role =:= hss), is_pid(Owner) ->
    Unique = integer_to_binary(erlang:unique_integer([positive, monotonic])),
    RoleName = atom_to_binary(Role),
    Identity = <<RoleName/binary, "-", Unique/binary, ".example.net">>,
    Counter = atomics:new(1, []),
    Service = {?MODULE, Role, Owner, Counter, Identity},
    true = diameter:subscribe(Service),
    ok = diameter:start_service(Service, service_options(Identity)),
    {ok, #{
        service => Service,
        role => Role,
        identity => Identity,
        counter => Counter,
        transports => []
    }}.

connect_to(#{service := Service, transports := Transports} = Peer, Address, Port) ->
    {ok, Ref} = diameter:add_transport(Service, {connect, [
        {transport_module, diameter_tcp},
        {transport_config, [{raddr, Address}, {rport, Port}, inet]},
        {connect_timer, 1000},
        {watchdog_timer, 6000},
        {capx_timeout, 2000}
    ]}),
    ok = await_connection(Service, 100),
    {ok, Peer#{transports => [Ref | Transports]}}.

stop(#{service := Service}) ->
    ok = diameter:stop_service(Service),
    ok = diameter:remove_transport(Service, true),
    true = diameter:unsubscribe(Service),
    ok.

call_air(#{service := Service, identity := Identity}) ->
    call(
        Service,
        opendsc_s6a_peer:matrix_request('AIR', Identity, 700, 800, false)
    ).

call_ulr(#{service := Service, identity := Identity}) ->
    Packet = opendsc_s6a_peer:matrix_request('ULR', Identity, 701, 801, false),
    call(
        Service,
        set_avp(
            set_avp(Packet, 1405, 10415, <<4:32>>),
            283,
            undefined,
            <<"home.example.net">>
        )
    ).

call_ulr_with_host_matrix(
    #{service := Service, identity := Identity},
    SessionId,
    DestinationHost,
    Realm
) ->
    Packet = opendsc_s6a_peer:matrix_request('ULR', Identity, 703, 803, false),
    Updated = set_avp(
        set_avp(
            set_avp(Packet, 263, undefined, SessionId),
            283,
            undefined,
            <<"home.example.net">>
        ),
        296,
        undefined,
        <<"example.net">>
    ),
    call(
        Service,
        Updated#diameter_packet{
            avps = Updated#diameter_packet.avps ++
                host_matrix_avps(Identity, DestinationHost, Realm)
        }
    ).

call_unknown_destination(#{service := Service, identity := Identity}, Command, Destination)
        when Command =:= 'CLR'; Command =:= 'IDR' ->
    Packet = opendsc_s6a_peer:matrix_request(Command, Identity, 702, 802, false),
    call(
        Service,
        set_avp(
            set_avp(Packet, 293, undefined, Destination),
            283,
            undefined,
            <<"example.net">>
        )
    ).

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
    #diameter_packet{header = Header} = Packet,
    {?MODULE, Role, Owner, Counter, Identity},
    _
) ->
    _ = atomics:add_get(Counter, 1, 1),
    Owner ! {f14_peer_request, Role, Packet},
    Command =
        case {Role, Header#diameter_header.cmd_code} of
            {hss, 316} -> 'ULA';
            {hss, 318} -> 'AIA';
            {mme, 317} -> 'CLA';
            {mme, 319} -> 'IDA';
            _ -> undefined
        end,
    case Command of
        undefined ->
            {answer_message, 3002};
        _ ->
            Answer0 = opendsc_s6a_peer:matrix_answer(Packet, Command, 2001),
            Answer = case Role of
                hss when Command =:= 'ULA' ->
                    set_avp(
                        Answer0,
                        263,
                        undefined,
                        <<"k1.aaaaaaaaaaaaaaaaaaaaaaaaaa.home.example.net;f14">>
                    );
                hss ->
                    Answer0;
                mme ->
                    set_avp(Answer0, 264, undefined, Identity)
            end,
            Owner ! {f14_peer_answer, Role, Answer},
            {reply, [
                Answer#diameter_packet.header
                | Answer#diameter_packet.avps
            ]}
    end.

service_options(Identity) ->
    [
        {'Origin-Host', Identity},
        {'Origin-Realm', <<"example.net">>},
        {'Host-IP-Address', [{127, 0, 0, 1}]},
        {'Vendor-Id', 10415},
        {'Product-Name', <<"OpenDSC synthetic F14 peer">>},
        {'Auth-Application-Id', [?APP_ID]},
        {restrict_connections, false},
        {decode_format, map},
        {string_decode, false},
        {application, [
            {alias, s6a},
            {dictionary, opendsc_s6a_r19},
            {module, ?MODULE},
            {answer_errors, callback}
        ]}
    ].

call(Service, #diameter_packet{header = Header, avps = Avps}) ->
    diameter:call(Service, s6a, [Header | Avps], [{timeout, 5000}]).

set_avp(#diameter_packet{avps = Avps} = Packet, Code, VendorId, Value) ->
    Updated = [
        case Avp of
            #diameter_avp{code = Code, vendor_id = VendorId} ->
                Avp#diameter_avp{data = Value, value = undefined};
            _ ->
                Avp
        end
     || Avp <- Avps
    ],
    Packet#diameter_packet{avps = Updated}.

host_matrix_avps(Host, DestinationHost, Realm) ->
    ProxyInfo = group_avp(
        284,
        undefined,
        [avp(280, undefined, Host), avp(33, undefined, <<"proxy-state">>)]
    ),
    FailedAvp = group_avp(279, undefined, [avp(1666, 10415, Host)]),
    HomeAgentHost = group_avp(
        348,
        undefined,
        [avp(293, undefined, Host), avp(283, undefined, Realm)]
    ),
    Mip6AgentInfo = group_avp(486, undefined, [HomeAgentHost]),
    [
        avp(293, undefined, DestinationHost),
        avp(282, undefined, Host),
        ProxyInfo,
        avp(294, undefined, Host),
        avp(
            292,
            undefined,
            <<"aaa://", Host/binary, ":3868;transport=tcp;protocol=diameter">>
        ),
        avp(1666, 10415, Host),
        avp(1664, 10415, Host),
        avp(3125, 10415, Host),
        avp(
            1727,
            10415,
            <<"aaa://", Host/binary, ";transport=tcp;protocol=diameter">>
        ),
        FailedAvp,
        Mip6AgentInfo
    ].

avp(Code, VendorId, Data) ->
    #diameter_avp{code = Code, vendor_id = VendorId, data = Data}.

group_avp(Code, VendorId, Children) ->
    {Command, Flags, ApplicationId} = opendsc_s6a_r19:msg_header('ULR'),
    Header = #diameter_header{
        version = 1,
        cmd_code = Command,
        application_id = ApplicationId,
        hop_by_hop_id = 1,
        end_to_end_id = 1,
        is_request = Flags band 128 =/= 0,
        is_proxiable = Flags band 64 =/= 0
    },
    #diameter_packet{bin = Wire} = diameter_codec:encode(
        opendsc_s6a_r19,
        [Header | Children]
    ),
    <<_:20/binary, Data/binary>> = Wire,
    avp(Code, VendorId, Data).

await_connection(_Service, 0) ->
    error(connection_timeout);
await_connection(Service, Attempts) ->
    case diameter:service_info(Service, connections) of
        [_ | _] ->
            ok;
        _ ->
            timer:sleep(20),
            await_connection(Service, Attempts - 1)
    end.

-module(opendsc_test_peer).
-include_lib("diameter/include/diameter.hrl").
-export([
    packet/1,
    recv/2,
    recv/3,
    cer/3,
    answer/3,
    peer_up/3,
    peer_down/3,
    pick_peer/4,
    prepare_request/3,
    prepare_retransmit/3,
    handle_answer/4,
    handle_error/4,
    handle_request/3
]).

packet(Msg) ->
    #diameter_packet{bin = Bin} = diameter_codec:encode(diameter_gen_base_rfc6733, Msg),
    Bin.
cer(Host, Realm, Address) ->
    packet([
        'CER',
        {'Origin-Host', Host},
        {'Origin-Realm', Realm},
        {'Host-IP-Address', [Address]},
        {'Vendor-Id', 10415},
        {'Product-Name', <<"test">>},
        {'Auth-Application-Id', [16#FFFFFFFF]}
    ]).
answer(#diameter_header{} = H, Name, Fields) ->
    packet(#diameter_packet{
        header = H#diameter_header{is_request = false},
        msg = [Name | Fields]
    }).
recv(Socket, Timeout) ->
    recv(Socket, Timeout, diameter_gen_base_rfc6733).
recv(Socket, Timeout, Dictionary) ->
    case gen_tcp:recv(Socket, 4, Timeout) of
        {ok, <<V:8, Len:24>>} when Len >= 20 ->
            case gen_tcp:recv(Socket, Len - 4, Timeout) of
                {ok, Rest} ->
                    {ok,
                        diameter_codec:decode(
                            Dictionary, <<V:8, Len:24, Rest/binary>>
                        )};
                Error ->
                    Error
            end;
        Error ->
            Error
    end.
peer_up(_, _, State) -> State.
peer_down(_, _, State) -> State.
pick_peer([Peer | _], _, _, _) -> {ok, Peer};
pick_peer([], _, _, _) -> false.
prepare_request(Packet, _, _) -> {send, Packet}.
prepare_retransmit(Packet, _, _) -> {send, Packet}.
handle_answer(Packet, _, _, _) -> Packet.
handle_error(Reason, _, _, _) -> {error, Reason}.
handle_request(#diameter_packet{msg = ['CLR' | Request]}, _, _) when is_map(Request) ->
    maybe_delay(),
    {reply, ['CLA' | #{
        'Session-Id' => maps:get('Session-Id', Request),
        'Origin-Host' => <<"mme.example.net">>,
        'Origin-Realm' => <<"example.net">>,
        'Auth-Session-State' => maps:get('Auth-Session-State', Request),
        'Result-Code' => 2001
    }]};
handle_request(#diameter_packet{msg = ['TST-Request' | Request]}, _, _) when is_map(Request) ->
    {reply, ['TST-Answer' | #{
        'Session-Id' => maps:get('Session-Id', Request),
        'Origin-Host' => <<"mme.example.net">>,
        'Origin-Realm' => <<"example.net">>,
        'Result-Code' => 2001
    }]};
handle_request(_, _, _) ->
    {answer_message, 3002}.

maybe_delay() ->
    case application:get_env(opendsc_test_peer, delay_ms) of
        {ok, Delay} when is_integer(Delay), Delay > 0 ->
            timer:sleep(Delay);
        _ ->
            ok
    end.

-module(opendsc_s6a_peer).
-include_lib("diameter/include/diameter.hrl").
-export([request/4, request/5, answer/1, answer/2, encode/1, decode/1, values/2, auth_vector/0]).

-define(APP_ID, 16777251).
-define(VENDOR, 10415).
-define(SESSION, <<"synthetic-private-session-marker">>).
-define(SUBSCRIBER, <<"synthetic-private-subscriber-marker">>).

request(Command, Hop, End, Retransmitted) when Command =:= 316; Command =:= 318 ->
    request(<<"mme.example.net">>, Command, Hop, End, Retransmitted).

request(OriginHost, Command, Hop, End, Retransmitted)
        when Command =:= 316; Command =:= 318 ->
    #diameter_packet{
        header = #diameter_header{
            version = 1,
            cmd_code = Command,
            application_id = ?APP_ID,
            hop_by_hop_id = Hop,
            end_to_end_id = End,
            is_request = true,
            is_proxiable = true,
            is_error = false,
            is_retransmitted = Retransmitted
        },
        avps = [
            base_avp(263, ?SESSION),
            base_avp(277, <<0:32>>),
            base_avp(264, OriginHost),
            base_avp(296, <<"example.net">>),
            base_avp(283, <<"home.example.net">>),
            base_avp(1, ?SUBSCRIBER)
        ] ++ command_avps(Command) ++ [
            proxy_info(<<"proxy-a.example.net">>, <<"proxy-state-a">>),
            proxy_info(<<"proxy-b.example.net">>, <<"proxy-state-b">>),
            optional_s6a_avp(9999, <<"opaque-private-marker">>)
        ]
    }.

answer(Packet) ->
    answer(Packet, 2001).

answer(#diameter_packet{header = H, avps = RequestAvps}, ResultCode) ->
    IsError = ResultCode >= 3000 andalso ResultCode < 5000,
    #diameter_packet{
        header = H#diameter_header{is_request = false,
            is_error = IsError, is_retransmitted = false},
        avps = [base_avp(263, ?SESSION), base_avp(268, <<ResultCode:32>>)] ++
            case IsError of
                true -> [];
                false ->
                    [base_avp(277, <<0:32>>)] ++
                        case H#diameter_header.cmd_code of
                            318 -> [auth_vector()];
                            316 -> []
                        end
            end ++ [base_avp(264, <<"hss.example.net">>),
                base_avp(296, <<"home.example.net">>)] ++
            [optional_base_avp(9998, <<"opaque-answer-marker">>)] ++
            values(284, #diameter_packet{avps = RequestAvps})
    }.

encode(#diameter_packet{header = H, avps = Avps}) ->
    #diameter_packet{bin = Bin} = diameter_codec:encode(opendsc_s6a, [H | Avps]),
    Bin.

decode(Bin) ->
    diameter_codec:decode(opendsc_s6a, Bin).

values(Code, #diameter_packet{avps = Avps}) ->
    [A || Entry <- Avps, A <- [opendsc_routing:header(Entry)],
        A#diameter_avp.code =:= Code].

auth_vector() ->
    group(1413, [
        group(1414, [
            s6a_avp(1447, <<"synthetic-private-rand-marker">>),
            s6a_avp(1448, <<"synthetic-private-xres-marker">>),
            s6a_avp(1449, <<"synthetic-private-autn-marker">>),
            s6a_avp(1450, <<"synthetic-private-kasme-marker">>)
        ])
    ]).

command_avps(316) ->
    [s6a_avp(1032, <<1004:32>>), s6a_avp(1405, <<0:32>>),
        s6a_avp(1407, <<16#21, 16#F3, 16#54>>)];
command_avps(318) ->
    [s6a_avp(1407, <<16#21, 16#F3, 16#54>>)].

base_avp(Code, Data) ->
    #diameter_avp{code = Code, data = Data, is_mandatory = true}.

optional_base_avp(Code, Data) ->
    #diameter_avp{code = Code, data = Data, is_mandatory = false}.

s6a_avp(Code, Data) ->
    #diameter_avp{
        code = Code,
        vendor_id = ?VENDOR,
        data = Data,
        is_mandatory = true
    }.

optional_s6a_avp(Code, Data) ->
    #diameter_avp{
        code = Code,
        vendor_id = ?VENDOR,
        data = Data,
        is_mandatory = false
    }.

proxy_info(Host, State) ->
    #diameter_avp{code = 284, data = encode_avps([
        base_avp(280, Host), base_avp(33, State)
    ]), is_mandatory = true}.

group(Code, Members) ->
    #diameter_avp{code = Code, vendor_id = ?VENDOR, data = encode_avps(Members),
        is_mandatory = true}.

encode_avps(Avps) ->
    H = #diameter_header{
        version = 1,
        cmd_code = 316,
        application_id = ?APP_ID,
        hop_by_hop_id = 1,
        end_to_end_id = 1,
        is_request = true,
        is_proxiable = true
    },
    #diameter_packet{bin = Bin} = diameter_codec:encode(opendsc_s6a, [H | Avps]),
    <<_:20/binary, Body/binary>> = Bin,
    Body.

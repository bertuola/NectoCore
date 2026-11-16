-module(opendsc_s6a_peer).
-include_lib("diameter/include/diameter.hrl").
-export([
    request/4,
    request/5,
    matrix_request/5,
    matrix_answer/3,
    encode_matrix/1,
    answer/1,
    answer/2,
    encode/1,
    decode/1,
    values/2,
    auth_vector/0
]).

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
            base_avp(277, <<1:32>>),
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

matrix_request(Command, OriginHost, Hop, End, Retransmitted) ->
    {Code, Flags, ApplicationId} = opendsc_s6a_r19:msg_header(Command),
    Header = #diameter_header{
        version = 1,
        cmd_code = Code,
        application_id = ApplicationId,
        hop_by_hop_id = Hop,
        end_to_end_id = End,
        is_request = Flags band 128 =/= 0,
        is_proxiable = Flags band 64 =/= 0,
        is_error = false,
        is_retransmitted = Retransmitted
    },
    Required = [
        matrix_avp(Name)
     || {Name, 1} <- opendsc_s6a_r19:avp_arity(Command)
    ],
    Avps = [
        case Avp of
            #diameter_avp{code = 263, vendor_id = undefined} ->
                Avp#diameter_avp{data = <<"f12-matrix;1">>};
            #diameter_avp{code = 264, vendor_id = undefined} ->
                Avp#diameter_avp{data = OriginHost};
            #diameter_avp{code = 296, vendor_id = undefined} ->
                Avp#diameter_avp{data = <<"example.net">>};
            #diameter_avp{code = 283, vendor_id = undefined} ->
                Avp#diameter_avp{data = <<"home.example.net">>};
            #diameter_avp{code = 1405, vendor_id = ?VENDOR} ->
                Avp#diameter_avp{data = <<22:32>>};
            _ ->
                Avp
        end
     || Avp <- Required
    ],
    #diameter_packet{bin = Wire} = diameter_codec:encode(opendsc_s6a_r19, [Header | Avps]),
    diameter_codec:decode(opendsc_s6a_r19, Wire).

matrix_answer(#diameter_packet{header = RequestHeader, avps = RequestAvps}, Command, ResultCode) ->
    {Code, Flags, ApplicationId} = opendsc_s6a_r19:msg_header(Command),
    Header = RequestHeader#diameter_header{
        cmd_code = Code,
        application_id = ApplicationId,
        is_request = Flags band 128 =/= 0,
        is_proxiable = Flags band 64 =/= 0,
        is_error = false,
        is_retransmitted = false
    },
    SessionId = case [
        A#diameter_avp.data
     || A <- RequestAvps,
        A#diameter_avp.code =:= 263,
        A#diameter_avp.vendor_id =:= undefined
    ] of
        [Value | _] -> Value;
        [] -> <<"f12-matrix;1">>
    end,
    Required = [
        matrix_avp(Name)
     || {Name, 1} <- opendsc_s6a_r19:avp_arity(Command),
        Name =/= 'Result-Code'
    ],
    Avps0 = [
        case Avp of
            #diameter_avp{code = 263, vendor_id = undefined} ->
                Avp#diameter_avp{data = SessionId};
            #diameter_avp{code = 264, vendor_id = undefined} ->
                Avp#diameter_avp{data = <<"hss.example.net">>};
            #diameter_avp{code = 268, vendor_id = undefined} ->
                Avp#diameter_avp{data = <<ResultCode:32>>};
            #diameter_avp{code = 296, vendor_id = undefined} ->
                Avp#diameter_avp{data = <<"home.example.net">>};
            _ ->
                Avp
        end
     || Avp <- Required
    ],
    Result = matrix_avp('Result-Code'),
    Avps = Avps0 ++ [Result#diameter_avp{data = <<ResultCode:32>>}],
    #diameter_packet{bin = Wire} = diameter_codec:encode(opendsc_s6a_r19, [Header | Avps]),
    diameter_codec:decode(opendsc_s6a_r19, Wire).

encode_matrix(#diameter_packet{header = Header, avps = Avps}) ->
    #diameter_packet{bin = Wire} = diameter_codec:encode(opendsc_s6a_r19, [Header | Avps]),
    Wire.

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
                    [base_avp(277, <<1:32>>)] ++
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
    [s6a_avp(1032, <<1004:32>>), s6a_avp(1405, <<22:32>>),
        s6a_avp(1407, <<16#21, 16#F3, 16#54>>)];
command_avps(318) ->
    [s6a_avp(1407, <<16#21, 16#F3, 16#54>>)].

matrix_avp(Name) ->
    {Code, Flags, VendorId} = opendsc_s6a_r19:avp_header(Name),
    {Name, Type} = opendsc_s6a_r19:avp_name(Code, VendorId),
    #diameter_avp{
        code = Code,
        vendor_id = VendorId,
        data = matrix_avp_data(Name, Type),
        is_mandatory = Flags band 64 =/= 0
    }.

matrix_avp_data('Session-Id', _) ->
    <<"f12-matrix;1">>;
matrix_avp_data('Origin-Host', _) ->
    <<"origin.example.net">>;
matrix_avp_data('Origin-Realm', _) ->
    <<"origin.example.net">>;
matrix_avp_data('Destination-Host', _) ->
    <<"destination.example.net">>;
matrix_avp_data('Destination-Realm', _) ->
    <<"destination.example.net">>;
matrix_avp_data('User-Name', _) ->
    <<"synthetic-user">>;
matrix_avp_data('Service-Selection', _) ->
    <<"synthetic">>;
matrix_avp_data('RAT-Type', _) ->
    <<1004:32>>;
matrix_avp_data('Visited-PLMN-Id', _) ->
    <<16#21, 16#F3, 16#54>>;
matrix_avp_data('Subscription-Data', 'Grouped') ->
    matrix_group_data([matrix_avp('Subscriber-Status')]);
matrix_avp_data(Name, 'Grouped') ->
    Members = [
        matrix_avp(Member)
     || {Member, 1} <- opendsc_s6a_r19:avp_arity(Name)
    ],
    matrix_group_data(Members);
matrix_avp_data('Auth-Session-State', 'Enumerated') ->
    <<1:32>>;
matrix_avp_data(Name, 'Enumerated') ->
    matrix_enum_data(Name, 0);
matrix_avp_data(_Name, 'Unsigned32') ->
    <<0:32>>;
matrix_avp_data(_Name, 'Integer32') ->
    <<0:32>>;
matrix_avp_data(_Name, 'Unsigned64') ->
    <<0:64>>;
matrix_avp_data(_Name, 'Integer64') ->
    <<0:64>>;
matrix_avp_data(_Name, 'Address') ->
    <<0, 1, 0, 0, 0, 0>>;
matrix_avp_data(_Name, 'Time') ->
    <<0:32>>;
matrix_avp_data(_Name, _) ->
    <<>>.

matrix_enum_data(Name, Value) when Value =< 10000 ->
    try opendsc_s6a_r19:enumerated_avp(encode, Name, Value) of
        Data -> Data
    catch
        error:badarg -> matrix_enum_data(Name, Value + 1)
    end;
matrix_enum_data(Name, _Value) ->
    erlang:error({missing_matrix_enum, Name}).

matrix_group_data(Members) ->
    Header = #diameter_header{
        version = 1,
        cmd_code = 316,
        application_id = ?APP_ID,
        hop_by_hop_id = 1,
        end_to_end_id = 1,
        is_request = true,
        is_proxiable = true
    },
    #diameter_packet{bin = Wire} = diameter_codec:encode(
        opendsc_s6a_r19, [Header | Members]
    ),
    <<_:20/binary, Body/binary>> = Wire,
    Body.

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

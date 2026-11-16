-module(opendsc_s6a_validation).
-moduledoc <<
    "Validate decoded S6a/S6d packets against the Release 19 application dictionary and protocol envelope.\n",
    "Returns protocol error details for request handling without exposing AVP values to diagnostics.\n\n",
    "## Configuration\n\nThis module reads no configuration.\n"
>>.
-include_lib("diameter/include/diameter.hrl").
-export([validate/2]).

-doc "Validate one decoded S6a/S6d request or answer. Returns `ok` or a protocol result code with the offending AVP when available. Introduced in 0.1.0.".
-spec validate(#diameter_packet{}, request | answer) ->
    ok | {error, #{result_code := 3000..5999, failed_avp => #diameter_avp{}}}.
validate(#diameter_packet{} = Packet, Direction) when Direction =:= request; Direction =:= answer ->
    case decode_packet(Packet) of
        {error, Code} ->
            validation_error(Code, undefined);
        #diameter_packet{} = Decoded ->
            validate_decoded(Decoded, Direction)
    end.

validate_decoded(#diameter_packet{errors = Errors} = Packet, Direction) ->
    case first_decode_error(Errors) of
        none ->
            case validate_header(Packet, Direction) of
                ok ->
                    case invalid_integer_avp(Packet#diameter_packet.avps) of
                        none ->
                            case validate_command_conditions(Packet, Direction) of
                                ok -> validate_answer_envelope(Packet, Direction);
                                {error, Code, Avp} -> validation_error(Code, Avp)
                            end;
                        #diameter_avp{} = Avp ->
                            validation_error(5004, Avp)
                    end;
                {error, Code} ->
                    validation_error(Code, undefined)
            end;
        {Code, Avp} ->
            validation_error(Code, Avp)
    end.

decode_packet(
    #diameter_packet{
        header = #diameter_header{is_request = false, is_error = true}
    } = Packet
) ->
    Packet;
decode_packet(#diameter_packet{bin = Bin}) when is_binary(Bin), byte_size(Bin) >= 20 ->
    try diameter_codec:decode(opendsc_s6a_r19, Bin) of
        #diameter_packet{} = Decoded -> Decoded
    catch
        error:badarg -> {error, 5004}
    end;
decode_packet(#diameter_packet{} = Packet) ->
    Packet.

first_decode_error(false) ->
    none;
first_decode_error([]) ->
    none;
first_decode_error([Error | _]) ->
    decode_error(Error).

decode_error({Code, #diameter_avp{} = Avp}) when Code >= 3000, Code =< 5999 ->
    {Code, Avp};
decode_error(Code) when is_integer(Code), Code >= 3000, Code =< 5999 ->
    {Code, undefined};
decode_error(_) ->
    {5004, undefined}.

validate_header(
    #diameter_packet{
        header = #diameter_header{
            application_id = 16777251,
            cmd_code = Command,
            is_request = IsRequest,
            is_proxiable = true
        }
    },
    Direction
) when Command >= 316, Command =< 323 ->
    case {Direction, IsRequest} of
        {request, true} -> ok;
        {answer, false} -> ok;
        _ -> {error, 3008}
    end;
validate_header(
    #diameter_packet{
        header = #diameter_header{application_id = 16777251, cmd_code = Command}
    },
    _
) when Command >= 316, Command =< 323 ->
    {error, 3008};
validate_header(#diameter_packet{header = #diameter_header{application_id = 16777251}}, _) ->
    {error, 3001};
validate_header(_, _) ->
    {error, 3001}.

validate_command_conditions(
    #diameter_packet{header = #diameter_header{cmd_code = 318}, avps = Avps},
    request
) ->
    EutranGroups = find_avps(1408, 10415, Avps),
    UtranGroups = find_avps(1409, 10415, Avps),
    case
        {
            any_group_contains(1411, EutranGroups),
            any_group_contains(1411, UtranGroups),
            any_group_contains(1412, EutranGroups),
            any_group_contains(1412, UtranGroups)
        }
    of
        {true, true, _, _} -> {error, 5004, hd(UtranGroups)};
        {_, _, true, true} -> {error, 5004, hd(UtranGroups)};
        _ -> ok
    end;
validate_command_conditions(_, _) ->
    ok.

any_group_contains(Code, Groups) ->
    lists:any(fun(Group) -> group_contains(Code, Group) end, Groups).

group_contains(Code, Group) ->
    case grouped_children(Group) of
        {grouped, Children} -> find_avps(Code, 10415, Children) =/= [];
        not_grouped -> false
    end.

validate_answer_envelope(#diameter_packet{} = _Packet, request) ->
    ok;
validate_answer_envelope(
    #diameter_packet{header = Header, avps = Avps},
    answer
) ->
    ResultCodes = find_avps(268, undefined, Avps),
    ExperimentalResults = find_avps(297, undefined, Avps),
    case {ResultCodes, ExperimentalResults} of
        {[], []} ->
            validation_error(5005, #diameter_avp{code = 268, data = <<0:32>>});
        {[_], [_]} ->
            validation_error(5004, undefined);
        {[_], []} ->
            case result_code_error_bit(Header, hd(ResultCodes)) of
                ok -> ok;
                {error, Code} -> validation_error(Code, hd(ResultCodes))
            end;
        {[], [_]} ->
            ok
    end.

result_code_error_bit(
    #diameter_header{is_error = IsError},
    #diameter_avp{} = ResultCode
) ->
    case avp_integer(ResultCode) of
        Code when is_integer(Code, 2000, 2999), not IsError -> ok;
        Code when is_integer(Code, 3000, 3999), IsError -> ok;
        Code when is_integer(Code, 4000, 5999), not IsError -> ok;
        _ -> {error, 5004}
    end.

find_avps(Code, VendorId, Avps) ->
    [
        Avp
     || Entry <- Avps,
        Avp <- [avp_header(Entry)],
        Avp#diameter_avp.code =:= Code,
        Avp#diameter_avp.vendor_id =:= VendorId
    ].

avp_header([#diameter_avp{} = Avp | _]) -> Avp;
avp_header(#diameter_avp{} = Avp) -> Avp.

avp_integer(#diameter_avp{value = Value}) when is_integer(Value) ->
    Value;
avp_integer(#diameter_avp{data = <<Value:32>>}) ->
    Value;
avp_integer(_) ->
    undefined.

invalid_integer_avp([]) ->
    none;
invalid_integer_avp([Entry | Rest]) ->
    case grouped_children(Entry) of
        {grouped, Children} ->
            case invalid_integer_avp(Children) of
                none -> invalid_integer_avp(Rest);
                Invalid -> Invalid
            end;
        not_grouped ->
            Avp = avp_header(Entry),
            case integer_data_valid(Avp) of
                true -> invalid_integer_avp(Rest);
                false -> Avp
            end
    end.

grouped_children([#diameter_avp{type = 'Grouped'} | Children]) ->
    {grouped, Children};
grouped_children(#diameter_avp{type = 'Grouped', data = Children}) when is_list(Children) ->
    {grouped, Children};
grouped_children(_) ->
    not_grouped.

integer_data_valid(#diameter_avp{type = 'Enumerated'} = Avp) ->
    integer_data_valid(Avp, {4, -16#80000000, 16#7FFFFFFF}) andalso
        enumerated_value_valid(Avp);
integer_data_valid(#diameter_avp{type = Type} = Avp) ->
    case integer_type(Type) of
        none ->
            true;
        Range ->
            integer_data_valid(Avp, Range)
    end.

integer_data_valid(
    #diameter_avp{value = Value, data = Data},
    {Width, Min, Max}
) ->
    value_in_range(Value, Min, Max) andalso data_width_valid(Data, Width).

enumerated_value_valid(
    #diameter_avp{code = Code, vendor_id = VendorId, data = Data} = Avp
) ->
    case dictionary_avp_name(Code, VendorId) of
        {'RAT-Type', 'Enumerated'} ->
            true;
        {Name, 'Enumerated'} ->
            case enumerated_data(Avp, Data) of
                {ok, Encoded} ->
                    enumerated_value_defined(Name, Encoded);
                error ->
                    false
            end;
        _ ->
            true
    end.

dictionary_avp_name(Code, VendorId) ->
    [Name] = [Dictionary:avp_name(Code, VendorId) || Dictionary <- [opendsc_s6a_r19]],
    Name.

enumerated_data(_, Data) when is_binary(Data), byte_size(Data) =:= 4 ->
    {ok, Data};
enumerated_data(#diameter_avp{value = Value}, _) when is_integer(Value, 0, 16#FFFFFFFF) ->
    {ok, <<Value:32>>};
enumerated_data(_, _) ->
    error.

enumerated_value_defined(Name, Data) ->
    lists:any(
        fun(Dictionary) ->
            try Dictionary:enumerated_avp(decode, Name, Data) of
                _ -> true
            catch
                error:badarg -> false;
                error:undef -> false
            end
        end,
        [
            opendsc_s6a_r19,
            diameter_gen_base_rfc6733,
            etsi,
            rfc4004_mip,
            rfc7683_oc,
            rfc8583
        ]
    ).

integer_type('Unsigned32') -> {4, 0, 16#FFFFFFFF};
integer_type('Integer32') -> {4, -16#80000000, 16#7FFFFFFF};
integer_type('Time') -> {4, 0, 16#FFFFFFFF};
integer_type('Unsigned64') -> {8, 0, 16#FFFFFFFFFFFFFFFF};
integer_type('Integer64') -> {8, -16#8000000000000000, 16#7FFFFFFFFFFFFFFF};
integer_type(_) -> none.

value_in_range(undefined, _Min, _Max) ->
    true;
value_in_range(Value, Min, Max) when is_integer(Value, Min, Max) ->
    true;
value_in_range(_, _, _) ->
    false.

data_width_valid(undefined, _Width) ->
    true;
data_width_valid(Data, Width) when is_binary(Data) ->
    byte_size(Data) =:= Width;
data_width_valid(_, _) ->
    false.

validation_error(Code, #diameter_avp{} = Avp) ->
    {error, #{result_code => Code, failed_avp => Avp}};
validation_error(Code, _) ->
    {error, #{result_code => Code}}.

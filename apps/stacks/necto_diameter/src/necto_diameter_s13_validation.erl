-module(necto_diameter_s13_validation).
-moduledoc <<
    "Validate decoded S13/S13' ECR and ECA packets against the Release 19 application dictionary and protocol envelope.\n",
    "Validation errors contain protocol result codes and, when available, the offending AVP with its value removed.\n\n",
    "## Configuration\n\nThis module reads no configuration.\n"
>>.
-include_lib("diameter/include/diameter.hrl").
-export([validate/2]).

-doc "Validate one decoded S13/S13' request or answer. Returns `ok` or a protocol result code with the offending AVP when available. Introduced in 0.1.0.".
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
                    case validate_common(Packet) of
                        ok ->
                            case Direction of
                                request -> validate_request(Packet);
                                answer -> validate_answer(Packet)
                            end;
                        Error ->
                            Error
                    end;
                {error, Code} ->
                    validation_error(Code, undefined)
            end;
        {Code, Avp} ->
            validation_error(Code, Avp)
    end.

validate_header(
    #diameter_packet{
        header = #diameter_header{
            application_id = 16777252,
            cmd_code = 324,
            is_request = IsRequest,
            is_proxiable = true,
            is_error = IsError
        }
    },
    Direction
) ->
    case {Direction, IsRequest} of
        {request, true} when IsError =:= false -> ok;
        {answer, false} -> ok;
        _ -> {error, 3008}
    end;
validate_header(
    #diameter_packet{header = #diameter_header{application_id = 16777252}},
    _
) ->
    {error, 3008};
validate_header(_, _) ->
    {error, 3001}.

validate_common(#diameter_packet{header = Header, avps = Avps}) ->
    case find_avps([27, 291], undefined, Avps) of
        [Prohibited | _] ->
            validation_error(5008, Prohibited);
        [] when Header#diameter_header.is_error =:= true ->
            ok;
        [] ->
            validate_auth_session_state(Avps)
    end.

validate_auth_session_state(Avps) ->
    case find_avps(277, undefined, Avps) of
        [State] ->
            case avp_integer(State) of
                1 -> ok;
                _ -> validation_error(5004, State)
            end;
        [_, Duplicate | _] ->
            validation_error(5009, Duplicate);
        [] ->
            validation_error(5005, #diameter_avp{code = 277, data = <<1:32>>})
    end.

validate_request(#diameter_packet{avps = Avps}) ->
    case find_avp_entries(1401, 10415, Avps) of
        [Terminal] ->
            validate_terminal_information(Terminal);
        [_, Duplicate | _] ->
            validation_error(5009, avp_header(Duplicate));
        [] ->
            validation_error(5005, #diameter_avp{code = 1401, vendor_id = 10415})
    end.

validate_terminal_information(Entry) ->
    case grouped_children(Entry) of
        {grouped, Children} ->
            Imeis = find_avps(1402, 10415, Children),
            SoftwareVersions = find_avps(1403, 10415, Children),
            case Imeis of
                [Imei] ->
                    case valid_digits(Imei, [14, 15]) of
                        true ->
                            case SoftwareVersions of
                                [] ->
                                    ok;
                                [SoftwareVersion] ->
                                    case valid_digits(SoftwareVersion, [2]) of
                                        true -> ok;
                                        false -> validation_error(5004, SoftwareVersion)
                                    end;
                                [_, Duplicate | _] ->
                                    validation_error(5009, Duplicate)
                            end;
                        false ->
                            validation_error(5004, Imei)
                    end;
                [_, Duplicate | _] ->
                    validation_error(5009, Duplicate);
                [] ->
                    validation_error(5005, #diameter_avp{code = 1402, vendor_id = 10415})
            end;
        not_grouped ->
            validation_error(5004, avp_header(Entry))
    end.

validate_answer(#diameter_packet{header = Header, avps = Avps}) ->
    ResultCodes = find_avps(268, undefined, Avps),
    ExperimentalResults = find_avp_entries(297, undefined, Avps),
    EquipmentStatuses = find_avps(1445, 10415, Avps),
    case {ResultCodes, ExperimentalResults} of
        {[_First, Duplicate | _], _} ->
            validation_error(5009, Duplicate);
        {_, [_First, Duplicate | _]} ->
            validation_error(5009, avp_header(Duplicate));
        {[], []} ->
            validation_error(5005, #diameter_avp{code = 268, data = <<0:32>>});
        {[_], [_]} ->
            validation_error(5004, undefined);
        {[Result], []} ->
            validate_result_code(Header, Result, EquipmentStatuses);
        {[], [Experimental]} ->
            validate_experimental_result(Header, Experimental, EquipmentStatuses)
    end.

validate_result_code(Header, Result, EquipmentStatuses) ->
    case avp_integer(Result) of
        2001 ->
            case Header#diameter_header.is_error of
                true ->
                    validation_error(5004, Result);
                false ->
                    validate_success_status(EquipmentStatuses);
                _ ->
                    validation_error(5004, Result)
            end;
        Code when is_integer(Code), Code >= 3000, Code =< 5999 ->
            case result_code_error_bit(Header, Code) of
                ok ->
                    case EquipmentStatuses of
                        [] -> ok;
                        [Status | _] -> validation_error(5008, Status)
                    end;
                {error, ErrorCode} ->
                    validation_error(ErrorCode, Result)
            end;
        _ ->
            validation_error(5004, Result)
    end.

result_code_error_bit(#diameter_header{is_error = true}, Code) when Code =< 3999 ->
    ok;
result_code_error_bit(#diameter_header{is_error = false}, Code) when Code >= 4000 ->
    ok;
result_code_error_bit(_, _) ->
    {error, 5004}.

validate_experimental_result(Header, Entry, EquipmentStatuses) ->
    case {Header#diameter_header.is_error, EquipmentStatuses} of
        {true, _} ->
            validation_error(5005, #diameter_avp{code = 268, data = <<0:32>>});
        {false, []} ->
            case grouped_children(Entry) of
                {grouped, Children} ->
                    case
                        {
                            find_avps(266, undefined, Children),
                            find_avps(298, undefined, Children)
                        }
                    of
                        {[_Vendor, Duplicate | _], _} ->
                            validation_error(5009, Duplicate);
                        {_, [_Code, Duplicate | _]} ->
                            validation_error(5009, Duplicate);
                        {[#diameter_avp{data = <<10415:32>>}], [Code]} ->
                            case avp_integer(Code) of
                                Value when is_integer(Value) -> ok;
                                _ -> validation_error(5004, Code)
                            end;
                        {[], _} ->
                            validation_error(5005, #diameter_avp{code = 266});
                        {[_], []} ->
                            validation_error(5005, #diameter_avp{code = 298});
                        {[Vendor | _], _} ->
                            validation_error(5004, Vendor)
                    end;
                not_grouped ->
                    validation_error(5004, avp_header(Entry))
            end;
        {false, [Status | _]} ->
            validation_error(5008, Status)
    end.

validate_success_status([]) ->
    validation_error(5005, #diameter_avp{code = 1445, vendor_id = 10415});
validate_success_status([Status]) ->
    case avp_integer(Status) of
        Value when is_integer(Value), Value >= 0, Value =< 2 -> ok;
        _ -> validation_error(5004, Status)
    end;
validate_success_status([_, Duplicate | _]) ->
    validation_error(5009, Duplicate).

valid_digits(#diameter_avp{data = Data}, Lengths) when is_binary(Data) ->
    lists:member(byte_size(Data), Lengths) andalso
        lists:all(fun(Byte) -> Byte >= $0 andalso Byte =< $9 end, binary_to_list(Data));
valid_digits(_, _) ->
    false.

decode_packet(#diameter_packet{bin = Bin}) when is_binary(Bin), byte_size(Bin) >= 20 ->
    try diameter_codec:decode(opendsc_s13_r19, Bin) of
        #diameter_packet{} = Decoded -> Decoded
    catch
        error:badarg -> {error, 5004}
    end;
decode_packet(#diameter_packet{bin = Bin}) when is_binary(Bin) ->
    {error, 5004};
decode_packet(#diameter_packet{} = Packet) ->
    Packet.

first_decode_error(false) ->
    none;
first_decode_error([]) ->
    none;
first_decode_error([Error | _]) ->
    decode_error(Error).

decode_error({Code, #diameter_avp{} = Avp}) when Code >= 3000, Code =< 5999 ->
    case {Code, Avp#diameter_avp.code, Avp#diameter_avp.vendor_id, Avp#diameter_avp.data} of
        {ErrorCode, 1401, 10415, [Member | _]} when
            ErrorCode =:= 5005; ErrorCode =:= 5009
        ->
            {Code, avp_header(Member)};
        {ErrorCode, 1401, 10415, _} when ErrorCode =:= 5005 ->
            {Code, #diameter_avp{code = 1402, vendor_id = 10415}};
        _ ->
            {Code, Avp}
    end;
decode_error(Code) when is_integer(Code), Code >= 3000, Code =< 5999 ->
    {Code, undefined};
decode_error(_) ->
    {5004, undefined}.

find_avps(Codes, VendorId, Avps) when is_list(Codes) ->
    [avp_header(Entry) || Entry <- Avps, matches_any(Codes, VendorId, Entry)];
find_avps(Code, VendorId, Avps) ->
    [avp_header(Entry) || Entry <- Avps, matches(Code, VendorId, Entry)].

find_avp_entries(Code, VendorId, Avps) ->
    [Entry || Entry <- Avps, matches(Code, VendorId, Entry)].

matches_any(Codes, VendorId, Entry) ->
    lists:any(fun(Code) -> matches(Code, VendorId, Entry) end, Codes).

matches(Code, VendorId, Entry) ->
    #diameter_avp{code = EntryCode, vendor_id = EntryVendor} = avp_header(Entry),
    EntryCode =:= Code andalso EntryVendor =:= VendorId.

avp_header([#diameter_avp{} = Avp | _]) ->
    Avp;
avp_header(#diameter_avp{} = Avp) ->
    Avp.

grouped_children([#diameter_avp{type = 'Grouped'} | Children]) ->
    {grouped, Children};
grouped_children(#diameter_avp{type = 'Grouped', data = Children}) when is_list(Children) ->
    {grouped, Children};
grouped_children(_) ->
    not_grouped.

avp_integer(#diameter_avp{value = Value}) when is_integer(Value) ->
    Value;
avp_integer(#diameter_avp{data = <<Value:32>>}) ->
    Value;
avp_integer(_) ->
    undefined.

validation_error(Code, #diameter_avp{data = Data} = Avp) when is_binary(Data) ->
    {error, #{result_code => Code, failed_avp => Avp#diameter_avp{value = undefined}}};
validation_error(Code, #diameter_avp{} = Avp) ->
    {error, #{result_code => Code, failed_avp => Avp}};
validation_error(Code, _) ->
    {error, #{result_code => Code}}.

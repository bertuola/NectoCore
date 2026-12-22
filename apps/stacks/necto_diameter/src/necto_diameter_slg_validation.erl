-module(necto_diameter_slg_validation).
-moduledoc """
Validate decoded 3GPP TS 29.172 SLg PLR/PLA and LRR/LRA envelopes.

OTP Diameter owns wire decoding and command grammar. This module enforces
the reviewed SLg command headers, singleton cardinalities, common AVPs and
answer result rules. It does not interpret location data or authorization.

## Configuration

This module reads no configuration.
""".
-include_lib("diameter/include/diameter.hrl").
-export([validate/2]).

-define(APP_ID, 16777255).
-define(VENDOR_ID, 10415).

-doc "Validate one decoded SLg request or answer envelope. Introduced in 0.1.0.".
-spec validate(#diameter_packet{}, request | answer) ->
    ok | {error, #{result_code := 3000..5999, failed_avp => #diameter_avp{}}}.
validate(#diameter_packet{} = Packet, Direction) when
    Direction =:= request; Direction =:= answer
->
    case decode_packet(Packet) of
        {error, Code, Avp} ->
            validation_error(Code, Avp);
        #diameter_packet{} = Decoded ->
            validate_decoded(Decoded, Direction)
    end.

validate_decoded(#diameter_packet{errors = Errors} = Packet, Direction) ->
    case first_decode_error(Errors) of
        none ->
            case validate_header(Packet, Direction) of
                {ok, Command} ->
                    case validate_grammar(Packet#diameter_packet.avps, Command) of
                        ok ->
                            case validate_common(Packet#diameter_packet.avps) of
                                ok ->
                                    case Direction of
                                        request -> ok;
                                        answer -> validate_result(Packet)
                                    end;
                                Error ->
                                    Error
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
            application_id = ?APP_ID,
            cmd_code = Command,
            is_request = IsRequest,
            is_proxiable = true,
            is_error = IsError
        }
    },
    Direction
) when Command =:= 8388620; Command =:= 8388621 ->
    case {Direction, IsRequest, IsError} of
        {request, true, false} -> {ok, request_command(Command)};
        {answer, false, _} -> {ok, answer_command(Command)};
        _ -> {error, 3008}
    end;
validate_header(#diameter_packet{header = #diameter_header{application_id = ?APP_ID}}, _) ->
    {error, 3008};
validate_header(_, _) ->
    {error, 3001}.

request_command(8388620) -> 'Provide-Location-Request';
request_command(8388621) -> 'Location-Report-Request'.

answer_command(8388620) -> 'Provide-Location-Answer';
answer_command(8388621) -> 'Location-Report-Answer'.

validate_grammar(Avps, Command) ->
    grammar_error(opendsc_slg_r19:avp_arity(Command), Avps).

grammar_error([], _) ->
    ok;
grammar_error([{'AVP', _} | Rest], Avps) ->
    grammar_error(Rest, Avps);
grammar_error([{Name, Cardinality} | Rest], Avps) ->
    {Code, _, Vendor} = opendsc_slg_r19:avp_header(Name),
    Entries = find_avps(Code, Vendor, Avps),
    case cardinality_error(Cardinality, length(Entries)) of
        none ->
            grammar_error(Rest, Avps);
        missing ->
            validation_error(5005, #diameter_avp{code = Code, vendor_id = Vendor});
        duplicate ->
            validation_error(5009, duplicate_avp(Entries));
        invalid ->
            validation_error(5004, hd(Entries))
    end.

cardinality_error(1, 0) ->
    missing;
cardinality_error(1, Count) when Count > 1 -> duplicate;
cardinality_error({0, 1}, Count) when Count > 1 -> duplicate;
cardinality_error({Min, Max}, Count) when is_integer(Min), is_integer(Max), Count < Min ->
    missing;
cardinality_error({Min, Max}, Count) when is_integer(Min), is_integer(Max), Count > Max ->
    duplicate;
cardinality_error({Min, '*'}, Count) when is_integer(Min), Count < Min ->
    missing;
cardinality_error({Min, '*'}, _Count) when is_integer(Min) ->
    none;
cardinality_error(_, _) ->
    none.

validate_common(Avps) ->
    case singleton(277, undefined, Avps) of
        {ok, State} ->
            case avp_integer(State) of
                1 -> ok;
                _ -> validation_error(5004, State)
            end;
        {error, Code, Avp} ->
            validation_error(Code, Avp)
    end.

validate_result(#diameter_packet{header = Header, avps = Avps}) ->
    Results = find_avps(268, undefined, Avps),
    Experimental = find_avps(297, undefined, Avps),
    case {Results, Experimental} of
        {[], []} ->
            validation_error(5005, #diameter_avp{code = 268});
        {[_, Duplicate | _], _} ->
            validation_error(5009, Duplicate);
        {_, [_, Duplicate | _]} ->
            validation_error(5009, Duplicate);
        {[_], [_]} ->
            validation_error(5004, undefined);
        {[Result], []} ->
            validate_result_code(Header, Result);
        {[], [Entry]} ->
            validate_experimental_result(Header, Entry)
    end.

validate_result_code(Header, Result) ->
    case avp_integer(Result) of
        Code when is_integer(Code), Code >= 2000, Code =< 5999 ->
            validate_error_flag(Header, Code, Result);
        _ ->
            validation_error(5004, Result)
    end.

validate_error_flag(Header, Code, Result) ->
    ExpectedError = Code >= 3000 andalso Code =< 3999,
    case Header#diameter_header.is_error =:= ExpectedError of
        true -> ok;
        false -> validation_error(5004, Result)
    end.

validate_experimental_result(Header, Entry) ->
    case grouped_children(Entry) of
        {grouped, Children} ->
            case {singleton(266, undefined, Children), singleton(298, undefined, Children)} of
                {{ok, #diameter_avp{data = <<?VENDOR_ID:32>>}}, {ok, CodeAvp}} ->
                    case avp_integer(CodeAvp) of
                        Code when is_integer(Code), Code > 0 ->
                            validate_error_flag(Header, Code, CodeAvp);
                        _ ->
                            validation_error(5004, CodeAvp)
                    end;
                {{error, Code, Avp}, _} ->
                    validation_error(Code, Avp);
                {_, {error, Code, Avp}} ->
                    validation_error(Code, Avp);
                {{ok, Vendor}, _} ->
                    validation_error(5004, Vendor)
            end;
        not_grouped ->
            validation_error(5004, avp_header(Entry))
    end.

decode_packet(#diameter_packet{bin = Bin}) when is_binary(Bin), byte_size(Bin) >= 20 ->
    try diameter_codec:decode(opendsc_slg_r19, Bin) of
        #diameter_packet{} = Decoded ->
            Decoded
    catch
        error:badarg -> {error, 5004, undefined}
    end;
decode_packet(#diameter_packet{bin = Bin}) when is_binary(Bin) ->
    {error, 5004, undefined};
decode_packet(#diameter_packet{} = Packet) ->
    Packet.

first_decode_error(false) ->
    none;
first_decode_error([]) ->
    none;
first_decode_error([{Code, #diameter_avp{} = Avp} | _]) when
    Code >= 3000, Code =< 5999
->
    {Code, Avp};
first_decode_error([Code | _]) when is_integer(Code), Code >= 3000, Code =< 5999 ->
    {Code, undefined};
first_decode_error([_ | Rest]) ->
    first_decode_error(Rest).

find_avps(Code, Vendor, Avps) ->
    [avp_header(Entry) || Entry <- Avps, matches(Code, Vendor, Entry)].

matches(Code, Vendor, Entry) ->
    #diameter_avp{code = EntryCode, vendor_id = EntryVendor} = avp_header(Entry),
    EntryCode =:= Code andalso EntryVendor =:= Vendor.

singleton(Code, Vendor, Avps) ->
    case find_avps(Code, Vendor, Avps) of
        [Avp] -> {ok, Avp};
        [_, Duplicate | _] -> {error, 5009, Duplicate};
        [] -> {error, 5005, #diameter_avp{code = Code, vendor_id = Vendor}}
    end.

duplicate_avp([_, Duplicate | _]) ->
    Duplicate.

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

validation_error(Code, #diameter_avp{} = Avp) ->
    {error, #{result_code => Code, failed_avp => Avp#diameter_avp{data = <<>>, value = undefined}}};
validation_error(Code, _) ->
    {error, #{result_code => Code}}.

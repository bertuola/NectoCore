-module(necto_diameter_slh_validation).
-moduledoc """
Validate decoded 3GPP TS 29.173 SLh RIR/RIA envelopes.

The OTP Diameter dictionary owns wire decoding and command grammar; this
module adds SLh header, required identity, NO_STATE_MAINTAINED and MME-only
result rules.

## Configuration

This module reads no configuration.
""".
-include_lib("diameter/include/diameter.hrl").
-export([validate/2]).

-doc "Validate an RIR request or RIA answer envelope. Introduced in 0.1.0.".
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
                    case validate_common(Packet, Command) of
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
            application_id = 16777291,
            cmd_code = 8388622,
            is_request = IsRequest,
            is_proxiable = true,
            is_error = IsError
        }
    },
    Direction
) ->
    case {Direction, IsRequest, IsError} of
        {request, true, false} -> {ok, 'RIR'};
        {answer, false, _} -> {ok, 'RIA'};
        _ -> {error, 3008}
    end;
validate_header(#diameter_packet{header = #diameter_header{application_id = 16777291}}, _) ->
    {error, 3008};
validate_header(_, _) ->
    {error, 3001}.

validate_common(#diameter_packet{avps = Avps}, Command) ->
    Grammar = opendsc_slh_r19:avp_arity(Command),
    case grammar_error(Grammar, Avps) of
        none ->
            case singleton(277, undefined, Avps) of
                {ok, #diameter_avp{} = State} ->
                    case avp_integer(State) of
                        1 -> ok;
                        _ -> validation_error(5004, State)
                    end;
                {error, Code, Avp} ->
                    validation_error(Code, Avp)
            end;
        {Code, Avp} ->
            validation_error(Code, Avp)
    end.

validate_request(#diameter_packet{avps = Avps}) ->
    case has_one_of([{1, undefined}, {701, 10415}], Avps) of
        ok -> ok;
        {error, Code, Avp} -> validation_error(Code, Avp);
        missing -> validation_error(5005, undefined)
    end.

has_one_of([], _) ->
    missing;
has_one_of([{Code, Vendor} | Rest], Avps) ->
    case singleton(Code, Vendor, Avps) of
        {ok, _} -> ok;
        {error, 5009, Avp} -> {error, 5009, Avp};
        _ -> has_one_of(Rest, Avps)
    end.

validate_answer(#diameter_packet{header = Header, avps = Avps}) ->
    case validate_result(Header, Avps) of
        ok ->
            case success_answer(Avps) of
                true -> validate_mme_result(Avps);
                false -> ok
            end;
        Error ->
            Error
    end.

success_answer(Avps) ->
    case find_avps(268, undefined, Avps) of
        [Result] ->
            case avp_integer(Result) of
                Code when is_integer(Code), Code >= 2000, Code < 3000 -> true;
                _ -> false
            end;
        [] ->
            lists:any(
                fun(Entry) ->
                    case grouped_children(Entry) of
                        {grouped, Children} ->
                            case singleton(298, undefined, Children) of
                                {ok, Code} -> avp_integer(Code) =:= 2001;
                                _ -> false
                            end;
                        not_grouped ->
                            false
                    end
                end,
                find_avps(297, undefined, Avps)
            )
    end.

validate_result(Header, Avps) ->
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
            case avp_integer(Result) of
                Code when is_integer(Code), Code >= 2000, Code =< 5999 ->
                    ExpectedError = Code >= 3000 andalso Code =< 3999,
                    case Header#diameter_header.is_error =:= ExpectedError of
                        true -> ok;
                        false -> validation_error(5004, Result)
                    end;
                _ ->
                    validation_error(5004, Result)
            end;
        {[], [Entry]} ->
            validate_experimental_result(Entry)
    end.

validate_experimental_result(Entry) ->
    case grouped_children(Entry) of
        {grouped, Children} ->
            case {singleton(266, undefined, Children), singleton(298, undefined, Children)} of
                {{ok, #diameter_avp{data = <<10415:32>>}}, {ok, Code}} ->
                    case avp_integer(Code) of
                        Value when is_integer(Value), Value > 0 -> ok;
                        _ -> validation_error(5004, Code)
                    end;
                {{error, ErrorCode, Avp}, _} ->
                    validation_error(ErrorCode, Avp);
                {_, {error, ErrorCode, Avp}} ->
                    validation_error(ErrorCode, Avp);
                {{ok, Vendor}, _} ->
                    validation_error(5004, Vendor)
            end;
        not_grouped ->
            validation_error(5004, avp_header(Entry))
    end.

validate_mme_result(Avps) ->
    ServingEntries = [
        Entry
     || Entry <- Avps,
        matches(2401, 10415, Entry)
    ],
    Additional = find_avps(2406, 10415, Avps),
    case {ServingEntries, Additional} of
        {[], []} ->
            validation_error(5005, #diameter_avp{code = 2401, vendor_id = 10415});
        {[ServingEntry], []} ->
            ServingAvp = avp_header(ServingEntry),
            Children =
                case ServingEntry of
                    [#diameter_avp{} | GroupChildren] ->
                        GroupChildren;
                    #diameter_avp{data = GroupChildren} when is_list(GroupChildren) ->
                        GroupChildren;
                    #diameter_avp{} ->
                        []
                end,
            case grouped_children(ServingEntry) of
                {grouped, Children} ->
                    case mme_name(Children) of
                        {ok, _} -> ok;
                        none -> validation_error(5004, ServingAvp);
                        {error, Avp} -> validation_error(5009, Avp)
                    end;
                not_grouped ->
                    validation_error(5004, avp_header(ServingAvp))
            end;
        {_, [_, Duplicate | _]} ->
            validation_error(5009, Duplicate);
        {_, _} ->
            validation_error(5004, undefined)
    end.

mme_name(Children) ->
    case find_avps(2402, 10415, Children) of
        [Avp] ->
            case avp_data(Avp) of
                Identity when is_binary(Identity), byte_size(Identity) > 0 ->
                    case necto_diameter_identity:valid(Identity) of
                        true -> {ok, Identity};
                        false -> {error, Avp}
                    end;
                _ ->
                    none
            end;
        [_, Duplicate | _] ->
            {error, Duplicate};
        [] ->
            none
    end.

grammar_error([], _) ->
    none;
grammar_error([{Name, Cardinality} | Rest], Avps) ->
    case field_count(Name, Avps) of
        0 when Cardinality =:= 1 ->
            {Code, _, Vendor} = opendsc_slh_r19:avp_header(Name),
            {5005, #diameter_avp{code = Code, vendor_id = Vendor}};
        Count when Cardinality =:= 1, Count > 1 ->
            {Code, _, Vendor} = opendsc_slh_r19:avp_header(Name),
            {5009, duplicate_avp(Code, Vendor, Avps)};
        Count when Cardinality =:= {0, 1}, Count > 1 ->
            {Code, _, Vendor} = opendsc_slh_r19:avp_header(Name),
            {5009, duplicate_avp(Code, Vendor, Avps)};
        _ ->
            grammar_error(Rest, Avps)
    end.

field_count(Name, Avps) ->
    length([Entry || Entry <- Avps, (avp_header(Entry))#diameter_avp.name =:= Name]).

duplicate_avp(Code, Vendor, Avps) ->
    [_, Duplicate | _] = find_avps(Code, Vendor, Avps),
    Duplicate.

singleton(Code, Vendor, Avps) ->
    case find_avps(Code, Vendor, Avps) of
        [Avp] -> {ok, Avp};
        [_, Duplicate | _] -> {error, 5009, Duplicate};
        [] -> {error, 5005, #diameter_avp{code = Code, vendor_id = Vendor}}
    end.

find_avps(Code, Vendor, Avps) ->
    [avp_header(Entry) || Entry <- Avps, matches(Code, Vendor, Entry)].

matches(Code, Vendor, Entry) ->
    #diameter_avp{code = EntryCode, vendor_id = EntryVendor} = avp_header(Entry),
    EntryCode =:= Code andalso EntryVendor =:= Vendor.

decode_packet(#diameter_packet{bin = Bin}) when is_binary(Bin), byte_size(Bin) >= 20 ->
    try diameter_codec:decode(opendsc_slh_r19, Bin) of
        #diameter_packet{} = Decoded -> Decoded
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

avp_data(#diameter_avp{value = Value}) when is_binary(Value) ->
    Value;
avp_data(#diameter_avp{data = Data}) ->
    Data.

validation_error(Code, #diameter_avp{} = Avp) ->
    {error, #{result_code => Code, failed_avp => Avp#diameter_avp{data = <<>>, value = undefined}}};
validation_error(Code, _) ->
    {error, #{result_code => Code}}.

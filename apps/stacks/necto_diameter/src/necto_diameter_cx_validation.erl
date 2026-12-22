-module(necto_diameter_cx_validation).
-moduledoc """
Validate decoded Cx application messages and generic protocol-error answers.

The supported Release 19 profile and its unresolved extension boundaries are
recorded in `specs/019-cx-ims-interface/research.md`. This module does not
perform subscriber-state or HSS authentication decisions.

## Configuration

This module reads no configuration.
""".
-include_lib("diameter/include/diameter.hrl").
-export([validate/2, validate/3, wire_failed_avp/2]).

-doc """
Validate a Cx request or answer from its wire bytes and return a payload-free
error when invalid. Packets without a binary are rejected because a decoded
AVP list alone does not establish that the message grammar was checked.
The version and message-length checks use RFC 6733 sections 3 and 7.2.
The `failed_avp` is a sanitized reference, not a wire-ready Failed-AVP;
`failed_avp_path` identifies its original occurrence where available.
Introduced in 0.1.0.
""".
-spec validate(#diameter_packet{}, request | answer) ->
    ok | {error, #{result_code := 3000..5999, failed_avp => #diameter_avp{}}}.
validate(#diameter_packet{} = Packet, Direction) when Direction =:= request; Direction =:= answer ->
    validate(Packet, Direction, proxy).

-doc """
Validate in the configured role. A transparent relay preserves unknown
mandatory AVPs; a proxy must understand them under RFC 6733 section 6.1.
All other grammar and value checks remain in force. Introduced in 0.1.0.
""".
-spec validate(#diameter_packet{}, request | answer, relay | proxy) ->
    ok | {error, #{result_code := 3000..5999, failed_avp => #diameter_avp{}}}.
validate(#diameter_packet{} = Packet, Direction, Role) when
    (Direction =:= request orelse Direction =:= answer),
    (Role =:= relay orelse Role =:= proxy)
->
    case decode_packet(Packet) of
        {error, Code} ->
            validation_error(Code, undefined);
        #diameter_packet{} = Decoded ->
            sanitize_result(validate_decoded(Decoded, Direction, Role), Decoded)
    end.

-doc """
Resolve a validation error against the same original packet for use in a
wire Failed-AVP, or create the minimum example for a missing AVP.
The returned AVP may contain sensitive wire data and must not be logged.
Introduced in 0.1.0.
""".
-spec wire_failed_avp(#diameter_packet{}, map()) ->
    {ok, #diameter_avp{}} | {error, unavailable}.
wire_failed_avp(Packet, #{failed_avp := Reference, failed_avp_path := Path}) ->
    case decode_packet(Packet) of
        #diameter_packet{avps = Avps} ->
            case avp_at_path(Path, Avps) of
                #diameter_avp{} = Avp ->
                    case same_reference(Reference, Avp) of
                        true -> {ok, Avp};
                        false -> {error, unavailable}
                    end;
                _ ->
                    {error, unavailable}
            end;
        _ ->
            {error, unavailable}
    end;
wire_failed_avp(_, #{result_code := 5005, failed_avp := #diameter_avp{} = Reference}) ->
    missing_example(Reference);
wire_failed_avp(_, _) ->
    {error, unavailable}.

sanitize_result({error, #{failed_avp := #diameter_avp{} = Avp} = Error}, Packet) ->
    Reference = Avp#diameter_avp{data = <<>>, value = undefined},
    Context = maps:get(failed_avp_context, Error, []),
    Safe = maps:remove(failed_avp_context, Error#{failed_avp := Reference}),
    case find_context_path(Avp, Packet#diameter_packet.avps, Context) of
        {ok, Path} -> {error, Safe#{failed_avp_path => Path}};
        not_found -> {error, Safe}
    end;
sanitize_result(Result, _) ->
    Result.

find_context_path(Avp, Entries, []) ->
    find_avp_path(Avp, Entries);
find_context_path(Avp, Entries, [Context | Rest]) ->
    find_context_entry(Avp, Entries, Context, Rest, 1).

find_context_entry(_, [], _, _, _) ->
    not_found;
find_context_entry(Avp, [Entry | Entries], Context, Rest, Position) ->
    Current = header(Entry),
    case
        same_reference(Context, Current) andalso
            Context#diameter_avp.data =:= Current#diameter_avp.data
    of
        true ->
            case
                same_reference(Avp, Current) andalso
                    Avp#diameter_avp.data =:= Current#diameter_avp.data
            of
                true ->
                    {ok, [Position]};
                false ->
                    case children(Entry) of
                        {ok, Children} ->
                            case find_context_path(Avp, Children, Rest) of
                                {ok, Path} -> {ok, [Position | Path]};
                                not_found -> not_found
                            end;
                        error ->
                            not_found
                    end
            end;
        false ->
            find_context_entry(Avp, Entries, Context, Rest, Position + 1)
    end.

with_avp_context(Entry, {error, #{failed_avp := _} = Error}) ->
    Context = maps:get(failed_avp_context, Error, []),
    {error, Error#{failed_avp_context => [header(Entry) | Context]}};
with_avp_context(_, Result) ->
    Result.

find_avp_path(#diameter_avp{index = undefined}, _) ->
    not_found;
find_avp_path(Avp, Entries) when is_list(Entries) ->
    case find_avp_paths(Avp, Entries, 1) of
        [Path] -> {ok, Path};
        _ -> not_found
    end;
find_avp_path(_, _) ->
    not_found.

find_avp_paths(_, [], _) ->
    [];
find_avp_paths(Avp, [Entry | Rest], Position) ->
    Current = header(Entry),
    Match =
        case
            same_reference(Avp, Current) andalso
                Avp#diameter_avp.data =:= Current#diameter_avp.data
        of
            true -> [[Position]];
            false -> []
        end,
    Nested =
        case children(Entry) of
            {ok, Children} ->
                [[Position | Path] || Path <- find_avp_paths(Avp, Children, 1)];
            error ->
                []
        end,
    Match ++ Nested ++ find_avp_paths(Avp, Rest, Position + 1).

avp_at_path([Position], Entries) when
    is_integer(Position), Position > 0, Position =< length(Entries)
->
    header(lists:nth(Position, Entries));
avp_at_path([Position | Rest], Entries) when
    is_integer(Position), Position > 0, Position =< length(Entries)
->
    case children(lists:nth(Position, Entries)) of
        {ok, Children} -> avp_at_path(Rest, Children);
        error -> undefined
    end;
avp_at_path(_, _) ->
    undefined.

same_reference(
    #diameter_avp{code = Code, vendor_id = Vendor, index = Index},
    #diameter_avp{code = Code, vendor_id = Vendor, index = Index}
) ->
    true;
same_reference(_, _) ->
    false.

missing_example(#diameter_avp{code = Code, vendor_id = Vendor}) ->
    case opendsc_cx_r19:avp_name(Code, Vendor) of
        {Name, Type} ->
            {Code, Flags, Vendor} = opendsc_cx_r19:avp_header(Name),
            {ok, #diameter_avp{
                code = Code,
                vendor_id = Vendor,
                name = Name,
                type = Type,
                is_mandatory = Flags band 16#40 =/= 0,
                need_encryption = Flags band 16#20 =/= 0,
                data = opendsc_cx_r19:empty_value(Name, #{rfc => 6733, module => opendsc_cx_r19})
            }};
        _ ->
            {error, unavailable}
    end.

decode_packet(#diameter_packet{bin = <<Version:8, _/binary>> = Bin}) when
    byte_size(Bin) >= 20, Version =/= 1
->
    {error, 5011};
decode_packet(#diameter_packet{bin = <<1:8, Length:24, _/binary>> = Bin}) when
    byte_size(Bin) >= 20, (Length =/= byte_size(Bin) orelse Length rem 4 =/= 0)
->
    {error, 5015};
decode_packet(#diameter_packet{bin = Bin}) when is_binary(Bin), byte_size(Bin) >= 20 ->
    try
        case diameter_codec:decode_header(Bin) of
            #diameter_header{is_error = true, is_request = false} ->
                diameter_codec:decode(
                    {diameter_gen_base_rfc6733, opendsc_cx_r19},
                    #{
                        decode_format => record,
                        string_decode => true,
                        strict_mbit => true,
                        rfc => 6733
                    },
                    Bin
                );
            #diameter_header{} ->
                diameter_codec:decode(opendsc_cx_r19, Bin);
            _ ->
                {error, 5004}
        end
    catch
        error:badarg -> {error, 5004}
    end;
decode_packet(#diameter_packet{bin = Bin}) when is_binary(Bin) ->
    {error, 5004};
decode_packet(#diameter_packet{}) ->
    {error, 5004}.

validate_decoded(#diameter_packet{errors = Errors} = Packet, Direction, Role) ->
    case first_decode_error(Errors, Role) of
        none ->
            case validate_header(Packet#diameter_packet.header, Direction) of
                ok -> validate_message(Packet, Direction);
                {error, Code} -> validation_error(Code, undefined)
            end;
        {Code, Avp} ->
            validation_error(Code, Avp)
    end.

validate_header(
    #diameter_header{
        application_id = 16777216,
        cmd_code = Code,
        is_request = IsRequest,
        is_proxiable = true,
        is_error = IsError
    },
    Direction
) when Code >= 300, Code =< 305 ->
    case {Direction, IsRequest, IsError} of
        {request, true, false} -> ok;
        {answer, false, false} -> ok;
        {answer, false, true} -> ok;
        _ -> {error, 3008}
    end;
validate_header(#diameter_header{application_id = 16777216}, _) ->
    {error, 3008};
validate_header(_, _) ->
    {error, 3001}.

validate_message(#diameter_packet{header = Header, avps = Avps}, Direction) when is_list(Avps) ->
    case Header#diameter_header.is_error of
        true ->
            validate_results(Header, Avps);
        false ->
            case validate_application_envelope(Avps) of
                ok ->
                    case Direction of
                        request -> validate_request(Header#diameter_header.cmd_code, Avps);
                        answer -> validate_answer(Header, Avps)
                    end;
                Error ->
                    Error
            end
    end;
validate_message(_, _) ->
    validation_error(5004, undefined).

validate_application_envelope(Avps) ->
    case find_any([27, 291], undefined, Avps) of
        [Prohibited | _] ->
            validation_error(5008, Prohibited);
        [] ->
            case find(277, undefined, Avps) of
                [State] ->
                    case integer_value(State) of
                        1 -> validate_application_id(Avps);
                        _ -> validation_error(5004, State)
                    end;
                [_, Duplicate | _] ->
                    validation_error(5009, Duplicate);
                [] ->
                    validation_error(5005, #diameter_avp{code = 277})
            end
    end.

validate_application_id(Avps) ->
    case entries(260, undefined, Avps) of
        [Group] ->
            case children(Group) of
                {ok, Members} ->
                    case
                        {
                            find(266, undefined, Members),
                            find(258, undefined, Members),
                            find(259, undefined, Members)
                        }
                    of
                        {[Vendor], [App], []} ->
                            case {integer_value(Vendor), integer_value(App)} of
                                {10415, 16777216} -> ok;
                                _ -> validation_error(5004, header(Group))
                            end;
                        _ ->
                            validation_error(5004, header(Group))
                    end;
                error ->
                    validation_error(5004, header(Group))
            end;
        [] ->
            validation_error(5005, #diameter_avp{code = 260});
        [_, Duplicate | _] ->
            validation_error(5009, header(Duplicate))
    end.

validate_request(301, Avps) ->
    case find(614, 10415, Avps) of
        [Assignment] ->
            case integer_value(Assignment) of
                Value when is_integer(Value), Value >= 0, Value =< 11 ->
                    case validate_sar_flags(Value, Avps) of
                        ok -> validate_sar_identities(Value, Avps);
                        Error -> Error
                    end;
                _ ->
                    validation_error(5004, Assignment)
            end;
        [] ->
            validation_error(5005, #diameter_avp{code = 614, vendor_id = 10415});
        [_, Duplicate | _] ->
            validation_error(5009, Duplicate)
    end;
validate_request(303, Avps) ->
    case entries(612, 10415, Avps) of
        [Item] -> validate_mar_item(Item);
        [] -> validation_error(5005, #diameter_avp{code = 612, vendor_id = 10415});
        [_, Duplicate | _] -> validation_error(5009, header(Duplicate))
    end;
validate_request(305, Avps) ->
    case exact_one(293, undefined, Avps) of
        ok ->
            case find_any([606, 618, 612, 656], 10415, Avps) of
                [] -> validation_error(5005, #diameter_avp{code = 606, vendor_id = 10415});
                _ -> validate_charging(Avps)
            end;
        Error ->
            Error
    end;
validate_request(304, Avps) ->
    case exact_one(293, undefined, Avps) of
        ok -> validate_rtr_reason(Avps);
        Error -> Error
    end;
validate_request(_, _) ->
    ok.

validate_sar_identities(Assignment, Avps) when
    Assignment =:= 4;
    Assignment =:= 5;
    Assignment =:= 6;
    Assignment =:= 7;
    Assignment =:= 8;
    Assignment =:= 11
->
    case {find(1, undefined, Avps), find(601, 10415, Avps)} of
        {[], []} -> validation_error(5005, #diameter_avp{code = 601, vendor_id = 10415});
        _ -> ok
    end;
validate_sar_identities(_, Avps) ->
    exact_one(601, 10415, Avps).

validate_sar_flags(Assignment, Avps) when Assignment =/= 3, Assignment =/= 8 ->
    case find(655, 10415, Avps) of
        [Flags | _] -> validation_error(5008, Flags);
        [] -> ok
    end;
validate_sar_flags(_, _) ->
    ok.

validate_rtr_reason(Avps) ->
    case entries(615, 10415, Avps) of
        [Reason] ->
            case children(Reason) of
                {ok, Members} ->
                    case find(616, 10415, Members) of
                        [Code] ->
                            case integer_value(Code) of
                                1 ->
                                    case find(601, 10415, Avps) of
                                        [] ->
                                            validation_error(5005, #diameter_avp{
                                                code = 601, vendor_id = 10415
                                            });
                                        _ ->
                                            ok
                                    end;
                                _ ->
                                    ok
                            end;
                        [] ->
                            validation_error(5005, #diameter_avp{code = 616, vendor_id = 10415});
                        [_, Duplicate | _] ->
                            validation_error(5009, Duplicate)
                    end;
                error ->
                    validation_error(5004, header(Reason))
            end;
        [] ->
            validation_error(5005, #diameter_avp{code = 615, vendor_id = 10415});
        [_, Duplicate | _] ->
            validation_error(5009, header(Duplicate))
    end.

validate_mar_item(Item) ->
    case children(Item) of
        {ok, Members} ->
            case find(608, 10415, Members) of
                [] -> validation_error(5005, #diameter_avp{code = 608, vendor_id = 10415});
                [Scheme] -> validate_mar_scheme(Scheme, Members);
                [_, Duplicate | _] -> validation_error(5009, Duplicate)
            end;
        error ->
            validation_error(5004, header(Item))
    end.

validate_mar_scheme(Scheme, Members) ->
    Aka = Scheme#diameter_avp.data =:= <<"Digest-AKAv1-MD5">>,
    case {Aka, find(611, 10415, Members), find(610, 10415, Members)} of
        {true, [Context | _], _} -> validation_error(5008, Context);
        {false, _, [Authorization | _]} -> validation_error(5008, Authorization);
        _ -> ok
    end.

validate_answer(Header, Avps) ->
    case validate_results(Header, Avps) of
        ok ->
            case Header#diameter_header.cmd_code of
                301 -> validate_charging(Avps);
                303 -> validate_maa(Avps);
                _ -> ok
            end;
        Error ->
            Error
    end.

validate_results(Header, Avps) ->
    case {find(268, undefined, Avps), entries(297, undefined, Avps)} of
        {[_, Duplicate | _], _} ->
            validation_error(5009, Duplicate);
        {_, [_, Duplicate | _]} ->
            validation_error(5009, header(Duplicate));
        {[], []} ->
            validation_error(5005, #diameter_avp{code = 268});
        {[_], [_]} ->
            validation_error(5004, undefined);
        {[Result], []} ->
            case {Header#diameter_header.is_error, integer_value(Result)} of
                {false, Value} when Value >= 2000, Value < 3000 -> ok;
                {true, Value} when Value >= 3000, Value < 4000 -> ok;
                {true, Value} when Value >= 5000, Value < 6000 -> ok;
                {false, Value} when Value >= 4000, Value < 6000 -> ok;
                _ -> validation_error(5004, Result)
            end;
        {[], [Experimental]} when Header#diameter_header.is_error =:= false ->
            validate_experimental(Experimental);
        {[], [_]} ->
            validation_error(5005, #diameter_avp{code = 268})
    end.

validate_experimental(Experimental) ->
    case children(Experimental) of
        {ok, Members} ->
            case {find(266, undefined, Members), find(298, undefined, Members)} of
                {[Vendor], [Code]} ->
                    case {integer_value(Vendor), integer_value(Code)} of
                        {10415, Value} when is_integer(Value), Value >= 2000, Value < 3000 -> ok;
                        {10415, Value} when is_integer(Value), Value >= 4000, Value < 6000 -> ok;
                        _ -> validation_error(5004, header(Experimental))
                    end;
                _ ->
                    validation_error(5004, header(Experimental))
            end;
        error ->
            validation_error(5004, header(Experimental))
    end.

validate_maa(Avps) ->
    case find(268, undefined, Avps) of
        [Result] ->
            case integer_value(Result) of
                2001 -> validate_maa_success(Avps);
                _ -> validate_maa_count(Avps, false)
            end;
        _ ->
            validate_maa_count(Avps, false)
    end.

validate_maa_success(Avps) ->
    case exact_one(1, undefined, Avps) of
        ok ->
            case exact_one(601, 10415, Avps) of
                ok -> validate_maa_count(Avps, true);
                Error -> Error
            end;
        Error ->
            Error
    end.

validate_maa_count(Avps, Required) ->
    Items = entries(612, 10415, Avps),
    case find(607, 10415, Avps) of
        [Count] ->
            case integer_value(Count) =:= length(Items) of
                true -> validate_maa_items(Items, length(Items));
                false -> validation_error(5004, Count)
            end;
        [] when Required ->
            validation_error(5005, #diameter_avp{code = 607, vendor_id = 10415});
        [] when Items =:= [] ->
            ok;
        [] ->
            validation_error(5004, header(hd(Items)));
        [_, Duplicate | _] ->
            validation_error(5009, Duplicate)
    end.

validate_maa_items([], _) ->
    ok;
validate_maa_items([Item | Rest], Count) ->
    case validate_maa_entry(Item, Count) of
        ok -> validate_maa_items(Rest, Count);
        Error -> with_avp_context(Item, Error)
    end.

validate_maa_entry(Item, Count) ->
    case children(Item) of
        {ok, Members} ->
            case find(608, 10415, Members) of
                [Scheme] -> validate_maa_item(Scheme, Members, Count);
                [] -> validation_error(5005, #diameter_avp{code = 608, vendor_id = 10415});
                [_, Duplicate | _] -> validation_error(5009, Duplicate)
            end;
        error ->
            validation_error(5004, header(Item))
    end.

validate_maa_item(Scheme, Members, Count) ->
    case Scheme#diameter_avp.data of
        <<"Digest-AKAv1-MD5">> ->
            case exact_one(625, 10415, Members) of
                ok ->
                    reject_any(
                        [
                            {635, 10415},
                            {500, 13019},
                            {8, undefined},
                            {97, undefined},
                            {96, undefined}
                        ],
                        Members
                    );
                Error ->
                    Error
            end;
        <<"SIP Digest">> when Count =:= 1 ->
            case
                reject_any(
                    [
                        {609, 10415},
                        {610, 10415},
                        {613, 10415},
                        {625, 10415},
                        {626, 10415},
                        {500, 13019},
                        {8, undefined},
                        {97, undefined},
                        {96, undefined}
                    ],
                    Members
                )
            of
                ok -> validate_digest(Members);
                Error -> Error
            end;
        <<"Early-IMS-Security">> when Count =:= 1 ->
            case
                reject_any(
                    [
                        {609, 10415},
                        {610, 10415},
                        {613, 10415},
                        {625, 10415},
                        {626, 10415},
                        {635, 10415},
                        {500, 13019}
                    ],
                    Members
                )
            of
                ok -> validate_ipv6_prefix(Members);
                Error -> Error
            end;
        <<"NASS-Bundled">> when Count =:= 1 ->
            reject_any(
                [
                    {609, 10415},
                    {610, 10415},
                    {613, 10415},
                    {625, 10415},
                    {626, 10415},
                    {635, 10415},
                    {8, undefined},
                    {97, undefined},
                    {96, undefined}
                ],
                Members
            );
        SchemeName when
            SchemeName =:= <<"SIP Digest">>;
            SchemeName =:= <<"Early-IMS-Security">>;
            SchemeName =:= <<"NASS-Bundled">>
        ->
            validation_error(5004, Scheme);
        _ ->
            reject_any(
                [
                    {609, 10415},
                    {610, 10415},
                    {613, 10415},
                    {625, 10415},
                    {626, 10415},
                    {635, 10415},
                    {500, 13019},
                    {8, undefined},
                    {97, undefined},
                    {96, undefined}
                ],
                Members
            )
    end.

validate_digest(Members) ->
    case entries(635, 10415, Members) of
        [] ->
            ok;
        [Group] ->
            case children(Group) of
                {ok, Digest} ->
                    case find(110, undefined, Digest) of
                        [#diameter_avp{data = <<"auth">>}] ->
                            case find(111, undefined, Digest) of
                                [] -> ok;
                                [#diameter_avp{data = <<"MD5">>}] -> ok;
                                [Invalid] -> validation_error(5004, Invalid);
                                [_, Duplicate | _] -> validation_error(5009, Duplicate)
                            end;
                        [Invalid] ->
                            validation_error(5004, Invalid);
                        [] ->
                            validation_error(5005, #diameter_avp{code = 110});
                        [_, Duplicate | _] ->
                            validation_error(5009, Duplicate)
                    end;
                error ->
                    validation_error(5004, header(Group))
            end;
        [_, Duplicate | _] ->
            validation_error(5009, header(Duplicate))
    end.

reject_any([], _) ->
    ok;
reject_any([{Code, Vendor} | Rest], Avps) ->
    case find(Code, Vendor, Avps) of
        [Avp | _] -> validation_error(5008, Avp);
        [] -> reject_any(Rest, Avps)
    end.

validate_ipv6_prefix(Avps) ->
    case find(97, undefined, Avps) of
        [] ->
            ok;
        [#diameter_avp{data = <<0, PrefixLength, Prefix/binary>>} = Avp] when
            PrefixLength =< 128, byte_size(Prefix) =< 16
        ->
            Bits = bit_size(Prefix),
            Used = min(Bits, PrefixLength),
            Remaining = Bits - Used,
            <<_:Used, Tail:Remaining>> = Prefix,
            case Tail of
                0 -> ok;
                _ -> validation_error(5004, Avp)
            end;
        [Avp] ->
            validation_error(5004, Avp);
        [_, Duplicate | _] ->
            validation_error(5009, Duplicate)
    end.

validate_charging(Avps) ->
    case entries(618, 10415, Avps) of
        [] ->
            ok;
        [Group] ->
            case children(Group) of
                {ok, Members} ->
                    case find_any([619, 621], 10415, Members) of
                        [] -> validation_error(5005, #diameter_avp{code = 619, vendor_id = 10415});
                        _ -> ok
                    end;
                error ->
                    validation_error(5004, header(Group))
            end;
        [_, Duplicate | _] ->
            validation_error(5009, header(Duplicate))
    end.

exact_one(Code, Vendor, Avps) ->
    case find(Code, Vendor, Avps) of
        [_] -> ok;
        [] -> validation_error(5005, #diameter_avp{code = Code, vendor_id = Vendor});
        [_, Duplicate | _] -> validation_error(5009, Duplicate)
    end.

first_decode_error(false, _) ->
    none;
first_decode_error([], _) ->
    none;
first_decode_error([{5001, #diameter_avp{name = undefined}} | Rest], relay) ->
    first_decode_error(Rest, relay);
first_decode_error([{Code, #diameter_avp{} = Avp} | _], _) when Code >= 3000, Code =< 5999 ->
    {Code, Avp};
first_decode_error([Code | _], _) when is_integer(Code), Code >= 3000, Code =< 5999 ->
    {Code, undefined};
first_decode_error(_, _) ->
    {5004, undefined}.

find_any(Codes, Vendor, Avps) ->
    [
        header(Entry)
     || Entry <- Avps,
        lists:member((header(Entry))#diameter_avp.code, Codes),
        (header(Entry))#diameter_avp.vendor_id =:= Vendor
    ].

find(Code, Vendor, Avps) ->
    [header(Entry) || Entry <- entries(Code, Vendor, Avps)].

entries(Code, Vendor, Avps) ->
    [
        Entry
     || Entry <- Avps,
        (header(Entry))#diameter_avp.code =:= Code,
        (header(Entry))#diameter_avp.vendor_id =:= Vendor
    ].

header([#diameter_avp{} = Avp | _]) -> Avp;
header(#diameter_avp{} = Avp) -> Avp.

children([#diameter_avp{type = 'Grouped'} | Children]) -> {ok, Children};
children(#diameter_avp{type = 'Grouped', data = Children}) when is_list(Children) -> {ok, Children};
children(_) -> error.

integer_value(#diameter_avp{value = Value}) when is_integer(Value) -> Value;
integer_value(#diameter_avp{data = <<Value:32>>}) -> Value;
integer_value(_) -> undefined.

validation_error(Code, #diameter_avp{} = Avp) ->
    {error, #{result_code => Code, failed_avp => Avp}};
validation_error(Code, _) ->
    {error, #{result_code => Code}}.

-module(necto_diameter_sh_validation).
-moduledoc """
Validate Sh application messages for TS 29.328 / TS 29.329.

This module does not parse or retain subscriber User-Data. It validates
Diameter structure and PNR destination routing requirements.

## Configuration

This module reads no configuration.
""".
-include_lib("diameter/include/diameter.hrl").
-export([validate/2, validate/3, wire_failed_avp/2, relay_ignorable_error/1]).

-define(SH_APP, 16777217).
-define(VENDOR_3GPP, 10415).

-doc "Validate a decoded Sh packet in proxy role. Packets without wire bytes are rejected. Introduced in 0.1.0.".
-spec validate(#diameter_packet{}, request | answer) -> ok | {error, map()}.
validate(Packet, Direction) ->
    validate(Packet, Direction, proxy).

-doc "Validate a Sh request or application answer in the selected role. Introduced in 0.1.0.".
-spec validate(#diameter_packet{}, request | answer, relay | proxy) -> ok | {error, map()}.
validate(#diameter_packet{bin = <<Version:8, _/binary>> = Bin}, _, _) when
    byte_size(Bin) >= 20, Version =/= 1
->
    {error, #{result_code => 5011}};
validate(#diameter_packet{bin = <<1:8, Length:24, _/binary>> = Bin}, _, _) when
    byte_size(Bin) >= 20, (Length =/= byte_size(Bin) orelse Length rem 4 =/= 0)
->
    {error, #{result_code => 5015}};
validate(#diameter_packet{bin = Bin}, Direction, Role) when
    is_binary(Bin),
    (Direction =:= request orelse Direction =:= answer),
    (Role =:= relay orelse Role =:= proxy)
->
    try
        case diameter_codec:decode_header(Bin) of
            #diameter_header{application_id = ?SH_APP} = Header ->
                Options = #{
                    decode_format => record,
                    string_decode => true,
                    strict_mbit => true,
                    rfc => 6733
                },
                Decoded =
                    case Header#diameter_header.is_error of
                        true ->
                            diameter_codec:decode(
                                {diameter_gen_base_rfc6733, opendsc_sh_r19},
                                Options,
                                Bin
                            );
                        false ->
                            diameter_codec:decode(opendsc_sh_r19, Options, Bin)
                    end,
                sanitize_result(validate_decoded(Decoded, Direction, Role), Decoded);
            _ ->
                {error, #{result_code => 5011}}
        end
    catch
        _:_ ->
            {error, #{result_code => 5015}}
    end;
validate(#diameter_packet{}, _, _) ->
    {error, #{result_code => 5015}}.

-doc """
Resolve a validation error to its original wire AVP, or a minimal missing
AVP example. The returned value may contain sensitive data and must not be logged.
Introduced in 0.1.0.
""".
-spec wire_failed_avp(#diameter_packet{}, map()) ->
    {ok, #diameter_avp{}} | {error, unavailable}.
wire_failed_avp(#diameter_packet{bin = Bin}, #{
    failed_avp := Reference, failed_avp_path := Path
}) when is_binary(Bin) ->
    try diameter_codec:decode(opendsc_sh_r19, Bin) of
        #diameter_packet{avps = Avps} ->
            case avp_at_path(Path, Avps) of
                #diameter_avp{} = Avp ->
                    case same_reference(Reference, Avp) of
                        true -> {ok, avp_tree_at_path(Path, Avps)};
                        false -> {error, unavailable}
                    end;
                _ ->
                    {error, unavailable}
            end
    catch
        error:badarg -> {error, unavailable}
    end;
wire_failed_avp(_, #{result_code := 5005, failed_avp := #diameter_avp{} = Reference}) ->
    missing_example(Reference);
wire_failed_avp(_Packet, _) ->
    {error, unavailable}.

sanitize_result({error, #{failed_avp := #diameter_avp{} = Avp} = Error}, Packet) ->
    Leaf = failed_leaf(Avp),
    Safe = Error#{failed_avp := Leaf#diameter_avp{data = <<>>, value = undefined}},
    case find_avp_paths(Leaf, Packet#diameter_packet.avps, 1) of
        [Path] -> {error, Safe#{failed_avp_path => Path}};
        _ -> {error, Safe}
    end;
sanitize_result(Result, _) ->
    Result.

failed_leaf(#diameter_avp{type = 'Grouped', data = [#diameter_avp{} = Child]}) ->
    failed_leaf(Child);
failed_leaf(Avp) ->
    Avp.

find_avp_paths(#diameter_avp{index = undefined}, _, _) ->
    [];
find_avp_paths(_, [], _) ->
    [];
find_avp_paths(Avp, [Entry | Rest], Position) ->
    Current = avp_header(Entry),
    Match =
        case
            same_reference(Avp, Current) andalso Avp#diameter_avp.data =:= Current#diameter_avp.data
        of
            true -> [[Position]];
            false -> []
        end,
    Nested =
        case Entry of
            [#diameter_avp{} | Children] ->
                [[Position | Path] || Path <- find_avp_paths(Avp, Children, 1)];
            _ ->
                []
        end,
    Match ++ Nested ++ find_avp_paths(Avp, Rest, Position + 1).

avp_at_path([Position], Entries) when
    is_integer(Position), Position > 0, Position =< length(Entries)
->
    avp_header(lists:nth(Position, Entries));
avp_at_path([Position | Rest], Entries) when
    is_integer(Position), Position > 0, Position =< length(Entries)
->
    case lists:nth(Position, Entries) of
        [#diameter_avp{} | Children] -> avp_at_path(Rest, Children);
        _ -> undefined
    end;
avp_at_path(_, _) ->
    undefined.

avp_tree_at_path([Position], Entries) ->
    (avp_header(lists:nth(Position, Entries)))#diameter_avp{value = undefined};
avp_tree_at_path([Position | Rest], Entries) ->
    [#diameter_avp{} = Group | Children] = lists:nth(Position, Entries),
    Group#diameter_avp{data = [avp_tree_at_path(Rest, Children)], value = undefined}.

avp_header([#diameter_avp{} = Avp | _]) -> Avp;
avp_header(#diameter_avp{} = Avp) -> Avp.

same_reference(
    #diameter_avp{code = Code, vendor_id = Vendor, index = Index},
    #diameter_avp{code = Code, vendor_id = Vendor, index = Index}
) ->
    true;
same_reference(_, _) ->
    false.

missing_example(#diameter_avp{code = Code, vendor_id = Vendor}) ->
    case dictionary_avp_name(Code, Vendor) of
        {Name, Type} ->
            {Code, Flags, Vendor} = dictionary_avp_header(Name),
            {ok, #diameter_avp{
                code = Code,
                vendor_id = Vendor,
                name = Name,
                type = Type,
                is_mandatory = Flags band 16#40 =/= 0,
                need_encryption = Flags band 16#20 =/= 0,
                data = dictionary_empty_value(Name)
            }};
        _ ->
            {error, unavailable}
    end.

validate_decoded(#diameter_packet{errors = Errors} = Packet, Direction, Role) ->
    case first_decode_error(Errors, Role) of
        none ->
            case validate_header(Packet, Direction) of
                ok -> validate_avps(Packet, Direction, Role);
                {error, _} = Error -> Error
            end;
        {Code, #diameter_avp{} = Avp} ->
            {error, #{result_code => Code, failed_avp => Avp}};
        {Code, undefined} ->
            {error, #{result_code => Code}}
    end.

first_decode_error(false, _) ->
    none;
first_decode_error([], _) ->
    none;
first_decode_error([Error | Rest], relay) ->
    case relay_ignorable_error(Error) of
        true -> first_decode_error(Rest, relay);
        false -> first_decode_error([Error | Rest], proxy)
    end;
first_decode_error([{Code, #diameter_avp{} = Avp} | _], _) when Code >= 3000, Code =< 5999 ->
    {Code, Avp};
first_decode_error([Code | _], _) when is_integer(Code), Code >= 3000, Code =< 5999 ->
    {Code, undefined};
first_decode_error(_, _) ->
    {5004, undefined}.

-doc "Identify an unknown-mandatory decode error that an RFC 6733 relay can forward. Introduced in 0.1.0.".
-spec relay_ignorable_error(term()) -> boolean().
relay_ignorable_error({5001, #diameter_avp{} = Avp}) ->
    unknown_mandatory_error_avp(Avp);
relay_ignorable_error(_) ->
    false.

unknown_mandatory_error_avp(#diameter_avp{name = undefined, is_mandatory = true}) ->
    true;
unknown_mandatory_error_avp(#diameter_avp{type = 'Grouped', data = [_ | _] = Children}) ->
    lists:all(fun unknown_mandatory_error_avp/1, Children);
unknown_mandatory_error_avp(_) ->
    false.

validate_header(
    #diameter_packet{
        header = #diameter_header{
            application_id = ?SH_APP,
            cmd_code = Command,
            is_request = IsRequest,
            is_error = IsError
        }
    },
    request
) ->
    case lists:member(Command, [306, 307, 308, 309]) of
        true when IsRequest andalso not IsError -> ok;
        true -> {error, #{result_code => 5015}};
        false -> {error, #{result_code => 5011}}
    end;
validate_header(
    #diameter_packet{
        header = #diameter_header{
            application_id = ?SH_APP,
            cmd_code = Command,
            is_request = false,
            is_error = false,
            is_proxiable = true
        }
    },
    answer
) ->
    case lists:member(Command, [306, 307, 308, 309]) of
        true -> ok;
        false -> {error, #{result_code => 5011}}
    end;
validate_header(
    #diameter_packet{
        header = #diameter_header{
            cmd_code = Command,
            is_request = false,
            is_error = true,
            is_proxiable = true
        }
    },
    answer
) ->
    case lists:member(Command, [306, 307, 308, 309]) of
        true -> ok;
        false -> {error, #{result_code => 5011}}
    end;
validate_header(
    #diameter_packet{header = #diameter_header{is_request = false, is_proxiable = false}},
    answer
) ->
    %% TS 29.329 section 6.1 and RFC 6733 sections 6.2 and 7.2.
    {error, #{result_code => 3008}};
validate_header(_, _) ->
    {error, #{result_code => 5011}}.

validate_avps(#diameter_packet{header = Header, avps = Avps}, Direction, Role) ->
    case validate_envelope(Avps, Header, Direction) of
        ok ->
            case {Direction, Header#diameter_header.cmd_code} of
                {request, 309} ->
                    case validate_user_identity(Avps) of
                        ok ->
                            case validate_request_conditions(309, Avps) of
                                ok ->
                                    case validate_pnr_destination(Avps) of
                                        ok -> validate_unknown_mandatory(Avps, Role);
                                        {error, _} = Error -> Error
                                    end;
                                {error, _} = Error ->
                                    Error
                            end;
                        {error, _} = Error ->
                            Error
                    end;
                {request, _} ->
                    case validate_user_identity(Avps) of
                        ok ->
                            case
                                validate_request_conditions(
                                    Header#diameter_header.cmd_code, Avps
                                )
                            of
                                ok -> validate_unknown_mandatory(Avps, Role);
                                {error, _} = Error -> Error
                            end;
                        {error, _} = Error ->
                            Error
                    end;
                {answer, _} ->
                    case validate_answer_result(Header, Avps) of
                        ok -> validate_unknown_mandatory(Avps, Role);
                        {error, _} = Error -> Error
                    end
            end;
        {error, _} = Error ->
            Error
    end.

validate_envelope(Avps, #diameter_header{is_error = true} = Header, Direction) ->
    mandatory_avps_present(Avps, Header, Direction);
validate_envelope(Avps, Header, Direction) ->
    case mandatory_avps_present(Avps, Header, Direction) of
        ok -> validate_application_envelope(Avps);
        {error, _} = Error -> Error
    end.

validate_application_envelope(Avps) ->
    Groups = [Entry || Entry <- Avps, avp_code(Entry) =:= 260],
    States = [Entry || Entry <- Avps, avp_code(Entry) =:= 277],
    case {Groups, States} of
        {[Group], [State]} ->
            case {application_group(Group), avp_integer(State)} of
                {{10415, ?SH_APP}, 1} -> ok;
                _ -> {error, #{result_code => 5004}}
            end;
        _ ->
            {error, #{result_code => 5004}}
    end.

validate_user_identity(Avps) ->
    Groups = [Entry || Entry <- Avps, avp_code(Entry) =:= 700],
    case Groups of
        [[#diameter_avp{} = Group | Members]] ->
            Identities = [
                Member
             || Member <- Members,
                lists:member(avp_code(Member), [601, 701, 3111]),
                avp_vendor(Member) =:= ?VENDOR_3GPP
            ],
            case Identities of
                [_] -> ok;
                _ -> {error, #{result_code => 5004, failed_avp => Group}}
            end;
        _ ->
            {error, #{result_code => 5004}}
    end.

validate_request_conditions(Command, Avps) ->
    Wildcards = [
        Avp
     || #diameter_avp{code = Code, vendor_id = ?VENDOR_3GPP} = Avp <- Avps,
        Code =:= 634 orelse Code =:= 636
    ],
    case Wildcards of
        [_, #diameter_avp{} = Avp] ->
            {error, #{result_code => 5004, failed_avp => Avp}};
        _ ->
            validate_access_keys(Command, Avps)
    end.

validate_access_keys(Command, Avps) ->
    References = [
        avp_integer(Avp)
     || #diameter_avp{code = 703, vendor_id = ?VENDOR_3GPP} = Avp <- Avps
    ],
    Required0 =
        case Command of
            306 ->
                (case lists:member(14, References) orelse lists:member(15, References) of
                    true -> [706];
                    false -> []
                end) ++
                    case lists:member(14, References) of
                        true -> [707];
                        false -> []
                    end;
            308 ->
                case lists:member(25, References) of
                    true -> [712];
                    false -> []
                end;
            _ ->
                []
        end,
    Required1 =
        case (Command =:= 306 orelse Command =:= 308) andalso lists:member(0, References) of
            true -> [704 | Required0];
            false -> Required0
        end,
    Required2 =
        case
            (Command =:= 306 orelse Command =:= 308) andalso
                (lists:member(13, References) orelse lists:member(19, References))
        of
            true -> [602 | Required1];
            false -> Required1
        end,
    Required3 =
        case (Command =:= 306 orelse Command =:= 308) andalso lists:member(19, References) of
            true -> [711 | Required2];
            false -> Required2
        end,
    Required =
        case Command =:= 308 andalso lists:member(10, References) of
            true -> [708 | Required3];
            false -> Required3
        end,
    case missing_sh_access_key(Avps, Required) of
        ok -> validate_location_selectors(Command, References, Avps);
        {error, _} = Error -> Error
    end.

validate_location_selectors(306, References, Avps) ->
    ActiveLocation = lists:any(
        fun(Avp) ->
            avp_code(Avp) =:= 707 andalso avp_vendor(Avp) =:= ?VENDOR_3GPP andalso
                avp_integer(Avp) =:= 1
        end,
        Avps
    ),
    case lists:member(14, References) andalso ActiveLocation of
        true ->
            %% TS 29.328 Table 7.6.1 notes 6 and 10.
            Invalid = [
                Avp
             || #diameter_avp{code = Code, vendor_id = ?VENDOR_3GPP} = Avp <- Avps,
                Code =:= 714 orelse (Code =:= 718 andalso avp_integer(Avp) =:= 0)
            ],
            case Invalid of
                [Avp | _] -> {error, #{result_code => 5004, failed_avp => Avp}};
                [] -> ok
            end;
        false ->
            ok
    end;
validate_location_selectors(_, _, _) ->
    ok.

missing_sh_access_key(_, []) ->
    ok;
missing_sh_access_key(Avps, [Code | Rest]) ->
    case
        lists:any(
            fun(Avp) -> avp_code(Avp) =:= Code andalso avp_vendor(Avp) =:= ?VENDOR_3GPP end,
            Avps
        )
    of
        true ->
            missing_sh_access_key(Avps, Rest);
        false ->
            {error, #{
                result_code => 5005,
                failed_avp => #diameter_avp{
                    code = Code, vendor_id = ?VENDOR_3GPP
                }
            }}
    end.

application_group([#diameter_avp{} | Members]) ->
    Vendors = [avp_integer(Member) || Member <- Members, avp_code(Member) =:= 266],
    Applications = [avp_integer(Member) || Member <- Members, avp_code(Member) =:= 258],
    Accounting = [Member || Member <- Members, avp_code(Member) =:= 259],
    case {Vendors, Applications, Accounting} of
        {[Vendor], [Application], []} -> {Vendor, Application};
        _ -> invalid
    end;
application_group(_) ->
    invalid.

avp_integer(#diameter_avp{value = Value}) when is_integer(Value) ->
    Value;
avp_integer(#diameter_avp{data = <<Value:32>>}) ->
    Value;
avp_integer(_) ->
    undefined.

mandatory_avps_present(Avps, #diameter_header{is_request = true, cmd_code = Command}, request) ->
    Required =
        [263, 260, 277, 264, 296, 700] ++
            case Command of
                309 -> [293];
                _ -> []
            end,
    missing_required(Avps, Required);
mandatory_avps_present(Avps, #diameter_header{is_request = false, is_error = true}, answer) ->
    missing_required(Avps, [263, 264, 296]);
mandatory_avps_present(Avps, #diameter_header{is_request = false}, answer) ->
    missing_required(Avps, [263, 260, 277, 264, 296]);
mandatory_avps_present(_Avps, _Header, _Direction) ->
    ok.

missing_required(_Avps, []) ->
    ok;
missing_required(Avps, [Code | Rest]) ->
    case lists:any(fun(Entry) -> avp_code(Entry) =:= Code end, Avps) of
        true ->
            missing_required(Avps, Rest);
        false ->
            {error, #{result_code => 5005, failed_avp => missing_avp(Code)}}
    end.

avp_code([#diameter_avp{code = Code} | _]) ->
    Code;
avp_code(#diameter_avp{code = Code}) ->
    Code;
avp_code(_) ->
    undefined.

validate_answer_result(Header, Avps) ->
    Results = [Entry || Entry <- Avps, avp_code(Entry) =:= 268, avp_vendor(Entry) =:= undefined],
    Experimental = [Entry || Entry <- Avps, avp_code(Entry) =:= 297],
    case {Results, Experimental} of
        {[], []} ->
            {error, #{result_code => 5005, failed_avp => missing_avp(268)}};
        {[Result], []} ->
            validate_base_result(Header#diameter_header.is_error, avp_integer(Result));
        {[], [Group]} when Header#diameter_header.is_error =:= false ->
            validate_experimental_result(Group);
        _ ->
            {error, #{result_code => 5004}}
    end.

validate_base_result(false, Value) when Value >= 2000, Value < 3000 ->
    ok;
validate_base_result(false, Value) when Value >= 4000, Value < 6000 ->
    ok;
validate_base_result(true, Value) when Value >= 3000, Value < 4000 ->
    ok;
validate_base_result(true, Value) when Value >= 5000, Value < 6000 ->
    ok;
validate_base_result(_, _) ->
    {error, #{result_code => 5004}}.

validate_experimental_result([#diameter_avp{vendor_id = undefined} | Members]) ->
    Vendors = [avp_integer(Member) || Member <- Members, avp_code(Member) =:= 266],
    Codes = [avp_integer(Member) || Member <- Members, avp_code(Member) =:= 298],
    case {Vendors, Codes} of
        {[?VENDOR_3GPP], [Value]} when Value >= 2000, Value < 3000 -> ok;
        {[?VENDOR_3GPP], [Value]} when Value >= 4000, Value < 6000 -> ok;
        _ -> {error, #{result_code => 5004}}
    end;
validate_experimental_result(_) ->
    {error, #{result_code => 5004}}.

missing_avp(Code) ->
    #diameter_avp{
        code = Code,
        vendor_id = undefined,
        data = <<>>
    }.

validate_pnr_destination(Avps) ->
    Hosts = [
        Avp
     || Avp <- Avps,
        avp_code(Avp) =:= 293,
        avp_vendor(Avp) =:= undefined
    ],
    case Hosts of
        [#diameter_avp{} = Avp] ->
            case avp_data(Avp) of
                Host when is_binary(Host), byte_size(Host) > 0 -> ok;
                _ -> {error, #{result_code => 5005, failed_avp => Avp}}
            end;
        [] ->
            {error, #{
                result_code => 5005,
                failed_avp => missing_avp(293)
            }};
        [_ | _] ->
            {error, #{
                result_code => 5009,
                failed_avp => hd(Hosts)
            }}
    end.

avp_vendor(#diameter_avp{vendor_id = Vendor}) ->
    Vendor;
avp_vendor(_) ->
    undefined.

avp_data(#diameter_avp{data = Data}) ->
    Data.

validate_unknown_mandatory(Avps, relay) ->
    validate_unknown_mandatory_in_avps(Avps, relay);
validate_unknown_mandatory(Avps, proxy) ->
    validate_unknown_mandatory_in_avps(Avps, proxy).

validate_unknown_mandatory_in_avps([], _Role) ->
    ok;
validate_unknown_mandatory_in_avps([[#diameter_avp{} = Group | Children] | Rest], Role) ->
    case validate_unknown_mandatory_in_avps([Group], Role) of
        ok ->
            case validate_unknown_mandatory_in_avps(Children, Role) of
                ok -> validate_unknown_mandatory_in_avps(Rest, Role);
                {error, _} = Error -> Error
            end;
        {error, _} = Error ->
            Error
    end;
validate_unknown_mandatory_in_avps([Avp | Rest], Role) ->
    case avp_is_mandatory(Avp) of
        true ->
            case avp_known(Avp) of
                true ->
                    validate_unknown_mandatory_in_avps(Rest, Role);
                false ->
                    case Role of
                        proxy -> {error, #{result_code => 5001, failed_avp => Avp}};
                        relay -> validate_unknown_mandatory_in_avps(Rest, relay)
                    end
            end;
        false ->
            validate_unknown_mandatory_in_avps(Rest, Role)
    end;
validate_unknown_mandatory_in_avps(_, _Role) ->
    ok.

avp_is_mandatory([#diameter_avp{} = Avp | _]) ->
    avp_is_mandatory(Avp);
avp_is_mandatory(#diameter_avp{is_mandatory = true}) ->
    true;
avp_is_mandatory(_) ->
    false.

avp_known([#diameter_avp{} = Avp | _]) ->
    avp_known(Avp);
avp_known(#diameter_avp{code = Code, vendor_id = Vendor}) ->
    try dictionary_avp_name(Code, Vendor) of
        {_, _} -> true;
        _ -> false
    catch
        _:_ -> false
    end.

dictionary_avp_name(Code, Vendor) ->
    [Result] = [Dictionary:avp_name(Code, Vendor) || Dictionary <- [opendsc_sh_r19]],
    Result.

dictionary_avp_header(Name) ->
    [Result] = [Dictionary:avp_header(Name) || Dictionary <- [opendsc_sh_r19]],
    Result.

dictionary_empty_value(Name) ->
    [Result] = [
        Dictionary:empty_value(Name, #{rfc => 6733, module => Dictionary})
     || Dictionary <- [opendsc_sh_r19]
    ],
    Result.

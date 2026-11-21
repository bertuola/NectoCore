-module(opendsc_sh_validation).
-moduledoc """
Validate Sh application messages for TS 29.328 / TS 29.329.

This module does not parse or retain subscriber User-Data. It validates
Diameter structure and PNR destination routing requirements.

## Configuration

This module reads no configuration.
""".
-include_lib("diameter/include/diameter.hrl").
-export([validate/2, validate/3, wire_failed_avp/2]).

-define(SH_APP, 16777217).
-define(VENDOR_3GPP, 10415).

-doc "Validate a decoded Sh packet in proxy role. Packets without wire bytes are rejected.".
-spec validate(#diameter_packet{}, request | answer) -> ok | {error, map()}.
validate(Packet, Direction) ->
    validate(Packet, Direction, proxy).

-doc "Validate a Sh request or application answer in the selected role.".
-spec validate(#diameter_packet{}, request | answer, relay | proxy) -> ok | {error, map()}.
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
                validate_decoded(Decoded, Direction, Role);
            _ ->
                {error, #{result_code => 5011}}
        end
    catch
        _:_ ->
            {error, #{result_code => 5015}}
    end;
validate(#diameter_packet{}, _, _) ->
    {error, #{result_code => 5015}}.

-doc "Return a sanitized Failed-AVP reference suitable for answer construction.".
-spec wire_failed_avp(#diameter_packet{}, map()) ->
    {ok, #diameter_avp{}} | {error, unavailable}.
wire_failed_avp(_Packet, #{failed_avp := #diameter_avp{} = Avp}) ->
    {ok, Avp#diameter_avp{data = <<>>, value = undefined}};
wire_failed_avp(_Packet, #{result_code := Code}) when is_integer(Code) ->
    {error, unavailable};
wire_failed_avp(_Packet, _) ->
    {error, unavailable}.

validate_decoded(#diameter_packet{} = Packet, Direction, Role) ->
    case validate_header(Packet, Direction) of
        ok -> validate_avps(Packet, Direction, Role);
        {error, _} = Error -> Error
    end;
validate_decoded(_, _, _) ->
    {error, #{result_code => 5015}}.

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
            is_error = false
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
            is_request = false,
            is_error = true
        }
    },
    answer
) ->
    ok;
validate_header(_, _) ->
    {error, #{result_code => 5011}}.

validate_avps(#diameter_packet{header = Header, avps = Avps} = Packet, Direction, Role) ->
    case header_error(Packet) of
        {error, _} = Error ->
            Error;
        ok ->
            case mandatory_avps_present(Avps, Header, Direction) of
                ok ->
                    case {Direction, Header#diameter_header.cmd_code} of
                        {request, 309} -> validate_pnr_destination(Avps);
                        {_, _} -> validate_unknown_mandatory(Avps, Role)
                    end;
                {error, _} = Error ->
                    Error
            end
    end.

header_error(#diameter_packet{header = #diameter_header{is_error = true}}) ->
    ok;
header_error(_) ->
    ok.

mandatory_avps_present(Avps, #diameter_header{is_request = true, cmd_code = Command}, request) ->
    Required =
        [263, 260, 277, 264, 296, 700] ++
            case Command of
                309 -> [293];
                _ -> []
            end,
    missing_required(Avps, Required);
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

avp_code(#diameter_avp{code = Code}) ->
    Code;
avp_code(_) ->
    undefined.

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
    Data;
avp_data(_) ->
    undefined.

validate_unknown_mandatory(Avps, relay) ->
    validate_unknown_mandatory_in_avps(Avps, relay);
validate_unknown_mandatory(Avps, proxy) ->
    validate_unknown_mandatory_in_avps(Avps, proxy).

validate_unknown_mandatory_in_avps([], _Role) ->
    ok;
validate_unknown_mandatory_in_avps([Avp | Rest], Role) ->
    case avp_is_mandatory(Avp) of
        true ->
            case avp_known(Avp) of
                true ->
                    validate_unknown_mandatory_in_avps(Rest, Role);
                false ->
                    case Role of
                        proxy -> {error, #{result_code => 5011, failed_avp => Avp}};
                        relay -> validate_unknown_mandatory_in_avps(Rest, relay)
                    end
            end;
        false ->
            validate_unknown_mandatory_in_avps(Rest, Role)
    end;
validate_unknown_mandatory_in_avps(_, _Role) ->
    ok.

avp_is_mandatory(#diameter_avp{is_mandatory = true}) ->
    true;
avp_is_mandatory(_) ->
    false.

avp_known(#diameter_avp{code = Code, vendor_id = Vendor}) ->
    try opendsc_sh_r19:avp_name(Code, Vendor) of
        {_, _} -> true;
        _ -> false
    catch
        _:_ -> false
    end.

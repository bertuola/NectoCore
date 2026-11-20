-module(opendsc_capture_redactor).
-moduledoc """
Redact sensitive AVPs before Diameter packets enter the capture writer.

## Configuration

This module reads no configuration.
""".
-include_lib("diameter/include/diameter.hrl").

-export([redact/3]).

-define(MAX_DIAMETER_PACKET_BYTES, 16#FFFFFF).

-type masking_mode() :: masked | unmasked_subscriber_ids.

-doc """
Decode, classify, redact, and re-encode one Diameter packet. Unknown or
malformed AVPs fail closed; the caller must never fall back to the input bytes.
Introduced in 0.1.0.
""".
-spec redact(module(), binary(), masking_mode()) -> {ok, binary()} | {error, atom()}.
redact(Dictionary, Bin, Mode) when
    is_atom(Dictionary),
    is_binary(Bin),
    byte_size(Bin) >= 20,
    byte_size(Bin) =< ?MAX_DIAMETER_PACKET_BYTES,
    (Mode =:= masked orelse Mode =:= unmasked_subscriber_ids)
->
    case code:ensure_loaded(Dictionary) of
        {module, Dictionary} ->
            decode_and_redact(Dictionary, Bin, Mode);
        _ ->
            {error, unsupported_dictionary}
    end;
redact(_, _, _) ->
    {error, invalid_input}.

decode_and_redact(Dictionary, Bin, Mode) ->
    try diameter_codec:decode(Dictionary, Bin) of
        #diameter_packet{header = #diameter_header{}, errors = []} ->
            case
                rewrite_avps(
                    Dictionary,
                    binary:part(Bin, 20, byte_size(Bin) - 20),
                    Mode,
                    false
                )
            of
                {ok, RedactedBody} ->
                    Redacted = <<(binary:part(Bin, 0, 20))/binary, RedactedBody/binary>>,
                    case diameter_codec:decode(Dictionary, Redacted) of
                        #diameter_packet{errors = []} -> {ok, Redacted};
                        _ -> {error, encode_failed}
                    end;
                {error, _} = Error ->
                    Error
            end;
        _ ->
            {error, malformed_packet}
    catch
        error:_ ->
            {error, malformed_packet}
    end.

rewrite_avps(_Dictionary, <<>>, _Mode, _ForceMask) ->
    {ok, <<>>};
rewrite_avps(Dictionary, Bin, Mode, ForceMask) ->
    case split_avp(Bin) of
        {ok, Code, VendorId, AvpHeader, Data, Padding, Tail} ->
            case avp_info(Dictionary, Code, VendorId) of
                {ok, Name, Type} ->
                    Class = sensitivity(Name),
                    case rewrite_value(Dictionary, Type, Data, Mode, ForceMask, Class) of
                        {ok, RedactedData} ->
                            case rewrite_avps(Dictionary, Tail, Mode, ForceMask) of
                                {ok, RedactedTail} ->
                                    {ok,
                                        <<AvpHeader/binary, RedactedData/binary, Padding/binary,
                                            RedactedTail/binary>>};
                                {error, _} = Error ->
                                    Error
                            end;
                        {error, _} = Error ->
                            Error
                    end;
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end.

split_avp(
    <<Code:32, Flags:8, Length:24, _/binary>> = Bin
) when Length >= 8 ->
    HeaderLength =
        case Flags band 16#80 of
            0 -> 8;
            _ -> 12
        end,
    PaddingLength = (4 - (Length rem 4)) rem 4,
    TotalLength = Length + PaddingLength,
    case Length >= HeaderLength andalso byte_size(Bin) >= TotalLength of
        true ->
            DataLength = Length - HeaderLength,
            <<Header:HeaderLength/binary, Data:DataLength/binary, Padding:PaddingLength/binary,
                Tail/binary>> = Bin,
            VendorId =
                case Flags band 16#80 of
                    0 ->
                        undefined;
                    _ ->
                        <<_:8/binary, Vendor:32, _/binary>> = Header,
                        Vendor
                end,
            {ok, Code, VendorId, Header, Data, Padding, Tail};
        false ->
            {error, malformed_avp}
    end;
split_avp(_) ->
    {error, malformed_avp}.

rewrite_value(Dictionary, 'Grouped', Data, Mode, ForceMask, Class) ->
    rewrite_avps(
        Dictionary,
        Data,
        Mode,
        ForceMask orelse Class =:= profile orelse Class =:= authentication
    );
rewrite_value(_Dictionary, _Type, Data, _Mode, _ForceMask, Class) when
    is_binary(Data),
    (Class =:= authentication orelse Class =:= profile orelse Class =:= ue_network orelse
        Class =:= location)
->
    {ok, binary:copy(<<0>>, byte_size(Data))};
rewrite_value(_Dictionary, _Type, Data, masked, _ForceMask, subscriber_id) when is_binary(Data) ->
    {ok, binary:copy(<<0>>, byte_size(Data))};
rewrite_value(_Dictionary, _Type, Data, unmasked_subscriber_ids, true, subscriber_id) when
    is_binary(Data)
->
    {ok, Data};
rewrite_value(_Dictionary, _Type, Data, _Mode, true, _Class) when is_binary(Data) ->
    {ok, binary:copy(<<0>>, byte_size(Data))};
rewrite_value(_Dictionary, _Type, Data, _Mode, false, _Class) when is_binary(Data) ->
    {ok, Data}.

avp_info(Dictionary, Code, VendorId) ->
    try Dictionary:avp_name(Code, VendorId) of
        {Name, Type} when is_atom(Name), Name =/= undefined, is_atom(Type), Type =/= undefined ->
            {ok, Name, Type};
        _ ->
            {error, unclassifiable_avp}
    catch
        error:_ ->
            {error, unclassifiable_avp}
    end.

sensitivity(Name) when
    Name =:= 'RAND';
    Name =:= 'XRES';
    Name =:= 'AUTN';
    Name =:= 'KASME';
    Name =:= 'EAP-Payload';
    Name =:= 'SIP-Auth-Data-Item';
    Name =:= 'Digest-HA1';
    Name =:= 'Digest-HA2';
    Name =:= 'CHAP-Password';
    Name =:= 'CHAP-Challenge';
    Name =:= 'Confidentiality-Key';
    Name =:= 'Integrity-Key'
->
    authentication;
sensitivity(Name) when
    Name =:= 'User-Name';
    Name =:= 'MSISDN';
    Name =:= 'A-MSISDN';
    Name =:= 'IMEI';
    Name =:= 'IMEISV';
    Name =:= 'Public-Identity';
    Name =:= 'Wildcarded-Public-Identity';
    Name =:= 'Private-Identity';
    Name =:= 'IMS-Private-Identity';
    Name =:= 'External-Identifier';
    Name =:= 'Subscription-Id-Data';
    Name =:= 'Group-Id';
    Name =:= 'Local-Group-Id';
    Name =:= 'IMSI-Group-Id'
->
    subscriber_id;
sensitivity(Name) when
    Name =:= 'Subscription-Data';
    Name =:= 'Subscription-Data-Deletion';
    Name =:= 'GPRS-Subscription-Data';
    Name =:= 'CSG-Subscription-Data';
    Name =:= 'VPLMN-CSG-Subscription-Data';
    Name =:= 'V2X-Subscription-Data';
    Name =:= 'V2X-Subscription-Data-Nr';
    Name =:= 'APN-Configuration-Profile';
    Name =:= 'Trace-Data';
    Name =:= 'User-Data';
    Name =:= 'Sh-User-Data';
    Name =:= 'SIP-User-Data';
    Name =:= 'SIP-User-Data-Contents'
->
    profile;
sensitivity(Name) when
    Name =:= 'UE-IPv4-Address';
    Name =:= 'UE-IPv6-Prefix';
    Name =:= 'UE-Local-IP-Address';
    Name =:= 'Framed-IP-Address';
    Name =:= 'Framed-IPv6-Prefix';
    Name =:= 'IP-Address'
->
    ue_network;
sensitivity(Name) when
    Name =:= 'Cell-Global-Identity';
    Name =:= 'E-UTRAN-Cell-Global-Identity';
    Name =:= 'UTRAN-Cell-Global-Identity';
    Name =:= 'Tracking-Area-Identity';
    Name =:= 'NR-Cell-Global-Identity';
    Name =:= 'Geographical-Information';
    Name =:= 'Geodetic-Information';
    Name =:= 'Location-Information';
    Name =:= 'Location-Estimate';
    Name =:= 'Age-Of-Location-Estimate';
    Name =:= 'Current-Location'
->
    location;
sensitivity(_) ->
    public.

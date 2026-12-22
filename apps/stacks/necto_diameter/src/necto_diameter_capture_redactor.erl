-module(necto_diameter_capture_redactor).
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
    try decode_packet(Dictionary, Bin) of
        #diameter_packet{
            header = #diameter_header{
                application_id = ApplicationId,
                cmd_code = CommandCode,
                is_request = IsRequest,
                is_error = IsError
            },
            errors = []
        } ->
            IsS13Ecr = ApplicationId =:= 16777252 andalso CommandCode =:= 324 andalso IsRequest,
            Policy = capture_policy(Dictionary, ApplicationId, CommandCode, IsRequest, IsError),
            case
                rewrite_avps(
                    Dictionary,
                    binary:part(Bin, 20, byte_size(Bin) - 20),
                    Mode,
                    false,
                    IsS13Ecr,
                    Policy
                )
            of
                {ok, RedactedBody} ->
                    Redacted = <<(binary:part(Bin, 0, 20))/binary, RedactedBody/binary>>,
                    case decode_packet(Dictionary, Redacted) of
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

decode_packet(Dictionary, Bin) ->
    case diameter_codec:decode_header(Bin) of
        #diameter_header{application_id = App, is_error = true, is_request = false} when
            App =:= 16777216; App =:= 16777217
        ->
            diameter_codec:decode(
                {diameter_gen_base_rfc6733, Dictionary},
                #{decode_format => record, string_decode => true, strict_mbit => true, rfc => 6733},
                Bin
            );
        _ ->
            diameter_codec:decode(Dictionary, Bin)
    end.

capture_policy(Dictionary, 16777216, Command, false, true) when
    (Dictionary =:= opendsc_cx_r19 orelse Dictionary =:= ts29229_cx),
    Command >= 300,
    Command =< 305
->
    {cx, 'answer-message'};
capture_policy(Dictionary, 16777216, Command, IsRequest, _IsError) when
    (Dictionary =:= opendsc_cx_r19 orelse Dictionary =:= ts29229_cx),
    Command >= 300,
    Command =< 305
->
    {cx, Dictionary:msg_name(Command, IsRequest)};
capture_policy(Dictionary, 16777216, _Command, _IsRequest, _IsError) when
    Dictionary =:= opendsc_cx_r19; Dictionary =:= ts29229_cx
->
    {cx, invalid};
capture_policy(opendsc_sh_r19, 16777217, Command, false, true) when
    Command >= 306, Command =< 309
->
    {sh, 'answer-message'};
capture_policy(opendsc_sh_r19 = Dictionary, 16777217, Command, IsRequest, _IsError) when
    Command >= 306, Command =< 309
->
    {sh, Dictionary:msg_name(Command, IsRequest)};
capture_policy(opendsc_sh_r19, 16777217, _, _, _) ->
    {sh, invalid};
capture_policy(opendsc_slh_r19 = Dictionary, 16777291, Command, IsRequest, _IsError) ->
    {slh, Dictionary:msg_name(Command, IsRequest)};
capture_policy(opendsc_slg_r19, 16777255, Command, false, true) when
    Command =:= 8388620; Command =:= 8388621
->
    {slg, 'answer-message'};
capture_policy(opendsc_slg_r19 = Dictionary, 16777255, Command, IsRequest, _IsError) when
    Command =:= 8388620; Command =:= 8388621
->
    {slg, Dictionary:msg_name(Command, IsRequest)};
capture_policy(opendsc_slg_r19, 16777255, _, _, _) ->
    {slg, invalid};
capture_policy(_Dictionary, _ApplicationId, _Command, _IsRequest, _IsError) ->
    legacy.

rewrite_avps(_Dictionary, <<>>, _Mode, _ForceMask, _IsS13Ecr, _Policy) ->
    {ok, <<>>};
rewrite_avps(Dictionary, Bin, Mode, ForceMask, IsS13Ecr, Policy) ->
    case split_avp(Bin) of
        {ok, Code, VendorId, AvpHeader, Data, Padding, Tail} ->
            case avp_info(Dictionary, Code, VendorId, Policy) of
                {ok, Name, Type} ->
                    case
                        rewrite_classified(
                            Dictionary,
                            Code,
                            VendorId,
                            Name,
                            Type,
                            Data,
                            Mode,
                            ForceMask,
                            IsS13Ecr,
                            Policy
                        )
                    of
                        {ok, RedactedData} ->
                            case
                                rewrite_avps(Dictionary, Tail, Mode, ForceMask, IsS13Ecr, Policy)
                            of
                                {ok, RedactedTail} ->
                                    SafePadding =
                                        case Policy of
                                            {cx, _} -> binary:copy(<<0>>, byte_size(Padding));
                                            {sh, _} -> binary:copy(<<0>>, byte_size(Padding));
                                            {slh, _} -> binary:copy(<<0>>, byte_size(Padding));
                                            {slg, _} -> binary:copy(<<0>>, byte_size(Padding));
                                            legacy -> Padding
                                        end,
                                    {ok,
                                        <<AvpHeader/binary, RedactedData/binary, SafePadding/binary,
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

rewrite_classified(Dictionary, Code, VendorId, Name, Type, Data, Mode, ForceMask, IsS13Ecr, Policy) ->
    Class =
        case Policy of
            {cx, Parent} ->
                necto_diameter_capture_cx:classify(Dictionary, Parent, Code, VendorId, Name, Type);
            {sh, Parent} ->
                necto_diameter_capture_sh:classify(Dictionary, Parent, Code, VendorId, Name, Type);
            {slh, Parent} ->
                slh_sensitivity(Dictionary, Parent, Code, VendorId, Name, Type);
            {slg, Parent} ->
                slg_sensitivity(Dictionary, Parent, Code, VendorId, Name, Type);
            legacy ->
                sensitivity(Code, VendorId, Name, Type)
        end,
    case Class of
        unclassified ->
            {error, unclassifiable_avp};
        _ ->
            MustMask = ForceMask orelse (IsS13Ecr andalso s13_sensitive(Code, VendorId, Name)),
            rewrite_value(Dictionary, Name, Type, Data, Mode, MustMask, Class, IsS13Ecr, Policy)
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

rewrite_value(Dictionary, Name, 'Grouped', Data, Mode, ForceMask, Class, IsS13Ecr, Policy) ->
    NextPolicy =
        case Policy of
            {cx, _} -> {cx, Name};
            {sh, _} -> {sh, Name};
            {slh, _} -> {slh, Name};
            {slg, _} -> {slg, Name};
            legacy -> legacy
        end,
    rewrite_avps(
        Dictionary,
        Data,
        Mode,
        ForceMask orelse Class =:= profile orelse Class =:= authentication orelse
            Class =:= location,
        IsS13Ecr,
        NextPolicy
    );
rewrite_value(
    _Dictionary, _Name, 'DiameterURI', Data, _Mode, false, profile, _IsS13Ecr, {cx, _}
) when is_binary(Data), byte_size(Data) >= 7 ->
    {ok, <<"aaa://", (binary:copy(<<"x">>, byte_size(Data) - 6))/binary>>};
rewrite_value(_Dictionary, _Name, _Type, Data, _Mode, _ForceMask, Class, _IsS13Ecr, _Policy) when
    is_binary(Data),
    (Class =:= authentication orelse Class =:= profile orelse Class =:= ue_network orelse
        Class =:= location)
->
    {ok, binary:copy(<<0>>, byte_size(Data))};
rewrite_value(
    _Dictionary, _Name, _Type, Data, masked, _ForceMask, subscriber_id, _IsS13Ecr, _Policy
) when
    is_binary(Data)
->
    {ok, binary:copy(<<0>>, byte_size(Data))};
rewrite_value(
    _Dictionary,
    _Name,
    _Type,
    Data,
    unmasked_subscriber_ids,
    _ForceMask,
    subscriber_id,
    true,
    _Policy
) when is_binary(Data) ->
    {ok, binary:copy(<<0>>, byte_size(Data))};
rewrite_value(
    _Dictionary,
    _Name,
    _Type,
    Data,
    unmasked_subscriber_ids,
    true,
    subscriber_id,
    _IsS13Ecr,
    {cx, _}
) when is_binary(Data) ->
    {ok, binary:copy(<<0>>, byte_size(Data))};
rewrite_value(
    _Dictionary,
    _Name,
    _Type,
    Data,
    unmasked_subscriber_ids,
    true,
    subscriber_id,
    _IsS13Ecr,
    {sh, _}
) when is_binary(Data) ->
    {ok, binary:copy(<<0>>, byte_size(Data))};
rewrite_value(
    _Dictionary, _Name, _Type, Data, unmasked_subscriber_ids, true, subscriber_id, _IsS13Ecr, legacy
) when
    is_binary(Data)
->
    {ok, Data};
rewrite_value(_Dictionary, _Name, _Type, Data, _Mode, true, _Class, _IsS13Ecr, _Policy) when
    is_binary(Data)
->
    {ok, binary:copy(<<0>>, byte_size(Data))};
rewrite_value(_Dictionary, _Name, _Type, Data, _Mode, false, _Class, _IsS13Ecr, _Policy) when
    is_binary(Data)
->
    {ok, Data}.

avp_info(Dictionary, Code, VendorId, Policy) ->
    try Dictionary:avp_name(Code, VendorId) of
        {Name, Type} when
            is_atom(Name), Name =/= undefined, Name =/= 'AVP', is_atom(Type), Type =/= undefined
        ->
            {ok, Name, Type};
        _ when
            (element(1, Policy) =:= cx orelse element(1, Policy) =:= sh),
            VendorId =:= undefined
        ->
            avp_info(diameter_gen_base_rfc6733, Code, VendorId, legacy);
        _ ->
            {error, unclassifiable_avp}
    catch
        error:_ ->
            {error, unclassifiable_avp}
    end.

%% Classifications are bound to dictionary identity, not just an AVP name.
slh_sensitivity(opendsc_slh_r19, _, 2401, 10415, 'Serving-Node', 'Grouped') ->
    profile;
slh_sensitivity(opendsc_slh_r19, _, 2402, 10415, 'MME-Name', 'DiameterIdentity') ->
    profile;
slh_sensitivity(opendsc_slh_r19, _, 2408, 10415, 'MME-Realm', 'DiameterIdentity') ->
    profile;
slh_sensitivity(opendsc_slh_r19, _, 1, undefined, 'User-Name', 'UTF8String') ->
    subscriber_id;
slh_sensitivity(opendsc_slh_r19, _, 701, 10415, 'MSISDN', 'OctetString') ->
    subscriber_id;
slh_sensitivity(opendsc_slh_r19, _, 1402, 10415, 'IMEI', 'UTF8String') ->
    subscriber_id;
slh_sensitivity(opendsc_slh_r19, _, Code, VendorId, Name, Type) ->
    sensitivity(Code, VendorId, Name, Type).

slg_sensitivity(opendsc_slg_r19, _, 1, undefined, 'User-Name', 'UTF8String') ->
    subscriber_id;
slg_sensitivity(opendsc_slg_r19, _, 701, 10415, 'MSISDN', 'OctetString') ->
    subscriber_id;
slg_sensitivity(opendsc_slg_r19, _, 1402, 10415, 'IMEI', 'UTF8String') ->
    subscriber_id;
slg_sensitivity(opendsc_slg_r19, _, Code, 10415, Name, Type) when
    (Code =:= 1242 andalso Name =:= 'Location-Estimate' andalso Type =:= 'OctetString');
    (Code =:= 1407 andalso Name =:= 'Visited-PLMN-Id' andalso Type =:= 'OctetString');
    (Code =:= 1604 andalso Name =:= 'Cell-Global-Identity' andalso Type =:= 'OctetString');
    (Code =:= 1607 andalso Name =:= 'Service-Area-Identity' andalso Type =:= 'OctetString');
    (Code =:= 2401 andalso Name =:= 'Serving-Node' andalso Type =:= 'Grouped');
    (Code =:= 2513 andalso Name =:= 'Accuracy-Fulfilment-Indicator' andalso
        Type =:= 'Enumerated');
    (Code =:= 2514 andalso Name =:= 'Age-Of-Location-Estimate' andalso Type =:= 'Unsigned32');
    (Code =:= 2515 andalso Name =:= 'Velocity-Estimate' andalso Type =:= 'OctetString');
    (Code =:= 2516 andalso Name =:= 'EUTRAN-Positioning-Data' andalso Type =:= 'OctetString');
    (Code =:= 2517 andalso Name =:= 'ECGI' andalso Type =:= 'OctetString');
    (Code =:= 2524 andalso Name =:= 'GERAN-Positioning-Info' andalso Type =:= 'Grouped');
    (Code =:= 2527 andalso Name =:= 'UTRAN-Positioning-Info' andalso Type =:= 'Grouped');
    (Code =:= 2533 andalso Name =:= 'Area-Event-Info' andalso Type =:= 'Grouped');
    (Code =:= 2534 andalso Name =:= 'Area-Definition' andalso Type =:= 'Grouped');
    (Code =:= 2535 andalso Name =:= 'Area' andalso Type =:= 'Grouped');
    (Code =:= 2537 andalso Name =:= 'Area-Identification' andalso Type =:= 'OctetString');
    (Code =:= 2539 andalso Name =:= 'Interval-Time' andalso Type =:= 'Unsigned32');
    (Code =:= 2538 andalso Name =:= 'Occurrence-Info' andalso Type =:= 'Enumerated');
    (Code =:= 2543 andalso Name =:= 'Reporting-PLMN-List' andalso Type =:= 'Grouped');
    (Code =:= 2544 andalso Name =:= 'PLMN-ID-List' andalso Type =:= 'Grouped');
    (Code =:= 2547 andalso Name =:= 'Deferred-MT-LR-Data' andalso Type =:= 'Grouped');
    (Code =:= 2552 andalso Name =:= 'ESMLC-Cell-Info' andalso Type =:= 'Grouped');
    (Code =:= 2553 andalso Name =:= 'Cell-Portion-ID' andalso Type =:= 'Unsigned32');
    (Code =:= 2554 andalso Name =:= '1xRTT-RCID' andalso Type =:= 'OctetString');
    (Code =:= 2555 andalso Name =:= 'Delayed-Location-Reporting-Data' andalso
        Type =:= 'Grouped');
    (Code =:= 2556 andalso Name =:= 'Civic-Address' andalso Type =:= 'UTF8String');
    (Code =:= 2557 andalso Name =:= 'Barometric-Pressure' andalso Type =:= 'Unsigned32');
    (Code =:= 2558 andalso Name =:= 'UTRAN-Additional-Positioning-Data' andalso
        Type =:= 'OctetString');
    (Code =:= 2559 andalso Name =:= 'Motion-Event-Info' andalso Type =:= 'Grouped');
    (Code =:= 2560 andalso Name =:= 'Linear-Distance' andalso Type =:= 'Unsigned32');
    (Code =:= 2561 andalso Name =:= 'Maximum-Interval' andalso Type =:= 'Unsigned32');
    (Code =:= 2562 andalso Name =:= 'Sampling-Interval' andalso Type =:= 'Unsigned32');
    (Code =:= 2563 andalso Name =:= 'Reporting-Duration' andalso Type =:= 'Unsigned32');
    (Code =:= 2564 andalso Name =:= 'Reporting-Location-Requirements' andalso
        Type =:= 'Unsigned32');
    (Code =:= 2565 andalso Name =:= 'Additional-Area' andalso Type =:= 'Grouped')
->
    location;
slg_sensitivity(opendsc_slg_r19, _, _, _, _, _) ->
    public.

sensitivity(1, undefined, 'User-Name', 'UTF8String') -> subscriber_id;
sensitivity(33, undefined, 'Proxy-State', 'OctetString') -> profile;
sensitivity(263, undefined, 'Session-Id', 'UTF8String') -> public;
sensitivity(264, undefined, 'Origin-Host', 'DiameterIdentity') -> public;
sensitivity(268, undefined, 'Result-Code', 'Unsigned32') -> public;
sensitivity(277, undefined, 'Auth-Session-State', 'Enumerated') -> public;
sensitivity(279, undefined, 'Failed-AVP', 'Grouped') -> public;
sensitivity(280, undefined, 'Proxy-Host', 'DiameterIdentity') -> public;
sensitivity(282, undefined, 'Route-Record', 'DiameterIdentity') -> public;
sensitivity(283, undefined, 'Destination-Realm', 'DiameterIdentity') -> public;
sensitivity(284, undefined, 'Proxy-Info', 'Grouped') -> public;
sensitivity(293, undefined, 'Destination-Host', 'DiameterIdentity') -> public;
sensitivity(296, undefined, 'Origin-Realm', 'DiameterIdentity') -> public;
sensitivity(1401, 10415, 'Terminal-Information', 'Grouped') -> subscriber_id;
sensitivity(1402, 10415, 'IMEI', 'UTF8String') -> subscriber_id;
sensitivity(1403, 10415, 'Software-Version', 'UTF8String') -> subscriber_id;
sensitivity(1471, 10415, '3GPP2-MEID', 'OctetString') -> subscriber_id;
sensitivity(13, 10415, '3GPP-Charging-Characteristics', 'UTF8String') -> profile;
sensitivity(601, 10415, 'Public-Identity', 'UTF8String') -> subscriber_id;
sensitivity(606, 10415, 'User-Data', 'OctetString') -> profile;
sensitivity(609, 10415, 'SIP-Authenticate', 'OctetString') -> authentication;
sensitivity(610, 10415, 'SIP-Authorization', 'OctetString') -> authentication;
sensitivity(611, 10415, 'SIP-Authentication-Context', 'OctetString') -> authentication;
sensitivity(612, 10415, 'SIP-Auth-Data-Item', 'Grouped') -> authentication;
sensitivity(625, 10415, 'Confidentiality-Key', 'OctetString') -> authentication;
sensitivity(626, 10415, 'Integrity-Key', 'OctetString') -> authentication;
sensitivity(634, 10415, 'Wildcarded-Public-Identity', 'UTF8String') -> subscriber_id;
sensitivity(701, 10415, 'MSISDN', 'OctetString') -> subscriber_id;
sensitivity(1032, 10415, 'RAT-Type', 'Enumerated') -> public;
sensitivity(1400, 10415, 'Subscription-Data', 'Grouped') -> profile;
sensitivity(1405, 10415, 'ULR-Flags', 'Unsigned32') -> public;
sensitivity(1407, 10415, 'Visited-PLMN-Id', 'OctetString') -> public;
sensitivity(1413, 10415, 'Authentication-Info', 'Grouped') -> authentication;
sensitivity(1414, 10415, 'E-UTRAN-Vector', 'Grouped') -> authentication;
sensitivity(1447, 10415, 'RAND', 'OctetString') -> authentication;
sensitivity(1448, 10415, 'XRES', 'OctetString') -> authentication;
sensitivity(1449, 10415, 'AUTN', 'OctetString') -> authentication;
sensitivity(1450, 10415, 'KASME', 'OctetString') -> authentication;
sensitivity(1604, 10415, 'Cell-Global-Identity', 'OctetString') -> location;
sensitivity(30000, 10415, 'UE-IPv4-Address', 'OctetString') -> ue_network;
sensitivity(_, _, _, _) -> unclassified.

s13_sensitive(1, undefined, 'User-Name') -> true;
s13_sensitive(1401, 10415, 'Terminal-Information') -> true;
s13_sensitive(1402, 10415, 'IMEI') -> true;
s13_sensitive(1403, 10415, 'Software-Version') -> true;
s13_sensitive(1471, 10415, '3GPP2-MEID') -> true;
s13_sensitive(_, _, _) -> false.

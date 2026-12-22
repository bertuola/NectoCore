-module(opendsc_topology_hiding).
-include_lib("diameter/include/diameter.hrl").
-moduledoc """
S6a/S6d topology-hiding AVP transformation boundary.

## Configuration

This module does not read application environment or files directly. It
consumes a validated partner policy snapshot and key ring.
""".

-export([
    hide_identity/5,
    restore_identity/4,
    transform_egress/5,
    transform_ingress/4,
    validate_no_internal_hosts/3,

    transform_packet_egress/5,
    transform_packet_ingress/4
]).

-doc "Transform a decoded Diameter packet on egress without exposing partial output. Introduced in 0.1.0.".
-spec transform_packet_egress(#diameter_packet{}, binary(), binary(), map(), integer()) ->
    {ok, #diameter_packet{}} | {error, term()}.
transform_packet_egress(Packet, Partner, Realm, Ring, RetentionDays) ->
    case Packet#diameter_packet.avps of
        undefined ->
            transform_packet_message_egress(
                Packet, Partner, Realm, Ring, RetentionDays
            );
        Avps when is_list(Avps) ->
            case
                transform_avps_egress(
                    Avps, Partner, Realm, Ring, RetentionDays, []
                )
            of
                {ok, TransformedAvps} ->
                    {ok, Packet#diameter_packet{avps = TransformedAvps}};
                Error ->
                    Error
            end;
        _ ->
            {error, malformed_packet}
    end.

transform_packet_message_egress(
    #diameter_packet{msg = [Header | Avps]} = Packet,
    Partner,
    Realm,
    Ring,
    RetentionDays
) when is_list(Avps) ->
    case
        transform_avps_egress(
            Avps, Partner, Realm, Ring, RetentionDays, []
        )
    of
        {ok, TransformedAvps} ->
            {ok, Packet#diameter_packet{msg = [Header | TransformedAvps]}};
        Error -> Error
    end;
transform_packet_message_egress(_Packet, _Partner, _Realm, _Ring, _RetentionDays) ->
    {error, malformed_packet}.

-doc "Resolve packet host AVPs on ingress and fail closed on an invalid identity. Introduced in 0.1.0.".
-spec transform_packet_ingress(#diameter_packet{}, binary(), binary(), map()) ->
    {ok, #diameter_packet{}} | {error, term()}.
transform_packet_ingress(Packet, Partner, Realm, Ring) ->
    case transform_avps_ingress(Packet#diameter_packet.avps, Partner, Realm, Ring, []) of
        {ok, Avps} -> {ok, Packet#diameter_packet{avps = Avps}};
        Error -> Error
    end.

-doc "Hide one internal identity for a partner. Introduced in 0.1.0.".
-spec hide_identity(binary(), binary(), binary(), binary(), integer()) ->
    {ok, binary()} | {error, term()}.
hide_identity(Partner, Host, Realm, Ring, RetentionDays) ->
    case opendsc_pseudonym:issue(Partner, Host, Realm, Ring, RetentionDays) of
        {ok, Pseudonym} ->
            _ = necto_core_log:emit(<<"topology.identity_hidden">>, #{
                partner_id => Partner,
                application_id => 16777251,
                avp_category => host_identity,
                internal_host => Host,
                pseudonym => Pseudonym
            }),
            {ok, Pseudonym};
        Error ->
            Error
    end.

-doc "Restore one partner pseudonym. Introduced in 0.1.0.".
-spec restore_identity(binary(), binary(), binary(), map()) ->
    {ok, binary()} | {error, term()}.
restore_identity(Partner, Pseudonym, Realm, Ring) ->
    case opendsc_pseudonym:resolve(Partner, Pseudonym, Realm, Ring) of
        {ok, Host} ->
            _ = necto_core_log:emit(<<"topology.pseudonym_resolved">>, #{
                partner_id => Partner,
                application_id => 16777251,
                avp_category => host_identity,
                internal_host => Host,
                pseudonym => Pseudonym
            }),
            {ok, Host};
        {error, Reason} = Error ->
            _ = necto_core_log:emit(<<"topology.pseudonym_unresolvable">>, #{
                partner_id => Partner,
                application_id => 16777251,
                avp_category => host_identity,
                reason => bounded_reason(Reason)
            }),
            _ = necto_pseudonym_health:observe(
                Partner,
                atom_to_binary(bounded_reason(Reason), utf8)
            ),
            Error
    end.

-doc "Transform a private value copy on egress. Introduced in 0.1.0.".
-spec transform_egress(term(), binary(), binary(), map(), integer()) ->
    {ok, term()} | {error, term()}.
transform_egress(Value, Partner, Realm, Ring, RetentionDays) ->
    transform(Value, egress, Partner, Realm, Ring, RetentionDays).

-doc "Transform a private value copy on ingress. Introduced in 0.1.0.".
-spec transform_ingress(term(), binary(), binary(), map()) ->
    {ok, term()} | {error, term()}.
transform_ingress(Value, Partner, Realm, Ring) ->
    transform(Value, ingress, Partner, Realm, Ring, 0).

-doc "Recursively reject a value containing a configured internal host. Introduced in 0.1.0.".
-spec validate_no_internal_hosts(term(), [binary()], term()) -> ok | {error, term()}.
validate_no_internal_hosts(Value, Hosts, Context) ->
    case binary_contains_host(Value, Hosts) of
        true -> {error, {internal_host_leak, Context}};
        false -> ok
    end.

transform(Map, Direction, Partner, Realm, Ring, RetentionDays) when is_map(Map) ->
    try
        {ok,
            maps:map(
                fun(Key, Value) ->
                    case transform_key(Key) of
                        hide_or_restore ->
                            case Key of
                                session_id ->
                                    transform_session_id(
                                        Value,
                                        Direction,
                                        Partner,
                                        Realm,
                                        Ring,
                                        RetentionDays
                                    );
                                _ ->
                                    case
                                        transform(
                                            Value,
                                            Direction,
                                            Partner,
                                            Realm,
                                            Ring,
                                            RetentionDays
                                        )
                                    of
                                        {ok, Transformed} ->
                                            Transformed;
                                        {error, Reason} ->
                                            erlang:error({topology_hiding_failed, Reason})
                                    end
                            end;
                        recurse ->
                            case is_map(Value) orelse is_list(Value) of
                                true ->
                                    transform_value(
                                        Value,
                                        Direction,
                                        Partner,
                                        Realm,
                                        Ring,
                                        RetentionDays
                                    );
                                false ->
                                    Value
                            end
                    end
                end,
                Map
            )}
    catch
        error:{topology_hiding_failed, Reason} -> {error, Reason}
    end;
transform(List, Direction, Partner, Realm, Ring, RetentionDays) when is_list(List) ->
    transform_list(List, Direction, Partner, Realm, Ring, RetentionDays, []);
transform(Value, Direction, Partner, Realm, Ring, RetentionDays) ->
    case is_binary(Value) of
        true ->
            case Direction of
                egress ->
                    case
                        opendsc_pseudonym:issue(
                            Partner, Value, Realm, Ring, RetentionDays
                        )
                    of
                        {ok, Pseudonym} -> {ok, Pseudonym};
                        {error, Reason} -> {error, Reason}
                    end;
                ingress ->
                    case pseudonym_candidate(Value, Realm) of
                        true ->
                            case opendsc_pseudonym:resolve(Partner, Value, Realm, Ring) of
                                {ok, Host} -> {ok, Host};
                                {error, Reason} -> {error, Reason}
                            end;
                        false ->
                            {ok, Value}
                    end
            end;
        false ->
            {ok, Value}
    end.

transform_key(Key) ->
    case Key of
        origin_host -> hide_or_restore;
        destination_host -> hide_or_restore;
        route_record -> hide_or_restore;
        proxy_host -> hide_or_restore;
        error_reporting_host -> hide_or_restore;
        session_id -> hide_or_restore;
        redirect_host -> hide_or_restore;
        coupled_node_diameter_id -> hide_or_restore;
        sgs_mme_identity -> hide_or_restore;
        scef_id -> hide_or_restore;
        trace_reporting_consumer_uri -> hide_or_restore;
        failed_avp -> recurse;
        proxy_info -> recurse;
        mip6_agent_info -> recurse;
        _ -> recurse
    end.

transform_value(Value, Direction, Partner, Realm, Ring, RetentionDays) ->
    case transform(Value, Direction, Partner, Realm, Ring, RetentionDays) of
        {ok, Result} -> Result;
        {error, Reason} -> erlang:error({topology_hiding_failed, Reason})
    end.

transform_session_id(Value, Direction, Partner, Realm, Ring, RetentionDays) when
    is_binary(Value)
->
    case binary:split(Value, <<";">>, []) of
        [Host, Suffix] ->
            case transform(Host, Direction, Partner, Realm, Ring, RetentionDays) of
                {ok, Transformed} -> {ok, <<Transformed/binary, ";", Suffix/binary>>};
                {error, Reason} -> {error, Reason}
            end;
        [Whole] ->
            case binary:split(Whole, <<":">>, []) of
                [Host, Rest] ->
                    case transform(Host, Direction, Partner, Realm, Ring, RetentionDays) of
                        {ok, Transformed} -> {ok, <<Transformed/binary, ":", Rest/binary>>};
                        {error, Reason} -> {error, Reason}
                    end;
                _ ->
                    {ok, Whole}
            end
    end;
transform_session_id(Value, _Direction, _Partner, _Realm, _Ring, _RetentionDays) ->
    {ok, Value}.

transform_list([], _Direction, _Partner, _Realm, _Ring, _RetentionDays, Acc) ->
    {ok, lists:reverse(Acc)};
transform_list([Value | Rest], Direction, Partner, Realm, Ring, RetentionDays, Acc) ->
    case transform(Value, Direction, Partner, Realm, Ring, RetentionDays) of
        {ok, Transformed} ->
            transform_list(
                Rest,
                Direction,
                Partner,
                Realm,
                Ring,
                RetentionDays,
                [Transformed | Acc]
            );
        {error, Reason} ->
            {error, Reason}
    end.

binary_contains_host(Value, Hosts) when is_binary(Value) ->
    lists:any(fun(Host) -> binary:match(Value, Host) =/= nomatch end, Hosts);
binary_contains_host(Value, Hosts) when is_map(Value) ->
    lists:any(
        fun({_, Child}) ->
            binary_contains_host(Child, Hosts)
        end,
        maps:to_list(Value)
    );
binary_contains_host(Value, Hosts) when is_list(Value) ->
    lists:any(fun(Child) -> binary_contains_host(Child, Hosts) end, Value);
binary_contains_host(_, _) ->
    false.

transform_avps_egress([], _Partner, _Realm, _Ring, _RetentionDays, Acc) ->
    {ok, lists:reverse(Acc)};
transform_avps_egress([Entry | Rest], Partner, Realm, Ring, RetentionDays, Acc) ->
    case transform_avp_egress(Entry, Partner, Realm, Ring, RetentionDays) of
        {ok, Transformed} ->
            transform_avps_egress(
                Rest,
                Partner,
                Realm,
                Ring,
                RetentionDays,
                [Transformed | Acc]
            );
        Error ->
            Error
    end.

transform_avps_ingress([], _Partner, _Realm, _Ring, Acc) ->
    {ok, lists:reverse(Acc)};
transform_avps_ingress([Entry | Rest], Partner, Realm, Ring, Acc) ->
    case transform_avp_ingress(Entry, Partner, Realm, Ring) of
        {ok, Transformed} ->
            transform_avps_ingress(Rest, Partner, Realm, Ring, [Transformed | Acc]);
        Error ->
            Error
    end.

transform_avp_egress(
    #diameter_avp{code = Code, vendor_id = VendorId} = Avp,
    Partner,
    Realm,
    Ring,
    RetentionDays
) when
    Code =:= 264;
    Code =:= 293;
    Code =:= 282;
    Code =:= 280;
    Code =:= 294;
    Code =:= 263;
    Code =:= 1666;
    Code =:= 1664;
    Code =:= 3125
->
    case valid_avp_vendor(Code, VendorId) of
        true ->
            case avp_binary_value(Avp) of
                {ok, Data} ->
                    transform_host_avp_egress(
                        Avp, Code, Data, Partner, Realm, Ring, RetentionDays
                    );
                Error ->
                    Error
            end;
        false ->
            {ok, Avp}
    end;
transform_avp_egress(
    #diameter_avp{code = Code, vendor_id = VendorId} = Avp,
    Partner,
    Realm,
    Ring,
    RetentionDays
) when
    Code =:= 292; Code =:= 1727
->
    case valid_avp_vendor(Code, VendorId) of
        true ->
            case avp_binary_value(Avp) of
                {ok, Data} ->
                    case
                        transform_uri_host(
                            Data,
                            egress,
                            Partner,
                            Realm,
                            Ring,
                            RetentionDays
                        )
                    of
                        {ok, Transformed} ->
                            {ok, Avp#diameter_avp{data = Transformed, value = undefined}};
                        Error ->
                            Error
                    end;
                Error ->
                    Error
            end;
        false ->
            {ok, Avp}
    end;
transform_avp_egress(
    #diameter_avp{code = Code, vendor_id = VendorId} = Avp,
    Partner,
    Realm,
    Ring,
    RetentionDays
) when
    Code =:= 279; Code =:= 284; Code =:= 486; Code =:= 348
->
    case valid_avp_vendor(Code, VendorId) of
        false ->
            {ok, Avp};
        true ->
            case transform_group_data(
                Avp#diameter_avp.data,
                egress,
                Partner,
                Realm,
                Ring,
                RetentionDays
            ) of
                {ok, Data} -> {ok, Avp#diameter_avp{data = Data, value = undefined}};
                Error -> Error
            end
    end;
transform_avp_egress(Entries, Partner, Realm, Ring, RetentionDays) when
    is_list(Entries)
->
    transform_avps_egress(Entries, Partner, Realm, Ring, RetentionDays, []);
transform_avp_egress(
    {'Origin-Host', Host},
    Partner,
    Realm,
    Ring,
    RetentionDays
) when is_binary(Host) ->
    case issue_identity_or_reason(Host, Partner, Realm, Ring, RetentionDays) of
        {ok, Pseudonym} -> {ok, {'Origin-Host', Pseudonym}};
        Error -> Error
    end;
transform_avp_egress(
    #diameter_avp{
        data = {diameter_gen_base_rfc6733, 'Route-Record', Host}
    } = Avp,
    Partner,
    Realm,
    Ring,
    RetentionDays
) when is_binary(Host) ->
    case issue_identity_or_reason(Host, Partner, Realm, Ring, RetentionDays) of
        {ok, Pseudonym} ->
            {ok, Avp#diameter_avp{
                data = {diameter_gen_base_rfc6733, 'Route-Record', Pseudonym},
                value = undefined
            }};
        Error ->
            Error
    end;
transform_avp_egress(
    {diameter_gen_base_rfc6733, 'Route-Record', Host},
    Partner,
    Realm,
    Ring,
    RetentionDays
) when is_binary(Host) ->
    case issue_identity_or_reason(Host, Partner, Realm, Ring, RetentionDays) of
        {ok, Pseudonym} -> {ok, {diameter_gen_base_rfc6733, 'Route-Record', Pseudonym}};
        Error -> Error
    end;
transform_avp_egress(Entry, _Partner, _Realm, _Ring, _RetentionDays) ->
    {ok, Entry}.

transform_host_avp_egress(Avp, 263, Data, Partner, Realm, Ring, RetentionDays) ->
    case transform_session_value(Data, egress, Partner, Realm, Ring, RetentionDays) of
        {ok, Transformed} -> {ok, Avp#diameter_avp{data = Transformed, value = undefined}};
        Error -> Error
    end;
transform_host_avp_egress(Avp, _Code, Data, Partner, Realm, Ring, RetentionDays) ->
    case issue_identity_or_reason(Data, Partner, Realm, Ring, RetentionDays) of
        {ok, Transformed} -> {ok, Avp#diameter_avp{data = Transformed, value = undefined}};
        Error -> Error
    end.

transform_avp_ingress(
    #diameter_avp{code = 264, vendor_id = undefined} = Avp,
    _Partner,
    _Realm,
    _Ring
) ->
    {ok, Avp};
transform_avp_ingress(
    #diameter_avp{code = 282, vendor_id = undefined} = Avp,
    Partner,
    Realm,
    Ring
) ->
    case avp_binary_value(Avp) of
        {ok, Data} ->
            case pseudonym_candidate(Data, Realm) of
                true ->
                    case opendsc_pseudonym:resolve(Partner, Data, Realm, Ring) of
                        {ok, Host} ->
                            {ok, Avp#diameter_avp{data = Host, value = undefined}};
                        {error, Reason} ->
                            {error, Reason}
                    end;
                false ->
                    {ok, Avp}
            end;
        Error ->
            Error
    end;
transform_avp_ingress(
    #diameter_avp{code = Code, vendor_id = VendorId} = Avp,
    Partner,
    Realm,
    Ring
) when
    Code =:= 293;
    Code =:= 282;
    Code =:= 280;
    Code =:= 294;
    Code =:= 263;
    Code =:= 1666;
    Code =:= 1664;
    Code =:= 3125
->
    case valid_avp_vendor(Code, VendorId) of
        true ->
            case avp_binary_value(Avp) of
                {ok, Data} ->
                    Value =
                        case Code of
                            263 ->
                                transform_session_value(
                                    Data,
                                    ingress,
                                    Partner,
                                    Realm,
                                    Ring,
                                    0
                                );
                            _ ->
                                transform(Data, ingress, Partner, Realm, Ring, 0)
                        end,
                    case Value of
                        {ok, Transformed} ->
                            {ok, Avp#diameter_avp{data = Transformed, value = undefined}};
                        {error, Reason} ->
                            {error, Reason}
                    end;
                Error ->
                    Error
            end;
        false -> {ok, Avp}
    end;
transform_avp_ingress(
    #diameter_avp{code = Code, vendor_id = VendorId} = Avp,
    Partner,
    Realm,
    Ring
) when
    Code =:= 292; Code =:= 1727
->
    case valid_avp_vendor(Code, VendorId) of
        true ->
            case avp_binary_value(Avp) of
                {ok, Data} ->
                    case transform_uri_host(Data, ingress, Partner, Realm, Ring, 0) of
                        {ok, Transformed} ->
                            {ok, Avp#diameter_avp{data = Transformed, value = undefined}};
                        Error ->
                            Error
                    end;
                Error ->
                    Error
            end;
        false -> {ok, Avp}
    end;
transform_avp_ingress(
    #diameter_avp{code = Code, vendor_id = VendorId} = Avp,
    Partner,
    Realm,
    Ring
) when
    Code =:= 279; Code =:= 284; Code =:= 486; Code =:= 348
->
    case valid_avp_vendor(Code, VendorId) of
        true ->
            case transform_group_data(
                Avp#diameter_avp.data,
                ingress,
                Partner,
                Realm,
                Ring,
                0
            ) of
                {ok, Data} -> {ok, Avp#diameter_avp{data = Data, value = undefined}};
                Error -> Error
            end;
        false ->
            {ok, Avp}
    end;
transform_avp_ingress(Entries, Partner, Realm, Ring) when is_list(Entries) ->
    transform_avps_ingress(Entries, Partner, Realm, Ring, []);
transform_avp_ingress(Entry, _Partner, _Realm, _Ring) ->
    {ok, Entry}.

avp_binary_value(#diameter_avp{data = Data}) when is_binary(Data) ->
    {ok, Data};
avp_binary_value(#diameter_avp{data = Data}) when is_list(Data) ->
    text_binary(Data);
avp_binary_value(#diameter_avp{data = undefined, value = Value}) ->
    text_binary(Value);
avp_binary_value(_) ->
    {error, malformed_avp_data}.

text_binary(Value) when is_binary(Value) ->
    {ok, Value};
text_binary(Value) when is_list(Value) ->
    try unicode:characters_to_binary(Value) of
        Binary when is_binary(Binary) -> {ok, Binary};
        _ -> {error, malformed_avp_data}
    catch
        error:badarg -> {error, malformed_avp_data}
    end;
text_binary(_) ->
    {error, malformed_avp_data}.

transform_group_data(Data, egress, Partner, Realm, Ring, RetentionDays)
        when is_list(Data) ->
    transform_avps_egress(Data, Partner, Realm, Ring, RetentionDays, []);
transform_group_data(Data, ingress, Partner, Realm, Ring, _RetentionDays)
        when is_list(Data) ->
    transform_avps_ingress(Data, Partner, Realm, Ring, []);
transform_group_data(Data, Direction, Partner, Realm, Ring, RetentionDays)
        when is_binary(Data) ->
    case decode_group_data(Data) of
        {ok, Avps} ->
            case Direction of
                egress ->
                    case transform_avps_egress(
                        Avps, Partner, Realm, Ring, RetentionDays, []
                    ) of
                        {ok, Transformed} -> encode_group_data(Transformed);
                        Error -> Error
                    end;
                ingress ->
                    case transform_avps_ingress(Avps, Partner, Realm, Ring, []) of
                        {ok, Transformed} -> encode_group_data(Transformed);
                        Error -> Error
                    end
            end;
        Error ->
            Error
    end;
transform_group_data(_, _, _, _, _, _) ->
    {error, malformed_grouped_avp}.

decode_group_data(Data) ->
    Length = 20 + byte_size(Data),
    Packet = <<
        1:8,
        Length:24,
        16#C0:8,
        316:24,
        16777251:32,
        0:32,
        0:32,
        Data/binary
    >>,
    try diameter_codec:decode(opendsc_s6a_r19, Packet) of
        #diameter_packet{avps = Avps, errors = Errors} when is_list(Avps) ->
            case lists:all(fun missing_required_avp_error/1, Errors) of
                true -> {ok, Avps};
                false -> {error, malformed_grouped_avp}
            end;
        _ ->
            {error, malformed_grouped_avp}
    catch
        error:badarg ->
            {error, malformed_grouped_avp}
    end.

missing_required_avp_error(5005) ->
    true;
missing_required_avp_error({5005, _}) ->
    true;
missing_required_avp_error(_) ->
    false.

encode_group_data(Avps) ->
    Header = #diameter_header{
        version = 1,
        cmd_code = 316,
        application_id = 16777251,
        hop_by_hop_id = 0,
        end_to_end_id = 0,
        is_request = true,
        is_proxiable = true
    },
    case diameter_codec:encode(opendsc_s6a_r19, [Header | Avps]) of
        #diameter_packet{bin = <<_:20/binary, Data/binary>>} ->
            {ok, Data};
        _ ->
            {error, malformed_grouped_avp}
    end.

valid_avp_vendor(Code, 10415) when
    Code =:= 1664; Code =:= 1666; Code =:= 1727; Code =:= 3125
->
    true;
valid_avp_vendor(Code, 0) when
    Code =:= 263;
    Code =:= 264;
    Code =:= 279;
    Code =:= 280;
    Code =:= 282;
    Code =:= 284;
    Code =:= 292;
    Code =:= 293;
    Code =:= 294;
    Code =:= 348;
    Code =:= 486
->
    true;
valid_avp_vendor(Code, undefined) when
    Code =:= 263;
    Code =:= 264;
    Code =:= 279;
    Code =:= 280;
    Code =:= 282;
    Code =:= 284;
    Code =:= 292;
    Code =:= 293;
    Code =:= 294;
    Code =:= 348;
    Code =:= 486
->
    true;
valid_avp_vendor(_, _) ->
    false.

issue_identity_or_reason(Host, Partner, Realm, Ring, RetentionDays) ->
    opendsc_pseudonym:issue(Partner, Host, Realm, Ring, RetentionDays).

transform_session_value(SessionId, Direction, Partner, Realm, Ring, RetentionDays) ->
    transform_session_id(SessionId, Direction, Partner, Realm, Ring, RetentionDays).

transform_uri_host(Uri, Direction, Partner, Realm, Ring, RetentionDays) ->
    case binary:split(Uri, <<"://">>) of
        [Scheme, Rest] ->
            case binary:split(Rest, <<"/">>) of
                [Authority | Path] ->
                    {Host, AuthorityTail} = uri_authority_host(Authority),
                    case transform(Host, Direction, Partner, Realm, Ring, RetentionDays) of
                        {ok, TransformedHost} ->
                            RebuiltAuthority = <<TransformedHost/binary, AuthorityTail/binary>>,
                            Tail =
                                case Path of
                                    [] ->
                                        <<>>;
                                    _ ->
                                        iolist_to_binary([
                                            <<"/">>,
                                            binary:join(Path, <<"/">>)
                                        ])
                                end,
                            {ok, <<Scheme/binary, "://", RebuiltAuthority/binary, Tail/binary>>};
                        Error ->
                            Error
                    end;
                _ ->
                    {ok, Uri}
            end;
        [_] ->
            {ok, Uri}
    end.

uri_authority_host(Authority) ->
    case binary:match(Authority, [<<":">>, <<";">>]) of
        {Offset, 1} ->
            {
                binary:part(Authority, 0, Offset),
                binary:part(Authority, Offset, byte_size(Authority) - Offset)
            };
        nomatch ->
            {Authority, <<>>}
    end.

bounded_reason(unknown_pseudonym) -> unknown_pseudonym;
bounded_reason(expired_pseudonym) -> expired_pseudonym;
bounded_reason(unavailable_key) -> unavailable_key;
bounded_reason(wrong_realm) -> wrong_realm;
bounded_reason(malformed_pseudonym) -> malformed_pseudonym;
bounded_reason(hmac_mismatch) -> hmac_mismatch.

pseudonym_candidate(Value, Realm) when is_binary(Value), is_binary(Realm) ->
    Labels = binary:split(Value, <<".">>, [global]),
    RealmLabels = binary:split(Realm, <<".">>, [global]),
    case length(Labels) >= 3 of
        false ->
            false;
        true ->
            EncodedRealm =
                case Labels of
                    [EncodedKeyId, EncodedToken | _] ->
                        valid_key_label(EncodedKeyId) andalso
                            valid_token_label(EncodedToken);
                    _ ->
                        false
                end,
            ConfiguredRealm =
                case {Labels, length(Labels) - length(RealmLabels)} of
                    {[RealmKeyId, RealmToken | _], 2} ->
                        valid_key_label(RealmKeyId) andalso
                            byte_size(RealmToken) =:= 26 andalso
                            lists:suffix(
                                canonical_labels(RealmLabels),
                                canonical_labels(Labels)
                            );
                    _ ->
                        false
                end,
            ConfiguredRealm orelse EncodedRealm
    end;
pseudonym_candidate(_, _) ->
    false.

canonical_labels(Labels) ->
    [string:lowercase(Label) || Label <- Labels].

valid_key_label(Label) when byte_size(Label) > 0, byte_size(Label) =< 63 ->
    re:run(Label, <<"^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$">>, [{capture, none}]) =:= match;
valid_key_label(_) ->
    false.

valid_token_label(<<Token:26/binary>>) ->
    lists:all(
        fun(Byte) ->
            (Byte >= $a andalso Byte =< $z) orelse (Byte >= $2 andalso Byte =< $7)
        end,
        binary_to_list(Token)
    );
valid_token_label(_) ->
    false.

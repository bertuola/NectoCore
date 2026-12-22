-module(necto_diameter_s6a_validation).
-moduledoc <<
    "Validate decoded S6a/S6d packets against the Release 19 application dictionary and protocol envelope.\n",
    "Returns protocol error details for request handling without exposing AVP values to diagnostics.\n\n",
    "## Configuration\n\nThis module reads no configuration.\n"
>>.
-include_lib("diameter/include/diameter.hrl").
-export([validate/2, validate/3, validate_answer/2]).

-doc "Validate one decoded S6a/S6d request or answer. Returns `ok` or a protocol result code with the offending AVP when available. Introduced in 0.1.0.".
-spec validate(#diameter_packet{}, request | answer) ->
    ok | {error, #{result_code := 3000..5999, failed_avp => #diameter_avp{}}}.
validate(#diameter_packet{} = Packet, Direction) when Direction =:= request; Direction =:= answer ->
    validate(Packet, Direction, unknown).

-doc "Validate a packet using a trusted originating peer node type when known. Introduced in 0.1.0.".
-spec validate(#diameter_packet{}, request | answer, unknown | mme | sgsn | combined) ->
    ok | {error, #{result_code := 3000..5999, failed_avp => #diameter_avp{}}}.
validate(#diameter_packet{} = Packet, Direction, NodeType) when
    (Direction =:= request orelse Direction =:= answer) andalso
        (NodeType =:= unknown orelse NodeType =:= mme orelse NodeType =:= sgsn orelse
            NodeType =:= combined)
->
    case decode_packet(Packet) of
        {error, Code} ->
            validation_error(Code, undefined);
        #diameter_packet{} = Decoded ->
            validate_decoded(Decoded, Direction, NodeType)
    end.

-doc "Validate an S6a/S6d answer and its conditions against the already validated originating request. Introduced in 0.1.0.".
-spec validate_answer(#diameter_packet{}, #diameter_packet{}) ->
    ok | {error, #{result_code := 3000..5999, failed_avp => #diameter_avp{}}}.
validate_answer(#diameter_packet{} = Answer, #diameter_packet{} = Request) ->
    case validate(Answer, answer) of
        ok -> validate_answer_request_conditions(decode_packet(Answer), Request);
        Error -> Error
    end.

validate_answer_request_conditions(
    #diameter_packet{
        header = #diameter_header{cmd_code = 316, is_error = false}, avps = AnswerAvps
    },
    #diameter_packet{header = #diameter_header{cmd_code = 316}, avps = RequestAvps}
) ->
    %% TS 29.272 V19.6.0 table 5.2.1.1.1/2 and section 7.3.7.
    case {named_avps('Result-Code', AnswerAvps), named_avps('ULR-Flags', RequestAvps)} of
        {[Result], [Flags]} ->
            case {avp_integer(Result), avp_integer(Flags)} of
                {2001, Value} when is_integer(Value), Value band (1 bsl 2) =:= 0 ->
                    case require_avp('Subscription-Data', AnswerAvps) of
                        ok -> ok;
                        {error, Code, Avp} -> validation_error(Code, Avp)
                    end;
                {_, Value} when is_integer(Value) ->
                    ok;
                _ ->
                    validation_error(5004, Flags)
            end;
        {_, []} ->
            validation_error(5005, missing_avp('ULR-Flags'));
        _ ->
            ok
    end;
validate_answer_request_conditions(
    #diameter_packet{
        header = #diameter_header{cmd_code = 319, is_error = false} = Header, avps = AnswerAvps
    },
    #diameter_packet{header = #diameter_header{cmd_code = 319}, avps = RequestAvps}
) ->
    %% TS 29.272 V19.6.0 table 5.2.2.1.1/2 and sections 5.2.2.1.2 and 7.3.103.
    case validate_ida_flags(RequestAvps, AnswerAvps) of
        ok ->
            case named_avps('Result-Code', AnswerAvps) of
                [Result] ->
                    case avp_integer(Result) of
                        2001 ->
                            case validate_ida_monitoring(Header, RequestAvps, AnswerAvps) of
                                ok -> ok;
                                {error, Code, Avp} -> validation_error(Code, Avp)
                            end;
                        _ ->
                            ok
                    end;
                _ ->
                    ok
            end;
        Error ->
            Error
    end;
validate_answer_request_conditions(_, _) ->
    ok.

validate_ida_flags(RequestAvps, AnswerAvps) ->
    case {named_avps('Result-Code', AnswerAvps), named_avps('IDR-Flags', RequestAvps)} of
        {[Result], [Flags]} ->
            case {avp_integer(Result), avp_integer(Flags)} of
                {2001, Value} when
                    is_integer(Value), Value band (1 bsl 4) =/= 0, Value band (1 bsl 3) =:= 0
                ->
                    validation_error(5004, Result);
                {2001, Value} when is_integer(Value) ->
                    case require_ida_requested_data(Value, AnswerAvps) of
                        ok -> ok;
                        {error, Code, Avp} -> validation_error(Code, Avp)
                    end;
                {_, Value} when is_integer(Value) ->
                    ok;
                _ ->
                    validation_error(5004, Flags)
            end;
        _ ->
            ok
    end.

validate_ida_monitoring(Header, RequestAvps, AnswerAvps) ->
    case find_avp_entries(1400, 10415, RequestAvps) of
        [Subscription] ->
            case subscription_children(Header, Subscription) of
                {ok, Children} ->
                    case find_avp_entries(3122, 10415, Children) of
                        [] ->
                            ok;
                        Configurations ->
                            validate_monitoring_statuses(Header, Configurations, AnswerAvps)
                    end;
                Error ->
                    Error
            end;
        [] ->
            {error, 5005, missing_avp('Subscription-Data')}
    end.

validate_monitoring_statuses(Header, Configurations, AnswerAvps) ->
    Statuses = find_avp_entries(3142, 10415, AnswerAvps),
    case monitoring_references(Header, Configurations, request) of
        {ok, Requested} ->
            case monitoring_references(Header, Statuses, answer) of
                {ok, Returned} ->
                    case monitoring_statuses_cover(Requested, Returned) of
                        true -> ok;
                        false -> {error, 5005, missing_avp('Monitoring-Event-Config-Status')}
                    end;
                Error ->
                    Error
            end;
        Error ->
            Error
    end.

monitoring_references(_Header, [], _Direction) ->
    {ok, []};
monitoring_references(Header, [Entry | Rest], Direction) ->
    case subscription_children(Header, Entry) of
        {ok, Children} ->
            case monitoring_identity(Children, Direction) of
                {ok, Identity} ->
                    References =
                        case Direction of
                            request ->
                                monitoring_request_references(Children);
                            answer ->
                                monitoring_reference(
                                    'SCEF-Reference-ID', 'SCEF-Reference-ID-Ext', Children
                                )
                        end,
                    case monitoring_references(Header, Rest, Direction) of
                        {ok, Others} ->
                            {ok, [{Reference, Identity} || Reference <- References] ++ Others};
                        Error ->
                            Error
                    end;
                Error ->
                    Error
            end;
        Error ->
            Error
    end.

monitoring_identity(Children, Direction) ->
    case named_avps('SCEF-ID', Children) of
        [] when Direction =:= answer ->
            {ok, anonymous};
        [] ->
            {error, 5005, missing_avp('SCEF-ID')};
        [#diameter_avp{value = Value}] when is_binary(Value) ->
            {ok, necto_diameter_identity:key(Value)};
        [#diameter_avp{data = Data}] when is_binary(Data) ->
            {ok, necto_diameter_identity:key(Data)};
        [Avp | _] ->
            {error, 5004, Avp}
    end.

monitoring_statuses_cover(Requested, Returned) ->
    Explicit = maps:from_list([
        {Pair, true}
     || {_, Identity} = Pair <- Returned, Identity =/= anonymous
    ]),
    Anonymous = lists:foldl(
        fun
            ({Reference, anonymous}, Counts) ->
                maps:update_with(Reference, fun(N) -> N + 1 end, 1, Counts);
            (_, Counts) ->
                Counts
        end,
        #{},
        Returned
    ),
    Unique = maps:from_list([{Pair, true} || Pair <- Requested]),
    Missing = maps:fold(
        fun({Reference, _} = Pair, _, Counts) ->
            case maps:is_key(Pair, Explicit) of
                true -> Counts;
                false -> maps:update_with(Reference, fun(N) -> N + 1 end, 1, Counts)
            end
        end,
        #{},
        Unique
    ),
    maps:fold(
        fun(Reference, Count, Covered) ->
            Covered andalso maps:get(Reference, Anonymous, 0) >= Count
        end,
        true,
        Missing
    ).

monitoring_request_references(Children) ->
    monitoring_reference('SCEF-Reference-ID', 'SCEF-Reference-ID-Ext', Children) ++
        monitoring_reference(
            'SCEF-Reference-ID-for-Deletion', 'SCEF-Reference-ID-for-Deletion-Ext', Children
        ).

monitoring_reference(Name, ExtendedName, Children) ->
    case named_avps(ExtendedName, Children) of
        [] -> [{32, avp_integer(Avp)} || Avp <- named_avps(Name, Children)];
        Extended -> [{64, avp_integer(Avp)} || Avp <- Extended]
    end.

subscription_children(Header, Entry) ->
    case grouped_children(Entry) of
        {grouped, Children} ->
            {ok, Children};
        not_grouped ->
            case avp_header(Entry) of
                #diameter_avp{data = Data} = Avp when is_binary(Data) ->
                    case
                        decode_application_extension(Header#diameter_header{is_request = true}, Avp)
                    of
                        {ok, Decoded} ->
                            case grouped_children(Decoded) of
                                {grouped, Children} -> {ok, Children};
                                not_grouped -> {error, 5004, Avp}
                            end;
                        Error ->
                            Error
                    end;
                Avp ->
                    {error, 5004, Avp}
            end
    end.

require_ida_requested_data(Flags, Avps) ->
    case Flags band (1 bsl 2) of
        0 ->
            require_ida_location(Flags, Avps);
        _ ->
            case require_avp('EPS-User-State', Avps) of
                ok -> require_ida_location(Flags, Avps);
                Error -> Error
            end
    end.

require_ida_location(Flags, Avps) ->
    case Flags band (1 bsl 3) of
        0 -> ok;
        _ -> require_avp('EPS-Location-Information', Avps)
    end.

validate_decoded(#diameter_packet{errors = Errors} = Packet, Direction, NodeType) ->
    case first_decode_error(Errors) of
        none ->
            case validate_header(Packet, Direction) of
                ok ->
                    case invalid_integer_avp(Packet#diameter_packet.avps) of
                        none ->
                            case validate_session_state(Packet) of
                                ok -> validate_conditions_and_envelope(Packet, Direction, NodeType);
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

validate_conditions_and_envelope(Packet, Direction, NodeType) ->
    case validate_group_conditions(Packet#diameter_packet.avps) of
        ok ->
            case validate_command_conditions(Packet, Direction) of
                ok ->
                    case validate_node_type(Packet, Direction, NodeType) of
                        ok -> validate_answer_envelope(Packet, Direction);
                        {error, Code, Avp} -> validation_error(Code, Avp)
                    end;
                {error, Code, Avp} ->
                    validation_error(Code, Avp)
            end;
        {error, Code, Avp} ->
            validation_error(Code, Avp)
    end.

validate_node_type(
    #diameter_packet{header = #diameter_header{cmd_code = 316}, avps = Avps},
    request,
    mme
) ->
    %% TS 29.272 V19.6.0 section 7.3.7, table 7.3.7/1.
    case named_avps('ULR-Flags', Avps) of
        [Flags] ->
            case avp_integer(Flags) of
                Value when is_integer(Value), Value band (1 bsl 3) =:= 0 -> ok;
                _ -> {error, 5004, Flags}
            end;
        [] ->
            ok
    end;
validate_node_type(
    #diameter_packet{header = #diameter_header{cmd_code = 318}, avps = Avps},
    request,
    NodeType
) when NodeType =:= mme; NodeType =:= sgsn ->
    %% TS 29.272 V19.6.0 section 5.2.3.1.2.
    {Required, Forbidden} =
        case NodeType of
            mme ->
                {'Requested-EUTRAN-Authentication-Info',
                    'Requested-UTRAN-GERAN-Authentication-Info'};
            sgsn ->
                {'Requested-UTRAN-GERAN-Authentication-Info',
                    'Requested-EUTRAN-Authentication-Info'}
        end,
    case find_avp_entries(element(1, dictionary_avp_header(Forbidden)), 10415, Avps) of
        [Entry | _] -> {error, 5008, failed_group(Entry)};
        [] -> require_avp(Required, Avps)
    end;
validate_node_type(
    #diameter_packet{header = #diameter_header{cmd_code = 321}, avps = Avps},
    request,
    NodeType
) when NodeType =:= mme; NodeType =:= sgsn ->
    %% TS 29.272 V19.6.0 section 7.3.149.
    Forbidden =
        case NodeType of
            mme -> 2;
            sgsn -> 1
        end,
    case named_avps('PUR-Flags', Avps) of
        [Flags] ->
            case avp_integer(Flags) of
                Value when is_integer(Value), Value band Forbidden =:= 0 -> ok;
                _ -> {error, 5004, Flags}
            end;
        [] ->
            ok
    end;
validate_node_type(_, _, _) ->
    ok.

validate_group_conditions([]) ->
    ok;
validate_group_conditions([Entry | Rest]) ->
    case avp_header(Entry) of
        #diameter_avp{code = 279, vendor_id = undefined} ->
            %% RFC 6733 section 7.5 carries the offending AVP, not a valid value.
            validate_group_conditions(Rest);
        _ ->
            validate_group_entry(Entry, Rest)
    end.

validate_group_entry(Entry, Rest) ->
    case grouped_children(Entry) of
        {grouped, Children} ->
            case validate_group_arity(avp_header(Entry), Children) of
                ok ->
                    case validate_group_condition(avp_header(Entry), Children) of
                        ok ->
                            case validate_group_conditions(Children) of
                                ok -> validate_group_conditions(Rest);
                                Error -> Error
                            end;
                        Error ->
                            Error
                    end;
                Error ->
                    Error
            end;
        not_grouped ->
            case validate_scalar_condition(avp_header(Entry)) of
                ok -> validate_group_conditions(Rest);
                Error -> Error
            end
    end.

validate_group_arity(#diameter_avp{code = Code, vendor_id = VendorId}, Children) ->
    case dictionary_avp_name(Code, VendorId) of
        {Name, 'Grouped'} when is_atom(Name), Name =/= undefined ->
            validate_required_group_members(dictionary_avp_arity(Name), Children);
        _ ->
            ok
    end.

validate_required_group_members([], _Children) ->
    ok;
validate_required_group_members([{Name, 1} | Rest], Children) ->
    case named_avps(Name, Children) of
        [] ->
            {error, 5005, missing_avp(Name)};
        [_] ->
            validate_required_group_members(Rest, Children);
        [_, Duplicate | _] ->
            {error, 5009, avp_header(Duplicate)}
    end;
validate_required_group_members([_ | Rest], Children) ->
    validate_required_group_members(Rest, Children).

validate_scalar_condition(
    #diameter_avp{code = 493, vendor_id = undefined, type = 'UTF8String', data = Data} = Avp
) ->
    %% TS 29.272 V19.6.0 section 7.3.36 and TS 23.003 sections 9.1-9.2.1.
    case valid_service_selection(Data) of
        true -> ok;
        false -> {error, 5004, Avp}
    end;
validate_scalar_condition(_) ->
    ok.

valid_service_selection(<<"*">>) ->
    true;
valid_service_selection(Data) when is_binary(Data), byte_size(Data) > 0 ->
    Lower = necto_diameter_identity:key(Data),
    Labels = binary:split(Lower, <<".">>, [global]),
    EncodedLength = byte_size(Data) + 1,
    EncodedLength =< 63 andalso
        not reserved_apn_prefix(Lower) andalso
        lists:last(Labels) =/= <<"gprs">> andalso
        lists:all(fun valid_apn_label/1, Labels);
valid_service_selection(_) ->
    false.

reserved_apn_prefix(<<"rac", _/binary>>) -> true;
reserved_apn_prefix(<<"lac", _/binary>>) -> true;
reserved_apn_prefix(<<"sgsn", _/binary>>) -> true;
reserved_apn_prefix(<<"rnc", _/binary>>) -> true;
reserved_apn_prefix(_) -> false.

valid_apn_label(<<>>) ->
    false;
valid_apn_label(Label) ->
    apn_alphanumeric(binary:first(Label)) andalso
        apn_alphanumeric(binary:last(Label)) andalso
        lists:all(
            fun(Character) -> Character =:= $- orelse apn_alphanumeric(Character) end,
            binary_to_list(Label)
        ).

apn_alphanumeric(Character) ->
    (Character >= $a andalso Character =< $z) orelse
        (Character >= $0 andalso Character =< $9).

validate_group_condition(#diameter_avp{code = 1413, vendor_id = 10415}, Children) ->
    %% TS 29.272 V19.6.0 section 5.2.3.1.3.
    Vectors = [
        Entry
     || Entry <- Children,
        #diameter_avp{code = Code, vendor_id = Vendor} <- [avp_header(Entry)],
        Vendor =:= 10415,
        Code =:= 1414 orelse Code =:= 1415 orelse Code =:= 1416
    ],
    case Vectors of
        [_, _ | _] -> validate_vector_item_numbers(Vectors);
        _ -> ok
    end;
validate_group_condition(#diameter_avp{code = 1720, vendor_id = 10415}, Children) ->
    %% TS 29.272 V19.6.0 sections 7.3.139-140 and 7.3.245; TS 32.422 V19.7.0 sections 5.9a, 5.10.3-7, 5.10.30 and 5.10.34-35.
    case validate_nr_thresholds(nr_threshold_names(), Children) of
        ok -> validate_nr_job(Children);
        Error -> Error
    end;
validate_group_condition(#diameter_avp{code = 1622, vendor_id = 10415}, Children) ->
    %% TS 29.272 V19.6.0 sections 7.3.136, 7.3.139-140; TS 32.422 V19.7.0 sections 5.9a and 5.10.3-6, 5.10.8-9.
    validate_mdt_job(Children, common);
validate_group_condition(#diameter_avp{code = 1469, vendor_id = 10415}, Children) ->
    validate_pdp_context(Children);
validate_group_condition(#diameter_avp{code = 3113, vendor_id = 10415}, Children) ->
    %% TS 29.272 V19.6.0 section 7.3.193.
    require_scef_reference(Children);
validate_group_condition(#diameter_avp{code = 3114, vendor_id = 10415}, Children) ->
    %% TS 29.336 V19.1.0 section 8.4.26.
    Periodic = named_value_is('Periodic-Communication-Indicator', 0, Children),
    validate_avp_allowed_rules(
        [{'Communication-Duration-Time', Periodic}, {'Periodic-Time', Periodic}],
        Children
    );
validate_group_condition(#diameter_avp{code = 3122, vendor_id = 10415}, Children) ->
    validate_monitoring_configuration(Children);
validate_group_condition(#diameter_avp{code = 3123, vendor_id = 10415}, Children) ->
    validate_monitoring_event_report(Children);
validate_group_condition(#diameter_avp{code = 3129, vendor_id = 10415}, Children) ->
    %% TS 29.272 V19.6.0 section 7.3.197.
    case named_avps('Reachability-Type', Children) of
        [Avp] ->
            case avp_integer(Avp) of
                Value when is_integer(Value), Value band 3 =:= 2 -> ok;
                _ -> {error, 5004, Avp}
            end;
        [] ->
            ok
    end;
validate_group_condition(#diameter_avp{code = 3181, vendor_id = 10415}, Children) ->
    validate_pdn_status_report(Children);
validate_group_condition(_, _) ->
    ok.

validate_monitoring_configuration(Children) ->
    %% TS 29.272 V19.6.0 section 7.3.195 and TS 29.336 V19.1.0 section 8.4.2.
    case require_avp('SCEF-Realm', Children) of
        ok ->
            case require_scef_reference(Children) of
                ok -> validate_active_monitoring_configuration(Children);
                Error -> Error
            end;
        Error ->
            Error
    end.

require_scef_reference(Children) ->
    Names = [
        'SCEF-Reference-ID',
        'SCEF-Reference-ID-Ext',
        'SCEF-Reference-ID-for-Deletion',
        'SCEF-Reference-ID-for-Deletion-Ext'
    ],
    case lists:any(fun(Name) -> named_avps(Name, Children) =/= [] end, Names) of
        true -> ok;
        false -> {error, 5005, missing_avp('SCEF-Reference-ID')}
    end.

validate_active_monitoring_configuration(Children) ->
    Active =
        named_avps('SCEF-Reference-ID', Children) =/= [] orelse
            named_avps('SCEF-Reference-ID-Ext', Children) =/= [],
    case {Active, named_avps('Monitoring-Type', Children)} of
        {true, [Type]} ->
            %% TS 29.336 V19.1.0 section 8.4.7.
            case avp_integer(Type) of
                Value when is_integer(Value, 0, 11) ->
                    validate_monitoring_reports(Value, Children);
                _ ->
                    {error, 5004, Type}
            end;
        _ ->
            ok
    end.

validate_monitoring_event_report(Children) ->
    %% TS 29.272 V19.6.0 section 7.3.196.
    case named_avps('Monitoring-Type', Children) of
        [Type] ->
            case avp_integer(Type) of
                1 ->
                    case named_avps('Reachability-Information', Children) of
                        [] ->
                            {error, 5005, missing_avp('Reachability-Information')};
                        [Reachability] ->
                            case avp_integer(Reachability) of
                                1 -> ok;
                                _ -> {error, 5004, Reachability}
                            end
                    end;
                10 ->
                    validate_pdn_report_statuses(find_avp_entries(3181, 10415, Children));
                Value when is_integer(Value, 0, 11) ->
                    ok;
                _ ->
                    {error, 5004, Type}
            end;
        [] ->
            ok
    end.

validate_pdn_report_statuses([]) ->
    ok;
validate_pdn_report_statuses([Group | Rest]) ->
    case grouped_children(Group) of
        {grouped, Children} ->
            case named_avps('PDN-Connectivity-Status-Type', Children) of
                [Status] ->
                    case avp_integer(Status) of
                        0 -> validate_pdn_report_statuses(Rest);
                        _ -> {error, 5004, Status}
                    end;
                [] ->
                    {error, 5005, missing_avp('PDN-Connectivity-Status-Type')}
            end;
        not_grouped ->
            {error, 5004, failed_group(Group)}
    end.

validate_pdn_status_report(Children) ->
    %% TS 29.336 V19.1.0 section 8.4.77.
    case validate_pdn_report_type(Children) of
        ok -> validate_pdn_report_addresses(Children);
        Error -> Error
    end.

validate_pdn_report_type(Children) ->
    case named_avps('PDN-Type', Children) of
        [Type] ->
            case avp_integer(Type) of
                Value when is_integer(Value, 0, 2) ->
                    validate_avp_allowed_rules(
                        [
                            {'Non-IP-PDN-Type-Indicator', false},
                            {'Non-IP-Data-Delivery-Mechanism', false}
                        ],
                        Children
                    );
                _ ->
                    {error, 5004, Type}
            end;
        [] ->
            case named_avps('Non-IP-PDN-Type-Indicator', Children) of
                [Indicator] ->
                    case avp_integer(Indicator) of
                        1 -> require_avp('Non-IP-Data-Delivery-Mechanism', Children);
                        _ -> {error, 5004, Indicator}
                    end;
                [] ->
                    ok
            end
    end.

validate_pdn_report_addresses(Children) ->
    case named_avps('Served-Party-IP-Address', Children) of
        [] ->
            ok;
        [_, _, Third | _] ->
            {error, 5009, Third};
        Addresses ->
            case require_avp('PDN-Type', Children) of
                ok ->
                    case validate_ip_address_families(Addresses) of
                        ok -> validate_pdn_report_address_type(Addresses, Children);
                        Error -> Error
                    end;
                Error ->
                    Error
            end
    end.

validate_pdn_report_address_type([_, Second], Children) ->
    case named_value_is('PDN-Type', 2, Children) of
        true -> ok;
        false -> {error, 5004, Second}
    end;
validate_pdn_report_address_type(_, _) ->
    ok.

validate_ip_address_families([]) ->
    ok;
validate_ip_address_families([Address]) ->
    case address_family(Address) of
        Family when Family =:= 1; Family =:= 2 -> ok;
        _ -> {error, 5004, Address}
    end;
validate_ip_address_families([First, Second]) ->
    case {address_family(First), address_family(Second)} of
        {Family, Other} when
            (Family =:= 1 andalso Other =:= 2) orelse
                (Family =:= 2 andalso Other =:= 1)
        ->
            ok;
        {Family, _} when Family =/= 1, Family =/= 2 ->
            {error, 5004, First};
        _ ->
            {error, 5004, Second}
    end;
validate_ip_address_families([_, _, Third | _]) ->
    {error, 5009, Third}.

validate_monitoring_reports(6, Children) ->
    validate_presence_rules([{'Maximum-Number-of-Reports', false}], Children);
validate_monitoring_reports(2, Children) ->
    case named_avps('Maximum-Number-of-Reports', Children) of
        [Reports] ->
            case {avp_integer(Reports), monitoring_last_location(Children)} of
                {Value, true} when is_integer(Value), Value > 1 -> {error, 5004, Reports};
                {_, {error, _, _} = Error} -> Error;
                _ -> ok
            end;
        [] ->
            ok
    end;
validate_monitoring_reports(_, _) ->
    ok.

monitoring_last_location(Children) ->
    %% TS 29.336 V19.1.0 section 8.4.16 defaults an absent type to last known.
    case find_avp_entries(3135, 10415, Children) of
        [] ->
            true;
        [Group] ->
            case grouped_children(Group) of
                {grouped, Location} ->
                    case named_avps('MONTE-Location-Type', Location) of
                        [] -> true;
                        [Type] -> avp_integer(Type) =:= 1
                    end;
                not_grouped ->
                    {error, 5004, failed_group(Group)}
            end
    end.

validate_vector_item_numbers([]) ->
    ok;
validate_vector_item_numbers([Vector | Rest]) ->
    case grouped_children(Vector) of
        {grouped, Children} ->
            case require_avp('Item-Number', Children) of
                ok -> validate_vector_item_numbers(Rest);
                Error -> Error
            end;
        not_grouped ->
            {error, 5004, failed_group(Vector)}
    end.

validate_pdp_context(Children) ->
    %% TS 29.272 V19.6.0 sections 7.3.74, 7.3.75 and 7.3.75A.
    case named_avps('PDP-Type', Children) of
        [#diameter_avp{data = Type} = Avp] ->
            case lists:member(Type, [<<16#21>>, <<16#57>>, <<16#02>>]) of
                true -> validate_pdp_dependencies(Type, Children);
                false -> {error, 5004, Avp}
            end;
        [] ->
            ok
    end.

validate_pdp_dependencies(Type, Children) ->
    NonIp = Type =:= <<16#02>>,
    Rules = [
        {'Ext-PDP-Address', named_avps('PDP-Address', Children) =/= []},
        {'Ext-PDP-Type', not NonIp},
        {'Non-IP-Data-Delivery-Mechanism', NonIp},
        {'SCEF-ID', named_value_is('Non-IP-Data-Delivery-Mechanism', 1, Children)}
    ],
    case validate_avp_allowed_rules(Rules, Children) of
        ok ->
            case validate_ext_pdp_type(Children) of
                ok -> validate_pdp_addresses(Children);
                Error -> Error
            end;
        Error ->
            Error
    end.

validate_ext_pdp_type(Children) ->
    %% TS 29.060 section 7.7.27 encodes IPv4v6 as PDP Type Number 8D.
    case named_avps('Ext-PDP-Type', Children) of
        [] -> ok;
        [#diameter_avp{data = <<16#8D>>}] -> ok;
        [Avp | _] -> {error, 5004, Avp}
    end.

validate_avp_allowed_rules([], _) ->
    ok;
validate_avp_allowed_rules([{Name, Allowed} | Rest], Children) ->
    case {Allowed, named_avps(Name, Children)} of
        {false, [Avp | _]} -> {error, 5008, Avp};
        _ -> validate_avp_allowed_rules(Rest, Children)
    end.

validate_pdp_addresses(Children) ->
    case {named_avps('PDP-Address', Children), named_avps('Ext-PDP-Address', Children)} of
        {[Address], [Extended]} ->
            case {address_family(Address), address_family(Extended)} of
                {Family, Other} when Family =/= undefined, Other =/= undefined, Family =/= Other ->
                    ok;
                _ ->
                    {error, 5004, Extended}
            end;
        _ ->
            ok
    end.

address_family(#diameter_avp{data = <<Family:16, _/binary>>}) ->
    Family;
address_family(#diameter_avp{value = Value}) when is_tuple(Value), tuple_size(Value) =:= 4 ->
    1;
address_family(#diameter_avp{value = Value}) when is_tuple(Value), tuple_size(Value) =:= 8 ->
    2;
address_family(_) ->
    undefined.

validate_nr_thresholds([], _Children) ->
    ok;
validate_nr_thresholds([Name | Rest], Children) ->
    case named_avps(Name, Children) of
        [] ->
            validate_nr_thresholds(Rest, Children);
        [Avp] ->
            case avp_integer(Avp) of
                Value when is_integer(Value, 0, 127) -> validate_nr_thresholds(Rest, Children);
                _ -> {error, 5004, Avp}
            end;
        [_, Duplicate | _] ->
            {error, 5009, Duplicate}
    end.

nr_threshold_names() ->
    ['Event-Threshold-RSRP', 'Event-Threshold-RSRQ', 'Event-Threshold-SINR'].

validate_nr_job(Children) ->
    validate_mdt_job(Children, nr).

validate_mdt_job(Children, Kind) ->
    case named_avps('Job-Type', Children) of
        [Job] ->
            case avp_integer(Job) of
                Value when is_integer(Value) ->
                    validate_mdt_job_type(Value, Kind, Children);
                _ ->
                    {error, 5004, Job}
            end;
        [] ->
            ok;
        [_, Duplicate | _] ->
            {error, 5009, Duplicate}
    end.

validate_mdt_job_type(Value, common, Children) when Value =:= 1; Value =:= 6 ->
    case require_avp('Logging-Interval', Children) of
        ok -> require_avp('Logging-Duration', Children);
        Error -> Error
    end;
validate_mdt_job_type(Value, Kind, Children) ->
    case lists:member(Value, [0, 3, 9, 10, 12]) of
        true when Kind =:= nr -> validate_nr_measurements(Children);
        true -> validate_common_mdt_measurements(Children);
        false -> ok
    end.

validate_common_mdt_measurements(Children) ->
    case named_avps('List-Of-Measurements', Children) of
        [] ->
            require_avp('List-Of-Measurements', Children);
        [Measurements] ->
            case avp_integer(Measurements) of
                Value when is_integer(Value), Value band (1 bsl 24) =:= 0 -> ok;
                Value when is_integer(Value) -> validate_common_mdt_reporting(Children);
                _ -> {error, 5004, Measurements}
            end;
        [_, Duplicate | _] ->
            {error, 5009, Duplicate}
    end.

validate_common_mdt_reporting(Children) ->
    case named_avps('Reporting-Trigger', Children) of
        [] ->
            require_avp('Reporting-Trigger', Children);
        [Trigger] ->
            case avp_integer(Trigger) of
                Value when is_integer(Value), Value band (1 bsl 24) =:= 0 -> ok;
                Value when is_integer(Value) ->
                    case require_avp('Report-Interval', Children) of
                        ok -> require_avp('Report-Amount', Children);
                        Error -> Error
                    end;
                _ ->
                    {error, 5004, Trigger}
            end;
        [_, Duplicate | _] ->
            {error, 5009, Duplicate}
    end.

validate_nr_measurements(Children) ->
    case named_avps('List-Of-Measurements', Children) of
        [] ->
            require_avp('List-Of-Measurements', Children);
        [Measurements] ->
            case avp_integer(Measurements) of
                Value when is_integer(Value) ->
                    case Value band ((1 bsl 28) bor (1 bsl 19)) of
                        0 ->
                            validate_nr_m7_period(Value, Children);
                        _ ->
                            case require_avp('Collection-Period-M6-NR', Children) of
                                ok -> validate_nr_m7_period(Value, Children);
                                Error -> Error
                            end
                    end;
                _ ->
                    {error, 5004, Measurements}
            end;
        [_, Duplicate | _] ->
            {error, 5009, Duplicate}
    end.

validate_nr_m7_period(Value, Children) ->
    case Value band ((1 bsl 29) bor (1 bsl 20)) of
        0 ->
            validate_nr_rrm_period(Value, Children);
        _ ->
            case require_avp('Collection-Period-M7-NR', Children) of
                ok -> validate_nr_rrm_period(Value, Children);
                Error -> Error
            end
    end.

validate_nr_rrm_period(Value, Children) ->
    case Value band ((1 bsl 26) bor (1 bsl 27)) of
        0 ->
            validate_nr_reporting(Value, Children);
        _ ->
            case require_avp('Collection-Period-RRM-NR', Children) of
                ok -> validate_nr_reporting(Value, Children);
                Error -> Error
            end
    end.

validate_nr_reporting(Measurements, Children) ->
    M1 = Measurements band (1 bsl 24) =/= 0,
    case named_avps('Reporting-Trigger', Children) of
        [] when M1 -> require_avp('Reporting-Trigger', Children);
        [] ->
            ok;
        [Trigger] ->
            case avp_integer(Trigger) of
                Value when is_integer(Value) ->
                    Modes = Value band ((1 bsl 24) bor (1 bsl 25) bor (1 bsl 28)),
                    case Modes band (Modes - 1) of
                        0 when M1, Modes =:= 1 bsl 24 ->
                            case require_avp('Report-Interval', Children) of
                                ok -> require_avp('Report-Amount', Children);
                                Error -> Error
                            end;
                        0 when Modes =:= 1 bsl 25; Modes =:= 1 bsl 28 ->
                            case
                                lists:any(
                                    fun(Name) -> named_avps(Name, Children) =/= [] end,
                                    nr_threshold_names()
                                )
                            of
                                true -> ok;
                                false -> {error, 5005, missing_avp('Event-Threshold-RSRP')}
                            end;
                        0 ->
                            ok;
                        _ ->
                            {error, 5004, Trigger}
                    end;
                _ ->
                    {error, 5004, Trigger}
            end;
        [_, Duplicate | _] ->
            {error, 5009, Duplicate}
    end.

validate_session_state(#diameter_packet{header = Header, avps = Avps}) ->
    %% TS 29.272 V19.6.0 section 7.1.4; RFC 6733 section 7.1.5.
    case
        [
            Avp
         || Entry <- Avps,
            Avp <- [avp_header(Entry)],
            Avp#diameter_avp.vendor_id =:= undefined,
            (Avp#diameter_avp.code =:= 27 orelse Avp#diameter_avp.code =:= 291)
        ]
    of
        [Prohibited | _] -> {error, 5008, Prohibited};
        [] when Header#diameter_header.is_error =:= true -> ok;
        [] -> validate_auth_session_state(Avps)
    end.

validate_auth_session_state(Avps) ->
    case find_avps(277, undefined, Avps) of
        [Avp] ->
            case avp_integer(Avp) of
                1 -> ok;
                _ -> {error, 5004, Avp}
            end;
        [] ->
            ok
    end.

decode_packet(
    #diameter_packet{
        header = #diameter_header{is_request = false, is_error = true}, bin = Bin
    }
) when is_binary(Bin), byte_size(Bin) >= 20 ->
    try diameter_codec:decode(diameter_gen_relay, Bin) of
        #diameter_packet{} = Decoded -> Decoded
    catch
        error:badarg -> {error, 5004}
    end;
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

decode_error({5001, #diameter_avp{code = Code, vendor_id = undefined} = Avp}) when
    Code =:= 27; Code =:= 291
->
    {5008, Avp};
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
    #diameter_packet{
        header = #diameter_header{cmd_code = 316, is_error = false}, avps = Avps
    },
    answer
) ->
    %% TS 29.272 V19.6.0 sections 5.2.1.1.3 and 5.2.2.1.3.
    case validate_subscriptions(find_avp_entries(1400, 10415, Avps), ula) of
        ok -> validate_success_flags(Avps, 1406);
        Error -> Error
    end;
validate_command_conditions(
    #diameter_packet{header = #diameter_header{cmd_code = 319}, avps = Avps},
    request
) ->
    validate_subscriptions(find_avp_entries(1400, 10415, Avps), idr);
validate_command_conditions(
    #diameter_packet{header = #diameter_header{cmd_code = 320}, avps = Avps},
    request
) ->
    %% TS 29.272 V19.6.0 sections 7.2.11 and 7.3.25.
    case named_avps('DSR-Flags', Avps) of
        [Flags] ->
            case avp_integer(Flags) of
                Value when is_integer(Value) ->
                    validate_dsr_flags(Value, Flags, Avps);
                _ ->
                    {error, 5004, Flags}
            end;
        [] ->
            ok
    end;
validate_command_conditions(
    #diameter_packet{
        header = #diameter_header{cmd_code = 321, is_error = false}, avps = Avps
    },
    answer
) ->
    validate_success_flags(Avps, 1442);
validate_command_conditions(
    #diameter_packet{header = #diameter_header{cmd_code = 322}, avps = Avps},
    request
) ->
    %% TS 29.272 V19.6.0 table 5.2.4.1.1/1.
    case
        {
            find_avp_entries(1670, 10415, Avps),
            find_avp_entries(1400, 10415, Avps),
            find_avp_entries(1685, 10415, Avps)
        }
    of
        {_, [_ | _], [Deletion | _]} -> {error, 5008, failed_group(Deletion)};
        {[], [Subscription | _], _} -> {error, 5008, failed_group(Subscription)};
        {[], _, [Deletion | _]} -> {error, 5008, failed_group(Deletion)};
        _ -> ok
    end;
validate_command_conditions(
    #diameter_packet{header = #diameter_header{cmd_code = 318}, avps = Avps},
    request
) ->
    EutranGroups = find_avp_entries(1408, 10415, Avps),
    UtranGroups = find_avp_entries(1409, 10415, Avps),
    case
        {
            any_group_contains(1411, EutranGroups),
            any_group_contains(1411, UtranGroups),
            any_group_contains(1412, EutranGroups),
            any_group_contains(1412, UtranGroups)
        }
    of
        {true, true, _, _} -> {error, 5004, failed_group(hd(UtranGroups))};
        {_, _, true, true} -> {error, 5004, failed_group(hd(UtranGroups))};
        _ -> ok
    end;
validate_command_conditions(_, _) ->
    ok.

validate_dsr_flags(Value, Flags, Avps) ->
    ContextBits = (1 bsl 3) bor (1 bsl 6),
    case Value band ContextBits of
        ContextBits ->
            {error, 5004, Flags};
        _ ->
            case Value band (1 bsl 21) of
                0 ->
                    validate_dsr_withdrawals(Value, Avps);
                _ ->
                    case require_avp('SCEF-ID', Avps) of
                        ok -> validate_dsr_withdrawals(Value, Avps);
                        Error -> Error
                    end
            end
    end.

validate_dsr_withdrawals(Value, Avps) ->
    Rules = [
        {'Trace-Reference', Value band (1 bsl 8) =/= 0},
        {'Context-Identifier', Value band ((1 bsl 3) bor (1 bsl 6)) =/= 0},
        {'TS-Code', Value band (1 bsl 13) =/= 0},
        {'SS-Code', Value band ((1 bsl 12) bor (1 bsl 13)) =/= 0},
        {'External-Identifier', Value band (1 bsl 26) =/= 0},
        {'eDRX-Related-RAT', Value band (1 bsl 30) =/= 0}
    ],
    case validate_presence_rules(Rules, Avps) of
        ok -> validate_dsr_contexts(named_avps('Context-Identifier', Avps));
        Error -> Error
    end.

validate_dsr_contexts([]) ->
    ok;
validate_dsr_contexts([Context | Rest]) ->
    case avp_integer(Context) of
        0 -> {error, 5004, Context};
        _ -> validate_dsr_contexts(Rest)
    end.

validate_success_flags(Avps, FlagCode) ->
    %% TS 29.272 V19.6.0 tables 5.2.1.1.1/2 and 5.2.1.3.1/2.
    case {find_avps(FlagCode, 10415, Avps), find_avps(268, undefined, Avps)} of
        {[], _} ->
            ok;
        {[Flags], []} ->
            case find_avps(297, undefined, Avps) of
                [] -> ok;
                [_] -> {error, 5004, Flags}
            end;
        {[Flags], [Result]} ->
            case avp_integer(Result) of
                2001 -> ok;
                _ -> {error, 5004, Flags}
            end
    end.

validate_subscriptions([], _) ->
    ok;
validate_subscriptions([Group | Rest], Command) ->
    case grouped_children(Group) of
        {grouped, Children} ->
            Profiles = find_avp_entries(1429, 10415, Children),
            case validate_subscription_children(Children, Profiles, Command) of
                ok -> validate_subscriptions(Rest, Command);
                Error -> Error
            end;
        not_grouped ->
            {error, 5004, failed_group(Group)}
    end.

validate_subscription_children(Children, Profiles, ula) ->
    Result =
        case require_avp('Subscriber-Status', Children) of
            ok ->
                case validate_subscription_barring(Children, ula) of
                    ok when Profiles =:= [] -> ok;
                    ok -> require_avp('AMBR', Children);
                    Error0 -> Error0
                end;
            Error1 ->
                Error1
        end,
    case Result of
        ok -> validate_apn_profiles(Profiles, ula);
        Error -> Error
    end;
validate_subscription_children(Children, Profiles, idr) ->
    case validate_subscription_barring(Children, idr) of
        ok -> validate_apn_profiles(Profiles, idr);
        Error -> Error
    end.

validate_subscription_barring(Children, Command) ->
    %% TS 29.272 V19.6.0 sections 5.2.1.1.3 and 5.2.2.1.3.
    Barring =
        named_avps('Operator-Determined-Barring', Children) ++
            named_avps('HPLMN-ODB', Children),
    case {named_value_is('Subscriber-Status', 1, Children), Barring, Command} of
        {true, [], _} -> {error, 5005, missing_avp('Operator-Determined-Barring')};
        {false, [Avp | _], ula} -> {error, 5004, Avp};
        _ -> ok
    end.

validate_apn_profiles([], _) ->
    ok;
validate_apn_profiles([Profile | Rest], Command) ->
    case grouped_children(Profile) of
        {grouped, Children} ->
            Apns = find_avp_entries(1430, 10415, Children),
            case validate_apns(Apns, #{}, #{}) of
                ok ->
                    case validate_default_apn(Children, Apns, Command) of
                        ok -> validate_apn_profiles(Rest, Command);
                        Error -> Error
                    end;
                Error ->
                    Error
            end;
        not_grouped ->
            {error, 5004, failed_group(Profile)}
    end.

validate_default_apn(Children, Apns, Command) ->
    %% TS 29.272 V19.6.0 sections 5.2.1.1.3 and 5.2.2.1.3.
    case named_avps('Context-Identifier', Children) of
        [Default] ->
            Value = avp_integer(Default),
            Matches = lists:filter(
                fun(Apn) ->
                    {grouped, ApnChildren} = grouped_children(Apn),
                    named_value_is('Context-Identifier', Value, ApnChildren)
                end,
                Apns
            ),
            case Matches of
                [Match] ->
                    {grouped, ApnChildren} = grouped_children(Match),
                    case named_avps('Service-Selection', ApnChildren) of
                        [#diameter_avp{data = <<"*">>} = Wildcard] ->
                            {error, 5004, Wildcard};
                        _ ->
                            ok
                    end;
                [] when Command =:= idr -> ok;
                [] ->
                    {error, 5004, Default}
            end;
        [] ->
            {error, 5005, missing_avp('Context-Identifier')}
    end.

validate_apns([], _, _) ->
    ok;
validate_apns([Apn | Rest], SeenContexts, SeenServices) ->
    case grouped_children(Apn) of
        {grouped, Children} ->
            case require_avp('EPS-Subscribed-QoS-Profile', Children) of
                ok ->
                    case require_avp('AMBR', Children) of
                        ok ->
                            case validate_apn_context(Children, SeenContexts) of
                                {ok, UpdatedContexts} ->
                                    case validate_apn_service(Children, SeenServices) of
                                        {ok, UpdatedServices} ->
                                            case validate_apn_dependencies(Children) of
                                                ok ->
                                                    validate_apns(
                                                        Rest, UpdatedContexts, UpdatedServices
                                                    );
                                                Error ->
                                                    Error
                                            end;
                                        Error ->
                                            Error
                                    end;
                                Error ->
                                    Error
                            end;
                        Error ->
                            Error
                    end;
                Error ->
                    Error
            end;
        not_grouped ->
            {error, 5004, failed_group(Apn)}
    end.

validate_apn_context(Children, Seen) ->
    %% TS 29.272 V19.6.0 section 7.3.35.
    case named_avps('Context-Identifier', Children) of
        [Context] ->
            case avp_integer(Context) of
                0 ->
                    {error, 5004, Context};
                Value ->
                    case maps:is_key(Value, Seen) of
                        true -> {error, 5004, Context};
                        false -> {ok, Seen#{Value => true}}
                    end
            end;
        [] ->
            {error, 5005, missing_avp('Context-Identifier')}
    end.

validate_apn_service(Children, Seen) ->
    %% TS 29.272 V19.6.0 sections 7.3.35-36 and TS 23.003 section 9.1.
    case named_avps('Service-Selection', Children) of
        [#diameter_avp{data = Data} = Avp] when is_binary(Data) ->
            Key = necto_diameter_identity:key(Data),
            case maps:is_key(Key, Seen) of
                true -> {error, 5004, Avp};
                false -> {ok, Seen#{Key => true}}
            end;
        [Avp] ->
            {error, 5004, Avp};
        [] ->
            {error, 5005, missing_avp('Service-Selection')}
    end.

validate_apn_dependencies(Children) ->
    %% TS 29.272 V19.6.0 section 7.3.35.
    Indicator = named_value_is('Non-IP-PDN-Type-Indicator', 1, Children),
    ScefDelivery = named_value_is('Non-IP-Data-Delivery-Mechanism', 1, Children),
    Rules = [
        {'PDN-GW-Allocation-Type', named_avps('MIP6-Agent-Info', Children) =/= []},
        {'Non-IP-Data-Delivery-Mechanism', Indicator},
        {'SCEF-ID', Indicator andalso ScefDelivery},
        {'SCEF-Realm', Indicator andalso ScefDelivery}
    ],
    case validate_presence_rules(Rules, Children) of
        ok ->
            case validate_specific_apn(Children) of
                ok -> validate_ip_address_families(named_avps('Served-Party-IP-Address', Children));
                Error -> Error
            end;
        Error ->
            Error
    end.

validate_specific_apn(Children) ->
    %% TS 29.272 V19.6.0 sections 7.3.36 and 7.3.82.
    case {named_avps('Service-Selection', Children), find_avp_entries(1472, 10415, Children)} of
        {[#diameter_avp{data = <<"*">>}], _} -> ok;
        {_, [Specific | _]} -> {error, 5008, failed_group(Specific)};
        {_, []} -> ok
    end.

validate_presence_rules([], _) ->
    ok;
validate_presence_rules([{Name, Allowed} | Rest], Children) ->
    case {Allowed, named_avps(Name, Children)} of
        {false, [Avp | _]} -> {error, 5004, Avp};
        _ -> validate_presence_rules(Rest, Children)
    end.

named_value_is(Name, Value, Children) ->
    case named_avps(Name, Children) of
        [Avp] -> avp_integer(Avp) =:= Value;
        _ -> false
    end.

named_avps(Name, Children) ->
    {Code, _, VendorId} = dictionary_avp_header(Name),
    find_avps(Code, VendorId, Children).

require_avp(Name, Children) ->
    {Code, _, VendorId} = dictionary_avp_header(Name),
    case find_avps(Code, VendorId, Children) of
        [] -> {error, 5005, missing_avp(Name)};
        [_ | _] -> ok
    end.

missing_avp(Name) ->
    {Code, Flags, VendorId} = dictionary_avp_header(Name),
    {Name, Type} = dictionary_avp_name(Code, VendorId),
    Data =
        case Type of
            'Grouped' ->
                Members = [
                    missing_avp(Child)
                 || {Child, 1} <- dictionary_avp_arity(Name)
                ],
                Header = #diameter_header{
                    version = 1,
                    cmd_code = 1,
                    application_id = 1,
                    hop_by_hop_id = 0,
                    end_to_end_id = 0,
                    is_request = true,
                    is_proxiable = true
                },
                #diameter_packet{bin = <<_:20/binary, Encoded/binary>>} =
                    diameter_codec:encode(diameter_gen_relay, [Header | Members]),
                Encoded;
            'Enumerated' ->
                <<0:32>>;
            'Unsigned32' ->
                <<0:32>>;
            'DiameterIdentity' ->
                <<>>;
            'UTF8String' ->
                <<>>
        end,
    #diameter_avp{
        code = Code,
        vendor_id = VendorId,
        is_mandatory = Flags band 64 =/= 0,
        data = Data
    }.

any_group_contains(Code, Groups) ->
    lists:any(fun(Group) -> group_contains(Code, Group) end, Groups).

failed_group(Group) ->
    (avp_header(Group))#diameter_avp{value = undefined}.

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
    case validate_error_origins(Header, Avps) of
        ok ->
            case validate_error_base_fields(Header, Avps) of
                ok -> validate_answer_results(Header, Avps);
                {error, Code, Avp} -> validation_error(Code, Avp)
            end;
        {error, Code, Avp} ->
            validation_error(Code, Avp)
    end.

validate_error_origins(#diameter_header{is_error = true}, Avps) ->
    %% RFC 6733 section 7.2 defines the generic answer's required and singleton AVPs.
    case validate_error_singletons([263, 264, 296, 268, 278, 281, 294, 279, 297], Avps) of
        ok ->
            case require_avp('Origin-Host', Avps) of
                ok -> require_avp('Origin-Realm', Avps);
                Error -> Error
            end;
        Error ->
            Error
    end;
validate_error_origins(_, _) ->
    ok.

validate_error_singletons([], _) ->
    ok;
validate_error_singletons([Code | Rest], Avps) ->
    case find_avps(Code, undefined, Avps) of
        [_, Duplicate | _] -> {error, 5009, Duplicate};
        _ -> validate_error_singletons(Rest, Avps)
    end.

validate_error_base_fields(#diameter_header{is_error = true} = Header, Avps) ->
    %% Decode only the RFC 6733 envelope; S6a extensions remain outside this projection.
    Codes = [263, 264, 296, 268, 278, 281, 294, 279, 297],
    BaseAvps = [
        Avp#diameter_avp{value = undefined}
     || Entry <- Avps,
        Avp <- [avp_header(Entry)],
        Avp#diameter_avp.vendor_id =:= undefined,
        lists:member(Avp#diameter_avp.code, Codes)
    ],
    try
        #diameter_packet{bin = Wire} = diameter_codec:encode(
            diameter_gen_relay, [Header | BaseAvps]
        ),
        #diameter_packet{errors = Errors} = diameter_codec:decode(diameter_gen_base_rfc6733, Wire),
        case first_decode_error(Errors) of
            none ->
                case validate_error_proxy_info(Header, Avps) of
                    ok -> validate_error_extensions(Header, Avps, Codes);
                    Error -> Error
                end;
            {Code, Avp} ->
                {error, Code, Avp}
        end
    catch
        error:badarg -> {error, 5004, undefined}
    end;
validate_error_base_fields(_, _) ->
    ok.

validate_error_extensions(_, [], _) ->
    ok;
validate_error_extensions(Header, [Entry | Rest], BaseCodes) ->
    Avp = avp_header(Entry),
    #diameter_avp{code = Code, vendor_id = Vendor} = Avp,
    IsBase = Vendor =:= undefined andalso lists:member(Code, [284 | BaseCodes]),
    case {IsBase, dictionary_avp_name(Code, Vendor)} of
        {false, {_, _}} ->
            case validate_application_extension(Header, Avp) of
                ok -> validate_error_extensions(Header, Rest, BaseCodes);
                Error -> Error
            end;
        _ ->
            validate_error_extensions(Header, Rest, BaseCodes)
    end.

validate_error_proxy_info(Header, Avps) ->
    validate_error_proxy_groups(Header, find_avps(284, undefined, Avps)).

validate_error_proxy_groups(_, []) ->
    ok;
validate_error_proxy_groups(Header, [Proxy | Rest]) ->
    case proxy_children(Header, Proxy) of
        {ok, Children} ->
            Base = [Avp || Avp <- Children, proxy_base_child(Avp)],
            Extensions = [Avp || Avp <- Children, not proxy_base_child(Avp)],
            Groups = [Base | [[Extension | Base] || Extension <- Extensions]],
            case validate_proxy_projections(Header, Proxy, Groups) of
                ok -> validate_error_proxy_groups(Header, Rest);
                Error -> Error
            end;
        Error ->
            Error
    end.

proxy_children(Header, Proxy) ->
    #diameter_packet{bin = Encoded} = diameter_codec:encode(
        diameter_gen_relay, [Header, Proxy#diameter_avp{value = undefined}]
    ),
    #diameter_packet{avps = [#diameter_avp{data = Data}]} = diameter_codec:decode(
        diameter_gen_relay, Encoded
    ),
    #diameter_packet{bin = <<Version:8, _:24, Rest:16/binary>>} = diameter_codec:encode(
        diameter_gen_relay, [Header]
    ),
    Length = 20 + byte_size(Data),
    #diameter_packet{avps = Children, errors = Errors} = diameter_codec:decode(
        diameter_gen_relay, <<Version:8, Length:24, Rest/binary, Data/binary>>
    ),
    case first_decode_error(Errors) of
        none -> {ok, Children};
        {Code, Avp} -> {error, Code, Avp}
    end.

proxy_base_child(#diameter_avp{code = Code, vendor_id = undefined}) ->
    Code =:= 280 orelse Code =:= 33;
proxy_base_child(_) ->
    false.

validate_proxy_projections(_, _, []) ->
    ok;
validate_proxy_projections(Header, Proxy, [Children | Rest]) ->
    %% Each projection retains the required members and one extension, so OTP
    %% cannot hide a later error after the first unsupported grouped member.
    Projection = Proxy#diameter_avp{data = Children, value = undefined},
    #diameter_packet{bin = Wire} = diameter_codec:encode(
        diameter_gen_relay, [Header#diameter_header{is_error = false}, Projection]
    ),
    #diameter_packet{avps = Avps, errors = Errors} = diameter_codec:decode(opendsc_s6a_r19, Wire),
    ProxyErrors = [
        Error
     || {_, #diameter_avp{code = 284, vendor_id = undefined}} = Error <- Errors
    ],
    case validate_proxy_errors(Header, ProxyErrors) of
        ok ->
            case validate_decoded_proxy(Avps) of
                ok -> validate_proxy_projections(Header, Proxy, Rest);
                Error -> Error
            end;
        Error ->
            Error
    end.

validate_decoded_proxy(Avps) ->
    case find_avp_entries(284, undefined, Avps) of
        [Entry] ->
            case invalid_integer_avp([Entry]) of
                none -> validate_group_conditions([Entry]);
                Invalid -> {error, 5004, Invalid}
            end;
        _ ->
            {error, 5004, undefined}
    end.

validate_proxy_errors(_, []) ->
    ok;
validate_proxy_errors(Header, [
    {5001, #diameter_avp{
        data = [#diameter_avp{type = 'Grouped', data = Data, value = Value} = Avp]
    }}
    | Rest
]) when is_binary(Data), Value =/= undefined ->
    case validate_application_extension(Header, Avp) of
        ok -> validate_proxy_errors(Header, Rest);
        Error -> Error
    end;
validate_proxy_errors(Header, [
    {5001, #diameter_avp{data = [#diameter_avp{name = Name, type = Type} = Avp]}} | Rest
]) when Name =/= undefined, Type =/= undefined, Type =/= 'Grouped' ->
    case invalid_integer_avp([Avp]) of
        none -> validate_proxy_errors(Header, Rest);
        Invalid -> {error, 5004, Invalid}
    end;
validate_proxy_errors(_, [Error | _]) ->
    {Code, Avp} = decode_error(Error),
    {error, Code, Avp}.

validate_application_extension(Header, Avp) ->
    case decode_application_extension(Header, Avp) of
        {ok, Entry} ->
            case invalid_integer_avp([Entry]) of
                none -> validate_group_conditions([Entry]);
                Invalid -> {error, 5004, Invalid}
            end;
        Error ->
            Error
    end.

decode_application_extension(Header, #diameter_avp{code = Code, vendor_id = Vendor} = Avp) ->
    Projection = Avp#diameter_avp{is_mandatory = false, value = undefined},
    #diameter_packet{bin = Wire} = diameter_codec:encode(
        diameter_gen_relay, [Header#diameter_header{is_error = false}, Projection]
    ),
    #diameter_packet{avps = Avps, errors = Errors} = diameter_codec:decode(opendsc_s6a_r19, Wire),
    GroupErrors = [
        Error
     || {_, #diameter_avp{code = ErrorCode, vendor_id = ErrorVendor}} = Error <- Errors,
        ErrorCode =:= Code,
        ErrorVendor =:= Vendor
    ],
    case first_decode_error(GroupErrors) of
        none ->
            case find_avp_entries(Code, Vendor, Avps) of
                [Entry] -> {ok, Entry};
                _ -> {error, 5004, Avp}
            end;
        {ErrorCode, ErrorAvp} ->
            {error, ErrorCode, ErrorAvp}
    end.

validate_answer_results(Header, Avps) ->
    ResultCodes = find_avps(268, undefined, Avps),
    ExperimentalResults = find_avps(297, undefined, Avps),
    case {ResultCodes, ExperimentalResults} of
        {[_First, Duplicate | _], _} ->
            validation_error(5009, Duplicate);
        {_, [_First, Duplicate | _]} ->
            validation_error(5009, Duplicate);
        {[], []} ->
            validation_error(5005, #diameter_avp{code = 268, data = <<0:32>>});
        {[], [_]} when Header#diameter_header.is_error =:= true ->
            validation_error(5005, #diameter_avp{code = 268, data = <<0:32>>});
        {[_], [_]} when Header#diameter_header.is_error =/= true ->
            validation_error(5004, undefined);
        {[_], _} ->
            %% RFC 6733 section 7.2 permits Experimental-Result alongside Result-Code.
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
    [avp_header(Entry) || Entry <- find_avp_entries(Code, VendorId, Avps)].

find_avp_entries(Code, VendorId, Avps) ->
    [
        Entry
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

integer_data_valid(#diameter_avp{code = 1437, vendor_id = 10415, type = 'Unsigned32'} = Avp) ->
    %% TS 29.272 V19.6.0 section 7.3.79 and TS 23.003 section 4.7.
    integer_data_valid(Avp, {4, 0, 16#FFFFFFFF}) andalso
        case avp_integer(Avp) of
            Value when is_integer(Value) -> Value band 16#1F =:= 0;
            _ -> false
        end;
integer_data_valid(#diameter_avp{code = Code, vendor_id = 10415, type = 'Unsigned32'} = Avp) when
    Code =:= 3115;
    Code =:= 3119;
    Code =:= 3136;
    Code =:= 3139;
    Code =:= 3140;
    Code =:= 3168;
    Code =:= 3182
->
    %% TS 29.336 V19.1.0 sections 8.4.16, 8.4.19-20, 8.4.27, 8.4.31, 8.4.64 and 8.4.78.
    integer_data_valid(Avp, {4, 0, 1});
integer_data_valid(#diameter_avp{code = Code, vendor_id = 10415, type = 'Unsigned32'} = Avp) when
    Code =:= 3137; Code =:= 3183
->
    %% TS 29.336 V19.1.0 sections 8.4.17 and 8.4.79.
    integer_data_valid(Avp, {4, 0, 4});
integer_data_valid(#diameter_avp{code = 3153, vendor_id = 10415, type = 'Unsigned32'} = Avp) ->
    %% TS 29.336 V19.1.0 section 8.4.48.
    integer_data_valid(Avp, {4, 0, 2});
integer_data_valid(#diameter_avp{code = 3162, vendor_id = 10415, type = 'Unsigned32'} = Avp) ->
    %% TS 29.336 V19.1.0 section 8.4.58.
    integer_data_valid(Avp, {4, 0, 5});
integer_data_valid(#diameter_avp{code = 3185, vendor_id = 10415, type = 'Unsigned32'} = Avp) ->
    %% TS 29.336 V19.1.0 section 8.4.81.
    integer_data_valid(Avp, {4, 0, 16#FFFFFFFF}) andalso
        case avp_integer(Avp) of
            Value when is_integer(Value) -> Value band 1 =:= 0 orelse Value band 6 =:= 0;
            _ -> false
        end;
integer_data_valid(
    #diameter_avp{
        code = 1724, vendor_id = 10415, type = 'Unsigned32'
    } = Avp
) ->
    %% TS 29.272 V19.6.0 section 7.3.249 and TS 32.422 V19.7.0 section 5.10.35.
    integer_data_valid(Avp, {4, 0, 16#FFFFFFFF}) andalso
        is_integer(avp_integer(Avp), 1, 60);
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

dictionary_avp_header(Name) ->
    [Header] = [Dictionary:avp_header(Name) || Dictionary <- [opendsc_s6a_r19]],
    Header.

dictionary_avp_arity(Name) ->
    [Arity] = [Dictionary:avp_arity(Name) || Dictionary <- [opendsc_s6a_r19]],
    Arity.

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

validation_error(Code, #diameter_avp{data = Data} = Avp) when is_binary(Data) ->
    {error, #{result_code => Code, failed_avp => Avp#diameter_avp{value = undefined}}};
validation_error(Code, #diameter_avp{} = Avp) ->
    {error, #{result_code => Code, failed_avp => Avp}};
validation_error(Code, _) ->
    {error, #{result_code => Code}}.

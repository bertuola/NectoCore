-module(opendsc_s6a_validation_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

-define(DICTIONARY, opendsc_s6a_r19).

s6a_command_request_answer_matrix_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        lists:foreach(
            fun({Request, Answer}) ->
                assert_dictionary_valid(Request),
                assert_missing_required(Request),
                assert_dictionary_valid(Answer),
                assert_missing_required(Answer)
            end,
            command_pairs()
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

integer_range_validation_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Packet = decode('ULR', command_wire('ULR')),
        Avps = [
            case Avp of
                #diameter_avp{code = 1032, vendor_id = 10415} ->
                    Avp#diameter_avp{value = 16#100000000};
                _ ->
                    Avp
            end
         || Avp <- Packet#diameter_packet.avps
        ],
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 1032}}},
            opendsc_s6a_validation:validate(
                Packet#diameter_packet{avps = Avps, bin = undefined},
                request
            )
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

enumerated_value_domain_validation_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Packet = decode('ULR', command_wire('ULR')),
        Avps = [
            case Avp of
                #diameter_avp{code = 277, vendor_id = undefined} ->
                    Avp#diameter_avp{data = <<2:32>>, value = 2};
                _ ->
                    Avp
            end
         || Avp <- Packet#diameter_packet.avps
        ],
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 277}}},
            opendsc_s6a_validation:validate(
                Packet#diameter_packet{avps = Avps, bin = undefined},
                request
            )
        ),
        {Code, Flags, VendorId} = ?DICTIONARY:avp_header('Cancellation-Type'),
        InvalidEnum = #diameter_avp{
            code = Code,
            vendor_id = VendorId,
            is_mandatory = Flags band 64 =/= 0,
            data = <<16#FFFFFFFF:32>>,
            value = 16#FFFFFFFF,
            type = 'Enumerated'
        },
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = Code}}},
            opendsc_s6a_validation:validate(
                Packet#diameter_packet{
                    avps = [InvalidEnum | Packet#diameter_packet.avps], bin = undefined
                },
                request
            )
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

nested_integer_range_validation_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Packet = decode('ULR', command_wire('ULR')),
        Group = [
            #diameter_avp{
                code = 1400,
                vendor_id = 10415,
                type = 'Grouped'
            },
            #diameter_avp{
                code = 1611,
                vendor_id = 10415,
                type = 'Unsigned32',
                data = <<0:32>>,
                value = 16#100000000
            }
        ],
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 1611}}},
            opendsc_s6a_validation:validate(
                Packet#diameter_packet{
                    avps = [Group | Packet#diameter_packet.avps], bin = undefined
                },
                request
            )
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

air_grouped_exclusivity_validation_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Packet = decode('AIR', command_wire('AIR')),
        RequestedEutran = grouped_avp(
            1408,
            [grouped_child(1411, 'OctetString', <<0:240>>)]
        ),
        RequestedUtran = grouped_avp(
            1409,
            [grouped_child(1411, 'OctetString', <<0:240>>)]
        ),
        RequestedUtranNoResync = grouped_avp(
            1409,
            [grouped_child(1410, 'Unsigned32', <<1:32>>)]
        ),
        ?assertEqual(
            ok,
            validate_air(Packet, [RequestedEutran, RequestedUtranNoResync])
        ),
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 1409}}},
            validate_air(Packet, [RequestedEutran, RequestedUtran])
        ),
        ImmediateEutran = grouped_avp(
            1408,
            [grouped_child(1412, 'Unsigned32', <<0:32>>)]
        ),
        ImmediateUtran = grouped_avp(
            1409,
            [grouped_child(1412, 'Unsigned32', <<0:32>>)]
        ),
        ?assertMatch(
            {error, #{result_code := 5004, failed_avp := #diameter_avp{code = 1409}}},
            validate_air(Packet, [ImmediateEutran, ImmediateUtran])
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

answer_requires_result_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Packet = decode('ULA', command_wire('ULA', undefined, false)),
        ?assertMatch(
            {error, #{result_code := 5005}},
            opendsc_s6a_validation:validate(Packet, answer)
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

ula_nested_qos_enum_domains_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        lists:foreach(
            fun({Qci, Capability, Vulnerability}) ->
                Packet = qos_ula_packet(Qci, Capability, Vulnerability),
                ?assertEqual([], Packet#diameter_packet.errors),
                ?assertEqual(ok, opendsc_s6a_validation:validate(Packet, answer))
            end,
            [{9, 1, 0}, {85, 0, 1}, {128, 1, 1}, {254, 0, 0}]
        ),
        lists:foreach(
            fun({Qci, Capability, Vulnerability}) ->
                ?assertMatch(
                    {error, #{result_code := 5004}},
                    opendsc_s6a_validation:validate(
                        qos_ula_packet(Qci, Capability, Vulnerability), answer
                    )
                )
            end,
            [{0, 1, 0}, {68, 1, 0}, {127, 1, 0}, {255, 1, 0}, {9, 2, 0}, {9, 1, 2}]
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

protocol_error_answer_validation_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Header = #diameter_header{
            version = 1,
            cmd_code = 316,
            application_id = 16777251,
            hop_by_hop_id = 1,
            end_to_end_id = 1,
            is_request = false,
            is_proxiable = true,
            is_error = true
        },
        Avps = [
            #diameter_avp{code = 263, data = <<"f12-error;1">>},
            #diameter_avp{code = 264, data = <<"hss.example.net">>},
            #diameter_avp{code = 268, data = <<3004:32>>},
            #diameter_avp{code = 296, data = <<"home.example.net">>}
        ],
        #diameter_packet{bin = Wire} = diameter_codec:encode(
            diameter_gen_base_rfc6733, [Header | Avps]
        ),
        Packet = diameter_codec:decode(diameter_gen_base_rfc6733, Wire),
        ?assertEqual(ok, opendsc_s6a_validation:validate(Packet, answer))
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

command_pairs() ->
    [
        {'ULR', 'ULA'},
        {'CLR', 'CLA'},
        {'AIR', 'AIA'},
        {'IDR', 'IDA'},
        {'DSR', 'DSA'},
        {'PUR', 'PUA'},
        {'RSR', 'RSA'},
        {'NOR', 'NOA'}
    ].

assert_dictionary_valid(Command) ->
    Packet = decode(Command, command_wire(Command)),
    #diameter_packet{errors = Errors} = Packet,
    ?assertEqual(ok, opendsc_s6a_validation:validate(Packet, direction(Command))),
    ?assertEqual({Command, []}, {Command, Errors}).

assert_missing_required(Command) ->
    Missing = first_required_avp(Command),
    Wire = command_wire(Command, Missing),
    Packet = decode(Command, Wire),
    #diameter_packet{errors = Errors} = Packet,
    ?assert(
        lists:any(fun error_is_missing_avp/1, Errors),
        {Command, Missing, Errors}
    ),
    ?assertMatch(
        {error, #{result_code := 5005}},
        opendsc_s6a_validation:validate(Packet, direction(Command))
    ).

command_wire(Command) ->
    command_wire(Command, undefined).

command_wire(Command, Missing) ->
    command_wire(Command, Missing, true).

command_wire(Command, Missing, IncludeAnswerResult) ->
    {Code, Flags, ApplicationId} = ?DICTIONARY:msg_header(Command),
    Header = #diameter_header{
        version = 1,
        cmd_code = Code,
        application_id = ApplicationId,
        hop_by_hop_id = 1,
        end_to_end_id = 1,
        is_request = Flags band 128 =/= 0,
        is_proxiable = Flags band 64 =/= 0
    },
    Required = [
        Name
     || {Name, 1} <- ?DICTIONARY:avp_arity(Command),
        Name =/= Missing
    ],
    Avps =
        [make_avp(Name) || Name <- Required] ++
            answer_result(Command, IncludeAnswerResult),
    #diameter_packet{bin = Wire} = diameter_codec:encode(?DICTIONARY, [Header | Avps]),
    Wire.

make_avp(Name) ->
    {Code, Flags, VendorId} = ?DICTIONARY:avp_header(Name),
    {Name, Type} = ?DICTIONARY:avp_name(Code, VendorId),
    #diameter_avp{
        code = Code,
        vendor_id = VendorId,
        data = avp_data(Name, Type),
        is_mandatory = Flags band 64 =/= 0
    }.

avp_data('Session-Id', _) ->
    <<"f12-matrix;1">>;
avp_data('Origin-Host', _) ->
    <<"origin.example.net">>;
avp_data('Origin-Realm', _) ->
    <<"origin.example.net">>;
avp_data('Destination-Host', _) ->
    <<"destination.example.net">>;
avp_data('Destination-Realm', _) ->
    <<"destination.example.net">>;
avp_data('User-Name', _) ->
    <<"synthetic-user">>;
avp_data('RAT-Type', _) ->
    <<1004:32>>;
avp_data('Visited-PLMN-Id', _) ->
    <<16#21, 16#F3, 16#54>>;
avp_data(Name, 'Grouped') ->
    group_data(Name);
avp_data(Name, 'Enumerated') ->
    enum_data(Name);
avp_data(_Name, 'Unsigned32') ->
    <<0:32>>;
avp_data(_Name, 'Integer32') ->
    <<0:32>>;
avp_data(_Name, 'Unsigned64') ->
    <<0:64>>;
avp_data(_Name, 'Integer64') ->
    <<0:64>>;
avp_data(_Name, 'Address') ->
    <<0, 1, 0, 0, 0, 0>>;
avp_data(_Name, 'Time') ->
    <<0:32>>;
avp_data(_Name, _) ->
    <<>>.

group_data(Name) ->
    Members = [
        make_avp(Avp)
     || {Avp, 1} <- ?DICTIONARY:avp_arity(Name)
    ],
    group_avps_data(Members).

group_avps_data(Members) ->
    Header = #diameter_header{
        version = 1,
        cmd_code = 316,
        application_id = 16777251,
        hop_by_hop_id = 1,
        end_to_end_id = 1,
        is_request = true,
        is_proxiable = true
    },
    #diameter_packet{bin = Wire} = diameter_codec:encode(?DICTIONARY, [Header | Members]),
    <<_:20/binary, Data/binary>> = Wire,
    Data.

qos_ula_packet(Qci, Capability, Vulnerability) ->
    Retention = wire_group('Allocation-Retention-Priority', [
        make_avp('Priority-Level'),
        wire_avp('Pre-emption-Capability', <<Capability:32>>),
        wire_avp('Pre-emption-Vulnerability', <<Vulnerability:32>>)
    ]),
    Qos = wire_group('EPS-Subscribed-QoS-Profile', [
        Retention, wire_avp('QoS-Class-Identifier', <<Qci:32>>)
    ]),
    Apn = wire_group('APN-Configuration', [
        make_avp('Context-Identifier'),
        make_avp('PDN-Type'),
        make_avp('Service-Selection'),
        Qos
    ]),
    Profile = wire_group('APN-Configuration-Profile', [
        make_avp('All-APN-Configurations-Included-Indicator'),
        make_avp('Context-Identifier'),
        Apn
    ]),
    Subscription = wire_group('Subscription-Data', [Profile]),
    Header = #diameter_header{
        version = 1,
        cmd_code = 316,
        application_id = 16777251,
        hop_by_hop_id = 1,
        end_to_end_id = 1,
        is_request = false,
        is_proxiable = true
    },
    Mandatory = [make_avp(Name) || {Name, 1} <- ?DICTIONARY:avp_arity('ULA')],
    #diameter_packet{bin = Wire} = diameter_codec:encode(
        ?DICTIONARY,
        [Header | Mandatory ++ [wire_avp('Result-Code', <<2001:32>>), Subscription]]
    ),
    decode('ULA', Wire).

wire_group(Name, Members) ->
    wire_avp(Name, group_avps_data(Members)).

wire_avp(Name, Data) ->
    {Code, Flags, VendorId} = ?DICTIONARY:avp_header(Name),
    #diameter_avp{
        code = Code,
        vendor_id = VendorId,
        is_mandatory = Flags band 64 =/= 0,
        data = Data
    }.

enum_data('Auth-Session-State') ->
    <<0:32>>;
enum_data(Name) ->
    enum_data(Name, 0).

enum_data(Name, Value) when Value =< 10000 ->
    try ?DICTIONARY:enumerated_avp(encode, Name, Value) of
        Data -> Data
    catch
        error:badarg -> enum_data(Name, Value + 1)
    end;
enum_data(Name, _Value) ->
    erlang:error({missing_test_enum, Name}).

answer_result(Command, Include) ->
    case ?DICTIONARY:msg_header(Command) of
        {_Code, Flags, _ApplicationId} when Flags band 128 =:= 0, Include ->
            [(make_avp('Result-Code'))#diameter_avp{data = <<5003:32>>}];
        _ ->
            []
    end.

direction(Command) ->
    {_Code, Flags, _ApplicationId} = ?DICTIONARY:msg_header(Command),
    case Flags band 128 of
        0 -> answer;
        _ -> request
    end.

validate_air(Packet, ExtraGroups) ->
    opendsc_s6a_validation:validate(
        Packet#diameter_packet{avps = Packet#diameter_packet.avps ++ ExtraGroups, bin = undefined},
        request
    ).

grouped_avp(Code, Children) ->
    #diameter_avp{
        code = Code,
        vendor_id = 10415,
        is_mandatory = true,
        type = 'Grouped',
        data = Children
    }.

grouped_child(Code, Type, Data) ->
    #diameter_avp{
        code = Code,
        vendor_id = 10415,
        is_mandatory = true,
        type = Type,
        data = Data
    }.

first_required_avp(Command) ->
    [{Name, 1} | _] = ?DICTIONARY:avp_arity(Command),
    Name.

decode(Command, Wire) ->
    {Code, _Flags, _ApplicationId} = ?DICTIONARY:msg_header(Command),
    case diameter_codec:decode(?DICTIONARY, Wire) of
        #diameter_packet{header = #diameter_header{cmd_code = Code}} = Packet ->
            Packet;
        Other ->
            ?assert(false, {Command, Other})
    end.

error_is_missing_avp({5005, _}) ->
    true;
error_is_missing_avp(5005) ->
    true;
error_is_missing_avp(_) ->
    false.

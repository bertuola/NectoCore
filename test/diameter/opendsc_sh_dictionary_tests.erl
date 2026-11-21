-module(opendsc_sh_dictionary_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

application_and_commands_test() ->
    lists:foreach(
        fun({Request, Answer, Code}) ->
            ?assertEqual({Code, 16#C0, 16777217}, opendsc_sh_r19:msg_header(Request)),
            ?assertEqual({Code, 16#40, 16777217}, opendsc_sh_r19:msg_header(Answer))
        end,
        [{'UDR', 'UDA', 306}, {'PUR', 'PUA', 307}, {'SNR', 'SNA', 308}, {'PNR', 'PNA', 309}]
    ).

userdata_and_identity_metadata_test() ->
    ?assertEqual(
        {702, 16#40, 10415},
        avp_shape('User-Data')
    ),
    ?assertEqual({701, 16#40, 10415}, avp_shape('MSISDN')),
    ?assertEqual({700, 16#40, 10415}, avp_shape('User-Identity')),
    ?assertEqual({3111, 16#40, 10415}, avp_shape('External-Identifier')),
    ?assertEqual(
        {606, 16#40, 10415},
        avp_shape_cx('User-Data')
    ),
    ?assertEqual({'User-Data', 'OctetString'}, opendsc_sh_r19:avp_name(702, 10415)),
    ?assertEqual({'External-Identifier', 'UTF8String'}, opendsc_sh_r19:avp_name(3111, 10415)),
    ?assertEqual(
        opendsc_cx_r19:avp_header('Public-Identity'), opendsc_sh_r19:avp_header('Public-Identity')
    ).

sh_avp_metadata_test() ->
    %% TS 29.329 V19.1.0 table 6.3.1 and table 6.3/2.
    lists:foreach(
        fun({Name, Code, Type, Flags}) ->
            ?assertEqual({Code, Flags, 10415}, opendsc_sh_r19:avp_header(Name)),
            ?assertEqual({Name, Type}, opendsc_sh_r19:avp_name(Code, 10415))
        end,
        [
            {'Public-Identity', 601, 'UTF8String', 16#C0},
            {'Server-Name', 602, 'UTF8String', 16#C0},
            {'Supported-Features', 628, 'Grouped', 16#80},
            {'Feature-List-ID', 629, 'Unsigned32', 16#80},
            {'Feature-List', 630, 'Unsigned32', 16#80},
            {'Supported-Applications', 631, 'Grouped', 16#80},
            {'Wildcarded-Public-Identity', 634, 'UTF8String', 16#80},
            {'Wildcarded-IMPU', 636, 'UTF8String', 16#80},
            {'Session-Priority', 650, 'Enumerated', 16#80},
            {'User-Identity', 700, 'Grouped', 16#C0},
            {'MSISDN', 701, 'OctetString', 16#C0},
            {'User-Data', 702, 'OctetString', 16#C0},
            {'Data-Reference', 703, 'Enumerated', 16#C0},
            {'Service-Indication', 704, 'OctetString', 16#C0},
            {'Subs-Req-Type', 705, 'Enumerated', 16#C0},
            {'Requested-Domain', 706, 'Enumerated', 16#C0},
            {'Current-Location', 707, 'Enumerated', 16#C0},
            {'Identity-Set', 708, 'Enumerated', 16#80},
            {'Expiry-Time', 709, 'Time', 16#80},
            {'Send-Data-Indication', 710, 'Enumerated', 16#80},
            {'DSAI-Tag', 711, 'OctetString', 16#C0},
            {'One-Time-Notification', 712, 'Enumerated', 16#80},
            {'Requested-Nodes', 713, 'Unsigned32', 16#80},
            {'Serving-Node-Indication', 714, 'Enumerated', 16#80},
            {'Repository-Data-ID', 715, 'Grouped', 16#80},
            {'Sequence-Number', 716, 'Unsigned32', 16#80},
            {'Pre-paging-Supported', 717, 'Enumerated', 16#80},
            {'Local-Time-Zone-Indication', 718, 'Enumerated', 16#80},
            {'UDR-Flags', 719, 'Unsigned32', 16#80},
            {'Call-Reference-Info', 720, 'Grouped', 16#80},
            {'Call-Reference-Number', 721, 'OctetString', 16#80},
            {'AS-Number', 722, 'OctetString', 16#80},
            {'External-Identifier', 3111, 'UTF8String', 16#C0}
        ]
    ).

grouped_and_command_arity_test() ->
    ?assertEqual(1, opendsc_sh_r19:avp_arity('PNR', 'Destination-Host')),
    ?assertEqual(1, opendsc_sh_r19:avp_arity('PNR', 'User-Data')),
    ?assertEqual(1, opendsc_sh_r19:avp_arity('UDR', 'User-Identity')),
    ?assertEqual({1, '*'}, opendsc_sh_r19:avp_arity('UDR', 'Data-Reference')),
    lists:foreach(
        fun(Name) -> ?assertEqual({0, 1}, opendsc_sh_r19:avp_arity('User-Identity', Name)) end,
        ['Public-Identity', 'MSISDN', 'External-Identifier']
    ),
    lists:foreach(
        fun({Group, Members}) ->
            lists:foreach(
                fun(Name) -> ?assertEqual(1, opendsc_sh_r19:avp_arity(Group, Name)) end, Members
            )
        end,
        [
            {'Supported-Features', ['Vendor-Id', 'Feature-List-ID', 'Feature-List']},
            {'Repository-Data-ID', ['Service-Indication', 'Sequence-Number']},
            {'Call-Reference-Info', ['Call-Reference-Number', 'AS-Number']}
        ]
    ),
    assert_arities(
        'Supported-Applications',
        ['Auth-Application-Id', 'Acct-Application-Id', 'Vendor-Specific-Application-Id'],
        {0, '*'}
    ),
    assert_arities('OC-Supported-Features', ['OC-Feature-Vector'], {0, 1}),
    assert_arities('OC-OLR', ['OC-Sequence-Number', 'OC-Report-Type'], 1),
    assert_arities('OC-OLR', ['OC-Reduction-Percentage', 'OC-Validity-Duration'], {0, 1}),
    assert_arities('Load', ['Load-Type', 'Load-Value', 'SourceID'], {0, 1}).

command_grammar_test() ->
    %% TS 29.329 V19.1.0 sections 6.1.1-6.1.8.
    RequestCommon = [
        'Session-Id',
        'Vendor-Specific-Application-Id',
        'Auth-Session-State',
        'Origin-Host',
        'Origin-Realm',
        'Destination-Realm',
        'User-Identity'
    ],
    AnswerCommon = [
        'Session-Id',
        'Vendor-Specific-Application-Id',
        'Auth-Session-State',
        'Origin-Host',
        'Origin-Realm'
    ],
    Cases = [
        {'UDR', RequestCommon, ['Data-Reference'],
            [
                'DRMP',
                'Destination-Host',
                'Wildcarded-Public-Identity',
                'Wildcarded-IMPU',
                'Server-Name',
                'Requested-Domain',
                'Current-Location',
                'Session-Priority',
                'User-Name',
                'Requested-Nodes',
                'Serving-Node-Indication',
                'Pre-paging-Supported',
                'Local-Time-Zone-Indication',
                'UDR-Flags',
                'Call-Reference-Info',
                'OC-Supported-Features'
            ],
            ['Supported-Features', 'Service-Indication', 'Identity-Set', 'DSAI-Tag']},
        {'PUR', RequestCommon ++ ['User-Data'], ['Data-Reference'],
            [
                'DRMP',
                'Destination-Host',
                'Wildcarded-Public-Identity',
                'Wildcarded-IMPU',
                'User-Name',
                'OC-Supported-Features'
            ],
            ['Supported-Features']},
        {'SNR', RequestCommon ++ ['Subs-Req-Type'], ['Data-Reference'],
            [
                'DRMP',
                'Destination-Host',
                'Wildcarded-Public-Identity',
                'Wildcarded-IMPU',
                'Send-Data-Indication',
                'Server-Name',
                'Expiry-Time',
                'One-Time-Notification',
                'User-Name',
                'OC-Supported-Features'
            ],
            ['Supported-Features', 'Service-Indication', 'Identity-Set', 'DSAI-Tag']},
        {'PNR', RequestCommon ++ ['Destination-Host', 'User-Data'], [],
            [
                'DRMP', 'Wildcarded-Public-Identity', 'Wildcarded-IMPU', 'User-Name'
            ],
            ['Supported-Features']},
        {'UDA', AnswerCommon, [],
            [
                'DRMP',
                'Result-Code',
                'Experimental-Result',
                'Wildcarded-Public-Identity',
                'Wildcarded-IMPU',
                'User-Data',
                'OC-Supported-Features',
                'OC-OLR',
                'Failed-AVP'
            ],
            ['Supported-Features', 'Load']},
        {'PUA', AnswerCommon, [],
            [
                'DRMP',
                'Result-Code',
                'Experimental-Result',
                'Wildcarded-Public-Identity',
                'Wildcarded-IMPU',
                'Repository-Data-ID',
                'Data-Reference',
                'OC-Supported-Features',
                'OC-OLR',
                'Failed-AVP'
            ],
            ['Supported-Features', 'Load']},
        {'SNA', AnswerCommon, [],
            [
                'DRMP',
                'Result-Code',
                'Experimental-Result',
                'Wildcarded-Public-Identity',
                'Wildcarded-IMPU',
                'User-Data',
                'Expiry-Time',
                'OC-Supported-Features',
                'OC-OLR',
                'Failed-AVP'
            ],
            ['Supported-Features', 'Load']},
        {'PNA', AnswerCommon, [], ['DRMP', 'Result-Code', 'Experimental-Result', 'Failed-AVP'], [
            'Supported-Features'
        ]}
    ],
    lists:foreach(
        fun({Command, Required, RepeatedRequired, Optional, RepeatedOptional}) ->
            assert_arities(Command, Required, 1),
            assert_arities(Command, RepeatedRequired, {1, '*'}),
            assert_arities(Command, Optional, {0, 1}),
            assert_arities(
                Command, RepeatedOptional ++ ['AVP', 'Proxy-Info', 'Route-Record'], {0, '*'}
            )
        end,
        Cases
    ).

assert_arities(Parent, Names, Expected) ->
    lists:foreach(
        fun(Name) -> ?assertEqual(Expected, opendsc_sh_r19:avp_arity(Parent, Name)) end, Names
    ).

release_19_data_reference_values_test() ->
    lists:foreach(
        fun(Value) ->
            Wire = opendsc_sh_r19:avp(encode, Value, 'Data-Reference', #{}),
            ?assertEqual(Value, opendsc_sh_r19:avp(decode, Wire, 'Data-Reference', #{}))
        end,
        [34, 35, 36]
    ).

ietf_extension_metadata_and_grammar_test() ->
    lists:foreach(
        fun({Name, Code, Type}) ->
            ?assertEqual({Code, 0, undefined}, opendsc_sh_r19:avp_header(Name)),
            ?assertEqual({Name, Type}, opendsc_sh_r19:avp_name(Code, undefined))
        end,
        [
            {'DRMP', 301, 'Enumerated'},
            {'OC-Supported-Features', 621, 'Grouped'},
            {'OC-Feature-Vector', 622, 'Unsigned64'},
            {'OC-OLR', 623, 'Grouped'},
            {'OC-Sequence-Number', 624, 'Unsigned64'},
            {'OC-Validity-Duration', 625, 'Unsigned32'},
            {'OC-Report-Type', 626, 'Enumerated'},
            {'OC-Reduction-Percentage', 627, 'Unsigned32'},
            {'Load', 650, 'Grouped'},
            {'Load-Type', 651, 'Enumerated'},
            {'Load-Value', 652, 'Unsigned64'},
            {'SourceID', 649, 'DiameterIdentity'}
        ]
    ),
    lists:foreach(
        fun(Answer) -> ?assertEqual({0, '*'}, opendsc_sh_r19:avp_arity(Answer, 'Load')) end,
        ['UDA', 'PUA', 'SNA']
    ),
    ?assertEqual(0, opendsc_sh_r19:avp_arity('PNA', 'Load')),
    ?assertEqual({650, 16#80, 10415}, opendsc_sh_r19:avp_header('Session-Priority')).

command_pair_roundtrips_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    Peer = #{
        identity => <<"as.example.net">>,
        session_id => <<"synthetic-session">>,
        public_identity => <<"sip:synthetic@example.net">>,
        profile => <<"synthetic-profile">>
    },
    Context = #{
        local_identity => <<"hss.example.net">>,
        local_realm => <<"example.net">>,
        'Session-Id' => maps:get(session_id, Peer)
    },
    try
        lists:foreach(
            fun({RequestName, AnswerName}) ->
                Request = opendsc_sh_peer:request_message(Peer, RequestName, <<"hss.example.net">>),
                assert_roundtrip(RequestName, Request),
                {answer, Answer} =
                    opendsc_sh_backend_fixture:handle_request(RequestName, Request, Context),
                assert_roundtrip(AnswerName, Answer)
            end,
            [{'UDR', 'UDA'}, {'PUR', 'PUA'}, {'SNR', 'SNA'}, {'PNR', 'PNA'}]
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

assert_roundtrip(Name, Message) ->
    #diameter_packet{bin = Wire} = diameter_codec:encode(opendsc_sh_r19, Message),
    #diameter_packet{msg = [Name | _], errors = []} = diameter_codec:decode(
        opendsc_sh_r19,
        #{decode_format => map, string_decode => false, strict_mbit => true, rfc => 6733},
        Wire
    ).

avp_shape(Name) ->
    {Code, Flags, Vendor} = opendsc_sh_r19:avp_header(Name),
    {Code, Flags band 16#40, Vendor}.

avp_shape_cx(Name) ->
    {Code, Flags, Vendor} = opendsc_cx_r19:avp_header(Name),
    {Code, Flags band 16#40, Vendor}.

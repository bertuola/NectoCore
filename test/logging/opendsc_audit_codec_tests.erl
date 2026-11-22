-module(opendsc_audit_codec_tests).
-include_lib("eunit/include/eunit.hrl").

native_packet_and_public_projection_test() ->
    Fields = fields(),
    {ok, Packet, Message} = opendsc_audit_codec:encode(<<"audit.intent">>, Fields, 0),
    ?assertNotEqual(nomatch, binary:match(Packet, <<"SYSLOG_IDENTIFIER=opendsc-audit\n">>)),
    ?assertNotEqual(nomatch, binary:match(Packet, <<"OPENDSC_AUDIT_EVENT_ID=">>)),
    ?assertEqual(nomatch, binary:match(Message, <<"\n">>)),
    {ok, View} = opendsc_audit_codec:decode(record(Message), sender()),
    ?assertEqual(
        #{
            event_id => maps:get(event_id, Fields),
            operation_id => maps:get(operation_id, Fields),
            actor_id => <<"alice">>,
            role => <<"administrator">>,
            operation => <<"addPeer">>,
            configuration_version => 1,
            timestamp => <<"1970-01-01T00:00:00.000000Z">>,
            stage => <<"intent">>,
            result => <<"pending">>,
            target => <<"configuration">>,
            source => <<"local">>,
            sequence => 1
        },
        View
    ).

configuration_context_survives_journal_roundtrip_test() ->
    Fields = (fields())#{target => <<"peer:in">>, source => <<"local">>, sequence => 17},
    {ok, _Packet, Message} = opendsc_audit_codec:encode(<<"audit.intent">>, Fields, 0),
    {ok, View} = opendsc_audit_codec:decode(record(Message), sender()),
    ?assertMatch(
        #{
            actor_id := <<"alice">>,
            role := <<"administrator">>,
            operation := <<"addPeer">>,
            target := <<"peer:in">>,
            source := <<"local">>,
            sequence := 17,
            timestamp := <<"1970-01-01T00:00:00.000000Z">>
        },
        View
    ).

invalid_configuration_context_is_rejected_test() ->
    Fields = (fields())#{target => <<"peer:in">>, source => <<"local">>, sequence => 17},
    Invalid = [
        maps:remove(target, Fields),
        maps:remove(source, Fields),
        maps:remove(sequence, Fields),
        Fields#{target => <<"peer\nin">>},
        Fields#{source => <<"local\n">>},
        Fields#{sequence => 0},
        Fields#{sequence => -1}
    ],
    lists:foreach(
        fun(Record) ->
            ?assertEqual(
                {error, invalid_audit_record},
                opendsc_audit_codec:encode(<<"audit.intent">>, Record, 0)
            )
        end,
        Invalid
    ).

invalid_journal_configuration_context_is_rejected_test() ->
    {ok, _, Message} = opendsc_audit_codec:encode(<<"audit.intent">>, fields(), 0),
    Document = json:decode(Message),
    Details = maps:get(<<"details">>, Document),
    Valid = Details#{
        <<"target">> => <<"peer:in">>, <<"source">> => <<"local">>, <<"sequence">> => 17
    },
    Invalid = [
        Valid#{<<"target">> => <<"peer\nin">>},
        Valid#{<<"source">> => <<"local\n">>},
        Valid#{<<"sequence">> => 0},
        Valid#{<<"sequence">> => -1},
        maps:remove(<<"target">>, Valid),
        maps:remove(<<"source">>, Valid),
        maps:remove(<<"sequence">>, Valid)
    ],
    lists:foreach(
        fun(Fields) ->
            Record = record(json:encode(Document#{<<"details">> => Fields})),
            ?assertEqual(
                {error, invalid_audit_record}, opendsc_audit_codec:decode(Record, sender())
            )
        end,
        Invalid
    ).

unknown_actors_and_audit_stages_test() ->
    lists:foreach(
        fun({Name, Stage, Result}) ->
            Fields = (fields())#{
                actor_id => null,
                actor_role => null,
                operation => unknown_operation,
                result => Result
            },
            {ok, _, Message} = opendsc_audit_codec:encode(Name, Fields, 0),
            {ok, View} = opendsc_audit_codec:decode(record(Message), sender()),
            ?assertEqual(null, maps:get(actor_id, View)),
            ?assertEqual(null, maps:get(role, View)),
            ?assertEqual(<<"unknown_operation">>, maps:get(operation, View)),
            ?assertEqual(Stage, maps:get(stage, View))
        end,
        [
            {<<"audit.outcome">>, <<"outcome">>, denied},
            {<<"audit.reconciled">>, <<"reconciliation">>, uncertain}
        ]
    ).

sender_and_native_ids_must_match_test() ->
    {ok, _, Message} = opendsc_audit_codec:encode(<<"audit.intent">>, fields(), 0),
    Record = record(Message),
    lists:foreach(
        fun({Key, Value}) ->
            ?assertEqual(
                {error, untrusted_sender},
                opendsc_audit_codec:decode(Record#{Key => Value}, sender())
            )
        end,
        [{<<"_UID">>, <<"0">>}, {<<"_PID">>, <<"18">>}, {<<"_SYSTEMD_UNIT">>, <<"other.service">>}]
    ),
    ?assertEqual(
        {error, invalid_audit_record},
        opendsc_audit_codec:decode(Record#{<<"OPENDSC_AUDIT_EVENT_ID">> => <<"forged">>}, sender())
    ),
    ?assertMatch({ok, _}, opendsc_audit_codec:decode(Record, maps:remove(pid, sender()))).

payloads_never_cross_packet_or_history_boundaries_test() ->
    Secret = <<"synthetic-audit-credential-payload">>,
    {ok, Packet, Message} = opendsc_audit_codec:encode(
        <<"audit.intent">>, (fields())#{payload => Secret, token_digest => Secret}, 0
    ),
    ?assertEqual(nomatch, binary:match(Packet, Secret)),
    Document = json:decode(Message),
    Details = maps:get(<<"details">>, Document),
    Extra = Document#{<<"payload">> => Secret, <<"details">> => Details#{<<"token">> => Secret}},
    {ok, View} = opendsc_audit_codec:decode(record(json:encode(Extra)), sender()),
    ?assertEqual(nomatch, binary:match(term_to_binary(View), Secret)).

invalid_required_fields_and_timestamp_test() ->
    ?assertEqual(
        {error, invalid_audit_record},
        opendsc_audit_codec:encode(<<"management.request">>, fields(), 0)
    ),
    ?assertEqual(
        {error, invalid_audit_record},
        opendsc_audit_codec:encode(<<"audit.intent">>, maps:remove(actor_id, fields()), 0)
    ),
    ?assertEqual(
        {error, invalid_audit_record},
        opendsc_audit_codec:encode(<<"audit.intent">>, fields(), -1)
    ),
    {ok, _, Message} = opendsc_audit_codec:encode(<<"audit.intent">>, fields(), 0),
    Document = json:decode(Message),
    Invalid = Document#{<<"ts">> => <<"2026-99-99T25:00:00.000000Z">>},
    ?assertEqual(
        {error, invalid_audit_record},
        opendsc_audit_codec:decode(record(json:encode(Invalid)), sender())
    ).

encoding_rejects_fields_dropped_by_the_shared_allowlist_test() ->
    lists:foreach(
        fun({Key, Value}) ->
            ?assertEqual(
                {error, invalid_audit_record},
                opendsc_audit_codec:encode(<<"audit.intent">>, (fields())#{Key => Value}, 0)
            )
        end,
        [
            {actor_id, <<"alice\n">>},
            {actor_role, root},
            {operation, <<"inventedOperation">>},
            {result, ok},
            {event_id, binary:copy(<<"B">>, 32)},
            {version, 0},
            {source, <<255>>}
        ]
    ).

all_supported_management_operations_roundtrip_test() ->
    lists:foreach(
        fun(Operation) ->
            {ok, _, Message} = opendsc_audit_codec:encode(
                <<"audit.intent">>, (fields())#{operation => Operation}, 0
            ),
            ?assertMatch(
                {ok, #{operation := Operation}},
                opendsc_audit_codec:decode(record(Message), sender())
            )
        end,
        [
            <<"getReadiness">>,
            <<"listPeers">>,
            <<"listConfigurationVersions">>,
            <<"listActiveAlarms">>,
            <<"listManagementUsers">>,
            <<"listKeyMetadata">>,
            <<"replaceConfiguration">>,
            <<"changeUserEnabled">>
        ]
    ).

valid_envelope_cannot_hide_malformed_json_test() ->
    {ok, _, Message} = opendsc_audit_codec:encode(<<"audit.intent">>, fields(), 0),
    Tail = binary:part(Message, 1, byte_size(Message) - 1),
    Invalid =
        [
            <<Message/binary, "{}">>,
            <<"{\"event\":\"audit.outcome\",", Tail/binary>>,
            <<"{\"probe\":{\"duplicate\":1,\"duplicate\":2},", Tail/binary>>
        ] ++
            [
                <<"{\"probe\":", Fragment/binary, ",", Tail/binary>>
             || Fragment <- [<<"1e99999">>, <<"\"\\uD800\"">>, <<"\"\\uDC00\"">>]
            ],
    lists:foreach(
        fun(Bytes) ->
            ?assertEqual(
                {error, invalid_audit_record},
                opendsc_audit_codec:decode(record(Bytes), sender())
            )
        end,
        Invalid
    ).

depth_and_size_apply_even_to_unprojected_fields_test() ->
    {ok, _, Message} = opendsc_audit_codec:encode(<<"audit.intent">>, fields(), 0),
    Document = json:decode(Message),
    AtLimit = lists:foldl(fun(_, Acc) -> [Acc] end, 0, lists:seq(1, 7)),
    ?assertMatch(
        {ok, _},
        opendsc_audit_codec:decode(record(json:encode(Document#{<<"extra">> => AtLimit})), sender())
    ),
    ?assertEqual(
        {error, invalid_audit_record},
        opendsc_audit_codec:decode(
            record(json:encode(Document#{<<"extra">> => [AtLimit]})), sender()
        )
    ),
    ?assertEqual(
        {error, invalid_audit_record},
        opendsc_audit_codec:decode(
            record(json:encode(Document#{<<"extra">> => binary:copy(<<"x">>, 16385)})), sender()
        )
    ),
    ?assertMatch(
        {ok, _},
        opendsc_audit_codec:decode(
            record(json:encode(Document#{<<"extra">> => <<"\"[{{{\\]]]\"">>})), sender()
        )
    ).

invalid_journal_fields_never_reach_public_view_test() ->
    {ok, _, Message} = opendsc_audit_codec:encode(<<"audit.intent">>, fields(), 0),
    Document = json:decode(Message),
    Details = maps:get(<<"details">>, Document),
    lists:foreach(
        fun({Key, Value}) ->
            Changed = Document#{<<"details">> => Details#{Key => Value}},
            ?assertEqual(
                {error, invalid_audit_record},
                opendsc_audit_codec:decode(record(json:encode(Changed)), sender())
            )
        end,
        [
            {<<"actor_id">>, <<"alice\n">>},
            {<<"actor_role">>, <<"root">>},
            {<<"operation">>, <<"inventedOperation">>},
            {<<"result">>, <<"ok">>},
            {<<"version">>, 0},
            {<<"version">>, 1 bsl 1024},
            {<<"event_id">>, binary:copy(<<"B">>, 32)}
        ]
    ),
    ?assertEqual(
        {error, invalid_audit_record},
        opendsc_audit_codec:encode(<<"audit.intent">>, (fields())#{version => 1 bsl 1024}, 0)
    ),
    ?assertMatch(
        {ok, _, _},
        opendsc_audit_codec:encode(
            <<"audit.intent">>, (fields())#{version => null}, 253402300799999999
        )
    ).

journal_json_cursor_and_exact_receipt_test() ->
    {ok, _, Message} = opendsc_audit_codec:encode(<<"audit.intent">>, fields(), 0),
    Record = (record(Message))#{<<"__CURSOR">> => <<"s=synthetic;i=1">>},
    Bytes = iolist_to_binary(json:encode(Record)),
    {ok, View, Cursor} = opendsc_audit_codec:decode_journal(Bytes, sender()),
    ?assertEqual(<<"s=synthetic;i=1">>, Cursor),
    ?assertEqual(
        {ok, View, Cursor},
        opendsc_audit_codec:receipt(Bytes, sender(), Message)
    ),
    ?assertEqual(
        {error, invalid_audit_record},
        opendsc_audit_codec:receipt(Bytes, sender(), <<Message/binary, " ">>)
    ),
    ?assertEqual(
        {error, untrusted_sender},
        opendsc_audit_codec:receipt(Bytes, (sender())#{pid => 18}, Message)
    ),
    ?assertEqual(
        {error, invalid_audit_record},
        opendsc_audit_codec:receipt(Bytes, maps:remove(pid, sender()), Message)
    ).

journal_json_rejects_bad_cursors_and_duplicate_metadata_test() ->
    {ok, _, Message} = opendsc_audit_codec:encode(<<"audit.intent">>, fields(), 0),
    Record = record(Message),
    lists:foreach(
        fun(Cursor) ->
            ?assertEqual(
                {error, invalid_audit_record},
                opendsc_audit_codec:decode_journal(
                    iolist_to_binary(json:encode(Record#{<<"__CURSOR">> => Cursor})), sender()
                )
            )
        end,
        [null, [], <<>>, <<"cursor\n">>, binary:copy(<<"x">>, 4097)]
    ),
    Valid = iolist_to_binary(json:encode(Record#{<<"__CURSOR">> => <<"cursor">>})),
    Tail = binary:part(Valid, 1, byte_size(Valid) - 1),
    ?assertEqual(
        {error, invalid_audit_record},
        opendsc_audit_codec:decode_journal(<<"{\"_UID\":\"1000\",", Tail/binary>>, sender())
    ),
    ?assertEqual(
        {error, invalid_audit_record},
        opendsc_audit_codec:decode_journal(binary:copy(<<" ">>, 32769), sender())
    ),
    ?assertEqual(
        {error, invalid_audit_record},
        opendsc_audit_codec:decode_journal(<<"{\"__CURSOR\":\"\\uD800\"}">>, sender())
    ).

malformed_messages_are_bounded_test_() ->
    {timeout, 30, fun() ->
        rand:seed(exsplus, {151, 16, 29}),
        Messages =
            [
                <<>>,
                <<255>>,
                <<"[]">>,
                <<"null">>,
                <<"{}">>,
                binary:copy(<<" ">>, 16385),
                iolist_to_binary([binary:copy(<<"[">>, 64), <<"0">>, binary:copy(<<"]">>, 64)]),
                <<"{\"event\":1,\"event\":2}">>
            ] ++
                [
                    list_to_binary([rand:uniform(256) - 1 || _ <- lists:seq(1, rand:uniform(64))])
                 || _ <- lists:seq(1, 1000)
                ],
        lists:foreach(
            fun(Message) ->
                ?assertEqual(
                    {error, invalid_audit_record},
                    opendsc_audit_codec:decode(record(Message), sender())
                ),
                ?assertMatch({error, _}, opendsc_audit_codec:decode_journal(Message, sender())),
                ?assertMatch(
                    {error, _}, opendsc_audit_codec:receipt(Message, sender(), <<"expected">>)
                )
            end,
            Messages
        )
    end}.

fields() ->
    #{
        actor_id => <<"alice">>,
        actor_role => administrator,
        operation => <<"addPeer">>,
        operation_id => binary:copy(<<"a">>, 32),
        event_id => binary:copy(<<"b">>, 32),
        version => 1,
        result => pending,
        target => <<"configuration">>,
        source => <<"local">>,
        sequence => 1
    }.

sender() ->
    #{uid => 1000, pid => 17, unit => <<"opendsc.service">>}.

record(Message) ->
    #{
        <<"_UID">> => <<"1000">>,
        <<"_PID">> => <<"17">>,
        <<"_SYSTEMD_UNIT">> => <<"opendsc.service">>,
        <<"OPENDSC_AUDIT_EVENT_ID">> => binary:copy(<<"b">>, 32),
        <<"OPENDSC_AUDIT_OPERATION_ID">> => binary:copy(<<"a">>, 32),
        <<"MESSAGE">> => iolist_to_binary(Message)
    }.

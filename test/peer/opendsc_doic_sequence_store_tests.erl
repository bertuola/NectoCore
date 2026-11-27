-module(opendsc_doic_sequence_store_tests).
-include_lib("eunit/include/eunit.hrl").
-define(WRITER, <<"0000000000000000000000000000000000000000000000000000000000000000">>).

authority_response_validation_test() ->
    Expected = expected(),
    Response = response(),
    ?assertEqual(
        {ok, #{
            generation => 17,
            owner => ?WRITER,
            marks => [
                #{application_id => 1, report_type => peer, sequence => 0},
                #{application_id => 16777251, report_type => peer, sequence => 18446744073709551615}
            ]
        }},
        opendsc_doic_evidence:decode_response(encode(Response), Expected)
    ),
    lists:foreach(
        fun({Field, Value}) ->
            ?assertEqual(
                {error, invalid_response},
                opendsc_doic_evidence:decode_response(encode(Response#{Field => Value}), Expected)
            )
        end,
        [
            {<<"version">>, 2},
            {<<"operation">>, <<"reserve">>},
            {<<"identity">>, <<"different.example.net">>},
            {<<"nonce">>, <<"11111111111111111111111111111111">>},
            {<<"owner">>, <<"writer-2">>},
            {<<"generation">>, <<"01">>},
            {<<"generation">>, <<"18446744073709551616">>},
            {<<"generation">>, 17},
            {<<"marks">>, [mark(1, <<"1">>), mark(1, <<"2">>)]},
            {<<"marks">>, [mark(2, <<"1">>), mark(1, <<"2">>)]},
            {<<"marks">>, [mark(1, <<"-1">>)]},
            {<<"marks">>, [mark(4294967296, <<"0">>)]},
            {<<"marks">>, [(mark(1, <<"1">>))#{<<"unexpected">> => <<"private">>}]},
            {<<"marks">>, [(mark(1, <<"1">>))#{<<"report_type">> => <<"host">>}]},
            {<<"unexpected">>, true}
        ]
    ).

authority_request_encoding_test() ->
    {ok, #{nonce := Nonce, body := Body}} = opendsc_doic_evidence:new_request(
        inspect, <<"dra.example.net">>, #{}
    ),
    ?assertEqual(32, byte_size(Nonce)),
    ?assertMatch(
        #{
            <<"version">> := 1,
            <<"operation">> := <<"inspect">>,
            <<"identity">> := <<"dra.example.net">>,
            <<"nonce">> := Nonce
        },
        json:decode(Body)
    ),
    Params = #{
        expected_generation => 17,
        application_id => 16777251,
        sequence => 18446744073709551615,
        operation_id => <<"abcdef0123456789abcdef0123456789">>
    },
    {ok, #{body := Reserve}} = opendsc_doic_evidence:new_request(
        reserve, <<"dra.example.net">>, Params
    ),
    ?assertMatch(
        #{
            <<"operation">> := <<"reserve">>,
            <<"expected_generation">> := <<"17">>,
            <<"application_id">> := 16777251,
            <<"report_type">> := <<"peer">>,
            <<"sequence">> := <<"18446744073709551615">>,
            <<"operation_id">> := <<"abcdef0123456789abcdef0123456789">>
        },
        json:decode(Reserve)
    ).

authority_request_rejects_invalid_fields_test() ->
    Params = #{
        expected_generation => 0,
        application_id => 1,
        sequence => 0,
        operation_id => <<"abcdef0123456789abcdef0123456789">>
    },
    lists:foreach(
        fun({Operation, Identity, Values}) ->
            ?assertEqual(
                {error, invalid_request},
                opendsc_doic_evidence:new_request(Operation, Identity, Values)
            )
        end,
        [
            {inspect, <<"DRA.example.net">>, #{}},
            {inspect, <<"dra.example.net">>, #{unexpected => true}},
            {unknown, <<"dra.example.net">>, #{}},
            {reserve, <<"dra.example.net">>, Params#{expected_generation => -1}},
            {reserve, <<"dra.example.net">>, Params#{application_id => 4294967296}},
            {reserve, <<"dra.example.net">>, Params#{sequence => 18446744073709551616}},
            {reserve, <<"dra.example.net">>, Params#{operation_id => <<"INVALID">>}},
            {reserve, <<"dra.example.net">>, maps:remove(sequence, Params)}
        ]
    ).

authority_response_rejects_malformed_and_duplicate_keys_test() ->
    ?assertEqual(
        {error, invalid_response},
        opendsc_doic_evidence:decode_response(
            <<"{\"version\":1,\"version\":1}">>, expected()
        )
    ),
    ?assertEqual(
        {error, invalid_response},
        opendsc_doic_evidence:decode_response(<<"{} trailing">>, expected())
    ),
    ?assertEqual(
        {error, invalid_response},
        opendsc_doic_evidence:decode_response(
            <<"{\"version\":1,\"marks\":[{\"application_id\":1,\"application_id\":1}]}">>,
            expected()
        )
    ),
    ?assertEqual(
        {error, invalid_response},
        opendsc_doic_evidence:decode_response(binary:copy(<<" ">>, 65537), expected())
    ).

authority_expected_context_must_be_valid_test() ->
    lists:foreach(
        fun(Context) ->
            ?assertEqual(
                {error, invalid_expected},
                opendsc_doic_evidence:decode_response(encode(response()), Context)
            )
        end,
        [
            maps:remove(owner, expected()),
            (expected())#{identity => <<"DRA.example.net">>},
            (expected())#{nonce => <<"NOT-A-VALID-NONCE">>},
            (expected())#{owner => <<"writer-1">>},
            (expected())#{owner => binary:copy(<<"A">>, 64)},
            (expected())#{operation => <<"unknown">>}
        ]
    ).

ledger_round_trip_requires_exact_live_vector_test() ->
    Ledger = ledger(),
    {ok, Bytes} = opendsc_doic_sequence_store:encode_ledger(Ledger),
    ?assertEqual({ok, Ledger}, opendsc_doic_sequence_store:decode_ledger(Bytes)),
    Evidence = maps:with([generation, owner, marks], Ledger),
    ?assertEqual(
        ok, opendsc_doic_sequence_store:compare_ledger(Ledger, <<"dra.example.net">>, Evidence)
    ),
    ?assertEqual(
        {error, ledger_mismatch},
        opendsc_doic_sequence_store:compare_ledger(
            Ledger, <<"dra.example.net">>, Evidence#{generation => 18}
        )
    ),
    ?assertEqual(
        {error, ledger_mismatch},
        opendsc_doic_sequence_store:compare_ledger(Ledger, <<"other.example.net">>, Evidence)
    ),
    ?assertEqual(
        {error, ledger_mismatch},
        opendsc_doic_sequence_store:compare_ledger(Ledger, <<"dra.example.net">>, Evidence#{
            marks => []
        })
    ).

ledger_invalid_content_is_rejected_test() ->
    Ledger = ledger(),
    lists:foreach(
        fun(Invalid) ->
            ?assertEqual(
                {error, invalid_ledger}, opendsc_doic_sequence_store:encode_ledger(Invalid)
            ),
            ?assertEqual(
                {error, invalid_ledger},
                opendsc_doic_sequence_store:decode_ledger(term_to_binary(Invalid, [deterministic]))
            )
        end,
        [
            Ledger#{format_version => 2},
            Ledger#{identity => <<"DRA.example.net">>},
            Ledger#{generation => -1},
            Ledger#{owner => <<>>},
            Ledger#{owner => <<"writer-1">>},
            Ledger#{owner => binary:copy(<<"A">>, 64)},
            Ledger#{marks => [#{application_id => 1, report_type => peer, sequence => -1}]},
            Ledger#{marks => [#{application_id => 1, report_type => host, sequence => 0}]},
            Ledger#{
                marks => [
                    #{application_id => 1, report_type => peer, sequence => 0},
                    #{application_id => 1, report_type => peer, sequence => 1}
                ]
            },
            Ledger#{extra => <<"private">>}
        ]
    ),
    ?assertEqual({error, invalid_ledger}, opendsc_doic_sequence_store:decode_ledger(<<"bad">>)),
    ?assertEqual(
        {error, invalid_ledger},
        opendsc_doic_sequence_store:decode_ledger(binary:copy(<<0>>, 65537))
    ),
    {ok, Encoded} = opendsc_doic_sequence_store:encode_ledger(Ledger),
    ?assertEqual(
        {error, invalid_ledger},
        opendsc_doic_sequence_store:decode_ledger(<<Encoded/binary, 0>>)
    ),
    ?assertEqual(
        {error, invalid_ledger},
        opendsc_doic_sequence_store:decode_ledger(<<131, 80, 0, 0, 0, 0>>)
    ).

large_authority_vector_is_preserved_in_ledger_test() ->
    Marks = [
        #{application_id => App, report_type => peer, sequence => App}
     || App <- lists:seq(1, 900)
    ],
    WireMarks = [mark(App, integer_to_binary(App)) || App <- lists:seq(1, 900)],
    Wire = encode((response())#{<<"marks">> => WireMarks}),
    ?assert(byte_size(Wire) =< 65536),
    Ledger = (ledger())#{marks => Marks},
    {ok, Bytes} = opendsc_doic_sequence_store:encode_ledger(Ledger),
    ?assertEqual({ok, Ledger}, opendsc_doic_sequence_store:decode_ledger(Bytes)).

sequence_candidates_and_reserved_vector_test() ->
    Ledger = (ledger())#{
        marks => [#{application_id => 1, report_type => peer, sequence => 7}]
    },
    ?assertEqual({ok, 0}, opendsc_doic_sequence_store:next_sequence(Ledger, 2)),
    ?assertEqual({ok, 8}, opendsc_doic_sequence_store:next_sequence(Ledger, 1)),
    NewMarks = [
        #{application_id => 1, report_type => peer, sequence => 7},
        #{application_id => 2, report_type => peer, sequence => 0}
    ],
    Evidence = #{generation => 18, owner => ?WRITER, marks => NewMarks},
    ?assertEqual(
        {ok, Ledger#{generation => 18, marks => NewMarks}},
        opendsc_doic_sequence_store:validate_reservation(Ledger, 2, 0, Evidence)
    ),
    ?assertEqual(
        {error, reservation_mismatch},
        opendsc_doic_sequence_store:validate_reservation(Ledger, 2, 0, Evidence#{generation => 17})
    ),
    ?assertEqual(
        {error, reservation_mismatch},
        opendsc_doic_sequence_store:validate_reservation(Ledger, 2, 0, Evidence#{
            marks => tl(NewMarks)
        })
    ),
    ?assertEqual(
        {error, reservation_mismatch},
        opendsc_doic_sequence_store:validate_reservation(Ledger, 2, 1, Evidence)
    ),
    UpdatedMarks = [
        #{application_id => 1, report_type => peer, sequence => 8},
        #{application_id => 2, report_type => peer, sequence => 0}
    ],
    UpdatedLedger = Ledger#{generation => 18, marks => NewMarks},
    UpdatedEvidence = #{generation => 19, owner => ?WRITER, marks => UpdatedMarks},
    ?assertEqual(
        {ok, UpdatedLedger#{generation => 19, marks => UpdatedMarks}},
        opendsc_doic_sequence_store:validate_reservation(UpdatedLedger, 1, 8, UpdatedEvidence)
    ),
    ?assertEqual(
        {error, reservation_mismatch},
        opendsc_doic_sequence_store:validate_reservation(
            UpdatedLedger, 1, 8, UpdatedEvidence#{owner => <<"other-writer">>}
        )
    ).

sequence_exhaustion_never_wraps_test() ->
    Ledger = ledger(),
    ?assertEqual(
        {error, sequence_exhausted}, opendsc_doic_sequence_store:next_sequence(Ledger, 16777251)
    ),
    ?assertEqual(
        {error, sequence_exhausted},
        opendsc_doic_sequence_store:validate_reservation(Ledger, 16777251, 0, #{})
    ),
    ?assertEqual(
        {error, generation_exhausted},
        opendsc_doic_sequence_store:validate_reservation(
            Ledger#{generation => 18446744073709551615}, 1, 1, #{}
        )
    ).

recovery_requires_complete_nonregressing_authority_vector_test() ->
    Ledger = (ledger())#{
        marks => [
            #{application_id => 1, report_type => peer, sequence => 7},
            #{application_id => 3, report_type => peer, sequence => 9}
        ]
    },
    Original = maps:with([generation, owner, marks], Ledger),
    ?assertEqual({ok, equal}, opendsc_doic_sequence_store:recovery_relation(Ledger, Original)),
    Ahead = Original#{
        generation => 23,
        marks => [
            #{application_id => 1, report_type => peer, sequence => 8},
            #{application_id => 2, report_type => peer, sequence => 4},
            #{application_id => 3, report_type => peer, sequence => 9}
        ]
    },
    ?assertEqual(
        {ok, authority_ahead}, opendsc_doic_sequence_store:recovery_relation(Ledger, Ahead)
    ),
    ?assertEqual(
        {error, conflict},
        opendsc_doic_sequence_store:recovery_relation(Ledger, Ahead#{generation => 22})
    ),
    ?assertEqual(
        {error, conflict},
        opendsc_doic_sequence_store:recovery_relation(Ledger, Ahead#{
            marks => tl(maps:get(marks, Ahead))
        })
    ),
    ?assertEqual(
        {error, conflict},
        opendsc_doic_sequence_store:recovery_relation(Ledger, Ahead#{generation => 16})
    ),
    ?assertEqual(
        {error, conflict},
        opendsc_doic_sequence_store:recovery_relation(Ledger, Ahead#{generation => 17})
    ),
    ?assertEqual(
        {error, owner_changed},
        opendsc_doic_sequence_store:recovery_relation(
            Ledger, Ahead#{owner => binary:copy(<<"1">>, 64)}
        )
    ),
    ?assertEqual(
        {error, conflict},
        opendsc_doic_sequence_store:recovery_relation(Ledger, Ahead#{
            marks => [
                #{application_id => 1, report_type => peer, sequence => 6},
                #{application_id => 3, report_type => peer, sequence => 9}
            ]
        })
    ),
    ?assertEqual(
        {error, invalid_evidence},
        opendsc_doic_sequence_store:recovery_relation(Ledger, Ahead#{marks => invalid})
    ),
    ?assertEqual(
        {error, invalid_evidence},
        opendsc_doic_sequence_store:recovery_relation(Ledger, Ahead#{unexpected => true})
    ),
    ?assertEqual(
        {error, invalid_ledger},
        opendsc_doic_sequence_store:recovery_relation(Ledger#{owner => <<>>}, Original)
    ).

authority_denial_is_not_evidence_test() ->
    Denied = maps:with(
        [<<"version">>, <<"operation">>, <<"identity">>, <<"nonce">>], response()
    ),
    lists:foreach(
        fun(Result) ->
            ?assertEqual(
                {error, {authority_result, Result}},
                opendsc_doic_evidence:decode_response(
                    encode(Denied#{<<"result">> => atom_to_binary(Result)}), expected()
                )
            )
        end,
        [denied, conflict, unavailable]
    ).

fresh_claim_cannot_return_prior_marks_test() ->
    ClaimExpected = (expected())#{operation => <<"claim_fresh">>},
    Claim = (response())#{<<"operation">> => <<"claim_fresh">>},
    ?assertEqual(
        {error, invalid_response},
        opendsc_doic_evidence:decode_response(encode(Claim), ClaimExpected)
    ),
    ?assertMatch(
        {ok, #{marks := []}},
        opendsc_doic_evidence:decode_response(encode(Claim#{<<"marks">> => []}), ClaimExpected)
    ).

expected() ->
    #{
        operation => <<"inspect">>,
        identity => <<"dra.example.net">>,
        nonce => <<"00000000000000000000000000000000">>,
        owner => ?WRITER
    }.

response() ->
    #{
        <<"version">> => 1,
        <<"operation">> => <<"inspect">>,
        <<"identity">> => <<"dra.example.net">>,
        <<"nonce">> => <<"00000000000000000000000000000000">>,
        <<"result">> => <<"ok">>,
        <<"generation">> => <<"17">>,
        <<"owner">> => ?WRITER,
        <<"marks">> => [mark(1, <<"0">>), mark(16777251, <<"18446744073709551615">>)]
    }.

mark(Application, Sequence) ->
    #{
        <<"application_id">> => Application,
        <<"report_type">> => <<"peer">>,
        <<"sequence">> => Sequence
    }.

ledger() ->
    #{
        format_version => 1,
        identity => <<"dra.example.net">>,
        generation => 17,
        owner => ?WRITER,
        marks => [
            #{application_id => 1, report_type => peer, sequence => 0},
            #{application_id => 16777251, report_type => peer, sequence => 18446744073709551615}
        ]
    }.

encode(Value) ->
    iolist_to_binary(json:encode(Value)).

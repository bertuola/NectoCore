-module(opendsc_audit_reader_tests).
-include_lib("eunit/include/eunit.hrl").

pagination_preserves_exact_cursor_without_skips_test() ->
    Rows = rows(5),
    Query = query(Rows),
    {ok, #{items := First, next_cursor := <<"cursor-2">>}} =
        opendsc_audit_reader:page(Query, sender(), #{limit => 2}, deadline()),
    ?assertEqual([id(1), id(2)], [maps:get(event_id, View) || View <- First]),
    {ok, #{items := Second, next_cursor := <<"cursor-4">>}} =
        opendsc_audit_reader:page(
            Query, sender(), #{limit => 2, cursor => <<"cursor-2">>}, deadline()
        ),
    ?assertEqual([id(3), id(4)], [maps:get(event_id, View) || View <- Second]),
    {ok, #{items := [Last], next_cursor := null}} = opendsc_audit_reader:page(
        Query, sender(), #{limit => 2, cursor => <<"cursor-4">>}, deadline()
    ),
    ?assertEqual(id(5), maps:get(event_id, Last)).

missing_or_nearest_cursor_is_not_complete_history_test() ->
    lists:foreach(
        fun(Bytes) ->
            Calls = atomics:new(1, []),
            Query = fun(#{cursor := <<"vacuumed">>, limit := 1}, _) ->
                atomics:add(Calls, 1, 1),
                {ok, Bytes}
            end,
            ?assertEqual(
                {error, invalid_request},
                opendsc_audit_reader:page(
                    Query, sender(), #{cursor => <<"vacuumed">>}, deadline()
                )
            ),
            ?assertEqual(1, atomics:get(Calls, 1))
        end,
        [<<>>, output(rows(1))]
    ).

errors_and_malformed_rows_never_become_empty_success_test() ->
    lists:foreach(
        fun(Result) ->
            Reply = opendsc_audit_reader:page(
                fun(_, _) -> Result end, sender(), #{}, deadline()
            ),
            ?assertMatch({error, _}, Reply)
        end,
        [
            {error, audit_timeout},
            {error, audit_failure},
            {ok, <<"not-json\n">>},
            {ok, <<"\n">>},
            {ok, output(rows(1)), ignored},
            {ok, binary:copy(<<"x">>, 1048577)}
        ]
    ).

cursor_vacuumed_during_continuation_is_rejected_test() ->
    Calls = atomics:new(1, []),
    [First, Second] = rows(2),
    Query = fun(Selectors, _) ->
        case atomics:add_get(Calls, 1, 1) of
            1 ->
                ?assertMatch(#{cursor := <<"cursor-1">>}, Selectors),
                {ok, output([First])};
            2 ->
                ?assertMatch(#{after_cursor := <<"cursor-1">>}, Selectors),
                {ok, output([Second])};
            3 ->
                ?assertMatch(#{cursor := <<"cursor-1">>}, Selectors),
                {ok, <<>>}
        end
    end,
    ?assertEqual(
        {error, invalid_request},
        opendsc_audit_reader:page(Query, sender(), #{cursor => <<"cursor-1">>}, deadline())
    ).

invalid_options_and_expired_deadlines_never_query_test() ->
    Query = fun(_, _) -> erlang:error(forbidden_query) end,
    lists:foreach(
        fun(Options) ->
            ?assertEqual(
                {error, invalid_request},
                opendsc_audit_reader:page(Query, sender(), Options, deadline())
            )
        end,
        [
            undefined,
            #{limit => 0},
            #{limit => 101},
            #{other => true},
            #{cursor => none},
            #{cursor => <<>>},
            #{cursor => <<"a\nb">>},
            #{cursor => <<255>>},
            #{cursor => binary:copy(<<"x">>, 4097)}
        ]
    ),
    ?assertEqual(
        {error, audit_timeout},
        opendsc_audit_reader:page(
            Query, sender(), #{}, erlang:monotonic_time(millisecond) - 1
        )
    ).

invalid_sender_and_late_query_are_rejected_test() ->
    Query = fun(_, _) -> erlang:error(forbidden_query) end,
    lists:foreach(
        fun(Sender) ->
            ?assertEqual(
                {error, invalid_request},
                opendsc_audit_reader:page(Query, Sender, #{}, deadline())
            ),
            ?assertEqual(
                {error, invalid_request},
                opendsc_audit_reader:recover(Query, Sender, deadline())
            )
        end,
        [#{}, (sender())#{pid => 123}, (sender())#{uid => -1}, (sender())#{unit => <<>>}]
    ),
    ?assertEqual(
        {error, audit_timeout},
        opendsc_audit_reader:page(
            fun(_, _) -> receive
                after 30 -> {ok, <<>>}
                end end,
            sender(),
            #{},
            erlang:monotonic_time(millisecond) + 10
        )
    ).

recovery_uses_historical_pids_and_reconstructs_only_allowlisted_metadata_test() ->
    {ok, Records} = opendsc_audit_reader:recover(query(rows(103)), sender(), deadline()),
    ?assertEqual(103, length(Records)),
    [{<<"audit.intent">>, First} | _] = Records,
    ?assertEqual(
        [actor_id, actor_role, event_id, operation, operation_id, result, sequence, source, target, version],
        lists:sort(maps:keys(First))
    ),
    ?assertEqual(pending, maps:get(result, First)),
    ?assertEqual(administrator, maps:get(actor_role, First)).

recovery_preserves_sequenced_context_and_legacy_boundary_test() ->
    Rows = [legacy_row(1), sequenced_row(2, 1), sequenced_row(3, 3)],
    {ok, [
        {<<"audit.intent">>, Legacy},
        {<<"audit.intent">>, First},
        {<<"audit.intent">>, Third}
    ]} = opendsc_audit_reader:recover(query(Rows), sender(), deadline()),
    ?assertNot(maps:is_key(target, Legacy)),
    ?assertNot(maps:is_key(source, Legacy)),
    ?assertNot(maps:is_key(sequence, Legacy)),
    ?assertMatch(#{target := <<"peer:in">>, source := <<"local">>, sequence := 1}, First),
    ?assertMatch(#{target := <<"peer:in">>, source := <<"local">>, sequence := 3}, Third).

recovery_preserves_every_stage_role_and_result_test() ->
    Cases = [
        {<<"audit.intent">>, pending, administrator, <<"addPeer">>},
        {<<"audit.outcome">>, success, operator, <<"acknowledgeAlarm">>},
        {<<"audit.outcome">>, failed, viewer, <<"addPeer">>},
        {<<"audit.outcome">>, denied, null, unknown_operation},
        {<<"audit.outcome">>, uncertain, administrator, <<"addPeer">>},
        {<<"audit.reconciled">>, uncertain, administrator, <<"addPeer">>}
    ],
    lists:foreach(
        fun({Name, Result, Role, Operation}) ->
            Fields = #{
                actor_id => null,
                actor_role => Role,
                operation => Operation,
                result => Result,
                version => null,
                operation_id => id(1),
                event_id => id(1)
            },
            ?assertEqual(
                {ok, [
                    {Name,
                        Fields#{target => <<"configuration">>, source => <<"local">>, sequence => 1}}
                ]},
                opendsc_audit_reader:recover(
                    query([row(1, Name, Fields)]), sender(), deadline()
                )
            )
        end,
        Cases
    ).

duplicate_cursors_and_excess_query_rows_are_rejected_test() ->
    [Row] = rows(1),
    ?assertEqual(
        {error, audit_failure},
        opendsc_audit_reader:page(query([Row, Row]), sender(), #{}, deadline())
    ),
    ?assertEqual(
        {error, audit_failure},
        opendsc_audit_reader:page(
            fun(_, _) -> {ok, output(rows(3))} end, sender(), #{limit => 1}, deadline()
        )
    ).

malformed_journal_batches_are_bounded_test() ->
    rand:seed(exsplus, {15, 44, 29}),
    lists:foreach(
        fun(_) ->
            Bytes = list_to_binary([rand:uniform(256) - 1 || _ <- lists:seq(1, rand:uniform(512))]),
            ?assertEqual(
                {error, audit_failure},
                opendsc_audit_reader:page(
                    fun(_, _) -> {ok, Bytes} end, sender(), #{}, deadline()
                )
            )
        end,
        lists:seq(1, 1000)
    ).

query(Rows) ->
    fun(Selectors, _) ->
        Selected =
            case Selectors of
                #{cursor := Cursor} ->
                    lists:dropwhile(fun({C, _}) -> C =/= Cursor end, Rows);
                #{after_cursor := Cursor} ->
                    case lists:dropwhile(fun({C, _}) -> C =/= Cursor end, Rows) of
                        [] -> [];
                        [_ | Rest] -> Rest
                    end;
                _ ->
                    Rows
            end,
        {ok, output(lists:sublist(Selected, maps:get(limit, Selectors)))}
    end.

rows(Count) ->
    [row(N) || N <- lists:seq(1, Count)].

row(N) ->
    Fields = #{
        actor_id => <<"alice">>,
        actor_role => administrator,
        operation => <<"addPeer">>,
        result => pending,
        version => 1,
        operation_id => id(N),
        event_id => id(N)
    },
    row(N, <<"audit.intent">>, Fields).

row(N, Name, Fields) ->
    {ok, _, Message} =
        case
            maps:is_key(target, Fields) andalso maps:is_key(source, Fields) andalso
                maps:is_key(sequence, Fields)
        of
            true -> opendsc_audit_codec:encode(Name, Fields, 0);
            false ->
                opendsc_audit_codec:encode(
                    Name,
                    maps:merge(
                        #{
                            target => <<"configuration">>,
                            source => <<"local">>,
                            sequence => N
                        },
                        Fields
                    ),
                    0
                )
        end,
    Cursor = <<"cursor-", (integer_to_binary(N))/binary>>,
    Bytes = iolist_to_binary(
        json:encode(#{
            <<"MESSAGE">> => Message,
            <<"__CURSOR">> => Cursor,
            <<"_UID">> => <<"1000">>,
            <<"_PID">> => <<"123">>,
            <<"_SYSTEMD_UNIT">> => <<"opendsc.service">>,
            <<"OPENDSC_AUDIT_EVENT_ID">> => id(N),
            <<"OPENDSC_AUDIT_OPERATION_ID">> => id(N)
        })
    ),
    {Cursor, Bytes}.

sequenced_row(N, Sequence) ->
    {Cursor, Bytes} = row(N),
    Journal = json:decode(Bytes),
    Message = json:decode(maps:get(<<"MESSAGE">>, Journal)),
    Details = maps:get(<<"details">>, Message),
    Updated = Message#{
        <<"details">> => Details#{
            <<"target">> => <<"peer:in">>,
            <<"source">> => <<"local">>,
            <<"sequence">> => Sequence
        }
    },
    NewMessage = iolist_to_binary(json:encode(Updated)),
    {Cursor, iolist_to_binary(json:encode(Journal#{<<"MESSAGE">> => NewMessage}))}.

legacy_row(N) ->
    {Cursor, Bytes} = row(N),
    Journal = json:decode(Bytes),
    Message = json:decode(maps:get(<<"MESSAGE">>, Journal)),
    Details = maps:get(<<"details">>, Message),
    LegacyDetails = maps:without([<<"target">>, <<"source">>, <<"sequence">>], Details),
    NewMessage = iolist_to_binary(json:encode(Message#{<<"details">> => LegacyDetails})),
    {Cursor, iolist_to_binary(json:encode(Journal#{<<"MESSAGE">> => NewMessage}))}.

output(Rows) ->
    iolist_to_binary([[Bytes, "\n"] || {_, Bytes} <- Rows]).

sender() ->
    #{uid => 1000, unit => <<"opendsc.service">>}.

id(N) ->
    list_to_binary(lists:flatten(io_lib:format("~32.16.0b", [N]))).

deadline() ->
    erlang:monotonic_time(millisecond) + 5000.

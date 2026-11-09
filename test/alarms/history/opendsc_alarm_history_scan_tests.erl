-module(opendsc_alarm_history_scan_tests).
-include_lib("eunit/include/eunit.hrl").

bounded_window_and_sequence_test() ->
    {ok, One} = frame(1),
    {ok, Two} = frame(2),
    {ok, GapJson} = opendsc_alarm_history_codec:encode_gap(3, 5),
    {ok, Gap} = opendsc_alarm_history_frame:encode(GapJson),
    {ok, Six} = frame(6),
    with_file(
        [header(), One, Two, Gap, Six],
        fun(File) ->
            {ok, Result} = opendsc_alarm_history_scan:scan(File, 2),
            ?assertEqual(<<0:128>>, maps:get(incarnation, Result)),
            ?assertEqual(3, maps:get(count, Result)),
            ?assertEqual(1, maps:get(first_sequence, Result)),
            ?assertEqual(6, maps:get(last_sequence, Result)),
            ?assertEqual([{3, 5}], maps:get(gaps, Result)),
            ?assertEqual(true, maps:get(history_incomplete, Result)),
            ?assertEqual(false, maps:get(gaps_truncated, Result)),
            ?assertMatch({transition, 6, _}, maps:get(last_record, Result)),
            ?assertEqual([2, 6], [S || {S, _} <- maps:get(window, Result)])
        end
    ).

corruption_and_nonconsecutive_sequences_test() ->
    {ok, One} = frame(1),
    {ok, Three} = frame(3),
    lists:foreach(
        fun({Data, Expected}) ->
            with_file(Data, fun(File) ->
                ?assertEqual({error, Expected}, opendsc_alarm_history_scan:scan(File, 2))
            end)
        end,
        [
            {<<"bad">>, invalid_header},
            {[header(), One, <<0, 0>>], truncated},
            {[header(), One, Three], invalid_sequence}
        ]
    ).

large_history_retains_only_bounded_suffix_test() ->
    Frames = [
        begin
            {ok, Bytes} = frame(N),
            Bytes
        end
     || N <- lists:seq(1, 1000)
    ],
    with_file(
        [header() | Frames],
        fun(File) ->
            {ok, Result} = opendsc_alarm_history_scan:scan(File, 3),
            ?assertEqual(1000, maps:get(count, Result)),
            ?assertEqual([998, 999, 1000], [S || {S, _} <- maps:get(window, Result)])
        end
    ).

checkpoint_preserves_sequence_when_no_transitions_retained_test() ->
    {ok, Json} = opendsc_alarm_history_codec:encode_checkpoint(41),
    {ok, Checkpoint} = opendsc_alarm_history_frame:encode(Json),
    {ok, FortyTwo} = frame(42),
    with_file([header(), Checkpoint, FortyTwo], fun(File) ->
        {ok, Result} = opendsc_alarm_history_scan:scan(File, 1),
        ?assertEqual(1, maps:get(count, Result)),
        ?assertEqual(42, maps:get(first_sequence, Result)),
        ?assertEqual(42, maps:get(last_sequence, Result)),
        ?assertEqual(false, maps:get(history_incomplete, Result)),
        ?assertEqual(false, maps:get(gaps_truncated, Result))
    end).

gap_metadata_is_bounded_and_reports_truncation_test() ->
    Frames = lists:flatmap(
        fun(N) ->
            {ok, Transition} = frame(2 * N - 1),
            {ok, Json} = opendsc_alarm_history_codec:encode_gap(2 * N, 2 * N),
            {ok, Gap} = opendsc_alarm_history_frame:encode(Json),
            [Transition, Gap]
        end,
        lists:seq(1, 1002)
    ),
    with_file([header() | Frames], fun(File) ->
        {ok, Result} = opendsc_alarm_history_scan:scan(File, 1),
        ?assertEqual(true, maps:get(history_incomplete, Result)),
        ?assertEqual(true, maps:get(gaps_truncated, Result)),
        ?assertEqual(1000, length(maps:get(gaps, Result))),
        ?assertEqual({2, 2}, hd(maps:get(gaps, Result))),
        ?assertEqual({2000, 2000}, lists:last(maps:get(gaps, Result))),
        ?assertEqual(1, length(maps:get(window, Result)))
    end).

adjacent_gaps_are_coalesced_test() ->
    {ok, One} = frame(1),
    {ok, Json1} = opendsc_alarm_history_codec:encode_gap(2, 3),
    {ok, Json2} = opendsc_alarm_history_codec:encode_gap(4, 5),
    {ok, Gap1} = opendsc_alarm_history_frame:encode(Json1),
    {ok, Gap2} = opendsc_alarm_history_frame:encode(Json2),
    with_file([header(), One, Gap1, Gap2], fun(File) ->
        {ok, Result} = opendsc_alarm_history_scan:scan(File, 1),
        ?assertEqual([{2, 5}], maps:get(gaps, Result)),
        ?assertEqual(true, maps:get(history_incomplete, Result)),
        ?assertEqual(false, maps:get(gaps_truncated, Result)),
        ?assertEqual({gap, 4, 5}, maps:get(last_record, Result))
    end).

header() -> <<"OpenDSC alarm history", 0, 1, 0:128>>.

frame(Sequence) ->
    Alarm = #{
        key => {peer_down, {peer, <<"peer-1">>}},
        severity => major,
        event_type => communicationsAlarm,
        probable_cause => peer_unavailable,
        specific_problem => <<"Peer down">>,
        details => #{},
        first_raised => Sequence,
        last_changed => Sequence,
        cleared_at => undefined
    },
    {ok, Json} = opendsc_alarm_history_codec:encode(
        Sequence, #{transition => raised, alarm => Alarm}
    ),
    opendsc_alarm_history_frame:encode(Json).

with_file(Data, Fun) ->
    Base =
        case os:getenv("TMPDIR") of
            Value when is_list(Value), Value =/= [] ->
                Value;
            _ ->
                case os:type() of
                    {unix, _} ->
                        "/tmp";
                    _ ->
                        case os:getenv("REBAR_BASE_DIR") of
                            false -> "_build";
                            Value -> Value
                        end
                end
        end,
    Path = filename:join([
        Base, "test", "history-scan-" ++ integer_to_list(erlang:unique_integer([positive]))
    ]),
    ok = filelib:ensure_dir(Path),
    ok = file:write_file(Path, Data),
    try
        {ok, File} = file:open(Path, [read, raw, binary]),
        try
            Fun(File)
        after
            ok = file:close(File)
        end
    after
        ok = file:delete(Path)
    end.

-module(opendsc_alarm_history_compact_tests).
-include_lib("eunit/include/eunit.hrl").

oldest_entries_are_evicted_test() ->
    with_files(
        [frame(1), frame(2), frame(3)],
        fun(Source, Destination) ->
            ?assertEqual({ok, 2}, opendsc_alarm_history_compact:copy(Source, Destination, 2)),
            {ok, 0} = file:position(Destination, bof),
            {ok, Result} = opendsc_alarm_history_scan:scan(Destination, 3),
            ?assertEqual(<<7:128>>, maps:get(incarnation, Result)),
            ?assertEqual([2, 3], [N || {N, _} <- maps:get(window, Result)]),
            ?assertEqual(3, maps:get(last_sequence, Result))
        end
    ).

mixed_legacy_and_identified_records_survive_compaction_test() ->
    Id = <<42:128>>,
    with_files(
        [frame(1), identified_frame(2, Id), frame(3)],
        fun(Source, Destination) ->
            ?assertEqual({ok, 2}, opendsc_alarm_history_compact:copy(Source, Destination, 2)),
            {ok, 0} = file:position(Destination, bof),
            {ok, #{incarnation := Incarnation, window := [{2, New}, {3, Legacy}]}} =
                opendsc_alarm_history_scan:scan(Destination, 2),
            ?assertEqual(Id, maps:get(transition_id, New)),
            ?assertNot(maps:is_key(transition_id, Legacy)),
            ?assertEqual(Id, opendsc_alarm_history_record:replay_id(Incarnation, 2, New)),
            ?assertEqual(
                opendsc_alarm_history_record:replay_id(<<7:128>>, 3, Legacy),
                opendsc_alarm_history_record:replay_id(Incarnation, 3, Legacy)
            )
        end
    ).

zero_retained_preserves_sequence_checkpoint_test() ->
    with_files(
        [frame(1), frame(2)],
        fun(Source, Destination) ->
            ?assertEqual({ok, 0}, opendsc_alarm_history_compact:copy(Source, Destination, 0)),
            {ok, 0} = file:position(Destination, bof),
            {ok, Result} = opendsc_alarm_history_scan:scan(Destination, 1),
            ?assertEqual([], maps:get(window, Result)),
            ?assertEqual(2, maps:get(last_sequence, Result))
        end
    ).

compaction_preserves_gaps_between_retained_transitions_test() ->
    {ok, Json} = opendsc_alarm_history_codec:encode_gap(3, 5),
    {ok, Gap} = opendsc_alarm_history_frame:encode(Json),
    with_files(
        [frame(1), frame(2), Gap, frame(6)],
        fun(Source, Destination) ->
            ?assertEqual({ok, 2}, opendsc_alarm_history_compact:copy(Source, Destination, 2)),
            {ok, 0} = file:position(Destination, bof),
            {ok, Result} = opendsc_alarm_history_scan:scan(Destination, 2),
            ?assertEqual([{3, 5}], maps:get(gaps, Result)),
            ?assertEqual([2, 6], [N || {N, _} <- maps:get(window, Result)])
        end
    ).

compaction_expires_gaps_before_oldest_retained_transition_test() ->
    {ok, Json} = opendsc_alarm_history_codec:encode_gap(2, 4),
    {ok, Gap} = opendsc_alarm_history_frame:encode(Json),
    with_files(
        [frame(1), Gap, frame(5), frame(6)],
        fun(Source, Destination) ->
            ?assertEqual({ok, 2}, opendsc_alarm_history_compact:copy(Source, Destination, 2)),
            {ok, 0} = file:position(Destination, bof),
            {ok, Result} = opendsc_alarm_history_scan:scan(Destination, 2),
            ?assertEqual([], maps:get(gaps, Result)),
            ?assertEqual(false, maps:get(history_incomplete, Result)),
            ?assertEqual(false, maps:get(gaps_truncated, Result))
        end
    ).

checkpoint_only_compaction_expires_trailing_gap_test() ->
    {ok, Json} = opendsc_alarm_history_codec:encode_gap(2, 4),
    {ok, Gap} = opendsc_alarm_history_frame:encode(Json),
    with_files(
        [frame(1), Gap],
        fun(Source, Destination) ->
            ?assertEqual({ok, 0}, opendsc_alarm_history_compact:copy(Source, Destination, 0)),
            {ok, 0} = file:position(Destination, bof),
            {ok, Result} = opendsc_alarm_history_scan:scan(Destination, 1),
            ?assertEqual(4, maps:get(last_sequence, Result)),
            ?assertEqual(false, maps:get(history_incomplete, Result))
        end
    ).

compaction_coalesces_adjacent_gap_frames_test() ->
    {ok, Json1} = opendsc_alarm_history_codec:encode_gap(2, 3),
    {ok, Json2} = opendsc_alarm_history_codec:encode_gap(4, 5),
    {ok, Gap1} = opendsc_alarm_history_frame:encode(Json1),
    {ok, Gap2} = opendsc_alarm_history_frame:encode(Json2),
    with_files(
        [frame(1), Gap1, Gap2, frame(6)],
        fun(Source, Destination) ->
            ?assertEqual({ok, 2}, opendsc_alarm_history_compact:copy(Source, Destination, 2)),
            {ok, 39} = file:position(Destination, 39),
            {ok, _} = opendsc_alarm_history_frame:read(Destination),
            {ok, GapPayload} = opendsc_alarm_history_frame:read(Destination),
            ?assertEqual({gap, 2, 5}, opendsc_alarm_history_codec:decode(GapPayload)),
            {ok, LastPayload} = opendsc_alarm_history_frame:read(Destination),
            ?assertMatch({ok, 6, _}, opendsc_alarm_history_codec:decode(LastPayload)),
            ?assertEqual(eof, opendsc_alarm_history_frame:read(Destination))
        end
    ).

corrupt_input_does_not_write_output_test() ->
    with_files(
        [frame(1), <<0, 0>>],
        fun(Source, Destination) ->
            ?assertEqual(
                {error, truncated}, opendsc_alarm_history_compact:copy(Source, Destination, 1)
            ),
            ?assertEqual({ok, 0}, file:position(Destination, cur))
        end
    ).

frame(Sequence) ->
    encode_frame(Sequence, #{}).

identified_frame(Sequence, Id) ->
    encode_frame(Sequence, #{transition_id => Id}).

encode_frame(Sequence, Extra) ->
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
        Sequence, maps:merge(#{transition => raised, alarm => Alarm}, Extra)
    ),
    {ok, Bytes} = opendsc_alarm_history_frame:encode(Json),
    Bytes.

with_files(Frames, Fun) ->
    Base = filename:join([
        "_build",
        "test",
        "history-compact-" ++ integer_to_list(erlang:unique_integer([positive]))
    ]),
    SourcePath = Base ++ "-source",
    DestinationPath = Base ++ "-destination",
    ok = filelib:ensure_dir(SourcePath),
    ok = file:write_file(SourcePath, [<<"OpenDSC alarm history", 0, 1, 7:128>> | Frames]),
    try
        {ok, Source} = file:open(SourcePath, [read, raw, binary]),
        {ok, Destination} = file:open(DestinationPath, [read, write, raw, binary, exclusive]),
        try
            Fun(Source, Destination)
        after
            ok = file:close(Destination),
            ok = file:close(Source)
        end
    after
        ok = file:delete(SourcePath),
        ok = file:delete(DestinationPath)
    end.

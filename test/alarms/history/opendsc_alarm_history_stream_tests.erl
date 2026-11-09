-module(opendsc_alarm_history_stream_tests).
-include_lib("eunit/include/eunit.hrl").

bounded_snapshot_excludes_later_appends_test() ->
    with_file([frame(1, <<1:128>>), gap(2, 3), frame(4, undefined)], fun(File) ->
        {ok, Stream} = opendsc_alarm_history_stream:open(File),
        {ok, _} = file:position(File, eof),
        ok = file:write(File, frame(5, <<5:128>>)),
        {ok, 39} = file:position(File, 39),
        {transition, 1, First, S1} = opendsc_alarm_history_stream:next(Stream),
        ?assertEqual(<<1:128>>, maps:get(transition_id, First)),
        {gap, 2, 3, S2} = opendsc_alarm_history_stream:next(S1),
        {transition, 4, Last, S3} = opendsc_alarm_history_stream:next(S2),
        ?assertEqual(
            opendsc_alarm_history_record:replay_id(<<7:128>>, 4, #{}),
            maps:get(transition_id, Last)
        ),
        ?assertEqual(done, opendsc_alarm_history_stream:next(S3))
    end).

malformed_and_truncated_streams_are_explicit_test() ->
    with_file([frame(1, undefined), <<0, 0>>], fun(File) ->
        {ok, S0} = opendsc_alarm_history_stream:open(File),
        {transition, 1, _, S1} = opendsc_alarm_history_stream:next(S0),
        ?assertEqual({error, truncated}, opendsc_alarm_history_stream:next(S1))
    end),
    with_file([frame(1, undefined), frame(3, undefined)], fun(File) ->
        {ok, S0} = opendsc_alarm_history_stream:open(File),
        {transition, 1, _, S1} = opendsc_alarm_history_stream:next(S0),
        ?assertEqual({error, invalid_sequence}, opendsc_alarm_history_stream:next(S1))
    end).

later_append_cannot_complete_a_truncated_snapshot_test() ->
    Complete = frame(1, <<1:128>>),
    PrefixSize = byte_size(Complete) - 5,
    <<Prefix:PrefixSize/binary, Suffix/binary>> = Complete,
    with_file([Prefix], fun(File) ->
        {ok, Stream} = opendsc_alarm_history_stream:open(File),
        {ok, _} = file:position(File, eof),
        ok = file:write(File, binary:copy(<<0>>, byte_size(Suffix))),
        ?assertEqual({error, truncated}, opendsc_alarm_history_stream:next(Stream))
    end).

bad_header_is_rejected_test() ->
    Path = filename:join(
        "_build/test",
        "history-invalid-" ++
            integer_to_list(erlang:unique_integer([positive]))
    ),
    ok = filelib:ensure_dir(Path),
    ok = file:write_file(Path, <<"not a history file">>),
    try
        {ok, File} = file:open(Path, [read, raw, binary]),
        try
            ?assertEqual({error, invalid_header}, opendsc_alarm_history_stream:open(File))
        after
            ok = file:close(File)
        end
    after
        ok = file:delete(Path)
    end.

checkpoint_and_legacy_id_are_supported_test() ->
    {ok, Encoded} = opendsc_alarm_history_codec:encode_checkpoint(9),
    {ok, Checkpoint} = opendsc_alarm_history_frame:encode(Encoded),
    with_file([Checkpoint, frame(10, undefined)], fun(File) ->
        {ok, S0} = opendsc_alarm_history_stream:open(File),
        {checkpoint, 9, S1} = opendsc_alarm_history_stream:next(S0),
        {transition, 10, Record, S2} = opendsc_alarm_history_stream:next(S1),
        ?assertEqual(
            opendsc_alarm_history_record:replay_id(<<7:128>>, 10, #{}),
            maps:get(transition_id, Record)
        ),
        ?assertEqual(done, opendsc_alarm_history_stream:next(S2))
    end).

snapshot_survives_atomic_replacement_test_() ->
    case os:type() of
        {unix, linux} -> fun snapshot_survives_atomic_replacement/0;
        _ -> []
    end.

snapshot_survives_atomic_replacement() ->
    Base = filename:join(
        "_build/test",
        "history-replacement-" ++ integer_to_list(erlang:unique_integer([positive]))
    ),
    Replacement = Base ++ "-replacement",
    ok = filelib:ensure_dir(Base),
    Header = <<"OpenDSC alarm history", 0, 1, 7:128>>,
    ok = file:write_file(Base, [Header, frame(1, <<1:128>>)]),
    ok = file:write_file(Replacement, [Header, frame(2, <<2:128>>)]),
    try
        {ok, File} = file:open(Base, [read, raw, binary]),
        try
            {ok, Stream} = opendsc_alarm_history_stream:open(File),
            ok = file:rename(Replacement, Base),
            {transition, 1, Record, End} = opendsc_alarm_history_stream:next(Stream),
            ?assertEqual(<<1:128>>, maps:get(transition_id, Record)),
            ?assertEqual(done, opendsc_alarm_history_stream:next(End))
        after
            ok = file:close(File)
        end
    after
        ok = file:delete(Base),
        case file:delete(Replacement) of
            ok -> ok;
            {error, enoent} -> ok
        end
    end.

frame(Sequence, Id) ->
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
    Record = #{transition => raised, alarm => Alarm},
    Input =
        case Id of
            undefined -> Record;
            _ -> Record#{transition_id => Id}
        end,
    {ok, Payload} = opendsc_alarm_history_codec:encode(Sequence, Input),
    {ok, Frame} = opendsc_alarm_history_frame:encode(Payload),
    Frame.

gap(From, Until) ->
    {ok, Payload} = opendsc_alarm_history_codec:encode_gap(From, Until),
    {ok, Frame} = opendsc_alarm_history_frame:encode(Payload),
    Frame.

with_file(Frames, Fun) ->
    Path = filename:join(
        "_build/test",
        "history-stream-" ++
            integer_to_list(erlang:unique_integer([positive]))
    ),
    ok = filelib:ensure_dir(Path),
    ok = file:write_file(Path, [<<"OpenDSC alarm history", 0, 1, 7:128>> | Frames]),
    try
        {ok, File} = file:open(Path, [raw, read, write, binary]),
        try
            Fun(File)
        after
            ok = file:close(File)
        end
    after
        ok = file:delete(Path)
    end.

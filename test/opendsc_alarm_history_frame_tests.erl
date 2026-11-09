-module(opendsc_alarm_history_frame_tests).
-include_lib("eunit/include/eunit.hrl").

round_trip_and_stream_tail_test() ->
    Payload = <<"{\"transition\":\"raised\"}">>,
    {ok, Frame} = opendsc_alarm_history_frame:encode(Payload),
    ?assertEqual(
        {ok, Payload, <<"tail">>}, opendsc_alarm_history_frame:decode(<<Frame/binary, "tail">>)
    ).

truncated_and_corrupt_frames_are_rejected_test() ->
    {ok, Frame} = opendsc_alarm_history_frame:encode(<<"{\"a\":1}">>),
    lists:foreach(
        fun(Size) ->
            ?assertEqual(
                {error, truncated}, opendsc_alarm_history_frame:decode(binary:part(Frame, 0, Size))
            )
        end,
        lists:seq(0, byte_size(Frame) - 1)
    ),
    <<Prefix:4/binary, Byte, Rest/binary>> = Frame,
    ?assertEqual(
        {error, corrupt},
        opendsc_alarm_history_frame:decode(<<Prefix/binary, (Byte bxor 1), Rest/binary>>)
    ).

size_limits_are_checked_before_payload_test() ->
    ?assertEqual({error, invalid_record}, opendsc_alarm_history_frame:encode(<<>>)),
    ?assertEqual({error, invalid_record}, opendsc_alarm_history_frame:encode(not_binary)),
    ?assertEqual(
        {error, record_too_large},
        opendsc_alarm_history_frame:encode(binary:copy(<<"x">>, 65537))
    ),
    ?assertEqual({error, invalid_record}, opendsc_alarm_history_frame:decode(<<0:32>>)),
    ?assertEqual({error, record_too_large}, opendsc_alarm_history_frame:decode(<<65537:32>>)),
    ?assertMatch({ok, _}, opendsc_alarm_history_frame:encode(binary:copy(<<"x">>, 65536))).

stream_reads_frames_and_detects_truncation_test() ->
    Path = filename:join([
        "_build",
        "test",
        "history-frame-" ++ integer_to_list(erlang:unique_integer([positive]))
    ]),
    {ok, First} = opendsc_alarm_history_frame:encode(<<"{\"sequence\":1}">>),
    {ok, Second} = opendsc_alarm_history_frame:encode(<<"{\"sequence\":2}">>),
    ok = filelib:ensure_dir(Path),
    ok = file:write_file(Path, <<First/binary, Second/binary, 0, 0>>),
    try
        {ok, File} = file:open(Path, [read, raw, binary]),
        try
            ?assertEqual({ok, <<"{\"sequence\":1}">>}, opendsc_alarm_history_frame:read(File)),
            ?assertEqual({ok, <<"{\"sequence\":2}">>}, opendsc_alarm_history_frame:read(File)),
            ?assertEqual({error, truncated}, opendsc_alarm_history_frame:read(File)),
            ?assertEqual(eof, opendsc_alarm_history_frame:read(File))
        after
            ok = file:close(File)
        end
    after
        ok = file:delete(Path)
    end.

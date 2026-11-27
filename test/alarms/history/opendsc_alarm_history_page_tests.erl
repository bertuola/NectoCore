-module(opendsc_alarm_history_page_tests).
-include_lib("eunit/include/eunit.hrl").

latest_history_pages_are_bounded_and_continue_towards_older_records_test() ->
    Frames = [frame(N, N) || N <- lists:seq(1, 65)] ++ [gap(66, 67), node_frame(68)],
    with_file(Frames, fun(File) ->
        Options = #{limit => 50, filters => #{type => peer_down}},
        {ok, First} = opendsc_alarm_history_page:query(File, Options, key()),
        ?assertEqual(lists:seq(65, 16, -1), times(First)),
        ?assertEqual([{66, 67}], maps:get(gaps, First)),
        ?assertEqual(true, maps:get(history_incomplete, First)),
        Cursor = maps:get(next_cursor, First),
        {ok, _} = file:position(File, eof),
        ok = file:write(File, frame(69, 1000)),
        {ok, Second} = opendsc_alarm_history_page:query(
            File, Options#{cursor => Cursor}, key()
        ),
        ?assertEqual(lists:seq(15, 1, -1), times(Second)),
        ?assertEqual(undefined, maps:get(next_cursor, Second)),
        ?assertEqual(
            {error, invalid_query},
            opendsc_alarm_history_page:query(
                File, Options#{from => 0, until => 2000, cursor => Cursor}, key()
            )
        ),
        {ok, Newest} = opendsc_alarm_history_page:query(File, #{limit => 1}, key()),
        ?assertEqual([1000], times(Newest))
    end).

implicit_until_is_fixed_across_cursor_pages_test() ->
    with_file([frame(1, 10), frame(2, 20)], fun(File) ->
        Options = #{from => 0, limit => 1},
        {ok, First} = opendsc_alarm_history_page:query(File, Options, key()),
        ?assertEqual([10], times(First)),
        Cursor = maps:get(next_cursor, First),
        <<2, _Incarnation:16/binary, _Sequence:64, Until:64, _Rest/binary>> = Cursor,
        ?assert(Until =< erlang:system_time(microsecond)),
        {ok, _} = file:position(File, eof),
        ok = file:write(File, frame(3, Until + 1)),
        {ok, Second} = opendsc_alarm_history_page:query(
            File, Options#{cursor => Cursor}, key()
        ),
        ?assertEqual([20], times(Second)),
        ?assertEqual(undefined, maps:get(next_cursor, Second)),
        <<Prefix:25/binary, _OldUntil:64, Rest/binary>> = Cursor,
        Tampered = <<Prefix/binary, (Until + 1):64, Rest/binary>>,
        ?assertEqual(
            {error, invalid_query},
            opendsc_alarm_history_page:query(File, Options#{cursor => Tampered}, key())
        )
    end).

empty_latest_history_test() ->
    with_file([], fun(File) ->
        {ok, Page} = opendsc_alarm_history_page:query(File, #{limit => 50}, key()),
        ?assertEqual([], times(Page)),
        ?assertEqual(undefined, maps:get(next_cursor, Page))
    end).

pagination_gap_and_filter_test() ->
    with_file(
        [frame(1, 200), gap(2, 4), frame(5, 100), frame(6, 300)],
        fun(File) ->
            Options = #{from => 0, until => 400, limit => 1},
            {ok, First} = opendsc_alarm_history_page:query(File, Options, key()),
            ?assertEqual([200], times(First)),
            ?assertEqual(true, maps:get(history_incomplete, First)),
            ?assertEqual([{2, 4}], maps:get(gaps, First)),
            ?assertEqual(false, maps:get(gaps_truncated, First)),
            Cursor1 = maps:get(next_cursor, First),
            ?assert(is_binary(Cursor1)),
            {ok, Second} = opendsc_alarm_history_page:query(
                File, Options#{cursor => Cursor1}, key()
            ),
            ?assertEqual([100], times(Second)),
            ?assertEqual(true, maps:get(history_incomplete, Second)),
            {ok, Third} = opendsc_alarm_history_page:query(
                File, Options#{cursor => maps:get(next_cursor, Second)}, key()
            ),
            ?assertEqual([300], times(Third)),
            ?assertEqual(undefined, maps:get(next_cursor, Third)),
            {ok, Empty} = opendsc_alarm_history_page:query(
                File, #{from => 900, until => 1000, limit => 10}, key()
            ),
            ?assertEqual([], maps:get(items, Empty)),
            ?assertEqual(true, maps:get(history_incomplete, Empty)),
            ?assertEqual([{2, 4}], maps:get(gaps, Empty))
        end
    ).

cursor_validation_and_eviction_test() ->
    with_file([frame(1, 10), frame(2, 20)], fun(File) ->
        Options = #{from => 0, until => 100, limit => 1},
        {ok, First} = opendsc_alarm_history_page:query(File, Options, key()),
        Cursor = maps:get(next_cursor, First),
        ?assertEqual(
            {error, invalid_query},
            opendsc_alarm_history_page:query(File, Options#{cursor => Cursor, until => 99}, key())
        ),
        ?assertEqual(
            {error, invalid_query},
            opendsc_alarm_history_page:query(File, Options#{cursor => Cursor}, <<1:256>>)
        ),
        <<Prefix:8/binary, Byte, Rest/binary>> = Cursor,
        Corrupt = <<Prefix/binary, (Byte bxor 1), Rest/binary>>,
        ?assertEqual(
            {error, invalid_query},
            opendsc_alarm_history_page:query(File, Options#{cursor => Corrupt}, key())
        ),
        {ok, 0} = file:position(File, bof),
        ok = file:truncate(File),
        ok = file:write(File, [header(), frame(2, 20)]),
        ?assertEqual(
            {error, history_evicted},
            opendsc_alarm_history_page:query(File, Options#{cursor => Cursor}, key())
        ),
        {ok, 0} = file:position(File, bof),
        ok = file:truncate(File),
        ok = file:write(File, [header()]),
        ?assertEqual(
            {error, history_evicted},
            opendsc_alarm_history_page:query(File, Options#{cursor => Cursor}, key())
        )
    end).

filter_and_retention_gap_test() ->
    with_file([frame(1, 200), gap(2, 4), frame(5, 100)], fun(File) ->
        Options = #{
            from => 100,
            until => 200,
            limit => 5,
            filters => #{type => peer_down, object => {peer, <<"peer-1">>}}
        },
        {ok, Page} = opendsc_alarm_history_page:query(File, Options, key()),
        ?assertEqual([100], times(Page)),
        ?assertEqual(true, maps:get(history_incomplete, Page)),
        {ok, 0} = file:position(File, bof),
        ok = file:truncate(File),
        ok = file:write(File, [header(), frame(5, 100)]),
        {ok, AfterRetention} = opendsc_alarm_history_page:query(File, Options, key()),
        ?assertEqual([100], times(AfterRetention)),
        ?assertEqual(false, maps:get(history_incomplete, AfterRetention)),
        ?assertEqual([], maps:get(gaps, AfterRetention))
    end).

bounded_gap_metadata_test() ->
    Frames = lists:flatmap(
        fun(N) -> [frame(2 * N - 1, N), gap(2 * N, 2 * N)] end,
        lists:seq(1, 1002)
    ),
    with_file(Frames, fun(File) ->
        {ok, Page} = opendsc_alarm_history_page:query(
            File, #{from => 0, until => 2000, limit => 1}, key()
        ),
        ?assertEqual([1], times(Page)),
        ?assertEqual(true, maps:get(history_incomplete, Page)),
        ?assertEqual(true, maps:get(gaps_truncated, Page)),
        ?assertEqual(1000, length(maps:get(gaps, Page)))
    end).

node_filter_cursor_normalization_test() ->
    with_file([node_frame(1), node_frame(2)], fun(File) ->
        Base = #{
            from => 0,
            until => 10,
            limit => 1,
            filters => #{object => {node, 'old@node'}}
        },
        {ok, First} = opendsc_alarm_history_page:query(File, Base, key()),
        [#{alarm := #{key := {memory_high, {node, <<"old@node">>}}}}] = maps:get(items, First),
        Next = Base#{
            filters => #{object => {node, <<"old@node">>}},
            cursor => maps:get(next_cursor, First)
        },
        {ok, Second} = opendsc_alarm_history_page:query(File, Next, key()),
        ?assertEqual([2], times(Second)),
        ?assertEqual(undefined, maps:get(next_cursor, Second))
    end).

invalid_query_test() ->
    with_file([frame(1, 10)], fun(File) ->
        lists:foreach(
            fun(Options) ->
                ?assertEqual(
                    {error, invalid_query},
                    opendsc_alarm_history_page:query(File, Options, key())
                )
            end,
            [
                #{},
                #{limit => 0},
                #{limit => 1001},
                #{until => 2, limit => 1},
                #{from => -1, limit => 1},
                #{limit => 1, extra => true},
                #{from => -1, until => 2, limit => 1},
                #{from => 1, until => 1, limit => 1},
                #{from => 0, until => 2, limit => 0},
                #{from => 0, until => 2, limit => 1001},
                #{from => 0, until => 2, limit => 1, filters => #{type => bad}},
                #{from => 0, until => 2, limit => 1, extra => true},
                #{from => 0, until => 2, limit => 1, cursor => <<"bad">>}
            ]
        )
    end).

corrupt_history_is_unavailable_test() ->
    with_file([frame(1, 10), <<0, 0>>], fun(File) ->
        ?assertEqual(
            {error, history_unavailable},
            opendsc_alarm_history_page:query(File, #{from => 0, until => 99, limit => 1}, key())
        )
    end).

times(#{items := Items}) ->
    [maps:get(last_changed, maps:get(alarm, Item)) || Item <- Items].

key() -> <<42:256>>.
header() -> <<"OpenDSC alarm history", 0, 1, 7:128>>.

gap(From, Until) ->
    {ok, Payload} = opendsc_alarm_history_codec:encode_gap(From, Until),
    {ok, Bytes} = opendsc_alarm_history_frame:encode(Payload),
    Bytes.

frame(Sequence, Time) ->
    Alarm = #{
        key => {peer_down, {peer, <<"peer-1">>}},
        severity => major,
        event_type => communicationsAlarm,
        probable_cause => peer_unavailable,
        specific_problem => <<"Peer down">>,
        details => #{},
        first_raised => Time,
        last_changed => Time,
        cleared_at => undefined
    },
    {ok, Payload} = opendsc_alarm_history_codec:encode(
        Sequence, #{transition => raised, alarm => Alarm}
    ),
    {ok, Bytes} = opendsc_alarm_history_frame:encode(Payload),
    Bytes.

node_frame(Sequence) ->
    Alarm = #{
        key => {memory_high, {node, <<"old@node">>}},
        severity => major,
        event_type => environmentalAlarm,
        probable_cause => memory_high,
        specific_problem => <<"Memory high">>,
        details => #{},
        first_raised => Sequence,
        last_changed => Sequence,
        cleared_at => undefined
    },
    {ok, Payload} = opendsc_alarm_history_codec:encode(
        Sequence, #{transition => raised, alarm => Alarm}
    ),
    {ok, Bytes} = opendsc_alarm_history_frame:encode(Payload),
    Bytes.

with_file(Frames, Fun) ->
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
        Base, "test", "history-page-" ++ integer_to_list(erlang:unique_integer([positive]))
    ]),
    ok = filelib:ensure_dir(Path),
    ok = file:write_file(Path, [header() | Frames]),
    try
        {ok, File} = file:open(Path, [read, write, raw, binary]),
        try
            Fun(File)
        after
            ok = file:close(File)
        end
    after
        ok = file:delete(Path)
    end.

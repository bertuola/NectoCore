-module(opendsc_alarm_history_fuzz_tests).
-include_lib("eunit/include/eunit.hrl").

generated_malformed_frames_and_json_test() ->
    rand:seed(exsplus, {37, 127, 997}),
    lists:foreach(
        fun(_) ->
            Size = rand:uniform(129) - 1,
            Bytes = list_to_binary([rand:uniform(256) - 1 || _ <- lists:seq(1, Size)]),
            ?assertMatch({error, _}, opendsc_alarm_history_frame:decode(Bytes)),
            ?assertEqual({error, invalid_record}, opendsc_alarm_history_codec:decode(Bytes))
        end,
        lists:seq(1, 2000)
    ).

all_single_byte_payload_mutations_fail_integrity_test() ->
    Payload = <<"{\"sequence\":12345}">>,
    {ok, Frame} = opendsc_alarm_history_frame:encode(Payload),
    lists:foreach(
        fun(Index) ->
            <<Before:Index/binary, Byte, After/binary>> = Frame,
            Mutated = <<Before/binary, (Byte bxor 1), After/binary>>,
            ?assertEqual({error, corrupt}, opendsc_alarm_history_frame:decode(Mutated))
        end,
        lists:seq(4, 4 + byte_size(Payload) - 1)
    ).

generated_oversized_and_truncated_frames_test() ->
    lists:foreach(
        fun(Size) ->
            ?assertEqual(
                {error, record_too_large}, opendsc_alarm_history_frame:decode(<<Size:32>>)
            )
        end,
        lists:seq(65537, 65792)
    ),
    lists:foreach(
        fun(Size) ->
            {ok, Frame} = opendsc_alarm_history_frame:encode(binary:copy(<<"x">>, Size)),
            Prefix = binary:part(Frame, 0, byte_size(Frame) - 1),
            ?assertEqual({error, truncated}, opendsc_alarm_history_frame:decode(Prefix))
        end,
        lists:seq(1, 256)
    ).

generated_invalid_header_test() ->
    rand:seed(exsplus, {113, 227, 331}),
    Path = filename:join([
        "_build",
        "test",
        "history-fuzz-" ++ integer_to_list(erlang:unique_integer([positive]))
    ]),
    ok = filelib:ensure_dir(Path),
    try
        lists:foreach(
            fun(_) ->
                Size = rand:uniform(39) - 1,
                Header = list_to_binary([rand:uniform(256) - 1 || _ <- lists:seq(1, Size)]),
                ok = file:write_file(Path, Header),
                {ok, File} = file:open(Path, [read, raw, binary]),
                try
                    ?assertEqual({error, invalid_header}, opendsc_alarm_history_scan:scan(File, 1))
                after
                    ok = file:close(File)
                end
            end,
            lists:seq(1, 100)
        )
    after
        ok = file:delete(Path)
    end.

generated_invalid_filters_test() ->
    rand:seed(exsplus, {17, 47, 101}),
    lists:foreach(
        fun(_) ->
            Bytes = list_to_binary([rand:uniform(256) - 1 || _ <- lists:seq(1, 8)]),
            ?assertNot(opendsc_alarm_query:valid_filters(#{Bytes => Bytes})),
            ?assertNot(opendsc_alarm_query:valid_filters(#{type => Bytes})),
            ?assertNot(opendsc_alarm_query:valid_filters(#{transition => Bytes}))
        end,
        lists:seq(1, 1000)
    ).

generated_invalid_query_and_cursor_test() ->
    Key = <<42:256>>,
    lists:foreach(
        fun(N) ->
            Options = #{from => 0, until => 10, limit => 1, N => ignored},
            ?assertEqual(
                {error, invalid_query},
                opendsc_alarm_history_page:query(undefined, Options, Key)
            ),
            ?assertEqual(
                {error, invalid_query},
                opendsc_alarm_history_page:query(
                    undefined, #{from => N, until => N, limit => 1}, Key
                )
            )
        end,
        lists:seq(1, 1000)
    ),
    Path = filename:join([
        "_build",
        "test",
        "history-query-fuzz-" ++ integer_to_list(erlang:unique_integer([positive]))
    ]),
    Incarnation = <<7:128>>,
    ok = filelib:ensure_dir(Path),
    ok = file:write_file(Path, <<"OpenDSC alarm history", 0, 1, Incarnation/binary>>),
    try
        {ok, File} = file:open(Path, [read, raw, binary]),
        try
            Criteria = crypto:hash(sha256, term_to_binary({0, 10, #{}}, [deterministic])),
            lists:foreach(
                fun(Sequence) ->
                    Payload = <<1, Incarnation/binary, Sequence:64, Criteria/binary>>,
                    <<Byte, Rest/binary>> = crypto:mac(hmac, sha256, Key, Payload),
                    Invalid = <<Payload/binary, (Byte bxor 1), Rest/binary>>,
                    ?assertEqual(
                        {error, invalid_query},
                        opendsc_alarm_history_page:query(
                            File, #{from => 0, until => 10, limit => 1, cursor => Invalid}, Key
                        )
                    )
                end,
                lists:seq(1, 300)
            )
        after
            ok = file:close(File)
        end
    after
        ok = file:delete(Path)
    end.

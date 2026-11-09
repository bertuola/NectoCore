-module(opendsc_alarm_history_replay_tests).
-include_lib("eunit/include/eunit.hrl").

replay_waits_for_output_ack_and_retries_test() ->
    with_file(fun(Path) ->
        Parent = self(),
        Calls = atomics:new(1, []),
        Sink = fun(Bytes) ->
            Count = atomics:add_get(Calls, 1, 1),
            Parent ! {replay_output, Count, json:decode(iolist_to_binary(Bytes))},
            case Count of
                1 -> {error, eio};
                _ -> ok
            end
        end,
        Pid = opendsc_alarm_history_replay:start_link(Path, self(), Sink, 10),
        receive
            {replay_prepared, Pid, ok} -> ok
        after 3000 -> error(no_snapshot)
        end,
        receive
            {replay_output, _, _} -> error(replay_started_early)
        after 50 -> ok
        end,
        Pid ! start,
        First = next_output(1),
        receive
            {history_replay, Pid, {error, eio}} -> ok
        after 3000 -> error(no_failure)
        end,
        Retry = next_output(2),
        Second = next_output(3),
        ?assertEqual(id(First), id(Retry)),
        ?assertNotEqual(id(First), id(Second)),
        receive
            {history_replay, Pid, complete} -> ok
        after 3000 -> error(no_completion)
        end
    end).

replay_read_failure_is_reported_test() ->
    with_file(fun(Path) ->
        ok = file:write_file(Path, <<"bad">>),
        Pid = opendsc_alarm_history_replay:start_link(Path, self(), fun(_) -> ok end, 10),
        receive
            {replay_prepared, Pid, {error, invalid_header}} -> ok
        after 3000 -> error(no_failure)
        end
    end).

replay_stops_when_its_writer_dies_test() ->
    with_file(fun(Path) ->
        Parent = self(),
        Writer = spawn(fun() ->
            Sink = fun(_) ->
                Parent ! {blocked_replay, self()},
                receive
                    release -> ok
                end
            end,
            Replay = opendsc_alarm_history_replay:start_link(Path, self(), Sink, 10),
            receive
                {replay_prepared, Replay, ok} -> ok
            end,
            Replay ! start,
            Parent ! {replay_started, Replay},
            receive
                stop -> ok
            end
        end),
        Replay =
            receive
                {replay_started, Pid} -> Pid
            after 3000 -> error(no_replay)
            end,
        receive
            {blocked_replay, Replay} -> ok
        after 3000 -> error(no_output)
        end,
        Monitor = monitor(process, Replay),
        exit(Writer, kill),
        receive
            {'DOWN', Monitor, process, Replay, killed} -> ok
        after 3000 -> error(replay_survived_writer)
        end
    end).

replay_yields_to_serialized_history_io_test() ->
    with_file(fun(Path) ->
        Parent = self(),
        Control = atomics:new(1, []),
        atomics:put(Control, 1, 1),
        Sink = fun(Bytes) ->
            Parent ! {replay_output, iolist_to_binary(Bytes)},
            ok
        end,
        Pid = opendsc_alarm_history_replay:start_link(Path, self(), Sink, 10, Control),
        receive
            {replay_prepared, Pid, ok} -> ok
        after 3000 -> error(no_snapshot)
        end,
        Pid ! start,
        receive
            {replay_output, _} -> error(replay_did_not_yield)
        after 100 -> ok
        end,
        atomics:put(Control, 1, 0),
        receive
            {replay_output, _} -> ok
        after 3000 -> error(replay_did_not_resume)
        end,
        receive
            {replay_output, _} -> ok
        after 3000 -> error(replay_did_not_finish)
        end,
        receive
            {history_replay, Pid, complete} -> ok
        after 3000 -> error(no_completion)
        end
    end).

next_output(Count) ->
    receive
        {replay_output, Count, Event} -> Event
    after 3000 -> error({no_output, Count})
    end.

id(Event) ->
    maps:get(<<"alarm_transition_id">>, maps:get(<<"details">>, Event)).

with_file(Fun) ->
    Path = filename:join(
        "_build/test",
        "history-replay-" ++ integer_to_list(erlang:unique_integer([positive]))
    ),
    ok = filelib:ensure_dir(Path),
    Header = <<"OpenDSC alarm history", 0, 1, 7:128>>,
    ok = file:write_file(Path, [Header, frame(1), frame(2)]),
    try
        Fun(Path)
    after
        ok = file:delete(Path)
    end.

frame(Sequence) ->
    Record = #{
        transition => raised,
        transition_id => <<Sequence:128>>,
        alarm => #{
            key => {peer_down, {peer, <<"peer-1">>}},
            severity => major,
            event_type => communicationsAlarm,
            probable_cause => peer_unavailable,
            specific_problem => <<"Peer down">>,
            details => #{},
            first_raised => Sequence,
            last_changed => Sequence,
            cleared_at => undefined
        }
    },
    {ok, Payload} = opendsc_alarm_history_codec:encode(Sequence, Record),
    {ok, Frame} = opendsc_alarm_history_frame:encode(Payload),
    Frame.

-module(opendsc_alarm_log_tests).
-include_lib("eunit/include/eunit.hrl").
-export([stdout_probe/0]).

replay_formats_safe_acknowledged_event_test() ->
    Parent = self(),
    Sink = fun(Bytes) ->
        Parent ! {replay_output, iolist_to_binary(Bytes)},
        ok
    end,
    ok = opendsc_alarm_log:replay(record(), Sink),
    receive
        {replay_output, Bytes} ->
            Event = json:decode(Bytes),
            ?assertEqual(<<"alarm.acknowledged">>, maps:get(<<"event">>, Event)),
            Details = maps:get(<<"details">>, Event),
            ?assertEqual(
                <<"00000000000000000000000000000001">>,
                maps:get(<<"alarm_transition_id">>, Details)
            ),
            ?assertEqual(true, maps:get(<<"alarm_replayed">>, Details)),
            ?assertEqual(null, maps:get(<<"alarm_acknowledged">>, Details)),
            ?assertEqual(nomatch, binary:match(Bytes, <<"private-operator">>)),
            ?assertEqual(nomatch, binary:match(Bytes, <<"/private/mount">>)),
            ?assertEqual(
                binary:encode_hex(crypto:hash(sha256, <<"/private/mount">>), lowercase),
                maps:get(<<"alarm_object_id">>, Details)
            )
    after 1000 -> error(no_replay_output)
    end.

replay_returns_output_failure_test() ->
    ?assertEqual(
        {error, eio},
        opendsc_alarm_log:replay(record(), fun(_) -> {error, eio} end)
    ).

replay_reports_output_exception_test() ->
    ?assertEqual(
        {error, {output_exit, sink_closed}},
        opendsc_alarm_log:replay(record(), fun(_) -> exit(sink_closed) end)
    ),
    ?assertEqual(
        {error, {invalid_output_result, unexpected}},
        opendsc_alarm_log:replay(record(), fun(_) -> unexpected end)
    ).

stdout_destination_must_be_the_f4_pipeline_test() ->
    Filter = {fun opendsc_log:safety_filter/2, undefined},
    Config = #{
        module => logger_std_h,
        config => #{type => standard_io},
        formatter => {opendsc_json_formatter, #{}},
        filters => [{opendsc_safety, Filter}]
    },
    ?assertEqual(ok, opendsc_alarm_log:validate_stdout_test(Config)),
    ?assertEqual(
        {error, unsupported_log_destination},
        opendsc_alarm_log:validate_stdout_test(Config#{config => #{type => {file, "bad"}}})
    ),
    ?assertEqual(
        {error, unsupported_log_destination},
        opendsc_alarm_log:validate_stdout_test(Config#{filters => []})
    ).

stdout_submission_uses_the_f4_output_device_test_() ->
    case os:type() of
        {unix, linux} -> {timeout, 30, fun stdout_submission_uses_the_f4_output_device/0};
        _ -> []
    end.

stdout_submission_uses_the_f4_output_device() ->
    Executable = os:find_executable("erl"),
    {module, opendsc_alarm_log} = code:ensure_loaded(opendsc_alarm_log),
    TestDir = filename:absname(filename:dirname(code:which(?MODULE))),
    SourceDir = filename:join(filename:dirname(TestDir), "ebin"),
    Port = open_port({spawn_executable, Executable}, [
        binary,
        exit_status,
        stderr_to_stdout,
        {args, [
            "-noshell",
            "-pa",
            TestDir,
            "-pa",
            SourceDir,
            "-s",
            atom_to_list(?MODULE),
            "stdout_probe",
            "-s",
            "init",
            "stop"
        ]}
    ]),
    Bytes = receive_probe(Port, <<>>),
    Event = json:decode(string:trim(Bytes)),
    ?assertEqual(<<"alarm.acknowledged">>, maps:get(<<"event">>, Event)),
    ?assertEqual(true, maps:get(<<"alarm_replayed">>, maps:get(<<"details">>, Event))),
    ?assertEqual(nomatch, binary:match(Bytes, <<"private-operator">>)),
    ?assertEqual(nomatch, binary:match(Bytes, <<"/private/mount">>)).

stdout_probe() ->
    ok = logger:set_handler_config(default, formatter, {opendsc_json_formatter, #{}}),
    ok = logger:add_handler_filter(
        default, opendsc_safety, {fun opendsc_log:safety_filter/2, undefined}
    ),
    ok = opendsc_alarm_log:replay(record(), fun opendsc_alarm_log:stdout/1).

receive_probe(Port, Acc) ->
    receive
        {Port, {data, Bytes}} -> receive_probe(Port, <<Acc/binary, Bytes/binary>>);
        {Port, {exit_status, 0}} -> Acc;
        {Port, {exit_status, Code}} -> error({probe_failed, Code, Acc})
    after 20000 ->
        port_close(Port),
        error(probe_timeout)
    end.

record() ->
    #{
        transition => acknowledged,
        transition_id => <<1:128>>,
        alarm => #{
            key => {disk_almost_full, {disk, <<"/private/mount">>}},
            severity => major,
            event_type => environmentalAlarm,
            probable_cause => disk_almost_full,
            operator => <<"private-operator">>,
            acknowledged => true
        }
    }.

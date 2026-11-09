-module(opendsc_alarm_memory_tests).
-include_lib("eunit/include/eunit.hrl").

threshold_boundary_test() ->
    ?assertEqual(clear, opendsc_alarm_memory:evaluate({60, 100}, 0.60)),
    ?assertEqual(retain, opendsc_alarm_memory:evaluate({61, 100}, 0.60)).

raise_uses_exact_fractional_watermark_test() ->
    ?assertEqual(normal, opendsc_alarm_memory:evaluate_raise({805, 1000}, 0.805)),
    ?assertEqual(raise, opendsc_alarm_memory:evaluate_raise({806, 1000}, 0.805)),
    ?assertEqual(normal, opendsc_alarm_memory:evaluate_raise({804, 1000}, 0.805)),
    ?assertEqual({error, invalid_sample}, opendsc_alarm_memory:evaluate_raise({101, 100}, 0.8)),
    ?assertEqual({error, invalid_sample}, opendsc_alarm_memory:evaluate_raise({1, 100}, 1.01)).

watermark_state_shape_is_checked_test() ->
    State =
        {state, {unix, linux}, true, undefined, undefined, false, 60000, 30000, 0.805, 0.05,
            undefined, undefined, undefined, [], []},
    ?assertEqual({ok, 0.805}, opendsc_alarm_memory:state_watermark(State)),
    ?assertEqual(
        {error, invalid_watermark_state},
        opendsc_alarm_memory:state_watermark(
            setelement(9, State, invalid)
        )
    ),
    ?assertEqual(
        {error, invalid_watermark_state},
        opendsc_alarm_memory:state_watermark(
            {state, 0.805}
        )
    ).

pinned_linux_runtime_watermark_changes_test_() ->
    case os:type() of
        {unix, linux} -> {timeout, 15, fun pinned_linux_runtime_watermark_changes/0};
        _ -> []
    end.

pinned_linux_runtime_watermark_changes() ->
    ?assertEqual(ok, opendsc_alarm_memory:version_at(code:root_dir())),
    {ok, Started} = application:ensure_all_started(os_mon),
    {ok, Original} = opendsc_alarm_memory:state_watermark(sys:get_state(memsup)),
    try
        ok = memsup:set_sysmem_high_watermark(0.805),
        ?assert(lists:member(opendsc_alarm_memory:sample_raise(5000), [raise, normal])),
        ?assert(lists:member(opendsc_alarm_memory:sample_clear(5000, 0.6), [clear, retain])),
        ?assertEqual(80, memsup:get_sysmem_high_watermark()),
        ?assertEqual({ok, 0.805}, opendsc_alarm_memory:state_watermark(sys:get_state(memsup))),
        ok = memsup:set_sysmem_high_watermark(0.809),
        ?assertEqual(80, memsup:get_sysmem_high_watermark()),
        ?assertEqual({ok, 0.809}, opendsc_alarm_memory:state_watermark(sys:get_state(memsup))),
        ok = memsup:set_sysmem_high_watermark(0.805),
        ?assertEqual({ok, 0.805}, opendsc_alarm_memory:state_watermark(sys:get_state(memsup))),
        ok = memsup:set_sysmem_high_watermark(0.6),
        ?assertEqual({error, invalid_threshold}, opendsc_alarm_memory:sample_clear(5000, 0.6))
    after
        ok = memsup:set_sysmem_high_watermark(Original),
        case lists:member(os_mon, Started) of
            true -> ok = application:stop(os_mon);
            false -> ok
        end
    end.

invalid_samples_test() ->
    lists:foreach(
        fun(Sample) ->
            ?assertEqual({error, invalid_sample}, opendsc_alarm_memory:evaluate(Sample, 0.60))
        end,
        [{0, 0}, {-1, 100}, {101, 100}, {60.0, 100}, {60, -1}, missing]
    ),
    ?assertEqual({error, invalid_sample}, opendsc_alarm_memory:evaluate({60, 100}, 1.1)),
    ?assertEqual({error, invalid_sample}, opendsc_alarm_memory:evaluate({60, 100}, -0.1)).

unsupported_platform_is_explicit_test() ->
    case os:type() of
        {unix, linux} -> ok;
        _ -> ?assertEqual({error, unsupported_platform}, opendsc_alarm_memory:sample(1000))
    end.

invalid_timeout_test() ->
    ?assertEqual({error, invalid_timeout}, opendsc_alarm_memory:sample(0)),
    ?assertEqual({error, invalid_timeout}, opendsc_alarm_memory:sample(-1)).

helper_protocol_packets_test() ->
    ?assertEqual({ok, {60, 100}}, opendsc_alarm_memory:decode(<<"3c">>, <<"64">>)),
    lists:foreach(
        fun({Used, Total}) ->
            ?assertEqual({error, invalid_sample}, opendsc_alarm_memory:decode(Used, Total))
        end,
        [
            {<<>>, <<"64">>},
            {<<"xy">>, <<"64">>},
            {<<"65">>, <<"64">>},
            {<<"1">>, <<"0">>},
            {<<"-1">>, <<"64">>},
            {<<"12345678901234567">>, <<"64">>}
        ]
    ).

pinned_linux_fresh_sample_test() ->
    case os:type() of
        {unix, linux} ->
            {ok, {Used, Total}} = opendsc_alarm_memory:sample(5000),
            ?assert(Total > 0),
            ?assert(Used >= 0 andalso Used =< Total);
        _ ->
            ok
    end.

helper_response_failure_test() ->
    Helper = make_ref(),
    self() ! {Helper, {exit_status, 1}},
    ?assertEqual(
        {error, helper_failed},
        opendsc_alarm_memory:receive_packet(Helper, erlang:monotonic_time(millisecond) + 100)
    ),
    ?assertEqual(
        {error, timeout},
        opendsc_alarm_memory:receive_packet(Helper, erlang:monotonic_time(millisecond))
    ),
    self() ! {Helper, {data, <<"3c">>}},
    ?assertEqual(
        {ok, <<"3c">>},
        opendsc_alarm_memory:receive_packet(Helper, erlang:monotonic_time(millisecond) + 100)
    ).

release_version_provenance_test() ->
    Root = filename:join([
        "_build",
        "test",
        "memory-version-tests",
        integer_to_list(erlang:unique_integer([positive]))
    ]),
    ReleaseVersion = filename:join([Root, "config", "otp-version"]),
    NativeVersion = filename:join([Root, "releases", "29", "OTP_VERSION"]),
    ok = filelib:ensure_dir(ReleaseVersion),
    ok = filelib:ensure_dir(NativeVersion),
    try
        ?assertEqual({error, unsupported_runtime}, opendsc_alarm_memory:version_at(Root)),
        ok = file:write_file(ReleaseVersion, <<"29.1.2\n">>),
        ?assertEqual(ok, opendsc_alarm_memory:version_at(Root)),
        ok = file:write_file(ReleaseVersion, <<"29.1.3\n">>),
        ?assertEqual({error, unsupported_runtime}, opendsc_alarm_memory:version_at(Root)),
        ok = file:write_file(NativeVersion, <<"29.1.3\n">>),
        ok = file:write_file(ReleaseVersion, <<"29.1.2\n">>),
        ?assertEqual({error, unsupported_runtime}, opendsc_alarm_memory:version_at(Root)),
        ok = file:write_file(NativeVersion, <<"29.1.2\n">>),
        ?assertEqual(ok, opendsc_alarm_memory:version_at(Root))
    after
        _ = file:delete(ReleaseVersion),
        _ = file:delete(NativeVersion),
        _ = file:del_dir(filename:dirname(ReleaseVersion)),
        _ = file:del_dir(filename:dirname(NativeVersion)),
        _ = file:del_dir(filename:dirname(filename:dirname(NativeVersion))),
        _ = file:del_dir(Root)
    end.

linux_helper_failure_and_retry_test_() ->
    case os:type() of
        {unix, linux} -> {timeout, 15, fun linux_helper_failure_and_retry/0};
        _ -> []
    end.

linux_helper_failure_and_retry() ->
    Sh = os:find_executable("sh"),
    Failed = fun() ->
        open_port(
            {spawn_executable, Sh},
            [{args, ["-c", "exit 1"]}, {packet, 1}, binary, exit_status]
        )
    end,
    ?assertEqual({error, helper_failed}, opendsc_alarm_memory:run_sample(1000, Failed)),
    Parent = self(),
    Partial = fun() ->
        Port = open_port(
            {spawn_executable, Sh},
            [{args, ["-c", "exec cat"]}, {packet, 1}, binary, exit_status]
        ),
        {os_pid, OsPid} = erlang:port_info(Port, os_pid),
        Parent ! {helper_os_pid, OsPid},
        Port
    end,
    ?assertEqual({error, timeout}, opendsc_alarm_memory:run_sample(200, Partial)),
    receive
        {helper_os_pid, Pid} -> wait_for_process_exit(Pid, 100)
    after 1000 ->
        error(missing_helper_pid)
    end,
    ?assertMatch({ok, {_, _}}, opendsc_alarm_memory:sample(5000)).

wait_for_process_exit(Pid, Attempts) when Attempts > 0 ->
    case filelib:is_dir(filename:join("/proc", integer_to_list(Pid))) of
        false ->
            ok;
        true ->
            timer:sleep(10),
            wait_for_process_exit(Pid, Attempts - 1)
    end;
wait_for_process_exit(Pid, 0) ->
    error({helper_process_not_stopped, Pid}).

-module(opendsc_alarm_disk_service_tests).
-include_lib("eunit/include/eunit.hrl").

unmanaged_service_is_rejected_test_() ->
    case os:type() of
        {unix, linux} ->
            [
                fun unmanaged_service_is_rejected/0,
                fun unavailable_service_fails_preflight/0,
                {timeout, 30, fun unsafe_service_properties_fail_preflight/0},
                fun launcher_invalid_arguments_are_json/0,
                fun launcher_missing_crypto_is_json/0,
                fun expired_request_is_not_sampled_test/0,
                {timeout, 30, fun queued_expired_request_is_not_sampled/0},
                {timeout, 30, fun systemd_service_accepts_authenticated_requests/0},
                {timeout, 40, fun service_death_reaps_hung_sample_and_restarts/0},
                {timeout, 40, fun hung_sample_times_out_and_service_recovers/0},
                {timeout, 75, fun caller_death_cannot_overlap_samples/0}
            ];
        _ ->
            []
    end.

launcher_invalid_arguments_are_json() ->
    Script = filename:absname("releases/dra/scripts/opendsc-disk-sampler"),
    {2, Bytes} = run_systemd("sh", [Script]),
    Event = json:decode(string:trim(Bytes)),
    ?assertEqual(<<"alarm.disk_sampler.error">>, maps:get(<<"event">>, Event)),
    ?assertEqual(
        <<"invalid_arguments">>,
        maps:get(<<"category">>, maps:get(<<"reason">>, Event))
    ),
    ?assertEqual(<<"error">>, maps:get(<<"level">>, Event)),
    ?assertEqual(
        lists:sort([
            <<"ts">>,
            <<"level">>,
            <<"event">>,
            <<"node">>,
            <<"service">>,
            <<"local">>,
            <<"peer">>,
            <<"transport">>,
            <<"state">>,
            <<"reason">>,
            <<"connection">>,
            <<"msg">>,
            <<"impact">>,
            <<"details">>
        ]),
        lists:sort(maps:keys(Event))
    ),
    ?assertEqual(
        lists:sort([
            <<"protocol">>,
            <<"local_address">>,
            <<"local_port">>,
            <<"remote_address">>,
            <<"remote_port">>,
            <<"sctp_local_addresses">>,
            <<"sctp_remote_addresses">>,
            <<"bound_device">>
        ]),
        lists:sort(maps:keys(maps:get(<<"transport">>, Event)))
    ).

launcher_missing_crypto_is_json() ->
    Root = filename:join(
        "/tmp",
        "opendsc-sampler-launcher-" ++
            binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16)))
    ),
    Erl = filename:join([Root, "erts-29.1.2", "bin", "erl"]),
    Boot = filename:join([Root, "releases", "0.1.0", "start_clean.boot"]),
    App = filename:join([Root, "lib", "opendsc-0.1.0", "ebin", "opendsc.app"]),
    Script = filename:join([Root, "bin", "opendsc-disk-sampler"]),
    History = filename:join([Root, "state", "history"]),
    ok = file:make_dir(Root),
    try
        ok = filelib:ensure_dir(Erl),
        ok = file:write_file(Erl, <<>>),
        ok = file:change_mode(Erl, 8#700),
        ok = filelib:ensure_dir(Boot),
        ok = file:write_file(Boot, <<>>),
        ok = filelib:ensure_dir(App),
        ok = file:write_file(App, <<>>),
        ok = filelib:ensure_dir(Script),
        {ok, _} = file:copy(filename:absname("releases/dra/scripts/opendsc-disk-sampler"), Script),
        ok = file:change_mode(Script, 8#700),
        {1, Bytes} = run_systemd("sh", [Script, History]),
        Event = json:decode(string:trim(Bytes)),
        ?assertEqual(<<"alarm.disk_sampler.error">>, maps:get(<<"event">>, Event)),
        ?assertEqual(
            <<"crypto_unavailable">>,
            maps:get(<<"category">>, maps:get(<<"reason">>, Event))
        )
    after
        ok = file:del_dir_r(Root)
    end.

start_clean_failure_is_synchronously_logged_test() ->
    AppEbin = filename:absname(
        filename:join([filename:dirname(code:which(?MODULE)), "..", "..", "..", "ebin"])
    ),
    Eval =
        "_=necto_alarm_disk_service:start(\"relative\"),"
        "{ok,#{formatter:={necto_json_formatter,_}}}=logger:get_handler_config(default),"
        "necto_alarm_disk_service:report_failure(#{secret=><<115,101,99,114,101,116>>}),"
        "halt(0).",
    {0, Bytes} = run_systemd(
        "erl",
        [
            "-boot",
            "start_clean",
            "-noshell",
            "-pa",
            AppEbin,
            "-eval",
            Eval
        ]
    ),
    Event = json:decode(string:trim(Bytes)),
    ?assertEqual(<<"alarm.disk_sampler.error">>, maps:get(<<"event">>, Event)),
    ?assertEqual(
        <<"sampler_startup_failed">>,
        maps:get(<<"category">>, maps:get(<<"reason">>, Event))
    ),
    ?assertEqual(<<"error">>, maps:get(<<"level">>, Event)),
    ?assertEqual(nomatch, binary:match(Bytes, <<"secret">>)).

expired_request_is_not_sampled_test() ->
    ?assertEqual({ok, 300}, necto_alarm_disk_service:request_timeout(500, 1000, 1200)),
    ?assertEqual(
        {error, service_timeout}, necto_alarm_disk_service:request_timeout(500, 1000, 1500)
    ),
    ?assertEqual(
        {error, service_timeout}, necto_alarm_disk_service:request_timeout(500, 1001, 1000)
    ),
    ?assertEqual(
        {error, service_timeout}, necto_alarm_disk_service:request_timeout(0, 1000, 1000)
    ).

queued_expired_request_is_not_sampled() ->
    opendsc_alarm_disk_test_support:with_lock(fun({History, Release}) ->
        {ok, Lock} = necto_alarm_disk_lock:prepare(History, Release),
        Root = filename:dirname(History),
        Path = filename:join(Root, ".opendsc-disk-sample.sock"),
        Script = filename:join(Root, "queued-sample"),
        PidFile = filename:join(Root, "sample-pid"),
        CountFile = filename:join(Root, "sample-count"),
        Unit = necto_alarm_disk_cgroup:unit_name(Lock),
        BeamDir = filename:join(code:lib_dir(necto_core), "ebin"),
        LogEbin = filename:join(code:lib_dir(necto_log), "ebin"),
        AppEbin = filename:absname(filename:join(code:lib_dir(opendsc), "ebin")),
        Eval =
            "case necto_alarm_disk_service:start(os:getenv(\"F5_TEST_HISTORY\")) "
            "of {error,R}->io:format(standard_error,\"~p~n\",[R]),halt(1) end.",
        Args = [
            "--user",
            "--quiet",
            "--collect",
            "--unit=" ++ Unit,
            "--property=KillMode=control-group",
            "--property=Restart=on-failure",
            "--property=TimeoutStopSec=0.25s",
            "--setenv=F5_TEST_HISTORY=" ++ History,
            "--setenv=F5_TEST_DISK_COMMAND=" ++ Script,
            "--setenv=F5_TEST_CHILD_PID=" ++ PidFile,
            "--setenv=F5_TEST_COUNT=" ++ CountFile,
            os:find_executable("erl"),
            "-noshell",
            "-pa",
            AppEbin,
            "-pa",
            BeamDir,
            "-pa",
            LogEbin,
            "-eval",
            Eval
        ],
        ok = file:write_file(Script, <<
            "#!/bin/sh\n",
            "n=0\n",
            "if [ -f \"$F5_TEST_COUNT\" ]; then read -r n < \"$F5_TEST_COUNT\"; fi\n",
            "n=$((n + 1))\n",
            "printf '%s\\n' \"$n\" > \"$F5_TEST_COUNT\"\n",
            "printf '%s\\n' \"$$\" > \"$F5_TEST_CHILD_PID\"\n",
            "if [ \"$n\" -eq 1 ]; then /bin/sleep 1; printf done; else : > \"$F5_TEST_OVERLAP\"; fi\n"
        >>),
        ok = file:change_mode(Script, 8#700),
        ?assertEqual({0, <<>>}, run_systemd("systemd-run", Args)),
        try
            await_probe(Lock, 300),
            Parent = self(),
            spawn(fun() ->
                Parent ! {first_sample, necto_alarm_disk_client:request(Lock, sample, 3000)}
            end),
            _ = await_pid_file(PidFile, 300),
            spawn(fun() ->
                Parent ! {queued_sample, necto_alarm_disk_client:request(Lock, sample, 200)}
            end),
            receive
                {queued_sample, {error, service_timeout}} -> ok;
                {queued_sample, OtherQueued} -> error({queued_sample_result, OtherQueued})
            after 1000 -> error(queued_sample_did_not_expire)
            end,
            receive
                {first_sample, {ok, _}} -> ok;
                {first_sample, Other} -> error({first_sample_failed, Other})
            after 4000 -> error(first_sample_timeout)
            end,
            timer:sleep(1200),
            ?assertEqual({ok, <<"1\n">>}, file:read_file(CountFile)),
            ?assertNot(filelib:is_file(filename:join(Root, "overlap"))),
            await_probe(Lock, 500)
        after
            case run_systemd("systemctl", ["--user", "stop", Unit ++ ".service"]) of
                {0, _} -> ok;
                {5, _} -> ok;
                StopError -> error({service_stop_failed, StopError})
            end,
            delete_if_present(Path),
            delete_if_present(PidFile),
            delete_if_present(CountFile),
            delete_if_present(filename:join(Root, "overlap")),
            ok = file:delete(Script)
        end
    end).

unavailable_service_fails_preflight() ->
    opendsc_alarm_disk_test_support:with_lock(fun(Context) ->
        ?assertEqual(
            {error, service_unavailable}, necto_alarm_disk_command:check_runtime(Context)
        ),
        ?assertEqual(
            {error, service_unavailable}, necto_alarm_disk_command:sample(1000, Context)
        )
    end).

unmanaged_service_is_rejected() ->
    opendsc_alarm_disk_test_support:with_lock(fun({History, _Release}) ->
        ?assertEqual(
            {error, service_authentication_failed},
            necto_alarm_disk_service:start(History)
        ),
        ?assertNot(
            filelib:is_file(
                filename:join(
                    filename:dirname(History), ".opendsc-disk-sample.sock"
                )
            )
        )
    end).

unsafe_service_properties_fail_preflight() ->
    opendsc_alarm_disk_test_support:with_lock(fun({History, Release}) ->
        {ok, Lock} = necto_alarm_disk_lock:prepare(History, Release),
        Root = filename:dirname(History),
        Path = filename:join(Root, ".opendsc-disk-sample.sock"),
        Script = filename:join(Root, "should-not-run"),
        PidFile = filename:join(Root, "unexpected-sample"),
        ok = file:write_file(
            Script, <<"#!/bin/sh\nprintf '%s\\n' \"$$\" > \"$F5_TEST_CHILD_PID\"\n">>
        ),
        ok = file:change_mode(Script, 8#700),
        Unit = necto_alarm_disk_cgroup:unit_name(Lock),
        BeamDir = filename:join(code:lib_dir(necto_core), "ebin"),
        LogEbin = filename:join(code:lib_dir(necto_log), "ebin"),
        AppEbin = filename:absname(filename:join(code:lib_dir(opendsc), "ebin")),
        Eval =
            "case necto_alarm_disk_service:start(os:getenv(\"F5_TEST_HISTORY\")) "
            "of {error,R}->io:format(standard_error,\"~p~n\",[R]),halt(1) end.",
        Args = [
            "--user",
            "--quiet",
            "--collect",
            "--unit=" ++ Unit,
            "--property=KillMode=process",
            "--setenv=F5_TEST_HISTORY=" ++ History,
            "--setenv=F5_TEST_DISK_COMMAND=" ++ Script,
            "--setenv=F5_TEST_CHILD_PID=" ++ PidFile,
            os:find_executable("erl"),
            "-noshell",
            "-pa",
            AppEbin,
            "-pa",
            BeamDir,
            "-pa",
            LogEbin,
            "-eval",
            Eval
        ],
        ?assertEqual({0, <<>>}, run_systemd("systemd-run", Args)),
        try
            await_socket(Path, 500),
            ?assertEqual(
                {error, unsafe_service_configuration},
                necto_alarm_disk_command:check_runtime({History, Release})
            ),
            ?assertEqual(
                {error, unsafe_service_configuration},
                necto_alarm_disk_command:sample(1000, {History, Release})
            ),
            ?assertNot(filelib:is_file(PidFile))
        after
            case run_systemd("systemctl", ["--user", "stop", Unit ++ ".service"]) of
                {0, _} -> ok;
                {5, _} -> ok;
                StopError -> error({service_stop_failed, StopError})
            end,
            delete_if_present(Path),
            delete_if_present(PidFile),
            ok = file:delete(Script)
        end
    end).

caller_death_cannot_overlap_samples() ->
    opendsc_alarm_disk_test_support:with_lock(fun({History, Release}) ->
        {ok, Lock} = necto_alarm_disk_lock:prepare(History, Release),
        Root = filename:dirname(History),
        Path = filename:join(Root, ".opendsc-disk-sample.sock"),
        Script = filename:join(Root, "hung-sample"),
        PidFile = filename:join(Root, "sample-pid"),
        Overlap = filename:join(Root, "overlap"),
        ok = file:write_file(Script, <<
            "#!/bin/sh\n",
            "if [ -f \"$F5_TEST_CHILD_PID\" ]; then\n",
            "  read -r old < \"$F5_TEST_CHILD_PID\"\n",
            "  if kill -0 \"$old\" 2>/dev/null; then : > \"$F5_TEST_OVERLAP\"; fi\n",
            "fi\n",
            "printf '%s\\n' \"$$\" > \"$F5_TEST_CHILD_PID\"\n",
            "trap '' TERM\nexec /bin/sleep 20\n"
        >>),
        ok = file:change_mode(Script, 8#700),
        Unit = necto_alarm_disk_cgroup:unit_name(Lock),
        BeamDir = filename:join(code:lib_dir(necto_core), "ebin"),
        LogEbin = filename:join(code:lib_dir(necto_log), "ebin"),
        AppEbin = filename:absname(filename:join(code:lib_dir(opendsc), "ebin")),
        Eval =
            "case necto_alarm_disk_service:start(os:getenv(\"F5_TEST_HISTORY\")) "
            "of {error,R}->io:format(standard_error,\"~p~n\",[R]),halt(1) end.",
        Args = [
            "--user",
            "--quiet",
            "--collect",
            "--unit=" ++ Unit,
            "--property=KillMode=control-group",
            "--property=Restart=on-failure",
            "--property=TimeoutStopSec=0.25s",
            "--setenv=F5_TEST_HISTORY=" ++ History,
            "--setenv=F5_TEST_DISK_COMMAND=" ++ Script,
            "--setenv=F5_TEST_CHILD_PID=" ++ PidFile,
            "--setenv=F5_TEST_OVERLAP=" ++ Overlap,
            os:find_executable("erl"),
            "-noshell",
            "-pa",
            AppEbin,
            "-pa",
            BeamDir,
            "-pa",
            LogEbin,
            "-eval",
            Eval
        ],
        ?assertEqual({0, <<>>}, run_systemd("systemd-run", Args)),
        try
            await_probe(Lock, 300),
            {Caller, Monitor} = spawn_monitor(fun() ->
                necto_alarm_disk_client:request(Lock, sample, 10000)
            end),
            First = await_pid_file(PidFile, 1000),
            exit(Caller, kill),
            receive
                {'DOWN', Monitor, process, Caller, killed} -> ok
            after 1000 -> error(caller_not_stopped)
            end,
            lists:foreach(
                fun(_) ->
                    ?assertMatch({error, _}, necto_alarm_disk_client:request(Lock, sample, 200)),
                    ?assertNot(filelib:is_file(Overlap))
                end,
                lists:seq(1, 5)
            ),
            await_pid_exit(First, 1200),
            await_probe(Lock, 500),
            ok = file:delete(PidFile),
            VmEval =
                "spawn(fun()->necto_alarm_disk_client:request("
                "os:getenv(\"F5_TEST_LOCK\"),sample,10000) end),"
                "receive after infinity -> ok end.",
            Vm = open_port(
                {spawn_executable, os:find_executable("erl")},
                [
                    {args, [
                        "+S", "2:2", "-noshell", "-pa", AppEbin, "-pa", BeamDir, "-pa", LogEbin,
                        "-eval", VmEval
                    ]},
                    {env, [{"F5_TEST_LOCK", Lock}]},
                    binary,
                    exit_status,
                    stderr_to_stdout
                ]
            ),
            {os_pid, VmPid} = erlang:port_info(Vm, os_pid),
            try
                Second = await_pid_file(PidFile, 1000),
                ?assertEqual(
                    {0, <<>>}, run_systemd("/bin/kill", ["-KILL", integer_to_list(VmPid)])
                ),
                receive
                    {Vm, {exit_status, _}} -> ok
                after 3000 -> error(client_vm_not_stopped)
                end,
                lists:foreach(
                    fun(_) ->
                        ?assertMatch(
                            {error, _}, necto_alarm_disk_client:request(Lock, sample, 200)
                        ),
                        ?assertNot(filelib:is_file(Overlap))
                    end,
                    lists:seq(1, 5)
                ),
                await_pid_exit(Second, 1200),
                await_probe(Lock, 500)
            after
                case erlang:port_info(Vm) of
                    undefined ->
                        ok;
                    _ ->
                        _ = run_systemd("/bin/kill", ["-KILL", integer_to_list(VmPid)]),
                        receive
                            {Vm, {exit_status, _}} -> ok
                        after 3000 -> error(client_vm_cleanup_failed)
                        end
                end
            end,
            ?assertNot(filelib:is_file(Overlap))
        after
            case run_systemd("systemctl", ["--user", "stop", Unit ++ ".service"]) of
                {0, _} -> ok;
                {5, _} -> ok;
                StopError -> error({service_stop_failed, StopError})
            end,
            delete_if_present(Path),
            delete_if_present(PidFile),
            delete_if_present(Overlap),
            ok = file:delete(Script)
        end
    end).

hung_sample_times_out_and_service_recovers() ->
    opendsc_alarm_disk_test_support:with_lock(fun({History, Release}) ->
        {ok, Lock} = necto_alarm_disk_lock:prepare(History, Release),
        Root = filename:dirname(History),
        Path = filename:join(Root, ".opendsc-disk-sample.sock"),
        Script = filename:join(Root, "hung-sample"),
        PidFile = filename:join(Root, "sample-pid"),
        ok = file:write_file(Script, <<
            "#!/bin/sh\nprintf '%s\\n' \"$$\" > \"$F5_TEST_CHILD_PID\"\n",
            "trap '' TERM\nexec /bin/sleep 20\n"
        >>),
        ok = file:change_mode(Script, 8#700),
        Unit = necto_alarm_disk_cgroup:unit_name(Lock),
        BeamDir = filename:join(code:lib_dir(necto_core), "ebin"),
        LogEbin = filename:join(code:lib_dir(necto_log), "ebin"),
        AppEbin = filename:absname(filename:join(code:lib_dir(opendsc), "ebin")),
        Eval =
            "case necto_alarm_disk_service:start(os:getenv(\"F5_TEST_HISTORY\")) "
            "of {error,R}->io:format(standard_error,\"~p~n\",[R]),halt(1) end.",
        Args = [
            "--user",
            "--quiet",
            "--collect",
            "--unit=" ++ Unit,
            "--property=KillMode=control-group",
            "--property=Restart=on-failure",
            "--property=TimeoutStopSec=0.25s",
            "--setenv=F5_TEST_HISTORY=" ++ History,
            "--setenv=F5_TEST_DISK_COMMAND=" ++ Script,
            "--setenv=F5_TEST_CHILD_PID=" ++ PidFile,
            os:find_executable("erl"),
            "-noshell",
            "-pa",
            AppEbin,
            "-pa",
            BeamDir,
            "-pa",
            LogEbin,
            "-eval",
            Eval
        ],
        ?assertEqual({0, <<>>}, run_systemd("systemd-run", Args)),
        try
            await_probe(Lock, 300),
            Parent = self(),
            spawn(fun() ->
                Parent ! {sample_result, necto_alarm_disk_client:request(Lock, sample, 5000)}
            end),
            Child = await_pid_file(PidFile, 1000),
            receive
                {sample_result, {error, _}} -> ok;
                {sample_result, Other} -> error({unexpected_sample_result, Other})
            after 6000 -> error(sample_did_not_return)
            end,
            await_pid_exit(Child, 500),
            await_probe(Lock, 500)
        after
            case run_systemd("systemctl", ["--user", "stop", Unit ++ ".service"]) of
                {0, _} -> ok;
                {5, _} -> ok;
                StopError -> error({service_stop_failed, StopError})
            end,
            delete_if_present(Path),
            delete_if_present(PidFile),
            ok = file:delete(Script)
        end
    end).

service_death_reaps_hung_sample_and_restarts() ->
    opendsc_alarm_disk_test_support:with_lock(fun({History, Release}) ->
        {ok, Lock} = necto_alarm_disk_lock:prepare(History, Release),
        Root = filename:dirname(History),
        Path = filename:join(Root, ".opendsc-disk-sample.sock"),
        Script = filename:join(Root, "hung-sample"),
        PidFile = filename:join(Root, "sample-pid"),
        ok = file:write_file(Script, <<
            "#!/bin/sh\nprintf '%s\\n' \"$$\" > \"$F5_TEST_CHILD_PID\"\n",
            "trap '' TERM\nexec /bin/sleep 20\n"
        >>),
        ok = file:change_mode(Script, 8#700),
        Unit = necto_alarm_disk_cgroup:unit_name(Lock),
        BeamDir = filename:join(code:lib_dir(necto_core), "ebin"),
        LogEbin = filename:join(code:lib_dir(necto_log), "ebin"),
        AppEbin = filename:absname(filename:join(code:lib_dir(opendsc), "ebin")),
        Eval =
            "case necto_alarm_disk_service:start(os:getenv(\"F5_TEST_HISTORY\")) "
            "of {error,R}->io:format(standard_error,\"~p~n\",[R]),halt(1) end.",
        Args = [
            "--user",
            "--quiet",
            "--collect",
            "--unit=" ++ Unit,
            "--property=KillMode=control-group",
            "--property=Restart=on-failure",
            "--property=TimeoutStopSec=0.25s",
            "--setenv=F5_TEST_HISTORY=" ++ History,
            "--setenv=F5_TEST_DISK_COMMAND=" ++ Script,
            "--setenv=F5_TEST_CHILD_PID=" ++ PidFile,
            os:find_executable("erl"),
            "-noshell",
            "-pa",
            AppEbin,
            "-pa",
            BeamDir,
            "-pa",
            LogEbin,
            "-eval",
            Eval
        ],
        ?assertEqual({0, <<>>}, run_systemd("systemd-run", Args)),
        try
            await_probe(Lock, 300),
            {0, MainText} = run_systemd(
                "systemctl", ["--user", "show", "--property=MainPID", "--value", Unit ++ ".service"]
            ),
            Main = binary_to_integer(string:trim(MainText)),
            ?assert(Main > 1),
            Parent = self(),
            spawn(fun() ->
                Parent ! {sample_result, necto_alarm_disk_client:request(Lock, sample, 5000)}
            end),
            Child = await_pid_file(PidFile, 300),
            ?assert(filelib:is_dir(filename:join("/proc", integer_to_list(Child)))),
            ?assertEqual(
                {0, <<>>},
                run_systemd("/bin/kill", ["-KILL", integer_to_list(Main)])
            ),
            receive
                {sample_result, {error, _}} -> ok;
                {sample_result, Other} -> error({unexpected_sample_result, Other})
            after 6000 -> error(sample_did_not_return)
            end,
            await_pid_exit(Child, 500),
            await_probe(Lock, 500)
        after
            case run_systemd("systemctl", ["--user", "stop", Unit ++ ".service"]) of
                {0, _} -> ok;
                {5, _} -> ok;
                StopError -> error({service_stop_failed, StopError})
            end,
            delete_if_present(Path),
            delete_if_present(PidFile),
            ok = file:delete(Script)
        end
    end).

await_probe(_, 0) ->
    error(service_not_ready);
await_probe(Lock, N) ->
    Deadline = erlang:monotonic_time(millisecond) + N * 20,
    await_probe_until(Lock, Deadline, not_started).

await_probe_until(Lock, Deadline, LastError) ->
    Remaining = Deadline - erlang:monotonic_time(millisecond),
    case Remaining > 0 of
        false ->
            error({service_not_ready, LastError});
        true ->
            case necto_alarm_disk_client:request(Lock, probe, Remaining) of
                {ok, <<>>} ->
                    ok;
                {error, Reason} ->
                    timer:sleep(min(20, Remaining)),
                    await_probe_until(Lock, Deadline, Reason)
            end
    end.

await_pid_file(_, 0) ->
    error(sample_not_started);
await_pid_file(Path, N) ->
    case file:read_file(Path) of
        {ok, Text} ->
            try
                binary_to_integer(string:trim(Text))
            catch
                error:badarg ->
                    timer:sleep(10),
                    await_pid_file(Path, N - 1)
            end;
        {error, enoent} ->
            timer:sleep(10),
            await_pid_file(Path, N - 1)
    end.

await_pid_exit(Pid, 0) ->
    error({sample_not_reaped, Pid});
await_pid_exit(Pid, N) ->
    case filelib:is_dir(filename:join("/proc", integer_to_list(Pid))) of
        false ->
            ok;
        true ->
            timer:sleep(10),
            await_pid_exit(Pid, N - 1)
    end.

delete_if_present(Path) ->
    case file:delete(Path) of
        ok -> ok;
        {error, enoent} -> ok
    end.

systemd_service_accepts_authenticated_requests() ->
    opendsc_alarm_disk_test_support:with_lock(fun({History, Release}) ->
        {ok, Lock} = necto_alarm_disk_lock:prepare(History, Release),
        Unit = necto_alarm_disk_cgroup:unit_name(Lock),
        Path = filename:join(filename:dirname(Lock), ".opendsc-disk-sample.sock"),
        BeamDir = filename:join(code:lib_dir(necto_core), "ebin"),
        LogEbin = filename:join(code:lib_dir(necto_log), "ebin"),
        AppEbin = filename:absname(filename:join(code:lib_dir(opendsc), "ebin")),
        Eval =
            "case necto_alarm_disk_service:start(os:getenv(\"F5_TEST_HISTORY\")) "
            "of {error,R}->io:format(standard_error,\"~p~n\",[R]),halt(1) end.",
        Args = [
            "--user",
            "--quiet",
            "--collect",
            "--unit=" ++ Unit,
            "--property=KillMode=control-group",
            "--property=Restart=on-failure",
            "--property=TimeoutStopSec=0.25s",
            "--setenv=F5_TEST_HISTORY=" ++ History,
            os:find_executable("erl"),
            "-noshell",
            "-pa",
            AppEbin,
            "-pa",
            BeamDir,
            "-pa",
            LogEbin,
            "-eval",
            Eval
        ],
        ?assertEqual({0, <<>>}, run_systemd("systemd-run", Args)),
        try
            await_socket(Path, 500),
            ?assertEqual(ok, necto_alarm_disk_command:check_runtime({History, Release})),
            {ok, CommandOutput} = necto_alarm_disk_command:sample(5000, {History, Release}),
            ?assertMatch({ok, [_ | _]}, necto_alarm_disk:parse_df(CommandOutput)),
            {ok, Started} = application:ensure_all_started(os_mon),
            try
                ?assertMatch(
                    {ok, _}, necto_alarm_disk_snapshot:sample(5000, {History, Release})
                )
            after
                case lists:member(os_mon, Started) of
                    true -> ok = application:stop(os_mon);
                    false -> ok
                end
            end,
            ?assertEqual({ok, <<>>}, necto_alarm_disk_client:request(Lock, probe, 5000)),
            {ok, Output} = necto_alarm_disk_client:request(Lock, sample, 5000),
            ?assertMatch({ok, [_ | _]}, necto_alarm_disk:parse_df(Output))
        after
            case run_systemd("systemctl", ["--user", "stop", Unit ++ ".service"]) of
                {0, _} -> ok;
                {5, _} -> ok;
                StopError -> error({service_stop_failed, StopError})
            end,
            case file:delete(Path) of
                ok -> ok;
                {error, enoent} -> ok
            end
        end
    end).

await_socket(_, 0) ->
    error(service_not_ready);
await_socket(Path, N) ->
    case file:read_link_info(Path) of
        {ok, _} ->
            ok;
        _ ->
            timer:sleep(10),
            await_socket(Path, N - 1)
    end.

run_systemd(Command, Args) ->
    Port = open_port(
        {spawn_executable, os:find_executable(Command)},
        [{args, Args}, binary, exit_status, stderr_to_stdout]
    ),
    collect(Port, <<>>).

collect(Port, Output) ->
    receive
        {Port, {data, Data}} -> collect(Port, <<Output/binary, Data/binary>>);
        {Port, {exit_status, Status}} -> {Status, Output}
    after 10000 -> error(systemd_command_timeout)
    end.

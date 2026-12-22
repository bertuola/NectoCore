-module(opendsc_alarm_disk_command_tests).
-include_lib("eunit/include/eunit.hrl").

gnu_timeout_version_validation_test() ->
    ?assertEqual(
        ok,
        necto_alarm_disk_command:validate_timeout_version(
            <<"timeout (GNU coreutils) 9.4\nCopyright\n">>
        )
    ),
    ?assertEqual(
        {error, unsupported_timeout},
        necto_alarm_disk_command:validate_timeout_version(<<"BusyBox timeout\n">>)
    ),
    ?assertEqual(
        {error, unsupported_timeout},
        necto_alarm_disk_command:validate_timeout_version(<<"timeout (GNU coreutils) fake\n">>)
    ).

gnu_prefixed_timeout_is_preferred_test() ->
    Root = filename:join(
        "/tmp",
        "opendsc-gnu-timeout-" ++ binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(8)))
    ),
    ok = file:make_dir(Root),
    GnuTimeout = filename:join(Root, "gnutimeout"),
    OtherTimeout = filename:join(Root, "timeout"),
    ok = file:make_symlink(gnu_timeout(), GnuTimeout),
    ok = file:write_file(OtherTimeout, <<"#!/bin/sh\nprintf 'not GNU\\n'\n">>),
    ok = file:change_mode(OtherTimeout, 8#700),
    OldPath = os:getenv("PATH"),
    true = os:putenv("PATH", Root),
    try
        ?assertEqual(
            {ok, <<"ok">>},
            necto_alarm_disk_command:run("/bin/sh", ["-c", "printf ok"], 1000, undefined)
        )
    after
        true = os:putenv("PATH", OldPath),
        ok = file:delete(OtherTimeout),
        ok = file:delete(GnuTimeout),
        ok = file:del_dir(Root)
    end.

unsupported_platform_test_() ->
    case os:type() of
        {unix, linux} ->
            [];
        _ ->
            fun() ->
                ?assertEqual(
                    {error, unsupported_platform},
                    necto_alarm_disk_command:sample(1000, {"history", "release"})
                ),
                ?assertEqual(
                    {error, unsupported_platform},
                    necto_alarm_disk_command:check_runtime({"history", "release"})
                )
            end
    end.

linux_command_supervision_test_() ->
    case os:type() of
        {unix, linux} ->
            [
                {timeout, 15, fun command_supervision/0},
                {timeout, 15, fun supervisor_death/0},
                {timeout, 15, fun lock_survives_guard_death/0},
                {timeout, 15, fun lock_survives_vm_exit/0},
                {timeout, 15, fun lock_survives_timeout_and_guard_death/0},
                {timeout, 15, fun flock_dependency_failures/0},
                {timeout, 15, fun head_dependency_failures/0},
                {timeout, 15, fun bounded_wrapper/0},
                {timeout, 15, fun wrapped_process_group_cleanup/0},
                {timeout, 15, fun wrapped_mailbox_bound/0}
            ];
        _ ->
            []
    end.

command_supervision() ->
    ?assertEqual(
        {ok, <<"ok">>},
        necto_alarm_disk_command:run("/bin/sh", ["-c", "printf ok"], 1000, undefined)
    ),
    Parent = self(),
    {Caller, Monitor} = spawn_monitor(fun() ->
        necto_alarm_disk_command:run(
            "/bin/sh", ["-c", "trap '' TERM; while :; do :; done"], 2000, Parent
        )
    end),
    {Supervisor, Child} =
        receive
            {disk_command_started, OsPid} -> {OsPid, child(OsPid, 100)}
        after 1000 ->
            error(command_not_started)
        end,
    exit(Caller, kill),
    receive
        {'DOWN', Monitor, process, Caller, killed} -> ok
    after 1000 -> error(caller_alive)
    end,
    lists:foreach(
        fun(_) ->
            ?assertEqual(
                {error, command_busy},
                necto_alarm_disk_command:run("/bin/sh", ["-c", "exit 0"], 300, undefined)
            )
        end,
        lists:seq(1, 10)
    ),
    await_idle(300),
    ?assertNot(alive(Supervisor)),
    ?assertNot(alive(Child)),
    ?assertEqual(
        {ok, <<"ok">>},
        necto_alarm_disk_command:run("/bin/sh", ["-c", "printf ok"], 1000, undefined)
    ),
    ?assertEqual(
        {error, command_failed},
        necto_alarm_disk_command:run("/bin/sh", ["-c", "exit 17"], 1000, undefined)
    ),
    ?assertEqual(
        {error, output_too_large},
        necto_alarm_disk_command:run(
            "/usr/bin/head", ["-c", "1048577", "/dev/zero"], 2000, undefined
        )
    ).

child(_, 0) ->
    error(no_child);
child(Pid, N) ->
    Path = io_lib:format("/proc/~B/task/~B/children", [Pid, Pid]),
    case file:read_file(Path) of
        {ok, Text} ->
            case string:tokens(binary_to_list(Text), " \n") of
                [First | _] ->
                    list_to_integer(First);
                [] ->
                    timer:sleep(10),
                    child(Pid, N - 1)
            end;
        Error ->
            error({read_children, Error})
    end.

await_idle(0) ->
    error(command_not_reaped);
await_idle(N) ->
    case whereis(opendsc_alarm_disk_command_flight) of
        undefined ->
            ok;
        _ ->
            timer:sleep(10),
            await_idle(N - 1)
    end.

alive(Pid) -> filelib:is_dir(filename:join("/proc", integer_to_list(Pid))).

lock_survives_guard_death() ->
    Root = filename:join(
        "/tmp", "opendsc-disk-command-test-" ++ integer_to_list(erlang:unique_integer([positive]))
    ),
    ok = file:make_dir(Root),
    ok = file:change_mode(Root, 8#700),
    History = filename:join(Root, "history"),
    {ok, Lock} = necto_alarm_disk_lock:prepare(History, code:root_dir()),
    Parent = self(),
    try
        _Caller = spawn(fun() ->
            Parent !
                {guard_result,
                    necto_alarm_disk_command:run_locked(
                        Lock, "/bin/sleep", ["2"], 4000, Parent
                    )}
        end),
        Supervisor =
            receive
                {disk_command_started, Pid} -> Pid;
                {guard_result, Result} -> error({start_failed, Result})
            after 2000 -> error(no_start)
            end,
        Child = child(Supervisor, 100),
        Guard = whereis(opendsc_alarm_disk_command_flight),
        Ref = monitor(process, Guard),
        exit(Guard, kill),
        receive
            {'DOWN', Ref, process, Guard, killed} -> ok
        after 1000 -> error(guard_alive)
        end,
        receive
            {guard_result, {error, command_failed}} -> ok
        after 1000 -> error(no_guard_result)
        end,
        ?assert(alive(Child)),
        lists:foreach(
            fun(_) ->
                ?assertEqual(
                    {error, command_busy},
                    necto_alarm_disk_command:run_locked(
                        Lock, "/bin/true", [], 1000, undefined
                    )
                )
            end,
            lists:seq(1, 3)
        ),
        await_process_exit(Child, 500),
        ?assertEqual(
            {ok, <<>>},
            necto_alarm_disk_command:run_locked(Lock, "/bin/true", [], 1000, undefined)
        )
    after
        timer:sleep(2200),
        ok = file:delete(Lock),
        ok = file:del_dir(Root)
    end.

await_process_exit(Pid, 0) ->
    error({command_not_reaped, Pid, file:read_file(io_lib:format("/proc/~B/stat", [Pid]))});
await_process_exit(Pid, N) ->
    case alive(Pid) of
        false ->
            ok;
        true ->
            timer:sleep(10),
            await_process_exit(Pid, N - 1)
    end.

lock_survives_vm_exit() ->
    opendsc_alarm_disk_test_support:with_lock(fun({History, Release}) ->
        {ok, Lock} = necto_alarm_disk_lock:prepare(History, Release),
        Erl = os:find_executable("erl"),
        BeamDir = code:lib_dir(opendsc) ++ "/ebin", CoreEbin = code:lib_dir(necto_core) ++ "/ebin",
        LogEbin = code:lib_dir(necto_log) ++ "/ebin",
        Eval =
            "Parent=self(), Lock=os:getenv(\"F5_TEST_LOCK\"), "
            "spawn(fun()->necto_alarm_disk_command:run_wrapped("
            "Lock,\"/bin/sleep\",[\"3\"],5000,Parent) end), "
            "P=receive {disk_command_started,X}->X after 2000->error(no_command) end, "
            "Wait=fun F(0)->error(no_child); F(N)->"
            "case file:read_file(io_lib:format(\"/proc/~B/task/~B/children\",[P,P])) of "
            "{ok,<<>>}->timer:sleep(10),F(N-1); "
            "{ok,B}->case string:tokens(binary_to_list(B),\" \\n\") of "
            "[]->timer:sleep(10),F(N-1); [C|_]->list_to_integer(C) end; "
            "_->timer:sleep(10),F(N-1) end end, "
            "Child=Wait(100), io:format(\"~B~n\",[Child]), "
            "erlang:halt(0,[{flush,false}]).",
        Port = open_port(
            {spawn_executable, Erl},
            [
                {args, ["-noshell", "-pa", BeamDir, "-pa", CoreEbin, "-pa", LogEbin, "-eval", Eval]},
                {env, [{"F5_TEST_LOCK", Lock}]},
                binary,
                exit_status
            ]
        ),
        Output = collect_vm_output(Port, <<>>),
        Child = list_to_integer(string:trim(binary_to_list(Output))),
        try
            ?assert(alive(Child)),
            lists:foreach(
                fun(_) ->
                    ?assertEqual(
                        {error, command_busy},
                        necto_alarm_disk_command:run_wrapped(
                            Lock, "/bin/true", [], 1000, undefined
                        )
                    )
                end,
                lists:seq(1, 3)
            ),
            await_process_exit(Child, 500),
            ?assertEqual(
                {ok, <<>>},
                necto_alarm_disk_command:run_wrapped(Lock, "/bin/true", [], 1000, undefined)
            )
        after
            await_process_exit(Child, 500)
        end
    end).

lock_survives_timeout_and_guard_death() ->
    opendsc_alarm_disk_test_support:with_lock(fun({History, Release}) ->
        {ok, Lock} = necto_alarm_disk_lock:prepare(History, Release),
        Parent = self(),
        spawn(fun() ->
            Parent !
                {guard_result,
                    necto_alarm_disk_command:run_wrapped(
                        Lock, "/bin/sleep", ["3"], 5000, Parent
                    )}
        end),
        Supervisor =
            receive
                {disk_command_started, Pid} -> Pid
            after 2000 -> error(no_start)
            end,
        Child = child(Supervisor, 100),
        Processes = await_tree(Supervisor, 100),
        try
            Kill = open_port(
                {spawn_executable, "/bin/kill"},
                [{args, ["-KILL", integer_to_list(Supervisor)]}, exit_status]
            ),
            receive
                {Kill, {exit_status, 0}} -> ok;
                {Kill, {exit_status, Status}} -> error({signal_failed, Status})
            after 1000 -> error(signal_timeout)
            end,
            ?assert(alive(Child)),
            ?assert(lists:any(fun(Pid) -> comm(Pid) =:= <<"sleep\n">> end, Processes)),
            Guard = whereis(opendsc_alarm_disk_command_flight),
            Ref = monitor(process, Guard),
            exit(Guard, kill),
            receive
                {'DOWN', Ref, process, Guard, killed} -> ok
            after 1000 -> error(guard_alive)
            end,
            receive
                {guard_result, {error, command_failed}} -> ok
            after 1000 -> error(no_guard_result)
            end,
            ?assertEqual(
                {error, command_busy},
                necto_alarm_disk_command:run_wrapped(Lock, "/bin/true", [], 1000, undefined)
            ),
            await_process_exit(Child, 500)
        after
            await_process_exit(Child, 500)
        end
    end).

flock_dependency_failures() ->
    Root = filename:join(
        "/tmp",
        "opendsc-flock-version-test-" ++
            binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(8)))
    ),
    ok = file:make_dir(Root),
    Timeout = filename:join(Root, "timeout"),
    Flock = filename:join(Root, "flock"),
    ok = file:make_symlink(gnu_timeout(), Timeout),
    OldPath = os:getenv("PATH"),
    true = os:putenv("PATH", Root),
    try
        ?assertEqual(
            {error, flock_unavailable},
            necto_alarm_disk_command:run_locked("/unused", "/bin/true", [], 1000, undefined)
        ),
        ok = file:write_file(Flock, <<"#!/bin/sh\nprintf 'not util-linux\\n'\n">>),
        ok = file:change_mode(Flock, 8#700),
        ?assertEqual(
            {error, unsupported_flock},
            necto_alarm_disk_command:run_locked("/unused", "/bin/true", [], 1000, undefined)
        )
    after
        true = os:putenv("PATH", OldPath),
        ok = file:delete(Flock),
        ok = file:delete(Timeout),
        ok = file:del_dir(Root)
    end.

head_dependency_failures() ->
    Root = filename:join(
        "/tmp",
        "opendsc-head-version-test-" ++
            binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(8)))
    ),
    ok = file:make_dir(Root),
    Timeout = filename:join(Root, "timeout"),
    Flock = filename:join(Root, "flock"),
    Head = filename:join(Root, "head"),
    ok = file:make_symlink(gnu_timeout(), Timeout),
    ok = file:make_symlink("/usr/bin/flock", Flock),
    OldPath = os:getenv("PATH"),
    true = os:putenv("PATH", Root),
    try
        ?assertEqual(
            {error, head_unavailable},
            necto_alarm_disk_command:run_wrapped("/unused", "/bin/true", [], 1000, undefined)
        ),
        ok = file:write_file(Head, <<"#!/bin/sh\nprintf 'not GNU head\\n'\n">>),
        ok = file:change_mode(Head, 8#700),
        ?assertEqual(
            {error, unsupported_head},
            necto_alarm_disk_command:run_wrapped("/unused", "/bin/true", [], 1000, undefined)
        )
    after
        true = os:putenv("PATH", OldPath),
        ok = file:delete(Head),
        ok = file:delete(Flock),
        ok = file:delete(Timeout),
        ok = file:del_dir(Root)
    end.

gnu_timeout() ->
    case os:find_executable("gnutimeout") of
        false -> os:find_executable("timeout");
        Executable -> Executable
    end.

bounded_wrapper() ->
    opendsc_alarm_disk_test_support:with_lock(fun({History, Release}) ->
        {ok, Lock} = necto_alarm_disk_lock:prepare(History, Release),
        ?assertEqual(
            {ok, <<"ok">>},
            necto_alarm_disk_command:run_wrapped(
                Lock, "/bin/sh", ["-c", "printf ok"], 2000, undefined
            )
        ),
        ?assertEqual(
            {error, command_failed},
            necto_alarm_disk_command:run_wrapped(
                Lock, "/bin/sh", ["-c", "printf partial; exit 17"], 2000, undefined
            )
        ),
        ?assertEqual(
            {error, output_too_large},
            necto_alarm_disk_command:run_wrapped(
                Lock, "/usr/bin/head", ["-c", "8388608", "/dev/zero"], 3000, undefined
            )
        )
    end).

wrapped_process_group_cleanup() ->
    opendsc_alarm_disk_test_support:with_lock(fun({History, Release}) ->
        {ok, Lock} = necto_alarm_disk_lock:prepare(History, Release),
        Parent = self(),
        spawn(fun() ->
            Parent !
                {wrapped_result,
                    necto_alarm_disk_command:run_wrapped(
                        Lock,
                        "/bin/sh",
                        ["-c", "trap '' TERM; exec /bin/sleep 20"],
                        1000,
                        Parent
                    )}
        end),
        Supervisor =
            receive
                {disk_command_started, Pid} -> Pid
            after 2000 -> error(no_start)
            end,
        Processes = await_tree(Supervisor, 100),
        ?assert(lists:any(fun(Pid) -> comm(Pid) =:= <<"sleep\n">> end, Processes)),
        ?assert(lists:any(fun is_head/1, Processes)),
        receive
            {wrapped_result, {error, command_timeout}} -> ok
        after 2000 -> error(no_timeout)
        end,
        await_idle(500),
        lists:foreach(fun(Pid) -> await_process_exit(Pid, 500) end, Processes),
        ?assertEqual(
            {ok, <<>>},
            necto_alarm_disk_command:run_wrapped(Lock, "/bin/true", [], 1000, undefined)
        )
    end).

await_tree(_, 0) ->
    error(wrapper_processes_not_started);
await_tree(Pid, N) ->
    Pids = descendants(Pid),
    case
        lists:any(fun(P) -> comm(P) =:= <<"sleep\n">> end, Pids) andalso
            lists:any(fun is_head/1, Pids)
    of
        true ->
            [Pid | Pids];
        false ->
            timer:sleep(5),
            await_tree(Pid, N - 1)
    end.

is_head(Pid) ->
    lists:member(comm(Pid), [<<"head\n">>, <<"gnuhead\n">>]).

descendants(Pid) ->
    Path = io_lib:format("/proc/~B/task/~B/children", [Pid, Pid]),
    case file:read_file(Path) of
        {ok, Bytes} ->
            Children = [list_to_integer(P) || P <- string:tokens(binary_to_list(Bytes), " \n")],
            Children ++ lists:flatmap(fun descendants/1, Children);
        _ ->
            []
    end.

comm(Pid) ->
    case file:read_file(io_lib:format("/proc/~B/comm", [Pid])) of
        {ok, Value} -> Value;
        _ -> <<>>
    end.

wrapped_mailbox_bound() ->
    opendsc_alarm_disk_test_support:with_lock(fun({History, Release}) ->
        {ok, Lock} = necto_alarm_disk_lock:prepare(History, Release),
        Parent = self(),
        spawn(fun() ->
            Parent !
                {wrapped_result,
                    necto_alarm_disk_command:run_wrapped(
                        Lock,
                        "/bin/sh",
                        ["-c", "sleep 0.2; exec /usr/bin/head -c 8388608 /dev/zero"],
                        3000,
                        Parent
                    )}
        end),
        receive
            {disk_command_started, _} -> ok
        after 2000 -> error(no_start)
        end,
        Guard = whereis(opendsc_alarm_disk_command_flight),
        true = erlang:suspend_process(Guard),
        try
            timer:sleep(1000),
            {messages, Messages} = process_info(Guard, messages),
            Bytes = lists:sum([byte_size(Data) || {_, {data, Data}} <- Messages]),
            ?assert(Bytes > 1048576),
            ?assert(Bytes =< 1048577)
        after
            true = erlang:resume_process(Guard)
        end,
        receive
            {wrapped_result, {error, output_too_large}} -> ok
        after 3000 -> error(no_output_limit)
        end
    end).

-ifdef(F5_TRANSIENT_SAMPLER_TESTS).
managed_service() ->
    opendsc_alarm_disk_test_support:with_lock(fun({History, Release}) ->
        {ok, Lock} = necto_alarm_disk_lock:prepare(History, Release),
        ?assertEqual(
            {ok, <<"ok">>},
            necto_alarm_disk_command:run_managed(
                Lock, "/bin/sh", ["-c", "printf ok"], 4000, undefined
            )
        ),
        ?assertEqual(
            {error, command_failed},
            necto_alarm_disk_command:run_managed(
                Lock, "/bin/sh", ["-c", "printf partial; exit 17"], 4000, undefined
            )
        ),
        ?assertEqual(
            {error, output_too_large},
            necto_alarm_disk_command:run_managed(
                Lock, "/usr/bin/head", ["-c", "8388608", "/dev/zero"], 4000, undefined
            )
        )
    end).

managed_service_main_death() ->
    opendsc_alarm_disk_test_support:with_lock(fun({History, Release}) ->
        {ok, Lock} = necto_alarm_disk_lock:prepare(History, Release),
        Parent = self(),
        spawn(fun() ->
            Parent !
                {managed_result,
                    necto_alarm_disk_command:run_managed(
                        Lock, "/bin/sleep", ["20"], 5000, Parent
                    )}
        end),
        Unit =
            receive
                {disk_service_started, Name} -> Name
            after 2000 -> error(no_service)
            end,
        Processes = await_service_tree(Unit, 200),
        [Main] = [Pid || Pid <- Processes, comm(Pid) =:= <<"timeout\n">>],
        Kill = open_port(
            {spawn_executable, "/bin/kill"},
            [{args, ["-KILL", integer_to_list(Main)]}, exit_status]
        ),
        receive
            {Kill, {exit_status, 0}} -> ok;
            {Kill, {exit_status, Status}} -> error({signal_failed, Status})
        after 1000 -> error(signal_timeout)
        end,
        receive
            {managed_result, {error, systemd_service_failed}} -> ok
        after 5000 -> error(no_service_failure)
        end,
        lists:foreach(fun(Pid) -> await_process_exit(Pid, 500) end, Processes),
        ?assertEqual(
            {ok, <<>>},
            necto_alarm_disk_command:run_managed(Lock, "/bin/true", [], 3000, undefined)
        )
    end).

managed_client_supervisor_death() ->
    opendsc_alarm_disk_test_support:with_lock(fun({History, Release}) ->
        {ok, Lock} = necto_alarm_disk_lock:prepare(History, Release),
        Parent = self(),
        flush_command_started(),
        spawn(fun() ->
            Parent !
                {managed_result,
                    necto_alarm_disk_command:run_managed(
                        Lock, "/bin/sleep", ["20"], 3000, Parent
                    )}
        end),
        Unit =
            receive
                {disk_service_started, Name} -> Name
            after 2000 -> error(no_service)
            end,
        Supervisor =
            receive
                {disk_command_started, OsPid} -> OsPid
            after 2000 -> error(no_client_supervisor)
            end,
        Client = child(Supervisor, 100),
        Processes = await_service_tree(Unit, 200),
        try
            Kill = open_port(
                {spawn_executable, "/bin/kill"},
                [{args, ["-KILL", integer_to_list(Supervisor)]}, exit_status]
            ),
            receive
                {Kill, {exit_status, 0}} -> ok;
                {Kill, {exit_status, Status}} -> error({signal_failed, Status})
            after 1000 -> error(signal_timeout)
            end,
            ?assertEqual(
                {error, command_busy},
                necto_alarm_disk_command:run_managed(Lock, "/bin/true", [], 500, undefined)
            ),
            receive
                {managed_result, {error, command_timeout}} -> ok
            after 4000 -> error(no_timeout)
            end,
            lists:foreach(fun(Pid) -> await_process_exit(Pid, 600) end, Processes),
            await_process_exit(Client, 600),
            await_idle(600),
            ?assertEqual(
                {ok, <<>>},
                necto_alarm_disk_command:run_managed(Lock, "/bin/true", [], 3000, undefined)
            )
        after
            lists:foreach(fun(Pid) -> await_process_exit(Pid, 600) end, Processes),
            await_idle(600)
        end
    end).

managed_caller_and_guard_death() ->
    opendsc_alarm_disk_test_support:with_lock(fun({History, Release}) ->
        {ok, Lock} = necto_alarm_disk_lock:prepare(History, Release),
        flush_command_started(),
        Parent = self(),
        {Caller, CallerRef} = spawn_monitor(fun() ->
            necto_alarm_disk_command:run_managed(Lock, "/bin/sleep", ["20"], 3000, Parent)
        end),
        Unit =
            receive
                {disk_service_started, Name} -> Name
            after 2000 -> error(no_service)
            end,
        ClientSupervisor =
            receive
                {disk_command_started, OsPid} -> OsPid
            after 2000 -> error(no_client)
            end,
        Client = child(ClientSupervisor, 100),
        Processes = await_service_tree(Unit, 200),
        try
            exit(Caller, kill),
            receive
                {'DOWN', CallerRef, process, Caller, killed} -> ok
            after 1000 -> error(caller_alive)
            end,
            Guard = whereis(opendsc_alarm_disk_command_flight),
            GuardRef = monitor(process, Guard),
            exit(Guard, kill),
            receive
                {'DOWN', GuardRef, process, Guard, killed} -> ok
            after 1000 -> error(guard_alive)
            end,
            ?assertEqual(
                {error, systemd_service_failed},
                necto_alarm_disk_command:run_managed(Lock, "/bin/true", [], 2000, undefined)
            ),
            lists:foreach(fun(Pid) -> await_process_exit(Pid, 600) end, Processes),
            await_process_exit(Client, 600),
            await_process_exit(ClientSupervisor, 600),
            ?assertEqual(
                {ok, <<>>},
                necto_alarm_disk_command:run_managed(Lock, "/bin/true", [], 3000, undefined)
            )
        after
            lists:foreach(fun(Pid) -> await_process_exit(Pid, 600) end, Processes)
        end
    end).

flush_command_started() ->
    receive
        {disk_command_started, _} -> flush_command_started()
    after 0 ->
        ok
    end.

await_service_tree(_, 0) ->
    error(service_processes_not_started);
await_service_tree(Unit, N) ->
    Port = open_port(
        {spawn_executable, "/usr/bin/systemctl"},
        [
            {args, ["--user", "show", "--property=ControlGroup", "--value", Unit ++ ".service"]},
            binary,
            exit_status
        ]
    ),
    Output = collect_vm_output(Port, <<>>),
    Group = string:trim(binary_to_list(Output)),
    Processes =
        case Group of
            [] ->
                [];
            _ ->
                Path = filename:join(
                    ["/sys/fs/cgroup", string:trim(Group, leading, "/"), "cgroup.procs"]
                ),
                case file:read_file(Path) of
                    {ok, Bytes} ->
                        [list_to_integer(P) || P <- string:tokens(binary_to_list(Bytes), " \n")];
                    _ ->
                        []
                end
        end,
    case
        lists:any(fun(Pid) -> comm(Pid) =:= <<"sleep\n">> end, Processes) andalso
            lists:any(fun(Pid) -> comm(Pid) =:= <<"head\n">> end, Processes) andalso
            lists:any(fun(Pid) -> comm(Pid) =:= <<"timeout\n">> end, Processes)
    of
        true ->
            Processes;
        false ->
            timer:sleep(10),
            await_service_tree(Unit, N - 1)
    end.

managed_vm_exit() ->
    opendsc_alarm_disk_test_support:with_lock(fun({History, Release}) ->
        {ok, Lock} = necto_alarm_disk_lock:prepare(History, Release),
        Erl = os:find_executable("erl"),
        BeamDir = code:lib_dir(opendsc) ++ "/ebin", CoreEbin = code:lib_dir(necto_core) ++ "/ebin",
        LogEbin = code:lib_dir(necto_log) ++ "/ebin",
        Eval =
            "Parent=self(), Lock=os:getenv(\"F5_TEST_LOCK\"), "
            "spawn(fun()->necto_alarm_disk_command:run_managed("
            "Lock,\"/bin/sleep\",[\"20\"],5000,Parent) end), "
            "U=receive {disk_service_started,X}->X after 3000->error(no_service) end, "
            "io:format(\"~s~n\",[U]), io:get_line(\"\"), "
            "erlang:halt(0,[{flush,false}]).",
        Port = open_port(
            {spawn_executable, Erl},
            [
                {args, ["-noshell", "-pa", BeamDir, "-pa", CoreEbin, "-pa", LogEbin, "-eval", Eval]},
                {env, [{"F5_TEST_LOCK", Lock}]},
                binary,
                exit_status
            ]
        ),
        Unit = receive_unit(Port, <<>>),
        Processes = await_service_tree(Unit, 200),
        try
            true = erlang:port_command(Port, <<"exit\n">>),
            ?assertEqual(<<>>, collect_vm_output(Port, <<>>)),
            ?assertEqual(
                {error, systemd_service_failed},
                necto_alarm_disk_command:run_managed(Lock, "/bin/true", [], 3000, undefined)
            ),
            lists:foreach(fun(Pid) -> await_process_exit(Pid, 700) end, Processes),
            ?assertEqual(
                {ok, <<>>},
                necto_alarm_disk_command:run_managed(Lock, "/bin/true", [], 3000, undefined)
            )
        after
            lists:foreach(fun(Pid) -> await_process_exit(Pid, 700) end, Processes)
        end
    end).

unavailable_user_manager() ->
    opendsc_alarm_disk_test_support:with_lock(fun({History, Release}) ->
        {ok, Lock} = necto_alarm_disk_lock:prepare(History, Release),
        Marker = filename:join(filename:dirname(History), "unexpected-sample"),
        Previous = os:getenv("DBUS_SESSION_BUS_ADDRESS"),
        true = os:putenv("DBUS_SESSION_BUS_ADDRESS", "unix:path=/nonexistent/opendsc-test-bus"),
        try
            ?assertEqual(
                {error, systemd_service_failed},
                necto_alarm_disk_command:run_managed(
                    Lock, "/usr/bin/touch", [Marker], 3000, undefined
                )
            ),
            ?assertNot(filelib:is_regular(Marker))
        after
            case Previous of
                false -> true = os:unsetenv("DBUS_SESSION_BUS_ADDRESS");
                _ -> true = os:putenv("DBUS_SESSION_BUS_ADDRESS", Previous)
            end
        end
    end).

unresponsive_submission_client() ->
    opendsc_alarm_disk_test_support:with_lock(fun({History, Release}) ->
        {ok, Lock} = necto_alarm_disk_lock:prepare(History, Release),
        Root = filename:dirname(History),
        Bin = filename:join(Root, "bin"),
        ok = file:make_dir(Bin),
        Timeout = filename:join(Bin, "timeout"),
        Flock = filename:join(Bin, "flock"),
        Head = filename:join(Bin, "head"),
        Systemd = filename:join(Bin, "systemd-run"),
        ok = file:make_symlink("/usr/bin/timeout", Timeout),
        ok = file:make_symlink("/usr/bin/flock", Flock),
        ok = file:make_symlink("/usr/bin/head", Head),
        ok = file:write_file(Systemd, <<"#!/bin/sh\ntrap '' TERM\nexec /bin/sleep 20\n">>),
        ok = file:change_mode(Systemd, 8#700),
        OldPath = os:getenv("PATH"),
        true = os:putenv("PATH", Bin),
        Parent = self(),
        try
            flush_command_started(),
            spawn(fun() ->
                Parent !
                    {submission_result,
                        necto_alarm_disk_command:run_managed(
                            Lock, "/bin/true", [], 1000, Parent
                        )}
            end),
            Supervisor =
                receive
                    {disk_command_started, OsPid} -> OsPid
                after 2000 -> error(no_client_supervisor)
                end,
            Client = child(Supervisor, 100),
            receive
                {submission_result, {error, command_timeout}} -> ok
            after 2000 -> error(no_submission_timeout)
            end,
            ?assert(alive(Client)),
            ?assertEqual(
                {error, command_busy},
                necto_alarm_disk_command:run_managed(Lock, "/bin/true", [], 500, undefined)
            ),
            await_idle(600),
            ?assertNot(alive(Client)),
            ?assertNot(alive(Supervisor)),
            true = os:putenv("PATH", OldPath),
            ?assertEqual(
                {ok, <<>>},
                necto_alarm_disk_command:run_managed(Lock, "/bin/true", [], 3000, undefined)
            )
        after
            true = os:putenv("PATH", OldPath),
            await_idle(600),
            ok = file:delete(Systemd),
            ok = file:delete(Head),
            ok = file:delete(Flock),
            ok = file:delete(Timeout),
            ok = file:del_dir(Bin)
        end
    end).

submission_supervisor_dies_before_service() ->
    opendsc_alarm_disk_test_support:with_lock(fun({History, Release}) ->
        {ok, Lock} = necto_alarm_disk_lock:prepare(History, Release),
        Root = filename:dirname(History),
        Bin = filename:join(Root, "bin"),
        ok = file:make_dir(Bin),
        Timeout = filename:join(Bin, "timeout"),
        Flock = filename:join(Bin, "flock"),
        Head = filename:join(Bin, "head"),
        Systemd = filename:join(Bin, "systemd-run"),
        ok = file:make_symlink("/usr/bin/timeout", Timeout),
        ok = file:make_symlink("/usr/bin/flock", Flock),
        ok = file:make_symlink("/usr/bin/head", Head),
        ok = file:write_file(Systemd, <<"#!/bin/sh\ntrap '' TERM\nexec /bin/sleep 20\n">>),
        ok = file:change_mode(Systemd, 8#700),
        OldPath = os:getenv("PATH"),
        true = os:putenv("PATH", Bin),
        Parent = self(),
        flush_command_started(),
        spawn(fun() ->
            Parent !
                {submission_result,
                    necto_alarm_disk_command:run_managed(
                        Lock, "/bin/true", [], 1000, Parent
                    )}
        end),
        Supervisor =
            receive
                {disk_command_started, OsPid} -> OsPid
            after 2000 -> error(no_client_supervisor)
            end,
        Client = child(Supervisor, 100),
        try
            Kill = open_port(
                {spawn_executable, "/bin/kill"},
                [{args, ["-KILL", integer_to_list(Supervisor)]}, exit_status]
            ),
            receive
                {Kill, {exit_status, 0}} -> ok;
                {Kill, {exit_status, Status}} -> error({signal_failed, Status})
            after 1000 -> error(signal_timeout)
            end,
            receive
                {submission_result, {error, command_timeout}} -> ok
            after 2000 -> error(no_submission_timeout)
            end,
            await_process_exit(Client, 400)
        after
            case alive(Client) of
                true ->
                    Stop = open_port(
                        {spawn_executable, "/bin/kill"},
                        [{args, ["-KILL", integer_to_list(Client)]}, exit_status]
                    ),
                    receive
                        {Stop, {exit_status, 0}} -> ok
                    after 1000 -> error(client_cleanup_failed)
                    end;
                false ->
                    ok
            end,
            await_idle(600),
            true = os:putenv("PATH", OldPath),
            ok = file:delete(Systemd),
            ok = file:delete(Head),
            ok = file:delete(Flock),
            ok = file:delete(Timeout),
            ok = file:del_dir(Bin)
        end
    end).

false_service_cgroup() ->
    opendsc_alarm_disk_test_support:with_lock(fun({History, Release}) ->
        {ok, Lock} = necto_alarm_disk_lock:prepare(History, Release),
        Root = filename:dirname(History),
        Bin = filename:join(Root, "bin"),
        ok = file:make_dir(Bin),
        Timeout = filename:join(Bin, "timeout"),
        Flock = filename:join(Bin, "flock"),
        Head = filename:join(Bin, "head"),
        Systemd = filename:join(Bin, "systemd-run"),
        Marker = filename:join(Root, "unexpected-sample"),
        ok = file:make_symlink("/usr/bin/timeout", Timeout),
        ok = file:make_symlink("/usr/bin/flock", Flock),
        ok = file:make_symlink("/usr/bin/head", Head),
        ok = file:write_file(
            Systemd,
            <<"#!/bin/sh\nwhile [ \"${1#--}\" != \"$1\" ]; do shift; done\nexec \"$@\"\n">>
        ),
        ok = file:change_mode(Systemd, 8#700),
        OldPath = os:getenv("PATH"),
        true = os:putenv("PATH", Bin),
        try
            ?assertEqual(
                {error, systemd_service_failed},
                necto_alarm_disk_command:run_managed(
                    Lock, "/usr/bin/touch", [Marker], 3000, undefined
                )
            ),
            ?assertNot(filelib:is_regular(Marker))
        after
            true = os:putenv("PATH", OldPath),
            ok = file:delete(Systemd),
            ok = file:delete(Head),
            ok = file:delete(Flock),
            ok = file:delete(Timeout),
            ok = file:del_dir(Bin)
        end
    end).

receive_unit(Port, Bytes) ->
    receive
        {Port, {data, Data}} ->
            Combined = <<Bytes/binary, Data/binary>>,
            case binary:split(Combined, <<"\n">>) of
                [Unit, <<>>] -> binary_to_list(Unit);
                [_] -> receive_unit(Port, Combined);
                _ -> error({unexpected_vm_output, Combined})
            end;
        {Port, {exit_status, Status}} ->
            error({vm_failed, Status, Bytes})
    after 5000 ->
        error(no_service_from_vm)
    end.
-endif.

collect_vm_output(Port, Output) ->
    receive
        {Port, {data, Data}} -> collect_vm_output(Port, <<Output/binary, Data/binary>>);
        {Port, {exit_status, 0}} -> Output;
        {Port, {exit_status, Status}} -> error({vm_failed, Status, Output})
    after 5000 ->
        error(vm_did_not_exit)
    end.

supervisor_death() ->
    Root = filename:absname(
        filename:join([
            "_build",
            "test",
            "f5-timeout-crash-" ++ integer_to_list(erlang:unique_integer([positive]))
        ])
    ),
    Executable = filename:join(Root, "gnutimeout"),
    Fixture = filename:join(["test", "fixtures", "f5-timeout-crash.sh"]),
    OldPath = os:getenv("PATH"),
    ok = filelib:ensure_dir(Executable),
    {ok, Script} = file:read_file(Fixture),
    ok = file:write_file(Executable, binary:replace(Script, <<"\r\n">>, <<"\n">>, [global])),
    ok = file:change_mode(Executable, 8#700),
    true = os:putenv("PATH", Root ++ ":" ++ OldPath),
    Parent = self(),
    try
        _Caller = spawn(fun() ->
            Parent ! {result, necto_alarm_disk_command:run("/bin/df", [], 400, Parent)}
        end),
        Supervisor =
            receive
                {disk_command_started, Pid} -> Pid;
                {result, Result} -> error({start_failed, Result})
            after 1000 -> error(no_start)
            end,
        Child = child(Supervisor, 100),
        receive
            {result, {error, command_timeout}} -> ok
        after 1000 -> error(no_timeout)
        end,
        ?assert(alive(Child)),
        ?assertEqual(
            {error, command_busy},
            necto_alarm_disk_command:run("/bin/df", [], 300, undefined)
        ),
        await_idle(400),
        ?assertNot(alive(Child))
    after
        true = os:putenv("PATH", OldPath),
        await_idle(400),
        ok = file:delete(Executable),
        ok = file:del_dir(Root)
    end.

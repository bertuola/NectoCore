-module(opendsc_alarm_disk_test_support).
-export([with_application/1, with_lock/1, with_service/1, start_ct_service/0, stop_ct_service/1]).

with_lock(Fun) ->
    with_application(fun() -> with_lock_loaded(Fun) end).

with_lock_loaded(Fun) ->
    Dir = filename:join(
        "/tmp",
        "opendsc-disk-context-" ++ binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16)))
    ),
    ok = file:make_dir(Dir),
    ok = file:change_mode(Dir, 8#700),
    History = filename:join(Dir, "history"),
    {ok, Lock} = necto_alarm_disk_lock:prepare(History, code:root_dir()),
    try
        Fun({History, code:root_dir()})
    after
        await_idle(opendsc_alarm_disk_snapshot_flight, 500),
        await_idle(opendsc_alarm_disk_command_flight, 500),
        ok = file:delete(Lock),
        ok = file:del_dir(Dir)
    end.

with_application(Fun) ->
    case application:load(opendsc) of
        ok ->
            try
                Fun()
            after
                ok = application:unload(opendsc)
            end;
        {error, {already_loaded, opendsc}} ->
            Fun();
        {error, Reason} ->
            error({test_application_load_failed, Reason})
    end.

with_service(Fun) ->
    with_lock(fun({History, Release}) ->
        {ok, Lock} = necto_alarm_disk_lock:prepare(History, Release),
        Unit = necto_alarm_disk_cgroup:unit_name(Lock),
        Socket = filename:join(filename:dirname(Lock), ".opendsc-disk-sample.sock"),
        start_service(History, Unit),
        try
            await_socket(Socket, 500),
            Fun({History, Release})
        after
            stop_service(Unit),
            delete_if_present(Socket)
        end
    end).

start_ct_service() ->
    PreviousHistory = application:get_env(opendsc, alarm_history_path),
    Dir = filename:join(
        "/tmp",
        "opendsc-ct-context-" ++ binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16)))
    ),
    ok = file:make_dir(Dir),
    ok = file:change_mode(Dir, 8#700),
    History = filename:join(Dir, "history"),
    StateDir = Dir ++ "-config",
    PreviousStateDir = application:get_env(opendsc, config_state_dir),
    Release = code:root_dir(),
    {ok, Lock} = necto_alarm_disk_lock:prepare(History, Release),
    Unit = necto_alarm_disk_cgroup:unit_name(Lock),
    Socket = filename:join(filename:dirname(Lock), ".opendsc-disk-sample.sock"),
    try
        start_service(History, Unit),
        await_socket(Socket, 5000),
        ok = file:make_dir(StateDir),
        ok = file:change_mode(StateDir, 8#700),
        ok = application:set_env(opendsc, alarm_history_path, History),
        ok = application:set_env(opendsc, config_state_dir, StateDir),
        #{
            directory => Dir,
            history => History,
            config_state_dir => StateDir,
            lock => Lock,
            socket => Socket,
            unit => Unit,
            previous_history => PreviousHistory,
            previous_state_dir => PreviousStateDir
        }
    catch
        Class:ErrorReason:Stack ->
            _ = run_systemd("systemctl", ["--user", "stop", Unit ++ ".service"]),
            delete_dir_if_present(StateDir),
            cleanup_ct_directory(Dir),
            erlang:raise(Class, ErrorReason, Stack)
    end.

stop_ct_service(
    #{
        directory := Dir,
        unit := Unit,
        previous_history := PreviousHistory,
        config_state_dir := StateDir,
        previous_state_dir := PreviousStateDir
    }
) ->
    case lists:keymember(opendsc, 1, application:which_applications()) of
        true -> ok = opendsc:stop();
        false -> ok
    end,
    case PreviousHistory of
        {ok, Value} -> ok = application:set_env(opendsc, alarm_history_path, Value);
        undefined -> ok = application:unset_env(opendsc, alarm_history_path)
    end,
    restore_state_dir(PreviousStateDir),
    stop_service(Unit),
    delete_dir_if_present(StateDir),
    cleanup_ct_directory(Dir).

restore_state_dir({ok, Value}) -> ok = application:set_env(opendsc, config_state_dir, Value);
restore_state_dir(undefined) -> ok = application:unset_env(opendsc, config_state_dir).

delete_dir_if_present(Path) ->
    case file:read_link_info(Path) of
        {ok, _} -> ok = file:del_dir_r(Path);
        {error, enoent} -> ok;
        {error, Reason} -> error({test_state_directory_inspection_failed, Path, Reason})
    end.

cleanup_ct_directory(Dir) ->
    {ok, Entries} = file:list_dir(Dir),
    lists:foreach(
        fun(Name) ->
            Path = filename:join(Dir, Name),
            case file:delete(Path) of
                ok -> ok;
                {error, enoent} -> ok;
                {error, Reason} -> error({test_fixture_cleanup_failed, Path, Reason})
            end
        end,
        Entries
    ),
    ok = file:del_dir(Dir).

start_service(History, Unit) ->
    BeamDir = filename:join(code:lib_dir(necto_core), "ebin"),
    LogEbin = filename:join(code:lib_dir(necto_log), "ebin"),
    AppEbin = filename:absname(filename:join(code:lib_dir(opendsc), "ebin")),
    Eval =
        "case application:ensure_all_started(crypto) of "
        "{ok,_}->case necto_alarm_disk_service:start(os:getenv(\"F5_TEST_HISTORY\")) "
        "of {error,R}->io:format(standard_error,\"~p~n\",[R]),halt(1) end; "
        "{error,R}->io:format(standard_error,\"~p~n\",[R]),halt(1) end.",
    CryptoEbin = filename:absname(filename:join(code:lib_dir(crypto), "ebin")),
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
        "-boot",
        "start_clean",
        "-noshell",
        "-pa",
        CryptoEbin,
        "-pa",
        AppEbin,
        "-pa",
        BeamDir,
        "-pa",
        LogEbin,
        "-eval",
        Eval
    ],
    case run_systemd("systemd-run", Args) of
        {0, <<>>} -> ok;
        Error -> error({test_sampler_start_failed, Error})
    end.

stop_service(Unit) ->
    case run_systemd("systemctl", ["--user", "stop", Unit ++ ".service"]) of
        {0, _} -> ok;
        {5, _} -> ok;
        Error -> error({test_sampler_stop_failed, Error})
    end.

await_socket(_, 0) ->
    error(test_sampler_not_ready);
await_socket(Path, Remaining) ->
    case file:read_link_info(Path) of
        {ok, _} ->
            ok;
        _ ->
            timer:sleep(10),
            await_socket(Path, Remaining - 1)
    end.

run_systemd(Command, Args) ->
    Port = open_port(
        {spawn_executable, os:find_executable(Command)},
        [{args, Args}, binary, exit_status, stderr_to_stdout]
    ),
    collect_systemd_output(Port, <<>>).

collect_systemd_output(Port, Output) ->
    receive
        {Port, {data, Data}} ->
            collect_systemd_output(Port, <<Output/binary, Data/binary>>);
        {Port, {exit_status, Status}} ->
            {Status, Output}
    after 10000 ->
        port_close(Port),
        error(systemd_command_timeout)
    end.

delete_if_present(Path) ->
    case file:delete(Path) of
        ok -> ok;
        {error, enoent} -> ok
    end.

await_idle(_, 0) ->
    error(sampler_still_running);
await_idle(Name, N) ->
    case whereis(Name) of
        undefined ->
            ok;
        _ ->
            timer:sleep(10),
            await_idle(Name, N - 1)
    end.

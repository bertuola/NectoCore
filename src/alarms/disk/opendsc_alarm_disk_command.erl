-module(opendsc_alarm_disk_command).
-moduledoc <<
    "Run a bounded-output Linux disk command under GNU timeout supervision.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration. The caller supplies the sampling deadline.\n"
>>.
-export([sample/1, sample/2, check_runtime/1, run_service/3]).
-ifdef(TEST).
-export([
    run/4,
    run_locked/5,
    run_wrapped/5,
    run_managed/5,
    run_service_test/3,
    validate_timeout_version/1
]).
-endif.

-define(MAX_OUTPUT, 1048576).
-define(FLIGHT, opendsc_alarm_disk_command_flight).

-doc "Run a fixed disk-service command only inside its expected systemd cgroup. Introduced in F5 (unreleased).".
-spec run_service(file:filename_all(), probe | sample, pos_integer()) ->
    {ok, binary()} | {error, term()}.
run_service(Lock, Kind, Timeout) when
    (Kind =:= probe orelse Kind =:= sample),
    is_integer(Timeout),
    Timeout > 0,
    Timeout =< 60000
->
    {Command, Args} =
        case Kind of
            probe -> {"/bin/true", []};
            sample -> {"/bin/df", ["-lk", "-x", "squashfs"]}
        end,
    run_service_checked(Lock, Command, Args, Timeout);
run_service(_, _, _) ->
    {error, invalid_request}.

-ifdef(TEST).
-doc "Run an injected command inside the expected service cgroup in test builds. Introduced in F5 (unreleased).".
run_service_test(Lock, Command, Timeout) ->
    run_service_checked(Lock, Command, [], Timeout).
-endif.

run_service_checked(Lock, Command, Args, Timeout) ->
    case opendsc_alarm_disk_ipc:self_credentials() of
        {ok, #{pid := Pid, uid := Uid}} ->
            case opendsc_alarm_disk_cgroup:verify(Pid, Uid, Lock) of
                ok ->
                    case verify_service_properties(Lock, Timeout) of
                        ok ->
                            start_flight(Command, Args, Timeout, undefined, {wrapped, Lock});
                        {error, _} = Error ->
                            Error
                    end;
                {error, _} ->
                    {error, service_authentication_failed}
            end;
        {error, _} ->
            {error, credentials_unavailable}
    end.

verify_service_properties(Lock, Timeout) ->
    case os:find_executable("/bin/systemctl") of
        false ->
            {error, systemctl_unavailable};
        Systemctl ->
            Unit = unit_name(Lock) ++ ".service",
            Args = [
                "--user",
                "show",
                "--property=KillMode",
                "--property=Restart",
                "--property=TimeoutStopUSec",
                "--value",
                Unit
            ],
            case
                start_flight(
                    Systemctl, Args, min(Timeout, 1000), undefined, {wrapped, Lock}
                )
            of
                {ok, Output} ->
                    case valid_service_properties(Output) of
                        true -> ok;
                        false -> {error, unsafe_service_configuration}
                    end;
                {error, command_failed} ->
                    {error, unsafe_service_configuration};
                {error, _} = Error ->
                    Error
            end
    end.

valid_service_properties(Output) ->
    Lines = [Line || Line <- binary:split(Output, <<"\n">>, [global]), Line =/= <<>>],
    lists:sort(Lines) =:=
        lists:sort([
            <<"control-group">>,
            <<"on-failure">>,
            <<"250ms">>
        ]).

-doc "Reject an unprotected sample without the required history lock context. Introduced in F5 (unreleased).".
-spec sample(term()) -> {ok, binary()} | {error, atom()}.
sample(Timeout) when not is_integer(Timeout); Timeout =< 0 ->
    {error, invalid_timeout};
sample(_Timeout) ->
    case os:type() of
        {unix, linux} -> {error, lock_required};
        _ -> {error, unsupported_platform}
    end.

-doc "Request a fresh Linux df sample from the independent sampler service. Introduced in F5 (unreleased).".
-spec sample(term(), term()) -> {ok, binary()} | {error, term()}.
sample(Timeout, _) when not is_integer(Timeout); Timeout =< 0 ->
    {error, invalid_timeout};
sample(Timeout, {History, Release}) ->
    case os:type() of
        {unix, linux} ->
            case opendsc_alarm_disk_lock:prepare(History, Release) of
                {ok, Lock} ->
                    opendsc_alarm_disk_client:request(Lock, sample, Timeout);
                {error, _} ->
                    {error, lock_unavailable}
            end;
        _ ->
            {error, unsupported_platform}
    end;
sample(_, _) ->
    {error, lock_required}.

-doc "Verify the independent sampler service and private lock before F5 supervision starts. Introduced in F5 (unreleased).".
-spec check_runtime(term()) -> ok | {error, term()}.
check_runtime({History, Release}) ->
    case os:type() of
        {unix, linux} -> check_linux_runtime(History, Release);
        _ -> {error, unsupported_platform}
    end;
check_runtime(_) ->
    {error, lock_required}.

check_linux_runtime(History, Release) ->
    case os:find_executable("/bin/df") of
        false ->
            {error, df_unavailable};
        _ ->
            case opendsc_alarm_disk_lock:prepare(History, Release) of
                {ok, Lock} ->
                    case opendsc_alarm_disk_client:request(Lock, probe, 5000) of
                        {ok, <<>>} -> ok;
                        {ok, _} -> {error, unexpected_output};
                        {error, _} = Error -> Error
                    end;
                {error, _} ->
                    {error, lock_unavailable}
            end
    end.

-ifdef(TEST).
-doc "Run an injected command under the timeout supervisor; exported only in test builds. Introduced in F5 (unreleased).".
run(Command, Args, Timeout, Observer) ->
    start_flight(Command, Args, Timeout, Observer, unlocked).
-endif.

-ifdef(TEST).
-doc "Run an injected command under the permanent lock; exported only in test builds. Introduced in F5 (unreleased).".
run_locked(Lock, Command, Args, Timeout, Observer) ->
    start_flight(Command, Args, Timeout, Observer, {locked, Lock}).
-endif.

-ifdef(TEST).
-doc "Run an injected command with bounded output under the permanent lock; exported only in test builds. Introduced in F5 (unreleased).".
run_wrapped(Lock, Command, Args, Timeout, Observer) ->
    start_flight(Command, Args, Timeout, Observer, {wrapped, Lock}).
-endif.

-ifdef(TEST).
-doc "Run a command in an independent transient user service; exported only in test builds. Introduced in F5 (unreleased).".
run_managed(Lock, Command, Args, Timeout, Observer) ->
    start_flight(Command, Args, Timeout, Observer, {managed, Lock}).
-endif.

start_flight(Command, Args, Timeout, Observer, Lock) ->
    Alias = erlang:alias([reply]),
    {Pid, Ref} = spawn_monitor(fun() ->
        Result =
            case register_flight() of
                ok -> invoke(Command, Args, Timeout, Observer, Lock);
                {error, _} = Error -> Error
            end,
        Alias ! {Alias, Result}
    end),
    try
        receive
            {Alias, Result} ->
                receive
                    {'DOWN', Ref, process, Pid, _} -> Result
                after Timeout ->
                    {error, command_timeout}
                end;
            {'DOWN', Ref, process, Pid, _} ->
                {error, command_failed}
        after Timeout ->
            {error, command_timeout}
        end
    after
        erlang:demonitor(Ref, [flush]),
        erlang:unalias(Alias)
    end.

register_flight() ->
    try erlang:register(?FLIGHT, self()) of
        true -> ok
    catch
        error:badarg -> {error, command_busy}
    end.

invoke(Command, Args, Timeout, Observer, Lock) ->
    case find_gnu_executable("timeout") of
        false ->
            {error, timeout_unavailable};
        Executable ->
            process_flag(trap_exit, true),
            Deadline = erlang:monotonic_time(millisecond) + Timeout,
            case command(Executable, Executable, ["--version"], Timeout, undefined) of
                {ok, Version} ->
                    case validate_timeout_version(Version) of
                        ok ->
                            Remaining = Deadline - erlang:monotonic_time(millisecond),
                            case Remaining > 0 of
                                true ->
                                    execute(Executable, Command, Args, Remaining, Observer, Lock);
                                false ->
                                    {error, command_timeout}
                            end;
                        {error, _} = Error ->
                            Error
                    end;
                {error, _} = Error ->
                    Error
            end
    end.

-ifdef(TEST).
execute(Executable, Command, Args, Timeout, Observer, unlocked) ->
    command(Executable, Command, Args, Timeout, Observer);
execute(Executable, Command, Args, Timeout, Observer, {locked, Lock}) ->
    locked_execute(Executable, Command, Args, Timeout, Observer, Lock, direct);
execute(Executable, Command, Args, Timeout, Observer, {wrapped, Lock}) ->
    locked_execute(Executable, Command, Args, Timeout, Observer, Lock, wrapped);
execute(Executable, Command, Args, Timeout, Observer, {managed, Lock}) ->
    locked_execute(Executable, Command, Args, Timeout, Observer, Lock, managed).
-else.
execute(Executable, Command, Args, Timeout, Observer, {wrapped, Lock}) ->
    locked_execute(Executable, Command, Args, Timeout, Observer, Lock, wrapped).
-endif.

locked_execute(Executable, Command, Args, Timeout, Observer, Lock, Mode) ->
    case os:find_executable("flock") of
        false ->
            {error, flock_unavailable};
        Flock ->
            Deadline = erlang:monotonic_time(millisecond) + Timeout,
            case command(Executable, Flock, ["--version"], Timeout, undefined) of
                {ok, <<"flock from util-linux ", _/binary>>} ->
                    Remaining = Deadline - erlang:monotonic_time(millisecond),
                    case Remaining > 0 of
                        true ->
                            execute_locked(
                                Flock, Executable, Command, Args, Remaining, Observer, Lock, Mode
                            );
                        false ->
                            {error, command_timeout}
                    end;
                {ok, _} ->
                    {error, unsupported_flock};
                {error, _} = Error ->
                    Error
            end
    end.

-ifdef(TEST).
execute_locked(Flock, Executable, Command, Args, Timeout, Observer, Lock, direct) ->
    start_command(
        Flock,
        [
            "-F",
            "-n",
            "-E",
            "75",
            Lock,
            Executable,
            "--foreground",
            "--kill-after=0.25s",
            duration(Timeout),
            Command
            | Args
        ],
        Observer
    );
execute_locked(Flock, Executable, Command, Args, Timeout, Observer, Lock, Mode) when
    Mode =:= wrapped; Mode =:= managed
->
    execute_locked_bounded(Flock, Executable, Command, Args, Timeout, Observer, Lock, Mode).
-else.
execute_locked(Flock, Executable, Command, Args, Timeout, Observer, Lock, wrapped) ->
    execute_locked_bounded(Flock, Executable, Command, Args, Timeout, Observer, Lock, wrapped).
-endif.

execute_locked_bounded(Flock, Executable, Command, Args, Timeout, Observer, Lock, Mode) ->
    Deadline = erlang:monotonic_time(millisecond) + Timeout,
    case {os:find_executable("/bin/sh"), find_gnu_executable("head")} of
        {false, _} ->
            {error, shell_unavailable};
        {_, false} ->
            {error, head_unavailable};
        {Shell, Head} ->
            case command(Executable, Head, ["--version"], Timeout, undefined) of
                {ok, <<"head (GNU coreutils) ", _/binary>>} ->
                    Remaining = Deadline - erlang:monotonic_time(millisecond),
                    case Remaining > 0 of
                        true ->
                            bounded_command(
                                Mode,
                                Flock,
                                Executable,
                                Shell,
                                Head,
                                Command,
                                Args,
                                Remaining,
                                Observer,
                                Lock
                            );
                        false ->
                            {error, command_timeout}
                    end;
                {ok, _} ->
                    {error, unsupported_head};
                {error, _} = Error ->
                    Error
            end
    end.

find_gnu_executable(Name) ->
    case os:find_executable("gnu" ++ Name) of
        false -> os:find_executable(Name);
        Executable -> Executable
    end.

bounded_command(Mode, Flock, Executable, Shell, Head, Command, Args, Timeout, Observer, Lock) ->
    Unit = unit_name(Lock),
    Prefix = mode_prefix(Mode),
    Script =
        Prefix ++
            "head=$1; shift; trap '' TERM; "
            "(\"$@\"; printf '\\n__OPENDSC_DF_EXIT_%s__\\n' \"$?\")"
            " 2>&1 | \"$head\" -c 1048577",
    ScriptArgs = mode_args(Mode, Unit, Head, Command, Args),
    Args1 = [
        "-F",
        "-n",
        "-E",
        "75",
        Lock,
        Executable,
        "--kill-after=0.25s",
        duration(Timeout),
        Shell,
        "-c",
        Script,
        "opendsc-disk-sample"
        | ScriptArgs
    ],
    case bounded_start(Mode, Flock, Executable, Args1, Timeout, Observer, Unit) of
        {ok, Output} -> parse_wrapped_output(Output);
        {error, _} = Error -> Error
    end.

-ifdef(TEST).
bounded_start(wrapped, Flock, _, Args, _, Observer, _) ->
    start_command(Flock, Args, Observer);
bounded_start(managed, Flock, TimeoutExecutable, Args, Timeout, Observer, Unit) ->
    case {os:find_executable("systemd-run"), file:read_file("/sys/fs/cgroup/cgroup.controllers")} of
        {false, _} ->
            {error, systemd_unavailable};
        {_, {error, _}} ->
            {error, cgroup_unavailable};
        {Systemd, {ok, _}} ->
            notify_service(Observer, Unit),
            ServiceArgs = [
                "--user",
                "--quiet",
                "--expand-environment=no",
                "--wait",
                "--pipe",
                "--collect",
                "--unit=" ++ Unit,
                "--property=RuntimeMaxSec=" ++ duration(Timeout + 500),
                "--property=TimeoutStopSec=0.25s",
                "--property=KillMode=control-group",
                "--setenv=LC_ALL=C",
                Flock
                | Args
            ],
            Result = command(
                TimeoutExecutable, Systemd, ServiceArgs, Timeout + 2000, Observer
            ),
            case Result of
                {error, command_failed} -> {error, systemd_service_failed};
                _ -> Result
            end
    end.
-else.
bounded_start(wrapped, Flock, _, Args, _, Observer, _) ->
    start_command(Flock, Args, Observer).
-endif.

unit_name(Lock) ->
    LockName = unicode:characters_to_binary(Lock),
    "opendsc-disk-" ++ binary_to_list(binary:encode_hex(crypto:hash(sha256, LockName))).

-ifdef(TEST).
mode_prefix(wrapped) ->
    "";
mode_prefix(managed) ->
    cgroup_check_script().

mode_args(wrapped, _Unit, Head, Command, Args) ->
    [Head, Command | Args];
mode_args(managed, Unit, Head, Command, Args) ->
    [Unit, Head, Command | Args].

cgroup_check_script() ->
    "unit=$1; shift; IFS= read -r cg </proc/self/cgroup || exit 93; "
    "case \"$cg\" in 0::/*/\"$unit.service\") ;; *) exit 93;; esac; "
    "found=no; while IFS= read -r pid; do "
    "[ \"$pid\" = \"$$\" ] && found=yes; "
    "done < \"/sys/fs/cgroup${cg#0::}/cgroup.procs\" || exit 93; "
    "[ \"$found\" = yes ] || exit 93; ".

notify_service(Observer, Unit) when is_pid(Observer) ->
    Observer ! {disk_service_started, Unit};
notify_service(_, _) ->
    ok.
-else.
mode_prefix(wrapped) ->
    "".

mode_args(wrapped, _Unit, Head, Command, Args) ->
    [Head, Command | Args].
-endif.

parse_wrapped_output(Output) ->
    case
        re:run(Output, <<"\n__OPENDSC_DF_EXIT_([0-9]{1,3})__\n$">>, [
            {capture, [0, 1], index}
        ])
    of
        {match, [{Start, _}, {StatusStart, StatusLength}]} ->
            case binary:part(Output, StatusStart, StatusLength) of
                <<"0">> -> {ok, binary:part(Output, 0, Start)};
                _ -> {error, command_failed}
            end;
        nomatch ->
            {error, command_failed}
    end.

-doc "Check GNU timeout version output; exported only in test builds. Introduced in F5 (unreleased).".
validate_timeout_version(<<"timeout (GNU coreutils) ", Version/binary>>) ->
    case binary:split(Version, <<"\n">>) of
        [Line, _] ->
            case re:run(Line, <<"^[0-9]+\\.[0-9]+(\\.[0-9]+)?$">>) of
                {match, _} -> ok;
                nomatch -> {error, unsupported_timeout}
            end;
        _ ->
            {error, unsupported_timeout}
    end;
validate_timeout_version(_) ->
    {error, unsupported_timeout}.

command(Executable, Command, Args, Timeout, Observer) ->
    start_command(
        Executable,
        ["--foreground", "--kill-after=0.25s", duration(Timeout), Command | Args],
        Observer
    ).

start_command(Executable, Args, Observer) ->
    try
        open_port(
            {spawn_executable, Executable},
            [
                {args, Args},
                {env, [{"LC_ALL", "C"}]},
                binary,
                exit_status,
                stderr_to_stdout
            ]
        )
    of
        Port ->
            Supervisor =
                case erlang:port_info(Port, os_pid) of
                    {os_pid, Pid} -> Pid;
                    undefined -> undefined
                end,
            notify_started(Observer, Supervisor),
            collect(Port, Supervisor, undefined, [], 0, false)
    catch
        error:badarg -> {error, command_unavailable};
        error:system_limit -> {error, command_unavailable}
    end.

duration(Timeout) ->
    lists:flatten(io_lib:format("~B.~3..0Bs", [Timeout div 1000, Timeout rem 1000])).

-ifdef(TEST).
notify_started(Observer, OsPid) when is_pid(Observer) ->
    Observer ! {disk_command_started, OsPid};
notify_started(_, _) ->
    ok.
-else.
notify_started(_, _) ->
    ok.
-endif.

collect(Port, Supervisor, PreviousChild, Chunks, Size, Overflow) ->
    Child =
        case PreviousChild of
            undefined -> owned_child(Supervisor);
            _ -> PreviousChild
        end,
    receive
        {Port, {data, Data}} ->
            NewSize = Size + byte_size(Data),
            case Overflow orelse NewSize > ?MAX_OUTPUT of
                true -> collect(Port, Supervisor, Child, [], NewSize, true);
                false -> collect(Port, Supervisor, Child, [Data | Chunks], NewSize, false)
            end;
        {Port, {exit_status, 0}} when not Overflow ->
            {ok, iolist_to_binary(lists:reverse(Chunks))};
        {Port, {exit_status, 0}} ->
            {error, output_too_large};
        {Port, {exit_status, 124}} ->
            {error, command_timeout};
        {Port, {exit_status, 75}} ->
            {error, command_busy};
        {Port, {exit_status, 137}} ->
            await_owned_child(Child),
            {error, command_timeout};
        {Port, {exit_status, Status}} when Status >= 128 ->
            await_owned_child(Child),
            {error, command_failed};
        {Port, {exit_status, _}} ->
            {error, command_failed};
        {'EXIT', Port, _} ->
            collect(Port, Supervisor, Child, Chunks, Size, Overflow)
    after 10 ->
        collect(Port, Supervisor, Child, Chunks, Size, Overflow)
    end.

owned_child(undefined) ->
    undefined;
owned_child(Supervisor) ->
    Path = io_lib:format("/proc/~B/task/~B/children", [Supervisor, Supervisor]),
    case file:read_file(Path) of
        {ok, Bytes} ->
            case string:tokens(binary_to_list(Bytes), " \n") of
                [Pid] ->
                    try
                        list_to_integer(Pid)
                    catch
                        error:badarg -> undefined
                    end;
                _ ->
                    undefined
            end;
        _ ->
            undefined
    end.

await_owned_child(undefined) ->
    receive
    after infinity -> ok
    end;
await_owned_child(Pid) ->
    case filelib:is_dir(filename:join("/proc", integer_to_list(Pid))) of
        false -> ok;
        true -> receive
            after 100 -> await_owned_child(Pid)
            end
    end.

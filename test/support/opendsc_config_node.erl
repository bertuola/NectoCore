-module(opendsc_config_node).
-moduledoc "Owned F10 test nodes and a guard-feasibility model; never the production guard.".
-behaviour(application).
-behaviour(supervisor).
-export([
    run/1,
    run_config/2,
    run_case/3,
    case_child/1,
    run_guard/1,
    guard_child/1,
    child/1,
    config_child/1,
    start/2,
    stop/1,
    init/1
]).
-export([
    start_guard/1,
    guard_init/1,
    start_authority/0,
    authority_init/0,
    start_staller/0,
    staller_init/0
]).

-define(BUDGET, 5000).
-define(FATAL_BOUND, (?BUDGET + 1000)).
-define(APP, opendsc_f10_guard_fixture).
-define(GUARD, opendsc_f10_proof_guard).
-define(AUTHORITY, opendsc_f10_proof_authority).
-define(ENFORCER, opendsc_f10_proof_enforcer).

-doc "Run one owned, non-distributed BEAM subprocess and collect its real OS exit status.".
run(Scenario) ->
    true = lists:member(Scenario, scenarios()),
    opendsc_config_test_support:with_fixture("/tmp", fun(#{directory := Directory}) ->
        run_node(
            Directory,
            ["-s", atom_to_list(?MODULE), "child", atom_to_list(Scenario)],
            [],
            [filename:dirname(code:which(?MODULE))],
            15000
        )
    end).

-doc "Run a production-guard scenario in an owned node and collect its real OS exit status.".
run_guard(Scenario) ->
    true = lists:member(Scenario, guard_scenarios()),
    opendsc_config_test_support:with_fixture("/tmp", fun(#{directory := Directory}) ->
        run_node(
            Directory,
            ["-s", atom_to_list(?MODULE), "guard_child", atom_to_list(Scenario)],
            [],
            code:get_path(),
            15000
        )
    end).

-doc "Run Module:child_case(Scenario, Fixture) in an owned node; the caller owns the private fixture directory.".
run_case(Module, Scenario, #{directory := Directory} = Fixture) ->
    Arguments = filename:join(Directory, "child-arguments.config"),
    {ok, File} = file:open(Arguments, [write, exclusive]),
    try
        ok = file:change_mode(Arguments, 8#600),
        ok = file:write(File, io_lib:format("~tp.~n", [Fixture]))
    after
        ok = file:close(File)
    end,
    try
        run_node(
            Directory,
            [
                "-s",
                atom_to_list(?MODULE),
                "case_child",
                atom_to_list(Module),
                atom_to_list(Scenario)
            ],
            [{"OPENDSC_F10_CASE_FILE", Arguments}],
            code:get_path(),
            60000
        )
    after
        ok = file:delete(Arguments)
    end.

-doc "Subprocess entry point for run_case/3; failure exit 74 is never a successful fatal-stop proof.".
case_child([Module, Scenario]) ->
    owned_child(),
    try
        {ok, [Fixture]} = file:consult(os:getenv("OPENDSC_F10_CASE_FILE")),
        ok = Module:child_case(Scenario, Fixture),
        erlang:display(f10_config_case_passed),
        erlang:halt(0)
    catch
        Class:Reason:Stack ->
            erlang:display({f10_config_case_failed, Class, Reason, Stack}),
            erlang:halt(74)
    end.

-doc "Run a production configuration assertion in an owned node; the caller owns the private fixture and sampler.".
run_config(Scenario, #{directory := Directory} = Fixture) ->
    Arguments = filename:join(Directory, "child-arguments.config"),
    Completion = Arguments ++ ".completed",
    case file:read_link_info(Completion) of
        {error, enoent} -> ok;
        {ok, _} -> error({completion_file_already_exists, Completion});
        {error, Reason} -> error({completion_file_check_failed, Reason})
    end,
    {ok, File} = file:open(Arguments, [write, exclusive]),
    try
        ok = file:change_mode(Arguments, 8#600),
        ok = file:write(File, io_lib:format("~tp.~n", [Fixture]))
    after
        ok = file:close(File)
    end,
    try
        ConfigArgs =
            case maps:find(sys_config, Fixture) of
                {ok, SysConfig} -> ["-config", SysConfig];
                error -> []
            end,
        Result = run_node(
            Directory,
            ConfigArgs ++
                ["-s", atom_to_list(?MODULE), "config_child", atom_to_list(Scenario)],
            [
                {"OPENDSC_F10_CASE_FILE", Arguments},
                {"OPENDSC_F10_COMPLETION_FILE", Completion}
            ],
            code:get_path(),
            60000
        ),
        ok = file:change_mode(Directory, 8#700),
        Proof =
            case file:read_file(Completion) of
                {ok, <<"complete">>} -> complete;
                {error, enoent} -> missing;
                Other -> error({invalid_completion_file, Other})
            end,
        Result#{completion => Proof}
    after
        ok = file:change_mode(Directory, 8#700),
        ok = file:delete(Arguments),
        case file:delete(Completion) of
            ok -> ok;
            {error, enoent} -> ok;
            {error, DeleteReason} -> error({completion_file_cleanup_failed, DeleteReason})
        end
    end.

run_node(Directory, Entry, Environment, Paths, Timeout) ->
    Erl = filename:join([code:root_dir(), "bin", "erl"]),
    true = filelib:is_regular(Erl),
    Port = open_port(
        {spawn_executable, Erl},
        [
            binary,
            exit_status,
            eof,
            use_stdio,
            stderr_to_stdout,
            {env, [
                {"OPENDSC_F10_PROOF_NODE", "1"},
                {"OPENDSC_F10_PARENT_PID", os:getpid()},
                {"ERL_FLAGS", false},
                {"ERL_AFLAGS", false},
                {"ERL_CRASH_DUMP", filename:join(Directory, "erl_crash.dump")}
                | Environment
            ]},
            {args,
                [
                    "+S",
                    "1:1",
                    "+A",
                    "1",
                    "-noshell",
                    "-noinput",
                    "-kernel",
                    "logger_level",
                    "emergency",
                    "-pa"
                ] ++ Paths ++ Entry}
        ]
    ),
    try
        Result = collect(
            Port, erlang:monotonic_time(millisecond) + Timeout, [], undefined, <<>>, undefined, false
        ),
        true = erlang:port_close(Port),
        Result
    after
        cleanup_port(Port)
    end.

-doc "Execute only owned, private production-test arguments; failure exit 74 is never a successful fatal-stop proof.".
config_child([Scenario]) ->
    owned_child(),
    try
        {ok, [Fixture]} = file:consult(os:getenv("OPENDSC_F10_CASE_FILE")),
        ok = opendsc_config_SUITE:child_case(Scenario, Fixture),
        ok = file:write_file(os:getenv("OPENDSC_F10_COMPLETION_FILE"), <<"complete">>, [
            write, exclusive
        ]),
        erlang:halt(0)
    catch
        Class:Reason:Stack ->
            erlang:display({f10_config_case_failed, Class, Reason, Stack}),
            erlang:halt(74)
    end.

-doc "Exercise the production lifecycle guard only in a dedicated owned BEAM subprocess.".
guard_child([Scenario]) ->
    owned_child(),
    process_flag(trap_exit, true),
    try
        true = lists:member(Scenario, guard_scenarios()),
        ok = application:load(
            {application, ?APP, [
                {description, "F10 production guard test"},
                {vsn, "0"},
                {modules, [?MODULE, opendsc_config_guard]},
                {registered, [opendsc_config_guard]},
                {applications, [kernel, stdlib]},
                {mod, {?MODULE, {production_guard, Scenario}}}
            ]}
        ),
        ok = application:start(?APP),
        Guard = whereis(opendsc_config_guard),
        Parent = self(),
        Authority = spawn(fun() -> guard_authority(Parent) end),
        receive
            {guard_authority_ready, Authority} -> ok
        after 1000 -> error(authority_start_timeout)
        end,
        receive
            {guard_authority_active, Authority} -> ok
        after 1000 -> error(authority_bind_timeout)
        end,
        true = opendsc_config_guard:dispatch_allowed(),
        case Scenario of
            clean_stop_unpersisted ->
                ok = call(Authority, arm),
                ok = call(Authority, complete_unpersisted),
                #{active_version := 2, persisted_version := undefined} =
                    opendsc_config_guard:status(),
                production_guard_clean_stop(Authority);
            clean_stop ->
                production_guard_clean_stop(Authority);
            guard_loss ->
                ok = call(Authority, arm),
                erlang:display(f10_fatal),
                exit(Guard, kill),
                guard_await_exit();
            guard_loss_unpersisted ->
                ok = call(Authority, arm),
                ok = call(Authority, complete_unpersisted),
                #{active_version := 2, persisted_version := undefined} =
                    opendsc_config_guard:status(),
                erlang:display(f10_fatal),
                exit(Guard, kill),
                guard_await_exit();
            guard_loss_stalled ->
                ok = call(Authority, arm),
                erlang:display(f10_fatal),
                exit(Guard, kill),
                guard_await_exit();
            authority_loss ->
                ok = call(Authority, arm),
                erlang:display(f10_fatal),
                exit(Authority, kill),
                guard_await_exit();
            warm_timeout ->
                ok = call(Authority, arm),
                erlang:display(f10_fatal),
                guard_await_exit();
            guard_fatal_stalled ->
                ok = call(Authority, arm),
                erlang:display(f10_fatal),
                ok = call(Authority, fail_closed),
                guard_await_exit()
        end
    catch
        Class:Reason:Stack ->
            erlang:display({f10_production_guard_failed, Class, Reason, Stack}),
            erlang:halt(74)
    end.

production_guard_clean_stop(Authority) ->
    ok = call(Authority, quiesce),
    false = opendsc_config_guard:dispatch_allowed(),
    ok = call(Authority, prepare_stop),
    case opendsc_config_guard:status() of
        #{active_version := undefined} ->
            ok;
        #{active_version := Active, persisted_version := Persisted} when Active =/= Persisted ->
            ok;
        Status ->
            error({pending_persistence_misreported, Status})
    end,
    call(Authority, stop),
    ok = application:stop(?APP),
    receive
    after ?FATAL_BOUND + 100 -> ok
    end,
    erlang:display(f10_production_guard_clean_stop_survived),
    erlang:halt(0).

-doc "Subprocess entry point; reject invocation in the contributor VM before any stop primitive.".
child([Scenario]) ->
    owned_child(),
    try
        true = lists:member(Scenario, scenarios()),
        true = register(opendsc_f10_proof_driver, self()),
        ok = application:load(
            {application, ?APP, [
                {description, "F10 owned guard proof"},
                {vsn, "0"},
                {modules, [?MODULE]},
                {registered, []},
                {applications, [kernel, stdlib]},
                {mod, {?MODULE, Scenario}}
            ]}
        ),
        ok = application:start(?APP),
        scenario(Scenario),
        erlang:halt(0)
    catch
        Class:Reason:Stack ->
            erlang:display({f10_proof_failed, Class, Reason, Stack}),
            erlang:halt(74)
    end.

-doc "Start only the disposable fixture's public OTP supervisor.".
start(_, Scenario) ->
    owned_child(),
    supervisor:start_link(?MODULE, Scenario).

-doc "Fixture application cleanup; the parent process owns subprocess lifetime.".
stop(_) -> ok.

-doc "Model the approved guard-before-authority rest_for_one ordering.".
init({production_guard, Scenario}) ->
    Guard = #{
        id => production_guard,
        start => {opendsc_config_guard, start_link, [?BUDGET]},
        shutdown => ?BUDGET + 1000
    },
    Children =
        case Scenario of
            guard_fatal_stalled ->
                [
                    Guard,
                    #{id => staller, start => {?MODULE, start_staller, []}, shutdown => infinity}
                ];
            guard_loss_stalled ->
                [
                    Guard,
                    #{id => staller, start => {?MODULE, start_staller, []}, shutdown => infinity}
                ];
            _ ->
                [Guard]
        end,
    {ok, {#{strategy => one_for_one, intensity => 1, period => 5}, Children}};
init(Scenario) ->
    Children = [
        #{id => guard, start => {?MODULE, start_guard, [Scenario]}, shutdown => 50},
        #{id => authority, start => {?MODULE, start_authority, []}, shutdown => 50}
    ],
    Extra =
        case
            lists:member(Scenario, [
                stalled_shutdown, guard_loss_stalled, enforcer_loss, stalled_fence
            ])
        of
            true ->
                [#{id => staller, start => {?MODULE, start_staller, []}, shutdown => infinity}];
            false ->
                []
        end,
    {ok, {#{strategy => rest_for_one, intensity => 1, period => 5}, Children ++ Extra}}.

-doc "Refuse a replacement guard while the original independent lifetime is still owned.".
start_guard(Scenario) ->
    case whereis(?ENFORCER) of
        undefined -> proc_lib:start_link(?MODULE, guard_init, [Scenario]);
        _ -> {error, guard_lifetime_lost}
    end.

-doc "Start a monitored lifecycle-only enforcer outside the fixture application's process group.".
guard_init(Scenario) ->
    owned_child(),
    true = register(?GUARD, self()),
    Guard = self(),
    {Enforcer, Monitor} = spawn_monitor(fun() ->
        case Scenario of
            local_timer_negative_control -> ok;
            _ -> true = group_leader(whereis(init), self())
        end,
        true = register(?ENFORCER, self()),
        GuardMonitor = monitor(process, Guard),
        Guard ! {enforcer_ready, self()},
        enforcer(#{
            guard_monitor => GuardMonitor,
            authority => undefined,
            armed => false,
            hold => lists:member(Scenario, [application_shutdown, local_timer_negative_control])
        })
    end),
    receive
        {enforcer_ready, Enforcer} -> ok;
        {'DOWN', Monitor, process, Enforcer, Reason} -> error({enforcer_start_failed, Reason})
    after 1000 ->
        exit(Enforcer, kill),
        error(enforcer_start_timeout)
    end,
    proc_lib:init_ack({ok, self()}),
    guard(Enforcer, Monitor).

guard(Enforcer, Monitor) ->
    receive
        {call, Caller, Ref, clean_stop} ->
            ok = call(whereis(?AUTHORITY), fence),
            ok = call(Enforcer, disarm),
            demonitor(Monitor, [flush]),
            Caller ! {Ref, ok},
            guard(undefined, undefined);
        {'DOWN', Monitor, process, Enforcer, _} when is_pid(Enforcer) ->
            spawn(fun() ->
                true = group_leader(whereis(init), self()),
                fatal(#{authority => whereis(?AUTHORITY), hold => false})
            end),
            guard(undefined, undefined)
    end.

-doc "Bind a model authority exactly once; a stale-file child restart cannot become ready.".
start_authority() ->
    proc_lib:start_link(?MODULE, authority_init, []).

-doc "Initialize synthetic version/eligibility state, never a production configuration snapshot.".
authority_init() ->
    owned_child(),
    true = register(?AUTHORITY, self()),
    case call(whereis(?ENFORCER), bind_authority) of
        ok ->
            proc_lib:init_ack({ok, self()}),
            authority(1, true);
        {error, _} = Error ->
            proc_lib:init_ack(Error)
    end.

authority(Version, Eligible) ->
    receive
        {call, Caller, Ref, stall_fence} ->
            Caller ! {Ref, ok},
            stall();
        {call, Caller, Ref, fence} ->
            Caller ! {Ref, ok},
            authority(Version, false);
        {call, Caller, Ref, unpersisted} ->
            Caller ! {Ref, ok},
            authority(2, Eligible);
        {call, Caller, Ref, dispatch} ->
            Reply =
                case Eligible of
                    true -> {allowed, Version};
                    false -> denied
                end,
            Caller ! {Ref, Reply},
            authority(Version, Eligible)
    end.

-doc "Start a synthetic shutdown blocker solely in an owned test VM.".
start_staller() ->
    proc_lib:start_link(?MODULE, staller_init, []).

-doc "Deliberately ignore supervisor shutdown to test independent hard-exit enforcement.".
staller_init() ->
    owned_child(),
    process_flag(trap_exit, true),
    proc_lib:init_ack({ok, self()}),
    stall().

stall() ->
    receive
        _ -> stall()
    end.

enforcer(State) ->
    receive
        {call, Caller, Ref, bind_authority} ->
            case maps:get(authority, State) of
                undefined ->
                    monitor(process, Caller),
                    Caller ! {Ref, ok},
                    enforcer(State#{authority => Caller});
                _ ->
                    Caller ! {Ref, {error, authority_lifetime_lost}},
                    fatal(State)
            end;
        {call, Caller, Ref, disarm} ->
            case maps:get(armed, State) of
                false ->
                    demonitor(maps:get(guard_monitor, State), [flush]),
                    Caller ! {Ref, ok};
                true ->
                    Caller ! {Ref, {error, warm_operation_in_progress}},
                    enforcer(State)
            end;
        {call, Caller, Ref, arm} ->
            false = maps:get(armed, State),
            Timer = erlang:send_after(?BUDGET, self(), warm_deadline),
            Caller ! {Ref, ok},
            enforcer(State#{
                armed => true,
                warm_timer => Timer,
                warm_deadline => erlang:monotonic_time(millisecond) + ?BUDGET
            });
        {call, Caller, Ref, complete} ->
            case erlang:monotonic_time(millisecond) < maps:get(warm_deadline, State) of
                true ->
                    erlang:cancel_timer(maps:get(warm_timer, State)),
                    Caller ! {Ref, ok},
                    enforcer(State#{armed => false});
                false ->
                    Caller ! {Ref, {error, warm_deadline_expired}},
                    fatal(State)
            end;
        warm_deadline ->
            case maps:get(armed, State) of
                true -> fatal(State);
                false -> enforcer(State)
            end;
        {call, Caller, Ref, trigger} ->
            Caller ! {Ref, ok},
            fatal(State);
        {'DOWN', _, process, _, _} ->
            fatal(State)
    end.

fatal(State) ->
    Start = erlang:monotonic_time(millisecond),
    erlang:send_after(?BUDGET, self(), hard_exit),
    erlang:display(f10_fatal),
    Fence =
        case maps:get(authority, State) of
            undefined ->
                ok;
            Authority ->
                try call(Authority, fence) of
                    Reply -> Reply
                catch
                    error:{proof_call_timeout, fence} -> {error, fence_timeout}
                end
        end,
    case Fence of
        ok -> erlang:display(f10_fenced);
        {error, process_down} -> erlang:display(f10_fenced);
        {error, fence_timeout} -> erlang:display(f10_fence_failed)
    end,
    case maps:get(hold, State) of
        true ->
            whereis(opendsc_f10_proof_driver) ! {fatal_held, self()};
        false ->
            ok = init:stop(1)
    end,
    fatal_wait(Start).

fatal_wait(Start) ->
    receive
        hard_exit ->
            erlang:display({f10_hard_exit, erlang:monotonic_time(millisecond) - Start}),
            erlang:halt(73);
        continue_fatal ->
            ok = init:stop(1),
            fatal_wait(Start);
        {call, Caller, Ref, ping} ->
            Caller ! {Ref, alive},
            fatal_wait(Start);
        {call, Caller, Ref, _} ->
            Caller ! {Ref, {error, fatal_in_progress}},
            fatal_wait(Start);
        {'DOWN', _, process, _, _} ->
            fatal_wait(Start)
    end.

scenario(clean_stop_after_warm) ->
    ok = call(whereis(?ENFORCER), arm),
    ok = call(whereis(?ENFORCER), complete),
    clean_stop();
scenario(clean_stop) ->
    clean_stop();
scenario(shutdown_during_warm) ->
    ok = call(whereis(?ENFORCER), arm),
    try application:stop(?APP) of
        ok -> ok
    catch
        exit:{shutdown, _} ->
            erlang:display(f10_application_stop_interrupted_by_fatal_shutdown)
    end,
    await_exit();
scenario(warm_timeout) ->
    ok = call(whereis(?ENFORCER), arm),
    await_exit();
scenario(stalled_fence) ->
    ok = call(whereis(?AUTHORITY), stall_fence),
    ok = call(whereis(?ENFORCER), trigger),
    await_exit();
scenario(timeout_control) ->
    receive
    after 30000 -> error(timeout_control_was_not_reaped)
    end;
scenario(Scenario) when
    Scenario =:= application_shutdown; Scenario =:= local_timer_negative_control
->
    Enforcer = whereis(?ENFORCER),
    ok = application:stop(?APP),
    case Scenario of
        application_shutdown ->
            true = is_process_alive(Enforcer),
            alive = call(Enforcer, ping),
            erlang:display(f10_enforcer_survived_application),
            Enforcer ! continue_fatal,
            await_exit();
        local_timer_negative_control ->
            false = is_process_alive(Enforcer),
            erlang:display(f10_negative_control_timer_lost)
    end;
scenario(Scenario) ->
    Authority = whereis(?AUTHORITY),
    {allowed, 1} = call(Authority, dispatch),
    case Scenario of
        authority_loss ->
            exit(Authority, kill);
        guard_loss_unpersisted ->
            ok = call(Authority, unpersisted),
            {allowed, 2} = call(Authority, dispatch),
            exit(whereis(?GUARD), kill);
        guard_loss_warm ->
            ok = call(whereis(?ENFORCER), arm),
            exit(whereis(?GUARD), kill);
        guard_loss_stalled ->
            ok = call(whereis(?ENFORCER), arm),
            exit(whereis(?GUARD), kill);
        enforcer_loss ->
            exit(whereis(?ENFORCER), kill);
        graceful ->
            ok = call(whereis(?ENFORCER), trigger);
        stalled_shutdown ->
            ok = call(whereis(?ENFORCER), trigger)
    end,
    await_exit().

clean_stop() ->
    ok = call(whereis(?GUARD), clean_stop),
    denied = call(whereis(?AUTHORITY), dispatch),
    ok = application:stop(?APP),
    undefined = whereis(?ENFORCER),
    receive
    after ?FATAL_BOUND + 100 -> ok
    end,
    erlang:display(f10_clean_stop_survived).

await_exit() ->
    receive
    after 12000 -> error(node_failed_to_exit)
    end.

call(Pid, Request) when is_pid(Pid) ->
    Ref = make_ref(),
    Monitor = monitor(process, Pid),
    Pid ! {call, self(), Ref, Request},
    receive
        {Ref, Reply} ->
            demonitor(Monitor, [flush]),
            Reply;
        {'DOWN', Monitor, process, Pid, _} ->
            {error, process_down}
    after 1000 ->
        demonitor(Monitor, [flush]),
        error({proof_call_timeout, Request})
    end.

owned_child() ->
    case {os:getenv("OPENDSC_F10_PROOF_NODE"), os:getenv("OPENDSC_F10_PARENT_PID")} of
        {"1", Parent} when is_list(Parent) ->
            case os:getpid() =/= Parent of
                true -> ok;
                false -> error(owned_subprocess_required)
            end;
        _ ->
            error(owned_subprocess_required)
    end.

scenarios() ->
    [
        graceful,
        stalled_shutdown,
        authority_loss,
        guard_loss_warm,
        guard_loss_unpersisted,
        guard_loss_stalled,
        enforcer_loss,
        application_shutdown,
        clean_stop,
        clean_stop_after_warm,
        warm_timeout,
        stalled_fence,
        shutdown_during_warm,
        local_timer_negative_control,
        timeout_control
    ].

guard_scenarios() ->
    [
        clean_stop,
        clean_stop_unpersisted,
        guard_loss,
        guard_loss_unpersisted,
        guard_loss_stalled,
        authority_loss,
        warm_timeout,
        guard_fatal_stalled
    ].

guard_authority(Parent) ->
    Parent ! {guard_authority_ready, self()},
    ok = opendsc_config_guard:bind_authority(self()),
    ok = opendsc_config_guard:activate(),
    Parent ! {guard_authority_active, self()},
    guard_authority_loop(undefined).

guard_authority_loop(Armed) ->
    receive
        {call, Caller, Ref, arm} ->
            ChangeId = make_ref(),
            Reply = opendsc_config_guard:arm(
                ChangeId,
                erlang:monotonic_time(millisecond) + ?BUDGET
            ),
            Caller ! {Ref, Reply},
            guard_authority_loop(ChangeId);
        {call, Caller, Ref, quiesce} ->
            Caller ! {Ref, opendsc_config_guard:quiesce()},
            guard_authority_loop(Armed);
        {call, Caller, Ref, prepare_stop} ->
            Caller ! {Ref, opendsc_config_guard:prepare_stop()},
            guard_authority_loop(Armed);
        {call, Caller, Ref, complete_unpersisted} ->
            Caller ! {Ref, opendsc_config_guard:complete(Armed, 2, false)},
            guard_authority_loop(undefined);
        {call, Caller, Ref, fail_closed} ->
            Caller ! {Ref, opendsc_config_guard:fail_closed(Armed, restoration_failed)},
            guard_authority_loop(Armed);
        {call, Caller, Ref, stop} ->
            Caller ! {Ref, ok}
    end.

guard_await_exit() ->
    receive
    after 12000 -> error(production_guard_failed_to_exit)
    end.

collect(_, _, Output, FatalAt, _, {Status, ExitedAt}, true) ->
    Elapsed =
        case FatalAt of
            undefined -> undefined;
            _ -> max(0, ExitedAt - FatalAt)
        end,
    #{
        exit_status => Status,
        output => iolist_to_binary(lists:reverse(Output)),
        fatal_elapsed_ms => Elapsed
    };
collect(Port, Deadline, Output, FatalAt, Tail, Exit, Eof) ->
    Remaining = max(0, Deadline - erlang:monotonic_time(millisecond)),
    receive
        {Port, {data, Data}} ->
            Marker = <<"f10_fatal">>,
            Joined = <<Tail/binary, Data/binary>>,
            At =
                case {FatalAt, binary:match(Joined, Marker)} of
                    {undefined, {_, _}} -> erlang:monotonic_time(millisecond);
                    _ -> FatalAt
                end,
            TailSize = min(byte_size(Marker) - 1, byte_size(Joined)),
            NextTail = binary:part(Joined, byte_size(Joined) - TailSize, TailSize),
            collect(Port, Deadline, [Data | Output], At, NextTail, Exit, Eof);
        {Port, eof} ->
            collect(Port, Deadline, Output, FatalAt, Tail, Exit, true);
        {Port, {exit_status, Status}} ->
            ExitAt = erlang:monotonic_time(millisecond),
            collect(Port, Deadline, Output, FatalAt, Tail, {Status, ExitAt}, Eof)
    after Remaining ->
        case Exit of
            undefined -> ok;
            {_, _} -> true = erlang:port_close(Port)
        end,
        error({proof_node_timeout, iolist_to_binary(lists:reverse(Output))})
    end.

cleanup_port(Port) ->
    case erlang:port_info(Port, os_pid) of
        undefined ->
            ok;
        {os_pid, Pid} ->
            Killer = open_port({spawn_executable, os:find_executable("kill")}, [
                exit_status, {args, ["-KILL", integer_to_list(Pid)]}
            ]),
            receive
                {Killer, {exit_status, Status}} when Status =:= 0; Status =:= 1 -> ok
            after 1000 ->
                error(proof_node_cleanup_timeout)
            end,
            receive
                {Port, {exit_status, _}} -> ok
            after 1000 ->
                error(proof_node_not_reaped)
            end
    end.

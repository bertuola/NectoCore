-module(opendsc_audit_SUITE).
-export([
    all/0,
    dormant_supervision/1,
    owner_restart_recovers_without_replay/1,
    isolated_systemd_acceptance/1,
    packaged_management_acceptance/1
]).

all() ->
    [
        dormant_supervision,
        owner_restart_recovers_without_replay,
        isolated_systemd_acceptance,
        packaged_management_acceptance
    ].

dormant_supervision(_) ->
    {ok, Sup} = opendsc_audit_sup:start_link_test(),
    try
        [] = supervisor:which_children(Sup)
    after
        stop(Sup)
    end.

owner_restart_recovers_without_replay(_) ->
    Store = ets:new(audit_lifecycle_journal, [ordered_set, public]),
    Count = atomics:new(1, []),
    Write = fun(Name, Fields, _) ->
        ets:insert(Store, {erlang:unique_integer([monotonic]), {Name, Fields}}),
        ok
    end,
    Recover = fun(_) -> {ok, [Record || {_, Record} <- ets:tab2list(Store)]} end,
    {ok, Sup} = opendsc_audit_sup:start_link_test(),
    try
        {ok, First} = opendsc_audit_sup:activate_test(Sup, Write, Recover),
        Context = #{
            actor_id => <<"lifecycle-administrator">>,
            actor_role => administrator,
            operation => <<"addPeer">>,
            version => 1
        },
        {error, #{reason := uncertain, operation_id := Id}} = opendsc_audit:execute_test(
            First,
            Context,
            fun() ->
                atomics:add(Count, 1, 1),
                {changed, uncertain, 2}
            end,
            1000
        ),
        Ref = monitor(process, First),
        exit(First, kill),
        receive
            {'DOWN', Ref, process, First, killed} -> ok
        after 1000 -> ct:fail(owner_did_not_stop)
        end,
        Second = await_restarted(Sup, First, erlang:monotonic_time(millisecond) + 1000),
        [#{operation_id := Id, result := uncertain}] = opendsc_audit:pending_test(Second),
        1 = atomics:get(Count, 1),
        2 = ets:info(Store, size)
    after
        stop(Sup),
        ets:delete(Store)
    end.

isolated_systemd_acceptance(_) ->
    case os:getenv("OPENDSC_AUDIT_HOST_ACCEPTANCE") of
        false ->
            {skip, "set OPENDSC_AUDIT_HOST_ACCEPTANCE=true to run the isolated systemd fixture"};
        "true" ->
            ct:timetrap({minutes, 30}),
            run_isolated_fixture(
                "check_audit_namespace.sh", [], <<"PASS: receipt-before-sync">>
            );
        _ ->
            ct:fail(invalid_host_acceptance_setting)
    end.

packaged_management_acceptance(_) ->
    case os:getenv("OPENDSC_AUDIT_RELEASE_DIR") of
        false ->
            {skip, "set OPENDSC_AUDIT_RELEASE_DIR to the absolute packaged release directory"};
        Path ->
            case filename:pathtype(Path) of
                absolute ->
                    ct:timetrap({minutes, 5}),
                    run_isolated_fixture(
                        "check_management_release.sh",
                        [Path],
                        <<"Packaged configuration, token rotation and alarm acknowledgement/history checks passed.">>
                    );
                _ ->
                    ct:fail(invalid_audit_release_directory)
            end
    end.

run_isolated_fixture(ScriptName, Args, PassMarker) ->
    case {repository_root(), os:find_executable("bash")} of
        {undefined, _} ->
            ct:fail(repository_root_unavailable);
        {_, false} ->
            ct:fail(bash_unavailable);
        {Root, Bash} ->
            Script = filename:join([Root, "scripts", ScriptName]),
            true = filelib:is_regular(Script),
            Port = open_port(
                {spawn_executable, Bash},
                [binary, exit_status, use_stdio, stderr_to_stdout, {args, [Script | Args]}, {cd, Root}]
            ),
            case collect_output(Port, <<>>) of
                {ok, Output} ->
                    case binary:match(Output, PassMarker) of
                        nomatch -> ct:fail({audit_fixture_missing_pass_marker, Output});
                        _ -> ok
                    end;
                {error, Status, Output} ->
                    ct:fail({audit_fixture_failed, Status, Output})
            end
    end.

repository_root() ->
    Candidates = [
        os:getenv("OPENDSC_REPO_ROOT"),
        case file:get_cwd() of
            {ok, Cwd} -> Cwd;
            _ -> undefined
        end,
        case code:which(?MODULE) of
            Path when is_list(Path) -> filename:dirname(Path);
            _ -> undefined
        end
    ],
    find_repository_root([Path || Path <- Candidates, is_list(Path)]).

find_repository_root([]) ->
    undefined;
find_repository_root([Path | Rest]) ->
    case ascend_to_repository_root(filename:absname(Path)) of
        undefined -> find_repository_root(Rest);
        Root -> Root
    end.

ascend_to_repository_root(Path) ->
    case
        filelib:is_file(filename:join(Path, "rebar.config")) andalso
            filelib:is_file(filename:join([Path, "scripts", "check_audit_namespace.sh"]))
    of
        true ->
            Path;
        false ->
            Parent = filename:dirname(Path),
            case Parent =:= Path of
                true -> undefined;
                false -> ascend_to_repository_root(Parent)
            end
    end.

collect_output(Port, Output) ->
    receive
        {Port, {data, Data}} ->
            collect_output(Port, keep_last_output(Output, Data));
        {Port, {exit_status, 0}} ->
            {ok, Output};
        {Port, {exit_status, Status}} ->
            {error, Status, Output}
    end.

keep_last_output(Output, Data) ->
    Combined = <<Output/binary, Data/binary>>,
    case byte_size(Combined) > 65536 of
        true -> binary:part(Combined, byte_size(Combined) - 65536, 65536);
        false -> Combined
    end.

await_restarted(Sup, First, Deadline) ->
    case supervisor:which_children(Sup) of
        [{audit, Pid, worker, [opendsc_audit]}] when is_pid(Pid), Pid =/= First ->
            Pid;
        _ ->
            case Deadline > erlang:monotonic_time(millisecond) of
                true ->
                    receive
                    after 10 -> ok
                    end,
                    await_restarted(Sup, First, Deadline);
                false ->
                    ct:fail(owner_did_not_restart)
            end
    end.

stop(Sup) ->
    unlink(Sup),
    Ref = monitor(process, Sup),
    exit(Sup, shutdown),
    receive
        {'DOWN', Ref, process, Sup, shutdown} -> ok
    after 1000 -> ct:fail(supervisor_did_not_stop)
    end.

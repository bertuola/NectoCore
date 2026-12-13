-module(opendsc_alarm_history_worker).
-moduledoc <<
    "Serialize history I/O outside the live alarm owner.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration. The owner supplies the validated path, release root and capacities.\n"
>>.
-export([start/4, start_replaying/4, request/3]).
-ifdef(TEST).
-export([start_test/5, start_replaying_test/6]).
-endif.

-doc "Start a monitored writer; concurrent writers are rejected until the previous worker exits. Introduced in F5 (unreleased).".
-spec start(file:filename_all(), file:filename_all(), pos_integer(), pos_integer()) ->
    {pid(), reference()}.
start(Path, Release, MemoryLimit, DiskLimit) ->
    start_impl(
        Path,
        Release,
        MemoryLimit,
        DiskLimit,
        fun opendsc_alarm_history_file:open/4,
        fun opendsc_alarm_history_file:append/2,
        fun opendsc_alarm_history_file:append_gap/3,
        none
    ).

-doc "Start a monitored writer with acknowledged recovery replay. Introduced in F5 (unreleased).".
-spec start_replaying(file:filename_all(), file:filename_all(), pos_integer(), pos_integer()) ->
    {pid(), reference()}.
start_replaying(Path, Release, MemoryLimit, DiskLimit) ->
    start_impl(
        Path,
        Release,
        MemoryLimit,
        DiskLimit,
        fun opendsc_alarm_history_file:open/4,
        fun opendsc_alarm_history_file:append/2,
        fun opendsc_alarm_history_file:append_gap/3,
        fun opendsc_alarm_log:stdout/1
    ).

-ifdef(TEST).
-doc "Start a monitored writer with an injected fault hook; available only in test builds. Introduced in F5 (unreleased).".
start_test(Path, Release, MemoryLimit, DiskLimit, Hook) ->
    start_impl(
        Path,
        Release,
        MemoryLimit,
        DiskLimit,
        fun(HistoryPath, ReleaseRoot, Memory, Disk) ->
            opendsc_alarm_history_file:open_test(HistoryPath, ReleaseRoot, Memory, Disk, Hook)
        end,
        fun(State, Record) -> opendsc_alarm_history_file:append_test(State, Record, Hook) end,
        fun(State, From, Until) ->
            opendsc_alarm_history_file:append_gap_test(State, From, Until, Hook)
        end,
        none
    ).

-doc "Start replay with injected storage and output failures in test builds. Introduced in F5 (unreleased).".
start_replaying_test(Path, Release, MemoryLimit, DiskLimit, Hook, Sink) ->
    start_impl(
        Path,
        Release,
        MemoryLimit,
        DiskLimit,
        fun(HistoryPath, ReleaseRoot, Memory, Disk) ->
            opendsc_alarm_history_file:open_test(HistoryPath, ReleaseRoot, Memory, Disk, Hook)
        end,
        fun(State, Record) -> opendsc_alarm_history_file:append_test(State, Record, Hook) end,
        fun(State, From, Until) ->
            opendsc_alarm_history_file:append_gap_test(State, From, Until, Hook)
        end,
        Sink
    ).
-endif.

start_impl(Path, Release, MemoryLimit, DiskLimit, Open, Append, Gap, ReplaySink) ->
    Parent = self(),
    spawn_monitor(fun() ->
        ParentMonitor = monitor(process, Parent),
        Worker = self(),
        _ = spawn(fun() -> guard_owner(Parent, Worker) end),
        case claim_writer() of
            ok ->
                case Open(Path, Release, MemoryLimit, DiskLimit) of
                    {ok, State} ->
                        case prepare_replay(Path, ReplaySink) of
                            {ok, Replay} ->
                                Parent !
                                    {history_worker, self(),
                                        {ready, #{
                                            last_sequence => maps:get(last_sequence, State),
                                            history => opendsc_alarm_history_file:loaded(State),
                                            replay => replay_pid(Replay)
                                        }}},
                                case replay_pid(Replay) of
                                    none -> ok;
                                    Pid -> Pid ! start
                                end,
                                loop(Parent, ParentMonitor, State, Append, Gap, Replay);
                            {error, _} = Error ->
                                case opendsc_alarm_history_file:close(State) of
                                    ok ->
                                        Parent ! {history_worker, self(), Error};
                                    {error, Reason} ->
                                        Parent !
                                            {history_worker, self(),
                                                {error, {history_close, Reason, Error}}}
                                end
                        end;
                    {error, _} = Error ->
                        Parent ! {history_worker, self(), Error}
                end;
            {error, history_writer_busy} = Error ->
                Parent ! {history_worker, self(), Error}
        end
    end).

prepare_replay(_, none) ->
    {ok, none};
prepare_replay(Path, Sink) ->
    Control = atomics:new(1, []),
    Replay = opendsc_alarm_history_replay:start_link(Path, self(), Sink, 1000, Control),
    receive
        {replay_prepared, Replay, ok} ->
            {ok, #{pid => Replay, control => Control, sink => Sink}};
        {replay_prepared, Replay, {error, _} = Error} ->
            Error
    end.

replay_pid(none) -> none;
replay_pid(#{pid := Pid}) -> Pid.

guard_owner(Parent, Worker) ->
    ParentMonitor = monitor(process, Parent),
    WorkerMonitor = monitor(process, Worker),
    receive
        {'DOWN', ParentMonitor, process, Parent, _} -> exit(Worker, kill);
        {'DOWN', WorkerMonitor, process, Worker, _} -> ok
    end.

claim_writer() ->
    try register(?MODULE, self()) of
        true -> ok
    catch
        error:badarg -> {error, history_writer_busy}
    end.

-doc "Send a request without waiting for disk I/O; the owner bounds outstanding requests. Introduced in F5 (unreleased).".
-spec request(pid(), reference(), term()) -> ok.
request(Pid, Ref, Command) ->
    Pid ! {history_request, self(), Ref, Command},
    ok.

loop(Parent, ParentMonitor, State, Append, Gap, Replay) ->
    ReplayPid = replay_pid(Replay),
    receive
        {history_request, Parent, Ref, Command} when is_reference(Ref) ->
            pause_replay(Replay, 1),
            {Outcome, NextReplay} = execute_with_replay(
                Command, State, Append, Gap, Replay, Parent
            ),
            pause_replay(NextReplay, 0),
            case Outcome of
                {continue, Result, Next} ->
                    Parent ! {history_worker, self(), Ref, Result},
                    loop(Parent, ParentMonitor, Next, Append, Gap, NextReplay);
                {stop, Result} ->
                    stop_replay(NextReplay),
                    Parent ! {history_worker, self(), Ref, Result}
            end;
        {history_replay, Sender, Result} when is_pid(Sender) ->
            _ =
                case Sender =:= ReplayPid of
                    true -> Parent ! {history_replay, self(), Sender, Result};
                    false -> ok
                end,
            loop(Parent, ParentMonitor, State, Append, Gap, Replay);
        {'DOWN', ParentMonitor, process, Parent, _} ->
            stop_replay(Replay),
            case opendsc_alarm_history_file:close(State) of
                ok -> ok;
                {error, Reason} -> exit({history_close, Reason})
            end
    end.

stop_replay(none) ->
    ok;
stop_replay(#{pid := Pid}) ->
    Monitor = monitor(process, Pid),
    unlink(Pid),
    exit(Pid, kill),
    receive
        {'DOWN', Monitor, process, Pid, _} -> ok
    end.

pause_replay(none, _) -> ok;
pause_replay(#{control := Control}, Value) -> atomics:put(Control, 1, Value).

execute_with_replay(
    {append, _} = Command,
    #{count := Count, disk_limit := Limit, path := Path} = State,
    Append,
    Gap,
    #{pid := Pid, sink := Sink} = Replay,
    Parent
) when Count >= Limit ->
    case is_process_alive(Pid) of
        false ->
            {execute(Command, State, Append, Gap), Replay};
        true ->
            stop_replay(Replay),
            case execute(Command, State, Append, Gap) of
                {continue, _, _} = Outcome ->
                    case prepare_replay(Path, Sink) of
                        {ok, NextReplay} ->
                            NewPid = replay_pid(NextReplay),
                            Parent ! {history_replay_reset, self(), NewPid},
                            NewPid ! start,
                            {Outcome, NextReplay};
                        {error, Reason} ->
                            {{stop, {error, {history_replay_snapshot, Reason}}}, none}
                    end;
                {stop, _} = Outcome ->
                    {Outcome, none}
            end
    end;
execute_with_replay(Command, State, Append, Gap, Replay, _) ->
    {execute(Command, State, Append, Gap), Replay}.

execute({append, Record}, State, Append, _) ->
    case Append(State, Record) of
        {ok, Next} -> {continue, {ok, maps:get(last_sequence, Next)}, Next};
        {error, invalid_record} = Error -> {continue, Error, State};
        {error, _} = Error -> {stop, Error}
    end;
execute({gap, From, Until}, State, _, Gap) ->
    case Gap(State, From, Until) of
        {ok, Next} -> {continue, ok, Next};
        {error, invalid_gap} = Error -> {continue, Error, State};
        {error, _} = Error -> {stop, Error}
    end;
execute({query, Options, Key}, State, _, _) ->
    case opendsc_alarm_history_file:query(State, Options, Key) of
        {error, history_unavailable} = Error -> {stop, Error};
        Result -> {continue, Result, State}
    end;
execute({reconcile_append, Sequence, Record}, State, _, _) ->
    reconcile(opendsc_alarm_history_file:reconcile_append(State, Sequence, Record), State);
execute({reconcile_gap, From, Until}, State, _, _) ->
    reconcile(opendsc_alarm_history_file:reconcile_gap(State, From, Until), State);
execute(stop, State, _, _) ->
    {stop, opendsc_alarm_history_file:close(State)};
execute(_, State, _, _) ->
    {continue, {error, invalid_request}, State}.

reconcile({error, {history_sync, _}} = Error, _) ->
    {stop, Error};
reconcile(Result, State) ->
    {continue, Result, State}.

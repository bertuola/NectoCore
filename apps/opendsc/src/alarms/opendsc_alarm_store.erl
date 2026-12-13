-module(opendsc_alarm_store).
-moduledoc <<
    "Own active alarms and coordinate transition history independently of the alarm API process.\n\n",
    "## Configuration\n\n",
    "| Parameter | Source | Type | Default | Valid values | Change class | Effect |\n",
    "| --- | --- | --- | --- | --- | --- | --- |\n",
    "| alarm_history_limit | bootstrap | Integer | 1000 | 1 through 100000 | cold | startup failure |\n",
    "| alarm_history_disk_limit | bootstrap | Integer | 100000 | 1 through 1000000 and at least alarm_history_limit | cold | startup failure |\n",
    "| alarm_history_path | bootstrap | Absolute filesystem path | required | Private Linux path outside the release | cold | startup failure |\n",
    "| alarm_memory_clear_threshold | bootstrap | Number | 0.6 | 0 through 1 and less than the os_mon raise threshold | cold | startup failure |\n",
    "| alarm_disk_clear_threshold | bootstrap | Number | 0.7 | 0 through 1 and less than the os_mon raise threshold | cold | startup failure |\n",
    "| peers[].id | peer_file | Nonempty UTF-8 string | required | At most 4096 bytes without NUL; unique within the file; duplicates and unknown fields reject the complete document | warm | document rejection |\n",
    "| peers[].addresses | peer_file | Array of literal IP addresses | none | SCTP only; one or two distinct addresses of one family; exclusive with address; count must equal local_addresses | warm | document rejection |\n",
    "| peers[].transport | peer_file | Enum | tcp | tcp or sctp | warm | document rejection |\n"
>>.
-behaviour(gen_server).
-define(HISTORY_IO_TIMEOUT, 300000).
-export([start_link/1, active/0, history/1, history_query/1, ack/2, valid/3, submit/4, condition/2]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).

-doc "Start the linked alarm state owner with validated configuration. Introduced in F5 (unreleased).".
start_link(Config) -> gen_server:start_link({local, ?MODULE}, ?MODULE, Config, []).

-doc "Return the active alarm records from the state owner. Introduced in F5 (unreleased).".
active() -> gen_server:call(?MODULE, active).

-doc "Return the requested bounded suffix of transition history. Introduced in F5 (unreleased).".
history(N) -> gen_server:call(?MODULE, {history, N}).

-doc "Query retained durable transition history. Introduced in F5 (unreleased).".
history_query(Options) ->
    try gen_server:call(?MODULE, {history_query, Options}, ?HISTORY_IO_TIMEOUT + 5000) of
        Result -> Result
    catch
        exit:{timeout, _} -> {error, history_unavailable}
    end.

-doc "Acknowledge an active key using a validated operator identity. Introduced in F5 (unreleased).".
ack(Key, Operator) -> gen_server:call(?MODULE, {ack, Key, Operator}).

-doc "Check alarm type, severity and configured managed object. Introduced in F5 (unreleased).".
valid(Type, Object, Severity) -> gen_server:call(?MODULE, {valid, Type, Object, Severity}).

-doc "Serialize an OpenDSC marker operation with its authoritative state transition. Introduced in F5 (unreleased).".
submit(Type, Object, Severity, Event) ->
    gen_server:call(?MODULE, {submit, Type, Object, Severity, Event}).

-doc "Serialize a peer or realm condition transition against the committed configuration version. Introduced in 0.1.0. Unreleased F10 addition.".
condition(Version, Action) ->
    gen_server:call(?MODULE, {condition, Version, Action}).

-doc "Initialize the alarm state owner. Introduced in F5 (unreleased).".
init(#{alarm_history_limit := Limit} = Config) ->
    case registered_catalogue() of
        {ok, Catalogue} ->
            State = #{
                state_version => 1,
                catalogue => Catalogue,
                active => #{},
                markers => #{},
                quarantined => #{},
                history => queue:new(),
                history_limit => Limit,
                environment => #{},
                environment_config => environment_config(Config),
                peers => maps:get(alarm_peers, Config, []),
                realms => maps:get(alarm_realms, Config, [])
            },
            case history_init(Config, State) of
                {error, Reason} -> {stop, Reason};
                Next -> {ok, Next}
            end;
        {error, Reason} ->
            {stop, Reason}
    end.

-doc "Handle a synchronous request to the alarm state owner. Introduced in F5 (unreleased).".
handle_call(active, _, #{active := Active} = State) ->
    {reply, maps:values(Active), State};
handle_call({history, N}, _, #{history := History, history_limit := Limit} = State) when
    is_integer(N), N >= 0, N =< Limit
->
    Items = queue:to_list(History),
    {reply, lists:nthtail(max(0, length(Items) - N), Items), State};
handle_call({history, _}, _, State) ->
    {reply, {error, invalid_limit}, State};
handle_call({history_query, Options}, From, State) ->
    history_query_call(Options, From, State);
handle_call({valid, Type, Object, Severity}, _, State) ->
    {reply, valid_alarm(Type, Object, Severity, State), State};
handle_call(reconcile_markers, _, State) ->
    reconcile_reply(reconcile_markers(State), State);
handle_call(restore_default_handler, _, State) ->
    reconcile_reply(restore_default_handler(State), State);
handle_call({submit, Type, Object, Severity, Event}, _, State) ->
    submit_call(Type, Object, Severity, Event, State);
handle_call({condition, Version, Action}, _, State) ->
    case {whereis(opendsc_config), persistent_term:get({opendsc, config}, undefined)} of
        {Authority, #{version := Version} = Snapshot} when
            is_pid(Authority), is_integer(Version), Version > 0
        ->
            {reply, Reply, Next} = condition_call(Action, State#{condition_snapshot => Snapshot}),
            {reply, Reply, maps:remove(condition_snapshot, Next)};
        _ ->
            {reply, {error, stale_configuration}, State}
    end;
handle_call({ack, Key, Operator}, _, #{active := Active} = State) ->
    case maps:find(Key, Active) of
        error ->
            {reply, {error, not_found}, State};
        {ok, #{acknowledged := true}} ->
            {reply, ok, State};
        {ok, Alarm} ->
            Updated = Alarm#{
                acknowledged => true, operator => Operator, last_changed => timestamp()
            },
            {reply, ok, transition(acknowledged, Updated, State)}
    end;
handle_call(_, _, State) ->
    {reply, {error, unsupported}, State}.

submit_call(Type, Object, Severity, Event, State) ->
    case valid_submission(Type, Object, Severity, Event, State) of
        false ->
            {reply, {error, invalid_alarm}, State};
        true ->
            Key = {Type, Object},
            case requires_measurement(Key, Event, State) of
                true ->
                    {reply, {error, measurement_required}, State};
                false ->
                    {Reply, Next} = submit_event(Key, Event, State),
                    {reply, Reply, Next}
            end
    end.

condition_call({raise, Type, Object, Severity}, State) when
    Type =:= peer_down;
    Type =:= realm_unreachable;
    Type =:= duplicate_peer_connection;
    Type =:= peer_overloaded;
    Type =:= local_overload;
    Type =:= capabilities_exchange_failed
->
    Event = {set_alarm, {{opendsc_alarm, Type, Object}, #{severity => Severity, details => #{}}}},
    submit_call(Type, Object, Severity, Event, State);
condition_call({clear, Type, Object}, State) when
    Type =:= peer_down;
    Type =:= realm_unreachable;
    Type =:= duplicate_peer_connection;
    Type =:= peer_overloaded;
    Type =:= local_overload;
    Type =:= capabilities_exchange_failed
->
    Event = {clear_alarm, {opendsc_alarm, Type, Object}},
    case valid_submission(Type, Object, major, Event, State) of
        true ->
            submit_call(Type, Object, major, Event, State);
        false ->
            case nexgen_alarm_catalogue:valid(Type, Object, major, maps:get(catalogue, State)) of
                true -> {reply, {error, not_found}, State};
                false -> {reply, {error, invalid_alarm}, State}
            end
    end;
condition_call(_, State) ->
    {reply, {error, invalid_alarm}, State}.

-doc "Handle an asynchronous notification to the alarm state owner. Introduced in F5 (unreleased).".
handle_cast(reconcile_markers, State) ->
    case reconcile_markers(State) of
        {ok, Next} -> {noreply, Next};
        {error, _} -> {noreply, State}
    end;
handle_cast(
    {namespace_set, Manager, {opendsc_alarm, Type, Object}, Description},
    #{markers := Markers, quarantined := Quarantined} = State
) ->
    Key = {Type, Object},
    case
        {Manager =:= whereis(alarm_handler), maps:find(Key, Markers), maps:is_key(Key, Quarantined)}
    of
        {false, _, _} ->
            {noreply, State};
        {true, {ok, Token}, false} when Description =:= {opendsc_marker, Token} ->
            {noreply, State};
        {true, _, true} ->
            {noreply, State};
        {true, error, false} ->
            integration_error(alarm_identity_collision),
            {noreply, State};
        _ ->
            integration_error(alarm_identity_collision),
            {noreply, State#{quarantined => Quarantined#{Key => violation}}}
    end;
handle_cast(
    {namespace_clear, Manager, {opendsc_alarm, Type, Object} = Id},
    #{markers := Markers, quarantined := Quarantined} = State
) ->
    Key = {Type, Object},
    case
        {Manager =:= whereis(alarm_handler), maps:find(Key, Markers), maps:is_key(Key, Quarantined)}
    of
        {true, {ok, Token}, false} ->
            {noreply, validate_marker_after_clear(Manager, Key, Id, Token, State)};
        _ ->
            {noreply, State}
    end;
handle_cast({alarm_event, Manager, Event}, State) when is_pid(Manager) ->
    case Manager =:= whereis(alarm_handler) of
        true -> handle_cast({alarm_event, Event}, State);
        false -> {noreply, State}
    end;
handle_cast({environment_sample, Manager, Worker, Generation, Result}, State) ->
    case Manager =:= whereis(alarm_handler) of
        true -> {noreply, environment_result(Worker, Generation, Result, State)};
        false -> {noreply, State}
    end;
handle_cast({alarm_event, {initial_alarms, Alarms}}, State) ->
    {noreply,
        lists:foldl(
            fun(Alarm, Acc) -> process_event({set_alarm, Alarm}, Acc) end,
            State,
            lists:reverse(Alarms)
        )};
handle_cast({alarm_event, Event}, State) ->
    {noreply, process_event(Event, State)};
handle_cast(_, State) ->
    {noreply, State}.

-doc "Handle an ordinary message delivered to the alarm state owner. Introduced in F5 (unreleased).".
handle_info({history_worker, Pid, Result}, State) ->
    {noreply, history_ready(Pid, Result, State)};
handle_info({history_worker, Pid, Ref, Result}, State) ->
    {noreply, history_result(Pid, Ref, Result, State)};
handle_info({history_replay, Worker, Replay, Result}, State) ->
    {noreply, history_replay_result(Worker, Replay, Result, State)};
handle_info({history_replay_reset, Worker, Replay}, State) ->
    {noreply, history_replay_reset(Worker, Replay, State)};
handle_info({'DOWN', Monitor, process, Pid, Reason}, State) ->
    {noreply, environment_down(Pid, Monitor, history_down(Pid, Monitor, Reason, State))};
handle_info({environment_sample_failed, Pid, Generation}, State) ->
    {noreply, environment_result(Pid, Generation, {error, barrier_failed}, State)};
handle_info({timeout, Ref, {environment_retry, Key}}, State) ->
    {noreply, environment_retry(Ref, Key, State)};
handle_info({timeout, Ref, {environment_sample, Key}}, State) ->
    {noreply, environment_timeout(Ref, Key, State)};
handle_info({timeout, Ref, history_retry}, State) ->
    {noreply, history_retry(Ref, State)};
handle_info({timeout, Ref, history_operation}, State) ->
    {noreply, history_timeout(Ref, State)};
handle_info({timeout, Ref, {history_log, Token}}, State) ->
    {noreply, history_log_timeout(Ref, Token, State)};
handle_info(_, State) ->
    {noreply, State}.
-doc "Terminate the alarm state owner. Introduced in F5 (unreleased).".
terminate(_, State) ->
    maps:foreach(fun(_, Entry) -> environment_cancel(Entry) end, maps:get(environment, State)),
    case maps:get(persistence, State, undefined) of
        #{worker := Pid, logs := Logs} when is_pid(Pid) ->
            exit(Pid, kill),
            history_flush_logs(Logs);
        #{logs := Logs} ->
            history_flush_logs(Logs);
        _ ->
            ok
    end,
    ok.
-doc "Preserve the alarm state owner state during a code change. Introduced in F5 (unreleased).".
code_change(_, #{state_version := 1} = State, _) ->
    {ok, State};
code_change(_, State, _) when is_map(State), not is_map_key(state_version, State) ->
    case registered_catalogue() of
        {ok, Catalogue} -> {ok, State#{state_version => 1, catalogue => Catalogue}};
        {error, _} = Error -> Error
    end;
code_change(_, _, _) ->
    {error, unsupported_state_version}.

registered_catalogue() ->
    case opendsc_catalogue_coordinator:snapshot() of
        {ok, #{alarms := #{version := 1} = Catalogue}} ->
            {ok, Catalogue};
        {error, _} = Error ->
            Error
    end.

process_event(
    {set_alarm, {{opendsc_alarm, _, _}, {opendsc_marker, _}}},
    State
) ->
    State;
process_event(
    {set_alarm, {{opendsc_alarm, Type, Object}, #{severity := Severity, details := Details}}},
    State
) ->
    case
        valid_alarm(Type, Object, Severity, State) andalso
            nexgen_alarm_catalogue:valid_details(Details, maps:get(catalogue, State))
    of
        true ->
            set_alarm(Type, Object, Severity, Details, State);
        false ->
            integration_error(invalid_alarm),
            State
    end;
process_event({clear_alarm, {opendsc_alarm, Type, Object}} = Event, State) ->
    case valid_submission(Type, Object, major, Event, State) of
        true ->
            clear_alarm({Type, Object}, State);
        false ->
            integration_error(invalid_alarm),
            State
    end;
process_event({set_alarm, {_, _}} = Event, State) ->
    environment_event(Event, State);
process_event({clear_alarm, _} = Event, State) ->
    environment_event(Event, State);
process_event(_, State) ->
    integration_error(unsupported_alarm),
    State.

environment_config(Config) ->
    Base = #{
        memory_threshold => maps:get(alarm_memory_clear_threshold, Config, 0.6),
        disk_threshold => maps:get(alarm_disk_clear_threshold, Config, 0.7),
        disk_lock_context =>
            {
                maps:get(alarm_history_path, Config, undefined),
                maps:get(alarm_history_release_root, Config, undefined)
            },
        retry_ms => 5000
    },
    maps:merge(Base, environment_test_options(Config)).

-ifdef(TEST).
environment_test_options(Config) ->
    Options =
        case maps:find(environment_sampler, Config) of
            {ok, Sampler} -> #{sampler => Sampler};
            error -> #{}
        end,
    RetryOptions =
        case maps:find(environment_retry_ms, Config) of
            {ok, Retry} -> Options#{retry_ms => Retry};
            error -> Options
        end,
    LockOptions =
        case maps:find(environment_disk_lock_context, Config) of
            {ok, Context} -> RetryOptions#{disk_lock_context => Context};
            error -> RetryOptions
        end,
    LockOptions#{
        discovery => maps:get(environment_discovery, Config, false),
        disk_discovery => maps:get(environment_disk_discovery, Config, false)
    }.
-else.
environment_test_options(_) -> #{discovery => true, disk_discovery => true}.
-endif.

environment_event(Event, State0) ->
    State = environment_invalidate_discovery(Event, State0),
    case opendsc_alarm_environment:classify(Event) of
        {raise, Type, Object} ->
            Key = {Type, Object},
            {Reply, Raised} = submit_event(
                Key,
                {set_alarm, {{opendsc_alarm, Type, Object}, #{severity => major, details => #{}}}},
                State
            ),
            case Reply of
                ok -> ok;
                {error, _} -> integration_error(alarm_environment_raise_failed)
            end,
            environment_reasserted(Key, Raised);
        {sample, Type, Object} ->
            Key = {Type, Object},
            case maps:is_key(Key, maps:get(active, State)) of
                true -> environment_start(Key, environment_remove(Key, State));
                false -> State
            end;
        {error, invalid_identity} ->
            integration_error(invalid_environmental_identity),
            State;
        ignore ->
            State
    end.

environment_reasserted(Key, #{environment := Environment} = State) ->
    case maps:is_key(Key, Environment) of
        true -> environment_schedule(Key, environment_remove(Key, State));
        false -> State
    end.

environment_reconcile(#{active := Active} = State) ->
    Resampled = maps:fold(
        fun
            ({Type, _} = Key, _, Acc) when
                Type =:= memory_high; Type =:= disk_almost_full
            ->
                environment_start(Key, environment_remove(Key, Acc));
            (_, _, Acc) ->
                Acc
        end,
        State,
        Active
    ),
    Config = maps:get(environment_config, State),
    AfterMemory =
        case maps:get(discovery, Config) of
            true ->
                Key = {memory_discovery, {node, node()}},
                environment_start(Key, environment_remove(Key, Resampled));
            false ->
                Resampled
        end,
    case maps:get(disk_discovery, Config) of
        true ->
            DiskKey = {disk_discovery, {node, node()}},
            environment_start(DiskKey, environment_remove(DiskKey, AfterMemory));
        false ->
            AfterMemory
    end.

environment_invalidate_discovery(Event, State) ->
    case opendsc_alarm_environment:classify(Event) of
        {_, memory_high, Object} ->
            environment_invalidate_key({memory_discovery, Object}, State);
        {_, disk_almost_full, _} ->
            environment_invalidate_key({disk_discovery, {node, node()}}, State);
        _ ->
            State
    end.

environment_invalidate_key(Key, State) ->
    case maps:find(Key, maps:get(environment, State)) of
        {ok, #{worker := _}} ->
            environment_schedule(Key, environment_remove(Key, State));
        _ ->
            State
    end.

environment_start(Key, #{environment := Environment, environment_config := Config} = State) ->
    Parent = self(),
    Manager = whereis(alarm_handler),
    Generation = make_ref(),
    {Pid, Monitor} = spawn_monitor(fun() ->
        Worker = self(),
        _ = spawn(fun() -> environment_guard(Parent, Worker) end),
        Result = environment_measure(Key, Config),
        % Deliver through the event manager so earlier native sets precede the sample.
        Barrier =
            try
                gen_event:call(
                    Manager,
                    opendsc_alarm_handler,
                    {environment_sample, Parent, Worker, Generation, Result}
                )
            catch
                exit:Reason -> {error, Reason}
            end,
        _ =
            case Barrier of
                ok -> ok;
                _ -> Parent ! {environment_sample_failed, Worker, Generation}
            end,
        receive
            stop_environment_sample -> ok
        after infinity -> ok
        end
    end),
    Timer = erlang:start_timer(2000, self(), {environment_sample, Key}),
    State#{
        environment => Environment#{
            Key => #{
                generation => Generation, worker => Pid, monitor => Monitor, timer => Timer
            }
        }
    }.

environment_guard(Owner, Worker) ->
    OwnerMonitor = monitor(process, Owner),
    WorkerMonitor = monitor(process, Worker),
    receive
        {'DOWN', OwnerMonitor, process, Owner, _} -> exit(Worker, kill);
        {'DOWN', WorkerMonitor, process, Worker, _} -> ok
    end.

environment_measure(Key, #{sampler := Sampler}) ->
    Sampler(Key, self());
environment_measure({memory_discovery, _}, _) ->
    opendsc_alarm_memory:sample_raise(1000);
environment_measure({memory_high, _}, #{memory_threshold := Threshold}) ->
    opendsc_alarm_memory:sample_clear(1000, Threshold);
environment_measure({disk_discovery, _}, #{disk_lock_context := Lock}) ->
    opendsc_alarm_disk_snapshot:sample(1000, Lock);
environment_measure(
    {disk_almost_full, {disk, Mount}}, #{disk_threshold := Threshold, disk_lock_context := Lock}
) ->
    opendsc_alarm_disk_snapshot:sample_clear(Mount, Threshold, 1000, Lock).

environment_result(Pid, Generation, Result, #{environment := Environment} = State) ->
    case environment_lookup(Pid, Generation, Environment) of
        {ok, Key, Entry} ->
            environment_cancel(Entry),
            Next = State#{environment => maps:remove(Key, Environment)},
            environment_apply(Key, Result, Next);
        error ->
            State
    end.

environment_lookup(Pid, Generation, Environment) ->
    maps:fold(
        fun
            (Key, #{worker := Worker, generation := Current} = Entry, error) when
                Worker =:= Pid, Current =:= Generation
            ->
                {ok, Key, Entry};
            (_, _, Acc) ->
                Acc
        end,
        error,
        Environment
    ).

environment_apply({memory_discovery, _}, raise, State) ->
    environment_event({set_alarm, {system_memory_high_watermark, []}}, State);
environment_apply({memory_discovery, _}, normal, State) ->
    State;
environment_apply({disk_discovery, _}, {ok, Mounts}, State) when is_list(Mounts) ->
    lists:foldl(
        fun(Mount, Acc) ->
            environment_event(
                {set_alarm, {{disk_almost_full, unicode:characters_to_list(Mount)}, []}}, Acc
            )
        end,
        State,
        Mounts
    );
environment_apply({Type, Object} = Key, clear, State) ->
    NextState =
        case Type of
            memory_high ->
                environment_invalidate_discovery(
                    {clear_alarm, system_memory_high_watermark}, State
                );
            disk_almost_full ->
                environment_invalidate_key({disk_discovery, {node, node()}}, State);
            _ ->
                State
        end,
    case submit_event(Key, {clear_alarm, {opendsc_alarm, Type, Object}}, NextState) of
        {ok, Next} ->
            Next;
        {{error, _}, Next} ->
            integration_error(alarm_environment_clear_failed),
            environment_schedule(Key, Next)
    end;
environment_apply(Key, retain, State) ->
    environment_schedule(Key, State);
environment_apply(Key, {error, Reason}, State) when
    Reason =:= timeout;
    Reason =:= command_timeout;
    Reason =:= command_busy;
    Reason =:= timeout_unavailable;
    Reason =:= unsupported_timeout;
    Reason =:= flock_unavailable;
    Reason =:= unsupported_flock;
    Reason =:= shell_unavailable;
    Reason =:= head_unavailable;
    Reason =:= unsupported_head;
    Reason =:= systemd_unavailable;
    Reason =:= cgroup_unavailable;
    Reason =:= systemd_service_failed;
    Reason =:= systemctl_unavailable;
    Reason =:= service_unavailable;
    Reason =:= service_timeout;
    Reason =:= service_authentication_failed;
    Reason =:= credentials_unavailable;
    Reason =:= invalid_response;
    Reason =:= invalid_request;
    Reason =:= unsafe_service_configuration;
    Reason =:= lock_unavailable;
    Reason =:= lock_required;
    Reason =:= command_unavailable;
    Reason =:= command_failed;
    Reason =:= output_too_large;
    Reason =:= invalid_threshold
->
    opendsc_log:emit(<<"diameter.integration.error">>, #{
        reason => alarm_environment_sample_failed, reason_detail => Reason
    }),
    environment_schedule(Key, State);
environment_apply(Key, _, State) ->
    integration_error(alarm_environment_sample_failed),
    environment_schedule(Key, State).

environment_schedule(Key, #{environment := Environment, environment_config := Config} = State) ->
    Ref = erlang:start_timer(maps:get(retry_ms, Config), self(), {environment_retry, Key}),
    State#{environment => Environment#{Key => #{timer => Ref}}}.

environment_retry(Ref, Key, #{environment := Environment} = State) ->
    case maps:find(Key, Environment) of
        {ok, #{timer := Ref}} ->
            Next = State#{environment => maps:remove(Key, Environment)},
            case environment_retry_needed(Key, Next) of
                true -> environment_start(Key, Next);
                false -> Next
            end;
        _ ->
            State
    end.

environment_retry_needed({memory_discovery, Object}, #{active := Active}) ->
    not maps:is_key({memory_high, Object}, Active);
environment_retry_needed({disk_discovery, _}, _) ->
    true;
environment_retry_needed(Key, #{active := Active}) ->
    maps:is_key(Key, Active).

environment_timeout(Ref, Key, #{environment := Environment} = State) ->
    case maps:find(Key, Environment) of
        {ok, #{timer := Ref, worker := _} = Entry} ->
            environment_cancel(Entry),
            integration_error(alarm_environment_sample_failed),
            environment_schedule(Key, State#{environment => maps:remove(Key, Environment)});
        _ ->
            State
    end.

environment_down(Pid, Monitor, #{environment := Environment} = State) ->
    case
        maps:fold(
            fun
                (Key, #{worker := Worker, monitor := Current} = Entry, error) when
                    Worker =:= Pid, Current =:= Monitor
                ->
                    {ok, Key, Entry};
                (_, _, Acc) ->
                    Acc
            end,
            error,
            Environment
        )
    of
        {ok, Key, Entry} ->
            environment_cancel(Entry),
            integration_error(alarm_environment_sample_failed),
            environment_schedule(Key, State#{environment => maps:remove(Key, Environment)});
        error ->
            State
    end.

environment_remove(Key, #{environment := Environment} = State) ->
    case maps:take(Key, Environment) of
        {Entry, Remaining} ->
            environment_cancel(Entry),
            State#{environment => Remaining};
        error ->
            State
    end.

environment_cancel(Entry) ->
    _ =
        case maps:find(timer, Entry) of
            {ok, Timer} -> erlang:cancel_timer(Timer);
            error -> ok
        end,
    case Entry of
        #{worker := Pid, monitor := Monitor} ->
            erlang:demonitor(Monitor, [flush]),
            exit(Pid, kill);
        _ ->
            ok
    end,
    ok.

set_alarm(Type, Object, Severity, Details, #{active := Active} = State) ->
    Key = {Type, Object},
    case maps:find(Key, Active) of
        error ->
            {ok, Definition} = nexgen_alarm_catalogue:lookup(Type, maps:get(catalogue, State)),
            Time = timestamp(),
            Alarm = Definition#{
                key => Key,
                severity => Severity,
                details => Details,
                first_raised => Time,
                last_changed => Time,
                cleared_at => undefined,
                acknowledged => false,
                operator => undefined
            },
            transition(raised, Alarm, State);
        {ok, #{severity := Severity, details := Details}} ->
            State;
        {ok, Alarm} ->
            Updated =
                case severity_rank(Severity) > severity_rank(maps:get(severity, Alarm)) of
                    true -> Alarm#{acknowledged => false, operator => undefined};
                    false -> Alarm
                end,
            transition(
                changed,
                Updated#{severity => Severity, details => Details, last_changed => timestamp()},
                State
            )
    end.

clear_alarm(Key, #{active := Active} = State) ->
    case maps:find(Key, Active) of
        error ->
            State;
        {ok, Alarm} ->
            Time = timestamp(),
            transition(cleared, Alarm#{cleared_at => Time, last_changed => Time}, State)
    end.

transition(
    Kind,
    #{key := Key} = Alarm,
    #{active := Active, history := History, history_limit := Limit} = State
) ->
    NextActive =
        case Kind of
            cleared -> maps:remove(Key, Active);
            _ -> Active#{Key => Alarm}
        end,
    Record = #{transition => Kind, alarm => Alarm, transition_id => crypto:strong_rand_bytes(16)},
    NextHistory = queue:in(Record, History),
    Trimmed =
        case queue:len(NextHistory) > Limit of
            true -> element(2, queue:out(NextHistory));
            false -> NextHistory
        end,
    history_transition(
        Record,
        State#{active => NextActive, history => Trimmed}
    ).

history_init(
    #{
        alarm_history_path := Path,
        alarm_history_release_root := Release,
        alarm_history_limit := Limit,
        alarm_history_disk_limit := DiskLimit
    } = Config,
    State
) ->
    {ok, Retry} = opendsc_alarm_history_retry:new(Limit, undefined),
    Persistence = maps:merge(
        #{
            path => Path,
            release => Release,
            memory_limit => Limit,
            disk_limit => DiskLimit,
            retry => Retry,
            worker => undefined,
            monitor => undefined,
            operation => undefined,
            timer => undefined,
            retry_timer => undefined,
            loaded => false,
            logs => #{},
            key => crypto:strong_rand_bytes(32),
            io_timeout => max(60000, DiskLimit * 3 div 10)
        },
        history_test_options(Config)
    ),
    history_start(State#{persistence => Persistence});
history_init(Config, State) ->
    case
        maps:is_key(alarm_history_path, Config) orelse
            maps:is_key(alarm_history_release_root, Config)
    of
        true -> {error, invalid_history_configuration};
        false -> State
    end.

history_start(#{persistence := P} = State) ->
    {Pid, Monitor} = history_start_worker(P),
    Timer = erlang:start_timer(maps:get(io_timeout, P), self(), history_operation),
    State#{
        persistence => P#{
            worker => Pid,
            monitor => Monitor,
            operation => starting,
            timer => Timer,
            retry_timer => undefined
        }
    }.

history_transition(Record, State) ->
    case maps:find(persistence, State) of
        error ->
            emit_transition(Record, false),
            State;
        {ok, P} ->
            Token = make_ref(),
            Timer = erlang:start_timer(1000, self(), {history_log, Token}),
            Logs = maps:get(logs, P),
            Item = Record#{history_log_token => Token},
            case opendsc_alarm_history_retry:enqueue(maps:get(retry, P), Item) of
                {ok, Retry, Dropped} ->
                    Next = State#{
                        persistence => P#{
                            retry => Retry, logs => Logs#{Token => {Timer, Record}}
                        }
                    },
                    case Dropped of
                        none ->
                            history_pump(Next);
                        {dropped, Lost} ->
                            integration_error(alarm_history_gap),
                            history_pump(history_log_record(Lost, Next))
                    end
            end
    end.

history_ready(
    Pid,
    {ready, #{last_sequence := Last, history := Loaded, replay := Replay}},
    #{persistence := #{worker := Pid, operation := starting} = P} = State
) ->
    cancel_history_timer(P),
    {Retry, History} =
        case maps:get(loaded, P) of
            false ->
                Current = queue:to_list(maps:get(history, State)),
                Combined = [Record || {_, Record} <- Loaded] ++ Current,
                Limit = maps:get(history_limit, State),
                Window = lists:nthtail(max(0, length(Combined) - Limit), Combined),
                {(maps:get(retry, P))#{last => Last}, queue:from_list(Window)};
            true ->
                {maps:get(retry, P), maps:get(history, State)}
        end,
    history_pump(State#{
        history => History,
        persistence => P#{
            retry => Retry,
            loaded => true,
            operation => undefined,
            timer => undefined,
            replay => Replay,
            replay_error => false
        }
    });
history_ready(Pid, {error, Reason}, #{persistence := #{worker := Pid} = P} = State) ->
    history_start_error(Reason),
    cancel_history_timer(P),
    State#{persistence => P#{operation => failed, timer => undefined}};
history_ready(_, _, State) ->
    State.

history_replay_result(
    Worker,
    Replay,
    {error, _},
    #{persistence := #{worker := Worker, replay := Replay} = P} = State
) ->
    case maps:get(replay_error, P) of
        false -> integration_error(alarm_history_replay_unavailable);
        true -> ok
    end,
    State#{persistence => P#{replay_error => true}};
history_replay_result(
    Worker,
    Replay,
    complete,
    #{persistence := #{worker := Worker, replay := Replay} = P} = State
) ->
    State#{persistence => P#{replay => none, replay_error => false}};
history_replay_result(_, _, _, State) ->
    State.

history_replay_reset(Worker, Replay, #{persistence := #{worker := Worker} = P} = State) ->
    State#{persistence => P#{replay => Replay, replay_error => false}};
history_replay_reset(_, _, State) ->
    State.

history_pump(
    #{persistence := #{operation := undefined, worker := Pid, loaded := true} = P} = State
) when
    is_pid(Pid)
->
    case opendsc_alarm_history_retry:next(maps:get(retry, P)) of
        empty ->
            State;
        busy ->
            State;
        {error, sequence_exhausted} ->
            integration_error(alarm_history_sequence_exhausted),
            State;
        {Command, Retry} ->
            Ref = make_ref(),
            ok = opendsc_alarm_history_worker:request(Pid, Ref, Command),
            Timer = erlang:start_timer(maps:get(io_timeout, P), self(), history_operation),
            State#{
                persistence => P#{
                    retry => Retry, operation => {write, Ref, Command}, timer => Timer
                }
            }
    end;
history_pump(State) ->
    State.

history_query_call(
    Options,
    From,
    #{
        persistence := #{
            worker := Pid, operation := undefined, loaded := true, retry := Retry
        } = P
    } = State
) when is_pid(Pid) ->
    case opendsc_alarm_history_retry:next(Retry) of
        empty ->
            Ref = make_ref(),
            ok = opendsc_alarm_history_worker:request(Pid, Ref, {query, Options, maps:get(key, P)}),
            Timer = erlang:start_timer(maps:get(io_timeout, P), self(), history_operation),
            {noreply, State#{
                persistence => P#{
                    operation => {query, Ref, From}, timer => Timer
                }
            }};
        _ ->
            {reply, {error, history_unavailable}, State}
    end;
history_query_call(_, _, State) ->
    {reply, {error, history_unavailable}, State}.

history_result(
    Pid,
    Ref,
    Result,
    #{
        persistence := #{
            worker := Pid, operation := {query, Ref, From}
        } = P
    } = State
) ->
    cancel_history_timer(P),
    gen_server:reply(From, Result),
    case Result of
        {error, history_unavailable} -> history_fail(State);
        _ -> history_pump(State#{persistence => P#{operation => undefined, timer => undefined}})
    end;
history_result(
    Pid,
    Ref,
    Result,
    #{
        persistence := #{
            worker := Pid, operation := {write, Ref, Command}, retry := Retry
        } = P
    } = State
) ->
    cancel_history_timer(P),
    case opendsc_alarm_history_retry:resolve(Retry, Result) of
        {ok, NextRetry} ->
            Next = State#{
                persistence => P#{
                    retry => NextRetry, operation => undefined, timer => undefined
                }
            },
            history_pump(history_log_command(Command, Result, Next));
        {error, unexpected_result} ->
            history_fail(State)
    end;
history_result(_, _, _, State) ->
    State.

history_log_command({append, Record}, {ok, _}, State) ->
    history_log_record(Record, State);
history_log_command({reconcile_append, _, Record}, {ok, already_durable}, State) ->
    history_log_record(Record, State);
history_log_command(_, _, State) ->
    State.

history_log_record(#{history_log_token := Token}, State) ->
    history_emit_log(Token, State);
history_log_record(_, State) ->
    State.

history_log_timeout(Ref, Token, #{persistence := #{logs := Logs}} = State) ->
    case maps:find(Token, Logs) of
        {ok, {Ref, _}} ->
            integration_error(alarm_history_not_durable),
            history_emit_log(Token, State);
        _ ->
            State
    end;
history_log_timeout(_, _, State) ->
    State.

history_emit_log(Token, #{persistence := #{logs := Logs} = P} = State) ->
    case maps:take(Token, Logs) of
        {{Timer, Record}, Rest} ->
            _ = erlang:cancel_timer(Timer),
            emit_transition(Record, false),
            State#{persistence => P#{logs => Rest}};
        error ->
            State
    end.

history_flush_logs(Logs) when map_size(Logs) =:= 0 ->
    ok;
history_flush_logs(Logs) ->
    integration_error(alarm_history_not_durable),
    maps:foreach(
        fun(_, {Timer, Record}) ->
            _ = erlang:cancel_timer(Timer),
            emit_transition(Record, false)
        end,
        Logs
    ).

history_timeout(Ref, #{persistence := #{timer := Ref} = P} = State) ->
    case maps:get(operation, P) of
        {query, _, From} -> gen_server:reply(From, {error, history_unavailable});
        _ -> ok
    end,
    history_fail(State);
history_timeout(_, State) ->
    State.

history_fail(#{persistence := P} = State) ->
    integration_error(alarm_history_unavailable),
    cancel_history_timer(P),
    case maps:get(worker, P) of
        Pid when is_pid(Pid) -> exit(Pid, kill);
        _ -> ok
    end,
    Retry = opendsc_alarm_history_retry:uncertain(maps:get(retry, P)),
    State#{persistence => P#{retry => Retry, operation => failed, timer => undefined}}.

-ifdef(TEST).
history_test_options(Config) ->
    maps:with([history_worker_hook, history_replay_sink, io_timeout], Config).

history_start_worker(#{history_worker_hook := Hook} = P) ->
    opendsc_alarm_history_worker:start_replaying_test(
        maps:get(path, P),
        maps:get(release, P),
        maps:get(memory_limit, P),
        maps:get(disk_limit, P),
        Hook,
        maps:get(history_replay_sink, P, fun opendsc_alarm_log:stdout/1)
    );
history_start_worker(#{history_replay_sink := Sink} = P) ->
    opendsc_alarm_history_worker:start_replaying_test(
        maps:get(path, P),
        maps:get(release, P),
        maps:get(memory_limit, P),
        maps:get(disk_limit, P),
        fun(_) -> ok end,
        Sink
    );
history_start_worker(P) ->
    history_start_worker_normal(P).
-else.
history_test_options(_) -> #{}.
history_start_worker(P) -> history_start_worker_normal(P).
-endif.

history_start_worker_normal(P) ->
    opendsc_alarm_history_worker:start_replaying(
        maps:get(path, P),
        maps:get(release, P),
        maps:get(memory_limit, P),
        maps:get(disk_limit, P)
    ).

history_down(Pid, Monitor, _, #{persistence := #{worker := Pid, monitor := Monitor} = P} = State) ->
    cancel_history_timer(P),
    case maps:get(operation, P) of
        {query, _, From} -> gen_server:reply(From, {error, history_unavailable});
        _ -> ok
    end,
    case maps:get(operation, P) of
        failed -> ok;
        _ -> integration_error(alarm_history_unavailable)
    end,
    Retry = opendsc_alarm_history_retry:uncertain(maps:get(retry, P)),
    RetryTimer = erlang:start_timer(1000, self(), history_retry),
    State#{
        persistence => P#{
            retry => Retry,
            worker => undefined,
            monitor => undefined,
            operation => undefined,
            timer => undefined,
            retry_timer => RetryTimer
        }
    };
history_down(_, _, _, State) ->
    State.

history_retry(Ref, #{persistence := #{retry_timer := Ref, worker := undefined}} = State) ->
    history_start(State);
history_retry(_, State) ->
    State.

cancel_history_timer(#{timer := Timer}) when is_reference(Timer) ->
    _ = erlang:cancel_timer(Timer),
    ok;
cancel_history_timer(_) ->
    ok.

valid_alarm(Type, Object, Severity, State) ->
    nexgen_alarm_catalogue:valid(Type, Object, Severity, maps:get(catalogue, State)) andalso
        configured_object(Type, Object, State).

valid_submission(Type, Object, Severity, {clear_alarm, {opendsc_alarm, Type, Object}}, State) ->
    valid_alarm(Type, Object, Severity, State) orelse
        (nexgen_alarm_catalogue:valid(Type, Object, Severity, maps:get(catalogue, State)) andalso
            maps:is_key({Type, Object}, maps:get(active, State)));
valid_submission(Type, Object, Severity, _, State) ->
    valid_alarm(Type, Object, Severity, State).

configured_object(sctp_path_down, {peer, Object}, State) ->
    case binary:matches(Object, <<"/">>) of
        [] ->
            false;
        Matches ->
            {Position, _} = lists:last(Matches),
            PeerId = binary:part(Object, 0, Position),
            Address = binary:part(Object, Position + 1, byte_size(Object) - Position - 1),
            case inet:parse_strict_address(binary_to_list(Address)) of
                {ok, Remote} ->
                    case configuration_snapshot(State) of
                        #{peer_revisions := Revisions, operational := #{peers := Peers}} ->
                            maps:is_key(PeerId, Revisions) andalso
                                lists:any(
                                    fun
                                        (#{id := Id, transport := sctp, addresses := Addresses}) ->
                                            Id =:= PeerId andalso lists:member(Remote, Addresses);
                                        (_) ->
                                            false
                                    end,
                                    Peers
                                );
                        undefined ->
                            lists:member(PeerId, maps:get(peers, State));
                        _ ->
                            false
                    end;
                {error, _} ->
                    false
            end
    end;
configured_object(_, {peer, Id}, State) ->
    case configuration_snapshot(State) of
        #{peer_revisions := PeerRevisions} ->
            maps:is_key(Id, PeerRevisions);
        _ ->
            lists:member(Id, maps:get(peers, State))
    end;
configured_object(_, {realm, Realm}, State) ->
    case configuration_snapshot(State) of
        #{routing := #{realms := Realms}} ->
            maps:is_key(Realm, Realms);
        _ ->
            lists:member(Realm, maps:get(realms, State))
    end;
configured_object(_, _, _) ->
    true.

configuration_snapshot(State) ->
    case maps:find(condition_snapshot, State) of
        {ok, Snapshot} -> Snapshot;
        error -> persistent_term:get({opendsc, config}, undefined)
    end.

requires_measurement({Type, _} = Key, {clear_alarm, _}, #{active := Active}) when
    Type =:= memory_high; Type =:= disk_almost_full
->
    maps:is_key(Key, Active);
requires_measurement(_, _, _) ->
    false.

emit_transition(
    Record,
    false
) ->
    opendsc_alarm_log:emit(Record).

severity_rank(warning) -> 1;
severity_rank(minor) -> 2;
severity_rank(major) -> 3;
severity_rank(critical) -> 4.

timestamp() -> erlang:system_time(microsecond).
integration_error(Reason) ->
    opendsc_log:emit(<<"diameter.integration.error">>, #{reason => Reason}).

history_start_error(history_writer_busy) ->
    opendsc_log:emit(<<"diameter.integration.error">>, #{
        reason => alarm_history_unavailable,
        reason_detail => history_writer_busy
    });
history_start_error(_) ->
    integration_error(alarm_history_unavailable).

reconcile_reply({ok, Next}, _) -> {reply, ok, Next};
reconcile_reply({error, _} = Error, State) -> {reply, Error, State}.

restore_default_handler(State) ->
    case whereis(alarm_handler) of
        undefined -> {error, unavailable};
        Manager -> restore_default_handler(Manager, State)
    end.

restore_default_handler(Manager, State) ->
    try
        Handlers = gen_event:which_handlers(Manager),
        case lists:member(alarm_handler, Handlers) of
            true ->
                reconcile_markers(Manager, State);
            false ->
                case gen_event:add_handler(Manager, alarm_handler, []) of
                    ok -> reconcile_markers(Manager, State);
                    {error, _} -> {error, unavailable}
                end
        end
    catch
        exit:{noproc, _} -> {error, unavailable};
        exit:{normal, _} -> {error, unavailable};
        exit:{shutdown, _} -> {error, unavailable};
        exit:{{shutdown, _}, _} -> {error, unavailable}
    end.

submit_event(Key, _Event, #{quarantined := Quarantined} = State) when
    is_map_key(Key, Quarantined)
->
    case maps:get(Key, Quarantined) of
        unavailable -> {{error, unavailable}, State};
        _ -> {{error, alarm_identity_collision}, State}
    end;
submit_event({Type, Object} = Key, Event, #{markers := Markers} = State) ->
    Id = {opendsc_alarm, Type, Object},
    case whereis(alarm_handler) of
        undefined -> {{error, unavailable}, State};
        Manager -> submit_to_manager(Manager, Key, Id, Event, Markers, State)
    end.

submit_to_manager(Manager, Key, Id, Event, Markers, State) ->
    try
        Handlers = gen_event:which_handlers(Manager),
        case
            lists:member(alarm_handler, Handlers) andalso
                lists:member(opendsc_alarm_handler, Handlers)
        of
            false ->
                {{error, unavailable}, State};
            true ->
                case gen_event:call(Manager, alarm_handler, get_alarms) of
                    Alarms when is_list(Alarms) ->
                        Matches = [Description || {AlarmId, Description} <- Alarms, AlarmId =:= Id],
                        test_snapshot_hook(State),
                        submit_checked(
                            Manager, Key, Id, Event, maps:find(Key, Markers), Matches, State
                        );
                    _ ->
                        {{error, unavailable}, State}
                end
        end
    catch
        exit:{noproc, _} -> {{error, unavailable}, State};
        exit:{normal, _} -> {{error, unavailable}, State};
        exit:{shutdown, _} -> {{error, unavailable}, State};
        exit:{{shutdown, _}, _} -> {{error, unavailable}, State}
    end.

submit_checked(
    Manager,
    Key,
    Id,
    {set_alarm, _} = Event,
    error,
    [],
    #{markers := Markers, quarantined := Quarantined} = State
) ->
    Token = make_ref(),
    ok = gen_event:sync_notify(Manager, {set_alarm, {Id, {opendsc_marker, Token}}}),
    test_marker_hook(State),
    case gen_event:call(Manager, alarm_handler, get_alarms) of
        Alarms when is_list(Alarms) ->
            case [Description || {AlarmId, Description} <- Alarms, AlarmId =:= Id] of
                [{opendsc_marker, Token}] ->
                    {ok, process_event(Event, State#{markers => Markers#{Key => Token}})};
                _ ->
                    integration_error(alarm_identity_collision),
                    {{error, alarm_identity_collision}, State#{
                        quarantined => Quarantined#{Key => violation}
                    }}
            end;
        _ ->
            integration_error(alarm_handler_lost),
            {{error, unavailable}, State#{quarantined => Quarantined#{Key => unavailable}}}
    end;
submit_checked(
    Manager, _Key, Id, {set_alarm, _} = Event, {ok, Token}, [{opendsc_marker, Token}], State
) ->
    ok = gen_event:sync_notify(Manager, {opendsc_alarm_update, Id, Event}),
    {ok, process_event(Event, State)};
submit_checked(
    Manager,
    Key,
    _Id,
    {clear_alarm, _} = Event,
    {ok, Token},
    [{opendsc_marker, Token}],
    #{markers := Markers, quarantined := Quarantined} = State
) ->
    ok = gen_event:sync_notify(Manager, Event),
    test_clear_hook(State),
    Id = element(2, Event),
    case gen_event:call(Manager, alarm_handler, get_alarms) of
        Alarms when is_list(Alarms) ->
            case lists:keymember(Id, 1, Alarms) of
                false ->
                    {ok, process_event(Event, State#{markers => maps:remove(Key, Markers)})};
                true ->
                    integration_error(alarm_identity_collision),
                    {{error, alarm_identity_collision}, State#{
                        quarantined => Quarantined#{Key => violation}
                    }}
            end;
        _ ->
            integration_error(alarm_handler_lost),
            {{error, unavailable}, State#{quarantined => Quarantined#{Key => unavailable}}}
    end;
submit_checked(_, _, _, {clear_alarm, _}, error, [], State) ->
    {ok, State};
submit_checked(_, _, _, _, _, _, State) ->
    integration_error(alarm_identity_collision),
    {{error, alarm_identity_collision}, State}.

validate_marker_after_clear(Manager, Key, Id, Token, #{quarantined := Quarantined} = State) ->
    try gen_event:call(Manager, alarm_handler, get_alarms) of
        Alarms when is_list(Alarms) ->
            case [Description || {AlarmId, Description} <- Alarms, AlarmId =:= Id] of
                [{opendsc_marker, Token}] ->
                    State;
                _ ->
                    integration_error(alarm_identity_collision),
                    State#{quarantined => Quarantined#{Key => violation}}
            end;
        _ ->
            integration_error(alarm_handler_lost),
            State#{quarantined => Quarantined#{Key => unavailable}}
    catch
        exit:{noproc, _} ->
            integration_error(alarm_handler_lost),
            State#{quarantined => Quarantined#{Key => unavailable}};
        exit:{normal, _} ->
            integration_error(alarm_handler_lost),
            State#{quarantined => Quarantined#{Key => unavailable}};
        exit:{shutdown, _} ->
            integration_error(alarm_handler_lost),
            State#{quarantined => Quarantined#{Key => unavailable}};
        exit:{{shutdown, _}, _} ->
            integration_error(alarm_handler_lost),
            State#{quarantined => Quarantined#{Key => unavailable}}
    end.

reconcile_markers(State) ->
    case whereis(alarm_handler) of
        undefined -> {error, unavailable};
        Manager -> reconcile_markers(Manager, State)
    end.

reconcile_markers(Manager, #{markers := Markers} = State) ->
    try
        case gen_event:call(Manager, alarm_handler, get_alarms) of
            Alarms when is_list(Alarms) ->
                ok = reconcile_snapshot(Manager, Markers, Alarms),
                case gen_event:call(Manager, alarm_handler, get_alarms) of
                    Current when is_list(Current) ->
                        Recovered = recover_quarantine(State, Current),
                        Observed = lists:foldl(
                            fun(Alarm, Acc) ->
                                Event = {set_alarm, Alarm},
                                case opendsc_alarm_environment:classify(Event) of
                                    {raise, _, _} -> environment_event(Event, Acc);
                                    _ -> Acc
                                end
                            end,
                            Recovered,
                            lists:reverse(Current)
                        ),
                        {ok, environment_reconcile(Observed)};
                    _ ->
                        {error, unavailable}
                end;
            _ ->
                integration_error(alarm_handler_lost),
                {error, unavailable}
        end
    catch
        exit:{noproc, _} ->
            integration_error(alarm_handler_lost),
            {error, unavailable};
        exit:{normal, _} ->
            integration_error(alarm_handler_lost),
            {error, unavailable};
        exit:{shutdown, _} ->
            integration_error(alarm_handler_lost),
            {error, unavailable};
        exit:{{shutdown, _}, _} ->
            integration_error(alarm_handler_lost),
            {error, unavailable}
    end.

recover_quarantine(#{markers := Markers, quarantined := Quarantined} = State, Alarms) ->
    Next = maps:fold(
        fun({Type, Object} = Key, Reason, Acc) ->
            Id = {opendsc_alarm, Type, Object},
            Matches = [Description || {AlarmId, Description} <- Alarms, AlarmId =:= Id],
            case {Reason, maps:find(Key, Markers), Matches} of
                {unavailable, error, []} ->
                    maps:remove(Key, Acc);
                {unavailable, {ok, Token}, [{opendsc_marker, Token}]} ->
                    maps:remove(Key, Acc);
                {unavailable, _, _} ->
                    integration_error(alarm_identity_collision),
                    Acc#{Key => violation};
                _ ->
                    Acc
            end
        end,
        Quarantined,
        Quarantined
    ),
    State#{quarantined => Next}.

reconcile_snapshot(Manager, Markers, Alarms) ->
    maps:foreach(
        fun({Type, Object}, Token) ->
            Id = {opendsc_alarm, Type, Object},
            Matches = [Description || {AlarmId, Description} <- Alarms, AlarmId =:= Id],
            case Matches of
                [] ->
                    ok = gen_event:sync_notify(
                        Manager, {set_alarm, {Id, {opendsc_marker, Token}}}
                    );
                [{opendsc_marker, Token}] ->
                    ok;
                _ ->
                    integration_error(alarm_identity_collision)
            end
        end,
        Markers
    ),
    Orphans = lists:usort([
        {Id, Token}
     || {{opendsc_alarm, Type, Object} = Id, {opendsc_marker, Token}} <- Alarms,
        is_reference(Token),
        not maps:is_key({Type, Object}, Markers)
    ]),
    ForeignOrphans = lists:usort([
        Id
     || {{opendsc_alarm, Type, Object} = Id, Description} <- Alarms,
        not maps:is_key({Type, Object}, Markers),
        not recognized_marker(Description)
    ]),
    lists:foreach(fun(_) -> integration_error(alarm_identity_collision) end, ForeignOrphans),
    lists:foreach(
        fun({Id, Token}) ->
            case [Description || {AlarmId, Description} <- Alarms, AlarmId =:= Id] of
                [{opendsc_marker, Token}] ->
                    ok = gen_event:sync_notify(Manager, {clear_alarm, Id});
                _ ->
                    integration_error(alarm_identity_collision)
            end
        end,
        Orphans
    ),
    ok.

recognized_marker({opendsc_marker, Token}) -> is_reference(Token);
recognized_marker(_) -> false.

-ifdef(TEST).
test_snapshot_hook(#{test_snapshot_hook := Observer}) ->
    Observer ! {marker_snapshot, self()},
    receive
        marker_continue -> ok
    after 2000 ->
        exit(marker_test_timeout)
    end;
test_snapshot_hook(_) ->
    ok.

test_marker_hook(#{test_marker_hook := Observer}) ->
    Observer ! {marker_created, self()},
    receive
        marker_continue -> ok
    after 2000 ->
        exit(marker_test_timeout)
    end;
test_marker_hook(_) ->
    ok.

test_clear_hook(#{test_clear_hook := Observer}) ->
    Observer ! {marker_cleared, self()},
    receive
        marker_continue -> ok
    after 2000 ->
        exit(marker_test_timeout)
    end;
test_clear_hook(_) ->
    ok.
-else.
test_snapshot_hook(_) -> ok.
test_marker_hook(_) -> ok.
test_clear_hook(_) -> ok.
-endif.

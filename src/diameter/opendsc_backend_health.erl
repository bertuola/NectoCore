-module(opendsc_backend_health).
-behaviour(gen_server).
-moduledoc """
Track per-backend failures and timeouts in each backend's rolling window.

## Configuration

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
| --- | --- | --- | --- | --- | --- | --- |
| backends | peer_file | Array of backend bindings | [] on migration | Schema 4 and later; each binding names one existing backend module, local identity, application IDs and bounded callback/duplicate policy | cold | document rejection |
| backends[].alarm_raise_count | peer_file | Positive integer | 5 | 1 through 100000; failure or timeout count that raises the alarm | hot | document rejection |
| backends[].alarm_clear_count | peer_file | Positive integer | 2 | 1 through 99999 and below alarm_raise_count; clear when recent count is lower | hot | document rejection |
| backends[].alarm_window_ms | peer_file | Integer (ms) | 60000 | 1 through 86400000; rolling window for both thresholds | hot | document rejection |
""".

-export([start_link/0, record/2, record/3]).
-export_type([thresholds/0]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).
-ifdef(TEST).
-export([test_transition/3, test_transition/4]).
-endif.

-doc "Validated per-backend rolling-window alarm thresholds.".
-type thresholds() :: #{
    alarm_raise_count := pos_integer(),
    alarm_clear_count := pos_integer(),
    alarm_window_ms := pos_integer()
}.
-type backend_state() :: #{
    events := [integer()],
    active := boolean(),
    thresholds := thresholds()
}.
-type health_state() :: #{binary() => backend_state()}.

-doc "Start the supervised backend health monitor. Introduced in 0.1.0.".
-spec start_link() -> {ok, pid()} | {error, term()}.
start_link() ->
    gen_server:start_link({local, ?MODULE}, ?MODULE, [], []).

-doc "Record one backend failure or timeout and update its alarm condition. Introduced in 0.1.0.".
-spec record(binary(), failure | timeout) -> ok | {error, term()}.
record(BackendId, Outcome) ->
    record(BackendId, Outcome, default_thresholds()).

-doc "Record one observation using the backend's hot-configurable alarm thresholds. Introduced in 0.1.0.".
-spec record(binary(), failure | timeout, thresholds()) -> ok | {error, term()}.
record(BackendId, Outcome, Thresholds) ->
    case whereis(?MODULE) of
        undefined ->
            {error, unavailable};
        _ ->
            try gen_server:call(?MODULE, {record, BackendId, Outcome, Thresholds}) of
                Reply -> Reply
            catch
                exit:{noproc, _} -> {error, unavailable};
                exit:{normal, _} -> {error, unavailable};
                exit:{shutdown, _} -> {error, unavailable}
            end
    end.

-doc "Initialize rolling-window state and schedule alarm expiry checks. This is a gen_server callback. Introduced in 0.1.0.".
-spec init([]) -> {ok, health_state()}.
init([]) ->
    schedule_tick(),
    {ok, #{}}.

-doc "Handle one backend health observation. This is a gen_server callback. Introduced in 0.1.0.".
-spec handle_call(term(), gen_server:from(), health_state()) ->
    {reply, term(), health_state()}.
handle_call({record, BackendId, Outcome, Thresholds}, _From, State) when
    is_binary(BackendId),
    byte_size(BackendId) > 0,
    byte_size(BackendId) =< 255,
    (Outcome =:= failure orelse Outcome =:= timeout),
    is_map(Thresholds)
->
    Now = erlang:monotonic_time(millisecond),
    case valid_thresholds(Thresholds) of
        false ->
            {reply, {error, invalid_thresholds}, State};
        true ->
            Current = maps:get(
                BackendId,
                State,
                #{events => [], active => false, thresholds => Thresholds}
            ),
            Events = [Now | prune(maps:get(events, Current), Now, Thresholds)],
            case transition(Events, maps:get(active, Current), Now, Thresholds) of
                {raise, _} ->
                    transition_alarm(
                        BackendId, raise, Events, Current#{thresholds := Thresholds}, State
                    );
                {clear, _} ->
                    transition_alarm(
                        BackendId, clear, Events, Current#{thresholds := Thresholds}, State
                    );
                {none, Filtered} ->
                    {reply, ok, State#{
                        BackendId => Current#{
                            events := Filtered, thresholds := Thresholds
                        }
                    }}
            end
    end;
handle_call(_Request, _From, State) ->
    {reply, {error, invalid_request}, State}.

-doc "Ignore unsupported casts; observations use synchronous calls. This is a gen_server callback. Introduced in 0.1.0.".
-spec handle_cast(term(), health_state()) -> {noreply, health_state()}.
handle_cast(_Message, State) ->
    {noreply, State}.

-doc "Expire old observations and clear backend alarms below their current threshold. This is a gen_server callback. Introduced in 0.1.0.".
-spec handle_info(term(), health_state()) -> {noreply, health_state()}.
handle_info(tick, State) ->
    Now = erlang:monotonic_time(millisecond),
    ConfiguredThresholds = runtime_thresholds(),
    Next = maps:fold(
        fun(BackendId, Current, Acc) ->
            Thresholds = maps:get(
                BackendId,
                ConfiguredThresholds,
                maps:get(thresholds, Current)
            ),
            Events = prune(maps:get(events, Current), Now, Thresholds),
            Updated = Current#{thresholds := Thresholds},
            case transition(Events, maps:get(active, Current), Now, Thresholds) of
                {clear, _} ->
                    case alarm_transition(BackendId, clear) of
                        ok ->
                            put_if_needed(BackendId, Events, false, Thresholds, Acc);
                        {error, Reason} ->
                            log_transition_error(Reason),
                            put_if_needed(BackendId, Events, true, Thresholds, Acc)
                    end;
                {raise, _} ->
                    case alarm_transition(BackendId, raise) of
                        ok ->
                            put_if_needed(BackendId, Events, true, Thresholds, Acc);
                        {error, Reason} ->
                            log_transition_error(Reason),
                            put_if_needed(BackendId, Events, false, Thresholds, Acc)
                    end;
                {none, _} ->
                    put_if_needed(
                        BackendId, Events, maps:get(active, Updated), Thresholds, Acc
                    )
            end
        end,
        #{},
        State
    ),
    schedule_tick(),
    {noreply, Next};
handle_info(_Message, State) ->
    {noreply, State}.

-doc "Stop the health monitor. This is a gen_server callback. Introduced in 0.1.0.".
-spec terminate(term(), health_state()) -> ok.
terminate(_Reason, _State) ->
    ok.

-doc "Preserve current rolling-window state across code changes. This is a gen_server callback. Introduced in 0.1.0.".
-spec code_change(term(), health_state(), term()) -> {ok, health_state()}.
code_change(_OldVersion, State, _Extra) ->
    {ok, State}.

transition(Events, Active, Now, Thresholds) ->
    Current = prune(Events, Now, Thresholds),
    Count = length(Current),
    RaiseCount = maps:get(alarm_raise_count, Thresholds),
    ClearCount = maps:get(alarm_clear_count, Thresholds),
    case {Active, Count} of
        {false, N} when N >= RaiseCount -> {raise, Current};
        {true, N} when N < ClearCount -> {clear, Current};
        _ -> {none, Current}
    end.

prune(Events, Now, Thresholds) ->
    [Timestamp || Timestamp <- Events, Timestamp > Now - maps:get(alarm_window_ms, Thresholds)].

valid_thresholds(#{
    alarm_raise_count := Raise,
    alarm_clear_count := Clear,
    alarm_window_ms := Window
}) ->
    is_integer(Raise) andalso Raise > 0 andalso
        is_integer(Clear) andalso Clear > 0 andalso Clear < Raise andalso
        is_integer(Window) andalso Window > 0;
valid_thresholds(_) ->
    false.

default_thresholds() ->
    #{alarm_raise_count => 5, alarm_clear_count => 2, alarm_window_ms => 60000}.

runtime_thresholds() ->
    case opendsc_config:snapshot() of
        {ok, #{operational := #{backends := Backends}}} ->
            maps:from_list([
                {maps:get(id, Backend), backend_thresholds(Backend)}
             || Backend <- Backends
            ]);
        {error, not_ready} ->
            #{}
    end.

backend_thresholds(Backend) ->
    maps:with(
        [alarm_raise_count, alarm_clear_count, alarm_window_ms],
        maps:merge(default_thresholds(), Backend)
    ).

-ifdef(TEST).
-doc "Test-build-only: evaluate the rolling-window threshold transition. Introduced in 0.1.0.".
-spec test_transition([integer()], boolean(), integer()) -> {raise | clear | none, [integer()]}.
test_transition(Events, Active, Now) ->
    transition(Events, Active, Now, default_thresholds()).

-doc "Test-build-only: evaluate a transition using an explicit backend threshold. Introduced in 0.1.0.".
-spec test_transition([integer()], boolean(), integer(), thresholds()) ->
    {raise | clear | none, [integer()]}.
test_transition(Events, Active, Now, Thresholds) ->
    transition(Events, Active, Now, Thresholds).
-endif.

transition_alarm(BackendId, Action, Events, Current, State) ->
    case alarm_transition(BackendId, Action) of
        ok ->
            Active = Action =:= raise,
            {reply, ok, State#{
                BackendId => Current#{
                    events := Events, active := Active
                }
            }};
        {error, Reason} ->
            log_transition_error(Reason),
            {reply, {error, Reason}, State#{BackendId => Current#{events := Events}}}
    end.

alarm_transition(BackendId, raise) ->
    opendsc_alarm:raise(
        backend_failing,
        {backend, BackendId},
        major,
        #{reason => backend_failures}
    );
alarm_transition(BackendId, clear) ->
    opendsc_alarm:clear(backend_failing, {backend, BackendId}).

put_if_needed(_BackendId, [], false, _Thresholds, Acc) ->
    Acc;
put_if_needed(BackendId, Events, Active, Thresholds, Acc) ->
    Acc#{
        BackendId => #{
            events => Events, active => Active, thresholds => Thresholds
        }
    }.

schedule_tick() ->
    _ = erlang:send_after(1000, self(), tick),
    ok.

log_transition_error(_Reason) ->
    opendsc_log:emit(<<"diameter.integration.error">>, #{reason => alarm_transition_failed}),
    ok.

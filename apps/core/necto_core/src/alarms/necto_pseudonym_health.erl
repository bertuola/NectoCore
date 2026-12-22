-module(necto_pseudonym_health).
-moduledoc <<
    "Track rolling pseudonym-resolution failures by partner.\n\n",
    "## Configuration\n\n",
    "This module reads the committed F10 topology-hiding alarm policy. ",
    "Explicit observations accept thresholds and a window in milliseconds. ",
    "It does not read application environment or files directly.\n"
>>.
-behaviour(gen_server).
-export([start_link/0, observe/2, observe/5, status/2, reset/1]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).

-type state() :: #{
    version := 2,
    failures := #{term() => [integer()]},
    raised := #{term() => true},
    policies := #{term() => #{clear_count := pos_integer(), window_ms := pos_integer()}},
    timers := #{term() => reference()}
}.

-doc "Start the linked pseudonym-health state owner. Introduced in 0.1.0.".
-spec start_link() -> {ok, pid()} | {error, term()} | ignore.
start_link() ->
    gen_server:start_link({local, ?MODULE}, ?MODULE, [], []).

-doc "Record a partner failure using the committed F10 alarm thresholds. Introduced in 0.1.0.".
-spec observe(term(), binary()) -> normal | raised | clear | {error, term()}.
observe(Partner, Reason) ->
    case configured_alarm_policy() of
        {ok, Raise, Clear, WindowMs} ->
            observe(Partner, Reason, Raise, Clear, WindowMs);
        {error, _} = Error ->
            Error
    end.

-doc "Record a partner failure using explicit thresholds and a window in milliseconds. Introduced in 0.1.0.".
-spec observe(term(), binary(), pos_integer(), pos_integer(), pos_integer()) ->
    normal | raised | clear | {error, term()}.
observe(Partner, _Reason, RaiseThreshold, ClearThreshold, WindowMs) when
    is_integer(RaiseThreshold),
    RaiseThreshold > 0,
    is_integer(ClearThreshold),
    ClearThreshold > 0,
    ClearThreshold < RaiseThreshold,
    is_integer(WindowMs),
    WindowMs > 0
->
    health_call(
        ?MODULE,
        {observe, Partner, RaiseThreshold, ClearThreshold, WindowMs}
    );
observe(_, _, _, _, _) ->
    {error, invalid_thresholds}.

-doc "Return the current number of failures inside the rolling window. Introduced in 0.1.0.".
-spec status(term(), pos_integer()) ->
    #{failure_count := non_neg_integer()} | {error, unavailable}.
status(Partner, WindowMs) ->
    health_call(?MODULE, {status, Partner, WindowMs}).

-doc "Clear the rolling failure window for a partner. Introduced in 0.1.0.".
-spec reset(term()) -> ok | {error, unavailable | atom()}.
reset(Partner) ->
    health_call(?MODULE, {reset, Partner}).

-doc "Initialize the versioned pseudonym-health state. Introduced in 0.1.0.".
-spec init([]) -> {ok, state()}.
init([]) ->
    {ok, #{
        version => 2,
        failures => #{},
        raised => #{},
        policies => #{},
        timers => #{}
    }}.

-doc "Handle a synchronous pseudonym-health operation. Introduced in 0.1.0.".
handle_call(
    {observe, Partner, RaiseThreshold, ClearThreshold, WindowMs},
    _From,
    #{version := 2, failures := Failures, raised := Raised, policies := Policies} = State
) ->
    Now = erlang:monotonic_time(millisecond),
    Previous = maps:get(Partner, Failures, []),
    Recent = recent_failures(Previous, Now, WindowMs),
    Updated = [Now | Recent],
    Count = length(Updated),
    Policy = #{clear_count => ClearThreshold, window_ms => WindowMs},
    Next = State#{
        failures := maps:put(Partner, Updated, Failures),
        policies := maps:put(Partner, Policy, Policies)
    },
    case Count >= RaiseThreshold of
        true ->
            case
                necto_alarm:raise(
                    pseudonym_resolution_failing,
                    {partner, Partner},
                    major,
                    #{reason => pseudonym_resolution_failures}
                )
            of
                ok ->
                    RaisedState = Next#{raised := maps:put(Partner, true, Raised)},
                    {reply, raised, schedule_clear(Partner, Updated, Policy, RaisedState)};
                {error, Reason} ->
                    {reply, {error, Reason}, cancel_timer(Partner, Next)}
            end;
        false when Count < ClearThreshold, is_map_key(Partner, Raised) ->
            clear_raised(Partner, Next);
        false when is_map_key(Partner, Raised) ->
            {reply, normal, schedule_clear(Partner, Updated, Policy, Next)};
        false ->
            {reply, normal, cancel_timer(Partner, Next)}
    end;
handle_call(
    {status, Partner, WindowMs},
    _From,
    #{version := 2, failures := Failures} = State
) ->
    Now = erlang:monotonic_time(millisecond),
    Recent = recent_failures(maps:get(Partner, Failures, []), Now, WindowMs),
    Updated = State#{failures := maps:put(Partner, Recent, Failures)},
    {reply, #{failure_count => length(Recent)}, Updated};
handle_call(
    {reset, Partner},
    _From,
    #{version := 2, failures := Failures, raised := Raised} = State
) ->
    case maps:is_key(Partner, Raised) of
        true ->
            case
                necto_alarm:clear(
                    pseudonym_resolution_failing, {partner, Partner}
                )
            of
                ok ->
                    Cleared = State#{
                        failures := maps:remove(Partner, Failures),
                        raised := maps:remove(Partner, Raised)
                    },
                    {reply, ok, cancel_timer(Partner, Cleared)};
                {error, Reason} ->
                    {reply, {error, Reason}, State}
            end;
        false ->
            Cleared = State#{failures := maps:remove(Partner, Failures)},
            {reply, ok, cancel_timer(Partner, Cleared)}
    end;
handle_call(_, _From, State) ->
    {reply, {error, unsupported}, State}.

-doc "Ignore asynchronous requests; all health updates are serialized calls. Introduced in 0.1.0.".
-spec handle_cast(term(), state()) -> {noreply, state()}.
handle_cast(_, State) ->
    {noreply, State}.

-doc "Reevaluate a partner's rolling window when its clear threshold may have expired. Introduced in 0.1.0.".
-spec handle_info(term(), state()) -> {noreply, state()}.
handle_info(
    {reevaluate, Partner},
    #{version := 2, failures := Failures, raised := Raised, policies := Policies} = State
) ->
    case {maps:find(Partner, Policies), maps:is_key(Partner, Raised)} of
        {{ok, #{clear_count := ClearCount, window_ms := WindowMs} = Policy}, true} ->
            Now = erlang:monotonic_time(millisecond),
            Recent = recent_failures(maps:get(Partner, Failures, []), Now, WindowMs),
            Next = State#{failures := maps:put(Partner, Recent, Failures)},
            case length(Recent) < ClearCount of
                true ->
                    case
                        necto_alarm:clear(
                            pseudonym_resolution_failing, {partner, Partner}
                        )
                    of
                        ok ->
                            Cleared = Next#{
                                raised := maps:remove(Partner, Raised),
                                policies := maps:remove(Partner, Policies)
                            },
                            {noreply, cancel_timer(Partner, Cleared)};
                        {error, _Reason} ->
                            {noreply, retry_clear(Partner, Policy, Next)}
                    end;
                false ->
                    {noreply, schedule_clear(Partner, Recent, Policy, Next)}
            end;
        _ ->
            {noreply, cancel_timer(Partner, State)}
    end;
handle_info(_, State) ->
    {noreply, State}.

-doc "Cancel outstanding partner timers when the health owner stops. Introduced in 0.1.0.".
-spec terminate(term(), state()) -> ok.
terminate(_, #{timers := Timers}) ->
    maps:foreach(fun(_Partner, Timer) -> _ = erlang:cancel_timer(Timer) end, Timers),
    ok.

-doc "Convert legacy health state and restore timer-driven expiry. Introduced in 0.1.0.".
-spec code_change(term(), map(), term()) -> {ok, state()}.
code_change(_OldVersion, #{version := 2} = State, _Extra) ->
    {ok, State};
code_change(_OldVersion, #{version := 1, failures := Failures} = Legacy, _Extra) ->
    Raised = maps:get(raised, Legacy, #{}),
    Base = #{
        version => 2,
        failures => Failures,
        raised => Raised,
        policies => #{},
        timers => #{}
    },
    {ok,
        maps:fold(
            fun(Partner, _True, Acc) ->
                Policy = default_policy(),
                Recent = maps:get(Partner, Failures, []),
                schedule_clear(
                    Partner,
                    Recent,
                    Policy,
                    Acc#{
                        policies :=
                            maps:put(Partner, Policy, maps:get(policies, Acc))
                    }
                )
            end,
            Base,
            Raised
        )};
code_change(_OldVersion, LegacyFailures, _Extra) when is_map(LegacyFailures) ->
    {ok, #{
        version => 2,
        failures => LegacyFailures,
        raised => #{},
        policies => #{},
        timers => #{}
    }}.

configured_alarm_policy() ->
    Provider = necto_config_provider:configured_provider(),
    case whereis(Provider) of
        undefined ->
            default_alarm_policy();
        _ ->
            case Provider:snapshot() of
                {ok, #{operational := Operational}} ->
                    Topology = maps:get(topology_hiding, Operational, #{}),
                    Alarm = maps:get(resolution_alarm, Topology, #{}),
                    Raise = maps:get(raise_count, Alarm, 5),
                    Clear = maps:get(clear_count, Alarm, 2),
                    WindowSeconds = maps:get(window_seconds, Alarm, 60),
                    case valid_policy(Raise, Clear, WindowSeconds) of
                        true -> {ok, Raise, Clear, WindowSeconds * 1000};
                        false -> {error, invalid_resolution_alarm_policy}
                    end;
                {error, Reason} ->
                    {error, {configuration_unavailable, Reason}}
            end
    end.

default_alarm_policy() ->
    {ok, 5, 2, 60000}.

valid_policy(Raise, Clear, WindowSeconds) ->
    is_integer(Raise) andalso Raise > 0 andalso
        is_integer(Clear) andalso Clear > 0 andalso Clear < Raise andalso
        is_integer(WindowSeconds) andalso WindowSeconds > 0.

default_policy() ->
    #{clear_count => 2, window_ms => 60000}.

recent_failures(Failures, Now, WindowMs) ->
    [Timestamp || Timestamp <- Failures, Now - Timestamp =< WindowMs].

clear_raised(Partner, State = #{raised := Raised, policies := Policies}) ->
    case
        necto_alarm:clear(
            pseudonym_resolution_failing, {partner, Partner}
        )
    of
        ok ->
            Cleared = State#{
                raised := maps:remove(Partner, Raised),
                policies := maps:remove(Partner, Policies)
            },
            {reply, clear, cancel_timer(Partner, Cleared)};
        {error, Reason} ->
            Policy = maps:get(Partner, Policies),
            {reply, {error, Reason}, retry_clear(Partner, Policy, State)}
    end.

schedule_clear(
    Partner,
    Timestamps,
    Policy = #{
        clear_count := ClearCount,
        window_ms := WindowMs
    },
    State
) ->
    Cancelled = cancel_timer(Partner, State),
    Now = erlang:monotonic_time(millisecond),
    Count = length(Timestamps),
    Delay =
        case Count < ClearCount of
            true ->
                0;
            false ->
                ExpiringCount = Count - ClearCount + 1,
                OldestNeeded = lists:nth(ExpiringCount, lists:reverse(Timestamps)),
                max(0, OldestNeeded + WindowMs + 1 - Now)
        end,
    Timer = erlang:send_after(Delay, self(), {reevaluate, Partner}),
    Cancelled#{
        policies := maps:put(Partner, Policy, maps:get(policies, Cancelled)),
        timers := maps:put(Partner, Timer, maps:get(timers, Cancelled))
    }.

retry_clear(Partner, Policy, State) ->
    Cancelled = cancel_timer(Partner, State),
    Timer = erlang:send_after(1000, self(), {reevaluate, Partner}),
    Cancelled#{
        policies := maps:put(Partner, Policy, maps:get(policies, Cancelled)),
        timers := maps:put(Partner, Timer, maps:get(timers, Cancelled))
    }.

cancel_timer(Partner, #{timers := Timers} = State) ->
    case maps:take(Partner, Timers) of
        {Timer, Remaining} ->
            _ = erlang:cancel_timer(Timer),
            State#{timers := Remaining};
        error ->
            State
    end.

health_call(Server, Request) ->
    try
        gen_server:call(Server, Request)
    catch
        exit:{noproc, _} -> {error, unavailable};
        exit:{normal, _} -> {error, unavailable};
        exit:{shutdown, _} -> {error, unavailable};
        exit:{{shutdown, _}, _} -> {error, unavailable}
    end.

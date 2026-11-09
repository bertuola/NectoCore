-module(opendsc_alarm_snapshot).
-moduledoc <<
    "Serialize bounded samples with an OTP monitor and prevent overlapping requests.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration.\n"
>>.
-export([run/4]).

-doc "Run an unchanged-state callback inside one monitor while retaining a single flight until it responds or exits. Introduced in F5 (unreleased).".
-spec run(pid(), pos_integer(), atom(), fun((term(), integer()) -> term())) -> term().
run(Pid, Timeout, Name, Sample) ->
    Alias = erlang:alias([reply]),
    Deadline = erlang:monotonic_time(millisecond) + Timeout,
    {Worker, Monitor} = spawn_monitor(fun() ->
        Result =
            case register_flight(Name) of
                ok -> serialized_sample(Pid, Deadline, Sample);
                {error, _} = Error -> Error
            end,
        Alias ! {Alias, Result}
    end),
    try
        receive
            {Alias, Result} ->
                receive
                    {'DOWN', Monitor, process, Worker, _} -> Result
                after max(0, Deadline - erlang:monotonic_time(millisecond)) ->
                    {error, timeout}
                end;
            {'DOWN', Monitor, process, Worker, _} ->
                {error, monitor_failed}
        after Timeout ->
            {error, timeout}
        end
    after
        erlang:demonitor(Monitor, [flush]),
        erlang:unalias(Alias)
    end.

register_flight(Name) ->
    try erlang:register(Name, self()) of
        true -> ok
    catch
        error:badarg -> {error, monitor_busy}
    end.

serialized_sample(Pid, Deadline, Sample) ->
    Receiver = self(),
    Ref = make_ref(),
    StateFun = fun(State) ->
        Result = Sample(State, Deadline),
        Receiver ! {Ref, Result},
        State
    end,
    try sys:replace_state(Pid, StateFun, infinity) of
        _ ->
            receive
                {Ref, Result} -> Result
            after 0 ->
                {error, monitor_failed}
            end
    catch
        exit:{noproc, _} -> {error, monitor_unavailable};
        exit:{normal, _} -> {error, monitor_unavailable};
        exit:{shutdown, _} -> {error, monitor_unavailable};
        exit:{{shutdown, _}, _} -> {error, monitor_unavailable};
        exit:{_, {sys, {replace_state, _}, _}} -> {error, monitor_unavailable};
        error:{callback_failed, _, _} -> {error, monitor_failed}
    end.

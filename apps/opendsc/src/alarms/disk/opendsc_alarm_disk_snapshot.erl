-module(opendsc_alarm_disk_snapshot).
-moduledoc <<
    "Discover high Linux disk mounts using a threshold-serialized fresh sample.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration. The caller supplies the sampling deadline.\n"
>>.
-export([sample/1, sample/2, sample_clear/3, sample_clear/4]).
-ifdef(TEST).
-export([sample/3, sample_clear/5]).
-endif.

-doc "Discover high mounts at the current pinned disksup threshold. Introduced in F5 (unreleased).".
-spec sample(term()) -> {ok, [binary()]} | {error, atom()}.
sample(Timeout) when not is_integer(Timeout); Timeout =< 0 ->
    {error, invalid_timeout};
sample(_) ->
    {error, lock_required}.

-doc "Discover high mounts using the permanent private disk-sampler lock. Introduced in F5 (unreleased).".
-spec sample(term(), term()) -> {ok, [binary()]} | {error, term()}.
sample(Timeout, _) when not is_integer(Timeout); Timeout =< 0 ->
    {error, invalid_timeout};
sample(Timeout, LockContext) ->
    sample_monitor(Timeout, discover, LockContext).

-doc "Sample a mount for clearing only when the effective raise threshold remains higher. Introduced in F5 (unreleased).".
-spec sample_clear(term(), term(), term()) -> clear | retain | {error, atom()}.
sample_clear(_, _, Timeout) when not is_integer(Timeout); Timeout =< 0 ->
    {error, invalid_timeout};
sample_clear(Mount, Clear, _Timeout) when
    is_binary(Mount), is_number(Clear), Clear >= 0, Clear =< 1
->
    {error, lock_required};
sample_clear(_, _, _) ->
    {error, invalid_threshold}.

-doc "Sample a mount for clearing under the permanent private disk-sampler lock. Introduced in F5 (unreleased).".
-spec sample_clear(term(), term(), term(), term()) -> clear | retain | {error, term()}.
sample_clear(_, _, Timeout, _) when not is_integer(Timeout); Timeout =< 0 ->
    {error, invalid_timeout};
sample_clear(Mount, Clear, Timeout, LockContext) when
    is_binary(Mount), is_number(Clear), Clear >= 0, Clear =< 1
->
    sample_monitor(Timeout, {clear, Mount, Clear}, LockContext);
sample_clear(_, _, _, _) ->
    {error, invalid_threshold}.

sample_monitor(Timeout, Mode, LockContext) ->
    case {opendsc_alarm_memory:runtime_compatible(), whereis(disksup)} of
        {ok, Pid} when is_pid(Pid) ->
            snapshot(
                Pid,
                Timeout,
                fun(Remaining) ->
                    case opendsc_alarm_disk_command:sample(Remaining, LockContext) of
                        {ok, _} = Result ->
                            case whereis(disksup) of
                                Pid -> Result;
                                _ -> {error, monitor_changed}
                            end;
                        {error, _} = Error ->
                            Error
                    end
                end,
                Mode
            );
        {ok, undefined} ->
            {error, monitor_unavailable};
        {{error, _} = Error, _} ->
            Error
    end.

-ifdef(TEST).
-doc "Take a threshold-serialized injected disk sample; exported only in test builds. Introduced in F5 (unreleased).".
sample(Pid, Timeout, Sampler) -> snapshot(Pid, Timeout, Sampler, discover).

-doc "Take an injected disk clear sample; exported only in test builds. Introduced in F5 (unreleased).".
sample_clear(Pid, Timeout, Mount, Clear, Sampler) ->
    snapshot(Pid, Timeout, Sampler, {clear, Mount, Clear}).
-endif.

snapshot(Pid, Timeout, Sampler, Mode) ->
    opendsc_alarm_snapshot:run(
        Pid,
        Timeout,
        opendsc_alarm_disk_snapshot_flight,
        fun(State, Deadline) -> measure(State, Deadline, Sampler, Mode) end
    ).

measure({state, Threshold, _, {unix, linux}, _, _}, Deadline, Sampler, Mode) when
    is_integer(Threshold), Threshold >= 0, Threshold =< 100
->
    case {Mode, Deadline - erlang:monotonic_time(millisecond)} of
        {{clear, _, Clear}, _} when Clear * 100 >= Threshold -> {error, invalid_threshold};
        {_, Remaining} when Remaining =< 0 -> {error, timeout};
        {_, Remaining} -> sample_data(Remaining, Deadline, Sampler, Mode, Threshold)
    end;
measure(_, _, _, _) ->
    {error, invalid_watermark_state}.

sample_data(Remaining, Deadline, Sampler, Mode, Threshold) ->
    case Sampler(Remaining) of
        {ok, Data} ->
            case erlang:monotonic_time(millisecond) < Deadline of
                true ->
                    case opendsc_alarm_disk:parse_df(Data) of
                        {ok, Disks} -> evaluate_disks(Mode, Disks, Threshold);
                        {error, _} = Error -> Error
                    end;
                false ->
                    {error, timeout}
            end;
        {error, _} = Error ->
            Error
    end.

evaluate_disks(discover, Disks, Threshold) ->
    opendsc_alarm_disk:discover(Disks, Threshold);
evaluate_disks({clear, Mount, Clear}, Disks, Threshold) ->
    case opendsc_alarm_disk:discover(Disks, Threshold) of
        {ok, _} -> opendsc_alarm_disk:evaluate(Mount, Disks, Clear);
        {error, _} = Error -> Error
    end.

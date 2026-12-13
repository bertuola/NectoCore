-module(opendsc_alarm_memory).
-moduledoc <<
    "Evaluate fresh basic memory samples for conservative alarm recovery.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration. The clear threshold and sample timeout are supplied by the caller.\n"
>>.
-export([evaluate/2, sample/1, sample_raise/1, sample_clear/2, runtime_compatible/0]).

-ifdef(TEST).
-export([
    decode/2,
    evaluate_raise/2,
    receive_packet/2,
    run_sample/2,
    sample_raise/3,
    sample_clear/4,
    state_watermark/1,
    version_at/1
]).
-endif.

-doc "Evaluate used and total bytes against a validated memory clear threshold. Introduced in F5 (unreleased).".
-spec evaluate(term(), term()) -> clear | retain | {error, invalid_sample}.
evaluate({Used, Total}, Threshold) when
    is_integer(Used),
    is_integer(Total),
    Total > 0,
    Used >= 0,
    Used =< Total,
    is_number(Threshold),
    Threshold >= 0,
    Threshold =< 1
->
    case Used =< Total * Threshold of
        true -> clear;
        false -> retain
    end;
evaluate(_, _) ->
    {error, invalid_sample}.

-doc "Evaluate a fresh memory sample against the exact OTP raise watermark; exported only in test builds. Introduced in F5 (unreleased).".
-spec evaluate_raise(term(), term()) -> raise | normal | {error, invalid_sample}.
evaluate_raise({Used, Total}, Threshold) when
    is_integer(Used),
    is_integer(Total),
    Total > 0,
    Used >= 0,
    Used =< Total,
    is_number(Threshold),
    Threshold >= 0,
    Threshold =< 1
->
    case Used > Threshold * Total of
        true -> raise;
        false -> normal
    end;
evaluate_raise(_, _) ->
    {error, invalid_sample}.

-doc "Decode the pinned OTP memory-monitor state shape; exported only in test builds. Introduced in F5 (unreleased).".
state_watermark({state, _, _, _, _, _, _, _, Threshold, _, _, _, _, _, _}) when
    is_number(Threshold), Threshold >= 0, Threshold =< 1
->
    {ok, Threshold};
state_watermark(_) ->
    {error, invalid_watermark_state}.

-doc "Sample memory while serializing against the pinned memsup watermark setter. Introduced in F5 (unreleased).".
-spec sample_raise(term()) -> raise | normal | {error, atom()}.
sample_raise(Timeout) when not is_integer(Timeout); Timeout =< 0 ->
    {error, invalid_timeout};
sample_raise(Timeout) ->
    sample_monitor(Timeout, fun raise_evaluator/1).

-doc "Sample memory for clearing only while the configured clear threshold is below the effective watermark. Introduced in F5 (unreleased).".
-spec sample_clear(term(), term()) -> clear | retain | {error, atom()}.
sample_clear(Timeout, _) when not is_integer(Timeout); Timeout =< 0 ->
    {error, invalid_timeout};
sample_clear(_, Threshold) when not is_number(Threshold); Threshold < 0; Threshold > 1 ->
    {error, invalid_threshold};
sample_clear(Timeout, Threshold) ->
    sample_monitor(Timeout, fun(Raise) -> clear_evaluator(Threshold, Raise) end).

sample_monitor(Timeout, Evaluator) ->
    case {compatibility(), whereis(memsup)} of
        {ok, Pid} when is_pid(Pid) ->
            snapshot(
                Pid,
                Timeout,
                fun(Remaining) ->
                    case run_sample(Remaining) of
                        {ok, _} = Result ->
                            case whereis(memsup) of
                                Pid -> Result;
                                _ -> {error, monitor_changed}
                            end;
                        {error, _} = Error ->
                            Error
                    end
                end,
                Evaluator
            );
        {ok, undefined} ->
            {error, monitor_unavailable};
        {{error, _} = Error, _} ->
            Error
    end.

-ifdef(TEST).
-doc "Serialize an injected sample with monitor state; exported only in test builds. Introduced in F5 (unreleased).".
sample_raise(Pid, Timeout, Sampler) when
    is_pid(Pid), is_integer(Timeout), Timeout > 0, is_function(Sampler, 1)
->
    snapshot(Pid, Timeout, Sampler, fun raise_evaluator/1).

-doc "Serialize an injected clear sample; exported only in test builds. Introduced in F5 (unreleased).".
sample_clear(Pid, Timeout, Threshold, Sampler) ->
    snapshot(Pid, Timeout, Sampler, fun(Raise) -> clear_evaluator(Threshold, Raise) end).
-endif.

raise_evaluator(Raise) ->
    {ok, fun(Sample) -> evaluate_raise(Sample, Raise) end}.

clear_evaluator(Clear, Raise) when is_number(Clear), Clear >= 0, Clear < Raise ->
    {ok, fun(Sample) -> evaluate(Sample, Clear) end};
clear_evaluator(_, _) ->
    {error, invalid_threshold}.

snapshot(Pid, Timeout, Sampler, Evaluator) ->
    opendsc_alarm_snapshot:run(
        Pid,
        Timeout,
        opendsc_alarm_memory_flight,
        fun(State, Deadline) -> sample_in_monitor(State, Deadline, Sampler, Evaluator) end
    ).

sample_in_monitor(State, Deadline, Sampler, Evaluator) ->
    case {state_watermark(State), Deadline - erlang:monotonic_time(millisecond)} of
        {{error, _} = Error, _} ->
            Error;
        {{ok, _}, Remaining} when Remaining =< 0 ->
            {error, timeout};
        {{ok, Threshold}, Remaining} ->
            case Evaluator(Threshold) of
                {ok, Evaluate} -> run_snapshot_sample(Remaining, Deadline, Sampler, Evaluate);
                {error, _} = Error -> Error
            end
    end.

run_snapshot_sample(Remaining, Deadline, Sampler, Evaluate) ->
    case Sampler(Remaining) of
        {ok, Sample} ->
            case erlang:monotonic_time(millisecond) < Deadline of
                true -> Evaluate(Sample);
                false -> {error, timeout}
            end;
        {error, _} = Error ->
            Error
    end.

-doc "Request a fresh basic sample using the pinned Linux OTP os_mon helper. Introduced in F5 (unreleased).".
-spec sample(term()) ->
    {ok, {non_neg_integer(), pos_integer()}} | {error, atom()}.
sample(Timeout) when not is_integer(Timeout); Timeout =< 0 ->
    {error, invalid_timeout};
sample(Timeout) ->
    case compatibility() of
        ok -> run_sample(Timeout);
        {error, _} = Error -> Error
    end.

compatibility() ->
    case os:type() of
        {unix, linux} -> check_version();
        _ -> {error, unsupported_platform}
    end.

-doc "Check Linux and pinned OTP os_mon runtime provenance. Introduced in F5 (unreleased).".
-spec runtime_compatible() -> ok | {error, atom()}.
runtime_compatible() ->
    compatibility().

check_version() ->
    case application:load(os_mon) of
        ok -> check_loaded_version();
        {error, {already_loaded, os_mon}} -> check_loaded_version();
        {error, _} -> {error, os_mon_unavailable}
    end.

check_loaded_version() ->
    case
        {
            erlang:system_info(otp_release),
            application:get_key(os_mon, vsn),
            version_at(code:root_dir())
        }
    of
        {"29", {ok, "2.12"}, ok} ->
            ok;
        _ ->
            {error, unsupported_runtime}
    end.

-doc "Verify the pinned OTP version at a runtime root; exported only in test builds. Introduced in F5 (unreleased).".
version_at(Root) ->
    Native = filename:join([Root, "releases", "29", "OTP_VERSION"]),
    Version =
        case file:read_file(Native) of
            {error, enoent} -> file:read_file(filename:join([Root, "config", "otp-version"]));
            Result -> Result
        end,
    case Version of
        {ok, Bytes} ->
            case string:trim(Bytes) of
                <<"29.1.2">> -> ok;
                _ -> {error, unsupported_runtime}
            end;
        _ ->
            {error, unsupported_runtime}
    end.

run_sample(Timeout) ->
    run_sample(Timeout, fun() -> os_mon:open_port("memsup", [{packet, 1}, binary, exit_status]) end).

-doc "Sample memory with an injected helper; exported only in test builds. Introduced in F5 (unreleased).".
run_sample(Timeout, OpenPort) ->
    Parent = self(),
    {Pid, Ref} = spawn_monitor(fun() -> Parent ! {self(), helper_sample(Timeout, OpenPort)} end),
    receive
        {Pid, Result} ->
            erlang:demonitor(Ref, [flush]),
            Result;
        {'DOWN', Ref, process, Pid, _} ->
            {error, helper_failed}
    after Timeout ->
        exit(Pid, kill),
        receive
            {'DOWN', Ref, process, Pid, _} -> ok
        end,
        {error, timeout}
    end.

helper_sample(Timeout, OpenPort) ->
    process_flag(trap_exit, true),
    try OpenPort() of
        Port ->
            try
                true = erlang:port_command(Port, <<1>>),
                Deadline = erlang:monotonic_time(millisecond) + Timeout,
                case receive_packet(Port, Deadline) of
                    {ok, Used} ->
                        case receive_packet(Port, Deadline) of
                            {ok, Total} -> decode(Used, Total);
                            {error, _} = Error -> Error
                        end;
                    {error, _} = Error ->
                        Error
                end
            after
                stop_helper(Port)
            end
    catch
        error:badarg -> {error, helper_failed};
        error:system_limit -> {error, helper_failed}
    end.

stop_helper(Port) ->
    case erlang:port_info(Port) of
        undefined ->
            ok;
        _ ->
            try erlang:port_command(Port, <<3>>) of
                true ->
                    receive
                        {Port, {exit_status, _}} -> ok;
                        {'EXIT', Port, _} -> ok
                    after 250 ->
                        close_helper(Port)
                    end
            catch
                error:badarg -> ok
            end
    end.

close_helper(Port) ->
    case erlang:port_info(Port) of
        undefined -> ok;
        _ -> erlang:port_close(Port)
    end.

-doc "Receive a helper packet before the monotonic deadline; exported only in test builds. Introduced in F5 (unreleased).".
receive_packet(Port, Deadline) ->
    Remaining = max(0, Deadline - erlang:monotonic_time(millisecond)),
    receive
        {Port, {data, Data}} -> {ok, Data};
        {Port, {exit_status, _}} -> {error, helper_failed};
        {'EXIT', Port, _} -> {error, helper_failed}
    after Remaining ->
        {error, timeout}
    end.

-doc "Decode bounded helper measurements; exported only in test builds. Introduced in F5 (unreleased).".
decode(UsedBin, TotalBin) when
    is_binary(UsedBin),
    byte_size(UsedBin) > 0,
    byte_size(UsedBin) =< 16,
    is_binary(TotalBin),
    byte_size(TotalBin) > 0,
    byte_size(TotalBin) =< 16
->
    try
        Used = binary_to_integer(UsedBin, 16),
        Total = binary_to_integer(TotalBin, 16),
        case evaluate({Used, Total}, 1) of
            clear -> {ok, {Used, Total}};
            {error, invalid_sample} -> {error, invalid_sample}
        end
    catch
        error:badarg -> {error, invalid_sample}
    end;
decode(_, _) ->
    {error, invalid_sample}.

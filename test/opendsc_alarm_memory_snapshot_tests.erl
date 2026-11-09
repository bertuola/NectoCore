-module(opendsc_alarm_memory_snapshot_tests).
-behaviour(gen_server).
-include_lib("eunit/include/eunit.hrl").
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).

watermark_mutation_waits_for_sample_test() ->
    {ok, Server} = gen_server:start_link(?MODULE, 0.805, []),
    Parent = self(),
    Sampler = fun(_) ->
        Parent ! {sampling, self()},
        receive
            continue -> {ok, {806, 1000}}
        after 1000 -> {error, timeout}
        end
    end,
    Caller = spawn(fun() ->
        Parent ! {sample_result, opendsc_alarm_memory:sample_raise(Server, 1500, Sampler)}
    end),
    try
        Monitor =
            receive
                {sampling, Pid} -> Pid
            after 1000 -> error(no_sample)
            end,
        _Setter = spawn(fun() ->
            Parent ! setter_started,
            ok = gen_server:call(Server, {set, 0.809}),
            Parent ! setter_completed
        end),
        receive
            setter_started -> ok
        after 1000 -> error(no_setter_start)
        end,
        await_setter_queued(Server, 100),
        receive
            setter_completed -> error(setter_ran_during_sample)
        after 50 -> ok
        end,
        Monitor ! continue,
        receive
            {sample_result, raise} -> ok
        after 2000 -> error(no_result)
        end,
        receive
            setter_completed -> ok
        after 2000 -> error(no_setter)
        end,
        ?assertEqual({ok, 0.809}, opendsc_alarm_memory:state_watermark(sys:get_state(Server)))
    after
        exit(Caller, kill),
        gen_server:stop(Server)
    end.

caller_death_cannot_strand_monitor_test() ->
    {ok, Server} = gen_server:start_link(?MODULE, 0.805, []),
    Parent = self(),
    Sampler = fun(_) ->
        Parent ! sampling,
        receive
        after 100 -> {error, timeout}
        end
    end,
    Caller = spawn(fun() -> opendsc_alarm_memory:sample_raise(Server, 1000, Sampler) end),
    try
        receive
            sampling -> ok
        after 1000 -> error(no_sample)
        end,
        exit(Caller, kill),
        ?assertEqual(ok, gen_server:call(Server, {set, 0.809}, 1000))
    after
        gen_server:stop(Server)
    end.

invalid_monitor_state_does_not_sample_test() ->
    {ok, Server} = gen_server:start_link(?MODULE, invalid, []),
    Parent = self(),
    try
        ?assertEqual(
            {error, invalid_watermark_state},
            opendsc_alarm_memory:sample_raise(Server, 1000, fun(_) -> Parent ! sampled end)
        ),
        receive
            sampled -> error(sampled_invalid_state)
        after 0 -> ok
        end
    after
        gen_server:stop(Server)
    end.

queued_setter_precedes_sample_test() ->
    {ok, Server} = gen_server:start_link(?MODULE, 0.805, []),
    Parent = self(),
    Blocker = spawn(fun() -> gen_server:call(Server, {block, Parent}, 2000) end),
    try
        receive
            {blocked, Server} -> ok
        after 1000 -> error(no_block)
        end,
        _Setter = spawn(fun() ->
            ok = gen_server:call(Server, {set, 0.809}),
            Parent ! setter_completed
        end),
        await_setter_queued(Server, 100),
        _Caller = spawn(fun() ->
            Parent !
                {sample_result,
                    opendsc_alarm_memory:sample_raise(
                        Server, 1000, fun(_) -> {ok, {806, 1000}} end
                    )}
        end),
        Server ! unblock,
        receive
            setter_completed -> ok
        after 1000 -> error(no_setter)
        end,
        receive
            {sample_result, normal} -> ok
        after 1000 -> error(no_result)
        end
    after
        Server ! unblock,
        exit(Blocker, kill),
        gen_server:stop(Server)
    end.

sample_failure_does_not_modify_monitor_test() ->
    {ok, Server} = gen_server:start_link(?MODULE, 0.805, []),
    try
        ?assertEqual(
            {error, monitor_failed},
            opendsc_alarm_memory:sample_raise(Server, 1000, fun(_) -> error(sample_failed) end)
        ),
        ?assertEqual({ok, 0.805}, opendsc_alarm_memory:state_watermark(sys:get_state(Server))),
        ?assertEqual(ok, gen_server:call(Server, {set, 0.809}, 1000))
    after
        gen_server:stop(Server)
    end.

clear_rejects_runtime_watermark_below_clear_threshold_test() ->
    {ok, Server} = gen_server:start_link(?MODULE, 0.6, []),
    Sampler = fun(_) -> {ok, {50, 100}} end,
    try
        ?assertEqual(
            {error, invalid_threshold},
            opendsc_alarm_memory:sample_clear(Server, 1000, 0.6, Sampler)
        ),
        ok = gen_server:call(Server, {set, 0.805}),
        ?assertEqual(clear, opendsc_alarm_memory:sample_clear(Server, 1000, 0.6, Sampler)),
        ok = gen_server:call(Server, {set, 0.59}),
        ?assertEqual(
            {error, invalid_threshold},
            opendsc_alarm_memory:sample_clear(Server, 1000, 0.6, Sampler)
        )
    after
        gen_server:stop(Server)
    end.

expired_queued_request_does_not_sample_test() ->
    {ok, Server} = gen_server:start_link(?MODULE, 0.805, []),
    Parent = self(),
    Blocker = spawn(fun() -> gen_server:call(Server, {block, Parent}, 2000) end),
    try
        receive
            {blocked, Server} -> ok
        after 1000 -> error(no_block)
        end,
        ?assertEqual(
            {error, timeout},
            opendsc_alarm_memory:sample_raise(Server, 50, fun(_) -> Parent ! sampled end)
        ),
        lists:foreach(
            fun(_) ->
                ?assertEqual(
                    {error, monitor_busy},
                    opendsc_alarm_memory:sample_raise(Server, 100, fun(_) -> Parent ! sampled end)
                )
            end,
            lists:seq(1, 20)
        ),
        {messages, Messages} = process_info(Server, messages),
        ?assertEqual(1, length([ok || {system, _, {replace_state, _}} <- Messages])),
        Server ! unblock,
        ?assertEqual(ok, gen_server:call(Server, {set, 0.809}, 1000)),
        await_flight_finished(100),
        receive
            sampled -> error(sampled_expired_request)
        after 0 -> ok
        end
    after
        Server ! unblock,
        exit(Blocker, kill),
        gen_server:stop(Server)
    end.

await_flight_finished(0) ->
    error(flight_not_finished);
await_flight_finished(Remaining) ->
    case whereis(opendsc_alarm_memory_flight) of
        undefined ->
            ok;
        _ ->
            timer:sleep(10),
            await_flight_finished(Remaining - 1)
    end.

monitor_death_returns_error_test() ->
    {ok, Server} = gen_server:start(?MODULE, 0.805, []),
    Parent = self(),
    {Caller, Ref} = spawn_monitor(fun() ->
        Parent !
            {sample_result,
                opendsc_alarm_memory:sample_raise(Server, 1000, fun(_) ->
                    Parent ! sampling,
                    receive
                    after 1000 -> {error, timeout}
                    end
                end)}
    end),
    receive
        sampling -> ok
    after 1000 -> error(no_sample)
    end,
    exit(Server, kill),
    receive
        {sample_result, Result} -> ?assertEqual({error, monitor_unavailable}, Result);
        {'DOWN', Ref, process, Caller, Reason} -> error({caller_failed, Reason})
    after 2000 ->
        exit(Caller, kill),
        error(no_monitor_failure)
    end.

await_setter_queued(_, 0) ->
    error(setter_not_queued);
await_setter_queued(Server, Remaining) ->
    {messages, Messages} = process_info(Server, messages),
    case
        lists:any(
            fun
                ({'$gen_call', _, {set, 0.809}}) -> true;
                (_) -> false
            end,
            Messages
        )
    of
        true ->
            ok;
        false ->
            timer:sleep(10),
            await_setter_queued(Server, Remaining - 1)
    end.

init(Threshold) ->
    {ok,
        {state, {unix, linux}, true, undefined, undefined, false, 60000, 30000, Threshold, 0.05,
            undefined, undefined, undefined, [], []}}.
handle_call({set, Threshold}, _, State) ->
    {reply, ok, setelement(9, State, Threshold)};
handle_call({block, Owner}, _, State) ->
    Owner ! {blocked, self()},
    receive
        unblock -> {reply, ok, State}
    end.
handle_cast(_, State) -> {noreply, State}.
handle_info(_, State) -> {noreply, State}.
terminate(_, _) -> ok.
code_change(_, State, _) -> {ok, State}.

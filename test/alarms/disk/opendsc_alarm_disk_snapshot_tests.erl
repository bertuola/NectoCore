-module(opendsc_alarm_disk_snapshot_tests).
-behaviour(gen_server).
-include_lib("eunit/include/eunit.hrl").
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).

lockless_entry_points_fail_closed_test() ->
    ?assertEqual({error, invalid_timeout}, opendsc_alarm_disk_snapshot:sample(0)),
    ?assertEqual({error, lock_required}, opendsc_alarm_disk_snapshot:sample(1000)),
    ?assertEqual({error, invalid_timeout}, opendsc_alarm_disk_snapshot:sample(0, unused)),
    ?assertEqual(
        {error, lock_required}, opendsc_alarm_disk_snapshot:sample_clear(<<"/mnt">>, 0.7, 1000)
    ),
    ?assertEqual(
        {error, invalid_threshold}, opendsc_alarm_disk_snapshot:sample_clear(<<"/mnt">>, 1.1, 1000)
    ).

snapshot_serializes_effective_threshold_test() ->
    {ok, Server} = gen_server:start_link(?MODULE, 80, []),
    Parent = self(),
    Sampler = fun(_) ->
        Parent ! {sampling, self()},
        receive
            release -> {ok, data()}
        end
    end,
    _Caller = spawn(fun() ->
        Parent ! {result, opendsc_alarm_disk_snapshot:sample(Server, 1000, Sampler)}
    end),
    try
        SamplerPid =
            receive
                {sampling, Pid} -> Pid
            after 1000 -> error(no_sample)
            end,
        _Setter = spawn(fun() ->
            ok = gen_server:call(Server, {set, 90}),
            Parent ! setter_completed
        end),
        await_setter(Server, 100),
        receive
            setter_completed -> error(setter_ran_during_sample)
        after 0 -> ok
        end,
        SamplerPid ! release,
        receive
            {result, {ok, [<<"/mnt">>]}} -> ok
        after 1000 -> error(no_result)
        end,
        receive
            setter_completed -> ok
        after 1000 -> error(no_setter)
        end
    after
        gen_server:stop(Server)
    end.

expired_snapshot_does_not_run_sampler_test() ->
    {ok, Server} = gen_server:start_link(?MODULE, 80, []),
    Parent = self(),
    Blocker = spawn(fun() -> gen_server:call(Server, {block, Parent}, 2000) end),
    try
        receive
            {blocked, Server} -> ok
        after 1000 -> error(no_block)
        end,
        ?assertEqual(
            {error, timeout},
            opendsc_alarm_disk_snapshot:sample(Server, 50, fun(_) -> Parent ! sampled end)
        ),
        lists:foreach(
            fun(_) ->
                ?assertEqual(
                    {error, monitor_busy},
                    opendsc_alarm_disk_snapshot:sample(Server, 100, fun(_) -> Parent ! sampled end)
                )
            end,
            lists:seq(1, 10)
        ),
        Server ! unblock,
        ?assertEqual(ok, gen_server:call(Server, {set, 90}, 1000)),
        receive
            sampled -> error(sampled_expired_request)
        after 0 -> ok
        end
    after
        Server ! unblock,
        exit(Blocker, kill),
        gen_server:stop(Server)
    end.

invalid_watermark_rejects_snapshot_test() ->
    {ok, Server} = gen_server:start_link(?MODULE, invalid, []),
    try
        ?assertEqual(
            {error, invalid_watermark_state},
            opendsc_alarm_disk_snapshot:sample(Server, 1000, fun(_) -> {ok, data()} end)
        )
    after
        gen_server:stop(Server)
    end.

clear_respects_current_raise_threshold_test() ->
    {ok, Server} = gen_server:start_link(?MODULE, 70, []),
    Sampler = fun(_) -> {ok, data()} end,
    try
        ?assertEqual(
            {error, invalid_threshold},
            opendsc_alarm_disk_snapshot:sample_clear(Server, 1000, <<"/mnt">>, 0.7, Sampler)
        ),
        ok = gen_server:call(Server, {set, 80}),
        ?assertEqual(
            retain,
            opendsc_alarm_disk_snapshot:sample_clear(Server, 1000, <<"/mnt">>, 0.7, Sampler)
        ),
        ?assertEqual(
            {error, missing_mount},
            opendsc_alarm_disk_snapshot:sample_clear(Server, 1000, <<"/missing">>, 0.7, Sampler)
        )
    after
        gen_server:stop(Server)
    end.

pinned_linux_fresh_snapshot_test_() ->
    case os:type() of
        {unix, linux} -> {timeout, 15, fun pinned_linux_fresh_snapshot/0};
        _ -> []
    end.

pinned_linux_fresh_snapshot() ->
    {ok, Started} = application:ensure_all_started(os_mon),
    try
        opendsc_alarm_disk_test_support:with_lock(fun(Context) ->
            ?assertEqual(
                {error, service_unavailable}, opendsc_alarm_disk_command:sample(5000, Context)
            ),
            ?assertEqual(
                {error, service_unavailable}, opendsc_alarm_disk_snapshot:sample(5000, Context)
            )
        end)
    after
        case lists:member(os_mon, Started) of
            true -> ok = application:stop(os_mon);
            false -> ok
        end
    end.

data() ->
    <<
        "Filesystem 1K-blocks Used Available Use% Mounted on\n"
        "/dev/a 100 80 20 80% /mnt\n"
    >>.

await_setter(_, 0) ->
    error(setter_not_queued);
await_setter(Server, Remaining) ->
    {messages, Messages} = process_info(Server, messages),
    case
        lists:any(
            fun
                ({'$gen_call', _, {set, 90}}) -> true;
                (_) -> false
            end,
            Messages
        )
    of
        true ->
            ok;
        false ->
            timer:sleep(10),
            await_setter(Server, Remaining - 1)
    end.

init(Threshold) -> {ok, {state, Threshold, 1000, {unix, linux}, [], unused}}.
handle_call({set, Threshold}, _, State) ->
    {reply, ok, setelement(2, State, Threshold)};
handle_call({block, Owner}, _, State) ->
    Owner ! {blocked, self()},
    receive
        unblock -> {reply, ok, State}
    end.
handle_cast(_, State) -> {noreply, State}.
handle_info(_, State) -> {noreply, State}.
terminate(_, _) -> ok.
code_change(_, State, _) -> {ok, State}.

-module(opendsc_config_test_support_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("kernel/include/file.hrl").

peer_fixture_retains_existing_address_constraints_test() ->
    Peer = opendsc_config_test_support:inbound(<<"synthetic">>, <<"tcp-primary">>),
    SchemaPeer = (maps:without(
        [<<"listener_id">>, <<"origin_host">>, <<"origin_realm">>], Peer
    ))#{
        <<"diameter_host">> => <<"synthetic.example.net">>,
        <<"diameter_realm">> => <<"example.net">>,
        <<"local_port">> => 3868
    },
    ?assertMatch(
        {ok, [#{id := <<"synthetic">>, local_address := {127, 0, 0, 1}}], []},
        opendsc_config:decode(
            json:encode(#{<<"schema_version">> => 1, <<"peers">> => [SchemaPeer]}), #{}
        )
    ).

fixture_cleanup_after_failure_test() ->
    Owner = self(),
    ?assertError(
        injected,
        opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
            Directory = maps:get(directory, Fixture),
            Owner ! {fixture_directory, Directory},
            Primary = maps:get(diameter_file, Fixture),
            {ok, Contents} = file:read_file(Primary),
            ?assertMatch(#{<<"schema_version">> := 2, <<"peers">> := []}, json:decode(Contents)),
            {ok, Info} = file:read_file_info(Primary),
            ?assertEqual(8#600, Info#file_info.mode band 8#777),
            State = maps:get(config_state_dir, Fixture),
            ok = file:write_file(filename:join(State, "partial"), <<"synthetic">>),
            ok = file:change_mode(State, 8#500),
            error(injected)
        end)
    ),
    receive
        {fixture_directory, Directory} ->
            ?assertEqual({error, enoent}, file:read_link_info(Directory))
    after 1000 ->
        error(missing_fixture_directory)
    end.

ordered_start_and_inverse_failures_test() ->
    {ok, Controller} = opendsc_config_fault_transport:plan([fail, inverse_fail]),
    try
        ?assertEqual({error, injected_start_failure}, start(Controller)),
        ?assertEqual({error, injected_inverse_failure}, start(Controller)),
        ?assertEqual({error, unplanned_test_start}, start(Controller))
    after
        ok = opendsc_config_fault_transport:stop(Controller)
    end.

delayed_start_is_explicitly_released_test() ->
    {ok, Controller} = opendsc_config_fault_transport:plan([{delay, fail}]),
    Parent = self(),
    {Worker, Monitor} = spawn_monitor(fun() -> Parent ! {started, self(), start(Controller)} end),
    try
        receive
            {fault_waiting, Controller, Worker} -> ok
        after 1000 ->
            error(start_not_delayed)
        end,
        receive
            {started, Worker, _} -> error(start_completed_before_release)
        after 0 ->
            ok
        end,
        ok = opendsc_config_fault_transport:release(Controller),
        receive
            {started, Worker, Result} ->
                ?assertEqual({error, injected_start_failure}, Result)
        after 1000 ->
            error(released_start_missing)
        end,
        receive
            {'DOWN', Monitor, process, Worker, normal} -> ok
        after 1000 ->
            error(start_worker_not_joined)
        end
    after
        exit(Worker, kill),
        demonitor(Monitor, [flush]),
        ok = opendsc_config_fault_transport:stop(Controller)
    end.

start(Controller) ->
    opendsc_config_fault_transport:start(
        {listen, make_ref()}, unused_service, [{fault_controller, Controller}]
    ).

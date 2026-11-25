-module(opendsc_s13_backend_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").

-export([all/0, init_per_suite/1, end_per_suite/1, init_per_testcase/2, end_per_testcase/2]).
-export([
    backend_returns_each_equipment_status/1,
    unknown_equipment_returns_vendor_error/1,
    screening_precedes_backend_invocation/1,
    invalid_backend_answers_fail_closed/1,
    deadline_returns_too_busy/1,
    duplicate_requests_join_and_replay/1,
    backend_alarm_raises_and_clears/1
]).

all() ->
    [
        backend_returns_each_equipment_status,
        unknown_equipment_returns_vendor_error,
        screening_precedes_backend_invocation,
        invalid_backend_answers_fail_closed,
        deadline_returns_too_busy,
        duplicate_requests_join_and_replay,
        backend_alarm_raises_and_clears
    ].

init_per_suite(Config) ->
    BuildBaseDir = test_build_base_dir(),
    Ebin = filename:join([
        BuildBaseDir, "test_eir", "default", "lib", "opendsc_test_eir", "ebin"
    ]),
    true = code:add_patha(Ebin),
    {ok, Started} = application:ensure_all_started(diameter),
    {ok, EirStarted} = application:ensure_all_started(opendsc_test_eir),
    [{eir_ebin, Ebin}, {eir_started, EirStarted}, {diameter_started, Started} | Config].

end_per_suite(Config) ->
    lists:foreach(fun application:stop/1, lists:reverse(?config(eir_started, Config))),
    lists:foreach(fun application:stop/1, lists:reverse(?config(diameter_started, Config))),
    true = code:del_path(?config(eir_ebin, Config)),
    Config.

init_per_testcase(TestCase, Config) ->
    DiskContext =
        case os:type() of
            {unix, linux} -> opendsc_alarm_disk_test_support:start_ct_service();
            _ -> undefined
        end,
    ok = opendsc_test_eir_counter:reset(),
    {ok, Mme} = opendsc_s13_peer:start(mme, self()),
    Fixture = setup(TestCase, Mme, DiskContext),
    try
        ok = opendsc:start(),
        {ok, Connected} = opendsc_s13_peer:connect_to(
            Mme, {127, 0, 0, 1}, maps:get(listener_port, Fixture)
        ),
        [{mme, Connected}, {fixture, Fixture} | Config]
    catch
        Class:Reason:Stack ->
            ok = opendsc_s13_peer:stop(Mme),
            cleanup(Fixture),
            stop_disk_context(DiskContext),
            erlang:raise(Class, Reason, Stack)
    end.

end_per_testcase(_TestCase, Config) ->
    ok = opendsc:stop(),
    ok = opendsc_s13_peer:stop(?config(mme, Config)),
    cleanup(?config(fixture, Config)),
    stop_disk_context(maps:get(disk_context, ?config(fixture, Config))),
    ok = opendsc_test_eir_counter:reset(),
    Config.

backend_returns_each_equipment_status(Config) ->
    Mme = ?config(mme, Config),
    lists:foreach(
        fun(Status) ->
            ok = opendsc_test_eir_counter:set_outcome({status, Status}),
            #diameter_packet{msg = ['ECA' | Answer]} = call_backend(Mme),
            ?assertEqual(2001, single(maps:get('Result-Code', Answer))),
            ?assertEqual(Status, single(maps:get('Equipment-Status', Answer))),
            ?assertEqual(1, single(maps:get('Auth-Session-State', Answer)))
        end,
        [0, 1, 2]
    ),
    ?assertEqual(3, opendsc_test_eir_counter:count()).

unknown_equipment_returns_vendor_error(Config) ->
    Mme = ?config(mme, Config),
    ok = opendsc_test_eir_counter:set_outcome(unknown_equipment),
    #diameter_packet{msg = ['ECA' | Answer]} = call_backend(Mme),
    ?assertEqual(false, maps:is_key('Result-Code', Answer)),
    [ExperimentalResult] = maps:get('Experimental-Result', Answer),
    ?assertEqual(10415, single(maps:get('Vendor-Id', ExperimentalResult))),
    ?assertEqual(5422, single(maps:get('Experimental-Result-Code', ExperimentalResult))),
    ?assertEqual(1, single(maps:get('Auth-Session-State', Answer))),
    ?assertEqual(1, opendsc_test_eir_counter:count()).

screening_precedes_backend_invocation(Config) ->
    Mme = ?config(mme, Config),
    #diameter_packet{msg = [_AnswerName | Answer]} = call_backend(Mme),
    ?assertEqual(5003, single(maps:get('Result-Code', Answer))),
    ?assertEqual(0, opendsc_test_eir_counter:count()).

invalid_backend_answers_fail_closed(Config) ->
    Mme = ?config(mme, Config),
    lists:foreach(
        fun(Outcome) ->
            ok = opendsc_test_eir_counter:set_outcome(Outcome),
            #diameter_packet{msg = [_AnswerName | Answer]} = call_backend(Mme),
            ?assertEqual(5012, single(maps:get('Result-Code', Answer))),
            ?assertEqual(false, maps:is_key('Equipment-Status', Answer))
        end,
        [{status, 3}, missing_status]
    ),
    ?assertEqual(2, opendsc_test_eir_counter:count()).

deadline_returns_too_busy(Config) ->
    Mme = ?config(mme, Config),
    ok = opendsc_test_eir_counter:set_outcome(late),
    #diameter_packet{msg = [_AnswerName | Answer]} = call_backend(Mme),
    ?assertEqual(3004, single(maps:get('Result-Code', Answer))),
    ?assertEqual(1, opendsc_test_eir_counter:count()).

duplicate_requests_join_and_replay(Config) ->
    Mme = ?config(mme, Config),
    ok = opendsc_test_eir_counter:set_outcome({status, 1, 250}),
    First = request_packet(Mme, 701, 801, false),
    Retransmission = request_packet(Mme, 702, 801, true),
    Parent = self(),
    _ = spawn(fun() -> Parent ! {first, send_request(Mme, First)} end),
    await_count(1, 100),
    _ = spawn(fun() -> Parent ! {second, send_request(Mme, Retransmission)} end),
    #diameter_packet{msg = ['ECA' | FirstAnswer]} = receive_answer(first),
    #diameter_packet{msg = ['ECA' | SecondAnswer]} = receive_answer(second),
    ?assertEqual(FirstAnswer, SecondAnswer),
    Replay = request_packet(Mme, 703, 801, false),
    #diameter_packet{msg = ['ECA' | ReplayAnswer]} = send_request(Mme, Replay),
    ?assertEqual(FirstAnswer, ReplayAnswer),
    ?assertEqual(1, opendsc_test_eir_counter:count()).

backend_alarm_raises_and_clears(Config) ->
    Mme = ?config(mme, Config),
    ok = opendsc_test_eir_counter:set_outcome(crash),
    lists:foreach(
        fun(_) ->
            #diameter_packet{msg = [_AnswerName | Answer]} = call_backend(Mme),
            ?assertEqual(5012, single(maps:get('Result-Code', Answer)))
        end,
        [1, 2]
    ),
    ?assert(backend_alarm_active()),
    ok = opendsc_test_eir_counter:set_outcome({status, 0}),
    #diameter_packet{} = call_backend(Mme),
    timer:sleep(1200),
    ?assertNot(backend_alarm_active()).

call_backend(Mme) ->
    ['ECR' | Request] = opendsc_s13_peer:request_message(Mme),
    send_request(Mme, ['ECR' | Request#{'Destination-Realm' => <<"example.net">>}]).

request_packet(Mme, HopByHop, EndToEnd, IsRetransmitted) ->
    ['ECR' | Request] = opendsc_s13_peer:request_message(Mme),
    #diameter_packet{bin = Wire} = diameter_codec:encode(
        opendsc_s13_r19, ['ECR' | Request#{'Destination-Realm' => <<"example.net">>}]
    ),
    #diameter_packet{header = Header, avps = Avps} = diameter_codec:decode(
        opendsc_s13_r19, Wire
    ),
    #diameter_packet{
        header = Header#diameter_header{
            hop_by_hop_id = HopByHop,
            end_to_end_id = EndToEnd,
            is_retransmitted = IsRetransmitted
        },
        avps = Avps
    }.

send_request(#{service := Service}, [Name | Avps] = Message) when is_atom(Name), is_map(Avps) ->
    case diameter:call(Service, s13, Message, [{timeout, 5000}]) of
        #diameter_packet{} = Answer -> Answer;
        {ok, #diameter_packet{} = Answer} -> Answer;
        {error, _} = Error -> ct:fail({diameter_call_failed, Error})
    end;
send_request(#{service := Service}, [#diameter_header{} = Header | Avps]) ->
    case diameter:call(Service, s13, [Header | Avps], [{timeout, 5000}]) of
        #diameter_packet{} = Answer -> Answer;
        {ok, #diameter_packet{} = Answer} -> Answer;
        {error, _} = Error -> ct:fail({diameter_call_failed, Error})
    end;
send_request(#{service := Service}, #diameter_packet{header = Header, avps = Avps}) ->
    send_request(#{service => Service}, [Header | Avps]).

receive_answer(Tag) ->
    receive
        {Tag, #diameter_packet{} = Answer} -> Answer;
        {Tag, Other} -> ct:fail({unexpected_diameter_answer, Tag, Other})
    after 6000 ->
        ct:fail({diameter_answer_timeout, Tag})
    end.

await_count(_Expected, 0) ->
    ct:fail(backend_invocation_timeout);
await_count(Expected, Attempts) ->
    case     opendsc_test_eir_counter:count() of
        Expected -> ok;
        _ -> timer:sleep(10), await_count(Expected, Attempts - 1)
    end.

backend_alarm_active() ->
    lists:any(
        fun
            (#{key := {backend_failing, {backend, <<"s13-eir">>}}}) -> true;
            (_) -> false
        end,
        opendsc_alarm:active()
    ).

setup(TestCase, Mme, DiskContext) ->
    _ = application:load(opendsc),
    Root = "/tmp/opendsc-s13-backend-" ++
        binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(12))),
    ok = file:make_dir(Root),
    ok = file:change_mode(Root, 8#700),
    StateDir = make_private_dir(Root, "state"),
    CaptureDir = make_private_dir(Root, "captures"),
    PeersFile = filename:join(Root, "peers.json"),
    ListenerPort = free_port(),
    Peer = #{
        <<"id">> => <<"mme">>,
        <<"diameter_host">> => maps:get(identity, Mme),
        <<"diameter_realm">> => <<"example.net">>,
        <<"direction">> => <<"inbound">>,
        <<"address">> => <<"127.0.0.1">>,
        <<"local_address">> => <<"127.0.0.1">>,
        <<"local_identity">> => <<"opendsc.example.net">>,
        <<"local_port">> => ListenerPort
    },
    Applications =
        case TestCase of
            screening_precedes_backend_invocation -> [16777251];
            _ -> [16777252]
        end,
    Partner = #{
        <<"id">> => <<"mme-partner">>,
        <<"peer_ids">> => [<<"mme">>],
        <<"inbound_origin_realms">> => [<<"example.net">>],
        <<"outbound_destination_realms">> => [<<"example.net">>],
        <<"screening_mode">> => <<"enforce">>,
        <<"applications">> => Applications,
        <<"commands">> => [324],
        <<"on_reject">> => #{
            <<"action">> => <<"answer">>,
            <<"result_code">> => 5003
        },
        <<"remove_avps">> => []
    },
    AnswerTimeout =
        case TestCase of
            duplicate_requests_join_and_replay -> 1000;
            _ -> 120
        end,
    Backend = #{
        <<"id">> => <<"s13-eir">>,
        <<"module">> => <<"opendsc_test_eir">>,
        <<"local_identity">> => <<"opendsc.example.net">>,
        <<"applications">> => [16777252],
        <<"answer_timeout_ms">> => AnswerTimeout,
        <<"duplicate_handling">> => true,
        <<"duplicate_window_ms">> => 2000,
        <<"alarm_raise_count">> => 2,
        <<"alarm_clear_count">> => 1,
        <<"alarm_window_ms">> => 250
    },
    Document = #{
        <<"schema_version">> => 1,
        <<"peers">> => [Peer],
        <<"partners">> => [Partner],
        <<"routes">> => [],
        <<"roles">> => [],
        <<"backends">> => [Backend]
    },
    ok = file:write_file(PeersFile, json:encode(Document)),
    ok = file:change_mode(PeersFile, 8#600),
    EnvKeys = [
        origin_host,
        origin_realm,
        listen_address,
        listen_port,
        peers_file,
        config_state_dir,
        capture_directory,
        capture_storage_quota_bytes,
        tcp_listeners,
        vendor_id,
        tc_ms,
        capx_timeout_ms,
        dpa_timeout_ms,
        tw_ms,
        application_modules
    ],
    PreviousEnv = maps:from_list([{Key, application:get_env(opendsc, Key)} || Key <- EnvKeys]),
    lists:foreach(
        fun({Key, Value}) -> ok = application:set_env(opendsc, Key, Value) end,
        [
            {origin_host, <<"opendsc.example.net">>},
            {origin_realm, <<"example.net">>},
            {listen_address, <<"127.0.0.1">>},
            {listen_port, free_port()},
            {peers_file, PeersFile},
            {config_state_dir, StateDir},
            {capture_directory, CaptureDir},
            {capture_storage_quota_bytes, 1048576},
            {tcp_listeners, [
                #{
                    id => <<"mme">>,
                    addresses => [<<"127.0.0.1">>],
                    port => ListenerPort
                }
            ]},
            {vendor_id, 10415},
            {tc_ms, 1000},
            {capx_timeout_ms, 1000},
            {dpa_timeout_ms, 200},
            {tw_ms, 6000},
            {application_modules, #{
                16777252 => #{alias => s13, dictionary => opendsc_s13_r19}
            }}
        ]
    ),
    #{
        root => Root,
        peers_file => PeersFile,
        listener_port => ListenerPort,
        previous_env => PreviousEnv,
        env_keys => EnvKeys,
        disk_context => DiskContext
    }.

make_private_dir(Root, Name) ->
    Path = filename:join(Root, Name),
    ok = file:make_dir(Path),
    ok = file:change_mode(Path, 8#700),
    Path.

cleanup(#{root := Root, previous_env := PreviousEnv, env_keys := EnvKeys}) ->
    lists:foreach(
        fun(Key) ->
            case maps:get(Key, PreviousEnv) of
                {ok, Value} -> ok = application:set_env(opendsc, Key, Value);
                undefined -> ok = application:unset_env(opendsc, Key)
            end
        end,
        EnvKeys
    ),
    _ = file:del_dir_r(Root),
    ok.

test_build_base_dir() ->
    filename:dirname(
        filename:dirname(filename:dirname(filename:absname(code:lib_dir(opendsc))))
    ).

stop_disk_context(undefined) ->
    ok;
stop_disk_context(Context) ->
    opendsc_alarm_disk_test_support:stop_ct_service(Context).

free_port() ->
    {ok, Socket} = gen_tcp:listen(0, [{ip, {127, 0, 0, 1}}]),
    {ok, {{127, 0, 0, 1}, Port}} = inet:sockname(Socket),
    ok = gen_tcp:close(Socket),
    Port.

single([Value]) ->
    Value;
single(Value) ->
    Value.

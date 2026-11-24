-module(opendsc_slg_backend_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").

-export([all/0, init_per_suite/1, end_per_suite/1, init_per_testcase/2, end_per_testcase/2]).
-export([
    local_backend_answers_plr_and_lrr/1,
    backend_originates_plr_and_lrr/1,
    backend_originated_named_destination_has_no_fallback/1,
    backend_failures_are_explicit/1,
    duplicate_store_full_fails/1,
    unbound_local_identity_is_rejected/1
]).

all() ->
    [
        local_backend_answers_plr_and_lrr,
        backend_originates_plr_and_lrr,
        backend_originated_named_destination_has_no_fallback,
        backend_failures_are_explicit,
        duplicate_store_full_fails,
        unbound_local_identity_is_rejected
    ].

init_per_suite(Config) ->
    {ok, Started} = application:ensure_all_started(diameter),
    [{diameter_started, Started} | Config].

end_per_suite(Config) ->
    lists:foreach(fun application:stop/1, lists:reverse(?config(diameter_started, Config))),
    Config.

init_per_testcase(TestCase, Config) ->
    {ok, Gmlc} = opendsc_slg_peer:start(gmlc, self()),
    {ok, Mme} = opendsc_slg_peer:start(mme, self()),
    ExtraPeers =
        case TestCase of
            backend_originated_named_destination_has_no_fallback ->
                {ok, Alternate} = opendsc_slg_peer:start(mme, self()),
                #{alternate => Alternate};
            _ ->
                #{}
        end,
    Peers = maps:merge(#{gmlc => Gmlc, mme => Mme}, ExtraPeers),
    Sampler = opendsc_alarm_disk_test_support:start_ct_service(),
    Fixture = setup(TestCase, Peers, Sampler),
    try
        ok = opendsc:start(),
        Connected = maps:map(
            fun(Role, Peer) ->
                case {TestCase, Role} of
                    {backend_originated_named_destination_has_no_fallback, mme} ->
                        Peer;
                    _ ->
                        {ok, ConnectedPeer} = opendsc_slg_peer:connect_to(
                            Peer, {127, 0, 0, 1}, maps:get(Role, maps:get(listeners, Fixture))
                        ),
                        ConnectedPeer
                end
            end,
            Peers
        ),
        [
            {synthetic_peers, Connected},
            {sampler, Sampler},
            {fixture, Fixture}
            | Config
        ]
    catch
        Class:Reason:Stack ->
            stop_peers(Peers),
            cleanup(Fixture),
            opendsc_alarm_disk_test_support:stop_ct_service(Sampler),
            erlang:raise(Class, Reason, Stack)
    end.

end_per_testcase(_TestCase, Config) ->
    ok = opendsc:stop(),
    stop_peers(?config(synthetic_peers, Config)),
    cleanup(?config(fixture, Config)),
    opendsc_alarm_disk_test_support:stop_ct_service(?config(sampler, Config)),
    Config.

local_backend_answers_plr_and_lrr(Config) ->
    Peers = ?config(synthetic_peers, Config),
    Gmlc = maps:get(gmlc, Peers),
    Mme = maps:get(mme, Peers),
    assert_result(
        opendsc_slg_peer:call(Gmlc, 'PLR', <<"opendsc.example.net">>),
        'Provide-Location-Answer'
    ),
    assert_result(
        opendsc_slg_peer:call(Mme, 'LRR', <<"opendsc.example.net">>),
        'Location-Report-Answer'
    ),
    ?assertEqual(0, opendsc_slg_peer:request_count(Gmlc)),
    ?assertEqual(0, opendsc_slg_peer:request_count(Mme)).

backend_originates_plr_and_lrr(Config) ->
    Peers = ?config(synthetic_peers, Config),
    Gmlc = maps:get(gmlc, Peers),
    Mme = maps:get(mme, Peers),
    {ok, ['Provide-Location-Answer' | PlrAnswer]} = opendsc_slg_backend_fixture:originate(
        <<"opendsc.example.net">>,
        'Provide-Location-Request',
        plr_message(opendsc_slg_peer:identity(Mme)),
        []
    ),
    ?assertEqual(2001, single(maps:get('Result-Code', PlrAnswer))),
    ?assertEqual(1, opendsc_slg_peer:request_count(Mme)),
    {ok, ['Location-Report-Answer' | LrrAnswer]} = opendsc_slg_backend_fixture:originate(
        <<"opendsc.example.net">>,
        'Location-Report-Request',
        lrr_message(opendsc_slg_peer:identity(Gmlc)),
        []
    ),
    ?assertEqual(2001, single(maps:get('Result-Code', LrrAnswer))),
    ?assertEqual(1, opendsc_slg_peer:request_count(Gmlc)).

backend_originated_named_destination_has_no_fallback(Config) ->
    Peers = ?config(synthetic_peers, Config),
    Mme = maps:get(mme, Peers),
    Alternate = maps:get(alternate, Peers),
    Result = opendsc_slg_backend_fixture:originate(
        <<"opendsc.example.net">>,
        'Provide-Location-Request',
        plr_message(opendsc_slg_peer:identity(Mme)),
        []
    ),
    ?assertMatch({error, _}, Result),
    ?assertEqual(0, opendsc_slg_peer:request_count(Mme)),
    ?assertEqual(0, opendsc_slg_peer:request_count(Alternate)).

backend_failures_are_explicit(Config) ->
    Gmlc = maps:get(gmlc, ?config(synthetic_peers, Config)),
    lists:foreach(
        fun({Outcome, Expected}) ->
            ok = application:set_env(opendsc_slg_backend_fixture, outcome, Outcome),
            #diameter_packet{msg = [_AnswerName | Answer]} =
                opendsc_slg_peer:call(Gmlc, 'PLR', <<"opendsc.example.net">>),
            ?assertEqual(Expected, single(maps:get('Result-Code', Answer)))
        end,
        [{crash, 5012}, {timeout, 3004}, {invalid_answer, 5012}]
    ),
    ok = application:unset_env(opendsc_slg_backend_fixture, outcome).

duplicate_store_full_fails(Config) ->
    Gmlc = maps:get(gmlc, ?config(synthetic_peers, Config)),
    lists:foreach(
        fun(EndToEnd) ->
            {claimed, _Token} = opendsc_backend_store:claim(
                <<"capacity.example.net">>,
                EndToEnd,
                self(),
                0,
                100000
            )
        end,
        lists:seq(1, 10000)
    ),
    #diameter_packet{msg = [_AnswerName | Answer]} =
        opendsc_slg_peer:call(Gmlc, 'PLR', <<"opendsc.example.net">>),
    ?assertEqual(3004, single(maps:get('Result-Code', Answer))).

unbound_local_identity_is_rejected(_Config) ->
    ?assertEqual(
        {error, unsupported_application},
        opendsc_slg_backend_fixture:originate(
            <<"unbound.example.net">>,
            'Provide-Location-Request',
            plr_message(<<"mme.example.net">>),
            []
        )
    ).

assert_result(
    #diameter_packet{
        msg = [AnswerName | Answer]
    },
    AnswerName
) ->
    ?assertEqual(2001, single(maps:get('Result-Code', Answer)));
assert_result(Other, AnswerName) ->
    ct:fail({unexpected_backend_response, AnswerName, Other}).

plr_message(DestinationHost) ->
    [
        'Provide-Location-Request'
        | #{
            'Session-Id' => <<"opendsc.example.net;slg;plr">>,
            'Auth-Session-State' => 1,
            'Destination-Host' => DestinationHost,
            'Destination-Realm' => <<"example.net">>,
            'SLg-Location-Type' => 0,
            'LCS-EPS-Client-Name' => #{'LCS-Name-String' => <<"synthetic-gmlc">>},
            'LCS-Client-Type' => 0
        }
    ].

lrr_message(DestinationHost) ->
    [
        'Location-Report-Request'
        | #{
            'Session-Id' => <<"opendsc.example.net;slg;lrr">>,
            'Auth-Session-State' => 1,
            'Destination-Host' => DestinationHost,
            'Destination-Realm' => <<"example.net">>,
            'Location-Event' => 0
        }
    ].

setup(TestCase, Peers, Sampler) ->
    _ = application:load(opendsc),
    Root =
        "/tmp/opendsc-slg-backend-" ++
            binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(12))),
    ok = file:make_dir(Root),
    ok = file:change_mode(Root, 8#700),
    CaptureDir = private_dir(Root, "captures"),
    PeersFile = filename:join(Root, "peers.json"),
    Entries = lists:sort(maps:to_list(Peers)),
    Ports = free_ports(length(Entries) + 1),
    [PrimaryPort | PeerPorts] = Ports,
    PortMap = maps:from_list(lists:zip([Role || {Role, _} <- Entries], PeerPorts)),
    PeerDocs = [
        peer_document(peer_id(Role), Peer, maps:get(Role, PortMap))
     || {Role, Peer} <- Entries
    ],
    Partners = [
        partner_document(peer_id(Role))
     || {Role, _} <- Entries
    ],
    Backend = #{
        <<"id">> => <<"slg-backend">>,
        <<"module">> => <<"opendsc_slg_backend_fixture">>,
        <<"local_identity">> => <<"opendsc.example.net">>,
        <<"applications">> => [16777255],
        <<"answer_timeout_ms">> =>
            case TestCase of
                backend_failures_are_explicit -> 100;
                _ -> 1000
            end,
        <<"duplicate_handling">> => true,
        <<"duplicate_window_ms">> => 1000
    },
    Document = #{
        <<"schema_version">> => 1,
        <<"peers">> => PeerDocs,
        <<"routes">> => [
            #{
                <<"realm">> => <<"example.net">>,
                <<"application_id">> => 16777255,
                <<"peers">> => [
                    #{<<"peer_id">> => <<"gmlc">>},
                    #{<<"peer_id">> => <<"mme">>}
                    | alternate_route(TestCase)
                ]
            }
        ],
        <<"partners">> => Partners,
        <<"roles">> => [],
        <<"backends">> => [Backend],
        <<"management_users">> => []
    },
    {ok, _, _} = opendsc_config_schema:decode_operational(Document, #{
        listener_catalogue => listener_catalogue(Entries, PortMap),
        legacy_inbound_listener_map => #{},
        primary_identity => <<"opendsc.example.net">>,
        source => seed
    }),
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
        alarm_history_path,
        tcp_listeners,
        vendor_id,
        tc_ms,
        capx_timeout_ms,
        tw_ms,
        application_modules
    ],
    PreviousEnv = maps:from_list([{Key, application:get_env(opendsc, Key)} || Key <- EnvKeys]),
    TcpListeners = [
        #{
            id => peer_id(Role),
            port => maps:get(Role, PortMap),
            addresses => [<<"127.0.0.1">>]
        }
     || {Role, _} <- Entries
    ],
    lists:foreach(
        fun({Key, Value}) -> ok = application:set_env(opendsc, Key, Value) end,
        [
            {origin_host, <<"opendsc.example.net">>},
            {origin_realm, <<"example.net">>},
            {listen_address, <<"127.0.0.1">>},
            {listen_port, PrimaryPort},
            {peers_file, PeersFile},
            {capture_directory, CaptureDir},
            {capture_storage_quota_bytes, 1048576},
            {alarm_history_path, maps:get(history, Sampler)},
            {tcp_listeners, TcpListeners},
            {vendor_id, 10415},
            {tc_ms, 1000},
            {capx_timeout_ms, 1000},
            {tw_ms, 6000},
            {application_modules, #{
                16777255 => #{alias => slg, dictionary => opendsc_slg_r19}
            }}
        ]
    ),
    #{
        root => Root,
        listeners => PortMap,
        previous_env => PreviousEnv,
        env_keys => EnvKeys
    }.

listener_catalogue(Entries, PortMap) ->
    maps:from_list([
        {
            peer_id(Role),
            #{
                id => peer_id(Role),
                port => maps:get(Role, PortMap),
                transport => tcp,
                addresses => [{127, 0, 0, 1}]
            }
        }
     || {Role, _} <- Entries
    ]).

alternate_route(backend_originated_named_destination_has_no_fallback) ->
    [#{<<"peer_id">> => <<"alternate">>, <<"priority">> => 1}];
alternate_route(_) ->
    [].

peer_document(Id, Peer, Port) ->
    #{
        <<"id">> => Id,
        <<"diameter_host">> => opendsc_slg_peer:identity(Peer),
        <<"diameter_realm">> => <<"example.net">>,
        <<"direction">> => <<"inbound">>,
        <<"address">> => <<"127.0.0.1">>,
        <<"local_address">> => <<"127.0.0.1">>,
        <<"local_port">> => Port
    }.

partner_document(Id) ->
    #{
        <<"id">> => <<Id/binary, "-partner">>,
        <<"peer_ids">> => [Id],
        <<"inbound_origin_realms">> => [<<"example.net">>],
        <<"outbound_destination_realms">> => [<<"example.net">>],
        <<"applications">> => [16777255],
        <<"commands">> => [8388620, 8388621],
        <<"on_reject">> => #{<<"action">> => <<"answer">>, <<"result_code">> => 5003},
        <<"remove_avps">> => []
    }.

private_dir(Root, Name) ->
    Path = filename:join(Root, Name),
    ok = file:make_dir(Path),
    ok = file:change_mode(Path, 8#700),
    Path.

cleanup(#{root := Root, previous_env := PreviousEnv, env_keys := EnvKeys}) ->
    _ = application:unset_env(opendsc_slg_backend_fixture, outcome),
    lists:foreach(
        fun(Key) ->
            case maps:get(Key, PreviousEnv) of
                {ok, Value} -> ok = application:set_env(opendsc, Key, Value);
                undefined -> ok = application:unset_env(opendsc, Key)
            end
        end,
        EnvKeys
    ),
    ok = file:del_dir_r(Root).

stop_peers(Peers) ->
    maps:foreach(fun(_Role, Peer) -> ok = opendsc_slg_peer:stop(Peer) end, Peers).

peer_id(gmlc) -> <<"gmlc">>;
peer_id(mme) -> <<"mme">>;
peer_id(alternate) -> <<"alternate">>.

single([Value]) -> Value;
single(Value) -> Value.

free_ports(Count) ->
    [free_port() || _ <- lists:seq(1, Count)].

free_port() ->
    {ok, Socket} = gen_tcp:listen(0, [{ip, {127, 0, 0, 1}}, {active, false}]),
    {ok, {{127, 0, 0, 1}, Port}} = inet:sockname(Socket),
    ok = gen_tcp:close(Socket),
    Port.

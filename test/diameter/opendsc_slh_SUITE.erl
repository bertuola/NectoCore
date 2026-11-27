-module(opendsc_slh_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").

-export([
    all/0,
    init_per_suite/1,
    end_per_suite/1,
    init_per_testcase/2,
    end_per_testcase/2,
    rir_ria_relay/1,
    rir_ria_proxy/1,
    rir_msisdn/1,
    rir_then_separate_plr/1,
    unknown_mme_plr_denied/1,
    unauthorized_mme_plr_denied/1,
    unreachable_mme_plr_denied/1,
    denied_or_unroutable_rir/1,
    unauthorized_hss_not_reached/1,
    missing_mme_ria_rejected/1,
    non_mme_ria_rejected/1,
    backend_local_rir/1,
    backend_invalid_ria_rejected/1,
    backend_crash_rejected/1,
    backend_timeout_rejected/1,
    backend_missing_binding_rejected/1,
    backend_full_duplicate_store_rejected/1
]).

all() ->
    [
        rir_ria_relay,
        rir_ria_proxy,
        rir_msisdn,
        rir_then_separate_plr,
        unknown_mme_plr_denied,
        unauthorized_mme_plr_denied,
        unreachable_mme_plr_denied,
        denied_or_unroutable_rir,
        unauthorized_hss_not_reached,
        missing_mme_ria_rejected,
        non_mme_ria_rejected,
        backend_local_rir,
        backend_invalid_ria_rejected,
        backend_crash_rejected,
        backend_timeout_rejected,
        backend_missing_binding_rejected,
        backend_full_duplicate_store_rejected
    ].

init_per_suite(Config) ->
    {ok, Started} = application:ensure_all_started(diameter),
    [{diameter_started, Started} | Config].

end_per_suite(Config) ->
    lists:foreach(fun application:stop/1, lists:reverse(?config(diameter_started, Config))),
    Config.

init_per_testcase(TestCase, Config) ->
    ok = opendsc_slh_backend_fixture:reset(),
    ok = opendsc_slh_backend_fixture:set_outcome(backend_outcome(TestCase)),
    {ok, Gmlc} = opendsc_slh_peer:start(gmlc, self()),
    ExtraPeers = start_extra_peers(TestCase),
    HssOutcome =
        case maps:find(slg_mme, ExtraPeers) of
            {ok, Mme} ->
                {valid, opendsc_slg_peer:identity(Mme)};
            error when TestCase =:= unknown_mme_plr_denied ->
                {valid, <<"unknown-mme.example.net">>};
            error ->
                answer_outcome(TestCase)
        end,
    {ok, Hss} = opendsc_slh_peer:start(hss, self(), HssOutcome),
    Sampler = opendsc_alarm_disk_test_support:start_ct_service(),
    Fixture = setup(TestCase, Gmlc, Hss, ExtraPeers),
    try
        ok = opendsc:start(),
        {ok, HssListening} = opendsc_slh_peer:connect_to(
            Hss, {127, 0, 0, 1}, maps:get(hss, maps:get(listeners, Fixture))
        ),
        {ok, GmlcConnected} = opendsc_slh_peer:connect_to(
            Gmlc, {127, 0, 0, 1}, maps:get(gmlc, maps:get(listeners, Fixture))
        ),
        ConnectedExtra = maps:map(
            fun(Role, Peer) ->
                case {TestCase, Role} of
                    {unreachable_mme_plr_denied, slg_mme} ->
                        Peer;
                    _ ->
                        {ok, Connected} = opendsc_slg_peer:connect_to(
                            Peer, {127, 0, 0, 1}, maps:get(Role, maps:get(listeners, Fixture))
                        ),
                        Connected
                end
            end,
            ExtraPeers
        ),
        [
            {synthetic_peers,
                maps:merge(
                    #{gmlc => GmlcConnected, hss => HssListening},
                    ConnectedExtra
                )},
            {sampler, Sampler},
            {fixture, Fixture}
            | Config
        ]
    catch
        Class:Reason:Stack ->
            stop_peers(maps:merge(#{gmlc => Gmlc, hss => Hss}, ExtraPeers)),
            cleanup(Fixture),
            opendsc_alarm_disk_test_support:stop_ct_service(Sampler),
            erlang:raise(Class, Reason, Stack)
    end.

end_per_testcase(_TestCase, Config) ->
    ok = opendsc:stop(),
    ok = opendsc_slh_backend_fixture:reset(),
    stop_peers(?config(synthetic_peers, Config)),
    cleanup(?config(fixture, Config)),
    opendsc_alarm_disk_test_support:stop_ct_service(?config(sampler, Config)),
    Config.

rir_ria_relay(Config) ->
    assert_rir_ria(relay, Config).

rir_ria_proxy(Config) ->
    assert_rir_ria(proxy, Config).

rir_msisdn(Config) ->
    assert_rir_ria(relay, Config, {msisdn, <<16#91, 16#19, 16#21>>}).

rir_then_separate_plr(Config) ->
    Peers = ?config(synthetic_peers, Config),
    Gmlc = maps:get(gmlc, Peers),
    Hss = maps:get(hss, Peers),
    SlgGmlc = maps:get(slg_gmlc, Peers),
    Mme = maps:get(slg_mme, Peers),
    #diameter_packet{msg = ['RIA' | RIA]} =
        opendsc_slh_peer:call(Gmlc, 'RIR', opendsc_slh_peer:identity(Hss)),
    ?assertEqual(2001, single(maps:get('Result-Code', RIA))),
    Serving = single(maps:get('Serving-Node', RIA)),
    MMEName = single(maps:get('MME-Name', Serving)),
    ?assertEqual(opendsc_slg_peer:identity(Mme), MMEName),
    #diameter_packet{msg = ['Provide-Location-Answer' | PLA]} =
        opendsc_slg_peer:call(SlgGmlc, 'PLR', MMEName),
    ?assertEqual(2001, single(maps:get('Result-Code', PLA))),
    ?assertEqual(
        opendsc_slg_peer:marker(Mme),
        single(maps:get('Location-Estimate', PLA))
    ),
    ?assertEqual(1, opendsc_slh_peer:request_count(Hss)),
    ?assertEqual(1, opendsc_slg_peer:request_count(Mme)).

unknown_mme_plr_denied(Config) ->
    assert_plr_denied(Config).

unauthorized_mme_plr_denied(Config) ->
    assert_plr_denied(Config).

unreachable_mme_plr_denied(Config) ->
    assert_plr_denied(Config).

assert_plr_denied(Config) ->
    Peers = ?config(synthetic_peers, Config),
    Gmlc = maps:get(gmlc, Peers),
    Hss = maps:get(hss, Peers),
    SlgGmlc = maps:get(slg_gmlc, Peers),
    #diameter_packet{msg = ['RIA' | RIA]} =
        opendsc_slh_peer:call(Gmlc, 'RIR', opendsc_slh_peer:identity(Hss)),
    Serving = single(maps:get('Serving-Node', RIA)),
    MMEName = single(maps:get('MME-Name', Serving)),
    #diameter_packet{msg = [_AnswerType | Answer]} =
        opendsc_slg_peer:call(SlgGmlc, 'PLR', MMEName),
    ?assertNotEqual(2001, single(maps:get('Result-Code', Answer, 3002))),
    ?assertEqual(1, opendsc_slh_peer:request_count(Hss)),
    case maps:get(slg_mme, Peers, undefined) of
        undefined -> ok;
        Mme -> ?assertEqual(0, opendsc_slg_peer:request_count(Mme))
    end.

denied_or_unroutable_rir(Config) ->
    Gmlc = maps:get(gmlc, ?config(synthetic_peers, Config)),
    #diameter_packet{msg = [_AnswerType | Answer]} =
        opendsc_slh_peer:call(Gmlc, 'RIR', <<"absent-hss.example.net">>),
    ?assertEqual(3002, single(maps:get('Result-Code', Answer, 3002))),
    ?assertEqual(
        0, opendsc_slh_peer:request_count(maps:get(hss, ?config(synthetic_peers, Config)))
    ).

unauthorized_hss_not_reached(Config) ->
    Gmlc = maps:get(gmlc, ?config(synthetic_peers, Config)),
    Hss = maps:get(hss, ?config(synthetic_peers, Config)),
    #diameter_packet{msg = [_AnswerType | Answer]} =
        opendsc_slh_peer:call(Gmlc, 'RIR', opendsc_slh_peer:identity(Hss)),
    ?assertNotEqual(2001, single(maps:get('Result-Code', Answer, 3002))),
    ?assertEqual(0, opendsc_slh_peer:request_count(Hss)).

missing_mme_ria_rejected(Config) ->
    assert_invalid_ria(Config).

non_mme_ria_rejected(Config) ->
    assert_invalid_ria(Config).

backend_local_rir(Config) ->
    assert_backend_rir(Config).

backend_invalid_ria_rejected(Config) ->
    assert_backend_failure(Config).

backend_crash_rejected(Config) ->
    assert_backend_failure(Config).

backend_timeout_rejected(Config) ->
    assert_backend_failure(Config).

backend_missing_binding_rejected(Config) ->
    assert_backend_failure(Config).

backend_full_duplicate_store_rejected(Config) ->
    Now = erlang:monotonic_time(millisecond),
    fill_duplicate_store(1, 10000, Now),
    Gmlc = maps:get(gmlc, ?config(synthetic_peers, Config)),
    #diameter_packet{msg = [_AnswerType | Answer]} =
        opendsc_slh_peer:call(Gmlc, 'RIR', <<"opendsc.example.net">>),
    ?assertEqual(3004, single(maps:get('Result-Code', Answer, 3004))),
    ?assertEqual(
        0, opendsc_slh_peer:request_count(maps:get(hss, ?config(synthetic_peers, Config)))
    ).

assert_backend_failure(Config) ->
    Gmlc = maps:get(gmlc, ?config(synthetic_peers, Config)),
    #diameter_packet{msg = [_AnswerType | Answer]} =
        opendsc_slh_peer:call(Gmlc, 'RIR', <<"opendsc.example.net">>),
    ?assertNotEqual(2001, single(maps:get('Result-Code', Answer, 5012))),
    ?assertEqual(
        0, opendsc_slh_peer:request_count(maps:get(hss, ?config(synthetic_peers, Config)))
    ).

assert_backend_rir(Config) ->
    Gmlc = maps:get(gmlc, ?config(synthetic_peers, Config)),
    #diameter_packet{msg = ['RIA' | Answer]} =
        opendsc_slh_peer:call(Gmlc, 'RIR', <<"opendsc.example.net">>),
    ?assertEqual(2001, single(maps:get('Result-Code', Answer))),
    ?assertEqual(maps:get(session_id, Gmlc), single(maps:get('Session-Id', Answer))),
    ?assertEqual(
        <<"mme.example.net">>,
        single(maps:get('MME-Name', single(maps:get('Serving-Node', Answer))))
    ),
    ?assertEqual(
        0, opendsc_slh_peer:request_count(maps:get(hss, ?config(synthetic_peers, Config)))
    ).

assert_invalid_ria(Config) ->
    Gmlc = maps:get(gmlc, ?config(synthetic_peers, Config)),
    Hss = maps:get(hss, ?config(synthetic_peers, Config)),
    #diameter_packet{msg = [_AnswerType | Answer]} =
        opendsc_slh_peer:call(Gmlc, 'RIR', opendsc_slh_peer:identity(Hss)),
    ?assertNotEqual(2001, single(maps:get('Result-Code', Answer, 3002))),
    ?assertEqual(1, opendsc_slh_peer:request_count(Hss)).

assert_rir_ria(ExpectedRole, Config) ->
    assert_rir_ria(ExpectedRole, Config, imsi).

assert_rir_ria(ExpectedRole, Config, Subscriber) ->
    Peers = ?config(synthetic_peers, Config),
    Gmlc = maps:get(gmlc, Peers),
    Hss = maps:get(hss, Peers),
    #diameter_packet{header = Header, msg = ['RIA' | Answer]} =
        case Subscriber of
            imsi ->
                opendsc_slh_peer:call(Gmlc, 'RIR', opendsc_slh_peer:identity(Hss));
            {msisdn, _} ->
                opendsc_slh_peer:call(
                    Gmlc, 'RIR', opendsc_slh_peer:identity(Hss), Subscriber
                )
        end,
    ?assertEqual(16777291, Header#diameter_header.application_id),
    ?assertEqual(8388622, Header#diameter_header.cmd_code),
    ?assertEqual(2001, single(maps:get('Result-Code', Answer))),
    ?assertEqual(
        maps:get(session_id, Gmlc),
        single(maps:get('Session-Id', Answer))
    ),
    Serving = single(maps:get('Serving-Node', Answer)),
    ?assertEqual(<<"mme.example.net">>, single(maps:get('MME-Name', Serving))),
    ?assertEqual(<<"example.net">>, single(maps:get('MME-Realm', Serving))),
    ?assertEqual(atom_to_binary(ExpectedRole, utf8), maps:get(role, ?config(fixture, Config))),
    ?assertEqual(1, opendsc_slh_peer:request_count(Hss)).

answer_outcome(missing_mme_ria_rejected) ->
    missing_mme;
answer_outcome(non_mme_ria_rejected) ->
    non_mme;
answer_outcome(_) ->
    valid.

backend_outcome(backend_invalid_ria_rejected) ->
    missing_mme;
backend_outcome(backend_crash_rejected) ->
    crash;
backend_outcome(backend_timeout_rejected) ->
    late;
backend_outcome(_) ->
    valid.

start_extra_peers(rir_then_separate_plr) ->
    start_slg_peers(true);
start_extra_peers(unknown_mme_plr_denied) ->
    start_slg_peers(false);
start_extra_peers(unauthorized_mme_plr_denied) ->
    start_slg_peers(true);
start_extra_peers(unreachable_mme_plr_denied) ->
    start_slg_peers(true);
start_extra_peers(_) ->
    #{}.

start_slg_peers(IncludeMme) ->
    {ok, Gmlc} = opendsc_slg_peer:start(gmlc, self()),
    case IncludeMme of
        true ->
            {ok, Mme} = opendsc_slg_peer:start(mme, self()),
            #{slg_mme => Mme, slg_gmlc => Gmlc};
        false ->
            #{slg_gmlc => Gmlc}
    end.

setup(TestCase, Gmlc, Hss, ExtraPeers) ->
    _ = application:load(opendsc),
    Root = "/tmp/opendsc-slh-" ++ binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(12))),
    ok = file:make_dir(Root),
    ok = file:change_mode(Root, 8#700),
    StateDir = private_dir(Root, "state"),
    CaptureDir = private_dir(Root, "captures"),
    PseudonymKeyFile = filename:join(Root, "pseudonym.key"),
    ok = file:write_file(PseudonymKeyFile, crypto:strong_rand_bytes(32)),
    ok = file:change_mode(PseudonymKeyFile, 8#600),
    PeersFile = filename:join(Root, "diameter.json"),
    PeerMap = maps:merge(#{gmlc => Gmlc, hss => Hss}, ExtraPeers),
    PeerEntries = lists:sort(maps:to_list(PeerMap)),
    [PrimaryPort | PeerPorts] = free_ports(length(PeerEntries) + 1),
    PortMap = maps:from_list(lists:zip([Role || {Role, _} <- PeerEntries], PeerPorts)),
    Listeners = PortMap,
    Role =
        case TestCase of
            rir_ria_proxy -> <<"proxy">>;
            _ -> <<"relay">>
        end,
    Peers = [
        peer_document(peer_id(PeerRole), Peer, maps:get(PeerRole, PortMap))
     || {PeerRole, Peer} <- PeerEntries
    ],
    Partners = [partner_document(peer_id(PeerRole), TestCase) || {PeerRole, _} <- PeerEntries],
    SlhRoute = #{
        <<"realm">> => <<"example.net">>,
        <<"application_id">> => 16777291,
        <<"peer_id">> => <<"hss">>
    },
    Routes =
        case maps:is_key(slg_mme, ExtraPeers) of
            true ->
                [
                    SlhRoute,
                    #{
                        <<"realm">> => <<"example.net">>,
                        <<"application_id">> => 16777255,
                        <<"peer_id">> => <<"mme">>
                    }
                ];
            false ->
                [SlhRoute]
        end,
    Document = #{
        <<"schema_version">> => 1,
        <<"peers">> => Peers,
        <<"partners">> => Partners,
        <<"routes">> => Routes,
        <<"management_users">> => [],
        <<"backends">> => backend_documents(TestCase)
    },
    TcpListeners = [
        #{
            id => peer_id(PeerRole),
            port => maps:get(PeerRole, PortMap),
            addresses => [<<"127.0.0.1">>]
        }
     || {PeerRole, _} <- PeerEntries
    ],
    Catalogue = maps:from_list([
        {
            peer_id(PeerRole),
            #{
                id => peer_id(PeerRole),
                port => maps:get(PeerRole, PortMap),
                transport => tcp,
                addresses => [{127, 0, 0, 1}]
            }
        }
     || {PeerRole, _} <- PeerEntries
    ]),
    ?assertMatch(
        {ok, _, _},
        opendsc_config_schema:decode_operational(Document, #{
            listener_catalogue => Catalogue,
            legacy_inbound_listener_map => #{},
            primary_identity => <<"opendsc.example.net">>,
            source => seed
        })
    ),
    ok = file:write_file(PeersFile, json:encode(Document)),
    ok = file:change_mode(PeersFile, 8#600),
    EnvKeys = [
        origin_host,
        origin_realm,
        listen_address,
        listen_port,
        diameter_file,
        config_state_dir,
        capture_directory,
        capture_storage_quota_bytes,
        alarm_history_path,
        tcp_listeners,
        vendor_id,
        tc_ms,
        capx_timeout_ms,
        tw_ms,
        application_modules,
        pseudonym_active_key_id,
        pseudonym_key_file,
        pseudonym_key_files
    ],
    PreviousEnv = maps:from_list([{Key, application:get_env(opendsc, Key)} || Key <- EnvKeys]),
    opendsc_config_test_support:install_environment([
        {origin_host, <<"opendsc.example.net">>},
        {origin_realm, <<"example.net">>},
        {listen_address, <<"127.0.0.1">>},
        {listen_port, PrimaryPort},
        {diameter_file, PeersFile},
        {config_state_dir, StateDir},
        {capture_directory, CaptureDir},
        {capture_storage_quota_bytes, 1048576},
        {tcp_listeners, TcpListeners},
        {vendor_id, 10415},
        {tc_ms, 1000},
        {capx_timeout_ms, 1000},
        {tw_ms, 6000},
        {application_modules, application_modules(ExtraPeers)},
        {pseudonym_active_key_id, <<"slh-test">>},
        {pseudonym_key_file, list_to_binary(PseudonymKeyFile)},
        {pseudonym_key_files, #{}}
    ]),
    #{
        root => Root,
        role => Role,
        listeners => Listeners,
        previous_env => PreviousEnv,
        env_keys => EnvKeys
    }.

peer_document(Id, Peer, LocalPort) ->
    #{
        <<"id">> => Id,
        <<"diameter_host">> => opendsc_slh_peer:identity(Peer),
        <<"diameter_realm">> => <<"example.net">>,
        <<"direction">> => <<"inbound">>,
        <<"address">> => <<"127.0.0.1">>,
        <<"local_address">> => <<"127.0.0.1">>,
        <<"local_port">> => LocalPort
    }.

partner_document(Id, TestCase) ->
    ApplicationId =
        case Id of
            <<"mme">> -> 16777255;
            <<"gmlc-slg">> -> 16777255;
            _ -> 16777291
        end,
    Applications =
        case {Id, TestCase} of
            {<<"hss">>, unauthorized_hss_not_reached} -> [16777255];
            {<<"mme">>, unauthorized_mme_plr_denied} -> [16777291];
            _ -> [ApplicationId]
        end,
    #{
        <<"id">> => <<Id/binary, "-partner">>,
        <<"peer_ids">> => [Id],
        <<"screening_mode">> => <<"enforce">>,
        <<"inbound_origin_realms">> => [<<"example.net">>],
        <<"outbound_destination_realms">> => [<<"example.net">>],
        <<"applications">> => Applications,
        <<"commands">> =>
            case ApplicationId of
                16777291 -> [8388622];
                16777255 -> [8388620, 8388621]
            end,
        <<"on_reject">> => #{
            <<"action">> => <<"answer">>,
            <<"result_code">> => 5003
        },
        <<"remove_avps">> => []
    }.

private_dir(Root, Name) ->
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
    ok = file:del_dir_r(Root).

stop_peers(Peers) ->
    maps:foreach(
        fun
            (slg_mme, Peer) -> ok = opendsc_slg_peer:stop(Peer);
            (slg_gmlc, Peer) -> ok = opendsc_slg_peer:stop(Peer);
            (_, Peer) -> ok = opendsc_slh_peer:stop(Peer)
        end,
        Peers
    ).

application_modules(ExtraPeers) ->
    Slh = #{16777291 => #{alias => slh, dictionary => opendsc_slh_r19}},
    case maps:is_key(slg_gmlc, ExtraPeers) of
        true -> Slh#{16777255 => #{alias => slg, dictionary => opendsc_slg_r19}};
        false -> Slh
    end.

peer_id(gmlc) -> <<"gmlc">>;
peer_id(hss) -> <<"hss">>;
peer_id(slg_mme) -> <<"mme">>;
peer_id(slg_gmlc) -> <<"gmlc-slg">>.

backend_documents(backend_local_rir) ->
    [backend_document(backend_local_rir)];
backend_documents(backend_invalid_ria_rejected) ->
    [backend_document(backend_invalid_ria_rejected)];
backend_documents(backend_crash_rejected) ->
    [backend_document(backend_crash_rejected)];
backend_documents(backend_timeout_rejected) ->
    [backend_document(backend_timeout_rejected)];
backend_documents(backend_full_duplicate_store_rejected) ->
    [backend_document(backend_full_duplicate_store_rejected)];
backend_documents(_) ->
    [].

backend_document(TestCase) ->
    #{
        <<"id">> => <<"slh-test-backend">>,
        <<"module">> => <<"opendsc_slh_backend_fixture">>,
        <<"local_identity">> => <<"opendsc.example.net">>,
        <<"applications">> => [16777291],
        <<"answer_timeout_ms">> =>
            case TestCase of
                backend_timeout_rejected -> 100;
                _ -> 1000
            end,
        <<"duplicate_handling">> => true,
        <<"duplicate_window_ms">> => 2000,
        <<"alarm_raise_count">> => 5,
        <<"alarm_clear_count">> => 2,
        <<"alarm_window_ms">> => 60000
    }.

fill_duplicate_store(Index, Last, Now) when Index =< Last ->
    {claimed, _Token} = opendsc_backend_store:claim(
        <<"duplicate-fill.example.net">>, Index, self(), Now, 100000
    ),
    fill_duplicate_store(Index + 1, Last, Now);
fill_duplicate_store(_Index, _Last, _Now) ->
    ok.

free_ports(Count) ->
    SocketsAndPorts = [
        begin
            {ok, Socket} = gen_tcp:listen(0, [{ip, {127, 0, 0, 1}}, {active, false}]),
            {ok, {{127, 0, 0, 1}, Port}} = inet:sockname(Socket),
            {Socket, Port}
        end
     || _ <- lists:seq(1, Count)
    ],
    lists:foreach(fun({Socket, _}) -> ok = gen_tcp:close(Socket) end, SocketsAndPorts),
    [Port || {_, Port} <- SocketsAndPorts].

single([Value]) ->
    Value;
single(Value) ->
    Value.

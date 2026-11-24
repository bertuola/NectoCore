-module(opendsc_slg_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").

-export([
    all/0,
    init_per_suite/1,
    end_per_suite/1,
    init_per_testcase/2,
    end_per_testcase/2,
    plr_pla_relay/1,
    plr_pla_proxy/1,
    lrr_lra_relay/1,
    lrr_lra_proxy/1,
    denied_plr_not_forwarded/1,
    malformed_plr_not_forwarded/1,
    missing_destination_host_not_forwarded/1,
    unreachable_named_mme_has_no_fallback/1,
    missing_lrr_destination_not_forwarded/1,
    unauthorized_gmlc_not_forwarded/1,
    unavailable_named_gmlc_has_no_fallback/1,
    lrr_uses_only_the_named_gmlc/1
]).

all() ->
    [
        plr_pla_relay,
        plr_pla_proxy,
        lrr_lra_relay,
        lrr_lra_proxy,
        denied_plr_not_forwarded,
        malformed_plr_not_forwarded,
        missing_destination_host_not_forwarded,
        unreachable_named_mme_has_no_fallback,
        missing_lrr_destination_not_forwarded,
        unauthorized_gmlc_not_forwarded,
        unavailable_named_gmlc_has_no_fallback,
        lrr_uses_only_the_named_gmlc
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
            unreachable_named_mme_has_no_fallback ->
                {ok, Alternate} = opendsc_slg_peer:start(mme, self()),
                #{alternate => Alternate};
            unavailable_named_gmlc_has_no_fallback ->
                {ok, Alternate} = opendsc_slg_peer:start(gmlc, self()),
                #{alternate_gmlc => Alternate};
            lrr_uses_only_the_named_gmlc ->
                {ok, Alternate} = opendsc_slg_peer:start(gmlc, self()),
                #{alternate_gmlc => Alternate};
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
                    {unreachable_named_mme_has_no_fallback, mme} ->
                        Peer;
                    {unavailable_named_gmlc_has_no_fallback, gmlc} ->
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

plr_pla_relay(Config) ->
    assert_plr_pla(Config).

plr_pla_proxy(Config) ->
    assert_plr_pla(Config).

lrr_lra_relay(Config) ->
    assert_lrr_lra(Config).

lrr_lra_proxy(Config) ->
    assert_lrr_lra(Config).

assert_lrr_lra(Config) ->
    Peers = ?config(synthetic_peers, Config),
    Mme = maps:get(mme, Peers),
    Gmlc = maps:get(gmlc, Peers),
    #diameter_packet{
        header = #diameter_header{
            application_id = 16777255,
            cmd_code = 8388621,
            is_request = false
        },
        msg = ['Location-Report-Answer' | Answer]
    } = opendsc_slg_peer:call(Mme, 'LRR', opendsc_slg_peer:identity(Gmlc)),
    ?assertEqual(2001, single(maps:get('Result-Code', Answer))),
    ?assertEqual(
        opendsc_slg_peer:session_id(Mme),
        single(maps:get('Session-Id', Answer))
    ),
    ?assertEqual(1, opendsc_slg_peer:request_count(Gmlc)),
    receive
        {slg_peer_request, gmlc, #diameter_packet{avps = Avps}} ->
            ?assertEqual(
                [opendsc_slg_peer:identity(Gmlc)],
                avp_values(293, undefined, Avps)
            ),
            ?assertEqual(
                [opendsc_slg_peer:identity(Mme)],
                avp_values(264, undefined, Avps)
            ),
            ?assertEqual(
                [opendsc_slg_peer:session_id(Mme)],
                avp_values(263, undefined, Avps)
            ),
            ?assertEqual(
                [opendsc_slg_peer:marker(Mme)],
                avp_values(1242, 10415, Avps)
            )
    after 1000 ->
        ?assert(false)
    end.

assert_plr_pla(Config) ->
    Peers = ?config(synthetic_peers, Config),
    Gmlc = maps:get(gmlc, Peers),
    Mme = maps:get(mme, Peers),
    #diameter_packet{
        header = #diameter_header{
            application_id = 16777255,
            cmd_code = 8388620,
            is_request = false
        },
        msg = ['Provide-Location-Answer' | Answer]
    } = opendsc_slg_peer:call(Gmlc, 'PLR', opendsc_slg_peer:identity(Mme)),
    ?assertEqual(2001, single(maps:get('Result-Code', Answer))),
    ?assertEqual(
        opendsc_slg_peer:session_id(Gmlc),
        single(maps:get('Session-Id', Answer))
    ),
    ?assertEqual(
        opendsc_slg_peer:marker(Mme),
        single(maps:get('Location-Estimate', Answer))
    ),
    ?assertEqual(1, opendsc_slg_peer:request_count(Mme)),
    receive
        {slg_peer_request, mme, #diameter_packet{avps = Avps}} ->
            ?assertEqual(
                [opendsc_slg_peer:identity(Mme)],
                [
                    Avp#diameter_avp.data
                 || #diameter_avp{code = 293, vendor_id = undefined} = Avp <- Avps
                ]
            ),
            ?assertEqual(
                [opendsc_slg_peer:identity(Gmlc)],
                avp_values(264, undefined, Avps)
            ),
            ?assertEqual(
                [opendsc_slg_peer:session_id(Gmlc)],
                avp_values(263, undefined, Avps)
            ),
            ?assertEqual([<<"001010123456789">>], avp_values(1, undefined, Avps)),
            ?assertEqual(
                [opendsc_slg_peer:marker(Gmlc)],
                avp_values(2511, 10415, Avps)
            )
    after 1000 ->
        ?assert(false)
    end.

denied_plr_not_forwarded(Config) ->
    Gmlc = maps:get(gmlc, ?config(synthetic_peers, Config)),
    Mme = maps:get(mme, ?config(synthetic_peers, Config)),
    #diameter_packet{msg = [_Answer | Answer]} =
        opendsc_slg_peer:call(Gmlc, 'PLR', opendsc_slg_peer:identity(Mme)),
    ?assertNotEqual(2001, single(maps:get('Result-Code', Answer, 3002))),
    ?assertEqual(0, opendsc_slg_peer:request_count(Mme)).

malformed_plr_not_forwarded(Config) ->
    Gmlc = maps:get(gmlc, ?config(synthetic_peers, Config)),
    Mme = maps:get(mme, ?config(synthetic_peers, Config)),
    Response = opendsc_slg_peer:call(
        Gmlc,
        'PLR',
        opendsc_slg_peer:identity(Mme),
        #{'LCS-Client-Type' => undefined}
    ),
    assert_request_rejected(Response),
    ?assertEqual(0, opendsc_slg_peer:request_count(Mme)).

missing_destination_host_not_forwarded(Config) ->
    Gmlc = maps:get(gmlc, ?config(synthetic_peers, Config)),
    Mme = maps:get(mme, ?config(synthetic_peers, Config)),
    Response = opendsc_slg_peer:call(
        Gmlc,
        'PLR',
        opendsc_slg_peer:identity(Mme),
        #{'Destination-Host' => undefined}
    ),
    assert_request_rejected(Response),
    ?assertEqual(0, opendsc_slg_peer:request_count(Mme)).

unreachable_named_mme_has_no_fallback(Config) ->
    Peers = ?config(synthetic_peers, Config),
    Gmlc = maps:get(gmlc, Peers),
    Mme = maps:get(mme, Peers),
    Alternate = maps:get(alternate, Peers),
    #diameter_packet{msg = [_Answer | Answer]} =
        opendsc_slg_peer:call(Gmlc, 'PLR', opendsc_slg_peer:identity(Mme)),
    ?assertNotEqual(2001, single(maps:get('Result-Code', Answer, 3002))),
    ?assertEqual(0, opendsc_slg_peer:request_count(Mme)),
    ?assertEqual(0, opendsc_slg_peer:request_count(Alternate)).

missing_lrr_destination_not_forwarded(Config) ->
    Peers = ?config(synthetic_peers, Config),
    Mme = maps:get(mme, Peers),
    Gmlc = maps:get(gmlc, Peers),
    Response = opendsc_slg_peer:call(
        Mme,
        'LRR',
        opendsc_slg_peer:identity(Gmlc),
        #{'Destination-Host' => undefined}
    ),
    assert_request_rejected(Response),
    ?assertEqual(0, opendsc_slg_peer:request_count(Gmlc)).

unauthorized_gmlc_not_forwarded(Config) ->
    Peers = ?config(synthetic_peers, Config),
    Mme = maps:get(mme, Peers),
    Gmlc = maps:get(gmlc, Peers),
    #diameter_packet{msg = [_Answer | Answer]} =
        opendsc_slg_peer:call(Mme, 'LRR', opendsc_slg_peer:identity(Gmlc)),
    ?assertNotEqual(2001, single(maps:get('Result-Code', Answer, 3002))),
    ?assertEqual(0, opendsc_slg_peer:request_count(Gmlc)).

unavailable_named_gmlc_has_no_fallback(Config) ->
    Peers = ?config(synthetic_peers, Config),
    Mme = maps:get(mme, Peers),
    Gmlc = maps:get(gmlc, Peers),
    Alternate = maps:get(alternate_gmlc, Peers),
    #diameter_packet{msg = [_Answer | Answer]} =
        opendsc_slg_peer:call(Mme, 'LRR', opendsc_slg_peer:identity(Gmlc)),
    ?assertNotEqual(2001, single(maps:get('Result-Code', Answer, 3002))),
    ?assertEqual(0, opendsc_slg_peer:request_count(Gmlc)),
    ?assertEqual(0, opendsc_slg_peer:request_count(Alternate)).

lrr_uses_only_the_named_gmlc(Config) ->
    Peers = ?config(synthetic_peers, Config),
    Mme = maps:get(mme, Peers),
    Gmlc = maps:get(gmlc, Peers),
    Alternate = maps:get(alternate_gmlc, Peers),
    #diameter_packet{msg = ['Location-Report-Answer' | Answer]} =
        opendsc_slg_peer:call(Mme, 'LRR', opendsc_slg_peer:identity(Gmlc)),
    ?assertEqual(2001, single(maps:get('Result-Code', Answer))),
    ?assertEqual(1, opendsc_slg_peer:request_count(Gmlc)),
    ?assertEqual(0, opendsc_slg_peer:request_count(Alternate)).

assert_request_rejected(#diameter_packet{msg = [_Answer | Answer]}) ->
    ?assertNotEqual(2001, single(maps:get('Result-Code', Answer, 3002)));
assert_request_rejected({error, encode}) ->
    ok;
assert_request_rejected({error, Reason}) ->
    ct:fail({request_was_not_sent, Reason}).

avp_values(Code, Vendor, Avps) ->
    [
        Avp#diameter_avp.data
     || #diameter_avp{code = AvpCode, vendor_id = AvpVendor} = Avp <- Avps,
        AvpCode =:= Code,
        AvpVendor =:= Vendor
    ].

setup(TestCase, Peers, Sampler) ->
    _ = application:load(opendsc),
    Root = "/tmp/opendsc-slg-" ++ binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(12))),
    ok = file:make_dir(Root),
    ok = file:change_mode(Root, 8#700),
    CaptureDir = private_dir(Root, "captures"),
    PeersFile = filename:join(Root, "peers.json"),
    PeerEntries = lists:sort(maps:to_list(Peers)),
    Ports = free_ports(length(PeerEntries) + 1),
    [PrimaryPort | PeerPorts] = Ports,
    PortMap = maps:from_list(lists:zip([Role || {Role, _} <- PeerEntries], PeerPorts)),
    PeerDocuments = [
        peer_document(peer_id(Role), Peer, maps:get(Role, PortMap))
     || {Role, Peer} <- PeerEntries
    ],
    Routes = [
        #{
            <<"realm">> => <<"example.net">>,
            <<"application_id">> => 16777255,
            <<"peers">> => route_peers(TestCase)
        }
    ],
    Partners = [
        partner_document(peer_id(Role), TestCase)
     || {Role, _} <- PeerEntries
    ],
    Roles =
        case TestCase of
            plr_pla_proxy ->
                [
                    #{
                        <<"realm">> => <<"example.net">>,
                        <<"application_id">> => 16777255,
                        <<"role">> => <<"proxy">>
                    }
                ];
            lrr_lra_proxy ->
                [
                    #{
                        <<"realm">> => <<"example.net">>,
                        <<"application_id">> => 16777255,
                        <<"role">> => <<"proxy">>
                    }
                ];
            _ ->
                []
        end,
    Document = #{
        <<"schema_version">> => 1,
        <<"peers">> => PeerDocuments,
        <<"routes">> => Routes,
        <<"partners">> => Partners,
        <<"roles">> => Roles,
        <<"management_users">> => [],
        <<"backends">> => []
    },
    TcpListeners = [
        #{
            id => peer_id(Role),
            port => maps:get(Role, PortMap),
            addresses => [<<"127.0.0.1">>]
        }
     || {Role, _} <- PeerEntries
    ],
    Catalogue = maps:from_list([
        {
            peer_id(Role),
            #{
                id => peer_id(Role),
                port => maps:get(Role, PortMap),
                transport => tcp,
                addresses => [{127, 0, 0, 1}]
            }
        }
     || {Role, _} <- PeerEntries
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

route_peers(unreachable_named_mme_has_no_fallback) ->
    [
        #{<<"peer_id">> => <<"mme">>, <<"priority">> => 2},
        #{<<"peer_id">> => <<"alternate">>, <<"priority">> => 1}
    ];
route_peers(unavailable_named_gmlc_has_no_fallback) ->
    [
        #{<<"peer_id">> => <<"gmlc">>, <<"priority">> => 2},
        #{<<"peer_id">> => <<"alternate_gmlc">>, <<"priority">> => 1}
    ];
route_peers(lrr_uses_only_the_named_gmlc) ->
    [
        #{<<"peer_id">> => <<"alternate_gmlc">>, <<"priority">> => 1},
        #{<<"peer_id">> => <<"gmlc">>}
    ];
route_peers(missing_lrr_destination_not_forwarded) ->
    [#{<<"peer_id">> => <<"gmlc">>}];
route_peers(unauthorized_gmlc_not_forwarded) ->
    [#{<<"peer_id">> => <<"gmlc">>}];
route_peers(lrr_lra_relay) ->
    [#{<<"peer_id">> => <<"gmlc">>}];
route_peers(lrr_lra_proxy) ->
    [#{<<"peer_id">> => <<"gmlc">>}];
route_peers(_) ->
    [#{<<"peer_id">> => <<"mme">>}].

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

partner_document(Id, TestCase) ->
    Applications =
        case {Id, TestCase} of
            {<<"gmlc">>, denied_plr_not_forwarded} -> [];
            {<<"gmlc">>, unauthorized_gmlc_not_forwarded} -> [];
            _ -> [16777255]
        end,
    #{
        <<"id">> => <<Id/binary, "-partner">>,
        <<"peer_ids">> => [Id],
        <<"inbound_origin_realms">> => [<<"example.net">>],
        <<"outbound_destination_realms">> => [<<"example.net">>],
        <<"applications">> => Applications,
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
peer_id(alternate) -> <<"alternate">>;
peer_id(alternate_gmlc) -> <<"alternate_gmlc">>.

single([Value]) -> Value;
single(Value) -> Value.

free_ports(Count) ->
    [free_port() || _ <- lists:seq(1, Count)].

free_port() ->
    {ok, Socket} = gen_tcp:listen(0, [{ip, {127, 0, 0, 1}}, {active, false}]),
    {ok, {{127, 0, 0, 1}, Port}} = inet:sockname(Socket),
    ok = gen_tcp:close(Socket),
    Port.

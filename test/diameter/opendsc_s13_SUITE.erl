-module(opendsc_s13_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").

-export([all/0, init_per_suite/1, end_per_suite/1, init_per_testcase/2, end_per_testcase/2]).
-export([
    mme_relay/1,
    sgsn_relay/1,
    mme_proxy/1,
    sgsn_proxy/1,
    denied_request_not_forwarded/1,
    malformed_request_not_forwarded/1,
    malformed_answer_rejected/1,
    late_malformed_answer_is_ignored/1,
    uncorrelated_malformed_answer_is_ignored/1
]).

all() ->
    [
        mme_relay,
        sgsn_relay,
        mme_proxy,
        sgsn_proxy,
        denied_request_not_forwarded,
        malformed_request_not_forwarded,
        malformed_answer_rejected,
        late_malformed_answer_is_ignored,
        uncorrelated_malformed_answer_is_ignored
    ].

init_per_suite(Config) ->
    {ok, Started} = application:ensure_all_started(diameter),
    [{diameter_started, Started} | Config].

end_per_suite(Config) ->
    lists:foreach(fun application:stop/1, lists:reverse(?config(diameter_started, Config))),
    Config.

init_per_testcase(TestCase, Config) ->
    DiskContext =
        case os:type() of
            {unix, linux} -> opendsc_alarm_disk_test_support:start_ct_service();
            _ -> undefined
        end,
    {ok, Mme} = opendsc_s13_peer:start(mme, self()),
    {ok, Sgsn} = opendsc_s13_peer:start(sgsn, self()),
    {ok, Eir} = opendsc_s13_peer:start(eir, self()),
    Peers0 = #{mme => Mme, sgsn => Sgsn, eir => Eir},
    Peers =
        case TestCase of
            realm_specific_routes_reach_only_configured_eir ->
                {ok, EirTwo} = opendsc_s13_peer:start(eir, self()),
                Peers0#{eir_two => EirTwo};
            _ ->
                Peers0
        end,
    Fixture = setup(TestCase, Peers, DiskContext),
    try
        ok = opendsc:start(),
        ok = opendsc_audit_test_support:start_owner(),
        Connected = maps:map(
            fun
                (mme, Peer) when TestCase =:= uncorrelated_malformed_answer_is_ignored ->
                    Peer;
                (Role, _Peer) ->
                    connect(Peers, Role, Fixture)
            end,
            Peers
        ),
        [{synthetic_peers, Connected}, {fixture, Fixture} | Config]
    catch
        Class:Reason:Stack ->
            stop_peers(Peers),
            _ = opendsc:stop(),
            cleanup(Fixture),
            stop_disk_context(DiskContext),
            erlang:raise(Class, Reason, Stack)
    end.

end_per_testcase(_TestCase, Config) ->
    ok = opendsc_diameter_cb:test_attempt(undefined),
    stop_peers(?config(synthetic_peers, Config)),
    ok = opendsc:stop(),
    cleanup(?config(fixture, Config)),
    stop_disk_context(maps:get(disk_context, ?config(fixture, Config))),
    Config.

mme_relay(Config) ->
    assert_exchange(mme, relay, Config).

sgsn_relay(Config) ->
    assert_exchange(sgsn, relay, Config).

mme_proxy(Config) ->
    assert_exchange(mme, proxy, Config).

sgsn_proxy(Config) ->
    assert_exchange(sgsn, proxy, Config).

denied_request_not_forwarded(Config) ->
    OriginPeer = maps:get(mme, ?config(synthetic_peers, Config)),
    Eir = maps:get(eir, ?config(synthetic_peers, Config)),
    #diameter_packet{msg = ['ECA' | Answer]} = opendsc_s13_peer:call(OriginPeer),
    ?assertEqual(5003, single(maps:get('Result-Code', Answer))),
    ?assertEqual(0, opendsc_s13_peer:request_count(Eir)).

malformed_request_not_forwarded(Config) ->
    OriginPeer = maps:get(mme, ?config(synthetic_peers, Config)),
    Eir = maps:get(eir, ?config(synthetic_peers, Config)),
    ['ECR' | Fields] = opendsc_s13_peer:request_message(OriginPeer),
    Request = [
        'ECR'
        | Fields#{
            'Terminal-Information' => #{'IMEI' => <<>>}
        }
    ],
    #diameter_packet{msg = ['ECA' | Answer]} = opendsc_s13_peer:call(OriginPeer, Request),
    ?assertEqual(5004, single(maps:get('Result-Code', Answer))),
    ?assertEqual(0, opendsc_s13_peer:request_count(Eir)).

malformed_answer_rejected(Config) ->
    OriginPeer = maps:get(mme, ?config(synthetic_peers, Config)),
    Eir = maps:get(eir, ?config(synthetic_peers, Config)),
    ok = opendsc_s13_peer:omit_equipment_status(Eir),
    #diameter_packet{msg = ['ECA' | Answer]} = opendsc_s13_peer:call(OriginPeer),
    ?assertEqual(5012, single(maps:get('Result-Code', Answer))),
    ?assertEqual(false, maps:is_key('Equipment-Status', Answer)),
    ?assertEqual(1, opendsc_s13_peer:request_count(Eir)).

late_malformed_answer_is_ignored(Config) ->
    OriginPeer = maps:get(mme, ?config(synthetic_peers, Config)),
    Eir = maps:get(eir, ?config(synthetic_peers, Config)),
    Parent = self(),
    ok = opendsc_s13_peer:omit_equipment_status(Eir),
    ok = opendsc_s13_peer:delay_response(Eir, 250),
    ok = opendsc_diameter_cb:test_attempt(fun(Tried, _Context) ->
        Parent ! {late_s13_answer_attempt, Tried}
    end),
    #diameter_packet{msg = [_ | Answer]} = opendsc_s13_peer:call(OriginPeer),
    ?assertEqual(3002, single(maps:get('Result-Code', Answer))),
    receive
        {late_s13_answer_attempt, []} -> ok
    after 1000 ->
        ct:fail(missing_initial_attempt)
    end,
    timer:sleep(350),
    receive
        {late_s13_answer_attempt, Retried} -> ct:fail({unexpected_retry, Retried})
    after 50 ->
        ok
    end,
    ?assertEqual(1, opendsc_s13_peer:request_count(Eir)).

uncorrelated_malformed_answer_is_ignored(Config) ->
    Peer = maps:get(mme, ?config(synthetic_peers, Config)),
    Port = maps:get(mme, maps:get(listeners, ?config(fixture, Config))),
    {ok, Socket} = gen_tcp:connect(
        {127, 0, 0, 1},
        Port,
        [binary, {active, false}],
        2000
    ),
    try
        Identity = maps:get(identity, Peer),
        Cer = opendsc_test_peer:packet([
            'CER',
            {'Origin-Host', Identity},
            {'Origin-Realm', <<"example.net">>},
            {'Host-IP-Address', [{127, 0, 0, 1}]},
            {'Vendor-Id', 10415},
            {'Product-Name', <<"OpenDSC synthetic unsolicited-answer peer">>},
            {'Auth-Application-Id', [16777252]}
        ]),
        ok = gen_tcp:send(Socket, Cer),
        {ok, #diameter_packet{header = #diameter_header{cmd_code = 257, is_error = false}}} =
            opendsc_test_peer:recv(Socket, 2000),
        Header = #diameter_header{
            version = 1,
            cmd_code = 324,
            application_id = 16777252,
            hop_by_hop_id = 987654321,
            end_to_end_id = 123456789,
            is_request = false,
            is_error = false,
            is_proxiable = true
        },
        Answer = #{
            'Session-Id' => <<"eir.example.net;s13-unsolicited">>,
            'Auth-Session-State' => 1,
            'Origin-Host' => <<"eir.example.net">>,
            'Origin-Realm' => <<"example.net">>,
            'Result-Code' => 2001
        },
        #diameter_packet{bin = Wire} = diameter_codec:encode(
            opendsc_s13_r19,
            #diameter_packet{header = Header, msg = ['ECA' | Answer]}
        ),
        ok = gen_tcp:send(Socket, Wire),
        ?assertEqual({error, timeout}, gen_tcp:recv(Socket, 0, 250))
    after
        ok = gen_tcp:close(Socket)
    end.

assert_exchange(Origin, ExpectedRole, Config) ->
    Peers = ?config(synthetic_peers, Config),
    OriginPeer = maps:get(Origin, Peers),
    Eir = maps:get(eir, Peers),
    OtherOrigin = maps:get(other_origin(Origin), Peers),
    Parent = self(),
    ok = opendsc_diameter_cb:test_attempt(fun(_Tried, Context) ->
        Parent ! {s13_selected_role, maps:get(role, Context, undefined)}
    end),
    #diameter_packet{header = AnswerHeader, msg = ['ECA' | Answer]} =
        opendsc_s13_peer:call(OriginPeer),
    assert_answer(AnswerHeader, Answer, OriginPeer),
    assert_eir_request(OriginPeer),
    ?assertEqual(ExpectedRole, selected_role()),
    ?assertEqual(1, opendsc_s13_peer:request_count(Eir)),
    ?assertEqual(0, opendsc_s13_peer:request_count(OtherOrigin)),
    #diameter_packet{header = OtherAnswerHeader, msg = ['ECA' | OtherAnswer]} =
        opendsc_s13_peer:call(OtherOrigin),
    assert_answer(OtherAnswerHeader, OtherAnswer, OtherOrigin),
    assert_eir_request(OtherOrigin),
    ?assertEqual(ExpectedRole, selected_role()),
    ?assertEqual(2, opendsc_s13_peer:request_count(Eir)).

assert_answer(Header, Answer, OriginPeer) ->
    ?assertEqual(324, Header#diameter_header.cmd_code),
    ?assertEqual(16777252, Header#diameter_header.application_id),
    ?assertEqual(false, Header#diameter_header.is_request),
    ?assertEqual(2001, single(maps:get('Result-Code', Answer))),
    ?assertEqual(0, single(maps:get('Equipment-Status', Answer))),
    ?assertEqual(1, single(maps:get('Auth-Session-State', Answer))),
    ?assertEqual(
        opendsc_s13_peer:session_id(OriginPeer),
        single(maps:get('Session-Id', Answer))
    ).

assert_eir_request(OriginPeer) ->
    receive
        {s13_peer_request, eir, #diameter_packet{header = Header, avps = Avps}} ->
            ?assertEqual(324, Header#diameter_header.cmd_code),
            ?assertEqual(16777252, Header#diameter_header.application_id),
            ?assertEqual(true, Header#diameter_header.is_request),
            ?assertEqual(true, Header#diameter_header.is_proxiable),
            ?assertEqual(
                [opendsc_s13_peer:session_id(OriginPeer)],
                find_avp_values(263, undefined, Avps)
            ),
            ?assertEqual([<<1:32>>], find_avp_values(277, undefined, Avps)),
            ?assertEqual(
                [opendsc_s13_peer:terminal_imei(OriginPeer)],
                find_avp_values(1402, 10415, Avps)
            )
    after 2000 ->
        ct:fail(eir_did_not_receive_ecr)
    end.

selected_role() ->
    receive
        {s13_selected_role, Role} -> Role
    after 1000 ->
        ct:fail(role_not_selected)
    end.

setup(TestCase, Peers, DiskContext) ->
    _ = application:load(opendsc),
    Root =
        "/tmp/opendsc-s13-" ++
            binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(12))),
    ok = file:make_dir(Root),
    ok = file:change_mode(Root, 8#700),
    StateDir = make_private_dir(Root, "state"),
    CaptureDir = make_private_dir(Root, "captures"),
    PeersFile = filename:join(Root, "diameter.json"),
    Roles = maps:keys(Peers),
    ListenerPorts = maps:from_list([{Role, free_port()} || Role <- Roles]),
    RoleMode =
        case TestCase of
            mme_proxy -> <<"proxy">>;
            sgsn_proxy -> <<"proxy">>;
            _ -> <<"relay">>
        end,
    HostIds = maps:map(fun(_Role, Peer) -> maps:get(identity, Peer) end, Peers),
    PeerDocs = [
        peer_document(Role, maps:get(Role, Peers), maps:get(Role, ListenerPorts))
     || Role <- Roles
    ],
    Partners = [partner_document(Role, TestCase) || Role <- Roles],
    BaseRoutes = [
        #{
            <<"realm">> => <<"eir.example.net">>,
            <<"peer_id">> => <<"eir">>
        }
    ],
    Routes =
        case TestCase of
            realm_specific_routes_reach_only_configured_eir ->
                BaseRoutes ++
                    [
                        #{
                            <<"realm">> => <<"alternate-eir.example.net">>,
                            <<"application_id">> => 16777252,
                            <<"peer_id">> => <<"eir_two">>
                        }
                    ];
            late_malformed_answer_is_ignored ->
                [
                    #{
                        <<"realm">> => <<"eir.example.net">>,
                        <<"peer_id">> => <<"eir">>,
                        <<"timeout_ms">> => 100
                    }
                ];
            _ ->
                BaseRoutes
        end,
    BaseRoles = [
        #{
            <<"realm">> => <<"eir.example.net">>,
            <<"application_id">> => 16777252,
            <<"role">> => RoleMode
        }
    ],
    ConfiguredRoles =
        case TestCase of
            realm_specific_routes_reach_only_configured_eir ->
                BaseRoles ++
                    [
                        #{
                            <<"realm">> => <<"alternate-eir.example.net">>,
                            <<"application_id">> => 16777252,
                            <<"role">> => RoleMode
                        }
                    ];
            _ ->
                BaseRoles
        end,
    Document = #{
        <<"schema_version">> => 1,
        <<"peers">> => PeerDocs,
        <<"partners">> => Partners,
        <<"routes">> => Routes,
        <<"roles">> => ConfiguredRoles,
        <<"backends">> => []
    },
    ok = file:write_file(
        PeersFile, json:encode(opendsc_audit_test_support:seed_administrator(Document))
    ),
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
        tcp_listeners,
        vendor_id,
        tc_ms,
        capx_timeout_ms,
        dpa_timeout_ms,
        tw_ms,
        application_modules
    ],
    PreviousEnv = maps:from_list([{Key, application:get_env(opendsc, Key)} || Key <- EnvKeys]),
    opendsc_config_test_support:install_environment([
            {origin_host, <<"opendsc.example.net">>},
            {origin_realm, <<"example.net">>},
            {listen_address, <<"127.0.0.1">>},
            {listen_port, free_port()},
            {diameter_file, PeersFile},
            {config_state_dir, StateDir},
            {capture_directory, CaptureDir},
            {capture_storage_quota_bytes, 1048576},
            {tcp_listeners, [
                #{
                    id => atom_to_binary(Role),
                    addresses => [<<"127.0.0.1">>],
                    port => maps:get(Role, ListenerPorts)
                }
             || Role <- Roles
            ]},
            {vendor_id, 10415},
            {tc_ms, 1000},
            {capx_timeout_ms, 1000},
            {dpa_timeout_ms, 200},
            {tw_ms, 6000},
            {application_modules, #{
                16777251 => #{alias => s6a, dictionary => opendsc_s6a},
                16777252 => #{alias => s13, dictionary => opendsc_s13_r19}
            }}
        ]
    ),
    #{
        root => Root,
        diameter_file => PeersFile,
        listeners => ListenerPorts,
        identities => HostIds,
        previous_env => PreviousEnv,
        env_keys => EnvKeys,
        disk_context => DiskContext
    }.

peer_document(Role, Peer, LocalPort) ->
    Id = atom_to_binary(Role),
    #{
        <<"id">> => Id,
        <<"diameter_host">> => maps:get(identity, Peer),
        <<"diameter_realm">> => <<"example.net">>,
        <<"direction">> => <<"inbound">>,
        <<"address">> => <<"127.0.0.1">>,
        <<"local_address">> => <<"127.0.0.1">>,
        <<"local_identity">> => <<"opendsc.example.net">>,
        <<"local_port">> => LocalPort
    }.

partner_document(Role, TestCase) ->
    Id = atom_to_binary(Role),
    Applications =
        case TestCase of
            denied_request_not_forwarded -> [16777251];
            _ -> [16777252]
        end,
    DestinationRealms =
        case TestCase of
            realm_specific_routes_reach_only_configured_eir ->
                [<<"eir.example.net">>, <<"alternate-eir.example.net">>];
            _ ->
                [<<"eir.example.net">>]
        end,
    #{
        <<"id">> => <<Id/binary, "-partner">>,
        <<"peer_ids">> => [Id],
        <<"inbound_origin_realms">> => [<<"example.net">>],
        <<"outbound_destination_realms">> => DestinationRealms,
        <<"applications">> => Applications,
        <<"commands">> => [324],
        <<"on_reject">> => #{
            <<"action">> => <<"answer">>,
            <<"result_code">> => 5003
        },
        <<"remove_avps">> => []
    }.

connect(Peers, Role, Fixture) ->
    Peer = maps:get(Role, Peers),
    {ok, Connected} = opendsc_s13_peer:connect_to(
        Peer,
        {127, 0, 0, 1},
        maps:get(Role, maps:get(listeners, Fixture))
    ),
    Connected.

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
    ok = file:del_dir_r(Root).

stop_peers(Peers) ->
    maps:foreach(fun(_Role, Peer) -> ok = opendsc_s13_peer:stop(Peer) end, Peers).

stop_disk_context(undefined) ->
    ok;
stop_disk_context(Context) ->
    opendsc_alarm_disk_test_support:stop_ct_service(Context).

other_origin(mme) ->
    sgsn;
other_origin(sgsn) ->
    mme.

find_avp_values(Code, VendorId, Avps) ->
    lists:append([
        case Entry of
            [#diameter_avp{code = Code, vendor_id = VendorId, data = Data} | _] ->
                [Data];
            [#diameter_avp{type = 'Grouped'} | Children] ->
                find_avp_values(Code, VendorId, Children);
            #diameter_avp{code = Code, vendor_id = VendorId, data = Data} ->
                [Data];
            #diameter_avp{type = 'Grouped', data = Children} when is_list(Children) ->
                find_avp_values(Code, VendorId, Children);
            _ ->
                []
        end
     || Entry <- Avps
    ]).

free_port() ->
    {ok, Socket} = gen_tcp:listen(0, [{ip, {127, 0, 0, 1}}, {active, false}]),
    {ok, {{127, 0, 0, 1}, Port}} = inet:sockname(Socket),
    ok = gen_tcp:close(Socket),
    Port.

single([Value]) ->
    Value;
single(Value) ->
    Value.

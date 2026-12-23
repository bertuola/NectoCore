-module(opendsc_sh_requests_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").

-export([all/0, init_per_suite/1, end_per_suite/1, init_per_testcase/2, end_per_testcase/2]).
-export([
    relay_requests/1,
    proxy_requests/1,
    denied_ingress/1,
    denied_hss/1,
    denied_hss_proxy/1,
    invalid_access_key_relay/1,
    invalid_access_key_proxy/1,
    non_proxiable_answer_relay/1,
    non_proxiable_answer_proxy/1,
    invalid_location_selector_relay/1,
    invalid_location_selector_proxy/1
]).

all() ->
    [
        relay_requests,
        proxy_requests,
        denied_ingress,
        denied_hss,
        denied_hss_proxy,
        invalid_access_key_relay,
        invalid_access_key_proxy,
        non_proxiable_answer_relay,
        non_proxiable_answer_proxy,
        invalid_location_selector_relay,
        invalid_location_selector_proxy
    ].

init_per_suite(Config) ->
    {ok, Started} = application:ensure_all_started(diameter),
    [{started_apps, Started} | Config].

end_per_suite(Config) ->
    lists:foreach(fun application:stop/1, lists:reverse(?config(started_apps, Config))),
    Config.

init_per_testcase(Case, Config) ->
    Disk =
        case os:type() of
            {unix, linux} -> opendsc_alarm_disk_test_support:start_ct_service();
            _ -> undefined
        end,
    {ok, As} = opendsc_sh_peer:start(application_server, self()),
    {ok, Hss} = opendsc_sh_peer:start(hss, self()),
    ForbiddenRole =
        case Case of
            notifications_relay -> application_server;
            notifications_proxy -> application_server;
            notification_forbidden -> application_server;
            notification_unavailable -> application_server;
            notification_transit_relay -> application_server;
            notification_transit_proxy -> application_server;
            notification_transit_unauthorized -> application_server;
            notification_transit_not_designated -> application_server;
            notification_transit_designation_revoked -> application_server;
            notification_transit_authorization_revoked -> application_server;
            _ -> hss
        end,
    {ok, Forbidden} = opendsc_sh_peer:start(ForbiddenRole, self()),
    Peers0 = #{as => As, hss => Hss, forbidden => Forbidden},
    Peers =
        case is_transit_case(Case) of
            true ->
                {ok, Agent} = opendsc_sh_peer:start(agent, self()),
                {ok, ListeningAs} = opendsc_sh_peer:listen(As, tcp),
                Peers0#{as := ListeningAs, agent => Agent};
            false ->
                Peers0
        end,
    Fixture = setup(Case, Peers, Disk),
    try
        ok = opendsc:start(),
        ok = opendsc_audit_test_support:start_owner(),
        Connected0 = maps:map(
            fun(Id, Peer) ->
                case Id =:= as andalso is_transit_case(Case) of
                    true ->
                        Peer;
                    false ->
                        {ok, Result} = opendsc_sh_peer:connect_to(
                            Peer, {127, 0, 0, 1}, maps:get(Id, maps:get(ports, Fixture)), tcp
                        ),
                        Result
                end
            end,
            Peers
        ),
        Connected =
            case is_transit_case(Case) of
                true ->
                    {ok, AgentConnected} = opendsc_sh_peer:connect_to(
                        maps:get(agent, Connected0),
                        {127, 0, 0, 1},
                        maps:get(port, maps:get(as, Connected0)),
                        tcp
                    ),
                    Connected0#{agent := AgentConnected};
                false ->
                    Connected0
            end,
        [{peers, Connected}, {fixture, Fixture} | Config]
    catch
        Class:Reason:Stack ->
            stop_peers(Peers),
            _ = opendsc:stop(),
            cleanup(Fixture),
            stop_disk(Disk),
            erlang:raise(Class, Reason, Stack)
    end.

end_per_testcase(_, Config) ->
    stop_peers(?config(peers, Config)),
    ok = opendsc:stop(),
    Fixture = ?config(fixture, Config),
    cleanup(Fixture),
    stop_disk(maps:get(disk, Fixture)),
    ok.

relay_requests(Config) -> assert_requests(Config).
proxy_requests(Config) -> assert_requests(Config).

assert_requests(Config) ->
    Peers = ?config(peers, Config),
    As = maps:get(as, Peers),
    Hss = maps:get(hss, Peers),
    Destination = maps:get(identity, Hss),
    lists:foreach(
        fun({Command, AnswerName}) ->
            #diameter_packet{errors = [], msg = [AnswerName | Answer]} =
                opendsc_sh_peer:call(As, Command, Destination),
            ?assertEqual([2001], maps:get('Result-Code', Answer)),
            ?assertEqual(maps:get(session_id, As), maps:get('Session-Id', Answer)),
            receive
                {sh_peer_request, hss, #diameter_packet{msg = [Command | _]}} -> ok
            after 1000 ->
                ct:fail({missing_hss_request, Command})
            end
        end,
        [{'UDR', 'UDA'}, {'PUR', 'PUA'}, {'SNR', 'SNA'}]
    ),
    Message = opendsc_sh_peer:request_message(As, 'UDR', Destination),
    #diameter_packet{bin = Wire} = diameter_codec:encode(opendsc_sh_r19, Message),
    #diameter_packet{header = Header, avps = Avps} = diameter_codec:decode(opendsc_sh_r19, Wire),
    Extension = #diameter_avp{
        code = 999999, vendor_id = 10415, data = <<"synthetic-optional-extension">>
    },
    #diameter_packet{errors = [], msg = ['UDA' | OptionalAnswer]} =
        opendsc_sh_peer:call(As, [Header | Avps ++ [Extension]]),
    ?assertEqual([2001], maps:get('Result-Code', OptionalAnswer)),
    receive
        {sh_peer_request, hss, #diameter_packet{avps = ReceivedAvps}} ->
            ?assert(
                lists:any(
                    fun(Entry) ->
                        case opendsc_routing:header(Entry) of
                            #diameter_avp{
                                code = 999999,
                                vendor_id = 10415,
                                data = <<"synthetic-optional-extension">>
                            } ->
                                true;
                            _ ->
                                false
                        end
                    end,
                    ReceivedAvps
                )
            )
    after 1000 ->
        ct:fail(missing_optional_extension_request)
    end,
    ?assertEqual(4, opendsc_sh_peer:request_count(Hss)),
    ?assertEqual(0, opendsc_sh_peer:request_count(maps:get(forbidden, Peers))).

denied_ingress(Config) ->
    Peers = ?config(peers, Config),
    As = maps:get(as, Peers),
    Hss = maps:get(hss, Peers),
    #diameter_packet{msg = ['UDA' | Answer], errors = []} =
        opendsc_sh_peer:call(As, 'UDR', maps:get(identity, Hss)),
    ?assertEqual([5003], maps:get('Result-Code', Answer)),
    ?assertEqual(0, opendsc_sh_peer:request_count(Hss)),
    ?assertEqual(0, opendsc_sh_peer:request_count(maps:get(forbidden, Peers))).

denied_hss(Config) -> assert_denied_hss(Config).
denied_hss_proxy(Config) -> assert_denied_hss(Config).

invalid_access_key_relay(Config) -> assert_invalid_access_key(Config).
invalid_access_key_proxy(Config) -> assert_invalid_access_key(Config).

invalid_location_selector_relay(Config) -> assert_invalid_location_selector(Config).
invalid_location_selector_proxy(Config) -> assert_invalid_location_selector(Config).

assert_invalid_location_selector(Config) ->
    Peers = ?config(peers, Config),
    As = maps:get(as, Peers),
    Hss = maps:get(hss, Peers),
    ['UDR' | Fields] = opendsc_sh_peer:request_message(As, 'UDR', maps:get(identity, Hss)),
    Request = ['UDR' | Fields#{
        'Data-Reference' => [14],
        'Requested-Domain' => [1],
        'Current-Location' => [1],
        'Local-Time-Zone-Indication' => [0]
    }],
    #diameter_packet{msg = ['UDA' | Answer], errors = []} = opendsc_sh_peer:call(As, Request),
    ?assertEqual([5004], maps:get('Result-Code', Answer)),
    ?assert(maps:is_key('Failed-AVP', Answer)),
    ?assertEqual(0, opendsc_sh_peer:request_count(Hss)),
    ?assertEqual(0, opendsc_sh_peer:request_count(maps:get(forbidden, Peers))).

non_proxiable_answer_relay(Config) -> assert_non_proxiable_answer(Config).
non_proxiable_answer_proxy(Config) -> assert_non_proxiable_answer(Config).

assert_non_proxiable_answer(Config) ->
    Peers = ?config(peers, Config),
    Hss = maps:get(hss, Peers),
    ok = opendsc_sh_peer:set_answer_proxiable(Hss, false),
    #diameter_packet{msg = [_ | Answer], errors = []} =
        opendsc_sh_peer:call(maps:get(as, Peers), 'UDR', maps:get(identity, Hss)),
    ?assertEqual([5012], maps:get('Result-Code', Answer)),
    ?assertEqual(1, opendsc_sh_peer:request_count(Hss)),
    ?assertEqual(0, opendsc_sh_peer:request_count(maps:get(forbidden, Peers))).

assert_invalid_access_key(Config) ->
    Peers = ?config(peers, Config),
    As = maps:get(as, Peers),
    Hss = maps:get(hss, Peers),
    ['UDR' | Fields] = opendsc_sh_peer:request_message(As, 'UDR', maps:get(identity, Hss)),
    Request = ['UDR' | maps:remove('Service-Indication', Fields)],
    #diameter_packet{msg = ['UDA' | Answer], errors = []} = opendsc_sh_peer:call(As, Request),
    ?assertEqual([5005], maps:get('Result-Code', Answer)),
    ?assertEqual(0, opendsc_sh_peer:request_count(Hss)),
    ?assertEqual(0, opendsc_sh_peer:request_count(maps:get(forbidden, Peers))).

assert_denied_hss(Config) ->
    Peers = ?config(peers, Config),
    As = maps:get(as, Peers),
    Forbidden = maps:get(forbidden, Peers),
    #diameter_packet{msg = [_ | Answer], errors = []} =
        opendsc_sh_peer:call(As, 'UDR', maps:get(identity, Forbidden)),
    Result = maps:get('Result-Code', Answer),
    ?assertEqual(3003, Result),
    ?assertEqual(0, opendsc_sh_peer:request_count(Forbidden)).

setup(Case, Peers, Disk) ->
    _ = application:load(opendsc),
    Root = "/tmp/opendsc-sh-" ++ binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(12))),
    ok = file:make_dir(Root),
    ok = file:change_mode(Root, 8#700),
    StateDir = private_dir(Root, "state"),
    CaptureDir = private_dir(Root, "captures"),
    File = filename:join(Root, "diameter.json"),
    Ports = maps:fold(
        fun(Id, _, Acc) ->
            Acc#{Id => free_port(maps:values(Acc))}
        end,
        #{},
        Peers
    ),
    Role =
        case Case of
            proxy_requests -> <<"proxy">>;
            invalid_access_key_proxy -> <<"proxy">>;
            non_proxiable_answer_proxy -> <<"proxy">>;
            invalid_location_selector_proxy -> <<"proxy">>;
            denied_hss_proxy -> <<"proxy">>;
            notifications_proxy -> <<"proxy">>;
            notification_transit_proxy -> <<"proxy">>;
            _ -> <<"relay">>
        end,
    RoutePeers =
        case Case of
            Denied when Denied =:= denied_hss; Denied =:= denied_hss_proxy ->
                [#{<<"peer_id">> => <<"forbidden">>, <<"priority">> => 10}];
            Transit when
                Transit =:= notification_transit_relay;
                Transit =:= notification_transit_proxy;
                Transit =:= notification_transit_unauthorized;
                Transit =:= notification_transit_not_designated;
                Transit =:= notification_transit_designation_revoked;
                Transit =:= notification_transit_authorization_revoked
            ->
                [#{<<"peer_id">> => <<"agent">>, <<"priority">> => 10}];
            _ ->
                [
                    #{<<"peer_id">> => <<"hss">>, <<"priority">> => 10},
                    #{<<"peer_id">> => <<"forbidden">>, <<"priority">> => 5}
                ]
        end,
    Document = #{
        <<"schema_version">> => 1,
        <<"peers">> => [
            peer_document(Id, Peer, Case, maps:get(Id, Ports))
         || {Id, Peer} <- maps:to_list(Peers)
        ],
        <<"partners">> => [partner_document(Id, Case) || Id <- maps:keys(Peers)],
        <<"routes">> => [
            #{
                <<"realm">> => <<"example.net">>,
                <<"application_id">> => 16777217,
                <<"peers">> => RoutePeers,
                <<"timeout_ms">> => 1000
            }
        ],
        <<"roles">> => [
            #{
                <<"realm">> => <<"example.net">>,
                <<"application_id">> => 16777217,
                <<"role">> => Role
            }
        ],
        <<"backends">> => backend_documents(Case)
    },
    ok = file:write_file(
        File, json:encode(opendsc_audit_test_support:seed_administrator(Document))
    ),
    ok = file:change_mode(File, 8#600),
    Values = [
        {origin_host, <<"opendsc.example.net">>},
        {origin_realm, <<"example.net">>},
        {listen_address, <<"127.0.0.1">>},
        {listen_port, free_port()},
        {diameter_file, File},
        {config_state_dir, StateDir},
        {capture_directory, CaptureDir},
        {capture_storage_quota_bytes, 1048576},
        {sctp_listeners, []},
        {tcp_listeners, [
            #{id => atom_to_binary(Id), addresses => [<<"127.0.0.1">>], port => Port}
         || {Id, Port} <- maps:to_list(Ports)
        ]},
        {vendor_id, 10415},
        {tc_ms, 1000},
        {capx_timeout_ms, 1000},
        {dpa_timeout_ms, 200},
        {tw_ms, 6000},
        {application_modules, #{16777217 => #{alias => sh, dictionary => opendsc_sh_r19}}}
    ],
    Previous = [{Key, application:get_env(opendsc, Key)} || {Key, _} <- Values],
    ok = opendsc_config_test_support:install_environment(Values),
    #{root => Root, previous => Previous, ports => Ports, disk => Disk}.

peer_document(Id, Peer, Case, LocalPort) ->
    Name = atom_to_binary(Id),
    LocalIdentity =
        case is_middleware(Case) of
            true -> <<"hss.example.net">>;
            false -> <<"opendsc.example.net">>
        end,
    Base = #{
        <<"id">> => Name,
        <<"diameter_host">> => maps:get(identity, Peer),
        <<"diameter_realm">> => <<"example.net">>,
        <<"direction">> => <<"inbound">>,
        <<"local_identity">> => LocalIdentity,
        <<"local_port">> => LocalPort,
        <<"transport">> => <<"tcp">>,
        <<"address">> => <<"127.0.0.1">>,
        <<"local_address">> => <<"127.0.0.1">>
    },
    case {Id, Case} of
        {agent, notification_transit_not_designated} -> Base;
        {agent, _} -> Base#{<<"transit_agent">> => true};
        _ -> Base
    end.

backend_documents(Case) ->
    case is_middleware(Case) of
        true ->
            [
                #{
                    <<"id">> => <<"sh-test-hss">>,
                    <<"module">> => <<"opendsc_sh_backend_fixture">>,
                    <<"local_identity">> => <<"hss.example.net">>,
                    <<"applications">> => [16777217],
                    <<"answer_timeout_ms">> => 100
                }
            ];
        false ->
            []
    end.

is_middleware(middleware_requests) -> true;
is_middleware(middleware_notification) -> true;
is_middleware(middleware_failure) -> true;
is_middleware(middleware_timeout) -> true;
is_middleware(middleware_backend_owned_data) -> true;
is_middleware(_) -> false.

is_transit_case(notification_transit_relay) -> true;
is_transit_case(notification_transit_proxy) -> true;
is_transit_case(notification_transit_unauthorized) -> true;
is_transit_case(notification_transit_not_designated) -> true;
is_transit_case(notification_transit_designation_revoked) -> true;
is_transit_case(notification_transit_authorization_revoked) -> true;
is_transit_case(_) -> false.

partner_document(Id, Case) ->
    Name = atom_to_binary(Id),
    Applications =
        case {Id, Case} of
            {forbidden, _} -> [16777251];
            {agent, notification_transit_unauthorized} -> [16777251];
            {as, denied_ingress} -> [16777251];
            _ -> [16777217]
        end,
    #{
        <<"id">> => <<Name/binary, "-partner">>,
        <<"peer_ids">> => [Name],
        <<"inbound_origin_realms">> => [<<"example.net">>],
        <<"outbound_destination_realms">> => [<<"example.net">>],
        <<"screening_mode">> => <<"enforce">>,
        <<"applications">> => Applications,
        <<"commands">> => [306, 307, 308, 309],
        <<"on_reject">> => #{<<"action">> => <<"answer">>, <<"result_code">> => 5003},
        <<"remove_avps">> => []
    }.

private_dir(Root, Name) ->
    Dir = filename:join(Root, Name),
    ok = file:make_dir(Dir),
    ok = file:change_mode(Dir, 8#700),
    Dir.

free_port() ->
    {ok, Socket} = gen_tcp:listen(0, [{ip, {127, 0, 0, 1}}]),
    {ok, Port} = inet:port(Socket),
    ok = gen_tcp:close(Socket),
    Port.

free_port(Excluded) ->
    Port = free_port(),
    case lists:member(Port, Excluded) of
        true -> free_port(Excluded);
        false -> Port
    end.

cleanup(#{root := Root, previous := Previous}) ->
    lists:foreach(
        fun
            ({Key, {ok, Value}}) -> ok = application:set_env(opendsc, Key, Value);
            ({Key, undefined}) -> ok = application:unset_env(opendsc, Key)
        end,
        Previous
    ),
    ok = file:del_dir_r(Root).

stop_peers(Peers) ->
    maps:foreach(fun(_, Peer) -> ok = opendsc_sh_peer:stop(Peer) end, Peers).

stop_disk(undefined) -> ok;
stop_disk(Disk) -> opendsc_alarm_disk_test_support:stop_ct_service(Disk).

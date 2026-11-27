-module(opendsc_topology_hiding_live_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").

-export([all/0, init_per_suite/1, end_per_suite/1, init_per_testcase/2, end_per_testcase/2]).
-export([
    correlated_answer_failure_returns_3002/1,
    hss_originated_clr_and_idr_fail_closed/1,
    outbound_wire_matrix_has_no_internal_hosts/1,
    attach_update_and_cancel_location_round_trip/1,
    configured_alarm_window_clears_without_new_failure/1
]).

all() ->
    [
        correlated_answer_failure_returns_3002,
        hss_originated_clr_and_idr_fail_closed,
        outbound_wire_matrix_has_no_internal_hosts,
        attach_update_and_cancel_location_round_trip,
        configured_alarm_window_clears_without_new_failure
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
    {ok, Mme} = opendsc_f14_peer:start(mme, self()),
    {ok, Hss} = opendsc_f14_peer:start(hss, self()),
    Fixture = setup(
        #{mme => Mme, hss => Hss},
        DiskContext,
        lists:member(TestCase, [
            hss_originated_clr_and_idr_fail_closed,
            outbound_wire_matrix_has_no_internal_hosts,
            attach_update_and_cancel_location_round_trip,
            configured_alarm_window_clears_without_new_failure
        ]),
        alarm_policy(TestCase)
    ),
    try
        ok = opendsc:start(),
        Connected = #{
            mme => connect(Mme, maps:get(mme, maps:get(listeners, Fixture))),
            hss => connect(Hss, maps:get(hss, maps:get(listeners, Fixture)))
        },
        [{peers, Connected}, {fixture, Fixture} | Config]
    catch
        Class:Reason:Stack ->
            _ = opendsc:stop(),
            _ = opendsc_f14_peer:stop(Mme),
            _ = opendsc_f14_peer:stop(Hss),
            cleanup(Fixture),
            stop_disk_context(DiskContext),
            erlang:raise(Class, Reason, Stack)
    end.

end_per_testcase(_TestCase, Config) ->
    ok = opendsc:stop(),
    Peers = ?config(peers, Config),
    ok = opendsc_f14_peer:stop(maps:get(mme, Peers)),
    ok = opendsc_f14_peer:stop(maps:get(hss, Peers)),
    cleanup(?config(fixture, Config)),
    stop_disk_context(maps:get(disk_context, ?config(fixture, Config))),
    Config.

correlated_answer_failure_returns_3002(Config) ->
    Peers = ?config(peers, Config),
    {ok, #{operational := Operational}} = opendsc_config:snapshot(),
    ?assertMatch(
        {error, _},
        opendsc_diameter_cb:test_topology_policy(
            #diameter_packet{
                header = #diameter_header{application_id = 16777251},
                avps = [
                    #diameter_avp{
                        code = 263,
                        data = <<"k1.aaaaaaaaaaaaaaaaaaaaaaaaaa.home.example.net;f14">>
                    }
                ]
            },
            <<"hss">>,
            ingress,
            Operational
        )
    ),
    #diameter_packet{msg = ['answer-message' | Answer]} =
        opendsc_f14_peer:call_ulr(maps:get(mme, Peers)),
    receive
        {f14_peer_answer, hss, #diameter_packet{avps = Avps}} ->
            ?assertEqual(
                [<<"k1.aaaaaaaaaaaaaaaaaaaaaaaaaa.home.example.net;f14">>],
                find_avp_data(263, undefined, Avps)
            )
    after 1000 ->
        ct:fail(hss_answer_not_observed)
    end,
    ?assertEqual(3002, single(maps:get('Result-Code', Answer))),
    ?assertEqual(1, opendsc_f14_peer:request_count(maps:get(hss, Peers))).

hss_originated_clr_and_idr_fail_closed(Config) ->
    Peers = ?config(peers, Config),
    Hss = maps:get(hss, Peers),
    Mme = maps:get(mme, Peers),
    Pseudonym = <<"k1.aaaaaaaaaaaaaaaaaaaaaaaaaa.home.example.net">>,
    lists:foreach(
        fun(Command) ->
            #diameter_packet{msg = [_Answer | Fields]} =
                opendsc_f14_peer:call_unknown_destination(Hss, Command, Pseudonym),
            ?assertEqual(3002, single(maps:get('Result-Code', Fields))),
            HiddenOrigin = single(maps:get('Origin-Host', Fields)),
            ?assertNotEqual(<<"opendsc.example.net">>, HiddenOrigin),
            ?assertNotEqual(nomatch, binary:match(HiddenOrigin, <<"k1.">>))
        end,
        ['CLR', 'IDR']
    ),
    ?assertEqual(0, opendsc_f14_peer:request_count(Mme)).

outbound_wire_matrix_has_no_internal_hosts(Config) ->
    Peers = ?config(peers, Config),
    Mme = maps:get(mme, Peers),
    Hss = maps:get(hss, Peers),
    Host = maps:get(identity, Mme),
    HssHost = maps:get(identity, Hss),
    SessionId = <<Host/binary, ";f14;tail">>,
    _ = opendsc_f14_peer:call_ulr_with_host_matrix(
        Mme,
        SessionId,
        HssHost,
        <<"home.example.net">>
    ),
    receive
        {f14_peer_request, hss, #diameter_packet{avps = Avps} = Packet} ->
            ?assertEqual(
                nomatch,
                recursive_host_match(Packet, [
                    Host,
                    HssHost,
                    <<"opendsc.example.net">>
                ])
            ),
            ?assertEqual(
                [<<"example.net">>],
                find_avp_data(296, undefined, Avps)
            ),
            ?assertEqual(
                [<<"home.example.net">>],
                find_avp_data(283, undefined, Avps)
            ),
            [HiddenSessionId] = find_avp_data(263, undefined, Avps),
            [HiddenSessionHost, <<"f14;tail">>] = binary:split(HiddenSessionId, <<";">>),
            ?assertNotEqual(Host, HiddenSessionHost),
            [HiddenRedirect] = find_avp_data(292, undefined, Avps),
            ?assertNotEqual(nomatch, binary:match(HiddenRedirect, <<":3868;transport=tcp;protocol=diameter">>)),
            [HiddenTraceUri] = find_avp_data(1727, 10415, Avps),
            ?assertNotEqual(nomatch, binary:match(HiddenTraceUri, <<";transport=tcp;protocol=diameter">>))
    after 1000 ->
        ct:fail(forwarded_matrix_request_not_observed)
    end,
    Config.

attach_update_and_cancel_location_round_trip(Config) ->
    Peers = ?config(peers, Config),
    Mme = maps:get(mme, Peers),
    Hss = maps:get(hss, Peers),
    MmeHost = maps:get(identity, Mme),
    HssHost = maps:get(identity, Hss),
    #diameter_packet{avps = AirAnswer} = opendsc_f14_peer:call_air(Mme),
    ?assertEqual([<<2001:32>>], find_avp_data(268, undefined, AirAnswer)),
    receive
        {f14_peer_request, hss, #diameter_packet{} = AirPacket} ->
            ?assertEqual(
                nomatch,
                recursive_host_match(AirPacket, [MmeHost, <<"opendsc.example.net">>])
            )
    after 1000 ->
        ct:fail(attach_authentication_request_not_observed)
    end,
    _ = opendsc_f14_peer:call_ulr_with_host_matrix(
        Mme,
        <<MmeHost/binary, ";f14;tail">>,
        HssHost,
        <<"home.example.net">>
    ),
    HiddenMmeHost =
        receive
            {f14_peer_request, hss, #diameter_packet{avps = Avps} = Packet} ->
                ?assertEqual(
                    nomatch,
                    recursive_host_match(Packet, [
                        MmeHost,
                        HssHost,
                        <<"opendsc.example.net">>
                    ])
                ),
                [HiddenHost] = find_avp_data(264, undefined, Avps),
                ?assertNotEqual(MmeHost, HiddenHost),
                HiddenHost
        after 1000 ->
            ct:fail(update_location_request_not_observed)
        end,
    CapturedAnswers = lists:map(
        fun({Command, Code}) ->
            #diameter_packet{header = AnswerHeader, avps = AnswerAvps} =
                opendsc_f14_peer:call_unknown_destination(Hss, Command, HiddenMmeHost),
            ?assertEqual([<<2001:32>>], find_avp_data(268, undefined, AnswerAvps)),
            [HiddenAnswerHost] = find_avp_data(264, undefined, AnswerAvps),
            ?assertNotEqual(MmeHost, HiddenAnswerHost),
            receive
                {f14_peer_request, mme, #diameter_packet{
                    header = Header,
                    avps = ClrAvps
                }} ->
                    ?assertEqual(Code, Header#diameter_header.cmd_code),
                    ?assertEqual([MmeHost], find_avp_data(293, undefined, ClrAvps))
            after 1000 ->
                ct:fail({server_initiated_request_not_observed, Command})
            end,
            #diameter_packet{header = AnswerHeader, avps = AnswerAvps}
        end,
        [{'CLR', 317}, {'IDR', 319}]
    ),
    Owner = <<"f14-wireshark-check">>,
    {ok, Capture} = opendsc_capture:start_capture(<<"hss">>, Owner, masked, 10000),
    CaptureId = maps:get(capture_id, Capture),
    [#diameter_packet{header = AnswerHeader, avps = AnswerAvps} | _] = CapturedAnswers,
    ok = opendsc_capture:record(
        <<"hss">>,
        opendsc_s6a_r19,
        opendsc_s6a_peer:encode_matrix(
            #diameter_packet{header = AnswerHeader, avps = AnswerAvps}
        ),
        egress
    ),
    {ok, #{state := stopped}} =
        opendsc_capture:stop_capture(CaptureId, Owner, false),
    CaptureFile = filename:join([
        maps:get(capture_directory, ?config(fixture, Config)),
        binary_to_list(<<"capture-", CaptureId/binary, ".pcapng">>)
    ]),
    {ok, CaptureBytes} = file:read_file(CaptureFile),
    ?assertEqual(nomatch, binary:match(CaptureBytes, MmeHost)),
    ?assertNotEqual(nomatch, binary:match(CaptureBytes, HiddenMmeHost)),
    Tshark =
        case os:find_executable("tshark") of
            false -> ct:fail(tshark_required_for_f14_pcapng_acceptance);
            Executable -> Executable
        end,
    {0, Protocols} = tshark(Tshark, CaptureFile),
    ?assertNotEqual(nomatch, binary:match(Protocols, <<"diameter">>)),
    Config.

configured_alarm_window_clears_without_new_failure(Config) ->
    Hss = maps:get(hss, ?config(peers, Config)),
    Pseudonym = <<"k1.aaaaaaaaaaaaaaaaaaaaaaaaaa.home.example.net">>,
    lists:foreach(
        fun(_) ->
            #diameter_packet{avps = Answer} =
                opendsc_f14_peer:call_unknown_destination(Hss, 'CLR', Pseudonym),
            ?assertEqual([<<3002:32>>], find_avp_data(268, undefined, Answer))
        end,
        [1, 2]
    ),
    await_pseudonym_alarm(<<"hss">>, true, 2000),
    await_pseudonym_alarm(<<"hss">>, false, 3000),
    Config.

setup(Peers, DiskContext, EnableEgress, AlarmPolicy) ->
    _ = application:load(opendsc),
    Root = "/tmp/opendsc-f14-live-" ++ binary_to_list(binary:encode_hex(
        crypto:strong_rand_bytes(8)
    )),
    ok = file:make_dir(Root),
    ok = file:change_mode(Root, 8#700),
    StateDir = make_private_dir(Root, "state"),
    CaptureDir = make_private_dir(Root, "captures"),
    KeyDir = make_private_dir(Root, "keys"),
    PeersFile = filename:join(Root, "peers.json"),
    KeyFile = filename:join(KeyDir, "active.key"),
    ok = file:write_file(KeyFile, crypto:strong_rand_bytes(32)),
    ok = file:change_mode(KeyFile, 8#600),
    ListenerPorts = maps:from_list([{Role, free_port()} || Role <- maps:keys(Peers)]),
    PeerDocs = [
        peer_document(Role, maps:get(Role, Peers), maps:get(Role, ListenerPorts))
     || Role <- maps:keys(Peers)
    ],
    Document0 = #{
        <<"schema_version">> => 5,
        <<"peers">> => PeerDocs,
        <<"partners">> => [
            partner_document(
                <<"mme-partner">>,
                <<"mme">>,
                [316, 317, 318, 319],
                [<<"example.net">>, <<"home.example.net">>]
            ),
            partner_document(
                <<"hss-partner">>,
                <<"hss">>,
                [316, 317, 318, 319],
                [<<"example.net">>, <<"home.example.net">>]
            )
        ],
        <<"routes">> => [
            #{
                <<"realm">> => <<"home.example.net">>,
                <<"application_id">> => 16777251,
                <<"peer_id">> => <<"hss">>
            }
        ],
        <<"roles">> => [
            #{
                <<"realm">> => <<"home.example.net">>,
                <<"application_id">> => 16777251,
                <<"role">> => <<"relay">>
            }
        ],
        <<"backends">> => [],
        <<"topology_hiding">> => #{
            <<"retention_days">> => 30,
            <<"resolution_alarm">> => AlarmPolicy,
            <<"partners">> => #{
                <<"hss">> => #{
                    <<"partner_facing_realm">> => <<"home.example.net">>,
                    <<"max_host_retention_days">> => 7,
                    <<"applications">> => #{
                        <<"16777251">> => #{
                            <<"ingress">> => true,
                            <<"egress">> => EnableEgress
                        }
                    }
                }
            }
        }
    },
    Document = opendsc_config_test_support:seed_global(Document0, #{
        origin_host => <<"opendsc.example.net">>,
        origin_realm => <<"example.net">>,
        vendor_id => 10415,
        tc_ms => 1000,
        capx_timeout_ms => 1000,
        dpa_timeout_ms => 200,
        tw_ms => 6000
    }),
    {ok, Operational, _Diagnostics} = case opendsc_config_schema:decode(
        Document,
        #{primary_identity => <<"opendsc.example.net">>, source => seed}
    ) of
        {ok, _, _} = Ok -> Ok;
        {error, Error} -> ct:fail({invalid_f14_fixture, Error})
    end,
    Routing = opendsc_routing:compile(
        maps:get(routes, Operational),
        maps:get(peers, Operational),
        maps:get(default_route, Operational, undefined),
        #{0 => opendsc_routing:base_dictionary()}
    ),
    case maps:get(diagnostics, Routing) of
        [] -> ok;
        RouteDiagnostics -> ct:fail({invalid_f14_routes, RouteDiagnostics})
    end,
    SeededDocument = opendsc_audit_test_support:seed_administrator(Document),
    case opendsc_config_schema:decode(
        SeededDocument,
        #{primary_identity => <<"opendsc.example.net">>, source => seed}
    ) of
        {ok, _SeededOperational, _SeededDiagnostics} ->
            ok;
        {error, SeededError} ->
            ct:fail({invalid_seeded_f14_fixture, SeededError})
    end,
    ok = file:write_file(PeersFile, json:encode(SeededDocument)),
    ok = file:change_mode(PeersFile, 8#600),
    EnvKeys = lists:usort(opendsc_config_schema:global_settings() ++ [
        origin_host,
        origin_realm,
        listen_address,
        listen_port,
        sctp_listeners,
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
        pseudonym_key_file,
        pseudonym_active_key_id,
        pseudonym_key_files,
        pseudonym_store_file
    ]),
    PreviousEnv = maps:from_list([{Key, application:get_env(opendsc, Key)} || Key <- EnvKeys]),
    opendsc_config_test_support:install_environment(
        [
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
             || Role <- maps:keys(Peers)
            ]},
            {vendor_id, 10415},
            {tc_ms, 1000},
            {capx_timeout_ms, 1000},
            {dpa_timeout_ms, 200},
            {tw_ms, 6000},
            {pseudonym_key_file, list_to_binary(KeyFile)},
            {pseudonym_active_key_id, <<"k1">>},
            {pseudonym_key_files, #{}},
            {pseudonym_store_file, filename:join(StateDir, "pseudonyms.dets")}
        ]
    ),
    #{
        root => Root,
        capture_directory => CaptureDir,
        listeners => ListenerPorts,
        previous_env => PreviousEnv,
        env_keys => EnvKeys,
        disk_context => DiskContext
    }.

alarm_policy(configured_alarm_window_clears_without_new_failure) ->
    #{
        <<"raise_count">> => 2,
        <<"clear_count">> => 1,
        <<"window_seconds">> => 1
    };
alarm_policy(_) ->
    #{
        <<"raise_count">> => 5,
        <<"clear_count">> => 2,
        <<"window_seconds">> => 60
    }.

await_pseudonym_alarm(Partner, Expected, TimeoutMs) ->
    Deadline = erlang:monotonic_time(millisecond) + TimeoutMs,
    await_pseudonym_alarm_until(Partner, Expected, Deadline).

await_pseudonym_alarm_until(Partner, Expected, Deadline) ->
    Active = opendsc_alarm:active(),
    Found = lists:any(
        fun
            (#{key := {pseudonym_resolution_failing, {partner, AlarmPartner}}})
              when AlarmPartner =:= Partner ->
                true;
            (_) -> false
        end,
        Active
    ),
    case {Found, erlang:monotonic_time(millisecond) >= Deadline} of
        {Expected, _} -> ok;
        {_, true} -> ct:fail({pseudonym_alarm_state_timeout, Partner, Expected, Active});
        _ ->
            timer:sleep(20),
            await_pseudonym_alarm_until(Partner, Expected, Deadline)
    end.

peer_document(Role, Peer, Port) ->
    Id = atom_to_binary(Role),
    #{
        <<"id">> => Id,
        <<"diameter_host">> => maps:get(identity, Peer),
        <<"diameter_realm">> => <<"example.net">>,
        <<"direction">> => <<"inbound">>,
        <<"address">> => <<"127.0.0.1">>,
        <<"local_address">> => <<"127.0.0.1">>,
        <<"local_identity">> => <<"opendsc.example.net">>,
        <<"local_port">> => Port
    }.

partner_document(Id, PeerId, Commands, DestinationRealms) ->
    #{
        <<"id">> => Id,
        <<"peer_ids">> => [PeerId],
        <<"inbound_origin_realms">> => [<<"example.net">>],
        <<"outbound_destination_realms">> => DestinationRealms,
        <<"applications">> => [16777251],
        <<"commands">> => Commands,
        <<"on_reject">> => #{
            <<"action">> => <<"answer">>,
            <<"result_code">> => 5003
        },
        <<"remove_avps">> => []
    }.

connect(Peer, Port) ->
    {ok, Connected} = opendsc_f14_peer:connect_to(Peer, {127, 0, 0, 1}, Port),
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

stop_disk_context(undefined) ->
    ok;
stop_disk_context(Context) ->
    opendsc_alarm_disk_test_support:stop_ct_service(Context).

free_port() ->
    {ok, Socket} = gen_tcp:listen(0, [{ip, {127, 0, 0, 1}}, {active, false}]),
    {ok, {{127, 0, 0, 1}, Port}} = inet:sockname(Socket),
    ok = gen_tcp:close(Socket),
    Port.

single([Value]) ->
    Value;
single(Value) ->
    Value.

tshark(Executable, File) ->
    Port = open_port(
        {spawn_executable, Executable},
        [
            binary,
            exit_status,
            use_stdio,
            stderr_to_stdout,
            {args, ["-r", File, "-T", "fields", "-e", "frame.protocols"]}
        ]
    ),
    tshark_result(Port, <<>>, erlang:monotonic_time(millisecond) + 5000).

tshark_result(Port, Accumulated, Deadline) ->
    Remaining = max(0, Deadline - erlang:monotonic_time(millisecond)),
    receive
        {Port, {data, Output}} ->
            tshark_result(Port, <<Accumulated/binary, Output/binary>>, Deadline);
        {Port, {exit_status, Status}} ->
            {Status, Accumulated}
    after Remaining ->
        port_close(Port),
        {timeout, Accumulated}
    end.

find_avp_data(Code, VendorId, Avps) ->
    [
        Avp#diameter_avp.data
     || Entry <- Avps,
        Avp <- [opendsc_routing:header(Entry)],
        Avp#diameter_avp.code =:= Code,
        Avp#diameter_avp.vendor_id =:= VendorId
    ].

recursive_host_match(#diameter_packet{avps = Avps}, Hosts) ->
    recursive_host_match(Avps, Hosts);
recursive_host_match(
    #diameter_avp{code = Code, vendor_id = VendorId, name = Name, data = Data},
    Hosts
) ->
    case recursive_host_match(Data, Hosts) of
        nomatch -> nomatch;
        Match -> {Code, VendorId, Name, Match}
    end;
recursive_host_match(Value, Hosts) when is_binary(Value) ->
    case [Host || Host <- Hosts, binary:match(Value, Host) =/= nomatch] of
        [] -> nomatch;
        [Host | _] -> Host
    end;
recursive_host_match(Values, Hosts) when is_list(Values) ->
    case [Match || Value <- Values, Match <- [recursive_host_match(Value, Hosts)], Match =/= nomatch] of
        [] -> nomatch;
        [Match | _] -> Match
    end;
recursive_host_match(_, _) ->
    nomatch.

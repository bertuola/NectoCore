-module(opendsc_backend_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").
-include_lib("opentelemetry/include/otel_span.hrl").
-export([all/0, init_per_suite/1, end_per_suite/1, init_per_testcase/2, end_per_testcase/2]).
-export([
    known_ulr/1,
    backend_doic_is_removed_for_unsupported_request/1,
    hosted_identity_selection/1,
    unknown_subscriber/1,
    known_air/1,
    remote_realm_bypasses_local_backend/1,
    unmatched_application_rejected/1,
    unadmitted_peer_rejected/1,
    screening_rejects_before_backend/1,
    hosted_validation_error_answers/1,
    duplicate_coalesces_and_replays/1,
    duplicate_window_expires/1,
    duplicate_handling_disabled/1,
    backend_originated_clr/1,
    backend_originated_same_identity_selection/1,
    backend_originated_validation/1,
    backend_originated_timeout/1,
    backend_originated_no_route/1,
    generic_application_delivery/1,
    backend_failure_returns_unable_to_comply/1,
    backend_deadline_returns_too_busy/1,
    backend_health_alarm_raises_at_threshold/1,
    backend_health_uses_configured_threshold/1,
    backend_events_are_payload_free/1,
    backend_exported_spans_are_private/1,
    failed_export_preserves_backend_answer/1,
    unavailable_otlp_collector_preserves_backend_answer/1,
    tracing_export_setup_failure_preserves_backend_answer/1,
    backend_duplicate_events/1,
    backend_store_full_event/1
]).

all() ->
    [
        known_ulr,
        backend_doic_is_removed_for_unsupported_request,
        hosted_identity_selection,
        unknown_subscriber,
        known_air,
        remote_realm_bypasses_local_backend,
        unmatched_application_rejected,
        unadmitted_peer_rejected,
        screening_rejects_before_backend,
        hosted_validation_error_answers,
        duplicate_coalesces_and_replays,
        duplicate_window_expires,
        duplicate_handling_disabled,
        backend_originated_clr,
        backend_originated_same_identity_selection,
        backend_originated_validation,
        backend_originated_timeout,
        backend_originated_no_route,
        generic_application_delivery,
        backend_failure_returns_unable_to_comply,
        backend_deadline_returns_too_busy,
        backend_health_alarm_raises_at_threshold,
        backend_health_uses_configured_threshold,
        backend_events_are_payload_free,
        backend_exported_spans_are_private,
        failed_export_preserves_backend_answer,
        unavailable_otlp_collector_preserves_backend_answer,
        tracing_export_setup_failure_preserves_backend_answer,
        backend_duplicate_events,
        backend_store_full_event
    ].

init_per_suite(Config) ->
    BuildBaseDir = test_build_base_dir(),
    Ebin = filename:join([
        BuildBaseDir, "test_hss", "default", "lib", "opendsc_test_hss", "ebin"
    ]),
    true = code:add_patha(Ebin),
    {ok, _} = application:ensure_all_started(diameter),
    {ok, Started} = application:ensure_all_started(opendsc_test_hss),
    [{hss_ebin, Ebin}, {hss_started, Started} | Config].

end_per_suite(Config) ->
    lists:foreach(fun application:stop/1, lists:reverse(?config(hss_started, Config))),
    true = code:del_path(?config(hss_ebin, Config)),
    Config.

init_per_testcase(TestCase, Config) ->
    DiskContext =
        case os:type() of
            {unix, linux} -> opendsc_alarm_disk_test_support:start_ct_service();
            _ -> undefined
        end,
    Fixture = setup(TestCase),
    try opendsc:start() of
        ok -> [{fixture, Fixture}, {disk_context, DiskContext} | Config]
    catch
        Class:Reason:Stack ->
            cleanup(Fixture),
            stop_disk_context(DiskContext),
            erlang:raise(Class, Reason, Stack)
    end.

end_per_testcase(_TestCase, Config) ->
    ok = opendsc:stop(),
    cleanup(?config(fixture, Config)),
    stop_disk_context(?config(disk_context, Config)),
    Config.

known_ulr(_Config) ->
    ok = opendsc_test_hss_counter:reset(),
    with_client(fun(Client) ->
        #diameter_packet{msg = ['ULA' | Answer], avps = Avps} =
            call(Client, 'ULR', 316, <<"001010000000001">>),
        ?assertEqual(2001, single(maps:get('Result-Code', Answer))),
        assert_no_doic_avps(Avps),
        ?assertEqual(<<"hss.example.net">>, maps:get('Origin-Host', Answer)),
        ?assertEqual(1, opendsc_test_hss_counter:count())
    end).

backend_doic_is_removed_for_unsupported_request(_Config) ->
    ok = application:set_env(opendsc_test_hss, answer_doic, true),
    try
        with_client(fun(Client) ->
            #diameter_packet{msg = ['ULA' | Answer], avps = Avps} =
                call(Client, 'ULR', 316, <<"001010000000001">>),
            ?assertEqual(2001, single(maps:get('Result-Code', Answer))),
            ?assertEqual(<<"hss.example.net">>, maps:get('Origin-Host', Answer)),
            assert_no_doic_avps(Avps),
            #diameter_packet{avps = RequestAvps} = Request =
                request_packet('ULR', 316, <<"001010000000001">>, 409, 410, false),
            Supported = #diameter_avp{code = 621, data = <<>>},
            #diameter_packet{msg = ['ULA' | SupportedAnswer], avps = SupportedAvps} =
                send_request(Client, Request#diameter_packet{avps = RequestAvps ++ [Supported]}),
            ?assertEqual(2001, single(maps:get('Result-Code', SupportedAnswer))),
            ?assertMatch(
                [_ | _],
                [
                    A
                 || Entry <- SupportedAvps,
                    #diameter_avp{code = 621, vendor_id = undefined} = A <-
                        [opendsc_routing:header(Entry)]
                ]
            )
        end)
    after
        ok = application:unset_env(opendsc_test_hss, answer_doic)
    end.

hosted_identity_selection(_Config) ->
    ?assertEqual({ok, opendsc}, opendsc_service:service_for_identity(<<"opendsc.example.net">>)),
    ?assertEqual(
        {ok, {opendsc, <<"hss.example.net">>}},
        opendsc_service:service_for_identity(<<"HSS.EXAMPLE.NET">>)
    ),
    ?assertEqual(
        {error, unknown_local_identity},
        opendsc_service:service_for_identity(<<"unknown.example.net">>)
    ),
    with_client(fun(Client) ->
        Capabilities = await_peer_cea(Client),
        ?assertEqual(
            [<<"hss.example.net">>],
            [Avp#diameter_avp.value || #diameter_avp{name = 'Origin-Host'} = Avp <- Capabilities]
        ),
        ?assertEqual(
            [16777251],
            [
                Avp#diameter_avp.value
             || #diameter_avp{name = 'Auth-Application-Id'} = Avp <- Capabilities
            ]
        ),
        #diameter_packet{msg = ['ULA' | Answer]} =
            call(Client, 'ULR', 316, <<"001010000000001">>),
        ?assertEqual(<<"hss.example.net">>, maps:get('Origin-Host', Answer))
    end).

unknown_subscriber(_Config) ->
    ok = opendsc_test_hss_counter:reset(),
    with_client(fun(Client) ->
        #diameter_packet{msg = ['ULA' | Answer]} =
            call(Client, 'ULR', 316, <<"001010000000999">>),
        ?assertEqual(
            [
                #{
                    'Vendor-Id' => 10415,
                    'Experimental-Result-Code' => 5001
                }
            ],
            maps:get('Experimental-Result', Answer)
        ),
        ?assertEqual(1, opendsc_test_hss_counter:count())
    end).

known_air(_Config) ->
    ok = opendsc_test_hss_counter:reset(),
    with_client(fun(Client) ->
        #diameter_packet{msg = ['AIA' | Answer]} =
            call(Client, 'AIR', 318, <<"001010000000001">>),
        ?assertEqual(2001, single(maps:get('Result-Code', Answer))),
        ?assertMatch([_], maps:get('Authentication-Info', Answer)),
        ?assertEqual(1, opendsc_test_hss_counter:count())
    end).

remote_realm_bypasses_local_backend(_Config) ->
    ok = opendsc_test_hss_counter:reset(),
    with_client(fun(Client) ->
        #diameter_packet{header = Header, avps = Avps} =
            request_packet('ULR', 316, <<"001010000000001">>, 316, 317, false),
        RemoteRealmAvps = [
            case Avp of
                #diameter_avp{code = 283, vendor_id = undefined} ->
                    Avp#diameter_avp{data = <<"home.example.net">>, value = <<"home.example.net">>};
                _ ->
                    Avp
            end
         || Avp <- Avps
        ],
        #diameter_packet{msg = [_AnswerName | Answer]} = send_request(
            Client, #diameter_packet{header = Header, avps = RemoteRealmAvps}
        ),
        ?assertNotEqual(2001, single(maps:get('Result-Code', Answer))),
        ?assertEqual(0, opendsc_test_hss_counter:count())
    end).

unmatched_application_rejected(_Config) ->
    ok = opendsc_test_hss_counter:reset(),
    {Socket, CEA} = raw_peer(<<"mme.example.net">>, [16777251]),
    try
        ?assertEqual(2001, diameter_gen_base_rfc6733:'#get-'('Result-Code', CEA)),
        await_connected_peer(<<"mme">>, 300),
        #diameter_packet{header = RequestHeader, avps = RequestAvps} =
            request_packet('ULR', 316, <<"001010000000001">>, 123, 456, false),
        #diameter_packet{bin = Wire} = diameter_codec:encode(diameter_gen_relay, [
            RequestHeader#diameter_header{application_id = 999} | RequestAvps
        ]),
        ok = gen_tcp:send(Socket, Wire),
        {ok, #diameter_packet{header = AnswerHeader, avps = AnswerAvps}} =
            opendsc_test_peer:recv(Socket, 5000, diameter_gen_relay),
        ?assertEqual(999, AnswerHeader#diameter_header.application_id),
        ?assertEqual(false, AnswerHeader#diameter_header.is_request),
        ?assertEqual(
            [3007],
            [
                Code
             || #diameter_avp{code = 268, data = <<Code:32>>} <- AnswerAvps
            ]
        ),
        ?assertEqual(0, opendsc_test_hss_counter:count())
    after
        gen_tcp:close(Socket)
    end.

unadmitted_peer_rejected(_Config) ->
    ok = opendsc_test_hss_counter:reset(),
    {Socket, CEA} = raw_peer(<<"untrusted.example.net">>, [16777251]),
    try
        ?assertEqual(3010, diameter_gen_base_rfc6733:'#get-'('Result-Code', CEA)),
        ?assertEqual({error, closed}, gen_tcp:recv(Socket, 0, 2000)),
        ?assertEqual(0, opendsc_test_hss_counter:count())
    after
        gen_tcp:close(Socket)
    end.

raw_peer(OriginHost, Applications) ->
    Port = persistent_term:get({?MODULE, primary_port}),
    {ok, Socket} = gen_tcp:connect({127, 0, 0, 1}, Port, [binary, {active, false}], 1000),
    CER = [
        'CER',
        {'Origin-Host', OriginHost},
        {'Origin-Realm', <<"example.net">>},
        {'Host-IP-Address', [{127, 0, 0, 1}]},
        {'Vendor-Id', 10415},
        {'Product-Name', <<"OpenDSC test MME">>},
        {'Auth-Application-Id', Applications}
    ],
    ok = gen_tcp:send(Socket, opendsc_test_peer:packet(CER)),
    {ok, #diameter_packet{msg = CEA}} = opendsc_test_peer:recv(Socket, 2000),
    case diameter_gen_base_rfc6733:'#get-'('Result-Code', CEA) of
        2001 ->
            %% CEA can arrive before OTP publishes its incoming application lookup.
            {ok, Service} = opendsc_service:service_for_identity(<<"hss.example.net">>),
            ok = await_connection(Service, 100);
        _ ->
            ok
    end,
    {Socket, CEA}.

await_connected_peer(PeerId, Attempts) when Attempts > 0 ->
    case opendsc:peers() of
        {ok, #{items := Items}} ->
            case
                lists:any(
                    fun
                        (#{configured := #{id := Id}, state := connected}) -> Id =:= PeerId;
                        (_) -> false
                    end,
                    Items
                )
            of
                true ->
                    ok;
                false ->
                    timer:sleep(10),
                    await_connected_peer(PeerId, Attempts - 1)
            end;
        _ ->
            timer:sleep(10),
            await_connected_peer(PeerId, Attempts - 1)
    end;
await_connected_peer(PeerId, 0) ->
    ct:fail({peer_connection_not_ready, PeerId}).

screening_rejects_before_backend(_Config) ->
    ok = opendsc_test_hss_counter:reset(),
    with_client(fun(Client) ->
        #diameter_packet{msg = ['ULA' | Answer]} =
            call(
                Client,
                'ULR',
                316,
                <<"001010000000001">>,
                <<"untrusted.example.net">>
            ),
        ?assertEqual(5003, single(maps:get('Result-Code', Answer))),
        ?assertEqual(0, opendsc_test_hss_counter:count())
    end).

hosted_validation_error_answers(_Config) ->
    ok = opendsc_test_hss_counter:reset(),
    {Socket, _CEA} = raw_peer(<<"mme.example.net">>, [16777251]),
    try
        await_connected_peer(<<"mme">>, 300),
        #diameter_packet{header = Header, avps = Avps} =
            request_packet('ULR', 316, <<"001010000000001">>, 316, 317, false),
        MalformedAvps = [
            Avp
         || #diameter_avp{code = Code, vendor_id = Vendor} = Avp <- Avps,
            not (Code =:= 1 andalso Vendor =:= undefined)
        ],
        #diameter_packet{bin = Wire} = diameter_codec:encode(
            opendsc_s6a_r19, [Header | MalformedAvps]
        ),
        ok = gen_tcp:send(Socket, Wire),
        {ok, #diameter_packet{msg = Answer}} =
            opendsc_test_peer:recv(Socket, 5000, opendsc_s6a_r19),
        ?assertEqual([5005], opendsc_s6a_r19:'#get-'('Result-Code', Answer)),
        [Failed] = opendsc_s6a_r19:'#get-'('Failed-AVP', Answer),
        ?assertMatch(
            [#diameter_avp{code = 1}],
            opendsc_s6a_r19:'#get-'('AVP', Failed)
        ),
        ?assertEqual(0, opendsc_test_hss_counter:count())
    after
        gen_tcp:close(Socket)
    end.

duplicate_coalesces_and_replays(_Config) ->
    ok = opendsc_test_hss_counter:reset(),
    ok = application:set_env(opendsc_test_hss, delay_ms, 250),
    try
        with_client(fun(Client) ->
            Packet1 = request_packet('ULR', 316, <<"001010000000001">>, 700, 701, false),
            #diameter_packet{header = Header} = Packet1,
            Packet2 = Packet1#diameter_packet{
                header = Header#diameter_header{
                    hop_by_hop_id = 702, is_retransmitted = true
                }
            },
            Parent = self(),
            _First = spawn(fun() -> Parent ! {first, send_request(Client, Packet1)} end),
            await_counter(1, 100),
            _Second = spawn(fun() -> Parent ! {second, send_request(Client, Packet2)} end),
            Packet3 = Packet1#diameter_packet{
                header = Header#diameter_header{hop_by_hop_id = 703}
            },
            _Third = spawn(fun() -> Parent ! {third, send_request(Client, Packet3)} end),
            #diameter_packet{msg = ['ULA' | Answer1]} = receive_answer(first),
            #diameter_packet{msg = ['ULA' | Answer2]} = receive_answer(second),
            #diameter_packet{msg = ['ULA' | Answer3]} = receive_answer(third),
            ?assertEqual(Answer1, Answer2),
            ?assertEqual(Answer1, Answer3),
            ?assertEqual(1, opendsc_test_hss_counter:count()),
            Packet4 = Packet1#diameter_packet{
                header = Header#diameter_header{
                    hop_by_hop_id = 704, is_retransmitted = true
                }
            },
            #diameter_packet{msg = ['ULA' | Answer4]} = send_request(Client, Packet4),
            ?assertEqual(Answer1, Answer4),
            ?assertEqual(1, opendsc_test_hss_counter:count())
        end),
        ok = opendsc:stop(),
        ok = opendsc:start(),
        with_client(fun(Client) ->
            Packet = request_packet('ULR', 316, <<"001010000000001">>, 705, 701, false),
            #diameter_packet{msg = ['ULA' | _]} = send_request(Client, Packet),
            ?assertEqual(2, opendsc_test_hss_counter:count())
        end)
    after
        _ = application:unset_env(opendsc_test_hss, delay_ms)
    end.

duplicate_window_expires(_Config) ->
    ok = opendsc_test_hss_counter:reset(),
    with_client(fun(Client) ->
        Packet = request_packet('ULR', 316, <<"001010000000001">>, 710, 711, false),
        #diameter_packet{} = send_request(Client, Packet),
        timer:sleep(120),
        #diameter_packet{} = send_request(Client, Packet),
        ?assertEqual(2, opendsc_test_hss_counter:count())
    end).

duplicate_handling_disabled(_Config) ->
    ok = opendsc_test_hss_counter:reset(),
    ok = application:set_env(opendsc_test_hss, delay_ms, 200),
    try
        with_client(fun(Client) ->
            Packet = request_packet('ULR', 316, <<"001010000000001">>, 720, 721, false),
            #diameter_packet{header = Header} = Packet,
            Retransmission = Packet#diameter_packet{
                header = Header#diameter_header{
                    hop_by_hop_id = 722, is_retransmitted = true
                }
            },
            Parent = self(),
            _First = spawn(fun() -> Parent ! {first, send_request(Client, Packet)} end),
            await_counter(1, 100),
            _Second =
                spawn(fun() -> Parent ! {second, send_request(Client, Retransmission)} end),
            _ = receive_answer(first),
            _ = receive_answer(second),
            ?assertEqual(2, opendsc_test_hss_counter:count())
        end)
    after
        _ = application:unset_env(opendsc_test_hss, delay_ms)
    end.

backend_originated_clr(_Config) ->
    with_log_capture(fun() ->
        with_client(fun(_Client) ->
            {ok, ['CLA' | Answer]} = opendsc_test_hss:cancel_location(
                <<"hss.example.net">>,
                [
                    'CLR'
                    | #{
                        'Session-Id' => <<"hss.example.net;clr-1">>,
                        'Destination-Host' => <<"mme.example.net">>,
                        'Destination-Realm' => <<"example.net">>,
                        'Auth-Session-State' => 1,
                        'User-Name' => <<"001010000000001">>,
                        'Cancellation-Type' => 0
                    }
                ],
                []
            ),
            ?assertEqual(2001, single(maps:get('Result-Code', Answer))),
            ?assertEqual(<<"mme.example.net">>, maps:get('Origin-Host', Answer)),
            Event = receive_backend_event(<<"backend.request.sent">>),
            ?assertEqual(
                nomatch,
                binary:match(term_to_binary(Event), <<"001010000000001">>)
            )
        end)
    end).

backend_originated_same_identity_selection(_Config) ->
    with_client(fun(_Client) ->
        {ok, ['CLA' | Answer]} = opendsc_test_hss:cancel_location(
            <<"hss.example.net">>,
            ['CLR' | clr_avps()],
            []
        ),
        ?assertEqual(2001, single(maps:get('Result-Code', Answer))),
        ?assertEqual(<<"mme.example.net">>, maps:get('Origin-Host', Answer))
    end).

backend_originated_validation(_Config) ->
    Message = ['CLR' | clr_avps()],
    ?assertEqual(
        {error, unsupported_application},
        opendsc:request(<<"hss.example.net">>, diameter, 'CLR', Message, [])
    ),
    ?assertEqual(
        {error, unsupported_command},
        opendsc:request(<<"hss.example.net">>, s6a, 'DWR', ['DWR' | #{}], [])
    ),
    ?assertEqual(
        {error, unsupported_application},
        opendsc:request(<<"unknown.example.net">>, s6a, 'CLR', Message, [])
    ),
    ?assertEqual(
        {error, invalid_options},
        opendsc:request(<<"hss.example.net">>, s6a, 'CLR', Message, [{timeout, 1}])
    ),
    ?assertEqual(
        {error, invalid_request},
        opendsc:request(hss, s6a, 'CLR', Message, [])
    ).

backend_originated_timeout(_Config) ->
    ok = application:set_env(opendsc_test_peer, delay_ms, 250),
    try
        with_client(fun(_Client) ->
            ?assertEqual(
                {error, timeout},
                opendsc_test_hss:cancel_location(
                    <<"hss.example.net">>,
                    ['CLR' | clr_avps()],
                    [{timeout, 100}]
                )
            )
        end)
    after
        _ = application:unset_env(opendsc_test_peer, delay_ms)
    end.

backend_originated_no_route(_Config) ->
    with_client(fun(_Client) ->
        ?assertEqual(
            {error, {route_rejected, 3003, unknown_realm}},
            opendsc_test_hss:cancel_location(
                <<"hss.example.net">>,
                [
                    'CLR'
                    | (clr_avps())#{
                        'Destination-Host' => <<"unknown.example.net">>
                    }
                ],
                []
            )
        )
    end).

generic_application_delivery(_Config) ->
    with_application_client(test_backend, opendsc_backend_test, 424242, fun(Service) ->
        Request = [
            'TST-Request'
            | #{
                'Session-Id' => <<"mme.example.net;generic-1">>,
                'Origin-Host' => <<"mme.example.net">>,
                'Origin-Realm' => <<"example.net">>,
                'Destination-Realm' => <<"example.net">>
            }
        ],
        #diameter_packet{msg = ['TST-Answer' | Answer]} =
            case diameter:call(Service, test_backend, Request, [{timeout, 5000}]) of
                #diameter_packet{} = Packet -> Packet;
                {error, Reason} -> ct:fail({generic_application_call_failed, Reason})
            end,
        ?assertEqual(2001, maps:get('Result-Code', Answer)),
        ?assertEqual(<<"hss.example.net">>, maps:get('Origin-Host', Answer)),
        {ok, ['TST-Answer' | OutboundAnswer]} = opendsc:request(
            <<"hss.example.net">>,
            test_backend,
            'TST-Request',
            [
                'TST-Request'
                | #{
                    'Session-Id' => <<"hss.example.net;generic-outbound-1">>,
                    'Destination-Realm' => <<"example.net">>
                }
            ],
            []
        ),
        ?assertEqual(2001, maps:get('Result-Code', OutboundAnswer)),
        ?assertEqual(<<"mme.example.net">>, maps:get('Origin-Host', OutboundAnswer))
    end).

backend_failure_returns_unable_to_comply(_Config) ->
    ok = opendsc_test_hss_counter:reset(),
    ok = application:set_env(opendsc_test_hss, crash, true),
    try
        with_log_capture(fun() ->
            with_client(fun(Client) ->
                #diameter_packet{msg = [_AnswerName | Answer], avps = Avps} =
                    call(Client, 'ULR', 316, <<"001010000000001">>),
                ?assertEqual(5012, single(maps:get('Result-Code', Answer))),
                assert_no_doic_avps(Avps),
                ?assertEqual(1, opendsc_test_hss_counter:count()),
                Event = receive_backend_event(<<"backend.failed">>),
                ?assertEqual(
                    nomatch,
                    binary:match(term_to_binary(Event), <<"001010000000001">>)
                )
            end)
        end)
    after
        _ = application:unset_env(opendsc_test_hss, crash)
    end.

assert_no_doic_avps(Avps) ->
    ?assertEqual([], [
        Code
     || Avp <- Avps,
        #diameter_avp{code = Code, vendor_id = undefined} <- [opendsc_routing:header(Avp)],
        lists:member(Code, [621, 622, 623, 624, 625, 626, 627, 648, 649])
    ]).

backend_deadline_returns_too_busy(_Config) ->
    ok = opendsc_test_hss_counter:reset(),
    ok = application:set_env(opendsc_test_hss, delay_ms, 250),
    try
        with_log_capture(fun() ->
            with_client(fun(Client) ->
                #diameter_packet{msg = [_AnswerName | Answer]} =
                    call(Client, 'ULR', 316, <<"001010000000001">>),
                ?assertEqual(3004, single(maps:get('Result-Code', Answer))),
                ?assertEqual(1, opendsc_test_hss_counter:count()),
                Event = receive_backend_event(<<"backend.deadline_exceeded">>),
                ?assertEqual(
                    nomatch,
                    binary:match(term_to_binary(Event), <<"001010000000001">>)
                )
            end)
        end)
    after
        _ = application:unset_env(opendsc_test_hss, delay_ms)
    end.

backend_health_alarm_raises_at_threshold(_Config) ->
    ok = opendsc_test_hss_counter:reset(),
    ok = application:set_env(opendsc_test_hss, crash, true),
    try
        with_client(fun(Client) ->
            lists:foreach(
                fun(Index) ->
                    Packet = request_packet(
                        'ULR',
                        316,
                        <<"001010000000001">>,
                        800 + Index,
                        900 + Index,
                        false
                    ),
                    #diameter_packet{msg = [_AnswerName | Answer]} = send_request(Client, Packet),
                    ?assertEqual(5012, single(maps:get('Result-Code', Answer)))
                end,
                lists:seq(1, 5)
            ),
            ?assertEqual(5, opendsc_test_hss_counter:count()),
            ?assert(
                lists:any(
                    fun
                        (#{key := {backend_failing, {backend, <<"test-hss">>}}}) -> true;
                        (_) -> false
                    end,
                    opendsc_alarm:active()
                )
            )
        end)
    after
        _ = application:unset_env(opendsc_test_hss, crash)
    end.

backend_health_uses_configured_threshold(_Config) ->
    ok = opendsc_test_hss_counter:reset(),
    ok = application:set_env(opendsc_test_hss, crash, true),
    try
        with_client(fun(Client) ->
            lists:foreach(
                fun(Index) ->
                    Packet = request_packet(
                        'ULR',
                        316,
                        <<"001010000000001">>,
                        950 + Index,
                        1050 + Index,
                        false
                    ),
                    #diameter_packet{msg = [_AnswerName | Answer]} = send_request(Client, Packet),
                    ?assertEqual(5012, single(maps:get('Result-Code', Answer)))
                end,
                lists:seq(1, 2)
            ),
            ?assertEqual(2, opendsc_test_hss_counter:count()),
            ?assert(
                lists:any(
                    fun
                        (#{key := {backend_failing, {backend, <<"test-hss">>}}}) -> true;
                        (_) -> false
                    end,
                    opendsc_alarm:active()
                )
            )
        end)
    after
        _ = application:unset_env(opendsc_test_hss, crash)
    end.

backend_events_are_payload_free(_Config) ->
    with_log_capture(fun() ->
        with_client(fun(Client) ->
            #diameter_packet{} = call(Client, 'ULR', 316, <<"001010000000001">>),
            Events = receive_backend_events(2, []),
            Names = [maps:get(<<"event">>, Event) || Event <- Events],
            ?assertEqual(
                [<<"backend.request.delivered">>, <<"backend.answered">>],
                Names
            ),
            Details = [maps:get(<<"details">>, Event) || Event <- Events],
            TraceIds = [maps:get(<<"trace_id">>, Detail) || Detail <- Details],
            SpanIds = [maps:get(<<"span_id">>, Detail) || Detail <- Details],
            ?assertEqual(1, length(lists:usort(TraceIds))),
            ?assert(
                lists:all(
                    fun(Id) -> re:run(Id, <<"^[0-9a-f]{32}$">>, [{capture, none}]) =:= match end,
                    TraceIds
                )
            ),
            ?assert(
                lists:all(
                    fun(Id) -> re:run(Id, <<"^[0-9a-f]{16}$">>, [{capture, none}]) =:= match end,
                    SpanIds
                )
            ),
            lists:foreach(
                fun(Event) ->
                    EncodedEvent = term_to_binary(Event),
                    ?assertEqual(
                        nomatch,
                        binary:match(EncodedEvent, <<"001010000000001">>)
                    ),
                    ?assertEqual(
                        nomatch,
                        binary:match(EncodedEvent, <<"synthetic-private-session-marker">>)
                    ),
                    ?assertEqual(
                        nomatch,
                        binary:match(EncodedEvent, <<"synthetic-private-subscriber-marker">>)
                    ),
                    ?assertEqual(
                        nomatch,
                        binary:match(EncodedEvent, <<"opaque-private-marker">>)
                    )
                end,
                Events
            )
        end)
    end).

backend_exported_spans_are_private(_Config) ->
    with_exporter(capture, fun() ->
        discard_previous_spans(),
        with_log_capture(fun() ->
            with_client(fun(Client) ->
                #diameter_packet{msg = ['ULA' | Answer]} =
                    call(Client, 'ULR', 316, <<"001010000000001">>),
                ?assertEqual(2001, single(maps:get('Result-Code', Answer))),
                Events = receive_backend_events(2, []),
                [EventTraceId] = lists:usort([
                    binary_to_integer(maps:get(<<"trace_id">>, maps:get(<<"details">>, Event)), 16)
                 || Event <- Events
                ]),
                ok = otel_tracer_provider:force_flush(opendsc_trace_provider),
                Spans = receive_spans_for_trace(EventTraceId, 5, []),
                Names = [Span#span.name || Span <- Spans],
                ?assertEqual(
                    lists:sort([
                        <<"opendsc.request">>,
                        <<"opendsc.validation">>,
                        <<"opendsc.route">>,
                        <<"opendsc.screening">>,
                        <<"opendsc.backend">>
                    ]),
                    lists:sort(Names)
                ),
                [TraceId] = lists:usort([Span#span.trace_id || Span <- Spans]),
                [Root] = [Span || Span <- Spans, Span#span.name =:= <<"opendsc.request">>],
                [Validation] = [Span || Span <- Spans, Span#span.name =:= <<"opendsc.validation">>],
                [Route] = [Span || Span <- Spans, Span#span.name =:= <<"opendsc.route">>],
                [Screening] = [Span || Span <- Spans, Span#span.name =:= <<"opendsc.screening">>],
                [BackendSpan] = [Span || Span <- Spans, Span#span.name =:= <<"opendsc.backend">>],
                ?assertEqual(Root#span.span_id, Validation#span.parent_span_id),
                ?assertEqual(Root#span.span_id, Route#span.parent_span_id),
                ?assertEqual(Route#span.span_id, Screening#span.parent_span_id),
                ?assertEqual(Route#span.span_id, BackendSpan#span.parent_span_id),
                lists:foreach(
                    fun(Event) ->
                        Detail = maps:get(<<"details">>, Event),
                        ?assertEqual(
                            TraceId, binary_to_integer(maps:get(<<"trace_id">>, Detail), 16)
                        ),
                        ?assertEqual(
                            BackendSpan#span.span_id,
                            binary_to_integer(maps:get(<<"span_id">>, Detail), 16)
                        )
                    end,
                    Events
                ),
                lists:foreach(
                    fun(Secret) ->
                        ?assertEqual(nomatch, binary:match(term_to_binary(Spans), Secret))
                    end,
                    [
                        <<"001010000000001">>,
                        <<"synthetic-private-session-marker">>,
                        <<"synthetic-private-subscriber-marker">>,
                        <<"opaque-private-marker">>
                    ]
                )
            end)
        end)
    end).

failed_export_preserves_backend_answer(_Config) ->
    with_exporter(fail, fun() ->
        ok = opendsc_test_hss_counter:reset(),
        with_client(fun(Client) ->
            #diameter_packet{msg = ['ULA' | First]} =
                call(Client, 'ULR', 316, <<"001010000000001">>),
            ?assertEqual(2001, single(maps:get('Result-Code', First))),
            ok = otel_tracer_provider:force_flush(opendsc_trace_provider),
            receive
                export_failed -> ok
            after 7000 ->
                ct:fail(export_failure_not_observed)
            end,
            #diameter_packet{msg = ['ULA' | Second]} =
                send_request(
                    Client, request_packet('ULR', 316, <<"001010000000001">>, 1234, 1235, false)
                ),
            ?assertEqual(2001, single(maps:get('Result-Code', Second))),
            ?assertEqual(2, opendsc_test_hss_counter:count())
        end)
    end).

unavailable_otlp_collector_preserves_backend_answer(_Config) ->
    {ok, Listener} = gen_tcp:listen(0, [{ip, {127, 0, 0, 1}}, {active, false}]),
    try
        {ok, {{127, 0, 0, 1}, Port}} = inet:sockname(Listener),
        Endpoint = "https://127.0.0.1:" ++ integer_to_list(Port) ++ "/v1/traces",
        ok = otel_batch_processor:set_exporter(opendsc_trace_provider, opendsc_trace_exporter, #{
            protocol => http_protobuf,
            endpoints => [Endpoint],
            headers => [{"authorization", "synthetic-token"}]
        }),
        try
            ok = opendsc_test_hss_counter:reset(),
            with_log_capture(fun() ->
                with_client(fun(Client) ->
                    #diameter_packet{msg = ['ULA' | First]} =
                        call(Client, 'ULR', 316, <<"001010000000001">>),
                    ?assertEqual(2001, single(maps:get('Result-Code', First))),
                    ok = otel_tracer_provider:force_flush(opendsc_trace_provider),
                    {ok, Connection} = gen_tcp:accept(Listener, 7000),
                    ok = gen_tcp:close(Connection),
                    Diagnostic = receive_export_failure(),
                    Encoded = term_to_binary(Diagnostic),
                    ?assertEqual(nomatch, binary:match(Encoded, <<"synthetic-token">>)),
                    ?assertEqual(nomatch, binary:match(Encoded, list_to_binary(Endpoint))),
                    #diameter_packet{msg = ['ULA' | Second]} =
                        send_request(
                            Client,
                            request_packet('ULR', 316, <<"001010000000001">>, 1236, 1237, false)
                        ),
                    ?assertEqual(2001, single(maps:get('Result-Code', Second))),
                    ?assertEqual(2, opendsc_test_hss_counter:count())
                end)
            end)
        after
            ok = otel_batch_processor:set_exporter(
                opendsc_trace_provider, opendsc_trace_test_exporter, disabled
            )
        end
    after
        ok = gen_tcp:close(Listener)
    end.

receive_export_failure() ->
    receive
        {json_log, Bytes} ->
            Event = json:decode(Bytes),
            case
                {
                    maps:get(<<"event">>, Event, undefined),
                    maps:get(<<"reason">>, Event, #{})
                }
            of
                {<<"diameter.integration.error">>, #{<<"category">> := <<"export_failed">>}} ->
                    Event;
                _ ->
                    receive_export_failure()
            end
    after 7000 ->
        ct:fail(export_failure_diagnostic_missing)
    end.

with_exporter(Mode, Fun) ->
    ok = otel_batch_processor:set_exporter(
        opendsc_trace_provider, opendsc_trace_test_exporter, {Mode, self()}
    ),
    try
        Fun()
    after
        ok = otel_batch_processor:set_exporter(
            opendsc_trace_provider, opendsc_trace_test_exporter, disabled
        )
    end.

receive_spans_for_trace(_TraceId, 0, Acc) ->
    lists:reverse(Acc);
receive_spans_for_trace(TraceId, Count, Acc) ->
    receive
        {exported_span, Span} ->
            case Span#span.trace_id =:= TraceId of
                true -> receive_spans_for_trace(TraceId, Count - 1, [Span | Acc]);
                false -> receive_spans_for_trace(TraceId, Count, Acc)
            end
    after 7000 ->
        ct:fail({exported_spans_missing_for_trace, TraceId, Count})
    end.

discard_previous_spans() ->
    ok = otel_tracer_provider:force_flush(opendsc_trace_provider),
    receive
        {exported_span, _Span} -> discard_previous_spans()
    after 0 ->
        ok
    end.

tracing_export_setup_failure_preserves_backend_answer(_Config) ->
    ok = opendsc_test_hss_counter:reset(),
    with_client(fun(Client) ->
        #diameter_packet{msg = ['ULA' | Answer]} =
            call(Client, 'ULR', 316, <<"001010000000001">>),
        ?assertEqual(2001, single(maps:get('Result-Code', Answer))),
        ?assertEqual(1, opendsc_test_hss_counter:count())
    end).

backend_duplicate_events(_Config) ->
    ok = opendsc_test_hss_counter:reset(),
    ok = application:set_env(opendsc_test_hss, delay_ms, 250),
    try
        with_log_capture(fun() ->
            with_client(fun(Client) ->
                First = request_packet('ULR', 316, <<"001010000000001">>, 910, 911, false),
                #diameter_packet{header = Header} = First,
                Duplicate = First#diameter_packet{
                    header = Header#diameter_header{
                        hop_by_hop_id = 912, is_retransmitted = true
                    }
                },
                Parent = self(),
                _First = spawn(fun() -> Parent ! {first, send_request(Client, First)} end),
                await_counter(1, 100),
                _Second =
                    spawn(fun() -> Parent ! {second, send_request(Client, Duplicate)} end),
                _ = receive_answer(first),
                _ = receive_answer(second),
                Replay = First#diameter_packet{
                    header = Header#diameter_header{hop_by_hop_id = 913}
                },
                _ = send_request(Client, Replay),
                ?assertEqual(1, opendsc_test_hss_counter:count()),
                Joined = receive_backend_event(<<"backend.duplicate.joined">>),
                Replayed = receive_backend_event(<<"backend.duplicate.replayed">>),
                ?assertEqual(
                    nomatch,
                    binary:match(term_to_binary([Joined, Replayed]), <<"001010000000001">>)
                )
            end)
        end)
    after
        _ = application:unset_env(opendsc_test_hss, delay_ms)
    end.

backend_store_full_event(_Config) ->
    ok = opendsc_test_hss_counter:reset(),
    Now = erlang:monotonic_time(millisecond),
    lists:foreach(
        fun(EndToEnd) ->
            {claimed, _Token} = opendsc_backend_store:claim(
                <<"mme.example.net">>,
                EndToEnd,
                self(),
                Now,
                60000
            )
        end,
        lists:seq(1, 10000)
    ),
    with_log_capture(fun() ->
        with_client(fun(Client) ->
            Packet = request_packet('ULR', 316, <<"001010000000001">>, 20001, 20001, false),
            #diameter_packet{msg = [_AnswerName | Answer]} = send_request(Client, Packet),
            ?assertEqual(3004, single(maps:get('Result-Code', Answer))),
            ?assertEqual(0, opendsc_test_hss_counter:count()),
            Event = receive_backend_event(<<"backend.duplicate.store_full">>),
            ?assertEqual(
                nomatch,
                binary:match(term_to_binary(Event), <<"001010000000001">>)
            )
        end)
    end).

clr_avps() ->
    #{
        'Session-Id' => <<"hss.example.net;clr-1">>,
        'Destination-Host' => <<"mme.example.net">>,
        'Destination-Realm' => <<"example.net">>,
        'Auth-Session-State' => 1,
        'User-Name' => <<"001010000000001">>,
        'Cancellation-Type' => 0
    }.

with_client(Fun) ->
    with_application_client(s6a, opendsc_s6a_r19, 16777251, Fun).

with_application_client(Alias, Dictionary, ApplicationId, Fun) ->
    Service = {?MODULE, make_ref()},
    true = diameter:subscribe(Service),
    ok = diameter:start_service(Service, [
        {'Origin-Host', <<"mme.example.net">>},
        {'Origin-Realm', <<"example.net">>},
        {'Vendor-Id', 10415},
        {'Product-Name', <<"OpenDSC test MME">>},
        {'Auth-Application-Id', [ApplicationId]},
        {restrict_connections, false},
        {decode_format, map},
        {string_decode, false},
        {application, [
            {alias, Alias},
            {dictionary, Dictionary},
            {module, opendsc_test_peer},
            {answer_errors, callback}
        ]}
    ]),
    Port = persistent_term:get({?MODULE, primary_port}),
    {ok, _} = diameter:add_transport(
        Service,
        {connect, [
            {transport_module, diameter_tcp},
            {transport_config, [{raddr, {127, 0, 0, 1}}, {rport, Port}, inet]},
            {connect_timer, 1000},
            {watchdog_timer, 6000},
            {capx_timeout, 2000}
        ]}
    ),
    try
        ok = await_connection(Service, 100),
        Fun(Service)
    after
        _ = diameter:stop_service(Service),
        _ = diameter:remove_transport(Service, true),
        _ = diameter:unsubscribe(Service)
    end.

await_connection(_Service, 0) ->
    ct:fail(client_connection_timeout);
await_connection(Service, Attempts) ->
    case diameter:service_info(Service, connections) of
        [_ | _] ->
            ok;
        _ ->
            timer:sleep(20),
            await_connection(Service, Attempts - 1)
    end.

await_peer_cea(Service) ->
    receive
        #diameter_event{
            service = Service,
            info = {up, _Ref, _Peer, _Config, #diameter_packet{avps = Avps}}
        } ->
            Avps;
        #diameter_event{service = Service} ->
            await_peer_cea(Service)
    after 1000 ->
        ct:fail(peer_cea_timeout)
    end.

call(Service, Command, CommandCode, UserName) ->
    call(Service, Command, CommandCode, UserName, <<"example.net">>).

call(Service, Command, CommandCode, UserName, OriginRealm) ->
    send_request(
        Service,
        request_packet(
            Command, CommandCode, UserName, CommandCode, CommandCode + 1, false, OriginRealm
        )
    ).

request_packet(Command, CommandCode, UserName, HopByHop, EndToEnd, IsRetransmitted) ->
    request_packet(
        Command, CommandCode, UserName, HopByHop, EndToEnd, IsRetransmitted, <<"example.net">>
    ).

request_packet(Command, CommandCode, UserName, HopByHop, EndToEnd, IsRetransmitted, OriginRealm) ->
    Packet =
        case Command of
            'ULR' ->
                opendsc_s6a_peer:matrix_request(
                    Command, <<"mme.example.net">>, HopByHop, EndToEnd, IsRetransmitted
                );
            'AIR' ->
                add_requested_auth_info(
                    opendsc_s6a_peer:request(
                        <<"mme.example.net">>, CommandCode, HopByHop, EndToEnd, IsRetransmitted
                    )
                )
        end,
    Avps = [
        case Avp of
            #diameter_avp{code = 1, vendor_id = undefined} ->
                Avp#diameter_avp{data = UserName, value = UserName};
            #diameter_avp{code = 296, vendor_id = undefined} ->
                Avp#diameter_avp{data = OriginRealm, value = OriginRealm};
            #diameter_avp{code = 283, vendor_id = undefined} ->
                Avp#diameter_avp{data = <<"example.net">>, value = <<"example.net">>};
            _ ->
                Avp
        end
     || Avp <- Packet#diameter_packet.avps
    ],
    Packet#diameter_packet{avps = Avps}.

send_request(Service, #diameter_packet{header = Header, avps = Avps}) ->
    Request = [Header | Avps],
    case diameter:call(Service, s6a, Request, [{timeout, 5000}]) of
        #diameter_packet{} = Answer -> Answer;
        {ok, #diameter_packet{} = Answer} -> Answer;
        {error, _} = Error -> ct:fail({diameter_call_failed, Error})
    end.

receive_answer(Tag) ->
    receive
        {Tag, #diameter_packet{} = Answer} -> Answer;
        {Tag, Other} -> ct:fail({unexpected_diameter_answer, Tag, Other})
    after 6000 ->
        ct:fail({diameter_answer_timeout, Tag})
    end.

await_counter(_Expected, 0) ->
    ct:fail(backend_invocation_timeout);
await_counter(Expected, Attempts) ->
    case opendsc_test_hss_counter:count() of
        Expected ->
            ok;
        _ ->
            timer:sleep(10),
            await_counter(Expected, Attempts - 1)
    end.

add_requested_auth_info(#diameter_packet{header = Header, avps = Avps} = Packet) ->
    {MemberCode, MemberFlags, MemberVendor} =
        opendsc_s6a_r19:avp_header('Number-Of-Requested-Vectors'),
    Member = #diameter_avp{
        code = MemberCode,
        vendor_id = MemberVendor,
        is_mandatory = MemberFlags band 64 =/= 0,
        data = <<1:32>>,
        name = 'Number-Of-Requested-Vectors',
        value = 1,
        type = 'Unsigned32'
    },
    #diameter_packet{bin = Encoded} = diameter_codec:encode(
        opendsc_s6a_r19, [Header | [Member]]
    ),
    <<_:20/binary, GroupData/binary>> = Encoded,
    {GroupCode, GroupFlags, GroupVendor} =
        opendsc_s6a_r19:avp_header('Requested-EUTRAN-Authentication-Info'),
    Group = #diameter_avp{
        code = GroupCode,
        vendor_id = GroupVendor,
        is_mandatory = GroupFlags band 64 =/= 0,
        data = GroupData,
        name = 'Requested-EUTRAN-Authentication-Info',
        value = [Member],
        type = 'Grouped'
    },
    Packet#diameter_packet{avps = Avps ++ [Group]}.

single([Value]) ->
    Value;
single(Value) ->
    Value.

setup(TestCase) ->
    _ = application:load(opendsc),
    PreviousOtlpSecret = os:getenv("OPENDSC_TEST_OTLP_TOKEN"),
    TestOtlpFailure = TestCase =:= tracing_export_setup_failure_preserves_backend_answer,
    case TestOtlpFailure of
        true -> true = os:unsetenv("OPENDSC_TEST_OTLP_TOKEN");
        false -> ok
    end,
    Root =
        "/tmp/opendsc-backend-" ++ binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(8))),
    ok = file:make_dir(Root),
    ok = file:change_mode(Root, 8#700),
    StateDir = filename:join(Root, "state"),
    ok = file:make_dir(StateDir),
    ok = file:change_mode(StateDir, 8#700),
    CaptureDir = filename:join(Root, "captures"),
    ok = file:make_dir(CaptureDir),
    ok = file:change_mode(CaptureDir, 8#700),
    PeersFile = filename:join(Root, "diameter.json"),
    Port = free_port(),
    persistent_term:put({?MODULE, primary_port}, Port),
    Address = <<"127.0.0.1">>,
    ApplicationId =
        case TestCase of
            generic_application_delivery -> 424242;
            _ -> 16777251
        end,
    Peer = #{
        <<"id">> => <<"mme">>,
        <<"diameter_host">> => <<"mme.example.net">>,
        <<"diameter_realm">> => <<"example.net">>,
        <<"direction">> => <<"inbound">>,
        <<"address">> => Address,
        <<"local_address">> => Address,
        <<"local_identity">> => <<"hss.example.net">>,
        <<"local_port">> => Port,
        <<"s6a_node_type">> => <<"mme">>
    },
    Backend = #{
        <<"id">> => <<"test-hss">>,
        <<"module">> =>
            case TestCase of
                generic_application_delivery -> <<"opendsc_backend_generic_fixture">>;
                _ -> <<"opendsc_test_hss">>
            end,
        <<"local_identity">> => <<"hss.example.net">>,
        <<"applications">> => [ApplicationId],
        <<"answer_timeout_ms">> =>
            case TestCase of
                backend_deadline_returns_too_busy -> 100;
                _ -> 1000
            end,
        <<"duplicate_handling">> => TestCase =/= duplicate_handling_disabled,
        <<"duplicate_window_ms">> =>
            case TestCase of
                duplicate_window_expires -> 100;
                _ -> 1000
            end,
        <<"alarm_raise_count">> =>
            case TestCase of
                backend_health_uses_configured_threshold -> 2;
                _ -> 5
            end,
        <<"alarm_clear_count">> =>
            case TestCase of
                backend_health_uses_configured_threshold -> 1;
                _ -> 2
            end
    },
    DecoyPeer = #{
        <<"id">> => <<"primary-identity-decoy">>,
        <<"diameter_host">> => <<"decoy.example.net">>,
        <<"diameter_realm">> => <<"example.net">>,
        <<"direction">> => <<"outbound">>,
        <<"address">> => Address,
        <<"local_address">> => Address,
        <<"local_port">> => 0,
        <<"port">> => free_port(),
        <<"local_identity">> => <<"opendsc.example.net">>
    },
    Peers =
        case TestCase of
            backend_originated_same_identity_selection -> [DecoyPeer, Peer];
            _ -> [Peer]
        end,
    RoutePeers =
        case TestCase of
            backend_originated_same_identity_selection ->
                [
                    #{<<"peer_id">> => <<"primary-identity-decoy">>},
                    #{<<"peer_id">> => <<"mme">>}
                ];
            _ ->
                [#{<<"peer_id">> => <<"mme">>}]
        end,
    PeerDocument = #{
        <<"schema_version">> => 1,
        <<"peers">> => Peers,
        <<"partners">> => [
            #{
                <<"id">> => <<"mme-partner">>,
                <<"peer_ids">> => [<<"mme">>],
                <<"inbound_origin_realms">> => [<<"example.net">>],
                <<"outbound_destination_realms">> => [
                    <<"example.net">>, <<"home.example.net">>
                ],
                <<"applications">> => [ApplicationId],
                <<"commands">> =>
                    case TestCase of
                        generic_application_delivery -> [6000];
                        _ -> [316, 317, 318]
                    end,
                <<"on_reject">> => #{
                    <<"action">> => <<"answer">>,
                    <<"result_code">> => 5003
                },
                <<"remove_avps">> => []
            }
        ],
        <<"roles">> => [],
        <<"backends">> => [Backend]
    },
    Document =
        case TestCase of
            backend_originated_no_route ->
                PeerDocument;
            _ ->
                PeerDocument#{
                    <<"default_route">> => #{
                        <<"action">> => <<"relay">>,
                        <<"peers">> => RoutePeers
                    }
                }
        end,
    ok = file:write_file(PeersFile, json:encode(Document)),
    ok = file:change_mode(PeersFile, 8#600),
    opendsc_config_test_support:install_environment(
        [
            {origin_host, <<"opendsc.example.net">>},
            {origin_realm, <<"example.net">>},
            {tcp_listeners, []},
            {diameter_file, PeersFile},
            {config_state_dir, StateDir},
            {capture_directory, CaptureDir},
            {capture_storage_quota_bytes, 1048576},
            {vendor_id, 10415},
            {tw_ms, 6000},
            {tc_ms, 1000},
            {capx_timeout_ms, 1000},
            {dpa_timeout_ms, 200}
        ] ++
            case TestOtlpFailure of
                true ->
                    [
                        {otlp_endpoint, <<"https://127.0.0.1:1/v1/traces">>},
                        {otlp_authorization_secret_ref, <<"OPENDSC_TEST_OTLP_TOKEN">>}
                    ];
                false ->
                    []
            end ++
            case TestCase of
                generic_application_delivery ->
                    [
                        {application_modules, #{
                            424242 => #{
                                alias => test_backend,
                                dictionary => opendsc_backend_test
                            }
                        }}
                    ];
                _ ->
                    []
            end
    ),
    #{
        root => Root,
        state_dir => StateDir,
        diameter_file => PeersFile,
        otlp_secret =>
            case TestOtlpFailure of
                true -> PreviousOtlpSecret;
                false -> unchanged
            end
    }.

cleanup(#{root := Root, otlp_secret := OtlpSecret}) ->
    persistent_term:erase({?MODULE, primary_port}),
    case OtlpSecret of
        unchanged -> ok;
        false -> true = os:unsetenv("OPENDSC_TEST_OTLP_TOKEN");
        Value -> true = os:putenv("OPENDSC_TEST_OTLP_TOKEN", Value)
    end,
    _ = file:del_dir_r(Root),
    _ = application:unset_env(opendsc, config_state_dir),
    _ = application:unset_env(opendsc, application_modules),
    ok.

stop_disk_context(undefined) ->
    ok;
stop_disk_context(Context) ->
    opendsc_alarm_disk_test_support:stop_ct_service(Context).

free_port() ->
    {ok, Socket} = gen_tcp:listen(0, [{ip, {127, 0, 0, 1}}, {active, false}]),
    {ok, {{127, 0, 0, 1}, Port}} = inet:sockname(Socket),
    ok = gen_tcp:close(Socket),
    Port.

test_build_base_dir() ->
    filename:dirname(
        filename:dirname(filename:dirname(filename:absname(code:lib_dir(opendsc))))
    ).

with_log_capture(Fun) ->
    OldPrimary = logger:get_primary_config(),
    ok = logger:set_primary_config(level, all),
    try
        ok = logger:add_handler(opendsc_backend_suite_capture, opendsc_capture_handler, #{
            level => all, config => #{owner => self()}
        }),
        try
            Fun()
        after
            ok = logger:remove_handler(opendsc_backend_suite_capture)
        end
    after
        ok = logger:set_primary_config(level, maps:get(level, OldPrimary))
    end.

receive_backend_events(0, Acc) ->
    lists:reverse(Acc);
receive_backend_events(Count, Acc) ->
    receive
        {json_log, Bytes} ->
            Event = json:decode(Bytes),
            case maps:get(<<"event">>, Event) of
                <<"backend.", _/binary>> -> receive_backend_events(Count - 1, [Event | Acc]);
                _ -> receive_backend_events(Count, Acc)
            end
    after 1000 ->
        ct:fail({backend_events_missing, Count})
    end.

receive_backend_event(Name) ->
    receive
        {json_log, Bytes} ->
            Event = json:decode(Bytes),
            case maps:get(<<"event">>, Event) of
                Name -> Event;
                _ -> receive_backend_event(Name)
            end
    after 1000 ->
        ct:fail({backend_event_missing, Name})
    end.

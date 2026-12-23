-module(opendsc_cx_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").
-include_lib("kernel/include/inet_sctp.hrl").

-export([all/0, init_per_suite/1, end_per_suite/1, init_per_testcase/2, end_per_testcase/2]).
-export([
    relay_registration/1,
    proxy_registration/1,
    denied_request_not_forwarded/1,
    malformed_request_not_forwarded/1,
    malformed_answer_rejected/1,
    generic_error_forwarded/1,
    shared_application_id_does_not_select_cx/1,
    known_realm_without_cx_route/1,
    unknown_realm_without_route/1,
    shared_application_id_route_miss_is_unchanged/1,
    late_malformed_answer_is_ignored/1,
    role_change_preserves_exchange/1,
    protocol_error_precedes_screening_discard/1,
    tcp_ingress_cannot_deliver_cx/1,
    tcp_egress_cannot_deliver_cx/1,
    shared_application_id_tcp_unchanged/1,
    uncorrelated_malformed_answer_is_ignored/1,
    malformed_answer_never_retries/1,
    bounded_timeout_retry/1,
    result_retry_preserves_clear_t/1,
    result_retry_preserves_incoming_t/1,
    relay_preserves_unknown_mandatory_avp/1,
    proxy_rejects_unknown_mandatory_avp/1,
    cx_failed_avp_log_omits_copied_marker/1,
    middleware_answers_all_pairs/1,
    middleware_rejects_before_invocation/1,
    middleware_originates_pushes/1,
    middleware_failure_maps_to_5012/1,
    middleware_timeout_result_depends_on_destination/1,
    middleware_store_full_mapping/1,
    middleware_duplicate_join_and_replay/1,
    middleware_failure_events_are_payload_free/1,
    live_cx_capture_masks_sctp_traffic/1,
    live_cx_unmasked_capture_is_audited_and_redacted/1,
    cx_route_and_screening_events_are_payload_free/1,
    cx_backend_alarm_raises_and_clears/1,
    cx_transit_warm_apply_and_rollback/1
]).

all() ->
    [
        relay_registration,
        proxy_registration,
        denied_request_not_forwarded,
        malformed_request_not_forwarded,
        malformed_answer_rejected,
        generic_error_forwarded,
        shared_application_id_does_not_select_cx,
        known_realm_without_cx_route,
        unknown_realm_without_route,
        shared_application_id_route_miss_is_unchanged,
        late_malformed_answer_is_ignored,
        role_change_preserves_exchange,
        protocol_error_precedes_screening_discard,
        tcp_ingress_cannot_deliver_cx,
        tcp_egress_cannot_deliver_cx,
        shared_application_id_tcp_unchanged,
        uncorrelated_malformed_answer_is_ignored,
        malformed_answer_never_retries,
        bounded_timeout_retry,
        result_retry_preserves_clear_t,
        result_retry_preserves_incoming_t,
        relay_preserves_unknown_mandatory_avp,
        proxy_rejects_unknown_mandatory_avp,
        cx_failed_avp_log_omits_copied_marker,
        middleware_answers_all_pairs,
        middleware_rejects_before_invocation,
        middleware_originates_pushes,
        middleware_failure_maps_to_5012,
        middleware_timeout_result_depends_on_destination,
        middleware_store_full_mapping,
        middleware_duplicate_join_and_replay,
        middleware_failure_events_are_payload_free,
        cx_transit_warm_apply_and_rollback
    ].

init_per_suite(Config) ->
    BuildBaseDir = test_build_base_dir(),
    Ebin = filename:join([
        BuildBaseDir, "test_cx_hss", "default", "lib", "opendsc_test_cx_hss", "ebin"
    ]),
    true = code:add_patha(Ebin),
    {ok, Started} = application:ensure_all_started(diameter),
    {ok, CxStarted} = application:ensure_all_started(opendsc_test_cx_hss),
    [{cx_hss_ebin, Ebin}, {cx_hss_started, CxStarted}, {diameter_started, Started} | Config].

end_per_suite(Config) ->
    lists:foreach(fun application:stop/1, lists:reverse(?config(cx_hss_started, Config))),
    true = code:del_path(?config(cx_hss_ebin, Config)),
    lists:foreach(fun application:stop/1, lists:reverse(?config(diameter_started, Config))),
    Config.

init_per_testcase(TestCase, Config) ->
    Disk =
        case os:type() of
            {unix, linux} -> opendsc_alarm_disk_test_support:start_ct_service();
            _ -> undefined
        end,
    {ok, Icscf} = opendsc_cx_peer:start(icscf, self()),
    {ok, Scscf} = opendsc_cx_peer:start(scscf, self()),
    {ok, Hss} = opendsc_cx_peer:start(hss, self()),
    Peers0 = #{icscf => Icscf, scscf => Scscf, hss => Hss},
    case TestCase of
        MiddlewareCase when
            MiddlewareCase =:= middleware_answers_all_pairs;
            MiddlewareCase =:= middleware_rejects_before_invocation;
            MiddlewareCase =:= middleware_originates_pushes;
            MiddlewareCase =:= middleware_failure_maps_to_5012;
            MiddlewareCase =:= middleware_timeout_result_depends_on_destination;
            MiddlewareCase =:= middleware_store_full_mapping;
            MiddlewareCase =:= middleware_duplicate_join_and_replay;
            MiddlewareCase =:= middleware_failure_events_are_payload_free;
            MiddlewareCase =:= cx_backend_alarm_raises_and_clears
        ->
            ok = opendsc_test_cx_hss_counter:reset();
        _ ->
            ok
    end,
    Peers =
        case TestCase of
            middleware_originates_pushes ->
                {ok, ListeningScscf} = opendsc_cx_peer:listen(Scscf),
                Peers0#{scscf => ListeningScscf};
            malformed_answer_never_retries ->
                {ok, OtherHss} = opendsc_cx_peer:start(hss, self()),
                Peers0#{hss_two => OtherHss};
            bounded_timeout_retry ->
                {ok, OtherHss} = opendsc_cx_peer:start(hss, self()),
                Peers0#{hss_two => OtherHss};
            result_retry_preserves_clear_t ->
                {ok, OtherHss} = opendsc_cx_peer:start(hss, self()),
                Peers0#{hss_two => OtherHss};
            result_retry_preserves_incoming_t ->
                {ok, OtherHss} = opendsc_cx_peer:start(hss, self()),
                Peers0#{hss_two => OtherHss};
            PushCase when
                PushCase =:= push_relay;
                PushCase =:= push_proxy;
                PushCase =:= unknown_push_target;
                PushCase =:= missing_push_host;
                PushCase =:= duplicate_push_host;
                PushCase =:= push_transit_relay;
                PushCase =:= push_transit_proxy;
                PushCase =:= push_transit_unauthorized;
                PushCase =:= push_transit_authorization_revoked;
                PushCase =:= push_transit_without_onward_route;
                PushCase =:= push_timeout_failover;
                PushCase =:= push_error_failover;
                PushCase =:= push_error_failover_preserves_incoming_t;
                PushCase =:= push_retry_authorization_revoked;
                PushCase =:= push_retry_transit_revoked;
                PushCase =:= push_error_exhaustion_preserves_first;
                PushCase =:= push_ingress_authorization_revoked;
                PushCase =:= push_transit_default_route;
                PushCase =:= push_timeout_without_alternate
            ->
                {ok, OtherScscf} = opendsc_cx_peer:start(scscf, self()),
                Peers0#{scscf_two => OtherScscf};
            _ ->
                Peers0
        end,
    Fixture = setup(TestCase, Peers, Disk),
    try
        ok = opendsc:start(),
        ok = opendsc_audit_test_support:start_owner(),
        Connected = maps:map(
            fun(Role, Peer) ->
                case {Role, TestCase} of
                    {icscf, uncorrelated_malformed_answer_is_ignored} ->
                        Peer;
                    {scscf, middleware_originates_pushes} ->
                        Peer;
                    _ ->
                        {ok, ConnectedPeer} = opendsc_cx_peer:connect_to(
                            Peer,
                            {127, 0, 0, 1},
                            maps:get(Role, maps:get(listeners, Fixture)),
                            peer_transport(Role, TestCase)
                        ),
                        ConnectedPeer
                end
            end,
            Peers
        ),
        [{cx_peers, Connected}, {cx_fixture, Fixture} | Config]
    catch
        Class:Reason:Stack ->
            stop_peers(Peers),
            _ = opendsc:stop(),
            cleanup(Fixture),
            stop_disk(Disk),
            erlang:raise(Class, Reason, Stack)
    end.

end_per_testcase(_, Config) ->
    ok = opendsc_diameter_cb:test_attempt(undefined),
    stop_peers(?config(cx_peers, Config)),
    ok = opendsc:stop(),
    Fixture = ?config(cx_fixture, Config),
    cleanup(Fixture),
    stop_disk(maps:get(disk, Fixture)),
    ok.

relay_registration(Config) ->
    registration(Config).

proxy_registration(Config) ->
    registration(Config).

denied_request_not_forwarded(Config) ->
    Peers = ?config(cx_peers, Config),
    Origin = maps:get(icscf, Peers),
    Hss = maps:get(hss, Peers),
    #diameter_packet{msg = ['UAA' | Answer], errors = []} =
        opendsc_cx_peer:call(Origin, 'UAR', maps:get(identity, Hss)),
    ?assertEqual([5003], maps:get('Result-Code', Answer)),
    ?assertEqual(0, opendsc_cx_peer:request_count(Hss)).

malformed_request_not_forwarded(Config) ->
    Peers = ?config(cx_peers, Config),
    Origin = maps:get(scscf, Peers),
    Hss = maps:get(hss, Peers),
    ['SAR' | Fields] = opendsc_cx_peer:request_message(Origin, 'SAR', maps:get(identity, Hss)),
    Request = ['SAR' | maps:without(['User-Name', 'Public-Identity'], Fields)],
    #diameter_packet{msg = ['SAA' | Answer], errors = []} = opendsc_cx_peer:call(Origin, Request),
    ?assertEqual([5005], maps:get('Result-Code', Answer)),
    [#{'AVP' := [#diameter_avp{code = 601, vendor_id = 10415}]}] =
        maps:get('Failed-AVP', Answer),
    ?assertEqual(0, opendsc_cx_peer:request_count(Hss)).

protocol_error_precedes_screening_discard(Config) ->
    malformed_request_not_forwarded(Config).

tcp_ingress_cannot_deliver_cx(Config) ->
    assert_cx_transport_rejected(Config).

tcp_egress_cannot_deliver_cx(Config) ->
    assert_cx_transport_rejected(Config).

uncorrelated_malformed_answer_is_ignored(Config) ->
    Peers = ?config(cx_peers, Config),
    Origin = maps:get(icscf, Peers),
    Port = maps:get(icscf, maps:get(listeners, ?config(cx_fixture, Config))),
    {ok, Socket} = gen_sctp:open(0, [binary, {active, false}, {ip, {127, 0, 0, 1}}]),
    try
        {ok, #sctp_assoc_change{assoc_id = Assoc}} =
            gen_sctp:connect(Socket, {127, 0, 0, 1}, Port, [], 2000),
        Cer = opendsc_test_peer:packet([
            'CER',
            {'Origin-Host', maps:get(identity, Origin)},
            {'Origin-Realm', <<"example.net">>},
            {'Host-IP-Address', [{127, 0, 0, 1}]},
            {'Vendor-Id', 10415},
            {'Product-Name', <<"OpenDSC synthetic unsolicited-answer peer">>},
            {'Auth-Application-Id', [16777216]}
        ]),
        ok = gen_sctp:send(Socket, Assoc, 0, Cer),
        {ok, {_, _, _, Cea}} = gen_sctp:recv(Socket, 2000),
        #diameter_packet{header = #diameter_header{cmd_code = 257, is_error = false}} =
            diameter_codec:decode(diameter_gen_base_rfc6733, Cea),
        Header = #diameter_header{
            version = 1,
            cmd_code = 303,
            application_id = 16777216,
            hop_by_hop_id = 987654321,
            end_to_end_id = 123456789,
            is_request = false,
            is_error = false,
            is_proxiable = true
        },
        Answer = #{
            'Session-Id' => maps:get(session_id, Origin),
            'Vendor-Specific-Application-Id' => #{
                'Vendor-Id' => 10415, 'Auth-Application-Id' => [16777216]
            },
            'Auth-Session-State' => 1,
            'Origin-Host' => maps:get(identity, Origin),
            'Origin-Realm' => <<"example.net">>,
            'Result-Code' => [5012]
        },
        #diameter_packet{bin = Valid} = diameter_codec:encode(
            opendsc_cx_r19, #diameter_packet{header = Header, msg = ['MAA' | Answer]}
        ),
        #diameter_packet{avps = Avps} = diameter_codec:decode(opendsc_cx_r19, Valid),
        #diameter_packet{bin = Wire} = diameter_codec:encode(
            opendsc_cx_r19,
            [
                Header
                | [
                    Entry
                 || Entry <- Avps, (opendsc_routing:header(Entry))#diameter_avp.code =/= 277
                ]
            ]
        ),
        ok = gen_sctp:send(Socket, Assoc, 0, Wire),
        ?assertEqual({error, timeout}, gen_sctp:recv(Socket, 250)),
        ?assertEqual(0, opendsc_cx_peer:request_count(maps:get(hss, Peers))),
        ?assertEqual(0, opendsc_cx_peer:request_count(maps:get(scscf, Peers)))
    after
        ok = gen_sctp:close(Socket)
    end.

shared_application_id_tcp_unchanged(Config) ->
    Peers = ?config(cx_peers, Config),
    Origin = maps:get(icscf, Peers),
    Hss = maps:get(hss, Peers),
    #diameter_packet{msg = ['UAA' | Answer], errors = []} =
        opendsc_cx_peer:call(Origin, 'UAR', maps:get(identity, Hss)),
    ?assertEqual([2001], maps:get('Result-Code', Answer)),
    ?assertEqual(1, opendsc_cx_peer:request_count(Hss)).

assert_cx_transport_rejected(Config) ->
    Peers = ?config(cx_peers, Config),
    Origin = maps:get(icscf, Peers),
    Hss = maps:get(hss, Peers),
    #diameter_packet{
        header = #diameter_header{is_error = true},
        msg = ['answer-message' | Answer],
        errors = []
    } = opendsc_cx_peer:call(Origin, 'UAR', maps:get(identity, Hss)),
    ?assertEqual(3002, maps:get('Result-Code', Answer)),
    ?assertEqual(0, opendsc_cx_peer:request_count(Hss)).

malformed_answer_rejected(Config) ->
    Peers = ?config(cx_peers, Config),
    Origin = maps:get(scscf, Peers),
    Hss = maps:get(hss, Peers),
    ok = opendsc_cx_peer:set_response(Hss, missing_session_state),
    #diameter_packet{msg = ['MAA' | Answer], errors = []} =
        opendsc_cx_peer:call(Origin, 'MAR', maps:get(identity, Hss)),
    ?assertEqual([5012], maps:get('Result-Code', Answer)),
    ?assertNot(maps:is_key('Failed-AVP', Answer)),
    ?assertEqual(1, opendsc_cx_peer:request_count(Hss)).

malformed_answer_never_retries(Config) ->
    Peers = ?config(cx_peers, Config),
    Origin = maps:get(scscf, Peers),
    Hss = maps:get(hss, Peers),
    OtherHss = maps:get(hss_two, Peers),
    ok = opendsc_cx_peer:set_response(Hss, missing_session_state),
    Request = realm_only_request(Origin, Hss),
    #diameter_packet{msg = ['MAA' | Answer], errors = []} =
        opendsc_cx_peer:call(Origin, Request),
    ?assertEqual([5012], maps:get('Result-Code', Answer)),
    ?assertNot(maps:is_key('Failed-AVP', Answer)),
    ?assertEqual(1, opendsc_cx_peer:request_count(Hss)),
    ?assertEqual(0, opendsc_cx_peer:request_count(OtherHss)).

bounded_timeout_retry(Config) ->
    Peers = ?config(cx_peers, Config),
    Origin = maps:get(scscf, Peers),
    Hss = maps:get(hss, Peers),
    OtherHss = maps:get(hss_two, Peers),
    ok = opendsc_cx_peer:delay_response(Hss, 250),
    Request = realm_only_request(Origin, Hss),
    #diameter_packet{msg = ['MAA' | Answer], errors = []} =
        opendsc_cx_peer:call(Origin, Request),
    ?assertEqual([2001], maps:get('Result-Code', Answer)),
    assert_retry_flags([false, true]),
    ?assertEqual(1, opendsc_cx_peer:request_count(Hss)),
    ?assertEqual(1, opendsc_cx_peer:request_count(OtherHss)).

result_retry_preserves_clear_t(Config) ->
    assert_result_retry_t(Config, false).

result_retry_preserves_incoming_t(Config) ->
    assert_result_retry_t(Config, true).

assert_result_retry_t(Config, IncomingT) ->
    Peers = ?config(cx_peers, Config),
    Origin = maps:get(scscf, Peers),
    Hss = maps:get(hss, Peers),
    OtherHss = maps:get(hss_two, Peers),
    ok = opendsc_cx_peer:set_response(Hss, protocol_error),
    Request0 = realm_only_request(Origin, Hss),
    Request =
        case IncomingT of
            false ->
                Request0;
            true ->
                #diameter_packet{bin = Bin} = diameter_codec:encode(opendsc_cx_r19, Request0),
                #diameter_packet{header = Header, avps = Avps} =
                    diameter_codec:decode(opendsc_cx_r19, Bin),
                [Header#diameter_header{is_retransmitted = true} | Avps]
        end,
    #diameter_packet{msg = ['MAA' | Answer], errors = []} =
        opendsc_cx_peer:call(Origin, Request),
    ?assertEqual([2001], maps:get('Result-Code', Answer)),
    assert_retry_flags([IncomingT, IncomingT]),
    ?assertEqual(1, opendsc_cx_peer:request_count(Hss)),
    ?assertEqual(1, opendsc_cx_peer:request_count(OtherHss)).

assert_retry_flags(Flags) ->
    lists:foreach(
        fun(Expected) ->
            receive
                {cx_peer_request, hss, #diameter_packet{header = Header}} ->
                    ?assertEqual(Expected, Header#diameter_header.is_retransmitted)
            after 1000 ->
                ct:fail(missing_retry_request)
            end
        end,
        Flags
    ).

realm_only_request(Origin, Hss) ->
    ['MAR' | Fields] = opendsc_cx_peer:request_message(Origin, 'MAR', maps:get(identity, Hss)),
    ['MAR' | Fields#{'Destination-Host' := []}].

relay_preserves_unknown_mandatory_avp(Config) ->
    Peers = ?config(cx_peers, Config),
    Origin = maps:get(icscf, Peers),
    Hss = maps:get(hss, Peers),
    Request = request_with_unknown_avp(Origin, Hss),
    #diameter_packet{msg = ['UAA' | Answer], errors = []} =
        opendsc_cx_peer:call(Origin, Request),
    ?assertEqual(1, opendsc_cx_peer:request_count(Hss)),
    ?assertEqual(maps:get(identity, Hss), maps:get('Origin-Host', Answer)),
    ?assertEqual([5001], maps:get('Result-Code', Answer)),
    receive
        {cx_peer_request, hss, #diameter_packet{avps = Avps}} ->
            ?assertMatch(
                [#diameter_avp{is_mandatory = true, data = <<"synthetic-extension">>}],
                [
                    A
                 || Entry <- Avps,
                    A <- [opendsc_routing:header(Entry)],
                    A#diameter_avp.code =:= 9999
                ]
            )
    after 1000 ->
        ct:fail(missing_hss_request)
    end.

proxy_rejects_unknown_mandatory_avp(Config) ->
    Peers = ?config(cx_peers, Config),
    Origin = maps:get(icscf, Peers),
    Hss = maps:get(hss, Peers),
    Request = request_with_unknown_avp(Origin, Hss),
    #diameter_packet{msg = ['UAA' | Answer], errors = []} =
        opendsc_cx_peer:call(Origin, Request),
    ?assertEqual([5001], maps:get('Result-Code', Answer)),
    ?assertEqual(0, opendsc_cx_peer:request_count(Hss)).

cx_failed_avp_log_omits_copied_marker(Config) ->
    Peers = ?config(cx_peers, Config),
    Origin = maps:get(icscf, Peers),
    Hss = maps:get(hss, Peers),
    Marker = <<"cx-failed-avp-copy-marker">>,
    with_cx_log_capture(fun() ->
        Request = request_with_unknown_avp(Origin, Hss, Marker),
        #diameter_packet{msg = ['UAA' | Answer], errors = []} =
            opendsc_cx_peer:call(Origin, Request),
        ?assertNotEqual(nomatch, binary:match(term_to_binary(Answer), Marker)),
        Logs = collect_cx_log_bytes([]),
        ?assert(
            lists:all(
                fun(Bytes) -> binary:match(Bytes, Marker) =:= nomatch end,
                Logs
            )
        )
    end).

request_with_unknown_avp(Origin, Hss) ->
    request_with_unknown_avp(Origin, Hss, <<"synthetic-extension">>).

request_with_unknown_avp(Origin, Hss, Marker) ->
    Message = opendsc_cx_peer:request_message(Origin, 'UAR', maps:get(identity, Hss)),
    #diameter_packet{bin = Bin} = diameter_codec:encode(opendsc_cx_r19, Message),
    #diameter_packet{header = Header, avps = Avps} = diameter_codec:decode(opendsc_cx_r19, Bin),
    Unknown = #diameter_avp{code = 9999, is_mandatory = true, data = Marker},
    [Header | [opendsc_routing:header(Entry) || Entry <- Avps] ++ [Unknown]].

generic_error_forwarded(Config) ->
    Peers = ?config(cx_peers, Config),
    Origin = maps:get(scscf, Peers),
    Hss = maps:get(hss, Peers),
    ok = opendsc_cx_peer:set_response(Hss, protocol_error),
    #diameter_packet{
        header = #diameter_header{is_error = true},
        msg = ['answer-message' | Answer],
        errors = []
    } = opendsc_cx_peer:call(Origin, 'MAR', maps:get(identity, Hss)),
    ?assertEqual(3002, maps:get('Result-Code', Answer)),
    ?assertEqual(1, opendsc_cx_peer:request_count(Hss)).

shared_application_id_does_not_select_cx(Config) ->
    Peers = ?config(cx_peers, Config),
    Origin = maps:get(scscf, Peers),
    Hss = maps:get(hss, Peers),
    ['SAR' | Fields] = opendsc_cx_peer:request_message(Origin, 'SAR', maps:get(identity, Hss)),
    Request = ['SAR' | maps:without(['User-Name', 'Public-Identity'], Fields)],
    #diameter_packet{msg = ['SAA' | Answer], errors = []} = opendsc_cx_peer:call(Origin, Request),
    ?assertEqual([2001], maps:get('Result-Code', Answer)),
    ?assertEqual(1, opendsc_cx_peer:request_count(Hss)).

known_realm_without_cx_route(Config) ->
    assert_route_miss(Config, <<"example.net">>, 3002).

unknown_realm_without_route(Config) ->
    assert_route_miss(Config, <<"unknown.example.net">>, 3003).

shared_application_id_route_miss_is_unchanged(Config) ->
    assert_route_miss(Config, <<"example.net">>, 3003).

late_malformed_answer_is_ignored(Config) ->
    Peers = ?config(cx_peers, Config),
    Origin = maps:get(scscf, Peers),
    Hss = maps:get(hss, Peers),
    Parent = self(),
    ok = opendsc_cx_peer:set_response(Hss, missing_session_state),
    ok = opendsc_cx_peer:delay_response(Hss, 250),
    ok = opendsc_diameter_cb:test_attempt(fun(Tried, _Context) ->
        Parent ! {cx_attempt, Tried}
    end),
    #diameter_packet{msg = ['answer-message' | Answer]} =
        opendsc_cx_peer:call(Origin, 'MAR', maps:get(identity, Hss)),
    ?assertEqual(3002, maps:get('Result-Code', Answer)),
    receive
        {cx_attempt, []} -> ok
    after 1000 ->
        ct:fail(missing_initial_attempt)
    end,
    timer:sleep(350),
    receive
        {cx_attempt, Retried} -> ct:fail({unexpected_retry, Retried})
    after 50 ->
        ok
    end,
    ?assertEqual(1, opendsc_cx_peer:request_count(Hss)).

role_change_preserves_exchange(Config) ->
    Peers = ?config(cx_peers, Config),
    Origin = maps:get(icscf, Peers),
    Hss = maps:get(hss, Peers),
    Parent = self(),
    ok = opendsc_diameter_cb:test_attempt(fun(_, Context) ->
        Parent ! {cx_selected_role, maps:get(role, Context)}
    end),
    assert_role_exchange(Origin, Hss, relay),
    {ok, Snapshot} = opendsc_config:snapshot(),
    File = filename:join(maps:get(root, ?config(cx_fixture, Config)), "diameter.json"),
    {ok, Bytes} = file:read_file(File),
    Document = json:decode(Bytes),
    [Role] = maps:get(<<"roles">>, Document),
    Candidate = Document#{<<"roles">> := [Role#{<<"role">> := <<"proxy">>}]},
    ?assertMatch(
        {ok, #{outcome := applied}},
        opendsc_audit_test_support:apply(maps:get(version, Snapshot), Candidate)
    ),
    assert_role_exchange(Origin, Hss, proxy),
    ?assertEqual(2, opendsc_cx_peer:request_count(Hss)).

assert_role_exchange(Origin, Hss, ExpectedRole) ->
    #diameter_packet{msg = ['UAA' | Answer], errors = []} =
        opendsc_cx_peer:call(Origin, 'UAR', maps:get(identity, Hss)),
    ?assertEqual([2001], maps:get('Result-Code', Answer)),
    receive
        {cx_selected_role, ExpectedRole} -> ok
    after 1000 ->
        ct:fail({missing_selected_role, ExpectedRole})
    end.

assert_route_miss(Config, Realm, Expected) ->
    Peers = ?config(cx_peers, Config),
    Origin = maps:get(icscf, Peers),
    Hss = maps:get(hss, Peers),
    ['UAR' | Fields] = opendsc_cx_peer:request_message(Origin, 'UAR', maps:get(identity, Hss)),
    Request = ['UAR' | Fields#{'Destination-Realm' := Realm, 'Destination-Host' := []}],
    #diameter_packet{
        header = #diameter_header{is_error = true},
        msg = ['answer-message' | Answer],
        errors = []
    } = opendsc_cx_peer:call(Origin, Request),
    ?assertEqual(Expected, maps:get('Result-Code', Answer)),
    ?assertEqual(0, opendsc_cx_peer:request_count(Hss)).

registration(Config) ->
    Peers = ?config(cx_peers, Config),
    Icscf = maps:get(icscf, Peers),
    Scscf = maps:get(scscf, Peers),
    Hss = maps:get(hss, Peers),
    Destination = maps:get(identity, Hss),
    ExpectedRole = maps:get(role, ?config(cx_fixture, Config)),
    Parent = self(),
    ok = opendsc_diameter_cb:test_attempt(fun(_, Context) ->
        Parent ! {cx_selected_role, maps:get(role, Context)}
    end),
    lists:foreach(
        fun({Peer, Request, Answer}) ->
            #diameter_packet{
                header =
                    #diameter_header{
                        application_id = 16777216, is_request = false, is_error = false
                    } = AnswerHeader,
                msg = [Answer | Fields],
                errors = []
            } = opendsc_cx_peer:call(Peer, Request, Destination),
            ?assertEqual(maps:get(session_id, Peer), maps:get('Session-Id', Fields)),
            ?assertEqual([2001], maps:get('Result-Code', Fields)),
            receive
                {cx_peer_request, hss, #diameter_packet{
                    header = RequestHeader, msg = [Request | RequestFields]
                }} ->
                    ?assertEqual(
                        RequestHeader#diameter_header.end_to_end_id,
                        AnswerHeader#diameter_header.end_to_end_id
                    ),
                    ?assertEqual(maps:get(session_id, Peer), maps:get('Session-Id', RequestFields))
            after 1000 ->
                ct:fail({missing_hss_request, Request})
            end,
            receive
                {cx_selected_role, ExpectedRole} -> ok
            after 1000 ->
                ct:fail({missing_selected_role, ExpectedRole})
            end
        end,
        [
            {Scscf, 'UAR', 'UAA'},
            {Scscf, 'MAR', 'MAA'},
            {Scscf, 'UAR', 'UAA'},
            {Scscf, 'SAR', 'SAA'},
            {Icscf, 'LIR', 'LIA'}
        ]
    ),
    ?assertEqual(5, opendsc_cx_peer:request_count(Hss)),
    ?assertEqual(0, opendsc_cx_peer:request_count(Scscf)),
    ?assertEqual(0, opendsc_cx_peer:request_count(Icscf)).

middleware_answers_all_pairs(Config) ->
    Peers = ?config(cx_peers, Config),
    Icscf = maps:get(icscf, Peers),
    Scscf = maps:get(scscf, Peers),
    lists:foreach(
        fun({Peer, Command, ExpectedAnswer}) ->
            Request = opendsc_cx_peer:request_message(Peer, Command, <<"hss.example.net">>),
            #diameter_packet{msg = [ExpectedAnswer | Answer], errors = []} =
                opendsc_cx_peer:call(Peer, Request),
            ?assertEqual([2001], maps:get('Result-Code', Answer)),
            ?assertEqual(maps:get(session_id, Peer), maps:get('Session-Id', Answer)),
            ?assertEqual(<<"hss.example.net">>, maps:get('Origin-Host', Answer))
        end,
        [
            {Icscf, 'UAR', 'UAA'},
            {Scscf, 'SAR', 'SAA'},
            {Icscf, 'LIR', 'LIA'},
            {Scscf, 'MAR', 'MAA'}
        ]
    ),
    ?assertEqual(4, opendsc_test_cx_hss_counter:count()),
    ?assertEqual(0, opendsc_cx_peer:request_count(maps:get(hss, Peers))).

middleware_rejects_before_invocation(Config) ->
    Peer = maps:get(icscf, ?config(cx_peers, Config)),
    Request = opendsc_cx_peer:request_message(Peer, 'UAR', <<"hss.example.net">>),
    #diameter_packet{msg = ['UAA' | Answer], errors = []} =
        opendsc_cx_peer:call(Peer, Request),
    ?assertEqual([5003], maps:get('Result-Code', Answer)),
    ?assertEqual(0, opendsc_test_cx_hss_counter:count()).

middleware_originates_pushes(Config) ->
    Peers = ?config(cx_peers, Config),
    Hss = maps:get(hss, Peers),
    Scscf = maps:get(scscf, Peers),
    ['RTR' | UnauthorizedFields] =
        opendsc_cx_peer:request_message(Hss, 'RTR', <<"forbidden-scscf.example.net">>),
    ?assertMatch(
        {error, _},
        opendsc_test_cx_hss:push_rtr(
            <<"hss.example.net">>, UnauthorizedFields, [{timeout, 5000}]
        )
    ),
    ?assertEqual(0, opendsc_cx_peer:request_count(Scscf)),
    ?assertEqual(
        {error, invalid_message},
        opendsc_test_cx_hss:push_rtr(
            <<"hss.example.net">>,
            maps:remove('Destination-Host', UnauthorizedFields),
            [{timeout, 5000}]
        )
    ),
    ['PPR' | ProfileFields] =
        opendsc_cx_peer:request_message(Hss, 'PPR', maps:get(identity, Scscf)),
    ?assertEqual(
        {error, invalid_message},
        opendsc_test_cx_hss:push_ppr(
            <<"hss.example.net">>,
            maps:remove('User-Data', ProfileFields),
            [{timeout, 5000}]
        )
    ),
    ?assertEqual(0, opendsc_cx_peer:request_count(Scscf)),
    lists:foreach(
        fun({Command, ExpectedAnswer, PushFun}) ->
            [Command | Fields] =
                opendsc_cx_peer:request_message(Hss, Command, maps:get(identity, Scscf)),
            {ok, [ExpectedAnswer | Answer]} = PushFun(
                <<"hss.example.net">>, Fields, [{timeout, 5000}]
            ),
            ?assertEqual([2001], maps:get('Result-Code', Answer)),
            receive
                {cx_peer_request, scscf, #diameter_packet{
                    msg = [Command | SentAvps]
                }} ->
                    ?assertEqual(maps:get(identity, Scscf), maps:get('Destination-Host', SentAvps))
            after 1000 ->
                ct:fail({missing_backend_originated_request, Command})
            end
        end,
        [
            {'RTR', 'RTA', fun opendsc_test_cx_hss:push_rtr/3},
            {'PPR', 'PPA', fun opendsc_test_cx_hss:push_ppr/3}
        ]
    ),
    ?assertEqual(2, opendsc_cx_peer:request_count(Scscf)),
    ?assertEqual(0, opendsc_cx_peer:request_count(Hss)),
    ?assertEqual(0, opendsc_cx_peer:request_count(maps:get(icscf, Peers))).

middleware_failure_maps_to_5012(Config) ->
    Peer = maps:get(icscf, ?config(cx_peers, Config)),
    Request = opendsc_cx_peer:request_message(Peer, 'UAR', <<"hss.example.net">>),
    try
        ok = application:set_env(opendsc_test_cx_hss, outcome, invalid),
        #diameter_packet{msg = ['UAA' | InvalidAnswer], errors = []} =
            opendsc_cx_peer:call(Peer, Request),
        ?assertEqual([5012], maps:get('Result-Code', InvalidAnswer)),
        _ = application:unset_env(opendsc_test_cx_hss, outcome),
        ok = application:set_env(opendsc_test_cx_hss, crash, true),
        #diameter_packet{msg = ['UAA' | CrashAnswer], errors = []} =
            opendsc_cx_peer:call(Peer, Request),
        ?assertEqual([5012], maps:get('Result-Code', CrashAnswer))
    after
        _ = application:unset_env(opendsc_test_cx_hss, outcome),
        _ = application:unset_env(opendsc_test_cx_hss, crash)
    end,
    ?assertEqual(2, opendsc_test_cx_hss_counter:count()).

middleware_timeout_result_depends_on_destination(Config) ->
    Peer = maps:get(icscf, ?config(cx_peers, Config)),
    Named = opendsc_cx_peer:request_message(Peer, 'UAR', <<"hss.example.net">>),
    RealmOnly = ['UAR' | maps:remove('Destination-Host', tl(Named))],
    ok = application:set_env(opendsc_test_cx_hss, delay_ms, 300),
    try
        lists:foreach(
            fun({Request, ExpectedError, ExpectedName, ExpectedCode}) ->
                #diameter_packet{
                    header = #diameter_header{is_error = ExpectedError},
                    msg = [ExpectedName | Answer],
                    errors = []
                } = opendsc_cx_peer:call(Peer, Request),
                ?assert(lists:member(maps:get('Result-Code', Answer), [ExpectedCode, [ExpectedCode]]))
            end,
            [{Named, true, 'answer-message', 3004}, {RealmOnly, false, 'UAA', 5012}]
        )
    after
        _ = application:unset_env(opendsc_test_cx_hss, delay_ms)
    end,
    timer:sleep(350),
    ?assertEqual(2, opendsc_test_cx_hss_counter:count()).

middleware_store_full_mapping(Config) ->
    Peer = maps:get(icscf, ?config(cx_peers, Config)),
    OriginHost = maps:get(identity, Peer),
    Now = erlang:monotonic_time(millisecond),
    lists:foreach(
        fun(EndToEnd) ->
            {claimed, _Token} = opendsc_backend_store:claim(
                OriginHost, EndToEnd, self(), Now, 60000
            )
        end,
        lists:seq(1, 10000)
    ),
    Named = opendsc_cx_peer:request_message(Peer, 'UAR', <<"hss.example.net">>),
    RealmOnly = ['UAR' | maps:remove('Destination-Host', tl(Named))],
    lists:foreach(
        fun({Request, ExpectedError, ExpectedName, ExpectedCode}) ->
            #diameter_packet{
                header = #diameter_header{is_error = ExpectedError},
                msg = [ExpectedName | Answer],
                errors = []
            } = opendsc_cx_peer:call(Peer, Request),
            ?assert(
                lists:member(maps:get('Result-Code', Answer), [ExpectedCode, [ExpectedCode]])
            )
        end,
        [
            {Named, true, 'answer-message', 3004},
            {RealmOnly, false, 'UAA', 5012}
        ]
    ),
    ?assertEqual(0, opendsc_test_cx_hss_counter:count()).

middleware_duplicate_join_and_replay(Config) ->
    Peer = maps:get(icscf, ?config(cx_peers, Config)),
    ok = application:set_env(opendsc_test_cx_hss, delay_ms, 250),
    Request = opendsc_cx_peer:request_message(Peer, 'UAR', <<"hss.example.net">>),
    FirstPacket = cx_backend_packet(Request, 16#C018, 16#C019),
    SecondPacket = cx_backend_packet(Request, 16#C01A, 16#C019),
    ReplayPacket = cx_backend_packet(Request, 16#C01B, 16#C019),
    Parent = self(),
    try
        _First = spawn(fun() ->
            Result =
                try opendsc_cx_peer:call(Peer, FirstPacket) of
                    Answer -> Answer
                catch
                    Class:Reason -> {error, {Class, Reason}}
                end,
            Parent ! {first_cx, Result}
        end),
        ok = await_cx_backend_count(1, 100),
        _Second =
            spawn(fun() -> Parent ! {second_cx, opendsc_cx_peer:call(Peer, SecondPacket)} end),
        First = receive_cx_backend_answer(first_cx),
        Second = receive_cx_backend_answer(second_cx),
        ?assertEqual(First#diameter_packet.msg, Second#diameter_packet.msg),
        ?assertEqual(1, opendsc_test_cx_hss_counter:count()),
        #diameter_packet{} = Replay = opendsc_cx_peer:call(Peer, ReplayPacket),
        ?assertEqual(First#diameter_packet.msg, Replay#diameter_packet.msg),
        ?assertEqual(1, opendsc_test_cx_hss_counter:count())
    after
        _ = application:unset_env(opendsc_test_cx_hss, delay_ms)
    end.

middleware_failure_events_are_payload_free(Config) ->
    Peer = maps:get(icscf, ?config(cx_peers, Config)),
    PrivateIdentity = maps:get(private_identity, Peer),
    PublicIdentity = maps:get(public_identity, Peer),
    with_cx_log_capture(fun() ->
        Request = opendsc_cx_peer:request_message(Peer, 'UAR', <<"hss.example.net">>),
        ok = application:set_env(opendsc_test_cx_hss, outcome, invalid),
        #diameter_packet{} = opendsc_cx_peer:call(Peer, Request),
        _ = application:unset_env(opendsc_test_cx_hss, outcome),
        ok = application:set_env(opendsc_test_cx_hss, crash, true),
        #diameter_packet{} = opendsc_cx_peer:call(Peer, Request),
        _ = application:unset_env(opendsc_test_cx_hss, crash),
        ['MAR' | MarFields] =
            opendsc_cx_peer:request_message(Peer, 'MAR', <<"hss.example.net">>),
        AuthItem = maps:get('SIP-Auth-Data-Item', MarFields),
        MarkedAuthItem = AuthItem#{'SIP-Authenticate' => [<<"cx-auth-material-marker">>]},
        MarkedFields = MarFields#{
            'Session-Id' => <<"cx-profile-marker">>,
            'SIP-Auth-Data-Item' => MarkedAuthItem
        },
        ok = application:set_env(opendsc_test_cx_hss, outcome, invalid),
        #diameter_packet{} = opendsc_cx_peer:call(Peer, ['MAR' | MarkedFields]),
        _ = application:unset_env(opendsc_test_cx_hss, outcome),
        Events = receive_cx_backend_events(6, []),
        lists:foreach(
            fun(Event) ->
                Encoded = term_to_binary(Event),
                ?assertEqual(nomatch, binary:match(Encoded, PrivateIdentity)),
                ?assertEqual(nomatch, binary:match(Encoded, PublicIdentity)),
                ?assertEqual(nomatch, binary:match(Encoded, <<"cx-profile-marker">>)),
                ?assertEqual(nomatch, binary:match(Encoded, <<"cx-auth-material-marker">>))
            end,
            Events
        )
    end).

cx_route_and_screening_events_are_payload_free(Config) ->
    Peers = ?config(cx_peers, Config),
    Icscf = maps:get(icscf, Peers),
    Scscf = maps:get(scscf, Peers),
    Hss = maps:get(hss, Peers),
    PrivateIdentity = maps:get(private_identity, Icscf),
    PublicIdentity = maps:get(public_identity, Icscf),
    AuthMarker = <<"cx-config-auth-marker">>,
    with_cx_log_capture(fun() ->
        ['MAR' | ScreeningFields0] =
            opendsc_cx_peer:request_message(Icscf, 'MAR', maps:get(identity, Hss)),
        AuthItem = maps:get('SIP-Auth-Data-Item', ScreeningFields0),
        ScreeningFields = ScreeningFields0#{
            'SIP-Auth-Data-Item' => AuthItem#{'SIP-Authenticate' => [AuthMarker]}
        },
        #diameter_packet{msg = ['MAA' | ScreeningAnswer], errors = []} =
            opendsc_cx_peer:call(Icscf, ['MAR' | ScreeningFields]),
        ?assertEqual([5003], maps:get('Result-Code', ScreeningAnswer)),
        ['UAR' | RouteFields0] =
            opendsc_cx_peer:request_message(Scscf, 'UAR', maps:get(identity, Hss)),
        RouteFields =
            (maps:remove('Destination-Host', RouteFields0))#{
                'Destination-Realm' => <<"unrouted.example.net">>
            },
        #diameter_packet{} =
            opendsc_cx_peer:call(Scscf, ['UAR' | RouteFields]),
        Logs = collect_cx_log_bytes([]),
        Events = [maps:get(<<"event">>, json:decode(Bytes)) || Bytes <- Logs],
        ?assert(lists:member(<<"diameter.screening.rejected">>, Events)),
        ?assert(lists:member(<<"diameter.routing.rejected">>, Events)),
        Encoded = iolist_to_binary(Logs),
        lists:foreach(
            fun(Marker) -> ?assertEqual(nomatch, binary:match(Encoded, Marker)) end,
            [
                PrivateIdentity,
                PublicIdentity,
                AuthMarker,
                <<"synthetic-ha1">>,
                <<"synthetic-profile">>
            ]
        )
    end),
    ?assertEqual(0, opendsc_cx_peer:request_count(Hss)).

cx_backend_alarm_raises_and_clears(Config) ->
    Peer = maps:get(icscf, ?config(cx_peers, Config)),
    Request = opendsc_cx_peer:request_message(Peer, 'UAR', <<"hss.example.net">>),
    try
        ok = application:set_env(opendsc_test_cx_hss, crash, true),
        lists:foreach(
            fun(_) ->
                #diameter_packet{msg = ['UAA' | Answer], errors = []} =
                    opendsc_cx_peer:call(Peer, Request),
                ?assertEqual([5012], maps:get('Result-Code', Answer))
            end,
            [1, 2]
        ),
        ?assert(cx_backend_alarm_active()),
        _ = application:unset_env(opendsc_test_cx_hss, crash),
        #diameter_packet{msg = ['UAA' | _]} = opendsc_cx_peer:call(Peer, Request),
        timer:sleep(1200),
        ?assertNot(cx_backend_alarm_active()),
        ?assertEqual(3, opendsc_test_cx_hss_counter:count())
    after
        _ = application:unset_env(opendsc_test_cx_hss, crash)
    end.

cx_backend_alarm_active() ->
    lists:any(
        fun
            (#{key := {backend_failing, {backend, <<"cx-test-hss">>}}}) -> true;
            (_) -> false
        end,
        necto_alarm:active()
    ).

collect_cx_log_bytes(Acc) ->
    receive
        {json_log, Bytes} -> collect_cx_log_bytes([Bytes | Acc])
    after 200 ->
        lists:reverse(Acc)
    end.

collect_cx_metrics(Acc) ->
    receive
        {cx_metric, Event, Measurements, Metadata} ->
            collect_cx_metrics([{Event, Measurements, Metadata} | Acc])
    after 200 ->
        lists:reverse(Acc)
    end.

discard_cx_trace_spans() ->
    receive
        {exported_span, _Span} -> discard_cx_trace_spans()
    after 0 ->
        ok
    end.

collect_cx_trace_spans(Acc) ->
    receive
        {exported_span, Span} -> collect_cx_trace_spans([Span | Acc])
    after 200 ->
        lists:reverse(Acc)
    end.

live_cx_capture_masks_sctp_traffic(Config) ->
    Peers = ?config(cx_peers, Config),
    Origin = maps:get(icscf, Peers),
    Hss = maps:get(hss, Peers),
    Fixture = ?config(cx_fixture, Config),
    PrivateIdentity = maps:get(private_identity, Origin),
    PublicIdentity = maps:get(public_identity, Origin),
    Handler = {?MODULE, make_ref()},
    TelemetryEvents = [
        [opendsc, diameter, request],
        [opendsc, diameter, answer],
        [opendsc, routing, forwarded]
    ],
    ok = telemetry:attach_many(
        Handler,
        TelemetryEvents,
        fun(Event, Measurements, Metadata, Owner) ->
            Owner ! {cx_metric, Event, Measurements, Metadata}
        end,
        self()
    ),
    ok = otel_batch_processor:set_exporter(
        opendsc_trace_provider, opendsc_trace_test_exporter, {capture, self()}
    ),
    try
        discard_cx_trace_spans(),
        {ok, Started} =
            opendsc_capture:start_capture(<<"hss">>, <<"operator-a">>, masked, 10000),
        Request = opendsc_cx_peer:request_message(Origin, 'MAR', maps:get(identity, Hss)),
        #diameter_packet{msg = ['MAA' | Answer], errors = []} =
            opendsc_cx_peer:call(Origin, Request),
        ?assertNotEqual(nomatch, binary:match(term_to_binary(Answer), <<"synthetic-ha1">>)),
        CaptureId = maps:get(capture_id, Started),
        ?assertMatch(
            {ok, #{state := stopped}},
            opendsc_capture:stop_capture(CaptureId, <<"operator-a">>, false)
        ),
        CapturePath = filename:join([
            maps:get(root, Fixture),
            "captures",
            binary_to_list(<<"capture-", CaptureId/binary, ".pcapng">>)
        ]),
        {ok, Capture} = file:read_file(CapturePath),
        ?assert(byte_size(Capture) > byte_size(necto_diameter_capture_pcapng:header())),
        CapturedPackets = decode_captured_diameter(Capture),
        ?assertMatch(
            [
                #diameter_packet{
                    header = #diameter_header{
                        application_id = 16777216, cmd_code = 303, is_request = false
                    },
                    errors = []
                }
            ],
            CapturedPackets
        ),
        lists:foreach(
            fun(Marker) -> ?assertEqual(nomatch, binary:match(Capture, Marker)) end,
            [PrivateIdentity, PublicIdentity, <<"synthetic-ha1">>, <<"SIP Digest">>]
        ),
        Metrics = collect_cx_metrics([]),
        ?assertNotEqual([], Metrics),
        lists:foreach(
            fun({Event, Measurements, Metadata}) ->
                Encoded = term_to_binary({Event, Measurements, Metadata}),
                ?assertEqual(nomatch, binary:match(Encoded, PrivateIdentity)),
                ?assertEqual(nomatch, binary:match(Encoded, PublicIdentity)),
                ?assertEqual(nomatch, binary:match(Encoded, <<"synthetic-ha1">>)),
                ?assert(
                    lists:all(
                        fun({Key, Value}) ->
                            lists:member(Key, [peer_id, application, command, result_code_class]) andalso
                                bounded_metric_label(Value)
                        end,
                        maps:to_list(Metadata)
                    )
                )
            end,
            Metrics
        ),
        ok = otel_tracer_provider:force_flush(opendsc_trace_provider),
        Spans = collect_cx_trace_spans([]),
        ?assertNotEqual([], Spans),
        EncodedSpans = term_to_binary(Spans),
        ?assertNotEqual(nomatch, binary:match(EncodedSpans, <<"opendsc.request">>)),
        lists:foreach(
            fun(Marker) -> ?assertEqual(nomatch, binary:match(EncodedSpans, Marker)) end,
            [PrivateIdentity, PublicIdentity, <<"synthetic-ha1">>]
        )
        ,
        {ok, Expiring} =
            opendsc_capture:start_capture(<<"hss">>, <<"operator-a">>, masked, 3000),
        #diameter_packet{msg = ['MAA' | ExpiringAnswer], errors = []} =
            opendsc_cx_peer:call(Origin, Request),
        ?assertNotEqual(
            nomatch, binary:match(term_to_binary(ExpiringAnswer), <<"synthetic-ha1">>)
        ),
        await_capture_expiry(erlang:monotonic_time(millisecond) + 5000),
        ExpiringId = maps:get(capture_id, Expiring),
        ExpiringPath = filename:join([
            maps:get(root, Fixture),
            "captures",
            binary_to_list(<<"capture-", ExpiringId/binary, ".pcapng">>)
        ]),
        {ok, ExpiringCapture} = file:read_file(ExpiringPath),
        ?assert(byte_size(ExpiringCapture) > byte_size(necto_diameter_capture_pcapng:header())),
        ?assertMatch(
            [
                #diameter_packet{
                    header = #diameter_header{
                        application_id = 16777216, cmd_code = 303, is_request = false
                    },
                    errors = []
                }
            ],
            decode_captured_diameter(ExpiringCapture)
        ),
        lists:foreach(
            fun(Marker) -> ?assertEqual(nomatch, binary:match(ExpiringCapture, Marker)) end,
            [PrivateIdentity, PublicIdentity, <<"synthetic-ha1">>, <<"SIP Digest">>]
        ),
        MetadataPath = filename:rootname(ExpiringPath, ".pcapng") ++ ".meta",
        {ok, MetadataBin} = file:read_file(MetadataPath),
        {ok, #{state := stopped, expires_at_ms := Expiry}} =
            safe_capture_metadata(MetadataBin),
        ?assert(Expiry =< erlang:system_time(millisecond)),
        {ok, MarCapture} = opendsc_capture:start_capture(
            <<"icscf">>, <<"operator-a">>, masked, 10000
        ),
        #diameter_packet{msg = ['MAA' | MarAnswer], errors = []} =
            opendsc_cx_peer:call(Origin, Request),
        ?assertNotEqual(nomatch, binary:match(term_to_binary(MarAnswer), <<"synthetic-ha1">>)),
        MarCaptureId = maps:get(capture_id, MarCapture),
        ?assertMatch(
            {ok, #{state := stopped}},
            opendsc_capture:stop_capture(MarCaptureId, <<"operator-a">>, false)
        ),
        MarCapturePath = filename:join([
            maps:get(root, Fixture),
            "captures",
            binary_to_list(<<"capture-", MarCaptureId/binary, ".pcapng">>)
        ]),
        {ok, MarCaptureData} = file:read_file(MarCapturePath),
        CapturedCxExchange = decode_captured_diameter(MarCaptureData),
        ?assert(lists:all(fun is_decoded_mar_maa/1, CapturedCxExchange)),
        ?assertEqual(
            [false, true],
            lists:sort([
                Header#diameter_header.is_request
             || #diameter_packet{header = Header} <- CapturedCxExchange
            ])
        ),
        lists:foreach(
            fun(Marker) -> ?assertEqual(nomatch, binary:match(MarCaptureData, Marker)) end,
            [PrivateIdentity, PublicIdentity, <<"synthetic-ha1">>, <<"SIP Digest">>]
        )
    after
        ok = otel_batch_processor:set_exporter(
            opendsc_trace_provider, opendsc_trace_test_exporter, disabled
        ),
        ok = telemetry:detach(Handler)
    end.

live_cx_unmasked_capture_is_audited_and_redacted(Config) ->
    Peers = ?config(cx_peers, Config),
    Origin = maps:get(icscf, Peers),
    Hss = maps:get(hss, Peers),
    Fixture = ?config(cx_fixture, Config),
    PrivateIdentity = maps:get(private_identity, Origin),
    PublicIdentity = maps:get(public_identity, Origin),
    Handler = {?MODULE, make_ref()},
    TelemetryEvents = [
        [opendsc, diameter, request],
        [opendsc, diameter, answer],
        [opendsc, routing, forwarded]
    ],
    ok = telemetry:attach_many(
        Handler,
        TelemetryEvents,
        fun(Event, Measurements, Metadata, Owner) ->
            Owner ! {cx_metric, Event, Measurements, Metadata}
        end,
        self()
    ),
    ok = otel_batch_processor:set_exporter(
        opendsc_trace_provider, opendsc_trace_test_exporter, {capture, self()}
    ),
    AuditOrder = atomics:new(2, []),
    Parent = self(),
    Write = fun
        (<<"audit.intent">>, _, _) ->
            atomics:put(AuditOrder, 1, 1),
            Parent ! audit_intent_written,
            ok;
        (<<"audit.outcome">>, _, _) ->
            atomics:put(AuditOrder, 2, 1),
            Parent ! audit_outcome_written,
            ok
    end,
    {ok, AuditPid} = necto_audit:start_link_test(Write),
    Context = #{
        actor_id => <<"administrator">>,
        actor_role => administrator,
        operation => <<"startCapture">>,
        version => 1
    },
    try
        discard_cx_trace_spans(),
        with_cx_log_capture(fun() ->
            {audited, {ok, Started}, _OperationId} = necto_audit:execute_test(
                AuditPid,
                Context,
                fun() ->
                    ?assertEqual(1, atomics:get(AuditOrder, 1)),
                    case opendsc_capture:start_capture(
                        <<"hss">>, <<"administrator">>, unmasked_subscriber_ids, 1500
                    ) of
                        {ok, Capture} ->
                            {{ok, Capture}, success, 1};
                        {error, _} = Error ->
                            {Error, failed, 1}
                    end
                end,
                5000
            ),
            Request = opendsc_cx_peer:request_message(Origin, 'MAR', maps:get(identity, Hss)),
            #diameter_packet{msg = ['MAA' | MarAnswer], errors = []} =
                opendsc_cx_peer:call(Origin, Request),
            ?assertNotEqual(nomatch, binary:match(term_to_binary(MarAnswer), <<"synthetic-ha1">>)),
            SarRequest = opendsc_cx_peer:request_message(Origin, 'SAR', maps:get(identity, Hss)),
            #diameter_packet{msg = ['SAA' | SarAnswer], errors = []} =
                opendsc_cx_peer:call(Origin, SarRequest),
            ?assertNotEqual(
                nomatch, binary:match(term_to_binary(SarAnswer), <<"synthetic-profile">>)
            ),
            await_capture_expiry(erlang:monotonic_time(millisecond) + 5000),
            CaptureId = maps:get(capture_id, Started),
            CapturePath = filename:join([
                maps:get(root, Fixture),
                "captures",
                binary_to_list(<<"capture-", CaptureId/binary, ".pcapng">>)
            ]),
            {ok, Capture} = file:read_file(CapturePath),
            CapturedPackets = decode_captured_diameter(Capture),
            ?assert(lists:any(fun is_decoded_mar_maa/1, CapturedPackets)),
            ?assert(
                lists:any(
                    fun(#diameter_packet{header = #diameter_header{cmd_code = 301}}) -> true;
                        (_) -> false
                    end,
                    CapturedPackets
                )
            ),
            ?assertNotEqual(nomatch, binary:match(Capture, PrivateIdentity)),
            ?assertNotEqual(nomatch, binary:match(Capture, PublicIdentity)),
            lists:foreach(
                fun(Marker) -> ?assertEqual(nomatch, binary:match(Capture, Marker)) end,
                [<<"synthetic-ha1">>, <<"SIP Digest">>, <<"synthetic-profile">>]
            ),
            MetadataPath = filename:rootname(CapturePath, ".pcapng") ++ ".meta",
            {ok, MetadataBin} = file:read_file(MetadataPath),
            {ok, #{
                state := stopped,
                masking_mode := unmasked_subscriber_ids,
                expires_at_ms := Expiry
            }} = safe_capture_metadata(MetadataBin),
            ?assert(Expiry =< erlang:system_time(millisecond)),
            ?assertEqual(1, atomics:get(AuditOrder, 1)),
            ?assertEqual(1, atomics:get(AuditOrder, 2)),
            receive audit_intent_written -> ok after 0 -> ct:fail(missing_audit_intent) end,
            receive audit_outcome_written -> ok after 0 -> ct:fail(missing_audit_outcome) end,
            Logs = collect_cx_log_bytes([]),
            EncodedLogs = iolist_to_binary(Logs),
            lists:foreach(
                fun(Marker) -> ?assertEqual(nomatch, binary:match(EncodedLogs, Marker)) end,
                [PrivateIdentity, PublicIdentity, <<"synthetic-ha1">>, <<"synthetic-profile">>]
            )
        end),
        Metrics = collect_cx_metrics([]),
        ?assertNotEqual([], Metrics),
        lists:foreach(
            fun({Event, Measurements, Metadata}) ->
                Encoded = term_to_binary({Event, Measurements, Metadata}),
                lists:foreach(
                    fun(Marker) -> ?assertEqual(nomatch, binary:match(Encoded, Marker)) end,
                    [
                        PrivateIdentity,
                        PublicIdentity,
                        <<"synthetic-ha1">>,
                        <<"synthetic-profile">>
                    ]
                ),
                ?assert(
                    lists:all(
                        fun({Key, Value}) ->
                            lists:member(
                                Key, [peer_id, application, command, result_code_class]
                            ) andalso bounded_metric_label(Value)
                        end,
                        maps:to_list(Metadata)
                    )
                )
            end,
            Metrics
        ),
        ok = otel_tracer_provider:force_flush(opendsc_trace_provider),
        Spans = collect_cx_trace_spans([]),
        ?assertNotEqual([], Spans),
        EncodedSpans = term_to_binary(Spans),
        ?assertNotEqual(nomatch, binary:match(EncodedSpans, <<"opendsc.request">>)),
        lists:foreach(
            fun(Marker) -> ?assertEqual(nomatch, binary:match(EncodedSpans, Marker)) end,
            [PrivateIdentity, PublicIdentity, <<"synthetic-ha1">>, <<"synthetic-profile">>]
        )
    after
        case opendsc_capture:status() of
            {ok, #{capture_id := ActiveCaptureId}} ->
                _ = opendsc_capture:stop_capture(
                    ActiveCaptureId, <<"administrator">>, true
                );
            _ ->
                ok
        end,
        ok = otel_batch_processor:set_exporter(
            opendsc_trace_provider, opendsc_trace_test_exporter, disabled
        ),
        ok = telemetry:detach(Handler),
        ok = gen_server:stop(AuditPid)
    end.

cx_transit_warm_apply_and_rollback(Config) ->
    {ok, Before} = opendsc_config:snapshot(),
    Version0 = maps:get(version, Before),
    Revisions0 = maps:get(peer_revisions, Before),
    Revision0 = maps:get(<<"scscf">>, Revisions0),
    File = filename:join(maps:get(root, ?config(cx_fixture, Config)), "diameter.json"),
    {ok, Bytes} = file:read_file(File),
    Document = json:decode(Bytes),
    Peers = [
        case maps:get(<<"id">>, Peer) of
            <<"scscf">> -> Peer#{<<"cx_transit">> => true};
            _ -> Peer
        end
     || Peer <- maps:get(<<"peers">>, Document)
    ],
    Candidate = Document#{<<"peers">> := Peers},
    {ok, #{outcome := applied, version := Version1}} =
        opendsc_audit_test_support:apply(Version0, Candidate),
    {ok, Applied} = opendsc_config:snapshot(),
    ?assertEqual(Version1, maps:get(version, Applied)),
    ?assertNotEqual(Revision0, maps:get(<<"scscf">>, maps:get(peer_revisions, Applied))),
    [AppliedPeer] = [
        Peer
     || Peer <- maps:get(peers, maps:get(operational, Applied)),
        maps:get(id, Peer) =:= <<"scscf">>
    ],
    ?assertEqual(true, maps:get(cx_transit, AppliedPeer)),
    ?assertMatch(
        {error, #{reason := {version_conflict, Version1}}},
        opendsc_audit_test_support:apply(Version0, Candidate)
    ),
    {ok, #{rollback_source := Version0}} =
        opendsc_audit_test_support:rollback(Version1, Version0),
    {ok, Restored} = opendsc_config:snapshot(),
    ?assertEqual(maps:get(operational, Before), maps:get(operational, Restored)),
    ?assertEqual(Restored, persistent_term:get({opendsc, config})),
    [RestoredPeer] = [
        Peer
     || Peer <- maps:get(peers, maps:get(operational, Restored)),
        maps:get(id, Peer) =:= <<"scscf">>
    ],
    ?assertEqual(false, maps:get(cx_transit, RestoredPeer, false)).

await_capture_expiry(Deadline) ->
    case opendsc_capture:status() of
        {ok, none} ->
            ok;
        _ ->
            case erlang:monotonic_time(millisecond) >= Deadline of
                true ->
                    ct:fail(cx_capture_expiry_deadline);
                false ->
                    timer:sleep(20),
                    await_capture_expiry(Deadline)
            end
    end.

safe_capture_metadata(Data) ->
    try
        {ok, binary_to_term(Data, [safe])}
    catch
        error:_ -> error
    end.

is_decoded_mar_maa(
    #diameter_packet{
        header = #diameter_header{application_id = 16777216, cmd_code = 303},
        errors = []
    }
) ->
    true;
is_decoded_mar_maa(_) ->
    false.

decode_captured_diameter(Capture) ->
    HeaderSize = byte_size(necto_diameter_capture_pcapng:header()),
    <<_:HeaderSize/binary, Blocks/binary>> = Capture,
    lists:flatmap(
        fun
            ({6, Body}) ->
                <<_Interface:32/little, _TimestampHigh:32/little, _TimestampLow:32/little,
                    CapturedLength:32/little, _OriginalLength:32/little,
                    Frame:CapturedLength/binary, _Options/binary>> = Body,
                Diameter = captured_diameter_frame(Frame),
                [diameter_codec:decode(opendsc_cx_r19, Diameter)];
            ({_, _}) ->
                []
        end,
        pcapng_blocks(Blocks)
    ).

pcapng_blocks(<<>>) ->
    [];
pcapng_blocks(<<Type:32/little, Length:32/little, Rest/binary>>) when Length >= 12 ->
    BodyLength = Length - 12,
    <<Body:BodyLength/binary, Length:32/little, Tail/binary>> = Rest,
    [{Type, Body} | pcapng_blocks(Tail)].

captured_diameter_frame(
    <<4:4, HeaderLength:4, _Tos:8, _TotalLength:16, _Identification:16, _Fragment:16, _Ttl:8,
        Protocol:8, _Checksum:16, _Source:4/binary, _Destination:4/binary, Rest/binary>>
) ->
    IpHeaderLength = HeaderLength * 4,
    <<_:((IpHeaderLength - 20))/binary, Segment/binary>> = Rest,
    case Protocol of
        6 ->
            TcpHeaderLength = (binary:at(Segment, 12) bsr 4) * 4,
            <<_:TcpHeaderLength/binary, Diameter/binary>> = Segment,
            Diameter;
        132 ->
            <<_:28/binary, Diameter/binary>> = Segment,
            Diameter
    end.

bounded_metric_label(Value) when is_binary(Value) ->
    byte_size(Value) =< 128;
bounded_metric_label(Value) when is_atom(Value), Value =/= undefined ->
    byte_size(atom_to_binary(Value, utf8)) =< 128;
bounded_metric_label(_) ->
    false.

with_cx_log_capture(Fun) ->
    OldPrimary = logger:get_primary_config(),
    ok = logger:set_primary_config(level, all),
    Handler = opendsc_cx_backend_suite_capture,
    try
        ok = logger:add_handler(Handler, opendsc_capture_handler, #{
            level => all, config => #{owner => self()}
        }),
        try
            Fun()
        after
            ok = logger:remove_handler(Handler)
        end
    after
        ok = logger:set_primary_config(level, maps:get(level, OldPrimary))
    end.

receive_cx_backend_events(0, Acc) ->
    lists:reverse(Acc);
receive_cx_backend_events(Count, Acc) ->
    receive
        {json_log, Bytes} ->
            Event = json:decode(Bytes),
            case maps:get(<<"event">>, Event) of
                <<"backend.", _/binary>> -> receive_cx_backend_events(Count - 1, [Event | Acc]);
                _ -> receive_cx_backend_events(Count, Acc)
            end
    after 1000 ->
        ct:fail({missing_cx_backend_events, Count})
    end.

cx_backend_packet(Message, HopByHop, EndToEnd) ->
    #diameter_packet{bin = Wire} = diameter_codec:encode(opendsc_cx_r19, Message),
    #diameter_packet{header = Header, avps = Avps} = diameter_codec:decode(
        opendsc_cx_r19, Wire
    ),
    #diameter_packet{
        header = Header#diameter_header{
            hop_by_hop_id = HopByHop,
            end_to_end_id = EndToEnd
        },
        avps = Avps
    }.

await_cx_backend_count(_Expected, 0) ->
    ct:fail(cx_backend_invocation_timeout);
await_cx_backend_count(Expected, Attempts) ->
    case opendsc_test_cx_hss_counter:count() of
        Expected -> ok;
        _ ->
            receive
                {first_cx, FirstResult} -> ct:fail({cx_request_returned_before_backend, FirstResult})
            after 0 ->
                timer:sleep(10),
                await_cx_backend_count(Expected, Attempts - 1)
            end
    end.

receive_cx_backend_answer(Tag) ->
    receive
        {Tag, #diameter_packet{} = Answer} -> Answer
    after 5000 ->
        ct:fail({missing_cx_backend_answer, Tag})
    end.

setup(TestCase, Peers, Disk) ->
    _ = application:load(opendsc),
    Root = "/tmp/opendsc-cx-" ++ binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(12))),
    ok = file:make_dir(Root),
    ok = file:change_mode(Root, 8#700),
    StateDir = private_dir(Root, "state"),
    CaptureDir = private_dir(Root, "captures"),
    File = filename:join(Root, "diameter.json"),
    Roles = maps:keys(Peers),
    Ports = maps:fold(
        fun(Role, Peer, Acc) ->
            Acc#{Role => peer_port(Role, Peer, TestCase, maps:values(Acc))}
        end,
        #{},
        Peers
    ),
    RoleMode =
        case TestCase of
            proxy_registration -> <<"proxy">>;
            proxy_rejects_unknown_mandatory_avp -> <<"proxy">>;
            cx_failed_avp_log_omits_copied_marker -> <<"proxy">>;
            push_proxy -> <<"proxy">>;
            push_transit_proxy -> <<"proxy">>;
            _ -> <<"relay">>
        end,
    Document0 = #{
        <<"schema_version">> => 1,
        <<"peers">> => [
            peer_document(Role, maps:get(Role, Peers), TestCase, maps:get(Role, Ports))
         || Role <- Roles
        ],
        <<"partners">> => [partner_document(Role, TestCase) || Role <- Roles],
        <<"routes">> => [route_document(TestCase)],
        <<"roles">> => [
            #{
                <<"realm">> => <<"example.net">>,
                <<"application_id">> => 16777216,
                <<"role">> => RoleMode
            }
        ],
        <<"backends">> => backend_documents(TestCase)
    },
    Document =
        case TestCase of
            push_transit_default_route ->
                Document0#{
                    <<"routes">> := [],
                    <<"default_route">> => #{<<"peer_id">> => <<"scscf_two">>}
                };
            _ ->
                Document0
        end,
    ok = file:write_file(
        File, json:encode(opendsc_audit_test_support:seed_administrator(Document))
    ),
    ok = file:change_mode(File, 8#600),
    Dictionary =
        case TestCase of
            shared_application_id_does_not_select_cx -> ts29229_cx;
            shared_application_id_route_miss_is_unchanged -> ts29229_cx;
            shared_application_id_tcp_unchanged -> ts29229_cx;
            _ -> opendsc_cx_r19
        end,
    Values = [
        {origin_host, <<"opendsc.example.net">>},
        {origin_realm, <<"example.net">>},
        {listen_address, <<"127.0.0.1">>},
        {listen_port, free_port(tcp, maps:values(Ports))},
        {diameter_file, File},
        {config_state_dir, StateDir},
        {capture_directory, CaptureDir},
        {capture_storage_quota_bytes, 1048576},
        {sctp_listeners, [
            #{
                id => atom_to_binary(Role),
                addresses => [<<"127.0.0.1">>],
                port => maps:get(Role, Ports)
            }
         || Role <- Roles, peer_transport(Role, TestCase) =:= sctp
            andalso peer_direction(Role, TestCase) =:= <<"inbound">>
        ]},
        {tcp_listeners, [
            #{
                id => atom_to_binary(Role),
                addresses => [<<"127.0.0.1">>],
                port => maps:get(Role, Ports)
            }
         || Role <- Roles, peer_transport(Role, TestCase) =:= tcp
            andalso peer_direction(Role, TestCase) =:= <<"inbound">>
        ]},
        {vendor_id, 10415},
        {tc_ms, 1000},
        {capx_timeout_ms, 1000},
        {dpa_timeout_ms, 200},
        {tw_ms, 6000},
        {application_modules, #{
            16777216 => #{alias => cx, dictionary => Dictionary}
        }}
    ],
    Previous = [{Key, application:get_env(opendsc, Key)} || {Key, _} <- Values],
    ok = opendsc_config_test_support:install_environment(Values),
    Role =
        case RoleMode of
            <<"proxy">> -> proxy;
            <<"relay">> -> relay
        end,
    #{root => Root, previous => Previous, listeners => Ports, disk => Disk, role => Role}.

peer_document(Role, Peer, TestCase, Port) ->
    Id = atom_to_binary(Role),
    LocalIdentity =
        case TestCase of
            middleware_answers_all_pairs -> <<"hss.example.net">>;
            middleware_rejects_before_invocation -> <<"hss.example.net">>;
            middleware_originates_pushes -> <<"hss.example.net">>;
            middleware_failure_maps_to_5012 -> <<"hss.example.net">>;
            middleware_timeout_result_depends_on_destination -> <<"hss.example.net">>;
            middleware_store_full_mapping -> <<"hss.example.net">>;
            middleware_duplicate_join_and_replay -> <<"hss.example.net">>;
            middleware_failure_events_are_payload_free -> <<"hss.example.net">>;
            cx_backend_alarm_raises_and_clears -> <<"hss.example.net">>;
            _ -> <<"opendsc.example.net">>
        end,
    Common = #{
        <<"id">> => Id,
        <<"diameter_host">> => maps:get(identity, Peer),
        <<"diameter_realm">> => <<"example.net">>,
        <<"direction">> => peer_direction(Role, TestCase),
        <<"local_identity">> => LocalIdentity
    },
    PeerCommon =
        case {Role, TestCase} of
            {scscf_two, Scenario} when
                Scenario =:= push_transit_relay;
                Scenario =:= push_transit_proxy;
                Scenario =:= push_transit_unauthorized;
                Scenario =:= push_transit_authorization_revoked;
                Scenario =:= push_transit_without_onward_route;
                Scenario =:= push_timeout_failover;
                Scenario =:= push_error_failover;
                Scenario =:= push_error_failover_preserves_incoming_t;
                Scenario =:= push_retry_authorization_revoked;
                Scenario =:= push_retry_transit_revoked;
                Scenario =:= push_error_exhaustion_preserves_first;
                Scenario =:= push_ingress_authorization_revoked;
                Scenario =:= push_transit_default_route
            ->
                Common#{<<"cx_transit">> => true};
            _ ->
                Common
        end,
    case {peer_direction(Role, TestCase), peer_transport(Role, TestCase)} of
        {<<"outbound">>, sctp} ->
            PeerCommon#{
                <<"transport">> => <<"sctp">>,
                <<"address">> => <<"127.0.0.1">>,
                <<"local_address">> => <<"127.0.0.1">>,
                <<"local_port">> => 0,
                <<"port">> => maps:get(port, Peer)
            };
        {_, sctp} ->
            PeerCommon#{
                <<"transport">> => <<"sctp">>,
                <<"addresses">> => [<<"127.0.0.1">>],
                <<"local_addresses">> => [<<"127.0.0.1">>],
                <<"local_port">> => Port
            };
        {_, tcp} ->
            PeerCommon#{
                <<"transport">> => <<"tcp">>,
                <<"address">> => <<"127.0.0.1">>,
                <<"local_address">> => <<"127.0.0.1">>,
                <<"local_port">> => Port
            }
    end.

peer_transport(icscf, tcp_ingress_cannot_deliver_cx) -> tcp;
peer_transport(icscf, shared_application_id_tcp_unchanged) -> tcp;
peer_transport(hss, tcp_egress_cannot_deliver_cx) -> tcp;
peer_transport(_, _) -> sctp.

route_document(TestCase) ->
    Application =
        case TestCase of
            known_realm_without_cx_route -> 16777251;
            shared_application_id_route_miss_is_unchanged -> 16777251;
            _ -> 16777216
        end,
    Base = #{<<"realm">> => <<"example.net">>, <<"application_id">> => Application},
    case TestCase of
        middleware_originates_pushes ->
            Base#{<<"peer_id">> => <<"scscf">>, <<"timeout_ms">> => 1000};
        push_transit_without_onward_route ->
            Base#{<<"peer_id">> => <<"hss">>, <<"timeout_ms">> => 1000};
        Scenario when
            Scenario =:= push_timeout_failover;
            Scenario =:= push_error_failover;
            Scenario =:= push_error_failover_preserves_incoming_t;
            Scenario =:= push_retry_authorization_revoked;
            Scenario =:= push_retry_transit_revoked;
            Scenario =:= push_error_exhaustion_preserves_first;
            Scenario =:= push_timeout_without_alternate
        ->
            Base#{
                <<"peer_id">> => <<"scscf_two">>,
                <<"timeout_ms">> => 100,
                <<"failover">> => #{<<"on_timeout">> => true, <<"result_codes">> => [3002, 3004]}
            };
        Scenario when
            Scenario =:= malformed_answer_never_retries;
            Scenario =:= bounded_timeout_retry;
            Scenario =:= result_retry_preserves_clear_t;
            Scenario =:= result_retry_preserves_incoming_t
        ->
            Base#{
                <<"peers">> => [
                    #{<<"peer_id">> => <<"hss">>, <<"priority">> => 10},
                    #{<<"peer_id">> => <<"hss_two">>, <<"priority">> => 5}
                ],
                <<"timeout_ms">> => 100,
                <<"failover">> => #{<<"on_timeout">> => true, <<"result_codes">> => [3002, 5012]}
            };
        late_malformed_answer_is_ignored ->
            Base#{<<"peer_id">> => <<"hss">>, <<"timeout_ms">> => 100};
        Scenario when
            Scenario =:= push_relay;
            Scenario =:= push_proxy;
            Scenario =:= unknown_push_target;
            Scenario =:= missing_push_host;
            Scenario =:= duplicate_push_host;
            Scenario =:= push_transit_relay;
            Scenario =:= push_transit_proxy;
            Scenario =:= push_transit_unauthorized;
            Scenario =:= push_transit_authorization_revoked;
            Scenario =:= push_ingress_authorization_revoked
        ->
            Base#{<<"peer_id">> => <<"scscf_two">>, <<"timeout_ms">> => 1000};
        _ ->
            Base#{<<"peer_id">> => <<"hss">>, <<"timeout_ms">> => 1000}
    end.

partner_document(Role, TestCase) ->
    Id = atom_to_binary(Role),
    Applications =
        case {Role, TestCase} of
            {icscf, denied_request_not_forwarded} -> [16777251];
            {icscf, middleware_rejects_before_invocation} -> [16777251];
            {icscf, cx_route_and_screening_events_are_payload_free} -> [16777251];
            {scscf, protocol_error_precedes_screening_discard} -> [16777251];
            {scscf_two, push_transit_unauthorized} -> [16777251];
            _ -> [16777216]
        end,
    Reject =
        case TestCase of
            protocol_error_precedes_screening_discard -> #{<<"action">> => <<"discard">>};
            _ -> #{<<"action">> => <<"answer">>, <<"result_code">> => 5003}
        end,
    #{
        <<"id">> => <<Id/binary, "-partner">>,
        <<"peer_ids">> => [Id],
        <<"inbound_origin_realms">> => [<<"example.net">>],
        <<"outbound_destination_realms">> => [<<"example.net">>],
        <<"screening_mode">> => <<"enforce">>,
        <<"applications">> => Applications,
        <<"commands">> => [300, 301, 302, 303, 304, 305],
        <<"on_reject">> => Reject,
        <<"remove_avps">> => []
    }.

backend_documents(middleware_answers_all_pairs) ->
    [cx_backend_document()];
backend_documents(middleware_rejects_before_invocation) ->
    [cx_backend_document()];
backend_documents(middleware_originates_pushes) ->
    [cx_backend_document()];
backend_documents(middleware_failure_maps_to_5012) ->
    [cx_backend_document()];
backend_documents(middleware_timeout_result_depends_on_destination) ->
    [cx_backend_document()];
backend_documents(middleware_store_full_mapping) ->
    [cx_backend_document()];
backend_documents(middleware_duplicate_join_and_replay) ->
    [(cx_backend_document())#{<<"answer_timeout_ms">> := 1000}];
backend_documents(middleware_failure_events_are_payload_free) ->
    [cx_backend_document()];
backend_documents(cx_backend_alarm_raises_and_clears) ->
    [
        (cx_backend_document())#{
            <<"answer_timeout_ms">> := 1000,
            <<"alarm_raise_count">> => 2,
            <<"alarm_clear_count">> => 1,
            <<"alarm_window_ms">> => 250
        }
    ];
backend_documents(_) ->
    [].

cx_backend_document() ->
    #{
        <<"id">> => <<"cx-test-hss">>,
        <<"module">> => <<"opendsc_test_cx_hss">>,
        <<"local_identity">> => <<"hss.example.net">>,
        <<"applications">> => [16777216],
        <<"answer_timeout_ms">> => 100
    }.

private_dir(Root, Name) ->
    Dir = filename:join(Root, Name),
    ok = file:make_dir(Dir),
    ok = file:change_mode(Dir, 8#700),
    Dir.

free_port(sctp) ->
    {ok, Socket} = gen_sctp:open([{ip, {127, 0, 0, 1}}, {port, 0}]),
    {ok, Port} = inet:port(Socket),
    ok = gen_sctp:close(Socket),
    Port;
free_port(tcp) ->
    {ok, Socket} = gen_tcp:listen(0, [{ip, {127, 0, 0, 1}}]),
    {ok, Port} = inet:port(Socket),
    ok = gen_tcp:close(Socket),
    Port.

free_port(Transport, Excluded) ->
    Port = free_port(Transport),
    case lists:member(Port, Excluded) of
        true -> free_port(Transport, Excluded);
        false -> Port
    end.

peer_port(scscf, Peer, middleware_originates_pushes, _Excluded) ->
    maps:get(port, Peer);
peer_port(Role, _Peer, TestCase, Excluded) ->
    free_port(peer_transport(Role, TestCase), Excluded).

peer_direction(scscf, middleware_originates_pushes) ->
    <<"outbound">>;
peer_direction(_Role, _TestCase) ->
    <<"inbound">>.

test_build_base_dir() ->
    filename:dirname(filename:dirname(filename:dirname(filename:absname(code:lib_dir(opendsc))))).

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
    maps:foreach(fun(_, Peer) -> ok = opendsc_cx_peer:stop(Peer) end, Peers).

stop_disk(undefined) -> ok;
stop_disk(Disk) -> opendsc_alarm_disk_test_support:stop_ct_service(Disk).

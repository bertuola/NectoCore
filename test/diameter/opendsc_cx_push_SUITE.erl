-module(opendsc_cx_push_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").

-export([all/0, init_per_suite/1, end_per_suite/1, init_per_testcase/2, end_per_testcase/2]).
-export([
    push_relay/1,
    push_proxy/1,
    unknown_push_target/1,
    missing_push_host/1,
    duplicate_push_host/1,
    push_transit_relay/1,
    push_transit_proxy/1,
    push_transit_unauthorized/1,
    push_transit_authorization_revoked/1,
    push_transit_without_onward_route/1,
    push_timeout_failover/1,
    push_error_failover/1,
    push_error_failover_preserves_incoming_t/1,
    push_retry_authorization_revoked/1,
    push_retry_transit_revoked/1,
    push_error_exhaustion_preserves_first/1,
    push_ingress_authorization_revoked/1,
    push_transit_default_route/1,
    push_timeout_without_alternate/1
]).

all() ->
    [
        push_relay,
        push_proxy,
        unknown_push_target,
        missing_push_host,
        duplicate_push_host,
        push_transit_relay,
        push_transit_proxy,
        push_transit_unauthorized,
        push_transit_authorization_revoked,
        push_transit_without_onward_route,
        push_timeout_failover,
        push_error_failover,
        push_error_failover_preserves_incoming_t,
        push_retry_authorization_revoked,
        push_retry_transit_revoked,
        push_error_exhaustion_preserves_first,
        push_ingress_authorization_revoked,
        push_transit_default_route,
        push_timeout_without_alternate
    ].

init_per_suite(Config) -> opendsc_cx_SUITE:init_per_suite(Config).
end_per_suite(Config) -> opendsc_cx_SUITE:end_per_suite(Config).
init_per_testcase(TestCase, Config) -> opendsc_cx_SUITE:init_per_testcase(TestCase, Config).
end_per_testcase(TestCase, Config) -> opendsc_cx_SUITE:end_per_testcase(TestCase, Config).

push_relay(Config) -> assert_pushes(Config).
push_proxy(Config) -> assert_pushes(Config).

push_transit_relay(Config) -> assert_transit(Config).
push_transit_proxy(Config) -> assert_transit(Config).
push_transit_default_route(Config) -> assert_transit(Config).

push_timeout_without_alternate(Config) ->
    Peers = ?config(cx_peers, Config),
    Hss = maps:get(hss, Peers),
    Target = maps:get(scscf, Peers),
    ok = opendsc_cx_peer:delay_response(Target, 250),
    #diameter_packet{header = #diameter_header{is_error = true}, msg = ['answer-message' | Answer]} =
        opendsc_cx_peer:call(Hss, 'RTR', maps:get(identity, Target)),
    ?assertEqual(3002, maps:get('Result-Code', Answer)),
    ?assertEqual(1, opendsc_cx_peer:request_count(Target)),
    ?assertEqual(0, opendsc_cx_peer:request_count(maps:get(scscf_two, Peers))).

assert_transit(Config) ->
    Peers = ?config(cx_peers, Config),
    Hss = maps:get(hss, Peers),
    Transit = maps:get(scscf_two, Peers),
    Target = <<"remote-scscf.example.net">>,
    lists:foreach(
        fun({Request, AnswerName}) ->
            #diameter_packet{msg = [AnswerName | Answer], errors = []} =
                opendsc_cx_peer:call(Hss, Request, Target),
            ?assertEqual([2001], maps:get('Result-Code', Answer)),
            ?assertEqual(maps:get(session_id, Hss), maps:get('Session-Id', Answer)),
            receive
                {cx_peer_request, scscf, #diameter_packet{msg = [Request | Fields]}} ->
                    ?assertEqual(Target, maps:get('Destination-Host', Fields))
            after 1000 ->
                ct:fail({missing_transit_request, Request})
            end
        end,
        [{'RTR', 'RTA'}, {'PPR', 'PPA'}]
    ),
    ?assertEqual(2, opendsc_cx_peer:request_count(Transit)),
    ?assertEqual(0, opendsc_cx_peer:request_count(maps:get(scscf, Peers))).

push_transit_unauthorized(Config) ->
    Peers = ?config(cx_peers, Config),
    Hss = maps:get(hss, Peers),
    Transit = maps:get(scscf_two, Peers),
    _ = opendsc_cx_peer:call(Hss, 'RTR', <<"remote-scscf.example.net">>),
    ?assertEqual(0, opendsc_cx_peer:request_count(Transit)),
    ?assertEqual(0, opendsc_cx_peer:request_count(maps:get(scscf, Peers))).

push_transit_without_onward_route(Config) ->
    Peers = ?config(cx_peers, Config),
    Hss = maps:get(hss, Peers),
    #diameter_packet{header = #diameter_header{is_error = true}, msg = ['answer-message' | Answer]} =
        opendsc_cx_peer:call(Hss, 'RTR', <<"remote-scscf.example.net">>),
    ?assertEqual(3002, maps:get('Result-Code', Answer)),
    ?assertEqual(0, opendsc_cx_peer:request_count(maps:get(scscf_two, Peers))).

push_timeout_failover(Config) ->
    assert_push_failover(Config, timeout, true, false).

push_error_failover(Config) ->
    assert_push_failover(Config, error_answer, false, false).

push_error_failover_preserves_incoming_t(Config) ->
    assert_push_failover(Config, error_answer, true, true).

push_error_exhaustion_preserves_first(Config) ->
    Peers = ?config(cx_peers, Config),
    Hss = maps:get(hss, Peers),
    Target = maps:get(scscf, Peers),
    Transit = maps:get(scscf_two, Peers),
    ok = opendsc_cx_peer:set_response(Target, protocol_error),
    ok = opendsc_cx_peer:set_response(Transit, too_busy),
    #diameter_packet{header = #diameter_header{is_error = true}, msg = ['answer-message' | Answer]} =
        opendsc_cx_peer:call(Hss, 'RTR', maps:get(identity, Target)),
    ?assertEqual(3002, maps:get('Result-Code', Answer)),
    ?assertEqual(1, opendsc_cx_peer:request_count(Target)),
    ?assertEqual(1, opendsc_cx_peer:request_count(Transit)).

push_retry_authorization_revoked(Config) ->
    Peers = ?config(cx_peers, Config),
    Hss = maps:get(hss, Peers),
    Target = maps:get(scscf, Peers),
    ok = opendsc_cx_peer:delay_response(Target, 250),
    Parent = self(),
    ok = opendsc_diameter_cb:test_attempt(fun
        ([], _) ->
            continue;
        (_, _) ->
            case get(transit_retry_paused) of
                true ->
                    continue;
                undefined ->
                    put(transit_retry_paused, true),
                    Parent ! {transit_attempt_paused, self()},
                    receive
                        {transit_attempt_continue, Parent} -> continue
                    after 5000 ->
                        ct:fail(transit_attempt_pause_timed_out)
                    end
            end
    end),
    _Caller = spawn(fun() ->
        Parent ! {transit_result, opendsc_cx_peer:call(Hss, 'RTR', maps:get(identity, Target))}
    end),
    revoke_policy(Config, <<"scscf_two-partner">>),
    receive
        {transit_result, #diameter_packet{
            header = #diameter_header{is_error = true}, msg = ['answer-message' | Answer]
        }} ->
            ?assertEqual(3002, maps:get('Result-Code', Answer))
    after 5000 ->
        ct:fail(transit_result_missing)
    end,
    ?assertEqual(1, opendsc_cx_peer:request_count(Target)),
    ?assertEqual(0, opendsc_cx_peer:request_count(maps:get(scscf_two, Peers))).

push_retry_transit_revoked(Config) ->
    Peers = ?config(cx_peers, Config),
    Hss = maps:get(hss, Peers),
    Target = maps:get(scscf, Peers),
    Transit = maps:get(scscf_two, Peers),
    ok = opendsc_cx_peer:delay_response(Target, 250),
    Parent = self(),
    ok = opendsc_diameter_cb:test_attempt(fun
        ([], _) ->
            continue;
        (_, _) ->
            case get(transit_retry_paused) of
                true ->
                    continue;
                undefined ->
                    put(transit_retry_paused, true),
                    Parent ! {transit_attempt_paused, self()},
                    receive
                        {transit_attempt_continue, Parent} -> continue
                    after 5000 ->
                        ct:fail(transit_attempt_pause_timed_out)
                    end
            end
    end),
    _Caller = spawn(fun() ->
        Parent ! {transit_result, opendsc_cx_peer:call(Hss, 'RTR', maps:get(identity, Target))}
    end),
    Attempt =
        receive
            {transit_attempt_paused, AttemptPid} -> AttemptPid
        after 5000 ->
            ct:fail(transit_attempt_pause_missing)
        end,
    revoke_transit_designation(Config, <<"scscf_two">>),
    try
        Attempt ! {transit_attempt_continue, Parent},
        receive
            {transit_result, #diameter_packet{
                header = #diameter_header{is_error = true}, msg = ['answer-message' | Answer]
            }} ->
                ?assertEqual(3002, maps:get('Result-Code', Answer))
        after 5000 ->
            ct:fail(transit_result_missing)
        end,
        ?assertEqual(1, opendsc_cx_peer:request_count(Target)),
        ?assertEqual(0, opendsc_cx_peer:request_count(Transit))
    after
        Attempt ! {transit_attempt_continue, Parent}
    end.

revoke_transit_designation(Config, PeerId) ->
    {ok, Snapshot} = opendsc_config:snapshot(),
    File = filename:join(maps:get(root, ?config(cx_fixture, Config)), "diameter.json"),
    {ok, Bytes} = file:read_file(File),
    Document = json:decode(Bytes),
    Peers = [
        case maps:get(<<"id">>, Peer) of
            PeerId -> maps:remove(<<"cx_transit">>, Peer);
            _ -> Peer
        end
     || Peer <- maps:get(<<"peers">>, Document)
    ],
    ?assertMatch(
        {ok, #{outcome := applied}},
        opendsc_audit_test_support:apply(
            maps:get(version, Snapshot), Document#{<<"peers">> := Peers}
        )
    ).

assert_push_failover(Config, Trigger, RetriedT, IncomingT) ->
    Peers = ?config(cx_peers, Config),
    Hss = maps:get(hss, Peers),
    Target = maps:get(scscf, Peers),
    Transit = maps:get(scscf_two, Peers),
    case Trigger of
        timeout -> ok = opendsc_cx_peer:delay_response(Target, 250);
        error_answer -> ok = opendsc_cx_peer:set_response(Target, protocol_error)
    end,
    Destination = maps:get(identity, Target),
    #diameter_packet{msg = ['RTA' | Answer], errors = []} =
        push_request(Hss, Destination, IncomingT),
    ?assertEqual([2001], maps:get('Result-Code', Answer)),
    lists:foreach(
        fun(ExpectedT) ->
            receive
                {cx_peer_request, scscf, #diameter_packet{
                    header = Header, msg = ['RTR' | Fields]
                }} ->
                    ?assertEqual(ExpectedT, Header#diameter_header.is_retransmitted),
                    ?assertEqual(Destination, maps:get('Destination-Host', Fields))
            after 1000 ->
                ct:fail(push_failover_request_missing)
            end
        end,
        [IncomingT, RetriedT]
    ),
    ?assertEqual(1, opendsc_cx_peer:request_count(Target)),
    ?assertEqual(1, opendsc_cx_peer:request_count(Transit)).

push_request(Hss, Destination, false) ->
    opendsc_cx_peer:call(Hss, 'RTR', Destination);
push_request(Hss, Destination, true) ->
    Message = opendsc_cx_peer:request_message(Hss, 'RTR', Destination),
    #diameter_packet{bin = Wire} = diameter_codec:encode(opendsc_cx_r19, Message),
    #diameter_packet{header = Header, avps = Avps} = diameter_codec:decode(
        opendsc_cx_r19, Wire
    ),
    opendsc_cx_peer:call(
        Hss, [Header#diameter_header{is_retransmitted = true} | Avps]
    ).

push_transit_authorization_revoked(Config) ->
    Peers = ?config(cx_peers, Config),
    Hss = maps:get(hss, Peers),
    Parent = self(),
    ok = opendsc_diameter_cb:test_attempt(fun(_, _) ->
        Parent ! {transit_attempt_paused, self()},
        receive
            {transit_attempt_continue, Parent} -> continue
        after 5000 ->
            ct:fail(transit_attempt_pause_timed_out)
        end
    end),
    _Caller = spawn(fun() ->
        Parent ! {transit_result, opendsc_cx_peer:call(Hss, 'RTR', <<"remote-scscf.example.net">>)}
    end),
    revoke_policy(Config, <<"scscf_two-partner">>),
    receive
        {transit_result, #diameter_packet{}} -> ok
    after 5000 ->
        ct:fail(transit_result_missing)
    end,
    ?assertEqual(0, opendsc_cx_peer:request_count(maps:get(scscf_two, Peers))),
    ?assertEqual(0, opendsc_cx_peer:request_count(maps:get(scscf, Peers))).

push_ingress_authorization_revoked(Config) ->
    Peers = ?config(cx_peers, Config),
    Hss = maps:get(hss, Peers),
    Parent = self(),
    ok = opendsc_diameter_cb:test_attempt(fun(_, _) ->
        Parent ! {transit_attempt_paused, self()},
        receive
            {transit_attempt_continue, Parent} -> continue
        after 5000 ->
            ct:fail(transit_attempt_pause_timed_out)
        end
    end),
    _Caller = spawn(fun() ->
        Parent ! {transit_result, opendsc_cx_peer:call(Hss, 'RTR', <<"remote-scscf.example.net">>)}
    end),
    revoke_policy(Config, <<"hss-partner">>),
    receive
        {transit_result, #diameter_packet{}} -> ok
    after 5000 ->
        ct:fail(transit_result_missing)
    end,
    ?assertEqual(0, opendsc_cx_peer:request_count(maps:get(scscf_two, Peers))).

revoke_policy(Config, PartnerId) ->
    Parent = self(),
    Attempt =
        receive
            {transit_attempt_paused, Pid} -> Pid
        after 2000 ->
            ct:fail(transit_attempt_not_reached)
        end,
    try
        {ok, Snapshot} = opendsc_config:snapshot(),
        File = filename:join(maps:get(root, ?config(cx_fixture, Config)), "diameter.json"),
        {ok, Bytes} = file:read_file(File),
        Document = json:decode(Bytes),
        Partners = [
            case Partner of
                #{<<"id">> := PartnerId} ->
                    Partner#{<<"applications">> := [16777251]};
                _ ->
                    Partner
            end
         || Partner <- maps:get(<<"partners">>, Document)
        ],
        ?assertMatch(
            {ok, #{outcome := applied}},
            opendsc_audit_test_support:apply(
                maps:get(version, Snapshot), Document#{<<"partners">> := Partners}
            )
        )
    after
        Attempt ! {transit_attempt_continue, Parent}
    end.

assert_pushes(Config) ->
    Peers = ?config(cx_peers, Config),
    Hss = maps:get(hss, Peers),
    Target = maps:get(scscf, Peers),
    Other = maps:get(scscf_two, Peers),
    lists:foreach(
        fun({Request, AnswerName}) ->
            #diameter_packet{
                header = #diameter_header{is_error = false} = AnswerHeader,
                msg = [AnswerName | Answer],
                errors = []
            } = opendsc_cx_peer:call(Hss, Request, maps:get(identity, Target)),
            ?assertEqual([2001], maps:get('Result-Code', Answer)),
            ?assertEqual(maps:get(session_id, Hss), maps:get('Session-Id', Answer)),
            receive
                {cx_peer_request, scscf, #diameter_packet{
                    header = RequestHeader, msg = [Request | Fields]
                }} ->
                    ?assertEqual(
                        RequestHeader#diameter_header.end_to_end_id,
                        AnswerHeader#diameter_header.end_to_end_id
                    ),
                    ?assertEqual(maps:get(identity, Target), maps:get('Destination-Host', Fields))
            after 1000 ->
                ct:fail({missing_push, Request})
            end
        end,
        [{'RTR', 'RTA'}, {'PPR', 'PPA'}]
    ),
    ?assertEqual(2, opendsc_cx_peer:request_count(Target)),
    ?assertEqual(0, opendsc_cx_peer:request_count(Other)).

unknown_push_target(Config) ->
    Peers = ?config(cx_peers, Config),
    Hss = maps:get(hss, Peers),
    Target = maps:get(scscf, Peers),
    Other = maps:get(scscf_two, Peers),
    #diameter_packet{
        header = #diameter_header{is_error = true},
        msg = ['answer-message' | Answer],
        errors = []
    } = opendsc_cx_peer:call(Hss, 'PPR', <<"unknown-scscf.example.net">>),
    ?assertEqual(3002, maps:get('Result-Code', Answer)),
    ?assertEqual(0, opendsc_cx_peer:request_count(Target)),
    ?assertEqual(0, opendsc_cx_peer:request_count(Other)).

missing_push_host(Config) ->
    assert_host_error(Config, [], 5005, <<0>>).

duplicate_push_host(Config) ->
    assert_host_error(
        Config,
        [<<"first.example.net">>, <<"second.example.net">>],
        5009,
        <<"second.example.net">>
    ).

assert_host_error(Config, Hosts, ExpectedCode, ExpectedValue) ->
    Peers = ?config(cx_peers, Config),
    Hss = maps:get(hss, Peers),
    Target = maps:get(scscf, Peers),
    Other = maps:get(scscf_two, Peers),
    Request = request_with_hosts(Hss, Target, Hosts),
    #diameter_packet{msg = ['RTA' | Answer], errors = []} =
        opendsc_cx_peer:call(Hss, Request),
    ?assertEqual([ExpectedCode], maps:get('Result-Code', Answer)),
    [#{'AVP' := [#diameter_avp{code = 293, data = ExpectedValue}]}] =
        maps:get('Failed-AVP', Answer),
    ?assertEqual(0, opendsc_cx_peer:request_count(Target)),
    ?assertEqual(0, opendsc_cx_peer:request_count(Other)).

request_with_hosts(Hss, Target, Hosts) ->
    Message = opendsc_cx_peer:request_message(Hss, 'RTR', maps:get(identity, Target)),
    #diameter_packet{bin = Bin} = diameter_codec:encode(opendsc_cx_r19, Message),
    #diameter_packet{header = Header, avps = Avps} = diameter_codec:decode(opendsc_cx_r19, Bin),
    Kept = [
        A
     || Entry <- Avps,
        A <- [opendsc_routing:header(Entry)],
        A#diameter_avp.code =/= 293
    ],
    HostsAvps = [#diameter_avp{code = 293, is_mandatory = true, data = Host} || Host <- Hosts],
    [Header | Kept ++ HostsAvps].

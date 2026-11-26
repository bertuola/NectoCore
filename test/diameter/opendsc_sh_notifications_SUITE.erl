-module(opendsc_sh_notifications_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").

-export([all/0, init_per_suite/1, end_per_suite/1, init_per_testcase/2, end_per_testcase/2]).
-export([
    notifications_relay/1, notifications_proxy/1,
    notification_forbidden/1, notification_unavailable/1,
    notification_transit_relay/1, notification_transit_proxy/1,
    notification_transit_unauthorized/1, notification_transit_not_designated/1,
    notification_transit_designation_revoked/1, notification_transit_authorization_revoked/1
]).

all() ->
    [
        notifications_relay, notifications_proxy, notification_forbidden, notification_unavailable,
        notification_transit_relay, notification_transit_proxy,
        notification_transit_unauthorized, notification_transit_not_designated,
        notification_transit_designation_revoked, notification_transit_authorization_revoked
    ].

init_per_suite(Config) -> opendsc_sh_requests_SUITE:init_per_suite(Config).
end_per_suite(Config) -> opendsc_sh_requests_SUITE:end_per_suite(Config).
init_per_testcase(Case, Config) -> opendsc_sh_requests_SUITE:init_per_testcase(Case, Config).
end_per_testcase(Case, Config) -> opendsc_sh_requests_SUITE:end_per_testcase(Case, Config).

notifications_relay(Config) -> assert_notification(Config).
notifications_proxy(Config) -> assert_notification(Config).

assert_notification(Config) ->
    Peers = ?config(peers, Config),
    Hss = maps:get(hss, Peers),
    As = maps:get(as, Peers),
    Destination = maps:get(identity, As),
    #diameter_packet{errors = [], msg = ['PNA' | Answer]} =
        opendsc_sh_peer:call(Hss, 'PNR', Destination),
    ?assertEqual([2001], maps:get('Result-Code', Answer)),
    ?assertEqual(maps:get(session_id, Hss), maps:get('Session-Id', Answer)),
    receive
        {sh_peer_request, application_server, #diameter_packet{msg = ['PNR' | Fields]}} ->
            ?assertEqual(Destination, maps:get('Destination-Host', Fields))
    after 1000 ->
        ct:fail(missing_pnr)
    end,
    ?assertEqual(1, opendsc_sh_peer:request_count(As)),
    ?assertEqual(0, opendsc_sh_peer:request_count(maps:get(forbidden, Peers))).

notification_forbidden(Config) ->
    Peers = ?config(peers, Config),
    Hss = maps:get(hss, Peers),
    Target = maps:get(forbidden, Peers),
    assert_failure(opendsc_sh_peer:call(Hss, 'PNR', maps:get(identity, Target))),
    ?assertEqual(0, opendsc_sh_peer:request_count(Target)),
    ?assertEqual(0, opendsc_sh_peer:request_count(maps:get(as, Peers))).

notification_unavailable(Config) ->
    Peers = ?config(peers, Config),
    Hss = maps:get(hss, Peers),
    assert_failure(opendsc_sh_peer:call(Hss, 'PNR', <<"unavailable.example.net">>)),
    ?assertEqual(0, opendsc_sh_peer:request_count(maps:get(as, Peers))),
    ?assertEqual(0, opendsc_sh_peer:request_count(maps:get(forbidden, Peers))).

notification_transit_relay(Config) -> assert_transit(Config).
notification_transit_proxy(Config) -> assert_transit(Config).

assert_transit(Config) ->
    Peers = ?config(peers, Config),
    Hss = maps:get(hss, Peers),
    As = maps:get(as, Peers),
    Destination = maps:get(identity, As),
    #diameter_packet{errors = [], msg = ['PNA' | Answer]} =
        opendsc_sh_peer:call(Hss, 'PNR', Destination),
    ?assertEqual([2001], maps:get('Result-Code', Answer)),
    ?assertEqual(maps:get(session_id, Hss), maps:get('Session-Id', Answer)),
    lists:foreach(
        fun(Role) ->
            receive
                {sh_peer_request, Role, #diameter_packet{msg = ['PNR' | Fields]}} ->
                    ?assertEqual(Destination, maps:get('Destination-Host', Fields))
            after 1000 ->
                ct:fail({missing_transit_request, Role})
            end
        end,
        [agent, application_server]
    ),
    ?assertEqual(1, opendsc_sh_peer:request_count(maps:get(agent, Peers))),
    ?assertEqual(1, opendsc_sh_peer:request_count(As)),
    ?assertEqual(0, opendsc_sh_peer:request_count(maps:get(forbidden, Peers))).

notification_transit_unauthorized(Config) -> assert_transit_denied(Config).
notification_transit_not_designated(Config) -> assert_transit_denied(Config).

assert_transit_denied(Config) ->
    Peers = ?config(peers, Config),
    assert_failure(opendsc_sh_peer:call(
        maps:get(hss, Peers), 'PNR', maps:get(identity, maps:get(as, Peers))
    )),
    ?assertEqual(0, opendsc_sh_peer:request_count(maps:get(agent, Peers))),
    ?assertEqual(0, opendsc_sh_peer:request_count(maps:get(as, Peers))),
    ?assertEqual(0, opendsc_sh_peer:request_count(maps:get(forbidden, Peers))).

notification_transit_designation_revoked(Config) -> assert_revoked(Config, designation).
notification_transit_authorization_revoked(Config) -> assert_revoked(Config, authorization).

assert_revoked(Config, Kind) ->
    Peers = ?config(peers, Config),
    Parent = self(),
    ok = opendsc_diameter_cb:test_attempt(fun(_, _) ->
        case get(sh_attempt_paused) of
            true -> continue;
            undefined ->
                put(sh_attempt_paused, true),
                Parent ! {sh_attempt_paused, self()},
                receive
                    {sh_attempt_continue, Parent} -> continue
                after 5000 ->
                    ct:fail(sh_attempt_pause_timed_out)
                end
        end
    end),
    spawn(fun() ->
        Parent ! {sh_attempt_result, opendsc_sh_peer:call(
            maps:get(hss, Peers), 'PNR', maps:get(identity, maps:get(as, Peers))
        )}
    end),
    try
        Attempt = receive
            {sh_attempt_paused, Pid} -> Pid
        after 5000 ->
            ct:fail(sh_attempt_pause_missing)
        end,
        try
            revoke_transit(Config, Kind),
            Attempt ! {sh_attempt_continue, Parent},
            receive
                {sh_attempt_result, Result} -> assert_failure(Result)
            after 5000 ->
                ct:fail(sh_attempt_result_missing)
            end,
            ?assertEqual(0, opendsc_sh_peer:request_count(maps:get(agent, Peers))),
            ?assertEqual(0, opendsc_sh_peer:request_count(maps:get(as, Peers)))
        after
            Attempt ! {sh_attempt_continue, Parent}
        end
    after
        ok = opendsc_diameter_cb:test_attempt(undefined)
    end.

revoke_transit(Config, Kind) ->
    {ok, Snapshot} = opendsc_config:snapshot(),
    File = filename:join(maps:get(root, ?config(fixture, Config)), "diameter.json"),
    {ok, Bytes} = file:read_file(File),
    Document = json:decode(Bytes),
    Updated =
        case Kind of
            designation ->
                PeerDocuments = [
                    case maps:get(<<"id">>, Peer) of
                        <<"agent">> -> maps:remove(<<"transit_agent">>, Peer);
                        _ -> Peer
                    end
                 || Peer <- maps:get(<<"peers">>, Document)
                ],
                Document#{<<"peers">> := PeerDocuments};
            authorization ->
                Partners = [
                    case maps:get(<<"id">>, Partner) of
                        <<"agent-partner">> -> Partner#{<<"applications">> := [16777251]};
                        _ -> Partner
                    end
                 || Partner <- maps:get(<<"partners">>, Document)
                ],
                Document#{<<"partners">> := Partners}
        end,
    ?assertMatch(
        {ok, #{outcome := applied}},
        opendsc_audit_test_support:apply(maps:get(version, Snapshot), Updated)
    ).

assert_failure(#diameter_packet{msg = [_ | Answer], errors = []}) ->
    Result = maps:get('Result-Code', Answer),
    ?assert(lists:member(Result, [3002, 3003, [5003]])).

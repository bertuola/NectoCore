-module(opendsc_s13_config_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").

-export([all/0, init_per_suite/1, end_per_suite/1, init_per_testcase/2, end_per_testcase/2]).
-export([
    request_keeps_snapshot_across_commit/1,
    cold_peer_identity_change_is_rejected/1,
    realm_specific_routes_reach_only_configured_eir/1
]).

all() ->
    [
        request_keeps_snapshot_across_commit,
        cold_peer_identity_change_is_rejected,
        realm_specific_routes_reach_only_configured_eir
    ].

init_per_suite(Config) ->
    opendsc_s13_SUITE:init_per_suite(Config).

end_per_suite(Config) ->
    opendsc_s13_SUITE:end_per_suite(Config).

init_per_testcase(TestCase, Config) ->
    SetupCase =
        case TestCase of
            realm_specific_routes_reach_only_configured_eir -> TestCase;
            _ -> mme_relay
        end,
    opendsc_s13_SUITE:init_per_testcase(SetupCase, Config).

end_per_testcase(TestCase, Config) ->
    opendsc_s13_SUITE:end_per_testcase(TestCase, Config).

request_keeps_snapshot_across_commit(Config) ->
    Origin = maps:get(mme, ?config(synthetic_peers, Config)),
    Eir = maps:get(eir, ?config(synthetic_peers, Config)),
    Parent = self(),
    ok = opendsc_diameter_cb:test_attempt(fun(_Tried, _Context) ->
        Parent ! {s13_attempt_paused, self()},
        receive
            {s13_attempt_continue, Parent} -> continue
        after 5000 ->
            ct:fail(attempt_pause_timed_out)
        end
    end),
    Caller = spawn(fun() -> Parent ! {s13_exchange_result, opendsc_s13_peer:call(Origin)} end),
    Attempt =
        receive
            {s13_attempt_paused, Pid} -> Pid
        after 2000 ->
            exit(Caller, kill),
            ct:fail(request_did_not_reach_attempt_gate)
        end,
    try
        {ok, Before} = opendsc_config:snapshot(),
        Candidate = (operational_document(Config))#{<<"routes">> => []},
        ?assertMatch(
            {ok, #{outcome := applied, version := _}},
            opendsc_config:apply(maps:get(version, Before), Candidate)
        )
    after
        Attempt ! {s13_attempt_continue, Parent}
    end,
    receive
        {s13_exchange_result, #diameter_packet{msg = ['ECA' | Answer]}} ->
            ?assertEqual(2001, single(maps:get('Result-Code', Answer))),
            ?assertEqual(1, opendsc_s13_peer:request_count(Eir))
    after 5000 ->
        ct:fail(in_flight_request_did_not_complete)
    end.

cold_peer_identity_change_is_rejected(Config) ->
    {ok, Before} = opendsc_config:snapshot(),
    Document = schema_six_document(operational_document(Config)),
    [Mme | Rest] = maps:get(<<"peers">>, Document),
    HostedIdentity = <<"eir.example.net">>,
    ChangedMme = Mme#{<<"local_identity">> => HostedIdentity},
    Candidate = Document#{
        <<"peers">> => [ChangedMme | Rest],
        <<"backends">> => [eir_backend(HostedIdentity)]
    },
    ?assertMatch(
        {error, #{reasons := [#{reason := cold_identity_change}]}},
        opendsc_config:apply(maps:get(version, Before), Candidate)
    ),
    ?assertEqual({ok, Before}, opendsc_config:snapshot()),
    Origin = maps:get(mme, ?config(synthetic_peers, Config)),
    #diameter_packet{msg = ['ECA' | Answer]} = opendsc_s13_peer:call(Origin),
    ?assertEqual(2001, single(maps:get('Result-Code', Answer))).

realm_specific_routes_reach_only_configured_eir(Config) ->
    Peers = ?config(synthetic_peers, Config),
    Origin = maps:get(mme, Peers),
    Eir = maps:get(eir, Peers),
    AlternateEir = maps:get(eir_two, Peers),
    Request = replace_destination_realm(Origin, <<"alternate-eir.example.net">>),
    #diameter_packet{msg = ['ECA' | Answer]} = opendsc_s13_peer:call(Origin, Request),
    ?assertEqual(2001, single(maps:get('Result-Code', Answer))),
    ?assertEqual(0, opendsc_s13_peer:request_count(Eir)),
    ?assertEqual(1, opendsc_s13_peer:request_count(AlternateEir)).

operational_document(Config) ->
    Fixture = ?config(fixture, Config),
    {ok, Bytes} = file:read_file(maps:get(peers_file, Fixture)),
    json:decode(Bytes).

schema_six_document(Document) ->
    Peers = [
        begin
            Host = identity_value(<<"diameter_host">>, <<"origin_host">>, Peer),
            Realm = identity_value(<<"diameter_realm">>, <<"origin_realm">>, Peer),
            (maps:without([<<"origin_host">>, <<"origin_realm">>], Peer))#{
                <<"diameter_host">> => Host,
                <<"diameter_realm">> => Realm
            }
        end
     || Peer <- maps:get(<<"peers">>, Document)
    ],
    Document#{<<"schema_version">> => 6, <<"peers">> => Peers}.

identity_value(CurrentKey, LegacyKey, Peer) ->
    case maps:find(CurrentKey, Peer) of
        {ok, Value} -> Value;
        error -> maps:get(LegacyKey, Peer)
    end.

eir_backend(Identity) ->
    #{
        <<"id">> => <<"s13-eir">>,
        <<"module">> => <<"opendsc_backend_fixture">>,
        <<"local_identity">> => Identity,
        <<"applications">> => [16777252],
        <<"answer_timeout_ms">> => 1000,
        <<"duplicate_handling">> => true,
        <<"duplicate_window_ms">> => 2000,
        <<"alarm_raise_count">> => 2,
        <<"alarm_clear_count">> => 1,
        <<"alarm_window_ms">> => 250
    }.

replace_destination_realm(Peer, Realm) ->
    ['ECR' | Fields] = opendsc_s13_peer:request_message(Peer),
    ['ECR' | Fields#{'Destination-Realm' => Realm}].

single([Value]) ->
    Value;
single(Value) ->
    Value.

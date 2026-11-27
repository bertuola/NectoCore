-module(opendsc_topology_hiding_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("eunit/include/eunit.hrl").

-export([all/0, init_per_suite/1, end_per_suite/1]).
-export([init_per_testcase/2, end_per_testcase/2]).
-export([
    hide_and_restore_flow/1,
    disabled_policy_is_unchanged/1,
    unresolvable_pseudonym_is_rejected/1,
    partner_isolation/1,
    unknown_pseudonym_is_rejected/1,
    restart_pseudonym_is_resolved/1,
    recursive_avp_leak_assertion/1,
    unknown_answer_pseudonym_is_unresolvable/1,
    own_route_record_loop_is_detected/1
]).

all() ->
    [
        hide_and_restore_flow,
        disabled_policy_is_unchanged,
        unresolvable_pseudonym_is_rejected,
        partner_isolation,
        unknown_pseudonym_is_rejected,
        restart_pseudonym_is_resolved,
        recursive_avp_leak_assertion,
        unknown_answer_pseudonym_is_unresolvable,
        own_route_record_loop_is_detected
    ].

init_per_suite(Config) ->
    application:set_env(
        opendsc,
        pseudonym_store_file,
        filename:join([
            ?config(priv_dir, Config),
            "pseudonym-mappings.dets"
        ])
    ),
    {ok, Store} = opendsc_state_store_ets:start_link(),
    true = unlink(Store),
    [{store, Store} | Config].

init_per_testcase(_Case, Config) ->
    case whereis(opendsc_state_store_ets) of
        undefined ->
            {ok, Store} = opendsc_state_store_ets:start_link(),
            true = unlink(Store),
            [{store, Store} | Config];
        _ ->
            Config
    end.

end_per_testcase(_Case, Config) ->
    Config.

end_per_suite(_Config) ->
    case whereis(opendsc_state_store_ets) of
        undefined -> ok;
        Pid -> gen_server:stop(Pid)
    end,
    application:unset_env(opendsc, pseudonym_store_file),
    ok.

hide_and_restore_flow(Config) ->
    Ring = ring(),
    Host = <<"mme.internal.example">>,
    Realm = <<"partner.example">>,
    opendsc_pseudonym_store:purge(),
    {ok, Pseudonym} =
        opendsc_topology_hiding:hide_identity(
            <<"partner-a">>, Host, Realm, Ring, 30
        ),
    ?assertNotEqual(nomatch, binary:match(Pseudonym, <<"partner">>)),
    {ok, Host} =
        opendsc_topology_hiding:restore_identity(
            <<"partner-a">>, Pseudonym, Realm, Ring
        ),
    Config.

disabled_policy_is_unchanged(Config) ->
    Packet = #{
        origin_realm => <<"example.net">>,
        destination_realm => <<"example.net">>
    },
    {ok, Packet} =
        opendsc_topology_hiding:transform_ingress(
            Packet,
            <<"disabled-partner">>,
            <<"partner.example">>,
            ring()
        ),
    Config.

unresolvable_pseudonym_is_rejected(Config) ->
    Ring = ring(),
    ?assertMatch(
        {error, malformed_pseudonym},
        opendsc_topology_hiding:restore_identity(
            <<"partner-a">>, <<"bad">>, <<"partner.example">>, Ring
        )
    ),
    Config.

partner_isolation(Config) ->
    Ring = ring(),
    Host = <<"mme.internal.example">>,
    Realm = <<"partner.example">>,
    opendsc_pseudonym_store:purge(),
    {ok, A} =
        opendsc_topology_hiding:hide_identity(
            <<"partner-a">>, Host, Realm, Ring, 30
        ),
    {ok, B} =
        opendsc_topology_hiding:transform_egress(
            Host, <<"partner-b">>, Realm, Ring, 30
        ),
    ?assertNotEqual(A, B),
    Config.

unknown_pseudonym_is_rejected(Config) ->
    Ring = ring(),
    _ = opendsc_pseudonym_store:purge(),
    Result =
        opendsc_topology_hiding:restore_identity(
            <<"partner-a">>,
            <<"k1.aaaaaaaaaaaaaaaaaaaaaaaaaa.partner.example">>,
            <<"partner.example">>,
            Ring
        ),
    ?assertMatch({error, _}, Result),
    Config.

restart_pseudonym_is_resolved(Config) ->
    Ring = ring(),
    Host = <<"mme.internal.example">>,
    Realm = <<"partner.example">>,
    opendsc_pseudonym_store:purge(),
    {ok, Pseudonym} =
        opendsc_topology_hiding:hide_identity(
            <<"partner-a">>, Host, Realm, Ring, 30
        ),
    Existing = whereis(opendsc_state_store_ets),
    ok = gen_server:stop(Existing),
    timer:sleep(10),
    {ok, RestartedStore} = opendsc_state_store_ets:start_link(),
    try
        {ok, Host} =
            opendsc_topology_hiding:restore_identity(
                <<"partner-a">>, Pseudonym, Realm, Ring
            )
    after
        ok = gen_server:stop(RestartedStore)
    end,
    Config.

recursive_avp_leak_assertion(Config) ->
    Ring = ring(),
    Host = <<"mme.internal.example">>,
    Realm = <<"partner.example">>,
    Packet = #{
        origin_host => Host,
        route_record => [Host],
        proxy_info => #{proxy_host => Host},
        session_id => <<"mme.internal.example;12345">>,
        redirect_host => <<"aaa://mme.internal.example:3868;transport=tcp">>,
        destination_realm => <<"partner.example">>
    },
    {ok, Transformed} =
        opendsc_topology_hiding:transform_egress(
            Packet, <<"partner-a">>, Realm, Ring, 30
        ),
    ?assertEqual(
        nomatch,
        recursive_host_match(Transformed, Host)
    ),
    ?assertEqual(
        <<"partner.example">>,
        maps:get(destination_realm, Transformed)
    ),
    Config.

unknown_answer_pseudonym_is_unresolvable(Config) ->
    Ring = ring(),
    _ = opendsc_pseudonym_store:purge(),
    Answer =
        opendsc_topology_hiding:restore_identity(
            <<"partner-a">>,
            <<"k1.aaaaaaaaaaaaaaaaaaaaaaaaaa.partner.example">>,
            <<"partner.example">>,
            Ring
        ),
    ?assertMatch({error, _}, Answer),
    Config.

own_route_record_loop_is_detected(Config) ->
    Ring = ring(),
    Host = <<"mme.internal.example">>,
    Realm = <<"partner.example">>,
    opendsc_pseudonym_store:purge(),
    {ok, Pseudonym} =
        opendsc_topology_hiding:hide_identity(
            <<"partner-a">>, Host, Realm, Ring, 30
        ),
    {ok, #{route_record := [Restored]}} =
        opendsc_topology_hiding:transform_ingress(
            #{route_record => [Pseudonym]},
            <<"partner-a">>,
            Realm,
            Ring
        ),
    ?assertEqual(Host, Restored),
    Envelope = #{
        realm => Realm,
        host => undefined,
        records => [Restored],
        avps => []
    },
    Compiled = #{
        routes => #{},
        peer_hosts => #{},
        peer_origins => #{},
        realms => #{},
        dictionaries => #{}
    },
    ?assertEqual(
        {error, 3005, own_loop},
        opendsc_routing:attempt_plan(Envelope, 16777251, Compiled, Host)
    ),
    Config.

ring() ->
    KeyId = <<"k1">>,
    #{active_key_id => KeyId, keys => #{KeyId => crypto:strong_rand_bytes(32)}}.

recursive_host_match(Value, Host) when is_binary(Value) ->
    binary:match(Value, Host);
recursive_host_match(Value, Host) when is_list(Value) ->
    lists:foldl(
        fun
            (Child, nomatch) -> recursive_host_match(Child, Host);
            (_, Match) -> Match
        end,
        nomatch,
        Value
    );
recursive_host_match(Value, Host) when is_map(Value) ->
    recursive_host_match(maps:values(Value), Host);
recursive_host_match(_Value, _Host) ->
    nomatch.

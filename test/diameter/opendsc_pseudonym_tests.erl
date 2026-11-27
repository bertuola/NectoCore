-module(opendsc_pseudonym_tests).
-include_lib("eunit/include/eunit.hrl").

deterministic_partner_scoped_test() ->
    with_store(fun() ->
    Ring = test_ring(),
    Host = <<"mme.internal.example">>,
    Realm = <<"partner.example">>,
    opendsc_pseudonym_store:purge(),
    {ok, One} = opendsc_pseudonym:issue(<<"partner-a">>, Host, Realm, Ring, 30),
    {ok, Same} = opendsc_pseudonym:issue(<<"partner-a">>, Host, Realm, Ring, 30),
    {ok, Other} = opendsc_pseudonym:issue(<<"partner-b">>, Host, Realm, Ring, 30),
    ?assertEqual(One, Same),
    ?assertNotEqual(One, Other),
    ?assertEqual(26, label_size(One)),
    ?assert(opendsc_pseudonym:valid_identity(One)),
    {ok, Host} = opendsc_pseudonym:resolve(<<"partner-a">>, One, Realm, Ring)
    end).

resolution_failure_cases_test() ->
    with_store(fun() ->
    Ring = test_ring(),
    Host = <<"mme.internal.example">>,
    Realm = <<"partner.example">>,
    opendsc_pseudonym_store:purge(),
    {ok, One} = opendsc_pseudonym:issue(<<"partner-a">>, Host, Realm, Ring, 30),
    ?assertMatch({error, wrong_realm},
                 opendsc_pseudonym:resolve(<<"partner-a">>, One, <<"wrong.example">>, Ring)),
    ?assertMatch({error, unknown_pseudonym},
                 opendsc_pseudonym:resolve(<<"partner-b">>, One, Realm, Ring)),
    ?assertMatch({error, malformed_pseudonym},
                 opendsc_pseudonym:resolve(<<"partner-a">>, <<"bad">>, Realm, Ring))
    ,
    {ok, Issued} =
        opendsc_pseudonym:issue(
            <<"partner-a">>, <<"missing-key.internal.example">>,
            Realm, Ring, 30
        ),
    MissingRing = #{active_key_id => <<"missing">>,
                    keys => #{<<"missing">> => crypto:strong_rand_bytes(32)}},
    ?assertMatch({error, unavailable_key},
                 opendsc_pseudonym:resolve(
                     <<"partner-a">>, Issued,
                     Realm, MissingRing
                 ))
    end).

failed_durable_write_can_be_retried_test() ->
    with_store(fun() ->
        Ring = test_ring(),
        Partner = <<"partner-retry">>,
        Host = <<"mme.internal.example">>,
        Realm = <<"partner.example">>,
        {ok, StorePath} = application:get_env(opendsc, pseudonym_store_file),
        ok = application:set_env(
            opendsc,
            pseudonym_store_file,
            filename:join([filename:dirname(StorePath), "missing", "mappings.dets"])
        ),
        ?assertMatch(
            {error, _},
            opendsc_pseudonym:issue(Partner, Host, Realm, Ring, 30)
        ),
        Canonical = opendsc_pseudonym:canonical_host(Host),
        ?assertEqual(
            not_found,
            opendsc_state_store:get({pseudonym_forward, Partner, Canonical})
        ),
        ok = application:set_env(opendsc, pseudonym_store_file, StorePath),
        {ok, Pseudonym} = opendsc_pseudonym:issue(Partner, Host, Realm, Ring, 30),
        ?assertEqual({ok, Host}, opendsc_pseudonym:resolve(Partner, Pseudonym, Realm, Ring))
    end).

expired_mapping_can_be_renewed_with_a_new_key_test() ->
    with_store(fun() ->
        Partner = <<"partner-renewal">>,
        Host = <<"mme.internal.example">>,
        Realm = <<"partner.example">>,
        OldRing = #{
            active_key_id => <<"a1">>,
            keys => #{<<"a1">> => crypto:strong_rand_bytes(32)}
        },
        NewRing = #{
            active_key_id => <<"b1">>,
            keys => #{<<"b1">> => crypto:strong_rand_bytes(32)}
        },
        {ok, OldPseudonym} = opendsc_pseudonym:issue(Partner, Host, Realm, OldRing, 30),
        Canonical = opendsc_pseudonym:canonical_host(Host),
        {ok, OldRecord} = opendsc_pseudonym_store:forward(Partner, Canonical),
        ExpiredRecord = OldRecord#{expires_at := erlang:system_time(second) - 1},
        ok = opendsc_state_store:put(
            {pseudonym_forward, Partner, Canonical}, ExpiredRecord
        ),
        ok = opendsc_state_store:put(
            {pseudonym_reverse, Partner, maps:get(key_id, OldRecord), maps:get(token, OldRecord)},
            ExpiredRecord
        ),
        {ok, NewPseudonym} = opendsc_pseudonym:issue(Partner, Host, Realm, NewRing, 30),
        ?assertNotEqual(OldPseudonym, NewPseudonym),
        restart_owned_state_store(),
        {ok, #{pseudonym := NewPseudonym}} =
            opendsc_pseudonym_store:forward(Partner, Canonical),
        ?assertEqual(
            {error, unknown_pseudonym},
            opendsc_pseudonym:resolve(Partner, OldPseudonym, Realm, NewRing)
        ),
        ?assertEqual(
            {ok, Host},
            opendsc_pseudonym:resolve(Partner, NewPseudonym, Realm, NewRing)
        )
    end).

test_ring() ->
    KeyId = <<"a1">>,
    #{active_key_id => KeyId, keys => #{KeyId => crypto:strong_rand_bytes(32)}}.

label_size(Pseudonym) ->
    [_KeyId, Token | _RealmLabels] =
        binary:split(Pseudonym, <<".">>, [global]),
    byte_size(Token).

with_store(Fun) ->
    Path = filename:join(
        "/tmp",
        "opendsc-pseudonym-test-" ++
            integer_to_list(erlang:unique_integer([positive])) ++ ".dets"
    ),
    PreviousPath = application:get_env(opendsc, pseudonym_store_file),
    ok = application:set_env(opendsc, pseudonym_store_file, Path),
    PreviousOwner = get(opendsc_pseudonym_test_store_owner),
    try
        case whereis(opendsc_state_store_ets) of
            undefined ->
                {ok, Pid} = opendsc_state_store_ets:start_link(),
                put(opendsc_pseudonym_test_store_owner, {started, Pid}),
                Fun();
            _ ->
                put(opendsc_pseudonym_test_store_owner, existing),
                Fun()
        end
    after
        case get(opendsc_pseudonym_test_store_owner) of
            {started, _} ->
                case whereis(opendsc_state_store_ets) of
                    undefined -> ok;
                    CurrentPid -> ok = gen_server:stop(CurrentPid)
                end;
            _ ->
                ok
        end,
        case PreviousOwner of
            undefined -> erase(opendsc_pseudonym_test_store_owner);
            _ -> put(opendsc_pseudonym_test_store_owner, PreviousOwner)
        end,
        case PreviousPath of
            {ok, ConfiguredPath} ->
                ok = application:set_env(opendsc, pseudonym_store_file, ConfiguredPath);
            undefined ->
                ok = application:unset_env(opendsc, pseudonym_store_file)
        end,
        _ = file:delete(Path)
    end.

restart_owned_state_store() ->
    case get(opendsc_pseudonym_test_store_owner) of
        {started, _} ->
            Pid = whereis(opendsc_state_store_ets),
            ok = gen_server:stop(Pid),
            {ok, NewPid} = opendsc_state_store_ets:start_link(),
            put(opendsc_pseudonym_test_store_owner, {started, NewPid}),
            ok;
        _ ->
            erlang:error(cannot_restart_shared_state_store)
    end.

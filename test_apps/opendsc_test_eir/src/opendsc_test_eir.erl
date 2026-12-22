-module(opendsc_test_eir).
-behaviour(necto_diameter_backend).
-moduledoc "Synthetic test-only S13 EIR backend with no real equipment identities.".

-export([handle_request/3]).

-doc """
Return deterministic EIR decisions for loopback tests. Outcomes are controlled
by `opendsc_test_eir_counter` and use synthetic request identifiers only.
""".
-spec handle_request(atom(), necto_diameter_backend:message(), map()) -> necto_diameter_backend:result().
handle_request('ECR', ['ECR' | Request], Context) ->
    ok = opendsc_test_eir_counter:increment(),
    Outcome = opendsc_test_eir_counter:outcome(),
    SessionId = maps:get('Session-Id', Request),
    Identity = maps:get(local_identity, Context),
    Realm = maps:get(local_realm, Context),
    decide(Outcome, SessionId, Identity, Realm);
handle_request(_Command, _Message, _Context) ->
    {result, 3001}.

decide({status, 3}, SessionId, Identity, Realm) ->
    answer(SessionId, Identity, Realm, 3);
decide({status, Status}, SessionId, Identity, Realm) ->
    answer(SessionId, Identity, Realm, Status);
decide({status, Status, Delay}, SessionId, Identity, Realm) ->
    timer:sleep(Delay),
    answer(SessionId, Identity, Realm, Status);
decide(unknown_equipment, _SessionId, _Identity, _Realm) ->
    {experimental_result, 10415, 5422};
decide(missing_status, SessionId, Identity, Realm) ->
    {answer, ['ECA' | maps:remove('Equipment-Status', answer_avps(SessionId, Identity, Realm, 0))]};
decide(wrong_session, SessionId, Identity, Realm) ->
    answer(<<SessionId/binary, ";wrong">>, Identity, Realm, 0);
decide(wrong_origin, SessionId, _Identity, Realm) ->
    answer(SessionId, <<"other-eir.example.net">>, Realm, 0);
decide(crash, _SessionId, _Identity, _Realm) ->
    erlang:error(synthetic_backend_failure);
decide(late, _SessionId, _Identity, _Realm) ->
    timer:sleep(300),
    {result, 2001}.

answer(SessionId, Identity, Realm, Status) ->
    {answer, ['ECA' | (answer_avps(SessionId, Identity, Realm, Status))]}.

answer_avps(SessionId, Identity, Realm, Status) ->
    #{
        'Session-Id' => SessionId,
        'Auth-Session-State' => 1,
        'Origin-Host' => Identity,
        'Origin-Realm' => Realm,
        'Result-Code' => 2001,
        'Equipment-Status' => Status
    }.

-module(opendsc_s13_backend_fixture).
-behaviour(necto_diameter_backend).
-moduledoc "Synthetic S13 backend outcomes for F18 dispatch tests.".

-export([handle_request/3, clear/0, count/0, reset/0, set_outcome/1]).

-spec handle_request(atom(), necto_diameter_backend:message(), map()) -> necto_diameter_backend:result().
handle_request('ECR', ['ECR' | RequestAvps], Context) ->
    ok = increment(),
    Outcome = maps:get(outcome, Context, persistent_term:get(outcome_key(), {status, 0})),
    Identity = maps:get(local_identity, Context),
    Realm = maps:get(local_realm, Context),
    SessionId = maps:get('Session-Id', RequestAvps),
    case Outcome of
        {status, Status} -> answer(Outcome, SessionId, Identity, Realm, Status);
        {status, Status, Delay} ->
            timer:sleep(Delay),
            answer(Outcome, SessionId, Identity, Realm, Status);
        missing_status ->
            Answer = answer_avps(Outcome, SessionId, Identity, Realm),
            {answer, ['ECA' | maps:remove('Equipment-Status', Answer)]};
        result_only -> {result, 2001};
        unknown_equipment -> {experimental_result, 10415, 5422};
        crash -> erlang:error(synthetic_backend_failure);
        late -> timer:sleep(300), {result, 2001};
        _ -> answer(Outcome, SessionId, Identity, Realm, 0)
    end.

clear() ->
    persistent_term:erase(outcome_key()),
    persistent_term:erase(count_key()),
    ok.

count() ->
    case persistent_term:get(count_key(), undefined) of
        undefined -> 0;
        Counter -> atomics:get(Counter, 1)
    end.

reset() ->
    persistent_term:put(count_key(), atomics:new(1, [])),
    persistent_term:put(outcome_key(), {status, 0}),
    ok.

set_outcome(Outcome) ->
    persistent_term:put(outcome_key(), Outcome),
    ok.

answer(Outcome, SessionId, Identity, Realm, Status) ->
    {answer, ['ECA' | (answer_avps(Outcome, SessionId, Identity, Realm))#{
        'Equipment-Status' => Status
    }]}.

answer_avps(Outcome, SessionId, Identity, Realm) ->
    #{
        'Session-Id' => session_id(Outcome, SessionId),
        'Auth-Session-State' => 1,
        'Origin-Host' => origin_host(Outcome, Identity),
        'Origin-Realm' => Realm,
        'Result-Code' => 2001
    }.

session_id(wrong_session, SessionId) ->
    <<SessionId/binary, ";wrong">>;
session_id(_Outcome, SessionId) ->
    SessionId.

origin_host(wrong_origin, _Identity) ->
    <<"other-eir.example.net">>;
origin_host(_Outcome, Identity) ->
    Identity.

increment() ->
    case persistent_term:get(count_key(), undefined) of
        undefined -> ok;
        Counter -> _ = atomics:add_get(Counter, 1, 1), ok
    end.

outcome_key() ->
    {?MODULE, outcome}.

count_key() ->
    {?MODULE, count}.

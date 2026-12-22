-module(opendsc_slh_backend_fixture).
-behaviour(necto_diameter_backend).
-moduledoc "Synthetic in-node HSS backend for F22 RIR/RIA tests.".

-export([handle_request/3, reset/0, set_outcome/1]).

-spec handle_request(atom(), necto_diameter_backend:message(), map()) -> necto_diameter_backend:result().
handle_request('RIR', ['RIR' | RequestAvps], Context) ->
    Outcome = maps:get(outcome, Context, persistent_term:get(outcome_key(), valid)),
    SessionId = maps:get('Session-Id', RequestAvps),
    case Outcome of
        crash ->
            {error, synthetic_hss_failure};
        late ->
            timer:sleep(300),
            {error, synthetic_late_answer};
        invalid_ria ->
            {error, synthetic_invalid_answer};
        missing_mme ->
            {error, synthetic_missing_mme};
        wrong_session ->
            {error, synthetic_wrong_session};
        _ ->
            valid_ria(SessionId, Context)
    end.

valid_ria(SessionId, Context) ->
    {answer, ['RIA' | (base_ria(SessionId, Context))#{'Serving-Node' => #{
        'MME-Name' => <<"mme.example.net">>,
        'MME-Realm' => <<"example.net">>
    }}]}.

base_ria(SessionId, Context) ->
    #{
        'Session-Id' => SessionId,
        'Auth-Session-State' => 1,
        'Origin-Host' => maps:get(local_identity, Context),
        'Origin-Realm' => maps:get(local_realm, Context),
        'Result-Code' => 2001
    }.

reset() ->
    persistent_term:erase(outcome_key()),
    ok.

set_outcome(Outcome) ->
    persistent_term:put(outcome_key(), Outcome),
    ok.

outcome_key() ->
    {?MODULE, outcome}.

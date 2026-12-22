-module(opendsc_backend_fixture).
-behaviour(necto_diameter_backend).
-moduledoc "Small backend behavior fixture for startup validation tests.".

-export([handle_request/3]).

-spec handle_request(atom(), necto_diameter_backend:message(), map()) -> necto_diameter_backend:result().
handle_request(_Command, Message, Context) ->
    case maps:get(outcome, Context, result) of
        answer ->
            [_Name | RequestAvps] = Message,
            {answer, ['ULA' | #{
                'Session-Id' => maps:get('Session-Id', RequestAvps),
                'Origin-Host' => maps:get(local_identity, Context),
                'Origin-Realm' => maps:get(local_realm, Context),
                'Auth-Session-State' => 1,
                'Result-Code' => 2001
            }]};
        result ->
            {result, 2001};
        experimental_result ->
            {experimental_result, 10415, 5001};
        mismatched_answer ->
            {answer, ['AIA' | #{}]};
        wrong_session_answer ->
            {answer, ['ULA' | #{
                'Session-Id' => <<"different-session">>,
                'Origin-Host' => maps:get(local_identity, Context),
                'Origin-Realm' => maps:get(local_realm, Context),
                'Auth-Session-State' => 1,
                'Result-Code' => 2001
            }]};
        malformed_answer ->
            {answer, []};
        crash ->
            erlang:error(backend_failure);
        late ->
            timer:sleep(100),
            {result, 2001};
        _ ->
            {result, 3002}
    end.

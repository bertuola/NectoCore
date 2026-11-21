-module(opendsc_backend_cx_fixture).
-behaviour(opendsc_backend).
-moduledoc "Synthetic Cx backend fixture for backend dispatch tests.".

-export([handle_request/3]).

-spec handle_request(atom(), opendsc_backend:message(), map()) -> opendsc_backend:result().
handle_request('UAR', ['UAR' | RequestAvps], Context) ->
    SessionId = maps:get('Session-Id', RequestAvps),
    AnswerSessionId =
        case maps:get(outcome, Context, valid_answer) of
            uncorrelated_answer -> <<"other-session">>;
            _ -> SessionId
        end,
    Answer = [
        'UAA'
        | #{
            'Session-Id' => AnswerSessionId,
            'Vendor-Specific-Application-Id' => #{
                'Vendor-Id' => 10415,
                'Auth-Application-Id' => [16777216]
            },
            'Auth-Session-State' => 1,
            'Origin-Host' => maps:get(local_identity, Context),
            'Origin-Realm' => maps:get(local_realm, Context),
            'Result-Code' => 2001
        }
    ],
    case maps:get(outcome, Context, valid_answer) of
        valid_answer -> {answer, Answer};
        invalid_answer -> {answer, ['UAA' | maps:remove('Result-Code', tl(Answer))]};
        uncorrelated_answer -> {answer, Answer}
    end.

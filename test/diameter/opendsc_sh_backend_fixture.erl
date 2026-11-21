-module(opendsc_sh_backend_fixture).
-behaviour(opendsc_backend).
-moduledoc "Synthetic Sh backend fixture for UDR/PUR/SNR answers and PNR originations.".

-export([handle_request/3]).

-spec handle_request(atom(), opendsc_backend:message(), map()) -> opendsc_backend:result().
handle_request(Command, [Command | RequestAvps], Context) when
    Command =:= 'UDR'; Command =:= 'PUR'; Command =:= 'SNR'
->
    SessionId = maps:get('Session-Id', RequestAvps, undefined),
    AnswerName =
        case Command of
            'UDR' -> 'UDA';
            'PUR' -> 'PUA';
            'SNR' -> 'SNA'
        end,
    Base = #{
        'Session-Id' => SessionId,
        'Vendor-Specific-Application-Id' => #{
            'Vendor-Id' => 10415,
            'Auth-Application-Id' => [16777217]
        },
        'Auth-Session-State' => 1,
        'Origin-Host' => maps:get(local_identity, Context),
        'Origin-Realm' => maps:get(local_realm, Context),
        'Result-Code' => 2001
    },
    case maps:get(outcome, Context, valid_answer) of
        valid_answer -> {answer, [AnswerName | Base]};
        invalid_answer -> {answer, [AnswerName | maps:remove('Result-Code', Base)]};
        timeout -> {error, timeout};
        failure -> {error, backend_failure};
        uncorrelated_answer -> {answer, [AnswerName | Base#{'Session-Id' => <<"other-session">>}]}
    end;
handle_request('PNR', ['PNR' | _], Context) ->
    case maps:get(outcome, Context, valid_answer) of
        timeout ->
            {error, timeout};
        failure ->
            {error, backend_failure};
        invalid_answer ->
            {answer, ['PNA' | #{'Result-Code' => 2001}]};
        _ ->
            {answer, [
                'PNA'
                | #{
                    'Session-Id' => maps:get('Session-Id', Context),
                    'Vendor-Specific-Application-Id' => #{
                        'Vendor-Id' => 10415,
                        'Auth-Application-Id' => [16777217]
                    },
                    'Auth-Session-State' => 1,
                    'Origin-Host' => maps:get(local_identity, Context),
                    'Origin-Realm' => maps:get(local_realm, Context),
                    'Result-Code' => 2001
                }
            ]}
    end.

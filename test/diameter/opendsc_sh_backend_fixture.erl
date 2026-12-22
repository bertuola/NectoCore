-module(opendsc_sh_backend_fixture).
-behaviour(necto_diameter_backend).
-moduledoc "Synthetic Sh backend fixture for UDR/PUR/SNR answers and PNR originations.".

-export([handle_request/3, originate_pnr/3]).

-doc "Originate a synthetic PNR through the same public API as an in-node backend.".
-spec originate_pnr(binary(), necto_diameter_backend:message(), opendsc:request_options()) ->
    opendsc:request_result().
originate_pnr(LocalIdentity, Message, Options) ->
    opendsc:request(LocalIdentity, sh, 'PNR', Message, Options).

-spec handle_request(atom(), necto_diameter_backend:message(), map()) -> necto_diameter_backend:result().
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
    case outcome(Context) of
        valid_answer -> {answer, [AnswerName | backend_state(Command, RequestAvps, Base)]};
        invalid_answer -> {answer, [AnswerName | maps:remove('Result-Code', Base)]};
        timeout ->
            timer:sleep(300),
            {error, timeout};
        failure -> {error, backend_failure};
        uncorrelated_answer -> {answer, [AnswerName | Base#{'Session-Id' => <<"other-session">>}]}
    end;
handle_request('PNR', ['PNR' | _], Context) ->
    case outcome(Context) of
        timeout ->
            timer:sleep(300),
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

outcome(Context) ->
    maps:get(outcome, Context, application:get_env(opendsc_sh_backend_fixture, outcome, valid_answer)).

backend_state(Command, Request, Base) ->
    case application:get_env(opendsc_sh_backend_fixture, state_table) of
        {ok, Table} ->
            case Command of
                'PUR' ->
                    true = ets:insert(Table, {profile, 1, maps:get('User-Data', Request)}),
                    Base;
                'SNR' ->
                    true = ets:insert(Table, {subscription, 1, maps:get('Session-Id', Request)}),
                    Base;
                'UDR' ->
                    case ets:lookup(Table, profile) of
                        [{profile, 1, Data}] -> Base#{'User-Data' => [Data]};
                        [] -> Base
                    end
            end;
        undefined ->
            Base
    end.

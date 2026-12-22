-module(opendsc_slg_backend_fixture).
-behaviour(necto_diameter_backend).
-moduledoc "Synthetic SLg backend fixture with request-local controlled outcomes.".

-export([handle_request/3, originate/4]).

-spec originate(binary(), atom(), necto_diameter_backend:message(), opendsc:request_options()) ->
    opendsc:request_result().
originate(LocalIdentity, Command, Message, Options) ->
    opendsc:request(LocalIdentity, slg, Command, Message, Options).

-spec handle_request(atom(), necto_diameter_backend:message(), map()) -> necto_diameter_backend:result().
handle_request(Command, [Command | RequestAvps], Context) when
    Command =:= 'Provide-Location-Request'; Command =:= 'Location-Report-Request'
->
    case
        maps:get(
            outcome,
            Context,
            application:get_env(opendsc_slg_backend_fixture, outcome, success)
        )
    of
        success ->
            {answer, answer(Command, RequestAvps, Context)};
        invalid_answer ->
            {answer, [answer_name(Command) | #{'Result-Code' => 2001}]};
        uncorrelated_answer ->
            {answer, [
                answer_name(Command)
                | (answer_avps(Command, RequestAvps, Context))#{
                    'Session-Id' => <<"unrelated-session">>
                }
            ]};
        timeout ->
            timer:sleep(maps:get(timeout_ms, Context, 1000) + 100),
            {error, timeout};
        crash ->
            erlang:error(backend_failure);
        {result, Code} ->
            {result, Code}
    end.

answer(Command, RequestAvps, Context) ->
    [answer_name(Command) | answer_avps(Command, RequestAvps, Context)].

answer_avps(Command, RequestAvps, Context) ->
    Base = #{
        'Session-Id' => maps:get('Session-Id', RequestAvps),
        'Auth-Session-State' => 1,
        'Origin-Host' => maps:get(local_identity, Context),
        'Origin-Realm' => maps:get(local_realm, Context),
        'Result-Code' => 2001
    },
    case Command of
        'Provide-Location-Request' -> Base#{'Location-Estimate' => <<"synthetic-location">>};
        'Location-Report-Request' -> Base#{'LRA-Flags' => 0}
    end.

answer_name('Provide-Location-Request') -> 'Provide-Location-Answer';
answer_name('Location-Report-Request') -> 'Location-Report-Answer'.

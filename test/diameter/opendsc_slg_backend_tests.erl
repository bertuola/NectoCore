-module(opendsc_slg_backend_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

backend_answers_are_valid_and_correlated_test() ->
    with_diameter(fun() ->
        lists:foreach(
            fun({Command, AnswerName}) ->
                Request = request(Command),
                Context = context(),
                {ok, {answer, [AnswerName | AnswerAvps]}} =
                    opendsc_backend_dispatch:invoke(
                        opendsc_slg_backend_fixture, Command, Request, Context, 1000
                    ),
                ?assertEqual(
                    maps:get('Session-Id', request_avps(Request)),
                    maps:get('Session-Id', AnswerAvps)
                ),
                ?assertEqual(1, maps:get('Auth-Session-State', AnswerAvps))
            end,
            [
                {'Provide-Location-Request', 'Provide-Location-Answer'},
                {'Location-Report-Request', 'Location-Report-Answer'}
            ]
        )
    end).

backend_invalid_answers_fail_closed_test() ->
    with_diameter(fun() ->
        Request = request('Provide-Location-Request'),
        lists:foreach(
            fun(Outcome) ->
                ?assertEqual(
                    {error, invalid_backend_result},
                    opendsc_backend_dispatch:invoke(
                        opendsc_slg_backend_fixture,
                        'Provide-Location-Request',
                        Request,
                        (context())#{outcome => Outcome},
                        1000
                    )
                )
            end,
            [invalid_answer, uncorrelated_answer]
        )
    end).

backend_failures_and_deadlines_never_return_success_test() ->
    with_diameter(fun() ->
        Request = request('Location-Report-Request'),
        lists:foreach(
            fun({Outcome, Expected}) ->
                Invoke = opendsc_backend_dispatch:invoke(
                    opendsc_slg_backend_fixture,
                    'Location-Report-Request',
                    Request,
                    (context())#{outcome => Outcome, timeout_ms => 20},
                    20
                ),
                ?assertEqual(
                    Expected,
                    opendsc_backend_dispatch:reply(
                        'Location-Report-Request',
                        Request,
                        Invoke,
                        context()
                    )
                )
            end,
            [{crash, {answer_message, 5012}}, {timeout, {answer_message, 3004}}]
        )
    end).

base_result_builds_a_valid_slg_answer_test() ->
    with_diameter(fun() ->
        Request = request('Provide-Location-Request'),
        Context = context(),
        {reply, ['Provide-Location-Answer' | Answer]} = opendsc_backend_dispatch:reply(
            'Provide-Location-Request',
            Request,
            {ok, {result, 2001}},
            Context
        ),
        ?assertEqual(<<"slg-mme.example.net;slg;1">>, maps:get('Session-Id', Answer)),
        ?assertEqual(1, maps:get('Auth-Session-State', Answer)),
        #diameter_packet{bin = Wire} = diameter_codec:encode(
            opendsc_slg_r19, ['Provide-Location-Answer' | Answer]
        ),
        ?assertMatch(#diameter_packet{}, diameter_codec:decode(opendsc_slg_r19, Wire))
    end).

request(Command) ->
    CommandFields = #{
        'Session-Id' => <<"slg-mme.example.net;slg;1">>,
        'Auth-Session-State' => 1,
        'Origin-Host' => <<"slg-mme.example.net">>,
        'Origin-Realm' => <<"example.net">>,
        'Destination-Host' => <<"opendsc.example.net">>,
        'Destination-Realm' => <<"example.net">>
    },
    ApplicationFields =
        case Command of
            'Provide-Location-Request' ->
                #{
                    'SLg-Location-Type' => 0,
                    'LCS-EPS-Client-Name' => #{'LCS-Name-String' => <<"test-gmlc">>},
                    'LCS-Client-Type' => 0
                };
            'Location-Report-Request' ->
                #{'Location-Event' => 0}
        end,
    [Command | maps:merge(CommandFields, ApplicationFields)].

request_avps([_Command | Avps]) ->
    Avps.

context() ->
    #{
        application_id => 16777255,
        dictionary => opendsc_slg_r19,
        local_identity => <<"opendsc.example.net">>,
        local_realm => <<"example.net">>
    }.

with_diameter(Fun) ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Fun()
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

-module(opendsc_s13_backend_tests).
-include_lib("eunit/include/eunit.hrl").

valid_equipment_statuses_test() ->
    with_diameter(fun() ->
        lists:foreach(
            fun(Status) ->
                {ok, {answer, ['ECA' | Answer]}} = invoke({status, Status}),
                ?assertEqual(Status, maps:get('Equipment-Status', Answer))
            end,
            [0, 1, 2]
        )
    end).

unknown_equipment_is_experimental_result_test() ->
    with_diameter(fun() ->
        Request = request(),
        Context = context(unknown_equipment),
        {ok, {experimental_result, 10415, 5422}} = opendsc_backend_dispatch:invoke(
            opendsc_s13_backend_fixture, 'ECR', Request, Context, 1000
        ),
        ?assertMatch(
            {reply, ['ECA' | #{
                'Auth-Session-State' := 1,
                'Experimental-Result' := [#{
                    'Vendor-Id' := 10415,
                    'Experimental-Result-Code' := 5422
                }]
            }]},
            opendsc_backend_dispatch:reply(
                'ECR', Request, {ok, {experimental_result, 10415, 5422}}, Context
            )
        )
    end).

malformed_or_uncorrelated_success_answers_are_rejected_test() ->
    with_diameter(fun() ->
        lists:foreach(
            fun(Outcome) ->
                ?assertEqual({error, invalid_backend_result}, invoke(Outcome))
            end,
            [missing_status, {status, 3}, wrong_session, wrong_origin]
        )
    end).

result_only_success_does_not_create_equipment_decision_test() ->
    with_diameter(fun() ->
        ?assertEqual({error, invalid_backend_result}, invoke(result_only)),
        ?assertEqual(
            {answer_message, 5012},
            opendsc_backend_dispatch:reply(
                'ECR',
                request(),
                {ok, {result, 2001}},
                context(result_only)
            )
        )
    end).

backend_crash_and_deadline_are_explicit_test() ->
    with_diameter(fun() ->
        ?assertMatch({error, {backend_crashed, _}}, invoke(crash)),
        ?assertEqual({error, timeout}, invoke(late, 5))
    end).

invoke(Outcome) ->
    invoke(Outcome, 1000).

invoke(Outcome, Timeout) ->
    opendsc_backend_dispatch:invoke(
        opendsc_s13_backend_fixture,
        'ECR',
        request(),
        context(Outcome),
        Timeout
    ).

request() ->
    ['ECR' | #{
        'Session-Id' => <<"mme.example.net;s13;synthetic">>,
        'Auth-Session-State' => 1,
        'Origin-Host' => <<"mme.example.net">>,
        'Origin-Realm' => <<"example.net">>,
        'Destination-Realm' => <<"eir.example.net">>,
        'Terminal-Information' => #{'IMEI' => <<"12345678901234">>}
    }].

context(Outcome) ->
    #{
        application_id => 16777252,
        dictionary => opendsc_s13_r19,
        local_identity => <<"eir.example.net">>,
        local_realm => <<"example.net">>,
        outcome => Outcome
    }.

with_diameter(Fun) ->
    {ok, Started} = application:ensure_all_started(diameter),
    try Fun()
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

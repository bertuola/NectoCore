-module(opendsc_slh_backend_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

valid_ria_is_correlated_test() ->
    with_diameter(fun() ->
        Request = request(),
        Context = context(valid),
        {answer, ['RIA' | AnswerAvps]} =
            opendsc_slh_backend_fixture:handle_request('RIR', Request, Context),
        {ok, {answer, ['RIA' | AnswerAvps]}} =
            opendsc_backend_dispatch:invoke(
                opendsc_slh_backend_fixture, 'RIR', Request, Context, 1000
            ),
        ?assertEqual(
            maps:get('Session-Id', maps:from_list(request_fields(Request))),
            maps:get('Session-Id', AnswerAvps)
        )
    end).

failure_outcomes_never_return_ria_success_test() ->
    with_diameter(fun() ->
        lists:foreach(
            fun(Outcome) ->
                ?assertMatch(
                    {error, _},
                    opendsc_backend_dispatch:invoke(
                        opendsc_slh_backend_fixture, 'RIR', request(), context(Outcome), 100
                    )
                )
            end,
            [crash, late, invalid_ria, missing_mme, wrong_session]
        )
    end).

request() ->
    ['RIR' | #{
        'Session-Id' => <<"gmlc.example.net;slh;synthetic">>,
        'Auth-Session-State' => 1,
        'Origin-Host' => <<"gmlc.example.net">>,
        'Origin-Realm' => <<"example.net">>,
        'Destination-Host' => <<"opendsc.example.net">>,
        'Destination-Realm' => <<"example.net">>,
        'User-Name' => <<"001010123456789">>
    }].

context(Outcome) ->
    #{
        application_id => 16777291,
        dictionary => opendsc_slh_r19,
        local_identity => <<"opendsc.example.net">>,
        local_realm => <<"example.net">>,
        outcome => Outcome
    }.

request_fields(['RIR' | Fields]) ->
    maps:to_list(Fields).

with_diameter(Fun) ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        Fun()
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

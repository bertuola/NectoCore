-module(opendsc_backend_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

valid_backend_module_test() ->
    ?assertEqual(ok, necto_diameter_backend:validate(opendsc_backend_fixture)).

hosted_service_outbound_callback_export_test() ->
    {module, opendsc_diameter_cb} = code:ensure_loaded(opendsc_diameter_cb),
    ?assert(erlang:function_exported(opendsc_diameter_cb, pick_peer, 5)).

unavailable_backend_module_test() ->
    ?assertMatch(
        {error, {module_unavailable, _}},
        necto_diameter_backend:validate(opendsc_backend_missing_f13_fixture)
    ).

module_without_backend_behaviour_test() ->
    ?assertEqual(
        {error, missing_backend_behaviour},
        necto_diameter_backend:validate(opendsc_config)
    ).

unsupported_backend_application_test() ->
    ?assertEqual(
        {error, {invalid_backend, <<"hss">>, {unsupported_application, 1}}},
        opendsc_service:test_validate_backends([
            #{id => <<"hss">>, module => opendsc_backend_fixture, applications => [1]}
        ])
    ).

hosted_service_specs_test() ->
    Primary = <<"opendsc.example.net">>,
    Hosted = <<"hss.example.net">>,
    ?assertEqual(
        [
            #{
                identity => Primary,
                service => opendsc,
                applications => [16#FFFFFFFF]
            },
            #{
                identity => Hosted,
                service => {opendsc, Hosted},
                applications => [16777251]
            }
        ],
        opendsc_service:test_hosted_service_specs(
            #{origin_host => Primary},
            [#{local_identity => Hosted, applications => [16777251]}]
        )
    ).

generic_application_result_answer_construction_test() ->
    with_diameter(fun() ->
        Request = ['TST-Request' | #{
            'Session-Id' => <<"mme.example.net;generic-1">>
        }],
        Context = #{
            application_id => 424242,
            dictionary => opendsc_backend_test,
            local_identity => <<"hss.example.net">>,
            local_realm => <<"example.net">>
        },
        {ok, {answer, Answer}} = opendsc_backend_dispatch:invoke(
            opendsc_backend_generic_fixture,
            'TST-Request',
            Request,
            Context,
            1000
        ),
        ['TST-Answer' | _AnswerAvps] = Answer,
        ?assertMatch(#diameter_packet{}, diameter_codec:encode(opendsc_backend_test, Answer)),
        {reply, ResultAnswer} = opendsc_backend_dispatch:reply(
            'TST-Request', Request, {ok, {result, 2001}}, Context
        ),
        ['TST-Answer' | ResultAvps] = ResultAnswer,
        ?assertEqual(2001, maps:get('Result-Code', ResultAvps)),
        ?assertEqual(<<"hss.example.net">>, maps:get('Origin-Host', ResultAvps)),
        ?assertMatch(
            #diameter_packet{},
            diameter_codec:encode(opendsc_backend_test, ResultAnswer)
        )
    end).

sh_backend_answer_validation_test() ->
    with_diameter(fun() ->
        Context = #{
            application_id => 16777217,
            dictionary => opendsc_sh_r19,
            local_identity => <<"hss.example.net">>,
            local_realm => <<"example.net">>
        },
        lists:foreach(
            fun({Command, AnswerName}) ->
                Request = [Command | #{'Session-Id' => <<"synthetic-sh-session">>}],
                ?assertMatch(
                    {ok, {answer, [AnswerName | _]}},
                    opendsc_backend_dispatch:invoke(
                        opendsc_sh_backend_fixture, Command, Request, Context, 1000
                    )
                ),
                lists:foreach(
                    fun(Outcome) ->
                        ?assertEqual(
                            {error, invalid_backend_result},
                            opendsc_backend_dispatch:invoke(
                                opendsc_sh_backend_fixture,
                                Command,
                                Request,
                                Context#{outcome => Outcome},
                                1000
                            )
                        )
                    end,
                    [invalid_answer, uncorrelated_answer]
                )
            end,
            [{'UDR', 'UDA'}, {'PUR', 'PUA'}, {'SNR', 'SNA'}]
        )
    end).

sh_backend_pnr_origin_uses_public_request_api_test() ->
    Message = ['PNR' | #{'Session-Id' => <<"synthetic-session">>}],
    ?assertEqual(
        {error, invalid_options},
        opendsc_sh_backend_fixture:originate_pnr(
            <<"hss.example.net">>, Message, [{timeout, 1}]
        )
    ).

cx_backend_answer_validation_test() ->
    with_diameter(fun() ->
        Request = ['UAR' | #{
            'Session-Id' => <<"icscf.example.net;cx;1">>,
            'Destination-Host' => [<<"hss.example.net">>]
        }],
        Context = cx_backend_context(),
        {ok, {answer, ['UAA' | AnswerAvps]}} = opendsc_backend_dispatch:invoke(
            opendsc_backend_cx_fixture,
            'UAR',
            Request,
            Context#{outcome => valid_answer},
            1000
        ),
        ?assertEqual(<<"icscf.example.net;cx;1">>, maps:get('Session-Id', AnswerAvps)),
        ?assertEqual(
            {error, invalid_backend_result},
            opendsc_backend_dispatch:invoke(
                opendsc_backend_cx_fixture,
                'UAR',
                Request,
                Context#{outcome => invalid_answer},
                1000
            )
        ),
        ?assertEqual(
            {error, invalid_backend_result},
            opendsc_backend_dispatch:invoke(
                opendsc_backend_cx_fixture,
                'UAR',
                Request,
                Context#{outcome => uncorrelated_answer},
                1000
            )
        )
    end).

cx_backend_result_and_deadline_mapping_test() ->
    with_diameter(fun() ->
        Context = cx_backend_context(),
        NamedRequest = ['UAR' | #{
            'Session-Id' => <<"icscf.example.net;cx;2">>,
            'Destination-Host' => [<<"hss.example.net">>]
        }],
        RealmRequest = ['UAR' | #{
            'Session-Id' => <<"icscf.example.net;cx;3">>,
            'Destination-Realm' => <<"example.net">>
        }],
        ?assertMatch(
            {reply, ['UAA' | _]},
            opendsc_backend_dispatch:reply(
                'UAR', NamedRequest, {ok, {result, 2001}}, Context
            )
        ),
        ?assertMatch(
            {reply, ['UAA' | _]},
            opendsc_backend_dispatch:reply(
                'UAR',
                NamedRequest,
                {ok, {experimental_result, 10415, 5001}},
                Context
            )
        ),
        ?assertEqual(
            {answer_message, 3004},
            opendsc_backend_dispatch:reply(
                'UAR', NamedRequest, {error, timeout}, Context
            )
        ),
        ?assertEqual(
            {answer_message, 5012},
            opendsc_backend_dispatch:reply(
                'UAR', RealmRequest, {error, timeout}, Context
            )
        )
    end).

cx_backend_context() ->
    #{
        application_id => 16777216,
        dictionary => opendsc_cx_r19,
        local_identity => <<"hss.example.net">>,
        local_realm => <<"example.net">>
    }.

local_backend_identity_selection_test() ->
    Backend = #{
        id => <<"hss">>,
        local_identity => <<"hss.example.net">>,
        applications => [16777251]
    },
    ?assertEqual(
        {ok, Backend},
        opendsc_diameter_cb:test_local_backend([Backend], <<"HSS.EXAMPLE.NET">>, 16777251)
    ),
    ?assertEqual(none, opendsc_diameter_cb:test_local_backend([Backend], <<"mme.example.net">>, 16777251)),
    ?assertEqual(none, opendsc_diameter_cb:test_local_backend([Backend], <<"hss.example.net">>, 1)).

backend_result_answer_construction_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        backend_result_answer_construction()
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

unknown_command_result_answer_test() ->
    with_diameter(fun() ->
        Request = ['Unknown-Request' | #{}],
        Context = #{
            local_identity => <<"hss.example.net">>,
            local_realm => <<"example.net">>
        },
        ?assertEqual(
            {answer_message, 5012},
            opendsc_backend_dispatch:reply(
                'Unknown-Request', Request, {ok, {result, 2001}}, Context
            )
        )
    end).

backend_result_answer_construction() ->
    Request = ['ULR' | #{'Session-Id' => <<"mme.example.net;1">>}],
    Context = #{
        local_identity => <<"hss.example.net">>,
        local_realm => <<"example.net">>,
        application_id => 16777251
    },
    ResultReply = opendsc_backend_dispatch:reply(
        'ULR', Request, {ok, {result, 2001}}, Context
    ),
    ?assertEqual(
        {reply, ['ULA' | #{
            'Session-Id' => <<"mme.example.net;1">>,
            'Origin-Host' => <<"hss.example.net">>,
            'Origin-Realm' => <<"example.net">>,
            'Auth-Session-State' => 1,
            'Result-Code' => 2001
        }]},
        ResultReply
    ),
    {reply, ResultMessage} = ResultReply,
    ?assertMatch(#diameter_packet{}, diameter_codec:encode(opendsc_s6a_r19, ResultMessage)),
    ExperimentalReply = opendsc_backend_dispatch:reply(
        'ULR', Request, {ok, {experimental_result, 10415, 5001}}, Context
    ),
    ?assertEqual(
        {reply, ['ULA' | #{
            'Session-Id' => <<"mme.example.net;1">>,
            'Origin-Host' => <<"hss.example.net">>,
            'Origin-Realm' => <<"example.net">>,
            'Auth-Session-State' => 1,
            'Experimental-Result' => [#{
                'Vendor-Id' => 10415,
                'Experimental-Result-Code' => 5001
            }]
        }]},
        ExperimentalReply
    ),
    {reply, ExperimentalMessage} = ExperimentalReply,
    ?assertMatch(
        #diameter_packet{}, diameter_codec:encode(opendsc_s6a_r19, ExperimentalMessage)
    ).

backend_behaviour_without_callback_test() ->
    Module = opendsc_backend_incomplete_fixture,
    Forms = [
        {attribute, 1, module, Module},
        {attribute, 1, behaviour, necto_diameter_backend}
    ],
    {ok, Module, Binary, _Warnings} = compile:forms(Forms, [binary, return_warnings]),
    {module, Module} = code:load_binary(Module, "opendsc_backend_incomplete_fixture.erl", Binary),
    try
        ?assertEqual({error, missing_handle_request}, necto_diameter_backend:validate(Module))
    after
        _ = code:delete(Module),
        _ = code:purge(Module)
    end.

backend_answer_outcomes_test() ->
    with_diameter(fun backend_answer_outcomes/0).

backend_answer_outcomes() ->
    Message = ['ULR' | #{'Session-Id' => <<"mme.example.net;1">>}],
    ?assertEqual(
        {ok, {answer, ['ULA' | #{
            'Session-Id' => <<"mme.example.net;1">>,
            'Origin-Host' => <<"hss.example.net">>,
            'Origin-Realm' => <<"example.net">>,
            'Auth-Session-State' => 1,
            'Result-Code' => 2001
        }]}},
        opendsc_backend_dispatch:invoke(
            opendsc_backend_fixture,
            'ULR',
            Message,
            #{
                outcome => answer,
                local_identity => <<"hss.example.net">>,
                local_realm => <<"example.net">>
            },
            1000
        )
    ),
    ?assertEqual(
        {ok, {result, 2001}},
        opendsc_backend_dispatch:invoke(
            opendsc_backend_fixture, 'ULR', Message, #{outcome => result}, 1000
        )
    ),
    ?assertEqual(
        {ok, {experimental_result, 10415, 5001}},
        opendsc_backend_dispatch:invoke(
            opendsc_backend_fixture, 'ULR', Message, #{outcome => experimental_result}, 1000
        )
    ).

backend_rejects_malformed_and_mismatched_answers_test() ->
    with_diameter(fun backend_rejects_malformed_and_mismatched_answers/0).

backend_rejects_malformed_and_mismatched_answers() ->
    Message = ['ULR' | #{}],
    ?assertEqual(
        {error, invalid_backend_result},
        opendsc_backend_dispatch:invoke(
            opendsc_backend_fixture, 'ULR', Message, #{outcome => malformed_answer}, 1000
        )
    ),
    ?assertEqual(
        {error, invalid_backend_result},
        opendsc_backend_dispatch:invoke(
            opendsc_backend_fixture, 'ULR', Message, #{outcome => mismatched_answer}, 1000
        )
    ),
    ?assertEqual(
        {error, invalid_backend_result},
        opendsc_backend_dispatch:invoke(
            opendsc_backend_fixture,
            'ULR',
            Message,
            #{
                outcome => wrong_session_answer,
                local_identity => <<"hss.example.net">>,
                local_realm => <<"example.net">>
            },
            1000
        )
    ).

backend_crash_and_deadline_are_distinct_test() ->
    with_diameter(fun backend_crash_and_deadline_are_distinct/0).

backend_crash_timeout_race_has_one_outcome_test() ->
    with_diameter(fun() ->
        Message = ['ULR' | #{}],
        Outcomes = [
            opendsc_backend_dispatch:invoke(
                opendsc_backend_fixture, 'ULR', Message, #{outcome => crash}, 1
            )
         || _ <- lists:seq(1, 20)
        ],
        ?assert(
            lists:all(
                fun
                    ({error, timeout}) -> true;
                    ({error, {backend_crashed, _Class}}) -> true;
                    (_) -> false
                end,
                Outcomes
            )
        )
    end).

backend_crash_and_deadline_are_distinct() ->
    Message = ['ULR' | #{}],
    ?assertMatch(
        {error, {backend_crashed, _}},
        opendsc_backend_dispatch:invoke(
            opendsc_backend_fixture, 'ULR', Message, #{outcome => crash}, 1000
        )
    ),
    ?assertEqual(
        {error, timeout},
        opendsc_backend_dispatch:invoke(
            opendsc_backend_fixture, 'ULR', Message, #{outcome => late}, 10
        )
    ),
    receive
        {backend_result, _} -> error(late_backend_result_leaked)
    after 0 ->
        ok
    end.

with_diameter(Fun) ->
    {ok, Started} = application:ensure_all_started(diameter),
    try Fun()
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

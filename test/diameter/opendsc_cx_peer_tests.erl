-module(opendsc_cx_peer_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

synthetic_peers_exchange_over_sctp_test_() ->
    {timeout, 45, fun synthetic_peers_exchange_over_sctp/0}.

synthetic_peers_exchange_over_sctp() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        {ok, Hss0} = opendsc_cx_peer:start(hss, self()),
        try
            {ok, Hss} = opendsc_cx_peer:listen(Hss0),
            {ok, Scscf0} = opendsc_cx_peer:start(scscf, self()),
            try
                {ok, Scscf} = opendsc_cx_peer:connect_to(
                    Scscf0, {127, 0, 0, 1}, maps:get(port, Hss)
                ),
                lists:foreach(
                    fun({Request, Answer}) ->
                        Packet = opendsc_cx_peer:call(Scscf, Request, maps:get(identity, Hss)),
                        ?assertMatch(#diameter_packet{errors = [], msg = [Answer | _]}, Packet),
                        ?assertEqual(ok, necto_diameter_cx_validation:validate(Packet, answer)),
                        assert_answer_content(Answer, Packet)
                    end,
                    [{'UAR', 'UAA'}, {'SAR', 'SAA'}, {'LIR', 'LIA'}, {'MAR', 'MAA'}]
                ),
                lists:foreach(
                    fun({Request, Answer}) ->
                        Packet = opendsc_cx_peer:call(Hss, Request, maps:get(identity, Scscf)),
                        ?assertMatch(#diameter_packet{errors = [], msg = [Answer | _]}, Packet)
                    end,
                    [{'RTR', 'RTA'}, {'PPR', 'PPA'}]
                ),
                ?assertEqual(4, opendsc_cx_peer:request_count(Hss)),
                ?assertEqual(2, opendsc_cx_peer:request_count(Scscf)),
                {ok, Icscf0} = opendsc_cx_peer:start(icscf, self()),
                try
                    {ok, Icscf} = opendsc_cx_peer:connect_to(
                        Icscf0, {127, 0, 0, 1}, maps:get(port, Hss)
                    ),
                    ?assertMatch(
                        #diameter_packet{errors = [], msg = ['UAA' | _]},
                        opendsc_cx_peer:call(Icscf, 'UAR', maps:get(identity, Hss))
                    ),
                    ?assertEqual(5, opendsc_cx_peer:request_count(Hss)),
                    ?assertEqual(0, opendsc_cx_peer:request_count(Icscf)),
                    ?assertNotEqual(
                        maps:get(private_identity, Scscf), maps:get(private_identity, Icscf)
                    ),
                    ok = opendsc_cx_peer:set_response(Hss, failure),
                    #diameter_packet{msg = ['UAA' | Failure]} = opendsc_cx_peer:call(
                        Icscf, 'UAR', maps:get(identity, Hss)
                    ),
                    ?assertEqual([5012], maps:get('Result-Code', Failure)),
                    ok = opendsc_cx_peer:set_response(Hss, normal),
                    ok = opendsc_cx_peer:delay_response(Hss, 20),
                    ?assertMatch(
                        #diameter_packet{errors = [], msg = ['UAA' | _]},
                        opendsc_cx_peer:call(Icscf, 'UAR', maps:get(identity, Hss))
                    ),
                    ?assertEqual(7, opendsc_cx_peer:request_count(Hss)),
                    ok = opendsc_cx_peer:set_response(Hss, missing_session_state),
                    ?assertMatch(
                        #diameter_packet{errors = [_ | _]},
                        opendsc_cx_peer:call(Icscf, 'UAR', maps:get(identity, Hss))
                    )
                after
                    opendsc_cx_peer:stop(Icscf0)
                end
            after
                opendsc_cx_peer:stop(Scscf0)
            end
        after
            opendsc_cx_peer:stop(Hss0)
        end
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

assert_answer_content('SAA', #diameter_packet{msg = [_ | Fields]}) ->
    ?assertMatch([_], maps:get('User-Data', Fields, [])),
    ?assertMatch([_], maps:get('Charging-Information', Fields, []));
assert_answer_content('MAA', #diameter_packet{msg = [_ | Fields]}) ->
    ?assertEqual([1], maps:get('SIP-Number-Auth-Items', Fields)),
    ?assertMatch([_], maps:get('SIP-Auth-Data-Item', Fields, []));
assert_answer_content(_, _) ->
    ok.

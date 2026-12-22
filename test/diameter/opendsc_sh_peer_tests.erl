-module(opendsc_sh_peer_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

request_builders_cover_all_procedures_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    Peer = #{
        identity => <<"as.example.net">>,
        session_id => <<"synthetic-session">>,
        public_identity => <<"sip:synthetic@example.net">>,
        profile => <<"synthetic-profile">>
    },
    try
        lists:foreach(
            fun(Command) ->
                Message = opendsc_sh_peer:request_message(Peer, Command, <<"target.example.net">>),
                #diameter_packet{bin = Wire} = diameter_codec:encode(opendsc_sh_r19, Message),
                Packet = diameter_codec:decode(opendsc_sh_r19, Wire),
                ?assertEqual(ok, necto_diameter_sh_validation:validate(Packet, request))
            end,
            ['UDR', 'PUR', 'SNR', 'PNR']
        )
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

tcp_peers_exchange_sh_requests_test_() ->
    {timeout, 15, fun() ->
        {ok, Started} = application:ensure_all_started(diameter),
        {ok, Hss} = opendsc_sh_peer:start(hss, self()),
        {ok, As} = opendsc_sh_peer:start(application_server, self()),
        try
            {ok, Listener} = opendsc_sh_peer:listen(Hss, tcp),
            {ok, Connected} = opendsc_sh_peer:connect_to(
                As, {127, 0, 0, 1}, maps:get(port, Listener), tcp
            ),
            lists:foreach(
                fun(Command) ->
                    Answer = opendsc_sh_peer:call(Connected, Command, maps:get(identity, Hss)),
                    ?assertMatch(#diameter_packet{}, Answer),
                    ?assertEqual(ok, necto_diameter_sh_validation:validate(Answer, answer)),
                    assert_correlated(hss, Answer)
                end,
                ['UDR', 'PUR', 'SNR']
            ),
            Notification = opendsc_sh_peer:call(Listener, 'PNR', maps:get(identity, As)),
            ?assertMatch(#diameter_packet{}, Notification),
            ?assertEqual(ok, necto_diameter_sh_validation:validate(Notification, answer)),
            assert_correlated(application_server, Notification),
            ?assertEqual(3, opendsc_sh_peer:request_count(Hss)),
            ?assertEqual(1, opendsc_sh_peer:request_count(As))
        after
            opendsc_sh_peer:stop(As),
            opendsc_sh_peer:stop(Hss),
            lists:foreach(fun application:stop/1, lists:reverse(Started))
        end
    end}.

connection_timeout_is_reported_test_() ->
    {timeout, 10, fun() ->
        {ok, Started} = application:ensure_all_started(diameter),
        {ok, Socket} = gen_tcp:listen(0, [{ip, {127, 0, 0, 1}}, {active, false}]),
        {ok, {_Address, Port}} = inet:sockname(Socket),
        {ok, Peer} = opendsc_sh_peer:start(application_server, self()),
        try
            ?assertEqual(
                {error, connection_timeout},
                opendsc_sh_peer:connect_to(Peer, {127, 0, 0, 1}, Port, tcp)
            )
        after
            opendsc_sh_peer:stop(Peer),
            gen_tcp:close(Socket),
            lists:foreach(fun application:stop/1, lists:reverse(Started))
        end
    end}.

assert_correlated(Role, #diameter_packet{header = AnswerHeader}) ->
    receive
        {sh_peer_request, Role, #diameter_packet{header = RequestHeader}} ->
            ?assertEqual(
                RequestHeader#diameter_header.hop_by_hop_id,
                AnswerHeader#diameter_header.hop_by_hop_id
            ),
            ?assertEqual(
                RequestHeader#diameter_header.end_to_end_id,
                AnswerHeader#diameter_header.end_to_end_id
            )
    after 1000 ->
        ?assert(false)
    end.

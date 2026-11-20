-module(opendsc_s13_peer_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("diameter/include/diameter.hrl").

synthetic_mme_and_sgsn_have_unique_markers_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        {ok, Mme} = opendsc_s13_peer:start(mme, self()),
        {ok, Sgsn} = opendsc_s13_peer:start(sgsn, self()),
        try
            ?assertNotEqual(
                opendsc_s13_peer:terminal_imei(Mme),
                opendsc_s13_peer:terminal_imei(Sgsn)
            ),
            ?assertMatch(
                {diameter_packet, _, _, _, _, _, _},
                diameter_codec:encode(
                    opendsc_s13_r19, opendsc_s13_peer:request_message(Mme)
                )
            )
        after
            ok = opendsc_s13_peer:stop(Sgsn),
            ok = opendsc_s13_peer:stop(Mme)
        end
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

eir_loopback_counts_each_received_request_test() ->
    {ok, Started} = application:ensure_all_started(diameter),
    try
        {ok, Eir0} = opendsc_s13_peer:start(eir, self()),
        {ok, Eir} = opendsc_s13_peer:listen(Eir0),
        {ok, Mme0} = opendsc_s13_peer:start(mme, self()),
        {ok, Mme} = opendsc_s13_peer:connect_to(
            Mme0,
            {127, 0, 0, 1},
            maps:get(port, Eir)
        ),
        try
            #diameter_packet{} = opendsc_s13_peer:call(Mme),
            ?assertEqual(1, opendsc_s13_peer:request_count(Eir)),
            ?assertEqual(0, opendsc_s13_peer:request_count(Mme))
        after
            ok = opendsc_s13_peer:stop(Mme),
            ok = opendsc_s13_peer:stop(Eir)
        end
    after
        lists:foreach(fun application:stop/1, lists:reverse(Started))
    end.

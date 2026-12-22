-module(opendsc_sctp_params_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("kernel/include/inet_sctp.hrl").

runtime_provenance_test() ->
    ?assertEqual(ok, necto_diameter_sctp_params:runtime_eligible("29", {ok, <<"29.1.2\n">>})),
    lists:foreach(
        fun({Release, Version}) ->
            ?assertEqual(
                {error, sctp_requires_otp_29_1_2},
                necto_diameter_sctp_params:runtime_eligible(Release, Version)
            )
        end,
        [
            {"29", {ok, <<"29.0.1">>}},
            {"29", {ok, <<"29.0.2">>}},
            {"29", {ok, <<"29.1.3">>}},
            {"28", {ok, <<"29.1.2">>}},
            {"29", {ok, <<"unverified">>}},
            {"29", {ok, <<255>>}},
            {"29", {error, enoent}}
        ]
    ).

unpatched_runtime_cannot_be_overridden_by_socket_availability_test() ->
    ok = necto_diameter_sctp_params:test_availability(true),
    ok = necto_diameter_sctp_params:test_runtime({"29", {ok, <<"29.0.1">>}}),
    try
        ?assertEqual(
            {error, sctp_requires_otp_29_1_2}, necto_diameter_sctp_params:availability()
        ),
        ?assertNot(necto_diameter_sctp_params:available()),
        ?assertEqual(
            {error, sctp_requires_otp_29_1_2},
            opendsc_sctp_transport:start({connect, make_ref()}, undefined, [])
        ),
        ?assertEqual(
            {error, transport_unavailable},
            opendsc_service:check_transport_availability([#{transport => sctp}])
        ),
        ?assertEqual(
            ok, opendsc_service:check_transport_availability([#{transport => tcp}])
        )
    after
        ok = necto_diameter_sctp_params:test_runtime(undefined),
        ok = necto_diameter_sctp_params:test_availability(undefined)
    end.

defaults_and_overrides_test() ->
    {ok, Default} = necto_diameter_sctp_params:validate(#{}),
    ?assertEqual(necto_diameter_sctp_params:default(), Default),
    {ok, Set} = necto_diameter_sctp_params:validate(#{<<"heartbeat_ms">> => 5000}),
    ?assertEqual(5000, maps:get(heartbeat_ms, Set)).

range_rejection_test() ->
    ?assertEqual(
        {error, {<<"sack_delay_ms">>, invalid_integer}},
        necto_diameter_sctp_params:validate(#{<<"sack_delay_ms">> => 501})
    ),
    ?assertEqual(
        {error, {<<"bogus">>, unknown_parameter}},
        necto_diameter_sctp_params:validate(#{<<"bogus">> => 1})
    ),
    ?assertEqual(
        {error, {<<"rto_initial_ms">>, rto_order}},
        necto_diameter_sctp_params:validate(#{<<"rto_min_ms">> => 4000})
    ),
    ?assertMatch({error, _}, necto_diameter_sctp_params:validate(not_a_map)).

consistency_test() ->
    P = (necto_diameter_sctp_params:default())#{path_max_retrans => 3, assoc_max_retrans => 6},
    ?assert(necto_diameter_sctp_params:consistent(P, 2)),
    ?assertNot(necto_diameter_sctp_params:consistent(P, 1)).

socket_options_test() ->
    Opts = necto_diameter_sctp_params:socket_options(necto_diameter_sctp_params:default(), undefined),
    ?assertMatch(#sctp_rtoinfo{initial = 3000}, proplists:get_value(sctp_rtoinfo, Opts)),
    ?assertMatch(#sctp_assocparams{asocmaxrxt = 5}, proplists:get_value(sctp_associnfo, Opts)),
    ?assertMatch(
        #sctp_paddrparams{hbinterval = 30000, pathmaxrxt = 5},
        proplists:get_value(sctp_peer_addr_params, Opts)
    ).

-module(opendsc_sctp_transport_tests).
-include_lib("eunit/include/eunit.hrl").

path_transitions_test() ->
    Old = logger:get_primary_config(),
    ok = logger:set_primary_config(level, all),
    ok = logger:add_handler(
        opendsc_sctp_capture,
        opendsc_capture_handler,
        #{level => all, config => #{owner => self()}}
    ),
    try
        A = {127, 0, 0, 3},
        S0 = opendsc_sctp_transport:path_transition(self(), A, true, #{}),
        ?assertEqual([], events()),
        S0 = opendsc_sctp_transport:path_transition(self(), A, true, S0),
        ?assertEqual([], events()),
        S1 = opendsc_sctp_transport:path_transition(self(), A, false, S0),
        ?assertEqual([<<"diameter.sctp.path_down">>], events()),
        S1 = opendsc_sctp_transport:path_transition(self(), A, false, S1),
        ?assertEqual([], events()),
        _ = opendsc_sctp_transport:path_transition(self(), A, true, S1),
        ?assertEqual([<<"diameter.sctp.path_up">>], events()),
        S2 = opendsc_sctp_transport:path_transition(self(), {127, 0, 0, 4}, false, #{}),
        ?assertEqual([<<"diameter.sctp.path_down">>], events()),
        ?assertMatch(#{{127, 0, 0, 4} := {false, _}}, S2)
    after
        logger:remove_handler(opendsc_sctp_capture),
        ok = logger:set_primary_config(level, maps:get(level, Old))
    end.

alarm_objects_are_valid_test() ->
    Object = {peer, <<"peer-1/127.0.0.3">>},
    ?assert(opendsc_alarm_defs:valid(sctp_path_down, Object, minor)),
    ?assert(opendsc_alarm_defs:valid_details(#{reason => sctp_path_down})),
    ?assert(
        opendsc_alarm_defs:valid(sctp_parameters_inconsistent, {peer, <<"peer-1">>}, warning)
    ).

events() ->
    receive
        {json_log, Bin} -> [maps:get(<<"event">>, json:decode(Bin)) | events()]
    after 100 -> []
    end.

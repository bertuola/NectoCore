-module(opendsc_log_tests).
-include_lib("eunit/include/eunit.hrl").

format_test() ->
    Event = opendsc_log:event(
        <<"diameter.peer.admission_rejected">>,
        #{peer_origin_host => <<"a\"b\\c\n">>, reason => unknown_address}
    ),
    Encoded = opendsc_json_formatter:format(
        #{
            level => warning,
            msg => {report, Event},
            meta => #{time => 123456}
        },
        #{}
    ),
    Decoded = json:decode(iolist_to_binary(Encoded)),
    ?assertEqual(<<"a\"b\\c\n">>, maps:get(<<"peer_origin_host">>, Decoded)),
    ?assertEqual(null, maps:get(<<"peer_id">>, Decoded)),
    ?assertEqual(<<"warning">>, maps:get(<<"level">>, Decoded)).

privacy_test() ->
    Secret = <<"synthetic-secret-IMSI">>,
    Formatted = opendsc_json_formatter:format(
        #{
            level => error,
            msg => {report, #{packet => Secret}},
            meta => #{time => 0}
        },
        #{}
    ),
    ?assertEqual(nomatch, binary:match(iolist_to_binary(Formatted), Secret)),
    ?assertEqual(
        <<"runtime.report">>,
        maps:get(<<"event">>, json:decode(iolist_to_binary(Formatted)))
    ).

allowlist_test() ->
    E = opendsc_log:event(
        <<"diameter.request.rejected">>,
        #{
            command_code => 316,
            application_id => 16777251,
            result_code => 3002,
            packet => <<"secret">>,
            session_id => <<"secret">>
        }
    ),
    ?assertNot(maps:is_key(packet, E)),
    ?assertNot(maps:is_key(session_id, E)),
    ?assertEqual(3002, maps:get(result_code, E)).

event_levels_test() ->
    Old = logger:get_primary_config(),
    ok = logger:set_primary_config(level, all),
    ok = logger:add_handler(
        opendsc_unit_capture,
        opendsc_capture_handler,
        #{level => all, config => #{owner => self()}}
    ),
    Events = [
        {<<"config.bootstrap_invalid">>, error},
        {<<"config.peers_file_invalid">>, error},
        {<<"config.peers_file_read_failed">>, error},
        {<<"diameter.integration.error">>, error},
        {<<"diameter.peer.connect_failed">>, warning},
        {<<"diameter.peer.capx_timeout">>, warning},
        {<<"diameter.peer.admission_rejected">>, warning},
        {<<"diameter.peer.down">>, warning},
        {<<"diameter.peer.dpa_timeout">>, warning},
        {<<"diameter.request.rejected">>, warning},
        {<<"diameter.request.invalid">>, warning},
        {<<"config.peer_invalid">>, warning},
        {<<"config.peers_file_missing">>, warning},
        {<<"diameter.peer.connecting">>, info},
        {<<"diameter.peer.up">>, info},
        {<<"diameter.peer.dpr_sent">>, info},
        {<<"diameter.peer.dpr_received">>, info},
        {<<"diameter.peer.reconnect_scheduled">>, info},
        {<<"config.peers_loaded">>, info}
    ],
    try
        lists:foreach(
            fun({Name, Level}) ->
                ok = opendsc_log:emit(Name, #{reason => tested}),
                receive
                    {json_log, Bin} ->
                        Parsed = json:decode(Bin),
                        ?assertEqual(Name, maps:get(<<"event">>, Parsed)),
                        ?assertEqual(atom_to_binary(Level), maps:get(<<"level">>, Parsed))
                after 1000 -> ?assert(false)
                end
            end,
            Events
        )
    after
        ok = logger:remove_handler(opendsc_unit_capture),
        ok = logger:set_primary_config(level, maps:get(level, Old))
    end.

runtime_domains_test() ->
    lists:foreach(
        fun({Domain, Name}) ->
            Bytes = iolist_to_binary(
                opendsc_json_formatter:format(
                    #{
                        level => error,
                        msg => {report, #{reason => <<"synthetic-runtime-secret">>}},
                        meta => #{domain => Domain}
                    },
                    #{}
                )
            ),
            ?assertEqual(Name, maps:get(<<"event">>, json:decode(Bytes))),
            ?assertEqual(nomatch, binary:match(Bytes, <<"synthetic-runtime-secret">>))
        end,
        [{[otp, sasl], <<"runtime.sasl">>}, {[os_mon], <<"runtime.os_mon">>}]
    ).

context_contract_test() ->
    Fields = #{
        origin_host => <<"local.net">>,
        origin_realm => <<"net">>,
        peer_id => <<"configured">>,
        peer_origin_host => <<"CLAIM.net">>,
        peer_origin_realm => <<"NET">>,
        identity_source => cer,
        configured_origin_host => <<"claim.net">>,
        configured_origin_realm => <<"net">>,
        vendor_id => 10415,
        product_name => <<"product\"\\\n">>,
        applications => [16#FFFFFFFF],
        role => responder,
        direction => inbound,
        local_address => {0, 0, 0, 0, 0, 0, 0, 1},
        local_port => 3868,
        remote_address => {127, 0, 0, 1},
        remote_port => 12345,
        reason => identity_mismatch,
        previous_state => suspect,
        new_state => down,
        uptime_ms => 10,
        attempt => 2,
        timer_kind => tw,
        timing_kind => bounded,
        delay_min_ms => 4000,
        delay_max_ms => 8000,
        scheduling_anchor => null,
        observed_at_ms => -100,
        deadline_ms => 2000,
        disconnect_cause => 2,
        command_code => 316,
        application_id => 16777251,
        result_code => 3002,
        path => <<"peers.json">>,
        loaded => 1,
        skipped => 2,
        index => 3,
        field => <<"extra">>,
        setting => tw_ms
    },
    Event = opendsc_log:event(<<"diameter.peer.down">>, Fields),
    ?assertEqual(Fields, maps:with(maps:keys(Fields), Event)),
    Json = json:decode(
        iolist_to_binary(
            opendsc_json_formatter:format(
                #{level => warning, msg => {report, Event}, meta => #{time => 42}}, #{}
            )
        )
    ),
    ?assertEqual(<<"cer">>, maps:get(<<"identity_source">>, Json)),
    ?assertEqual(<<"CLAIM.net">>, maps:get(<<"peer_origin_host">>, Json)),
    ?assertEqual(<<"claim.net">>, maps:get(<<"configured_origin_host">>, Json)),
    ?assertEqual(<<"::1">>, maps:get(<<"local_address">>, Json)),
    ?assertEqual(<<"127.0.0.1">>, maps:get(<<"remote_address">>, Json)),
    ?assertEqual(42, maps:get(<<"timestamp">>, Json)),
    Empty = opendsc_log:event(<<"config.peers_file_missing">>, #{}),
    lists:foreach(
        fun(K) -> ?assertEqual(null, maps:get(K, Empty)) end,
        maps:keys(
            maps:with(
                [
                    peer_id,
                    peer_origin_host,
                    peer_origin_realm,
                    identity_source,
                    configured_origin_host,
                    configured_origin_realm,
                    vendor_id,
                    product_name,
                    applications,
                    role,
                    local_address,
                    local_port,
                    remote_address,
                    remote_port
                ],
                Empty
            )
        )
    ).

watchdog_levels_test() ->
    Old = logger:get_primary_config(),
    ok = logger:set_primary_config(level, all),
    ok = logger:add_handler(
        opendsc_watchdog_capture,
        opendsc_capture_handler,
        #{level => all, config => #{owner => self()}}
    ),
    try
        lists:foreach(
            fun({State, Level}) ->
                ok = opendsc_log:emit(<<"diameter.peer.watchdog">>, #{new_state => State}),
                receive
                    {json_log, Bin} ->
                        ?assertEqual(Level, maps:get(<<"level">>, json:decode(Bin)))
                after 1000 -> ?assert(false)
                end
            end,
            [{okay, <<"info">>}, {suspect, <<"warning">>}, {down, <<"warning">>}]
        )
    after
        ok = logger:remove_handler(opendsc_watchdog_capture),
        ok = logger:set_primary_config(level, maps:get(level, Old))
    end.

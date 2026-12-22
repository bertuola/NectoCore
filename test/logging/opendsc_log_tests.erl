-module(opendsc_log_tests).
-include_lib("eunit/include/eunit.hrl").

f4_configuration_is_idempotent_test() ->
    {ok, OriginalHandler} = logger:get_handler_config(default),
    OriginalPrimary = logger:get_primary_config(),
    try
        ?assertEqual(ok, necto_core_log:configure()),
        ?assertEqual(ok, necto_core_log:configure()),
        {ok, ConfiguredHandler} = logger:get_handler_config(default),
        ?assertEqual(
            {necto_json_formatter, #{}},
            maps:get(formatter, ConfiguredHandler)
        ),
        ?assert(lists:keymember(opendsc_safety, 1, maps:get(filters, ConfiguredHandler, []))),
        ?assertEqual(info, maps:get(level, logger:get_primary_config()))
    after
        {ok, CurrentHandler} = logger:get_handler_config(default),
        restore_handler_filters(
            maps:get(filters, OriginalHandler, []),
            maps:get(filters, CurrentHandler, [])
        ),
        ok = logger:set_handler_config(
            default, formatter, maps:get(formatter, OriginalHandler)
        ),
        ok = logger:set_primary_config(level, maps:get(level, OriginalPrimary))
    end.

restore_handler_filters(Original, Current) ->
    lists:foreach(
        fun({Id, _}) ->
            case lists:keymember(Id, 1, Original) of
                true -> ok;
                false -> ok = logger:remove_handler_filter(default, Id)
            end
        end,
        Current
    ),
    lists:foreach(
        fun({Id, Filter}) ->
            case lists:keymember(Id, 1, Current) of
                true -> ok;
                false -> ok = logger:add_handler_filter(default, Id, Filter)
            end
        end,
        Original
    ).

format_test() ->
    Event = necto_core_log:event(
        <<"diameter.peer.admission_rejected">>,
        #{peer_origin_host => <<"a\"b\\c\n">>, reason => unknown_address}
    ),
    Encoded = necto_json_formatter:format(
        #{
            level => warning,
            msg => {report, Event},
            meta => #{time => 123456}
        },
        #{}
    ),
    Decoded = json:decode(iolist_to_binary(Encoded)),
    ?assertEqual(<<"a\"b\\c\n">>, maps:get(<<"origin_host">>, maps:get(<<"peer">>, Decoded))),
    ?assertEqual(null, maps:get(<<"id">>, maps:get(<<"peer">>, Decoded))),
    ?assertEqual(
        lists:sort([
            <<"ts">>,
            <<"level">>,
            <<"event">>,
            <<"node">>,
            <<"service">>,
            <<"local">>,
            <<"peer">>,
            <<"transport">>,
            <<"state">>,
            <<"reason">>,
            <<"connection">>,
            <<"msg">>,
            <<"impact">>,
            <<"details">>
        ]),
        lists:sort(maps:keys(Decoded))
    ),
    ?assertEqual(nomatch, binary:match(iolist_to_binary(Encoded), <<"timestamp">>)),
    ?assertEqual(<<"warning">>, maps:get(<<"level">>, Decoded)).

privacy_test() ->
    Secret = <<"synthetic-secret-IMSI">>,
    Formatted = necto_json_formatter:format(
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
    E = necto_core_log:event(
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
    ?assertEqual(3002, maps:get(result_code, maps:get(msg, E))).

validation_tolerated_event_is_payload_free_test() ->
    Secret = <<"synthetic-validation-payload">>,
    Event = necto_core_log:event(<<"diameter.validation.tolerated">>, #{
        validation_stage => request,
        avp_code => 1405,
        avp_vendor_id => 10415,
        packet => Secret,
        payload => Secret,
        session_id => Secret,
        reason_detail => Secret
    }),
    ?assertEqual(
        #{validation_stage => request, avp_code => 1405, avp_vendor_id => 10415},
        maps:get(details, Event)
    ),
    ?assertEqual(nomatch, binary:match(term_to_binary(Event), Secret)).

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
        {<<"config.diameter_file_invalid">>, error},
        {<<"config.diameter_file_read_failed">>, error},
        {<<"diameter.integration.error">>, error},
        {<<"diameter.peer.connect_failed">>, warning},
        {<<"diameter.peer.capx_timeout">>, warning},
        {<<"diameter.peer.admission_rejected">>, warning},
        {<<"diameter.peer.down">>, warning},
        {<<"diameter.peer.dpa_timeout">>, warning},
        {<<"diameter.request.rejected">>, warning},
        {<<"diameter.request.invalid">>, warning},
        {<<"config.peer_invalid">>, warning},
        {<<"diameter.peer.connecting">>, info},
        {<<"diameter.peer.up">>, info},
        {<<"diameter.peer.dpr_sent">>, info},
        {<<"diameter.peer.dpr_received">>, info},
        {<<"diameter.peer.reconnect_scheduled">>, info},
        {<<"diameter.realm.unreachable">>, warning},
        {<<"config.peers_loaded">>, info},
        {<<"alarm.disk_sampler.error">>, error},
        {<<"alarm.disk_sampler.request_rejected">>, warning}
    ],
    try
        lists:foreach(
            fun({Name, Level}) ->
                ok = necto_core_log:emit(Name, #{reason => tested}),
                {Parsed, _Bytes} = receive_log_event(Name),
                ?assertEqual(atom_to_binary(Level), maps:get(<<"level">>, Parsed))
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
                necto_json_formatter:format(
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
        path => <<"diameter.json">>,
        loaded => 1,
        skipped => 2,
        index => 3,
        field => <<"extra">>,
        setting => tw_ms
    },
    Event = necto_core_log:event(<<"diameter.peer.down">>, Fields),
    ?assertEqual(<<"CLAIM.net">>, maps:get(origin_host, maps:get(peer, Event))),
    Json = json:decode(
        iolist_to_binary(
            necto_json_formatter:format(
                #{level => warning, msg => {report, Event}, meta => #{time => 42}}, #{}
            )
        )
    ),
    Peer = maps:get(<<"peer">>, Json),
    Transport = maps:get(<<"transport">>, Json),
    Connection = maps:get(<<"connection">>, Json),
    ?assertEqual(<<"cer">>, maps:get(<<"identity_source">>, Peer)),
    ?assertEqual(<<"CLAIM.net">>, maps:get(<<"origin_host">>, Peer)),
    ?assertEqual(<<"claim.net">>, maps:get(<<"configured_origin_host">>, Peer)),
    ?assertEqual(<<"::1">>, maps:get(<<"local_address">>, Transport)),
    ?assertEqual(<<"127.0.0.1">>, maps:get(<<"remote_address">>, Transport)),
    ?assertEqual(10, maps:get(<<"uptime_ms">>, Connection)),
    Ts = maps:get(<<"ts">>, Json),
    ?assertEqual(<<"1970-01-01T00:00:00.000042Z">>, Ts),
    Empty = necto_core_log:event(<<"config.diameter_file_read_failed">>, #{}),
    lists:foreach(
        fun(K) -> ?assertEqual(null, maps:get(K, maps:get(peer, Empty))) end,
        maps:keys(maps:get(peer, Empty))
    ),
    lists:foreach(
        fun(K) -> ?assertEqual(null, maps:get(K, maps:get(transport, Empty))) end,
        maps:keys(maps:get(transport, Empty))
    ).

privacy_masking_test() ->
    Fields = #{
        imsi => <<"310260123456789">>,
        imsi_mnc_digits => 3,
        msisdn => <<"+12025550123">>,
        msisdn_country_code_length => 1,
        ue_ipv4 => {192, 0, 2, 45},
        ue_ipv6 => {16#2001, 16#db8, 16#abcd, 16#1234, 16#5678, 16#9abc, 16#def0, 16#1234},
        authentication_material => <<"SYNTHETIC-AUTH-VECTOR">>,
        subscriber_profile => <<"SYNTHETIC-SUBSCRIPTION">>
    },
    Event = necto_core_log:event(<<"diameter.routing.rejected">>, Fields),
    Bytes = iolist_to_binary(
        necto_json_formatter:format(
            #{level => warning, msg => {report, Event}, meta => #{time => 0}}, #{}
        )
    ),
    Decoded = json:decode(Bytes),
    Details = maps:get(<<"details">>, Decoded),
    ?assertEqual(<<"310260xxxxxxxxx">>, maps:get(<<"imsi">>, Details)),
    ?assertEqual(<<"+1xxxxxxxxxx">>, maps:get(<<"msisdn">>, Details)),
    ?assertEqual(<<"192.0.x.x">>, maps:get(<<"ue_ipv4">>, Details)),
    ?assertEqual(<<"2001:db8:abcd::">>, maps:get(<<"ue_ipv6">>, Details)),
    ?assertEqual(nomatch, binary:match(Bytes, <<"SYNTHETIC-AUTH-VECTOR">>)),
    ?assertEqual(nomatch, binary:match(Bytes, <<"SYNTHETIC-SUBSCRIPTION">>)),
    ?assertEqual(nomatch, binary:match(Bytes, <<"imsi_mnc_digits">>)),
    ?assertEqual(nomatch, binary:match(Bytes, <<"authentication_material">>)).

two_digit_mnc_masking_test() ->
    Event = necto_core_log:event(
        <<"diameter.routing.rejected">>,
        #{imsi => <<"310261234567890">>, imsi_mnc_digits => 2}
    ),
    Details = maps:get(
        <<"details">>,
        json:decode(
            iolist_to_binary(
                necto_json_formatter:format(
                    #{level => warning, msg => {report, Event}, meta => #{time => 0}}, #{}
                )
            )
        )
    ),
    ?assertEqual(<<"31026xxxxxxxxxx">>, maps:get(<<"imsi">>, Details)).

missing_prefix_metadata_fails_closed_test() ->
    Event = necto_core_log:event(
        <<"diameter.routing.rejected">>,
        #{imsi => <<"310260123456789">>, msisdn => <<"+12025550123">>}
    ),
    Bytes = iolist_to_binary(
        necto_json_formatter:format(
            #{level => warning, msg => {report, Event}, meta => #{time => 0}}, #{}
        )
    ),
    Details = maps:get(<<"details">>, json:decode(Bytes)),
    ?assertEqual(null, maps:get(<<"imsi">>, Details)),
    ?assertEqual(null, maps:get(<<"msisdn">>, Details)).

safety_filter_test() ->
    ?assertEqual(
        stop,
        necto_core_log:safety_filter(
            #{msg => {report, #{auth_vector => <<"SYNTHETIC-AUTH">>}}},
            #{}
        )
    ),
    ?assertMatch(
        #{},
        necto_core_log:safety_filter(
            #{msg => {report, #{event => <<"runtime.sasl">>, reason => supervisor_shutdown}}},
            #{}
        )
    ),
    ?assertEqual(stop, necto_core_log:safety_filter(#{msg => {string, "unstructured"}}, #{})).

normalized_safe_session_hash_passes_filter_test() ->
    Hash = binary:encode_hex(crypto:hash(sha256, <<"raw-session">>), lowercase),
    Event = necto_core_log:event(<<"alarm.raised">>, #{session_id_hash => Hash}),
    Report = #{msg => {report, Event}},
    ?assertEqual(Report, necto_core_log:safety_filter(Report, #{})),
    ?assertEqual(
        stop,
        necto_core_log:safety_filter(
            #{msg => {report, Event#{session_id => <<"raw-session">>}}}, #{}
        )
    ),
    ?assertEqual(
        stop,
        necto_core_log:safety_filter(
            #{
                msg =>
                    {report,
                        necto_core_log:event(
                            <<"alarm.raised">>,
                            #{session_id_hash => <<"raw-session">>}
                        )}
            },
            #{}
        )
    ),
    ?assertEqual(
        stop,
        necto_core_log:safety_filter(
            #{msg => {report, #{msg => #{session_id_hash => <<"raw-session">>}}}}, #{}
        )
    ).

forged_normalization_marker_does_not_authorize_hash_test() ->
    Hash = binary:encode_hex(crypto:hash(sha256, <<"raw-session">>), lowercase),
    Event = necto_core_log:event(<<"alarm.raised">>, #{session_id_hash => Hash}),
    Forged = Event#{'$opendsc_normalized' := make_ref()},
    ?assertNot(necto_core_log:is_normalized(Forged)),
    ?assertEqual(stop, necto_core_log:safety_filter(#{msg => {report, Forged}}, #{})),
    Bytes = iolist_to_binary(
        necto_json_formatter:format(
            #{level => warning, msg => {report, Forged}, meta => #{time => 123456}}, #{}
        )
    ),
    Parsed = json:decode(Bytes),
    ?assertEqual(<<"runtime.report">>, maps:get(<<"event">>, Parsed)),
    ?assertEqual(nomatch, binary:match(Bytes, Hash)).

normalized_event_survives_installed_safety_filter_test() ->
    Previous = logger:get_primary_config(),
    ok = logger:set_primary_config(level, all),
    ok = logger:add_handler(opendsc_safety_capture, opendsc_capture_handler, #{
        level => all,
        filters => [{safety, {fun necto_core_log:safety_filter/2, undefined}}],
        config => #{owner => self()}
    }),
    try
        Hash = binary:encode_hex(crypto:hash(sha256, <<"raw-session">>), lowercase),
        ok = necto_core_log:emit(<<"diameter.routing.forwarded">>, #{session_id_hash => Hash}),
        {Parsed, Bytes} = receive_log_event(<<"diameter.routing.forwarded">>),
        #{<<"msg">> := #{<<"session_id_hash">> := Hash}} = Parsed,
        ?assertEqual(nomatch, binary:match(Bytes, <<"raw-session">>))
    after
        ok = logger:remove_handler(opendsc_safety_capture),
        ok = logger:set_primary_config(level, maps:get(level, Previous))
    end.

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
                ok = necto_core_log:emit(<<"diameter.peer.watchdog">>, #{new_state => State}),
                {Parsed, _Bytes} = receive_log_event(<<"diameter.peer.watchdog">>),
                ?assertEqual(Level, maps:get(<<"level">>, Parsed))
            end,
            [{okay, <<"info">>}, {suspect, <<"warning">>}, {down, <<"warning">>}]
        )
    after
        ok = logger:remove_handler(opendsc_watchdog_capture),
        ok = logger:set_primary_config(level, maps:get(level, Old))
    end.

receive_log_event(Name) ->
    receive_log_event(Name, erlang:monotonic_time(millisecond) + 1000).

receive_log_event(Name, Deadline) ->
    Remaining = max(0, Deadline - erlang:monotonic_time(millisecond)),
    receive
        {json_log, Bytes} ->
            Event = json:decode(Bytes),
            case maps:get(<<"event">>, Event) of
                Name -> {Event, Bytes};
                _ -> receive_log_event(Name, Deadline)
            end
    after Remaining ->
        error({missing_event, Name})
    end.

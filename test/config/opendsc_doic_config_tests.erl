-module(opendsc_doic_config_tests).
-include_lib("eunit/include/eunit.hrl").

local_defaults_test() ->
    {ok, Config} = opendsc_config:bootstrap(base()),
    ?assertEqual(undefined, maps:get(local_capacity_reference, Config)),
    ?assertEqual(80, maps:get(local_high_watermark_percent, Config)),
    ?assertEqual(60, maps:get(local_clear_watermark_percent, Config)),
    ?assertEqual(25, maps:get(local_reduction_percent, Config)),
    ?assertEqual(30, maps:get(local_report_validity_seconds, Config)).

settings_reader_test() ->
    Settings = #{
        local_capacity_reference => 200,
        local_high_watermark_percent => 90,
        local_clear_watermark_percent => 50,
        local_reduction_percent => 30,
        local_report_validity_seconds => 60
    },
    opendsc_config_tests:with_runtime_manager(Settings, fun(_) ->
        ?assertEqual({ok, Settings}, opendsc_config:doic_settings())
    end).

legacy_manager_settings_upgrade_test() ->
    Old = #{state_version => 5, bootstrap => #{origin_host => <<"dra.example.net">>}},
    {ok, Upgraded} = opendsc_config:code_change(old, Old, []),
    ?assertMatch(
        #{
            state_version := 6,
            bootstrap := #{
                origin_host := <<"dra.example.net">>,
                local_capacity_reference := undefined,
                local_high_watermark_percent := 80,
                local_clear_watermark_percent := 60,
                local_reduction_percent := 25,
                local_report_validity_seconds := 30
            }
        },
        Upgraded
    ),
    ?assertEqual({ok, Upgraded}, opendsc_config:code_change(old, Upgraded, [])).

local_bounds_test() ->
    {ok, Low} = opendsc_config:bootstrap((base())#{
        local_capacity_reference => 1,
        local_high_watermark_percent => 1,
        local_clear_watermark_percent => 0,
        local_reduction_percent => 1,
        local_report_validity_seconds => 1
    }),
    ?assertEqual(1, maps:get(local_capacity_reference, Low)),
    {ok, High} = opendsc_config:bootstrap((base())#{
        local_capacity_reference => 2147483647,
        local_high_watermark_percent => 100,
        local_clear_watermark_percent => 99,
        local_reduction_percent => 100,
        local_report_validity_seconds => 86400
    }),
    ?assertEqual(2147483647, maps:get(local_capacity_reference, High)).

invalid_local_settings_test() ->
    lists:foreach(
        fun({Key, Value}) ->
            ?assertMatch(
                {error, #{event := <<"config.bootstrap_invalid">>, setting := Key}},
                opendsc_config:bootstrap((base())#{Key => Value})
            )
        end,
        [
            {local_capacity_reference, 0},
            {local_capacity_reference, 2147483648},
            {local_capacity_reference, false},
            {local_high_watermark_percent, 0},
            {local_high_watermark_percent, 101},
            {local_high_watermark_percent, 1.0},
            {local_clear_watermark_percent, -1},
            {local_clear_watermark_percent, 100},
            {local_clear_watermark_percent, 80},
            {local_reduction_percent, 0},
            {local_reduction_percent, 101},
            {local_report_validity_seconds, 0},
            {local_report_validity_seconds, 86401}
        ]
    ).

authority_settings_test() ->
    Authority = authority(),
    {ok, Config} = opendsc_config:bootstrap(maps:merge(base(), Authority)),
    ?assertEqual(3000, maps:get(doic_authority_connect_timeout_ms, Config)),
    ?assertEqual(5000, maps:get(doic_authority_request_timeout_ms, Config)),
    ?assertEqual(
        maps:merge(Authority, #{
            doic_authority_connect_timeout_ms => 3000,
            doic_authority_request_timeout_ms => 5000
        }),
        maps:with(
            maps:keys(Authority) ++
                [
                    doic_authority_connect_timeout_ms, doic_authority_request_timeout_ms
                ],
            Config
        )
    ),
    opendsc_config_tests:with_runtime_manager(Authority, fun(_) ->
        ?assertMatch(
            {ok, #{doic_authority_endpoint := <<"https://authority.example.net/v1">>}},
            opendsc_config:doic_authority_settings()
        )
    end).

missing_authority_is_not_ready_test() ->
    opendsc_config_tests:with_runtime_manager(#{}, fun(_) ->
        ?assertEqual({error, not_ready}, opendsc_config:doic_authority_settings())
    end).

invalid_authority_settings_test() ->
    lists:foreach(
        fun({Key, Value}) ->
            ?assertMatch(
                {error, #{event := <<"config.bootstrap_invalid">>, setting := Key}},
                opendsc_config:bootstrap(maps:merge(base(), (authority())#{Key => Value}))
            )
        end,
        [
            {doic_authority_endpoint, <<"http://authority.example.net/v1">>},
            {doic_authority_endpoint, <<"https://user@authority.example.net/v1">>},
            {doic_authority_endpoint, <<"https://authority.example.net/v1#fragment">>},
            {doic_authority_endpoint, <<"https://authority.example.net">>},
            {doic_authority_ca_file, <<"relative.pem">>},
            {doic_authority_server_identity, <<"*.example.net">>},
            {doic_authority_server_identity, <<"127.0.0.1">>},
            {doic_authority_client_cert_file, <<>>},
            {doic_authority_client_key_file, <<"relative.key">>},
            {doic_authority_connect_timeout_ms, 99},
            {doic_authority_connect_timeout_ms, 30001},
            {doic_authority_request_timeout_ms, 2999},
            {doic_authority_request_timeout_ms, 30001}
        ]
    ),
    lists:foreach(
        fun(Key) ->
            ?assertMatch(
                {error, #{setting := Key}},
                opendsc_config:bootstrap(maps:merge(base(), maps:remove(Key, authority())))
            )
        end,
        maps:keys(authority())
    ).

authority_timeout_boundaries_test() ->
    lists:foreach(
        fun(Timeout) ->
            ?assertMatch(
                {ok, #{
                    doic_authority_connect_timeout_ms := Timeout,
                    doic_authority_request_timeout_ms := Timeout
                }},
                opendsc_config:bootstrap(
                    maps:merge(base(), (authority())#{
                        doic_authority_connect_timeout_ms => Timeout,
                        doic_authority_request_timeout_ms => Timeout
                    })
                )
            )
        end,
        [100, 30000]
    ).

authority() ->
    #{
        doic_authority_endpoint => <<"https://authority.example.net/v1">>,
        doic_authority_ca_file => <<"/etc/opendsc/authority-ca.pem">>,
        doic_authority_server_identity => <<"authority.example.net">>,
        doic_authority_client_cert_file => <<"/etc/opendsc/authority-client.pem">>,
        doic_authority_client_key_file => <<"/etc/opendsc/authority-client.key">>
    }.

base() ->
    #{
        origin_host => <<"opendsc.example.net">>,
        origin_realm => <<"example.net">>,
        diameter_file => <<"diameter.json">>,
        config_state_dir => <<"/tmp/opendsc-config-governance-state">>,
        capture_directory => <<"/tmp/opendsc-config-governance-capture">>,
        capture_storage_quota_bytes => 1048576
    }.

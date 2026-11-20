-module(opendsc_s13_config_tests).
-include_lib("eunit/include/eunit.hrl").

s13_bootstrap_dictionary_alias_is_unique_test() ->
    opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
        Base = #{
            origin_host => <<"opendsc.example.net">>,
            origin_realm => <<"example.net">>,
            listen_address => <<"127.0.0.1">>,
            peers_file => maps:get(peers_file, Fixture),
            config_state_dir => maps:get(config_state_dir, Fixture),
            capture_directory => <<"/tmp/opendsc-captures">>,
            capture_storage_quota_bytes => 1073741824
        },
        ?assertMatch(
            {error, #{reason := _}},
            opendsc_config:bootstrap(Base#{
                application_modules => #{
                    424242 => #{alias => s13, dictionary => opendsc_s13_r19}
                }
            })
        )
    end).

s13_backend_binding_uses_existing_dictionary_mapping_test() ->
    ?assertEqual(
        ok,
        opendsc_service:test_validate_backends([
            #{id => <<"eir">>, module => opendsc_backend_fixture, applications => [16777252]}
        ])
    ),
    ?assertMatch(
        {error, {invalid_backend, <<"eir">>, {unsupported_application, 1}}},
        opendsc_service:test_validate_backends([
            #{id => <<"eir">>, module => opendsc_backend_fixture, applications => [1]}
        ])
    ).

s13_partner_policy_denies_unconfigured_application_command_and_realm_test() ->
    Policy = opendsc_screening:compile(#{
        id => <<"s13-mme">>,
        inbound_origin_realms => [<<"mme.example.net">>],
        outbound_destination_realms => [<<"eir.example.net">>],
        applications => [16777252],
        commands => [324],
        on_reject => #{action => answer, result_code => 5003}
    }),
    ?assertEqual(
        allow,
        opendsc_screening:check(inbound, <<"mme.example.net">>, 16777252, 324, Policy)
    ),
    ?assertEqual(
        {deny, application, {answer, 5003}},
        opendsc_screening:check(inbound, <<"mme.example.net">>, 16777251, 324, Policy)
    ),
    ?assertEqual(
        {deny, command, {answer, 5003}},
        opendsc_screening:check(inbound, <<"mme.example.net">>, 16777252, 316, Policy)
    ),
    ?assertEqual(
        {deny, origin_realm, {answer, 5003}},
        opendsc_screening:check(inbound, <<"untrusted.example.net">>, 16777252, 324, Policy)
    ).

rejected_s13_route_changes_preserve_snapshot_test() ->
    with_manager(fun() ->
        {ok, Before} = opendsc_config:snapshot(),
        Invalid = (opendsc_config_test_support:document([]))#{
            <<"routes">> => [
                #{
                    <<"realm">> => <<"eir.example.net">>,
                    <<"application_id">> => 16777252,
                    <<"peer_id">> => <<"missing-eir">>
                }
            ]
        },
        ?assertMatch(
            {error, #{outcome := rejected}},
            opendsc_config:apply(maps:get(version, Before), Invalid)
        ),
        ?assertEqual({ok, Before}, opendsc_config:snapshot()),
        ?assertEqual(
            {error, {version_conflict, maps:get(version, Before)}},
            opendsc_config:apply(maps:get(version, Before) + 10, Invalid)
        ),
        ?assertEqual({ok, Before}, opendsc_config:snapshot())
    end).

with_manager(Fun) ->
    opendsc_config_test_support:with_alarm_stub(fun() ->
        opendsc_config_test_support:with_fixture("/tmp", fun(#{directory := Directory} = Fixture) ->
            Primary = maps:get(peers_file, Fixture),
            StateDir = maps:get(config_state_dir, Fixture),
            ReleaseRoot = filename:join(Directory, "release"),
            ok = file:make_dir(ReleaseRoot),
            ok = opendsc_config_test_support:write_document(
                Fixture, opendsc_config_test_support:document([])
            ),
            {ok, Bootstrap} = opendsc_config:bootstrap(#{
                origin_host => <<"opendsc.example.net">>,
                origin_realm => <<"example.net">>,
                listen_address => <<"127.0.0.1">>,
                peers_file => Primary,
                config_state_dir => StateDir,
                capture_directory => filename:join(Directory, "capture"),
                capture_storage_quota_bytes => 1048576
            }),
            {ok, Store} = opendsc_config_store:prepare(#{
                peers_file => Primary,
                config_state_dir => StateDir,
                release_root => ReleaseRoot
            }),
            {ok, Pid} = opendsc_config:start_link(#{bootstrap => Bootstrap, store => Store}),
            try
                ok = opendsc_config:commit_boot(),
                {ok, _} = opendsc_config:confirm_start(),
                Fun()
            after
                ok = gen_server:stop(Pid)
            end
        end)
    end).

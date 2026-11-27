-module(opendsc_sup_tests).
-include_lib("eunit/include/eunit.hrl").

alarm_supervisor_child_is_platform_gated_test() ->
    {ok, {_Flags, Children}} = opendsc_sup:init({config(), #{}}),
    AlarmChildren = [Child || #{id := alarm} = Child <- Children],
    ChildIds = [maps:get(id, Child) || Child <- Children],
    case os:type() of
        {unix, linux} ->
            ?assertEqual(
                [
                    lifecycle,
                    config_guard,
                    config,
                    state_store,
                    pseudonym_keys,
                    backend_store,
                    registry,
                    alarm,
                    backend_health,
                    service,
                    audit,
                    capture
                ],
                ChildIds
            ),
            ?assertMatch(
                [
                    #{
                        start := {opendsc_alarm_sup, start_link, []}
                    }
                ],
                AlarmChildren
            );
        _ ->
            ?assertEqual(
                [
                    lifecycle,
                    config_guard,
                    config,
                    state_store,
                    pseudonym_keys,
                    backend_store,
                    registry,
                    service
                ],
                ChildIds
            ),
            ?assertEqual([], AlarmChildren)
    end.

config() ->
    {ok, Config} = opendsc_config:bootstrap(#{
        origin_host => <<"opendsc.example.net">>,
        origin_realm => <<"example.net">>,
        diameter_file => <<"diameter.json">>,
        config_state_dir => "/tmp/opendsc-config-test",
        capture_directory => "/tmp/opendsc-capture-test",
        capture_storage_quota_bytes => 1048576,
        alarm_history_path => "/var/lib/opendsc/alarm-history.bin"
    }),
    Config#{routes => []}.

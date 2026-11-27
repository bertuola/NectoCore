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
                    runtime,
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
            ),
            ?assertMatch(
                [#{start := {opendsc_runtime_sup, start_link, []}, type := supervisor}],
                [Child || #{id := runtime} = Child <- Children]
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

lifecycle_receives_bootstrap_test() ->
    Config = (config())#{local_capacity_reference => 10},
    {ok, {_Flags, Children}} = opendsc_sup:init({Config, #{}}),
    [#{start := {opendsc_lifecycle, start_link, [Config]}}] =
        [Child || #{id := lifecycle} = Child <- Children].

runtime_supervisor_restarts_audit_and_service_together_test() ->
    {ok, {Flags, Children}} = opendsc_runtime_sup:init([]),
    ?assertMatch(#{strategy := rest_for_one, intensity := 0}, Flags),
    ?assertMatch(
        [
            #{id := audit, start := {opendsc_audit_sup, start_link, []}, type := supervisor},
            #{id := service, start := {opendsc_service, start_link, []}, shutdown := infinity}
        ],
        Children
    ).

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

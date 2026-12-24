-module(opendsc_routing_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").
-include_lib("opentelemetry/include/otel_span.hrl").
-include_lib("kernel/include/inet_sctp.hrl").
-define(WAIT_MS, 10000).
-define(ROUTE_TIMEOUT_MS, 5000).
-define(DRAIN_TIMEOUT_MS, 3000).
-define(DPA_TIMEOUT_MS, 2000).
-export([
    suite/0,
    all/0,
    groups/0,
    init_per_group/2,
    end_per_group/2,
    init_per_testcase/2,
    end_per_testcase/2,
    forwarding/1,
    doic_abated_request_never_reaches_peer/1,
    doic_diverts_to_authorized_alternate/1,
    doic_never_diverts_to_denied_alternate/1,
    doic_baseline_after_expiry/1,
    doic_baseline_after_withdrawal/1,
    doic_host_expiry_recovery/1,
    doic_peer_expiry_recovery/1,
    doic_overlapping_peer_alarm/1,
    doic_new_report_supersedes_recovery/1,
    doic_disconnect_clears_condition/1,
    doic_restart_clears_condition/1,
    doic_correlated_answer_controls_next_request/1,
    doic_host_answer_controls_next_request/1,
    doic_realm_answer_controls_next_request/1,
    doic_rewrites_upstream_features/1,
    doic_mismatched_upstream_identity/1,
    doic_preserves_base_upstream_report/1,
    doic_strips_peer_report_for_base_upstream/1,
    doic_answer_after_policy_denial/1,
    doic_answer_after_policy_publication/1,
    doic_answer_after_peer_replacement/1,
    doic_answer_after_disconnect_during_publication/1,
    doic_other_application_answer/1,
    doic_answer_during_publication/1,
    doic_malformed_application_answer_rejected/1,
    doic_invalid_success_answer_does_not_apply_report/1,
    doic_malformed_report_preserves_answer/1,
    doic_mismatched_source_preserves_answer/1,
    doic_host_reduction_20000/1,
    relay_exported_spans_are_private/1,
    capture_preserves_live_relay/1,
    s6a_forwarding/1,
    s6a_command_pair_forwarding/1,
    vendor_specific_ingress/1,
    relay_ingress/1,
    malformed_s6a_live_inputs/1,
    validation_mode_non_strict_request/1,
    validation_mode_non_strict_answer/1,
    s6a_air_node_type/1,
    role_mapping_wire_audit/1,
    proxy_optional_drmp_removal/1,
    screening_spoofed_origin/1,
    screening_denies_egress_peer/1,
    screening_denies_egress_failover_peer/1,
    screening_discards_unauthorized_command/1,
    screening_denies_non_s6a_request/1,
    screening_denies_missing_policy/1,
    screening_symmetric_topology/1,
    screening_symmetric_guards/1,
    screening_symmetric_retry/1,
    screening_named_policy/1,
    failures/1,
    malformed_s6a_answer_uncorrelated/1,
    malformed_s6a_answer_no_retry/1,
    concurrent/1,
    realm_unreachable/1,
    restart_routes/1,
    hot_apply_routes/1,
    same_id_retry/1,
    watchdog_suspect/1,
    avp_selection/1,
    timeout_failover/1,
    result_code_failover/1,
    connection_failover/1,
    drain_preserves_answer_before_deadline/1,
    drain_deadline_answers_pending_with_3002/1,
    drain_no_dpa_is_bounded/1
]).

suite() -> [{timetrap, {seconds, 90}}].
all() ->
    [
        forwarding,
        doic_abated_request_never_reaches_peer,
        doic_diverts_to_authorized_alternate,
        doic_never_diverts_to_denied_alternate,
        doic_baseline_after_expiry,
        doic_baseline_after_withdrawal,
        doic_host_expiry_recovery,
        doic_peer_expiry_recovery,
        doic_overlapping_peer_alarm,
        doic_new_report_supersedes_recovery,
        doic_disconnect_clears_condition,
        doic_restart_clears_condition,
        doic_correlated_answer_controls_next_request,
        doic_host_answer_controls_next_request,
        doic_realm_answer_controls_next_request,
        doic_rewrites_upstream_features,
        doic_mismatched_upstream_identity,
        doic_preserves_base_upstream_report,
        doic_strips_peer_report_for_base_upstream,
        doic_answer_after_policy_denial,
        doic_answer_after_policy_publication,
        doic_answer_after_peer_replacement,
        doic_answer_after_disconnect_during_publication,
        doic_other_application_answer,
        doic_answer_during_publication,
        doic_malformed_application_answer_rejected,
        doic_invalid_success_answer_does_not_apply_report,
        doic_malformed_report_preserves_answer,
        doic_mismatched_source_preserves_answer,
        doic_host_reduction_20000,
        relay_exported_spans_are_private,
        capture_preserves_live_relay,
        s6a_forwarding,
        s6a_command_pair_forwarding,
        vendor_specific_ingress,
        relay_ingress,
        malformed_s6a_live_inputs,
        validation_mode_non_strict_request,
        validation_mode_non_strict_answer,
        s6a_air_node_type,
        role_mapping_wire_audit,
        proxy_optional_drmp_removal,
        screening_spoofed_origin,
        screening_denies_egress_peer,
        screening_denies_egress_failover_peer,
        screening_discards_unauthorized_command,
        screening_denies_non_s6a_request,
        screening_denies_missing_policy,
        screening_symmetric_topology,
        screening_symmetric_guards,
        screening_symmetric_retry,
        screening_named_policy,
        failures,
        malformed_s6a_answer_uncorrelated,
        malformed_s6a_answer_no_retry,
        concurrent,
        restart_routes,
        hot_apply_routes,
        same_id_retry,
        watchdog_suspect,
        realm_unreachable,
        avp_selection,
        timeout_failover,
        result_code_failover,
        connection_failover,
        drain_preserves_answer_before_deadline,
        drain_deadline_answers_pending_with_3002,
        drain_no_dpa_is_bounded,
        {group, sctp}
    ].

groups() ->
    [
        {sctp, [], [
            forwarding,
            s6a_forwarding,
            vendor_specific_ingress,
            relay_ingress,
            role_mapping_wire_audit,
            proxy_optional_drmp_removal,
            screening_spoofed_origin,
            screening_denies_egress_peer,
            screening_denies_egress_failover_peer,
            screening_discards_unauthorized_command,
            screening_denies_non_s6a_request,
            screening_denies_missing_policy,
            screening_symmetric_topology,
            screening_symmetric_guards,
            screening_symmetric_retry,
            screening_named_policy,
            failures,
            concurrent,
            watchdog_suspect,
            avp_selection,
            timeout_failover,
            result_code_failover,
            connection_failover
        ]}
    ].

validation_mode_for_test(validation_mode_non_strict_request, <<"mme.example.net">>) ->
    non_strict;
validation_mode_for_test(validation_mode_non_strict_answer, <<"hss.example.net">>) ->
    non_strict;
validation_mode_for_test(_, _) ->
    undefined.

init_per_group(sctp, C) ->
    case necto_diameter_sctp_params:available() of
        true -> [{test_transport, sctp} | C];
        false -> {skip, "SCTP is not available on this host"}
    end.

end_per_group(_, _) -> ok.

start_f5_test_runtime() ->
    _ = application:load(opendsc),
    Root = filename:join(
        "/tmp",
        "opendsc-routing-" ++ binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16)))
    ),
    ok = file:make_dir(Root),
    try
        ok = file:change_mode(Root, 8#700),
        start_f5_test_runtime(Root)
    catch
        Class:Reason:Stack ->
            _ = file:delete(filename:join(Root, ".opendsc-disk-sample.lock")),
            _ = file:del_dir(Root),
            erlang:raise(Class, Reason, Stack)
    end.

start_f5_test_runtime(Root) ->
    History = filename:join(Root, "history.bin"),
    Release = code:root_dir(),
    {ok, Lock} = necto_alarm_disk_lock:prepare(History, Release),
    Unit = necto_alarm_disk_cgroup:unit_name(Lock),
    Socket = filename:join(Root, ".opendsc-disk-sample.sock"),
    Runtime = #{root => Root, history => History, lock => Lock, unit => Unit, socket => Socket},
    try
        BeamDir = filename:join(code:lib_dir(necto_core), "ebin"),
        LogEbin = filename:join(code:lib_dir(necto_log), "ebin"),
        AppEbin = filename:absname(filename:join(code:lib_dir(opendsc), "ebin")),
        Eval =
            "case necto_alarm_disk_service:start(os:getenv(\"F5_TEST_HISTORY\")) "
            "of {error,R}->io:format(standard_error,\"~p~n\",[R]),halt(1) end.",
        Args = [
            "--user",
            "--quiet",
            "--collect",
            "--unit=" ++ Unit,
            "--property=KillMode=control-group",
            "--property=Restart=on-failure",
            "--property=TimeoutStopSec=0.25s",
            "--setenv=F5_TEST_HISTORY=" ++ History,
            os:find_executable("erl"),
            "-noshell",
            "-pa",
            AppEbin,
            "-pa",
            BeamDir,
            "-pa",
            LogEbin,
            "-eval",
            Eval
        ],
        case run_systemd("systemd-run", Args) of
            {0, <<>>} ->
                await_sampler_socket(Socket);
            Error ->
                error({f5_test_sampler_start_failed, Error})
        end,
        Runtime
    catch
        Class:Reason:Stack ->
            _ = stop_f5_test_runtime(Runtime),
            erlang:raise(Class, Reason, Stack)
    end.

stop_f5_test_runtime(#{
    root := Root,
    history := History,
    lock := Lock,
    unit := Unit,
    socket := Socket
}) ->
    case run_systemd("systemctl", ["--user", "stop", Unit ++ ".service"]) of
        {0, _} -> ok;
        {5, _} -> ok;
        StopError -> error({f5_test_sampler_stop_failed, StopError})
    end,
    lists:foreach(fun delete_if_present/1, [Socket, History, Lock]),
    ok = file:del_dir(Root).

test_history_path(#{history := Path}) ->
    Path.

await_sampler_socket(Path) ->
    await_condition(
        fun() -> element(1, file:read_link_info(Path)) =:= ok end,
        f5_test_sampler_not_ready
    ).

same_id_retry(C) -> opendsc_config_SUITE:same_id_retry(C).

init_per_testcase(same_id_retry, C) ->
    C;
init_per_testcase(TestCase, C) when
    TestCase =:= avp_selection;
    TestCase =:= timeout_failover;
    TestCase =:= result_code_failover;
    TestCase =:= connection_failover;
    TestCase =:= forwarding;
    TestCase =:= doic_abated_request_never_reaches_peer;
    TestCase =:= doic_diverts_to_authorized_alternate;
    TestCase =:= doic_never_diverts_to_denied_alternate;
    TestCase =:= doic_baseline_after_expiry;
    TestCase =:= doic_baseline_after_withdrawal;
    TestCase =:= doic_host_expiry_recovery;
    TestCase =:= doic_peer_expiry_recovery;
    TestCase =:= doic_overlapping_peer_alarm;
    TestCase =:= doic_new_report_supersedes_recovery;
    TestCase =:= doic_disconnect_clears_condition;
    TestCase =:= doic_restart_clears_condition;
    TestCase =:= doic_correlated_answer_controls_next_request;
    TestCase =:= doic_host_answer_controls_next_request;
    TestCase =:= doic_other_application_answer;
    TestCase =:= doic_realm_answer_controls_next_request;
    TestCase =:= doic_rewrites_upstream_features;
    TestCase =:= doic_preserves_base_upstream_report;
    TestCase =:= doic_strips_peer_report_for_base_upstream;
    TestCase =:= doic_answer_after_policy_denial;
    TestCase =:= doic_malformed_application_answer_rejected;
    TestCase =:= doic_invalid_success_answer_does_not_apply_report;
    TestCase =:= doic_malformed_report_preserves_answer;
    TestCase =:= doic_mismatched_source_preserves_answer;
    TestCase =:= doic_host_reduction_20000;
    TestCase =:= relay_exported_spans_are_private;
    TestCase =:= capture_preserves_live_relay;
    TestCase =:= s6a_forwarding;
    TestCase =:= s6a_command_pair_forwarding;
    TestCase =:= vendor_specific_ingress;
    TestCase =:= relay_ingress;
    TestCase =:= malformed_s6a_live_inputs;
    TestCase =:= validation_mode_non_strict_request;
    TestCase =:= validation_mode_non_strict_answer;
    TestCase =:= s6a_air_node_type;
    TestCase =:= role_mapping_wire_audit;
    TestCase =:= proxy_optional_drmp_removal;
    TestCase =:= screening_spoofed_origin;
    TestCase =:= screening_denies_egress_peer;
    TestCase =:= screening_denies_egress_failover_peer;
    TestCase =:= screening_discards_unauthorized_command;
    TestCase =:= screening_denies_non_s6a_request;
    TestCase =:= screening_denies_missing_policy;
    TestCase =:= screening_symmetric_topology;
    TestCase =:= screening_symmetric_guards;
    TestCase =:= screening_symmetric_retry;
    TestCase =:= screening_named_policy;
    TestCase =:= failures;
    TestCase =:= malformed_s6a_answer_uncorrelated;
    TestCase =:= malformed_s6a_answer_no_retry;
    TestCase =:= concurrent;
    TestCase =:= watchdog_suspect;
    TestCase =:= drain_preserves_answer_before_deadline;
    TestCase =:= drain_deadline_answers_pending_with_3002;
    TestCase =:= drain_no_dpa_is_bounded
->
    init_runtime_test(TestCase, C);
init_per_testcase(TestCase, C) ->
    _ = application:load(opendsc),
    F5Runtime =
        case os:type() of
            {unix, linux} -> start_f5_test_runtime();
            _ -> undefined
        end,
    Logger = logger:get_primary_config(),
    {ok, OriginalHandler} = logger:get_handler_config(default),
    Environment = snapshot_env(),
    TelemetryWasRunning = lists:keymember(telemetry, 1, application:which_applications()),
    ok = logger:set_primary_config(level, all),
    ok = logger:add_handler(
        opendsc_routing_capture,
        opendsc_capture_handler,
        #{level => all, config => #{owner => self()}}
    ),
    Hosts = [<<"mme.example.net">>, <<"sgsn.example.net">>, <<"hss.example.net">>],
    ReservedPorts = free_ports([bootstrap | Hosts]),
    Ports = maps:remove(bootstrap, ReservedPorts),
    Port = maps:get(bootstrap, ReservedPorts),
    StateRoot =
        "/tmp/opendsc-routing-state-" ++
            binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16))),
    ok = file:make_dir(StateRoot),
    ok = file:change_mode(StateRoot, 8#700),
    StateDir = filename:join(StateRoot, "state"),
    ok = file:make_dir(StateDir),
    ok = file:change_mode(StateDir, 8#700),
    CaptureDirectory = filename:join(StateRoot, "captures"),
    ok = file:make_dir(CaptureDirectory),
    ok = file:change_mode(CaptureDirectory, 8#700),
    File = filename:join(StateRoot, "routing.json"),
    Peers = [
        #{
            <<"id">> => H,
            <<"diameter_host">> => H,
            <<"diameter_realm">> => <<"example.net">>,
            <<"direction">> => <<"inbound">>,
            <<"address">> => <<"127.0.0.1">>,
            <<"local_address">> => <<"127.0.0.1">>,
            <<"local_port">> => maps:get(H, Ports)
        }
     || H <- Hosts
    ],
    ManagedDocument = #{
        <<"schema_version">> => 1,
        <<"peers">> => Peers,
        <<"partners">> => [
            #{
                <<"id">> => H,
                <<"peer_ids">> => [H],
                <<"inbound_origin_realms">> => [<<"example.net">>],
                <<"outbound_destination_realms">> => [<<"home.example.net">>],
                <<"applications">> => [16777251, 424242, 999],
                <<"commands">> => [316, 318, 6000, 999],
                <<"on_reject">> => #{
                    <<"action">> => <<"answer">>,
                    <<"result_code">> => 5003
                },
                <<"remove_avps">> => []
            }
         || H <- Hosts
        ],
        <<"routes">> =>
            [#{<<"realm">> => <<"home.example.net">>, <<"peer_id">> => <<"hss.example.net">>}]
    },
    {AuditToken, ManagementUsers} =
        case TestCase of
            hot_apply_routes -> routing_seeded_administrator();
            restart_routes -> routing_seeded_administrator();
            doic_answer_during_publication -> routing_seeded_administrator();
            doic_answer_after_disconnect_during_publication -> routing_seeded_administrator();
            doic_answer_after_policy_publication -> routing_seeded_administrator();
            _ -> {undefined, undefined}
        end,
    SeedDocument =
        case ManagementUsers of
            undefined -> ManagedDocument;
            Users -> ManagedDocument#{<<"management_users">> => Users}
        end,
    ok = file:write_file(File, json:encode(SeedDocument)),
    ok = file:change_mode(File, 8#600),
    F5Environment =
        case os:type() of
            {unix, linux} ->
                [
                    {alarm_history_path, test_history_path(F5Runtime)},
                    {alarm_startup_grace_ms,
                        case TestCase of
                            realm_unreachable -> 0;
                            _ -> 60000
                        end},
                    {alarm_raise_debounce_ms,
                        case TestCase of
                            realm_unreachable -> 0;
                            _ -> 30000
                        end},
                    {alarm_clear_debounce_ms,
                        case TestCase of
                            realm_unreachable -> 0;
                            _ -> 30000
                        end}
                ];
            _ ->
                []
        end,
    opendsc_config_test_support:install_environment(
        [
            {origin_host, <<"relay.example.net">>},
            {origin_realm, <<"example.net">>},
            {listen_address, <<"127.0.0.1">>},
            {listen_port, Port},
            {diameter_file, File},
            {config_state_dir, StateDir},
            {capture_directory, CaptureDirectory},
            {capture_storage_quota_bytes, 1048576},
            {tcp_listeners, [
                #{id => H, addresses => [<<"127.0.0.1">>], port => maps:get(H, Ports)}
             || H <- Hosts
            ]},
            {vendor_id, 10415},
            {tc_ms, 1000},
            {capx_timeout_ms, ?WAIT_MS},
            {dpa_timeout_ms, ?DPA_TIMEOUT_MS},
            {tw_ms,
                case TestCase of
                    watchdog_suspect -> 6000;
                    _ -> 60000
                end}
        ] ++
            F5Environment
    ),
    case opendsc:start() of
        ok ->
            case AuditToken of
                undefined -> ok;
                _ -> start_routing_test_audit_owner()
            end;
        StartError ->
            _ = opendsc:stop(),
            _ = logger:remove_handler(opendsc_routing_capture),
            ok = logger:set_primary_config(level, maps:get(level, Logger)),
            restore_env(Environment),
            case F5Runtime of
                undefined -> ok;
                _ -> stop_f5_test_runtime(F5Runtime)
            end,
            error({routing_application_start_failed, StartError})
    end,
    ok = await_config_ready(),
    {ok, StartedHandler} = logger:get_handler_config(default),
    true = lists:keymember(opendsc_safety, 1, maps:get(filters, StartedHandler, [])),
    ok = logger:set_primary_config(level, all),
    TelemetryId = {?MODULE, self()},
    ok = telemetry:attach(
        TelemetryId,
        [opendsc, routing, forwarded],
        fun(Event, Measurements, Metadata, Owner) ->
            Owner ! {routing_telemetry, Event, Measurements, Metadata}
        end,
        self()
    ),
    Apps = [16777251, 424242, 999],
    Sockets =
        [
            connect(Ports, H, Apps)
         || H <- [
                <<"mme.example.net">>,
                <<"sgsn.example.net">>
            ]
        ] ++ [connect(Ports, <<"hss.example.net">>, Apps)],
    case {os:type(), TestCase} of
        {{unix, linux}, realm_unreachable} ->
            await_peer_ups([
                <<"mme.example.net">>, <<"sgsn.example.net">>, <<"hss.example.net">>
            ]);
        _ ->
            ok
    end,
    ok = await_routing_ready(Hosts),
    [
        {sockets, Sockets},
        {routing_file, File},
        {routing_port, Ports},
        {routing_state_dir, StateRoot},
        {routing_logger, Logger},
        {routing_handler_filters, maps:get(filters, OriginalHandler, [])},
        {routing_env, Environment},
        {routing_telemetry_was_running, TelemetryWasRunning},
        {routing_telemetry_id, TelemetryId},
        {routing_audit_token, AuditToken},
        {routing_management_users, ManagementUsers},
        {routing_f5_runtime, F5Runtime}
        | C
    ].

end_per_testcase(same_id_retry, _C) ->
    ok;
end_per_testcase(TestCase, _C) when
    TestCase =:= avp_selection;
    TestCase =:= timeout_failover;
    TestCase =:= result_code_failover;
    TestCase =:= connection_failover;
    TestCase =:= forwarding;
    TestCase =:= doic_abated_request_never_reaches_peer;
    TestCase =:= doic_diverts_to_authorized_alternate;
    TestCase =:= doic_never_diverts_to_denied_alternate;
    TestCase =:= doic_baseline_after_expiry;
    TestCase =:= doic_baseline_after_withdrawal;
    TestCase =:= doic_host_expiry_recovery;
    TestCase =:= doic_peer_expiry_recovery;
    TestCase =:= doic_overlapping_peer_alarm;
    TestCase =:= doic_new_report_supersedes_recovery;
    TestCase =:= doic_disconnect_clears_condition;
    TestCase =:= doic_restart_clears_condition;
    TestCase =:= doic_correlated_answer_controls_next_request;
    TestCase =:= doic_host_answer_controls_next_request;
    TestCase =:= doic_other_application_answer;
    TestCase =:= doic_realm_answer_controls_next_request;
    TestCase =:= doic_rewrites_upstream_features;
    TestCase =:= doic_preserves_base_upstream_report;
    TestCase =:= doic_strips_peer_report_for_base_upstream;
    TestCase =:= doic_answer_after_policy_denial;
    TestCase =:= doic_malformed_application_answer_rejected;
    TestCase =:= doic_invalid_success_answer_does_not_apply_report;
    TestCase =:= doic_malformed_report_preserves_answer;
    TestCase =:= doic_mismatched_source_preserves_answer;
    TestCase =:= doic_host_reduction_20000;
    TestCase =:= relay_exported_spans_are_private;
    TestCase =:= capture_preserves_live_relay;
    TestCase =:= s6a_forwarding;
    TestCase =:= s6a_command_pair_forwarding;
    TestCase =:= vendor_specific_ingress;
    TestCase =:= relay_ingress;
    TestCase =:= malformed_s6a_live_inputs;
    TestCase =:= validation_mode_non_strict_request;
    TestCase =:= validation_mode_non_strict_answer;
    TestCase =:= s6a_air_node_type;
    TestCase =:= role_mapping_wire_audit;
    TestCase =:= proxy_optional_drmp_removal;
    TestCase =:= screening_spoofed_origin;
    TestCase =:= screening_denies_egress_peer;
    TestCase =:= screening_denies_egress_failover_peer;
    TestCase =:= screening_discards_unauthorized_command;
    TestCase =:= screening_denies_non_s6a_request;
    TestCase =:= screening_denies_missing_policy;
    TestCase =:= screening_symmetric_topology;
    TestCase =:= screening_symmetric_guards;
    TestCase =:= screening_symmetric_retry;
    TestCase =:= screening_named_policy;
    TestCase =:= failures;
    TestCase =:= malformed_s6a_answer_uncorrelated;
    TestCase =:= malformed_s6a_answer_no_retry;
    TestCase =:= concurrent;
    TestCase =:= watchdog_suspect;
    TestCase =:= drain_preserves_answer_before_deadline;
    TestCase =:= drain_deadline_answers_pending_with_3002;
    TestCase =:= drain_no_dpa_is_bounded
->
    lists:foreach(fun peer_close/1, get(routing_sockets)),
    stop_test_config_guard(),
    stop_test_config_manager(),
    ok = gen_server:stop(opendsc_service),
    ok = gen_server:stop(opendsc_registry),
    ok = gen_server:stop(erase(routing_lifecycle)),
    _ = persistent_term:erase({opendsc, config}),
    ok = telemetry:detach({?MODULE, self()}),
    ok = logger:remove_handler(opendsc_routing_capture),
    ok = logger:set_primary_config(level, erase(f6_logger_level)),
    lists:foreach(fun application:stop/1, lists:reverse(erase(routing_systemd_apps))),
    restore_systemd_formatter(erase(routing_systemd_formatter)),
    erase(f6_config),
    erase(routing_sockets),
    ok;
end_per_testcase(_, C) ->
    Sockets =
        case erase(routing_sockets) of
            undefined -> ?config(sockets, C);
            Updated -> Updated
        end,
    lists:foreach(fun peer_close/1, Sockets),
    ok = opendsc:stop(),
    {ok, StoppedHandler} = logger:get_handler_config(default),
    ?assertEqual(
        ?config(routing_handler_filters, C),
        maps:get(filters, StoppedHandler, [])
    ),
    ok = telemetry:detach(?config(routing_telemetry_id, C)),
    ok = logger:remove_handler(opendsc_routing_capture),
    ok = logger:set_primary_config(level, maps:get(level, ?config(routing_logger, C))),
    restore_env(?config(routing_env, C)),
    case ?config(routing_telemetry_was_running, C) of
        true ->
            ok;
        false ->
            _ = application:stop(telemetry),
            ok
    end,
    case ?config(routing_f5_runtime, C) of
        undefined -> ok;
        Runtime -> stop_f5_test_runtime(Runtime)
    end,
    _ = file:del_dir_r(?config(routing_state_dir, C)),
    ok.

restore_systemd_formatter({ok, Value}) ->
    ok = application:set_env(systemd, auto_formatter, Value);
restore_systemd_formatter(undefined) ->
    ok = application:unset_env(systemd, auto_formatter).

capture_preserves_live_relay(C) ->
    Directory = filename:join(?config(priv_dir, C), "live-capture"),
    ok = file:make_dir(Directory),
    ok = file:change_mode(Directory, 8#700),
    Options = #{
        directory => Directory,
        quota => 100000,
        retention_ms => 10000,
        peers => [#{id => <<"mme.example.net">>, enabled => true, transport => tcp}]
    },
    [MME, SGSN, HSS] = ?config(sockets, C),
    try
        {ok, Capture} = opendsc_capture:test_start_link(Options),
        unlink(Capture),
        {ok, Started} = opendsc_capture:start_capture(
            <<"mme.example.net">>, <<"operator">>, masked, 10000
        ),
        %% Proxy-Info contains opaque Proxy-State, which capture cannot classify.
        Request = remove(284, remove(9999, opendsc_s6a_peer:request(316, 226, 326, false))),
        ok = peer_send(MME, opendsc_s6a_peer:encode(Request)),
        {ok, Forward} = peer_recv(HSS, ?WAIT_MS),
        CaptureId = maps:get(capture_id, Started),
        ?assertMatch(
            {ok, #{state := stopped}},
            opendsc_capture:stop_capture(
                CaptureId, <<"operator">>, false
            )
        ),
        CaptureFile = filename:join(
            Directory, binary_to_list(<<"capture-", CaptureId/binary, ".pcapng">>)
        ),
        {ok, CaptureData} = file:read_file(CaptureFile),
        ?assert(byte_size(CaptureData) > byte_size(necto_diameter_capture_pcapng:header())),
        ?assertEqual(nomatch, binary:match(CaptureData, <<"synthetic-private-subscriber-marker">>)),
        Answer = opendsc_s6a_peer:answer(Forward),
        ok = peer_send(HSS, opendsc_s6a_peer:encode(Answer)),
        {ok, Returned} = peer_recv(MME, ?WAIT_MS),
        ?assertEqual(
            signature(Answer#diameter_packet.avps), signature(Returned#diameter_packet.avps)
        ),
        ok = gen_server:stop(Capture),
        {ok, FailingCapture} = opendsc_capture:test_start_link(
            Options#{test_failures => #{write => true}}
        ),
        unlink(FailingCapture),
        {ok, FailureStarted} = opendsc_capture:start_capture(
            <<"mme.example.net">>, <<"operator">>, masked, 10000
        ),
        FailureRequest = with_ids(Request, 227, 327),
        assert_relay_answer(MME, HSS, FailureRequest),
        await_capture_stopped(),
        FailureId = maps:get(capture_id, FailureStarted),
        MetadataFile = filename:join(
            Directory, binary_to_list(<<"capture-", FailureId/binary, ".meta">>)
        ),
        {ok, MetadataBytes} = file:read_file(MetadataFile),
        ?assertMatch(#{state := failed}, binary_to_term(MetadataBytes, [safe])),
        {Logs, _} = await_observations([{<<"capture.stopped">>, 1}], 0),
        ?assert(
            lists:any(
                fun(Log) ->
                    Event = json:decode(Log),
                    maps:get(<<"event">>, Event, undefined) =:= <<"capture.stopped">> andalso
                        maps:get(<<"category">>, maps:get(<<"reason">>, Event), undefined) =:=
                            <<"storage_failed">>
                end,
                Logs
            )
        ),
        assert_no_forwarded_request(SGSN, 50)
    after
        case whereis(opendsc_capture) of
            undefined -> ok;
            CapturePid -> gen_server:stop(CapturePid)
        end,
        {ok, Files} = file:list_dir(Directory),
        lists:foreach(fun(File) -> ok = file:delete(filename:join(Directory, File)) end, Files),
        ok = file:del_dir(Directory)
    end.

await_capture_stopped() ->
    await_condition(
        fun() -> opendsc_capture:status() =:= {ok, none} end,
        capture_failure_not_observed
    ).

relay_exported_spans_are_private(C) ->
    ok = otel_batch_processor:set_exporter(
        opendsc_trace_provider, opendsc_trace_test_exporter, {capture, self()}
    ),
    try
        discard_previous_trace_spans(),
        [MME, SGSN, HSS] = ?config(sockets, C),
        Request = opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 223, 323, false),
        ok = peer_send(MME, opendsc_s6a_peer:encode(Request)),
        {ok, Forward} = peer_recv(HSS, ?WAIT_MS),
        Answer = opendsc_s6a_peer:answer(Forward),
        ok = peer_send(HSS, opendsc_s6a_peer:encode(Answer)),
        {ok, Returned} = peer_recv(MME, ?WAIT_MS),
        ?assertEqual(
            signature(Answer#diameter_packet.avps), signature(Returned#diameter_packet.avps)
        ),
        assert_no_forwarded_request(SGSN, 50),
        {Logs, _} = await_observations([{<<"diameter.routing.forwarded">>, 1}], 1),
        Forwarded = [
            Event
         || Log <- Logs,
            Event <- [json:decode(Log)],
            maps:get(<<"event">>, Event, undefined) =:= <<"diameter.routing.forwarded">>
        ],
        [ForwardedEvent] = Forwarded,
        TraceId = binary_to_integer(
            opendsc_log_test_helpers:field(ForwardedEvent, <<"trace_id">>),
            16
        ),
        ok = otel_tracer_provider:force_flush(opendsc_trace_provider),
        Spans = receive_trace_spans_for_trace(TraceId, 7, []),
        ?assertEqual(
            lists:sort([
                <<"opendsc.request">>,
                <<"opendsc.validation">>,
                <<"opendsc.route">>,
                <<"opendsc.screening">>,
                <<"opendsc.screening">>,
                <<"opendsc.relay.attempt">>,
                <<"opendsc.proxy">>
            ]),
            lists:sort([Span#span.name || Span <- Spans])
        ),
        ?assertEqual([TraceId], lists:usort([Span#span.trace_id || Span <- Spans])),
        [Route] = [Span || Span <- Spans, Span#span.name =:= <<"opendsc.route">>],
        [Attempt] = [Span || Span <- Spans, Span#span.name =:= <<"opendsc.relay.attempt">>],
        ?assertEqual(Route#span.span_id, Attempt#span.parent_span_id),
        ?assertEqual(
            TraceId,
            binary_to_integer(opendsc_log_test_helpers:field(ForwardedEvent, <<"trace_id">>), 16)
        ),
        lists:foreach(
            fun(Secret) -> ?assertEqual(nomatch, binary:match(term_to_binary(Spans), Secret)) end,
            privacy_markers()
        ),
        ok = otel_batch_processor:set_exporter(
            opendsc_trace_provider, opendsc_trace_test_exporter, {fail, self()}
        ),
        assert_relay_answer(MME, HSS, 224, 324),
        ok = otel_tracer_provider:force_flush(opendsc_trace_provider),
        receive
            export_failed -> ok
        after ?WAIT_MS ->
            ct:fail(export_failure_not_observed)
        end,
        assert_relay_answer(MME, HSS, 225, 325),
        Provider = whereis(otel_tracer_provider_opendsc_trace_provider),
        ok = sys:suspend(Provider),
        try
            assert_relay_answer(MME, HSS, 226, 326)
        after
            ok = sys:resume(Provider)
        end,
        assert_no_forwarded_request(SGSN, 50)
    after
        ok = otel_batch_processor:set_exporter(
            opendsc_trace_provider, opendsc_trace_test_exporter, disabled
        )
    end.

assert_relay_answer(MME, HSS, Hop, End) ->
    Request = opendsc_s6a_peer:request(<<"mme.example.net">>, 316, Hop, End, false),
    assert_relay_answer(MME, HSS, Request).

assert_relay_answer(MME, HSS, Request) ->
    ok = peer_send(MME, opendsc_s6a_peer:encode(Request)),
    {ok, Forward} = peer_recv(HSS, ?WAIT_MS),
    Answer = opendsc_s6a_peer:answer(Forward),
    ok = peer_send(HSS, opendsc_s6a_peer:encode(Answer)),
    {ok, Returned} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual(signature(Answer#diameter_packet.avps), signature(Returned#diameter_packet.avps)).

receive_trace_spans_for_trace(_TraceId, 0, Acc) ->
    lists:reverse(Acc);
receive_trace_spans_for_trace(TraceId, Count, Acc) ->
    receive_trace_spans_for_trace(
        TraceId, Count, Acc, erlang:monotonic_time(millisecond) + ?WAIT_MS
    ).

receive_trace_spans_for_trace(_TraceId, 0, Acc, _Deadline) ->
    lists:reverse(Acc);
receive_trace_spans_for_trace(TraceId, Count, Acc, Deadline) ->
    Remaining = max(0, Deadline - erlang:monotonic_time(millisecond)),
    receive
        {exported_span, Span} ->
            case Span#span.trace_id =:= TraceId of
                true -> receive_trace_spans_for_trace(TraceId, Count - 1, [Span | Acc], Deadline);
                false -> receive_trace_spans_for_trace(TraceId, Count, Acc, Deadline)
            end
    after Remaining ->
        ct:fail({exported_spans_missing_for_trace, TraceId, Count})
    end.

discard_previous_trace_spans() ->
    ok = otel_tracer_provider:force_flush(opendsc_trace_provider),
    receive
        {exported_span, _Span} -> discard_previous_trace_spans()
    after 0 ->
        ok
    end.

doic_host_reduction_20000(C) ->
    ct:timetrap({minutes, 10}),
    [MME, _, HSS] = ?config(sockets, C),
    PreviousLevel = maps:get(level, logger:get_primary_config()),
    ok = logger:set_primary_config(level, warning),
    ok = opendsc_diameter_cb:test_attempt(fun(_, _) ->
        {doic_test_context, #{
            doic_transaction => #{
                upstream => #{doic => false, peer_report => false},
                local_identity => <<"relay.example.net">>
            },
            doic_draws => {
                rand:uniform(10000) - 1, rand:uniform(10000) - 1, rand:uniform(10000) - 1
            }
        }}
    end),
    try
        ok = peer_send(MME, encode(request(16777251, 316, 200, 200, false))),
        {ok, Initial} = peer_recv(HSS, ?WAIT_MS),
        Optional = fun(Code, Data) ->
            #diameter_avp{code = Code, data = Data, is_mandatory = false}
        end,
        Features = encode_avps([Optional(622, <<1:64>>)]),
        Report = encode_avps([
            Optional(624, <<1:64>>),
            Optional(626, <<0:32>>),
            Optional(627, <<25:32>>),
            Optional(625, <<600:32>>)
        ]),
        Base = opendsc_s6a_peer:answer(Initial),
        Reply = Base#diameter_packet{
            avps =
                Base#diameter_packet.avps ++
                    [
                        Optional(621, Features), Optional(623, Report)
                    ]
        },
        ok = peer_send(HSS, encode(Reply)),
        {ok, InitialAnswer} = peer_recv(MME, ?WAIT_MS),
        ?assertEqual([<<2001:32>>], data(268, InitialAnswer)),
        ?assertMatch(
            {ok, #{sequence := 1, active := true, reduction := 25}},
            opendsc_registry:doic_lookup(16777251, host, <<"hss.example.net">>)
        ),
        Parent = self(),
        {Worker, Monitor} = spawn_monitor(fun() ->
            ParentMonitor = monitor(process, Parent),
            receive
                {start, Socket} -> doic_counting_responder(Parent, ParentMonitor, Socket, 0);
                {'DOWN', ParentMonitor, process, Parent, _} -> ok
            end
        end),
        ok = gen_tcp:controlling_process(HSS, Worker),
        Worker ! {start, HSS},
        try
            Forwarded = doic_send_sample(MME, 1, 20000, 0),
            Worker ! stop,
            receive
                {doic_count, Worker, Count} ->
                    ?assertEqual(Forwarded, Count)
            after ?WAIT_MS ->
                error(doic_responder_stop_timeout)
            end,
            receive
                {'DOWN', Monitor, process, Worker, normal} -> ok
            after ?WAIT_MS -> error(doic_responder_not_stopped)
            end,
            ?assert(Forwarded >= 14600),
            ?assert(Forwarded =< 15400),
            ct:pal("Forwarded ~B of 20000 requests under a 25% Host OLR", [Forwarded])
        after
            case is_process_alive(Worker) of
                true ->
                    Worker ! stop,
                    receive
                        {'DOWN', Monitor, process, Worker, _} -> ok
                    after ?WAIT_MS -> exit(Worker, kill)
                    end;
                false ->
                    ok
            end
        end
    after
        ok = opendsc_diameter_cb:test_attempt(undefined),
        ok = logger:set_primary_config(level, PreviousLevel)
    end.

doic_send_sample(_, Index, Total, Forwarded) when Index > Total ->
    Forwarded;
doic_send_sample(MME, Index, Total, Forwarded) ->
    ok = peer_send(MME, encode(request(16777251, 316, Index + 200, Index + 200, false))),
    {ok, Answer} = peer_recv(MME, ?WAIT_MS),
    Count =
        case data(268, Answer) of
            [<<2001:32>>] -> Forwarded + 1;
            [<<5012:32>>] -> Forwarded;
            Other -> error({unexpected_doic_result, Other})
        end,
    doic_send_sample(MME, Index + 1, Total, Count).

doic_counting_responder(Parent, ParentMonitor, Socket, Count) ->
    receive
        stop ->
            ok = gen_tcp:controlling_process(Socket, Parent),
            Parent ! {doic_count, self(), Count};
        {'DOWN', ParentMonitor, process, Parent, _} ->
            ok
    after 0 ->
        case peer_recv(Socket, 100) of
            {ok, Packet} ->
                ok = peer_send(Socket, encode(opendsc_s6a_peer:answer(Packet))),
                doic_counting_responder(Parent, ParentMonitor, Socket, Count + 1);
            {error, timeout} ->
                doic_counting_responder(Parent, ParentMonitor, Socket, Count);
            {error, Reason} ->
                error({doic_responder_failed, Reason})
        end
    end.

doic_correlated_answer_controls_next_request(C) ->
    doic_wire_answer_controls_next_request(C, peer, false).

doic_host_answer_controls_next_request(C) ->
    ok = doic_wire_answer_controls_next_request(C, host, false),
    {Logs, _} = await_observations([{<<"overload_report_received">>, 1}], 0),
    Events = [json:decode(Bin) || Bin <- Logs],
    [Received] = [
        Event
     || Event <- Events,
        opendsc_log_test_helpers:field(Event, <<"event">>) =:= <<"overload_report_received">>
    ],
    ?assertEqual(
        <<"hss.example.net">>, opendsc_log_test_helpers:field(Received, <<"peer_origin_host">>)
    ),
    ?assertEqual(16777251, opendsc_log_test_helpers:field(Received, <<"application_id">>)),
    ?assertEqual(<<"accepted">>, opendsc_log_test_helpers:field(Received, <<"outcome">>)),
    ?assertEqual(<<"accepted">>, opendsc_log_test_helpers:field(Received, <<"reason">>)),
    ?assertEqual(nomatch, binary:match(term_to_binary(Received), <<"synthetic-session">>)),
    ok.

doic_realm_answer_controls_next_request(C) ->
    doic_wire_answer_controls_next_request(C, realm, false).

doic_rewrites_upstream_features(C) ->
    doic_wire_answer_controls_next_request(C, peer, true).

doic_mismatched_upstream_identity(C) ->
    doic_wire_answer_controls_next_request(C, peer, mismatched).

doic_preserves_base_upstream_report(C) ->
    doic_wire_answer_controls_next_request(C, host, base).

doic_strips_peer_report_for_base_upstream(C) ->
    doic_wire_answer_controls_next_request(C, peer, base).

doic_answer_after_policy_denial(C) ->
    ok = doic_wire_answer_controls_next_request(C, peer, false, denied),
    [Event] = doic_report_events(),
    ?assertEqual(<<"rejected">>, opendsc_log_test_helpers:field(Event, <<"outcome">>)),
    ?assertEqual(<<"unauthorized">>, opendsc_log_test_helpers:field(Event, <<"reason">>)),
    ok.

doic_answer_after_policy_publication(C) ->
    doic_wire_answer_controls_next_request(C, peer, false, policy_published).

doic_answer_after_peer_replacement(C) ->
    doic_wire_answer_controls_next_request(C, peer, false, replaced).

doic_answer_after_disconnect_during_publication(C) ->
    doic_wire_answer_controls_next_request(C, peer, false, disconnected_during_publication).

doic_other_application_answer(C) ->
    doic_wire_answer_controls_next_request(C, host, false, allowed, 424242, 6000).

doic_answer_during_publication(C) ->
    doic_wire_answer_controls_next_request(C, peer, false, transitioning).

doic_malformed_application_answer_rejected(C) ->
    doic_wire_answer_controls_next_request(C, peer, true, malformed).

doic_invalid_success_answer_does_not_apply_report(C) ->
    ok = doic_wire_answer_controls_next_request(C, peer, true, invalid_success),
    ?assertEqual([], doic_report_events()),
    ok.

doic_malformed_report_preserves_answer(C) ->
    ok = doic_wire_answer_controls_next_request(C, host, base, invalid_report),
    {Logs, _} = await_observations(
        [{<<"overload_report_received">>, 1}, {<<"diameter.integration.error">>, 1}], 0
    ),
    Events = [json:decode(Bin) || Bin <- Logs],
    [Event] = [
        E
     || E <- Events,
        opendsc_log_test_helpers:field(E, <<"event">>) =:= <<"overload_report_received">>
    ],
    ?assertEqual(<<"rejected">>, opendsc_log_test_helpers:field(Event, <<"outcome">>)),
    ?assertEqual(<<"invalid_report">>, opendsc_log_test_helpers:field(Event, <<"reason">>)),
    [Integration] = [
        E
     || E <- Events,
        opendsc_log_test_helpers:field(E, <<"event">>) =:= <<"diameter.integration.error">>,
        opendsc_log_test_helpers:field(E, <<"reason">>) =:= <<"doic_report_invalid">>
    ],
    ?assertEqual(
        <<"relay.example.net">>, opendsc_log_test_helpers:field(Integration, <<"origin_host">>)
    ),
    ?assertEqual(<<"hss.example.net">>, opendsc_log_test_helpers:field(Integration, <<"peer_id">>)),
    ?assertEqual(
        <<"hss.example.net">>, opendsc_log_test_helpers:field(Integration, <<"peer_origin_host">>)
    ),
    ?assertEqual(<<"tcp">>, opendsc_log_test_helpers:field(Integration, <<"transport_protocol">>)),
    ?assertEqual(
        <<"127.0.0.1">>, opendsc_log_test_helpers:field(Integration, <<"remote_address">>)
    ),
    ok.

doic_report_events() ->
    {Logs, _} = drain_observations(),
    [
        Event
     || Bin <- Logs,
        Event <- [json:decode(Bin)],
        opendsc_log_test_helpers:field(Event, <<"event">>) =:= <<"overload_report_received">>
    ].

doic_mismatched_source_preserves_answer(C) ->
    doic_wire_answer_controls_next_request(C, peer, true, source_mismatch).

doic_wire_answer_controls_next_request(C, Scope, UpstreamDoic) ->
    doic_wire_answer_controls_next_request(C, Scope, UpstreamDoic, allowed).

doic_wire_answer_controls_next_request(C, Scope, UpstreamDoic, AnswerPolicy) ->
    doic_wire_answer_controls_next_request(C, Scope, UpstreamDoic, AnswerPolicy, 16777251, 316).

doic_wire_answer_controls_next_request(C, Scope, UpstreamDoic, AnswerPolicy, Application, Command) ->
    [MME, _, HSS] = ?config(sockets, C),
    Peer = <<"hss.example.net">>,
    ok = opendsc_diameter_cb:test_attempt(fun(
        _, #{doic_ingress_capabilities := {ok, Upstream}, doic_local_identity := LocalIdentity}
    ) ->
        {doic_test_context, #{
            doic_transaction => #{
                upstream => Upstream,
                local_identity => LocalIdentity
            },
            doic_draws => {0, 0, 0}
        }}
    end),
    case AnswerPolicy of
        SetupMode when SetupMode =:= replaced; SetupMode =:= disconnected_during_publication ->
            Parent = self(),
            ok = opendsc_diameter_cb:test_doic_answer(fun(Owner, Id) ->
                Parent ! {doic_answer_paused, self(), Owner, Id},
                receive
                    release_doic_answer -> continue
                after 3 * ?WAIT_MS -> error(doic_answer_release_timeout)
                end
            end);
        _ ->
            ok
    end,
    try
        Optional = fun(Code, Data) ->
            #diameter_avp{code = Code, data = Data, is_mandatory = false}
        end,
        Request = request(Application, Command, 125, 458, false),
        Ingress =
            case UpstreamDoic of
                PeerMode when PeerMode =:= true; PeerMode =:= mismatched ->
                    Source =
                        case PeerMode of
                            true -> <<"mme.example.net">>;
                            mismatched -> <<"other.example.net">>
                        end,
                    InputFeatures = encode_avps([
                        Optional(622, <<49:64>>),
                        Optional(648, <<1:64>>),
                        Optional(649, Source)
                    ]),
                    Request#diameter_packet{
                        avps =
                            Request#diameter_packet.avps ++
                                [
                                    Optional(621, InputFeatures)
                                ]
                    };
                base ->
                    Request#diameter_packet{
                        avps =
                            Request#diameter_packet.avps ++
                                [Optional(621, encode_avps([Optional(622, <<1:64>>)]))]
                    };
                false ->
                    Request
            end,
        ok = peer_send(MME, encode(Ingress)),
        {ok, Forward} = peer_recv(HSS, ?WAIT_MS),
        case AnswerPolicy of
            denied ->
                {_, Peers} = get(f6_config),
                Snapshot = persistent_term:get({opendsc, config}),
                persistent_term:put(
                    {opendsc, config},
                    Snapshot#{partner_policies => test_partner_policies(Peers, [Peer])}
                );
            transitioning ->
                pause_routing_publication(C);
            disconnected_during_publication ->
                pause_routing_publication(C);
            policy_published ->
                publish_doic_policy_denial(C, Peer);
            _ ->
                ok
        end,
        [OutgoingFeatures] = data(621, Forward),
        OutgoingChildren = diameter_codec:collect_avps(<<0:160, OutgoingFeatures/binary>>),
        ExpectedVector =
            case UpstreamDoic of
                true -> <<49:64>>;
                mismatched -> <<49:64>>;
                base -> <<17:64>>;
                false -> <<17:64>>
            end,
        ?assertEqual([ExpectedVector], [
            A#diameter_avp.data
         || A <- OutgoingChildren, A#diameter_avp.code =:= 622
        ]),
        ?assertEqual([<<1:64>>], [
            A#diameter_avp.data
         || A <- OutgoingChildren, A#diameter_avp.code =:= 648
        ]),
        ?assertEqual([<<"relay.example.net">>], [
            A#diameter_avp.data
         || A <- OutgoingChildren, A#diameter_avp.code =:= 649
        ]),
        Header = Forward#diameter_packet.header,
        Features = encode_avps([
            Optional(622, <<17:64>>), Optional(648, <<1:64>>), Optional(649, Peer)
        ]),
        {ReportType, ReportSource} =
            case {Scope, AnswerPolicy} of
                {peer, source_mismatch} -> {2, [Optional(649, <<"other.example.net">>)]};
                {peer, _} -> {2, [Optional(649, Peer)]};
                {host, _} -> {0, []};
                {realm, _} -> {1, []}
            end,
        Sequence =
            case AnswerPolicy of
                invalid_report -> [];
                _ -> [Optional(624, <<1:64>>)]
            end,
        Report = encode_avps(
            Sequence ++
                [Optional(626, <<ReportType:32>>), Optional(627, <<100:32>>)] ++ ReportSource
        ),
        AnswerRealm =
            case Scope of
                realm -> <<"home.example.net">>;
                _ -> <<"example.net">>
            end,
        Answer = #diameter_packet{
            header = Header#diameter_header{is_request = false, is_error = true},
            avps =
                [
                    avp(263, <<"synthetic-session">>),
                    avp(264, Peer),
                    avp(296, AnswerRealm),
                    avp(268, <<3004:32>>),
                    Optional(281, <<"synthetic-unrelated">>),
                    Optional(621, Features),
                    Optional(623, Report),
                    Optional(648, <<1:64>>),
                    Optional(649, Peer)
                ] ++ opendsc_s6a_peer:values(284, Forward)
        },
        Response =
            case AnswerPolicy of
                malformed ->
                    remove(296, Answer);
                invalid_success ->
                    Answer#diameter_packet{
                        header = (Answer#diameter_packet.header)#diameter_header{is_error = false},
                        avps = [
                            case Avp of
                                #diameter_avp{code = 268} -> avp(268, <<2001:32>>);
                                _ -> Avp
                            end
                         || Avp <- Answer#diameter_packet.avps
                        ]
                    };
                _ ->
                    Answer
            end,
        ok = peer_send(HSS, encode(Response)),
        case AnswerPolicy of
            DisconnectMode when
                DisconnectMode =:= replaced; DisconnectMode =:= disconnected_during_publication
            ->
                receive
                    {doic_answer_paused, AnswerWorker, _Owner, Peer} ->
                        put(doic_answer_worker, AnswerWorker)
                after ?WAIT_MS -> error(doic_answer_not_paused)
                end,
                ok = peer_close(HSS),
                await_peer_down(Peer),
                Other = lists:nth(2, ?config(sockets, C)),
                case DisconnectMode of
                    replaced ->
                        Replacement = connect(
                            ?config(routing_port, C), Peer, [16777251, 424242, 999]
                        ),
                        put(routing_sockets, [MME, Other, Replacement]),
                        await_peer_ups([Peer]);
                    disconnected_during_publication ->
                        put(routing_sockets, [MME, Other])
                end,
                erase(doic_answer_worker) ! release_doic_answer;
            _ ->
                ok
        end,
        {ok, Returned} = peer_recv(MME, ?WAIT_MS),
        case AnswerPolicy of
            malformed ->
                ?assertEqual([<<5012:32>>], data(268, Returned));
            invalid_success ->
                ?assertEqual([<<5012:32>>], data(268, Returned));
            _ ->
                ?assertEqual([<<3004:32>>], data(268, Returned)),
                ?assertEqual([<<"synthetic-unrelated">>], data(281, Returned)),
                ExpectedScope =
                    case AnswerPolicy of
                        invalid_report -> invalid;
                        _ -> Scope
                    end,
                assert_doic_wire_answer(Returned, UpstreamDoic, Report, ExpectedScope)
        end,
        case AnswerPolicy of
            malformed ->
                ok;
            invalid_success ->
                ?assertEqual(
                    {ok, not_found}, opendsc_registry:doic_lookup(Application, Scope, Peer)
                );
            allowed ->
                Target =
                    case Scope of
                        realm -> <<"home.example.net">>;
                        _ -> Peer
                    end,
                ?assertMatch(
                    {ok, #{sequence := 1, active := true, reduction := 100}},
                    opendsc_registry:doic_lookup(Application, Scope, Target)
                ),
                NextRequest = request(Application, Command, 126, 459, false),
                Next = NextRequest#diameter_packet{
                    avps = NextRequest#diameter_packet.avps ++ opendsc_s6a_peer:values(621, Ingress)
                },
                ok = peer_send(MME, encode(Next)),
                {ok, Throttled} = peer_recv(MME, ?WAIT_MS),
                ExpectedResult =
                    case {UpstreamDoic, Scope} of
                        {false, _} -> 5012;
                        {_, realm} -> 5012;
                        _ -> 3004
                    end,
                ?assertEqual([<<ExpectedResult:32>>], data(268, Throttled)),
                case UpstreamDoic of
                    false ->
                        assert_no_recognized_doic(Throttled);
                    Mode when Mode =:= base; Mode =:= mismatched ->
                        ?assertEqual([], data(623, Throttled));
                    true ->
                        ok
                end,
                assert_no_forwarded_request(HSS, 100);
            denied ->
                ?assertEqual({ok, not_found}, opendsc_registry:doic_lookup(16777251, Scope, Peer));
            policy_published ->
                ?assertEqual({ok, not_found}, opendsc_registry:doic_lookup(16777251, Scope, Peer));
            replaced ->
                ?assertEqual({ok, not_found}, opendsc_registry:doic_lookup(16777251, Scope, Peer));
            disconnected_during_publication ->
                ?assertEqual({error, transitioning}, opendsc_registry:doic_publication_status()),
                release_routing_publication(),
                ?assertEqual({ok, not_found}, opendsc_registry:doic_lookup(16777251, Scope, Peer));
            invalid_report ->
                ?assertEqual({ok, not_found}, opendsc_registry:doic_lookup(16777251, Scope, Peer));
            source_mismatch ->
                ?assertEqual({ok, not_found}, opendsc_registry:doic_lookup(16777251, Scope, Peer));
            transitioning ->
                ?assertEqual(
                    {error, transitioning}, opendsc_registry:doic_publication_status()
                ),
                release_routing_publication(),
                ?assertEqual(
                    {ok, not_found}, opendsc_registry:doic_lookup(16777251, Scope, Peer)
                )
        end
    after
        case erase(doic_answer_worker) of
            undefined -> ok;
            PendingWorker -> PendingWorker ! release_doic_answer
        end,
        ok = opendsc_diameter_cb:test_doic_answer(undefined),
        release_routing_publication(),
        ok = opendsc_diameter_cb:test_attempt(undefined)
    end.

assert_no_recognized_doic(#diameter_packet{avps = Avps}) ->
    ?assertEqual([], [
        A
     || Entry <- Avps,
        #diameter_avp{code = Code, vendor_id = undefined} = A <-
            [opendsc_routing:header(Entry)],
        lists:member(Code, [621, 622, 623, 624, 625, 626, 627, 648, 649])
    ]).

publish_doic_policy_denial(C, Peer) ->
    {ok, #{version := Version}} = opendsc_config:snapshot(),
    {ok, Original} = opendsc_config:export(Version),
    Document = json:decode(Original),
    Partners = [
        case Partner of
            #{<<"id">> := Peer} -> Partner#{<<"outbound_destination_realms">> => []};
            _ -> Partner
        end
     || Partner <- maps:get(<<"partners">>, Document)
    ],
    Updated = Document#{
        <<"partners">> := Partners,
        <<"management_users">> => ?config(routing_management_users, C)
    },
    ?assertMatch(
        {ok, #{outcome := applied}},
        opendsc_config:command(?config(routing_audit_token, C), {apply, Version, Updated})
    ).

pause_routing_publication(C) ->
    {ok, #{version := Version}} = opendsc_config:snapshot(),
    {ok, Original} = opendsc_config:export(Version),
    Updated = (json:decode(Original))#{
        <<"routes">> => [],
        <<"management_users">> => ?config(routing_management_users, C)
    },
    Parent = self(),
    ok = opendsc_config:test_hook(fun
        ({before_doic_publication, _}, _) ->
            Parent ! {doic_publication_paused, self()},
            receive
                release_doic_publication -> continue
            after 3 * ?WAIT_MS -> error(doic_publication_release_timeout)
            end;
        (_, _) ->
            continue
    end),
    {Worker, Monitor} = spawn_monitor(fun() ->
        Parent !
            {doic_publication_result, self(),
                opendsc_config:command(?config(routing_audit_token, C), {apply, Version, Updated})}
    end),
    put(doic_publication_worker, {Worker, Monitor}),
    receive
        {doic_publication_paused, Manager} -> put(doic_publication_manager, Manager)
    after ?WAIT_MS ->
        error(doic_publication_not_paused)
    end.

release_routing_publication() ->
    case erase(doic_publication_manager) of
        undefined -> ok;
        Manager -> Manager ! release_doic_publication
    end,
    ok = opendsc_config:test_hook(undefined),
    case erase(doic_publication_worker) of
        undefined ->
            ok;
        {Worker, Monitor} ->
            receive
                {doic_publication_result, Worker, Result} ->
                    ?assertMatch({ok, #{outcome := applied}}, Result)
            after ?WAIT_MS -> error(doic_publication_not_finished)
            end,
            receive
                {'DOWN', Monitor, process, Worker, normal} -> ok
            after ?WAIT_MS -> error(doic_publication_worker_not_stopped)
            end
    end.

assert_doic_wire_answer(Returned, UpstreamDoic, Report, Scope) ->
    ?assertEqual([], data(648, Returned)),
    ?assertEqual([], data(649, Returned)),
    case UpstreamDoic of
        true ->
            [ReturnedFeatures] = data(621, Returned),
            ReturnedChildren = diameter_codec:collect_avps(<<0:160, ReturnedFeatures/binary>>),
            ?assertEqual([<<"relay.example.net">>], [
                A#diameter_avp.data
             || A <- ReturnedChildren, A#diameter_avp.code =:= 649
            ]);
        BaseMode when BaseMode =:= base; BaseMode =:= mismatched ->
            [ReturnedFeatures] = data(621, Returned),
            ReturnedChildren = diameter_codec:collect_avps(<<0:160, ReturnedFeatures/binary>>),
            ?assertEqual([<<1:64>>], [
                A#diameter_avp.data
             || A <- ReturnedChildren, A#diameter_avp.code =:= 622
            ]),
            ?assertEqual([], [
                A
             || A <- ReturnedChildren,
                A#diameter_avp.code =:= 648 orelse A#diameter_avp.code =:= 649
            ]);
        false ->
            assert_no_recognized_doic(Returned)
    end,
    case {UpstreamDoic, Scope} of
        {base, host} -> ?assertEqual([Report], data(623, Returned));
        _ -> ?assertEqual([], data(623, Returned))
    end.

doic_abated_request_never_reaches_peer(C) ->
    [MME, _, HSS] = ?config(sockets, C),
    Parent = self(),
    PeerId = <<"hss.example.net">>,
    ok = opendsc_diameter_cb:test_attempt(fun(_, Context) ->
        [Owner] = opendsc_registry:routing_owners(PeerId),
        Report = #{
            application_id => 16777251,
            scope => peer,
            target => PeerId,
            sequence => 1,
            reduction => 100,
            validity => 30,
            algorithm => loss
        },
        ReportContext = Context#{
            selected => {Owner, PeerId},
            doic_capabilities => #{loss => true, peer_report => true}
        },
        Parent !
            {doic_report_result, opendsc_registry:doic_apply(Owner, PeerId, ReportContext, Report)},
        {doic_test_context, #{
            doic_transaction => #{
                upstream => #{doic => false, peer_report => false},
                local_identity => <<"relay.example.net">>
            },
            doic_draws => {0, 0, 0}
        }}
    end),
    try
        ok = peer_send(MME, encode(request(16777251, 316, 123, 456, false))),
        receive
            {doic_report_result, Result} -> ?assertEqual({ok, applied}, Result)
        after ?WAIT_MS -> ct:fail(doic_report_not_applied)
        end,
        {ok, Answer} = peer_recv(MME, ?WAIT_MS),
        ?assertEqual([<<5012:32>>], data(268, Answer)),
        assert_no_forwarded_request(HSS, 100),
        assert_abatement_event(<<"throttled">>),
        Direct0 = request(16777251, 316, 124, 457, false),
        Direct = Direct0#diameter_packet{avps = [avp(293, PeerId) | Direct0#diameter_packet.avps]},
        ok = peer_send(MME, encode(Direct)),
        receive
            {doic_report_result, DirectResult} -> ?assertEqual({ok, ignored}, DirectResult)
        after ?WAIT_MS -> ct:fail(direct_doic_report_not_observed)
        end,
        {ok, DirectAnswer} = peer_recv(MME, ?WAIT_MS),
        ?assertEqual([<<5012:32>>], data(268, DirectAnswer)),
        assert_no_forwarded_request(HSS, 100)
    after
        ok = opendsc_diameter_cb:test_attempt(undefined)
    end.

doic_diverts_to_authorized_alternate(C) ->
    ok = doic_diversion(C, allowed),
    assert_abatement_event(<<"diverted">>).

doic_never_diverts_to_denied_alternate(C) ->
    doic_diversion(C, denied).

assert_abatement_event(Outcome) ->
    {Logs, _} = await_observations([{<<"abatement_applied">>, 1}], 0),
    [Event] = [
        Decoded
     || Bin <- Logs,
        Decoded <- [json:decode(Bin)],
        opendsc_log_test_helpers:field(Decoded, <<"event">>) =:= <<"abatement_applied">>
    ],
    ?assertEqual(
        <<"hss.example.net">>, opendsc_log_test_helpers:field(Event, <<"peer_origin_host">>)
    ),
    ?assertEqual(16777251, opendsc_log_test_helpers:field(Event, <<"application_id">>)),
    ?assertEqual(Outcome, opendsc_log_test_helpers:field(Event, <<"outcome">>)),
    ?assert(
        lists:member(opendsc_log_test_helpers:field(Event, <<"role">>), [
            <<"initiator">>, <<"responder">>
        ])
    ),
    ?assertEqual(nomatch, binary:match(term_to_binary(Event), <<"synthetic-session">>)),
    ok.

doic_baseline_after_expiry(C) ->
    doic_baseline_after_end(C, expiry).

doic_baseline_after_withdrawal(C) ->
    doic_baseline_after_end(C, withdrawal).

doic_host_expiry_recovery(C) ->
    doic_expiry_recovery(C, host, expire).

doic_peer_expiry_recovery(C) ->
    doic_expiry_recovery(C, peer, expire).

doic_overlapping_peer_alarm(C) ->
    [MME, _, HSS] = ?config(sockets, C),
    Parent = self(),
    Peer = <<"hss.example.net">>,
    {ok, SaslApps} = application:ensure_all_started(sasl),
    {ok, AlarmSup} = necto_alarm_sup:start_test_link(
        #{
            alarm_history_limit => 10,
            environment_discovery => false,
            environment_disk_discovery => false
        },
        [#{id => Peer}]
    ),
    ok = opendsc_diameter_cb:test_attempt(fun(_, Context) ->
        [Owner] = opendsc_registry:routing_owners(Peer),
        ReportContext = Context#{
            selected => {Owner, Peer},
            doic_capabilities => #{loss => true, peer_report => true}
        },
        Report = #{
            application_id => 16777251,
            scope => peer,
            target => Peer,
            sequence => 1,
            reduction => 100,
            validity => 30,
            algorithm => loss
        },
        {ok, applied} = opendsc_registry:doic_apply(Owner, Peer, ReportContext, Report),
        {ok, applied} = opendsc_registry:doic_apply(
            Owner, Peer, ReportContext, Report#{scope => host}
        ),
        Parent ! {alarm_reports_ready, Owner, ReportContext, Report},
        {doic_test_context, #{
            doic_transaction => #{
                upstream => #{doic => false, peer_report => false},
                local_identity => <<"relay.example.net">>
            },
            doic_draws => {0, 0, 0}
        }}
    end),
    try
        ok = peer_send(
            MME, opendsc_s6a_peer:encode(opendsc_s6a_peer:request(316, 140, 470, false))
        ),
        {Owner, Context, Report} =
            receive
                {alarm_reports_ready, O, ReportContext, R} -> {O, ReportContext, R}
            after ?WAIT_MS -> ct:fail(doic_reports_not_applied)
            end,
        assert_answer(MME, 5012),
        assert_no_forwarded_request(HSS, 100),
        await_peer_overload_alarm(Peer, true),
        _ = sys:replace_state(opendsc_registry, fun(State) ->
            _ = erlang:cancel_timer(maps:get(doic_alarm_timer, State)),
            maps:without(
                [doic_alarm_peers, doic_alarm_timer, local_alarm_observation],
                State#{state_version => 4}
            )
        end),
        ok = sys:suspend(opendsc_registry),
        try
            ok = sys:change_code(opendsc_registry, opendsc_registry, previous, [])
        after
            ok = sys:resume(opendsc_registry)
        end,
        ?assertMatch(
            #{state_version := 6, doic_alarm_peers := #{Peer := true}},
            sys:get_state(opendsc_registry)
        ),
        OldManager = whereis(necto_alarm),
        ManagerMonitor = monitor(process, OldManager),
        exit(whereis(necto_alarm_store), kill),
        receive
            {'DOWN', ManagerMonitor, process, OldManager, _} -> ok
        after ?WAIT_MS -> ct:fail(alarm_manager_restart_timeout)
        end,
        _ = supervisor:which_children(AlarmSup),
        ?assert(is_pid(whereis(necto_alarm))),
        await_peer_overload_alarm(Peer, true),
        _ = drain_observations(),
        {ok, applied} = opendsc_registry:doic_apply(
            Owner, Peer, Context, Report#{sequence => 2, validity => 0}
        ),
        _ = sys:get_state(opendsc_registry),
        await_peer_overload_alarm(Peer, true),
        assert_abatement_ended(<<"withdrawn">>),
        {ok, ignored} = opendsc_registry:doic_apply(
            Owner, Peer, Context, Report#{sequence => 2, validity => 0}
        ),
        assert_no_abatement_ended(),
        {ok, applied} = opendsc_registry:doic_apply(
            Owner, Peer, Context, Report#{scope => host, sequence => 2, validity => 0}
        ),
        await_peer_overload_alarm(Peer, false),
        assert_abatement_ended(<<"withdrawn">>),
        {ok, applied} = opendsc_registry:doic_apply(
            Owner, Peer, Context, Report#{sequence => 3, validity => 1}
        ),
        await_peer_overload_alarm(Peer, true),
        await_peer_overload_alarm(Peer, false),
        assert_abatement_ended(<<"expired">>),
        ?assertMatch(
            {ok, #{active := false, recovery := #{deadline := _}}},
            opendsc_registry:doic_lookup(16777251, peer, Peer)
        ),
        {ok, applied} = opendsc_registry:doic_apply(
            Owner, Peer, Context, Report#{sequence => 4, validity => 30}
        ),
        await_peer_overload_alarm(Peer, true),
        ok = opendsc_registry:service_event({peer_down, Owner}),
        await_peer_overload_alarm(Peer, false),
        assert_abatement_ended(<<"peer_removed">>)
    after
        ok = opendsc_diameter_cb:test_attempt(undefined),
        ok = gen_server:stop(AlarmSup),
        [ok = application:stop(App) || App <- lists:reverse(SaslApps)]
    end.

assert_abatement_ended(Reason) ->
    {Logs, _} = await_observations([{<<"abatement_ended">>, 1}], 0),
    [Event] = [
        Decoded
     || Bin <- Logs,
        Decoded <- [json:decode(Bin)],
        opendsc_log_test_helpers:field(Decoded, <<"event">>) =:= <<"abatement_ended">>
    ],
    ?assertEqual(Reason, opendsc_log_test_helpers:field(Event, <<"reason">>)),
    ?assertEqual(<<"ended">>, opendsc_log_test_helpers:field(Event, <<"outcome">>)),
    ?assertEqual(16777251, opendsc_log_test_helpers:field(Event, <<"application_id">>)),
    ?assertEqual(
        <<"hss.example.net">>, opendsc_log_test_helpers:field(Event, <<"peer_origin_host">>)
    ),
    ?assertEqual(nomatch, binary:match(term_to_binary(Event), <<"synthetic-session">>)).

assert_no_abatement_ended() ->
    {Logs, _} = drain_observations(),
    ?assertEqual([], [
        Decoded
     || Bin <- Logs,
        Decoded <- [json:decode(Bin)],
        opendsc_log_test_helpers:field(Decoded, <<"event">>) =:= <<"abatement_ended">>
    ]).

await_peer_overload_alarm(Peer, Expected) ->
    await_condition(
        fun() ->
            Alarms = necto_alarm:active(),
            ?assert(is_list(Alarms)),
            lists:any(
                fun(Alarm) -> maps:get(key, Alarm) =:= {peer_overloaded, {peer, Peer}} end,
                Alarms
            ) =:= Expected
        end,
        {peer_overload_alarm_timeout, Peer, Expected}
    ).

doic_new_report_supersedes_recovery(C) ->
    doic_expiry_recovery(C, peer, supersede).

doic_disconnect_clears_condition(C) ->
    doic_lifecycle_clears_condition(C, disconnect).

doic_restart_clears_condition(C) ->
    doic_lifecycle_clears_condition(C, restart).

doic_lifecycle_clears_condition(C, Action) ->
    [MME, SGSN, HSS] = ?config(sockets, C),
    Parent = self(),
    PeerId = <<"hss.example.net">>,
    Gate = #{
        doic_transaction => #{
            upstream => #{doic => false, peer_report => false},
            local_identity => <<"relay.example.net">>
        },
        doic_draws => {0, 0, 0}
    },
    ok = opendsc_diameter_cb:test_attempt(fun(_, Context) ->
        [Owner] = opendsc_registry:routing_owners(PeerId),
        ReportContext = Context#{
            selected => {Owner, PeerId},
            doic_capabilities => #{loss => true, peer_report => true}
        },
        Report = #{
            application_id => 16777251,
            scope => peer,
            target => PeerId,
            sequence => 1,
            reduction => 100,
            validity => 30,
            algorithm => loss
        },
        Parent !
            {doic_lifecycle_report,
                opendsc_registry:doic_apply(Owner, PeerId, ReportContext, Report)},
        {doic_test_context, Gate}
    end),
    try
        ok = peer_send(
            MME, opendsc_s6a_peer:encode(opendsc_s6a_peer:request(316, 135, 468, false))
        ),
        receive
            {doic_lifecycle_report, Result} -> ?assertEqual({ok, applied}, Result)
        after ?WAIT_MS -> ct:fail(doic_report_not_applied)
        end,
        assert_answer(MME, 5012),
        assert_no_forwarded_request(HSS, 100),
        ok = opendsc_diameter_cb:test_attempt(undefined),
        {Source, Target} =
            case Action of
                disconnect ->
                    ok = peer_close(HSS),
                    await_peer_down(PeerId),
                    ?assertEqual(
                        {ok, not_found}, opendsc_registry:doic_lookup(16777251, peer, PeerId)
                    ),
                    Reconnected = connect(?config(routing_port, C), PeerId, [16777251, 424242, 999]),
                    put(routing_sockets, [MME, SGSN, Reconnected]),
                    await_peer_ups([PeerId]),
                    {MME, Reconnected};
                restart ->
                    [NewMME, _, NewHSS] = configure(C, [route([PeerId], #{})], undefined, #{}),
                    {NewMME, NewHSS}
            end,
        ?assertEqual({ok, not_found}, opendsc_registry:doic_lookup(16777251, peer, PeerId)),
        ok = opendsc_diameter_cb:test_attempt(fun(_, _) -> {doic_test_context, Gate} end),
        ok = peer_send(
            Source, opendsc_s6a_peer:encode(opendsc_s6a_peer:request(316, 136, 469, false))
        ),
        {ok, Forward} = peer_recv(Target, ?WAIT_MS),
        answer_request(Target, Source, Forward, 136, 469)
    after
        ok = opendsc_diameter_cb:test_attempt(undefined)
    end.

doic_expiry_recovery(C, Scope, Mode) ->
    [MME, _, HSS] = ?config(sockets, C),
    Clock = atomics:new(2, []),
    atomics:put(Clock, 1, 1000000),
    atomics:put(Clock, 2, recovery_blocked_draw(Scope)),
    ok = opendsc_registry:test_doic_clock(fun(_, _) -> atomics:get(Clock, 1) end),
    Parent = self(),
    PeerId = <<"hss.example.net">>,
    ok = opendsc_diameter_cb:test_attempt(fun(_, Context) ->
        [Owner] = opendsc_registry:routing_owners(PeerId),
        Report = #{
            application_id => 16777251,
            scope => Scope,
            target => PeerId,
            sequence => 1,
            reduction => 100,
            validity => 1,
            algorithm => loss
        },
        ReportContext = Context#{
            selected => {Owner, PeerId},
            doic_capabilities => #{loss => true, peer_report => true}
        },
        Parent !
            {doic_recovery_report, Owner, ReportContext,
                opendsc_registry:doic_apply(
                    Owner, PeerId, ReportContext, Report
                )},
        Draw = atomics:get(Clock, 2),
        {doic_test_context, #{
            doic_transaction => #{
                upstream => #{doic => false, peer_report => false},
                local_identity => <<"relay.example.net">>
            },
            doic_draws => {Draw, 9999, Draw}
        }}
    end),
    try
        ok = peer_send(
            MME, opendsc_s6a_peer:encode(opendsc_s6a_peer:request(316, 130, 463, false))
        ),
        {Owner, Context} =
            receive
                {doic_recovery_report, O, ReportContext, {ok, applied}} -> {O, ReportContext}
            after ?WAIT_MS -> ct:fail(doic_report_not_applied)
            end,
        assert_answer(MME, 5012),
        assert_no_forwarded_request(HSS, 100),
        assert_abatement_event(<<"throttled">>),
        atomics:put(Clock, 1, 1001000),
        ?assertMatch(
            {ok, #{active := false, recovery := #{expiry := 1001000, deadline := 1031000}}},
            opendsc_registry:doic_lookup(16777251, Scope, PeerId)
        ),
        case Mode of
            expire ->
                ok = peer_send(
                    MME, opendsc_s6a_peer:encode(opendsc_s6a_peer:request(316, 131, 464, false))
                ),
                assert_answer(MME, 5012),
                assert_no_forwarded_request(HSS, 100),
                assert_abatement_event(<<"throttled">>),
                atomics:put(Clock, 1, 1016000),
                atomics:put(Clock, 2, recovery_midpoint_blocked_draw(Scope)),
                ok = peer_send(
                    MME, opendsc_s6a_peer:encode(opendsc_s6a_peer:request(316, 133, 466, false))
                ),
                assert_answer(MME, 5012),
                assert_no_forwarded_request(HSS, 100),
                atomics:put(Clock, 2, recovery_midpoint_allowed_draw(Scope)),
                ok = peer_send(
                    MME, opendsc_s6a_peer:encode(opendsc_s6a_peer:request(316, 134, 467, false))
                ),
                {ok, MidpointForward} = peer_recv(HSS, ?WAIT_MS),
                answer_request(HSS, MME, MidpointForward, 134, 467),
                atomics:put(Clock, 1, 1031000);
            supersede ->
                NewReport = #{
                    application_id => 16777251,
                    scope => Scope,
                    target => PeerId,
                    sequence => 2,
                    reduction => 0,
                    validity => 30,
                    algorithm => loss
                },
                ?assertEqual(
                    {ok, applied}, opendsc_registry:doic_apply(Owner, PeerId, Context, NewReport)
                ),
                ?assertMatch(
                    {ok, #{active := true, sequence := 2, recovery := undefined}},
                    opendsc_registry:doic_lookup(16777251, Scope, PeerId)
                )
        end,
        ok = peer_send(
            MME, opendsc_s6a_peer:encode(opendsc_s6a_peer:request(316, 132, 465, false))
        ),
        {ok, Forward} = peer_recv(HSS, ?WAIT_MS),
        answer_request(HSS, MME, Forward, 132, 465)
    after
        ok = opendsc_diameter_cb:test_attempt(undefined),
        ok = opendsc_registry:test_doic_clock(undefined)
    end.

recovery_blocked_draw(host) -> 9999;
recovery_blocked_draw(peer) -> 0.

recovery_midpoint_blocked_draw(host) -> 5050;
recovery_midpoint_blocked_draw(peer) -> 4949.

recovery_midpoint_allowed_draw(host) -> 5049;
recovery_midpoint_allowed_draw(peer) -> 4950.

doic_baseline_after_end(C, End) ->
    [MME, _, HSS] = ?config(sockets, C),
    Parent = self(),
    PeerId = <<"hss.example.net">>,
    Report = #{
        application_id => 16777251,
        scope => peer,
        target => PeerId,
        sequence => 1,
        reduction => 25,
        validity => 1,
        algorithm => loss
    },
    ok = opendsc_diameter_cb:test_attempt(fun(_, Context) ->
        [Owner] = opendsc_registry:routing_owners(PeerId),
        ReportContext = Context#{
            selected => {Owner, PeerId},
            doic_capabilities => #{loss => true, peer_report => true}
        },
        Parent !
            {doic_baseline_report, Owner, ReportContext,
                opendsc_registry:doic_apply(Owner, PeerId, ReportContext, Report)},
        {doic_test_context, #{
            doic_transaction => #{
                upstream => #{doic => false, peer_report => false},
                local_identity => <<"relay.example.net">>
            },
            doic_draws => {0, 0, 0}
        }}
    end),
    try
        First = opendsc_s6a_peer:request(316, 128, 461, false),
        ok = peer_send(MME, opendsc_s6a_peer:encode(First)),
        {Owner, Context} =
            receive
                {doic_baseline_report, O, ReportContext, {ok, applied}} -> {O, ReportContext}
            after ?WAIT_MS -> ct:fail(doic_report_not_applied)
            end,
        assert_answer(MME, 5012),
        assert_no_forwarded_request(HSS, 100),
        case End of
            expiry ->
                await_doic_inactive(PeerId);
            withdrawal ->
                ?assertEqual(
                    {ok, applied},
                    opendsc_registry:doic_apply(
                        Owner, PeerId, Context, Report#{sequence => 2, validity => 0}
                    )
                )
        end,
        Second = opendsc_s6a_peer:request(316, 129, 462, false),
        ok = peer_send(MME, opendsc_s6a_peer:encode(Second)),
        {ok, Forward} = peer_recv(HSS, ?WAIT_MS),
        answer_request(HSS, MME, Forward, 129, 462)
    after
        ok = opendsc_diameter_cb:test_attempt(undefined)
    end.

await_doic_inactive(PeerId) ->
    await_condition(
        fun() ->
            case opendsc_registry:doic_lookup(16777251, peer, PeerId) of
                {ok, #{active := false}} ->
                    true;
                Other ->
                    ?assertMatch({ok, #{active := true}}, Other),
                    false
            end
        end,
        doic_expiry_timeout
    ).

doic_diversion(C, AlternatePolicy) ->
    Route = route([<<"hss.example.net">>, <<"sgsn.example.net">>], #{}),
    [MME, SGSN, HSS] = configure(C, [Route], undefined, #{}),
    case AlternatePolicy of
        denied ->
            {_, Peers} = get(f6_config),
            Snapshot = persistent_term:get({opendsc, config}),
            persistent_term:put(
                {opendsc, config},
                Snapshot#{
                    partner_policies => test_partner_policies(Peers, [<<"sgsn.example.net">>])
                }
            );
        allowed ->
            ok
    end,
    Parent = self(),
    PeerId = <<"hss.example.net">>,
    ok = opendsc_diameter_cb:test_attempt(fun(_, Context) ->
        [Owner] = opendsc_registry:routing_owners(PeerId),
        Report = #{
            application_id => 16777251,
            scope => peer,
            target => PeerId,
            sequence => 1,
            reduction => 100,
            validity => 30,
            algorithm => loss
        },
        ReportContext = Context#{
            selected => {Owner, PeerId},
            doic_capabilities => #{loss => true, peer_report => true}
        },
        Parent !
            {doic_diversion_report,
                opendsc_registry:doic_apply(
                    Owner, PeerId, ReportContext, Report
                )},
        {doic_test_context, #{
            doic_transaction => #{
                upstream => #{doic => false, peer_report => false},
                local_identity => <<"relay.example.net">>
            },
            doic_draws => {0, 0, 0}
        }}
    end),
    try
        ok = peer_send(
            MME, opendsc_s6a_peer:encode(opendsc_s6a_peer:request(316, 127, 460, false))
        ),
        receive
            {doic_diversion_report, Result} -> ?assertEqual({ok, applied}, Result)
        after ?WAIT_MS -> ct:fail(doic_report_not_applied)
        end,
        case AlternatePolicy of
            allowed ->
                {ok, Forward} = peer_recv(SGSN, ?WAIT_MS),
                answer_request(SGSN, MME, Forward, 127, 460);
            denied ->
                assert_answer(MME, 5012),
                assert_no_forwarded_request(SGSN, 100)
        end,
        assert_no_forwarded_request(HSS, 100)
    after
        ok = opendsc_diameter_cb:test_attempt(undefined)
    end.

forwarding(C) ->
    [MME, _, HSS] = ?config(sockets, C),
    lists:foreach(
        fun({App, Cmd, Retransmit}) ->
            P = request(App, Cmd, 123, 456, Retransmit),
            ok = peer_send(MME, encode(P)),
            {ok, Forward} = peer_recv(HSS, ?WAIT_MS),
            FH = Forward#diameter_packet.header,
            ?assertEqual(App, FH#diameter_header.application_id),
            ?assertNotEqual(123, FH#diameter_header.hop_by_hop_id),
            ?assertEqual(456, FH#diameter_header.end_to_end_id),
            ?assertEqual(Retransmit, FH#diameter_header.is_retransmitted),
            ?assertEqual([<<"mme.example.net">>], data(282, Forward)),
            ?assertEqual([<<"opaque-synthetic">>], data(9999, Forward)),
            ReplyProxies =
                case App of
                    16777251 ->
                        Extension = encode_avps([
                            s6a_avp(1405, <<0:32>>),
                            s6a_avp(1436, encode_avps([s6a_avp(1437, <<32:32>>)]))
                        ]),
                        [
                            Proxy#diameter_avp{
                                data = <<(Proxy#diameter_avp.data)/binary, Extension/binary>>
                            }
                         || Proxy <- opendsc_s6a_peer:values(284, Forward)
                        ];
                    _ ->
                        opendsc_s6a_peer:values(284, Forward)
                end,
            Answer = #diameter_packet{
                header = FH#diameter_header{is_request = false, is_error = true},
                avps =
                    [
                        avp(263, <<"synthetic-session">>),
                        avp(264, <<"hss.example.net">>),
                        avp(296, <<"home.example.net">>),
                        avp(268, <<3004:32>>)
                    ] ++ ReplyProxies ++
                        [
                            #diameter_avp{
                                code = 9999,
                                data = <<"opaque-synthetic">>,
                                is_mandatory = false
                            }
                        ]
            },
            case App of
                16777251 ->
                    DecodedAnswer = diameter_codec:decode(
                        diameter_gen_relay, encode(Answer)
                    ),
                    ?assertEqual(ok, necto_diameter_s6a_validation:validate(DecodedAnswer, answer));
                _ ->
                    ok
            end,
            ok = peer_send(HSS, encode(Answer)),
            {ok, Returned} = peer_recv(MME, ?WAIT_MS),
            RH = Returned#diameter_packet.header,
            ?assertEqual(123, RH#diameter_header.hop_by_hop_id),
            ?assertEqual(456, RH#diameter_header.end_to_end_id),
            ?assertEqual([<<3004:32>>], data(268, Returned)),
            ?assertEqual(true, RH#diameter_header.is_error),
            ?assertEqual(data(284, Answer), data(284, Returned)),
            ?assertEqual([<<"opaque-synthetic">>], data(9999, Returned))
        end,
        [{16777251, 316, false}, {16777251, 318, true}, {424242, 6000, true}]
    ),
    assert_routing_observations(
        3,
        [{s6a, ulr}, {s6a, air}, {other, other}],
        [<<"hss.example.net">>, <<"hss.example.net">>, <<"hss.example.net">>],
        C
    ).

drain_preserves_answer_before_deadline(C) ->
    [MME, SGSN, HSS] = get(routing_sockets),
    Request = opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 123, 456, false),
    ok = peer_send(MME, opendsc_s6a_peer:encode(Request)),
    {ok, Forward} = peer_recv(HSS, ?WAIT_MS),
    Parent = self(),
    _ = spawn(fun() -> Parent ! {drain_stopped, opendsc_service:stop()} end),
    ok = await_drain_phase(),
    assert_new_connection_refused(?config(routing_port, C)),
    NewRequest = opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 987, 789, false),
    ok = peer_send(MME, opendsc_s6a_peer:encode(NewRequest)),
    assert_answer(MME, 3002),
    ?assertEqual({error, timeout}, peer_raw_recv(HSS, 4, 100)),
    Answer = opendsc_s6a_peer:answer(Forward),
    ok = peer_send(HSS, opendsc_s6a_peer:encode(Answer)),
    {ok, Returned} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<2001:32>>], data(268, Returned)),
    reply_to_dpr(MME, <<"mme.example.net">>),
    reply_to_dpr(SGSN, <<"sgsn.example.net">>),
    reply_to_dpr(HSS, <<"hss.example.net">>),
    receive
        {drain_stopped, ok} -> ok
    after ?WAIT_MS ->
        ct:fail(drain_stop_timeout)
    end.

drain_deadline_answers_pending_with_3002(_C) ->
    [MME, SGSN, HSS] = get(routing_sockets),
    Request = opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 321, 654, false),
    ok = peer_send(MME, opendsc_s6a_peer:encode(Request)),
    {ok, Forward} = peer_recv(HSS, ?WAIT_MS),
    Parent = self(),
    _ = spawn(fun() -> Parent ! {drain_stopped, opendsc_service:stop()} end),
    ok = await_drain_phase(),
    assert_answer(MME, 3002),
    LateMalformed = remove(264, opendsc_s6a_peer:answer(Forward)),
    ok = peer_send(HSS, opendsc_s6a_peer:encode(LateMalformed)),
    reply_to_dpr(MME, <<"mme.example.net">>),
    ?assertEqual({error, closed}, peer_raw_recv(MME, 0, ?WAIT_MS)),
    reply_to_dpr(SGSN, <<"sgsn.example.net">>),
    reply_to_dpr(HSS, <<"hss.example.net">>),
    receive
        {drain_stopped, ok} -> ok
    after ?WAIT_MS ->
        ct:fail(drain_stop_timeout)
    end.

drain_no_dpa_is_bounded(_C) ->
    [MME, SGSN, HSS] = get(routing_sockets),
    {Config, _Peers} = get(f6_config),
    StopLimit = maps:get(drain_timeout_ms, Config) + maps:get(dpa_timeout_ms, Config) + ?WAIT_MS,
    StartedAt = erlang:monotonic_time(millisecond),
    Parent = self(),
    _ = spawn(fun() -> Parent ! {drain_stopped, opendsc_service:stop()} end),
    ok = await_drain_phase(),
    assert_dpr(MME),
    assert_dpr(SGSN),
    assert_dpr(HSS),
    receive
        {drain_stopped, ok} ->
            ?assert(erlang:monotonic_time(millisecond) - StartedAt < StopLimit)
    after StopLimit ->
        ct:fail(drain_stop_timeout_without_dpa)
    end.

vendor_specific_ingress(C) -> s6a_forwarding(C).

relay_ingress(C) -> s6a_forwarding(C).

s6a_forwarding(C) ->
    [MME, SGSN, HSS] = ?config(sockets, C),
    lists:foreach(
        fun({Source, Host, Command, Hop, End, T}) ->
            Request = opendsc_s6a_peer:request(Host, Command, Hop, End, T),
            RequestWire = opendsc_s6a_peer:encode(Request),
            DecodedRequest = opendsc_s6a_peer:decode(RequestWire),
            ?assertEqual(
                Command,
                (DecodedRequest#diameter_packet.header)#diameter_header.cmd_code
            ),
            ?assertEqual(1, length(opendsc_s6a_peer:values(1407, DecodedRequest))),
            ok = peer_send(Source, RequestWire),
            {ok, Forward} = peer_recv(HSS, ?WAIT_MS),
            FH = Forward#diameter_packet.header,
            ?assertEqual(16777251, FH#diameter_header.application_id),
            ?assertEqual(Command, FH#diameter_header.cmd_code),
            ?assertNotEqual(Hop, FH#diameter_header.hop_by_hop_id),
            ?assertEqual(End, FH#diameter_header.end_to_end_id),
            ?assertEqual(T, FH#diameter_header.is_retransmitted),
            assert_original_avps(Request, Forward),
            ?assertEqual([Host], data(282, Forward)),
            ?assertEqual(
                [<<"opaque-private-marker">>],
                data_vendor(9999, 10415, Forward)
            ),
            Answer = opendsc_s6a_peer:answer(Forward),
            ExpectedAnswer = signature(Answer#diameter_packet.avps),
            AnswerWire = opendsc_s6a_peer:encode(Answer),
            DecodedAnswer = opendsc_s6a_peer:decode(AnswerWire),
            case Command of
                318 -> ?assertEqual(1, length(opendsc_s6a_peer:values(1413, DecodedAnswer)));
                316 -> ?assertEqual([], opendsc_s6a_peer:values(1413, DecodedAnswer))
            end,
            ok = peer_send(HSS, AnswerWire),
            {ok, Returned} = peer_recv(Source, ?WAIT_MS),
            RH = Returned#diameter_packet.header,
            ?assertEqual(Hop, RH#diameter_header.hop_by_hop_id),
            ?assertEqual(End, RH#diameter_header.end_to_end_id),
            ?assertEqual(false, RH#diameter_header.is_request),
            ?assertEqual(false, RH#diameter_header.is_retransmitted),
            ?assertEqual(ExpectedAnswer, signature(Returned#diameter_packet.avps)),
            ?assertEqual([<<"opaque-answer-marker">>], data(9998, Returned)),
            case Command of
                318 ->
                    [AuthInfoAVP] = opendsc_s6a_peer:values(1413, Returned),
                    AuthInfo = AuthInfoAVP#diameter_avp.data,
                    ?assertNotEqual(
                        nomatch,
                        binary:match(
                            AuthInfo,
                            <<"synthetic-private-kasme-marker">>
                        )
                    );
                316 ->
                    ?assertEqual([], opendsc_s6a_peer:values(1413, Returned))
            end
        end,
        [
            {MME, <<"mme.example.net">>, 316, 223, 323, false},
            {MME, <<"mme.example.net">>, 318, 224, 324, true},
            {SGSN, <<"sgsn.example.net">>, 316, 225, 325, true},
            {SGSN, <<"sgsn.example.net">>, 318, 226, 326, false}
        ]
    ),
    assert_routing_observations(
        4,
        [{s6a, ulr}, {s6a, air}, {s6a, ulr}, {s6a, air}],
        lists:duplicate(4, <<"hss.example.net">>),
        C
    ).

s6a_command_pair_forwarding(_C) ->
    [MME, SGSN, HSS] = get(routing_sockets),
    Snapshot = persistent_term:get({opendsc, config}),
    Policies = maps:get(partner_policies, Snapshot),
    Commands = maps:from_list([
        {Code, true}
     || {RequestCommand, AnswerCommand} <- s6a_command_pairs(),
        Command <- [RequestCommand, AnswerCommand],
        {Code, _Flags, _ApplicationId} <- [opendsc_s6a_r19:msg_header(Command)]
    ]),
    Applications = #{16777251 => true},
    ExpandedPolicies = maps:map(
        fun(_Id, Policy) ->
            Policy#{
                applications => maps:merge(
                    maps:get(applications, Policy, #{}), Applications
                ),
                commands => maps:merge(maps:get(commands, Policy, #{}), Commands)
            }
        end,
        Policies
    ),
    persistent_term:put({opendsc, config}, Snapshot#{partner_policies => ExpandedPolicies}),
    try
        lists:foreach(
            fun({RequestCommand, AnswerCommand}) ->
                {RequestCode, _RequestFlags, _ApplicationId} =
                    opendsc_s6a_r19:msg_header(RequestCommand),
                {AnswerCode, _AnswerFlags, _AnswerApplicationId} =
                    opendsc_s6a_r19:msg_header(AnswerCommand),
                Hop = 400 + RequestCode,
                End = 500 + RequestCode,
                Request = opendsc_s6a_peer:matrix_request(
                    RequestCommand, <<"mme.example.net">>, Hop, End, false
                ),
                ?assertEqual([], Request#diameter_packet.errors),
                ?assertEqual(ok, necto_diameter_s6a_validation:validate(Request, request)),
                ok = peer_send(MME, opendsc_s6a_peer:encode_matrix(Request)),
                {ok, Forward} = peer_recv(HSS, ?WAIT_MS),
                ForwardHeader = Forward#diameter_packet.header,
                ?assertEqual(RequestCode, ForwardHeader#diameter_header.cmd_code),
                ?assertEqual(true, ForwardHeader#diameter_header.is_request),
                ?assertNotEqual(Hop, ForwardHeader#diameter_header.hop_by_hop_id),
                ?assertEqual(End, ForwardHeader#diameter_header.end_to_end_id),
                assert_original_avps(Request, Forward),
                Answer = opendsc_s6a_peer:matrix_answer(Forward, AnswerCommand, 2001),
                ?assertEqual(ok, necto_diameter_s6a_validation:validate_answer(Answer, Forward)),
                AnswerSignature = signature(Answer#diameter_packet.avps),
                ok = peer_send(HSS, opendsc_s6a_peer:encode_matrix(Answer)),
                {ok, Returned} = peer_recv(MME, ?WAIT_MS),
                ReturnedHeader = Returned#diameter_packet.header,
                ?assertEqual(AnswerCode, ReturnedHeader#diameter_header.cmd_code),
                ?assertEqual(false, ReturnedHeader#diameter_header.is_request),
                ?assertEqual(Hop, ReturnedHeader#diameter_header.hop_by_hop_id),
                ?assertEqual(End, ReturnedHeader#diameter_header.end_to_end_id),
                ?assertEqual(AnswerSignature, signature(Returned#diameter_packet.avps))
            end,
            s6a_command_pairs()
        ),
        assert_no_forwarded_request(SGSN, 100)
    after
        persistent_term:put({opendsc, config}, Snapshot)
    end.

s6a_command_pairs() ->
    [
        {'ULR', 'ULA'},
        {'CLR', 'CLA'},
        {'AIR', 'AIA'},
        {'IDR', 'IDA'},
        {'DSR', 'DSA'},
        {'PUR', 'PUA'},
        {'RSR', 'RSA'},
        {'NOR', 'NOA'}
    ].

s6a_air_node_type(C) ->
    [MME, SGSN, HSS] = ?config(sockets, C),
    Snapshot = persistent_term:get({opendsc, config}),
    {_, Peers} = get(f6_config),
    TypedPeers = [
        case Peer of
            #{id := <<"mme.example.net">>} -> Peer#{s6a_node_type => mme};
            _ -> Peer
        end
     || Peer <- Peers
    ],
    persistent_term:put({opendsc, config}, Snapshot#{operational => #{peers => TypedPeers}}),
    try
        Base = opendsc_s6a_peer:request(<<"mme.example.net">>, 318, 230, 330, false),
        ok = peer_send(MME, opendsc_s6a_peer:encode(Base)),
        {ok, Missing} = peer_recv(MME, ?WAIT_MS),
        ?assertEqual([<<5005:32>>], data(268, Missing)),
        ?assert(failed_avp_contains(Missing, 1408, 10415)),
        ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
        Prohibited = Base#diameter_packet{
            avps = Base#diameter_packet.avps ++ [s6a_avp(1409, <<>>)]
        },
        ok = peer_send(MME, opendsc_s6a_peer:encode(Prohibited)),
        {ok, Rejected} = peer_recv(MME, ?WAIT_MS),
        ?assertEqual([<<5008:32>>], data(268, Rejected)),
        ?assert(failed_avp_contains(Rejected, 1409, 10415)),
        ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
        Valid0 = replace(264, <<"MME.EXAMPLE.NET">>, Base),
        Valid = Valid0#diameter_packet{
            avps = Valid0#diameter_packet.avps ++ [s6a_avp(1408, <<>>)]
        },
        ok = peer_send(MME, opendsc_s6a_peer:encode(Valid)),
        {ok, ValidForward} = peer_recv(HSS, ?WAIT_MS),
        ok = peer_send(HSS, opendsc_s6a_peer:encode(opendsc_s6a_peer:answer(ValidForward))),
        {ok, ValidAnswer} = peer_recv(MME, ?WAIT_MS),
        ?assertEqual([<<2001:32>>], data(268, ValidAnswer)),
        Relayed = replace(264, <<"other.example.net">>, Base),
        ok = peer_send(MME, opendsc_s6a_peer:encode(Relayed)),
        {ok, Forward} = peer_recv(HSS, ?WAIT_MS),
        ok = peer_send(HSS, opendsc_s6a_peer:encode(opendsc_s6a_peer:answer(Forward))),
        {ok, Answer} = peer_recv(MME, ?WAIT_MS),
        ?assertEqual([<<2001:32>>], data(268, Answer)),
        Current = persistent_term:get({opendsc, config}),
        Policies = maps:get(partner_policies, Current),
        MmePolicy = maps:get(<<"mme.example.net">>, Policies),
        MappedPolicies = Policies#{
            <<"mme.example.net">> => MmePolicy#{
                origin_node_types => #{<<"other.example.net">> => sgsn}
            }
        },
        persistent_term:put({opendsc, config}, Current#{partner_policies => MappedPolicies}),
        ok = peer_send(MME, opendsc_s6a_peer:encode(Relayed)),
        {ok, MappedError} = peer_recv(MME, ?WAIT_MS),
        ?assertEqual([<<5005:32>>], data(268, MappedError)),
        ?assert(failed_avp_contains(MappedError, 1409, 10415)),
        ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
        ValidRelayed = Relayed#diameter_packet{
            avps = Relayed#diameter_packet.avps ++ [s6a_avp(1409, <<>>)]
        },
        ok = peer_send(MME, opendsc_s6a_peer:encode(ValidRelayed)),
        {ok, MappedForward} = peer_recv(HSS, ?WAIT_MS),
        ok = peer_send(HSS, encode(opendsc_s6a_peer:answer(MappedForward))),
        {ok, MappedAnswer} = peer_recv(MME, ?WAIT_MS),
        ?assertEqual([<<2001:32>>], data(268, MappedAnswer)),
        ok = peer_send(SGSN, opendsc_s6a_peer:encode(Relayed)),
        {ok, OtherPartnerForward} = peer_recv(HSS, ?WAIT_MS),
        ok = peer_send(HSS, encode(opendsc_s6a_peer:answer(OtherPartnerForward))),
        {ok, OtherPartnerAnswer} = peer_recv(SGSN, ?WAIT_MS),
        ?assertEqual([<<2001:32>>], data(268, OtherPartnerAnswer)),
        Pur0 = replace(264, <<"mme.example.net">>, request(16777251, 321, 342, 342, false)),
        Pur = Pur0#diameter_packet{
            avps =
                Pur0#diameter_packet.avps ++
                    [
                        avp(277, <<1:32>>), avp(1, <<"synthetic-user">>), s6a_avp(1635, <<2:32>>)
                    ]
        },
        ok = peer_send(MME, encode(Pur)),
        {ok, PurError} = peer_recv(MME, ?WAIT_MS),
        ?assertEqual([<<5004:32>>], data(268, PurError)),
        ?assert(failed_avp_contains(PurError, 1635, 10415)),
        ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
        Ulr = opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 343, 343, false),
        ok = peer_send(MME, encode(replace_s6a(1405, <<(1 bsl 3):32>>, Ulr))),
        {ok, UlrError} = peer_recv(MME, ?WAIT_MS),
        ?assertEqual([<<5004:32>>], data(268, UlrError)),
        ?assert(failed_avp_contains(UlrError, 1405, 10415)),
        ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100))
    after
        persistent_term:put({opendsc, config}, Snapshot)
    end.

malformed_s6a_live_inputs(C) ->
    [MME, _SGSN, HSS] = ?config(sockets, C),
    Cases = [
        {316, 1032, missing},
        {316, 1405, missing},
        {316, 1407, missing},
        {318, 1407, missing},
        {316, 1032, invalid_enum}
    ],
    Property = proper:forall(proper_types:elements(Cases), fun({Command, Code, Kind}) ->
        Id = erlang:unique_integer([positive]) band 16#FFFFFFFF,
        Request = opendsc_s6a_peer:request(<<"mme.example.net">>, Command, Id, Id, false),
        Malformed =
            case Kind of
                missing ->
                    remove(Code, Request);
                invalid_enum ->
                    replace_s6a(Code, <<9999:32>>, Request)
            end,
        ok = peer_send(MME, opendsc_s6a_peer:encode(Malformed)),
        {ok, Answer} = peer_recv(MME, ?WAIT_MS),
        ExpectedCode =
            case Kind of
                missing -> 5005;
                invalid_enum -> 5004
            end,
        Checks = [
            data(268, Answer) =:= [<<ExpectedCode:32>>],
            (Answer#diameter_packet.header)#diameter_header.is_error =:= false,
            failed_avp_contains(Answer, Code, 10415),
            peer_raw_recv(HSS, 0, 100) =:= {error, timeout}
        ],
        Service = whereis(opendsc_service),
        Result =
            lists:all(fun(Check) -> Check end, Checks) andalso
                is_pid(Service) andalso is_process_alive(Service),
        case Result of
            true ->
                true;
            false ->
                ct:pal("malformed case ~p failed checks ~p (service ~p)", [
                    {Command, Code, Kind},
                    Checks,
                    Service
                ]),
                false
        end
    end),
    ?assert(proper:quickcheck(Property, [{numtests, 24}])),
    AvpLengthProperty = proper:forall(proper_types:integer(0, 7), fun(Length) ->
        Request = opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 227, 327, false),
        Wire = opendsc_s6a_peer:encode(Request),
        <<Header:20/binary, Code:32, Flags:8, _Length:24, Rest/binary>> = Wire,
        MalformedWire = <<Header/binary, Code:32, Flags:8, Length:24, Rest/binary>>,
        assert_live_protocol_error(MME, HSS, MalformedWire, 5014),
        true
    end),
    ?assert(proper:quickcheck(AvpLengthProperty, [{numtests, 8}])),
    VersionProperty = proper:forall(proper_types:integer(0, 254), fun(Value) ->
        Version =
            case Value of
                0 -> 0;
                _ -> Value + 1
            end,
        Request = opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 227, 327, false),
        <<_Version:8, Rest/binary>> = opendsc_s6a_peer:encode(Request),
        assert_live_protocol_error(MME, HSS, <<Version:8, Rest/binary>>, 5011),
        true
    end),
    ?assert(proper:quickcheck(VersionProperty, [{numtests, 8}])),
    lists:foreach(
        fun({Code, Data}) ->
            Child = encode_avps([s6a_avp(Code, Data)]),
            Air = opendsc_s6a_peer:request(<<"mme.example.net">>, 318, 230, 330, false),
            Conflict = Air#diameter_packet{
                avps =
                    Air#diameter_packet.avps ++
                        [
                            s6a_avp(1408, Child), s6a_avp(1409, Child)
                        ]
            },
            ok = peer_send(MME, opendsc_s6a_peer:encode(Conflict)),
            {ok, ConflictAnswer} = peer_recv(MME, ?WAIT_MS),
            ?assertEqual([<<5004:32>>], data(268, ConflictAnswer)),
            ?assert(failed_avp_contains(ConflictAnswer, 1409, 10415)),
            ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100))
        end,
        [{1411, <<0:240>>}, {1412, <<0:32>>}]
    ),
    Apn = s6a_avp(
        1430,
        encode_avps([
            s6a_avp(1423, <<1:32>>), s6a_avp(1456, <<0:32>>), avp(493, <<"synthetic">>)
        ])
    ),
    Profile = s6a_avp(
        1429,
        encode_avps([
            s6a_avp(1428, <<0:32>>), s6a_avp(1423, <<1:32>>), Apn
        ])
    ),
    Subscription = s6a_avp(1400, encode_avps([Profile])),
    Idr0 = request(16777251, 319, 231, 331, false),
    Idr = Idr0#diameter_packet{
        avps =
            Idr0#diameter_packet.avps ++
                [
                    avp(277, <<1:32>>),
                    avp(293, <<"hss.example.net">>),
                    avp(1, <<"synthetic-user">>),
                    Subscription
                ]
    },
    ok = peer_send(MME, encode(Idr)),
    {ok, IdrAnswer} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<5005:32>>], data(268, IdrAnswer)),
    ?assert(failed_avp_contains(IdrAnswer, 1431, 10415)),
    ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
    BarredIdr = Idr0#diameter_packet{
        avps =
            Idr0#diameter_packet.avps ++
                [
                    avp(277, <<1:32>>),
                    avp(293, <<"hss.example.net">>),
                    avp(1, <<"synthetic-user">>),
                    s6a_avp(1400, encode_avps([s6a_avp(1424, <<1:32>>)]))
                ]
    },
    ok = peer_send(MME, encode(BarredIdr)),
    {ok, BarredIdrAnswer} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<5005:32>>], data(268, BarredIdrAnswer)),
    ?assert(failed_avp_contains(BarredIdrAnswer, 1425, 10415)),
    ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
    AllocationPriority = s6a_avp(1034, encode_avps([s6a_avp(1046, <<1:32>>)])),
    Qos = s6a_avp(
        1431,
        encode_avps([
            AllocationPriority, s6a_avp(1028, <<9:32>>)
        ])
    ),
    Ambr = s6a_avp(
        1435,
        encode_avps([
            s6a_avp(515, <<1:32>>), s6a_avp(516, <<1:32>>)
        ])
    ),
    InvalidApn = s6a_avp(
        1430,
        encode_avps([
            s6a_avp(1423, <<1:32>>),
            s6a_avp(1456, <<0:32>>),
            avp(493, <<"synthetic">>),
            Qos,
            Ambr,
            s6a_avp(1682, <<1:32>>)
        ])
    ),
    InvalidProfile = s6a_avp(
        1429,
        encode_avps([
            s6a_avp(1428, <<0:32>>), s6a_avp(1423, <<1:32>>), InvalidApn
        ])
    ),
    InvalidIdr = Idr0#diameter_packet{
        avps =
            Idr0#diameter_packet.avps ++
                [
                    avp(277, <<1:32>>),
                    avp(293, <<"hss.example.net">>),
                    avp(1, <<"synthetic-user">>),
                    s6a_avp(1400, encode_avps([InvalidProfile]))
                ]
    },
    ok = peer_send(MME, encode(InvalidIdr)),
    {ok, InvalidIdrAnswer} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<5004:32>>], data(268, InvalidIdrAnswer)),
    ?assert(failed_avp_contains(InvalidIdrAnswer, 1682, 10415)),
    ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
    InvalidCsg = s6a_avp(1436, encode_avps([s6a_avp(1437, <<1:32>>)])),
    InvalidCsgIdr = replace_s6a(1400, encode_avps([InvalidCsg]), InvalidIdr),
    ok = peer_send(MME, encode(InvalidCsgIdr)),
    {ok, InvalidCsgAnswer} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<5004:32>>], data(268, InvalidCsgAnswer)),
    ?assert(failed_avp_contains(InvalidCsgAnswer, 1437, 10415)),
    ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
    SpecificApn = s6a_avp(1472, encode_avps([avp(486, <<>>), avp(493, <<"internet">>)])),
    lists:foreach(
        fun({Name, Extra, Expected, FailedCode, Vendor}) ->
            WildcardApn = s6a_avp(
                1430,
                encode_avps([
                    s6a_avp(1423, <<1:32>>),
                    s6a_avp(1456, <<0:32>>),
                    avp(493, Name),
                    Qos,
                    Ambr
                    | Extra
                ])
            ),
            WildcardProfile = s6a_avp(
                1429,
                encode_avps([s6a_avp(1428, <<0:32>>), s6a_avp(1423, <<1:32>>), WildcardApn])
            ),
            WildcardIdr = replace_s6a(1400, encode_avps([WildcardProfile]), InvalidIdr),
            ok = peer_send(MME, encode(WildcardIdr)),
            {ok, WildcardAnswer} = peer_recv(MME, ?WAIT_MS),
            ?assertEqual([<<Expected:32>>], data(268, WildcardAnswer)),
            ?assert(failed_avp_contains(WildcardAnswer, FailedCode, Vendor)),
            ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100))
        end,
        [
            {<<"*">>, [], 5004, 493, undefined},
            {<<"internet">>, [SpecificApn], 5008, 1472, 10415},
            {<<"bad..name">>, [], 5004, 493, undefined}
        ]
    ),
    DuplicateAddressApn = s6a_avp(
        1430,
        encode_avps([
            s6a_avp(1423, <<1:32>>),
            s6a_avp(1456, <<0:32>>),
            avp(493, <<"synthetic">>),
            Qos,
            Ambr,
            s6a_avp(848, <<1:16, 192, 0, 2, 1>>),
            s6a_avp(848, <<1:16, 192, 0, 2, 2>>)
        ])
    ),
    DuplicateAddressProfile = s6a_avp(
        1429,
        encode_avps([
            s6a_avp(1428, <<0:32>>), s6a_avp(1423, <<1:32>>), DuplicateAddressApn
        ])
    ),
    DuplicateAddressIdr = replace_s6a(1400, encode_avps([DuplicateAddressProfile]), InvalidIdr),
    ok = peer_send(MME, encode(DuplicateAddressIdr)),
    {ok, DuplicateAddressAnswer} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<5004:32>>], data(268, DuplicateAddressAnswer)),
    ?assert(failed_avp_contains(DuplicateAddressAnswer, 848, 10415)),
    ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
    ZeroApn = s6a_avp(
        1430,
        encode_avps([
            s6a_avp(1423, <<0:32>>),
            s6a_avp(1456, <<0:32>>),
            avp(493, <<"synthetic">>),
            Qos,
            Ambr
        ])
    ),
    ZeroProfile = s6a_avp(
        1429,
        encode_avps([
            s6a_avp(1428, <<0:32>>), s6a_avp(1423, <<1:32>>), ZeroApn
        ])
    ),
    ZeroIdr = Idr0#diameter_packet{
        avps =
            Idr0#diameter_packet.avps ++
                [
                    avp(277, <<1:32>>),
                    avp(293, <<"hss.example.net">>),
                    avp(1, <<"synthetic-user">>),
                    s6a_avp(1400, encode_avps([ZeroProfile]))
                ]
    },
    ok = peer_send(MME, encode(ZeroIdr)),
    {ok, ZeroIdrAnswer} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<5004:32>>], data(268, ZeroIdrAnswer)),
    ?assert(failed_avp_contains(ZeroIdrAnswer, 1423, 10415)),
    ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
    DuplicateApns = [
        s6a_avp(
            1430,
            encode_avps([
                s6a_avp(1423, <<1:32>>),
                s6a_avp(1456, <<0:32>>),
                avp(493, Name),
                Qos,
                Ambr
            ])
        )
     || Name <- [<<"synthetic-one">>, <<"synthetic-two">>]
    ],
    DuplicateProfile = s6a_avp(
        1429,
        encode_avps([s6a_avp(1428, <<0:32>>), s6a_avp(1423, <<1:32>>) | DuplicateApns])
    ),
    DuplicateIdr = replace_s6a(1400, encode_avps([DuplicateProfile]), ZeroIdr),
    ok = peer_send(MME, encode(DuplicateIdr)),
    {ok, DuplicateIdrAnswer} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<5004:32>>], data(268, DuplicateIdrAnswer)),
    ?assert(failed_avp_contains(DuplicateIdrAnswer, 1423, 10415)),
    ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
    DuplicateServices = [
        s6a_avp(
            1430,
            encode_avps([
                s6a_avp(1423, <<Context:32>>),
                s6a_avp(1456, <<0:32>>),
                avp(493, Name),
                Qos,
                Ambr
            ])
        )
     || {Context, Name} <- [{1, <<"synthetic">>}, {2, <<"SyNtHeTiC">>}]
    ],
    ServiceProfile = s6a_avp(
        1429,
        encode_avps([s6a_avp(1428, <<0:32>>), s6a_avp(1423, <<1:32>>) | DuplicateServices])
    ),
    ServiceIdr = replace_s6a(1400, encode_avps([ServiceProfile]), ZeroIdr),
    ok = peer_send(MME, encode(ServiceIdr)),
    {ok, ServiceIdrAnswer} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<5004:32>>], data(268, ServiceIdrAnswer)),
    ?assert(failed_avp_contains(ServiceIdrAnswer, 493, undefined)),
    ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
    Scef = s6a_avp(3125, <<"scef.example.net">>),
    Monitor = s6a_avp(3122, encode_avps([Scef, s6a_avp(3127, <<6:32>>)])),
    MissingReference = s6a_avp(
        3122,
        encode_avps([Scef, s6a_avp(3127, <<6:32>>), s6a_avp(1684, <<"example.net">>)])
    ),
    ExcessReports = s6a_avp(
        3122,
        encode_avps([
            Scef,
            s6a_avp(3127, <<6:32>>),
            s6a_avp(3124, <<1:32>>),
            s6a_avp(1684, <<"example.net">>),
            s6a_avp(3128, <<1:32>>)
        ])
    ),
    Pattern = s6a_avp(3113, encode_avps([Scef])),
    InvalidMonitorType = s6a_avp(
        3122,
        encode_avps([
            Scef,
            s6a_avp(3127, <<12:32>>),
            s6a_avp(3124, <<1:32>>),
            s6a_avp(1684, <<"example.net">>)
        ])
    ),
    InvalidLocations = [
        {
            s6a_avp(
                3122,
                encode_avps([
                    Scef,
                    s6a_avp(3127, <<2:32>>),
                    s6a_avp(3124, <<1:32>>),
                    s6a_avp(1684, <<"example.net">>),
                    s6a_avp(3135, encode_avps([s6a_avp(Code, <<Value:32>>)]))
                ])
            ),
            5004,
            Code
        }
     || {Code, Value} <- [{3136, 2}, {3137, 5}]
    ],
    InvalidReachability = s6a_avp(
        3122,
        encode_avps([
            Scef,
            s6a_avp(3127, <<1:32>>),
            s6a_avp(3124, <<1:32>>),
            s6a_avp(1684, <<"example.net">>),
            s6a_avp(3129, encode_avps([s6a_avp(3132, <<1:32>>)]))
        ])
    ),
    lists:foreach(
        fun({Group, Expected, MissingCode}) ->
            MonitoringIdr = replace_s6a(1400, encode_avps([Group]), ZeroIdr),
            ok = peer_send(MME, encode(MonitoringIdr)),
            {ok, MonitoringAnswer} = peer_recv(MME, ?WAIT_MS),
            ?assertEqual([<<Expected:32>>], data(268, MonitoringAnswer)),
            ?assert(failed_avp_contains(MonitoringAnswer, MissingCode, 10415)),
            ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100))
        end,
        [
            {Monitor, 5005, 1684},
            {MissingReference, 5005, 3124},
            {ExcessReports, 5004, 3128},
            {Pattern, 5005, 3124},
            {InvalidMonitorType, 5004, 3127},
            {InvalidReachability, 5004, 3132}
        ] ++ InvalidLocations
    ),
    Pdp = s6a_avp(
        1469,
        encode_avps([
            s6a_avp(1423, <<1:32>>),
            s6a_avp(1470, <<16#21>>),
            s6a_avp(1404, <<0>>),
            avp(493, <<"synthetic">>),
            s6a_avp(1621, <<2:16, 0:128>>)
        ])
    ),
    Gprs = s6a_avp(1467, encode_avps([s6a_avp(1468, <<0:32>>), Pdp])),
    PdpIdr = Idr0#diameter_packet{
        avps =
            Idr0#diameter_packet.avps ++
                [
                    avp(277, <<1:32>>),
                    avp(293, <<"hss.example.net">>),
                    avp(1, <<"synthetic-user">>),
                    s6a_avp(1400, encode_avps([Gprs]))
                ]
    },
    ok = peer_send(MME, encode(PdpIdr)),
    {ok, PdpError} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<5008:32>>], data(268, PdpError)),
    ?assert(failed_avp_contains(PdpError, 1621, 10415)),
    ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
    InvalidExtTypePdp = s6a_avp(
        1469,
        encode_avps([
            s6a_avp(1423, <<1:32>>),
            s6a_avp(1470, <<16#21>>),
            s6a_avp(1404, <<0>>),
            avp(493, <<"synthetic">>),
            s6a_avp(1620, <<16#21>>)
        ])
    ),
    InvalidExtTypeGprs = s6a_avp(
        1467, encode_avps([s6a_avp(1468, <<0:32>>), InvalidExtTypePdp])
    ),
    InvalidExtTypeIdr = replace_s6a(1400, encode_avps([InvalidExtTypeGprs]), PdpIdr),
    ok = peer_send(MME, encode(InvalidExtTypeIdr)),
    {ok, InvalidExtTypeAnswer} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<5004:32>>], data(268, InvalidExtTypeAnswer)),
    ?assert(failed_avp_contains(InvalidExtTypeAnswer, 1620, 10415)),
    ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
    lists:foreach(
        fun({Group, Job, Measurements, Extra, Result, FailedCode}) ->
            Mdt = s6a_avp(
                Group,
                encode_avps([s6a_avp(1623, <<Job:32>>) | Measurements ++ Extra])
            ),
            Trace = s6a_avp(
                1458,
                encode_avps([
                    s6a_avp(1459, <<0:48>>),
                    s6a_avp(1462, <<0:32>>),
                    s6a_avp(1463, <<0:8>>),
                    s6a_avp(1465, <<0:8>>),
                    s6a_avp(1452, <<1:16, 127, 0, 0, 1>>),
                    Mdt
                ])
            ),
            TraceIdr = Idr0#diameter_packet{
                avps =
                    Idr0#diameter_packet.avps ++
                        [
                            avp(277, <<1:32>>),
                            avp(293, <<"hss.example.net">>),
                            avp(1, <<"synthetic-user">>),
                            s6a_avp(1400, encode_avps([Trace]))
                        ]
            },
            ok = peer_send(MME, encode(TraceIdr)),
            {ok, TraceError} = peer_recv(MME, ?WAIT_MS),
            ?assertEqual([<<Result:32>>], data(268, TraceError)),
            ?assert(failed_avp_contains(TraceError, FailedCode, 10415)),
            ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100))
        end,
        [
            {1720, 0, [s6a_avp(1625, <<(1 bsl 28):32>>)], [], 5005, 1723},
            {1720, 0, [s6a_avp(1625, <<(1 bsl 29):32>>)], [], 5005, 1724},
            {1720, 0, [s6a_avp(1625, <<(1 bsl 26):32>>)], [], 5005, 1722},
            {1720, 0, [s6a_avp(1625, <<(1 bsl 27):32>>)], [], 5005, 1722},
            {1720, 0, [s6a_avp(1625, <<(1 bsl 24):32>>)], [], 5005, 1626},
            {1720, 0, [s6a_avp(1625, <<(1 bsl 24):32>>)], [s6a_avp(1626, <<(1 bsl 25):32>>)], 5005,
                1629},
            {1720, 0, [s6a_avp(1625, <<(1 bsl 25):32>>)], [s6a_avp(1629, <<128:32>>)], 5004, 1629},
            {1720, 0, [s6a_avp(1625, <<(1 bsl 25):32>>)], [s6a_avp(1630, <<128:32>>)], 5004, 1630},
            {1720, 0, [s6a_avp(1625, <<(1 bsl 25):32>>)], [s6a_avp(1721, <<128:32>>)], 5004, 1721},
            {1622, 1, [], [], 5005, 1631},
            {1622, 6, [], [s6a_avp(1631, <<0:32>>)], 5005, 1632},
            {1622, 0, [], [], 5005, 1625},
            {1622, 0, [s6a_avp(1625, <<(1 bsl 24):32>>)], [], 5005, 1626},
            {1622, 0, [s6a_avp(1625, <<(1 bsl 24):32>>)], [s6a_avp(1626, <<(1 bsl 24):32>>)], 5005,
                1627}
        ]
    ),
    PatternSet = s6a_avp(
        3114,
        encode_avps([
            s6a_avp(3115, <<1:32>>), s6a_avp(3116, <<5:32>>)
        ])
    ),
    CommunicationPattern = s6a_avp(
        3113,
        encode_avps([
            s6a_avp(3125, <<"scef.example.net">>), s6a_avp(3124, <<1:32>>), PatternSet
        ])
    ),
    PatternIdr = Idr0#diameter_packet{
        avps =
            Idr0#diameter_packet.avps ++
                [
                    avp(277, <<1:32>>),
                    avp(293, <<"hss.example.net">>),
                    avp(1, <<"synthetic-user">>),
                    s6a_avp(1400, encode_avps([CommunicationPattern]))
                ]
    },
    ok = peer_send(MME, encode(PatternIdr)),
    {ok, PatternAnswer} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<5008:32>>], data(268, PatternAnswer)),
    ?assert(failed_avp_contains(PatternAnswer, 3116, 10415)),
    ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
    InvalidPatternSet = s6a_avp(3114, encode_avps([s6a_avp(3115, <<2:32>>)])),
    InvalidPattern = s6a_avp(
        3113,
        encode_avps([
            s6a_avp(3125, <<"scef.example.net">>), s6a_avp(3124, <<1:32>>), InvalidPatternSet
        ])
    ),
    InvalidPatternIdr = Idr0#diameter_packet{
        avps =
            Idr0#diameter_packet.avps ++
                [
                    avp(277, <<1:32>>),
                    avp(293, <<"hss.example.net">>),
                    avp(1, <<"synthetic-user">>),
                    s6a_avp(1400, encode_avps([InvalidPattern]))
                ]
    },
    ok = peer_send(MME, encode(InvalidPatternIdr)),
    {ok, InvalidPatternAnswer} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<5004:32>>], data(268, InvalidPatternAnswer)),
    ?assert(failed_avp_contains(InvalidPatternAnswer, 3115, 10415)),
    ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
    InvalidTrafficSet = s6a_avp(3114, encode_avps([s6a_avp(3183, <<5:32>>)])),
    InvalidTrafficPattern = s6a_avp(
        3113,
        encode_avps([
            s6a_avp(3125, <<"scef.example.net">>), s6a_avp(3124, <<1:32>>), InvalidTrafficSet
        ])
    ),
    InvalidTrafficIdr = replace_s6a(1400, encode_avps([InvalidTrafficPattern]), InvalidPatternIdr),
    ok = peer_send(MME, encode(InvalidTrafficIdr)),
    {ok, InvalidTrafficAnswer} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<5004:32>>], data(268, InvalidTrafficAnswer)),
    ?assert(failed_avp_contains(InvalidTrafficAnswer, 3183, 10415)),
    ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
    InvalidBatterySet = s6a_avp(3114, encode_avps([s6a_avp(3185, <<3:32>>)])),
    InvalidBatteryPattern = s6a_avp(
        3113,
        encode_avps([
            s6a_avp(3125, <<"scef.example.net">>), s6a_avp(3124, <<1:32>>), InvalidBatterySet
        ])
    ),
    InvalidBatteryIdr = replace_s6a(1400, encode_avps([InvalidBatteryPattern]), InvalidPatternIdr),
    ok = peer_send(MME, encode(InvalidBatteryIdr)),
    {ok, InvalidBatteryAnswer} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<5004:32>>], data(268, InvalidBatteryAnswer)),
    ?assert(failed_avp_contains(InvalidBatteryAnswer, 3185, 10415)),
    ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
    StatefulUlr = opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 232, 332, false),
    ok = peer_send(MME, encode(replace(277, <<0:32>>, StatefulUlr))),
    {ok, StatefulAnswer} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<5004:32>>], data(268, StatefulAnswer)),
    ?assert(failed_avp_contains(StatefulAnswer, 277, undefined)),
    ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
    lists:foreach(
        fun({Code, Mandatory}) ->
            Ulr = opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 235, 335, false),
            InvalidUlr = Ulr#diameter_packet{
                avps =
                    Ulr#diameter_packet.avps ++
                        [
                            #diameter_avp{code = Code, data = <<1:32>>, is_mandatory = Mandatory}
                        ]
            },
            ok = peer_send(MME, encode(InvalidUlr)),
            {ok, Answer} = peer_recv(MME, ?WAIT_MS),
            ?assertEqual([<<5008:32>>], data(268, Answer)),
            ?assert(failed_avp_contains(Answer, Code, undefined)),
            ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100))
        end,
        [{Code, Mandatory} || Code <- [27, 291], Mandatory <- [false, true]]
    ),
    Dsr0 = request(16777251, 320, 233, 333, false),
    Dsr = Dsr0#diameter_packet{
        avps =
            Dsr0#diameter_packet.avps ++
                [
                    avp(277, <<1:32>>),
                    avp(293, <<"hss.example.net">>),
                    avp(1, <<"synthetic-user">>),
                    s6a_avp(1421, <<(1 bsl 21):32>>)
                ]
    },
    ok = peer_send(MME, encode(Dsr)),
    {ok, DsrAnswer} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<5005:32>>], data(268, DsrAnswer)),
    ?assert(failed_avp_contains(DsrAnswer, 3125, 10415)),
    ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
    DsrNoFlags = remove(1421, Dsr),
    InvalidEdrx = DsrNoFlags#diameter_packet{
        avps =
            DsrNoFlags#diameter_packet.avps ++
                [
                    s6a_avp(1421, <<0:32>>),
                    s6a_avp(1705, encode_avps([s6a_avp(1032, <<1004:32>>)]))
                ]
    },
    ok = peer_send(MME, encode(InvalidEdrx)),
    {ok, EdrxAnswer} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<5004:32>>], data(268, EdrxAnswer)),
    ?assert(failed_avp_contains(EdrxAnswer, 1705, 10415)),
    ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
    InvalidExternal = DsrNoFlags#diameter_packet{
        avps =
            DsrNoFlags#diameter_packet.avps ++
                [
                    s6a_avp(1421, <<0:32>>),
                    s6a_avp(3111, <<"synthetic@example.net">>)
                ]
    },
    ok = peer_send(MME, encode(InvalidExternal)),
    {ok, ExternalAnswer} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<5004:32>>], data(268, ExternalAnswer)),
    ?assert(failed_avp_contains(ExternalAnswer, 3111, 10415)),
    ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
    Rsr0 = request(16777251, 322, 234, 334, false),
    RsrBase = Rsr0#diameter_packet{
        avps = Rsr0#diameter_packet.avps ++ [avp(277, <<1:32>>), avp(293, <<"hss.example.net">>)]
    },
    RsrCases = [
        {[s6a_avp(1400, <<>>)], 1400},
        {
            [
                s6a_avp(1670, <<"reset-1">>),
                s6a_avp(1400, <<>>),
                s6a_avp(1685, encode_avps([s6a_avp(1421, <<0:32>>)]))
            ],
            1685
        }
    ],
    lists:foreach(
        fun({Extra, FailedCode}) ->
            InvalidRsr = RsrBase#diameter_packet{avps = RsrBase#diameter_packet.avps ++ Extra},
            ok = peer_send(MME, encode(InvalidRsr)),
            {ok, RsrAnswer} = peer_recv(MME, ?WAIT_MS),
            ?assertEqual([<<5008:32>>], data(268, RsrAnswer)),
            ?assert(failed_avp_contains(RsrAnswer, FailedCode, 10415)),
            ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100))
        end,
        RsrCases
    ),
    Nor0 = request(16777251, 323, 236, 336, false),
    NorBase = Nor0#diameter_packet{
        avps =
            Nor0#diameter_packet.avps ++
                [avp(277, <<1:32>>), avp(293, <<"hss.example.net">>), avp(1, <<"synthetic-user">>)]
    },
    PdnStatus = s6a_avp(
        3181,
        encode_avps([
            avp(493, <<"synthetic">>), s6a_avp(3182, <<1:32>>)
        ])
    ),
    InvalidPdnType = s6a_avp(
        3181,
        encode_avps([
            avp(493, <<"synthetic">>), s6a_avp(3182, <<0:32>>), s6a_avp(1456, <<3:32>>)
        ])
    ),
    UndefinedPdnStatus = s6a_avp(
        3181,
        encode_avps([
            avp(493, <<"synthetic">>), s6a_avp(3182, <<2:32>>)
        ])
    ),
    ReportCases = [
        {[s6a_avp(3127, <<1:32>>)], 5005, 3140},
        {[s6a_avp(3127, <<10:32>>), PdnStatus], 5004, 3182},
        {[s6a_avp(3127, <<10:32>>), InvalidPdnType], 5004, 1456},
        {[s6a_avp(3127, <<4:32>>), UndefinedPdnStatus], 5004, 3182},
        {[s6a_avp(3127, <<12:32>>)], 5004, 3127}
    ],
    lists:foreach(
        fun({Members, Result, FailedCode}) ->
            Report = s6a_avp(3123, encode_avps([s6a_avp(3124, <<1:32>>) | Members])),
            InvalidNor = NorBase#diameter_packet{
                avps = NorBase#diameter_packet.avps ++ [Report#diameter_avp{is_mandatory = false}]
            },
            ok = peer_send(MME, encode(InvalidNor)),
            {ok, NorAnswer} = peer_recv(MME, ?WAIT_MS),
            ?assertEqual([<<Result:32>>], data(268, NorAnswer)),
            ?assert(failed_avp_contains(NorAnswer, FailedCode, 10415)),
            ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100))
        end,
        ReportCases
    ),
    lists:foreach(
        fun(Rat) ->
            ULR = opendsc_s6a_peer:request(<<"mme.example.net">>, 316, Rat, Rat, false),
            ok = peer_send(MME, encode(replace_s6a(1032, <<Rat:32>>, ULR))),
            {ok, Forward} = peer_recv(HSS, ?WAIT_MS),
            ?assertEqual([<<Rat:32>>], data_vendor(1032, 10415, Forward)),
            ok = peer_send(HSS, opendsc_s6a_peer:encode(opendsc_s6a_peer:answer(Forward))),
            {ok, Answer} = peer_recv(MME, ?WAIT_MS),
            ?assertEqual([<<2001:32>>], data(268, Answer))
        end,
        [1005, 1031, 2003]
    ),
    Request = opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 228, 328, false),
    <<Prefix:4/binary, Flags:8, Rest/binary>> = opendsc_s6a_peer:encode(Request),
    assert_live_protocol_error(MME, HSS, <<Prefix/binary, (Flags bor 16#20):8, Rest/binary>>, 3008).

validation_mode_non_strict_request(C) ->
    [MME, _SGSN, HSS] = ?config(sockets, C),
    ok = await_peer_ups([<<"hss.example.net">>]),
    #{operational := #{peers := Peers}} = persistent_term:get({opendsc, config}),
    [IngressPeer] = [Peer || Peer <- Peers, maps:get(id, Peer) =:= <<"mme.example.net">>],
    ?assertEqual(non_strict, maps:get(validation_mode, IngressPeer)),
    Request = opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 2201, 3201, false),
    Malformed = remove(1405, Request),
    ok = peer_send(MME, encode(Malformed)),
    {ok, Forward} = peer_recv(HSS, ?WAIT_MS),
    ?assertEqual(316, (Forward#diameter_packet.header)#diameter_header.cmd_code),
    ?assertEqual([], data(1405, Forward)),
    assert_tolerated_event(request, 1405, 10415),
    ok = peer_send(HSS, encode(opendsc_s6a_peer:answer(Forward))),
    {ok, Returned} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<5012:32>>], data(268, Returned)),
    SpoofedInvalid = replace(
        296,
        <<"spoof.example.net">>,
        remove(1405, opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 2203, 3203, false))
    ),
    ok = peer_send(MME, encode(SpoofedInvalid)),
    {ok, SpoofRejected} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<5003:32>>], data(268, SpoofRejected)),
    ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
    RequestWire = opendsc_s6a_peer:encode(
        opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 2202, 3202, false)
    ),
    <<Header:20/binary, Code:32, Flags:8, _Length:24, Rest/binary>> = RequestWire,
    assert_live_protocol_error(
        MME, HSS, <<Header/binary, Code:32, Flags:8, 7:24, Rest/binary>>, 5014
    ).

validation_mode_non_strict_answer(C) ->
    [MME, _SGSN, HSS] = ?config(sockets, C),
    #{operational := #{peers := Peers}} = persistent_term:get({opendsc, config}),
    [AnswerPeer] = [Peer || Peer <- Peers, maps:get(id, Peer) =:= <<"hss.example.net">>],
    ?assertEqual(non_strict, maps:get(validation_mode, AnswerPeer)),
    Request = opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 2211, 3211, false),
    ok = peer_send(MME, encode(Request)),
    {ok, Forward} = peer_recv(HSS, ?WAIT_MS),
    Answer = opendsc_s6a_peer:answer(Forward),
    DuplicateResult = Answer#diameter_packet{
        avps = Answer#diameter_packet.avps ++ [avp(268, <<2001:32>>)]
    },
    ok = peer_send(HSS, encode(DuplicateResult)),
    {ok, Returned} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<2001:32>>, <<2001:32>>], data(268, Returned)),
    assert_tolerated_event(answer, 268, undefined),
    ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
    AllocationRequest = opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 2213, 3213, false),
    ok = peer_send(MME, encode(AllocationRequest)),
    {ok, AllocationForward} = peer_recv(HSS, ?WAIT_MS),
    AllocationAnswer = opendsc_s6a_peer:answer(AllocationForward),
    ApnAmbr = s6a_avp(1435, encode_avps([s6a_avp(515, <<1:32>>), s6a_avp(516, <<1:32>>)])),
    ApnPriority = s6a_avp(1034, encode_avps([s6a_avp(1046, <<1:32>>)])),
    ApnQos = s6a_avp(1431, encode_avps([ApnPriority, s6a_avp(1028, <<9:32>>)])),
    ApnConfig = s6a_avp(
        1430,
        encode_avps([
            s6a_avp(1423, <<1:32>>),
            s6a_avp(1456, <<0:32>>),
            avp(493, <<"synthetic">>),
            ApnQos,
            ApnAmbr,
            s6a_avp(1438, <<1:32>>)
        ])
    ),
    ApnProfile = s6a_avp(
        1429,
        encode_avps([s6a_avp(1428, <<0:32>>), s6a_avp(1423, <<2:32>>), ApnConfig])
    ),
    ApnSubscription = s6a_avp(
        1400, encode_avps([s6a_avp(1424, <<0:32>>), ApnAmbr, ApnProfile])
    ),
    ok = peer_send(
        HSS,
        encode(AllocationAnswer#diameter_packet{
            avps = AllocationAnswer#diameter_packet.avps ++ [ApnSubscription]
        })
    ),
    {ok, AllocationReturned} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<2001:32>>], data(268, AllocationReturned)),
    assert_tolerated_event(answer, 1438, 10415),
    ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
    InvalidRequest = remove(
        1405, opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 2212, 3212, false)
    ),
    ok = peer_send(MME, encode(InvalidRequest)),
    {ok, Rejected} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<5005:32>>], data(268, Rejected)),
    ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)).

assert_live_protocol_error(MME, HSS, Wire, ExpectedCode) ->
    ok = peer_send(MME, Wire),
    {ok, Answer} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<ExpectedCode:32>>], data(268, Answer)),
    ?assertEqual(
        ExpectedCode div 1000 =:= 3, (Answer#diameter_packet.header)#diameter_header.is_error
    ),
    ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
    Service = whereis(opendsc_service),
    ?assert(is_pid(Service) andalso is_process_alive(Service)).

replace_s6a(Code, Data, #diameter_packet{avps = Avps} = Packet) ->
    Packet#diameter_packet{
        avps =
            [
                Avp
             || Avp <- Avps,
                not (Avp#diameter_avp.code =:= Code andalso Avp#diameter_avp.vendor_id =:= 10415)
            ] ++ [s6a_avp(Code, Data)]
    }.

malformed_s6a_answer_uncorrelated(_C) ->
    [MME, _SGSN, HSS] = get(routing_sockets),
    Request = opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 219, 319, false),
    ok = peer_send(MME, opendsc_s6a_peer:encode(Request)),
    {ok, Forward} = peer_recv(HSS, ?WAIT_MS),
    Answer = opendsc_s6a_peer:answer(Forward),
    Header = Answer#diameter_packet.header,
    Uncorrelated = remove(
        264,
        Answer#diameter_packet{
            header = Header#diameter_header{
                hop_by_hop_id = Header#diameter_header.hop_by_hop_id bxor 1
            }
        }
    ),
    ok = peer_send(HSS, opendsc_s6a_peer:encode(Uncorrelated)),
    ?assertEqual({error, timeout}, peer_raw_recv(MME, 0, 100)),
    ok = peer_send(HSS, opendsc_s6a_peer:encode(Answer)),
    {ok, Returned} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<2001:32>>], data(268, Returned)),
    ?assertEqual(
        219,
        (Returned#diameter_packet.header)#diameter_header.hop_by_hop_id
    ).

malformed_s6a_answer_no_retry(_C) ->
    [MME, _SGSN, HSS] = get(routing_sockets),
    Parent = self(),
    OriginalSnapshot = persistent_term:get({opendsc, config}),
    OriginalPolicies = maps:get(partner_policies, OriginalSnapshot),
    TestPolicies = maps:map(
        fun(_, Policy) ->
            Policy#{commands => (maps:get(commands, Policy))#{319 => true}}
        end,
        OriginalPolicies
    ),
    persistent_term:put({opendsc, config}, OriginalSnapshot#{partner_policies => TestPolicies}),
    ok = opendsc_diameter_cb:test_attempt(fun(Tried, _Context) ->
        Parent ! {malformed_answer_attempt, Tried}
    end),
    try
        ErrorRequest = opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 239, 339, false),
        ok = peer_send(MME, encode(ErrorRequest)),
        {ok, ErrorForward} = peer_recv(HSS, ?WAIT_MS),
        receive
            {malformed_answer_attempt, []} -> ok
        after ?WAIT_MS ->
            ct:fail(missing_error_answer_attempt)
        end,
        [ErrorSession] = data(263, ErrorForward),
        DuplicateError = #diameter_packet{
            header = (ErrorForward#diameter_packet.header)#diameter_header{
                is_request = false, is_error = true
            },
            avps = [
                avp(263, ErrorSession),
                avp(264, <<"hss.example.net">>),
                avp(296, <<"example.net">>),
                avp(268, <<3004:32>>),
                avp(268, <<3004:32>>)
            ]
        },
        ok = peer_send(HSS, encode(DuplicateError)),
        {ok, DuplicateErrorResult} = peer_recv(MME, ?WAIT_MS),
        ?assertEqual([<<5012:32>>], data(268, DuplicateErrorResult)),
        assert_validation_event(answer, 5009),
        receive
            {malformed_answer_attempt, ErrorRetry} -> ct:fail({unexpected_retry, ErrorRetry})
        after 150 ->
            ok
        end,
        ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
        GroupRequest = opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 240, 340, false),
        ok = peer_send(MME, encode(GroupRequest)),
        {ok, GroupForward} = peer_recv(HSS, ?WAIT_MS),
        receive
            {malformed_answer_attempt, []} -> ok
        after ?WAIT_MS ->
            ct:fail(missing_group_error_answer_attempt)
        end,
        [GroupSession] = data(263, GroupForward),
        GroupError = #diameter_packet{
            header = (GroupForward#diameter_packet.header)#diameter_header{
                is_request = false, is_error = true
            },
            avps = [
                avp(263, GroupSession),
                avp(264, <<"hss.example.net">>),
                avp(296, <<"example.net">>),
                avp(268, <<3004:32>>),
                avp(297, encode_avps([avp(266, <<10415:32>>)])),
                s6a_avp(1405, <<0:32>>)
            ]
        },
        ok = peer_send(HSS, encode(GroupError)),
        {ok, GroupErrorResult} = peer_recv(MME, ?WAIT_MS),
        ?assertEqual([<<5012:32>>], data(268, GroupErrorResult)),
        assert_validation_event(answer, 5005),
        receive
            {malformed_answer_attempt, GroupRetry} -> ct:fail({unexpected_retry, GroupRetry})
        after 150 ->
            ok
        end,
        ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
        ProxyRequest = opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 241, 341, false),
        ok = peer_send(MME, encode(ProxyRequest)),
        {ok, ProxyForward} = peer_recv(HSS, ?WAIT_MS),
        receive
            {malformed_answer_attempt, []} -> ok
        after ?WAIT_MS ->
            ct:fail(missing_proxy_group_error_answer_attempt)
        end,
        [ProxySession] = data(263, ProxyForward),
        InvalidProxy = avp(
            284,
            encode_avps([
                avp(280, <<"proxy.example.net">>),
                avp(33, <<"synthetic">>),
                s6a_avp(1436, <<>>)
            ])
        ),
        ProxyError = #diameter_packet{
            header = (ProxyForward#diameter_packet.header)#diameter_header{
                is_request = false, is_error = true
            },
            avps = [
                avp(263, ProxySession),
                avp(264, <<"hss.example.net">>),
                avp(296, <<"example.net">>),
                avp(268, <<3004:32>>),
                InvalidProxy
            ]
        },
        ok = peer_send(HSS, encode(ProxyError)),
        {ok, ProxyErrorResult} = peer_recv(MME, ?WAIT_MS),
        ?assertEqual([<<5012:32>>], data(268, ProxyErrorResult)),
        assert_validation_event(answer, 5005),
        receive
            {malformed_answer_attempt, ProxyRetry} -> ct:fail({unexpected_retry, ProxyRetry})
        after 150 ->
            ok
        end,
        ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
        ExtensionRequest = opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 242, 342, false),
        ok = peer_send(MME, encode(ExtensionRequest)),
        {ok, ExtensionForward} = peer_recv(HSS, ?WAIT_MS),
        receive
            {malformed_answer_attempt, []} -> ok
        after ?WAIT_MS ->
            ct:fail(missing_extension_error_answer_attempt)
        end,
        [ExtensionSession] = data(263, ExtensionForward),
        ExtensionError = #diameter_packet{
            header = (ExtensionForward#diameter_packet.header)#diameter_header{
                is_request = false, is_error = true
            },
            avps = [
                avp(263, ExtensionSession),
                avp(264, <<"hss.example.net">>),
                avp(296, <<"example.net">>),
                avp(268, <<3004:32>>),
                s6a_avp(3185, <<7:32>>)
            ]
        },
        ok = peer_send(HSS, encode(ExtensionError)),
        {ok, ExtensionErrorResult} = peer_recv(MME, ?WAIT_MS),
        ?assertEqual([<<5012:32>>], data(268, ExtensionErrorResult)),
        assert_validation_event(answer, 5004),
        receive
            {malformed_answer_attempt, ExtensionRetry} ->
                ct:fail({unexpected_retry, ExtensionRetry})
        after 150 ->
            ok
        end,
        ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
        Idr = request(16777251, 319, 237, 337, false),
        IdrRequest = Idr#diameter_packet{
            avps =
                Idr#diameter_packet.avps ++
                    [
                        avp(277, <<1:32>>),
                        avp(293, <<"hss.example.net">>),
                        avp(1, <<"synthetic-user">>),
                        s6a_avp(1400, <<>>)
                    ]
        },
        ok = peer_send(MME, encode(IdrRequest)),
        {ok, IdrForward} = peer_recv(HSS, ?WAIT_MS),
        receive
            {malformed_answer_attempt, []} -> ok
        after ?WAIT_MS ->
            ct:fail(missing_monitoring_report_attempt)
        end,
        [IdrSession] = data(263, IdrForward),
        MissingReachability = s6a_avp(
            3123, encode_avps([s6a_avp(3124, <<1:32>>), s6a_avp(3127, <<1:32>>)])
        ),
        IdrAnswer = #diameter_packet{
            header = (IdrForward#diameter_packet.header)#diameter_header{is_request = false},
            avps = [
                avp(263, IdrSession),
                avp(277, <<1:32>>),
                avp(268, <<2001:32>>),
                avp(264, <<"hss.example.net">>),
                avp(296, <<"example.net">>),
                MissingReachability
            ]
        },
        ok = peer_send(HSS, encode(IdrAnswer)),
        {ok, IdrError} = peer_recv(MME, ?WAIT_MS),
        ?assertEqual([<<5012:32>>], data(268, IdrError)),
        assert_validation_event(answer, 5005),
        receive
            {malformed_answer_attempt, IdrRetry} -> ct:fail({unexpected_retry, IdrRetry})
        after 150 ->
            ok
        end,
        ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
        RequestedState = IdrRequest#diameter_packet{
            header = (IdrRequest#diameter_packet.header)#diameter_header{
                hop_by_hop_id = 243, end_to_end_id = 343
            },
            avps = IdrRequest#diameter_packet.avps ++ [s6a_avp(1490, <<4:32>>)]
        },
        ok = peer_send(MME, encode(RequestedState)),
        {ok, StateForward} = peer_recv(HSS, ?WAIT_MS),
        receive
            {malformed_answer_attempt, []} -> ok
        after ?WAIT_MS ->
            ct:fail(missing_requested_state_attempt)
        end,
        [StateSession] = data(263, StateForward),
        StateAnswer = #diameter_packet{
            header = (StateForward#diameter_packet.header)#diameter_header{is_request = false},
            avps = [
                avp(263, StateSession),
                avp(277, <<1:32>>),
                avp(268, <<2001:32>>),
                avp(264, <<"hss.example.net">>),
                avp(296, <<"example.net">>)
            ]
        },
        ok = peer_send(HSS, encode(StateAnswer)),
        {ok, StateError} = peer_recv(MME, ?WAIT_MS),
        ?assertEqual([<<5012:32>>], data(268, StateError)),
        assert_validation_event(answer, 5005),
        receive
            {malformed_answer_attempt, StateRetry} -> ct:fail({unexpected_retry, StateRetry})
        after 150 ->
            ok
        end,
        ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
        CurrentLocation0 = replace_s6a(1490, <<16:32>>, RequestedState),
        CurrentLocationRequest = CurrentLocation0#diameter_packet{
            header = (CurrentLocation0#diameter_packet.header)#diameter_header{
                hop_by_hop_id = 244, end_to_end_id = 344
            }
        },
        ok = peer_send(MME, encode(CurrentLocationRequest)),
        {ok, CurrentLocationForward} = peer_recv(HSS, ?WAIT_MS),
        receive
            {malformed_answer_attempt, []} -> ok
        after ?WAIT_MS ->
            ct:fail(missing_current_location_attempt)
        end,
        [CurrentSession] = data(263, CurrentLocationForward),
        CurrentLocationAnswer = StateAnswer#diameter_packet{
            header = (CurrentLocationForward#diameter_packet.header)#diameter_header{
                is_request = false
            },
            avps = [
                avp(263, CurrentSession),
                avp(277, <<1:32>>),
                avp(268, <<2001:32>>),
                avp(264, <<"hss.example.net">>),
                avp(296, <<"example.net">>)
            ]
        },
        ok = peer_send(HSS, encode(CurrentLocationAnswer)),
        {ok, CurrentLocationError} = peer_recv(MME, ?WAIT_MS),
        ?assertEqual([<<5012:32>>], data(268, CurrentLocationError)),
        assert_validation_event(answer, 5004),
        receive
            {malformed_answer_attempt, CurrentRetry} -> ct:fail({unexpected_retry, CurrentRetry})
        after 150 ->
            ok
        end,
        ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
        MonitoringConfiguration = s6a_avp(
            3122,
            encode_avps([
                s6a_avp(3125, <<"scef.example.net">>),
                s6a_avp(1684, <<"example.net">>),
                s6a_avp(3124, <<1:32>>),
                s6a_avp(3127, <<0:32>>)
            ])
        ),
        Monitoring0 = replace_s6a(1400, encode_avps([MonitoringConfiguration]), IdrRequest),
        MonitoringRequest = Monitoring0#diameter_packet{
            header = (Monitoring0#diameter_packet.header)#diameter_header{
                hop_by_hop_id = 245, end_to_end_id = 345
            }
        },
        ok = peer_send(MME, encode(MonitoringRequest)),
        {ok, MonitoringForward} = peer_recv(HSS, ?WAIT_MS),
        receive
            {malformed_answer_attempt, []} -> ok
        after ?WAIT_MS ->
            ct:fail(missing_monitoring_status_attempt)
        end,
        [MonitoringSession] = data(263, MonitoringForward),
        MonitoringAnswer = StateAnswer#diameter_packet{
            header = (MonitoringForward#diameter_packet.header)#diameter_header{is_request = false},
            avps = [
                avp(263, MonitoringSession),
                avp(277, <<1:32>>),
                avp(268, <<2001:32>>),
                avp(264, <<"hss.example.net">>),
                avp(296, <<"example.net">>)
            ]
        },
        ok = peer_send(HSS, encode(MonitoringAnswer)),
        {ok, MonitoringError} = peer_recv(MME, ?WAIT_MS),
        ?assertEqual([<<5012:32>>], data(268, MonitoringError)),
        assert_validation_event(answer, 5005),
        receive
            {malformed_answer_attempt, MonitoringRetry} ->
                ct:fail({unexpected_retry, MonitoringRetry})
        after 150 ->
            ok
        end,
        ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
        SecondConfiguration = s6a_avp(
            3122,
            encode_avps([
                s6a_avp(3125, <<"scef.example.net">>),
                s6a_avp(1684, <<"example.net">>),
                s6a_avp(3124, <<2:32>>),
                s6a_avp(3127, <<0:32>>)
            ])
        ),
        TwoMonitors0 = replace_s6a(
            1400, encode_avps([MonitoringConfiguration, SecondConfiguration]), MonitoringRequest
        ),
        TwoMonitors = TwoMonitors0#diameter_packet{
            header = (TwoMonitors0#diameter_packet.header)#diameter_header{
                hop_by_hop_id = 246, end_to_end_id = 346
            }
        },
        ok = peer_send(MME, encode(TwoMonitors)),
        {ok, TwoMonitorForward} = peer_recv(HSS, ?WAIT_MS),
        receive
            {malformed_answer_attempt, []} -> ok
        after ?WAIT_MS ->
            ct:fail(missing_monitoring_reference_attempt)
        end,
        [TwoMonitorSession] = data(263, TwoMonitorForward),
        PartialStatus = s6a_avp(3142, encode_avps([s6a_avp(3124, <<1:32>>)])),
        PartialMonitoringAnswer = MonitoringAnswer#diameter_packet{
            header = (TwoMonitorForward#diameter_packet.header)#diameter_header{is_request = false},
            avps = [
                avp(263, TwoMonitorSession),
                avp(277, <<1:32>>),
                avp(268, <<2001:32>>),
                avp(264, <<"hss.example.net">>),
                avp(296, <<"example.net">>),
                PartialStatus
            ]
        },
        ok = peer_send(HSS, encode(PartialMonitoringAnswer)),
        {ok, PartialMonitoringError} = peer_recv(MME, ?WAIT_MS),
        ?assertEqual([<<5012:32>>], data(268, PartialMonitoringError)),
        assert_validation_event(answer, 5005),
        receive
            {malformed_answer_attempt, PartialRetry} -> ct:fail({unexpected_retry, PartialRetry})
        after 150 ->
            ok
        end,
        ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
        Request = opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 223, 323, false),
        ok = peer_send(MME, opendsc_s6a_peer:encode(Request)),
        {ok, Forward} = peer_recv(HSS, ?WAIT_MS),
        receive
            {malformed_answer_attempt, []} -> ok
        after ?WAIT_MS ->
            ct:fail(missing_initial_attempt)
        end,
        MalformedAnswer = remove(264, opendsc_s6a_peer:answer(Forward)),
        ok = peer_send(HSS, opendsc_s6a_peer:encode(MalformedAnswer)),
        {ok, LocalError} = peer_recv(MME, ?WAIT_MS),
        ?assertEqual([<<5012:32>>], data(268, LocalError)),
        ?assertEqual(false, (LocalError#diameter_packet.header)#diameter_header.is_error),
        ?assertEqual(data(263, Request), data(263, LocalError)),
        ?assertEqual(data(284, Request), data(284, LocalError)),
        ok = peer_send(HSS, opendsc_s6a_peer:encode(MalformedAnswer)),
        ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
        ?assertEqual({error, timeout}, peer_raw_recv(MME, 0, 100)),
        assert_validation_event(answer, 5005),
        receive
            {malformed_answer_attempt, Tried} -> ct:fail({unexpected_retry, Tried})
        after 150 ->
            ok
        end,
        ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
        Next = opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 224, 324, false),
        ok = peer_send(MME, opendsc_s6a_peer:encode(Next)),
        {ok, NextForward} = peer_recv(HSS, ?WAIT_MS),
        receive
            {malformed_answer_attempt, []} -> ok
        after ?WAIT_MS ->
            ct:fail(missing_subscription_test_attempt)
        end,
        NextAnswer = opendsc_s6a_peer:answer(NextForward),
        MissingStatus = NextAnswer#diameter_packet{
            avps = NextAnswer#diameter_packet.avps ++ [s6a_avp(1400, <<>>)]
        },
        ok = peer_send(HSS, encode(MissingStatus)),
        {ok, SubscriptionError} = peer_recv(MME, ?WAIT_MS),
        ?assertEqual([<<5012:32>>], data(268, SubscriptionError)),
        assert_validation_event(answer, 5005),
        receive
            {malformed_answer_attempt, Retried} -> ct:fail({unexpected_retry, Retried})
        after 150 ->
            ok
        end,
        ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
        BarringRequest = opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 229, 329, false),
        ok = peer_send(MME, encode(BarringRequest)),
        {ok, BarringForward} = peer_recv(HSS, ?WAIT_MS),
        receive
            {malformed_answer_attempt, []} -> ok
        after ?WAIT_MS ->
            ct:fail(missing_barring_attempt)
        end,
        BarringAnswer = opendsc_s6a_peer:answer(BarringForward),
        BarredSubscription = s6a_avp(1400, encode_avps([s6a_avp(1424, <<1:32>>)])),
        ok = peer_send(
            HSS,
            encode(BarringAnswer#diameter_packet{
                avps = BarringAnswer#diameter_packet.avps ++ [BarredSubscription]
            })
        ),
        {ok, BarringError} = peer_recv(MME, ?WAIT_MS),
        ?assertEqual([<<5012:32>>], data(268, BarringError)),
        assert_validation_event(answer, 5005),
        receive
            {malformed_answer_attempt, BarringRetry} -> ct:fail({unexpected_retry, BarringRetry})
        after 150 ->
            ok
        end,
        ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
        ApnRequest = opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 228, 328, false),
        ok = peer_send(MME, encode(ApnRequest)),
        {ok, ApnForward} = peer_recv(HSS, ?WAIT_MS),
        receive
            {malformed_answer_attempt, []} -> ok
        after ?WAIT_MS ->
            ct:fail(missing_apn_attempt)
        end,
        ApnAnswer = opendsc_s6a_peer:answer(ApnForward),
        ApnAmbr = s6a_avp(1435, encode_avps([s6a_avp(515, <<1:32>>), s6a_avp(516, <<1:32>>)])),
        ApnPriority = s6a_avp(1034, encode_avps([s6a_avp(1046, <<1:32>>)])),
        ApnQos = s6a_avp(1431, encode_avps([ApnPriority, s6a_avp(1028, <<9:32>>)])),
        ApnConfig = s6a_avp(
            1430,
            encode_avps([
                s6a_avp(1423, <<1:32>>),
                s6a_avp(1456, <<0:32>>),
                avp(493, <<"synthetic">>),
                ApnQos,
                ApnAmbr
            ])
        ),
        ApnProfile = s6a_avp(
            1429,
            encode_avps([s6a_avp(1428, <<0:32>>), s6a_avp(1423, <<2:32>>), ApnConfig])
        ),
        ApnSubscription = s6a_avp(
            1400, encode_avps([s6a_avp(1424, <<0:32>>), ApnAmbr, ApnProfile])
        ),
        ok = peer_send(
            HSS,
            encode(ApnAnswer#diameter_packet{
                avps = ApnAnswer#diameter_packet.avps ++ [ApnSubscription]
            })
        ),
        {ok, ApnError} = peer_recv(MME, ?WAIT_MS),
        ?assertEqual([<<5012:32>>], data(268, ApnError)),
        assert_validation_event(answer, 5004),
        receive
            {malformed_answer_attempt, ApnRetry} -> ct:fail({unexpected_retry, ApnRetry})
        after 150 ->
            ok
        end,
        ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
        NoSkip = replace_s6a(
            1405, <<2:32>>, opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 225, 325, false)
        ),
        ok = peer_send(MME, encode(NoSkip)),
        {ok, NoSkipForward} = peer_recv(HSS, ?WAIT_MS),
        receive
            {malformed_answer_attempt, []} -> ok
        after ?WAIT_MS ->
            ct:fail(missing_no_skip_attempt)
        end,
        ok = peer_send(HSS, encode(opendsc_s6a_peer:answer(NoSkipForward))),
        {ok, NoSubscriptionError} = peer_recv(MME, ?WAIT_MS),
        ?assertEqual([<<5012:32>>], data(268, NoSubscriptionError)),
        assert_validation_event(answer, 5005),
        receive
            {malformed_answer_attempt, Attempt} -> ct:fail({unexpected_retry, Attempt})
        after 150 ->
            ok
        end,
        ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
        lists:foreach(
            fun({Code, Mandatory}) ->
                LifetimeRequest = opendsc_s6a_peer:request(
                    <<"mme.example.net">>, 316, 236 + Code, 336 + Code, false
                ),
                ok = peer_send(MME, encode(LifetimeRequest)),
                {ok, LifetimeForward} = peer_recv(HSS, ?WAIT_MS),
                receive
                    {malformed_answer_attempt, []} -> ok
                after ?WAIT_MS ->
                    ct:fail(missing_lifetime_attempt)
                end,
                LifetimeAnswer = opendsc_s6a_peer:answer(LifetimeForward),
                InvalidLifetimeAnswer = LifetimeAnswer#diameter_packet{
                    avps =
                        LifetimeAnswer#diameter_packet.avps ++
                            [
                                #diameter_avp{
                                    code = Code, data = <<1:32>>, is_mandatory = Mandatory
                                }
                            ]
                },
                ok = peer_send(HSS, encode(InvalidLifetimeAnswer)),
                {ok, LifetimeError} = peer_recv(MME, ?WAIT_MS),
                ?assertEqual([<<5012:32>>], data(268, LifetimeError)),
                assert_validation_event(answer, 5008),
                receive
                    {malformed_answer_attempt, Unexpected} ->
                        ct:fail({unexpected_retry, Unexpected})
                after 150 ->
                    ok
                end,
                ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100))
            end,
            [{Code, Mandatory} || Code <- [27, 291], Mandatory <- [false, true]]
        ),
        Valid = replace_s6a(
            1405, <<2:32>>, opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 226, 326, false)
        ),
        ok = peer_send(MME, encode(Valid)),
        {ok, ValidForward} = peer_recv(HSS, ?WAIT_MS),
        receive
            {malformed_answer_attempt, []} -> ok
        after ?WAIT_MS ->
            ct:fail(missing_valid_subscription_attempt)
        end,
        Answer = opendsc_s6a_peer:answer(ValidForward),
        Subscription = s6a_avp(1400, encode_avps([s6a_avp(1424, <<0:32>>)])),
        ok = peer_send(
            HSS,
            encode(Answer#diameter_packet{
                avps = Answer#diameter_packet.avps ++ [Subscription]
            })
        ),
        {ok, ValidAnswer} = peer_recv(MME, ?WAIT_MS),
        ?assertEqual([<<2001:32>>], data(268, ValidAnswer)),
        Snapshot = persistent_term:get({opendsc, config}),
        {ok, ProxyRoles} = opendsc_roles:compile([
            #{realm => <<"home.example.net">>, application_id => 16777251, role => proxy}
        ]),
        try
            lists:foreach(
                fun({Roles, Id}) ->
                    persistent_term:put({opendsc, config}, Snapshot#{roles => Roles}),
                    Air = opendsc_s6a_peer:request(<<"mme.example.net">>, 318, Id, Id, false),
                    ok = peer_send(MME, encode(Air)),
                    {ok, AirForward} = peer_recv(HSS, ?WAIT_MS),
                    receive
                        {malformed_answer_attempt, []} -> ok
                    after ?WAIT_MS ->
                        ct:fail(missing_air_attempt)
                    end,
                    AirAnswer = opendsc_s6a_peer:answer(AirForward),
                    [AuthInfo] = opendsc_s6a_peer:values(1413, AirAnswer),
                    Vector = AuthInfo#diameter_avp.data,
                    Invalid = replace_s6a(1413, <<Vector/binary, Vector/binary>>, AirAnswer),
                    ok = peer_send(HSS, encode(Invalid)),
                    {ok, AirError} = peer_recv(MME, ?WAIT_MS),
                    ?assertEqual([<<5012:32>>], data(268, AirError)),
                    assert_validation_event(answer, 5005),
                    receive
                        {malformed_answer_attempt, UnexpectedAir} ->
                            ct:fail({unexpected_air_retry, UnexpectedAir})
                    after 150 ->
                        ok
                    end,
                    ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100))
                end,
                [{#{}, 340}, {ProxyRoles, 341}]
            )
        after
            persistent_term:put({opendsc, config}, Snapshot)
        end
    after
        persistent_term:put({opendsc, config}, OriginalSnapshot),
        ok = opendsc_diameter_cb:test_attempt(undefined)
    end.

role_mapping_wire_audit(C) ->
    [MME, SGSN, HSS] = get(routing_sockets),
    Snapshot = persistent_term:get({opendsc, config}),
    {ok, ProxyRoles} = opendsc_roles:compile([
        #{realm => <<"home.example.net">>, application_id => 16777251, role => proxy}
    ]),
    persistent_term:put({opendsc, config}, Snapshot#{roles => ProxyRoles}),
    Parent = self(),
    ok = opendsc_diameter_cb:test_attempt(fun(_Tried, Context) ->
        Parent ! {f12_selected_role, maps:get(role, Context, undefined)}
    end),
    try
        Request0 = opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 223, 323, false),
        Request = Request0#diameter_packet{
            avps =
                Request0#diameter_packet.avps ++
                    [
                        #diameter_avp{
                            code = 293,
                            data = <<"hss.example.net">>,
                            is_mandatory = true
                        }
                    ]
        },
        ok = peer_send(MME, opendsc_s6a_peer:encode(Request)),
        {ok, Forward} = peer_recv(HSS, ?WAIT_MS),
        receive
            {f12_selected_role, proxy} -> ok
        after ?WAIT_MS ->
            ct:fail(proxy_role_not_selected)
        end,
        assert_original_avps(Request, Forward),
        ?assertEqual([<<"hss.example.net">>], data(293, Forward)),
        ?assertEqual(<<"synthetic-private-session-marker">>, hd(data(263, Forward))),
        Answer = opendsc_s6a_peer:answer(Forward),
        Expected = signature(Answer#diameter_packet.avps),
        ok = peer_send(HSS, opendsc_s6a_peer:encode(Answer)),
        {ok, Returned} = peer_recv(MME, ?WAIT_MS),
        ?assertEqual(Expected, signature(Returned#diameter_packet.avps)),
        assert_no_forwarded_request(SGSN, 50),
        [MME1, SGSN1, HSS1] = configure(
            C,
            [],
            route([<<"hss.example.net">>], #{}),
            #{}
        ),
        {ok, RelayRoles} = opendsc_roles:compile([
            #{realm => <<"other.example.net">>, application_id => 16777251, role => relay}
        ]),
        CurrentSnapshot = persistent_term:get({opendsc, config}),
        persistent_term:put({opendsc, config}, CurrentSnapshot#{roles => RelayRoles}),
        RelayRequest0 = opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 224, 324, true),
        RelayRequest = replace(
            283,
            <<"other.example.net">>,
            RelayRequest0
        ),
        ok = peer_send(MME1, opendsc_s6a_peer:encode(RelayRequest)),
        {ok, RelayForward} = peer_recv(HSS1, ?WAIT_MS),
        receive
            {f12_selected_role, relay} -> ok
        after ?WAIT_MS ->
            ct:fail(relay_role_not_selected)
        end,
        assert_original_avps(RelayRequest, RelayForward),
        ?assertEqual(true, (RelayForward#diameter_packet.header)#diameter_header.is_retransmitted),
        RelayAnswer = opendsc_s6a_peer:answer(RelayForward),
        ok = peer_send(HSS1, opendsc_s6a_peer:encode(RelayAnswer)),
        {ok, RelayReturned} = peer_recv(MME1, ?WAIT_MS),
        ?assertEqual(
            signature(RelayAnswer#diameter_packet.avps),
            signature(RelayReturned#diameter_packet.avps)
        ),
        assert_no_forwarded_request(SGSN1, 50)
    after
        ok = opendsc_diameter_cb:test_attempt(undefined)
    end.

proxy_optional_drmp_removal(C) ->
    [MME, SGSN, HSS] = ?config(sockets, C),
    RemovalRule = #{
        application_id => 16777251,
        command_code => 316,
        max_depth => 1,
        path => [#{vendor_id => 0, code => 301}]
    },
    {ok, Roles} = opendsc_roles:compile([
        #{realm => <<"home.example.net">>, application_id => 16777251, role => proxy}
    ]),
    Snapshot = persistent_term:get({opendsc, config}),
    Policies = maps:get(partner_policies, Snapshot),
    IngressPolicy = maps:get(<<"mme.example.net">>, Policies),
    WithRemovalPolicy = IngressPolicy#{remove_avps => [RemovalRule]},
    persistent_term:put(
        {opendsc, config},
        Snapshot#{
            roles => Roles,
            partner_policies => Policies#{
                <<"mme.example.net">> =>
                    WithRemovalPolicy
            }
        }
    ),
    Request = with_drmp(request(16777251, 316, 223, 323, false)),
    ok = peer_send(MME, encode(Request)),
    {ok, Forward} = peer_recv(HSS, ?WAIT_MS),
    ?assertEqual([], data(301, Forward)),
    ?assertEqual([<<"mme.example.net">>], data(282, Forward)),
    {Logs, _Telemetry} = await_observations([{<<"diameter.policy.modified">>, 1}], 0),
    LogText = iolist_to_binary(Logs),
    ?assertNotEqual(nomatch, binary:match(LogText, <<"diameter.policy.modified">>)),
    ?assertNotEqual(nomatch, binary:match(LogText, <<"avp_code">>)),
    ?assertNotEqual(nomatch, binary:match(LogText, <<"301">>)),
    ?assertEqual(nomatch, binary:match(LogText, <<"opaque-private-marker">>)),
    NoRemovalPolicy = WithRemovalPolicy#{remove_avps => []},
    persistent_term:put(
        {opendsc, config},
        Snapshot#{
            roles => Roles,
            partner_policies => Policies#{
                <<"mme.example.net">> =>
                    NoRemovalPolicy
            }
        }
    ),
    Answer = opendsc_s6a_peer:answer(Forward),
    ExpectedAnswer = signature(Answer#diameter_packet.avps),
    ok = peer_send(HSS, opendsc_s6a_peer:encode(Answer)),
    {ok, Returned} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual(ExpectedAnswer, signature(Returned#diameter_packet.avps)),
    Duplicate1 = with_drmp(request(16777251, 316, 225, 325, false)),
    Duplicate2 = Duplicate1#diameter_packet{
        header =
            (Duplicate1#diameter_packet.header)#diameter_header{
                hop_by_hop_id = 226, is_retransmitted = true
            }
    },
    ok = peer_send(MME, [encode(Duplicate1), encode(Duplicate2)]),
    {ok, DuplicateForward1} = peer_recv(HSS, ?WAIT_MS),
    {ok, DuplicateForward2} = peer_recv(HSS, ?WAIT_MS),
    ?assertEqual(
        [
            (Duplicate1#diameter_packet.header)#diameter_header.end_to_end_id,
            (Duplicate2#diameter_packet.header)#diameter_header.end_to_end_id
        ],
        lists:sort([
            (DuplicateForward1#diameter_packet.header)#diameter_header.end_to_end_id,
            (DuplicateForward2#diameter_packet.header)#diameter_header.end_to_end_id
        ])
    ),
    ?assertEqual(
        2,
        length(
            lists:usort([
                (DuplicateForward1#diameter_packet.header)#diameter_header.hop_by_hop_id,
                (DuplicateForward2#diameter_packet.header)#diameter_header.hop_by_hop_id
            ])
        )
    ),
    ?assertEqual(
        [false, true],
        lists:sort([
            (DuplicateForward1#diameter_packet.header)#diameter_header.is_retransmitted,
            (DuplicateForward2#diameter_packet.header)#diameter_header.is_retransmitted
        ])
    ),
    ok = peer_send(
        HSS,
        [
            opendsc_s6a_peer:encode(opendsc_s6a_peer:answer(DuplicateForward2)),
            opendsc_s6a_peer:encode(opendsc_s6a_peer:answer(DuplicateForward1))
        ]
    ),
    Returned1 = peer_recv(MME, ?WAIT_MS),
    Returned2 = peer_recv(MME, ?WAIT_MS),
    ?assertEqual(
        [225, 226],
        lists:sort([
            (DuplicatePacket#diameter_packet.header)#diameter_header.hop_by_hop_id
         || {ok, DuplicatePacket} <- [Returned1, Returned2]
        ])
    ),
    Next = with_drmp(request(16777251, 316, 224, 324, false)),
    ok = peer_send(MME, encode(Next)),
    {ok, NextForward} = peer_recv(HSS, ?WAIT_MS),
    ?assertEqual([<<0:32>>], data(301, NextForward)),
    NextAnswer = opendsc_s6a_peer:answer(NextForward),
    ExpectedNextAnswer = signature(NextAnswer#diameter_packet.avps),
    ok = peer_send(HSS, opendsc_s6a_peer:encode(NextAnswer)),
    {ok, NextReturned} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual(ExpectedNextAnswer, signature(NextReturned#diameter_packet.avps)),
    assert_no_forwarded_request(SGSN, 50),
    SnapshotAfterApply = persistent_term:get({opendsc, config}),
    PoliciesAfterApply = maps:get(partner_policies, SnapshotAfterApply),
    InvalidRule = #{
        application_id => 16777251,
        command_code => 316,
        max_depth => 1,
        path => [#{vendor_id => 0, code => 263}]
    },
    persistent_term:put(
        {opendsc, config},
        SnapshotAfterApply#{
            partner_policies => PoliciesAfterApply#{
                <<"mme.example.net">> =>
                    IngressPolicy#{remove_avps => [InvalidRule]}
            }
        }
    ),
    Parent = self(),
    ok = opendsc_diameter_cb:test_attempt(fun(Tried, _Context) ->
        Parent ! {invalid_removal_attempt, Tried}
    end),
    try
        InvalidRequest = with_drmp(request(16777251, 316, 225, 325, false)),
        ok = peer_send(MME, encode(InvalidRequest)),
        {ok, LocalError} = peer_recv(MME, ?WAIT_MS),
        ?assertEqual([<<5012:32>>], data(268, LocalError)),
        assert_no_forwarded_request(HSS, 100),
        assert_validation_event(modified_request, 5005),
        receive
            {invalid_removal_attempt, Tried} -> ct:fail({unexpected_attempt, Tried})
        after 100 ->
            ok
        end
    after
        ok = opendsc_diameter_cb:test_attempt(undefined)
    end.

screening_spoofed_origin(_C) ->
    [MME, SGSN, HSS] = get(routing_sockets),
    Request = opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 227, 327, false),
    Spoofed = replace(296, <<"spoof.example.net">>, Request),
    ok = peer_send(MME, encode(Spoofed)),
    {ok, Answer} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<5003:32>>], data(268, Answer)),
    ?assertEqual(ok, necto_diameter_s6a_validation:validate(Answer, answer)),
    Snapshot = persistent_term:get({opendsc, config}),
    Policies = maps:get(partner_policies, Snapshot),
    IngressPolicy = maps:get(<<"mme.example.net">>, Policies),
    persistent_term:put(
        {opendsc, config},
        Snapshot#{
            partner_policies => Policies#{
                <<"mme.example.net">> =>
                    IngressPolicy#{on_reject => {answer, 3002}}
            }
        }
    ),
    ProtocolError = replace(
        296,
        <<"spoof.example.net">>,
        opendsc_s6a_peer:request(<<"mme.example.net">>, 316, 228, 328, false)
    ),
    ok = peer_send(MME, encode(ProtocolError)),
    {ok, ProtocolAnswer} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<3002:32>>], data(268, ProtocolAnswer)),
    ?assertEqual(true, (ProtocolAnswer#diameter_packet.header)#diameter_header.is_error),
    ?assertEqual(ok, necto_diameter_s6a_validation:validate(ProtocolAnswer, answer)),
    assert_no_forwarded_request(HSS, 100),
    assert_no_forwarded_request(SGSN, 100),
    {Logs, _} = await_observations([{<<"diameter.screening.spoofed">>, 2}], 0),
    LogText = iolist_to_binary(Logs),
    ?assertNotEqual(nomatch, binary:match(LogText, <<"diameter.screening.spoofed">>)),
    ?assertNotEqual(nomatch, binary:match(LogText, <<"origin_realm">>)),
    ?assertEqual(nomatch, binary:match(LogText, <<"spoof.example.net">>)).

screening_denies_egress_peer(_C) ->
    [MME, SGSN, HSS] = get(routing_sockets),
    {_, Peers} = get(f6_config),
    Snapshot = persistent_term:get({opendsc, config}),
    persistent_term:put(
        {opendsc, config},
        Snapshot#{partner_policies => test_partner_policies(Peers, [<<"hss.example.net">>])}
    ),
    ok = peer_send(MME, encode(request(16777251, 316, 228, 328, false))),
    assert_answer(MME, 3003),
    assert_no_forwarded_request(HSS, 100),
    assert_no_forwarded_request(SGSN, 100),
    {Logs, _} = await_observations([{<<"diameter.screening.rejected">>, 1}], 0),
    ?assertNotEqual(
        nomatch,
        binary:match(iolist_to_binary(Logs), <<"diameter.screening.rejected">>)
    ).

screening_denies_egress_failover_peer(C) ->
    Route = route(
        [<<"hss.example.net">>, <<"sgsn.example.net">>],
        #{timeout_ms => 2000, failover => #{on_timeout => true, result_codes => []}}
    ),
    [MME, SGSN, HSS] = configure(C, [Route], undefined, #{}),
    {_, Peers} = get(f6_config),
    Snapshot = persistent_term:get({opendsc, config}),
    persistent_term:put(
        {opendsc, config},
        Snapshot#{partner_policies => test_partner_policies(Peers, [<<"sgsn.example.net">>])}
    ),
    ok = peer_send(MME, encode(request(424242, 6000, 230, 330, false))),
    {ok, _} = peer_recv(HSS, ?WAIT_MS),
    assert_answer(MME, 3002),
    assert_no_forwarded_request(SGSN, 100),
    assert_no_forwarded_request(HSS, 100).

screening_discards_unauthorized_command(_C) ->
    [MME, SGSN, HSS] = get(routing_sockets),
    Snapshot = persistent_term:get({opendsc, config}),
    Policies = maps:get(partner_policies, Snapshot),
    IngressPolicy = maps:get(<<"mme.example.net">>, Policies),
    persistent_term:put(
        {opendsc, config},
        Snapshot#{
            partner_policies => Policies#{
                <<"mme.example.net">> =>
                    IngressPolicy#{on_reject => discard}
            }
        }
    ),
    ok = peer_send(MME, encode(request(16777251, 317, 229, 329, false))),
    ?assertEqual({error, timeout}, peer_raw_recv(MME, 0, 100)),
    assert_no_forwarded_request(HSS, 100),
    assert_no_forwarded_request(SGSN, 100),
    {Logs, _} = await_observations([{<<"diameter.screening.rejected">>, 1}], 0),
    ?assertNotEqual(
        nomatch,
        binary:match(iolist_to_binary(Logs), <<"screening_action\":\"discard">>)
    ).

screening_denies_non_s6a_request(_C) ->
    [MME, SGSN, HSS] = get(routing_sockets),
    Snapshot = persistent_term:get({opendsc, config}),
    Policies = maps:get(partner_policies, Snapshot),
    IngressPolicy = maps:get(<<"mme.example.net">>, Policies),
    persistent_term:put(
        {opendsc, config},
        Snapshot#{
            partner_policies => Policies#{
                <<"mme.example.net">> =>
                    IngressPolicy#{applications => #{16777251 => true}}
            }
        }
    ),
    ok = peer_send(MME, encode(request(999, 999, 231, 331, false))),
    assert_answer(MME, 5003),
    assert_no_forwarded_request(HSS, 100),
    assert_no_forwarded_request(SGSN, 100).

screening_named_policy(C) ->
    {Config, Peers} = get(f6_config),
    Partner = #{
        <<"id">> => <<"named">>,
        <<"peer_ids">> => [maps:get(id, Peer) || Peer <- Peers],
        <<"inbound_origin_realms">> => [<<"example.net">>],
        <<"outbound_destination_realms">> => [<<"home.example.net">>],
        <<"applications">> => [<<"S6a">>],
        <<"commands">> => [
            #{<<"application_id">> => <<"s6A">>, <<"command_code">> => <<"aIr">>}
        ],
        <<"screening_mode">> => <<"enforce">>,
        <<"on_reject">> => #{<<"action">> => <<"answer">>, <<"result_code">> => 5003}
    },
    {ok, #{partners := Normalized}} =
        opendsc_config_schema:validate_f12_candidates([Partner], [], Peers),
    put(f6_config, {Config#{partners => Normalized}, Peers}),
    [MME, SGSN, HSS] = configure(C, maps:get(routes, Config), undefined, #{}),
    assert_relay_answer(MME, HSS, opendsc_s6a_peer:request(318, 730, 1730, false)),
    assert_rejected(MME, opendsc_s6a_peer:request(316, 731, 1731, false), 5003),
    assert_no_forwarded_request(HSS, 50),
    assert_no_forwarded_request(SGSN, 50).

screening_symmetric_topology(C) ->
    [MME, SGSN, HSS] = configure(
        C,
        [
            route([<<"hss.example.net">>, <<"mme.example.net">>], #{realm => <<"example.net">>})
        ],
        undefined,
        #{}
    ),
    lists:foreach(
        fun({Command, Hop}) ->
            Packet = replace(
                283,
                <<"EXAMPLE.NET">>,
                opendsc_s6a_peer:request(Command, Hop, Hop + 1000, false)
            ),
            assert_relay_answer(MME, HSS, Packet)
        end,
        [{316, 700}, {318, 701}]
    ),
    CLR = replace(
        283,
        <<"example.net">>,
        replace(
            293,
            <<"mme.example.net">>,
            opendsc_s6a_peer:matrix_request('CLR', <<"hss.example.net">>, 702, 1702, false)
        )
    ),
    ?assertEqual(ok, necto_diameter_s6a_validation:validate(CLR, request)),
    ok = peer_send(HSS, opendsc_s6a_peer:encode_matrix(CLR)),
    {ok, Forward} = peer_recv(MME, ?WAIT_MS),
    Answer = opendsc_s6a_peer:matrix_answer(Forward, 'CLA', 2001),
    ok = peer_send(MME, opendsc_s6a_peer:encode_matrix(Answer)),
    {ok, Returned} = peer_recv(HSS, ?WAIT_MS),
    ?assertEqual([<<2001:32>>], data(268, Returned)),
    ?assertEqual(1702, (Returned#diameter_packet.header)#diameter_header.end_to_end_id),
    assert_no_forwarded_request(SGSN, 50).

screening_symmetric_guards(C) ->
    Routes = [route([<<"hss.example.net">>], #{realm => <<"example.net">>})],
    [MME, SGSN, HSS] = configure(C, Routes, undefined, #{}),
    Request = replace(283, <<"example.net">>, opendsc_s6a_peer:request(316, 710, 1710, false)),
    lists:foreach(
        fun({Packet, Code}) ->
            assert_rejected(MME, Packet, Code),
            assert_no_forwarded_request(HSS, 50),
            assert_no_forwarded_request(SGSN, 50)
        end,
        [
            {replace(296, <<"evil.example.net">>, Request), 5003},
            {replace(283, <<"other.example.net">>, Request), 3003},
            {remove(1, Request), 5005},
            {add(282, <<"RELAY.EXAMPLE.NET">>, Request), 3005},
            {add(282, <<"HSS.EXAMPLE.NET">>, Request), 3002},
            {replace(283, <<"example.net">>, request(999, 999, 711, 1711, false)), 3002}
        ]
    ),
    Snapshot = persistent_term:get({opendsc, config}),
    _ = persistent_term:erase({opendsc, config}),
    try
        assert_rejected(MME, Request, 5003),
        assert_no_forwarded_request(HSS, 50),
        assert_no_forwarded_request(SGSN, 50)
    after
        persistent_term:put({opendsc, config}, Snapshot)
    end,
    [MNoCap, SNoCap, HNoCap] = configure(C, Routes, undefined, #{}, #{
        <<"hss.example.net">> => [424242]
    }),
    assert_rejected(MNoCap, Request, 3002),
    assert_no_forwarded_request(HNoCap, 50),
    assert_no_forwarded_request(SNoCap, 50),
    [M2, S2, H2] = configure(C, Routes, route([<<"sgsn.example.net">>], #{}), #{}),
    assert_rejected(M2, Request, 5003),
    assert_no_forwarded_request(H2, 50),
    assert_no_forwarded_request(S2, 50).

screening_symmetric_retry(C) ->
    [MME, SGSN, HSS] = configure(
        C,
        [
            route([<<"hss.example.net">>, <<"sgsn.example.net">>], #{
                realm => <<"example.net">>, failover => #{on_timeout => true, result_codes => []}
            })
        ],
        undefined,
        #{}
    ),
    {Config, Peers} = get(f6_config),
    Request = replace(283, <<"example.net">>, opendsc_s6a_peer:request(316, 720, 1720, false)),
    ok = peer_send(MME, opendsc_s6a_peer:encode(Request)),
    {ok, First} = peer_recv(HSS, ?WAIT_MS),
    {ok, Retry} = peer_recv(SGSN, ?WAIT_MS),
    assert_retry(Request, First, Retry),
    answer_request(SGSN, MME, Retry, 720, 1720),
    ok = peer_send(MME, opendsc_s6a_peer:encode(with_ids(Request, 721, 1721))),
    {ok, _} = peer_recv(HSS, ?WAIT_MS),
    Captured = persistent_term:get({opendsc, config}),
    Operational = (test_manager_operational(Config, Peers))#{
        routes => [route([<<"hss.example.net">>], #{realm => <<"other.example.net">>})]
    },
    {ok, Current} = opendsc_config:prepare_snapshot(
        2,
        Operational,
        Config#{
            application_modules => maps:get(application_modules, maps:get(routing, Captured))
        },
        Captured
    ),
    persistent_term:put({opendsc, config}, Current),
    try
        assert_answer(MME, 3002),
        assert_no_forwarded_request(SGSN, 100)
    after
        persistent_term:put({opendsc, config}, Captured)
    end,
    ok = peer_send(MME, opendsc_s6a_peer:encode(with_ids(Request, 722, 1722))),
    {ok, _} = peer_recv(HSS, ?WAIT_MS),
    stop_test_config_manager(),
    ?assertEqual({error, timeout}, peer_recv(MME, 100)),
    assert_no_forwarded_request(SGSN, 100).

screening_denies_missing_policy(_C) ->
    [MME, SGSN, HSS] = get(routing_sockets),
    Snapshot = persistent_term:get({opendsc, config}),
    Policies = maps:remove(<<"mme.example.net">>, maps:get(partner_policies, Snapshot)),
    persistent_term:put({opendsc, config}, Snapshot#{partner_policies => Policies}),
    ok = peer_send(MME, encode(request(16777251, 316, 232, 332, false))),
    assert_answer(MME, 5003),
    assert_no_forwarded_request(HSS, 100),
    assert_no_forwarded_request(SGSN, 100),
    {Logs, _} = await_observations([{<<"diameter.screening.rejected">>, 1}], 0),
    ?assertNotEqual(
        nomatch,
        binary:match(iolist_to_binary(Logs), <<"missing_policy">>)
    ).

failures(C) ->
    [MME, _, HSS] = ?config(sockets, C),
    P = request(16777251, 316, 10, 20, true),
    lists:foreach(
        fun({Packet, Code}) ->
            ok = peer_send(MME, encode(Packet)),
            {ok, A} = peer_recv(MME, ?WAIT_MS),
            ?assertEqual([<<Code:32>>], data(268, A)),
            ?assertEqual(data(263, Packet), data(263, A)),
            ?assertEqual(data(284, Packet), data(284, A)),
            ?assertEqual(false, (A#diameter_packet.header)#diameter_header.is_retransmitted)
        end,
        [
            {replace(283, <<"unknown.net">>, P), 3003},
            {add(282, <<"RELAY.EXAMPLE.NET">>, replace(283, <<"unknown.net">>, P)), 3005},
            {add(282, <<"HSS.EXAMPLE.NET">>, P), 3002},
            {add(293, <<"RELAY.EXAMPLE.NET">>, P), 3002},
            {remove(283, P), 5005},
            {add(283, <<"duplicate.net">>, P), 5009},
            {replace(283, <<"invalid realm">>, P), 5004},
            {
                P#diameter_packet{
                    header = (P#diameter_packet.header)#diameter_header{
                        is_proxiable = false
                    }
                },
                3008
            }
        ]
    ),
    MissingRat = P#diameter_packet{
        avps = [
            Avp
         || Avp <- P#diameter_packet.avps,
            not (Avp#diameter_avp.code =:= 1032 andalso
                Avp#diameter_avp.vendor_id =:= 10415)
        ]
    },
    ok = peer_send(MME, encode(MissingRat)),
    {ok, MissingRatAnswer} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<5005:32>>], data(268, MissingRatAnswer)),
    ?assertNotEqual([], data(279, MissingRatAnswer)),
    ?assertEqual(false, (MissingRatAnswer#diameter_packet.header)#diameter_header.is_error),
    ?assert(
        failed_avp_contains(MissingRatAnswer, 1032, 10415),
        opendsc_routing:values(279, MissingRatAnswer#diameter_packet.avps)
    ),
    ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
    SpoofedMissingRat = replace(296, <<"spoof.example">>, MissingRat),
    ok = peer_send(MME, encode(SpoofedMissingRat)),
    {ok, PrecedenceAnswer} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<5005:32>>], data(268, PrecedenceAnswer)),
    ?assert(failed_avp_contains(PrecedenceAnswer, 1032, 10415)),
    ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
    InvalidRat = P#diameter_packet{
        avps = [
            case Avp of
                #diameter_avp{code = 1032, vendor_id = 10415} ->
                    Avp#diameter_avp{data = <<9999:32>>};
                _ ->
                    Avp
            end
         || Avp <- P#diameter_packet.avps
        ]
    },
    ok = peer_send(MME, encode(InvalidRat)),
    {ok, InvalidRatAnswer} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<5004:32>>], data(268, InvalidRatAnswer)),
    ?assertEqual(false, (InvalidRatAnswer#diameter_packet.header)#diameter_header.is_error),
    ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
    Unsupported = P#diameter_packet{
        header = (P#diameter_packet.header)#diameter_header{
            application_id = 1234
        }
    },
    ok = peer_send(MME, encode(Unsupported)),
    {ok, UnsupportedAnswer} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<3002:32>>], data(268, UnsupportedAnswer)),
    ?assertEqual(
        false, (UnsupportedAnswer#diameter_packet.header)#diameter_header.is_retransmitted
    ),
    Returning = opendsc_s6a_peer:request(<<"hss.example.net">>, 316, 40, 50, false),
    ok = peer_send(HSS, opendsc_s6a_peer:encode(Returning)),
    {ok, SourceExcluded} = peer_recv(HSS, ?WAIT_MS),
    ?assertEqual([<<3002:32>>], data(268, SourceExcluded)),
    ?assertEqual(false, (SourceExcluded#diameter_packet.header)#diameter_header.is_retransmitted),
    ?assertEqual({error, timeout}, peer_raw_recv(HSS, 0, 100)),
    Start = erlang:monotonic_time(millisecond),
    ok = peer_send(MME, encode(P)),
    {ok, _} = peer_recv(HSS, ?WAIT_MS),
    {ok, Timeout} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<3002:32>>], data(268, Timeout)),
    ?assertEqual(data(284, P), data(284, Timeout)),
    ?assertEqual(false, (Timeout#diameter_packet.header)#diameter_header.is_retransmitted),
    ?assert(erlang:monotonic_time(millisecond) - Start >= ?ROUTE_TIMEOUT_MS),
    ?assert(erlang:monotonic_time(millisecond) - Start < ?ROUTE_TIMEOUT_MS + ?WAIT_MS),
    ok = peer_send(MME, encode(P)),
    {ok, _} = peer_recv(HSS, ?WAIT_MS),
    ok = peer_close(HSS),
    {ok, Disconnected} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<3002:32>>], data(268, Disconnected)),
    ?assertEqual(data(284, P), data(284, Disconnected)),
    ?assertEqual(false, (Disconnected#diameter_packet.header)#diameter_header.is_retransmitted),
    ok = peer_send(MME, encode(P)),
    {ok, Unavailable} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<3002:32>>], data(268, Unavailable)),
    ?assertEqual(data(284, P), data(284, Unavailable)),
    ?assertEqual(false, (Unavailable#diameter_packet.header)#diameter_header.is_retransmitted),
    assert_private_logs(9, 1, 2, C).

concurrent(C) ->
    [MME, SGSN, HSS] = ?config(sockets, C),
    P = request(16777251, 318, 77, 88, true),
    Q = replace(263, <<"sgsn-collision-session">>, P),
    ok = peer_send(MME, encode(P)),
    ok = peer_send(SGSN, encode(Q)),
    {ok, A} = peer_recv(HSS, ?WAIT_MS),
    {ok, B} = peer_recv(HSS, ?WAIT_MS),
    ?assertNotEqual(
        (A#diameter_packet.header)#diameter_header.hop_by_hop_id,
        (B#diameter_packet.header)#diameter_header.hop_by_hop_id
    ),
    lists:foreach(
        fun(Packet) ->
            ok = peer_send(
                HSS,
                encode(Packet#diameter_packet{
                    header =
                        (Packet#diameter_packet.header)#diameter_header{is_request = false},
                    avps = [avp(268, <<2001:32>>) | Packet#diameter_packet.avps]
                })
            )
        end,
        [B, A]
    ),
    lists:foreach(
        fun({S, Session}) ->
            {ok, R} = peer_recv(S, ?WAIT_MS),
            ?assertEqual(77, (R#diameter_packet.header)#diameter_header.hop_by_hop_id),
            ?assertEqual([Session], data(263, R))
        end,
        [{MME, <<"synthetic-session">>}, {SGSN, <<"sgsn-collision-session">>}]
    ),
    %% Identical retransmitted requests are independent, not suppressed.
    ok = peer_send(MME, [encode(P), encode(P)]),
    {ok, _} = peer_recv(HSS, ?WAIT_MS),
    {ok, _} = peer_recv(HSS, ?WAIT_MS).

hot_apply_routes(C) ->
    [MME, SGSN, HSS] = ?config(sockets, C),
    {ok, #{version := Current}} = opendsc_config:snapshot(),
    {ok, Original} = opendsc_config:export(Current),
    NoRoutes = (json:decode(Original))#{
        <<"routes">> => [],
        <<"management_users">> => ?config(routing_management_users, C)
    },
    {ok, #{version := NoRoutesVersion}} = opendsc_config:command(
        ?config(routing_audit_token, C), {apply, Current, NoRoutes}
    ),
    %% No route: relay failure 3003, never delivered to any configured peer.
    assert_rejected(MME, request(16777251, 316, 81, 82, false), 3003),
    assert_no_forwarded_request(HSS, 100),
    assert_no_forwarded_request(SGSN, 100),
    %% A rejected candidate leaves the active routes untouched.
    Invalid = (json:decode(Original))#{
        <<"routes">> => [#{<<"realm">> => <<"home.example.net">>, <<"peer_id">> => <<"nope">>}]
    },
    InvalidCandidate = Invalid#{
        <<"management_users">> => ?config(routing_management_users, C)
    },
    ?assertMatch(
        {error, #{reason := #{outcome := rejected}}},
        opendsc_config:command(
            ?config(routing_audit_token, C), {apply, NoRoutesVersion, InvalidCandidate}
        )
    ),
    assert_rejected(MME, request(16777251, 316, 83, 84, false), 3003),
    assert_no_forwarded_request(HSS, 100),
    %% Restoring the original document routes the next request to the HSS.
    Restored = (json:decode(Original))#{
        <<"management_users">> => ?config(routing_management_users, C)
    },
    {ok, #{version := RestoredVersion}} = opendsc_config:command(
        ?config(routing_audit_token, C), {apply, NoRoutesVersion, Restored}
    ),
    ?assertEqual(NoRoutesVersion + 1, RestoredVersion),
    P = request(16777251, 316, 85, 86, false),
    ok = peer_send(MME, encode(P)),
    {ok, Forward} = peer_recv(HSS, ?WAIT_MS),
    answer_request(HSS, MME, Forward, 85, 86),
    assert_no_forwarded_request(SGSN, 100).

restart_routes(C) ->
    [MME, SGSN, HSS] = ?config(sockets, C),
    PeerIds = [<<"mme.example.net">>, <<"sgsn.example.net">>, <<"hss.example.net">>],
    ok = await_peer_ups(PeerIds),
    {ok, #{version := Current}} = opendsc_config:snapshot(),
    {ok, Original} = opendsc_config:export(Current),
    Updated = (json:decode(Original))#{
        <<"routes">> =>
            [
                #{
                    <<"realm">> => <<"home.example.net">>,
                    <<"peer_id">> => <<"sgsn.example.net">>
                }
            ],
        <<"management_users">> => ?config(routing_management_users, C)
    },
    P = request(16777251, 316, 71, 72, false),
    ok = peer_send(MME, encode(P)),
    {ok, BeforeApply} = peer_recv(HSS, ?WAIT_MS),
    ?assertEqual([<<"mme.example.net">>], data(282, BeforeApply)),
    ?assertEqual({error, timeout}, peer_raw_recv(SGSN, 0, 100)),
    answer_request(HSS, MME, BeforeApply, 71, 72),
    {ok, #{outcome := applied, version := UpdatedVersion}} =
        opendsc_config:command(
            ?config(routing_audit_token, C), {apply, Current, Updated}
        ),
    %% The first request after acknowledgement already uses the new route.
    P1 = request(16777251, 316, 75, 76, false),
    ok = peer_send(MME, encode(P1)),
    {ok, AfterApply} = peer_recv(SGSN, ?WAIT_MS),
    assert_no_forwarded_request(HSS, 100),
    answer_request(SGSN, MME, AfterApply, 75, 76),
    lists:foreach(fun peer_close/1, [MME, SGSN, HSS]),
    ok = opendsc:stop(),
    ok = opendsc:start(),
    ok = await_config_ready(),
    ok = logger:set_primary_config(level, all),
    Apps = [16777251, 424242, 999],
    NewSockets = [
        connect(?config(routing_port, C), Host, Apps)
     || Host <- [<<"mme.example.net">>, <<"sgsn.example.net">>, <<"hss.example.net">>]
    ],
    put(routing_sockets, NewSockets),
    [NewMME, NewSGSN, NewHSS] = NewSockets,
    ok = await_peer_ups(PeerIds),
    ok = await_routing_ready(PeerIds),
    ?assertMatch({ok, #{version := UpdatedVersion}}, opendsc_config:snapshot()),
    P2 = request(16777251, 316, 73, 74, false),
    ok = peer_send(NewMME, encode(P2)),
    {ok, AfterRestart} = peer_recv(NewSGSN, ?WAIT_MS),
    ?assertEqual([<<"mme.example.net">>], data(282, AfterRestart)),
    assert_no_forwarded_request(NewHSS, 100),
    answer_request(NewSGSN, NewMME, AfterRestart, 73, 74),
    assert_routing_observations(
        3,
        [{s6a, ulr}, {s6a, ulr}, {s6a, ulr}],
        [<<"hss.example.net">>, <<"sgsn.example.net">>, <<"sgsn.example.net">>],
        C
    ).

watchdog_suspect(C) ->
    [MME, SGSN, HSS] = ?config(sockets, C),
    ?assert(
        wait_until_suspect(
            HSS,
            MME,
            SGSN,
            erlang:monotonic_time(millisecond) + 4 * 6000 + ?WAIT_MS
        )
    ),
    P = request(16777251, 316, 61, 62, false),
    ok = peer_send(MME, encode(P)),
    {ok, Rejected} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual([<<3002:32>>], data(268, Rejected)),
    assert_no_forwarded_request(HSS, 100),
    assert_private_logs(1, 0, 0, C).

realm_unreachable(C) ->
    [MME, SGSN, HSS] = ?config(sockets, C),
    assert_alarm_state({peer_down, {peer, <<"hss.example.net">>}}, false),
    assert_alarm_state({realm_unreachable, {realm, <<"home.example.net">>}}, false),
    ok = peer_close(HSS),
    assert_alarm_state({peer_down, {peer, <<"hss.example.net">>}}, true),
    assert_alarm_state({realm_unreachable, {realm, <<"home.example.net">>}}, true),
    [Event] = await_realm_events(1, []),
    ?assertEqual(<<"hss.example.net">>, opendsc_log_test_helpers:field(Event, <<"peer_id">>)),
    ?assertEqual(
        <<"home.example.net">>,
        opendsc_log_test_helpers:field(Event, <<"destination_realm">>)
    ),
    ?assertEqual(
        [<<"home.example.net">>],
        opendsc_log_test_helpers:field(Event, <<"realms_without_route">>)
    ),
    ?assertEqual([], await_realm_events(0, [])),
    Reconnected = connect(
        ?config(routing_port, C), <<"hss.example.net">>, [16777251, 424242, 999]
    ),
    put(routing_sockets, [MME, SGSN, Reconnected]),
    await_peer_up(<<"hss.example.net">>),
    assert_alarm_state({peer_down, {peer, <<"hss.example.net">>}}, false),
    assert_alarm_state({realm_unreachable, {realm, <<"home.example.net">>}}, false),
    ok = peer_close(Reconnected),
    [RecoveredOutage] = await_realm_events(1, []),
    ?assertEqual(<<"diameter.realm.unreachable">>, maps:get(<<"event">>, RecoveredOutage)).

avp_selection(C) ->
    Match = #{
        path => [<<"Synthetic-Group">>, <<"Synthetic-Text">>],
        operator => equals,
        value => <<"private-predicate-marker">>
    },
    HSS = route([<<"hss.example.net">>], #{}),
    SGSN = route([<<"sgsn.example.net">>], #{}),
    Exact = SGSN#{application_id => 424242, match => Match},
    Routes = [
        HSS#{application_id => 424242, match => Match#{value => <<"private-nonmatch-literal">>}},
        Exact,
        HSS
    ],
    Dictionary = #{
        avps => [
            #{
                name => <<"Synthetic-Group">>,
                code => 6000,
                type => grouped,
                children => [
                    #{name => <<"Synthetic-Text">>, code => 6001, type => utf8_string}
                ]
            }
        ]
    },
    [MME, SGSNSocket, HSSSocket] = configure(C, Routes, SGSN, #{424242 => Dictionary}),
    P = add(
        6000,
        encode_avps([avp(6001, <<"private-predicate-marker">>)]),
        request(424242, 6000, 81, 82, false)
    ),
    send_and_answer(MME, SGSNSocket, P),
    send_and_answer(
        MME,
        HSSSocket,
        replace(
            6000,
            encode_avps([avp(6001, <<"private-avp-payload">>)]),
            with_ids(P, 83, 84)
        )
    ),
    send_and_answer(
        MME, SGSNSocket, replace(283, <<"other.example.net">>, with_ids(P, 85, 86))
    ),
    send_and_answer(MME, HSSSocket, add(293, <<"HSS.EXAMPLE.NET">>, with_ids(P, 87, 88))),
    assert_rejected(MME, add(293, <<"RELAY.EXAMPLE.NET">>, with_ids(P, 89, 90)), 3002),
    assert_rejected(
        MME,
        add(
            282,
            <<"RELAY.EXAMPLE.NET">>,
            add(293, <<"RELAY.EXAMPLE.NET">>, with_ids(P, 91, 92))
        ),
        3005
    ),
    {Logs, _} = await_observations([{<<"diameter.routing.selected">>, 4}], 0),
    assert_no_private_values(Logs),
    Selected = [
        json:decode(L)
     || L <- Logs,
        maps:get(<<"event">>, json:decode(L)) =:= <<"diameter.routing.selected">>
    ],
    ?assertEqual(
        [<<"exact">>, <<"wildcard">>, <<"default">>, <<"direct">>],
        [opendsc_log_test_helpers:field(E, <<"route_tier">>) || E <- Selected]
    ),
    ?assert(lists:all(fun(E) -> maps:get(<<"level">>, E) =:= <<"debug">> end, Selected)),
    ?assert(
        lists:all(
            fun(E) ->
                is_integer(opendsc_log_test_helpers:field(E, <<"priority">>))
            end,
            Selected
        )
    ),
    %% An exact match with an ineligible pool must not reach the wildcard/default.
    [MME2, SGSN2, HSS2] = configure(
        C,
        [(route([<<"mme.example.net">>], #{}))#{application_id => 999}, HSS],
        SGSN,
        #{}
    ),
    assert_rejected(MME2, P, 3002),
    assert_no_forwarded_request(SGSN2, 100),
    assert_no_forwarded_request(HSS2, 100),
    %% An unavailable direct peer continues normal precedence; without a
    %% matching realm/default it is a routing miss, not pool exhaustion.
    [MME3, SGSN3, HSS3] = configure(C, [], undefined, #{}),
    ok = peer_close(HSS3),
    await_peer_down(<<"hss.example.net">>),
    assert_rejected(MME3, add(293, <<"hss.example.net">>, P), 3003),
    assert_no_forwarded_request(SGSN3, 100),
    [MME4, SGSN4, HSS4] = configure(C, [SGSN], undefined, #{}),
    ok = peer_close(HSS4),
    await_peer_down(<<"hss.example.net">>),
    send_and_answer(MME4, SGSN4, add(293, <<"hss.example.net">>, P)).

timeout_failover(C) ->
    AttemptTimeout = 2000,
    R = route(
        [<<"hss.example.net">>, <<"sgsn.example.net">>],
        #{timeout_ms => AttemptTimeout, failover => #{on_timeout => false, result_codes => []}}
    ),
    [MME, SGSN, HSS] = configure(C, [R], undefined, #{}),
    P = request(424242, 6000, 91, 92, false),
    ok = peer_send(MME, encode(P)),
    {ok, _} = peer_recv(HSS, ?WAIT_MS),
    assert_answer(MME, 3002),
    assert_no_forwarded_request(SGSN, 100),
    [M2, S2, H2] = configure(
        C,
        [R#{failover => #{on_timeout => true, result_codes => [3004]}}],
        undefined,
        #{}
    ),
    ok = peer_send(M2, encode(P)),
    {ok, First} = peer_recv(H2, ?WAIT_MS),
    {ok, Retry} = peer_recv(S2, ?WAIT_MS),
    assert_retry(P, First, Retry),
    answer_request(S2, M2, Retry, 91, 92),
    [M3, S3, H3] = configure(
        C,
        [
            R#{
                timeout_ms => AttemptTimeout,
                failover => #{on_timeout => true, result_codes => [3004]}
            }
        ],
        undefined,
        #{}
    ),
    %% Two full timeouts, no total-request timer, and no peer tried twice.
    Started = erlang:monotonic_time(millisecond),
    ok = peer_send(M3, encode(P)),
    {ok, _} = peer_recv(H3, ?WAIT_MS),
    {ok, _} = peer_recv(S3, ?WAIT_MS),
    assert_answer(M3, 3002),
    ?assert(erlang:monotonic_time(millisecond) - Started >= 2 * AttemptTimeout),
    assert_no_forwarded_request(H3, 100),
    assert_no_forwarded_request(S3, 100),
    %% Initial timeout controls mixed exhaustion even if a later error triggers.
    ok = peer_send(M3, encode(P)),
    {ok, _} = peer_recv(H3, ?WAIT_MS),
    {ok, Last} = peer_recv(S3, ?WAIT_MS),
    send_result(S3, Last, 3004, true),
    assert_answer(M3, 3002),
    %% Direct-host timeouts never use the matching route's retry policy.
    Direct = add(293, <<"hss.example.net">>, P),
    DirectStarted = erlang:monotonic_time(millisecond),
    ok = peer_send(M3, encode(Direct)),
    {ok, _} = peer_recv(H3, ?WAIT_MS),
    assert_answer(M3, 3002),
    DirectElapsed = erlang:monotonic_time(millisecond) - DirectStarted,
    ?assert(DirectElapsed >= AttemptTimeout),
    ?assert(DirectElapsed < AttemptTimeout + ?WAIT_MS),
    assert_no_forwarded_request(S3, 100),
    assert_failover_logs().

result_code_failover(C) ->
    R = route(
        [<<"hss.example.net">>, <<"sgsn.example.net">>],
        #{
            timeout_ms => ?ROUTE_TIMEOUT_MS,
            failover => #{on_timeout => true, result_codes => [3004, 5001]}
        }
    ),
    [MME, SGSN, HSS] = configure(C, [R], undefined, #{}),
    P = request(424242, 6000, 101, 102, false),
    lists:foreach(
        fun({Code, E}) ->
            ok = peer_send(MME, encode(P)),
            {ok, Forward} = peer_recv(HSS, ?WAIT_MS),
            Answer = send_result(HSS, Forward, Code, E),
            {ok, Returned} = peer_recv(MME, ?WAIT_MS),
            ?assertEqual(
                signature(Answer#diameter_packet.avps),
                signature(Returned#diameter_packet.avps)
            ),
            assert_no_forwarded_request(SGSN, 50)
        end,
        [{3004, false}, {3005, true}]
    ),
    %% Experimental-Result and vendor-specific lookalikes are never triggers.
    ok = peer_send(MME, encode(P)),
    {ok, ExpForward} = peer_recv(HSS, ?WAIT_MS),
    Experimental = ExpForward#diameter_packet{
        header = (ExpForward#diameter_packet.header)#diameter_header{
            is_request = false, is_error = true
        },
        avps = [
            avp(
                297,
                encode_avps([
                    avp(266, <<10415:32>>),
                    avp(298, <<3004:32>>)
                ])
            ),
            #diameter_avp{code = 268, vendor_id = 10415, data = <<3004:32>>}
            | ExpForward#diameter_packet.avps
        ]
    },
    ok = peer_send(HSS, encode(Experimental)),
    {ok, ExpReturned} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual(
        signature(Experimental#diameter_packet.avps),
        signature(ExpReturned#diameter_packet.avps)
    ),
    assert_no_forwarded_request(SGSN, 50),
    ok = peer_send(MME, encode(P)),
    {ok, First} = peer_recv(HSS, ?WAIT_MS),
    send_result(HSS, First, 3004, true),
    {ok, Retry} = peer_recv(SGSN, ?WAIT_MS),
    assert_retry(P, First, Retry),
    answer_request(SGSN, MME, Retry, 101, 102),
    ok = peer_send(MME, encode(P)),
    {ok, NontriggerFirst} = peer_recv(HSS, ?WAIT_MS),
    send_result(HSS, NontriggerFirst, 3004, true),
    {ok, NontriggerRetry} = peer_recv(SGSN, ?WAIT_MS),
    NontriggerAnswer = send_result(SGSN, NontriggerRetry, 3005, true),
    {ok, NontriggerReturned} = peer_recv(MME, ?WAIT_MS),
    ?assertEqual(
        signature(NontriggerAnswer#diameter_packet.avps),
        signature(NontriggerReturned#diameter_packet.avps)
    ),
    %% Exhaustion preserves the first triggering answer, not the last one.
    lists:foreach(
        fun(LastAction) ->
            ok = peer_send(MME, encode(P)),
            {ok, F} = peer_recv(HSS, ?WAIT_MS),
            OriginalAnswer = send_result(HSS, F, 3004, true),
            {ok, Last} = peer_recv(SGSN, ?WAIT_MS),
            case LastAction of
                result_code -> send_result(SGSN, Last, 5001, true);
                timeout -> ok
            end,
            {ok, Preserved} = peer_recv(MME, ?WAIT_MS),
            ?assertEqual(
                signature(OriginalAnswer#diameter_packet.avps),
                signature(Preserved#diameter_packet.avps)
            ),
            assert_no_forwarded_request(HSS, 50)
        end,
        [result_code, timeout]
    ),
    %% A direct Result-Code answer is returned even if the realm enables it.
    ok = peer_send(MME, encode(add(293, <<"hss.example.net">>, P))),
    {ok, Direct} = peer_recv(HSS, ?WAIT_MS),
    send_result(HSS, Direct, 3004, true),
    assert_answer(MME, 3004),
    assert_no_forwarded_request(SGSN, 50),
    assert_failover_logs().

connection_failover(C) ->
    R = route([<<"hss.example.net">>, <<"sgsn.example.net">>], #{}),
    [MME, SGSN, HSS] = configure(C, [R], undefined, #{}),
    P = request(424242, 6000, 111, 112, false),
    ok = peer_send(MME, encode(P)),
    {ok, First} = peer_recv(HSS, ?WAIT_MS),
    ok = peer_close(HSS),
    {ok, Retry} = peer_recv(SGSN, ?WAIT_MS),
    assert_retry(P, First, Retry),
    answer_request(SGSN, MME, Retry, 111, 112),
    [M2, S2, H2] = configure(C, [R], undefined, #{}),
    Direct = add(293, <<"hss.example.net">>, P),
    ok = peer_send(M2, encode(Direct)),
    {ok, DirectFirst} = peer_recv(H2, ?WAIT_MS),
    ok = peer_close(H2),
    {ok, Fallback} = peer_recv(S2, ?WAIT_MS),
    assert_retry(Direct, DirectFirst, Fallback),
    answer_request(S2, M2, Fallback, 111, 112),
    %% Exhaustion after a pending connection failure returns 3002.
    ok = peer_send(M2, encode(P)),
    {ok, _} = peer_recv(S2, ?WAIT_MS),
    ok = peer_close(S2),
    assert_answer(M2, 3002),
    %% After a direct connection failure the matched route's policy applies;
    %% initial connection-trigger exhaustion still yields 3002.
    PolicyRoute = R#{failover => #{on_timeout => true, result_codes => [3004]}},
    [M3, S3, H3] = configure(C, [PolicyRoute], undefined, #{}),
    ok = peer_send(M3, encode(Direct)),
    {ok, _} = peer_recv(H3, ?WAIT_MS),
    ok = peer_close(H3),
    {ok, PolicyRetry} = peer_recv(S3, ?WAIT_MS),
    send_result(S3, PolicyRetry, 3004, true),
    assert_answer(M3, 3002),
    [M4, S4, H4] = configure(
        C,
        [],
        route([<<"sgsn.example.net">>], #{}),
        #{}
    ),
    ok = peer_send(M4, encode(Direct)),
    {ok, DefaultFirst} = peer_recv(H4, ?WAIT_MS),
    ok = peer_close(H4),
    {ok, DefaultRetry} = peer_recv(S4, ?WAIT_MS),
    assert_retry(Direct, DefaultFirst, DefaultRetry),
    answer_request(S4, M4, DefaultRetry, 111, 112),
    assert_failover_logs().

route(Ids, Overrides) ->
    maps:merge(
        #{
            realm => <<"home.example.net">>,
            peers => [
                #{peer_id => Id, priority => 100 - N, weight => 1}
             || {Id, N} <- lists:zip(Ids, lists:seq(1, length(Ids)))
            ],
            timeout_ms => ?ROUTE_TIMEOUT_MS,
            failover => #{on_timeout => false, result_codes => []}
        },
        Overrides
    ).

configure(C, Routes, Default, Dictionaries) ->
    configure(C, Routes, Default, Dictionaries, #{}).

configure(C, Routes, Default, Dictionaries, PeerApplications) ->
    Sockets =
        case get(routing_sockets) of
            undefined -> ?config(sockets, C);
            Existing -> Existing
        end,
    lists:foreach(fun peer_close/1, Sockets),
    {Config, Peers} = get(f6_config),
    stop_test_config_guard(),
    stop_test_config_manager(),
    ok = gen_server:stop(opendsc_service),
    ok = gen_server:stop(opendsc_registry),
    {ok, _} = opendsc_registry:start_link({Config, Peers}),
    Updated = Config#{
        routes => Routes,
        default_route => Default,
        application_dictionaries => Dictionaries
    },
    {ok, _} = start_service(Updated, Peers),
    start_test_config_guard(),
    New = [
        connect(?config(routing_port, C), H, maps:get(H, PeerApplications, [16777251, 424242, 999]))
     || H <- [<<"mme.example.net">>, <<"sgsn.example.net">>, <<"hss.example.net">>]
    ],
    put(routing_sockets, New),
    await_peer_ups([<<"mme.example.net">>, <<"sgsn.example.net">>, <<"hss.example.net">>]),
    await_routing_ready([<<"mme.example.net">>, <<"sgsn.example.net">>, <<"hss.example.net">>]),
    New.

init_runtime_test(TestCase, C) ->
    Transport = proplists:get_value(test_transport, C, tcp),
    put(test_transport, Transport),
    {ok, _} = application:ensure_all_started(diameter),
    {ok, _} = application:ensure_all_started(telemetry),
    ok = necto_trace:test_start_provider(),
    PreviousSystemdFormatter = application:get_env(systemd, auto_formatter),
    ok = application:set_env(systemd, auto_formatter, false),
    {ok, SystemdApps} = application:ensure_all_started(systemd),
    put(routing_systemd_apps, SystemdApps),
    put(routing_systemd_formatter, PreviousSystemdFormatter),
    put(f6_logger_level, maps:get(level, logger:get_primary_config())),
    ok = logger:set_primary_config(level, all),
    ok = logger:add_handler(
        opendsc_routing_capture,
        opendsc_capture_handler,
        #{level => all, config => #{owner => self()}}
    ),
    Hosts = [<<"mme.example.net">>, <<"sgsn.example.net">>, <<"hss.example.net">>],
    Ports = free_ports(Hosts),
    Port = maps:get(<<"mme.example.net">>, Ports),
    Config0 = #{
        origin_host => <<"relay.example.net">>,
        origin_realm => <<"example.net">>,
        listen_address => {127, 0, 0, 1},
        listen_port => Port,
        listener_catalogue =>
            #{
                H => #{
                    transport => Transport,
                    addresses => [{127, 0, 0, 1}],
                    port => maps:get(H, Ports)
                }
             || H <- Hosts
            },
        vendor_id => 10415,
        tc_ms => 1000,
        capx_timeout_ms => ?WAIT_MS,
        dpa_timeout_ms => ?DPA_TIMEOUT_MS,
        drain_timeout_ms => ?DRAIN_TIMEOUT_MS,
        tw_ms =>
            case TestCase of
                watchdog_suspect -> 6000;
                _ -> 60000
            end,
        routes => [
            route(
                [<<"hss.example.net">>],
                case TestCase of
                    drain_preserves_answer_before_deadline ->
                        #{timeout_ms => ?ROUTE_TIMEOUT_MS};
                    drain_deadline_answers_pending_with_3002 ->
                        #{timeout_ms => ?ROUTE_TIMEOUT_MS};
                    _ ->
                        #{}
                end
            )
        ]
    },
    Config =
        case TestCase of
            screening_symmetric_topology -> Config0#{partners => []};
            screening_symmetric_guards -> Config0#{partners => []};
            screening_symmetric_retry -> Config0#{partners => []};
            _ -> Config0
        end,
    Peers = [
        begin
            Peer = #{
                id => H,
                origin_host => H,
                origin_realm => <<"example.net">>,
                direction => inbound,
                transport => Transport,
                address => {127, 0, 0, 1},
                local_address => {127, 0, 0, 1},
                local_port => maps:get(H, Ports),
                addresses => [{127, 0, 0, 1}],
                local_addresses => [{127, 0, 0, 1}]
            },
            case validation_mode_for_test(TestCase, H) of
                undefined -> Peer;
                Mode -> Peer#{validation_mode => Mode}
            end
        end
     || H <- [<<"mme.example.net">>, <<"sgsn.example.net">>, <<"hss.example.net">>]
    ],
    {ok, Lifecycle} = necto_lifecycle:start_link(),
    {ok, _} = opendsc_registry:start_link({Config, Peers}),
    {ok, _} = start_service(Config, Peers),
    start_test_config_guard(),
    ok = telemetry:attach(
        {?MODULE, self()},
        [opendsc, routing, forwarded],
        fun(Event, Measurements, Metadata, Owner) ->
            Owner ! {routing_telemetry, Event, Measurements, Metadata}
        end,
        self()
    ),
    put(f6_config, {Config, Peers}),
    PeerApps =
        case TestCase of
            vendor_specific_ingress -> vendor_specific;
            relay_ingress -> relay;
            _ -> [16777251, 424242, 999]
        end,
    Sockets = [connect(Ports, H, PeerApps) || H <- Hosts],
    put(routing_sockets, Sockets),
    ok = necto_lifecycle:mark_ready(),
    put(routing_lifecycle, Lifecycle),
    ok = await_routing_ready(Hosts),
    [{routing_port, Ports}, {sockets, Sockets} | C].

%% Startup confirmation is asynchronous; dispatch stays denied until it completes.
await_config_ready() ->
    await_condition(
        fun() ->
            case opendsc_config:snapshot() of
                {ok, #{version := Version}} -> element(1, opendsc_config:export(Version)) =:= ok;
                {error, not_ready} -> false
            end
        end,
        config_not_ready
    ).

await_routing_ready(PeerIds) ->
    await_condition(
        fun() ->
            necto_config_guard:dispatch_allowed() andalso
                lists:all(fun(Id) -> opendsc_registry:routing_owners(Id) =/= [] end, PeerIds)
        end,
        {routing_not_ready, PeerIds}
    ).

await_condition(Predicate, Failure) ->
    await_condition(Predicate, Failure, erlang:monotonic_time(millisecond) + ?WAIT_MS).

await_condition(Predicate, Failure, Deadline) ->
    case Predicate() of
        true ->
            ok;
        false ->
            case Deadline - erlang:monotonic_time(millisecond) of
                Remaining when Remaining > 0 ->
                    timer:sleep(min(20, Remaining)),
                    await_condition(Predicate, Failure, Deadline);
                _ ->
                    ct:fail(Failure)
            end
    end.

free_ports([]) ->
    #{};
free_ports([Name | Rest]) ->
    {ok, Socket} =
        case get(test_transport) of
            sctp ->
                gen_sctp:open([{ip, {127, 0, 0, 1}}, {port, 0}, {active, false}]);
            _ ->
                gen_tcp:listen(0, [{ip, {127, 0, 0, 1}}, {active, false}])
        end,
    try
        {ok, Port} = inet:port(Socket),
        (free_ports(Rest))#{Name => Port}
    after
        case get(test_transport) of
            sctp -> gen_sctp:close(Socket);
            _ -> gen_tcp:close(Socket)
        end
    end.

%% Mirrors the manager: the service owns peer revisions and the published
%% snapshot is the callback's only routing authority.
start_service(Config, Peers) ->
    ServiceConfig = Config#{
        application_modules => maps:get(application_modules, Config, #{
            16777251 => #{alias => s6a, dictionary => opendsc_s6a_r19},
            424242 => #{alias => test_backend, dictionary => opendsc_backend_test}
        })
    },
    Bootstrap = #{
        application_modules => maps:get(application_modules, ServiceConfig),
        application_dictionaries => maps:get(application_dictionaries, ServiceConfig, #{
            0 => opendsc_routing:base_dictionary()
        })
    },
    Operational = test_manager_operational(ServiceConfig, Peers),
    case opendsc_config_store:document(1, Operational) of
        {ok, _Document} -> ok;
        {error, Reason} -> ct:fail({invalid_test_document, Reason, Operational})
    end,
    {ok, Snapshot} = opendsc_config:prepare_snapshot(1, Operational, Bootstrap, undefined),
    Revisions = maps:get(peer_revisions, Snapshot),
    Result = opendsc_service:start_link(ServiceConfig, Peers, Revisions),
    persistent_term:put(
        {opendsc, config},
        #{
            routing => maps:get(routing, Snapshot),
            peer_revisions => Revisions,
            roles => maps:get(roles, Snapshot),
            partner_policies => maps:get(partner_policies, Snapshot)
        }
    ),
    start_test_config_manager(Bootstrap, Snapshot),
    Result.

test_manager_operational(Config, Peers) ->
    Operational0 = #{
        schema_version => 1,
        backends => [],
        peers => [
            Peer#{local_identity => maps:get(origin_host, Peer)}
         || Peer <- Peers
        ],
        routes => maps:get(routes, Config, []),
        partners => maps:get(partners, Config, test_partner_documents(Peers, [])),
        roles => [],
        sctp_parameter_sets => #{}
    },
    case maps:get(default_route, Config, undefined) of
        undefined -> Operational0;
        DefaultRoute -> Operational0#{default_route => maps:remove(realm, DefaultRoute)}
    end.

start_test_config_manager(Bootstrap, Snapshot) ->
    {ok, _Pid} = opendsc_config:start_link(#{
        bootstrap => Bootstrap,
        store => #{},
        boot_snapshot => Snapshot,
        source => seed,
        known_versions => #{}
    }),
    ok = opendsc_config:commit_boot().

stop_test_config_manager() ->
    case whereis(opendsc_config) of
        undefined -> ok;
        _Pid -> gen_server:stop(opendsc_config)
    end.

start_test_config_guard() ->
    {ok, GuardPid} = necto_config_guard:start_link(?WAIT_MS),
    put(routing_config_guard, GuardPid),
    ok = necto_config_guard:bind_authority(self()),
    ok = necto_config_guard:activate(1, true).

stop_test_config_guard() ->
    case erase(routing_config_guard) of
        undefined ->
            ok;
        _Pid ->
            ok = necto_config_guard:quiesce(),
            ok = necto_config_guard:prepare_stop(),
            gen_server:stop(necto_config_guard)
    end.

test_partner_policies(Peers, DeniedOutboundPeerIds) ->
    {ok, Policies} = opendsc_screening:compile_partners([
        Partner
     || Partner <- test_partner_documents(Peers, DeniedOutboundPeerIds)
    ]),
    Policies.

test_partner_documents(Peers, DeniedOutboundPeerIds) ->
    [
        #{
            id => maps:get(id, Peer),
            peer_ids => [maps:get(id, Peer)],
            inbound_origin_realms => [<<"example.net">>],
            outbound_destination_realms =>
                case lists:member(maps:get(id, Peer), DeniedOutboundPeerIds) of
                    true -> [];
                    false -> [<<"home.example.net">>, <<"other.example.net">>]
                end,
            applications => [16777251, 424242, 999],
            commands => [316, 318, 6000, 999],
            on_reject => #{action => answer, result_code => 5003},
            remove_avps => []
        }
     || Peer <- Peers
    ].

send_and_answer(Source, Target, P) ->
    ok = peer_send(Source, encode(P)),
    {ok, Forward} = peer_recv(Target, ?WAIT_MS),
    assert_original_avps(P, Forward),
    H = P#diameter_packet.header,
    ?assertEqual(
        H#diameter_header.is_retransmitted,
        (Forward#diameter_packet.header)#diameter_header.is_retransmitted
    ),
    answer_request(
        Target,
        Source,
        Forward,
        H#diameter_header.hop_by_hop_id,
        H#diameter_header.end_to_end_id
    ).

assert_rejected(Source, P, Code) ->
    ok = peer_send(Source, encode(P)),
    assert_answer(Source, Code).

assert_answer(Source, Code) ->
    {ok, Answer} = peer_recv(Source, ?WAIT_MS),
    ?assertEqual([<<Code:32>>], data(268, Answer)).

await_drain_phase() ->
    await_condition(
        fun() -> is_map(necto_lifecycle:drain_status()) end,
        drain_did_not_start
    ).

reply_to_dpr(Socket, Host) ->
    {ok, #diameter_packet{header = Header, msg = DPR}} = peer_recv(Socket, ?WAIT_MS),
    ?assertEqual(2, diameter_gen_base_rfc6733:'#get-'('Disconnect-Cause', DPR)),
    ok = peer_send(
        Socket,
        opendsc_test_peer:answer(Header, 'DPA', [
            {'Result-Code', 2001},
            {'Origin-Host', Host},
            {'Origin-Realm', <<"example.net">>}
        ])
    ).

assert_dpr(Socket) ->
    {ok, #diameter_packet{msg = DPR}} = peer_recv(Socket, ?WAIT_MS),
    ?assertEqual(2, diameter_gen_base_rfc6733:'#get-'('Disconnect-Cause', DPR)).

assert_new_connection_refused(Ports) ->
    Port = maps:get(<<"mme.example.net">>, Ports),
    {ok, Socket} = gen_tcp:connect({127, 0, 0, 1}, Port, [binary, {active, false}], ?WAIT_MS),
    try
        ok = peer_send(
            Socket,
            opendsc_test_peer:cer(<<"mme.example.net">>, <<"example.net">>, {127, 0, 0, 1})
        ),
        case peer_recv(Socket, ?WAIT_MS) of
            {ok, #diameter_packet{msg = CEA}} ->
                ?assertNotEqual(2001, diameter_gen_base_rfc6733:'#get-'('Result-Code', CEA));
            {error, closed} ->
                ok
        end
    after
        peer_close(Socket)
    end.

send_result(Socket, Forward, Code, E) ->
    Answer = Forward#diameter_packet{
        header = (Forward#diameter_packet.header)#diameter_header{
            is_request = false, is_error = E, is_retransmitted = false
        },
        avps = [avp(268, <<Code:32>>) | Forward#diameter_packet.avps]
    },
    ok = peer_send(Socket, encode(Answer)),
    Answer.

assert_retry(Original, First, Retry) ->
    ?assertEqual(false, (First#diameter_packet.header)#diameter_header.is_retransmitted),
    ?assertEqual(true, (Retry#diameter_packet.header)#diameter_header.is_retransmitted),
    ?assertEqual(
        (Original#diameter_packet.header)#diameter_header.end_to_end_id,
        (Retry#diameter_packet.header)#diameter_header.end_to_end_id
    ),
    assert_original_avps(Original, Retry),
    ?assertEqual(signature(First#diameter_packet.avps), signature(Retry#diameter_packet.avps)).

assert_no_private_values(Logs) ->
    Markers =
        privacy_markers() ++
            [
                <<"private-predicate-marker">>,
                <<"private-invalid-literal">>,
                <<"private-nonmatch-literal">>,
                <<"private-avp-payload">>
            ],
    ?assertEqual([], [M || L <- Logs, M <- Markers, binary:match(L, M) =/= nomatch]).

assert_failover_logs() ->
    {Logs, _} = await_observations([{<<"diameter.routing.failover">>, 1}], 0),
    assert_no_private_values(Logs),
    Failovers = [
        json:decode(L)
     || L <- Logs,
        maps:get(<<"event">>, json:decode(L)) =:= <<"diameter.routing.failover">>
    ],
    ?assertNotEqual([], Failovers),
    lists:foreach(
        fun(E) ->
            ?assertEqual(<<"info">>, maps:get(<<"level">>, E)),
            ?assertNotEqual(null, opendsc_log_test_helpers:field(E, <<"route_peer_id">>)),
            ?assertNotEqual(null, opendsc_log_test_helpers:field(E, <<"reason">>))
        end,
        Failovers
    ).

await_peer_down(Id) ->
    await_peer_events(<<"diameter.peer.down">>, [Id]).

await_peer_up(PeerId) ->
    await_peer_events(<<"diameter.peer.up">>, [PeerId]).

await_peer_ups(PeerIds) ->
    await_peer_events(<<"diameter.peer.up">>, PeerIds).

await_peer_events(Event, PeerIds) ->
    await_peer_events(Event, PeerIds, [], erlang:monotonic_time(millisecond) + ?WAIT_MS).

await_peer_events(_Event, [], Saved, _Deadline) ->
    lists:foreach(fun(Bin) -> self() ! {json_log, Bin} end, lists:reverse(Saved)),
    ok;
await_peer_events(Expected, PeerIds, Saved, Deadline) ->
    Remaining = max(0, Deadline - erlang:monotonic_time(millisecond)),
    receive
        {json_log, Bin} ->
            Event = json:decode(Bin),
            case
                {
                    maps:get(<<"event">>, Event, null),
                    opendsc_log_test_helpers:field(Event, <<"peer_id">>, null)
                }
            of
                {Expected, PeerId} ->
                    await_peer_events(Expected, lists:delete(PeerId, PeerIds), Saved, Deadline);
                _ ->
                    await_peer_events(Expected, PeerIds, [Bin | Saved], Deadline)
            end
    after Remaining ->
        ct:fail({missing_peer_events, Expected, PeerIds, Saved})
    end.

await_realm_events(0, Acc) ->
    await_realm_events(0, Acc, erlang:monotonic_time(millisecond) + 100);
await_realm_events(Count, Acc) ->
    await_realm_events(Count, Acc, erlang:monotonic_time(millisecond) + ?WAIT_MS).

await_realm_events(Count, Acc, Deadline) ->
    Remaining = max(0, Deadline - erlang:monotonic_time(millisecond)),
    receive
        {json_log, Bin} ->
            Event = json:decode(Bin),
            case {maps:get(<<"event">>, Event, null), Count} of
                {<<"diameter.realm.unreachable">>, 1} ->
                    await_realm_events(0, [Event | Acc]);
                {<<"diameter.realm.unreachable">>, _} ->
                    await_realm_events(max(0, Count - 1), [Event | Acc], Deadline);
                _ ->
                    await_realm_events(Count, Acc, Deadline)
            end
    after Remaining ->
        case Count of
            0 -> lists:reverse(Acc);
            _ -> ct:fail({missing_realm_unreachable, Count})
        end
    end.

connect(Ports, Host, Apps) when is_map(Ports) ->
    connect(maps:get(Host, Ports), Host, Apps);
connect(Port, Host, Apps) ->
    {ok, S} = peer_open(Port),
    CER =
        [
            'CER',
            {'Origin-Host', Host},
            {'Origin-Realm', <<"example.net">>},
            {'Host-IP-Address', [{127, 0, 0, 1}]},
            {'Vendor-Id', 10415},
            {'Product-Name', <<"test">>}
        ] ++ capability_fields(Apps),
    ok = peer_send(S, opendsc_test_peer:packet(CER)),
    {ok, #diameter_packet{msg = CEA}} = peer_recv(S, ?WAIT_MS),
    ?assertEqual(2001, diameter_gen_base_rfc6733:'#get-'('Result-Code', CEA)),
    S.

capability_fields(vendor_specific) ->
    [
        {'Acct-Application-Id', [999]},
        {'Vendor-Specific-Application-Id', [
            [
                {'Vendor-Id', 10415}, {'Auth-Application-Id', [16777251]}
            ]
        ]}
    ];
capability_fields(relay) ->
    [{'Auth-Application-Id', [16#FFFFFFFF]}];
capability_fields(Apps) when is_list(Apps) ->
    [{'Auth-Application-Id', Apps}].

peer_open(Port) ->
    case get(test_transport) of
        sctp ->
            {ok, Socket} = gen_sctp:open([{ip, {127, 0, 0, 1}}, binary, {active, false}]),
            case gen_sctp:connect(Socket, {127, 0, 0, 1}, Port, [], ?WAIT_MS) of
                {ok, #sctp_assoc_change{assoc_id = Assoc}} ->
                    {ok, {sctp, Socket, Assoc}};
                Error ->
                    gen_sctp:close(Socket),
                    Error
            end;
        _ ->
            gen_tcp:connect({127, 0, 0, 1}, Port, [binary, {active, false}], ?WAIT_MS)
    end.

peer_send({sctp, Socket, Assoc}, Messages) when is_list(Messages) ->
    %% TCP can coalesce PDUs; SCTP submits each PDU as one message.
    lists:foreach(fun(Message) -> ok = gen_sctp:send(Socket, Assoc, 0, Message) end, Messages);
peer_send({sctp, Socket, Assoc}, Binary) ->
    gen_sctp:send(Socket, Assoc, 0, Binary);
peer_send(Socket, Binary) ->
    gen_tcp:send(Socket, Binary).

peer_close({sctp, Socket, _}) -> gen_sctp:close(Socket);
peer_close(Socket) -> gen_tcp:close(Socket).

peer_recv({sctp, _, _} = Socket, Timeout) ->
    case peer_raw_recv(Socket, 0, Timeout) of
        {ok, Binary} -> {ok, diameter_codec:decode(diameter_gen_base_rfc6733, Binary)};
        Error -> Error
    end;
peer_recv(Socket, Timeout) ->
    opendsc_test_peer:recv(Socket, Timeout).

peer_raw_recv({sctp, Socket, Assoc}, _, Timeout) ->
    sctp_recv(Socket, Assoc, erlang:monotonic_time(millisecond) + Timeout);
peer_raw_recv(Socket, Length, Timeout) ->
    gen_tcp:recv(Socket, Length, Timeout).

sctp_recv(Socket, Assoc, Deadline) ->
    case gen_sctp:recv(Socket, max(0, Deadline - erlang:monotonic_time(millisecond))) of
        {ok, {_, _, _, Binary}} when is_binary(Binary) -> {ok, Binary};
        {ok, {_, _, _, #sctp_shutdown_event{assoc_id = Assoc}}} ->
            {error, closed};
        {ok, {_, _, _, #sctp_assoc_change{assoc_id = Assoc, state = State}}} when
            State =:= comm_lost; State =:= shutdown_comp
        ->
            {error, closed};
        {ok, _} ->
            sctp_recv(Socket, Assoc, Deadline);
        Error ->
            Error
    end.

request(App, Cmd, Hop, End, T) ->
    ProxyA = encode_avps([avp(280, <<"proxy-a.example.net">>), avp(33, <<"proxy-state-a">>)]),
    ProxyB = encode_avps([avp(280, <<"proxy-b.example.net">>), avp(33, <<"proxy-state-b">>)]),
    ApplicationAvps =
        case {App, Cmd} of
            {16777251, 316} ->
                [
                    avp(277, <<1:32>>),
                    avp(1, <<"synthetic-subscriber">>),
                    s6a_avp(1032, <<1004:32>>),
                    s6a_avp(1405, <<22:32>>),
                    s6a_avp(1407, <<16#21, 16#F3, 16#54>>)
                ];
            {16777251, 317} ->
                [
                    avp(277, <<1:32>>),
                    s6a_avp(1420, <<0:32>>),
                    avp(293, <<"hss.example.net">>),
                    avp(1, <<"synthetic-subscriber">>)
                ];
            {16777251, 318} ->
                [
                    avp(277, <<1:32>>),
                    avp(1, <<"synthetic-subscriber">>),
                    s6a_avp(1407, <<16#21, 16#F3, 16#54>>)
                ];
            _ ->
                []
        end,
    #diameter_packet{
        header = #diameter_header{
            version = 1,
            cmd_code = Cmd,
            application_id = App,
            hop_by_hop_id = Hop,
            end_to_end_id = End,
            is_request = true,
            is_proxiable = true,
            is_error = false,
            is_retransmitted = T
        },
        avps =
            [
                avp(263, <<"synthetic-session">>),
                avp(264, <<"origin.example.net">>),
                avp(296, <<"example.net">>),
                avp(283, <<"home.example.net">>)
            ] ++
                ApplicationAvps ++
                [
                    avp(284, ProxyA),
                    avp(284, ProxyB),
                    #diameter_avp{
                        code = 9999,
                        data = <<"opaque-synthetic">>,
                        is_mandatory = false
                    }
                ]
    }.
with_drmp(#diameter_packet{avps = Avps} = Packet) ->
    Packet#diameter_packet{
        avps =
            Avps ++
                [
                    #diameter_avp{code = 301, data = <<0:32>>, is_mandatory = false}
                ]
    }.
avp(Code, Data) -> #diameter_avp{code = Code, data = Data, is_mandatory = true}.
s6a_avp(Code, Data) ->
    #diameter_avp{
        code = Code,
        vendor_id = 10415,
        data = Data,
        is_mandatory = true
    }.
data(Code, P) -> [A#diameter_avp.data || A <- opendsc_routing:values(Code, P#diameter_packet.avps)].
failed_avp_contains(Packet, Code, VendorId) ->
    lists:any(
        fun(Entry) -> nested_avp_contains(Entry, Code, VendorId) end,
        opendsc_routing:values(279, Packet#diameter_packet.avps)
    ).
nested_avp_contains(#diameter_avp{code = Code, vendor_id = VendorId}, Code, VendorId) ->
    true;
nested_avp_contains(#diameter_avp{data = Data}, Code, VendorId) when is_binary(Data) ->
    nested_avp_wire_contains(Data, Code, VendorId);
nested_avp_contains(#diameter_avp{value = Value}, Code, VendorId) ->
    nested_avp_contains(Value, Code, VendorId);
nested_avp_contains(List, Code, VendorId) when is_list(List) ->
    lists:any(fun(Item) -> nested_avp_contains(Item, Code, VendorId) end, List);
nested_avp_contains(Tuple, Code, VendorId) when is_tuple(Tuple) ->
    nested_avp_contains(tuple_to_list(Tuple), Code, VendorId);
nested_avp_contains(_, _, _) ->
    false.
nested_avp_wire_contains(
    <<Code:32, Flags:8, Length:24, Rest/binary>>,
    Code,
    VendorId
) when Length >= 8 ->
    case {Flags band 128, Rest} of
        {128, <<VendorId:32, _/binary>>} -> true;
        {0, _} when VendorId =:= undefined -> true;
        _ -> nested_avp_wire_next(Flags, Length, Rest, Code, VendorId)
    end;
nested_avp_wire_contains(_, _, _) ->
    false.
nested_avp_wire_next(Flags, Length, Rest, Code, VendorId) ->
    PaddedLength = (Length + 3) band bnot (3),
    HeaderLength =
        case Flags band 128 of
            128 -> 12;
            _ -> 8
        end,
    Skip = PaddedLength - HeaderLength,
    case byte_size(Rest) >= Skip of
        true ->
            nested_avp_wire_contains(
                binary:part(Rest, Skip, byte_size(Rest) - Skip), Code, VendorId
            );
        false ->
            false
    end.
assert_validation_event(Stage, Code) ->
    {Logs, _Telemetry} = await_observations([{<<"diameter.validation.failed">>, 1}], 0),
    Events = [json:decode(Log) || Log <- Logs],
    [Event] = [
        E
     || E <- Events,
        maps:get(<<"event">>, E, undefined) =:= <<"diameter.validation.failed">>
    ],
    ?assertEqual(
        atom_to_binary(Stage, utf8), opendsc_log_test_helpers:field(Event, <<"validation_stage">>)
    ),
    ?assertEqual(Code, opendsc_log_test_helpers:field(Event, <<"result_code">>)),
    ?assertEqual(null, opendsc_log_test_helpers:field(Event, <<"destination_realm">>)),
    ?assertEqual(null, opendsc_log_test_helpers:field(Event, <<"session_id_hash">>)),
    ?assertEqual(
        [],
        [
            Marker
         || Marker <- privacy_markers(),
            binary:match(iolist_to_binary(Logs), Marker) =/= nomatch
        ]
    ).

assert_tolerated_event(Stage, Code, VendorId) ->
    {Logs, _Telemetry} = await_observations([{<<"diameter.validation.tolerated">>, 1}], 0),
    Events = [json:decode(Log) || Log <- Logs],
    [Event] = [
        E
     || E <- Events,
        maps:get(<<"event">>, E, undefined) =:= <<"diameter.validation.tolerated">>
    ],
    ?assertEqual(
        atom_to_binary(Stage, utf8), opendsc_log_test_helpers:field(Event, <<"validation_stage">>)
    ),
    ?assertEqual(Code, opendsc_log_test_helpers:field(Event, <<"avp_code">>)),
    ExpectedVendorId =
        case VendorId of
            undefined -> null;
            _ -> VendorId
        end,
    ?assertEqual(
        ExpectedVendorId,
        maps:get(<<"avp_vendor_id">>, maps:get(<<"details">>, Event), null)
    ),
    ?assertEqual(
        [],
        [
            Marker
         || Marker <- privacy_markers(),
            binary:match(iolist_to_binary(Logs), Marker) =/= nomatch
        ]
    ).
data_vendor(Code, VendorId, P) ->
    [
        A#diameter_avp.data
     || Entry <- P#diameter_packet.avps,
        A <- [opendsc_routing:header(Entry)],
        A#diameter_avp.code =:= Code,
        A#diameter_avp.vendor_id =:= VendorId
    ].
replace(Code, Data, P) -> add(Code, Data, remove(Code, P)).
with_ids(#diameter_packet{header = Header} = Packet, Hop, End) ->
    Packet#diameter_packet{
        header = Header#diameter_header{
            hop_by_hop_id = Hop,
            end_to_end_id = End
        }
    }.
remove(Code, P) ->
    P#diameter_packet{
        avps =
            [A || A <- P#diameter_packet.avps, A#diameter_avp.code =/= Code]
    }.
add(Code, Data, P) -> P#diameter_packet{avps = P#diameter_packet.avps ++ [avp(Code, Data)]}.
encode(#diameter_packet{header = H, avps = As}) ->
    #diameter_packet{bin = Bin} = diameter_codec:encode(diameter_gen_relay, [H | As]),
    Bin.
encode_avps(As) ->
    Bin = encode(#diameter_packet{
        header = #diameter_header{
            version = 1,
            cmd_code = 1,
            application_id = 1,
            hop_by_hop_id = 1,
            end_to_end_id = 1,
            is_request = true,
            is_proxiable = true,
            is_error = false,
            is_retransmitted = false
        },
        avps = As
    }),
    <<_:20/binary, Body/binary>> = Bin,
    Body.

assert_original_avps(Request, Forward) ->
    Original = signature(Request#diameter_packet.avps),
    Forwarded = signature([
        Entry
     || Entry <- Forward#diameter_packet.avps,
        (opendsc_routing:header(Entry))#diameter_avp.code =/= 282
    ]),
    ?assertEqual(Original, Forwarded),
    ?assertEqual(1, length(data(282, Forward))),
    Last = opendsc_routing:header(lists:last(Forward#diameter_packet.avps)),
    ?assertEqual(282, Last#diameter_avp.code).

signature(Entries) ->
    [
        begin
            A = opendsc_routing:header(Entry),
            {
                A#diameter_avp.code,
                A#diameter_avp.vendor_id,
                A#diameter_avp.is_mandatory,
                A#diameter_avp.data
            }
        end
     || Entry <- Entries
    ].

assert_routing_observations(ExpectedCount, ExpectedLabels, ExpectedTargets, _Config) ->
    {Logs, Telemetry} = await_observations(
        [{<<"diameter.routing.forwarded">>, ExpectedCount}], ExpectedCount
    ),
    ?assertEqual([], [
        Marker
     || Log <- Logs,
        Marker <- privacy_markers(),
        binary:match(Log, Marker) =/= nomatch
    ]),
    Events = [json:decode(Log) || Log <- Logs],
    Forwarded = [
        E
     || E <- Events,
        maps:get(<<"event">>, E, undefined) =:= <<"diameter.routing.forwarded">>
    ],
    ?assertEqual(ExpectedCount, length(Forwarded)),
    TraceIds = [opendsc_log_test_helpers:field(E, <<"trace_id">>) || E <- Forwarded],
    ?assertEqual(ExpectedCount, length(lists:usort(TraceIds))),
    ?assert(
        lists:all(
            fun(Id) -> re:run(Id, <<"^[0-9a-f]{32}$">>, [{capture, none}]) =:= match end,
            TraceIds
        )
    ),
    ?assert(
        lists:all(
            fun(E) ->
                re:run(
                    opendsc_log_test_helpers:field(E, <<"span_id">>),
                    <<"^[0-9a-f]{16}$">>,
                    [{capture, none}]
                ) =:= match
            end,
            Forwarded
        )
    ),
    ?assertEqual(ExpectedCount, length(ExpectedTargets)),
    lists:foreach(
        fun({E, Target}) ->
            ?assertEqual(Target, opendsc_log_test_helpers:field(E, <<"route_peer_id">>)),
            ?assert(
                lists:member(
                    opendsc_log_test_helpers:field(E, <<"peer_id">>),
                    [<<"mme.example.net">>, <<"sgsn.example.net">>]
                )
            ),
            ?assertEqual(<<"127.0.0.1">>, opendsc_log_test_helpers:field(E, <<"remote_address">>)),
            ?assertEqual(<<"127.0.0.1">>, opendsc_log_test_helpers:field(E, <<"local_address">>)),
            ?assert(is_integer(opendsc_log_test_helpers:field(E, <<"remote_port">>))),
            ?assert(is_integer(opendsc_log_test_helpers:field(E, <<"local_port">>))),
            ?assertEqual(
                <<"home.example.net">>, opendsc_log_test_helpers:field(E, <<"destination_realm">>)
            ),
            Hash = opendsc_log_test_helpers:field(E, <<"session_id_hash">>),
            ?assertMatch({match, _}, re:run(Hash, <<"^[0-9a-f]{64}$">>)),
            ?assert(lists:member(Hash, expected_session_hashes()))
        end,
        lists:zip(Forwarded, ExpectedTargets)
    ),
    ?assertEqual(ExpectedCount, length(Telemetry)),
    ?assertEqual(
        ExpectedLabels,
        [
            {maps:get(application, Metadata), maps:get(command, Metadata)}
         || {_Event, _Measurements, Metadata} <- Telemetry
        ]
    ),
    lists:foreach(
        fun({{Event, #{count := 1}, Metadata}, Target}) ->
            ?assertEqual([opendsc, routing, forwarded], Event),
            ?assertEqual(3, map_size(Metadata)),
            ?assertEqual([application, command, peer_id], lists:sort(maps:keys(Metadata))),
            ?assertEqual(Target, maps:get(peer_id, Metadata)),
            ?assert(lists:member(maps:get(application, Metadata), [s6a, other])),
            ?assert(lists:member(maps:get(command, Metadata), [ulr, air, other]))
        end,
        lists:zip(Telemetry, ExpectedTargets)
    ),
    ok.

answer_request(Target, Source, Forward, OriginalHop, OriginalEnd) ->
    Answer =
        case Forward#diameter_packet.header of
            #diameter_header{application_id = 16777251, cmd_code = Command} when
                Command =:= 316; Command =:= 318
            ->
                opendsc_s6a_peer:encode(opendsc_s6a_peer:answer(Forward));
            H ->
                encode(Forward#diameter_packet{
                    header = H#diameter_header{
                        is_request = false,
                        is_error = false,
                        is_retransmitted = false
                    },
                    avps = [avp(268, <<2001:32>>) | Forward#diameter_packet.avps]
                })
        end,
    ok = peer_send(Target, Answer),
    {ok, Returned} = peer_recv(Source, ?WAIT_MS),
    RH = Returned#diameter_packet.header,
    ?assertEqual(OriginalHop, RH#diameter_header.hop_by_hop_id),
    ?assertEqual(OriginalEnd, RH#diameter_header.end_to_end_id),
    ?assertEqual([<<2001:32>>], data(268, Returned)),
    ok.

assert_private_logs(ExpectedRejections, ExpectedInvalid, ExpectedSends, _Config) ->
    {Logs, Telemetry} = await_observations(
        [
            {<<"diameter.routing.rejected">>, ExpectedRejections},
            {<<"diameter.request.invalid">>, ExpectedInvalid}
        ],
        ExpectedSends
    ),
    ?assertEqual(ExpectedSends, length(Telemetry)),
    lists:foreach(
        fun({Event, Measurements, Metadata}) ->
            ?assertEqual([opendsc, routing, forwarded], Event),
            ?assertEqual(#{count => 1}, Measurements),
            ?assertEqual(
                #{
                    peer_id => <<"hss.example.net">>,
                    application => s6a,
                    command => ulr
                },
                Metadata
            )
        end,
        Telemetry
    ),
    ?assertEqual([], [
        Marker
     || Log <- Logs,
        Marker <- privacy_markers(),
        binary:match(Log, Marker) =/= nomatch
    ]),
    Events = [json:decode(Log) || Log <- Logs],
    Rejections = [
        E
     || E <- Events,
        maps:get(<<"event">>, E, undefined) =:= <<"diameter.routing.rejected">>
    ],
    ?assertEqual(ExpectedRejections, length(Rejections)),
    lists:foreach(
        fun(E) ->
            ?assert(
                lists:member(
                    opendsc_log_test_helpers:field(E, <<"peer_id">>),
                    [<<"mme.example.net">>, <<"hss.example.net">>]
                )
            ),
            ?assertEqual(<<"127.0.0.1">>, opendsc_log_test_helpers:field(E, <<"remote_address">>)),
            ?assert(is_integer(opendsc_log_test_helpers:field(E, <<"result_code">>))),
            ?assert(
                lists:member(
                    opendsc_log_test_helpers:field(E, <<"session_id_hash">>),
                    expected_session_hashes()
                )
            )
        end,
        Rejections
    ),
    case ExpectedSends of
        2 ->
            lists:foreach(
                fun(Reason) ->
                    Matching = [
                        E
                     || E <- Rejections, opendsc_log_test_helpers:field(E, <<"reason">>) =:= Reason
                    ],
                    ?assertEqual(1, length(Matching)),
                    [Late] = Matching,
                    ?assertEqual(
                        <<"mme.example.net">>, opendsc_log_test_helpers:field(Late, <<"peer_id">>)
                    ),
                    ?assertEqual(
                        <<"hss.example.net">>,
                        opendsc_log_test_helpers:field(Late, <<"route_peer_id">>)
                    ),
                    ?assertEqual(
                        <<"127.0.0.1">>, opendsc_log_test_helpers:field(Late, <<"local_address">>)
                    ),
                    ?assert(is_integer(opendsc_log_test_helpers:field(Late, <<"remote_port">>)))
                end,
                [<<"answer_timeout">>, <<"delivery_failed">>]
            );
        _ ->
            ok
    end,
    Invalid = [
        E
     || E <- Events,
        maps:get(<<"event">>, E, undefined) =:= <<"diameter.request.invalid">>
    ],
    ?assertEqual(ExpectedInvalid, length(Invalid)),
    lists:foreach(
        fun(E) ->
            ?assertEqual(null, opendsc_log_test_helpers:field(E, <<"destination_realm">>))
        end,
        Invalid
    ),
    ValidationFailures = [
        E
     || E <- Events,
        maps:get(<<"event">>, E, undefined) =:= <<"diameter.validation.failed">>
    ],
    lists:foreach(
        fun(E) ->
            ?assert(
                lists:member(
                    opendsc_log_test_helpers:field(E, <<"validation_stage">>),
                    [<<"request">>, <<"answer">>, <<"modified_request">>]
                )
            ),
            ?assert(is_integer(opendsc_log_test_helpers:field(E, <<"result_code">>))),
            ?assertEqual(null, opendsc_log_test_helpers:field(E, <<"destination_realm">>)),
            ?assertEqual(null, opendsc_log_test_helpers:field(E, <<"session_id_hash">>))
        end,
        ValidationFailures
    ),
    ok.

drain_observations() ->
    await_observations([], 0).

await_observations(ExpectedEvents, ExpectedTelemetry) ->
    Saved =
        case erase(watchdog_logs) of
            undefined -> [];
            Logs -> Logs
        end,
    await_observations(
        ExpectedEvents,
        ExpectedTelemetry,
        Saved,
        [],
        erlang:monotonic_time(millisecond) + ?WAIT_MS
    ).

await_observations(ExpectedEvents, ExpectedTelemetry, Logs, Telemetry, Deadline) ->
    Counts = lists:foldl(
        fun(Bin, Acc) ->
            Event = maps:get(<<"event">>, json:decode(Bin), undefined),
            maps:update_with(Event, fun(N) -> N + 1 end, 1, Acc)
        end,
        #{},
        Logs
    ),
    Ready =
        length(Telemetry) >= ExpectedTelemetry andalso
            lists:all(
                fun({Event, Count}) -> maps:get(Event, Counts, 0) >= Count end, ExpectedEvents
            ),
    case Ready of
        true ->
            drain_observations(Logs, Telemetry);
        false ->
            Remaining = max(0, Deadline - erlang:monotonic_time(millisecond)),
            receive
                {json_log, Bin} ->
                    await_observations(
                        ExpectedEvents, ExpectedTelemetry, [Bin | Logs], Telemetry, Deadline
                    );
                {routing_telemetry, Event, Measurements, Metadata} ->
                    await_observations(
                        ExpectedEvents,
                        ExpectedTelemetry,
                        Logs,
                        [{Event, Measurements, Metadata} | Telemetry],
                        Deadline
                    )
            after Remaining ->
                ct:fail(
                    {missing_observations, ExpectedEvents, ExpectedTelemetry, Counts,
                        length(Telemetry)}
                )
            end
    end.

drain_observations(Logs, Telemetry) ->
    receive
        {json_log, Bin} ->
            drain_observations([Bin | Logs], Telemetry);
        {routing_telemetry, Event, Measurements, Metadata} ->
            drain_observations(Logs, [{Event, Measurements, Metadata} | Telemetry])
    after 0 -> {lists:reverse(Logs), lists:reverse(Telemetry)}
    end.

privacy_markers() ->
    [
        <<"synthetic-session">>,
        <<"synthetic-private-session-marker">>,
        <<"synthetic-private-subscriber-marker">>,
        <<"synthetic-private-rand-marker">>,
        <<"synthetic-private-xres-marker">>,
        <<"synthetic-private-autn-marker">>,
        <<"synthetic-private-kasme-marker">>,
        <<"opaque-private-marker">>,
        <<"opaque-synthetic">>,
        <<"opaque-answer-marker">>,
        <<"proxy-state-a">>,
        <<"proxy-state-b">>
    ].

expected_session_hashes() ->
    [
        binary:encode_hex(crypto:hash(sha256, Session), lowercase)
     || Session <-
            [<<"synthetic-session">>, <<"synthetic-private-session-marker">>]
    ].

assert_alarm_state(Key, Expected) ->
    case os:type() of
        {unix, linux} ->
            await_condition(
                fun() ->
                    case necto_alarm:active() of
                        Active when is_list(Active) ->
                            lists:any(
                                fun(Alarm) -> maps:get(key, Alarm, undefined) =:= Key end, Active
                            ) =:= Expected;
                        Other ->
                            ct:fail({alarm_api_unavailable, Other})
                    end
                end,
                {alarm_state_timeout, Key, Expected}
            );
        _ ->
            ok
    end.

wait_until_suspect(HSS, MME, SGSN, Deadline) ->
    answer_watchdog(MME, <<"mme.example.net">>),
    answer_watchdog(SGSN, <<"sgsn.example.net">>),
    Now = erlang:monotonic_time(millisecond),
    case observe_suspect() of
        true ->
            true;
        false ->
            case Now >= Deadline of
                true ->
                    false;
                false ->
                    timer:sleep(min(100, Deadline - Now)),
                    wait_until_suspect(HSS, MME, SGSN, Deadline)
            end
    end.

observe_suspect() ->
    receive
        {json_log, Bin} ->
            Saved =
                case get(watchdog_logs) of
                    undefined -> [];
                    Logs -> Logs
                end,
            put(watchdog_logs, [Bin | Saved]),
            Event = json:decode(Bin),
            case
                {
                    maps:get(<<"event">>, Event, null),
                    opendsc_log_test_helpers:field(Event, <<"peer_id">>, null),
                    opendsc_log_test_helpers:field(Event, <<"new_state">>, null)
                }
            of
                {<<"diameter.peer.watchdog">>, <<"hss.example.net">>, <<"suspect">>} -> true;
                _ -> observe_suspect()
            end
    after 0 -> false
    end.

answer_watchdog(Socket, Host) ->
    case peer_recv(Socket, 0) of
        {ok, #diameter_packet{
            header =
                #diameter_header{
                    cmd_code = 280,
                    is_request = true
                } = H
        }} ->
            DWA = opendsc_test_peer:answer(H, 'DWA', [
                {'Result-Code', 2001},
                {'Origin-Host', Host},
                {'Origin-Realm', <<"example.net">>}
            ]),
            ok = peer_send(Socket, DWA);
        _ ->
            ok
    end.

assert_no_forwarded_request(Socket, Timeout) ->
    case peer_recv(Socket, Timeout) of
        {ok, #diameter_packet{header = H}} ->
            ?assertNot(
                (H#diameter_header.is_request andalso
                    H#diameter_header.application_id =:= 16777251 andalso
                    H#diameter_header.cmd_code =:= 316)
            ),
            assert_no_forwarded_request(Socket, Timeout);
        {error, timeout} ->
            ok;
        {error, closed} ->
            ok
    end.

routing_seeded_administrator() ->
    Token = base64:encode(crypto:strong_rand_bytes(32), #{mode => urlsafe, padding => false}),
    Digest = binary:encode_hex(crypto:hash(sha256, Token), lowercase),
    User = #{
        <<"user_id">> => <<"route-admin">>,
        <<"role">> => <<"administrator">>,
        <<"enabled">> => true,
        <<"tokens">> => [
            #{<<"token_id">> => <<"seed">>, <<"token_digest">> => Digest, <<"created_at">> => 1}
        ]
    },
    {Token, [User]}.

start_routing_test_audit_owner() ->
    Child = #{
        id => audit,
        start =>
            {necto_audit, start_link, [
                #{
                    write => fun(_, _, _) -> ok end,
                    recover => fun(_) -> {ok, []} end,
                    sequence => necto_audit:sequence_test()
                }
            ]},
        restart => temporary,
        type => worker,
        modules => [necto_audit]
    },
    {ok, _} = supervisor:start_child(necto_audit_sup, Child),
    ok.

snapshot_env() ->
    [
        {Key, application:get_env(opendsc, Key)}
     || Key <-
            [
                origin_host,
                origin_realm,
                listen_address,
                listen_port,
                diameter_file,
                capture_directory,
                capture_storage_quota_bytes,
                vendor_id,
                tw_ms,
                tc_ms,
                capx_timeout_ms,
                dpa_timeout_ms,
                alarm_history_path,
                alarm_startup_grace_ms,
                alarm_raise_debounce_ms,
                alarm_clear_debounce_ms
            ]
    ].

restore_env(Environment) ->
    lists:foreach(
        fun
            ({Key, {ok, Value}}) -> ok = application:set_env(opendsc, Key, Value);
            ({Key, undefined}) -> ok = application:unset_env(opendsc, Key)
        end,
        Environment
    ).

run_systemd(Command, Args) ->
    Port = open_port(
        {spawn_executable, os:find_executable(Command)},
        [{args, Args}, binary, exit_status, stderr_to_stdout]
    ),
    collect_systemd_output(Port, <<>>).

collect_systemd_output(Port, Output) ->
    receive
        {Port, {data, Data}} ->
            collect_systemd_output(Port, <<Output/binary, Data/binary>>);
        {Port, {exit_status, Status}} ->
            {Status, Output}
    after ?WAIT_MS ->
        port_close(Port),
        error(systemd_command_timeout)
    end.

delete_if_present(Path) ->
    case file:delete(Path) of
        ok -> ok;
        {error, enoent} -> ok
    end.

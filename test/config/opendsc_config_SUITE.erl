-module(opendsc_config_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").
-include_lib("diameter/include/diameter.hrl").
-include_lib("kernel/include/file.hrl").
-export([suite/0, all/0, child_case/2]).
-export([
    bootstrap_template/1,
    bootstrap_clean_stop/1,
    bootstrap_failed_start_no_lkg/1,
    bootstrap_missing_state/1,
    bootstrap_invalid_state/1,
    schema1_fresh_restart/1,
    peer_validation_mode_apply_rollback/1,
    schema1_recovery_preserves_artifacts/1,
    schema1_distinct_version_recovery/1,
    schema1_rejects_old_inputs/1,
    schema1_seed_does_not_replace_existing_state/1,
    schema1_mutations_require_audit/1,
    seeded_administrator_authenticates/1,
    audit_owner_does_not_authorize_direct_mutation/1,
    local_apply_requires_synchronized_audit/1,
    local_credential_change_preserves_final_administrator/1,
    local_invalid_credential_is_audited/1,
    local_failed_intent_has_no_effect/1,
    local_failed_outcome_is_uncertain/1,
    schema1_service_replacement_preserves_relay/1,
    schema1_audited_endpoint_replacement/1,
    schema1_audited_endpoint_swap/1,
    schema1_audited_endpoint_rollback/1,
    schema1_audited_occupied_endpoint/1,
    schema1_audited_candidate_fenced/1,
    schema1_audited_inverse_failure/1,
    warm_step_failures/1,
    candidate_before_peer_up/1,
    same_id_replacement/1,
    pending_and_duplicate_join/1,
    queued_action_deadline/1,
    late_start_result/1,
    outbound_local_start/1,
    authority_loss/1,
    guard_loss/1,
    inverse_failure/1,
    shutdown_during_warm/1,
    warm_api_changes/1,
    warm_unavailable_sctp_spare/1,
    warm_sctp_spare/1,
    warm_outbound_targeted/1,
    warm_snapshot_traces/1,
    same_id_retry/1,
    policy_commit_retry/1,
    wildcard_ipv4/1,
    wildcard_ipv6/1,
    warm_condition_membership/1,
    warm_condition_generation/1,
    warm_condition_hot_route/1,
    warm_condition_retry/1,
    warm_condition_recovery_snapshot/1
]).
-export([
    diameter_global_live_change/1,
    diameter_global_sctp_condition_identity/1,
    diameter_global_service_failures/1,
    diameter_global_inverse_failure/1,
    diameter_global_fatal_budgets/1,
    diameter_timer_profile_warm_fanout/1,
    diameter_timer_profile_fanout_failures/1,
    diameter_timer_profile_synthetic/1
]).
-export([
    publication_crashes/1,
    peer_endpoint_stale_retry/1,
    storage_failure_matrix/1,
    storage_failure_warm/1,
    fallback_untouched/1,
    neither_source/1,
    startup_promotion/1,
    startup_resource_fallback/1,
    startup_legacy_managed_primary/1,
    registry_restart_after_apply/1,
    doic_registry_loss_fails_closed/1,
    capture_supervised_restart/1,
    audit_supervisor_restarts_runtime/1,
    audit_owner_restarts_runtime/1,
    service_crash_restarts_runtime/1,
    capture_warm_peer_configuration/1,
    rollback_incompatible_resources/1,
    rollback_inverse_failure/1,
    fallback_rollback_repair/1,
    recovery_obligation/1,
    history_pending_rollback/1
]).

-define(IP, {127, 0, 0, 1}).
-define(FATAL_BOUND, 6000).

suite() -> [{timetrap, {seconds, 90}}].

all() ->
    [
        bootstrap_template,
        bootstrap_clean_stop,
        bootstrap_failed_start_no_lkg,
        bootstrap_missing_state,
        bootstrap_invalid_state,
        schema1_fresh_restart,
        peer_validation_mode_apply_rollback,
        schema1_recovery_preserves_artifacts,
        schema1_distinct_version_recovery,
        schema1_rejects_old_inputs,
        schema1_seed_does_not_replace_existing_state,
        schema1_mutations_require_audit,
        seeded_administrator_authenticates,
        audit_owner_does_not_authorize_direct_mutation,
        local_apply_requires_synchronized_audit,
        local_credential_change_preserves_final_administrator,
        local_invalid_credential_is_audited,
        local_failed_intent_has_no_effect,
        local_failed_outcome_is_uncertain,
        schema1_service_replacement_preserves_relay,
        schema1_audited_endpoint_replacement,
        schema1_audited_endpoint_swap,
        schema1_audited_endpoint_rollback,
        schema1_audited_occupied_endpoint,
        schema1_audited_candidate_fenced,
        schema1_audited_inverse_failure,
        warm_step_failures,
        candidate_before_peer_up,
        same_id_replacement,
        pending_and_duplicate_join,
        queued_action_deadline,
        late_start_result,
        outbound_local_start,
        authority_loss,
        guard_loss,
        inverse_failure,
        shutdown_during_warm,
        warm_api_changes,
        warm_unavailable_sctp_spare,
        warm_sctp_spare,
        warm_outbound_targeted,
        warm_snapshot_traces,
        same_id_retry,
        policy_commit_retry,
        wildcard_ipv4,
        wildcard_ipv6,
        warm_condition_membership,
        warm_condition_generation,
        warm_condition_hot_route,
        warm_condition_retry,
        warm_condition_recovery_snapshot,
        diameter_global_live_change,
        diameter_global_sctp_condition_identity,
        diameter_global_service_failures,
        diameter_global_inverse_failure,
        diameter_global_fatal_budgets,
        diameter_timer_profile_warm_fanout,
        diameter_timer_profile_fanout_failures,
        diameter_timer_profile_synthetic,
        publication_crashes,
        peer_endpoint_stale_retry,
        storage_failure_matrix,
        storage_failure_warm,
        fallback_untouched,
        neither_source,
        startup_promotion,
        startup_resource_fallback,
        startup_legacy_managed_primary,
        registry_restart_after_apply,
        doic_registry_loss_fails_closed,
        capture_supervised_restart,
        audit_supervisor_restarts_runtime,
        audit_owner_restarts_runtime,
        service_crash_restarts_runtime,
        capture_warm_peer_configuration,
        rollback_incompatible_resources,
        rollback_inverse_failure,
        fallback_rollback_repair,
        recovery_obligation,
        history_pending_rollback
    ].

bootstrap_template(C) -> run(bootstrap_template, #{}, normal, C).
diameter_global_live_change(C) ->
    run(diameter_global_live_change, #{history_limit => 6}, normal, C).
diameter_global_sctp_condition_identity(C) ->
    run(diameter_global_sctp_condition_identity, #{}, normal, C).
diameter_global_service_failures(C) -> run(diameter_global_service_failures, #{}, normal, C).
diameter_global_inverse_failure(C) -> run(diameter_global_inverse_failure, #{}, fatal, C).
diameter_global_fatal_budgets(C) ->
    lists:foreach(
        fun({Dpa, Victim}) ->
            Bound = Dpa + 5000,
            run(
                diameter_global_budget_loss,
                #{new_dpa => Dpa, victim => Victim},
                {fatal_range, Bound - 150, Bound + 600},
                C
            )
        end,
        [{Dpa, Victim} || Dpa <- [500, 3500], Victim <- [authority, guard, enforcer]] ++
            [{500, enforcer_after_fatal}]
    ).
bootstrap_clean_stop(C) -> run(bootstrap_clean_stop, #{}, normal, C).
bootstrap_failed_start_no_lkg(C) -> run(bootstrap_failed_start_no_lkg, #{}, normal, C).
bootstrap_missing_state(C) -> run(bootstrap_missing_state, #{}, normal, C).
bootstrap_invalid_state(C) -> run(bootstrap_invalid_state, #{}, normal, C).
schema1_fresh_restart(C) -> run(schema1_fresh_restart, #{}, normal, C).
peer_validation_mode_apply_rollback(C) ->
    run(peer_validation_mode_apply_rollback, #{}, normal, C).
schema1_recovery_preserves_artifacts(C) ->
    run(schema1_recovery_preserves_artifacts, #{}, normal, C).
schema1_distinct_version_recovery(C) -> run(schema1_distinct_version_recovery, #{}, normal, C).
schema1_rejects_old_inputs(C) -> run(schema1_rejects_old_inputs, #{}, normal, C).
schema1_seed_does_not_replace_existing_state(C) ->
    run(schema1_seed_does_not_replace_existing_state, #{}, normal, C).
schema1_audited_endpoint_replacement(C) ->
    run(schema1_audited_endpoint_replacement, #{}, normal, C).
schema1_audited_endpoint_swap(C) ->
    run(schema1_audited_endpoint_swap, #{}, normal, C).
schema1_audited_endpoint_rollback(C) ->
    run(schema1_audited_endpoint_rollback, #{}, normal, C).
schema1_audited_occupied_endpoint(C) ->
    run(schema1_audited_occupied_endpoint, #{}, normal, C).
schema1_audited_candidate_fenced(C) ->
    run(schema1_audited_candidate_fenced, #{}, normal, C).
schema1_audited_inverse_failure(C) ->
    run(schema1_audited_inverse_failure, #{}, fatal, C).
schema1_mutations_require_audit(C) -> run(schema1_mutations_require_audit, #{}, normal, C).
seeded_administrator_authenticates(C) -> run(seeded_administrator_authenticates, #{}, normal, C).
audit_owner_does_not_authorize_direct_mutation(C) ->
    run(audit_owner_does_not_authorize_direct_mutation, #{}, normal, C).
local_apply_requires_synchronized_audit(C) ->
    run(local_apply_requires_synchronized_audit, #{}, normal, C).
local_credential_change_preserves_final_administrator(C) ->
    run(local_credential_change_preserves_final_administrator, #{}, normal, C).
local_invalid_credential_is_audited(C) -> run(local_invalid_credential_is_audited, #{}, normal, C).
local_failed_intent_has_no_effect(C) -> run(local_failed_intent_has_no_effect, #{}, normal, C).
local_failed_outcome_is_uncertain(C) -> run(local_failed_outcome_is_uncertain, #{}, normal, C).
schema1_service_replacement_preserves_relay(C) ->
    run(schema1_service_replacement_preserves_relay, #{}, normal, C).
warm_step_failures(C) ->
    lists:foreach(
        fun(Index) ->
            run(warm_step_failures, #{fail_after => Index}, normal, C)
        end,
        [1, 2, 3]
    ).
warm_api_changes(C) -> run(warm_api_changes, #{}, normal, C).
warm_unavailable_sctp_spare(C) -> run(warm_unavailable_sctp_spare, #{}, normal, C).
warm_sctp_spare(C) ->
    case opendsc_sctp_params:availability() of
        ok -> run(warm_sctp_spare, #{}, normal, C);
        {error, Reason} -> {skip, {sctp_unavailable, Reason}}
    end.
warm_outbound_targeted(C) -> run(warm_outbound_targeted, #{}, normal, C).
warm_snapshot_traces(C) -> run(warm_snapshot_traces, #{trace_seed => 41}, normal, C).
same_id_retry(C) -> run(same_id_retry, #{}, normal, C).
policy_commit_retry(C) ->
    lists:foreach(
        fun(Mode) ->
            run(policy_commit_retry, #{policy_change => Mode}, normal, C)
        end,
        [widen, revoke]
    ).
warm_condition_membership(C) -> run(warm_condition_membership, #{}, normal, C).
warm_condition_generation(C) -> run(warm_condition_generation, #{}, normal, C).
warm_condition_hot_route(C) -> run(warm_condition_hot_route, #{}, normal, C).
warm_condition_retry(C) -> run(warm_condition_retry, #{}, normal, C).
warm_condition_recovery_snapshot(C) -> run(warm_condition_recovery_snapshot, #{}, normal, C).
diameter_timer_profile_warm_fanout(C) ->
    run(diameter_timer_profile_warm_fanout, #{}, normal, C).
diameter_timer_profile_fanout_failures(C) ->
    lists:foreach(
        fun(Index) ->
            run(diameter_timer_profile_fanout_failure, #{fail_after => Index}, normal, C)
        end,
        lists:seq(1, 4)
    ),
    run(
        diameter_timer_profile_fanout_failure,
        #{fail_after => 3, fail_inverse => true},
        fatal,
        C
    ).
diameter_timer_profile_synthetic(C) ->
    run(diameter_timer_profile_synthetic, #{}, normal, C).
wildcard_ipv4(C) ->
    run(
        wildcard_inbound,
        #{
            wildcard_address => <<"0.0.0.0">>,
            peer_address => <<"127.0.0.1">>,
            connect_address => {127, 0, 0, 1}
        },
        normal,
        C
    ).
wildcard_ipv6(C) ->
    run(
        wildcard_inbound,
        #{
            wildcard_address => <<"::">>,
            peer_address => <<"::1">>,
            connect_address => {0, 0, 0, 0, 0, 0, 0, 1}
        },
        normal,
        C
    ).
candidate_before_peer_up(C) -> run(candidate_before_peer_up, #{}, normal, C).
same_id_replacement(C) -> run(same_id_replacement, #{}, normal, C).
pending_and_duplicate_join(C) -> run(pending_and_duplicate_join, #{}, normal, C).
queued_action_deadline(C) -> run(queued_action_deadline, #{}, normal, C).
late_start_result(C) -> run(late_start_result, #{}, fatal, C).
outbound_local_start(C) -> run(outbound_local_start, #{}, normal, C).
authority_loss(C) -> run(authority_loss, #{}, fatal, C).
guard_loss(C) -> run(guard_loss, #{}, {fatal, 7000}, C).
inverse_failure(C) -> run(inverse_failure, #{}, fatal, C).
shutdown_during_warm(C) -> run(shutdown_during_warm, #{}, either, C).
publication_crashes(C) ->
    lists:foreach(
        fun(Point) ->
            run_sequence(
                [{publication_crash, crash}, {restart_after_crash, normal}],
                #{crash_point => Point, history_limit => 1},
                C
            )
        end,
        [
            {version, temporary_open},
            {version, write},
            {version, sync},
            {version, close},
            {version, rename},
            {version, directory_sync},
            {version, directory_close},
            {primary, temporary_open},
            {primary, write},
            {primary, sync},
            {primary, close},
            {primary, rename},
            {primary, directory_sync},
            {primary, directory_close},
            {cleanup, delete},
            {cleanup, directory_sync},
            {cleanup, directory_close}
        ]
    ).
peer_endpoint_stale_retry(C) -> run(peer_endpoint_stale_retry, #{}, normal, C).
storage_failure_matrix(C) ->
    lists:foreach(
        fun({Point, Visible}) ->
            run(
                storage_failure,
                #{fault_point => Point, visible_version => Visible, history_limit => 1},
                normal,
                C
            )
        end,
        [
            {{version, temporary_open}, previous},
            {{version, directory_sync}, previous},
            {{primary, temporary_open}, previous},
            {{primary, write}, previous},
            {{primary, sync}, previous},
            {{primary, close}, previous},
            {{primary, rename}, previous},
            {{primary, directory_sync}, current},
            {{primary, directory_close}, current},
            {{cleanup, delete}, current},
            {{cleanup, directory_sync}, current},
            {{cleanup, directory_close}, current}
        ]
    ).
storage_failure_warm(C) -> run(storage_failure_warm, #{}, normal, C).
fallback_untouched(C) -> run(fallback_untouched, #{}, normal, C).
neither_source(C) -> run(neither_source, #{}, normal, C).
startup_promotion(C) -> run(startup_promotion, #{}, normal, C).
startup_resource_fallback(C) -> run(startup_resource_fallback, #{}, normal, C).
startup_legacy_managed_primary(C) -> run(startup_legacy_managed_primary, #{}, normal, C).
registry_restart_after_apply(C) -> run(registry_restart_after_apply, #{}, normal, C).
doic_registry_loss_fails_closed(C) -> run(doic_registry_loss_fails_closed, #{}, fatal, C).
capture_supervised_restart(C) -> run(capture_supervised_restart, #{}, normal, C).
audit_supervisor_restarts_runtime(C) -> run(audit_supervisor_restarts_runtime, #{}, normal, C).
audit_owner_restarts_runtime(C) -> run(audit_owner_restarts_runtime, #{}, normal, C).
service_crash_restarts_runtime(C) -> run(service_crash_restarts_runtime, #{}, normal, C).
capture_warm_peer_configuration(C) -> run(capture_warm_peer_configuration, #{}, normal, C).
rollback_incompatible_resources(C) -> run(rollback_incompatible_resources, #{}, normal, C).
rollback_inverse_failure(C) -> run(rollback_inverse_failure, #{}, fatal, C).
fallback_rollback_repair(C) -> run(fallback_rollback_repair, #{}, normal, C).
recovery_obligation(C) -> run(recovery_obligation, #{}, normal, C).
history_pending_rollback(C) -> run(history_pending_rollback, #{}, normal, C).

run(Case, Extra, Expected, C) ->
    run_sequence([{Case, Expected}], Extra, C).

run_sequence(Steps, Extra, C) ->
    opendsc_alarm_disk_test_support:with_application(fun() ->
        ?assertNot(lists:keymember(opendsc, 1, application:which_applications())),
        Sampler = opendsc_alarm_disk_test_support:start_ct_service(),
        try
            opendsc_config_test_support:with_fixture(?config(priv_dir, C), fun(Fixture0) ->
                Sys = filename:join(maps:get(directory, Fixture0), "sys.config"),
                Root = source_root(filename:absname("."), 8),
                {ok, _} = file:copy(filename:join([Root, "config", "sys.config"]), Sys),
                ok = file:change_mode(Sys, 8#600),
                {ok, _} = file:copy(
                    filename:join([Root, "config", "diameter.json"]),
                    maps:get(diameter_file, Fixture0)
                ),
                Fixture = maps:merge(
                    Fixture0#{
                        sys_config => Sys,
                        global => maps:get(
                            <<"global">>, json:decode(bytes(maps:get(diameter_file, Fixture0)))
                        ),
                        ports => ports(),
                        alarm_history_path => maps:get(history, Sampler)
                    },
                    Extra
                ),
                lists:foreach(
                    fun({Case, Expected}) ->
                        Result = opendsc_config_node:run_config(Case, Fixture),
                        check_result(Expected, Result)
                    end,
                    Steps
                )
            end)
        after
            opendsc_alarm_disk_test_support:stop_ct_service(Sampler)
        end
    end).

check_result(crash, #{exit_status := 75, output := Output} = Result) ->
    ?assertNotEqual(nomatch, binary:match(Output, <<"f10_publication_crash">>), Result);
check_result({fatal_range, Minimum, Maximum}, #{fatal_elapsed_ms := Elapsed} = Result) ->
    ?assert(is_integer(Elapsed) andalso Elapsed >= Minimum, Result),
    check_fatal_result(Maximum, fatal, Result);
check_result({fatal, Bound}, Result) ->
    check_fatal_result(Bound, fatal, Result);
check_result(Expected, #{exit_status := 0, completion := Completion} = Result) ->
    ?assert(Expected =/= crash, Result),
    ?assert(Expected =/= fatal, Result),
    ?assertEqual(complete, Completion, Result);
check_result(Expected, Result) ->
    ?assert(Expected =/= normal, Result),
    ?assert(Expected =/= crash, Result),
    check_fatal_result(?FATAL_BOUND, Expected, Result).

check_fatal_result(
    Bound,
    Expected,
    #{
        exit_status := Status,
        output := Output,
        fatal_elapsed_ms := Elapsed
    } = Result
) ->
    ?assert(Status =/= 74, Result),
    ?assert(Status =/= 0, Result),
    ?assert(is_integer(Elapsed) andalso Elapsed < Bound, Result),
    %% A completed stop can preempt the in-node wire probe.
    case Expected =:= fatal andalso Elapsed >= 500 of
        true -> ?assertNotEqual(nomatch, binary:match(Output, <<"f10_dispatch_fenced">>), Result);
        false -> ok
    end,
    [_, AfterFatal] = binary:split(Output, <<"f10_fatal">>),
    ?assertEqual(nomatch, binary:match(AfterFatal, <<"config.applied">>), Result),
    ?assertEqual(nomatch, binary:match(AfterFatal, <<"rolled_back">>), Result).

child_case(runner_without_completion, _Fixture) ->
    erlang:display(f10_config_case_passed),
    erlang:halt(0);
child_case(runner_fails, _Fixture) ->
    error(synthetic_runner_failure);
child_case(runner_control, #{marker := <<"owned-case-roundtrip">>} = Fixture) ->
    protected(maps:get(directory, Fixture), directory, 8#700),
    protected(os:getenv("OPENDSC_F10_CASE_FILE"), regular, 8#600),
    ?assertNot(lists:keymember(opendsc, 1, application:which_applications()));
child_case(bootstrap_template, Fixture) ->
    Ports = maps:get(ports, Fixture),
    {Environment, Seed} = template(Fixture, Ports),
    ?assert(maps:is_key(config_state_dir, Environment)),
    ?assertEqual(1, maps:get(<<"schema_version">>, Seed)),
    lists:foreach(
        fun(Peer) ->
            ?assert(maps:is_key(<<"local_port">>, Peer)),
            ?assertNot(maps:is_key(<<"listener_id">>, Peer))
        end,
        maps:get(<<"peers">>, Seed)
    ),
    Peers = sample_peers_with_local_ports(Seed, Ports),
    ok = opendsc_config_test_support:write_document(Fixture, Seed#{<<"peers">> => Peers}),
    start(Environment, Fixture),
    #{version := Version} = snapshot(),
    ?assert(Version > 0),
    await(fun() -> filelib:is_regular(maps:get(last_known_good, Fixture)) end),
    protected(maps:get(config_state_dir, Fixture), directory, 8#700),
    protected(maps:get(diameter_file, Fixture), regular, 8#600),
    protected(maps:get(last_known_good, Fixture), regular, 8#600),
    ok = application:stop(opendsc);
child_case(bootstrap_clean_stop, Fixture) ->
    Ports = maps:get(ports, Fixture),
    {Environment, Seed} = template(Fixture, Ports),
    Peers = sample_peers_with_local_ports(Seed, Ports),
    ok = opendsc_config_test_support:write_document(Fixture, Seed#{<<"peers">> => Peers}),
    ?assert(maps:is_key(config_state_dir, Environment)),
    start(Environment, Fixture),
    _ = snapshot(),
    ok = application:stop(opendsc),
    ?assertEqual({error, not_ready}, opendsc_config:snapshot()),
    timer:sleep(?FATAL_BOUND + 100);
child_case(bootstrap_failed_start_no_lkg, Fixture) ->
    Ports = maps:get(ports, Fixture),
    {Environment, Seed} = template(Fixture, Ports),
    Peers = sample_peers_with_local_ports(Seed, Ports),
    ok = opendsc_config_test_support:write_document(Fixture, Seed#{<<"peers">> => Peers}),
    OccupiedPort = maps:get(a, maps:get(ports, Fixture)),
    {ok, Occupied} = gen_tcp:listen(
        OccupiedPort,
        [{ip, ?IP}, {active, false}, {reuseaddr, true}]
    ),
    try
        configure(Environment),
        ?assertMatch({error, _}, application:ensure_all_started(opendsc)),
        ?assertNot(filelib:is_regular(maps:get(last_known_good, Fixture))),
        ?assertEqual(undefined, whereis(opendsc_config))
    after
        ok = gen_tcp:close(Occupied)
    end;
child_case(bootstrap_missing_state, Fixture) ->
    {Environment, _} = template(Fixture, maps:get(ports, Fixture)),
    configure(maps:remove(config_state_dir, Environment)),
    ok = application:unset_env(opendsc, config_state_dir),
    ?assertMatch({error, _}, application:ensure_all_started(opendsc)),
    ?assertEqual(undefined, whereis(opendsc_config));
child_case(bootstrap_invalid_state, Fixture) ->
    {Environment, _} = template(Fixture, maps:get(ports, Fixture)),
    configure(Environment#{config_state_dir => "relative/not-private"}),
    ?assertMatch({error, _}, application:ensure_all_started(opendsc)),
    ?assertEqual(undefined, whereis(opendsc_config));
child_case(schema1_fresh_restart, Fixture) ->
    Ports = maps:get(ports, Fixture),
    Seed0 = schema1_startup_seed(Ports),
    [InboundSeed, OutboundSeed, FixedSeed] = maps:get(<<"peers">>, Seed0),
    Seed = Seed0#{
        <<"peers">> => [
            InboundSeed,
            OutboundSeed#{<<"validation_mode">> => <<"non_strict">>},
            FixedSeed
        ]
    },
    ok = opendsc_config_test_support:write_document(Fixture, Seed),
    Environment = maps:without([tcp_listeners, sctp_listeners], runtime_environment(Fixture)),
    start(Environment, Fixture),
    #{version := Version, operational := Operational} = snapshot(),
    ?assertMatch(
        #{
            schema_version := 1,
            peers := [
                #{direction := inbound, local_port := _},
                #{direction := outbound, local_port := 0},
                #{direction := outbound, local_port := _}
            ]
        },
        Operational
    ),
    [Inbound, _, Fixed] = maps:get(peers, Operational),
    [_, Outbound, _] = maps:get(peers, Operational),
    ?assertEqual(non_strict, maps:get(validation_mode, Outbound)),
    ?assertEqual(maps:get(b, Ports), maps:get(local_port, Inbound)),
    ?assertEqual(maps:get(c, Ports), maps:get(local_port, Fixed)),
    with_peer(maps:get(b, Ports), in, fun(_) -> ok end),
    {ok, History} = opendsc_config:history(),
    Primary = bytes(maps:get(diameter_file, Fixture)),
    [StoredOutbound] = [
        Peer
     || Peer <- maps:get(<<"peers">>, json:decode(Primary)),
        maps:get(<<"id">>, Peer) =:= <<"out-ephemeral">>
    ],
    ?assertEqual(<<"non_strict">>, maps:get(<<"validation_mode">>, StoredOutbound)),
    Lkg = bytes(maps:get(last_known_good, Fixture)),
    ok = application:stop(opendsc),
    start(Environment, Fixture),
    ?assertMatch(#{version := Version, operational := Operational}, snapshot()),
    [_, RestartedOutbound, _] = maps:get(peers, maps:get(operational, snapshot())),
    ?assertEqual(non_strict, maps:get(validation_mode, RestartedOutbound)),
    ?assertEqual({ok, History}, opendsc_config:history()),
    ?assertEqual(Primary, bytes(maps:get(diameter_file, Fixture))),
    ?assertEqual(Lkg, bytes(maps:get(last_known_good, Fixture))),
    with_peer(maps:get(b, Ports), in, fun(_) -> ok end),
    ok = application:stop(opendsc);
child_case(peer_validation_mode_apply_rollback, Fixture) ->
    Ports = maps:get(ports, Fixture),
    Seed = schema1_startup_seed(Ports),
    Write = fun(_, _, _) -> ok end,
    {Token, _, AuthenticatedSeed, Version, _Before} =
        seeded_audit_fixture(Fixture, Seed, Write),
    [Inbound, Outbound, Fixed] = maps:get(<<"peers">>, AuthenticatedSeed),
    Candidate = AuthenticatedSeed#{
        <<"peers">> := [
            Inbound#{<<"validation_mode">> => <<"non_strict">>},
            Outbound,
            Fixed
        ]
    },
    {ok, #{version := ChangedVersion, outcome := applied, persisted := true}} =
        opendsc_config:command(Token, {apply, Version, Candidate}),
    {ok, Applied} = opendsc_config:snapshot(),
    [AppliedInbound, _, _] = maps:get(peers, maps:get(operational, Applied)),
    ?assertEqual(non_strict, maps:get(validation_mode, AppliedInbound)),
    {ok, Exported} = opendsc_config:export(ChangedVersion),
    [ExportedInbound | _] = maps:get(<<"peers">>, json:decode(Exported)),
    ?assertEqual(<<"non_strict">>, maps:get(<<"validation_mode">>, ExportedInbound)),
    {ok, #{version := StrictVersion, rollback_source := Version, persisted := true}} =
        opendsc_config:command(Token, {rollback, ChangedVersion, Version}),
    {ok, Strict} = opendsc_config:snapshot(),
    [StrictInbound | _] = maps:get(peers, maps:get(operational, Strict)),
    ?assertEqual(strict, maps:get(validation_mode, StrictInbound)),
    {ok, #{version := RestoredVersion, rollback_source := ChangedVersion, persisted := true}} =
        opendsc_config:command(Token, {rollback, StrictVersion, ChangedVersion}),
    {ok, Restored} = opendsc_config:snapshot(),
    [RestoredInbound | _] = maps:get(peers, maps:get(operational, Restored)),
    ?assertEqual(non_strict, maps:get(validation_mode, RestoredInbound)),
    Environment = maps:without([tcp_listeners, sctp_listeners], runtime_environment(Fixture)),
    ok = application:stop(opendsc),
    start(Environment, Fixture),
    {ok, Restarted} = opendsc_config:snapshot(),
    ?assertEqual(RestoredVersion, maps:get(version, Restarted)),
    [RestartedInbound | _] = maps:get(peers, maps:get(operational, Restarted)),
    ?assertEqual(non_strict, maps:get(validation_mode, RestartedInbound)),
    ok = application:stop(opendsc);
child_case(schema1_recovery_preserves_artifacts, Fixture) ->
    Ports = maps:get(ports, Fixture),
    Seed = schema1_startup_seed(Ports),
    ok = opendsc_config_test_support:write_document(Fixture, Seed),
    Environment = maps:without([tcp_listeners, sctp_listeners], runtime_environment(Fixture)),
    start(Environment, Fixture),
    Before = maps:with([version, operational], snapshot()),
    Primary = bytes(maps:get(diameter_file, Fixture)),
    Recovery = bytes(maps:get(last_known_good, Fixture)),
    {ok, History} = opendsc_config:history(),
    ok = application:stop(opendsc),
    Broken = <<"synthetic corrupted schema-1 primary">>,
    ok = file:write_file(maps:get(diameter_file, Fixture), Broken),
    start(Environment, Fixture),
    ?assertEqual(Before, maps:with([version, operational], snapshot())),
    ?assertMatch({ok, #{source := last_known_good}}, opendsc_config:status()),
    ?assertEqual({ok, History}, opendsc_config:history()),
    with_peer(maps:get(b, Ports), in, fun(_) -> ok end),
    ?assertEqual(Broken, bytes(maps:get(diameter_file, Fixture))),
    ?assertEqual(Recovery, bytes(maps:get(last_known_good, Fixture))),
    ok = application:stop(opendsc),
    DamagedPrimary = corrupt_document_digest(Primary),
    ok = file:write_file(maps:get(diameter_file, Fixture), DamagedPrimary),
    start(Environment, Fixture),
    ?assertEqual(Before, maps:with([version, operational], snapshot())),
    ?assertMatch({ok, #{source := last_known_good}}, opendsc_config:status()),
    ?assertEqual(DamagedPrimary, bytes(maps:get(diameter_file, Fixture))),
    ?assertEqual(Recovery, bytes(maps:get(last_known_good, Fixture))),
    ok = application:stop(opendsc),
    DamagedRecovery = corrupt_document_digest(Recovery),
    ok = file:write_file(maps:get(last_known_good, Fixture), DamagedRecovery),
    configure(Environment),
    ?assertMatch({error, _}, application:ensure_all_started(opendsc)),
    ?assertEqual(DamagedPrimary, bytes(maps:get(diameter_file, Fixture))),
    ?assertEqual(DamagedRecovery, bytes(maps:get(last_known_good, Fixture))),
    RecoveryDocument = json:decode(Recovery),
    [First | Rest] = maps:get(<<"peers">>, RecoveryDocument),
    OldPeer = (maps:without(
        [<<"diameter_host">>, <<"diameter_realm">>, <<"local_port">>], First
    ))#{
        <<"origin_host">> => <<"in.example.net">>,
        <<"origin_realm">> => <<"example.net">>,
        <<"listener_id">> => <<"old">>
    },
    Unsupported = [
        reseal_document(RecoveryDocument#{<<"schema_version">> => 6}),
        reseal_document(RecoveryDocument#{<<"peers">> => [OldPeer | Rest]})
    ],
    lists:foreach(
        fun(Invalid) ->
            ok = file:write_file(maps:get(last_known_good, Fixture), Invalid),
            ?assertMatch({error, _}, application:ensure_all_started(opendsc)),
            ?assertEqual(DamagedPrimary, bytes(maps:get(diameter_file, Fixture))),
            ?assertEqual(Invalid, bytes(maps:get(last_known_good, Fixture)))
        end,
        Unsupported
    );
child_case(schema1_distinct_version_recovery, Fixture) ->
    Ports = maps:get(ports, Fixture),
    Seed = opendsc_config_test_support:seed_global(
        schema1_startup_seed(Ports), runtime_environment(Fixture)
    ),
    [Inbound | Outbound] = maps:get(<<"peers">>, Seed),
    Seeds = [
        Seed#{<<"peers">> => [Inbound#{<<"local_port">> => Port} | Outbound]}
     || Port <- [maps:get(b, Ports), maps:get(c, Ports), maps:get(d, Ports)]
    ],
    Documents = [
        begin
            {ok, Operational, _} = opendsc_config_schema:decode(Document, #{}),
            {ok, Stored} = opendsc_config_store:document(Version, Operational),
            Stored
        end
     || {Version, Document} <- lists:zip([1, 2, 3], Seeds)
    ],
    [One, Two, Three] = Documents,
    ok = opendsc_config_test_support:write_document(Fixture, Seed),
    {ok, Store0} = opendsc_config_store:prepare(Fixture#{release_root => code:lib_dir(opendsc)}),
    {ok, Store1} = opendsc_config_store:publish(Store0, Three, [Three, Two, One]),
    {ok, _} = opendsc_config_store:promote(Store1, One),
    VersionDir = filename:join(maps:get(config_state_dir, Fixture), "versions"),
    VersionPaths = [filename:join(VersionDir, integer_to_list(V) ++ ".json") || V <- [1, 2, 3]],
    VersionBytes = [bytes(Path) || Path <- VersionPaths],
    Recovery = bytes(maps:get(last_known_good, Fixture)),
    Primary = bytes(maps:get(diameter_file, Fixture)),
    Broken = corrupt_document_digest(Primary),
    ok = file:write_file(maps:get(diameter_file, Fixture), Broken),
    Environment = maps:without([tcp_listeners, sctp_listeners], runtime_environment(Fixture)),
    start(Environment, Fixture),
    ?assertMatch(#{version := 1}, snapshot()),
    ?assertMatch(
        {ok, #{source := last_known_good, high_water_version := 3}}, opendsc_config:status()
    ),
    with_peer(maps:get(b, Ports), in, fun(_) -> ok end),
    ?assertEqual(Broken, bytes(maps:get(diameter_file, Fixture))),
    ?assertEqual(Recovery, bytes(maps:get(last_known_good, Fixture))),
    ?assertEqual(VersionBytes, [bytes(Path) || Path <- VersionPaths]),
    ok = application:stop(opendsc),
    ok = file:write_file(maps:get(diameter_file, Fixture), Primary),
    start(Environment, Fixture),
    ?assertMatch(#{version := 3}, snapshot()),
    ?assertMatch({ok, #{source := primary, high_water_version := 3}}, opendsc_config:status()),
    await(fun() -> recovery_version(Fixture) =:= 3 end),
    with_peer(maps:get(d, Ports), in, fun(_) -> ok end),
    ?assertEqual(Primary, bytes(maps:get(diameter_file, Fixture))),
    ?assertEqual(Three, json:decode(bytes(maps:get(last_known_good, Fixture)))),
    ?assertEqual(VersionBytes, [bytes(Path) || Path <- VersionPaths]),
    ok = application:stop(opendsc);
child_case(schema1_rejects_old_inputs, Fixture) ->
    Seed = schema1_startup_seed(maps:get(ports, Fixture)),
    [First | Rest] = maps:get(<<"peers">>, Seed),
    OldPeer = (maps:without(
        [<<"diameter_host">>, <<"diameter_realm">>, <<"local_port">>], First
    ))#{
        <<"origin_host">> => <<"in.example.net">>,
        <<"origin_realm">> => <<"example.net">>,
        <<"listener_id">> => <<"old">>
    },
    Invalid = [
        maps:remove(<<"schema_version">>, Seed),
        Seed#{<<"schema_version">> => 6},
        Seed#{<<"peers">> => [OldPeer | Rest]}
    ],
    Environment = maps:without([tcp_listeners, sctp_listeners], runtime_environment(Fixture)),
    configure(Environment),
    ?assertMatch({ok, _, _}, opendsc_config_schema:decode(Seed, #{})),
    lists:foreach(
        fun(Document) ->
            ?assertMatch({error, _}, opendsc_config_schema:decode(Document, #{})),
            ok = opendsc_config_test_support:write_document(Fixture, Document),
            Original = bytes(maps:get(diameter_file, Fixture)),
            ?assertMatch({error, _}, application:ensure_all_started(opendsc)),
            ?assertEqual(Original, bytes(maps:get(diameter_file, Fixture))),
            ?assertNot(filelib:is_regular(maps:get(last_known_good, Fixture)))
        end,
        Invalid
    );
child_case(schema1_seed_does_not_replace_existing_state, Fixture) ->
    Seed = opendsc_config_test_support:seed_global(
        schema1_startup_seed(maps:get(ports, Fixture)), runtime_environment(Fixture)
    ),
    ok = opendsc_config_test_support:write_document(Fixture, Seed),
    Primary = bytes(maps:get(diameter_file, Fixture)),
    Versions = filename:join(maps:get(config_state_dir, Fixture), "versions"),
    ok = file:make_dir(Versions),
    ok = file:change_mode(Versions, 8#700),
    Existing = filename:join(Versions, "1.json"),
    ok = write_private(Existing, <<"invalid retained version">>),
    Environment = maps:without([tcp_listeners, sctp_listeners], runtime_environment(Fixture)),
    configure(Environment),
    {error, Failure} = application:ensure_all_started(opendsc),
    ?assertNotEqual(
        nomatch,
        binary:match(
            iolist_to_binary(io_lib:format("~p", [Failure])), <<"existing_configuration_state">>
        )
    ),
    ?assertEqual(Primary, bytes(maps:get(diameter_file, Fixture))),
    ?assertEqual(<<"invalid retained version">>, bytes(Existing)),
    ?assertNot(filelib:is_regular(maps:get(last_known_good, Fixture)));
child_case(schema1_mutations_require_audit, Fixture) ->
    Seed = schema1_startup_seed(maps:get(ports, Fixture)),
    ok = opendsc_config_test_support:write_document(Fixture, Seed),
    Environment = maps:without([tcp_listeners, sctp_listeners], runtime_environment(Fixture)),
    start(Environment, Fixture),
    #{version := Version} = Before = snapshot(),
    Primary = bytes(maps:get(diameter_file, Fixture)),
    Actor = #{user_id => <<"forged">>, role => administrator},
    ?assertEqual(
        {error, authentication_failed}, opendsc_config:authenticate(binary:copy(<<"a">>, 43))
    ),
    ?assertEqual({error, audit_unavailable}, opendsc_config:apply(Version, Seed)),
    ?assertEqual(
        {error, audit_unavailable}, opendsc_config:provision_administrator(Version, <<"admin">>)
    ),
    ?assertEqual(
        {error, audit_unavailable},
        opendsc_config:update(Version, {set_peer_enabled, <<"in">>, false}, Actor)
    ),
    ?assertEqual({error, audit_unavailable}, opendsc_config:rollback(Version, Version)),
    ?assertEqual({error, audit_unavailable}, opendsc_config:rollback(Version, Version, Actor)),
    ?assertEqual(Before, snapshot()),
    ?assertEqual(Primary, bytes(maps:get(diameter_file, Fixture))),
    ok = application:stop(opendsc);
child_case(seeded_administrator_authenticates, Fixture) ->
    Token = base64:encode(crypto:strong_rand_bytes(32), #{mode => urlsafe, padding => false}),
    Digest = binary:encode_hex(crypto:hash(sha256, Token), lowercase),
    User = #{
        <<"user_id">> => <<"admin">>,
        <<"role">> => <<"administrator">>,
        <<"enabled">> => true,
        <<"tokens">> => [
            #{<<"token_id">> => <<"seed">>, <<"token_digest">> => Digest, <<"created_at">> => 1}
        ]
    },
    Seed = (schema1_startup_seed(maps:get(ports, Fixture)))#{<<"management_users">> => [User]},
    ?assertMatch(
        {error, _},
        opendsc_config_schema:decode(
            Seed#{<<"management_users">> => [User#{<<"enabled">> => false}]}, #{}
        )
    ),
    ok = opendsc_config_test_support:write_document(Fixture, Seed),
    Environment = maps:without([tcp_listeners, sctp_listeners], runtime_environment(Fixture)),
    start(Environment, Fixture),
    #{version := Version} = snapshot(),
    ?assertMatch(
        {ok, #{version := Version, provisioned := true}}, opendsc_config:management_status()
    ),
    {ok, Actor} = opendsc_config:authenticate(Token),
    ?assertMatch(#{user_id := <<"admin">>, token_id := <<"seed">>, role := administrator}, Actor),
    ?assertEqual(undefined, whereis(opendsc_audit)),
    Before = snapshot(),
    Ref = listener_ref(maps:get(ports, Fixture), b),
    Primary = bytes(maps:get(diameter_file, Fixture)),
    ?assertEqual(
        {error, audit_unavailable},
        opendsc_config:update(Version, {set_peer_enabled, <<"in">>, false}, Actor)
    ),
    ?assertEqual(
        {error, audit_unavailable},
        opendsc_config:update(Version, {revoke_token, <<"seed">>}, Actor)
    ),
    ?assertEqual(
        {error, audit_unavailable},
        gen_server:call(opendsc_config, {apply, Version, Seed})
    ),
    ?assertEqual(
        {error, audit_unavailable},
        gen_server:call(opendsc_config, {update, Version, {revoke_token, <<"seed">>}, Actor})
    ),
    ?assertEqual({error, audit_unavailable}, opendsc_config:rollback(Version, Version, Actor)),
    ?assertEqual(Before, snapshot()),
    ?assertEqual(Ref, listener_ref(maps:get(ports, Fixture), b)),
    ?assertEqual(Primary, bytes(maps:get(diameter_file, Fixture))),
    ?assertEqual(nomatch, binary:match(bytes(maps:get(diameter_file, Fixture)), Token)),
    ok = application:stop(opendsc),
    start(Environment, Fixture),
    ?assertMatch({ok, #{user_id := <<"admin">>}}, opendsc_config:authenticate(Token)),
    ok = application:stop(opendsc);
child_case(audit_owner_does_not_authorize_direct_mutation, Fixture) ->
    Token = base64:encode(crypto:strong_rand_bytes(32), #{mode => urlsafe, padding => false}),
    Digest = binary:encode_hex(crypto:hash(sha256, Token), lowercase),
    User = #{
        <<"user_id">> => <<"admin">>,
        <<"role">> => <<"administrator">>,
        <<"enabled">> => true,
        <<"tokens">> => [
            #{<<"token_id">> => <<"seed">>, <<"token_digest">> => Digest, <<"created_at">> => 1}
        ]
    },
    Seed = (schema1_startup_seed(maps:get(ports, Fixture)))#{<<"management_users">> => [User]},
    ok = opendsc_config_test_support:write_document(Fixture, Seed),
    Environment = maps:without([tcp_listeners, sctp_listeners], runtime_environment(Fixture)),
    start(Environment, Fixture),
    #{version := Version} = Before = snapshot(),
    {ok, Actor} = opendsc_config:authenticate(Token),
    Ref = listener_ref(maps:get(ports, Fixture), b),
    Primary = bytes(maps:get(diameter_file, Fixture)),
    AuditChild = #{
        id => audit,
        start =>
            {opendsc_audit, start_link, [
                #{
                    write => fun(_, _, _) -> ok end,
                    recover => fun(_) -> {ok, []} end,
                    sequence => opendsc_audit:sequence_test()
                }
            ]},
        restart => temporary,
        type => worker,
        modules => [opendsc_audit]
    },
    {ok, Audit} = supervisor:start_child(opendsc_audit_sup, AuditChild),
    ?assertEqual(Audit, whereis(opendsc_audit)),
    Operation = {set_peer_enabled, <<"in">>, false},
    ?assertMatch({error, _}, opendsc_config:apply(Version, Seed)),
    ?assertMatch({error, _}, opendsc_config:update(Version, Operation, Actor)),
    ?assertMatch({error, _}, opendsc_config:rollback(Version, Version, Actor)),
    ?assertMatch({error, _}, gen_server:call(opendsc_config, {apply, Version, Seed})),
    ?assertMatch({error, _}, gen_server:call(opendsc_config, {update, Version, Operation, Actor})),
    Context = #{
        actor_id => <<"admin">>,
        actor_role => administrator,
        operation => <<"setPeerAdministrativeState">>,
        target => <<"peer:in">>,
        source => <<"local">>,
        version => Version
    },
    ?assertMatch(
        {audited, {error, _}, _},
        opendsc_audit:execute(
            Context,
            fun() ->
                {opendsc_config:update(Version, Operation, Actor), denied, Version}
            end,
            1000
        )
    ),
    ?assertEqual(Before, snapshot()),
    ?assertEqual(Ref, listener_ref(maps:get(ports, Fixture), b)),
    ?assertEqual(Primary, bytes(maps:get(diameter_file, Fixture))),
    ok = application:stop(opendsc);
child_case(local_apply_requires_synchronized_audit, Fixture) ->
    Token = base64:encode(crypto:strong_rand_bytes(32), #{mode => urlsafe, padding => false}),
    Digest = binary:encode_hex(crypto:hash(sha256, Token), lowercase),
    User = #{
        <<"user_id">> => <<"admin">>,
        <<"role">> => <<"administrator">>,
        <<"enabled">> => true,
        <<"tokens">> => [
            #{<<"token_id">> => <<"seed">>, <<"token_digest">> => Digest, <<"created_at">> => 1}
        ]
    },
    Seed = (schema1_startup_seed(maps:get(ports, Fixture)))#{<<"management_users">> => [User]},
    ok = opendsc_config_test_support:write_document(Fixture, Seed),
    Environment = maps:without([tcp_listeners, sctp_listeners], runtime_environment(Fixture)),
    start(Environment, Fixture),
    #{version := Version} = Before = snapshot(),
    Parent = self(),
    Write = fun(Name, Fields, _) ->
        {ok, Current} = opendsc_config:status(),
        Parent ! {audit_write, Name, Fields, Current},
        ok
    end,
    AuditChild = #{
        id => audit,
        start =>
            {opendsc_audit, start_link, [
                #{
                    write => Write,
                    recover => fun(_) -> {ok, []} end,
                    sequence => opendsc_audit:sequence_test()
                }
            ]},
        restart => temporary,
        type => worker,
        modules => [opendsc_audit]
    },
    {ok, _} = supervisor:start_child(opendsc_audit_sup, AuditChild),
    ?assert(erlang:function_exported(opendsc_config, command, 2)),
    ?assertMatch(
        {ok, #{outcome := applied, version := New}} when New =:= Version + 1,
        opendsc_config:command(Token, {apply, Version, Seed})
    ),
    Intent =
        receive
            {audit_write, <<"audit.intent">>, IntentFields, IntentStatus} ->
                ?assertEqual(Version, maps:get(active_version, IntentStatus)),
                IntentFields
        after 1000 -> error(missing_audit_intent)
        end,
    Outcome =
        receive
            {audit_write, <<"audit.outcome">>, OutcomeFields, OutcomeStatus} ->
                ?assertEqual(Version + 1, maps:get(active_version, OutcomeStatus)),
                OutcomeFields
        after 1000 -> error(missing_audit_outcome)
        end,
    ?assertMatch(
        #{actor_id := <<"admin">>, actor_role := administrator, source := <<"local">>},
        Intent
    ),
    ?assertEqual(maps:get(operation_id, Intent), maps:get(operation_id, Outcome)),
    ?assert(maps:get(sequence, Outcome) > maps:get(sequence, Intent)),
    ?assertEqual(nomatch, binary:match(term_to_binary([Intent, Outcome]), Token)),
    ?assertEqual(nomatch, binary:match(term_to_binary([Intent, Outcome]), Digest)),
    ?assertNotEqual(Before, snapshot()),
    ok = application:stop(opendsc);
child_case(local_credential_change_preserves_final_administrator, Fixture) ->
    Token = base64:encode(crypto:strong_rand_bytes(32), #{mode => urlsafe, padding => false}),
    Digest = binary:encode_hex(crypto:hash(sha256, Token), lowercase),
    User = #{
        <<"user_id">> => <<"admin">>,
        <<"role">> => <<"administrator">>,
        <<"enabled">> => true,
        <<"tokens">> => [
            #{<<"token_id">> => <<"seed">>, <<"token_digest">> => Digest, <<"created_at">> => 1}
        ]
    },
    Seed = (schema1_startup_seed(maps:get(ports, Fixture)))#{<<"management_users">> => [User]},
    ok = opendsc_config_test_support:write_document(Fixture, Seed),
    Environment = maps:without([tcp_listeners, sctp_listeners], runtime_environment(Fixture)),
    start(Environment, Fixture),
    #{version := Version} = Before = snapshot(),
    Primary = bytes(maps:get(diameter_file, Fixture)),
    Parent = self(),
    AuditChild = #{
        id => audit,
        start =>
            {opendsc_audit, start_link, [
                #{
                    write => fun(Name, Fields, _) ->
                        Parent ! {audit_write, Name, Fields},
                        ok
                    end,
                    recover => fun(_) -> {ok, []} end,
                    sequence => opendsc_audit:sequence_test()
                }
            ]},
        restart => temporary,
        type => worker,
        modules => [opendsc_audit]
    },
    {ok, _} = supervisor:start_child(opendsc_audit_sup, AuditChild),
    ?assert(erlang:function_exported(opendsc_config, command, 2)),
    Rejected = opendsc_config:command(
        Token, {update, Version, {revoke_token, <<"seed">>}}
    ),
    {error, #{
        reason := #{reasons := [#{reason := administrator_required}]},
        operation_id := OperationId
    }} = Rejected,
    ?assert(is_binary(OperationId)),
    Intent =
        receive
            {audit_write, <<"audit.intent">>, IntentFields} -> IntentFields
        after 1000 -> error(missing_audit_intent)
        end,
    Outcome =
        receive
            {audit_write, <<"audit.outcome">>, OutcomeFields} -> OutcomeFields
        after 1000 -> error(missing_audit_outcome)
        end,
    ?assertMatch(#{actor_id := <<"admin">>, actor_role := administrator}, Intent),
    ?assert(lists:member(maps:get(result, Outcome), [failed, denied])),
    ?assertEqual(OperationId, maps:get(operation_id, Intent)),
    ?assertEqual(maps:get(operation_id, Intent), maps:get(operation_id, Outcome)),
    ?assertEqual(nomatch, binary:match(term_to_binary([Intent, Outcome]), Token)),
    ?assertEqual(nomatch, binary:match(term_to_binary([Intent, Outcome]), Digest)),
    ?assertEqual(Before, snapshot()),
    ?assertEqual(Primary, bytes(maps:get(diameter_file, Fixture))),
    ?assertMatch({ok, #{user_id := <<"admin">>}}, opendsc_config:authenticate(Token)),
    ok = application:stop(opendsc);
child_case(local_invalid_credential_is_audited, Fixture) ->
    Parent = self(),
    Write = fun(Name, Fields, _) ->
        Parent ! {audit_write, Name, Fields},
        ok
    end,
    {Token, Digest, Seed, Version, Before} = seeded_audit_fixture(Fixture, Write),
    Invalid = base64:encode(crypto:strong_rand_bytes(32), #{mode => urlsafe, padding => false}),
    ?assert(erlang:function_exported(opendsc_config, command, 2)),
    ?assertMatch({error, _}, opendsc_config:command(Invalid, {apply, Version, Seed})),
    Intent =
        receive
            {audit_write, <<"audit.intent">>, IntentFields} -> IntentFields
        after 1000 -> error(missing_authentication_failure_audit)
        end,
    Outcome =
        receive
            {audit_write, <<"audit.outcome">>, OutcomeFields} -> OutcomeFields
        after 1000 -> error(missing_authentication_failure_outcome)
        end,
    ?assertMatch(#{actor_id := null, actor_role := null}, Intent),
    ?assertEqual(denied, maps:get(result, Outcome)),
    ?assertEqual(maps:get(operation_id, Intent), maps:get(operation_id, Outcome)),
    Audit = term_to_binary([Intent, Outcome]),
    ?assertEqual(nomatch, binary:match(Audit, Invalid)),
    ?assertEqual(nomatch, binary:match(Audit, Token)),
    ?assertEqual(nomatch, binary:match(Audit, Digest)),
    ?assertEqual(Before, snapshot()),
    ok = application:stop(opendsc);
child_case(local_failed_intent_has_no_effect, Fixture) ->
    Parent = self(),
    Write = fun(Name, Fields, _) ->
        Parent ! {audit_write, Name, Fields},
        {error, audit_failure}
    end,
    {Token, _Digest, Seed, Version, Before} = seeded_audit_fixture(Fixture, Write),
    Ref = listener_ref(maps:get(ports, Fixture), b),
    Primary = bytes(maps:get(diameter_file, Fixture)),
    ?assert(erlang:function_exported(opendsc_config, command, 2)),
    ?assertMatch({error, _}, opendsc_config:command(Token, {apply, Version, Seed})),
    receive
        {audit_write, <<"audit.intent">>, _} -> ok
    after 1000 -> error(missing_audit_intent)
    end,
    ?assertEqual(Before, snapshot()),
    ?assertEqual(Ref, listener_ref(maps:get(ports, Fixture), b)),
    ?assertEqual(Primary, bytes(maps:get(diameter_file, Fixture))),
    ok = application:stop(opendsc);
child_case(local_failed_outcome_is_uncertain, Fixture) ->
    Parent = self(),
    Write = fun(Name, Fields, _) ->
        Parent ! {audit_write, Name, Fields},
        case Name of
            <<"audit.outcome">> -> {error, audit_failure};
            _ -> ok
        end
    end,
    {Token, _Digest, Seed, Version, _Before} = seeded_audit_fixture(Fixture, Write),
    ?assert(erlang:function_exported(opendsc_config, command, 2)),
    Reply = opendsc_config:command(Token, {apply, Version, Seed}),
    ?assert(
        case Reply of
            {error, #{reason := uncertain}} -> true;
            {error, #{outcome := uncertain}} -> true;
            _ -> false
        end
    ),
    receive
        {audit_write, <<"audit.intent">>, _} -> ok
    after 1000 -> error(missing_audit_intent)
    end,
    receive
        {audit_write, <<"audit.outcome">>, _} -> ok
    after 1000 -> error(missing_audit_outcome)
    end,
    ?assertMatch(#{version := New} when New =:= Version + 1, snapshot()),
    ok = application:stop(opendsc);
child_case(schema1_service_replacement_preserves_relay, Fixture) ->
    Ports = maps:get(ports, Fixture),
    [Template | _] = maps:get(<<"peers">>, schema1_startup_seed(Ports)),
    Peers = [
        Template#{
            <<"id">> => atom_to_binary(Id),
            <<"diameter_host">> => <<(atom_to_binary(Id))/binary, ".example.net">>,
            <<"local_port">> => maps:get(Id, Ports)
        }
     || Id <- [a, b, c]
    ],
    Seed = #{
        <<"schema_version">> => 1,
        <<"peers">> => Peers,
        <<"partners">> => [screening_partner(Id) || Id <- [a, b, c]],
        <<"routes">> => [
            #{<<"realm">> => <<"target.example.net">>, <<"peer_id">> => <<"b">>}
        ]
    },
    ok = opendsc_config_test_support:write_document(Fixture, Seed),
    Environment = maps:without([tcp_listeners, sctp_listeners], runtime_environment(Fixture)),
    start(Environment, Fixture),
    Before = snapshot(),
    [PeerC] = [
        Peer
     || #{id := <<"c">>} = Peer <- maps:get(peers, maps:get(operational, Before))
    ],
    Revision = maps:get(<<"c">>, maps:get(peer_revisions, Before)),
    with_peer(maps:get(a, Ports), a, fun(A) ->
        with_peer(maps:get(b, Ports), b, fun(B) ->
            relay(A, B),
            RefB = listener_ref(Ports, b),
            Deadline = now_ms() + 5000,
            {ok, [_]} = opendsc_service:remove_peer(<<"c">>, Deadline),
            relay(A, B),
            {ok, _} = opendsc_service:add_peer(
                PeerC#{local_port => maps:get(d, Ports)}, Revision, make_ref(), Deadline
            ),
            ?assertEqual(RefB, listener_ref(Ports, b)),
            ?assertEqual(Before, snapshot()),
            relay(A, B)
        end)
    end),
    ok = application:stop(opendsc);
child_case(diameter_timer_profile_warm_fanout, Fixture) ->
    Ports = maps:get(ports, Fixture),
    Seed0 = schema1_two_peer_seed(Ports),
    [PeerA0, PeerB0] = maps:get(<<"peers">>, Seed0),
    SctpPeer = (maps:without([<<"address">>, <<"local_address">>], PeerA0))#{
        <<"id">> => <<"c">>,
        <<"diameter_host">> => <<"c.example.net">>,
        <<"transport">> => <<"sctp">>,
        <<"addresses">> => [<<"127.0.0.1">>],
        <<"local_addresses">> => [<<"127.0.0.1">>],
        <<"local_port">> => maps:get(c, Ports),
        <<"sctp_parameters">> => <<"stable">>
    },
    SeedWithSctpPeer = Seed0#{
        <<"peers">> := [PeerA0, PeerB0, SctpPeer],
        <<"partners">> := maps:get(<<"partners">>, Seed0) ++ [screening_partner(c)]
    },
    SeedWithUnrelatedTimers = SeedWithSctpPeer#{
        <<"peers">> := [
            PeerA0#{<<"diameter_timer_set">> => <<"edge">>},
            PeerB0#{<<"diameter_timer_set">> => <<"edge">>},
            SctpPeer
        ],
        <<"diameter_timer_sets">> => #{<<"edge">> => #{<<"tc_ms">> => 30000}},
        <<"routes">> => [
            Route#{<<"timeout_ms">> => 1750}
         || Route <- maps:get(<<"routes">>, SeedWithSctpPeer)
        ],
        <<"sctp_parameter_sets">> => #{
            <<"stable">> => #{
                <<"heartbeat_ms">> => 7000,
                <<"path_max_retrans">> => 5,
                <<"assoc_max_retrans">> => 10,
                <<"rto_initial_ms">> => 3000,
                <<"rto_min_ms">> => 1000,
                <<"rto_max_ms">> => 60000,
                <<"sack_delay_ms">> => 200
            }
        }
    },
    Write = fun(_, _, _) -> ok end,
    {Token, _, Seed, Version, _Before} =
        seeded_audit_fixture(Fixture, SeedWithUnrelatedTimers, Write),
    Candidate = Seed#{
        <<"diameter_timer_sets">> => #{
            <<"edge">> => #{
                <<"tc_ms">> => 45000,
                <<"tw_ms">> => 6000,
                <<"capx_timeout_ms">> => 1300,
                <<"dpa_timeout_ms">> => 350
            }
        }
    },
    Parent = self(),
    ok = opendsc_config:test_hook(fun
        ({before_action, Index}, #{direction := forward, action := #{intent := Intent}}) ->
            Parent ! {timer_warm_action, Index, Intent},
            continue;
        (_, _) ->
            continue
    end),
    try
        with_sctp_connection(maps:get(c, Ports), c, fun(SctpSocket, SctpAssoc) ->
            AssociationUp = await_timer_event(
                <<"inbound">>,
                <<"c">>,
                <<"diameter.sctp.association_up">>,
                now_ms() + 5000
            ),
            Details = maps:get(<<"details">>, AssociationUp),
            ?assertEqual(<<"stable">>, maps:get(<<"sctp_parameter_set">>, Details)),
            ?assertEqual(7000, maps:get(<<"heartbeat_ms">>, Details)),
            ?assertEqual(3000, maps:get(<<"rto_initial_ms">>, Details)),
            ?assertEqual(1000, maps:get(<<"rto_min_ms">>, Details)),
            ?assertEqual(60000, maps:get(<<"rto_max_ms">>, Details)),
            SctpOptionsBefore = sctp_listener_options(maps:get(c, Ports)),
            with_peer(maps:get(a, Ports), a, fun(A) ->
                with_peer(maps:get(b, Ports), b, fun(B) ->
                    relay(A, B),
                    ?assertMatch(
                        {ok, #{outcome := applied, version := New}} when New =:= Version + 1,
                        opendsc_config:command(Token, {apply, Version, Candidate})
                    )
                end)
            end),
            ?assertEqual(SctpOptionsBefore, sctp_listener_options(maps:get(c, Ports))),
            sctp_watchdog(SctpSocket, SctpAssoc),
            ?assertEqual(
                [],
                [
                    Event
                 || Event <- logs(),
                    lists:member(
                        maps:get(<<"event">>, Event, undefined),
                        [
                            <<"diameter.sctp.association_up">>,
                            <<"diameter.sctp.association_down">>
                        ]
                    ),
                    opendsc_log_test_helpers:field(Event, <<"peer_id">>) =:= <<"c">>
                ]
            )
        end),
        Actions =
            [
                receive
                    {timer_warm_action, Index, Intent} -> {Index, Intent}
                after 1000 ->
                    error({missing_timer_warm_action, Index})
                end
             || Index <- lists:seq(1, 4)
            ],
        ?assert(
            lists:any(
                fun
                    ({_, {remove, <<"a">>, _, _}}) -> true;
                    (_) -> false
                end,
                Actions
            )
        ),
        ?assert(
            lists:any(
                fun
                    ({_, {remove, <<"b">>, _, _}}) -> true;
                    (_) -> false
                end,
                Actions
            )
        ),
        ?assert(
            lists:any(
                fun
                    ({_, {add, #{id := <<"a">>}, _}}) -> true;
                    (_) -> false
                end,
                Actions
            )
        ),
        ?assert(
            lists:any(
                fun
                    ({_, {add, #{id := <<"b">>}, _}}) -> true;
                    (_) -> false
                end,
                Actions
            )
        ),
        ?assertEqual(
            {45000, 6000, 1300, 350, {opendsc_diameter_cb, disconnect, [350]}},
            timer_profile_options(listen, port, maps:get(a, Ports))
        ),
        ?assertEqual(
            {45000, 6000, 1300, 350, {opendsc_diameter_cb, disconnect, [350]}},
            timer_profile_options(listen, port, maps:get(b, Ports))
        ),
        lists:foreach(
            fun(Id) ->
                OldRevision = maps:get(Id, maps:get(peer_revisions, _Before)),
                NewRevision = maps:get(Id, maps:get(peer_revisions, snapshot())),
                ?assertNotEqual(OldRevision, NewRevision),
                [{_, {remove, Id, #{diameter_timer_values := OldTimers}, OldRevision}}] = [
                    Action
                 || {_, {remove, PeerId, _, _}} = Action <- Actions, PeerId =:= Id
                ],
                ?assertEqual(30000, maps:get(tc_ms, OldTimers)),
                ?assertEqual(2000, maps:get(dpa_timeout_ms, OldTimers))
            end,
            [<<"a">>, <<"b">>]
        ),
        ?assertEqual(
            maps:get(<<"c">>, maps:get(peer_revisions, _Before)),
            maps:get(<<"c">>, maps:get(peer_revisions, snapshot()))
        ),
        ?assertEqual(
            maps:get(routes, maps:get(operational, _Before)),
            maps:get(routes, maps:get(operational, snapshot()))
        ),
        ?assertEqual(
            maps:get(sctp_parameter_sets, maps:get(operational, _Before)),
            maps:get(sctp_parameter_sets, maps:get(operational, snapshot()))
        )
    after
        ok = opendsc_config:test_hook(undefined)
    end,
    ok = application:stop(opendsc);
child_case(diameter_timer_profile_fanout_failure, #{fail_after := Index} = Fixture) ->
    Ports = maps:get(ports, Fixture),
    FailInverse = maps:get(fail_inverse, Fixture, false),
    Write = fun(_, _, _) -> ok end,
    Seed0 = schema1_two_peer_seed(Ports),
    AssignedSeed = Seed0#{
        <<"peers">> := [
            Peer#{<<"diameter_timer_set">> => <<"edge">>}
         || Peer <- maps:get(<<"peers">>, Seed0)
        ],
        <<"diameter_timer_sets">> => #{<<"edge">> => #{<<"tc_ms">> => 30000}}
    },
    {Token, _, Seed, Version, Before} =
        seeded_audit_fixture(Fixture, AssignedSeed, Write),
    Candidate = Seed#{
        <<"diameter_timer_sets">> => #{
            <<"edge">> => #{
                <<"tc_ms">> => 45000,
                <<"tw_ms">> => 6000,
                <<"capx_timeout_ms">> => 1300,
                <<"dpa_timeout_ms">> => 350
            }
        }
    },
    _ = logs(),
    with_peer(maps:get(a, Ports), a, fun(A) ->
        with_peer(maps:get(b, Ports), b, fun(B) ->
            relay(A, B),
            PreviousIntent = transport_intent(Ports),
            Parent = self(),
            Hook = fun(Event, Context) ->
                case {Event, Context} of
                    {{after_action, Index}, #{direction := forward}} ->
                        Parent ! {timer_failure_action, Index, Context},
                        {error, injected_timer_action_failure};
                    {{after_action, ActionIndex}, #{direction := forward}} ->
                        Parent ! {timer_failure_action, ActionIndex, Context},
                        continue;
                    {{after_action, _}, #{direction := inverse}} when FailInverse ->
                        {error, injected_timer_inverse_failure};
                    {restoration_failed, _} when FailInverse ->
                        erlang:display(f10_fatal),
                        continue;
                    _ ->
                        continue
                end
            end,
            ok = opendsc_config:test_hook(Hook),
            try
                PreviousVersion = maps:get(version, Before),
                Result = opendsc_config:command(Token, {apply, Version, Candidate}),
                case FailInverse of
                    true ->
                        ?assertEqual(false, opendsc_config_guard:dispatch_allowed()),
                        erlang:display(f10_dispatch_fenced),
                        await_fatal();
                    false ->
                        ?assertMatch(
                            {error, #{
                                reason := #{
                                    outcome := rolled_back,
                                    version := PreviousVersion,
                                    phase := warm,
                                    reason := injected_timer_action_failure
                                }
                            }},
                            Result
                        )
                end,
                lists:foreach(
                    fun(ActionIndex) ->
                        receive
                            {timer_failure_action, ActionIndex, #{
                                action := #{completion := completed, inverse := _}
                            }} ->
                                ok
                        after 1000 ->
                            error({missing_timer_failure_action, ActionIndex})
                        end
                    end,
                    lists:seq(1, Index)
                ),
                ?assertEqual(Before, snapshot()),
                ?assertEqual(PreviousIntent, transport_intent(Ports)),
                Events = logs(),
                [Failure] = [
                    Event
                 || #{<<"event">> := <<"config.apply_failed">>} = Event <- Events
                ],
                ?assertEqual(
                    <<"rolled_back">>,
                    opendsc_log_test_helpers:field(Failure, <<"outcome">>)
                ),
                ?assertEqual(
                    <<"warm">>,
                    opendsc_log_test_helpers:field(Failure, <<"phase">>)
                ),
                EncodedFailure = iolist_to_binary(json:encode(Failure)),
                ?assertEqual(nomatch, binary:match(EncodedFailure, <<"edge">>)),
                ?assertEqual(nomatch, binary:match(EncodedFailure, <<"45000">>)),
                ?assertEqual(nomatch, binary:match(EncodedFailure, <<"1300">>))
            after
                ok = opendsc_config:test_hook(undefined)
            end
        end)
    end),
    ok = application:stop(opendsc);
child_case(diameter_timer_profile_synthetic, Fixture) ->
    Ports = maps:get(ports, Fixture),
    {ok, CapxListener} = gen_tcp:listen(
        maps:get(c, Ports), [binary, {active, false}, {ip, ?IP}, {reuseaddr, true}]
    ),
    {ok, DpaListener} = gen_tcp:listen(
        maps:get(d, Ports), [binary, {active, false}, {ip, ?IP}, {reuseaddr, true}]
    ),
    Seed0 = schema1_two_peer_seed(Ports),
    SeedWithUnrelatedTimers = Seed0#{
        <<"routes">> => [
            Route#{<<"timeout_ms">> => 1750}
         || Route <- maps:get(<<"routes">>, Seed0)
        ],
        <<"sctp_parameter_sets">> => #{
            <<"stable">> => #{
                <<"heartbeat_ms">> => 7000,
                <<"path_max_retrans">> => 5,
                <<"assoc_max_retrans">> => 10,
                <<"rto_initial_ms">> => 3000,
                <<"rto_min_ms">> => 1000,
                <<"rto_max_ms">> => 60000,
                <<"sack_delay_ms">> => 200
            }
        }
    },
    [PeerA, PeerB] = maps:get(<<"peers">>, SeedWithUnrelatedTimers),
    Seed = SeedWithUnrelatedTimers#{
        <<"diameter_timer_sets">> => #{
            <<"edge">> => #{
                <<"tc_ms">> => 700,
                <<"tw_ms">> => 6000,
                <<"capx_timeout_ms">> => 1300,
                <<"dpa_timeout_ms">> => 350
            }
        },
        <<"peers">> := [
            PeerA#{<<"diameter_timer_set">> => <<"edge">>},
            PeerB#{<<"diameter_timer_set">> => <<"edge">>}
        ]
    },
    _ = logs(),
    try
        {Token, _, Seeded, Version, Before} = seeded_audit_fixture(
            Fixture, Seed, fun(_, _, _) -> ok end
        ),
        {ok, TcProbe} = gen_tcp:listen(0, [binary, {active, false}, {ip, ?IP}]),
        {ok, {_, TcPort}} = inet:sockname(TcProbe),
        ok = gen_tcp:close(TcProbe),
        OutboundCapxPeer = outbound_document_peer(<<"out-capx">>, maps:get(c, Ports)),
        OutboundDpaPeer = outbound_document_peer(<<"out-dpa">>, maps:get(d, Ports)),
        OutboundTcPeer = outbound_document_peer(<<"out-tc">>, TcPort),
        CandidateWithOutbound = Seeded#{
            <<"peers">> := maps:get(<<"peers">>, Seeded) ++
                [OutboundCapxPeer, OutboundDpaPeer, OutboundTcPeer]
        },
        OutboundCapxStart = now_ms(),
        {ok, #{outcome := applied, version := OutboundVersion}} = opendsc_config:command(
            Token, {apply, Version, CandidateWithOutbound}
        ),
        _ = await_peer_connect_failed(<<"out-tc">>, <<"econnrefused">>, now_ms() + 3000),
        ConnectFailedAt = now_ms(),
        {ok, TcListener} = gen_tcp:listen(
            TcPort, [binary, {active, false}, {ip, ?IP}, {reuseaddr, true}]
        ),
        try
            with_outbound_connection_started(TcListener, <<"out-tc">>, fun(
                _TcSocket, ConnectedAt
            ) ->
                TcRetryElapsed = ConnectedAt - ConnectFailedAt,
                ?assert(TcRetryElapsed >= 500 andalso TcRetryElapsed < 2500)
            end)
        after
            ok = gen_tcp:close(TcListener)
        end,
        ?assertEqual(
            {700, 6000, 1300, 350, {opendsc_diameter_cb, disconnect, [350]}},
            timer_profile_options(listen, port, maps:get(a, Ports))
        ),
        ?assertEqual(
            {700, 6000, 1300, 350, {opendsc_diameter_cb, disconnect, [350]}},
            timer_profile_options(connect, rport, maps:get(c, Ports))
        ),
        ?assertEqual(
            {700, 6000, 1300, 350, {opendsc_diameter_cb, disconnect, [350]}},
            timer_profile_options(connect, rport, maps:get(d, Ports))
        ),
        ?assertEqual(
            {700, 6000, 1300, 350, {opendsc_diameter_cb, disconnect, [350]}},
            timer_profile_options(connect, rport, TcPort)
        ),
        with_outbound_connection_started(DpaListener, <<"out-dpa">>, fun(
            DpaSocket, OutboundConnectedAt
        ) ->
            {ok, CapxSocket} = gen_tcp:accept(CapxListener, 3000),
            try
                {ok, #diameter_packet{header = CapxHeader}} = opendsc_test_peer:recv(
                    CapxSocket, 2000
                ),
                ?assertEqual(257, CapxHeader#diameter_header.cmd_code),
                OutboundCapx = await_timer_event(
                    <<"outbound">>,
                    <<"out-capx">>,
                    <<"diameter.peer.capx_timeout">>,
                    now_ms() + 5000
                ),
                ?assertEqual(1300, opendsc_log_test_helpers:field(OutboundCapx, <<"deadline_ms">>)),
                ?assert(now_ms() - OutboundCapxStart >= 800),
                ?assert(now_ms() - OutboundCapxStart < 5000),
                _ = logs()
            after
                ok = gen_tcp:close(CapxSocket)
            end,
            InboundCapxStart = now_ms(),
            {ok, InboundCapxSocket} = connect(maps:get(a, Ports)),
            InboundCapx = await_timer_event(
                <<"inbound">>, undefined, <<"diameter.peer.capx_timeout">>, now_ms() + 5000
            ),
            ?assertEqual(1300, opendsc_log_test_helpers:field(InboundCapx, <<"deadline_ms">>)),
            ?assertEqual(null, opendsc_log_test_helpers:field(InboundCapx, <<"peer_id">>)),
            ?assert(now_ms() - InboundCapxStart >= 800),
            ?assert(now_ms() - InboundCapxStart < 5000),
            ok = gen_tcp:close(InboundCapxSocket),
            _ = logs(),
            {ok, OutboundDwrPacket} = recv_dwr(DpaSocket, now_ms() + 10000),
            OutboundDwr = OutboundDwrPacket#diameter_packet.header,
            OutboundTwElapsed = now_ms() - OutboundConnectedAt,
            ?assertEqual(280, OutboundDwr#diameter_header.cmd_code),
            ?assert(OutboundTwElapsed >= 3800 andalso OutboundTwElapsed < 9000),
            ok = gen_tcp:send(
                DpaSocket,
                opendsc_test_peer:answer(OutboundDwr, 'DWA', [
                    {'Result-Code', 2001},
                    {'Origin-Host', <<"out-dpa.example.net">>},
                    {'Origin-Realm', <<"example.net">>}
                ])
            ),
            with_peer(maps:get(a, Ports), a, fun(Inbound) ->
                TwStart = with_peer(maps:get(b, Ports), b, fun(Target) ->
                    timer:sleep(900),
                    relay(Inbound, Target),
                    RequestStart = now_ms(),
                    ok = gen_tcp:send(Inbound, request(29, <<"target.example.net">>)),
                    {ok, #diameter_packet{header = TimedRequest}} = opendsc_test_peer:recv(
                        Target, 1000
                    ),
                    ?assert(TimedRequest#diameter_header.is_request),
                    ?assertEqual(316, TimedRequest#diameter_header.cmd_code),
                    {ok, #diameter_packet{msg = TimedAnswer}} = opendsc_test_peer:recv(
                        Inbound, 3000
                    ),
                    RequestElapsed = now_ms() - RequestStart,
                    ?assert(RequestElapsed >= 1400 andalso RequestElapsed < 3000),
                    ?assertEqual(
                        3002,
                        diameter_gen_base_rfc6733:'#get-'('Result-Code', TimedAnswer)
                    ),
                    RequestStart
                end),
                %% RFC 3539 3.4.1: receiving the request resets Tw, not sending its timeout answer.
                {ok, #diameter_packet{header = DwrHeader}} = opendsc_test_peer:recv(Inbound, 10000),
                ?assertEqual(280, DwrHeader#diameter_header.cmd_code),
                TwElapsed = now_ms() - TwStart,
                ?assert(TwElapsed >= 3800 andalso TwElapsed < 9000),
                ok = gen_tcp:send(
                    Inbound,
                    opendsc_test_peer:answer(DwrHeader, 'DWA', [
                        {'Result-Code', 2001},
                        {'Origin-Host', <<"a.example.net">>},
                        {'Origin-Realm', <<"example.net">>}
                    ])
                ),
                ok = gen_tcp:send(
                    Inbound,
                    opendsc_test_peer:packet([
                        'DPR',
                        {'Origin-Host', <<"a.example.net">>},
                        {'Origin-Realm', <<"example.net">>},
                        {'Disconnect-Cause', 1}
                    ])
                ),
                {ok, #diameter_packet{msg = Dpa}} = opendsc_test_peer:recv(Inbound, 1000),
                ?assertEqual(2001, diameter_gen_base_rfc6733:'#get-'('Result-Code', Dpa)),
                GraceStart = now_ms(),
                ?assertEqual({error, closed}, gen_tcp:recv(Inbound, 0, 6500)),
                GraceElapsed = now_ms() - GraceStart,
                ?assert(GraceElapsed >= 4800 andalso GraceElapsed < 6500),
                _ = logs()
            end),
            ?assertMatch(#{version := OutboundVersion}, snapshot()),
            ?assertEqual(
                maps:get(routes, maps:get(operational, Before)),
                maps:get(routes, maps:get(operational, snapshot()))
            ),
            ?assertEqual(
                maps:get(sctp_parameter_sets, maps:get(operational, Before)),
                maps:get(sctp_parameter_sets, maps:get(operational, snapshot()))
            ),
            Parent = self(),
            Tag = make_ref(),
            _ = spawn(fun() ->
                Parent !
                    {
                        Tag,
                        opendsc_service:remove_peer(<<"out-dpa">>, now_ms() + 5000)
                    }
            end),
            DprHeader = recv_outgoing_dpr(DpaSocket, now_ms() + 5000),
            ?assertEqual(282, DprHeader#diameter_header.cmd_code),
            DpaStart = now_ms(),
            ?assertEqual({error, closed}, gen_tcp:recv(DpaSocket, 0, 2000)),
            DpaElapsed = now_ms() - DpaStart,
            ?assert(DpaElapsed >= 200 andalso DpaElapsed < 1500),
            receive
                {Tag, {ok, [_]}} -> ok;
                {Tag, OtherResult} -> error({timer_profile_dpa_removal_result, OtherResult})
            after 3000 ->
                error(timer_profile_dpa_removal_timed_out)
            end,
            _ = logs()
        end)
    after
        ok = application:stop(opendsc),
        ok = gen_tcp:close(CapxListener),
        ok = gen_tcp:close(DpaListener)
    end,
    ok;
child_case(diameter_global_live_change, Fixture) ->
    Ports = maps:get(ports, Fixture),
    {Token, _, Seed, Version0, _} = seeded_audit_fixture(
        Fixture, global_seed(Fixture), fun(_, _, _) -> ok end
    ),
    Global = maps:get(<<"global">>, Seed),
    ?assertMatch(
        {ok, #{version := V1}} when V1 =:= Version0 + 1,
        opendsc_config:command(
            Token,
            {update, Version0,
                {audit, replace_global_configuration,
                    {replace, #{<<"global">> => Global#{<<"vendor_id">> => 0}}}}}
        )
    ),
    {ok, AfterReplace, _, _} = opendsc_config:runtime_config(),
    ?assertEqual(0, maps:get(vendor_id, AfterReplace)),
    ?assertMatch(
        {ok, #{version := V2}} when V2 =:= Version0 + 2,
        opendsc_config:command(
            Token,
            {update, Version0 + 1,
                {audit, patch_global_configuration,
                    {patch_configuration, #{
                        <<"global">> => #{<<"vendor_id">> => maps:get(<<"vendor_id">>, Global)}
                    }}}}
        )
    ),
    {ok, AfterPatch, _, _} = opendsc_config:runtime_config(),
    ?assertEqual(maps:get(<<"vendor_id">>, Global), maps:get(vendor_id, AfterPatch)),
    Version = Version0 + 2,
    NewGlobal = Global#{
        <<"origin_host">> => <<"changed.example.net">>,
        <<"vendor_id">> => 0,
        <<"tc_ms">> => 45000,
        <<"dpa_timeout_ms">> => 2500
    },
    Candidate = Seed#{<<"global">> => NewGlobal},
    _ = logs(),
    ?assertMatch(
        {ok, #{version := V}} when V =:= Version + 1,
        opendsc_config:command(Token, {apply, Version, Candidate})
    ),
    assert_config_local_identity(logs(), [<<"config.applied">>, <<"config.persisted">>], NewGlobal),
    RejectedHost = <<"rejected-candidate.example.net">>,
    RejectedRealm = <<"rejected-realm.example.net">>,
    ?assertMatch(
        {error, _},
        opendsc_config:command(
            Token,
            {apply, Version + 1, Seed#{
                <<"global">> => NewGlobal#{
                    <<"origin_host">> => RejectedHost,
                    <<"origin_realm">> => RejectedRealm,
                    <<"tc_ms">> => 0
                }
            }}
        )
    ),
    RejectedEvents = logs(),
    assert_config_local_identity(RejectedEvents, [<<"config.rejected">>], NewGlobal),
    Logged = iolist_to_binary(json:encode(RejectedEvents)),
    ?assertEqual(nomatch, binary:match(Logged, RejectedHost)),
    ?assertEqual(nomatch, binary:match(Logged, RejectedRealm)),
    {ok, Effective, Operational, _} = opendsc_config:runtime_config(),
    ?assertEqual(
        opendsc_service:shutdown_budget(Effective),
        maps:get(budget, opendsc_config_guard:status())
    ),
    ?assertEqual(45000, maps:get(tc_ms, Effective)),
    ?assertEqual(<<"changed.example.net">>, maps:get(origin_host, Effective)),
    ?assert(
        lists:all(
            fun(P) -> maps:get(local_identity, P) =:= <<"changed.example.net">> end,
            maps:get(peers, Operational)
        )
    ),
    ?assertEqual([], diameter:service_info(opendsc, transport)),
    ?assertMatch(
        {ok, _},
        opendsc_config:command(Token, {update, Version + 1, {set_peer_enabled, <<"a">>, true}})
    ),
    Socket = await_socket_connect(
        fun() -> connect(maps:get(a, Ports)) end, erlang:monotonic_time(millisecond) + 5000
    ),
    try
        ok = gen_tcp:send(Socket, cer(a)),
        {ok, #diameter_packet{msg = CEA}} = opendsc_test_peer:recv(Socket, 2000),
        ?assertEqual(
            <<"changed.example.net">>,
            iolist_to_binary(diameter_gen_base_rfc6733:'#get-'('Origin-Host', CEA))
        ),
        ?assertEqual(0, diameter_gen_base_rfc6733:'#get-'('Vendor-Id', CEA))
    after
        ok = gen_tcp:close(Socket)
    end,
    ?assertMatch(
        {error, #{reason := #{reasons := [#{reason := peers_not_disabled}]}}},
        opendsc_config:command(Token, {rollback, Version + 2, Version})
    ),
    ?assertMatch(
        {ok, _},
        opendsc_config:command(Token, {update, Version + 2, {set_peer_enabled, <<"a">>, false}})
    ),
    ?assertMatch({ok, _}, opendsc_config:command(Token, {rollback, Version + 3, Version})),
    {ok, Restored, _, _} = opendsc_config:runtime_config(),
    ?assertEqual(
        opendsc_service:shutdown_budget(Restored),
        maps:get(budget, opendsc_config_guard:status())
    ),
    ?assertEqual(maps:get(<<"origin_host">>, Global), maps:get(origin_host, Restored)),
    ok = application:stop(opendsc),
    start(runtime_environment(Fixture), Fixture),
    {ok, Restarted, _, _} = opendsc_config:runtime_config(),
    ?assertEqual(maps:get(origin_host, Restored), maps:get(origin_host, Restarted)),
    ok = application:stop(opendsc),
    ok = file:write_file(maps:get(diameter_file, Fixture), <<"{invalid">>),
    _ = logs(),
    start(runtime_environment(Fixture), Fixture),
    assert_config_local_identity(logs(), [<<"config.loaded_last_known_good">>], Global),
    ok = application:stop(opendsc);
child_case(diameter_global_sctp_condition_identity, Fixture) ->
    {Token, _, Seed, Version, _} = seeded_audit_fixture(Fixture, global_seed(Fixture), fun(_, _, _) ->
        ok
    end),
    Global = (maps:get(<<"global">>, Seed))#{
        <<"origin_host">> => <<"changed.example.net">>,
        <<"origin_realm">> => <<"changed-realm.example.net">>
    },
    Changed = Seed#{<<"global">> => Global},
    {ok, #{version := ChangedVersion}} =
        opendsc_config:command(Token, {apply, Version, Changed}),
    [PeerA, PeerB] = maps:get(<<"peers">>, Seed),
    Candidate = Changed#{
        <<"peers">> := [
            PeerA#{<<"transport">> => <<"sctp">>, <<"sctp_parameters">> => <<"inconsistent">>},
            PeerB
        ],
        <<"sctp_parameter_sets">> => #{
            <<"inconsistent">> => #{<<"assoc_max_retrans">> => 10, <<"path_max_retrans">> => 5}
        }
    },
    _ = logs(),
    ?assertMatch(
        {ok, _}, opendsc_config:command(Token, {apply, ChangedVersion, Candidate})
    ),
    Events = logs(),
    Name = <<"diameter.sctp.parameters_inconsistent">>,
    assert_config_local_identity(Events, [Name], Global),
    [Condition] = [Event || #{<<"event">> := EventName} = Event <- Events, EventName =:= Name],
    ?assertEqual(<<"a">>, opendsc_log_test_helpers:field(Condition, <<"peer_id">>)),
    ?assertEqual(
        <<"a.example.net">>, opendsc_log_test_helpers:field(Condition, <<"peer_origin_host">>)
    ),
    ?assertEqual(
        maps:get(<<"local_port">>, PeerA),
        opendsc_log_test_helpers:field(Condition, <<"local_port">>)
    ),
    ok = application:stop(opendsc);
child_case(diameter_global_service_failures, Fixture) ->
    {Token, _, Seed, Version, Before} = seeded_audit_fixture(Fixture, global_seed(Fixture), fun(
        _, _, _
    ) ->
        ok
    end),
    Primary = bytes(maps:get(diameter_file, Fixture)),
    Global = maps:get(<<"global">>, Seed),
    Candidate = Seed#{
        <<"global">> => Global#{
            <<"vendor_id">> => 0, <<"dpa_timeout_ms">> => 3500
        }
    },
    ok = opendsc_config:test_hook(fun
        (before_service_start, _) ->
            case get(global_start_failed) of
                undefined ->
                    put(global_start_failed, true),
                    {error, injected_service_start_failure};
                true ->
                    continue
            end;
        (_, _) ->
            continue
    end),
    ?assertMatch(
        {error, #{reason := #{outcome := rolled_back}}},
        opendsc_config:command(Token, {apply, Version, Candidate})
    ),
    ?assertEqual(Before, snapshot()),
    {ok, Unchanged, _, _} = opendsc_config:runtime_config(),
    ?assertEqual(
        opendsc_service:shutdown_budget(Unchanged),
        maps:get(budget, opendsc_config_guard:status())
    ),
    ?assertEqual(Primary, bytes(maps:get(diameter_file, Fixture))),
    ok = opendsc_config:test_hook(fun
        (before_commit, _) -> {error, injected_commit_failure};
        (_, _) -> continue
    end),
    _ = logs(),
    ?assertMatch(
        {error, #{reason := #{outcome := rolled_back}}},
        opendsc_config:command(Token, {apply, Version, Candidate})
    ),
    assert_config_local_identity(logs(), [<<"config.apply_failed">>], Global),
    ?assertEqual(Before, snapshot()),
    ?assertEqual(Primary, bytes(maps:get(diameter_file, Fixture))),
    ok = opendsc_config:test_hook(undefined),
    Request = make_ref(),
    ok = opendsc_lifecycle:admit_request(Request),
    try
        ?assertMatch(
            {error, #{reason := #{outcome := rolled_back, reason := global_requests_active}}},
            opendsc_config:command(Token, {apply, Version, Candidate})
        )
    after
        ok = opendsc_lifecycle:complete_request(Request)
    end,
    {ok, Ref} = diameter:add_transport(
        opendsc,
        {listen, [
            {transport_module, diameter_tcp}, {transport_config, [{ip, ?IP}, {port, 0}]}
        ]}
    ),
    try
        ?assertMatch(
            {error, #{reason := #{outcome := rolled_back, reason := global_service_not_quiescent}}},
            opendsc_config:command(Token, {apply, Version, Candidate})
        ),
        ?assertEqual(Before, snapshot()),
        ?assertEqual(Primary, bytes(maps:get(diameter_file, Fixture)))
    after
        ok = diameter:remove_transport(opendsc, Ref)
    end,
    ok = application:stop(opendsc);
child_case(diameter_global_budget_loss, #{new_dpa := Dpa, victim := Victim} = Fixture) ->
    {Token, _, Seed, Version, _} =
        seeded_audit_fixture(
            Fixture,
            global_seed(Fixture),
            fun(_, _, _) -> ok end,
            #{drain_timeout_ms => 1000}
        ),
    Global = maps:get(<<"global">>, Seed),
    ?assertMatch(
        {ok, _},
        opendsc_config:command(
            Token, {apply, Version, Seed#{<<"global">> => Global#{<<"dpa_timeout_ms">> => Dpa}}}
        )
    ),
    {ok, _} = supervisor:start_child(opendsc_sup, #{
        id => fatal_budget_staller,
        start => {opendsc_config_node, start_staller, []},
        restart => temporary,
        shutdown => infinity,
        type => worker,
        modules => [opendsc_config_node]
    }),
    erlang:display(f10_fatal),
    case Victim of
        authority ->
            exit(whereis(opendsc_config), kill);
        guard ->
            exit(whereis(opendsc_config_guard), kill);
        enforcer ->
            exit(whereis(opendsc_config_guard_enforcer), kill);
        enforcer_after_fatal ->
            exit(whereis(opendsc_config), kill),
            await(fun() ->
                is_integer(maps:get(fatal_deadline, sys:get_state(opendsc_config_guard), undefined))
            end),
            timer:sleep(1000),
            exit(whereis(opendsc_config_guard_enforcer), kill)
    end,
    erlang:display(f10_dispatch_fenced),
    await_fatal();
child_case(diameter_global_inverse_failure, Fixture) ->
    {Token, _, Seed, Version, _} = seeded_audit_fixture(Fixture, global_seed(Fixture), fun(_, _, _) ->
        ok
    end),
    Global = maps:get(<<"global">>, Seed),
    Candidate = Seed#{<<"global">> => Global#{<<"vendor_id">> => 0}},
    ok = opendsc_config:test_hook(fun
        (before_service_start, _) ->
            case get(global_started) of
                undefined ->
                    put(global_started, true),
                    continue;
                true ->
                    {error, injected_service_start_failure}
            end;
        (before_commit, _) ->
            {error, injected_commit_failure};
        (restoration_failed, _) ->
            erlang:display(f10_fatal),
            continue;
        (_, _) ->
            continue
    end),
    _ = opendsc_config:command(Token, {apply, Version, Candidate}),
    ?assertEqual(false, opendsc_config_guard:dispatch_allowed()),
    erlang:display(f10_dispatch_fenced),
    await_fatal();
child_case(schema1_audited_endpoint_replacement, Fixture) ->
    Ports = maps:get(ports, Fixture),
    Seed = schema1_two_peer_seed(Ports),
    Write = fun(_, _, _) -> ok end,
    {Token, _, AuthenticatedSeed, Version, Before} = seeded_audit_fixture(Fixture, Seed, Write),
    [PeerA, PeerB] = maps:get(<<"peers">>, AuthenticatedSeed),
    Candidate = AuthenticatedSeed#{
        <<"peers">> := [PeerA#{<<"local_port">> := maps:get(c, Ports)}, PeerB]
    },
    with_peer(maps:get(a, Ports), a, fun(A) ->
        with_peer(maps:get(b, Ports), b, fun(B) ->
            relay(A, B),
            Stable = listener_ref(Ports, b),
            ?assertMatch(
                {ok, #{outcome := applied, version := New}} when New =:= Version + 1,
                audited_replacement_result(A, Token, Version, Candidate)
            ),
            ?assertNotEqual(Before, snapshot()),
            ?assertEqual(Stable, listener_ref(Ports, b)),
            with_peer(maps:get(c, Ports), a, fun(Replacement) ->
                relay(Replacement, B)
            end)
        end)
    end),
    ok = application:stop(opendsc);
child_case(schema1_audited_endpoint_swap, Fixture) ->
    Ports = maps:get(ports, Fixture),
    Write = fun(_, _, _) -> ok end,
    {Token, _, Seed, Version, _Before} =
        seeded_audit_fixture(Fixture, schema1_two_peer_seed(Ports), Write),
    [PeerA, PeerB] = maps:get(<<"peers">>, Seed),
    Candidate = Seed#{
        <<"peers">> := [
            PeerA#{<<"local_port">> := maps:get(b, Ports)},
            PeerB#{<<"local_port">> := maps:get(a, Ports)}
        ]
    },
    Parent = self(),
    ok = opendsc_config:test_hook(fun
        ({before_action, Index}, #{direction := forward, action := #{intent := Action}}) ->
            Parent ! {endpoint_swap_action, Index, Action},
            continue;
        (_, _) ->
            continue
    end),
    try
        ?assertMatch(
            {ok, #{outcome := applied, version := New}} when New =:= Version + 1,
            opendsc_config:command(Token, {apply, Version, Candidate})
        ),
        ?assertEqual(
            [
                {1, remove, <<"a">>},
                {2, remove, <<"b">>},
                {3, add, <<"a">>},
                {4, add, <<"b">>}
            ],
            [
                receive
                    {endpoint_swap_action, Index, {remove, Id, _, _}} ->
                        {Index, remove, Id};
                    {endpoint_swap_action, Index, {add, Peer, _}} ->
                        {Index, add, maps:get(id, Peer)}
                after 1000 ->
                    error({missing_endpoint_swap_action, Index})
                end
             || Index <- lists:seq(1, 4)
            ]
        ),
        ?assertNotEqual(listener_ref(Ports, a), listener_ref(Ports, b)),
        with_peer(maps:get(b, Ports), a, fun(SwappedA) ->
            with_peer(maps:get(a, Ports), b, fun(SwappedB) ->
                relay(SwappedA, SwappedB)
            end)
        end)
    after
        ok = opendsc_config:test_hook(undefined)
    end,
    ok = application:stop(opendsc);
child_case(schema1_audited_endpoint_rollback, Fixture) ->
    Ports = maps:get(ports, Fixture),
    Write = fun(_, _, _) -> ok end,
    Seed0 = schema1_two_peer_seed(Ports),
    {Token, _, Seed, Version, _Before} = seeded_audit_fixture(Fixture, Seed0, Write),
    [PeerA, PeerB] = maps:get(<<"peers">>, Seed),
    Changed = Seed#{
        <<"peers">> := [
            PeerA#{<<"local_port">> := maps:get(c, Ports)},
            PeerB
        ]
    },
    {ok, #{version := ChangedVersion, persisted := true}} =
        opendsc_config:command(Token, {apply, Version, Changed}),
    {ok, #{version := RestoredVersion, rollback_source := Version, persisted := true}} =
        opendsc_config:command(Token, {rollback, ChangedVersion, Version}),
    ?assert(RestoredVersion > ChangedVersion),
    ?assertEqual(maps:get(a, Ports), peer_local_port(<<"a">>, snapshot())),
    ?assert(is_reference(listener_ref(Ports, a))),
    ?assertEqual({error, econnrefused}, connect(maps:get(c, Ports))),
    ChangedAgain = Changed#{
        <<"peers">> := [
            PeerA#{<<"local_port">> := maps:get(c, Ports)},
            PeerB
        ]
    },
    {ok, #{version := CurrentVersion, persisted := true}} =
        opendsc_config:command(Token, {apply, RestoredVersion, ChangedAgain}),
    Active = snapshot(),
    {ok, Occupied} = gen_tcp:listen(
        maps:get(a, Ports), [{ip, ?IP}, {active, false}, {reuseaddr, true}]
    ),
    try
        ?assertMatch(
            {error, #{
                reason := #{
                    outcome := rolled_back,
                    version := CurrentVersion
                },
                operation_id := OperationId
            }} when is_binary(OperationId),
            opendsc_config:command(Token, {rollback, CurrentVersion, RestoredVersion})
        ),
        ?assertEqual(Active, snapshot()),
        ?assertEqual(maps:get(c, Ports), peer_local_port(<<"a">>, snapshot())),
        ?assert(is_reference(listener_ref(Ports, c))),
        Unsupported = unsupported_retained_document(Fixture, RestoredVersion),
        ?assertMatch(
            {error, #{
                reason := #{outcome := rejected, version := CurrentVersion},
                operation_id := UnsupportedOperation
            }} when is_binary(UnsupportedOperation),
            opendsc_config_store:with_io_test_hook(
                fun
                    ({version, read}, ReadVersion) when ReadVersion =:= RestoredVersion ->
                        {return, {ok, Unsupported}};
                    (_, _) ->
                        continue
                end,
                fun() ->
                    opendsc_config:command(Token, {rollback, CurrentVersion, RestoredVersion})
                end
            )
        ),
        ?assertMatch(
            {error, #{
                reason := #{outcome := rejected, version := CurrentVersion},
                operation_id := CorruptOperation
            }} when is_binary(CorruptOperation),
            opendsc_config_store:with_io_test_hook(
                fun
                    ({version, read}, ReadVersion) when ReadVersion =:= RestoredVersion ->
                        {return, {ok, <<"corrupt">>}};
                    (_, _) ->
                        continue
                end,
                fun() ->
                    opendsc_config:command(Token, {rollback, CurrentVersion, RestoredVersion})
                end
            )
        ),
        ?assertEqual(Active, snapshot())
    after
        ok = gen_tcp:close(Occupied)
    end,
    with_peer(maps:get(c, Ports), a, fun(A) ->
        with_peer(maps:get(b, Ports), b, fun(B) -> relay(A, B) end)
    end),
    ok = application:stop(opendsc);
child_case(schema1_audited_occupied_endpoint, Fixture) ->
    Ports = maps:get(ports, Fixture),
    Write = fun(_, _, _) -> ok end,
    {Token, _, Seed, Version, Before} =
        seeded_audit_fixture(Fixture, schema1_two_peer_seed(Ports), Write),
    [PeerA, PeerB] = maps:get(<<"peers">>, Seed),
    Candidate = Seed#{<<"peers">> := [PeerA#{<<"local_port">> := maps:get(c, Ports)}, PeerB]},
    Primary = bytes(maps:get(diameter_file, Fixture)),
    with_peer(maps:get(a, Ports), a, fun(A) ->
        with_peer(maps:get(b, Ports), b, fun(B) ->
            relay(A, B),
            Stable = listener_ref(Ports, b),
            {ok, Occupied} = gen_tcp:listen(maps:get(c, Ports), [{ip, ?IP}, {active, false}]),
            try
                {error, #{
                    reason := #{outcome := rolled_back, version := Version},
                    operation_id := OperationId
                }} = audited_replacement_result(A, Token, Version, Candidate),
                ?assert(is_binary(OperationId)),
                ?assertEqual(Before, snapshot()),
                ?assertEqual(Primary, bytes(maps:get(diameter_file, Fixture))),
                ?assertEqual(Stable, listener_ref(Ports, b)),
                with_peer(maps:get(a, Ports), a, fun(Restored) -> relay(Restored, B) end)
            after
                ok = gen_tcp:close(Occupied)
            end
        end)
    end),
    ok = application:stop(opendsc);
child_case(schema1_audited_candidate_fenced, Fixture) ->
    Ports = maps:get(ports, Fixture),
    Write = fun(_, _, _) -> ok end,
    {Token, _, Seed, Version, Before} =
        seeded_audit_fixture(Fixture, schema1_two_peer_seed(Ports), Write),
    [PeerA, PeerB] = maps:get(<<"peers">>, Seed),
    Candidate = Seed#{<<"peers">> := [PeerA#{<<"local_port">> := maps:get(c, Ports)}, PeerB]},
    with_peer(maps:get(a, Ports), a, fun(A) ->
        with_peer(maps:get(b, Ports), b, fun(B) ->
            relay(A, B),
            Stable = listener_ref(Ports, b),
            Barrier = barrier(before_commit),
            DuringCommit = fun() ->
                Gate = reached(Barrier),
                try
                    ?assertEqual(Before, persistent_term:get({opendsc, config})),
                    ?assertEqual(Stable, listener_ref(Ports, b)),
                    with_peer(maps:get(c, Ports), a, fun(Staged) ->
                        reject_without_forward(Staged, B, a)
                    end)
                after
                    release(Gate, Barrier)
                end
            end,
            try
                ?assertMatch(
                    {ok, #{outcome := applied, version := New}} when New =:= Version + 1,
                    audited_replacement_result(A, Token, Version, Candidate, DuringCommit)
                )
            after
                ok = opendsc_config:test_hook(undefined)
            end,
            ?assertNotEqual(Before, snapshot()),
            ?assertEqual(Stable, listener_ref(Ports, b)),
            with_peer(maps:get(c, Ports), a, fun(Replacement) ->
                relay(Replacement, B)
            end)
        end)
    end),
    ok = application:stop(opendsc);
child_case(schema1_audited_inverse_failure, Fixture) ->
    Ports = maps:get(ports, Fixture),
    Parent = self(),
    Write = fun(Name, Fields, _) ->
        Parent ! {audit_write, Name, Fields},
        ok
    end,
    {Token, _, Seed, Version, _Before} =
        seeded_audit_fixture(Fixture, schema1_two_peer_seed(Ports), Write),
    ?assert(is_pid(whereis(opendsc_config_guard))),
    ?assertMatch(#{ready := true}, opendsc_config_guard:status()),
    [PeerA, PeerB] = maps:get(<<"peers">>, Seed),
    Candidate = Seed#{<<"peers">> := [PeerA#{<<"local_port">> := maps:get(c, Ports)}, PeerB]},
    with_peer(maps:get(a, Ports), a, fun(A) ->
        with_peer(maps:get(b, Ports), b, fun(B) ->
            relay(A, B),
            {ok, Controller} = opendsc_config_fault_transport:plan([fail, inverse_fail]),
            ok = opendsc_service:test_transport(Controller),
            ok = opendsc_config:test_hook(fun
                (restoration_failed, #{change_id := ChangeId}) ->
                    Parent ! {restoration_failed, ChangeId},
                    erlang:display(f10_fatal),
                    continue;
                (_, _) ->
                    continue
            end),
            spawn(fun() ->
                Parent !
                    {
                        command_result,
                        opendsc_config:command(Token, {apply, Version, Candidate})
                    }
            end),
            receive
                {audit_write, <<"audit.intent">>, _} -> ok
            after 1000 ->
                error(missing_audit_intent)
            end,
            dpr(A),
            ChangeId = await_restoration_failure(),
            await(fun() ->
                case opendsc_config_guard:status() of
                    #{fenced := true, armed := ChangeId} -> true;
                    _ -> false
                end
            end),
            erlang:display(f10_dispatch_fenced),
            await_fatal()
        end)
    end);
child_case(warm_step_failures, #{fail_after := Index} = Fixture) ->
    Ports = maps:get(ports, Fixture),
    Write = fun(_, _, _) -> ok end,
    {Token, _, Seed, Version, Before} =
        seeded_audit_fixture(Fixture, schema1_two_peer_seed(Ports), Write),
    [PeerA, PeerB] = maps:get(<<"peers">>, Seed),
    PeerC = PeerA#{
        <<"id">> := <<"c">>,
        <<"diameter_host">> := <<"c.example.net">>,
        <<"local_port">> := maps:get(c, Ports)
    },
    PeerD = PeerA#{
        <<"id">> := <<"d">>,
        <<"diameter_host">> := <<"d.example.net">>,
        <<"local_port">> := maps:get(d, Ports)
    },
    Candidate = Seed#{
        <<"peers">> := [PeerB, PeerC, PeerD],
        <<"partners">> := [screening_partner(Id) || Id <- [b, c, d]]
    },
    with_peer(maps:get(a, Ports), a, fun(A) ->
        with_peer(maps:get(b, Ports), b, fun(B) ->
            relay(A, B),
            Stable = listener_ref(Ports, b),
            OldRef = listener_ref(Ports, a),
            PreviousIntent = transport_intent(Ports),
            Parent = self(),
            Hook = fun(Event, Context) ->
                case {Event, Context} of
                    {{before_action, I}, #{direction := forward}} ->
                        Parent ! {action_ledger, before, I, Context},
                        continue;
                    {{after_action, I}, #{direction := forward}} ->
                        Parent ! {action_ledger, after_effect, I, Context},
                        case I =:= Index of
                            true -> {error, injected_action_failure};
                            false -> continue
                        end;
                    _ ->
                        continue
                end
            end,
            ok = opendsc_config:test_hook(Hook),
            PreviousVersion = maps:get(version, Before),
            ?assertMatch(
                {error, #{
                    reason := #{
                        outcome := rolled_back,
                        version := PreviousVersion,
                        phase := warm,
                        reason := injected_action_failure
                    },
                    operation_id := OperationId
                }} when is_binary(OperationId),
                audited_replacement_result(A, Token, Version, Candidate)
            ),
            reject_unrouted(B, b),
            lists:foreach(
                fun(I) ->
                    receive
                        {action_ledger, before, I, #{action := #{completion := in_progress}}} -> ok
                    after 1000 -> error({missing_action_intent, I})
                    end,
                    receive
                        {action_ledger, after_effect, I, #{
                            action := #{
                                completion := completed, result := Effect, inverse := Inverse
                            }
                        }} ->
                            case I of
                                1 ->
                                    ?assertEqual([OldRef], Effect),
                                    ?assertMatch(
                                        #{
                                            action := add_transport,
                                            options := #{id := <<"a">>, local_port := _}
                                        },
                                        Inverse
                                    ),
                                    ?assertEqual(
                                        maps:get(a, Ports),
                                        maps:get(local_port, maps:get(options, Inverse))
                                    );
                                _ ->
                                    ?assert(is_reference(Effect)),
                                    ?assertMatch(
                                        #{action := remove_transport, transport_ref := Effect},
                                        Inverse
                                    )
                            end
                    after 1000 -> error({missing_action_completion, I})
                    end
                end,
                lists:seq(1, Index)
            ),
            ?assertEqual(Before, snapshot()),
            ?assertEqual(PreviousIntent, transport_intent(Ports)),
            ?assertEqual(Stable, listener_ref(Ports, b)),
            ?assertNotEqual(OldRef, listener_ref(Ports, a)),
            ?assertEqual([a, b], installed(Ports)),
            with_peer(maps:get(a, Ports), a, fun(Restored) -> relay(Restored, B) end),
            reject_unrouted(B, b)
        end)
    end);
child_case(warm_unavailable_sctp_spare, Fixture) ->
    SctpPort = maps:get(d, maps:get(ports, Fixture)),
    Listener = #{id => <<"sctp-spare">>, addresses => [<<"127.0.0.1">>], port => SctpPort},
    with_runtime(Fixture, #{sctp_listeners => [Listener]}, fun(Ports, Before, A, B) ->
        StableRefs = transport_refs(listen),
        ?assertEqual([a, b], installed(Ports)),
        Conflict = (document([a, b, c, d]))#{
            <<"peers">> => [peer(a), peer(b), sctp_spare_peer(c), sctp_spare_peer(d)]
        },
        ?assertMatch(
            {error, #{reason := #{outcome := rejected}}},
            test_apply(maps:get(version, Before), Conflict)
        ),
        ?assertEqual(Before, snapshot()),
        ?assertEqual(StableRefs, transport_refs(listen)),
        ok = opendsc_sctp_params:test_availability(false),
        try
            Candidate = (document([a, b, c]))#{
                <<"peers">> => [peer(a), peer(b), sctp_spare_peer(c)]
            },
            ?assertMatch(
                {error, #{reason := #{outcome := rolled_back}}},
                test_apply(maps:get(version, Before), Candidate)
            ),
            ?assertEqual(Before, snapshot()),
            ?assertEqual(StableRefs, transport_refs(listen)),
            ?assertEqual([a, b], installed(Ports)),
            relay(A, B)
        after
            ok = opendsc_sctp_params:test_availability(undefined)
        end
    end);
child_case(warm_sctp_spare, Fixture) ->
    SctpPort = maps:get(d, maps:get(ports, Fixture)),
    Listener = #{id => <<"sctp-spare">>, addresses => [<<"127.0.0.1">>], port => SctpPort},
    with_runtime(Fixture, #{sctp_listeners => [Listener]}, fun(Ports, Before, A, B) ->
        StableA = listener_ref(Ports, a),
        StableB = listener_ref(Ports, b),
        ?assertEqual([a, b], installed(Ports)),
        Candidate = (document([a, b, c]))#{
            <<"peers">> => [peer(a), peer(b), sctp_spare_peer(c)]
        },
        {ok, #{outcome := applied}} =
            test_apply(maps:get(version, Before), Candidate),
        ?assertEqual(StableA, listener_ref(Ports, a)),
        ?assertEqual(StableB, listener_ref(Ports, b)),
        ?assertEqual([a, b, d], installed(Ports)),
        ?assertEqual(3010, sctp_cer_result(SctpPort, d)),
        ?assertEqual(3010, wrong_endpoint_result(maps:get(a, Ports), c)),
        ?assertEqual(2001, sctp_cer_result(SctpPort, c)),
        relay(A, B)
    end);
child_case(warm_api_changes, Fixture) ->
    with_runtime(Fixture, fun(Ports, Before, A, B) ->
        ?assertMatch(
            {error, {uncertain, transport_inventory_mismatch}},
            opendsc_service:remove_peer(<<"a">>, [make_ref()], now_ms() + 1000)
        ),
        relay(A, B),
        %% Spare endpoint activation: c is added without touching a or b.
        StableA = listener_ref(Ports, a),
        StableB = listener_ref(Ports, b),
        {ok, #{outcome := applied, version := V2}} =
            test_apply(maps:get(version, Before), document([a, b, c])),
        ?assertEqual(StableA, listener_ref(Ports, a)),
        ?assertEqual(StableB, listener_ref(Ports, b)),
        ?assertEqual([a, b, c], installed(Ports)),
        CRef = listener_ref(Ports, c),
        with_peer(maps:get(c, Ports), c, fun(C) ->
            relay(C, B),
            relay(A, B),
            ?assertEqual(3010, wrong_endpoint_result(maps:get(c, Ports))),
            %% Rejected candidates leave transports, version and snapshot untouched.
            Active = snapshot(),
            Unknown = (peer(c))#{<<"listener_id">> => <<"unknown">>},
            ?assertMatch(
                {error, #{reason := #{outcome := rejected}}},
                test_apply(V2, (document([a, b]))#{
                    <<"peers">> => [peer(a), peer(b), Unknown]
                })
            ),
            Conflict = (peer(d))#{<<"listener_id">> => <<"c">>},
            ?assertMatch(
                {error, #{reason := #{outcome := rejected}}},
                test_apply(V2, (document([a, b]))#{
                    <<"peers">> => [peer(a), peer(b), peer(c), Conflict]
                })
            ),
            ?assertEqual(Active, snapshot()),
            ?assertEqual([a, b, c], installed(Ports)),
            {ok, Occupied} = gen_tcp:listen(
                maps:get(d, Ports), [binary, {active, false}, {ip, ?IP}]
            ),
            try
                OccupiedCandidate = document([a, b, c, d]),
                ?assertMatch(
                    {error, #{reason := #{outcome := rolled_back}}},
                    test_apply(maps:get(version, Active), OccupiedCandidate)
                ),
                ?assertEqual(Active, snapshot()),
                ?assertEqual([a, b, c], installed(Ports))
            after
                ok = gen_tcp:close(Occupied)
            end,
            %% Targeted teardown: only c receives a DPR; a and b stay connected.
            Worker = apply_async(Active, document([a, b])),
            dpr(C),
            ?assertMatch({ok, #{outcome := applied}}, applied(Worker)),
            ?assertEqual([a, b], installed(Ports)),
            ?assertEqual(StableA, listener_ref(Ports, a)),
            ?assertEqual(StableB, listener_ref(Ports, b)),
            relay(A, B)
        end),
        ?assertEqual({error, econnrefused}, connect(maps:get(c, Ports))),
        BeforeReuse = snapshot(),
        ReusedPeer = (peer(d))#{<<"listener_id">> => <<"c">>},
        ReuseCandidate = (document([a, b, d]))#{
            <<"peers">> => [peer(a), peer(b), ReusedPeer]
        },
        {ok, #{outcome := applied}} =
            test_apply(maps:get(version, BeforeReuse), ReuseCandidate),
        ?assertNotEqual(CRef, listener_ref(Ports, c)),
        with_peer(maps:get(c, Ports), d, fun(D) ->
            relay(D, B),
            Active = snapshot(),
            Worker = apply_async(Active, document([a, b])),
            dpr(D),
            ?assertMatch({ok, #{outcome := applied}}, applied(Worker))
        end),
        BeforeSwap = snapshot(),
        OldARef = listener_ref(Ports, a),
        OldBRef = listener_ref(Ports, b),
        SwapCandidate = (document([a, b]))#{
            <<"peers">> => [
                (peer(a))#{<<"listener_id">> => <<"b">>},
                (peer(b))#{<<"listener_id">> => <<"tcp-primary">>}
            ]
        },
        Swap = apply_async(BeforeSwap, SwapCandidate),
        dpr(A),
        dpr(B),
        ?assertMatch({ok, #{outcome := applied}}, applied(Swap)),
        ?assertNotEqual(OldARef, listener_ref(Ports, a)),
        ?assertNotEqual(OldBRef, listener_ref(Ports, b)),
        with_peer(maps:get(b, Ports), a, fun(SwappedA) ->
            with_peer(maps:get(a, Ports), b, fun(SwappedB) ->
                relay(SwappedA, SwappedB)
            end)
        end),
        BeforePairAdd = snapshot(),
        PairCandidate = SwapCandidate#{
            <<"peers">> => maps:get(<<"peers">>, SwapCandidate) ++ [peer(c), peer(d)]
        },
        {ok, #{outcome := applied}} =
            test_apply(
                maps:get(version, BeforePairAdd), PairCandidate
            ),
        with_peer(maps:get(b, Ports), a, fun(SwappedA) ->
            with_peer(maps:get(a, Ports), b, fun(SwappedB) ->
                with_peer(maps:get(c, Ports), c, fun(C) ->
                    with_peer(maps:get(d, Ports), d, fun(D) ->
                        BeforePairRemove = snapshot(),
                        RemovePair = (document([c, d]))#{
                            <<"routes">> => [
                                #{
                                    <<"realm">> => <<"target.example.net">>,
                                    <<"peer_id">> => <<"d">>
                                }
                            ]
                        },
                        PairRemoval = apply_async(BeforePairRemove, RemovePair),
                        dpr(SwappedA),
                        dpr(SwappedB),
                        ?assertMatch(
                            {ok, #{outcome := applied}}, applied(PairRemoval)
                        ),
                        relay(C, D)
                    end)
                end)
            end)
        end),
        BeforeRestore = snapshot(),
        {ok, #{outcome := applied}} =
            test_apply(maps:get(version, BeforeRestore), document([a, b])),
        BeforeOutbound = snapshot(),
        Outbound = outbound_peer(maps:get(d, Ports)),
        AddOutbound = (document([a, b]))#{
            <<"peers">> => [peer(a), peer(b), Outbound]
        },
        ?assertEqual([], transport_refs(connect)),
        {ok, #{outcome := applied}} =
            test_apply(maps:get(version, BeforeOutbound), AddOutbound),
        [OldOutboundRef] = transport_refs(connect),
        EditedOutbound = Outbound#{<<"port">> => 65534},
        EditOutbound = (document([a, b]))#{
            <<"peers">> => [peer(a), peer(b), EditedOutbound]
        },
        BeforeEdit = snapshot(),
        {ok, #{outcome := applied}} =
            test_apply(maps:get(version, BeforeEdit), EditOutbound),
        [NewOutboundRef] = transport_refs(connect),
        ?assertNotEqual(OldOutboundRef, NewOutboundRef),
        BeforeRemove = snapshot(),
        {ok, #{outcome := applied}} =
            test_apply(maps:get(version, BeforeRemove), document([a, b])),
        ?assertEqual([], transport_refs(connect))
    end);
child_case(warm_outbound_targeted, Fixture) ->
    with_runtime(Fixture, fun(_Ports, Before, A, B) ->
        with_tcp_server(fun(Port1, Listener1) ->
            with_tcp_server(fun(Port2, Listener2) ->
                Id1 = <<"out-one">>,
                Id2 = <<"out-two">>,
                Host1 = <<Id1/binary, ".example.net">>,
                Host2 = <<Id2/binary, ".example.net">>,
                Out1 = outbound_peer(Id1, Port1),
                Out2 = outbound_peer(Id2, Port2),
                Base = document([a, b]),
                Candidate = Base#{
                    <<"peers">> => [peer(a), peer(b), Out1, Out2],
                    <<"routes">> => [
                        #{<<"realm">> => <<"target.example.net">>, <<"peer_id">> => Id1}
                    ],
                    <<"partners">> => [
                        Partner#{
                            <<"outbound_destination_realms">> =>
                                lists:usort(
                                    maps:get(<<"outbound_destination_realms">>, Partner) ++
                                        [Host1, Host2]
                                )
                        }
                     || Partner <- maps:get(<<"partners">>, Base)
                    ] ++ [screening_partner_binary(Id1), screening_partner_binary(Id2)]
                },
                {ok, #{version := Added}} =
                    test_apply(maps:get(version, Before), Candidate),
                with_outbound_connection(Listener1, Id1, fun(S1) ->
                    with_outbound_connection(Listener2, Id2, fun(S2) ->
                        await_outbound(Id1),
                        await_outbound(Id2),
                        Ref1 = outbound_ref(Port1),
                        Ref2 = outbound_ref(Port2),
                        ?assertNotEqual(Ref1, Ref2),
                        relay(A, S1, Host1),
                        RoutedToSecond = Candidate#{
                            <<"routes">> => [
                                #{
                                    <<"realm">> => <<"target.example.net">>,
                                    <<"peer_id">> => Id2
                                }
                            ]
                        },
                        {ok, #{outcome := applied}} =
                            test_apply(Added, RoutedToSecond),
                        relay(A, S2, Host2),
                        BeforeRemove = snapshot(),
                        RemoveFirst = RoutedToSecond#{
                            <<"peers">> => [peer(a), peer(b), Out2],
                            <<"partners">> => [
                                Partner
                             || Partner <- maps:get(<<"partners">>, RoutedToSecond),
                                maps:get(<<"id">>, Partner) =/= Id1
                            ]
                        },
                        Worker = apply_async(BeforeRemove, RemoveFirst),
                        Header = receive_dpr(S1),
                        ?assertEqual(BeforeRemove, snapshot()),
                        relay(A, S2, Host2),
                        ok = send_dpa(S1, Header, Host1),
                        {ok, #{outcome := applied, version := Removed}} = applied(Worker),
                        ?assertEqual({error, closed}, gen_tcp:recv(S1, 0, 1000)),
                        ?assertEqual(Ref2, outbound_ref(Port2)),
                        ?assertEqual([Ref2], transport_refs(connect)),
                        relay(A, S2, Host2),
                        {ok, #{version := Readded}} =
                            test_apply(Removed, RoutedToSecond),
                        with_outbound_connection(Listener1, Id1, fun(NoDpa) ->
                            await_outbound(Id1),
                            ?assertNotEqual(Ref1, outbound_ref(Port1)),
                            BeforeTimeout = snapshot(),
                            ?assertEqual(Readded, maps:get(version, BeforeTimeout)),
                            Started = now_ms(),
                            TimeoutWorker = apply_async(BeforeTimeout, RemoveFirst),
                            _ = receive_dpr(NoDpa),
                            ?assertEqual(BeforeTimeout, snapshot()),
                            relay(A, S2, Host2),
                            ?assertMatch({ok, #{outcome := applied}}, applied(TimeoutWorker)),
                            ?assert(
                                now_ms() - Started =<
                                    opendsc_service:shutdown_budget(runtime_environment(Fixture)) +
                                        1000
                            ),
                            ?assertEqual({error, closed}, gen_tcp:recv(NoDpa, 0, 1000)),
                            ?assertEqual(Ref2, outbound_ref(Port2)),
                            ?assertEqual([Ref2], transport_refs(connect)),
                            relay(A, S2, Host2)
                        end),
                        no_application_forward(B, now_ms() + 100)
                    end)
                end)
            end)
        end)
    end);
child_case(warm_condition_membership, Fixture) ->
    with_runtime(Fixture, alarm_test_settings(), fun(Ports, Before, A, B) ->
        Peer = {peer, <<"c">>},
        Realm = {realm, <<"candidate.example.net">>},
        await(fun() -> not condition_alarm(peer_down, {peer, <<"a">>}) end),
        Candidate0 = document([a, b, c]),
        Candidate = Candidate0#{
            <<"routes">> => maps:get(<<"routes">>, Candidate0) ++
                [#{<<"realm">> => <<"candidate.example.net">>, <<"peer_id">> => <<"c">>}]
        },
        Token = barrier(before_commit),
        Worker = apply_async(Before, Candidate),
        Gate = reached(Token),
        timer:sleep(150),
        ?assertNot(condition_alarm(peer_down, Peer)),
        ?assertNot(condition_alarm(realm_unreachable, Realm)),
        release(Gate, Token),
        ?assertMatch({ok, #{outcome := applied}}, applied(Worker)),
        ok = opendsc_config:test_hook(undefined),
        await(fun() ->
            condition_alarm(peer_down, Peer) andalso condition_alarm(realm_unreachable, Realm)
        end),
        Store = whereis(opendsc_alarm_store),
        Monitor = erlang:monitor(process, Store),
        exit(Store, kill),
        receive
            {'DOWN', Monitor, process, Store, _} -> ok
        after 3000 ->
            error(alarm_store_did_not_stop)
        end,
        await(fun() ->
            NewStore = whereis(opendsc_alarm_store),
            is_pid(NewStore) andalso NewStore =/= Store andalso is_pid(whereis(opendsc_alarm))
        end),
        await(fun() ->
            condition_alarm(peer_down, Peer) andalso condition_alarm(realm_unreachable, Realm)
        end),
        with_peer(maps:get(c, Ports), c, fun(C) ->
            await(fun() ->
                not condition_alarm(peer_down, Peer) andalso
                    not condition_alarm(realm_unreachable, Realm)
            end),
            reject_duplicate(maps:get(c, Ports), c),
            await(fun() -> condition_alarm(duplicate_peer_connection, Peer) end),
            timer:sleep(120),
            ?assertNot(condition_alarm(peer_down, Peer)),
            ?assertNot(condition_alarm(realm_unreachable, Realm)),
            Remove = apply_async(snapshot(), document([a, b])),
            Header = receive_dpr(C),
            ok = send_dpa(C, Header, <<"c.example.net">>),
            ?assertMatch({ok, #{outcome := applied}}, applied(Remove)),
            await(fun() ->
                not condition_alarm(peer_down, Peer) andalso
                    not condition_alarm(duplicate_peer_connection, Peer) andalso
                    not condition_alarm(realm_unreachable, Realm)
            end),
            ?assertEqual({error, invalid_alarm}, opendsc_alarm:raise(peer_down, Peer, major, #{})),
            ?assertEqual(
                {error, invalid_alarm},
                opendsc_alarm:raise(realm_unreachable, Realm, critical, #{})
            )
        end),
        relay(A, B)
    end);
child_case(warm_condition_generation, Fixture) ->
    with_runtime(
        Fixture#{initial_peers => [a, b, c]},
        alarm_test_settings(),
        fun(Ports, Before, A, B) ->
            Peer = {peer, <<"c">>},
            with_peer(maps:get(c, Ports), c, fun(_Old) ->
                await(fun() -> not condition_alarm(peer_down, Peer) end),
                Ref = listener_ref(Ports, c),
                ok = opendsc_registry:service_event(
                    {closed, Ref, {'CER', 5010, undefined, undefined}, {listen, []}}
                ),
                await(fun() -> condition_alarm(capabilities_exchange_failed, Peer) end)
            end),
            await(fun() -> condition_alarm(peer_down, Peer) end),
            Candidate = (document([a, b, c]))#{
                <<"peers">> => [peer(a), peer(b), (peer(c))#{<<"listener_id">> => <<"d">>}]
            },
            lists:foreach(
                fun(Decision) ->
                    Token = barrier(before_commit, Decision),
                    Watch = watch_peer_up(<<"c">>),
                    Worker = apply_async(Before, Candidate),
                    Gate = reached(Token),
                    with_peer(maps:get(d, Ports), c, fun(C) ->
                        Owner = observed_peer_up(Watch),
                        ok = opendsc_registry:peer_up(Owner),
                        reject_duplicate(maps:get(d, Ports), c),
                        timer:sleep(150),
                        ?assert(condition_alarm(peer_down, Peer)),
                        ?assert(condition_alarm(capabilities_exchange_failed, Peer)),
                        ?assertNot(condition_alarm(duplicate_peer_connection, Peer)),
                        release(Gate, Token),
                        case Decision of
                            {error, injected_failure} ->
                                Header = receive_dpr(C),
                                ok = send_dpa(C, Header, <<"c.example.net">>),
                                ?assertMatch(
                                    {error, #{reason := #{outcome := rolled_back}}},
                                    applied(Worker)
                                ),
                                ?assert(condition_alarm(peer_down, Peer)),
                                ?assert(condition_alarm(capabilities_exchange_failed, Peer)),
                                ?assertNot(condition_alarm(duplicate_peer_connection, Peer));
                            continue ->
                                ?assertMatch({ok, #{outcome := applied}}, applied(Worker)),
                                await(fun() ->
                                    not condition_alarm(peer_down, Peer) andalso
                                        not condition_alarm(capabilities_exchange_failed, Peer)
                                end)
                        end
                    end)
                end,
                [{error, injected_failure}, continue]
            ),
            relay(A, B)
        end
    );
child_case(warm_condition_hot_route, Fixture) ->
    with_runtime(
        Fixture#{initial_peers => [a, b, c]},
        alarm_test_settings(),
        fun(_Ports, Before, A, B) ->
            Peer = {peer, <<"c">>},
            Realm = {realm, <<"target.example.net">>},
            await(fun() ->
                condition_alarm(peer_down, Peer) andalso
                    not condition_alarm(realm_unreachable, Realm)
            end),
            Candidate = (document([a, b, c]))#{
                <<"routes">> => [
                    #{<<"realm">> => <<"target.example.net">>, <<"peer_id">> => <<"c">>}
                ]
            },
            {ok, #{version := Changed}} = test_apply(
                maps:get(version, Before), Candidate
            ),
            await(fun() -> condition_alarm(realm_unreachable, Realm) end),
            {ok, _} = test_apply(Changed, document([a, b, c])),
            await(fun() -> not condition_alarm(realm_unreachable, Realm) end),
            ?assert(condition_alarm(peer_down, Peer)),
            relay(A, B)
        end
    );
child_case(warm_condition_retry, Fixture) ->
    with_runtime(Fixture, alarm_test_settings(), fun(_Ports, Before, A, B) ->
        Peer = {peer, <<"c">>},
        Alarm = whereis(opendsc_alarm),
        true = unregister(opendsc_alarm),
        try
            {ok, #{version := Added}} = test_apply(
                maps:get(version, Before), document([a, b, c])
            ),
            await_condition_delivery_failure(now_ms() + 3000),
            {ok, _} = test_apply(Added, document([a, b])),
            ok = opendsc_registry:service_event(condition_barrier)
        after
            true = register(opendsc_alarm, Alarm)
        end,
        timer:sleep(1300),
        ?assertNot(condition_alarm(peer_down, Peer)),
        {ok, #{version := AddedAgain}} = test_apply(
            maps:get(version, snapshot()), document([a, b, c])
        ),
        await(fun() -> condition_alarm(peer_down, Peer) end),
        _ = logs(),
        true = unregister(opendsc_alarm),
        try
            {ok, _} = test_apply(AddedAgain, document([a, b])),
            await_condition_delivery_failure(now_ms() + 3000)
        after
            true = register(opendsc_alarm, Alarm)
        end,
        await(fun() -> not condition_alarm(peer_down, Peer) end),
        relay(A, B)
    end);
child_case(warm_condition_recovery_snapshot, Fixture) ->
    with_runtime(Fixture, alarm_test_settings(), fun(Ports, Before, A, B) ->
        Peer = {peer, <<"b">>},
        Realm = {realm, <<"target.example.net">>},
        await(fun() ->
            not condition_alarm(peer_down, Peer) andalso
                not condition_alarm(realm_unreachable, Realm)
        end),
        Revision = maps:get(<<"b">>, maps:get(peer_revisions, Before)),
        [Owner] = [
            Pid
         || Pid <- opendsc_registry:routing_owners(<<"b">>),
            opendsc_registry:routing_peer(Pid, <<"b">>, Revision)
        ],
        Ref = listener_ref(Ports, b),
        ok = opendsc_registry:service_event({watchdog, Ref, Owner, {okay, down}, []}),
        await(fun() ->
            condition_alarm(peer_down, Peer) andalso condition_alarm(realm_unreachable, Realm)
        end),
        ok = opendsc_registry:peer_up(Owner),
        await(fun() ->
            not condition_alarm(peer_down, Peer) andalso
                not condition_alarm(realm_unreachable, Realm)
        end),
        {ok, _} = test_apply(maps:get(version, Before), document([a, b])),
        ok = opendsc_registry:service_event(condition_barrier),
        timer:sleep(120),
        ?assertNot(condition_alarm(peer_down, Peer)),
        ?assertNot(condition_alarm(realm_unreachable, Realm)),
        relay(A, B)
    end);
child_case(candidate_before_peer_up, Fixture) ->
    with_runtime(Fixture, fun(Ports, Before, A, B) ->
        Parent = self(),
        ok = opendsc_diameter_cb:test_peer_up(fun(Owner, PeerId) ->
            case PeerId of
                <<"c">> ->
                    Parent ! {held_peer_up, Owner},
                    defer;
                _ ->
                    continue
            end
        end),
        Token = barrier(before_commit),
        Worker = apply_async(Before, document([a, b, c])),
        Gate = reached(Token),
        with_peer(maps:get(c, Ports), c, fun(Candidate) ->
            Owner =
                receive
                    {held_peer_up, Pid} -> Pid
                after 2000 -> error(peer_up_not_held)
                end,
            ?assertEqual(Before, snapshot()),
            reject_without_forward(Candidate, B, c),
            relay(A, B),
            release(Gate, Token),
            ?assertMatch({ok, #{outcome := applied}}, applied(Worker)),
            ?assert(
                opendsc_registry:routing_peer(
                    Owner, <<"c">>, maps:get(<<"c">>, maps:get(peer_revisions, snapshot()))
                )
            ),
            relay(Candidate, B),
            ok = opendsc_registry:peer_up(Owner),
            relay(Candidate, B)
        end)
    end);
child_case(same_id_replacement, Fixture) ->
    with_runtime(Fixture, fun(Ports, Before, A, B) ->
        [OldOwner] = opendsc_registry:routing_owners(<<"a">>),
        OldRevision = maps:get(<<"a">>, maps:get(peer_revisions, Before)),
        OldRef = listener_ref(Ports, a),
        Stable = listener_ref(Ports, b),
        Parent = self(),
        ok = opendsc_diameter_cb:test_peer_up(fun(Owner, Id) ->
            case Id of
                <<"a">> -> Parent ! {replacement_owner, Owner};
                _ -> ok
            end,
            continue
        end),
        Token = barrier(before_commit),
        Replacement = (peer(a))#{<<"listener_id">> => <<"c">>},
        Worker = apply_async(Before, (document([a, b]))#{<<"peers">> => [Replacement, peer(b)]}),
        dpr(A),
        Gate = reached(Token),
        ?assertEqual({error, closed}, gen_tcp:recv(A, 0, 1000)),
        with_peer(maps:get(c, Ports), a, fun(New) ->
            NewOwner =
                receive
                    {replacement_owner, Pid} -> Pid
                after 2000 -> error(replacement_not_observed)
                end,
            ?assertNotEqual(OldOwner, NewOwner),
            ?assertNot(opendsc_registry:routing_peer(NewOwner, <<"a">>, OldRevision)),
            reject_without_forward(New, B, a),
            release(Gate, Token),
            ?assertMatch({ok, #{outcome := applied}}, applied(Worker)),
            NewRevision = maps:get(<<"a">>, maps:get(peer_revisions, snapshot())),
            ?assertNotEqual(OldRevision, NewRevision),
            ?assertNot(opendsc_registry:routing_peer(NewOwner, <<"a">>, OldRevision)),
            ?assert(opendsc_registry:routing_peer(NewOwner, <<"a">>, NewRevision)),
            ok = opendsc_registry:service_event(
                {watchdog, OldRef, OldOwner, {okay, down}, []}
            ),
            ok = opendsc_registry:service_event({closed, OldRef, timeout, []}),
            ?assert(opendsc_registry:routing_peer(NewOwner, <<"a">>, NewRevision)),
            ?assertEqual(Stable, listener_ref(Ports, b)),
            relay(New, B)
        end)
    end);
child_case(pending_and_duplicate_join, Fixture) ->
    with_runtime(Fixture, fun(Ports, Before, A, B) ->
        {ok, Pending} = connect(maps:get(a, Ports)),
        {ok, Duplicate} = connect(maps:get(a, Ports)),
        try
            ok = gen_tcp:send(Duplicate, cer(a)),
            %% F1 FR-11: a duplicate inbound connection is closed without CEA.
            ?assertEqual({error, closed}, gen_tcp:recv(Duplicate, 0, 2000)),
            OldRef = listener_ref(Ports, a),
            Stable = listener_ref(Ports, b),
            Worker = apply_async(Before, document([b])),
            dpr(A),
            ?assertMatch({ok, #{outcome := applied}}, applied(Worker)),
            ?assertEqual({error, closed}, gen_tcp:recv(Pending, 0, 1000)),
            ?assert(
                lists:member(gen_tcp:recv(Duplicate, 0, 1000), [{error, closed}, {error, enotconn}])
            ),
            ?assertEqual(ok, opendsc_registry:await_transport(OldRef, now_ms() + 100)),
            ?assertEqual(Stable, listener_ref(Ports, b)),
            reject_unrouted(B, b)
        after
            ok = gen_tcp:close(Pending),
            ok = gen_tcp:close(Duplicate)
        end
    end);
child_case(queued_action_deadline, Fixture) ->
    with_runtime(Fixture, fun(Ports, _Before, A, B) ->
        Service = whereis(opendsc_service),
        Stable = listener_ref(Ports, b),
        ok = sys:suspend(Service),
        Deadline = now_ms() + 100,
        Request = {remove_peer, <<"b">>, Deadline},
        Parent = self(),
        _Caller = spawn(fun() ->
            Parent ! {queued_action_result, gen_server:call(Service, Request, infinity)}
        end),
        try
            await(
                fun() ->
                    case process_info(Service, messages) of
                        {messages, Messages} ->
                            lists:any(
                                fun
                                    ({'$gen_call', _, QueuedRequest}) ->
                                        QueuedRequest =:= Request;
                                    (_) ->
                                        false
                                end,
                                Messages
                            );
                        _ ->
                            false
                    end
                end,
                now_ms() + 1000
            ),
            timer:sleep(max(0, Deadline - now_ms() + 1))
        after
            ok = sys:resume(Service)
        end,
        receive
            {queued_action_result, {error, action_deadline_expired}} -> ok
        after 1000 ->
            error(queued_action_result_timeout)
        end,
        ?assertEqual(Stable, listener_ref(Ports, b)),
        relay(A, B)
    end);
child_case(late_start_result, Fixture) ->
    with_runtime(Fixture, #{dpa_timeout_ms => 1000, drain_timeout_ms => 1000}, fun(
        Ports, Before, A, B
    ) ->
        Stable = listener_ref(Ports, b),
        ?assertEqual(
            {error, action_deadline_expired},
            opendsc_service:remove_peer(<<"b">>, now_ms() - 1)
        ),
        ?assertEqual(Stable, listener_ref(Ports, b)),
        relay(A, B),
        {ok, Controller} = opendsc_config_fault_transport:plan([{delay, pass}]),
        ok = opendsc_service:test_transport(Controller),
        Parent = self(),
        ok = opendsc_config:test_hook(fun
            (restoration_failed, _) ->
                erlang:display(f10_fatal),
                Parent ! restoration_failed,
                continue;
            (_, _) ->
                continue
        end),
        Budget =
            opendsc_service:shutdown_budget(
                (runtime_environment(Fixture))#{
                    dpa_timeout_ms => 1000, drain_timeout_ms => 1000
                }
            ),
        Started = now_ms(),
        _ = apply_async(Before, document([a, b, c])),
        receive
            {fault_waiting, Controller, _} -> ok
        after 2000 -> error(start_not_delayed)
        end,
        ?assertEqual(Before, snapshot()),
        relay(A, B),
        timer:sleep(Budget + 100),
        ?assert(now_ms() - Started > Budget),
        Released = opendsc_config_fault_transport:release(Controller),
        ?assert(Released =:= ok orelse Released =:= {error, no_delayed_start}),
        receive
            restoration_failed -> observe_dispatch_fence(A, B)
        after 6000 -> error(node_did_not_fail_closed)
        end,
        await_fatal()
    end);
child_case(outbound_local_start, Fixture) ->
    with_runtime(Fixture, fun(Ports, Before, A, B) ->
        Closed = maps:get(c, Ports),
        assert_unbindable_local(Closed),
        assert_remote_refused(Closed),
        Unbindable = (outbound_peer(<<"out-local">>, Closed))#{
            <<"local_address">> => <<"192.0.2.1">>
        },
        Started = now_ms(),
        LocalResult =
            test_apply(
                maps:get(version, Before),
                (document([a, b]))#{<<"peers">> => [peer(a), peer(b), Unbindable]}
            ),
        ?assert(now_ms() - Started =< step_budget(Fixture) + 1000),
        LocalSnapshot = snapshot(),
        LocalRefs = transport_refs(connect),
        _ = await_peer_connect_failed(<<"out-local">>, <<"eaddrnotavail">>, now_ms() + 3000),
        relay(A, B),
        Refused = outbound_peer(<<"out-remote">>, Closed),
        Current = snapshot(),
        ?assertMatch(
            {ok, #{outcome := applied}},
            test_apply(
                maps:get(version, Current),
                (document([a, b]))#{<<"peers">> => [peer(a), peer(b), Refused]}
            )
        ),
        _ = await_peer_connect_failed(<<"out-remote">>, <<"econnrefused">>, now_ms() + 3000),
        ?assertMatch([_], transport_refs(connect)),
        ?assertMatch({error, #{reason := #{outcome := rolled_back}}}, LocalResult),
        ?assertEqual(Before, LocalSnapshot),
        ?assertEqual([], LocalRefs),
        relay(A, B)
    end);
child_case(Case, Fixture) when Case =:= authority_loss; Case =:= guard_loss ->
    with_runtime(Fixture, #{dpa_timeout_ms => 1000, drain_timeout_ms => 1000}, fun(
        _Ports, Before, A, B
    ) ->
        [Owner] = opendsc_registry:routing_owners(<<"a">>),
        Revision = maps:get(<<"a">>, maps:get(peer_revisions, Before)),
        Token = barrier({before_action, 1}),
        _ = apply_async(Before, document([a, b, c])),
        _ = reached(Token),
        erlang:display(f10_fatal),
        Victim =
            case Case of
                authority_loss -> opendsc_config;
                guard_loss -> opendsc_config_guard
            end,
        exit(whereis(Victim), kill),
        observe_fence(Owner, <<"a">>, Revision, A, B),
        await_fatal()
    end);
child_case(inverse_failure, Fixture) ->
    with_runtime(Fixture#{initial_peers => [a, b, d]}, fun(Ports, Before, A, B) ->
        with_peer(maps:get(d, Ports), d, fun(D) ->
            [Owner] = opendsc_registry:routing_owners(<<"d">>),
            Revision = maps:get(<<"d">>, maps:get(peer_revisions, Before)),
            {ok, Controller} = opendsc_config_fault_transport:plan([fail, inverse_fail]),
            ok = opendsc_service:test_transport(Controller),
            fatal_marker_hook(),
            _ = apply_async(Before, document([b, c, d])),
            dpr(A),
            observe_fence(Owner, <<"d">>, Revision, D, B),
            await_fatal()
        end)
    end);
child_case(rollback_inverse_failure, Fixture) ->
    with_runtime(Fixture#{initial_peers => [a, b, d]}, fun(Ports, Before, A, B) ->
        with_peer(maps:get(d, Ports), d, fun(D) ->
            Boot = maps:get(version, Before),
            Apply = apply_async(Before, document([b, c, d])),
            dpr(A),
            {ok, #{version := Current}} = applied(Apply),
            with_peer(maps:get(c, Ports), c, fun(C) ->
                [Owner] = opendsc_registry:routing_owners(<<"d">>),
                Revision = maps:get(<<"d">>, maps:get(peer_revisions, snapshot())),
                {ok, Controller} = opendsc_config_fault_transport:plan([fail, inverse_fail]),
                ok = opendsc_service:test_transport(Controller),
                fatal_marker_hook(),
                Parent = self(),
                Token = make_ref(),
                spawn(fun() -> Parent ! {Token, test_rollback(Current, Boot)} end),
                dpr(C),
                observe_fence(Owner, <<"d">>, Revision, D, B),
                await_fatal()
            end)
        end)
    end);
child_case(shutdown_during_warm, Fixture) ->
    with_runtime(Fixture, fun(_Ports, Before, _A, _B) ->
        {ok, Controller} = opendsc_config_fault_transport:plan([{delay, pass}]),
        ok = opendsc_service:test_transport(Controller),
        fatal_marker_hook(),
        _ = apply_async(Before, document([a, b, c])),
        receive
            {fault_waiting, Controller, _} -> ok
        after 2000 -> error(start_not_delayed)
        end,
        Parent = self(),
        spawn(fun() -> Parent ! {stopped, application:stop(opendsc)} end),
        receive
            {stopped, ok} ->
                ?assertEqual({error, not_ready}, opendsc_config:snapshot()),
                ?assertEqual(
                    [<<"a">>, <<"b">>],
                    [
                        maps:get(<<"id">>, P)
                     || P <- maps:get(
                            <<"peers">>,
                            json:decode(bytes(maps:get(diameter_file, Fixture)))
                        )
                    ]
                ),
                timer:sleep(?FATAL_BOUND + 100)
        after 12000 -> error(interrupted_shutdown_did_not_finish)
        end
    end);
child_case(warm_snapshot_traces, #{trace_seed := Seed} = Fixture) ->
    with_runtime(Fixture, fun(Ports, _Before, A, B) ->
        Trace = opendsc_config_snapshot_tests:generate_warm(Seed, 100),
        lists:foreach(
            fun(Step) ->
                erlang:display({f10_trace, Seed, Step}),
                warm_trace(Step, Ports, A, B)
            end,
            Trace
        ),
        erlang:display({f10_warm_traces_passed, Seed, length(Trace)}),
        ok
    end);
child_case(
    wildcard_inbound,
    #{wildcard_address := Wildcard, peer_address := Remote, connect_address := Address} = Fixture
) ->
    with_runtime(Fixture#{listener_addresses => #{c => Wildcard}}, fun(Ports, Before, A, B) ->
        Peer = (peer(c))#{<<"address">> => Remote, <<"local_address">> => Wildcard},
        Candidate = (document([a, b, c]))#{<<"peers">> => [peer(a), peer(b), Peer]},
        {ok, #{version := Added}} = test_apply(maps:get(version, Before), Candidate),
        {ok, Wrong} = connect(maps:get(c, Ports), Address),
        try
            ok = gen_tcp:send(Wrong, cer(b, Address)),
            {ok, #diameter_packet{msg = WrongCEA}} = opendsc_test_peer:recv(Wrong, 2000),
            ?assertEqual(3010, diameter_gen_base_rfc6733:'#get-'('Result-Code', WrongCEA))
        after
            ok = gen_tcp:close(Wrong)
        end,
        with_peer(maps:get(c, Ports), c, Address, fun(C) ->
            relay(C, B),
            Worker = apply_async(#{version => Added}, document([a, b])),
            dpr(C),
            ?assertMatch({ok, #{outcome := applied}}, applied(Worker)),
            ?assertEqual({error, closed}, gen_tcp:recv(C, 0, 1000)),
            relay(A, B)
        end)
    end);
child_case(policy_commit_retry, #{policy_change := Mode} = Fixture) ->
    with_runtime_without_initial_relay(Fixture, fun(Ports, Before, A, B) ->
        Retry = retry_document(),
        Initial = (screened_document([a, b, c, d]))#{
            <<"routes">> => maps:get(<<"routes">>, Retry)
        },
        {ok, #{version := Version}} = test_apply(maps:get(version, Before), Initial),
        with_peer(maps:get(c, Ports), c, fun(C) ->
            with_peer(maps:get(d, Ports), d, fun(D) ->
                RetryToken = hold_retry(),
                Hop = 4102,
                ok = gen_tcp:send(A, request(Hop, <<"target.example.net">>)),
                {ok, #diameter_packet{header = First}} = opendsc_test_peer:recv(C, 2000),
                send_relay_answer(C, First, 3004),
                {RetryWorker, Captured} = held_retry(RetryToken),
                Commands =
                    case Mode of
                        widen -> [316, 317];
                        revoke -> [317]
                    end,
                Updated = Initial#{
                    <<"partners">> => [
                        case maps:get(<<"id">>, Partner) of
                            <<"b">> -> Partner#{<<"commands">> => Commands};
                            _ -> Partner
                        end
                     || Partner <- maps:get(<<"partners">>, Initial)
                    ],
                    <<"routes">> => [
                        #{
                            <<"realm">> => <<"target.example.net">>, <<"peer_id">> => <<"d">>
                        }
                    ]
                },
                ?assertMatch({ok, #{version := V}} when V > Version, test_apply(Version, Updated)),
                ?assertEqual(
                    maps:get(revisions, Captured),
                    maps:get(peer_revisions, snapshot())
                ),
                RetryWorker ! {release_retry, RetryToken},
                Code =
                    case Mode of
                        widen ->
                            {ok, #diameter_packet{header = Second}} = opendsc_test_peer:recv(
                                B, 2000
                            ),
                            send_relay_answer(B, Second, 3001),
                            3001;
                        revoke ->
                            3004
                    end,
                {ok, #diameter_packet{header = Reply, msg = Answer}} =
                    opendsc_test_peer:recv(A, 2000),
                ?assertEqual(Hop, Reply#diameter_header.hop_by_hop_id),
                ?assertEqual(Code, diameter_gen_base_rfc6733:'#get-'('Result-Code', Answer)),
                ?assertEqual({error, timeout}, opendsc_test_peer:recv(B, 100)),
                ?assertEqual({error, timeout}, opendsc_test_peer:recv(C, 100)),
                ?assertEqual({error, timeout}, opendsc_test_peer:recv(D, 100)),
                ok = opendsc_diameter_cb:test_attempt(undefined),
                relay(A, D)
            end)
        end)
    end);
child_case(same_id_retry, Fixture) ->
    with_runtime_without_initial_relay(Fixture, fun(Ports, Before, A, B) ->
        {ok, #{version := BaselineVersion}} =
            test_apply(maps:get(version, Before), screened_document([a, b])),
        relay(A, B),
        {ok, #{version := Version}} =
            test_apply(BaselineVersion, retry_document()),
        with_peer(maps:get(c, Ports), c, fun(C) ->
            RetryToken = hold_retry(),
            Hop = 4101,
            ok = gen_tcp:send(A, request(Hop, <<"target.example.net">>)),
            {ok, #diameter_packet{header = First}} = opendsc_test_peer:recv(C, 2000),
            send_relay_answer(C, First, 3004),
            {RetryWorker, Captured} = held_retry(RetryToken),
            OldRevision = maps:get(<<"b">>, maps:get(revisions, Captured)),
            Replacement = (peer(b))#{<<"listener_id">> => <<"d">>},
            NewDocument = (screened_document([a, b, c]))#{
                <<"peers">> => [peer(a), Replacement, peer(c)]
            },
            Worker = apply_async(#{version => Version}, NewDocument),
            dpr(B),
            ?assertMatch({ok, #{outcome := applied}}, applied(Worker)),
            PeerUp = watch_peer_up(<<"b">>),
            with_peer(maps:get(d, Ports), b, fun(NewB) ->
                Owner = observed_peer_up(PeerUp),
                NewRevision = maps:get(<<"b">>, maps:get(peer_revisions, snapshot())),
                ?assertNotEqual(OldRevision, NewRevision),
                ?assert(opendsc_registry:routing_peer(Owner, <<"b">>, NewRevision)),
                ?assertNot(opendsc_registry:routing_peer(Owner, <<"b">>, OldRevision)),
                RetryWorker ! {release_retry, RetryToken},
                {ok, #diameter_packet{header = Reply, msg = Answer}} =
                    opendsc_test_peer:recv(A, 2000),
                ?assertEqual(Hop, Reply#diameter_header.hop_by_hop_id),
                ?assertEqual(3004, diameter_gen_base_rfc6733:'#get-'('Result-Code', Answer)),
                ?assertEqual({error, timeout}, opendsc_test_peer:recv(NewB, 100)),
                ?assertEqual({error, timeout}, opendsc_test_peer:recv(C, 100)),
                ok = opendsc_diameter_cb:test_attempt(undefined),
                relay(A, NewB)
            end)
        end)
    end);
child_case(publication_crash, #{crash_point := Point} = Fixture) ->
    with_runtime(Fixture, fun(_Ports, Before, _A, _B) ->
        {ok, #{version := Old, persisted := true}} =
            test_apply(maps:get(version, Before), document([a, b])),
        Hook = fun
            (At, _) when At =:= Point ->
                #{version := Current} = snapshot(),
                ?assert(Current > Old),
                write_private(crash_record(Fixture), io_lib:format("~tp.~n", [{Old, Current}])),
                erlang:display(f10_publication_crash),
                erlang:halt(75);
            (_, _) ->
                continue
        end,
        opendsc_config_store:with_io_test_hook(Hook, fun() ->
            test_apply(Old, changed_document(1))
        end),
        error(publication_crash_point_not_reached)
    end);
child_case(restart_after_crash, Fixture) ->
    {ok, [{Old, New}]} = file:consult(crash_record(Fixture)),
    start(runtime_environment(Fixture), Fixture),
    #{version := Active, operational := Operational} = snapshot(),
    ?assert(Active =:= Old orelse Active =:= New),
    ?assertEqual(
        case Active of
            Old -> 1;
            New -> 2
        end,
        length(maps:get(routes, Operational))
    ),
    Primary = json:decode(bytes(maps:get(diameter_file, Fixture))),
    ?assertEqual(Active, maps:get(<<"version">>, Primary)),
    lists:foreach(
        fun(#{<<"version">> := V, <<"sha256">> := Digest}) ->
            Document = json:decode(
                bytes(
                    filename:join([
                        maps:get(config_state_dir, Fixture),
                        "versions",
                        integer_to_list(V) ++ ".json"
                    ])
                )
            ),
            ?assertEqual(V, maps:get(<<"version">>, Document)),
            ?assertEqual(Digest, maps:get(<<"sha256">>, Document)),
            ?assertEqual(ok, opendsc_config_store:verify(Document, stored))
        end,
        maps:get(<<"history">>, Primary)
    );
child_case(peer_endpoint_stale_retry, Fixture) ->
    Ports = maps:get(ports, Fixture),
    Write = fun(_, _, _) -> ok end,
    Seed0 = schema1_two_peer_seed(Ports),
    {Token, _, Seed, Version, _Before} = seeded_audit_fixture(
        Fixture, Seed0, Write, #{config_persist_retry_ms => 2000}
    ),
    [PeerA, PeerB] = maps:get(<<"peers">>, Seed),
    Candidate1 = Seed#{
        <<"peers">> := [
            PeerA#{<<"local_port">> := maps:get(c, Ports)},
            PeerB
        ]
    },
    Point = {primary, temporary_open},
    Parent = self(),
    Hook = fun
        (At, Current) when At =:= Point ->
            Parent ! {persistence_fault, At, Current},
            {return, {error, enospc}};
        (_, _) ->
            continue
    end,
    _ = logs(),
    with_peer(maps:get(a, Ports), a, fun(A) ->
        with_peer(maps:get(b, Ports), b, fun(B) ->
            relay(A, B),
            {ok, #{version := First, persisted := false}} =
                opendsc_config_store:with_io_test_hook(Hook, fun() ->
                    audited_replacement_result(A, Token, Version, Candidate1)
                end),
            receive
                {persistence_fault, Point, First} -> ok
            after 1000 ->
                error(peer_endpoint_persistence_fault_not_reached)
            end,
            ?assertEqual(First, maps:get(version, snapshot())),
            ?assertEqual(maps:get(c, Ports), peer_local_port(<<"a">>, snapshot())),
            ?assert(is_reference(listener_ref(Ports, c))),
            await(fun() -> alarm(configuration_persistence_failed) end),
            FailureEvents = logs(),
            ?assertEqual([First], config_event_versions(<<"config.applied">>, FailureEvents)),
            ?assert(
                lists:member(
                    First, config_event_versions(<<"config.persistence_failed">>, FailureEvents)
                )
            ),
            ?assertEqual([], config_event_versions(<<"config.persisted">>, FailureEvents)),
            Candidate2 = Candidate1#{
                <<"peers">> := [
                    PeerA#{<<"local_port">> := maps:get(d, Ports)},
                    PeerB
                ]
            },
            _ = logs(),
            Latest = with_peer(maps:get(c, Ports), a, fun(NewA) ->
                relay(NewA, B),
                {ok, #{version := Latest, persisted := true}} =
                    audited_replacement_result(NewA, Token, First, Candidate2),
                ?assert(Latest > First),
                ?assertEqual(Latest, maps:get(version, snapshot())),
                ?assertEqual(maps:get(d, Ports), peer_local_port(<<"a">>, snapshot())),
                ?assert(is_reference(listener_ref(Ports, d))),
                ?assertEqual({error, econnrefused}, connect(maps:get(c, Ports))),
                Latest
            end),
            with_peer(maps:get(d, Ports), a, fun(NewA) -> relay(NewA, B) end),
            await_persisted(Latest),
            await(fun() -> not alarm(configuration_persistence_failed) end),
            timer:sleep(2200),
            ?assertEqual(
                Latest,
                maps:get(<<"version">>, json:decode(bytes(maps:get(diameter_file, Fixture))))
            ),
            RetryEvents = logs(),
            ?assertEqual([Latest], config_event_versions(<<"config.persisted">>, RetryEvents)),
            ?assertEqual([], config_event_versions(<<"config.persistence_failed">>, RetryEvents)),
            ?assertEqual([Latest], config_event_versions(<<"config.applied">>, RetryEvents))
        end)
    end);
child_case(storage_failure, #{fault_point := Point, visible_version := Visible} = Fixture) ->
    with_runtime(Fixture, fun(_Ports, Before, A, B) ->
        Previous = maps:get(version, Before),
        Recovery = bytes(maps:get(last_known_good, Fixture)),
        Parent = self(),
        Hook = fun
            (At, Version) when At =:= Point ->
                Parent ! {persistence_fault, At, Version},
                {return, {error, enospc}};
            (_, _) ->
                continue
        end,
        _ = logs(),
        New = opendsc_config_store:with_io_test_hook(Hook, fun() ->
            {ok, #{version := Applied, persisted := false}} =
                test_apply(Previous, changed_document(1)),
            receive
                {persistence_fault, Point, _} -> ok
            after 1000 -> error({persistence_fault_not_reached, Point})
            end,
            {ok, #{
                active_version := Applied,
                persisted_version := Previous,
                pending := Pending
            }} = opendsc_config:status(),
            case Point of
                {version, _} -> ?assertEqual([history, primary], lists:sort(Pending));
                _ -> ?assertMatch([_], Pending)
            end,
            Primary = json:decode(bytes(maps:get(diameter_file, Fixture))),
            ExpectedVisible =
                case Visible of
                    previous -> Previous;
                    current -> Applied
                end,
            ?assertEqual(ExpectedVisible, maps:get(<<"version">>, Primary)),
            ?assertEqual(ok, opendsc_config_store:verify(Primary, stored)),
            ?assertEqual(Recovery, bytes(maps:get(last_known_good, Fixture))),
            await(fun() -> alarm(configuration_persistence_failed) end),
            PendingEvents = logs(),
            ?assertEqual([Applied], config_event_versions(<<"config.applied">>, PendingEvents)),
            ?assert(
                lists:member(
                    Applied, config_event_versions(<<"config.persistence_failed">>, PendingEvents)
                )
            ),
            ?assertEqual([], config_event_versions(<<"config.persisted">>, PendingEvents)),
            await_alarm_transition(<<"alarm.raised">>, PendingEvents),
            relay(A, B),
            Applied
        end),
        await_persisted(New),
        await(fun() -> not alarm(configuration_persistence_failed) end),
        ?assertEqual(
            New, maps:get(<<"version">>, json:decode(bytes(maps:get(diameter_file, Fixture))))
        ),
        ?assertEqual(Recovery, bytes(maps:get(last_known_good, Fixture))),
        {ok, #{versions := [#{version := New, persisted := true}]}} = opendsc_config:history(),
        RetryEvents = logs(),
        ?assertEqual([], config_event_versions(<<"config.applied">>, RetryEvents)),
        ?assertEqual([New], config_event_versions(<<"config.persisted">>, RetryEvents)),
        await_alarm_transition(<<"alarm.cleared">>, RetryEvents),
        relay(A, B)
    end);
child_case(storage_failure_warm, Fixture) ->
    Ports = maps:get(ports, Fixture),
    Write = fun(_, _, _) -> ok end,
    Seed0 = schema1_two_peer_seed(Ports),
    {Token, _, Seed, Version, _Before} = seeded_audit_fixture(Fixture, Seed0, Write),
    [PeerA, PeerB] = maps:get(<<"peers">>, Seed),
    Candidate = Seed#{
        <<"peers">> := [
            PeerA#{<<"local_port">> := maps:get(c, Ports)},
            PeerB
        ]
    },
    PreviousPrimary = bytes(maps:get(diameter_file, Fixture)),
    Recovery = bytes(maps:get(last_known_good, Fixture)),
    Point = {primary, temporary_open},
    Parent = self(),
    Hook = fun
        (At, Current) when At =:= Point ->
            Parent ! {persistence_fault, At, Current},
            {return, {error, enospc}};
        (_, _) ->
            continue
    end,
    _ = logs(),
    with_peer(maps:get(a, Ports), a, fun(A) ->
        with_peer(maps:get(b, Ports), b, fun(B) ->
            relay(A, B),
            {ok, #{version := Applied, persisted := false}} =
                opendsc_config_store:with_io_test_hook(Hook, fun() ->
                    audited_replacement_result(A, Token, Version, Candidate)
                end),
            receive
                {persistence_fault, Point, Applied} -> ok
            after 1000 ->
                error(peer_endpoint_persistence_fault_not_reached)
            end,
            ?assertEqual(Applied, maps:get(version, snapshot())),
            ?assertEqual(maps:get(c, Ports), peer_local_port(<<"a">>, snapshot())),
            ?assert(is_reference(listener_ref(Ports, c))),
            {ok, #{
                active_version := Applied,
                persisted_version := Version,
                pending := Pending
            }} = opendsc_config:status(),
            ?assert(lists:member(primary, Pending)),
            Primary = json:decode(bytes(maps:get(diameter_file, Fixture))),
            ?assertEqual(PreviousPrimary, bytes(maps:get(diameter_file, Fixture))),
            ?assertEqual(ok, opendsc_config_store:verify(Primary, stored)),
            ?assertEqual(Recovery, bytes(maps:get(last_known_good, Fixture))),
            await(fun() -> alarm(configuration_persistence_failed) end),
            FailureEvents = logs(),
            ?assertEqual([Applied], config_event_versions(<<"config.applied">>, FailureEvents)),
            ?assert(
                lists:member(
                    Applied,
                    config_event_versions(<<"config.persistence_failed">>, FailureEvents)
                )
            ),
            ?assertEqual([], config_event_versions(<<"config.persisted">>, FailureEvents)),
            Ref = listener_ref(Ports, c),
            with_peer(maps:get(c, Ports), a, fun(NewA) -> relay(NewA, B) end),
            await_persisted(Applied),
            ?assertEqual(Ref, listener_ref(Ports, c)),
            ?assertEqual(
                Applied,
                maps:get(<<"version">>, json:decode(bytes(maps:get(diameter_file, Fixture))))
            ),
            ?assertEqual(Recovery, bytes(maps:get(last_known_good, Fixture))),
            await(fun() -> not alarm(configuration_persistence_failed) end),
            RetryEvents = logs(),
            ?assertEqual([], config_event_versions(<<"config.applied">>, RetryEvents)),
            ?assertEqual([Applied], config_event_versions(<<"config.persisted">>, RetryEvents))
        end)
    end);
child_case(fallback_untouched, Fixture) ->
    with_runtime(Fixture, fun(_Ports, Before, A, B) ->
        Recovery = bytes(maps:get(last_known_good, Fixture)),
        ?assertMatch(
            {ok, #{persisted := true}},
            test_apply(maps:get(version, Before), changed_document(1))
        ),
        ?assertEqual(Recovery, bytes(maps:get(last_known_good, Fixture))),
        stop_runtime(A, B),
        Broken = <<"synthetic corrupted primary">>,
        ok = file:write_file(maps:get(diameter_file, Fixture), Broken),
        start(runtime_environment(Fixture), Fixture),
        ok = start_fixture_audit(),
        ?assertEqual(
            maps:with([version, operational], Before),
            maps:with([version, operational], snapshot())
        ),
        {ok, #{source := last_known_good}} = opendsc_config:status(),
        await(fun() -> alarm(configuration_last_known_good) end),
        timer:sleep(350),
        ?assertEqual(Broken, bytes(maps:get(diameter_file, Fixture))),
        {ok, #{version := Repaired, persisted := true}} =
            test_apply(maps:get(version, Before), document([a, b])),
        ?assert(Repaired > maps:get(version, Before)),
        await(fun() -> not alarm(configuration_last_known_good) end)
    end);
child_case(fallback_rollback_repair, Fixture) ->
    with_runtime(Fixture, fun(_Ports, Before, A, B) ->
        Boot = maps:get(version, Before),
        {ok, #{persisted := true}} = test_apply(Boot, changed_document(1)),
        stop_runtime(A, B),
        Broken = <<"synthetic corrupted primary">>,
        ok = file:write_file(maps:get(diameter_file, Fixture), Broken),
        start(runtime_environment(Fixture), Fixture),
        ok = start_fixture_audit(),
        {ok, #{source := last_known_good, active_version := Recovery}} =
            opendsc_config:status(),
        ?assertEqual(Boot, Recovery),
        await(fun() -> alarm(configuration_last_known_good) end),
        Result = opendsc_config_store:with_io_test_hook(
            fun
                ({primary, temporary_open}, _) -> {return, {error, enospc}};
                (_, _) -> continue
            end,
            fun() -> test_rollback(Recovery, Recovery) end
        ),
        {ok, #{version := New, persisted := false, rollback_source := Recovery}} = Result,
        await(fun() -> alarm(configuration_persistence_failed) end),
        ?assert(alarm(configuration_last_known_good)),
        ?assertEqual(Broken, bytes(maps:get(diameter_file, Fixture))),
        await_persisted(New),
        await(fun() ->
            not alarm(configuration_persistence_failed) andalso
                not alarm(configuration_last_known_good)
        end),
        {ok, #{source := primary, active_version := New, persisted_version := New}} =
            opendsc_config:status(),
        ?assert(New > Recovery)
    end);
child_case(neither_source, Fixture) ->
    with_runtime(Fixture, fun(_Ports, _Before, A, B) ->
        stop_runtime(A, B),
        ok = file:write_file(maps:get(diameter_file, Fixture), <<"invalid primary">>),
        ok = file:write_file(maps:get(last_known_good, Fixture), <<"invalid recovery">>),
        configure(runtime_environment(Fixture)),
        ?assertMatch({error, _}, application:ensure_all_started(opendsc)),
        ?assertEqual({error, not_ready}, opendsc_config:snapshot()),
        ?assertEqual(undefined, whereis(opendsc_service))
    end);
child_case(startup_promotion, Fixture) ->
    with_runtime(Fixture, fun(Ports, Before, A, B) ->
        Recovery = bytes(maps:get(last_known_good, Fixture)),
        {ok, #{version := New, persisted := true}} =
            test_apply(maps:get(version, Before), changed_document(1)),
        ?assertEqual(Recovery, bytes(maps:get(last_known_good, Fixture))),
        stop_runtime(A, B),
        {ok, Occupied} = gen_tcp:listen(
            maps:get(a, Ports), [{ip, ?IP}, {active, false}, {reuseaddr, true}]
        ),
        try
            configure(runtime_environment(Fixture)),
            ?assertMatch({error, _}, application:ensure_all_started(opendsc)),
            ?assertEqual(Recovery, bytes(maps:get(last_known_good, Fixture)))
        after
            ok = gen_tcp:close(Occupied)
        end,
        start(runtime_environment(Fixture), Fixture),
        await(fun() -> recovery_version(Fixture) =:= New end),
        ?assert(lists:keymember(opendsc, 1, application:which_applications()))
    end);
child_case(startup_resource_fallback, Fixture) ->
    with_runtime(Fixture, fun(Ports, Before, A, B) ->
        Recovery = bytes(maps:get(last_known_good, Fixture)),
        Candidate = (document([a, b, c]))#{
            <<"routes">> => [#{<<"realm">> => <<"target.example.net">>, <<"peer_id">> => <<"c">>}]
        },
        {ok, #{version := New, persisted := true}} =
            test_apply(maps:get(version, Before), Candidate),
        Primary = bytes(maps:get(diameter_file, Fixture)),
        stop_runtime(A, B),
        {ok, Occupied} = gen_tcp:listen(
            maps:get(c, Ports), [{ip, ?IP}, {active, false}, {reuseaddr, true}]
        ),
        try
            configure(runtime_environment(Fixture)),
            ?assertMatch({ok, _}, application:ensure_all_started(opendsc)),
            await(fun() -> alarm(configuration_last_known_good) end),
            ?assertEqual(Recovery, bytes(maps:get(last_known_good, Fixture))),
            ?assertEqual(Primary, bytes(maps:get(diameter_file, Fixture))),
            {ok, #{source := last_known_good, active_version := RecoveryVersion}} =
                opendsc_config:status(),
            ?assert(RecoveryVersion < New),
            with_peer(maps:get(a, Ports), a, fun(RecoveredA) ->
                with_peer(maps:get(b, Ports), b, fun(RecoveredB) ->
                    relay(RecoveredA, RecoveredB)
                end)
            end)
        after
            ok = gen_tcp:close(Occupied)
        end
    end);
child_case(startup_legacy_managed_primary, Fixture) ->
    with_runtime(Fixture, fun(Ports, Before, A, B) ->
        stop_runtime(A, B),
        LegacyMap = #{
            <<"a">> => <<"tcp-primary">>,
            <<"b">> => <<"b">>,
            <<"unused-peer">> => <<"d">>
        },
        Current = legacy_stored_document(5, [a, b], <<"b">>, 2),
        Older = legacy_stored_document(4, [a], <<"a">>, 1),
        CurrentBytes = opendsc_config_store:canonical(Current),
        OlderBytes = opendsc_config_store:canonical(Older),
        Primary = Current#{
            <<"history">> => [
                maps:with([<<"version">>, <<"sha256">>], Current),
                maps:with([<<"version">>, <<"sha256">>], Older)
            ]
        },
        VersionsDir = filename:join(maps:get(config_state_dir, Fixture), "versions"),
        lists:foreach(
            fun(Document) ->
                Path = filename:join(
                    VersionsDir,
                    integer_to_list(maps:get(<<"version">>, Document)) ++ ".json"
                ),
                ok = file:write_file(Path, opendsc_config_store:canonical(Document)),
                ok = file:change_mode(Path, 8#600)
            end,
            [Current, Older]
        ),
        ?assertEqual(CurrentBytes, bytes(filename:join(VersionsDir, "5.json"))),
        ?assertEqual(OlderBytes, bytes(filename:join(VersionsDir, "4.json"))),
        PrimaryBytes = opendsc_config_store:canonical(Primary),
        ok = file:write_file(maps:get(diameter_file, Fixture), PrimaryBytes),
        _ = logs(),
        Environment0 = runtime_environment(Fixture),
        Environment = Environment0#{
            legacy_inbound_listener_map => LegacyMap,
            tcp_listeners => [
                #{
                    id => <<"tcp-primary">>,
                    addresses => [<<"127.0.0.1">>],
                    port => maps:get(primary, Ports)
                }
                | maps:get(tcp_listeners, Environment0)
            ]
        },
        start(Environment, Fixture),
        {ok, #{source := last_known_good, active_version := Version}} = opendsc_config:status(),
        ?assertEqual(maps:get(version, Before), Version),
        ?assertEqual(PrimaryBytes, bytes(maps:get(diameter_file, Fixture))),
        ?assertEqual(CurrentBytes, bytes(filename:join(VersionsDir, "5.json"))),
        ?assertEqual(OlderBytes, bytes(filename:join(VersionsDir, "4.json"))),
        ?assertEqual([], config_event_versions(<<"config.migrated">>, logs())),
        with_peer(maps:get(a, Ports), a, fun(RecoveredA) ->
            with_peer(maps:get(b, Ports), b, fun(RecoveredB) ->
                relay(RecoveredA, RecoveredB)
            end)
        end)
    end);
child_case(capture_warm_peer_configuration, Fixture) ->
    Directory = filename:join(maps:get(directory, Fixture), "captures"),
    ok = file:make_dir(Directory),
    ok = file:change_mode(Directory, 8#700),
    SctpPort = maps:get(d, maps:get(ports, Fixture)),
    Listener = #{id => <<"sctp-spare">>, addresses => [<<"127.0.0.1">>], port => SctpPort},
    with_runtime(
        Fixture,
        #{capture_directory => Directory, sctp_listeners => [Listener]},
        fun(_Ports, Before, A, B) ->
            {ok, MetricsSnapshot} = opendsc:metrics_snapshot(),
            ?assertEqual(maps:get(version, Before), maps:get(version, MetricsSnapshot)),
            ?assert(lists:member(<<"ulr">>, maps:get(command_names, MetricsSnapshot))),
            ?assertEqual(
                {error, not_found},
                opendsc_capture:start_capture(<<"c">>, <<"operator">>, masked, 10000)
            ),
            {ok, #{version := V2}} = test_apply(
                maps:get(version, Before), document([a, b, c])
            ),
            assert_capture_transport(Directory, <<"c">>, tcp),
            {ok, #{version := V3}} = test_apply(V2, document([a, b])),
            ?assertEqual(
                {error, not_found},
                opendsc_capture:start_capture(<<"c">>, <<"operator">>, masked, 10000)
            ),
            case opendsc_sctp_params:availability() of
                ok ->
                    Candidate = (document([a, b, c]))#{
                        <<"peers">> => [peer(a), peer(b), sctp_spare_peer(c)]
                    },
                    {ok, _} = test_apply(V3, Candidate),
                    assert_capture_transport(Directory, <<"c">>, sctp);
                {error, _} ->
                    ok
            end,
            relay(A, B)
        end
    );
child_case(capture_supervised_restart, Fixture) ->
    Directory = filename:join(maps:get(directory, Fixture), "captures"),
    ok = file:make_dir(Directory),
    ok = file:change_mode(Directory, 8#700),
    with_runtime(Fixture, #{capture_directory => Directory}, fun(_Ports, _Before, A, B) ->
        Service = whereis(opendsc_service),
        Capture = whereis(opendsc_capture),
        {ok, _} = opendsc_capture:start_capture(<<"a">>, <<"operator">>, masked, 10000),
        {ok, [_File, _Sidecar]} = file:list_dir(Directory),
        exit(Capture, kill),
        await(fun() ->
            is_pid(whereis(opendsc_capture)) andalso whereis(opendsc_capture) =/= Capture
        end),
        ?assertEqual({ok, none}, opendsc_capture:status()),
        ?assertEqual({ok, []}, file:list_dir(Directory)),
        ?assertEqual(Service, whereis(opendsc_service)),
        relay(A, B),
        {ok, Started} = opendsc_capture:start_capture(<<"a">>, <<"operator">>, masked, 10000),
        {ok, _} = opendsc_capture:stop_capture(
            maps:get(capture_id, Started), <<"operator">>, false
        ),
        MovedDirectory = Directory ++ "-temporarily-unavailable",
        ok = file:rename(Directory, MovedDirectory),
        SecondCapture = whereis(opendsc_capture),
        exit(SecondCapture, kill),
        await(fun() ->
            is_pid(whereis(opendsc_capture)) andalso whereis(opendsc_capture) =/= SecondCapture
        end),
        ?assertEqual({error, unavailable}, opendsc_capture:status()),
        ?assertEqual(Service, whereis(opendsc_service)),
        relay(A, B),
        ok = file:rename(MovedDirectory, Directory)
    end);
child_case(audit_supervisor_restarts_runtime, Fixture) ->
    with_runtime(Fixture, fun(Ports, _Before, A, B) ->
        Config = whereis(opendsc_config),
        Audit = whereis(opendsc_audit_sup),
        Service = whereis(opendsc_service),
        Capture = whereis(opendsc_capture),
        exit(Audit, kill),
        dpr(A),
        dpr(B),
        await(fun() ->
            is_pid(whereis(opendsc_audit_sup)) andalso whereis(opendsc_audit_sup) =/= Audit andalso
                is_pid(whereis(opendsc_service)) andalso whereis(opendsc_service) =/= Service andalso
                is_pid(whereis(opendsc_capture)) andalso whereis(opendsc_capture) =/= Capture
        end),
        ?assertEqual(Config, whereis(opendsc_config)),
        with_peer(maps:get(a, Ports), a, fun(RestartedA) ->
            with_peer(maps:get(b, Ports), b, fun(RestartedB) ->
                relay(RestartedA, RestartedB)
            end)
        end)
    end);
child_case(audit_owner_restarts_runtime, Fixture) ->
    with_runtime(Fixture, fun(Ports, _Before, A, B) ->
        ok = supervisor:terminate_child(opendsc_audit_sup, audit),
        ok = start_fixture_audit(permanent),
        Config = whereis(opendsc_config),
        Audit = whereis(opendsc_audit_sup),
        Service = whereis(opendsc_service),
        Capture = whereis(opendsc_capture),
        Owner = whereis(opendsc_audit),
        true = is_pid(Owner),
        exit(Owner, kill),
        dpr(A),
        dpr(B),
        await(fun() ->
            is_pid(whereis(opendsc_audit_sup)) andalso whereis(opendsc_audit_sup) =/= Audit andalso
                is_pid(whereis(opendsc_service)) andalso whereis(opendsc_service) =/= Service andalso
                is_pid(whereis(opendsc_capture)) andalso whereis(opendsc_capture) =/= Capture
        end),
        ?assertEqual(Config, whereis(opendsc_config)),
        with_peer(maps:get(a, Ports), a, fun(RestartedA) ->
            with_peer(maps:get(b, Ports), b, fun(RestartedB) ->
                relay(RestartedA, RestartedB)
            end)
        end)
    end);
child_case(service_crash_restarts_runtime, Fixture) ->
    with_runtime(Fixture, fun(Ports, _Before, _A, _B) ->
        Config = whereis(opendsc_config),
        Audit = whereis(opendsc_audit_sup),
        Service = whereis(opendsc_service),
        Capture = whereis(opendsc_capture),
        exit(Service, kill),
        await(fun() ->
            is_pid(whereis(opendsc_audit_sup)) andalso whereis(opendsc_audit_sup) =/= Audit andalso
                is_pid(whereis(opendsc_service)) andalso whereis(opendsc_service) =/= Service andalso
                is_pid(whereis(opendsc_capture)) andalso whereis(opendsc_capture) =/= Capture
        end),
        ?assertEqual(Config, whereis(opendsc_config)),
        with_peer(maps:get(a, Ports), a, fun(RestartedA) ->
            with_peer(maps:get(b, Ports), b, fun(RestartedB) ->
                relay(RestartedA, RestartedB)
            end)
        end)
    end);
child_case(doic_registry_loss_fails_closed, Fixture) ->
    with_runtime(Fixture, fun(_Ports, Before, _A, _B) ->
        Parent = self(),
        ok = opendsc_config:test_hook(fun
            ({before_doic_publication, _}, _) ->
                Parent ! {doic_transition, self()},
                receive continue -> continue end;
            (_, _) ->
                continue
        end),
        Apply = apply_async(Before, document([a, b, c])),
        Manager =
            receive
                {doic_transition, Pid} -> Pid
            after 3000 -> error(doic_transition_not_entered)
            end,
        ?assertEqual({error, transitioning}, opendsc_registry:doic_publication_status()),
        ?assertEqual(Before, snapshot()),
        Registry = whereis(opendsc_registry),
        Monitor = monitor(process, Registry),
        erlang:display(f10_fatal),
        exit(Registry, kill),
        receive
            {'DOWN', Monitor, process, Registry, _} -> ok
        after 1000 -> error(registry_not_stopped)
        end,
        Manager ! continue,
        await(fun() ->
            try opendsc_config_guard:dispatch_allowed() of
                false -> true;
                _ -> false
            catch
                exit:_ -> true
            end
        end),
        erlang:display(f10_dispatch_fenced),
        receive
            {Apply, {ok, _}} -> error(uncertain_publication_reported_success);
            {Apply, _} -> ok
        after 100 -> ok
        end,
        await_fatal()
    end);
child_case(registry_restart_after_apply, Fixture) ->
    with_runtime(Fixture, fun(Ports, Before, A, B) ->
        Candidate0 = document([a, b, c]),
        Candidate = Candidate0#{
            <<"routes">> => [
                #{<<"realm">> => <<"target.example.net">>, <<"peer_id">> => <<"c">>}
            ]
        },
        {ok, #{version := Applied, persisted := true}} =
            test_apply(maps:get(version, Before), Candidate),
        Registry = whereis(opendsc_registry),
        Service = whereis(opendsc_service),
        RegistryMonitor = erlang:monitor(process, Registry),
        ServiceMonitor = erlang:monitor(process, Service),
        exit(Registry, kill),
        dpr(A),
        dpr(B),
        receive
            {'DOWN', RegistryMonitor, process, Registry, _} -> ok
        after 3000 ->
            error(registry_did_not_restart)
        end,
        receive
            {'DOWN', ServiceMonitor, process, Service, _} -> ok
        after 6000 ->
            error(service_did_not_restart)
        end,
        await(fun() ->
            is_pid(whereis(opendsc_registry)) andalso
                whereis(opendsc_registry) =/= Registry andalso
                is_pid(whereis(opendsc_service)) andalso
                whereis(opendsc_service) =/= Service
        end),
        ?assertEqual(Applied, maps:get(version, snapshot())),
        ?assertEqual({ok, Applied}, opendsc_registry:doic_publication_status()),
        with_peer(maps:get(a, Ports), a, fun(RestartedA) ->
            with_peer(maps:get(c, Ports), c, fun(RestartedC) ->
                relay(RestartedA, RestartedC, <<"c.example.net">>)
            end)
        end)
    end);
child_case(rollback_incompatible_resources, Fixture) ->
    with_runtime(Fixture#{initial_peers => [a, b, d]}, fun(Ports, Before, A, B) ->
        Boot = maps:get(version, Before),
        {ok, #{version := Current}} = test_apply(Boot, document([a, b])),
        CurrentSnapshot = snapshot(),
        {ok, Occupied} = gen_tcp:listen(
            maps:get(d, Ports), [{ip, ?IP}, {active, false}, {reuseaddr, true}]
        ),
        try
            ?assertMatch(
                {error, #{reason := #{outcome := rolled_back}}},
                test_rollback(Current, Boot)
            ),
            ?assertEqual(CurrentSnapshot, snapshot()),
            ?assertEqual([a, b], installed(Ports)),
            relay(A, B)
        after
            ok = gen_tcp:close(Occupied)
        end
    end);
child_case(recovery_obligation, Fixture) ->
    with_runtime(Fixture, fun(_Ports, Before, A, B) ->
        Recovery = bytes(maps:get(last_known_good, Fixture)),
        {ok, #{version := Boot, persisted := true}} =
            test_apply(maps:get(version, Before), changed_document(1)),
        stop_runtime(A, B),
        Latest = opendsc_config_store:with_io_test_hook(
            fun
                ({lkg, temporary_open}, _) -> {return, {error, enospc}};
                (_, _) -> continue
            end,
            fun() ->
                start(runtime_environment(Fixture), Fixture),
                ok = start_fixture_audit(),
                ?assertEqual(Boot, maps:get(version, snapshot())),
                await(fun() -> alarm(configuration_persistence_failed) end),
                ?assertEqual(Recovery, bytes(maps:get(last_known_good, Fixture))),
                {ok, #{version := New, persisted := false}} =
                    test_apply(Boot, changed_document(2)),
                ?assertEqual(
                    New,
                    maps:get(<<"version">>, json:decode(bytes(maps:get(diameter_file, Fixture))))
                ),
                New
            end
        ),
        await_persisted(Latest),
        ?assertEqual(Boot, recovery_version(Fixture)),
        ?assertEqual(
            Latest,
            maps:get(<<"version">>, json:decode(bytes(maps:get(diameter_file, Fixture))))
        ),
        await(fun() -> not alarm(configuration_persistence_failed) end)
    end);
child_case(history_pending_rollback, Fixture) ->
    with_runtime(Fixture, fun(_Ports, Before, A, B) ->
        Boot = maps:get(version, Before),
        Recovery = bytes(maps:get(last_known_good, Fixture)),
        Versions = lists:foldl(
            fun(Index, Acc) ->
                {ok, #{version := New, persisted := true}} =
                    test_apply(hd(Acc), changed_document(Index)),
                [New | Acc]
            end,
            [Boot],
            lists:seq(1, 5)
        ),
        {ok, #{versions := Retained, last_known_good := #{version := Boot}}} =
            opendsc_config:history(),
        ?assertEqual(lists:sublist(Versions, 3), [maps:get(version, V) || V <- Retained]),
        {ok, Export} = opendsc_config:export(Boot),
        #{operational := #{peers := [#{local_identity := PrimaryIdentity} | _]}} = Before,
        Context = #{primary_identity => PrimaryIdentity},
        {ok, RecoveryOperational, _} = opendsc_config_schema:decode(Recovery, Context),
        {ok, ExportOperational, _} = opendsc_config_schema:decode(Export, Context),
        ?assertEqual(
            maps:without([management_users], RecoveryOperational),
            maps:without([management_users], ExportOperational)
        ),
        ?assertEqual(Recovery, bytes(maps:get(last_known_good, Fixture))),
        Latest = opendsc_config_store:with_io_test_hook(
            fun
                ({primary, temporary_open}, _) -> {return, {error, enospc}};
                (_, _) -> continue
            end,
            fun() ->
                {ok, #{version := New, persisted := false, rollback_source := Boot}} =
                    test_rollback(hd(Versions), Boot),
                ?assert(New > hd(Versions)),
                ?assertEqual(maps:get(operational, Before), maps:get(operational, snapshot())),
                ?assertMatch(
                    {error, #{reason := {version_conflict, New}}},
                    test_rollback(hd(Versions), Boot)
                ),
                reject_realm(A, changed_realm(5)),
                ?assertEqual({error, timeout}, opendsc_test_peer:recv(B, 100)),
                relay(A, B),
                New
            end
        ),
        await_persisted(Latest)
    end).

warm_trace({hot, Index}, _Ports, A, B) ->
    Before = snapshot(),
    {ok, #{version := Version}} = test_apply(
        maps:get(version, Before), changed_document(Index)
    ),
    Hop = 5000 + Index,
    ok = gen_tcp:send(A, request(Hop, changed_realm(Index))),
    {ok, #diameter_packet{header = Header}} = opendsc_test_peer:recv(B, 2000),
    {ok, #{version := Next}} = test_apply(Version, document([a, b])),
    ?assert(Next > Version),
    send_relay_answer(B, Header, 2001),
    {ok, #diameter_packet{header = Reply}} = opendsc_test_peer:recv(A, 2000),
    ?assertEqual(Hop, Reply#diameter_header.hop_by_hop_id),
    reject_realm(A, changed_realm(Index), [3003]),
    ?assertEqual({error, timeout}, opendsc_test_peer:recv(B, 20));
warm_trace({invalid, _Index}, Ports, A, B) ->
    Before = snapshot(),
    Intent = transport_intent(Ports),
    Invalid = (document([a, b]))#{
        <<"routes">> => [#{<<"realm">> => <<"failed.example.net">>, <<"peer_id">> => <<"missing">>}]
    },
    ?assertMatch(
        {error, #{reason := #{outcome := rejected}}}, test_apply(maps:get(version, Before), Invalid)
    ),
    ?assertEqual(Before, snapshot()),
    ?assertEqual(Intent, transport_intent(Ports)),
    reject_realm(A, <<"failed.example.net">>, [3003]),
    relay(A, B);
warm_trace({compensated, _Index}, Ports, A, B) ->
    Before = snapshot(),
    Parent = self(),
    Token = make_ref(),
    ok = opendsc_config:test_hook(fun
        (before_commit, _) ->
            Parent ! {compensation_held, self(), Token},
            receive
                {release_compensation, Token} -> {error, injected_action_failure}
            after 10000 -> error(compensation_barrier_timeout)
            end;
        (_, _) ->
            continue
    end),
    Worker = apply_async(Before, document([a, b, c])),
    Gate =
        receive
            {compensation_held, Pid, Token} -> Pid
        after 2000 -> error(compensation_not_held)
        end,
    with_peer(maps:get(c, Ports), c, fun(C) ->
        ?assertEqual(Before, snapshot()),
        reject_without_forward(C, B, c),
        relay(A, B),
        Gate ! {release_compensation, Token},
        dpr(C),
        ?assertMatch({error, #{reason := #{outcome := rolled_back}}}, applied(Worker)),
        ?assertEqual(Before, snapshot()),
        ?assertEqual([a, b], installed(Ports)),
        ?assertEqual({error, closed}, gen_tcp:recv(C, 0, 1000))
    end),
    ok = opendsc_config:test_hook(undefined),
    relay(A, B);
warm_trace({same_id, _Index}, Ports, A, B) ->
    {ok, #{version := Added}} = test_apply(
        maps:get(version, snapshot()), document([a, b, c])
    ),
    with_peer(maps:get(c, Ports), c, fun(C) ->
        relay(C, B),
        Before = snapshot(),
        OldRevision = maps:get(<<"c">>, maps:get(peer_revisions, Before)),
        Token = barrier(before_commit),
        Replacement = (peer(c))#{<<"listener_id">> => <<"d">>},
        Candidate = (document([a, b, c]))#{
            <<"peers">> => [peer(a), peer(b), Replacement]
        },
        Worker = apply_async(#{version => Added}, Candidate),
        dpr(C),
        Gate = reached(Token),
        PeerUp = watch_peer_up(<<"c">>),
        with_peer(maps:get(d, Ports), c, fun(NewC) ->
            Owner = observed_peer_up(PeerUp),
            ?assertNot(opendsc_registry:routing_peer(Owner, <<"c">>, OldRevision)),
            reject_without_forward(NewC, B, c),
            ?assertEqual(Before, snapshot()),
            release(Gate, Token),
            ?assertMatch({ok, #{outcome := applied}}, applied(Worker)),
            NewRevision = maps:get(<<"c">>, maps:get(peer_revisions, snapshot())),
            ?assertNotEqual(OldRevision, NewRevision),
            ?assert(opendsc_registry:routing_peer(Owner, <<"c">>, NewRevision)),
            ?assertNot(opendsc_registry:routing_peer(Owner, <<"c">>, OldRevision)),
            relay(NewC, B),
            ok = opendsc_config:test_hook(undefined),
            Remove = apply_async(snapshot(), document([a, b])),
            dpr(NewC),
            ?assertMatch({ok, #{outcome := applied}}, applied(Remove))
        end)
    end),
    relay(A, B).

send_relay_answer(Socket, Header, Code) ->
    #diameter_packet{bin = Answer} = diameter_codec:encode(diameter_gen_relay, [
        Header#diameter_header{is_request = false, is_error = Code >= 3000},
        #diameter_avp{code = 268, is_mandatory = true, data = <<Code:32>>},
        #diameter_avp{code = 264, is_mandatory = true, data = <<"synthetic.example.net">>},
        #diameter_avp{code = 296, is_mandatory = true, data = <<"example.net">>}
    ]),
    gen_tcp:send(Socket, Answer).

assert_capture_transport(Directory, Peer, Transport) ->
    {ok, Started} = opendsc_capture:start_capture(Peer, <<"operator">>, masked, 10000),
    CaptureId = maps:get(capture_id, Started),
    Path = filename:join(Directory, binary_to_list(<<"capture-", CaptureId/binary, ".meta">>)),
    {ok, Data} = file:read_file(Path),
    ?assertMatch(#{transport := Transport}, binary_to_term(Data, [safe])),
    {ok, _} = opendsc_capture:stop_capture(CaptureId, <<"operator">>, false),
    ok.

with_runtime(Fixture, Fun) ->
    with_runtime(Fixture, #{}, Fun).

with_runtime(Fixture, Overrides, Fun) ->
    Ports = maps:get(ports, Fixture),
    ok = application:set_env(opendsc, fixture_peer_ports, Ports),
    Environment = maps:merge(runtime_environment(Fixture), Overrides),
    InitialPeers = maps:get(initial_peers, Fixture, [a, b]),
    Seed = seed_document(InitialPeers, Ports),
    ok = opendsc_config_test_support:write_document(Fixture, Seed),
    start(Environment, Fixture),
    ok = start_fixture_audit(),
    {ok, SeedSnapshot} = opendsc_config:snapshot(),
    {ok, #{persisted := true}} =
        test_apply(maps:get(version, SeedSnapshot), Seed),
    ok = application:stop(opendsc),
    start(Environment, Fixture),
    ok = start_fixture_audit(),
    Before = snapshot(),
    with_peer(maps:get(a, Ports), a, fun(A) ->
        with_peer(maps:get(b, Ports), b, fun(B) ->
            relay(A, B),
            Fun(Ports, Before, A, B)
        end)
    end).

with_runtime_without_initial_relay(Fixture, Fun) ->
    Ports = maps:get(ports, Fixture),
    ok = application:set_env(opendsc, fixture_peer_ports, Ports),
    Seed = seed_document(maps:get(initial_peers, Fixture, [a, b]), Ports),
    ok = opendsc_config_test_support:write_document(Fixture, Seed),
    start(runtime_environment(Fixture), Fixture),
    ok = start_fixture_audit(),
    Before = snapshot(),
    with_peer(maps:get(a, Ports), a, fun(A) ->
        with_peer(maps:get(b, Ports), b, fun(B) ->
            Fun(Ports, Before, A, B)
        end)
    end).

fixture_token() ->
    <<"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA">>.

start_fixture_audit() ->
    start_fixture_audit(temporary).

start_fixture_audit(Restart) ->
    AuditChild = #{
        id => audit,
        start =>
            {opendsc_audit, start_link, [
                #{
                    write => fun(_, _, _) -> ok end,
                    recover => fun(_) -> {ok, []} end,
                    sequence => opendsc_audit:sequence_test()
                }
            ]},
        restart => Restart,
        type => worker,
        modules => [opendsc_audit]
    },
    case whereis(opendsc_audit_sup) of
        undefined ->
            {error, audit_supervisor_missing};
        Sup ->
            case supervisor:start_child(Sup, AuditChild) of
                {ok, _} -> ok;
                {error, {already_started, _}} -> ok;
                {error, Reason} -> error(Reason)
            end
    end.

test_apply(Version, Candidate) ->
    opendsc_config:command(
        fixture_token(), {apply, Version, normalize_schema1_candidate(Candidate)}
    ).

test_rollback(Version, Target) ->
    opendsc_config:command(fixture_token(), {rollback, Version, Target}).

normalize_schema1_candidate(Candidate) ->
    case maps:get(<<"schema_version">>, Candidate, undefined) of
        1 ->
            Ports =
                case application:get_env(opendsc, fixture_peer_ports) of
                    {ok, Value} -> Value;
                    undefined -> #{a => 3868, b => 3869, c => 3870, d => 3871}
                end,
            Candidate#{
                <<"peers">> => [
                    normalize_schema1_peer(Peer, Ports)
                 || Peer <- maps:get(<<"peers">>, Candidate, [])
                ]
            };
        _ ->
            Candidate
    end.

normalize_schema1_peer(Peer, Ports) ->
    Id = maps:get(<<"id">>, Peer),
    AtomId =
        try
            binary_to_existing_atom(Id, utf8)
        catch
            error:badarg -> undefined
        end,
    Listener =
        case maps:get(<<"listener_id">>, Peer, undefined) of
            undefined ->
                AtomId;
            <<"tcp-primary">> ->
                a;
            <<"sctp-spare">> ->
                d;
            ListenerId ->
                try
                    binary_to_existing_atom(ListenerId, utf8)
                catch
                    error:badarg -> unknown
                end
        end,
    LocalPort =
        case Listener of
            unknown -> maps:get(a, Ports, 3868);
            undefined -> maps:get(<<"local_port">>, Peer, 0);
            _ -> maps:get(Listener, Ports, maps:get(<<"local_port">>, Peer, 0))
        end,
    Host =
        maps:get(
            <<"diameter_host">>,
            Peer,
            maps:get(<<"origin_host">>, Peer, <<Id/binary, ".example.net">>)
        ),
    Realm =
        maps:get(<<"diameter_realm">>, Peer, maps:get(<<"origin_realm">>, Peer, <<"example.net">>)),
    Normalized = (maps:without([<<"listener_id">>, <<"origin_host">>, <<"origin_realm">>], Peer))#{
        <<"diameter_host">> => Host,
        <<"diameter_realm">> => Realm,
        <<"direction">> => maps:get(<<"direction">>, Peer, <<"inbound">>),
        <<"local_port">> => LocalPort
    },
    case maps:is_key(<<"addresses">>, Peer) of
        true ->
            Normalized;
        false ->
            Normalized#{
                <<"address">> => maps:get(<<"address">>, Peer, <<"127.0.0.1">>),
                <<"local_address">> => maps:get(<<"local_address">>, Peer, <<"127.0.0.1">>)
            }
    end.

alarm_test_settings() ->
    #{
        alarm_startup_grace_ms => 0,
        alarm_raise_debounce_ms => 50,
        alarm_clear_debounce_ms => 50,
        alarm_duplicate_quiet_ms => 5000
    }.

reject_duplicate(Port, Id) ->
    {ok, Duplicate} = connect(Port),
    try
        ok = gen_tcp:send(Duplicate, cer(Id)),
        ?assertEqual({error, closed}, gen_tcp:recv(Duplicate, 0, 2000))
    after
        ok = gen_tcp:close(Duplicate)
    end.

runtime_environment(Fixture) ->
    Ports = maps:get(ports, Fixture),
    ListenerAddresses = maps:get(listener_addresses, Fixture, #{}),
    Template = template_environment(Fixture, Ports),
    Template#{
        config_state_dir => maps:get(config_state_dir, Fixture),
        tcp_listeners => [
            #{
                id => atom_to_binary(Id),
                addresses => [maps:get(Id, ListenerAddresses, <<"127.0.0.1">>)],
                port => maps:get(Id, Ports)
            }
         || Id <- [b, c, d]
        ],
        config_persist_retry_ms => 100,
        config_history_limit => maps:get(history_limit, Fixture, 3),
        environment_discovery => false,
        environment_disk_discovery => false,
        alarm_raise_debounce_ms => 0,
        alarm_clear_debounce_ms => 0
    }.

step_budget(Fixture) ->
    opendsc_service:shutdown_budget(runtime_environment(Fixture)).

template(Fixture, Ports) ->
    {template_environment(Fixture, Ports), json:decode(bytes(maps:get(diameter_file, Fixture)))}.

template_environment(Fixture, _Ports) ->
    {ok, [Applications]} = file:consult(maps:get(sys_config, Fixture)),
    Environment0 = maps:merge(
        opendsc_config_test_support:global_environment(maps:get(global, Fixture)),
        maps:from_list(proplists:get_value(opendsc, Applications))
    ),
    Paths = #{
        diameter_file => maps:get(diameter_file, Fixture),
        alarm_history_path => maps:get(alarm_history_path, Fixture)
    },
    Environment1 = maps:merge(Environment0, Paths),
    case maps:is_key(config_state_dir, Environment0) of
        true -> Environment1#{config_state_dir => maps:get(config_state_dir, Fixture)};
        false -> Environment1
    end.

start(Environment, Fixture) ->
    configure(Environment),
    {ok, _} = application:ensure_all_started(opendsc),
    ?assert(lists:keymember(opendsc, 1, application:which_applications())),
    await(fun() -> filelib:is_regular(maps:get(last_known_good, Fixture)) end),
    await(fun() ->
        case opendsc:status() of
            {ok, #{phase := ready, readiness := ready, reasons := []}} -> true;
            _ -> false
        end
    end).

configure(Environment) ->
    case application:load(opendsc) of
        ok -> ok;
        {error, {already_loaded, opendsc}} -> ok
    end,
    case logger:get_handler_config(f10_config_capture) of
        {error, {not_found, f10_config_capture}} ->
            ok = logger:add_handler(
                f10_config_capture,
                opendsc_capture_handler,
                #{level => all, config => #{owner => self()}}
            );
        {ok, _} ->
            ok
    end,
    opendsc_config_test_support:install_environment(Environment).

snapshot() ->
    {ok, Snapshot} = opendsc_config:snapshot(),
    Snapshot.

peer_local_port(Id, #{operational := #{peers := Peers}}) ->
    [#{local_port := Port}] = [Peer || #{id := PeerId} = Peer <- Peers, PeerId =:= Id],
    Port.

unsupported_retained_document(Fixture, Version) ->
    Path = filename:join([
        maps:get(config_state_dir, Fixture),
        "versions",
        integer_to_list(Version) ++ ".json"
    ]),
    Document = json:decode(bytes(Path)),
    Content = (maps:remove(<<"sha256">>, Document))#{<<"schema_version">> => 2},
    Digest = binary:encode_hex(
        crypto:hash(sha256, opendsc_config_store:canonical(Content)), lowercase
    ),
    opendsc_config_store:canonical(Content#{<<"sha256">> => Digest}).

document(Ids) ->
    Ports =
        case application:get_env(opendsc, fixture_peer_ports) of
            {ok, Value} -> Value;
            undefined -> #{a => 3868, b => 3869, c => 3870, d => 3871}
        end,
    Token = fixture_token(),
    Digest = binary:encode_hex(crypto:hash(sha256, Token), lowercase),
    #{
        <<"schema_version">> => 1,
        <<"peers">> => [
            #{
                <<"id">> => atom_to_binary(Id),
                <<"diameter_host">> => <<(atom_to_binary(Id))/binary, ".example.net">>,
                <<"diameter_realm">> => <<"example.net">>,
                <<"direction">> => <<"inbound">>,
                <<"address">> => <<"127.0.0.1">>,
                <<"local_address">> => <<"127.0.0.1">>,
                <<"local_port">> => maps:get(Id, Ports)
            }
         || Id <- Ids
        ],
        <<"routes">> => [
            #{
                <<"realm">> => <<"target.example.net">>, <<"peer_id">> => <<"b">>
            }
        ],
        <<"partners">> => [screening_partner(Id) || Id <- Ids],
        <<"management_users">> => [
            #{
                <<"user_id">> => <<"fixture-admin">>,
                <<"role">> => <<"administrator">>,
                <<"enabled">> => true,
                <<"tokens">> => [
                    #{
                        <<"token_id">> => <<"fixture">>,
                        <<"token_digest">> => Digest,
                        <<"created_at">> => 1
                    }
                ]
            }
        ]
    }.

schema1_two_peer_seed(Ports) ->
    [Template | _] = maps:get(<<"peers">>, schema1_startup_seed(Ports)),
    Peers = [
        Template#{
            <<"id">> => atom_to_binary(Id),
            <<"diameter_host">> => <<(atom_to_binary(Id))/binary, ".example.net">>,
            <<"local_port">> => maps:get(Id, Ports)
        }
     || Id <- [a, b]
    ],
    #{
        <<"schema_version">> => 1,
        <<"peers">> => Peers,
        <<"partners">> => [screening_partner(Id) || Id <- [a, b]],
        <<"routes">> => [#{<<"realm">> => <<"target.example.net">>, <<"peer_id">> => <<"b">>}]
    }.

audited_replacement_result(Socket, Token, Version, Candidate) ->
    audited_replacement_result(Socket, Token, Version, Candidate, fun() -> ok end).

audited_replacement_result(Socket, Token, Version, Candidate, DuringCommit) ->
    Parent = self(),
    Tag = make_ref(),
    {CommandWorker, CommandMonitor} = spawn_monitor(fun() ->
        Parent ! {Tag, opendsc_config:command(Token, {apply, Version, Candidate})}
    end),
    {DisconnectWorker, DisconnectMonitor} = spawn_monitor(fun() ->
        dpr(Socket),
        Parent ! {Tag, dpa_sent}
    end),
    try
        receive
            {Tag, dpa_sent} ->
                ok;
            {Tag, EarlyResult} ->
                error({replacement_before_disconnect, EarlyResult});
            {'DOWN', DisconnectMonitor, process, DisconnectWorker, Reason} ->
                error({replacement_disconnect_failed, Reason});
            {'DOWN', CommandMonitor, process, CommandWorker, Reason} ->
                error({replacement_command_failed, Reason})
        after 5000 ->
            error(replacement_disconnect_timeout)
        end,
        ok = DuringCommit(),
        receive
            {Tag, CommandResult} ->
                CommandResult;
            {'DOWN', CommandMonitor, process, CommandWorker, Reason2} ->
                error({replacement_command_failed, Reason2})
        after 5000 ->
            error(replacement_command_timeout)
        end
    after
        exit(CommandWorker, kill),
        exit(DisconnectWorker, kill),
        erlang:demonitor(CommandMonitor, [flush]),
        erlang:demonitor(DisconnectMonitor, [flush])
    end.

schema1_startup_seed(Ports) ->
    Inbound = #{
        <<"id">> => <<"in">>,
        <<"diameter_host">> => <<"in.example.net">>,
        <<"diameter_realm">> => <<"example.net">>,
        <<"direction">> => <<"inbound">>,
        <<"address">> => <<"127.0.0.1">>,
        <<"local_address">> => <<"127.0.0.1">>,
        <<"local_port">> => maps:get(b, Ports)
    },
    Outbound = Inbound#{
        <<"id">> => <<"out-ephemeral">>,
        <<"diameter_host">> => <<"out-ephemeral.example.net">>,
        <<"direction">> => <<"outbound">>,
        <<"enabled">> => false,
        <<"port">> => maps:get(d, Ports),
        <<"local_port">> => 0
    },
    Fixed = Outbound#{
        <<"id">> => <<"out-fixed">>,
        <<"diameter_host">> => <<"out-fixed.example.net">>,
        <<"local_port">> => maps:get(c, Ports)
    },
    #{<<"schema_version">> => 1, <<"peers">> => [Inbound, Outbound, Fixed]}.

global_seed(Fixture) ->
    Environment = runtime_environment(Fixture),
    {ok, Config} = opendsc_config:bootstrap(Environment),
    Encoded = json:decode(
        opendsc_config_store:canonical_operational(#{
            peers => [],
            routes => [],
            global => maps:with(opendsc_config_schema:global_settings(), Config)
        })
    ),
    Seed = schema1_two_peer_seed(maps:get(ports, Fixture)),
    Seed#{
        <<"global">> => maps:get(<<"global">>, Encoded),
        <<"peers">> => [Peer#{<<"enabled">> => false} || Peer <- maps:get(<<"peers">>, Seed)]
    }.

seeded_audit_fixture(Fixture, Write) ->
    seeded_audit_fixture(Fixture, schema1_startup_seed(maps:get(ports, Fixture)), Write).

seeded_audit_fixture(Fixture, InitialSeed, Write) ->
    seeded_audit_fixture(Fixture, InitialSeed, Write, #{}).

seeded_audit_fixture(Fixture, InitialSeed, Write, Overrides) ->
    Token = base64:encode(crypto:strong_rand_bytes(32), #{mode => urlsafe, padding => false}),
    Digest = binary:encode_hex(crypto:hash(sha256, Token), lowercase),
    User = #{
        <<"user_id">> => <<"admin">>,
        <<"role">> => <<"administrator">>,
        <<"enabled">> => true,
        <<"tokens">> => [
            #{<<"token_id">> => <<"seed">>, <<"token_digest">> => Digest, <<"created_at">> => 1}
        ]
    },
    Seed = InitialSeed#{<<"management_users">> => [User]},
    ok = opendsc_config_test_support:write_document(Fixture, Seed),
    Environment = maps:merge(
        maps:without([tcp_listeners, sctp_listeners], runtime_environment(Fixture)), Overrides
    ),
    start(Environment, Fixture),
    #{version := Version} = Before = snapshot(),
    AuditChild = #{
        id => audit,
        start =>
            {opendsc_audit, start_link, [
                #{
                    write => Write,
                    recover => fun(_) -> {ok, []} end,
                    sequence => opendsc_audit:sequence_test()
                }
            ]},
        restart => temporary,
        type => worker,
        modules => [opendsc_audit]
    },
    {ok, _} = supervisor:start_child(opendsc_audit_sup, AuditChild),
    {Token, Digest, Seed, Version, Before}.

seed_document(Ids, Ports) ->
    Token = <<"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA">>,
    Digest = binary:encode_hex(crypto:hash(sha256, Token), lowercase),
    #{
        <<"schema_version">> => 1,
        <<"peers">> => [
            #{
                <<"id">> => atom_to_binary(Id),
                <<"diameter_host">> => <<(atom_to_binary(Id))/binary, ".example.net">>,
                <<"diameter_realm">> => <<"example.net">>,
                <<"direction">> => <<"inbound">>,
                <<"address">> => <<"127.0.0.1">>,
                <<"local_address">> => <<"127.0.0.1">>,
                <<"local_port">> => maps:get(Id, Ports)
            }
         || Id <- Ids
        ],
        <<"routes">> => [
            #{
                <<"realm">> => <<"target.example.net">>, <<"peer_id">> => <<"b">>
            }
        ],
        <<"partners">> => [screening_partner(Id) || Id <- Ids],
        <<"management_users">> => [
            #{
                <<"user_id">> => <<"fixture-admin">>,
                <<"role">> => <<"administrator">>,
                <<"enabled">> => true,
                <<"tokens">> => [
                    #{
                        <<"token_id">> => <<"fixture">>,
                        <<"token_digest">> => Digest,
                        <<"created_at">> => 1
                    }
                ]
            }
        ]
    }.

screening_partner(Id) ->
    screening_partner_binary(atom_to_binary(Id)).

screening_partner_binary(Id) ->
    #{
        <<"id">> => Id,
        <<"peer_ids">> => [Id],
        <<"inbound_origin_realms">> => [<<"example.net">>],
        <<"outbound_destination_realms">> => [<<"target.example.net">>],
        <<"applications">> => [16777251],
        <<"commands">> => [316],
        <<"on_reject">> => #{<<"action">> => <<"answer">>, <<"result_code">> => 3003}
    }.

peer(a) ->
    opendsc_config_test_support:inbound(<<"a">>, <<"tcp-primary">>);
peer(Id) ->
    Binary = atom_to_binary(Id),
    opendsc_config_test_support:inbound(Binary, Binary).

sctp_spare_peer(Id) ->
    (maps:without([<<"address">>, <<"local_address">>], peer(Id)))#{
        <<"transport">> => <<"sctp">>,
        <<"addresses">> => [<<"127.0.0.1">>],
        <<"local_addresses">> => [<<"127.0.0.1">>],
        <<"listener_id">> => <<"sctp-spare">>
    }.

sctp_cer_result(Port, Id) ->
    {ok, Socket} = gen_sctp:open([{ip, ?IP}, {active, false}, binary]),
    try
        {ok, Assoc} = gen_sctp:connect(Socket, ?IP, Port, [{active, false}]),
        ok = gen_sctp:send(Socket, Assoc, 0, cer(Id, ?IP)),
        recv_sctp_cer_result(Socket, erlang:monotonic_time(millisecond) + 5000)
    after
        ok = gen_sctp:close(Socket)
    end.

with_sctp_connection(Port, Id, Fun) ->
    {ok, Socket} = gen_sctp:open([{ip, ?IP}, {active, false}, binary]),
    try
        {ok, Assoc} = gen_sctp:connect(Socket, ?IP, Port, [{active, false}]),
        ok = gen_sctp:send(Socket, Assoc, 0, cer(Id, ?IP)),
        ?assertEqual(
            2001,
            recv_sctp_cer_result(Socket, erlang:monotonic_time(millisecond) + 5000)
        ),
        Fun(Socket, Assoc)
    after
        ok = gen_sctp:close(Socket)
    end.

recv_sctp_cer_result(Socket, Deadline) ->
    case gen_sctp:recv(Socket, max(0, Deadline - erlang:monotonic_time(millisecond))) of
        {ok, {_, _, _, Data}} when is_binary(Data) ->
            #diameter_packet{msg = CEA} = diameter_codec:decode(diameter_gen_base_rfc6733, Data),
            diameter_gen_base_rfc6733:'#get-'('Result-Code', CEA);
        {ok, _} ->
            recv_sctp_cer_result(Socket, Deadline);
        Error ->
            error({sctp_cea_failed, Error})
    end.

sctp_watchdog(Socket, Assoc) ->
    ok = gen_sctp:send(
        Socket,
        Assoc,
        0,
        opendsc_test_peer:packet([
            'DWR',
            {'Origin-Host', <<"test.example.net">>},
            {'Origin-Realm', <<"example.net">>},
            {'Origin-State-Id', 1}
        ])
    ),
    #diameter_packet{header = Header, msg = DWA} =
        recv_sctp_packet(Socket, erlang:monotonic_time(millisecond) + 3000),
    ?assertEqual(280, Header#diameter_header.cmd_code),
    ?assertEqual(2001, diameter_gen_base_rfc6733:'#get-'('Result-Code', DWA)).

recv_sctp_packet(Socket, Deadline) ->
    case gen_sctp:recv(Socket, max(0, Deadline - erlang:monotonic_time(millisecond))) of
        {ok, {_, _, _, Data}} when is_binary(Data) ->
            diameter_codec:decode(diameter_gen_base_rfc6733, Data);
        {ok, _} ->
            recv_sctp_packet(Socket, Deadline);
        Error ->
            error({sctp_packet_failed, Error})
    end.

outbound_peer(Port) ->
    outbound_peer(<<"out">>, Port).

outbound_peer(Id, Port) ->
    #{
        <<"id">> => Id,
        <<"origin_host">> => <<Id/binary, ".example.net">>,
        <<"origin_realm">> => <<"example.net">>,
        <<"direction">> => <<"outbound">>,
        <<"transport">> => <<"tcp">>,
        <<"address">> => <<"127.0.0.1">>,
        <<"local_address">> => <<"127.0.0.1">>,
        <<"port">> => Port
    }.

changed_document(Index) ->
    Base = document([a, b]),
    Base#{
        <<"routes">> => maps:get(<<"routes">>, Base) ++
            [#{<<"realm">> => changed_realm(Index), <<"peer_id">> => <<"b">>}],
        <<"partners">> => [
            Partner#{
                <<"outbound_destination_realms">> =>
                    lists:usort(
                        maps:get(<<"outbound_destination_realms">>, Partner) ++
                            [changed_realm(Index)]
                    )
            }
         || Partner <- maps:get(<<"partners">>, Base)
        ]
    }.

changed_realm(Index) ->
    <<"changed-", (integer_to_binary(Index))/binary, ".example.net">>.

legacy_stored_document(Version, Ids, RoutePeer, SchemaVersion) ->
    Content = #{
        <<"schema_version">> => SchemaVersion,
        <<"version">> => Version,
        <<"peers">> => [
            case SchemaVersion of
                1 -> maps:remove(<<"listener_id">>, peer(Id));
                2 -> peer(Id)
            end
         || Id <- Ids
        ],
        <<"routes">> => [#{<<"realm">> => <<"target.example.net">>, <<"peer_id">> => RoutePeer}]
    },
    Digest = binary:encode_hex(
        crypto:hash(sha256, opendsc_config_store:canonical(Content)), lowercase
    ),
    Content#{<<"sha256">> => Digest}.

ports() ->
    Sockets = [
        begin
            {ok, S} = gen_tcp:listen(0, [{ip, ?IP}, {active, false}]),
            S
        end
     || _ <- lists:seq(1, 5)
    ],
    try
        maps:from_list(
            lists:zip([primary, a, b, c, d], [
                begin
                    {ok, {_, Port}} = inet:sockname(S),
                    Port
                end
             || S <- Sockets
            ])
        )
    after
        lists:foreach(fun(S) -> ok = gen_tcp:close(S) end, Sockets)
    end.

sample_peers_with_local_ports(#{<<"peers">> := [Peer]}, Ports) ->
    [Peer#{<<"local_address">> => <<"127.0.0.1">>, <<"local_port">> => maps:get(a, Ports)}];
sample_peers_with_local_ports(#{<<"peers">> := [First, Second]}, Ports) ->
    [
        First#{<<"local_address">> => <<"127.0.0.1">>, <<"local_port">> => maps:get(a, Ports)},
        Second#{<<"local_address">> => <<"127.0.0.1">>, <<"local_port">> => maps:get(b, Ports)}
    ].

connect(Port) -> connect(Port, ?IP).

connect(Port, {_, _, _, _, _, _, _, _} = Address) ->
    gen_tcp:connect(Address, Port, [inet6, binary, {active, false}], 1000);
connect(Port, Address) ->
    gen_tcp:connect(Address, Port, [binary, {active, false}], 1000).

with_peer(Port, Id, Fun) ->
    with_peer(Port, Id, ?IP, Fun).

with_peer(Port, Id, Address, Fun) ->
    Deadline = erlang:monotonic_time(millisecond) + 5000,
    Socket = await_socket_connect(fun() -> connect(Port, Address) end, Deadline),
    try
        ok = gen_tcp:send(Socket, cer(Id, Address)),
        {ok, #diameter_packet{msg = CEA}} = opendsc_test_peer:recv(Socket, 2000),
        ?assertEqual(2001, diameter_gen_base_rfc6733:'#get-'('Result-Code', CEA)),
        Fun(Socket)
    after
        ok = gen_tcp:close(Socket)
    end.

await_socket_connect(Fun, Deadline) ->
    case Fun() of
        {ok, Socket} ->
            Socket;
        {error, econnrefused} ->
            case erlang:monotonic_time(millisecond) of
                Now when Now >= Deadline ->
                    error(econnrefused);
                _ ->
                    timer:sleep(20),
                    await_socket_connect(Fun, Deadline)
            end;
        {error, Reason} ->
            error(Reason)
    end.

with_tcp_server(Fun) ->
    {ok, Listener} = gen_tcp:listen(0, [binary, {active, false}, {ip, ?IP}]),
    try
        {ok, {_, Port}} = inet:sockname(Listener),
        Fun(Port, Listener)
    after
        ok = gen_tcp:close(Listener)
    end.

with_outbound_connection(Listener, Id, Fun) ->
    with_outbound_connection_started(Listener, Id, fun(Socket, _ConnectedAt) ->
        Fun(Socket)
    end).

with_outbound_connection_started(Listener, Id, Fun) ->
    {ok, Socket} = gen_tcp:accept(Listener, 3000),
    try
        {ok, #diameter_packet{header = Header}} = opendsc_test_peer:recv(Socket, 2000),
        ?assertEqual(257, Header#diameter_header.cmd_code),
        ?assert(Header#diameter_header.is_request),
        ok = gen_tcp:send(
            Socket,
            opendsc_test_peer:answer(Header, 'CEA', [
                {'Result-Code', 2001},
                {'Origin-Host', <<Id/binary, ".example.net">>},
                {'Origin-Realm', <<"example.net">>},
                {'Host-IP-Address', [?IP]},
                {'Vendor-Id', 10415},
                {'Product-Name', <<"test">>},
                {'Auth-Application-Id', [16#FFFFFFFF]}
            ])
        ),
        Fun(Socket, now_ms())
    after
        ok = gen_tcp:close(Socket)
    end.

await_timer_event(Direction, PeerId, EventName, Deadline) ->
    receive
        {json_log, Bytes} ->
            Event = json:decode(Bytes),
            DirectionMatches =
                opendsc_log_test_helpers:field(Event, <<"direction">>) =:= Direction,
            PeerMatches =
                PeerId =:= undefined orelse
                    opendsc_log_test_helpers:field(Event, <<"peer_id">>) =:= PeerId,
            case
                maps:get(<<"event">>, Event, undefined) =:= EventName andalso
                    DirectionMatches andalso PeerMatches
            of
                true -> Event;
                false -> await_timer_event(Direction, PeerId, EventName, Deadline)
            end
    after max(0, Deadline - now_ms()) ->
        error({timer_event_timeout, Direction, PeerId, EventName})
    end.

recv_outgoing_dpr(Socket, Deadline) ->
    case opendsc_test_peer:recv(Socket, max(0, Deadline - now_ms())) of
        {ok, #diameter_packet{header = Header}} when Header#diameter_header.cmd_code =:= 280 ->
            ok = gen_tcp:send(
                Socket,
                opendsc_test_peer:answer(Header, 'DWA', [
                    {'Result-Code', 2001},
                    {'Origin-Host', <<"out-dpa.example.net">>},
                    {'Origin-Realm', <<"example.net">>}
                ])
            ),
            recv_outgoing_dpr(Socket, Deadline);
        {ok, #diameter_packet{header = Header}} when Header#diameter_header.cmd_code =:= 282 ->
            Header;
        {ok, #diameter_packet{header = Header}} ->
            error({unexpected_outgoing_packet, Header#diameter_header.cmd_code});
        Error ->
            error({outgoing_dpr_not_received, Error})
    end.

recv_dwr(Socket, Deadline) ->
    case opendsc_test_peer:recv(Socket, max(0, Deadline - now_ms())) of
        {ok, #diameter_packet{header = #diameter_header{cmd_code = 280}} = Packet} ->
            {ok, Packet};
        {ok, #diameter_packet{header = Header}} ->
            {error, {unexpected_outbound_packet, Header#diameter_header.cmd_code}};
        Error ->
            Error
    end.

await_outbound(Id) ->
    await(fun() ->
        Owners = opendsc_registry:routing_owners(Id),
        Connections = diameter:service_info(opendsc, connections),
        is_list(Connections) andalso
            lists:any(
                fun(Connection) ->
                    case
                        {
                            proplists:get_value(peer, Connection),
                            proplists:get_value(watchdog, Connection)
                        }
                    of
                        {{Owner, _}, {_, _, okay}} -> lists:member(Owner, Owners);
                        _ -> false
                    end
                end,
                Connections
            )
    end).

cer(Id) ->
    cer(Id, ?IP).

cer(Id, Address) ->
    Host = maps:get(<<"origin_host">>, peer(Id)),
    opendsc_test_peer:packet([
        'CER',
        {'Origin-Host', Host},
        {'Origin-Realm', <<"example.net">>},
        {'Host-IP-Address', [Address]},
        {'Vendor-Id', 10415},
        {'Product-Name', <<"test">>},
        {'Auth-Application-Id', [16#FFFFFFFF, 16777251]}
    ]).

relay(Source, Target) ->
    relay(Source, Target, <<"b.example.net">>).

relay(Source, Target, TargetHost) ->
    Hop = erlang:unique_integer([positive]) band 16#FFFFFFFF,
    ok = gen_tcp:send(Source, request(Hop, <<"target.example.net">>)),
    {ok, #diameter_packet{header = Header}} = opendsc_test_peer:recv(Target, 2000),
    ?assert(Header#diameter_header.is_request),
    ?assertEqual(316, Header#diameter_header.cmd_code),
    #diameter_packet{bin = Answer} = diameter_codec:encode(diameter_gen_relay, [
        Header#diameter_header{is_request = false},
        #diameter_avp{
            code = 263,
            is_mandatory = true,
            data = <<"synthetic-private-session-marker">>
        },
        #diameter_avp{code = 268, is_mandatory = true, data = <<2001:32>>},
        #diameter_avp{code = 277, is_mandatory = true, data = <<1:32>>},
        #diameter_avp{code = 264, is_mandatory = true, data = TargetHost},
        #diameter_avp{code = 296, is_mandatory = true, data = <<"example.net">>}
    ]),
    ok = gen_tcp:send(Target, Answer),
    {ok, #diameter_packet{header = Reply, avps = Avps}} = opendsc_test_peer:recv(Source, 2000),
    ?assertEqual(Hop, Reply#diameter_header.hop_by_hop_id),
    [Result] = opendsc_routing:values(268, Avps),
    ?assertMatch(#diameter_avp{data = <<2001:32>>}, opendsc_routing:header(Result)).

reject_unrouted(Source, _Id) ->
    reject_realm(Source, <<"unrouted.example.net">>, [3003]).

reject_without_forward(Source, Target, Id) ->
    reject_unrouted_or_staged(Source, Id),
    ?assertEqual({error, timeout}, opendsc_test_peer:recv(Target, 100)).

reject_unrouted_or_staged(Source, _Id) ->
    reject_realm(Source, <<"target.example.net">>, [3002, 3003]).

reject_realm(Source, Realm) ->
    reject_realm(Source, Realm, [3002, 3003]).

%% RFC 6733 section 6.1.6: 3003 for a realm without a route, 3002 for default-deny.
reject_realm(Source, Realm, Codes) ->
    ok = gen_tcp:send(Source, request(19, Realm)),
    {ok, #diameter_packet{msg = Message}} = opendsc_test_peer:recv(Source, 2000),
    ?assert(lists:member(diameter_gen_base_rfc6733:'#get-'('Result-Code', Message), Codes)).

request(Hop, Realm) ->
    #diameter_packet{header = Header, avps = Avps} =
        opendsc_s6a_peer:request(<<"a.example.net">>, 316, Hop, Hop, false),
    UpdatedAvps = [
        case Avp of
            #diameter_avp{code = 283} -> Avp#diameter_avp{data = Realm};
            _ -> Avp
        end
     || Avp <- Avps
    ],
    #diameter_packet{bin = Bin} = diameter_codec:encode(diameter_gen_relay, [
        Header
        | UpdatedAvps
    ]),
    Bin.

%% RFC 6733 sections 5.4.2-5.4.5: targeted goaway and DPA.
dpr(Socket) ->
    Header = receive_dpr(Socket),
    send_dpa(Socket, Header, <<"a.example.net">>).

receive_dpr(Socket) ->
    {ok, #diameter_packet{header = Header, msg = Message}} = opendsc_test_peer:recv(Socket, 3000),
    ?assertEqual(282, Header#diameter_header.cmd_code),
    ?assertEqual(2, diameter_gen_base_rfc6733:'#get-'('Disconnect-Cause', Message)),
    Header.

send_dpa(Socket, Header, Host) ->
    gen_tcp:send(
        Socket,
        opendsc_test_peer:answer(Header, 'DPA', [
            {'Result-Code', 2001},
            {'Origin-Host', Host},
            {'Origin-Realm', <<"example.net">>}
        ])
    ).

stop_runtime(A, B) ->
    Parent = self(),
    spawn(fun() -> Parent ! {runtime_stopped, application:stop(opendsc)} end),
    dpr(A),
    dpr(B),
    receive
        {runtime_stopped, ok} -> ok
    after 6000 -> error(clean_stop_failed)
    end.

apply_async(Before, Document) ->
    Parent = self(),
    Token = make_ref(),
    spawn(fun() ->
        Result = test_apply(maps:get(version, Before), Document),
        Parent ! {Token, Result}
    end),
    Token.

applied(Token) ->
    receive
        {Token, Result} -> Result
    after 20000 -> error(apply_did_not_finish)
    end.

watch_peer_up(Id) ->
    Parent = self(),
    Token = make_ref(),
    ok = opendsc_diameter_cb:test_peer_up(fun(Owner, PeerId) ->
        case PeerId =:= Id of
            true -> Parent ! {peer_up_observed, Token, Owner};
            false -> ok
        end,
        continue
    end),
    Token.

observed_peer_up(Token) ->
    receive
        {peer_up_observed, Token, Owner} ->
            ok = opendsc_diameter_cb:test_peer_up(fun(_, _) -> continue end),
            Owner
    after 2000 ->
        error(peer_up_not_observed)
    end.

barrier(Point) ->
    barrier(Point, continue).

barrier(Point, Decision) ->
    Parent = self(),
    Token = make_ref(),
    ok = opendsc_config:test_hook(fun
        (At, _) when At =:= Point ->
            Parent ! {Token, self()},
            receive
                {Token, release} -> Decision
            after 12000 -> error(barrier_not_released)
            end;
        (restoration_failed, _) ->
            erlang:display(f10_fatal),
            continue;
        (_, _) ->
            continue
    end),
    Token.

reached(Token) ->
    receive
        {Token, Pid} -> Pid
    after 5000 -> error(barrier_not_reached)
    end.

release(Pid, Token) ->
    Pid ! {Token, release},
    ok.

fatal_marker_hook() ->
    ok = opendsc_config:test_hook(fun
        (restoration_failed, _) ->
            erlang:display(f10_fatal),
            continue;
        (_, _) ->
            continue
    end).

await_fatal() -> receive
    after 12000 -> error(node_did_not_fail_closed)
    end.

await_restoration_failure() ->
    receive
        {restoration_failed, ChangeId} ->
            ChangeId;
        {command_result, {error, #{reason := uncertain}}} ->
            await_restoration_failure();
        {command_result, Result} ->
            error({unexpected_command_result, Result})
    after 20000 ->
        error(missing_restoration_failure)
    end.

listener_ref(Ports, Id) ->
    [Ref] = [
        proplists:get_value(ref, Transport)
     || Transport <- diameter:service_info(opendsc, transport),
        proplists:get_value(
            port,
            proplists:get_value(transport_config, proplists:get_value(options, Transport))
        ) =:=
            maps:get(Id, Ports)
    ],
    Ref.

transport_refs(Type) ->
    [
        proplists:get_value(ref, Transport)
     || Transport <- diameter:service_info(opendsc, transport),
        proplists:get_value(type, Transport) =:= Type
    ].

outbound_ref(Port) ->
    [Ref] = [
        proplists:get_value(ref, Transport)
     || Transport <- diameter:service_info(opendsc, transport),
        proplists:get_value(type, Transport) =:= connect,
        Options <- [proplists:get_value(options, Transport)],
        Config <- [proplists:get_value(transport_config, Options)],
        proplists:get_value(rport, Config) =:= Port
    ],
    Ref.

wrong_endpoint_result(Port) ->
    wrong_endpoint_result(Port, d).

wrong_endpoint_result(Port, Id) ->
    {ok, Socket} = connect(Port),
    try
        ok = gen_tcp:send(Socket, cer(Id)),
        {ok, #diameter_packet{msg = Message}} = opendsc_test_peer:recv(Socket, 2000),
        diameter_gen_base_rfc6733:'#get-'('Result-Code', Message)
    after
        ok = gen_tcp:close(Socket)
    end.

transport_intent(Ports) ->
    lists:sort([
        {Id, [
            {transport_module, proplists:get_value(transport_module, Options)},
            {transport_config,
                lists:sort(
                    [
                        normalize_generation(Option)
                     || Option <- proplists:get_value(transport_config, Options),
                        not (is_tuple(Option) andalso element(1, Option) =:= opendsc_peer)
                    ]
                )},
            {connect_timer, proplists:get_value(connect_timer, Options)},
            {watchdog_timer, proplists:get_value(watchdog_timer, Options)},
            {capx_timeout, proplists:get_value(capx_timeout, Options)},
            {dpa_timeout, proplists:get_value(dpa_timeout, Options)},
            {disconnect_cb, proplists:get_value(disconnect_cb, Options)}
        ]}
     || Id <- [a, b, c, d],
        Transport <- diameter:service_info(opendsc, transport),
        Options <- [proplists:get_value(options, Transport)],
        proplists:get_value(port, proplists:get_value(transport_config, Options)) =:=
            maps:get(Id, Ports)
    ]).

timer_profile_options(Type, PortKey, Port) ->
    [Options] = [
        Options
     || Transport <- diameter:service_info(opendsc, transport),
        proplists:get_value(type, Transport) =:= Type,
        Options <- [proplists:get_value(options, Transport)],
        Config <- [proplists:get_value(transport_config, Options)],
        proplists:get_value(PortKey, Config) =:= Port
    ],
    {
        proplists:get_value(connect_timer, Options),
        proplists:get_value(watchdog_timer, Options),
        proplists:get_value(capx_timeout, Options),
        proplists:get_value(dpa_timeout, Options),
        proplists:get_value(disconnect_cb, Options)
    }.

sctp_listener_options(Port) ->
    [Config] = [
        proplists:get_value(transport_config, Options)
     || Transport <- diameter:service_info(opendsc, transport),
        proplists:get_value(type, Transport) =:= listen,
        Options <- [proplists:get_value(options, Transport)],
        Config <- [proplists:get_value(transport_config, Options)],
        proplists:get_value(port, Config) =:= Port
    ],
    lists:sort([
        Option
     || Option = {Name, _} <- Config,
        lists:member(Name, [sctp_rtoinfo, sctp_associnfo, sctp_peer_addr_params])
    ]).

outbound_document_peer(Id, Port) ->
    Outbound = outbound_peer(Id, Port),
    (maps:without([<<"origin_host">>, <<"origin_realm">>], Outbound))#{
        <<"diameter_host">> => maps:get(<<"origin_host">>, Outbound),
        <<"diameter_realm">> => maps:get(<<"origin_realm">>, Outbound),
        <<"local_port">> => 0,
        <<"diameter_timer_set">> => <<"edge">>
    }.

%% A restored peer keeps its revision but is staged under a fresh change id.
normalize_generation({opendsc_generation, Metadata}) when is_map(Metadata) ->
    Peer = maps:get(peer, Metadata, undefined),
    Normalized =
        case is_map(Peer) of
            true -> Metadata#{peer => maps:remove(diameter_timer_values, Peer)};
            false -> Metadata
        end,
    {opendsc_generation, maps:without([change_id], Normalized)};
normalize_generation(Option) ->
    Option.

observe_fence(Owner, Id, Revision, Source, Target) ->
    await(
        fun() ->
            try opendsc_registry:routing_peer(Owner, Id, Revision) of
                Eligible -> not Eligible
            catch
                exit:{noproc, _} -> true;
                exit:{normal, _} -> true;
                exit:{shutdown, _} -> true
            end
        end,
        now_ms() + 15000
    ),
    observe_dispatch_fence(Source, Target).

observe_dispatch_fence(Source, Target) ->
    Sent = gen_tcp:send(Source, request(29, <<"target.example.net">>)),
    ?assert(Sent =:= ok orelse Sent =:= {error, closed}),
    no_application_forward(Target, now_ms() + 100),
    erlang:display(f10_dispatch_fenced).

no_application_forward(Socket, Deadline) ->
    case opendsc_test_peer:recv(Socket, max(0, Deadline - now_ms())) of
        {ok, #diameter_packet{header = Header}} ->
            ?assertNot(
                Header#diameter_header.is_request andalso
                    Header#diameter_header.cmd_code =:= 316
            ),
            case now_ms() < Deadline of
                true -> no_application_forward(Socket, Deadline);
                false -> ok
            end;
        {error, timeout} ->
            ok;
        {error, closed} ->
            ok
    end.

installed(Ports) ->
    lists:sort([
        Id
     || Id <- [a, b, c, d],
        lists:any(
            fun(Transport) ->
                proplists:get_value(
                    port,
                    proplists:get_value(transport_config, proplists:get_value(options, Transport))
                ) =:=
                    maps:get(Id, Ports)
            end,
            diameter:service_info(opendsc, transport)
        )
    ]).

protected(Path, Type, Mode) ->
    {ok, Info} = file:read_link_info(Path),
    ?assertEqual(Type, Info#file_info.type),
    ?assertEqual(Mode, Info#file_info.mode band 8#7777).

crash_record(#{directory := Directory}) ->
    filename:join(Directory, "crash-version.config").

write_private(Path, Bytes) ->
    {ok, File} = file:open(Path, [write, exclusive]),
    try
        ok = file:change_mode(Path, 8#600),
        ok = file:write(File, Bytes)
    after
        ok = file:close(File)
    end.

recovery_version(Fixture) ->
    maps:get(<<"version">>, json:decode(bytes(maps:get(last_known_good, Fixture)))).

await_persisted(Version) ->
    await(fun() ->
        {ok, #{active_version := Active, persisted_version := Durable, pending := Pending}} =
            opendsc_config:status(),
        Active =:= Version andalso Durable =:= Version andalso Pending =:= []
    end).

alarm(Code) ->
    lists:any(
        fun
            (#{key := {Type, {node, Node}}, severity := Severity}) ->
                Type =:= Code andalso Node =:= node() andalso Severity =:= major;
            (_) ->
                false
        end,
        opendsc_alarm:active()
    ).

condition_alarm(Type, Object) ->
    lists:any(
        fun
            (#{key := {T, O}}) -> T =:= Type andalso O =:= Object;
            (_) -> false
        end,
        opendsc_alarm:active()
    ).

logs() ->
    receive
        {json_log, Bytes} -> [json:decode(Bytes) | logs()]
    after 0 -> []
    end.

assert_unbindable_local(Port) ->
    case
        gen_tcp:connect(
            ?IP,
            Port,
            [{ip, {192, 0, 2, 1}}, binary, {active, false}],
            1000
        )
    of
        {error, eaddrnotavail} ->
            ok;
        {ok, Socket} ->
            ok = gen_tcp:close(Socket),
            ct:fail(local_address_was_bindable);
        {error, Reason} ->
            ct:fail({unexpected_local_bind_error, Reason})
    end.

assert_remote_refused(Port) ->
    ?assertEqual(
        {error, econnrefused},
        gen_tcp:connect(?IP, Port, [binary, {active, false}], 1000)
    ).

await_peer_connect_failed(PeerId, Reason, Deadline) ->
    receive
        {json_log, Bytes} ->
            Event = json:decode(Bytes),
            case
                opendsc_log_test_helpers:field(Event, <<"event">>, null) =:=
                    <<"diameter.peer.connect_failed">> andalso
                    opendsc_log_test_helpers:field(Event, <<"peer_id">>, null) =:= PeerId andalso
                    opendsc_log_test_helpers:field(Event, <<"reason">>, null) =:= Reason
            of
                true -> Event;
                false -> await_peer_connect_failed(PeerId, Reason, Deadline)
            end
    after max(0, Deadline - now_ms()) ->
        error({connect_failure_not_observed, PeerId, Reason})
    end.

await_condition_delivery_failure(Deadline) ->
    receive
        {json_log, Bytes} ->
            case json:decode(Bytes) of
                #{
                    <<"event">> := <<"diameter.integration.error">>,
                    <<"reason">> := #{<<"category">> := <<"alarm_condition_delivery_failed">>}
                } ->
                    ok;
                _ ->
                    await_condition_delivery_failure(Deadline)
            end
    after max(0, Deadline - now_ms()) ->
        error(alarm_delivery_failure_not_logged)
    end.

assert_config_local_identity(Events, Names, Global) ->
    Expected = maps:with([<<"origin_host">>, <<"origin_realm">>], Global),
    lists:foreach(
        fun(Name) ->
            Matching = [E || #{<<"event">> := EventName} = E <- Events, EventName =:= Name],
            ?assertNotEqual([], Matching),
            lists:foreach(
                fun(Event) ->
                    ?assertEqual(Expected, maps:get(<<"local">>, Event))
                end,
                Matching
            )
        end,
        Names
    ).

config_event_versions(Name, Events) ->
    [
        opendsc_log_test_helpers:field(Event, <<"version">>)
     || #{<<"event">> := EventName} = Event <- Events, EventName =:= Name
    ].

await_alarm_transition(Name, Events) when is_list(Events) ->
    case lists:any(fun(Event) -> persistence_alarm_transition(Name, Event) end, Events) of
        true -> ok;
        false -> await_alarm_transition(Name, now_ms() + 3000)
    end;
await_alarm_transition(Name, Deadline) when is_integer(Deadline) ->
    receive
        {json_log, Bytes} ->
            case persistence_alarm_transition(Name, json:decode(Bytes)) of
                true -> ok;
                false -> await_alarm_transition(Name, Deadline)
            end
    after max(0, Deadline - now_ms()) ->
        error({alarm_transition_not_logged, Name})
    end.

persistence_alarm_transition(Name, #{<<"event">> := Name, <<"details">> := Details}) ->
    maps:get(<<"alarm_type">>, Details, undefined) =:= <<"configuration_persistence_failed">>;
persistence_alarm_transition(_, _) ->
    false.

bytes(Path) ->
    {ok, Bytes} = file:read_file(Path),
    Bytes.
corrupt_document_digest(Bytes) ->
    Document = json:decode(Bytes),
    <<First, Rest/binary>> = maps:get(<<"sha256">>, Document),
    Replacement =
        case First of
            $0 -> $1;
            _ -> $0
        end,
    iolist_to_binary(json:encode(Document#{<<"sha256">> => <<Replacement, Rest/binary>>})).
reseal_document(Document) ->
    Content = maps:remove(<<"sha256">>, Document),
    Digest = binary:encode_hex(
        crypto:hash(sha256, opendsc_config_store:canonical(Content)), lowercase
    ),
    opendsc_config_store:canonical(Content#{<<"sha256">> => Digest}).
now_ms() -> erlang:monotonic_time(millisecond).
await(Fun) -> await(Fun, now_ms() + 3000).
await(Fun, Deadline) ->
    case Fun() of
        true ->
            ok;
        false ->
            ?assert(now_ms() < Deadline),
            timer:sleep(10),
            await(Fun, Deadline)
    end.

source_root(_, 0) ->
    error(source_tree_not_found);
source_root(Directory, Attempts) ->
    case filelib:is_regular(filename:join([Directory, "src", "opendsc.erl"])) of
        true -> Directory;
        false -> source_root(filename:dirname(Directory), Attempts - 1)
    end.
hold_retry() ->
    Parent = self(),
    Token = make_ref(),
    ok = opendsc_diameter_cb:test_attempt(fun
        ([<<"c">>], Context) ->
            Parent ! {retry_held, self(), Token, Context},
            receive
                {release_retry, Token} -> continue
            after 10000 -> error(retry_barrier_timeout)
            end;
        (_, _) ->
            continue
    end),
    Token.

held_retry(Token) ->
    receive
        {retry_held, Pid, Token, Context} -> {Pid, Context}
    after 2000 -> error(retry_not_held)
    end.

retry_document() ->
    (screened_document([a, b, c]))#{
        <<"routes">> => [
            #{
                <<"realm">> => <<"target.example.net">>,
                <<"peers">> => [
                    #{<<"peer_id">> => <<"c">>, <<"priority">> => 2},
                    #{<<"peer_id">> => <<"b">>, <<"priority">> => 1}
                ],
                <<"failover">> => #{<<"result_codes">> => [3004], <<"on_timeout">> => false}
            }
        ]
    }.

screened_document(Ids) ->
    document(Ids).

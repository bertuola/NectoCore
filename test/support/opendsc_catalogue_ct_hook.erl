-module(opendsc_catalogue_ct_hook).
-export([
    id/1,
    init/2,
    pre_init_per_testcase/4,
    post_init_per_testcase/5,
    post_end_per_testcase/5,
    terminate/1
]).

id(_) -> ?MODULE.

init(_, _) -> {ok, none}.

pre_init_per_testcase(Suite, Case, Config, none) ->
    case standalone(Suite, Case) of
        true -> {Config, {Suite, Case, opendsc_catalogue_test_bootstrap:ct_setup()}};
        false -> {Config, none}
    end.

post_init_per_testcase(Suite, Case, _Config, Return, {Suite, Case, Snapshot}) when
    is_tuple(Return), tuple_size(Return) > 0,
    (element(1, Return) =:= skip orelse element(1, Return) =:= auto_skip orelse
        element(1, Return) =:= fail orelse element(1, Return) =:= failed)
->
    ok = opendsc_catalogue_test_bootstrap:ct_cleanup(Snapshot),
    {Return, none};
post_init_per_testcase(_, _, _, Return, State) ->
    {Return, State}.

post_end_per_testcase(Suite, Case, _Config, Return, {Suite, Case, Snapshot}) ->
    ok = opendsc_catalogue_test_bootstrap:ct_cleanup(Snapshot),
    {Return, none};
post_end_per_testcase(_, _, _, Return, State) ->
    {Return, State}.

terminate(none) -> ok;
terminate({_, _, Snapshot}) -> opendsc_catalogue_test_bootstrap:ct_cleanup(Snapshot).

standalone(Suite, _) when
    Suite =:= opendsc_audit_SUITE;
    Suite =:= opendsc_backup_SUITE;
    Suite =:= opendsc_lifecycle_SUITE;
    Suite =:= opendsc_systemd_SUITE;
    Suite =:= opendsc_service_listener_SUITE;
    Suite =:= opendsc_slg_privacy_SUITE;
    Suite =:= opendsc_slh_privacy_SUITE;
    Suite =:= opendsc_topology_hiding_SUITE
->
    true;
standalone(opendsc_s13_privacy_SUITE, Case) ->
    Case =/= s13_capture_masks_both_modes;
standalone(opendsc_routing_SUITE, Case) ->
    lists:member(Case, [
        avp_selection,
        timeout_failover,
        result_code_failover,
        connection_failover,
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
        doic_other_application_answer,
        doic_realm_answer_controls_next_request,
        doic_rewrites_upstream_features,
        doic_preserves_base_upstream_report,
        doic_strips_peer_report_for_base_upstream,
        doic_answer_after_policy_denial,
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
        watchdog_suspect,
        drain_preserves_answer_before_deadline,
        drain_deadline_answers_pending_with_3002,
        drain_no_dpa_is_bounded
    ]);
standalone(opendsc_capture_SUITE, Case) ->
    lists:member(Case, [
        sh_capture_protects_profile_and_identifiers,
        sh_unclassifiable_capture_fails_closed,
        sh_malformed_capture_fails_closed,
        concurrent_start_has_one_winner,
        expiry_and_quota_are_bounded,
        restart_and_deletion_failures_are_visible,
        storage_failure_fails_capture_closed,
        native_tcp_and_sctp_decode,
        native_tcp_multiple_messages_decode
    ]);
standalone(opendsc_compat_SUITE, Case) ->
    Case =/= restart_ipv4 andalso Case =/= restart_ipv6;
standalone(_, _) ->
    false.

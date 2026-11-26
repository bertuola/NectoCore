-module(opendsc_config_guard_tests).
-include_lib("eunit/include/eunit.hrl").

guard_feasibility_test_() ->
    [
        {atom_to_list(Scenario), {timeout, 20, fun() -> proof(Scenario) end}}
     || Scenario <- [
            graceful,
            stalled_shutdown,
            authority_loss,
            guard_loss_warm,
            guard_loss_unpersisted,
            guard_loss_stalled,
            enforcer_loss,
            application_shutdown,
            clean_stop,
            clean_stop_after_warm,
            warm_timeout,
            stalled_fence,
            shutdown_during_warm,
            local_timer_negative_control
        ]
    ].

parent_vm_is_not_a_proof_node_test() ->
    ?assertError(owned_subprocess_required, opendsc_config_node:child([graceful])),
    ?assertError(
        owned_subprocess_required,
        opendsc_config_node:config_child([bootstrap_template])
    ).

guard_state_code_change_versions_legacy_state_test() ->
    LegacyState = #{
        budget => 1000,
        enforcer => self(),
        enforcer_monitor => make_ref(),
        authority => undefined,
        authority_monitor => undefined,
        armed => undefined,
        armed_deadline => undefined,
        active_version => undefined,
        persisted_version => undefined,
        ready => false,
        quiescing => false,
        prepared => false,
        fenced => false
    },
    ?assertMatch(
        {ok, #{state_version := 2, fatal_deadline := undefined}},
        opendsc_config_guard:code_change(old, LegacyState, [])
    ),
    {ok, Upgraded} = opendsc_config_guard:code_change(old, LegacyState, []),
    ?assertEqual(LegacyState, maps:without([state_version, fatal_deadline], Upgraded)),
    ?assertEqual(
        {ok, Upgraded},
        opendsc_config_guard:code_change(old, LegacyState#{state_version => 1}, [])
    ).

guard_state_code_change_rejects_unknown_version_test() ->
    ?assertEqual(
        {error, {unsupported_state_version, 3}},
        opendsc_config_guard:code_change(old, #{state_version => 3}, [])
    ).

owned_configuration_runner_roundtrip_test_() ->
    {timeout, 70, fun() ->
        opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
            #{exit_status := 0, completion := complete, fatal_elapsed_ms := undefined} =
                opendsc_config_node:run_config(
                    runner_control, Fixture#{marker => <<"owned-case-roundtrip">>}
                ),
            ?assertEqual(
                {error, enoent},
                file:read_file(
                    filename:join(maps:get(directory, Fixture), "child-arguments.config")
                )
            ),
            ?assertEqual(
                {error, enoent},
                file:read_file(
                    filename:join(maps:get(directory, Fixture), "child-arguments.config.completed")
                )
            )
        end)
    end}.

owned_configuration_runner_requires_completion_proof_test_() ->
    {timeout, 70, fun() ->
        opendsc_config_test_support:with_fixture("/tmp", fun(Fixture) ->
            ?assertMatch(
                #{exit_status := 0, completion := missing},
                opendsc_config_node:run_config(runner_without_completion, Fixture)
            ),
            ?assertMatch(
                #{exit_status := 74, completion := missing},
                opendsc_config_node:run_config(runner_fails, Fixture)
            ),
            Completion =
                filename:join(maps:get(directory, Fixture), "child-arguments.config.completed"),
            ok = file:write_file(Completion, <<"stale">>),
            ?assertError(
                {completion_file_already_exists, Completion},
                opendsc_config_node:run_config(runner_control, Fixture)
            ),
            ?assertEqual({ok, <<"stale">>}, file:read_file(Completion)),
            ok = file:delete(Completion)
        end)
    end}.

production_guard_subprocess_test_() ->
    [
        {
            atom_to_list(Scenario),
            {timeout, 12, fun() ->
                Result = opendsc_config_node:run_guard(Scenario),
                case Scenario of
                    clean_stop ->
                        ?assertEqual(0, maps:get(exit_status, Result), Result),
                        ?assertNotEqual(
                            nomatch,
                            binary:match(
                                maps:get(output, Result),
                                <<"f10_production_guard_clean_stop_survived">>
                            )
                        );
                    _ ->
                        ?assertNotEqual(0, maps:get(exit_status, Result)),
                        ?assert(is_integer(maps:get(fatal_elapsed_ms, Result))),
                        ?assert(maps:get(fatal_elapsed_ms, Result) < 7000, Result)
                end
            end}
        }
     || Scenario <- [
            clean_stop, guard_loss, authority_loss, warm_timeout, guard_fatal_stalled
        ]
    ].

timeout_reaps_only_the_owned_node_test_() ->
    {timeout, 20, fun() ->
        ?assertException(error, {proof_node_timeout, _}, opendsc_config_node:run(timeout_control))
    end}.

proof(Scenario) ->
    Result =
        #{exit_status := Status, output := Output, fatal_elapsed_ms := Elapsed} =
        opendsc_config_node:run(Scenario),
    Expected =
        case Scenario of
            clean_stop -> 0;
            clean_stop_after_warm -> 0;
            local_timer_negative_control -> 0;
            stalled_shutdown -> 73;
            guard_loss_stalled -> 73;
            enforcer_loss -> 73;
            stalled_fence -> 73;
            _ -> 1
        end,
    case Status of
        Expected -> ok;
        _ -> error({unexpected_guard_proof_exit, Scenario, Expected, Result})
    end,
    case Scenario of
        Clean when Clean =:= clean_stop; Clean =:= clean_stop_after_warm ->
            ?assertNotEqual(nomatch, binary:match(Output, <<"f10_clean_stop_survived">>)),
            ?assertEqual(undefined, Elapsed);
        local_timer_negative_control ->
            ?assertNotEqual(nomatch, binary:match(Output, <<"f10_negative_control_timer_lost">>));
        stalled_fence ->
            ?assertNotEqual(nomatch, binary:match(Output, <<"f10_fence_failed">>)),
            ?assertEqual(nomatch, binary:match(Output, <<"f10_fenced">>)),
            ?assert(is_integer(Elapsed) andalso Elapsed < 6000, Result);
        _ ->
            ?assertNotEqual(nomatch, binary:match(Output, <<"f10_fenced">>)),
            ?assert(is_integer(Elapsed) andalso Elapsed < 6000, Result)
    end,
    case Scenario of
        application_shutdown ->
            ?assertNotEqual(nomatch, binary:match(Output, <<"f10_enforcer_survived_application">>));
        _ ->
            ok
    end.

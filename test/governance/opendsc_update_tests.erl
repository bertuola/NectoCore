-module(opendsc_update_tests).
-include_lib("eunit/include/eunit.hrl").
-include("../scripts/update_logic.hrl").

stable_patch_and_package_updates_test() ->
    {ok, Updates} = update_logic_plan(fixture("metadata.json"), []),
    ?assertEqual(
        [<<"update/otp-29.1.3">>, <<"update/hex-jsone-1.8.1">>],
        [maps:get(<<"identity">>, U) || U <- Updates]
    ),
    [_, Package] = Updates,
    ?assertEqual(ok, update_logic_proposal_readiness(Package, [])).

otp_proposal_requires_authoritative_release_inputs_test() ->
    {ok, [Otp | _]} = update_logic_plan(fixture("metadata.json"), []),
    {error, Reason} = update_logic_proposal_readiness(Otp, []),
    lists:foreach(
        fun(Required) -> ?assertNotEqual(nomatch, binary:match(Reason, Required)) end,
        [
            <<"OTP 29.1.3 proposal blocked">>,
            <<"source archive SHA-256/revision">>,
            <<"shipped application versions">>,
            <<"build-runtime application manifests">>,
            <<"native/launcher">>,
            <<"root_manifest">>,
            <<".tool-versions and config/tooling.lock were not changed">>
        ]
    ).

blocked_otp_does_not_suppress_eligible_hex_proposal_test() ->
    {ok, [Otp, Hex]} = update_logic_plan(fixture("metadata.json"), []),
    {Hex, [#{<<"identity">> := OtpId}]} =
        update_logic_select_proposal([Otp, Hex], []),
    ?assertEqual(maps:get(<<"identity">>, Otp), OtpId),
    LaterHex = update_logic_update(hex, <<"another">>, <<"1.2.3">>),
    ?assertMatch({Hex, [_]}, update_logic_select_proposal([Otp, Hex, LaterHex], [])).

supplemental_hex_requires_authoritative_lock_regeneration_test() ->
    Supplemental = update_logic_update(hex, <<"proper">>, <<"1.5.1">>),
    {ok, [Lock]} = file:consult("config/tooling.lock"),
    {ok, Pins} = update_logic_tooling_pins(Lock),
    Names = [Name || {Name, _} <- Pins],
    {error, Reason} = update_logic_proposal_readiness(Supplemental, Names),
    lists:foreach(
        fun(Required) -> ?assertNotEqual(nomatch, binary:match(Reason, Required)) end,
        [
            <<"proper">>,
            <<"config/tooling.lock">>,
            <<"version/checksum">>,
            <<"native/embedded">>,
            <<"both locks were not changed">>
        ]
    ),
    ?assertMatch({none, [_]}, update_logic_select_proposal([Supplemental], Names)),
    Eligible = update_logic_update(hex, <<"runtime_only">>, <<"1.0.1">>),
    ?assertMatch(
        {Eligible, [_]},
        update_logic_select_proposal([Supplemental, Eligible], Names)
    ),
    ?assertMatch({none, []}, update_logic_select_proposal([], Names)).

only_blocked_updates_have_no_eligible_proposal_test() ->
    {ok, [Otp, Hex]} = update_logic_plan(fixture("metadata.json"), []),
    ?assertMatch(
        {none, [_, _]},
        update_logic_select_proposal([Otp, Hex], [maps:get(name, Hex)])
    ).

offline_plan_reports_otp_blocker_without_mutating_locks_test_() ->
    {timeout, 30, fun offline_plan_reports_otp_blocker_without_mutating_locks/0}.

offline_plan_reports_otp_blocker_without_mutating_locks() ->
    Paths = [".tool-versions", "rebar.lock", filename:join("config", "tooling.lock")],
    Before = [{Path, file:read_file(Path)} || Path <- Paths],
    Port = open_port({spawn_executable, os:find_executable("escript")}, [
        binary,
        exit_status,
        stderr_to_stdout,
        use_stdio,
        {args, [
            filename:join("scripts", "check_updates.escript"),
            "plan",
            "--fixture",
            filename:join(["test", "fixtures", "updates", "metadata.json"])
        ]}
    ]),
    {0, Output} = plan_output(Port, <<>>),
    Plan = json:decode(string:trim(Output)),
    ?assertEqual(
        [<<"update/otp-29.1.3">>, <<"update/hex-jsone-1.8.1">>],
        maps:get(<<"updates">>, Plan)
    ),
    [#{<<"identity">> := <<"update/otp-29.1.3">>, <<"reason">> := Reason}] =
        maps:get(<<"blocked">>, Plan),
    ?assertEqual(<<"update/hex-jsone-1.8.1">>, maps:get(<<"selected">>, Plan)),
    ?assertNotEqual(nomatch, binary:match(Reason, <<"otp_release regeneration is unavailable">>)),
    ?assertEqual(Before, [{Path, file:read_file(Path)} || Path <- Paths]).

unsupported_major_and_prereleases_are_filtered_test() ->
    {ok, Updates} = update_logic_plan(fixture("metadata.json"), []),
    ?assertEqual(2, length(Updates)),
    ?assert(
        lists:all(
            fun(#{<<"identity">> := Id}) ->
                binary:match(Id, <<"OTP-30">>) =:= nomatch andalso
                    binary:match(Id, <<"rc">>) =:= nomatch andalso
                    binary:match(Id, <<"hex-jsone-2.">>) =:= nomatch
            end,
            Updates
        )
    ).

existing_open_proposals_are_deduplicated_test() ->
    {ok, Updates} = update_logic_plan(
        fixture("metadata.json"),
        fixture("open-proposals.json")
    ),
    ?assertEqual([], Updates).

metadata_failure_is_not_reported_as_no_updates_test() ->
    ?assertEqual(
        {error, <<"public metadata unavailable">>},
        update_logic_plan(fixture("network-error.json"), [])
    ).

cyclonedx_latest_check_matches_locked_releases_test() ->
    {ok, [Lock]} = file:consult("config/tooling.lock"),
    Validator = maps:get(validator, Lock),
    Specification = maps:get(cyclonedx_specification, Lock),
    Latest = #{
        <<"cli_version">> => list_to_binary(maps:get(version, Validator)),
        <<"spec_release">> => list_to_binary(maps:get(release, Specification))
    },
    with_cyclonedx_fixture(Latest, fun(Path) ->
        {0, Output} = run_cyclonedx_check(Path),
        ?assertNotEqual(nomatch, binary:match(Output, <<"match upstream latest">>))
    end).

cyclonedx_latest_check_reports_stale_releases_test() ->
    with_cyclonedx_fixture(
        #{<<"cli_version">> => <<"0.0.0">>, <<"spec_release">> => <<"0.0.0">>},
        fun(Path) ->
            {1, Output} = run_cyclonedx_check(Path),
            ?assertNotEqual(nomatch, binary:match(Output, <<"CycloneDX CLI pin is stale">>)),
            ?assertNotEqual(
                nomatch, binary:match(Output, <<"CycloneDX specification pin is stale">>)
            )
        end
    ).

proposal_permission_failure_is_not_reported_as_no_updates_test() ->
    ?assertEqual(
        {error, <<"repository permission denied">>},
        update_logic_plan(fixture("metadata.json"), fixture("permission-error.json"))
    ).

supplemental_tooling_pins_are_validated_and_merged_test() ->
    {ok, [Lock]} = file:consult("config/tooling.lock"),
    {ok, ToolPins} = update_logic_tooling_pins(Lock),
    ?assert(lists:member({<<"rebar3_ex_doc">>, <<"0.3.0">>}, ToolPins)),
    ?assert(lists:member({<<"proper">>, <<"1.5.0">>}, ToolPins)),
    ?assertEqual({ok, ToolPins}, update_logic_merge_package_pins([[], ToolPins])),
    ?assertEqual(
        {error, <<"conflicting package versions across locks">>},
        update_logic_merge_package_pins([
            [{<<"jsone">>, <<"1.8.0">>}],
            ToolPins
        ])
    ),
    [First | Rest] = maps:get(packages, Lock),
    ?assertEqual(
        {error, <<"duplicate supplemental package identity">>},
        update_logic_tooling_pins(Lock#{packages => [First, First | Rest]})
    ),
    ?assertEqual(
        {error, <<"invalid supplemental package pin">>},
        update_logic_tooling_pins(
            Lock#{packages => [First#{checksum => "invalid"} | Rest]}
        )
    ).

rebar_resolver_must_match_exact_toolchain_pins_test() ->
    VersionOutput = <<"rebar 3.28.0 on Erlang/OTP 29 Erts 17.1.1\n">>,
    ?assertEqual(
        ok,
        update_logic_check_rebar_version(<<"3.28.0">>, <<"3.28.0">>, VersionOutput)
    ),
    ?assertMatch(
        {error, _},
        update_logic_check_rebar_version(<<"3.28.1">>, <<"3.28.0">>, VersionOutput)
    ),
    ?assertMatch(
        {error, _},
        update_logic_check_rebar_version(<<"3.28.0">>, <<"3.28.1">>, VersionOutput)
    ),
    ?assertMatch(
        {error, _},
        update_logic_check_rebar_version(
            <<"3.28.0">>,
            <<"3.28.0">>,
            <<"rebar 3.29.0 on Erlang/OTP 29 Erts 17.1.1\n">>
        )
    ),
    ?assertMatch(
        {error, _},
        update_logic_check_rebar_version(<<"latest">>, <<"3.28.0">>, VersionOutput)
    ),
    ?assertMatch(
        {error, _},
        update_logic_check_rebar_version(<<"3.28.0">>, <<"3.28.0">>, <<"unexpected output\n">>)
    ).

rebar_resolver_must_match_locked_executable_digest_test() ->
    Executable = <<"reviewed rebar3 executable">>,
    Digest = string:lowercase(binary:encode_hex(crypto:hash(sha256, Executable))),
    ?assertEqual(ok, update_logic_check_rebar_asset(Digest, Executable)),
    ?assertMatch(
        {error, _},
        update_logic_check_rebar_asset(Digest, <<"different executable">>)
    ),
    ?assertMatch(
        {error, _},
        update_logic_check_rebar_asset(<<"not-a-sha256">>, Executable)
    ).

proposal_execution_preserves_review_boundary_test() ->
    {ok, Script} = file:read_file("scripts/check_updates.escript"),
    {ToolchainPreflight, _} = binary:match(
        Script, <<"require_update_toolchain(Pins, ToolingLock)">>
    ),
    {MetadataRequest, _} = binary:match(Script, <<"OtpReleases = otp_releases()">>),
    ?assert(ToolchainPreflight < MetadataRequest),
    ?assertNotEqual(
        nomatch, binary:match(Script, <<"scripts/check_otp.escript">>)
    ),
    ?assertNotEqual(nomatch, binary:match(Script, <<"verify_rebar_executable(RebarLock)">>)),
    ?assertNotEqual(nomatch, binary:match(Script, <<"run_command(rebar3, [\"--version\"])">>)),
    {Preflight, _} = binary:match(
        Script, <<"case update_logic_proposal_readiness(Update, SupplementalNames)">>
    ),
    {BranchCreation, _} = binary:match(Script, <<"require_success(run_command(git, [\"switch\"">>),
    ?assert(Preflight < BranchCreation),
    ?assertNotEqual(
        nomatch,
        binary:match(Script, <<"update_logic_select_proposal(Updates, SupplementalNames)">>)
    ),
    ?assertNotEqual(
        nomatch, binary:match(Script, <<"SupplementalNames = [Name || {Name, _} <- ToolPins]">>)
    ),
    ?assertEqual(nomatch, binary:match(Script, <<"update_otp_pin(">>)),
    ?assertNotEqual(nomatch, binary:match(Script, <<".tool-versions">>)),
    ?assertNotEqual(nomatch, binary:match(Script, <<"rebar.lock">>)),
    ?assertNotEqual(nomatch, binary:match(Script, <<"config/tooling.lock">>)),
    ?assertNotEqual(nomatch, binary:match(Script, <<"update_logic_tooling_pins">>)),
    ?assertNotEqual(nomatch, binary:match(Script, <<"update_logic_merge_package_pins">>)),
    ?assertNotEqual(nomatch, binary:match(Script, <<"rebar3">>)),
    ?assertNotEqual(nomatch, binary:match(Script, <<"rebar3 upgrade exact lock regeneration">>)),
    ?assertNotEqual(nomatch, binary:match(Script, <<"default dependency resolution">>)),
    ?assertNotEqual(nomatch, binary:match(Script, <<"default dependency inventory resolution">>)),
    ?assertNotEqual(nomatch, binary:match(Script, <<"test dependency inventory resolution">>)),
    ?assertNotEqual(nomatch, binary:match(Script, <<"dependencies.escript">>)),
    ?assertNotEqual(nomatch, binary:match(Script, <<"headRefName">>)),
    ?assertNotEqual(nomatch, binary:match(Script, <<"create update pull request">>)),
    ?assertEqual(nomatch, binary:match(Script, <<"gh pr merge">>)),
    ?assertEqual(nomatch, binary:match(Script, <<"git push origin main">>)).

fixture(Name) ->
    {ok, Bytes} = file:read_file(filename:join("test/fixtures/updates", Name)),
    json:decode(Bytes).

plan_output(Port, Output) ->
    receive
        {Port, {data, Data}} -> plan_output(Port, <<Output/binary, Data/binary>>);
        {Port, {exit_status, Status}} -> {Status, Output}
    after 25000 ->
        port_close(Port),
        error(update_plan_timeout)
    end.

run_cyclonedx_check(Path) ->
    Es = os:find_executable("escript"),
    Port = open_port({spawn_executable, Es}, [
        binary,
        exit_status,
        stderr_to_stdout,
        use_stdio,
        {args, ["scripts/check_cyclonedx_latest.escript", "--fixture", Path]}
    ]),
    plan_output(Port, <<>>).

with_cyclonedx_fixture(Fixture, Fun) ->
    Base =
        case os:getenv("REBAR_BASE_DIR") of
            false -> "_build";
            Value -> Value
        end,
    Path = filename:join([
        Base,
        "update-fixtures",
        "cyclonedx-" ++ os:getpid() ++ "-" ++
            binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16), lowercase)) ++ ".json"
    ]),
    ok = filelib:ensure_dir(Path),
    ok = file:write_file(Path, json:encode(Fixture), [exclusive]),
    try
        Fun(filename:absname(Path))
    after
        ok = file:delete(Path)
    end.

-module(opendsc_governance_tests).
-include_lib("eunit/include/eunit.hrl").

governance_policies_test_() ->
    {timeout, 30, fun governance_policies/0}.

quick_build_manifest_validation_test_() ->
    {timeout, 60, fun quick_build_manifest_validation/0}.

existing_runtime_contracts_test_() ->
    {timeout, 30, fun existing_runtime_contracts/0}.

quick_build_manifest_validation() ->
    with_quick_build_fixture(
        fun(Root, AppDir) ->
            {MissingStatus, MissingOutput} = run_quick_build(Root),
            ?assertEqual(1, MissingStatus),
            ?assertNotEqual(
                nomatch,
                binary:match(MissingOutput, <<"quick_fixture">>)
            ),
            ?assertNotEqual(
                nomatch,
                binary:match(MissingOutput, <<"missing_manifest">>)
            ),
            ManifestPath = filename:join([AppDir, "priv", "necto.manifest.json"]),
            ok = filelib:ensure_dir(ManifestPath),
            ok = file:write_file(ManifestPath, invalid_manifest()),
            {InvalidStatus, InvalidOutput} = run_quick_build(Root),
            ?assertEqual(1, InvalidStatus),
            ?assertNotEqual(
                nomatch,
                binary:match(InvalidOutput, <<"quick_fixture: kind: unsupported kind">>)
            )
        end
    ).

existing_runtime_contracts() ->
    {ok, [{application, opendsc, AppProperties}]} =
        file:consult("apps/nf/opendsc/src/opendsc.app.src"),
    ?assertEqual({opendsc_assembly_app, []}, proplists:get_value(mod, AppProperties)),
    ?assertEqual([opendsc_diameter], proplists:get_value(included_applications, AppProperties)),
    Environment = proplists:get_value(env, AppProperties),
    {ok, ManifestBytes} =
        file:read_file("apps/nf/opendsc/priv/necto.manifest.json"),
    #{<<"providers">> := Providers} = json:decode(ManifestBytes),
    ?assertEqual(
        proplists:get_value(event_providers, Environment),
        [binary_to_existing_atom(Name, utf8) || Name <- maps:get(<<"event_providers">>, Providers)]
    ),
    ?assertEqual(
        proplists:get_value(alarm_providers, Environment),
        [binary_to_existing_atom(Name, utf8) || Name <- maps:get(<<"alarm_providers">>, Providers)]
    ),
    ?assertEqual(
        proplists:get_value(backup_items, Environment),
        [binary_to_existing_atom(Name, utf8) || Name <- maps:get(<<"backup_items">>, Providers)]
    ),
    ?assertEqual(
        opendsc_config,
        necto_config_provider:configured_provider()
    ),
    {ok, ManagementBytes} =
        file:read_file("apps/nf/opendsc_management/priv/necto.manifest.json"),
    #{<<"management">> := Resources} = json:decode(ManagementBytes),
    ?assert(lists:member(#{<<"method">> => <<"GET">>, <<"path_prefix">> => <<"/v1">>}, Resources)),
    ?assert(lists:member(#{<<"method">> => <<"POST">>, <<"path_prefix">> => <<"/v1">>}, Resources)),
    {ok, Router} =
        file:read_file("apps/nf/opendsc_management/lib/opendsc_management/router.ex"),
    ?assertNotEqual(nomatch, binary:match(Router, <<"get \"/v1/backups\" do">>)),
    ?assertNotEqual(nomatch, binary:match(Router, <<"post \"/v1/configuration\" do">>)).

governance_policies() ->
    {ok, [{application, opendsc, AppProperties}]} =
        file:consult(opendsc_config_test_support:application_manifest(".")),
    ?assertEqual(["Apache-2.0"], proplists:get_value(licenses, AppProperties)),
    assert_contains("LICENSE", <<"Apache License">>),
    assert_contains("LICENSE", <<"Version 2.0">>),
    lists:foreach(
        fun(Number) ->
            assert_contains("LICENSE", list_to_binary(["   ", integer_to_list(Number), ". "]))
        end,
        lists:seq(1, 9)
    ),
    assert_contains("LICENSE", <<"END OF TERMS AND CONDITIONS">>),
    assert_contains("README.md", <<"](LICENSE)">>),
    assert_contains("README.md", <<"](CONTRIBUTING.md)">>),
    assert_contains("README.md", <<"[Code of Conduct](CODE_OF_CONDUCT.md)">>),
    assert_contains("README.md", <<"](SECURITY.md)">>),
    assert_contains("README.md", <<"[Changelog](CHANGELOG.md)">>),
    assert_contains("CONTRIBUTING.md", <<"DCO 1.1">>),
    assert_contains("CONTRIBUTING.md", <<"Signed-off-by:">>),
    assert_contains("CONTRIBUTING.md", <<"manual review">>),
    assert_contains("CONTRIBUTING.md", <<"no automated blocking sign-off">>),
    assert_contains("CONTRIBUTING.md", <<"no Contributor License Agreement (CLA)">>),
    assert_contains("CONTRIBUTING.md", <<"no independent approval is">>),
    assert_contains("CONTRIBUTING.md", <<"one maintainer approval is required">>),
    assert_contains("CONTRIBUTING.md", <<"All merge methods">>),
    assert_contains("CONTRIBUTING.md", <<"current with its base">>),
    assert_contains("CONTRIBUTING.md", <<"docs/development">>),
    assert_contains("CODE_OF_CONDUCT.md", <<"Contributor Covenant">>),
    assert_contains("CODE_OF_CONDUCT.md", <<"version 2.1">>),
    assert_contains("CODE_OF_CONDUCT.md", <<"stefano.bertuola@gmail.com">>),
    assert_contains("CODE_OF_CONDUCT.md", <<"privacy and security">>),
    assert_contains("SECURITY.md", <<"security/advisories/new">>),
    assert_contains("SECURITY.md", <<"latest 0.x minor">>),
    assert_contains("SECURITY.md", <<"7 days">>),
    assert_contains("SECURITY.md", <<"30 days">>),
    assert_contains("SECURITY.md", <<"coordinate disclosure">>),
    assert_contains("SECURITY.md", <<"guaranteed service-level agreement">>),
    assert_contains("CHANGELOG.md", <<"Keep a Changelog">>),
    assert_contains("CHANGELOG.md", <<"## [Unreleased]">>),
    assert_contains("CHANGELOG.md", <<"F1">>),
    assert_contains("CHANGELOG.md", <<"F2">>),
    assert_contains("CHANGELOG.md", <<"v0.1.0">>),
    assert_contains("CHANGELOG.md", <<"minor version">>).

assert_contains(Path, Expected) ->
    {ok, Contents} = file:read_file(Path),
    ?assertNotEqual(nomatch, binary:match(Contents, Expected)).

with_quick_build_fixture(Fun) ->
    TmpDir = case os:getenv("TMPDIR") of
        false -> "/tmp";
        Dir -> Dir
    end,
    Root = filename:join(
        TmpDir,
        "necto-manifest-quick-" ++ os:getpid() ++ "-" ++
            integer_to_list(erlang:unique_integer([positive]))
    ),
    ok = file:make_dir(Root),
    try
        lists:foreach(
            fun(Path) -> copy_to_root(Path, Root) end,
            [
                ".tool-versions",
                "scripts/check.sh",
                "scripts/check_otp.escript",
                "scripts/check_manifest.escript"
            ]
        ),
        AppDir = filename:join([Root, "apps", "core", "quick_fixture"]),
        AppSource = filename:join([AppDir, "src", "quick_fixture.app.src"]),
        ok = filelib:ensure_dir(AppSource),
        ok = file:write_file(AppSource, <<"{application, quick_fixture, [].\n">>),
        Fun(Root, AppDir)
    after
        ok = file:del_dir_r(Root)
    end.

copy_to_root(Path, Root) ->
    Source = filename:absname(Path),
    Destination = filename:join(Root, Path),
    ok = filelib:ensure_dir(Destination),
    {ok, _} = file:copy(Source, Destination),
    ok.

run_quick_build(Root) ->
    Bash = case os:find_executable("bash") of
        false -> error(bash_not_found);
        Executable -> Executable
    end,
    Port = open_port(
        {spawn_executable, Bash},
        [
            binary,
            exit_status,
            use_stdio,
            stderr_to_stdout,
            {args, ["scripts/check.sh", "quick"]},
            {cd, Root},
            {env, [{"OPENDSC_OTP_MODE", "strict"}]}
        ]
    ),
    collect_quick_build(Port, []).

collect_quick_build(Port, Acc) ->
    receive
        {Port, {data, Data}} ->
            collect_quick_build(Port, [Data | Acc]);
        {Port, {exit_status, ExitStatus}} ->
            {ExitStatus, iolist_to_binary(lists:reverse(Acc))}
    after 30000 ->
        case erlang:port_info(Port) of
            undefined -> ok;
            _ -> true = port_close(Port)
        end,
        {124, iolist_to_binary(lists:reverse([<<"quick build timed out">> | Acc]))}
    end.

invalid_manifest() ->
    <<
        "{\"name\":\"quick_fixture\",\"kind\":\"invalid\",\"version\":\"0.0.0\","
        "\"redundancy\":{\"modes\":[\"A\"],\"default\":\"A\"},"
        "\"providers\":{\"config_provider\":\"fixture\","
        "\"catalogue_compat\":\"fixture\",\"event_providers\":[],"
        "\"alarm_providers\":[],\"backup_items\":[]},"
        "\"events\":[],\"alarms\":[],\"metrics\":[],\"tables\":[],\"management\":[]}"
    >>.

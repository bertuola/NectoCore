-module(opendsc_pages_metadata_tests).
-include_lib("eunit/include/eunit.hrl").

metadata_contract_test_() ->
    {timeout, 30, fun metadata_contract/0}.

workflow_metadata_validator_checkout_test() ->
    {ok, Workflow} = file:read_file(".github/workflows/ci.yml"),
    {ArtifactJob, _} = binary:match(Workflow, <<"  pages-artifact:">>),
    {DeployJob, _} = binary:match(Workflow, <<"  pages-deploy:">>),
    ArtifactSection = binary:part(Workflow, ArtifactJob, DeployJob - ArtifactJob),
    {Checkout, _} = binary:match(
        ArtifactSection, <<"Check out publication revision for metadata validation">>
    ),
    {Download, _} = binary:match(ArtifactSection, <<"Download validated site build">>),
    {Validator, _} = binary:match(ArtifactSection, <<"scripts/verify_pages_metadata.sh">>),
    CheckoutStep = binary:part(ArtifactSection, Checkout, Download - Checkout),
    ?assert(Checkout < Download),
    ?assert(Download < Validator),
    ?assertNotEqual(
        nomatch,
        binary:match(
            CheckoutStep,
            <<"uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1">>
        )
    ),
    {Revision, _} = binary:match(CheckoutStep, <<"ref: ${{ github.sha }}">>),
    {Credentials, _} = binary:match(CheckoutStep, <<"persist-credentials: false">>),
    ?assert(Revision < Credentials).

workflow_metadata_creation_test() ->
    {ok, Workflow} = file:read_file(".github/workflows/ci.yml"),
    {QualityJob, _} = binary:match(Workflow, <<"  quality-pinned:">>),
    {DependenciesJob, _} = binary:match(Workflow, <<"  dependencies:">>),
    QualitySection = binary:part(Workflow, QualityJob, DependenciesJob - QualityJob),
    {CoverageCheck, _} = binary:match(
        QualitySection, <<"Verify fresh combined coverage exports">>
    ),
    {MetadataStep, _} = binary:match(
        QualitySection, <<"Add and verify Pages revision and coverage metadata">>
    ),
    {UploadStep, _} = binary:match(
        QualitySection, <<"Upload built Pages site for required-check-gated packaging">>
    ),
    ?assert(CoverageCheck < MetadataStep),
    ?assert(MetadataStep < UploadStep),
    MetadataSection = binary:part(QualitySection, MetadataStep, UploadStep - MetadataStep),
    ?assertNotEqual(
        nomatch,
        binary:match(
            MetadataSection,
            <<"github.event_name == 'push' && github.ref == 'refs/heads/main'">>
        )
    ),
    ?assertNotEqual(
        nomatch, binary:match(MetadataSection, <<"steps.coverage.outputs.summary">>)
    ),
    ?assertNotEqual(
        nomatch,
        binary:match(MetadataSection, <<"test \"$(git rev-parse HEAD)\" = \"$GITHUB_SHA\"">>)
    ),
    ?assertNotEqual(
        nomatch,
        binary:match(
            MetadataSection,
            <<"bash scripts/verify_pages_metadata.sh doc/build-metadata.txt \"$GITHUB_SHA\" \"$COVERAGE_SUMMARY\"">>
        )
    ).

workflow_deployment_guard_test() ->
    {ok, Workflow} = file:read_file(".github/workflows/ci.yml"),
    {DeployJob, _} = binary:match(Workflow, <<"  pages-deploy:">>),
    {CompatibilityJob, _} = binary:match(Workflow, <<"  compatibility-29:">>),
    DeploySection = binary:part(Workflow, DeployJob, CompatibilityJob - DeployJob),
    {MetadataStep, _} = binary:match(
        DeploySection, <<"Validate artifact revision and coverage metadata">>
    ),
    {StaleGuard, _} = binary:match(
        DeploySection, <<"Reject stale main revision immediately before deployment">>
    ),
    {DeployStep, _} = binary:match(DeploySection, <<"uses: actions/deploy-pages@">>),
    ?assert(MetadataStep < StaleGuard),
    ?assert(StaleGuard < DeployStep),
    ?assertNotEqual(
        nomatch,
        binary:match(
            DeploySection,
            <<"github.event_name == 'push' && github.ref == 'refs/heads/main'">>
        )
    ),
    ?assertNotEqual(
        nomatch,
        binary:match(DeploySection, <<"cancel-in-progress: false">>)
    ),
    ?assertNotEqual(
        nomatch,
        binary:match(DeploySection, <<"      contents: read">>)
    ),
    ?assertNotEqual(
        nomatch,
        binary:match(DeploySection, <<"      pages: write">>)
    ),
    ?assertNotEqual(
        nomatch,
        binary:match(DeploySection, <<"      id-token: write">>)
    ),
    StaleGuardSection = binary:part(DeploySection, StaleGuard, DeployStep - StaleGuard),
    ?assertNotEqual(
        nomatch,
        binary:match(StaleGuardSection, <<"git ls-remote origin refs/heads/main">>)
    ),
    ?assertNotEqual(
        nomatch,
        binary:match(StaleGuardSection, <<"latest_revision\" != \"$GITHUB_SHA\"">>)
    ).

metadata_contract() ->
    Root = temporary_root(),
    Metadata = filename:join(Root, "build-metadata.txt"),
    Revision = "329f1b594a724627856d58c4a77ceda527ae81c1",
    StaleRevision = "5548432582630b86177b36a83ab06299e559a632",
    Coverage = "Combined handwritten core coverage: 81.23% (123/151 executable lines)",
    try
        ok = filelib:ensure_dir(Metadata),
        ok = write_metadata(Metadata, Revision, Coverage),
        ?assertMatch({0, _}, run_check(Metadata, Revision, Coverage)),
        ?assertMatch({0, _}, run_check(Metadata, Revision)),
        ?assertMatch({1, _}, run_check(Metadata, StaleRevision)),
        ?assertMatch({1, _}, run_check(Metadata, "not-a-full-sha")),
        ?assertMatch(
            {1, _},
            run_check(
                Metadata,
                Revision,
                "Combined handwritten core coverage: 80.00% (120/150 executable lines)"
            )
        ),
        ok = file:write_file(Metadata, [
            "revision=", Revision, "\ncoverage=not-a-coverage-summary\n"
        ]),
        ?assertMatch({1, _}, run_check(Metadata, Revision)),
        ok = write_metadata(Metadata, Revision, Coverage),
        ok = file:write_file(Metadata, [
            "revision=", Revision, "\ncoverage=", Coverage, "\nextra=value\n"
        ]),
        ?assertMatch({1, _}, run_check(Metadata, Revision)),
        ?assertMatch({1, _}, run_check(filename:join(Root, "missing.txt"), Revision))
    after
        remove_tree(Root)
    end.

write_metadata(Path, Revision, Coverage) ->
    file:write_file(Path, ["revision=", Revision, "\ncoverage=", Coverage, "\n"]).

run_check(Metadata, Revision) ->
    run_check(Metadata, Revision, undefined).

run_check(Metadata, Revision, undefined) ->
    run_bash([script(), filename:absname(Metadata), Revision]);
run_check(Metadata, Revision, Coverage) ->
    run_bash([script(), filename:absname(Metadata), Revision, Coverage]).

run_bash([Executable | Args]) ->
    case os:find_executable("bash") of
        false ->
            error(bash_unavailable_for_pages_metadata_test);
        Bash ->
            Port = open_port({spawn_executable, Bash}, [
                binary, exit_status, stderr_to_stdout, use_stdio, {args, [Executable | Args]}
            ]),
            collect(Port, <<>>, erlang:monotonic_time(millisecond) + 10000)
    end.

script() ->
    filename:absname(filename:join(["scripts", "verify_pages_metadata.sh"])).

collect(Port, Output, Deadline) ->
    receive
        {Port, {data, Data}} ->
            collect(Port, <<Output/binary, Data/binary>>, Deadline);
        {Port, {exit_status, Status}} ->
            {Status, Output}
    after max(0, Deadline - erlang:monotonic_time(millisecond)) ->
        port_close(Port),
        error({pages_metadata_command_timeout, Output})
    end.

temporary_root() ->
    Base =
        case os:getenv("REBAR_BASE_DIR") of
            false -> "_build";
            Value -> Value
        end,
    filename:absname(
        filename:join([
            Base,
            "pages-metadata-tests",
            os:getpid() ++ "-" ++ integer_to_list(erlang:unique_integer([positive]))
        ])
    ).

remove_tree(Path) ->
    case file:list_dir(Path) of
        {ok, Names} ->
            lists:foreach(
                fun(Name) ->
                    Child = filename:join(Path, Name),
                    case filelib:is_dir(Child) of
                        true -> remove_tree(Child);
                        false -> ok = file:delete(Child)
                    end
                end,
                Names
            ),
            ok = file:del_dir(Path);
        {error, enoent} ->
            ok
    end.

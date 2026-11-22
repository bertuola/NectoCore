-module(opendsc_examples_tests).
-include_lib("eunit/include/eunit.hrl").

example_contract_test_() ->
    {timeout, 60, fun example_contract/0}.

documentation_inventory_contract_test_() ->
    {timeout, 30, fun documentation_inventory_contract/0}.

documentation_extras_contract_test() ->
    {ok, [{documentation_inventory, Inventory}]} =
        file:consult("test/fixtures/documentation-inventory.config"),
    {ok, ProjectConfig} = file:consult("rebar.config"),
    {ex_doc, ExDocOptions} = lists:keyfind(ex_doc, 1, ProjectConfig),
    Extras = proplists:get_value(extras, ExDocOptions),
    ExtraPaths = [Path || {Path, _Options} <- Extras],
    ExpectedPaths = [
        binary_to_list(maps:get(path, Document))
     || Document <- maps:get(documents, Inventory),
        filename:extension(binary_to_list(maps:get(path, Document))) =:= ".md"
    ],
    ?assertEqual(lists:sort(["LICENSE" | ExpectedPaths]), lists:sort(ExtraPaths)),
    Slugs = [
        string:lowercase(maps:get(filename, Options, filename:rootname(filename:basename(Path))))
     || {Path, Options} <- Extras
    ],
    ?assertEqual(length(Slugs), length(lists:usort(Slugs))),
    Main = filename:rootname(proplists:get_value(main, ExDocOptions)),
    MainOptions = proplists:get_value("README.md", Extras),
    ?assertEqual(Main, maps:get(filename, MainOptions)).

example_contract() ->
    Base =
        case os:getenv("REBAR_BASE_DIR") of
            false -> "_build";
            Value -> Value
        end,
    Root = filename:absname(
        filename:join([
            Base,
            "example-contract",
            os:getpid() ++ "-" ++ integer_to_list(erlang:unique_integer([positive]))
        ])
    ),
    ok = filelib:ensure_dir(filename:join(Root, "owner")),
    try
        module_examples(Root),
        markdown_examples()
    after
        unload(example_contract_module),
        unload(example_contract_wrong),
        {ok, Names} = file:list_dir(Root),
        lists:foreach(fun(Name) -> ok = file:delete(filename:join(Root, Name)) end, Names),
        ok = file:del_dir(Root),
        ?assertNot(filelib:is_dir(Root))
    end.

module_examples(Root) ->
    Module = load_fixture(Root, "example_contract_module.erl.src", example_contract_module),
    ?assertEqual(
        ok,
        ct_doctest:module(
            Module,
            [{missing_tests, []}],
            [{skipped_blocks, 0}, {missing_tests, []}]
        )
    ),
    Wrong = load_fixture(Root, "example_contract_wrong.erl.src", example_contract_wrong),
    ?assertError(
        {1, errors},
        ct_doctest:module(Wrong, [{missing_tests, []}], [{skipped_blocks, 0}, {missing_tests, []}])
    ).

markdown_examples() ->
    {ok, [#{classification := markdown, language := <<"erlang">>}]} =
        opendsc_example_inventory:markdown(fixture("runnable.md")),
    {ok, [#{classification := shell, reason := Reason}]} =
        opendsc_example_inventory:markdown(fixture("shell.md")),
    ?assert(byte_size(Reason) > 0),
    {ok, [#{classification := illustrative, reason := IllustrativeReason}]} =
        opendsc_example_inventory:markdown(fixture("illustrative.md")),
    ?assert(byte_size(IllustrativeReason) > 0),
    {ok, [#{classification := manual, reason := ManualReason}]} =
        opendsc_example_inventory:markdown(fixture("manual.md")),
    ?assert(byte_size(ManualReason) > 0),
    ?assertEqual(
        {error, {unclassified_runnable_block, 3, <<"bash">>}},
        opendsc_example_inventory:markdown(fixture("unclassified.md"))
    ),
    ?assertEqual(
        {error, {unsupported_or_misclassified_block, 3, <<"elixir">>}},
        opendsc_example_inventory:markdown(fixture("unknown-language.md"))
    ),
    ?assertEqual(
        ok,
        ct_doctest:file(
            fixture("runnable.md"),
            [{skipped_blocks, 0}]
        )
    ),
    ?assertError(
        {1, errors},
        ct_doctest:file(fixture("wrong.md"), [{skipped_blocks, 0}])
    ),
    ?assertEqual(
        {error, {unclassified_runnable_block, 3, <<"bash">>}},
        opendsc_example_inventory:markdown(fixture("unsupported.md"))
    ),
    ?assertEqual(
        ok,
        ct_doctest:file(fixture("illustrative.md"), [{skipped_blocks, 0}])
    ),
    ?assertError(
        {unexpected_skipped_blocks, 1, 0},
        ct_doctest:file(fixture("illustrative.md"), [{skipped_blocks, 1}])
    ),
    ?assertEqual(
        ok,
        ct_doctest:file(fixture("comment-only.md"), [{skipped_blocks, 1}])
    ),
    ?assertEqual(
        ok,
        ct_doctest:file(fixture("empty.md"), [{skipped_blocks, 0}])
    ).

documentation_inventory_contract() ->
    {ok, [{documentation_inventory, Inventory}]} =
        file:consult("test/fixtures/documentation-inventory.config"),
    Documents = maps:get(documents, Inventory),
    Paths = [maps:get(path, Document) || Document <- Documents],
    ?assertEqual(length(Paths), length(lists:usort(Paths))),
    Required = [
        <<"README.md">>,
        <<"CONTRIBUTING.md">>,
        <<"CODE_OF_CONDUCT.md">>,
        <<"SECURITY.md">>,
        <<"docs/security/threat-model.md">>,
        <<"CHANGELOG.md">>,
        <<"LICENSE">>,
        <<"docs/getting-started.md">>,
        <<"docs/installation.md">>,
        <<"docs/configuration.md">>,
        <<"docs/architecture.md">>,
        <<"docs/deployment.md">>,
        <<"docs/backends.md">>,
        <<"docs/interop/README.md">>,
        <<"docs/api/README.md">>,
        <<"docs/operations/log-events.md">>,
        <<"docs/operations/alarms.md">>,
        <<"docs/operations/lifecycle.md">>,
        <<"docs/operations/troubleshooting.md">>,
        <<"docs/operations/monitoring.md">>,
        <<"docs/development/architecture.md">>,
        <<"docs/development/coding-guidelines.md">>,
        <<"docs/development/module-design.md">>,
        <<"docs/development/behaviours.md">>,
        <<"docs/development/backend-development.md">>,
        <<"docs/development/event-processing.md">>,
        <<"docs/development/testing.md">>,
        <<"docs/adr/0001-license.md">>,
        <<"docs/adr/0002-toolchain-standards.md">>,
        <<"docs/adr/0003-vendor-id.md">>,
        <<"docs/adr/0004-stop-disconnect-cause.md">>,
        <<"docs/adr/0005-startup-peer-configuration.md">>,
        <<"docs/adr/0006-governance.md">>,
        <<"docs/adr/0007-realm-relay-routing.md">>
    ],
    ?assertEqual([], Required -- Paths),
    lists:foreach(fun validate_document_entry/1, Documents),
    DesignMaterial = maps:get(design_material, Inventory),
    ?assertEqual(
        lists:sort([
            <<"docs/increments/F1.md">>,
            <<"docs/increments/F2.md">>,
            <<"docs/increments/F3.md">>,
            <<"docs/increments/F14.md">>,
            <<"docs/project-plan.md">>,
            <<"specs/001-peer-connectivity/checklists/requirements.md">>,
            <<"specs/001-peer-connectivity/contracts/interfaces.md">>,
            <<"specs/001-peer-connectivity/data-model.md">>,
            <<"specs/001-peer-connectivity/plan.md">>,
            <<"specs/001-peer-connectivity/quickstart.md">>,
            <<"specs/001-peer-connectivity/research.md">>,
            <<"specs/001-peer-connectivity/spec.md">>,
            <<"specs/001-peer-connectivity/tasks.md">>,
            <<"specs/002-governance-ci/checklists/requirements.md">>,
            <<"specs/002-governance-ci/contracts/automation.md">>,
            <<"specs/002-governance-ci/contracts/documentation.md">>,
            <<"specs/002-governance-ci/data-model.md">>,
            <<"specs/002-governance-ci/plan.md">>,
            <<"specs/002-governance-ci/quickstart.md">>,
            <<"specs/002-governance-ci/research.md">>,
            <<"specs/002-governance-ci/spec.md">>,
            <<"specs/002-governance-ci/tasks.md">>,
            <<"specs/003-s6a-relay-routing/checklists/requirements.md">>,
            <<"specs/003-s6a-relay-routing/contracts/configuration.md">>,
            <<"specs/003-s6a-relay-routing/contracts/relay.md">>,
            <<"specs/003-s6a-relay-routing/data-model.md">>,
            <<"specs/003-s6a-relay-routing/plan.md">>,
            <<"specs/003-s6a-relay-routing/quickstart.md">>,
            <<"specs/003-s6a-relay-routing/research.md">>,
            <<"specs/003-s6a-relay-routing/spec.md">>,
            <<"specs/003-s6a-relay-routing/tasks.md">>,
            <<"specs/014-topology-hiding/checklists/requirements.md">>,
            <<"specs/014-topology-hiding/contracts/s6a-topology-hiding.md">>,
            <<"specs/014-topology-hiding/data-model.md">>,
            <<"specs/014-topology-hiding/plan.md">>,
            <<"specs/014-topology-hiding/quickstart.md">>,
            <<"specs/014-topology-hiding/research.md">>,
            <<"specs/014-topology-hiding/spec.md">>,
            <<"specs/014-topology-hiding/tasks.md">>,
            <<"specs/026-doic-overload-control/checklists/requirements.md">>,
            <<"specs/026-doic-overload-control/contracts/diameter-doic.md">>,
            <<"specs/026-doic-overload-control/data-model.md">>,
            <<"specs/026-doic-overload-control/plan.md">>,
            <<"specs/026-doic-overload-control/quickstart.md">>,
            <<"specs/026-doic-overload-control/research.md">>,
            <<"specs/026-doic-overload-control/spec.md">>,
            <<"specs/026-doic-overload-control/tasks.md">>
        ]),
        lists:sort(DesignMaterial)
    ),
    ModuleDoctests = maps:get(module_doctests, Inventory),
    ModuleNames = [maps:get(module, Entry) || Entry <- ModuleDoctests],
    ?assertEqual(length(ModuleNames), length(lists:usort(ModuleNames))),
    case application:load(opendsc) of
        ok -> ok;
        {error, {already_loaded, opendsc}} -> ok
    end,
    {ok, ApplicationModules} = application:get_key(opendsc, modules),
    GeneratedDictionaries = [
        etsi,
        opendsc_cx_r19,
        opendsc_s6a_r19,
        opendsc_s13_r19,
        opendsc_sh_r19,
        rfc4004_mip,
        rfc7683_oc,
        rfc8583,
        rfc7944,
        ts29229_cx
    ],
    ?assertEqual(
        lists:sort([
            Module
         || Module <- ApplicationModules, not lists:member(Module, GeneratedDictionaries)
        ]),
        lists:sort(ModuleNames)
    ),
    lists:foreach(fun validate_module_entry/1, ModuleDoctests),
    lists:foreach(
        fun(Path) -> ?assert(filelib:is_regular(binary_to_list(Path))) end,
        DesignMaterial
    ).

validate_document_entry(Document) ->
    ?assertEqual(
        [
            completing_increment,
            examples,
            introduced_release,
            path,
            purpose,
            state,
            title,
            visibility
        ],
        lists:sort(maps:keys(Document))
    ),
    Path = maps:get(path, Document),
    ?assert(filelib:is_regular(binary_to_list(Path))),
    ?assert(byte_size(maps:get(title, Document)) > 0),
    ?assert(byte_size(maps:get(purpose, Document)) > 0),
    ?assert(lists:member(maps:get(state, Document), [delivered, placeholder])),
    ?assert(lists:member(maps:get(visibility, Document), [public, internal])),
    Examples = maps:get(examples, Document),
    validate_examples(Examples, Path),
    {ok, Actual} = opendsc_example_inventory:markdown(binary_to_list(Path)),
    ?assertEqual(
        [
            {
                maps:get(line, Example),
                maps:get(language, Example),
                maps:get(classification, Example)
            }
         || Example <- Examples
        ],
        [
            {maps:get(line, Example), maps:get(language, Example), inventory_class(Example)}
         || Example <- Actual
        ]
    ).

inventory_class(#{classification := markdown}) ->
    runnable;
inventory_class(#{classification := Class}) ->
    Class.

validate_module_entry(Entry) ->
    ?assertEqual(
        [missing_tests, module, skipped_blocks],
        lists:sort(maps:keys(Entry))
    ),
    ?assert(is_list(maps:get(missing_tests, Entry))),
    ?assertEqual(
        length(maps:get(missing_tests, Entry)),
        length(lists:usort(maps:get(missing_tests, Entry)))
    ),
    ?assert(maps:get(skipped_blocks, Entry) >= 0).

validate_examples(Examples, Path) ->
    lists:foreach(
        fun(Example) ->
            ?assertEqual(Path, maps:get(document, Example)),
            ?assert(is_integer(maps:get(line, Example))),
            ?assert(byte_size(maps:get(language, Example)) > 0),
            case maps:get(classification, Example) of
                Class when Class =:= runnable; Class =:= shell ->
                    ?assert(maps:is_key(input, Example)),
                    ?assert(maps:is_key(expected_result, Example)),
                    ?assert(maps:is_key(setup, Example)),
                    ?assert(maps:is_key(cleanup, Example)),
                    ?assert(maps:get(timeout_seconds, Example) > 0);
                illustrative ->
                    ?assert(byte_size(maps:get(reason, Example)) > 0),
                    ?assertNot(maps:is_key(expected_result, Example));
                manual ->
                    ?assert(byte_size(maps:get(reason, Example)) > 0)
            end
        end,
        Examples
    ).

load_fixture(Root, Name, Module) ->
    Source = filename:join(Root, atom_to_list(Module) ++ ".erl"),
    {ok, _} = file:copy(fixture(Name), Source),
    {ok, Module, Beam} = compile:file(Source, [binary, debug_info, return_errors]),
    BeamPath = filename:join(Root, atom_to_list(Module) ++ ".beam"),
    ok = file:write_file(BeamPath, Beam),
    {module, Module} = code:load_binary(Module, BeamPath, Beam),
    Module.

unload(Module) ->
    code:delete(Module),
    code:purge(Module).

fixture(Name) ->
    filename:absname(filename:join(["test", "fixtures", "examples", Name])).

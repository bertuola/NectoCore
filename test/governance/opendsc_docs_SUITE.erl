-module(opendsc_docs_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").

-export([
    all/0,
    init_per_suite/1,
    end_per_suite/1,
    init_per_testcase/2,
    source_inventory/1,
    public_api_docs/1,
    configuration_docs/1,
    documentation_negative_controls/1,
    configuration_readers/1,
    module_examples/1,
    markdown_examples/1,
    shell_examples/1,
    guide_links/1
]).

all() ->
    [
        source_inventory,
        public_api_docs,
        configuration_docs,
        documentation_negative_controls,
        configuration_readers,
        module_examples,
        markdown_examples,
        shell_examples,
        guide_links
    ].

init_per_testcase(_TestCase, Config) ->
    ct:timetrap({seconds, 120}),
    Config.

init_per_suite(Config) ->
    {ok, Handler} = logger:get_handler_config(default),
    Primary = logger:get_primary_config(),
    [
        {original_opendsc_loaded, loaded(opendsc)},
        {original_opendsc_started, started(opendsc)},
        {original_default_formatter, maps:get(formatter, Handler)},
        {original_primary_level, maps:get(level, Primary)}
        | Config
    ].

end_per_suite(Config) ->
    OriginallyStarted = proplists:get_value(original_opendsc_started, Config),
    CurrentlyStarted = started(opendsc),
    case {OriginallyStarted, CurrentlyStarted} of
        {false, true} ->
            ok = application:stop(opendsc);
        {true, false} ->
            ct:fail(application_state_not_restored);
        _ ->
            ok
    end,
    OriginallyLoaded = proplists:get_value(original_opendsc_loaded, Config),
    case {OriginallyLoaded, loaded(opendsc)} of
        {false, true} ->
            ok = application:unload(opendsc);
        {true, false} ->
            ct:fail(application_load_state_not_restored);
        _ ->
            ok
    end,
    ok = logger:set_handler_config(
        default,
        formatter,
        proplists:get_value(original_default_formatter, Config)
    ),
    ok = logger:set_primary_config(level, proplists:get_value(original_primary_level, Config)),
    ok.

source_inventory(_Config) ->
    load_application(),
    ApplicationModules = source_application_modules(),
    SourceModules = lists:sort([
        list_to_atom(filename:basename(Path, ".erl"))
     || Path <- source_files()
    ]),
    ?assertEqual(SourceModules, ApplicationModules),
    lists:foreach(
        fun(Module) ->
            ?assertNotEqual(non_existing, code:which(Module))
        end,
        SourceModules
    ).

public_api_docs(_Config) ->
    load_application(),
    Modules = source_application_modules(),
    Missing = lists:append([missing_api_docs(Module) || Module <- Modules]),
    case Missing of
        [] ->
            ok;
        _ ->
            ct:fail({missing_public_api_documentation, Missing})
    end.

configuration_docs(_Config) ->
    load_application(),
    Schema = configuration_schema(),
    Modules = source_application_modules(),
    validate_schema(Schema, Modules),
    lists:foreach(
        fun(Module) ->
            ModuleRows = [Entry || Entry <- Schema, lists:member(Module, maps:get(readers, Entry))],
            compare_configuration_doc(Module, ModuleRows)
        end,
        [opendsc_config | lists:delete(opendsc_config, Modules)]
    ).

documentation_negative_controls(_Config) ->
    Root = filename:absname(
        filename:join([
            base_dir(),
            "documentation-contract-controls",
            os:getpid() ++ "-" ++ integer_to_list(erlang:unique_integer([positive]))
        ])
    ),
    ok = filelib:ensure_dir(filename:join(Root, "owner")),
    FixtureSource = filename:join(Root, "docs_missing_api_fixture.erl"),
    try
        MissingApi = load_documentation_fixture(
            FixtureSource,
            "missing_api_docs.erl.src"
        ),
        ModuleAndExports = missing_api_docs(
            MissingApi,
            fixture_documentation(),
            [{peer_id, 0}]
        ),
        ?assert(
            lists:member({docs_missing_api_fixture, moduledoc}, ModuleAndExports)
        ),
        ?assert(
            lists:member(
                {docs_missing_api_fixture, {function, hidden_helper, 0}},
                ModuleAndExports
            )
        ),
        ?assert(
            lists:member(
                {docs_missing_api_fixture, {type, peer_id, 0}},
                ModuleAndExports
            )
        ),
        ?assert(
            lists:member(
                {docs_missing_api_fixture, {callback, init, 1}},
                ModuleAndExports
            )
        ),
        ?assert(
            has_release_marker(
                necto_alarm,
                {function, pending, 0},
                [
                    {
                        {function, pending, 0},
                        [],
                        [],
                        #{en => <<"Introduced in F5 (unreleased).">>},
                        #{}
                    }
                ]
            )
        ),
        ?assertNot(
            has_release_marker(
                necto_alarm,
                {function, pending, 0},
                [{{function, pending, 0}, [], [], #{en => <<"Not yet released.">>}, #{}}]
            )
        ),
        ?assertNot(
            has_release_marker(
                opendsc_config,
                {function, pending, 0},
                [
                    {
                        {function, pending, 0},
                        [],
                        [],
                        #{en => <<"Introduced in F5 (unreleased).">>},
                        #{}
                    }
                ]
            )
        ),
        ?assertEqual(
            <<"#{on_timeout => false,result_codes => []}">>,
            schema_text(#{on_timeout => false, result_codes => []})
        ),
        ?assertEqual(
            [<<"priority">>, priority],
            parameter_literals(<<"routes[].peers[].priority">>)
        ),
        SchemaRows = [schema_row(Entry) || Entry <- configuration_schema()],
        ValidDoc = render_configuration_doc(SchemaRows),
        ?assertEqual(ok, configuration_doc_result(ValidDoc, SchemaRows)),
        [FirstRow | OtherRows] = SchemaRows,
        ?assertMatch(
            {error, {configuration_rows_mismatch, _, _}},
            configuration_doc_result(
                render_configuration_doc(OtherRows),
                SchemaRows
            )
        ),
        ?assertMatch(
            {error, {configuration_rows_mismatch, _, _}},
            configuration_doc_result(
                render_configuration_doc(
                    SchemaRows ++
                        [
                            [
                                <<"unexpected">>,
                                <<"peer_file">>,
                                <<"string">>,
                                <<"required">>,
                                <<"any">>,
                                <<"cold">>,
                                <<"skip">>
                            ]
                        ]
                ),
                SchemaRows
            )
        ),
        ?assertMatch(
            {error, {configuration_rows_mismatch, _, _}},
            configuration_doc_result(
                render_configuration_doc([
                    mutate_schema_cell(FirstRow, 4, <<"wrong-default">>)
                    | OtherRows
                ]),
                SchemaRows
            )
        ),
        ?assertMatch(
            {error, {configuration_rows_mismatch, _, _}},
            configuration_doc_result(
                render_configuration_doc([
                    mutate_schema_cell(FirstRow, 3, <<"wrong-unit">>)
                    | OtherRows
                ]),
                SchemaRows
            )
        )
    after
        unload_fixture(docs_missing_api_fixture),
        _ = file:delete(FixtureSource),
        ok = file:del_dir(Root),
        ?assertNot(filelib:is_dir(Root))
    end.

configuration_readers(_Config) ->
    load_application(),
    Schema = configuration_schema(),
    Inventory = documentation_inventory(),
    Classifications = maps:get(reader_classifications, Inventory),
    Modules = source_application_modules(),
    ModuleReads = maps:from_list([{Module, module_field_reads(Module)} || Module <- Modules]),
    lists:foreach(
        fun(Entry) ->
            Parameter = maps:get(parameter, Entry),
            DirectReaders = [
                Module
             || Module <- Modules,
                lists:any(
                    fun(Key) -> lists:member(Key, maps:get(Module, ModuleReads)) end,
                    parameter_literals(Parameter)
                )
            ],
            OtherSourceReaders = [
                maps:get(module, Classification)
             || Classification <- Classifications,
                maps:get(parameter, Classification) =:= Parameter,
                lists:member(
                    maps:get(classification, Classification),
                    [bootstrap_key_collision, context_key_collision]
                )
            ],
            ClassifiedReaders = [
                maps:get(module, Classification)
             || Classification <- Classifications,
                maps:get(parameter, Classification) =:= Parameter,
                lists:member(
                    maps:get(classification, Classification),
                    [callback_argument, helper_argument]
                )
            ],
            Expected = lists:sort(maps:get(readers, Entry)),
            Actual = lists:sort(
                lists:usort(
                    (DirectReaders -- OtherSourceReaders) ++ ClassifiedReaders
                )
            ),
            case Expected =:= Actual of
                true -> ok;
                false -> ct:fail({configuration_reader_mismatch, Parameter, Expected, Actual})
            end
        end,
        Schema
    ),
    ?assertEqual(
        [
            #{
                parameter => <<"global.capx_timeout_ms">>,
                module => opendsc_registry,
                classification => helper_argument,
                evidence =>
                    <<"opendsc_registry passes capx_timeout_ms to connection_timer/4 when selecting a Capx diagnostic deadline.">>
            },
            #{
                parameter => <<"global.dpa_timeout_ms">>,
                module => opendsc_registry,
                classification => helper_argument,
                evidence =>
                    <<"opendsc_registry passes dpa_timeout_ms to connection_timer/4 when selecting a DPA diagnostic deadline.">>
            },
            #{
                parameter => <<"global.dpa_timeout_ms">>,
                module => opendsc_diameter_cb,
                classification => callback_argument,
                evidence =>
                    <<"opendsc_service reads dpa_timeout_ms and passes the scalar to the Diameter disconnect callback.">>
            },
            #{
                parameter => <<"peers[].id">>,
                module => opendsc_config,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_config validates peer IDs in normalized snapshots, not the listener or route schema fields.">>
            },
            #{
                parameter => <<"peers[].id">>,
                module => opendsc,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc reads the selected backend binding ID, not a peer-file peer ID.">>
            },
            #{
                parameter => <<"peers[].id">>,
                module => opendsc_backend_health,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_backend_health reads backend binding IDs, not peer-file peer IDs.">>
            },
            #{
                parameter => <<"peers[].id">>,
                module => necto_audit_handler,
                classification => context_key_collision,
                evidence =>
                    <<"necto_audit_handler matches the fixed OTP logger handler ID during restoration, not peer-file peer IDs.">>
            },
            #{
                parameter => <<"peers[].id">>,
                module => opendsc_screening,
                classification => helper_argument,
                evidence =>
                    <<"opendsc_screening indexes enabled configured peers for the topology default.">>
            },
            #{
                parameter => <<"peers[].diameter_realm">>,
                module => opendsc_screening,
                classification => helper_argument,
                evidence =>
                    <<"opendsc_config passes normalized peers to opendsc_screening, which reads inbound peer realms when inferring the topology default.">>
            },
            #{
                parameter => routes,
                module => opendsc_screening,
                classification => helper_argument,
                evidence =>
                    <<"opendsc_config supplies normalized routes from one operational generation.">>
            },
            #{
                parameter => default_route,
                module => opendsc_screening,
                classification => helper_argument,
                evidence =>
                    <<"opendsc_config supplies the default route; any configured value disables inference.">>
            },
            #{
                parameter => <<"global.origin_realm">>,
                module => opendsc_screening,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_screening reads configured peer realms, not the bootstrap realm.">>
            },
            #{
                parameter => <<"peers[].local_identity">>,
                module => opendsc_backend_dispatch,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_backend_dispatch reads the caller-supplied request identity, not peer-file identity assignments.">>
            },
            #{
                parameter => <<"routes[].action">>,
                module => opendsc_screening,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_screening reads partner rejection actions, not route actions.">>
            },
            #{
                parameter => <<"routes[].realm">>,
                module => opendsc_roles,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_roles reads role mapping realms, not route realms.">>
            },
            #{
                parameter => <<"routes[].application_id">>,
                module => opendsc_roles,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_roles reads role mapping application IDs, not route application IDs.">>
            },
            #{
                parameter => <<"routes[].application_id">>,
                module => opendsc_config,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_config reads role mapping application IDs in the normalized snapshot, not route application IDs.">>
            },
            #{
                parameter => <<"routes[].application_id">>,
                module => opendsc_backend_dispatch,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_backend_dispatch reads the application ID passed in request context, not a configured route.">>
            },
            #{
                parameter => <<"routes[].application_id">>,
                module => opendsc_screening,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_screening reads application_id from request context, not a configured route.">>
            },
            #{
                parameter => <<"peers[].diameter_host">>,
                module => opendsc_config,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_config validates normalized peer host identities, not the operational-file reader responsibility.">>
            },
            #{
                parameter => <<"peers[].diameter_host">>,
                module => opendsc_diameter_cb,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_diameter_cb reads origin_host from request and peer context, not peer-file configuration.">>
            },
            #{
                parameter => <<"peers[].diameter_host">>,
                module => opendsc_screening,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_screening reads origin_host from request context, not peer-file configuration.">>
            },
            #{
                parameter => <<"peers[].s6a_node_type">>,
                module => opendsc_config,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_config validates normalized partner node-type mappings against peer node types; peer-file field decoding is owned by opendsc_config_schema.">>
            },
            #{
                parameter => <<"peers[].diameter_realm">>,
                module => opendsc_config,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_config reads origin_realm in startup-refusal context, not as the peer-file decoder.">>
            },
            #{
                parameter => <<"global.origin_realm">>,
                module => opendsc_config,
                classification => bootstrap_key_collision,
                evidence =>
                    <<"opendsc_config reads bootstrap origin_realm when reporting startup refusal, not peer-file identities.">>
            },
            #{
                parameter => <<"peers[].diameter_realm">>,
                module => opendsc_app,
                classification => bootstrap_key_collision,
                evidence =>
                    <<"opendsc_app reads bootstrap origin_realm from the normalized configuration map; it does not read peer-file entries.">>
            },
            #{
                parameter => <<"peers[].diameter_realm">>,
                module => opendsc_service,
                classification => bootstrap_key_collision,
                evidence =>
                    <<"opendsc_service reads bootstrap origin_realm for Diameter capabilities; it does not read peer-file entries.">>
            },
            #{
                parameter => <<"peers[].diameter_realm">>,
                module => opendsc,
                classification => bootstrap_key_collision,
                evidence =>
                    <<"opendsc reads the selected hosted identity's configured realm, not a peer-file realm.">>
            },
            #{
                parameter => <<"global.origin_host">>,
                module => opendsc_routing,
                classification => bootstrap_key_collision,
                evidence =>
                    <<"opendsc_routing reads peer origin_host when compiling route targets, not bootstrap origin_host.">>
            },
            #{
                parameter => <<"global.origin_host">>,
                module => opendsc_config_store,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_config_store serializes normalized peer origin_host as diameter_host, not the bootstrap identity.">>
            },
            #{
                parameter => <<"global.origin_host">>,
                module => necto_core_log,
                classification => context_key_collision,
                evidence =>
                    <<"necto_core_log reads origin_host from an event context map; it does not read bootstrap configuration.">>
            },
            #{
                parameter => <<"global.origin_host">>,
                module => opendsc_diameter_cb,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_diameter_cb reads origin_host from request and peer context, not bootstrap configuration.">>
            },
            #{
                parameter => <<"global.origin_host">>,
                module => opendsc_screening,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_screening reads origin_host from request context, not bootstrap configuration.">>
            },
            #{
                parameter => <<"global.origin_realm">>,
                module => necto_core_log,
                classification => context_key_collision,
                evidence =>
                    <<"necto_core_log reads origin_realm from an event context map; it does not read bootstrap configuration.">>
            },
            #{
                parameter => <<"global.origin_realm">>,
                module => opendsc_config_store,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_config_store serializes normalized peer origin_realm as diameter_realm, not the bootstrap identity.">>
            },
            #{
                parameter => <<"global.origin_realm">>,
                module => opendsc_diameter_cb,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_diameter_cb reads origin_realm from the inbound request envelope for screening, not bootstrap configuration.">>
            },
            #{
                parameter => schema_version,
                module => opendsc_config,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_config treats schema_version as import-format metadata, separate from runtime hot/warm values.">>
            },
            #{
                parameter => schema_version,
                module => opendsc_config_store,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_config_store verifies the stored-document schema marker; it does not decode the peer-file schema.">>
            },
            #{
                parameter => sctp_parameter_sets,
                module => opendsc_config,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_config validates warm SCTP peer parameters in normalized snapshots, not the schema decoder field.">>
            },
            #{
                parameter => sctp_parameter_sets,
                module => opendsc_config_store,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_config_store serializes the normalized SCTP parameter-set container; schema decoding remains elsewhere.">>
            },
            #{
                parameter => routes,
                module => opendsc_config,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_config compiles hot normalized routes; peer-file schema decoding remains owned by opendsc_config_schema.">>
            },
            #{
                parameter => routes,
                module => opendsc_config_store,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_config_store serializes hot route contents without interpreting routing semantics.">>
            },
            #{
                parameter => <<"routes[].realm">>,
                module => opendsc_config,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_config compiles the hot, already normalized route realm rather than decoding route fields.">>
            },
            #{
                parameter => <<"routes[].realm">>,
                module => opendsc_diameter_cb,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_diameter_cb reads realm from the inbound request envelope for role selection and screening, not route configuration.">>
            },
            #{
                parameter => <<"routes[].peers">>,
                module => opendsc_capture,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_capture reads the top-level operational peer list, not route candidates.">>
            },
            #{
                parameter => <<"routes[].peers">>,
                module => opendsc_config,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_config validates the top-level peer list separately; route candidate lists are consumed by the routing compiler.">>
            },
            #{
                parameter => <<"routes[].peers">>,
                module => opendsc_config_store,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_config_store serializes the operational peer list, not the hot nested route candidate list.">>
            },
            #{
                parameter => <<"routes[].peers">>,
                module => necto_alarm_sup,
                classification => context_key_collision,
                evidence =>
                    <<"necto_alarm_sup receives the top-level operational peer list, not route candidates.">>
            },
            #{
                parameter => <<"routes[].peers">>,
                module => opendsc_service,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_service starts from the top-level operational peer list, not route candidates.">>
            },
            #{
                parameter => default_route,
                module => opendsc_config,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_config passes the normalized default route to the compiler without decoding it.">>
            },
            #{
                parameter => <<"global.vendor_id">>,
                module => necto_core_log,
                classification => context_key_collision,
                evidence =>
                    <<"necto_core_log reads vendor_id from event context; it does not read bootstrap configuration.">>
            },
            #{
                parameter => <<"global.vendor_id">>,
                module => opendsc_config,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_config reads vendor_id from operational AVP selectors; it does not read bootstrap vendor_id directly.">>
            },
            #{
                parameter => <<"global.vendor_id">>,
                module => opendsc_diameter_cb,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_diameter_cb reads vendor_id from peer capabilities and AVP headers, not bootstrap vendor_id.">>
            },
            #{
                parameter => <<"peers[].diameter_host">>,
                module => necto_core_log,
                classification => context_key_collision,
                evidence =>
                    <<"necto_core_log reads exchanged/configured identity fields from event context, not peer-file configuration.">>
            },
            #{
                parameter => <<"peers[].diameter_realm">>,
                module => necto_core_log,
                classification => context_key_collision,
                evidence =>
                    <<"necto_core_log reads exchanged/configured identity fields from event context, not peer-file configuration.">>
            },
            #{
                parameter => <<"peers[].diameter_realm">>,
                module => opendsc_diameter_cb,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_diameter_cb reads origin_realm from the inbound request envelope for screening, not peer-file configuration.">>
            },
            #{
                parameter => <<"peers[].id">>,
                module => opendsc_diameter_cb,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_diameter_cb reads policy id from request-local partner policy context, not peer-file configuration.">>
            },
            #{
                parameter => <<"routes[].peer_id">>,
                module => opendsc_capture,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_capture reads the selected capture peer ID, not route configuration.">>
            },
            #{
                parameter => <<"routes[].peer_id">>,
                module => necto_metrics,
                classification => context_key_collision,
                evidence =>
                    <<"necto_metrics normalizes a telemetry peer dimension, not route configuration.">>
            },
            #{
                parameter => <<"routes[].peer_id">>,
                module => necto_core_log,
                classification => context_key_collision,
                evidence =>
                    <<"necto_core_log reads peer_id from event context; it does not read startup route configuration.">>
            },
            #{
                parameter => <<"routes[].peer_id">>,
                module => opendsc_service,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_service reads peer_id from staged generation metadata; it does not read route peer IDs.">>
            },
            #{
                parameter => <<"routes[].peer_id">>,
                module => opendsc_config,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_config records peer_id in transport inverse intent; it does not read route peer IDs.">>
            },
            #{
                parameter => <<"peers[].direction">>,
                module => necto_core_log,
                classification => context_key_collision,
                evidence =>
                    <<"necto_core_log reads direction from event context; it does not read peer-file configuration.">>
            },
            #{
                parameter => <<"peers[].enabled">>,
                module => opendsc_config_credentials,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_config_credentials reads management-user enabled state, not peer administrative state.">>
            },
            #{
                parameter => <<"peers[].listener_id">>,
                module => opendsc_registry,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_registry consumes an already staged peer binding token; operational-file decoding remains owned by opendsc_config_schema.">>
            },
            #{
                parameter => <<"peers[].bind_device">>,
                module => opendsc_registry,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_registry compares a staged peer binding with its listener catalogue endpoint; bootstrap decoding remains owned by opendsc_config_schema.">>
            },
            #{
                parameter => <<"peers[].local_address">>,
                module => necto_core_log,
                classification => context_key_collision,
                evidence =>
                    <<"necto_core_log reads local_address from event context; it does not read peer-file configuration.">>
            },
            #{
                parameter => <<"peers[].local_port">>,
                module => necto_core_log,
                classification => context_key_collision,
                evidence =>
                    <<"necto_core_log reads local_port from event context; it does not read peer-file configuration.">>
            },
            #{
                parameter => <<"global.vendor_id">>,
                module => opendsc_routing,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_routing reads dictionary descriptor and AVP selector vendor_id, not bootstrap vendor_id.">>
            },
            #{
                parameter => <<"routes[].application_id">>,
                module => opendsc_diameter_cb,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_diameter_cb reads the request header application_id from routing context, not a configured route key.">>
            },
            #{
                parameter => <<"routes[].application_id">>,
                module => necto_core_log,
                classification => context_key_collision,
                evidence =>
                    <<"necto_core_log reads application_id from event context, not route configuration.">>
            },
            #{
                parameter => <<"routes[].action">>,
                module => opendsc_registry,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_registry reads pending alarm transition action, not the relay route action.">>
            },
            #{
                parameter => <<"routes[].action">>,
                module => opendsc_config,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_config reads transport inverse action metadata, not configured route actions.">>
            },
            #{
                parameter => <<"routes[].peers">>,
                module => necto_alarm_store,
                classification => context_key_collision,
                evidence =>
                    <<"necto_alarm_store reads its configured alarm peer-id inventory from state, not route candidates.">>
            },
            #{
                parameter => <<"routes[].peers">>,
                module => opendsc_app,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_app reads the operational file top-level peers list, not a route candidate pool.">>
            },
            #{
                parameter => <<"routes[].peers">>,
                module => opendsc,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc reads the active snapshot's top-level configured peers for management observations, not route candidates.">>
            },
            #{
                parameter => schema_version,
                module => opendsc_backup,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_backup validates the authenticated archive schema version, not the peer-file schema version.">>
            },
            #{
                parameter => <<"routes[].peers[].priority">>,
                module => opendsc_diameter_cb,
                classification => context_key_collision,
                evidence =>
                    <<"opendsc_diameter_cb reads selected-peer priority for the selection event; routing owns priority selection.">>
            },
            #{
                parameter => <<"routes[].realm">>,
                module => opendsc_config_schema,
                classification => helper_argument,
                evidence =>
                    <<"route_required receives the literal realm key and validates it through realm_identity; no direct maps read exists in the caller.">>
            },
            #{
                parameter => <<"routes[].peer_id">>,
                module => opendsc_config_schema,
                classification => helper_argument,
                evidence =>
                    <<"route_required receives the literal peer_id key and peer_identifier validates the exact retained-peer reference.">>
            },
            #{
                parameter => <<"peers[].diameter_host">>,
                module => opendsc_config_schema,
                classification => helper_argument,
                evidence =>
                    <<"peer selects the schema-specific Diameter host key before the identity validator consumes it.">>
            },
            #{
                parameter => <<"peers[].diameter_host">>,
                module => opendsc_config_store,
                classification => helper_argument,
                evidence =>
                    <<"serialize_peer exports the normalized host identity under the current diameter_host key.">>
            },
            #{
                parameter => <<"peers[].diameter_host">>,
                module => opendsc_registry,
                classification => helper_argument,
                evidence =>
                    <<"the registry receives the normalized peer host identity for serialized admission and live-status views.">>
            },
            #{
                parameter => <<"peers[].diameter_host">>,
                module => opendsc_routing,
                classification => helper_argument,
                evidence =>
                    <<"routing compiles the normalized peer host identity for configured route targets.">>
            },
            #{
                parameter => <<"peers[].diameter_realm">>,
                module => opendsc_config_schema,
                classification => helper_argument,
                evidence =>
                    <<"peer selects the schema-specific Diameter realm key before the identity validator consumes it.">>
            },
            #{
                parameter => <<"peers[].diameter_realm">>,
                module => opendsc_config_store,
                classification => helper_argument,
                evidence =>
                    <<"serialize_peer exports the normalized realm identity under the current diameter_realm key.">>
            },
            #{
                parameter => <<"peers[].diameter_realm">>,
                module => opendsc_registry,
                classification => helper_argument,
                evidence =>
                    <<"the registry receives the normalized peer realm identity for serialized admission and live-status views.">>
            },
            #{
                parameter => drain_timeout_ms,
                module => opendsc_app,
                classification => helper_argument,
                evidence =>
                    <<"opendsc_app passes the validated cold bootstrap drain timeout into the supervised service tree.">>
            },
            #{
                parameter => drain_timeout_ms,
                module => opendsc_lifecycle,
                classification => helper_argument,
                evidence =>
                    <<"opendsc_lifecycle receives the validated cold bootstrap drain timeout from the service startup path.">>
            }
        ],
        Classifications
    ).

module_examples(_Config) ->
    load_application(),
    Modules = source_application_modules(),
    Inventory = documentation_inventory(),
    Entries = maps:get(module_doctests, Inventory),
    ?assertEqual(
        lists:sort(Modules),
        lists:sort([maps:get(module, Entry) || Entry <- Entries])
    ),
    lists:foreach(
        fun(Entry) ->
            Module = maps:get(module, Entry),
            Result = ct_doctest:module(
                Module,
                [
                    {missing_tests, maps:get(missing_tests, Entry)},
                    {skipped_blocks, maps:get(skipped_blocks, Entry)}
                ]
            ),
            case Result of
                ok ->
                    ct:pal(
                        "module doctest ~p: expected missing functions=~p, skipped blocks=~p; reproduction: ct_doctest:module(~p, ...)",
                        [
                            Module,
                            length(maps:get(missing_tests, Entry)),
                            maps:get(skipped_blocks, Entry),
                            Module
                        ]
                    );
                Other ->
                    ct:fail({module_doctest_failed, Module, Other})
            end
        end,
        Entries
    ).

markdown_examples(_Config) ->
    Inventory = documentation_inventory(),
    Root = source_root(),
    lists:foreach(
        fun(Document) ->
            RelativePath = binary_to_list(maps:get(path, Document)),
            Path = filename:join(Root, RelativePath),
            {ok, Contents} = file:read_file(Path),
            ?assert(byte_size(Contents) > 0),
            {ok, Examples} = opendsc_example_inventory:markdown(Path),
            ?assertEqual(
                [
                    {
                        maps:get(line, Example),
                        maps:get(language, Example),
                        maps:get(classification, Example)
                    }
                 || Example <- maps:get(examples, Document)
                ],
                [
                    {maps:get(line, Example), maps:get(language, Example), inventory_class(Example)}
                 || Example <- Examples
                ]
            ),
            ExpectedSkipped = length([
                Example
             || Example <- Examples,
                maps:get(language, Example) =:= <<"erlang">>,
                lists:member(maps:get(classification, Example), [illustrative, manual])
            ]),
            Result = ct_doctest:file(Path, [{skipped_blocks, ExpectedSkipped}]),
            case Result of
                ok ->
                    ct:pal(
                        "Markdown doctest ~s: expected skipped blocks=~p; reproduction: ct_doctest:file(~s, [{skipped_blocks, ~p}])",
                        [RelativePath, ExpectedSkipped, RelativePath, ExpectedSkipped]
                    );
                Other ->
                    ct:fail({markdown_doctest_failed, RelativePath, Other})
            end
        end,
        [
            Document
         || Document <- maps:get(documents, Inventory),
            filename:extension(binary_to_list(maps:get(path, Document))) =:= ".md"
        ]
    ).

inventory_class(#{classification := markdown}) ->
    runnable;
inventory_class(#{classification := Class}) ->
    Class.

shell_examples(_Config) ->
    Inventory = documentation_inventory(),
    Root = source_root(),
    ShellExamples = [
        {Document, Example}
     || Document <- maps:get(documents, Inventory),
        Example <- maps:get(examples, Document),
        maps:get(classification, Example) =:= shell
    ],
    ?assert(ShellExamples =/= []),
    lists:foreach(
        fun({Document, Example}) ->
            ?assert(maps:get(timeout_seconds, Example) =< 30),
            ?assert(byte_size(maps:get(setup, Example)) > 0),
            ?assert(byte_size(maps:get(cleanup, Example)) > 0),
            Input = maps:get(input, Example),
            case Input of
                <<"escript scripts/check_otp.escript">> ->
                    Output = run_toolchain_guard(Root, maps:get(timeout_seconds, Example)),
                    Expected = maps:get(expected_result, Example),
                    case binary:match(Output, Expected) of
                        nomatch ->
                            ct:fail({
                                shell_example_output_mismatch,
                                maps:get(path, Document),
                                maps:get(line, Example),
                                Input,
                                Expected,
                                Output
                            });
                        _ ->
                            ct:pal(
                                "Shell example ~s:~p; command=~s; expected=~s; observed=~s",
                                [
                                    maps:get(path, Document),
                                    maps:get(line, Example),
                                    Input,
                                    Expected,
                                    Output
                                ]
                            )
                    end;
                _ ->
                    ct:fail({
                        unsupported_shell_example,
                        maps:get(path, Document),
                        maps:get(line, Example),
                        Input
                    })
            end
        end,
        ShellExamples
    ).

guide_links(_Config) ->
    Inventory = documentation_inventory(),
    Root = source_root(),
    lists:foreach(
        fun(Document) ->
            RelativePath = binary_to_list(maps:get(path, Document)),
            Source = filename:join(Root, RelativePath),
            {ok, Contents} = file:read_file(Source),
            lists:foreach(
                fun(Target) ->
                    verify_local_link(Root, RelativePath, Target)
                end,
                markdown_link_targets(Contents)
            )
        end,
        [
            Document
         || Document <- maps:get(documents, Inventory),
            filename:extension(binary_to_list(maps:get(path, Document))) =:= ".md"
        ]
    ).

markdown_link_targets(Contents) ->
    case
        re:run(
            Contents,
            <<"\\[[^\\]]+\\]\\(([^)]+)\\)">>,
            [global, {capture, [1], binary}]
        )
    of
        {match, Matches} -> [hd(Match) || Match <- Matches];
        nomatch -> []
    end.

verify_local_link(_Root, _Source, <<"#", _/binary>>) ->
    ok;
verify_local_link(_Root, _Source, <<"http://", _/binary>>) ->
    ok;
verify_local_link(_Root, _Source, <<"https://", _/binary>>) ->
    ok;
verify_local_link(_Root, _Source, <<"mailto:", _/binary>>) ->
    ok;
verify_local_link(Root, Source, TargetWithTitle) ->
    Target = hd(binary:split(TargetWithTitle, <<" ">>)),
    TargetPath = hd(binary:split(Target, <<"#">>)),
    case TargetPath of
        <<>> ->
            ok;
        _ ->
            Resolved = filename:absname(
                filename:join([
                    Root,
                    filename:dirname(Source),
                    binary_to_list(TargetPath)
                ])
            ),
            case filelib:is_regular(Resolved) of
                true ->
                    ok;
                false ->
                    ct:fail({broken_guide_link, Source, Target, Resolved})
            end
    end.

run_toolchain_guard(Root, TimeoutSeconds) ->
    case os:find_executable("escript") of
        false ->
            ct:fail(escript_not_found);
        Executable ->
            Port = open_port(
                {spawn_executable, Executable},
                [
                    binary,
                    exit_status,
                    use_stdio,
                    stderr_to_stdout,
                    {args, ["scripts/check_otp.escript"]},
                    {cd, Root}
                ]
            ),
            collect_port(
                Port,
                erlang:monotonic_time(millisecond) + TimeoutSeconds * 1000,
                []
            )
    end.

collect_port(Port, Deadline, Acc) ->
    Remaining = max(0, Deadline - erlang:monotonic_time(millisecond)),
    receive
        {Port, {data, Data}} ->
            collect_port(Port, Deadline, [Data | Acc]);
        {Port, {exit_status, 0}} ->
            iolist_to_binary(lists:reverse(Acc));
        {Port, {exit_status, Status}} ->
            ct:fail({shell_example_exit_status, Status, iolist_to_binary(lists:reverse(Acc))})
    after Remaining ->
        true = port_close(Port),
        ct:fail({shell_example_timeout, Deadline, iolist_to_binary(lists:reverse(Acc))})
    end.

documentation_inventory() ->
    Path = filename:join([source_root(), "test", "fixtures", "documentation-inventory.config"]),
    case file:consult(Path) of
        {ok, [{documentation_inventory, Inventory}]} when is_map(Inventory) ->
            Inventory;
        Other ->
            ct:fail({invalid_documentation_inventory, Path, Other})
    end.

module_field_reads(Module) ->
    Path = source_file(Module),
    case epp:parse_file(Path, [], []) of
        {ok, Forms} ->
            lists:usort(lists:append([field_read(Node) || Node <- syntax_nodes(Forms)]));
        Other ->
            ct:fail({source_parse_failed, Module, Other})
    end.

source_files() ->
    lists:foldl(
        fun(Directory, Files) ->
            filelib:fold_files(
                Directory,
                ".*\\.erl$",
                true,
                fun(Path, Acc) -> [Path | Acc] end,
                Files
            )
        end,
        [],
        opendsc_config_test_support:application_source_directories(source_root())
    ).

source_application_modules() ->
    {ok, PlatformModules} = application:get_key(opendsc, modules),
    DiameterModules =
        case application:get_key(opendsc_diameter, modules) of
            {ok, Modules} -> Modules;
            undefined -> []
        end,
    ApplicationModules = PlatformModules ++ DiameterModules,
    GeneratedDictionaries = [
        etsi,
        opendsc_cx_r19,
        opendsc_s6a_r19,
        opendsc_s13_r19,
        opendsc_sh_r19,
        opendsc_slg_r19,
        opendsc_slh_r19,
        opendsc_doic_rfc8581,
        rfc4004_mip,
        rfc7683_oc,
        rfc7944,
        rfc8583,
        ts29229_cx
    ],
    lists:sort([
        Module
     || Module <- ApplicationModules,
        not lists:member(Module, GeneratedDictionaries)
    ]).

source_file(Module) ->
    Matches = [
        Path
     || Path <- source_files(),
        filename:basename(Path, ".erl") =:= atom_to_list(Module)
    ],
    case Matches of
        [Path] -> Path;
        _ -> ct:fail({source_file_not_unique, Module, Matches})
    end.

field_read({call, _, {remote, _, {atom, _, maps}, {atom, _, Function}}, [Keys, _Map | _]}) when
    Function =:= get; Function =:= find; Function =:= is_key
->
    literal_keys(Keys);
field_read({call, _, {remote, _, {atom, _, maps}, {atom, _, with}}, [Keys, _Map]}) ->
    literal_list(Keys);
field_read({call, _, {atom, _, required}, [Key, _Map | _]}) ->
    literal_keys(Key);
field_read({map_field_exact, _, Key, _Value}) ->
    literal_keys(Key);
field_read(_) ->
    [].

parameter_literals(Parameter) when is_atom(Parameter) ->
    [Parameter, atom_to_binary(Parameter)];
parameter_literals(Parameter) when is_binary(Parameter) ->
    Property = lists:last(binary:split(Parameter, <<".">>, [global])),
    [Property, binary_to_existing_atom(Property, utf8)].

literal_keys({atom, _, Value}) ->
    [Value];
literal_keys({bin, _, Elements}) ->
    case literal_binary(Elements, []) of
        {ok, Value} -> [Value];
        error -> []
    end;
literal_keys(_) ->
    [].

literal_binary([], Acc) ->
    {ok, iolist_to_binary(lists:reverse(Acc))};
literal_binary(
    [{bin_element, _, {string, _, Value}, default, default} | Rest],
    Acc
) ->
    literal_binary(Rest, [unicode:characters_to_binary(Value) | Acc]);
literal_binary(
    [{bin_element, _, {integer, _, Value}, default, default} | Rest],
    Acc
) ->
    literal_binary(Rest, [<<Value>> | Acc]);
literal_binary(_, _) ->
    error.

literal_list({nil, _}) ->
    [];
literal_list({cons, _, Head, Tail}) ->
    literal_keys(Head) ++ literal_list(Tail);
literal_list(_) ->
    [].

syntax_nodes(Term) when is_tuple(Term) ->
    [Term | lists:append([syntax_nodes(Element) || Element <- tuple_to_list(Term)])];
syntax_nodes([Head | Tail]) ->
    syntax_nodes(Head) ++ syntax_nodes(Tail);
syntax_nodes([]) ->
    [];
syntax_nodes(_) ->
    [].

loaded(Application) ->
    lists:keymember(Application, 1, application:loaded_applications()).

started(Application) ->
    lists:keymember(Application, 1, application:which_applications()).

load_application() ->
    case application:load(opendsc) of
        ok -> ok;
        {error, {already_loaded, opendsc}} -> ok;
        {error, Reason} -> ct:fail({application_load_failed, Reason})
    end,
    Manifest = filename:join([source_root(), "apps", "opendsc_diameter", "src",
        "opendsc_diameter.app.src"]),
    case filelib:is_regular(Manifest) of
        true ->
            case application:load(opendsc_diameter) of
                ok -> ok;
                {error, {already_loaded, opendsc_diameter}} -> ok;
                {error, DiameterReason} -> ct:fail({application_load_failed, DiameterReason})
            end;
        false ->
            ok
    end.

missing_api_docs(Module) ->
    case code:get_doc(Module) of
        {ok, Documentation} ->
            missing_api_docs(Module, Documentation);
        Other ->
            [{Module, {documentation_chunk_unavailable, Other}}]
    end.

missing_api_docs(Module, Documentation) ->
    missing_api_docs(Module, Documentation, exported_types(Module)).

missing_api_docs(Module, {docs_v1, _, _, _, ModuleDoc, _, Entries}, ExportedTypes) ->
    MissingModule =
        case has_documentation(ModuleDoc) of
            true -> [];
            false -> [{Module, moduledoc}]
        end,
    MissingFunctions = [
        {Module, {function, Name, Arity}}
     || {Name, Arity} <- documented_exports(Module),
        not has_documented_entry({function, Name, Arity}, Entries) orelse
            not has_release_marker(Module, {function, Name, Arity}, Entries)
    ],
    MissingTypes = [
        {Module, {type, Name, Arity}}
     || {Name, Arity} <- ExportedTypes,
        not has_documented_entry({type, Name, Arity}, Entries)
    ],
    MissingCallbacks = [
        {Module, {callback, Name, Arity}}
     || {{callback, Name, Arity}, _, _, Documentation, _} <- Entries,
        not has_documentation(Documentation)
    ],
    MissingModule ++ MissingFunctions ++ MissingTypes ++ MissingCallbacks.

fixture_documentation() ->
    {docs_v1, 1, erlang, <<"text/markdown">>, false, #{}, [
        {{function, documented, 0}, [], [], #{en => <<"Introduced in 0.1.0.">>}, #{}},
        {{callback, init, 1}, [], [], false, #{}}
    ]}.

documented_exports(Module) ->
    %% module_info/0,1 and behaviour_info/1 are compiler-generated, not application API.
    [
        {Name, Arity}
     || {Name, Arity} <- Module:module_info(exports),
        Name =/= module_info,
        Name =/= behaviour_info
    ].

exported_types(Module) ->
    case code:get_object_code(Module) of
        {Module, Beam, _Filename} ->
            exported_types_from_beam(Module, Beam);
        error ->
            ct:fail({object_code_unavailable, Module})
    end.

exported_types_from_beam(Module, Beam) ->
    case beam_lib:chunks(Beam, [abstract_code]) of
        {ok, {Module, [{abstract_code, {raw_abstract_v1, Forms}}]}} ->
            lists:append([
                Types
             || {attribute, _, export_type, Types} <- Forms
            ]);
        Other ->
            ct:fail({abstract_code_unavailable, Module, Other})
    end.

has_documented_entry(Key, Entries) ->
    case lists:keyfind(Key, 1, Entries) of
        {Key, _, _, Documentation, _} -> has_documentation(Documentation);
        false -> false
    end.

has_release_marker(Module, Key, Entries) ->
    case lists:keyfind(Key, 1, Entries) of
        {Key, _, _, Documentation, _} when is_map(Documentation) ->
            lists:any(
                fun(Value) ->
                    is_binary(Value) andalso
                        (binary:match(Value, <<"Introduced in 0.1.0.">>) =/= nomatch orelse
                            (is_f5_module(Module) andalso
                                binary:match(Value, <<"Introduced in F5 (unreleased).">>) =/=
                                    nomatch))
                end,
                maps:values(Documentation)
            );
        _ ->
            false
    end.

is_f5_module(Module) ->
    Module =:= necto_alarm orelse lists:prefix("opendsc_alarm_", atom_to_list(Module)).

has_documentation(Documentation) when is_map(Documentation) ->
    lists:any(
        fun(Value) -> is_binary(Value) andalso byte_size(Value) > 0 end,
        maps:values(Documentation)
    );
has_documentation(_) ->
    false.

configuration_schema() ->
    {module, opendsc_config} = code:ensure_loaded(opendsc_config),
    case erlang:function_exported(opendsc_config, schema, 0) of
        true -> opendsc_config:schema();
        false -> ct:fail(configuration_schema_missing)
    end.

validate_schema(Schema, Modules) when is_list(Schema) ->
    RequiredKeys = [
        parameter,
        source,
        type,
        unit,
        default,
        valid_values,
        change_class,
        invalid_effect,
        readers
    ],
    lists:foreach(
        fun(Entry) ->
            ?assert(is_map(Entry)),
            ?assertEqual(lists:sort(RequiredKeys), lists:sort(maps:keys(Entry))),
            ?assert(lists:member(maps:get(source, Entry), [bootstrap, peer_file])),
            ExpectedClass =
                case {maps:get(source, Entry), maps:get(parameter, Entry)} of
                    {bootstrap, _} -> cold;
                    {peer_file, schema_version} -> format_metadata;
                    {peer_file, backends} -> cold;
                    {peer_file, <<"peers[].local_identity">>} -> <<"warm/cold">>;
                    {peer_file, routes} -> hot;
                    {peer_file, management_users} -> hot;
                    {peer_file, default_route} -> hot;
                    {peer_file, <<"backends[].alarm_", _/binary>>} -> hot;
                    {peer_file, <<"routes[].", _/binary>>} -> hot;
                    {peer_file, _} -> warm
                end,
            ?assertEqual(ExpectedClass, maps:get(change_class, Entry)),
            ExpectedEffect =
                case maps:get(source, Entry) of
                    bootstrap -> startup_failure;
                    peer_file -> document_rejection
                end,
            ?assertEqual(ExpectedEffect, maps:get(invalid_effect, Entry)),
            ?assert(is_list(maps:get(readers, Entry))),
            ?assert(maps:get(readers, Entry) =/= []),
            ?assertEqual(
                length(maps:get(readers, Entry)),
                length(lists:usort(maps:get(readers, Entry)))
            ),
            ?assert(
                lists:all(
                    fun(Reader) -> lists:member(Reader, Modules) end, maps:get(readers, Entry)
                )
            )
        end,
        Schema
    ),
    Parameters = [maps:get(parameter, Entry) || Entry <- Schema],
    ?assertEqual(length(Parameters), length(lists:usort(Parameters))),
    [Routes] = [Entry || #{parameter := routes} = Entry <- Schema],
    ?assertEqual([], maps:get(default, Routes)),
    ?assertEqual(hot, maps:get(change_class, Routes)),
    ?assertEqual(document_rejection, maps:get(invalid_effect, Routes)),
    [SchemaVersion] = [Entry || #{parameter := schema_version} = Entry <- Schema],
    ?assertEqual(format_metadata, maps:get(change_class, SchemaVersion)),
    lists:foreach(
        fun(Parameter) ->
            [Entry] = [Row || #{parameter := Key} = Row <- Schema, Key =:= Parameter],
            ?assertEqual(required, maps:get(default, Entry)),
            ?assertEqual(hot, maps:get(change_class, Entry)),
            ?assertEqual(document_rejection, maps:get(invalid_effect, Entry))
        end,
        [<<"routes[].realm">>]
    ),
    [LegacyPeerId] = [Entry || #{parameter := <<"routes[].peer_id">>} = Entry <- Schema],
    ?assertEqual(optional, maps:get(default, LegacyPeerId)),
    ?assertEqual(
        lists:sort([
            alarm_clear_debounce_ms,
            alarm_disk_clear_threshold,
            alarm_duplicate_quiet_ms,
            alarm_history_disk_limit,
            alarm_history_limit,
            alarm_history_path,
            alarm_memory_clear_threshold,
            alarm_raise_debounce_ms,
            alarm_startup_grace_ms,
            application_modules,
            audit_timeout_ms,
            backup_bootstrap_file,
            backup_directory,
            backup_key_file,
            capture_directory,
            capture_retention_ms,
            capture_storage_quota_bytes,
            config_state_dir,
            config_history_limit,
            config_persist_retry_ms,
            doic_authority_endpoint,
            doic_authority_ca_file,
            doic_authority_server_identity,
            doic_authority_client_cert_file,
            doic_authority_client_key_file,
            doic_authority_connect_timeout_ms,
            doic_authority_request_timeout_ms,
            drain_timeout_ms,
            incoming_maxlen,
            legacy_inbound_listener_map,
            local_capacity_reference,
            local_clear_watermark_percent,
            local_high_watermark_percent,
            local_reduction_percent,
            local_report_validity_seconds,
            otlp_authorization_secret_ref,
            otlp_endpoint,
            diameter_file,
            pseudonym_active_key_id,
            pseudonym_key_file,
            pseudonym_key_files,
            tcp_listeners
        ]),
        lists:sort([Parameter || #{source := bootstrap, parameter := Parameter} <- Schema])
    ),
    ?assertEqual(
        lists:sort([
            schema_version,
            backends,
            management_users,
            <<"global.origin_host">>,
            <<"global.origin_realm">>,
            <<"global.vendor_id">>,
            <<"global.tc_ms">>,
            <<"global.tw_ms">>,
            <<"global.capx_timeout_ms">>,
            <<"global.dpa_timeout_ms">>,
            <<"peers[].local_port">>,
            <<"peers[].local_identity">>,
            <<"backends[].alarm_raise_count">>,
            <<"backends[].alarm_clear_count">>,
            <<"backends[].alarm_window_ms">>,
            <<"peers[].address">>,
            <<"peers[].addresses">>,
            <<"peers[].bind_device">>,
            <<"peers[].direction">>,
            <<"peers[].enabled">>,
            <<"peers[].id">>,
            <<"peers[].local_address">>,
            <<"peers[].local_addresses">>,
            <<"peers[].sctp_parameters">>,
            <<"peers[].transport">>,
            sctp_parameter_sets,
            <<"peers[].diameter_host">>,
            <<"peers[].diameter_realm">>,
            <<"peers[].cx_transit">>,
            <<"peers[].transit_agent">>,
            <<"peers[].advertised_applications">>,
            <<"peers[].s6a_node_type">>,
            <<"peers[].port">>,
            routes,
            <<"routes[].id">>,
            <<"routes[].realm">>,
            <<"routes[].peer_id">>,
            <<"routes[].application_id">>,
            <<"routes[].action">>,
            <<"routes[].peers">>,
            <<"routes[].peers[].priority">>,
            <<"routes[].peers[].weight">>,
            <<"routes[].timeout_ms">>,
            <<"routes[].failover">>,
            <<"routes[].match">>,
            default_route
        ]),
        lists:sort([Parameter || #{source := peer_file, parameter := Parameter} <- Schema])
    );
validate_schema(Other, _Modules) ->
    ct:fail({invalid_configuration_schema, Other}).

compare_configuration_doc(Module, SchemaRows) ->
    ModuleDoc = module_documentation(Module),
    ExpectedRows = [schema_row(Entry) || Entry <- SchemaRows],
    case configuration_doc_result(ModuleDoc, ExpectedRows) of
        ok ->
            ok;
        {error, Reason} ->
            ct:fail({configuration_documentation_mismatch, Module, Reason})
    end.

configuration_doc_result(ModuleDoc, SchemaRows) ->
    case configuration_section(ModuleDoc) of
        {no_configuration, Section} when SchemaRows =:= [] ->
            case
                binary:match(Section, <<"This module reads no configuration.">>) =/=
                    nomatch orelse
                    (binary:match(
                        Section,
                        <<"does not read application environment or files directly">>
                    ) =/= nomatch)
            of
                true -> ok;
                false -> {error, missing_no_configuration_statement}
            end;
        {no_configuration, _Section} ->
            {error, missing_configuration_table};
        {table, Headers, Rows} when SchemaRows =:= [] ->
            {error, {unexpected_configuration_rows, Headers, Rows}};
        {table, Headers, Rows} ->
            ExpectedHeaders = [
                <<"Parameter">>,
                <<"Source">>,
                <<"Type">>,
                <<"Default">>,
                <<"Valid values">>,
                <<"Change class">>,
                <<"Effect">>
            ],
            ExpectedRows = lists:sort(SchemaRows),
            case Headers =:= ExpectedHeaders andalso ExpectedRows =:= lists:sort(Rows) of
                true ->
                    ok;
                false ->
                    {error, {configuration_rows_mismatch, ExpectedHeaders, ExpectedRows}}
            end
    end.

render_configuration_doc(Rows) ->
    Headers = [
        <<"Parameter">>,
        <<"Source">>,
        <<"Type">>,
        <<"Default">>,
        <<"Valid values">>,
        <<"Change class">>,
        <<"Effect">>
    ],
    Separator = [<<"---">> || _ <- Headers],
    Lines = [
        render_table_row(Headers),
        render_table_row(Separator)
        | [render_table_row(Row) || Row <- Rows]
    ],
    iolist_to_binary([<<"## Configuration\n">>, lists:join(<<"\n">>, Lines), <<"\n">>]).

render_table_row(Cells) ->
    iolist_to_binary([<<"| ">>, lists:join(<<" | ">>, Cells), <<" |">>]).

mutate_schema_cell(Row, Index, Replacement) ->
    lists:sublist(Row, Index - 1) ++ [Replacement] ++ lists:nthtail(Index, Row).

load_documentation_fixture(Destination, FixtureName) ->
    FixturePath = filename:absname(
        filename:join([
            source_root(),
            "test",
            "fixtures",
            "documentation-contracts",
            FixtureName
        ])
    ),
    {ok, Contents} = file:read_file(FixturePath),
    ok = file:write_file(Destination, Contents),
    {ok, docs_missing_api_fixture, Beam} = compile:file(
        Destination,
        [binary, debug_info, return_errors]
    ),
    {module, docs_missing_api_fixture} = code:load_binary(
        docs_missing_api_fixture,
        Destination,
        Beam
    ),
    docs_missing_api_fixture.

unload_fixture(Module) ->
    code:delete(Module),
    code:purge(Module).

base_dir() ->
    case os:getenv("REBAR_BASE_DIR") of
        false -> "_build";
        Base -> Base
    end.

module_documentation(Module) ->
    case code:get_doc(Module) of
        {ok, {docs_v1, _, _, _, Documentation, _, _}} when is_map(Documentation) ->
            case maps:find(<<"en">>, Documentation) of
                {ok, Text} -> Text;
                error -> ct:fail({missing_english_moduledoc, Module})
            end;
        Other ->
            ct:fail({missing_moduledoc, Module, Other})
    end.

configuration_section(Documentation) ->
    case binary:split(Documentation, <<"## Configuration">>) of
        [_, Rest] ->
            Section = hd(binary:split(Rest, <<"\n## ">>)),
            case markdown_table(Section) of
                {ok, Headers, Rows} -> {table, Headers, Rows};
                error -> {no_configuration, Section}
            end;
        [_] ->
            {no_configuration, <<>>}
    end.

markdown_table(Section) ->
    TableLines = [
        trim(Line)
     || Line <- binary:split(Section, <<"\n">>, [global]),
        is_table_line(trim(Line))
    ],
    case TableLines of
        [HeaderLine, Separator | DataLines] ->
            ?assert(separator_line(Separator)),
            Headers = table_cells(HeaderLine),
            Rows = [table_cells(Line) || Line <- DataLines],
            {ok, Headers, Rows};
        _ ->
            error
    end.

is_table_line(<<"|", _/binary>>) -> true;
is_table_line(_) -> false.

separator_line(Line) ->
    lists:all(
        fun(Character) ->
            Character =:= $| orelse Character =:= $- orelse
                Character =:= $: orelse Character =:= $\s orelse Character =:= $\t
        end,
        binary_to_list(Line)
    ).

table_cells(Line) ->
    Cells = [trim(Cell) || Cell <- binary:split(Line, <<"|">>, [global])],
    case Cells of
        [<<>> | Rest] -> lists:sublist(Rest, length(Rest) - 1);
        _ -> Cells
    end.

schema_row(Entry) ->
    [
        schema_parameter(maps:get(parameter, Entry)),
        schema_parameter(maps:get(source, Entry)),
        schema_type(Entry),
        schema_text(maps:get(default, Entry)),
        schema_text(maps:get(valid_values, Entry)),
        schema_text(maps:get(change_class, Entry)),
        schema_text(maps:get(invalid_effect, Entry))
    ].

schema_parameter(Value) when is_atom(Value) ->
    atom_to_binary(Value);
schema_parameter(Value) ->
    schema_text(Value).

schema_type(Entry) ->
    Type = schema_text(maps:get(type, Entry)),
    case maps:get(unit, Entry) of
        none -> Type;
        <<>> -> Type;
        Unit -> <<Type/binary, " (", (schema_text(Unit))/binary, ")">>
    end.

schema_text(Value) when is_binary(Value) ->
    Value;
schema_text(Value) when is_atom(Value) ->
    binary:replace(atom_to_binary(Value), <<"_">>, <<" ">>, [global]);
schema_text(Value) when is_integer(Value) ->
    integer_to_binary(Value);
schema_text(Value) when is_float(Value) ->
    float_to_binary(Value, [short]);
schema_text([]) ->
    <<"[]">>;
schema_text(Value) when is_list(Value) ->
    unicode:characters_to_binary(Value);
schema_text(Value) when is_map(Value) ->
    iolist_to_binary(io_lib:format("~tw", [Value])).

trim(Value) ->
    string:trim(Value).

source_root() ->
    find_source_root(filename:absname("."), 8).

find_source_root(_Directory, 0) ->
    ct:fail(source_tree_not_found);
find_source_root(Directory, Attempts) ->
    case opendsc_config_test_support:has_source_root(Directory) of
        true ->
            Directory;
        false ->
            Parent = filename:dirname(Directory),
            case Parent =:= Directory of
                true -> ct:fail(source_tree_not_found);
                false -> find_source_root(Parent, Attempts - 1)
            end
    end.

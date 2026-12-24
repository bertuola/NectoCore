-module(opendsc_catalogue_registration_SUITE).
-include_lib("stdlib/include/assert.hrl").
-export([all/0, suite/0]).
-export([
    baseline_inventory/1,
    project_root_markers/1,
    staging_handoff/1,
    owner_loaders/1,
    event_table_handoff/1,
    snapshot_publication_compatibility/1,
    concurrent_snapshot_replacement/1,
    owner_specific_fields/1,
    incomplete_direct_contributions/1,
    malformed_alarm_handoffs/1,
    alarm_store_upgrade/1,
    registered_event_access/1,
    registered_alarm_access/1,
    standalone_registration/1,
    standalone_sampler/1,
    standalone_backup_cli/1,
    direct_lifecycle/1,
    event_ownership/1,
    alarm_ownership/1,
    separate_ownership/1,
    generated_event_order/1,
    generated_alarm_order/1,
    missing_event_list/1,
    missing_alarm_list/1,
    empty_event_list/1,
    empty_alarm_list/1,
    missing_event_module/1,
    missing_alarm_module/1,
    missing_event_callback/1,
    missing_alarm_callback/1,
    invalid_event_result/1,
    missing_field_sensitivity/1,
    invalid_alarm_result/1,
    public_start_failure/1,
    conflicting_shared_metadata/1,
    conflicting_shared_meaning/1,
    conflicting_shared_sensitivity/1,
    conflicting_common_order/1,
    conflicting_common_meaning/1,
    duplicate_event/1,
    duplicate_event_reverse/1,
    conflicting_duplicate_event/1,
    duplicate_alarm/1,
    duplicate_alarm_reverse/1,
    conflicting_duplicate_alarm/1,
    non_linux_alarm_validation/1
]).

suite() -> [{timetrap, {seconds, 180}}].

all() ->
    [
        baseline_inventory,
        project_root_markers,
        staging_handoff,
        owner_loaders,
        event_table_handoff,
        snapshot_publication_compatibility,
        concurrent_snapshot_replacement,
        owner_specific_fields,
        incomplete_direct_contributions,
        malformed_alarm_handoffs,
        alarm_store_upgrade,
        registered_event_access,
        registered_alarm_access,
        standalone_registration,
        standalone_sampler,
        standalone_backup_cli,
        direct_lifecycle,
        event_ownership,
        alarm_ownership,
        separate_ownership,
        generated_event_order,
        generated_alarm_order,
        missing_event_list,
        missing_alarm_list,
        empty_event_list,
        empty_alarm_list,
        missing_event_module,
        missing_alarm_module,
        missing_event_callback,
        missing_alarm_callback,
        invalid_event_result,
        missing_field_sensitivity,
        invalid_alarm_result,
        public_start_failure,
        conflicting_shared_metadata,
        conflicting_shared_meaning,
        conflicting_shared_sensitivity,
        conflicting_common_order,
        conflicting_common_meaning,
        duplicate_event,
        duplicate_event_reverse,
        conflicting_duplicate_event,
        duplicate_alarm,
        duplicate_alarm_reverse,
        conflicting_duplicate_alarm,
        non_linux_alarm_validation
    ].

baseline_inventory(_) ->
    Baseline = baseline(),
    ?assertEqual(maps:get(events, Baseline), necto_log_events_compat:events()),
    ?assertEqual(maps:get(alarms, Baseline), necto_alarm_defs_compat:catalogue()),
    ?assertEqual(maps:get(fields, Baseline), necto_log_events_compat:field_definitions()),
    ?assertEqual(maps:get(common_fields, Baseline), necto_log_events_compat:common_field_definitions()),
    ?assertEqual(maps:get(allowed_fields, Baseline), necto_log_events_compat:allowed_fields()),
    lists:foreach(
        fun(#{name := Name} = Event) ->
            ?assertEqual({ok, Event}, necto_log_events_compat:lookup(Name))
        end,
        maps:get(events, Baseline)
    ),
    lists:foreach(
        fun({Field, Path, _, Sensitivity}) ->
            ?assertEqual(Path, necto_log_events_compat:field_path(Field)),
            ?assertEqual(Sensitivity, necto_log_events_compat:sensitivity(Field))
        end,
        maps:get(fields, Baseline)
    ),
    lists:foreach(
        fun(#{type := Type} = Alarm) ->
            ?assertEqual(
                {ok, maps:with([severity, event_type, probable_cause, specific_problem], Alarm)},
                necto_alarm_defs_compat:lookup(Type)
            )
        end,
        maps:get(alarms, Baseline)
    ),
    ?assertEqual(error, necto_log_events_compat:lookup(<<"unknown.event">>)),
    ?assertEqual(error, necto_alarm_defs_compat:lookup(unknown_alarm)),
    lists:foreach(
        fun({Name, Level}) -> ?assertEqual(Level, necto_log_events_compat:level(Name, #{})) end,
        maps:get(default_levels, Baseline)
    ),
    lists:foreach(
        fun({Name, Input, Level}) -> ?assertEqual(Level, necto_log_events_compat:level(Name, Input)) end,
        maps:get(conditional_levels, Baseline)
    ).

staging_handoff(_) ->
    Platform = #{
        events => [necto_log_events_compat:definitions()],
        alarms => [necto_alarm_defs_compat:definitions()]
    },
    Diameter = #{
        events => [opendsc_diameter_events:definitions()],
        alarms => [opendsc_diameter_alarms:definitions()]
    },
    Empty = necto_catalogue_staging:new(),
    {ok, One} = necto_catalogue_staging:submit(Empty, platform, Platform),
    ?assertMatch({error, {missing_owner, diameter}}, necto_catalogue_staging:seal(One)),
    {ok, Two} = necto_catalogue_staging:submit(One, diameter, Diameter),
    {ok, Sealed} = necto_catalogue_staging:seal(Two),
    ?assertMatch(#{version := 1, sealed := true}, Sealed),
    ?assertMatch(
        {error, sealed},
        necto_catalogue_staging:submit(Sealed, platform, Platform)
    ),
    [Duplicate | _] = necto_alarm_defs_compat:definitions(),
    Conflicting = Diameter#{alarms := [[Duplicate]]},
    {ok, DuplicateStage} = necto_catalogue_staging:submit(One, diameter, Conflicting),
    ?assertEqual(
        {error, {duplicate_alarm, maps:get(type, Duplicate), platform, diameter}},
        necto_catalogue_staging:seal(DuplicateStage)
    ),
    {ok, ReversedFirst} = necto_catalogue_staging:submit(Empty, diameter, Diameter),
    [DiameterDuplicate | _] = opendsc_diameter_alarms:definitions(),
    {ok, Reversed} = necto_catalogue_staging:submit(
        ReversedFirst, platform, Platform#{alarms := [[DiameterDuplicate]]}
    ),
    ?assertEqual(
        {error, {duplicate_alarm, maps:get(type, DiameterDuplicate), platform, diameter}},
        necto_catalogue_staging:seal(Reversed)
    ),
    #{events := [DiameterEvent | _]} = opendsc_diameter_events:definitions(),
    ?assertEqual(
        {error, {duplicate_event, maps:get(name, DiameterEvent), diameter, diameter}},
        necto_catalogue_staging:submit(DuplicateStage, diameter, Diameter)
    ),
    DifferentEvents = Diameter#{
        events := maps:get(events, Platform), alarms := maps:get(alarms, Conflicting)
    },
    ?assertEqual(
        {error, {duplicate_alarm, maps:get(type, Duplicate), diameter, diameter}},
        necto_catalogue_staging:submit(DuplicateStage, diameter, DifferentEvents)
    ),
    ?assertEqual(
        {error, {duplicate_owner, diameter}},
        necto_catalogue_staging:submit(
            DuplicateStage, diameter, Diameter#{events := maps:get(events, Platform)}
        )
    ),
    ?assertMatch(
        {ok, #{sealed := true}},
        necto_catalogue_staging:replace(Sealed, diameter, Diameter)
    ),
    ?assertEqual(
        {error, {duplicate_alarm, maps:get(type, Duplicate), platform, diameter}},
        necto_catalogue_staging:replace(Sealed, diameter, Conflicting)
    ),
    {ok, Repeated} = necto_catalogue_staging:submit(
        Empty, platform, Platform#{alarms := [[Duplicate], [Duplicate]]}
    ),
    {ok, RepeatedWithDiameter} = necto_catalogue_staging:submit(Repeated, diameter, Diameter),
    ?assertEqual(
        {error, {duplicate_alarm, maps:get(type, Duplicate), platform, platform}},
        necto_catalogue_staging:seal(RepeatedWithDiameter)
    ),
    ?assertMatch(
        {error, invalid_contribution},
        necto_catalogue_staging:submit(
            Empty, platform, Platform#{events := [#{nested => [fun() -> ok end]}]}
        )
    ).

owner_loaders(_) ->
    with_applications(fun() ->
        ?assertMatch({ok, #{events := [_], alarms := [_]}}, opendsc_app:catalogue_contribution()),
        ?assertMatch(
            {ok, #{events := [_], alarms := [_]}}, opendsc_diameter_sup:catalogue_contribution()
        ),
        ok = application:unset_env(opendsc, event_providers),
        ?assertMatch(
            {error, {invalid_provider_list, platform, event_providers}},
            opendsc_app:catalogue_contribution()
        ),
        ok = application:set_env(opendsc, event_providers, [opendsc_catalogue_missing_callback]),
        ?assertMatch(
            {error,
                {invalid_provider, platform, event_providers, opendsc_catalogue_missing_callback}},
            opendsc_app:catalogue_contribution()
        ),
        ok = application:set_env(opendsc, event_providers, [opendsc_catalogue_invalid_events]),
        ok = application:set_env(opendsc_catalogue_test, event_contribution, #{
            secret => <<"synthetic-private-definition">>
        }),
        {error, Error} = opendsc_app:catalogue_contribution(),
        ?assertEqual(
            nomatch,
            binary:match(
                iolist_to_binary(io_lib:format("~tp", [Error])),
                <<"synthetic-private-definition">>
            )
        ),
        ok = application:set_env(opendsc_diameter, alarm_providers, []),
        ?assertMatch(
            {error, {invalid_provider_list, diameter, alarm_providers}},
            opendsc_diameter_sup:catalogue_contribution()
        )
    end).

incomplete_direct_contributions(_) ->
    with_applications(fun() ->
        {ok, Platform} = opendsc_app:catalogue_contribution(),
        {ok, Diameter} = opendsc_diameter_sup:catalogue_contribution(),
        Strip = fun(#{events := [Provider]} = Contribution) ->
            Fields = maps:get(fields, Provider),
            Contribution#{
                events := [
                    Provider#{fields := lists:keydelete(authentication_material, 1, Fields)}
                ]
            }
        end,
        {ok, First} = necto_catalogue_staging:submit(
            necto_catalogue_staging:new(), platform, Platform
        ),
        {ok, Second} = necto_catalogue_staging:submit(First, diameter, Diameter),
        {ok, Stage} = necto_catalogue_staging:seal(Second),
        {ok, Table} = necto_core_log:build_table(Stage),
        try
            ok = necto_core_log:publish_table(Stage, Table),
            {ok, Before} = necto_core_log:registered_snapshot(),
            lists:foreach(
                fun({Owner, Contribution}) ->
                    ?assertMatch(
                        {error, {invalid_event_contribution, Owner}},
                        necto_core_log:replace_owner(Owner, Strip(Contribution))
                    ),
                    ?assertEqual({ok, Before}, necto_core_log:registered_snapshot()),
                    ?assertEqual(never_log, necto_core_log:sensitivity(authentication_material))
                end,
                [{platform, Platform}, {diameter, Diameter}]
            ),
            {ok, BadFirst} = necto_catalogue_staging:submit(
                necto_catalogue_staging:new(), platform, Strip(Platform)
            ),
            {ok, BadSecond} = necto_catalogue_staging:submit(
                BadFirst, diameter, Strip(Diameter)
            ),
            {ok, BadStage} = necto_catalogue_staging:seal(BadSecond),
            ?assertMatch(
                {error, {invalid_event_contribution, platform}}, necto_core_log:build_table(BadStage)
            ),
            ?assertEqual({ok, Before}, necto_core_log:registered_snapshot())
        after
            ok = necto_core_log:clear_table()
        end
    end).

malformed_alarm_handoffs(_) ->
    with_applications(fun() ->
        {ok, Platform} = opendsc_app:catalogue_contribution(),
        {ok, Diameter} = opendsc_diameter_sup:catalogue_contribution(),
        {ok, First} = necto_catalogue_staging:submit(
            necto_catalogue_staging:new(), platform, Platform
        ),
        {ok, Second} = necto_catalogue_staging:submit(First, diameter, Diameter),
        {ok, Stage} = necto_catalogue_staging:seal(Second),
        {ok, Table} = necto_core_log:build_table(Stage),
        try
            ok = necto_core_log:publish_table(Stage, Table),
            {ok, Before} = necto_core_log:registered_snapshot(),
            lists:foreach(
                fun({Owner, Contribution}) ->
                    [Alarms] = maps:get(alarms, Contribution),
                    [Alarm | Rest] = Alarms,
                    Invalid = [
                        maps:remove(object_rule, Alarm),
                        maps:remove(detail_rule, Alarm),
                        Alarm#{severity := invalid}
                    ],
                    lists:foreach(
                        fun(BadAlarm) ->
                            Bad = Contribution#{alarms := [[BadAlarm | Rest]]},
                            ?assertEqual(
                                {error, invalid_contribution},
                                necto_catalogue_staging:submit(
                                    necto_catalogue_staging:new(), Owner, Bad
                                )
                            ),
                            ?assertEqual(
                                {error, invalid_contribution},
                                necto_core_log:replace_owner(Owner, Bad)
                            ),
                            ?assertEqual({ok, Before}, necto_core_log:registered_snapshot()),
                            ?assert(necto_alarm_catalogue:valid(
                                peer_down, {peer, <<"peer">>}, major
                            )),
                            ?assert(necto_alarm_catalogue:valid_details(#{}))
                        end,
                        Invalid
                    )
                end,
                [{platform, Platform}, {diameter, Diameter}]
            )
        after
            ok = necto_core_log:clear_table()
        end
    end).

owner_specific_fields(_) ->
    with_applications(fun() ->
        {ok, Platform} = opendsc_app:catalogue_contribution(),
        {ok, Diameter} = opendsc_diameter_sup:catalogue_contribution(),
        [Provider] = maps:get(events, Diameter),
        ExtraFields = [
            {owner_extra, <<"details.owner_extra">>, <<"Owner field">>, operational},
            {owner_secret, <<"details.owner_secret">>, <<"Secret">>, never_log}
        ],
        Extended = Provider#{
            fields := maps:get(fields, Provider) ++ ExtraFields,
            allowed_fields := maps:get(allowed_fields, Provider) ++ [owner_extra, owner_secret]
        },
        {ok, First} = necto_catalogue_staging:submit(
            necto_catalogue_staging:new(), platform, Platform
        ),
        {ok, Second} = necto_catalogue_staging:submit(
            First, diameter, Diameter#{events := [Extended]}
        ),
        {ok, Staging} = necto_catalogue_staging:seal(Second),
        {ok, Table} = necto_core_log:build_table(Staging),
        try
            ok = necto_core_log:publish_table(Staging, Table),
            ?assert(lists:member(owner_extra, necto_core_log:allowed_fields())),
            #{details := Details} = necto_core_log:event(<<"test.owner">>, #{
                owner_extra => <<"visible">>, owner_secret => <<"private">>
            }),
            ?assertEqual(<<"visible">>, maps:get(owner_extra, Details)),
            ?assertNot(maps:is_key(owner_secret, Details))
        after
            ok = necto_core_log:clear_table()
        end
    end).

snapshot_publication_compatibility(_) ->
    with_applications(fun() ->
        {ok, Platform} = opendsc_app:catalogue_contribution(),
        {ok, Diameter} = opendsc_diameter_sup:catalogue_contribution(),
        {ok, First} = necto_catalogue_staging:submit(
            necto_catalogue_staging:new(), platform, Platform
        ),
        {ok, Second} = necto_catalogue_staging:submit(First, diameter, Diameter),
        {ok, Stage} = necto_catalogue_staging:seal(Second),
        {ok, Table} = necto_core_log:build_table(Stage),
        Supplied = Table#{compatibility_marker => supplied},
        try
            ok = necto_core_log:publish_table(Stage, Supplied),
            {ok, Snapshot} = necto_core_log:registered_snapshot(),
            ?assertEqual(Supplied, maps:get(events, Snapshot)),
            ?assertEqual(necto_alarm_catalogue:from_staging(Stage), maps:get(alarms, Snapshot)),
            ?assertError(function_clause, necto_core_log:publish_table(#{}, Supplied)),
            ?assertError(function_clause, necto_core_log:publish_table(Stage, #{})),
            ?assertEqual({ok, Snapshot}, necto_core_log:registered_snapshot()),
            ?assertEqual(
                {error, invalid_contribution}, necto_core_log:replace_owner(platform, #{})
            ),
            ?assertEqual({ok, Snapshot}, necto_core_log:registered_snapshot())
        after
            ok = necto_core_log:clear_table()
        end
    end).

concurrent_snapshot_replacement(_) ->
    with_applications(fun() ->
        {ok, Platform} = opendsc_app:catalogue_contribution(),
        {ok, Diameter} = opendsc_diameter_sup:catalogue_contribution(),
        [Provider] = maps:get(events, Platform),
        [Alarms] = maps:get(alarms, Platform),
        [_Removed | Remaining] = Alarms,
        UpdatedProvider = Provider#{
            fields := maps:get(fields, Provider) ++ [
                {snapshot_field, <<"details.snapshot_field">>, <<"Snapshot field">>, operational}
            ],
            allowed_fields := maps:get(allowed_fields, Provider) ++ [snapshot_field]
        },
        Updated = Platform#{events := [UpdatedProvider], alarms := [Remaining]},
        {ok, First} = necto_catalogue_staging:submit(
            necto_catalogue_staging:new(), platform, Platform
        ),
        {ok, Second} = necto_catalogue_staging:submit(First, diameter, Diameter),
        {ok, Stage} = necto_catalogue_staging:seal(Second),
        {ok, Table} = necto_core_log:build_table(Stage),
        try
            ok = necto_core_log:publish_table(Stage, Table),
            {ok, Original} = necto_core_log:registered_snapshot(),
            ok = necto_core_log:replace_owner(platform, Updated),
            {ok, Changed} = necto_core_log:registered_snapshot(),
            ?assertNotEqual(maps:get(events, Original), maps:get(events, Changed)),
            ?assertNotEqual(maps:get(alarms, Original), maps:get(alarms, Changed)),
            Parent = self(),
            {Reader, Monitor} = spawn_monitor(fun() ->
                Parent ! {reader_ready, self()},
                read_snapshots(Parent, [Original, Changed])
            end),
            try
                receive {reader_ready, Reader} -> ok after 5000 -> error(reader_start_timeout) end,
                lists:foreach(
                    fun(Contribution) ->
                        ok = necto_core_log:replace_owner(platform, Contribution),
                        Reader ! {sample, self()},
                        receive {sampled, Reader} -> ok after 5000 -> error(reader_timeout) end
                    end,
                    lists:flatten(lists:duplicate(10, [Platform, Updated]))
                )
            after
                Reader ! stop
            end,
            receive
                {'DOWN', Monitor, process, Reader, normal} -> ok;
                {'DOWN', Monitor, process, Reader, Reason} -> error({snapshot_reader_failed, Reason})
            after 5000 ->
                error(reader_stop_timeout)
            end
        after
            ok = necto_core_log:clear_table()
        end
    end).

read_snapshots(Parent, Allowed) ->
    {ok, Snapshot} = necto_core_log:registered_snapshot(),
    case lists:member(Snapshot, Allowed) of
        true -> ok;
        false -> error(incomplete_snapshot)
    end,
    receive
        {sample, Parent} ->
            Parent ! {sampled, self()},
            read_snapshots(Parent, Allowed);
        stop ->
            ok
    after 0 ->
        read_snapshots(Parent, Allowed)
    end.

event_table_handoff(_) ->
    with_applications(fun() ->
        {ok, Platform} = opendsc_app:catalogue_contribution(),
        {ok, Diameter} = opendsc_diameter_sup:catalogue_contribution(),
        Stage0 = necto_catalogue_staging:new(),
        {ok, Stage1} = necto_catalogue_staging:submit(Stage0, platform, Platform),
        {ok, Stage2} = necto_catalogue_staging:submit(Stage1, diameter, Diameter),
        {ok, Stage} = necto_catalogue_staging:seal(Stage2),
        {ok, Table} = necto_core_log:build_table(Stage),
        ?assertMatch(#{version := 1, sealed := true}, Table),
        ?assertEqual(
            length(maps:get(events, baseline())),
            map_size(maps:get(events, Table))
        ),
        ok = application:set_env(
            opendsc_diameter,
            event_providers,
            [opendsc_catalogue_duplicate_events]
        ),
        {ok, Duplicate} = opendsc_diameter_sup:catalogue_contribution(),
        {ok, DuplicateStage} = necto_catalogue_staging:submit(Stage1, diameter, Duplicate),
        {ok, SealedDuplicate} = necto_catalogue_staging:seal(DuplicateStage),
        #{events := [First | _]} = necto_log_events_compat:definitions(),
        ?assertEqual(
            {error, {duplicate_event, maps:get(name, First), platform, diameter}},
            necto_core_log:build_table(SealedDuplicate)
        ),
        ok = application:set_env(
            opendsc_diameter,
            event_providers,
            [opendsc_catalogue_conflicting_events]
        ),
        lists:foreach(
            fun(Conflict) ->
                ok = application:set_env(opendsc_catalogue_test, metadata_conflict, Conflict),
                {ok, Conflicting} = opendsc_diameter_sup:catalogue_contribution(),
                {ok, ConflictingStage} = necto_catalogue_staging:submit(
                    Stage1, diameter, Conflicting
                ),
                {ok, SealedConflict} = necto_catalogue_staging:seal(ConflictingStage),
                ?assertMatch(
                    {error, {conflicting_metadata, _, _, _}},
                    necto_core_log:build_table(SealedConflict)
                )
            end,
            [path, meaning, sensitivity, common_order, common_meaning]
        )
    end).

alarm_store_upgrade(_) ->
    with_applications(fun() ->
        ok = necto_core_log:clear_table(),
        Old = #{active => #{sample => retained}, history => queue:new()},
        ?assertMatch({error, not_registered}, necto_alarm_store:code_change(old, Old, [])),
        {ok, Platform} = opendsc_app:catalogue_contribution(),
        {ok, Diameter} = opendsc_diameter_sup:catalogue_contribution(),
        {ok, S1} = necto_catalogue_staging:submit(
            necto_catalogue_staging:new(), platform, Platform
        ),
        {ok, S2} = necto_catalogue_staging:submit(S1, diameter, Diameter),
        {ok, Stage} = necto_catalogue_staging:seal(S2),
        {ok, Events} = necto_core_log:build_table(Stage),
        ok = necto_core_log:publish_table(Stage, Events),
        try
            {ok, Upgraded} = necto_alarm_store:code_change(old, Old, []),
            ?assertEqual(maps:get(active, Old), maps:get(active, Upgraded)),
            ?assertEqual(maps:get(history, Old), maps:get(history, Upgraded)),
            ?assertMatch(#{state_version := 1, catalogue := #{version := 1}}, Upgraded),
            ?assertEqual(14, map_size(maps:get(definitions, maps:get(catalogue, Upgraded)))),
            ?assertEqual({ok, Upgraded}, necto_alarm_store:code_change(1, Upgraded, []))
        after
            ok = necto_core_log:clear_table()
        end
    end).

registered_event_access(_) ->
    with_applications(fun() ->
        ok = necto_core_log:clear_table(),
        ?assertError(catalogue_not_registered, necto_core_log:event(<<"node.starting">>, #{})),
        BootstrapReport = iolist_to_binary(
            necto_json_formatter:format(
                #{
                    level => error,
                    msg =>
                        {report, #{
                            event => <<"unsafe">>, payload => <<"synthetic-private-definition">>
                        }},
                    meta => #{}
                },
                #{}
            )
        ),
        ?assertNotEqual(nomatch, binary:match(BootstrapReport, <<"catalogue_unavailable">>)),
        ?assertMatch(
            #{<<"reason">> := #{<<"category">> := <<"catalogue_unavailable">>}},
            json:decode(string:trim(BootstrapReport))
        ),
        ?assertEqual(nomatch, binary:match(BootstrapReport, <<"synthetic-private-definition">>)),
        {ok, Platform} = opendsc_app:catalogue_contribution(),
        {ok, Diameter} = opendsc_diameter_sup:catalogue_contribution(),
        {ok, S1} = necto_catalogue_staging:submit(
            necto_catalogue_staging:new(), platform, Platform
        ),
        {ok, S2} = necto_catalogue_staging:submit(S1, diameter, Diameter),
        {ok, Stage} = necto_catalogue_staging:seal(S2),
        {ok, Events} = necto_core_log:build_table(Stage),
        ok = necto_core_log:publish_table(Stage, Events),
        try
            Baseline = baseline(),
            ?assertEqual(maps:get(allowed_fields, Baseline), necto_core_log:allowed_fields()),
            ?assertEqual(
                [Name || {Name, _} <- maps:get(common_fields, Baseline)],
                necto_core_log:common_fields()
            ),
            lists:foreach(
                fun({Field, _, _, Sensitivity}) ->
                    ?assertEqual(Sensitivity, necto_core_log:sensitivity(Field))
                end,
                maps:get(fields, Baseline)
            ),
            lists:foreach(
                fun({Name, Fields, Level}) ->
                    ?assertEqual(Level, necto_core_log:level(Name, Fields))
                end,
                maps:get(conditional_levels, Baseline)
            ),
            ?assertEqual(info, necto_core_log:level(<<"unknown.event">>, #{}))
        after
            ok = necto_core_log:clear_table()
        end
    end).

registered_alarm_access(_) ->
    with_applications(fun() ->
        ok = necto_core_log:clear_table(),
        ?assertError(catalogue_not_registered, necto_alarm_catalogue:lookup(peer_down)),
        ?assertEqual(
            {error, unavailable},
            necto_alarm:raise(peer_down, {peer, <<"peer">>}, major, #{})
        ),
        {ok, Platform} = opendsc_app:catalogue_contribution(),
        {ok, Diameter} = opendsc_diameter_sup:catalogue_contribution(),
        {ok, S1} = necto_catalogue_staging:submit(
            necto_catalogue_staging:new(), platform, Platform
        ),
        {ok, S2} = necto_catalogue_staging:submit(S1, diameter, Diameter),
        {ok, Stage} = necto_catalogue_staging:seal(S2),
        {ok, Events} = necto_core_log:build_table(Stage),
        ok = necto_core_log:publish_table(Stage, Events),
        try
            lists:foreach(
                fun(#{type := Type}) ->
                    ?assertEqual(
                        necto_alarm_defs_compat:lookup(Type), necto_alarm_catalogue:lookup(Type)
                    ),
                    lists:foreach(
                        fun(Object) ->
                            ?assertEqual(
                                necto_alarm_defs_compat:valid(Type, Object, major),
                                necto_alarm_catalogue:valid(Type, Object, major)
                            )
                        end,
                        [
                            {node, node()},
                            {node, 'other@invalid'},
                            {peer, <<"peer">>},
                            {disk, <<255>>},
                            {disk, <<"/">>},
                            {realm, <<>>},
                            invalid
                        ]
                    )
                end,
                maps:get(alarms, baseline())
            ),
            lists:foreach(
                fun(Details) ->
                    ?assertEqual(
                        necto_alarm_defs_compat:valid_details(Details),
                        necto_alarm_catalogue:valid_details(Details)
                    )
                end,
                [#{}, #{reason => watchdog_timeout}, #{reason => invalid}, invalid]
            ),
            [PlatformAlarms] = maps:get(alarms, Platform),
            Filtered = [Alarm || #{type := Type} = Alarm <- PlatformAlarms, Type =/= memory_high],
            ok = necto_core_log:replace_owner(platform, Platform#{alarms := [Filtered]}),
            ?assertMatch({ok, _}, necto_alarm_defs_compat:lookup(memory_high)),
            ?assertEqual(error, necto_alarm_catalogue:lookup(memory_high)),
            ?assertNot(necto_alarm_catalogue:valid(memory_high, {node, node()}, major)),
            ?assertNot(necto_alarm_query:valid_filters(#{type => memory_high}))
        after
            ok = necto_core_log:clear_table()
        end
    end).

standalone_registration(_) ->
    with_applications(fun() ->
        ok = necto_core_log:clear_table(),
        try
            ok = opendsc_assembly_app:register_catalogues(),
            ?assert(necto_core_log:registered()),
            ?assertMatch({ok, _}, necto_alarm_catalogue:lookup(peer_down)),
            ?assertMatch({ok, _}, necto_alarm_catalogue:lookup(memory_high)),
            ?assertEqual(undefined, whereis(opendsc_sup)),
            ?assertEqual({error, already_registered}, opendsc_assembly_app:register_catalogues()),
            ok = necto_core_log:clear_table(),
            Previous = application:get_env(opendsc_diameter, alarm_providers),
            try
                ok = application:set_env(opendsc_diameter, alarm_providers, []),
                ?assertMatch({error, _}, opendsc_assembly_app:register_catalogues()),
                ?assertNot(necto_core_log:registered())
            after
                ok = restore_env({opendsc_diameter, alarm_providers, Previous})
            end
        after
            ok = necto_core_log:clear_table()
        end
    end).

standalone_sampler(Config) ->
    with_applications(fun() ->
        opendsc_config_test_support:with_fixture(Config, fun(Fixture) ->
            Root = maps:get(directory, Fixture),
            Script = filename:join([Root, "bin", "opendsc-disk-sampler"]),
            Erl = filename:join([Root, "erts-test", "bin", "erl"]),
            Boot = filename:join([Root, "releases", "test", "start_clean.boot"]),
            Platform = filename:join([Root, "lib", "opendsc-test", "ebin"]),
            Diameter = filename:join([Root, "lib", "opendsc_diameter-test", "ebin"]),
            Core = filename:join([Root, "lib", "necto_core-test", "ebin"]),
            Stack = filename:join([Root, "lib", "necto_diameter-test", "ebin"]),
            Logging = filename:join([Root, "lib", "necto_log-test", "ebin"]),
            Crypto = filename:join([Root, "lib", "crypto-test", "ebin"]),
            lists:foreach(fun(Path) -> ok = filelib:ensure_dir(Path) end, [
                Script, Erl, Boot, Platform, Diameter, Core, Stack, Logging, Crypto
            ]),
            {ok, _} = file:copy(
                filename:join(
                    opendsc_config_test_support:repository_root(), "releases/dra/scripts/opendsc-disk-sampler"
                ),
                Script
            ),
            ok = file:make_symlink(filename:join([code:root_dir(), "bin", "erl"]), Erl),
            ok = file:make_symlink(
                filename:join([code:root_dir(), "bin", "start_clean.boot"]), Boot
            ),
            ok = file:make_symlink(filename:join(code:lib_dir(opendsc), "ebin"), Platform),
            ok = file:make_symlink(filename:join(code:lib_dir(opendsc_diameter), "ebin"), Diameter),
            ok = file:make_symlink(filename:join(code:lib_dir(necto_core), "ebin"), Core),
            ok = file:make_symlink(filename:join(code:lib_dir(necto_diameter), "ebin"), Stack),
            ok = file:make_symlink(filename:join(code:lib_dir(necto_log), "ebin"), Logging),
            ok = file:make_symlink(filename:join(code:lib_dir(crypto), "ebin"), Crypto),
            Port = open_port({spawn_executable, "/bin/sh"}, [
                binary,
                exit_status,
                stderr_to_stdout,
                {env, [{"ERL_ROOTDIR", code:root_dir()}, {"ERL_AFLAGS", false}]},
                {args, [Script, filename:join(Root, "history")]}
            ]),
            Bytes = receive_sampler(Port, <<>>),
            ?assertMatch(
                #{
                    <<"event">> := <<"alarm.disk_sampler.error">>,
                    <<"reason">> := #{<<"category">> := <<"sampler_startup_failed">>}
                },
                json:decode(string:trim(Bytes))
            ),
            ok = file:delete(Logging),
            MissingPort = open_port({spawn_executable, "/bin/sh"}, [
                binary,
                exit_status,
                stderr_to_stdout,
                {env, [{"ERL_ROOTDIR", code:root_dir()}, {"ERL_AFLAGS", false}]},
                {args, [Script, filename:join(Root, "history")]}
            ]),
            ?assertMatch(
                #{
                    <<"event">> := <<"alarm.disk_sampler.error">>,
                    <<"reason">> := #{<<"category">> := <<"application_unavailable">>}
                },
                json:decode(string:trim(receive_sampler(MissingPort, <<>>)))
            )
        end)
    end).

receive_sampler(Port, Acc) ->
    receive
        {Port, {data, Bytes}} -> receive_sampler(Port, <<Acc/binary, Bytes/binary>>);
        {Port, {exit_status, 1}} -> Acc;
        {Port, {exit_status, Status}} -> error({unexpected_sampler_exit, Status, Acc})
    after 10000 ->
        port_close(Port),
        error(sampler_timeout)
    end.

standalone_backup_cli(Config) ->
    with_applications(fun() ->
        opendsc_config_test_support:with_fixture(Config, fun(Fixture) ->
            Root = maps:get(directory, Fixture),
            Release = filename:join(Root, "release"),
            Platform = filename:join([Release, "lib", "opendsc-test", "ebin"]),
            Diameter = filename:join([Release, "lib", "opendsc_diameter-test", "ebin"]),
            Core = filename:join([Release, "lib", "necto_core-test", "ebin"]),
            Stack = filename:join([Release, "lib", "necto_diameter-test", "ebin"]),
            Logging = filename:join([Release, "lib", "necto_log-test", "ebin"]),
            Support = filename:join([Release, "lib", "test-support", "ebin"]),
            lists:foreach(fun(Path) -> ok = filelib:ensure_dir(Path) end, [
                Platform, Diameter, Core, Stack, Logging, Support
            ]),
            ok = file:make_symlink(filename:join(code:lib_dir(opendsc), "ebin"), Platform),
            ok = file:make_symlink(filename:join(code:lib_dir(opendsc_diameter), "ebin"), Diameter),
            ok = file:make_symlink(filename:join(code:lib_dir(necto_core), "ebin"), Core),
            ok = file:make_symlink(filename:join(code:lib_dir(necto_diameter), "ebin"), Stack),
            ok = file:make_symlink(filename:join(code:lib_dir(necto_log), "ebin"), Logging),
            ok = file:make_symlink(filename:dirname(code:which(opendsc_test_hook)), Support),
            {ok, Store0} = opendsc_config_store:prepare(Fixture#{release_root => Release}),
            {ok, Operational, _} = opendsc_config_schema:decode(
                #{<<"schema_version">> => 1, <<"peers">> => []}, #{}
            ),
            {ok, Document} = opendsc_config_store:document(1, Operational),
            {ok, Store1} = opendsc_config_store:publish(Store0, Document, [Document]),
            {ok, _} = opendsc_config_store:promote(Store1, Document),
            Bootstrap = filename:join(Root, "sys.config"),
            Key = filename:join(Root, "backup.key"),
            Output = filename:join(Root, "backup.odsc"),
            ok = file:write_file(Bootstrap, <<"{opendsc,[]}.\n">>),
            ok = file:write_file(Key, crypto:strong_rand_bytes(32)),
            ok = file:change_mode(Key, 8#600),
            Repo = opendsc_config_test_support:repository_root(),
            Build =
                case os:getenv("REBAR_BASE_DIR") of
                    false -> filename:join(Repo, "_build");
                    Base -> filename:absname(Base, Repo)
                end,
            Cli = filename:join([Build, "cli", "opendsc-backup"]),
            Common = [
                "--release-root",
                Release,
                "--bootstrap-file",
                Bootstrap,
                "--diameter-file",
                maps:get(diameter_file, Fixture),
                "--config-state-dir",
                maps:get(config_state_dir, Fixture),
                "--key-file",
                Key
            ],
            ?assertMatch(
                {0, _},
                run_backup_cli(Cli, ["create", "--mode", "offline", "--output", Output | Common])
            ),
            ?assert(filelib:is_regular(Output)),
            Primary = maps:get(diameter_file, Fixture),
            {ok, Before} = file:read_file(Primary),
            ok = file:write_file(Primary, <<"changed">>),
            ?assertMatch({0, _}, run_backup_cli(Cli, ["restore", "--input", Output | Common])),
            ?assertEqual({ok, Before}, file:read_file(Primary))
        end)
    end).

run_backup_cli(Cli, Args) ->
    Port = open_port({spawn_executable, Cli}, [
        binary, exit_status, stderr_to_stdout, {args, Args}
    ]),
    receive_cli(Port, <<>>).

receive_cli(Port, Acc) ->
    receive
        {Port, {data, Bytes}} -> receive_cli(Port, <<Acc/binary, Bytes/binary>>);
        {Port, {exit_status, Status}} -> {Status, Acc}
    after 10000 ->
        port_close(Port),
        error(backup_cli_timeout)
    end.

project_root_markers(Config) ->
    opendsc_config_test_support:with_fixture(Config, fun(Fixture) ->
        Private = maps:get(directory, Fixture),
        Otp = filename:join(Private, "otp"),
        lists:foreach(
            fun({Layout, Marker}) ->
                Project = filename:join(Private, Layout),
                AppDir = filename:join([Project, "_build", "test", "lib", "opendsc"]),
                Manifest = filename:join([Project | Marker]),
                ok = filelib:ensure_dir(Manifest),
                ok = file:write_file(Manifest, <<>>),
                ok = file:write_file(
                    filename:join(filename:dirname(Manifest), "opendsc.erl"), <<>>
                ),
                ok = file:write_file(filename:join(Project, "rebar.config"), <<>>),
                ok = filelib:ensure_dir(filename:join([Project, "apps", "core", "placeholder"])),
                ?assert(opendsc_config_test_support:has_source_root(Project)),
                ?assertEqual(Manifest, opendsc_config_test_support:application_manifest(Project)),
                SourceDirs =
                    case Layout of
                        "legacy" ->
                            [filename:join(Project, "src")];
                        "relocated" ->
                            [
                                filename:join([Project, "apps", "nf", "opendsc", "src"]),
                                filename:join([Project, "apps", "nf", "opendsc_diameter", "src"])
                            ]
                    end,
                ?assertEqual(
                    SourceDirs, opendsc_config_test_support:application_source_directories(Project)
                ),
                Roots = [filename:absname(Otp), filename:absname(Project)],
                ?assertEqual({ok, Roots}, necto_alarm_roots:derive_test(Otp, AppDir)),
                case os:type() of
                    {unix, linux} ->
                        ?assertEqual(
                            {error, inside_release},
                            necto_alarm_roots:validate_test(
                                filename:join(Project, "history"), [Project]
                            )
                        );
                    _ ->
                        ok
                end
            end,
            [
                {"legacy", ["src", "opendsc.app.src"]},
                {"relocated", ["apps", "nf", "opendsc", "src", "opendsc.app.src"]}
            ]
        )
    end).

direct_lifecycle(Config) ->
    ok = load(opendsc),
    Previous = application:get_all_env(opendsc),
    Disk =
        case os:type() of
            {unix, linux} -> opendsc_alarm_disk_test_support:start_ct_service();
            _ -> undefined
        end,
    try
        opendsc_config_test_support:with_fixture(Config, fun(Fixture) ->
            Root = maps:get(directory, Fixture),
            CaptureDir = filename:join(Root, "capture"),
            ok = file:make_dir(CaptureDir),
            ok = file:change_mode(CaptureDir, 8#700),
            File = maps:get(diameter_file, Fixture),
            ok = file:write_file(
                File,
                json:encode(#{
                    <<"schema_version">> => 1, <<"peers">> => []
                })
            ),
            History =
                case Disk of
                    undefined -> filename:join(Root, "alarm-history.bin");
                    _ -> maps:get(history, Disk)
                end,
            ok = opendsc_config_test_support:install_environment([
                {origin_host, <<"opendsc.example.net">>},
                {origin_realm, <<"example.net">>},
                {diameter_file, File},
                {config_state_dir, maps:get(config_state_dir, Fixture)},
                {capture_directory, CaptureDir},
                {capture_storage_quota_bytes, 1048576},
                {alarm_history_path, History},
                {environment_discovery, false},
                {environment_disk_discovery, false}
            ]),
            {ok, BeforeHandler} = logger:get_handler_config(default),
            BeforePrimary = logger:get_primary_config(),
            ok = logger:add_handler_filter(default, opendsc_safety, {
                fun(_, _) -> ignore end, undefined
            }),
            try
                {ok, ConflictingHandler} = logger:get_handler_config(default),
                {error, Failure} = application:ensure_all_started(opendsc),
                ?assertNotEqual(
                    nomatch,
                    binary:match(iolist_to_binary(io_lib:format("~tp", [Failure])), <<
                        "conflicting_safety_filter"
                    >>)
                ),
                ?assertNot(necto_core_log:registered()),
                ?assertEqual(undefined, whereis(opendsc_service)),
                {ok, FailedHandler} = logger:get_handler_config(default),
                ?assertEqual(
                    maps:with([formatter, filters], ConflictingHandler),
                    maps:with([formatter, filters], FailedHandler)
                ),
                ?assertEqual(
                    maps:get(level, BeforePrimary),
                    maps:get(level, logger:get_primary_config())
                )
            after
                ok = logger:remove_handler_filter(default, opendsc_safety)
            end,
            lists:foreach(
                fun({Module, Point}) ->
                    opendsc_test_hook:with_hook(
                        {Module, boot_test_hook},
                        fun
                            (Point0, _) when Point0 =:= Point -> error(injected_boot_failure);
                            (_, _) -> ok
                        end,
                        fun() ->
                            {error, Failure0} = application:ensure_all_started(opendsc),
                            ?assertNotEqual(
                                nomatch,
                                binary:match(
                                    iolist_to_binary(io_lib:format("~tp", [Failure0])),
                                    <<"injected_boot_failure">>
                                )
                            ),
                            ?assertNot(necto_core_log:registered()),
                            ?assertEqual(undefined, whereis(opendsc_sup)),
                            ?assertEqual(undefined, whereis(opendsc_service)),
                            {ok, AfterFailure} = logger:get_handler_config(default),
                            ?assertEqual(
                                maps:with([formatter, filters], BeforeHandler),
                                maps:with([formatter, filters], AfterFailure)
                            ),
                            ?assertEqual(
                                maps:get(level, BeforePrimary),
                                maps:get(level, logger:get_primary_config())
                            )
                        end
                    )
                end,
                [
                    {opendsc_assembly_app, before_supervisor_start},
                    {opendsc_assembly_app, after_supervisor_start},
                    {opendsc_app, after_commit_boot}
                ]
            ),
            {ok, _} = application:ensure_all_started(opendsc),
            ?assert(is_pid(whereis(opendsc_service))),
            await_ready(1500),
            ok = application:stop(opendsc),
            EventProviders = application:get_env(opendsc, event_providers),
            ok = application:set_env(opendsc, event_providers, []),
            assert_start_error(<<"event_providers">>),
            ok = restore_env({opendsc, event_providers, EventProviders}),
            lists:foreach(
                fun(Iteration) ->
                    {ok, _} = application:ensure_all_started(opendsc),
                    ?assert(is_pid(whereis(opendsc_service))),
                    ?assertNot(
                        lists:keymember(opendsc_diameter, 1, application:which_applications())
                    ),
                    await_ready(1500),
                    case Iteration of
                        first ->
                            runtime_contract(),
                            restart_prerequisite(),
                            restart_registration_owner();
                        second ->
                            ok = necto_lifecycle:mark_stopping(),
                            ?assertMatch(
                                {ok, #{version := 1}}, opendsc_assembly_ready:init([])
                            ),
                            ?assertMatch(
                                #{phase := stopping}, necto_lifecycle:status()
                            )
                    end,
                    ok = application:stop(opendsc),
                    ?assertEqual(undefined, whereis(opendsc_service)),
                    {ok, AfterHandler} = logger:get_handler_config(default),
                    ?assertEqual(
                        maps:with([formatter, filters], BeforeHandler),
                        maps:with([formatter, filters], AfterHandler)
                    ),
                    ?assertEqual(
                        maps:get(level, BeforePrimary),
                        maps:get(level, logger:get_primary_config())
                    )
                end,
                [first, second]
            )
        end)
    after
        _ = application:stop(opendsc),
        lists:foreach(
            fun({Key, _}) -> application:unset_env(opendsc, Key) end,
            application:get_all_env(opendsc)
        ),
        lists:foreach(
            fun({Key, Value}) -> application:set_env(opendsc, Key, Value) end,
            Previous
        ),
        case Disk of
            undefined -> ok;
            _ -> opendsc_alarm_disk_test_support:stop_ct_service(Disk)
        end
    end.

runtime_contract() ->
    ok = logger:add_handler(opendsc_registration_capture, opendsc_capture_handler, #{
        level => all, config => #{owner => self(), tag => registration_log}
    }),
    try
        ok = necto_core_log:emit(<<"diameter.request.rejected">>, #{
            application_id => 16777251, result_code => 3002, packet => <<"private-payload">>
        }),
        Event = receive_event(<<"diameter.request.rejected">>),
        ?assertEqual(3002, maps:get(<<"result_code">>, maps:get(<<"msg">>, Event))),
        ?assertEqual(
            nomatch, binary:match(iolist_to_binary(json:encode(Event)), <<"private-payload">>)
        ),
        case os:type() of
            {unix, linux} ->
                lists:foreach(
                    fun(Type) ->
                        Object = {node, node()},
                        ok = necto_alarm:raise(Type, Object, major, #{}),
                        ?assert(
                            lists:any(
                                fun(Alarm) -> maps:get(key, Alarm) =:= {Type, Object} end,
                                necto_alarm:active()
                            )
                        ),
                        ok = necto_alarm:clear(Type, Object),
                        ?assertNot(
                            lists:any(
                                fun(Alarm) -> maps:get(key, Alarm) =:= {Type, Object} end,
                                necto_alarm:active()
                            )
                        )
                    end,
                    [local_overload, configuration_persistence_failed]
                );
            _ ->
                ?assertEqual(undefined, whereis(necto_alarm_store))
        end
    after
        ok = logger:remove_handler(opendsc_registration_capture)
    end.

receive_event(Name) ->
    receive
        {registration_log, Bytes} ->
            Event = json:decode(Bytes),
            case maps:get(<<"event">>, Event) of
                Name -> Event;
                _ -> receive_event(Name)
            end
    after 2000 ->
        error({missing_event, Name})
    end.

await_ready(0) ->
    error(readiness_timeout);
await_ready(Attempts) ->
    case opendsc:status() of
        {ok, #{readiness := ready}} ->
            ok;
        _ ->
            timer:sleep(10),
            await_ready(Attempts - 1)
    end.

restart_prerequisite() ->
    Registry = whereis(opendsc_registry),
    Service = whereis(opendsc_service),
    ?assert(is_pid(Registry)),
    ?assert(is_pid(Service)),
    exit(Registry, kill),
    await_replacement(fun() -> whereis(opendsc_registry) end, Registry, 1500),
    await_replacement(fun() -> whereis(opendsc_service) end, Service, 1500),
    await_ready(1500).

restart_registration_owner() ->
    Root =
        case whereis(opendsc_assembly_sup) of
            undefined -> opendsc_sup;
            _ -> opendsc_assembly_sup
        end,
    Owner = registration_owner(Root),
    Lifecycle = whereis(necto_lifecycle),
    Service = whereis(opendsc_service),
    ?assert(is_pid(Owner)),
    ?assert(is_pid(Lifecycle)),
    ?assert(is_pid(Service)),
    exit(Owner, kill),
    await_replacement(fun() -> registration_owner(Root) end, Owner, 1500),
    await_replacement(fun() -> whereis(necto_lifecycle) end, Lifecycle, 1500),
    await_replacement(fun() -> whereis(opendsc_service) end, Service, 1500),
    await_ready(1500).

registration_owner(Root) ->
    case
        [
            Pid
         || {_Id, Pid, supervisor, Modules} <- supervisor:which_children(Root),
            is_list(Modules),
            lists:member(opendsc_diameter_sup, Modules)
        ]
    of
        [Pid] -> Pid;
        [] -> undefined
    end.

await_replacement(_Find, _Old, 0) ->
    error(restart_timeout);
await_replacement(Find, Old, Attempts) ->
    case Find() of
        Pid when is_pid(Pid), Pid =/= Old -> ok;
        _ ->
            timer:sleep(10),
            await_replacement(Find, Old, Attempts - 1)
    end.

separate_ownership(_) ->
    assert_event_ownership(),
    assert_alarm_ownership().

generated_event_order(Config) ->
    Root = filename:join(proplists:get_value(priv_dir, Config), "catalogue-order"),
    catalogue_generator_fixture(Root),
    Script = filename:join([Root, "scripts", "gen_catalogues.escript"]),
    Diameter = filename:join([
        Root, "apps", "nf", "opendsc_diameter", "src", "opendsc_diameter_events.erl"
    ]),
    {0, Events} = catalogue_generator(Script, ["--print"]),
    {ok, DiameterSource} = file:read_file(Diameter),
    EventOrder = <<"event_order => #{">>,
    ?assertNotEqual(nomatch, binary:match(DiameterSource, EventOrder)),
    ok = file:write_file(
        Diameter,
        binary:replace(
            DiameterSource, EventOrder,
            <<"event_order => #{<<\"alarm.acknowledged\">> => 1000000,">>
        )
    ),
    ?assertEqual({0, Events}, catalogue_generator(Script, ["--print"])),
    Original = <<"<<\"diameter.peer.dpr_sent\">> =>\n                64,">>,
    Tied = <<"<<\"diameter.peer.dpr_sent\">> =>\n                5,">>,
    ?assertNotEqual(nomatch, binary:match(DiameterSource, Original)),
    ok = file:write_file(Diameter, binary:replace(DiameterSource, Original, Tied)),
    {0, TiedEvents} = catalogue_generator(Script, ["--print"]),
    {PlatformPosition, _} = binary:match(TiedEvents, <<"### `alarm.acknowledged`">>),
    {DiameterPosition, _} = binary:match(TiedEvents, <<"### `diameter.peer.dpr_sent`">>),
    ?assert(PlatformPosition < DiameterPosition).

generated_alarm_order(Config) ->
    Root = filename:join(proplists:get_value(priv_dir, Config), "catalogue-order"),
    catalogue_generator_fixture(Root),
    Script = filename:join([Root, "scripts", "gen_catalogues.escript"]),
    Platform = filename:join([
        Root, "apps", "core", "necto_core", "src", "alarms", "necto_alarm_defs_compat.erl"
    ]),
    {ok, AlarmSource} = file:read_file(Platform),
    Original = <<"[Alarm#{detail_rule => detail_rule()} || Alarm <- provider_alarms()]">>,
    ?assertNotEqual(nomatch, binary:match(AlarmSource, Original)),
    Tied = <<"[Alarm#{detail_rule => detail_rule(), legacy_order => 1} || ",
        "Alarm <- provider_alarms()]">>,
    Reversed = <<"[Alarm#{detail_rule => detail_rule(), legacy_order => 1} || ",
        "Alarm <- lists:reverse(provider_alarms())]">>,
    ok = file:write_file(Platform, binary:replace(AlarmSource, Original, Tied)),
    {0, Alarms} = catalogue_generator(Script, ["--alarms", "--print"]),
    Types = lists:sort([
        pseudonym_resolution_failing
        | [maps:get(type, Alarm) || Alarm <- necto_alarm_defs_compat:definitions()]
    ]),
    Positions = [
        begin
            Name = atom_to_binary(Type, utf8),
            {Position, _} = binary:match(Alarms, <<"| `", Name/binary, "` |">>),
            Position
        end
     || Type <- Types
    ],
    ?assertEqual(lists:sort(Positions), Positions),
    ok = file:write_file(Platform, binary:replace(AlarmSource, Original, Reversed)),
    ?assertEqual({0, Alarms}, catalogue_generator(Script, ["--alarms", "--print"])).

catalogue_generator_fixture(Root) ->
    Repo = opendsc_config_test_support:repository_root(),
    Paths = [
        "scripts/gen_catalogues.escript",
        "apps/core/necto_log/src/necto_log_catalogue.erl",
        "apps/nf/opendsc/src/opendsc.app.src",
        "apps/core/necto_core/src/necto_log_events.erl",
        "apps/core/necto_core/src/necto_alarm_defs.erl",
        "apps/core/necto_core/src/necto_catalogue_staging.erl",
        "apps/core/necto_core/src/necto_catalogue_loader.erl",
        "apps/core/necto_core/src/logging/necto_log_events_compat.erl",
        "apps/core/necto_core/src/logging/necto_core_log.erl",
        "apps/core/necto_core/src/alarms/necto_alarm_defs_compat.erl",
        "apps/nf/opendsc_diameter/src/opendsc_diameter.app.src",
        "apps/nf/opendsc_diameter/src/opendsc_diameter_events.erl",
        "apps/nf/opendsc_diameter/src/opendsc_diameter_alarms.erl"
    ],
    lists:foreach(
        fun(Relative) ->
            Target = filename:join(Root, Relative),
            ok = filelib:ensure_dir(Target),
            {ok, _} = file:copy(filename:join(Repo, Relative), Target)
        end,
        Paths
    ).

catalogue_generator(Script, Arguments) ->
    Port = open_port({spawn_executable, os:find_executable("escript")}, [
        binary, exit_status, use_stdio, stderr_to_stdout, {args, [Script | Arguments]}
    ]),
    catalogue_generator_result(Port, <<>>).

catalogue_generator_result(Port, Acc) ->
    receive
        {Port, {data, Data}} ->
            catalogue_generator_result(Port, <<Acc/binary, Data/binary>>);
        {Port, {exit_status, Status}} ->
            {Status, Acc}
    after 60000 ->
        port_close(Port),
        ct:fail(catalogue_generator_timeout)
    end.

event_ownership(_) ->
    assert_event_ownership().

alarm_ownership(_) ->
    assert_alarm_ownership().

assert_event_ownership() ->
    Baseline = baseline(),
    #{events := PlatformEvents} = Platform = necto_log_events_compat:definitions(),
    #{events := DiameterEvents} = Diameter = opendsc_diameter_events:definitions(),
    ExpectedEvents = maps:get(events, Baseline),
    ExpectedDiameter = [E || E <- ExpectedEvents, diameter_event(maps:get(name, E))],
    ExpectedPlatform = [E || E <- ExpectedEvents, not diameter_event(maps:get(name, E))],
    ?assertEqual(lists:sort(ExpectedPlatform), lists:sort(PlatformEvents)),
    ?assertEqual(lists:sort(ExpectedDiameter), lists:sort(DiameterEvents)),
    ?assertEqual(
        lists:sort(maps:get(fields, Baseline)),
        lists:usort(maps:get(fields, Platform) ++ maps:get(fields, Diameter))
    ),
    CommonMeanings = maps:get(common_fields, Baseline),
    CommonFields = [Name || {Name, _} <- CommonMeanings],
    lists:foreach(
        fun(Provider) ->
            ?assertEqual(CommonFields, maps:get(common_fields, Provider)),
            ?assertEqual(CommonMeanings, maps:get(common_field_meanings, Provider)),
            ?assertEqual(maps:get(allowed_fields, Baseline), maps:get(allowed_fields, Provider))
        end,
        [Platform, Diameter]
    ),
    Order = maps:merge(maps:get(event_order, Platform), maps:get(event_order, Diameter)),
    Names = [maps:get(name, Event) || Event <- ExpectedEvents],
    ?assertEqual(lists:seq(1, length(Names)), [maps:get(Name, Order) || Name <- Names]),
    Policies = maps:merge(maps:get(level_policies, Platform), maps:get(level_policies, Diameter)),
    ?assertEqual(lists:sort(Names), lists:sort(maps:keys(Policies))),
    lists:foreach(
        fun({Name, Level}) -> ?assertEqual(Level, policy_level(maps:get(Name, Policies), #{})) end,
        maps:get(default_levels, Baseline)
    ),
    lists:foreach(
        fun({Name, Input, Level}) ->
            ?assertEqual(Level, policy_level(maps:get(Name, Policies), Input))
        end,
        maps:get(conditional_levels, Baseline)
    ).

policy_level(#{default := Default, rules := Rules}, Input) ->
    case [Level || {Field, Value, Level} <- Rules, maps:get(Field, Input, undefined) =:= Value] of
        [Level | _] -> Level;
        [] -> Default
    end.

assert_alarm_ownership() ->
    Baseline = baseline(),
    PlatformAlarms = [
        memory_high,
        disk_almost_full,
        configuration_persistence_failed,
        configuration_last_known_good
    ],
    AllTypes = [maps:get(type, A) || A <- maps:get(alarms, Baseline)],
    PlatformDefinitions = necto_alarm_defs_compat:definitions(),
    DiameterDefinitions = opendsc_diameter_alarms:definitions(),
    ?assertEqual(
        lists:sort(PlatformAlarms),
        lists:sort([maps:get(type, A) || A <- PlatformDefinitions])
    ),
    ?assertEqual(
        lists:sort(AllTypes -- PlatformAlarms),
        lists:sort([maps:get(type, A) || A <- DiameterDefinitions])
    ),
    Definitions = PlatformDefinitions ++ DiameterDefinitions,
    Orders = maps:from_list([
        {maps:get(type, Definition), maps:get(legacy_order, Definition)}
     || Definition <- Definitions
    ]),
    ?assertEqual(lists:seq(1, length(AllTypes)), [maps:get(Type, Orders) || Type <- AllTypes]),
    Objects = [
        {node, node()},
        {node, 'other@invalid'},
        {peer, <<"peer">>},
        {partner, <<"partner">>},
        {backend, <<"backend">>},
        {realm, <<"realm">>},
        {disk, <<"/">>},
        {disk, <<255>>},
        {peer, <<>>},
        {peer, binary:copy(<<"x">>, 256)},
        invalid
    ],
    Details = [
        #{},
        #{reason => watchdog_timeout},
        #{reason => pseudonym_resolution_failures},
        #{reason => invalid},
        #{reason => watchdog_timeout, extra => private},
        invalid
    ],
    lists:foreach(
        fun(#{type := Type} = Definition) ->
            [Original] = [A || #{type := T} = A <- maps:get(alarms, Baseline), T =:= Type],
            Keys = [type, severity, event_type, probable_cause, specific_problem, operator_action],
            ?assertEqual(maps:with(Keys, Original), maps:with(Keys, Definition)),
            ?assertEqual(maps:get(raised_when, Original), maps:get(raise_condition, Definition)),
            ?assertEqual(maps:get(cleared_when, Original), maps:get(clear_condition, Definition)),
            lists:foreach(
                fun(Object) ->
                    ?assertEqual(
                        necto_alarm_defs_compat:valid(Type, Object, major),
                        rule_object_valid(maps:get(object_rule, Definition), Object)
                    )
                end,
                Objects
            ),
            lists:foreach(
                fun(Detail) ->
                    ?assertEqual(
                        necto_alarm_defs_compat:valid_details(Detail),
                        rule_details_valid(maps:get(detail_rule, Definition), Detail)
                    )
                end,
                Details
            )
        end,
        Definitions
    ).

rule_object_valid(#{kind := node, local_node := true}, {node, Value}) ->
    Value =:= node();
rule_object_valid(#{kind := Kind, min_bytes := Min, max_bytes := Max} = Rule, {Kind, Value}) when
    is_binary(Value)
->
    byte_size(Value) >= Min andalso byte_size(Value) =< Max andalso
        (not maps:get(utf8, Rule, false) orelse is_list(unicode:characters_to_list(Value)));
rule_object_valid(_, _) ->
    false.

rule_details_valid(_, Details) when is_map(Details), map_size(Details) =:= 0 ->
    true;
rule_details_valid(#{reason := Allowed}, #{reason := Reason} = Details) when
    map_size(Details) =:= 1
->
    lists:member(Reason, Allowed);
rule_details_valid(_, _) ->
    false.

missing_event_list(_) ->
    with_applications(fun() ->
        ok = application:unset_env(opendsc, event_providers),
        assert_start_error(<<"event_providers">>)
    end).

missing_alarm_list(_) ->
    with_applications(fun() ->
        ok = application:unset_env(opendsc_diameter, alarm_providers),
        assert_start_error(<<"alarm_providers">>)
    end).

empty_event_list(_) ->
    with_applications(fun() ->
        ok = application:set_env(opendsc, event_providers, []),
        assert_start_error(<<"event_providers">>)
    end).

empty_alarm_list(_) ->
    with_applications(fun() ->
        ok = application:set_env(opendsc_diameter, alarm_providers, []),
        assert_start_error(<<"alarm_providers">>)
    end).

missing_event_module(_) ->
    with_applications(fun() ->
        ok = application:set_env(opendsc, event_providers, [opendsc_missing_event_provider]),
        assert_start_error(<<"opendsc_missing_event_provider">>)
    end).

missing_alarm_module(_) ->
    with_applications(fun() ->
        ok = application:set_env(opendsc_diameter, alarm_providers, [
            opendsc_missing_alarm_provider
        ]),
        assert_start_error(<<"opendsc_missing_alarm_provider">>)
    end).

missing_event_callback(_) ->
    with_applications(fun() ->
        ok = application:set_env(opendsc, event_providers, [
            opendsc_catalogue_missing_callback
        ]),
        assert_start_error(<<"opendsc_catalogue_missing_callback">>)
    end).

missing_alarm_callback(_) ->
    with_applications(fun() ->
        ok = application:set_env(opendsc_diameter, alarm_providers, [
            opendsc_catalogue_missing_callback
        ]),
        assert_start_error(<<"opendsc_catalogue_missing_callback">>)
    end).

invalid_event_result(_) ->
    with_applications(fun() ->
        ok = application:set_env(opendsc_catalogue_test, event_contribution, invalid),
        ok = application:set_env(opendsc_diameter, event_providers, [
            opendsc_catalogue_invalid_events
        ]),
        assert_start_error(<<"opendsc_catalogue_invalid_events">>)
    end).

missing_field_sensitivity(_) ->
    with_applications(fun() ->
        ok = necto_core_log:clear_table(),
        Provider = opendsc_diameter_events:definitions(),
        Fields = maps:get(fields, Provider),
        ok = application:set_env(opendsc_diameter, event_providers, [
            opendsc_catalogue_invalid_events
        ]),
        lists:foreach(
            fun(Incomplete) ->
                ok = application:set_env(
                    opendsc_catalogue_test, event_contribution, Provider#{fields := Incomplete}
                ),
                assert_start_error(<<"opendsc_catalogue_invalid_events">>),
                ?assertNot(necto_core_log:registered())
            end,
            [[], lists:keydelete(authentication_material, 1, Fields)]
        )
    end).

invalid_alarm_result(_) ->
    with_applications(fun() ->
        ok = application:set_env(opendsc_catalogue_test, alarm_contribution, invalid),
        ok = application:set_env(opendsc_diameter, alarm_providers, [
            opendsc_catalogue_invalid_alarms
        ]),
        assert_start_error(<<"opendsc_catalogue_invalid_alarms">>)
    end).

public_start_failure(_) ->
    with_applications(fun() ->
        ok = application:set_env(opendsc, event_providers, []),
        {error, Expected} = application:ensure_all_started(opendsc),
        {error, Actual} = opendsc:start(),
        ?assertEqual(Expected, Actual),
        ?assertEqual(undefined, whereis(opendsc_service))
    end).

conflicting_shared_metadata(_) ->
    conflicting_metadata(path, <<"node">>).

conflicting_shared_meaning(_) ->
    conflicting_metadata(meaning, <<"node">>).

conflicting_shared_sensitivity(_) ->
    conflicting_metadata(sensitivity, <<"node">>).

conflicting_common_order(_) ->
    conflicting_metadata(common_order, <<"common">>).

conflicting_common_meaning(_) ->
    conflicting_metadata(common_meaning, <<"common">>).

conflicting_metadata(Kind, Expected) ->
    with_applications(fun() ->
        ok = application:set_env(opendsc_catalogue_test, metadata_conflict, Kind),
        ok = application:set_env(opendsc_diameter, event_providers, [
            opendsc_catalogue_conflicting_events
        ]),
        assert_start_error(Expected)
    end).

duplicate_event(_) ->
    with_applications(fun() ->
        #{events := [Event | _]} = necto_log_events_compat:definitions(),
        Name = maps:get(name, Event),
        ok = application:set_env(opendsc_diameter, event_providers, [
            opendsc_catalogue_duplicate_events
        ]),
        Reason = assert_start_error(<<"duplicate">>),
        ?assertNotEqual(nomatch, binary:match(Reason, Name)),
        ?assertNotEqual(nomatch, binary:match(Reason, <<"platform">>)),
        ?assertNotEqual(nomatch, binary:match(Reason, <<"diameter">>))
    end).

duplicate_event_reverse(_) ->
    with_applications(fun() ->
        #{events := [Event | _]} = opendsc_diameter_events:definitions(),
        Name = maps:get(name, Event),
        ok = application:set_env(opendsc_catalogue_test, duplicate_source, diameter),
        ok = application:set_env(opendsc, event_providers, [opendsc_catalogue_duplicate_events]),
        Reason = assert_start_error(<<"duplicate">>),
        ?assertNotEqual(nomatch, binary:match(Reason, Name)),
        ?assertNotEqual(nomatch, binary:match(Reason, <<"platform">>)),
        ?assertNotEqual(nomatch, binary:match(Reason, <<"diameter">>))
    end).

conflicting_duplicate_event(_) ->
    with_applications(fun() ->
        ok = application:set_env(opendsc_catalogue_test, conflicting_duplicate, true),
        ok = application:set_env(opendsc_diameter, event_providers, [
            opendsc_catalogue_duplicate_events
        ]),
        Reason = assert_start_error(<<"duplicate">>),
        ?assertEqual(nomatch, binary:match(Reason, <<"synthetic-private-definition">>))
    end).

duplicate_alarm(_) ->
    with_applications(fun() ->
        [Alarm | _] = necto_alarm_defs_compat:definitions(),
        Type = atom_to_binary(maps:get(type, Alarm)),
        ok = application:set_env(opendsc_diameter, alarm_providers, [
            opendsc_catalogue_duplicate_alarms
        ]),
        Reason = assert_start_error(<<"duplicate">>),
        ?assertNotEqual(nomatch, binary:match(Reason, Type)),
        ?assertNotEqual(nomatch, binary:match(Reason, <<"platform">>)),
        ?assertNotEqual(nomatch, binary:match(Reason, <<"diameter">>))
    end).

duplicate_alarm_reverse(_) ->
    with_applications(fun() ->
        [Alarm | _] = opendsc_diameter_alarms:definitions(),
        Type = atom_to_binary(maps:get(type, Alarm)),
        ok = application:set_env(opendsc_catalogue_test, duplicate_source, diameter),
        ok = application:set_env(opendsc, alarm_providers, [opendsc_catalogue_duplicate_alarms]),
        Reason = assert_start_error(<<"duplicate">>),
        ?assertNotEqual(nomatch, binary:match(Reason, Type)),
        ?assertNotEqual(nomatch, binary:match(Reason, <<"platform">>)),
        ?assertNotEqual(nomatch, binary:match(Reason, <<"diameter">>))
    end).

conflicting_duplicate_alarm(_) ->
    with_applications(fun() ->
        ok = application:set_env(opendsc_catalogue_test, conflicting_duplicate, true),
        ok = application:set_env(opendsc_diameter, alarm_providers, [
            opendsc_catalogue_duplicate_alarms
        ]),
        Reason = assert_start_error(<<"duplicate">>),
        ?assertEqual(nomatch, binary:match(Reason, <<"synthetic-private-definition">>))
    end).

non_linux_alarm_validation(_) ->
    with_applications(fun() ->
        {ok, {_, Children}} = opendsc_sup:test_init_for_platform(
            {win32, nt}, {#{dpa_timeout_ms => 100}, #{}}
        ),
        ?assertNot(lists:any(fun(#{id := Id}) -> Id =:= alarm end, Children)),
        ok = application:set_env(opendsc_diameter, alarm_providers, [
            opendsc_catalogue_duplicate_alarms
        ]),
        with_registration_capture(fun() ->
            {error, Error} = opendsc_assembly_app:test_prepare_catalogues({win32, nt}),
            Reason = iolist_to_binary(io_lib:format("~tp", [Error])),
            ?assertNotEqual(nomatch, binary:match(Reason, <<"duplicate">>)),
            ?assertEqual(undefined, whereis(necto_alarm_store)),
            ?assertEqual(undefined, whereis(opendsc_service)),
            ?assertEqual(undefined, whereis(necto_lifecycle)),
            assert_no_bootstrap_events()
        end)
    end).

baseline() ->
    Fixture = filename:join([
        opendsc_config_test_support:repository_root(),
        "test",
        "fixtures",
        "catalogue",
        "pre_split.config"
    ]),
    {ok, [Baseline]} = file:consult(Fixture),
    Baseline.

diameter_event(<<"diameter.", _/binary>>) -> true;
diameter_event(<<"backend.", _/binary>>) -> true;
diameter_event(<<"topology.", _/binary>>) -> true;
diameter_event(<<"overload_report_received">>) -> true;
diameter_event(<<"overload_report_sent">>) -> true;
diameter_event(<<"abatement_applied">>) -> true;
diameter_event(<<"abatement_ended">>) -> true;
diameter_event(_) -> false.

with_applications(Fun) ->
    ok = load(opendsc),
    ok = load(opendsc_diameter),
    Keys =
        [
            {App, Key}
         || App <- [opendsc, opendsc_diameter],
            Key <- [event_providers, alarm_providers]
        ] ++
            [
                {opendsc_catalogue_test, duplicate_source},
                {opendsc_catalogue_test, conflicting_duplicate},
                {opendsc_catalogue_test, metadata_conflict},
                {opendsc_catalogue_test, event_contribution},
                {opendsc_catalogue_test, alarm_contribution}
            ],
    Previous = [{App, Key, application:get_env(App, Key)} || {App, Key} <- Keys],
    try
        Fun()
    after
        _ = application:stop(opendsc),
        lists:foreach(fun restore_env/1, Previous)
    end.

load(App) ->
    case application:load(App) of
        ok -> ok;
        {error, {already_loaded, App}} -> ok
    end.

restore_env({App, Key, {ok, Value}}) -> application:set_env(App, Key, Value);
restore_env({App, Key, undefined}) -> application:unset_env(App, Key).

assert_start_error(Expected) ->
    {ok, BeforeHandler} = logger:get_handler_config(default),
    with_registration_capture(fun() ->
        {error, Error} = application:ensure_all_started(opendsc),
        Reason = iolist_to_binary(io_lib:format("~tp", [Error])),
        ?assertNotEqual(nomatch, binary:match(Reason, Expected)),
        ?assertEqual(undefined, whereis(opendsc_service)),
        ?assertEqual(undefined, whereis(necto_lifecycle)),
        {ok, AfterHandler} = logger:get_handler_config(default),
        AfterPrimary = logger:get_primary_config(),
        ?assertEqual(
            maps:with([formatter, filters], BeforeHandler),
            maps:with([formatter, filters], AfterHandler)
        ),
        ?assertEqual(all, maps:get(level, AfterPrimary)),
        assert_no_bootstrap_events(),
        ?assertMatch({ok, _}, logger:get_handler_config(opendsc_registration_capture)),
        Reason
    end).

with_registration_capture(Fun) ->
    BeforePrimary = logger:get_primary_config(),
    ok = logger:set_primary_config(level, all),
    ok = logger:add_handler(opendsc_registration_capture, opendsc_capture_handler, #{
        level => all, config => #{owner => self(), tag => registration_log}
    }),
    try
        Fun()
    after
        ok = logger:remove_handler(opendsc_registration_capture),
        ok = logger:set_primary_config(level, maps:get(level, BeforePrimary))
    end.

assert_no_bootstrap_events() ->
    receive
        {registration_log, Bytes} ->
            ?assertEqual(nomatch, binary:match(Bytes, <<"node.starting">>)),
            ?assertEqual(nomatch, binary:match(Bytes, <<"node.ready">>)),
            ?assertEqual(nomatch, binary:match(Bytes, <<"synthetic-private-definition">>)),
            assert_no_bootstrap_events()
    after 0 ->
        ok
    end.

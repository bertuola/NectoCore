-module(opendsc_events_tests).
-include_lib("eunit/include/eunit.hrl").

event_registry_contract_test_() ->
    {timeout, 30, fun event_registry_contract/0}.

event_registry_contract() ->
    Definitions = necto_log_events_compat:events(),
    Names = [maps:get(name, Definition) || Definition <- Definitions],
    AllowedFields = necto_log_events_compat:allowed_fields(),
    ?assertEqual(expected_events(), Names),
    ?assertEqual(length(Names), length(lists:usort(Names))),
    lists:foreach(
        fun(Definition) ->
            ?assert(is_binary(maps:get(name, Definition))),
            ?assert(byte_size(maps:get(description, Definition)) > 0),
            ?assert(
                lists:member(maps:get(level, Definition), [error, warning, info, debug, conditional])
            ),
            ?assert(is_binary(maps:get(trigger, Definition))),
            ?assert(is_list(maps:get(fields, Definition))),
            ?assert(
                lists:all(
                    fun({Field, Meaning}) ->
                        is_atom(Field) andalso
                            lists:member(Field, AllowedFields) andalso
                            is_binary(Meaning) andalso byte_size(Meaning) > 0
                    end,
                    maps:get(fields, Definition)
                )
            ),
            ?assertEqual(
                {ok, Definition},
                necto_log_events_compat:lookup(maps:get(name, Definition))
            )
        end,
        Definitions
    ),
    ?assertEqual(error, necto_log_events_compat:lookup(<<"unknown.synthetic">>)),
    ?assertEqual(
        lists:sort(source_event_names()),
        lists:sort(Names)
    ),
    ?assertEqual(
        necto_log_events_compat:common_fields(),
        [Field || {Field, _Meaning} <- necto_log_events_compat:common_field_definitions()]
    ),
    ?assert(
        lists:all(
            fun({_Field, Meaning}) -> is_binary(Meaning) andalso byte_size(Meaning) > 0 end,
            necto_log_events_compat:common_field_definitions()
        )
    ),
    ?assert(
        lists:all(
            fun({Field, _Path, _Meaning, Sensitivity}) ->
                necto_log_events_compat:sensitivity(Field) =:= Sensitivity
            end,
            necto_log_events_compat:field_definitions()
        )
    ),
    ?assertEqual(
        [info, warning, warning, warning],
        [
            necto_log_events_compat:level(<<"diameter.peer.watchdog">>, #{new_state => State})
         || State <- [okay, suspect, down, reopened]
        ]
    ),
    ?assertEqual(info, necto_log_events_compat:level(<<"unknown.synthetic">>, #{})).

capture_events_and_trace_correlation_are_allowlisted_test() ->
    Secret = <<"synthetic-capture-path-and-packet-secret">>,
    CaptureId = binary:copy(<<"a">>, 32),
    TraceId = binary:copy(<<"b">>, 32),
    SpanId = binary:copy(<<"c">>, 16),
    Started = necto_core_log:event(<<"capture.started">>, #{
        capture_id => CaptureId,
        peer_id => <<"configured-peer">>,
        masking_mode => masked,
        duration_ms => 60000,
        trace_id => TraceId,
        span_id => SpanId,
        path => <<"/tmp/secret.pcapng">>,
        payload => Secret,
        packet => Secret,
        session_id => Secret,
        avp_value => Secret
    }),
    Details = maps:get(details, Started),
    ?assertEqual(CaptureId, maps:get(capture_id, Details)),
    ?assertEqual(<<"configured-peer">>, maps:get(id, maps:get(peer, Started))),
    ?assertEqual(TraceId, maps:get(trace_id, Details)),
    ?assertEqual(SpanId, maps:get(span_id, Details)),
    ?assertEqual(60000, maps:get(duration_ms, Details)),
    ?assertNot(maps:is_key(path, Details)),
    ?assertEqual(
        nomatch,
        binary:match(term_to_binary(Started), Secret)
    ),
    lists:foreach(
        fun({Name, Fields, Expected}) ->
            {ok, Definition} = necto_log_events_compat:lookup(Name),
            ?assertEqual(
                lists:sort(Expected),
                lists:sort([Field || {Field, _} <- maps:get(fields, Definition)])
            ),
            Event = necto_core_log:event(Name, Fields),
            ?assertEqual(
                nomatch,
                binary:match(term_to_binary(Event), Secret)
            )
        end,
        [
            {
                <<"capture.stopped">>,
                #{capture_id => CaptureId, peer_id => <<"configured-peer">>, reason => expired},
                [capture_id, peer_id, reason]
            },
            {
                <<"capture.deleted">>,
                #{capture_id => CaptureId, reason => retention_expired},
                [capture_id, reason]
            }
        ]
    ),
    Invalid = necto_core_log:event(<<"capture.started">>, #{
        capture_id => CaptureId,
        trace_id => binary:copy(<<"A">>, 32),
        span_id => <<0:128>>,
        path => Secret,
        payload => Secret
    }),
    InvalidDetails = maps:get(details, Invalid),
    ?assertNot(maps:is_key(trace_id, InvalidDetails)),
    ?assertNot(maps:is_key(span_id, InvalidDetails)),
    ?assertNot(maps:is_key(path, InvalidDetails)),
    ?assertEqual(nomatch, binary:match(term_to_binary(Invalid), Secret)).

event_preservation_and_privacy_test() ->
    with_capture(fun() ->
        Secret = <<"synthetic-secret-IMSI">>,
        lists:foreach(
            fun(Definition) ->
                Name = maps:get(name, Definition),
                ok = necto_core_log:emit(
                    Name,
                    #{reason => tested, packet => Secret, session_id => Secret}
                ),
                {_Event, Bytes} = receive_log_event(Name),
                ?assertEqual(nomatch, binary:match(Bytes, Secret))
            end,
            necto_log_events_compat:events()
        ),
        ?assertEqual(
            info,
            necto_log_events_compat:level(<<"diameter.peer.watchdog">>, #{new_state => okay})
        ),
        ?assertEqual(
            warning,
            necto_log_events_compat:level(<<"diameter.peer.watchdog">>, #{new_state => suspect})
        )
    end).

backend_event_privacy_test() ->
    Secret = <<"synthetic-backend-subscriber-secret">>,
    Event = necto_core_log:event(<<"backend.failed">>, #{
        backend_id => <<"test-hss">>,
        application_id => 16777251,
        reason => backend_crashed,
        imsi => Secret,
        payload => Secret,
        authentication_material => Secret
    }),
    ?assertEqual(nomatch, binary:match(term_to_binary(Event), Secret)),
    Details = maps:get(details, Event),
    ?assertEqual(<<"test-hss">>, maps:get(backend_id, Details)),
    ?assertEqual(16777251, maps:get(application_id, maps:get(msg, Event))),
    ?assertEqual(backend_crashed, maps:get(category, maps:get(reason, Event))),
    ?assertEqual(null, maps:get(imsi, Details)).

management_event_fields_and_privacy_test() ->
    Secret = <<"synthetic-management\ncredential-and-avp">>,
    Fields = #{
        actor_id => <<"alice">>,
        actor_role => administrator,
        operation => <<"createToken">>,
        result => pending,
        operation_id => binary:copy(<<"a">>, 32),
        event_id => binary:copy(<<"b">>, 32),
        version => 7
    },
    lists:foreach(
        fun(Name) ->
            {ok, _} = necto_log_events_compat:lookup(Name),
            Event = necto_core_log:event(Name, Fields#{
                token => Secret,
                token_digest => Secret,
                key => Secret,
                payload => Secret,
                packet => Secret,
                peer_id => Secret,
                reason_detail => Secret,
                origin_host => Secret,
                role => Secret
            }),
            Bytes = iolist_to_binary(
                necto_json_formatter:format(
                    #{level => info, msg => {report, Event}, meta => #{time => 0}}, #{}
                )
            ),
            ?assertEqual(nomatch, binary:match(Bytes, Secret)),
            Details = maps:get(details, Event),
            ?assertEqual(Fields, Details),
            ?assertEqual(null, maps:get(id, maps:get(peer, Event))),
            ?assertEqual(null, maps:get(origin_host, maps:get(local, Event)))
        end,
        management_events()
    ),
    ?assertEqual(warning, necto_log_events_compat:level(<<"authorization.denied">>, #{})).

management_fields_do_not_bleed_into_other_events_test() ->
    Secret = <<"synthetic-reserved-management-secret">>,
    Fields = maps:from_list([
        {Field, Secret}
     || Field <- [actor_id, actor_role, operation, result, operation_id, event_id]
    ]),
    lists:foreach(
        fun(Name) ->
            Event = necto_core_log:event(Name, Fields),
            ?assertEqual(nomatch, binary:match(term_to_binary(Event), Secret))
        end,
        [<<"backend.failed">>, <<"diameter.integration.error">>, <<"unknown.synthetic">>]
    ).

unknown_event_and_malformed_correlation_baseline_test() ->
    Secret = <<"synthetic-correlation-secret">>,
    Event = necto_core_log:event(<<"unknown.synthetic">>, #{
        trace_id => Secret,
        span_id => Secret,
        operation => Secret,
        payload => Secret
    }),
    ?assertEqual(<<"unknown.synthetic">>, maps:get(event, Event)),
    ?assertEqual(info, necto_core_log:level(<<"unknown.synthetic">>, #{})),
    ?assertEqual(warning, necto_core_log:level(<<"diameter.peer.watchdog">>, #{new_state => down})),
    ?assertEqual(nomatch, binary:match(term_to_binary(Event), Secret)).

sealed_table_builder_legacy_owners_test() ->
    Provider = necto_log_events_compat:definitions(),
    Empty = #{version => 1, sealed => true, owners => #{
        platform => #{events => []},
        diameter => #{events => []},
        ignored => #{events => [invalid]}
    }},
    ?assertMatch({ok, #{owners := #{platform := [], diameter := []}}},
        necto_core_log:build_table(Empty)),
    OnlyPlatform = Empty#{owners := #{platform => #{events => [Provider]}}},
    ?assertEqual({error, {missing_owner, diameter}}, necto_core_log:build_table(OnlyPlatform)),
    ?assertEqual({error, unsealed_catalogue}, necto_core_log:build_table(#{})),
    Invalid = Empty#{owners := #{
        platform => #{events => [Provider#{fields := invalid}]},
        diameter => #{events => []}
    }},
    ?assertEqual(
        {error, {invalid_event_contribution, platform}}, necto_core_log:build_table(Invalid)
    ).

management_identifier_bounds_test() ->
    lists:foreach(
        fun({Field, Valid, Invalid}) ->
            Event = necto_core_log:event(<<"audit.intent">>, #{Field => Valid}),
            ?assertEqual(Valid, maps:get(Field, maps:get(details, Event))),
            lists:foreach(
                fun(Value) ->
                    Rejected = necto_core_log:event(<<"audit.intent">>, #{Field => Value}),
                    ?assertEqual(#{}, maps:get(details, Rejected))
                end,
                Invalid
            )
        end,
        [
            {actor_id, binary:copy(<<195, 169>>, 64), [
                <<>>, binary:copy(<<"a">>, 129), <<255>>, <<"alice", 0>>, <<"alice", 127>>
            ]},
            {operation_id, binary:copy(<<"a">>, 32), [
                binary:copy(<<"a">>, 31), binary:copy(<<"a">>, 33), binary:copy(<<"A">>, 32)
            ]},
            {event_id, binary:copy(<<"f">>, 32), [
                binary:copy(<<"f">>, 31), binary:copy(<<"f">>, 33), binary:copy(<<"g">>, 32)
            ]}
        ]
    ).

management_malformed_fields_test_() ->
    {timeout, 30, fun() ->
        rand:seed(exsplus, {1515, 17, 29}),
        Secret = <<"synthetic-management\nmalformed-secret">>,
        Fields = [actor_id, actor_role, operation, result, operation_id, event_id, version, reason],
        lists:foreach(
            fun(_) ->
                Bad =
                    case rand:uniform(4) of
                        1 -> Secret;
                        2 -> #{payload => Secret};
                        3 -> {invalid, Secret};
                        4 -> [Secret]
                    end,
                Input = maps:from_list([{Field, Bad} || Field <- Fields]),
                Event = necto_core_log:event(<<"audit.intent">>, Input),
                ?assertEqual(nomatch, binary:match(term_to_binary(Event), Secret)),
                ?assertEqual(#{}, maps:get(details, Event)),
                ?assertEqual(null, maps:get(category, maps:get(reason, Event)))
            end,
            lists:seq(1, 1000)
        )
    end}.

management_events() ->
    [
        <<"management.request">>,
        <<"authorization.denied">>,
        <<"audit.intent">>,
        <<"audit.outcome">>,
        <<"audit.reconciled">>
    ].

screening_event_privacy_and_fields_test() ->
    Secret = <<"synthetic-sensitive-avp-value">>,
    lists:foreach(
        fun({Name, Fields, Expected}) ->
            {ok, _} = necto_log_events_compat:lookup(Name),
            Event = necto_core_log:event(Name, Fields#{
                packet => Secret,
                payload => Secret,
                session_id => Secret,
                destination_realm => Secret,
                reason_detail => Secret,
                peer_id => <<"peer-a">>,
                peer_origin_host => <<"peer.example.net">>
            }),
            ?assertEqual(nomatch, binary:match(term_to_binary(Event), Secret)),
            ?assertEqual(<<"peer-a">>, maps:get(id, maps:get(peer, Event))),
            ?assertEqual(<<"peer.example.net">>, maps:get(origin_host, maps:get(peer, Event))),
            Details = maps:get(details, Event),
            maps:foreach(
                fun(Key, Value) -> ?assertEqual(Value, maps:get(Key, Details)) end, Expected
            )
        end,
        [
            {<<"diameter.screening.rejected">>,
                #{
                    partner_id => <<"partner-a">>,
                    screening_rule => origin_realm,
                    screening_action => answer
                },
                #{
                    partner_id => <<"partner-a">>,
                    screening_rule => origin_realm,
                    screening_action => answer
                }},
            {<<"diameter.screening.spoofed">>,
                #{partner_id => <<"partner-a">>, screening_rule => origin_realm}, #{
                    partner_id => <<"partner-a">>, screening_rule => origin_realm
                }},
            {<<"diameter.validation.failed">>,
                #{validation_stage => request, avp_code => 1405, avp_vendor_id => 10415}, #{
                    validation_stage => request, avp_code => 1405, avp_vendor_id => 10415
                }},
            {<<"diameter.validation.tolerated">>,
                #{validation_stage => request, avp_code => 1405, avp_vendor_id => 10415}, #{
                    validation_stage => request, avp_code => 1405, avp_vendor_id => 10415
                }},
            {<<"diameter.policy.modified">>,
                #{
                    partner_id => <<"partner-a">>,
                    rule_index => 1,
                    avp_code => 1405,
                    avp_vendor_id => 10415
                },
                #{
                    partner_id => <<"partner-a">>,
                    rule_index => 1,
                    avp_code => 1405,
                    avp_vendor_id => 10415
                }}
        ]
    ),
    ?assertEqual(debug, necto_log_events_compat:level(<<"diameter.policy.modified">>, #{})),
    Invalid = necto_core_log:event(<<"diameter.validation.failed">>, #{
        validation_stage => Secret, avp_code => Secret, avp_vendor_id => -1, result_code => Secret
    }),
    ?assertEqual(nomatch, binary:match(term_to_binary(Invalid), Secret)),
    ?assertEqual(#{}, maps:get(details, Invalid)),
    lists:foreach(
        fun({Name, Fields}) ->
            Event = necto_core_log:event(Name, Fields),
            ?assertEqual(nomatch, binary:match(term_to_binary(Event), Secret)),
            ?assertEqual(#{}, maps:get(details, Event))
        end,
        [
            {<<"diameter.screening.rejected">>, #{
                screening_rule => Secret, screening_action => Secret
            }},
            {<<"diameter.policy.modified">>, #{
                rule_index => Secret, avp_code => -1, avp_vendor_id => 16#100000000
            }}
        ]
    ).

sctp_parameter_event_contract_test() ->
    Params = necto_diameter_sctp_params:default(),
    Fields = Params#{sctp_parameter_set => <<"default">>, path_count => 2},
    lists:foreach(
        fun(Name) ->
            {ok, Definition} = necto_log_events_compat:lookup(Name),
            ?assertEqual(
                lists:sort(maps:keys(Fields)),
                lists:sort([Key || {Key, _} <- maps:get(fields, Definition)])
            ),
            Event = necto_core_log:event(Name, Fields),
            ?assertEqual(Fields, maps:get(details, Event))
        end,
        [<<"diameter.sctp.association_up">>, <<"diameter.sctp.parameters_inconsistent">>]
    ),
    ?assertEqual(warning, necto_log_events_compat:level(<<"diameter.sctp.association_down">>, #{})).

configuration_event_fields_and_outcomes_test() ->
    with_capture(fun() ->
        lists:foreach(
            fun({Name, Fields}) ->
                {ok, Definition} = necto_log_events_compat:lookup(Name),
                Defined = [Field || {Field, _} <- maps:get(fields, Definition)],
                ?assertEqual([], maps:keys(Fields) -- Defined),
                ok = necto_core_log:emit(Name, Fields),
                {Event, _} = receive_log_event(Name),
                maps:foreach(
                    fun(Field, Value) ->
                        ?assertEqual(json_value(Value), event_field(Field, Event))
                    end,
                    Fields
                )
            end,
            configuration_events()
        ),
        lists:foreach(
            fun(Outcome) ->
                ok = necto_core_log:emit(<<"config.apply_failed">>, #{
                    version => 2,
                    phase => warm,
                    reason => transport_start_failed,
                    outcome => Outcome
                }),
                {Event, _} = receive_log_event(<<"config.apply_failed">>),
                ?assertEqual(atom_to_binary(Outcome), event_field(outcome, Event))
            end,
            [rolled_back, restoration_failed]
        ),
        ?assertEqual(
            error,
            necto_log_events_compat:level(<<"config.apply_failed">>, #{outcome => restoration_failed})
        )
    end).

configuration_events_retain_only_valid_local_identities_test() ->
    with_capture(fun() ->
        lists:foreach(
            fun({Name, Fields}) ->
                ok = necto_core_log:emit(Name, Fields#{
                    origin_host => <<"dra.example.net">>, origin_realm => <<"example.net">>
                }),
                {Event, _} = receive_log_event(Name),
                ?assertEqual(<<"dra.example.net">>, event_field(origin_host, Event)),
                ?assertEqual(<<"example.net">>, event_field(origin_realm, Event)),
                lists:foreach(
                    fun(Invalid) ->
                        ok = necto_core_log:emit(Name, Fields#{
                            origin_host => Invalid, origin_realm => Invalid
                        }),
                        {Rejected, _} = receive_log_event(Name),
                        ?assertEqual(null, event_field(origin_host, Rejected)),
                        ?assertEqual(null, event_field(origin_realm, Rejected))
                    end,
                    [<<"secret/path">>, <<255>>, binary:copy(<<"a">>, 256), #{secret => true}, null]
                )
            end,
            configuration_events()
        )
    end).

required_lifecycle_event_contract_test() ->
    Expected = [
        {<<"node.starting">>, [phase, outcome]},
        {<<"node.ready">>, [phase, outcome]},
        {<<"node.shutdown_started">>, [phase, outcome]},
        {<<"node.peer_disconnect_sent">>, [phase, outcome, disconnect_cause]},
        {<<"node.drain_completed">>, [phase, outcome]},
        {<<"node.backup_created">>, [phase, outcome]},
        {<<"node.restore_completed">>, [phase, outcome]},
        {<<"node.upgrade_started">>, [phase, outcome, from_version, to_version]},
        {<<"node.upgrade_completed">>, [phase, outcome, from_version, to_version]},
        {<<"node.rollback_performed">>, [phase, outcome, from_version, to_version]}
    ],
    ?assertEqual(
        Expected,
        [
            {Name, [Field || {Field, _Meaning} <- maps:get(fields, Definition)]}
         || {Name, Definition} <- [
                {Name, lookup_event(Name)}
             || {Name, _Fields} <- Expected
            ]
        ]
    ),
    ?assertEqual(info, necto_log_events_compat:level(<<"node.drain_completed">>, #{outcome => drained})),
    ?assertEqual(
        warning,
        necto_log_events_compat:level(<<"node.drain_completed">>, #{outcome => deadline_expired})
    ),
    ?assertEqual(
        error,
        necto_log_events_compat:level(<<"node.drain_completed">>, #{outcome => disconnect_failed})
    ),
    ?assertEqual(
        info,
        necto_log_events_compat:level(<<"node.upgrade_completed">>, #{outcome => succeeded})
    ),
    ?assertEqual(
        error,
        necto_log_events_compat:level(<<"node.rollback_performed">>, #{outcome => failed})
    ).

lifecycle_event_values_are_bounded_test() ->
    Cases = [
        {<<"node.starting">>, #{phase => starting, outcome => started}},
        {<<"node.ready">>, #{phase => ready, outcome => ready}},
        {<<"node.shutdown_started">>, #{phase => quiescing, outcome => started}},
        {<<"node.peer_disconnect_sent">>, #{
            phase => disconnecting, outcome => sent, disconnect_cause => 2
        }},
        {<<"node.drain_completed">>, #{phase => complete, outcome => drained}},
        {<<"node.backup_created">>, #{phase => backup, outcome => created}},
        {<<"node.restore_completed">>, #{phase => restore, outcome => committed}},
        {<<"node.upgrade_started">>, #{
            phase => upgrade,
            outcome => started,
            from_version => <<"0.1.0">>,
            to_version => <<"0.2.0">>
        }},
        {<<"node.upgrade_completed">>, #{
            phase => upgrade,
            outcome => succeeded,
            from_version => <<"0.1.0">>,
            to_version => <<"0.2.0">>
        }},
        {<<"node.rollback_performed">>, #{
            phase => rollback,
            outcome => succeeded,
            from_version => <<"0.2.0">>,
            to_version => <<"0.1.0">>
        }}
    ],
    with_capture(fun() ->
        lists:foreach(
            fun({Name, Fields}) ->
                ok = necto_core_log:emit(Name, Fields),
                {Event, _Bytes} = receive_log_event(Name),
                maps:foreach(
                    fun(Field, Value) ->
                        ?assertEqual(json_value(Value), event_field(Field, Event))
                    end,
                    Fields
                )
            end,
            Cases
        ),
        Marker = <<"unbounded-lifecycle-value-secret-payload">>,
        ok = necto_core_log:emit(<<"node.starting">>, #{phase => Marker, outcome => Marker}),
        {Event, Bytes} = receive_log_event(<<"node.starting">>),
        ?assertEqual(nomatch, binary:match(Bytes, Marker)),
        Details = maps:get(<<"details">>, Event),
        ?assertEqual(false, maps:is_key(<<"phase">>, Details)),
        ?assertEqual(false, maps:is_key(<<"outcome">>, Details)),
        ok = necto_core_log:emit(<<"node.drain_completed">>, #{
            phase => complete,
            outcome => unexpected
        }),
        {DrainEvent, DrainBytes} = receive_log_event(<<"node.drain_completed">>),
        ?assertEqual(nomatch, binary:match(DrainBytes, atom_to_binary(unexpected))),
        ?assertEqual(<<"complete">>, event_field(phase, DrainEvent)),
        ?assertEqual(
            false,
            maps:is_key(<<"outcome">>, maps:get(<<"details">>, DrainEvent))
        ),
        ok = necto_core_log:emit(<<"node.peer_disconnect_sent">>, #{
            phase => disconnecting,
            outcome => sent,
            disconnect_cause => 3
        }),
        {PeerEvent, _PeerBytes} = receive_log_event(<<"node.peer_disconnect_sent">>),
        ?assertEqual(null, event_field(disconnect_cause, PeerEvent))
    end).

lookup_event(Name) ->
    {ok, Definition} = necto_log_events_compat:lookup(Name),
    Definition.

configuration_events_reject_unbounded_fields_test() ->
    Marker = <<"synthetic-config-raw-path-document-value-exception">>,
    Probes = [
        #{path => Marker},
        #{reason => Marker},
        #{reason_detail => {badmatch, Marker}},
        #{field => Marker, setting => Marker},
        #{phase => Marker, outcome => Marker},
        #{version => Marker, previous_version => Marker, rollback_source => Marker},
        #{changes => #{<<"unexpected">> => Marker}},
        #{reasons => [#{field => Marker, reason => Marker, value => Marker}]},
        #{candidate => Marker, document => Marker, exception => {error, Marker, []}},
        #{packet => Marker, payload => Marker, authentication_material => Marker}
    ],
    with_capture(fun() ->
        lists:foreach(
            fun({Name, Fields}) ->
                lists:foreach(
                    fun(Probe) ->
                        ok = necto_core_log:emit(Name, maps:merge(Fields, Probe)),
                        {_Event, Bytes} = receive_log_event(Name),
                        ?assertEqual(nomatch, binary:match(Bytes, Marker), {Name, maps:keys(Probe)})
                    end,
                    Probes
                )
            end,
            configuration_events()
        )
    end).

with_capture(Fun) ->
    OldPrimary = logger:get_primary_config(),
    ok = logger:set_primary_config(level, all),
    try
        ok = logger:add_handler(opendsc_event_contract, opendsc_capture_handler, #{
            level => all, config => #{owner => self()}
        }),
        try
            Fun()
        after
            ok = logger:remove_handler(opendsc_event_contract)
        end
    after
        ok = logger:set_primary_config(level, maps:get(level, OldPrimary))
    end.

configuration_events() ->
    [
        {<<"config.applied">>, #{
            previous_version => 1,
            version => 2,
            changes => #{
                peers_added => 1,
                peers_removed => 0,
                peers_changed => 0,
                routes_added => 1,
                routes_removed => 0,
                routes_changed => 0
            },
            persisted => false,
            rollback_source => 1
        }},
        {<<"config.rejected">>, #{
            version => 2,
            phase => validating,
            reasons => [#{field => routes, index => 1, reason => unknown_peer}]
        }},
        {<<"config.apply_failed">>, #{
            version => 2, phase => warm, reason => transport_start_failed, outcome => rolled_back
        }},
        {<<"config.persisted">>, #{version => 2}},
        {<<"config.persistence_failed">>, #{version => 2, reason => eacces, pending => true}},
        {<<"config.loaded_last_known_good">>, #{version => 2, reason => invalid_json}},
        {<<"config.migrated">>, #{
            version => 2, source_schema_version => 1, target_schema_version => 2
        }}
    ].

event_field(reason, Event) ->
    maps:get(<<"category">>, maps:get(<<"reason">>, Event));
event_field(Field, Event) ->
    lists:foldl(
        fun(Key, Object) -> maps:get(Key, Object) end,
        Event,
        binary:split(necto_log_events_compat:field_path(Field), <<".">>, [global])
    ).

json_value(Value) when is_boolean(Value) -> Value;
json_value(Value) when is_atom(Value) -> atom_to_binary(Value);
json_value(Value) when is_map(Value) ->
    maps:from_list([{atom_to_binary(Key), json_value(Item)} || {Key, Item} <- maps:to_list(Value)]);
json_value(Value) when is_list(Value) -> [json_value(Item) || Item <- Value];
json_value(Value) ->
    Value.

receive_log_event(Name) ->
    receive_log_event(Name, erlang:monotonic_time(millisecond) + 1000).

receive_log_event(Name, Deadline) ->
    Remaining = max(0, Deadline - erlang:monotonic_time(millisecond)),
    receive
        {json_log, Bytes} ->
            Event = json:decode(Bytes),
            case maps:get(<<"event">>, Event) of
                Name -> {Event, Bytes};
                _ -> receive_log_event(Name, Deadline)
            end
    after Remaining ->
        error({missing_event, Name})
    end.

expected_events() ->
    [
        <<"topology.identity_hidden">>,
        <<"topology.pseudonym_resolved">>,
        <<"topology.pseudonym_unresolvable">>,
        <<"topology.key_rotated">>,
        <<"alarm.acknowledged">>,
        <<"alarm.changed">>,
        <<"alarm.cleared">>,
        <<"alarm.disabled">>,
        <<"alarm.disk_sampler.error">>,
        <<"alarm.disk_sampler.request_rejected">>,
        <<"alarm.raised">>,
        <<"backend.answered">>,
        <<"backend.deadline_exceeded">>,
        <<"backend.duplicate.evicted">>,
        <<"backend.duplicate.joined">>,
        <<"backend.duplicate.replayed">>,
        <<"backend.duplicate.store_full">>,
        <<"backend.failed">>,
        <<"backend.request.delivered">>,
        <<"backend.request.sent">>,
        <<"capture.deleted">>,
        <<"capture.started">>,
        <<"capture.stopped">>,
        <<"config.bootstrap_invalid">>,
        <<"config.applied">>,
        <<"config.rejected">>,
        <<"config.apply_failed">>,
        <<"config.persisted">>,
        <<"config.persistence_failed">>,
        <<"config.loaded_last_known_good">>,
        <<"config.migrated">>,
        <<"config.peer_invalid">>,
        <<"config.diameter_file_invalid">>,
        <<"config.diameter_file_read_failed">>,
        <<"config.peers_loaded">>,
        <<"config.sctp_parameter_set_invalid">>,
        <<"config.snapshot_invalid">>,
        <<"node.starting">>,
        <<"node.ready">>,
        <<"node.shutdown_started">>,
        <<"node.peer_disconnect_sent">>,
        <<"node.drain_completed">>,
        <<"node.backup_created">>,
        <<"node.restore_completed">>,
        <<"node.upgrade_started">>,
        <<"node.upgrade_completed">>,
        <<"node.rollback_performed">>,
        <<"diameter.sctp.association_up">>,
        <<"diameter.sctp.association_down">>,
        <<"diameter.sctp.path_down">>,
        <<"diameter.sctp.path_up">>,
        <<"diameter.sctp.path_ignored">>,
        <<"diameter.sctp.parameters_inconsistent">>,
        <<"config.route_invalid">>,
        <<"config.routes_loaded">>,
        <<"diameter.integration.error">>,
        <<"diameter.peer.admission_rejected">>,
        <<"diameter.peer.capx_timeout">>,
        <<"diameter.peer.connect_failed">>,
        <<"diameter.peer.connecting">>,
        <<"diameter.peer.down">>,
        <<"diameter.peer.dpa_timeout">>,
        <<"diameter.peer.dpr_received">>,
        <<"diameter.peer.dpr_sent">>,
        <<"diameter.peer.reconnect_scheduled">>,
        <<"diameter.peer.up">>,
        <<"diameter.peer.watchdog">>,
        <<"diameter.realm.unreachable">>,
        <<"diameter.request.invalid">>,
        <<"diameter.request.rejected">>,
        <<"diameter.screening.rejected">>,
        <<"diameter.screening.spoofed">>,
        <<"diameter.validation.failed">>,
        <<"diameter.validation.tolerated">>,
        <<"diameter.policy.modified">>,
        <<"diameter.routing.failover">>,
        <<"diameter.routing.forwarded">>,
        <<"diameter.routing.rejected">>,
        <<"diameter.routing.selected">>
        | management_events()
    ] ++
        [
            <<"overload_report_received">>,
            <<"overload_report_sent">>,
            <<"abatement_applied">>,
            <<"abatement_ended">>
        ].

source_event_names() ->
    Sources = filelib:fold_files(
        "src",
        ".*\\.erl$",
        true,
        fun(Path, Acc) -> [Path | Acc] end,
        []
    ),
    lists:usort(
        lists:append([
            source_event_names(Contents)
         || Path <- Sources,
            {ok, Contents} <- [file:read_file(Path)]
        ])
    ).

source_event_names(Contents) ->
    case
        re:run(
            Contents,
            <<"<<\"((?:(?:alarm|backend|capture|config|diameter|node|management|authorization|audit|topology)\\.[a-zA-Z0-9_.]+)|overload_report_received|overload_report_sent|abatement_applied|abatement_ended)\">>">>,
            [global, {capture, [1], binary}]
        )
    of
        {match, Matches} -> [Name || [Name] <- Matches];
        nomatch -> []
    end.

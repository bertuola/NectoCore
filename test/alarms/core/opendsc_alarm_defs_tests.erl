-module(opendsc_alarm_defs_tests).
-include_lib("eunit/include/eunit.hrl").

catalogue_covers_alarm_definitions_test() ->
    Catalogue = necto_alarm_defs_compat:catalogue(),
    ?assertEqual(
        [
            backend_failing,
            capabilities_exchange_failed,
            configuration_last_known_good,
            configuration_persistence_failed,
            disk_almost_full,
            duplicate_peer_connection,
            local_overload,
            memory_high,
            peer_down,
            peer_overloaded,
            pseudonym_resolution_failing,
            realm_unreachable,
            sctp_parameters_inconsistent,
            sctp_path_down
        ],
        lists:sort([maps:get(type, Entry) || Entry <- Catalogue])
    ),
    lists:foreach(
        fun(Entry) ->
            Type = maps:get(type, Entry),
            {ok, Definition} = necto_alarm_defs_compat:lookup(Type),
            ?assertEqual(maps:get(severity, Definition), maps:get(severity, Entry)),
            lists:foreach(
                fun(Key) ->
                    Value = maps:get(Key, Entry),
                    ?assert(is_binary(Value) andalso byte_size(Value) > 0)
                end,
                [object, raised_when, cleared_when, operator_action]
            )
        end,
        Catalogue
    ).

overload_alarms_are_major_and_scoped_test() ->
    ?assertMatch({ok, #{severity := major}}, necto_alarm_defs_compat:lookup(peer_overloaded)),
    ?assertMatch({ok, #{severity := major}}, necto_alarm_defs_compat:lookup(local_overload)),
    ?assert(necto_alarm_defs_compat:valid(peer_overloaded, {peer, <<"peer-1">>}, major)),
    ?assertNot(necto_alarm_defs_compat:valid(peer_overloaded, {node, node()}, major)),
    ?assert(necto_alarm_defs_compat:valid(local_overload, {node, node()}, major)),
    ?assertNot(necto_alarm_defs_compat:valid(local_overload, {node, not_this_node}, major)),
    ?assertNot(necto_alarm_defs_compat:valid(local_overload, {peer, <<"peer-1">>}, major)).

configuration_alarms_are_major_node_conditions_test() ->
    lists:foreach(
        fun(Type) ->
            ?assertMatch({ok, #{severity := major}}, necto_alarm_defs_compat:lookup(Type)),
            ?assert(necto_alarm_defs_compat:valid(Type, {node, node()}, major)),
            ?assertNot(necto_alarm_defs_compat:valid(Type, {peer, <<"synthetic">>}, major)),
            ?assertNot(necto_alarm_defs_compat:valid(Type, {disk, <<"/synthetic">>}, major)),
            ?assertNot(necto_alarm_defs_compat:valid(Type, {node, not_this_node}, major))
        end,
        configuration_alarm_types()
    ).

configuration_alarm_transitions_are_logged_test() ->
    lists:foreach(
        fun(Type) ->
            {ok, Definition} = necto_alarm_defs_compat:lookup(Type),
            lists:foreach(
                fun({Transition, EventName}) ->
                    Record = #{
                        transition => Transition,
                        transition_id => <<1:128>>,
                        alarm => Definition#{
                            key => {Type, {node, node()}},
                            acknowledged => false,
                            operator => <<"synthetic-private-config-operator">>
                        }
                    },
                    Parent = self(),
                    ok = necto_alarm_log:replay(Record, fun(Bytes) ->
                        Parent ! {configuration_transition, iolist_to_binary(Bytes)},
                        ok
                    end),
                    receive
                        {configuration_transition, Bytes} ->
                            Event = json:decode(Bytes),
                            ?assertEqual(EventName, maps:get(<<"event">>, Event)),
                            Details = maps:get(<<"details">>, Event),
                            ?assertEqual(atom_to_binary(Type), maps:get(<<"alarm_type">>, Details)),
                            ?assertEqual(<<"major">>, maps:get(<<"alarm_severity">>, Details)),
                            ?assertEqual(<<"node">>, maps:get(<<"alarm_object_kind">>, Details)),
                            ?assertEqual(
                                nomatch,
                                binary:match(Bytes, <<"synthetic-private-config-operator">>)
                            )
                    after 1000 -> error({configuration_alarm_transition_missing, Type, Transition})
                    end
                end,
                [
                    {raised, <<"alarm.raised">>},
                    {changed, <<"alarm.changed">>},
                    {acknowledged, <<"alarm.acknowledged">>},
                    {cleared, <<"alarm.cleared">>}
                ]
            )
        end,
        configuration_alarm_types()
    ).

configuration_alarm_details_remain_bounded_test() ->
    ?assert(necto_alarm_defs_compat:valid_details(#{reason => persistence_failed})),
    ?assert(necto_alarm_defs_compat:valid_details(#{reason => primary_unusable})),
    ?assertNot(necto_alarm_defs_compat:valid_details(#{reason => <<"/synthetic/private/path">>})),
    ?assertNot(
        necto_alarm_defs_compat:valid_details(#{reason => {error, <<"/synthetic/private/path">>}})
    ),
    ?assertNot(necto_alarm_defs_compat:valid_details(#{reason => persistence_failed, version => 1})).

configuration_alarm_types() ->
    [configuration_persistence_failed, configuration_last_known_good].

details_validation_rejects_unregistered_shapes_test() ->
    ?assert(necto_alarm_defs_compat:valid_details(#{})),
    ?assert(necto_alarm_defs_compat:valid_details(#{reason => watchdog_timeout})),
    ?assertNot(necto_alarm_defs_compat:valid_details(not_a_map)),
    ?assertNot(necto_alarm_defs_compat:valid_details(#{reason => unregistered_reason})),
    ?assertNot(necto_alarm_defs_compat:valid_details(#{reason => watchdog_timeout, extra => true})).

backend_failing_alarm_is_major_and_backend_scoped_test() ->
    ?assertMatch({ok, #{severity := major}}, necto_alarm_defs_compat:lookup(backend_failing)),
    ?assert(necto_alarm_defs_compat:valid(backend_failing, {backend, <<"test-hss">>}, major)),
    ?assertNot(necto_alarm_defs_compat:valid(backend_failing, {node, node()}, major)),
    ?assert(necto_alarm_defs_compat:valid_details(#{reason => backend_failures})).

backend_alarm_transitions_are_logged_without_payload_test() ->
    {ok, Definition} = necto_alarm_defs_compat:lookup(backend_failing),
    Record = #{
        transition => raised,
        transition_id => <<1:128>>,
        alarm => maps:merge(Definition, #{
            key => {backend_failing, {backend, <<"test-hss">>}},
            acknowledged => false,
            severity => major
        })
    },
    Parent = self(),
    ok = necto_alarm_log:replay(Record, fun(Bytes) ->
        Parent ! {backend_alarm_transition, iolist_to_binary(Bytes)},
        ok
    end),
    receive
        {backend_alarm_transition, Bytes} ->
            Event = json:decode(Bytes),
            ?assertEqual(<<"alarm.raised">>, maps:get(<<"event">>, Event)),
            Details = maps:get(<<"details">>, Event),
            ?assertEqual(<<"backend_failing">>, maps:get(<<"alarm_type">>, Details)),
            ?assertEqual(<<"backend">>, maps:get(<<"alarm_object_kind">>, Details)),
            ?assertEqual(<<"test-hss">>, maps:get(<<"alarm_object_id">>, Details)),
            ?assertEqual(nomatch, binary:match(Bytes, <<"subscriber-secret">>))
    after 1000 ->
        error(backend_alarm_transition_missing)
    end.

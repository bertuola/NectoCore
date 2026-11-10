-module(opendsc_alarm_defs_tests).
-include_lib("eunit/include/eunit.hrl").

catalogue_covers_alarm_definitions_test() ->
    Catalogue = opendsc_alarm_defs:catalogue(),
    ?assertEqual(
        [
            capabilities_exchange_failed,
            disk_almost_full,
            duplicate_peer_connection,
            memory_high,
            peer_down,
            realm_unreachable,
            sctp_parameters_inconsistent,
            sctp_path_down
        ],
        lists:sort([maps:get(type, Entry) || Entry <- Catalogue])
    ),
    lists:foreach(
        fun(Entry) ->
            Type = maps:get(type, Entry),
            {ok, Definition} = opendsc_alarm_defs:lookup(Type),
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

details_validation_rejects_unregistered_shapes_test() ->
    ?assert(opendsc_alarm_defs:valid_details(#{})),
    ?assert(opendsc_alarm_defs:valid_details(#{reason => watchdog_timeout})),
    ?assertNot(opendsc_alarm_defs:valid_details(not_a_map)),
    ?assertNot(opendsc_alarm_defs:valid_details(#{reason => unregistered_reason})),
    ?assertNot(opendsc_alarm_defs:valid_details(#{reason => watchdog_timeout, extra => true})).

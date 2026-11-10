-module(opendsc_events_tests).
-include_lib("eunit/include/eunit.hrl").

event_registry_contract_test_() ->
    {timeout, 30, fun event_registry_contract/0}.

event_registry_contract() ->
    Definitions = opendsc_log_events:events(),
    Names = [maps:get(name, Definition) || Definition <- Definitions],
    AllowedFields = opendsc_log_events:allowed_fields(),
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
                opendsc_log_events:lookup(maps:get(name, Definition))
            )
        end,
        Definitions
    ),
    ?assertEqual(error, opendsc_log_events:lookup(<<"unknown.synthetic">>)),
    ?assertEqual(
        lists:sort(source_event_names()),
        lists:sort(Names)
    ),
    ?assertEqual(
        opendsc_log_events:common_fields(),
        [Field || {Field, _Meaning} <- opendsc_log_events:common_field_definitions()]
    ),
    ?assert(
        lists:all(
            fun({_Field, Meaning}) -> is_binary(Meaning) andalso byte_size(Meaning) > 0 end,
            opendsc_log_events:common_field_definitions()
        )
    ),
    ?assert(
        lists:all(
            fun({Field, _Path, _Meaning, Sensitivity}) ->
                opendsc_log_events:sensitivity(Field) =:= Sensitivity
            end,
            opendsc_log_events:field_definitions()
        )
    ),
    ?assertEqual(
        [info, warning, warning, warning],
        [
            opendsc_log_events:level(<<"diameter.peer.watchdog">>, #{new_state => State})
         || State <- [okay, suspect, down, reopened]
        ]
    ),
    ?assertEqual(info, opendsc_log_events:level(<<"unknown.synthetic">>, #{})).

event_preservation_and_privacy_test() ->
    OldPrimary = logger:get_primary_config(),
    ok = logger:set_primary_config(level, all),
    ok = logger:add_handler(opendsc_event_contract, opendsc_capture_handler, #{
        level => all,
        config => #{owner => self()}
    }),
    Secret = <<"synthetic-secret-IMSI">>,
    try
        lists:foreach(
            fun(Definition) ->
                Name = maps:get(name, Definition),
                ok = opendsc_log:emit(
                    Name,
                    #{reason => tested, packet => Secret, session_id => Secret}
                ),
                {_Event, Bytes} = receive_log_event(Name),
                ?assertEqual(
                    nomatch,
                    binary:match(Bytes, Secret)
                )
            end,
            opendsc_log_events:events()
        ),
        ?assertEqual(
            info,
            opendsc_log_events:level(<<"diameter.peer.watchdog">>, #{new_state => okay})
        ),
        ?assertEqual(
            warning,
            opendsc_log_events:level(<<"diameter.peer.watchdog">>, #{new_state => suspect})
        )
    after
        ok = logger:remove_handler(opendsc_event_contract),
        ok = logger:set_primary_config(level, maps:get(level, OldPrimary))
    end.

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
        <<"alarm.acknowledged">>,
        <<"alarm.changed">>,
        <<"alarm.cleared">>,
        <<"alarm.disabled">>,
        <<"alarm.raised">>,
        <<"config.bootstrap_invalid">>,
        <<"config.peer_invalid">>,
        <<"config.peers_file_invalid">>,
        <<"config.peers_file_missing">>,
        <<"config.peers_file_read_failed">>,
        <<"config.peers_loaded">>,
        <<"config.sctp_parameter_set_invalid">>,
        <<"diameter.sctp.association_up">>,
        <<"diameter.sctp.association_down">>,
        <<"diameter.sctp.path_down">>,
        <<"diameter.sctp.path_up">>,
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
        <<"diameter.routing.failover">>,
        <<"diameter.routing.forwarded">>,
        <<"diameter.routing.rejected">>,
        <<"diameter.routing.selected">>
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
            <<"<<\"((?:alarm|config|diameter)\\.[a-zA-Z0-9_.]+)\">>">>,
            [global, {capture, [1], binary}]
        )
    of
        {match, Matches} -> [Name || [Name] <- Matches];
        nomatch -> []
    end.

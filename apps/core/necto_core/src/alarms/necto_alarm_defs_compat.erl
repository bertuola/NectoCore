-module(necto_alarm_defs_compat).
-behaviour(necto_alarm_defs).
-moduledoc """
Platform-owned alarm definitions and generated legacy catalogue views.
Runtime alarm validation uses the registered catalogue rather than these
compatibility views.

## Configuration

| Parameter | Source | Default | Effect |
| --- | --- | --- | --- |
| catalogue_compat | necto_core application environment | opendsc_catalogue_compat | Selects the legacy catalogue snapshot module |
""".
-export([definitions/0, catalogue/0, lookup/1, valid/3, valid_details/1]).

-doc "Return the ordered merged alarm catalogue with conditions and actions. Introduced in 0.1.0.".
-spec catalogue() -> [map()].
catalogue() ->
    [
        maps:with(
            [
                type,
                severity,
                event_type,
                probable_cause,
                specific_problem,
                object,
                raised_when,
                cleared_when,
                operator_action
            ],
            Alarm
        )
     || Alarm <- alarms()
    ].

-doc "Look up a supported alarm definition. Introduced in 0.1.0.".
-spec lookup(atom()) -> {ok, map()} | error.
lookup(Type) ->
    case find_alarm(Type) of
        {ok, Alarm} ->
            {ok, maps:with([severity, event_type, probable_cause, specific_problem], Alarm)};
        error ->
            error
    end.

-doc "Check a registered alarm type, managed object and severity. Introduced in 0.1.0.".
-spec valid(term(), term(), term()) -> boolean().
valid(Type, Object, Severity) ->
    case find_alarm(Type) of
        {ok, #{object_rule := Rule}} ->
            lists:member(Severity, [critical, major, minor, warning]) andalso
                valid_object(Rule, Object);
        error ->
            false
    end.

valid_object(#{kind := node, local_node := true}, {node, Node}) ->
    Node =:= node();
valid_object(#{kind := Kind, min_bytes := Min, max_bytes := Max} = Rule, {Kind, Value}) when
    is_binary(Value)
->
    byte_size(Value) >= Min andalso byte_size(Value) =< Max andalso
        (not maps:get(utf8, Rule, false) orelse is_list(unicode:characters_to_list(Value)));
valid_object(_, _) ->
    false.

-doc "Check optional alarm details against the legacy bounded reason categories. Introduced in 0.1.0.".
-spec valid_details(term()) -> boolean().
valid_details(Details) when is_map(Details), map_size(Details) =:= 0 -> true;
valid_details(#{reason := Reason} = Details) when map_size(Details) =:= 1 ->
    [#{detail_rule := #{reason := Allowed}} | _] = alarms(),
    lists:member(Reason, Allowed);
valid_details(_) ->
    false.

alarms() ->
    Compat = necto_manifest_provider:provider(
        necto_core, <<"catalogue_compat">>, catalogue_compat, opendsc_catalogue_compat
    ),
    maps:get(alarms, Compat:snapshot()).

find_alarm(Type) ->
    case [Alarm || #{type := T} = Alarm <- alarms(), T =:= Type] of
        [Alarm] -> {ok, Alarm};
        [] -> error
    end.

-doc "Return the owner-local alarm definitions and validation rules. Introduced in 0.1.0. Unreleased P1 addition.".
-spec definitions() -> [map()].
definitions() ->
    [Alarm#{detail_rule => detail_rule()} || Alarm <- provider_alarms()].

provider_alarms() ->
    [
        #{
            type => memory_high,
            raised_when => <<"os_mon reports high system memory">>,
            cleared_when =>
                <<"A valid measurement is at or below the memory clear threshold">>,
            legacy_order => 9,
            object_rule => #{kind => node, local_node => true},
            raise_condition => <<"os_mon reports high system memory">>,
            clear_condition =>
                <<"A valid measurement is at or below the memory clear threshold">>,
            object => <<"Local node">>,
            operator_action => <<"Investigate memory pressure">>,
            event_type => environmentalAlarm,
            probable_cause => memory_high,
            severity => major,
            specific_problem => <<"Memory high">>
        },
        #{
            type => disk_almost_full,
            raised_when => <<"os_mon reports a nearly full disk">>,
            cleared_when =>
                <<"A valid measurement is at or below the disk clear threshold">>,
            legacy_order => 10,
            object_rule =>
                #{utf8 => true, kind => disk, min_bytes => 1, max_bytes => 4096},
            raise_condition => <<"os_mon reports a nearly full disk">>,
            clear_condition =>
                <<"A valid measurement is at or below the disk clear threshold">>,
            object => <<"Local mount">>,
            operator_action => <<"Free space on the affected mount">>,
            event_type => environmentalAlarm,
            probable_cause => disk_almost_full,
            severity => major,
            specific_problem => <<"Disk almost full">>
        },
        #{
            type => configuration_persistence_failed,
            raised_when =>
                <<"A required active-configuration or recovery artifact remains pending after persistence failure">>,
            cleared_when =>
                <<"Every required pending artifact is durably published">>,
            legacy_order => 13,
            object_rule => #{kind => node, local_node => true},
            raise_condition =>
                <<"A required active-configuration or recovery artifact remains pending after persistence failure">>,
            clear_condition =>
                <<"Every required pending artifact is durably published">>,
            object => <<"Local node">>,
            operator_action =>
                <<"Restore private storage access and verify the persistence obligation is resolved">>,
            event_type => processingErrorAlarm,
            probable_cause => configuration_persistence_failed,
            severity => major,
            specific_problem => <<"Configuration persistence obligation pending">>
        },
        #{
            type => configuration_last_known_good,
            raised_when =>
                <<"Startup selected the standalone last-known-good configuration because the primary source was unusable">>,
            cleared_when =>
                <<"A subsequent successful startup selected a valid primary configuration">>,
            legacy_order => 14,
            object_rule => #{kind => node, local_node => true},
            raise_condition =>
                <<"Startup selected the standalone last-known-good configuration because the primary source was unusable">>,
            clear_condition =>
                <<"A subsequent successful startup selected a valid primary configuration">>,
            object => <<"Local node">>,
            operator_action =>
                <<"Repair and validate the primary configuration, then restart the service">>,
            event_type => processingErrorAlarm,
            probable_cause => configuration_last_known_good,
            severity => major,
            specific_problem => <<"Last-known-good configuration selected">>
        }
    ].

detail_rule() ->
    #{
        reason => [
            watchdog_timeout,
            connection_closed,
            capabilities_timeout,
            capabilities_rejected,
            no_common_application,
            duplicate_connection,
            resource_high,
            sctp_path_down,
            sctp_parameters_inconsistent,
            persistence_failed,
            primary_unusable,
            backend_failures,
            pseudonym_resolution_failures
        ]
    }.

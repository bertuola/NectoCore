-module(opendsc_alarm_defs).
-moduledoc <<
    "Definitions and validation for the initial OpenDSC alarm types.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration.\n"
>>.
-export([catalogue/0, lookup/1, valid/3, valid_details/1]).

-doc "Return the initial alarm catalogue with conditions and operator actions. Introduced in F5 (unreleased).".
-spec catalogue() -> [map()].
catalogue() ->
    [
        catalogue_entry(
            pseudonym_resolution_failing,
            <<"Configured roaming partner">>,
            <<"Unresolvable pseudonyms exceed the configured rolling threshold">>,
            <<"Unresolvable pseudonyms fall below the configured clear threshold">>,
            <<"Inspect key and mapping availability, then restore or rotate safely">>
        ),
        catalogue_entry(
            peer_down,
            <<"Configured peer">>,
            <<"Down beyond startup grace and raise debounce">>,
            <<"Up beyond stable-up debounce">>,
            <<"Investigate connectivity and peer health">>
        ),
        catalogue_entry(
            peer_overloaded,
            <<"Configured peer">>,
            <<"At least one authorized overload condition is active for the peer">>,
            <<"All overload conditions for the peer have ended">>,
            <<"Investigate the reporting peer and affected routes">>
        ),
        catalogue_entry(
            local_overload,
            <<"Local node">>,
            <<"Local in-flight request pressure reaches the configured high watermark">>,
            <<"Local pressure reaches the clear watermark or local reporting is disabled">>,
            <<"Investigate local traffic and capacity">>
        ),
        catalogue_entry(
            realm_unreachable,
            <<"Configured realm">>,
            <<"No usable route beyond startup grace and raise debounce">>,
            <<"A route is usable beyond stable-up debounce">>,
            <<"Restore the configured route peer">>
        ),
        catalogue_entry(
            capabilities_exchange_failed,
            <<"Configured peer">>,
            <<"Identifiable exchange rejection, timeout or no common application">>,
            <<"A successful exchange with the configured peer">>,
            <<"Inspect peer configuration and capabilities">>
        ),
        catalogue_entry(
            backend_failing,
            <<"Configured backend">>,
            <<"At least five backend failures or timeouts in a rolling 60-second window">>,
            <<"Fewer than two backend failures or timeouts in a rolling 60-second window">>,
            <<"Inspect backend availability and callback latency">>
        ),
        catalogue_entry(
            duplicate_peer_connection,
            <<"Configured inbound peer">>,
            <<"A duplicate inbound connection is rejected">>,
            <<"No further duplicate rejection during the quiet interval">>,
            <<"Investigate duplicate peer initiators">>
        ),
        catalogue_entry(
            memory_high,
            <<"Local node">>,
            <<"os_mon reports high system memory">>,
            <<"A valid measurement is at or below the memory clear threshold">>,
            <<"Investigate memory pressure">>
        ),
        catalogue_entry(
            disk_almost_full,
            <<"Local mount">>,
            <<"os_mon reports a nearly full disk">>,
            <<"A valid measurement is at or below the disk clear threshold">>,
            <<"Free space on the affected mount">>
        ),
        catalogue_entry(
            sctp_path_down,
            <<"Configured peer and remote SCTP address">>,
            <<"An SCTP path of a live association is inactive, including at connect time">>,
            <<"The path becomes active or its association closes">>,
            <<"Check the network path to the remote address">>
        ),
        catalogue_entry(
            sctp_parameters_inconsistent,
            <<"Configured SCTP peer">>,
            <<"Association maximum retransmissions exceed the sum of the path maximum retransmissions">>,
            <<"The parameter set is corrected and the peer restarted">>,
            <<"Correct the SCTP parameter set">>
        ),
        catalogue_entry(
            configuration_persistence_failed,
            <<"Local node">>,
            <<"A required active-configuration or recovery artifact remains pending after persistence failure">>,
            <<"Every required pending artifact is durably published">>,
            <<"Restore private storage access and verify the persistence obligation is resolved">>
        ),
        catalogue_entry(
            configuration_last_known_good,
            <<"Local node">>,
            <<"Startup selected the standalone last-known-good configuration because the primary source was unusable">>,
            <<"A subsequent successful startup selected a valid primary configuration">>,
            <<"Repair and validate the primary configuration, then restart the service">>
        )
    ].

catalogue_entry(Type, Object, RaisedWhen, ClearedWhen, OperatorAction) ->
    {ok, Definition} = lookup(Type),
    Definition#{
        type => Type,
        object => Object,
        raised_when => RaisedWhen,
        cleared_when => ClearedWhen,
        operator_action => OperatorAction
    }.

-doc "Look up a supported alarm definition, returning error for an unknown type. Introduced in F5 (unreleased).".
-spec lookup(atom()) -> {ok, map()} | error.
lookup(pseudonym_resolution_failing) ->
    definition(
        major,
        processingErrorAlarm,
        pseudonym_resolution_failure,
        <<"Pseudonym resolution failing">>
    );
lookup(peer_down) ->
    definition(major, communicationsAlarm, peer_unavailable, <<"Peer down">>);
lookup(peer_overloaded) ->
    definition(major, communicationsAlarm, peer_overloaded, <<"Peer overloaded">>);
lookup(local_overload) ->
    definition(major, processingErrorAlarm, local_overload, <<"Local overload">>);
lookup(realm_unreachable) ->
    definition(critical, communicationsAlarm, realm_unreachable, <<"Realm unreachable">>);
lookup(capabilities_exchange_failed) ->
    definition(
        major, communicationsAlarm, capabilities_failure, <<"Capabilities exchange failed">>
    );
lookup(backend_failing) ->
    definition(major, processingErrorAlarm, backend_failure, <<"Backend failing">>);
lookup(duplicate_peer_connection) ->
    definition(minor, communicationsAlarm, duplicate_connection, <<"Duplicate peer connection">>);
lookup(sctp_path_down) ->
    definition(minor, communicationsAlarm, sctp_path_down, <<"SCTP path down">>);
lookup(sctp_parameters_inconsistent) ->
    definition(
        warning,
        processingErrorAlarm,
        sctp_parameters_inconsistent,
        <<"SCTP parameters inconsistent">>
    );
lookup(memory_high) ->
    definition(major, environmentalAlarm, memory_high, <<"Memory high">>);
lookup(disk_almost_full) ->
    definition(major, environmentalAlarm, disk_almost_full, <<"Disk almost full">>);
lookup(configuration_persistence_failed) ->
    definition(
        major,
        processingErrorAlarm,
        configuration_persistence_failed,
        <<"Configuration persistence obligation pending">>
    );
lookup(configuration_last_known_good) ->
    definition(
        major,
        processingErrorAlarm,
        configuration_last_known_good,
        <<"Last-known-good configuration selected">>
    );
lookup(_) ->
    error.

definition(Severity, EventType, Cause, Problem) ->
    {ok, #{
        severity => Severity,
        event_type => EventType,
        probable_cause => Cause,
        specific_problem => Problem
    }}.

-doc "Check the supported alarm type, bounded managed object and severity. Introduced in F5 (unreleased).".
-spec valid(term(), term(), term()) -> boolean().
valid(Type, Object, Severity) ->
    SeverityValid = lists:member(Severity, [critical, major, minor, warning]),
    SeverityValid andalso valid_object(Type, Object) andalso lookup(Type) =/= error.

valid_object(pseudonym_resolution_failing, {partner, Id}) ->
    bounded_binary(Id, 255);
valid_object(Type, {peer, Id}) when
    Type =:= peer_down;
    Type =:= peer_overloaded;
    Type =:= capabilities_exchange_failed;
    Type =:= duplicate_peer_connection;
    Type =:= sctp_path_down;
    Type =:= sctp_parameters_inconsistent
->
    bounded_binary(Id, 255);
valid_object(backend_failing, {backend, Id}) ->
    bounded_binary(Id, 255);
valid_object(realm_unreachable, {realm, Realm}) ->
    bounded_binary(Realm, 255);
valid_object(memory_high, {node, Node}) ->
    Node =:= node();
valid_object(local_overload, {node, Node}) ->
    Node =:= node();
valid_object(configuration_persistence_failed, {node, Node}) ->
    Node =:= node();
valid_object(configuration_last_known_good, {node, Node}) ->
    Node =:= node();
valid_object(disk_almost_full, {disk, Mount}) ->
    bounded_binary(Mount, 4096) andalso
        is_list(unicode:characters_to_list(Mount));
valid_object(_, _) ->
    false.

bounded_binary(Value, Max) ->
    is_binary(Value) andalso byte_size(Value) > 0 andalso byte_size(Value) =< Max.

-doc "Check that optional alarm details contain only a bounded reason category. Introduced in F5 (unreleased).".
-spec valid_details(term()) -> boolean().
valid_details(Details) when is_map(Details), map_size(Details) =:= 0 -> true;
valid_details(#{reason := Reason} = Details) when map_size(Details) =:= 1 ->
    lists:member(Reason, [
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
    ]);
valid_details(_) ->
    false.

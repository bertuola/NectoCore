-module(opendsc_diameter_alarms).
-moduledoc "Diameter-owned alarm definitions.".
-behaviour(nexgen_alarm_defs).
-export([definitions/0]).

-doc "Return the owner-local alarm definitions and validation rules. Introduced in 0.1.0. Unreleased P1 addition.".
-spec definitions() -> [map()].
definitions() ->
    [Alarm#{detail_rule => detail_rule()} || Alarm <- provider_alarms()].

provider_alarms() ->
    [
        #{
            type => pseudonym_resolution_failing,
            raised_when =>
                <<"Unresolvable pseudonyms exceed the configured rolling threshold">>,
            cleared_when =>
                <<"Unresolvable pseudonyms fall below the configured clear threshold">>,
            legacy_order => 1,
            object_rule => #{kind => partner, min_bytes => 1, max_bytes => 255},
            raise_condition =>
                <<"Unresolvable pseudonyms exceed the configured rolling threshold">>,
            clear_condition =>
                <<"Unresolvable pseudonyms fall below the configured clear threshold">>,
            object => <<"Configured roaming partner">>,
            operator_action =>
                <<"Inspect key and mapping availability, then restore or rotate safely">>,
            event_type => processingErrorAlarm,
            probable_cause => pseudonym_resolution_failure,
            severity => major,
            specific_problem => <<"Pseudonym resolution failing">>
        },
        #{
            type => peer_down,
            raised_when => <<"Down beyond startup grace and raise debounce">>,
            cleared_when => <<"Up beyond stable-up debounce">>,
            legacy_order => 2,
            object_rule => #{kind => peer, min_bytes => 1, max_bytes => 255},
            raise_condition => <<"Down beyond startup grace and raise debounce">>,
            clear_condition => <<"Up beyond stable-up debounce">>,
            object => <<"Configured peer">>,
            operator_action => <<"Investigate connectivity and peer health">>,
            event_type => communicationsAlarm,
            probable_cause => peer_unavailable,
            severity => major,
            specific_problem => <<"Peer down">>
        },
        #{
            type => peer_overloaded,
            raised_when =>
                <<"At least one authorized overload condition is active for the peer">>,
            cleared_when => <<"All overload conditions for the peer have ended">>,
            legacy_order => 3,
            object_rule => #{kind => peer, min_bytes => 1, max_bytes => 255},
            raise_condition =>
                <<"At least one authorized overload condition is active for the peer">>,
            clear_condition =>
                <<"All overload conditions for the peer have ended">>,
            object => <<"Configured peer">>,
            operator_action =>
                <<"Investigate the reporting peer and affected routes">>,
            event_type => communicationsAlarm,
            probable_cause => peer_overloaded,
            severity => major,
            specific_problem => <<"Peer overloaded">>
        },
        #{
            type => local_overload,
            raised_when =>
                <<"Local in-flight request pressure reaches the configured high watermark">>,
            cleared_when =>
                <<"Local pressure reaches the clear watermark or local reporting is disabled">>,
            legacy_order => 4,
            object_rule => #{kind => node, local_node => true},
            raise_condition =>
                <<"Local in-flight request pressure reaches the configured high watermark">>,
            clear_condition =>
                <<"Local pressure reaches the clear watermark or local reporting is disabled">>,
            object => <<"Local node">>,
            operator_action => <<"Investigate local traffic and capacity">>,
            event_type => processingErrorAlarm,
            probable_cause => local_overload,
            severity => major,
            specific_problem => <<"Local overload">>
        },
        #{
            type => realm_unreachable,
            raised_when =>
                <<"No usable route beyond startup grace and raise debounce">>,
            cleared_when => <<"A route is usable beyond stable-up debounce">>,
            legacy_order => 5,
            object_rule => #{kind => realm, min_bytes => 1, max_bytes => 255},
            raise_condition =>
                <<"No usable route beyond startup grace and raise debounce">>,
            clear_condition => <<"A route is usable beyond stable-up debounce">>,
            object => <<"Configured realm">>,
            operator_action => <<"Restore the configured route peer">>,
            event_type => communicationsAlarm,
            probable_cause => realm_unreachable,
            severity => critical,
            specific_problem => <<"Realm unreachable">>
        },
        #{
            type => capabilities_exchange_failed,
            raised_when =>
                <<"Identifiable exchange rejection, timeout or no common application">>,
            cleared_when => <<"A successful exchange with the configured peer">>,
            legacy_order => 6,
            object_rule => #{kind => peer, min_bytes => 1, max_bytes => 255},
            raise_condition =>
                <<"Identifiable exchange rejection, timeout or no common application">>,
            clear_condition => <<"A successful exchange with the configured peer">>,
            object => <<"Configured peer">>,
            operator_action => <<"Inspect peer configuration and capabilities">>,
            event_type => communicationsAlarm,
            probable_cause => capabilities_failure,
            severity => major,
            specific_problem => <<"Capabilities exchange failed">>
        },
        #{
            type => backend_failing,
            raised_when =>
                <<"At least five backend failures or timeouts in a rolling 60-second window">>,
            cleared_when =>
                <<"Fewer than two backend failures or timeouts in a rolling 60-second window">>,
            legacy_order => 7,
            object_rule => #{kind => backend, min_bytes => 1, max_bytes => 255},
            raise_condition =>
                <<"At least five backend failures or timeouts in a rolling 60-second window">>,
            clear_condition =>
                <<"Fewer than two backend failures or timeouts in a rolling 60-second window">>,
            object => <<"Configured backend">>,
            operator_action =>
                <<"Inspect backend availability and callback latency">>,
            event_type => processingErrorAlarm,
            probable_cause => backend_failure,
            severity => major,
            specific_problem => <<"Backend failing">>
        },
        #{
            type => duplicate_peer_connection,
            raised_when => <<"A duplicate inbound connection is rejected">>,
            cleared_when =>
                <<"No further duplicate rejection during the quiet interval">>,
            legacy_order => 8,
            object_rule => #{kind => peer, min_bytes => 1, max_bytes => 255},
            raise_condition => <<"A duplicate inbound connection is rejected">>,
            clear_condition =>
                <<"No further duplicate rejection during the quiet interval">>,
            object => <<"Configured inbound peer">>,
            operator_action => <<"Investigate duplicate peer initiators">>,
            event_type => communicationsAlarm,
            probable_cause => duplicate_connection,
            severity => minor,
            specific_problem => <<"Duplicate peer connection">>
        },
        #{
            type => sctp_path_down,
            raised_when =>
                <<"An SCTP path of a live association is inactive, including at connect time">>,
            cleared_when => <<"The path becomes active or its association closes">>,
            legacy_order => 11,
            object_rule => #{kind => peer, min_bytes => 1, max_bytes => 255},
            raise_condition =>
                <<"An SCTP path of a live association is inactive, including at connect time">>,
            clear_condition =>
                <<"The path becomes active or its association closes">>,
            object => <<"Configured peer and remote SCTP address">>,
            operator_action => <<"Check the network path to the remote address">>,
            event_type => communicationsAlarm,
            probable_cause => sctp_path_down,
            severity => minor,
            specific_problem => <<"SCTP path down">>
        },
        #{
            type => sctp_parameters_inconsistent,
            raised_when =>
                <<"Association maximum retransmissions exceed the sum of the path maximum retransmissions">>,
            cleared_when =>
                <<"The parameter set is corrected and the peer restarted">>,
            legacy_order => 12,
            object_rule => #{kind => peer, min_bytes => 1, max_bytes => 255},
            raise_condition =>
                <<"Association maximum retransmissions exceed the sum of the path maximum retransmissions">>,
            clear_condition =>
                <<"The parameter set is corrected and the peer restarted">>,
            object => <<"Configured SCTP peer">>,
            operator_action => <<"Correct the SCTP parameter set">>,
            event_type => processingErrorAlarm,
            probable_cause => sctp_parameters_inconsistent,
            severity => warning,
            specific_problem => <<"SCTP parameters inconsistent">>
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

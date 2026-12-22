-module(opendsc_doic_events_tests).
-include_lib("eunit/include/eunit.hrl").

overload_events_preserve_context_without_payload_test() ->
    Secret = <<"synthetic-subscriber-and-avp-secret">>,
    Fields = #{
        origin_host => <<"dra.example.net">>,
        origin_realm => <<"example.net">>,
        peer_id => <<"peer-1">>,
        peer_origin_host => <<"peer.example.net">>,
        peer_origin_realm => <<"example.net">>,
        identity_source => cea,
        role => connect,
        transport_protocol => tcp,
        local_address => {127, 0, 0, 1},
        local_port => 3868,
        remote_address => {127, 0, 0, 2},
        remote_port => 3868,
        application_id => 16777251,
        reason => Secret,
        sequence => 123456789012345,
        reduction => Secret,
        oc_value => Secret,
        payload => Secret,
        imsi => Secret
    },
    lists:foreach(
        fun(Name) ->
            ?assertMatch({ok, _}, necto_log_events_compat:lookup(Name)),
            Event = necto_core_log:event(Name, Fields),
            ?assertMatch(#{origin_host := <<"dra.example.net">>}, maps:get(local, Event)),
            ?assertMatch(
                #{
                    id := <<"peer-1">>,
                    origin_host := <<"peer.example.net">>,
                    origin_realm := <<"example.net">>,
                    identity_source := cea,
                    role := connect
                },
                maps:get(peer, Event)
            ),
            ?assertMatch(
                #{
                    protocol := tcp,
                    local_address := <<"127.0.0.1">>,
                    local_port := 3868,
                    remote_address := <<"127.0.0.2">>,
                    remote_port := 3868
                },
                maps:get(transport, Event)
            ),
            ?assertEqual(16777251, maps:get(application_id, maps:get(msg, Event))),
            ?assertNot(maps:is_key(sequence, maps:get(details, Event))),
            ?assertEqual(nomatch, binary:match(term_to_binary(Event), Secret)),
            Malformed = necto_core_log:event(Name, Fields#{
                identity_source => Secret, role => Secret, direction => Secret
            }),
            ?assertEqual(nomatch, binary:match(term_to_binary(Malformed), Secret))
        end,
        [
            <<"overload_report_received">>,
            <<"overload_report_sent">>,
            <<"abatement_applied">>,
            <<"abatement_ended">>
        ]
    ).

overload_events_preserve_connection_roles_test() ->
    lists:foreach(
        fun(Role) ->
            Event = necto_core_log:event(<<"abatement_applied">>, #{role => Role}),
            ?assertEqual(Role, maps:get(role, maps:get(peer, Event)))
        end,
        [initiator, responder]
    ).

-module(opendsc_diameter_cb_tests).
-include_lib("eunit/include/eunit.hrl").

enabled_topology_policy_fails_closed_without_key_ring_test() ->
    with_key_ring(undefined, fun() ->
        ?assertEqual(
            {error, key_ring_unavailable},
            opendsc_diameter_cb:test_topology_policy(
                #{},
                <<"partner-a">>,
                egress,
                operational_policy(true)
            )
        )
    end).

disabled_topology_policy_does_not_require_key_ring_test() ->
    with_key_ring(undefined, fun() ->
        Packet = #{origin_host => <<"internal.example">>},
        ?assertEqual(
            {ok, Packet},
            opendsc_diameter_cb:test_topology_policy(
                Packet,
                <<"partner-a">>,
                egress,
                operational_policy(false)
            )
        )
    end).

unresolvable_correlated_answer_maps_to_3002_test() ->
    ?assertEqual(
        3002,
        opendsc_diameter_cb:test_forward_failure_code(unresolvable_pseudonym)
    ).

operational_policy(Enabled) ->
    #{
        topology_hiding => #{
            retention_days => 30,
            partners => #{
                <<"partner-a">> => #{
                    partner_facing_realm => <<"partner.example">>,
                    applications => #{
                        16777251 => #{egress => Enabled}
                    }
                }
            }
        }
    }.

with_key_ring(Ring, Fun) ->
    Key = {opendsc, pseudonym_key_ring},
    Previous = persistent_term:get(Key, undefined),
    case Ring of
        undefined -> persistent_term:erase(Key);
        _ -> persistent_term:put(Key, Ring)
    end,
    try
        Fun()
    after
        case Previous of
            undefined -> persistent_term:erase(Key);
            _ -> persistent_term:put(Key, Previous)
        end
    end.

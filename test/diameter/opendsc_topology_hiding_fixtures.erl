-module(opendsc_topology_hiding_fixtures).
-moduledoc "Test-only fixtures for F14 synthetic topology-hiding flows.".

-export([
    partner/0,
    second_partner/0,
    internal_host/0,
    second_internal_host/0,
    realm/0,
    key/0,
    key_ring/1,
    policy/0
]).

partner() -> <<"partner-a">>.
second_partner() -> <<"partner-b">>.
internal_host() -> <<"mme.internal.example">>.
second_internal_host() -> <<"mme2.internal.example">>.
realm() -> <<"partner.example">>.
key() -> crypto:strong_rand_bytes(32).

key_ring(ActiveId) ->
    #{active_key_id => ActiveId, keys => #{ActiveId => key()}}.

policy() ->
    #{
        partner_id => partner(),
        partner_facing_realm => realm(),
        retention_days => 30,
        max_host_retention_days => 7,
        raise_count => 5,
        clear_count => 2,
        window_seconds => 60,
        applications => #{16777251 => #{ingress => true, egress => true}}
    }.

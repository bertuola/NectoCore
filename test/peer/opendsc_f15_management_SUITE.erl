-module(opendsc_f15_management_SUITE).
-include_lib("common_test/include/ct.hrl").
-export([
    all/0,
    groups/0,
    init_per_group/2,
    end_per_group/2,
    init_per_testcase/2,
    end_per_testcase/2,
    management_peer_views/1
]).

all() ->
    [management_peer_views, {group, ipv6_lifecycle}].

groups() ->
    [{ipv6_lifecycle, [], [management_peer_views]}].

init_per_group(ipv6_lifecycle, Config) ->
    opendsc_peer_SUITE:init_per_group(ipv6_lifecycle, Config).

end_per_group(Name, Config) ->
    opendsc_peer_SUITE:end_per_group(Name, Config).

init_per_testcase(Case, Config) ->
    opendsc_peer_SUITE:init_per_testcase(Case, Config).

end_per_testcase(Case, Config) ->
    opendsc_peer_SUITE:end_per_testcase(Case, Config).

management_peer_views(Config) ->
    opendsc_peer_SUITE:management_peer_views(Config).

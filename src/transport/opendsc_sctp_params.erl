-module(opendsc_sctp_params).
-moduledoc """
SCTP parameter sets: built-in default, validation, consistency rule, mapping to
`gen_sctp`/`inet` socket options and the runtime availability probe.

A set is a map with the keys `heartbeat_ms`, `path_max_retrans`,
`assoc_max_retrans`, `rto_initial_ms`, `rto_min_ms`, `rto_max_ms` and
`sack_delay_ms`. The built-in `default` set uses the RFC 9260 recommended
values except `assoc_max_retrans`, which is deliberately 5 so the
consistency rule (association retransmissions must not exceed path
retransmissions multiplied by the number of paths) holds for single- and
dual-homed peers.

Every explicitly set `diameter_sctp` / `gen_sctp` option is listed by
`socket_options/2` and documented in `docs/configuration.md`.

## Configuration

This module reads no configuration.
""".

-include_lib("kernel/include/inet_sctp.hrl").

-export([default/0, validate/1, consistent/2, socket_options/2, available/0]).
-ifdef(TEST).
-export([test_availability/1]).
-define(TEST_AVAILABILITY_KEY, {?MODULE, test_availability}).
-endif.
-export_type([params/0]).

-doc "Validated SCTP parameter set with every timer and retransmission bound resolved.".
-type params() :: #{
    heartbeat_ms := 1..3600000,
    path_max_retrans := 1..20,
    assoc_max_retrans := 1..40,
    rto_initial_ms := pos_integer(),
    rto_min_ms := pos_integer(),
    rto_max_ms := pos_integer(),
    sack_delay_ms := 1..500
}.

-doc "Return the built-in `default` parameter set. Introduced in 0.1.0.".
-spec default() -> params().
default() ->
    #{
        heartbeat_ms => 30000,
        path_max_retrans => 5,
        assoc_max_retrans => 5,
        rto_initial_ms => 3000,
        rto_min_ms => 1000,
        rto_max_ms => 60000,
        sack_delay_ms => 200
    }.

-doc "Validate a decoded JSON parameter set, filling omitted keys from the default set. Returns the first invalid key and reason otherwise. Introduced in 0.1.0.".
-spec validate(term()) -> {ok, params()} | {error, {binary(), atom()}}.
validate(Set) when is_map(Set) ->
    Keys = [
        {<<"heartbeat_ms">>, heartbeat_ms, 1, 3600000},
        {<<"path_max_retrans">>, path_max_retrans, 1, 20},
        {<<"assoc_max_retrans">>, assoc_max_retrans, 1, 40},
        {<<"rto_initial_ms">>, rto_initial_ms, 1, 3600000},
        {<<"rto_min_ms">>, rto_min_ms, 1, 3600000},
        {<<"rto_max_ms">>, rto_max_ms, 1, 3600000},
        {<<"sack_delay_ms">>, sack_delay_ms, 1, 500}
    ],
    case maps:keys(Set) -- [K || {K, _, _, _} <- Keys] of
        [Unknown | _] ->
            {error, {Unknown, unknown_parameter}};
        [] ->
            fold(Keys, Set, default())
    end;
validate(_) ->
    {error, {<<"sctp_parameter_sets">>, invalid_set}}.

fold([], _, Acc) ->
    #{rto_min_ms := Min, rto_initial_ms := Init, rto_max_ms := Max} = Acc,
    case Min =< Init andalso Init =< Max of
        true -> {ok, Acc};
        false -> {error, {<<"rto_initial_ms">>, rto_order}}
    end;
fold([{Name, Key, Lo, Hi} | Rest], Set, Acc) ->
    case maps:find(Name, Set) of
        error ->
            fold(Rest, Set, Acc);
        {ok, V} when is_integer(V), V >= Lo, V =< Hi ->
            fold(Rest, Set, Acc#{Key := V});
        {ok, _} ->
            {error, {Name, invalid_integer}}
    end.

-doc "True when association max retransmissions do not exceed path max retransmissions multiplied by the path count. Introduced in 0.1.0.".
-spec consistent(params(), 1..2) -> boolean().
consistent(#{assoc_max_retrans := A, path_max_retrans := P}, Paths) ->
    A =< P * Paths.

-doc "Return the explicit `diameter_sctp` transport options for a parameter set and the bound device (`undefined` for none). Introduced in 0.1.0.".
-spec socket_options(params(), binary() | undefined) -> list().
socket_options(Params, Device) ->
    #{
        heartbeat_ms := HB,
        path_max_retrans := PMR,
        assoc_max_retrans := AMR,
        rto_initial_ms := Init,
        rto_min_ms := Min,
        rto_max_ms := Max,
        sack_delay_ms := Sack
    } = Params,
    [
        {unordered, true},
        {sctp_rtoinfo, #sctp_rtoinfo{initial = Init, max = Max, min = Min}},
        {sctp_associnfo, #sctp_assocparams{asocmaxrxt = AMR}},
        {sctp_peer_addr_params, #sctp_paddrparams{
            address = {{0, 0, 0, 0}, 0}, hbinterval = HB, pathmaxrxt = PMR, sackdelay = Sack,
            flags = [hb_enable, sackdelay_enable]
        }}
    ] ++ [{bind_to_device, Device} || is_binary(Device)].

-doc "Probe whether the host and OTP build provide SCTP. Introduced in 0.1.0.".
-spec available() -> boolean().
-ifdef(TEST).
available() ->
    case persistent_term:get(?TEST_AVAILABILITY_KEY, undefined) of
        undefined -> probe();
        Available -> Available
    end.

-doc "Test-build-only: force or restore the SCTP availability probe. Introduced in 0.1.0. Unreleased F10 addition.".
-spec test_availability(boolean() | undefined) -> ok.
test_availability(undefined) ->
    _ = persistent_term:erase(?TEST_AVAILABILITY_KEY),
    ok;
test_availability(Available) when is_boolean(Available) ->
    persistent_term:put(?TEST_AVAILABILITY_KEY, Available).
-else.
available() ->
    probe().
-endif.

probe() ->
    case gen_sctp:open() of
        {ok, S} ->
            _ = gen_sctp:close(S),
            true;
        {error, _} ->
            false
    end.

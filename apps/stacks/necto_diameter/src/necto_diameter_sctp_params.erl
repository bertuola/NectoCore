-module(necto_diameter_sctp_params).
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
`socket_options/2` and documented in `docs/installation.md`.

Before any availability probe or transport startup, the running OTP release
and native version metadata must identify the exact 29.1.2 pin. This includes
the SCTP ERROR/ABORT parsing fix from OTP 29.0.2; build-time checks alone do
not establish the running patch.

## Configuration

This module reads no configuration.
""".

-include_lib("kernel/include/inet_sctp.hrl").

-export([
    default/0,
    validate/1,
    consistent/2,
    socket_options/2,
    available/0,
    availability/0,
    runtime_eligible/0,
    event_fields/3
]).
-ifdef(TEST).
-export([test_availability/1, test_runtime/1, runtime_eligible/2]).
-define(TEST_AVAILABILITY_KEY, {?MODULE, test_availability}).
-define(TEST_RUNTIME_KEY, {?MODULE, test_runtime}).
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

-doc "Return the resolved SCTP parameter metadata for an allowlisted association or consistency event. Introduced in 0.1.0.".
-spec event_fields(params(), binary(), 1..2) -> map().
event_fields(Params, Name, Paths) ->
    Params#{sctp_parameter_set => Name, path_count => Paths}.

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
            address = {{0, 0, 0, 0}, 0},
            hbinterval = HB,
            pathmaxrxt = PMR,
            sackdelay = Sack,
            flags = [hb_enable, sackdelay_enable]
        }}
    ] ++ [{bind_to_device, Device} || is_binary(Device)].

-doc "True when the running OTP patch is pinned and the host provides SCTP. Introduced in 0.1.0.".
-spec available() -> boolean().
available() ->
    availability() =:= ok.

-doc "Check runtime provenance before probing SCTP, returning an explicit prerequisite error. Introduced in 0.1.0.".
-spec availability() -> ok | {error, sctp_requires_otp_29_1_2 | sctp_unavailable}.
availability() ->
    case runtime_eligible() of
        ok -> availability_probe();
        {error, _} = Error -> Error
    end.

-doc "Verify the running OTP release and native patch metadata against the exact 29.1.2 pin before SCTP startup. Introduced in 0.1.0.".
-spec runtime_eligible() -> ok | {error, sctp_requires_otp_29_1_2}.
runtime_eligible() ->
    {Release, Version} = runtime_metadata(),
    runtime_eligible(Release, Version).

-ifdef(TEST).
-doc "Test-build-only: check supplied runtime provenance without running another OTP installation. Introduced in 0.1.0.".
-endif.
-spec runtime_eligible(term(), term()) -> ok | {error, sctp_requires_otp_29_1_2}.
runtime_eligible("29", {ok, Version}) when is_binary(Version), byte_size(Version) =< 32 ->
    case string:trim(binary_to_list(Version)) of
        "29.1.2" -> ok;
        _ -> {error, sctp_requires_otp_29_1_2}
    end;
runtime_eligible(_, _) ->
    {error, sctp_requires_otp_29_1_2}.

native_runtime_metadata() ->
    Root = code:root_dir(),
    Native = filename:join([Root, "releases", "29", "OTP_VERSION"]),
    Version =
        case file:read_file(Native) of
            {error, enoent} -> file:read_file(filename:join([Root, "config", "otp-version"]));
            Result -> Result
        end,
    {erlang:system_info(otp_release), Version}.

-ifdef(TEST).
runtime_metadata() ->
    case persistent_term:get(?TEST_RUNTIME_KEY, undefined) of
        undefined -> native_runtime_metadata();
        Metadata -> Metadata
    end.

availability_probe() ->
    case persistent_term:get(?TEST_AVAILABILITY_KEY, undefined) of
        undefined -> probe();
        true -> ok;
        false -> {error, sctp_unavailable}
    end.

-doc "Test-build-only: override or restore runtime provenance; socket overrides cannot bypass this check. Introduced in 0.1.0.".
-spec test_runtime({string(), {ok, binary()} | {error, atom()}} | undefined) -> ok.
test_runtime(undefined) ->
    _ = persistent_term:erase(?TEST_RUNTIME_KEY),
    ok;
test_runtime({Release, Version}) ->
    persistent_term:put(?TEST_RUNTIME_KEY, {Release, Version}).

-doc "Test-build-only: force or restore the SCTP availability probe. Introduced in 0.1.0. Unreleased F10 addition.".
-spec test_availability(boolean() | undefined) -> ok.
test_availability(undefined) ->
    _ = persistent_term:erase(?TEST_AVAILABILITY_KEY),
    ok;
test_availability(Available) when is_boolean(Available) ->
    persistent_term:put(?TEST_AVAILABILITY_KEY, Available).
-else.
runtime_metadata() ->
    native_runtime_metadata().

availability_probe() ->
    probe().
-endif.

probe() ->
    case gen_sctp:open() of
        {ok, S} ->
            _ = gen_sctp:close(S),
            ok;
        {error, _} ->
            {error, sctp_unavailable}
    end.

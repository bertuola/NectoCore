-module(opendsc_screening).
-moduledoc """
Pure partner screening over a validated, request-local configuration snapshot.
Realm permissions are case-insensitive exact matches; the ingress realm is
also the anti-spoofing check. No message payload or peer state is retained.

## Configuration

This module reads no configuration. Callers supply validated policy data.
""".

-export([compile/1, compile_partners/1, check/5]).
-export_type([policy/0, peer_policies/0, decision/0]).

-type action() :: discard | {answer, 3000..3999 | 5000..5999}.
-type value_set() :: #{term() => true}.
-doc "Immutable partner permission sets and configured rejection action.".
-type policy() :: #{
    id := binary(),
    inbound_origin_realms := value_set(),
    outbound_destination_realms := value_set(),
    applications := value_set(),
    commands := value_set(),
    on_reject := action(),
    remove_avps := [map()],
    origin_node_types := #{binary() => mme | sgsn | combined}
}.
-doc "Immutable association of configured peer IDs to partner policies.".
-type peer_policies() :: #{binary() => policy()}.
-doc "A screening result with a bounded rule category and no request values.".
-type decision() ::
    allow
    | {deny, missing_policy | origin_realm | destination_realm | application | command, action()}.

-doc """
Compile a schema-validated partner into immutable membership sets. Missing
allowlists are empty and never grant access. The caller must validate partner
association, identity syntax and Result-Code semantics before publication.
Introduced in 0.1.0. Unreleased F12 addition.
""".
-spec compile(map()) -> policy().
compile(#{id := Id, on_reject := Reject} = Partner) when is_binary(Id), byte_size(Id) > 0 ->
    #{
        id => Id,
        inbound_origin_realms => realms(maps:get(inbound_origin_realms, Partner, [])),
        outbound_destination_realms => realms(maps:get(outbound_destination_realms, Partner, [])),
        applications => integers(maps:get(applications, Partner, []), 16#FFFFFFFF),
        commands => integers(maps:get(commands, Partner, []), 16#FFFFFF),
        on_reject => action(Reject),
        remove_avps => maps:get(remove_avps, Partner, []),
        origin_node_types => maps:from_list([
            {opendsc_routing:identity_key(Host), Type}
         || #{origin_host := Host, node_type := Type} <- maps:get(origin_node_types, Partner, [])
        ])
    }.

-doc """
Compile validated partners into a peer-indexed policy map. Duplicate partner
IDs or peer associations are rejected rather than overwritten. The caller
must validate references and Result-Code semantics before publication.
Introduced in 0.1.0. Unreleased F12 addition.
""".
-spec compile_partners([map()]) ->
    {ok, peer_policies()} | {error, duplicate_partner | duplicate_peer}.
compile_partners(Partners) when is_list(Partners) ->
    compile_partners(Partners, #{}, #{}).

compile_partners([], _, Index) ->
    {ok, Index};
compile_partners([#{id := Id, peer_ids := Peers} = Partner | Rest], Seen, Index) when
    is_binary(Id), byte_size(Id) > 0, is_list(Peers)
->
    case maps:is_key(Id, Seen) of
        true ->
            {error, duplicate_partner};
        false ->
            case index_peers(Peers, compile(Partner), Index) of
                {ok, Next} -> compile_partners(Rest, Seen#{Id => true}, Next);
                {error, duplicate_peer} = Error -> Error
            end
    end.

index_peers([], _, Index) ->
    {ok, Index};
index_peers([Id | Rest], Policy, Index) when is_binary(Id), byte_size(Id) > 0 ->
    case maps:is_key(Id, Index) of
        true -> {error, duplicate_peer};
        false -> index_peers(Rest, Policy, Index#{Id => Policy})
    end.

-doc """
Check the inbound origin realm or outbound destination realm, application
and command against one compiled partner policy. An absent policy denies
with 5003; the caller forms an answer only when the protocol permits it.
Introduced in 0.1.0. Unreleased F12 addition.
""".
-spec check(inbound | outbound, binary(), 0..16#FFFFFFFF, 0..16#FFFFFF, policy() | undefined) ->
    decision().
check(Direction, Realm, App, Command, Policy) when
    (Direction =:= inbound orelse Direction =:= outbound),
    is_binary(Realm),
    byte_size(Realm) > 0,
    is_integer(App, 0, 16#FFFFFFFF),
    is_integer(Command, 0, 16#FFFFFF)
->
    check_policy(Direction, opendsc_routing:identity_key(Realm), App, Command, Policy).

check_policy(_, _, _, _, undefined) ->
    {deny, missing_policy, {answer, 5003}};
check_policy(Direction, Realm, App, Command, #{
    inbound_origin_realms := Origins,
    outbound_destination_realms := Destinations,
    applications := Applications,
    commands := Commands,
    on_reject := Action
}) ->
    {Rule, Realms} =
        case Direction of
            inbound -> {origin_realm, Origins};
            outbound -> {destination_realm, Destinations}
        end,
    case
        {maps:is_key(Realm, Realms), maps:is_key(App, Applications), maps:is_key(Command, Commands)}
    of
        {false, _, _} -> {deny, Rule, Action};
        {true, false, _} -> {deny, application, Action};
        {true, true, false} -> {deny, command, Action};
        {true, true, true} -> allow
    end.

realms(Realms) when is_list(Realms) ->
    maps:from_keys([realm(Realm) || Realm <- Realms], true).

realm(Realm) when is_binary(Realm), byte_size(Realm) > 0 ->
    opendsc_routing:identity_key(Realm).

integers(Values, Max) when is_list(Values) ->
    maps:from_keys([integer(Value, Max) || Value <- Values], true).

integer(Value, Max) when is_integer(Value, 0, Max) ->
    Value.

action(#{action := discard}) ->
    discard;
action(#{action := answer, result_code := Code}) when
    is_integer(Code, 3000, 3999); is_integer(Code, 5000, 5999)
->
    {answer, Code}.

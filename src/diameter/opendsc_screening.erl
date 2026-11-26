-module(opendsc_screening).
-moduledoc """
Pure partner screening over a validated, request-local configuration snapshot.
Realm permissions are case-insensitive exact matches; the ingress realm is
also the anti-spoofing check. No message payload or peer state is retained.
Named command permissions use an Application-Id/code pair; legacy numeric
commands retain their code-only scope.

## Configuration

This module reads no configuration. Callers supply validated policy data and,
for the empty-partner default, one configured peers/routes generation.
Connection initiation does not constrain which peers can be route targets.

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
| --- | --- | --- | --- | --- | --- | --- |
| peers[].id | peer_file | Nonempty UTF-8 string | required | At most 4096 bytes without NUL; unique within the file; duplicates and unknown fields reject the complete document | warm | document rejection |
| peers[].diameter_realm | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | warm | document rejection |
| peers[].direction | peer_file | Enum | required | inbound or outbound; unknown JSON fields reject the complete document | warm | document rejection |
| peers[].enabled | peer_file | Boolean | true | true enables the peer; false retires outbound attempts and inbound admission; OTP retires active transports | warm | document rejection |
| routes | peer_file | Array | [] | Optional array; non-array fails whole-file validation | hot | document rejection |
| routes[].realm | peer_file | Diameter identity | required | Case-insensitive realm key; same Application-Id may have distinct ordered match expressions | hot | document rejection |
| routes[].peer_id | peer_file | Nonempty string | optional | Legacy alternative to peers; exact id of a retained valid peer | hot | document rejection |
| routes[].peers | peer_file | Array of candidates | required with peer id alternative | Nonempty; at most four named-route candidates; unique exact retained peer IDs | hot | document rejection |
| default_route | peer_file | Route object | optional | Same peer, timeout and failover rules; uncapped candidate count; AVP match forbidden | hot | document rejection |
""".

-export([compile/1, compile_partners/1, compile_partners/4, check/5]).
-export_type([policy/0, peer_policies/0, decision/0]).

-type action() :: discard | {answer, 3000..3999 | 5000..5999}.
-type value_set() :: #{term() => true}.
-doc "Immutable partner permission sets and configured rejection action.".
-type policy() :: #{
    id := binary() | undefined,
    inbound_origin_realms := value_set(),
    outbound_destination_realms := value_set(),
    applications := value_set() | all,
    commands := value_set() | all,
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
Compile a schema-validated partner into immutable membership sets. Explicit
`enforce` keeps application/command allowlists; `allow_all` bypasses only those
two lists. An omitted mode infers allow-all for equal, nonempty realm sets.
The caller validates scopes, associations and rejection semantics.
Introduced in 0.1.0. Unreleased F12 addition.
""".
-spec compile(map()) -> policy().
compile(#{id := Id, on_reject := Reject} = Partner) when is_binary(Id), byte_size(Id) > 0 ->
    Origins = realms(maps:get(inbound_origin_realms, Partner, [])),
    Destinations = realms(maps:get(outbound_destination_realms, Partner, [])),
    Mode = screening_mode(maps:get(screening_mode, Partner, inferred), Origins, Destinations),
    #{
        id => Id,
        inbound_origin_realms => Origins,
        outbound_destination_realms => Destinations,
        applications => permissions(Mode, maps:get(applications, Partner, []), 16#FFFFFFFF),
        commands => command_permissions(Mode, maps:get(commands, Partner, [])),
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

-doc """
Compile a complete validated operational topology. Nonempty partners disable
global inference. With no partners, enabled inbound peers define the origin
scope and explicit routes referencing an enabled peer (either connection
direction) define the destination scope. Equal nonempty scopes permit all
applications/commands within those realms. Any default route disables
inference. Live connectivity, capabilities and loop checks remain separate.
Introduced in 0.1.0. Unreleased F12 addition.
""".
-spec compile_partners(
    [map()], [opendsc_config:peer()], [opendsc_config:route()], map() | undefined
) ->
    {ok, peer_policies()} | {error, duplicate_partner | duplicate_peer}.
compile_partners([], Peers, Routes, undefined) when is_list(Peers), is_list(Routes) ->
    Enabled = [Peer || Peer <- Peers, maps:get(enabled, Peer, true)],
    PeerIds = maps:from_keys([maps:get(id, Peer) || Peer <- Enabled], true),
    Origins = realms([
        maps:get(origin_realm, Peer)
     || Peer <- Enabled, maps:get(direction, Peer) =:= inbound
    ]),
    Destinations = realms([
        maps:get(realm, Route)
     || Route <- Routes,
        lists:any(
            fun(#{peer_id := Id}) -> maps:is_key(Id, PeerIds) end,
            maps:get(peers, Route)
        )
    ]),
    case map_size(Origins) > 0 andalso Origins =:= Destinations of
        true ->
            Policy = #{
                id => undefined,
                inbound_origin_realms => Origins,
                outbound_destination_realms => Destinations,
                applications => all,
                commands => all,
                on_reject => {answer, 5003},
                remove_avps => [],
                origin_node_types => #{}
            },
            {ok, maps:from_list([{maps:get(id, Peer), Policy} || Peer <- Enabled])};
        false ->
            {ok, #{}}
    end;
compile_partners(Partners, _Peers, _Routes, _Default) when is_list(Partners) ->
    compile_partners(Partners).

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
        {
            maps:is_key(Realm, Realms),
            permitted(App, Applications),
            permitted(Command, Commands) orelse permitted({App, Command}, Commands)
        }
    of
        {false, _, _} -> {deny, Rule, Action};
        {true, false, _} -> {deny, application, Action};
        {true, true, false} -> {deny, command, Action};
        {true, true, true} -> allow
    end.

screening_mode(enforce, _, _) ->
    enforce;
screening_mode(allow_all, Origins, Destinations) when
    map_size(Origins) > 0, map_size(Destinations) > 0
->
    allow_all;
screening_mode(inferred, Origins, Destinations) when
    map_size(Origins) > 0, Origins =:= Destinations
->
    allow_all;
screening_mode(inferred, _, _) ->
    enforce.

permissions(enforce, Values, Max) ->
    integers(Values, Max);
permissions(allow_all, Values, Max) ->
    _ = integers(Values, Max),
    all.

permitted(_, all) -> true;
permitted(Value, Set) -> maps:is_key(Value, Set).

command_permissions(Mode, Values) ->
    Set = maps:from_keys([command_key(Value) || Value <- Values], true),
    case Mode of
        enforce -> Set;
        allow_all -> all
    end.

command_key(#{application_id := Id, command_code := Code}) when
    is_integer(Id, 0, 16#FFFFFFFF), is_integer(Code, 0, 16#FFFFFF)
->
    {Id, Code};
command_key(Value) ->
    integer(Value, 16#FFFFFF).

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

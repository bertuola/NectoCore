-module(opendsc_routing).
-moduledoc """
Pure startup realm routing and minimum relay-envelope validation (RFC 6733
sections 3, 6.1.3, 6.1.6, 6.1.7 and 6.1.9). Application AVPs remain opaque.

## Configuration

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
| --- | --- | --- | --- | --- | --- | --- |
| peers[].id | peer_file | Nonempty string | required | Unique within the file; duplicate ids and unknown fields reject only that entry | cold | skip log entry |
| peers[].origin_host | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot; duplicate hosts are case-insensitive | cold | skip log entry |
| routes[].realm | peer_file | Diameter identity | required | Same identity policy as peer realms; first valid case-insensitive duplicate wins | cold | skip log entry |
| routes[].peer_id | peer_file | Nonempty string | required | Exact id of a retained valid peer; unknown fields reject only that route | cold | skip log entry |
""".
-include_lib("diameter/include/diameter.hrl").
-export([compile/2, envelope/1, route/3, context/1, values/2, header/1]).

-doc "Compile validated startup routes against retained peers; no connectivity state is stored. Introduced in 0.1.0. Unreleased F3 addition.".
-spec compile([opendsc_config:route()], [opendsc_config:peer()]) -> map().
compile(Routes, Peers) ->
    ById = maps:from_list([{maps:get(id, P), P} || P <- Peers]),
    maps:from_list([
        {opendsc_config:identity_realm(maps:get(realm, R)), (maps:with(
            [origin_host, id], maps:get(maps:get(peer_id, R), ById)
        ))#{
            peer_id => maps:get(peer_id, R)
        }}
     || R <- Routes
    ]).

-doc "Validate only routing identities and singleton cardinalities; return protocol result and offending AVP on error. Introduced in 0.1.0. Unreleased F3 addition.".
-spec envelope(#diameter_packet{}) -> {ok, map()} | {error, integer(), #diameter_avp{}}.
envelope(#diameter_packet{avps = Avps}) ->
    try
        Origin = singleton(264, Avps, true),
        _ = singleton(296, Avps, true),
        Realm = singleton(283, Avps, true),
        Host = singleton(293, Avps, false),
        Records = [identity(A) || A <- values(282, Avps)],
        {ok, #{realm => Realm, host => Host, origin => Origin, records => Records}}
    catch
        throw:{protocol, Code, Avp} -> {error, Code, Avp}
    end.

-doc "Resolve a validated envelope, checking own loops before realm lookup and visited next hops. Introduced in 0.1.0. Unreleased F3 addition.".
-spec route(map(), map(), binary()) -> {ok, map()} | {error, integer(), atom()}.
route(#{realm := Realm, host := Host, records := Records}, Routes, Local) ->
    Own = opendsc_config:identity(Local),
    Visited = [opendsc_config:identity(R) || R <- Records],
    case lists:member(Own, Visited) of
        true ->
            {error, 3005, own_loop};
        false ->
            case Host =/= undefined andalso opendsc_config:identity(Host) =:= Own of
                true ->
                    {error, 3002, local_destination};
                false ->
                    case maps:find(opendsc_config:identity(Realm), Routes) of
                        error ->
                            {error, 3003, unknown_realm};
                        {ok, #{origin_host := Target} = R} ->
                            case lists:member(opendsc_config:identity(Target), Visited) of
                                true -> {error, 3002, visited_peer};
                                false -> {ok, R}
                            end
                    end
            end
    end.

-doc "Extract safe message diagnostics; hash session bytes and never copy invalid identities. Introduced in 0.1.0. Unreleased F3 addition.".
-spec context(#diameter_packet{}) -> map().
context(#diameter_packet{header = H, avps = Avps}) ->
    Session =
        case values(263, Avps) of
            [#diameter_avp{data = B}] when is_binary(B) ->
                binary:encode_hex(crypto:hash(sha256, B), lowercase);
            _ ->
                null
        end,
    #{
        route_peer_id => null,
        session_id_hash => Session,
        hop_by_hop_id => H#diameter_header.hop_by_hop_id,
        end_to_end_id => H#diameter_header.end_to_end_id,
        command_code => H#diameter_header.cmd_code,
        application_id => H#diameter_header.application_id,
        message_origin_host => safe_identity(264, Avps),
        destination_realm => safe_identity(283, Avps)
    }.

-doc "Return ordered base AVPs of a code without vendor-specific collisions. Introduced in 0.1.0. Unreleased F3 addition.".
-spec values(non_neg_integer(), list()) -> [#diameter_avp{}].
values(Code, Avps) ->
    [
        A
     || Entry <- Avps,
        A <- [header(Entry)],
        A#diameter_avp.code =:= Code,
        A#diameter_avp.vendor_id =:= undefined
    ].

-doc "Return the AVP header from an OTP decoded grouped entry or raw AVP. Introduced in 0.1.0. Unreleased F3 addition.".
-spec header(#diameter_avp{} | nonempty_list()) -> #diameter_avp{}.
header([A | _]) -> A;
header(#diameter_avp{} = A) -> A.

singleton(Code, Avps, Required) ->
    case values(Code, Avps) of
        [] when Required ->
            throw({protocol, 5005, #diameter_avp{code = Code, is_mandatory = true, data = <<>>}});
        [] ->
            undefined;
        [A] ->
            identity(A);
        [_, A | _] ->
            throw({protocol, 5009, A})
    end.

identity(#diameter_avp{data = B} = A) ->
    case opendsc_config:valid_identity(B) of
        true -> B;
        false -> throw({protocol, 5004, A})
    end.

safe_identity(Code, Avps) ->
    case values(Code, Avps) of
        [#diameter_avp{data = B}] ->
            case opendsc_config:valid_identity(B) of
                true -> B;
                false -> null
            end;
        _ ->
            null
    end.

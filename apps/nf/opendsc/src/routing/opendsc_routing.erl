-module(opendsc_routing).
-moduledoc """
Pure startup realm routing and minimum relay-envelope validation (RFC 6733
sections 3, 6.1.3, 6.1.6, 6.1.7 and 6.1.9). Application AVPs remain opaque
unless a route has a compiled, typed match expression; matching never rewrites
the packet AVPs.

## Configuration

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
| --- | --- | --- | --- | --- | --- | --- |
| peers[].id | peer_file | Nonempty UTF-8 string | required | At most 4096 bytes without NUL; unique within the file; duplicates and unknown fields reject the complete document | warm | document rejection |
| peers[].diameter_host | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot; duplicate hosts are case-insensitive | warm | document rejection |
| routes | peer_file | Array | [] | Optional array; non-array fails whole-file validation | hot | document rejection |
| routes[].realm | peer_file | Diameter identity | required | Case-insensitive realm key; same Application-Id may have distinct ordered match expressions | hot | document rejection |
| routes[].peer_id | peer_file | Nonempty string | optional | Legacy alternative to peers; exact id of a retained valid peer | hot | document rejection |
| routes[].application_id | peer_file | Unsigned integer or wildcard | any | Omitted means any; otherwise 0 through 4294967295 | hot | document rejection |
| routes[].peers | peer_file | Array of candidates | required with peer id alternative | Nonempty; at most four named-route candidates; unique exact retained peer IDs | hot | document rejection |
| routes[].peers[].priority | peer_file | Integer | 1 | 0 through 65535; higher priority wins | hot | document rejection |
| routes[].peers[].weight | peer_file | Integer | 1 | 1 through 1000 | hot | document rejection |
| routes[].timeout_ms | peer_file | Integer (ms) | 1000 | 100 through 5000 per peer attempt | hot | document rejection |
| routes[].match | peer_file | AVP expression | optional | Exact Application-Id required; 32 nodes, depth 8, path 8; dictionary resolution is deferred to routing | hot | document rejection |
| default_route | peer_file | Route object | optional | Same peer, timeout and failover rules; uncapped candidate count; AVP match forbidden | hot | document rejection |
""".
-include_lib("diameter/include/diameter.hrl").
-export([
    base_dictionary/0,
    compile/2,
    compile/3,
    compile/4,
    candidates/4,
    attempt_plan/4,
    select/3,
    weight_total/2,
    envelope/1,
    route/3,
    context/1,
    values/2,
    header/1,
    identity_key/1,
    fixed_destination/2,
    sh_pnr_destination/1
]).

-doc "Resolve an envelope's exact named Destination-Host to one configured route candidate. Missing, unknown or local fixed destinations produce a base-protocol error. Introduced in 0.1.0. Unreleased F21/F22 addition.".
-spec fixed_destination(map(), map()) ->
    {ok, map()} | {error, 3002, atom()}.
fixed_destination(#{host := Host} = Envelope, #{peer_hosts := PeerHosts} = Compiled)
        when is_binary(Host), byte_size(Host) > 0 ->
    Key = identity_key(Host),
    case maps:find(Key, PeerHosts) of
        {ok, PeerId} ->
            case
                [
                    Candidate
                 || Candidate <- fixed_destination_candidates(Envelope, Compiled),
                    maps:get(peer_id, Candidate) =:= PeerId
                ]
            of
                [Candidate | _] -> {ok, Candidate};
                [] -> {error, 3002, unknown_destination_host}
            end;
        error ->
            {error, 3002, unknown_destination_host}
    end;
fixed_destination(#{host := undefined}, _Compiled) ->
    {error, 3002, missing_destination_host};
fixed_destination(#{}, _Compiled) ->
    {error, 3002, missing_destination_host}.

fixed_destination_candidates(Envelope, Compiled) ->
    ApplicationId = maps:get(application_id, Envelope, 0),
    case attempt_plan(Envelope, ApplicationId, Compiled, <<>> ) of
        {ok, Attempts} ->
            lists:append([maps:get(peers, Attempt) || Attempt <- Attempts]);
        _ ->
            []
    end.

-doc "Return the mandatory PNR Destination-Host without exposing other AVP values. Introduced in 0.1.0.".
-spec sh_pnr_destination(#diameter_packet{}) ->
    {ok, binary()} | {error, missing_destination_host | duplicate_destination_host}.
sh_pnr_destination(#diameter_packet{header = #diameter_header{cmd_code = 309}, avps = Avps}) ->
    Hosts = [
        avp_data(Entry)
     || Entry <- Avps,
        avp_code(Entry) =:= 293,
        avp_vendor(Entry) =:= undefined
    ],
    case Hosts of
        [Host] when is_binary(Host), byte_size(Host) > 0 -> {ok, Host};
        [] -> {error, missing_destination_host};
        [_ | _] -> {error, duplicate_destination_host}
    end;
sh_pnr_destination(_) ->
    {error, missing_destination_host}.

-doc "Normalize ASCII Diameter identity bytes for case-insensitive exact matching. Introduced in 0.1.0. Unreleased F12 addition.".
-spec identity_key(binary()) -> binary().
identity_key(Identity) when is_binary(Identity) ->
    necto_diameter_identity:key(Identity).

-doc """
Build the built-in RFC 6733 dictionary descriptors used by the pure routing
compiler. Introduced in 0.1.0. Unreleased F10 addition.
""".
-spec base_dictionary() -> map().
base_dictionary() ->
    Dictionary = diameter_gen_base_rfc6733,
    Types = proplists:get_value(avp_types, Dictionary:dict()),
    #{avps => [base_descriptor(Name, Type, Types, 0) || {Name, _, Type, _} <- Types]}.

base_descriptor(Name, Type, Types, Depth) ->
    Dictionary = diameter_gen_base_rfc6733,
    Atom = list_to_existing_atom(Name),
    {Code, _, _Vendor} = Dictionary:avp_header(Atom),
    Base = #{
        name => list_to_binary(Name),
        code => Code,
        vendor_id => 0,
        type => list_to_existing_atom(Type)
    },
    case {Type, Depth < 8} of
        {"Grouped", true} ->
            Base#{
                children => [
                    base_descriptor(N, T, Types, Depth + 1)
                 || {N, _, T, _} <- Types,
                    Dictionary:avp_arity(Atom, list_to_existing_atom(N)) =/= 0
                ]
            };
        {"Enumerated", _} ->
            Base#{
                enum => maps:from_list([
                    {list_to_binary(N), V}
                 || {N, V} <-
                        proplists:get_value(
                            Name,
                            proplists:get_value(enum, Dictionary:dict()),
                            []
                        )
                ])
            };
        _ ->
            Base
    end.

-doc "Compile validated startup routes against retained peers; no connectivity state is stored. Introduced in 0.1.0. Unreleased F3 addition.".
-spec compile([opendsc_config:route()], [opendsc_config:peer()]) -> map().
compile(Routes, Peers) ->
    compile(Routes, Peers, undefined).

-doc "Compile realm/Application-Id routes and peer-host identities into immutable startup data. Introduced in 0.1.0. Unreleased F6 addition.".
-spec compile([opendsc_config:route()], [opendsc_config:peer()], map() | undefined) -> map().
compile(Routes, Peers, DefaultRoute) ->
    compile(Routes, Peers, DefaultRoute, #{}).

-doc """
Compile routes with explicitly supplied Application-Id dictionaries. A
dictionary is a map containing `avps`, a list of descriptors with `name`,
`code`, optional `vendor_id`, `type`, and optional `enum` maps. The injected
dictionary table keeps startup independent of deployment-specific dictionary
modules. Each descriptor has `name`, `code`, optional `vendor_id`, and `type`;
grouped descriptors may include recursive `children`, and enumerated
descriptors may include an `enum` map from symbolic name to numeric code.
Unsupported/ambiguous expressions are omitted without retaining a diagnostic
that could expose configured predicate values.
Introduced in 0.1.0. Unreleased F6 addition.
""".
-spec compile([map()], [opendsc_config:peer()], map() | undefined, map()) -> map().
compile(Routes, Peers, DefaultRoute, Dictionaries) ->
    {CompiledRoutes, Diagnostics} = lists:foldl(
        fun({Route, Index}, {Acc, Ds}) ->
            Key = {
                opendsc_config:identity_realm(maps:get(realm, Route)),
                maps:get(application_id, Route, any)
            },
            case compile_route(Route, Dictionaries) of
                skip ->
                    {Acc, [
                        #{
                            event => <<"config.route_invalid">>,
                            index => Index,
                            reason => invalid_avp_match,
                            destination_realm => maps:get(realm, Route),
                            application_id => maps:get(application_id, Route, any)
                        }
                        | Ds
                    ]};
                Compiled ->
                    {maps:update_with(Key, fun(Rs) -> Rs ++ [Compiled] end, [Compiled], Acc), Ds}
            end
        end,
        {#{}, []},
        lists:zip(Routes, lists:seq(1, length(Routes)))
    ),
    PeerHosts = maps:from_list([
        {opendsc_config:identity(maps:get(origin_host, P)), maps:get(id, P)}
     || P <- Peers
    ]),
    PeerOrigins = maps:from_list([
        {maps:get(id, P), opendsc_config:identity(maps:get(origin_host, P))}
     || P <- Peers
    ]),
    Realms = maps:from_list([
        {opendsc_config:identity_realm(maps:get(realm, R)), true}
     || R <- Routes
    ]),
    #{
        routes => CompiledRoutes,
        peer_hosts => PeerHosts,
        peer_origins => PeerOrigins,
        realms => Realms,
        default_route => DefaultRoute,
        dictionaries => Dictionaries,
        diagnostics => lists:reverse(Diagnostics)
    }.

compile_route(#{match := Expression, application_id := ApplicationId} = Route, Dictionaries) ->
    case maps:find(ApplicationId, Dictionaries) of
        {ok, Dictionary} ->
            case compile_expression(Expression, Dictionary) of
                {ok, CompiledExpression} -> Route#{compiled_match => CompiledExpression};
                error -> skip
            end;
        error ->
            skip
    end;
compile_route(#{match := _}, _Dictionaries) ->
    skip;
compile_route(Route, _Dictionaries) ->
    Route#{compiled_match => unconditional}.

-doc "Return ordered precedence tiers for an envelope, with own-loop checks before routing. Introduced in 0.1.0. Unreleased F6 addition.".
-spec candidates(map(), non_neg_integer(), map(), binary()) ->
    {ok, [[map()]]} | {error, integer(), atom()}.
candidates(
    Envelope, ApplicationId, Compiled, Local
) ->
    case attempt_plan(Envelope, ApplicationId, Compiled, Local) of
        {ok, Attempts} -> {ok, [maps:get(peers, A) || A <- Attempts]};
        Error -> Error
    end.

-doc "Resolve immutable attempt pools and their policies; live eligibility remains the adapter's responsibility. Introduced in 0.1.0. Unreleased F6 addition.".
-spec attempt_plan(map(), non_neg_integer(), map(), binary()) ->
    {ok, [map()]} | {error, integer(), atom()}.
attempt_plan(
    #{realm := Realm, host := Host, records := Records} = Envelope,
    ApplicationId,
    #{
        routes := Routes,
        peer_hosts := PeerHosts,
        peer_origins := PeerOrigins,
        realms := Realms
    } = Compiled,
    Local
) ->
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
                    NormalRealm = opendsc_config:identity_realm(Realm),
                    Direct =
                        case Host of
                            undefined ->
                                [];
                            _ ->
                                case maps:find(opendsc_config:identity(Host), PeerHosts) of
                                    {ok, Id} -> [[#{peer_id => Id, priority => 0, weight => 1}]];
                                    error -> []
                                end
                        end,
                    Route = matching_route(
                        maps:get({NormalRealm, ApplicationId}, Routes, []),
                        maps:get(avps, Envelope, []),
                        maps:get(ApplicationId, maps:get(dictionaries, Compiled, #{}), undefined)
                    ),
                    Wildcard = matching_route(
                        maps:get({NormalRealm, any}, Routes, []),
                        maps:get(avps, Envelope, []),
                        undefined
                    ),
                    Base =
                        case Route of
                            {ok, R} ->
                                [R#{tier => exact}];
                            error ->
                                case Wildcard of
                                    {ok, R} ->
                                        [R#{tier => wildcard}];
                                    error ->
                                        case maps:get(default_route, Compiled, undefined) of
                                            #{peers := _} = D -> [D#{tier => default}];
                                            _ -> []
                                        end
                                end
                        end,
                    Timeout =
                        case Base of
                            [B] -> maps:get(timeout_ms, B, 1000);
                            [] -> 1000
                        end,
                    Attempts =
                        [
                            #{
                                peers => Ps,
                                tier => direct,
                                timeout_ms => Timeout,
                                failover => #{on_timeout => false, result_codes => []}
                            }
                         || Ps <- Direct
                        ] ++ Base,
                    Tiers = [
                        Attempt#{
                            peers => [
                                Candidate
                             || Candidate <- maps:get(peers, Attempt),
                                not lists:member(
                                    maps:get(maps:get(peer_id, Candidate), PeerOrigins),
                                    Visited
                                )
                            ]
                        }
                     || Attempt <- Attempts
                    ],
                    case
                        {
                            lists:any(fun(A) -> maps:get(peers, A) =/= [] end, Tiers),
                            Direct ++ Base
                        }
                    of
                        {false, []} ->
                            case maps:is_key(NormalRealm, Realms) of
                                true -> {error, 3003, no_application_route};
                                false -> {error, 3003, unknown_realm}
                            end;
                        {false, _} when Base =:= [] ->
                            {ok, Tiers};
                        {false, _} ->
                            {error, 3002, visited_peer};
                        {true, _} ->
                            {ok, Tiers}
                    end
            end
    end.

matching_route([], _Avps, _Dictionary) ->
    error;
matching_route([#{compiled_match := unconditional} = Route | _], _Avps, _Dictionary) ->
    {ok, Route};
matching_route([#{compiled_match := Expression} = Route | Rest], Avps, Dictionary) ->
    case eval_expression(Expression, Avps, Dictionary) of
        true -> {ok, Route};
        false -> matching_route(Rest, Avps, Dictionary)
    end.

-doc "Select from the first tier with eligible peers, preferring highest priority then weighted draw. Introduced in 0.1.0. Unreleased F6 addition.".
-spec select([[map()]], [opendsc_config:peer_id()], pos_integer()) ->
    {ok, map()} | false.
select([], _EligibleIds, _Draw) ->
    false;
select([Tier | Rest], EligibleIds, Draw) ->
    Eligible = [P || P <- Tier, lists:member(maps:get(peer_id, P), EligibleIds)],
    case Eligible of
        [] ->
            select(Rest, EligibleIds, Draw);
        _ ->
            Priority = lists:max([maps:get(priority, P) || P <- Eligible]),
            Preferred = [P || P <- Eligible, maps:get(priority, P) =:= Priority],
            Total = lists:sum([maps:get(weight, P) || P <- Preferred]),
            {ok, weighted(Preferred, ((Draw - 1) rem Total) + 1)}
    end.

-doc "Return the total weight for the highest-priority eligible entries in a tier. Introduced in 0.1.0. Unreleased F6 addition.".
-spec weight_total([map()], [opendsc_config:peer_id()]) -> non_neg_integer().
weight_total(Tier, EligibleIds) ->
    Eligible = [P || P <- Tier, lists:member(maps:get(peer_id, P), EligibleIds)],
    case Eligible of
        [] ->
            0;
        _ ->
            Priority = lists:max([maps:get(priority, P) || P <- Eligible]),
            lists:sum([
                maps:get(weight, P)
             || P <- Eligible,
                maps:get(priority, P) =:= Priority
            ])
    end.

weighted([Peer | Rest], Draw) ->
    Weight = maps:get(weight, Peer),
    case Draw =< Weight of
        true -> Peer;
        false -> weighted(Rest, Draw - Weight)
    end.

-doc "Validate only routing identities and singleton cardinalities; return protocol result and offending AVP on error. Introduced in 0.1.0. Unreleased F3 addition.".
-spec envelope(#diameter_packet{}) -> {ok, map()} | {error, integer(), #diameter_avp{}}.
envelope(#diameter_packet{avps = Avps}) ->
    try
        Origin = singleton(264, Avps, true),
        OriginRealm = singleton(296, Avps, true),
        Realm = singleton(283, Avps, true),
        Host = singleton(293, Avps, false),
        Records = [identity(A) || A <- values(282, Avps)],
        {ok, #{
            realm => Realm,
            origin_realm => OriginRealm,
            host => Host,
            origin => Origin,
            records => Records,
            avps => Avps
        }}
    catch
        throw:{protocol, Code, Avp} -> {error, Code, Avp}
    end.

compile_expression(Expression, Dictionary) ->
    case compile_expr(Expression, Dictionary, 0) of
        {ok, Compiled, _Count} -> {ok, Compiled};
        error -> error
    end.

compile_expr(Expression, Dictionary, Count) when is_map(Expression), Count < 32 ->
    case {map_field(all, Expression), map_field(any, Expression)} of
        {{ok, Children}, error} when is_list(Children), Children =/= [] ->
            compile_group(all, Children, Dictionary, Count + 1);
        {error, {ok, Children}} when is_list(Children), Children =/= [] ->
            compile_group(any, Children, Dictionary, Count + 1);
        {error, error} ->
            compile_predicate(Expression, Dictionary, Count + 1);
        _ ->
            error
    end;
compile_expr(_, _, _) ->
    error.

compile_group(Kind, Children, Dictionary, Count) ->
    case compile_exprs(Children, Dictionary, Count, []) of
        {ok, Compiled, FinalCount} -> {ok, {Kind, Compiled}, FinalCount};
        error -> error
    end.

compile_exprs([], _Dictionary, Count, Acc) ->
    {ok, lists:reverse(Acc), Count};
compile_exprs([Expression | Rest], Dictionary, Count, Acc) ->
    case compile_expr(Expression, Dictionary, Count) of
        {ok, Compiled, NextCount} ->
            compile_exprs(Rest, Dictionary, NextCount, [Compiled | Acc]);
        error ->
            error
    end;
compile_exprs(_, _, _, _) ->
    error.

compile_predicate(Expression, Dictionary, Count) ->
    case {map_field(path, Expression), map_field(operator, Expression)} of
        {{ok, Path}, {ok, Operator0}} when is_list(Path), Path =/= [] ->
            case {compile_path(Path, Dictionary), canonical_operator(Operator0)} of
                {{ok, CompiledPath}, {ok, Operator}} ->
                    compile_predicate_value(
                        Operator,
                        CompiledPath,
                        Expression,
                        Dictionary,
                        Count
                    );
                _ ->
                    error
            end;
        _ ->
            error
    end.

compile_predicate_value(Operator, Path, Expression, _Dictionary, Count) when
    Operator =:= exists; Operator =:= absent
->
    case map_field(value, Expression) of
        error -> {ok, {predicate, Path, Operator, undefined, false}, Count};
        _ -> error
    end;
compile_predicate_value(Operator, Path, Expression, _Dictionary, Count) ->
    case map_field(value, Expression) of
        {ok, Value} ->
            Type = maps:get(type, lists:last(Path)),
            IgnoreCase =
                case map_field(ignore_case, Expression) of
                    {ok, true} -> true;
                    {ok, false} -> false;
                    error -> false;
                    _ -> invalid
                end,
            case
                IgnoreCase =/= invalid andalso
                    (not IgnoreCase orelse text_type(Type)) andalso
                    compatible_operator(Operator, Type) andalso
                    compile_value(
                        Operator,
                        Type,
                        Value,
                        maps:get(enum, lists:last(Path), #{}),
                        IgnoreCase
                    )
            of
                {ok, CompiledValue} ->
                    {ok, {predicate, Path, Operator, CompiledValue, IgnoreCase}, Count};
                _ ->
                    error
            end;
        error ->
            error
    end.

compile_path(Path, Dictionary) ->
    case {path_depth(Path, 0), dictionary_entries(Dictionary)} of
        {{ok, _Depth}, {ok, Entries}} -> compile_path_segments(Path, Entries, []);
        _ -> error
    end.

path_depth([], Depth) when Depth > 0 ->
    {ok, Depth};
path_depth([_ | Rest], Depth) when Depth < 8 ->
    path_depth(Rest, Depth + 1);
path_depth(_, _) ->
    error.

compile_path_segments([], _Entries, Acc) ->
    {ok, lists:reverse(Acc)};
compile_path_segments([Segment | Rest], Entries, Acc) ->
    case resolve_segment(Segment, Entries) of
        {ok, Entry} ->
            case Rest of
                [] ->
                    {ok, lists:reverse([Entry | Acc])};
                _ when map_get(type, Entry) =:= grouped ->
                    Children = maps:get(children, Entry, []),
                    compile_path_segments(Rest, Children, [Entry | Acc]);
                _ ->
                    error
            end;
        error ->
            error
    end.

dictionary_entries(#{avps := Entries}) when is_list(Entries) ->
    normalize_dictionary_entries(Entries);
dictionary_entries(#{<<"avps">> := Entries}) when is_list(Entries) ->
    normalize_dictionary_entries(Entries);
dictionary_entries(_) ->
    error.

normalize_dictionary_entries(Entries) ->
    try
        Normalized = [normalize_descriptor(Entry) || Entry <- Entries],
        {ok, Normalized}
    catch
        _:_ -> error
    end.

normalize_descriptor(Descriptor) when is_map(Descriptor) ->
    Name = field_value(name, Descriptor),
    Code = field_value(code, Descriptor),
    Vendor = optional_field_value(vendor_id, Descriptor, 0),
    Type = canonical_type(field_value(type, Descriptor)),
    true = is_binary(Name) andalso Name =/= <<>>,
    true = is_integer(Code) andalso Code >= 0 andalso Code =< 16#FFFFFFFF,
    true = is_integer(Vendor) andalso Vendor >= 0 andalso Vendor =< 16#FFFFFFFF,
    true = Type =/= invalid,
    Enum = normalize_enum(optional_field_value(enum, Descriptor, #{})),
    Children =
        case optional_field_value(children, Descriptor, undefined) of
            undefined ->
                undefined;
            ChildList when is_list(ChildList) ->
                {ok, ChildEntries} = normalize_dictionary_entries(ChildList),
                ChildEntries;
            _ ->
                throw(invalid_dictionary)
        end,
    Base = #{name => Name, code => Code, vendor_id => Vendor, type => Type, enum => Enum},
    case Children of
        undefined -> Base;
        _ -> Base#{children => Children}
    end;
normalize_descriptor(_) ->
    throw(invalid_dictionary).

normalize_enum(Enum) when is_map(Enum) ->
    maps:fold(
        fun
            (Key, Value, Acc) when is_integer(Value), Value >= 0 ->
                maps:put(name_key(Key), Value, Acc);
            (Key, Value, Acc) when is_integer(Key), Key >= 0 ->
                maps:put(Value, Key, Acc);
            (_, _, _) ->
                throw(invalid_dictionary)
        end,
        #{},
        Enum
    );
normalize_enum(Enum) when is_list(Enum) ->
    normalize_enum(maps:from_list(Enum));
normalize_enum(_) ->
    throw(invalid_dictionary).

resolve_segment(Segment, Entries) ->
    case numeric_identity(Segment) of
        {ok, Vendor, Code} ->
            matching_descriptor(
                fun(E) ->
                    maps:get(vendor_id, E) =:= Vendor andalso maps:get(code, E) =:= Code
                end,
                Entries
            );
        error ->
            case name_key(Segment) of
                invalid ->
                    error;
                Name ->
                    matching_descriptor(fun(E) -> name_key(maps:get(name, E)) =:= Name end, Entries)
            end
    end.

matching_descriptor(Predicate, Entries) ->
    case [Entry || Entry <- Entries, Predicate(Entry)] of
        [Entry] -> {ok, Entry};
        _ -> error
    end.

numeric_identity({Vendor, Code}) when
    is_integer(Vendor),
    Vendor >= 0,
    Vendor =< 16#FFFFFFFF,
    is_integer(Code),
    Code >= 0,
    Code =< 16#FFFFFFFF
->
    {ok, Vendor, Code};
numeric_identity(Segment) when is_map(Segment) ->
    case {map_field(vendor_id, Segment), map_field(code, Segment)} of
        {{ok, Vendor}, {ok, Code}} when
            is_integer(Vendor),
            is_integer(Code),
            Vendor >= 0,
            Vendor =< 16#FFFFFFFF,
            Code >= 0,
            Code =< 16#FFFFFFFF
        ->
            {ok, Vendor, Code};
        _ ->
            error
    end;
numeric_identity(_) ->
    error.

canonical_operator(equals) -> {ok, equals};
canonical_operator(<<"equals">>) -> {ok, equals};
canonical_operator(in) -> {ok, in};
canonical_operator(<<"in">>) -> {ok, in};
canonical_operator(range) -> {ok, range};
canonical_operator(<<"range">>) -> {ok, range};
canonical_operator(prefix) -> {ok, prefix};
canonical_operator(<<"prefix">>) -> {ok, prefix};
canonical_operator(suffix) -> {ok, suffix};
canonical_operator(<<"suffix">>) -> {ok, suffix};
canonical_operator(regex) -> {ok, regex};
canonical_operator(<<"regex">>) -> {ok, regex};
canonical_operator(exists) -> {ok, exists};
canonical_operator(<<"exists">>) -> {ok, exists};
canonical_operator(absent) -> {ok, absent};
canonical_operator(<<"absent">>) -> {ok, absent};
canonical_operator(_) -> error.

canonical_type(grouped) ->
    grouped;
canonical_type('Grouped') ->
    grouped;
canonical_type(<<"grouped">>) ->
    grouped;
canonical_type(enumerated) ->
    enumerated;
canonical_type('Enumerated') ->
    enumerated;
canonical_type(enum) ->
    enumerated;
canonical_type(<<"enumerated">>) ->
    enumerated;
canonical_type(<<"enum">>) ->
    enumerated;
canonical_type(unsigned32) ->
    unsigned32;
canonical_type('Unsigned32') ->
    unsigned32;
canonical_type('Time') ->
    unsigned32;
canonical_type(<<"unsigned32">>) ->
    unsigned32;
canonical_type(unsigned64) ->
    unsigned64;
canonical_type('Unsigned64') ->
    unsigned64;
canonical_type(<<"unsigned64">>) ->
    unsigned64;
canonical_type(integer32) ->
    integer32;
canonical_type('Integer32') ->
    integer32;
canonical_type(<<"integer32">>) ->
    integer32;
canonical_type(integer64) ->
    integer64;
canonical_type('Integer64') ->
    integer64;
canonical_type(<<"integer64">>) ->
    integer64;
canonical_type(float32) ->
    float32;
canonical_type('Float32') ->
    float32;
canonical_type(<<"float32">>) ->
    float32;
canonical_type(float64) ->
    float64;
canonical_type('Float64') ->
    float64;
canonical_type(<<"float64">>) ->
    float64;
canonical_type(octet_string) ->
    octet_string;
canonical_type('OctetString') ->
    octet_string;
canonical_type('Address') ->
    octet_string;
canonical_type('DiameterIdentity') ->
    octet_string;
canonical_type('DiameterURI') ->
    octet_string;
canonical_type('IPFilterRule') ->
    octet_string;
canonical_type('QoSFilterRule') ->
    octet_string;
canonical_type(<<"octet_string">>) ->
    octet_string;
canonical_type(<<"octetstring">>) ->
    octet_string;
canonical_type(<<"OctetString">>) ->
    octet_string;
canonical_type(utf8_string) ->
    utf8_string;
canonical_type('UTF8String') ->
    utf8_string;
canonical_type(<<"utf8_string">>) ->
    utf8_string;
canonical_type(<<"utf8string">>) ->
    utf8_string;
canonical_type(<<"UTF8String">>) ->
    utf8_string;
canonical_type(string) ->
    string;
canonical_type(<<"string">>) ->
    string;
canonical_type(Type) when is_atom(Type) ->
    canonical_type(atom_to_binary(Type, utf8));
canonical_type(Type) when is_binary(Type) ->
    case ascii_lower(Type) of
        Type -> invalid;
        Lower -> canonical_type(Lower)
    end;
canonical_type(_) ->
    invalid.

text_type(Type) -> lists:member(Type, [octet_string, utf8_string, string]).

compatible_operator(equals, Type) ->
    Type =/= grouped;
compatible_operator(in, Type) ->
    Type =/= grouped;
compatible_operator(range, Type) ->
    lists:member(Type, [
        unsigned32, unsigned64, integer32, integer64, float32, float64, enumerated
    ]);
compatible_operator(prefix, Type) ->
    lists:member(Type, [octet_string, utf8_string, string]);
compatible_operator(suffix, Type) ->
    lists:member(Type, [octet_string, utf8_string, string]);
compatible_operator(regex, Type) ->
    lists:member(Type, [octet_string, utf8_string, string]);
compatible_operator(_, _) ->
    false.

compile_value(equals, Type, Value, Enum, IgnoreCase) ->
    normalize_typed(Type, Value, Enum, IgnoreCase);
compile_value(in, Type, Values, Enum, IgnoreCase) when is_list(Values), Values =/= [] ->
    try
        {ok, [
            begin
                {ok, V} = normalize_typed(Type, Value, Enum, IgnoreCase),
                V
            end
         || Value <- Values
        ]}
    catch
        _:_ -> error
    end;
compile_value(range, Type, Value, Enum, _IgnoreCase) ->
    case range_bounds(Value) of
        {ok, Min, Max} when is_number(Min), is_number(Max), Min =< Max ->
            case
                {normalize_typed(Type, Min, Enum, false), normalize_typed(Type, Max, Enum, false)}
            of
                {{ok, Low}, {ok, High}} -> {ok, {Low, High}};
                _ -> error
            end;
        _ ->
            error
    end;
compile_value(prefix, Type, Value, _Enum, IgnoreCase) ->
    compile_text_value(Type, Value, IgnoreCase);
compile_value(suffix, Type, Value, _Enum, IgnoreCase) ->
    compile_text_value(Type, Value, IgnoreCase);
compile_value(regex, _Type, Pattern0, _Enum, IgnoreCase) ->
    case to_binary(Pattern0) of
        {ok, Pattern} when byte_size(Pattern) =< 256 ->
            Options =
                case IgnoreCase of
                    true -> [caseless];
                    false -> []
                end,
            case re:compile(Pattern, Options) of
                {ok, Compiled} -> {ok, {Compiled, Pattern}};
                _ -> error
            end;
        _ ->
            error
    end;
compile_value(_, _, _, _, _) ->
    error.

compile_text_value(Type, Value, IgnoreCase) ->
    case normalize_typed(Type, Value, #{}, false) of
        {ok, Binary} when is_binary(Binary), byte_size(Binary) =< 4096 ->
            {ok, maybe_fold(Binary, IgnoreCase)};
        _ ->
            error
    end.

range_bounds(#{min := Min, max := Max}) -> {ok, Min, Max};
range_bounds(#{<<"min">> := Min, <<"max">> := Max}) -> {ok, Min, Max};
range_bounds({Min, Max}) -> {ok, Min, Max};
range_bounds([Min, Max]) -> {ok, Min, Max};
range_bounds(_) -> error.

normalize_typed(enumerated, Value, _Enum, _IgnoreCase) when
    is_integer(Value), Value >= 0, Value =< 16#FFFFFFFF
->
    {ok, Value};
normalize_typed(enumerated, Value, Enum, _IgnoreCase) ->
    case name_key(Value) of
        invalid ->
            error;
        Name ->
            case maps:find(Name, Enum) of
                {ok, Code} -> {ok, Code};
                error -> error
            end
    end;
normalize_typed(Type, Value, _Enum, _IgnoreCase) when
    Type =:= unsigned32; Type =:= unsigned64; Type =:= integer32; Type =:= integer64
->
    valid_integer(Type, Value);
normalize_typed(Type, Value, _Enum, _IgnoreCase) when
    (Type =:= float32 orelse Type =:= float64), is_number(Value)
->
    {ok, float(Value)};
normalize_typed(Type, Value, _Enum, IgnoreCase) when
    Type =:= octet_string; Type =:= utf8_string; Type =:= string
->
    case to_binary(Value) of
        {ok, Binary} ->
            case Type =/= utf8_string orelse valid_utf8(Binary) of
                true -> {ok, maybe_fold(Binary, IgnoreCase)};
                false -> error
            end;
        _ ->
            error
    end;
normalize_typed(_, _, _, _) ->
    error.

valid_integer(unsigned32, Value) when is_integer(Value), Value >= 0, Value =< 16#FFFFFFFF ->
    {ok, Value};
valid_integer(enumerated, Value) when
    is_integer(Value),
    Value >= 0,
    Value =< 16#FFFFFFFF
->
    {ok, Value};
valid_integer(unsigned64, Value) when is_integer(Value), Value >= 0, Value =< 16#FFFFFFFFFFFFFFFF ->
    {ok, Value};
valid_integer(integer32, Value) when
    is_integer(Value),
    Value >= -16#80000000,
    Value =< 16#7FFFFFFF
->
    {ok, Value};
valid_integer(integer64, Value) when
    is_integer(Value),
    Value >= -16#8000000000000000,
    Value =< 16#7FFFFFFFFFFFFFFF
->
    {ok, Value};
valid_integer(_, _) ->
    error.

valid_utf8(Binary) ->
    try
        case unicode:characters_to_binary(Binary, utf8, utf8) of
            Binary -> true;
            _ -> false
        end
    catch
        _:_ -> false
    end.

to_binary(Value) when is_binary(Value) -> {ok, Value};
to_binary(Value) when is_list(Value) ->
    try
        case unicode:characters_to_binary(Value) of
            Binary when is_binary(Binary) -> {ok, Binary};
            _ -> error
        end
    catch
        _:_ -> error
    end;
to_binary(Value) when is_atom(Value) -> {ok, atom_to_binary(Value, utf8)};
to_binary(_) ->
    error.

maybe_fold(Binary, false) ->
    Binary;
maybe_fold(Binary, true) ->
    case valid_utf8(Binary) of
        true ->
            try
                unicode:characters_to_binary(
                    string:casefold(unicode:characters_to_list(Binary, utf8))
                )
            catch
                _:_ -> ascii_lower(Binary)
            end;
        false ->
            ascii_lower(Binary)
    end.

ascii_lower(Binary) ->
    <<
        <<
            (case C of
                Upper when Upper >= $A, Upper =< $Z -> Upper + 32;
                _ -> C
            end)
        >>
     || <<C>> <= Binary
    >>.

name_key(Value) ->
    case to_binary(Value) of
        {ok, Binary} -> ascii_lower(Binary);
        _ -> invalid
    end.

map_field(Key, Map) ->
    case maps:find(Key, Map) of
        {ok, Value} ->
            {ok, Value};
        error ->
            case maps:find(atom_to_binary(Key, utf8), Map) of
                {ok, Value} -> {ok, Value};
                error -> error
            end
    end.

field_value(Key, Map) ->
    {ok, Value} = map_field(Key, Map),
    case Key of
        name ->
            {ok, Binary} = to_binary(Value),
            Binary;
        _ ->
            Value
    end.

optional_field_value(Key, Map, Default) ->
    case map_field(Key, Map) of
        {ok, Value} -> Value;
        error -> Default
    end.

eval_expression({all, Expressions}, Avps, Dictionary) ->
    lists:all(fun(Expression) -> eval_expression(Expression, Avps, Dictionary) end, Expressions);
eval_expression({any, Expressions}, Avps, Dictionary) ->
    lists:any(fun(Expression) -> eval_expression(Expression, Avps, Dictionary) end, Expressions);
eval_expression({predicate, Path, Operator, Value, IgnoreCase}, Avps, _Dictionary) ->
    {Entries, DecodeFailure} = lookup_path(Avps, Path),
    case Operator of
        absent ->
            Entries =:= [] andalso not DecodeFailure;
        exists ->
            Descriptor = lists:last(Path),
            lists:any(fun(Entry) -> decodable_entry(Entry, Descriptor) end, Entries);
        _ ->
            lists:any(
                fun(Entry) ->
                    case decoded_value(Entry, maps:get(type, lists:last(Path))) of
                        {ok, Actual} -> predicate_value(Operator, Actual, Value, IgnoreCase);
                        error -> false
                    end
                end,
                Entries
            )
    end.

decodable_entry(Entry, #{type := grouped}) ->
    try
        case header(Entry) of
            #diameter_avp{data = Children} when is_list(Children) -> true;
            _ when is_list(Entry), length(Entry) > 1 -> true;
            _ -> false
        end
    catch
        _:_ -> false
    end;
decodable_entry(Entry, Descriptor) ->
    case decoded_value(Entry, maps:get(type, Descriptor)) of
        {ok, _} -> true;
        error -> false
    end.

lookup_path(Avps, [Descriptor]) ->
    {matching_avps(Avps, Descriptor), false};
lookup_path(Avps, [Descriptor | Rest]) ->
    lists:foldl(
        fun(Entry, {Found, Failed}) ->
            case group_children_checked(Entry) of
                {ok, Children} ->
                    {Nested, NestedFailed} = lookup_path(Children, Rest),
                    {Found ++ Nested, Failed orelse NestedFailed};
                error ->
                    {Found, true}
            end
        end,
        {[], false},
        matching_avps(Avps, Descriptor)
    );
lookup_path(_, _) ->
    {[], false}.

matching_avps(Avps, Descriptor) ->
    [
        Entry
     || Entry <- Avps,
        safe_header(Entry, Descriptor)
    ].

safe_header(Entry, Descriptor) ->
    try
        Header = header(Entry),
        Header#diameter_avp.code =:= maps:get(code, Descriptor) andalso
            vendor_number(Header#diameter_avp.vendor_id) =:= maps:get(vendor_id, Descriptor)
    catch
        _:_ -> false
    end.

vendor_number(undefined) -> 0;
vendor_number(Vendor) -> Vendor.

group_children_checked(Entry) ->
    try
        case header(Entry) of
            #diameter_avp{data = Children} when is_list(Children) -> {ok, Children};
            #diameter_avp{data = Binary} when is_binary(Binary) ->
                Children = diameter_codec:collect_avps(<<0:160, Binary/binary>>),
                case
                    lists:all(
                        fun
                            (#diameter_avp{data = D}) when is_binary(D) -> true;
                            (_) -> false
                        end,
                        Children
                    )
                of
                    true -> {ok, Children};
                    false -> error
                end;
            _ when is_list(Entry), length(Entry) > 1 -> {ok, tl(Entry)};
            _ ->
                error
        end
    catch
        _:_ -> error
    end.

decoded_value(Entry, Type) ->
    try
        Avp = header(Entry),
        Value =
            case Avp#diameter_avp.value of
                undefined -> Avp#diameter_avp.data;
                V -> V
            end,
        decode_value(Type, Value)
    catch
        _:_ -> error
    end.

decode_value(Type, Value) when Type =:= unsigned32; Type =:= enumerated ->
    decode_integer_value(Type, Value, 4);
decode_value(unsigned64, Value) ->
    decode_integer_value(unsigned64, Value, 8);
decode_value(integer32, Value) ->
    decode_signed_value(integer32, Value, 4);
decode_value(integer64, Value) ->
    decode_signed_value(integer64, Value, 8);
decode_value(float32, Value) ->
    decode_float_value(float32, Value);
decode_value(float64, Value) ->
    decode_float_value(float64, Value);
decode_value(Type, Value) when Type =:= octet_string; Type =:= utf8_string; Type =:= string ->
    case to_binary(Value) of
        {ok, Binary} when byte_size(Binary) =< 4096 ->
            case Type =/= utf8_string orelse valid_utf8(Binary) of
                true -> {ok, Binary};
                false -> error
            end;
        _ ->
            error
    end;
decode_value(_, _) ->
    error.

decode_integer_value(Type, Value, _Size) when is_integer(Value) ->
    valid_integer(Type, Value);
decode_integer_value(Type, <<Value:32/unsigned-big>>, 4) when
    Type =:= unsigned32; Type =:= enumerated
->
    valid_integer(Type, Value);
decode_integer_value(unsigned64, <<Value:64/unsigned-big>>, 8) ->
    valid_integer(unsigned64, Value);
decode_integer_value(_, _, _) ->
    error.

decode_signed_value(Type, Value, _Size) when is_integer(Value) ->
    valid_integer(Type, Value);
decode_signed_value(integer32, <<Value:32/signed-big>>, 4) ->
    valid_integer(integer32, Value);
decode_signed_value(integer64, <<Value:64/signed-big>>, 8) ->
    valid_integer(integer64, Value);
decode_signed_value(_, _, _) ->
    error.

decode_float_value(_Type, Value) when is_float(Value) ->
    {ok, Value};
decode_float_value(float32, <<Value:32/float-big>>) ->
    {ok, Value};
decode_float_value(float64, <<Value:64/float-big>>) ->
    {ok, Value};
decode_float_value(_, _) ->
    error.

predicate_value(equals, Actual, Expected, IgnoreCase) ->
    maybe_fold_actual(Actual, IgnoreCase) =:= Expected;
predicate_value(in, Actual, Expected, IgnoreCase) ->
    lists:member(maybe_fold_actual(Actual, IgnoreCase), Expected);
predicate_value(range, Actual, {Min, Max}, _IgnoreCase) ->
    is_number(Actual) andalso Actual >= Min andalso Actual =< Max;
predicate_value(prefix, Actual, Expected, IgnoreCase) ->
    text_predicate(prefix, Actual, Expected, IgnoreCase);
predicate_value(suffix, Actual, Expected, IgnoreCase) ->
    text_predicate(suffix, Actual, Expected, IgnoreCase);
predicate_value(regex, Actual, {Compiled, _Pattern}, _IgnoreCase) when
    is_binary(Actual),
    byte_size(Actual) =< 4096
->
    case
        re:run(Actual, Compiled, [
            {capture, none}, {match_limit, 100000}, {match_limit_recursion, 1000}
        ])
    of
        match -> true;
        _ -> false
    end;
predicate_value(_, _, _, _) ->
    false.

maybe_fold_actual(Actual, true) when is_binary(Actual) -> ascii_lower(Actual);
maybe_fold_actual(Actual, _IgnoreCase) -> Actual.

text_predicate(Kind, Actual0, Expected0, IgnoreCase) ->
    case {to_binary(Actual0), to_binary(Expected0)} of
        {{ok, Actual}, {ok, Expected}} when byte_size(Actual) =< 4096 ->
            A = maybe_fold(Actual, IgnoreCase),
            E = maybe_fold(Expected, IgnoreCase),
            case Kind of
                prefix ->
                    byte_size(A) >= byte_size(E) andalso
                        binary:part(A, 0, byte_size(E)) =:= E;
                suffix ->
                    byte_size(A) >= byte_size(E) andalso
                        binary:part(A, byte_size(A) - byte_size(E), byte_size(E)) =:= E
            end;
        _ ->
            false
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

avp_header(#diameter_avp{} = Avp) ->
    Avp;
avp_header([Avp | _]) ->
    avp_header(Avp);
avp_header(_) ->
    #diameter_avp{}.

avp_code(Avp) ->
    (avp_header(Avp))#diameter_avp.code.

avp_vendor(Avp) ->
    (avp_header(Avp))#diameter_avp.vendor_id.

avp_data(#diameter_avp{data = Data}) ->
    Data;
avp_data([#diameter_avp{data = Data} | _]) ->
    Data;
avp_data(_) ->
    undefined.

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

-module(opendsc_config).
-moduledoc "Startup-only configuration validation; diagnostics contain no raw entries.".
-export([bootstrap/1, decode/1, read_peers/1, identity/1]).

-spec bootstrap(map()) -> {ok,map()} | {error,map()}.
bootstrap(Input) ->
    Defaults = #{listen_port => 3868, vendor_id => 10415, tc_ms => 30000,
                 tw_ms => 30000, capx_timeout_ms => 5000, dpa_timeout_ms => 2000},
    try
        C = maps:merge(Defaults,Input),
        {ok, #{origin_host => diameter_identity(required(origin_host,C),origin_host),
               origin_realm => diameter_identity(required(origin_realm,C),origin_realm),
               listen_address => ip(required(listen_address,C),listen_address),
               peers_file => path(required(peers_file,C)),
               listen_port => integer(required(listen_port,C),listen_port,1,65535),
               vendor_id => integer(required(vendor_id,C),vendor_id,0,16#FFFFFFFF),
               tc_ms => positive(required(tc_ms,C),tc_ms),
               tw_ms => integer(required(tw_ms,C),tw_ms,6000,infinity),
               capx_timeout_ms => positive(required(capx_timeout_ms,C),capx_timeout_ms),
               dpa_timeout_ms => positive(required(dpa_timeout_ms,C),dpa_timeout_ms)}}
    catch
        throw:{invalid,K,R} ->
            {error,#{event => <<"config.bootstrap_invalid">>,setting => K,reason => R}}
    end.

-spec decode(binary() | iolist()) -> {ok,[map()],[map()]} | {error,map()}.
decode(Data) ->
    Parsed = try {ok,json:decode(iolist_to_binary(Data))}
             catch error:_ -> {error,invalid_json} end,
    case Parsed of
        {ok,#{<<"peers">> := Peers}} when is_list(Peers) ->
            entries(Peers,1,#{},#{},[],[]);
        {ok,_} -> file_error(invalid_structure);
        {error,R} -> file_error(R)
    end.

-spec read_peers(file:filename_all()) -> {ok,[map()],[map()]} | {error,map()}.
read_peers(Path) ->
    case file:read_file(Path) of
        {ok,Data} ->
            case decode(Data) of
                {ok,Ps,Ds} ->
                    {ok,Ps,Ds ++ [#{event => <<"config.peers_loaded">>,path => Path,
                                    loaded => length(Ps),skipped => length(Ds)}]};
                {error,D} -> {error,D#{path => Path}}
            end;
        {error,enoent} ->
            {ok,[],[#{event => <<"config.peers_file_missing">>,path => Path}]};
        {error,R} ->
            {error,#{event => <<"config.peers_file_read_failed">>,path => Path,reason => R}}
    end.

-spec identity(binary()) -> binary().
identity(Bin) -> string:lowercase(Bin).

entries([],_,_,_,Ps,Ds) -> {ok,lists:reverse(Ps),lists:reverse(Ds)};
entries([Entry|Rest],N,Ids,Hosts,Ps,Ds) ->
    try
        P = peer(Entry),
        Id = maps:get(id,P),
        Host = identity(maps:get(origin_host,P)),
        ensure(not maps:is_key(Id,Ids),id,duplicate_id),
        ensure(not maps:is_key(Host,Hosts),origin_host,duplicate_origin_host),
        entries(Rest,N+1,Ids#{Id => true},Hosts#{Host => true},[P|Ps],Ds)
    catch
        throw:{invalid,K,R} ->
            D = (diagnostic_context(Entry))#{event => <<"config.peer_invalid">>,
                                             index => N,field => K,reason => R},
            entries(Rest,N+1,Ids,Hosts,Ps,[D|Ds])
    end.

peer(E) when is_map(E) ->
    Allowed = [<<"id">>,<<"origin_host">>,<<"origin_realm">>,<<"direction">>,
               <<"address">>,<<"port">>,<<"local_address">>],
    case lists:sort(maps:keys(E) -- Allowed) of
        [] -> ok;
        [K|_] -> invalid(K,unknown_field)
    end,
    Direction = case required(<<"direction">>,E) of
                    <<"inbound">> -> inbound;
                    <<"outbound">> -> outbound;
                    _ -> invalid(direction,invalid_direction)
                end,
    P = #{id => nonempty(required(<<"id">>,E),id),
          origin_host => diameter_identity(required(<<"origin_host">>,E),origin_host),
          origin_realm => diameter_identity(required(<<"origin_realm">>,E),origin_realm),
          direction => Direction,address => ip(required(<<"address">>,E),address)},
    case Direction of
        inbound ->
            ensure(not maps:is_key(<<"port">>,E),port,forbidden_field),
            ensure(not maps:is_key(<<"local_address">>,E),local_address,forbidden_field),
            P;
        outbound ->
            P1 = P#{port => integer(required(<<"port">>,E),port,1,65535)},
            case maps:find(<<"local_address">>,E) of
                error -> P1;
                {ok,A} ->
                    Local = ip(A,local_address),
                    ensure(tuple_size(Local) =:= tuple_size(maps:get(address,P)),
                           local_address,address_family_mismatch),
                    P1#{local_address => Local}
            end
    end;
peer(_) -> invalid(entry,invalid_type).

diagnostic_context(E) when is_map(E) ->
    Fields = [{<<"id">>,peer_id,fun(V) -> nonempty(V,id) end},
              {<<"origin_host">>,configured_origin_host,
               fun(V) -> diameter_identity(V,origin_host) end},
              {<<"origin_realm">>,configured_origin_realm,
               fun(V) -> diameter_identity(V,origin_realm) end},
              {<<"address">>,remote_address,fun(V) -> ip(V,address) end},
              {<<"port">>,remote_port,fun(V) -> integer(V,port,1,65535) end},
              {<<"local_address">>,local_address,fun(V) -> ip(V,local_address) end}],
    Known = lists:foldl(fun({Key,Target,Validate},Acc) ->
        case maps:find(Key,E) of
            {ok,Value} ->
                try Acc#{Target => Validate(Value)}
                catch throw:{invalid,_,_} -> Acc end;
            error -> Acc
        end
    end,#{identity_source => configuration},Fields),
    case maps:get(<<"direction">>,E,undefined) of
        <<"outbound">> -> Known#{role => initiator,direction => outbound};
        <<"inbound">> -> Known#{role => responder,direction => inbound};
        _ -> Known
    end;
diagnostic_context(_) -> #{}.

required(K,C) ->
    case maps:find(K,C) of {ok,V} -> V; error -> invalid(K,missing_field) end.
nonempty(B,_K) when is_binary(B), byte_size(B) > 0 -> B;
nonempty(_,K) -> invalid(K,invalid_string).
diameter_identity(B,K) ->
    _ = nonempty(B,K),
    ensure(byte_size(B) =< 255,K,invalid_identity),
    case re:run(B, <<"\\A(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)(?:\\.[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*\\.?\\z">>,
                [{capture,none}]) of
        match -> B;
        nomatch -> invalid(K,invalid_identity)
    end.
ip(B,K) when is_binary(B) ->
    case inet:parse_address(binary_to_list(B)) of
        {ok,A} -> A;
        {error,_} -> invalid(K,invalid_ip)
    end;
ip(_,K) -> invalid(K,invalid_ip).
path(B) when is_binary(B), byte_size(B) > 0 ->
    ensure(binary:match(B,<<0>>) =:= nomatch,peers_file,invalid_path),
    B;
path(L) when is_list(L), L =/= [] ->
    Converted = try unicode:characters_to_binary(L)
                catch error:badarg -> invalid(peers_file,invalid_path) end,
    case Converted of
        B when is_binary(B) -> path(B);
        _ -> invalid(peers_file,invalid_path)
    end;
path(_) -> invalid(peers_file,invalid_path).
positive(V,K) -> integer(V,K,1,infinity).
integer(V,_K,Min,Max) when is_integer(V), V >= Min, (Max =:= infinity orelse V =< Max) -> V;
integer(_,K,_,_) -> invalid(K,invalid_integer).
ensure(true,_,_) -> ok;
ensure(false,K,R) -> invalid(K,R).
-spec invalid(term(),term()) -> no_return().
invalid(K,R) -> throw({invalid,K,R}).
file_error(R) -> {error,#{event => <<"config.peers_file_invalid">>,reason => R}}.

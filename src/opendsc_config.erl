-module(opendsc_config).
-moduledoc <<
    "Startup-only configuration validation; diagnostics contain no raw entries.\n\n",
    "## Configuration\n\n",
    "| Parameter | Source | Type | Default | Valid values | Change class | Effect |\n",
    "| --- | --- | --- | --- | --- | --- | --- |\n",
    "| origin_host | bootstrap | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | cold | startup failure |\n",
    "| origin_realm | bootstrap | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | cold | startup failure |\n",
    "| listen_address | bootstrap | Literal IP address | required | IPv4 or IPv6 accepted by inet:parse_address/1 | cold | startup failure |\n",
    "| peers_file | bootstrap | Nonempty filesystem path | required | Nonempty path without NUL; a missing file warns and starts with no peers | cold | startup failure |\n",
    "| listen_port | bootstrap | Integer | 3868 | 1 through 65535 | cold | startup failure |\n",
    "| vendor_id | bootstrap | Integer | 10415 | 0 through 4294967295 | cold | startup failure |\n",
    "| tc_ms | bootstrap | Positive integer (ms) | 30000 | Greater than zero | cold | startup failure |\n",
    "| tw_ms | bootstrap | Integer (ms) | 30000 | 6000 or greater | cold | startup failure |\n",
    "| capx_timeout_ms | bootstrap | Positive integer (ms) | 5000 | Greater than zero | cold | startup failure |\n",
    "| dpa_timeout_ms | bootstrap | Positive integer (ms) | 2000 | Greater than zero | cold | startup failure |\n",
    "| alarm_startup_grace_ms | bootstrap | Integer (ms) | 60000 | 0 through 86400000 | cold | startup failure |\n",
    "| alarm_raise_debounce_ms | bootstrap | Integer (ms) | 30000 | 0 through 86400000 | cold | startup failure |\n",
    "| alarm_clear_debounce_ms | bootstrap | Integer (ms) | 30000 | 0 through 86400000 | cold | startup failure |\n",
    "| alarm_duplicate_quiet_ms | bootstrap | Integer (ms) | 300000 | 1 through 86400000 | cold | startup failure |\n",
    "| alarm_history_limit | bootstrap | Integer | 1000 | 1 through 100000 | cold | startup failure |\n",
    "| alarm_history_disk_limit | bootstrap | Integer | 100000 | 1 through 1000000 and at least alarm_history_limit | cold | startup failure |\n",
    "| alarm_history_path | bootstrap | Absolute filesystem path | required | Private Linux path outside the release | cold | startup failure |\n",
    "| alarm_memory_clear_threshold | bootstrap | Number | 0.6 | 0 through 1 and less than the os_mon raise threshold | cold | startup failure |\n",
    "| alarm_disk_clear_threshold | bootstrap | Number | 0.7 | 0 through 1 and less than the os_mon raise threshold | cold | startup failure |\n",
    "| peers[].id | peer_file | Nonempty string | required | Unique within the file; duplicate ids and unknown fields reject only that entry | cold | skip log entry |\n",
    "| peers[].origin_host | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot; duplicate hosts are case-insensitive | cold | skip log entry |\n",
    "| peers[].origin_realm | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | cold | skip log entry |\n",
    "| peers[].direction | peer_file | Enum | required | inbound or outbound; unknown JSON fields reject the entry | cold | skip log entry |\n",
    "| peers[].address | peer_file | Literal IP address | required | IPv4 or IPv6 accepted by inet:parse_address/1 | cold | skip log entry |\n",
    "| peers[].port | peer_file | Integer | required | Outbound only, 1 through 65535; forbidden for inbound peers | cold | skip log entry |\n",
    "| peers[].local_address | peer_file | Literal IP address | optional | Optional for outbound peers; forbidden inbound; family must match address | cold | skip log entry |\n",
    "| routes | peer_file | Array | [] | Optional array; non-array fails whole-file validation | cold | startup failure |\n",
    "| routes[].realm | peer_file | Diameter identity | required | Same identity policy as peer realms; first valid case-insensitive duplicate wins | cold | skip log entry |\n",
    "| routes[].peer_id | peer_file | Nonempty string | required | Exact id of a retained valid peer; unknown fields reject only that route | cold | skip log entry |\n"
>>.
-doc "Validated Diameter Origin-Host identifier; callers should preserve its nominal identity.".
-opaque host() :: binary().
-doc "Validated Diameter Origin-Realm identifier; callers should preserve its nominal identity.".
-opaque realm() :: binary().
-doc "Validated peer identifier from the startup peer file.".
-opaque peer_id() :: binary().
-doc "Normalized bootstrap settings returned by bootstrap/1 and used by the application supervision tree.".
-type config() :: #{
    origin_host := host(),
    origin_realm := realm(),
    listen_address := inet:ip_address(),
    peers_file := file:filename_all(),
    listen_port := 1..65535,
    vendor_id := 0..16#FFFFFFFF,
    tc_ms := pos_integer(),
    tw_ms := pos_integer(),
    capx_timeout_ms := pos_integer(),
    dpa_timeout_ms := pos_integer(),
    alarm_startup_grace_ms := non_neg_integer(),
    alarm_raise_debounce_ms := non_neg_integer(),
    alarm_clear_debounce_ms := non_neg_integer(),
    alarm_duplicate_quiet_ms := pos_integer(),
    alarm_history_limit := pos_integer(),
    alarm_history_disk_limit := pos_integer(),
    alarm_history_path => file:filename_all(),
    alarm_memory_clear_threshold := number(),
    alarm_disk_clear_threshold := number(),
    routes => [route()]
}.
-doc "Validated startup peer configuration decoded from the peer file.".
-type peer() :: #{
    id := peer_id(),
    origin_host := host(),
    origin_realm := realm(),
    direction := inbound | outbound,
    address := inet:ip_address(),
    port => 1..65535,
    local_address => inet:ip_address()
}.
-doc "Startup realm route referencing one retained configured peer.".
-type route() :: #{realm := realm(), peer_id := peer_id()}.
-doc "Coherently decoded startup peers and routes.".
-type operational() :: #{peers := [peer()], routes := [route()]}.
-export_type([config/0, host/0, peer/0, peer_id/0, realm/0, route/0, operational/0]).
-export([
    bootstrap/1,
    alarm_history/2,
    decode/1,
    read_peers/1,
    decode_operational/1,
    read_operational/1,
    valid_identity/1,
    identity/1,
    diameter_host/1,
    diameter_realm/1,
    identity_host/1,
    identity_realm/1,
    schema/0
]).

-doc "Return authoritative bootstrap and operational peer/route metadata. Introduced in 0.1.0. Routes added by unreleased F3 work.".
-spec schema() -> [map()].
schema() ->
    [
        bootstrap_schema(
            origin_host,
            <<"Diameter identity">>,
            none,
            required,
            <<"Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot">>,
            [opendsc_app, opendsc_config, opendsc_registry, opendsc_service]
        ),
        bootstrap_schema(
            origin_realm,
            <<"Diameter identity">>,
            none,
            required,
            <<"Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot">>,
            [opendsc_app, opendsc_config, opendsc_registry, opendsc_service]
        ),
        bootstrap_schema(
            listen_address,
            <<"Literal IP address">>,
            none,
            required,
            <<"IPv4 or IPv6 accepted by inet:parse_address/1">>,
            [opendsc_config, opendsc_service]
        ),
        bootstrap_schema(
            peers_file,
            <<"Nonempty filesystem path">>,
            none,
            required,
            <<"Nonempty path without NUL; a missing file warns and starts with no peers">>,
            [opendsc_app, opendsc_config]
        ),
        bootstrap_schema(
            listen_port,
            <<"Integer">>,
            none,
            3868,
            <<"1 through 65535">>,
            [opendsc_config, opendsc_service]
        ),
        bootstrap_schema(
            vendor_id,
            <<"Integer">>,
            none,
            10415,
            <<"0 through 4294967295">>,
            [opendsc_config, opendsc_service]
        ),
        bootstrap_schema(
            tc_ms,
            <<"Positive integer">>,
            <<"ms">>,
            30000,
            <<"Greater than zero">>,
            [opendsc_config, opendsc_registry, opendsc_service]
        ),
        bootstrap_schema(
            tw_ms,
            <<"Integer">>,
            <<"ms">>,
            30000,
            <<"6000 or greater">>,
            [opendsc_config, opendsc_registry, opendsc_service]
        ),
        bootstrap_schema(
            capx_timeout_ms,
            <<"Positive integer">>,
            <<"ms">>,
            5000,
            <<"Greater than zero">>,
            [opendsc_config, opendsc_registry, opendsc_service]
        ),
        bootstrap_schema(
            dpa_timeout_ms,
            <<"Positive integer">>,
            <<"ms">>,
            2000,
            <<"Greater than zero">>,
            [opendsc_config, opendsc_diameter_cb, opendsc_registry, opendsc_service]
        ),
        bootstrap_schema(
            alarm_startup_grace_ms,
            <<"Integer">>,
            <<"ms">>,
            60000,
            <<"0 through 86400000">>,
            [opendsc_alarm_conditions, opendsc_config]
        ),
        bootstrap_schema(
            alarm_raise_debounce_ms,
            <<"Integer">>,
            <<"ms">>,
            30000,
            <<"0 through 86400000">>,
            [opendsc_alarm_conditions, opendsc_config]
        ),
        bootstrap_schema(
            alarm_clear_debounce_ms,
            <<"Integer">>,
            <<"ms">>,
            30000,
            <<"0 through 86400000">>,
            [opendsc_alarm_conditions, opendsc_config]
        ),
        bootstrap_schema(
            alarm_duplicate_quiet_ms,
            <<"Integer">>,
            <<"ms">>,
            300000,
            <<"1 through 86400000">>,
            [opendsc_alarm_conditions, opendsc_config]
        ),
        bootstrap_schema(
            alarm_history_limit,
            <<"Integer">>,
            none,
            1000,
            <<"1 through 100000">>,
            [opendsc_alarm_store, opendsc_alarm_sup, opendsc_config]
        ),
        bootstrap_schema(
            alarm_history_disk_limit,
            <<"Integer">>,
            none,
            100000,
            <<"1 through 1000000 and at least alarm_history_limit">>,
            [opendsc_alarm_store, opendsc_alarm_sup, opendsc_config]
        ),
        bootstrap_schema(
            alarm_history_path,
            <<"Absolute filesystem path">>,
            none,
            required,
            <<"Private Linux path outside the release">>,
            [opendsc_alarm_store, opendsc_alarm_sup, opendsc_config]
        ),
        bootstrap_schema(
            alarm_memory_clear_threshold,
            <<"Number">>,
            none,
            0.6,
            <<"0 through 1 and less than the os_mon raise threshold">>,
            [opendsc_alarm_store, opendsc_config]
        ),
        bootstrap_schema(
            alarm_disk_clear_threshold,
            <<"Number">>,
            none,
            0.7,
            <<"0 through 1 and less than the os_mon raise threshold">>,
            [opendsc_alarm_store, opendsc_config]
        ),
        peer_schema(
            <<"peers[].id">>,
            <<"Nonempty string">>,
            none,
            required,
            <<"Unique within the file; duplicate ids and unknown fields reject only that entry">>,
            [opendsc_alarm_sup, opendsc_config, opendsc_registry, opendsc_routing]
        ),
        peer_schema(
            <<"peers[].origin_host">>,
            <<"Diameter identity">>,
            none,
            required,
            <<"Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot; duplicate hosts are case-insensitive">>,
            [opendsc_config, opendsc_registry, opendsc_routing]
        ),
        peer_schema(
            <<"peers[].origin_realm">>,
            <<"Diameter identity">>,
            none,
            required,
            <<"Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot">>,
            [opendsc_config, opendsc_registry]
        ),
        peer_schema(
            <<"peers[].direction">>,
            <<"Enum">>,
            none,
            required,
            <<"inbound or outbound; unknown JSON fields reject the entry">>,
            [opendsc_config, opendsc_registry, opendsc_service]
        ),
        peer_schema(
            <<"peers[].address">>,
            <<"Literal IP address">>,
            none,
            required,
            <<"IPv4 or IPv6 accepted by inet:parse_address/1">>,
            [opendsc_config, opendsc_registry, opendsc_service]
        ),
        peer_schema(
            <<"peers[].port">>,
            <<"Integer">>,
            none,
            required,
            <<"Outbound only, 1 through 65535; forbidden for inbound peers">>,
            [opendsc_config, opendsc_registry, opendsc_service]
        ),
        peer_schema(
            <<"peers[].local_address">>,
            <<"Literal IP address">>,
            none,
            optional,
            <<"Optional for outbound peers; forbidden inbound; family must match address">>,
            [opendsc_config, opendsc_registry, opendsc_service]
        ),
        schema_entry(
            routes,
            peer_file,
            <<"Array">>,
            none,
            [],
            <<"Optional array; non-array fails whole-file validation">>,
            startup_failure,
            [
                opendsc_alarm_conditions,
                opendsc_alarm_sup,
                opendsc_app,
                opendsc_config,
                opendsc_registry,
                opendsc_service
            ]
        ),
        peer_schema(
            <<"routes[].realm">>,
            <<"Diameter identity">>,
            none,
            required,
            <<"Same identity policy as peer realms; first valid case-insensitive duplicate wins">>,
            [
                opendsc_alarm_conditions,
                opendsc_alarm_sup,
                opendsc_config,
                opendsc_registry,
                opendsc_routing
            ]
        ),
        peer_schema(
            <<"routes[].peer_id">>,
            <<"Nonempty string">>,
            none,
            required,
            <<"Exact id of a retained valid peer; unknown fields reject only that route">>,
            [
                opendsc_alarm_conditions,
                opendsc_config,
                opendsc_diameter_cb,
                opendsc_registry,
                opendsc_routing
            ]
        )
    ].

bootstrap_schema(Parameter, Type, Unit, Default, ValidValues, Readers) ->
    schema_entry(
        Parameter,
        bootstrap,
        Type,
        Unit,
        Default,
        ValidValues,
        startup_failure,
        Readers
    ).

peer_schema(Parameter, Type, Unit, Default, ValidValues, Readers) ->
    schema_entry(
        Parameter,
        peer_file,
        Type,
        Unit,
        Default,
        ValidValues,
        skip_log_entry,
        Readers
    ).

schema_entry(Parameter, Source, Type, Unit, Default, ValidValues, InvalidEffect, Readers) ->
    #{
        parameter => Parameter,
        source => Source,
        type => Type,
        unit => Unit,
        default => Default,
        valid_values => ValidValues,
        change_class => cold,
        invalid_effect => InvalidEffect,
        readers => Readers
    }.

-doc "Validate bootstrap values and return normalized settings; invalid settings return a structured startup error. Introduced in 0.1.0.".
-spec bootstrap(map()) -> {ok, config()} | {error, map()}.
bootstrap(Input) ->
    Defaults = #{
        listen_port => 3868,
        vendor_id => 10415,
        tc_ms => 30000,
        tw_ms => 30000,
        capx_timeout_ms => 5000,
        dpa_timeout_ms => 2000,
        alarm_startup_grace_ms => 60000,
        alarm_raise_debounce_ms => 30000,
        alarm_clear_debounce_ms => 30000,
        alarm_duplicate_quiet_ms => 300000,
        alarm_history_limit => 1000,
        alarm_history_disk_limit => 100000,
        alarm_memory_clear_threshold => 0.6,
        alarm_disk_clear_threshold => 0.7
    },
    try
        C = maps:merge(Defaults, Input),
        Validated = #{
            origin_host => host_identity(required(origin_host, C), origin_host),
            origin_realm => realm_identity(required(origin_realm, C), origin_realm),
            listen_address => ip(required(listen_address, C), listen_address),
            peers_file => path(required(peers_file, C)),
            listen_port => integer(required(listen_port, C), listen_port, 1, 65535),
            vendor_id => integer(required(vendor_id, C), vendor_id, 0, 16#FFFFFFFF),
            tc_ms => positive(required(tc_ms, C), tc_ms),
            tw_ms => integer(required(tw_ms, C), tw_ms, 6000, infinity),
            capx_timeout_ms => positive(required(capx_timeout_ms, C), capx_timeout_ms),
            dpa_timeout_ms => positive(required(dpa_timeout_ms, C), dpa_timeout_ms),
            alarm_startup_grace_ms => integer(
                required(alarm_startup_grace_ms, C), alarm_startup_grace_ms, 0, 86400000
            ),
            alarm_raise_debounce_ms => integer(
                required(alarm_raise_debounce_ms, C), alarm_raise_debounce_ms, 0, 86400000
            ),
            alarm_clear_debounce_ms => integer(
                required(alarm_clear_debounce_ms, C), alarm_clear_debounce_ms, 0, 86400000
            ),
            alarm_duplicate_quiet_ms => integer(
                required(alarm_duplicate_quiet_ms, C), alarm_duplicate_quiet_ms, 1, 86400000
            ),
            alarm_history_limit => integer(
                required(alarm_history_limit, C), alarm_history_limit, 1, 100000
            ),
            alarm_memory_clear_threshold => clear_threshold(
                required(alarm_memory_clear_threshold, C),
                alarm_memory_clear_threshold,
                system_memory_high_watermark
            ),
            alarm_disk_clear_threshold => clear_threshold(
                required(alarm_disk_clear_threshold, C),
                alarm_disk_clear_threshold,
                disk_almost_full_threshold
            )
        },
        DiskLimit = integer(
            required(alarm_history_disk_limit, C),
            alarm_history_disk_limit,
            maps:get(alarm_history_limit, Validated),
            1000000
        ),
        {ok,
            maps:merge(
                Validated#{alarm_history_disk_limit => DiskLimit},
                maps:with([alarm_history_path], C)
            )}
    catch
        throw:{invalid, K, R} ->
            {error, #{event => <<"config.bootstrap_invalid">>, setting => K, reason => R}}
    end.

-doc "Validate F5 history configuration against the actual release root before enabling F5. Introduced in 0.1.0. Unreleased F5 addition.".
-spec alarm_history(map(), file:filename_all() | undefined) -> {ok, map()} | {error, map()}.
alarm_history(Input, ReleaseRoot) ->
    case os:type() of
        {unix, linux} ->
            case maps:find(alarm_history_path, Input) of
                error ->
                    history_config_error(missing_field);
                {ok, Path} ->
                    case opendsc_alarm_history_path:validate(Path, ReleaseRoot) of
                        ok ->
                            {ok, #{
                                alarm_history_path => Path,
                                alarm_history_release_root => ReleaseRoot
                            }};
                        {error, Reason} ->
                            history_config_error(Reason)
                    end
            end;
        _ ->
            history_config_error(unsupported_platform)
    end.

history_config_error(Reason) ->
    {error, #{
        event => <<"config.bootstrap_invalid">>,
        setting => alarm_history_path,
        reason => Reason
    }}.

-doc "Decode peer JSON, retaining valid entries and diagnostics for rejected entries; malformed top-level data returns an error. Introduced in 0.1.0.".
-spec decode(binary() | iolist()) -> {ok, [peer()], [map()]} | {error, map()}.
decode(Data) ->
    case decode_operational(Data) of
        {ok, #{peers := Peers}, Ds} ->
            {ok, Peers, [D || #{event := E} = D <- Ds, E =:= <<"config.peer_invalid">>]};
        Error ->
            Error
    end.

-doc "Decode peers and optional routes once; reject whole-file structure and skip invalid individual entries. Introduced in 0.1.0. Unreleased F3 addition.".
-spec decode_operational(binary() | iolist()) -> {ok, operational(), [map()]} | {error, map()}.
decode_operational(Data) ->
    Parsed =
        try
            {ok, json:decode(iolist_to_binary(Data))}
        catch
            error:_ -> {error, invalid_json}
        end,
    case Parsed of
        {ok, #{<<"peers">> := Peers} = Root} when is_list(Peers) ->
            case maps:get(<<"routes">>, Root, []) of
                Routes when is_list(Routes) ->
                    {ok, Ps, Ds} = entries(Peers, 1, #{}, #{}, [], []),
                    {Rs, RDs} = route_entries(Routes, Ps, 1, #{}, [], []),
                    {ok, #{peers => Ps, routes => Rs}, Ds ++ RDs};
                _ ->
                    file_error(invalid_structure)
            end;
        {ok, _} ->
            file_error(invalid_structure);
        {error, R} ->
            file_error(R)
    end.

-doc "Read one operational file; missing files retain F1's empty startup warning. Introduced in 0.1.0. Unreleased F3 addition.".
-spec read_operational(file:filename_all()) -> {ok, operational(), [map()]} | {error, map()}.
read_operational(Path) ->
    case file:read_file(Path) of
        {ok, Data} ->
            case decode_operational(Data) of
                {ok, #{peers := Ps, routes := Rs} = Operational, Ds} ->
                    PeerSkipped = length([D || #{event := <<"config.peer_invalid">>} = D <- Ds]),
                    RouteSkipped = length(Ds) - PeerSkipped,
                    {ok, Operational,
                        [D#{path => Path} || D <- Ds] ++
                            [
                                #{
                                    event => <<"config.peers_loaded">>,
                                    path => Path,
                                    loaded => length(Ps),
                                    skipped => PeerSkipped
                                },
                                #{
                                    event => <<"config.routes_loaded">>,
                                    path => Path,
                                    loaded => length(Rs),
                                    skipped => RouteSkipped
                                }
                            ]};
                {error, D} ->
                    {error, D#{path => Path}}
            end;
        {error, enoent} ->
            {ok, #{peers => [], routes => []}, [
                #{event => <<"config.peers_file_missing">>, path => Path}
            ]};
        {error, R} ->
            {error, #{event => <<"config.peers_file_read_failed">>, path => Path, reason => R}}
    end.

-doc "Check a routing identity using the same syntax/size policy as configured identities. Introduced in 0.1.0. Unreleased F3 addition.".
-spec valid_identity(term()) -> boolean().
valid_identity(Value) ->
    try
        _ = diameter_identity(Value, identity),
        true
    catch
        throw:{invalid, _, _} -> false
    end.

route_entries([], _, _, _, Rs, Ds) ->
    {lists:reverse(Rs), lists:reverse(Ds)};
route_entries([Entry | Rest], Peers, N, Seen, Rs, Ds) ->
    try
        ensure(is_map(Entry), entry, invalid_entry),
        ensure(maps:keys(Entry) -- [<<"realm">>, <<"peer_id">>] =:= [], entry, unknown_field),
        Realm = realm_identity(route_required(<<"realm">>, realm, Entry), realm),
        Id = route_required(<<"peer_id">>, peer_id, Entry),
        ensure(is_binary(Id) andalso byte_size(Id) > 0, peer_id, invalid_peer_id),
        ensure(lists:any(fun(#{id := P}) -> P =:= Id end, Peers), peer_id, unknown_peer),
        Key = identity_realm(Realm),
        ensure(not maps:is_key(Key, Seen), realm, duplicate_realm),
        route_entries(
            Rest,
            Peers,
            N + 1,
            Seen#{Key => true},
            [#{realm => Realm, peer_id => Id} | Rs],
            Ds
        )
    catch
        throw:{invalid, Field, Reason} ->
            D = #{
                event => <<"config.route_invalid">>, index => N, field => Field, reason => Reason
            },
            route_entries(Rest, Peers, N + 1, Seen, Rs, [D | Ds])
    end.

route_required(Key, Field, Entry) ->
    case maps:find(Key, Entry) of
        {ok, Value} -> Value;
        error -> invalid(Field, missing_field)
    end.

-doc "Read and decode the peer file; a missing file produces an empty peer list and warning diagnostic. Introduced in 0.1.0.".
-spec read_peers(file:filename_all()) -> {ok, [peer()], [map()]} | {error, map()}.
read_peers(Path) ->
    case file:read_file(Path) of
        {ok, Data} ->
            case decode(Data) of
                {ok, Ps, Ds} ->
                    {ok, Ps,
                        Ds ++
                            [
                                #{
                                    event => <<"config.peers_loaded">>,
                                    path => Path,
                                    loaded => length(Ps),
                                    skipped => length(Ds)
                                }
                            ]};
                {error, D} ->
                    {error, D#{path => Path}}
            end;
        {error, enoent} ->
            {ok, [], [#{event => <<"config.peers_file_missing">>, path => Path}]};
        {error, R} ->
            {error, #{event => <<"config.peers_file_read_failed">>, path => Path, reason => R}}
    end.

-doc "Lowercase an already validated Diameter identity for case-insensitive comparison. Introduced in 0.1.0.".
-spec identity(binary()) -> binary().
identity(Bin) -> string:lowercase(Bin).

-doc "Carry an observed Diameter Origin-Host as a host identifier without changing its bytes; admission still validates it against configured peers. Introduced in 0.1.0.".
-spec diameter_host(binary()) -> host().
diameter_host(Bin) -> Bin.

-doc "Carry an observed Diameter Origin-Realm as a realm identifier without changing its bytes; admission still validates it against configured peers. Introduced in 0.1.0.".
-spec diameter_realm(binary()) -> realm().
diameter_realm(Bin) -> Bin.

-doc "Lowercase an already validated Diameter host for case-insensitive comparison without changing its identifier type. Introduced in 0.1.0.".
-spec identity_host(host()) -> host().
identity_host(Bin) -> string:lowercase(Bin).

-doc "Lowercase an already validated Diameter realm for case-insensitive comparison without changing its identifier type. Introduced in 0.1.0.".
-spec identity_realm(realm()) -> realm().
identity_realm(Bin) -> string:lowercase(Bin).

-spec host_identity(binary(), atom()) -> host().
host_identity(Bin, Key) -> diameter_identity(Bin, Key).

-spec realm_identity(binary(), atom()) -> realm().
realm_identity(Bin, Key) -> diameter_identity(Bin, Key).

-spec peer_identifier(binary(), atom()) -> peer_id().
peer_identifier(Bin, Key) -> nonempty(Bin, Key).

-spec entries(list(), pos_integer(), map(), map(), [peer()], [map()]) ->
    {ok, [peer()], [map()]}.
entries([], _, _, _, Ps, Ds) ->
    {ok, lists:reverse(Ps), lists:reverse(Ds)};
entries([Entry | Rest], N, Ids, Hosts, Ps, Ds) ->
    try
        P = peer(Entry),
        Id = maps:get(id, P),
        Host = identity(maps:get(origin_host, P)),
        ensure(not maps:is_key(Id, Ids), id, duplicate_id),
        ensure(not maps:is_key(Host, Hosts), origin_host, duplicate_origin_host),
        entries(Rest, N + 1, Ids#{Id => true}, Hosts#{Host => true}, [P | Ps], Ds)
    catch
        throw:{invalid, K, R} ->
            D = (diagnostic_context(Entry))#{
                event => <<"config.peer_invalid">>,
                index => N,
                field => K,
                reason => R
            },
            entries(Rest, N + 1, Ids, Hosts, Ps, [D | Ds])
    end.

peer(E) when is_map(E) ->
    Allowed = [
        <<"id">>,
        <<"origin_host">>,
        <<"origin_realm">>,
        <<"direction">>,
        <<"address">>,
        <<"port">>,
        <<"local_address">>
    ],
    case lists:sort(maps:keys(E) -- Allowed) of
        [] -> ok;
        [K | _] -> invalid(K, unknown_field)
    end,
    Direction =
        case required(<<"direction">>, E) of
            <<"inbound">> -> inbound;
            <<"outbound">> -> outbound;
            _ -> invalid(direction, invalid_direction)
        end,
    P = #{
        id => peer_identifier(required(<<"id">>, E), id),
        origin_host => host_identity(required(<<"origin_host">>, E), origin_host),
        origin_realm => realm_identity(required(<<"origin_realm">>, E), origin_realm),
        direction => Direction,
        address => ip(required(<<"address">>, E), address)
    },
    case Direction of
        inbound ->
            ensure(not maps:is_key(<<"port">>, E), port, forbidden_field),
            ensure(not maps:is_key(<<"local_address">>, E), local_address, forbidden_field),
            P;
        outbound ->
            P1 = P#{port => integer(required(<<"port">>, E), port, 1, 65535)},
            case maps:find(<<"local_address">>, E) of
                error ->
                    P1;
                {ok, A} ->
                    Local = ip(A, local_address),
                    ensure(
                        tuple_size(Local) =:= tuple_size(maps:get(address, P)),
                        local_address,
                        address_family_mismatch
                    ),
                    P1#{local_address => Local}
            end
    end;
peer(_) ->
    invalid(entry, invalid_type).

diagnostic_context(E) when is_map(E) ->
    Fields = [
        {<<"id">>, peer_id, fun(V) -> nonempty(V, id) end},
        {<<"origin_host">>, configured_origin_host, fun(V) -> diameter_identity(V, origin_host) end},
        {<<"origin_realm">>, configured_origin_realm, fun(V) ->
            diameter_identity(V, origin_realm)
        end},
        {<<"address">>, remote_address, fun(V) -> ip(V, address) end},
        {<<"port">>, remote_port, fun(V) -> integer(V, port, 1, 65535) end},
        {<<"local_address">>, local_address, fun(V) -> ip(V, local_address) end}
    ],
    Known = lists:foldl(
        fun({Key, Target, Validate}, Acc) ->
            case maps:find(Key, E) of
                {ok, Value} ->
                    try
                        Acc#{Target => Validate(Value)}
                    catch
                        throw:{invalid, _, _} -> Acc
                    end;
                error ->
                    Acc
            end
        end,
        #{identity_source => configuration},
        Fields
    ),
    case maps:get(<<"direction">>, E, undefined) of
        <<"outbound">> -> Known#{role => initiator, direction => outbound};
        <<"inbound">> -> Known#{role => responder, direction => inbound};
        _ -> Known
    end;
diagnostic_context(_) ->
    #{}.

required(K, C) ->
    case maps:find(K, C) of
        {ok, V} -> V;
        error -> invalid(K, missing_field)
    end.
nonempty(B, _K) when is_binary(B), byte_size(B) > 0 -> B;
nonempty(_, K) -> invalid(K, invalid_string).
diameter_identity(B, K) ->
    _ = nonempty(B, K),
    ensure(byte_size(B) =< 255, K, invalid_identity),
    case
        re:run(
            B,
            <<"\\A(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)(?:\\.[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*\\.?\\z">>,
            [{capture, none}]
        )
    of
        match -> B;
        nomatch -> invalid(K, invalid_identity)
    end.
ip(B, K) when is_binary(B) ->
    case inet:parse_address(binary_to_list(B)) of
        {ok, A} -> A;
        {error, _} -> invalid(K, invalid_ip)
    end;
ip(_, K) ->
    invalid(K, invalid_ip).
path(B) when is_binary(B), byte_size(B) > 0 ->
    ensure(binary:match(B, <<0>>) =:= nomatch, peers_file, invalid_path),
    B;
path(L) when is_list(L), L =/= [] ->
    Converted =
        try
            unicode:characters_to_binary(L)
        catch
            error:badarg -> invalid(peers_file, invalid_path)
        end,
    case Converted of
        B when is_binary(B) -> path(B);
        _ -> invalid(peers_file, invalid_path)
    end;
path(_) ->
    invalid(peers_file, invalid_path).
positive(V, K) -> integer(V, K, 1, infinity).
integer(V, _K, Min, Max) when is_integer(V), V >= Min, (Max =:= infinity orelse V =< Max) -> V;
integer(_, K, _, _) -> invalid(K, invalid_integer).
clear_threshold(Value, Key, RaiseKey) ->
    Raise = application:get_env(os_mon, RaiseKey, 0.8),
    EffectiveRaise =
        case is_number(Raise) andalso Raise >= 0 andalso Raise =< 1 of
            true when RaiseKey =:= disk_almost_full_threshold -> round(Raise * 100) / 100;
            true -> Raise;
            false -> invalid(Key, invalid_threshold)
        end,
    case
        is_number(Value) andalso Value >= 0 andalso Value =< 1 andalso
            Value < EffectiveRaise
    of
        true -> Value;
        false -> invalid(Key, invalid_threshold)
    end.
ensure(true, _, _) -> ok;
ensure(false, K, R) -> invalid(K, R).
-spec invalid(term(), term()) -> no_return().
invalid(K, R) -> throw({invalid, K, R}).
file_error(R) -> {error, #{event => <<"config.peers_file_invalid">>, reason => R}}.

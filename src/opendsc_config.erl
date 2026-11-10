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
    "| listen_device | bootstrap | Linux interface or VRF device name | optional | 1 to 15 bytes, no slash or whitespace; binds the TCP listener to the device (SO_BINDTODEVICE) | cold | startup failure |\n",
    "| tcp_listeners | bootstrap | Array of listener maps | [] | Each map has addresses (one literal IP), port (default 3868) and optional device; extra TCP listeners | cold | startup failure |\n",
    "| sctp_listeners | bootstrap | Array of listener maps | [] | Each map has addresses (one or two literal IPs of one family), port (default 3868) and optional device; SCTP is off when empty | cold | startup failure |\n",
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
    "| peers[].address | peer_file | Literal IP address | required | IPv4 or IPv6 accepted by inet:parse_address/1; exactly one of address or addresses | cold | skip log entry |\n",
    "| peers[].port | peer_file | Integer | required | Outbound only, 1 through 65535; forbidden for inbound peers | cold | skip log entry |\n",
    "| peers[].local_address | peer_file | Literal IP address | required | Required for every peer, inbound or outbound; exactly one of local_address or local_addresses; family must match address | cold | skip log entry |\n",
    "| peers[].addresses | peer_file | Array of literal IP addresses | none | SCTP only; one or two distinct addresses of one family; exclusive with address; count must equal local_addresses | cold | skip log entry |\n",
    "| peers[].local_addresses | peer_file | Array of literal IP addresses | none | SCTP only; one or two distinct addresses of one family; exclusive with local_address; inbound addresses must be listener addresses | cold | skip log entry |\n",
    "| peers[].transport | peer_file | Enum | tcp | tcp or sctp | cold | skip log entry |\n",
    "| peers[].bind_device | peer_file | Linux interface or VRF device name | optional | 1 to 15 bytes, no slash or whitespace; binds every socket of the peer to the device | cold | skip log entry |\n",
    "| peers[].sctp_parameters | peer_file | Nonempty string | optional | SCTP peers only; name of a sctp_parameter_sets entry or default; omitted selects the built-in default set | cold | skip log entry |\n",
    "| sctp_parameter_sets | peer_file | Object of named sets | #{} | Names other than default; keys heartbeat_ms 1-3600000, path_max_retrans 1-20, assoc_max_retrans 1-40, rto_initial_ms/rto_min_ms/rto_max_ms 1-3600000 with min <= initial <= max, sack_delay_ms 1-500; omitted keys take the default set | cold | skip log entry |\n",
    "| routes | peer_file | Array | [] | Optional array; non-array fails whole-file validation | cold | startup failure |\n",
    "| routes[].realm | peer_file | Diameter identity | required | Case-insensitive realm key; same Application-Id may have distinct ordered match expressions | cold | skip log entry |\n",
    "| routes[].peer_id | peer_file | Nonempty string | optional | Legacy alternative to peers; exact id of a retained valid peer | cold | skip log entry |\n",
    "| routes[].application_id | peer_file | Unsigned integer or wildcard | any | Omitted means any; otherwise 0 through 4294967295 | cold | skip log entry |\n",
    "| routes[].action | peer_file | Enum | relay | Relay only | cold | skip log entry |\n",
    "| routes[].peers | peer_file | Array of candidates | required with peer id alternative | Nonempty; at most four named-route candidates; unique exact retained peer IDs | cold | skip log entry |\n",
    "| routes[].peers[].priority | peer_file | Integer | 1 | 0 through 65535; higher priority wins | cold | skip log entry |\n",
    "| routes[].peers[].weight | peer_file | Integer | 1 | 1 through 1000 | cold | skip log entry |\n",
    "| routes[].timeout_ms | peer_file | Integer (ms) | 1000 | 100 through 5000 per peer attempt | cold | skip log entry |\n",
    "| routes[].failover | peer_file | Object | #{on_timeout => false,result_codes => []} | Distinct base Result-Codes 3000 through 5999; connection failures always permit retry | cold | skip log entry |\n",
    "| routes[].match | peer_file | AVP expression | optional | Exact Application-Id required; 32 nodes, depth 8, path 8; dictionary resolution is deferred to routing | cold | skip log entry |\n",
    "| default_route | peer_file | Route object | optional | Same peer, timeout and failover rules; uncapped candidate count; AVP match forbidden | cold | skip log entry |\n"
>>.
-doc "Validated Diameter Origin-Host identifier; callers should preserve its nominal identity.".
-opaque host() :: binary().
-doc "Validated Diameter Origin-Realm identifier; callers should preserve its nominal identity.".
-opaque realm() :: binary().
-doc "Validated additional listener: one or two local addresses of one IP family, a port and an optional bound device.".
-type listener() :: #{
    addresses := [inet:ip_address()],
    port := 1..65535,
    device => binary()
}.
-doc "Validated peer identifier from the startup peer file.".
-opaque peer_id() :: binary().
-doc "Normalized bootstrap settings returned by bootstrap/1 and used by the application supervision tree.".
-type config() :: #{
    origin_host := host(),
    origin_realm := realm(),
    listen_address := inet:ip_address(),
    peers_file := file:filename_all(),
    listen_port := 1..65535,
    listen_device => binary(),
    tcp_listeners := [listener()],
    sctp_listeners := [listener()],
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
    routes => [route()],
    default_route => map() | undefined,
    application_dictionaries => map()
}.
-doc "Validated startup peer configuration decoded from the peer file.".
-type peer() :: #{
    id := peer_id(),
    origin_host := host(),
    origin_realm := realm(),
    direction := inbound | outbound,
    transport := tcp | sctp,
    address := inet:ip_address(),
    addresses := [inet:ip_address()],
    local_address := inet:ip_address(),
    local_addresses := [inet:ip_address()],
    port => 1..65535,
    bind_device => binary(),
    sctp_parameters => binary(),
    sctp_params => opendsc_sctp_params:params()
}.
-doc "Startup relay route keyed by realm and optionally Application-Id.".
-type route() :: #{
    realm := realm(),
    application_id := non_neg_integer() | any,
    action := relay,
    peers := [map()],
    match => map(),
    timeout_ms := 100..5000,
    failover := #{on_timeout := boolean(), result_codes := [3000..5999]}
}.
-doc "Coherently decoded startup peers and routes.".
-type operational() :: #{
    peers := [peer()],
    routes := [route()],
    default_route => map() | undefined
}.
-export_type([listener/0, config/0, host/0, peer/0, peer_id/0, realm/0, route/0, operational/0]).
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

-doc "Return authoritative bootstrap and operational peer/route metadata. Introduced in 0.1.0. F6 extends the unreleased route shape with Application-Id, AVP rules, pools and retry policy.".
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
            listen_device,
            <<"Linux interface or VRF device name">>,
            none,
            optional,
            <<"1 to 15 bytes, no slash or whitespace; binds the TCP listener to the device (SO_BINDTODEVICE)">>,
            [opendsc_config, opendsc_service]
        ),
        bootstrap_schema(
            tcp_listeners,
            <<"Array of listener maps">>,
            none,
            [],
            <<"Each map has addresses (one literal IP), port (default 3868) and optional device; extra TCP listeners">>,
            [opendsc_config, opendsc_service]
        ),
        bootstrap_schema(
            sctp_listeners,
            <<"Array of listener maps">>,
            none,
            [],
            <<"Each map has addresses (one or two literal IPs of one family), port (default 3868) and optional device; SCTP is off when empty">>,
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
            [opendsc_alarm_sup, opendsc_config, opendsc_registry, opendsc_routing, opendsc_service]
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
            <<"IPv4 or IPv6 accepted by inet:parse_address/1; exactly one of address or addresses">>,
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
            required,
            <<"Required for every peer, inbound or outbound; exactly one of local_address or local_addresses; family must match address">>,
            [opendsc_config, opendsc_registry, opendsc_service]
        ),
        peer_schema(
            <<"peers[].addresses">>,
            <<"Array of literal IP addresses">>,
            none,
            none,
            <<"SCTP only; one or two distinct addresses of one family; exclusive with address; count must equal local_addresses">>,
            [opendsc_config, opendsc_registry, opendsc_service]
        ),
        peer_schema(
            <<"peers[].local_addresses">>,
            <<"Array of literal IP addresses">>,
            none,
            none,
            <<"SCTP only; one or two distinct addresses of one family; exclusive with local_address; inbound addresses must be listener addresses">>,
            [opendsc_config, opendsc_registry, opendsc_service]
        ),
        peer_schema(
            <<"peers[].transport">>,
            <<"Enum">>,
            none,
            tcp,
            <<"tcp or sctp">>,
            [opendsc_config, opendsc_registry, opendsc_service]
        ),
        peer_schema(
            <<"peers[].bind_device">>,
            <<"Linux interface or VRF device name">>,
            none,
            optional,
            <<"1 to 15 bytes, no slash or whitespace; binds every socket of the peer to the device">>,
            [opendsc_config, opendsc_service]
        ),
        peer_schema(
            <<"peers[].sctp_parameters">>,
            <<"Nonempty string">>,
            none,
            optional,
            <<"SCTP peers only; name of a sctp_parameter_sets entry or default; omitted selects the built-in default set">>,
            [opendsc_config]
        ),
        peer_schema(
            sctp_parameter_sets,
            <<"Object of named sets">>,
            none,
            #{},
            <<"Names other than default; keys heartbeat_ms 1-3600000, path_max_retrans 1-20, assoc_max_retrans 1-40, rto_initial_ms/rto_min_ms/rto_max_ms 1-3600000 with min <= initial <= max, sack_delay_ms 1-500; omitted keys take the default set">>,
            [opendsc_config]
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
                opendsc_routing,
                opendsc_service
            ]
        ),
        peer_schema(
            <<"routes[].realm">>,
            <<"Diameter identity">>,
            none,
            required,
            <<"Case-insensitive realm key; same Application-Id may have distinct ordered match expressions">>,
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
            optional,
            <<"Legacy alternative to peers; exact id of a retained valid peer">>,
            [
                opendsc_alarm_conditions,
                opendsc_config,
                opendsc_diameter_cb,
                opendsc_registry,
                opendsc_routing
            ]
        ),
        peer_schema(
            <<"routes[].application_id">>,
            <<"Unsigned integer or wildcard">>,
            none,
            <<"any">>,
            <<"Omitted means any; otherwise 0 through 4294967295">>,
            [opendsc_config, opendsc_routing]
        ),
        peer_schema(
            <<"routes[].action">>,
            <<"Enum">>,
            none,
            <<"relay">>,
            <<"Relay only">>,
            [opendsc_config]
        ),
        peer_schema(
            <<"routes[].peers">>,
            <<"Array of candidates">>,
            none,
            required_with_peer_id_alternative,
            <<"Nonempty; at most four named-route candidates; unique exact retained peer IDs">>,
            [
                opendsc_alarm_conditions,
                opendsc_config,
                opendsc_diameter_cb,
                opendsc_registry,
                opendsc_routing
            ]
        ),
        peer_schema(
            <<"routes[].peers[].priority">>,
            <<"Integer">>,
            none,
            1,
            <<"0 through 65535; higher priority wins">>,
            [opendsc_config, opendsc_routing]
        ),
        peer_schema(
            <<"routes[].peers[].weight">>,
            <<"Integer">>,
            none,
            1,
            <<"1 through 1000">>,
            [opendsc_config, opendsc_routing]
        ),
        peer_schema(
            <<"routes[].timeout_ms">>,
            <<"Integer">>,
            <<"ms">>,
            1000,
            <<"100 through 5000 per peer attempt">>,
            [opendsc_config, opendsc_diameter_cb, opendsc_routing]
        ),
        peer_schema(
            <<"routes[].failover">>,
            <<"Object">>,
            none,
            #{on_timeout => false, result_codes => []},
            <<"Distinct base Result-Codes 3000 through 5999; connection failures always permit retry">>,
            [opendsc_config, opendsc_diameter_cb]
        ),
        peer_schema(
            <<"routes[].match">>,
            <<"AVP expression">>,
            none,
            optional,
            <<"Exact Application-Id required; 32 nodes, depth 8, path 8; dictionary resolution is deferred to routing">>,
            [opendsc_config, opendsc_routing]
        ),
        peer_schema(
            default_route,
            <<"Route object">>,
            none,
            optional,
            <<"Same peer, timeout and failover rules; uncapped candidate count; AVP match forbidden">>,
            [opendsc_app, opendsc_config, opendsc_routing, opendsc_service]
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
            tcp_listeners => listeners(maps:get(tcp_listeners, C, []), tcp_listeners, tcp),
            sctp_listeners => listeners(maps:get(sctp_listeners, C, []), sctp_listeners, sctp),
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
                maps:merge(
                    maps:with([alarm_history_path], C),
                    case maps:find(listen_device, C) of
                        {ok, D} -> #{listen_device => device_name(D, listen_device)};
                        error -> #{}
                    end
                )
            )}
    catch
        throw:{invalid, K, R} ->
            {error, #{event => <<"config.bootstrap_invalid">>, setting => K, reason => R}}
    end.

listeners(L, Key, Transport) when is_list(L) ->
    [listener(E, Key, Transport) || E <- L];
listeners(_, Key, _) ->
    invalid(Key, invalid_listener).

listener(E, Key, Transport) when is_map(E) ->
    ensure(maps:keys(E) -- [addresses, port, device] =:= [], Key, unknown_field),
    As = required(addresses, E),
    ensure(is_list(As) andalso As =/= [] andalso length(As) =< 2, Key, invalid_address_list),
    ensure(Transport =:= sctp orelse length(As) =:= 1, Key, array_requires_sctp),
    Ips = [ip(A, Key) || A <- As],
    ensure(length(lists:usort(Ips)) =:= length(Ips), Key, duplicate_address),
    ensure(length(lists:usort([tuple_size(A) || A <- Ips])) =:= 1, Key, address_family_mismatch),
    L = #{
        addresses => Ips,
        port => integer(maps:get(port, E, 3868), Key, 1, 65535)
    },
    case maps:find(device, E) of
        {ok, D} -> L#{device => device_name(D, Key)};
        error -> L
    end;
listener(_, Key, _) ->
    invalid(Key, invalid_listener).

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
                    Sets = parameter_sets(maps:get(<<"sctp_parameter_sets">>, Root, #{})),
                    {ok, Ps, Ds} = entries(Peers, 1, #{}, #{}, [], [], Sets),
                    {Rs, RDs} = route_entries(Routes, Ps, 1, #{}, [], []),
                    {Default, DefaultDiagnostics} = default_route(
                        maps:get(<<"default_route">>, Root, undefined), Ps
                    ),
                    {ok, #{peers => Ps, routes => Rs, default_route => Default},
                        set_diagnostics(maps:get(<<"sctp_parameter_sets">>, Root, #{}), Sets) ++
                            Ds ++ RDs ++ DefaultDiagnostics};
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
                    RouteSkipped = length([D || #{event := <<"config.route_invalid">>} = D <- Ds]),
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
            {ok, #{peers => [], routes => [], default_route => undefined}, [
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
        ensure(
            maps:keys(Entry) --
                [
                    <<"realm">>,
                    <<"application_id">>,
                    <<"action">>,
                    <<"peer_id">>,
                    <<"peers">>,
                    <<"match">>,
                    <<"timeout_ms">>,
                    <<"failover">>
                ] =:= [],
            entry,
            unknown_field
        ),
        Realm = realm_identity(route_required(<<"realm">>, realm, Entry), realm),
        ApplicationId = route_application_id(Entry),
        Action = route_action(Entry),
        RoutePeers = route_peers(Entry, Peers, true),
        Match = route_match(Entry),
        ensure(
            Match =:= undefined orelse ApplicationId =/= any,
            match,
            match_requires_application_id
        ),
        Key = {identity_realm(Realm), ApplicationId},
        ensure(
            not maps:get(unconditional, maps:get(Key, Seen, #{}), false) orelse
                Match =:= undefined,
            match,
            unconditional_route_must_be_last
        ),
        MatchKey = match_key(Match),
        KeyState = maps:get(Key, Seen, #{matches => #{}, unconditional => false}),
        ensure(
            not maps:is_key(MatchKey, maps:get(matches, KeyState)),
            match,
            case Match of
                undefined -> duplicate_route;
                _ -> duplicate_match
            end
        ),
        KeyState1 = KeyState#{
            matches => (maps:get(matches, KeyState))#{MatchKey => true},
            unconditional => Match =:= undefined
        },
        Route = #{
            realm => Realm,
            application_id => ApplicationId,
            action => Action,
            peers => RoutePeers,
            timeout_ms => route_timeout(Entry),
            failover => route_failover(Entry)
        },
        RetainedRoute =
            case Match of
                undefined -> Route;
                _ -> Route#{match => Match}
            end,
        route_entries(
            Rest,
            Peers,
            N + 1,
            Seen#{Key => KeyState1},
            [RetainedRoute | Rs],
            Ds
        )
    catch
        throw:{invalid, Field, Reason} ->
            D = #{
                event => <<"config.route_invalid">>, index => N, field => Field, reason => Reason
            },
            route_entries(Rest, Peers, N + 1, Seen, Rs, [D | Ds])
    end.

match_key(undefined) -> unconditional;
match_key(Match) -> Match.

route_required(Key, Field, Entry) ->
    case maps:find(Key, Entry) of
        {ok, Value} -> Value;
        error -> invalid(Field, missing_field)
    end.

route_application_id(Entry) ->
    case maps:find(<<"application_id">>, Entry) of
        error ->
            any;
        {ok, Id} ->
            ensure(
                is_integer(Id) andalso Id >= 0 andalso Id =< 16#FFFFFFFF,
                application_id,
                invalid_application_id
            ),
            Id
    end.

route_action(Entry) ->
    case maps:get(<<"action">>, Entry, <<"relay">>) of
        <<"relay">> -> relay;
        _ -> invalid(action, unsupported_action)
    end.

route_peers(Entry, ConfiguredPeers, Named) ->
    case {maps:find(<<"peer_id">>, Entry), maps:find(<<"peers">>, Entry)} of
        {{ok, Id}, error} ->
            [#{peer_id => configured_peer_id(Id, ConfiguredPeers), priority => 1, weight => 1}];
        {error, {ok, PeerEntries}} when is_list(PeerEntries), PeerEntries =/= [] ->
            case Named of
                true -> ensure(length(PeerEntries) =< 4, peers, too_many_peers);
                false -> ok
            end,
            route_peer_entries(PeerEntries, ConfiguredPeers, 1, #{}, []);
        {error, {ok, _}} ->
            invalid(peers, invalid_peer_list);
        {{ok, _}, {ok, _}} ->
            invalid(peers, conflicting_peer_fields);
        {error, error} ->
            invalid(peers, missing_field)
    end.

route_peer_entries([], _, _, _, Acc) ->
    lists:reverse(Acc);
route_peer_entries([Entry | Rest], ConfiguredPeers, Index, Seen, Acc) ->
    ensure(is_map(Entry), peers, invalid_peer_entry),
    ensure(
        maps:keys(Entry) -- [<<"peer_id">>, <<"priority">>, <<"weight">>] =:= [],
        peers,
        unknown_field
    ),
    Id = configured_peer_id(route_required(<<"peer_id">>, peer_id, Entry), ConfiguredPeers),
    ensure(not maps:is_key(Id, Seen), peers, duplicate_peer),
    Priority = route_integer(maps:get(<<"priority">>, Entry, 1), priority, 0, 65535),
    Weight = route_integer(maps:get(<<"weight">>, Entry, 1), weight, 1, 1000),
    route_peer_entries(
        Rest,
        ConfiguredPeers,
        Index + 1,
        Seen#{Id => true},
        [#{peer_id => Id, priority => Priority, weight => Weight} | Acc]
    ).

configured_peer_id(Id, ConfiguredPeers) ->
    ensure(is_binary(Id) andalso byte_size(Id) > 0, peer_id, invalid_peer_id),
    ensure(
        lists:any(fun(#{id := PeerId}) -> PeerId =:= Id end, ConfiguredPeers),
        peer_id,
        unknown_peer
    ),
    Id.

route_integer(Value, Field, Min, Max) ->
    ensure(is_integer(Value) andalso Value >= Min andalso Value =< Max, Field, invalid_integer),
    Value.

route_timeout(Entry) ->
    route_integer(maps:get(<<"timeout_ms">>, Entry, 1000), timeout_ms, 100, 5000).

route_failover(Entry) ->
    case maps:get(<<"failover">>, Entry, #{}) of
        Policy when is_map(Policy) ->
            ensure(
                maps:keys(Policy) -- [<<"on_timeout">>, <<"result_codes">>] =:= [],
                failover,
                unknown_field
            ),
            OnTimeout = maps:get(<<"on_timeout">>, Policy, false),
            ensure(is_boolean(OnTimeout), failover, invalid_on_timeout),
            Codes = maps:get(<<"result_codes">>, Policy, []),
            ensure(is_list(Codes), failover, invalid_result_codes),
            ensure(
                lists:all(fun(C) -> is_integer(C) andalso C >= 3000 andalso C =< 5999 end, Codes),
                failover,
                invalid_result_code
            ),
            ensure(length(lists:usort(Codes)) =:= length(Codes), failover, duplicate_result_code),
            #{on_timeout => OnTimeout, result_codes => Codes};
        _ ->
            invalid(failover, invalid_failover)
    end.

route_match(Entry) ->
    case maps:find(<<"match">>, Entry) of
        error ->
            undefined;
        {ok, Expr} ->
            {Normalized, _Nodes} = expression(Expr, 1, 0),
            Normalized
    end.

expression(Expr, Depth, Nodes) when is_map(Expr) ->
    ensure(Nodes < 32, match, too_many_nodes),
    ensure(Depth =< 8, match, expression_too_deep),
    case maps:keys(Expr) of
        [<<"all">>] -> expression_group(all, maps:get(<<"all">>, Expr), Depth, Nodes);
        [<<"any">>] -> expression_group(any, maps:get(<<"any">>, Expr), Depth, Nodes);
        _ -> expression_predicate(Expr, Nodes)
    end;
expression(_, _, _) ->
    invalid(match, invalid_expression).

expression_group(Kind, Children, Depth, Nodes) ->
    ensure(Depth =< 8, match, expression_too_deep),
    ensure(is_list(Children) andalso Children =/= [], match, empty_group),
    {Normalized, Count} = expression_children(Children, Depth + 1, Nodes + 1, []),
    {#{Kind => Normalized}, Count}.

expression_children([], _Depth, Nodes, Acc) ->
    {lists:reverse(Acc), Nodes};
expression_children([Child | Rest], Depth, Nodes, Acc) ->
    {Normalized, Count} = expression(Child, Depth, Nodes),
    expression_children(Rest, Depth, Count, [Normalized | Acc]).

expression_predicate(Expr, Nodes) ->
    Allowed = [<<"path">>, <<"operator">>, <<"value">>, <<"ignore_case">>],
    ensure(maps:keys(Expr) -- Allowed =:= [], match, unknown_expression_field),
    Path = route_path(route_required(<<"path">>, match, Expr)),
    Operator = route_operator(route_required(<<"operator">>, match, Expr)),
    IgnoreCase = maps:get(<<"ignore_case">>, Expr, false),
    ensure(is_boolean(IgnoreCase), match, invalid_ignore_case),
    ensure(
        not IgnoreCase orelse lists:member(Operator, [equals, in, prefix, suffix, regex]),
        match,
        incompatible_ignore_case
    ),
    HasValue = maps:is_key(<<"value">>, Expr),
    Value =
        case Operator of
            exists ->
                ensure(not HasValue andalso not IgnoreCase, match, unexpected_value);
            absent ->
                ensure(not HasValue andalso not IgnoreCase, match, unexpected_value);
            _ ->
                ensure(HasValue, match, missing_value),
                route_operator_value(Operator, maps:get(<<"value">>, Expr))
        end,
    Node =
        case Operator of
            exists -> #{path => Path, operator => Operator};
            absent -> #{path => Path, operator => Operator};
            _ -> #{path => Path, operator => Operator, value => Value}
        end,
    Node1 =
        case IgnoreCase of
            true -> Node#{ignore_case => true};
            false -> Node
        end,
    {Node1, Nodes + 1}.

route_path(Path) when is_list(Path), Path =/= [], length(Path) =< 8 ->
    [route_path_segment(Segment) || Segment <- Path];
route_path(_) ->
    invalid(match, invalid_path).

route_path_segment(Name) when is_binary(Name), byte_size(Name) > 0 ->
    Name;
route_path_segment(#{<<"vendor_id">> := Vendor, <<"code">> := Code} = Segment) ->
    ensure(
        maps:keys(Segment) -- [<<"vendor_id">>, <<"code">>] =:= [] andalso
            is_integer(Vendor) andalso Vendor >= 0 andalso Vendor =< 16#FFFFFFFF andalso
            is_integer(Code) andalso Code >= 0 andalso Code =< 16#FFFFFFFF,
        match,
        invalid_path_segment
    ),
    #{vendor_id => Vendor, code => Code};
route_path_segment(_) ->
    invalid(match, invalid_path_segment).

route_operator(<<"equals">>) -> equals;
route_operator(<<"in">>) -> in;
route_operator(<<"range">>) -> range;
route_operator(<<"prefix">>) -> prefix;
route_operator(<<"suffix">>) -> suffix;
route_operator(<<"regex">>) -> regex;
route_operator(<<"exists">>) -> exists;
route_operator(<<"absent">>) -> absent;
route_operator(_) -> invalid(match, unsupported_operator).

route_operator_value(equals, Value) ->
    ensure(route_json_scalar(Value), match, invalid_value),
    Value;
route_operator_value(in, Values) when is_list(Values), Values =/= [] ->
    ensure(lists:all(fun route_json_scalar/1, Values), match, invalid_value),
    Values;
route_operator_value(in, _) ->
    invalid(match, invalid_value);
route_operator_value(range, [Min, Max]) ->
    ensure(is_number(Min) andalso is_number(Max) andalso Min =< Max, match, invalid_range),
    [Min, Max];
route_operator_value(range, #{<<"min">> := Min, <<"max">> := Max} = Bounds) ->
    ensure(
        maps:keys(Bounds) -- [<<"min">>, <<"max">>] =:= [] andalso
            is_number(Min) andalso is_number(Max) andalso Min =< Max,
        match,
        invalid_range
    ),
    #{min => Min, max => Max};
route_operator_value(range, _) ->
    invalid(match, invalid_range);
route_operator_value(Op, Pattern) when Op =:= prefix; Op =:= suffix; Op =:= regex ->
    ensure(is_binary(Pattern), match, invalid_value),
    case Op of
        regex ->
            ensure(byte_size(Pattern) =< 256, match, regex_too_long),
            try re:compile(Pattern) of
                {ok, _} -> Pattern;
                {error, _} -> invalid(match, invalid_regex)
            catch
                _:_ -> invalid(match, invalid_regex)
            end;
        _ ->
            Pattern
    end.

route_json_scalar(Value) ->
    is_binary(Value) orelse is_integer(Value) orelse is_float(Value) orelse
        is_boolean(Value) orelse Value =:= null.

default_route(undefined, _) ->
    {undefined, []};
default_route(Entry, ConfiguredPeers) ->
    try
        ensure(is_map(Entry), default_route, invalid_entry),
        ensure(
            maps:keys(Entry) --
                [
                    <<"action">>,
                    <<"peer_id">>,
                    <<"peers">>,
                    <<"timeout_ms">>,
                    <<"failover">>
                ] =:= [],
            default_route,
            unknown_field
        ),
        Route = #{
            action => route_action(Entry),
            peers => route_peers(Entry, ConfiguredPeers, false),
            timeout_ms => route_timeout(Entry),
            failover => route_failover(Entry)
        },
        {Route, []}
    catch
        throw:{invalid, Field, Reason} ->
            {undefined, [
                #{
                    event => <<"config.route_invalid">>,
                    index => 0,
                    field => Field,
                    reason => Reason
                }
            ]}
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

-spec entries(list(), pos_integer(), map(), map(), [peer()], [map()], map()) ->
    {ok, [peer()], [map()]}.
entries([], _, _, _, Ps, Ds, _) ->
    {ok, lists:reverse(Ps), lists:reverse(Ds)};
entries([Entry | Rest], N, Ids, Hosts, Ps, Ds, Sets) ->
    try
        P = peer(Entry, Sets),
        Id = maps:get(id, P),
        Host = identity(maps:get(origin_host, P)),
        ensure(not maps:is_key(Id, Ids), id, duplicate_id),
        ensure(not maps:is_key(Host, Hosts), origin_host, duplicate_origin_host),
        entries(Rest, N + 1, Ids#{Id => true}, Hosts#{Host => true}, [P | Ps], Ds, Sets)
    catch
        throw:{invalid, K, R} ->
            D = (diagnostic_context(Entry))#{
                event => <<"config.peer_invalid">>,
                index => N,
                field => K,
                reason => R
            },
            entries(Rest, N + 1, Ids, Hosts, Ps, [D | Ds], Sets)
    end.

peer(E, Sets) when is_map(E) ->
    Allowed = [
        <<"id">>,
        <<"origin_host">>,
        <<"origin_realm">>,
        <<"direction">>,
        <<"transport">>,
        <<"address">>,
        <<"addresses">>,
        <<"port">>,
        <<"local_address">>,
        <<"local_addresses">>,
        <<"bind_device">>,
        <<"sctp_parameters">>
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
    Transport =
        case maps:get(<<"transport">>, E, <<"tcp">>) of
            <<"tcp">> -> tcp;
            <<"sctp">> -> sctp;
            _ -> invalid(transport, invalid_transport)
        end,
    Remote = address_side(
        {maps:find(<<"address">>, E), maps:find(<<"addresses">>, E)},
        <<"address">>,
        {address, addresses},
        Transport
    ),
    Local = address_side(
        {maps:find(<<"local_address">>, E), maps:find(<<"local_addresses">>, E)},
        <<"local_address">>,
        {local_address, local_addresses},
        Transport
    ),
    ensure(
        (is_list(maps:get(<<"addresses">>, E, none)) =:= is_list(maps:get(<<"local_addresses">>, E, none))),
        local_addresses,
        mixed_address_forms
    ),
    ensure(length(Remote) =:= length(Local), local_addresses, address_count_mismatch),
    ensure(
        length(lists:usort([tuple_size(A) || A <- Remote ++ Local])) =:= 1,
        local_address,
        address_family_mismatch
    ),
    P = #{
        id => peer_identifier(required(<<"id">>, E), id),
        origin_host => host_identity(required(<<"origin_host">>, E), origin_host),
        origin_realm => realm_identity(required(<<"origin_realm">>, E), origin_realm),
        direction => Direction,
        transport => Transport,
        address => hd(Remote),
        addresses => Remote,
        local_address => hd(Local),
        local_addresses => Local
    },
    P1 = device(E, P),
    P2 = sctp_parameters(E, Transport, Sets, P1),
    case Direction of
        inbound ->
            ensure(not maps:is_key(<<"port">>, E), port, forbidden_field),
            P2;
        outbound ->
            P2#{port => integer(required(<<"port">>, E), port, 1, 65535)}
    end;
peer(_, _) ->
    invalid(entry, invalid_type).

address_side(Found, Scalar, {ScalarKey, ArrayKey}, Transport) ->
    case Found of
        {{ok, _}, {ok, _}} ->
            invalid(ArrayKey, conflicting_fields);
        {error, error} ->
            invalid(Scalar, missing_field);
        {{ok, A}, error} ->
            [ip(A, ScalarKey)];
        {error, {ok, L}} ->
            ensure(Transport =:= sctp, ArrayKey, array_requires_sctp),
            ensure(is_list(L) andalso L =/= [] andalso length(L) =< 2, ArrayKey, invalid_address_list),
            As = [ip(A, ArrayKey) || A <- L],
            ensure(length(lists:usort(As)) =:= length(As), ArrayKey, duplicate_address),
            As
    end.

device(E, P) ->
    case maps:find(<<"bind_device">>, E) of
        error ->
            P;
        {ok, D} ->
            P#{bind_device => device_name(D, bind_device)}
    end.

-spec device_name(term(), atom()) -> binary().
device_name(D, K) when is_binary(D), byte_size(D) >= 1, byte_size(D) =< 15 ->
    ensure(
        re:run(D, <<"[/\\s\\x00]">>, [{capture, none}]) =:= nomatch,
        K,
        invalid_device
    ),
    D;
device_name(_, K) ->
    invalid(K, invalid_device).

sctp_parameters(E, Transport, Sets, P) ->
    case {maps:find(<<"sctp_parameters">>, E), Transport} of
        {{ok, _}, tcp} ->
            invalid(sctp_parameters, forbidden_field);
        {error, tcp} ->
            P;
        {error, sctp} ->
            Params = opendsc_sctp_params:default(),
            P#{sctp_params => Params};
        {{ok, Name}, sctp} ->
            ensure(is_binary(Name) andalso Name =/= <<>>, sctp_parameters, invalid_string),
            case maps:find(Name, Sets#{<<"default">> => {ok, opendsc_sctp_params:default()}}) of
                {ok, {ok, Params}} ->
                    P#{sctp_parameters => Name, sctp_params => Params};
                {ok, {error, _}} ->
                    invalid(sctp_parameters, invalid_parameter_set);
                error ->
                    invalid(sctp_parameters, unknown_parameter_set)
            end
    end.

set_diagnostics(Raw, Sets) when is_map(Raw) ->
    Invalid = [
        #{
            event => <<"config.sctp_parameter_set_invalid">>,
            set => Name,
            field => Field,
            reason => Reason
        }
     || {Name, {error, {Field, Reason}}} <- maps:to_list(Sets)
    ],
    Reserved =
        case maps:is_key(<<"default">>, Raw) of
            true ->
                [
                    #{
                        event => <<"config.sctp_parameter_set_invalid">>,
                        set => <<"default">>,
                        field => <<"default">>,
                        reason => reserved_name
                    }
                ];
            false ->
                []
        end,
    Reserved ++ Invalid;
set_diagnostics(_, _) ->
    [].

parameter_sets(Sets) when is_map(Sets) ->
    maps:map(fun(_, V) -> opendsc_sctp_params:validate(V) end, maps:remove(<<"default">>, Sets));
parameter_sets(_) ->
    #{}.

diagnostic_context(E) when is_map(E) ->
    Fields = [
        {<<"id">>, peer_id, fun(V) -> nonempty(V, id) end},
        {<<"origin_host">>, configured_origin_host, fun(V) -> diameter_identity(V, origin_host) end},
        {<<"origin_realm">>, configured_origin_realm, fun(V) ->
            diameter_identity(V, origin_realm)
        end},
        {<<"address">>, remote_address, fun(V) -> ip(V, address) end},
        {<<"port">>, remote_port, fun(V) -> integer(V, port, 1, 65535) end},
        {<<"local_address">>, local_address, fun(V) -> ip(V, local_address) end},
        {<<"transport">>, transport, fun
            (<<"tcp">>) -> tcp;
            (<<"sctp">>) -> sctp;
            (_) -> invalid(transport, invalid_transport)
        end},
        {<<"bind_device">>, bind_device, fun(V) -> device_name(V, bind_device) end}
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

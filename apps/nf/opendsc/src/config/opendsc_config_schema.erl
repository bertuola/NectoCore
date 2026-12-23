-module(opendsc_config_schema).
-moduledoc <<
    "Strict F10 bootstrap and schema-1 operational validation.\n",
    "Each peer specifies its local endpoint; no endpoint is guessed.\n",
    "Pure validation performs no filesystem writes or network operations.\n\n",
    "Until the DOIC authority startup gate is implemented, a wholly absent\n",
    "authority configuration is retained as unavailable; partial configuration\n",
    "is rejected. Syntactic validation does not establish credential trust.\n\n",
    "## Configuration\n\n",
    "| Parameter | Source | Type | Default | Valid values | Change class | Effect |\n",
    "| --- | --- | --- | --- | --- | --- | --- |\n",
    "| system_memory_high_watermark | os_mon application environment | Number | 0.8 | 0 through 1 | runtime | Must exceed the memory clear threshold at validation |\n",
    "| disk_almost_full_threshold | os_mon application environment | Number | 0.8 | 0 through 1 | runtime | Must exceed the disk clear threshold at validation |\n",
    "| global.origin_host | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | warm | document rejection |\n",
    "| global.origin_realm | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | warm | document rejection |\n",
    "| diameter_file | bootstrap | Nonempty filesystem path | required | Nonempty path without NUL; unreadable or invalid sources fail explicitly | cold | startup failure |\n",
    "| config_state_dir | bootstrap | Absolute filesystem path | required | Private absolute directory outside release artifacts; no NUL | cold | startup failure |\n",
    "| backup_directory | bootstrap | Absolute filesystem path | /var/lib/opendsc/backups | Service-account-owned directory with mode 0700, outside release and repository roots | cold | startup failure |\n",
    "| backup_key_file | bootstrap | Absolute filesystem path | /var/lib/opendsc/backup.key | Service-account-owned regular file with mode 0600 containing exactly 32 bytes | cold | startup failure |\n",
    "| backup_bootstrap_file | bootstrap | Absolute filesystem path | /etc/opendsc/sys.config | Existing regular bootstrap file readable by the service account; bounded to 1 MiB | cold | startup failure |\n",
    "| pseudonym_active_key_id | bootstrap | DNS-safe key identifier |  | Lower-case DNS-safe pseudonym key identifier | cold | startup failure |\n",
    "| pseudonym_key_file | bootstrap | Absolute filesystem path | /var/lib/opendsc/pseudonym.key | Protected 32-byte pseudonym key file with mode 0600 | cold | startup failure |\n",
    "| pseudonym_key_files | bootstrap | Map of DNS-safe key identifiers to absolute key-file paths | #{} | At most 11 protected 32-byte key files with mode 0600; the active ID must be present | cold | startup failure |\n",
    "| capture_directory | bootstrap | Absolute filesystem path | required | Protected local directory outside release artifacts; storage ownership and permissions are verified before capture | cold | startup failure |\n",
    "| capture_storage_quota_bytes | bootstrap | Positive integer (bytes) | required | Finite positive quota; no default, capture disabled when absent | cold | startup failure |\n",
    "| capture_retention_ms | bootstrap | Integer (ms) | 86400000 | 1 through 604800000, measured from capture completion | cold | startup failure |\n",
    "| otlp_endpoint | bootstrap | HTTPS URI | optional | HTTPS collector endpoint without userinfo or fragment; requires a secret reference | cold | startup failure |\n",
    "| otlp_authorization_secret_ref | bootstrap | Deployment secret reference | optional | Uppercase environment-variable reference required with otlp_endpoint; reference only, not secret value | cold | startup failure |\n",
    "| application_modules | bootstrap | Application-Id to OTP alias/dictionary map | S6a, S13, Sh, and SLg | Each entry has a unique atom alias and a loaded release dictionary module exporting msg_header/1 and msg_name/2; every backend Application-Id must be mapped | cold | startup failure |\n",
    "| config_history_limit | bootstrap | Positive integer | 10 | Greater than zero | cold | startup failure |\n",
    "| config_persist_retry_ms | bootstrap | Integer (ms) | 5000 | 1 through 3600000 | cold | startup failure |\n",
    "| local_capacity_reference | bootstrap | Integer or undefined | undefined | Undefined or 1 through 2147483647; unset suppresses new active reports | cold | startup failure |\n",
    "| local_high_watermark_percent | bootstrap | Integer | 80 | 1 through 100 | cold | startup failure |\n",
    "| local_clear_watermark_percent | bootstrap | Integer | 60 | 0 through 99 and less than the high watermark | cold | startup failure |\n",
    "| local_reduction_percent | bootstrap | Integer | 25 | 1 through 100 | cold | startup failure |\n",
    "| local_report_validity_seconds | bootstrap | Integer (seconds) | 30 | 1 through 86400 | cold | startup failure |\n",
    "| doic_authority_endpoint | bootstrap | HTTPS URI | required | Absolute HTTPS URI with host and path; no userinfo or fragment | cold | startup failure |\n",
    "| doic_authority_ca_file | bootstrap | Absolute filesystem path | required | Service-readable PEM authority trust anchor | cold | startup failure |\n",
    "| doic_authority_server_identity | bootstrap | DNS identity | required | Non-wildcard DNS identity for TLS hostname verification | cold | startup failure |\n",
    "| doic_authority_client_cert_file | bootstrap | Absolute filesystem path | required | Service-readable PEM client certificate bound to Origin-Host | cold | startup failure |\n",
    "| doic_authority_client_key_file | bootstrap | Absolute filesystem path | required | Service-owned PEM private key with mode 0600 | cold | startup failure |\n",
    "| doic_authority_connect_timeout_ms | bootstrap | Integer (ms) | 3000 | 100 through 30000 | cold | startup failure |\n",
    "| doic_authority_request_timeout_ms | bootstrap | Integer (ms) | 5000 | 100 through 30000 and not less than connect timeout | cold | startup failure |\n",
    "| legacy_inbound_listener_map | bootstrap | Peer-ID to endpoint-ID map | #{} | Nonempty binary keys/values with valid catalogue references; not used for peer-local endpoints | cold | startup failure |\n",
    "| schema_version | peer_file | Integer | required | Only schema 1 is supported; unversioned documents are rejected | format metadata | document rejection |\n",
    "| peers[].local_port | peer_file | Integer | inbound required, outbound 0 | Inbound 1 through 65535; outbound 0 through 65535 with 0 selecting an ephemeral port | warm | document rejection |\n",
    "| tcp_listeners | bootstrap | Array of listener maps | [] | Each map has addresses (one literal IP), port (default 3868) and optional device; extra TCP listeners | cold | startup failure |\n",
    "| global.vendor_id | peer_file | Integer | required | 0 through 4294967295 | warm | document rejection |\n",
    "| global.tc_ms | peer_file | Positive integer (ms) | required | Greater than zero | warm | document rejection |\n",
    "| global.tw_ms | peer_file | Integer (ms) | required | 6000 or greater | warm | document rejection |\n",
    "| global.capx_timeout_ms | peer_file | Positive integer (ms) | required | Greater than zero | warm | document rejection |\n",
    "| global.dpa_timeout_ms | peer_file | Positive integer (ms) | required | Greater than zero | warm | document rejection |\n",
    "| incoming_maxlen | bootstrap | Integer (bytes) | 4194304 | 20 through 16777215 | cold | startup failure |\n",
    "| drain_timeout_ms | bootstrap | Integer (ms) | 30000 | 1000 through 300000 | cold | startup failure |\n",
    "| audit_timeout_ms | bootstrap | Integer (ms) | 5000 | 100 through 300000 | cold | startup failure |\n",
    "| alarm_startup_grace_ms | bootstrap | Integer (ms) | 60000 | 0 through 86400000 | cold | startup failure |\n",
    "| alarm_raise_debounce_ms | bootstrap | Integer (ms) | 30000 | 0 through 86400000 | cold | startup failure |\n",
    "| alarm_clear_debounce_ms | bootstrap | Integer (ms) | 30000 | 0 through 86400000 | cold | startup failure |\n",
    "| alarm_duplicate_quiet_ms | bootstrap | Integer (ms) | 300000 | 1 through 86400000 | cold | startup failure |\n",
    "| alarm_history_limit | bootstrap | Integer | 1000 | 1 through 100000 | cold | startup failure |\n",
    "| alarm_history_disk_limit | bootstrap | Integer | 100000 | 1 through 1000000 and at least alarm_history_limit | cold | startup failure |\n",
    "| alarm_history_path | bootstrap | Absolute filesystem path | required | Private Linux path outside the release | cold | startup failure |\n",
    "| alarm_memory_clear_threshold | bootstrap | Number | 0.6 | 0 through 1 and less than the os_mon raise threshold | cold | startup failure |\n",
    "| alarm_disk_clear_threshold | bootstrap | Number | 0.7 | 0 through 1 and less than the os_mon raise threshold | cold | startup failure |\n",
    "| peers[].id | peer_file | Nonempty UTF-8 string | required | At most 4096 bytes without NUL; unique within the file; duplicates and unknown fields reject the complete document | warm | document rejection |\n",
    "| peers[].local_identity | peer_file | Diameter identity | primary identity | Existing primary or backend-hosted identity; changing an existing peer assignment is cold | warm/cold | document rejection |\n",
    "| backends | peer_file | Array of backend bindings | [] | Each binding names one existing backend module, local identity, application IDs and bounded callback/duplicate policy | cold | document rejection |\n",
    "| management_users | peer_file | Array of credential records | [] | Optional; unique IDs/digests, explicit roles, retain an enabled administrator when nonempty | hot | document rejection |\n",
    "| backends[].alarm_raise_count | peer_file | Positive integer | 5 | 1 through 100000; failure or timeout count that raises the alarm | hot | document rejection |\n",
    "| backends[].alarm_clear_count | peer_file | Positive integer | 2 | 1 through 99999 and below alarm_raise_count; clear when recent count is lower | hot | document rejection |\n",
    "| backends[].alarm_window_ms | peer_file | Integer (ms) | 60000 | 1 through 86400000; rolling window for both thresholds | hot | document rejection |\n",
    "| peers[].diameter_host | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot; duplicate hosts are case-insensitive | warm | document rejection |\n",
    "| peers[].diameter_realm | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | warm | document rejection |\n",
    "| peers[].direction | peer_file | Enum | required | inbound or outbound; unknown JSON fields reject the complete document | warm | document rejection |\n",
    "| peers[].enabled | peer_file | Boolean | true | true enables the peer; false retires outbound attempts and inbound admission; OTP retires active transports | warm | document rejection |\n",
    "| peers[].s6a_node_type | peer_file | Enum | optional | mme, sgsn, or combined for requests originated by this peer | warm | document rejection |\n",
    "| peers[].cx_transit | peer_file | Boolean | false | Designates a Cx intermediate; does not grant authorization | warm | document rejection |\n",
    "| peers[].transit_agent | peer_file | Boolean | false | Designates an intermediate Diameter agent; does not grant authorization | warm | document rejection |\n",
    "| peers[].advertised_applications | peer_file | Array of Application-Ids | optional | Nonempty, unique after normalization; accepts case-insensitive cx, sh, s6a/s6d, s13, slg, slh, decimal strings or numeric IDs for 16777216, 16777217, 16777251, 16777252, 16777255 or 16777291 with an application_modules binding; replaces Relay in this peer's CER/CEA | warm | document rejection |\n",
    "| peers[].address | peer_file | Literal IP address | required | IPv4 or IPv6 accepted by inet:parse_address/1; exactly one of address or addresses | warm | document rejection |\n",
    "| peers[].port | peer_file | Integer | required | Outbound only, 1 through 65535; forbidden for inbound peers | warm | document rejection |\n",
    "| peers[].local_address | peer_file | Literal IP address | required | Required for every peer, inbound or outbound; exactly one of local_address or local_addresses; family must match address | warm | document rejection |\n",
    "| peers[].addresses | peer_file | Array of literal IP addresses | none | SCTP only; one or two distinct addresses of one family; exclusive with address; count must equal local_addresses | warm | document rejection |\n",
    "| peers[].local_addresses | peer_file | Array of literal IP addresses | none | SCTP only; one or two distinct addresses of one family; exclusive with local_address | warm | document rejection |\n",
    "| peers[].transport | peer_file | Enum | tcp | tcp or sctp | warm | document rejection |\n",
    "| peers[].bind_device | peer_file | Linux interface or VRF device name | optional | 1 to 15 bytes, no slash or whitespace; binds every socket of the peer to the device | warm | document rejection |\n",
    "| peers[].sctp_parameters | peer_file | Nonempty string | optional | SCTP peers only; name of a sctp_parameter_sets entry or default; omitted selects the built-in default set | warm | document rejection |\n",
    "| sctp_parameter_sets | peer_file | Object of named sets | #{} | Names other than default; keys heartbeat_ms 1-3600000, path_max_retrans 1-20, assoc_max_retrans 1-40, rto_initial_ms/rto_min_ms/rto_max_ms 1-3600000 with min <= initial <= max, sack_delay_ms 1-500; omitted keys take the default set | warm | document rejection |\n",
    "| routes | peer_file | Array | [] | Optional array; non-array fails whole-file validation | hot | document rejection |\n",
    "| routes[].realm | peer_file | Diameter identity | required | Case-insensitive realm key; same Application-Id may have distinct ordered match expressions | hot | document rejection |\n",
    "| routes[].id | peer_file | Nonempty UTF-8 string | optional | Unique, at most 4096 bytes, without NUL; legacy routes may omit it | hot | document rejection |\n",
    "| routes[].peer_id | peer_file | Nonempty string | optional | Legacy alternative to peers; exact id of a retained valid peer | hot | document rejection |\n",
    "| routes[].application_id | peer_file | Unsigned integer or wildcard | any | Omitted means any; otherwise 0 through 4294967295 | hot | document rejection |\n",
    "| routes[].action | peer_file | Enum | relay | Relay only | hot | document rejection |\n",
    "| routes[].peers | peer_file | Array of candidates | required with peer id alternative | Nonempty; at most four named-route candidates; unique exact retained peer IDs | hot | document rejection |\n",
    "| routes[].peers[].priority | peer_file | Integer | 1 | 0 through 65535; higher priority wins | hot | document rejection |\n",
    "| routes[].peers[].weight | peer_file | Integer | 1 | 1 through 1000 | hot | document rejection |\n",
    "| routes[].timeout_ms | peer_file | Integer (ms) | 1000 | 100 through 5000 per peer attempt | hot | document rejection |\n",
    "| routes[].failover | peer_file | Object | #{on_timeout => false,result_codes => []} | Distinct base Result-Codes 3000 through 5999; connection failures always permit retry | hot | document rejection |\n",
    "| routes[].match | peer_file | AVP expression | optional | Exact Application-Id required; 32 nodes, depth 8, path 8; dictionary resolution is deferred to routing | hot | document rejection |\n",
    "| default_route | peer_file | Route object | optional | Same peer, timeout and failover rules; uncapped candidate count; AVP match forbidden | hot | document rejection |\n\n",
    "Partner screening_mode is optional: enforce checks all allowlists; allow_all\n",
    "requires nonempty realm scopes and bypasses only application/command lists.\n",
    "Omitted mode infers allow-all only for equal nonempty realm scopes.\n",
    "Application IDs and command codes accept unsigned integers, decimal strings\n",
    "and case-insensitive registered names. Named commands remain application-scoped.\n",
    "Snapshots and durable documents use numeric identities; public exports present names.\n"
>>.
-doc "Validated Diameter Origin-Host identifier; callers should preserve its nominal identity. Introduced in 0.1.0. Unreleased F10 addition.".
-opaque host() :: binary().
-doc "Validated Diameter Origin-Realm identifier; callers should preserve its nominal identity. Introduced in 0.1.0. Unreleased F10 addition.".
-opaque realm() :: binary().
-doc "Validated additional listener: one or two local addresses of one IP family, a port and an optional bound device. Introduced in 0.1.0. Unreleased F10 addition.".
-type listener() :: #{
    id := binary(),
    addresses := [inet:ip_address()],
    port := 1..65535,
    device => binary()
}.
-doc "Validated peer identifier from the startup peer file. Introduced in 0.1.0. Unreleased F10 addition.".
-opaque peer_id() :: binary().
-doc "Effective static bootstrap plus authoritative JSON globals used by runtime children. Introduced in 0.1.0. Unreleased F10 addition.".
-type config() :: #{
    origin_host := host(),
    origin_realm := realm(),
    diameter_file := file:filename_all(),
    config_state_dir := file:filename_all(),
    backup_directory := file:filename_all(),
    backup_key_file := file:filename_all(),
    backup_bootstrap_file := file:filename_all(),
    pseudonym_key_file => file:filename_all(),
    pseudonym_key_files => #{binary() => file:filename_all()},
    pseudonym_active_key_id => binary(),
    capture_directory := file:filename_all(),
    capture_storage_quota_bytes := pos_integer(),
    capture_retention_ms := 1..604800000,
    config_history_limit := pos_integer(),
    config_persist_retry_ms := 1..3600000,
    local_capacity_reference := undefined | 1..2147483647,
    local_high_watermark_percent := 1..100,
    local_clear_watermark_percent := 0..99,
    local_reduction_percent := 1..100,
    local_report_validity_seconds := 1..86400,
    doic_authority_endpoint => binary(),
    doic_authority_ca_file => file:filename_all(),
    doic_authority_server_identity => binary(),
    doic_authority_client_cert_file => file:filename_all(),
    doic_authority_client_key_file => file:filename_all(),
    doic_authority_connect_timeout_ms => 100..30000,
    doic_authority_request_timeout_ms => 100..30000,
    listener_catalogue := map(),
    legacy_inbound_listener_map := #{binary() => binary()},
    tcp_listeners := [listener()],
    vendor_id := 0..16#FFFFFFFF,
    tc_ms := pos_integer(),
    tw_ms := pos_integer(),
    capx_timeout_ms := pos_integer(),
    dpa_timeout_ms := pos_integer(),
    incoming_maxlen := 20..16777215,
    drain_timeout_ms := 1000..300000,
    audit_timeout_ms := 100..300000,
    alarm_startup_grace_ms := non_neg_integer(),
    alarm_raise_debounce_ms := non_neg_integer(),
    alarm_clear_debounce_ms := non_neg_integer(),
    alarm_duplicate_quiet_ms := pos_integer(),
    alarm_history_limit := pos_integer(),
    alarm_history_disk_limit := pos_integer(),
    alarm_history_path => file:filename_all(),
    alarm_memory_clear_threshold := number(),
    alarm_disk_clear_threshold := number(),
    otlp_endpoint => binary(),
    otlp_authorization_secret_ref => binary(),
    routes => [route()],
    default_route => map() | undefined,
    application_dictionaries => map(),
    application_modules => #{non_neg_integer() => #{alias := atom(), dictionary := module()}}
}.
-doc "Validated startup peer configuration decoded from the peer file. Introduced in 0.1.0. Unreleased F10 addition.".
-type peer() :: #{
    id := peer_id(),
    origin_host := host(),
    origin_realm := realm(),
    direction := inbound | outbound,
    enabled := boolean(),
    s6a_node_type => mme | sgsn | combined,
    cx_transit => true,
    transit_agent => true,
    advertised_applications => [0..16#FFFFFFFF, ...],
    validation_mode := strict | non_strict,
    transport := tcp | sctp,
    address := inet:ip_address(),
    addresses := [inet:ip_address()],
    local_address := inet:ip_address(),
    local_addresses := [inet:ip_address()],
    local_port := 0..65535,
    port => 1..65535,
    bind_device => binary(),
    sctp_parameters => binary(),
    sctp_params => necto_diameter_sctp_params:params(),
    local_identity => host(),
    diameter_timer_set => binary()
}.
-doc "Startup relay route keyed by realm and optionally Application-Id. Introduced in 0.1.0. Unreleased F10 addition.".
-type route() :: #{
    id => binary(),
    realm := realm(),
    application_id := non_neg_integer() | any,
    action := relay,
    peers := [map()],
    match => map(),
    timeout_ms := 100..5000,
    failover := #{on_timeout := boolean(), result_codes := [3000..5999]}
}.
-doc "Validated backend binding with a loaded module atom and hosted application set. Introduced in 0.1.0. Unreleased F13 addition.".
-type backend_binding() :: #{
    id := binary(),
    module := module(),
    local_identity := host(),
    applications := [non_neg_integer()],
    answer_timeout_ms := 100..5000,
    duplicate_handling := boolean(),
    duplicate_window_ms := 1..240000,
    application_duplicate_detection := boolean(),
    alarm_raise_count := pos_integer(),
    alarm_clear_count := pos_integer(),
    alarm_window_ms := pos_integer()
}.
-doc "Normalized operational document with optional manager-private credential authority. Runtime projections omit management_users and cannot be reapplied as complete authority-bearing candidates. Introduced in 0.1.0; F15 extension.".
-type operational() :: #{
    schema_version := 1 | 5,
    global => diameter_global(),
    peers := [peer()],
    backends := [backend_binding()],
    routes := [route()],
    partners := [map()],
    roles := [map()],
    management_users => [necto_credentials:user()],
    default_route => map(),
    sctp_parameter_sets := map(),
    diameter_timer_sets := map()
}.
-doc "Cold endpoint/import context and source-specific managed-envelope assertions; no live state. Introduced in 0.1.0. Unreleased F10 addition.".
-type context() :: #{
    application_modules => #{non_neg_integer() => #{alias := atom(), dictionary := module()}},
    listener_catalogue => map(),
    legacy_inbound_listener_map => #{binary() => binary()},
    primary_identity => binary(),
    previous_primary_identity => binary(),
    require_global => boolean(),
    current_global => diameter_global(),
    source => seed | runtime | stored,
    current_metadata => map()
}.
-export_type([
    diameter_global/0,
    listener/0,
    config/0,
    host/0,
    peer/0,
    peer_id/0,
    realm/0,
    route/0,
    backend_binding/0,
    operational/0
]).
-doc "Normalized authoritative Diameter settings from the JSON global object. Introduced in 0.1.0.".
-type diameter_global() :: #{
    origin_host := host(),
    origin_realm := realm(),
    vendor_id := 0..16#FFFFFFFF,
    tc_ms := pos_integer(),
    tw_ms := pos_integer(),
    capx_timeout_ms := pos_integer(),
    dpa_timeout_ms := pos_integer()
}.
-export_type([context/0]).
-export([
    bootstrap/1,
    bootstrap_files/1,
    bootstrap_global/2,
    local_doic_bootstrap/1,
    global_settings/0,
    global/1,
    legacy_sctp_listeners/1,
    effective_config/2,
    alarm_history/2,
    decode_peers/2,
    decode/2,
    decode_json/1,
    read/2,
    read_peers/2,
    decode_operational/2,
    read_operational/2,
    validate_topology_hiding/1,
    validate_f12_candidates/3,
    present_names/2,
    normalize_topology_patch/3,
    valid_identity/1,
    valid_backend_id/1,
    identity/1,
    diameter_host/1,
    diameter_realm/1,
    identity_host/1,
    identity_realm/1,
    schema/0
]).
-ifdef(TEST).
-export([device_name/3]).
-endif.

-doc "Validate F14 topology-hiding policy values. Introduced in 0.1.0.".
-spec validate_topology_hiding(term()) ->
    {ok, map()} | {error, map()}.
validate_topology_hiding(Policy) when is_map(Policy) ->
    try
        f12_keys(Policy, [retention_days, resolution_alarm, partners], topology_hiding),
        Retention = maps:get(retention_days, Policy, undefined),
        ensure(
            is_integer(Retention) andalso Retention >= 1 andalso Retention =< 3650,
            retention_days,
            invalid_retention
        ),
        Alarm = maps:get(resolution_alarm, Policy, #{}),
        ensure(is_map(Alarm), resolution_alarm, invalid_structure),
        f12_keys(Alarm, [raise_count, clear_count, window_seconds], resolution_alarm),
        Raise = maps:get(raise_count, Alarm, 5),
        Clear = maps:get(clear_count, Alarm, 2),
        Window = maps:get(window_seconds, Alarm, 60),
        ensure(
            is_integer(Raise) andalso Raise > 0,
            resolution_alarm,
            invalid_raise
        ),
        ensure(
            is_integer(Clear) andalso Clear >= 1 andalso Clear < Raise,
            resolution_alarm,
            invalid_clear
        ),
        ensure(
            is_integer(Window) andalso Window > 0,
            resolution_alarm,
            invalid_window
        ),
        Partners = maps:get(partners, Policy, #{}),
        ensure(is_map(Partners), partners, invalid_partners),
        maps:foreach(
            fun(PartnerId, Partner) ->
                ensure(
                    is_binary(PartnerId) andalso byte_size(PartnerId) > 0 andalso
                        byte_size(PartnerId) =< 4096 andalso
                        binary:match(PartnerId, <<0>>) =:= nomatch,
                    partner_id,
                    invalid_partner_id
                ),
                ensure(is_map(Partner), partner, invalid_partner),
                f12_keys(
                    Partner, [partner_facing_realm, max_host_retention_days, applications], partner
                ),
                Realm = maps:get(partner_facing_realm, Partner, undefined),
                ensure(
                    valid_identity_for_schema(Realm),
                    partner_facing_realm,
                    invalid_realm
                ),
                MaxRetained = maps:get(max_host_retention_days, Partner, undefined),
                ensure(
                    is_integer(MaxRetained) andalso MaxRetained >= 1,
                    max_host_retention_days,
                    invalid_retention
                ),
                ensure(
                    Retention > MaxRetained,
                    retention_days,
                    retention_must_exceed_partner_retention
                ),
                Applications = maps:get(applications, Partner, #{}),
                ensure(is_map(Applications), applications, invalid_applications),
                maps:foreach(
                    fun(ApplicationId, ApplicationPolicy) ->
                        ensure(
                            topology_application_id(ApplicationId) =:= 16777251,
                            applications,
                            unsupported_application
                        ),
                        ensure(is_map(ApplicationPolicy), applications, invalid_application),
                        f12_keys(ApplicationPolicy, [ingress, egress, commands], applications),
                        case maps:find(commands, ApplicationPolicy) of
                            error ->
                                ok;
                            {ok, Codes} ->
                                ensure(is_list(Codes), commands, invalid_structure),
                                ensure(
                                    lists:all(
                                        fun(Code) ->
                                            is_integer(Code) andalso Code >= 316 andalso Code =< 323
                                        end,
                                        Codes
                                    ),
                                    commands,
                                    unsupported_command
                                ),
                                unique_f12(Codes, commands, duplicate_value)
                        end,
                        maps:foreach(
                            fun
                                (commands, _) ->
                                    ok;
                                (Direction, Enabled) ->
                                    ensure(
                                        Direction =:= ingress orelse Direction =:= egress,
                                        applications,
                                        invalid_direction
                                    ),
                                    ensure(
                                        is_boolean(Enabled),
                                        applications,
                                        invalid_direction_value
                                    )
                            end,
                            ApplicationPolicy
                        )
                    end,
                    Applications
                )
            end,
            Partners
        ),
        {ok, Policy}
    catch
        throw:{invalid, Field, Reason} ->
            {error, #{field => Field, reason => Reason}}
    end;
validate_topology_hiding(_) ->
    {error, #{field => topology_hiding, reason => invalid_policy}}.

valid_identity_for_schema(undefined) ->
    false;
valid_identity_for_schema(Value) when is_binary(Value) ->
    valid_identity(Value);
valid_identity_for_schema(_) ->
    false.

topology_hiding_operational(undefined, _Modules) ->
    #{
        retention_days => 30,
        resolution_alarm => #{raise_count => 5, clear_count => 2, window_seconds => 60},
        partners => #{}
    };
topology_hiding_operational(Raw, Modules) ->
    ensure(is_map(Raw), topology_hiding, invalid_structure),
    f12_keys(Raw, [<<"retention_days">>, <<"resolution_alarm">>, <<"partners">>], topology_hiding),
    Retention = maps:get(<<"retention_days">>, Raw, 30),
    Alarm0 = maps:get(<<"resolution_alarm">>, Raw, #{}),
    ensure(is_map(Alarm0), resolution_alarm, invalid_structure),
    f12_keys(
        Alarm0, [<<"raise_count">>, <<"clear_count">>, <<"window_seconds">>], resolution_alarm
    ),
    Alarm = #{
        raise_count => maps:get(<<"raise_count">>, Alarm0, 5),
        clear_count => maps:get(<<"clear_count">>, Alarm0, 2),
        window_seconds => maps:get(<<"window_seconds">>, Alarm0, 60)
    },
    Partners0 = maps:get(<<"partners">>, Raw, #{}),
    ensure(is_map(Partners0), partners, invalid_structure),
    Partners =
        maps:map(
            fun(PartnerId, Partner0) ->
                ensure(
                    is_binary(PartnerId) andalso byte_size(PartnerId) > 0,
                    partner_id,
                    invalid_partner_id
                ),
                ensure(is_map(Partner0), partner, invalid_structure),
                f12_keys(
                    Partner0,
                    [
                        <<"partner_facing_realm">>,
                        <<"max_host_retention_days">>,
                        <<"applications">>
                    ],
                    partner
                ),
                Realm = maps:get(<<"partner_facing_realm">>, Partner0, undefined),
                MaxRetention =
                    maps:get(<<"max_host_retention_days">>, Partner0, undefined),
                Applications0 =
                    maps:get(<<"applications">>, Partner0, #{}),
                ensure(is_map(Applications0), applications, invalid_structure),
                ApplicationPairs = [
                    topology_application(ApplicationId, ApplicationPolicy, Modules)
                 || {ApplicationId, ApplicationPolicy} <- maps:to_list(Applications0)
                ],
                ApplicationIds = [ApplicationId || {ApplicationId, _} <- ApplicationPairs],
                ensure(
                    length(ApplicationIds) =:= length(lists:usort(ApplicationIds)),
                    applications,
                    duplicate_application
                ),
                Applications = maps:from_list(ApplicationPairs),
                #{
                    partner_facing_realm => Realm,
                    max_host_retention_days => MaxRetention,
                    applications => Applications
                }
            end,
            Partners0
        ),
    Validated = #{
        retention_days => Retention,
        resolution_alarm => Alarm,
        partners => Partners
    },
    case validate_topology_hiding(Validated) of
        {ok, _} -> Validated;
        {error, #{field := Field, reason := Reason}} -> invalid(Field, Reason)
    end.

topology_application(ApplicationId, Policy, Modules) ->
    ensure(is_map(Policy), applications, invalid_application),
    f12_keys(Policy, [<<"ingress">>, <<"egress">>, <<"commands">>], applications),
    Id = application_value(ApplicationId, applications, Modules),
    ensure(Id =:= 16777251, applications, unsupported_application),
    Ingress = maps:get(<<"ingress">>, Policy, false),
    Egress = maps:get(<<"egress">>, Policy, false),
    ensure(
        is_boolean(Ingress) andalso is_boolean(Egress),
        applications,
        invalid_direction_value
    ),
    Directions = #{ingress => Ingress, egress => Egress},
    Normalized =
        case maps:find(<<"commands">>, Policy) of
            error ->
                Directions;
            {ok, Values} ->
                Codes = f12_list(Values, commands, fun(Value) ->
                    Code = scoped_code(Value, Id, Modules),
                    ensure(Code >= 316 andalso Code =< 323, commands, unsupported_command),
                    Code
                end),
                Directions#{commands => Codes}
        end,
    {Id, Normalized}.

topology_application_id(ApplicationId) when is_integer(ApplicationId) ->
    case ApplicationId of
        16777251 -> 16777251;
        _ -> invalid(applications, unsupported_application)
    end;
topology_application_id(ApplicationId) when is_binary(ApplicationId) ->
    case string:to_integer(ApplicationId) of
        {16777251, <<>>} -> 16777251;
        _ -> invalid(applications, unsupported_application)
    end;
topology_application_id(_) ->
    invalid(applications, unsupported_application).

-doc "Check topology patch fields and normalize application map keys before RFC 7396 merging, preserving null deletions and omissions. Introduced in 0.1.0.".
-spec normalize_topology_patch(settings | peer, map(), context()) -> {ok, map()} | {error, map()}.
normalize_topology_patch(settings, Patch, Context) when is_map(Patch), is_map(Context) ->
    try
        f12_keys(Patch, [<<"retention_days">>, <<"resolution_alarm">>], topology_hiding),
        case maps:find(<<"resolution_alarm">>, Patch) of
            {ok, Alarm} when is_map(Alarm) ->
                f12_keys(
                    Alarm,
                    [<<"raise_count">>, <<"clear_count">>, <<"window_seconds">>],
                    resolution_alarm
                );
            _ ->
                ok
        end,
        {ok, Patch}
    catch
        throw:{invalid, Key, Reason} ->
            rejection([#{field => safe_field(Key), reason => Reason}])
    end;
normalize_topology_patch(peer, Patch, Context) when is_map(Patch), is_map(Context) ->
    try
        f12_keys(
            Patch,
            [
                <<"peer_id">>,
                <<"partner_facing_realm">>,
                <<"max_host_retention_days">>,
                <<"applications">>
            ],
            topology_hiding
        ),
        Modules = application_bindings(Context),
        Normalized = map_field(Patch, <<"applications">>, fun
            (Applications) when is_map(Applications) ->
                Pairs = [
                    begin
                        Id = application_value(Key, applications, Modules),
                        ensure(Id =:= 16777251, applications, unsupported_application),
                        case Policy of
                            Object when is_map(Object) ->
                                f12_keys(
                                    Object,
                                    [<<"ingress">>, <<"egress">>, <<"commands">>],
                                    applications
                                );
                            _ ->
                                ok
                        end,
                        {integer_to_binary(Id), Policy}
                    end
                 || {Key, Policy} <- maps:to_list(Applications)
                ],
                unique_f12([Key || {Key, _} <- Pairs], applications, duplicate_application),
                maps:from_list(Pairs);
            (Value) ->
                Value
        end),
        {ok, Normalized}
    catch
        throw:{invalid, Key, Reason} ->
            rejection([#{field => safe_field(Key), reason => Reason}])
    end.

validate_topology_partner_ids(#{partners := Partners}, Peers) ->
    ConfiguredIds = maps:from_list([{maps:get(id, Peer), true} || Peer <- Peers]),
    maps:foreach(
        fun(PartnerId, _Policy) ->
            ensure(
                maps:is_key(PartnerId, ConfiguredIds),
                topology_hiding,
                unknown_partner
            )
        end,
        Partners
    ).

-doc "Return authoritative bootstrap and operational peer/route metadata. Introduced in 0.1.0. F6 extends the unreleased route shape with Application-Id, AVP rules, pools and retry policy.".
-spec schema() -> [map()].
schema() ->
    [
        global_schema(
            origin_host,
            <<"Diameter identity">>,
            none,
            required,
            <<"Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot">>,
            [
                opendsc_app,
                opendsc_config,
                opendsc_config_migration,
                opendsc_registry,
                opendsc_service
            ]
        ),
        global_schema(
            origin_realm,
            <<"Diameter identity">>,
            none,
            required,
            <<"Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot">>,
            [opendsc, opendsc_app, opendsc_config, opendsc_registry, opendsc_service]
        ),
        manager_reader(
            schema_entry(
                backends,
                peer_file,
                <<"Array of backend bindings">>,
                none,
                <<"[]">>,
                <<"Each binding names one existing backend module, local identity, application IDs and bounded callback/duplicate policy">>,
                cold,
                document_rejection,
                [
                    opendsc,
                    opendsc_backend_health,
                    opendsc_diameter_cb,
                    opendsc_service
                ]
            )
        ),
        manager_reader(
            schema_entry(
                <<"peers[].local_identity">>,
                peer_file,
                <<"Diameter identity">>,
                none,
                <<"primary identity">>,
                <<"Existing primary or backend-hosted identity; changing an existing peer assignment is cold">>,
                <<"warm/cold">>,
                document_rejection,
                [opendsc, opendsc_config_store, opendsc_diameter_cb, opendsc_service]
            )
        ),
        manager_reader(
            bootstrap_schema(
                diameter_file,
                <<"Nonempty filesystem path">>,
                none,
                required,
                <<"Nonempty path without NUL; unreadable or invalid sources fail explicitly">>,
                [opendsc_backup, opendsc_config, opendsc_config_migration, opendsc_config_store]
            )
        ),
        manager_reader(
            bootstrap_schema(
                local_capacity_reference,
                <<"Integer or undefined">>,
                none,
                undefined,
                <<"Undefined or 1 through 2147483647; unset suppresses new active reports">>,
                [necto_lifecycle]
            )
        ),
        manager_reader(
            bootstrap_schema(
                local_high_watermark_percent, <<"Integer">>, none, 80, <<"1 through 100">>, [
                    necto_lifecycle
                ]
            )
        ),
        manager_reader(
            bootstrap_schema(
                local_clear_watermark_percent,
                <<"Integer">>,
                none,
                60,
                <<"0 through 99 and less than the high watermark">>,
                [necto_lifecycle]
            )
        ),
        manager_reader(
            bootstrap_schema(
                local_reduction_percent, <<"Integer">>, none, 25, <<"1 through 100">>, [
                    necto_lifecycle
                ]
            )
        ),
        manager_reader(
            bootstrap_schema(
                local_report_validity_seconds,
                <<"Integer">>,
                <<"seconds">>,
                30,
                <<"1 through 86400">>,
                [necto_lifecycle]
            )
        ),
        manager_reader(
            bootstrap_schema(
                doic_authority_endpoint,
                <<"HTTPS URI">>,
                none,
                required,
                <<"Absolute HTTPS URI with host and path; no userinfo or fragment">>,
                []
            )
        ),
        manager_reader(
            bootstrap_schema(
                doic_authority_ca_file,
                <<"Absolute filesystem path">>,
                none,
                required,
                <<"Service-readable PEM authority trust anchor">>,
                []
            )
        ),
        manager_reader(
            bootstrap_schema(
                doic_authority_server_identity,
                <<"DNS identity">>,
                none,
                required,
                <<"Non-wildcard DNS identity for TLS hostname verification">>,
                []
            )
        ),
        manager_reader(
            bootstrap_schema(
                doic_authority_client_cert_file,
                <<"Absolute filesystem path">>,
                none,
                required,
                <<"Service-readable PEM client certificate bound to Origin-Host">>,
                []
            )
        ),
        manager_reader(
            bootstrap_schema(
                doic_authority_client_key_file,
                <<"Absolute filesystem path">>,
                none,
                required,
                <<"Service-owned PEM private key with mode 0600">>,
                []
            )
        ),
        manager_reader(
            bootstrap_schema(
                doic_authority_connect_timeout_ms,
                <<"Integer">>,
                <<"ms">>,
                3000,
                <<"100 through 30000">>,
                []
            )
        ),
        manager_reader(
            bootstrap_schema(
                doic_authority_request_timeout_ms,
                <<"Integer">>,
                <<"ms">>,
                5000,
                <<"100 through 30000 and not less than connect timeout">>,
                []
            )
        ),
        manager_reader(
            bootstrap_schema(
                config_state_dir,
                <<"Absolute filesystem path">>,
                none,
                required,
                <<"Private absolute directory outside release artifacts; no NUL">>,
                [
                    necto_audit,
                    opendsc_backup,
                    opendsc_config,
                    opendsc_config_migration,
                    opendsc_config_store,
                    opendsc_pseudonym_store
                ]
            )
        ),
        manager_reader(
            bootstrap_schema(
                backup_directory,
                <<"Absolute filesystem path">>,
                none,
                <<"/var/lib/opendsc/backups">>,
                <<"Service-account-owned directory with mode 0700, outside release and repository roots">>,
                [opendsc_backup]
            )
        ),
        manager_reader(
            bootstrap_schema(
                backup_key_file,
                <<"Absolute filesystem path">>,
                none,
                <<"/var/lib/opendsc/backup.key">>,
                <<"Service-account-owned regular file with mode 0600 containing exactly 32 bytes">>,
                [opendsc_backup]
            )
        ),
        manager_reader(
            bootstrap_schema(
                backup_bootstrap_file,
                <<"Absolute filesystem path">>,
                none,
                <<"/etc/opendsc/sys.config">>,
                <<"Existing regular bootstrap file readable by the service account; bounded to 1 MiB">>,
                [opendsc_backup]
            )
        ),
        manager_reader(
            bootstrap_schema(
                pseudonym_key_file,
                <<"Absolute filesystem path">>,
                none,
                <<"/var/lib/opendsc/pseudonym.key">>,
                <<"Protected 32-byte pseudonym key file with mode 0600">>,
                [opendsc_backup, opendsc_pseudonym_keys]
            )
        ),
        manager_reader(
            bootstrap_schema(
                pseudonym_key_files,
                <<"Map of DNS-safe key identifiers to absolute key-file paths">>,
                none,
                #{},
                <<"At most 11 protected 32-byte key files with mode 0600; the active ID must be present">>,
                [opendsc_backup, opendsc_pseudonym_keys]
            )
        ),
        manager_reader(
            bootstrap_schema(
                pseudonym_active_key_id,
                <<"DNS-safe key identifier">>,
                none,
                <<>>,
                <<"Lower-case DNS-safe pseudonym key identifier">>,
                [opendsc_backup, opendsc_pseudonym_keys]
            )
        ),
        manager_reader(
            bootstrap_schema(
                capture_directory,
                <<"Absolute filesystem path">>,
                none,
                required,
                <<"Protected local directory outside release artifacts; storage ownership and permissions are verified before capture">>,
                [opendsc_capture]
            )
        ),
        manager_reader(
            bootstrap_schema(
                capture_storage_quota_bytes,
                <<"Positive integer">>,
                <<"bytes">>,
                required,
                <<"Finite positive quota; no default, capture disabled when absent">>,
                [opendsc_capture]
            )
        ),
        manager_reader(
            bootstrap_schema(
                capture_retention_ms,
                <<"Integer">>,
                <<"ms">>,
                86400000,
                <<"1 through 604800000, measured from capture completion">>,
                [opendsc_capture]
            )
        ),
        manager_reader(
            bootstrap_schema(
                otlp_endpoint,
                <<"HTTPS URI">>,
                none,
                optional,
                <<"HTTPS collector endpoint without userinfo or fragment; requires a secret reference">>,
                [necto_trace]
            )
        ),
        manager_reader(
            bootstrap_schema(
                otlp_authorization_secret_ref,
                <<"Deployment secret reference">>,
                none,
                optional,
                <<"Uppercase environment-variable reference required with otlp_endpoint; reference only, not secret value">>,
                [necto_trace]
            )
        ),
        manager_reader(
            bootstrap_schema(
                application_modules,
                <<"Application-Id to OTP alias/dictionary map">>,
                none,
                <<"S6a, S13, Sh, and SLg">>,
                <<"Each entry has a unique atom alias and a loaded release dictionary module exporting msg_header/1 and msg_name/2; every backend Application-Id must be mapped">>,
                [opendsc, opendsc_config_schema, opendsc_service, opendsc_diameter_cb]
            )
        ),
        manager_reader(
            bootstrap_schema(
                config_history_limit,
                <<"Positive integer">>,
                none,
                10,
                <<"Greater than zero">>,
                [opendsc_config, opendsc_config_migration]
            )
        ),
        manager_reader(
            bootstrap_schema(
                config_persist_retry_ms,
                <<"Integer">>,
                <<"ms">>,
                5000,
                <<"1 through 3600000">>,
                [opendsc_config]
            )
        ),
        manager_reader(
            bootstrap_schema(
                legacy_inbound_listener_map,
                <<"Peer-ID to endpoint-ID map">>,
                none,
                #{},
                <<"Nonempty binary keys/values with valid catalogue references; not used for peer-local endpoints">>,
                [opendsc_config]
            )
        ),
        schema_entry(
            schema_version,
            peer_file,
            <<"Integer">>,
            none,
            required,
            <<"Only schema 1 is supported; unversioned documents are rejected">>,
            format_metadata,
            document_rejection,
            [opendsc_config]
        ),
        manager_reader(
            schema_entry(
                <<"peers[].local_port">>,
                peer_file,
                <<"Integer">>,
                none,
                <<"inbound required, outbound 0">>,
                <<"Inbound 1 through 65535; outbound 0 through 65535 with 0 selecting an ephemeral port">>,
                warm,
                document_rejection,
                [opendsc_config, opendsc_registry, opendsc_service]
            )
        ),
        bootstrap_schema(
            tcp_listeners,
            <<"Array of listener maps">>,
            none,
            [],
            <<"Each map has addresses (one literal IP), port (default 3868) and optional device; extra TCP listeners">>,
            [opendsc_config]
        ),
        global_schema(
            vendor_id,
            <<"Integer">>,
            none,
            10415,
            <<"0 through 4294967295">>,
            [opendsc_config, opendsc_service]
        ),
        global_schema(
            tc_ms,
            <<"Positive integer">>,
            <<"ms">>,
            30000,
            <<"Greater than zero">>,
            [opendsc_config, opendsc_registry, opendsc_service]
        ),
        global_schema(
            tw_ms,
            <<"Integer">>,
            <<"ms">>,
            30000,
            <<"6000 or greater">>,
            [opendsc_config, opendsc_registry, opendsc_service]
        ),
        global_schema(
            capx_timeout_ms,
            <<"Positive integer">>,
            <<"ms">>,
            5000,
            <<"Greater than zero">>,
            [opendsc_config, opendsc_registry, opendsc_service]
        ),
        global_schema(
            dpa_timeout_ms,
            <<"Positive integer">>,
            <<"ms">>,
            2000,
            <<"Greater than zero">>,
            [opendsc_config, opendsc_diameter_cb, opendsc_registry, opendsc_service]
        ),
        bootstrap_schema(
            incoming_maxlen,
            <<"Integer">>,
            <<"bytes">>,
            4194304,
            <<"20 through 16777215">>,
            [opendsc_service]
        ),
        bootstrap_schema(
            drain_timeout_ms,
            <<"Integer">>,
            <<"ms">>,
            30000,
            <<"1000 through 300000">>,
            [opendsc_app, necto_lifecycle, opendsc_service]
        ),
        bootstrap_schema(
            audit_timeout_ms,
            <<"Integer">>,
            <<"ms">>,
            5000,
            <<"100 through 300000">>,
            [necto_audit]
        ),
        bootstrap_schema(
            alarm_startup_grace_ms,
            <<"Integer">>,
            <<"ms">>,
            60000,
            <<"0 through 86400000">>,
            [necto_alarm_conditions, opendsc_config]
        ),
        bootstrap_schema(
            alarm_raise_debounce_ms,
            <<"Integer">>,
            <<"ms">>,
            30000,
            <<"0 through 86400000">>,
            [necto_alarm_conditions, opendsc_config]
        ),
        bootstrap_schema(
            alarm_clear_debounce_ms,
            <<"Integer">>,
            <<"ms">>,
            30000,
            <<"0 through 86400000">>,
            [necto_alarm_conditions, opendsc_config]
        ),
        bootstrap_schema(
            alarm_duplicate_quiet_ms,
            <<"Integer">>,
            <<"ms">>,
            300000,
            <<"1 through 86400000">>,
            [necto_alarm_conditions, opendsc_config]
        ),
        bootstrap_schema(
            alarm_history_limit,
            <<"Integer">>,
            none,
            1000,
            <<"1 through 100000">>,
            [necto_alarm_store, necto_alarm_sup, opendsc_config]
        ),
        bootstrap_schema(
            alarm_history_disk_limit,
            <<"Integer">>,
            none,
            100000,
            <<"1 through 1000000 and at least alarm_history_limit">>,
            [necto_alarm_store, necto_alarm_sup, opendsc_config]
        ),
        bootstrap_schema(
            alarm_history_path,
            <<"Absolute filesystem path">>,
            none,
            required,
            <<"Private Linux path outside the release">>,
            [necto_alarm_store, necto_alarm_sup, opendsc_config]
        ),
        bootstrap_schema(
            alarm_memory_clear_threshold,
            <<"Number">>,
            none,
            0.6,
            <<"0 through 1 and less than the os_mon raise threshold">>,
            [necto_alarm_store, opendsc_config]
        ),
        bootstrap_schema(
            alarm_disk_clear_threshold,
            <<"Number">>,
            none,
            0.7,
            <<"0 through 1 and less than the os_mon raise threshold">>,
            [necto_alarm_store, opendsc_config]
        ),
        peer_schema(
            <<"peers[].id">>,
            <<"Nonempty UTF-8 string">>,
            none,
            required,
            <<"At most 4096 bytes without NUL; unique within the file; duplicates and unknown fields reject the complete document">>,
            [
                necto_alarm_store,
                necto_alarm_sup,
                opendsc_capture,
                opendsc_config,
                opendsc_registry,
                opendsc_routing,
                opendsc_screening,
                opendsc_service
            ]
        ),
        peer_schema(
            <<"peers[].diameter_host">>,
            <<"Diameter identity">>,
            none,
            required,
            <<"Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot; duplicate hosts are case-insensitive">>,
            [opendsc_config_schema, opendsc_config_store, opendsc_registry, opendsc_routing]
        ),
        peer_schema(
            <<"peers[].diameter_realm">>,
            <<"Diameter identity">>,
            none,
            required,
            <<"Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot">>,
            [opendsc_config_schema, opendsc_config_store, opendsc_registry, opendsc_screening]
        ),
        manager_reader(
            peer_schema(
                <<"peers[].enabled">>,
                <<"Boolean">>,
                none,
                true,
                <<"true enables the peer; false retires outbound attempts and inbound admission; OTP retires active transports">>,
                [opendsc_capture, opendsc_registry, opendsc_screening, opendsc_service]
            )
        ),
        manager_reader(
            peer_schema(
                <<"peers[].direction">>,
                <<"Enum">>,
                none,
                required,
                <<"inbound or outbound; unknown JSON fields reject the complete document">>,
                [
                    opendsc_config,
                    opendsc_registry,
                    opendsc_screening,
                    opendsc_sctp_transport,
                    opendsc_service
                ]
            )
        ),
        peer_schema(
            <<"peers[].s6a_node_type">>,
            <<"Enum">>,
            none,
            optional,
            <<"mme, sgsn, or combined for requests originated by this peer">>,
            [opendsc_config, opendsc_diameter_cb]
        ),
        peer_schema(
            <<"peers[].cx_transit">>,
            <<"Boolean">>,
            none,
            false,
            <<"Designates a Cx intermediate; does not grant authorization">>,
            [opendsc_config_schema, opendsc_diameter_cb]
        ),
        peer_schema(
            <<"peers[].transit_agent">>,
            <<"Boolean">>,
            none,
            false,
            <<"Designates an intermediate Diameter agent; does not grant authorization">>,
            [opendsc_config_schema, opendsc_diameter_cb]
        ),
        peer_schema(
            <<"peers[].advertised_applications">>,
            <<"Array of Application-Ids">>,
            none,
            optional,
            <<
                "Nonempty, unique after normalization; accepts case-insensitive cx, sh, s6a/s6d, "
                "s13, slg, slh, decimal strings or numeric IDs for 16777216, 16777217, 16777251, "
                "16777252, 16777255 or 16777291 with an application_modules binding; replaces Relay in this peer's "
                "CER/CEA"
            >>,
            [opendsc_config_schema, opendsc_service]
        ),
        manager_reader(
            peer_schema(
                <<"peers[].address">>,
                <<"Literal IP address">>,
                none,
                required,
                <<"IPv4 or IPv6 accepted by inet:parse_address/1; exactly one of address or addresses">>,
                [opendsc_config, opendsc_registry, opendsc_service]
            )
        ),
        manager_reader(
            peer_schema(
                <<"peers[].port">>,
                <<"Integer">>,
                none,
                required,
                <<"Outbound only, 1 through 65535; forbidden for inbound peers">>,
                [opendsc_config, opendsc_registry, opendsc_sctp_transport, opendsc_service]
            )
        ),
        manager_reader(
            peer_schema(
                <<"peers[].local_address">>,
                <<"Literal IP address">>,
                none,
                required,
                <<"Required for every peer, inbound or outbound; exactly one of local_address or local_addresses; family must match address">>,
                [opendsc_config, opendsc_registry, opendsc_service]
            )
        ),
        manager_reader(
            peer_schema(
                <<"peers[].addresses">>,
                <<"Array of literal IP addresses">>,
                none,
                none,
                <<"SCTP only; one or two distinct addresses of one family; exclusive with address; count must equal local_addresses">>,
                [
                    necto_alarm_store,
                    opendsc_config,
                    opendsc_registry,
                    opendsc_sctp_transport,
                    opendsc_service
                ]
            )
        ),
        manager_reader(
            peer_schema(
                <<"peers[].local_addresses">>,
                <<"Array of literal IP addresses">>,
                none,
                none,
                <<"SCTP only; one or two distinct addresses of one family; exclusive with local_address">>,
                [opendsc_config, opendsc_registry, opendsc_service]
            )
        ),
        manager_reader(
            peer_schema(
                <<"peers[].transport">>,
                <<"Enum">>,
                none,
                tcp,
                <<"tcp or sctp">>,
                [
                    necto_alarm_store,
                    opendsc_capture,
                    opendsc_config,
                    opendsc_config_store,
                    opendsc_registry,
                    opendsc_service
                ]
            )
        ),
        manager_reader(
            peer_schema(
                <<"peers[].bind_device">>,
                <<"Linux interface or VRF device name">>,
                none,
                optional,
                <<"1 to 15 bytes, no slash or whitespace; binds every socket of the peer to the device">>,
                [opendsc_config, opendsc_service]
            )
        ),
        manager_reader(
            peer_schema(
                <<"peers[].sctp_parameters">>,
                <<"Nonempty string">>,
                none,
                optional,
                <<"SCTP peers only; name of a sctp_parameter_sets entry or default; omitted selects the built-in default set">>,
                [opendsc_config, opendsc_registry]
            )
        ),
        peer_schema(
            sctp_parameter_sets,
            <<"Object of named sets">>,
            none,
            #{},
            <<"Names other than default; keys heartbeat_ms 1-3600000, path_max_retrans 1-20, assoc_max_retrans 1-40, rto_initial_ms/rto_min_ms/rto_max_ms 1-3600000 with min <= initial <= max, sack_delay_ms 1-500; omitted keys take the default set">>,
            [opendsc_config]
        ),
        route_schema(
            <<"backends[].alarm_raise_count">>,
            <<"Positive integer">>,
            none,
            5,
            <<"1 through 100000; failure or timeout count that raises the alarm">>,
            [opendsc_backend_health, opendsc_diameter_cb]
        ),
        route_schema(
            <<"backends[].alarm_clear_count">>,
            <<"Positive integer">>,
            none,
            2,
            <<"1 through 99999 and below alarm_raise_count; clear when recent count is lower">>,
            [opendsc_backend_health, opendsc_diameter_cb]
        ),
        route_schema(
            <<"backends[].alarm_window_ms">>,
            <<"Integer">>,
            <<"ms">>,
            60000,
            <<"1 through 86400000; rolling window for both thresholds">>,
            [opendsc_backend_health, opendsc_diameter_cb]
        ),
        manager_reader(
            route_schema(
                management_users,
                <<"Array of credential records">>,
                none,
                [],
                <<"Optional; unique IDs/digests, explicit roles, retain an enabled administrator when nonempty">>,
                [opendsc_config]
            )
        ),
        route_schema(
            routes,
            <<"Array">>,
            none,
            [],
            <<"Optional array; non-array fails whole-file validation">>,
            [
                necto_alarm_conditions,
                necto_alarm_sup,
                opendsc_config,
                opendsc_diameter_cb,
                opendsc_registry,
                opendsc_routing,
                opendsc_screening,
                opendsc_service
            ]
        ),
        route_schema(
            <<"routes[].id">>,
            <<"Nonempty UTF-8 string">>,
            none,
            optional,
            <<"Unique, at most 4096 bytes, without NUL; legacy routes may omit it">>,
            [opendsc_config_store]
        ),
        route_schema(
            <<"routes[].realm">>,
            <<"Diameter identity">>,
            none,
            required,
            <<"Case-insensitive realm key; same Application-Id may have distinct ordered match expressions">>,
            [
                necto_alarm_conditions,
                necto_alarm_sup,
                opendsc_config,
                opendsc_registry,
                opendsc_routing,
                opendsc_screening
            ]
        ),
        route_schema(
            <<"routes[].peer_id">>,
            <<"Nonempty string">>,
            none,
            optional,
            <<"Legacy alternative to peers; exact id of a retained valid peer">>,
            [
                necto_alarm_conditions,
                opendsc_config,
                opendsc_diameter_cb,
                opendsc_registry,
                opendsc_routing,
                opendsc_screening
            ]
        ),
        route_schema(
            <<"routes[].application_id">>,
            <<"Unsigned integer or wildcard">>,
            none,
            <<"any">>,
            <<"Omitted means any; otherwise 0 through 4294967295">>,
            [opendsc_config, opendsc_config_store, opendsc_routing]
        ),
        route_schema(
            <<"routes[].action">>,
            <<"Enum">>,
            none,
            <<"relay">>,
            <<"Relay only">>,
            [opendsc_config]
        ),
        route_schema(
            <<"routes[].peers">>,
            <<"Array of candidates">>,
            none,
            required_with_peer_id_alternative,
            <<"Nonempty; at most four named-route candidates; unique exact retained peer IDs">>,
            [
                necto_alarm_conditions,
                opendsc_config,
                opendsc_diameter_cb,
                opendsc_registry,
                opendsc_routing,
                opendsc_screening
            ]
        ),
        route_schema(
            <<"routes[].peers[].priority">>,
            <<"Integer">>,
            none,
            1,
            <<"0 through 65535; higher priority wins">>,
            [opendsc_config, opendsc_routing]
        ),
        route_schema(
            <<"routes[].peers[].weight">>,
            <<"Integer">>,
            none,
            1,
            <<"1 through 1000">>,
            [opendsc_config, opendsc_routing]
        ),
        route_schema(
            <<"routes[].timeout_ms">>,
            <<"Integer">>,
            <<"ms">>,
            1000,
            <<"100 through 5000 per peer attempt">>,
            [opendsc_config, opendsc_diameter_cb, opendsc_routing]
        ),
        route_schema(
            <<"routes[].failover">>,
            <<"Object">>,
            none,
            #{on_timeout => false, result_codes => []},
            <<"Distinct base Result-Codes 3000 through 5999; connection failures always permit retry">>,
            [opendsc_config, opendsc_diameter_cb]
        ),
        route_schema(
            <<"routes[].match">>,
            <<"AVP expression">>,
            none,
            optional,
            <<"Exact Application-Id required; 32 nodes, depth 8, path 8; dictionary resolution is deferred to routing">>,
            [opendsc_config, opendsc_routing]
        ),
        route_schema(
            default_route,
            <<"Route object">>,
            none,
            optional,
            <<"Same peer, timeout and failover rules; uncapped candidate count; AVP match forbidden">>,
            [opendsc_config, opendsc_routing, opendsc_screening, opendsc_service]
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
        cold,
        startup_failure,
        Readers
    ).

manager_reader(Entry) ->
    Entry#{readers := lists:usort([opendsc_config | maps:get(readers, Entry)])}.

global_schema(Parameter, Type, Unit, _ExampleDefault, ValidValues, Readers) ->
    Entry = (peer_schema(Parameter, Type, Unit, required, ValidValues, Readers))#{
        parameter := <<"global.", (atom_to_binary(Parameter))/binary>>
    },
    case Parameter of
        origin_host -> manager_reader(Entry);
        _ -> Entry
    end.

peer_schema(Parameter, Type, Unit, Default, ValidValues, Readers) ->
    schema_entry(
        Parameter,
        peer_file,
        Type,
        Unit,
        Default,
        ValidValues,
        warm,
        document_rejection,
        Readers
    ).

route_schema(Parameter, Type, Unit, Default, ValidValues, Readers) ->
    schema_entry(
        Parameter,
        peer_file,
        Type,
        Unit,
        Default,
        ValidValues,
        hot,
        document_rejection,
        Readers
    ).

schema_entry(
    Parameter, Source, Type, Unit, Default, ValidValues, ChangeClass, InvalidEffect, Readers
) ->
    NormalizedReaders =
        case lists:member(Parameter, [tc_ms, tw_ms, capx_timeout_ms, dpa_timeout_ms]) of
            true -> Readers;
            false -> lists:delete(opendsc_config, Readers)
        end,
    #{
        parameter => Parameter,
        source => Source,
        type => Type,
        unit => Unit,
        default => Default,
        valid_values => ValidValues,
        change_class => ChangeClass,
        invalid_effect => InvalidEffect,
        readers => lists:usort([opendsc_config_schema | NormalizedReaders])
    }.

-doc "Return the Diameter settings owned by the operational global object. Introduced in 0.1.0.".
-spec global_settings() -> [atom()].
global_settings() ->
    [
        origin_host,
        origin_realm,
        vendor_id,
        tc_ms,
        tw_ms,
        capx_timeout_ms,
        dpa_timeout_ms
    ].

-doc "Validate startup storage paths and reject Diameter settings moved to JSON. Introduced in 0.1.0.".
-spec bootstrap_files(map()) -> {ok, map()} | {error, map()}.
bootstrap_files(Input) when is_map(Input) ->
    try
        case
            [
                Key
             || Key <- [listen_address, listen_port, listen_device, sctp_listeners],
                maps:is_key(Key, Input)
            ]
        of
            [] -> ok;
            [Obsolete | _] -> invalid(Obsolete, obsolete_setting)
        end,
        case [Key || Key <- global_settings(), maps:is_key(Key, Input)] of
            [] -> ok;
            [Key | _] -> invalid(Key, moved_to_global)
        end,
        {ok, Input#{
            diameter_file => path(required(diameter_file, Input)),
            config_state_dir => state_directory(required(config_state_dir, Input))
        }}
    catch
        throw:{invalid, Key0, Reason} ->
            {error, #{event => <<"config.bootstrap_invalid">>, setting => Key0, reason => Reason}}
    end;
bootstrap_files(_) ->
    {error, #{
        event => <<"config.bootstrap_invalid">>, setting => bootstrap, reason => invalid_type
    }}.

-doc "Validate effective startup settings using the authoritative JSON global object. Introduced in 0.1.0.".
-spec bootstrap_global(map(), map()) -> {ok, config()} | {error, map()}.
bootstrap_global(Input, Global) when is_map(Input) ->
    try
        bootstrap(maps:merge(Input, global_input(Global)))
    catch
        throw:{invalid, Key, Reason} ->
            {error, #{event => <<"config.bootstrap_invalid">>, setting => Key, reason => Reason}}
    end.

-doc "Validate JSON Diameter global settings without starting services. Introduced in 0.1.0.".
-spec global(map()) -> {ok, diameter_global()} | {error, map()}.
global(Input) ->
    try
        {ok, global_values(global_input(Input))}
    catch
        throw:{invalid, Key, Reason} ->
            rejection([#{field => Key, reason => Reason}])
    end.

-doc "Validate obsolete stored SCTP globals for offline recovery only. Introduced in 0.1.0.".
-spec legacy_sctp_listeners(term()) -> boolean().
legacy_sctp_listeners(Values) ->
    try
        ensure(is_list(Values), sctp_listeners, invalid_listener),
        Fields = [{atom_to_binary(Key), Key} || Key <- [id, addresses, port, device]],
        Entries = [
            begin
                ensure(is_map(Value), sctp_listeners, invalid_listener),
                ensure(
                    maps:keys(Value) -- [Name || {Name, _} <- Fields] =:= [],
                    sctp_listeners,
                    unknown_field
                ),
                maps:from_list([
                    {Key, Entry}
                 || {Name, Key} <- Fields, {ok, Entry} <- [maps:find(Name, Value)]
                ])
            end
         || Value <- Values
        ],
        _ = listeners(Entries, sctp_listeners, sctp),
        true
    catch
        throw:{invalid, _, _} -> false
    end.

global_input(Input) when is_map(Input) ->
    Fields = [{atom_to_binary(Key), Key} || Key <- global_settings()],
    ensure(maps:keys(Input) -- [Name || {Name, _} <- Fields] =:= [], global, unknown_field),
    maps:from_list([{Key, required(Name, Input)} || {Name, Key} <- Fields]);
global_input(_) ->
    invalid(global, invalid_structure).

global_values(C) ->
    #{
        origin_host => host_identity(required(origin_host, C), origin_host),
        origin_realm => realm_identity(required(origin_realm, C), origin_realm),
        vendor_id => integer(required(vendor_id, C), vendor_id, 0, 16#FFFFFFFF),
        tc_ms => timer_value(tc_ms, required(tc_ms, C)),
        tw_ms => timer_value(tw_ms, required(tw_ms, C)),
        capx_timeout_ms => timer_value(capx_timeout_ms, required(capx_timeout_ms, C)),
        dpa_timeout_ms => timer_value(dpa_timeout_ms, required(dpa_timeout_ms, C))
    }.

timer_value(tw_ms, Value) ->
    integer(Value, tw_ms, 6000, infinity);
timer_value(Field, Value) ->
    positive(Value, Field).

-doc "Overlay validated operational globals and rebuild derived listener configuration. Introduced in 0.1.0.".
-spec effective_config(config(), operational()) -> {ok, config()} | {error, map()}.
effective_config(Config, #{global := Global}) ->
    try
        Combined = maps:merge(Config, Global),
        Catalogue = listener_catalogue(Combined),
        Legacy = legacy_map(maps:get(legacy_inbound_listener_map, Combined, #{}), Catalogue),
        {ok, Combined#{listener_catalogue => Catalogue, legacy_inbound_listener_map => Legacy}}
    catch
        throw:{invalid, Key, Reason} ->
            rejection([#{field => Key, reason => Reason}])
    end;
effective_config(Config, _) ->
    {ok, Config}.

-doc "Validate effective bootstrap values without reading files; startup uses bootstrap_files/1 and bootstrap_global/2. Introduced in 0.1.0.".
-spec bootstrap(map()) -> {ok, config()} | {error, map()}.
bootstrap(Input) when is_map(Input) ->
    Defaults = #{
        vendor_id => 10415,
        tc_ms => 30000,
        tw_ms => 30000,
        capx_timeout_ms => 5000,
        dpa_timeout_ms => 2000,
        incoming_maxlen => 4194304,
        drain_timeout_ms => 30000,
        audit_timeout_ms => 5000,
        config_history_limit => 10,
        config_persist_retry_ms => 5000,
        backup_directory => <<"/var/lib/opendsc/backups">>,
        backup_key_file => <<"/var/lib/opendsc/backup.key">>,
        backup_bootstrap_file => <<"/etc/opendsc/sys.config">>,
        pseudonym_key_file => <<"/var/lib/opendsc/pseudonym.key">>,
        capture_retention_ms => 86400000,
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
        case
            [
                Key
             || Key <- [listen_address, listen_port, listen_device, sctp_listeners],
                maps:is_key(Key, Input)
            ]
        of
            [] -> ok;
            [Obsolete | _] -> invalid(Obsolete, obsolete_setting)
        end,
        C = maps:merge(maps:merge(Defaults, local_doic_defaults()), Input),
        Validated = maps:merge(global_values(C), #{
            diameter_file => path(required(diameter_file, C)),
            config_state_dir => state_directory(required(config_state_dir, C)),
            backup_directory => protected_path(required(backup_directory, C), backup_directory),
            backup_key_file => protected_path(required(backup_key_file, C), backup_key_file),
            backup_bootstrap_file =>
                protected_path(required(backup_bootstrap_file, C), backup_bootstrap_file),
            pseudonym_key_file =>
                protected_path(required(pseudonym_key_file, C), pseudonym_key_file),
            capture_directory =>
                protected_path(required(capture_directory, C), capture_directory),
            capture_storage_quota_bytes =>
                positive(required(capture_storage_quota_bytes, C), capture_storage_quota_bytes),
            capture_retention_ms => integer(
                required(capture_retention_ms, C), capture_retention_ms, 1, 604800000
            ),
            config_history_limit => positive(
                required(config_history_limit, C), config_history_limit
            ),
            config_persist_retry_ms => integer(
                required(config_persist_retry_ms, C), config_persist_retry_ms, 1, 3600000
            ),
            tcp_listeners => listeners(maps:get(tcp_listeners, C, []), tcp_listeners, tcp),
            incoming_maxlen => integer(
                required(incoming_maxlen, C), incoming_maxlen, 20, 16777215
            ),
            application_modules => application_modules(maps:get(application_modules, C, #{})),
            drain_timeout_ms => integer(
                required(drain_timeout_ms, C), drain_timeout_ms, 1000, 300000
            ),
            audit_timeout_ms => integer(
                required(audit_timeout_ms, C), audit_timeout_ms, 100, 300000
            ),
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
        }),
        DiskLimit = integer(
            required(alarm_history_disk_limit, C),
            alarm_history_disk_limit,
            maps:get(alarm_history_limit, Validated),
            1000000
        ),
        Normalized = maps:merge(
            maps:merge(Validated#{alarm_history_disk_limit => DiskLimit}, local_doic_settings(C)),
            maps:merge(
                maps:merge(maps:with([alarm_history_path], C), otlp_settings(C)),
                doic_authority_settings(C)
            )
        ),
        Catalogue = listener_catalogue(Normalized),
        LegacyMap = legacy_map(maps:get(legacy_inbound_listener_map, C, #{}), Catalogue),
        {ok,
            maps:merge(
                Normalized#{
                    listener_catalogue => Catalogue, legacy_inbound_listener_map => LegacyMap
                },
                maps:merge(optional_pseudonym_key_id(C), optional_pseudonym_key_files(C))
            )}
    catch
        throw:{invalid, K, R} ->
            {error, #{event => <<"config.bootstrap_invalid">>, setting => K, reason => R}}
    end;
bootstrap(_) ->
    {error, #{
        event => <<"config.bootstrap_invalid">>, setting => bootstrap, reason => invalid_type
    }}.

-doc "Validate local overload-observation settings and apply their defaults. Introduced in 0.1.0.".
-spec local_doic_bootstrap(map()) -> {ok, map()} | {error, map()}.
local_doic_bootstrap(Input) when is_map(Input) ->
    try
        {ok, local_doic_settings(maps:merge(local_doic_defaults(), Input))}
    catch
        throw:{invalid, Key, Reason} ->
            {error, #{event => <<"config.bootstrap_invalid">>, setting => Key, reason => Reason}}
    end;
local_doic_bootstrap(_) ->
    {error, #{
        event => <<"config.bootstrap_invalid">>, setting => bootstrap, reason => invalid_type
    }}.

local_doic_defaults() ->
    #{
        local_capacity_reference => undefined,
        local_high_watermark_percent => 80,
        local_clear_watermark_percent => 60,
        local_reduction_percent => 25,
        local_report_validity_seconds => 30
    }.

local_doic_settings(Config) ->
    Capacity =
        case maps:get(local_capacity_reference, Config) of
            undefined -> undefined;
            Value -> integer(Value, local_capacity_reference, 1, 2147483647)
        end,
    High = integer(
        maps:get(local_high_watermark_percent, Config), local_high_watermark_percent, 1, 100
    ),
    #{
        local_capacity_reference => Capacity,
        local_high_watermark_percent => High,
        local_clear_watermark_percent => integer(
            maps:get(local_clear_watermark_percent, Config),
            local_clear_watermark_percent,
            0,
            High - 1
        ),
        local_reduction_percent => integer(
            maps:get(local_reduction_percent, Config), local_reduction_percent, 1, 100
        ),
        local_report_validity_seconds => integer(
            maps:get(local_report_validity_seconds, Config), local_report_validity_seconds, 1, 86400
        )
    }.

doic_authority_settings(Config) ->
    Keys = [
        doic_authority_endpoint,
        doic_authority_ca_file,
        doic_authority_server_identity,
        doic_authority_client_cert_file,
        doic_authority_client_key_file,
        doic_authority_connect_timeout_ms,
        doic_authority_request_timeout_ms
    ],
    case maps:with(Keys, Config) of
        Empty when map_size(Empty) =:= 0 ->
            #{};
        _ ->
            Connect = integer(
                maps:get(doic_authority_connect_timeout_ms, Config, 3000),
                doic_authority_connect_timeout_ms,
                100,
                30000
            ),
            Request = integer(
                maps:get(doic_authority_request_timeout_ms, Config, 5000),
                doic_authority_request_timeout_ms,
                Connect,
                30000
            ),
            #{
                doic_authority_endpoint => doic_authority_endpoint(
                    required(doic_authority_endpoint, Config)
                ),
                doic_authority_ca_file => protected_path(
                    required(doic_authority_ca_file, Config), doic_authority_ca_file
                ),
                doic_authority_server_identity => doic_authority_server_identity(
                    required(doic_authority_server_identity, Config)
                ),
                doic_authority_client_cert_file => protected_path(
                    required(doic_authority_client_cert_file, Config),
                    doic_authority_client_cert_file
                ),
                doic_authority_client_key_file => protected_path(
                    required(doic_authority_client_key_file, Config), doic_authority_client_key_file
                ),
                doic_authority_connect_timeout_ms => Connect,
                doic_authority_request_timeout_ms => Request
            }
    end.

doic_authority_endpoint(Value) when is_binary(Value), byte_size(Value) =< 2048 ->
    try uri_string:parse(Value) of
        #{scheme := Scheme, host := Host, path := <<"/", _/binary>>} = Uri when
            is_binary(Scheme), is_binary(Host), byte_size(Host) > 0
        ->
            PortValid =
                case maps:get(port, Uri, undefined) of
                    undefined -> true;
                    Port -> is_integer(Port) andalso Port >= 1 andalso Port =< 65535
                end,
            Printable = lists:all(fun(C) -> C >= 33 andalso C =< 126 end, binary_to_list(Value)),
            ensure(
                string:lowercase(Scheme) =:= <<"https">> andalso PortValid andalso Printable andalso
                    not maps:is_key(userinfo, Uri) andalso not maps:is_key(fragment, Uri),
                doic_authority_endpoint,
                invalid_endpoint
            ),
            Value;
        _ ->
            invalid(doic_authority_endpoint, invalid_endpoint)
    catch
        error:badarg -> invalid(doic_authority_endpoint, invalid_endpoint)
    end;
doic_authority_endpoint(_) ->
    invalid(doic_authority_endpoint, invalid_endpoint).

doic_authority_server_identity(Value) ->
    Identity = host_identity(Value, doic_authority_server_identity),
    case inet:parse_address(binary_to_list(Identity)) of
        {ok, _} -> invalid(doic_authority_server_identity, invalid_identity);
        {error, einval} -> Identity
    end.

optional_pseudonym_key_id(Config) ->
    case maps:get(pseudonym_active_key_id, Config, undefined) of
        undefined ->
            #{};
        <<>> ->
            #{};
        KeyId when is_binary(KeyId), byte_size(KeyId) =< 63 ->
            case
                re:run(
                    KeyId,
                    <<"^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$">>,
                    [{capture, none}]
                )
            of
                match -> #{pseudonym_active_key_id => KeyId};
                nomatch -> invalid(pseudonym_active_key_id, invalid_key_id)
            end;
        _ ->
            invalid(pseudonym_active_key_id, invalid_key_id)
    end.

optional_pseudonym_key_files(Config) ->
    case maps:get(pseudonym_key_files, Config, #{}) of
        Files when is_map(Files), map_size(Files) > 0, map_size(Files) =< 11 ->
            ActiveKeyId = maps:get(pseudonym_active_key_id, Config, undefined),
            ensure(
                is_binary(ActiveKeyId) andalso maps:is_key(ActiveKeyId, Files),
                pseudonym_key_files,
                active_key_missing
            ),
            Validated = maps:fold(
                fun(KeyId, Path, Acc) ->
                    ensure(valid_pseudonym_key_id(KeyId), pseudonym_key_files, invalid_key_id),
                    Acc#{KeyId => protected_path(Path, pseudonym_key_files)}
                end,
                #{},
                Files
            ),
            LegacyPath = maps:get(pseudonym_key_file, Config, undefined),
            ensure(
                maps:get(ActiveKeyId, Validated) =:= protected_path(LegacyPath, pseudonym_key_file),
                pseudonym_key_files,
                active_key_path_mismatch
            ),
            #{pseudonym_key_files => Validated};
        Files when is_map(Files), map_size(Files) =:= 0 ->
            #{};
        _ ->
            invalid(pseudonym_key_files, invalid_key_ring)
    end.

valid_pseudonym_key_id(KeyId) when is_binary(KeyId), byte_size(KeyId) =< 63 ->
    re:run(
        KeyId,
        <<"^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$">>,
        [{capture, none}]
    ) =:= match;
valid_pseudonym_key_id(_) ->
    false.

otlp_settings(C) ->
    case {maps:find(otlp_endpoint, C), maps:find(otlp_authorization_secret_ref, C)} of
        {error, error} ->
            #{};
        {error, {ok, _}} ->
            invalid(otlp_authorization_secret_ref, endpoint_required);
        {{ok, Endpoint}, error} ->
            _ = secure_otlp_endpoint(Endpoint),
            invalid(otlp_authorization_secret_ref, required);
        {{ok, Endpoint}, {ok, SecretRef}} ->
            #{
                otlp_endpoint => secure_otlp_endpoint(Endpoint),
                otlp_authorization_secret_ref => secret_reference(SecretRef)
            }
    end.

secure_otlp_endpoint(Value) when
    is_binary(Value), byte_size(Value) > 0, byte_size(Value) =< 2048
->
    try uri_string:parse(Value) of
        #{scheme := Scheme, host := Host} = Uri when
            is_binary(Scheme), is_binary(Host), byte_size(Host) > 0, byte_size(Host) =< 253
        ->
            PortValid =
                case maps:get(port, Uri, undefined) of
                    undefined -> true;
                    Port -> is_integer(Port) andalso Port >= 1 andalso Port =< 65535
                end,
            HostValid = lists:all(
                fun(C) -> C >= 33 andalso C =< 126 end, binary_to_list(Host)
            ),
            ensure(
                string:lowercase(Scheme) =:= <<"https">> andalso PortValid andalso HostValid andalso
                    not maps:is_key(userinfo, Uri) andalso not maps:is_key(fragment, Uri),
                otlp_endpoint,
                invalid_endpoint
            ),
            Value;
        _ ->
            invalid(otlp_endpoint, invalid_endpoint)
    catch
        error:badarg -> invalid(otlp_endpoint, invalid_endpoint)
    end;
secure_otlp_endpoint(_) ->
    invalid(otlp_endpoint, invalid_endpoint).

secret_reference(Value) when is_binary(Value), byte_size(Value) =< 128 ->
    case re:run(Value, <<"^[A-Z][A-Z0-9_]*$">>, [{capture, none}]) of
        match -> Value;
        nomatch -> invalid(otlp_authorization_secret_ref, invalid_reference)
    end;
secret_reference(_) ->
    invalid(otlp_authorization_secret_ref, invalid_reference).

application_modules(Overrides) when is_map(Overrides) ->
    Defaults = #{
        16777251 => #{alias => s6a, dictionary => opendsc_s6a_r19},
        16777252 => #{alias => s13, dictionary => opendsc_s13_r19},
        16777217 => #{alias => sh, dictionary => opendsc_sh_r19},
        16777255 => #{alias => slg, dictionary => opendsc_slg_r19},
        16777291 => #{alias => slh, dictionary => opendsc_slh_r19}
    },
    Modules = maps:merge(Defaults, Overrides),
    Normalized = maps:map(
        fun(ApplicationId, Binding) -> application_module(ApplicationId, Binding) end,
        Modules
    ),
    Aliases = [maps:get(alias, Binding) || Binding <- maps:values(Normalized)],
    ensure(
        length(Aliases) =:= length(lists:usort(Aliases)),
        application_modules,
        duplicate_alias
    ),
    Normalized;
application_modules(_) ->
    invalid(application_modules, invalid_structure).

application_module(ApplicationId, Binding) when
    is_integer(ApplicationId),
    ApplicationId > 0,
    ApplicationId =< 16#FFFFFFFF,
    is_map(Binding)
->
    ensure(
        lists:sort(maps:keys(Binding)) =:= [alias, dictionary],
        application_modules,
        invalid_binding
    ),
    Alias = maps:get(alias, Binding),
    Dictionary = maps:get(dictionary, Binding),
    ensure(is_atom(Alias), application_modules, invalid_alias),
    ensure(is_atom(Dictionary), application_modules, invalid_dictionary),
    case code:ensure_loaded(Dictionary) of
        {module, Dictionary} ->
            ensure(
                erlang:function_exported(Dictionary, msg_header, 1) andalso
                    erlang:function_exported(Dictionary, msg_name, 2),
                application_modules,
                invalid_dictionary
            ),
            Binding;
        {error, _} ->
            invalid(application_modules, dictionary_unavailable)
    end;
application_module(_, _) ->
    invalid(application_modules, invalid_binding).

-doc """
Validate F12 partner and role candidates against the supplied peer set.
Returns normalized candidates when their structure and constraints are valid,
or a bounded rejection. Removal rules are limited to root DRMP (vendor 0,
code 301) for supported S6a/S6d request commands whose dictionary grammar
marks it optional. This helper validates candidates; configuration
publication and runtime authorization remain separate responsibilities.
Introduced in 0.1.0.
""".
-spec validate_f12_candidates(term(), term(), [peer()]) -> {ok, map()} | {error, map()}.
validate_f12_candidates(Partners, Roles, Peers) when
    is_list(Partners), is_list(Roles), is_list(Peers)
->
    validate_f12_candidates(Partners, Roles, Peers, #{});
validate_f12_candidates(_, _, _) ->
    rejection([#{field => document, reason => invalid_structure}]).

validate_f12_candidates(Partners, Roles, Peers, Context) ->
    try
        json_value(Partners),
        json_value(Roles),
        Modules = application_bindings(Context),
        PeerIds = maps:from_list([{maps:get(id, Peer), Peer} || Peer <- Peers]),
        NormalizedPartners = [f12_partner(Partner, PeerIds, Modules) || Partner <- Partners],
        unique_f12([maps:get(id, P) || P <- NormalizedPartners], partners, duplicate_id),
        unique_f12(
            lists:append([maps:get(peer_ids, P) || P <- NormalizedPartners]),
            partners,
            duplicate_peer
        ),
        NormalizedRoles = [f12_role(Role, Modules) || Role <- Roles],
        case opendsc_roles:compile(NormalizedRoles) of
            {ok, _} -> ok;
            {error, RoleReason} -> invalid(roles, RoleReason)
        end,
        {ok, #{partners => NormalizedPartners, roles => NormalizedRoles}}
    catch
        throw:{invalid, Key, Reason} ->
            rejection([#{field => safe_field(Key), reason => Reason}])
    end.

f12_partner(Partner, PeerIds, Modules) when is_map(Partner) ->
    f12_keys(
        Partner,
        [
            <<"id">>,
            <<"peer_ids">>,
            <<"inbound_origin_realms">>,
            <<"outbound_destination_realms">>,
            <<"applications">>,
            <<"commands">>,
            <<"screening_mode">>,
            <<"on_reject">>,
            <<"remove_avps">>,
            <<"origin_node_types">>
        ],
        partners
    ),
    Ids = f12_list(maps:get(<<"peer_ids">>, Partner, []), peer_ids, fun peer_identifier_value/1),
    lists:foreach(
        fun(Id) -> ensure(maps:is_key(Id, PeerIds), peer_ids, unknown_peer) end,
        Ids
    ),
    Origins = f12_realms(maps:get(<<"inbound_origin_realms">>, Partner, []), inbound_origin_realms),
    Destinations = f12_realms(
        maps:get(<<"outbound_destination_realms">>, Partner, []), outbound_destination_realms
    ),
    Applications = f12_list(
        maps:get(<<"applications">>, Partner, []),
        applications,
        fun(Value) -> application_value(Value, applications, Modules) end
    ),
    Commands = f12_list(
        maps:get(<<"commands">>, Partner, []),
        commands,
        fun(Value) -> command_value(Value, Applications, Modules) end
    ),
    RemovalRules = f12_removal_rules(
        maps:get(<<"remove_avps">>, Partner, []),
        Applications,
        Commands,
        Modules
    ),
    NodeTypes = f12_origin_node_types(maps:get(<<"origin_node_types">>, Partner, [])),
    lists:foreach(
        fun(Id) ->
            case maps:get(Id, PeerIds) of
                #{origin_host := Host, s6a_node_type := Type} ->
                    lists:foreach(
                        fun(#{origin_host := Origin, node_type := Mapped}) ->
                            ensure(
                                identity_host(Origin) =/= identity_host(Host) orelse
                                    Mapped =:= Type,
                                origin_node_types,
                                conflicting_node_type
                            )
                        end,
                        NodeTypes
                    );
                _ ->
                    ok
            end
        end,
        Ids
    ),
    Normalized = #{
        id => nonempty(required(<<"id">>, Partner), id),
        peer_ids => Ids,
        inbound_origin_realms => Origins,
        outbound_destination_realms => Destinations,
        applications => Applications,
        commands => Commands,
        on_reject => f12_action(required(<<"on_reject">>, Partner)),
        remove_avps => RemovalRules,
        origin_node_types => NodeTypes
    },
    case maps:find(<<"screening_mode">>, Partner) of
        error ->
            Normalized;
        {ok, Mode} ->
            Normalized#{screening_mode => f12_screening_mode(Mode, Origins, Destinations)}
    end;
f12_partner(_, _, _) ->
    invalid(partners, invalid_structure).

f12_screening_mode(<<"enforce">>, _, _) ->
    enforce;
f12_screening_mode(<<"allow_all">>, Origins, Destinations) ->
    ensure(Origins =/= [] andalso Destinations =/= [], screening_mode, empty_realm_scope),
    allow_all;
f12_screening_mode(_, _, _) ->
    invalid(screening_mode, invalid_mode).

f12_origin_node_types(Entries) when is_list(Entries) ->
    Normalized = [
        begin
            ensure(is_map(Entry), origin_node_types, invalid_structure),
            f12_keys(Entry, [<<"origin_host">>, <<"node_type">>], origin_node_types),
            #{
                origin_host => host_identity(required(<<"origin_host">>, Entry), origin_node_types),
                node_type => s6a_node_type(required(<<"node_type">>, Entry), origin_node_types)
            }
        end
     || Entry <- Entries
    ],
    unique_f12(
        [identity_host(maps:get(origin_host, Entry)) || Entry <- Normalized],
        origin_node_types,
        duplicate_origin
    ),
    Normalized;
f12_origin_node_types(_) ->
    invalid(origin_node_types, invalid_structure).

s6a_node_type(<<"mme">>, _) -> mme;
s6a_node_type(<<"sgsn">>, _) -> sgsn;
s6a_node_type(<<"combined">>, _) -> combined;
s6a_node_type(_, Key) -> invalid(Key, invalid_node_type).

validation_mode(<<"strict">>, _) -> strict;
validation_mode(<<"non_strict">>, _) -> non_strict;
validation_mode(_, Key) -> invalid(Key, invalid_mode).

f12_removal_rules(Rules, Applications, Commands, Modules) when is_list(Rules) ->
    Normalized = [f12_removal_rule(Rule, Modules) || Rule <- Rules],
    unique_f12(Normalized, remove_avps, duplicate_value),
    unique_f12(
        [
            {maps:get(application_id, Rule), maps:get(command_code, Rule), maps:get(path, Rule)}
         || Rule <- Normalized
        ],
        remove_avps,
        duplicate_path
    ),
    lists:foreach(
        fun(#{application_id := ApplicationId, command_code := CommandCode}) ->
            ensure(
                lists:member(ApplicationId, Applications),
                remove_avps,
                application_not_allowed
            ),
            ensure(
                lists:member(CommandCode, Commands) orelse
                    lists:member(
                        #{application_id => ApplicationId, command_code => CommandCode}, Commands
                    ),
                remove_avps,
                command_not_allowed
            )
        end,
        Normalized
    ),
    Normalized;
f12_removal_rules(_, _, _, _) ->
    invalid(remove_avps, invalid_structure).

f12_removal_rule(Rule, Modules) when is_map(Rule) ->
    f12_keys(
        Rule,
        [<<"application_id">>, <<"command_code">>, <<"max_depth">>, <<"path">>],
        remove_avps
    ),
    ApplicationId = application_value(
        required(<<"application_id">>, Rule),
        remove_avps,
        Modules
    ),
    CommandCode = scoped_code(required(<<"command_code">>, Rule), ApplicationId, Modules),
    MaxDepth = integer(required(<<"max_depth">>, Rule), remove_avps, 1, 8),
    Path = f12_list(
        required(<<"path">>, Rule),
        remove_avps,
        fun f12_removal_path_segment/1
    ),
    ensure(length(Path) =< MaxDepth, remove_avps, path_exceeds_max_depth),
    ensure(
        ApplicationId =:= 16777251 andalso
            CommandCode >= 316 andalso CommandCode =< 323 andalso
            Path =:= [#{vendor_id => 0, code => 301}] andalso
            removable_drmp_command(CommandCode),
        remove_avps,
        unproven_removal
    ),
    #{
        application_id => ApplicationId,
        command_code => CommandCode,
        max_depth => MaxDepth,
        path => Path
    };
f12_removal_rule(_, _) ->
    invalid(remove_avps, invalid_structure).

f12_removal_path_segment(Segment) when is_map(Segment) ->
    f12_keys(Segment, [<<"vendor_id">>, <<"code">>], remove_avps),
    #{
        vendor_id => integer(required(<<"vendor_id">>, Segment), remove_avps, 0, 16#FFFFFFFF),
        code => integer(required(<<"code">>, Segment), remove_avps, 0, 16#FFFFFFFF)
    };
f12_removal_path_segment(_) ->
    invalid(remove_avps, invalid_structure).

removable_drmp_command(316) ->
    optional_drmp('ULR');
removable_drmp_command(317) ->
    optional_drmp('CLR');
removable_drmp_command(318) ->
    optional_drmp('AIR');
removable_drmp_command(319) ->
    optional_drmp('IDR');
removable_drmp_command(320) ->
    optional_drmp('DSR');
removable_drmp_command(321) ->
    optional_drmp('PUR');
removable_drmp_command(322) ->
    optional_drmp('RSR');
removable_drmp_command(323) ->
    optional_drmp('NOR');
removable_drmp_command(_) ->
    false.

optional_drmp(Command) ->
    Dictionary = opendsc_s6a_r19,
    case {Dictionary:avp_header('DRMP'), Dictionary:avp_arity(Command)} of
        {{301, _Flags, undefined}, Arity} ->
            lists:keyfind('DRMP', 1, Arity) =:= {'DRMP', {0, 1}};
        _ ->
            false
    end.

peer_identifier_value(Value) ->
    peer_identifier(Value, peer_ids).

f12_role(Role, Modules) when is_map(Role) ->
    f12_keys(Role, [<<"realm">>, <<"application_id">>, <<"role">>], roles),
    Selected =
        case required(<<"role">>, Role) of
            <<"relay">> -> relay;
            <<"proxy">> -> proxy;
            _ -> invalid(roles, invalid_role)
        end,
    #{
        realm => realm_identity(required(<<"realm">>, Role), realm),
        application_id => application_value(
            required(<<"application_id">>, Role), application_id, Modules
        ),
        role => Selected
    };
f12_role(_, _) ->
    invalid(roles, invalid_structure).

application_bindings(Context) ->
    maps:merge(
        application_modules(maps:get(application_modules, Context, #{})),
        #{
            0 => #{alias => base, dictionary => diameter_gen_base_rfc6733},
            16#FFFFFFFF => #{alias => relay, dictionary => diameter_gen_relay}
        }
    ).

application_value(Value, <<"advertised_applications">>, Modules) when is_binary(Value) ->
    ensure(
        byte_size(Value) > 0 andalso byte_size(Value) =< 1024,
        advertised_applications,
        invalid_advertised_applications
    ),
    case application_matches(lower_name(Value), Modules) of
        [Id] -> Id;
        [] -> advertised_application_id(Value);
        _ -> invalid(advertised_applications, ambiguous_application)
    end;
application_value(Value, <<"advertised_applications">>, _) ->
    advertised_application_id(Value);
application_value(Value, Key, Modules) ->
    named_integer(Value, Key, 16#FFFFFFFF, fun(Name) ->
        case application_matches(Name, Modules) of
            [Id] -> Id;
            [] -> invalid(Key, unknown_application);
            _ -> invalid(Key, ambiguous_application)
        end
    end).

application_matches(Name, Modules) ->
    lists:usort([
        Id
     || {Id, #{alias := Alias}} <- maps:to_list(Modules),
        lower_name(atom_to_binary(Alias)) =:= Name orelse
            (Name =:= <<"s6d">> andalso Id =:= 16777251)
    ]).

command_value(Value, Applications, Modules) when is_map(Value) ->
    f12_keys(Value, [<<"application_id">>, <<"command_code">>], commands),
    Id = application_value(required(<<"application_id">>, Value), commands, Modules),
    ensure(lists:member(Id, Applications), commands, application_not_allowed),
    #{
        application_id => Id,
        command_code => scoped_code(required(<<"command_code">>, Value), Id, Modules)
    };
command_value(Value, Applications, Modules) ->
    named_integer(Value, commands, 16#FFFFFF, fun(Name) ->
        resolve_command(Name, Applications, Modules)
    end).

scoped_code(Value, Id, Modules) ->
    case
        named_integer(Value, command_code, 16#FFFFFF, fun(Name) ->
            resolve_command(Name, [Id], Modules)
        end)
    of
        #{application_id := Id, command_code := Code} -> Code;
        Code -> Code
    end.

resolve_command(Name, Applications, Modules) ->
    Matches = lists:usort(
        lists:flatmap(
            fun(Id) ->
                case maps:find(Id, Modules) of
                    error ->
                        [];
                    {ok, #{dictionary := Dictionary}} ->
                        ensure(
                            code:ensure_loaded(Dictionary) =:= {module, Dictionary},
                            commands,
                            unavailable_dictionary
                        ),
                        ensure(
                            erlang:function_exported(Dictionary, dict, 0),
                            commands,
                            unavailable_dictionary
                        ),
                        Metadata = Dictionary:dict(),
                        ensure(is_list(Metadata), commands, invalid_dictionary),
                        Messages = proplists:get_value(messages, Metadata),
                        ensure(is_list(Messages), commands, invalid_dictionary),
                        [
                            #{application_id => Id, command_code => Code}
                         || {Message, Code, _Flags, _Application, _Avps} <- Messages,
                            lower_name(unicode:characters_to_binary(Message)) =:= Name
                        ]
                end
            end,
            Applications
        )
    ),
    case Matches of
        [Scope] -> Scope;
        [] -> invalid(commands, unknown_command);
        _ -> invalid(commands, ambiguous_command)
    end.

named_integer(Value, Key, Max, Resolve) when
    is_binary(Value),
    byte_size(Value) > 0,
    byte_size(Value) =< 1024
->
    case re:run(Value, <<"^[0-9]+$">>, [{capture, none}]) of
        match -> integer(binary_to_integer(Value), Key, 0, Max);
        nomatch -> Resolve(lower_name(Value))
    end;
named_integer(Value, Key, Max, _) ->
    integer(Value, Key, 0, Max).

lower_name(Value) ->
    string:lowercase(Value).

map_application_fields(Document, Modules, Convert) ->
    lists:foldl(
        fun({Key, Singles, Arrays}, Acc) ->
            map_entries(Acc, Key, fun(Entry) ->
                Single = lists:foldl(
                    fun(Field, E) ->
                        map_field(E, Field, fun(V) -> Convert(V, Field, Modules) end)
                    end,
                    Entry,
                    Singles
                ),
                lists:foldl(
                    fun(Field, E) ->
                        map_field(E, Field, fun(Values) ->
                            Reason =
                                case Field of
                                    <<"advertised_applications">> ->
                                        invalid_advertised_applications;
                                    _ ->
                                        invalid_structure
                                end,
                            ensure(is_list(Values), Field, Reason),
                            [Convert(V, Field, Modules) || V <- Values]
                        end)
                    end,
                    Single,
                    Arrays
                )
            end)
        end,
        Document,
        [
            {<<"peers">>, [], [<<"advertised_applications">>]},
            {<<"routes">>, [<<"application_id">>], []},
            {<<"roles">>, [<<"application_id">>], []},
            {<<"partners">>, [], [<<"applications">>]},
            {<<"backends">>, [], [<<"applications">>]}
        ]
    ).

map_entries(Document, Key, Convert) ->
    map_field(Document, Key, fun(Entries) ->
        ensure(is_list(Entries), Key, invalid_structure),
        [
            case Entry of
                E when is_map(E) -> Convert(E);
                _ -> Entry
            end
         || Entry <- Entries
        ]
    end).

map_field(Map, Key, Convert) ->
    case maps:find(Key, Map) of
        error -> Map;
        {ok, Value} -> Map#{Key => Convert(Value)}
    end.

-doc """
Present registered application aliases and dictionary command names in a
validated numeric operational JSON object. Scoped commands retain their
Application-Id; legacy unscoped commands and unknown numeric IDs stay numeric.
Uses the caller's cold application-module context, never live peer state.
Introduced in 0.1.0.
""".
-spec present_names(map(), context()) -> {ok, map()} | {error, map()}.
present_names(Document, Context) when is_map(Document), is_map(Context) ->
    try
        Modules = application_bindings(Context),
        Named = map_application_fields(Document, Modules, fun application_name/3),
        Presented = map_entries(Named, <<"partners">>, fun(Partner) ->
            Commands = map_field(Partner, <<"commands">>, fun(Values) ->
                [
                    case Value of
                        Scope when is_map(Scope) -> present_scope(Scope, Modules);
                        Code -> Code
                    end
                 || Value <- Values
                ]
            end),
            map_entries(Commands, <<"remove_avps">>, fun(Scope) -> present_scope(Scope, Modules) end)
        end),
        Topology = map_field(Presented, <<"topology_hiding">>, fun(Policy) ->
            map_field(Policy, <<"partners">>, fun(Partners) ->
                maps:map(
                    fun(_, Partner) ->
                        map_field(Partner, <<"applications">>, fun(Applications) ->
                            maps:from_list([
                                begin
                                    Id = binary_to_integer(Key),
                                    Name = application_name(Id, application_id, Modules),
                                    PublicKey =
                                        case Name of
                                            Value when is_integer(Value) ->
                                                integer_to_binary(Value);
                                            Value ->
                                                Value
                                        end,
                                    PublicPolicy = map_field(AppPolicy, <<"commands">>, fun(Codes) ->
                                        [
                                            maps:get(
                                                <<"command_code">>,
                                                present_scope(
                                                    #{
                                                        <<"application_id">> => Id,
                                                        <<"command_code">> => Code
                                                    },
                                                    Modules
                                                )
                                            )
                                         || Code <- Codes
                                        ]
                                    end),
                                    {PublicKey, PublicPolicy}
                                end
                             || {Key, AppPolicy} <- maps:to_list(Applications)
                            ])
                        end)
                    end,
                    Partners
                )
            end)
        end),
        {ok, Topology}
    catch
        throw:{invalid, Key, Reason} ->
            rejection([#{field => safe_field(Key), reason => Reason}])
    end;
present_names(_, _) ->
    rejection([#{field => document, reason => invalid_structure}]).

application_name(Id, _Key, Modules) ->
    case maps:find(Id, Modules) of
        {ok, #{alias := Alias}} ->
            Name = atom_to_binary(Alias),
            case application_matches(lower_name(Name), Modules) of
                [Id] -> Name;
                _ -> Id
            end;
        error ->
            Id
    end.

present_scope(#{<<"application_id">> := Id, <<"command_code">> := Code} = Scope, Modules) ->
    Name =
        case maps:find(Id, Modules) of
            {ok, #{dictionary := Dictionary}} ->
                case Dictionary:msg_name(Code, true) of
                    '' -> Code;
                    Command when is_atom(Command) -> atom_to_binary(Command)
                end;
            error ->
                Code
        end,
    Scope#{
        <<"application_id">> => application_name(Id, application_id, Modules),
        <<"command_code">> => Name
    }.

f12_action(Action) when is_map(Action) ->
    case required(<<"action">>, Action) of
        <<"discard">> ->
            f12_keys(Action, [<<"action">>], on_reject),
            #{action => discard};
        <<"answer">> ->
            f12_keys(Action, [<<"action">>, <<"result_code">>], on_reject),
            Code = required(<<"result_code">>, Action),
            ensure(
                is_integer(Code, 3000, 3999) orelse is_integer(Code, 5000, 5999),
                on_reject,
                invalid_result_code
            ),
            #{action => answer, result_code => Code};
        _ ->
            invalid(on_reject, invalid_action)
    end;
f12_action(_) ->
    invalid(on_reject, invalid_structure).

f12_keys(Map, Allowed, Key) ->
    ensure(maps:keys(Map) -- Allowed =:= [], Key, unknown_field).

f12_list(Values, Key, Normalize) when is_list(Values) ->
    Normalized = [Normalize(Value) || Value <- Values],
    unique_f12(Normalized, Key, duplicate_value),
    Normalized;
f12_list(_, Key, _) ->
    invalid(Key, invalid_structure).

f12_realms(Values, Key) ->
    Realms = f12_list(Values, Key, fun(Value) -> realm_identity(Value, Key) end),
    unique_f12([identity_realm(Realm) || Realm <- Realms], Key, duplicate_value),
    Realms.

unique_f12(Values, Key, Reason) ->
    ensure(length(Values) =:= length(lists:usort(Values)), Key, Reason).

listeners(L, Key, Transport) when is_list(L) ->
    [
        listener(E, Key, Transport, N)
     || {E, N} <- lists:zip(L, lists:seq(1, length(L)))
    ];
listeners(_, Key, _) ->
    invalid(Key, invalid_listener).

listener(E, Key, Transport, Index) when is_map(E) ->
    ensure(maps:keys(E) -- [id, addresses, port, device] =:= [], Key, unknown_field),
    As = required(addresses, E),
    ensure(is_list(As) andalso As =/= [] andalso length(As) =< 2, Key, invalid_address_list),
    ensure(Transport =:= sctp orelse length(As) =:= 1, Key, array_requires_sctp),
    Ips = [ip(A, Key) || A <- As],
    ensure(length(lists:usort(Ips)) =:= length(Ips), Key, duplicate_address),
    ensure(length(lists:usort([tuple_size(A) || A <- Ips])) =:= 1, Key, address_family_mismatch),
    L = #{
        id => nonempty(
            maps:get(id, E, <<
                (atom_to_binary(Transport))/binary, "-", (integer_to_binary(Index))/binary
            >>),
            Key
        ),
        addresses => Ips,
        port => integer(maps:get(port, E, 3868), Key, 1, 65535)
    },
    case maps:find(device, E) of
        {ok, D} -> L#{device => device_name(D, Key)};
        error -> L
    end;
listener(_, Key, _, _) ->
    invalid(Key, invalid_listener).

state_directory(Value) ->
    protected_path(Value, config_state_dir).

protected_path(Value, Setting) ->
    ensure(
        necto_alarm_history_path:validate_syntax(Value) =:= ok, Setting, invalid_path
    ),
    Directory = filename:split(unicode:characters_to_binary(Value)),
    ApplicationRoot = code:lib_dir(opendsc),
    ensure(is_list(ApplicationRoot), Setting, release_root_unavailable),
    ReleaseRoots =
        case filename:basename(filename:dirname(ApplicationRoot)) of
            "lib" -> [filename:dirname(filename:dirname(ApplicationRoot))];
            _ -> []
        end,
    Roots = [ApplicationRoot, code:root_dir() | ReleaseRoots],
    lists:foreach(
        fun(Root) ->
            Prefix = filename:split(unicode:characters_to_binary(Root)),
            ensure(not lists:prefix(Prefix, Directory), Setting, inside_release)
        end,
        Roots
    ),
    Value.

listener_catalogue(C) ->
    Endpoints = [E#{transport => tcp} || E <- maps:get(tcp_listeners, C)],
    lists:foldl(
        fun(#{id := Id} = E, Acc) ->
            ensure(not maps:is_key(Id, Acc), listener_catalogue, duplicate_id),
            ensure(
                not lists:any(fun(Other) -> binds_overlap(E, Other) end, maps:values(Acc)),
                listener_catalogue,
                overlapping_bind
            ),
            Acc#{Id => E}
        end,
        #{},
        Endpoints
    ).

binds_overlap(#{transport := T, port := Port} = A, #{transport := T, port := Port} = B) ->
    DeviceA = maps:get(device, A, undefined),
    DeviceB = maps:get(device, B, undefined),
    (DeviceA =:= undefined orelse DeviceB =:= undefined orelse DeviceA =:= DeviceB) andalso
        lists:any(
            fun(IP) ->
                lists:any(fun(Other) -> addresses_overlap(IP, Other) end, maps:get(addresses, B))
            end,
            maps:get(addresses, A)
        );
binds_overlap(_, _) ->
    false.

addresses_overlap(A, B) ->
    tuple_size(A) =:= tuple_size(B) andalso
        (A =:= B orelse wildcard(A) orelse wildcard(B)).

wildcard({0, 0, 0, 0}) -> true;
wildcard({0, 0, 0, 0, 0, 0, 0, 0}) -> true;
wildcard(_) -> false.

legacy_map(Map, Catalogue) when is_map(Map) ->
    maps:foreach(
        fun(Id, Endpoint) ->
            _ = nonempty(Id, legacy_inbound_listener_map),
            _ = nonempty(Endpoint, legacy_inbound_listener_map),
            ensure(maps:is_key(Endpoint, Catalogue), legacy_inbound_listener_map, unknown_listener)
        end,
        Map
    ),
    Map;
legacy_map(_, _) ->
    invalid(legacy_inbound_listener_map, invalid_type).

-doc "Validate F5 history configuration against the actual release root before enabling F5. Introduced in 0.1.0. Unreleased F5 addition.".
-spec alarm_history(map(), file:filename_all() | undefined) -> {ok, map()} | {error, map()}.
alarm_history(Input, ReleaseRoot) ->
    case os:type() of
        {unix, linux} ->
            case maps:find(alarm_history_path, Input) of
                error ->
                    history_config_error(missing_field);
                {ok, Path} ->
                    case necto_alarm_history_path:validate(Path, ReleaseRoot) of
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

-doc "Strictly decode peers with explicit endpoint context, rejecting the entire invalid document. Introduced in 0.1.0. Unreleased F10 addition.".
-spec decode_peers(binary() | iolist() | map(), context()) ->
    {ok, [peer()], []} | {error, map()}.
decode_peers(Data, Context) ->
    case decode_operational(Data, Context) of
        {ok, #{peers := Peers}, []} ->
            {ok, Peers, []};
        Error ->
            Error
    end.

-doc "Decode a schema-1 JSON document or binary-key object and return normalized contents plus managed/source metadata. Introduced in 0.1.0. Unreleased F10 addition.".
-spec decode(binary() | iolist() | map(), context()) ->
    {ok, operational(), map()} | {error, map()}.
decode(Data, Context) when is_map(Context) ->
    try
        RawRoot = json_object(Data),
        validate_root(RawRoot, Context),
        Version = required(<<"schema_version">>, RawRoot),
        ensure(Version =:= 1 orelse Version =:= 5, schema_version, unsupported_schema),
        ensure(
            not maps:get(require_global, Context, false) orelse
                maps:is_key(<<"global">>, RawRoot) orelse maps:is_key(current_global, Context),
            global,
            missing_required
        ),
        Globals =
            case maps:find(<<"global">>, RawRoot) of
                {ok, RawGlobal} ->
                    #{global => global_values(global_input(RawGlobal))};
                error ->
                    case maps:find(current_global, Context) of
                        {ok, CurrentGlobal} -> #{global => CurrentGlobal};
                        error -> #{}
                    end
            end,
        EffectiveContext =
            case Globals of
                #{global := #{origin_host := Host}} ->
                    Context#{
                        primary_identity => Host,
                        previous_primary_identity => maps:get(primary_identity, Context, Host)
                    };
                _ ->
                    Context
            end,
        Root = map_application_fields(
            RawRoot,
            application_bindings(Context),
            fun application_value/3
        ),
        Peers = required(<<"peers">>, Root),
        Routes = maps:get(<<"routes">>, Root, []),
        ensure(is_list(Peers) andalso is_list(Routes), document, invalid_structure),
        Backends = backend_entries(maps:get(<<"backends">>, Root, [])),
        Users = management_candidates(Root),
        RawSets = maps:get(<<"sctp_parameter_sets">>, Root, #{}),
        Sets = parameter_sets(RawSets),
        SetDiagnostics = set_diagnostics(RawSets, Sets),
        ensure(SetDiagnostics =:= [], sctp_parameter_sets, invalid_parameter_set),
        TimerProfiles = timer_profiles(maps:get(<<"diameter_timer_sets">>, Root, #{})),
        {ok, Ps, Ds} = entries(Peers, 1, #{}, #{}, [], [], Sets, Version),
        timer_profile_references(Ps, TimerProfiles),
        {Rs, RDs} = route_entries(Routes, Ps, 1, #{}, [], []),
        {Default, DefaultDiagnostics} = default_route(
            maps:get(<<"default_route">>, Root, undefined), Ps
        ),
        Diagnostics = Ds ++ RDs ++ DefaultDiagnostics,
        case Diagnostics of
            [] ->
                BoundPeers = bind_peers(Ps, EffectiveContext, Backends),
                TopologyHiding = topology_hiding_operational(
                    maps:get(<<"topology_hiding">>, Root, undefined), application_bindings(Context)
                ),
                validate_topology_partner_ids(TopologyHiding, BoundPeers),
                Metadata = metadata(Root, Context),
                {Partners, Roles} = f12_candidates(Root, BoundPeers, Context),
                Operational = maps:merge(Globals, #{
                    schema_version => Version,
                    peers => BoundPeers,
                    backends => Backends,
                    routes => Rs,
                    partners => Partners,
                    roles => Roles,
                    topology_hiding => TopologyHiding,
                    sctp_parameter_sets => maps:map(fun(_, {ok, Params}) -> Params end, Sets),
                    diameter_timer_sets => TimerProfiles
                }),
                WithUsers =
                    case maps:is_key(<<"management_users">>, Root) of
                        true -> Operational#{management_users => Users};
                        false -> Operational
                    end,
                Complete =
                    case Default of
                        undefined -> WithUsers;
                        _ -> WithUsers#{default_route => Default}
                    end,
                {ok, Complete, Metadata#{source_schema => Version, migrated => false}};
            _ ->
                rejection([maps:with([index, field, reason], D) || D <- Diagnostics])
        end
    catch
        throw:{invalid, Key, Reason} ->
            rejection([#{field => safe_field(Key), reason => Reason}])
    end;
decode(_, _) ->
    rejection([#{field => document, reason => invalid_context}]).

-doc "Strict file counterpart of decode/2; errors never include the supplied path. Introduced in 0.1.0. Unreleased F10 addition.".
-spec read(file:filename_all(), context()) -> {ok, operational(), map()} | {error, map()}.
read(Path, Context) ->
    case file:read_file(Path) of
        {ok, Data} ->
            decode(Data, Context);
        {error, R} ->
            {error, #{event => <<"config.diameter_file_read_failed">>, reason => R}}
    end.

-doc "Compatibility facade returning contents and an empty diagnostic list on success. Introduced in 0.1.0. Unreleased F10 addition.".
-spec decode_operational(binary() | iolist() | map(), context()) ->
    {ok, operational(), []} | {error, map()}.
decode_operational(Data, Context) ->
    case decode(Data, Context) of
        {ok, Operational, _Metadata} -> {ok, Operational, []};
        {error, _} = Error -> Error
    end.

-doc "Strictly read operational contents with bounded loaded-count diagnostics. Introduced in 0.1.0. Unreleased F10 addition.".
-spec read_operational(file:filename_all(), context()) ->
    {ok, operational(), [map()]} | {error, map()}.
read_operational(Path, Context) ->
    case read(Path, Context) of
        {ok, #{peers := Ps, routes := Rs} = Operational, _Metadata} ->
            {ok, Operational, [
                #{event => <<"config.peers_loaded">>, loaded => length(Ps), skipped => 0},
                #{event => <<"config.routes_loaded">>, loaded => length(Rs), skipped => 0}
            ]};
        {error, _} = Error ->
            Error
    end.

-doc "Decode one strict JSON object with duplicate members rejected at every depth and only whitespace allowed after it. Errors contain bounded reason codes. Introduced in 0.1.0.".
-spec decode_json(binary() | iolist() | map()) -> {ok, map()} | {error, map()}.
decode_json(Data) ->
    try
        {ok, json_object(Data)}
    catch
        throw:{invalid, _, Reason} -> {error, #{reason => Reason}}
    end.

json_object(Object) when is_map(Object) ->
    json_value(Object),
    Object;
json_object(Data) when is_binary(Data); is_list(Data) ->
    Binary =
        try
            iolist_to_binary(Data)
        catch
            error:badarg -> invalid(document, invalid_json)
        end,
    Push = fun(Key, Value, Acc) ->
        ensure(not lists:keymember(Key, 1, Acc), document, duplicate_key),
        [{Key, Value} | Acc]
    end,
    {Object, _, Remainder} =
        try
            json:decode(Binary, undefined, #{object_push => Push})
        catch
            error:unexpected_end -> invalid(document, invalid_json);
            error:{invalid_byte, _} -> invalid(document, invalid_json);
            error:{unexpected_sequence, _} -> invalid(document, invalid_json)
        end,
    ensure(
        lists:all(fun(C) -> lists:member(C, " \r\n\t") end, binary_to_list(Remainder)),
        document,
        trailing_data
    ),
    ensure(is_map(Object), document, invalid_structure),
    Object;
json_object(_) ->
    invalid(document, invalid_structure).

json_value(Value) when is_map(Value) ->
    maps:foreach(
        fun(Key, V) ->
            ensure(is_binary(Key), document, invalid_json),
            json_string(Key),
            json_value(V)
        end,
        Value
    );
json_value(Value) when is_list(Value) ->
    lists:foreach(fun json_value/1, Value);
json_value(Value) when is_binary(Value) ->
    json_string(Value);
json_value(Value) when is_number(Value); is_boolean(Value); Value =:= null ->
    ok;
json_value(_) ->
    invalid(document, invalid_json).

json_string(Binary) ->
    ensure(is_binary(unicode:characters_to_binary(Binary, utf8, utf8)), document, invalid_json).

validate_root(Root, Context) ->
    Allowed = [
        <<"schema_version">>,
        <<"global">>,
        <<"peers">>,
        <<"routes">>,
        <<"default_route">>,
        <<"sctp_parameter_sets">>,
        <<"diameter_timer_sets">>,
        <<"partners">>,
        <<"roles">>,
        <<"backends">>,
        <<"management_users">>,
        <<"topology_hiding">>,
        <<"version">>,
        <<"history">>,
        <<"sha256">>
    ],
    Cold = [atom_to_binary(K) || #{source := bootstrap, parameter := K} <- schema()],
    case maps:keys(Root) -- Allowed of
        [] ->
            ok;
        [Key | _] ->
            Reason =
                case {maps:get(source, Context, seed), lists:member(Key, Cold)} of
                    {runtime, true} ->
                        restart_required;
                    _ ->
                        case lists:member(Key, [<<"tls">>, <<"policies">>, <<"backends">>]) of
                            true -> unsupported_feature;
                            false -> unknown_field
                        end
                end,
            invalid(document, Reason)
    end,
    case maps:find(<<"default_route">>, Root) of
        {ok, Default} -> ensure(is_map(Default), default_route, invalid_entry);
        error -> ok
    end.

management_candidates(Root) ->
    case maps:find(<<"management_users">>, Root) of
        {ok, Users0} ->
            case necto_credentials:decode(Users0) of
                {ok, Users} -> Users;
                {error, Reason} -> invalid(management_users, Reason)
            end;
        error ->
            []
    end.

f12_candidates(Root, Peers, Context) ->
    Partners0 = maps:get(<<"partners">>, Root, []),
    Roles0 = maps:get(<<"roles">>, Root, []),
    ensure(is_list(Partners0) andalso is_list(Roles0), document, invalid_structure),
    case
        validate_f12_candidates(
            Partners0, Roles0, Peers, Context
        )
    of
        {ok, #{partners := Partners, roles := Roles}} ->
            {Partners, Roles};
        {error, #{reasons := [#{field := Field, reason := Reason} | _]}} ->
            invalid(Field, Reason);
        {error, _} ->
            invalid(document, invalid_f12_configuration)
    end.

backend_entries(Entries) when is_list(Entries) ->
    Backends = [backend_entry(Entry) || Entry <- Entries],
    Ids = [maps:get(id, Backend) || Backend <- Backends],
    ensure(length(lists:usort(Ids)) =:= length(Ids), backend_id, duplicate_id),
    Claims = [
        {identity(maps:get(local_identity, Backend)), AppId}
     || Backend <- Backends,
        AppId <- maps:get(applications, Backend)
    ],
    ensure(length(lists:usort(Claims)) =:= length(Claims), applications, duplicate_owner),
    Backends;
backend_entries(_) ->
    invalid(backends, invalid_type).

backend_entry(Entry) when is_map(Entry) ->
    Allowed = [
        <<"id">>,
        <<"module">>,
        <<"local_identity">>,
        <<"applications">>,
        <<"answer_timeout_ms">>,
        <<"duplicate_handling">>,
        <<"duplicate_window_ms">>,
        <<"application_duplicate_detection">>,
        <<"alarm_raise_count">>,
        <<"alarm_clear_count">>,
        <<"alarm_window_ms">>
    ],
    case lists:sort(maps:keys(Entry) -- Allowed) of
        [] -> ok;
        [Key | _] -> invalid(Key, unknown_field)
    end,
    Id = nonempty(required(<<"id">>, Entry), backend_id),
    ensure(byte_size(Id) =< 128, backend_id, too_long),
    ensure(valid_backend_id(Id), backend_id, invalid_string),
    Module = backend_module(required(<<"module">>, Entry)),
    LocalIdentity = host_identity(required(<<"local_identity">>, Entry), local_identity),
    Applications = backend_applications(required(<<"applications">>, Entry)),
    AnswerTimeout = integer(
        maps:get(<<"answer_timeout_ms">>, Entry, 1000), answer_timeout_ms, 100, 5000
    ),
    DuplicateHandling = boolean(
        maps:get(<<"duplicate_handling">>, Entry, true), duplicate_handling
    ),
    DuplicateWindow = integer(
        maps:get(<<"duplicate_window_ms">>, Entry, 240000), duplicate_window_ms, 1, 240000
    ),
    ApplicationDuplicateDetection = boolean(
        maps:get(<<"application_duplicate_detection">>, Entry, false),
        application_duplicate_detection
    ),
    AlarmRaiseCount = integer(
        maps:get(<<"alarm_raise_count">>, Entry, 5), alarm_raise_count, 1, 100000
    ),
    AlarmClearCount = integer(
        maps:get(<<"alarm_clear_count">>, Entry, 2), alarm_clear_count, 1, 99999
    ),
    AlarmWindow = integer(
        maps:get(<<"alarm_window_ms">>, Entry, 60000), alarm_window_ms, 1, 86400000
    ),
    ensure(AlarmClearCount < AlarmRaiseCount, alarm_clear_count, must_be_below_raise_count),
    #{
        id => Id,
        module => Module,
        local_identity => LocalIdentity,
        applications => Applications,
        answer_timeout_ms => AnswerTimeout,
        duplicate_handling => DuplicateHandling,
        duplicate_window_ms => DuplicateWindow,
        application_duplicate_detection => ApplicationDuplicateDetection,
        alarm_raise_count => AlarmRaiseCount,
        alarm_clear_count => AlarmClearCount,
        alarm_window_ms => AlarmWindow
    };
backend_entry(_) ->
    invalid(backends, invalid_entry).

-doc "Check the shared backend identifier contract: valid UTF-8, 1..128 bytes and no ASCII controls. Introduced in 0.1.0.".
-spec valid_backend_id(term()) -> boolean().
valid_backend_id(Id) when is_binary(Id), byte_size(Id) > 0, byte_size(Id) =< 128 ->
    unicode:characters_to_binary(Id, utf8, utf8) =:= Id andalso
        not lists:any(fun(Byte) -> Byte < 32 orelse Byte =:= 127 end, binary:bin_to_list(Id));
valid_backend_id(_) ->
    false.

backend_module(Name) when is_binary(Name), byte_size(Name) > 0 ->
    try binary_to_existing_atom(Name, utf8) of
        Module when is_atom(Module), Module =/= true, Module =/= false, Module =/= undefined ->
            Module;
        _ ->
            invalid(module, unavailable)
    catch
        error:badarg -> invalid(module, unavailable)
    end;
backend_module(_) ->
    invalid(module, invalid_name).

backend_applications(Values) when is_list(Values), Values =/= [] ->
    Applications = [integer(Value, application_id, 0, 16#FFFFFFFF) || Value <- Values],
    ensure(length(lists:usort(Applications)) =:= length(Applications), applications, duplicate_id),
    Applications;
backend_applications(_) ->
    invalid(applications, invalid_list).

boolean(Value, _Key) when is_boolean(Value) ->
    Value;
boolean(_, Key) ->
    invalid(Key, invalid_type).

bind_peers(Peers, Context, Backends) ->
    PrimaryIdentity =
        case maps:find(primary_identity, Context) of
            {ok, PrimaryValue} -> host_identity(PrimaryValue, primary_identity);
            error -> undefined
        end,
    HostedIdentities = lists:usort([
        identity(maps:get(local_identity, Backend))
     || Backend <- Backends
    ]),
    ValidIdentities =
        case PrimaryIdentity of
            undefined -> HostedIdentities;
            _ -> [identity(PrimaryIdentity) | HostedIdentities]
        end,
    {Bound, _} = lists:mapfoldl(
        fun(P, Seen) ->
            LocalIdentity =
                case maps:find(local_identity, P) of
                    {ok, PeerIdentity} ->
                        case maps:get(previous_primary_identity, Context, undefined) of
                            Previous when is_binary(Previous) ->
                                case identity(PeerIdentity) =:= identity(Previous) of
                                    true -> PrimaryIdentity;
                                    false -> PeerIdentity
                                end;
                            _ ->
                                PeerIdentity
                        end;
                    error ->
                        PrimaryIdentity
                end,
            case LocalIdentity of
                undefined ->
                    ok;
                _ ->
                    ensure(
                        lists:member(identity(LocalIdentity), ValidIdentities),
                        local_identity,
                        unknown_identity
                    )
            end,
            P0 =
                case LocalIdentity of
                    undefined -> P;
                    _ -> P#{local_identity => LocalIdentity}
                end,
            case maps:get(direction, P0) of
                outbound ->
                    {P0, Seen};
                inbound ->
                    Endpoint = #{
                        transport => maps:get(transport, P0),
                        port => maps:get(local_port, P0),
                        addresses => maps:get(local_addresses, P0),
                        device => maps:get(bind_device, P0, undefined)
                    },
                    ensure(
                        not lists:any(fun(Other) -> binds_overlap(Endpoint, Other) end, Seen),
                        local_port,
                        overlapping_bind
                    ),
                    {P0, [Endpoint | Seen]}
            end
        end,
        [],
        Peers
    ),
    Bound.

metadata(Root, Context) ->
    Managed = maps:with([<<"version">>, <<"history">>, <<"sha256">>], Root),
    case map_size(Managed) of
        0 ->
            #{};
        _ ->
            _ = positive(required(<<"version">>, Managed), version),
            case maps:find(<<"sha256">>, Managed) of
                {ok, Digest} -> digest(Digest);
                error -> ok
            end,
            case maps:find(<<"history">>, Managed) of
                {ok, History} -> history_metadata(History, infinity, #{});
                error -> ok
            end,
            case maps:get(source, Context, seed) of
                runtime ->
                    Current = maps:get(current_metadata, Context, #{}),
                    ensure(
                        lists:all(
                            fun({K, V}) -> maps:find(K, Current) =:= {ok, V} end,
                            maps:to_list(Managed)
                        ),
                        metadata,
                        metadata_conflict
                    );
                _ ->
                    ok
            end,
            Managed
    end.

history_metadata([Entry | Rest], Previous, Seen) when is_map(Entry) ->
    ensure(maps:keys(Entry) -- [<<"version">>, <<"sha256">>] =:= [], history, unknown_field),
    V = positive(required(<<"version">>, Entry), version),
    digest(required(<<"sha256">>, Entry)),
    ensure(
        (Previous =:= infinity orelse V < Previous) andalso not maps:is_key(V, Seen),
        history,
        invalid_history
    ),
    case Rest of
        [] -> ok;
        _ -> history_metadata(Rest, V, Seen#{V => true})
    end;
history_metadata(_, _, _) ->
    invalid(history, invalid_history).

digest(Digest) when is_binary(Digest), byte_size(Digest) =:= 64 ->
    ensure(
        lists:all(
            fun(C) -> (C >= $0 andalso C =< $9) orelse (C >= $a andalso C =< $f) end,
            binary_to_list(Digest)
        ),
        sha256,
        invalid_digest
    );
digest(_) ->
    invalid(sha256, invalid_digest).

safe_field(Key) when is_atom(Key) -> Key;
safe_field(Key) ->
    maps:get(
        Key,
        #{
            <<"peers">> => peers,
            <<"routes">> => routes,
            <<"backends">> => backends,
            <<"schema_version">> => schema_version,
            <<"id">> => id,
            <<"diameter_host">> => diameter_host,
            <<"diameter_realm">> => diameter_realm,
            <<"origin_host">> => origin_host,
            <<"origin_realm">> => origin_realm,
            <<"direction">> => direction,
            <<"s6a_node_type">> => s6a_node_type,
            <<"cx_transit">> => cx_transit,
            <<"transit_agent">> => transit_agent,
            <<"advertised_applications">> => advertised_applications,
            <<"origin_node_types">> => origin_node_types,
            <<"node_type">> => node_type,
            <<"address">> => address,
            <<"port">> => port,
            <<"local_address">> => local_address,
            <<"local_addresses">> => local_addresses,
            <<"local_port">> => local_port,
            <<"bind_device">> => bind_device,
            <<"diameter_timer_set">> => diameter_timer_set,
            <<"diameter_timer_sets">> => diameter_timer_sets,
            <<"listener_id">> => listener_id,
            <<"version">> => version,
            <<"sha256">> => sha256,
            <<"history">> => history
        },
        entry
    ).

rejection(Reasons) ->
    {error, #{
        event => <<"config.diameter_file_invalid">>, reason => invalid_structure, reasons => Reasons
    }}.

-doc "Check a routing identity using the same syntax/size policy as configured identities. Introduced in 0.1.0. Unreleased F3 addition.".
-spec valid_identity(term()) -> boolean().
valid_identity(Value) ->
    necto_diameter_identity:valid(Value).

route_entries([], _, _, _, Rs, Ds) ->
    {lists:reverse(Rs), lists:reverse(Ds)};
route_entries([Entry | Rest], Peers, N, Seen, Rs, Ds) ->
    try
        ensure(is_map(Entry), entry, invalid_entry),
        ensure(
            maps:keys(Entry) --
                [
                    <<"id">>,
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
        RouteId =
            case maps:find(<<"id">>, Entry) of
                {ok, Value} -> route_identifier(Value);
                error -> undefined
            end,
        ensure(RouteId =:= undefined orelse not maps:is_key({id, RouteId}, Seen), id, duplicate_id),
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
        MatchedRoute =
            case Match of
                undefined -> Route;
                _ -> Route#{match => Match}
            end,
        RetainedRoute =
            case RouteId of
                undefined -> MatchedRoute;
                _ -> MatchedRoute#{id => RouteId}
            end,
        SeenWithId =
            case RouteId of
                undefined -> Seen;
                _ -> Seen#{{id, RouteId} => true}
            end,
        route_entries(
            Rest,
            Peers,
            N + 1,
            SeenWithId#{Key => KeyState1},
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

route_identifier(Value) ->
    Id = nonempty(Value, id),
    ensure(
        byte_size(Id) =< 4096 andalso binary:match(Id, <<0>>) =:= nomatch andalso
            unicode:characters_to_binary(Id, utf8, utf8) =:= Id,
        id,
        invalid_id
    ),
    Id.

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

-doc "Strictly read peers using the same operational validator and explicit endpoint context. Introduced in 0.1.0. Unreleased F10 addition.".
-spec read_peers(file:filename_all(), context()) -> {ok, [peer()], [map()]} | {error, map()}.
read_peers(Path, Context) ->
    case read(Path, Context) of
        {ok, #{peers := Ps}, _Metadata} ->
            {ok, Ps, [#{event => <<"config.peers_loaded">>, loaded => length(Ps), skipped => 0}]};
        {error, _} = Error ->
            Error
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
peer_identifier(Bin, Key) ->
    Id = nonempty(Bin, Key),
    ensure(
        byte_size(Id) =< 4096 andalso binary:match(Id, <<0>>) =:= nomatch andalso
            unicode:characters_to_binary(Id, utf8, utf8) =:= Id,
        Key,
        invalid_string
    ),
    Id.

-spec entries(list(), pos_integer(), map(), map(), [peer()], [map()], map(), 1..6) ->
    {ok, [peer()], [map()]}.
entries([], _, _, _, Ps, Ds, _, _) ->
    {ok, lists:reverse(Ps), lists:reverse(Ds)};
entries([Entry | Rest], N, Ids, Hosts, Ps, Ds, Sets, Version) ->
    try
        P = peer(Entry, Sets, Version),
        Id = maps:get(id, P),
        Host = identity(maps:get(origin_host, P)),
        ensure(not maps:is_key(Id, Ids), id, duplicate_id),
        ensure(not maps:is_key(Host, Hosts), diameter_host, duplicate_origin_host),
        entries(
            Rest,
            N + 1,
            Ids#{Id => true},
            Hosts#{Host => true},
            [P | Ps],
            Ds,
            Sets,
            Version
        )
    catch
        throw:{invalid, K, R} ->
            D = #{
                event => <<"config.peer_invalid">>,
                index => N,
                field => safe_field(K),
                reason => R
            },
            entries(Rest, N + 1, Ids, Hosts, Ps, [D | Ds], Sets, Version)
    end.

peer(E, Sets, _Version) when is_map(E) ->
    HostKey = <<"diameter_host">>,
    RealmKey = <<"diameter_realm">>,
    Allowed = [
        <<"id">>,
        HostKey,
        RealmKey,
        <<"local_identity">>,
        <<"direction">>,
        <<"enabled">>,
        <<"s6a_node_type">>,
        <<"cx_transit">>,
        <<"transit_agent">>,
        <<"advertised_applications">>,
        <<"validation_mode">>,
        <<"transport">>,
        <<"address">>,
        <<"addresses">>,
        <<"port">>,
        <<"local_address">>,
        <<"local_addresses">>,
        <<"local_port">>,
        <<"bind_device">>,
        <<"sctp_parameters">>,
        <<"diameter_timer_set">>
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
        (is_list(maps:get(<<"addresses">>, E, none)) =:=
            is_list(maps:get(<<"local_addresses">>, E, none))),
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
        origin_host => host_identity(required(HostKey, E), diameter_host),
        origin_realm => realm_identity(required(RealmKey, E), diameter_realm),
        direction => Direction,
        enabled => boolean(maps:get(<<"enabled">>, E, true), enabled),
        validation_mode =>
            validation_mode(maps:get(<<"validation_mode">>, E, <<"strict">>), validation_mode),
        transport => Transport,
        address => hd(Remote),
        addresses => Remote,
        local_address => hd(Local),
        local_addresses => Local,
        local_port => integer(
            case Direction of
                inbound -> required(<<"local_port">>, E);
                outbound -> maps:get(<<"local_port">>, E, 0)
            end,
            local_port,
            case Direction of
                inbound -> 1;
                outbound -> 0
            end,
            65535
        )
    },
    PIdentity =
        case maps:find(<<"local_identity">>, E) of
            {ok, Value} -> P#{local_identity => host_identity(Value, local_identity)};
            error -> P
        end,
    P0 =
        case maps:find(<<"s6a_node_type">>, E) of
            {ok, NodeType} -> PIdentity#{s6a_node_type => s6a_node_type(NodeType, s6a_node_type)};
            error -> PIdentity
        end,
    Transit = boolean(maps:get(<<"cx_transit">>, E, false), cx_transit),
    PTransit =
        case Transit of
            true -> P0#{cx_transit => true};
            false -> P0
        end,
    Agent = boolean(maps:get(<<"transit_agent">>, E, false), transit_agent),
    PAgent =
        case Agent of
            true -> PTransit#{transit_agent => true};
            false -> PTransit
        end,
    P1 = device(E, advertised_applications(E, PAgent)),
    P2 = sctp_parameters(E, Transport, Sets, P1),
    P3 =
        case maps:find(<<"diameter_timer_set">>, E) of
            {ok, Name} ->
                P2#{diameter_timer_set => nonempty(Name, diameter_timer_set)};
            error ->
                P2
        end,
    case Direction of
        inbound ->
            ensure(not maps:is_key(<<"port">>, E), port, forbidden_field),
            P3;
        outbound ->
            P3#{port => integer(required(<<"port">>, E), port, 1, 65535)}
    end;
peer(_, _, _) ->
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
            ensure(
                is_list(L) andalso L =/= [] andalso length(L) =< 2, ArrayKey, invalid_address_list
            ),
            As = [ip(A, ArrayKey) || A <- L],
            ensure(length(lists:usort(As)) =:= length(As), ArrayKey, duplicate_address),
            As
    end.

%% RFC 6733 section 2.4: a proxy advertises the applications it supports
%% instead of the Relay Application-Id.
advertised_applications(E, P) ->
    case maps:find(<<"advertised_applications">>, E) of
        error ->
            P;
        {ok, L} ->
            Key = advertised_applications,
            ensure(is_list(L) andalso L =/= [], Key, invalid_advertised_applications),
            Applications = [advertised_application_id(Value) || Value <- L],
            ensure(
                lists:all(
                    fun(A) -> lists:member(A, opendsc_roles:proxy_applications()) end,
                    Applications
                ),
                Key,
                unsupported_proxy_application
            ),
            ensure(
                length(lists:usort(Applications)) =:= length(Applications),
                Key,
                duplicate_application
            ),
            P#{Key => Applications}
    end.

advertised_application_id(Value) when
    is_integer(Value),
    Value >= 0,
    Value =< 16#FFFFFFFF
->
    Value;
advertised_application_id(Value) when is_binary(Value), byte_size(Value) > 0 ->
    case application_alias(Value) of
        undefined ->
            decimal_application_id(Value);
        ApplicationId ->
            ApplicationId
    end;
advertised_application_id(_) ->
    invalid(advertised_applications, invalid_advertised_applications).

application_alias(Value) when byte_size(Value) =< 5 ->
    case string:lowercase(binary_to_list(Value)) of
        "cx" -> 16777216;
        "sh" -> 16777217;
        "s6a" -> 16777251;
        "s6d" -> 16777251;
        "s13" -> 16777252;
        "slg" -> 16777255;
        "slh" -> 16777291;
        "relay" -> 16#FFFFFFFF;
        _ -> undefined
    end;
application_alias(_) ->
    undefined.

decimal_application_id(Value) ->
    case re:run(Value, <<"^[0-9]+$">>, [{capture, none}]) of
        match ->
            ApplicationId = binary_to_integer(Value),
            ensure(
                ApplicationId =< 16#FFFFFFFF,
                advertised_applications,
                invalid_advertised_applications
            ),
            ApplicationId;
        nomatch ->
            invalid(advertised_applications, invalid_advertised_applications)
    end.

device(E, P) ->
    case maps:find(<<"bind_device">>, E) of
        error ->
            P;
        {ok, D} ->
            P#{bind_device => device_name(D, bind_device)}
    end.

-spec device_name(term(), atom()) -> binary().
device_name(D, K) ->
    device_name(D, K, os:type()).

-ifdef(TEST).
-doc "Test-build-only: validate a device name against an explicit target OS; runtime validation always uses os:type/0. Introduced in 0.1.0.".
-endif.
-spec device_name(term(), atom(), {atom(), atom()}) -> binary().
device_name(D, K, {unix, linux}) when is_binary(D), byte_size(D) >= 1, byte_size(D) =< 15 ->
    ensure(
        re:run(D, <<"[/\\s\\x00]">>, [{capture, none}]) =:= nomatch,
        K,
        invalid_device
    ),
    D;
device_name(_, K, {unix, linux}) ->
    invalid(K, invalid_device);
device_name(_, K, _) ->
    invalid(K, unsupported_platform).

sctp_parameters(E, Transport, Sets, P) ->
    case {maps:find(<<"sctp_parameters">>, E), Transport} of
        {{ok, _}, tcp} ->
            invalid(sctp_parameters, forbidden_field);
        {error, tcp} ->
            P;
        {error, sctp} ->
            Params = necto_diameter_sctp_params:default(),
            P#{sctp_params => Params};
        {{ok, Name}, sctp} ->
            ensure(is_binary(Name) andalso Name =/= <<>>, sctp_parameters, invalid_string),
            case maps:find(Name, Sets#{<<"default">> => {ok, necto_diameter_sctp_params:default()}}) of
                {ok, {ok, Params}} ->
                    P#{sctp_parameters => Name, sctp_params => Params};
                {ok, {error, _}} ->
                    invalid(sctp_parameters, invalid_parameter_set);
                error ->
                    invalid(sctp_parameters, unknown_parameter_set)
            end
    end.

timer_profiles(Raw) when is_map(Raw) ->
    maps:fold(
        fun(Name, Profile, Acc) ->
            _ = nonempty(Name, diameter_timer_sets),
            ensure(is_map(Profile), Name, invalid_entry),
            Allowed = [<<"tc_ms">>, <<"tw_ms">>, <<"capx_timeout_ms">>, <<"dpa_timeout_ms">>],
            case maps:keys(Profile) -- Allowed of
                [] -> ok;
                [Unknown | _] -> invalid(Unknown, unknown_field)
            end,
            Normalized =
                maps:fold(
                    fun
                        (<<"tc_ms">>, Value, Out) ->
                            Out#{tc_ms => timer_value(tc_ms, Value)};
                        (<<"tw_ms">>, Value, Out) ->
                            Out#{tw_ms => timer_value(tw_ms, Value)};
                        (<<"capx_timeout_ms">>, Value, Out) ->
                            Out#{
                                capx_timeout_ms => timer_value(capx_timeout_ms, Value)
                            };
                        (<<"dpa_timeout_ms">>, Value, Out) ->
                            Out#{dpa_timeout_ms => timer_value(dpa_timeout_ms, Value)};
                        (_, _, Out) ->
                            Out
                    end,
                    #{},
                    Profile
                ),
            Acc#{Name => Normalized}
        end,
        #{},
        Raw
    );
timer_profiles(_) ->
    invalid(diameter_timer_sets, invalid_type).

timer_profile_references(Peers, Profiles) ->
    lists:foreach(
        fun(Peer) ->
            case maps:find(diameter_timer_set, Peer) of
                {ok, Name} ->
                    ensure(maps:is_key(Name, Profiles), diameter_timer_set, unknown_timer_set);
                error ->
                    ok
            end
        end,
        Peers
    ).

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
    Reserved ++ Invalid.

parameter_sets(Sets) when is_map(Sets) ->
    lists:foreach(fun(Name) -> _ = nonempty(Name, sctp_parameter_sets) end, maps:keys(Sets)),
    maps:map(fun(_, V) -> necto_diameter_sctp_params:validate(V) end, maps:remove(<<"default">>, Sets));
parameter_sets(_) ->
    invalid(sctp_parameter_sets, invalid_type).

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
    ensure(binary:match(B, <<0>>) =:= nomatch, diameter_file, invalid_path),
    B;
path(L) when is_list(L), L =/= [] ->
    Converted =
        try
            unicode:characters_to_binary(L)
        catch
            error:badarg -> invalid(diameter_file, invalid_path)
        end,
    case Converted of
        B when is_binary(B) -> path(B);
        _ -> invalid(diameter_file, invalid_path)
    end;
path(_) ->
    invalid(diameter_file, invalid_path).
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

-module(opendsc_service).
-behaviour(gen_server).
-moduledoc <<
    "Own the OTP Diameter service, configured transports, and bounded concurrent shutdown.\n\n",
    "## Configuration\n\n",
    "| Parameter | Source | Type | Default | Valid values | Change class | Effect |\n",
    "| --- | --- | --- | --- | --- | --- | --- |\n",
    "| backends | peer_file | Array of backend bindings | [] | Each binding names one existing backend module, local identity, application IDs and bounded callback/duplicate policy | cold | document rejection |\n",
    "| global.origin_host | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | warm | document rejection |\n",
    "| global.origin_realm | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | warm | document rejection |\n",
    "| application_modules | bootstrap | Application-Id to OTP alias/dictionary map | S6a, S13, Sh, and SLg | Each entry has a unique atom alias and a loaded release dictionary module exporting msg_header/1 and msg_name/2; every backend Application-Id must be mapped | cold | startup failure |\n",
    "| global.vendor_id | peer_file | Integer | required | 0 through 4294967295 | warm | document rejection |\n",
    "| global.tc_ms | peer_file | Positive integer (ms) | required | Greater than zero | warm | document rejection |\n",
    "| global.tw_ms | peer_file | Integer (ms) | required | 6000 or greater | warm | document rejection |\n",
    "| global.capx_timeout_ms | peer_file | Positive integer (ms) | required | Greater than zero | warm | document rejection |\n",
    "| global.dpa_timeout_ms | peer_file | Positive integer (ms) | required | Greater than zero | warm | document rejection |\n",
    "| incoming_maxlen | bootstrap | Integer (bytes) | 4194304 | 20 through 16777215 | cold | startup failure |\n",
    "| drain_timeout_ms | bootstrap | Integer (ms) | 30000 | 1000 through 300000 | cold | startup failure |\n",
    "| peers[].local_port | peer_file | Integer | inbound required, outbound 0 | Inbound 1 through 65535; outbound 0 through 65535 with 0 selecting an ephemeral port | warm | document rejection |\n",
    "| peers[].local_identity | peer_file | Diameter identity | primary identity | Existing primary or backend-hosted identity; changing an existing peer assignment is cold | warm/cold | document rejection |\n",
    "| peers[].id | peer_file | Nonempty UTF-8 string | required | At most 4096 bytes without NUL; unique within the file; duplicates and unknown fields reject the complete document | warm | document rejection |\n",
    "| peers[].direction | peer_file | Enum | required | inbound or outbound; unknown JSON fields reject the complete document | warm | document rejection |\n",
    "| peers[].enabled | peer_file | Boolean | true | true enables the peer; false retires outbound attempts and inbound admission; OTP retires active transports | warm | document rejection |\n",
    "| peers[].address | peer_file | Literal IP address | required | IPv4 or IPv6 accepted by inet:parse_address/1; exactly one of address or addresses | warm | document rejection |\n",
    "| peers[].port | peer_file | Integer | required | Outbound only, 1 through 65535; forbidden for inbound peers | warm | document rejection |\n",
    "| peers[].local_address | peer_file | Literal IP address | required | Required for every peer, inbound or outbound; exactly one of local_address or local_addresses; family must match address | warm | document rejection |\n",
    "| peers[].addresses | peer_file | Array of literal IP addresses | none | SCTP only; one or two distinct addresses of one family; exclusive with address; count must equal local_addresses | warm | document rejection |\n",
    "| peers[].local_addresses | peer_file | Array of literal IP addresses | none | SCTP only; one or two distinct addresses of one family; exclusive with local_address | warm | document rejection |\n",
    "| peers[].transport | peer_file | Enum | tcp | tcp or sctp | warm | document rejection |\n",
    "| peers[].advertised_applications | peer_file | Array of Application-Ids | optional | Nonempty, unique after normalization; accepts case-insensitive cx, sh, s6a/s6d, s13, slg, slh, decimal strings or numeric IDs for 16777216, 16777217, 16777251, 16777252, 16777255 or 16777291 with an application_modules binding; replaces Relay in this peer's CER/CEA | warm | document rejection |\n",
    "| peers[].bind_device | peer_file | Linux interface or VRF device name | optional | 1 to 15 bytes, no slash or whitespace; binds every socket of the peer to the device | warm | document rejection |\n",
    "| routes | peer_file | Array | [] | Optional array; non-array fails whole-file validation | hot | document rejection |\n",
    "| default_route | peer_file | Route object | optional | Same peer, timeout and failover rules; uncapped candidate count; AVP match forbidden | hot | document rejection |\n"
>>.
-include_lib("diameter/include/diameter.hrl").
%% OTP 29.1.2 incorrectly types the repeated Supported-Vendor-Id capability as scalar.
-dialyzer({no_return, [init_service/7]}).
-export([
    start_link/0,
    start_link/2,
    start_link/3,
    service_for_identity/1,
    peer_connections/0,
    stop/0,
    prepare_shutdown/0,
    shutdown_budget/1
]).
-export([
    add_peer/4,
    remove_peer/2,
    remove_peer/3,
    reconfigure/4,
    sctp_parameter_conditions/1,
    check_transport_availability/1
]).
-ifdef(TEST).
-export([
    test_transport/1,
    test_validate_backends/1,
    test_validate_backends/2,
    test_hosted_service_specs/2,
    test_service_applications/2
]).
-endif.

-define(TEST_TRANSPORT_KEY, {?MODULE, test_transport}).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).

-doc "Start the locally registered gen_server from the latest manager-owned configuration snapshot. Returns the linked pid or a start error. Introduced in 0.1.0. Unreleased F10 addition.".
-spec start_link() -> {ok, pid()} | ignore | {error, term()}.
start_link() ->
    case opendsc_config:runtime_config() of
        {ok, Config, Operational, _PeerRevisions} ->
            Backends = maps:get(backends, Operational, []),
            case validate_backends(Backends, maps:get(application_modules, Config)) of
                ok ->
                    start_synchronized();
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end.

start_synchronized() ->
    case opendsc_config:runtime_config() of
        {ok, Config, Operational, PeerRevisions} ->
            Backends = maps:get(backends, Operational, []),
            case validate_backends(Backends, maps:get(application_modules, Config)) of
                ok ->
                    start_link(Config, maps:get(peers, Operational), PeerRevisions, Backends, true);
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end.

validate_backends([], _ApplicationModules) ->
    ok;
validate_backends(
    [#{id := Id, module := Module, applications := Applications} | Rest],
    ApplicationModules
) ->
    case necto_diameter_backend:validate(Module) of
        ok ->
            case validate_backend_applications(Applications, ApplicationModules) of
                ok -> validate_backends(Rest, ApplicationModules);
                {error, Reason} -> {error, {invalid_backend, Id, Reason}}
            end;
        {error, Reason} ->
            {error, {invalid_backend, Id, Reason}}
    end.

validate_backend_applications(Applications, ApplicationModules) ->
    case
        [
            Application
         || Application <- Applications, not maps:is_key(Application, ApplicationModules)
        ]
    of
        [Application | _] -> {error, {unsupported_application, Application}};
        [] -> ok
    end.

hosted_service_specs(Config, Backends) ->
    PrimaryIdentity = maps:get(origin_host, Config),
    PrimaryKey = opendsc_routing:identity_key(PrimaryIdentity),
    %% RFC 6733 section 2.4 and F1 FR-6: the primary relay identity advertises
    %% only the Relay Application-Id; proxy peers override it per transport.
    PrimaryApplications = [16#FFFFFFFF],
    Initial = #{
        PrimaryKey => #{
            identity => PrimaryIdentity,
            applications => PrimaryApplications,
            primary => true
        }
    },
    Grouped = lists:foldl(
        fun(#{local_identity := Identity, applications := Applications}, Acc) ->
            Key = opendsc_routing:identity_key(Identity),
            case maps:find(Key, Acc) of
                {ok, Existing} ->
                    Acc#{
                        Key := Existing#{
                            applications := lists:usort(
                                maps:get(applications, Existing) ++ Applications
                            )
                        }
                    };
                error ->
                    Acc#{
                        Key => #{
                            identity => Identity,
                            applications => lists:usort(Applications),
                            primary => false
                        }
                    }
            end
        end,
        Initial,
        Backends
    ),
    Primary = service_spec(maps:get(PrimaryKey, Grouped)),
    Others = [
        service_spec(Spec)
     || {Key, Spec} <- lists:sort(maps:to_list(Grouped)), Key =/= PrimaryKey
    ],
    [Primary | Others].

service_spec(Spec) ->
    Identity = maps:get(identity, Spec),
    #{
        identity => Identity,
        service => backend_service_name(maps:get(primary, Spec), Identity),
        applications => lists:sort(maps:get(applications, Spec))
    }.

backend_service_name(true, _Identity) ->
    opendsc;
backend_service_name(false, Identity) ->
    {opendsc, Identity}.

service_map(Specs) ->
    maps:from_list([
        {opendsc_routing:identity_key(maps:get(identity, Spec)), maps:get(service, Spec)}
     || Spec <- Specs
    ]).

service_names_key() ->
    {?MODULE, service_names}.

service_names() ->
    persistent_term:get(service_names_key(), [opendsc]).

-ifdef(TEST).
-doc "Test-build-only: validate backend modules and their configured application support. Introduced in 0.1.0.".
-spec test_validate_backends([opendsc_config_schema:backend_binding()]) -> ok | {error, term()}.
test_validate_backends(Backends) ->
    validate_backends(Backends, #{
        16777251 => #{alias => s6a, dictionary => opendsc_s6a_r19},
        16777252 => #{alias => s13, dictionary => opendsc_s13_r19},
        16777217 => #{alias => sh, dictionary => opendsc_sh_r19},
        16777255 => #{alias => slg, dictionary => opendsc_slg_r19},
        16777291 => #{alias => slh, dictionary => opendsc_slh_r19}
    }).
-doc "Test-build-only: validate backend modules against supplied OTP application dictionaries. Introduced in 0.1.0.".
-spec test_validate_backends(
    [opendsc_config_schema:backend_binding()],
    map()
) -> ok | {error, term()}.
test_validate_backends(Backends, ApplicationModules) ->
    validate_backends(Backends, ApplicationModules).

-doc "Test-build-only: group configured backend applications by hosted service identity. Introduced in 0.1.0.".
-spec test_hosted_service_specs(opendsc_config:config(), [map()]) -> [map()].
test_hosted_service_specs(Config, Backends) ->
    hosted_service_specs(Config, Backends).

-doc "Test-build-only: build the configured OTP application callbacks for one hosted service. Introduced in 0.1.0.".
-spec test_service_applications(map(), map()) -> [tuple()].
test_service_applications(Spec, Config) ->
    service_applications(Spec, Config, #{}, []).
-endif.

-doc "Start the locally registered gen_server with validated configuration and decoded peers, assigning initial revisions for compatibility. Runtime snapshot owners should use start_link/3. Returns the linked pid or a start error. Introduced in 0.1.0.".
-spec start_link(opendsc_config:config(), [opendsc_config:peer()]) ->
    {ok, pid()} | ignore | {error, term()}.
start_link(C, Peers) -> start_link(C, Peers, initial_peer_revisions(Peers)).
-doc "Start the locally registered gen_server with validated configuration, peers and the snapshot's immutable peer revisions. Returns the linked pid or a start error. Introduced in 0.1.0. Unreleased F10 addition.".
-spec start_link(
    opendsc_config:config(),
    [opendsc_config:peer()],
    #{opendsc_config:peer_id() => opendsc_config:peer_revision()}
) -> {ok, pid()} | ignore | {error, term()}.
start_link(C, Peers, PeerRevisions) ->
    start_link(C, Peers, PeerRevisions, []).

start_link(C, Peers, PeerRevisions, Backends) ->
    start_link(C, Peers, PeerRevisions, Backends, false).

start_link(C, Peers, PeerRevisions, Backends, Synchronize) ->
    ChangeId = make_ref(),
    Result =
        try
            gen_server:start_link(
                {local, ?MODULE},
                ?MODULE,
                {C, Peers, PeerRevisions, Backends, ChangeId, Synchronize},
                []
            )
        of
            {ok, _} = Started -> Started;
            ignore -> ignore;
            {error, _} = StartError -> StartError
        catch
            exit:StartExitReason -> {startup_exit, StartExitReason}
        end,
    case Result of
        {startup_exit, ExitReason} ->
            case cleanup_startup(C, ChangeId) of
                ok ->
                    {error, ExitReason};
                {error, CleanupReason} ->
                    {error, {startup_cleanup_failed, ExitReason, CleanupReason}}
            end;
        {error, {startup_resource_failure, Reason}} ->
            case opendsc_config:fallback_startup() of
                {ok, FallbackConfig, Operational, FallbackRevisions} ->
                    FallbackBackends = maps:get(backends, Operational, []),
                    case
                        validate_backends(
                            FallbackBackends, maps:get(application_modules, FallbackConfig)
                        )
                    of
                        ok ->
                            start_link(
                                FallbackConfig,
                                maps:get(peers, Operational),
                                FallbackRevisions,
                                FallbackBackends,
                                Synchronize
                            );
                        {error, _} = Error ->
                            Error
                    end;
                {error, startup_fallback_not_available} ->
                    {error, {startup_resource_failure, Reason}};
                {error, FallbackReason} ->
                    {error, {startup_fallback_failed, Reason, FallbackReason}}
            end;
        OtherResult ->
            OtherResult
    end.

-doc "Resolve the active Diameter service that owns a hosted local identity. Introduced in 0.1.0.".
-spec service_for_identity(binary()) -> {ok, term()} | {error, term()}.
service_for_identity(Identity) when is_binary(Identity) ->
    gen_server:call(?MODULE, {service_for_identity, Identity});
service_for_identity(_) ->
    {error, invalid_local_identity}.

-doc "Return only peer-owner PIDs with an okay public OTP Diameter watchdog across this owner's active services. Missing or stopping services return an explicit error, never an empty disconnected fallback. Trusted registry-query input only; no capabilities or protocol payloads are returned. Introduced in 0.1.0. F15 addition.".
-spec peer_connections() -> {ok, #{pid() => true}} | {error, unavailable}.
peer_connections() ->
    gen_server:call(?MODULE, peer_connections).

%% Includes the configured request drain, DPA wait, and fixed cleanup allowance.
-doc "Return the complete bounded shutdown budget derived from drain_timeout_ms and dpa_timeout_ms. Introduced in 0.1.0.".
-spec shutdown_budget(opendsc_config:config()) -> pos_integer().
shutdown_budget(C) ->
    maps:get(drain_timeout_ms, C, 30000) + maps:get(dpa_timeout_ms, C) + 3000.

-doc """
Return inconsistent SCTP peer conditions without changing alarms.

<!-- example: illustrative; reason: this API example is also exercised by ct_doctest -->
```erlang
1> Params = (necto_diameter_sctp_params:default())#{assoc_max_retrans => 10}.
2> Identity = #{id => <<"p">>, origin_host => <<"p.example">>, origin_realm => <<"example">>}.
3> Endpoints = #{address => {127,0,0,2}, addresses => [{127,0,0,2}], local_address => {127,0,0,1}, local_addresses => [{127,0,0,1}]}.
4> Peer = maps:merge(Identity, Endpoints#{direction => inbound, local_port => 3868, transport => sctp, sctp_params => Params}).
5> opendsc_service:sctp_parameter_conditions([Peer]).
#{<<"p">> => {10,5,1}}
```

Introduced in 0.1.0. Unreleased F10 addition.
""".
-spec sctp_parameter_conditions([opendsc_config:peer()]) ->
    #{opendsc_config:peer_id() => {pos_integer(), pos_integer(), pos_integer()}}.
sctp_parameter_conditions(Peers) ->
    maps:from_list([
        {Id, {maps:get(assoc_max_retrans, Params), maps:get(path_max_retrans, Params), Paths}}
     || #{transport := sctp, sctp_params := Params, id := Id, addresses := Addresses} <- Peers,
        Paths <- [max(1, length(Addresses))],
        not necto_diameter_sctp_params:consistent(Params, Paths)
    ]).

-doc "Start one peer's transport under a fresh generation and return its exact transport Ref. Failures after a Ref exists are discarded before returning; {uncertain, Reason} means the outcome cannot be proven and the caller must fail closed. Introduced in 0.1.0. Unreleased F10 addition.".
-spec add_peer(
    opendsc_config:peer(), opendsc_config:peer_revision(), reference(), integer()
) -> {ok, term()} | {error, term()}.
add_peer(Peer, Revision, ChangeId, Deadline) ->
    peer_call({add_peer, Peer, Revision, ChangeId, Deadline}, Deadline).
-doc "Retire, remove and join every transport owned by a configured peer within the absolute monotonic deadline. Returns the removed Refs; {uncertain, Reason} means the caller must fail closed. Introduced in 0.1.0. Unreleased F10 addition.".
-spec remove_peer(opendsc_config:peer_id(), integer()) -> {ok, [term()]} | {error, term()}.
remove_peer(PeerId, Deadline) ->
    peer_call({remove_peer, PeerId, Deadline}, Deadline).
-doc "Remove a peer only when its owned Ref inventory matches the recorded action exactly, then join all terminal owners. Inventory mismatch returns an uncertain outcome without removing any transport. Introduced in 0.1.0. Unreleased F10 addition.".
-spec remove_peer(opendsc_config:peer_id(), [term()], integer()) ->
    {ok, [term()]} | {error, term()}.
remove_peer(PeerId, ExpectedRefs, Deadline) ->
    peer_call({remove_peer, PeerId, ExpectedRefs, Deadline}, Deadline).

-doc "Recreate quiescent Diameter services for an authority-owned, audited warm change (RFC 6733 section 5.3). Return the old configuration for compensation; restore it on definite failure and report uncertain restoration explicitly. Introduced in 0.1.0.".
-spec reconfigure(map(), map(), reference(), integer()) ->
    {ok, map()} | {error, term()}.
reconfigure(Previous, Target, ChangeId, Deadline) ->
    peer_call({reconfigure, Previous, Target, ChangeId, Deadline}, Deadline).

peer_call(Request, Deadline) ->
    Timeout = Deadline - erlang:monotonic_time(millisecond),
    case Timeout > 0 of
        false ->
            {error, action_deadline_expired};
        true ->
            try gen_server:call(?MODULE, Request, Timeout) of
                Reply ->
                    case erlang:monotonic_time(millisecond) < Deadline of
                        true -> Reply;
                        false -> {error, {uncertain, service_reply_after_deadline}}
                    end
            catch
                exit:Reason -> {error, {uncertain, {service_call_failed, Reason}}}
            end
    end.
-ifdef(TEST).
-doc "Test-build-only: route subsequent warm transport starts through an owned fault controller. Introduced in 0.1.0. Unreleased F10 addition.".
-spec test_transport(pid()) -> ok.
test_transport(Controller) when is_pid(Controller) ->
    persistent_term:put(?TEST_TRANSPORT_KEY, Controller).
-endif.
-doc "Request graceful Diameter shutdown within the established deadline; return ok or the shutdown error. Repeated calls after completion return the recorded result. Introduced in 0.1.0.".
stop() ->
    try
        case prepare_shutdown() of
            ok ->
                Deadline = gen_server:call(?MODULE, shutdown_deadline),
                gen_server:call(?MODULE, stop, remaining(Deadline));
            {error, _} = Error ->
                Error
        end
    catch
        exit:Reason ->
            necto_core_log:emit(<<"diameter.integration.error">>, #{reason => shutdown_failed}),
            {error, Reason}
    end.

-doc "Withdraw readiness, notify systemd, fence registry admission, and emit the bounded shutdown-start event. Repeated calls are idempotent. Introduced in 0.1.0.".
-spec prepare_shutdown() -> ok | {error, term()}.
prepare_shutdown() ->
    case whereis(necto_lifecycle) of
        undefined ->
            {error, lifecycle_unavailable};
        _ ->
            case necto_lifecycle:status() of
                #{phase := Phase} when Phase =:= starting; Phase =:= ready ->
                    ok = necto_lifecycle:mark_stopping(),
                    ok = necto_systemd:stopping(),
                    ok = opendsc_registry:stopping(),
                    necto_core_log:emit(<<"node.shutdown_started">>, #{
                        phase => quiescing,
                        outcome => started
                    }),
                    ok;
                #{phase := stopping} ->
                    ok = opendsc_registry:stopping(),
                    ok;
                #{phase := stopped} ->
                    ok;
                {error, Reason} ->
                    {error, {lifecycle_unavailable, Reason}}
            end
    end.
-doc "Initialize the gen_server, stop any previous Diameter service, then start only assigned inbound endpoints and configured outbound transports with registered peer revisions. Returns the OTP init result. Introduced in 0.1.0.".
-spec init(
    {opendsc_config:config(), [opendsc_config:peer()]}
    | {
        opendsc_config:config(),
        [opendsc_config:peer()],
        #{opendsc_config:peer_id() => opendsc_config:peer_revision()},
        reference()
    }
    | {
        opendsc_config:config(),
        [opendsc_config:peer()],
        #{opendsc_config:peer_id() => opendsc_config:peer_revision()},
        [opendsc_config_schema:backend_binding()],
        reference()
    }
    | {
        opendsc_config:config(),
        [opendsc_config:peer()],
        #{opendsc_config:peer_id() => opendsc_config:peer_revision()},
        [opendsc_config_schema:backend_binding()],
        reference(),
        boolean()
    }
) ->
    {ok, map()} | {stop, term()}.
init({C, Peers}) ->
    init({C, Peers, initial_peer_revisions(Peers), make_ref()});
init({C, Peers, PeerRevisions, ChangeId}) ->
    init({C, Peers, PeerRevisions, [], ChangeId});
init({C, Peers, PeerRevisions, Backends, ChangeId}) ->
    init({C, Peers, PeerRevisions, Backends, ChangeId, false});
init({C, Peers, PeerRevisions, Backends, ChangeId, Synchronize}) ->
    process_flag(trap_exit, true),
    {module, opendsc_diameter_cb} = code:ensure_loaded(opendsc_diameter_cb),
    case stop_diameter() of
        ok ->
            ok = opendsc_registry:service_event(stop),
            Specs = hosted_service_specs(C, Backends),
            Services = service_map(Specs),
            persistent_term:put(service_names_key(), [maps:get(service, Spec) || Spec <- Specs]),
            init_service(C, Peers, PeerRevisions, Backends, ChangeId, Specs, Services, Synchronize);
        {error, R} ->
            {stop, R}
    end.
init_service(C, Peers, PeerRevisions, Backends, ChangeId, Specs, Services) ->
    init_service(C, Peers, PeerRevisions, Backends, ChangeId, Specs, Services, false).

init_service(C, Peers, PeerRevisions, Backends, ChangeId, Specs, Services, Synchronize) ->
    ok = opendsc_registry:prepare_listener(),
    case synchronize_doic_registry(Synchronize) of
        ok -> init_prepared_service(C, Peers, PeerRevisions, Backends, ChangeId, Specs, Services);
        {error, Reason} -> {stop, Reason}
    end.

synchronize_doic_registry(true) -> opendsc_config:synchronize_doic_registry();
synchronize_doic_registry(false) -> ok.

init_prepared_service(C, Peers, PeerRevisions, Backends, ChangeId, Specs, Services) ->
    lists:foreach(fun(Spec) -> true = diameter:subscribe(maps:get(service, Spec)) end, Specs),
    Dictionaries = maps:get(application_dictionaries, C, #{
        0 => opendsc_routing:base_dictionary()
    }),
    Routes = opendsc_routing:compile(
        maps:get(routes, C, []),
        Peers,
        maps:get(default_route, C, undefined),
        Dictionaries
    ),
    lists:foreach(
        fun(D) ->
            necto_core_log:emit(
                maps:get(event, D),
                maps:merge(maps:with([origin_host, origin_realm], C), maps:remove(event, D))
            )
        end,
        maps:get(diagnostics, Routes)
    ),
    case start_hosted_services(Specs, C, Routes, Backends) of
        ok ->
            case transport_plan(C, Peers, PeerRevisions, ChangeId, Services) of
                {ok, Transports} ->
                    case add_transports(Transports, C) of
                        {ok, Inventory} ->
                            ListenerRefs = maps:from_list([
                                {ListenerId, Ref}
                             || #{listener_id := ListenerId, ref := Ref} <- Inventory,
                                ListenerId =/= undefined
                            ]),
                            {ok, #{
                                state_version => 1,
                                config => C,
                                backends => Backends,
                                services => Services,
                                stopping => false,
                                stopped => false,
                                waiters => [],
                                transport_refs => maps:from_list([
                                    {maps:get(ref, Entry), Entry}
                                 || Entry <- Inventory
                                ]),
                                listener_refs => ListenerRefs
                            }};
                        {error, R} ->
                            failed_start(C, ChangeId, R)
                    end;
                {error, R} ->
                    failed_start(C, ChangeId, R)
            end;
        {error, R} ->
            failed_start(C, ChangeId, R)
    end.

start_hosted_services([], _Config, _Routes, _Backends) ->
    ok;
start_hosted_services([Spec | Rest], Config, Routes, Backends) ->
    Service = maps:get(service, Spec),
    case start_diameter_service(Service, service_options(Config, Spec, Routes, Backends)) of
        ok -> start_hosted_services(Rest, Config, Routes, Backends);
        {error, _} = Error -> Error
    end.

-ifdef(TEST).
start_diameter_service(Service, Options) ->
    case opendsc_config:test_service_start(Service) of
        {error, _} = Error -> Error;
        _ -> diameter:start_service(Service, Options)
    end.
-else.
start_diameter_service(Service, Options) ->
    diameter:start_service(Service, Options).
-endif.

service_options(Config, Spec, Routes, Backends) ->
    Applications = maps:get(applications, Spec),
    BaseOptions = [
        {'Origin-Host', maps:get(identity, Spec)},
        {'Origin-Realm', maps:get(origin_realm, Config)},
        {'Vendor-Id', maps:get(vendor_id, Config)},
        {'Product-Name', <<"OpenDSC">>},
        {'Supported-Vendor-Id', [10415]},
        {'Auth-Application-Id', Applications},
        {restrict_connections, false},
        {string_decode, false},
        {decode_format, map},
        {strict_arities, true},
        {avp_dictionaries, [diameter_gen_doic_rfc7683, opendsc_doic_rfc8581]},
        {incoming_maxlen, maps:get(incoming_maxlen, Config, 4194304)},
        {monitor, self()}
    ],
    BaseOptions ++ service_applications(Spec, Config, Routes, Backends).

service_applications(#{service := opendsc}, Config, Routes, Backends) ->
    CallbackState = callback_state(Config, Routes, Backends),
    [
        application_option(
            relay,
            diameter_gen_relay,
            [opendsc_diameter_cb, CallbackState],
            [{request_errors, callback}]
        )
    ] ++ application_options(Config, CallbackState) ++
        [
            application_option(
                base,
                diameter_gen_base_rfc6733,
                opendsc_diameter_cb,
                [{answer_errors, callback}, {request_errors, callback}]
            )
        ];
service_applications(_Spec, Config, Routes, Backends) ->
    CallbackState = callback_state(Config, Routes, Backends),
    application_options(Config, CallbackState) ++
        [
            application_option(
                base,
                diameter_gen_base_rfc6733,
                opendsc_diameter_cb,
                [{answer_errors, callback}, {request_errors, callback}]
            )
        ].

callback_state(Config, Routes, Backends) ->
    #{
        routes => Routes,
        backends => Backends,
        application_modules => maps:get(application_modules, Config)
    }.

application_options(Config, CallbackState) ->
    ApplicationModules = maps:get(application_modules, Config),
    [
        application_option(
            maps:get(alias, Binding),
            maps:get(dictionary, Binding),
            [opendsc_diameter_cb, CallbackState],
            [{answer_errors, callback}, {request_errors, callback}]
        )
     || {ApplicationId, Binding} <- maps:to_list(ApplicationModules),
        ApplicationId =/= 16#FFFFFFFF
    ].

application_option(Alias, Dictionary, Module, ExtraOptions) ->
    {application, [
        {alias, Alias},
        {dictionary, Dictionary},
        {module, Module}
        | ExtraOptions
    ]}.

failed_start(C, ChangeId, Reason) ->
    case cleanup_startup(C, ChangeId) of
        ok -> {stop, {startup_resource_failure, Reason}};
        {error, CleanupReason} -> {stop, {startup_cleanup_failed, Reason, CleanupReason}}
    end.

cleanup_startup(C, ChangeId) ->
    case stop_diameter() of
        ok ->
            ok = opendsc_registry:service_event(stop),
            Deadline = erlang:monotonic_time(millisecond) + shutdown_budget(C),
            case opendsc_registry:await_terminal(Deadline) of
                ok -> opendsc_registry:abort_change(ChangeId);
                {error, _} = Error -> Error
            end;
        {error, _} = Error ->
            Error
    end.

-doc "Handle bounded stop requests and reject unsupported calls with an error reply. This is the gen_server callback. Introduced in 0.1.0.".
handle_call(
    peer_connections, _, #{stopping := false, stopped := false, services := Services} = S
) when
    map_size(Services) > 0
->
    Result = lists:foldl(
        fun
            (Service, {ok, Live}) ->
                case diameter:service_info(Service, connections) of
                    undefined ->
                        {error, unavailable};
                    Connections when is_list(Connections) ->
                        Owners = maps:from_list([
                            {Owner, true}
                         || Connection <- Connections,
                            {Owner, _} <- [proplists:get_value(peer, Connection)],
                            is_pid(Owner),
                            {_, _, okay} <- [proplists:get_value(watchdog, Connection)]
                        ]),
                        {ok, maps:merge(Live, Owners)}
                end;
            (_, {error, _} = Error) ->
                Error
        end,
        {ok, #{}},
        lists:usort(maps:values(Services))
    ),
    {reply, Result, S};
handle_call(peer_connections, _, S) ->
    {reply, {error, unavailable}, S};
handle_call(
    {reconfigure, Previous, Target, ChangeId, Deadline},
    {Owner, _},
    #{stopping := false, stopped := false} = S
) ->
    case Owner =:= whereis(opendsc_config) of
        true ->
            peer_action(Deadline, S, fun() ->
                reconfigure_idle(Previous, Target, ChangeId, Deadline, S)
            end);
        false ->
            {reply, {error, authorization_denied}, S}
    end;
handle_call({reconfigure, _, _, _, _}, _, S) ->
    {reply, {error, stopping}, S};
handle_call(stop, _, #{stopped := true, result := Result} = S) ->
    {reply, Result, S};
handle_call(
    {service_for_identity, Identity},
    _,
    #{stopping := false, stopped := false, services := Services} = S
) ->
    case maps:find(opendsc_routing:identity_key(Identity), Services) of
        {ok, Service} -> {reply, {ok, Service}, S};
        error -> {reply, {error, unknown_local_identity}, S}
    end;
handle_call({service_for_identity, _Identity}, _, S) ->
    {reply, {error, stopping}, S};
handle_call(shutdown_deadline, _, S) ->
    Updated = ensure_deadline(S),
    {reply, maps:get(deadline, Updated) + 1000, Updated};
handle_call(stop, From, #{stopping := true, waiters := Ws} = S) ->
    {noreply, S#{waiters => [From | Ws]}};
handle_call(stop, From, S) ->
    Updated = ensure_deadline(S),
    Deadline = maps:get(deadline, Updated),
    ok = opendsc_registry:stopping(),
    Parent = self(),
    {Pid, M} = spawn_monitor(fun() ->
        Result = managed_shutdown(maps:get(config, Updated), Deadline),
        Parent ! {stop_result, self(), Result}
    end),
    Timer = erlang:send_after(remaining(Deadline), self(), stop_budget_exhausted),
    {noreply, Updated#{stopping => true, worker => {Pid, M}, timer => Timer, waiters => [From]}};
handle_call(
    {add_peer, Peer, Revision, ChangeId, Deadline}, _, #{stopping := false, stopped := false} = S
) ->
    peer_action(Deadline, S, fun() -> do_add_peer(Peer, Revision, ChangeId, Deadline, S) end);
handle_call({remove_peer, PeerId, Deadline}, _, #{stopping := false, stopped := false} = S) ->
    peer_action(Deadline, S, fun() -> do_remove_peer(PeerId, Deadline, S) end);
handle_call(
    {remove_peer, PeerId, ExpectedRefs, Deadline}, _, #{stopping := false, stopped := false} = S
) ->
    peer_action(Deadline, S, fun() ->
        case lists:sort(peer_refs(PeerId, S)) =:= lists:sort(ExpectedRefs) of
            true -> do_remove_peer(PeerId, Deadline, S);
            false -> {{error, {uncertain, transport_inventory_mismatch}}, S}
        end
    end);
handle_call(Request, _, S) when
    element(1, Request) =:= add_peer; element(1, Request) =:= remove_peer
->
    {reply, {error, stopping}, S};
handle_call(Request, _, S) ->
    {reply, {error, {unsupported_call, Request}}, S}.

peer_action(Deadline, S, Action) ->
    case erlang:monotonic_time(millisecond) < Deadline of
        true ->
            {Reply, Next} = Action(),
            {reply, Reply, Next};
        false ->
            {reply, {error, action_deadline_expired}, S}
    end.

reconfigure_idle(Previous0, Target, ChangeId, Deadline, S) ->
    case service_quiescent(S) of
        ok ->
            Previous = Previous0#{config => maps:get(config, S)},
            case replace_services(Target, ChangeId, Deadline) of
                {ok, Next} ->
                    {{ok, #{previous => Previous, current => Target}}, Next};
                {error, Reason} ->
                    case replace_services(Previous, make_ref(), Deadline) of
                        {ok, Restored} -> {{error, Reason}, Restored};
                        {error, _} -> {{error, {uncertain, service_restoration_failed}}, S}
                    end
            end;
        {error, _} = Error ->
            {Error, S}
    end.

service_quiescent(#{transport_refs := Refs, listener_refs := Listeners, services := Services}) when
    map_size(Refs) =:= 0, map_size(Listeners) =:= 0, map_size(Services) > 0
->
    Results = [
        {diameter:service_info(Service, transport), diameter:service_info(Service, connections)}
     || Service <- lists:usort(maps:values(Services))
    ],
    case lists:all(fun(Result) -> Result =:= {[], []} end, Results) of
        true ->
            case opendsc_registry:quiescent() of
                ok ->
                    case necto_lifecycle:quiescent() of
                        ok -> ok;
                        _ -> {error, global_requests_active}
                    end;
                {error, _} ->
                    {error, global_connections_active}
            end;
        false ->
            {error, global_service_not_quiescent}
    end;
service_quiescent(_) ->
    {error, global_transports_active}.

replace_services(
    #{config := Config, operational := Operational, peer_revisions := Revisions}, ChangeId, Deadline
) ->
    Peers = maps:get(peers, Operational),
    Backends = maps:get(backends, Operational, []),
    case erlang:monotonic_time(millisecond) < Deadline of
        false ->
            {error, action_deadline_expired};
        true ->
            case stop_diameter() of
                ok ->
                    ok = opendsc_registry:service_event(stop),
                    case opendsc_registry:await_terminal(Deadline) of
                        ok ->
                            Specs = hosted_service_specs(Config, Backends),
                            Services = service_map(Specs),
                            persistent_term:put(service_names_key(), [
                                maps:get(service, Spec)
                             || Spec <- Specs
                            ]),
                            case
                                init_service(
                                    Config, Peers, Revisions, Backends, ChangeId, Specs, Services
                                )
                            of
                                {ok, Next} ->
                                    case opendsc_registry:service_configuration(Config) of
                                        ok -> {ok, Next};
                                        {error, _} -> {error, registry_not_quiescent}
                                    end;
                                {stop, Reason} ->
                                    {error, Reason}
                            end;
                        {error, _} = Error ->
                            Error
                    end;
                {error, _} = Error ->
                    Error
            end
    end.

-doc "Ignore unsupported asynchronous casts without changing service state. This is the gen_server callback. Introduced in 0.1.0.".
handle_cast(_, S) -> {noreply, S}.
-doc "Process shutdown-worker results and Diameter service events; return updated state while preserving the bounded cleanup deadline. This is the gen_server callback. Introduced in 0.1.0.".
handle_info(
    {stop_result, Pid, {DrainOutcome, Result}},
    #{worker := {Pid, M}, timer := T, waiters := Ws} = S
) ->
    _ = erlang:cancel_timer(T),
    erlang:demonitor(M, [flush]),
    case Result of
        ok -> ok;
        {error, _} -> force_cleanup(maps:get(deadline, S) + 900)
    end,
    FinalOutcome =
        case Result of
            ok -> DrainOutcome;
            _ -> teardown_failed
        end,
    ok = necto_lifecycle:finish_shutdown(FinalOutcome),
    necto_core_log:emit(<<"node.drain_completed">>, #{
        phase =>
            case FinalOutcome of
                drained -> complete;
                deadline_expired -> complete;
                _ -> failed
            end,
        outcome => FinalOutcome
    }),
    lists:foreach(fun(F) -> gen_server:reply(F, Result) end, Ws),
    {noreply, maps:remove(worker, S#{stopped => true, result => Result, waiters => []})};
handle_info({'DOWN', M, process, Pid, R}, #{worker := {Pid, M}, timer := T, waiters := Ws} = S) ->
    _ = erlang:cancel_timer(T),
    necto_core_log:emit(<<"diameter.integration.error">>, #{reason => shutdown_worker_failed}),
    force_cleanup(maps:get(deadline, S) + 900),
    record_shutdown_failure(teardown_failed),
    lists:foreach(fun(F) -> gen_server:reply(F, {error, R}) end, Ws),
    {noreply, maps:remove(worker, S#{stopped => true, result => {error, R}, waiters => []})};
handle_info(stop_budget_exhausted, #{stopped := false, worker := {Pid, M}, waiters := Ws} = S) ->
    necto_core_log:emit(<<"diameter.integration.error">>, #{reason => shutdown_budget_exhausted}),
    exit(Pid, kill),
    erlang:demonitor(M, [flush]),
    force_cleanup(maps:get(deadline, S) + 900),
    record_shutdown_failure(teardown_failed),
    lists:foreach(fun(F) -> gen_server:reply(F, {error, shutdown_budget_exhausted}) end, Ws),
    {noreply,
        maps:remove(worker, S#{
            stopped => true,
            result => {error, shutdown_budget_exhausted},
            waiters => []
        })};
handle_info(#diameter_event{info = Info}, S) ->
    ok = opendsc_registry:service_event(Info),
    {noreply, S};
handle_info(_, S) ->
    {noreply, S}.
-doc "Finish bounded Diameter teardown and unsubscribe, reporting cleanup failures through structured diagnostics. Returns ok. This is the gen_server callback. Introduced in 0.1.0.".
terminate(_, #{stopped := true}) ->
    unsubscribe_services(),
    ok;
terminate(_, S) ->
    case whereis(opendsc_registry) of
        undefined ->
            necto_core_log:emit(
                <<"diameter.integration.error">>,
                #{reason => registry_unavailable_during_teardown}
            );
        _ ->
            ok = opendsc_registry:stopping()
    end,
    Updated = ensure_deadline(S),
    Deadline = maps:get(deadline, Updated),
    {Pid, M} =
        case maps:find(worker, S) of
            {ok, Worker} ->
                Worker;
            error ->
                Parent = self(),
                spawn_monitor(fun() ->
                    Parent ! {stop_result, self(), stop_and_join(Deadline)}
                end)
        end,
    case await_worker(stop_result, Pid, M, Deadline) of
        {result, Result} ->
            case Result of
                ok ->
                    ok;
                {error, _} ->
                    necto_core_log:emit(
                        <<"diameter.integration.error">>,
                        #{reason => shutdown_failed}
                    ),
                    force_cleanup(Deadline + 900)
            end;
        {down, _} ->
            necto_core_log:emit(
                <<"diameter.integration.error">>,
                #{reason => shutdown_worker_failed}
            ),
            force_cleanup(Deadline + 900);
        timeout ->
            necto_core_log:emit(
                <<"diameter.integration.error">>,
                #{reason => shutdown_budget_exhausted}
            ),
            exit(Pid, kill),
            erlang:demonitor(M, [flush]),
            force_cleanup(Deadline + 900)
    end,
    unsubscribe_services(),
    ok.
-doc "Preserve compatible service state and convert the initial unversioned shape. Introduced in 0.1.0.".
code_change(_OldVersion, #{state_version := 1} = State, _Extra) ->
    {ok, State};
code_change(_OldVersion, #{state_version := Version}, _Extra) ->
    {error, {unsupported_state_version, Version}};
code_change(_OldVersion, State, _Extra) ->
    {ok, State#{state_version => 1}}.

ensure_deadline(#{deadline := _} = S) ->
    S;
ensure_deadline(#{config := C} = S) ->
    S#{deadline => erlang:monotonic_time(millisecond) + shutdown_budget(C) - 1000}.
remaining(Deadline) -> max(1, Deadline - erlang:monotonic_time(millisecond)).
force_cleanup(Deadline) ->
    Parent = self(),
    {Pid, M} = spawn_monitor(fun() ->
        ok = opendsc_registry:close_owned(),
        Parent ! {cleanup_result, self(), stop_and_join(Deadline)}
    end),
    case await_worker(cleanup_result, Pid, M, Deadline) of
        {result, ok} ->
            ok;
        {result, {error, _}} ->
            necto_core_log:emit(
                <<"diameter.integration.error">>,
                #{reason => shutdown_cleanup_failed}
            );
        {down, _} ->
            necto_core_log:emit(
                <<"diameter.integration.error">>,
                #{reason => shutdown_cleanup_failed}
            );
        timeout ->
            exit(Pid, kill),
            erlang:demonitor(M, [flush]),
            necto_core_log:emit(
                <<"diameter.integration.error">>,
                #{reason => shutdown_cleanup_timeout}
            )
    end.
record_shutdown_failure(Outcome) ->
    case necto_lifecycle:finish_shutdown(Outcome) of
        ok ->
            ok;
        {error, _Reason} ->
            necto_core_log:emit(
                <<"diameter.integration.error">>,
                #{reason => shutdown_lifecycle_update_failed}
            )
    end,
    necto_core_log:emit(<<"node.drain_completed">>, #{phase => failed, outcome => Outcome}).
await_worker(Tag, Pid, M, Deadline) ->
    receive
        {Tag, Pid, Result} ->
            erlang:demonitor(M, [flush]),
            {result, Result};
        {'DOWN', M, process, Pid, Reason} ->
            {down, Reason};
        #diameter_event{info = Info} ->
            case whereis(opendsc_registry) of
                undefined ->
                    necto_core_log:emit(
                        <<"diameter.integration.error">>,
                        #{reason => registry_unavailable_during_teardown}
                    );
                _ ->
                    ok = opendsc_registry:service_event(Info)
            end,
            await_worker(Tag, Pid, M, Deadline)
    after remaining(Deadline) -> timeout
    end.
stop_and_join(Deadline) ->
    case stop_diameter() of
        ok ->
            case whereis(opendsc_registry) of
                undefined -> {error, registry_unavailable_during_teardown};
                _ -> opendsc_registry:await_terminal(Deadline)
            end;
        {error, _} = Error ->
            Error
    end.

managed_shutdown(Config, Deadline) ->
    DrainOutcome = drain_requests(Config, Deadline),
    StopResult = stop_and_join(Deadline),
    {shutdown_outcome(DrainOutcome, StopResult), StopResult}.

shutdown_outcome(_DrainOutcome, {error, _}) ->
    teardown_failed;
shutdown_outcome(deadline_expired, ok) ->
    deadline_expired;
shutdown_outcome(drained, ok) ->
    case necto_lifecycle:drain_status() of
        #{peer_disconnects := Disconnects} ->
            case
                lists:any(
                    fun(#{dpa := Dpa, terminal := Terminal}) ->
                        Dpa =:= timeout orelse Terminal =:= timeout
                    end,
                    Disconnects
                )
            of
                true -> disconnect_failed;
                false -> drained
            end;
        _ ->
            drained
    end;
shutdown_outcome(teardown_failed, ok) ->
    teardown_failed.

drain_requests(Config, Deadline) ->
    case
        necto_lifecycle:begin_drain(
            maps:get(drain_timeout_ms, Config, 30000), Deadline
        )
    of
        {ok, OperationId, _DrainDeadline} ->
            ok = necto_systemd:status(draining),
            case necto_lifecycle:await_drain(OperationId) of
                {ok, drained} ->
                    drained;
                {ok, deadline_expired, _Pending} ->
                    case await_pending_responses(Deadline) of
                        ok -> deadline_expired;
                        {error, _} -> teardown_failed
                    end;
                {error, _Reason} ->
                    necto_core_log:emit(<<"diameter.integration.error">>, #{
                        reason => shutdown_failed
                    }),
                    teardown_failed
            end;
        {error, _Reason} ->
            teardown_failed
    end.

await_pending_responses(Deadline) ->
    case necto_lifecycle:drain_status() of
        #{in_flight := 0} ->
            ok;
        #{in_flight := _} ->
            case erlang:monotonic_time(millisecond) < Deadline of
                true ->
                    timer:sleep(min(10, remaining(Deadline))),
                    await_pending_responses(Deadline);
                false ->
                    {error, pending_request_response_timeout}
            end;
        _ ->
            {error, pending_request_response_timeout}
    end.

stop_diameter() ->
    Names = service_names(),
    case stop_services(Names) of
        ok ->
            case remove_owned_transports(Names) of
                ok ->
                    unsubscribe_services(Names),
                    _ = persistent_term:erase(service_names_key()),
                    ok;
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end.

stop_services([]) ->
    ok;
stop_services([Name | Rest]) ->
    Result =
        case diameter:service_info(Name, transport) of
            undefined -> ok;
            _ -> diameter:stop_service(Name)
        end,
    case Result of
        ok ->
            stop_services(Rest);
        {error, Reason} ->
            necto_core_log:emit(
                <<"diameter.integration.error">>, #{reason => service_stop_failed}
            ),
            {error, {Name, Reason}}
    end.

remove_owned_transports([]) ->
    ok;
remove_owned_transports([Name | Rest]) ->
    Result = diameter:remove_transport(Name, true),
    case Result of
        ok ->
            remove_owned_transports(Rest);
        {error, Reason} ->
            necto_core_log:emit(
                <<"diameter.integration.error">>, #{reason => transport_removal_failed}
            ),
            {error, {Name, Reason}}
    end.

unsubscribe_services() ->
    unsubscribe_services(service_names()).

unsubscribe_services(Names) ->
    lists:foreach(fun(Name) -> diameter:unsubscribe(Name) end, Names).

add_transports(Transports, C) ->
    Deadline = erlang:monotonic_time(millisecond) + shutdown_budget(C),
    add_transports(Transports, C, Deadline, []).
add_transports([], _, _, Inventory) ->
    {ok, lists:reverse(Inventory)};
add_transports([Transport | Rest], C, Deadline, Inventory) ->
    case add_one(Transport, C, Deadline) of
        {ok, Entry} -> add_transports(Rest, C, Deadline, [Entry | Inventory]);
        {error, R} -> {error, R};
        {error, R, _Entry} -> {error, R}
    end.

%% Returns {error, Reason, Entry} when the transport exists but did not become ready.
effective_timer_config(C, Config) ->
    Peer =
        case lists:keyfind(opendsc_peer, 1, Config) of
            {opendsc_peer, PeerValue} -> PeerValue;
            false -> #{}
        end,
    Profile =
        case maps:find(diameter_timer_values, Peer) of
            {ok, Values} ->
                Values;
            error ->
                case maps:find(diameter_timer_set, Peer) of
                    {ok, Name} ->
                        maps:get(Name, maps:get(diameter_timer_sets, C, #{}), #{});
                    error ->
                        #{}
                end
        end,
    C#{
        tc_ms => maps:get(tc_ms, Profile, maps:get(tc_ms, C)),
        tw_ms => maps:get(tw_ms, Profile, maps:get(tw_ms, C)),
        capx_timeout_ms => maps:get(
            capx_timeout_ms, Profile, maps:get(capx_timeout_ms, C)
        ),
        dpa_timeout_ms => maps:get(dpa_timeout_ms, Profile, maps:get(dpa_timeout_ms, C))
    }.

peer_with_timer_values(#{diameter_timer_values := _} = Peer, _Config) ->
    Peer;
peer_with_timer_values(Peer, Config) ->
    Effective = effective_timer_config(Config, [{opendsc_peer, Peer}]),
    Peer#{
        diameter_timer_values => maps:with(
            [tc_ms, tw_ms, capx_timeout_ms, dpa_timeout_ms], Effective
        )
    }.

add_one({Service, Type, Module, Config}, C, Deadline) ->
    {StartModule, StartConfig} = start_transport(Module, Config),
    EffectiveC = effective_timer_config(C, Config),
    Opts =
        [
            {transport_module, StartModule},
            {transport_config, StartConfig},
            {connect_timer, maps:get(tc_ms, EffectiveC)},
            {watchdog_timer, maps:get(tw_ms, EffectiveC)},
            {capx_timeout, maps:get(capx_timeout_ms, EffectiveC)},
            {dpa_timeout, maps:get(dpa_timeout_ms, EffectiveC)},
            {disconnect_cb,
                {opendsc_diameter_cb, disconnect, [maps:get(dpa_timeout_ms, EffectiveC)]}},
            {capabilities_cb, {opendsc_diameter_cb, capabilities, []}}
        ] ++ capability_options(Service, Config),
    Type =:= listen andalso (ok = opendsc_registry:prepare_listener()),
    Result =
        try diameter:add_transport(Service, {Type, Opts}) of
            AddResult -> AddResult
        catch
            exit:Reason -> {error, {transport_start_exit, Reason}}
        end,
    case Result of
        {ok, Ref} ->
            Entry = transport_entry(Service, Type, Config, Ref),
            case Type of
                connect ->
                    case await_connect_start(Ref, Deadline) of
                        ok -> {ok, Entry};
                        {error, R} -> {error, R, Entry}
                    end;
                listen ->
                    case opendsc_registry:await_listener() of
                        ok ->
                            {ok, Entry};
                        {error, R} ->
                            necto_core_log:emit(
                                <<"diameter.integration.error">>,
                                #{reason => listener_start_failed}
                            ),
                            {error, R, Entry}
                    end
            end;
        {error, R} ->
            necto_core_log:emit(<<"diameter.integration.error">>, #{reason => transport_start_failed}),
            {error, R}
    end.

%% A peer with advertised_applications acts as a proxy for those applications
%% (RFC 6733 section 2.4): its CER/CEA lists them instead of the Relay
%% Application-Id, together with applications of backends hosted on the identity.
capability_options(Service, Config) ->
    case proplists:get_value(opendsc_peer, Config) of
        #{advertised_applications := Advertised} ->
            Hosted = [
                Application
             || Application <- diameter:service_info(Service, 'Auth-Application-Id'),
                Application =/= 16#FFFFFFFF
            ],
            [{capabilities, [{'Auth-Application-Id', Advertised ++ (Hosted -- Advertised)}]}];
        _ ->
            []
    end.

await_connect_start(Ref, Deadline) ->
    case opendsc_registry:connect_start_result(Ref) of
        ready ->
            ok;
        {error, _} = Error ->
            Error;
        pending ->
            Remaining = Deadline - erlang:monotonic_time(millisecond),
            case Remaining > 0 of
                true ->
                    timer:sleep(min(10, Remaining)),
                    await_connect_start(Ref, Deadline);
                false ->
                    {error, {uncertain, connect_start_outcome_unknown}}
            end
    end.

-ifdef(TEST).
start_transport(Module, Config) ->
    case persistent_term:get(?TEST_TRANSPORT_KEY, undefined) of
        undefined ->
            {Module, Config};
        Controller ->
            {opendsc_config_fault_transport, [
                {fault_controller, Controller}, {fault_transport_module, Module} | Config
            ]}
    end.
-else.
start_transport(Module, Config) -> {Module, Config}.
-endif.

do_add_peer(
    #{enabled := false},
    _Revision,
    _ChangeId,
    _Deadline,
    S
) ->
    {{ok, []}, S};
do_add_peer(
    Peer,
    Revision,
    ChangeId,
    Deadline,
    #{config := C, services := Services} = S
) ->
    Id = maps:get(id, Peer),
    case transport_plan(C, [Peer], #{Id => Revision}, ChangeId, Services) of
        {ok, [Transport]} ->
            case add_one(Transport, C, Deadline) of
                {ok, Entry} ->
                    {{ok, maps:get(ref, Entry)}, track(Entry, S)};
                {error, R} ->
                    {{error, R}, S};
                {error, R, Entry} ->
                    case discard_transports([Entry], Deadline) of
                        ok -> {{error, R}, S};
                        {error, Why} -> {{error, {uncertain, Why}}, S}
                    end
            end;
        {ok, []} ->
            {{error, transport_unavailable}, S};
        {error, R} ->
            {{error, R}, S}
    end.

do_remove_peer(PeerId, Deadline, S) ->
    Refs = peer_refs(PeerId, S),
    Inventory = maps:get(transport_refs, S),
    Entries = [maps:get(Ref, Inventory) || Ref <- Refs],
    case discard_transports(Entries, Deadline) of
        ok -> {{ok, Refs}, untrack(Refs, S)};
        {error, Why} -> {{error, {uncertain, Why}}, S}
    end.

peer_refs(PeerId, S) ->
    [
        Ref
     || {Ref, #{peer_id := Id}} <- maps:to_list(maps:get(transport_refs, S)), Id =:= PeerId
    ].

%% Retire, remove and join exact Refs; the caller treats failure as an uncertain outcome.
discard_transports([], _) ->
    ok;
discard_transports(Entries, Deadline) ->
    Services = lists:usort([maps:get(service, Entry) || Entry <- Entries]),
    try
        lists:foreach(
            fun(Entry) ->
                Ref = maps:get(ref, Entry),
                Metadata = proplists:get_value(
                    opendsc_generation, maps:get(transport_options, Entry)
                ),
                ok = opendsc_registry:retire_transport(Ref, Metadata)
            end,
            Entries
        ),
        lists:foreach(
            fun(Service) ->
                Refs = [
                    maps:get(ref, Entry)
                 || Entry <- Entries, maps:get(service, Entry) =:= Service
                ],
                ok = diameter:remove_transport(
                    Service, fun(Ref, _, _) -> lists:member(Ref, Refs) end
                )
            end,
            Services
        ),
        Refs = [maps:get(ref, Entry) || Entry <- Entries],
        lists:foreach(
            fun(Ref) -> ok = opendsc_registry:await_transport(Ref, Deadline) end, Refs
        )
    of
        ok -> ok
    catch
        Class:Reason ->
            necto_core_log:emit(
                <<"diameter.integration.error">>, #{reason => transport_removal_failed}
            ),
            {error, {Class, Reason}}
    end.

track(Entry, S) ->
    refresh_listeners(S#{
        transport_refs => (maps:get(transport_refs, S))#{maps:get(ref, Entry) => Entry}
    }).

untrack(Refs, S) ->
    refresh_listeners(S#{transport_refs => maps:without(Refs, maps:get(transport_refs, S))}).

refresh_listeners(S) ->
    S#{
        listener_refs => maps:from_list([
            {ListenerId, Ref}
         || #{listener_id := ListenerId, ref := Ref} <- maps:values(maps:get(transport_refs, S))
        ])
    }.

transport_plan(C, Peers, PeerRevisions, ChangeId, Services) ->
    ActivePeers = [
        peer_with_timer_values(Peer, C)
     || Peer <- Peers, maps:get(enabled, Peer, true)
    ],
    case {missing_peer_revisions(Peers, PeerRevisions), unbound_advertised(ActivePeers, C)} of
        {_, [Application | _]} ->
            {error, {unsupported_advertised_application, Application}};
        {[], []} ->
            case check_transport_availability(ActivePeers) of
                ok ->
                    case inbound_transports(ActivePeers, C, PeerRevisions, ChangeId, Services) of
                        {ok, Inbound} ->
                            case
                                outbound_transports(
                                    ActivePeers, C, PeerRevisions, ChangeId, Services
                                )
                            of
                                {ok, Outbound} -> {ok, Inbound ++ Outbound};
                                {error, _} = Error -> Error
                            end;
                        {error, _} = Error ->
                            Error
                    end;
                {error, _} = Error ->
                    Error
            end;
        _ ->
            {error, missing_peer_revision}
    end.

%% OTP diameter needs an installed application for every advertised Application-Id.
unbound_advertised(Peers, C) ->
    Bound = maps:get(application_modules, C, #{}),
    [
        Application
     || Peer <- Peers,
        Application <- maps:get(advertised_applications, Peer, []),
        not maps:is_key(Application, Bound)
    ].

missing_peer_revisions(Peers, PeerRevisions) ->
    [
        maps:get(id, Peer)
     || Peer <- Peers,
        not maps:is_key(maps:get(id, Peer), PeerRevisions)
    ].

-doc "Check SCTP capability when the validated peers require it, logging and returning an error if unavailable. Introduced in 0.1.0. Unreleased F10 addition.".
-spec check_transport_availability([opendsc_config:peer()]) -> ok | {error, transport_unavailable}.
check_transport_availability(Peers) ->
    RequiresSctp = lists:any(
        fun
            (#{transport := sctp}) -> true;
            (_) -> false
        end,
        Peers
    ),
    case RequiresSctp of
        false ->
            ok;
        true ->
            case necto_diameter_sctp_params:availability() of
                ok ->
                    ok;
                {error, Reason} ->
                    necto_core_log:emit(<<"diameter.integration.error">>, #{reason => Reason}),
                    {error, transport_unavailable}
            end
    end.

inbound_transports(Peers, C, PeerRevisions, ChangeId, Services) ->
    inbound_transports(Peers, C, PeerRevisions, ChangeId, Services, []).
inbound_transports([], _, _, _, _, Acc) ->
    {ok, lists:reverse(Acc)};
inbound_transports(
    [#{direction := inbound} = Peer | Rest], C, PeerRevisions, ChangeId, Services, Acc
) ->
    case stage_generation(Peer, PeerRevisions, ChangeId) of
        {ok, Metadata} ->
            case inbound_transport(Peer, Metadata, C) of
                {ok, {Type, Module, Config}} ->
                    case service_for_peer(Peer, C, Services) of
                        {ok, Service} ->
                            Transport = {Service, Type, Module, Config},
                            inbound_transports(
                                Rest, C, PeerRevisions, ChangeId, Services, [Transport | Acc]
                            );
                        {error, _} = Error ->
                            Error
                    end;
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end;
inbound_transports([_ | Rest], C, PeerRevisions, ChangeId, Services, Acc) ->
    inbound_transports(Rest, C, PeerRevisions, ChangeId, Services, Acc).

inbound_transport(Peer, Metadata, _Config) ->
    case maps:get(listener_endpoint, Metadata, undefined) of
        #{transport := tcp, addresses := [Address], port := Port} = Endpoint ->
            Device = maps:get(device, Endpoint, undefined),
            {ok,
                {listen, opendsc_transport,
                    [
                        {opendsc_peer, Peer},
                        {opendsc_generation, Metadata},
                        {ip, Address},
                        {port, Port},
                        family(Address)
                    ] ++ device_options(Device)}};
        #{transport := sctp, addresses := [_ | _] = Addresses, port := Port} = Endpoint ->
            Device = maps:get(device, Endpoint, undefined),
            Params = maps:get(sctp_params, Peer, necto_diameter_sctp_params:default()),
            {ok,
                {listen, opendsc_sctp_transport,
                    [
                        {opendsc_peer, Peer},
                        {opendsc_generation, Metadata}
                    ] ++
                        [{ip, Address} || Address <- Addresses] ++
                        [
                            {port, Port},
                            family(hd(Addresses)),
                            {opendsc_device, Device}
                        ] ++ necto_diameter_sctp_params:socket_options(Params, Device)}};
        _ ->
            {error, invalid_listener_endpoint}
    end.

outbound_transports(Peers, Config, PeerRevisions, ChangeId, Services) ->
    outbound_transports(Peers, Config, PeerRevisions, ChangeId, Services, []).
outbound_transports([], _, _, _, _, Acc) ->
    {ok, lists:reverse(Acc)};
outbound_transports(
    [#{direction := outbound, transport := sctp} = Peer | Rest],
    Config,
    Revisions,
    ChangeId,
    Services,
    Acc
) ->
    case stage_generation(Peer, Revisions, ChangeId) of
        {ok, Metadata} ->
            add_peer_transport(
                Peer,
                Config,
                Services,
                {connect, opendsc_sctp_transport, peer_options(Peer, Metadata)},
                Rest,
                Revisions,
                ChangeId,
                Acc
            );
        {error, _} = Error ->
            Error
    end;
outbound_transports(
    [#{direction := outbound} = Peer | Rest], Config, Revisions, ChangeId, Services, Acc
) ->
    case stage_generation(Peer, Revisions, ChangeId) of
        {ok, Metadata} ->
            add_peer_transport(
                Peer,
                Config,
                Services,
                {connect, opendsc_transport, peer_options(Peer, Metadata)},
                Rest,
                Revisions,
                ChangeId,
                Acc
            );
        {error, _} = Error ->
            Error
    end;
outbound_transports([_ | Rest], Config, Revisions, ChangeId, Services, Acc) ->
    outbound_transports(Rest, Config, Revisions, ChangeId, Services, Acc).

add_peer_transport(Peer, Config, Services, {Type, Module, Options}, Rest, Revisions, ChangeId, Acc) ->
    case service_for_peer(Peer, Config, Services) of
        {ok, Service} ->
            outbound_transports(
                Rest,
                Config,
                Revisions,
                ChangeId,
                Services,
                [{Service, Type, Module, Options} | Acc]
            );
        {error, _} = Error ->
            Error
    end.

service_for_peer(Peer, Config, Services) ->
    Identity = maps:get(local_identity, Peer, maps:get(origin_host, Config)),
    case maps:find(opendsc_routing:identity_key(Identity), Services) of
        {ok, Service} -> {ok, Service};
        error -> {error, {unknown_local_identity, Identity}}
    end.

stage_generation(Peer, PeerRevisions, ChangeId) ->
    PeerId = maps:get(id, Peer),
    case maps:find(PeerId, PeerRevisions) of
        {ok, Revision} -> opendsc_registry:stage_peer(ChangeId, Peer, Revision);
        error -> {error, missing_peer_revision}
    end.

initial_peer_revisions(Peers) ->
    maps:from_list([{maps:get(id, Peer), make_ref()} || Peer <- Peers]).

transport_entry(Service, Type, Config, Ref) ->
    Metadata = proplists:get_value(opendsc_generation, Config, #{}),
    Generation = maps:filter(
        fun(_, Value) -> Value =/= undefined end,
        maps:with(
            [peer_id, peer_revision, change_id, listener_id, listener_endpoint],
            Metadata
        )
    ),
    maps:merge(
        Generation,
        #{service => Service, type => Type, ref => Ref, transport_options => Config}
    ).

device_options(undefined) -> [];
device_options(Device) -> [{bind_to_device, Device}].

-spec peer_options(opendsc_config:peer(), map()) -> list().
peer_options(#{transport := sctp} = P, Metadata) ->
    Device = maps:get(bind_device, P, undefined),
    [{opendsc_peer, P}, {opendsc_generation, Metadata}, {opendsc_device, Device}] ++
        [{raddr, A} || A <- maps:get(addresses, P)] ++
        [{rport, maps:get(port, P)}] ++
        [{port, maps:get(local_port, P, 0)}] ++
        [{ip, L} || L <- maps:get(local_addresses, P)] ++
        [family(maps:get(address, P))] ++
        necto_diameter_sctp_params:socket_options(maps:get(sctp_params, P), Device);
peer_options(P, Metadata) ->
    A = maps:get(address, P),
    [
        {opendsc_peer, P},
        {opendsc_generation, Metadata},
        {raddr, A},
        {rport, maps:get(port, P)},
        {port, maps:get(local_port, P, 0)},
        family(A),
        {ip, maps:get(local_address, P)}
    ] ++
        device_options(maps:get(bind_device, P, undefined)).
family(A) when tuple_size(A) =:= 4 -> inet;
family(A) when tuple_size(A) =:= 8 -> inet6.

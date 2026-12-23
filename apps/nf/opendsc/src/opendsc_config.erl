-module(opendsc_config).
-moduledoc """
Single registered configuration-manager process and pure facade over
`opendsc_config_schema`.

The manager starts from validated bootstrap and durable-store recovery context.
Its process status is redacted. Operational decoding rejects an entire invalid
document. Peer-local endpoints are part of each inbound peer definition;
decoding does not require a separate listener catalogue or infer endpoints
from application environment. Startup loads a validated primary, seed or
last-known-good snapshot. Runtime mutations, history inspection, export and
rollback are serialized through the manager. Live backup uses the manager's
durable-generation snapshot API; callers never read its storage or runtime
state directly.

## Configuration

This module consumes validated bootstrap and store context and reads the
optional pseudonym store path from application environment; pure validation is
delegated to `opendsc_config_schema:schema/0`.

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
| --- | --- | --- | --- | --- | --- | --- |
| config_history_limit | bootstrap | Positive integer | 10 | Greater than zero | cold | startup failure |
| application_modules | bootstrap | Application-Id to OTP alias/dictionary map | S6a, S13, and Sh | Each entry has a unique atom alias and a loaded release dictionary module exporting msg_header/1 and msg_name/2; every backend Application-Id must be mapped | cold | startup failure |
| config_persist_retry_ms | bootstrap | Integer (ms) | 5000 | 1 through 3600000 | cold | startup failure |
| local_capacity_reference | bootstrap | Integer or undefined | undefined | Undefined or 1 through 2147483647; unset suppresses new active reports | cold | startup failure |
| local_high_watermark_percent | bootstrap | Integer | 80 | 1 through 100 | cold | startup failure |
| local_clear_watermark_percent | bootstrap | Integer | 60 | 0 through 99 and less than the high watermark | cold | startup failure |
| local_reduction_percent | bootstrap | Integer | 25 | 1 through 100 | cold | startup failure |
| local_report_validity_seconds | bootstrap | Integer (seconds) | 30 | 1 through 86400 | cold | startup failure |
| doic_authority_endpoint | bootstrap | HTTPS URI | required | Absolute HTTPS URI with host and path; no userinfo or fragment | cold | startup failure |
| doic_authority_ca_file | bootstrap | Absolute filesystem path | required | Service-readable PEM authority trust anchor | cold | startup failure |
| doic_authority_server_identity | bootstrap | DNS identity | required | Non-wildcard DNS identity for TLS hostname verification | cold | startup failure |
| doic_authority_client_cert_file | bootstrap | Absolute filesystem path | required | Service-readable PEM client certificate bound to Origin-Host | cold | startup failure |
| doic_authority_client_key_file | bootstrap | Absolute filesystem path | required | Service-owned PEM private key with mode 0600 | cold | startup failure |
| doic_authority_connect_timeout_ms | bootstrap | Integer (ms) | 3000 | 100 through 30000 | cold | startup failure |
| doic_authority_request_timeout_ms | bootstrap | Integer (ms) | 5000 | 100 through 30000 and not less than connect timeout | cold | startup failure |
| global.origin_host | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | warm | document rejection |
| global.origin_realm | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | warm | document rejection |
| global.tc_ms | peer_file | Positive integer (ms) | required | Greater than zero | warm | document rejection |
| global.tw_ms | peer_file | Integer (ms) | required | 6000 or greater | warm | document rejection |
| global.capx_timeout_ms | peer_file | Positive integer (ms) | required | Greater than zero | warm | document rejection |
| global.dpa_timeout_ms | peer_file | Positive integer (ms) | required | Greater than zero | warm | document rejection |
| diameter_file | bootstrap | Nonempty filesystem path | required | Nonempty path without NUL; unreadable or invalid sources fail explicitly | cold | startup failure |
| pseudonym_active_key_id | bootstrap | DNS-safe key identifier |  | Lower-case DNS-safe pseudonym key identifier | cold | startup failure |
| pseudonym_key_file | bootstrap | Absolute filesystem path | /var/lib/opendsc/pseudonym.key | Protected 32-byte pseudonym key file with mode 0600 | cold | startup failure |
| pseudonym_key_files | bootstrap | Map of DNS-safe key identifiers to absolute key-file paths | #{} | At most 11 protected 32-byte key files with mode 0600; the active ID must be present | cold | startup failure |
| pseudonym_store_file | opendsc application environment | Filesystem path | config_state_dir/pseudonym-mappings.dets | Binary or list path; other values use the default | runtime | Selects the mapping path returned for backup |
| application_dictionaries | bootstrap context | Application-Id to dictionary map | Base Diameter dictionary for application 0 | Map of application IDs to dictionaries | cold | Supplies dictionaries for route compilation |
| listener_catalogue | bootstrap context | Map of listener IDs to endpoints | #{} | Catalogue derived from configured TCP listeners | cold | Supplies listener context for validation |
| config_state_dir | bootstrap | Absolute filesystem path | required | Private absolute directory outside release artifacts; no NUL | cold | startup failure |
| backup_directory | bootstrap | Absolute filesystem path | /var/lib/opendsc/backups | Service-account-owned directory with mode 0700, outside release and repository roots | cold | startup failure |
| backup_key_file | bootstrap | Absolute filesystem path | /var/lib/opendsc/backup.key | Service-account-owned regular file with mode 0600 containing exactly 32 bytes | cold | startup failure |
| backup_bootstrap_file | bootstrap | Absolute filesystem path | /etc/opendsc/sys.config | Existing regular bootstrap file readable by the service account; bounded to 1 MiB | cold | startup failure |
| capture_directory | bootstrap | Absolute filesystem path | required | Protected local directory outside release artifacts; storage ownership and permissions are verified before capture | cold | startup failure |
| capture_storage_quota_bytes | bootstrap | Positive integer (bytes) | required | Finite positive quota; no default, capture disabled when absent | cold | startup failure |
| capture_retention_ms | bootstrap | Integer (ms) | 86400000 | 1 through 604800000, measured from capture completion | cold | startup failure |
| otlp_endpoint | bootstrap | HTTPS URI | optional | HTTPS collector endpoint without userinfo or fragment; requires a secret reference | cold | startup failure |
| otlp_authorization_secret_ref | bootstrap | Deployment secret reference | optional | Uppercase environment-variable reference required with otlp_endpoint; reference only, not secret value | cold | startup failure |
| legacy_inbound_listener_map | bootstrap | Peer-ID to endpoint-ID map | #{} | Nonempty binary keys/values with valid catalogue references; not used for peer-local endpoints | cold | startup failure |
| backends | peer_file | Array of backend bindings | [] | Each binding names one existing backend module, local identity, application IDs and bounded callback/duplicate policy | cold | document rejection |
| management_users | peer_file | Array of credential records | [] | Optional; unique IDs/digests, explicit roles, retain an enabled administrator when nonempty | hot | document rejection |
| peers[].local_identity | peer_file | Diameter identity | primary identity | Existing primary or backend-hosted identity; changing an existing peer assignment is cold | warm/cold | document rejection |
| peers[].local_port | peer_file | Integer | inbound required, outbound 0 | Inbound 1 through 65535; outbound 0 through 65535 with 0 selecting an ephemeral port | warm | document rejection |
| peers[].transport | peer_file | Enum | tcp | tcp or sctp | warm | document rejection |
| peers[].direction | peer_file | Enum | required | inbound or outbound; unknown JSON fields reject the complete document | warm | document rejection |
| peers[].enabled | peer_file | Boolean | true | true enables the peer; false retires outbound attempts and inbound admission; OTP retires active transports | warm | document rejection |
| peers[].address | peer_file | Literal IP address | required | IPv4 or IPv6 accepted by inet:parse_address/1; exactly one of address or addresses | warm | document rejection |
| peers[].port | peer_file | Integer | required | Outbound only, 1 through 65535; forbidden for inbound peers | warm | document rejection |
| peers[].local_address | peer_file | Literal IP address | required | Required for every peer, inbound or outbound; exactly one of local_address or local_addresses; family must match address | warm | document rejection |
| peers[].addresses | peer_file | Array of literal IP addresses | none | SCTP only; one or two distinct addresses of one family; exclusive with address; count must equal local_addresses | warm | document rejection |
| peers[].local_addresses | peer_file | Array of literal IP addresses | none | SCTP only; one or two distinct addresses of one family; exclusive with local_address | warm | document rejection |
| peers[].bind_device | peer_file | Linux interface or VRF device name | optional | 1 to 15 bytes, no slash or whitespace; binds every socket of the peer to the device | warm | document rejection |
| peers[].sctp_parameters | peer_file | Nonempty string | optional | SCTP peers only; name of a sctp_parameter_sets entry or default; omitted selects the built-in default set | warm | document rejection |
""".

-behaviour(gen_server).
-behaviour(necto_config_provider).

-compile({no_auto_import, [apply/2]}).

-export([
    start_link/1,
    command/2,
    command/3,
    command_context/2,
    audit_effect/4,
    apply/2,
    authenticate/1,
    authenticate/2,
    management_users/0,
    management_role/2,
    management_routes/2,
    management_route/1,
    management_screening_items/3,
    management_partner/1,
    management_backends/2,
    management_backend/1,
    management_topology/1,
    management_status/0,
    provision_administrator/2,
    register_audit_permit/2,
    update/3,
    history/0,
    export/1,
    rollback/2,
    rollback/3,
    bootstrap/1,
    local_doic_bootstrap/1,
    prepare_bootstrap/2,
    alarm_history/2,
    open_audit_sequence/3,
    reserve_audit_sequence/2,
    prepare_snapshot/4,
    format_status/1,
    snapshot/0,
    published_snapshot/0,
    synchronize_doic_registry/0,
    observability_settings/0,
    doic_settings/0,
    doic_authority_settings/0,
    status/0,
    runtime_config/0,
    fallback_startup/0,
    commit_boot/0,
    confirm_start/0,
    prepare_stop/0,
    backup_snapshot/0,
    backup_settings/0,
    init/1,
    handle_call/3,
    handle_cast/2,
    handle_info/2,
    terminate/2,
    code_change/3,
    decode/1, decode/2,
    read_peers/1, read_peers/2,
    decode_operational/1, decode_operational/2,
    read_operational/1, read_operational/2,
    valid_identity/1,
    identity/1,
    diameter_host/1,
    diameter_realm/1,
    identity_host/1,
    identity_realm/1,
    schema/0
]).
-ifdef(TEST).
-export([
    test_hook/1,
    test_service_start/1,
    backup_snapshot_test/1,
    test_warm_plan/3,
    test_effective_timer_values/3,
    test_topology_keyring_readiness/1
]).
-endif.
-export_type([
    listener/0,
    config/0,
    host/0,
    peer/0,
    peer_id/0,
    peer_revision/0,
    realm/0,
    route/0,
    operational/0,
    prepared_snapshot/0,
    backup_snapshot/0,
    inverse_intent/0
]).

-doc "Validated cold listener endpoint. Introduced in 0.1.0. Unreleased F10 addition.".
-type listener() :: opendsc_config_schema:listener().
-doc "Validated bootstrap settings. Introduced in 0.1.0. Unreleased F10 addition.".
-type config() :: opendsc_config_schema:config().
-type observability_settings() :: #{
    capture_directory => file:filename_all(),
    capture_storage_quota_bytes => pos_integer(),
    capture_retention_ms => pos_integer(),
    otlp_endpoint => binary(),
    otlp_authorization_secret_ref => binary()
}.
-type doic_settings() :: #{
    local_capacity_reference := undefined | 1..2147483647,
    local_high_watermark_percent := 1..100,
    local_clear_watermark_percent := 0..99,
    local_reduction_percent := 1..100,
    local_report_validity_seconds := 1..86400
}.
-doc "Opaque validated Diameter host identity. Introduced in 0.1.0. Unreleased F10 addition.".
-type host() :: opendsc_config_schema:host().
-doc "Validated configured peer definition. Introduced in 0.1.0. Unreleased F10 addition.".
-type peer() :: opendsc_config_schema:peer().
-doc "Opaque validated configured peer identifier. Introduced in 0.1.0. Unreleased F10 addition.".
-type peer_id() :: opendsc_config_schema:peer_id().
-doc "Opaque validated Diameter realm identity. Introduced in 0.1.0. Unreleased F10 addition.".
-type realm() :: opendsc_config_schema:realm().
-doc "Validated relay route. Introduced in 0.1.0. Unreleased F10 addition.".
-type route() :: opendsc_config_schema:route().
-doc "Complete normalized operational document. Introduced in 0.1.0. Unreleased F10 addition.".
-type operational() :: opendsc_config_schema:operational().
-type change_phase() ::
    queued | validating | preparing | warming | compensating | committing | persisting | terminal.
-type change_outcome() ::
    rejected | rolled_back | applied_persisted | applied_not_persisted | restoration_failed.
-type mutation_error() ::
    {error, {version_conflict, pos_integer()}}
    | {error, audit_unavailable}
    | {error, not_ready}
    | {error, #{
        outcome := rejected,
        version := pos_integer(),
        phase := validating | preparing,
        reasons := [map()]
    }}
    | {error, #{
        outcome := rolled_back,
        version := pos_integer(),
        phase := warm,
        reason := atom()
    }}
    | {error, #{outcome := restoration_failed, version := pos_integer()}}.
-type change_action() :: #{
    intent := tuple(),
    completion := planned | in_progress | completed | compensating | compensated,
    result => term(),
    inverse => inverse_intent()
}.
-type change_attempt() :: #{
    change_id := reference(),
    expected_version := pos_integer(),
    previous := #{snapshot := prepared_snapshot(), desired_transports := map()},
    candidate := prepared_snapshot() | undefined,
    rollback_source => pos_integer(),
    actions := [change_action()],
    phase := change_phase(),
    outcome := change_outcome() | undefined
}.
-type audit_permit() :: #{
    operation_id := binary(),
    request_digest := binary(),
    actor_id := binary(),
    actor_role := atom(),
    action := binary(),
    expected_version := pos_integer(),
    deadline := integer(),
    owner := pid(),
    expires := integer()
}.
-type manager_state() :: #{
    state_version := 6,
    offline_migration := none | map(),
    bootstrap := config(),
    store := map(),
    guard_pid := pid() | undefined,
    boot_snapshot := prepared_snapshot() | undefined,
    source := primary | last_known_good | seed,
    high_water_version := non_neg_integer(),
    version_contents := #{pos_integer() => binary()},
    last_known_good_contents := [{pos_integer(), binary()}],
    active_snapshot := prepared_snapshot() | undefined,
    persisted_version := pos_integer() | undefined,
    pending := [atom()],
    publication_pending := history | primary | cleanup | undefined,
    pending_reasons := #{atom() => storage_failed | durability_unknown | blocked_by_history},
    startup_action := none | seed | promote_lkg,
    startup_document := map() | undefined,
    committed := boolean(),
    confirmed := boolean(),
    startup_confirmation_retry := boolean(),
    history := [map()],
    phase := change_phase(),
    outcome := change_outcome() | undefined,
    active_change := change_attempt() | undefined,
    retry_timer := undefined | {reference(), reference()},
    alarm_monitor := undefined | {pid(), reference()},
    audit_permits := #{binary() => audit_permit()},
    alarm_pending := #{
        configuration_persistence_failed
        | configuration_last_known_good
        | {sctp_parameters_inconsistent, peer_id()} =>
            #{action := raise | clear, reported := boolean()}
    }
}.
-type status_map() :: #{
    state := term(),
    message := term(),
    reason := term(),
    log := [term()]
}.
-doc "Opaque per-definition generation token used to pin requests to a peer revision. Introduced in 0.1.0. Unreleased F10 addition.".
-opaque peer_revision() :: reference().
-doc "Complete immutable request-routing snapshot prepared for a reserved positive version. Introduced in 0.1.0. Unreleased F10 addition.".
-type prepared_snapshot() :: #{
    schema_version := 2,
    version := pos_integer(),
    operational := operational(),
    routing := map(),
    roles := opendsc_roles:roles(),
    partner_policies := opendsc_screening:peer_policies(),
    peer_revisions := #{peer_id() => peer_revision()}
}.
-doc "One F10 durable generation and its canonical primary, retained history, and last-known-good documents for live backup. Introduced in 0.1.0.".
-type backup_snapshot() :: #{
    generation := pos_integer(),
    primary := binary(),
    history := [binary()],
    last_known_good := binary()
}.
-doc "Recorded inverse for a completed transport or quiescent service action. Removal carries its exact Ref; restoration carries complete effective options or service specifications. Introduced in 0.1.0. Unreleased F10 addition.".
-type inverse_intent() ::
    #{
        action := remove_transport,
        change_id := reference(),
        peer_id := peer_id(),
        peer_revision := peer_revision(),
        transport_ref := term()
    }
    | #{
        action := add_transport,
        change_id := reference(),
        peer_id := peer_id(),
        peer_revision := peer_revision(),
        transport := tcp | sctp,
        listener_id => binary(),
        options := map()
    }
    | #{action := reconfigure, previous := map(), current := map()}.

-define(SNAPSHOT_KEY, {opendsc, config}).
-define(HOT_APPLY_DEADLINE_MS, 5000).
-define(BACKUP_PERSISTENCE_WAIT_MS, 30000).
-define(BACKUP_PERSISTENCE_POLL_MS, 25).
-define(TEST_HOOK_KEY, {?MODULE, test_hook}).

-doc "Start the locally registered configuration authority with validated bootstrap, durable-store and recovered-source context. Introduced in 0.1.0. Unreleased F10 addition.".
-spec start_link(map()) -> {ok, pid()} | {error, term()}.
start_link(Options) when is_map(Options) ->
    gen_server:start_link({local, ?MODULE}, ?MODULE, Options, []).

-doc "Return the immutable committed runtime snapshot, omitting manager-private credential authority, or `{error, not_ready}` before startup commit. Introduced in 0.1.0. Unreleased F10 addition.".
-spec snapshot() -> {ok, prepared_snapshot()} | {error, not_ready}.
snapshot() ->
    case published_snapshot() of
        {ok, _} = Result ->
            Result;
        {error, not_ready} ->
            case whereis(?MODULE) of
                undefined -> {error, not_ready};
                _ -> manager_call(snapshot)
            end
    end.

-doc "Return the published snapshot without calling the configuration authority, or `{error, not_ready}` if none is available. Introduced in 0.1.0.".
-spec published_snapshot() -> {ok, prepared_snapshot()} | {error, not_ready}.
published_snapshot() ->
    case {whereis(?MODULE), persistent_term:get(?SNAPSHOT_KEY, undefined)} of
        {undefined, _} -> {error, not_ready};
        {_, undefined} -> {error, not_ready};
        {_, Snapshot} -> {ok, Snapshot}
    end.

-doc "Synchronize a restarted registry with the current committed generation before service startup. Introduced in 0.1.0.".
-spec synchronize_doic_registry() -> ok | {error, term()}.
synchronize_doic_registry() ->
    manager_call(synchronize_doic_registry).

-doc "Read one screening role by realm and numeric or registered application name, with its source version. Introduced in 0.1.0.".
-spec management_role(binary(), binary()) -> {ok, map()} | {error, atom()}.
management_role(Realm, Application) ->
    manager_call({management_role, Realm, Application}).

-doc "Read a bounded current route page and default route, optionally bound to a source version and offset. Introduced in 0.1.0.".
-spec management_routes(pos_integer(), undefined | {pos_integer(), pos_integer()}) ->
    {ok, map()} | {error, term()}.
management_routes(Limit, Cursor) ->
    manager_call({management_routes, Limit, Cursor}).

-doc "Read one current route by ID with its source version. Introduced in 0.1.0.".
-spec management_route(binary()) -> {ok, map()} | {error, term()}.
management_route(Id) ->
    manager_call({management_route, Id}).

-doc "Read a bounded version-bound partner or role page without exporting unrelated configuration. Introduced in 0.1.0.".
-spec management_screening_items(
    partners | roles, pos_integer(), undefined | {pos_integer(), pos_integer()}
) ->
    {ok, map()} | {error, term()}.
management_screening_items(Collection, Limit, Cursor) ->
    manager_call({management_screening_items, Collection, Limit, Cursor}).

-doc "Read one screening partner and its configuration version without exporting unrelated configuration. Introduced in 0.1.0.".
-spec management_partner(binary()) -> {ok, map()} | {error, term()}.
management_partner(Id) ->
    manager_call({management_partner, Id}).

-doc "Read a bounded version-bound backend page without exporting unrelated configuration. Introduced in 0.1.0.".
-spec management_backends(pos_integer(), undefined | {pos_integer(), pos_integer()}) ->
    {ok, map()} | {error, term()}.
management_backends(Limit, Cursor) ->
    manager_call({management_backends, Limit, Cursor}).

-doc "Read one backend binding and its configuration version without exporting unrelated configuration. Introduced in 0.1.0.".
-spec management_backend(binary()) -> {ok, map()} | {error, term()}.
management_backend(Id) ->
    manager_call({management_backend, Id}).

-doc "Read topology settings, one peer policy or a bounded version-bound peer page without exporting unrelated configuration. Introduced in 0.1.0.".
-spec management_topology(
    settings
    | {peer, binary()}
    | {peers, pos_integer(), undefined | {pos_integer(), pos_integer()}}
) ->
    {ok, map()} | {error, term()}.
management_topology(Query) ->
    manager_call({management_topology, Query}).

-doc """
Return only validated F17 storage and trace-export settings from the
configuration authority. Secret values are never resolved or returned.
Introduced in 0.1.0.
""".
-spec observability_settings() -> {ok, observability_settings()} | {error, not_ready}.
observability_settings() ->
    manager_call(observability_settings).

-doc "Return the validated cold local overload settings once configuration is published. Introduced in 0.1.0.".
-spec doic_settings() -> {ok, doic_settings()} | {error, not_ready}.
doic_settings() ->
    manager_call(doic_settings).

-doc "Return syntactically validated authority bootstrap settings, or not-ready when absent or unpublished. Credential and authority verification remain separate prerequisites. Introduced in 0.1.0.".
-spec doic_authority_settings() -> {ok, map()} | {error, not_ready}.
doic_authority_settings() ->
    manager_call(doic_authority_settings).

-doc """
Direct calls return `{error, audit_unavailable}`. Apply a complete replacement
document when `ExpectedVersion` is still the
active version at processing time. Hot route and default-route changes are
validated and committed as one new version. Peer-definition changes use warm
transport reconciliation and may require compensation. Bootstrap changes
require restart. A compensated failure reports `rolled_back` with the previous
version and a warm-phase reason. An uncertain restoration fences traffic and
stops the node; the caller may receive `restoration_failed` or a call exit.
A caller timeout does not cancel an executing mutation, so inspect `status/0`
before resubmitting.
Use `command(Token, {apply, ExpectedVersion, Document})` for the
administrator-authenticated audited path.
Introduced in 0.1.0. Unreleased F10 addition.
""".
-spec apply(term(), binary() | iolist() | map()) ->
    {ok, #{outcome := applied, version := pos_integer(), persisted := boolean()}}
    | mutation_error().
apply(ExpectedVersion, Document) ->
    manager_call({apply, ExpectedVersion, Document}).

-doc """
Verify a management bearer token against the active F10 authority. Returns only
an attributable identity; never a digest. Roles and revocation are checked again
inside each manager-owned operation. Failed/timed-out RPCs report `not_ready`
without propagating bearer-bearing call contexts. Introduced in 0.1.0. F15 addition.
""".
-spec authenticate(term()) ->
    {ok, necto_credentials:actor()} | {error, authentication_failed | not_ready}.
authenticate(Token) ->
    authenticate(Token, 5000).

-doc "Verify a management bearer token against the active authority within the supplied positive millisecond budget. Introduced in 0.1.0.".
-spec authenticate(term(), pos_integer()) ->
    {ok, necto_credentials:actor()} | {error, authentication_failed | not_ready}.
authenticate(Token, Timeout) when is_integer(Timeout), Timeout > 0 ->
    try gen_server:call(?MODULE, {authenticate, Token}, Timeout) of
        Reply -> Reply
    catch
        exit:{timeout, _} ->
            {error, not_ready};
        exit:{noproc, _} ->
            necto_core_log:emit(<<"diameter.integration.error">>, #{
                reason => management_authentication_unavailable
            }),
            {error, not_ready}
    end;
authenticate(_, _) ->
    {error, not_ready}.

-doc "Submit a typed local configuration command with a local-origin audit marker. The manager consumes a one-use request-bound permit only after synchronized intent. Introduced in 0.1.0. F10/F15.".
-spec command(binary(), term()) -> term().
command(Token, Request) when is_binary(Token) ->
    command(Token, Request, <<"local">>);
command(_, _) ->
    {error, invalid_request}.

-doc """
Submit a typed configuration command with the source observed by a trusted
ingress boundary and a manager-bound one-use permit. The caller must not pass
request-controlled source metadata. Introduced in 0.1.0.
""".
-spec command(binary(), term(), binary()) -> term().
command(Token, Request, Source) when is_binary(Token), is_binary(Source) ->
    case valid_command_source(Source) of
        false ->
            {error, invalid_request};
        true ->
            command_with_source(Token, Request, Source)
    end;
command(_, _, _) ->
    {error, invalid_request}.

command_with_source(Token, Request, Source) ->
    case {whereis(necto_audit), authenticated_actor(Token)} of
        {undefined, _} ->
            {error, audit_unavailable};
        {_, {error, _} = AuthError} ->
            unwrap_audited_command(audited_denial(undefined, Source, AuthError));
        {_, {ok, Actor}} ->
            case command_context(Request, Actor) of
                {ok, _Context, _Target, _Operation} ->
                    Reply = necto_audit:execute_config_command(Token, Request, Source, 5000),
                    unwrap_audited_command(Reply);
                {error, _} = Error ->
                    unwrap_audited_command(audited_denial(Actor, Source, Error))
            end
    end.

-doc "Return the active version and user identities/roles/enabled states, without token records. In-process query; the management boundary must authorize administrator access. Introduced in 0.1.0. F15 addition.".
-spec management_users() -> {ok, map()} | {error, not_ready}.
management_users() ->
    manager_call(management_users).

-doc """
Return only the current version and whether validated credential authority is
provisioned. A nonempty authority satisfies the schema's enabled-administrator
and active-credential invariant. No user or token records are returned.
`starting` means boot was committed but public startup is not yet confirmed.
This management-startup query does not redefine Diameter readiness or require
remote peers. Introduced in 0.1.0. F15 addition.
""".
-spec management_status() ->
    {ok, #{version := pos_integer(), provisioned := boolean()}}
    | {error, starting | not_ready}.
management_status() ->
    manager_call(management_status).

-doc """
Direct runtime provisioning calls return `{error, audit_unavailable}`. Provision the
first administrator in the protected initial seed before startup; this function
is not an unauthenticated runtime provisioning path. Introduced in 0.1.0. F15
addition.
""".
-spec provision_administrator(term(), binary()) ->
    {ok, map()} | mutation_error() | {error, already_provisioned | atom()}.
provision_administrator(ExpectedVersion, UserId) ->
    manager_call({provision_administrator, ExpectedVersion, UserId}).

-doc """
Register a short-lived audit permit from the supervised audit owner within
the remaining audit deadline. This is an internal trusted boundary, not a
caller-authentication API. Introduced in 0.1.0.
""".
register_audit_permit(Permit, Timeout) when is_map(Permit), is_integer(Timeout), Timeout > 0 ->
    try gen_server:call(?MODULE, {register_audit_permit, Permit}, Timeout) of
        Reply -> Reply
    catch
        exit:{timeout, _} -> {error, audit_unavailable};
        exit:{noproc, _} -> {error, audit_unavailable}
    end;
register_audit_permit(_, _) ->
    {error, audit_unavailable}.

-doc """
Direct update calls return `{error, audit_unavailable}`. A caller-supplied
actor, including one returned by authenticate/1, does not authorize mutation.
Use `command(Token, {update, ExpectedVersion, Operation})` for the audited path.

Operations are `{set_peer_enabled, PeerId, Boolean}`, `{update_peer, PeerId, Fields}`,
`{remove_default_route, Fields}`, `{create_token, UserId, Role}`, `{rotate_token, TokenId}`,
`{revoke_token, TokenId}`, `{set_role, UserId, Role}`,
`{set_enabled, UserId, Boolean}`, or `{replace, Fields}`. Fields is a binary-keyed
map containing only peers, routes, default_route, sctp_parameter_sets, partners,
roles or backends. Peer administration is versioned and administrator-only;
disabling retires active peer transports through OTP, blocks inbound
admission, and prevents outbound reconnects. Unedited fields and credentials
are preserved from the private authoritative snapshot, not reconstructed from
a redacted export.

Typed peer creation, complete replacement, item merge patch and collection
merge patch use `{audit, Action, Operation}` with the matching
`create_peer_configuration`, `replace_peer_configuration`,
`patch_peer_configuration` or `patch_peers` action. Their operations are
`{create_peer, PeerId, Peer}`, `{replace_peer, PeerId, Peer}`,
`{patch_peer, PeerId, Fields}` and `{patch_peers, Fields}` respectively.
Native peer maps retain the `enabled` boolean; the management boundary
translates the public `administrative_state` string.

Typed item creation requires an explicit disabled peer. Item replacement,
patch and `{remove_peer, PeerId}` require the current peer to be disabled,
except `{patch_peer, PeerId, #{<<"enabled">> => false}}` may disable an enabled
peer. These checks occur against the authoritative snapshot after the version
and actor checks, before publication or transport effects. Item removal uses
the `remove_peer` audit action.

Issuance and rotation require synchronized audit before delivery over a
protected channel; no raw token may enter logs, audit, exports or subsequent
reads. Introduced in 0.1.0. F15 addition.
""".
-spec update(term(), term(), necto_credentials:actor()) ->
    {ok, map()} | mutation_error() | {error, atom()}.
update(ExpectedVersion, Operation, Actor) ->
    manager_call({update, ExpectedVersion, Operation, Actor}).

-doc "Return the newest retained version summaries and independent last-known-good availability. Introduced in 0.1.0. Unreleased F10 addition.".
-spec history() -> {ok, map()} | {error, not_ready}.
history() ->
    manager_call(history).

-doc "Return canonical operational content with registered application/command names, without publication metadata or management credential authority. Legacy unscoped command codes and unknown IDs stay numeric. Exports are redacted views, not complete apply/2 candidates; use encrypted backups for recovery. Introduced in 0.1.0. Unreleased F10 addition.".
-spec export(term()) -> {ok, binary()} | {error, not_ready | unavailable_version | map()}.
export(Version) ->
    manager_call({export, Version}).

-doc "Direct rollback/2 calls return `{error, audit_unavailable}`; use `command(Token, {rollback, ExpectedVersion, TargetVersion})` for the audited path. Revalidate and apply a retained or last-known-good version as a new version when ExpectedVersion is still active; successful results include the rollback source version. Introduced in 0.1.0. Unreleased F10 addition.".
-spec rollback(term(), term()) ->
    {ok, #{
        outcome := applied,
        version := pos_integer(),
        persisted := boolean(),
        rollback_source := pos_integer()
    }}
    | mutation_error().
rollback(ExpectedVersion, TargetVersion) ->
    manager_call({rollback, ExpectedVersion, TargetVersion}).

-doc """
Direct rollback calls return `{error, audit_unavailable}`. The audited command
path resolves a role-aware identity for each rollback. Resolve
current authority and compare effective credential records inside the manager:
operators may roll back only when users, roles, enabled states and credentials
are unchanged; administrators may change authority but cannot remove the final
enabled administrator. Viewers and stale/revoked identities are denied before
effects. Actorless rollback/2 and caller-supplied identities do not authorize
mutations. Introduced in 0.1.0. F15 addition.
""".
-spec rollback(term(), term(), necto_credentials:actor()) ->
    {ok, map()} | mutation_error() | {error, authorization_denied}.
rollback(ExpectedVersion, TargetVersion, Actor) ->
    manager_call({rollback, ExpectedVersion, TargetVersion, Actor}).

-doc """
Return bounded configuration lifecycle status without exposing documents or
persistence paths. Pending history precedes a pending primary; cleanup and
last-known-good promotion are reported independently. `pending_reasons`
identifies storage failures, blocked publication and unknown durability
without exposing filesystem errors.
Introduced in 0.1.0. Unreleased F10 addition.
""".
-spec status() -> {ok, map()} | {error, not_ready}.
status() ->
    manager_call(status).

manager_call(Request) ->
    case whereis(?MODULE) of
        undefined ->
            {error, not_ready};
        _Pid ->
            try gen_server:call(?MODULE, Request) of
                Reply -> Reply
            catch
                exit:{noproc, _} -> {error, not_ready};
                exit:{normal, _} -> {error, not_ready}
            end
    end.

-doc "Return the latest prepared or active bootstrap, operational configuration and peer revisions for supervised runtime children, omitting manager-private credentials. This projection is not a complete schema-5 apply/2 candidate. Introduced in 0.1.0. Unreleased F10 addition.".
-spec runtime_config() ->
    {ok, config(), operational(), #{peer_id() => peer_revision()}} | {error, not_ready}.
runtime_config() ->
    gen_server:call(?MODULE, runtime_config).

-doc "Select the validated last-known-good snapshot after the primary configuration cannot start its required resources; succeeds only before boot commit from a primary source and never writes either source. Introduced in 0.1.0. Unreleased F10 addition.".
-spec fallback_startup() ->
    {ok, config(), operational(), #{peer_id() => peer_revision()}} | {error, term()}.
fallback_startup() ->
    manager_call(fallback_startup).

-doc "Commit the prepared boot snapshot after all supervised resources have started. Dispatch remains denied until confirm_start/0. Introduced in 0.1.0. Unreleased F10 addition.".
-spec commit_boot() -> ok | {error, term()}.
commit_boot() ->
    gen_server:call(?MODULE, commit_boot).

-doc "Complete boot persistence and enable dispatch only after the application controller confirms startup. Introduced in 0.1.0. Unreleased F10 addition.".
-spec confirm_start() -> {ok, map()} | {error, term()}.
confirm_start() ->
    gen_server:call(?MODULE, confirm_start, 30000).

-doc "Quiesce manager mutations and disarm the lifecycle guard for planned application shutdown. Introduced in 0.1.0. Unreleased F10 addition.".
-spec prepare_stop() -> ok | {error, term()}.
prepare_stop() ->
    gen_server:call(?MODULE, prepare_stop, 10000).

-doc """
Wait up to a fixed 30 seconds for active configuration and required history
to become durable, then return one manager-pinned generation with its primary,
retained history, and last-known-good documents. The returned binaries remain
an immutable snapshot if a later apply changes the active configuration.
This privileged backup-owner API includes credential digests for encryption;
never expose its document binaries as management responses or diagnostics.
Introduced in 0.1.0.
""".
-spec backup_snapshot() ->
    {ok, backup_snapshot()}
    | {error, not_ready | persistence_pending | persistence_timeout | snapshot_unavailable}.
backup_snapshot() ->
    await_backup_snapshot(?BACKUP_PERSISTENCE_WAIT_MS).

-doc """
Return only the validated cold path settings required by the trusted F11 backup
adapter. This is a local core API, not an operator-facing management response;
it never returns key contents or operational configuration.
Introduced in 0.1.0. F15 addition.
""".
-spec backup_settings() ->
    {ok, #{
        backup_directory := file:filename_all(),
        backup_key_file := file:filename_all(),
        backup_bootstrap_file := file:filename_all(),
        diameter_file := file:filename_all(),
        config_state_dir := file:filename_all(),
        pseudonym_key_file := file:filename_all(),
        pseudonym_key_files => #{binary() => file:filename_all()},
        pseudonym_store_file := file:filename_all(),
        pseudonym_active_key_id => binary()
    }}
    | {error, not_ready}.
backup_settings() ->
    manager_call(backup_settings).

-ifdef(TEST).
-doc "Test-only bounded wait override for exercising persistence timeout behavior. Introduced in 0.1.0.".
-spec backup_snapshot_test(non_neg_integer()) ->
    {ok, backup_snapshot()}
    | {error, not_ready | persistence_pending | persistence_timeout | snapshot_unavailable}.
backup_snapshot_test(Timeout) when is_integer(Timeout), Timeout >= 0 ->
    await_backup_snapshot(Timeout).
-endif.

await_backup_snapshot(Timeout) ->
    Deadline = erlang:monotonic_time(millisecond) + Timeout,
    await_backup_snapshot_until(Deadline).

await_backup_snapshot_until(Deadline) ->
    Remaining = Deadline - erlang:monotonic_time(millisecond),
    case Remaining =< 0 of
        true ->
            {error, persistence_timeout};
        false ->
            case backup_manager_call(Remaining) of
                {error, persistence_pending} ->
                    timer:sleep(min(?BACKUP_PERSISTENCE_POLL_MS, Remaining)),
                    await_backup_snapshot_until(Deadline);
                Reply ->
                    Reply
            end
    end.

backup_manager_call(Timeout) ->
    try gen_server:call(?MODULE, backup_snapshot, Timeout) of
        Reply ->
            Reply
    catch
        exit:{timeout, _} ->
            {error, persistence_timeout};
        exit:{noproc, _} ->
            {error, not_ready};
        exit:{normal, _} ->
            {error, not_ready}
    end.

-doc """
Compile a validated operational document into one immutable snapshot. The
reserved version is not active until a later manager commit. Unchanged peer
definitions retain their revisions; changed and new definitions receive fresh
revisions. Introduced in 0.1.0. Unreleased F10 addition.
""".
-spec prepare_snapshot(
    pos_integer(),
    operational(),
    config(),
    prepared_snapshot() | undefined
) -> {ok, prepared_snapshot()} | {error, map()}.
prepare_snapshot(Version, Operational, Bootstrap, Previous) when
    is_integer(Version), Version > 0, is_map(Bootstrap)
->
    case {valid_operational(Operational), valid_previous(Previous)} of
        {true, true} ->
            case Version > previous_version(Previous) of
                true ->
                    case opendsc_config_schema:effective_config(Bootstrap, Operational) of
                        {ok, Effective} ->
                            case topology_command_readiness(Operational) of
                                ok ->
                                    prepare_valid_snapshot(
                                        Version, Operational, Effective, Previous
                                    );
                                {error, Reason} ->
                                    {error, #{
                                        event => <<"config.snapshot_invalid">>, reason => Reason
                                    }}
                            end;
                        {error, _} = Error ->
                            Error
                    end;
                false ->
                    {error, #{event => <<"config.snapshot_invalid">>, reason => version_not_new}}
            end;
        {false, _} ->
            {error, #{event => <<"config.snapshot_invalid">>, reason => invalid_operational}};
        {_, false} ->
            {error, #{event => <<"config.snapshot_invalid">>, reason => invalid_previous}}
    end;
prepare_snapshot(_, _, _, _) ->
    {error, #{event => <<"config.snapshot_invalid">>, reason => invalid_version_or_bootstrap}}.

-doc """
Format manager process status without exposing snapshots, candidate documents,
action details or arbitrary failure messages. The callback preserves only
bounded lifecycle/version fields. Introduced in 0.1.0. Unreleased F10 addition.
""".
-spec format_status(status_map()) -> status_map().
format_status(#{state := State} = Status) ->
    SafeMetadata = maps:with([status, parent, module], Status),
    SafeMetadata#{
        state => status_summary(State),
        message => redacted,
        reason => redacted,
        log => []
    }.

-doc "Initialize the sole configuration manager from already validated bootstrap and store recovery context. Introduced in 0.1.0. Unreleased F10 addition.".
-spec init(map()) -> {ok, manager_state()} | {stop, term()}.
init(#{offline_migration := #{source_version := Version, config := Config} = Plan}) ->
    proc_lib:set_label(configuration_maintenance),
    case prepare_snapshot(Version, maps:get(operational, Plan), Config, undefined) of
        {ok, Snapshot} ->
            {ok, State} = manager_state(
                Version, Config, maps:get(store, Plan), Snapshot, primary, #{}
            ),
            {ok, State#{
                state_version => 6,
                offline_migration => Plan,
                active_snapshot => Snapshot,
                confirmed => true
            }};
        {error, _} ->
            {stop, invalid_migration_plan}
    end;
init(Options) ->
    proc_lib:set_label(configuration_manager),
    _ = persistent_term:erase(?SNAPSHOT_KEY),
    case manager_initial_state(Options) of
        {ok, State} ->
            VersionedState = State#{state_version => 6, offline_migration => none},
            case {whereis(necto_config_guard), maps:get(require_guard, Options, false)} of
                {undefined, false} ->
                    {ok, VersionedState};
                {undefined, _} ->
                    {stop, guard_unavailable};
                {Pid, _} when is_pid(Pid) ->
                    case necto_config_guard:bind_authority(self()) of
                        ok -> {ok, VersionedState#{guard_pid => Pid}};
                        {error, Reason} -> {stop, {guard_bind_failed, Reason}}
                    end
            end;
        {error, Reason} ->
            report_startup_refusal(Reason, Options),
            {stop, {invalid_manager_initial_state, Reason}}
    end.

%% A refused startup logs the primary source's bounded failure category, never
%% the path or contents. A usable last-known-good source is reported by
%% config.loaded_last_known_good instead.
report_startup_refusal(
    {no_valid_configuration_source, #{reason := Reason} = Primary, _Recovery}, _Options
) when is_atom(Reason) ->
    Event =
        case Primary of
            #{event := Name} ->
                Name;
            _ ->
                case lists:member(Reason, [enoent, eacces, eisdir, enotdir, eperm, eio, eloop]) of
                    true -> <<"config.diameter_file_read_failed">>;
                    false -> <<"config.diameter_file_invalid">>
                end
        end,
    necto_core_log:emit(Event, #{reason => Reason});
report_startup_refusal(_, _) ->
    ok.

-doc "Handle serialized manager reads and reject mutation messages until their owning implementation tasks are integrated. Introduced in 0.1.0. Unreleased F10 addition.".
-spec handle_call(term(), gen_server:from(), manager_state()) ->
    {reply, term(), manager_state()}.
handle_call(Request, From, #{offline_migration := Plan} = State) when is_map(Plan) ->
    case Request of
        runtime_config -> handle_manager_call(Request, From, State);
        {authenticate, _} -> handle_manager_call(Request, From, State);
        {register_audit_permit, _} -> handle_manager_call(Request, From, State);
        {command_effect, _, _, _, _} -> handle_manager_call(Request, From, State);
        _ -> {reply, {error, maintenance_only}, State}
    end;
handle_call(Request, From, State) ->
    handle_manager_call(Request, From, State).

handle_manager_call(snapshot, _From, #{active_snapshot := undefined} = State) ->
    {reply, {error, not_ready}, State};
handle_manager_call(snapshot, _From, #{active_snapshot := Snapshot} = State) ->
    {reply, {ok, public_snapshot(Snapshot)}, State};
handle_manager_call({management_role, _, _}, _From, #{confirmed := false} = State) ->
    {reply, {error, not_ready}, State};
handle_manager_call({management_role, _, _}, _From, #{active_snapshot := undefined} = State) ->
    {reply, {error, not_ready}, State};
handle_manager_call({management_role, Realm, Application}, _From, State) ->
    {reply, management_role_view(Realm, Application, State), State};
handle_manager_call({management_routes, _, _}, _From, #{confirmed := false} = State) ->
    {reply, {error, not_ready}, State};
handle_manager_call({management_routes, _, _}, _From, #{active_snapshot := undefined} = State) ->
    {reply, {error, not_ready}, State};
handle_manager_call({management_routes, Limit, Cursor}, _From, State) ->
    {reply, management_routes_view(Limit, Cursor, State), State};
handle_manager_call({management_route, _}, _From, #{confirmed := false} = State) ->
    {reply, {error, not_ready}, State};
handle_manager_call({management_route, _}, _From, #{active_snapshot := undefined} = State) ->
    {reply, {error, not_ready}, State};
handle_manager_call({management_route, Id}, _From, State) ->
    {reply, management_route_view(Id, State), State};
handle_manager_call({management_screening_items, _, _, _}, _From, #{confirmed := false} = State) ->
    {reply, {error, not_ready}, State};
handle_manager_call(
    {management_screening_items, _, _, _}, _From, #{active_snapshot := undefined} = State
) ->
    {reply, {error, not_ready}, State};
handle_manager_call({management_screening_items, Collection, Limit, Cursor}, _From, State) when
    Collection =:= partners; Collection =:= roles
->
    {reply, management_collection_view(Collection, Limit, Cursor, State), State};
handle_manager_call({management_screening_items, _, _, _}, _From, State) ->
    {reply, {error, invalid_request}, State};
handle_manager_call({management_partner, _}, _From, #{confirmed := false} = State) ->
    {reply, {error, not_ready}, State};
handle_manager_call({management_partner, _}, _From, #{active_snapshot := undefined} = State) ->
    {reply, {error, not_ready}, State};
handle_manager_call({management_partner, Id}, _From, State) ->
    {reply, management_partner_view(Id, State), State};
handle_manager_call({management_backends, _, _}, _From, #{confirmed := false} = State) ->
    {reply, {error, not_ready}, State};
handle_manager_call({management_backends, _, _}, _From, #{active_snapshot := undefined} = State) ->
    {reply, {error, not_ready}, State};
handle_manager_call({management_backends, Limit, Cursor}, _From, State) ->
    {reply, management_collection_view(backends, Limit, Cursor, State), State};
handle_manager_call({management_backend, _}, _From, #{confirmed := false} = State) ->
    {reply, {error, not_ready}, State};
handle_manager_call({management_backend, _}, _From, #{active_snapshot := undefined} = State) ->
    {reply, {error, not_ready}, State};
handle_manager_call({management_backend, Id}, _From, State) ->
    {reply, management_backend_view(Id, State), State};
handle_manager_call({management_topology, _}, _From, #{confirmed := false} = State) ->
    {reply, {error, not_ready}, State};
handle_manager_call({management_topology, _}, _From, #{active_snapshot := undefined} = State) ->
    {reply, {error, not_ready}, State};
handle_manager_call({management_topology, Query}, _From, State) ->
    {reply, management_topology_view(Query, State), State};
handle_manager_call(observability_settings, _From, #{active_snapshot := undefined} = State) ->
    {reply, {error, not_ready}, State};
handle_manager_call(observability_settings, _From, #{bootstrap := Bootstrap} = State) ->
    Settings = maps:with(
        [
            capture_directory,
            capture_storage_quota_bytes,
            capture_retention_ms,
            otlp_endpoint,
            otlp_authorization_secret_ref
        ],
        Bootstrap
    ),
    {reply, {ok, Settings}, State};
handle_manager_call(doic_settings, _From, #{active_snapshot := undefined} = State) ->
    {reply, {error, not_ready}, State};
handle_manager_call(doic_settings, _From, #{bootstrap := Bootstrap} = State) ->
    Settings = maps:with(
        [
            local_capacity_reference,
            local_high_watermark_percent,
            local_clear_watermark_percent,
            local_reduction_percent,
            local_report_validity_seconds
        ],
        Bootstrap
    ),
    case map_size(Settings) of
        5 -> {reply, {ok, Settings}, State};
        _ -> {reply, {error, not_ready}, State}
    end;
handle_manager_call(doic_authority_settings, _From, #{active_snapshot := undefined} = State) ->
    {reply, {error, not_ready}, State};
handle_manager_call(doic_authority_settings, _From, #{bootstrap := Bootstrap} = State) ->
    Settings = maps:with(
        [
            doic_authority_endpoint,
            doic_authority_ca_file,
            doic_authority_server_identity,
            doic_authority_client_cert_file,
            doic_authority_client_key_file,
            doic_authority_connect_timeout_ms,
            doic_authority_request_timeout_ms
        ],
        Bootstrap
    ),
    case map_size(Settings) of
        7 -> {reply, {ok, Settings}, State};
        _ -> {reply, {error, not_ready}, State}
    end;
handle_manager_call(status, _From, #{active_snapshot := undefined} = State) ->
    {reply, {error, not_ready}, State};
handle_manager_call(status, _From, State) ->
    {reply, {ok, manager_status(State)}, State};
handle_manager_call(backup_snapshot, _From, State) ->
    {reply, backup_snapshot_result(State), State};
handle_manager_call(backup_settings, _From, #{bootstrap := Bootstrap} = State) ->
    Settings = maps:with(
        [
            backup_directory,
            backup_key_file,
            backup_bootstrap_file,
            diameter_file,
            config_state_dir,
            pseudonym_key_file,
            pseudonym_key_files,
            pseudonym_active_key_id
        ],
        Bootstrap
    ),
    StorePath =
        case application:get_env(opendsc, pseudonym_store_file) of
            {ok, Path} when is_binary(Path); is_list(Path) ->
                Path;
            _ ->
                filename:join(
                    maps:get(config_state_dir, Bootstrap), "pseudonym-mappings.dets"
                )
        end,
    {reply, {ok, Settings#{pseudonym_store_file => StorePath}}, State};
handle_manager_call(runtime_config, _From, State) ->
    case maps:get(active_snapshot, State, undefined) of
        undefined ->
            case maps:get(boot_snapshot, State, undefined) of
                undefined -> {reply, {error, not_ready}, State};
                Snapshot -> {reply, runtime_config_reply(State, Snapshot), State}
            end;
        Snapshot ->
            {reply, runtime_config_reply(State, Snapshot), State}
    end;
handle_manager_call(fallback_startup, _From, #{committed := false, source := primary} = State) ->
    case startup_resource_fallback(State) of
        {ok, Fallback} ->
            Snapshot = maps:get(boot_snapshot, Fallback),
            {reply, runtime_config_reply(Fallback, Snapshot), Fallback};
        {error, Reason} ->
            {reply, {error, Reason}, State}
    end;
handle_manager_call(fallback_startup, _From, State) ->
    {reply, {error, startup_fallback_not_available}, State};
handle_manager_call(
    commit_boot, _From, #{committed := false, boot_snapshot := Snapshot} = State
) when
    is_map(Snapshot)
->
    case publish_snapshot(Snapshot, State) of
        ok -> ok;
        {error, Reason} -> exit({doic_publication_failed, Reason})
    end,
    State1 = State#{active_snapshot => Snapshot, committed => true},
    {reply, ok, reconcile_sctp_alarms(undefined, Snapshot, State1)};
handle_manager_call(commit_boot, _From, #{committed := true} = State) ->
    {reply, ok, State};
handle_manager_call(commit_boot, _From, State) ->
    {reply, {error, not_ready}, State};
handle_manager_call(
    synchronize_doic_registry, _From, #{committed := true, active_snapshot := Snapshot} = State
) ->
    Reply = opendsc_registry:adopt_doic_publication(maps:get(version, Snapshot)),
    {reply, Reply, State};
handle_manager_call(synchronize_doic_registry, _From, #{committed := false} = State) ->
    {reply, ok, State};
handle_manager_call(confirm_start, _From, #{committed := true, confirmed := false} = State) ->
    case confirm_boot(State) of
        {ok, State1, Result} -> {reply, {ok, Result}, State1};
        {error, Reason, State1} -> {reply, {error, Reason}, State1}
    end;
handle_manager_call(confirm_start, _From, #{confirmed := true} = State) ->
    Snapshot = maps:get(active_snapshot, State),
    {reply,
        {ok, #{
            version => maps:get(version, Snapshot),
            persisted =>
                maps:get(persisted_version, State, undefined) =:=
                maps:get(version, Snapshot) andalso maps:get(pending, State) =:= []
        }},
        State};
handle_manager_call(confirm_start, _From, State) ->
    {reply, {error, not_committed}, State};
handle_manager_call(prepare_stop, _From, State) ->
    case whereis(necto_config_guard) of
        undefined ->
            {reply, {error, guard_unavailable}, State};
        _ ->
            case necto_config_guard:quiesce() of
                ok ->
                    case necto_config_guard:prepare_stop() of
                        ok -> {reply, ok, State};
                        {error, Reason} -> {reply, {error, Reason}, State}
                    end;
                {error, Reason} ->
                    {reply, {error, Reason}, State}
            end
    end;
handle_manager_call(
    {apply, _, _}, _From, #{active_snapshot := #{operational := #{schema_version := 1}}} = State
) ->
    {reply, {error, audit_unavailable}, State};
handle_manager_call({apply, Expected, Document}, _From, State) ->
    {Reply, State1} = apply_change(Expected, Document, State),
    {reply, Reply, State1};
handle_manager_call({authenticate, Token}, _From, State) ->
    Reply =
        case management_ready(State) of
            true -> necto_credentials:authenticate(Token, management_authority(State));
            false -> {error, not_ready}
        end,
    {reply, Reply, State};
handle_manager_call({register_audit_permit, Permit}, {Owner, _Tag}, State) when is_map(Permit) ->
    AuditOwner = whereis(necto_audit),
    Now = erlang:monotonic_time(millisecond),
    Expiry = maps:get(deadline, Permit, Now),
    case
        is_pid(AuditOwner) andalso Owner =:= AuditOwner andalso
            maps:get(owner, Permit, undefined) =:= AuditOwner andalso
            valid_audit_permit(Permit) andalso Expiry > Now
    of
        true ->
            Permits = maps:filter(
                fun(_, Existing) ->
                    maps:get(expires, Existing, 0) > Now andalso
                        maps:get(owner, Existing, undefined) =:= AuditOwner
                end,
                maps:get(audit_permits, State, #{})
            ),
            PermitId = maps:get(operation_id, Permit),
            {reply, ok, State#{
                audit_permits => Permits#{PermitId => Permit#{expires => Expiry}}
            }};
        false ->
            {reply, {error, audit_unavailable}, State}
    end;
handle_manager_call({register_audit_permit, _}, _From, State) ->
    {reply, {error, audit_unavailable}, State};
handle_manager_call(
    {command_effect, OperationId, Token, Request, Actor}, _From, State
) when
    is_binary(Token),
    is_binary(OperationId),
    is_map(Actor),
    is_map_key(user_id, Actor),
    is_map_key(role, Actor)
->
    {Reply, State1} = consume_audit_permit(OperationId, Token, Request, Actor, State),
    {reply, Reply, State1};
handle_manager_call({command_effect, _, _, _, _}, _From, State) ->
    {reply, {error, audit_unavailable}, State};
handle_manager_call(management_users, _From, State) ->
    Reply =
        case management_ready(State) of
            true ->
                {ok, #{
                    version => maps:get(version, maps:get(active_snapshot, State)),
                    users => necto_credentials:view(management_authority(State))
                }};
            false ->
                {error, not_ready}
        end,
    {reply, Reply, State};
handle_manager_call(management_status, _From, #{committed := true, confirmed := false} = State) ->
    {reply, {error, starting}, State};
handle_manager_call(management_status, _From, State) ->
    Reply =
        case management_ready(State) of
            true ->
                {ok, #{
                    version => maps:get(version, maps:get(active_snapshot, State)),
                    provisioned => management_authority(State) =/= []
                }};
            false ->
                {error, not_ready}
        end,
    {reply, Reply, State};
handle_manager_call(
    {provision_administrator, _, _},
    _From,
    #{active_snapshot := #{operational := #{schema_version := 1}}} = State
) ->
    {reply, {error, audit_unavailable}, State};
handle_manager_call({provision_administrator, Expected, UserId}, _From, State) ->
    {Reply, State1} = provision_administrator_change(Expected, UserId, State),
    {reply, Reply, State1};
handle_manager_call(
    {update, _, _, _}, _From, #{active_snapshot := #{operational := #{schema_version := 1}}} = State
) ->
    {reply, {error, audit_unavailable}, State};
handle_manager_call({update, Expected, Operation, Actor}, _From, State) ->
    {Reply, State1} = management_update(Expected, Operation, Actor, State),
    {reply, Reply, State1};
handle_manager_call(history, _From, State) ->
    {reply, history_summary(State), State};
handle_manager_call({export, Version}, _From, State) ->
    {reply, export_version(Version, State), State};
handle_manager_call(
    {rollback, _, _}, _From, #{active_snapshot := #{operational := #{schema_version := 1}}} = State
) ->
    {reply, {error, audit_unavailable}, State};
handle_manager_call({rollback, Expected, Target}, _From, State) ->
    {Reply, State1} = rollback_change(Expected, Target, State),
    {reply, Reply, State1};
handle_manager_call(
    {rollback, _, _, _},
    _From,
    #{active_snapshot := #{operational := #{schema_version := 1}}} = State
) ->
    {reply, {error, audit_unavailable}, State};
handle_manager_call({rollback, Expected, Target, Actor}, _From, State) ->
    {Reply, State1} = management_rollback(Expected, Target, Actor, State),
    {reply, Reply, State1};
handle_manager_call(_Request, _From, State) ->
    {reply, {error, unsupported_request}, State}.

-doc "Reject unsupported asynchronous writes; all configuration changes must use serialized calls. Introduced in 0.1.0. Unreleased F10 addition.".
-spec handle_cast(term(), manager_state()) -> {noreply, manager_state()}.
handle_cast(_Request, State) ->
    necto_core_log:emit(<<"diameter.integration.error">>, #{reason => invalid_config_manager_call}),
    {noreply, State}.

-doc "Report unexpected manager messages through the bounded integration event. Introduced in 0.1.0. Unreleased F10 addition.".
-spec handle_info(term(), manager_state()) -> {noreply, manager_state()}.
handle_info(
    {retry_persistence, Token},
    #{retry_timer := {_Timer, Token}} = State
) ->
    State1 = State#{retry_timer => undefined},
    _ = hook(after_persist_failure, #{}),
    {noreply, retry_persistence(State1)};
handle_info({retry_persistence, _Token}, State) ->
    {noreply, State};
handle_info({'DOWN', Ref, process, Pid, _}, #{alarm_monitor := {Pid, Ref}} = State) ->
    {noreply, queue_active_sctp_alarms(State#{alarm_monitor => undefined})};
handle_info(_Message, State) ->
    necto_core_log:emit(<<"diameter.integration.error">>, #{
        reason => invalid_config_manager_message
    }),
    {noreply, State}.

-doc "Release manager-owned runtime resources during supervised termination. Introduced in 0.1.0. Unreleased F10 addition.".
-spec terminate(term(), manager_state()) -> ok.
terminate(_Reason, _State) ->
    _ = persistent_term:erase(?SNAPSHOT_KEY),
    ok.

-doc "Preserve the manager state across compatible code upgrades. Introduced in 0.1.0. Unreleased F10 addition.".
-spec code_change(term(), map(), term()) -> {ok, manager_state()} | {error, term()}.
code_change(OldVersion, #{state_version := 3} = State, Extra) ->
    code_change(
        OldVersion,
        maps:map(
            fun
                (bootstrap, Context) -> upgrade_diameter_file_context(Context);
                (store, Context) -> upgrade_diameter_file_context(Context);
                (_Key, Value) -> Value
            end,
            State#{state_version => 4}
        ),
        Extra
    );
code_change(OldVersion, #{state_version := 4} = State, Extra) ->
    code_change(OldVersion, State#{state_version => 5, offline_migration => none}, Extra);
code_change(_OldVersion, #{state_version := 5} = State, _Extra) ->
    Defaults = #{
        local_capacity_reference => undefined,
        local_high_watermark_percent => 80,
        local_clear_watermark_percent => 60,
        local_reduction_percent => 25,
        local_report_validity_seconds => 30
    },
    case maps:find(bootstrap, State) of
        {ok, Bootstrap} when is_map(Bootstrap) ->
            {ok, State#{state_version => 6, bootstrap => maps:merge(Defaults, Bootstrap)}};
        error ->
            {ok, State#{state_version => 6}};
        {ok, _} ->
            {error, invalid_bootstrap}
    end;
code_change(_OldVersion, #{state_version := 6} = State, _Extra) ->
    {ok, State};
code_change(OldVersion, #{state_version := 2} = State, Extra) ->
    code_change(
        OldVersion,
        maps:remove(
            recovery_source_version,
            State#{
                state_version => 3,
                audit_permits => maps:get(audit_permits, State, #{})
            }
        ),
        Extra
    );
code_change(_OldVersion, #{state_version := Version}, _Extra) ->
    {error, {unsupported_state_version, Version}};
code_change(OldVersion, State, Extra) ->
    code_change(OldVersion, State#{state_version => 2}, Extra).

upgrade_diameter_file_context(#{peers_file := Path} = Context) ->
    (maps:remove(peers_file, Context))#{diameter_file => Path};
upgrade_diameter_file_context(Context) when is_map(Context) ->
    Context.

manager_initial_state(
    #{bootstrap := Bootstrap, store := Store} = Options
) when is_map(Bootstrap), is_map(Store), not is_map_key(boot_snapshot, Options) ->
    startup_initial_state(Bootstrap, Store);
manager_initial_state(
    #{
        bootstrap := Bootstrap,
        store := Store,
        boot_snapshot := BootSnapshot,
        source := Source,
        known_versions := KnownVersions
    }
) when
    is_map(Bootstrap),
    is_map(Store),
    (BootSnapshot =:= undefined orelse is_map(BootSnapshot)),
    (Source =:= primary orelse Source =:= last_known_good orelse Source =:= seed),
    is_map(KnownVersions)
->
    case
        {
            BootSnapshot =:= undefined orelse valid_previous(BootSnapshot),
            valid_version_contents(KnownVersions)
        }
    of
        {true, true} ->
            BootVersion =
                case BootSnapshot of
                    #{version := Version} -> Version;
                    undefined -> 0
                end,
            case snapshot_content_digest(BootSnapshot) of
                {ok, undefined} ->
                    manager_state(
                        BootVersion, Bootstrap, Store, BootSnapshot, Source, KnownVersions
                    );
                {ok, Digest} ->
                    case maps:find(BootVersion, KnownVersions) of
                        {ok, Digest} ->
                            manager_state(
                                BootVersion, Bootstrap, Store, BootSnapshot, Source, KnownVersions
                            );
                        error ->
                            manager_state(
                                BootVersion,
                                Bootstrap,
                                Store,
                                BootSnapshot,
                                Source,
                                KnownVersions#{BootVersion => Digest}
                            );
                        {ok, _OtherDigest} ->
                            {error, version_content_alias}
                    end;
                {error, _} ->
                    {error, invalid_boot_snapshot}
            end;
        {false, _} ->
            {error, invalid_boot_snapshot};
        {_, false} ->
            {error, invalid_recovery_context}
    end;
manager_initial_state(_) ->
    {error, missing_recovery_context}.

manager_state(BootVersion, Bootstrap, Store, BootSnapshot, Source, VersionContents) ->
    Pending =
        case maps:get(pending_temporaries, Store, []) of
            [] -> [];
            _ -> [temporary_cleanup]
        end,
    {ok, #{
        bootstrap => Bootstrap,
        store => Store,
        guard_pid => undefined,
        boot_snapshot => BootSnapshot,
        source => Source,
        high_water_version => lists:max([BootVersion, 0 | maps:keys(VersionContents)]),
        active_snapshot => undefined,
        persisted_version => undefined,
        pending => Pending,
        publication_pending => undefined,
        pending_reasons => #{},
        startup_action => none,
        startup_document => undefined,
        committed => false,
        confirmed => false,
        startup_confirmation_retry => false,
        history => [],
        phase => terminal,
        outcome => undefined,
        active_change => undefined,
        retry_timer => undefined,
        alarm_monitor => undefined,
        alarm_pending => #{},
        audit_permits => #{},
        version_contents => VersionContents,
        last_known_good_contents => []
    }}.

startup_initial_state(Bootstrap, Store) ->
    Context = startup_context(Bootstrap, Store),
    case known_stored_versions(Store) of
        {ok, Known, Recovery} ->
            startup_initial_state(Bootstrap, Store, Context, Known, Recovery);
        {error, _} = Error ->
            Error
    end.

startup_context(Bootstrap, Store) ->
    case maps:find(bootstrap_environment, Store) of
        {ok, Environment} ->
            #{bootstrap_environment => Environment};
        error ->
            #{
                primary_identity => maps:get(origin_host, Bootstrap),
                application_modules => maps:get(application_modules, Bootstrap)
            }
    end.

startup_initial_state(Bootstrap, Store, Context, Known, Recovery) ->
    Result =
        case opendsc_config_store:load_primary(Store) of
            {ok, Primary, History} ->
                startup_from_primary(Bootstrap, Store, Context, Primary, History, Recovery);
            {error, PrimaryError} ->
                case opendsc_config_store:load_seed(Store) of
                    {ok, Seed} ->
                        case
                            {
                                map_size(maps:get(version_identities, Store)),
                                maps:get(lkg_identity, Store)
                            }
                        of
                            {0, missing} ->
                                startup_from_seed(Bootstrap, Store, Context, Seed, Known, Recovery);
                            _ ->
                                case Recovery of
                                    {ok, _} ->
                                        startup_from_recovery(
                                            Bootstrap,
                                            Store,
                                            Context,
                                            #{reason => existing_configuration_state},
                                            Recovery
                                        );
                                    {error, _} ->
                                        {error, #{reason => existing_configuration_state}}
                                end
                        end;
                    {error, _SeedError} ->
                        startup_from_recovery(Bootstrap, Store, Context, PrimaryError, Recovery)
                end
        end,
    case Result of
        {ok, State} ->
            case merge_version_contents(Known, maps:get(version_contents, State)) of
                {ok, AllKnown} ->
                    {ok, State#{
                        version_contents => AllKnown,
                        last_known_good_contents => recovery_contents(Recovery),
                        high_water_version => lists:max([
                            maps:get(high_water_version, State) | maps:keys(AllKnown)
                        ])
                    }};
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end.

known_stored_versions(Store) ->
    Recovery = opendsc_config_store:load_last_known_good(Store),
    RecoveryVersions =
        case Recovery of
            {ok, RecoveryDocument} ->
                version_contents([RecoveryDocument]);
            {error, _} ->
                #{}
        end,
    case
        lists:foldl(
            fun
                (Version, {ok, Known}) ->
                    case opendsc_config_store:load_version(Store, Version) of
                        {ok, Document} ->
                            merge_version_contents(Known, version_contents([Document]));
                        {error, _} ->
                            necto_core_log:emit(<<"config.snapshot_invalid">>, #{
                                reason => invalid_history_version
                            }),
                            {ok, Known}
                    end;
                (_, {error, _} = Error) ->
                    Error
            end,
            {ok, RecoveryVersions},
            maps:keys(maps:get(version_identities, Store))
        )
    of
        {ok, Known} -> {ok, Known, Recovery};
        {error, _} = Error -> Error
    end.

recovery_contents({ok, Document}) ->
    [document_identity(Document)];
recovery_contents({error, _}) ->
    [].

document_identity(Document) ->
    {maps:get(<<"version">>, Document), maps:get(<<"sha256">>, Document)}.

merge_version_contents(Left, Right) ->
    maps:fold(
        fun
            (Version, Digest, {ok, Known}) ->
                case maps:find(Version, Known) of
                    {ok, Digest} -> {ok, Known};
                    {ok, _Other} -> {error, version_content_alias};
                    error -> {ok, Known#{Version => Digest}}
                end;
            (_, _, {error, _} = Error) ->
                Error
        end,
        {ok, Left},
        Right
    ).

startup_from_primary(Bootstrap, Store, Context, Primary, History, Recovery) ->
    case startup_document(Primary, Context, stored, Bootstrap) of
        {ok, Operational, Effective} ->
            Version = maps:get(<<"version">>, Primary),
            case prepare_startup_snapshot(Version, Operational, Effective) of
                {ok, Snapshot} ->
                    PrimaryVersions = version_contents([Primary | History]),
                    {ok, State0} = manager_state(
                        Version, Effective, Store, Snapshot, primary, PrimaryVersions
                    ),
                    State1 = record_startup_publication_obligations(State0, History),
                    {ok, State1#{
                        startup_action => promote_lkg,
                        startup_document => maps:remove(<<"history">>, Primary),
                        history => History
                    }};
                {error, Reason} ->
                    startup_from_recovery(Bootstrap, Store, Context, Reason, Recovery)
            end;
        {error, Reason} ->
            startup_from_recovery(Bootstrap, Store, Context, Reason, Recovery)
    end.

record_startup_publication_obligations(State, History) ->
    Store0 = maps:get(store, State),
    VersionsPending =
        map_size(maps:get(pending_versions, Store0, #{})) > 0 orelse
            maps:get(pending_versions_directory_uncertain, Store0, false),
    PrimaryPending = maps:get(pending_primary_uncertain, Store0, false),
    ActiveVersion = maps:get(<<"version">>, hd(History)),
    Retained = maps:from_list([{maps:get(<<"version">>, Document), true} || Document <- History]),
    %% Newer unreferenced files can be staged orphans rather than failed retention.
    Obsolete = lists:any(
        fun(Version) -> Version < ActiveVersion andalso not maps:is_key(Version, Retained) end,
        maps:keys(maps:get(version_identities, Store0))
    ),
    Store = Store0#{
        pending_cleanup => maps:get(pending_cleanup, Store0, false) orelse Obsolete,
        pending_cleanup_uncertain =>
            maps:get(pending_cleanup_uncertain, Store0, false) orelse
            (Obsolete andalso VersionsPending)
    },
    State1 = State#{store => Store},
    case {VersionsPending, PrimaryPending, Obsolete} of
        {false, false, false} ->
            State1;
        _ ->
            Reason =
                case {VersionsPending, PrimaryPending} of
                    {true, _} -> #{publication_stage => history, durability => unknown};
                    {false, true} -> #{publication_stage => primary, durability => unknown};
                    {false, false} -> #{publication_stage => cleanup}
                end,
            State2 = record_publication_failure(State1, Reason),
            State2#{pending => add_pending(primary, maps:get(pending, State2))}
    end.

startup_from_seed(Bootstrap, Store, Context, Seed, Known, Recovery) ->
    case startup_document(Seed, Context, seed, Bootstrap) of
        {ok, Operational, Effective} ->
            Version = lists:max([0 | maps:keys(Known)]) + 1,
            Prepared = prepare_startup_snapshot(Version, Operational, Effective),
            case Prepared of
                {ok, Snapshot} ->
                    case opendsc_config_store:document(Version, Operational) of
                        {ok, Document} ->
                            {ok, State0} = manager_state(
                                Version,
                                Effective,
                                Store,
                                Snapshot,
                                seed,
                                version_contents([Document])
                            ),
                            {ok, State0#{
                                startup_action => seed,
                                startup_document => Document,
                                history => [Document]
                            }};
                        {error, Reason} ->
                            {error, Reason}
                    end;
                {error, Reason} ->
                    startup_from_recovery(Bootstrap, Store, Context, Reason, Recovery)
            end;
        {error, Reason} ->
            startup_from_recovery(Bootstrap, Store, Context, Reason, Recovery)
    end.

startup_from_recovery(Bootstrap, Store, Context, PrimaryError, Recovery) ->
    case Recovery of
        {ok, Document} ->
            case startup_document(Document, Context, stored, Bootstrap) of
                {ok, Operational, Effective} ->
                    SourceVersion = maps:get(<<"version">>, Document),
                    Version = SourceVersion,
                    Prepared = prepare_startup_snapshot(Version, Operational, Effective),
                    case Prepared of
                        {ok, Snapshot} ->
                            {ok, State0} = manager_state(
                                Version,
                                Effective,
                                Store,
                                Snapshot,
                                last_known_good,
                                version_contents([Document])
                            ),
                            {ok, State0#{
                                startup_action => none,
                                startup_document => Document,
                                history => [Document]
                            }};
                        {error, Reason} ->
                            {error, Reason}
                    end;
                {error, Reason} ->
                    {error, {invalid_last_known_good, Reason}}
            end;
        {error, RecoveryError} ->
            {error, {no_valid_configuration_source, PrimaryError, RecoveryError}}
    end.

startup_resource_fallback(State) ->
    Bootstrap = maps:get(bootstrap, State),
    Store = maps:get(store, State),
    Context = startup_context(Bootstrap, Store),
    case known_stored_versions(Store) of
        {ok, Known, Recovery} ->
            case
                startup_from_recovery(
                    Bootstrap, Store, Context, #{reason => startup_resource_unavailable}, Recovery
                )
            of
                {ok, Fallback0} ->
                    case merge_version_contents(Known, maps:get(version_contents, Fallback0)) of
                        {ok, AllKnown} ->
                            {ok, Fallback0#{
                                guard_pid => maps:get(guard_pid, State),
                                version_contents => AllKnown,
                                last_known_good_contents => recovery_contents(Recovery),
                                high_water_version => lists:max([
                                    maps:get(high_water_version, State)
                                    | maps:keys(AllKnown)
                                ])
                            }};
                        {error, _} = Error ->
                            Error
                    end;
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end.

prepare_startup_snapshot(Version, Operational, Bootstrap) ->
    case prepare_snapshot(Version, Operational, Bootstrap, undefined) of
        {ok, Snapshot} ->
            case opendsc_service:check_transport_availability(maps:get(peers, Operational)) of
                ok -> {ok, Snapshot};
                {error, Reason} -> {error, #{reason => Reason}}
            end;
        {error, _} = Error ->
            Error
    end.

startup_document(Document, #{bootstrap_environment := Environment}, Source, _Bootstrap) ->
    case
        opendsc_config_schema:bootstrap_global(
            Environment, maps:get(<<"global">>, Document, undefined)
        )
    of
        {ok, Effective} ->
            Context = Effective#{primary_identity => maps:get(origin_host, Effective)},
            case decode_startup_document(Document, Context, Source) of
                {ok, Operational, _Metadata} -> {ok, Operational, Effective};
                {error, _} = Error -> Error
            end;
        {error, _} = Error ->
            Error
    end;
startup_document(Document, Context, Source, Bootstrap) ->
    case decode_startup_document(Document, Context, Source) of
        {ok, Operational, _Metadata} ->
            case opendsc_config_schema:effective_config(Bootstrap, Operational) of
                {ok, Effective} -> {ok, Operational, Effective};
                {error, _} = Error -> Error
            end;
        {error, _} = Error ->
            Error
    end.

decode_startup_document(Document, Context, Source) ->
    case opendsc_config_schema:decode(Document, Context#{source => Source}) of
        {ok, Operational, Metadata} -> {ok, Operational, Metadata};
        {error, Reason} -> {error, Reason}
    end.

version_contents(Documents) ->
    maps:from_list([
        {maps:get(<<"version">>, Document), maps:get(<<"sha256">>, Document)}
     || Document <- Documents
    ]).

runtime_config_reply(State, Snapshot) ->
    {ok, Bootstrap} = opendsc_config_schema:effective_config(
        maps:get(bootstrap, State), maps:get(operational, Snapshot)
    ),
    Operational = maps:remove(management_users, maps:get(operational, Snapshot)),
    Config = Bootstrap#{
        routes => maps:get(routes, Operational),
        default_route => maps:get(default_route, Operational, undefined),
        diameter_timer_sets => maps:get(diameter_timer_sets, Operational, #{})
    },
    {ok, Config, Operational, maps:get(peer_revisions, Snapshot)}.

confirm_boot(State) ->
    case persistence_guard_available(State) of
        ok -> confirm_boot_with_guard(State);
        {error, Reason} -> {error, {guard_activation_failed, Reason}, State}
    end.

confirm_boot_with_guard(State) ->
    Snapshot = maps:get(active_snapshot, State),
    Version = maps:get(version, Snapshot),
    case persist_startup(State, Version) of
        {ok, State1, PrimaryPersisted} ->
            case report_startup_state(State1, Version) of
                ok ->
                    case guard_activate(Version, PrimaryPersisted, State1) of
                        ok ->
                            PersistedVersion =
                                case PrimaryPersisted of
                                    true -> Version;
                                    false -> undefined
                                end,
                            State2 = State1#{
                                confirmed => true,
                                startup_confirmation_retry => false,
                                persisted_version => PersistedVersion
                            },
                            {ok, State2, #{
                                version => Version,
                                persisted =>
                                    PrimaryPersisted andalso maps:get(pending, State2) =:= []
                            }};
                        {error, Reason} ->
                            {error, {guard_activation_failed, Reason}, State1#{
                                startup_confirmation_retry => false
                            }}
                    end;
                {error, Reason} ->
                    {error, {startup_alarm_failed, Reason},
                        schedule_retry(State1#{startup_confirmation_retry => true})}
            end;
        {error, Reason, State1} ->
            {error, Reason, schedule_retry(State1#{startup_confirmation_retry => true})}
    end.

persist_startup(#{startup_action := none} = State, Version) ->
    Pending = maps:get(pending, State),
    PrimaryPersisted =
        maps:get(persisted_version, State, undefined) =:= Version orelse
            (maps:get(source, State) =:= primary andalso not lists:member(primary, Pending)),
    case Pending of
        [] ->
            {ok, State, PrimaryPersisted};
        _ ->
            pending_persistence(State, Version, Pending, persistence_failed, PrimaryPersisted)
    end;
persist_startup(#{startup_action := promote_lkg} = State, Version) ->
    Store = maps:get(store, State),
    Document = maps:get(startup_document, State),
    Result = opendsc_config_store:promote(Store, Document),
    ok = ensure_persistence_guard(State),
    case Result of
        {ok, Store1} ->
            State1 = reconcile_temporary_pending(
                record_recovery_promotion(State#{store => Store1}, Document, ok)
            ),
            Pending = lists:delete(last_known_good, maps:get(pending, State1)),
            State2 = State1#{startup_action => none, pending => Pending},
            PrimaryPersisted =
                maps:get(source, State2) =:= primary andalso not lists:member(primary, Pending),
            case Pending of
                [] ->
                    {ok, State2, PrimaryPersisted};
                _ ->
                    pending_persistence(
                        State2, Version, Pending, persistence_failed, PrimaryPersisted
                    )
            end;
        {error, Reason, Store1} ->
            State1 = reconcile_temporary_pending(
                record_recovery_promotion(State#{store => Store1}, Document, {error, Reason})
            ),
            Pending = add_pending(last_known_good, maps:get(pending, State1)),
            PrimaryPersisted =
                maps:get(source, State1) =:= primary andalso not lists:member(primary, Pending),
            pending_persistence(
                State1#{startup_action => none},
                Version,
                Pending,
                Reason,
                PrimaryPersisted
            )
    end;
persist_startup(#{startup_action := seed} = State, Version) ->
    Store = maps:get(store, State),
    Document = maps:get(startup_document, State),
    History = maps:get(history, State, [Document]),
    PublishResult = opendsc_config_store:publish(Store, Document, History),
    ok = ensure_persistence_guard(State),
    {Store1, PrimaryResult} =
        case PublishResult of
            {ok, PublishedStore} -> {PublishedStore, ok};
            {error, PrimaryReason, PrimaryStore} -> {PrimaryStore, {error, PrimaryReason}}
        end,
    PromoteResult = opendsc_config_store:promote(Store1, Document),
    ok = ensure_persistence_guard(State),
    {Store2, RecoveryResult} =
        case PromoteResult of
            {ok, RecoveryStore} -> {RecoveryStore, ok};
            {error, RecoveryReason, RecoveryStore} -> {RecoveryStore, {error, RecoveryReason}}
        end,
    State1 = reconcile_temporary_pending(
        record_recovery_promotion(State#{store => Store2}, Document, RecoveryResult)
    ),
    State2 =
        case PrimaryResult of
            ok -> clear_publication_failure(State1);
            {error, PrimaryFailure} -> record_publication_failure(State1, PrimaryFailure)
        end,
    PrimaryPersisted = PrimaryResult =:= ok,
    Pending =
        [
            Obligation
         || {Obligation, Result} <- [
                {primary, PrimaryResult},
                {last_known_good, RecoveryResult}
            ],
            Result =/= ok
        ] ++ maps:get(pending, State1),
    case PrimaryResult of
        ok -> emit_configuration(<<"config.persisted">>, #{version => Version}, State2);
        {error, _} -> ok
    end,
    case Pending of
        [] ->
            {ok,
                State2#{
                    startup_action => none,
                    pending => [],
                    persisted_version => Version
                },
                true};
        _ ->
            pending_persistence(
                State2#{startup_action => none},
                Version,
                Pending,
                persistence_failed,
                PrimaryPersisted
            )
    end.

record_recovery_promotion(State, Document, ok) ->
    State#{
        last_known_good_contents => [document_identity(Document)],
        pending_reasons => maps:remove(last_known_good, maps:get(pending_reasons, State, #{}))
    };
record_recovery_promotion(State, Document, {error, Reason}) ->
    Reasons = maps:get(pending_reasons, State, #{}),
    State1 = State#{pending_reasons => Reasons#{last_known_good => persistence_reason(Reason)}},
    case Reason of
        #{durability := unknown} ->
            Candidates = maps:get(last_known_good_contents, State1),
            State1#{
                last_known_good_contents => lists:usort([document_identity(Document) | Candidates])
            };
        _ ->
            State1
    end.

pending_persistence(State, Version, Pending, Reason, PrimaryPersisted) ->
    emit_configuration(
        <<"config.persistence_failed">>,
        #{
            version => Version,
            reason => persistence_failed,
            pending => true
        },
        State
    ),
    PersistedVersion =
        case PrimaryPersisted of
            true -> Version;
            false -> maps:get(persisted_version, State, undefined)
        end,
    case
        necto_alarm:raise(
            configuration_persistence_failed,
            {node, node()},
            major,
            #{reason => persistence_failed}
        )
    of
        ok ->
            AlarmPending = maps:remove(
                configuration_persistence_failed, maps:get(alarm_pending, State)
            ),
            {ok,
                schedule_retry(State#{
                    pending => Pending,
                    persisted_version => PersistedVersion,
                    alarm_pending => AlarmPending
                }), PrimaryPersisted};
        {error, AlarmReason} ->
            {error, {persistence_alarm_failed, AlarmReason, Reason},
                schedule_retry(State#{
                    pending => Pending,
                    persisted_version => PersistedVersion
                })}
    end.

reconcile_temporary_pending(State) ->
    Pending = maps:get(pending, State),
    case maps:get(pending_temporaries, maps:get(store, State), []) of
        [] ->
            State#{pending => lists:delete(temporary_cleanup, Pending)};
        _ ->
            case lists:member(temporary_cleanup, Pending) of
                true -> State;
                false -> State#{pending => Pending ++ [temporary_cleanup]}
            end
    end.

add_pending(Item, Pending) ->
    case lists:member(Item, Pending) of
        true -> Pending;
        false -> [Item | Pending]
    end.

schedule_retry(#{retry_timer := undefined} = State) ->
    Delay = maps:get(config_persist_retry_ms, maps:get(bootstrap, State), 5000),
    Token = make_ref(),
    Timer = erlang:send_after(Delay, self(), {retry_persistence, Token}),
    State#{retry_timer => {Timer, Token}};
schedule_retry(State) ->
    State.

retry_persistence(#{outcome := restoration_failed}) ->
    exit(restoration_failed);
retry_persistence(State) ->
    ok = ensure_persistence_guard(State),
    retry_persistence_guarded(State).

retry_persistence_guarded(State) ->
    case process_info(self(), message_queue_len) of
        {message_queue_len, QueueLength} when QueueLength > 0 ->
            schedule_retry(State);
        _ ->
            State1 = retry_alarm_actions(State),
            ok = ensure_persistence_guard(State1),
            {State2, BlockedKind} = retry_temporary_cleanup(State1),
            ok = ensure_persistence_guard(State2),
            State3 =
                case {lists:member(primary, maps:get(pending, State2)), BlockedKind} of
                    {true, Kind} when Kind =/= primary, Kind =/= version ->
                        retry_primary(State2);
                    _ ->
                        State2
                end,
            ok = ensure_persistence_guard(State3),
            State4 =
                case BlockedKind of
                    lkg -> State3;
                    _ -> retry_recovery_promotion(State3)
                end,
            ok = ensure_persistence_guard(State4),
            retry_startup_confirmation(State4)
    end.

retry_temporary_cleanup(State) ->
    case lists:member(temporary_cleanup, maps:get(pending, State)) of
        false ->
            {State, none};
        true ->
            Result = opendsc_config_store:cleanup(maps:get(store, State)),
            ok = ensure_persistence_guard(State),
            case Result of
                {ok, Store} ->
                    State1 = reconcile_temporary_pending(State#{store => Store}),
                    {clear_persistence_alarm_if_complete(State1), none};
                {error, Reason, Store} ->
                    State1 = reconcile_temporary_pending(State#{store => Store}),
                    Version = maps:get(version, maps:get(active_snapshot, State1)),
                    State2 =
                        case
                            pending_persistence(
                                State1,
                                Version,
                                maps:get(pending, State1),
                                persistence_failed,
                                false
                            )
                        of
                            {ok, Updated, _} ->
                                Updated;
                            {error, _, Updated} ->
                                alarm_delivery_failed(
                                    Updated, configuration_persistence_failed, raise
                                )
                        end,
                    {State2, maps:get(temporary_kind, Reason)}
            end
    end.

retry_startup_confirmation(#{startup_confirmation_retry := true} = State) ->
    case confirm_boot(State) of
        {ok, State1, _Result} ->
            State1;
        {error, {startup_alarm_failed, _}, State1} ->
            State1;
        {error, {persistence_alarm_failed, _, _}, State1} ->
            State1;
        {error, _Reason, State1} ->
            necto_core_log:emit(<<"diameter.integration.error">>, #{
                reason => startup_confirmation_failed
            }),
            State1#{startup_confirmation_retry => false}
    end;
retry_startup_confirmation(State) ->
    State.

retry_primary(State) ->
    Version = maps:get(version, maps:get(active_snapshot, State)),
    [Document | _] = maps:get(history, State),
    Result = opendsc_config_store:publish(
        maps:get(store, State), Document, maps:get(history, State)
    ),
    ok = ensure_persistence_guard(State),
    case Result of
        {ok, Store} ->
            State1 = reconcile_temporary_pending(State#{store => Store}),
            {_Persisted, Updated} = persisted_runtime(State1, Version),
            notify_guard_persisted(Updated, Version);
        {error, Reason, Store} ->
            State1 = reconcile_temporary_pending(State#{store => Store}),
            persistence_pending(State1, Version, Reason)
    end.

retry_recovery_promotion(State) ->
    case
        {lists:member(last_known_good, maps:get(pending, State)), maps:get(startup_document, State)}
    of
        {true, Document} when is_map(Document) ->
            Store = maps:get(store, State),
            Result = opendsc_config_store:promote(Store, Document),
            ok = ensure_persistence_guard(State),
            case Result of
                {ok, Store1} ->
                    State1 = reconcile_temporary_pending(State#{store => Store1}),
                    Pending = lists:delete(last_known_good, maps:get(pending, State1)),
                    State2 = record_recovery_promotion(
                        State1#{pending => Pending}, Document, ok
                    ),
                    clear_persistence_alarm_if_complete(State2);
                {error, Reason, Store1} ->
                    State1 = reconcile_temporary_pending(
                        record_recovery_promotion(
                            State#{store => Store1}, Document, {error, Reason}
                        )
                    ),
                    case
                        pending_persistence(
                            State1,
                            maps:get(version, maps:get(active_snapshot, State)),
                            maps:get(pending, State1),
                            persistence_failed,
                            false
                        )
                    of
                        {ok, State2, _} ->
                            State2;
                        {error, _Failure, State2} ->
                            alarm_delivery_failed(State2, configuration_persistence_failed, raise)
                    end
            end;
        _ ->
            State
    end.

clear_persistence_alarm_if_complete(#{pending := []} = State) ->
    State1 = request_alarm(State, configuration_persistence_failed, clear),
    clear_recovery_alarm_if_repaired(State1);
clear_persistence_alarm_if_complete(State) ->
    State.

clear_recovery_alarm_if_repaired(
    #{
        source := last_known_good,
        persisted_version := Version,
        active_snapshot := #{version := Version}
    } = State
) when is_integer(Version) ->
    request_alarm(State#{source => primary}, configuration_last_known_good, clear);
clear_recovery_alarm_if_repaired(State) ->
    State.

report_startup_state(#{source := last_known_good} = State, Version) ->
    emit_configuration(
        <<"config.loaded_last_known_good">>,
        #{
            version => Version,
            reason => primary_unusable
        },
        State
    ),
    necto_alarm:raise(
        configuration_last_known_good,
        {node, node()},
        major,
        #{reason => primary_unusable}
    );
report_startup_state(#{source := Source, pending := Pending}, _Version) when
    (Source =:= primary orelse Source =:= seed), Pending =:= []
->
    case
        necto_alarm:clear(
            configuration_last_known_good, {node, node()}
        )
    of
        ok -> necto_alarm:clear(configuration_persistence_failed, {node, node()});
        {error, _} = Error -> Error
    end;
report_startup_state(#{source := Source}, _Version) when
    Source =:= primary orelse Source =:= seed
->
    necto_alarm:clear(configuration_last_known_good, {node, node()});
report_startup_state(_State, _Version) ->
    ok.

valid_version_contents(VersionContents) ->
    lists:all(
        fun({Version, Digest}) -> is_positive_version(Version) andalso valid_digest(Digest) end,
        maps:to_list(VersionContents)
    ).

valid_digest(Digest) when is_binary(Digest), byte_size(Digest) =:= 64 ->
    lists:all(
        fun(Character) ->
            (Character >= $0 andalso Character =< $9) orelse
                (Character >= $a andalso Character =< $f)
        end,
        binary_to_list(Digest)
    );
valid_digest(_) ->
    false.

snapshot_content_digest(undefined) ->
    {ok, undefined};
snapshot_content_digest(#{version := Version, operational := Operational}) ->
    case opendsc_config_store:document(Version, Operational) of
        {ok, Document} -> {ok, maps:get(<<"sha256">>, Document)};
        {error, _} = Error -> Error
    end;
snapshot_content_digest(_) ->
    {error, invalid_snapshot}.

manager_status(#{active_snapshot := Snapshot} = State) ->
    Pending = pending_status(State),
    Reasons = maps:get(pending_reasons, State, #{}),
    (maps:with(
        [phase, outcome, source, high_water_version, persisted_version],
        State
    ))#{
        active_version => maps:get(version, Snapshot),
        pending => Pending,
        pending_reasons => maps:from_list([
            {Obligation, status_pending_reason(Obligation, State, Reasons)}
         || Obligation <- Pending
        ])
    }.

pending_status(#{pending := Pending, store := Store} = State) ->
    Items = lists:flatmap(
        fun
            (primary) ->
                Stage = maps:get(publication_pending, State, primary),
                Publication =
                    case Stage of
                        history -> [history, primary];
                        cleanup -> [cleanup];
                        _ -> [primary]
                    end,
                case maps:get(pending_cleanup, Store, false) andalso Stage =/= cleanup of
                    true -> Publication ++ [cleanup];
                    false -> Publication
                end;
            (temporary_cleanup) ->
                [cleanup];
            (Other) ->
                [Other]
        end,
        Pending
    ),
    lists:reverse(
        lists:foldl(
            fun(Item, Acc) ->
                case lists:member(Item, Acc) of
                    true -> Acc;
                    false -> [Item | Acc]
                end
            end,
            [],
            Items
        )
    ).

status_pending_reason(cleanup, #{store := Store}, Reasons) ->
    Temporaries = maps:get(pending_temporaries, Store, []),
    Uncertain =
        maps:get(pending_cleanup_uncertain, Store, false) orelse
            lists:any(fun(Entry) -> maps:get(uncertain, Entry, false) end, Temporaries),
    case {Uncertain, maps:get(pending_cleanup, Store, false), Temporaries} of
        {true, _, _} -> durability_unknown;
        {false, true, _} -> storage_failed;
        {false, false, [_ | _]} -> storage_failed;
        {false, false, []} -> maps:get(cleanup, Reasons, reason_unavailable)
    end;
status_pending_reason(Obligation, _State, Reasons) ->
    maps:get(Obligation, Reasons, reason_unavailable).

publication_stage(#{publication_stage := Stage}) when
    Stage =:= history; Stage =:= primary; Stage =:= cleanup
->
    Stage.

persistence_reason(#{durability := unknown}) -> durability_unknown;
persistence_reason(_) -> storage_failed.

record_publication_failure(State, Reason) ->
    Stage = publication_stage(Reason),
    Existing = maps:without([history, primary], maps:get(pending_reasons, State, #{})),
    Store = maps:get(store, State),
    WithoutCleanup =
        case maps:get(pending_cleanup, Store, false) of
            true ->
                CleanupReason =
                    case maps:get(pending_cleanup_uncertain, Store, false) of
                        true -> durability_unknown;
                        false -> storage_failed
                    end,
                Existing#{cleanup => CleanupReason};
            false ->
                maps:remove(cleanup, Existing)
        end,
    Code = persistence_reason(Reason),
    Reasons =
        case Stage of
            history ->
                PrimaryReason =
                    case maps:get(pending_primary_uncertain, Store, false) of
                        true -> durability_unknown;
                        false -> blocked_by_history
                    end,
                WithoutCleanup#{history => Code, primary => PrimaryReason};
            primary ->
                WithoutCleanup#{primary => Code};
            cleanup ->
                WithoutCleanup#{cleanup => Code}
        end,
    State#{publication_pending => Stage, pending_reasons => Reasons}.

clear_publication_failure(State) ->
    State#{
        publication_pending => undefined,
        pending_reasons => maps:without(
            [history, primary, cleanup], maps:get(pending_reasons, State, #{})
        )
    }.

is_positive_version(Version) ->
    is_integer(Version) andalso Version > 0.

status_summary(State) when is_map(State) ->
    maps:filter(
        fun(Key, Value) -> safe_status_value(Key, Value) end,
        maps:with(
            [
                active_version,
                persisted_version,
                high_water_version,
                phase,
                outcome,
                source
            ],
            State
        )
    );
status_summary(_) ->
    redacted.

safe_status_value(active_version, Value) ->
    is_integer(Value) andalso Value > 0;
safe_status_value(persisted_version, Value) ->
    is_integer(Value) andalso Value > 0;
safe_status_value(high_water_version, Value) ->
    is_integer(Value) andalso Value >= 0;
safe_status_value(phase, Value) ->
    lists:member(Value, [
        queued, validating, preparing, warming, compensating, committing, persisting, terminal
    ]);
safe_status_value(outcome, Value) ->
    lists:member(Value, [
        rejected, rolled_back, applied_persisted, applied_not_persisted, restoration_failed
    ]);
safe_status_value(source, Value) ->
    lists:member(Value, [primary, last_known_good, seed]);
safe_status_value(_, _) ->
    false.

publish_snapshot(Snapshot, State) ->
    case {whereis(opendsc_registry), maps:get(guard_pid, State)} of
        {undefined, undefined} ->
            case whereis(opendsc_service) of
                undefined -> put_snapshot(Snapshot);
                _ -> {error, registry_unavailable}
            end;
        {undefined, _} ->
            {error, registry_unavailable};
        {Registry, _} ->
            Token = make_ref(),
            Version = maps:get(version, Snapshot),
            case opendsc_registry:begin_doic_publication(Token, Version) of
                ok ->
                    _ = hook({before_doic_publication, Version}, #{}),
                    case whereis(opendsc_registry) of
                        Registry ->
                            ok = put_snapshot(Snapshot),
                            case whereis(opendsc_registry) of
                                Registry -> opendsc_registry:end_doic_publication(Token, Version);
                                _ -> {error, registry_replaced}
                            end;
                        _ ->
                            {error, registry_replaced}
                    end;
                {error, _} = Error ->
                    Error
            end
    end.

put_snapshot(Snapshot) ->
    ok = persistent_term:put(?SNAPSHOT_KEY, public_snapshot(Snapshot)),
    case whereis(opendsc_registry) of
        undefined ->
            ok;
        Registry ->
            Registry ! configuration_published,
            ok
    end.

public_snapshot(#{operational := Operational} = Snapshot) ->
    Snapshot#{operational => maps:remove(management_users, Operational)}.

guard_available(#{guard_pid := undefined}) ->
    ok;
guard_available(#{guard_pid := Pid}) ->
    case whereis(necto_config_guard) of
        Pid -> ok;
        _ -> {error, guard_unavailable}
    end.

persistence_guard_available(#{guard_pid := undefined}) ->
    ok;
persistence_guard_available(State) ->
    case guard_available(State) of
        ok ->
            try necto_config_guard:status() of
                #{fenced := false} -> guard_available(State);
                _ -> {error, guard_unavailable}
            catch
                exit:{_, {gen_server, call, _}} -> {error, guard_unavailable}
            end;
        {error, _} = Error ->
            Error
    end.

ensure_persistence_guard(State) ->
    case persistence_guard_available(State) of
        ok -> ok;
        {error, _} -> guard_persistence_failed()
    end.

guard_action(#{guard_pid := undefined}, _Action) ->
    ok;
guard_action(State, Action) ->
    case guard_available(State) of
        ok -> Action();
        {error, _} = Error -> Error
    end.

guard_acknowledgement(State, Action) ->
    try guard_action(State, Action) of
        ok -> guard_available(State);
        {error, _} = Error -> Error
    catch
        exit:{_, {gen_server, call, _}} -> {error, guard_unavailable}
    end.

guard_activate(Version, Persisted, State) ->
    guard_with_budget(
        State,
        opendsc_service:shutdown_budget(effective_bootstrap(State)),
        fun() -> necto_config_guard:activate(Version, Persisted) end
    ).

guard_with_budget(State, Budget, Action) ->
    guard_acknowledgement(State, fun() ->
        case necto_config_guard:set_budget(Budget) of
            ok -> Action();
            {error, _} = Error -> Error
        end
    end).

guard_arm(ChangeId, State) ->
    Deadline = erlang:monotonic_time(millisecond) + ?HOT_APPLY_DEADLINE_MS,
    guard_arm(ChangeId, Deadline, State).

guard_arm(ChangeId, Deadline, State) ->
    guard_arm(
        ChangeId, Deadline, opendsc_service:shutdown_budget(effective_bootstrap(State)), State
    ).

guard_arm(ChangeId, Deadline, Budget, State) ->
    guard_with_budget(State, Budget, fun() ->
        case necto_config_guard:arm(ChangeId, Deadline) of
            ok ->
                ok;
            {error, _} = Error ->
                case
                    necto_config_guard:set_budget(
                        opendsc_service:shutdown_budget(effective_bootstrap(State))
                    )
                of
                    ok -> Error;
                    {error, _} = RestoreError -> RestoreError
                end
        end
    end).

guard_fail_closed(ChangeId, Reason, State) ->
    case guard_action(State, fun() -> necto_config_guard:fail_closed(ChangeId, Reason) end) of
        ok -> ok;
        {error, _} -> exit(guard_fail_closed_failed)
    end.

%% Release builds have no hook, so its error branches are unreachable there.
-dialyzer({no_match, [finish_warm/4, run_forward/5, run_inverse/3]}).
-ifdef(TEST).
-doc "Test-build-only: install a hook called at warm pipeline points; a hook may block or return {error, Reason} after an action. Introduced in 0.1.0. Unreleased F10 addition.".
-spec test_hook(undefined | fun((term(), map()) -> continue | {error, term()} | term())) -> ok.
test_hook(undefined) ->
    opendsc_test_hook:clear(?TEST_HOOK_KEY);
test_hook(Hook) when is_function(Hook, 2) ->
    opendsc_test_hook:install(?TEST_HOOK_KEY, Hook).

-doc "Test-build-only: exercise service recreation failures through the existing owned fault controller. Introduced in 0.1.0.".
test_service_start(Service) ->
    hook(before_service_start, #{service => Service}).

hook(Event, Context) ->
    case opendsc_test_hook:dispatch(?TEST_HOOK_KEY, [Event, Context]) of
        undefined -> continue;
        Result -> Result
    end.
-else.
hook(_Event, _Context) -> continue.
-endif.

guard_complete(ChangeId, Version, Persisted, State) ->
    guard_with_budget(
        State,
        opendsc_service:shutdown_budget(effective_bootstrap(State)),
        fun() -> necto_config_guard:complete(ChangeId, Version, Persisted) end
    ).

settle_guard(ChangeId, Version, Persisted, Phase, State) ->
    case guard_complete(ChangeId, Version, Persisted, State) of
        ok ->
            ok;
        {error, _} ->
            emit_configuration(
                <<"config.apply_failed">>,
                #{
                    version => Version,
                    phase => Phase,
                    reason => guard_completion_failed,
                    outcome => restoration_failed
                },
                State
            ),
            exit(guard_completion_failed)
    end.

notify_guard_persisted(#{confirmed := true} = State, Version) ->
    case guard_acknowledgement(State, fun() -> necto_config_guard:persisted(Version) end) of
        ok ->
            State;
        {error, _} ->
            guard_persistence_failed()
    end;
notify_guard_persisted(State, _Version) ->
    State.

-spec guard_persistence_failed() -> no_return().
guard_persistence_failed() ->
    necto_core_log:emit(<<"diameter.integration.error">>, #{reason => guard_persistence_failed}),
    exit(guard_persistence_failed).

apply_change(_Expected, _Document, #{confirmed := false} = State) ->
    {{error, not_ready}, State};
apply_change(_Expected, _Document, #{outcome := restoration_failed} = State) ->
    {{error, not_ready}, State};
apply_change(Expected, Document, State) ->
    Active = maps:get(active_snapshot, State),
    ActiveVersion = maps:get(version, Active),
    case is_positive_version(Expected) of
        false ->
            reject(State, validating, [#{field => expected_version, reason => invalid_field}]);
        true when Expected =/= ActiveVersion ->
            log_rejection(State, validating, [
                #{field => expected_version, reason => stale_version}
            ]),
            {{error, {version_conflict, ActiveVersion}}, State#{
                phase => terminal, outcome => rejected
            }};
        true ->
            decode_candidate(Document, State)
    end.

management_ready(#{confirmed := true} = State) ->
    maps:get(outcome, State) =/= restoration_failed;
management_ready(_) ->
    false.

management_authority(State) ->
    maps:get(management_users, maps:get(operational, maps:get(active_snapshot, State)), []).

valid_audit_permit(Permit) ->
    is_map(Permit) andalso
        is_binary(maps:get(operation_id, Permit, undefined)) andalso
        is_binary(maps:get(request_digest, Permit, undefined)) andalso
        is_binary(maps:get(actor_id, Permit, undefined)) andalso
        is_atom(maps:get(actor_role, Permit, undefined)) andalso
        is_binary(maps:get(action, Permit, undefined)) andalso
        is_positive_version(maps:get(expected_version, Permit, undefined)) andalso
        is_integer(maps:get(deadline, Permit, undefined)) andalso
        is_pid(maps:get(owner, Permit, undefined)).

consume_audit_permit(OperationId, Token, Request, Actor, State) ->
    Permits = maps:get(audit_permits, State, #{}),
    case maps:find(OperationId, Permits) of
        {ok, Permit} ->
            RequestDigest = binary:encode_hex(
                crypto:hash(sha256, term_to_binary(Request, [deterministic]))
            ),
            Valid =
                valid_audit_permit(Permit) andalso
                    maps:get(operation_id, Permit) =:= OperationId andalso
                    maps:get(owner, Permit) =:= whereis(necto_audit) andalso
                    maps:get(request_digest, Permit) =:= RequestDigest andalso
                    maps:get(actor_id, Permit) =:= maps:get(user_id, Actor) andalso
                    maps:get(actor_role, Permit) =:= maps:get(role, Actor) andalso
                    erlang:monotonic_time(millisecond) =< maps:get(expires, Permit),
            case
                {
                    Valid,
                    necto_credentials:authenticate(Token, management_authority(State)),
                    permit_request_matches(Request, Permit)
                }
            of
                {true, {ok, Actor}, true} ->
                    State1 = State#{audit_permits => maps:remove(OperationId, Permits)},
                    execute_permitted_command(Permit, Request, Actor, State1);
                {true, _, _} ->
                    {{error, authorization_denied}, State};
                _ ->
                    {{error, audit_unavailable}, State}
            end;
        error ->
            {{error, audit_unavailable}, State}
    end.

permit_request_matches({apply, Expected, _Document}, Permit) when is_map(Permit) ->
    maps:get(action, Permit) =:= <<"replaceConfiguration">> andalso
        maps:get(expected_version, Permit) =:= Expected;
permit_request_matches({update, Expected, {audit, Action, Operation}}, Permit) when
    is_map(Permit)
->
    case command_audit_action(Action, Operation) of
        {ok, Name} ->
            maps:get(action, Permit) =:= Name andalso
                maps:get(expected_version, Permit) =:= Expected;
        error ->
            false
    end;
permit_request_matches({update, Expected, Operation}, Permit) when is_map(Permit) ->
    case command_update_action(Operation) of
        {ok, Action} ->
            maps:get(action, Permit) =:= Action andalso
                maps:get(expected_version, Permit) =:= Expected;
        error ->
            false
    end;
permit_request_matches({rollback, Expected, _Target}, Permit) when is_map(Permit) ->
    maps:get(action, Permit) =:= <<"rollbackConfiguration">> andalso
        maps:get(expected_version, Permit) =:= Expected;
permit_request_matches({migrate_globals, Expected, _Options}, Permit) when is_map(Permit) ->
    maps:get(action, Permit) =:= <<"migrateDiameterGlobals">> andalso
        maps:get(expected_version, Permit) =:= Expected;
permit_request_matches({reset_configuration, Expected, _Options}, Permit) when is_map(Permit) ->
    maps:get(action, Permit) =:= <<"resetConfiguration">> andalso
        maps:get(expected_version, Permit) =:= Expected;
permit_request_matches(_, _) ->
    false.

execute_permitted_command(Permit, Request, Actor, #{offline_migration := Plan} = State) when
    is_map(Plan)
->
    Expected = maps:get(source_version, Plan),
    Options = maps:get(options, Plan),
    case {Request, maps:get(expected_version, Permit), maps:get(role, Actor)} of
        {{migrate_globals, Expected, Options}, Expected, administrator} when
            not is_map_key(fresh_reset, Options)
        ->
            {opendsc_config_migration:execute(Plan), State};
        {
            {reset_configuration, Expected, #{fresh_reset := true} = Options},
            Expected,
            administrator
        } ->
            {opendsc_config_migration:execute(Plan), State};
        _ ->
            {{error, authorization_denied}, State}
    end;
execute_permitted_command(Permit, Request, Actor, State) ->
    Expected = maps:get(expected_version, Permit),
    case Request of
        {apply, Expected, Document} ->
            case necto_credentials:actor(Actor, management_authority(State)) of
                {ok, #{role := administrator}} -> apply_change(Expected, Document, State);
                _ -> {{error, authorization_denied}, State}
            end;
        {update, Expected, {audit, _Action, Operation}} ->
            management_update(Expected, Operation, Actor, State);
        {update, Expected, Operation} ->
            management_update(Expected, Operation, Actor, State);
        {rollback, Expected, Target} ->
            management_rollback(Expected, Target, Actor, State);
        _ ->
            {{error, invalid_request}, State}
    end.

authenticated_actor(Token) ->
    authenticate(Token, 5000).

active_version() ->
    case snapshot() of
        {ok, #{version := Version}} -> Version;
        _ -> null
    end.

-doc """
Build the allowlisted audit target and action for a typed command after the
caller has authenticated. It grants no mutation authority.
Introduced in 0.1.0.
""".
-spec command_context(term(), necto_credentials:actor()) ->
    {ok, map(), binary(), tuple()} | {error, invalid_request}.
command_context({migrate_globals, Expected, Options}, Actor) when
    is_integer(Expected), Expected > 0, is_map(Options)
->
    {ok,
        #{
            actor_id => maps:get(user_id, Actor),
            actor_role => maps:get(role, Actor),
            operation => <<"migrateDiameterGlobals">>,
            version => Expected
        },
        <<"configuration">>, {migrate_globals, Expected}};
command_context({reset_configuration, Expected, Options}, Actor) when
    is_integer(Expected), Expected > 0, is_map(Options)
->
    {ok,
        #{
            actor_id => maps:get(user_id, Actor),
            actor_role => maps:get(role, Actor),
            operation => <<"resetConfiguration">>,
            version => Expected
        },
        <<"configuration">>, {reset_configuration, Expected}};
command_context({apply, Expected, _Document}, Actor) ->
    {ok,
        #{
            actor_id => maps:get(user_id, Actor),
            actor_role => maps:get(role, Actor),
            operation => <<"replaceConfiguration">>,
            version => Expected
        },
        <<"configuration">>, {apply, Expected}};
command_context({update, Expected, {audit, Action, Operation}} = Request, Actor) ->
    case command_audit_action(Action, Operation) of
        {ok, OperationName} ->
            {ok,
                #{
                    actor_id => maps:get(user_id, Actor),
                    actor_role => maps:get(role, Actor),
                    operation => OperationName,
                    version => Expected
                },
                <<"configuration">>, Request};
        error ->
            {error, invalid_request}
    end;
command_context({update, Expected, Operation}, Actor) ->
    case command_update_action(Operation) of
        {ok, OperationName} ->
            {ok,
                #{
                    actor_id => maps:get(user_id, Actor),
                    actor_role => maps:get(role, Actor),
                    operation => OperationName,
                    version => Expected
                },
                <<"configuration">>, {update, Expected, Operation}};
        error ->
            {error, invalid_request}
    end;
command_context({rollback, Expected, Target}, Actor) ->
    TargetText =
        case is_integer(Target) of
            true -> iolist_to_binary(io_lib:format("configuration:~B", [Target]));
            false -> <<"configuration">>
        end,
    {ok,
        #{
            actor_id => maps:get(user_id, Actor),
            actor_role => maps:get(role, Actor),
            operation => <<"rollbackConfiguration">>,
            version => Expected
        },
        TargetText, {rollback, Expected, Target}};
command_context(_, _Actor) ->
    {error, invalid_request}.

command_update_action({update_peer, _, _} = Operation) ->
    command_audit_action(update_peer, Operation);
command_update_action({remove_default_route, _} = Operation) ->
    command_audit_action(remove_default_route, Operation);
command_update_action({set_peer_enabled, _, _}) ->
    {ok, <<"setPeerAdministrativeState">>};
command_update_action({create_token, _, _}) ->
    {ok, <<"createToken">>};
command_update_action({rotate_token, _}) ->
    {ok, <<"rotateToken">>};
command_update_action({revoke_token, _}) ->
    {ok, <<"revokeToken">>};
command_update_action({set_role, _, _}) ->
    {ok, <<"changeUserRole">>};
command_update_action({set_enabled, _, _}) ->
    {ok, <<"changeUserEnabled">>};
command_update_action({replace, _}) ->
    {ok, <<"replaceConfiguration">>};
command_update_action(_) ->
    error.

command_audit_action(add_peer, {replace, Fields}) when is_map(Fields) ->
    case maps:is_key(<<"peers">>, Fields) of
        true -> {ok, <<"addPeer">>};
        false -> error
    end;
command_audit_action(replace_peers, {replace, Fields}) when is_map(Fields) ->
    case maps:keys(Fields) of
        [<<"peers">>] -> {ok, <<"replacePeers">>};
        _ -> error
    end;
command_audit_action(clear_peers, {replace, #{<<"peers">> := []} = Fields}) when
    map_size(Fields) =:= 1
->
    {ok, <<"clearPeers">>};
command_audit_action(remove_peer, {replace, Fields}) when is_map(Fields) ->
    case maps:is_key(<<"peers">>, Fields) of
        true -> {ok, <<"removePeer">>};
        false -> error
    end;
command_audit_action(remove_peer, {remove_peer, PeerId}) when is_binary(PeerId) ->
    {ok, <<"removePeer">>};
command_audit_action(update_peer, {update_peer, PeerId, Fields}) when
    is_binary(PeerId), is_map(Fields)
->
    case peer_update_fields(Fields) of
        true -> {ok, <<"updatePeer">>};
        false -> error
    end;
command_audit_action(replace_peer_configuration, {replace_peer, PeerId, Peer}) when
    is_binary(PeerId), is_map(Peer)
->
    {ok, <<"replacePeerConfiguration">>};
command_audit_action(create_peer_configuration, {create_peer, PeerId, Peer}) when
    is_binary(PeerId), is_map(Peer)
->
    {ok, <<"createPeerConfiguration">>};
command_audit_action(patch_peer_configuration, {patch_peer, PeerId, Fields}) when
    is_binary(PeerId), is_map(Fields)
->
    {ok, <<"patchPeerConfiguration">>};
command_audit_action(patch_peers, {patch_peers, Fields}) when is_map(Fields) ->
    {ok, <<"patchPeers">>};
command_audit_action(replace_configuration, {replace_configuration, Fields}) when is_map(Fields) ->
    {ok, <<"replaceConfiguration">>};
command_audit_action(apply_configuration, {replace_configuration, Fields}) when is_map(Fields) ->
    {ok, <<"applyConfiguration">>};
command_audit_action(patch_configuration, {patch_configuration, Fields}) when is_map(Fields) ->
    {ok, <<"patchConfiguration">>};
command_audit_action(
    replace_global_configuration, {replace, #{<<"global">> := Global} = Fields}
) when
    map_size(Fields) =:= 1, is_map(Global)
->
    {ok, <<"replaceGlobalConfiguration">>};
command_audit_action(
    patch_global_configuration, {patch_configuration, #{<<"global">> := Global} = Fields}
) when
    map_size(Fields) =:= 1, is_map(Global)
->
    {ok, <<"patchGlobalConfiguration">>};
command_audit_action(remove_default_route, {remove_default_route, Fields}) when is_map(Fields) ->
    case
        maps:is_key(<<"routes">>, Fields) andalso
            maps:keys(Fields) -- [<<"routes">>] =:= []
    of
        true -> {ok, <<"replaceRoutes">>};
        false -> error
    end;
command_audit_action(replace_routes, {replace, Fields}) when is_map(Fields) ->
    case maps:is_key(<<"routes">>, Fields) orelse maps:is_key(<<"default_route">>, Fields) of
        true -> {ok, <<"replaceRoutes">>};
        false -> error
    end;
command_audit_action(add_route, {add_route, Route}) when is_map(Route) ->
    {ok, <<"addRoute">>};
command_audit_action(update_route, {update_route, Id, Route}) when
    is_binary(Id), is_map(Route)
->
    {ok, <<"updateRoute">>};
command_audit_action(remove_route, {remove_route, Id}) when is_binary(Id) ->
    {ok, <<"removeRoute">>};
command_audit_action(migrate_route_ids, migrate_route_ids) ->
    {ok, <<"migrateRouteIds">>};
command_audit_action(add_partner, {add_item, partners, Item}) when is_map(Item) ->
    {ok, <<"addScreeningPartner">>};
command_audit_action(update_partner, {update_item, partners, Id, Item}) when
    is_binary(Id), is_map(Item)
->
    {ok, <<"updateScreeningPartner">>};
command_audit_action(update_partner, {patch_item, partners, Id, Fields}) when
    is_binary(Id), is_map(Fields)
->
    {ok, <<"updateScreeningPartner">>};
command_audit_action(remove_partner, {remove_item, partners, Id}) when is_binary(Id) ->
    {ok, <<"removeScreeningPartner">>};
command_audit_action(replace_partners, {replace, #{<<"partners">> := _} = Fields}) when
    map_size(Fields) =:= 1
->
    {ok, <<"replaceScreeningPartners">>};
command_audit_action(clear_partners, {replace, #{<<"partners">> := []} = Fields}) when
    map_size(Fields) =:= 1
->
    {ok, <<"clearScreeningPartners">>};
command_audit_action(add_backend, {add_item, backends, Item}) when is_map(Item) ->
    {ok, <<"addBackendBinding">>};
command_audit_action(update_backend, {update_item, backends, Id, Item}) when
    is_binary(Id), is_map(Item)
->
    {ok, <<"updateBackendBinding">>};
command_audit_action(patch_backend, {patch_item, backends, Id, Fields}) when
    is_binary(Id), is_map(Fields)
->
    {ok, <<"patchBackendBinding">>};
command_audit_action(remove_backend, {remove_item, backends, Id}) when is_binary(Id) ->
    {ok, <<"removeBackendBinding">>};
command_audit_action(add_role, {add_role, Role}) when is_map(Role) ->
    {ok, <<"addScreeningRole">>};
command_audit_action(update_role, {update_role, Realm, Application, Role}) when
    is_binary(Realm), is_binary(Application), is_binary(Role)
->
    {ok, <<"updateScreeningRole">>};
command_audit_action(update_role, {patch_role, Realm, Application, Fields}) when
    is_binary(Realm), is_binary(Application), is_map(Fields)
->
    {ok, <<"updateScreeningRole">>};
command_audit_action(remove_role, {remove_role, Realm, Application}) when
    is_binary(Realm), is_binary(Application)
->
    {ok, <<"removeScreeningRole">>};
command_audit_action(replace_roles, {replace, #{<<"roles">> := _} = Fields}) when
    map_size(Fields) =:= 1
->
    {ok, <<"replaceScreeningRoles">>};
command_audit_action(clear_roles, {replace, #{<<"roles">> := []} = Fields}) when
    map_size(Fields) =:= 1
->
    {ok, <<"clearScreeningRoles">>};
command_audit_action(clear_routes, {remove_default_route, #{<<"routes">> := []} = Fields}) when
    map_size(Fields) =:= 1
->
    {ok, <<"clearRoutes">>};
command_audit_action(clear_screening_policies, {replace, Fields}) when
    Fields =:= #{<<"partners">> => [], <<"roles">> => []}
->
    {ok, <<"clearScreeningPolicies">>};
command_audit_action(clear_backend_bindings, {replace, #{<<"backends">> := []} = Fields}) when
    map_size(Fields) =:= 1
->
    {ok, <<"clearBackendBindings">>};
command_audit_action(replace_screening_policies, {replace, Fields}) when is_map(Fields) ->
    case maps:is_key(<<"partners">>, Fields) orelse maps:is_key(<<"roles">>, Fields) of
        true -> {ok, <<"replaceScreeningPolicies">>};
        false -> error
    end;
command_audit_action(replace_topology_hiding_policies, {replace, Fields}) when is_map(Fields) ->
    case maps:keys(Fields) =:= [<<"topology_hiding">>] of
        true -> {ok, <<"replaceTopologyHidingPolicies">>};
        false -> error
    end;
command_audit_action(patch_topology_hiding_settings, {patch_topology_settings, Fields}) when
    is_map(Fields)
->
    {ok, <<"patchTopologyHidingSettings">>};
command_audit_action(add_topology_hiding_peer, {add_topology_peer, Fields}) when is_map(Fields) ->
    {ok, <<"addTopologyHidingPeer">>};
command_audit_action(patch_topology_hiding_peer, {patch_topology_peer, Id, Fields}) when
    is_binary(Id), is_map(Fields)
->
    {ok, <<"patchTopologyHidingPeer">>};
command_audit_action(remove_topology_hiding_peer, {remove_topology_peer, Id}) when is_binary(Id) ->
    {ok, <<"removeTopologyHidingPeer">>};
command_audit_action(replace_backend_bindings, {replace, Fields}) when is_map(Fields) ->
    case maps:is_key(<<"backends">>, Fields) of
        true -> {ok, <<"replaceBackendBindings">>};
        false -> error
    end;
command_audit_action(_, _) ->
    error.

peer_update_fields(Fields) when is_map(Fields), map_size(Fields) > 0 ->
    Allowed = [
        <<"diameter_host">>,
        <<"diameter_realm">>,
        <<"local_identity">>,
        <<"direction">>,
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
    maps:keys(Fields) -- Allowed =:= [];
peer_update_fields(_) ->
    false.

audited_denial(Actor, Source, {error, Denial}) ->
    {ActorId, ActorRole} =
        case Actor of
            #{user_id := AuthenticatedId, role := AuthenticatedRole} ->
                {AuthenticatedId, AuthenticatedRole};
            undefined ->
                {null, null}
        end,
    Context = #{
        actor_id => ActorId,
        actor_role => ActorRole,
        operation => unknown_operation,
        target => <<"configuration">>,
        source => Source,
        version => active_version()
    },
    Reply = necto_audit:execute(
        Context,
        fun() -> {{error, Denial}, denied, active_version()} end,
        5000
    ),
    case Reply of
        {audited, Original, Id} ->
            {audited, Original, Id};
        {error, #{reason := uncertain, operation_id := Id}} ->
            {error, #{reason => uncertain, operation_id => Id}};
        {error, _} = AuditError ->
            AuditError
    end.

valid_command_source(Source) when byte_size(Source) > 0, byte_size(Source) =< 4096 ->
    lists:all(
        fun(Character) -> Character >= 32 andalso Character =/= 127 end, binary_to_list(Source)
    );
valid_command_source(_) ->
    false.

unwrap_audited_command({audited, Original, Id}) ->
    case Original of
        {ok, Result} -> {ok, Result#{operation_id => Id}};
        {error, Reason} -> {error, #{reason => Reason, operation_id => Id}}
    end;
unwrap_audited_command({error, #{operation_id := Id, reason := Reason}}) ->
    {error, #{reason => Reason, operation_id => Id}};
unwrap_audited_command(Error) ->
    Error.

-doc """
Execute the fixed typed-command manager operation with the audit owner's
operation identifier. An active manager permit is still required.
Introduced in 0.1.0.
""".
-spec audit_effect(binary(), term(), necto_credentials:actor(), binary()) -> tuple().
audit_effect(Token, Request, Actor, OperationId) ->
    Reply = manager_call({command_effect, OperationId, Token, Request, Actor}),
    case Reply of
        {ok, Result} ->
            {{ok, Result}, success, maps:get(version, Result, active_version())};
        {error, #{outcome := uncertain}} ->
            {{error, #{outcome => uncertain}}, uncertain, active_version()};
        {error, #{outcome := restoration_failed}} ->
            {{error, #{outcome => restoration_failed}}, uncertain, active_version()};
        {error, #{reasons := _} = Rejection} ->
            {{error, Rejection}, failed, active_version()};
        {error, authorization_denied} ->
            {{error, authorization_denied}, denied, active_version()};
        {error, audit_unavailable} ->
            {{error, audit_unavailable}, failed, active_version()};
        {error, Reason} ->
            {{error, Reason}, failed, active_version()};
        _ ->
            {{error, uncertain}, uncertain, active_version()}
    end.

provision_administrator_change(Expected, UserId, State) ->
    case management_ready(State) of
        false ->
            {{error, not_ready}, State};
        true ->
            case management_authority(State) of
                [] -> management_mutation(Expected, {create_token, UserId, administrator}, State);
                _ -> {{error, already_provisioned}, State}
            end
    end.

management_update(Expected, Operation, Actor, State) ->
    case management_ready(State) of
        false ->
            {{error, not_ready}, State};
        true ->
            case necto_credentials:actor(Actor, management_authority(State)) of
                {ok, #{role := administrator}} -> management_mutation(Expected, Operation, State);
                _ -> {{error, authorization_denied}, State}
            end
    end.

management_mutation(Expected, Operation, State) ->
    Active = maps:get(active_snapshot, State),
    case is_positive_version(Expected) andalso Expected =:= maps:get(version, Active) of
        false ->
            apply_change(Expected, #{}, State);
        true ->
            Operational = maps:get(operational, Active),
            case management_candidate_for(Operation, Operational, maps:get(bootstrap, State)) of
                {ok, Document, Delivery} ->
                    case apply_change(Expected, Document, State) of
                        {{ok, Result}, State1} -> {{ok, maps:merge(Result, Delivery)}, State1};
                        {Error, State1} -> {Error, State1}
                    end;
                {error, {peer, Reason}} ->
                    reject(State, validating, [#{field => peer, reason => Reason}]);
                {error, {route, Reason}} ->
                    reject(State, validating, [#{field => routes, reason => Reason}]);
                {error, {collection, Field, Reason}} ->
                    reject(State, validating, [#{field => Field, reason => Reason}]);
                {error, Reason} ->
                    reject(State, validating, [#{field => management_users, reason => Reason}])
            end
    end.

management_candidate_for({add_role, Role}, Operational, Bootstrap) when is_map(Role) ->
    case
        role_key(
            maps:get(<<"realm">>, Role, undefined),
            maps:get(<<"application_id">>, Role, undefined),
            Bootstrap
        )
    of
        {ok, {Realm, ApplicationId}} ->
            {ok, Document, _} = management_candidate({add_role, Role}, Operational),
            {ok, Document, #{role_realm => Realm, role_application_id => ApplicationId}};
        {error, _} ->
            {error, {collection, roles, invalid_identity}}
    end;
management_candidate_for({patch_role, Realm, Application, Fields}, Operational, Bootstrap) when
    is_map(Fields)
->
    case maps:keys(Fields) -- [<<"role">>] of
        [] -> role_candidate(patch, Realm, Application, Fields, Operational, Bootstrap);
        _ -> {error, {collection, roles, invalid_fields}}
    end;
management_candidate_for({update_role, Realm, Application, Role}, Operational, Bootstrap) ->
    role_candidate(update, Realm, Application, Role, Operational, Bootstrap);
management_candidate_for({remove_role, Realm, Application}, Operational, Bootstrap) ->
    role_candidate(remove, Realm, Application, undefined, Operational, Bootstrap);
management_candidate_for({patch_topology_peer, Id, Fields}, Operational, Bootstrap) when
    is_map(Fields)
->
    case opendsc_config_schema:normalize_topology_patch(peer, Fields, Bootstrap) of
        {ok, Normalized} ->
            management_candidate({patch_topology_peer, Id, Normalized}, Operational);
        {error, _} ->
            {error, {collection, topology_hiding, invalid_patch}}
    end;
management_candidate_for({patch_topology_settings, Fields}, Operational, Bootstrap) when
    is_map(Fields)
->
    case opendsc_config_schema:normalize_topology_patch(settings, Fields, Bootstrap) of
        {ok, Normalized} ->
            management_candidate({patch_topology_settings, Normalized}, Operational);
        {error, _} ->
            {error, {collection, topology_hiding, invalid_patch}}
    end;
management_candidate_for(Operation, Operational, _Bootstrap) ->
    management_candidate(Operation, Operational).

management_candidate({replace_configuration, Fields}, Operational) when is_map(Fields) ->
    operational_candidate(replace, Fields, Operational);
management_candidate({patch_topology_settings, Fields}, Operational) when is_map(Fields) ->
    case maps:keys(Fields) -- [<<"retention_days">>, <<"resolution_alarm">>] of
        [] ->
            Document = json:decode(opendsc_config_store:canonical_operational(Operational)),
            Topology = maps:get(<<"topology_hiding">>, Document),
            {ok, Document#{<<"topology_hiding">> => merge_patch(Topology, Fields)}, #{}};
        _ ->
            {error, {collection, topology_hiding, invalid_fields}}
    end;
management_candidate({add_topology_peer, Fields}, Operational) when is_map(Fields) ->
    case maps:get(<<"peer_id">>, Fields, undefined) of
        Id when is_binary(Id), byte_size(Id) > 0, byte_size(Id) =< 4096 ->
            topology_peer_candidate(add, Id, maps:remove(<<"peer_id">>, Fields), Operational);
        _ ->
            {error, {collection, topology_hiding, invalid_identity}}
    end;
management_candidate({patch_topology_peer, Id, Fields}, Operational) when
    is_binary(Id), is_map(Fields)
->
    case maps:get(<<"peer_id">>, Fields, Id) of
        Id -> topology_peer_candidate(patch, Id, maps:remove(<<"peer_id">>, Fields), Operational);
        _ -> {error, {collection, topology_hiding, immutable_identity}}
    end;
management_candidate({remove_topology_peer, Id}, Operational) when is_binary(Id) ->
    topology_peer_candidate(remove, Id, #{}, Operational);
management_candidate({patch_configuration, Fields}, Operational) when is_map(Fields) ->
    operational_candidate(patch, Fields, Operational);
management_candidate({patch_peers, Fields}, Operational) when is_map(Fields) ->
    case maps:keys(Fields) -- [<<"peers">>] of
        [] -> operational_candidate(patch, Fields, Operational);
        _ -> {error, {collection, peers, invalid_resource}}
    end;
management_candidate({create_peer, Id, Peer}, Operational) when is_binary(Id), is_map(Peer) ->
    Document = json:decode(opendsc_config_store:canonical_operational(Operational)),
    Peers = maps:get(<<"peers">>, Document),
    case
        {
            maps:get(<<"id">>, Peer, undefined),
            lists:any(fun(P) -> maps:get(<<"id">>, P) =:= Id end, Peers)
        }
    of
        {Id, false} ->
            case maps:get(<<"enabled">>, Peer, true) of
                false -> {ok, Document#{<<"peers">> => Peers ++ [Peer]}, #{}};
                _ -> {error, {peer, peer_not_disabled}}
            end;
        {Id, true} ->
            {error, {peer, duplicate_peer}};
        _ ->
            {error, {peer, invalid_id}}
    end;
management_candidate({patch_peer, Id, Fields}, Operational) when is_binary(Id), is_map(Fields) ->
    peer_change_candidate(patch, Id, Fields, Operational);
management_candidate({replace_peer, Id, Peer}, Operational) when is_binary(Id), is_map(Peer) ->
    case maps:get(<<"id">>, Peer, undefined) of
        Id -> peer_change_candidate(replace, Id, Peer, Operational);
        _ -> {error, {peer, invalid_id}}
    end;
management_candidate({remove_peer, Id}, Operational) when is_binary(Id) ->
    peer_change_candidate(remove, Id, #{}, Operational);
management_candidate({replace, Fields}, Operational) when is_map(Fields) ->
    Allowed = [
        <<"global">>,
        <<"peers">>,
        <<"routes">>,
        <<"default_route">>,
        <<"sctp_parameter_sets">>,
        <<"partners">>,
        <<"roles">>,
        <<"backends">>,
        <<"topology_hiding">>
    ],
    case map_size(Fields) > 0 andalso maps:keys(Fields) -- Allowed =:= [] of
        true ->
            Document = json:decode(opendsc_config_store:canonical_operational(Operational)),
            {ok, maps:merge(Document, Fields), #{}};
        false ->
            {error, invalid_resource}
    end;
management_candidate({add_role, Role}, Operational) when is_map(Role) ->
    Document = json:decode(opendsc_config_store:canonical_operational(Operational)),
    Roles = maps:get(<<"roles">>, Document),
    {ok, Document#{<<"roles">> => Roles ++ [Role]}, #{}};
management_candidate({add_route, Route}, Operational) when is_map(Route) ->
    Document = json:decode(opendsc_config_store:canonical_operational(Operational)),
    Routes = maps:get(<<"routes">>, Document),
    case maps:get(<<"id">>, Route, undefined) of
        Id when is_binary(Id), byte_size(Id) > 0 ->
            case lists:any(fun(R) -> maps:get(<<"id">>, R, undefined) =:= Id end, Routes) of
                true -> {error, {route, duplicate_id}};
                false -> {ok, Document#{<<"routes">> => Routes ++ [Route]}, #{}}
            end;
        _ ->
            {error, {route, invalid_id}}
    end;
management_candidate({update_route, Id, Route}, Operational) when
    is_binary(Id), is_map(Route)
->
    Document = json:decode(opendsc_config_store:canonical_operational(Operational)),
    Routes = maps:get(<<"routes">>, Document),
    case
        {
            maps:get(<<"id">>, Route, undefined),
            lists:any(fun(R) -> maps:get(<<"id">>, R, undefined) =:= Id end, Routes)
        }
    of
        {Id, true} ->
            Updated = [
                case maps:get(<<"id">>, R, undefined) of
                    Id -> Route;
                    _ -> R
                end
             || R <- Routes
            ],
            {ok, Document#{<<"routes">> => Updated}, #{}};
        {Id, false} ->
            {error, {route, unknown_route}};
        _ ->
            {error, {route, invalid_id}}
    end;
management_candidate({remove_route, Id}, Operational) when is_binary(Id) ->
    Document = json:decode(opendsc_config_store:canonical_operational(Operational)),
    Routes = maps:get(<<"routes">>, Document),
    case lists:any(fun(R) -> maps:get(<<"id">>, R, undefined) =:= Id end, Routes) of
        true ->
            {ok,
                Document#{
                    <<"routes">> => [R || R <- Routes, maps:get(<<"id">>, R, undefined) =/= Id]
                },
                #{}};
        false ->
            {error, {route, unknown_route}}
    end;
management_candidate(migrate_route_ids, Operational) ->
    Document = json:decode(opendsc_config_store:canonical_operational(Operational)),
    Routes = maps:get(<<"routes">>, Document),
    case migrate_route_ids(Routes) of
        {ok, Migrated} -> {ok, Document#{<<"routes">> => Migrated}, #{}};
        {error, _} = Error -> Error
    end;
management_candidate({add_item, Collection, Item}, Operational) when
    (Collection =:= partners orelse Collection =:= backends), is_map(Item)
->
    collection_candidate(add, Collection, undefined, Item, Operational);
management_candidate({update_item, Collection, Id, Item}, Operational) when
    (Collection =:= partners orelse Collection =:= backends), is_binary(Id), is_map(Item)
->
    collection_candidate(update, Collection, Id, Item, Operational);
management_candidate({patch_item, partners, Id, Fields}, Operational) when
    is_binary(Id), is_map(Fields)
->
    case maps:is_key(<<"id">>, Fields) of
        true -> {error, {collection, partners, invalid_id}};
        false -> collection_candidate(patch, partners, Id, Fields, Operational)
    end;
management_candidate({patch_item, backends, Id, Fields}, Operational) when
    is_binary(Id), is_map(Fields)
->
    Allowed = [
        <<"answer_timeout_ms">>,
        <<"duplicate_handling">>,
        <<"duplicate_window_ms">>,
        <<"application_duplicate_detection">>,
        <<"alarm_raise_count">>,
        <<"alarm_clear_count">>,
        <<"alarm_window_ms">>
    ],
    case map_size(Fields) > 0 andalso maps:keys(Fields) -- Allowed =:= [] of
        true -> collection_candidate(patch, backends, Id, Fields, Operational);
        false -> {error, {collection, backends, invalid_fields}}
    end;
management_candidate({remove_item, Collection, Id}, Operational) when
    (Collection =:= partners orelse Collection =:= backends), is_binary(Id)
->
    collection_candidate(remove, Collection, Id, undefined, Operational);
management_candidate({update_peer, PeerId, Fields}, Operational) when
    is_binary(PeerId), is_map(Fields)
->
    case peer_update_fields(Fields) of
        true ->
            Document = json:decode(opendsc_config_store:canonical_operational(Operational)),
            Peers = maps:get(<<"peers">>, Document),
            case lists:any(fun(Peer) -> maps:get(<<"id">>, Peer) =:= PeerId end, Peers) of
                true ->
                    NonNullFields = maps:filter(
                        fun(_Key, Value) -> Value =/= nil andalso Value =/= null end,
                        Fields
                    ),
                    ClearedFields = [
                        Key
                     || {Key, Value} <- maps:to_list(Fields),
                        Value =:= nil orelse Value =:= null
                    ],
                    UpdatedPeers = [
                        case maps:get(<<"id">>, Peer) of
                            PeerId ->
                                maps:merge(maps:without(ClearedFields, Peer), NonNullFields);
                            _ ->
                                Peer
                        end
                     || Peer <- Peers
                    ],
                    {ok, Document#{<<"peers">> => UpdatedPeers}, #{}};
                false ->
                    {error, {peer, unknown_peer}}
            end;
        false ->
            {error, invalid_resource}
    end;
management_candidate({remove_default_route, Fields}, Operational) when is_map(Fields) ->
    case
        maps:is_key(<<"routes">>, Fields) andalso
            maps:keys(Fields) -- [<<"routes">>] =:= []
    of
        true ->
            Document = json:decode(opendsc_config_store:canonical_operational(Operational)),
            WithoutDefault = maps:remove(<<"default_route">>, Document),
            {ok, maps:merge(WithoutDefault, Fields), #{}};
        false ->
            {error, invalid_resource}
    end;
management_candidate({set_peer_enabled, PeerId, Enabled}, Operational) when
    is_binary(PeerId), is_boolean(Enabled)
->
    Peers = maps:get(peers, Operational),
    case lists:any(fun(Peer) -> maps:get(id, Peer) =:= PeerId end, Peers) of
        true ->
            UpdatedPeers = [
                case maps:get(id, Peer) of
                    PeerId -> Peer#{enabled => Enabled};
                    _ -> Peer
                end
             || Peer <- Peers
            ],
            Candidate = json:decode(
                opendsc_config_store:canonical_operational(Operational#{peers => UpdatedPeers})
            ),
            {ok, Candidate, #{}};
        false ->
            {error, {peer, unknown_peer}}
    end;
management_candidate({set_peer_enabled, _, _}, _Operational) ->
    {error, {peer, invalid_type}};
management_candidate(Operation, Operational) ->
    case necto_credentials:mutate(Operation, maps:get(management_users, Operational, [])) of
        {ok, Users, Delivery} ->
            Candidate = Operational#{schema_version => 1, management_users => Users},
            {ok, json:decode(opendsc_config_store:canonical_operational(Candidate)), Delivery};
        {error, _} = Error ->
            Error
    end.

peer_change_candidate(Mode, Id, Fields, Operational) ->
    Document = json:decode(opendsc_config_store:canonical_operational(Operational)),
    Peers = maps:get(<<"peers">>, Document),
    case lists:search(fun(P) -> maps:get(<<"id">>, P) =:= Id end, Peers) of
        {value, Peer} ->
            Allowed =
                maps:get(<<"enabled">>, Peer, true) =:= false orelse
                    (Mode =:= patch andalso Fields =:= #{<<"enabled">> => false}),
            case Allowed of
                true -> peer_change_document(Mode, Id, Fields, Peer, Document, Peers);
                false -> {error, {peer, peer_not_disabled}}
            end;
        false ->
            {error, {peer, unknown_peer}}
    end.

peer_change_document(remove, Id, _Fields, _Peer, Document, Peers) ->
    Updated = [P || P <- Peers, maps:get(<<"id">>, P) =/= Id],
    {ok, Document#{<<"peers">> => Updated}, #{}};
peer_change_document(Mode, Id, Fields, Peer, Document, Peers) ->
    Candidate =
        case Mode of
            patch -> merge_patch(Peer, Fields);
            replace -> Fields
        end,
    case maps:get(<<"id">>, Candidate, undefined) of
        Id ->
            Updated = [
                case maps:get(<<"id">>, P) of
                    Id -> Candidate;
                    _ -> P
                end
             || P <- Peers
            ],
            {ok, Document#{<<"peers">> => Updated}, #{}};
        _ ->
            {error, {peer, invalid_id}}
    end.

operational_candidate(_Mode, #{<<"global">> := Null}, _Operational) when
    Null =:= null; Null =:= nil
->
    {error, {collection, global, missing_required}};
operational_candidate(Mode, Fields, Operational) ->
    Allowed = [
        <<"schema_version">>,
        <<"global">>,
        <<"peers">>,
        <<"routes">>,
        <<"default_route">>,
        <<"partners">>,
        <<"roles">>,
        <<"backends">>,
        <<"topology_hiding">>,
        <<"sctp_parameter_sets">>,
        <<"diameter_timer_sets">>
    ],
    case maps:keys(Fields) -- Allowed of
        [] ->
            Current = json:decode(opendsc_config_store:canonical_operational(Operational)),
            Public = maps:without([<<"management_users">>], Current),
            Candidate =
                case Mode of
                    replace -> Fields;
                    patch -> merge_patch(Public, Fields)
                end,
            {ok, maps:merge(Candidate, maps:with([<<"management_users">>], Current)), #{}};
        _ ->
            {error, {collection, document, invalid_resource}}
    end.

%% RFC 7396 section 2: objects merge recursively; arrays and scalars replace.
merge_patch(Target, Patch) when is_map(Patch) ->
    Object =
        case is_map(Target) of
            true -> Target;
            false -> #{}
        end,
    maps:fold(
        fun
            (Key, null, Acc) -> maps:remove(Key, Acc);
            (Key, nil, Acc) -> maps:remove(Key, Acc);
            (Key, Value, Acc) -> Acc#{Key => merge_patch(maps:get(Key, Acc, undefined), Value)}
        end,
        Object,
        Patch
    );
merge_patch(_Target, Patch) ->
    Patch.

topology_peer_candidate(Action, Id, Fields, Operational) ->
    Document = json:decode(opendsc_config_store:canonical_operational(Operational)),
    Topology = maps:get(<<"topology_hiding">>, Document),
    Partners = maps:get(<<"partners">>, Topology),
    case {Action, maps:find(Id, Partners)} of
        {add, {ok, _}} ->
            {error, {collection, topology_hiding, duplicate_id}};
        {Action, error} when Action =:= patch; Action =:= remove ->
            {error, {collection, topology_hiding, unknown_id}};
        _ ->
            Updated =
                case Action of
                    add -> Partners#{Id => Fields};
                    patch -> Partners#{Id => merge_patch(maps:get(Id, Partners), Fields)};
                    remove -> maps:remove(Id, Partners)
                end,
            {ok, Document#{<<"topology_hiding">> => Topology#{<<"partners">> => Updated}}, #{
                topology_peer_id => Id
            }}
    end.

management_topology_view(Query, #{bootstrap := Bootstrap, active_snapshot := Snapshot}) ->
    Topology = maps:get(topology_hiding, maps:get(operational, Snapshot)),
    Version = maps:get(version, Snapshot),
    Partners = maps:get(partners, Topology),
    case Query of
        settings ->
            {ok, #{version => Version, item => maps:remove(partners, Topology)}};
        {peer, Id} when is_binary(Id), byte_size(Id) > 0, byte_size(Id) =< 4096 ->
            case maps:find(Id, Partners) of
                {ok, Policy} ->
                    case topology_public_peers([{Id, Policy}], Bootstrap) of
                        {ok, [Item]} -> {ok, #{version => Version, item => Item}};
                        {error, _} -> {error, invalid_response}
                    end;
                error ->
                    {error, not_found}
            end;
        {peers, Limit, Cursor} when is_integer(Limit), Limit >= 1, Limit =< 100 ->
            Entries = lists:sort(maps:to_list(Partners)),
            case collection_page_offset(Cursor, Version, length(Entries)) of
                {ok, Offset} ->
                    Selected = lists:sublist(lists:nthtail(Offset, Entries), Limit),
                    Next = Offset + length(Selected),
                    NextOffset =
                        case Next < length(Entries) of
                            true -> Next;
                            false -> undefined
                        end,
                    case topology_public_peers(Selected, Bootstrap) of
                        {ok, Items} ->
                            {ok, #{
                                version => Version,
                                items => Items,
                                next_offset => NextOffset
                            }};
                        {error, _} ->
                            {error, invalid_response}
                    end;
                {error, _} = Error ->
                    Error
            end;
        _ ->
            {error, invalid_request}
    end.

topology_public_peers(Entries, Bootstrap) ->
    Json = json:decode(
        opendsc_config_store:canonical_operational(
            #{peers => [], routes => [], topology_hiding => #{partners => maps:from_list(Entries)}}
        )
    ),
    case opendsc_config_schema:present_names(Json, Bootstrap) of
        {ok, #{<<"topology_hiding">> := #{<<"partners">> := Partners}}} ->
            {ok, [
                Policy#{<<"peer_id">> => Id}
             || {Id, Policy} <- lists:sort(maps:to_list(Partners))
            ]};
        {error, _} = Error ->
            Error
    end.

management_routes_view(Limit, Cursor, #{bootstrap := Bootstrap, active_snapshot := Snapshot}) when
    is_integer(Limit), Limit >= 1, Limit =< 100
->
    Version = maps:get(version, Snapshot),
    Routes = maps:get(routes, maps:get(operational, Snapshot)),
    case collection_page_offset(Cursor, Version, length(Routes)) of
        {ok, Offset} ->
            Selected = lists:sublist(lists:nthtail(Offset, Routes), Limit),
            Next = Offset + length(Selected),
            NextOffset =
                case Next < length(Routes) of
                    true -> Next;
                    false -> undefined
                end,
            Operational = maps:get(operational, Snapshot),
            Fields = maps:with([default_route], Operational),
            case route_public_fields(Selected, Fields, Bootstrap) of
                {ok, #{<<"routes">> := Presented} = Public} ->
                    {ok, #{
                        version => Version,
                        items => Presented,
                        next_offset => NextOffset,
                        fields => maps:remove(<<"routes">>, Public)
                    }};
                {error, _} ->
                    {error, invalid_response}
            end;
        {error, _} = Error ->
            Error
    end;
management_routes_view(_, _, _) ->
    {error, invalid_request}.

collection_page_offset(undefined, _, _) ->
    {ok, 0};
collection_page_offset({Version, Offset}, Version, Length) when
    is_integer(Offset), Offset > 0, Offset < Length
->
    {ok, Offset};
collection_page_offset({Other, Offset}, Version, _) when
    is_integer(Other), Other > 0, Other =/= Version, is_integer(Offset), Offset > 0
->
    {error, {version_conflict, Version}};
collection_page_offset(_, _, _) ->
    {error, invalid_request}.

management_route_view(Id, #{bootstrap := Bootstrap, active_snapshot := Snapshot}) when
    is_binary(Id), byte_size(Id) > 0, byte_size(Id) =< 4096
->
    Routes = maps:get(routes, maps:get(operational, Snapshot)),
    case lists:search(fun(Route) -> maps:get(id, Route, undefined) =:= Id end, Routes) of
        {value, Route} ->
            case route_public_fields([Route], #{}, Bootstrap) of
                {ok, #{<<"routes">> := [Presented]}} ->
                    {ok, #{version => maps:get(version, Snapshot), route => Presented}};
                {error, _} ->
                    {error, invalid_response}
            end;
        false ->
            {error, not_found}
    end;
management_route_view(_, _) ->
    {error, invalid_request}.

route_public_fields(Routes, Fields, Bootstrap) ->
    Json = json:decode(
        opendsc_config_store:canonical_operational(Fields#{peers => [], routes => Routes})
    ),
    opendsc_config_schema:present_names(maps:remove(<<"peers">>, Json), Bootstrap).

management_collection_view(Collection, Limit, Cursor, #{
    bootstrap := Bootstrap, active_snapshot := Snapshot
}) when
    (Collection =:= partners orelse Collection =:= roles orelse Collection =:= backends),
    is_integer(Limit),
    Limit >= 1,
    Limit =< 100
->
    Version = maps:get(version, Snapshot),
    Items = maps:get(Collection, maps:get(operational, Snapshot)),
    case collection_page_offset(Cursor, Version, length(Items)) of
        {ok, Offset} ->
            Selected = lists:sublist(lists:nthtail(Offset, Items), Limit),
            Next = Offset + length(Selected),
            NextOffset =
                case Next < length(Items) of
                    true -> Next;
                    false -> undefined
                end,
            case collection_public_items(Collection, Selected, Bootstrap) of
                {ok, Presented} ->
                    {ok, #{version => Version, items => Presented, next_offset => NextOffset}};
                {error, _} ->
                    {error, invalid_response}
            end;
        {error, _} = Error ->
            Error
    end;
management_collection_view(_, _, _, _) ->
    {error, invalid_request}.

management_partner_view(Id, State) when
    is_binary(Id), byte_size(Id) > 0, byte_size(Id) =< 4096
->
    management_collection_item(partners, Id, State);
management_partner_view(_, _) ->
    {error, invalid_request}.

management_backend_view(Id, State) when
    is_binary(Id), byte_size(Id) > 0, byte_size(Id) =< 128
->
    case opendsc_config_schema:valid_backend_id(Id) of
        true -> management_collection_item(backends, Id, State);
        false -> {error, invalid_request}
    end;
management_backend_view(_, _) ->
    {error, invalid_request}.

management_collection_item(Collection, Id, #{bootstrap := Bootstrap, active_snapshot := Snapshot}) ->
    Items = maps:get(Collection, maps:get(operational, Snapshot)),
    case lists:search(fun(Item) -> maps:get(id, Item) =:= Id end, Items) of
        {value, Item} ->
            case collection_public_items(Collection, [Item], Bootstrap) of
                {ok, [Presented]} ->
                    {ok, #{version => maps:get(version, Snapshot), item => Presented}};
                {error, _} ->
                    {error, invalid_response}
            end;
        false ->
            {error, not_found}
    end.

collection_public_items(Collection, Items, Bootstrap) ->
    Json = json:decode(
        opendsc_config_store:canonical_operational(#{peers => [], routes => [], Collection => Items})
    ),
    case opendsc_config_schema:present_names(Json, Bootstrap) of
        {ok, Presented} -> {ok, maps:get(atom_to_binary(Collection), Presented)};
        {error, _} = Error -> Error
    end.

management_role_view(Realm, Application, #{bootstrap := Bootstrap, active_snapshot := Snapshot}) ->
    case role_key(Realm, Application, Bootstrap) of
        {ok, {RealmKey, ApplicationId}} ->
            Operational = maps:get(operational, Snapshot),
            Roles = maps:get(roles, Operational),
            case lists:filter(fun(R) -> role_matches(R, RealmKey, ApplicationId) end, Roles) of
                [Role] ->
                    RawRole = #{
                        <<"realm">> => maps:get(realm, Role),
                        <<"application_id">> => maps:get(application_id, Role),
                        <<"role">> => atom_to_binary(maps:get(role, Role))
                    },
                    case
                        opendsc_config_schema:present_names(
                            #{<<"roles">> => [RawRole]}, Bootstrap
                        )
                    of
                        {ok, #{<<"roles">> := [Presented]}} ->
                            {ok, #{version => maps:get(version, Snapshot), role => Presented}};
                        {error, _} ->
                            {error, invalid_response}
                    end;
                [] ->
                    {error, not_found}
            end;
        {error, _} ->
            {error, invalid_request}
    end.

role_candidate(Action, Realm, Application, Role, Operational, Bootstrap) ->
    case role_key(Realm, Application, Bootstrap) of
        {ok, {RealmKey, ApplicationId}} ->
            Document = json:decode(opendsc_config_store:canonical_operational(Operational)),
            Roles = maps:get(<<"roles">>, Document),
            Match = fun(R) ->
                opendsc_config_schema:identity_realm(maps:get(<<"realm">>, R)) =:= RealmKey andalso
                    maps:get(<<"application_id">>, R) =:= ApplicationId
            end,
            case lists:any(Match, Roles) of
                false ->
                    {error, {collection, roles, unknown_role}};
                true ->
                    Updated =
                        case Action of
                            patch ->
                                [
                                    case Match(R) of
                                        true -> merge_patch(R, Role);
                                        false -> R
                                    end
                                 || R <- Roles
                                ];
                            update ->
                                [
                                    case Match(R) of
                                        true -> R#{<<"role">> => Role};
                                        false -> R
                                    end
                                 || R <- Roles
                                ];
                            remove ->
                                [R || R <- Roles, not Match(R)]
                        end,
                    {ok, Document#{<<"roles">> => Updated}, #{}}
            end;
        {error, _} ->
            {error, {collection, roles, invalid_identity}}
    end.

role_key(Realm, Application, Bootstrap) when
    is_integer(Application), Application >= 0, Application =< 16#FFFFFFFF
->
    role_key(Realm, integer_to_binary(Application), Bootstrap);
role_key(Realm, Application, Bootstrap) when is_binary(Realm), is_binary(Application) ->
    Document = #{
        <<"schema_version">> => 1,
        <<"peers">> => [],
        <<"roles">> => [
            #{<<"realm">> => Realm, <<"application_id">> => Application, <<"role">> => <<"relay">>}
        ]
    },
    case opendsc_config_schema:decode(Document, Bootstrap) of
        {ok, #{roles := [#{realm := ValidRealm, application_id := Id}]}, _} ->
            {ok, {opendsc_config_schema:identity_realm(ValidRealm), Id}};
        {error, _} ->
            {error, invalid_request}
    end;
role_key(_, _, _) ->
    {error, invalid_request}.

role_matches(#{realm := Realm, application_id := Id}, RealmKey, Id) ->
    opendsc_config_schema:identity_realm(Realm) =:= RealmKey;
role_matches(_, _, _) ->
    false.

collection_candidate(Action, Collection, Id, Item, Operational) ->
    Document = json:decode(opendsc_config_store:canonical_operational(Operational)),
    Field = atom_to_binary(Collection),
    Items = maps:get(Field, Document),
    case {Action, Item} of
        {add, #{<<"id">> := NewId}} when is_binary(NewId), byte_size(NewId) > 0 ->
            case
                Collection =:= backends andalso
                    lists:any(fun(I) -> maps:get(<<"id">>, I) =:= NewId end, Items)
            of
                true -> {error, {collection, backends, duplicate_id}};
                false -> {ok, Document#{Field => Items ++ [Item]}, #{}}
            end;
        {update, #{<<"id">> := Id}} ->
            case lists:any(fun(I) -> maps:get(<<"id">>, I) =:= Id end, Items) of
                true ->
                    Updated = [
                        case maps:get(<<"id">>, I) of
                            Id -> Item;
                            _ -> I
                        end
                     || I <- Items
                    ],
                    {ok, Document#{Field => Updated}, #{}};
                false ->
                    {error, {collection, Collection, unknown_id}}
            end;
        {patch, Fields} when is_map(Fields) ->
            case lists:any(fun(I) -> maps:get(<<"id">>, I) =:= Id end, Items) of
                true ->
                    Updated = [
                        case maps:get(<<"id">>, I) of
                            Id -> merge_patch(I, Fields);
                            _ -> I
                        end
                     || I <- Items
                    ],
                    {ok, Document#{Field => Updated}, #{}};
                false ->
                    {error, {collection, Collection, unknown_id}}
            end;
        {remove, undefined} ->
            case lists:any(fun(I) -> maps:get(<<"id">>, I) =:= Id end, Items) of
                true ->
                    {ok, Document#{Field => [I || I <- Items, maps:get(<<"id">>, I) =/= Id]}, #{}};
                false ->
                    {error, {collection, Collection, unknown_id}}
            end;
        _ ->
            {error, {collection, Collection, invalid_id}}
    end.

migrate_route_ids(Routes) ->
    Existing = maps:from_list([
        {Id, true}
     || #{<<"id">> := Id} <- Routes
    ]),
    migrate_route_ids(Routes, 1, Existing, []).

migrate_route_ids([], _Index, _Seen, Acc) ->
    {ok, lists:reverse(Acc)};
migrate_route_ids([#{<<"id">> := _} = Route | Rest], Index, Seen, Acc) ->
    migrate_route_ids(Rest, Index + 1, Seen, [Route | Acc]);
migrate_route_ids([Route | Rest], Index, Seen, Acc) ->
    Hash = crypto:hash(sha256, term_to_binary({Index, Route}, [deterministic])),
    Id = <<"route-", (binary:encode_hex(Hash, lowercase))/binary>>,
    case maps:is_key(Id, Seen) of
        true ->
            {error, {route, duplicate_id}};
        false ->
            migrate_route_ids(Rest, Index + 1, Seen#{Id => true}, [
                Route#{<<"id">> => Id} | Acc
            ])
    end.

management_rollback(Expected, Target, Actor, State) ->
    case management_ready(State) of
        false ->
            {{error, not_ready}, State};
        true ->
            case necto_credentials:actor(Actor, management_authority(State)) of
                {ok, #{role := administrator}} -> rollback_change(Expected, Target, State);
                {ok, #{role := operator}} -> operator_rollback(Expected, Target, State);
                _ -> {{error, authorization_denied}, State}
            end
    end.

operator_rollback(Expected, Target, State) ->
    case rollback_document(Target, State) of
        {ok, Document} ->
            case necto_credentials:decode(maps:get(<<"management_users">>, Document, [])) of
                {ok, Users} ->
                    case Users =:= management_authority(State) of
                        true -> rollback_change(Expected, Target, State);
                        false -> {{error, authorization_denied}, State}
                    end;
                {error, _} ->
                    {{error, authorization_denied}, State}
            end;
        {error, _} ->
            rollback_change(Expected, Target, State)
    end.

decode_candidate(Document, State) ->
    Bootstrap = effective_bootstrap(State),
    Active = maps:get(active_snapshot, State),
    BaseContext = #{
        source => runtime,
        listener_catalogue => maps:get(listener_catalogue, Bootstrap, #{}),
        legacy_inbound_listener_map => maps:get(legacy_inbound_listener_map, Bootstrap, #{}),
        primary_identity => maps:get(origin_host, Bootstrap),
        application_modules => maps:get(application_modules, Bootstrap),
        require_global => maps:is_key(global, maps:get(operational, Active)),
        current_metadata => current_metadata(State)
    },
    Context =
        case
            {maps:find(global, maps:get(operational, Active)), maps:is_key(rollback_source, State)}
        of
            {{ok, Global}, false} -> BaseContext#{current_global => Global};
            _ -> BaseContext
        end,
    case opendsc_config_schema:decode(Document, Context) of
        {ok, Operational, Metadata} ->
            case incomplete_metadata(Metadata) of
                true ->
                    reject(State, validating, [#{field => metadata, reason => invalid_field}]);
                false ->
                    case
                        management_authority(State) =/= [] andalso
                            maps:get(management_users, Operational, []) =:= []
                    of
                        true ->
                            reject(State, validating, [
                                #{field => management_users, reason => administrator_required}
                            ]);
                        false ->
                            prepare_candidate(Operational, Metadata, Active, State)
                    end
            end;
        {error, #{reasons := Reasons}} ->
            reject(State, validating, Reasons)
    end.

incomplete_metadata(Metadata) ->
    maps:is_key(<<"version">>, Metadata) andalso not maps:is_key(<<"sha256">>, Metadata).

current_metadata(State) ->
    Active = maps:get(active_snapshot, State),
    Version = maps:get(version, Active),
    {ok, Digest} = snapshot_content_digest(Active),
    Manifest = [
        #{<<"version">> => maps:get(<<"version">>, D), <<"sha256">> => maps:get(<<"sha256">>, D)}
     || D <- maps:get(history, State)
    ],
    case Manifest of
        [] -> #{<<"version">> => Version, <<"sha256">> => Digest};
        _ -> #{<<"version">> => Version, <<"sha256">> => Digest, <<"history">> => Manifest}
    end.

prepare_candidate(Operational, _Metadata, Active, State) ->
    ActiveOperational = maps:get(operational, Active),
    case
        global_changed(ActiveOperational, Operational) andalso
            not (all_peers_disabled(ActiveOperational) andalso all_peers_disabled(Operational))
    of
        true ->
            Enabled = lists:usort(enabled_peers(ActiveOperational) ++ enabled_peers(Operational)),
            reject(State, preparing, [
                #{field => global, reason => peers_not_disabled, enabled_peers => Enabled}
            ]);
        false ->
            case topology_keyring_readiness(Operational) of
                {error, TopologyReason} ->
                    reject(State, preparing, [
                        #{field => topology_hiding, reason => TopologyReason}
                    ]);
                ok ->
                    prepare_disabled_candidate(Operational, Active, State)
            end
    end.

all_peers_disabled(Operational) -> enabled_peers(Operational) =:= [].

enabled_peers(Operational) ->
    [
        maps:get(id, Peer)
     || Peer <- maps:get(peers, Operational), maps:get(enabled, Peer, true) =/= false
    ].

global_changed(Old, New) ->
    maps:get(global, Old, undefined) =/= maps:get(global, New, undefined).

effective_bootstrap(#{bootstrap := Bootstrap, active_snapshot := undefined}) ->
    Bootstrap;
effective_bootstrap(#{bootstrap := Bootstrap, active_snapshot := #{operational := Operational}}) ->
    configuration_for(Bootstrap, Operational).

configuration_for(Bootstrap, Operational) ->
    {ok, Config} = opendsc_config_schema:effective_config(Bootstrap, Operational),
    Config#{
        routes => maps:get(routes, Operational),
        default_route => maps:get(default_route, Operational, undefined),
        diameter_timer_sets => maps:get(diameter_timer_sets, Operational, #{})
    }.

prepare_disabled_candidate(Operational, Active, State) ->
    ActiveOperational = maps:get(operational, Active),
    case peer_identity_changed(ActiveOperational, Operational) of
        true ->
            reject(State, preparing, [#{field => peers, reason => cold_identity_change}]);
        false ->
            case backend_service_changed(ActiveOperational, Operational) of
                true ->
                    reject(State, preparing, [#{field => backends, reason => cold_backend_change}]);
                false ->
                    Version = maps:get(high_water_version, State) + 1,
                    Bootstrap = effective_bootstrap(State),
                    Prepared = prepare_snapshot(Version, Operational, Bootstrap, Active),
                    case Prepared of
                        {ok, Snapshot} ->
                            Warm =
                                global_changed(ActiveOperational, Operational) orelse
                                    maps:get(peer_revisions, Active) =/=
                                        maps:get(peer_revisions, Snapshot),
                            case {Warm, whereis(opendsc_service)} of
                                {false, _} ->
                                    commit_candidate(Snapshot, State);
                                {true, undefined} ->
                                    reject(State, preparing, [
                                        #{field => peers, reason => invalid_candidate}
                                    ]);
                                {true, _} ->
                                    warm_candidate(Snapshot, State)
                            end;
                        {error, #{diagnostics := Diagnostics}} ->
                            reject(State, preparing, [
                                compile_reason(Diagnostic)
                             || Diagnostic <- Diagnostics
                            ]);
                        {error, _} ->
                            reject(State, preparing, [
                                #{field => routes, reason => route_compilation_failed}
                            ])
                    end
            end
    end.

topology_keyring_readiness(Operational) ->
    case topology_hiding_enabled(Operational) of
        false ->
            ok;
        true ->
            case topology_command_readiness(Operational) of
                {error, _} = Error ->
                    Error;
                ok ->
                    case code:ensure_loaded(opendsc_pseudonym_keys) of
                        {module, opendsc_pseudonym_keys} ->
                            case
                                erlang:function_exported(opendsc_pseudonym_keys, current_ring, 0)
                            of
                                true ->
                                    case opendsc_pseudonym_keys:current_ring() of
                                        {ok, _Ring} -> ok;
                                        {error, _} -> {error, key_ring_unavailable}
                                    end;
                                false ->
                                    {error, key_ring_unavailable}
                            end;
                        {error, _} ->
                            {error, key_ring_unavailable}
                    end
            end
    end.

topology_command_readiness(Operational) ->
    Partners = maps:get(partners, maps:get(topology_hiding, Operational, #{}), #{}),
    Scoped = lists:any(
        fun({_Id, #{applications := Applications}}) ->
            lists:any(
                fun({_AppId, Policy}) ->
                    maps:is_key(commands, Policy) andalso
                        (maps:get(ingress, Policy) orelse maps:get(egress, Policy))
                end,
                maps:to_list(Applications)
            )
        end,
        maps:to_list(Partners)
    ),
    case Scoped of
        true -> {error, command_scope_unavailable};
        false -> ok
    end.

topology_hiding_enabled(Operational) ->
    case maps:get(topology_hiding, Operational, undefined) of
        #{partners := Partners} when is_map(Partners) ->
            lists:any(
                fun
                    ({_Partner, #{applications := Applications}}) when is_map(Applications) ->
                        case maps:get(16777251, Applications, undefined) of
                            #{ingress := Ingress, egress := Egress} ->
                                Ingress orelse Egress;
                            _ ->
                                false
                        end;
                    (_) ->
                        false
                end,
                maps:to_list(Partners)
            );
        _ ->
            false
    end.

-ifdef(TEST).
-doc "Test-build-only: check that enabled F14 policy has a loaded key ring. Introduced in 0.1.0.".
test_topology_keyring_readiness(Operational) ->
    topology_keyring_readiness(Operational).
-endif.

backend_service_changed(OldOperational, NewOperational) ->
    backend_service_bindings(OldOperational) =/= backend_service_bindings(NewOperational).

backend_service_bindings(Operational) ->
    lists:sort([
        {
            maps:get(id, Backend),
            maps:get(module, Backend),
            opendsc_routing:identity_key(maps:get(local_identity, Backend)),
            lists:sort(maps:get(applications, Backend))
        }
     || Backend <- maps:get(backends, Operational, [])
    ]).

peer_identity_changed(OldOperational, NewOperational) ->
    NewPeers = peers_by_id(NewOperational),
    lists:any(
        fun({Id, OldPeer}) ->
            case maps:find(Id, NewPeers) of
                {ok, NewPeer} ->
                    OldIdentity = maps:get(local_identity, OldPeer, undefined),
                    NewIdentity = maps:get(local_identity, NewPeer, undefined),
                    OldPrimary = maps:get(
                        origin_host, maps:get(global, OldOperational, #{}), undefined
                    ),
                    NewPrimary = maps:get(
                        origin_host, maps:get(global, NewOperational, #{}), undefined
                    ),
                    case OldIdentity =:= OldPrimary andalso NewIdentity =:= NewPrimary of
                        true -> false;
                        false -> identities_differ(OldIdentity, NewIdentity)
                    end;
                error ->
                    false
            end
        end,
        maps:to_list(peers_by_id(OldOperational))
    ).

identities_differ(undefined, undefined) ->
    false;
identities_differ(OldIdentity, NewIdentity) ->
    opendsc_config_schema:identity(OldIdentity) =/= opendsc_config_schema:identity(NewIdentity).

%% Warm pipeline: arm the guard, run ordered peer actions with recorded inverses, then
%% commit one snapshot or compensate in reverse. Unproven outcomes fail closed.
warm_candidate(Snapshot, State) ->
    ChangeId = make_ref(),
    Active = maps:get(active_snapshot, State),
    Bootstrap = effective_bootstrap(State),
    Plan = warm_plan(Active, Snapshot, Bootstrap),
    Count = max(1, length(Plan)),
    StepBudget = max(
        opendsc_service:shutdown_budget(Bootstrap),
        opendsc_service:shutdown_budget(
            configuration_for(Bootstrap, maps:get(operational, Snapshot))
        )
    ),
    Deadline = erlang:monotonic_time(millisecond) + 2 * Count * StepBudget + 1000,
    case guard_arm(ChangeId, Deadline, StepBudget, State) of
        ok ->
            Context = #{change_id => ChangeId, step_budget => StepBudget},
            Attempt = #{
                change_id => ChangeId,
                expected_version => maps:get(version, Active),
                previous => #{
                    snapshot => Active,
                    desired_transports => peers_by_id(maps:get(operational, Active))
                },
                candidate => Snapshot,
                actions => [#{intent => A, completion => planned} || A <- Plan],
                phase => warming,
                outcome => undefined
            },
            State1 = State#{active_change => Attempt, phase => warming},
            case run_forward(Plan, 1, [], Context, State1) of
                {ok, Done, State2} ->
                    finish_warm(Done, Snapshot, Context, State2);
                {failed, Reason, Done, State2} ->
                    compensate(Reason, Done, Snapshot, Context, State2);
                {fatal, Reason, State2} ->
                    fatal_warm(Reason, Snapshot, ChangeId, State2)
            end;
        {error, _} ->
            reject(State, preparing, [#{field => document, reason => invalid_candidate}])
    end.

finish_warm(Done, Snapshot, Context, State) ->
    ChangeId = maps:get(change_id, Context),
    case hook(before_commit, #{change_id => ChangeId}) of
        {error, Reason} ->
            compensate(Reason, Done, Snapshot, Context, State);
        _ ->
            {Reply, State1} = commit_armed(ChangeId, Snapshot, State),
            {Reply, State1#{active_change => undefined}}
    end.

warm_plan(Active, Snapshot, Bootstrap) ->
    OldOperational = maps:get(operational, Active),
    NewOperational = maps:get(operational, Snapshot),
    case global_changed(OldOperational, NewOperational) of
        true ->
            [
                {
                    reconfigure,
                    service_configuration(Active, Bootstrap),
                    service_configuration(Snapshot, Bootstrap)
                }
            ];
        false ->
            peer_warm_plan(Active, Snapshot, Bootstrap)
    end.

service_configuration(#{operational := Operational, peer_revisions := Revisions}, Bootstrap) ->
    #{
        config => configuration_for(Bootstrap, Operational),
        operational => Operational,
        peer_revisions => Revisions
    }.

peer_warm_plan(Active, Snapshot, Bootstrap) ->
    Old = peers_by_id(maps:get(operational, Active)),
    New = peers_by_id(maps:get(operational, Snapshot)),
    OldRevisions = maps:get(peer_revisions, Active),
    NewRevisions = maps:get(peer_revisions, Snapshot),
    OldOperational = maps:get(operational, Active),
    NewOperational = maps:get(operational, Snapshot),
    Changed =
        fun(Id, Peer, PeerOperational, Other, OtherOperational) ->
            case maps:find(Id, Other) of
                {ok, OtherPeer} ->
                    OtherPeer =/= Peer orelse
                        effective_timer_values(Peer, PeerOperational, Bootstrap) =/=
                            effective_timer_values(OtherPeer, OtherOperational, Bootstrap);
                error ->
                    true
            end
        end,
    Removes = [
        {remove, Id, peer_with_timer_values(Peer, OldOperational, Bootstrap),
            maps:get(Id, OldRevisions)}
     || {Id, Peer} <- lists:sort(maps:to_list(Old)),
        Changed(Id, Peer, OldOperational, New, NewOperational)
    ],
    Adds = [
        {add, peer_with_timer_values(Peer, NewOperational, Bootstrap), maps:get(Id, NewRevisions)}
     || {Id, Peer} <- lists:sort(maps:to_list(New)),
        Changed(Id, Peer, NewOperational, Old, OldOperational),
        maps:get(enabled, Peer, true)
    ],
    Removes ++ Adds.

peer_with_timer_values(Peer, Operational, Bootstrap) ->
    Peer#{diameter_timer_values => effective_timer_values(Peer, Operational, Bootstrap)}.

peers_by_id(Operational) ->
    maps:from_list([{maps:get(id, Peer), Peer} || Peer <- maps:get(peers, Operational)]).

run_forward([], _, Done, _, State) ->
    {ok, Done, State};
run_forward([Action | Rest], Index, Done, Context, State) ->
    Intent = #{intent => Action, completion => in_progress},
    State1 = record_action(Index, Intent, State),
    _ = hook({before_action, Index}, #{direction => forward, action => Intent}),
    case execute(Action, Context) of
        {ok, Effect} ->
            Completed = Intent#{
                completion => completed,
                result => Effect,
                inverse => inverse_record(Action, Effect, Context)
            },
            State2 = record_action(Index, Completed, State1),
            case hook({after_action, Index}, #{direction => forward, action => Completed}) of
                {error, Reason} ->
                    {failed, Reason, [{Index, Completed} | Done], State2};
                _ ->
                    run_forward(Rest, Index + 1, [{Index, Completed} | Done], Context, State2)
            end;
        {error, {uncertain, Reason}} ->
            {fatal, Reason, State1};
        {error, Reason} ->
            {failed, Reason, Done, State1}
    end.

record_action(Index, Action, #{active_change := Attempt} = State) ->
    Actions = maps:get(actions, Attempt),
    {Before, [_ | After]} = lists:split(Index - 1, Actions),
    State#{active_change => Attempt#{actions => Before ++ [Action | After]}}.

inverse_record({reconfigure, _, _}, Previous, _) ->
    Previous#{action => reconfigure};
inverse_record({add, Peer, Revision}, Ref, #{change_id := ChangeId}) ->
    #{
        action => remove_transport,
        change_id => ChangeId,
        peer_id => maps:get(id, Peer),
        peer_revision => Revision,
        transport_ref => Ref
    };
inverse_record({remove, Id, Peer, Revision}, _Refs, #{change_id := ChangeId}) ->
    maps:merge(
        #{
            action => add_transport,
            change_id => ChangeId,
            peer_id => Id,
            peer_revision => Revision,
            transport => maps:get(transport, Peer, tcp),
            options => Peer
        },
        maps:with([listener_id], Peer)
    ).

execute({reconfigure, Previous, Target}, #{change_id := ChangeId, step_budget := Budget}) ->
    opendsc_service:reconfigure(Previous, Target, ChangeId, step_deadline(Budget));
execute({remove, Id, _, _}, #{step_budget := Budget}) ->
    opendsc_service:remove_peer(Id, step_deadline(Budget));
execute({add, Peer, Revision}, #{change_id := ChangeId, step_budget := Budget}) ->
    opendsc_service:add_peer(Peer, Revision, ChangeId, step_deadline(Budget)).

step_deadline(Budget) -> erlang:monotonic_time(millisecond) + Budget.

compensate(Reason, Done, Snapshot, Context, State) ->
    ChangeId = maps:get(change_id, Context),
    Previous = maps:get(active_snapshot, State),
    Restoration = Context#{change_id => make_ref()},
    State1 = State#{phase => compensating},
    case run_inverse(Done, Restoration, State1) of
        {ok, State2} ->
            case opendsc_registry:abort_change(ChangeId) of
                ok -> rolled_back(Reason, Previous, Snapshot, ChangeId, State2);
                {error, _} -> fatal_warm(generation_in_use, Snapshot, ChangeId, State2)
            end;
        {error, Why, State2} ->
            fatal_warm(Why, Snapshot, ChangeId, State2)
    end.

run_inverse([], _, State) ->
    {ok, State};
run_inverse([{Index, Action} | Rest], Context, State) ->
    State1 = record_action(Index, Action#{completion => compensating}, State),
    case inverse(maps:get(inverse, Action), Context) of
        {ok, _} ->
            Completed = Action#{completion => compensated},
            State2 = record_action(Index, Completed, State1),
            case hook({after_action, Index}, #{direction => inverse, action => Completed}) of
                {error, Reason} -> {error, Reason, State2};
                _ -> run_inverse(Rest, Context, State2)
            end;
        {error, {uncertain, Reason}} ->
            {error, Reason, State1};
        {error, Reason} ->
            {error, Reason, State1}
    end.

inverse(
    #{action := reconfigure, previous := Previous, current := Current},
    #{change_id := ChangeId, step_budget := Budget}
) ->
    opendsc_service:reconfigure(Current, Previous, ChangeId, step_deadline(Budget));
inverse(
    #{action := remove_transport, peer_id := Id, transport_ref := Ref}, #{step_budget := Budget}
) ->
    opendsc_service:remove_peer(Id, [Ref], step_deadline(Budget));
inverse(
    #{action := add_transport, options := Peer, peer_revision := Revision},
    #{change_id := ChangeId, step_budget := Budget}
) ->
    opendsc_service:add_peer(Peer, Revision, ChangeId, step_deadline(Budget)).

rolled_back(Reason, Previous, Snapshot, ChangeId, State) ->
    Version = maps:get(version, Previous),
    Burned = maps:get(version, Snapshot),
    Persisted = maps:get(persisted_version, State) =:= Version,
    ok = settle_guard(ChangeId, Version, Persisted, compensating, State),
    emit_configuration(
        <<"config.apply_failed">>,
        #{
            version => Version,
            phase => warm,
            reason => warm_reason(Reason),
            outcome => rolled_back
        },
        State
    ),
    {
        {error, #{
            outcome => rolled_back, version => Version, phase => warm, reason => warm_reason(Reason)
        }},
        State#{
            high_water_version => max(Burned, maps:get(high_water_version, State)),
            active_change => undefined,
            phase => terminal,
            outcome => rolled_back
        }
    }.

fatal_warm(Reason, Snapshot, ChangeId, State) ->
    Previous = maps:get(active_snapshot, State),
    Version = maps:get(version, Previous),
    _ = hook(restoration_failed, #{change_id => ChangeId}),
    emit_configuration(
        <<"config.apply_failed">>,
        #{
            version => Version,
            phase => compensating,
            reason => warm_reason(Reason),
            outcome => restoration_failed
        },
        State
    ),
    ok = guard_fail_closed(ChangeId, restoration_failed, State),
    {{error, #{outcome => restoration_failed, version => Version}}, State#{
        high_water_version => max(
            maps:get(version, Snapshot), maps:get(high_water_version, State)
        ),
        phase => terminal,
        outcome => restoration_failed
    }}.

warm_reason(Reason) when is_atom(Reason) -> Reason;
warm_reason(_) -> action_failed.

compile_reason(#{index := Index, reason := Reason}) when is_integer(Index), Index > 0 ->
    #{field => routes, index => Index, reason => Reason};
compile_reason(_) ->
    #{field => routes, reason => route_compilation_failed}.

commit_candidate(Snapshot, State) ->
    ChangeId = make_ref(),
    case guard_arm(ChangeId, State) of
        ok ->
            commit_armed(ChangeId, Snapshot, State);
        {error, _} ->
            reject(State, preparing, [#{field => document, reason => invalid_candidate}])
    end.

commit_armed(ChangeId, Snapshot, State) ->
    Previous = maps:get(active_snapshot, State),
    Version = maps:get(version, Snapshot),
    case publish_snapshot(Snapshot, State) of
        ok ->
            ok;
        {error, Reason} ->
            ok = guard_fail_closed(ChangeId, doic_publication_failed, State),
            exit({doic_publication_failed, Reason})
    end,
    State1 = State#{
        high_water_version => Version,
        active_snapshot => Snapshot,
        phase => persisting
    },
    State2 = reconcile_sctp_alarms(Previous, Snapshot, State1),
    AppliedEvent = #{
        previous_version => maps:get(version, Previous),
        version => Version,
        changes => change_counts(maps:get(operational, Previous), maps:get(operational, Snapshot)),
        persisted => false
    },
    Event =
        case maps:find(rollback_source, State) of
            {ok, LogSourceVersion} -> AppliedEvent#{rollback_source => LogSourceVersion};
            error -> AppliedEvent
        end,
    emit_configuration(<<"config.applied">>, Event, State2),
    _ = hook(after_commit, #{version => Version}),
    {Persisted, State3} = persist_runtime(State2, Snapshot),
    PrimaryPersisted = maps:get(persisted_version, State3) =:= Version,
    ok = settle_guard(ChangeId, Version, PrimaryPersisted, committing, State3),
    Outcome =
        case Persisted of
            true -> applied_persisted;
            false -> applied_not_persisted
        end,
    Result = #{outcome => applied, version => Version, persisted => Persisted},
    Reply =
        case maps:find(rollback_source, State) of
            {ok, ReplySourceVersion} -> Result#{rollback_source => ReplySourceVersion};
            error -> Result
        end,
    {{ok, Reply}, State3#{
        phase => terminal, outcome => Outcome
    }}.

change_counts(Previous, Candidate) ->
    {PA, PR, PC} = diff_by_key(maps:get(peers, Previous), maps:get(peers, Candidate), id),
    {RA, RR, RC} = diff_routes(maps:get(routes, Previous), maps:get(routes, Candidate)),
    #{
        peers_added => PA,
        peers_removed => PR,
        peers_changed => PC,
        routes_added => RA,
        routes_removed => RR,
        routes_changed => RC
    }.

diff_by_key(Old, New, Key) ->
    OldMap = maps:from_list([{maps:get(Key, E), E} || E <- Old]),
    NewMap = maps:from_list([{maps:get(Key, E), E} || E <- New]),
    Added = maps:size(maps:without(maps:keys(OldMap), NewMap)),
    Removed = maps:size(maps:without(maps:keys(NewMap), OldMap)),
    Changed = length([
        K
     || {K, V} <- maps:to_list(NewMap), maps:is_key(K, OldMap), maps:get(K, OldMap) =/= V
    ]),
    {Added, Removed, Changed}.

diff_routes(Old, New) ->
    Indexed = fun(Routes) -> lists:zip(lists:seq(1, length(Routes)), Routes) end,
    OldIndexed = Indexed(Old),
    NewIndexed = Indexed(New),
    Common = min(length(Old), length(New)),
    Changed = length([
        I
     || {I, R} <- NewIndexed, I =< Common, R =/= element(2, lists:keyfind(I, 1, OldIndexed))
    ]),
    {max(0, length(New) - length(Old)), max(0, length(Old) - length(New)), Changed}.

persist_runtime(State, Snapshot) ->
    Version = maps:get(version, Snapshot),
    Store = maps:get(store, State),
    Limit = maps:get(config_history_limit, maps:get(bootstrap, State), 10),
    case opendsc_config_store:document(Version, maps:get(operational, Snapshot)) of
        {ok, Document} ->
            History = [Document | lists:sublist(maps:get(history, State), max(0, Limit - 1))],
            State1 = State#{
                history => History,
                version_contents => (maps:get(version_contents, State))#{
                    Version => maps:get(<<"sha256">>, Document)
                }
            },
            case opendsc_config_store:publish(Store, Document, History) of
                {ok, Store1} ->
                    State2 = reconcile_temporary_pending(State1#{store => Store1}),
                    persisted_runtime(State2, Version);
                {error, Reason, Store1} ->
                    State2 = reconcile_temporary_pending(State1#{store => Store1}),
                    {false, persistence_pending(State2, Version, Reason)}
            end;
        {error, _} ->
            {false, persistence_pending(State, Version, #{publication_stage => history})}
    end.

persisted_runtime(State, Version) ->
    Pending = lists:delete(primary, maps:get(pending, State)),
    emit_configuration(<<"config.persisted">>, #{version => Version}, State),
    State1 = (clear_publication_failure(State))#{
        pending => Pending,
        persisted_version => Version
    },
    State2 = clear_persistence_alarm_if_complete(State1),
    {Pending =:= [], State2}.

persistence_pending(State, Version, Reason) ->
    emit_configuration(
        <<"config.persistence_failed">>,
        #{
            version => Version,
            reason => persistence_pending,
            pending => true
        },
        State
    ),
    State1 = record_publication_failure(State, Reason),
    State2 = State1#{pending => lists:usort([primary | maps:get(pending, State1)])},
    schedule_retry(request_alarm(State2, configuration_persistence_failed, raise)).

reconcile_sctp_alarms(Previous, Snapshot, State) ->
    Old = inconsistent_sctp_peers(Previous),
    New = inconsistent_sctp_peers(Snapshot),
    Pending = maps:get(alarm_pending, State),
    PendingIds = [Id || {sctp_parameters_inconsistent, Id} <- maps:keys(Pending)],
    Ids = lists:usort(maps:keys(Old) ++ maps:keys(New) ++ PendingIds),
    lists:foldl(
        fun(Id, Acc) ->
            Key = {sctp_parameters_inconsistent, Id},
            OldCondition = maps:get(Id, Old, undefined),
            NewCondition = maps:get(Id, New, undefined),
            case {OldCondition =:= NewCondition, maps:is_key(Key, Pending), NewCondition} of
                {true, false, _} ->
                    Acc;
                {_, _, undefined} ->
                    request_alarm(Acc, Key, clear);
                {Unchanged, _, _} ->
                    case Unchanged of
                        true ->
                            ok;
                        false ->
                            #{operational := #{peers := Peers}} = Snapshot,
                            [Peer] = [P || #{id := PeerId} = P <- Peers, PeerId =:= Id],
                            necto_core_log:emit(
                                <<"diameter.sctp.parameters_inconsistent">>,
                                (sctp_parameter_context(Peer, Acc))#{
                                    reason => sctp_parameters_inconsistent
                                }
                            )
                    end,
                    request_alarm(Acc, Key, raise)
            end
        end,
        State,
        Ids
    ).

inconsistent_sctp_peers(undefined) ->
    #{};
inconsistent_sctp_peers(#{operational := #{peers := Peers}}) ->
    opendsc_service:sctp_parameter_conditions(Peers).

sctp_parameter_context(Peer, State) ->
    Bootstrap = effective_bootstrap(State),
    Direction = maps:get(direction, Peer),
    Role =
        case Direction of
            inbound -> responder;
            outbound -> initiator
        end,
    Parameters = necto_diameter_sctp_params:event_fields(
        maps:get(sctp_params, Peer),
        maps:get(sctp_parameters, Peer, <<"default">>),
        length(maps:get(addresses, Peer))
    ),
    maps:merge(Parameters, #{
        origin_host => maps:get(local_identity, Peer, maps:get(origin_host, Bootstrap)),
        origin_realm => maps:get(origin_realm, Bootstrap),
        peer_id => maps:get(id, Peer),
        peer_origin_host => maps:get(origin_host, Peer),
        peer_origin_realm => maps:get(origin_realm, Peer),
        configured_origin_host => maps:get(origin_host, Peer),
        configured_origin_realm => maps:get(origin_realm, Peer),
        identity_source => configuration,
        direction => Direction,
        role => Role,
        transport_protocol => sctp,
        local_address => maps:get(local_address, Peer),
        local_port => maps:get(local_port, Peer),
        remote_address => maps:get(address, Peer),
        remote_port => maps:get(port, Peer, null),
        sctp_local_addresses => maps:get(local_addresses, Peer),
        sctp_remote_addresses => maps:get(addresses, Peer),
        bound_device => maps:get(bind_device, Peer, null)
    }).

request_alarm(State, Type, Action) ->
    State1 = watch_alarm_service(State),
    case submit_alarm(Type, Action, State1) of
        ok ->
            State1#{alarm_pending => maps:remove(Type, maps:get(alarm_pending, State1))};
        {error, _} ->
            alarm_delivery_failed(State1, Type, Action)
    end.

watch_alarm_service(#{alarm_monitor := Current} = State) ->
    case {whereis(necto_alarm), Current} of
        {undefined, _} ->
            State;
        {Pid, {Pid, _}} ->
            State;
        {Pid, undefined} ->
            State#{alarm_monitor => {Pid, monitor(process, Pid)}};
        {Pid, {_OldPid, Ref}} ->
            _ = demonitor(Ref, [flush]),
            queue_active_sctp_alarms(State#{alarm_monitor => {Pid, monitor(process, Pid)}})
    end.

queue_active_sctp_alarms(#{active_snapshot := undefined} = State) ->
    State;
queue_active_sctp_alarms(#{active_snapshot := Snapshot, alarm_pending := Pending} = State) ->
    Ids = maps:keys(inconsistent_sctp_peers(Snapshot)),
    case Ids of
        [] ->
            State;
        _ ->
            Next = lists:foldl(
                fun(Id, Acc) ->
                    Acc#{
                        {sctp_parameters_inconsistent, Id} =>
                            #{action => raise, reported => false}
                    }
                end,
                Pending,
                Ids
            ),
            schedule_retry(State#{alarm_pending => Next})
    end.

submit_alarm(configuration_persistence_failed, raise, _State) ->
    necto_alarm:raise(
        configuration_persistence_failed,
        {node, node()},
        major,
        #{reason => persistence_failed}
    );
submit_alarm({sctp_parameters_inconsistent, Id}, raise, _State) ->
    necto_alarm:raise(
        sctp_parameters_inconsistent,
        {peer, Id},
        warning,
        #{reason => sctp_parameters_inconsistent}
    );
submit_alarm({sctp_parameters_inconsistent, Id}, clear, State) ->
    #{peer_revisions := PeerRevisions} = maps:get(active_snapshot, State),
    case maps:is_key(Id, PeerRevisions) of
        true ->
            necto_alarm:clear(sctp_parameters_inconsistent, {peer, Id});
        false ->
            clear_retired_sctp_alarm(Id)
    end;
submit_alarm(Type, clear, _State) ->
    necto_alarm:clear(Type, {node, node()}).

clear_retired_sctp_alarm(Id) ->
    case necto_alarm:active() of
        {error, _} = Error ->
            Error;
        Alarms ->
            case
                lists:any(
                    fun
                        (#{key := {sctp_parameters_inconsistent, {peer, PeerId}}}) -> PeerId =:= Id;
                        (_) -> false
                    end,
                    Alarms
                )
            of
                true -> necto_alarm:clear(sctp_parameters_inconsistent, {peer, Id});
                false -> ok
            end
    end.

alarm_delivery_failed(#{alarm_pending := Pending} = State, Type, Action) ->
    Reported =
        case maps:get(Type, Pending, undefined) of
            #{action := Action, reported := true} -> true;
            _ -> false
        end,
    case Reported of
        true ->
            ok;
        false ->
            necto_core_log:emit(<<"diameter.integration.error">>, #{
                reason => alarm_condition_delivery_failed,
                reason_detail => alarm_type(Type)
            })
    end,
    Next = Pending#{Type => #{action => Action, reported => true}},
    schedule_retry(State#{alarm_pending => Next}).

alarm_type({Type, _}) -> Type;
alarm_type(Type) -> Type.

retry_alarm_actions(#{alarm_pending := Pending, pending := StoragePending} = State) ->
    maps:fold(
        fun
            (configuration_persistence_failed, #{action := raise}, Acc) when
                StoragePending =/= []
            ->
                %% The storage retry reconciles this condition with its current obligation.
                Acc;
            (Type, #{action := Action}, Acc) ->
                request_alarm(Acc, Type, Action)
        end,
        State,
        Pending
    ).

reject(State, Phase, Reasons) ->
    log_rejection(State, Phase, Reasons),
    Version = maps:get(version, maps:get(active_snapshot, State)),
    {
        {error, #{outcome => rejected, version => Version, phase => Phase, reasons => Reasons}},
        State#{phase => terminal, outcome => rejected}
    }.

log_rejection(State, Phase, Reasons) ->
    emit_configuration(
        <<"config.rejected">>,
        #{
            version => maps:get(version, maps:get(active_snapshot, State)),
            phase => Phase,
            reasons => [log_reason(Reason) || Reason <- lists:sublist(Reasons, 32)]
        },
        State
    ).

emit_configuration(Name, Fields, #{active_snapshot := #{operational := Operational}}) ->
    Identity = maps:with([origin_host, origin_realm], maps:get(global, Operational, #{})),
    necto_core_log:emit(Name, maps:merge(Fields, Identity)).

log_reason(Reason) ->
    Field = maps:get(field, Reason, document),
    #{
        field =>
            case is_atom(Field) of
                true -> Field;
                false -> document
            end,
        index =>
            case maps:get(index, Reason, 1) of
                Index when is_integer(Index), Index > 0 -> Index;
                _ -> 1
            end,
        reason => log_reason_code(maps:get(reason, Reason, invalid_candidate))
    }.

log_reason_code(Code) ->
    case
        lists:member(Code, [
            invalid_json,
            invalid_structure,
            missing_field,
            invalid_field,
            unknown_field,
            duplicate_field,
            duplicate_id,
            duplicate_token_digest,
            administrator_required,
            invalid_id,
            invalid_role,
            invalid_digest,
            invalid_timestamp,
            invalid_resource,
            invalid_user,
            not_found,
            unsupported_operation,
            unknown_peer,
            stale_version,
            route_compilation_failed
        ])
    of
        true -> Code;
        false -> invalid_candidate
    end.

export_version(_Version, #{confirmed := false}) ->
    {error, not_ready};
export_version(Version, State) ->
    Active = maps:get(active_snapshot, State),
    Result = export_document(Version, Active, State),
    case Result of
        {ok, Stored} ->
            export_content(Stored, State);
        _ ->
            {error, unavailable_version}
    end.

export_content(Stored, State) ->
    case maps:get(<<"schema_version">>, Stored, undefined) of
        1 ->
            Content = maps:without(
                [<<"version">>, <<"sha256">>, <<"history">>, <<"management_users">>], Stored
            ),
            Bootstrap = maps:get(bootstrap, State),
            case
                opendsc_config_schema:present_names(Content, #{
                    application_modules => maps:get(application_modules, Bootstrap)
                })
            of
                {ok, Presented} -> {ok, opendsc_config_store:canonical(Presented)};
                {error, _} = Error -> Error
            end;
        _ ->
            {error, unavailable_version}
    end.

export_document(Version, Active, State) ->
    case [D || D <- history_documents(State), maps:get(<<"version">>, D) =:= Version] of
        [Document | _] ->
            {ok, Document};
        [] ->
            case maps:get(version, Active) =:= Version of
                true ->
                    opendsc_config_store:document(Version, maps:get(operational, Active));
                false ->
                    case load_known_last_known_good(State) of
                        {ok, #{<<"version">> := Version} = Document} -> {ok, Document};
                        _ -> error
                    end
            end
    end.

history_summary(#{confirmed := false}) ->
    {error, not_ready};
history_summary(State) ->
    ActiveVersion = maps:get(version, maps:get(active_snapshot, State)),
    PersistedVersion = maps:get(persisted_version, State, undefined),
    Recovery =
        case load_known_last_known_good(State) of
            {ok, Document} ->
                #{available => true, version => maps:get(<<"version">>, Document)};
            {error, _} ->
                #{available => false}
        end,
    RecoveryVersion = maps:get(version, Recovery, undefined),
    Versions = [
        #{
            version => maps:get(<<"version">>, Document),
            active => maps:get(<<"version">>, Document) =:= ActiveVersion,
            persisted =>
                (is_integer(PersistedVersion) andalso
                    maps:get(<<"version">>, Document) =< PersistedVersion) orelse
                (maps:get(source, State) =:= last_known_good andalso
                    maps:get(<<"version">>, Document) =:= RecoveryVersion),
            sha256 => maps:get(<<"sha256">>, Document)
        }
     || Document <- history_documents(State)
    ],
    {ok, #{versions => Versions, last_known_good => Recovery}}.

backup_snapshot_result(#{confirmed := false}) ->
    {error, not_ready};
backup_snapshot_result(#{outcome := restoration_failed}) ->
    {error, not_ready};
backup_snapshot_result(State) ->
    Active = maps:get(active_snapshot, State, undefined),
    case {Active, maps:get(pending, State, []), maps:get(persisted_version, State, undefined)} of
        {#{version := Version}, [], Version} ->
            load_backup_snapshot(Version, State);
        {undefined, _, _} ->
            {error, not_ready};
        _ ->
            {error, persistence_pending}
    end.

load_backup_snapshot(Version, State) ->
    case opendsc_config_store:load_primary(maps:get(store, State)) of
        {ok, #{<<"version">> := Version} = Primary, History} ->
            case load_known_last_known_good(State) of
                {ok, LastKnownGood} ->
                    {ok, #{
                        generation => Version,
                        primary => opendsc_config_store:canonical(Primary),
                        history => [
                            opendsc_config_store:canonical(Document)
                         || Document <- History
                        ],
                        last_known_good => opendsc_config_store:canonical(LastKnownGood)
                    }};
                {error, _} ->
                    {error, snapshot_unavailable}
            end;
        {ok, _, _} ->
            {error, snapshot_unavailable};
        {error, _} ->
            {error, snapshot_unavailable}
    end.

rollback_change(_Expected, _Target, #{confirmed := false} = State) ->
    {{error, not_ready}, State};
rollback_change(_Expected, _Target, #{outcome := restoration_failed} = State) ->
    {{error, not_ready}, State};
rollback_change(Expected, Target, State) ->
    ActiveVersion = maps:get(version, maps:get(active_snapshot, State)),
    case is_positive_version(Expected) of
        false ->
            reject(State, validating, [#{field => expected_version, reason => invalid_field}]);
        true when Expected =/= ActiveVersion ->
            log_rejection(State, validating, [
                #{field => expected_version, reason => stale_version}
            ]),
            {{error, {version_conflict, ActiveVersion}}, State#{
                phase => terminal, outcome => rejected
            }};
        true ->
            case is_positive_version(Target) of
                false ->
                    reject(State, validating, [
                        #{field => target_version, reason => invalid_field}
                    ]);
                true ->
                    rollback_target(Expected, Target, State)
            end
    end.

rollback_target(Expected, Target, State) ->
    case rollback_document(Target, State) of
        {ok, Document} ->
            OperationalDocument = maps:without(
                [<<"version">>, <<"sha256">>, <<"history">>], Document
            ),
            {Reply, State1} = apply_change(
                Expected, OperationalDocument, State#{rollback_source => Target}
            ),
            FinalReply =
                case Reply of
                    {ok, Result} when is_map(Result) ->
                        {ok, Result#{rollback_source => Target}};
                    _ ->
                        Reply
                end,
            {FinalReply, maps:remove(rollback_source, State1)};
        {error, _} ->
            reject(State, validating, [
                #{field => target_version, reason => unavailable_version}
            ])
    end.

rollback_document(Target, State) ->
    Snapshot = maps:get(active_snapshot, State),
    ActiveVersion = maps:get(version, Snapshot),
    case Target =:= ActiveVersion of
        true ->
            opendsc_config_store:document(Target, maps:get(operational, Snapshot));
        false ->
            case
                [
                    Document
                 || Document <- history_documents(State),
                    maps:get(<<"version">>, Document) =:= Target
                ]
            of
                [Document | _] ->
                    Store = maps:get(store, State),
                    case maps:is_key(Target, maps:get(version_identities, Store)) of
                        true ->
                            verify_known_document(
                                opendsc_config_store:load_version(Store, Target), State
                            );
                        false ->
                            case opendsc_config_store:verify(Document, stored) of
                                ok -> verify_known_document({ok, Document}, State);
                                {error, _} = Error -> Error
                            end
                    end;
                [] ->
                    case load_known_last_known_good(State) of
                        {ok, #{<<"version">> := Target} = Document} -> {ok, Document};
                        {ok, _} -> {error, #{reason => unavailable_version}};
                        {error, _} -> {error, #{reason => unavailable_version}}
                    end
            end
    end.

load_known_last_known_good(State) ->
    case
        verify_known_document(
            opendsc_config_store:load_last_known_good(maps:get(store, State)), State
        )
    of
        {ok, Document} = Result ->
            case
                lists:member(document_identity(Document), maps:get(last_known_good_contents, State)) andalso
                    legacy_recovery_usable(Document, State)
            of
                true -> Result;
                false -> {error, #{reason => invalid_last_known_good}}
            end;
        {error, _} = Error ->
            Error
    end.

legacy_recovery_usable(Document, State) ->
    case maps:get(<<"schema_version">>, Document, undefined) of
        1 ->
            case decode_legacy_recovery(Document, State) of
                {ok, _, _} -> true;
                {error, _} -> false
            end;
        _ ->
            false
    end.

decode_legacy_recovery(Document, State) ->
    Bootstrap = maps:get(bootstrap, State),
    Context = #{
        primary_identity => maps:get(origin_host, Bootstrap),
        application_modules => maps:get(application_modules, Bootstrap)
    },
    decode_startup_document(Document, Context, stored).

verify_known_document(
    {ok, #{<<"version">> := Version, <<"sha256">> := Digest} = Document}, State
) ->
    case maps:find(Version, maps:get(version_contents, State)) of
        {ok, Digest} -> {ok, Document};
        _ -> {error, #{reason => version_content_conflict}}
    end;
verify_known_document({error, _} = Error, _State) ->
    Error.

history_documents(State) ->
    Limit = maps:get(config_history_limit, maps:get(bootstrap, State), 10),
    lists:sublist(maps:get(history, State), max(0, Limit)).

prepare_valid_snapshot(Version, Operational, Bootstrap, Previous) ->
    Peers = maps:get(peers, Operational),
    {ok, Roles} = opendsc_roles:compile(maps:get(roles, Operational)),
    {ok, PartnerPolicies} = compile_screening(Operational),
    Dictionaries = maps:get(application_dictionaries, Bootstrap, #{
        0 => opendsc_routing:base_dictionary()
    }),
    Routing0 = opendsc_routing:compile(
        maps:get(routes, Operational),
        Peers,
        maps:get(default_route, Operational, undefined),
        Dictionaries
    ),
    Routing = Routing0#{application_modules => maps:get(application_modules, Bootstrap)},
    case maps:get(diagnostics, Routing) of
        [] ->
            {ok, #{
                schema_version => 2,
                version => Version,
                operational => Operational,
                routing => Routing,
                roles => Roles,
                partner_policies => PartnerPolicies,
                peer_revisions => peer_revisions(Peers, Operational, Bootstrap, Previous)
            }};
        Diagnostics ->
            {error, #{
                event => <<"config.snapshot_invalid">>,
                reason => route_compilation_failed,
                diagnostics => [
                    maps:with([index, reason], Diagnostic)
                 || Diagnostic <- Diagnostics
                ]
            }}
    end.

compile_screening(Operational) ->
    opendsc_screening:compile_partners(
        maps:get(partners, Operational),
        maps:get(peers, Operational),
        maps:get(routes, Operational),
        maps:get(default_route, Operational, undefined)
    ).

valid_operational(
    #{
        schema_version := Schema,
        peers := Peers,
        backends := Backends,
        routes := Routes,
        partners := Partners,
        roles := Roles,
        sctp_parameter_sets := ParameterSets
    } = Operational
) when
    is_list(Peers),
    is_list(Backends),
    is_list(Routes),
    is_list(Partners),
    is_list(Roles),
    is_map(ParameterSets),
    (Schema =:= 1 orelse Schema =:= 5)
->
    lists:all(
        fun
            (
                #{
                    id := Id,
                    origin_host := Host,
                    local_identity := LocalIdentity,
                    direction := Direction,
                    local_addresses := LocalAddresses,
                    local_port := LocalPort
                }
            ) ->
                is_binary(Id) andalso is_binary(Host) andalso is_binary(LocalIdentity) andalso
                    is_list(LocalAddresses) andalso LocalAddresses =/= [] andalso
                    is_integer(LocalPort) andalso LocalPort =< 65535 andalso
                    case Direction of
                        inbound -> LocalPort >= 1;
                        outbound -> LocalPort >= 0;
                        _ -> false
                    end;
            (_) ->
                false
        end,
        Peers
    ) andalso
        lists:all(
            fun
                (#{id := Id, module := Module, local_identity := Identity, applications := Apps}) ->
                    is_binary(Id) andalso is_atom(Module) andalso is_binary(Identity) andalso
                        is_list(Apps);
                (_) ->
                    false
            end,
            Backends
        ) andalso
        lists:all(
            fun
                (#{realm := Realm}) -> is_binary(Realm);
                (_) -> false
            end,
            Routes
        ) andalso
        valid_default_route(maps:get(default_route, Operational, undefined)) andalso
        valid_policy_data(Partners, Roles, Peers) andalso
        case maps:find(management_users, Operational) of
            error -> true;
            {ok, Users} -> necto_credentials:valid(Users)
        end;
valid_operational(_) ->
    false.

valid_default_route(undefined) -> true;
valid_default_route(#{}) -> true;
valid_default_route(_) -> false.

valid_policy_data(Partners, Roles, Peers) ->
    PeerIds = maps:from_list([{maps:get(id, Peer), Peer} || Peer <- Peers]),
    valid_roles(Roles) andalso
        valid_partners(Partners, PeerIds, #{}, #{}) andalso
        case opendsc_screening:compile_partners(Partners) of
            {ok, _} -> true;
            {error, _} -> false
        end.

valid_roles(Roles) ->
    lists:all(
        fun
            (#{realm := Realm, application_id := App, role := Role} = Mapping) ->
                lists:sort(maps:keys(Mapping)) =:=
                    [application_id, realm, role] andalso
                    opendsc_config_schema:valid_identity(Realm) andalso
                    is_integer(App, 0, 16#FFFFFFFF) andalso
                    (Role =:= relay orelse Role =:= proxy);
            (_) ->
                false
        end,
        Roles
    ) andalso
        case opendsc_roles:compile(Roles) of
            {ok, _} -> true;
            {error, _} -> false
        end.

valid_partners([], _, _, _) ->
    true;
valid_partners(
    [
        #{
            id := Id,
            peer_ids := PeerIds,
            inbound_origin_realms := Origins,
            outbound_destination_realms := Destinations,
            applications := Applications,
            commands := Commands,
            on_reject := Action,
            remove_avps := RemovalRules
        } = Partner
        | Rest
    ],
    ConfiguredPeerIds,
    SeenPartners,
    SeenPeers
) ->
    lists:sort(maps:keys(maps:without([origin_node_types, screening_mode], Partner))) =:=
        [
            applications,
            commands,
            id,
            inbound_origin_realms,
            on_reject,
            outbound_destination_realms,
            peer_ids,
            remove_avps
        ] andalso
        is_binary(Id) andalso byte_size(Id) > 0 andalso
        not maps:is_key(Id, SeenPartners) andalso
        is_list(PeerIds) andalso
        length(PeerIds) =:= length(lists:usort(PeerIds)) andalso
        lists:all(
            fun(PeerId) ->
                is_binary(PeerId) andalso maps:is_key(PeerId, ConfiguredPeerIds) andalso
                    not maps:is_key(PeerId, SeenPeers)
            end,
            PeerIds
        ) andalso
        valid_realm_permissions(Origins) andalso
        valid_realm_permissions(Destinations) andalso
        valid_screening_mode(Partner, Origins, Destinations) andalso
        valid_integer_permissions(Applications, 16#FFFFFFFF) andalso
        valid_command_permissions(Commands, Applications) andalso
        valid_origin_node_types(
            maps:get(origin_node_types, Partner, []), PeerIds, ConfiguredPeerIds
        ) andalso
        valid_rejection_action(Action) andalso
        valid_removal_rules(RemovalRules, Applications, Commands) andalso
        valid_partners(
            Rest,
            ConfiguredPeerIds,
            SeenPartners#{Id => true},
            lists:foldl(fun(PeerId, Acc) -> Acc#{PeerId => true} end, SeenPeers, PeerIds)
        );
valid_partners(_, _, _, _) ->
    false.

valid_screening_mode(Partner, Origins, Destinations) ->
    case maps:find(screening_mode, Partner) of
        error -> true;
        {ok, enforce} -> true;
        {ok, allow_all} -> Origins =/= [] andalso Destinations =/= [];
        {ok, _} -> false
    end.

valid_origin_node_types(Entries, PeerIds, ConfiguredPeers) when is_list(Entries) ->
    lists:all(
        fun
            (#{origin_host := Host, node_type := Type} = Entry) ->
                lists:sort(maps:keys(Entry)) =:= [node_type, origin_host] andalso
                    opendsc_config_schema:valid_identity(Host) andalso
                    lists:member(Type, [mme, sgsn, combined]) andalso
                    lists:all(
                        fun(Id) ->
                            case maps:get(Id, ConfiguredPeers) of
                                #{origin_host := PeerHost, s6a_node_type := PeerType} ->
                                    opendsc_routing:identity_key(Host) =/=
                                        opendsc_routing:identity_key(PeerHost) orelse
                                        Type =:= PeerType;
                                _ ->
                                    true
                            end
                        end,
                        PeerIds
                    );
            (_) ->
                false
        end,
        Entries
    ) andalso
        length(Entries) =:=
            length(
                lists:usort([
                    opendsc_routing:identity_key(maps:get(origin_host, Entry))
                 || Entry <- Entries
                ])
            );
valid_origin_node_types(_, _, _) ->
    false.

valid_realm_permissions(Realms) when is_list(Realms) ->
    lists:all(fun opendsc_config_schema:valid_identity/1, Realms) andalso
        length(Realms) =:=
            length(lists:usort([opendsc_routing:identity_key(Realm) || Realm <- Realms]));
valid_realm_permissions(_) ->
    false.

valid_integer_permissions(Values, Max) when is_list(Values) ->
    lists:all(fun(Value) -> is_integer(Value, 0, Max) end, Values) andalso
        length(Values) =:= length(lists:usort(Values));
valid_integer_permissions(_, _) ->
    false.

valid_command_permissions(Values, Applications) when is_list(Values) ->
    length(Values) =:= length(lists:usort(Values)) andalso
        lists:all(
            fun
                (#{application_id := Id, command_code := Code} = Scope) ->
                    lists:sort(maps:keys(Scope)) =:= [application_id, command_code] andalso
                        lists:member(Id, Applications) andalso
                        is_integer(Id, 0, 16#FFFFFFFF) andalso is_integer(Code, 0, 16#FFFFFF);
                (Code) ->
                    is_integer(Code, 0, 16#FFFFFF)
            end,
            Values
        );
valid_command_permissions(_, _) ->
    false.

valid_rejection_action(#{action := discard} = Action) ->
    maps:keys(Action) =:= [action];
valid_rejection_action(#{action := answer, result_code := Code} = Action) ->
    lists:sort(maps:keys(Action)) =:= [action, result_code] andalso
        (is_integer(Code, 3000, 3999) orelse is_integer(Code, 5000, 5999));
valid_rejection_action(_) ->
    false.

valid_removal_rules(Rules, Applications, Commands) when is_list(Rules) ->
    length(Rules) =:= length(lists:usort(Rules)) andalso
        lists:all(
            fun
                (
                    #{
                        application_id := 16777251,
                        command_code := CommandCode,
                        max_depth := MaxDepth,
                        path := [#{vendor_id := 0, code := 301}]
                    } = Rule
                ) ->
                    lists:sort(maps:keys(Rule)) =:=
                        [application_id, command_code, max_depth, path] andalso
                        is_integer(CommandCode, 316, 323) andalso
                        is_integer(MaxDepth, 1, 8) andalso
                        lists:member(16777251, Applications) andalso
                        (lists:member(CommandCode, Commands) orelse
                            lists:member(
                                #{
                                    application_id => 16777251,
                                    command_code => CommandCode
                                },
                                Commands
                            ));
                (_) ->
                    false
            end,
            Rules
        );
valid_removal_rules(_, _, _) ->
    false.

valid_previous(undefined) ->
    true;
valid_previous(
    #{
        schema_version := 2,
        version := Version,
        operational := Operational,
        routing := Routing,
        roles := Roles,
        partner_policies := PartnerPolicies,
        peer_revisions := Revisions
    } = Previous
) when is_integer(Version), Version > 0, is_map(Routing), is_map(Revisions) ->
    Peers = maps:get(peers, Operational, []),
    lists:sort(maps:keys(Previous)) =:=
        [
            operational,
            partner_policies,
            peer_revisions,
            roles,
            routing,
            schema_version,
            version
        ] andalso
        valid_operational(Operational) andalso
        maps:get(diagnostics, Routing, invalid) =:= [] andalso
        {ok, Roles} =:= opendsc_roles:compile(maps:get(roles, Operational)) andalso
        {ok, PartnerPolicies} =:= compile_screening(Operational) andalso
        maps:size(Revisions) =:= length(Peers) andalso
        lists:all(
            fun
                (#{id := Id}) ->
                    is_binary(Id) andalso is_reference(maps:get(Id, Revisions, undefined));
                (_) ->
                    false
            end,
            Peers
        );
valid_previous(_) ->
    false.

previous_version(undefined) -> 0;
previous_version(#{version := Version}) -> Version.

peer_revisions(Peers, Operational, Bootstrap, Previous) ->
    {PreviousPeers, PreviousRevisions} =
        case Previous of
            #{operational := #{peers := OldPeers}, peer_revisions := OldRevisions} ->
                {maps:from_list([{maps:get(id, Peer), Peer} || Peer <- OldPeers]), OldRevisions};
            undefined ->
                {#{}, #{}}
        end,
    PreviousOperational =
        case Previous of
            #{operational := PreviousOperationalValue} -> PreviousOperationalValue;
            undefined -> #{diameter_timer_sets => #{}}
        end,
    maps:from_list([
        begin
            Id = maps:get(id, Peer),
            Revision =
                case {maps:find(Id, PreviousPeers), maps:find(Id, PreviousRevisions)} of
                    {{ok, PreviousPeer}, {ok, Existing}} when is_reference(Existing) ->
                        case
                            Peer =:= PreviousPeer andalso
                                effective_timer_values(Peer, Operational, Bootstrap) =:=
                                    effective_timer_values(
                                        PreviousPeer, PreviousOperational, Bootstrap
                                    )
                        of
                            true -> Existing;
                            false -> make_ref()
                        end;
                    _ ->
                        make_ref()
                end,
            {Id, Revision}
        end
     || Peer <- Peers
    ]).

-ifdef(TEST).
-doc "Expose the warm action plan to focused tests only. Introduced in 0.1.0. Unreleased F10 test helper.".
test_warm_plan(Active, Snapshot, Bootstrap) ->
    warm_plan(Active, Snapshot, Bootstrap).

-doc "Expose effective peer timer resolution to focused tests only. Introduced in 0.1.0. Unreleased F10 test helper.".
test_effective_timer_values(Peer, Operational, Bootstrap) ->
    effective_timer_values(Peer, Operational, Bootstrap).
-endif.

effective_timer_values(Peer, Operational, Bootstrap) ->
    Profile =
        case maps:find(diameter_timer_set, Peer) of
            {ok, Name} ->
                maps:get(Name, maps:get(diameter_timer_sets, Operational, #{}), #{});
            error ->
                #{}
        end,
    #{
        tc_ms => maps:get(tc_ms, Profile, maps:get(tc_ms, Bootstrap)),
        tw_ms => maps:get(tw_ms, Profile, maps:get(tw_ms, Bootstrap)),
        capx_timeout_ms =>
            maps:get(capx_timeout_ms, Profile, maps:get(capx_timeout_ms, Bootstrap)),
        dpa_timeout_ms =>
            maps:get(dpa_timeout_ms, Profile, maps:get(dpa_timeout_ms, Bootstrap))
    }.

-doc "Validate bootstrap values without creating resources. Introduced in 0.1.0. Unreleased F10 addition.".
-spec bootstrap(map()) -> {ok, config()} | {error, map()}.
bootstrap(Input) -> opendsc_config_schema:bootstrap(Input).

-doc "Preflight startup through verified source selection without publishing a snapshot or starting services. The authority revalidates the protected store on every start. Introduced in 0.1.0.".
-spec prepare_bootstrap(map(), map()) -> {ok, config()} | {error, term()}.
prepare_bootstrap(Environment, Store) ->
    case startup_initial_state(Environment, Store) of
        {ok, State} -> {ok, maps:get(bootstrap, State)};
        {error, _} = Error -> Error
    end.

-doc "Validate local DOIC bootstrap settings through the DRA configuration schema.".
-spec local_doic_bootstrap(map()) -> {ok, map()} | {error, map()}.
local_doic_bootstrap(Input) ->
    opendsc_config_schema:local_doic_bootstrap(Input).

-doc "Validate F5 history paths against the actual release root. Introduced in 0.1.0. Unreleased F10 addition.".
-spec alarm_history(map(), file:filename_all() | undefined) -> {ok, map()} | {error, map()}.
alarm_history(Input, Root) -> opendsc_config_schema:alarm_history(Input, Root).

-doc "Open and recover the durable audit sequence from the configuration store.".
-spec open_audit_sequence(file:filename_all(), file:filename_all(), non_neg_integer()) ->
    {ok, non_neg_integer(), map()} | {error, map()}.
open_audit_sequence(Directory, Release, JournalHigh) ->
    opendsc_config_store:open_audit_sequence(Directory, Release, JournalHigh).

-doc "Durably reserve the next audit sequence through the configuration store.".
-spec reserve_audit_sequence(map(), pos_integer()) -> {ok, map()} | {error, map()}.
reserve_audit_sequence(Store, Sequence) ->
    opendsc_config_store:reserve_audit_sequence(Store, Sequence).

-doc "Strictly decode peer-local endpoint definitions; no separate inbound listener catalogue is required. Introduced in 0.1.0. Unreleased F10 addition.".
-spec decode(binary() | iolist() | map()) -> {ok, [peer()], []} | {error, map()}.
decode(Data) -> decode(Data, #{}).

-doc "Strictly decode peers with explicit trusted bootstrap context; endpoint values remain peer-local. Introduced in 0.1.0. Unreleased F10 addition.".
-spec decode(binary() | iolist() | map(), opendsc_config_schema:context()) ->
    {ok, [peer()], []} | {error, map()}.
decode(Data, Context) -> opendsc_config_schema:decode_peers(Data, Context).

-doc "Strictly read peer-local endpoint definitions; missing files are errors and no listener catalogue is required. Introduced in 0.1.0. Unreleased F10 addition.".
-spec read_peers(file:filename_all()) -> {ok, [peer()], [map()]} | {error, map()}.
read_peers(Path) -> read_peers(Path, #{}).

-doc "Strictly read peers with explicit trusted bootstrap context; endpoint values remain peer-local. Introduced in 0.1.0. Unreleased F10 addition.".
-spec read_peers(file:filename_all(), opendsc_config_schema:context()) ->
    {ok, [peer()], [map()]} | {error, map()}.
read_peers(Path, Context) -> opendsc_config_schema:read_peers(Path, Context).

-doc "Strictly decode operational contents with peer-local endpoints and no required listener catalogue. Introduced in 0.1.0. Unreleased F10 addition.".
-spec decode_operational(binary() | iolist() | map()) ->
    {ok, operational(), []} | {error, map()}.
decode_operational(Data) -> decode_operational(Data, #{}).

-doc "Decode a complete document with explicit trusted bootstrap context; peer endpoints remain local fields. Introduced in 0.1.0. Unreleased F10 addition.".
-spec decode_operational(binary() | iolist() | map(), opendsc_config_schema:context()) ->
    {ok, operational(), []} | {error, map()}.
decode_operational(Data, Context) -> opendsc_config_schema:decode_operational(Data, Context).

-doc "Strictly read peer-local operational contents without a listener catalogue; missing files are errors. Introduced in 0.1.0. Unreleased F10 addition.".
-spec read_operational(file:filename_all()) ->
    {ok, operational(), [map()]} | {error, map()}.
read_operational(Path) -> read_operational(Path, #{}).

-doc "Read a complete document with explicit trusted bootstrap context and no missing-file fallback. Introduced in 0.1.0. Unreleased F10 addition.".
-spec read_operational(file:filename_all(), opendsc_config_schema:context()) ->
    {ok, operational(), [map()]} | {error, map()}.
read_operational(Path, Context) -> opendsc_config_schema:read_operational(Path, Context).

-doc "Check the configured Diameter identity syntax and size policy. Introduced in 0.1.0. Unreleased F10 addition.".
-spec valid_identity(term()) -> boolean().
valid_identity(Value) -> opendsc_config_schema:valid_identity(Value).

-doc "Lowercase an already validated Diameter identity. Introduced in 0.1.0. Unreleased F10 addition.".
-spec identity(binary()) -> binary().
identity(Bin) -> opendsc_config_schema:identity(Bin).

-doc "Carry an observed Diameter host without changing its bytes; admission validates it. Introduced in 0.1.0. Unreleased F10 addition.".
-spec diameter_host(binary()) -> host().
diameter_host(Bin) -> opendsc_config_schema:diameter_host(Bin).

-doc "Carry an observed Diameter realm without changing its bytes; admission validates it. Introduced in 0.1.0. Unreleased F10 addition.".
-spec diameter_realm(binary()) -> realm().
diameter_realm(Bin) -> opendsc_config_schema:diameter_realm(Bin).

-doc "Lowercase a validated host while preserving its opaque identifier type. Introduced in 0.1.0. Unreleased F10 addition.".
-spec identity_host(host()) -> host().
identity_host(Bin) -> opendsc_config_schema:identity_host(Bin).

-doc "Lowercase a validated realm while preserving its opaque identifier type. Introduced in 0.1.0. Unreleased F10 addition.".
-spec identity_realm(realm()) -> realm().
identity_realm(Bin) -> opendsc_config_schema:identity_realm(Bin).

-doc "Return the authoritative bootstrap/operational metadata. Introduced in 0.1.0. Unreleased F10 addition.".
-spec schema() -> [map()].
schema() -> opendsc_config_schema:schema().

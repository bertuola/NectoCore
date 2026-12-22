-module(opendsc).
-moduledoc <<
    "Public lifecycle, peer-view, audit-history and outbound-request API.\n\n",
    "## Configuration\n\n",
    "| Parameter | Source | Type | Default | Valid values | Change class | Effect |\n",
    "| --- | --- | --- | --- | --- | --- | --- |\n",
    "| backends | peer_file | Array of backend bindings | [] | Each binding names one existing backend module, local identity, application IDs and bounded callback/duplicate policy | cold | document rejection |\n",
    "| global.origin_realm | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | warm | document rejection |\n",
    "| peers[].local_identity | peer_file | Diameter identity | primary identity | Existing primary or backend-hosted identity; changing an existing peer assignment is cold | warm/cold | document rejection |\n",
    "    | application_modules | bootstrap | Application-Id to OTP alias/dictionary map | S6a, S13, and Sh | Each entry has a unique atom alias and a loaded release dictionary module exporting msg_header/1 and msg_name/2; every backend Application-Id must be mapped | cold | startup failure |\n",
    "\n",
    "`request/5` uses the active backend and route configuration."
>>.
-include_lib("diameter/include/diameter.hrl").
%% Diameter map-format messages are intentionally improper lists with a map tail.
-dialyzer({nowarn_function, diameter_message/2}).
-export([
    start/0,
    stop/0,
    status/0,
    in_flight/0,
    request/5,
    audit_history/1,
    peers/0,
    metrics_snapshot/0,
    start_capture/4,
    stop_capture/3,
    capture_info/1
]).
-export_type([readiness_reason/0]).
-export_type([request_options/0, request_result/0]).

-doc "Finite readiness reason codes exposed by `status/0`; values never contain operator paths or payloads. Introduced in 0.1.0.".
-type readiness_reason() :: startup_in_progress | shutting_down | startup_failed.
-doc "Options accepted by `request/5`; timeout is bounded to 100-300000 milliseconds.".
-type request_options() :: [{timeout, pos_integer()}].
-doc "Successful request answer or an explicit failure reason.".
-type request_result() :: {ok, necto_diameter_backend:message()} | {error, term()}.
-doc "Capture mode accepted by the audited capture provider.".
-type capture_mode() :: masked | unmasked_subscriber_ids.

-doc "Start OpenDSC and its OTP dependencies, returning only after configuration startup enables dispatch; repeated start is idempotent. Introduced in 0.1.0.".
-spec start() -> ok | {error, term()}.
start() ->
    case application:ensure_all_started(opendsc) of
        {ok, _} ->
            await_dispatch_ready(erlang:monotonic_time(millisecond) + 30000);
        {error, Reason} ->
            case necto_core_log:registered() of
                true ->
                    necto_core_log:emit(<<"diameter.integration.error">>, #{
                        reason => startup_failed
                    });
                false ->
                    ok
            end,
            {error, Reason}
    end.

await_dispatch_ready(Deadline) ->
    case whereis(necto_config_guard) of
        undefined ->
            wait_for_dispatch(Deadline);
        _ ->
            case guard_dispatch_allowed() of
                true ->
                    ok;
                false ->
                    wait_for_dispatch(Deadline)
            end
    end.

guard_dispatch_allowed() ->
    try necto_config_guard:dispatch_allowed() of
        Allowed -> Allowed
    catch
        exit:{noproc, _} -> false;
        exit:{normal, _} -> false;
        exit:{timeout, _} -> false
    end.

wait_for_dispatch(Deadline) ->
    case Deadline - erlang:monotonic_time(millisecond) of
        Remaining when Remaining > 0 ->
            timer:sleep(min(10, Remaining)),
            await_dispatch_ready(Deadline);
        _ ->
            necto_core_log:emit(<<"diameter.integration.error">>, #{
                reason => startup_confirmation_failed
            }),
            {error, startup_confirmation_timeout}
    end.

-doc "Disconnect peers and stop only OpenDSC, preserving shared dependencies. Introduced in 0.1.0.".
-spec stop() -> ok | {error, term()}.
stop() ->
    case whereis(opendsc_service) of
        undefined ->
            stop_application();
        _ ->
            case opendsc_service:stop() of
                ok -> stop_application();
                {error, _} = Error -> Error
            end
    end.

stop_application() ->
    case application:stop(opendsc) of
        {error, {not_started, opendsc}} ->
            ok;
        {error, _} = Error ->
            necto_core_log:emit(<<"diameter.integration.error">>, #{
                reason => application_stop_failed
            }),
            Error;
        ok ->
            ok
    end.

-doc "Return the local liveness, readiness, lifecycle phase, and bounded readiness reason codes. Returns `{error, not_started}` when the lifecycle owner is unavailable. Introduced in 0.1.0.".
-spec status() ->
    {ok, #{
        liveness := alive,
        readiness := ready | not_ready,
        phase := starting | ready | stopping | stopped,
        reasons := [readiness_reason()]
    }}
    | {error, not_started}.
status() ->
    case necto_lifecycle:status() of
        {error, not_started} ->
            {error, not_started};
        Status ->
            {ok, maps:with([liveness, readiness, phase, reasons], Status)}
    end.

-doc "Return the number of admitted application requests without changing admission behavior. Introduced in 0.1.0.".
-spec in_flight() -> {ok, non_neg_integer()} | {error, not_started}.
in_flight() ->
    necto_lifecycle:in_flight().

-doc """
Start a finite capture for one configured peer. `OwnerId` and `Mode` must
come from the authenticated management operation; unmasked mode is restricted
to an audited administrator action. A masked duration of `undefined` selects
the documented 60-second default. Introduced in 0.1.0.
""".
-spec start_capture(binary(), binary(), capture_mode(), pos_integer() | undefined) ->
    {ok, map()} | {error, term()}.
start_capture(PeerId, OwnerId, Mode, DurationMs) ->
    opendsc_capture:start_capture(PeerId, OwnerId, Mode, DurationMs).

-doc """
Stop a capture for its authenticated owner or an administrator-authorized
override. `IsAdministrator` is trusted adapter state, never request input.
Introduced in 0.1.0.
""".
-spec stop_capture(binary(), binary(), boolean()) -> {ok, map()} | {error, term()}.
stop_capture(CaptureId, OwnerId, IsAdministrator) ->
    opendsc_capture:stop_capture(CaptureId, OwnerId, IsAdministrator).

-doc """
Read authoritative owner and masking metadata for a capture through the
trusted management provider. The HTTP API does not expose this information.
Introduced in 0.1.0.
""".
-spec capture_info(binary()) -> {ok, map()} | {error, term()}.
capture_info(CaptureId) ->
    opendsc_capture:capture_info(CaptureId).

-doc """
Return all configured peers with allowlisted configuration and observed live
state under one F10 version. The configured view includes its persisted
`enabled` flag and a separate `administrative_state`; disabled peers always
have observed `disconnected` state. Registry state is serialized and connected
status also requires public OTP Diameter liveness for the current peer revision.
Configuration or owner changes during collection return `configuration_changed`;
missing services/registry return `unavailable`, never fabricated disconnected
peers. This is an observation, not a connection reservation. Each public owner
call has its normal bounded timeout; adapters must also bound their whole call.
A connected peer also reports `negotiated_applications` (`local`, `remote`
and `common` values from its CER/CEA exchange). Registered Application-Ids
are rendered as lowercase aliases (`s6d` uses `s6a`); unknown ids remain
numeric. No other capability field is exposed.
No token, socket, owner PID or protocol payload is exposed.
Introduced in 0.1.0. F15 addition.
""".
-spec peers() ->
    {ok, #{version := pos_integer(), items := [map()]}}
    | {error, not_started | not_ready | unavailable | configuration_changed}.
peers() ->
    case peer_view_sources() of
        {undefined, _, _} ->
            {error, not_started};
        {Config, Registry, Service} = Sources when
            is_pid(Config), is_pid(Registry), is_pid(Service)
        ->
            try
                collect_peer_views(Sources)
            catch
                exit:{_, {gen_server, call, _}} -> {error, unavailable}
            end;
        _ ->
            {error, unavailable}
    end.

-doc """
Return one version-consistent, privacy-bounded snapshot for observability.
Only configured peer IDs, application aliases, dictionary command names, fixed peer states, alarm
severity counts and the configuration version are included. Source failures
are tagged and never replaced with empty snapshots. Introduced in 0.1.0.
""".
-spec metrics_snapshot() ->
    {ok, #{
        version := pos_integer(),
        configured_peer_ids := [binary()],
        application_aliases := [atom()],
        command_names := [binary()],
        peer_states := [map()],
        alarm_counts := map()
    }}
    | {error, {snapshot_unavailable, configuration | peers | alarms}}.
metrics_snapshot() ->
    case opendsc_config:snapshot() of
        {ok, #{
            version := Version,
            routing := #{application_modules := ApplicationModules},
            operational := #{peers := ConfiguredPeers}
        }} ->
            metrics_peer_snapshot(
                Version, ConfiguredPeers, ApplicationModules
            );
        _ ->
            {error, {snapshot_unavailable, configuration}}
    end.

metrics_peer_snapshot(Version, ConfiguredPeers, ApplicationModules) ->
    case peers() of
        {ok, #{version := Version, items := PeerViews}} ->
            case metrics_peer_states(PeerViews) of
                {ok, PeerStates} ->
                    metrics_alarm_snapshot(
                        Version, ConfiguredPeers, ApplicationModules, PeerStates
                    );
                error ->
                    {error, {snapshot_unavailable, peers}}
            end;
        _ ->
            {error, {snapshot_unavailable, peers}}
    end.

metrics_alarm_snapshot(Version, ConfiguredPeers, ApplicationModules, PeerStates) ->
    case necto_alarm:active() of
        Alarms when is_list(Alarms) ->
            case metrics_alarm_counts(Alarms) of
                {ok, AlarmCounts} ->
                    case
                        {
                            necto_metrics:command_names(ApplicationModules),
                            opendsc_config:snapshot()
                        }
                    of
                        {{ok, CommandNames}, {ok, #{version := Version}}} ->
                            {ok, #{
                                version => Version,
                                configured_peer_ids => [
                                    maps:get(id, Peer)
                                 || Peer <- ConfiguredPeers
                                ],
                                application_aliases => [
                                    maps:get(alias, Application)
                                 || Application <- maps:values(ApplicationModules)
                                ],
                                command_names => CommandNames,
                                peer_states => PeerStates,
                                alarm_counts => AlarmCounts
                            }};
                        _ ->
                            {error, {snapshot_unavailable, configuration}}
                    end;
                error ->
                    {error, {snapshot_unavailable, alarms}}
            end;
        _ ->
            {error, {snapshot_unavailable, alarms}}
    end.

metrics_peer_states(PeerViews) when is_list(PeerViews) ->
    try
        {ok, [
            #{peer_id => maps:get(id, maps:get(configured, Peer)), state => maps:get(state, Peer)}
         || Peer <- PeerViews
        ]}
    catch
        error:{badkey, _} -> error
    end.

metrics_alarm_counts(Alarms) ->
    Initial = #{critical => 0, major => 0, minor => 0, warning => 0},
    lists:foldl(
        fun
            (#{severity := Severity}, {ok, Counts}) when is_map_key(Severity, Counts) ->
                {ok, Counts#{Severity := maps:get(Severity, Counts) + 1}};
            (_, _) ->
                error
        end,
        {ok, Initial},
        Alarms
    ).

peer_view_sources() ->
    {whereis(opendsc_config), whereis(opendsc_registry), whereis(opendsc_service)}.

collect_peer_views(Sources) ->
    case opendsc_config:snapshot() of
        {ok, #{version := Version, operational := #{peers := Peers}, peer_revisions := Revisions}} ->
            case opendsc_service:peer_connections() of
                {ok, Live} ->
                    case opendsc_registry:peer_snapshot(Peers, Revisions, Live) of
                        {ok, Views} ->
                            case {peer_view_sources(), opendsc_config:snapshot()} of
                                {Sources, {ok, #{version := Version}}} ->
                                    {ok, #{
                                        version => Version,
                                        items => [peer_view_aliases(View) || View <- Views]
                                    }};
                                _ ->
                                    {error, configuration_changed}
                            end;
                        {error, _} = Error ->
                            Error
                    end;
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end.

peer_view_aliases(#{negotiated_applications := Applications} = View) ->
    View#{
        negotiated_applications := maps:map(
            fun(_Direction, Ids) -> [peer_application_alias(Id) || Id <- Ids] end,
            Applications
        )
    };
peer_view_aliases(View) ->
    View.

peer_application_alias(16#FFFFFFFF) ->
    <<"relay">>;
peer_application_alias(16777216) ->
    <<"cx">>;
peer_application_alias(16777217) ->
    <<"sh">>;
peer_application_alias(16777251) ->
    <<"s6a">>;
peer_application_alias(16777252) ->
    <<"s13">>;
peer_application_alias(16777255) ->
    <<"slg">>;
peer_application_alias(Id) when is_integer(Id), Id >= 0, Id =< 16#FFFFFFFF ->
    Id.

-doc """
Read the dedicated persistent audit journal with bounded `limit`, opaque
`cursor` and `timeout` options documented by `necto_audit:history/1`.
Unavailable, unreadable, corrupt or unsynchronized stores fail explicitly.
This trusted local API does not authenticate tokens; REST/CLI callers require
administrator authorization and synchronized auditing of the history read.
Introduced in 0.1.0. F15 addition.
""".
-spec audit_history(term()) -> {ok, map()} | {error, atom()}.
audit_history(Options) ->
    necto_audit:history(Options).

-doc """
Originate a synchronous request through the selected hosted identity's
configured application and routes. Caller-provided Origin-Host and
Origin-Realm are replaced with the configured local identity and realm.
Introduced in 0.1.0.
""".
-spec request(binary(), atom(), atom(), necto_diameter_backend:message(), request_options()) ->
    request_result().
request(LocalIdentity, Application, Command, [Command | Avps], Opts) when
    is_binary(LocalIdentity), is_atom(Application), is_atom(Command), is_map(Avps)
->
    case request_timeout(Opts) of
        {ok, Timeout} ->
            request_with_runtime(LocalIdentity, Application, Command, Avps, Timeout);
        {error, _} = Error ->
            Error
    end;
request(_LocalIdentity, _Application, _Command, _Message, _Opts) ->
    {error, invalid_request}.

request_timeout(Opts) when is_list(Opts) ->
    case proplists:unfold(Opts) of
        [{timeout, Timeout}] when is_integer(Timeout), Timeout >= 100, Timeout =< 300000 ->
            {ok, Timeout};
        [] ->
            {ok, 5000};
        _ ->
            {error, invalid_options}
    end;
request_timeout(_) ->
    {error, invalid_options}.

request_with_runtime(LocalIdentity, Application, Command, Avps, Timeout) ->
    case whereis(opendsc_config) of
        undefined ->
            {error, not_started};
        _ ->
            case opendsc_config:runtime_config() of
                {ok, Config, Operational, _PeerRevisions} ->
                    request_with_config(
                        LocalIdentity, Application, Command, Avps, Timeout, Config, Operational
                    );
                {error, Reason} ->
                    {error, Reason}
            end
    end.

request_with_config(LocalIdentity, Application, Command, Avps, Timeout, Config, Operational) ->
    case application_binding(Application, Config) of
        {ok, ApplicationId, Dictionary} ->
            case application_request_code(Dictionary, Command, ApplicationId) of
                {ok, Code} ->
                    IdentityKey = opendsc_routing:identity_key(LocalIdentity),
                    case
                        backend_binding(
                            IdentityKey, ApplicationId, maps:get(backends, Operational, [])
                        )
                    of
                        {ok, Backend} ->
                            service_request(
                                LocalIdentity,
                                Application,
                                Dictionary,
                                Command,
                                Avps,
                                Timeout,
                                Config,
                                Backend,
                                ApplicationId,
                                Code
                            );
                        error ->
                            {error, unsupported_application}
                    end;
                {error, _} = Error ->
                    Error
            end;
        error ->
            {error, unsupported_application}
    end.

service_request(
    LocalIdentity,
    Application,
    Dictionary,
    Command,
    Avps,
    Timeout,
    Config,
    Backend,
    ApplicationId,
    Code
) ->
    case opendsc_service:service_for_identity(LocalIdentity) of
        {ok, Service} ->
            Message = diameter_message(
                Command,
                Avps#{
                    'Origin-Host' => LocalIdentity,
                    'Origin-Realm' => maps:get(origin_realm, Config)
                }
            ),
            case encode_application_request(Dictionary, ApplicationId, Message) of
                {ok, Packet} ->
                    RequestStarted = erlang:monotonic_time(microsecond),
                    MetricDimensions = outbound_metric_dimensions(Application, Command),
                    telemetry:execute(
                        [opendsc, diameter, request],
                        #{count => 1},
                        MetricDimensions
                    ),
                    Result = tracked_backend_request(
                        Service, LocalIdentity, Application, Dictionary, Packet, Timeout
                    ),
                    emit_outbound_answer_metrics(Result, MetricDimensions, RequestStarted),
                    necto_core_log:emit(<<"backend.request.sent">>, #{
                        backend_id => maps:get(id, Backend),
                        application_id => ApplicationId,
                        command_code => Code,
                        outcome => outbound_outcome(Result)
                    }),
                    Result;
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end.

outbound_metric_dimensions(Application, Command) ->
    case opendsc_config:snapshot() of
        {ok, #{
            routing := #{application_modules := Modules},
            operational := #{peers := Peers}
        }} ->
            necto_metrics:normalize_dimensions(
                #{
                    peer_id => <<"unknown">>,
                    application => Application,
                    command => Command
                },
                #{
                    peer_ids => [maps:get(id, Peer) || Peer <- Peers],
                    applications => [
                        maps:get(alias, Module)
                     || Module <- maps:values(Modules)
                    ],
                    commands => [Command]
                }
            );
        _ ->
            necto_metrics:normalize_dimensions(#{}, #{
                peer_ids => [],
                applications => [],
                commands => []
            })
    end.

emit_outbound_answer_metrics({ok, [_Command | Avps]}, Dimensions, Started) when
    is_map(Avps)
->
    ResultClass = necto_metrics:result_code_class(maps:get('Result-Code', Avps, undefined)),
    Tags = Dimensions#{result_code_class => ResultClass},
    telemetry:execute([opendsc, diameter, answer], #{count => 1}, Tags),
    Duration = max(0, erlang:monotonic_time(microsecond) - Started) / 1000000,
    telemetry:execute(
        [opendsc, diameter, answer_latency],
        #{duration => Duration},
        Tags
    );
emit_outbound_answer_metrics(_, _, _) ->
    ok.

application_binding(Application, Config) ->
    case
        [
            {ApplicationId, Binding}
         || {ApplicationId, #{alias := Alias} = Binding} <-
                maps:to_list(maps:get(application_modules, Config)),
            Alias =:= Application
        ]
    of
        [{ApplicationId, #{dictionary := Dictionary}}] ->
            {ok, ApplicationId, Dictionary};
        _ ->
            error
    end.

application_request_code(Dictionary, Command, ApplicationId) ->
    try Dictionary:msg_header(Command) of
        {Code, Flags, ApplicationId} when Flags band 128 =/= 0 ->
            {ok, Code};
        _ ->
            {error, unsupported_command}
    catch
        error:badarg -> {error, unsupported_command};
        error:function_clause -> {error, unsupported_command}
    end.

encode_application_request(Dictionary, ApplicationId, Message) ->
    case ApplicationId =:= 16777216 andalso not valid_cx_originated_request(Message) of
        true ->
            {error, invalid_message};
        false ->
            encode_application_request_message(Dictionary, ApplicationId, Message)
    end.

encode_application_request_message(Dictionary, ApplicationId, Message) ->
    try diameter_codec:encode(Dictionary, Message) of
        #diameter_packet{bin = Wire} when is_binary(Wire) ->
            Packet = diameter_codec:decode(Dictionary, Wire),
            case valid_application_request(Packet, ApplicationId) of
                true ->
                    case ApplicationId of
                        16777251 ->
                            case necto_diameter_s6a_validation:validate(Packet, request) of
                                ok -> {ok, Packet};
                                {error, #{result_code := Code}} -> {error, {invalid_message, Code}}
                            end;
                        16777216 ->
                            case necto_diameter_cx_validation:validate(Packet, request, proxy) of
                                ok -> {ok, Packet};
                                {error, #{result_code := Code}} -> {error, {invalid_message, Code}}
                            end;
                        16777255 ->
                            case necto_diameter_slg_validation:validate(Packet, request) of
                                ok -> {ok, Packet};
                                {error, #{result_code := Code}} -> {error, {invalid_message, Code}}
                            end;
                        _ ->
                            {ok, Packet}
                    end;
                false ->
                    {error, invalid_message}
            end
    catch
        error:badarg -> {error, invalid_message};
        error:function_clause -> {error, invalid_command};
        error:{badmatch, _} -> {error, invalid_message}
    end.

valid_cx_originated_request([Command | Avps]) when is_map(Avps) ->
    has_nonempty_binary('Destination-Host', Avps) andalso
        valid_cx_push_fields(Command, Avps);
valid_cx_originated_request(_) ->
    false.

valid_cx_push_fields('RTR', Avps) ->
    has_nonempty_binary('User-Name', Avps) andalso maps:is_key('Deregistration-Reason', Avps);
valid_cx_push_fields('PPR', Avps) ->
    has_nonempty_binary('User-Name', Avps) andalso
        has_nonempty_value('User-Data', Avps);
valid_cx_push_fields(_, _) ->
    true.

has_nonempty_binary(Key, Avps) ->
    case maps:get(Key, Avps, undefined) of
        Value when is_binary(Value), byte_size(Value) > 0 -> true;
        _ -> false
    end.

has_nonempty_value(Key, Avps) ->
    case maps:get(Key, Avps, undefined) of
        Value when is_binary(Value), byte_size(Value) > 0 -> true;
        [Value | _] when is_binary(Value), byte_size(Value) > 0 -> true;
        _ -> false
    end.

valid_application_request(
    #diameter_packet{
        header = #diameter_header{application_id = ApplicationId, is_request = true},
        errors = Errors
    },
    ApplicationId
) ->
    Errors =:= false orelse Errors =:= [];
valid_application_request(_, _) ->
    false.

tracked_backend_request(Service, LocalIdentity, Application, Dictionary, Packet, Timeout) ->
    RequestRef = make_ref(),
    case necto_lifecycle:admit_request(RequestRef) of
        ok ->
            Result =
                case
                    opendsc_diameter_cb:backend_request(
                        Service,
                        LocalIdentity,
                        RequestRef,
                        Packet,
                        Timeout,
                        Application,
                        Dictionary
                    )
                of
                    #diameter_packet{msg = Answer} -> {ok, Answer};
                    {error, _} = Error -> Error
                end,
            Outcome =
                case Result of
                    {ok, _} -> answer;
                    _ -> error
                end,
            case necto_lifecycle:complete_request(RequestRef, Outcome) of
                ok -> Result;
                {error, deadline_expired} -> {error, timeout};
                {error, Reason} -> {error, {request_completion_failed, Reason}}
            end;
        {error, Reason} ->
            {error, Reason}
    end.

-spec outbound_outcome(term()) -> answer | error.
outbound_outcome({ok, _Answer}) ->
    answer;
outbound_outcome({error, _Reason}) ->
    error.

-spec diameter_message(atom(), map()) -> necto_diameter_backend:message().
diameter_message(Name, Avps) ->
    [Name | Avps].

backend_binding(_IdentityKey, _ApplicationId, []) ->
    error;
backend_binding(IdentityKey, ApplicationId, [
    #{local_identity := Identity, applications := Applications} = Backend | Rest
]) ->
    case
        opendsc_routing:identity_key(Identity) =:= IdentityKey andalso
            lists:member(ApplicationId, Applications)
    of
        true -> {ok, Backend};
        false -> backend_binding(IdentityKey, ApplicationId, Rest)
    end.

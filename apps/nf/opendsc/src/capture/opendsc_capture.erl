-module(opendsc_capture).
-moduledoc """
Own one protected, quota-bounded Diameter capture and its retention lifecycle.

## Configuration

The supervisor starts this service after the Diameter and audit services. It
reads the protected capture directory, finite storage quota and retention
period from the committed configuration snapshot.

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
| --- | --- | --- | --- | --- | --- | --- |
| capture_directory | bootstrap | Absolute filesystem path | required | Protected local directory outside release artifacts; storage ownership and permissions are verified before capture | cold | startup failure |
| capture_storage_quota_bytes | bootstrap | Positive integer (bytes) | required | Finite positive quota; no default, capture disabled when absent | cold | startup failure |
| capture_retention_ms | bootstrap | Integer (ms) | 86400000 | 1 through 604800000, measured from capture completion | cold | startup failure |
| peers[].id | peer_file | Nonempty UTF-8 string | required | At most 4096 bytes without NUL; unique within the file; duplicates and unknown fields reject the complete document | warm | document rejection |
| peers[].enabled | peer_file | Boolean | true | true enables the peer; false retires outbound attempts and inbound admission; OTP retires active transports | warm | document rejection |
| peers[].transport | peer_file | Enum | tcp | tcp or sctp | warm | document rejection |
""".
-behaviour(gen_server).
-include_lib("kernel/include/file.hrl").

-export([
    start_link/0,
    test_start_link/1,
    configure/0,
    start_capture/4,
    stop_capture/3,
    capture_info/1,
    active_for/1,
    active_peer/0,
    record/4,
    record_failure/2,
    status/0,
    init/1,
    handle_call/3,
    handle_cast/2,
    handle_info/2,
    terminate/2,
    code_change/3
]).

-define(CLEANUP_INTERVAL_MS, 60000).
-define(CLEANUP_RETRY_MS, 1000).
-define(MAX_MAILBOX_LENGTH, 1024).
-define(MAX_CAPTURE_DURATION_MS, 300000).
-define(DEFAULT_MASKED_DURATION_MS, 60000).

-type masking_mode() :: masked | unmasked_subscriber_ids.
-type capture_error() ::
    unavailable | invalid_request | not_found | conflict | quota_exhausted | storage_failed.
-type queue_counter() :: atomics:atomics_ref().

-doc """
Start the supervised capture owner using the authoritative configuration.
Introduced in 0.1.0.
""".
-spec start_link() -> {ok, pid()} | {error, term()}.
start_link() ->
    gen_server:start_link({local, ?MODULE}, ?MODULE, config, []).

-doc """
Initialize capture storage after the configuration manager commits its
validated startup snapshot. Invalid storage settings leave capture explicitly
unavailable without affecting the Diameter service. Introduced in 0.1.0.
""".
-spec configure() -> ok | {error, term()}.
configure() ->
    gen_server:call(?MODULE, configure, 5000).

-doc """
Start a capture service with isolated test configuration. This helper is for
the observability test suites and is not used by the application supervisor.
Introduced in 0.1.0.
""".
-spec test_start_link(map()) -> {ok, pid()} | {error, term()}.
test_start_link(Options) when is_map(Options) ->
    gen_server:start_link({local, ?MODULE}, ?MODULE, {test, Options}, []).

-doc """
Start one capture for a configured peer and trusted owner. The caller must
complete administrator authorization and audit admission before requesting
unmasked mode. Introduced in 0.1.0.
""".
-spec start_capture(binary(), binary(), masking_mode(), pos_integer() | undefined) ->
    {ok, map()} | {error, capture_error()}.
start_capture(PeerId, OwnerId, Mode, DurationMs) ->
    gen_server:call(?MODULE, {start, PeerId, OwnerId, Mode, DurationMs}, 5000).

-doc """
Stop a capture when the authenticated owner matches or the trusted provider
has authorized an administrator override. Introduced in 0.1.0.
""".
-spec stop_capture(binary(), binary(), boolean()) -> {ok, map()} | {error, capture_error()}.
stop_capture(CaptureId, OwnerId, IsAdministrator) ->
    gen_server:call(?MODULE, {stop, CaptureId, OwnerId, IsAdministrator}, 5000).

-doc """
Return authoritative owner and masking metadata for one active capture to the
trusted management adapter. This is not an HTTP resource. Introduced in 0.1.0.
""".
-spec capture_info(binary()) -> {ok, map()} | {error, capture_error()}.
capture_info(CaptureId) ->
    gen_server:call(?MODULE, {capture_info, CaptureId}, 5000).

-doc """
Return whether the lock-free callback handoff currently targets this peer.
Introduced in 0.1.0.
""".
-spec active_for(binary()) -> boolean().
active_for(PeerId) when is_binary(PeerId) ->
    case persistent_term:get({?MODULE, active_peer}, undefined) of
        {PeerId, _CaptureId} -> true;
        _ -> false
    end;
active_for(_) ->
    false.

-doc """
Return the configured peer for the current capture without a call to the
writer process. Used to keep the uncaptured Diameter path free of disk work.
Introduced in 0.1.0.
""".
-spec active_peer() -> {ok, binary()} | none.
active_peer() ->
    case persistent_term:get({?MODULE, active_peer}, undefined) of
        {PeerId, _CaptureId} when is_binary(PeerId) -> {ok, PeerId};
        _ -> none
    end.

-doc """
Hand a transient Diameter packet to the capture owner without waiting for disk
I/O. The packet is redacted by the owner before it can be written.
Introduced in 0.1.0.
""".
-spec record(binary(), module(), binary(), ingress | egress) -> ok | {error, capture_error()}.
record(PeerId, Dictionary, Packet, Direction) ->
    case
        {
            whereis(?MODULE),
            persistent_term:get({?MODULE, active_peer}, undefined),
            queue_counter()
        }
    of
        {Pid, {PeerId, CaptureId}, Counter} when is_pid(Pid), Counter =/= undefined ->
            case atomics:get(Counter, 2) of
                0 ->
                    case atomics:add_get(Counter, 1, 1) of
                        QueueLength when QueueLength =< ?MAX_MAILBOX_LENGTH ->
                            Pid !
                                {capture_record, Counter, CaptureId, PeerId, Dictionary, Packet,
                                    Direction},
                            ok;
                        _ ->
                            _ = atomics:add(Counter, 1, -1),
                            notify_capture_failure(
                                Pid, Counter, CaptureId, PeerId, writer_overflow
                            ),
                            {error, unavailable}
                    end;
                _ ->
                    {error, unavailable}
            end;
        _ ->
            {error, unavailable}
    end.

-doc """
Stop the matching active capture after callback encoding or handoff failure.
The failure message is asynchronous and never changes Diameter processing.
Introduced in 0.1.0.
""".
-spec record_failure(binary(), writer_overflow | redaction_failed) -> ok | {error, capture_error()}.
record_failure(PeerId, Reason) when Reason =:= writer_overflow; Reason =:= redaction_failed ->
    case
        {
            whereis(?MODULE),
            persistent_term:get({?MODULE, active_peer}, undefined),
            queue_counter()
        }
    of
        {Pid, {PeerId, CaptureId}, Counter} when is_pid(Pid), Counter =/= undefined ->
            notify_capture_failure(Pid, Counter, CaptureId, PeerId, Reason),
            ok;
        _ ->
            {error, unavailable}
    end;
record_failure(_, _) ->
    {error, invalid_request}.

-doc "Return the active capture's safe lifecycle view, without local paths. Introduced in 0.1.0.".
-spec status() -> {ok, none | map()} | {error, unavailable}.
status() ->
    gen_server:call(?MODULE, status, 5000).

-spec init(config | {test, map()}) -> {ok, map()}.
-doc "Initialize the capture server. Introduced in 0.1.0.".
init(config) ->
    _ = persistent_term:erase({?MODULE, active_peer}),
    _ = persistent_term:erase({?MODULE, queue_counter}),
    case capture_configuration() of
        {ok, Options} ->
            {ok, State} = initialize(Options),
            case maps:get(storage_error, State) of
                none -> ok;
                _ -> report_configuration_failure()
            end,
            {ok, State};
        {error, Reason} ->
            {ok, unavailable_state(Reason)}
    end;
init({test, Options}) ->
    _ = persistent_term:erase({?MODULE, active_peer}),
    _ = persistent_term:erase({?MODULE, queue_counter}),
    initialize(Options).

-doc "Handle synchronous capture operations. Introduced in 0.1.0.".
handle_call(status, _From, State) ->
    case maps:get(storage_error, State) of
        none ->
            {reply, {ok, active_view(maps:get(active, State))}, State};
        _ ->
            {reply, {error, unavailable}, State}
    end;
handle_call(configure, _From, #{active := none} = State) ->
    cancel_timer(maps:get(cleanup_timer, State)),
    _ = persistent_term:erase({?MODULE, queue_counter}),
    case capture_configuration() of
        {ok, Options} ->
            {ok, Next} = initialize(Options),
            case maps:get(storage_error, Next) of
                none -> {reply, ok, Next};
                Reason -> {reply, {error, Reason}, Next}
            end;
        {error, Reason} ->
            Next = unavailable_state(Reason),
            {reply, {error, Reason}, Next}
    end;
handle_call(configure, _From, State) ->
    {reply, {error, conflict}, State};
handle_call({capture_info, CaptureId}, _From, State) ->
    case maps:get(active, State) of
        #{capture_id := CaptureId} = Capture ->
            {reply, {ok, maps:with([capture_id, owner_id, peer_id, masking_mode], Capture)}, State};
        _ ->
            {reply, {error, not_found}, State}
    end;
handle_call(
    {start, _PeerId, _OwnerId, _Mode, _Duration}, _From, #{storage_error := Error} = State
) when
    Error =/= none
->
    {reply, {error, unavailable}, State};
handle_call({start, PeerId, OwnerId, Mode, Duration}, _From, State) ->
    case maps:get(active, State) of
        none ->
            start_capture_call(PeerId, OwnerId, Mode, Duration, State);
        _ ->
            {reply, {error, conflict}, State}
    end;
handle_call({stop, CaptureId, OwnerId, IsAdministrator}, _From, State) ->
    case maps:get(active, State) of
        #{capture_id := CaptureId, owner_id := OwnerId} = Capture ->
            {Reply, Next} = finish_capture(Capture, requested, State),
            {reply, Reply, Next};
        #{capture_id := CaptureId} = Capture when IsAdministrator =:= true ->
            {Reply, Next} = finish_capture(Capture, requested, State),
            {reply, Reply, Next};
        #{capture_id := CaptureId} ->
            {reply, {error, not_found}, State};
        _ ->
            {reply, {error, not_found}, State}
    end;
handle_call(_, _From, State) ->
    {reply, {error, invalid_request}, State}.

capture_configuration() ->
    case {opendsc_config:observability_settings(), opendsc_config:snapshot()} of
        {{ok, Settings}, {ok, #{operational := #{peers := Peers}}}} ->
            {ok, #{
                directory => maps:get(capture_directory, Settings, undefined),
                quota => maps:get(capture_storage_quota_bytes, Settings, undefined),
                retention_ms => maps:get(capture_retention_ms, Settings, 86400000),
                peers => Peers,
                peer_source => config
            }};
        _ ->
            {error, configuration_unavailable}
    end.

report_configuration_failure() ->
    necto_core_log:emit(<<"diameter.integration.error">>, #{
        reason => capture_configuration_failed
    }).

-doc "Handle asynchronous server casts. Introduced in 0.1.0.".
handle_cast(_, State) ->
    {noreply, State}.

-doc "Handle packet writes, failures and lifecycle timers. Introduced in 0.1.0.".
handle_info({capture_record, Counter, CaptureId, PeerId, Dictionary, Packet, Direction}, State) ->
    try
        case maps:get(active, State) of
            #{capture_id := CaptureId, peer_id := PeerId, expires_at_ms := Expiry} = Capture ->
                case erlang:system_time(millisecond) < Expiry of
                    true ->
                        {noreply, record_packet(Capture, Dictionary, Packet, Direction, State)};
                    false ->
                        {_Reply, Next} = finish_capture(Capture, expired, State),
                        {noreply, Next}
                end;
            _ ->
                {noreply, State}
        end
    after
        _ = atomics:add(Counter, 1, -1)
    end;
handle_info({capture_failure, CaptureId, PeerId, Reason}, State) ->
    case maps:get(active, State) of
        #{capture_id := CaptureId, peer_id := PeerId} = Capture ->
            {_Reply, Next} = finish_capture(Capture, Reason, State),
            {noreply, Next};
        _ ->
            {noreply, State}
    end;
handle_info({expire, CaptureId}, State) ->
    case maps:get(active, State) of
        #{capture_id := CaptureId} = Capture ->
            {_Reply, Next} = finish_capture(Capture, expired, State),
            {noreply, Next};
        _ ->
            {noreply, State}
    end;
handle_info(cleanup, State) ->
    {noreply, cleanup_tick(State)};
handle_info(_, State) ->
    {noreply, State}.

-doc "Close the active capture during shutdown. Introduced in 0.1.0.".
terminate(_Reason, State) ->
    cancel_timer(maps:get(cleanup_timer, State, undefined)),
    _ = persistent_term:erase({?MODULE, active_peer}),
    _ = persistent_term:erase({?MODULE, queue_counter}),
    case maps:get(active, State, none) of
        #{timer := Timer} -> cancel_timer(Timer);
        _ -> ok
    end,
    ok.

-doc "Preserve capture state during a code change. Introduced in 0.1.0.".
code_change(_OldVersion, State, _Extra) ->
    {ok, State}.

initialize(#{directory := Directory, quota := Quota, retention_ms := Retention} = Options) when
    is_integer(Quota), Quota > 0, is_integer(Retention), Retention > 0
->
    case prepare_directory(Directory) of
        ok ->
            QueueCounter = atomics:new(2, []),
            Base = #{
                directory => Directory,
                quota => Quota,
                retention_ms => Retention,
                peers => maps:get(peers, Options, []),
                peer_source => maps:get(peer_source, Options, fixed),
                active => none,
                storage_error => none,
                cleanup_retry => false,
                test_failures => maps:get(test_failures, Options, #{}),
                queue_counter => QueueCounter,
                last_capture => none,
                cleanup_timer => undefined
            },
            State = cleanup_storage(Base),
            persistent_term:put({?MODULE, queue_counter}, QueueCounter),
            {ok, schedule_cleanup(State)};
        {error, Reason} ->
            {ok, unavailable_state(Reason)}
    end;
initialize(_) ->
    {ok, unavailable_state(invalid_capture_configuration)}.

unavailable_state(Reason) ->
    #{
        directory => undefined,
        quota => 0,
        retention_ms => 0,
        peers => [],
        active => none,
        storage_error => Reason,
        cleanup_retry => false,
        test_failures => #{},
        queue_counter => undefined,
        last_capture => none,
        cleanup_timer => undefined
    }.

start_capture_call(PeerId, OwnerId, Mode, Duration, State) ->
    case validate_start(PeerId, OwnerId, Mode, Duration, State) of
        {ok, Peer, DurationMs} ->
            start_files(PeerId, OwnerId, Mode, DurationMs, Peer, State);
        {error, _} = Error ->
            {reply, Error, State}
    end.

validate_start(PeerId, OwnerId, Mode, Duration, State) when
    is_binary(PeerId),
    byte_size(PeerId) > 0,
    is_binary(OwnerId),
    byte_size(OwnerId) > 0,
    (Mode =:= masked orelse Mode =:= unmasked_subscriber_ids)
->
    case current_peer(PeerId, State) of
        {ok, Peer} ->
            case duration(Mode, Duration) of
                {ok, DurationMs} -> {ok, Peer, DurationMs};
                {error, _} = Error -> Error
            end;
        {error, _} = Error ->
            Error
    end;
validate_start(_, _, _, _, _) ->
    {error, invalid_request}.

configured_peer(PeerId, Peers) when is_list(Peers) ->
    case [Peer || #{id := Id, enabled := true} = Peer <- Peers, Id =:= PeerId] of
        [Peer | _] -> {ok, Peer};
        [] -> {error, not_found}
    end;
configured_peer(_, _) ->
    {error, unavailable}.

current_peer(PeerId, #{peer_source := config}) ->
    case opendsc_config:snapshot() of
        {ok, #{operational := #{peers := Peers}}} -> configured_peer(PeerId, Peers);
        _ -> {error, unavailable}
    end;
current_peer(PeerId, #{peer_source := fixed, peers := Peers}) ->
    configured_peer(PeerId, Peers).

duration(masked, undefined) ->
    {ok, ?DEFAULT_MASKED_DURATION_MS};
duration(masked, Duration) when
    is_integer(Duration), Duration >= 1, Duration =< ?MAX_CAPTURE_DURATION_MS
->
    {ok, Duration};
duration(unmasked_subscriber_ids, Duration) when
    is_integer(Duration), Duration >= 1000, Duration =< ?MAX_CAPTURE_DURATION_MS
->
    {ok, Duration};
duration(_, _) ->
    {error, invalid_request}.

start_files(PeerId, OwnerId, Mode, DurationMs, Peer, State) ->
    CaptureId = capture_id(),
    BaseName = <<"capture-", CaptureId/binary>>,
    Directory = maps:get(directory, State),
    CapturePath = filename:join(Directory, binary_to_list(<<BaseName/binary, ".pcapng">>)),
    SidecarPath = filename:join(Directory, binary_to_list(<<BaseName/binary, ".meta">>)),
    StartedAt = erlang:system_time(millisecond),
    Expiry = StartedAt + DurationMs,
    Capture = #{
        capture_id => CaptureId,
        owner_id => OwnerId,
        peer_id => PeerId,
        masking_mode => Mode,
        transport => maps:get(transport, Peer),
        file => CapturePath,
        sidecar => SidecarPath,
        started_at_ms => StartedAt,
        expires_at_ms => Expiry,
        retention_until_ms => undefined,
        bytes_written => 0,
        sequence => 0,
        tcp_sequences => #{ingress => 1, egress => 1},
        timer => undefined
    },
    Header = necto_diameter_capture_pcapng:header(),
    Sidecar = sidecar(Capture, active),
    case quota_available(maps:get(quota, State), State, byte_size(Header) + byte_size(Sidecar)) of
        ok ->
            case create_artifacts(Capture, Header, Sidecar, State) of
                ok ->
                    Timer = erlang:send_after(DurationMs, self(), {expire, CaptureId}),
                    Active = Capture#{bytes_written := byte_size(Header), timer := Timer},
                    _ = necto_core_log:emit(<<"capture.started">>, #{
                        capture_id => CaptureId,
                        peer_id => PeerId,
                        masking_mode => Mode,
                        duration_ms => DurationMs
                    }),
                    _ = atomics:put(maps:get(queue_counter, State), 2, 0),
                    persistent_term:put({?MODULE, active_peer}, {PeerId, CaptureId}),
                    {reply,
                        {ok, #{
                            capture_id => CaptureId, expires_at_ms => Expiry, masking_mode => Mode
                        }},
                        State#{active := Active}};
                {error, cleanup_failed} ->
                    {reply, {error, storage_failed}, State#{storage_error := cleanup_failed}};
                {error, _} ->
                    {reply, {error, storage_failed}, State}
            end;
        {error, quota_exhausted} = Error ->
            {reply, Error, State};
        {error, _} ->
            {reply, {error, storage_failed}, State#{storage_error := storage_unavailable}}
    end.

create_artifacts(Capture, Header, Sidecar, State) ->
    CapturePath = maps:get(file, Capture),
    SidecarPath = maps:get(sidecar, Capture),
    case maps:get(create, maps:get(test_failures, State), false) of
        true ->
            {error, storage_failed};
        false ->
            case file:open(CapturePath, [write, binary, raw, exclusive]) of
                {ok, Device} ->
                    WriteResult = file:write(Device, Header),
                    SyncResult =
                        case WriteResult of
                            ok -> file:sync(Device);
                            WriteFailure -> WriteFailure
                        end,
                    CloseResult = file:close(Device),
                    case
                        {WriteResult, SyncResult, CloseResult, file:change_mode(CapturePath, 8#600)}
                    of
                        {ok, ok, ok, ok} ->
                            case file:write_file(SidecarPath, Sidecar, [exclusive, binary, raw]) of
                                ok ->
                                    case file:change_mode(SidecarPath, 8#600) of
                                        ok ->
                                            ok;
                                        ModeFailure ->
                                            cleanup_artifacts_result(Capture, ModeFailure)
                                    end;
                                SidecarFailure ->
                                    cleanup_artifacts_result(Capture, SidecarFailure)
                            end;
                        _ ->
                            cleanup_artifacts_result(Capture, {error, storage_failed})
                    end;
                {error, _} ->
                    {error, storage_failed}
            end
    end.

cleanup_new_artifacts(Capture) ->
    FileResult = delete_if_present(maps:get(file, Capture)),
    SidecarResult = delete_if_present(maps:get(sidecar, Capture)),
    case FileResult =:= ok andalso SidecarResult =:= ok of
        true -> ok;
        false -> {error, cleanup_failed}
    end.

cleanup_artifacts_result(Capture, _OriginalError) ->
    case cleanup_new_artifacts(Capture) of
        ok -> {error, storage_failed};
        {error, _} -> {error, cleanup_failed}
    end.

record_packet(Capture, Dictionary, Packet, Direction, State) ->
    case necto_diameter_capture_redactor:redact(Dictionary, Packet, maps:get(masking_mode, Capture)) of
        {ok, Sanitized} ->
            Sequence = maps:get(sequence, Capture) + 1,
            TcpSequences = maps:get(tcp_sequences, Capture),
            TcpSequence = maps:get(Direction, TcpSequences, 0),
            case
                necto_diameter_capture_pcapng:packet(
                    maps:get(transport, Capture),
                    Sanitized,
                    Direction,
                    maps:get(peer_id, Capture),
                    Sequence,
                    TcpSequence
                )
            of
                {ok, Block} ->
                    case quota_available(maps:get(quota, State), State, byte_size(Block)) of
                        ok ->
                            case append_packet(Capture, Block, State) of
                                ok ->
                                    Active = Capture#{
                                        sequence := Sequence,
                                        tcp_sequences := TcpSequences#{
                                            Direction =>
                                                (TcpSequence + byte_size(Sanitized)) band
                                                16#FFFFFFFF
                                        },
                                        bytes_written := maps:get(bytes_written, Capture) +
                                            byte_size(Block)
                                    },
                                    State#{active := Active};
                                {error, _} ->
                                    {_Reply, Next} = finish_capture(Capture, storage_failed, State),
                                    Next
                            end;
                        {error, quota_exhausted} ->
                            {_Reply, Next} = finish_capture(Capture, quota_exhausted, State),
                            Next;
                        {error, _} ->
                            {_Reply, Next} = finish_capture(Capture, storage_failed, State),
                            Next#{storage_error := storage_unavailable}
                    end;
                {error, _} ->
                    {_Reply, Next} = finish_capture(Capture, writer_overflow, State),
                    Next
            end;
        {error, _} ->
            {_Reply, Next} = finish_capture(Capture, redaction_failed, State),
            Next
    end.

append_packet(Capture, Block, State) ->
    case maps:get(write, maps:get(test_failures, State), false) of
        true ->
            {error, storage_failed};
        false ->
            case file:open(maps:get(file, Capture), [append, binary, raw]) of
                {ok, Device} ->
                    Write = file:write(Device, Block),
                    Sync =
                        case Write of
                            ok -> file:sync(Device);
                            WriteFailure -> WriteFailure
                        end,
                    Close = file:close(Device),
                    case {Write, Sync, Close} of
                        {ok, ok, ok} -> ok;
                        _ -> {error, storage_failed}
                    end;
                {error, _} ->
                    {error, storage_failed}
            end
    end.

finish_capture(Capture, Reason, State) ->
    cancel_timer(maps:get(timer, Capture, undefined)),
    CompletedAt = erlang:system_time(millisecond),
    RetentionUntil = CompletedAt + maps:get(retention_ms, State),
    Completed = Capture#{retention_until_ms := RetentionUntil, reason => Reason},
    Status =
        case Reason of
            requested -> stopped;
            expired -> stopped;
            _ -> failed
        end,
    Sidecar = sidecar(Completed, Status),
    LastCapture = #{
        capture_id => maps:get(capture_id, Capture),
        peer_id => maps:get(peer_id, Capture),
        state => Status,
        reason => Reason,
        bytes_written => maps:get(bytes_written, Capture)
    },
    case write_sidecar(Completed, Sidecar, State) of
        ok ->
            _ = persistent_term:erase({?MODULE, active_peer}),
            _ = necto_core_log:emit(<<"capture.stopped">>, #{
                capture_id => maps:get(capture_id, Capture),
                peer_id => maps:get(peer_id, Capture),
                reason => Reason
            }),
            Next = State#{active := none, last_capture := LastCapture},
            {stop_result(Completed, Status), schedule_cleanup(Next)};
        {error, _} ->
            _ = persistent_term:erase({?MODULE, active_peer}),
            {{error, storage_failed}, State#{
                active := none,
                last_capture := LastCapture#{state := failed, reason := storage_failed},
                storage_error := sidecar_update_failed
            }}
    end.

stop_result(Capture, stopped) ->
    {ok, #{
        capture_id => maps:get(capture_id, Capture),
        peer_id => maps:get(peer_id, Capture),
        state => stopped,
        bytes_written => maps:get(bytes_written, Capture)
    }};
stop_result(Capture, failed) ->
    {error, maps:get(reason, Capture, storage_failed)}.

write_sidecar(Capture, Data, State) ->
    case maps:get(metadata, maps:get(test_failures, State), false) of
        true ->
            {error, storage_failed};
        false ->
            Path = maps:get(sidecar, Capture),
            Temp = Path ++ ".tmp",
            case quota_available(maps:get(quota, State), State, byte_size(Data)) of
                ok ->
                    case file:write_file(Temp, Data, [exclusive, binary, raw]) of
                        ok ->
                            case file:change_mode(Temp, 8#600) of
                                ok ->
                                    case file:rename(Temp, Path) of
                                        ok ->
                                            ok;
                                        Error ->
                                            _ = file:delete(Temp),
                                            Error
                                    end;
                                Error ->
                                    _ = file:delete(Temp),
                                    Error
                            end;
                        Error ->
                            Error
                    end;
                {error, _} = Error ->
                    Error
            end
    end.

sidecar(Capture, Status) ->
    term_to_binary(
        (maps:with(
            [
                capture_id,
                owner_id,
                peer_id,
                masking_mode,
                transport,
                started_at_ms,
                expires_at_ms,
                retention_until_ms,
                bytes_written
            ],
            Capture
        ))#{
            state => Status
        },
        [compressed, deterministic]
    ).

quota_available(Quota, State, AdditionalBytes) ->
    case used_storage(maps:get(directory, State)) of
        {ok, Used} when Used + AdditionalBytes =< Quota ->
            ok;
        {ok, _} ->
            {error, quota_exhausted};
        {error, _} ->
            {error, storage_failed}
    end.

used_storage(Directory) ->
    case file:list_dir(Directory) of
        {ok, Names} ->
            used_storage(Directory, Names, 0);
        {error, _} ->
            {error, storage_failed}
    end.

used_storage(_Directory, [], Total) ->
    {ok, Total};
used_storage(Directory, [Name | Rest], Total) ->
    Path = filename:join(Directory, Name),
    case file:read_link_info(Path) of
        {ok, #file_info{type = regular, size = Size}} ->
            used_storage(Directory, Rest, Total + Size);
        {ok, _} ->
            {error, unexpected_storage_entry};
        {error, _} ->
            {error, storage_failed}
    end.

prepare_directory(Directory) when is_binary(Directory) ->
    prepare_directory(binary_to_list(Directory));
prepare_directory(Directory) when is_list(Directory) ->
    case filename:pathtype(Directory) of
        absolute -> prepare_absolute_directory(Directory);
        _ -> {error, storage_unavailable}
    end;
prepare_directory(_) ->
    {error, storage_unavailable}.

prepare_absolute_directory(Directory) ->
    case file:read_link_info(Directory) of
        {ok, #file_info{type = directory, uid = Owner}} ->
            case file:read_file_info("/proc/self") of
                {ok, #file_info{uid = Owner}} ->
                    case file:change_mode(Directory, 8#700) of
                        ok -> verify_directory_mode(Directory);
                        {error, _} -> {error, storage_unavailable}
                    end;
                _ ->
                    {error, storage_unavailable}
            end;
        _ ->
            {error, storage_unavailable}
    end.

verify_directory_mode(Directory) ->
    case file:read_link_info(Directory) of
        {ok, #file_info{type = directory, mode = Mode}} when Mode band 8#777 =:= 8#700 ->
            ok;
        _ ->
            {error, storage_unavailable}
    end.

cleanup_storage(State) ->
    Directory = maps:get(directory, State),
    RetryState =
        case maps:get(storage_error, State) of
            cleanup_failed -> State#{storage_error := none};
            _ -> State
        end,
    case file:list_dir(Directory) of
        {ok, Names} ->
            cleanup_entries(Directory, Names, RetryState#{cleanup_retry := false});
        {error, _} ->
            State#{storage_error := storage_unavailable}
    end.

cleanup_entries(_Directory, [], State) ->
    State;
cleanup_entries(Directory, [Name | Rest], State) ->
    case filename:extension(Name) of
        ".tmp" ->
            Path = filename:join(Directory, Name),
            Next =
                case file:delete(Path) of
                    ok -> State;
                    _ -> cleanup_failed(State)
                end,
            cleanup_entries(Directory, Rest, Next);
        ".meta" ->
            Path = filename:join(Directory, Name),
            Next = cleanup_sidecar(Directory, Path, State),
            cleanup_entries(Directory, Rest, Next);
        _ ->
            cleanup_entries(Directory, Rest, State)
    end.

cleanup_sidecar(Directory, SidecarPath, State) ->
    Now = erlang:system_time(millisecond),
    case file:read_file(SidecarPath) of
        {ok, Data} ->
            case safe_sidecar(Data) of
                {ok, #{state := active, capture_id := Id} = Metadata} ->
                    case maps:get(active, State) of
                        #{capture_id := Id} -> State;
                        _ -> remove_artifacts(Directory, Metadata, SidecarPath, restart, State)
                    end;
                {ok, #{state := Status, retention_until_ms := Expiry} = Metadata} when
                    (Status =:= stopped orelse Status =:= failed),
                    is_integer(Expiry),
                    Expiry =< Now
                ->
                    remove_artifacts(Directory, Metadata, SidecarPath, retention, State);
                {ok, _} ->
                    State;
                error ->
                    State#{storage_error := invalid_capture_metadata}
            end;
        {error, _} ->
            State#{storage_error := storage_unavailable}
    end.

safe_sidecar(Data) ->
    try binary_to_term(Data, [safe]) of
        #{capture_id := Id, state := Status} = Metadata when
            is_binary(Id),
            (Status =:= active orelse Status =:= stopped orelse Status =:= failed)
        ->
            {ok, Metadata};
        _ ->
            error
    catch
        error:_ -> error
    end.

remove_artifacts(Directory, Metadata, SidecarPath, Reason, State) ->
    Id = maps:get(capture_id, Metadata),
    File = filename:join(Directory, binary_to_list(<<"capture-", Id/binary, ".pcapng">>)),
    case maps:get(delete, maps:get(test_failures, State), false) of
        true ->
            emit_deleted(Id, Reason, false),
            cleanup_failed(State);
        false ->
            FileResult =
                case maps:get(delete_file, maps:get(test_failures, State), false) of
                    true -> error;
                    false -> delete_if_present(File)
                end,
            SidecarResult =
                case FileResult of
                    ok -> delete_if_present(SidecarPath);
                    error -> error
                end,
            case FileResult =:= ok andalso SidecarResult =:= ok of
                true ->
                    emit_deleted(Id, Reason, true),
                    State;
                false ->
                    emit_deleted(Id, Reason, false),
                    cleanup_failed(State)
            end
    end.

cleanup_failed(State) ->
    Error =
        case maps:get(storage_error, State) of
            none -> cleanup_failed;
            Existing -> Existing
        end,
    State#{storage_error := Error, cleanup_retry := true}.

delete_if_present(Path) ->
    case file:delete(Path) of
        ok -> ok;
        {error, enoent} -> ok;
        {error, _} -> error
    end.

emit_deleted(CaptureId, Reason, true) ->
    _ = necto_core_log:emit(<<"capture.deleted">>, #{
        capture_id => CaptureId,
        reason => Reason
    }),
    ok;
emit_deleted(CaptureId, Reason, false) ->
    _ = necto_core_log:emit(<<"capture.deleted">>, #{
        capture_id => CaptureId,
        reason => {delete_failed, Reason}
    }),
    ok.

cleanup_tick(State) ->
    schedule_cleanup(cleanup_storage(State)).

schedule_cleanup(State) ->
    cancel_timer(maps:get(cleanup_timer, State, undefined)),
    Delay =
        case maps:get(cleanup_retry, State) of
            true -> ?CLEANUP_RETRY_MS;
            false -> next_cleanup_delay(maps:get(directory, State))
        end,
    Timer = erlang:send_after(Delay, self(), cleanup),
    State#{cleanup_timer := Timer}.

next_cleanup_delay(Directory) ->
    case file:list_dir(Directory) of
        {ok, Names} ->
            Now = erlang:system_time(millisecond),
            lists:foldl(
                fun(Name, Delay) ->
                    case filename:extension(Name) of
                        ".meta" ->
                            case file:read_file(filename:join(Directory, Name)) of
                                {ok, Data} ->
                                    case safe_sidecar(Data) of
                                        {ok, #{
                                            state := Status,
                                            retention_until_ms := Expiry
                                        }} when
                                            (Status =:= stopped orelse Status =:= failed),
                                            is_integer(Expiry)
                                        ->
                                            min(Delay, max(0, Expiry - Now));
                                        _ ->
                                            Delay
                                    end;
                                _ ->
                                    Delay
                            end;
                        _ ->
                            Delay
                    end
                end,
                ?CLEANUP_INTERVAL_MS,
                Names
            );
        {error, _} ->
            ?CLEANUP_RETRY_MS
    end.

active_view(none) ->
    none;
active_view(Capture) ->
    maps:with(
        [capture_id, peer_id, masking_mode, started_at_ms, expires_at_ms, bytes_written],
        Capture
    ).

capture_id() ->
    <<<<(hex_digit(N bsr 4)), (hex_digit(N band 15))>> || <<N>> <= crypto:strong_rand_bytes(16)>>.

hex_digit(N) when N < 10 -> $0 + N;
hex_digit(N) -> $a + N - 10.

cancel_timer(undefined) ->
    ok;
cancel_timer(Ref) ->
    _ = erlang:cancel_timer(Ref),
    ok.

notify_capture_failure(Pid, Counter, CaptureId, PeerId, Reason) ->
    case atomics:compare_exchange(Counter, 2, 0, 1) of
        ok ->
            _ = Pid ! {capture_failure, CaptureId, PeerId, Reason},
            ok;
        _ ->
            ok
    end.

-spec queue_counter() -> queue_counter() | undefined.
queue_counter() ->
    persistent_term:get({?MODULE, queue_counter}, undefined).

-module(opendsc_config_store).
-moduledoc """
Protect, validate and atomically publish operational configuration artifacts.
The caller serializes all writers; this module owns no live configuration.

## Configuration

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
| --- | --- | --- | --- | --- | --- | --- |
| diameter_file | bootstrap | Nonempty filesystem path | required | Nonempty path without NUL; unreadable or invalid sources fail explicitly | cold | startup failure |
| config_state_dir | bootstrap | Absolute filesystem path | required | Private absolute directory outside release artifacts; no NUL | cold | startup failure |
| peers[].local_identity | peer_file | Diameter identity | primary identity | Existing primary or backend-hosted identity; changing an existing peer assignment is cold | warm/cold | document rejection |
| peers[].diameter_host | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot; duplicate hosts are case-insensitive | warm | document rejection |
| peers[].diameter_realm | peer_file | Diameter identity | required | Nonempty identity up to 255 bytes; ASCII labels with optional trailing dot | warm | document rejection |
| peers[].transport | peer_file | Enum | tcp | tcp or sctp | warm | document rejection |
| routes[].application_id | peer_file | Unsigned integer or wildcard | any | Omitted means any; otherwise 0 through 4294967295 | hot | document rejection |
| routes[].id | peer_file | Nonempty UTF-8 string | optional | Unique, at most 4096 bytes, without NUL; legacy routes may omit it | hot | document rejection |
""".
-include_lib("kernel/include/file.hrl").
-export([
    prepare/1,
    prepare_read_only/1,
    document/2,
    canonical/1,
    canonical_operational/1,
    verify/2,
    publish/3,
    promote/2,
    cleanup/1,
    load_seed/1,
    load_primary/1,
    load_last_known_good/1,
    load_last_known_good_raw/1,
    load_version/2,
    load_version_raw/2,
    provision_audit_sequence/2,
    open_audit_sequence/3,
    reserve_audit_sequence/2,
    open_doic_sequence/2,
    provision_doic_sequence/5,
    reconcile_doic_provisioning/4,
    reserve_doic_sequence/4,
    recover_doic_sequence/2,
    recover_transferred_doic_sequence/2
]).
-ifdef(TEST).
-export([with_io_test_hook/2]).
-endif.

-define(HOOK_KEY, {?MODULE, io_test_hook}).
-define(CHUNK, 65536).

-doc """
Open an existing DOIC sequence ledger from the private state directory.
Missing or invalid state is never initialized. The caller must separately
verify fresh authenticated authority evidence and fencing before enabling
Diameter or using the ledger. Introduced in 0.1.0.
""".
-spec open_doic_sequence(file:filename_all(), file:filename_all()) ->
    {ok, map(), map()} | {error, map()}.
open_doic_sequence(Directory, Release) ->
    case doic_sequence_context(Directory, Release) of
        {ok, #{doic_sequence_identity := missing}} ->
            {error, #{reason => doic_sequence_missing}};
        {ok, #{doic_sequence_identity := #file_info{size = Size}}} when Size > 65536 ->
            {error, #{reason => invalid_doic_sequence}};
        {ok, #{doic_sequence := Path, doic_sequence_identity := Info} = Store} ->
            case sync_directory(Store, doic_sequence, 0, Directory) of
                ok ->
                    case read_target(Store, doic_sequence, Path, Info) of
                        {ok, Bytes} ->
                            case opendsc_doic_sequence_store:decode_ledger(Bytes) of
                                {ok, Ledger} ->
                                    {ok, Ledger, Store#{doic_ledger => Ledger}};
                                {error, invalid_ledger} ->
                                    {error, #{reason => invalid_doic_sequence}}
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

-doc """
Publish a new ledger from a complete authority vector without replacing an
existing file. The caller must serialize writers, obtain fresh authenticated
authority evidence for the requested mode, verify identity binding and
fencing, and complete synchronized audit admission before calling. `fresh`
requires an empty vector; `recover` requires independently verified complete
history. This function establishes none of those prerequisites and does not
enable Diameter. An uncertain outcome requires reopening and reconciliation.
Introduced in 0.1.0.
""".
-spec provision_doic_sequence(
    file:filename_all(), file:filename_all(), binary(), fresh | recover, map()
) ->
    {ok, map(), map()} | {error, map()}.
provision_doic_sequence(
    Directory,
    Release,
    Identity,
    Mode,
    #{generation := Generation, owner := Owner, marks := Marks} = Evidence
) when
    map_size(Evidence) =:= 3,
    (Mode =:= recover orelse (Mode =:= fresh andalso Marks =:= []))
->
    Ledger = #{
        format_version => 1,
        identity => Identity,
        generation => Generation,
        owner => Owner,
        marks => Marks
    },
    case opendsc_doic_sequence_store:encode_ledger(Ledger) of
        {ok, Bytes} ->
            provision_doic_sequence_file(Directory, Release, Ledger, Bytes);
        {error, invalid_ledger} ->
            {error, #{reason => invalid_doic_sequence}}
    end;
provision_doic_sequence(_, _, _, _, _) ->
    {error, #{reason => invalid_doic_sequence}}.

provision_doic_sequence_file(Directory, Release, Ledger, Bytes) ->
    case doic_sequence_context(Directory, Release) of
        {ok, #{doic_sequence_identity := missing, doic_sequence := Path} = Store} ->
            case write_target(Store, doic_sequence, maps:get(generation, Ledger), Path, Bytes) of
                {ok, _Updated} -> confirm_doic_publication(Directory, Release, Ledger);
                {error, Reason, _} -> {error, Reason}
            end;
        {ok, _} ->
            {error, #{reason => doic_sequence_exists}};
        {error, _} = Error ->
            Error
    end.

-doc """
Reconcile an interrupted no-replace provisioning link only when the linked
ledger exactly matches the complete live authority vector. The caller must
serialize writers, authenticate the authority, verify identity binding and
fencing, and complete synchronized audit admission before calling. This
function does not establish those prerequisites or enable Diameter.
Introduced in 0.1.0.
""".
-spec reconcile_doic_provisioning(file:filename_all(), file:filename_all(), binary(), map()) ->
    {ok, map(), map()} | {error, map()}.
reconcile_doic_provisioning(
    Directory,
    Release,
    Identity,
    #{generation := Generation, owner := Owner, marks := Marks} = Evidence
) when map_size(Evidence) =:= 3, (is_list(Directory) orelse is_binary(Directory)) ->
    Ledger = #{
        format_version => 1,
        identity => Identity,
        generation => Generation,
        owner => Owner,
        marks => Marks
    },
    case opendsc_doic_sequence_store:encode_ledger(Ledger) of
        {ok, Bytes} -> reconcile_doic_link(Directory, Release, Ledger, Bytes);
        {error, invalid_ledger} -> {error, #{reason => invalid_doic_sequence}}
    end;
reconcile_doic_provisioning(_, _, _, _) ->
    {error, #{reason => invalid_doic_sequence}}.

reconcile_doic_link(Directory, Release, Ledger, Bytes) ->
    Path = filename:join(Directory, "doic-sequence.etf"),
    Probe = filename:join(Directory, ".opendsc-doic-probe-" ++ random_suffix()),
    case {opendsc_alarm_history_path:validate(Probe, Release), directory_info(Directory)} of
        {ok, {ok, #file_info{uid = Uid} = Parent}} ->
            case file:read_link_info(Path) of
                {ok,
                    #file_info{type = regular, mode = Mode, links = 2, uid = Uid, size = Size} =
                        Info} when
                    Mode band 8#7777 =:= 8#600, Size =:= byte_size(Bytes)
                ->
                    Store = #{
                        doic_sequence => Path,
                        doic_sequence_identity => Info,
                        state_identity => directory_identity_info(Parent),
                        release_root => Release
                    },
                    reconcile_doic_link_file(Store, Ledger, Bytes, Info);
                _ ->
                    {error, #{reason => invalid_doic_provisioning_link}}
            end;
        {{error, Reason}, _} ->
            {error, #{reason => Reason}};
        {_, {error, Reason}} ->
            {error, reason_map(Reason)}
    end.

reconcile_doic_link_file(#{doic_sequence := Path} = Store, Ledger, Bytes, Info) ->
    case file:open(Path, [read, raw, binary]) of
        {ok, File} ->
            Result =
                case {file:read_file_info(File), file:read_link_info(Path)} of
                    {{ok, OpenInfo}, {ok, PathInfo}} ->
                        case
                            identity(OpenInfo) =:= identity(Info) andalso
                                identity(PathInfo) =:= identity(Info)
                        of
                            true ->
                                case file:read(File, byte_size(Bytes) + 1) of
                                    {ok, Bytes} -> ok;
                                    {ok, _} -> {error, #{reason => ledger_mismatch}};
                                    eof -> {error, #{reason => ledger_mismatch}};
                                    {error, Reason} -> {error, reason_map(Reason)}
                                end;
                            false ->
                                {error, #{reason => target_changed}}
                        end;
                    _ ->
                        {error, #{reason => target_changed}}
                end,
            Close = file:close(File),
            case {Result, Close} of
                {ok, ok} -> find_doic_link(Store, Ledger, Info);
                {{error, _} = Error, ok} -> Error;
                {_, {error, CloseReason}} -> {error, reason_map(CloseReason)}
            end;
        {error, Reason} ->
            {error, reason_map(Reason)}
    end.

find_doic_link(#{doic_sequence := Path} = Store, Ledger, Info) ->
    Parent = filename:dirname(Path),
    Expected = temporary_identity(Info),
    case {parent_identity(Store, doic_sequence, Parent), file:list_dir(Parent)} of
        {ok, {ok, Names}} ->
            case matching_doic_links(Names, Parent, Expected, []) of
                {ok, [Temp]} ->
                    case file:read_link_info(Path) of
                        {ok, Current} ->
                            case identity(Current) =:= identity(Info) of
                                true ->
                                    case
                                        unlink_provisioned_temporary(
                                            Store,
                                            maps:get(generation, Ledger),
                                            Path,
                                            Parent,
                                            Temp,
                                            Expected
                                        )
                                    of
                                        {ok, _Updated} ->
                                            confirm_doic_publication(
                                                Parent, maps:get(release_root, Store), Ledger
                                            );
                                        {error, Reason, _} ->
                                            {error, Reason}
                                    end;
                                false ->
                                    {error, #{reason => target_changed}}
                            end;
                        _ ->
                            {error, #{reason => target_changed}}
                    end;
                {ok, _} ->
                    {error, #{reason => invalid_doic_provisioning_link}};
                {error, _} = Error ->
                    Error
            end;
        {{error, _} = Error, _} ->
            Error;
        {_, {error, Reason}} ->
            {error, reason_map(Reason)}
    end.

confirm_doic_publication(Directory, Release, Ledger) ->
    case open_doic_sequence(Directory, Release) of
        {ok, Ledger, Store} -> {ok, Ledger, Store};
        {ok, _, _} -> {error, #{reason => ledger_mismatch, durability => unknown}};
        {error, Reason} -> {error, Reason#{durability => unknown}}
    end.

matching_doic_links([], _, _, Acc) ->
    {ok, Acc};
matching_doic_links([Name | Rest], Parent, Expected, Acc) ->
    case temporary_name(doic_sequence, Name) of
        false ->
            matching_doic_links(Rest, Parent, Expected, Acc);
        true ->
            Temp = filename:join(Parent, Name),
            case file:read_link_info(Temp) of
                {ok, Info} ->
                    case temporary_identity(Info) =:= Expected of
                        true -> matching_doic_links(Rest, Parent, Expected, [Temp | Acc]);
                        false -> matching_doic_links(Rest, Parent, Expected, Acc)
                    end;
                {error, Reason} ->
                    {error, reason_map(Reason)}
            end
    end.

-doc """
Publish a validated next reservation to an already opened DOIC ledger. The
caller serializes access and must first authenticate the live authority
response, verify writer ownership and fencing, and reserve the sequence at
the authority. This function does not establish those prerequisites. Any
failure prohibits emission until the store is reopened and reconciled with
fresh authority evidence. Introduced in 0.1.0.
""".
-spec reserve_doic_sequence(map(), non_neg_integer(), non_neg_integer(), map()) ->
    {ok, map()} | {error, map()}.
reserve_doic_sequence(
    #{doic_ledger := Ledger, doic_sequence := Path, release_root := Release} = Store,
    App,
    Sequence,
    Evidence
) ->
    case opendsc_doic_sequence_store:validate_reservation(Ledger, App, Sequence, Evidence) of
        {ok, Next} ->
            {ok, Bytes} = opendsc_doic_sequence_store:encode_ledger(Next),
            Version = maps:get(generation, Next),
            case write_target(Store, doic_sequence, Version, Path, Bytes) of
                {ok, _Updated} -> confirm_doic_update(Path, Release, Next);
                {error, Reason, _} -> {error, Reason}
            end;
        {error, Reason} ->
            {error, #{reason => Reason}}
    end;
reserve_doic_sequence(_, _, _, _) ->
    {error, #{reason => invalid_doic_sequence}}.

-doc """
Publish a non-regressing same-owner authority vector over an opened ledger.
The caller must serialize writers, obtain fresh authenticated authority
evidence, verify fencing and complete synchronized audit admission before
calling. This function does not establish those prerequisites or enable
Diameter. Owner transfers are rejected. After any failure reopen the ledger
and reconcile before use. Introduced in 0.1.0.
""".
-spec recover_doic_sequence(map(), map()) -> {ok, map()} | {error, map()}.
recover_doic_sequence(
    #{doic_ledger := Ledger, doic_sequence := _, release_root := _} = Store, Evidence
) ->
    case opendsc_doic_sequence_store:recovery_relation(Ledger, Evidence) of
        {ok, authority_ahead} ->
            publish_doic_recovery(Store, Evidence);
        {ok, equal} ->
            {error, #{reason => ledger_already_current}};
        {error, Reason} ->
            {error, #{reason => Reason}}
    end;
recover_doic_sequence(_, _) ->
    {error, #{reason => invalid_doic_sequence}}.

-doc """
Publish a non-regressing authority vector with a changed writer identity.
The caller must serialize writers, obtain fresh authenticated complete
authority history, independently verify fencing of the former writer, and
complete synchronized audit admission before calling. This function verifies
none of those prerequisites and does not enable Diameter. After any failure
reopen the ledger and reconcile before use. Introduced in 0.1.0.
""".
-spec recover_transferred_doic_sequence(map(), map()) -> {ok, map()} | {error, map()}.
recover_transferred_doic_sequence(
    #{doic_ledger := Ledger, doic_sequence := _, release_root := _} = Store, Evidence
) ->
    case opendsc_doic_sequence_store:recovery_relation(Ledger, Evidence) of
        {error, owner_changed} ->
            NewOwner = maps:get(owner, Evidence),
            case
                opendsc_doic_sequence_store:recovery_relation(Ledger#{owner => NewOwner}, Evidence)
            of
                {ok, _} -> publish_doic_recovery(Store, Evidence);
                {error, Reason} -> {error, #{reason => Reason}}
            end;
        {ok, _} ->
            {error, #{reason => owner_unchanged}};
        {error, Reason} ->
            {error, #{reason => Reason}}
    end;
recover_transferred_doic_sequence(_, _) ->
    {error, #{reason => invalid_doic_sequence}}.

publish_doic_recovery(
    #{doic_ledger := Ledger, doic_sequence := Path, release_root := Release} = Store, Evidence
) ->
    Next = Ledger#{
        generation => maps:get(generation, Evidence),
        owner => maps:get(owner, Evidence),
        marks => maps:get(marks, Evidence)
    },
    case opendsc_doic_sequence_store:encode_ledger(Next) of
        {ok, Bytes} ->
            case write_target(Store, doic_sequence, maps:get(generation, Next), Path, Bytes) of
                {ok, _Updated} -> confirm_doic_update(Path, Release, Next);
                {error, Reason, _} -> {error, Reason}
            end;
        {error, invalid_ledger} ->
            {error, #{reason => ledger_too_large}}
    end.

confirm_doic_update(Path, Release, Ledger) ->
    case confirm_doic_publication(filename:dirname(Path), Release, Ledger) of
        {ok, Ledger, Updated} -> {ok, Updated};
        {error, _} = Error -> Error
    end.

doic_sequence_context(Directory, Release) when is_list(Directory); is_binary(Directory) ->
    Path = filename:join(Directory, "doic-sequence.etf"),
    case opendsc_alarm_history_path:validate(Path, Release) of
        ok ->
            case {directory_info(Directory), target_initial_info(Path)} of
                {{ok, Parent}, {ok, Target}} ->
                    {ok, #{
                        doic_sequence => Path,
                        doic_sequence_identity => Target,
                        state_identity => directory_identity_info(Parent),
                        release_root => Release
                    }};
                _ ->
                    {error, #{reason => inaccessible}}
            end;
        {error, Reason} ->
            {error, #{reason => Reason}}
    end;
doic_sequence_context(_, _) ->
    {error, #{reason => invalid_path}}.

-doc """
Provision the audit sequence for a verified fresh installation only, while the
audit owner is stopped. Never use this to replace missing or restored state.
The deployment operator is responsible for ensuring no prior audit sequence
exists. Introduced in 0.1.0.
""".
-spec provision_audit_sequence(file:filename_all(), file:filename_all()) -> ok | {error, map()}.
provision_audit_sequence(Directory, Release) ->
    case
        {
            whereis(opendsc_audit),
            whereis(opendsc_audit_sequence_guard),
            audit_sequence_context(Directory, Release)
        }
    of
        {undefined, undefined, {ok, #{audit_sequence_identity := missing} = Store}} ->
            provision_audit_sequence_file(Store);
        {undefined, undefined, {ok, _}} ->
            {error, #{reason => audit_sequence_exists}};
        {undefined, undefined, {error, _} = Error} ->
            Error;
        _ ->
            {error, #{reason => audit_owner_active}}
    end.

-doc """
Open an already provisioned audit sequence, refusing a missing, invalid or
older-than-journal high-water mark. The caller serializes all access.
Introduced in 0.1.0.
""".
-spec open_audit_sequence(file:filename_all(), file:filename_all(), non_neg_integer()) ->
    {ok, non_neg_integer(), map()} | {error, map()}.
open_audit_sequence(Directory, Release, JournalHigh) when
    is_integer(JournalHigh), JournalHigh >= 0
->
    case audit_sequence_context(Directory, Release) of
        {ok, #{audit_sequence_identity := missing}} ->
            {error, #{reason => audit_sequence_missing}};
        {ok, #{audit_sequence_identity := #file_info{size = Size}}} when Size > 1024 ->
            {error, #{reason => invalid_audit_sequence}};
        {ok, #{audit_sequence := Path, audit_sequence_identity := Info} = Store} ->
            case sync_directory(Store, audit_sequence, 0, Directory) of
                ok ->
                    case read_target(Store, audit_sequence, Path, Info) of
                        {ok, Bytes} -> read_audit_sequence(Bytes, JournalHigh, Store);
                        {error, _} = Error -> Error
                    end;
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end;
open_audit_sequence(_, _, _) ->
    {error, #{reason => invalid_audit_sequence}}.

-doc """
Durably reserve the next sequence before its audit write. A failure must stop
admission until the store is reopened and recovered. Introduced in 0.1.0.
""".
-spec reserve_audit_sequence(map(), pos_integer()) -> {ok, map()} | {error, map()}.
reserve_audit_sequence(
    #{audit_high_water := Previous, audit_sequence := Path} = Store, Sequence
) when
    is_integer(Sequence), Sequence =:= Previous + 1
->
    case write_target(Store, audit_sequence, Sequence, Path, audit_sequence_bytes(Sequence)) of
        {ok, Next} -> {ok, Next#{audit_high_water => Sequence}};
        {error, Reason, _} -> {error, Reason}
    end;
reserve_audit_sequence(_, _) ->
    {error, #{reason => invalid_audit_sequence}}.

audit_sequence_context(Directory, Release) when is_list(Directory); is_binary(Directory) ->
    Path = filename:join(Directory, "audit-sequence.json"),
    case opendsc_alarm_history_path:validate(Path, Release) of
        ok ->
            case {directory_info(Directory), target_initial_info(Path)} of
                {{ok, Parent}, {ok, Target}} ->
                    {ok, #{
                        audit_sequence => Path,
                        audit_sequence_identity => Target,
                        state_identity => directory_identity_info(Parent)
                    }};
                _ ->
                    {error, #{reason => inaccessible}}
            end;
        {error, Reason} ->
            {error, #{reason => Reason}}
    end;
audit_sequence_context(_, _) ->
    {error, #{reason => invalid_path}}.

provision_audit_sequence_file(#{audit_sequence := Path} = Store) ->
    Parent = filename:dirname(Path),
    case parent_identity(Store, audit_sequence, Parent) of
        ok ->
            case file:open(Path, [write, raw, binary, exclusive]) of
                {ok, File} ->
                    Result = run_steps([
                        fun() -> file:change_mode(Path, 8#600) end,
                        fun() -> file:write(File, audit_sequence_bytes(0)) end,
                        fun() -> file:sync(File) end
                    ]),
                    Close = file:close(File),
                    case {Result, Close} of
                        {ok, ok} -> sync_directory(Store, audit_sequence, 0, Parent);
                        {{error, Reason}, _} -> {error, reason_map(Reason)};
                        {_, {error, Reason}} -> {error, reason_map(Reason)}
                    end;
                {error, Reason} ->
                    {error, reason_map(Reason)}
            end;
        {error, _} = Error ->
            Error
    end.

audit_sequence_bytes(Sequence) ->
    Content = #{<<"format">> => 1, <<"high_water">> => Sequence},
    canonical(Content#{<<"sha256">> => digest(Content)}).

read_audit_sequence(Bytes, JournalHigh, Store) ->
    case decode_document(Bytes) of
        {ok, #{<<"format">> := 1, <<"high_water">> := High, <<"sha256">> := Hash} = Document} when
            is_integer(High), High >= JournalHigh, map_size(Document) =:= 3
        ->
            case Hash =:= digest(maps:remove(<<"sha256">>, Document)) of
                true -> {ok, High, Store#{audit_high_water => High}};
                false -> {error, #{reason => invalid_audit_sequence}}
            end;
        _ ->
            {error, #{reason => invalid_audit_sequence}}
    end.

-doc "Validate and retain a private primary/state directory context; create only the managed versions directory. Introduced in 0.1.0. Unreleased F10 addition.".
-spec prepare(map()) -> {ok, map()} | {error, map()}.
prepare(
    #{diameter_file := Primary, config_state_dir := StateDir, release_root := Release} = Options
) ->
    Versions = filename:join(StateDir, "versions"),
    Lkg = filename:join(StateDir, "last-known-good.json"),
    StateProbe = filename:join(
        StateDir, ".opendsc-config-state-check-" ++ random_suffix()
    ),
    case validate_paths(Primary, StateDir, Versions, Lkg, StateProbe, Release) of
        ok ->
            VersionsResult =
                case maps:get(read_only, Options, false) of
                    true -> validate_existing_versions_directory(Versions, Release);
                    false -> ensure_versions_directory(Versions, StateDir, Release)
                end,
            case VersionsResult of
                ok ->
                    capture_context(Options, Primary, StateDir, Versions, Lkg, Release);
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end;
prepare(_) ->
    {error, #{reason => invalid_options}}.

-doc """
Prepare a read-only durable-store view for an offline backup without creating
directories or changing managed files. The returned context supports only the
store's read operations.
Introduced in 0.1.0.
""".
-spec prepare_read_only(map()) -> {ok, map()} | {error, map()}.
prepare_read_only(Options) when is_map(Options) ->
    prepare(Options#{read_only => true});
prepare_read_only(_) ->
    {error, #{reason => invalid_options}}.

-doc "Create a versioned stored document from validated normalized operational contents. Introduced in 0.1.0. Unreleased F10 addition.".
-spec document(pos_integer(), map()) -> {ok, map()} | {error, map()}.
document(Version, #{schema_version := Schema, peers := Peers, routes := Routes} = Operational) when
    is_integer(Version),
    Version > 0,
    is_list(Peers),
    is_list(Routes),
    (Schema =:= 1 orelse Schema =:= 5)
->
    JsonOperational = operational_json(Operational#{schema_version => 1}),
    Content = JsonOperational#{<<"version">> => Version},
    Document = Content#{
        <<"sha256">> => digest(Content)
    },
    case verify(Document, stored) of
        ok -> {ok, Document};
        {error, _} = Error -> Error
    end;
document(_, _) ->
    {error, #{reason => invalid_document}}.

-doc "Encode a JSON value with recursively sorted binary object keys and normalized IP literals. Introduced in 0.1.0. Unreleased F10 addition.".
-spec canonical(map()) -> binary().
canonical(Object) when is_map(Object) ->
    iolist_to_binary(canonical_value(Object)).

-doc "Encode validated normalized operational contents without assigning a version or digest. Introduced in 0.1.0. Unreleased F10 addition.".
-spec canonical_operational(opendsc_config:operational()) -> binary().
canonical_operational(Operational) ->
    canonical(operational_json(Operational)).

-doc "Check seed structure or stored version integrity without inferring cold listener endpoints. Introduced in 0.1.0. Unreleased F10 addition.".
-spec verify(map(), seed | stored) -> ok | {error, map()}.
verify(Document, seed) when is_map(Document) ->
    case
        valid_operational_document(Document) andalso
            not lists:any(fun(Key) -> maps:is_key(Key, Document) end, [
                <<"version">>, <<"history">>, <<"sha256">>
            ])
    of
        true -> ok;
        false -> {error, #{reason => invalid_seed}}
    end;
verify(Document, stored) when is_map(Document) ->
    case stored_document(Document) of
        ok -> ok;
        {error, _} = Error -> Error
    end;
verify(_, _) ->
    {error, #{reason => invalid_document}}.

-doc """
Durably publish immutable version files, atomically replace the primary
manifest, then prune obsolete versions. Failure includes the
`publication_stage` (`history`, `primary` or `cleanup`) and marks unknown
durability when a directory change is not confirmed. Introduced in 0.1.0.
Unreleased F10 addition.
""".
-spec publish(map(), map(), [map()]) ->
    {ok, map()} | {error, map(), map()}.
publish(Store, PrimaryDocument, HistoryDocuments) when
    is_map(Store), is_map(PrimaryDocument), is_list(HistoryDocuments)
->
    case valid_publication(PrimaryDocument, HistoryDocuments) of
        {ok, Manifest} ->
            case cleanup_temporaries(Store, [version]) of
                {ok, Store1} ->
                    publish_versions(Store1, PrimaryDocument, HistoryDocuments, Manifest);
                {error, Reason, Store1} ->
                    publication_error(history, Reason, Store1)
            end;
        {error, Reason} ->
            publication_error(history, Reason, Store)
    end;
publish(Store, _, _) ->
    publication_error(history, #{reason => invalid_publication}, Store).

publish_versions(Store, PrimaryDocument, HistoryDocuments, Manifest) ->
    case ensure_versions(Store, HistoryDocuments) of
        {ok, Store1} ->
            case cleanup_temporaries(Store1, [primary]) of
                {ok, Store2} ->
                    Primary = PrimaryDocument#{<<"history">> => Manifest},
                    case write_primary(Store2, Primary) of
                        {ok, Store3} ->
                            case
                                prune(
                                    Store3,
                                    [maps:get(<<"version">>, D) || D <- HistoryDocuments]
                                )
                            of
                                {ok, Store4} ->
                                    {ok, Store4};
                                {error, Reason, Store4} ->
                                    publication_error(cleanup, Reason, Store4)
                            end;
                        {error, Reason, Store3} ->
                            publication_error(primary, Reason, Store3)
                    end;
                {error, Reason, Store2} ->
                    publication_error(primary, Reason, Store2)
            end;
        {error, Reason, Store1} ->
            publication_error(history, Reason, Store1)
    end.

publication_error(Stage, Reason, Store) ->
    Uncertain =
        case Stage of
            history ->
                map_size(maps:get(pending_versions, Store, #{})) > 0 orelse
                    maps:get(pending_versions_directory_uncertain, Store, false);
            primary ->
                maps:get(pending_primary_uncertain, Store, false);
            cleanup ->
                false
        end,
    Failure = preserve_durability(Reason, Uncertain),
    {error, Failure#{publication_stage => Stage}, Store}.

preserve_durability(Reason, true) ->
    (reason_map(Reason))#{durability => unknown};
preserve_durability(Reason, false) ->
    reason_map(Reason).

-doc "Atomically promote a standalone last-known-good copy without changing the primary. Introduced in 0.1.0. Unreleased F10 addition.".
-spec promote(map(), map()) -> {ok, map()} | {error, map(), map()}.
promote(Store, Document) when is_map(Store), is_map(Document) ->
    case
        verify(Document, stored) =:= ok andalso
            not maps:is_key(<<"history">>, Document)
    of
        true ->
            case cleanup_temporaries(Store, [lkg]) of
                {ok, Store1} ->
                    Bytes = canonical(maps:remove(<<"history">>, Document)),
                    case
                        write_target(
                            Store1,
                            lkg,
                            maps:get(<<"version">>, Document),
                            maps:get(lkg, Store1),
                            Bytes
                        )
                    of
                        {ok, Store2} ->
                            {ok, Store2};
                        {error, Reason, Store2} ->
                            {error,
                                preserve_durability(
                                    Reason, maps:get(pending_lkg_uncertain, Store2, false)
                                ),
                                Store2}
                    end;
                {error, Reason, Store1} ->
                    {error,
                        preserve_durability(
                            Reason, maps:get(pending_lkg_uncertain, Store1, false)
                        ),
                        Store1}
            end;
        false ->
            {error, #{reason => invalid_last_known_good}, Store}
    end;
promote(Store, _) ->
    {error, #{reason => invalid_last_known_good}, Store}.

-doc """
Retry cleanup of previously created or recovered configuration temporary
files and unconfirmed directory changes without rewriting the primary or
last-known-good target. Unexpected replacement is rejected rather than
deleted. Introduced in 0.1.0. Unreleased F10 addition.
""".
-spec cleanup(map()) -> {ok, map()} | {error, map(), map()}.
cleanup(Store) when is_map(Store) ->
    cleanup_temporaries(Store, [version, primary, lkg]).

-doc "Load and validate the primary as an external schema-1 seed without modifying it. Introduced in 0.1.0. Unreleased F10 addition.".
-spec load_seed(map()) -> {ok, map()} | {error, map()}.
load_seed(Store) when is_map(Store) ->
    case read_target(Store, primary, maps:get(primary, Store), maps:get(primary_identity, Store)) of
        {ok, Bytes} ->
            case decode_document(Bytes) of
                {ok, Document} ->
                    case verify(Document, seed) of
                        ok -> {ok, Document};
                        {error, _} = Error -> Error
                    end;
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end;
load_seed(_) ->
    {error, #{reason => invalid_store}}.

-doc "Load the primary and exactly its manifest-referenced immutable schema-1 versions; orphan files are ignored. Introduced in 0.1.0. Unreleased F10 addition.".
-spec load_primary(map()) -> {ok, map(), [map()]} | {error, map()}.
load_primary(Store) when is_map(Store) ->
    case read_target(Store, primary, maps:get(primary, Store), maps:get(primary_identity, Store)) of
        {ok, Bytes} ->
            case decode_document(Bytes) of
                {ok, Primary} ->
                    load_primary_document(Store, Primary);
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end;
load_primary(_) ->
    {error, #{reason => invalid_store}}.

-doc "Load and verify the independent last-known-good version without touching the primary. Introduced in 0.1.0. Unreleased F10 addition.".
-spec load_last_known_good(map()) -> {ok, map()} | {error, map()}.
load_last_known_good(Store) ->
    case load_last_known_good_raw(Store) of
        {ok, Document, _Bytes} -> {ok, Document};
        {error, _} = Error -> Error
    end.

-doc "Load the verified standalone recovery document and its exact original bytes through the protected store identity checks. Privileged offline preservation API; never expose contents in diagnostics. Introduced in 0.1.0.".
-spec load_last_known_good_raw(map()) -> {ok, map(), binary()} | {error, map()}.
load_last_known_good_raw(Store) when is_map(Store) ->
    case
        read_target(
            Store, lkg, maps:get(lkg, Store), maps:get(lkg_identity, Store)
        )
    of
        {ok, Bytes} ->
            case decode_document(Bytes) of
                {ok, Document} ->
                    case
                        not maps:is_key(<<"history">>, Document) andalso
                            verify(Document, stored) =:= ok
                    of
                        true -> {ok, Document, Bytes};
                        false -> {error, #{reason => invalid_last_known_good}}
                    end;
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end;
load_last_known_good_raw(_) ->
    {error, #{reason => invalid_store}}.

-doc "Load and verify one immutable retained version by its trusted version-file identity. Introduced in 0.1.0. Unreleased F10 addition.".
-spec load_version(map(), pos_integer()) -> {ok, map()} | {error, map()}.
load_version(Store, Version) ->
    case load_version_raw(Store, Version) of
        {ok, Document, _Bytes} -> {ok, Document};
        {error, _} = Error -> Error
    end.

-doc "Load an immutable verified version and its exact original bytes in one protected read. Privileged offline preservation API; never expose contents in diagnostics. Introduced in 0.1.0.".
-spec load_version_raw(map(), pos_integer()) -> {ok, map(), binary()} | {error, map()}.
load_version_raw(Store, Version) when is_map(Store), is_integer(Version), Version > 0 ->
    case maps:find(Version, maps:get(version_identities, Store, #{})) of
        {ok, Identity} ->
            Path = version_path(Store, Version),
            case read_target(Store, version, Path, Identity) of
                {ok, Bytes} ->
                    case decode_document(Bytes) of
                        {ok, Document} ->
                            case
                                valid_stored_source(Document) andalso
                                    maps:get(<<"version">>, Document, undefined) =:= Version andalso
                                    not maps:is_key(<<"history">>, Document)
                            of
                                true -> {ok, Document, Bytes};
                                false -> {error, #{reason => invalid_history_version}}
                            end;
                        {error, _} = Error ->
                            Error
                    end;
                {error, _} = Error ->
                    Error
            end;
        error ->
            {error, #{reason => missing_history_version}}
    end;
load_version_raw(_, _) ->
    {error, #{reason => invalid_version}}.

-ifdef(TEST).
-doc "Install a process-independent fault/trace hook for private store tests and restore the prior hook afterward. Introduced in 0.1.0. Unreleased F10 addition.".
with_io_test_hook(Hook, Fun) when is_function(Hook, 2), is_function(Fun, 0) ->
    opendsc_test_hook:with_hook(?HOOK_KEY, Hook, Fun).
-endif.

validate_paths(Primary, StateDir, _Versions, Lkg, StateProbe, Release) ->
    case absolute_outside_state(Primary, StateDir) of
        true ->
            first_error([
                {diameter_file, opendsc_alarm_history_path:validate(Primary, Release)},
                {config_state_dir, opendsc_alarm_history_path:validate(StateProbe, Release)},
                {config_state_dir, opendsc_alarm_history_path:validate(Lkg, Release)}
            ]);
        false ->
            {error, #{reason => invalid_path}}
    end.

absolute_outside_state(Primary, StateDir) ->
    filename:pathtype(Primary) =:= absolute andalso
        filename:pathtype(StateDir) =:= absolute andalso
        valid_path_chars(Primary) andalso valid_path_chars(StateDir) andalso
        not path_under(Primary, StateDir).

valid_path_chars(Path) ->
    case unicode:characters_to_binary(Path) of
        Binary when is_binary(Binary) -> binary:match(Binary, <<0>>) =:= nomatch;
        _ -> false
    end.

path_under(Path, Parent) ->
    PathParts = filename:split(filename:absname(Path)),
    ParentParts = filename:split(filename:absname(Parent)),
    lists:prefix(ParentParts, PathParts).

first_error([]) -> ok;
first_error([{_, ok} | Rest]) -> first_error(Rest);
first_error([{Setting, {error, Reason}} | _]) -> {error, #{reason => Reason, setting => Setting}}.

ensure_versions_directory(Versions, StateDir, Release) ->
    case file:make_dir(Versions) of
        ok ->
            case file:change_mode(Versions, 8#700) of
                ok -> sync_new_directory(StateDir);
                {error, Reason} -> {error, #{reason => Reason}}
            end;
        {error, eexist} ->
            validate_directory(Versions, Release);
        {error, Reason} ->
            {error, #{reason => Reason}}
    end.

validate_existing_versions_directory(Versions, Release) ->
    case file:read_link_info(Versions) of
        {ok, #file_info{type = directory}} ->
            validate_directory(Versions, Release);
        {ok, _} ->
            {error, #{reason => invalid_versions_directory}};
        {error, Reason} ->
            {error, #{reason => Reason}}
    end.

sync_new_directory(Directory) ->
    case file:open(Directory, [read, raw, directory]) of
        {ok, Handle} ->
            Sync = file:sync(Handle),
            Close = file:close(Handle),
            case {Sync, Close} of
                {ok, ok} -> ok;
                {{error, Reason}, _} -> {error, #{reason => Reason}};
                {_, {error, Reason}} -> {error, #{reason => Reason}}
            end;
        {error, Reason} ->
            {error, #{reason => Reason}}
    end.

validate_directory(Directory, Release) ->
    Probe = filename:join(Directory, ".check-" ++ random_suffix()),
    case opendsc_alarm_history_path:validate(Probe, Release) of
        ok -> ok;
        {error, Reason} -> {error, #{reason => Reason}}
    end.

capture_context(Options, Primary, StateDir, Versions, Lkg, Release) ->
    case
        {
            directory_info(filename:dirname(Primary)),
            directory_info(StateDir),
            directory_info(Versions),
            target_initial_info(Primary),
            target_initial_info(Lkg),
            version_identities(Versions, Release)
        }
    of
        {
            {ok, PrimaryParentInfo},
            {ok, StateInfo},
            {ok, VersionsInfo},
            {ok, PrimaryInfo},
            {ok, LkgInfo},
            {ok, VersionInfos}
        } ->
            Store = Options#{
                primary => Primary,
                state_dir => StateDir,
                versions_dir => Versions,
                lkg => Lkg,
                release_root => Release,
                primary_parent_identity => directory_identity_info(PrimaryParentInfo),
                state_identity => directory_identity_info(StateInfo),
                versions_identity => directory_identity_info(VersionsInfo),
                primary_identity => maybe_identity(PrimaryInfo),
                lkg_identity => maybe_identity(LkgInfo),
                version_identities => VersionInfos,
                pending_versions => #{},
                pending_versions_directory_uncertain => false,
                pending_primary_uncertain => false,
                pending_lkg_uncertain => false,
                pending_cleanup => false,
                pending_cleanup_uncertain => false,
                pending_temporaries => []
            },
            case discover_temporaries(Store) of
                {ok, Store1} -> confirm_startup_directories(Store1);
                {error, _} = Error -> Error
            end;
        _ ->
            {error, #{reason => inaccessible}}
    end.

discover_temporaries(Store) ->
    Directories = [
        {primary, filename:dirname(maps:get(primary, Store))},
        {version, maps:get(versions_dir, Store)},
        {lkg, maps:get(state_dir, Store)}
    ],
    discover_temporary_directories(Directories, Store, []).

confirm_startup_directories(Store) ->
    Directories = [
        {version, maps:get(versions_dir, Store)},
        {primary, filename:dirname(maps:get(primary, Store))},
        {lkg, maps:get(state_dir, Store)}
    ],
    confirm_startup_directories(Directories, Store).

confirm_startup_directories([], Store) ->
    {ok, Store};
confirm_startup_directories([{Kind, Parent} | Rest], Store) ->
    case sync_directory(Store, Kind, 0, Parent, startup) of
        ok ->
            confirm_startup_directories(Rest, Store);
        {error, _} ->
            %% Retry an unconfirmed directory change even if no temporary remains.
            Entry = #{
                kind => Kind,
                version => 0,
                parent => Parent,
                removed => true,
                uncertain => true
            },
            Store1 = mark_startup_directory_pending(Store, Kind),
            confirm_startup_directories(Rest, Store1#{
                pending_temporaries => maps:get(pending_temporaries, Store1) ++ [Entry]
            })
    end.

mark_startup_directory_pending(Store, version) ->
    Store#{pending_versions_directory_uncertain => true};
mark_startup_directory_pending(Store, primary) ->
    Store#{pending_primary_uncertain => true};
mark_startup_directory_pending(Store, lkg) ->
    Store#{pending_lkg_uncertain => true}.

discover_temporary_directories([], Store, Entries) ->
    {ok, Store#{pending_temporaries => lists:reverse(Entries)}};
discover_temporary_directories([{Kind, Parent} | Rest], Store, Entries) ->
    case parent_identity(Store, Kind, Parent) of
        ok ->
            case file:list_dir(Parent) of
                {ok, Names} ->
                    case discover_temporary_names(Names, Store, Kind, Parent, Entries) of
                        {ok, Entries1} ->
                            discover_temporary_directories(Rest, Store, Entries1);
                        {error, _} = Error ->
                            Error
                    end;
                {error, Reason} ->
                    {error, reason_map(Reason)}
            end;
        {error, _} = Error ->
            Error
    end.

discover_temporary_names([], _, _, _, Entries) ->
    {ok, Entries};
discover_temporary_names([Name | Rest], Store, Kind, Parent, Entries) ->
    case temporary_name(Kind, Name) of
        false ->
            discover_temporary_names(Rest, Store, Kind, Parent, Entries);
        true ->
            Path = filename:join(Parent, Name),
            case file:read_link_info(Path) of
                {ok, Info} ->
                    Expected =
                        case trusted_temporary_info(Store, Kind, Info) of
                            true -> temporary_identity(Info);
                            false -> untrusted
                        end,
                    Entry = temporary_entry(Kind, 0, Path, Expected),
                    discover_temporary_names(Rest, Store, Kind, Parent, [Entry | Entries]);
                {error, enoent} ->
                    discover_temporary_names(Rest, Store, Kind, Parent, Entries);
                {error, Reason} ->
                    {error, reason_map(Reason)}
            end
    end.

temporary_name(Kind, Name) ->
    Prefix = ".opendsc-config-" ++ atom_to_list(Kind) ++ "-",
    case
        lists:prefix(Prefix, Name) andalso lists:suffix(".tmp", Name) andalso
            length(Name) =:= length(Prefix) + 36
    of
        true ->
            Suffix = lists:sublist(Name, length(Prefix) + 1, 32),
            lists:all(
                fun(Char) ->
                    (Char >= $0 andalso Char =< $9) orelse (Char >= $A andalso Char =< $F)
                end,
                Suffix
            );
        false ->
            false
    end.

trusted_temporary_info(Store, Kind, #file_info{
    type = regular, links = 1, uid = Uid, mode = Mode, size = Size
}) ->
    Uid =:= element(5, directory_identity(Store, Kind)) andalso
        (Mode band 8#7777 =:= 8#600 orelse Size =:= 0);
trusted_temporary_info(_, _, _) ->
    false.

temporary_identity(#file_info{
    type = Type,
    major_device = Major,
    minor_device = Minor,
    inode = Inode,
    uid = Uid,
    gid = Gid
}) ->
    {Type, Major, Minor, Inode, Uid, Gid}.

temporary_entry(Kind, Version, Path, Expected) ->
    #{
        kind => Kind,
        version => Version,
        path => Path,
        expected => Expected,
        removed => false,
        uncertain => false
    }.

directory_info(Path) ->
    case file:read_link_info(Path) of
        {ok, #file_info{type = directory, mode = Mode} = Info} when Mode band 8#7777 =:= 8#700 ->
            {ok, Info};
        _ ->
            {error, inaccessible}
    end.

target_initial_info(Path) ->
    case file:read_link_info(Path) of
        {ok, #file_info{type = regular, mode = Mode, links = 1} = Info} when
            Mode band 8#7777 =:= 8#600
        ->
            {ok, Info};
        {error, enoent} ->
            {ok, missing};
        _ ->
            {error, inaccessible}
    end.

version_identities(Versions, Release) ->
    case file:list_dir(Versions) of
        {ok, Names} ->
            collect_version_identities(Names, Versions, Release, #{});
        {error, Reason} ->
            {error, Reason}
    end.

collect_version_identities([], _, _, Acc) ->
    {ok, Acc};
collect_version_identities([Name | Rest], Versions, Release, Acc) ->
    case parse_version_name(Name) of
        {ok, Version} ->
            Path = filename:join(Versions, Name),
            case opendsc_alarm_history_path:validate(Path, Release) of
                ok ->
                    case file:read_link_info(Path) of
                        {ok, #file_info{type = regular} = Info} ->
                            collect_version_identities(
                                Rest, Versions, Release, Acc#{Version => Info}
                            );
                        _ ->
                            {error, inaccessible}
                    end;
                {error, Reason} ->
                    {error, Reason}
            end;
        error ->
            collect_version_identities(Rest, Versions, Release, Acc)
    end.

parse_version_name(Name) ->
    case filename:extension(Name) of
        ".json" ->
            Digits = filename:basename(Name, ".json"),
            try list_to_integer(Digits) of
                Version when Version > 0 ->
                    case integer_to_list(Version) =:= Digits of
                        true -> {ok, Version};
                        false -> error
                    end;
                _ ->
                    error
            catch
                error:badarg -> error
            end;
        _ ->
            error
    end.

maybe_identity(missing) -> missing;
maybe_identity(Info) -> Info.

identity(#file_info{
    type = Type,
    major_device = Major,
    minor_device = Minor,
    inode = Inode,
    uid = Uid,
    gid = Gid,
    mode = Mode,
    links = Links,
    size = Size,
    mtime = Mtime,
    ctime = Ctime
}) ->
    {Type, Major, Minor, Inode, Uid, Gid, Mode, Links, Size, Mtime, Ctime}.

directory_identity_info(#file_info{
    type = Type,
    major_device = Major,
    minor_device = Minor,
    inode = Inode,
    uid = Uid,
    gid = Gid,
    mode = Mode,
    links = Links
}) ->
    {Type, Major, Minor, Inode, Uid, Gid, Mode, Links}.

operational_json(Operational) ->
    Peers = [stored_peer(Peer) || Peer <- maps:get(peers, Operational)],
    Routes = [stored_route(Route) || Route <- maps:get(routes, Operational)],
    json_term(Operational#{peers => Peers, routes => Routes}).

%% Keep only the address form the schema accepts so stored versions decode
%% and re-apply unchanged.
stored_peer(#{transport := sctp} = Peer) ->
    stored_peer_identity(maps:without([sctp_params, address, local_address], Peer));
stored_peer(Peer) ->
    stored_peer_identity(maps:without([sctp_params, addresses, local_addresses], Peer)).

stored_peer_identity(Peer) ->
    WithoutOriginKeys = maps:without([origin_host, origin_realm], Peer),
    WithoutOriginKeys#{
        diameter_host => maps:get(origin_host, Peer),
        diameter_realm => maps:get(origin_realm, Peer)
    }.

stored_route(#{application_id := any} = Route) ->
    maps:remove(application_id, Route);
stored_route(Route) ->
    Route.

json_term(Map) when is_map(Map) ->
    maps:from_list([{json_key(Key), json_term(Value)} || {Key, Value} <- maps:to_list(Map)]);
json_term(List) when is_list(List) ->
    [json_term(Value) || Value <- List];
json_term(Value) when is_tuple(Value), tuple_size(Value) =:= 4 ->
    list_to_binary(inet:ntoa(Value));
json_term(Value) when is_tuple(Value), tuple_size(Value) =:= 8 ->
    list_to_binary(inet:ntoa(Value));
json_term(true) ->
    true;
json_term(false) ->
    false;
json_term(null) ->
    null;
json_term(Value) when is_atom(Value) ->
    atom_to_binary(Value, utf8);
json_term(Value) ->
    Value.

json_key(Key) when is_binary(Key) -> Key;
json_key(Key) when is_atom(Key) -> atom_to_binary(Key, utf8);
json_key(Key) when is_integer(Key), Key >= 0 -> integer_to_binary(Key).

canonical_value(Map) when is_map(Map) ->
    true = lists:all(fun is_binary/1, maps:keys(Map)),
    Pairs = lists:sort(maps:to_list(Map)),
    Encoded = [
        [json:encode(Key), $:, canonical_value(canonical_field(Key, Value))]
     || {Key, Value} <- Pairs
    ],
    [${, join(Encoded, $,), $}];
canonical_value(List) when is_list(List) ->
    [$[, join([canonical_value(Value) || Value <- List], $,), $]];
canonical_value(Value) ->
    json:encode(Value).

canonical_field(Key, Value) when
    Key =:= <<"address">>; Key =:= <<"local_address">>
->
    canonical_ip(Value);
canonical_field(Key, Values) when
    (Key =:= <<"addresses">> orelse Key =:= <<"local_addresses">>), is_list(Values)
->
    [canonical_ip(Value) || Value <- Values];
canonical_field(_, Value) ->
    Value.

canonical_ip(Value) when is_binary(Value) ->
    case inet:parse_address(binary_to_list(Value)) of
        {ok, Address} -> list_to_binary(inet:ntoa(Address));
        {error, _} -> Value
    end;
canonical_ip(Value) ->
    Value.

join([], _) -> [];
join([One], _) -> One;
join([One | Rest], Sep) -> [One, Sep | join(Rest, Sep)].

digest(Content) ->
    binary:encode_hex(crypto:hash(sha256, canonical(Content)), lowercase).

valid_operational_document(Document) ->
    Peers = maps:get(<<"peers">>, Document, invalid),
    json_object(Document) andalso is_list(Peers) andalso
        lists:all(fun valid_peer_identity/1, Peers) andalso
        valid_operational_without_bootstrap_identity(Document, Peers).

valid_peer_identity(Peer) when is_map(Peer) ->
    case maps:find(<<"local_identity">>, Peer) of
        {ok, Identity} -> opendsc_config_schema:valid_identity(Identity);
        error -> true
    end;
valid_peer_identity(_) ->
    false.

%% The bootstrap identity is not available in the store. Validate its syntax
%% here; the manager validates ownership against bootstrap during decoding.
valid_operational_without_bootstrap_identity(Document, Peers) ->
    Shape = Document#{
        <<"peers">> => [maps:remove(<<"local_identity">>, Peer) || Peer <- Peers]
    },
    case opendsc_config_schema:decode(Shape, #{source => stored}) of
        {ok, _, _} -> true;
        {error, _} -> false
    end.

json_object(Value) when is_map(Value) ->
    lists:all(
        fun({Key, Item}) -> is_binary(Key) andalso json_object(Item) end,
        maps:to_list(Value)
    );
json_object(Value) when is_list(Value) ->
    lists:all(fun json_object/1, Value);
json_object(Value) when is_binary(Value); is_integer(Value); is_float(Value) ->
    true;
json_object(true) ->
    true;
json_object(false) ->
    true;
json_object(null) ->
    true;
json_object(_) ->
    false.

stored_document(Document) ->
    Version = maps:get(<<"version">>, Document, invalid),
    Digest = maps:get(<<"sha256">>, Document, invalid),
    Content = maps:without([<<"history">>, <<"sha256">>], Document),
    case
        (valid_operational_document(Document) orelse valid_legacy_listener_document(Document)) andalso
            maps:get(<<"schema_version">>, Document, undefined) =:= 1 andalso
            is_integer(Version) andalso Version > 0 andalso
            valid_digest(Digest) andalso Digest =:= digest(Content) andalso
            valid_manifest_optional(Document, Version, Digest)
    of
        true -> ok;
        false -> {error, #{reason => invalid_stored_document}}
    end.

valid_legacy_listener_document(#{<<"global">> := Global} = Document) when is_map(Global) ->
    Obsolete = [<<"listen_address">>, <<"listen_port">>, <<"sctp_listeners">>],
    HasObsolete = lists:any(fun(Key) -> maps:is_key(Key, Global) end, Obsolete),
    ValidAddress =
        case maps:find(<<"listen_address">>, Global) of
            error ->
                true;
            {ok, Address} when is_binary(Address) ->
                case inet:parse_address(binary_to_list(Address)) of
                    {ok, _} -> true;
                    _ -> false
                end;
            _ ->
                false
        end,
    ValidPort =
        case maps:find(<<"listen_port">>, Global) of
            error -> true;
            {ok, Port} -> is_integer(Port) andalso Port >= 1 andalso Port =< 65535
        end,
    ValidSctp =
        case maps:find(<<"sctp_listeners">>, Global) of
            error -> true;
            {ok, Listeners} -> opendsc_config_schema:legacy_sctp_listeners(Listeners)
        end,
    HasObsolete andalso ValidAddress andalso ValidPort andalso ValidSctp andalso
        valid_operational_document(Document#{<<"global">> => maps:without(Obsolete, Global)});
valid_legacy_listener_document(_) ->
    false.

valid_stored_source(Document) ->
    verify(Document, stored) =:= ok.

valid_manifest_optional(Document, Version, Digest) ->
    case maps:find(<<"history">>, Document) of
        error ->
            true;
        {ok, Manifest} ->
            case valid_manifest(Manifest) of
                {ok, [#{<<"version">> := Version, <<"sha256">> := Digest} | _]} -> true;
                _ -> false
            end
    end.

valid_digest(Digest) when is_binary(Digest), byte_size(Digest) =:= 64 ->
    lists:all(
        fun(Char) -> (Char >= $0 andalso Char =< $9) orelse (Char >= $a andalso Char =< $f) end,
        binary_to_list(Digest)
    );
valid_digest(_) ->
    false.

valid_manifest(Manifest) when is_list(Manifest), Manifest =/= [] ->
    valid_manifest_entries(Manifest, infinity, []);
valid_manifest(_) ->
    error.

valid_manifest_entries([], _, Acc) ->
    {ok, lists:reverse(Acc)};
valid_manifest_entries(
    [#{<<"version">> := Version, <<"sha256">> := Digest} = Entry | Rest], Prior, Acc
) when
    is_integer(Version), Version > 0
->
    case maps:size(Entry) =:= 2 andalso valid_digest(Digest) andalso Version < Prior of
        true -> valid_manifest_entries(Rest, Version, [Entry | Acc]);
        false -> error
    end;
valid_manifest_entries(_, _, _) ->
    error.

valid_publication(Primary, [Active | _] = History) ->
    ValidHistory = lists:all(
        fun(Document) ->
            is_map(Document) andalso
                not maps:is_key(<<"history">>, Document) andalso
                valid_stored_source(Document)
        end,
        History
    ),
    case
        verify(Primary, stored) =:= ok andalso ValidHistory andalso
            canonical(maps:remove(<<"history">>, Primary)) =:= canonical(Active)
    of
        false ->
            {error, #{reason => invalid_publication}};
        true ->
            Versions = [maps:get(<<"version">>, Document) || Document <- History],
            case strictly_descending(Versions) of
                true ->
                    {ok, [manifest_entry(Document) || Document <- History]};
                false ->
                    {error, #{reason => invalid_history_order}}
            end
    end;
valid_publication(_, _) ->
    {error, #{reason => empty_history}}.

strictly_descending([_]) -> true;
strictly_descending([A, B | Rest]) when A > B -> strictly_descending([B | Rest]);
strictly_descending(_) -> false.

manifest_entry(#{<<"version">> := Version, <<"sha256">> := Digest}) ->
    #{<<"version">> => Version, <<"sha256">> => Digest}.

ensure_versions(Store, []) ->
    {ok, Store};
ensure_versions(Store, [Document | Rest]) ->
    Version = maps:get(<<"version">>, Document),
    case ensure_version(Store, Version, Document) of
        {ok, Store1} -> ensure_versions(Store1, Rest);
        {error, Reason, Store1} -> {error, Reason, Store1}
    end.

ensure_version(Store, Version, Document) ->
    Path = version_path(Store, Version),
    Expected = maps:get(Version, maps:get(version_identities, Store), missing),
    case checked_target_info(Store, version, Version, Path, Expected) of
        {ok, missing} ->
            Bytes = canonical(Document),
            case write_target(Store, version, Version, Path, Bytes) of
                {ok, Store1} -> {ok, Store1};
                {error, Reason, Store1} -> {error, Reason, Store1}
            end;
        {ok, Info} ->
            case read_target(Store, version, Path, Info) of
                {ok, ExistingBytes} ->
                    case decode_document(ExistingBytes) of
                        {ok, Existing} ->
                            case
                                valid_stored_source(Existing) andalso
                                    canonical(Existing) =:= canonical(Document)
                            of
                                true ->
                                    ensure_version_durable(Store, Version);
                                false ->
                                    {error, #{reason => version_content_conflict}, Store}
                            end;
                        _ ->
                            {error, #{reason => version_content_conflict}, Store}
                    end;
                {error, Reason} ->
                    {error, Reason, Store}
            end;
        {error, Reason} ->
            {error, Reason, Store}
    end.

ensure_version_durable(Store, Version) ->
    case maps:is_key(Version, maps:get(pending_versions, Store)) of
        false ->
            {ok, Store};
        true ->
            case sync_directory(Store, version, Version, maps:get(versions_dir, Store)) of
                ok ->
                    {ok, clear_pending(Store, version, Version)};
                {error, Reason} ->
                    {error, Reason#{durability => unknown}, Store}
            end
    end.

write_primary(Store, Document) ->
    Version = maps:get(<<"version">>, Document),
    write_target(Store, primary, Version, maps:get(primary, Store), canonical(Document)).

write_target(Store, Kind, Version, Path, Bytes) ->
    Parent = filename:dirname(Path),
    case
        {
            parent_identity(Store, Kind, Parent),
            checked_target_info(
                Store, Kind, Version, Path, target_identity(Store, Kind, Version)
            )
        }
    of
        {ok, {ok, _}} ->
            write_temporary(Store, Kind, Version, Path, Parent, Bytes);
        {{error, Reason}, _} ->
            {error, Reason, Store};
        {_, {error, Reason}} ->
            {error, Reason, Store}
    end.

write_temporary(Store, Kind, Version, Path, Parent, Bytes) ->
    Temp = filename:join(
        Parent,
        ".opendsc-config-" ++ atom_to_list(Kind) ++ "-" ++ random_suffix() ++ ".tmp"
    ),
    case
        io_step({Kind, temporary_open}, Version, fun() ->
            file:open(Temp, [write, raw, binary, exclusive])
        end)
    of
        {ok, File} ->
            case file:read_file_info(File) of
                {ok, Info} ->
                    case trusted_temporary_info(Store, Kind, Info) of
                        true ->
                            Expected = temporary_identity(Info),
                            Result = prepare_temporary(Temp, File, Kind, Version, Bytes),
                            Close = checked_close(File, {Kind, close}, Version),
                            finish_temporary(
                                Store, Kind, Version, Path, Parent, Temp, Expected, Result, Close
                            );
                        false ->
                            temporary_identity_failure(Store, Kind, Version, Temp, File)
                    end;
                {error, _} ->
                    temporary_identity_failure(Store, Kind, Version, Temp, File)
            end;
        {error, Reason} ->
            {error, reason_map(Reason), Store}
    end.

temporary_identity_failure(Store, Kind, Version, Temp, File) ->
    Reason =
        case checked_close(File, {Kind, close}, Version) of
            ok -> #{reason => temporary_identity_unavailable};
            {error, _} -> #{reason => temporary_identity_unavailable, close_failed => true}
        end,
    cleanup_after_failure(Store, Kind, Version, Temp, untrusted, Reason).

prepare_temporary(Temp, File, Kind, Version, Bytes) ->
    Steps = [
        fun() ->
            io_step({Kind, temporary_permissions}, Version, fun() ->
                file:change_mode(Temp, 8#600)
            end)
        end,
        fun() -> io_step({Kind, write}, Version, fun() -> file:write(File, Bytes) end) end,
        fun() -> io_step({Kind, sync}, Version, fun() -> file:sync(File) end) end
    ],
    run_steps(Steps).

run_steps([]) ->
    ok;
run_steps([Step | Rest]) ->
    case Step() of
        ok -> run_steps(Rest);
        {error, _} = Error -> Error;
        Other -> {error, Other}
    end.

-ifdef(TEST).
checked_close(File, Point, Version) ->
    Hook = hook_result(Point, Version),
    Actual = file:close(File),
    case {Hook, Actual} of
        {continue, ok} -> ok;
        {{return, Result}, ok} -> Result;
        {continue, {error, Reason}} -> {error, Reason};
        {{return, {error, _} = Error}, _} -> Error;
        {{return, Other}, _} -> {error, Other}
    end.
-else.
checked_close(File, _, _) ->
    file:close(File).
-endif.

finish_temporary(Store, Kind, Version, Path, Parent, Temp, Expected, Result, Close) ->
    case {Result, Close} of
        {ok, ok} ->
            case checked_temporary_info(Store, Kind, Version, Temp, Expected, true) of
                {ok, Info} when Info =/= missing ->
                    finish_checked_temporary(Store, Kind, Version, Path, Parent, Temp, Expected);
                {ok, missing} ->
                    cleanup_after_failure(
                        Store, Kind, Version, Temp, Expected, #{reason => temporary_changed}
                    );
                {error, Reason} ->
                    cleanup_after_failure(Store, Kind, Version, Temp, Expected, Reason)
            end;
        {{error, Reason}, _} ->
            cleanup_after_failure(Store, Kind, Version, Temp, Expected, Reason);
        {_, {error, Reason}} ->
            cleanup_after_failure(Store, Kind, Version, Temp, Expected, Reason)
    end.

finish_checked_temporary(Store, Kind, Version, Path, Parent, Temp, Expected) ->
    case check_target_identity(Store, Kind, Version, Path) of
        ok ->
            install_temporary(Store, Kind, Version, Path, Parent, Temp, Expected);
        {error, Reason} ->
            cleanup_after_failure(Store, Kind, Version, Temp, Expected, Reason)
    end.

install_temporary(Store, doic_sequence, Version, Path, Parent, Temp, Expected) ->
    case target_identity(Store, doic_sequence, Version) of
        missing ->
            case io_step({doic_sequence, link}, Version, fun() -> file:make_link(Temp, Path) end) of
                ok ->
                    unlink_provisioned_temporary(Store, Version, Path, Parent, Temp, Expected);
                {error, Reason} ->
                    cleanup_after_failure(Store, doic_sequence, Version, Temp, Expected, Reason)
            end;
        _ ->
            rename_temporary(Store, doic_sequence, Version, Path, Parent, Temp, Expected)
    end;
install_temporary(Store, Kind, Version, Path, Parent, Temp, Expected) ->
    rename_temporary(Store, Kind, Version, Path, Parent, Temp, Expected).

rename_temporary(Store, Kind, Version, Path, Parent, Temp, Expected) ->
    case io_step({Kind, rename}, Version, fun() -> file:rename(Temp, Path) end) of
        ok ->
            renamed_target(Store, Kind, Version, Path, Parent);
        {error, Reason} ->
            cleanup_after_failure(Store, Kind, Version, Temp, Expected, Reason)
    end.

unlink_provisioned_temporary(Store, Version, Path, Parent, Temp, Expected) ->
    case
        {
            parent_identity(Store, doic_sequence, Parent),
            file:read_link_info(Temp),
            file:read_link_info(Path)
        }
    of
        {ok, {ok, #file_info{type = regular, mode = Mode, links = 2} = TempInfo},
            {ok, #file_info{type = regular, mode = Mode, links = 2} = TargetInfo}} when
            Mode band 8#7777 =:= 8#600
        ->
            case {temporary_identity(TempInfo), temporary_identity(TargetInfo)} of
                {Expected, Expected} ->
                    case
                        io_step({doic_sequence, temporary_unlink}, Version, fun() ->
                            file:delete(Temp)
                        end)
                    of
                        ok ->
                            renamed_target(Store, doic_sequence, Version, Path, Parent);
                        {error, Reason} ->
                            {error, (reason_map(Reason))#{durability => unknown}, Store}
                    end;
                _ ->
                    {error, #{reason => target_changed, durability => unknown}, Store}
            end;
        _ ->
            {error, #{reason => target_changed, durability => unknown}, Store}
    end.

renamed_target(Store, Kind, Version, Path, Parent) ->
    case file:read_link_info(Path) of
        {ok, #file_info{type = regular, mode = Mode, links = 1} = Info} when
            Mode band 8#7777 =:= 8#600
        ->
            Store1 = set_target_identity(Store, Kind, Version, Info),
            case sync_directory(Store1, Kind, Version, Parent) of
                ok ->
                    {ok, clear_pending(Store1, Kind, Version)};
                {error, Reason} ->
                    {error, Reason#{durability => unknown},
                        mark_pending(
                            Store1, Kind, Version
                        )}
            end;
        _ ->
            {error, #{reason => target_changed, durability => unknown},
                mark_pending(Store, Kind, Version)}
    end.

cleanup_after_failure(Store, Kind, Version, Path, Expected, Reason) ->
    Entry = temporary_entry(Kind, Version, Path, Expected),
    Store1 = Store#{
        pending_temporaries => [
            Entry | maps:get(pending_temporaries, Store, [])
        ]
    },
    case cleanup_temporaries(Store1, [Kind]) of
        {ok, Store2} ->
            {error, reason_map(Reason), Store2};
        {error, CleanupReason, Store2} ->
            {error,
                (reason_map(Reason))#{
                    temporary_cleanup => pending,
                    temporary_cleanup_reason => maps:get(reason, CleanupReason)
                },
                Store2}
    end.

cleanup_temporaries(Store, Kinds) ->
    cleanup_temporary_entries(maps:get(pending_temporaries, Store, []), Store, Kinds, []).

cleanup_temporary_entries([], Store, _, Remaining) ->
    {ok, Store#{pending_temporaries => lists:reverse(Remaining)}};
cleanup_temporary_entries([Entry | Rest], Store, Kinds, Remaining) ->
    case lists:member(maps:get(kind, Entry), Kinds) of
        false ->
            cleanup_temporary_entries(Rest, Store, Kinds, [Entry | Remaining]);
        true ->
            case cleanup_temporary_entry(Store, Entry) of
                {ok, Store1} ->
                    cleanup_temporary_entries(Rest, Store1, Kinds, Remaining);
                {error, Reason, Store1, Entry1} ->
                    {error, Reason#{temporary_kind => maps:get(kind, Entry1)}, Store1#{
                        pending_temporaries => lists:reverse(Remaining) ++ [Entry1 | Rest]
                    }}
            end
    end.

cleanup_temporary_entry(Store, #{removed := true} = Entry) ->
    sync_temporary_cleanup(Store, Entry);
cleanup_temporary_entry(
    Store, #{kind := Kind, version := Version, path := Path, expected := Expected} = Entry
) ->
    case checked_temporary_info(Store, Kind, Version, Path, Expected, false) of
        {ok, missing} ->
            sync_temporary_cleanup(Store, Entry#{removed => true});
        {ok, _} ->
            case io_step({Kind, temporary_delete}, Version, fun() -> file:delete(Path) end) of
                ok ->
                    sync_temporary_cleanup(Store, Entry#{removed => true});
                {error, enoent} ->
                    sync_temporary_cleanup(Store, Entry#{removed => true});
                {error, Reason} ->
                    {error, reason_map(Reason), Store, Entry};
                Other ->
                    {error, reason_map(Other), Store, Entry}
            end;
        {error, Reason} ->
            {error, Reason, Store, Entry}
    end.

sync_temporary_cleanup(Store, #{kind := Kind, version := Version} = Entry) ->
    Parent =
        case Entry of
            #{parent := Directory} -> Directory;
            #{path := Path} -> filename:dirname(Path)
        end,
    Result = io_step({Kind, temporary_cleanup_sync}, Version, fun() ->
        sync_directory(Store, Kind, Version, Parent)
    end),
    case Result of
        ok ->
            {ok, clear_directory_uncertainty(Store, Kind)};
        {error, Reason} ->
            {error, reason_map(Reason), Store, Entry#{removed => true, uncertain => true}};
        Other ->
            {error, reason_map(Other), Store, Entry#{removed => true, uncertain => true}}
    end.

checked_temporary_info(Store, Kind, Version, Path, Expected, RequirePrivate) ->
    case parent_identity(Store, Kind, filename:dirname(Path)) of
        ok ->
            case
                io_step({Kind, temporary_check}, Version, fun() -> file:read_link_info(Path) end)
            of
                {ok, #file_info{type = regular, links = 1, mode = Mode} = Info} when
                    Expected =/= untrusted
                ->
                    case
                        temporary_identity(Info) =:= Expected andalso
                            (not RequirePrivate orelse Mode band 8#7777 =:= 8#600)
                    of
                        true -> {ok, Info};
                        false -> {error, #{reason => temporary_changed}}
                    end;
                {error, enoent} ->
                    {ok, missing};
                {error, Reason} ->
                    {error, reason_map(Reason)};
                _ ->
                    {error, #{reason => temporary_changed}}
            end;
        {error, _} = Error ->
            Error
    end.

check_target_identity(Store, Kind, Version, Path) ->
    case io_step({Kind, check_identity}, Version, fun() -> ok end) of
        ok ->
            Expected = target_identity(Store, Kind, Version),
            case file:read_link_info(Path) of
                {error, enoent} when Expected =:= missing ->
                    ok;
                {ok, Info} when Expected =/= missing ->
                    case identity(Info) =:= identity(Expected) of
                        true -> ok;
                        false -> {error, #{reason => target_changed}}
                    end;
                _ ->
                    {error, #{reason => target_changed}}
            end;
        {error, Reason} ->
            {error, reason_map(Reason)};
        Other ->
            {error, reason_map(Other)}
    end.

checked_target_info(_Store, Kind, Version, Path, Expected) ->
    case io_step({Kind, target_info}, Version, fun() -> file:read_link_info(Path) end) of
        {error, enoent} when Expected =:= missing ->
            {ok, missing};
        {ok, #file_info{type = regular, mode = Mode, links = 1} = Info} when
            Mode band 8#7777 =:= 8#600, Expected =/= missing
        ->
            case identity(Info) =:= identity(Expected) of
                true -> {ok, Info};
                false -> {error, #{reason => target_changed}}
            end;
        {error, Reason} ->
            {error, reason_map(Reason)};
        _ ->
            {error, #{reason => target_changed}}
    end.

target_identity(Store, primary, _) ->
    maps:get(primary_identity, Store);
target_identity(Store, lkg, _) ->
    maps:get(lkg_identity, Store);
target_identity(Store, audit_sequence, _) ->
    maps:get(audit_sequence_identity, Store);
target_identity(Store, doic_sequence, _) ->
    maps:get(doic_sequence_identity, Store);
target_identity(Store, version, Version) ->
    maps:get(Version, maps:get(version_identities, Store), missing).

set_target_identity(Store, primary, _, Info) ->
    Store#{primary_identity => Info};
set_target_identity(Store, lkg, _, Info) ->
    Store#{lkg_identity => Info};
set_target_identity(Store, audit_sequence, _, Info) ->
    Store#{audit_sequence_identity => Info};
set_target_identity(Store, doic_sequence, _, Info) ->
    Store#{doic_sequence_identity => Info};
set_target_identity(Store, version, Version, Info) ->
    Store#{version_identities => (maps:get(version_identities, Store))#{Version => Info}}.

mark_pending(Store, version, Version) ->
    Store#{pending_versions => (maps:get(pending_versions, Store))#{Version => true}};
mark_pending(Store, primary, _) ->
    Store#{pending_primary_uncertain => true};
mark_pending(Store, lkg, _) ->
    Store#{pending_lkg_uncertain => true};
mark_pending(Store, audit_sequence, _) ->
    Store#{pending_audit_sequence_uncertain => true};
mark_pending(Store, doic_sequence, _) ->
    Store#{pending_doic_sequence_uncertain => true}.

clear_pending(Store, Kind, _) ->
    clear_directory_uncertainty(Store, Kind).

clear_directory_uncertainty(Store, version) ->
    Store#{
        pending_versions => #{},
        pending_versions_directory_uncertain => false,
        pending_cleanup_uncertain => false
    };
clear_directory_uncertainty(Store, primary) ->
    Store#{pending_primary_uncertain => false};
clear_directory_uncertainty(Store, lkg) ->
    Store#{pending_lkg_uncertain => false};
clear_directory_uncertainty(Store, audit_sequence) ->
    Store#{pending_audit_sequence_uncertain => false};
clear_directory_uncertainty(Store, doic_sequence) ->
    Store#{pending_doic_sequence_uncertain => false};
clear_directory_uncertainty(Store, _) ->
    Store.

parent_identity(Store, primary, Parent) ->
    match_directory(Parent, maps:get(primary_parent_identity, Store));
parent_identity(Store, lkg, Parent) ->
    match_directory(Parent, maps:get(state_identity, Store));
parent_identity(Store, audit_sequence, Parent) ->
    match_directory(Parent, maps:get(state_identity, Store));
parent_identity(Store, doic_sequence, Parent) ->
    match_directory(Parent, maps:get(state_identity, Store));
parent_identity(Store, version, Parent) ->
    match_directory(Parent, maps:get(versions_identity, Store));
parent_identity(Store, cleanup, Parent) ->
    match_directory(Parent, maps:get(versions_identity, Store)).

match_directory(Path, Expected) ->
    case file:read_link_info(Path) of
        {ok, #file_info{type = directory} = Info} ->
            case directory_identity_info(Info) =:= Expected of
                true -> ok;
                false -> {error, #{reason => parent_changed}}
            end;
        _ ->
            {error, #{reason => parent_changed}}
    end.

read_target(Store, Kind, Path, Expected) ->
    Version = version_number(Path),
    case Expected of
        missing ->
            {error, #{reason => enoent}};
        _ ->
            case
                io_step({Kind, read}, Version, fun() ->
                    read_checked_file(Store, Kind, Path, Expected, Version)
                end)
            of
                {error, Reason} -> {error, reason_map(Reason)};
                Result -> Result
            end
    end.

read_checked_file(Store, Kind, Path, Expected, Version) ->
    Parent = filename:dirname(Path),
    case parent_identity(Store, Kind, Parent) of
        ok ->
            case checked_target_info(Store, Kind, Version, Path, Expected) of
                {ok, Info} when Info =/= missing ->
                    case file:open(Path, [read, raw, binary]) of
                        {ok, File} ->
                            read_open_file(File, Path, Info);
                        {error, Reason} ->
                            {error, reason_map(Reason)}
                    end;
                {error, _} = Error ->
                    Error;
                _ ->
                    {error, #{reason => enoent}}
            end;
        {error, _} = Error ->
            Error
    end.

read_open_file(File, Path, Expected) ->
    Result =
        case {file:read_file_info(File), file:read_link_info(Path)} of
            {{ok, OpenInfo}, {ok, PathInfo}} ->
                case
                    identity(OpenInfo) =:= identity(Expected) andalso
                        identity(PathInfo) =:= identity(Expected)
                of
                    true -> read_chunks(File, []);
                    false -> {error, #{reason => target_changed}}
                end;
            _ ->
                {error, #{reason => target_changed}}
        end,
    Close = file:close(File),
    case {Result, Close} of
        {{ok, Bytes}, ok} -> {ok, Bytes};
        {{error, _} = Error, ok} -> Error;
        {_, {error, Reason}} -> {error, reason_map(Reason)}
    end.

read_chunks(File, Acc) ->
    case file:read(File, ?CHUNK) of
        eof -> {ok, iolist_to_binary(lists:reverse(Acc))};
        {ok, Bytes} -> read_chunks(File, [Bytes | Acc]);
        {error, Reason} -> {error, reason_map(Reason)}
    end.

decode_document(Bytes) ->
    case opendsc_config_schema:decode_json(Bytes) of
        {error, #{reason := invalid_structure}} -> {error, #{reason => invalid_json}};
        Result -> Result
    end.

load_primary_document(Store, Primary) ->
    case {valid_stored_source(Primary), maps:find(<<"history">>, Primary)} of
        {true, {ok, Manifest}} ->
            case valid_manifest(Manifest) of
                {ok, Entries} ->
                    case load_versions(Store, Entries, Primary, []) of
                        {ok, History} -> {ok, Primary, History};
                        {error, _} = Error -> Error
                    end;
                error ->
                    {error, #{reason => invalid_history_manifest}}
            end;
        _ ->
            {error, #{reason => invalid_primary}}
    end.

load_versions(_, [], _, Acc) ->
    {ok, lists:reverse(Acc)};
load_versions(Store, [Entry | Rest], Primary, Acc) ->
    Version = maps:get(<<"version">>, Entry),
    Digest = maps:get(<<"sha256">>, Entry),
    Path = version_path(Store, Version),
    Expected = maps:get(Version, maps:get(version_identities, Store), missing),
    case read_target(Store, version, Path, Expected) of
        {ok, Bytes} ->
            case decode_document(Bytes) of
                {ok, Document} ->
                    case
                        valid_stored_source(Document) andalso
                            not maps:is_key(<<"history">>, Document) andalso
                            maps:get(<<"version">>, Document) =:= Version andalso
                            maps:get(<<"sha256">>, Document) =:= Digest andalso
                            primary_version_matches(Primary, Document, Version)
                    of
                        true -> load_versions(Store, Rest, Primary, [Document | Acc]);
                        false -> {error, #{reason => invalid_history_version}}
                    end;
                {error, _} ->
                    {error, #{reason => invalid_history_version}}
            end;
        {error, #{reason := enoent}} ->
            {error, #{reason => missing_history_version}};
        {error, _} = Error ->
            Error
    end.

primary_version_matches(Primary, Document, Version) ->
    case maps:get(<<"version">>, Primary) =:= Version of
        true ->
            canonical(maps:remove(<<"history">>, Primary)) =:= canonical(Document);
        false ->
            true
    end.

version_path(Store, Version) ->
    filename:join(maps:get(versions_dir, Store), integer_to_list(Version) ++ ".json").

prune(Store, Retained) ->
    Versions = maps:get(versions_dir, Store),
    case parent_identity(Store, cleanup, Versions) of
        ok ->
            case file:list_dir(Versions) of
                {ok, Names} ->
                    Obsolete = [
                        {Name, Version}
                     || Name <- Names,
                        {ok, Version} <- [parse_version_name(Name)],
                        not lists:member(Version, Retained)
                    ],
                    prune_files(Store, Obsolete, Retained);
                {error, Reason} ->
                    cleanup_error(Store, Reason)
            end;
        {error, Reason} ->
            cleanup_error(Store, Reason)
    end.

prune_files(Store, Obsolete, Retained) ->
    case delete_obsolete(Store, Obsolete) of
        {ok, Store1, SyncVersion} ->
            Pending = maps:get(pending_cleanup, Store1, false),
            case SyncVersion =/= undefined orelse Pending of
                false ->
                    {ok, Store1};
                true ->
                    Version =
                        case SyncVersion of
                            undefined -> 0;
                            _ -> SyncVersion
                        end,
                    case
                        sync_directory(
                            Store1, cleanup, Version, maps:get(versions_dir, Store1)
                        )
                    of
                        ok ->
                            {ok, Store1#{
                                pending_cleanup => false,
                                pending_cleanup_uncertain => false,
                                version_identities => retain_identities(
                                    maps:get(version_identities, Store1), Retained
                                )
                            }};
                        {error, Reason} ->
                            cleanup_error(Store1, Reason#{durability => unknown})
                    end
            end;
        {error, Reason, Store1} ->
            cleanup_error(Store1, Reason)
    end.

cleanup_error(Store, Reason0) ->
    Reason = reason_map(Reason0),
    Uncertain =
        maps:get(pending_cleanup_uncertain, Store, false) orelse
            maps:get(durability, Reason, undefined) =:= unknown,
    Failure =
        case Uncertain of
            true -> Reason#{durability => unknown};
            false -> Reason
        end,
    {error, Failure, Store#{
        pending_cleanup => true,
        pending_cleanup_uncertain => Uncertain
    }}.

delete_obsolete(Store, []) ->
    {ok, Store, undefined};
delete_obsolete(Store, [{Name, Version} | Rest]) ->
    Path = filename:join(maps:get(versions_dir, Store), Name),
    Expected = maps:get(Version, maps:get(version_identities, Store), missing),
    case checked_target_info(Store, version, Version, Path, Expected) of
        {ok, Info} when Info =/= missing ->
            case io_step({cleanup, delete}, Version, fun() -> file:delete(Path) end) of
                ok ->
                    Store1 = Store#{
                        version_identities => maps:remove(
                            Version, maps:get(version_identities, Store)
                        )
                    },
                    case delete_obsolete(Store1, Rest) of
                        {ok, Store2, undefined} -> {ok, Store2, Version};
                        {ok, Store2, SyncVersion} -> {ok, Store2, SyncVersion};
                        {error, Reason, Store2} -> {error, Reason#{durability => unknown}, Store2}
                    end;
                {error, Reason} ->
                    {error, reason_map(Reason), Store}
            end;
        {ok, missing} ->
            delete_obsolete(Store, Rest);
        {error, Reason} ->
            {error, Reason, Store}
    end.

retain_identities(Identities, Retained) ->
    maps:filter(fun(Version, _) -> lists:member(Version, Retained) end, Identities).

sync_directory(Store, Kind, Version, Directory) ->
    sync_directory(Store, Kind, Version, Directory, publication).

sync_directory(Store, Kind, Version, Directory, Phase) ->
    {OpenStep, SyncStep, CloseStep} = directory_steps(Phase),
    case parent_identity(Store, Kind, Directory) of
        ok ->
            case
                io_step({Kind, OpenStep}, Version, fun() ->
                    file:open(Directory, [read, raw, directory])
                end)
            of
                {ok, Handle} ->
                    Result =
                        case file:read_file_info(Handle) of
                            {ok, Info} ->
                                case
                                    directory_identity_info(Info) =:=
                                        directory_identity(Store, Kind)
                                of
                                    true ->
                                        io_step({Kind, SyncStep}, Version, fun() ->
                                            file:sync(Handle)
                                        end);
                                    false ->
                                        {error, parent_changed}
                                end;
                            _ ->
                                {error, parent_changed}
                        end,
                    Close = checked_close(Handle, {Kind, CloseStep}, Version),
                    case {Result, Close} of
                        {ok, ok} -> ok;
                        {{error, Reason}, _} -> {error, reason_map(Reason)};
                        {_, {error, Reason}} -> {error, reason_map(Reason)}
                    end;
                {error, Reason} ->
                    {error, reason_map(Reason)}
            end;
        {error, _} = Error ->
            Error
    end.

directory_steps(publication) ->
    {directory_open, directory_sync, directory_close};
directory_steps(startup) ->
    {startup_directory_open, startup_directory_sync, startup_directory_close}.

directory_identity(Store, primary) -> maps:get(primary_parent_identity, Store);
directory_identity(Store, lkg) -> maps:get(state_identity, Store);
directory_identity(Store, audit_sequence) -> maps:get(state_identity, Store);
directory_identity(Store, doic_sequence) -> maps:get(state_identity, Store);
directory_identity(Store, version) -> maps:get(versions_identity, Store);
directory_identity(Store, cleanup) -> maps:get(versions_identity, Store).

read_version_number(Path) ->
    case parse_version_name(filename:basename(Path)) of
        {ok, Version} -> Version;
        error -> 0
    end.

version_number(Path) -> read_version_number(Path).

-ifdef(TEST).
hook_result(Point, Version) ->
    case opendsc_test_hook:dispatch(?HOOK_KEY, [Point, Version]) of
        undefined -> continue;
        Result -> Result
    end.

io_step(Point, Version, Operation) ->
    case hook_result(Point, Version) of
        continue -> Operation();
        {return, Result} -> Result;
        _ -> Operation()
    end.
-else.
io_step(_, _, Operation) ->
    Operation().
-endif.

reason_map(#{reason := _} = Reason) -> Reason;
reason_map({error, Reason}) -> #{reason => Reason};
reason_map(Reason) -> #{reason => Reason}.

random_suffix() ->
    binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16))).

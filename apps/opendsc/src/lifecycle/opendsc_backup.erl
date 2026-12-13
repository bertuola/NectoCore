-module(opendsc_backup).
-include_lib("kernel/include/file.hrl").
-moduledoc """
Offline snapshot support and fixed source/archive bounds for F11 backups.

The limits are derived from the supported source inventory and 1 MiB
AES-256-GCM chunk framing. Backup capture must validate source limits before
reading and validate the encoded archive before publication.

## Backup API options

| Option | Required by | Valid values |
| --- | --- | --- |
| `mode` | `create/1` | `online` or `offline` |
| `diameter_file`, `config_state_dir` | offline mode | F10 durable-store paths |
| `bootstrap_file` | `create/1` | Absolute regular file, at most 1 MiB |
| `key_file` | `create/1`, `restore/1` | Service-account-owned regular file, mode `0600`, exactly 32 bytes |
| `output` | `create/1` | New absolute artifact path in a service-account-owned `0700` directory outside release/repository roots |
| `backup_directory` | `create_managed/0`, `list/1`, `metadata/1`, `restore_managed/2` | Cold F10 bootstrap path; service-account-owned directory, mode `0700`, outside release/repository roots |
| `backup_key_file` | managed operations | Cold F10 bootstrap path; service-account-owned regular file, mode `0600`, exactly 32 bytes |
| `backup_bootstrap_file` | `create_managed/0` | Cold F10 bootstrap path to the exact bootstrap file archived by F11 |
| `input` | `verify/1`, `restore/1` | Service-account-owned regular encrypted artifact, mode `0600`, within the fixed artifact bound |
| `release_root` | `create/1` | Absolute release root used to reject in-release output |
| `repository_root` | `create/1` | Optional absolute repository root; detected from the working directory when omitted |
| `external_files` | `create/1` | At most 12 maps containing a source `path` and unique `relative_path` under `external/` |
| `external_files` | `restore/1` | Exact mapping of each manifest `external/` path to an absolute destination |

## Configuration

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
| --- | --- | --- | --- | --- | --- | --- |
| diameter_file | bootstrap | Nonempty filesystem path | required | Nonempty path without NUL; unreadable or invalid sources fail explicitly | cold | startup failure |
| config_state_dir | bootstrap | Absolute filesystem path | required | Private absolute directory outside release artifacts; no NUL | cold | startup failure |
| backup_directory | bootstrap | Absolute filesystem path | /var/lib/opendsc/backups | Service-account-owned directory with mode 0700, outside release and repository roots | cold | startup failure |
| backup_key_file | bootstrap | Absolute filesystem path | /var/lib/opendsc/backup.key | Service-account-owned regular file with mode 0600 containing exactly 32 bytes | cold | startup failure |
| backup_bootstrap_file | bootstrap | Absolute filesystem path | /etc/opendsc/sys.config | Existing regular bootstrap file readable by the service account; bounded to 1 MiB | cold | startup failure |
| pseudonym_active_key_id | bootstrap | DNS-safe key identifier |  | Lower-case DNS-safe pseudonym key identifier | cold | startup failure |
| pseudonym_key_file | bootstrap | Absolute filesystem path | /var/lib/opendsc/pseudonym.key | Protected 32-byte pseudonym key file with mode 0600 | cold | startup failure |
| pseudonym_key_files | bootstrap | Map of DNS-safe key identifiers to absolute key-file paths | #{} | At most 11 protected 32-byte key files with mode 0600; the active ID must be present | cold | startup failure |
""".

-export([
    limits/0,
    create/1,
    create_managed/0,
    verify/1,
    list/1,
    metadata/1,
    restore_managed/2,
    restore/1,
    recover_restore/1,
    offline_snapshot/1,
    validate_sources/1,
    validate_member_count/1,
    chunk_count/1,
    validate_archive_size/1,
    encrypt_payload/2,
    decrypt_payload/2,
    validate_manifest/1
]).
-ifdef(TEST).
-export([
    chunk_nonce_test/2,
    with_io_test_hook/2,
    test_managed_pseudonym_sources/1
]).
-endif.

-define(IO_HOOK_KEY, {?MODULE, io_test_hook}).
-ifdef(TEST).
-define(
    RESTORE_TEST_IO_ERROR,
    ; {_, _, {error, Reason}} -> {error, {restore_interrupted, Reason}}
).
-define(
    SOURCE_TEST_IO_ERROR,
    ; {error, Reason} -> {error, {source_validation_failed, Reason}}
).
-define(
    ARTIFACT_TEST_IO_ERROR,
    ; {error, Reason} -> {error, {artifact_write_failed, Reason}}
).
-else.
-define(RESTORE_TEST_IO_ERROR,).
-define(SOURCE_TEST_IO_ERROR,).
-define(ARTIFACT_TEST_IO_ERROR,).
-endif.

-type source_kind() :: bootstrap | operational | version | last_known_good | external.
-type source() :: {source_kind(), non_neg_integer()}.
-type limits() :: #{
    chunk_bytes := pos_integer(),
    max_chunks := pos_integer(),
    max_plaintext_bytes := pos_integer(),
    max_archive_bytes := pos_integer(),
    max_source_members := pos_integer(),
    max_members := pos_integer(),
    source_bytes := #{source_kind() => pos_integer()},
    source_counts := #{source_kind() => pos_integer()}
}.

-define(MIB, 1048576).
-define(CHUNK_BYTES, ?MIB).
-define(MAX_CHUNKS, 64).
-define(MAX_PLAINTEXT_BYTES, (?CHUNK_BYTES * ?MAX_CHUNKS)).
-define(MAX_ARCHIVE_BYTES, (65 * ?MIB)).
-define(MAX_MANIFEST_BYTES, ?MIB).
-define(MAX_RESTORE_JOURNAL_BYTES, (2 * ?MIB)).
-define(MAX_SOURCE_MEMBERS, 25).
-define(MAX_MEMBERS, 32).
-define(MAX_MANAGEMENT_BACKUPS, 10000).
-define(MANAGEMENT_PAGE_MAX, 100).
-define(MANAGEMENT_BACKUP_ID_BYTES, 32).

-doc "Return the immutable backup source, plaintext, chunk, member, and encrypted-artifact limits. Introduced in 0.1.0.".
-spec limits() -> limits().
limits() ->
    #{
        chunk_bytes => ?CHUNK_BYTES,
        max_chunks => ?MAX_CHUNKS,
        max_plaintext_bytes => ?MAX_PLAINTEXT_BYTES,
        max_archive_bytes => ?MAX_ARCHIVE_BYTES,
        max_source_members => ?MAX_SOURCE_MEMBERS,
        max_members => ?MAX_MEMBERS,
        source_bytes => #{
            bootstrap => ?MIB,
            operational => 4 * ?MIB,
            version => 4 * ?MIB,
            last_known_good => 4 * ?MIB,
            external => ?MIB
        },
        source_counts => #{
            bootstrap => 1,
            operational => 1,
            version => 10,
            last_known_good => 1,
            external => 12
        }
    }.

-doc """
Read one durable offline configuration set without creating or changing store
files. The configuration manager must be stopped; online snapshots belong to
`opendsc_config:backup_snapshot/0`. Introduced in 0.1.0.
""".
-spec offline_snapshot(map()) ->
    {ok, #{
        generation := pos_integer(),
        primary := binary(),
        history := [binary()],
        last_known_good := binary()
    }}
    | {error,
        node_running
        | invalid_options
        | {primary_unavailable, map()}
        | {last_known_good_unavailable, map()}
        | {store_unavailable, map()}}.
offline_snapshot(#{diameter_file := _, config_state_dir := _, release_root := _} = Options) ->
    case whereis(opendsc_config) of
        Pid when is_pid(Pid) ->
            {error, node_running};
        undefined ->
            read_offline_snapshot(Options)
    end;
offline_snapshot(_) ->
    {error, invalid_options}.

read_offline_snapshot(Options) ->
    case opendsc_config_store:prepare_read_only(Options) of
        {ok, Store} ->
            case
                {
                    opendsc_config_store:load_primary(Store),
                    opendsc_config_store:load_last_known_good(Store)
                }
            of
                {{ok, Primary, History}, {ok, LastKnownGood}} ->
                    {ok, #{
                        generation => maps:get(<<"version">>, Primary),
                        primary => opendsc_config_store:canonical(Primary),
                        history => [
                            opendsc_config_store:canonical(Document)
                         || Document <- History
                        ],
                        last_known_good => opendsc_config_store:canonical(LastKnownGood)
                    }};
                {{error, Reason}, _} ->
                    {error, {primary_unavailable, Reason}};
                {_, {error, Reason}} ->
                    {error, {last_known_good_unavailable, Reason}}
            end;
        {error, Reason} ->
            {error, {store_unavailable, Reason}}
    end.

-doc """
Create an encrypted backup from the F10 online snapshot or a stopped node's
durable offline snapshot. The core opens and validates `key_file` locally.
Introduced in 0.1.0.
""".
-spec create(map()) -> {ok, map()} | {error, term()}.
create(#{mode := online} = Options) ->
    case opendsc_config:backup_snapshot() of
        {ok, Snapshot} -> create_from_snapshot(Snapshot, Options);
        {error, Reason} -> {error, {snapshot_unavailable, Reason}}
    end;
create(#{mode := offline} = Options) ->
    case offline_snapshot(Options) of
        {ok, Snapshot} -> create_from_snapshot(Snapshot, Options);
        {error, _} = Error -> Error
    end;
create(_) ->
    {error, invalid_options}.

-doc """
Create an encrypted online backup in the configured protected directory.
The F10 snapshot, key, bootstrap path and output path are selected server-side;
the generated backup identifier is the only result that leaves this module.
Introduced in 0.1.0. F15 addition.
""".
-spec create_managed() -> {ok, map()} | {error, term()}.
create_managed() ->
    case opendsc_config:backup_settings() of
        {ok, Settings} ->
            case opendsc_config:backup_snapshot() of
                {ok, Snapshot} ->
                    BackupId = binary:encode_hex(crypto:strong_rand_bytes(16), lowercase),
                    Directory = maps:get(backup_directory, Settings),
                    Output = filename:join(Directory, binary_to_list(BackupId) ++ ".odsc"),
                    case {release_root(), managed_pseudonym_sources(Settings)} of
                        {{ok, ReleaseRoot}, {ok, ExternalFiles}} ->
                            Options = #{
                                bootstrap_file => maps:get(backup_bootstrap_file, Settings),
                                key_file => maps:get(backup_key_file, Settings),
                                output => Output,
                                release_root => ReleaseRoot,
                                external_files => ExternalFiles,
                                backup_id => BackupId
                            },
                            create_from_snapshot(Snapshot, Options);
                        {{error, _} = Error, _} ->
                            Error;
                        {_, {error, _} = Error} ->
                            Error
                    end;
                {error, Reason} ->
                    {error, {snapshot_unavailable, Reason}}
            end;
        {error, _} = MappingError ->
            MappingError
    end.

-doc """
Authenticate and validate a complete backup without extracting or publishing
files. Returns bounded artifact metadata only.
Introduced in 0.1.0.
""".
-spec verify(map()) ->
    {ok, #{
        backup_id := binary(),
        created_at := binary(),
        release_version := binary(),
        config_generation := pos_integer(),
        file_count := pos_integer()
    }}
    | {error, term()}.
verify(#{input := _, key_file := _} = Options) ->
    case capture_restore_inputs(Options) of
        {ok, Credential, KeyRecord, ArtifactRecord} ->
            case decrypt_payload(maps:get(bytes, ArtifactRecord), Credential) of
                {error, _} = Error ->
                    Error;
                Plaintext when is_binary(Plaintext) ->
                    case decode_backup_archive(Plaintext) of
                        {ok, Manifest, _Contents} ->
                            case verify_sources_unchanged([KeyRecord, ArtifactRecord]) of
                                ok ->
                                    {ok, #{
                                        backup_id => maps:get(backup_id, Manifest),
                                        created_at => maps:get(created_at, Manifest),
                                        release_version => maps:get(release_version, Manifest),
                                        config_generation => maps:get(
                                            config_generation, Manifest
                                        ),
                                        file_count => length(maps:get(files, Manifest))
                                    }};
                                {error, _} = Error ->
                                    Error
                            end;
                        {error, _} = Error ->
                            Error
                    end
            end;
        {error, _} = Error ->
            Error
    end;
verify(_) ->
    {error, invalid_options}.

-doc """
List verified backups from the protected server-owned backup directory.
Options contain only `limit` (1..100) and an opaque backup-ID `cursor`.
Filesystem paths and encryption credentials are read from trusted application
configuration and are never accepted from the query. Corrupt artifacts fail
the whole page instead of being silently omitted.
Introduced in 0.1.0. F15 addition.
""".
-spec list(map()) ->
    {ok, #{items := [map()], next_cursor := binary() | undefined}}
    | {error, invalid_options | invalid_backup_id | invalid_backup_directory | term()}.
list(Options) when is_map(Options) ->
    case maps:keys(Options) -- [limit, cursor] of
        [] ->
            case management_page_options(Options) of
                {ok, Limit, Cursor} ->
                    with_management_paths(fun(Directory, KeyFile) ->
                        list_backups(Directory, KeyFile, Limit, Cursor)
                    end);
                {error, _} = Error ->
                    Error
            end;
        _ ->
            {error, invalid_options}
    end;
list(_) ->
    {error, invalid_options}.

-doc """
Authenticate one identifier-scoped backup from the protected server-owned
directory and return bounded metadata. The identifier cannot contain path
separators; key and artifact paths remain server-owned.
Introduced in 0.1.0. F15 addition.
""".
-spec metadata(binary()) -> {ok, map()} | {error, invalid_backup_id | not_found | term()}.
metadata(BackupId) ->
    case valid_management_backup_id(BackupId) of
        true ->
            with_management_paths(fun(Directory, KeyFile) ->
                management_metadata(Directory, KeyFile, BackupId)
            end);
        false ->
            {error, invalid_backup_id}
    end.

-doc """
Restore an identifier-scoped backup using the configured F11 destinations.
The expected active or durable F10 version is checked before invoking the
native restore. A running manager returns `node_running` without publishing;
when stopped, destinations are read from the trusted application environment.
Introduced in 0.1.0. F15 addition.
""".
-spec restore_managed(binary(), pos_integer()) -> {ok, map()} | {error, term()}.
restore_managed(BackupId, ExpectedVersion) when
    is_integer(ExpectedVersion), ExpectedVersion > 0
->
    case valid_management_backup_id(BackupId) of
        false ->
            {error, invalid_backup_id};
        true ->
            case metadata(BackupId) of
                {ok, _} -> restore_managed_current(BackupId, ExpectedVersion);
                {error, _} = Error -> Error
            end
    end;
restore_managed(_, _) ->
    {error, invalid_options}.

restore_managed_current(BackupId, ExpectedVersion) ->
    case whereis(opendsc_config) of
        Pid when is_pid(Pid) ->
            case {opendsc_config:backup_settings(), opendsc_config:snapshot()} of
                {{ok, Settings}, {ok, #{version := ExpectedVersion}}} ->
                    restore_managed_with_settings(BackupId, Settings);
                {{ok, _Settings}, {ok, #{version := CurrentVersion}}} ->
                    {error, {version_conflict, CurrentVersion}};
                {{error, _} = Error, _} ->
                    Error;
                {_, {error, _} = Error} ->
                    Error
            end;
        undefined ->
            case {offline_managed_settings(), release_root()} of
                {{ok, Settings}, {ok, ReleaseRoot}} ->
                    case offline_snapshot(Settings#{release_root => ReleaseRoot}) of
                        {ok, #{generation := ExpectedVersion}} ->
                            restore_managed_with_settings(BackupId, Settings);
                        {ok, #{generation := CurrentVersion}} ->
                            {error, {version_conflict, CurrentVersion}};
                        {error, _} = Error ->
                            Error
                    end;
                {{error, _} = Error, _} ->
                    Error;
                {_, {error, _} = Error} ->
                    Error
            end
    end.

restore_managed_with_settings(BackupId, Settings) ->
    Input = filename:join(
        maps:get(backup_directory, Settings),
        binary_to_list(BackupId) ++ ".odsc"
    ),
    case
        {
            release_root(),
            managed_pseudonym_destinations(
                Input, maps:get(backup_key_file, Settings), Settings
            )
        }
    of
        {{ok, ReleaseRoot}, {ok, ExternalFiles}} ->
            restore(Settings#{
                input => Input,
                key_file => maps:get(backup_key_file, Settings),
                bootstrap_file => maps:get(backup_bootstrap_file, Settings),
                release_root => ReleaseRoot,
                external_files => ExternalFiles
            });
        {{error, _} = Error, _} ->
            Error;
        {_, {error, _} = Error} ->
            Error
    end.

offline_managed_settings() ->
    Required = [
        backup_directory,
        backup_key_file,
        backup_bootstrap_file,
        diameter_file,
        config_state_dir,
        pseudonym_key_file
    ],
    case read_application_settings(Required, #{}) of
        {ok, Settings} ->
            StorePath =
                case application:get_env(opendsc, pseudonym_store_file) of
                    {ok, Path} when is_binary(Path); is_list(Path) ->
                        Path;
                    _ ->
                        filename:join(maps:get(config_state_dir, Settings), "pseudonym-mappings.dets")
                end,
            KeyFiles =
                case application:get_env(opendsc, pseudonym_key_files) of
                    {ok, Files} when is_map(Files) -> #{pseudonym_key_files => Files};
                    _ -> #{}
                end,
            {ok, maps:merge(Settings#{pseudonym_store_file => StorePath}, KeyFiles)};
        {error, _} = Error ->
            Error
    end.

read_application_settings([], Settings) ->
    {ok, Settings};
read_application_settings([Name | Rest], Settings) ->
    case application:get_env(opendsc, Name) of
        {ok, Value} when is_binary(Value); is_list(Value) ->
            read_application_settings(Rest, Settings#{Name => Value});
        _ ->
            {error, backup_not_configured}
    end.

managed_pseudonym_sources(Settings) ->
    StorePath = maps:get(pseudonym_store_file, Settings),
    ActiveKeyId = maps:get(pseudonym_active_key_id, Settings, undefined),
    case
        {regular_source_exists(StorePath), ActiveKeyId}
    of
        {{error, _} = Error, _} ->
            Error;
        {{ok, false}, undefined} ->
            {ok, []};
        {{ok, _}, undefined} ->
            {error, pseudonym_key_id_unavailable};
        {{ok, HasMappings}, KeyId} when is_binary(KeyId) ->
            case managed_key_file_sources(KeyId, Settings) of
                {ok, KeySources} ->
                    case managed_mapping_source(HasMappings, StorePath, KeySources) of
                        {ok, MappingSources} ->
                            {ok, KeySources ++ MappingSources};
                        {error, _} = Error ->
                            Error
                    end;
                {error, _} = Error ->
                    Error
            end;
        _ ->
            {error, invalid_pseudonym_key_settings}
    end.

managed_key_file_sources(ActiveKeyId, Settings) ->
    Configured = maps:get(pseudonym_key_files, Settings, #{}),
    LegacyPath = maps:get(pseudonym_key_file, Settings),
    {KeyFiles, UseLegacyName} =
        case map_size(Configured) of
            0 -> {#{ActiveKeyId => LegacyPath}, true};
            _ -> {Configured, false}
        end,
    case maps:is_key(ActiveKeyId, KeyFiles) of
        false ->
            {error, invalid_pseudonym_key_settings};
        true ->
            maps:fold(
                fun(KeyId, Path, Acc) ->
                    case Acc of
                        {error, _} ->
                            Acc;
                        {ok, Sources} ->
                            case opendsc_pseudonym_keys:validate_key(KeyId, Path) of
                                {ok, _Key} ->
                                    RelativePath =
                                        case UseLegacyName of
                                            true -> <<"external/f14-pseudonym-key.bin">>;
                                            false -> pseudonym_key_relative_path(KeyId)
                                        end,
                                    {ok, [
                                        #{path => Path, relative_path => RelativePath} | Sources
                                    ]};
                                {error, Reason} ->
                                    {error, {pseudonym_key_unavailable, Reason}}
                            end
                    end
                end,
                {ok, []},
                KeyFiles
            )
    end.

managed_mapping_source(false, _StorePath, _KeySources) ->
    {ok, []};
managed_mapping_source(true, StorePath, KeySources) ->
    case validate_pseudonym_source_file(StorePath) of
        ok ->
            case file:read_file(StorePath) of
                {ok, Bytes} ->
                    case validate_pseudonym_dets_keys(Bytes, filename:dirname(StorePath)) of
                        {ok, ReferencedKeys} ->
                            case validate_pseudonym_key_references(
                                KeySources, maps:keys(ReferencedKeys)
                            ) of
                                ok ->
                                    {ok, [
                                        #{
                                            path => StorePath,
                                            relative_path =>
                                                <<"external/f14-pseudonym-mappings.dets">>
                                        }
                                    ]};
                                {error, _} = Error ->
                                    Error
                            end;
                        {error, _} = Error ->
                            Error
                    end;
                {error, Reason} ->
                    {error, {pseudonym_store_read_failed, Reason}}
            end;
        {error, _} = Error ->
            Error
    end.

pseudonym_key_relative_path(KeyId) ->
    <<"external/f14-pseudonym-key-", KeyId/binary, ".bin">>.

-ifdef(TEST).
-doc "Test-build-only: select the mapping and key sources for a managed F14 backup. Introduced in 0.1.0.".
test_managed_pseudonym_sources(Settings) ->
    managed_pseudonym_sources(Settings).
-endif.

managed_pseudonym_destinations(Input, BackupKey, Settings) ->
    case capture_restore_inputs(#{input => Input, key_file => BackupKey}) of
        {ok, Credential, _KeyRecord, ArtifactRecord} ->
            case decrypt_payload(maps:get(bytes, ArtifactRecord), Credential) of
                Plaintext when is_binary(Plaintext) ->
                    case decode_backup_archive(Plaintext) of
                        {ok, Manifest, _Contents} ->
                            map_managed_pseudonym_destinations(
                                maps:get(files, Manifest),
                                Settings,
                                []
                            );
                        {error, _} = Error ->
                            Error
                    end;
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end.

map_managed_pseudonym_destinations([], _Settings, Acc) ->
    {ok, lists:reverse(Acc)};
map_managed_pseudonym_destinations([#{relative_path := Path} | Rest], Settings, Acc) ->
    Destination =
        case Path of
            <<"external/f14-pseudonym-key.bin">> ->
                maps:get(pseudonym_key_file, Settings);
            <<"external/f14-pseudonym-key-", KeyId/binary>> ->
                case binary:split(KeyId, <<".bin">>, [global]) of
                    [Id, <<>>] ->
                        maps:get(Id, maps:get(pseudonym_key_files, Settings, #{}), undefined);
                    _ ->
                        undefined
                end;
            <<"external/f14-pseudonym-mappings.dets">> ->
                maps:get(pseudonym_store_file, Settings);
            <<"external/", _/binary>> ->
                undefined;
            _ ->
                continue
        end,
    case Destination of
        undefined ->
            {error, unsupported_external_backup_file};
        continue ->
            map_managed_pseudonym_destinations(Rest, Settings, Acc);
        DestinationPath ->
            map_managed_pseudonym_destinations(
                Rest,
                Settings,
                [#{relative_path => Path, path => DestinationPath} | Acc]
            )
    end;
map_managed_pseudonym_destinations(_, _Settings, _Acc) ->
    {error, invalid_backup_manifest}.

regular_source_exists(Path) ->
    case file:read_link_info(Path) of
        {error, enoent} ->
            {ok, false};
        {ok, #file_info{type = regular, links = 1}} ->
            {ok, true};
        {ok, _} ->
            {error, invalid_pseudonym_store_file};
        {error, Reason} ->
            {error, {pseudonym_store_stat_failed, Reason}}
    end.

validate_pseudonym_source_file(Path) ->
    case file:read_link_info(Path) of
        {ok, #file_info{type = regular, links = 1, size = Size}} when Size =< ?MIB ->
            case file:read_file(Path) of
                {ok, Bytes} -> validate_pseudonym_dets(Bytes, filename:dirname(Path));
                {error, Reason} -> {error, {pseudonym_store_read_failed, Reason}}
            end;
        {ok, #file_info{type = regular}} ->
            {error, pseudonym_store_too_large};
        {ok, _} ->
            {error, invalid_pseudonym_store_file};
        {error, Reason} ->
            {error, {pseudonym_store_stat_failed, Reason}}
    end.

-doc """
Restore a fully authenticated backup to explicit local destinations while the
configuration manager is stopped. Only validated schema-1 configuration and
consistent retained versions may be restored. Unsupported schemas return
`{error, unsupported_schema_version}` and invalid snapshots return
`{error, invalid_snapshot}` before publication. The operation journals
publication and rolls back before returning any publication failure.
Introduced in 0.1.0.
""".
-spec restore(map()) -> {ok, #{backup_id := binary()}} | {error, term()}.
restore(#{input := _, key_file := _, config_state_dir := _} = Options) ->
    case whereis(opendsc_config) of
        Pid when is_pid(Pid) ->
            {error, node_running};
        undefined ->
            case recover_restore(Options) of
                ok -> restore_stopped_node(Options);
                {error, _} = Error -> Error
            end
    end;
restore(_) ->
    {error, invalid_options}.

management_page_options(Options) ->
    Limit = maps:get(limit, Options, 50),
    Cursor = maps:get(cursor, Options, undefined),
    case is_integer(Limit) andalso Limit >= 1 andalso Limit =< ?MANAGEMENT_PAGE_MAX of
        false ->
            {error, invalid_options};
        true when Cursor =:= undefined ->
            {ok, Limit, undefined};
        true ->
            case valid_management_backup_id(Cursor) of
                true -> {ok, Limit, Cursor};
                false -> {error, invalid_backup_id}
            end
    end.

list_backups(Directory, KeyFile, Limit, Cursor) ->
    case validated_management_directory(Directory) of
        ok ->
            case file:list_dir(Directory) of
                {ok, Entries} when length(Entries) =< ?MAX_MANAGEMENT_BACKUPS ->
                    Ids = lists:sort([
                        BackupId
                     || Entry <- Entries,
                        {ok, BackupId} <- [management_backup_filename(Entry)],
                        Cursor =:= undefined orelse BackupId > Cursor
                    ]),
                    Selected = lists:sublist(Ids, Limit + 1),
                    HasMore = length(Selected) > Limit,
                    PageIds = lists:sublist(Selected, Limit),
                    case management_metadata_page(Directory, KeyFile, PageIds, []) of
                        {ok, Items} ->
                            NextCursor =
                                case {HasMore, Items} of
                                    {true, _} -> maps:get(backup_id, lists:last(Items));
                                    _ -> undefined
                                end,
                            {ok, #{items => Items, next_cursor => NextCursor}};
                        {error, _} = Error ->
                            Error
                    end;
                {ok, _Entries} ->
                    {error, too_many_backups};
                {error, Reason} ->
                    {error, {backup_directory_unavailable, Reason}}
            end;
        {error, _} = Error ->
            Error
    end.

management_metadata_page(_Directory, _KeyFile, [], Items) ->
    {ok, lists:reverse(Items)};
management_metadata_page(Directory, KeyFile, [BackupId | Rest], Items) ->
    case management_metadata(Directory, KeyFile, BackupId) of
        {ok, Metadata} ->
            management_metadata_page(Directory, KeyFile, Rest, [Metadata | Items]);
        {error, _} = Error ->
            Error
    end.

management_metadata(Directory, KeyFile, BackupId) ->
    case validated_management_directory(Directory) of
        ok ->
            Input = filename:join(Directory, binary_to_list(BackupId) ++ ".odsc"),
            case verify(#{input => Input, key_file => KeyFile}) of
                {ok, #{
                    backup_id := BackupId,
                    created_at := CreatedAt,
                    config_generation := Generation
                }} ->
                    {ok, #{
                        backup_id => BackupId,
                        created_at => CreatedAt,
                        configuration_version => Generation,
                        verified => true
                    }};
                {ok, _} ->
                    {error, invalid_backup_artifact};
                {error, {source_stat_failed, enoent}} ->
                    {error, not_found};
                {error, {path_component_unavailable, enoent}} ->
                    {error, not_found};
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end.

with_management_paths(Fun) ->
    case opendsc_config:backup_settings() of
        {ok, #{backup_directory := Directory, backup_key_file := KeyFile}} ->
            Fun(Directory, KeyFile);
        {error, not_ready} ->
            case
                {
                    application:get_env(opendsc, backup_directory),
                    application:get_env(opendsc, backup_key_file)
                }
            of
                {{ok, Directory}, {ok, KeyFile}} -> Fun(Directory, KeyFile);
                _ -> {error, backup_not_configured}
            end
    end.

validated_management_directory(Directory) ->
    case absolute_path(Directory) of
        {ok, Path} ->
            case {no_symlink_components(Path), output_directory_info(Path)} of
                {ok, ok} -> ok;
                {{error, _}, _} -> {error, invalid_backup_directory};
                {_, {error, _}} -> {error, invalid_backup_directory}
            end;
        _ ->
            {error, invalid_backup_directory}
    end.

management_backup_filename(Name) ->
    case filename:extension(Name) of
        ".odsc" ->
            BackupId = list_to_binary(filename:rootname(Name, ".odsc")),
            case valid_management_backup_id(BackupId) of
                true -> {ok, BackupId};
                false -> error
            end;
        _ ->
            error
    end.

valid_management_backup_id(BackupId) when
    is_binary(BackupId), byte_size(BackupId) =:= ?MANAGEMENT_BACKUP_ID_BYTES
->
    lists:all(
        fun(Byte) -> (Byte >= $0 andalso Byte =< $9) orelse (Byte >= $a andalso Byte =< $f) end,
        binary_to_list(BackupId)
    );
valid_management_backup_id(_) ->
    false.

-doc """
Recover or roll back an interrupted restore journal. This is safe to call
before the configuration manager starts; an absent journal is a no-op.
Introduced in 0.1.0.
""".
-spec recover_restore(map()) -> ok | {error, term()}.
recover_restore(#{config_state_dir := StateDir}) ->
    case absolute_path(StateDir) of
        {ok, Directory} ->
            case validate_restore_state_directory(Directory) of
                ok ->
                    Journal = restore_journal_path(Directory),
                    case file:read_link_info(Journal) of
                        {error, enoent} ->
                            ok;
                        {ok, #file_info{
                            type = regular,
                            links = 1,
                            mode = Mode,
                            uid = Uid,
                            size = Size
                        }} when Size =< ?MAX_RESTORE_JOURNAL_BYTES ->
                            case Mode band 8#7777 =:= 8#600 andalso current_uid() =:= {ok, Uid} of
                                true -> recover_restore_journal(Journal, Directory);
                                false -> {error, invalid_restore_journal}
                            end;
                        {ok, _} ->
                            {error, invalid_restore_journal};
                        {error, Reason} ->
                            {error, {restore_journal_stat_failed, Reason}}
                    end;
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end;
recover_restore(_) ->
    {error, invalid_options}.

restore_stopped_node(Options) ->
    case capture_restore_inputs(Options) of
        {ok, Credential, KeyRecord, ArtifactRecord} ->
            Artifact = maps:get(bytes, ArtifactRecord),
            case decrypt_payload(Artifact, Credential) of
                {error, _} = Error ->
                    Error;
                Plaintext when is_binary(Plaintext) ->
                    case decode_backup_archive(Plaintext) of
                        {ok, Manifest, Contents} ->
                            case validate_restore_snapshot(Manifest, Contents) of
                                ok ->
                                    restore_validated(Manifest, Contents, Options, [
                                        KeyRecord, ArtifactRecord
                                    ]);
                                {error, _} = Error ->
                                    Error
                            end;
                        {error, _} = Error ->
                            Error
                    end
            end;
        {error, _} = Error ->
            Error
    end.

restore_validated(Manifest, Contents, Options, Sources) ->
    case restore_destinations(Manifest, Contents, Options) of
        {ok, Files} ->
            case validate_f14_restore_files(Files, maps:get(config_state_dir, Options)) of
                ok ->
                    case verify_sources_unchanged(Sources) of
                        ok ->
                            publish_restore(
                                Files,
                                maps:get(backup_id, Manifest),
                                maps:get(config_state_dir, Options)
                            );
                        {error, _} = Error ->
                            Error
                    end;
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end.

capture_restore_inputs(#{input := Input, key_file := KeyPath}) ->
    case {capture_source(KeyPath, 32), capture_source(Input, ?MAX_ARCHIVE_BYTES)} of
        {{ok, KeyRecord}, {ok, ArtifactRecord}} ->
            case
                valid_key_file(KeyRecord) andalso
                    maps:get(mode, ArtifactRecord) =:= 8#600 andalso
                    current_uid() =:= {ok, maps:get(uid, ArtifactRecord)}
            of
                true ->
                    case validate_archive_size(byte_size(maps:get(bytes, ArtifactRecord))) of
                        ok ->
                            {ok, maps:get(bytes, KeyRecord), KeyRecord, ArtifactRecord};
                        {error, _} = Error ->
                            Error
                    end;
                false ->
                    {error, invalid_key_file}
            end;
        {{error, _} = Error, _} ->
            Error;
        {_, {error, _} = Error} ->
            Error
    end.

decode_backup_archive(Plaintext) ->
    case erl_tar:table({binary, Plaintext}, [verbose]) of
        {ok, Members} when length(Members) =< ?MAX_MEMBERS ->
            case valid_tar_members(Members, #{}) of
                {ok, MemberNames} ->
                    case erl_tar:extract({binary, Plaintext}, [memory]) of
                        {ok, Extracted} ->
                            decode_archive_members(Extracted, MemberNames);
                        {error, _Reason} ->
                            {error, invalid_archive}
                    end;
                {error, _} = Error ->
                    Error
            end;
        {ok, _} ->
            {error, invalid_archive};
        {error, _Reason} ->
            {error, invalid_archive}
    end.

valid_tar_members([], Names) ->
    {ok, Names};
valid_tar_members([{Name, regular, Size, _Mtime, Mode, _Uid, _Gid} | Rest], Names) when
    is_list(Name), is_integer(Size), Size >= 0, is_integer(Mode)
->
    Path = list_to_binary(Name),
    case
        valid_relative_path(Path) andalso (Mode band 8#7000) =:= 0 andalso
            valid_tar_member_size(Path, Size) andalso not maps:is_key(Path, Names)
    of
        true -> valid_tar_members(Rest, Names#{Path => Size});
        false -> {error, invalid_archive}
    end;
valid_tar_members(_, _) ->
    {error, invalid_archive}.

valid_tar_member_size(<<"manifest.json">>, Size) ->
    Size =< ?MAX_MANIFEST_BYTES;
valid_tar_member_size(_Path, Size) ->
    Size =< ?MAX_PLAINTEXT_BYTES.

decode_archive_members(Extracted, MemberNames) ->
    case normalize_archive_members(Extracted, #{}) of
        {ok, Contents} ->
            case maps:find(<<"manifest.json">>, Contents) of
                {ok, ManifestBytes} ->
                    case decode_manifest(ManifestBytes) of
                        {ok, Manifest} ->
                            validate_archive_contents(Manifest, Contents, MemberNames);
                        {error, _} = Error ->
                            Error
                    end;
                error ->
                    {error, invalid_archive}
            end;
        {error, _} = Error ->
            Error
    end.

normalize_archive_members([], Contents) ->
    {ok, Contents};
normalize_archive_members([{Name, Bytes} | Rest], Contents) when
    is_list(Name), is_binary(Bytes)
->
    Path = list_to_binary(Name),
    case valid_relative_path(Path) andalso not maps:is_key(Path, Contents) of
        true -> normalize_archive_members(Rest, Contents#{Path => Bytes});
        false -> {error, invalid_archive}
    end;
normalize_archive_members(_, _) ->
    {error, invalid_archive}.

decode_manifest(Bytes) ->
    try
        validate_decoded_manifest(json:decode(Bytes))
    catch
        error:unexpected_end -> {error, invalid_manifest};
        error:{invalid_byte, _} -> {error, invalid_manifest};
        error:{unexpected_sequence, _} -> {error, invalid_manifest};
        error:invalid_manifest -> {error, invalid_manifest}
    end.

validate_decoded_manifest(#{
    <<"format_version">> := FormatVersion,
    <<"backup_id">> := BackupId,
    <<"created_at">> := CreatedAt,
    <<"release_version">> := ReleaseVersion,
    <<"schema_version">> := SchemaVersion,
    <<"config_generation">> := Generation,
    <<"files">> := Files
}) when is_list(Files) ->
    Manifest = #{
        format_version => FormatVersion,
        backup_id => BackupId,
        created_at => CreatedAt,
        release_version => ReleaseVersion,
        schema_version => SchemaVersion,
        config_generation => Generation,
        files => [decode_manifest_file(File) || File <- Files]
    },
    case validate_manifest(Manifest) of
        ok -> {ok, Manifest};
        {error, invalid_manifest} = Error -> Error
    end;
validate_decoded_manifest(_) ->
    {error, invalid_manifest}.

decode_manifest_file(#{
    <<"relative_path">> := Path,
    <<"mode">> := Mode,
    <<"size">> := Size,
    <<"sha256">> := DigestHex
}) when is_binary(DigestHex), byte_size(DigestHex) =:= 64 ->
    #{
        relative_path => Path,
        mode => Mode,
        size => Size,
        sha256 => decode_manifest_digest(DigestHex)
    };
decode_manifest_file(_) ->
    error(invalid_manifest).

decode_manifest_digest(Digest) ->
    try
        binary:decode_hex(Digest)
    catch
        error:badarg -> error(invalid_manifest)
    end.

validate_archive_contents(Manifest, Contents, MemberNames) ->
    ManifestFiles = maps:get(files, Manifest),
    ManifestPaths = [maps:get(relative_path, File) || File <- ManifestFiles],
    ArchivePaths = lists:sort(maps:keys(Contents) -- [<<"manifest.json">>]),
    ExpectedArchivePaths = lists:sort(ManifestPaths),
    case
        lists:sort(maps:keys(MemberNames)) =:= lists:sort(maps:keys(Contents)) andalso
            ArchivePaths =:= ExpectedArchivePaths
    of
        true ->
            case verify_manifest_contents(ManifestFiles, Contents) of
                ok -> {ok, Manifest, Contents};
                {error, _} = Error -> Error
            end;
        false ->
            {error, invalid_archive}
    end.

verify_manifest_contents([], _Contents) ->
    ok;
verify_manifest_contents([File | Rest], Contents) ->
    Path = maps:get(relative_path, File),
    Bytes = maps:get(Path, Contents),
    case
        byte_size(Bytes) =:= maps:get(size, File) andalso
            crypto:hash(sha256, Bytes) =:= maps:get(sha256, File)
    of
        true -> verify_manifest_contents(Rest, Contents);
        false -> {error, invalid_archive}
    end.

create_from_snapshot(Snapshot, Options) ->
    BackupId = maps:get(
        backup_id,
        Options,
        binary:encode_hex(crypto:strong_rand_bytes(16), lowercase)
    ),
    case valid_management_backup_id(BackupId) of
        false ->
            {error, invalid_options};
        true ->
            create_from_snapshot(Snapshot, Options, BackupId)
    end.

create_from_snapshot(Snapshot, Options, BackupId) ->
    case capture_inputs(Options) of
        {ok, Output, Credential, KeyRecord, Bootstrap, BootstrapRecord, External, ExternalRecords} ->
            case backup_files(Snapshot, Bootstrap, External, BackupId) of
                {ok, Files, Manifest} ->
                    case build_archive(Files, Manifest, Credential) of
                        {ok, Artifact} ->
                            Records = [KeyRecord, BootstrapRecord | ExternalRecords],
                            case verify_sources_unchanged(Records) of
                                ok ->
                                    publish_backup(
                                        Output,
                                        maps:get(release_root, Options),
                                        maps:get(repository_root, Options, undefined),
                                        Artifact,
                                        Manifest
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
        {error, _} = Error ->
            Error
    end.

restore_destinations(Manifest, Contents, Options) ->
    case {absolute_path(maps:get(config_state_dir, Options)), external_destinations(Options)} of
        {{ok, StateDir}, {ok, External}} ->
            RestoreOptions = Options#{config_state_dir => StateDir},
            case validate_restore_state_directory(StateDir) of
                ok ->
                    ManifestFiles = maps:get(files, Manifest),
                    ExpectedExternal = lists:sort([
                        maps:get(relative_path, File)
                     || File <- ManifestFiles,
                        valid_backup_path(maps:get(relative_path, File)) =:= external
                    ]),
                    case lists:sort(maps:keys(External)) =:= ExpectedExternal of
                        false ->
                            {error, invalid_external_file};
                        true ->
                            case
                                map_restore_files(
                                    ManifestFiles, Contents, RestoreOptions, External, []
                                )
                            of
                                {ok, Files} ->
                                    Paths = [maps:get(path, File) || File <- Files],
                                    case length(Paths) =:= length(lists:usort(Paths)) of
                                        true -> {ok, Files};
                                        false -> {error, invalid_restore_destination}
                                    end;
                                {error, _} = Error ->
                                    Error
                            end
                    end;
                {error, _} = Error ->
                    Error
            end;
        {{error, _} = Error, _} ->
            Error;
        {_, {error, _} = Error} ->
            Error
    end.

validate_restore_state_directory(StateDir) ->
    case {absolute_path(StateDir), current_uid()} of
        {{ok, Directory}, {ok, Uid}} ->
            case {no_symlink_components(Directory), file:read_link_info(Directory)} of
                {ok, {ok, #file_info{type = directory, uid = Uid, mode = Mode}}} when
                    Mode band 8#777 =:= 8#700
                ->
                    ok;
                {{error, _} = Error, _} ->
                    Error;
                {_, {error, Reason}} ->
                    {error, {restore_state_unavailable, Reason}};
                _ ->
                    {error, invalid_restore_state_directory}
            end;
        _ ->
            {error, invalid_restore_state_directory}
    end.

external_destinations(Options) ->
    case maps:get(external_files, Options, []) of
        ExternalFiles when is_list(ExternalFiles), length(ExternalFiles) =< 12 ->
            external_destinations(ExternalFiles, #{});
        _ ->
            {error, invalid_external_file}
    end.

external_destinations([], Destinations) ->
    {ok, Destinations};
external_destinations(
    [#{relative_path := RelativePath, path := Path} | Rest],
    Destinations
) when is_binary(RelativePath) ->
    case valid_external_path(RelativePath) andalso not maps:is_key(RelativePath, Destinations) of
        true ->
            case absolute_path(Path) of
                {ok, AbsolutePath} ->
                    external_destinations(
                        Rest, Destinations#{RelativePath => AbsolutePath}
                    );
                {error, _} ->
                    {error, invalid_external_file}
            end;
        false ->
            {error, invalid_external_file}
    end;
external_destinations(_, _) ->
    {error, invalid_external_file}.

map_restore_files([], _Contents, _Options, _External, Files) ->
    {ok, lists:reverse(Files)};
map_restore_files([ManifestFile | Rest], Contents, Options, External, Files) ->
    RelativePath = maps:get(relative_path, ManifestFile),
    case restore_destination(RelativePath, Options, External) of
        {ok, Path} ->
            case safe_audit_sequence_destination(Path, maps:get(config_state_dir, Options)) of
                true ->
                    map_restore_file(ManifestFile, Rest, Contents, Options, External, Files, Path);
                false ->
                    {error, invalid_restore_destination}
            end;
        {error, _} = Error ->
            Error
    end.

map_restore_file(ManifestFile, Rest, Contents, Options, External, Files, Path) ->
    RelativePath = maps:get(relative_path, ManifestFile),
    case validate_restore_destination(Path) of
        {ok, _HadPrior} ->
            File = #{
                relative_path => RelativePath,
                path => Path,
                bytes => maps:get(RelativePath, Contents),
                mode => maps:get(mode, ManifestFile)
            },
            map_restore_files(Rest, Contents, Options, External, [File | Files]);
        {error, _} = Error ->
            Error
    end.

safe_audit_sequence_destination(Path, StateDir) ->
    case filename:basename(Path) of
        "audit-sequence.json" ->
            case {file:read_file_info(filename:dirname(Path)), file:read_file_info(StateDir)} of
                {
                    {ok, #file_info{type = directory} = Parent},
                    {ok, #file_info{type = directory} = State}
                } ->
                    {
                        Parent#file_info.major_device,
                        Parent#file_info.minor_device,
                        Parent#file_info.inode
                    } =/=
                        {
                            State#file_info.major_device,
                            State#file_info.minor_device,
                            State#file_info.inode
                        };
                _ ->
                    false
            end;
        _ ->
            true
    end.

restore_destination(<<"bootstrap/sys.config">>, #{bootstrap_file := Path}, _External) ->
    absolute_path(Path);
restore_destination(<<"config/peers.json">>, #{diameter_file := Path}, _External) ->
    absolute_path(Path);
restore_destination(
    <<"config/last-known-good.json">>,
    #{config_state_dir := StateDir},
    _External
) ->
    absolute_path(filename:join(StateDir, "last-known-good.json"));
restore_destination(
    <<"config/history/", HistoryName/binary>>,
    #{config_state_dir := StateDir},
    _External
) ->
    absolute_path(
        filename:join([StateDir, "versions", binary_to_list(HistoryName)])
    );
restore_destination(<<"external/", _/binary>> = RelativePath, _Options, External) ->
    case maps:find(RelativePath, External) of
        {ok, Path} -> {ok, Path};
        error -> {error, missing_restore_destination}
    end;
restore_destination(_, _, _) ->
    {error, invalid_manifest}.

validate_restore_destination(Path) ->
    Parent = filename:dirname(Path),
    case restore_parent_is_safe(Parent) of
        true ->
            case file:read_link_info(Path) of
                {error, enoent} ->
                    {ok, false};
                {ok, #file_info{type = regular, links = 1, mode = Mode}} ->
                    case Mode band 8#7000 of
                        0 -> {ok, true};
                        _ -> {error, invalid_restore_destination}
                    end;
                {ok, _} ->
                    {error, invalid_restore_destination};
                {error, Reason} ->
                    {error, {restore_destination_stat_failed, Reason}}
            end;
        false ->
            {error, invalid_restore_destination}
    end.

restore_parent_is_safe(Parent) ->
    case {no_symlink_components(Parent), file:read_link_info(Parent), current_uid()} of
        {
            ok,
            {ok, #file_info{type = directory, uid = Uid, mode = ParentMode}},
            {ok, Uid}
        } when
            ParentMode band 8#022 =:= 0
        ->
            true;
        _ ->
            false
    end.

publish_restore(Files, BackupId, StateDir) ->
    RestoreId = random_suffix(),
    case stage_restore_files(Files, RestoreId, 1, []) of
        {ok, Entries} ->
            Journal = #{
                restore_id => list_to_binary(RestoreId), phase => staged, entries => Entries
            },
            case write_restore_journal(StateDir, Journal) of
                ok ->
                    publish_restore_journal(StateDir, Journal, BackupId);
                {error, _} = Error ->
                    Cleanup = cleanup_restore_stages(Entries),
                    combine_restore_error(Error, Cleanup)
            end;
        {error, Reason, Entries} ->
            Cleanup = cleanup_restore_stages(Entries),
            combine_restore_error({error, Reason}, Cleanup)
    end.

stage_restore_files([], _RestoreId, _Index, Entries) ->
    {ok, lists:reverse(Entries)};
stage_restore_files([File | Rest], RestoreId, Index, Entries) ->
    Path = maps:get(path, File),
    StageDirectory = filename:join(
        filename:dirname(Path),
        ".opendsc-restore-" ++ RestoreId ++ "-" ++ integer_to_list(Index)
    ),
    case restore_prior_snapshot(File) of
        {ok, Prior} ->
            HadPrior = maps:get(had_prior, Prior),
            case file:make_dir(StageDirectory) of
                ok ->
                    case file:change_mode(StageDirectory, 8#700) of
                        ok ->
                            Entry = #{
                                relative_path => maps:get(relative_path, File),
                                destination => Path,
                                stage_directory => StageDirectory,
                                staged => filename:join(StageDirectory, "new"),
                                prior => filename:join(StageDirectory, "prior"),
                                displaced => filename:join(StageDirectory, "displaced"),
                                rollback => filename:join(StageDirectory, "rollback"),
                                had_prior => HadPrior,
                                mode => maps:get(mode, File),
                                expected_size => byte_size(maps:get(bytes, File)),
                                expected_hash => crypto:hash(sha256, maps:get(bytes, File)),
                                prior_identity => maps:get(identity, Prior, missing),
                                prior_mode => maps:get(mode, Prior, 0),
                                prior_size => maps:get(size, Prior, 0),
                                prior_hash => maps:get(hash, Prior, <<>>)
                            },
                            case
                                {
                                    sync_directory(filename:dirname(StageDirectory)),
                                    sync_directory(StageDirectory)
                                }
                            of
                                {ok, ok} ->
                                    case
                                        write_restore_stage(
                                            maps:get(staged, Entry),
                                            maps:get(bytes, File),
                                            maps:get(mode, File)
                                        )
                                    of
                                        ok ->
                                            case stage_prior_file(Entry, Prior) of
                                                ok ->
                                                    stage_restore_files(
                                                        Rest,
                                                        RestoreId,
                                                        Index + 1,
                                                        [Entry | Entries]
                                                    );
                                                {error, Reason} ->
                                                    {error, Reason, [Entry | Entries]}
                                            end;
                                        {error, Reason} ->
                                            {error, Reason, [Entry | Entries]}
                                    end;
                                {{error, _} = Error, _} ->
                                    {error, Error, [Entry | Entries]};
                                {_, {error, _} = Error} ->
                                    {error, Error, [Entry | Entries]}
                            end;
                        {error, Reason} ->
                            _ = file:del_dir(StageDirectory),
                            {error, {restore_stage_permissions_failed, Reason}, Entries}
                    end;
                {error, Reason} ->
                    {error, {restore_stage_directory_failed, Reason}, Entries}
            end;
        {error, _} = Error ->
            {error, Error, Entries}
    end.

restore_prior_snapshot(File) ->
    Path = maps:get(path, File),
    case validate_restore_destination(Path) of
        {ok, false} ->
            {ok, #{had_prior => false}};
        {ok, true} ->
            Kind = valid_backup_path(maps:get(relative_path, File)),
            Maximum = maps:get(Kind, maps:get(source_bytes, limits())),
            case capture_source(Path, Maximum) of
                {ok, Record} ->
                    {ok, #{
                        had_prior => true,
                        identity => maps:get(identity, Record),
                        bytes => maps:get(bytes, Record),
                        mode => maps:get(mode, Record),
                        size => byte_size(maps:get(bytes, Record)),
                        hash => crypto:hash(sha256, maps:get(bytes, Record))
                    }};
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end.

stage_prior_file(#{had_prior := false}, _Prior) ->
    ok;
stage_prior_file(Entry, Prior) ->
    write_restore_stage(
        maps:get(prior, Entry),
        maps:get(bytes, Prior),
        8#600
    ).

write_restore_stage(Path, Bytes, Mode) ->
    case file:open(Path, [write, raw, binary, exclusive]) of
        {ok, Handle} ->
            Result =
                try
                    case file:change_mode(Path, Mode) of
                        ok ->
                            case file:write(Handle, Bytes) of
                                ok -> file:sync(Handle);
                                {error, Reason} -> {error, {restore_stage_write_failed, Reason}}
                            end;
                        {error, Reason} ->
                            {error, {restore_stage_permissions_failed, Reason}}
                    end
                after
                    ok = file:close(Handle)
                end,
            case Result of
                ok -> sync_directory(filename:dirname(Path));
                {error, _} = Error -> Error
            end;
        {error, Reason} ->
            {error, {restore_stage_open_failed, Reason}}
    end.

publish_restore_journal(StateDir, Journal, BackupId) ->
    Publishing = Journal#{phase => publishing},
    case write_restore_journal(StateDir, Publishing) of
        ok ->
            case publish_restore_entries(maps:get(entries, Publishing)) of
                ok ->
                    case verify_restored_files(maps:get(entries, Publishing)) of
                        ok ->
                            Committed = Publishing#{phase => committed},
                            case write_restore_journal(StateDir, Committed) of
                                ok ->
                                    case cleanup_restore_transaction(StateDir, Committed) of
                                        ok ->
                                            ok = opendsc_log:emit(
                                                <<"node.restore_completed">>,
                                                #{phase => restore, outcome => committed}
                                            ),
                                            {ok, #{backup_id => BackupId}};
                                        {error, _} = Error ->
                                            Error
                                    end;
                                {error, _} = Error ->
                                    recover_after_restore_failure(StateDir, Publishing, Error)
                            end;
                        {error, _} = Error ->
                            recover_after_restore_failure(StateDir, Publishing, Error)
                    end;
                {error, _} = Error ->
                    recover_after_restore_failure(StateDir, Publishing, Error)
            end;
        {error, _} = Error ->
            Cleanup = cleanup_restore_stages(maps:get(entries, Journal)),
            combine_restore_error(Error, Cleanup)
    end.

publish_restore_entries([]) ->
    ok;
publish_restore_entries([Entry | Rest]) ->
    Destination = maps:get(destination, Entry),
    Staged = maps:get(staged, Entry),
    MovePrior = move_prior_destination(Entry),
    case MovePrior of
        ok ->
            case file:make_link(Staged, Destination) of
                ok ->
                    case
                        {
                            sync_directory(maps:get(stage_directory, Entry)),
                            sync_directory(filename:dirname(Destination)),
                            test_io(restore_after_publish, Destination)
                        }
                    of
                        {ok, ok, continue} ->
                            publish_restore_entries(Rest);
                        {{error, _} = SyncError, _, _} ->
                            SyncError;
                        {_, {error, _} = DirectoryError, _} ->
                            DirectoryError
                            ?RESTORE_TEST_IO_ERROR
                    end;
                {error, Reason} ->
                    {error, {restore_publish_failed, Reason}}
            end;
        {error, Reason} ->
            {error, {restore_prior_move_failed, Reason}}
    end.

move_prior_destination(#{had_prior := false, destination := Destination}) ->
    case file:read_link_info(Destination) of
        {error, enoent} -> ok;
        {error, Reason} -> {error, {restore_destination_stat_failed, Reason}};
        {ok, _} -> {error, restore_destination_changed}
    end;
move_prior_destination(Entry) ->
    case restore_prior_identity_matches(Entry) of
        true ->
            case file:rename(maps:get(destination, Entry), maps:get(displaced, Entry)) of
                ok -> sync_directory(maps:get(stage_directory, Entry));
                {error, Reason} -> {error, {restore_prior_move_failed, Reason}}
            end;
        false ->
            {error, restore_destination_changed}
    end.

restore_prior_identity_matches(Entry) ->
    Kind = valid_backup_path(maps:get(relative_path, Entry)),
    Maximum = maps:get(Kind, maps:get(source_bytes, limits())),
    case capture_source(maps:get(destination, Entry), Maximum) of
        {ok, Current} ->
            maps:get(identity, Current) =:= maps:get(prior_identity, Entry);
        {error, _} ->
            false
    end.

verify_restored_files([]) ->
    ok;
verify_restored_files([Entry | Rest]) ->
    Path = maps:get(destination, Entry),
    ExpectedMode = maps:get(mode, Entry),
    case {file:read_link_info(Path), file:read_file(Path), current_uid()} of
        {
            {ok, #file_info{type = regular, links = 2, uid = Uid, mode = Mode}},
            {ok, Bytes},
            {ok, Uid}
        } when
            Mode band 8#777 =:= ExpectedMode
        ->
            case
                byte_size(Bytes) =:= maps:get(expected_size, Entry) andalso
                    crypto:hash(sha256, Bytes) =:= maps:get(expected_hash, Entry)
            of
                true -> verify_restored_files(Rest);
                false -> {error, {restore_verification_failed, Path}}
            end;
        {{error, Reason}, _, _} ->
            {error, {restore_verification_failed, Reason}};
        {_, {error, Reason}, _} ->
            {error, {restore_verification_failed, Reason}};
        _ ->
            {error, {restore_verification_failed, Path}}
    end.

recover_after_restore_failure(StateDir, Journal, Cause) ->
    case rollback_restore(StateDir, Journal) of
        ok -> Cause;
        {error, Reason} -> {error, {restore_rollback_failed, Cause, Reason}}
    end.

rollback_restore(StateDir, Journal) ->
    case rollback_restore_entries(lists:reverse(maps:get(entries, Journal))) of
        ok ->
            RolledBack = Journal#{phase => rolled_back},
            case write_restore_journal(StateDir, RolledBack) of
                ok -> cleanup_restore_transaction(StateDir, RolledBack);
                {error, _} = Error -> Error
            end;
        {error, _} = Error ->
            Error
    end.

rollback_restore_entries([]) ->
    ok;
rollback_restore_entries([Entry | Rest]) ->
    Prior = maps:get(prior, Entry),
    HadPrior = maps:get(had_prior, Entry),
    case {HadPrior, file:read_link_info(Prior)} of
        {true, {ok, #file_info{type = regular, mode = Mode, links = 1}}} when
            Mode band 8#777 =:= 8#600
        ->
            case restore_prior_copy(Entry) of
                ok -> rollback_restore_entries(Rest);
                {error, _} = Error -> Error
            end;
        {true, {error, enoent}} ->
            {error, restore_prior_file_missing};
        {false, _} ->
            case rollback_new_destination(Entry) of
                ok -> rollback_restore_entries(Rest);
                {error, _} = Error -> Error
            end;
        {_, {error, Reason}} ->
            {error, {restore_rollback_failed, Reason}};
        _ ->
            {error, invalid_restore_journal}
    end.

restore_prior_copy(Entry) ->
    Prior = maps:get(prior, Entry),
    Rollback = maps:get(rollback, Entry),
    Destination = maps:get(destination, Entry),
    ExpectedSize = maps:get(prior_size, Entry),
    case file:read_file(Prior) of
        {ok, Bytes} when byte_size(Bytes) =:= ExpectedSize ->
            case crypto:hash(sha256, Bytes) =:= maps:get(prior_hash, Entry) of
                true ->
                    case delete_if_present(Rollback) of
                        ok ->
                            case
                                write_restore_stage(Rollback, Bytes, maps:get(prior_mode, Entry))
                            of
                                ok ->
                                    case file:rename(Rollback, Destination) of
                                        ok ->
                                            sync_restore_rename(Entry);
                                        {error, Reason} ->
                                            {error, {restore_rollback_failed, Reason}}
                                    end;
                                {error, _} = Error ->
                                    Error
                            end;
                        {error, Reason} ->
                            {error, {restore_rollback_failed, Reason}}
                    end;
                false ->
                    {error, restore_prior_file_corrupt}
            end;
        {ok, _} ->
            {error, restore_prior_file_corrupt};
        {error, Reason} ->
            {error, {restore_rollback_failed, Reason}}
    end.

rollback_new_destination(Entry) ->
    Staged = maps:get(staged, Entry),
    Destination = maps:get(destination, Entry),
    case {file:read_link_info(Staged), file:read_link_info(Destination)} of
        {
            {ok, #file_info{type = regular} = StagedInfo},
            {ok, #file_info{type = regular} = DestInfo}
        } ->
            case same_file_identity(StagedInfo, DestInfo) of
                true ->
                    case file:delete(Destination) of
                        ok -> sync_directory(filename:dirname(Destination));
                        {error, Reason} -> {error, {restore_rollback_failed, Reason}}
                    end;
                false ->
                    {error, restore_destination_changed}
            end;
        {{ok, #file_info{type = regular}}, {error, enoent}} ->
            ok;
        {{error, enoent}, _} ->
            {error, restore_stage_missing};
        {_, {error, enoent}} ->
            {error, restore_stage_missing};
        _ ->
            {error, invalid_restore_journal}
    end.

same_file_identity(Left, Right) ->
    file_identity(Left) =:= file_identity(Right).

sync_restore_rename(Entry) ->
    case
        {
            sync_directory(maps:get(stage_directory, Entry)),
            sync_directory(filename:dirname(maps:get(destination, Entry)))
        }
    of
        {ok, ok} -> ok;
        {{error, _} = Error, _} -> Error;
        {_, {error, _} = Error} -> Error
    end.

cleanup_restore_transaction(StateDir, Journal) ->
    case cleanup_restore_stages(maps:get(entries, Journal)) of
        ok ->
            JournalPath = restore_journal_path(StateDir),
            case file:delete(JournalPath) of
                ok -> sync_directory(StateDir);
                {error, enoent} -> ok;
                {error, Reason} -> {error, {restore_journal_cleanup_failed, Reason}}
            end;
        {error, _} = Error ->
            Error
    end.

cleanup_restore_stages([]) ->
    ok;
cleanup_restore_stages([Entry | Rest]) ->
    StageDirectory = maps:get(stage_directory, Entry),
    case safe_restore_stage_directory(StageDirectory, staged) of
        true -> cleanup_restore_stage_entry(Entry, Rest);
        false -> {error, invalid_restore_stage_directory}
    end.

cleanup_restore_stage_entry(Entry, Rest) ->
    StageDirectory = maps:get(stage_directory, Entry),
    Paths = [
        maps:get(staged, Entry),
        maps:get(prior, Entry),
        maps:get(displaced, Entry),
        maps:get(rollback, Entry)
    ],
    case cleanup_restore_stage_files(Paths) of
        ok ->
            case file:del_dir(StageDirectory) of
                ok ->
                    case sync_directory(filename:dirname(StageDirectory)) of
                        ok -> cleanup_restore_stages(Rest);
                        {error, _} = Error -> Error
                    end;
                {error, enoent} ->
                    cleanup_restore_stages(Rest);
                {error, Reason} ->
                    {error, {restore_stage_cleanup_failed, Reason}}
            end;
        {error, Reason} ->
            {error, {restore_stage_cleanup_failed, Reason}}
    end.

cleanup_restore_stage_files([]) ->
    ok;
cleanup_restore_stage_files([Path | Rest]) ->
    case delete_if_present(Path) of
        ok -> cleanup_restore_stage_files(Rest);
        {error, _} = Error -> Error
    end.

combine_restore_error({error, _} = Cause, ok) ->
    Cause;
combine_restore_error({error, _} = Cause, {error, Reason}) ->
    {error, {restore_cleanup_failed, Cause, Reason}}.

restore_journal_path(StateDir) ->
    filename:join(StateDir, ".restore-journal.json").

write_restore_journal(StateDir, Journal) ->
    Path = restore_journal_path(StateDir),
    Temporary = Path ++ ".tmp-" ++ random_suffix(),
    Bytes = encode_restore_journal(Journal),
    case write_temporary(Temporary, Bytes) of
        ok ->
            case file:rename(Temporary, Path) of
                ok ->
                    sync_directory(StateDir);
                {error, Reason} ->
                    _ = delete_if_present(Temporary),
                    {error, {restore_journal_write_failed, Reason}}
            end;
        {error, _} = Error ->
            Error
    end.

encode_restore_journal(Journal) ->
    iolist_to_binary(
        json:encode(#{
            <<"version">> => 1,
            <<"restore_id">> => maps:get(restore_id, Journal),
            <<"phase">> => atom_to_binary(maps:get(phase, Journal)),
            <<"entries">> => [
                #{
                    <<"destination">> => base64:encode(
                        list_to_binary(maps:get(destination, Entry))
                    ),
                    <<"stage_directory">> => base64:encode(
                        list_to_binary(maps:get(stage_directory, Entry))
                    ),
                    <<"staged">> => base64:encode(list_to_binary(maps:get(staged, Entry))),
                    <<"prior">> => base64:encode(list_to_binary(maps:get(prior, Entry))),
                    <<"displaced">> => base64:encode(list_to_binary(maps:get(displaced, Entry))),
                    <<"rollback">> => base64:encode(list_to_binary(maps:get(rollback, Entry))),
                    <<"relative_path">> => maps:get(relative_path, Entry),
                    <<"had_prior">> => maps:get(had_prior, Entry),
                    <<"mode">> => maps:get(mode, Entry),
                    <<"prior_mode">> => maps:get(prior_mode, Entry),
                    <<"prior_size">> => maps:get(prior_size, Entry),
                    <<"prior_sha256">> =>
                        binary:encode_hex(maps:get(prior_hash, Entry), lowercase)
                }
             || Entry <- maps:get(entries, Journal)
            ]
        })
    ).

recover_restore_journal(JournalPath, StateDir) ->
    case file:read_file(JournalPath) of
        {ok, Bytes} ->
            case decode_restore_journal(Bytes, StateDir) of
                {ok, #{phase := staged} = Journal} ->
                    cleanup_restore_transaction(StateDir, Journal);
                {ok, #{phase := publishing} = Journal} ->
                    rollback_restore(StateDir, Journal);
                {ok, #{phase := committed} = Journal} ->
                    cleanup_restore_transaction(StateDir, Journal);
                {ok, #{phase := rolled_back} = Journal} ->
                    cleanup_restore_transaction(StateDir, Journal);
                {error, _} = Error ->
                    Error
            end;
        {error, Reason} ->
            {error, {restore_journal_read_failed, Reason}}
    end.

decode_restore_journal(Bytes, StateDir) ->
    try json:decode(Bytes) of
        #{
            <<"version">> := 1,
            <<"restore_id">> := RestoreId,
            <<"phase">> := PhaseText,
            <<"entries">> := EncodedEntries
        } when is_binary(RestoreId), is_list(EncodedEntries) ->
            Phase =
                case PhaseText of
                    <<"staged">> -> staged;
                    <<"publishing">> -> publishing;
                    <<"committed">> -> committed;
                    <<"rolled_back">> -> rolled_back;
                    _ -> invalid
                end,
            Entries = [decode_restore_journal_entry(Entry) || Entry <- EncodedEntries],
            Journal = #{restore_id => RestoreId, phase => Phase, entries => Entries},
            case valid_restore_journal(Journal, StateDir) of
                true -> {ok, Journal};
                false -> {error, invalid_restore_journal}
            end;
        _ ->
            {error, invalid_restore_journal}
    catch
        error:_ -> {error, invalid_restore_journal}
    end.

decode_restore_journal_entry(#{
    <<"destination">> := Destination,
    <<"stage_directory">> := StageDirectory,
    <<"staged">> := Staged,
    <<"prior">> := Prior,
    <<"displaced">> := Displaced,
    <<"rollback">> := Rollback,
    <<"relative_path">> := RelativePath,
    <<"had_prior">> := HadPrior,
    <<"mode">> := Mode,
    <<"prior_mode">> := PriorMode,
    <<"prior_size">> := PriorSize,
    <<"prior_sha256">> := PriorDigestHex
}) when
    is_binary(Destination),
    is_binary(StageDirectory),
    is_binary(Staged),
    is_binary(Prior),
    is_binary(Displaced),
    is_binary(Rollback),
    is_binary(RelativePath),
    is_binary(PriorDigestHex)
->
    #{
        destination => binary_to_list(base64:decode(Destination)),
        stage_directory => binary_to_list(base64:decode(StageDirectory)),
        staged => binary_to_list(base64:decode(Staged)),
        prior => binary_to_list(base64:decode(Prior)),
        displaced => binary_to_list(base64:decode(Displaced)),
        rollback => binary_to_list(base64:decode(Rollback)),
        relative_path => RelativePath,
        had_prior => HadPrior,
        mode => Mode,
        prior_mode => PriorMode,
        prior_size => PriorSize,
        prior_hash => binary:decode_hex(PriorDigestHex)
    };
decode_restore_journal_entry(_) ->
    error(invalid_restore_journal).

valid_restore_journal(
    #{restore_id := RestoreId, phase := Phase, entries := Entries},
    StateDir
) when
    is_binary(RestoreId),
    is_list(Entries),
    length(Entries) > 0,
    length(Entries) =< ?MAX_SOURCE_MEMBERS
->
    validate_restore_state_directory(StateDir) =:= ok andalso
        valid_token(RestoreId, 64) andalso
        lists:member(Phase, [staged, publishing, committed, rolled_back]) andalso
        valid_restore_journal_entries(Entries, RestoreId, Phase, StateDir, 1, #{});
valid_restore_journal(_, _) ->
    false.

valid_restore_journal_entries([], _RestoreId, _Phase, _StateDir, _Index, _Seen) ->
    true;
valid_restore_journal_entries([Entry | Rest], RestoreId, Phase, StateDir, Index, Seen) ->
    Destination = maps:get(destination, Entry),
    StageDirectory = maps:get(stage_directory, Entry),
    Staged = maps:get(staged, Entry),
    Prior = maps:get(prior, Entry),
    Displaced = maps:get(displaced, Entry),
    Rollback = maps:get(rollback, Entry),
    RelativePath = maps:get(relative_path, Entry),
    ExpectedStage = filename:join(
        filename:dirname(Destination),
        ".opendsc-restore-" ++ binary_to_list(RestoreId) ++ "-" ++ integer_to_list(Index)
    ),
    Kind = valid_backup_path(RelativePath),
    PriorValid =
        case {maps:get(had_prior, Entry), Kind} of
            {true, SourceKind} when SourceKind =/= error ->
                valid_mode(maps:get(prior_mode, Entry)) andalso
                    is_integer(maps:get(prior_size, Entry)) andalso
                    maps:get(prior_size, Entry) >= 0 andalso
                    maps:get(prior_size, Entry) =<
                        maps:get(
                            SourceKind, maps:get(source_bytes, limits())
                        ) andalso byte_size(maps:get(prior_hash, Entry)) =:= 32;
            {false, _} ->
                maps:get(prior_mode, Entry) =:= 0 andalso
                    maps:get(prior_size, Entry) =:= 0 andalso
                    maps:get(prior_hash, Entry) =:= <<>>;
            _ ->
                false
        end,
    case
        PriorValid andalso valid_mode(maps:get(mode, Entry)) andalso
            filename:pathtype(Destination) =:= absolute andalso
            StageDirectory =:= ExpectedStage andalso
            Staged =:= filename:join(StageDirectory, "new") andalso
            Prior =:= filename:join(StageDirectory, "prior") andalso
            Displaced =:= filename:join(StageDirectory, "displaced") andalso
            Rollback =:= filename:join(StageDirectory, "rollback") andalso
            not maps:is_key(Destination, Seen) andalso
            safe_audit_sequence_destination(Destination, StateDir) andalso
            restore_journal_destination_is_safe(Entry) andalso
            safe_restore_stage_directory(StageDirectory, Phase)
    of
        true ->
            valid_restore_journal_entries(
                Rest, RestoreId, Phase, StateDir, Index + 1, Seen#{Destination => true}
            );
        false ->
            false
    end.

safe_restore_stage_directory(StageDirectory, Phase) ->
    case file:read_link_info(StageDirectory) of
        {ok, #file_info{type = directory, uid = Uid, mode = Mode}} ->
            Mode band 8#777 =:= 8#700 andalso current_uid() =:= {ok, Uid};
        {error, enoent} ->
            Phase =/= publishing;
        _ ->
            false
    end.

restore_journal_destination_is_safe(Entry) ->
    Destination = maps:get(destination, Entry),
    Staged = maps:get(staged, Entry),
    case restore_parent_is_safe(filename:dirname(Destination)) of
        false ->
            false;
        true ->
            case {file:read_link_info(Destination), file:read_link_info(Staged)} of
                {{error, enoent}, _} ->
                    true;
                {
                    {ok, #file_info{type = regular, links = 1, mode = Mode}},
                    _
                } ->
                    (Mode band 8#7000) =:= 0;
                {
                    {ok, #file_info{type = regular, links = 2} = DestinationInfo},
                    {ok, #file_info{type = regular, links = 2} = StagedInfo}
                } ->
                    same_file_identity(DestinationInfo, StagedInfo);
                _ ->
                    false
            end
    end.

backup_files(
    #{
        generation := Generation,
        primary := PrimaryBytes,
        history := HistoryBytes,
        last_known_good := LkgBytes
    },
    Bootstrap,
    External,
    BackupId
) when is_integer(Generation), Generation > 0 ->
    case
        {
            decode_document(PrimaryBytes),
            decode_document(LkgBytes),
            decode_history(HistoryBytes)
        }
    of
        {{ok, Primary}, {ok, LastKnownGood}, {ok, History}} ->
            case valid_snapshot(Generation, Primary, LastKnownGood, History) of
                {ok, SchemaVersion} ->
                    ConfigFiles = [
                        source_file(operational, <<"config/peers.json">>, PrimaryBytes, 8#600),
                        source_file(
                            last_known_good, <<"config/last-known-good.json">>, LkgBytes, 8#600
                        )
                    ],
                    Files = [Bootstrap | ConfigFiles] ++ History ++ External,
                    SourceSizes = [
                        {maps:get(kind, File), byte_size(maps:get(bytes, File))}
                     || File <- Files
                    ],
                    case
                        {validate_sources(SourceSizes), validate_member_count(length(Files) + 1)}
                    of
                        {ok, ok} -> create_manifest(Generation, SchemaVersion, Files, BackupId);
                        {{error, _} = Error, _} -> Error;
                        {_, {error, _} = Error} -> Error
                    end;
                {error, _} = Error ->
                    Error
            end;
        _ ->
            {error, invalid_snapshot}
    end.

decode_document(Bytes) when is_binary(Bytes) ->
    try json:decode(Bytes) of
        Document when is_map(Document) -> {ok, Document};
        _ -> {error, invalid_snapshot}
    catch
        error:_ -> {error, invalid_snapshot}
    end.

decode_history(History) when is_list(History), length(History) =< 10 ->
    decode_history(History, []);
decode_history(_) ->
    {error, invalid_snapshot}.

decode_history([], Files) ->
    {ok, lists:reverse(Files)};
decode_history([Bytes | Rest], Files) when is_binary(Bytes) ->
    case decode_document(Bytes) of
        {ok, #{<<"version">> := Version}} when is_integer(Version), Version > 0 ->
            Path = <<"config/history/", (integer_to_binary(Version))/binary, ".json">>,
            decode_history(
                Rest,
                [(source_file(version, Path, Bytes, 8#600))#{version => Version} | Files]
            );
        _ ->
            {error, invalid_snapshot}
    end.

validate_restore_snapshot(#{schema_version := Schema}, _) when Schema =/= 1 ->
    {error, unsupported_schema_version};
validate_restore_snapshot(#{config_generation := Generation, files := Files}, Contents) ->
    PrimaryBytes = maps:get(<<"config/peers.json">>, Contents),
    LkgBytes = maps:get(<<"config/last-known-good.json">>, Contents),
    HistoryPaths = [
        Path
     || #{relative_path := Path} <- Files, valid_backup_path(Path) =:= version
    ],
    HistoryBytes = [maps:get(Path, Contents) || Path <- HistoryPaths],
    case {decode_document(PrimaryBytes), decode_document(LkgBytes), decode_history(HistoryBytes)} of
        {{ok, Primary}, {ok, Lkg}, {ok, History}} ->
            case
                valid_snapshot(Generation, Primary, Lkg, History) =:= {ok, 1} andalso
                    lists:sort(HistoryPaths) =:=
                        lists:sort([maps:get(relative_path, File) || File <- History]) andalso
                    valid_restored_documents(Primary, Lkg, History)
            of
                true -> validate_managed_pseudonym_files(Files, Contents);
                false -> {error, invalid_snapshot}
            end;
        _ ->
            {error, invalid_snapshot}
    end.

validate_managed_pseudonym_files(Files, Contents) ->
    F14Files = [
        File
     || #{relative_path := <<"external/f14-", _/binary>>} = File <- Files
    ],
    KeyFiles = [
        File
     || #{relative_path := Path} = File <- F14Files,
        is_pseudonym_key_member_path(Path)
    ],
    MappingFiles = [
        File
     || #{relative_path := <<"external/f14-pseudonym-mappings.dets">>} = File <- F14Files
    ],
    KnownFiles = length(KeyFiles) + length(MappingFiles),
    case {KnownFiles =:= length(F14Files), KeyFiles, MappingFiles} of
        {false, _, _} ->
            {error, invalid_pseudonym_backup};
        {true, [], []} ->
            ok;
        {true, [_ | _] = KeyMembers, []} ->
            validate_pseudonym_key_members(KeyMembers, Contents);
        {true, [_ | _] = KeyMembers, [MappingFile]} ->
            case
                {
                    validate_pseudonym_key_members(KeyMembers, Contents),
                    validate_pseudonym_mapping_member(MappingFile, Contents)
                }
            of
                {ok, ok} -> ok;
                _ -> {error, invalid_pseudonym_backup}
            end;
        _ ->
            {error, invalid_pseudonym_backup}
    end.

is_pseudonym_key_member_path(<<"external/f14-pseudonym-key.bin">>) ->
    true;
is_pseudonym_key_member_path(<<"external/f14-pseudonym-key-", KeyIdAndExt/binary>>) ->
    case binary:split(KeyIdAndExt, <<".bin">>, [global]) of
        [KeyId, <<>>] -> valid_backup_key_id(KeyId);
        _ -> false
    end;
is_pseudonym_key_member_path(_) ->
    false.

valid_backup_key_id(KeyId) when is_binary(KeyId), byte_size(KeyId) > 0, byte_size(KeyId) =< 63 ->
    re:run(KeyId, <<"^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$">>, [{capture, none}]) =:= match;
valid_backup_key_id(_) ->
    false.

validate_pseudonym_key_members([], _Contents) ->
    ok;
validate_pseudonym_key_members([KeyFile | Rest], Contents) ->
    case validate_pseudonym_key_member(KeyFile, Contents) of
        ok -> validate_pseudonym_key_members(Rest, Contents);
        {error, _} = Error -> Error
    end.

validate_pseudonym_key_member(
    #{relative_path := Path, mode := 8#600},
    Contents
) ->
    case maps:get(Path, Contents, undefined) of
        <<_Key:32/binary>> -> ok;
        _ -> {error, invalid_pseudonym_key_backup}
    end;
validate_pseudonym_key_member(_, _) ->
    {error, invalid_pseudonym_key_backup}.

validate_pseudonym_mapping_member(
    #{relative_path := Path, mode := 8#600},
    Contents
) ->
    case maps:get(Path, Contents, undefined) of
        Bytes when is_binary(Bytes), byte_size(Bytes) > 0 ->
            ok;
        _ ->
            {error, invalid_pseudonym_mapping_backup}
    end;
validate_pseudonym_mapping_member(_, _) ->
    {error, invalid_pseudonym_mapping_backup}.

validate_f14_restore_files(Files, StateDir) ->
    case
        [
            File
         || #{relative_path := <<"external/f14-pseudonym-mappings.dets">>} = File <- Files
        ]
    of
        [] ->
            ok;
        [#{bytes := Bytes}] ->
            case validate_pseudonym_dets_keys(Bytes, StateDir) of
                {ok, ReferencedKeys} ->
                    validate_pseudonym_key_references(Files, maps:keys(ReferencedKeys));
                {error, _} = Error ->
                    Error
            end;
        _ ->
            {error, invalid_pseudonym_mapping_backup}
    end.

validate_pseudonym_dets(Bytes, StateDir) ->
    case validate_pseudonym_dets_keys(Bytes, StateDir) of
        {ok, _KeyIds} -> ok;
        {error, _} = Error -> Error
    end.

validate_pseudonym_dets_keys(Bytes, StateDir) ->
    Path = filename:join(
        StateDir,
        ".f14-mapping-validation-" ++ random_suffix() ++ ".dets"
    ),
    case file:write_file(Path, Bytes, [binary, exclusive]) of
        ok ->
            case file:change_mode(Path, 8#600) of
                ok ->
                    Result = validate_pseudonym_dets_file(Path),
                    Cleanup = file:delete(Path),
                    case {Result, Cleanup} of
                        {{ok, KeyIds}, ok} -> {ok, KeyIds};
                        {{error, _} = Error, ok} -> Error;
                        {_, {error, Reason}} -> {error, {validation_file_cleanup_failed, Reason}}
                    end;
                {error, Reason} ->
                    _ = file:delete(Path),
                    {error, {validation_file_permissions_failed, Reason}}
            end;
        {error, Reason} ->
            {error, {validation_file_write_failed, Reason}}
    end.

validate_pseudonym_key_references(Files, ReferencedKeys) ->
    KeyMembers = [
        Path
     || #{relative_path := Path} <- Files,
        is_pseudonym_key_member_path(Path)
    ],
    case lists:member(<<"external/f14-pseudonym-key.bin">>, KeyMembers) of
        true ->
            ok;
        false ->
            AvailableKeys = [
                KeyId
             || <<"external/f14-pseudonym-key-", KeyIdAndExt/binary>> <- KeyMembers,
                [KeyId, <<>>] <- [binary:split(KeyIdAndExt, <<".bin">>, [global])]
            ],
            case lists:all(fun(KeyId) -> lists:member(KeyId, AvailableKeys) end, ReferencedKeys) of
                true -> ok;
                false -> {error, invalid_pseudonym_key_reference}
            end
    end.

validate_pseudonym_dets_file(Path) ->
    case dets:open_file(opendsc_backup_f14_validation, [
        {file, Path}, {type, set}, {repair, false}
    ]) of
        {ok, Table} ->
            try
                dets:foldl(fun validate_pseudonym_dets_entry/2, {ok, #{}}, Table)
            after
                _ = dets:close(Table)
            end;
        {error, Reason} ->
            {error, {invalid_pseudonym_mapping_backup, Reason}}
    end.

validate_pseudonym_dets_entry(_Entry, {error, _} = Error) ->
    Error;
validate_pseudonym_dets_entry(
    {{pseudonym_forward, Partner, Canonical}, Record},
    {ok, KeyIds}
) ->
    add_pseudonym_mapping_key(Partner, Canonical, Record, KeyIds);
validate_pseudonym_dets_entry(
    {{pseudonym_reverse, Partner, KeyId, Token}, Record},
    {ok, KeyIds}
) when is_map(Record) ->
    case validate_pseudonym_mapping(Partner, maps:get(canonical_host, Record, undefined), Record) of
        ok ->
            case {maps:get(key_id, Record), maps:get(token, Record)} of
                {KeyId, Token} -> {ok, KeyIds#{KeyId => true}};
                _ -> {error, invalid_pseudonym_mapping_backup}
            end;
        _ ->
            {error, invalid_pseudonym_mapping_backup}
    end;
validate_pseudonym_dets_entry(_, {ok, _KeyIds}) ->
    {error, invalid_pseudonym_mapping_backup}.

add_pseudonym_mapping_key(Partner, Canonical, Record, KeyIds) ->
    case validate_pseudonym_mapping(Partner, Canonical, Record) of
        ok -> {ok, KeyIds#{maps:get(key_id, Record) => true}};
        {error, _} = Error -> Error
    end.

validate_pseudonym_mapping(Partner, Canonical, #{
    format_version := 1,
    partner_id := Partner,
    canonical_host := Canonical,
    original_host := Original,
    key_id := KeyId,
    token := Token,
    pseudonym := Pseudonym,
    issued_at := IssuedAt,
    expires_at := ExpiresAt
}) when
    is_binary(Partner),
    byte_size(Partner) > 0,
    is_binary(Canonical),
    byte_size(Canonical) > 0,
    is_binary(Original),
    byte_size(Original) > 0,
    is_binary(KeyId),
    is_binary(Token),
    byte_size(Token) =:= 26,
    is_binary(Pseudonym),
    is_integer(IssuedAt),
    is_integer(ExpiresAt),
    ExpiresAt >= IssuedAt
->
    case opendsc_pseudonym:valid_identity(Pseudonym) of
        true -> ok;
        false -> {error, invalid_pseudonym_mapping_backup}
    end;
validate_pseudonym_mapping(_, _, _) ->
    {error, invalid_pseudonym_mapping_backup}.

valid_restored_documents(#{<<"history">> := Entries} = Primary, Lkg, History) when
    is_list(Entries)
->
    case
        {
            opendsc_config_store:verify(Primary, stored),
            opendsc_config_store:verify(Lkg, stored),
            decode_restored_history(History, #{})
        }
    of
        {ok, ok, {ok, Documents}} ->
            ActiveVersion = maps:get(<<"version">>, Primary),
            LkgVersion = maps:get(<<"version">>, Lkg),
            not maps:is_key(<<"history">>, Lkg) andalso
                map_size(Documents) =:= length(Entries) andalso
                lists:all(
                    fun(#{<<"version">> := Version, <<"sha256">> := Digest}) ->
                        case maps:find(Version, Documents) of
                            {ok, #{<<"sha256">> := Digest}} -> true;
                            _ -> false
                        end
                    end,
                    Entries
                ) andalso
                maps:get(ActiveVersion, Documents, undefined) =:=
                    maps:remove(<<"history">>, Primary) andalso
                case maps:find(LkgVersion, Documents) of
                    {ok, Lkg} -> true;
                    {ok, _} -> false;
                    error -> true
                end;
        _ ->
            false
    end;
valid_restored_documents(_, _, _) ->
    false.

decode_restored_history([], Acc) ->
    {ok, Acc};
decode_restored_history([#{version := Version, bytes := Bytes} | Rest], Acc) ->
    case decode_document(Bytes) of
        {ok, #{<<"version">> := Version} = Document} ->
            case
                not maps:is_key(<<"history">>, Document) andalso
                    opendsc_config_store:verify(Document, stored) =:= ok andalso
                    not maps:is_key(Version, Acc)
            of
                true -> decode_restored_history(Rest, Acc#{Version => Document});
                false -> error
            end;
        _ ->
            error
    end.

valid_snapshot(Generation, Primary, LastKnownGood, History) ->
    Version = maps:get(<<"version">>, Primary, undefined),
    SchemaVersion = maps:get(<<"schema_version">>, Primary, undefined),
    LkgVersion = maps:get(<<"version">>, LastKnownGood, undefined),
    HistoryVersions = [maps:get(version, File) || File <- History],
    case
        Version =:= Generation andalso
            SchemaVersion =:= 1 andalso
            is_integer(LkgVersion) andalso LkgVersion > 0 andalso
            lists:member(Generation, HistoryVersions) andalso
            length(HistoryVersions) =:= length(lists:usort(HistoryVersions))
    of
        true -> {ok, SchemaVersion};
        false -> {error, invalid_snapshot}
    end.

source_file(Kind, RelativePath, Bytes, Mode) ->
    #{kind => Kind, relative_path => RelativePath, bytes => Bytes, mode => Mode}.

create_manifest(Generation, SchemaVersion, Files, BackupId) ->
    case release_version() of
        {ok, ReleaseVersion} ->
            Manifest = #{
                format_version => 1,
                backup_id => BackupId,
                created_at => list_to_binary(
                    calendar:system_time_to_rfc3339(erlang:system_time(second), [
                        {unit, second}, {offset, "Z"}
                    ])
                ),
                release_version => ReleaseVersion,
                schema_version => SchemaVersion,
                config_generation => Generation,
                files => [
                    #{
                        relative_path => maps:get(relative_path, File),
                        mode => maps:get(mode, File),
                        size => byte_size(maps:get(bytes, File)),
                        sha256 => crypto:hash(sha256, maps:get(bytes, File))
                    }
                 || File <- Files
                ]
            },
            case validate_manifest(Manifest) of
                ok -> {ok, Files, Manifest};
                {error, _} = Error -> Error
            end;
        {error, _} = Error ->
            Error
    end.

release_version() ->
    case application:get_key(opendsc, vsn) of
        {ok, Version} when is_list(Version) ->
            {ok, list_to_binary(Version)};
        undefined ->
            case application:load(opendsc) of
                ok -> loaded_release_version();
                {error, {already_loaded, opendsc}} -> loaded_release_version();
                {error, Reason} -> {error, {release_version_unavailable, Reason}}
            end;
        _ ->
            {error, release_version_unavailable}
    end.

loaded_release_version() ->
    case application:get_key(opendsc, vsn) of
        {ok, Version} when is_list(Version) -> {ok, list_to_binary(Version)};
        _ -> {error, release_version_unavailable}
    end.

capture_inputs(
    #{
        bootstrap_file := BootstrapPath,
        key_file := KeyPath,
        output := Output,
        release_root := ReleaseRoot
    } = Options
) ->
    ExternalFiles = maps:get(external_files, Options, []),
    RepositoryRoot = maps:get(repository_root, Options, find_repository_root()),
    case
        {
            validate_output_location(Output, ReleaseRoot, RepositoryRoot),
            is_list(ExternalFiles) andalso length(ExternalFiles) =< 12
        }
    of
        {{ok, OutputPath}, true} ->
            case {capture_source(KeyPath, 32), capture_source(BootstrapPath, ?MIB)} of
                {{ok, KeyRecord}, {ok, BootstrapRecord}} ->
                    case valid_key_file(KeyRecord) of
                        true ->
                            case capture_external_files(ExternalFiles, [], []) of
                                {ok, External, ExternalRecords} ->
                                    Bootstrap = source_file(
                                        bootstrap,
                                        <<"bootstrap/sys.config">>,
                                        maps:get(bytes, BootstrapRecord),
                                        maps:get(mode, BootstrapRecord)
                                    ),
                                    {ok, OutputPath, maps:get(bytes, KeyRecord), KeyRecord,
                                        Bootstrap, BootstrapRecord, External, ExternalRecords};
                                {error, _} = Error ->
                                    Error
                            end;
                        false ->
                            {error, invalid_key_file}
                    end;
                {{error, _} = Error, _} ->
                    Error;
                {_, {error, _} = Error} ->
                    Error
            end;
        {{error, _} = Error, _} ->
            Error;
        {_, false} ->
            {error, invalid_external_file}
    end;
capture_inputs(_) ->
    {error, invalid_options}.

find_repository_root() ->
    find_repository_root(filename:absname(".")).

release_root() ->
    case code:lib_dir(opendsc) of
        Library when is_list(Library) ->
            case filename:basename(filename:dirname(Library)) of
                "lib" -> {ok, filename:dirname(filename:dirname(Library))};
                _ -> {ok, filename:absname(Library)}
            end;
        _ ->
            {error, release_root_unavailable}
    end.

find_repository_root("/") ->
    undefined;
find_repository_root(Path) ->
    case file:read_link_info(filename:join(Path, ".git")) of
        {ok, _} -> Path;
        _ -> find_repository_root(filename:dirname(Path))
    end.

capture_external_files([], Files, Records) ->
    {ok, lists:reverse(Files), lists:reverse(Records)};
capture_external_files(
    [#{path := Path, relative_path := RelativePath} | Rest],
    Files,
    Records
) when is_binary(RelativePath) ->
    case valid_external_path(RelativePath) of
        true ->
            case capture_source(Path, ?MIB) of
                {ok, Record} ->
                    File = source_file(
                        external,
                        RelativePath,
                        maps:get(bytes, Record),
                        maps:get(mode, Record)
                    ),
                    capture_external_files(Rest, [File | Files], [Record | Records]);
                {error, _} = Error ->
                    Error
            end;
        false ->
            {error, invalid_external_file}
    end;
capture_external_files(_, _, _) ->
    {error, invalid_external_file}.

capture_source(Path, Maximum) when is_integer(Maximum), Maximum > 0 ->
    case absolute_path(Path) of
        {ok, AbsolutePath} ->
            case no_symlink_components(AbsolutePath) of
                ok -> capture_source_file(AbsolutePath, Maximum);
                {error, _} = Error -> Error
            end;
        {error, _} = Error ->
            Error
    end;
capture_source(_, _) ->
    {error, invalid_source_path}.

capture_source_file(Path, Maximum) ->
    case file:read_link_info(Path) of
        {ok, #file_info{type = regular, size = Size} = Before} when Size =< Maximum ->
            case Before#file_info.links =:= 1 andalso (Before#file_info.mode band 8#7000) =:= 0 of
                true -> read_source(Path, Maximum, Before);
                false -> {error, invalid_source_file}
            end;
        {ok, #file_info{type = regular}} ->
            {error, source_too_large};
        {ok, _} ->
            {error, invalid_source_file};
        {error, Reason} ->
            {error, {source_stat_failed, Reason}}
    end.

read_source(Path, Maximum, Before) ->
    case file:open(Path, [read, raw, binary]) of
        {ok, Handle} ->
            try
                case file:read_file_info(Handle) of
                    {ok, OpenInfo} ->
                        case file_identity(OpenInfo) =:= file_identity(Before) of
                            true ->
                                case read_bounded(Handle, Maximum, 0, []) of
                                    {ok, Bytes} ->
                                        validate_source_read(Path, Maximum, Before, Bytes, Handle);
                                    {error, _} = Error ->
                                        Error
                                end;
                            false ->
                                {error, source_changed}
                        end;
                    {error, Reason} ->
                        {error, {source_stat_failed, Reason}}
                end
            after
                ok = file:close(Handle)
            end;
        {error, Reason} ->
            {error, {source_open_failed, Reason}}
    end.

read_bounded(Handle, Maximum, Total, Chunks) ->
    case file:read(Handle, min(65536, Maximum + 1 - Total)) of
        {ok, Chunk} when Total + byte_size(Chunk) =< Maximum ->
            read_bounded(Handle, Maximum, Total + byte_size(Chunk), [Chunk | Chunks]);
        {ok, _} ->
            {error, source_too_large};
        eof ->
            {ok, iolist_to_binary(lists:reverse(Chunks))};
        {error, Reason} ->
            {error, {source_read_failed, Reason}}
    end.

validate_source_read(Path, Maximum, Before, Bytes, Handle) ->
    case {file:read_file_info(Handle), file:read_link_info(Path)} of
        {{ok, AfterOpen}, {ok, AfterPath}} ->
            case
                byte_size(Bytes) =:= Before#file_info.size andalso
                    file_identity(Before) =:= file_identity(AfterOpen) andalso
                    file_identity(Before) =:= file_identity(AfterPath)
            of
                true ->
                    {ok, #{
                        path => Path,
                        bytes => Bytes,
                        mode => Before#file_info.mode band 8#777,
                        uid => Before#file_info.uid,
                        identity => file_identity(Before),
                        maximum => Maximum
                    }};
                false ->
                    {error, source_changed}
            end;
        {{error, Reason}, _} ->
            {error, {source_stat_failed, Reason}};
        {_, {error, Reason}} ->
            {error, {source_stat_failed, Reason}}
    end.

file_identity(#file_info{} = Info) ->
    {
        Info#file_info.type,
        Info#file_info.size,
        Info#file_info.mode,
        Info#file_info.links,
        Info#file_info.major_device,
        Info#file_info.minor_device,
        Info#file_info.inode,
        Info#file_info.uid,
        Info#file_info.gid,
        Info#file_info.mtime,
        Info#file_info.ctime
    }.

verify_sources_unchanged([]) ->
    ok;
verify_sources_unchanged([Record | Rest]) ->
    Path = maps:get(path, Record),
    case test_io(source_revalidation, Path) of
        continue ->
            case capture_source(Path, maps:get(maximum, Record)) of
                {ok, Current} ->
                    case
                        maps:get(identity, Current) =:= maps:get(identity, Record) andalso
                            maps:get(bytes, Current) =:= maps:get(bytes, Record)
                    of
                        true -> verify_sources_unchanged(Rest);
                        false -> {error, source_changed}
                    end;
                {error, _} = Error ->
                    Error
            end
        ?SOURCE_TEST_IO_ERROR
    end.

valid_key_file(#{bytes := Bytes, mode := 8#600, uid := Uid}) when byte_size(Bytes) =:= 32 ->
    current_uid() =:= {ok, Uid};
valid_key_file(_) ->
    false.

valid_external_path(<<"external/", Name/binary>>) ->
    byte_size(Name) > 0 andalso byte_size(Name) =< 100 andalso
        binary:match(Name, <<"/">>) =:= nomatch andalso
        valid_relative_path(<<"external/", Name/binary>>);
valid_external_path(_) ->
    false.

validate_output_location(Output, ReleaseRoot, RepositoryRoot) ->
    case
        {absolute_path(Output), absolute_path(ReleaseRoot), optional_absolute_path(RepositoryRoot)}
    of
        {{ok, OutputPath}, {ok, ReleasePath}, {ok, RepositoryPath}} ->
            case outside_roots(OutputPath, ReleasePath, RepositoryPath) of
                false ->
                    {error, invalid_output_path};
                true ->
                    Parent = filename:dirname(OutputPath),
                    case
                        {
                            no_symlink_components(Parent),
                            output_directory_info(Parent),
                            output_does_not_exist(OutputPath)
                        }
                    of
                        {ok, ok, ok} -> {ok, OutputPath};
                        {{error, _} = Error, _, _} -> Error;
                        {_, {error, _} = Error, _} -> Error;
                        {_, _, {error, _} = Error} -> Error;
                        _ -> {error, invalid_output_path}
                    end
            end;
        _ ->
            {error, invalid_output_path}
    end.

output_directory_info(Parent) ->
    case {file:read_link_info(Parent), current_uid()} of
        {{ok, #file_info{type = directory, uid = Uid, mode = Mode}}, {ok, Uid}} when
            Mode band 8#7777 =:= 8#700
        ->
            ok;
        {{error, Reason}, _} ->
            {error, {output_directory_unavailable, Reason}};
        _ ->
            {error, invalid_output_directory}
    end.

output_does_not_exist(Path) ->
    case file:read_link_info(Path) of
        {error, enoent} -> ok;
        {error, Reason} -> {error, {output_stat_failed, Reason}};
        {ok, _} -> {error, output_already_exists}
    end.

outside_roots(Path, ReleaseRoot, RepositoryRoot) ->
    not path_within(Path, ReleaseRoot) andalso
        (RepositoryRoot =:= undefined orelse not path_within(Path, RepositoryRoot)).

path_within(Path, Root) ->
    AbsolutePath = filename:absname(Path),
    AbsoluteRoot = filename:absname(Root),
    AbsolutePath =:= AbsoluteRoot orelse lists:prefix(AbsoluteRoot ++ "/", AbsolutePath).

optional_absolute_path(undefined) ->
    {ok, undefined};
optional_absolute_path(Path) ->
    absolute_path(Path).

absolute_path(Path) when is_binary(Path) ->
    absolute_path(binary_to_list(Path));
absolute_path(Path) when is_list(Path) ->
    case filename:pathtype(Path) =:= absolute andalso not lists:member(0, Path) of
        true -> {ok, filename:absname(Path)};
        false -> {error, invalid_path}
    end;
absolute_path(_) ->
    {error, invalid_path}.

no_symlink_components(Path) ->
    no_symlink_components(filename:split(Path), "").

no_symlink_components([], _) ->
    ok;
no_symlink_components([Component | Rest], Current) ->
    Next =
        case {Current, Component} of
            {"", "/"} -> "/";
            {"/", Name} -> filename:join("/", Name);
            {"", Name} -> Name;
            {_, Name} -> filename:join(Current, Name)
        end,
    case file:read_link_info(Next) of
        {ok, #file_info{type = symlink}} ->
            {error, symlink_path};
        {ok, _} ->
            no_symlink_components(Rest, Next);
        {error, Reason} ->
            {error, {path_component_unavailable, Reason}}
    end.

current_uid() ->
    case file:read_file_info("/proc/self") of
        {ok, #file_info{uid = Uid}} -> {ok, Uid};
        {error, Reason} -> {error, {uid_unavailable, Reason}}
    end.

random_suffix() ->
    binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16), lowercase)).

build_archive(Files, Manifest, Credential) ->
    Stage = filename:join("/tmp", "opendsc-backup-" ++ random_suffix()),
    case file:make_dir(Stage) of
        ok ->
            case file:change_mode(Stage, 8#700) of
                ok ->
                    Result = create_archive(Stage, Files, Manifest, Credential),
                    Cleanup = cleanup_stage(Stage),
                    case {Result, Cleanup} of
                        {{ok, _} = Success, ok} -> Success;
                        {{error, _} = Error, ok} -> Error;
                        {_, {error, _} = Error} -> Error
                    end;
                {error, Reason} ->
                    case file:del_dir(Stage) of
                        ok ->
                            {error, {staging_permissions_failed, Reason}};
                        {error, CleanupReason} ->
                            {error, {staging_cleanup_failed, Reason, CleanupReason}}
                    end
            end;
        {error, Reason} ->
            {error, {staging_directory_failed, Reason}}
    end.

create_archive(Stage, Files, Manifest, Credential) ->
    TarPath = filename:join(Stage, "backup.tar"),
    Entries = [
        {binary_to_list(maps:get(relative_path, File)), maps:get(bytes, File)}
     || File <- Files
    ],
    TarEntries = Entries ++ [{"manifest.json", manifest_json(Manifest)}],
    case erl_tar:create(TarPath, TarEntries, []) of
        ok ->
            case file:read_file(TarPath) of
                {ok, Plaintext} ->
                    case byte_size(Plaintext) =< ?MAX_PLAINTEXT_BYTES of
                        true ->
                            case encrypt_payload(Plaintext, Credential) of
                                {ok, Artifact} ->
                                    case validate_archive_size(byte_size(Artifact)) of
                                        ok -> {ok, Artifact};
                                        {error, _} = Error -> Error
                                    end;
                                {error, _} = Error ->
                                    Error
                            end;
                        false ->
                            {error, archive_too_large}
                    end;
                {error, Reason} ->
                    {error, {archive_read_failed, Reason}}
            end;
        {error, Reason} ->
            {error, {archive_create_failed, Reason}}
    end.

manifest_json(Manifest) ->
    iolist_to_binary(
        json:encode(#{
            <<"format_version">> => maps:get(format_version, Manifest),
            <<"backup_id">> => maps:get(backup_id, Manifest),
            <<"created_at">> => maps:get(created_at, Manifest),
            <<"release_version">> => maps:get(release_version, Manifest),
            <<"schema_version">> => maps:get(schema_version, Manifest),
            <<"config_generation">> => maps:get(config_generation, Manifest),
            <<"files">> => [
                #{
                    <<"relative_path">> => maps:get(relative_path, File),
                    <<"mode">> => maps:get(mode, File),
                    <<"size">> => maps:get(size, File),
                    <<"sha256">> => binary:encode_hex(maps:get(sha256, File), lowercase)
                }
             || File <- maps:get(files, Manifest)
            ]
        })
    ).

cleanup_stage(Stage) ->
    TarPath = filename:join(Stage, "backup.tar"),
    case file:delete(TarPath) of
        ok ->
            case file:del_dir(Stage) of
                ok -> ok;
                {error, Reason} -> {error, {staging_cleanup_failed, Reason}}
            end;
        {error, enoent} ->
            case file:del_dir(Stage) of
                ok -> ok;
                {error, Reason} -> {error, {staging_cleanup_failed, Reason}}
            end;
        {error, Reason} ->
            {error, {staging_cleanup_failed, Reason}}
    end.

publish_backup(Output, ReleaseRoot, RepositoryRoot, Artifact, Manifest) ->
    case validate_output_location(Output, ReleaseRoot, RepositoryRoot) of
        {ok, OutputPath} ->
            Temporary = OutputPath ++ ".tmp-" ++ random_suffix(),
            case write_temporary(Temporary, Artifact) of
                ok ->
                    case file:make_link(Temporary, OutputPath) of
                        ok ->
                            case file:delete(Temporary) of
                                ok ->
                                    case sync_directory(filename:dirname(OutputPath)) of
                                        ok ->
                                            ok = opendsc_log:emit(<<"node.backup_created">>, #{
                                                phase => backup,
                                                outcome => created
                                            }),
                                            {ok, #{
                                                path => OutputPath,
                                                generation => maps:get(
                                                    config_generation, Manifest
                                                ),
                                                backup_id => maps:get(backup_id, Manifest),
                                                created_at => maps:get(created_at, Manifest)
                                            }};
                                        {error, _} = Error ->
                                            cleanup_publication(OutputPath, Temporary, Error)
                                    end;
                                {error, Reason} ->
                                    cleanup_publication(
                                        OutputPath,
                                        Temporary,
                                        {error, {artifact_temp_cleanup_failed, Reason}}
                                    )
                            end;
                        {error, Reason} ->
                            case delete_if_present(Temporary) of
                                ok ->
                                    {error, {artifact_publish_failed, Reason}};
                                {error, CleanupReason} ->
                                    {error, {artifact_cleanup_failed, Reason, CleanupReason}}
                            end
                    end;
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end.

cleanup_publication(OutputPath, Temporary, Cause) ->
    Parent = filename:dirname(OutputPath),
    Cleanup = {delete_if_present(OutputPath), delete_if_present(Temporary), sync_directory(Parent)},
    case Cleanup of
        {ok, ok, ok} -> Cause;
        Other -> {error, {artifact_cleanup_failed, Cause, Other}}
    end.

delete_if_present(Path) ->
    case file:delete(Path) of
        ok -> ok;
        {error, enoent} -> ok;
        {error, Reason} -> {error, Reason}
    end.

write_temporary(Path, Artifact) ->
    case file:open(Path, [write, raw, binary, exclusive]) of
        {ok, Handle} ->
            Result =
                try
                    case file:change_mode(Path, 8#600) of
                        ok ->
                            case test_io(artifact_write, Path) of
                                continue ->
                                    case file:write(Handle, Artifact) of
                                        ok -> file:sync(Handle);
                                        {error, Reason} ->
                                            {error, {artifact_write_failed, Reason}}
                                    end
                                ?ARTIFACT_TEST_IO_ERROR
                            end;
                        {error, Reason} ->
                            {error, {artifact_permissions_failed, Reason}}
                    end
                after
                    ok = file:close(Handle)
                end,
            case Result of
                ok -> ok;
                {error, _} = Error ->
                    case delete_if_present(Path) of
                        ok -> Error;
                        {error, CleanupReason} ->
                            {error, {artifact_cleanup_failed, Error, CleanupReason}}
                    end
            end;
        {error, Reason} ->
            {error, {artifact_open_failed, Reason}}
    end.

sync_directory(Directory) ->
    case file:open(Directory, [read, raw, directory]) of
        {ok, Handle} ->
            try
                file:sync(Handle)
            after
                ok = file:close(Handle)
            end;
        {error, Reason} ->
            {error, {directory_open_failed, Reason}}
    end.

-doc "Validate each source's byte bound, supported count, aggregate plaintext size, and archive member count. Returns `ok` or a bounded validation error. Introduced in 0.1.0.".
-spec validate_sources([source()]) ->
    ok
    | {error, invalid_sources | too_many_members | archive_too_large}
    | {error, {source_too_large, source_kind()} | {source_count_exceeded, source_kind()}}.
validate_sources(Sources) when is_list(Sources) ->
    validate_sources(Sources, 0, #{}, 0, limits());
validate_sources(_) ->
    {error, invalid_sources}.

-doc "Return the number of 1 MiB encrypted chunks needed for a supported plaintext archive, or a size error. Introduced in 0.1.0.".
-spec chunk_count(non_neg_integer()) ->
    non_neg_integer() | {error, invalid_size | archive_too_large}.
chunk_count(Bytes) when is_integer(Bytes), Bytes >= 0, Bytes =< ?MAX_PLAINTEXT_BYTES ->
    (Bytes + ?CHUNK_BYTES - 1) div ?CHUNK_BYTES;
chunk_count(Bytes) when is_integer(Bytes), Bytes > ?MAX_PLAINTEXT_BYTES ->
    {error, archive_too_large};
chunk_count(_) ->
    {error, invalid_size}.

-doc "Validate a USTAR/PAX member count including source files, manifest, and directory entries. Returns `ok` or a bounded validation error. Introduced in 0.1.0.".
-spec validate_member_count(non_neg_integer()) -> ok | {error, invalid_size | too_many_members}.
validate_member_count(Count) when is_integer(Count), Count >= 0, Count =< ?MAX_MEMBERS ->
    ok;
validate_member_count(Count) when is_integer(Count), Count > ?MAX_MEMBERS ->
    {error, too_many_members};
validate_member_count(_) ->
    {error, invalid_size}.

-doc "Validate the encrypted artifact's total byte size against its fixed limit. Returns `ok` or a bounded validation error. Introduced in 0.1.0.".
-spec validate_archive_size(non_neg_integer()) ->
    ok | {error, invalid_size | archive_too_large}.
validate_archive_size(Bytes) when
    is_integer(Bytes), Bytes >= 0, Bytes =< ?MAX_ARCHIVE_BYTES
->
    ok;
validate_archive_size(Bytes) when is_integer(Bytes), Bytes > ?MAX_ARCHIVE_BYTES ->
    {error, archive_too_large};
validate_archive_size(_) ->
    {error, invalid_size}.

-doc "Encrypt a nonempty bounded archive payload into the version-1 chunked AES-256-GCM container. The credential must be exactly 32 bytes. Introduced in 0.1.0.".
-spec encrypt_payload(binary(), binary()) ->
    {ok, binary()} | {error, invalid_credential | invalid_size | archive_too_large}.
encrypt_payload(Plaintext, Credential) when is_binary(Plaintext), byte_size(Credential) =:= 32 ->
    case {byte_size(Plaintext), chunk_count(byte_size(Plaintext))} of
        {0, _} ->
            {error, invalid_size};
        {_Size, {error, Reason}} ->
            {error, Reason};
        {_Size, Count} when is_integer(Count), Count =< ?MAX_CHUNKS ->
            NoncePrefix = crypto:strong_rand_bytes(4),
            WrapNonce = crypto:strong_rand_bytes(12),
            DataKey = crypto:strong_rand_bytes(32),
            HeaderAad = header_aad(NoncePrefix, WrapNonce),
            {WrappedKey, WrapTag} = crypto:crypto_one_time_aead(
                aes_256_gcm,
                Credential,
                WrapNonce,
                DataKey,
                HeaderAad,
                16,
                true
            ),
            Header = <<HeaderAad/binary, WrappedKey/binary, WrapTag/binary>>,
            Frames = encrypt_chunks(Plaintext, DataKey, NoncePrefix, HeaderAad, 0, []),
            Artifact = iolist_to_binary([Header, lists:reverse(Frames)]),
            case validate_archive_size(byte_size(Artifact)) of
                ok -> {ok, Artifact};
                {error, _} = Error -> Error
            end
    end;
encrypt_payload(_Plaintext, Credential) when
    not is_binary(Credential); byte_size(Credential) =/= 32
->
    {error, invalid_credential};
encrypt_payload(_, _) ->
    {error, invalid_size}.

-doc "Authenticate and decrypt a complete version-1 AES-256-GCM container before returning its plaintext. Invalid tags, truncation, or trailing data fail explicitly. Introduced in 0.1.0.".
-spec decrypt_payload(binary(), binary()) ->
    binary()
    | {error, invalid_credential | invalid_format | invalid_authentication | archive_too_large}.
decrypt_payload(Artifact, Credential) when
    is_binary(Artifact), is_binary(Credential), byte_size(Credential) =:= 32
->
    case validate_archive_size(byte_size(Artifact)) of
        {error, _} = Error ->
            Error;
        ok ->
            decrypt_container(Artifact, Credential)
    end;
decrypt_payload(_Artifact, Credential) when
    not is_binary(Credential); byte_size(Credential) =/= 32
->
    {error, invalid_credential};
decrypt_payload(_, _) ->
    {error, invalid_format}.

-doc "Validate versioned manifest metadata, the required allowlisted file set, source bounds, normalized paths, regular-file modes, sizes, digests, and member count. Returns `ok` or `invalid_manifest`. Introduced in 0.1.0.".
-spec validate_manifest(map()) -> ok | {error, invalid_manifest}.
validate_manifest(#{
    format_version := 1,
    backup_id := BackupId,
    created_at := CreatedAt,
    release_version := ReleaseVersion,
    schema_version := SchemaVersion,
    config_generation := Generation,
    files := Files
}) when
    is_binary(BackupId),
    is_binary(CreatedAt),
    is_binary(ReleaseVersion),
    is_integer(SchemaVersion),
    (SchemaVersion =:= 1 orelse SchemaVersion =:= 2 orelse SchemaVersion =:= 3 orelse
        SchemaVersion =:= 4 orelse SchemaVersion =:= 5 orelse SchemaVersion =:= 6),
    is_integer(Generation),
    Generation > 0,
    is_list(Files),
    length(Files) =< ?MAX_SOURCE_MEMBERS
->
    case
        valid_token(BackupId, 64) andalso valid_timestamp(CreatedAt) andalso
            valid_text(ReleaseVersion, 64) andalso valid_manifest_files(Files, #{}) andalso
            valid_manifest_file_set(Files, Generation)
    of
        true -> ok;
        false -> {error, invalid_manifest}
    end;
validate_manifest(_) ->
    {error, invalid_manifest}.

decrypt_container(
    <<
        "ODSCBKUP",
        Version:16,
        NoncePrefix:4/binary,
        WrapNonce:12/binary,
        ChunkBytes:32,
        MaxChunks:32,
        WrappedKey:32/binary,
        WrapTag:16/binary,
        Frames/binary
    >>,
    Credential
) when Version =:= 1, ChunkBytes =:= ?CHUNK_BYTES, MaxChunks =:= ?MAX_CHUNKS ->
    HeaderAad = header_aad(NoncePrefix, WrapNonce),
    case
        crypto:crypto_one_time_aead(
            aes_256_gcm,
            Credential,
            WrapNonce,
            WrappedKey,
            HeaderAad,
            WrapTag,
            false
        )
    of
        error ->
            {error, invalid_authentication};
        DataKey when is_binary(DataKey), byte_size(DataKey) =:= 32 ->
            decrypt_chunks(Frames, DataKey, NoncePrefix, HeaderAad, 0, [])
    end;
decrypt_container(_, _) ->
    {error, invalid_format}.

header_aad(NoncePrefix, WrapNonce) ->
    <<
        "ODSCBKUP",
        1:16,
        NoncePrefix/binary,
        WrapNonce/binary,
        ?CHUNK_BYTES:32,
        ?MAX_CHUNKS:32
    >>.

encrypt_chunks(<<>>, _DataKey, _NoncePrefix, _HeaderAad, _Index, Frames) ->
    Frames;
encrypt_chunks(Plaintext, DataKey, NoncePrefix, HeaderAad, Index, Frames) when
    Index < ?MAX_CHUNKS
->
    Length = min(byte_size(Plaintext), ?CHUNK_BYTES),
    <<Chunk:Length/binary, Rest/binary>> = Plaintext,
    Final =
        case Rest of
            <<>> -> 1;
            _ -> 0
        end,
    Nonce = chunk_nonce(NoncePrefix, Index),
    Aad = <<HeaderAad/binary, Index:64, Final:8, Length:32>>,
    {Ciphertext, Tag} = crypto:crypto_one_time_aead(
        aes_256_gcm, DataKey, Nonce, Chunk, Aad, 16, true
    ),
    Frame = <<Length:32, Final:8, Ciphertext/binary, Tag/binary>>,
    encrypt_chunks(Rest, DataKey, NoncePrefix, HeaderAad, Index + 1, [Frame | Frames]).

chunk_nonce(NoncePrefix, Index) ->
    <<NoncePrefix/binary, Index:64>>.

-ifdef(TEST).
-doc "Test-build-only: return the nonce derived for an archive prefix and chunk index. Introduced in 0.1.0.".
-spec chunk_nonce_test(binary(), non_neg_integer()) -> binary().
chunk_nonce_test(NoncePrefix, Index) ->
    chunk_nonce(NoncePrefix, Index).

-doc "Install a process-local backup I/O fault hook for tests and restore the prior hook afterward. Introduced in 0.1.0.".
-spec with_io_test_hook(
    fun((atom(), file:filename_all()) -> continue | {error, term()}), fun(() -> T)
) -> T.
with_io_test_hook(Hook, Fun) when is_function(Hook, 2), is_function(Fun, 0) ->
    Previous = get(?IO_HOOK_KEY),
    put(?IO_HOOK_KEY, Hook),
    try
        Fun()
    after
        case Previous of
            undefined -> erase(?IO_HOOK_KEY);
            _ -> put(?IO_HOOK_KEY, Previous)
        end
    end.
-endif.

-ifdef(TEST).
test_io(Event, Path) ->
    case get(?IO_HOOK_KEY) of
        Hook when is_function(Hook, 2) -> Hook(Event, Path);
        _ -> continue
    end.
-else.
test_io(_Event, _Path) ->
    continue.
-endif.

decrypt_chunks(
    <<Length:32, Final:8, Rest/binary>>,
    DataKey,
    NoncePrefix,
    HeaderAad,
    Index,
    Plaintext
) when Index < ?MAX_CHUNKS, Length > 0, Length =< ?CHUNK_BYTES, (Final =:= 0 orelse Final =:= 1) ->
    case {Final, Length =:= ?CHUNK_BYTES, byte_size(Rest) >= Length + 16} of
        {0, true, true} ->
            decrypt_chunk(Rest, DataKey, NoncePrefix, HeaderAad, Index, Final, Length, Plaintext);
        {1, _, true} ->
            decrypt_chunk(Rest, DataKey, NoncePrefix, HeaderAad, Index, Final, Length, Plaintext);
        _ ->
            {error, invalid_format}
    end;
decrypt_chunks(_, _DataKey, _NoncePrefix, _HeaderAad, _Index, _Plaintext) ->
    {error, invalid_format}.

decrypt_chunk(Rest, DataKey, NoncePrefix, HeaderAad, Index, Final, Length, Plaintext) ->
    <<Ciphertext:Length/binary, Tag:16/binary, Tail/binary>> = Rest,
    Nonce = chunk_nonce(NoncePrefix, Index),
    Aad = <<HeaderAad/binary, Index:64, Final:8, Length:32>>,
    case
        crypto:crypto_one_time_aead(
            aes_256_gcm, DataKey, Nonce, Ciphertext, Aad, Tag, false
        )
    of
        error ->
            {error, invalid_authentication};
        Chunk when is_binary(Chunk), Final =:= 1 ->
            case Tail of
                <<>> -> iolist_to_binary(lists:reverse([Chunk | Plaintext]));
                _ -> {error, invalid_format}
            end;
        Chunk when is_binary(Chunk), Final =:= 0 ->
            decrypt_chunks(Tail, DataKey, NoncePrefix, HeaderAad, Index + 1, [Chunk | Plaintext])
    end.

valid_manifest_files([], _Seen) ->
    true;
valid_manifest_files(
    [#{relative_path := Path, mode := Mode, size := Size, sha256 := Digest} | Rest],
    Seen
) when is_binary(Path), is_integer(Mode), is_integer(Size), is_binary(Digest) ->
    case
        valid_backup_path(Path) =/= error andalso valid_relative_path(Path) andalso
            valid_mode(Mode) andalso Size >= 0 andalso
            byte_size(Digest) =:= 32 andalso not maps:is_key(Path, Seen)
    of
        true -> valid_manifest_files(Rest, Seen#{Path => true});
        false -> false
    end;
valid_manifest_files(_, _) ->
    false.

valid_manifest_file_set(Files, Generation) ->
    Sources = [
        {valid_backup_path(maps:get(relative_path, File)), maps:get(size, File)}
     || File <- Files
    ],
    Kinds = [Kind || {Kind, _} <- Sources],
    Counts = lists:foldl(
        fun(Kind, Acc) -> Acc#{Kind => maps:get(Kind, Acc, 0) + 1} end,
        #{},
        Kinds
    ),
    SourceBytes = maps:get(source_bytes, limits()),
    TotalBytes = lists:sum([Size || {_Kind, Size} <- Sources]),
    Required =
        maps:get(bootstrap, Counts, 0) =:= 1 andalso
            maps:get(operational, Counts, 0) =:= 1 andalso
            maps:get(last_known_good, Counts, 0) =:= 1 andalso
            maps:get(version, Counts, 0) >= 1 andalso
            lists:member(
                <<"config/history/", (integer_to_binary(Generation))/binary, ".json">>,
                [maps:get(relative_path, File) || File <- Files]
            ),
    CountsWithinLimits = lists:all(
        fun({Kind, Count}) ->
            Count =< maps:get(Kind, maps:get(source_counts, limits()), 0)
        end,
        maps:to_list(Counts)
    ),
    Required andalso CountsWithinLimits andalso
        validate_member_count(length(Files) + 1) =:= ok andalso
        length(Files) =< ?MAX_SOURCE_MEMBERS andalso
        TotalBytes =< ?MAX_PLAINTEXT_BYTES andalso
        lists:all(fun({Kind, Size}) -> Size =< maps:get(Kind, SourceBytes) end, Sources).

valid_backup_path(<<"bootstrap/sys.config">>) ->
    bootstrap;
valid_backup_path(<<"config/peers.json">>) ->
    operational;
valid_backup_path(<<"config/last-known-good.json">>) ->
    last_known_good;
valid_backup_path(<<"config/history/", Rest/binary>>) ->
    RestSize = byte_size(Rest),
    case RestSize > 5 andalso binary:part(Rest, RestSize - 5, 5) =:= <<".json">> of
        true ->
            Digits = binary:part(Rest, 0, RestSize - 5),
            try binary_to_integer(Digits) of
                Version when Version > 0 ->
                    case integer_to_binary(Version) =:= Digits of
                        true -> version;
                        false -> error
                    end;
                _ ->
                    error
            catch
                error:badarg -> error
            end;
        false ->
            error
    end;
valid_backup_path(<<"external/", _/binary>> = Path) ->
    case valid_external_path(Path) of
        true -> external;
        false -> error
    end;
valid_backup_path(_) ->
    error.

valid_relative_path(Path) when byte_size(Path) > 0, byte_size(Path) =< 4096 ->
    binary:match(Path, <<0>>) =:= nomatch andalso
        binary:match(Path, <<"\\">>) =:= nomatch andalso
        binary:match(Path, <<":">>) =:= nomatch andalso
        case filename:pathtype(binary_to_list(Path)) of
            relative ->
                Components = binary:split(Path, <<"/">>, [global]),
                lists:all(fun valid_path_component/1, Components);
            _ ->
                false
        end;
valid_relative_path(_) ->
    false.

valid_path_component(<<>>) -> false;
valid_path_component(<<".">>) -> false;
valid_path_component(<<"..">>) -> false;
valid_path_component(_) -> true.

valid_mode(Mode) ->
    Mode >= 0 andalso Mode =< 8#777.

valid_token(Value, MaxBytes) when byte_size(Value) > 0, byte_size(Value) =< MaxBytes ->
    lists:all(
        fun(C) ->
            (C >= $a andalso C =< $z) orelse (C >= $A andalso C =< $Z) orelse
                (C >= $0 andalso C =< $9) orelse C =:= $-
        end,
        binary_to_list(Value)
    );
valid_token(_, _) ->
    false.

valid_timestamp(<<Y1, Y2, Y3, Y4, $-, M1, M2, $-, D1, D2, $T, H1, H2, $:, I1, I2, $:, S1, S2, $Z>>) ->
    lists:all(
        fun(C) -> C >= $0 andalso C =< $9 end,
        [Y1, Y2, Y3, Y4, M1, M2, D1, D2, H1, H2, I1, I2, S1, S2]
    );
valid_timestamp(_) ->
    false.

valid_text(Value, MaxBytes) when byte_size(Value) > 0, byte_size(Value) =< MaxBytes ->
    lists:all(fun(C) -> C >= 32 andalso C =< 126 end, binary_to_list(Value));
valid_text(_, _) ->
    false.

validate_sources([], _Members, _Counts, TotalBytes, Limits) ->
    case TotalBytes =< maps:get(max_plaintext_bytes, Limits) of
        true -> ok;
        false -> {error, archive_too_large}
    end;
validate_sources([_ | _], Members, _Counts, _TotalBytes, Limits) when
    Members >= map_get(max_source_members, Limits)
->
    {error, too_many_members};
validate_sources(
    [{Kind, Bytes} | Rest],
    Members,
    Counts,
    TotalBytes,
    #{source_bytes := SourceBytes, source_counts := SourceCounts} = Limits
) when is_atom(Kind), is_integer(Bytes), Bytes >= 0 ->
    case {maps:find(Kind, SourceBytes), maps:find(Kind, SourceCounts)} of
        {{ok, MaxBytes}, {ok, MaxCount}} when Bytes =< MaxBytes ->
            Count = maps:get(Kind, Counts, 0) + 1,
            case Count =< MaxCount of
                false ->
                    {error, {source_count_exceeded, Kind}};
                true ->
                    NextTotal = TotalBytes + Bytes,
                    case NextTotal =< maps:get(max_plaintext_bytes, Limits) of
                        true ->
                            validate_sources(
                                Rest, Members + 1, Counts#{Kind => Count}, NextTotal, Limits
                            );
                        false ->
                            {error, archive_too_large}
                    end
            end;
        {{ok, _MaxBytes}, {ok, _MaxCount}} ->
            {error, {source_too_large, Kind}};
        _ ->
            {error, invalid_sources}
    end;
validate_sources(_, _Members, _Counts, _TotalBytes, _Limits) ->
    {error, invalid_sources}.

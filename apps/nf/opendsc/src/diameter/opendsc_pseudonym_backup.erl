-module(opendsc_pseudonym_backup).
-behaviour(opendsc_backup_item).
-include_lib("kernel/include/file.hrl").
-moduledoc """
Pseudonym key and mapping backup item.

## Configuration

The item uses the pseudonym key and store paths supplied in backup settings.

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
| --- | --- | --- | --- | --- | --- | --- |
| pseudonym_store_file | backup settings | Filesystem path | config_state_dir/pseudonym-mappings.dets | Regular mapping file when present | runtime | Invalid mapping source rejects backup |
| pseudonym_active_key_id | bootstrap settings | DNS-safe key identifier | undefined | Lower-case DNS-safe pseudonym key identifier | cold | Missing key identifier rejects backup when mappings exist |
| pseudonym_key_file | bootstrap settings | Absolute filesystem path | /var/lib/opendsc/pseudonym.key | Protected 32-byte pseudonym key file with mode 0600 | cold | Invalid key rejects backup |
| pseudonym_key_files | bootstrap settings | Map of key identifiers to paths | #{} | At most 11 protected key files including the active key | cold | Invalid or missing active key rejects backup |
""".

-export([item/0, sources/1, validate_restored/1]).

-define(MIB, 1048576).

-doc "Return the pseudonym backup item identifier.".
-spec item() -> atom().
item() ->
    pseudonym.

-doc "Select and validate the pseudonym key and mapping sources.".
-spec sources(map()) -> {ok, [map()]} | {error, term()}.
sources(Settings) ->
    StorePath = maps:get(pseudonym_store_file, Settings),
    ActiveKeyId = maps:get(pseudonym_active_key_id, Settings, undefined),
    case {regular_source_exists(StorePath), ActiveKeyId} of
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
                    case
                        opendsc_backup:validate_pseudonym_dets_keys(
                            Bytes, filename:dirname(StorePath)
                        )
                    of
                        {ok, ReferencedKeys} ->
                            case
                                opendsc_backup:validate_pseudonym_key_references(
                                    KeySources, maps:keys(ReferencedKeys)
                                )
                            of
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

validate_pseudonym_dets(Bytes, StateDir) ->
    case opendsc_backup:validate_pseudonym_dets_keys(Bytes, StateDir) of
        {ok, _KeyIds} -> ok;
        {error, _} = Error -> Error
    end.

-doc "Validate a restored mapping against its DETS key.".
-spec validate_restored(map()) -> ok | {error, term()}.
validate_restored(#{
    partner := Partner,
    canonical := Canonical,
    record := #{
        format_version := 1,
        partner_id := Partner,
        canonical_host := Canonical,
        original_host := Original,
        key_id := KeyId,
        token := Token,
        pseudonym := Pseudonym,
        issued_at := IssuedAt,
        expires_at := ExpiresAt
    }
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
validate_restored(_) ->
    {error, invalid_pseudonym_mapping_backup}.

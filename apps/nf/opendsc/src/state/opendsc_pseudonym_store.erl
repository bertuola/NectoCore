-module(opendsc_pseudonym_store).
-include_lib("kernel/include/file.hrl").
-moduledoc """
Durable partner-scoped pseudonym mapping namespace.

## Configuration

| Parameter | Source | Type | Default | Valid values | Change class | Effect |
| --- | --- | --- | --- | --- | --- | --- |
| config_state_dir | bootstrap | Absolute filesystem path | required | Private absolute directory outside release artifacts; no NUL | cold | startup failure |
| pseudonym_store_file | opendsc application environment | Filesystem path | config_state_dir/pseudonym-mappings.dets | Binary or list path | runtime | Selects the mapping file; other configured types return an error |

The store is backed by the state-store abstraction. Production persists under
the protected configuration-state directory.
""".

-export([
    put/1,
    forward/2,
    reverse/3,
    delete_expired/1,
    all/0,
    purge/0,
    file_path/0,
    export_backup/1,
    restore_backup/1
]).

-doc "Durable partner-scoped identity mapping with its issuing key and retention bounds. Introduced in 0.1.0.".
-type mapping_record() :: #{
    format_version := 1,
    partner_id := binary(),
    canonical_host := binary(),
    original_host := binary(),
    key_id := binary(),
    token := binary(),
    pseudonym := binary(),
    issued_at := integer(),
    expires_at := integer()
}.
-export_type([mapping_record/0]).

-doc "Persist a complete mapping. Existing stable mappings are reused. Introduced in 0.1.0.".
-spec put(mapping_record()) -> ok | {error, term()}.
put(#{partner_id := Partner, canonical_host := Canonical,
      key_id := KeyId, token := Token} = Record) ->
    ForwardKey = {pseudonym_forward, Partner, Canonical},
    ReverseKey = {pseudonym_reverse, Partner, KeyId, Token},
    case {mapping_get(ForwardKey), mapping_get(ReverseKey)} of
        {{error, _} = Error, _} ->
            Error;
        {_, {error, _} = Error} ->
            Error;
        {ExistingForward, ExistingReverse} ->
            case mapping_collision(ExistingForward, ExistingReverse, Record, Canonical) of
                true ->
                    {error, collision};
                false ->
                    Persisted = stable_record(ExistingForward, Record),
                    OldReverseKey = old_reverse_key(ExistingForward, ReverseKey),
                    case persist_pair(ForwardKey, ReverseKey, OldReverseKey, Persisted) of
                        ok ->
                            cache_pair(ForwardKey, ReverseKey, OldReverseKey, Persisted),
                            ok;
                        {error, _} = Error ->
                            Error
                    end
            end
    end.

-doc "Lookup a stable partner-scoped forward mapping. Introduced in 0.1.0.".
-spec forward(binary(), binary()) -> {ok, mapping_record()} | not_found | {error, term()}.
forward(Partner, Canonical) ->
    Key = {pseudonym_forward, Partner, Canonical},
    mapping_get(Key).

-doc "Lookup an unexpired reverse mapping. Introduced in 0.1.0.".
-spec reverse(binary(), binary(), binary()) ->
    {ok, mapping_record()} | not_found | {error, term()}.
reverse(Partner, KeyId, Token) ->
    Key = {pseudonym_reverse, Partner, KeyId, Token},
    case mapping_get(Key) of
        {ok, #{expires_at := Expires} = Record} ->
            case Expires >= erlang:system_time(second) of
                true -> {ok, Record};
                false -> {error, expired}
            end;
        Result -> Result
    end.

-doc "Delete expired pseudonym mappings. Introduced in 0.1.0.".
-spec delete_expired(integer()) -> non_neg_integer().
delete_expired(Now) ->
    Expired =
        [Key || {Key, #{expires_at := Expires}} <- necto_state_store:all(),
                is_tuple(Key),
                (element(1, Key) =:= pseudonym_forward orelse
                 element(1, Key) =:= pseudonym_reverse),
                Expires < Now],
    lists:foreach(fun(Key) -> ok = necto_state_store:delete(Key) end, Expired),
    length(Expired).

-doc "Return mappings only from this namespace. Introduced in 0.1.0.".
-spec all() -> [mapping_record()].
all() ->
    [Value || {Key, Value} <- necto_state_store:all(),
              is_tuple(Key),
              element(1, Key) =:= pseudonym_forward].

-doc "Remove all pseudonym mappings. Introduced in 0.1.0.".
-spec purge() -> ok.
purge() ->
    lists:foreach(
        fun({Key, _}) ->
            case is_tuple(Key) andalso
                 ((element(1, Key) =:= pseudonym_forward) orelse
                  (element(1, Key) =:= pseudonym_reverse)) of
                true -> ok = necto_state_store:delete(Key);
                false -> ok
            end
        end,
        necto_state_store:all()
    ),
    with_durable(fun(Dets) ->
        ok = dets:delete_all_objects(Dets)
    end).

-doc "Return the durable mapping-file path selected for this node. Introduced in 0.1.0.".
-spec file_path() -> {ok, file:filename_all()} | {error, term()}.
file_path() ->
    case application:get_env(opendsc, pseudonym_store_file) of
        {ok, Path} when is_binary(Path); is_list(Path) ->
            {ok, Path};
        {ok, _} ->
            {error, invalid_pseudonym_store_path};
        undefined ->
            configured_file_path()
    end.

-doc "Stage mapping records for protected backup publication. Introduced in 0.1.0.".
-spec export_backup(file:filename_all()) -> ok | {error, term()}.
export_backup(Path) ->
    Records = all(),
    file:write_file(Path, term_to_binary(#{format_version => 1,
                                           mappings => Records})).

-doc "Validate and stage a mapping backup before atomic live publication. Introduced in 0.1.0.".
-spec restore_backup(file:filename_all()) -> ok | {error, term()}.
restore_backup(Path) ->
    case file:read_file(Path) of
        {ok, Bytes} ->
            try binary_to_term(Bytes, [safe]) of
                #{format_version := 1, mappings := Records} when is_list(Records) ->
                    purge(),
                    lists:foreach(
                        fun(Record) ->
                            case is_map(Record) andalso
                                 maps:is_key(format_version, Record) of
                                true -> ok = put(Record);
                                false -> erlang:error(invalid_mapping_record)
                            end
                        end,
                        Records
                    ),
                    ok
            catch
                error:_ -> {error, invalid_pseudonym_backup}
            end;
        {error, Reason} -> {error, Reason}
    end.

mapping_get(Key) ->
    case necto_state_store:get(Key) of
        not_found -> get_durable(Key);
        Result -> Result
    end.

mapping_collision(ExistingForward, ExistingReverse, Record, Canonical) ->
    Now = erlang:system_time(second),
    ForwardCollision =
        case ExistingForward of
            {ok, #{expires_at := Expires, pseudonym := Pseudonym}} ->
                Expires >= Now andalso Pseudonym =/= maps:get(pseudonym, Record);
            _ ->
                false
        end,
    ReverseCollision =
        case ExistingReverse of
            {ok, #{canonical_host := ExistingCanonical}} ->
                ExistingCanonical =/= Canonical;
            _ ->
                false
        end,
    ForwardCollision orelse ReverseCollision.

stable_record({ok, #{expires_at := Expires, pseudonym := Pseudonym} = Existing}, Record) ->
    case Expires >= erlang:system_time(second) andalso
        Pseudonym =:= maps:get(pseudonym, Record)
    of
        true -> Existing;
        false -> Record
    end;
stable_record(_, Record) ->
    Record.

old_reverse_key(
    {ok, #{partner_id := Partner, key_id := KeyId, token := Token}},
    NewReverseKey
) ->
    Key = {pseudonym_reverse, Partner, KeyId, Token},
    case Key =:= NewReverseKey of
        true -> undefined;
        false -> Key
    end;
old_reverse_key(_, _) ->
    undefined.

persist_pair(ForwardKey, ReverseKey, OldReverseKey, Record) ->
    with_durable(fun(Dets) ->
        case dets:insert(Dets, [{ForwardKey, Record}, {ReverseKey, Record}]) of
            ok ->
                case dets:sync(Dets) of
                    ok -> delete_old_reverse(Dets, OldReverseKey);
                    {error, Reason} ->
                        {error, {pseudonym_store_sync_failed, Reason}}
                end;
            {error, Reason} ->
                {error, {pseudonym_store_write_failed, Reason}}
        end
    end).

delete_old_reverse(_Dets, undefined) ->
    ok;
delete_old_reverse(Dets, Key) ->
    case dets:delete(Dets, Key) of
        ok ->
            case dets:sync(Dets) of
                ok -> ok;
                {error, Reason} -> {error, {pseudonym_store_cleanup_sync_failed, Reason}}
            end;
        {error, Reason} ->
            {error, {pseudonym_store_cleanup_failed, Reason}}
    end.

cache_pair(ForwardKey, ReverseKey, OldReverseKey, Record) ->
    case OldReverseKey of
        undefined -> ok;
        _ -> ok = necto_state_store:delete(OldReverseKey)
    end,
    ok = necto_state_store:put(ForwardKey, Record),
    ok = necto_state_store:put(ReverseKey, Record).

get_durable(Key) ->
    with_durable(
        fun(Dets) ->
            case dets:lookup(Dets, Key) of
                [{Key, Value}] -> {ok, Value};
                [] -> not_found
            end
        end
    ).

with_durable(Fun) ->
    case file_path() of
        {ok, Path} ->
            case validate_store_directory(filename:dirname(Path)) of
                ok ->
                    case dets:open_file(?MODULE, [{file, Path}, {type, set}]) of
                        {ok, Dets} ->
                            case file:change_mode(Path, 8#600) of
                                ok ->
                                    try Fun(Dets)
                                    after _ = dets:close(Dets) end;
                                {error, Reason} ->
                                    _ = dets:close(Dets),
                                    {error, {pseudonym_store_permissions_failed, Reason}}
                            end;
                        {error, Reason} ->
                            {error, {pseudonym_store_unavailable, Reason}}
                    end;
                {error, _} = Error ->
                    Error
            end;
        {error, Reason} ->
            {error, {pseudonym_store_unavailable, Reason}}
    end.

configured_file_path() ->
    case opendsc_config:runtime_config() of
        {ok, #{config_state_dir := Directory}, _Operational, _Revisions} ->
            {ok, filename:join(Directory, "pseudonym-mappings.dets")};
        {error, Reason} ->
            {error, {configuration_unavailable, Reason}}
    end.

-ifdef(TEST).
validate_store_directory(_Directory) ->
    ok.
-else.
validate_store_directory(Directory) ->
    case file:read_link_info(Directory) of
        {ok, #file_info{type = directory, mode = Mode}} when Mode band 8#077 =:= 0 ->
            ok;
        {ok, _} ->
            {error, unsafe_pseudonym_store_directory};
        {error, Reason} ->
            {error, {pseudonym_store_directory_unavailable, Reason}}
    end.
-endif.

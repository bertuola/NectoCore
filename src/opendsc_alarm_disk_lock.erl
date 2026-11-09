-module(opendsc_alarm_disk_lock).
-moduledoc <<
    "Prepare the permanent private lock file used by Linux disk sampling.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration. The caller supplies the configured history path and release root.\n"
>>.
-export([prepare/2]).

-doc "Prepare and validate the stable disk-sampler lock file. Introduced in F5 (unreleased).".
-spec prepare(file:filename_all(), file:filename_all()) ->
    {ok, file:filename_all()} | {error, term()}.
prepare(History, Release) ->
    case opendsc_alarm_history_path:validate(History, Release) of
        ok ->
            case unicode:characters_to_binary(filename:basename(History)) of
                <<".opendsc-disk-sample.lock">> ->
                    {error, lock_path_conflicts_with_history};
                _ ->
                    Lock = filename:join(filename:dirname(History), ".opendsc-disk-sample.lock"),
                    prepare_lock(Lock, Release)
            end;
        {error, _} = Error ->
            Error
    end.

prepare_lock(Lock, Release) ->
    case opendsc_alarm_history_path:validate(Lock, Release) of
        ok ->
            case file:open(Lock, [write, raw, binary, exclusive]) of
                {ok, File} -> created(Lock, File, Release);
                {error, eexist} -> validate_existing(Lock, Release);
                {error, Reason} -> {error, {lock_create_failed, Reason}}
            end;
        {error, _} = Error ->
            Error
    end.

created(Lock, File, Release) ->
    Result =
        case file:change_mode(Lock, 8#600) of
            ok -> file:sync(File);
            {error, _} = Error -> Error
        end,
    Close = file:close(File),
    case {Result, Close} of
        {ok, ok} -> sync_directory(Lock, Release);
        {{error, Reason}, _} -> {error, {lock_prepare_failed, Reason}};
        {_, {error, Reason}} -> {error, {lock_close_failed, Reason}}
    end.

sync_directory(Lock, Release) ->
    case file:open(filename:dirname(Lock), [read, raw, directory]) of
        {ok, Directory} ->
            Result = file:sync(Directory),
            Close = file:close(Directory),
            case {Result, Close} of
                {ok, ok} -> validate_existing(Lock, Release);
                {{error, Reason}, _} -> {error, {lock_directory_sync_failed, Reason}};
                {_, {error, Reason}} -> {error, {lock_directory_close_failed, Reason}}
            end;
        {error, Reason} ->
            {error, {lock_directory_open_failed, Reason}}
    end.

validate_existing(Lock, Release) ->
    case {opendsc_alarm_history_path:validate(Lock, Release), file:read_link_info(Lock)} of
        {ok, {ok, _}} -> {ok, Lock};
        {{error, _} = Error, _} -> Error;
        {ok, {error, Reason}} -> {error, {lock_stat_failed, Reason}}
    end.

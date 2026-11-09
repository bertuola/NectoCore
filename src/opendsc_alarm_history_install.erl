-module(opendsc_alarm_history_install).
-moduledoc <<
    "Install a compacted history file within the approved Linux ownership boundary.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration. The caller supplies the history path, release root and retained count.\n"
>>.
-include_lib("kernel/include/file.hrl").
-export([replace/3, recover/2]).
-ifdef(TEST).
-export([replace_test/4, artifact_paths_test/1]).
-endif.

-doc "Replace validated history durably; the caller must serialize writers and enforce the approved directory and mount boundary. Introduced in F5 (unreleased).".
-spec replace(file:filename_all(), file:filename_all(), non_neg_integer()) ->
    {ok, non_neg_integer()} | {error, term()}.
replace(Path, Release, Keep) ->
    replace_impl(Path, Release, Keep, fun(_) -> ok end).

-doc "Reconcile interrupted replacement; invalid or ambiguous files remain untouched and cause explicit errors. Introduced in F5 (unreleased).".
-spec recover(file:filename_all(), file:filename_all()) ->
    {ok, clean | recovered} | {error, term()}.
recover(Path, Release) ->
    case os:type() of
        {unix, linux} ->
            case opendsc_alarm_history_path:validate_syntax(Path) of
                ok -> recover_checked(Path, Release);
                {error, _} = Error -> Error
            end;
        _ ->
            {error, unsupported_platform}
    end.

recover_checked(Path, Release) ->
    Probe = opendsc_alarm_history_names:artifact(Path, ".probe"),
    case opendsc_alarm_history_path:validate(Probe, Release) of
        ok ->
            case opendsc_alarm_history_mount:validate(Path, Release) of
                ok -> recover_directory(Path, Release);
                {error, _} = Error -> Error
            end;
        {error, _} = Error ->
            Error
    end.

-ifdef(TEST).
-doc "Replace history with an injected fault hook; available only in test builds. Introduced in F5 (unreleased).".
replace_test(Path, Release, Keep, Hook) ->
    replace_impl(Path, Release, Keep, Hook).
-doc "Return replacement artifact paths for tests; available only in test builds. Introduced in F5 (unreleased).".
artifact_paths_test(Path) ->
    {
        opendsc_alarm_history_names:artifact(Path, ".tmp"),
        opendsc_alarm_history_names:artifact(Path, ".backup")
    }.
-endif.

replace_impl(Path, Release, Keep, Hook) when
    is_integer(Keep), Keep >= 0, Keep =< 1000000, is_function(Hook, 1)
->
    case opendsc_alarm_history_path:validate(Path, Release) of
        ok -> open_directory(Path, Keep, Hook);
        {error, _} = Error -> Error
    end;
replace_impl(_, _, _, _) ->
    {error, invalid_limit}.

open_directory(Path, Keep, Hook) ->
    Directory = filename:dirname(Path),
    case file:open(Directory, [read, raw, directory]) of
        {ok, Dir} ->
            try
                open_source(Path, Dir, Keep, Hook)
            after
                file:close(Dir)
            end;
        {error, Reason} ->
            {error, {open_directory, Reason}}
    end.

open_source(Path, Dir, Keep, Hook) ->
    case file:open(Path, [read, raw, binary]) of
        {ok, Source} ->
            try
                case {file:read_file_info(Source), file:read_link_info(Path)} of
                    {{ok, #file_info{type = regular} = Info}, {ok, #file_info{} = Current}} ->
                        case same_file(Info, Current) of
                            true -> create_temp(Path, Dir, Source, Info, Keep, Hook);
                            false -> {error, target_changed}
                        end;
                    _ ->
                        {error, target_changed}
                end
            after
                file:close(Source)
            end;
        {error, Reason} ->
            {error, {open_history, Reason}}
    end.

create_temp(Path, Dir, Source, Info, Keep, Hook) ->
    Temp = opendsc_alarm_history_names:artifact(Path, ".tmp"),
    case file:open(Temp, [read, write, raw, binary, exclusive]) of
        {ok, Output} ->
            Result = prepare_temp(Temp, Output, Source, Keep, Hook),
            Close = file:close(Output),
            case {Result, Close} of
                {{ok, Count}, ok} ->
                    Backup = opendsc_alarm_history_names:artifact(Path, ".backup"),
                    install(Path, Temp, Backup, Dir, Info, Count, Hook);
                {{error, _} = Error, ok} ->
                    cleanup_temp(Temp, Error);
                {_, {error, Reason}} ->
                    cleanup_temp(Temp, {error, {close_temporary, Reason, Result}})
            end;
        {error, Reason} ->
            {error, {create_temporary, Reason}}
    end.

prepare_temp(Temp, Output, Source, Keep, Hook) ->
    case file:change_mode(Temp, 8#600) of
        ok ->
            case
                step(Hook, before_copy, fun() ->
                    opendsc_alarm_history_compact:copy(Source, Output, Keep)
                end)
            of
                {ok, Count} ->
                    case step(Hook, before_validate, fun() -> validate_temp(Output, Count) end) of
                        ok ->
                            case step(Hook, before_file_sync, fun() -> file:sync(Output) end) of
                                ok -> {ok, Count};
                                {error, Reason} -> {error, {sync_temporary, Reason}}
                            end;
                        {error, Reason} ->
                            {error, {validate_temporary, Reason}}
                    end;
                {error, Reason} ->
                    {error, {copy_history, Reason}}
            end;
        {error, Reason} ->
            {error, {temporary_permissions, Reason}}
    end.

validate_temp(Output, Count) ->
    case file:position(Output, bof) of
        {ok, 0} ->
            case opendsc_alarm_history_scan:scan(Output, 1) of
                {ok, #{count := Count}} -> ok;
                {ok, _} -> {error, invalid_count};
                {error, _} = Error -> Error
            end;
        {error, Reason} ->
            {error, {seek, Reason}}
    end.

install(Path, Temp, Backup, Dir, Info, Count, Hook) ->
    case current_file(Path, Info) of
        false ->
            cleanup_temp(Temp, {error, target_changed});
        true ->
            case step(Hook, before_backup_link, fun() -> file:make_link(Path, Backup) end) of
                ok -> install_with_backup(Path, Temp, Backup, Dir, Info, Count, Hook);
                {error, Reason} -> cleanup_temp(Temp, {error, {create_backup, Reason}})
            end
    end.

install_with_backup(Path, Temp, Backup, Dir, Info, Count, Hook) ->
    case current_file(Backup, Info) of
        false ->
            cleanup_before_rename(Temp, Backup, Dir, {error, target_changed});
        true ->
            case step(Hook, before_backup_sync, fun() -> file:sync(Dir) end) of
                ok ->
                    rename_temp(Path, Temp, Backup, Dir, Info, Count, Hook);
                {error, Reason} ->
                    cleanup_before_rename(Temp, Backup, Dir, {error, {sync_backup, Reason}})
            end
    end.

rename_temp(Path, Temp, Backup, Dir, Info, Count, Hook) ->
    case
        step(Hook, before_rename, fun() ->
            case current_file(Path, Info) andalso current_file(Backup, Info) of
                true -> file:rename(Temp, Path);
                false -> {error, target_changed}
            end
        end)
    of
        ok ->
            sync_install(Backup, Dir, Count, Hook);
        {error, target_changed} ->
            cleanup_before_rename(Temp, Backup, Dir, {error, target_changed});
        {error, Reason} ->
            cleanup_before_rename(Temp, Backup, Dir, {error, {rename, Reason}})
    end.

sync_install(Backup, Dir, Count, Hook) ->
    case step(Hook, before_install_sync, fun() -> file:sync(Dir) end) of
        ok ->
            case step(Hook, before_backup_delete, fun() -> file:delete(Backup) end) of
                ok ->
                    case step(Hook, before_cleanup_sync, fun() -> file:sync(Dir) end) of
                        ok -> {ok, Count};
                        {error, Reason} -> {error, {cleanup_durability_unknown, Reason}}
                    end;
                {error, Reason} ->
                    {error, {backup_cleanup_failed, Reason, Backup}}
            end;
        {error, Reason} ->
            {error, {durability_unknown, Reason, Backup}}
    end.

cleanup_before_rename(Temp, Backup, Dir, Error) ->
    case file:delete(Backup) of
        ok ->
            case file:sync(Dir) of
                ok ->
                    cleanup_temp(Temp, Error);
                {error, Reason} ->
                    cleanup_temp(Temp, {error, {backup_cleanup_uncertain, Reason, Error}})
            end;
        {error, Reason} ->
            cleanup_temp(Temp, {error, {backup_cleanup_failed, Reason, Backup, Error}})
    end.

cleanup_temp(Temp, Result) ->
    case file:delete(Temp) of
        ok -> Result;
        {error, Reason} -> {error, {temporary_cleanup_failed, Reason, Temp, Result}}
    end.

-ifdef(TEST).
step(Hook, Stage, Operation) ->
    case Hook(Stage) of
        ok -> Operation();
        {error, _} = Error -> Error
    end.
-else.
step(Hook, Stage, Operation) ->
    _ = Hook(Stage),
    Operation().
-endif.

current_file(Path, Info) ->
    case file:read_link_info(Path) of
        {ok, #file_info{type = regular} = Current} -> same_file(Info, Current);
        _ -> false
    end.

same_file(#file_info{major_device = Major, minor_device = Minor, inode = Inode}, #file_info{
    major_device = Major, minor_device = Minor, inode = Inode
}) ->
    true;
same_file(_, _) ->
    false.

recover_directory(Path, Release) ->
    Temp = opendsc_alarm_history_names:artifact(Path, ".tmp"),
    Backup = opendsc_alarm_history_names:artifact(Path, ".backup"),
    Verify = opendsc_alarm_history_names:artifact(Path, ".verify"),
    Directory = filename:dirname(Path),
    case {file:read_link_info(Directory), file:open(Directory, [read, raw, directory])} of
        {{ok, #file_info{type = directory, uid = Uid}}, {ok, Dir}} ->
            try
                recover_artifacts(Path, Release, Temp, Backup, Verify, Uid, Dir)
            after
                file:close(Dir)
            end;
        {_, {ok, Dir}} ->
            _ = file:close(Dir),
            {error, inaccessible};
        _ ->
            {error, inaccessible}
    end.

recover_artifacts(Path, Release, Temp, Backup, Verify, Uid, Dir) ->
    case
        {
            private_artifact(Temp, Release, Uid),
            private_artifact(Backup, Release, Uid),
            private_artifact(Verify, Release, Uid)
        }
    of
        {none, none, none} ->
            case opendsc_alarm_history_path:validate(Path, Release) of
                ok -> {ok, clean};
                {error, _} = Error -> Error
            end;
        {{error, _} = Error, _, _} ->
            Error;
        {_, {error, _} = Error, _} ->
            Error;
        {_, _, {error, _} = Error} ->
            Error;
        {TempInfo, BackupInfo, VerifyInfo} ->
            case single_link(TempInfo) andalso single_link(VerifyInfo) of
                true ->
                    recover_existing(
                        Path,
                        Release,
                        Temp,
                        TempInfo,
                        Backup,
                        BackupInfo,
                        Verify,
                        VerifyInfo,
                        Uid,
                        Dir
                    );
                false ->
                    {error, invalid_recovery_artifact}
            end
    end.

single_link(none) -> true;
single_link({present, #file_info{links = 1}}) -> true;
single_link(_) -> false.

private_artifact(Path, Release, Uid) ->
    case file:read_link_info(Path) of
        {error, enoent} ->
            none;
        {ok, #file_info{type = regular, uid = Uid, mode = Mode} = Info} when
            Mode band 8#7777 =:= 8#600
        ->
            case opendsc_alarm_history_mount:validate(Path, Release) of
                ok -> {present, Info};
                {error, _} = Error -> Error
            end;
        _ ->
            {error, invalid_recovery_artifact}
    end.

recover_existing(Path, Release, Temp, TempInfo, Backup, BackupInfo, Verify, VerifyInfo, Uid, Dir) ->
    case private_artifact(Path, Release, Uid) of
        {present, CurrentInfo} ->
            case scan_history(Path) of
                {ok, CurrentState} ->
                    recover_validated(
                        Path,
                        Temp,
                        TempInfo,
                        Backup,
                        BackupInfo,
                        Verify,
                        VerifyInfo,
                        CurrentInfo,
                        CurrentState,
                        Dir
                    );
                {error, _} = Error ->
                    Error
            end;
        none ->
            {error, recovery_history_missing};
        {error, _} = Error ->
            Error
    end.

recover_validated(_Path, Temp, TempInfo, _Backup, none, Verify, VerifyInfo, CurrentInfo, _, Dir) ->
    case CurrentInfo#file_info.links =:= 1 of
        true -> remove_artifacts([{Temp, TempInfo}, {Verify, VerifyInfo}], Dir);
        false -> {error, invalid_recovery_artifact}
    end;
recover_validated(
    Path,
    Temp,
    TempInfo,
    Backup,
    {present, BackupInfo},
    Verify,
    VerifyInfo,
    CurrentInfo,
    CurrentState,
    Dir
) ->
    case scan_history(Backup) of
        {ok, BackupState} ->
            case
                {
                    same_file(CurrentInfo, BackupInfo),
                    CurrentInfo#file_info.links,
                    BackupInfo#file_info.links
                }
            of
                {true, 2, 2} ->
                    remove_artifacts(
                        [{Temp, TempInfo}, {Verify, VerifyInfo}, {Backup, {present, BackupInfo}}],
                        Dir
                    );
                {false, 1, 1} when TempInfo =:= none ->
                    recover_replaced(
                        Path, Backup, Verify, VerifyInfo, CurrentState, BackupState, Dir
                    );
                _ ->
                    {error, invalid_recovery_artifact}
            end;
        {error, _} = Error ->
            Error
    end.

recover_replaced(Path, Backup, Verify, VerifyInfo, CurrentState, BackupState, Dir) ->
    case compatible_states(CurrentState, BackupState) of
        true ->
            case remove_artifacts([{Verify, VerifyInfo}], Dir) of
                {ok, _} ->
                    case compare_compaction(Backup, Path, Verify, maps:get(count, CurrentState)) of
                        ok ->
                            case file:rename(Backup, Path) of
                                ok ->
                                    case file:sync(Dir) of
                                        ok -> {ok, recovered};
                                        {error, Reason} -> {error, {recovery_sync, Reason}}
                                    end;
                                {error, Reason} ->
                                    {error, {recovery_rename, Reason}}
                            end;
                        {error, _} = Error ->
                            Error
                    end;
                {error, _} = Error ->
                    Error
            end;
        false ->
            {error, incompatible_recovery_history}
    end.

compatible_states(Current, Backup) ->
    maps:get(incarnation, Current) =:= maps:get(incarnation, Backup) andalso
        maps:get(last_sequence, Current) =:= maps:get(last_sequence, Backup) andalso
        maps:get(count, Current) =< maps:get(count, Backup).

scan_history(Path) ->
    case file:open(Path, [read, raw, binary]) of
        {ok, File} ->
            try
                case opendsc_alarm_history_scan:scan(File, 1) of
                    {ok, State} -> {ok, State};
                    {error, Reason} -> {error, {invalid_recovery_history, Reason}}
                end
            after
                file:close(File)
            end;
        {error, Reason} ->
            {error, {open_recovery_history, Reason}}
    end.

remove_artifacts(Artifacts, Dir) ->
    case remove_artifact_files(Artifacts) of
        clean ->
            {ok, clean};
        removed ->
            case file:sync(Dir) of
                ok -> {ok, recovered};
                {error, Reason} -> {error, {recovery_sync, Reason}}
            end;
        {error, _} = Error ->
            Error
    end.

remove_artifact_files([]) ->
    clean;
remove_artifact_files([{_, none} | Rest]) ->
    remove_artifact_files(Rest);
remove_artifact_files([{Path, {present, #file_info{links = 1}}} | Rest]) ->
    remove_one(Path, Rest);
remove_artifact_files([{Path, {present, #file_info{links = 2}}} | Rest]) ->
    remove_one(Path, Rest);
remove_artifact_files(_) ->
    {error, invalid_recovery_artifact}.

remove_one(Path, Rest) ->
    case file:delete(Path) of
        ok ->
            case remove_artifact_files(Rest) of
                {error, _} = Error -> Error;
                _ -> removed
            end;
        {error, Reason} ->
            {error, {recovery_cleanup, Reason}}
    end.

compare_compaction(Backup, Current, Verify, Count) ->
    case file:open(Verify, [read, write, raw, binary, exclusive]) of
        {ok, Output} ->
            Result =
                case file:change_mode(Verify, 8#600) of
                    ok -> compare_with_copy(Backup, Current, Output, Count);
                    {error, PermissionReason} -> {error, {recovery_permissions, PermissionReason}}
                end,
            Close = file:close(Output),
            case {file:delete(Verify), Close} of
                {ok, ok} -> Result;
                {{error, CleanupReason}, _} -> {error, {recovery_cleanup, CleanupReason}};
                {_, {error, CloseReason}} -> {error, {recovery_close, CloseReason}}
            end;
        {error, Reason} ->
            {error, {recovery_temporary, Reason}}
    end.

compare_with_copy(Backup, Current, Output, Count) ->
    case file:open(Backup, [read, raw, binary]) of
        {ok, Source} ->
            try
                case opendsc_alarm_history_compact:copy(Source, Output, Count) of
                    {ok, Count} -> compare_files(Current, Output);
                    {ok, _} -> {error, incompatible_recovery_history};
                    {error, Reason} -> {error, {recovery_copy, Reason}}
                end
            after
                file:close(Source)
            end;
        {error, Reason} ->
            {error, {open_recovery_history, Reason}}
    end.

compare_files(Current, Output) ->
    case {file:position(Output, bof), file:open(Current, [read, raw, binary])} of
        {{ok, 0}, {ok, File}} ->
            try
                compare_chunks(File, Output)
            after
                file:close(File)
            end;
        {_, {ok, File}} ->
            _ = file:close(File),
            {error, recovery_seek};
        _ ->
            {error, recovery_open}
    end.

compare_chunks(Left, Right) ->
    case {file:read(Left, 16384), file:read(Right, 16384)} of
        {eof, eof} -> ok;
        {{ok, Bytes}, {ok, Bytes}} -> compare_chunks(Left, Right);
        {{error, Reason}, _} -> {error, {recovery_read, Reason}};
        {_, {error, Reason}} -> {error, {recovery_read, Reason}};
        _ -> {error, incompatible_recovery_history}
    end.

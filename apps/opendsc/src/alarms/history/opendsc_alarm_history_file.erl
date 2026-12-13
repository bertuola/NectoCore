-module(opendsc_alarm_history_file).
-moduledoc <<
    "Create a versioned private history stream on Linux.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration. The caller supplies the history path and release root.\n"
>>.
-include_lib("kernel/include/file.hrl").
-export([
    initialize/2,
    recover_create/2,
    open/4,
    append/2,
    append_gap/3,
    reconcile_append/3,
    reconcile_gap/3,
    query/3,
    close/1,
    loaded/1
]).
-ifdef(TEST).
-export([initialize_test/3, open_test/5, append_test/3, append_gap_test/4]).
-endif.

-doc "Create and synchronize a new empty history stream without replacing an existing path. Introduced in F5 (unreleased).".
-spec initialize(file:filename_all(), file:filename_all()) ->
    {ok, binary()} | {error, term()}.
initialize(Path, Release) ->
    initialize_impl(Path, Release, fun(_) -> ok end).

-ifdef(TEST).
-doc "Initialize history with an injected fault hook; available only in test builds. Introduced in F5 (unreleased).".
initialize_test(Path, Release, Hook) ->
    initialize_impl(Path, Release, Hook).
-doc "Open history with an injected sync fault; available only in test builds. Introduced in F5 (unreleased).".
open_test(Path, Release, MemoryLimit, DiskLimit, Hook) ->
    open_impl(Path, Release, MemoryLimit, DiskLimit, Hook).
-doc "Append a transition with an injected fault hook; available only in test builds. Introduced in F5 (unreleased).".
append_test(State, Record, Hook) ->
    append_impl(State, Record, Hook).
-doc "Append a gap with an injected fault hook; available only in test builds. Introduced in F5 (unreleased).".
append_gap_test(State, From, Until, Hook) ->
    append_gap_impl(State, From, Until, Hook).
-endif.

-doc "Open or initialize a serialized private history stream with bounded capacities. Introduced in F5 (unreleased).".
-spec open(file:filename_all(), file:filename_all(), pos_integer(), pos_integer()) ->
    {ok, map()} | {error, term()}.
open(Path, Release, MemoryLimit, DiskLimit) ->
    open_impl(Path, Release, MemoryLimit, DiskLimit, fun(_) -> ok end).

open_impl(Path, Release, MemoryLimit, DiskLimit, Hook) when
    is_integer(MemoryLimit),
    MemoryLimit >= 1,
    MemoryLimit =< 100000,
    is_integer(DiskLimit),
    DiskLimit >= MemoryLimit,
    DiskLimit =< 1000000
->
    case recover_create(Path, Release) of
        {ok, _} ->
            case opendsc_alarm_history_install:recover(Path, Release) of
                {ok, _} -> ensure_history(Path, Release, MemoryLimit, DiskLimit, Hook);
                {error, _} = Error -> Error
            end;
        {error, _} = Error ->
            Error
    end;
open_impl(_, _, _, _, _) ->
    {error, invalid_limit}.

ensure_history(Path, Release, MemoryLimit, DiskLimit, Hook) ->
    case file:read_link_info(Path) of
        {error, enoent} ->
            case initialize(Path, Release) of
                {ok, _} -> open_existing(Path, Release, MemoryLimit, DiskLimit, Hook);
                {error, _} = Error -> Error
            end;
        {ok, _} ->
            open_existing(Path, Release, MemoryLimit, DiskLimit, Hook);
        {error, Reason} ->
            {error, {history_info, Reason}}
    end.

open_existing(Path, Release, MemoryLimit, DiskLimit, Hook) ->
    case opendsc_alarm_history_path:validate(Path, Release) of
        ok ->
            case file:open(Path, [read, write, raw, binary]) of
                {ok, File} ->
                    case opendsc_alarm_history_scan:scan(File, MemoryLimit) of
                        {ok, #{count := Count} = Scanned} when Count =< DiskLimit ->
                            case step(Hook, before_open_sync, fun() -> file:sync(File) end) of
                                ok ->
                                    {ok, #{
                                        file => File,
                                        path => Path,
                                        release => Release,
                                        memory_limit => MemoryLimit,
                                        disk_limit => DiskLimit,
                                        count => Count,
                                        last_sequence => maps:get(last_sequence, Scanned),
                                        last_record => maps:get(last_record, Scanned),
                                        history => queue:from_list(maps:get(window, Scanned))
                                    }};
                                {error, SyncReason} ->
                                    case file:close(File) of
                                        ok ->
                                            {error, {history_sync, SyncReason}};
                                        {error, CloseReason} ->
                                            {error, {history_close, CloseReason, SyncReason}}
                                    end
                            end;
                        {ok, _} ->
                            case file:close(File) of
                                ok ->
                                    compact_and_open(
                                        Path, Release, MemoryLimit, DiskLimit, DiskLimit, Hook
                                    );
                                {error, Reason} ->
                                    {error, {close_history, Reason}}
                            end;
                        {error, Reason} ->
                            case file:close(File) of
                                ok ->
                                    {error, {history_unavailable, Reason}};
                                {error, CloseReason} ->
                                    {error, {history_close, CloseReason, Reason}}
                            end
                    end;
                {error, Reason} ->
                    {error, {open_history, Reason}}
            end;
        {error, _} = Error ->
            Error
    end.

compact_and_open(Path, Release, MemoryLimit, DiskLimit, Keep) ->
    compact_and_open(Path, Release, MemoryLimit, DiskLimit, Keep, fun(_) -> ok end).

compact_and_open(Path, Release, MemoryLimit, DiskLimit, Keep, Hook) ->
    case opendsc_alarm_history_install:replace(Path, Release, Keep) of
        {ok, _} -> open_existing(Path, Release, MemoryLimit, DiskLimit, Hook);
        {error, Reason} -> {error, {compaction, Reason}}
    end.

-doc "Return the bounded transition suffix loaded by the current file owner. Introduced in F5 (unreleased).".
-spec loaded(map()) -> list().
loaded(#{history := History}) ->
    queue:to_list(History).

-doc "Synchronize a privacy-projected transition before reporting durable success. Introduced in F5 (unreleased).".
-spec append(map(), term()) -> {ok, map()} | {error, term()}.
append(State, Record) ->
    append_impl(State, Record, fun(_) -> ok end).

append_impl(#{last_sequence := Last} = State, Record, Hook) ->
    Sequence =
        case Last of
            undefined -> 1;
            _ -> Last + 1
        end,
    case opendsc_alarm_history_record:project(Record) of
        {ok, Projected} ->
            case opendsc_alarm_history_codec:encode(Sequence, Projected) of
                {ok, Payload} ->
                    {ok, Frame} = opendsc_alarm_history_frame:encode(Payload),
                    append_capacity(State, Sequence, Projected, Frame, Hook);
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end.

append_capacity(#{count := Count, disk_limit := Limit} = State, Sequence, Record, Frame, Hook) when
    Count < Limit
->
    write_transition(State, Sequence, Record, Frame, Hook);
append_capacity(
    #{path := Path, release := Release, memory_limit := MemoryLimit, disk_limit := Limit} = State,
    Sequence,
    Record,
    Frame,
    Hook
) ->
    case close(State) of
        ok ->
            case compact_and_open(Path, Release, MemoryLimit, Limit, Limit - 1) of
                {ok, Next} -> write_transition(Next, Sequence, Record, Frame, Hook);
                {error, _} = Error -> Error
            end;
        {error, Reason} ->
            {error, {close_before_compaction, Reason}}
    end.

write_transition(#{file := File} = State, Sequence, Record, Frame, Hook) ->
    case write_frame(File, Frame, Hook) of
        ok ->
            History = queue:in({Sequence, Record}, maps:get(history, State)),
            Bounded =
                case queue:len(History) > maps:get(memory_limit, State) of
                    true -> element(2, queue:out(History));
                    false -> History
                end,
            {ok, State#{
                count => maps:get(count, State) + 1,
                last_sequence => Sequence,
                last_record => {transition, Sequence, Record},
                history => Bounded
            }};
        {error, {position, Reason}} ->
            close_failed_position(File, Reason);
        {error, Reason} ->
            uncertain(File, {append, Sequence}, Reason)
    end.

write_frame(File, Frame, Hook) ->
    case file:position(File, eof) of
        {ok, _} ->
            case step(Hook, before_append, fun() -> file:write(File, Frame) end) of
                ok ->
                    step(Hook, before_sync, fun() -> file:sync(File) end);
                {error, _} = Error ->
                    Error
            end;
        {error, Reason} ->
            {error, {position, Reason}}
    end.

close_failed_position(File, Reason) ->
    case file:close(File) of
        ok -> {error, {position_history, Reason}};
        {error, CloseReason} -> {error, {history_close, CloseReason, Reason}}
    end.

uncertain(File, Kind, Reason) ->
    Close = file:close(File),
    case {Kind, Close} of
        {{append, Sequence}, ok} ->
            {error, {uncertain_append, Sequence, Reason}};
        {{append, Sequence}, {error, CloseReason}} ->
            {error, {uncertain_append_close, Sequence, Reason, CloseReason}};
        {{gap, From, Until}, ok} ->
            {error, {uncertain_gap, From, Until, Reason}};
        {{gap, From, Until}, {error, CloseReason}} ->
            {error, {uncertain_gap_close, From, Until, Reason, CloseReason}}
    end.

-doc "Synchronize an inclusive missing sequence interval before subsequent transitions. Introduced in F5 (unreleased).".
-spec append_gap(map(), pos_integer(), pos_integer()) -> {ok, map()} | {error, term()}.
append_gap(State, From, Until) ->
    append_gap_impl(State, From, Until, fun(_) -> ok end).

append_gap_impl(#{last_sequence := Last} = State, From, Until, Hook) ->
    Expected =
        case Last of
            undefined -> 1;
            _ -> Last + 1
        end,
    case opendsc_alarm_history_codec:encode_gap(From, Until) of
        {ok, Payload} when From =:= Expected ->
            {ok, Frame} = opendsc_alarm_history_frame:encode(Payload),
            gap_capacity(State, From, Until, Frame, Hook);
        _ ->
            {error, invalid_gap}
    end.

gap_capacity(
    #{
        last_record := {gap, _, _},
        path := Path,
        release := Release,
        memory_limit := MemoryLimit,
        disk_limit := DiskLimit
    } = State,
    From,
    Until,
    Frame,
    Hook
) ->
    case close(State) of
        ok ->
            case compact_and_open(Path, Release, MemoryLimit, DiskLimit, DiskLimit) of
                {ok, Next} -> write_gap(Next, From, Until, Frame, Hook);
                {error, _} = Error -> Error
            end;
        {error, Reason} ->
            {error, {close_before_compaction, Reason}}
    end;
gap_capacity(State, From, Until, Frame, Hook) ->
    write_gap(State, From, Until, Frame, Hook).

write_gap(#{file := File} = State, From, Until, Frame, Hook) ->
    case write_frame(File, Frame, Hook) of
        ok -> {ok, State#{last_sequence => Until, last_record => {gap, From, Until}}};
        {error, {position, Reason}} -> close_failed_position(File, Reason);
        {error, Reason} -> uncertain(File, {gap, From, Until}, Reason)
    end.

-doc "Resolve an uncertain append without duplicating an already written transition. Introduced in F5 (unreleased).".
-spec reconcile_append(map(), pos_integer(), term()) ->
    {ok, already_durable | not_written} | {error, term()}.
reconcile_append(
    #{file := File, last_sequence := Last, last_record := LastRecord}, Sequence, Record
) when
    is_integer(Sequence), Sequence > 0
->
    case opendsc_alarm_history_record:project(Record) of
        {ok, Projected} ->
            case opendsc_alarm_history_codec:encode(Sequence, Projected) of
                {ok, _} ->
                    case {Last, LastRecord} of
                        {Sequence, {transition, Sequence, Projected}} ->
                            case file:sync(File) of
                                ok -> {ok, already_durable};
                                {error, Reason} -> {error, {history_sync, Reason}}
                            end;
                        {undefined, _} when Sequence =:= 1 ->
                            {ok, not_written};
                        {Previous, _} when is_integer(Previous), Previous + 1 =:= Sequence ->
                            {ok, not_written};
                        _ ->
                            {error, sequence_conflict}
                    end;
                {error, _} = Error ->
                    Error
            end;
        {error, _} = Error ->
            Error
    end;
reconcile_append(_, _, _) ->
    {error, invalid_record}.

-doc "Resolve an uncertain gap append without duplicating a complete interval. Introduced in F5 (unreleased).".
-spec reconcile_gap(map(), pos_integer(), pos_integer()) ->
    {ok, already_durable | not_written} | {error, term()}.
reconcile_gap(#{file := File, last_sequence := Last, last_record := LastRecord}, From, Until) ->
    case opendsc_alarm_history_codec:encode_gap(From, Until) of
        {ok, _} ->
            case {Last, LastRecord} of
                {Until, {gap, StoredFrom, Until}} when StoredFrom =< From ->
                    case file:sync(File) of
                        ok -> {ok, already_durable};
                        {error, Reason} -> {error, {history_sync, Reason}}
                    end;
                {undefined, _} when From =:= 1 -> {ok, not_written};
                {Previous, _} when is_integer(Previous), Previous + 1 =:= From ->
                    {ok, not_written};
                _ ->
                    {error, sequence_conflict}
            end;
        {error, _} ->
            {error, invalid_gap}
    end.

-doc "Query the open stream while its owner serializes all history operations. Introduced in F5 (unreleased).".
-spec query(map(), term(), binary()) -> {ok, map()} | {error, atom()}.
query(#{file := File}, Options, Key) ->
    opendsc_alarm_history_page:query(File, Options, Key).

-doc "Close the owner's history descriptor. Introduced in F5 (unreleased).".
-spec close(map()) -> ok | {error, term()}.
close(#{file := File}) ->
    file:close(File).

initialize_impl(Path, Release, Hook) ->
    case opendsc_alarm_history_path:validate(Path, Release) of
        ok ->
            case file:read_link_info(Path) of
                {error, enoent} -> initialize_directory(Path, Hook);
                {ok, _} -> {error, eexist};
                {error, Reason} -> {error, {history_info, Reason}}
            end;
        {error, _} = Error ->
            Error
    end.

initialize_directory(Path, Hook) ->
    case file:open(filename:dirname(Path), [read, raw, directory]) of
        {ok, Directory} ->
            try
                create_temporary(Path, Directory, Hook)
            after
                file:close(Directory)
            end;
        {error, Reason} ->
            {error, {open_directory, Reason}}
    end.

create_temporary(Path, Directory, Hook) ->
    Temp = opendsc_alarm_history_names:artifact(Path, ".create"),
    case file:open(Temp, [write, raw, binary, exclusive]) of
        {ok, File} ->
            Incarnation = crypto:strong_rand_bytes(16),
            Result = write_header(Temp, File, Incarnation, Hook),
            Close = file:close(File),
            case {Result, Close} of
                {ok, ok} ->
                    link_created(Path, Temp, Directory, Incarnation, Hook);
                {{error, _} = Error, ok} ->
                    cleanup_temp(Temp, Error);
                {_, {error, Reason}} ->
                    cleanup_temp(Temp, {error, {close_temporary, Reason, Result}})
            end;
        {error, Reason} ->
            {error, {create_temporary, Reason}}
    end.

write_header(Temp, File, Incarnation, Hook) ->
    case file:change_mode(Temp, 8#600) of
        ok ->
            Header = <<"OpenDSC alarm history", 0, 1, Incarnation/binary>>,
            case step(Hook, before_write, fun() -> file:write(File, Header) end) of
                ok ->
                    case step(Hook, before_file_sync, fun() -> file:sync(File) end) of
                        ok -> ok;
                        {error, Reason} -> {error, {sync_temporary, Reason}}
                    end;
                {error, Reason} ->
                    {error, {write_header, Reason}}
            end;
        {error, Reason} ->
            {error, {temporary_permissions, Reason}}
    end.

link_created(Path, Temp, Directory, Incarnation, Hook) ->
    case step(Hook, before_link, fun() -> file:make_link(Temp, Path) end) of
        ok ->
            case step(Hook, before_directory_sync, fun() -> file:sync(Directory) end) of
                ok ->
                    case file:delete(Temp) of
                        ok ->
                            case file:sync(Directory) of
                                ok -> {ok, Incarnation};
                                {error, Reason} -> {error, {cleanup_durability_unknown, Reason}}
                            end;
                        {error, Reason} ->
                            {error, {temporary_cleanup_failed, Reason}}
                    end;
                {error, Reason} ->
                    {error, {durability_unknown, Reason}}
            end;
        {error, Reason} ->
            cleanup_temp(Temp, {error, {install_link, Reason}})
    end.

cleanup_temp(Temp, Result) ->
    case file:delete(Temp) of
        ok -> Result;
        {error, Reason} -> {error, {temporary_cleanup_failed, Reason, Result}}
    end.

-ifdef(TEST).
step(Hook, Stage, Fun) ->
    case Hook(Stage) of
        ok -> Fun();
        {error, _} = Error -> Error
    end.
-else.
step(Hook, Stage, Fun) ->
    _ = Hook(Stage),
    Fun().
-endif.

-doc "Reconcile a partially created history file without overwriting existing data. Introduced in F5 (unreleased).".
-spec recover_create(file:filename_all(), file:filename_all()) ->
    {ok, clean | recovered} | {error, term()}.
recover_create(Path, Release) ->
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
    Temp = opendsc_alarm_history_names:artifact(Path, ".create"),
    case opendsc_alarm_history_path:validate(Probe, Release) of
        ok ->
            case
                {
                    opendsc_alarm_history_mount:validate(Path, Release),
                    opendsc_alarm_history_mount:validate(Temp, Release)
                }
            of
                {ok, ok} -> recover_directory(Path, Temp, Release);
                {{error, _} = Error, _} -> Error;
                {_, {error, _} = Error} -> Error
            end;
        {error, _} = Error ->
            Error
    end.

recover_directory(Path, Temp, Release) ->
    Directory = filename:dirname(Path),
    case {file:read_link_info(Directory), file:open(Directory, [read, raw, directory])} of
        {{ok, #file_info{type = directory, uid = Uid}}, {ok, Dir}} ->
            try
                recover_entries(Path, Temp, Release, Uid, Dir)
            after
                file:close(Dir)
            end;
        {_, {ok, Dir}} ->
            _ = file:close(Dir),
            {error, inaccessible};
        _ ->
            {error, inaccessible}
    end.

recover_entries(Path, Temp, Release, Uid, Dir) ->
    case file:read_link_info(Temp) of
        {error, enoent} ->
            case opendsc_alarm_history_path:validate(Path, Release) of
                ok -> {ok, clean};
                {error, _} = Error -> Error
            end;
        {ok, #file_info{type = regular, uid = Uid, mode = Mode} = TempInfo} when
            Mode band 8#7777 =:= 8#600
        ->
            recover_link(Path, Temp, TempInfo, Uid, Dir);
        _ ->
            {error, invalid_creation_artifact}
    end.

recover_link(Path, Temp, #file_info{links = 1}, _Uid, Dir) ->
    case file:read_link_info(Path) of
        {error, enoent} -> remove_created_temp(Temp, Dir);
        _ -> {error, creation_conflict}
    end;
recover_link(Path, Temp, #file_info{links = 2} = TempInfo, Uid, Dir) ->
    case file:read_link_info(Path) of
        {ok, #file_info{type = regular, uid = Uid, links = 2, mode = Mode} = Current} when
            Mode band 8#7777 =:= 8#600
        ->
            case same_file(TempInfo, Current) of
                true ->
                    case empty_history(Path) of
                        ok -> remove_created_temp(Temp, Dir);
                        {error, _} = Error -> Error
                    end;
                false ->
                    {error, creation_conflict}
            end;
        _ ->
            {error, creation_conflict}
    end;
recover_link(_, _, _, _, _) ->
    {error, invalid_creation_artifact}.

same_file(#file_info{major_device = Major, minor_device = Minor, inode = Inode}, #file_info{
    major_device = Major, minor_device = Minor, inode = Inode
}) ->
    true;
same_file(_, _) ->
    false.

empty_history(Path) ->
    case file:open(Path, [read, raw, binary]) of
        {ok, File} ->
            try
                case opendsc_alarm_history_scan:scan(File, 1) of
                    {ok, #{count := 0, last_sequence := undefined}} -> ok;
                    _ -> {error, invalid_creation_history}
                end
            after
                file:close(File)
            end;
        {error, Reason} ->
            {error, {open_creation_history, Reason}}
    end.

remove_created_temp(Temp, Dir) ->
    case file:delete(Temp) of
        ok ->
            case file:sync(Dir) of
                ok -> {ok, recovered};
                {error, Reason} -> {error, {creation_recovery_sync, Reason}}
            end;
        {error, Reason} ->
            {error, {creation_recovery_cleanup, Reason}}
    end.

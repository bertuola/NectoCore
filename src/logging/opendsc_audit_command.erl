-module(opendsc_audit_command).
-moduledoc """
Bounded, shell-free execution of read-only audit journal queries.

Production execution is restricted to fixed journalctl JSON options, the
persistent `opendsc-audit` directory, trusted service/UID selectors, optional
correlation/PID/cursor selectors and an oldest-first limit of at most 101.
Destructive options, alternative namespaces and default-journal queries are
rejected before execution. Each query first checks protected root-owned
directories and all retained journal files for readability, ownership, regular
single-link type, restricted permissions and the native header, then runs
bounded journalctl integrity verification. Callers still decode trusted journal
records; successful command exit is not receipt or synchronization.

## Configuration

This module reads no configuration. The caller supplies one absolute monotonic
millisecond deadline at most 300000 ms away. GNU `/usr/bin/timeout` supervises
the fixed `/usr/bin/journalctl` process group. Output is capped at 1048576 bytes.
No shell, pager, command interpolation or application log file is used.
The store must contain 1-128 journal files. Missing, unreadable or damaged
stores fail explicitly; an empty filtered query is not a store-health probe.
Introduced in 0.1.0. F15 addition.
""".
-include_lib("kernel/include/file.hrl").
-export([query/2]).
-ifdef(TEST).
-export([run_test/3, check_store_test/2]).
-endif.

-define(MAX_OUTPUT, 1048576).
-define(FIELDS,
    "MESSAGE,__CURSOR,_UID,_PID,_SYSTEMD_UNIT,"
    "OPENDSC_AUDIT_EVENT_ID,OPENDSC_AUDIT_OPERATION_ID"
).

-doc "Run a structurally restricted persistent-audit JSON query under one deadline; return bounded output or a payload-free failure. Introduced in 0.1.0.".
-spec query(term(), term()) -> {ok, binary()} | {error, atom()}.
query(Args, Deadline) when is_list(Args), length(Args) =< 16 ->
    case valid_args(Args, #{}) of
        true -> query_store(Args, Deadline);
        false -> {error, invalid_request}
    end;
query(_, _) ->
    {error, invalid_request}.

-ifdef(TEST).
-doc "Exercise command supervision with an injected executable only in test builds. Introduced in 0.1.0.".
-spec run_test(string(), [string()], term()) -> {ok, binary()} | {error, atom()}.
run_test(Command, Args, Deadline) when is_integer(Deadline) ->
    run(Command, Args, Deadline);
run_test(_, _, _) ->
    {error, invalid_request}.

-doc "Check isolated test-store ownership, permissions, readability and native headers with an injected owner; production always requires root and protected ancestors. Full integrity verification remains in query/2. Introduced in 0.1.0.".
-spec check_store_test(file:filename(), non_neg_integer()) -> ok | {error, audit_failure}.
check_store_test(Directory, Uid) ->
    check_store(Directory, Uid).
-endif.

query_store(Args, Deadline) when is_integer(Deadline) ->
    case Deadline - erlang:monotonic_time(millisecond) of
        Wait when Wait =< 0 -> {error, audit_timeout};
        Wait when Wait =< 300000 ->
            Directory = directory(Args),
            case
                lists:all(
                    fun(Path) -> protected_directory(Path, 0) end,
                    ["/", "/var", "/var/log", "/var/log/journal"]
                )
            of
                true ->
                    case check_store(Directory, 0) of
                        ok -> verify_and_query(Directory, Args, Deadline);
                        {error, _} = Error -> Error
                    end;
                false ->
                    {error, audit_failure}
            end;
        _ ->
            {error, invalid_request}
    end;
query_store(_, _) ->
    {error, invalid_request}.

verify_and_query(Directory, Args, Deadline) ->
    Verify = ["--verify", "--quiet", "--no-pager", "--directory=" ++ Directory],
    case run("/usr/bin/journalctl", Verify, Deadline) of
        {ok, <<>>} -> run("/usr/bin/journalctl", Args, Deadline);
        {ok, _} -> {error, audit_failure};
        {error, _} = Error -> Error
    end.

directory(["--directory=" ++ Directory | _]) -> Directory;
directory([_ | Rest]) -> directory(Rest).

check_store(Directory, Uid) ->
    case protected_directory(Directory, Uid) of
        true ->
            case file:list_dir(Directory) of
                {ok, Names} when length(Names) =< 256 ->
                    Journals = [
                        filename:join(Directory, Name)
                     || Name <- Names,
                        filename:extension(Name) =:= ".journal" orelse
                            filename:extension(Name) =:= ".journal~"
                    ],
                    case
                        length(Journals) > 0 andalso length(Journals) =< 128 andalso
                            lists:all(fun(Path) -> readable_journal(Path, Uid) end, Journals)
                    of
                        true -> ok;
                        false -> {error, audit_failure}
                    end;
                _ ->
                    {error, audit_failure}
            end;
        false ->
            {error, audit_failure}
    end.

protected_directory(Path, Uid) ->
    case file:read_link_info(Path) of
        {ok, #file_info{type = directory, uid = Uid, mode = Mode}} ->
            Mode band 8#022 =:= 0;
        _ ->
            false
    end.

readable_journal(Path, Uid) ->
    case file:read_link_info(Path) of
        {ok, #file_info{type = regular, uid = Uid, mode = Mode, links = 1} = Info} when
            Mode band 8#7137 =:= 0
        ->
            case file:open(Path, [read, raw, binary]) of
                {ok, File} ->
                    try
                        case {file:read_file_info(File), file:read(File, 8)} of
                            {
                                {ok, #file_info{
                                    inode = Inode,
                                    major_device = Device,
                                    type = regular,
                                    uid = Uid,
                                    mode = Mode,
                                    links = 1
                                }},
                                {ok, <<"LPKSHHRH">>}
                            } ->
                                Inode =:= Info#file_info.inode andalso
                                    Device =:= Info#file_info.major_device;
                            _ ->
                                false
                        end
                    after
                        file:close(File)
                    end;
                _ ->
                    false
            end;
        _ ->
            false
    end.

valid_args([], Seen) ->
    Required = [quiet, pager, all, output, fields, directory, uid, unit, identifier, lines],
    lists:all(fun(Key) -> maps:is_key(Key, Seen) end, Required) andalso
        not (maps:is_key(cursor, Seen) andalso maps:is_key(after_cursor, Seen));
valid_args([Arg | Rest], Seen) when is_list(Arg), length(Arg) =< 8192 ->
    case lists:all(fun(C) -> is_integer(C) andalso C >= 32 andalso C =< 126 end, Arg) of
        true ->
            case argument(Arg) of
                invalid -> false;
                Key -> not maps:is_key(Key, Seen) andalso valid_args(Rest, Seen#{Key => true})
            end;
        false ->
            false
    end;
valid_args(_, _) ->
    false.

argument("--quiet") ->
    quiet;
argument("--no-pager") ->
    pager;
argument("--all") ->
    all;
argument("--output=json") ->
    output;
argument("--output-fields=" ++ ?FIELDS) ->
    fields;
argument("_SYSTEMD_UNIT=opendsc.service") ->
    unit;
argument("SYSLOG_IDENTIFIER=opendsc-audit") ->
    identifier;
argument(Arg) ->
    case binary:split(list_to_binary(Arg), <<"=">>) of
        [<<"--directory">>, <<"/var/log/journal/", Machine:32/binary, ".opendsc-audit">>] ->
            select(directory, hex_id(Machine));
        [<<"_UID">>, Value] ->
            select(uid, decimal(Value, 0, 16#FFFFFFFF));
        [<<"_PID">>, Value] ->
            select(pid, decimal(Value, 1, 16#FFFFFFFF));
        [<<"OPENDSC_AUDIT_EVENT_ID">>, Value] ->
            select(event_id, hex_id(Value));
        [<<"OPENDSC_AUDIT_OPERATION_ID">>, Value] ->
            select(operation_id, hex_id(Value));
        [<<"--lines">>, <<"+", Value/binary>>] ->
            select(lines, decimal(Value, 1, 101));
        [<<"--cursor">>, Value] ->
            select(cursor, byte_size(Value) > 0 andalso byte_size(Value) =< 4096);
        [<<"--after-cursor">>, Value] ->
            select(after_cursor, byte_size(Value) > 0 andalso byte_size(Value) =< 4096);
        _ ->
            invalid
    end.

select(Key, true) -> Key;
select(_, false) -> invalid.

hex_id(Value) when byte_size(Value) =:= 32 ->
    lists:all(
        fun(C) -> (C >= $0 andalso C =< $9) orelse (C >= $a andalso C =< $f) end,
        binary_to_list(Value)
    );
hex_id(_) ->
    false.

decimal(Value, Minimum, Maximum) when byte_size(Value) > 0, byte_size(Value) =< 10 ->
    case lists:all(fun(C) -> C >= $0 andalso C =< $9 end, binary_to_list(Value)) of
        true ->
            Number = binary_to_integer(Value),
            Number >= Minimum andalso Number =< Maximum andalso integer_to_binary(Number) =:= Value;
        false ->
            false
    end;
decimal(_, _, _) ->
    false.

run(Command, Args, Deadline) ->
    case Deadline - erlang:monotonic_time(millisecond) of
        Wait when Wait =< 0 -> {error, audit_timeout};
        Wait when Wait =< 300000 -> launch(Command, Args, Deadline, Wait);
        _ -> {error, invalid_request}
    end.

launch(Command, Args, Deadline, Wait) ->
    Duration = lists:flatten(io_lib:format("~B.~3..0Bs", [Wait div 1000, Wait rem 1000])),
    try
        open_port(
            {spawn_executable, "/usr/bin/timeout"},
            [
                {args, ["--signal=KILL", Duration, Command | Args]},
                {env, [{"LC_ALL", "C"}]},
                binary,
                exit_status,
                stderr_to_stdout
            ]
        )
    of
        Port ->
            try
                collect(Port, Deadline, [], 0)
            after
                case erlang:port_info(Port) of
                    undefined -> ok;
                    _ -> erlang:port_close(Port)
                end
            end
    catch
        error:badarg -> {error, audit_failure};
        error:system_limit -> {error, audit_failure};
        error:enoent -> {error, audit_failure};
        error:eacces -> {error, audit_failure}
    end.

collect(Port, Deadline, Chunks, Size) ->
    case Deadline - erlang:monotonic_time(millisecond) of
        Wait when Wait > 0 ->
            receive
                {Port, {data, Bytes}} when Size + byte_size(Bytes) =< ?MAX_OUTPUT ->
                    collect(Port, Deadline, [Bytes | Chunks], Size + byte_size(Bytes));
                {Port, {data, _}} ->
                    {error, audit_output_too_large};
                {Port, {exit_status, 0}} ->
                    case Deadline > erlang:monotonic_time(millisecond) of
                        true -> {ok, iolist_to_binary(lists:reverse(Chunks))};
                        false -> {error, audit_timeout}
                    end;
                {Port, {exit_status, Status}} when Status =:= 124; Status =:= 137 ->
                    {error, audit_timeout};
                {Port, {exit_status, _}} ->
                    {error, audit_failure}
            after Wait -> {error, audit_timeout}
            end;
        _ ->
            {error, audit_timeout}
    end.

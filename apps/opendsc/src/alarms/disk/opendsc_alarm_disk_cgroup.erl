-module(opendsc_alarm_disk_cgroup).
-moduledoc <<
    "Verify the systemd user-service cgroup that owns the disk sampler.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration. The caller supplies the stable sampler lock path and expected Linux UID.\n"
>>.
-export([unit_name/1, service_path/3, contains_pid/2, verify/3]).
-define(MAX_PROCS, 65536).

-doc "Derive the sampler service unit from its stable lock path. Introduced in F5 (unreleased).".
-spec unit_name(file:filename_all()) -> string().
unit_name(Lock) ->
    Name = unicode:characters_to_binary(Lock),
    "opendsc-disk-" ++ binary_to_list(binary:encode_hex(crypto:hash(sha256, Name))).

-doc "Validate a unified cgroup against the expected user and sampler unit. Introduced in F5 (unreleased).".
-spec service_path(term(), non_neg_integer(), string()) ->
    {ok, binary()} | {error, invalid_cgroup}.
service_path(Content, Uid, Unit) when
    is_binary(Content), is_integer(Uid), Uid >= 0, is_list(Unit)
->
    User = integer_to_binary(Uid),
    Expected =
        <<"/user.slice/user-", User/binary, ".slice/user@", User/binary, ".service/app.slice/",
            (list_to_binary(Unit))/binary, ".service">>,
    case Content =:= <<"0::", Expected/binary, "\n">> of
        true -> {ok, Expected};
        false -> {error, invalid_cgroup}
    end;
service_path(_, _, _) ->
    {error, invalid_cgroup}.

-doc "Check a bounded cgroup process list for an exact process ID. Introduced in F5 (unreleased).".
-spec contains_pid(term(), term()) -> boolean().
contains_pid(Content, Pid) when
    is_binary(Content), byte_size(Content) =< ?MAX_PROCS, is_integer(Pid), Pid > 0
->
    Lines = binary:split(Content, <<"\n">>, [global]),
    case lists:reverse(Lines) of
        [<<>> | Reversed] ->
            Ids = lists:reverse(Reversed),
            Ids =/= [] andalso lists:all(fun digits/1, Ids) andalso
                lists:member(integer_to_binary(Pid), Ids);
        _ ->
            false
    end;
contains_pid(_, _) ->
    false.

-doc "Verify a process is listed in the expected systemd sampler service cgroup. Introduced in F5 (unreleased).".
-spec verify(pos_integer(), non_neg_integer(), file:filename_all()) ->
    ok | {error, invalid_cgroup}.
verify(Pid, Uid, Lock) when is_integer(Pid), Pid > 0 ->
    Proc = filename:join(["/proc", integer_to_list(Pid), "cgroup"]),
    case read_bounded(Proc) of
        {ok, Content} ->
            case service_path(Content, Uid, unit_name(Lock)) of
                {ok, Path} ->
                    File = binary_to_list(<<"/sys/fs/cgroup", Path/binary, "/cgroup.procs">>),
                    case read_bounded(File) of
                        {ok, Procs} ->
                            case contains_pid(Procs, Pid) of
                                true -> ok;
                                false -> {error, invalid_cgroup}
                            end;
                        error ->
                            {error, invalid_cgroup}
                    end;
                {error, _} = Error ->
                    Error
            end;
        error ->
            {error, invalid_cgroup}
    end;
verify(_, _, _) ->
    {error, invalid_cgroup}.

digits(<<>>) -> false;
digits(Value) -> lists:all(fun(C) -> C >= $0 andalso C =< $9 end, binary_to_list(Value)).

read_bounded(Path) ->
    case file:open(Path, [read, raw, binary]) of
        {ok, File} ->
            try
                read_bounded(File, [], 0)
            after
                file:close(File)
            end;
        {error, _} ->
            error
    end.

read_bounded(File, Chunks, Size) ->
    case file:read(File, min(4096, ?MAX_PROCS + 1 - Size)) of
        eof ->
            {ok, iolist_to_binary(lists:reverse(Chunks))};
        {ok, Data} when Size + byte_size(Data) =< ?MAX_PROCS ->
            read_bounded(File, [Data | Chunks], Size + byte_size(Data));
        _ ->
            error
    end.

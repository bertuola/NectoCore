#!/usr/bin/env escript
-mode(compile).
-include_lib("kernel/include/file.hrl").

main([Path]) ->
    try
        normalize(Path),
        io:format("Normalized backup escript archive timestamps.~n")
    catch
        Class:Reason ->
            io:format(
                standard_error,
                "Backup escript normalization failed: ~tp:~tp~n",
                [Class, Reason]
            ),
            halt(1)
    end;
main(_) ->
    io:format(standard_error, "Usage: normalize_backup_escript.escript <escript>~n", []),
    halt(2).

normalize(Path) ->
    {ok, #file_info{type = regular, mode = Mode}} = file:read_link_info(Path),
    {ok, Sections} = escript:extract(Path, []),
    [{archive, Archive}] = [Section || Section = {archive, _} <- Sections],
    Headers = [Section || Section <- Sections, element(1, Section) =/= archive],
    true = lists:all(
        fun
            ({shebang, _}) -> true;
            ({comment, _}) -> true;
            ({emu_args, _}) -> true;
            (_) -> false
        end,
        Headers
    ),
    {ok, Files0} = zip:foldl(fun canonical_file/4, [], {Path, Archive}),
    Files = lists:sort(Files0),
    Names = [Name || {Name, _, _} <- Files],
    true = Names =/= [],
    true = length(Names) =:= length(lists:usort(Names)),
    {ok, Normalized} = escript:create(binary, Headers ++ [{archive, Files, [memory]}]),
    replace_verified(Path, Normalized, Mode, Files).

canonical_file(Name, GetInfo, GetBin, Acc) ->
    Info = GetInfo(),
    #file_info{type = regular} = Info,
    true = valid_archive_name(Name),
    Data = GetBin(),
    FixedTime = {{1980, 1, 1}, {0, 0, 0}},
    CanonicalInfo = Info#file_info{mtime = FixedTime, atime = FixedTime, ctime = FixedTime},
    [{Name, Data, CanonicalInfo} | Acc].

valid_archive_name(Name) when is_list(Name), Name =/= [] ->
    filename:pathtype(Name) =:= relative andalso
        not lists:member("..", filename:split(Name)) andalso
        not lists:member("", filename:split(Name));
valid_archive_name(_) ->
    false.

replace_verified(Path, Normalized, Mode, ExpectedFiles) ->
    Temp = Path ++ ".normalized-" ++ os:getpid() ++ "-" ++
        integer_to_list(erlang:unique_integer([positive])),
    try
        ok = file:write_file(Temp, Normalized, [exclusive]),
        ok = file:change_mode(Temp, Mode band 8#777),
        {ok, Sections} = escript:extract(Temp, []),
        [{archive, Archive}] = [Section || Section = {archive, _} <- Sections],
        {ok, ActualFiles} = zip:foldl(
            fun(Name, _GetInfo, GetBin, Acc) -> [{Name, GetBin()} | Acc] end,
            [],
            {Temp, Archive}
        ),
        ExpectedContents = lists:sort([{Name, Data} || {Name, Data, _} <- ExpectedFiles]),
        true = lists:sort(ActualFiles) =:= ExpectedContents,
        ok = file:rename(Temp, Path)
    after
        case file:read_link_info(Temp) of
            {error, enoent} -> ok;
            {ok, _} -> ok = file:delete(Temp);
            {error, Reason} -> erlang:error({temporary_file_check_failed, Reason})
        end
    end.

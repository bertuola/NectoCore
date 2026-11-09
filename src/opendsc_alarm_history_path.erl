-module(opendsc_alarm_history_path).
-moduledoc <<
    "Validate Linux history paths outside the immutable release tree.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration. The history file and release root paths are supplied by the caller.\n"
>>.
-include_lib("kernel/include/file.hrl").
-export([validate/2, validate_syntax/1]).

-doc "Check history path syntax without accessing the filesystem. Introduced in F5 (unreleased).".
-spec validate_syntax(term()) -> ok | {error, invalid_path}.
validate_syntax(Path) ->
    case path_chars(Path) of
        {ok, Chars} ->
            case absolute_components(Chars) of
                {ok, _} -> ok;
                _ -> {error, invalid_path}
            end;
        _ ->
            {error, invalid_path}
    end.

-doc "Check Linux history paths and private parent/file permissions. Introduced in F5 (unreleased).".
-spec validate(term(), term()) ->
    ok
    | {error,
        unsupported_platform
        | invalid_path
        | inside_release
        | symlink_path
        | hardlink_path
        | insecure_permissions
        | insecure_ancestor
        | ambiguous_mount
        | inaccessible}.
validate(Path, ReleaseRoot) ->
    case os:type() of
        {unix, linux} -> validate_linux(Path, ReleaseRoot);
        _ -> {error, unsupported_platform}
    end.

validate_linux(Path, ReleaseRoot) ->
    case {path_chars(Path), path_chars(ReleaseRoot)} of
        {{ok, History}, {ok, Release}} ->
            case {absolute_components(History), release_components(Release)} of
                {{ok, Components}, {ok, ReleaseComponents}} ->
                    case release_info(ReleaseComponents, "/") of
                        {ok, Info} ->
                            case check_components(Components, identity(Info)) of
                                ok ->
                                    opendsc_alarm_history_mount:validate(
                                        History,
                                        filename:join(["/" | ReleaseComponents])
                                    );
                                {error, _} = Error ->
                                    Error
                            end;
                        {error, _} = Error ->
                            Error
                    end;
                _ ->
                    {error, invalid_path}
            end;
        _ ->
            {error, invalid_path}
    end.

path_chars(Value) when is_binary(Value) ->
    case unicode:characters_to_list(Value) of
        Chars when is_list(Chars) -> path_chars(Chars);
        _ -> error
    end;
path_chars(Value) when is_list(Value), Value =/= [] ->
    case
        lists:all(fun(C) -> is_integer(C) andalso C > 0 andalso C =< 16#10FFFF end, Value) andalso
            is_binary(unicode:characters_to_binary(Value))
    of
        true -> {ok, Value};
        false -> error
    end;
path_chars(_) ->
    error.

absolute_components(Path) ->
    case {filename:pathtype(Path), filename:split(Path)} of
        {absolute, ["/" | Rest]} when Rest =/= [] ->
            case lists:member("..", Rest) orelse lists:member(".", Rest) of
                true -> error;
                false -> {ok, Rest}
            end;
        _ ->
            error
    end.

release_components("/") -> {ok, []};
release_components(Path) -> absolute_components(Path).

release_info([], Path) ->
    case file:read_link_info(Path) of
        {ok, #file_info{type = directory} = Info} -> {ok, Info};
        {ok, #file_info{type = symlink}} -> {error, symlink_path};
        _ -> {error, inaccessible}
    end;
release_info([Name | Rest], Parent) ->
    Path = filename:join(Parent, Name),
    case file:read_link_info(Path) of
        {ok, #file_info{type = directory}} -> release_info(Rest, Path);
        {ok, #file_info{type = symlink}} -> {error, symlink_path};
        _ -> {error, inaccessible}
    end.

check_components(Components, ReleaseIdentity) ->
    case {file:read_link_info("/"), effective_uid()} of
        {{ok, #file_info{type = directory} = Root}, {ok, Uid}} ->
            case identity(Root) =:= ReleaseIdentity of
                true ->
                    {error, inside_release};
                false ->
                    case trusted_ancestor(Root, Uid) of
                        true -> check_components(Components, "/", ReleaseIdentity, Uid);
                        false -> {error, insecure_ancestor}
                    end
            end;
        _ ->
            {error, inaccessible}
    end.

check_components([Name], Parent, _, Uid) ->
    case file:read_link_info(Parent) of
        {ok, #file_info{type = directory} = Info} ->
            case private(Info, Uid, 8#700) of
                true -> check_file(filename:join(Parent, Name), Uid);
                false -> {error, insecure_permissions}
            end;
        _ ->
            {error, inaccessible}
    end;
check_components([Name | Rest], Parent, ReleaseIdentity, Uid) ->
    Path = filename:join(Parent, Name),
    case file:read_link_info(Path) of
        {ok, #file_info{type = directory} = Info} ->
            case identity(Info) =:= ReleaseIdentity of
                true ->
                    {error, inside_release};
                false when length(Rest) =:= 1 ->
                    check_components(Rest, Path, ReleaseIdentity, Uid);
                false ->
                    case trusted_ancestor(Info, Uid) of
                        true -> check_components(Rest, Path, ReleaseIdentity, Uid);
                        false -> {error, insecure_ancestor}
                    end
            end;
        {ok, #file_info{type = symlink}} ->
            {error, symlink_path};
        _ ->
            {error, inaccessible}
    end.

check_file(Path, Uid) ->
    case file:read_link_info(Path) of
        {ok, #file_info{type = regular, links = 1} = Info} ->
            case private(Info, Uid, 8#600) of
                true -> ok;
                false -> {error, insecure_permissions}
            end;
        {ok, #file_info{type = regular}} ->
            {error, hardlink_path};
        {ok, #file_info{type = symlink}} ->
            {error, symlink_path};
        {error, enoent} ->
            ok;
        _ ->
            {error, inaccessible}
    end.

trusted_ancestor(#file_info{uid = Owner, mode = Mode}, Uid) ->
    (Owner =:= 0 orelse Owner =:= Uid) andalso
        (Mode band 8#022 =:= 0 orelse Mode band 8#1000 =/= 0).

private(#file_info{uid = Uid, mode = Mode}, Uid, Expected) ->
    Mode band 8#7777 =:= Expected;
private(_, _, _) ->
    false.

effective_uid() ->
    case file:open("/proc/self/status", [read, raw, binary]) of
        {ok, File} ->
            try
                case file:read(File, 65536) of
                    {ok, Status} ->
                        case
                            re:run(Status, <<"(?:^|\\n)Uid:\\s+\\d+\\s+(\\d+)">>, [
                                {capture, [1], binary}
                            ])
                        of
                            {match, [Uid]} -> {ok, binary_to_integer(Uid)};
                            nomatch -> {error, inaccessible}
                        end;
                    _ ->
                        {error, inaccessible}
                end
            after
                file:close(File)
            end;
        {error, _} ->
            {error, inaccessible}
    end.

identity(#file_info{major_device = Major, minor_device = Minor, inode = Inode}) ->
    {Major, Minor, Inode}.

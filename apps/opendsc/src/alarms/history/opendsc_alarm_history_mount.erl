-module(opendsc_alarm_history_mount).
-moduledoc <<
    "Reject history paths backed by the Linux release tree.\n\n",
    "## Configuration\n\n",
    "This module reads no configuration. The caller supplies absolute, symlink-free paths and fixed mount topology.\n"
>>.
-export([validate/2, check/3]).
-define(MAX_MOUNTINFO, 8388608).

-doc "Check current Linux mount topology, failing closed when it is unavailable. Introduced in F5 (unreleased).".
-spec validate(file:filename_all(), file:filename_all()) -> ok | {error, atom()}.
validate(HistoryDirectory, ReleaseRoot) ->
    case file:open("/proc/self/mountinfo", [read, raw, binary]) of
        {ok, File} ->
            try
                case read_bounded(File, [], 0) of
                    {ok, Data} ->
                        check(
                            unicode:characters_to_binary(HistoryDirectory),
                            unicode:characters_to_binary(ReleaseRoot),
                            Data
                        );
                    error ->
                        {error, ambiguous_mount}
                end
            after
                file:close(File)
            end;
        {error, _} ->
            {error, ambiguous_mount}
    end.

-doc "Check Linux mountinfo bytes against an external history path and release path. Introduced in F5 (unreleased).".
-spec check(binary(), binary(), binary()) -> ok | {error, atom()}.
check(History, Release, Data) when
    is_binary(History), is_binary(Release), is_binary(Data), byte_size(Data) =< ?MAX_MOUNTINFO
->
    case {valid_path(History), valid_path(Release), parse(Data)} of
        {true, true, {ok, Mounts}} -> check_mounts(History, Release, Mounts);
        _ -> {error, ambiguous_mount}
    end;
check(_, _, _) ->
    {error, ambiguous_mount}.

read_bounded(File, Parts, Size) ->
    case file:read(File, 16384) of
        eof ->
            {ok, iolist_to_binary(lists:reverse(Parts))};
        {ok, Bytes} when Size + byte_size(Bytes) =< ?MAX_MOUNTINFO ->
            read_bounded(File, [Bytes | Parts], Size + byte_size(Bytes));
        _ ->
            error
    end.

parse(Data) ->
    case binary:split(Data, <<"\n">>, [global]) of
        Lines when length(Lines) =< 65537 -> parse_lines(Lines, []);
        _ -> error
    end.

parse_lines([<<>>], Mounts) when Mounts =/= [] ->
    {ok, Mounts};
parse_lines([Line | Rest], Mounts) when Line =/= <<>> ->
    case parse_line(Line) of
        {ok, Mount} -> parse_lines(Rest, [Mount | Mounts]);
        error -> error
    end;
parse_lines(_, _) ->
    error.

parse_line(Line) ->
    case binary:split(Line, <<" - ">>, [global]) of
        [Before, After] ->
            case
                {binary:split(Before, <<" ">>, [global]), binary:split(After, <<" ">>, [global])}
            of
                {[Id, Parent, Device, Root0, Point0, Options | _], [Fs, Source, Super | _]} when
                    Options =/= <<>>, Fs =/= <<>>, Source =/= <<>>, Super =/= <<>>
                ->
                    case
                        {
                            digits(Id),
                            digits(Parent),
                            device(Device),
                            unescape(Root0),
                            unescape(Point0)
                        }
                    of
                        {true, true, true, {ok, Root}, {ok, Point}} ->
                            case valid_mount_root(Fs, Root) andalso valid_path(Point) of
                                true -> {ok, #{device => Device, root => Root, point => Point}};
                                false -> error
                            end;
                        _ ->
                            error
                    end;
                _ ->
                    error
            end;
        _ ->
            error
    end.

valid_mount_root(<<"nsfs">>, Root) ->
    valid_namespace_root(Root) orelse valid_path(Root);
valid_mount_root(_, Root) ->
    valid_path(Root).

valid_namespace_root(<<"net:[", Rest/binary>>) ->
    valid_namespace_root_id(Rest);
valid_namespace_root(<<"mnt:[", Rest/binary>>) ->
    valid_namespace_root_id(Rest);
valid_namespace_root(_) ->
    false.

valid_namespace_root_id(Rest) when byte_size(Rest) > 0 ->
    case binary:last(Rest) of
        $] -> digits(binary:part(Rest, 0, byte_size(Rest) - 1));
        _ -> false
    end;
valid_namespace_root_id(_) ->
    false.

digits(<<>>) -> false;
digits(Value) -> lists:all(fun(C) -> C >= $0 andalso C =< $9 end, binary_to_list(Value)).

device(Value) ->
    case binary:split(Value, <<":">>, [global]) of
        [Major, Minor] -> digits(Major) andalso digits(Minor);
        _ -> false
    end.

unescape(Value) -> unescape(Value, []).
unescape(<<>>, Parts) -> {ok, iolist_to_binary(lists:reverse(Parts))};
unescape(<<"\\040", Rest/binary>>, Parts) -> unescape(Rest, [<<" ">> | Parts]);
unescape(<<"\\011", Rest/binary>>, Parts) -> unescape(Rest, [<<"\t">> | Parts]);
unescape(<<"\\012", Rest/binary>>, Parts) -> unescape(Rest, [<<"\n">> | Parts]);
unescape(<<"\\134", Rest/binary>>, Parts) -> unescape(Rest, [<<"\\">> | Parts]);
unescape(<<$\\, _/binary>>, _) -> error;
unescape(<<Char, Rest/binary>>, Parts) -> unescape(Rest, [<<Char>> | Parts]).

valid_path(<<"/">>) ->
    true;
valid_path(<<"/", Rest/binary>> = Path) when byte_size(Rest) > 0 ->
    binary:last(Path) =/= $/ andalso
        lists:all(
            fun(Part) -> Part =/= <<>> andalso Part =/= <<".">> andalso Part =/= <<"..">> end,
            binary:split(Rest, <<"/">>, [global])
        );
valid_path(_) ->
    false.

check_mounts(History, Release, Mounts) ->
    Relevant = [
        M
     || #{point := Point} = M <- Mounts,
        under(History, Point) orelse under(Release, Point) orelse under(Point, Release)
    ],
    Points = [Point || #{point := Point} <- Relevant],
    case
        length(Points) =:= length(lists:usort(Points)) andalso
            lists:all(fun(#{root := Root}) -> valid_path(Root) end, Relevant)
    of
        false ->
            {error, ambiguous_mount};
        true ->
            case {covering(History, Relevant), covering(Release, Relevant)} of
                {{ok, HistoryMount}, {ok, ReleaseMount}} ->
                    HistoryBacking = backing(History, HistoryMount),
                    ReleaseBacking = backing(Release, ReleaseMount),
                    Nested = [
                        {Device, Root}
                     || #{point := Point, device := Device, root := Root} <- Relevant,
                        under(Point, Release)
                    ],
                    case
                        lists:any(fun(Prefix) -> backed_by(HistoryBacking, Prefix) end, [
                            ReleaseBacking | Nested
                        ])
                    of
                        true -> {error, inside_release};
                        false -> ok
                    end;
                _ ->
                    {error, ambiguous_mount}
            end
    end.

covering(Path, Mounts) ->
    case [M || #{point := Point} = M <- Mounts, under(Path, Point)] of
        [] ->
            error;
        Matches ->
            {ok,
                lists:foldl(
                    fun(#{point := Point} = Mount, #{point := Best} = Current) ->
                        case byte_size(Point) > byte_size(Best) of
                            true -> Mount;
                            false -> Current
                        end
                    end,
                    hd(Matches),
                    tl(Matches)
                )}
    end.

backing(Path, #{point := Point, root := Root, device := Device}) ->
    Suffix =
        case Point of
            <<"/">> ->
                case Path of
                    <<"/">> -> <<>>;
                    _ -> Path
                end;
            _ ->
                binary:part(Path, byte_size(Point), byte_size(Path) - byte_size(Point))
        end,
    Full =
        case {Root, Suffix} of
            {<<"/">>, <<>>} -> <<"/">>;
            {<<"/">>, _} -> Suffix;
            {_, _} -> <<Root/binary, Suffix/binary>>
        end,
    {Device, Full}.

backed_by({Device, Path}, {Device, Prefix}) -> under(Path, Prefix);
backed_by(_, _) -> false.

under(<<"/", _/binary>>, <<"/">>) ->
    true;
under(Path, Prefix) when Path =:= Prefix -> true;
under(Path, Prefix) when byte_size(Path) > byte_size(Prefix) ->
    Size = byte_size(Prefix),
    case Path of
        <<Prefix:Size/binary, $/, _/binary>> -> true;
        _ -> false
    end;
under(_, _) ->
    false.

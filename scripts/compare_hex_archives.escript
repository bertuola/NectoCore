#!/usr/bin/env escript
-mode(compile).
-include_lib("kernel/include/file.hrl").

main([First, Second]) ->
    try
        {FirstHash, FirstEntries, Version} = archive(First),
        {SecondHash, SecondEntries, _SecondVersion} = archive(Second),
        case FirstEntries =:= SecondEntries of
            true ->
                Report = #{
                    <<"scope">> => <<"hex-archive-comparison-only">>,
                    <<"entry_count">> => length(FirstEntries),
                    <<"version">> => Version,
                    <<"normalized_sha256">> => digest(term_to_binary(FirstEntries)),
                    <<"archive_sha256">> => [FirstHash, SecondHash],
                    <<"complete_inventory">> => false,
                    <<"independent_provenance">> => false,
                    <<"audit_performed">> => false
                },
                io:format("~ts~n", [json:encode(Report)]);
            false ->
                io:format(standard_error, "Hex archive contents differ~n", []),
                halt(1)
        end
    catch
        throw:{hex_archive_error, Message} ->
            io:format(standard_error, "Hex archive comparison error: ~ts~n", [Message]),
            halt(2)
    end;
main(_) ->
    io:format(standard_error, "Expected two Hex archives~n", []),
    halt(2).

archive(Path) ->
    case file:read_link_info(Path) of
        {ok, #file_info{type = regular, size = Size}} when Size > 0, Size =< 33554432 ->
            case file:read_file(Path) of
                {ok, Bytes} when byte_size(Bytes) =:= Size ->
                    {Entries, Version} = zip_entries(Path, Bytes),
                    {digest(Bytes), Entries, Version};
                _ ->
                    fail("Cannot read stable archive")
            end;
        _ ->
            fail("Archive must be a nonempty regular file of at most 32 MiB")
    end.

zip_entries(Path, Bytes) ->
    CentralNames = central_names(Bytes),
    Result =
        try
            zip:foldl(fun entry/4, {0, 0, [], []}, {Path, Bytes})
        catch
            throw:{hex_archive_error, _} = Known -> throw(Known);
            throw:Reason0 -> fail(io_lib:format("Invalid archive: ~tp", [Reason0]));
            error:Reason0 -> fail(io_lib:format("Invalid archive: ~tp", [Reason0]))
        end,
    case Result of
        {ok, {Count, _, Entries0, Versions}} when Count > 0 ->
            Entries = lists:sort(Entries0),
            Names = [Name || {Name, _, _} <- Entries],
            check(length(Names) =:= length(lists:usort(Names)), "Duplicate archive path"),
            check(Names =:= lists:sort(CentralNames), "Archive directory entries differ"),
            check(lists:member(<<"hex/ebin/hex.app">>, Names), "Missing Hex application metadata"),
            case Versions of
                [Version] -> {Entries, Version};
                _ -> fail("Invalid Hex application metadata")
            end;
        {ok, _} ->
            fail("Empty archive");
        {error, Reason} ->
            fail(io_lib:format("Invalid archive: ~tp", [Reason]))
    end.

central_names(Bytes) ->
    Size = byte_size(Bytes),
    Start = max(0, Size - 65557),
    Tail = binary:part(Bytes, Start, Size - Start),
    Positions = [Start + P || {P, _} <- binary:matches(Tail, <<16#50, 16#4b, 5, 6>>)],
    Candidates = lists:filtermap(
        fun(Position) ->
            case binary:part(Bytes, Position, Size - Position) of
                <<16#06054b50:32/little, 0:16, 0:16, Count:16/little, Count:16/little,
                    CentralSize:32/little, CentralOffset:32/little, CommentSize:16/little,
                    Comment:CommentSize/binary>> when
                    Count > 0,
                    Count =< 10000,
                    CentralOffset + CentralSize =:= Position,
                    byte_size(Comment) =:= CommentSize
                ->
                    {true, {Count, CentralOffset, CentralSize}};
                _ ->
                    false
            end
        end,
        Positions
    ),
    case Candidates of
        [{Count, Offset, CentralSize}] ->
            Entries = central_entries(
                binary:part(Bytes, Offset, CentralSize), Count, Offset, Bytes, []
            ),
            Ranges = lists:sort([{Begin, End} || {_, Begin, End} <- Entries]),
            lists:foldl(
                fun({Begin, End}, PreviousEnd) ->
                    check(Begin >= PreviousEnd, "Overlapping ZIP entries"),
                    End
                end,
                0,
                Ranges
            ),
            [Name || {Name, _, _} <- Entries];
        _ ->
            fail("Invalid or ambiguous ZIP directory")
    end.

central_entries(<<>>, 0, _, _, Entries) ->
    Entries;
central_entries(
    <<16#02014b50:32/little, MadeBy:16/little, _Needed:16/little, Flags:16/little, Method:16/little,
        _Time:16/little, _Date:16/little, Crc:32/little, Compressed:32/little,
        Uncompressed:32/little, NameSize:16/little, ExtraSize:16/little, CommentSize:16/little,
        Disk:16/little, _Internal:16/little, External:32/little, LocalOffset:32/little,
        Name:NameSize/binary, _Extra:ExtraSize/binary, _Comment:CommentSize/binary, Rest/binary>>,
    Count,
    CentralOffset,
    Bytes,
    Entries
) when Count > 0 ->
    FileType = (External bsr 16) band 8#170000,
    check(
        MadeBy bsr 8 =:= 3 andalso
            (FileType =:= 0 orelse FileType =:= 8#100000) andalso
            External band 16 =:= 0 andalso Disk =:= 0 andalso
            (Flags band bnot 16#800) =:= 0 andalso
            (Method =:= 0 orelse Method =:= 8) andalso
            Compressed =/= 16#ffffffff andalso Uncompressed =/= 16#ffffffff andalso
            LocalOffset < CentralOffset,
        "Unsupported ZIP entry metadata"
    ),
    End = local_end(
        Bytes, LocalOffset, CentralOffset, Name, Flags, Method, Crc, Compressed, Uncompressed
    ),
    central_entries(Rest, Count - 1, CentralOffset, Bytes, [{Name, LocalOffset, End} | Entries]);
central_entries(_, _, _, _, _) ->
    fail("Invalid ZIP directory").

local_end(Bytes, Offset, CentralOffset, Name, Flags, Method, Crc, Compressed, Uncompressed) ->
    NameSize = byte_size(Name),
    case binary:part(Bytes, Offset, CentralOffset - Offset) of
        <<16#04034b50:32/little, _Needed:16/little, Flags:16/little, Method:16/little,
            _Time:16/little, _Date:16/little, Crc:32/little, Compressed:32/little,
            Uncompressed:32/little, NameSize:16/little, ExtraSize:16/little, Name:NameSize/binary,
            _Extra:ExtraSize/binary, _Data:Compressed/binary, _/binary>> ->
            Offset + 30 + NameSize + ExtraSize + Compressed;
        _ ->
            fail("ZIP local and central entries differ")
    end.

entry(Name, GetInfo, GetBin, {Count, Total, Entries, Versions}) ->
    Info = GetInfo(),
    check(valid_name(Name), "Invalid archive path"),
    case Info of
        #file_info{type = regular, size = Size, mode = Mode} when
            is_integer(Size), Size >= 0, Size =< 16777216, is_integer(Mode)
        ->
            check(Count < 10000 andalso Total + Size =< 67108864, "Archive exceeds limits"),
            Bytes = GetBin(),
            check(is_binary(Bytes) andalso byte_size(Bytes) =:= Size, "Invalid archive entry size"),
            NewVersions =
                case Name of
                    "hex/ebin/hex.app" -> [hex_version(Bytes) | Versions];
                    _ -> Versions
                end,
            {
                Count + 1,
                Total + Size,
                [
                    {unicode:characters_to_binary(Name), digest(Bytes), Mode band 8#111} | Entries
                ],
                NewVersions
            };
        _ ->
            fail("Unsupported archive entry")
    end.

hex_version(Bytes) when byte_size(Bytes) =< 65536 ->
    case erl_scan:string(binary_to_list(Bytes)) of
        {ok, Tokens, _} ->
            case erl_parse:parse_term(Tokens) of
                {ok, {application, hex, Properties}} when is_list(Properties) ->
                    case [V || {vsn, V} <- Properties] of
                        [Version] when is_list(Version) ->
                            check(
                                re:run(
                                    Version,
                                    "^[0-9]+\\.[0-9]+\\.[0-9]+$",
                                    [{capture, none}]
                                ) =:= match,
                                "Invalid Hex version"
                            ),
                            list_to_binary(Version);
                        _ ->
                            fail("Invalid Hex application version")
                    end;
                _ ->
                    fail("Invalid Hex application metadata")
            end;
        _ ->
            fail("Invalid Hex application metadata")
    end;
hex_version(_) ->
    fail("Hex application metadata exceeds size limit").

valid_name(Name) when is_list(Name), Name =/= [] ->
    Parts = string:split(Name, "/", all),
    case Parts of
        ["hex" | Rest] when Rest =/= [] ->
            lists:all(fun(Part) -> Part =/= [] andalso Part =/= "." andalso Part =/= ".." end, Rest) andalso
                lists:all(fun(C) -> C >= 32 andalso C =/= 127 andalso C =/= $\\ end, Name) andalso
                is_binary(unicode:characters_to_binary(Name));
        _ ->
            false
    end;
valid_name(_) ->
    false.

digest(Bytes) ->
    binary:encode_hex(crypto:hash(sha256, Bytes), lowercase).

check(true, _) -> ok;
check(false, Message) -> fail(Message).

fail(Message) -> throw({hex_archive_error, Message}).

#!/usr/bin/env escript
-mode(compile).
-include_lib("kernel/include/file.hrl").

main([RebarLock, MixInventory, ToolingLock, RebarCache, HexCache]) ->
    try
        lists:foreach(
            fun absolute_path/1, [RebarLock, MixInventory, ToolingLock, RebarCache, HexCache]
        ),
        Rebar = rebar_packages(RebarLock),
        Mix = mix_packages(MixInventory),
        reconcile_identities(Rebar, Mix),
        reconcile_tooling(ToolingLock, Rebar, Mix),
        verify_cache(RebarCache, Rebar, rebar),
        verify_cache(HexCache, Mix, hex),
        io:format("~ts~n", [json:encode(#{
            <<"rebar_packages">> => length(Rebar),
            <<"mix_packages">> => length(Mix),
            <<"runtime_lock_reconciled">> => true,
            <<"management_lock_reconciled">> => true,
            <<"rebar_cache_reconciled">> => true,
            <<"mix_cache_reconciled">> => true
        })])
    catch
        throw:{cache_error, Message} ->
            io:format(standard_error, "Project cache error: ~ts~n", [Message]),
            halt(2);
        error:Reason ->
            io:format(standard_error, "Invalid project cache input: ~tp~n", [Reason]),
            halt(2)
    end;
main(_) ->
    fail("Expected rebar.lock, Mix inventory, tooling.lock, rebar cache, and Hex cache paths").

rebar_packages(Path) ->
    {ok, Terms} = read_consult(Path),
    case Terms of
        [{"1.2.0", Entries}, Attributes] when is_list(Entries), is_list(Attributes) ->
            Names = [Name || {Name, {pkg, _, _}, _} <- Entries],
            case length(Names) =:= length(Entries) andalso
                length(Names) =:= length(lists:usort(Names))
            of
                true -> ok;
                false -> fail("Invalid or duplicate rebar.lock package identity")
            end,
            Inner = checksums(pkg_hash, Attributes, Names),
            Outer = checksums(pkg_hash_ext, Attributes, Names),
            [
                begin
                    {Name, {pkg, Package, Version}, _Level} = Entry,
                    package(
                        binary_to_list(Name),
                        binary_to_list(Package),
                        binary_to_list(Version),
                        maps:get(Name, Inner),
                        maps:get(Name, Outer)
                    )
                end
             || Entry = {_, {pkg, _, _}, _} <- Entries
            ];
        _ ->
            fail("Unsupported rebar.lock format")
    end.

read_consult(Path) ->
    case file:consult(Path) of
        {ok, Terms} -> {ok, Terms};
        {error, Reason} -> fail("Cannot read rebar.lock: ~ts", [file:format_error(Reason)])
    end.

checksums(Key, Attributes, Names) ->
    Entries = proplists:get_value(Key, Attributes),
    case is_list(Entries) andalso length(Entries) =:= length(Names) of
        true -> ok;
        false -> fail("Missing or duplicate rebar lock checksums")
    end,
    Values = maps:from_list([
        begin
            case lists:member(Name, Names) andalso valid_digest(Hash) of
                true -> ok;
                false -> fail("Invalid rebar lock checksum")
            end,
            {Name, string:lowercase(binary_to_list(Hash))}
        end
     || {Name, Hash} <- Entries
    ]),
    case map_size(Values) =:= length(Names) of
        true -> Values;
        false -> fail("Duplicate rebar lock package checksums")
    end.

mix_packages(Path) ->
    case decode_json(read_file(Path)) of
        #{<<"packages">> := Rows} when is_list(Rows) ->
            Packages = [
                package(
                    binary_to_list(required_binary(<<"name">>, Row)),
                    binary_to_list(required_binary(<<"package">>, Row)),
                    binary_to_list(required_binary(<<"version">>, Row)),
                    binary_to_list(required_binary(<<"inner_checksum">>, Row)),
                    binary_to_list(required_binary(<<"checksum">>, Row))
                )
             || Row <- Rows, is_map(Row)
            ],
            case length(Packages) =:= length(Rows) of
                true -> Packages;
                false -> fail("Invalid Mix lock package entry")
            end;
        _ ->
            fail("Invalid Mix lock inventory")
    end.

decode_json(Bytes) ->
    try
        {Value, ok, Rest} = json:decode(Bytes, ok, #{
            object_finish => fun(Pairs, Acc) -> {maps:from_list(Pairs), Acc} end
        }),
        case string:trim(Rest, both, " \t\r\n") of
            <<>> -> Value;
            _ -> fail("Trailing data in Mix lock inventory")
        end
    catch
        error:Reason -> fail("Invalid Mix lock inventory JSON: ~tp", [Reason])
    end.

required_binary(Key, Map) ->
    case maps:get(Key, Map, undefined) of
        Value when is_binary(Value) -> Value;
        _ -> fail("Missing Mix lock identity field ~ts", [Key])
    end.

package(LockName, PackageName, Version, Inner, Outer) ->
    case valid_name(LockName) andalso valid_name(PackageName) andalso valid_version(Version) andalso
        valid_digest(Inner) andalso valid_digest(Outer)
    of
        true ->
            #{
                lock_name => LockName,
                package_name => PackageName,
                version => Version,
                filename => PackageName ++ "-" ++ Version ++ ".tar",
                inner => string:lowercase(Inner),
                outer => string:lowercase(Outer)
            };
        false ->
            fail("Invalid package identity in dependency lock")
    end.

verify_cache(Directory, Packages, Kind) ->
    Expected = lists:sort([maps:get(filename, P) || P <- Packages]),
    case length(Expected) =:= length(lists:usort(Expected)) of
        true -> ok;
        false -> fail("Duplicate package identity in dependency locks")
    end,
    Actual =
        case file:list_dir(Directory) of
            {ok, Names} ->
                lists:sort([Name || Name <- Names, filename:extension(Name) =:= ".tar"]);
            {error, Reason} ->
                fail("Cannot list ~p package cache: ~ts", [Kind, file:format_error(Reason)])
        end,
    lists:foreach(
        fun(Name) ->
            case lists:member(Name, Expected) of
                true -> ok;
                false -> fail("Unexpected ~p cache archive: ~ts", [Kind, Name])
            end
        end,
        Actual
    ),
    lists:foreach(
        fun(Package) ->
            Name = maps:get(filename, Package),
            case lists:member(Name, Actual) of
                true -> verify_archive(filename:join(Directory, Name), Package, Kind);
                false -> fail("Missing ~s cache archive: ~ts", [Kind, Name])
            end
        end,
        Packages
    ).

reconcile_identities(Rebar, Mix) ->
    RebarByName = maps:from_list([
        {maps:get(filename, P), {maps:get(inner, P), maps:get(outer, P)}}
     || P <- Rebar
    ]),
    lists:foreach(
        fun(Package) ->
            Name = maps:get(filename, Package),
            case maps:find(Name, RebarByName) of
                {ok, Checksums} ->
                    case Checksums =:= {maps:get(inner, Package), maps:get(outer, Package)} of
                        true -> ok;
                        false -> fail("Mix and rebar locks disagree: ~ts", [Name])
                    end;
                error ->
                    ok
            end
        end,
        Mix
    ).

reconcile_tooling(Path, Rebar, Mix) ->
    case file:consult(Path) of
        {ok, [#{runtime_packages := Runtime, management := #{packages := Management}}]} ->
            ExpectedRuntime = tooling_pins(Runtime),
            ActualRuntime = maps:from_list([
                {maps:get(lock_name, Package), {
                    maps:get(version, Package), maps:get(outer, Package)
                }}
             || Package <- Rebar
            ]),
            ExpectedManagement = tooling_pins(Management),
            ActualManagement = maps:from_list([
                {maps:get(lock_name, Package), {
                    maps:get(version, Package), maps:get(outer, Package)
                }}
             || Package <- Mix
            ]),
            case ExpectedRuntime =:= ActualRuntime of
                true -> ok;
                false -> fail("rebar.lock differs from tooling runtime package pins")
            end,
            case ExpectedManagement =:= ActualManagement of
                true -> ok;
                false -> fail("Mix.lock differs from tooling management package pins")
            end;
        {ok, _} ->
            fail("Invalid tooling.lock package pins");
        {error, Reason} ->
            fail("Cannot read tooling.lock: ~ts", [file:format_error(Reason)])
    end.

tooling_pins(Packages) when is_list(Packages) ->
    Rows = [
        begin
            Name = maps:get(name, Package),
            Version = maps:get(version, Package),
            Checksum = maps:get(checksum, Package),
            case is_atom(Name) andalso valid_name(atom_to_list(Name)) andalso
                is_list(Version) andalso valid_version(Version) andalso
                is_list(Checksum) andalso valid_digest(Checksum)
            of
                true ->
                    {atom_to_list(Name), {Version, string:lowercase(Checksum)}};
                false ->
                    fail("Invalid package identity in tooling.lock")
            end
        end
     || Package <- Packages, is_map(Package)
    ],
    case length(Rows) =:= length(Packages) of
        false ->
            fail("Invalid package identity in tooling.lock");
        true ->
            Pins = maps:from_list(Rows),
            case map_size(Pins) =:= length(Rows) of
                true -> Pins;
                false -> fail("Duplicate package identity in tooling.lock")
            end
    end;
tooling_pins(_) ->
    fail("Invalid package identity list in tooling.lock").

verify_archive(Path, Package, Kind) ->
    Bytes = read_archive(Path),
    case digest(Bytes) =:= maps:get(outer, Package) of
        true -> ok;
        false -> fail("~p archive checksum mismatch: ~ts", [Kind, filename:basename(Path)])
    end,
    case erl_tar:extract({binary, Bytes}, [memory]) of
        {ok, Files} ->
            case lists:keyfind("CHECKSUM", 1, Files) of
                {"CHECKSUM", Checksum} ->
                    case string:lowercase(binary_to_list(Checksum)) =:= maps:get(inner, Package) of
                        true -> ok;
                        false ->
                            fail("~p archive inner checksum mismatch: ~ts", [
                                Kind, filename:basename(Path)
                            ])
                    end;
                false ->
                    fail("Missing CHECKSUM in ~p archive: ~ts", [
                        Kind, filename:basename(Path)
                    ])
            end;
        {error, Reason} ->
            fail("Invalid ~p package archive ~ts: ~tp", [Kind, filename:basename(Path), Reason])
    end.

read_file(Path) ->
    case file:read_link_info(Path) of
        {ok, #file_info{type = regular, size = Size}} when Size =< 16777216 ->
            case file:read_file(Path) of
                {ok, Bytes} -> Bytes;
                {error, Reason} -> fail("Cannot read ~ts: ~ts", [Path, file:format_error(Reason)])
            end;
        {error, Reason} ->
            fail("Cannot inspect ~ts: ~ts", [Path, file:format_error(Reason)]);
        _ ->
            fail("Invalid or oversized input file: ~ts", [Path])
    end.

read_archive(Path) ->
    case file:read_link_info(Path) of
        {ok, #file_info{type = regular, size = Size}} when Size > 0, Size =< 536870912 ->
            case file:read_file(Path) of
                {ok, Bytes} -> Bytes;
                {error, Reason} ->
                    fail("Cannot read package archive ~ts: ~ts", [
                        Path, file:format_error(Reason)
                    ])
            end;
        _ ->
            fail("Invalid or oversized package archive: ~ts", [Path])
    end.

digest(Bytes) ->
    binary_to_list(binary:encode_hex(crypto:hash(sha256, Bytes), lowercase)).

valid_digest(Value) when is_binary(Value) ->
    re:run(Value, "^[0-9a-fA-F]{64}$", [{capture, none}]) =:= match;
valid_digest(Value) when is_list(Value) ->
    re:run(Value, "^[0-9a-fA-F]{64}$", [{capture, none}]) =:= match;
valid_digest(_) ->
    false.

valid_name(Name) ->
    re:run(Name, "^[a-z][a-z0-9_]*$", [{capture, none}]) =:= match.

valid_version(Version) ->
    re:run(Version, "^[0-9]+\\.[0-9]+\\.[0-9]+(?:\\.[0-9]+)?$", [{capture, none}]) =:= match.

absolute_path(Path) ->
    case filename:pathtype(Path) of
        absolute -> ok;
        _ -> fail("All paths must be absolute")
    end.

fail(Format) ->
    fail(Format, []).

fail(Format, Args) ->
    throw({cache_error, lists:flatten(io_lib:format(Format, Args))}).

#!/usr/bin/env escript
-mode(compile).
-include_lib("kernel/include/file.hrl").

main(Args) ->
    try
        build(options(Args))
    catch
        throw:{validator_build_error, Message} ->
            io:format(standard_error, "Validator build error: ~ts~n", [Message]),
            halt(2)
    end.

options(Args) ->
    Options = options(Args, #{}),
    check(
        lists:sort(maps:keys(Options)) =:= [runtime, sdk_archive, work],
        "Usage: build_validator.escript --sdk-archive <locked SDK archive> --work <new directory> --runtime win-x64|linux-x64"
    ),
    check(
        lists:member(maps:get(runtime, Options), ["win-x64", "linux-x64"]),
        "Unsupported validator runtime"
    ),
    Options.

options([], Acc) ->
    Acc;
options([Flag, Value | Rest], Acc) when Value =/= [] ->
    Key =
        case Flag of
            "--sdk-archive" -> sdk_archive;
            "--work" -> work;
            "--runtime" -> runtime;
            _ -> fail("Unknown validator build option: ~ts", [Flag])
        end,
    check(not maps:is_key(Key, Acc), "Duplicate validator build option"),
    options(Rest, Acc#{Key => Value});
options(_, _) ->
    fail("Invalid validator build arguments", []).

recipe_file() ->
    Path = filename:absname(
        filename:join([
            filename:dirname(escript:script_name()), "..", "config", "validator-build.config"
        ])
    ),
    case file:consult(Path) of
        {ok, [#{format := 1} = Config]} -> {Config, Path};
        Other -> fail("Cannot read validator build recipe ~ts: ~tp", [Path, Other])
    end.

build(Options) ->
    {Config, RecipePath} = recipe_file(),
    RecipeDigest = digest(read(RecipePath)),
    BuilderPath = escript:script_name(),
    BuilderDigest = digest(read(BuilderPath)),
    Root = filename:absname(maps:get(work, Options)),
    check(
        not filelib:is_file(Root) andalso not filelib:is_dir(Root),
        "Validator work directory must not already exist"
    ),
    Host =
        case {os:type(), erlang:system_info(system_architecture)} of
            {{win32, _}, Arch} ->
                check(
                    lists:prefix("x86_64", Arch) orelse Arch =:= "win32",
                    "Unsupported SDK architecture"
                ),
                "win-x64";
            {{unix, linux}, "x86_64" ++ _} ->
                "linux-x64";
            _ ->
                fail("Unsupported SDK host platform", [])
        end,
    SDKLock = maps:get(Host, maps:get(sdks, Config)),
    Archive = filename:absname(maps:get(sdk_archive, Options)),
    check(
        binary:encode_hex(crypto:hash(sha512, read(Archive)), lowercase) =:=
            list_to_binary(maps:get(sha512, SDKLock)),
        "Validator SDK archive digest mismatch"
    ),
    Runtime = maps:get(runtime, Options),
    check(Runtime =:= Host, "Validator source builds require the native target SDK host"),
    Lock = maps:get(Runtime, maps:get(locks, Config)),
    LockPath = filename:join(filename:dirname(RecipePath), maps:get(path, Lock)),
    LockDigest = digest(read(LockPath)),
    check(
        LockDigest =:= list_to_binary(maps:get(sha256, Lock)),
        "Validator native package lock digest mismatch"
    ),
    file_ok(filelib:ensure_dir(filename:join(Root, "owner")), "create work directory"),
    Env = [
        {"DOTNET_CLI_HOME", filename:join(Root, "dotnet-home")},
        {"NUGET_PACKAGES", filename:join(Root, "nuget-cache")},
        {"DOTNET_CLI_TELEMETRY_OPTOUT", "1"},
        {"DOTNET_GENERATE_ASPNET_CERTIFICATE", "false"},
        {"DOTNET_NOLOGO", "1"},
        {"DOTNET_MULTILEVEL_LOOKUP", "0"},
        {"DOTNET_CLI_USE_MSBUILD_SERVER", "0"},
        {"MSBUILDDISABLENODEREUSE", "1"}
    ],
    SDKDir = filename:join(Root, "sdk"),
    file_ok(file:make_dir(SDKDir), "create SDK directory"),
    SDK =
        case Host of
            "win-x64" ->
                case zip:extract(Archive, [{cwd, SDKDir}]) of
                    {ok, _} -> ok;
                    Error -> fail("Cannot extract locked SDK archive: ~tp", [Error])
                end,
                filename:join(SDKDir, "dotnet.exe");
            "linux-x64" ->
                _ = run(executable("tar"), ["-xzf", Archive, "-C", SDKDir], Root, Env),
                filename:join(SDKDir, "dotnet")
        end,
    check(
        string:trim(run(SDK, ["--version"], Root, Env)) =:=
            list_to_binary(maps:get(sdk, Config)),
        "Unexpected .NET SDK version"
    ),
    Git = executable("git"),
    Source = filename:join(Root, "source"),
    _ = run(Git, ["init", Source], Root, Env),
    _ = run(Git, ["config", "core.autocrlf", "false"], Source, Env),
    _ = run(Git, ["config", "core.eol", "lf"], Source, Env),
    _ = run(Git, ["remote", "add", "origin", maps:get(repository, Config)], Source, Env),
    _ = run(Git, ["fetch", "--depth", "1", "origin", maps:get(revision, Config)], Source, Env),
    _ = run(Git, ["checkout", "--detach", "FETCH_HEAD"], Source, Env),
    Revision = string:trim(run(Git, ["rev-parse", "HEAD"], Source, Env)),
    check(
        Revision =:= list_to_binary(maps:get(revision, Config)),
        "Validator source revision mismatch"
    ),
    Project = filename:join([Source, "src", "cyclonedx", "cyclonedx.csproj"]),
    _ = run(
        SDK,
        [
            "add",
            Project,
            "package",
            "System.Security.Cryptography.Xml",
            "--version",
            maps:get(cryptography_xml, Config),
            "--no-restore"
        ],
        Source,
        Env
    ),
    Changed = string:trim(run(Git, ["diff", "--name-only"], Source, Env)),
    check(Changed =:= <<"src/cyclonedx/cyclonedx.csproj">>, "Unexpected validator source patch"),
    Patch = run(Git, ["diff", "--", "src/cyclonedx/cyclonedx.csproj"], Source, Env),
    _ = run(SDK, restore_args(Project, Runtime, LockPath, Config), Source, Env),
    Output = filename:join(Root, "publish"),
    _ = run(SDK, publish_args(Project, Runtime, Output, Config), Source, Env),
    GeneratedFiles = generated_output_manifest(filename:dirname(Project)),
    Name =
        case Runtime of
            "win-x64" -> "cyclonedx.exe";
            "linux-x64" -> "cyclonedx"
        end,
    Binary = filename:join(Output, Name),
    check(
        [RecipeDigest, BuilderDigest, LockDigest] =:=
            [digest(read(RecipePath)), digest(read(BuilderPath)), digest(read(LockPath))],
        "Validator build inputs changed during execution"
    ),
    Build = #{
        <<"scope">> => <<"validator-candidate-not-complete-release">>,
        <<"source_repository">> => list_to_binary(maps:get(repository, Config)),
        <<"source_revision">> => Revision,
        <<"source_patch">> => Patch,
        <<"source_project_digest">> => digest(read(Project)),
        <<"recipe_digest">> => RecipeDigest,
        <<"builder_digest">> => BuilderDigest,
        <<"package_lock_digest">> => LockDigest,
        <<"sdk_version">> => list_to_binary(maps:get(sdk, Config)),
        <<"sdk_archive_digest">> => list_to_binary(maps:get(sha512, SDKLock)),
        <<"sdk_archive_url">> => list_to_binary(maps:get(url, SDKLock)),
        <<"sdk_host">> => list_to_binary(Host),
        <<"runtime_version">> => list_to_binary(maps:get(runtime_version, Config)),
        <<"target">> => list_to_binary(Runtime),
        <<"asset_digest">> => digest(read(Binary)),
        <<"asset_path">> => list_to_binary(Binary),
        <<"generated_output_manifest">> => GeneratedFiles
    },
    file_ok(
        file:write_file(
            filename:join(Root, "build-provenance.json"),
            [json:encode(Build), $\n]
        ),
        "write build provenance"
    ),
    io:format("Validator candidate built: ~ts~nSHA256: ~ts~n", [
        Binary, maps:get(<<"asset_digest">>, Build)
    ]).

restore_args(Project, Runtime, Lock, Config) ->
    [
        "restore",
        Project,
        "--runtime",
        Runtime,
        "-p:RuntimeIdentifiers=" ++ Runtime,
        "-p:RuntimeFrameworkVersion=" ++ maps:get(runtime_version, Config),
        "-p:SelfContained=true",
        "-p:RestorePackagesWithLockFile=true",
        "-p:RestoreLockedMode=true",
        "-p:NuGetLockFilePath=" ++ Lock,
        "-p:Version=" ++ maps:get(version, Config),
        "--source",
        maps:get(package_source, Config)
    ].

publish_args(Project, Runtime, Output, Config) ->
    [
        "publish",
        Project,
        "--runtime",
        Runtime,
        "--configuration",
        "Release",
        "--no-restore",
        "--self-contained",
        "true",
        "-p:RuntimeIdentifiers=" ++ Runtime,
        "-p:RuntimeFrameworkVersion=" ++ maps:get(runtime_version, Config),
        "-p:Version=" ++ maps:get(version, Config),
        "-p:PublishSingleFile=true",
        "-p:IncludeNativeLibrariesForSelfExtract=true",
        "-p:IncludeNativeLibrariesInSingleFile=true",
        "-p:Deterministic=true",
        "-p:ContinuousIntegrationBuild=true",
        "-p:UseSharedCompilation=false",
        "-p:RestoreLockedMode=true",
        "--output",
        Output
    ].

generated_output_manifest(ProjectDir) ->
    Project = filename:absname(ProjectDir),
    Files = lists:append([generated_output_tree(Project, Directory) || Directory <- ["bin", "obj"]]),
    Sorted = lists:sort(Files),
    check(Sorted =/= [], "No generated validator build files found"),
    Sorted.

generated_output_tree(Project, Relative) ->
    Path = filename:join(Project, Relative),
    case file:read_link_info(Path) of
        {ok, #file_info{type = directory}} ->
            generated_output_children(Project, Relative, Path);
        {error, enoent} ->
            [];
        {ok, _} ->
            fail("Generated validator output root is not a directory: ~ts", [Path]);
        {error, Reason} ->
            fail("Cannot inspect generated validator output ~ts: ~tp", [Path, Reason])
    end.

generated_output_entry(Project, Relative) ->
    Path = filename:join(Project, Relative),
    case file:read_link_info(Path) of
        {ok, #file_info{type = directory}} ->
            generated_output_children(Project, Relative, Path);
        {ok, #file_info{type = regular}} ->
            [
                #{
                    <<"path">> => binary:replace(list_to_binary(Relative), <<"\\">>, <<"/">>, [
                        global
                    ]),
                    <<"sha256">> => digest(read(Path))
                }
            ];
        {ok, _} ->
            fail("Generated validator output contains a non-regular file: ~ts", [Path]);
        {error, Reason} ->
            fail("Cannot inspect generated validator output ~ts: ~tp", [Path, Reason])
    end.

generated_output_children(Project, Relative, Path) ->
    case file:list_dir(Path) of
        {ok, Names} ->
            lists:append([
                generated_output_entry(Project, filename:join(Relative, Name))
             || Name <- Names
            ]);
        {error, Reason} ->
            fail("Cannot list generated validator output ~ts: ~tp", [Path, Reason])
    end.

run(Path, Args, Directory, Env) ->
    io:format("Building validator: ~ts ~ts~n", [filename:basename(Path), hd(Args)]),
    Port =
        try
            open_port({spawn_executable, Path}, [
                binary,
                exit_status,
                stderr_to_stdout,
                use_stdio,
                hide,
                {args, Args},
                {cd, Directory},
                {env, Env}
            ])
        catch
            error:Reason when
                Reason =:= enoent;
                Reason =:= eacces;
                Reason =:= enoexec;
                Reason =:= einval;
                Reason =:= enomem;
                Reason =:= eagain;
                Reason =:= system_limit
            ->
                fail("Cannot start validator build command: ~tp", [Reason])
        end,
    collect(Port, [], 0, erlang:monotonic_time(millisecond) + 300000).

collect(Port, Chunks, Size, Deadline) ->
    receive
        {Port, {data, Data}} ->
            case Size + byte_size(Data) =< 16777216 of
                true ->
                    collect(Port, [Data | Chunks], Size + byte_size(Data), Deadline);
                false ->
                    port_close(Port),
                    fail("Validator build output exceeded 16 MiB", [])
            end;
        {Port, {exit_status, 0}} ->
            iolist_to_binary(lists:reverse(Chunks));
        {Port, {exit_status, Status}} ->
            fail("Validator command failed (~p): ~ts", [
                Status, iolist_to_binary(lists:reverse(Chunks))
            ])
    after max(0, Deadline - erlang:monotonic_time(millisecond)) ->
        port_close(Port),
        fail("Validator build command exceeded five minutes", [])
    end.

executable(Name) ->
    case os:find_executable(Name) of
        false -> fail("Missing build executable: ~ts", [Name]);
        Path -> Path
    end.

read(Path) ->
    case file:read_file(Path) of
        {ok, Bytes} -> Bytes;
        {error, Reason} -> fail("Cannot read ~ts: ~tp", [Path, Reason])
    end.

digest(Bytes) ->
    binary:encode_hex(crypto:hash(sha256, Bytes), lowercase).

file_ok(ok, _) -> ok;
file_ok({error, Reason}, Context) -> fail("Cannot ~ts: ~tp", [Context, Reason]).

check(true, _) -> ok;
check(false, Message) -> fail("~ts", [Message]).

fail(Format, Args) ->
    throw({validator_build_error, unicode:characters_to_binary(io_lib:format(Format, Args))}).

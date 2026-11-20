#!/usr/bin/env escript
-mode(compile).
-include_lib("kernel/include/file.hrl").

main(Args) ->
    try
        build(options(Args))
    catch
        throw:{native_otp_error, Message} ->
            io:format(standard_error, "Native OTP build error: ~ts~n", [Message]),
            halt(2)
    end.

options(Args) ->
    Options = options(Args, #{}),
    check(
        lists:sort(
            maps:keys(
                maps:without([elixir_dir, hex_dir, environment_timeout, reuse_environment], Options)
            )
        ) =:=
            [base_image, ca_bundle, otp_source, project_dir, snapshot, work],
        "Expected --base-image, --snapshot, --ca-bundle, --otp-source, --project-dir and --work"
    ),
    check(
        not (maps:is_key(reuse_environment, Options) andalso
            maps:is_key(environment_timeout, Options)),
        "Environment timeout cannot be used when reusing an environment"
    ),
    check(
        not maps:is_key(hex_dir, Options) orelse maps:is_key(elixir_dir, Options),
        "Hex reproduction requires an Elixir source directory"
    ),
    Options#{environment_timeout => environment_timeout(Options)}.

options([], Acc) ->
    Acc;
options([Flag, Value | Rest], Acc) when Value =/= [] ->
    Key =
        case Flag of
            "--base-image" -> base_image;
            "--snapshot" -> snapshot;
            "--ca-bundle" -> ca_bundle;
            "--otp-source" -> otp_source;
            "--project-dir" -> project_dir;
            "--elixir-dir" -> elixir_dir;
            "--hex-dir" -> hex_dir;
            "--environment-timeout" -> environment_timeout;
            "--reuse-environment" -> reuse_environment;
            "--work" -> work;
            _ -> fail("Unknown option: ~ts", [Flag])
        end,
    check(not maps:is_key(Key, Acc), "Duplicate option"),
    options(Rest, Acc#{Key => Value});
options(_, _) ->
    fail("Invalid native OTP build arguments", []).

environment_timeout(Options) ->
    Value = maps:get(environment_timeout, Options, "1200"),
    check(
        re:run(Value, "^[1-9][0-9]{0,3}$", [{capture, none}]) =:= match andalso
            list_to_integer(Value) =< 7200,
        "Invalid environment timeout: expected 1 to 7200 seconds"
    ),
    list_to_integer(Value).

build(Options) ->
    Scripts = filename:absname(filename:dirname(escript:script_name())),
    Project = filename:absname(maps:get(project_dir, Options)),
    LockPath = filename:join([Project, "config", "tooling.lock"]),
    LockBytes = read(LockPath),
    Tooling =
        case file:consult(LockPath) of
            {ok, [
                #{
                    otp_release := #{
                        version := _, source_root := _, source_sha256 := _
                    }
                } = Value
            ]} ->
                Value;
            Other ->
                fail("Cannot read OTP lock: ~tp", [Other])
        end,
    Lock = maps:get(otp_release, Tooling),
    check(read(LockPath) =:= LockBytes, "OTP lock changed while reading"),
    #{version := Version, source_root := SourceRoot, source_sha256 := SourceHash} = Lock,
    check(
        is_list(Version) andalso
            re:run(Version, "^[0-9]+\\.[0-9]+\\.[0-9]+$", [{capture, none}]) =:= match,
        "Invalid OTP version"
    ),
    check(SourceRoot =:= "otp_src_" ++ Version, "Invalid OTP source root"),
    check(
        is_list(SourceHash) andalso
            re:run(SourceHash, "^[0-9a-f]{64}$", [{capture, none}]) =:= match,
        "Invalid OTP source digest"
    ),
    Source = filename:absname(maps:get(otp_source, Options)),
    case file:read_file_info(Source) of
        {ok, #file_info{type = regular, size = Size}} when Size > 0, Size =< 536870912 -> ok;
        _ -> fail("OTP source must be a regular file of at most 512 MiB", [])
    end,
    check(file_digest(Source) =:= list_to_binary(SourceHash), "OTP source archive digest mismatch"),
    Builder = filename:join(Scripts, "build_native_environment.escript"),
    Recipe = filename:join(Scripts, "native-builder.Containerfile"),
    ArchiveScript = filename:join(Scripts, "native-package-archives.sh"),
    BuildScript = filename:join(Scripts, "native-otp-build.sh"),
    Dependencies = filename:join(Scripts, "dependencies.escript"),
    ElixirScript = filename:join(Scripts, "native-elixir-build.sh"),
    HexScript = filename:join(Scripts, "native-hex-build.sh"),
    HexCompare = filename:join(Scripts, "compare_hex_archives.escript"),
    Coordinator = filename:absname(escript:script_name()),
    InputPaths =
        [
            LockPath, Builder, Recipe, ArchiveScript, BuildScript, Dependencies, Coordinator
        ] ++
            case maps:is_key(elixir_dir, Options) of
                true -> [ElixirScript];
                false -> []
            end ++
            case maps:is_key(hex_dir, Options) of
                true -> [HexScript, HexCompare];
                false -> []
            end,
    Inputs = [{P, digest(read(P))} || P <- InputPaths],
    Work = filename:absname(maps:get(work, Options)),
    check(
        not lists:any(fun(C) -> lists:member(C, Work) end, ",\n\r"),
        "Work path cannot contain commas or newlines"
    ),
    Podman = executable("podman"),
    Escript = executable("escript"),
    Tar = executable("tar"),
    file_ok(file:make_dir(Work), "create new work directory"),
    file_ok(file:change_mode(Work, 8#700), "restrict work directory"),
    Snapshot = source_snapshot(Escript, Dependencies, Project, Work, "source.tar"),
    case
        erl_tar:extract(filename:join(Work, "source.tar"), [
            memory, {files, ["config/tooling.lock"]}
        ])
    of
        {ok, [{"config/tooling.lock", LockBytes}]} ->
            ok;
        {ok, _} ->
            fail("OTP lock differs from project source snapshot", []);
        {error, SnapshotReason} ->
            fail("Cannot inspect source snapshot lock: ~tp", [SnapshotReason])
    end,
    Elixir = elixir_snapshot(Options, Tooling, Escript, Dependencies, Work),
    Hex = hex_snapshot(Options, Tooling, Escript, Dependencies, Work),
    SourceCopy = filename:join(Work, "otp.tar.gz"),
    case file:copy(Source, SourceCopy) of
        {ok, _} -> ok;
        {error, Reason} -> fail("Cannot stage OTP source: ~ts", [file:format_error(Reason)])
    end,
    check(
        file_digest(SourceCopy) =:= list_to_binary(SourceHash), "Staged OTP source digest mismatch"
    ),
    Environment = filename:join(Work, "environment"),
    Reuse =
        case maps:find(reuse_environment, Options) of
            {ok, ReusePath} ->
                reuse_environment(Podman, filename:absname(ReusePath), Environment, Options);
            error ->
                {EnvironmentStatus, EnvironmentLog} = run(
                    Escript,
                    [
                        Builder,
                        "--base-image",
                        maps:get(base_image, Options),
                        "--snapshot",
                        maps:get(snapshot, Options),
                        "--ca-bundle",
                        filename:absname(maps:get(ca_bundle, Options)),
                        "--work",
                        Environment,
                        "--environment-timeout",
                        integer_to_list(maps:get(environment_timeout, Options))
                    ],
                    (maps:get(environment_timeout, Options) + 600) * 1000
                ),
                write_new(filename:join(Work, "environment.log"), EnvironmentLog),
                check(EnvironmentStatus =:= 0, "Environment build failed; see retained log"),
                none
        end,
    Image = string:trim(read(filename:join(Environment, "image-id"))),
    check(
        re:run(Image, <<"^sha256:[0-9a-f]{64}$">>, [{capture, none}]) =:= match,
        "Invalid builder image identity"
    ),
    write_new(filename:join(Work, "native-otp-build.sh"), read(BuildScript)),
    Runs = [otp_build(Podman, Tar, Image, Work, SourceHash, SourceRoot, Version, N) || N <- [1, 2]],
    [First, Second] = Runs,
    check(First =:= Second, "Independent OTP build artifacts differ"),
    ElixirReport =
        case Elixir of
            undefined ->
                undefined;
            {ElixirProject, ElixirVersion, ElixirSnapshot} ->
                ElixirScriptCopy = filename:join(Work, "native-elixir-build.sh"),
                write_new(ElixirScriptCopy, read(ElixirScript)),
                ElixirHash = maps:get(<<"archive_sha256">>, ElixirSnapshot),
                ElixirRuns = [
                    elixir_build(Podman, Tar, Image, Work, ElixirHash, ElixirVersion, N)
                 || N <- [1, 2]
                ],
                [ElixirFirst, ElixirSecond] = ElixirRuns,
                check(ElixirFirst =:= ElixirSecond, "Independent Elixir build artifacts differ"),
                check(
                    ElixirSnapshot =:=
                        source_snapshot(
                            Escript, Dependencies, ElixirProject, Work, "elixir-recheck.tar"
                        ),
                    "Elixir source changed during execution"
                ),
                check(
                    file_digest(filename:join(Work, "elixir.tar")) =:= ElixirHash,
                    "Elixir source snapshot changed during execution"
                ),
                check(
                    digest(read(ElixirScriptCopy)) =:= proplists:get_value(ElixirScript, Inputs),
                    "Staged Elixir build script changed during execution"
                ),
                check(
                    [
                        file_digest(
                            filename:join([
                                Work, "elixir-run-" ++ integer_to_list(N), "elixir-normalized.tar"
                            ])
                        )
                     || N <- [1, 2]
                    ] =:= ElixirRuns,
                    "Elixir build archives changed during execution"
                ),
                #{
                    <<"version">> => list_to_binary(ElixirVersion),
                    <<"source_repository">> => maps:get(<<"source_repository">>, ElixirSnapshot),
                    <<"source_revision">> => maps:get(<<"source_revision">>, ElixirSnapshot),
                    <<"source_archive_sha256">> => ElixirHash,
                    <<"build_script_sha256">> => proplists:get_value(ElixirScript, Inputs),
                    <<"normalized_archive_sha256">> => ElixirFirst
                }
        end,
    HexReport =
        case Hex of
            undefined ->
                undefined;
            {HexProject, HexVersion, HexSnapshot} ->
                HexScriptCopy = filename:join(Work, "native-hex-build.sh"),
                HexCompareCopy = filename:join(Work, "compare_hex_archives.escript"),
                write_new(HexScriptCopy, read(HexScript)),
                write_new(HexCompareCopy, read(HexCompare)),
                HexHash = maps:get(<<"archive_sha256">>, HexSnapshot),
                lists:foreach(fun(N) -> hex_build(Podman, Image, Work, HexHash, N) end, [1, 2]),
                HexArchives = [
                    filename:join([Work, "hex-run-" ++ integer_to_list(N), "hex.ez"])
                 || N <- [1, 2]
                ],
                {CompareStatus, CompareOutput} = run(
                    Escript, [HexCompareCopy | HexArchives], 120000
                ),
                write_new(filename:join(Work, "hex-comparison.log"), CompareOutput),
                check(
                    CompareStatus =:= 0,
                    "Hex build artifacts differ or cannot be compared; see retained log"
                ),
                Comparison =
                    try
                        json:decode(string:trim(CompareOutput))
                    catch
                        error:Reason2 -> fail("Invalid Hex comparison report: ~tp", [Reason2])
                    end,
                HexReport0 =
                    case Comparison of
                        #{
                            <<"scope">> := <<"hex-archive-comparison-only">>,
                            <<"entry_count">> := Count,
                            <<"version">> := HexArchiveVersion,
                            <<"normalized_sha256">> := Normalized,
                            <<"archive_sha256">> := ArchiveHashes,
                            <<"complete_inventory">> := false,
                            <<"independent_provenance">> := false,
                            <<"audit_performed">> := false
                        } when
                            is_integer(Count),
                            Count > 0,
                            is_binary(Normalized),
                            is_list(ArchiveHashes)
                        ->
                            check(
                                HexArchiveVersion =:= list_to_binary(HexVersion),
                                "Hex archive version mismatch"
                            ),
                            check(
                                re:run(Normalized, <<"^[0-9a-f]{64}$">>, [{capture, none}]) =:=
                                    match,
                                "Invalid Hex comparison digest"
                            ),
                            check(
                                ArchiveHashes =:= [file_digest(P) || P <- HexArchives],
                                "Hex build archives changed during execution"
                            ),
                            #{
                                <<"entry_count">> => Count,
                                <<"normalized_sha256">> => Normalized,
                                <<"archive_sha256">> => ArchiveHashes
                            };
                        _ ->
                            fail("Invalid Hex comparison report", [])
                    end,
                check(
                    HexSnapshot =:=
                        source_snapshot(Escript, Dependencies, HexProject, Work, "hex-recheck.tar"),
                    "Hex source changed during execution"
                ),
                check(
                    file_digest(filename:join(Work, "hex.tar")) =:= HexHash,
                    "Hex source snapshot changed during execution"
                ),
                check(
                    digest(read(HexScriptCopy)) =:= proplists:get_value(HexScript, Inputs),
                    "Staged Hex build script changed during execution"
                ),
                check(
                    digest(read(HexCompareCopy)) =:= proplists:get_value(HexCompare, Inputs),
                    "Staged Hex comparison script changed during execution"
                ),
                HexReport0#{
                    <<"version">> => list_to_binary(HexVersion),
                    <<"source_repository">> => maps:get(<<"source_repository">>, HexSnapshot),
                    <<"source_revision">> => maps:get(<<"source_revision">>, HexSnapshot),
                    <<"source_archive_sha256">> => HexHash,
                    <<"build_script_sha256">> => proplists:get_value(HexScript, Inputs),
                    <<"comparison_script_sha256">> => proplists:get_value(HexCompare, Inputs)
                }
        end,
    check(file_digest(Source) =:= list_to_binary(SourceHash), "OTP source changed during build"),
    check(
        file_digest(SourceCopy) =:= list_to_binary(SourceHash),
        "Staged OTP source changed during build"
    ),
    check(
        digest(read(filename:join(Work, "native-otp-build.sh"))) =:=
            proplists:get_value(BuildScript, Inputs),
        "Staged OTP build script changed during execution"
    ),
    check(
        [
            file_digest(filename:join([Work, "run-" ++ integer_to_list(N), "otp-normalized.tar"]))
         || N <- [1, 2]
        ] =:=
            Runs,
        "OTP build archives changed during execution"
    ),
    check(
        Inputs =:= [{P, digest(read(P))} || {P, _} <- Inputs],
        "OTP build inputs changed during execution"
    ),
    check(
        Snapshot =:= source_snapshot(Escript, Dependencies, Project, Work, "source-recheck.tar"),
        "Project source changed during execution"
    ),
    check(
        file_digest(filename:join(Work, "source.tar")) =:= maps:get(<<"archive_sha256">>, Snapshot),
        "Project source snapshot changed during execution"
    ),
    recheck_environment(Reuse, Environment, Options),
    Report0 = #{
        <<"scope">> => <<"otp-toolchain-reproduction-only">>,
        <<"source_repository">> => maps:get(<<"source_repository">>, Snapshot),
        <<"source_revision">> => maps:get(<<"source_revision">>, Snapshot),
        <<"project_archive_sha256">> => maps:get(<<"archive_sha256">>, Snapshot),
        <<"otp_version">> => list_to_binary(Version),
        <<"otp_source_sha256">> => list_to_binary(SourceHash),
        <<"builder_image_id">> => Image,
        <<"builder_environment_sha256">> => file_digest(
            filename:join(Environment, "environment.json")
        ),
        <<"builder_environment_reused">> => Reuse =/= none,
        <<"coordinator_sha256">> => proplists:get_value(Coordinator, Inputs),
        <<"build_script_sha256">> => proplists:get_value(BuildScript, Inputs),
        <<"normalized_otp_archive_sha256">> => First,
        <<"runs">> => 2,
        <<"complete_inventory">> => false,
        <<"independent_provenance">> => false,
        <<"audit_performed">> => false
    },
    Report1 =
        case ElixirReport of
            undefined ->
                Report0;
            _ ->
                Report0#{
                    <<"scope">> => <<"otp-and-elixir-reproduction-only">>,
                    <<"elixir">> => ElixirReport
                }
        end,
    Report =
        case HexReport of
            undefined ->
                Report1;
            _ ->
                Report1#{
                    <<"scope">> => <<"otp-elixir-and-hex-reproduction-only">>,
                    <<"hex">> => HexReport
                }
        end,
    write_new(filename:join(Work, "otp-build.json"), [json:encode(Report), $\n]),
    io:format("Toolchain builds match; not a complete inventory or project build provenance.~n").

reuse_environment(Podman, Source, Destination, Options) ->
    Names = [
        "image-id",
        "environment.json",
        "Containerfile",
        "bootstrap-ca.crt",
        "packages.tsv",
        "indexes.sha256",
        "downloads.sha256",
        "installed-archives.sha256"
    ],
    Files0 = [{Name, read_reuse_file(filename:join(Source, Name))} || Name <- Names],
    Bytes = proplists:get_value("environment.json", Files0),
    Report =
        try
            json:decode(Bytes)
        catch
            error:Reason -> fail("Invalid builder environment report: ~tp", [Reason])
        end,
    case Report of
        #{
            <<"scope">> := <<"native-builder-environment-only">>,
            <<"complete_inventory">> := false,
            <<"independent_provenance">> := false,
            <<"audit_performed">> := false,
            <<"base_image">> := Base,
            <<"snapshot">> := Snapshot,
            <<"builder_image_id">> := Image,
            <<"recipe_sha256">> := RecipeHash,
            <<"ca_bundle_sha256">> := CaHash,
            <<"evidence">> := Evidence
        } when is_binary(Image), is_map(Evidence) ->
            check(
                Base =:= list_to_binary(maps:get(base_image, Options)),
                "Builder base image mismatch"
            ),
            check(
                Snapshot =:= list_to_binary(maps:get(snapshot, Options)),
                "Builder snapshot mismatch"
            ),
            check(
                re:run(Image, <<"^sha256:[0-9a-f]{64}$">>, [{capture, none}]) =:= match andalso
                    string:trim(proplists:get_value("image-id", Files0)) =:= Image,
                "Invalid builder image identity"
            ),
            check(
                digest(proplists:get_value("Containerfile", Files0)) =:= RecipeHash,
                "Builder recipe mismatch"
            ),
            check(
                digest(proplists:get_value("bootstrap-ca.crt", Files0)) =:= CaHash andalso
                    digest(read(maps:get(ca_bundle, Options))) =:= CaHash,
                "Builder CA mismatch"
            ),
            EvidenceNames = [
                "packages.tsv", "indexes.sha256", "downloads.sha256", "installed-archives.sha256"
            ],
            check(
                map_size(Evidence) =:= length(EvidenceNames), "Invalid builder evidence manifest"
            ),
            lists:foreach(
                fun(Name) ->
                    Expected = maps:get(list_to_binary(Name), Evidence, undefined),
                    Local = proplists:get_value(Name, Files0),
                    check(digest(Local) =:= Expected, "Builder evidence mismatch"),
                    {Status, Actual} = run(
                        Podman,
                        [
                            "run",
                            "--rm",
                            "--pull=never",
                            "--network",
                            "none",
                            binary_to_list(Image),
                            "cat",
                            "/usr/share/opendsc-builder/" ++ Name
                        ],
                        120000
                    ),
                    check(Status =:= 0 andalso Actual =:= Local, "Builder image evidence mismatch")
                end,
                EvidenceNames
            ),
            {InspectStatus, Platform} = run(
                Podman,
                [
                    "image",
                    "inspect",
                    "--format",
                    "{{.Os}}/{{.Architecture}}",
                    binary_to_list(Image)
                ],
                120000
            ),
            check(
                InspectStatus =:= 0 andalso string:trim(Platform) =:= <<"linux/amd64">>,
                "Unsupported builder image platform"
            ),
            Files =
                case maps:find(<<"archive_script_sha256">>, Report) of
                    {ok, ScriptHash} ->
                        Script = read_reuse_file(
                            filename:join(Source, "native-package-archives.sh")
                        ),
                        check(digest(Script) =:= ScriptHash, "Builder archive script mismatch"),
                        Files0 ++ [{"native-package-archives.sh", Script}];
                    error ->
                        Files0
                end,
            file_ok(file:make_dir(Destination), "create reused environment evidence directory"),
            lists:foreach(
                fun({Name, Data}) -> write_new(filename:join(Destination, Name), Data) end, Files
            ),
            {Source, Files, CaHash};
        _ ->
            fail("Invalid builder environment report", [])
    end.

read_reuse_file(Path) ->
    case file:read_link_info(Path) of
        {ok, #file_info{type = regular, size = Size}} when Size > 0, Size =< 33554432 ->
            Bytes = read(Path),
            check(byte_size(Bytes) =:= Size, "Builder evidence changed while reading"),
            Bytes;
        _ ->
            fail("Invalid builder evidence file: ~ts", [Path])
    end.

recheck_environment(none, _, _) ->
    ok;
recheck_environment({Source, Files, CaHash}, Destination, Options) ->
    lists:foreach(
        fun({Name, Bytes}) ->
            check(
                read_reuse_file(filename:join(Source, Name)) =:= Bytes andalso
                    read_reuse_file(filename:join(Destination, Name)) =:= Bytes,
                "Builder evidence changed during execution"
            )
        end,
        Files
    ),
    check(
        digest(read(maps:get(ca_bundle, Options))) =:= CaHash, "Builder CA changed during execution"
    ).

elixir_snapshot(Options, Tooling, Escript, Dependencies, Work) ->
    case maps:find(elixir_dir, Options) of
        error ->
            undefined;
        {ok, Directory} ->
            Pin =
                case Tooling of
                    #{
                        management := #{
                            elixir_runtime := #{
                                version := V, source_repository := R, source_revision := S
                            }
                        }
                    } when is_list(V), is_list(R), is_list(S) ->
                        {V, R, S};
                    _ ->
                        fail("Invalid Elixir source lock", [])
                end,
            {Version, Repository, Revision} = Pin,
            check(
                re:run(Version, "^[0-9]+\\.[0-9]+\\.[0-9]+$", [{capture, none}]) =:= match andalso
                    re:run(Revision, "^[0-9a-f]{40}$", [{capture, none}]) =:= match,
                "Invalid Elixir source lock"
            ),
            Project = filename:absname(Directory),
            Snapshot = source_snapshot(Escript, Dependencies, Project, Work, "elixir.tar"),
            check(
                maps:get(<<"source_repository">>, Snapshot) =:= list_to_binary(Repository) andalso
                    maps:get(<<"source_revision">>, Snapshot) =:= list_to_binary(Revision),
                "Elixir source identity mismatch"
            ),
            {Project, Version, Snapshot}
    end.

hex_snapshot(Options, Tooling, Escript, Dependencies, Work) ->
    case maps:find(hex_dir, Options) of
        error ->
            undefined;
        {ok, Directory} ->
            {Version, Repository, Revision} =
                case Tooling of
                    #{
                        management := #{
                            hex_bootstrap := #{
                                version := V, source_repository := R, source_revision := S
                            }
                        }
                    } when is_list(V), is_list(R), is_list(S) ->
                        {V, R, S};
                    _ ->
                        fail("Invalid Hex source lock", [])
                end,
            check(
                re:run(Version, "^[0-9]+\\.[0-9]+\\.[0-9]+$", [{capture, none}]) =:= match andalso
                    re:run(Revision, "^[0-9a-f]{40}$", [{capture, none}]) =:= match,
                "Invalid Hex source lock"
            ),
            Project = filename:absname(Directory),
            Snapshot = source_snapshot(Escript, Dependencies, Project, Work, "hex.tar"),
            check(
                maps:get(<<"source_repository">>, Snapshot) =:= list_to_binary(Repository) andalso
                    maps:get(<<"source_revision">>, Snapshot) =:= list_to_binary(Revision),
                "Hex source identity mismatch"
            ),
            {Project, Version, Snapshot}
    end.

source_snapshot(Escript, Dependencies, Project, Work, Name) ->
    Archive = filename:join(Work, Name),
    {Status, Output} = run(
        Escript, [Dependencies, "source-snapshot", "--output", Archive], Project, 120000
    ),
    write_new(filename:join(Work, Name ++ ".log"), Output),
    check(Status =:= 0, "Project source snapshot failed; see retained log"),
    Snapshot =
        try
            json:decode(string:trim(Output))
        catch
            error:Reason -> fail("Invalid source snapshot report: ~tp", [Reason])
        end,
    case Snapshot of
        #{
            <<"scope">> := <<"git-archive-snapshot-only">>,
            <<"source_repository">> := Repository,
            <<"source_revision">> := Revision,
            <<"archive_sha256">> := Hash,
            <<"complete_inventory">> := false,
            <<"independent_provenance">> := false
        } when is_binary(Repository), is_binary(Revision), is_binary(Hash) ->
            check(
                re:run(Revision, <<"^[0-9a-f]{40}$">>, [{capture, none}]) =:= match andalso
                    file_digest(Archive) =:= Hash,
                "Project source snapshot identity mismatch"
            ),
            Snapshot;
        _ ->
            fail("Invalid source snapshot report", [])
    end.

otp_build(Podman, Tar, Image, Work, SourceHash, SourceRoot, Version, N) ->
    Output = filename:join(Work, "run-" ++ integer_to_list(N)),
    file_ok(file:make_dir(Output), "create OTP output directory"),
    Status = run_to_log(
        Podman,
        [
            "run",
            "--rm",
            "--pull=never",
            "--network",
            "none",
            "--mount",
            "type=bind,src=" ++ filename:join(Work, "otp.tar.gz") ++ ",dst=/input/otp.tar.gz,ro",
            "--mount",
            "type=bind,src=" ++ filename:join(Work, "native-otp-build.sh") ++
                ",dst=/input/build.sh,ro",
            "--mount",
            "type=bind,src=" ++ Output ++ ",dst=/output,rw",
            "--env",
            "OTP_SOURCE_SHA256=" ++ SourceHash,
            "--env",
            "OTP_SOURCE_ROOT=" ++ SourceRoot,
            "--env",
            "OTP_VERSION=" ++ Version,
            binary_to_list(Image),
            "sh",
            "/input/build.sh"
        ],
        2400000,
        filename:join(Output, "build.log")
    ),
    check(Status =:= 0, "OTP build failed; see retained build log"),
    normalized_archive(Tar, Output, "otp").

elixir_build(Podman, Tar, Image, Work, SourceHash, Version, N) ->
    Otp = filename:join([Work, "run-" ++ integer_to_list(N), "otp"]),
    Output = filename:join(Work, "elixir-run-" ++ integer_to_list(N)),
    file_ok(file:make_dir(Output), "create Elixir output directory"),
    Status = run_to_log(
        Podman,
        [
            "run",
            "--rm",
            "--pull=never",
            "--network",
            "none",
            "--mount",
            "type=bind,src=" ++ filename:join(Work, "elixir.tar") ++ ",dst=/input/elixir.tar,ro",
            "--mount",
            "type=bind,src=" ++ filename:join(Work, "native-elixir-build.sh") ++
                ",dst=/input/build.sh,ro",
            "--mount",
            "type=bind,src=" ++ Otp ++ ",dst=/opt/otp,ro",
            "--mount",
            "type=bind,src=" ++ Output ++ ",dst=/output,rw",
            "--env",
            "ELIXIR_SOURCE_SHA256=" ++ binary_to_list(SourceHash),
            "--env",
            "ELIXIR_VERSION=" ++ Version,
            binary_to_list(Image),
            "sh",
            "/input/build.sh"
        ],
        1200000,
        filename:join(Output, "build.log")
    ),
    check(Status =:= 0, "Elixir build failed; see retained build log"),
    normalized_archive(Tar, Output, "elixir").

hex_build(Podman, Image, Work, SourceHash, N) ->
    Otp = filename:join([Work, "run-" ++ integer_to_list(N), "otp"]),
    Elixir = filename:join([Work, "elixir-run-" ++ integer_to_list(N), "elixir"]),
    Output = filename:join(Work, "hex-run-" ++ integer_to_list(N)),
    file_ok(file:make_dir(Output), "create Hex output directory"),
    Status = run_to_log(
        Podman,
        [
            "run",
            "--rm",
            "--pull=never",
            "--network",
            "none",
            "--mount",
            "type=bind,src=" ++ filename:join(Work, "hex.tar") ++ ",dst=/input/hex.tar,ro",
            "--mount",
            "type=bind,src=" ++ filename:join(Work, "native-hex-build.sh") ++
                ",dst=/input/build.sh,ro",
            "--mount",
            "type=bind,src=" ++ Otp ++ ",dst=/opt/otp,ro",
            "--mount",
            "type=bind,src=" ++ Elixir ++ ",dst=/opt/elixir,ro",
            "--mount",
            "type=bind,src=" ++ Output ++ ",dst=/output,rw",
            "--env",
            "HEX_SOURCE_SHA256=" ++ binary_to_list(SourceHash),
            binary_to_list(Image),
            "sh",
            "-c",
            "mkdir /tmp/hex-work; exec sh /input/build.sh /input/hex.tar /tmp/hex-work /output /opt/otp /opt/elixir"
        ],
        1200000,
        filename:join(Work, "hex-run-" ++ integer_to_list(N) ++ ".log")
    ),
    check(Status =:= 0, "Hex build failed; see retained build log").

normalized_archive(Tar, Output, Name) ->
    Archive = filename:join(Output, Name ++ "-normalized.tar"),
    {TarStatus, TarLog} = run(
        Tar,
        [
            "--sort=name",
            "--mtime=@0",
            "--owner=0",
            "--group=0",
            "--numeric-owner",
            "--format=gnu",
            "-C",
            filename:join(Output, Name),
            "-cf",
            Archive,
            "."
        ],
        300000
    ),
    check(TarStatus =:= 0, io_lib:format("Cannot archive OTP build: ~ts", [TarLog])),
    file_digest(Archive).

file_digest(Path) ->
    case file:open(Path, [read, binary, raw]) of
        {ok, File} ->
            try
                hash_file(File, crypto:hash_init(sha256))
            after
                file:close(File)
            end;
        {error, Reason} ->
            fail("Cannot read ~ts: ~ts", [Path, file:format_error(Reason)])
    end.

hash_file(File, State) ->
    case file:read(File, 1048576) of
        {ok, Bytes} -> hash_file(File, crypto:hash_update(State, Bytes));
        eof -> binary:encode_hex(crypto:hash_final(State), lowercase);
        {error, Reason} -> fail("Cannot hash file: ~ts", [file:format_error(Reason)])
    end.

read(Path) ->
    case file:read_file(Path) of
        {ok, Bytes} -> Bytes;
        {error, Reason} -> fail("Cannot read ~ts: ~ts", [Path, file:format_error(Reason)])
    end.

write_new(Path, Bytes) ->
    file_ok(file:write_file(Path, Bytes, [exclusive]), "write build evidence").

executable(Name) ->
    case os:find_executable(Name) of
        false -> fail("Required executable unavailable: ~ts", [Name]);
        Path -> Path
    end.

run_to_log(Path, Args, Timeout, LogPath) ->
    Log =
        case file:open(LogPath, [write, binary, raw, exclusive]) of
            {ok, File} -> File;
            {error, Reason} -> fail("Cannot create build log: ~ts", [file:format_error(Reason)])
        end,
    try
        Port = open_port({spawn_executable, Path}, [
            binary, exit_status, stderr_to_stdout, use_stdio, {args, Args}
        ]),
        collect_log(Port, Log, 0, erlang:monotonic_time(millisecond) + Timeout)
    after
        file_ok(file:close(Log), "close build log")
    end.

collect_log(Port, Log, Size, Deadline) ->
    receive
        {Port, {data, Data}} when Size + byte_size(Data) =< 33554432 ->
            case file:write(Log, Data) of
                ok ->
                    collect_log(Port, Log, Size + byte_size(Data), Deadline);
                {error, Reason} ->
                    close_port(Port),
                    fail("Cannot write build log: ~ts", [file:format_error(Reason)])
            end;
        {Port, {data, _}} ->
            close_port(Port),
            fail("Build command output exceeded 32 MiB; see retained build log", []);
        {Port, {exit_status, Status}} ->
            Status
    after max(0, Deadline - erlang:monotonic_time(millisecond)) ->
        close_port(Port),
        fail("Build command timed out; see retained build log", [])
    end.

run(Path, Args, Timeout) ->
    run(Path, Args, filename:absname("."), Timeout).

run(Path, Args, Directory, Timeout) ->
    Port = open_port({spawn_executable, Path}, [
        binary, exit_status, stderr_to_stdout, use_stdio, {args, Args}, {cd, Directory}
    ]),
    collect(Port, [], 0, erlang:monotonic_time(millisecond) + Timeout).

collect(Port, Chunks, Size, Deadline) ->
    receive
        {Port, {data, Data}} when Size + byte_size(Data) =< 33554432 ->
            collect(Port, [Data | Chunks], Size + byte_size(Data), Deadline);
        {Port, {data, _}} ->
            close_port(Port),
            fail("Build command output exceeded 32 MiB", []);
        {Port, {exit_status, Status}} ->
            {Status, iolist_to_binary(lists:reverse(Chunks))}
    after max(0, Deadline - erlang:monotonic_time(millisecond)) ->
        close_port(Port),
        fail("Build command timed out", [])
    end.

close_port(Port) ->
    try erlang:port_close(Port) of
        true -> ok
    catch
        error:badarg -> ok
    end.

digest(Bytes) ->
    binary:encode_hex(crypto:hash(sha256, Bytes), lowercase).

check(true, _) -> ok;
check(false, Message) -> fail("~ts", [Message]).

file_ok(ok, _) -> ok;
file_ok({error, Reason}, Context) -> fail("Cannot ~ts: ~ts", [Context, file:format_error(Reason)]).

fail(Format, Args) ->
    throw({native_otp_error, io_lib:format(Format, Args)}).

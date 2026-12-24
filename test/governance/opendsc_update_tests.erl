-module(opendsc_update_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("kernel/include/file.hrl").
-include("../scripts/update_logic.hrl").

stable_patch_and_package_updates_test() ->
    {ok, Updates} = update_logic_plan(fixture("metadata.json"), []),
    ?assertEqual(
        [<<"update/otp-29.1.3">>, <<"update/hex-jsone-1.8.1">>],
        [maps:get(<<"identity">>, U) || U <- Updates]
    ),
    [_, Package] = Updates,
    ?assertEqual(ok, update_logic_proposal_readiness(Package, [])).

otp_proposal_requires_authoritative_release_inputs_test() ->
    {ok, [Otp | _]} = update_logic_plan(fixture("metadata.json"), []),
    {error, Reason} = update_logic_proposal_readiness(Otp, []),
    lists:foreach(
        fun(Required) -> ?assertNotEqual(nomatch, binary:match(Reason, Required)) end,
        [
            <<"OTP 29.1.3 proposal blocked">>,
            <<"source archive SHA-256/revision">>,
            <<"shipped application versions">>,
            <<"build-runtime application manifests">>,
            <<"native/launcher">>,
            <<"root_manifest">>,
            <<".tool-versions and config/tooling.lock were not changed">>
        ]
    ).

blocked_otp_does_not_suppress_eligible_hex_proposal_test() ->
    {ok, [Otp, Hex]} = update_logic_plan(fixture("metadata.json"), []),
    {Hex, [#{<<"identity">> := OtpId}]} =
        update_logic_select_proposal([Otp, Hex], []),
    ?assertEqual(maps:get(<<"identity">>, Otp), OtpId),
    LaterHex = update_logic_update(hex, <<"another">>, <<"1.2.3">>),
    ?assertMatch({Hex, [_]}, update_logic_select_proposal([Otp, Hex, LaterHex], [])).

supplemental_hex_requires_authoritative_lock_regeneration_test() ->
    Supplemental = update_logic_update(hex, <<"proper">>, <<"1.5.1">>),
    {ok, [Lock]} = file:consult("config/tooling.lock"),
    {ok, Pins} = update_logic_tooling_pins(Lock),
    Names = [Name || {Name, _} <- Pins],
    {error, Reason} = update_logic_proposal_readiness(Supplemental, Names),
    lists:foreach(
        fun(Required) -> ?assertNotEqual(nomatch, binary:match(Reason, Required)) end,
        [
            <<"proper">>,
            <<"config/tooling.lock">>,
            <<"version/checksum">>,
            <<"native/embedded">>,
            <<"both locks were not changed">>
        ]
    ),
    ?assertMatch({none, [_]}, update_logic_select_proposal([Supplemental], Names)),
    Eligible = update_logic_update(hex, <<"runtime_only">>, <<"1.0.1">>),
    ?assertMatch(
        {Eligible, [_]},
        update_logic_select_proposal([Supplemental, Eligible], Names)
    ),
    ?assertMatch({none, []}, update_logic_select_proposal([], Names)).

only_blocked_updates_have_no_eligible_proposal_test() ->
    {ok, [Otp, Hex]} = update_logic_plan(fixture("metadata.json"), []),
    ?assertMatch(
        {none, [_, _]},
        update_logic_select_proposal([Otp, Hex], [maps:get(name, Hex)])
    ).

offline_plan_reports_otp_blocker_without_mutating_locks_test_() ->
    {timeout, 30, fun offline_plan_reports_otp_blocker_without_mutating_locks/0}.

offline_plan_reports_otp_blocker_without_mutating_locks() ->
    Paths = [".tool-versions", "rebar.lock", filename:join("config", "tooling.lock")],
    Before = [{Path, file:read_file(Path)} || Path <- Paths],
    Port = open_port({spawn_executable, os:find_executable("escript")}, [
        binary,
        exit_status,
        stderr_to_stdout,
        use_stdio,
        {args, [
            filename:join("scripts", "check_updates.escript"),
            "plan",
            "--fixture",
            filename:join(["test", "fixtures", "updates", "metadata.json"])
        ]}
    ]),
    {0, Output} = plan_output(Port, <<>>),
    Plan = json:decode(string:trim(Output)),
    ?assertEqual(
        [<<"update/otp-29.1.3">>, <<"update/hex-jsone-1.8.1">>],
        maps:get(<<"updates">>, Plan)
    ),
    [#{<<"identity">> := <<"update/otp-29.1.3">>, <<"reason">> := Reason}] =
        maps:get(<<"blocked">>, Plan),
    ?assertEqual(<<"update/hex-jsone-1.8.1">>, maps:get(<<"selected">>, Plan)),
    ?assertNotEqual(nomatch, binary:match(Reason, <<"otp_release regeneration is unavailable">>)),
    ?assertEqual(Before, [{Path, file:read_file(Path)} || Path <- Paths]).

unsupported_major_and_prereleases_are_filtered_test() ->
    {ok, Updates} = update_logic_plan(fixture("metadata.json"), []),
    ?assertEqual(2, length(Updates)),
    ?assert(
        lists:all(
            fun(#{<<"identity">> := Id}) ->
                binary:match(Id, <<"OTP-30">>) =:= nomatch andalso
                    binary:match(Id, <<"rc">>) =:= nomatch andalso
                    binary:match(Id, <<"hex-jsone-2.">>) =:= nomatch
            end,
            Updates
        )
    ).

existing_open_proposals_are_deduplicated_test() ->
    {ok, Updates} = update_logic_plan(
        fixture("metadata.json"),
        fixture("open-proposals.json")
    ),
    ?assertEqual([], Updates).

metadata_failure_is_not_reported_as_no_updates_test() ->
    ?assertEqual(
        {error, <<"public metadata unavailable">>},
        update_logic_plan(fixture("network-error.json"), [])
    ).

native_builder_rejects_unverified_inputs_test_() ->
    {timeout, 60, fun native_builder_rejects_unverified_inputs/0}.

native_builder_rejects_unverified_inputs() ->
    Work = filename:join([
        "_build",
        "update-fixtures",
        "native-builder-" ++
            binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16), lowercase))
    ]),
    Base = "docker.io/library/ubuntu@sha256:" ++ lists:duplicate(64, $a),
    Script = "scripts/build_native_environment.escript",
    Cases = [
        [
            "--base-image",
            "ubuntu:26.04",
            "--snapshot",
            "20261119T000000Z",
            "--ca-bundle",
            "missing-ca",
            "--work",
            Work
        ],
        [
            "--base-image",
            Base,
            "--snapshot",
            "20260230T000000Z",
            "--ca-bundle",
            "missing-ca",
            "--work",
            Work
        ],
        [
            "--base-image",
            Base,
            "--snapshot",
            "20261119T250000Z",
            "--ca-bundle",
            "missing-ca",
            "--work",
            Work
        ],
        [
            "--base-image",
            Base,
            "--snapshot",
            "20261119T000000Z",
            "--ca-bundle",
            "missing-ca",
            "--work",
            Work
        ],
        [
            "--base-image",
            Base,
            "--snapshot",
            "20261119T000000Z",
            "--snapshot",
            "20261120T000000Z",
            "--ca-bundle",
            "missing-ca",
            "--work",
            Work
        ]
    ],
    lists:foreach(
        fun(Args) ->
            {2, Output} = run_update_cli([Script | Args]),
            ?assertNotEqual(nomatch, binary:match(Output, <<"Native builder error:">>)),
            ?assertEqual({error, enoent}, file:read_file_info(Work))
        end,
        Cases
    ).

native_builder_does_not_reuse_cached_builds_test_() ->
    {timeout, 30, fun() ->
        Base = filename:absname(
            filename:join([
                "_build",
                "update-fixtures",
                "builder-cache-" ++
                    binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16), lowercase))
            ])
        ),
        Bin = filename:join(Base, "bin"),
        Work = filename:join(Base, "work"),
        Ca = filename:join(Base, "ca.crt"),
        Podman = filename:join(Bin, "podman"),
        ok = filelib:ensure_dir(filename:join(Bin, "placeholder")),
        try
            ok = file:write_file(Ca, <<"-----BEGIN CERTIFICATE-----\nfixture\n">>),
            ok = file:write_file(Podman, <<
                "#!/bin/sh\n"
                "for arg in \"$@\"; do\n"
                "  if [ \"$arg\" = --no-cache ]; then echo no-cache; exit 42; fi\n"
                "done\n"
                "echo missing-no-cache\nexit 43\n"
            >>),
            ok = file:change_mode(Podman, 8#755),
            Port = open_port({spawn_executable, os:find_executable("escript")}, [
                binary,
                exit_status,
                stderr_to_stdout,
                use_stdio,
                {env, [{"PATH", Bin ++ ":" ++ os:getenv("PATH")}]},
                {args, [
                    "scripts/build_native_environment.escript",
                    "--base-image",
                    "docker.io/library/ubuntu@sha256:" ++ lists:duplicate(64, $a),
                    "--snapshot",
                    "20261119T000000Z",
                    "--ca-bundle",
                    Ca,
                    "--work",
                    Work
                ]}
            ]),
            {2, _} = plan_output(Port, <<>>),
            ?assertEqual({ok, <<"no-cache\n">>}, file:read_file(filename:join(Work, "build.log"))),
            ?assertEqual(
                {error, enoent}, file:read_file_info(filename:join(Work, "environment.json"))
            )
        after
            ok = file:del_dir_r(Base)
        end
    end}.

native_builder_environment_timeout_test_() ->
    {timeout, 30, fun() ->
        Base = filename:absname(
            filename:join([
                "_build",
                "update-fixtures",
                "builder-timeout-" ++
                    binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16), lowercase))
            ])
        ),
        Bin = filename:join(Base, "bin"),
        Ca = filename:join(Base, "ca.crt"),
        Work = filename:join(Base, "work"),
        ok = filelib:ensure_dir(filename:join(Bin, "placeholder")),
        try
            ok = file:write_file(Ca, <<"-----BEGIN CERTIFICATE-----\nfixture\n">>),
            Podman = filename:join(Bin, "podman"),
            ok = file:write_file(Podman, <<"#!/bin/sh\nprintf 'started\\n'\nsleep 3\n">>),
            ok = file:change_mode(Podman, 8#755),
            Arguments = [
                "--base-image",
                "docker.io/library/ubuntu@sha256:" ++ lists:duplicate(64, $a),
                "--snapshot",
                "20261119T000000Z",
                "--ca-bundle",
                Ca,
                "--work",
                Work
            ],
            lists:foreach(
                fun(Value) ->
                    {2, Output} = run_update_cli(
                        [
                            "scripts/build_native_environment.escript" | Arguments
                        ] ++ ["--environment-timeout", Value]
                    ),
                    ?assertNotEqual(
                        nomatch, binary:match(Output, <<"Invalid environment timeout">>)
                    ),
                    ?assertEqual({error, enoent}, file:read_file_info(Work))
                end,
                ["0", "7201", "-1", "abc", "1.5"]
            ),
            {2, OtpError} = run_update_cli(
                [
                    "scripts/build_native_otp.escript" | Arguments
                ] ++
                    [
                        "--otp-source",
                        "missing",
                        "--project-dir",
                        ".",
                        "--environment-timeout",
                        "7201"
                    ]
            ),
            ?assertNotEqual(nomatch, binary:match(OtpError, <<"Invalid environment timeout">>)),
            ?assertEqual({error, enoent}, file:read_file_info(Work)),
            {2, ReuseTimeoutError} = run_update_cli(
                [
                    "scripts/build_native_otp.escript" | Arguments
                ] ++
                    [
                        "--otp-source",
                        "missing",
                        "--project-dir",
                        ".",
                        "--reuse-environment",
                        "missing",
                        "--environment-timeout",
                        "10"
                    ]
            ),
            ?assertNotEqual(
                nomatch, binary:match(ReuseTimeoutError, <<"cannot be used when reusing">>)
            ),
            ?assertEqual({error, enoent}, file:read_file_info(Work)),
            Port = open_port({spawn_executable, os:find_executable("escript")}, [
                binary,
                exit_status,
                stderr_to_stdout,
                use_stdio,
                {env, [{"PATH", Bin ++ ":" ++ os:getenv("PATH")}]},
                {args,
                    ["scripts/build_native_environment.escript" | Arguments] ++
                        ["--environment-timeout", "1"]}
            ]),
            {2, Timeout} = plan_output(Port, <<>>),
            ?assertNotEqual(nomatch, binary:match(Timeout, <<"timed out">>)),
            {ok, Log} = file:read_file(filename:join(Work, "build.log")),
            ?assertNotEqual(nomatch, binary:match(Log, <<"started">>)),
            ?assertEqual(
                {error, enoent}, file:read_file_info(filename:join(Work, "environment.json"))
            )
        after
            ok = file:del_dir_r(Base)
        end
    end}.

native_builder_retains_log_when_output_limit_is_exceeded_test_() ->
    {timeout, 30, fun() ->
        Base = filename:absname(
            filename:join([
                "_build",
                "update-fixtures",
                "builder-output-" ++
                    binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16), lowercase))
            ])
        ),
        Bin = filename:join(Base, "bin"),
        Work = filename:join(Base, "work"),
        Ca = filename:join(Base, "ca.crt"),
        Podman = filename:join(Bin, "podman"),
        ok = filelib:ensure_dir(filename:join(Bin, "placeholder")),
        try
            ok = file:write_file(Ca, <<"-----BEGIN CERTIFICATE-----\nfixture\n">>),
            ok = file:write_file(Podman, <<"#!/bin/sh\nhead -c 34000000 /dev/zero\n">>),
            ok = file:change_mode(Podman, 8#755),
            Port = open_port({spawn_executable, os:find_executable("escript")}, [
                binary,
                exit_status,
                stderr_to_stdout,
                use_stdio,
                {env, [{"PATH", Bin ++ ":" ++ os:getenv("PATH")}]},
                {args, [
                    "scripts/build_native_environment.escript",
                    "--base-image",
                    "docker.io/library/ubuntu@sha256:" ++ lists:duplicate(64, $a),
                    "--snapshot",
                    "20261119T000000Z",
                    "--ca-bundle",
                    Ca,
                    "--work",
                    Work
                ]}
            ]),
            {2, Output} = plan_output(Port, <<>>),
            ?assertNotEqual(nomatch, binary:match(Output, <<"output exceeded">>)),
            {ok, Info} = file:read_file_info(filename:join(Work, "build.log")),
            ?assert(element(2, Info) > 0),
            ?assertEqual(
                {error, enoent}, file:read_file_info(filename:join(Work, "environment.json"))
            )
        after
            ok = file:del_dir_r(Base)
        end
    end}.

native_builder_requires_installed_archive_evidence_test_() ->
    {timeout, 30, fun() ->
        Base = filename:absname(
            filename:join([
                "_build",
                "update-fixtures",
                "builder-evidence-" ++
                    binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16), lowercase))
            ])
        ),
        Bin = filename:join(Base, "bin"),
        Ca = filename:join(Base, "ca.crt"),
        Podman = filename:join(Bin, "podman"),
        ok = filelib:ensure_dir(filename:join(Bin, "placeholder")),
        try
            ok = file:write_file(Ca, <<"-----BEGIN CERTIFICATE-----\nfixture\n">>),
            ok = file:write_file(Podman, <<
                "#!/bin/sh\n"
                "if [ \"$1\" = build ]; then\n"
                "  while [ \"$1\" != --iidfile ]; do shift; done\n"
                "  shift; printf 'sha256:%064d\\n' 0 > \"$1\"\n"
                "  if [ \"$MISSING_ARCHIVES\" = mutate ]; then\n"
                "    printf changed > \"$(dirname \"$1\")/native-package-archives.sh\"\n"
                "  fi\n"
                "  if [ \"$MISSING_ARCHIVES\" = mutate-recipe ]; then\n"
                "    printf changed > \"$(dirname \"$1\")/Containerfile\"\n"
                "  fi\n"
                "  if [ \"$MISSING_ARCHIVES\" = mutate-ca ]; then\n"
                "    printf changed > \"$(dirname \"$1\")/bootstrap-ca.crt\"\n"
                "  fi\n"
                "  exit 0\n"
                "fi\n"
                "for arg in \"$@\"; do\n"
                "  if [ \"$arg\" = /usr/share/opendsc-builder/installed-archives.sha256 ]"
                " && [ \"$MISSING_ARCHIVES\" = yes ]; then exit 42; fi\n"
                "done\n"
                "printf 'evidence\\n'\n"
            >>),
            ok = file:change_mode(Podman, 8#755),
            Run = fun(Work, Missing) ->
                Port = open_port({spawn_executable, os:find_executable("escript")}, [
                    binary,
                    exit_status,
                    stderr_to_stdout,
                    use_stdio,
                    {env, [
                        {"PATH", Bin ++ ":" ++ os:getenv("PATH")},
                        {"MISSING_ARCHIVES", Missing}
                    ]},
                    {args, [
                        "scripts/build_native_environment.escript",
                        "--base-image",
                        "docker.io/library/ubuntu@sha256:" ++ lists:duplicate(64, $a),
                        "--snapshot",
                        "20261119T000000Z",
                        "--ca-bundle",
                        Ca,
                        "--work",
                        Work
                    ]}
                ]),
                plan_output(Port, <<>>)
            end,
            MissingWork = filename:join(Base, "missing"),
            {2, Error} = Run(MissingWork, "yes"),
            ?assertNotEqual(nomatch, binary:match(Error, <<"Cannot inspect builder evidence">>)),
            ?assertEqual(
                {error, enoent}, file:read_file_info(filename:join(MissingWork, "environment.json"))
            ),
            CompleteWork = filename:join(Base, "complete"),
            {0, _} = Run(CompleteWork, "no"),
            {ok, Bytes} = file:read_file(filename:join(CompleteWork, "environment.json")),
            Report = json:decode(Bytes),
            ?assert(maps:is_key(<<"installed-archives.sha256">>, maps:get(<<"evidence">>, Report))),
            {ok, ArchiveScript} = file:read_file("scripts/native-package-archives.sh"),
            ?assertEqual(
                binary:encode_hex(crypto:hash(sha256, ArchiveScript), lowercase),
                maps:get(<<"archive_script_sha256">>, Report)
            ),
            ?assertEqual(false, maps:get(<<"complete_inventory">>, Report)),
            ?assertEqual(false, maps:get(<<"independent_provenance">>, Report)),
            {2, _} = Run(CompleteWork, "no"),
            ?assertEqual(
                {ok, Bytes}, file:read_file(filename:join(CompleteWork, "environment.json"))
            ),
            lists:foreach(
                fun(Mode) ->
                    MutatedWork = filename:join(Base, Mode),
                    {2, MutatedError} = Run(MutatedWork, Mode),
                    ?assertNotEqual(
                        nomatch, binary:match(MutatedError, <<"Builder inputs changed">>)
                    ),
                    ?assertEqual(
                        {error, enoent},
                        file:read_file_info(filename:join(MutatedWork, "environment.json"))
                    )
                end,
                ["mutate", "mutate-recipe", "mutate-ca"]
            )
        after
            ok = file:del_dir_r(Base)
        end
    end}.

native_package_archive_reconciliation_test_() ->
    {timeout, 60, fun() ->
        Base = filename:absname(
            filename:join([
                "_build",
                "update-fixtures",
                "native-archives-" ++
                    binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16), lowercase))
            ])
        ),
        Bin = filename:join(Base, "bin"),
        ok = filelib:ensure_dir(filename:join(Bin, "placeholder")),
        try
            Dpkg = os:find_executable("dpkg-deb"),
            Package = fun(Name) ->
                Dir = filename:join(Base, Name),
                ok = filelib:ensure_dir(filename:join([Dir, "DEBIAN", "control"])),
                ok = file:write_file(filename:join([Dir, "DEBIAN", "control"]), [
                    "Package: ",
                    Name,
                    "\nVersion: 1.0\nArchitecture: amd64\n",
                    "Maintainer: Test <test@example.invalid>\nDescription: fixture\n"
                ]),
                Archive = filename:join(Base, Name ++ ".deb"),
                Port = open_port({spawn_executable, Dpkg}, [
                    binary,
                    exit_status,
                    stderr_to_stdout,
                    use_stdio,
                    {args, ["--build", Dir, Archive]}
                ]),
                {0, _} = plan_output(Port, <<>>),
                Archive
            end,
            Present = Package("present"),
            Missing = Package("missing"),
            Extra = Package("extra"),
            Packages = filename:join(Base, "packages.tsv"),
            ok = file:write_file(Packages, <<
                "missing\t1.0\tmissing\t1.0\tamd64\tii \n"
                "present\t1.0\tpresent\t1.0\tamd64\tii \n"
            >>),
            Apt = filename:join(Bin, "apt-get"),
            ok = file:write_file(Apt, <<
                "#!/bin/sh\n"
                "printf '%s\\n' \"$@\" > \"$APT_LOG\"\n"
                "if [ \"$APT_MODE\" = download ]; then cp \"$FIXTURE_ARCHIVE\" .; fi\n"
                "if [ \"$APT_MODE\" = both ]; then cp \"$FIXTURE_ARCHIVE\" \"$FIXTURE_PRESENT\" .; fi\n"
            >>),
            ok = file:change_mode(Apt, 8#755),
            Run = fun(Name, Mode, Cached) ->
                Cache = filename:join(Base, Name ++ "-cache"),
                Target = filename:join(Base, Name ++ "-target"),
                Manifest = filename:join(Base, Name ++ ".sha256"),
                Log = filename:join(Base, Name ++ ".apt.log"),
                ok = file:make_dir(Cache),
                ok = file:make_dir(Target),
                lists:foreach(
                    fun(Archive) ->
                        {ok, _} = file:copy(
                            Archive, filename:join(Cache, filename:basename(Archive))
                        )
                    end,
                    Cached
                ),
                Port = open_port({spawn_executable, os:find_executable("sh")}, [
                    binary,
                    exit_status,
                    stderr_to_stdout,
                    use_stdio,
                    {env, [
                        {"PATH", Bin ++ ":" ++ os:getenv("PATH")},
                        {"APT_LOG", Log},
                        {"APT_MODE", Mode},
                        {"FIXTURE_ARCHIVE", Missing},
                        {"FIXTURE_PRESENT", Present}
                    ]},
                    {args, [
                        "scripts/native-package-archives.sh",
                        Packages,
                        Cache,
                        Target,
                        "fixture-ca",
                        "fixture-sources",
                        Manifest
                    ]}
                ]),
                {Status, Output} = plan_output(Port, <<>>),
                {Status, Output, Manifest, Log}
            end,
            {0, _, GoodManifest, GoodLog} = Run("complete", "download", [Present]),
            {ok, GoodBytes} = file:read_file(GoodManifest),
            ?assertNotEqual(nomatch, binary:match(GoodBytes, <<"present.deb">>)),
            ?assertNotEqual(nomatch, binary:match(GoodBytes, <<"missing.deb">>)),
            {ok, AptBytes} = file:read_file(GoodLog),
            ?assertNotEqual(nomatch, binary:match(AptBytes, <<"missing=1.0">>)),
            ?assertEqual(nomatch, binary:match(AptBytes, <<"present=1.0">>)),
            {0, _, UncachedManifest, UncachedLog} = Run("uncached", "both", []),
            {ok, _} = file:read_file(UncachedManifest),
            {ok, UncachedArgs} = file:read_file(UncachedLog),
            ?assertNotEqual(nomatch, binary:match(UncachedArgs, <<"present=1.0">>)),
            ?assertNotEqual(nomatch, binary:match(UncachedArgs, <<"missing=1.0">>)),
            {ExtraStatus, ExtraOutput, ExtraManifest, ExtraLog} = Run("extra", "download", [
                Present, Extra
            ]),
            ?assertNotEqual(0, ExtraStatus),
            ?assertNotEqual(
                nomatch, binary:match(ExtraOutput, <<"Unexpected cached package identity">>)
            ),
            ?assertEqual({error, enoent}, file:read_file_info(ExtraManifest)),
            ?assertEqual({error, enoent}, file:read_file_info(ExtraLog)),
            {MissingStatus, MissingOutput, MissingManifest, _} = Run("missing", "skip", [Present]),
            ?assertNotEqual(0, MissingStatus),
            ?assertNotEqual(
                nomatch, binary:match(MissingOutput, <<"Installed package archives do not match">>)
            ),
            ?assertEqual({error, enoent}, file:read_file_info(MissingManifest)),
            Corrupt = filename:join(Base, "corrupt.deb"),
            ok = file:write_file(Corrupt, <<"invalid archive">>),
            {CorruptStatus, _, CorruptManifest, _} = Run("corrupt", "download", [Present, Corrupt]),
            ?assertNotEqual(0, CorruptStatus),
            ?assertEqual({error, enoent}, file:read_file_info(CorruptManifest)),
            PreserveManifest = filename:join(Base, "preserve.sha256"),
            ok = file:write_file(PreserveManifest, <<"existing\n">>),
            {PreserveStatus, PreserveOutput, PreserveManifest, PreserveLog} = Run(
                "preserve", "download", [Present]
            ),
            ?assertNotEqual(0, PreserveStatus),
            ?assertNotEqual(nomatch, binary:match(PreserveOutput, <<"Manifest already exists">>)),
            ?assertEqual({ok, <<"existing\n">>}, file:read_file(PreserveManifest)),
            ?assertEqual({error, enoent}, file:read_file_info(PreserveLog))
        after
            ok = file:del_dir_r(Base)
        end
    end}.

hex_archive_comparison_checks_contents_modes_and_paths_test_() ->
    {timeout, 60, fun() ->
        Base = filename:absname(
            filename:join([
                "_build",
                "update-fixtures",
                "hex-compare-" ++
                    binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16), lowercase))
            ])
        ),
        ok = filelib:ensure_dir(filename:join(Base, "placeholder")),
        try
            Entry = fun(Name, Bytes, Mode, Time) ->
                {Name, Bytes, #file_info{
                    size = byte_size(Bytes), type = regular, mode = Mode, mtime = Time
                }}
            end,
            T1 = {{2020, 1, 1}, {0, 0, 0}},
            T2 = {{2021, 1, 1}, {0, 0, 0}},
            App1 = Entry(
                "hex/ebin/hex.app", <<"{application,hex,[{vsn,\"2.7.0\"}]}.\n">>, 8#644, T1
            ),
            Data1 = Entry("hex/bin/tool", <<"data">>, 8#755, T1),
            Write = fun(Name, Entries) ->
                Path = filename:join(Base, Name ++ ".ez"),
                {ok, _} = zip:create(Path, Entries, []),
                Path
            end,
            First = Write("first", [App1, Data1]),
            Same = Write("same", [
                Entry("hex/bin/tool", <<"data">>, 8#755, T2),
                Entry("hex/ebin/hex.app", <<"{application,hex,[{vsn,\"2.7.0\"}]}.\n">>, 8#644, T2)
            ]),
            Different = Write("different", [App1, Entry("hex/bin/tool", <<"other">>, 8#755, T1)]),
            Mode = Write("mode", [App1, Entry("hex/bin/tool", <<"data">>, 8#644, T1)]),
            Missing = Write("missing", [App1]),
            Unsafe = Write("unsafe", [App1, Entry("hex/../escape", <<"data">>, 8#644, T1)]),
            Duplicate = Write("duplicate", [App1, App1]),
            InvalidApp = Write("invalid-app", [Entry("hex/ebin/hex.app", <<"invalid">>, 8#644, T1)]),
            Symlink = Write("symlink", [App1]),
            {ok, SymlinkBytes} = file:read_file(Symlink),
            {CentralOffset, _} = binary:match(SymlinkBytes, <<16#50, 16#4b, 1, 2>>),
            AttributeOffset = CentralOffset + 38,
            <<Prefix:AttributeOffset/binary, _:32, Suffix/binary>> = SymlinkBytes,
            ok = file:write_file(
                Symlink, <<Prefix/binary, (8#120777 bsl 16):32/little, Suffix/binary>>
            ),
            ConflictingName = Write("conflicting-name", [App1]),
            {ok, ConflictingBytes} = file:read_file(ConflictingName),
            ok = file:write_file(
                ConflictingName,
                binary:replace(ConflictingBytes, <<"hex/ebin/hex.app">>, <<"hex/ebin/fex.app">>)
            ),
            BadCrc = Write("bad-crc", [App1]),
            {ok, CrcBytes} = file:read_file(BadCrc),
            {CrcCentralOffset, _} = binary:match(CrcBytes, <<16#50, 16#4b, 1, 2>>),
            <<LocalPrefix:14/binary, _:32, LocalSuffix/binary>> = CrcBytes,
            LocalBadCrc = <<LocalPrefix/binary, 0:32, LocalSuffix/binary>>,
            CrcOffset = CrcCentralOffset + 16,
            <<CrcPrefix:CrcOffset/binary, _:32, CrcSuffix/binary>> = LocalBadCrc,
            ok = file:write_file(BadCrc, <<CrcPrefix/binary, 0:32, CrcSuffix/binary>>),
            Run = fun(A, B) -> run_update_cli(["scripts/compare_hex_archives.escript", A, B]) end,
            {0, Output} = Run(First, Same),
            Report = json:decode(string:trim(Output)),
            ?assertEqual(2, maps:get(<<"entry_count">>, Report)),
            ?assertEqual(<<"2.7.0">>, maps:get(<<"version">>, Report)),
            ?assertEqual(false, maps:get(<<"independent_provenance">>, Report)),
            ?assertEqual(64, byte_size(maps:get(<<"normalized_sha256">>, Report))),
            lists:foreach(
                fun(Path) ->
                    {1, _} = Run(First, Path)
                end,
                [Different, Mode, Missing]
            ),
            lists:foreach(
                fun(Path) ->
                    {2, _} = Run(First, Path)
                end,
                [
                    Unsafe,
                    Duplicate,
                    InvalidApp,
                    Symlink,
                    ConflictingName,
                    BadCrc,
                    filename:join(Base, "absent")
                ]
            )
        after
            ok = file:del_dir_r(Base)
        end
    end}.

native_hex_build_isolates_work_and_checks_source_test_() ->
    {timeout, 60, fun() ->
        Base = filename:absname(
            filename:join([
                "_build",
                "update-fixtures",
                "hex-build-" ++
                    binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16), lowercase))
            ])
        ),
        SourceDir = filename:join(Base, "source"),
        Elixir = filename:join(Base, "elixir"),
        Otp = filename:join(Base, "otp"),
        ok = filelib:ensure_dir(filename:join([Elixir, "bin", "placeholder"])),
        ok = file:make_dir(SourceDir),
        ok = file:make_dir(Otp),
        try
            ok = file:write_file(filename:join(SourceDir, "source"), <<"fixture">>),
            Archive = filename:join(Base, "source.tar"),
            Tar = open_port({spawn_executable, os:find_executable("tar")}, [
                binary,
                exit_status,
                stderr_to_stdout,
                use_stdio,
                {args, ["-cf", Archive, "-C", SourceDir, "."]}
            ]),
            {0, _} = plan_output(Tar, <<>>),
            {ok, ArchiveBytes} = file:read_file(Archive),
            Hash = binary_to_list(binary:encode_hex(crypto:hash(sha256, ArchiveBytes), lowercase)),
            Mix = filename:join([Elixir, "bin", "mix"]),
            ok = file:write_file(Mix, <<
                "#!/bin/sh\nset -eu\n"
                "test \"$MIX_ENV\" = prod && test -d \"$HOME\" && test -d \"$MIX_HOME\"\n"
                "test -d \"$HEX_HOME\" && test \"$1\" = archive.build && test \"$2\" = -o\n"
                "test \"$(cat source)\" = fixture\n"
                "if [ \"$MUTATE_SOURCE\" = yes ]; then printf x >> \"$SOURCE_ARCHIVE\"; fi\n"
                "if [ \"$MUTATE_SOURCE\" = fail ]; then exit 7; fi\n"
                "printf archive > \"$3\"\n"
            >>),
            ok = file:change_mode(Mix, 8#755),
            Run = fun(Name, Mutation, ExpectedHash) ->
                Work = filename:join(Base, Name ++ "-work"),
                Output = filename:join(Base, Name ++ "-output"),
                ok = file:make_dir(Work),
                ok = file:make_dir(Output),
                Port = open_port({spawn_executable, os:find_executable("sh")}, [
                    binary,
                    exit_status,
                    stderr_to_stdout,
                    use_stdio,
                    {env, [
                        {"HEX_SOURCE_SHA256", ExpectedHash},
                        {"SOURCE_ARCHIVE", Archive},
                        {"MUTATE_SOURCE", Mutation}
                    ]},
                    {args, ["scripts/native-hex-build.sh", Archive, Work, Output, Otp, Elixir]}
                ]),
                {Status, OutputBytes} = plan_output(Port, <<>>),
                {Status, OutputBytes, Work, Output}
            end,
            {0, _, Work1, Output1} = Run("one", "no", Hash),
            {0, _, Work2, Output2} = Run("two", "no", Hash),
            ?assertNotEqual(Work1, Work2),
            ?assertEqual({ok, <<"archive">>}, file:read_file(filename:join(Output1, "hex.ez"))),
            ?assertEqual({ok, <<"archive">>}, file:read_file(filename:join(Output2, "hex.ez"))),
            {Bad, _, _, BadOutput} = Run("bad", "no", lists:duplicate(64, $0)),
            ?assertNotEqual(0, Bad),
            ?assertEqual({error, enoent}, file:read_file_info(filename:join(BadOutput, "hex.ez"))),
            {Failed, _, _, FailedOutput} = Run("failed", "fail", Hash),
            ?assertNotEqual(0, Failed),
            ?assertEqual(
                {error, enoent}, file:read_file_info(filename:join(FailedOutput, "hex.ez"))
            ),
            {Changed, _, _, ChangedOutput} = Run("changed", "yes", Hash),
            ?assertNotEqual(0, Changed),
            ?assertEqual(
                {error, enoent}, file:read_file_info(filename:join(ChangedOutput, "hex.ez"))
            )
        after
            ok = file:del_dir_r(Base)
        end
    end}.

native_project_build_isolates_caches_and_preserves_locks_test_() ->
    {timeout, 60, fun() ->
        Base = filename:absname(
            filename:join([
                "_build",
                "update-fixtures",
                "project-build-" ++
                    binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16), lowercase))
            ])
        ),
        Input = filename:join(Base, "input"),
        Project = filename:join(Base, "fixture-project"),
        Elixir = filename:join(Base, "elixir"),
        Otp = filename:join(Base, "otp"),
        ok = filelib:ensure_dir(filename:join([Project, "apps", "nf", "opendsc_management", "placeholder"])),
        ok = filelib:ensure_dir(filename:join([Project, "config", "tooling.lock"])),
        ok = filelib:ensure_dir(filename:join([Elixir, "bin", "placeholder"])),
        ok = filelib:ensure_dir(filename:join([Otp, "bin", "placeholder"])),
        ok = file:make_dir(Input),
        try
            ok = file:write_file(filename:join(Project, "rebar.lock"), <<"rebar lock\n">>),
            ok = file:write_file(
                filename:join([Project, "apps", "nf", "opendsc_management", "mix.lock"]), <<"mix lock\n">>
            ),
            ok = file:write_file(
                filename:join([Project, "config", "tooling.lock"]), <<"tooling lock\n">>
            ),
            Source = filename:join(Input, "source.tar"),
            Tar = open_port({spawn_executable, os:find_executable("tar")}, [
                binary,
                exit_status,
                stderr_to_stdout,
                use_stdio,
                {args, ["-cf", Source, "-C", Project, "."]}
            ]),
            {0, _} = plan_output(Tar, <<>>),
            Hex = filename:join(Input, "hex.ez"),
            Ca = filename:join(Input, "ca.crt"),
            Rebar = filename:join(Input, "rebar3"),
            Escript = filename:join(Input, "escript"),
            Mix = filename:join([Elixir, "bin", "mix"]),
            Copy = filename:join([Elixir, "bin", "cp"]),
            ok = file:write_file(Hex, <<"hex fixture">>),
            ok = file:write_file(Ca, <<"ca fixture">>),
            ok = file:write_file(Mix, <<
                "#!/bin/sh\nset -eu\n"
                "test -d \"$HOME\" && test -d \"$MIX_HOME\" && test -d \"$HEX_HOME\"\n"
                "case \"$1\" in archive.install) test -f \"$2\";;\n"
                "deps.get) test \"$MIX_ENV\" = prod -o \"$MIX_ENV\" = dev -o \"$MIX_ENV\" = test\n"
                "  mkdir -p \"$HEX_HOME/packages/hexpm\"\n"
                "  if [ \"$MUTATE_LOCK\" != missing-hex ]; then\n"
                "    printf package > \"$HEX_HOME/packages/hexpm/fixture_pkg-1.0.0.tar\"\n"
                "  fi;;\n"
                "run) printf '{\"packages\":[{\"name\":\"fixture_pkg\","
                "\"package\":\"fixture_pkg\",\"version\":\"1.0.0\","
                "\"inner_checksum\":\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\","
                "\"checksum\":\"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"}]}' ;;\n"
                "*) exit 7;; esac\n"
            >>),
            ok = file:change_mode(Mix, 8#755),
            ok = file:write_file(Escript, <<
                "#!/bin/sh\nset -eu\n"
                "if [ \"$1\" = scripts/dependencies.escript ]; then\n"
                "  shift; test \"$1\" = native-observation; shift\n"
                "  output=; while [ \"$#\" -gt 0 ]; do\n"
                "    if [ \"$1\" = --output ]; then output=$2; shift 2; else shift; fi\n"
                "  done\n"
                "  test -n \"$output\"\n"
                "  if [ \"$MUTATE_LOCK\" = native-platform ]; then "
                "printf 'Unsupported native platform\\n' >&2; exit 2; fi\n"
                "  printf '{\"scope\":\"native-release-observation\","
                "\"complete_inventory\":false,\"audit_performed\":false,"
                "\"source_revision\":null,\"platform\":\"ubuntu:26.04:amd64\","
                "\"native_system_inputs\":{\"distribution\":\"ubuntu\","
                "\"release\":\"26.04\",\"architecture\":\"amd64\","
                "\"packages\":[{\"name\":\"libc6\",\"version\":\"2.43\","
                "\"source_package\":\"glibc\",\"source_version\":\"2.43\"}],"
                "\"libraries\":[{\"name\":\"libc.so.6\"}]}}\\n' > \"$output\"\n"
                "  exit 0\n"
                "fi\n"
                "test -f \"$1\" && test -f \"$2/rebar.lock\" && test -f \"$3\"\n"
                "test -d \"$4\" && test -d \"$5\"\n"
                "printf '{\"management_lock_reconciled\":true,\"mix_cache_reconciled\":true,"
                "\"mix_packages\":1,\"rebar_cache_reconciled\":true,\"rebar_packages\":1,"
                "\"runtime_lock_reconciled\":true}\\n'\n"
            >>),
            ok = file:change_mode(Escript, 8#755),
            ok = file:write_file(Copy, <<
                "#!/bin/sh\nset -eu\n"
                "if [ \"$MUTATE_LOCK\" = copy-fail ]; then\n"
                "  case \"$2\" in */release-normalized.tar|*/.release-normalized.tar.tmp)\n"
                "    printf partial > \"$2\"; exit 7;; esac\n"
                "fi\n"
                "exec /bin/cp \"$@\"\n"
            >>),
            ok = file:change_mode(Copy, 8#755),
            ok = file:write_file(Rebar, <<
                "#!/bin/sh\nset -eu\n"
                "test \"$1\" = release && test -d \"$REBAR_CACHE_DIR\"\n"
                "mkdir -p \"$REBAR_CACHE_DIR/hex/hexpm/packages\"\n"
                "if [ \"$MUTATE_LOCK\" = cache-drift ]; then\n"
                "  printf changed > \"$REBAR_CACHE_DIR/hex/hexpm/packages/fixture_pkg-1.0.0.tar\"\n"
                "else\n"
                "  printf package > \"$REBAR_CACHE_DIR/hex/hexpm/packages/fixture_pkg-1.0.0.tar\"\n"
                "fi\n"
                "if [ \"$MUTATE_LOCK\" = yes ]; then printf changed >> rebar.lock; fi\n"
                "if [ \"$MUTATE_LOCK\" = mix ]; then printf changed >> apps/nf/opendsc_management/mix.lock; fi\n"
                "if [ \"$MUTATE_LOCK\" = tooling ]; then printf changed >> config/tooling.lock; fi\n"
                "if [ \"$MUTATE_LOCK\" = fail ]; then exit 7; fi\n"
                "if [ \"$MUTATE_LOCK\" = input ]; then printf changed >> \"$0\"; fi\n"
                "mkdir -p _build/default/rel/opendsc/bin\n"
                "printf release > _build/default/rel/opendsc/bin/opendsc\n"
            >>),
            ok = file:change_mode(Rebar, 8#755),
            Hash = fun(Path) ->
                {ok, Bytes} = file:read_file(Path),
                binary_to_list(binary:encode_hex(crypto:hash(sha256, Bytes), lowercase))
            end,
            Run = fun(Name, Mutation, SourceHash) ->
                Work = filename:join(Base, Name ++ "-work"),
                Output = filename:join(Base, Name ++ "-output"),
                ok = file:make_dir(Work),
                ok = file:make_dir(Output),
                case Name of
                    "existing" ->
                        ok = file:write_file(filename:join(Output, "sentinel"), <<"preserved">>);
                    _ ->
                        ok
                end,
                Port = open_port({spawn_executable, os:find_executable("sh")}, [
                    binary,
                    exit_status,
                    stderr_to_stdout,
                    use_stdio,
                    {env, [
                        {"PROJECT_SOURCE_SHA256", SourceHash},
                        {"REBAR_SHA256", Hash(Rebar)},
                        {"HEX_ARCHIVE_SHA256", Hash(Hex)},
                        {"CA_SHA256", Hash(Ca)},
                        {"MUTATE_LOCK", Mutation},
                        {"PATH", filename:join(Elixir, "bin") ++ ":" ++
                            filename:join(Otp, "bin") ++ ":" ++ Input ++ ":" ++ os:getenv("PATH")}
                    ]},
                    {args, ["scripts/native-project-build.sh", Input, Work, Output, Otp, Elixir]}
                ]),
                {Status, OutputBytes} = plan_output(Port, <<>>),
                {Status, OutputBytes, Work, Output}
            end,
            {0, _, Work1, Output1} = Run("one", "no", Hash(Source)),
            {0, _, Work2, Output2} = Run("two", "no", Hash(Source)),
            {ok, Release1} = file:read_file(filename:join(Output1, "release-normalized.tar")),
            ?assertEqual(
                {ok, Release1}, file:read_file(filename:join(Output2, "release-normalized.tar"))
            ),
            {ok, NativeObservation} = file:read_file(
                filename:join(Output1, "native-observation.json")
            ),
            ?assertNotEqual(<<>>, NativeObservation),
            ?assertEqual(
                {ok, NativeObservation},
                file:read_file(filename:join(Output2, "native-observation.json"))
            ),
            ?assertEqual(
                {ok, <<"package">>},
                file:read_file(filename:join([
                    Work1, "hex", "packages", "hexpm", "fixture_pkg-1.0.0.tar"
                ]))
            ),
            ?assertEqual(
                {ok, <<"package">>},
                file:read_file(filename:join([
                    Work2, "hex", "packages", "hexpm", "fixture_pkg-1.0.0.tar"
                ]))
            ),
            HexDigest = Hash(filename:join([
                Output1, "hex-cache", "packages", "hexpm", "fixture_pkg-1.0.0.tar"
            ])),
            RebarDigest = Hash(filename:join([
                Output1, "rebar-cache", "hex", "hexpm", "packages", "fixture_pkg-1.0.0.tar"
            ])),
            Manifest = iolist_to_binary([
                HexDigest, "  hex-cache/packages/hexpm/fixture_pkg-1.0.0.tar\n",
                RebarDigest,
                "  rebar-cache/hex/hexpm/packages/fixture_pkg-1.0.0.tar\n"
            ]),
            ReadManifest = fun(Output) ->
                file:read_file(filename:join(Output, "cache-archives.sha256"))
            end,
            ?assertEqual({ok, Manifest}, ReadManifest(Output1)),
            ?assertEqual({ok, Manifest}, ReadManifest(Output2)),
            ?assertEqual(
                {ok, <<"{\"management_lock_reconciled\":true,\"mix_cache_reconciled\":true,"
                    "\"mix_packages\":1,\"rebar_cache_reconciled\":true,\"rebar_packages\":1,"
                    "\"runtime_lock_reconciled\":true}\n">>},
                file:read_file(filename:join(Output1, "cache-reconciliation.json"))
            ),
            {ok, LockManifest} = file:read_file(filename:join(Output1, "locks.sha256")),
            ToolingDigest = Hash(filename:join([Project, "config", "tooling.lock"])),
            ToolingLine = iolist_to_binary([ToolingDigest, "  config/tooling.lock\n"]),
            ?assertNotEqual(nomatch, binary:match(LockManifest, ToolingLine)),
            {0, _, _, DriftOutput} = Run("cache-drift", "cache-drift", Hash(Source)),
            ?assertEqual(
                {ok, Release1}, file:read_file(filename:join(DriftOutput, "release-normalized.tar"))
            ),
            ?assertMatch({ok, _}, ReadManifest(DriftOutput)),
            ?assertNotEqual({ok, Manifest}, ReadManifest(DriftOutput)),
            VerifyCache = fun(Name, Output) ->
                VerifyWork = filename:join(Base, Name ++ "-verify"),
                ok = file:make_dir(VerifyWork),
                VerifyPort = open_port({spawn_executable, os:find_executable("sh")}, [
                    binary,
                    exit_status,
                    stderr_to_stdout,
                    use_stdio,
                    {args, [
                        "scripts/native-project-build.sh", "--verify-cache", Output, VerifyWork
                    ]}
                ]),
                plan_output(VerifyPort, <<>>)
            end,
            {0, _} = VerifyCache("matching", Output1),
            ok = file:write_file(
                filename:join([
                    Output1, "rebar-cache", "hex", "hexpm", "packages", "fixture_pkg-1.0.0.tar"
                ]),
                <<"changed">>
            ),
            {1, CacheError} = VerifyCache("changed", Output1),
            ?assertNotEqual(nomatch, binary:match(CacheError, <<"Cache archive manifest differs">>)),
            {MissingStatus, MissingLog, _, MissingOutput} = Run(
                "missing-hex", "missing-hex", Hash(Source)
            ),
            ?assertNotEqual(0, MissingStatus),
            ?assertNotEqual(nomatch, binary:match(MissingLog, <<"No package archives found">>)),
            ?assertEqual({error, enoent}, ReadManifest(MissingOutput)),
            ?assertEqual(
                {error, enoent},
                file:read_file_info(filename:join(MissingOutput, "release-normalized.tar"))
            ),
            ?assertNotEqual(Work1, Work2),
            {BadStatus, _, _, BadOutput} = Run("bad-source", "no", lists:duplicate(64, $0)),
            ?assertNotEqual(0, BadStatus),
            ?assertEqual(
                {error, enoent},
                file:read_file_info(filename:join(BadOutput, "release-normalized.tar"))
            ),
            {ExistingStatus, _, _, ExistingOutput} = Run("existing", "no", Hash(Source)),
            ?assertNotEqual(0, ExistingStatus),
            ?assertEqual(
                {ok, <<"preserved">>}, file:read_file(filename:join(ExistingOutput, "sentinel"))
            ),
            {MutatedStatus, _, _, MutatedOutput} = Run("mutated", "yes", Hash(Source)),
            ?assertNotEqual(0, MutatedStatus),
            ?assertEqual(
                {error, enoent},
                file:read_file_info(filename:join(MutatedOutput, "release-normalized.tar"))
            ),
            lists:foreach(
                fun(Mutation) ->
                    {Status, _, _, FailedOutput} = Run(Mutation, Mutation, Hash(Source)),
                    ?assertNotEqual(0, Status),
                    ?assertEqual(
                        {error, enoent},
                        file:read_file_info(
                            filename:join(FailedOutput, "release-normalized.tar")
                        )
                    )
                end,
                ["mix", "tooling", "fail", "copy-fail", "input"]
            ),
            {NativeStatus, _, _, NativeOutput} = Run(
                "unsupported-native", "native-platform", Hash(Source)
            ),
            ?assertNotEqual(0, NativeStatus),
            ?assertEqual(
                {error, enoent},
                file:read_file_info(filename:join(NativeOutput, "native-observation.json"))
            )
        after
            ok = file:del_dir_r(Base)
        end
    end}.

project_cache_lock_reconciliation_test_() ->
    {timeout, 30, fun() ->
        Base = filename:absname(
            filename:join([
                "_build",
                "update-fixtures",
                "project-cache-reconcile-" ++
                    binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16), lowercase))
            ])
        ),
        RebarCache = filename:join(Base, "rebar-cache"),
        HexCache = filename:join(Base, "hex-cache"),
        ToolingLock = filename:join(Base, "tooling.lock"),
        ok = filelib:ensure_dir(filename:join(RebarCache, "placeholder")),
        ok = file:make_dir(HexCache),
        try
            Inner = lists:duplicate(64, $a),
            UpperInner = string:uppercase(Inner),
            RebarArchive = filename:join(RebarCache, "fixture_pkg-1.0.0.tar"),
            HexArchive = filename:join(HexCache, "fixture_pkg-1.0.0.tar"),
            ChecksumFile = filename:join(Base, "CHECKSUM"),
            ok = file:write_file(ChecksumFile, UpperInner),
            Tar = open_port({spawn_executable, os:find_executable("tar")}, [
                binary,
                exit_status,
                stderr_to_stdout,
                use_stdio,
                {args, ["-cf", RebarArchive, "-C", Base, "CHECKSUM"]}
            ]),
            {0, _} = plan_output(Tar, <<>>),
            {ok, _} = file:copy(RebarArchive, HexArchive),
            {ok, ArchiveBytes} = file:read_file(RebarArchive),
            Outer = binary_to_list(
                binary:encode_hex(crypto:hash(sha256, ArchiveBytes), lowercase)
            ),
            RebarLock = filename:join(Base, "rebar.lock"),
            MixInventory = filename:join(Base, "mix-inventory.json"),
            ok = file:write_file(
                RebarLock,
                io_lib:format(
                    "~tp.~n~tp.~n",
                    [
                        {"1.2.0", [{<<"fixture_pkg">>, {pkg, <<"fixture_pkg">>, <<"1.0.0">>}, 0}]},
                        [
                            {pkg_hash, [{<<"fixture_pkg">>, list_to_binary(UpperInner)}]},
                            {pkg_hash_ext, [{<<"fixture_pkg">>, list_to_binary(string:uppercase(Outer))}]}
                        ]
                    ]
                )
            ),
            MixRow = json:encode(#{
                <<"packages">> => [
                    #{
                        <<"name">> => <<"fixture_pkg">>,
                        <<"package">> => <<"fixture_pkg">>,
                        <<"version">> => <<"1.0.0">>,
                        <<"inner_checksum">> => list_to_binary(Inner),
                        <<"checksum">> => list_to_binary(Outer)
                    }
                ]
            }),
            ok = file:write_file(MixInventory, MixRow),
            ok = file:write_file(ToolingLock, io_lib:format("~tp.~n", [
                #{
                    runtime_packages => [
                        #{name => fixture_pkg, version => "1.0.0", checksum => Outer}
                    ],
                    management => #{
                        packages => [
                            #{name => fixture_pkg, version => "1.0.0", checksum => Outer}
                        ]
                    }
                }
            ])),
            Args = [
                "scripts/reconcile_project_cache.escript",
                RebarLock,
                MixInventory,
                ToolingLock,
                RebarCache,
                HexCache
            ],
            {0, Report} = run_update_cli(Args),
            ?assertNotEqual(nomatch, binary:match(Report, <<"\"rebar_packages\":1">>)),
            ?assertNotEqual(nomatch, binary:match(Report, <<"\"mix_packages\":1">>)),
            MismatchedMix = json:encode(#{
                <<"packages">> => [
                    #{
                        <<"name">> => <<"fixture_pkg">>,
                        <<"package">> => <<"fixture_pkg">>,
                        <<"version">> => <<"1.0.0">>,
                        <<"inner_checksum">> => list_to_binary(Inner),
                        <<"checksum">> => list_to_binary(lists:duplicate(64, $b))
                    }
                ]
            }),
            ok = file:write_file(MixInventory, MismatchedMix),
            {2, LockMismatch} = run_update_cli(Args),
            ?assertNotEqual(
                nomatch, binary:match(LockMismatch, <<"Mix and rebar locks disagree">>)
            ),
            ok = file:write_file(MixInventory, MixRow),
            ok = file:write_file(ToolingLock, io_lib:format("~tp.~n", [
                #{
                    runtime_packages => [
                        #{name => fixture_pkg, version => "1.0.0", checksum => lists:duplicate(64, $b)}
                    ],
                    management => #{
                        packages => [
                            #{name => fixture_pkg, version => "1.0.0", checksum => Outer}
                        ]
                    }
                }
            ])),
            {2, ToolingMismatch} = run_update_cli(Args),
            ?assertNotEqual(
                nomatch, binary:match(ToolingMismatch, <<"rebar.lock differs from tooling runtime">>)
            ),
            ok = file:write_file(ToolingLock, io_lib:format("~tp.~n", [
                #{
                    runtime_packages => [
                        #{name => fixture_pkg, version => "1.0.0", checksum => Outer}
                    ],
                    management => #{
                        packages => [
                            #{name => fixture_pkg, version => "1.0.0", checksum => Outer}
                        ]
                    }
                }
            ])),
            ok = file:write_file(HexArchive, <<"tampered">>),
            {2, HashMismatch} = run_update_cli(Args),
            ?assertNotEqual(
                nomatch, binary:match(HashMismatch, <<"hex archive checksum mismatch">>)
            ),
            {ok, _} = file:copy(RebarArchive, HexArchive),
            Extra = filename:join(HexCache, "unexpected-1.0.0.tar"),
            {ok, _} = file:copy(HexArchive, Extra),
            {2, ExtraError} = run_update_cli(Args),
            ?assertNotEqual(nomatch, binary:match(ExtraError, <<"Unexpected hex cache archive">>)),
            ok = file:delete(Extra),
            ok = file:write_file(ChecksumFile, string:uppercase(lists:duplicate(64, $b))),
            TarInner = open_port({spawn_executable, os:find_executable("tar")}, [
                binary,
                exit_status,
                stderr_to_stdout,
                use_stdio,
                {args, ["-cf", RebarArchive, "-C", Base, "CHECKSUM"]}
            ]),
            {0, _} = plan_output(TarInner, <<>>),
            {ok, WrongArchiveBytes} = file:read_file(RebarArchive),
            WrongOuter = binary_to_list(
                binary:encode_hex(crypto:hash(sha256, WrongArchiveBytes), lowercase)
            ),
            {ok, _} = file:copy(RebarArchive, HexArchive),
            ok = file:write_file(
                RebarLock,
                io_lib:format("~tp.~n~tp.~n", [
                    {"1.2.0", [{<<"fixture_pkg">>, {pkg, <<"fixture_pkg">>, <<"1.0.0">>}, 0}]},
                    [
                        {pkg_hash, [{<<"fixture_pkg">>, list_to_binary(UpperInner)}]},
                        {pkg_hash_ext, [
                            {<<"fixture_pkg">>, list_to_binary(string:uppercase(WrongOuter))}
                        ]}
                    ]
                ])
            ),
            WrongMix = json:encode(#{
                <<"packages">> => [
                    #{
                        <<"name">> => <<"fixture_pkg">>,
                        <<"package">> => <<"fixture_pkg">>,
                        <<"version">> => <<"1.0.0">>,
                        <<"inner_checksum">> => list_to_binary(Inner),
                        <<"checksum">> => list_to_binary(WrongOuter)
                    }
                ]
            }),
            ok = file:write_file(MixInventory, WrongMix),
            ok = file:write_file(ToolingLock, io_lib:format("~tp.~n", [
                #{
                    runtime_packages => [
                        #{name => fixture_pkg, version => "1.0.0", checksum => WrongOuter}
                    ],
                    management => #{
                        packages => [
                            #{name => fixture_pkg, version => "1.0.0", checksum => WrongOuter}
                        ]
                    }
                }
            ])),
            {2, InnerMismatch} = run_update_cli(Args),
            ?assertNotEqual(
                nomatch, binary:match(InnerMismatch, <<"rebar archive inner checksum mismatch">>)
            )
        after
            ok = file:del_dir_r(Base)
        end
    end}.

native_otp_builder_rejects_bad_source_before_work_test_() ->
    {timeout, 30, fun() ->
        with_update_fixture_data(<<"not an OTP source archive">>, fun(Archive) ->
            Work = Archive ++ ".native-otp-work",
            Args = [
                "scripts/build_native_otp.escript",
                "--base-image",
                "docker.io/library/ubuntu@sha256:" ++ lists:duplicate(64, $a),
                "--snapshot",
                "20261119T000000Z",
                "--ca-bundle",
                Archive,
                "--otp-source",
                Archive,
                "--project-dir",
                ".",
                "--work",
                Work
            ],
            {2, Output} = run_update_cli(Args),
            ?assertNotEqual(
                nomatch, binary:match(Output, <<"OTP source archive digest mismatch">>)
            ),
            ?assertEqual({error, enoent}, file:read_file_info(Work)),
            ?assertEqual({ok, <<"not an OTP source archive">>}, file:read_file(Archive))
        end)
    end}.

native_otp_builder_rejects_mismatched_builds_test_() ->
    {timeout, 600, fun() ->
        Base = filename:absname(
            filename:join([
                "_build",
                "update-fixtures",
                "otp-build-" ++
                    binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16), lowercase))
            ])
        ),
        Scripts = filename:join(Base, "scripts"),
        Bin = filename:join(Base, "bin"),
        Project = filename:join(Base, "project"),
        ElixirProject = filename:join(Base, "elixir"),
        HexProject = filename:join(Base, "hex"),
        Config = filename:join(Project, "config"),
        Source = filename:join(Base, "otp.tar.gz"),
        Ca = filename:join(Base, "ca.crt"),
        ok = filelib:ensure_dir(filename:join(Scripts, "placeholder")),
        ok = file:make_dir(Bin),
        ok = file:make_dir(Project),
        ok = file:make_dir(ElixirProject),
        ok = file:make_dir(HexProject),
        ok = file:make_dir(Config),
        try
            lists:foreach(
                fun(Name) ->
                    {ok, _} = file:copy(
                        filename:join("scripts", Name), filename:join(Scripts, Name)
                    )
                end,
                [
                    "build_native_otp.escript",
                    "build_native_environment.escript",
                    "native-builder.Containerfile",
                    "native-package-archives.sh",
                    "native-otp-build.sh",
                    "native-elixir-build.sh",
                    "native-hex-build.sh",
                    "native-project-build.sh",
                    "reconcile_project_cache.escript",
                    "compare_hex_archives.escript",
                    "dependencies.escript"
                ]
            ),
            SourceBytes = <<"synthetic OTP source">>,
            SourceHash = binary_to_list(
                binary:encode_hex(crypto:hash(sha256, SourceBytes), lowercase)
            ),
            Git = os:find_executable("git"),
            GitRunIn = fun(Dir, Args) ->
                GitPort = open_port({spawn_executable, Git}, [
                    binary, exit_status, stderr_to_stdout, use_stdio, {cd, Dir}, {args, Args}
                ]),
                plan_output(GitPort, <<>>)
            end,
            GitRun = fun(Args) -> GitRunIn(Project, Args) end,
            ElixirGit = fun(Args) -> GitRunIn(ElixirProject, Args) end,
            {0, _} = ElixirGit(["init"]),
            {0, _} = ElixirGit([
                "remote", "add", "origin", "https://github.com/elixir-lang/elixir.git"
            ]),
            ok = file:write_file(filename:join(ElixirProject, "VERSION"), <<"1.20.5\n">>),
            {0, _} = ElixirGit(["add", "VERSION"]),
            {0, _} = ElixirGit([
                "-c",
                "user.name=Test",
                "-c",
                "user.email=test@example.invalid",
                "commit",
                "-m",
                "fixture"
            ]),
            {0, ElixirRevision} = ElixirGit(["rev-parse", "HEAD"]),
            HexGit = fun(Args) -> GitRunIn(HexProject, Args) end,
            {0, _} = HexGit(["init"]),
            {0, _} = HexGit(["remote", "add", "origin", "https://github.com/hexpm/hex.git"]),
            ok = file:write_file(filename:join(HexProject, "mix.exs"), <<"hex fixture\n">>),
            {0, _} = HexGit(["add", "mix.exs"]),
            {0, _} = HexGit([
                "-c",
                "user.name=Test",
                "-c",
                "user.email=test@example.invalid",
                "commit",
                "-m",
                "hex fixture"
            ]),
            {0, HexRevision} = HexGit(["rev-parse", "HEAD"]),
            HexArchive = filename:join(Base, "hex.ez"),
            DifferentHexArchive = filename:join(Base, "different-hex.ez"),
            Rebar = filename:join(Base, "rebar3"),
            RebarBytes = <<"fixture rebar3">>,
            ok = file:write_file(Rebar, RebarBytes),
            {ok, _} = zip:create(
                HexArchive, [{"hex/ebin/hex.app", <<"{application,hex,[{vsn,\"2.7.0\"}]}.\n">>}], []
            ),
            {ok, _} = zip:create(
                DifferentHexArchive,
                [{"hex/ebin/hex.app", <<"{application,hex,[{vsn,\"2.7.1\"}]}.\n">>}],
                []
            ),
            Lock = #{
                rebar => #{
                    sha256 => binary_to_list(binary:encode_hex(
                        crypto:hash(sha256, RebarBytes), lowercase
                    ))
                },
                otp_release => #{
                    version => "29.1.2",
                    source_root => "otp_src_29.1.2",
                    source_sha256 => SourceHash
                },
                management => #{
                    elixir_runtime => #{
                        version => "1.20.5",
                        source_repository => "https://github.com/elixir-lang/elixir.git",
                        source_revision => binary_to_list(string:trim(ElixirRevision))
                    },
                    hex_bootstrap => #{
                        version => "2.7.0",
                        source_repository => "https://github.com/hexpm/hex.git",
                        source_revision => binary_to_list(string:trim(HexRevision))
                    }
                }
            },
            LockPath = filename:join(Config, "tooling.lock"),
            ok = file:write_file(LockPath, io_lib:format("~tp.~n", [Lock])),
            {0, _} = GitRun(["init"]),
            {0, _} = GitRun(["remote", "add", "origin", "https://github.com/bertuola/OpenDSC.git"]),
            {0, _} = GitRun(["add", "config/tooling.lock"]),
            {0, _} = GitRun([
                "-c",
                "user.name=Test",
                "-c",
                "user.email=test@example.invalid",
                "commit",
                "-m",
                "fixture"
            ]),
            ok = file:write_file(Source, SourceBytes),
            ok = file:write_file(Ca, <<"-----BEGIN CERTIFICATE-----\nfixture\n">>),
            Podman = filename:join(Bin, "podman"),
            RealPodman = os:find_executable("podman"),
            ok = file:write_file(Podman, <<
                "#!/bin/sh\n"
                "if [ \"$MISMATCH\" = real-reuse ]; then\n"
                "  for arg in \"$@\"; do if [ \"$arg\" = /input/build.sh ]; then exit 92; fi; done\n"
                "  exec \"$REAL_PODMAN\" \"$@\"\n"
                "fi\n"
                "if [ \"$1\" = image ] && [ \"$2\" = inspect ]; then\n"
                "  if [ \"$MISMATCH\" = reuse-platform ]; then echo linux/arm64; else echo linux/amd64; fi\n"
                "  exit 0\n"
                "fi\n"
                "if [ \"$1\" = build ]; then\n"
                "  case \"$MISMATCH\" in reuse*) exit 91;; esac\n"
                "  while [ \"$1\" != --iidfile ]; do shift; done\n"
                "  shift; printf 'sha256:%064d\\n' 0 > \"$1\"; exit 0\n"
                "fi\n"
                "for arg in \"$@\"; do\n"
                "  case \"$arg\" in /usr/share/opendsc-builder/*)\n"
                "    if [ \"$MISMATCH\" = reuse-tamper ]; then echo altered; else echo evidence; fi\n"
                "    exit 0;; esac\n"
                "  if [ \"$arg\" = /input/build.sh ]; then\n"
                "    printf '%s\\n' \"$*\" >> \"$PODMAN_LOG\"\n"
                "    if [ \"$MISMATCH\" = reuse-changed ]; then printf x >> \"$REUSE_EVIDENCE\"; fi\n"
                "  fi\n"
                "  if [ \"$arg\" = /input/build.sh ] && [ \"$MISMATCH\" = overflow ]; then\n"
                "    head -c 34000000 /dev/zero; exit 0\n"
                "  fi\n"
                "  case \"$arg\" in\n"
                "    type=bind,src=*,dst=/output,rw) output=${arg#type=bind,src=}; output=${output%,dst=/output,rw};;\n"
                "    HEX_SOURCE_SHA256=*) is_hex=yes;;\n"
                "    PROJECT_SOURCE_SHA256=*) is_project=yes;;\n"
                "  esac\n"
                "done\n"
                "if [ \"${is_hex:-no}\" = yes ]; then\n"
                "  printf '%s\\n' \"$*\" >> \"$PODMAN_LOG\"\n"
                "  test -z \"$(ls -A \"$output\")\" || exit 73\n"
                "  case \"$output:$MISMATCH\" in */hex-run-1:hex-source-tamper) "
                "printf x >> \"$STAGED_HEX\";; esac\n"
                "  case \"$output:$MISMATCH\" in */hex-run-2:hex) cp \"$DIFFERENT_HEX\" \"$output/hex.ez\";;\n"
                "    *:hex-version) cp \"$DIFFERENT_HEX\" \"$output/hex.ez\";;\n"
                "    *) cp \"$FIXTURE_HEX\" \"$output/hex.ez\";; esac\n"
                "fi\n"
                "if [ \"${is_project:-no}\" = yes ]; then\n"
                "  case \"$output:$MISMATCH\" in */project-run-2:project-missing) exit 0;; esac\n"
                "  test -z \"$(ls -A \"$output\")\" || exit 74\n"
                "  printf '%s\\n' \"$*\" >> \"$PODMAN_LOG\"\n"
                "  printf release > \"$output/release-normalized.tar\"\n"
                "  printf locks > \"$output/locks.sha256\"\n"
                "  printf '{\"mix_cache_reconciled\":true,\"mix_packages\":1,"
                "\"rebar_cache_reconciled\":true,\"rebar_packages\":1}\\n' "
                "> \"$output/cache-reconciliation.json\"\n"
                "  platform=ubuntu:26.04:amd64; package_version=2.43\n"
                "  if [ \"$MISMATCH\" = project-native-platform ]; then "
                "platform=ubuntu:24.04:amd64; fi\n"
                "  release_elf_path=bin/opendsc\n"
                "  if [ \"$MISMATCH\" = project-native-elf-path ]; then "
                "release_elf_path=bin/not-in-release; fi\n"
                "  case \"$output:$MISMATCH\" in */project-run-2:project-native-drift) "
                "package_version=2.44;; esac\n"
                "  native_source_package=glibc; native_library_package=libc6\n"
                "  if [ \"$MISMATCH\" = project-native-source ]; then native_source_package=; fi\n"
                "  if [ \"$MISMATCH\" = project-native-owner ]; then "
                "native_library_package=missing; fi\n"
                "  native_duplicate_package=\n"
                "  if [ \"$MISMATCH\" = project-native-duplicate ]; then "
                "native_duplicate_package=$(printf ',{\"name\":\"libc6\",\"version\":\"%s\","
                "\"source_package\":\"glibc\",\"source_version\":\"%s\"}' "
                "\"$package_version\" \"$package_version\"); fi\n"
                "  printf '{\"scope\":\"native-release-observation\","
                "\"complete_inventory\":false,\"audit_performed\":false,"
                "\"source_revision\":null,\"platform\":\"%s\","
                "\"release_manifest_sha256\":\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\","
                "\"os_release_sha256\":\"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\","
                "\"loader_cache_sha256\":\"cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc\","
                "\"release_files\":[{\"path\":\"bin/opendsc\","
                "\"sha256\":\"dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\","
                "\"executable_bits\":0}],"
                "\"elf\":[{\"path\":\"%s\",\"interpreter\":\"\","
                "\"needed\":[\"libc.so.6\"]}],"
                "\"build_otp\":{\"attribution\":\"current-runtime-only\","
                "\"applications\":[{\"name\":\"kernel\",\"version\":\"1.0\","
                "\"file_count\":1,\"files_sha256\":\"ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff\","
                "\"dependencies\":[],\"elf\":[]}],"
                "\"erts\":{\"files_sha256\":\"eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\","
                "\"file_count\":1,"
                "\"elf\":[{\"path\":\"beam.smp\",\"interpreter\":\"\","
                "\"needed\":[\"libc.so.6\"]}]}},"
                "\"packages\":[{\"name\":\"libc6\",\"version\":\"%s\","
                "\"source_package\":\"%s\",\"source_version\":\"%s\"}%s],"
                "\"libraries\":[{\"name\":\"libc.so.6\","
                "\"path\":\"/usr/lib/x86_64-linux-gnu/libc.so.6\","
                "\"package\":\"%s\","
                "\"sha256\":\"1111111111111111111111111111111111111111111111111111111111111111\","
                "\"needed\":[]}],"
                "\"native_system_inputs\":{\"distribution\":\"ubuntu\","
                "\"release\":\"26.04\",\"architecture\":\"amd64\","
                "\"packages\":[{\"name\":\"libc6\",\"version\":\"%s\","
                "\"source_package\":\"glibc\",\"source_version\":\"%s\"}],"
                "\"libraries\":[{\"name\":\"libc.so.6\","
                "\"path\":\"/usr/lib/x86_64-linux-gnu/libc.so.6\","
                "\"package\":\"libc6\","
                "\"sha256\":\"1111111111111111111111111111111111111111111111111111111111111111\","
                "\"needed\":[]}],"
                "\"openssl_provider\":{\"name\":\"legacy.so\","
                "\"path\":\"/usr/lib/x86_64-linux-gnu/ossl-modules/legacy.so\","
                "\"package\":\"libc6\","
                "\"sha256\":\"1111111111111111111111111111111111111111111111111111111111111111\","
                "\"needed\":[\"libc.so.6\"],"
                "\"configuration_sha256\":\"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"},"
                "\"nss\":{\"configuration_sha256\":\"cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc\","
                "\"built_in_backends\":[\"files\"],\"external_backends\":[]},"
                "\"launcher_commands\":[{\"name\":\"sh\","
                "\"path\":\"/usr/bin/sh\",\"package\":\"libc6\","
                "\"sha256\":\"1111111111111111111111111111111111111111111111111111111111111111\","
                "\"needed\":[\"libc.so.6\"]}]}}\\n' "
                "\"$platform\" \"$release_elf_path\" \"$package_version\" \"$native_source_package\" "
                "\"$package_version\" \"$native_duplicate_package\" \"$native_library_package\" "
                "\"$package_version\" \"$package_version\" "
                "> \"$output/native-observation.json\"\n"
                "  mkdir \"$output/hex-cache\" \"$output/rebar-cache\" || exit 75\n"
                "  printf package > \"$output/hex-cache/package.tar\"\n"
                "  case \"$output:$MISMATCH\" in */project-run-2:project-cache)\n"
                "    printf changed > \"$output/rebar-cache/package.tar\";;\n"
                "  *) printf package > \"$output/rebar-cache/package.tar\";; esac\n"
                "  (cd \"$output\" && sha256sum hex-cache/package.tar rebar-cache/package.tar"
                " > cache-archives.sha256) || exit 76\n"
                "  case \"$output:$MISMATCH\" in */project-run-2:project-cache-tamper)\n"
                "    printf changed > \"$output/rebar-cache/package.tar\";; esac\n"
                "fi\n"
                "exit 0\n"
            >>),
            ok = file:change_mode(Podman, 8#755),
            Tar = filename:join(Bin, "tar"),
            ok = file:write_file(Tar, <<
                "#!/bin/sh\n"
                "while [ \"$1\" != -cf ]; do shift; done\n"
                "shift\n"
                "if [ \"$MISMATCH\" = script ]; then printf x >> \"$STAGED_SCRIPT\"; fi\n"
                "if [ \"$MISMATCH\" = snapshot ]; then printf x >> \"$SOURCE_SNAPSHOT\"; fi\n"
                "case \"$1:$MISMATCH\" in */elixir-run-2/elixir-normalized.tar:elixir-tamper)"
                " printf x >> \"$ELIXIR_FIRST_ARCHIVE\";; esac\n"
                "case \"$1:$MISMATCH\" in */run-2/otp-normalized.tar:yes|"
                "*/elixir-run-2/elixir-normalized.tar:elixir) echo different > \"$1\";;"
                " *) echo same > \"$1\";; esac\n"
            >>),
            ok = file:change_mode(Tar, 8#755),
            Run = fun(Work, Mismatch, ExtraArgs) ->
                {BaseImage, CaBundle} =
                    case Mismatch of
                        "real-reuse" ->
                            RealEnvironment = os:getenv("OPENDSC_TEST_REUSE_ENVIRONMENT"),
                            {ok, RealReport} = file:read_file(
                                filename:join(RealEnvironment, "environment.json")
                            ),
                            {
                                binary_to_list(maps:get(<<"base_image">>, json:decode(RealReport))),
                                filename:join(RealEnvironment, "bootstrap-ca.crt")
                            };
                        _ ->
                            {"docker.io/library/ubuntu@sha256:" ++ lists:duplicate(64, $a), Ca}
                    end,
                Port = open_port({spawn_executable, os:find_executable("escript")}, [
                    binary,
                    exit_status,
                    stderr_to_stdout,
                    use_stdio,
                    {env, [
                        {"PATH", Bin ++ ":" ++ os:getenv("PATH")},
                        {"MISMATCH", Mismatch},
                        {"STAGED_SCRIPT", filename:join(Work, "native-otp-build.sh")},
                        {"SOURCE_SNAPSHOT", filename:join(Work, "source.tar")},
                        {"ELIXIR_FIRST_ARCHIVE",
                            filename:join([Work, "elixir-run-1", "elixir-normalized.tar"])},
                        {"PODMAN_LOG", filename:join(Base, "podman.log")},
                        {"REAL_PODMAN", RealPodman},
                        {"REUSE_EVIDENCE",
                            filename:join([Base, "matching", "environment", "packages.tsv"])},
                        {"PROJECT_DIR", Project},
                        {"REAL_GIT", Git},
                        {"FIXTURE_HEX", HexArchive},
                        {"DIFFERENT_HEX", DifferentHexArchive},
                        {"STAGED_HEX", filename:join(Work, "hex.tar")}
                    ]},
                    {args,
                        [
                            filename:join(Scripts, "build_native_otp.escript"),
                            "--base-image",
                            BaseImage,
                            "--snapshot",
                            "20261119T000000Z",
                            "--ca-bundle",
                            CaBundle,
                            "--otp-source",
                            Source,
                            "--project-dir",
                            Project,
                            "--work",
                            Work
                        ] ++ ExtraArgs}
                ]),
                plan_output(Port, <<>>)
            end,
            BadWork = filename:join(Base, "different"),
            {2, Error} = Run(BadWork, "yes", []),
            ?assertNotEqual(nomatch, binary:match(Error, <<"OTP build artifacts differ">>)),
            ?assertEqual(
                {error, enoent}, file:read_file_info(filename:join(BadWork, "otp-build.json"))
            ),
            OverflowWork = filename:join(Base, "overflow"),
            {2, OverflowError} = Run(OverflowWork, "overflow", []),
            ?assertNotEqual(nomatch, binary:match(OverflowError, <<"output exceeded">>)),
            {ok, OverflowLog} = file:read_file_info(
                filename:join([OverflowWork, "run-1", "build.log"])
            ),
            ?assert(element(2, OverflowLog) > 0),
            ?assertEqual(
                {error, enoent}, file:read_file_info(filename:join(OverflowWork, "otp-build.json"))
            ),
            TamperedWork = filename:join(Base, "tampered"),
            {2, TamperError} = Run(TamperedWork, "script", []),
            ?assertNotEqual(
                nomatch, binary:match(TamperError, <<"Staged OTP build script changed">>)
            ),
            ?assertEqual(
                {error, enoent}, file:read_file_info(filename:join(TamperedWork, "otp-build.json"))
            ),
            SnapshotWork = filename:join(Base, "tampered-snapshot"),
            {2, SnapshotError} = Run(SnapshotWork, "snapshot", []),
            ?assertNotEqual(
                nomatch, binary:match(SnapshotError, <<"Project source snapshot changed">>)
            ),
            ?assertEqual(
                {error, enoent}, file:read_file_info(filename:join(SnapshotWork, "otp-build.json"))
            ),
            GoodWork = filename:join(Base, "matching"),
            {0, _} = Run(GoodWork, "no", ["--environment-timeout", "3600"]),
            {ok, ReportBytes} = file:read_file(filename:join(GoodWork, "otp-build.json")),
            Report = json:decode(ReportBytes),
            ?assertEqual(false, maps:get(<<"complete_inventory">>, Report)),
            ?assertEqual(false, maps:get(<<"independent_provenance">>, Report)),
            ?assertEqual(40, byte_size(maps:get(<<"source_revision">>, Report))),
            ReusedWork = filename:join(Base, "reused"),
            Environment = filename:join(GoodWork, "environment"),
            {0, _} = Run(ReusedWork, "reuse", ["--reuse-environment", Environment]),
            {ok, ReusedBytes} = file:read_file(filename:join(ReusedWork, "otp-build.json")),
            ReusedReport = json:decode(ReusedBytes),
            ?assertEqual(true, maps:get(<<"builder_environment_reused">>, ReusedReport)),
            ?assertEqual(false, maps:get(<<"independent_provenance">>, ReusedReport)),
            {ok, PodmanLog} = file:read_file(filename:join(Base, "podman.log")),
            ?assertNotEqual(nomatch, binary:match(PodmanLog, <<"--pull=never --network none">>)),
            ?assertNotEqual(
                nomatch, binary:match(PodmanLog, list_to_binary(filename:join(ReusedWork, "run-1")))
            ),
            ?assertNotEqual(
                nomatch, binary:match(PodmanLog, list_to_binary(filename:join(ReusedWork, "run-2")))
            ),
            TamperedImageWork = filename:join(Base, "reused-image-tampered"),
            {2, ImageError} = Run(TamperedImageWork, "reuse-tamper", [
                "--reuse-environment", Environment
            ]),
            ?assertNotEqual(
                nomatch, binary:match(ImageError, <<"Builder image evidence mismatch">>)
            ),
            ?assertEqual(
                {error, enoent},
                file:read_file_info(filename:join(TamperedImageWork, "otp-build.json"))
            ),
            UnsupportedWork = filename:join(Base, "reused-unsupported-platform"),
            {2, PlatformError} = Run(UnsupportedWork, "reuse-platform", [
                "--reuse-environment", Environment
            ]),
            ?assertNotEqual(
                nomatch, binary:match(PlatformError, <<"Unsupported builder image platform">>)
            ),
            ?assertEqual(
                {error, enoent},
                file:read_file_info(filename:join(UnsupportedWork, "otp-build.json"))
            ),
            EvidencePath = filename:join(Environment, "packages.tsv"),
            {ok, EvidenceBytes} = file:read_file(EvidencePath),
            ok = file:delete(EvidencePath),
            MissingEvidenceWork = filename:join(Base, "reused-evidence-missing"),
            {2, MissingEvidenceError} = Run(MissingEvidenceWork, "reuse", [
                "--reuse-environment", Environment
            ]),
            ?assertNotEqual(
                nomatch, binary:match(MissingEvidenceError, <<"Invalid builder evidence file">>)
            ),
            ?assertEqual(
                {error, enoent},
                file:read_file_info(filename:join(MissingEvidenceWork, "otp-build.json"))
            ),
            ok = file:write_file(EvidencePath, EvidenceBytes),
            ok = file:write_file(EvidencePath, <<"tampered">>),
            TamperedEvidenceWork = filename:join(Base, "reused-evidence-tampered"),
            {2, EvidenceError} = Run(TamperedEvidenceWork, "reuse", [
                "--reuse-environment", Environment
            ]),
            ?assertNotEqual(nomatch, binary:match(EvidenceError, <<"Builder evidence mismatch">>)),
            ?assertEqual(
                {error, enoent},
                file:read_file_info(filename:join(TamperedEvidenceWork, "otp-build.json"))
            ),
            ok = file:write_file(EvidencePath, EvidenceBytes),
            ChangedEvidenceWork = filename:join(Base, "reused-evidence-changed"),
            {2, ChangedError} = Run(ChangedEvidenceWork, "reuse-changed", [
                "--reuse-environment", Environment
            ]),
            ?assertNotEqual(
                nomatch, binary:match(ChangedError, <<"Builder evidence changed during execution">>)
            ),
            ?assertEqual(
                {error, enoent},
                file:read_file_info(filename:join(ChangedEvidenceWork, "otp-build.json"))
            ),
            ok = file:write_file(EvidencePath, EvidenceBytes),
            case os:getenv("OPENDSC_TEST_REUSE_ENVIRONMENT") of
                false ->
                    ok;
                RealEnvironmentPath ->
                    RealWork = filename:join(Base, "real-reused-image"),
                    {2, RealError} = Run(RealWork, "real-reuse", [
                        "--reuse-environment", RealEnvironmentPath
                    ]),
                    ?assertNotEqual(nomatch, binary:match(RealError, <<"OTP build failed">>)),
                    ?assertEqual(
                        {error, enoent},
                        file:read_file_info(filename:join(RealWork, "otp-build.json"))
                    )
            end,
            {2, _} = Run(GoodWork, "no", []),
            ?assertEqual(
                {ok, ReportBytes}, file:read_file(filename:join(GoodWork, "otp-build.json"))
            ),
            ElixirWork = filename:join(Base, "wrong-elixir"),
            {2, ElixirError} = Run(ElixirWork, "no", ["--elixir-dir", Project]),
            ?assertNotEqual(
                nomatch, binary:match(ElixirError, <<"Elixir source identity mismatch">>)
            ),
            ?assertEqual(
                {error, enoent}, file:read_file_info(filename:join(ElixirWork, "otp-build.json"))
            ),
            ElixirMismatchWork = filename:join(Base, "elixir-mismatch"),
            {2, ElixirMismatch} = Run(ElixirMismatchWork, "elixir", ["--elixir-dir", ElixirProject]),
            ?assertNotEqual(
                nomatch, binary:match(ElixirMismatch, <<"Elixir build artifacts differ">>)
            ),
            ?assertEqual(
                {error, enoent},
                file:read_file_info(filename:join(ElixirMismatchWork, "otp-build.json"))
            ),
            ElixirTamperWork = filename:join(Base, "elixir-tampered"),
            {2, ElixirTamper} = Run(ElixirTamperWork, "elixir-tamper", [
                "--elixir-dir", ElixirProject
            ]),
            ?assertNotEqual(
                nomatch, binary:match(ElixirTamper, <<"Elixir build archives changed">>)
            ),
            ?assertEqual(
                {error, enoent},
                file:read_file_info(filename:join(ElixirTamperWork, "otp-build.json"))
            ),
            ElixirGoodWork = filename:join(Base, "elixir-matching"),
            {0, _} = Run(ElixirGoodWork, "no", ["--elixir-dir", ElixirProject]),
            {ok, ElixirReportBytes} = file:read_file(
                filename:join(ElixirGoodWork, "otp-build.json")
            ),
            #{<<"elixir">> := #{<<"source_revision">> := ElixirRevisionValue}} =
                json:decode(ElixirReportBytes),
            ?assertEqual(string:trim(ElixirRevision), ElixirRevisionValue),
            HexArgs = ["--elixir-dir", ElixirProject, "--hex-dir", HexProject],
            ProjectArgs = HexArgs ++ ["--rebar3", Rebar],
            ProjectGoodWork = filename:join(Base, "project-matching"),
            {0, _} = Run(ProjectGoodWork, "no", ProjectArgs),
            {ok, ProjectReport} = file:read_file(filename:join(ProjectGoodWork, "otp-build.json")),
            #{
                <<"project">> := #{
                    <<"normalized_release_sha256">> := _,
                    <<"lock_manifest_sha256">> := _,
                    <<"cache_manifest_sha256">> := _,
                    <<"cache_reconciliation_sha256">> := _,
                    <<"native_observation_sha256">> := _,
                    <<"native_observation_sha256_by_run">> := [Native1, Native2]
                },
                <<"complete_inventory">> := false,
                <<"independent_provenance">> := false,
                <<"audit_performed">> := false
            } = json:decode(ProjectReport),
            ?assertEqual(Native1, Native2),
            {ok, ProjectRunLog} = file:read_file(filename:join(Base, "podman.log")),
            ProjectRuns = [
                Line
             || Line <- binary:split(ProjectRunLog, <<"\n">>, [global]),
                binary:match(Line, <<"PROJECT_SOURCE_SHA256=">>) =/= nomatch
            ],
            ?assertEqual(2, length(ProjectRuns)),
            lists:foreach(
                fun({N, Line}) ->
                    RunId = integer_to_list(N),
                    lists:foreach(
                        fun(Parts) ->
                            Mount = list_to_binary(filename:join([ProjectGoodWork | Parts])),
                            ?assertNotEqual(nomatch, binary:match(Line, Mount))
                        end,
                        [
                            ["run-" ++ RunId, "otp"],
                            ["elixir-run-" ++ RunId, "elixir"],
                            ["hex-run-" ++ RunId, "hex.ez"],
                            ["project-run-" ++ RunId]
                        ]
                    )
                end,
                lists:zip([1, 2], ProjectRuns)
            ),
            WrongRebarWork = filename:join(Base, "project-wrong-rebar"),
            {2, WrongRebar} = Run(WrongRebarWork, "no", HexArgs ++ ["--rebar3", Ca]),
            ?assertNotEqual(nomatch, binary:match(WrongRebar, <<"rebar3 digest differs from lock">>)),
            ?assertEqual({error, enoent}, file:read_file_info(WrongRebarWork)),
            ProjectMismatchWork = filename:join(Base, "project-cache-mismatch"),
            {2, ProjectMismatch} = Run(ProjectMismatchWork, "project-cache", ProjectArgs),
            ?assertNotEqual(nomatch, binary:match(ProjectMismatch, <<"Project build artifacts differ">>)),
            ?assertEqual(
                {error, enoent},
                file:read_file_info(filename:join(ProjectMismatchWork, "otp-build.json"))
            ),
            ProjectCacheTamperWork = filename:join(Base, "project-cache-tamper"),
            {2, _} = Run(ProjectCacheTamperWork, "project-cache-tamper", ProjectArgs),
            ProjectNativePlatformWork = filename:join(Base, "project-native-platform"),
            {2, NativePlatformError} = Run(
                ProjectNativePlatformWork, "project-native-platform", ProjectArgs
            ),
            ?assertNotEqual(
                nomatch, binary:match(NativePlatformError, <<"unsupported per-build native">>)
            ),
            ProjectNativeDriftWork = filename:join(Base, "project-native-drift"),
            {2, NativeDriftError} = Run(
                ProjectNativeDriftWork, "project-native-drift", ProjectArgs
            ),
            ?assertNotEqual(
                nomatch, binary:match(NativeDriftError, <<"Project build artifacts differ">>)
            ),
            ProjectNativeSourceWork = filename:join(Base, "project-native-source"),
            {2, NativeSourceError} = Run(
                ProjectNativeSourceWork, "project-native-source", ProjectArgs
            ),
            ?assertNotEqual(
                nomatch, binary:match(NativeSourceError, <<"incomplete package or ELF evidence">>)
            ),
            ?assertEqual(
                {error, enoent},
                file:read_file_info(filename:join(ProjectNativeSourceWork, "otp-build.json"))
            ),
            ProjectNativeOwnerWork = filename:join(Base, "project-native-owner"),
            {2, NativeOwnerError} = Run(
                ProjectNativeOwnerWork, "project-native-owner", ProjectArgs
            ),
            ?assertNotEqual(
                nomatch, binary:match(NativeOwnerError, <<"package/source and library closure differ">>)
            ),
            ?assertEqual(
                {error, enoent},
                file:read_file_info(filename:join(ProjectNativeOwnerWork, "otp-build.json"))
            ),
            ProjectNativeDuplicateWork = filename:join(Base, "project-native-duplicate"),
            {2, NativeDuplicateError} = Run(
                ProjectNativeDuplicateWork, "project-native-duplicate", ProjectArgs
            ),
            ?assertNotEqual(
                nomatch, binary:match(NativeDuplicateError, <<"incomplete package or ELF evidence">>)
            ),
            ?assertEqual(
                {error, enoent},
                file:read_file_info(filename:join(ProjectNativeDuplicateWork, "otp-build.json"))
            ),
            ProjectNativeElfPathWork = filename:join(Base, "project-native-elf-path"),
            {2, NativeElfPathError} = Run(
                ProjectNativeElfPathWork, "project-native-elf-path", ProjectArgs
            ),
            ?assertNotEqual(
                nomatch,
                binary:match(NativeElfPathError, <<"Invalid or unsupported per-build native">>)
            ),
            ?assertEqual(
                {error, enoent},
                file:read_file_info(filename:join(ProjectNativeElfPathWork, "otp-build.json"))
            ),
            {ok, CacheVerificationLog} = file:read_file(
                filename:join(ProjectCacheTamperWork, "project-run-2-cache.log")
            ),
            ?assertNotEqual(
                nomatch, binary:match(CacheVerificationLog, <<"Cache archive manifest differs">>)
            ),
            ?assertEqual(
                {error, enoent},
                file:read_file_info(filename:join(ProjectCacheTamperWork, "otp-build.json"))
            ),
            ProjectMissingWork = filename:join(Base, "project-missing"),
            {2, ProjectMissing} = Run(ProjectMissingWork, "project-missing", ProjectArgs),
            ?assertNotEqual(nomatch, binary:match(ProjectMissing, <<"Missing project build artifact">>)),
            ?assertEqual(
                {error, enoent},
                file:read_file_info(filename:join(ProjectMissingWork, "otp-build.json"))
            ),
            HexNoElixirWork = filename:join(Base, "hex-no-elixir"),
            {2, NoElixirError} = Run(HexNoElixirWork, "no", ["--hex-dir", HexProject]),
            ?assertNotEqual(nomatch, binary:match(NoElixirError, <<"requires an Elixir">>)),
            HexWrongSourceWork = filename:join(Base, "hex-wrong-source"),
            {2, WrongSourceError} = Run(HexWrongSourceWork, "no", [
                "--elixir-dir", ElixirProject, "--hex-dir", ElixirProject
            ]),
            ?assertNotEqual(
                nomatch, binary:match(WrongSourceError, <<"Hex source identity mismatch">>)
            ),
            HexMismatchWork = filename:join(Base, "hex-mismatch"),
            {2, HexMismatch} = Run(HexMismatchWork, "hex", HexArgs),
            ?assertNotEqual(nomatch, binary:match(HexMismatch, <<"Hex build artifacts differ">>)),
            ?assertEqual(
                {error, enoent},
                file:read_file_info(filename:join(HexMismatchWork, "otp-build.json"))
            ),
            HexVersionWork = filename:join(Base, "hex-version"),
            {2, HexVersionError} = Run(HexVersionWork, "hex-version", HexArgs),
            ?assertNotEqual(
                nomatch, binary:match(HexVersionError, <<"Hex archive version mismatch">>)
            ),
            ?assertEqual(
                {error, enoent},
                file:read_file_info(filename:join(HexVersionWork, "otp-build.json"))
            ),
            HexTamperWork = filename:join(Base, "hex-tampered-source"),
            {2, HexTamperError} = Run(HexTamperWork, "hex-source-tamper", HexArgs),
            ?assertNotEqual(
                nomatch, binary:match(HexTamperError, <<"Hex source snapshot changed">>)
            ),
            ?assertEqual(
                {error, enoent},
                file:read_file_info(filename:join(HexTamperWork, "otp-build.json"))
            ),
            HexGoodWork = filename:join(Base, "hex-matching"),
            {0, _} = Run(HexGoodWork, "no", HexArgs),
            {ok, HexReportBytes} = file:read_file(filename:join(HexGoodWork, "otp-build.json")),
            #{
                <<"hex">> := #{<<"source_revision">> := HexRevisionValue, <<"entry_count">> := 1},
                <<"independent_provenance">> := false
            } = json:decode(HexReportBytes),
            ?assertEqual(string:trim(HexRevision), HexRevisionValue),
            {ok, HexLog} = file:read_file(filename:join(Base, "podman.log")),
            ?assertNotEqual(
                nomatch,
                binary:match(
                    HexLog, list_to_binary(filename:join(HexGoodWork, "hex-run-1"))
                )
            ),
            ?assertNotEqual(
                nomatch,
                binary:match(
                    HexLog, list_to_binary(filename:join(HexGoodWork, "hex-run-2"))
                )
            ),
            {ok, ElixirLog} = file:read_file(filename:join(Base, "podman.log")),
            ?assertNotEqual(
                nomatch,
                binary:match(
                    ElixirLog, list_to_binary(filename:join(ElixirGoodWork, "elixir-run-1"))
                )
            ),
            ?assertNotEqual(
                nomatch,
                binary:match(
                    ElixirLog, list_to_binary(filename:join(ElixirGoodWork, "elixir-run-2"))
                )
            ),
            ok = file:write_file(LockPath, <<"\n% new revision\n">>, [append]),
            {0, _} = GitRun(["add", "config/tooling.lock"]),
            {0, _} = GitRun([
                "-c",
                "user.name=Test",
                "-c",
                "user.email=test@example.invalid",
                "commit",
                "-m",
                "second fixture"
            ]),
            {0, _} = GitRun(["branch", "fixture-next"]),
            {0, _} = GitRun(["switch", "--detach", "HEAD^"]),
            {0, PreviousHead} = GitRun(["rev-parse", "HEAD"]),
            GitWrapper = filename:join(Bin, "git"),
            ok = file:write_file(GitWrapper, <<
                "#!/bin/sh\n"
                "if [ \"$MISMATCH\" = lock ] && [ \"$1\" = rev-parse ]"
                " && [ \"$2\" = --show-toplevel ]; then\n"
                "  \"$REAL_GIT\" -C \"$PROJECT_DIR\" switch --detach fixture-next >/dev/null 2>&1 || exit 1\n"
                "fi\n"
                "exec \"$REAL_GIT\" \"$@\"\n"
            >>),
            ok = file:change_mode(GitWrapper, 8#755),
            LockWork = filename:join(Base, "changed-revision"),
            LockResult = Run(LockWork, "lock", []),
            {0, CurrentHead} = GitRun(["rev-parse", "HEAD"]),
            ?assertNotEqual(PreviousHead, CurrentHead),
            {2, LockError} = LockResult,
            ?assertNotEqual(
                nomatch,
                binary:match(LockError, <<"OTP lock differs from project source snapshot">>)
            ),
            ?assertEqual(
                {error, enoent}, file:read_file_info(filename:join(LockWork, "otp-build.json"))
            ),
            ok = file:write_file(LockPath, <<"\n">>, [append]),
            DirtyWork = filename:join(Base, "dirty"),
            {2, DirtyError} = Run(DirtyWork, "no", []),
            ?assertNotEqual(
                nomatch, binary:match(DirtyError, <<"Project source snapshot failed">>)
            ),
            ?assertEqual(
                {error, enoent}, file:read_file_info(filename:join(DirtyWork, "otp-build.json"))
            )
        after
            ok = file:del_dir_r(Base)
        end
    end}.

management_hex_discovery_reconciles_aliases_test_() ->
    {timeout, 120, fun() ->
        {0, InventoryOutput} = run_update_cli([
            "scripts/dependencies.escript", "management-pins"
        ]),
        Inventory = json:decode(string:trim(InventoryOutput)),
        Rows = maps:get(<<"packages">>, Inventory),
        ?assert(
            lists:any(
                fun(Row) ->
                    maps:get(<<"name">>, Row) =:= <<"hpack">> andalso
                        maps:get(<<"package">>, Row) =:= <<"hpack_erl">>
                end,
                Rows
            )
        ),
        {ok, Terms} = file:consult("rebar.lock"),
        {ok, Rebar} = update_logic_rebar_pins(Terms),
        {ok, [Lock]} = file:consult("config/tooling.lock"),
        {ok, Tooling} = update_logic_tooling_pins(Lock),
        {ok, Pins} = update_logic_merge_package_pins([
            [{maps:get(package, P), maps:get(version, P)} || P <- Rebar],
            Tooling,
            [{maps:get(<<"package">>, P), maps:get(<<"version">>, P)} || P <- Rows]
        ]),
        Metadata = maps:from_list([
            {N, #{
                <<"package">> => #{<<"name">> => N, <<"releases">> => [#{<<"version">> => V}]},
                <<"details">> => #{}
            }}
         || {N, V} <- Pins
        ]),
        with_update_fixture(Metadata, fun(Path) ->
            {0, Output} = run_update_cli([
                "scripts/check_updates.escript",
                "hex-releases",
                "--include-management",
                "--fixture",
                Path
            ]),
            Report = json:decode(string:trim(Output)),
            ?assertEqual(<<"rebar-supplemental-and-management">>, maps:get(<<"coverage">>, Report)),
            ?assertEqual(length(Pins), length(maps:get(<<"packages">>, Report))),
            ?assert(
                lists:any(
                    fun(P) -> maps:get(<<"name">>, P) =:= <<"hpack_erl">> end,
                    maps:get(<<"packages">>, Report)
                )
            ),
            ?assertEqual(
                maps:get(<<"mix_lock_sha256">>, Inventory),
                maps:get(<<"mix_lock_sha256">>, Report)
            )
        end),
        with_update_fixture(maps:remove(<<"hpack_erl">>, Metadata), fun(Path) ->
            {Status, Output} = run_update_cli([
                "scripts/check_updates.escript",
                "hex-releases",
                "--include-management",
                "--fixture",
                Path
            ]),
            ?assertNotEqual(0, Status),
            ?assertNotEqual(nomatch, binary:match(Output, <<"incomplete Hex package metadata">>))
        end)
    end}.

management_inventory_rejects_mismatch_and_input_race_test_() ->
    {timeout, 60, fun() ->
        BuildDir =
            case os:getenv("REBAR_BASE_DIR") of
                false -> "_build";
                Value -> Value
            end,
        Base = filename:absname(
            filename:join([
                BuildDir,
                "update-fixtures",
                "mix-" ++ binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16), lowercase))
            ])
        ),
        ScriptDir = filename:join(Base, "scripts"),
        ConfigDir = filename:join(Base, "config"),
        ManagementDir = filename:join([Base, "apps", "nf", "opendsc_management"]),
        BinDir = filename:join(Base, "bin"),
        ok = filelib:ensure_dir(filename:join(ScriptDir, "placeholder")),
        ok = file:make_dir(ConfigDir),
        ok = filelib:ensure_dir(filename:join(ManagementDir, "placeholder")),
        ok = file:make_dir(BinDir),
        Script = filename:join(ScriptDir, "dependencies.escript"),
        ToolingPath = filename:join(ConfigDir, "tooling.lock"),
        MixLock = filename:join(ManagementDir, "mix.lock"),
        MixProject = filename:join(ManagementDir, "mix.exs"),
        Mix = filename:join(BinDir, "mix"),
        FixturePath = filename:join(Base, "inventory.json"),
        try
            {ok, _} = file:copy("scripts/dependencies.escript", Script),
            {ok, _} = file:copy("config/tooling.lock", ToolingPath),
            ok = file:write_file(MixLock, <<"locked">>),
            ok = file:write_file(MixProject, <<"project">>),
            {ok, [Lock]} = file:consult(ToolingPath),
            Management = maps:get(management, Lock),
            Rows = [
                #{
                    <<"name">> => atom_to_binary(maps:get(name, P)),
                    <<"package">> => atom_to_binary(maps:get(name, P)),
                    <<"version">> => list_to_binary(maps:get(version, P)),
                    <<"checksum">> => list_to_binary(maps:get(checksum, P)),
                    <<"dependencies">> => []
                }
             || P <- maps:get(packages, Management)
            ],
            Fixture = #{
                <<"packages">> => Rows,
                <<"application">> => #{
                    <<"name">> => <<"opendsc_management">>, <<"version">> => <<"0.1.0">>
                },
                <<"elixir_version">> => <<"1.20.5">>,
                <<"otp_release">> => <<"29">>,
                <<"core_dependency">> => #{
                    <<"name">> => <<"opendsc">>,
                    <<"path">> => <<"../opendsc">>,
                    <<"manager">> => <<"rebar3">>
                }
            },
            ok = file:write_file(FixturePath, json:encode(Fixture)),
            ok = file:write_file(Mix, <<"#!/bin/sh\ncat ../../../inventory.json\n">>),
            ok = file:change_mode(Mix, 8#755),
            Run = fun() ->
                Port = open_port({spawn_executable, os:find_executable("escript")}, [
                    binary,
                    exit_status,
                    stderr_to_stdout,
                    use_stdio,
                    {cd, Base},
                    {env, [{"PATH", BinDir ++ ":" ++ os:getenv("PATH")}]},
                    {args, [Script, "management-pins"]}
                ]),
                plan_output(Port, <<>>)
            end,
            {0, _} = Run(),
            ok = file:write_file(FixturePath, json:encode(Fixture#{<<"packages">> => tl(Rows)})),
            {Mismatch, MismatchOutput} = Run(),
            ?assertNotEqual(0, Mismatch),
            ?assertNotEqual(
                nomatch, binary:match(MismatchOutput, <<"differs from config/tooling.lock">>)
            ),
            ?assertEqual(nomatch, binary:match(MismatchOutput, <<"\"packages\"">>)),
            ok = file:write_file(FixturePath, json:encode(Fixture)),
            ok = file:write_file(
                Mix, <<"#!/bin/sh\nprintf changed >> mix.lock\ncat ../../../inventory.json\n">>
            ),
            {Race, RaceOutput} = Run(),
            ?assertNotEqual(0, Race),
            ?assertNotEqual(nomatch, binary:match(RaceOutput, <<"inputs changed">>)),
            ?assertEqual(nomatch, binary:match(RaceOutput, <<"\"packages\"">>)),
            ok = file:write_file(Mix, <<"#!/bin/sh\nexit 42\n">>),
            {Failure, FailureOutput} = Run(),
            ?assertNotEqual(0, Failure),
            ?assertNotEqual(
                nomatch, binary:match(FailureOutput, <<"Mix inventory command failed">>)
            ),
            ?assertEqual(nomatch, binary:match(FailureOutput, <<"\"packages\"">>))
        after
            ok = file:delete(FixturePath),
            ok = file:delete(Mix),
            ok = file:delete(MixLock),
            ok = file:delete(MixProject),
            ok = file:delete(ToolingPath),
            ok = file:delete(Script),
            ok = file:del_dir(BinDir),
            ok = file:del_dir(ManagementDir),
            ok = file:del_dir(filename:join([Base, "apps", "nf"])),
            ok = file:del_dir(filename:join(Base, "apps")),
            ok = file:del_dir(ConfigDir),
            ok = file:del_dir(ScriptDir),
            ok = file:del_dir(Base)
        end
    end}.

hex_release_discovery_uses_both_locks_and_rejects_missing_packages_test_() ->
    {timeout, 30, fun() ->
        {ok, Terms} = file:consult("rebar.lock"),
        {ok, Rebar} = update_logic_rebar_pins(Terms),
        {ok, [Lock]} = file:consult("config/tooling.lock"),
        {ok, Tooling} = update_logic_tooling_pins(Lock),
        {ok, Pins} = update_logic_merge_package_pins([
            [{maps:get(package, P), maps:get(version, P)} || P <- Rebar],
            Tooling
        ]),
        [{Name, Current} | _] = Pins,
        {ok, {Major, Minor, Patch}} = update_logic_version_tuple(Current),
        Newer = iolist_to_binary(io_lib:format("~B.~B.~B", [Major, Minor, Patch + 1])),
        Metadata = maps:from_list([
            {N, #{
                <<"package">> => #{<<"name">> => N, <<"releases">> => [#{<<"version">> => V}]},
                <<"details">> => #{}
            }}
         || {N, V} <- Pins
        ]),
        Digest = binary:copy(<<"a">>, 64),
        CandidateData = Metadata#{
            Name => #{
                <<"package">> => #{
                    <<"name">> => Name,
                    <<"releases">> => [
                        #{<<"version">> => Current}, #{<<"version">> => Newer}
                    ]
                },
                <<"details">> => #{
                    Newer => #{
                        <<"version">> => Newer, <<"retirement">> => null, <<"checksum">> => Digest
                    }
                }
            }
        },
        Before = [file:read_file(Path) || Path <- ["rebar.lock", "config/tooling.lock"]],
        with_update_fixture(CandidateData, fun(Path) ->
            {0, Output} = run_update_cli([
                "scripts/check_updates.escript", "hex-releases", "--fixture", Path
            ]),
            Report = json:decode(string:trim(Output)),
            ?assertEqual(<<"observational-only">>, maps:get(<<"status">>, Report)),
            ?assertEqual(<<"rebar-and-supplemental-only">>, maps:get(<<"coverage">>, Report)),
            ?assertEqual(<<"fixture">>, maps:get(<<"source">>, Report)),
            ?assertEqual(length(Pins), length(maps:get(<<"packages">>, Report))),
            [Entry] = [
                P
             || P <- maps:get(<<"packages">>, Report), maps:get(<<"name">>, P) =:= Name
            ],
            ?assertEqual(Newer, maps:get(<<"candidate">>, Entry)),
            ?assertEqual(Digest, maps:get(<<"candidate_sha256">>, Entry))
        end),
        with_update_fixture(maps:remove(Name, CandidateData), fun(Path) ->
            {Status, Output} = run_update_cli([
                "scripts/check_updates.escript", "hex-releases", "--fixture", Path
            ]),
            ?assertNotEqual(0, Status),
            ?assertEqual(nomatch, binary:match(Output, <<"\"packages\"">>))
        end),
        Newest = iolist_to_binary(io_lib:format("~B.~B.~B", [Major, Minor, Patch + 2])),
        CandidatePackage = maps:get(Name, CandidateData),
        Package = maps:get(<<"package">>, CandidatePackage),
        Details = maps:get(<<"details">>, CandidatePackage),
        Retired = CandidateData#{
            Name => CandidatePackage#{
                <<"package">> => Package#{
                    <<"releases">> =>
                        [#{<<"version">> => Newest} | maps:get(<<"releases">>, Package)]
                },
                <<"details">> => Details#{
                    Newest => #{
                        <<"version">> => Newest,
                        <<"retirement">> => #{<<"reason">> => <<"security">>},
                        <<"checksum">> => Digest
                    }
                }
            }
        },
        with_update_fixture(Retired, fun(Path) ->
            {0, Output} = run_update_cli([
                "scripts/check_updates.escript", "hex-releases", "--fixture", Path
            ]),
            Report = json:decode(string:trim(Output)),
            [Entry] = [
                P
             || P <- maps:get(<<"packages">>, Report), maps:get(<<"name">>, P) =:= Name
            ],
            ?assertEqual(Newer, maps:get(<<"candidate">>, Entry))
        end),
        Invalid = [
            CandidateData#{Name => CandidatePackage#{<<"details">> => #{}}},
            CandidateData#{
                Name => CandidatePackage#{
                    <<"details">> => #{
                        Newer => #{
                            <<"version">> => Newer,
                            <<"retirement">> => null,
                            <<"checksum">> => <<"bad">>
                        }
                    }
                }
            },
            CandidateData#{
                Name => CandidatePackage#{
                    <<"details">> => #{
                        Newer => #{
                            <<"version">> => Newer,
                            <<"retirement">> => #{},
                            <<"checksum">> => Digest
                        }
                    }
                }
            },
            CandidateData#{
                Name => CandidatePackage#{
                    <<"package">> => Package#{
                        <<"releases">> => [#{<<"version">> => Current}, #{<<"version">> => Current}]
                    }
                }
            }
        ],
        lists:foreach(
            fun(Fixture) ->
                with_update_fixture(Fixture, fun(Path) ->
                    {Status, _} = run_update_cli([
                        "scripts/check_updates.escript", "hex-releases", "--fixture", Path
                    ]),
                    ?assertNotEqual(0, Status)
                end)
            end,
            Invalid
        ),
        ?assertEqual(Before, [file:read_file(Path) || Path <- ["rebar.lock", "config/tooling.lock"]])
    end}.

hex_release_discovery_queries_package_and_release_endpoints_test_() ->
    {timeout, 30, fun() ->
        BuildDir =
            case os:getenv("REBAR_BASE_DIR") of
                false -> "_build";
                Value -> Value
            end,
        Base = filename:absname(
            filename:join([
                BuildDir,
                "update-fixtures",
                "hex-http-" ++
                    binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16), lowercase))
            ])
        ),
        ScriptDir = filename:join(Base, "scripts"),
        ConfigDir = filename:join(Base, "config"),
        BinDir = filename:join(Base, "bin"),
        ok = filelib:ensure_dir(filename:join(ScriptDir, "placeholder")),
        ok = file:make_dir(ConfigDir),
        ok = file:make_dir(BinDir),
        Script = filename:join(ScriptDir, "check_updates.escript"),
        Header = filename:join(ScriptDir, "update_logic.hrl"),
        LockPath = filename:join(ConfigDir, "tooling.lock"),
        RebarPath = filename:join(Base, "rebar.lock"),
        Curl = filename:join(BinDir, "curl"),
        try
            {ok, _} = file:copy("scripts/check_updates.escript", Script),
            {ok, _} = file:copy("scripts/update_logic.hrl", Header),
            ok = file:write_file(RebarPath, <<"[].\n">>),
            Hash = lists:duplicate(64, $a),
            CandidateHash = binary_to_list(
                string:lowercase(
                    binary:encode_hex(
                        crypto:hash(sha256, <<"fake archive">>)
                    )
                )
            ),
            Lock = #{
                rebar => #{components => []},
                packages => [
                    #{name => foo, version => "1.0.0", checksum => Hash}
                ]
            },
            ok = file:write_file(LockPath, io_lib:format("~tp.~n", [Lock])),
            Mock = iolist_to_binary([
                "#!/bin/sh\n[ \"$1\" = --disable ] || exit 42\ncase \"$*\" in\n",
                "  *https://hex.pm/api/packages/foo/releases/1.0.1) ",
                "printf '%s' '{\"version\":\"1.0.1\",\"retirement\":null,\"checksum\":\"",
                CandidateHash,
                "\"}' ;;\n",
                "  *https://hex.pm/api/packages/foo) ",
                "printf '%s' '{\"name\":\"foo\",\"releases\":[{\"version\":\"1.0.0\"},",
                "{\"version\":\"1.0.1\"}]}' ;;\n",
                "  *https://repo.hex.pm/tarballs/foo-1.0.1.tar) printf '%s' 'fake archive' ;;\n",
                "  *) exit 22 ;;\nesac\n"
            ]),
            ok = file:write_file(Curl, Mock),
            ok = file:change_mode(Curl, 8#755),
            Run = fun(Args) ->
                Port = open_port({spawn_executable, os:find_executable("escript")}, [
                    binary,
                    exit_status,
                    stderr_to_stdout,
                    use_stdio,
                    {cd, Base},
                    {env, [{"PATH", BinDir ++ ":" ++ os:getenv("PATH")}]},
                    {args, [Script, "hex-releases" | Args]}
                ]),
                plan_output(Port, <<>>)
            end,
            {0, Output} = Run([]),
            Report = json:decode(string:trim(Output)),
            [Entry] = maps:get(<<"packages">>, Report),
            ?assertEqual(<<"1.0.1">>, maps:get(<<"candidate">>, Entry)),
            ?assertEqual(list_to_binary(CandidateHash), maps:get(<<"candidate_sha256">>, Entry)),
            {0, VerifiedOutput} = Run(["--verify-archives"]),
            Verified = json:decode(string:trim(VerifiedOutput)),
            [VerifiedEntry] = maps:get(<<"packages">>, Verified),
            ?assertEqual(
                <<"archive-verified">>, maps:get(<<"archive_verification">>, VerifiedEntry)
            ),
            ok = file:write_file(Curl, binary:replace(Mock, <<"fake archive">>, <<"bad archive">>)),
            {BadArchiveStatus, BadArchiveOutput} = Run(["--verify-archives"]),
            ?assertNotEqual(0, BadArchiveStatus),
            ?assertNotEqual(nomatch, binary:match(BadArchiveOutput, <<"archive digest mismatch">>)),
            ?assertEqual(nomatch, binary:match(BadArchiveOutput, <<"\"packages\"">>)),
            ok = file:write_file(Curl, <<"#!/bin/sh\nexit 22\n">>),
            {ErrorStatus, ErrorOutput} = Run([]),
            ?assertNotEqual(0, ErrorStatus),
            ?assertNotEqual(nomatch, binary:match(ErrorOutput, <<"Hex metadata request failed">>)),
            ok = file:write_file(
                Curl,
                binary:replace(
                    Mock,
                    <<"case \"$*\" in">>,
                    <<"printf '\\n% changed\\n' >> config/tooling.lock\ncase \"$*\" in">>
                )
            ),
            {RaceStatus, RaceOutput} = Run([]),
            ?assertNotEqual(0, RaceStatus),
            ?assertNotEqual(nomatch, binary:match(RaceOutput, <<"dependency locks changed">>)),
            ?assertEqual(nomatch, binary:match(RaceOutput, <<"\"packages\"">>))
        after
            ok = file:delete(Curl),
            ok = file:delete(RebarPath),
            ok = file:delete(LockPath),
            ok = file:delete(Header),
            ok = file:delete(Script),
            ok = file:del_dir(BinDir),
            ok = file:del_dir(ConfigDir),
            ok = file:del_dir(ScriptDir),
            ok = file:del_dir(Base)
        end
    end}.

otp_release_discovery_is_read_only_and_rejects_incomplete_metadata_test_() ->
    {timeout, 30, fun() ->
        Paths = [".tool-versions", "rebar.lock", "config/tooling.lock"],
        Before = [{Path, file:read_file(Path)} || Path <- Paths],
        Release = fun(Tag, Draft, Prerelease) ->
            #{<<"tag_name">> => Tag, <<"draft">> => Draft, <<"prerelease">> => Prerelease}
        end,
        Current = Release(<<"OTP-29.1.2">>, false, false),
        Newer = Release(<<"OTP-29.1.3">>, false, false),
        Draft = Release(<<"OTP-29.1.9">>, true, false),
        Prerelease = Release(<<"OTP-29.2.0">>, false, true),
        Future = Release(<<"OTP-30.0.0">>, false, false),
        ?assertEqual(
            {ok, <<"29.1.3">>},
            update_logic_otp_observations(
                <<"29.1.2">>, [[Current, Newer, Draft, Prerelease, Future]]
            )
        ),
        ?assertEqual({ok, none}, update_logic_otp_observations(<<"29.1.2">>, [[Current]])),
        with_update_fixture([[Current, Newer, Draft, Prerelease, Future]], fun(Path) ->
            {0, Output} = run_update_cli([
                "scripts/check_updates.escript", "otp-releases", "--fixture", Path
            ]),
            Report = json:decode(string:trim(Output)),
            ?assertEqual(<<"fixture">>, maps:get(<<"source">>, Report)),
            ?assertEqual(<<"observational-only">>, maps:get(<<"status">>, Report)),
            ?assertEqual(<<"29.1.2">>, maps:get(<<"current">>, Report)),
            ?assertEqual(<<"29.1.3">>, maps:get(<<"candidate">>, Report))
        end),
        FullPage = [
            Current
            | [
                Release(iolist_to_binary(["OTP-28.0.", integer_to_list(N)]), false, false)
             || N <- lists:seq(1, 99)
            ]
        ],
        with_update_fixture([FullPage, [Newer]], fun(Path) ->
            {0, Output} = run_update_cli([
                "scripts/check_updates.escript", "otp-releases", "--fixture", Path
            ]),
            ?assertEqual(<<"29.1.3">>, maps:get(<<"candidate">>, json:decode(string:trim(Output))))
        end),
        Metadata = iolist_to_binary(json:encode([[Current, Newer]])),
        Duplicate = binary:replace(
            Metadata,
            <<"\"draft\":false">>,
            <<"\"draft\":false,\"draft\":false">>
        ),
        ?assertNotEqual(Metadata, Duplicate),
        with_update_fixture_data(Duplicate, fun(Path) ->
            {Status, _} = run_update_cli([
                "scripts/check_updates.escript", "otp-releases", "--fixture", Path
            ]),
            ?assertNotEqual(0, Status)
        end),
        Invalid = [
            [[Newer]],
            [[Current, Current]],
            [[Current, maps:remove(<<"draft">>, Newer)]],
            [[Current, Newer#{<<"prerelease">> => <<"false">>}]],
            [FullPage],
            [FullPage, [Current]],
            [[Current], [Newer]],
            []
        ],
        lists:foreach(
            fun(Fixture) ->
                with_update_fixture(Fixture, fun(Path) ->
                    {Status, _} = run_update_cli([
                        "scripts/check_updates.escript", "otp-releases", "--fixture", Path
                    ]),
                    ?assertNotEqual(0, Status)
                end)
            end,
            Invalid
        ),
        ?assertEqual(Before, [{Path, file:read_file(Path)} || Path <- Paths])
    end}.

otp_release_upstream_errors_and_pin_changes_fail_closed_test_() ->
    {timeout, 30, fun() ->
        BuildDir =
            case os:getenv("REBAR_BASE_DIR") of
                false -> "_build";
                Value -> Value
            end,
        Base = filename:absname(
            filename:join([
                BuildDir,
                "update-fixtures",
                "otp-observation-" ++
                    binary_to_list(
                        binary:encode_hex(
                            crypto:strong_rand_bytes(16), lowercase
                        )
                    )
            ])
        ),
        ScriptDir = filename:join(Base, "scripts"),
        ConfigDir = filename:join(Base, "config"),
        BinDir = filename:join(Base, "bin"),
        ok = filelib:ensure_dir(filename:join(ScriptDir, "placeholder")),
        ok = file:make_dir(ConfigDir),
        ok = file:make_dir(BinDir),
        Script = filename:join(ScriptDir, "check_updates.escript"),
        Header = filename:join(ScriptDir, "update_logic.hrl"),
        ToolPath = filename:join(Base, ".tool-versions"),
        LockPath = filename:join(ConfigDir, "tooling.lock"),
        Curl = filename:join(BinDir, "curl"),
        Page1 = filename:join(Base, "page1.json"),
        Page2 = filename:join(Base, "page2.json"),
        try
            {ok, _} = file:copy("scripts/check_updates.escript", Script),
            {ok, _} = file:copy("scripts/update_logic.hrl", Header),
            ok = file:write_file(ToolPath, <<"erlang 29.1.2\nrebar 3.28.0\nelixir 1.0\n">>),
            ok = file:write_file(LockPath, <<"#{otp_release => #{version => \"29.1.2\"}}.\n">>),
            Response =
                "'[{\"tag_name\":\"OTP-29.1.2\",\"draft\":false,\"prerelease\":false},"
                "{\"tag_name\":\"OTP-29.1.3\",\"draft\":false,\"prerelease\":false}]'",
            Run = fun() ->
                Port = open_port({spawn_executable, os:find_executable("escript")}, [
                    binary,
                    exit_status,
                    stderr_to_stdout,
                    use_stdio,
                    {cd, Base},
                    {env, [{"PATH", BinDir ++ ":" ++ os:getenv("PATH")}]},
                    {args, [Script, "otp-releases"]}
                ]),
                plan_output(Port, <<>>)
            end,
            ok = file:write_file(Curl, [
                "#!/bin/sh\ncase \"$*\" in *'--max-time 30'*'per_page=100&page=1'*) ;; ",
                "*) exit 42 ;; esac\nprintf '%s' ",
                Response,
                "\n"
            ]),
            ok = file:change_mode(Curl, 8#755),
            {0, Output} = Run(),
            Report = json:decode(string:trim(Output)),
            ?assertEqual(<<"29.1.3">>, maps:get(<<"candidate">>, Report)),
            ?assertEqual(1, length(maps:get(<<"metadata_sha256">>, Report))),
            ok = file:write_file(LockPath, <<"#{otp_release => #{version => \"29.1.1\"}}.\n">>),
            {MismatchStatus, MismatchOutput} = Run(),
            ?assertNotEqual(0, MismatchStatus),
            ?assertNotEqual(nomatch, binary:match(MismatchOutput, <<"OTP pins disagree">>)),
            ok = file:write_file(LockPath, <<"#{otp_release => #{version => \"29.1.2\"}}.\n">>),
            Release = fun(Tag) ->
                #{<<"tag_name">> => Tag, <<"draft">> => false, <<"prerelease">> => false}
            end,
            FullPage = [
                Release(<<"OTP-29.1.2">>)
                | [
                    Release(iolist_to_binary(["OTP-28.0.", integer_to_list(N)]))
                 || N <- lists:seq(1, 99)
                ]
            ],
            ok = file:write_file(Page1, json:encode(FullPage)),
            ok = file:write_file(Page2, json:encode([Release(<<"OTP-29.1.3">>)])),
            ok = file:write_file(Curl, [
                "#!/bin/sh\ncase \"$*\" in *'page=1') cat page1.json ;; ",
                "*'page=2') cat page2.json ;; *) exit 42 ;; esac\n"
            ]),
            {0, PagedOutput} = Run(),
            PagedReport = json:decode(string:trim(PagedOutput)),
            ?assertEqual(<<"29.1.3">>, maps:get(<<"candidate">>, PagedReport)),
            ?assertEqual(2, length(maps:get(<<"metadata_sha256">>, PagedReport))),
            ok = file:write_file(Curl, [
                "#!/bin/sh\ncase \"$*\" in *'page=1') cat page1.json ;; ",
                "*) exit 22 ;; esac\n"
            ]),
            {PageStatus, PageOutput} = Run(),
            ?assertNotEqual(0, PageStatus),
            ?assertEqual(nomatch, binary:match(PageOutput, <<"\"candidate\"">>)),
            ok = file:write_file(Curl, <<"#!/bin/sh\nexit 22\n">>),
            {ErrorStatus, ErrorOutput} = Run(),
            ?assertNotEqual(0, ErrorStatus),
            ?assertNotEqual(nomatch, binary:match(ErrorOutput, <<"metadata request failed">>)),
            ok = file:write_file(Curl, [
                "#!/bin/sh\nprintf '\\n% changed\\n' >> config/tooling.lock\n",
                "printf '%s' ",
                Response,
                "\n"
            ]),
            {RaceStatus, RaceOutput} = Run(),
            ?assertNotEqual(0, RaceStatus),
            ?assertNotEqual(nomatch, binary:match(RaceOutput, <<"pins changed">>)),
            ?assertEqual(nomatch, binary:match(RaceOutput, <<"\"candidate\"">>)),
            ok = file:write_file(
                LockPath,
                <<
                    "#{otp_release => #{native_system => #{distribution => \"ubuntu\", "
                    "release => \"24.04\"}}}.\n"
                >>
            ),
            ok = file:write_file(Curl, [
                "#!/bin/sh\nprintf '\\n% changed\\n' >> config/tooling.lock\n",
                "printf 'Dist: resolute\\nVersion: 26.04 LTS\\nSupported: 1\\n'\n"
            ]),
            UbuntuPort = open_port({spawn_executable, os:find_executable("escript")}, [
                binary,
                exit_status,
                stderr_to_stdout,
                use_stdio,
                {cd, Base},
                {env, [{"PATH", BinDir ++ ":" ++ os:getenv("PATH")}]},
                {args, [Script, "ubuntu-releases"]}
            ]),
            {UbuntuStatus, UbuntuOutput} = plan_output(UbuntuPort, <<>>),
            ?assertNotEqual(0, UbuntuStatus),
            ?assertNotEqual(nomatch, binary:match(UbuntuOutput, <<"tooling lock changed">>)),
            ?assertEqual(nomatch, binary:match(UbuntuOutput, <<"\"candidates\"">>))
        after
            lists:foreach(
                fun(Path) ->
                    case file:delete(Path) of
                        ok -> ok;
                        {error, enoent} -> ok
                    end
                end,
                [Page2, Page1]
            ),
            ok = file:delete(Curl),
            ok = file:delete(LockPath),
            ok = file:delete(ToolPath),
            ok = file:delete(Header),
            ok = file:delete(Script),
            ok = file:del_dir(BinDir),
            ok = file:del_dir(ConfigDir),
            ok = file:del_dir(ScriptDir),
            ok = file:del_dir(Base)
        end
    end}.

incomplete_update_metadata_and_proposals_fail_closed_test() ->
    Fixture = fixture("metadata.json"),
    Otp = maps:get(<<"otp">>, Fixture),
    [Hex] = maps:get(<<"hex">>, Fixture),
    Invalid = [
        maps:remove(<<"otp">>, Fixture),
        Fixture#{<<"otp">> => Otp#{<<"releases">> => []}},
        Fixture#{<<"otp">> => Otp#{<<"releases">> => [<<"OTP-30.0.0">>]}},
        Fixture#{<<"otp">> => Otp#{<<"releases">> => [<<"OTP-29.1.2">>, null]}},
        Fixture#{<<"hex">> => [Hex#{<<"releases">> => []}]},
        Fixture#{<<"hex">> => [Hex#{<<"releases">> => [<<"1.8.1">>, null]}]},
        Fixture#{<<"hex">> => [Hex#{<<"releases">> => [<<"1.8.0">>, <<"not-a-version">>]}]},
        Fixture#{<<"hex">> => [Hex#{<<"current">> => <<"invalid">>}]}
    ],
    lists:foreach(
        fun(Metadata) -> ?assertMatch({error, _}, update_logic_plan(Metadata, [])) end,
        Invalid
    ),
    ?assertMatch({error, _}, update_logic_plan(Fixture, [<<"update/valid">>, null])),
    ?assertMatch({error, _}, update_logic_plan(Fixture, [<<>>])).

open_pull_request_metadata_must_be_complete_test() ->
    Pr = #{<<"headRefName">> => <<"update/hex-jsone-1.8.1">>},
    ?assertEqual(
        {ok, [<<"update/hex-jsone-1.8.1">>]},
        update_logic_open_proposals([Pr])
    ),
    ?assertMatch({error, _}, update_logic_open_proposals([Pr, null])),
    ?assertMatch({error, _}, update_logic_open_proposals([#{}])),
    ?assertMatch({error, _}, update_logic_open_proposals([#{<<"headRefName">> => <<>>}])),
    ?assertMatch({error, _}, update_logic_open_proposals(lists:duplicate(1000, Pr))).

ubuntu_release_discovery_keeps_migrations_unsupported_test() ->
    Metadata = <<
        "Dist: noble\nVersion: 24.04.4 LTS\nSupported: 1\n\n",
        "Dist: questing\nVersion: 25.10\nSupported: 0\n\n",
        "Dist: resolute\nVersion: 26.04.1 LTS\nSupported: 1\n"
    >>,
    ?assertEqual(
        {ok, [
            #{
                <<"series">> => <<"25.10">>,
                <<"version">> => <<"25.10">>,
                <<"codename">> => <<"questing">>,
                <<"vendor_supported">> => false,
                <<"status">> => <<"unsupported-platform-migration">>
            },
            #{
                <<"series">> => <<"26.04">>,
                <<"version">> => <<"26.04.1 LTS">>,
                <<"codename">> => <<"resolute">>,
                <<"vendor_supported">> => true,
                <<"status">> => <<"unsupported-platform-migration">>
            }
        ]},
        update_logic_ubuntu_releases(<<"24.04">>, Metadata)
    ),
    ?assertMatch({error, _}, update_logic_ubuntu_releases(<<"24.04">>, <<>>)),
    ?assertMatch(
        {error, _},
        update_logic_ubuntu_releases(
            <<"24.04">>,
            <<"Dist: noble\nVersion: 24.04 LTS\n">>
        )
    ),
    ?assertMatch(
        {error, _},
        update_logic_ubuntu_releases(
            <<"24.04">>,
            <<"Dist: resolute\nVersion: 26.04 LTS\nSupported: 1\n">>
        )
    ),
    ?assertMatch(
        {error, _},
        update_logic_ubuntu_releases(
            <<"24.04">>,
            <<"Dist: noble\nVersion: 24.04 LTS\nVersion: 25.04\nSupported: 1\n">>
        )
    ).

ubuntu_package_discovery_requires_complete_consistent_lock_test() ->
    Package = fun(Name, Source) ->
        #{
            name => Name, version => "1.0", source_package => Source, source_version => "1.0"
        }
    end,
    Lock = #{
        otp_release => #{
            native_system => #{
                distribution => "ubuntu",
                release => "24.04",
                architecture => "amd64",
                packages => [Package("libc6", "glibc")]
            },
            build_runtime => #{native_system => #{packages => [Package("libssl3t64", "openssl")]}},
            launcher => #{packages => [Package("dash", "dash")]},
            nss => #{packages => [Package("libnss-systemd", "systemd")]}
        }
    },
    {ok, <<"24.04">>, <<"amd64">>, Packages} = update_logic_ubuntu_package_pins(Lock),
    ?assert(
        lists:any(
            fun({Name, _, Source, _}) ->
                Name =:= <<"libc6">> andalso Source =:= <<"glibc">>
            end,
            Packages
        )
    ),
    ?assert(
        lists:any(
            fun({Name, _, Source, _}) ->
                Name =:= <<"libssl3t64">> andalso Source =:= <<"openssl">>
            end,
            Packages
        )
    ),
    ?assertMatch({error, _}, update_logic_ubuntu_package_pins(#{})),
    Otp = maps:get(otp_release, Lock),
    Runtime = maps:get(build_runtime, Otp),
    Native = maps:get(native_system, Runtime),
    [First | Rest] = maps:get(packages, Native),
    Conflict = First#{version => "99.0"},
    Broken = Lock#{
        otp_release => Otp#{
            build_runtime => Runtime#{
                native_system => Native#{packages => [First, Conflict | Rest]}
            }
        }
    },
    ?assertMatch({error, _}, update_logic_ubuntu_package_pins(Broken)),
    ?assertMatch(
        {error, _},
        update_logic_ubuntu_package_pins(
            Lock#{otp_release => Otp#{nss => #{packages => []}}}
        )
    ),
    LockedNative = maps:get(native_system, Otp),
    ?assertMatch(
        {error, _},
        update_logic_ubuntu_package_pins(
            Lock#{otp_release => Otp#{native_system => LockedNative#{architecture => "amd64\nx"}}}
        )
    ),
    ?assertMatch(
        {error, _},
        update_logic_ubuntu_package_pins(
            Lock#{otp_release => Otp#{native_system => LockedNative#{release => "24.04.1"}}}
        )
    ),
    ?assertMatch(
        {error, _},
        update_logic_ubuntu_package_pins(
            Lock#{
                otp_release => Otp#{
                    build_runtime => Runtime#{
                        native_system => Native#{
                            packages => [First#{source_package => "bad source"} | Rest]
                        }
                    }
                }
            }
        )
    ).

ubuntu_lock_snapshot_requires_one_valid_term_test() ->
    {ok, Bytes} = file:read_file("config/tooling.lock"),
    {ok, [Lock]} = file:consult("config/tooling.lock"),
    ?assertEqual({ok, Lock}, update_logic_lock_snapshot(Bytes)),
    ?assertMatch({error, _}, update_logic_lock_snapshot(<<"#{otp_release => ">>)),
    ?assertMatch({error, _}, update_logic_lock_snapshot(<<"#{}.\n#{}.\n">>)),
    ?assertMatch({error, _}, update_logic_lock_snapshot(<<"not_a_map.">>)),
    ?assertMatch({error, _}, update_logic_lock_snapshot(<<255>>)).

ubuntu_package_discovery_rejects_unavailable_observation_test_() ->
    {timeout, 30, fun() ->
        BuildDir =
            case os:getenv("REBAR_BASE_DIR") of
                false -> "_build";
                Value -> Value
            end,
        Base = filename:absname(
            filename:join([
                BuildDir,
                "update-fixtures",
                "lock-race-" ++
                    binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16), lowercase))
            ])
        ),
        ScriptDir = filename:join(Base, "scripts"),
        ConfigDir = filename:join(Base, "config"),
        BinDir = filename:join(Base, "bin"),
        ok = filelib:ensure_dir(filename:join(ScriptDir, "placeholder")),
        ok = file:make_dir(ConfigDir),
        ok = file:make_dir(BinDir),
        Script = filename:join(ScriptDir, "check_updates.escript"),
        Header = filename:join(ScriptDir, "update_logic.hrl"),
        LockPath = filename:join(ConfigDir, "tooling.lock"),
        Podman = filename:join(BinDir, "podman"),
        OutputPath = filename:join(Base, "report.json"),
        try
            {ok, _} = file:copy("scripts/check_updates.escript", Script),
            {ok, _} = file:copy("scripts/update_logic.hrl", Header),
            Package = #{
                name => "liba",
                version => "1.0",
                source_package => "liba",
                source_version => "1.0"
            },
            Packages = #{packages => [Package]},
            Lock = #{
                otp_release => #{
                    native_system => Packages#{
                        distribution => "ubuntu", release => "24.04", architecture => "amd64"
                    },
                    build_runtime => #{native_system => Packages},
                    launcher => Packages,
                    nss => Packages
                }
            },
            ok = file:write_file(LockPath, io_lib:format("~tp.~n", [Lock])),
            Hash = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
            Mock = [
                "#!/bin/sh\n",
                "if [ \"$1\" = info ]; then echo true; exit 0; fi\n",
                "printf '\\n% changed\\n' >> config/tooling.lock\n",
                "printf 'liba\\t1.0\\tequal\\tliba\\t1.0\\t",
                Hash,
                "\\tarchive-verified\\n'\n"
            ],
            ok = file:write_file(Podman, Mock),
            ok = file:change_mode(Podman, 8#755),
            Port = open_port({spawn_executable, os:find_executable("escript")}, [
                binary,
                exit_status,
                stderr_to_stdout,
                use_stdio,
                {cd, Base},
                {env, [{"PATH", BinDir ++ ":" ++ os:getenv("PATH")}]},
                {args, [Script, "ubuntu-packages", "--reconcile", "--output", OutputPath]}
            ]),
            {Status, Output} = plan_output(Port, <<>>),
            ?assertNotEqual(0, Status),
            ?assertNotEqual(nomatch, binary:match(Output, <<"no distribution image is pinned">>)),
            ?assertEqual(nomatch, binary:match(Output, <<"\"packages\"">>)),
            ?assertEqual({error, enoent}, file:read_file(OutputPath))
        after
            case file:delete(OutputPath) of
                ok -> ok;
                {error, enoent} -> ok
            end,
            ok = file:delete(Podman),
            ok = file:delete(LockPath),
            ok = file:delete(Header),
            ok = file:delete(Script),
            ok = file:del_dir(BinDir),
            ok = file:del_dir(ConfigDir),
            ok = file:del_dir(ScriptDir),
            ok = file:del_dir(Base)
        end
    end}.

ubuntu_package_candidate_output_must_match_complete_inventory_test() ->
    Pins = [
        {<<"liba">>, <<"1:2.0~rc1">>, <<"source-a">>, <<"1:2.0~rc1">>},
        {<<"libb">>, <<"1.2">>, <<"source-b">>, <<"1.2">>}
    ],
    Hash = <<"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef">>,
    Output = iolist_to_binary([
        <<"liba\t1:2.0\tnewer\tsource-a\t1:2.0\t">>,
        Hash,
        <<"\tmetadata-only\n">>,
        <<"libb\t1.2\tequal\tsource-b\t1.2\t">>,
        Hash,
        <<"\tmetadata-only\n">>
    ]),
    {ok, [First, Second]} = update_logic_ubuntu_package_candidates(
        Pins, Output, <<"metadata-only">>
    ),
    ?assertEqual(<<"newer">>, maps:get(<<"comparison">>, First)),
    ?assertEqual(<<"1:2.0~rc1">>, maps:get(<<"locked_version">>, First)),
    ?assertEqual(<<"source-a">>, maps:get(<<"candidate_source_package">>, First)),
    ?assertEqual(Hash, maps:get(<<"candidate_archive_sha256">>, First)),
    ?assertEqual(<<"equal">>, maps:get(<<"comparison">>, Second)),
    lists:foreach(
        fun(Invalid) ->
            ?assertMatch(
                {error, _},
                update_logic_ubuntu_package_candidates(Pins, Invalid, <<"metadata-only">>)
            )
        end,
        [
            <<"liba\t1:2.0\tnewer\n">>,
            <<Output/binary, Output/binary>>,
            iolist_to_binary([
                <<"liba\t1:2.0\tnewer\tsource-a\t1:2.0\t">>,
                Hash,
                <<"\tmetadata-only\nlibb\t1.2\tequal\twrong-source\t1.2\t">>,
                Hash,
                <<"\tmetadata-only\n">>
            ]),
            iolist_to_binary([
                <<"liba\t1:2.0\tnewer\tsource-a\t1:2.0\tbad\tmetadata-only\n">>,
                <<"libb\t1.2\tequal\tsource-b\t1.2\t">>,
                Hash,
                <<"\tmetadata-only\n">>
            ]),
            iolist_to_binary([
                <<"liba\t1:2.0\tunknown\tsource-a\t1:2.0\t">>,
                Hash,
                <<"\tmetadata-only\nlibb\t1.2\tequal\tsource-b\t1.2\t">>,
                Hash,
                <<"\tmetadata-only\n">>
            ]),
            iolist_to_binary([
                <<"liba\t1:2.0\tnewer\tsource-a\t1:2.0\t">>,
                Hash,
                <<"\tmetadata-only\nlibb\t(none)\tequal\tsource-b\t1.2\t">>,
                Hash,
                <<"\tmetadata-only\n">>
            ]),
            iolist_to_binary([
                Output,
                <<"extra\t1\tnewer\textra\t1\t">>,
                Hash,
                <<"\tmetadata-only\n">>
            ]),
            iolist_to_binary([
                <<"liba\t1:2.0\tnewer\tsource-a\t1:2.0\t">>,
                Hash,
                <<"\tmetadata-only\nlibb\t1.2\tnewer\tsource-b\t1.2\t">>,
                Hash,
                <<"\tmetadata-only\n">>
            ])
        ]
    ),
    Verified = binary:replace(Output, <<"metadata-only">>, <<"archive-verified">>, [global]),
    {ok, VerifiedRows} = update_logic_ubuntu_package_candidates(
        Pins, Verified, <<"archive-verified">>
    ),
    ?assert(
        lists:all(
            fun(Row) ->
                maps:get(<<"archive_verification">>, Row) =:= <<"archive-verified">>
            end,
            VerifiedRows
        )
    ),
    ?assertMatch(
        {error, _},
        update_logic_ubuntu_package_candidates(
            Pins, Output, <<"archive-verified">>
        )
    ),
    ?assertMatch(
        {error, _},
        update_logic_ubuntu_package_candidates(
            Pins, Verified, <<"metadata-only">>
        )
    ).

ubuntu_package_discovery_without_native_evidence_fails_closed_test_() ->
    {timeout, 30, fun() ->
        Before = file:read_file("config/tooling.lock"),
        with_update_fixture_data(<<"incomplete\n">>, fun(Path) ->
            OutputPath = Path ++ ".report",
            Args = [
                "scripts/check_updates.escript",
                "ubuntu-packages",
                "--fixture",
                Path,
                "--output",
                OutputPath
            ],
            ok = file:write_file(OutputPath, <<"existing">>, [exclusive]),
            try
                {Status, Output} = run_update_cli(Args),
                ?assertNotEqual(0, Status),
                ?assertNotEqual(
                    nomatch, binary:match(Output, <<"incomplete Ubuntu package inventory">>)
                ),
                ?assertEqual({ok, <<"existing">>}, file:read_file(OutputPath)),
                ok = file:delete(OutputPath),
                {Status2, _} = run_update_cli(Args),
                ?assertNotEqual(0, Status2),
                ?assertEqual({error, enoent}, file:read_file(OutputPath))
            after
                case file:delete(OutputPath) of
                    ok -> ok;
                    {error, enoent} -> ok
                end
            end
        end),
        ?assertEqual(Before, file:read_file("config/tooling.lock"))
    end}.

ubuntu_package_independent_observations_must_reconcile_test() ->
    Pins = [
        {<<"liba">>, <<"1.0">>, <<"source-a">>, <<"1.0">>},
        {<<"libb">>, <<"1.0">>, <<"source-b">>, <<"1.0">>}
    ],
    Hash = <<"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef">>,
    OtherHash = <<"1123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef">>,
    A = iolist_to_binary([
        <<"liba\t1.1\tnewer\tsource-a\t1.1\t">>,
        Hash,
        <<"\tarchive-verified\n">>
    ]),
    B = iolist_to_binary([
        <<"libb\t1.0\tequal\tsource-b\t1.0\t">>,
        Hash,
        <<"\tarchive-verified\n">>
    ]),
    Left = <<A/binary, B/binary>>,
    Right = <<B/binary, A/binary>>,
    ?assertMatch({ok, [_, _]}, update_logic_ubuntu_reconcile(Pins, Left, Right)),
    HashDrift = binary:replace(Right, Hash, OtherHash),
    ?assertMatch({error, _}, update_logic_ubuntu_reconcile(Pins, Left, HashDrift)),
    VersionDrift = binary:replace(Right, <<"1.1">>, <<"1.2">>, [global]),
    ?assertMatch({error, _}, update_logic_ubuntu_reconcile(Pins, Left, VersionDrift)),
    ?assertMatch({error, _}, update_logic_ubuntu_reconcile(Pins, Left, A)),
    ?assertMatch({error, _}, update_logic_ubuntu_reconcile(Pins, Left, <<Right/binary, A/binary>>)),
    Unverified = binary:replace(Right, <<"archive-verified">>, <<"metadata-only">>, [global]),
    ?assertMatch({error, _}, update_logic_ubuntu_reconcile(Pins, Left, Unverified)).

ubuntu_release_discovery_cli_does_not_change_locks_test_() ->
    {timeout, 30, fun ubuntu_release_discovery_cli_does_not_change_locks/0}.

ubuntu_release_discovery_cli_does_not_change_locks() ->
    Paths = [".tool-versions", "rebar.lock", "config/tooling.lock"],
    Before = [{Path, file:read_file(Path)} || Path <- Paths],
    Metadata = <<
        "Dist: noble\nVersion: 24.04.4 LTS\nSupported: 1\n\n",
        "Dist: resolute\nVersion: 26.04.1 LTS\nSupported: 1\n\n",
        "Dist: future\nVersion: 27.04 LTS\nSupported: 1\n"
    >>,
    with_update_fixture_data(Metadata, fun(Path) ->
        Port = open_port({spawn_executable, os:find_executable("escript")}, [
            binary,
            exit_status,
            stderr_to_stdout,
            use_stdio,
            {args, ["scripts/check_updates.escript", "ubuntu-releases", "--fixture", Path]}
        ]),
        {0, Output} = plan_output(Port, <<>>),
        Report = json:decode(string:trim(Output)),
        ?assertEqual(<<"26.04">>, maps:get(<<"baseline">>, Report)),
        ?assertEqual(<<"observational-only">>, maps:get(<<"status">>, Report)),
        [Candidate] = maps:get(<<"candidates">>, Report),
        ?assertEqual(<<"27.04">>, maps:get(<<"series">>, Candidate)),
        ?assertEqual(<<"unsupported-platform-migration">>, maps:get(<<"status">>, Candidate))
    end),
    ?assertEqual(Before, [{Path, file:read_file(Path)} || Path <- Paths]).

incomplete_update_metadata_cli_test_() ->
    {timeout, 30, fun incomplete_update_metadata_cli/0}.

incomplete_update_metadata_cli() ->
    Metadata = maps:remove(<<"otp">>, fixture("metadata.json")),
    with_update_fixture(Metadata, fun(Path) ->
        Port = open_port({spawn_executable, os:find_executable("escript")}, [
            binary,
            exit_status,
            stderr_to_stdout,
            use_stdio,
            {args, ["scripts/check_updates.escript", "plan", "--fixture", Path]}
        ]),
        {Status, Output} = plan_output(Port, <<>>),
        ?assertNotEqual(0, Status),
        ?assertNotEqual(nomatch, binary:match(Output, <<"invalid or incomplete update metadata">>))
    end).

cyclonedx_latest_check_matches_locked_releases_test() ->
    {ok, [Lock]} = file:consult("config/tooling.lock"),
    Validator = maps:get(validator, Lock),
    Specification = maps:get(cyclonedx_specification, Lock),
    Latest = #{
        <<"cli_version">> => list_to_binary(maps:get(version, Validator)),
        <<"spec_release">> => list_to_binary(maps:get(release, Specification))
    },
    with_update_fixture(Latest, fun(Path) ->
        {0, Output} = run_cyclonedx_check(Path),
        ?assertNotEqual(nomatch, binary:match(Output, <<"match upstream latest">>))
    end).

cyclonedx_latest_check_reports_stale_releases_test() ->
    with_update_fixture(
        #{<<"cli_version">> => <<"0.0.0">>, <<"spec_release">> => <<"0.0.0">>},
        fun(Path) ->
            {1, Output} = run_cyclonedx_check(Path),
            ?assertNotEqual(nomatch, binary:match(Output, <<"CycloneDX CLI pin is stale">>)),
            ?assertNotEqual(
                nomatch, binary:match(Output, <<"CycloneDX specification pin is stale">>)
            )
        end
    ).

proposal_permission_failure_is_not_reported_as_no_updates_test() ->
    ?assertEqual(
        {error, <<"repository permission denied">>},
        update_logic_plan(fixture("metadata.json"), fixture("permission-error.json"))
    ).

update_execution_rejects_compatibility_mode_before_network_test_() ->
    {timeout, 30, fun update_execution_rejects_compatibility_mode_before_network/0}.

update_execution_rejects_compatibility_mode_before_network() ->
    Port = open_port({spawn_executable, os:find_executable("escript")}, [
        binary,
        exit_status,
        stderr_to_stdout,
        use_stdio,
        {env, [{"OPENDSC_OTP_MODE", "compatibility"}]},
        {args, ["scripts/check_updates.escript", "run"]}
    ]),
    {Status, Output} = plan_output(Port, <<>>),
    ?assertNotEqual(0, Status),
    ?assertNotEqual(nomatch, binary:match(Output, <<"update proposals require strict OTP mode">>)).

update_execution_rejects_unisolated_publication_test_() ->
    {timeout, 30, fun update_execution_rejects_unisolated_publication/0}.

update_execution_rejects_unisolated_publication() ->
    Port = open_port({spawn_executable, os:find_executable("escript")}, [
        binary,
        exit_status,
        stderr_to_stdout,
        use_stdio,
        {env, [{"OPENDSC_OTP_MODE", "strict"}]},
        {args, ["scripts/check_updates.escript", "run"]}
    ]),
    {Status, Output} = plan_output(Port, <<>>),
    ?assertNotEqual(0, Status),
    ?assertNotEqual(nomatch, binary:match(Output, <<"isolated publication is not implemented">>)).

update_workflow_uses_exact_pinned_runtime_test() ->
    {ok, Workflow} = file:read_file(".github/workflows/updates.yml"),
    ?assertNotEqual(nomatch, binary:match(Workflow, <<"OPENDSC_OTP_MODE: strict">>)),
    ?assertNotEqual(nomatch, binary:match(Workflow, <<"version-file: .tool-versions">>)),
    ?assertNotEqual(nomatch, binary:match(Workflow, <<"version-type: strict">>)),
    ?assertEqual(nomatch, binary:match(Workflow, <<"otp-version: latest-29">>)).

update_workflow_prepares_release_inventory_inputs_test() ->
    {ok, Workflow} = file:read_file(".github/workflows/updates.yml"),
    {Validator, _} = binary:match(Workflow, <<"bash scripts/prepare_validator.sh">>),
    {Mix, _} = binary:match(Workflow, <<"mix deps.get --check-locked">>),
    {Run, _} = binary:match(Workflow, <<"escript scripts/check_updates.escript run">>),
    ?assert(Validator < Run),
    ?assert(Mix < Run),
    ?assertNotEqual(nomatch, binary:match(Workflow, <<"working-directory: apps/nf/opendsc_management">>)).

update_workflow_fails_closed_until_publication_is_isolated_test() ->
    {ok, Workflow} = file:read_file(".github/workflows/updates.yml"),
    {Gate, _} = binary:match(Workflow, <<"Reject unsafe proposal execution">>),
    {Build, _} = binary:match(Workflow, <<"bash scripts/prepare_validator.sh">>),
    ?assert(Gate < Build),
    ?assertEqual(nomatch, binary:match(Workflow, <<"contents: write">>)),
    ?assertEqual(nomatch, binary:match(Workflow, <<"pull-requests: write">>)),
    ?assertNotEqual(nomatch, binary:match(Workflow, <<"persist-credentials: false">>)).

update_workflow_observes_candidates_without_publication_credentials_test() ->
    {ok, Workflow} = file:read_file(".github/workflows/updates.yml"),
    {ok, Script} = file:read_file("scripts/check_updates.escript"),
    [Discovery, Proposal] = binary:split(Workflow, <<"  propose:">>),
    lists:foreach(
        fun(Text) ->
            ?assertNotEqual(nomatch, binary:match(Discovery, Text))
        end,
        [
            <<"  discover:">>,
            <<"contents: read">>,
            <<"persist-credentials: false">>,
            <<"check_updates.escript otp-releases">>,
            <<"check_updates.escript hex-releases --include-management --verify-archives">>,
            <<"check_updates.escript ubuntu-releases">>,
            <<"check_updates.escript ubuntu-packages --reconcile --output">>,
            <<"update-observations">>
        ]
    ),
    ?assertEqual(nomatch, binary:match(Script, <<"docker.io/library/ubuntu@sha256:">>)),
    ?assertEqual(nomatch, binary:match(Discovery, <<"podman pull --authfile">>)),
    ?assertEqual(nomatch, binary:match(Discovery, <<"GH_TOKEN">>)),
    ?assertEqual(nomatch, binary:match(Discovery, <<"contents: write">>)),
    ?assertNotEqual(nomatch, binary:match(Proposal, <<"Reject unsafe proposal execution">>)).

update_proposals_require_human_dco_review_test() ->
    {ok, Workflow} = file:read_file(".github/workflows/updates.yml"),
    {ok, Script} = file:read_file("scripts/check_updates.escript"),
    ?assertNotEqual(nomatch, binary:match(Workflow, <<"GIT_AUTHOR_NAME: github-actions[bot]">>)),
    ?assertNotEqual(nomatch, binary:match(Workflow, <<"GIT_AUTHOR_EMAIL:">>)),
    ?assertNotEqual(nomatch, binary:match(Workflow, <<"GIT_COMMITTER_NAME: github-actions[bot]">>)),
    ?assertNotEqual(nomatch, binary:match(Workflow, <<"GIT_COMMITTER_EMAIL:">>)),
    ?assertEqual(nomatch, binary:match(Script, <<"\"--signoff\"">>)),
    ?assertNotEqual(nomatch, binary:match(Script, <<"human DCO 1.1 sign-off">>)).

proposal_inventory_uses_assembled_release_test() ->
    Release = filename:join(["custom-build", "default", "rel", "opendsc"]),
    lists:foreach(
        fun(Profile) ->
            ?assertEqual(
                [
                    "check",
                    "--profile",
                    Profile,
                    "--release-dir",
                    Release
                ],
                update_logic_inventory_args(Profile, "custom-build")
            )
        end,
        ["default", "test"]
    ),
    {ok, Script} = file:read_file("scripts/check_updates.escript"),
    {Build, _} = binary:match(Script, <<"run_command(rebar3, [\"release\"])">>),
    {Check, _} = binary:match(Script, <<"update_logic_inventory_args(\"default\"">>),
    ?assert(Build < Check).

candidate_audit_requires_clean_exact_revision_test() ->
    Revision = <<"0123456789abcdef0123456789abcdef01234567">>,
    Groups = [<<"runtime">>, <<"build">>, <<"documentation">>, <<"test">>],
    Checked = [
        #{
            <<"package">> => #{
                <<"name">> => Group,
                <<"version">> => <<"1.0.0">>,
                <<"ecosystem">> => <<"Hex">>,
                <<"purl">> => <<"pkg:hex/", Group/binary, "@1.0.0">>
            },
            <<"inventory_ref">> => Group,
            <<"inventory_groups">> => [Group],
            <<"advisory_query">> => #{
                <<"package">> => #{
                    <<"purl">> => <<"pkg:hex/", Group/binary, "@1.0.0">>
                }
            },
            <<"shipped">> => false,
            <<"vulnerabilities">> => []
        }
     || Group <- Groups
    ],
    Clean = #{
        <<"outcome">> => <<"clean">>,
        <<"fixture">> => false,
        <<"source_revision">> => Revision,
        <<"scanner_status">> => <<"success">>,
        <<"scanner_provider">> => <<"otp-osv-api">>,
        <<"inventory_digest">> => binary:copy(<<"a">>, 64),
        <<"groups">> => Groups,
        <<"expected_packages">> => [<<"pkg:hex/", Group/binary, "@1.0.0">> || Group <- Groups],
        <<"checked_packages">> => Checked,
        <<"group_packages">> => maps:from_list([
            {Group, [<<"pkg:hex/", Group/binary, "@1.0.0">>]}
         || Group <- Groups
        ])
    },
    ?assertEqual(ok, update_logic_candidate_audit_result(0, Clean, Revision)),
    [First | Rest] = Checked,
    Finding = #{<<"id">> => <<"OSV-TEST">>, <<"affected">> => [#{}]},
    Vulnerable = Clean#{
        <<"outcome">> => <<"vulnerable">>,
        <<"checked_packages">> =>
            [First#{<<"vulnerabilities">> => [Finding]} | Rest]
    },
    ?assertMatch(
        {error, vulnerable},
        update_logic_candidate_audit_result(1, Vulnerable, Revision)
    ),
    Withdrawn = Finding#{<<"withdrawn">> => <<"2025-01-02T03:04:05Z">>},
    ?assertEqual(
        ok,
        update_logic_candidate_audit_result(
            0,
            Clean#{<<"checked_packages">> => [First#{<<"vulnerabilities">> => [Withdrawn]} | Rest]},
            Revision
        )
    ),
    ?assertMatch(
        {error, audit_error},
        update_logic_candidate_audit_result(2, Clean#{<<"outcome">> => <<"error">>}, Revision)
    ),
    ?assertMatch(
        {error, invalid_report},
        update_logic_candidate_audit_result(
            0, Clean#{<<"source_revision">> => <<"other">>}, Revision
        )
    ),
    ?assertMatch(
        {error, invalid_report},
        update_logic_candidate_audit_result(0, Clean#{<<"fixture">> => true}, Revision)
    ),
    ?assertMatch(
        {error, invalid_report},
        update_logic_candidate_audit_result(0, Clean#{<<"outcome">> => <<"vulnerable">>}, Revision)
    ),
    ?assertMatch(
        {error, invalid_report},
        update_logic_candidate_audit_result(0, maps:remove(<<"group_packages">>, Clean), Revision)
    ),
    Broken = [
        Clean#{<<"checked_packages">> => []},
        Clean#{<<"checked_packages">> => Rest},
        Clean#{<<"checked_packages">> => [First, First | Rest]},
        maps:remove(<<"expected_packages">>, Clean),
        Clean#{
            <<"group_packages">> => (maps:get(<<"group_packages">>, Clean))#{
                <<"runtime">> => []
            }
        },
        Clean#{<<"checked_packages">> => [First#{<<"vulnerabilities">> => [Finding]} | Rest]},
        Clean#{<<"scanner_provider">> => <<"unexpected">>},
        Clean#{<<"groups">> => [<<"runtime">>]},
        Clean#{<<"source_revision">> => <<"short">>}
    ],
    lists:foreach(
        fun(Report) ->
            ?assertMatch(
                {error, invalid_report}, update_logic_candidate_audit_result(0, Report, Revision)
            )
        end,
        Broken
    ),
    lists:foreach(
        fun(Timestamp) ->
            BadFinding = Finding#{<<"withdrawn">> => Timestamp},
            Bad = Clean#{
                <<"checked_packages">> => [First#{<<"vulnerabilities">> => [BadFinding]} | Rest]
            },
            ?assertEqual(
                {error, invalid_report}, update_logic_candidate_audit_result(0, Bad, Revision)
            )
        end,
        [<<"not-a-date">>, <<"2025-02-31T03:04:05Z">>, <<"2025-01-02T03:04:05+24:00">>]
    ),
    ?assertMatch(
        {error, invalid_report},
        update_logic_candidate_audit_result(
            1, Clean#{<<"outcome">> => <<"vulnerable">>}, Revision
        )
    ).

candidate_audit_precedes_push_and_retains_reports_test() ->
    {ok, Script} = file:read_file("scripts/check_updates.escript"),
    {ok, Workflow} = file:read_file(".github/workflows/updates.yml"),
    {Commit, _} = binary:match(Script, <<"\"commit\", \"--message\"">>),
    {Audit, _} = binary:match(Script, <<"audit_candidate(BaseDir, Revision)">>),
    {Push, _} = binary:match(Script, <<"push_candidate(Revision, Branch)">>),
    ?assert(Commit < Audit),
    ?assert(Audit < Push),
    ?assertNotEqual(nomatch, binary:match(Workflow, <<"if: always()">>)),
    ?assertNotEqual(nomatch, binary:match(Workflow, <<"candidate-evidence">>)).

candidate_must_remain_clean_during_audit_test() ->
    {ok, Script} = file:read_file("scripts/check_updates.escript"),
    {Audit, _} = binary:match(Script, <<"audit_candidate(BaseDir, Revision)">>),
    Positions = [
        Position
     || {Position, _} <- binary:matches(Script, <<"require_candidate_clean(Revision)">>)
    ],
    ?assert(lists:any(fun(Position) -> Position < Audit end, Positions)),
    ?assert(lists:any(fun(Position) -> Position > Audit end, Positions)).

candidate_push_uses_audited_object_id_test() ->
    {ok, Script} = file:read_file("scripts/check_updates.escript"),
    ?assertNotEqual(
        nomatch,
        binary:match(Script, <<"binary_to_list(Revision) ++ \":refs/heads/\" ++ Branch">>)
    ).

ubuntu_26_candidate_bom_query_requires_matching_ecosystem_test() ->
    Props = [
        #{<<"name">> => <<"opendsc:source_package">>, <<"value">> => <<"glibc">>},
        #{<<"name">> => <<"opendsc:source_version">>, <<"value">> => <<"2.43">>}
    ],
    Package = #{
        <<"ecosystem">> => <<"Ubuntu:26.04">>,
        <<"purl">> => <<"pkg:deb/ubuntu/libc6@2.43?arch=amd64&distro=ubuntu-26.04">>
    },
    Query = #{
        <<"package">> => #{<<"name">> => <<"glibc">>, <<"ecosystem">> => <<"Ubuntu:26.04">>},
        <<"version">> => <<"2.43">>
    },
    ?assert(update_logic_bom_query_matches(Package, Props, Query)),
    ?assert(
        update_logic_bom_query_matches(
            Package#{
                <<"ecosystem">> => <<"Ubuntu:24.04">>,
                <<"purl">> => <<"pkg:deb/ubuntu/libc6@2.43?arch=amd64&distro=ubuntu-24.04">>
            },
            Props,
            Query#{
                <<"package">> => #{
                    <<"name">> => <<"glibc">>, <<"ecosystem">> => <<"Ubuntu:24.04">>
                }
            }
        )
    ),
    ?assertNot(
        update_logic_bom_query_matches(
            Package, Props, Query#{
                <<"package">> => #{
                    <<"name">> => <<"glibc">>, <<"ecosystem">> => <<"Ubuntu:24.04">>
                }
            }
        )
    ),
    ?assertNot(
        update_logic_bom_query_matches(
            Package#{<<"purl">> => <<"pkg:deb/ubuntu/libc6@2.43?arch=amd64&distro=ubuntu-24.04">>},
            Props,
            Query
        )
    ),
    ?assertNot(
        update_logic_bom_query_matches(
            Package#{<<"ecosystem">> => <<"Ubuntu:28.04">>},
            Props,
            Query#{
                <<"package">> => #{<<"name">> => <<"glibc">>, <<"ecosystem">> => <<"Ubuntu:28.04">>}
            }
        )
    ).

candidate_bom_must_match_audit_inventory_test() ->
    Components = [
        audit_bom_component(<<"a">>, <<"runtime,build">>, <<"true">>),
        audit_bom_native_component(<<"bb">>, <<"documentation,test">>, <<"false">>)
    ],
    Bom = #{
        <<"bomFormat">> => <<"CycloneDX">>,
        <<"metadata">> => #{
            <<"properties">> => [
                #{
                    <<"name">> => <<"opendsc:inventory-scope">>,
                    <<"value">> => <<"complete-release-tool">>
                },
                #{<<"name">> => <<"opendsc:complete-release">>, <<"value">> => <<"true">>}
            ]
        },
        <<"components">> => Components,
        <<"dependencies">> => [
            #{<<"ref">> => <<"a">>, <<"dependsOn">> => [<<"bb">>]},
            #{<<"ref">> => <<"bb">>, <<"dependsOn">> => []}
        ]
    },
    Checked = [
        audit_bom_checked(<<"a">>, [<<"runtime">>, <<"build">>], true),
        audit_bom_native_checked(<<"bb">>, [<<"documentation">>, <<"test">>], false)
    ],
    {Bytes, Report} = audit_bom_data(Bom, Checked),
    ?assertEqual(ok, update_logic_candidate_bom_result(0, <<Bytes/binary, "\n">>, Report)),
    ?assertEqual(
        {error, invalid_bom},
        update_logic_candidate_bom_result(0, <<"changed\n">>, Report)
    ),
    ?assertEqual(
        {error, invalid_bom},
        update_logic_candidate_bom_result(1, <<Bytes/binary, "\n">>, Report)
    ),
    ?assertEqual(
        {error, invalid_bom},
        update_logic_candidate_bom_result(0, Bytes, Report)
    ),
    [First, Second] = Components,
    Invalid = [
        Bom#{<<"components">> => [First]},
        Bom#{<<"components">> => [First, Second#{<<"name">> => <<"different">>}]},
        Bom#{
            <<"components">> => [
                First, audit_bom_native_component(<<"bb">>, <<"test">>, <<"false">>)
            ]
        },
        Bom#{
            <<"components">> => [
                First, audit_bom_native_component(<<"bb">>, <<"documentation,test">>, <<"true">>)
            ]
        },
        Bom#{
            <<"dependencies">> => [
                #{<<"ref">> => <<"a">>, <<"dependsOn">> => [<<"missing">>]},
                #{<<"ref">> => <<"bb">>, <<"dependsOn">> => []}
            ]
        },
        Bom#{<<"metadata">> => #{<<"properties">> => []}}
    ],
    lists:foreach(
        fun(BrokenBom) ->
            {BrokenBytes, BrokenReport} = audit_bom_data(BrokenBom, Checked),
            ?assertEqual(
                {error, invalid_bom},
                update_logic_candidate_bom_result(0, <<BrokenBytes/binary, "\n">>, BrokenReport)
            )
        end,
        Invalid
    ),
    {DupBytes, DupReport} = audit_bom_data(Bom, [hd(Checked), hd(Checked)]),
    ?assertEqual(
        {error, invalid_bom},
        update_logic_candidate_bom_result(0, <<DupBytes/binary, "\n">>, DupReport)
    ),
    [CheckedFirst, CheckedSecond] = Checked,
    WrongQuery = CheckedFirst#{
        <<"advisory_query">> => #{
            <<"package">> => #{
                <<"purl">> => <<"pkg:hex/different@1.0.0">>
            }
        }
    },
    {QueryBytes, QueryReport} = audit_bom_data(Bom, [WrongQuery, CheckedSecond]),
    ?assertEqual(
        {error, invalid_bom},
        update_logic_candidate_bom_result(0, <<QueryBytes/binary, "\n">>, QueryReport)
    ),
    Repo = <<"https://github.com/example/project.git">>,
    GitRevision = <<"0123456789abcdef0123456789abcdef01234567">>,
    GitProps =
        maps:get(<<"properties">>, First) ++
            [
                #{<<"name">> => <<"opendsc:source_repository">>, <<"value">> => Repo},
                #{<<"name">> => <<"opendsc:source_revision">>, <<"value">> => GitRevision}
            ],
    GitComponent = (maps:remove(<<"purl">>, First))#{<<"properties">> => GitProps},
    GitChecked = CheckedFirst#{
        <<"package">> => #{
            <<"name">> => Repo,
            <<"version">> => GitRevision,
            <<"ecosystem">> => <<"GIT">>,
            <<"purl">> => <<"pkg:github/example/project@revision">>
        },
        <<"advisory_query">> => #{<<"commit">> => GitRevision}
    },
    {GitBytes, GitReport} = audit_bom_data(
        Bom#{<<"components">> => [GitComponent, Second]},
        [GitChecked, CheckedSecond]
    ),
    ?assertEqual(ok, update_logic_candidate_bom_result(0, <<GitBytes/binary, "\n">>, GitReport)),
    BadGit = GitChecked#{<<"advisory_query">> => #{<<"commit">> => <<"other">>}},
    {BadGitBytes, BadGitReport} = audit_bom_data(
        Bom#{<<"components">> => [GitComponent, Second]},
        [BadGit, CheckedSecond]
    ),
    ?assertEqual(
        {error, invalid_bom},
        update_logic_candidate_bom_result(0, <<BadGitBytes/binary, "\n">>, BadGitReport)
    ),
    NativeProps =
        maps:get(<<"properties">>, First) ++
            [
                #{
                    <<"name">> => <<"opendsc:source">>,
                    <<"value">> => <<"bundled:system:ubuntu:26.04:amd64">>
                },
                #{<<"name">> => <<"opendsc:source_package">>, <<"value">> => <<"glibc">>},
                #{<<"name">> => <<"opendsc:source_version">>, <<"value">> => <<"2.39">>}
            ],
    NativePurl = <<"pkg:deb/ubuntu/libc6@1.0.0?arch=amd64&distro=ubuntu-26.04">>,
    NativeComponent = First#{
        <<"properties">> => NativeProps, <<"name">> => <<"libc6">>, <<"purl">> => NativePurl
    },
    NativeChecked = CheckedFirst#{
        <<"package">> => (maps:get(<<"package">>, CheckedFirst))#{
            <<"ecosystem">> => <<"Ubuntu:26.04">>,
            <<"name">> => <<"libc6">>,
            <<"purl">> => NativePurl
        },
        <<"advisory_query">> => #{
            <<"package">> => #{<<"name">> => <<"glibc">>, <<"ecosystem">> => <<"Ubuntu:26.04">>},
            <<"version">> => <<"2.39">>
        }
    },
    {NativeBytes, NativeReport} = audit_bom_data(
        Bom#{<<"components">> => [NativeComponent, Second]},
        [NativeChecked, CheckedSecond]
    ),
    ?assertEqual(
        ok, update_logic_candidate_bom_result(0, <<NativeBytes/binary, "\n">>, NativeReport)
    ),
    BadNative = NativeChecked#{
        <<"advisory_query">> =>
            (maps:get(<<"advisory_query">>, NativeChecked))#{<<"version">> => <<"2.40">>}
    },
    {BadNativeBytes, BadNativeReport} = audit_bom_data(
        Bom#{<<"components">> => [NativeComponent, Second]}, [BadNative, CheckedSecond]
    ),
    ?assertEqual(
        {error, invalid_bom},
        update_logic_candidate_bom_result(0, <<BadNativeBytes/binary, "\n">>, BadNativeReport)
    ).

independent_candidate_boms_must_reconcile_complete_graphs_test() ->
    Hash = binary:copy(<<"a">>, 64),
    AddEvidence = fun(Component, Path) ->
        Props = maps:get(<<"properties">>, Component),
        Component#{
            <<"type">> => <<"library">>,
            <<"hashes">> => [#{<<"alg">> => <<"SHA-256">>, <<"content">> => Hash}],
            <<"properties">> => Props ++
                [
                    #{<<"name">> => <<"opendsc:evidence">>, <<"value">> => Path}
                ]
        }
    end,
    A = AddEvidence(audit_bom_component(<<"a">>, <<"runtime,build">>, <<"true">>), <<"/run/a">>),
    B = AddEvidence(
        audit_bom_native_component(<<"bb">>, <<"documentation,test">>, <<"false">>), <<"/run/b">>
    ),
    EdgeA = #{<<"ref">> => <<"a">>, <<"dependsOn">> => [<<"bb">>]},
    EdgeB = #{<<"ref">> => <<"bb">>, <<"dependsOn">> => []},
    Bom = #{
        <<"bomFormat">> => <<"CycloneDX">>,
        <<"specVersion">> => <<"1.7">>,
        <<"version">> => 1,
        <<"metadata">> => #{
            <<"properties">> => [
                #{
                    <<"name">> => <<"opendsc:inventory-scope">>,
                    <<"value">> => <<"complete-release-tool">>
                },
                #{<<"name">> => <<"opendsc:complete-release">>, <<"value">> => <<"true">>}
            ]
        },
        <<"components">> => [A, B],
        <<"dependencies">> => [EdgeA, EdgeB]
    },
    OtherA = AddEvidence(
        audit_bom_component(<<"a">>, <<"runtime,build">>, <<"true">>), <<"/other/a">>
    ),
    Other = Bom#{<<"components">> => [B, OtherA], <<"dependencies">> => [EdgeB, EdgeA]},
    ?assertEqual(ok, update_logic_candidate_boms_reconcile(Bom, Other)),
    ChangedHash = A#{
        <<"hashes">> => [
            #{<<"alg">> => <<"SHA-256">>, <<"content">> => binary:copy(<<"b">>, 64)}
        ]
    },
    Broken = [
        Bom#{<<"components">> => [ChangedHash, B]},
        Bom#{<<"components">> => [A, A]},
        Bom#{<<"components">> => [A, maps:remove(<<"hashes">>, B)]},
        Bom#{
            <<"components">> => [
                A,
                B#{
                    <<"hashes">> => [
                        #{<<"alg">> => <<"SHA-256">>, <<"content">> => null}
                    ]
                }
            ]
        },
        Bom#{
            <<"components">> => [
                A,
                AddEvidence(
                    audit_bom_native_component(<<"bb">>, <<"test">>, <<"false">>), <<"/run/b">>
                )
            ]
        },
        Bom#{
            <<"components">> => [
                A,
                AddEvidence(
                    audit_bom_native_component(<<"bb">>, <<"documentation,test">>, <<"true">>),
                    <<"/run/b">>
                )
            ]
        },
        Bom#{<<"dependencies">> => [EdgeA#{<<"dependsOn">> => []}, EdgeB]},
        Bom#{<<"dependencies">> => [EdgeA#{<<"dependsOn">> => [<<"missing">>]}, EdgeB]},
        Bom#{<<"metadata">> => #{<<"properties">> => []}}
    ],
    lists:foreach(
        fun(Invalid) ->
            ?assertMatch({error, _}, update_logic_candidate_boms_reconcile(Bom, Invalid))
        end,
        Broken
    ),
    with_update_fixture(Bom, fun(First) ->
        with_update_fixture(Other, fun(Second) ->
            {0, Output} = run_update_cli([
                "scripts/check_updates.escript", "compare-boms", First, Second
            ]),
            Report = json:decode(string:trim(Output)),
            ?assertEqual(<<"comparison-only">>, maps:get(<<"status">>, Report))
        end)
    end),
    with_update_fixture(Bom, fun(First) ->
        with_update_fixture(Bom#{<<"components">> => [ChangedHash, B]}, fun(Second) ->
            {Status, Output} = run_update_cli([
                "scripts/check_updates.escript", "compare-boms", First, Second
            ]),
            ?assertNotEqual(0, Status),
            ?assertNotEqual(nomatch, binary:match(Output, <<"candidate BOM graphs differ">>)),
            ?assertEqual(nomatch, binary:match(Output, <<"comparison-only">>))
        end)
    end),
    BomJson = iolist_to_binary(json:encode(Bom)),
    DuplicateJson = binary:replace(
        BomJson,
        <<"\"bomFormat\":">>,
        <<"\"bomFormat\":\"CycloneDX\",\"bomFormat\":">>
    ),
    ?assertNotEqual(BomJson, DuplicateJson),
    with_update_fixture(Bom, fun(First) ->
        with_update_fixture_data(DuplicateJson, fun(Second) ->
            {Status, _} = run_update_cli([
                "scripts/check_updates.escript", "compare-boms", First, Second
            ]),
            ?assertNotEqual(0, Status)
        end)
    end).

candidate_boms_reject_mixed_and_unverified_native_platforms_test() ->
    Native = fun(Name, Release) ->
        Purl =
            <<"pkg:deb/ubuntu/", Name/binary, "@1.0.0?arch=amd64&distro=ubuntu-", Release/binary>>,
        Component = audit_bom_component(Name, <<"runtime">>, <<"false">>),
        Component#{
            <<"type">> => <<"library">>,
            <<"purl">> => Purl,
            <<"hashes">> => [
                #{<<"alg">> => <<"SHA-256">>, <<"content">> => binary:copy(<<"a">>, 64)}
            ],
            <<"properties">> => maps:get(<<"properties">>, Component) ++
                [
                    #{<<"name">> => <<"opendsc:evidence">>, <<"value">> => <<"fixture">>},
                    #{
                        <<"name">> => <<"opendsc:source">>,
                        <<"value">> => <<"bundled:system:ubuntu:", Release/binary, ":amd64">>
                    },
                    #{<<"name">> => <<"opendsc:source_package">>, <<"value">> => Name},
                    #{<<"name">> => <<"opendsc:source_version">>, <<"value">> => <<"1.0.0">>}
                ]
        }
    end,
    A = Native(<<"aa">>, <<"26.04">>),
    B = Native(<<"bb">>, <<"26.04">>),
    Bom = #{
        <<"bomFormat">> => <<"CycloneDX">>,
        <<"specVersion">> => <<"1.7">>,
        <<"version">> => 1,
        <<"metadata">> => #{
            <<"properties">> => [
                #{
                    <<"name">> => <<"opendsc:inventory-scope">>,
                    <<"value">> => <<"complete-release-tool">>
                },
                #{<<"name">> => <<"opendsc:complete-release">>, <<"value">> => <<"true">>}
            ]
        },
        <<"components">> => [A, B],
        <<"dependencies">> => [
            #{<<"ref">> => <<"aa">>, <<"dependsOn">> => []},
            #{<<"ref">> => <<"bb">>, <<"dependsOn">> => []}
        ]
    },
    ?assertEqual(ok, update_logic_candidate_boms_reconcile(Bom, Bom)),
    Checked = fun(Name, Release) ->
        Purl =
            <<"pkg:deb/ubuntu/", Name/binary, "@1.0.0?arch=amd64&distro=ubuntu-", Release/binary>>,
        Item = audit_bom_checked(Name, [<<"runtime">>], false),
        Item#{
            <<"package">> => (maps:get(<<"package">>, Item))#{
                <<"purl">> => Purl, <<"ecosystem">> => <<"Ubuntu:", Release/binary>>
            },
            <<"advisory_query">> => #{
                <<"package">> => #{
                    <<"ecosystem">> => <<"Ubuntu:", Release/binary>>, <<"name">> => Name
                },
                <<"version">> => <<"1.0.0">>
            }
        }
    end,
    Checks = [Checked(<<"aa">>, <<"26.04">>), Checked(<<"bb">>, <<"26.04">>)],
    {GoodBytes, GoodReport} = audit_bom_data(Bom, Checks),
    ?assertEqual(ok, update_logic_candidate_bom_result(0, <<GoodBytes/binary, "\n">>, GoodReport)),
    Mixed = Bom#{<<"components">> => [A, Native(<<"bb">>, <<"24.04">>)]},
    {MixedBytes, MixedReport} = audit_bom_data(Mixed, [
        Checked(<<"aa">>, <<"26.04">>), Checked(<<"bb">>, <<"24.04">>)
    ]),
    ?assertEqual(
        {error, invalid_bom},
        update_logic_candidate_bom_result(0, <<MixedBytes/binary, "\n">>, MixedReport)
    ),
    Historical = Bom#{
        <<"components">> => [Native(<<"aa">>, <<"24.04">>), Native(<<"bb">>, <<"24.04">>)]
    },
    {HistoricalBytes, HistoricalReport} = audit_bom_data(Historical, [
        Checked(<<"aa">>, <<"24.04">>), Checked(<<"bb">>, <<"24.04">>)
    ]),
    ?assertEqual(
        {error, invalid_bom},
        update_logic_candidate_bom_result(0, <<HistoricalBytes/binary, "\n">>, HistoricalReport)
    ),
    NonNative = fun(Name) ->
        Component = audit_bom_component(Name, <<"runtime">>, <<"false">>),
        Component#{
            <<"type">> => <<"library">>,
            <<"hashes">> => [
                #{<<"alg">> => <<"SHA-256">>, <<"content">> => binary:copy(<<"a">>, 64)}
            ],
            <<"properties">> => maps:get(<<"properties">>, Component) ++
                [
                    #{<<"name">> => <<"opendsc:evidence">>, <<"value">> => <<"fixture">>}
                ]
        }
    end,
    NoNative = Bom#{<<"components">> => [NonNative(<<"aa">>), NonNative(<<"bb">>)]},
    {NoNativeBytes, NoNativeReport} = audit_bom_data(NoNative, [
        audit_bom_checked(<<"aa">>, [<<"runtime">>], false),
        audit_bom_checked(<<"bb">>, [<<"runtime">>], false)
    ]),
    ?assertEqual(
        {error, invalid_bom},
        update_logic_candidate_bom_result(0, <<NoNativeBytes/binary, "\n">>, NoNativeReport)
    ),
    lists:foreach(
        fun(Components) ->
            Invalid = Bom#{<<"components">> => Components},
            ?assertMatch({error, _}, update_logic_candidate_boms_reconcile(Invalid, Invalid))
        end,
        [
            maps:get(<<"components">>, Historical),
            maps:get(<<"components">>, NoNative),
            [A, Native(<<"bb">>, <<"24.04">>)],
            [A, Native(<<"bb">>, <<"28.04">>)],
            [A, B#{<<"purl">> => <<"pkg:deb/ubuntu/bb@1.0.0?arch=amd64&distro=ubuntu-24.04">>}],
            [A, maps:remove(<<"purl">>, B)]
        ]
    ).

audit_bom_component(Name, Groups, Shipped) ->
    #{
        <<"bom-ref">> => Name,
        <<"name">> => Name,
        <<"version">> => <<"1.0.0">>,
        <<"purl">> => <<"pkg:hex/", Name/binary, "@1.0.0">>,
        <<"properties">> => [
            #{<<"name">> => <<"opendsc:groups">>, <<"value">> => Groups},
            #{<<"name">> => <<"opendsc:shipped">>, <<"value">> => Shipped}
        ]
    }.

audit_bom_native_component(Name, Groups, Shipped) ->
    Component = audit_bom_component(Name, Groups, Shipped),
    Component#{
        <<"purl">> => <<"pkg:deb/ubuntu/", Name/binary, "@1.0.0?arch=amd64&distro=ubuntu-26.04">>,
        <<"properties">> => maps:get(<<"properties">>, Component) ++
            [
                #{
                    <<"name">> => <<"opendsc:source">>,
                    <<"value">> => <<"bundled:system:ubuntu:26.04:amd64">>
                },
                #{<<"name">> => <<"opendsc:source_package">>, <<"value">> => Name},
                #{<<"name">> => <<"opendsc:source_version">>, <<"value">> => <<"1.0.0">>}
            ]
    }.

audit_bom_native_checked(Name, Groups, Shipped) ->
    Checked = audit_bom_checked(Name, Groups, Shipped),
    Checked#{
        <<"package">> => (maps:get(<<"package">>, Checked))#{
            <<"ecosystem">> => <<"Ubuntu:26.04">>,
            <<"purl">> =>
                <<"pkg:deb/ubuntu/", Name/binary, "@1.0.0?arch=amd64&distro=ubuntu-26.04">>
        },
        <<"advisory_query">> => #{
            <<"package">> => #{<<"name">> => Name, <<"ecosystem">> => <<"Ubuntu:26.04">>},
            <<"version">> => <<"1.0.0">>
        }
    }.

audit_bom_checked(Name, Groups, Shipped) ->
    #{
        <<"inventory_ref">> => Name,
        <<"inventory_groups">> => Groups,
        <<"shipped">> => Shipped,
        <<"package">> => #{
            <<"name">> => Name,
            <<"version">> => <<"1.0.0">>,
            <<"ecosystem">> => <<"Hex">>,
            <<"purl">> => <<"pkg:hex/", Name/binary, "@1.0.0">>
        },
        <<"advisory_query">> => #{
            <<"package">> => #{
                <<"purl">> => <<"pkg:hex/", Name/binary, "@1.0.0">>
            }
        }
    }.

audit_bom_data(Bom, Checked) ->
    Bytes = iolist_to_binary(json:encode(Bom)),
    {Bytes, #{
        <<"inventory_digest">> => string:lowercase(binary:encode_hex(crypto:hash(sha256, Bytes))),
        <<"checked_packages">> => Checked
    }}.

rebar_lock_discovery_reads_current_format_and_aliases_test() ->
    {ok, Terms} = file:consult("rebar.lock"),
    {ok, Pins} = update_logic_rebar_pins(Terms),
    ?assert(
        lists:member(
            #{app => <<"hpack">>, package => <<"hpack_erl">>, version => <<"0.3.0">>},
            Pins
        )
    ),
    ?assertEqual({ok, <<"hpack">>}, update_logic_rebar_app(<<"hpack_erl">>, Pins)),
    ?assertMatch({error, _}, update_logic_rebar_app(<<"not_in_lock">>, Pins)),
    ?assertEqual({ok, []}, update_logic_rebar_pins([[]])).

rebar_lock_discovery_rejects_unsupported_and_incomplete_entries_test() ->
    Hash = binary:copy(<<"a">>, 64),
    Entry = {<<"app">>, {pkg, <<"package">>, <<"1.2.3">>}, 0},
    Attrs = [{pkg_hash, [{<<"app">>, Hash}]}, {pkg_hash_ext, [{<<"app">>, Hash}]}],
    ?assertMatch({ok, [_]}, update_logic_rebar_pins([{"1.2.0", [Entry]}, Attrs])),
    ?assertMatch(
        {error, _}, update_logic_rebar_pins([{"1.2.0", [Entry, Entry]}, Attrs])
    ),
    ?assertMatch(
        {error, _}, update_logic_rebar_pins([{"1.2.0", [Entry, {git, "unverified"}]}, Attrs])
    ),
    ?assertMatch({error, _}, update_logic_rebar_pins([{"1.2.0", [Entry]}, []])),
    ?assertMatch({error, _}, update_logic_rebar_pins([{"1.2.0", [Entry]}, Attrs, extra])),
    ?assertMatch(
        {error, _},
        update_logic_rebar_pins([
            {"1.2.0", [Entry]},
            [{pkg_hash, [{<<"app">>, <<"bad">>}]}, {pkg_hash_ext, [{<<"app">>, Hash}]}]
        ])
    ),
    ?assertMatch(
        {error, _},
        update_logic_rebar_pins([
            {"1.2.0", [Entry, {<<"other">>, {pkg, <<"package">>, <<"1.2.3">>}, 1}]},
            Attrs
        ])
    ),
    ?assertMatch(
        {error, _},
        update_logic_rebar_pins([
            {"1.2.0", [{<<"app">>, {pkg, <<"package">>, <<"1.2.3">>}, -1}]},
            Attrs
        ])
    ).

rebar_candidate_must_match_proposed_package_and_version_test() ->
    Before = [#{app => <<"hpack">>, package => <<"hpack_erl">>, version => <<"0.3.0">>}],
    After = [#{app => <<"hpack">>, package => <<"hpack_erl">>, version => <<"0.3.1">>}],
    ?assertEqual(ok, update_logic_rebar_candidate(<<"hpack_erl">>, <<"0.3.1">>, Before, After)),
    ?assertMatch(
        {error, _}, update_logic_rebar_candidate(<<"hpack_erl">>, <<"0.3.1">>, Before, Before)
    ),
    ?assertMatch(
        {error, _}, update_logic_rebar_candidate(<<"hpack_erl">>, <<"0.3.2">>, Before, After)
    ),
    ?assertMatch(
        {error, _}, update_logic_rebar_candidate(<<"hpack_erl">>, <<"0.3.1">>, Before, [])
    ),
    ?assertMatch(
        {error, _},
        update_logic_rebar_candidate(
            <<"hpack_erl">>, <<"0.3.1">>, Before, [(hd(After))#{app => <<"other">>}]
        )
    ).

candidate_version_is_rechecked_before_staging_test() ->
    {ok, Script} = file:read_file("scripts/check_updates.escript"),
    Calls = binary:matches(Script, <<"require_rebar_candidate(Name, Version, RebarPins)">>),
    ?assertEqual(2, length(Calls)),
    [{First, _}, {Last, _}] = Calls,
    {Release, _} = binary:match(Script, <<"run_command(rebar3, [\"release\"])">>),
    {Stage, _} = binary:match(Script, <<"\"add\", \".tool-versions\"">>),
    ?assert(First < Release),
    ?assert(Release < Last),
    ?assert(Last < Stage).

supplemental_tooling_pins_are_validated_and_merged_test() ->
    {ok, [Lock]} = file:consult("config/tooling.lock"),
    {ok, ToolPins} = update_logic_tooling_pins(Lock),
    ?assert(lists:member({<<"rebar3_ex_doc">>, <<"0.3.0">>}, ToolPins)),
    ?assert(lists:member({<<"proper">>, <<"1.5.0">>}, ToolPins)),
    ?assertEqual({ok, ToolPins}, update_logic_merge_package_pins([[], ToolPins])),
    ?assertEqual(
        {error, <<"conflicting package versions across locks">>},
        update_logic_merge_package_pins([
            [{<<"jsone">>, <<"1.8.0">>}],
            ToolPins
        ])
    ),
    [First | Rest] = maps:get(packages, Lock),
    ?assertEqual(
        {error, <<"duplicate supplemental package identity">>},
        update_logic_tooling_pins(Lock#{packages => [First, First | Rest]})
    ),
    ?assertEqual(
        {error, <<"invalid supplemental package pin">>},
        update_logic_tooling_pins(
            Lock#{packages => [First#{checksum => "invalid"} | Rest]}
        )
    ).

rebar_resolver_must_match_exact_toolchain_pins_test() ->
    VersionOutput = <<"rebar 3.28.0 on Erlang/OTP 29 Erts 17.1.1\n">>,
    ?assertEqual(
        ok,
        update_logic_check_rebar_version(<<"3.28.0">>, <<"3.28.0">>, VersionOutput)
    ),
    ?assertMatch(
        {error, _},
        update_logic_check_rebar_version(<<"3.28.1">>, <<"3.28.0">>, VersionOutput)
    ),
    ?assertMatch(
        {error, _},
        update_logic_check_rebar_version(<<"3.28.0">>, <<"3.28.1">>, VersionOutput)
    ),
    ?assertMatch(
        {error, _},
        update_logic_check_rebar_version(
            <<"3.28.0">>,
            <<"3.28.0">>,
            <<"rebar 3.29.0 on Erlang/OTP 29 Erts 17.1.1\n">>
        )
    ),
    ?assertMatch(
        {error, _},
        update_logic_check_rebar_version(<<"latest">>, <<"3.28.0">>, VersionOutput)
    ),
    ?assertMatch(
        {error, _},
        update_logic_check_rebar_version(<<"3.28.0">>, <<"3.28.0">>, <<"unexpected output\n">>)
    ).

rebar_resolver_must_match_locked_executable_digest_test() ->
    Executable = <<"reviewed rebar3 executable">>,
    Digest = string:lowercase(binary:encode_hex(crypto:hash(sha256, Executable))),
    ?assertEqual(ok, update_logic_check_rebar_asset(Digest, Executable)),
    ?assertMatch(
        {error, _},
        update_logic_check_rebar_asset(Digest, <<"different executable">>)
    ),
    ?assertMatch(
        {error, _},
        update_logic_check_rebar_asset(<<"not-a-sha256">>, Executable)
    ).

proposal_execution_preserves_review_boundary_test() ->
    {ok, Script} = file:read_file("scripts/check_updates.escript"),
    {ToolchainPreflight, _} = binary:match(
        Script, <<"require_update_toolchain(Pins, ToolingLock)">>
    ),
    {MetadataRequest, _} = binary:match(Script, <<"OtpReleases = otp_releases()">>),
    ?assert(ToolchainPreflight < MetadataRequest),
    ?assertNotEqual(
        nomatch, binary:match(Script, <<"scripts/check_otp.escript">>)
    ),
    ?assertNotEqual(nomatch, binary:match(Script, <<"verify_rebar_executable(RebarLock)">>)),
    ?assertNotEqual(nomatch, binary:match(Script, <<"run_command(rebar3, [\"--version\"])">>)),
    {Preflight, _} = binary:match(
        Script, <<"case update_logic_proposal_readiness(Update, SupplementalNames)">>
    ),
    {BranchCreation, _} = binary:match(Script, <<"require_success(run_command(git, [\"switch\"">>),
    ?assert(Preflight < BranchCreation),
    ?assertNotEqual(
        nomatch,
        binary:match(Script, <<"update_logic_select_proposal(Updates, SupplementalNames)">>)
    ),
    ?assertNotEqual(
        nomatch, binary:match(Script, <<"SupplementalNames = [Name || {Name, _} <- ToolPins]">>)
    ),
    ?assertEqual(nomatch, binary:match(Script, <<"update_otp_pin(">>)),
    ?assertNotEqual(nomatch, binary:match(Script, <<".tool-versions">>)),
    ?assertNotEqual(nomatch, binary:match(Script, <<"rebar.lock">>)),
    ?assertNotEqual(nomatch, binary:match(Script, <<"config/tooling.lock">>)),
    ?assertNotEqual(nomatch, binary:match(Script, <<"update_logic_tooling_pins">>)),
    ?assertNotEqual(nomatch, binary:match(Script, <<"update_logic_merge_package_pins">>)),
    ?assertNotEqual(nomatch, binary:match(Script, <<"rebar3">>)),
    ?assertNotEqual(nomatch, binary:match(Script, <<"rebar3 upgrade exact lock regeneration">>)),
    ?assertNotEqual(nomatch, binary:match(Script, <<"default dependency resolution">>)),
    ?assertNotEqual(nomatch, binary:match(Script, <<"default dependency inventory resolution">>)),
    ?assertNotEqual(nomatch, binary:match(Script, <<"test dependency inventory resolution">>)),
    ?assertNotEqual(nomatch, binary:match(Script, <<"dependencies.escript">>)),
    ?assertNotEqual(nomatch, binary:match(Script, <<"headRefName">>)),
    ?assertNotEqual(nomatch, binary:match(Script, <<"create update pull request">>)),
    ?assertEqual(nomatch, binary:match(Script, <<"gh pr merge">>)),
    ?assertEqual(nomatch, binary:match(Script, <<"git push origin main">>)).

fixture(Name) ->
    {ok, Bytes} = file:read_file(filename:join("test/fixtures/updates", Name)),
    json:decode(Bytes).

plan_output(Port, Output) ->
    receive
        {Port, {data, Data}} -> plan_output(Port, <<Output/binary, Data/binary>>);
        {Port, {exit_status, Status}} -> {Status, Output}
    after 25000 ->
        port_close(Port),
        error(update_plan_timeout)
    end.

run_update_cli(Args) ->
    Port = open_port({spawn_executable, os:find_executable("escript")}, [
        binary, exit_status, stderr_to_stdout, use_stdio, {args, Args}
    ]),
    plan_output(Port, <<>>).

run_cyclonedx_check(Path) ->
    Es = os:find_executable("escript"),
    Port = open_port({spawn_executable, Es}, [
        binary,
        exit_status,
        stderr_to_stdout,
        use_stdio,
        {args, ["scripts/check_cyclonedx_latest.escript", "--fixture", Path]}
    ]),
    plan_output(Port, <<>>).

with_update_fixture(Fixture, Fun) ->
    with_update_fixture_data(json:encode(Fixture), Fun).

with_update_fixture_data(Bytes, Fun) ->
    Base =
        case os:getenv("REBAR_BASE_DIR") of
            false -> "_build";
            Value -> Value
        end,
    Path = filename:join([
        Base,
        "update-fixtures",
        "metadata-" ++ os:getpid() ++ "-" ++
            binary_to_list(binary:encode_hex(crypto:strong_rand_bytes(16), lowercase)) ++ ".json"
    ]),
    ok = filelib:ensure_dir(Path),
    ok = file:write_file(Path, Bytes, [exclusive]),
    try
        Fun(filename:absname(Path))
    after
        ok = file:delete(Path)
    end.

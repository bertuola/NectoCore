-module(opendsc_update_tests).
-include_lib("eunit/include/eunit.hrl").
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
        ManagementDir = filename:join(Base, "management"),
        BinDir = filename:join(Base, "bin"),
        ok = filelib:ensure_dir(filename:join(ScriptDir, "placeholder")),
        ok = file:make_dir(ConfigDir),
        ok = file:make_dir(ManagementDir),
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
                    <<"path">> => <<"..">>,
                    <<"manager">> => <<"rebar3">>
                }
            },
            ok = file:write_file(FixturePath, json:encode(Fixture)),
            ok = file:write_file(Mix, <<"#!/bin/sh\ncat ../inventory.json\n">>),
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
                Mix, <<"#!/bin/sh\nprintf changed >> mix.lock\ncat ../inventory.json\n">>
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
                "printf 'Dist: noble\\nVersion: 24.04 LTS\\nSupported: 1\\n'\n"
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
    {ok, [Lock]} = file:consult("config/tooling.lock"),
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

ubuntu_package_discovery_rejects_changed_lock_test_() ->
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
            ?assertNotEqual(nomatch, binary:match(Output, <<"tooling lock changed">>)),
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

ubuntu_package_discovery_fixture_is_observational_test_() ->
    {timeout, 30, fun() ->
        {ok, [Lock]} = file:consult("config/tooling.lock"),
        {ok, _, _, Pins} = update_logic_ubuntu_package_pins(Lock),
        Before = file:read_file("config/tooling.lock"),
        Hash = <<"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef">>,
        Rows = [
            [
                Name,
                <<"\t">>,
                Version,
                <<"\tequal\t">>,
                Source,
                <<"\t">>,
                SourceVersion,
                <<"\t">>,
                Hash,
                <<"\tmetadata-only\n">>
            ]
         || {Name, Version, Source, SourceVersion} <- Pins
        ],
        with_update_fixture_data(iolist_to_binary(Rows), fun(Path) ->
            Port = open_port({spawn_executable, os:find_executable("escript")}, [
                binary,
                exit_status,
                stderr_to_stdout,
                use_stdio,
                {args, ["scripts/check_updates.escript", "ubuntu-packages", "--fixture", Path]}
            ]),
            {0, Output} = plan_output(Port, <<>>),
            Report = json:decode(string:trim(Output)),
            ?assertEqual(<<"fixture">>, maps:get(<<"source">>, Report)),
            ?assertEqual(<<"observational-only">>, maps:get(<<"status">>, Report)),
            {ok, LockBytes} = Before,
            ?assertEqual(
                string:lowercase(binary:encode_hex(crypto:hash(sha256, LockBytes))),
                maps:get(<<"tooling_lock_sha256">>, Report)
            ),
            [Observation] = maps:get(<<"observations">>, Report),
            RawObservation = maps:get(<<"raw">>, Observation),
            ?assertEqual(iolist_to_binary(Rows), RawObservation),
            ?assertEqual(
                string:lowercase(binary:encode_hex(crypto:hash(sha256, RawObservation))),
                maps:get(<<"sha256">>, Observation)
            ),
            ?assertEqual(length(Pins), length(maps:get(<<"packages">>, Report)))
        end),
        with_update_fixture_data(<<"incomplete\n">>, fun(Path) ->
            Port = open_port({spawn_executable, os:find_executable("escript")}, [
                binary,
                exit_status,
                stderr_to_stdout,
                use_stdio,
                {args, ["scripts/check_updates.escript", "ubuntu-packages", "--fixture", Path]}
            ]),
            {Status, Output} = plan_output(Port, <<>>),
            ?assertNotEqual(0, Status),
            ?assertNotEqual(nomatch, binary:match(Output, <<"incomplete or invalid">>))
        end),
        Forged = binary:replace(
            iolist_to_binary(Rows), <<"metadata-only">>, <<"archive-verified">>, [global]
        ),
        with_update_fixture_data(Forged, fun(Path) ->
            Port = open_port({spawn_executable, os:find_executable("escript")}, [
                binary,
                exit_status,
                stderr_to_stdout,
                use_stdio,
                {args, ["scripts/check_updates.escript", "ubuntu-packages", "--fixture", Path]}
            ]),
            {Status, _} = plan_output(Port, <<>>),
            ?assertNotEqual(0, Status)
        end),
        ?assertEqual(Before, file:read_file("config/tooling.lock"))
    end}.

ubuntu_package_report_output_is_atomic_and_non_overwriting_test_() ->
    {timeout, 30, fun() ->
        {ok, [Lock]} = file:consult("config/tooling.lock"),
        {ok, _, _, Pins} = update_logic_ubuntu_package_pins(Lock),
        Hash = <<"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef">>,
        Rows = [
            [
                Name,
                <<"\t">>,
                Version,
                <<"\tequal\t">>,
                Source,
                <<"\t">>,
                SourceVersion,
                <<"\t">>,
                Hash,
                <<"\tmetadata-only\n">>
            ]
         || {Name, Version, Source, SourceVersion} <- Pins
        ],
        with_update_fixture_data(iolist_to_binary(Rows), fun(Path) ->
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
                {Status1, _} = run_update_cli(Args),
                ?assertNotEqual(0, Status1),
                ?assertEqual({ok, <<"existing">>}, file:read_file(OutputPath)),
                ok = file:delete(OutputPath),
                ok = file:make_symlink(Path, OutputPath),
                {StatusLink, _} = run_update_cli(Args),
                ?assertNotEqual(0, StatusLink),
                ?assertEqual({ok, Path}, file:read_link(OutputPath)),
                ?assertEqual({ok, iolist_to_binary(Rows)}, file:read_file(Path)),
                ok = file:delete(OutputPath),
                {0, _} = run_update_cli(Args),
                {ok, ReportBytes} = file:read_file(OutputPath),
                Report = json:decode(string:trim(ReportBytes)),
                ?assertEqual(<<"fixture">>, maps:get(<<"source">>, Report)),
                ?assertEqual(<<"observational-only">>, maps:get(<<"status">>, Report)),
                ?assertEqual(length(Pins), length(maps:get(<<"packages">>, Report)))
            after
                case file:delete(OutputPath) of
                    ok -> ok;
                    {error, enoent} -> ok
                end
            end
        end),
        with_update_fixture_data(<<"incomplete\n">>, fun(Path) ->
            OutputPath = Path ++ ".report",
            {Status2, _} = run_update_cli([
                "scripts/check_updates.escript",
                "ubuntu-packages",
                "--fixture",
                Path,
                "--output",
                OutputPath
            ]),
            ?assertNotEqual(0, Status2),
            ?assertEqual({error, enoent}, file:read_file(OutputPath))
        end)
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
        "Dist: resolute\nVersion: 26.04.1 LTS\nSupported: 1\n"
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
        ?assertEqual(<<"fixture">>, maps:get(<<"source">>, Report)),
        ?assertEqual(<<"24.04">>, maps:get(<<"baseline">>, Report)),
        {ok, LockBytes} = proplists:get_value("config/tooling.lock", Before),
        ?assertEqual(
            string:lowercase(binary:encode_hex(crypto:hash(sha256, LockBytes))),
            maps:get(<<"tooling_lock_sha256">>, Report)
        ),
        [Candidate] = maps:get(<<"candidates">>, Report),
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
    ?assertNotEqual(nomatch, binary:match(Workflow, <<"working-directory: management">>)).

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
    ImagePattern = <<"docker\\.io/library/ubuntu@sha256:[0-9a-f]{64}">>,
    {match, [Image]} = re:run(Script, ImagePattern, [{capture, first, binary}]),
    ?assertNotEqual(nomatch, binary:match(Discovery, Image)),
    ?assertNotEqual(nomatch, binary:match(Discovery, <<"podman pull --authfile">>)),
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

candidate_bom_must_match_audit_inventory_test() ->
    Components = [
        audit_bom_component(<<"a">>, <<"runtime,build">>, <<"true">>),
        audit_bom_component(<<"b">>, <<"documentation,test">>, <<"false">>)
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
            #{<<"ref">> => <<"a">>, <<"dependsOn">> => [<<"b">>]},
            #{<<"ref">> => <<"b">>, <<"dependsOn">> => []}
        ]
    },
    Checked = [
        audit_bom_checked(<<"a">>, [<<"runtime">>, <<"build">>], true),
        audit_bom_checked(<<"b">>, [<<"documentation">>, <<"test">>], false)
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
        Bom#{<<"components">> => [First, audit_bom_component(<<"b">>, <<"test">>, <<"false">>)]},
        Bom#{
            <<"components">> => [
                First, audit_bom_component(<<"b">>, <<"documentation,test">>, <<"true">>)
            ]
        },
        Bom#{
            <<"dependencies">> => [
                #{<<"ref">> => <<"a">>, <<"dependsOn">> => [<<"missing">>]},
                #{<<"ref">> => <<"b">>, <<"dependsOn">> => []}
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
                #{<<"name">> => <<"opendsc:source_package">>, <<"value">> => <<"glibc">>},
                #{<<"name">> => <<"opendsc:source_version">>, <<"value">> => <<"2.39">>}
            ],
    NativeComponent = First#{<<"properties">> => NativeProps},
    NativeChecked = CheckedFirst#{
        <<"package">> => (maps:get(<<"package">>, CheckedFirst))#{
            <<"ecosystem">> => <<"Ubuntu:24.04">>
        },
        <<"advisory_query">> => #{
            <<"package">> => #{<<"name">> => <<"glibc">>, <<"ecosystem">> => <<"Ubuntu:24.04">>},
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
        audit_bom_component(<<"b">>, <<"documentation,test">>, <<"false">>), <<"/run/b">>
    ),
    EdgeA = #{<<"ref">> => <<"a">>, <<"dependsOn">> => [<<"b">>]},
    EdgeB = #{<<"ref">> => <<"b">>, <<"dependsOn">> => []},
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
                    audit_bom_component(<<"b">>, <<"test">>, <<"false">>), <<"/run/b">>
                )
            ]
        },
        Bom#{
            <<"components">> => [
                A,
                AddEvidence(
                    audit_bom_component(<<"b">>, <<"documentation,test">>, <<"true">>), <<"/run/b">>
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

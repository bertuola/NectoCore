-module(opendsc_release_tests).
-include_lib("eunit/include/eunit.hrl").
-include_lib("kernel/include/file.hrl").

publication_token_contract_test() ->
    {ok, Workflow} = file:read_file(".github/workflows/release.yml"),
    ?assertEqual(3, length(binary:matches(Workflow, <<"Authorization: Bearer %s">>))),
    ?assertEqual(nomatch, binary:match(Workflow, <<"Authorization: ******">>)).

upload_failure_contract_test() ->
    {ok, WorkflowBytes} = file:read_file(".github/workflows/release.yml"),
    Workflow = binary:replace(WorkflowBytes, <<"\r\n">>, <<"\n">>, [global]),
    StrictMode = binary:match(Workflow, <<"set -euo pipefail">>),
    UploadLoopStart = binary:match(Workflow, <<"while IFS= read -r instruction; do">>),
    ?assertNotEqual(nomatch, StrictMode),
    ?assertNotEqual(nomatch, UploadLoopStart),
    {Start, _} = UploadLoopStart,
    UploadLoop = binary:part(Workflow, Start, byte_size(Workflow) - Start),
    {End, _} = binary:match(UploadLoop, <<"done <<< \"$plan\"">>),
    UploadBody = binary:part(UploadLoop, 0, End),
    ?assertNotEqual(nomatch, binary:match(UploadBody, <<"gh release upload \"$tag\" \"$bom\"">>)),
    ?assertNotEqual(nomatch, binary:match(UploadBody, <<"gh release upload \"$tag\" \"$refs\"">>)),
    ?assertEqual(nomatch, binary:match(UploadBody, <<"|| true">>)),
    Shell = iolist_to_binary([
        <<
            "set -euo pipefail\n"
            "gh() { return 73; }\n"
            "tag='v0.1.0'\n"
            "bom='opendsc-v0.1.0.cdx.json'\n"
            "refs='opendsc-v0.1.0-source-inventories.txt'\n"
            "plan='UPLOAD opendsc-v0.1.0.cdx.json'\n"
        >>,
        UploadBody,
        <<"done <<< \"$plan\"\n">>
    ]),
    ?assertEqual({73, <<>>}, run_bash(Shell)).

release_verification_test_() ->
    {timeout, 60, fun() -> release_subject(fun verification_contract/1) end}.

verification_contract(Subject) ->
    valid_semver_contract(Subject),
    metadata_contract(Subject),
    manifest_layout_contract(Subject),
    reachability_contract(Subject),
    strict_mode_contract(Subject),
    source_reference_contract(Subject),
    inventory_contract(Subject),
    retry_contract(Subject).

inventory_manifest_layout_test() ->
    opendsc_config_test_support:with_fixture([], fun(Fixture) ->
        Root = maps:get(directory, Fixture),
        Source = filename:join(Root, "opendsc_inventory_manifest_subject.erl"),
        {ok, Script} = file:read_file("scripts/dependencies.escript"),
        [_Header, Body] = binary:split(Script, <<"\n">>),
        SubjectSource = binary:replace(Body, <<"-mode(compile).">>, <<
            "-module(opendsc_inventory_manifest_subject).\n"
            "-export([application_manifest_path/1])."
        >>),
        ok = file:write_file(Source, SubjectSource),
        {ok, Subject, Beam} = compile:file(Source, [binary, return_errors, nowarn_unused_function]),
        {module, Subject} = code:load_binary(Subject, Source, Beam),
        try
            Legacy = filename:join([Root, "src", "opendsc.app.src"]),
            Relocated = filename:join([Root, "apps", "nf", "opendsc", "src", "opendsc.app.src"]),
            ok = filelib:ensure_dir(Legacy),
            ok = file:write_file(Legacy, <<>>),
            ?assertEqual(Legacy, Subject:application_manifest_path(Root)),
            ok = filelib:ensure_dir(Relocated),
            ok = file:write_file(Relocated, <<>>),
            ?assertEqual(Relocated, Subject:application_manifest_path(Root))
        after
            code:delete(Subject),
            code:purge(Subject)
        end
    end).

baseline_coverage_layout_test() ->
    opendsc_config_test_support:with_fixture([], fun(Fixture) ->
        Root = maps:get(directory, Fixture),
        Source = filename:join(Root, "opendsc_baseline_coverage_subject.erl"),
        {ok, Script} = file:read_file("scripts/gen_platform_baseline.escript"),
        [_Header, Body] = binary:split(Script, <<"\n">>),
        SubjectSource = binary:replace(Body, <<"-mode(compile).">>, <<
            "-module(opendsc_baseline_coverage_subject).\n"
            "-export([coverage_beam/2])."
        >>),
        ok = file:write_file(Source, SubjectSource),
        {ok, Subject, Beam} = compile:file(Source, [binary, return_errors, nowarn_unused_function]),
        {module, Subject} = code:load_binary(Subject, Source, Beam),
        try
            Platform = filename:join([Root, "test", "lib", "opendsc", "ebin", "platform.beam"]),
            Diameter = filename:join([
                Root, "test", "lib", "opendsc_diameter", "ebin", "diameter.beam"
            ]),
            ok = filelib:ensure_dir(Platform),
            ok = filelib:ensure_dir(Diameter),
            ok = file:write_file(Platform, <<>>),
            ok = file:write_file(Diameter, <<>>),
            ?assertEqual({ok, Platform}, Subject:coverage_beam(Root, platform)),
            ?assertEqual({ok, Diameter}, Subject:coverage_beam(Root, diameter)),
            ?assertEqual({error, module_not_instrumented}, Subject:coverage_beam(Root, absent)),
            Duplicate = filename:join([
                Root, "test", "lib", "opendsc_diameter", "ebin", "platform.beam"
            ]),
            ok = file:write_file(Duplicate, <<>>),
            ?assertEqual({error, module_not_instrumented}, Subject:coverage_beam(Root, platform)),
            BaseDir =
                case os:getenv("REBAR_BASE_DIR") of
                    false -> "_build";
                    Value -> Value
                end,
            lists:foreach(
                fun(Module) ->
                    {ok, ActualBeam} = Subject:coverage_beam(BaseDir, Module),
                    ?assertMatch({ok, {Module, [{abstract_code, _}]}}, beam_lib:chunks(
                        ActualBeam, [abstract_code]
                    ))
                end,
                [necto_log_events_compat, opendsc_diameter_sup]
            )
        after
            code:delete(Subject),
            code:purge(Subject)
        end
    end).

manifest_layout_contract(Subject) ->
    opendsc_config_test_support:with_fixture([], fun(Fixture) ->
        Root = maps:get(directory, Fixture),
        Legacy = filename:join([Root, "src", "opendsc.app.src"]),
        Relocated = filename:join([Root, "apps", "nf", "opendsc", "src", "opendsc.app.src"]),
        ok = filelib:ensure_dir(Legacy),
        ok = file:write_file(Legacy, <<"{application, opendsc, [{vsn, \"1.0.0\"}]}.\n">>),
        ?assertEqual(Legacy, Subject:application_manifest_path(Root)),
        ?assertEqual("1.0.0", Subject:application_version(Subject:application_manifest_path(Root))),
        ok = filelib:ensure_dir(Relocated),
        ok = file:write_file(Relocated, <<"{application, opendsc, [{vsn, \"2.0.0\"}]}.\n">>),
        ?assertEqual(Relocated, Subject:application_manifest_path(Root)),
        ?assertEqual("2.0.0", Subject:application_version(Subject:application_manifest_path(Root)))
    end).

valid_semver_contract(Subject) ->
    ?assertEqual({ok, "0.1.0"}, Subject:semver("v0.1.0")),
    ?assertEqual({ok, "12.34.56"}, Subject:semver("v12.34.56")),
    lists:foreach(
        fun(Tag) -> ?assertMatch({error, _}, Subject:semver(Tag)) end,
        ["0.1.0", "v0.1", "v01.2.3", "v1.2.3-rc.1", "v1.2.3+build", "v1.2.3\n"]
    ).

metadata_contract(Subject) ->
    ?assertEqual({ok, "0.1.0"}, Subject:validate_metadata("v0.1.0", "0.1.0", "0.1.0")),
    ?assertMatch(
        {error, _}, Subject:validate_metadata("v0.1.0", "0.2.0", "0.1.0")
    ),
    ?assertMatch(
        {error, _}, Subject:validate_metadata("v0.1.0", "0.1.0", "0.2.0")
    ),
    ?assertMatch(
        {error, _}, Subject:validate_metadata("v0.1.0-rc.1", "0.1.0", "0.1.0")
    ).

reachability_contract(Subject) ->
    Revision = "0123456789abcdef0123456789abcdef01234567",
    ?assertEqual(ok, Subject:validate_reachability(Revision, Revision, true, Revision)),
    ?assertMatch(
        {error, _}, Subject:validate_reachability(Revision, Revision, false, Revision)
    ),
    ?assertMatch(
        {error, _},
        Subject:validate_reachability(
            Revision, "1123456789abcdef0123456789abcdef01234567", true, Revision
        )
    ),
    ?assertMatch(
        {error, _},
        Subject:validate_reachability(
            Revision, Revision, true, "1123456789abcdef0123456789abcdef01234567"
        )
    ).

strict_mode_contract(Subject) ->
    ?assertEqual(ok, Subject:strict_mode(undefined)),
    ?assertEqual(ok, Subject:strict_mode("strict")),
    ?assertMatch({error, _}, Subject:strict_mode("compatibility")).

source_reference_contract(Subject) ->
    {ok, [Lock]} = file:consult("config/tooling.lock"),
    {Otp, Rebar} = Subject:source_references(Lock),
    ?assertEqual("https://github.com/erlang/otp.git", maps:get(repository, Otp)),
    ?assertEqual("d199a49a01a2079afb6f2c5c9ae047cd4555e68d", maps:get(revision, Otp)),
    ?assertEqual("https://github.com/erlang/otp/tree/OTP-29.1.2", maps:get(inventory, Otp)),
    ?assertEqual("https://github.com/erlang/rebar3.git", maps:get(repository, Rebar)),
    ?assertEqual("183065cc3f7ec5a9d9d4936f7e1df6246178df40", maps:get(revision, Rebar)),
    ?assertEqual("https://github.com/erlang/rebar3/tree/3.28.0", maps:get(inventory, Rebar)).

inventory_contract(Subject) ->
    Bom = fixture("complete-bom.cdx.json"),
    Revision = "0123456789abcdef0123456789abcdef01234567",
    Otp = #{
        repository => "https://github.com/erlang/otp.git",
        revision => "d199a49a01a2079afb6f2c5c9ae047cd4555e68d",
        inventory => "https://github.com/erlang/otp/tree/OTP-29.1.2"
    },
    Rebar = #{
        repository => "https://github.com/erlang/rebar3.git",
        revision => "183065cc3f7ec5a9d9d4936f7e1df6246178df40",
        inventory => "https://github.com/erlang/rebar3/tree/3.28.0"
    },
    ?assertEqual(ok, Subject:validate_bom(Bom, "0.1.0", Revision, Otp, Rebar)),
    ?assertMatch(
        {error, _},
        Subject:validate_bom(Bom, "0.1.0", "1123456789abcdef0123456789abcdef01234567", Otp, Rebar)
    ),
    ?assertMatch({error, _}, Subject:validate_bom(Bom, "0.2.0", Revision, Otp, Rebar)),
    ?assertMatch(
        {error, _},
        Subject:validate_bom(
            set_metadata_property(Bom, <<"opendsc:complete-release">>, <<"false">>),
            "0.1.0",
            Revision,
            Otp,
            Rebar
        )
    ),
    ?assertMatch(
        {error, _},
        Subject:validate_bom(Bom#{<<"specVersion">> => <<"1.4">>}, "0.1.0", Revision, Otp, Rebar)
    ),
    ?assertMatch(
        {error, _},
        Subject:validate_bom(
            set_component_property(
                Bom,
                <<"urn:opendsc:toolchain:rebar3:3.28.0">>,
                <<"opendsc:source_revision">>,
                <<"wrong">>
            ),
            "0.1.0",
            Revision,
            Otp,
            Rebar
        )
    ),
    ?assertMatch(
        {error, _},
        Subject:validate_bom(
            set_component_property(
                Bom, <<"urn:opendsc:hex:test:1.0.0">>, <<"opendsc:groups">>, <<"unknown">>
            ),
            "0.1.0",
            Revision,
            Otp,
            Rebar
        )
    ),
    ?assertMatch(
        {error, _},
        Subject:validate_bom(
            set_component_property(
                Bom, <<"urn:opendsc:otp:otp-runtime:29.1.2">>, <<"opendsc:shipped">>, <<"false">>
            ),
            "0.1.0",
            Revision,
            Otp,
            Rebar
        )
    ),
    ?assertMatch(
        {error, _},
        Subject:validate_bom(
            set_component_property(
                Bom,
                <<"urn:opendsc:otp:otp-runtime:29.1.2">>,
                <<"opendsc:source_revision">>,
                <<"wrong">>
            ),
            "0.1.0",
            Revision,
            Otp,
            Rebar
        )
    ),
    ?assertMatch(
        {error, _},
        Subject:validate_bom(
            remove_component_property(
                Bom,
                <<"urn:opendsc:otp:otp-runtime:29.1.2">>,
                <<"opendsc:source_repository">>
            ),
            "0.1.0",
            Revision,
            Otp,
            Rebar
        )
    ),
    ?assertMatch(
        {error, _},
        Subject:validate_bom(
            remove_group_component(Bom, <<"urn:opendsc:hex:documentation:1.0.0">>),
            "0.1.0",
            Revision,
            Otp,
            Rebar
        )
    ).

retry_contract(Subject) ->
    Tag = "v0.1.0",
    Revision = "0123456789abcdef0123456789abcdef01234567",
    BomName = <<"opendsc-v0.1.0.cdx.json">>,
    RefsName = <<"opendsc-v0.1.0-source-inventories.txt">>,
    Assets = #{
        binary_to_list(BomName) => lists:duplicate(64, $a),
        binary_to_list(RefsName) => lists:duplicate(64, $b)
    },
    Draft0 = fixture("draft-release.json"),
    Body = maps:get(<<"body">>, Draft0),
    ?assertEqual({ok, create_draft}, Subject:retry_plan(undefined, Tag, Revision, Assets, Body)),
    ?assertEqual(
        {ok, {upload, [RefsName]}},
        Subject:retry_plan(Draft0, Tag, Revision, Assets, Body)
    ),
    Missing = Draft0#{<<"assets">> => []},
    ?assertEqual(
        {ok, {upload, [RefsName, BomName]}},
        Subject:retry_plan(Missing, Tag, Revision, Assets, Body)
    ),
    CompleteDraft = Draft0#{
        <<"assets">> => [
            hd(maps:get(<<"assets">>, Draft0)),
            #{
                <<"name">> => RefsName,
                <<"sha256">> => list_to_binary(lists:duplicate(64, $b))
            }
        ]
    },
    ?assertEqual(
        {ok, publish},
        Subject:retry_plan(CompleteDraft, Tag, Revision, Assets, Body)
    ),
    Published = CompleteDraft#{
        <<"draft">> => false,
        <<"published_at">> => <<"2026-11-04T10:00:00Z">>
    },
    ?assertEqual(
        {ok, already_published},
        Subject:retry_plan(Published, Tag, Revision, Assets, Body)
    ),
    ?assertMatch(
        {error, _},
        Subject:retry_plan(
            CompleteDraft#{
                <<"body">> =>
                    <<"OpenDSC-Release-Revision: 1123456789abcdef0123456789abcdef01234567">>
            },
            Tag,
            Revision,
            Assets,
            Body
        )
    ),
    ?assertMatch(
        {error, _},
        Subject:retry_plan(
            CompleteDraft#{
                <<"assets">> => [
                    #{
                        <<"name">> => BomName,
                        <<"sha256">> => list_to_binary(lists:duplicate(64, $c))
                    }
                ]
            },
            Tag,
            Revision,
            Assets,
            Body
        )
    ),
    ?assertMatch(
        {error, _}, Subject:retry_plan(Published#{<<"assets">> => []}, Tag, Revision, Assets, Body)
    ),
    ?assertMatch(
        {error, _},
        Subject:retry_plan(
            CompleteDraft#{<<"tag_name">> => <<"v0.2.0">>}, Tag, Revision, Assets, Body
        )
    ).

fixture(Name) ->
    Path = filename:join(["test", "fixtures", "release", Name]),
    {ok, Bytes} = file:read_file(Path),
    json:decode(Bytes).

set_metadata_property(Bom, Name, Value) ->
    Metadata = maps:get(<<"metadata">>, Bom),
    Bom#{
        <<"metadata">> => Metadata#{
            <<"properties">> =>
                set_property(maps:get(<<"properties">>, Metadata), Name, Value)
        }
    }.

set_component_property(Bom, Ref, Name, Value) ->
    Components = [
        case maps:get(<<"bom-ref">>, Component) of
            Ref ->
                Component#{
                    <<"properties">> =>
                        set_property(maps:get(<<"properties">>, Component), Name, Value)
                };
            _ ->
                Component
        end
     || Component <- maps:get(<<"components">>, Bom)
    ],
    Bom#{<<"components">> => Components}.

remove_component_property(Bom, Ref, Name) ->
    Components = [
        case maps:get(<<"bom-ref">>, Component) of
            Ref ->
                Component#{
                    <<"properties">> =>
                        [
                            Property
                         || Property <- maps:get(<<"properties">>, Component),
                            maps:get(<<"name">>, Property) =/= Name
                        ]
                };
            _ ->
                Component
        end
     || Component <- maps:get(<<"components">>, Bom)
    ],
    Bom#{<<"components">> => Components}.

run_bash(Script) ->
    Bash =
        case os:find_executable("bash") of
            false -> error(bash_required_for_upload_failure_contract);
            Executable -> Executable
        end,
    Root = filename:join([
        base_dir(),
        "release-upload-tests",
        os:getpid() ++ "-" ++ integer_to_list(erlang:unique_integer([positive]))
    ]),
    Path = filename:join(Root, "upload-failure.sh"),
    ok = filelib:ensure_dir(Path),
    try
        ok = file:write_file(Path, Script),
        Port = open_port({spawn_executable, Bash}, [
            binary,
            exit_status,
            stderr_to_stdout,
            use_stdio,
            {args, [Path]}
        ]),
        collect_bash(Port, <<>>, erlang:monotonic_time(millisecond) + 10000)
    after
        remove_owned(Root)
    end.

collect_bash(Port, Output, Deadline) ->
    receive
        {Port, {data, Data}} ->
            collect_bash(Port, <<Output/binary, Data/binary>>, Deadline);
        {Port, {exit_status, Status}} ->
            {Status, Output}
    after max(0, Deadline - erlang:monotonic_time(millisecond)) ->
        port_close(Port),
        error({release_upload_test_timeout, Output})
    end.

set_property(Properties, Name, Value) ->
    [
        case maps:get(<<"name">>, Property) of
            Name -> Property#{<<"value">> => Value};
            _ -> Property
        end
     || Property <- Properties
    ].

remove_group_component(Bom, Ref) ->
    Components = [C || C <- maps:get(<<"components">>, Bom), maps:get(<<"bom-ref">>, C) =/= Ref],
    Bom#{<<"components">> => Components}.

release_subject(Contract) ->
    Root = filename:absname(
        filename:join([
            base_dir(),
            "release-verifier-tests",
            os:getpid() ++ "-" ++ integer_to_list(erlang:unique_integer([positive]))
        ])
    ),
    Source = filename:join(Root, "opendsc_release_verifier_subject.erl"),
    ok = filelib:ensure_dir(Source),
    try
        {ok, Script} = file:read_file("scripts/verify_release.escript"),
        [_Header, Body] = binary:split(Script, <<"\n">>),
        Subject = binary:replace(Body, <<"-mode(compile).">>, <<
            "-module(opendsc_release_verifier_subject).\n"
            "-export([semver/1, validate_metadata/3, validate_reachability/4, "
            "strict_mode/1, source_references/1, validate_bom/5, retry_plan/5, "
            "application_manifest_path/1, application_version/1])."
        >>),
        ok = file:write_file(Source, Subject),
        case compile:file(Source, [binary, return_errors, nowarn_unused_function]) of
            {ok, Module, Beam} ->
                {module, Module} = code:load_binary(Module, Source, Beam),
                try
                    Contract(Module)
                after
                    code:delete(Module),
                    code:purge(Module)
                end;
            Error ->
                error({release_verifier_subject_compile, Error})
        end
    after
        remove_owned(Root)
    end.

base_dir() ->
    case os:getenv("REBAR_BASE_DIR") of
        false -> filename:absname("_build");
        Base -> filename:absname(Base)
    end.

remove_owned(Path) ->
    case file:read_link_info(Path) of
        {ok, #file_info{type = directory}} ->
            {ok, Names} = file:list_dir(Path),
            lists:foreach(fun(Name) -> remove_owned(filename:join(Path, Name)) end, Names),
            ok = file:del_dir(Path);
        {ok, #file_info{type = _}} ->
            ok = file:delete(Path);
        {error, enoent} ->
            ok;
        {error, Reason} ->
            error({remove_owned_release_test_path, Path, Reason})
    end.
